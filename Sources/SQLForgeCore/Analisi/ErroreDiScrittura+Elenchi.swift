import Foundation

/// Virgole che mancano, che avanzano o che stanno al posto di altro.
extension ErroreDiScrittura {
    /// Vero se nella posizione `i` si sta scrivendo un elenco separato da virgole: colonne, valori o assegnazioni.
    private func inElenco(_ i: Int) -> Bool {
        guard caso.parteDiCase(i) == nil else { return false }
        if let aperta = caso.aperte(prima: i).last, let dopo = caso.elemento(aperta + 1), !dopo.e("SELECT"), !dopo.e("WITH") {
            let introduce = caso.elemento(aperta - 1)
            return introduce?.eNome == true || introduce?.tipo == .virgola || ["IN", "VALUES", "KEY"].contains(introduce?.maiuscolo)
        }
        return ["SELECT", "GROUP", "ORDER", "SET"].contains(caso.clausola(i))
    }

    /// «ORDER BY citta e nome», «IN ('Bari' o 'Roma')»: una congiunzione al posto della virgola.
    func congiunzione(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        let parole: Set<String> = ["E", "ED", "O", "OPPURE", "POI"]
        // In «SELECT nome e citta» la e passa per un alias, e SQLite si ferma sull'elemento dopo.
        for i in [punto, punto - 1] where inElenco(i) && conclude(i - 1) && !caso.precedeUnPunto(comando[i].testo) {
            let ordinati = comando[i].e("THEN") && ["GROUP", "ORDER"].contains(caso.clausola(i))
            guard ordinati || comando[i].tipo == .nome && parole.contains(comando[i].maiuscolo), let dopo = caso.elemento(i + 1),
                  dopo.eNome || [.numero, .testo, .apre].contains(dopo.tipo) else { continue }
            return "Gli elementi di un elenco si separano con la virgola, non con \(comando[i].testo)."
        }
        return nil
    }

    func numeri(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        func attaccati(_ i: Int) -> Bool { comando[i].intervallo.upperBound == comando[i + 1].intervallo.lowerBound }
        if qui.tipo == .numero, prima.tipo == .numero, qui.testo.first == ".", attaccati(punto - 1) {
            return "Scrivi i numeri senza separare le migliaia: 1000000."
        }
        // In «SET prezzo = prezzo * 1,1» la virgola può separare due colonne: SQLite si ferma sul numero dopo.
        let virgola = qui.tipo == .numero ? punto - 1 : punto
        guard comando[virgola].tipo == .virgola, let intero = caso.elemento(virgola - 1), intero.tipo == .numero,
              let decimali = caso.elemento(virgola + 1), decimali.tipo == .numero, let precede = caso.elemento(virgola - 2) else { return nil }
        // «BETWEEN 10, 20» è un intervallo scritto male, «BETWEEN 10,5 AND 20» un decimale con la virgola.
        if precede.e("BETWEEN"), caso.elemento(virgola + 2)?.e("AND") != true {
            return "Fra i due limiti di BETWEEN scrivi AND, non una virgola."
        }
        guard precede.tipo == .operatore || precede.e("BETWEEN") || precede.e("AND") else { return nil }
        // «priorita = 1, 2» elenca due valori; «priorita = 1,2» può essere l'una o l'altra cosa.
        let valori = caso.inCondizione(virgola) ? piuValori(dopo: virgola - 2) : nil
        if let valori, !attaccati(virgola - 1) || !attaccati(virgola) { return valori }
        return "I decimali si scrivono con il punto: \(caso.conDecimali(virgola) ?? "\(intero.testo).\(decimali.testo)")." + (valori.map { " " + $0 } ?? "")
    }

    func virgole(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        qui.tipo == .virgola ? virgolaInattesa(prima) : prima.tipo == .virgola ? dopoUnaVirgola(qui) : nil
    }

    private static let diTroppo = "Subito prima c’è una virgola di troppo."

    /// Le parole che continuano un comando: davanti non va mai una virgola.
    private static let proseguono: Set<String> = [
        "FROM", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "JOIN", "LEFT", "INNER", "CROSS", "ON", "UNION", "EXCEPT", "INTERSECT",
        "AND", "OR", "THEN", "ELSE", "END", "IS", "IN", "LIKE", "BETWEEN", "ASC", "DESC", "VALUES", "OVER",
    ]

