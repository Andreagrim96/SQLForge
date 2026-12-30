import Foundation

/// Perché una risposta giusta sui dati del corso non lo è sulla copia di controllo.
///
/// Una causa si dà per certa soltanto se si vede nei risultati, oppure se è stata provata: corretta la risposta in quel
/// punto, le righe devono diventare quelle della soluzione. Le altre sono possibili, e si presentano così.
extension ControlliComuni {
    /// Giusta sui dati del corso ma non sulla terza copia: decide chi studia, con un esempio davanti.
    func soloSuiDatiDelCorso(_ differenza: DifferenzaDiControllo) -> Riscontro {
        let causa = causaCerta(differenza)
            ?? "Può dipendere \(causePossibili(differenza).inParole(con: "o")): rileggi la consegna"
            + (differenza.colonna.map { " e controlla la colonna \($0)." } ?? ".")
        return Riscontro(.generalita, .daRivedere,
                         "Sulle due serie di dati va bene. Con altre righe di prova, però, \(differenza.testo) \(causa)")
    }

    func causaCerta(_ differenza: DifferenzaDiControllo) -> String? {
        if let causa = differenza.causa { return causa }
        if differenza.arrotondata { return "La consegna non chiede di arrotondare: togli ROUND." }
        if differenza.nullAlPostoDiZero { return "Senza valori da sommare il risultato è NULL: per avere zero usa COALESCE." }
        switch differenza.ripetizioni {
        case .mancanti? where risposta.contains(where: \.toglieDoppioni): return "La consegna non chiede di togliere le righe uguali."
        case .inPiu? where risposta.contains(where: \.usaJoin): return "JOIN ripete una riga per ogni corrispondenza che trova."
        default: return nil
        }
    }

    private func causePossibili(_ differenza: DifferenzaDiControllo) -> [String] {
        let soluzione = soluzione, scenario = riferimento.scenario
        // Due righe diverse possono avere lo stesso nome: se la soluzione le distingue con l'id, serve l'id.
        func perNome(_ nomi: (AnalisiIstruzione) -> Set<String>) -> [String] {
            soluzione.contains { !nomi($0).isEmpty } ? [] : risposta.reduce(into: Set()) { $0.formUnion(nomi($1)) }.sorted()
        }
        let gruppi = perNome { $0.gruppiPerNome(in: scenario) }
        var cause = perNome { $0.confrontiPerNome(in: scenario) }.map { "dal confronto per \($0) invece che per id" }
            + gruppi.map { "dal raggruppamento per \($0) invece che per id" }
        let traNomi = !cause.isEmpty
        if risposta.contains(where: \.alternaAndOr), !soluzione.contains(where: \.alternaAndOr) { cause.append("da AND e OR senza parentesi") }
        if !differenza.soloMancanti {
            cause.append("da una condizione dimenticata")
        } else {
            // Una condizione dimenticata aggiunge righe. Ne toglie soltanto se riguarda ciò che si esclude.
            if !traNomi || risposta.contains(where: \.filtra) { cause.append("da una condizione di troppo") }
            if !traNomi, risposta.contains(where: \.esclude) { cause.append("da una condizione dimenticata in ciò che escludi") }
            if differenza.mancaUnoZero, soluzione.contains(where: \.sostituisceNull), !risposta.contains(where: \.sostituisceNull) {
                cause.append("da una somma rimasta NULL invece di zero")
            }
        }
        if risposta.contains(where: \.confrontaAlConfine) { cause.append("da un confronto sbagliato al confine") }
        if differenza.colonna != nil, gruppi.isEmpty, risposta.contains(where: \.raggruppa) { cause.append("da come raggruppi e riassumi le righe") }
        // Un criterio sbagliato mette una riga al posto di un'altra: da solo non ne toglie.
        if !differenza.soloMancanti, risposta.contains(where: \.scegliePerOrdine) { cause.append("dal criterio usato a parità di valore") }
        if risposta.contains(where: \.confrontaConValori) { cause.append("da un valore scritto a mano") }
        return cause
    }

