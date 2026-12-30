import Foundation

/// Il confronto fra il risultato dell'utente e quello atteso, con la causa della differenza.
struct ConfrontoLettura {
    enum Differenza: Equatable {
        case nessuna
        case numeroColonne(attese: Int, trovate: Int)
        case ordineColonne
        case arrotondamento
        case numeriComeTesto
        case ripetizioni(mancanti: Int, inPiu: Int)
        case righe(mancanti: Int, inPiu: Int)
    }

    let differenza: Differenza
    /// Le righe sono nella sequenza attesa. Ha senso solo quando `differenza` è `.nessuna`.
    let stessaSequenza: Bool

    init(_ trovata: Tabella, _ attesa: Tabella, decimali: Int?) {
        stessaSequenza = Confronto.stessaSequenza(trovata.righe, attesa.righe) && !trovata.troncata
        differenza = Self.differenza(trovata, attesa, decimali)
    }

    private static func differenza(_ trovata: Tabella, _ attesa: Tabella, _ decimali: Int?) -> Differenza {
        guard trovata.colonne.count == attesa.colonne.count else {
            return .numeroColonne(attese: attesa.colonne.count, trovate: trovata.colonne.count)
        }
        // Un risultato enorme non può essere quello atteso: non serve confrontarlo riga per riga.
        guard !trovata.troncata, trovata.righe.count <= attesa.righe.count + 5_000 else {
            return .righe(mancanti: 0, inPiu: trovata.righeTotali - attesa.righe.count)
        }
        let inPiu = Confronto.differenza(trovata.righe, attesa.righe)
        let mancanti = Confronto.differenza(attesa.righe, trovata.righe)
        if inPiu.isEmpty, mancanti.isEmpty { return .nessuna }

        if let decimali, trovata.righe.count == attesa.righe.count,
           Confronto.stesseRighe(arrotonda(trovata.righe, decimali), attesa.righe) {
            return .arrotondamento
        }
        if attesa.colonne.count > 1,
           Confronto.stesseRighe(Confronto.senzaOrdineColonne(trovata.righe),
                                 Confronto.senzaOrdineColonne(attesa.righe)) {
            return .ordineColonne
        }
        if Confronto.stesseRighe(numeriDaTesto(trovata.righe), numeriDaTesto(attesa.righe)) {
            return .numeriComeTesto
        }
        // Le stesse righe, ma ripetute un numero diverso di volte.
        let distinteTrovate = Set(trovata.righe), distinteAttese = Set(attesa.righe)
        if distinteTrovate == distinteAttese {
            return .ripetizioni(mancanti: mancanti.count, inPiu: inPiu.count)
        }
        return .righe(mancanti: mancanti.count, inPiu: inPiu.count)
    }

    static func arrotonda(_ righe: [[ValoreSQL]], _ decimali: Int) -> [[ValoreSQL]] {
        let fattore = pow(10, Double(decimali))
        return righe.map { riga in
            riga.map { valore in
                guard case .reale(let d) = valore else { return valore }
                return .reale((d * fattore).rounded() / fattore)
            }
        }
    }

    private static func numeriDaTesto(_ righe: [[ValoreSQL]]) -> [[ValoreSQL]] {
        righe.map { riga in
            riga.map { valore in
                guard case .testo(let t) = valore, let d = Double(t) else { return valore }
                return .reale(d)
            }
        }
    }

    /// Spiega la differenza senza rivelare i valori attesi.
    static func descrivi(_ differenza: Differenza, colonne: [String]) -> String {
        func righe(_ n: Int) -> String { n == 1 ? "1 riga" : "\(n) righe" }
        switch differenza {
        case .nessuna:
            return "Le righe sono quelle richieste."
        case .numeroColonne(let attese, let trovate):
            return "La consegna chiede \(attese == 1 ? "una colonna" : "\(attese) colonne"), "
                + "la risposta ne mostra \(trovate)."
        case .ordineColonne:
            return "I valori ci sono tutti, ma le colonne non sono nell’ordine della consegna."
        case .arrotondamento:
            return "I valori sono giusti, ma manca l’arrotondamento richiesto."
        case .numeriComeTesto:
            return "I valori sembrano giusti, ma alcuni sono testo mentre dovrebbero essere numeri, o viceversa."
        case .ripetizioni(let mancanti, let inPiu):
            if inPiu == 0 {
                return "Mancano delle ripetizioni: \(righe(mancanti)) in meno. "
                    + "Qui le righe uguali vanno conservate."
            }
            return "Alcune righe compaiono troppe volte: \(righe(inPiu)) in più."
        case .righe(let mancanti, let inPiu):
            if mancanti == 0 { return "Ci sono \(righe(inPiu)) in più rispetto alla consegna." }
            if inPiu == 0 {
                return mancanti == 1 ? "Manca 1 riga richiesta dalla consegna."
                    : "Mancano \(mancanti) righe richieste dalla consegna."
            }
            return "\(righe(inPiu)) non \(inPiu == 1 ? "corrisponde" : "corrispondono") alla consegna "
                + "e \(mancanti == 1 ? "ne manca 1" : "ne mancano \(mancanti)")."
        }
    }

    /// Confronto tollerante, usato solo per assegnare i punti della logica: ignora nomi, ordine
    /// delle righe e delle colonne e arrotondamento.
    static func stesseInformazioni(_ trovata: Tabella, _ attesa: Tabella, decimali: Int?) -> Bool {
        func prepara(_ righe: [[ValoreSQL]]) -> [[ValoreSQL]] {
            decimali.map { arrotonda(righe, $0) } ?? righe
        }
        guard !trovata.troncata else { return false }
        if let righe = proietta(trovata, sulle: attesa.colonne),
           Confronto.stesseRighe(prepara(righe), attesa.righe) { return true }
        guard trovata.colonne.count == attesa.colonne.count else { return false }
        return Confronto.stesseRighe(Confronto.senzaOrdineColonne(prepara(trovata.righe)),
                                     Confronto.senzaOrdineColonne(attesa.righe))
    }

    /// Confronta solo alcune colonne, cercate per nome e altrimenti per posizione.
    static func stesseColonne(_ nomi: [String], _ trovata: Tabella, _ attesa: Tabella, decimali: Int?) -> Bool {
        guard !trovata.troncata, let attese = proietta(attesa, sulle: nomi) else { return false }
        func uguali(_ righe: [[ValoreSQL]]) -> Bool {
            Confronto.stesseRighe(decimali.map { arrotonda(righe, $0) } ?? righe, attese)
        }
        if let righe = proietta(trovata, sulle: nomi), uguali(righe) { return true }
        let posizioni = nomi.compactMap { attesa.colonne.firstIndex(of: $0) }
        guard trovata.colonne.count == attesa.colonne.count else { return false }
        return uguali(trovata.righe.map { riga in posizioni.map { riga[$0] } })
    }

    private static func proietta(_ tabella: Tabella, sulle nomi: [String]) -> [[ValoreSQL]]? {
        var posizioni: [Int] = []
        for nome in nomi {
            let trovate = tabella.colonne.indices.filter { uguali(tabella.colonne[$0], nome) }
            guard trovate.count == 1 else { return nil }
            posizioni.append(trovate[0])
        }
        return tabella.righe.map { riga in posizioni.map { riga[$0] } }
    }
}