    /// SQLite si è fermato su una virgola.
    private func virgolaInattesa(_ prima: TokenSQL) -> String? {
        if prima.tipo == .virgola { return Self.diTroppo }
        let dopo = caso.elemento(punto + 1), parte = caso.parteDiCase(punto)
        if parte != nil, ["WHEN", "THEN", "ELSE", "END"].contains(dopo?.maiuscolo) {
            return "Dentro CASE le parti si scrivono di seguito, senza virgole."
        }
        if prima.tipo == .apre || prima.e("SELECT") || prima.e("DISTINCT") || prima.e("BY") || prima.e("SET") {
            return "Questa virgola è di troppo: prima non c’è nulla da separare."
        }
        guard prima.tipo != .operatore, prima.tipo != .parolaChiave || prima.e("NULL") || prima.e("END") else { return nil }
        // «WHERE citta = 'Roma', ORDER BY nome», «WHEN priorita, = 1»
        if let dopo, dopo.tipo == .operatore && dopo.testo != "*" || dopo.tipo == .parolaChiave && Self.proseguono.contains(dopo.maiuscolo) {
            return "La virgola prima di \(Self.intera(dopo.maiuscolo)) è di troppo: toglila."
        }
        if caso.elemento(punto - 2)?.e("BETWEEN") == true { return "Fra i due limiti di BETWEEN scrivi AND, non una virgola." }
        if caso.elemento(punto - 2)?.e("IN") == true { return "Dopo IN l’elenco va fra parentesi." }
        if parte == "THEN" || parte == "ELSE" {
            // «THEN 'alta', 'bassa' END» dimentica ELSE, «ELSE 'bassa', nome FROM» dimentica END.
            let livello = caso.livello(punto)
            let chiude = comando[punto...].first { $0.profondita <= livello && ($0.e("END") || $0.e("FROM") || $0.tipo == .chiude) }
            guard chiude?.e("END") == true else { return nil }
            return parte == "THEN" ? "Dopo il risultato di THEN va un altro WHEN, ELSE oppure END, senza virgole." : "Dopo ELSE va un valore solo."
        }
        let interna = caso.aperte(prima: punto).last.map { caso.elemento($0 + 1)?.e("SELECT") == true } ?? true
        guard parte == "WHEN" || interna && caso.inCondizione(punto), caso.confronta(prima: punto) else { return nil }
        // «citta = 'Bari', 'Torino'» elenca valori, «prezzo > 10, scorte > 5» condizioni.
        return caso.iniziaUnConfronto(punto + 1) ? "Fra due condizioni scrivi AND oppure OR, non una virgola." : piuValori(dopo: punto - 2)
    }

    /// SQLite si è fermato su ciò che segue una virgola.
    private func dopoUnaVirgola(_ qui: TokenSQL) -> String? {
        let clausola = caso.clausola(punto)
        switch qui.tipo == .parolaChiave ? qui.maiuscolo : "" {
        case "SET": return "SET si scrive una volta sola: dopo la virgola va subito la colonna seguente."
        case "DISTINCT": return distinct(comando[punto - 1])
        case "WHEN" where caso.parteDiCase(punto) == nil: return "Prima di WHEN manca CASE."
        case "AS" where caso.verbo != "WITH" || clausola != nil:
            return "AS dà un nome alla colonna scritta subito prima: davanti ad AS non va la virgola."
        case "ORDER" where clausola == "ORDER", "GROUP" where clausola == "GROUP":
            return "\(Self.intera(qui.maiuscolo)) si scrive una volta sola: dopo la virgola va subito la colonna seguente."
        case "FROM" where clausola == "FROM": return "FROM si scrive una volta sola: per leggere un’altra tabella usa JOIN."
        case "AND", "OR", "THEN": return "Dopo la virgola non va \(qui.testo): scrivi subito l’elemento seguente."
        case "SELECT":
            if caso.verbo == "WITH", qui.profondita == comando[0].profondita, clausola == nil, caso.elemento(punto - 2)?.tipo == .chiude {
                return "Dopo l’ultima CTE non va la virgola."
            }
            // «SELECT nome, SELECT prezzo FROM prodotti»: con un solo FROM la query è una sola, a meno che calcoli un totale.
            let from = comando[punto...].filter { $0.e("FROM") && $0.profondita == qui.profondita }.count
            let totale = ["COUNT", "SUM", "AVG", "MIN", "MAX"].contains(caso.elemento(punto + 1)?.maiuscolo)
            return clausola == "SELECT" && from < 2 && !totale ? "SELECT si scrive una volta sola: dopo la virgola va subito la colonna seguente."
                : "Una query dentro un’altra va scritta fra parentesi."
        default: break
        }
        // «VALUES (91, 'Ada', IS NULL)»
        if qui.e("IS") || qui.testo == "=", let aperta = caso.aperte(prima: punto).last, clausola == "VALUES", aperta > 0 {
            return "Fra i valori si scrive soltanto NULL, senza \(qui.testo)."
        }
        let prosegue = qui.tipo == .operatore || qui.tipo == .chiude || qui.tipo == .parolaChiave && Self.proseguono.contains(qui.maiuscolo)
        return prosegue ? Self.diTroppo : nil
    }
}
