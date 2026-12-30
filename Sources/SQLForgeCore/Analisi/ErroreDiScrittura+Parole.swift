import Foundation

/// Parole di SQL scritte male, ripetute, usate come nomi o nel comando sbagliato.
extension ErroreDiScrittura {
    /// «FROM FROM», «10 10»: la stessa parola o lo stesso valore due volte.
    func ripetizione(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        // «WITH WITH a AS»: SQLite legge il secondo WITH come il nome della CTE.
        if prima.e("WITH"), caso.elemento(punto - 2)?.e("WITH") == true { return "WITH è scritto due volte di seguito." }
        // In «clienti c c.id» la seconda c comincia un confronto.
        let parola = qui.tipo == .parolaChiave || qui.tipo == .nome && caso.elemento(punto + 1)?.tipo != .punto
        guard qui.tipo == prima.tipo, uguali(qui.testo, prima.testo),
              parola && caso.clausola(punto) != "SET" || qui.tipo == .numero || qui.tipo == .testo else { return nil }
        return "\(parola ? "" : "Il valore ")\(qui.testo) è scritto due volte di seguito."
    }

    static let funzioni: Set<String> = [
        "COUNT", "SUM", "AVG", "MIN", "MAX", "ROUND", "COALESCE", "IFNULL", "NULLIF", "LENGTH", "UPPER", "LOWER", "TRIM", "SUBSTR",
        "STRFTIME", "JULIANDAY", "ROW_NUMBER", "RANK", "DENSE_RANK", "GROUP_CONCAT",
    ]

    /// «SUM scorte»: senza parentesi SQLite legge SUM come il nome di una colonna.
    var funzioneSenzaParentesi: String? {
        for i in comando.indices.dropLast() where i < punto && comando[i].tipo == .nome && Self.funzioni.contains(comando[i].maiuscolo) {
            let introdotta = caso.elemento(i - 1).map {
                [.virgola, .apre, .operatore].contains($0.tipo) || $0.tipo == .parolaChiave && !$0.e("AS")
            } ?? false
            guard introdotta, !caso.nomiDati.contains(where: { uguali($0, comando[i].testo) }) else { continue }
            let dopo = comando[i + 1], argomento: String
            if dopo.testo == "*" { argomento = "*" } else {
                guard dopo.eNome || dopo.tipo == .numero || dopo.tipo == .testo || dopo.e("DISTINCT") || dopo.e("CASE") else { continue }
                // «COUNT DISTINCT citta»
                let distinto = dopo.e("DISTINCT"), colonna = distinto ? i + 2 : i + 1
                argomento = (distinto ? "DISTINCT " : "")
                    + (caso.elemento(colonna)?.eNome == true && caso.elemento(colonna + 1)?.tipo != .apre ? caso.riferimento(colonna) : "…")
            }
            return "\(comando[i].testo) vuole le parentesi: \(comando[i].testo)(\(argomento))."
        }
        return nil
    }

    /// «o id» al posto di «o.id».
    func puntoMancante(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.eNome, prima.eNome, caso.elemento(punto - 2)?.tipo != .punto, caso.elemento(punto - 2)?.e("AS") != true,
              ![.punto, .apre].contains(caso.elemento(punto + 1)?.tipo), caso.precedeUnPunto(prima.nomePulito), !["FROM", "JOIN"].contains(caso.clausola(punto)) else { return nil }
        return "Fra \(prima.testo) e \(qui.testo) manca il punto: \(prima.testo).\(qui.testo)."
    }

    /// «LEFT JON ordini o»: SQLite aspetta JOIN e si ferma qualche elemento dopo.
    func collegamento(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard let i = (max(1, punto - 2)...punto).last(where: {
            comando[$0].tipo == .nome && ["LEFT", "INNER", "CROSS", "OUTER"].contains(comando[$0 - 1].maiuscolo)
        }) else { return nil }
        return Self.piuSimile(comando[i].testo, ["JOIN"]).map { "Forse volevi scrivere \($0), non \(comando[i].testo)." }
            ?? "Dopo \(comando[i - 1].maiuscolo) manca JOIN."
    }