    /// Perché mancano righe che LEFT JOIN avrebbe conservato.
    /// - Parameters:
    ///   - attese: le righe della soluzione sulla copia di controllo.
    ///   - riprova: le righe che dà un altro testo sulla stessa copia.
    func righeSenzaCorrispondenza(attese: [[ValoreSQL]], riprova: (String) -> [[ValoreSQL]]?) -> String? {
        guard soluzione.contains(where: \.conservaSenzaCorrispondenza) else { return nil }
        if Ritocchi.condizioniInOn(sql, in: riferimento.scenario).contains(where: { riprova($0).map { Confronto.stesseRighe($0, attese) } == true }) {
            return "La condizione in WHERE toglie le righe che LEFT JOIN conserva: spostala in ON, dopo AND."
        }
        let risultati = Ritocchi.conLeftJoin(sql).compactMap(riprova)
        let causa = "JOIN scarta le righe senza corrispondenza: per conservarle serve LEFT JOIN"
        if risultati.contains(where: { Confronto.stesseRighe($0, attese) }) { return causa + "." }
        // Manca anche COALESCE: la riga c'è, ma con NULL al posto di zero.
        func conZeri(_ righe: [[ValoreSQL]]) -> [[ValoreSQL]] { righe.map { $0.map { $0.eNullo ? .intero(0) : $0 } } }
        return risultati.contains { Confronto.stesseRighe(conZeri($0), conZeri(attese)) }
            ? causa + ", con COALESCE per avere zero dove la somma manca." : nil
    }
}

/// Ritocchi al testo di una risposta, per provare se la causa di una differenza è quella.
enum Ritocchi {
    /// LEFT JOIN al posto di ciascun JOIN, uno per volta e poi tutti insieme.
    static func conLeftJoin(_ sql: String) -> [String] {
        let elementi = AnalisiSQL(sql).istruzioni.flatMap(\.elementi)
        let unioni = elementi.indices.compactMap { i -> Range<String.Index>? in
            guard elementi[i].e("JOIN") else { return nil }
            let prima = i > 0 ? elementi[i - 1] : elementi[i]
            if prima.e("INNER") { return prima.intervallo.lowerBound..<elementi[i].intervallo.upperBound }
            return ["LEFT", "OUTER", "CROSS", "NATURAL", "RIGHT", "FULL"].contains(prima.maiuscolo) ? nil : elementi[i].intervallo
        }
        let singole = unioni.prefix(5).map { sostituisci([($0, "LEFT JOIN")], in: sql) }
        return unioni.count > 1 ? singole + [sostituisci(unioni.map { ($0, "LEFT JOIN") }, in: sql)] : singole
    }

    /// Le condizioni di WHERE sulla tabella di un LEFT JOIN, spostate nel suo ON.
    static func condizioniInOn(_ sql: String, in scenario: Scenario) -> [String] {
        AnalisiSQL(sql).istruzioni.flatMap { istruzione in
            istruzione.filtriDopoLeftJoin(in: scenario).compactMap { filtro -> String? in
                guard let fineDiOn = filtro.fineDiOn else { return nil }
                func testo(_ parte: Range<Int>) -> String {
                    String(sql[istruzione.elementi[parte.lowerBound].intervallo.lowerBound..<istruzione.elementi[parte.upperBound - 1].intervallo.upperBound])
                }
                let spostate = filtro.condizioni.map { " AND (\(testo($0)))" }.joined()
                let resto = filtro.altre.map(testo).joined(separator: " AND ")
                let punto = istruzione.elementi[fineDiOn].intervallo.upperBound
                let dove = istruzione.elementi[filtro.dove.lowerBound].intervallo.lowerBound..<istruzione.elementi[filtro.dove.upperBound - 1].intervallo.upperBound
                return sostituisci([(punto..<punto, spostate), (dove, resto.isEmpty ? "" : "WHERE " + resto)], in: sql)
            }
        }
    }

    /// - Parameter pezzi: in ordine, senza sovrapposizioni.
    private static func sostituisci(_ pezzi: [(Range<String.Index>, String)], in sql: String) -> String {
        var testo = "", da = sql.startIndex
        for (intervallo, nuovo) in pezzi {
            testo += sql[da..<intervallo.lowerBound] + nuovo
            da = intervallo.upperBound
        }
        return testo + sql[da...]
    }
}