    /// Una parola di SQL usata come nome di una colonna, di una tabella o di un oggetto.
    func nomeRiservato(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.tipo == .parolaChiave else { return nil }
        let riservata = "\(qui.testo) è una parola riservata di SQL. Come nome scegline un altro."
        if qui.e("ORDER") || qui.e("GROUP") {
            guard let dopo = caso.elemento(punto + 1) else { return riservata }
            let alPostoDiUnNome = prima.e("AS") || prima.e("TABLE") || prima.e("SELECT") || [.virgola, .apre, .punto].contains(prima.tipo)
            return !dopo.e("BY") && (alPostoDiUnNome || !dopo.eNome) ? riservata : nil
        }
        let vincoli: Set<String> = ["PRIMARY", "FOREIGN", "UNIQUE", "CHECK", "CONSTRAINT", "NOT", "NULL", "SELECT", "DEFAULT", "REFERENCES"]
        if prima.e("AS") {
            // «prezzo AS FROM prodotti»: manca il nome. «prezzo AS from FROM prodotti»: il nome è from.
            let seguono: Set<String> = ["ON", "AS", "JOIN", "LEFT", "INNER", "CROSS", "UNION", "EXCEPT", "INTERSECT"]
            guard Self.rango(qui.maiuscolo) != nil || seguono.contains(qui.maiuscolo) else { return riservata }
            let dopo = caso.elemento(punto + 1)
            return dopo == nil || dopo?.tipo == .virgola || Self.rango(dopo?.maiuscolo ?? "") != nil ? riservata : nil
        }
        guard caso.verbo == "CREATE", comando.count > 1, comando[1].e("TABLE") else { return nil }
        if prima.e("TABLE") { return riservata }
        // Il nome di una colonna.
        let inElenco = caso.aperte(prima: punto).count == 1 && (prima.tipo == .apre || prima.tipo == .virgola)
        return inElenco && !vincoli.contains(qui.maiuscolo) && caso.elemento(punto + 1)?.eNome == true ? riservata : nil
    }

    private static let mancaValues = "Prima dei valori manca VALUES."

    /// Ciò che ciascun comando vuole subito dopo le sue prime parole.
    func parolaDelComando(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if qui.e("DISTINCT") { return distinct(prima) }
        if qui.tipo == .apre {
            if caso.verbo == "INSERT", prima.tipo == .chiude {
                return comando[..<punto].contains { $0.e("VALUES") } ? "Fra un gruppo di valori e il seguente va una virgola."
                    : Self.mancaValues
            }
            if prima.e("OVER"), let funzione = caso.elemento(punto - 2), funzione.eNome {
                return "Prima di OVER servono le parentesi della funzione: \(funzione.testo)()."
            }
        }
        // «INSERT INTO clienti (90, 'Zoe')»
        if prima.tipo == .apre, qui.tipo == .numero || qui.tipo == .testo, caso.elemento(punto - 3)?.e("INTO") == true { return Self.mancaValues }
        if qui.e("DESC") || qui.e("ASC"), prima.e("DESC") || prima.e("ASC") { return "Scrivi ASC oppure DESC, non tutti e due." }
        if prima.e("USING"), qui.tipo != .apre { return "Dopo USING la colonna va fra parentesi: USING (\(qui.testo))." }
        if prima.e("DESC") || prima.e("ASC"), let precedente = caso.elemento(punto - 2), precedente.e("BY") || precedente.tipo == .virgola {
            return "\(prima.maiuscolo) si scrive dopo la colonna."
        }
        // Una parola scritta male, come FORM o INT, ha già la sua spiegazione.
        guard qui.eNome, parolaScrittaMale(qui, prima) == nil else { return nil }
        if prima.e("CHECK") { return "Dopo CHECK la condizione va fra parentesi." }
        let nome = qui.testo
        switch caso.verbo {
        case "CREATE" where prima.e("CREATE"), "DROP" where prima.e("DROP"): return "Dopo \(prima.maiuscolo) va TABLE, VIEW oppure INDEX."
        case "EXPLAIN" where punto < 4: return "Dopo EXPLAIN QUERY PLAN va una query intera, che comincia con SELECT."
        case "DELETE" where prima.e("DELETE"):
            return comando.contains { $0.e("FROM") } ? "DELETE elimina righe intere: dopo DELETE va subito FROM." : "Dopo DELETE manca FROM."
        case "INSERT" where prima.e("INSERT"): return "Dopo INSERT manca INTO."
        case "INSERT" where caso.elemento(punto - 2)?.e("INTO") == true:
            // «INSERT INTO clienti c (id, nome)»
            let segue = caso.elemento(punto + 1)
            return segue?.tipo == .apre || segue?.e("VALUES") == true || segue?.e("SELECT") == true
                ? "Dopo INSERT INTO basta il nome della tabella: togli \(nome)." : "Dopo il nome della tabella le colonne vanno fra parentesi."
        case "UPDATE" where punto == 2: return "Dopo il nome della tabella manca SET."
        case "CREATE":
            if prima.e("KEY"), caso.elemento(punto - 2)?.e("FOREIGN") == true {
                return "Dopo FOREIGN KEY la colonna va fra parentesi."
            }
            if caso.elemento(punto - 2)?.e("REFERENCES") == true, !eTipo(punto + 1) {
                return "La colonna della tabella collegata va fra parentesi: \(prima.testo)(\(nome))."
            }
            guard caso.aperte(prima: punto).isEmpty else { return nil }
            if comando[..<punto].contains(where: { $0.e("INDEX") }) {
                return comando[..<punto].contains { $0.e("ON") } ? "Le colonne dell’indice vanno fra parentesi."
                    : "Dopo il nome dell’indice manca ON."
            }
            return comando[..<punto].contains { $0.e("TABLE") } ? "Le colonne della tabella vanno fra parentesi." : nil
        default: return nil
        }
    }

    /// DISTINCT fuori posto: in «COUNT(citta DISTINCT)» e «COUNT(citta) DISTINCT» va prima della colonna, non dopo SELECT.
    func distinct(_ prima: TokenSQL) -> String {
        let aperta = prima.tipo == .chiude ? caso.apertura(di: punto - 1) : caso.aperte(prima: punto).last
        guard let aperta, let funzione = caso.elemento(aperta - 1), ["COUNT", "SUM", "AVG", "MIN", "MAX", "GROUP_CONCAT"].contains(funzione.maiuscolo)
        else { return "DISTINCT si scrive una volta sola, subito dopo SELECT." }
        let colonna = caso.elemento(aperta + 1)?.eNome == true ? caso.riferimento(aperta + 1) : "…"
        return "DISTINCT va subito dopo la parentesi: \(funzione.testo)(DISTINCT \(colonna))."
    }

    /// Le parole che si possono riconoscere anche con una lettera sbagliata.
    private static let parole = [
        "SELECT", "DISTINCT", "FROM", "WHERE", "GROUP", "ORDER", "HAVING", "LIMIT", "JOIN", "INNER", "LEFT", "AND", "LIKE",
        "BETWEEN", "NULL", "EXISTS", "CASE", "WHEN", "THEN", "ELSE", "END", "DESC", "ASC", "UNION", "EXCEPT", "INTERSECT",
        "INTO", "VALUES", "SET", "TABLE", "VIEW", "INDEX", "PRIMARY", "FOREIGN", "REFERENCES", "UNIQUE", "CHECK", "CONSTRAINT", "DEFAULT",
        "TRANSACTION", "PARTITION", "OVER", "ROWS", "NOT",
    ]

    /// Un nome inatteso che somiglia a una parola di SQL. Spesso SQLite si ferma sull'elemento dopo: in
    /// «SELECT nome FORM prodotti» legge FORM come il nome dato alla colonna.
    func parolaScrittaMale(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        var sospetti = [punto]
        let introducono: Set<String> = ["FROM", "JOIN", "INTO", "UPDATE", "TABLE", "VIEW", "INDEX", "AS"]
        if let precedente = caso.elemento(punto - 2), precedente.tipo != .punto, !introducono.contains(precedente.maiuscolo) {
            sospetti.append(punto - 1)
        }
        // «LEFT JOUN ordini ON»: la parola sbagliata è due elementi più indietro.
        if qui.e("ON"), punto >= 2 { sospetti.append(punto - 2) }
        for i in sospetti where comando[i].tipo == .nome {
            guard let parola = parolaSimile(i) else { continue }
            return "Forse volevi scrivere \(parola)" + (uguali(comando[i].testo, "non") ? "." : ", non \(comando[i].testo).")
        }
        return nil
    }

    func parolaSimile(_ i: Int) -> String? {
        let testo = comando[i].testo, condizione = caso.inCondizione(i)
        if condizione, !caso.precedeUnPunto(testo) {
            if ["e", "ed"].contains(testo.lowercased()) { return "AND" }
            if ["o", "oppure"].contains(testo.lowercased()) { return "OR" }
        }
        if testo.lowercased() == "dove", ["FROM", "JOIN", "ON", "SET"].contains(caso.clausola(i)) { return "WHERE" }
        // I nomi dell'archivio, e quelli usati anche altrove nel comando, sono giusti così.
        let noti = caso.scenario?.tabelle.flatMap { [$0.nome] + $0.campi } ?? []
        guard testo.count >= 2, !noti.contains(where: { uguali($0, testo) }),
              comando.filter({ $0.eNome && uguali($0.nomePulito, testo) }).count == 1 else { return nil }
        let dopo = caso.elemento(i + 1), finestra = caso.inOver(i)
        if caso.elemento(i - 1)?.e("UNION") == true { return Self.piuSimile(testo, ["ALL"]) }
        // «FROM clienti EXPECT SELECT nome FROM prodotti»: fra due query c'è soltanto una di queste parole.
        if dopo?.e("SELECT") == true, let unione = SpiegatoreErrori.piuSimile(testo, ["UNION", "EXCEPT", "INTERSECT"], distanza: 2) { return unione }
        let parole = Self.parole.filter { parola in
            switch parola {
            case "AND": return condizione
            case "ASC", "DESC": return finestra || caso.clausola(i) == "ORDER"
            case "SET": return caso.verbo == "UPDATE"
            case "INTO": return caso.verbo == "INSERT"
            case "WHEN", "THEN", "ELSE", "END": return comando[..<i].contains { $0.e("CASE") }
            case "NOT": return ["IN", "LIKE", "BETWEEN", "EXISTS", "NULL"].contains(dopo?.maiuscolo)
            case "OVER": return dopo?.tipo == .apre
            case "ROWS": return finestra
            default: return testo.count >= 3
            }
        }
        return Self.piuSimile(testo, parole)
    }

    /// Più severo che per i nomi dell'archivio: una parola di SQL si riconosce se cambia una lettera sola,
    /// due quando è lunga.
    static func piuSimile(_ testo: String, _ parole: [String]) -> String? {
        SpiegatoreErrori.piuSimile(testo, parole, distanza: testo.count < 7 ? 1 : 2)
    }

    /// «citta = Reggio Emilia»: più parole di seguito dopo un confronto sono un testo.
    func testoSenzaApici(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard prima.tipo == .nome, !creaTabella, caso.attendeUnValore(punto - 1),
              !caso.citate.contains(where: { $0.tabella.haCampo(prima.testo) }) else { return nil }
        let testo = caso.testoContinuo(da: punto - 1)
        return testo == prima.testo ? nil : "Se è un testo, scrivilo fra apici singoli: \(testoSQL(testo))."
    }
}
