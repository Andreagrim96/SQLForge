import Foundation

/// L’ordine delle parti di un comando, le query fra parentesi, le modifiche e la creazione di tabelle.
extension ErroreDiScrittura {
    // MARK: Modifiche e strutture

    /// UPDATE e DELETE cambiano una tabella sola, chiamata con il suo nome.
    func tabellaDaModificare(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        let dopo = caso.elemento(punto + 1)
        if qui.tipo == .parolaChiave, ["FROM", "INTO", "TABLE"].contains(qui.maiuscolo), dopo?.eNome == true,
           prima.e("UPDATE") || prima.e("INTO") || prima.e("FROM") {
            return "Dopo \(prima.maiuscolo) va subito il nome della tabella: togli \(qui.testo)."
        }
        if caso.verbo == "INSERT", qui.e("SET") {
            return "SET si usa con UPDATE. Con INSERT scrivi le colonne fra parentesi, poi VALUES e i valori."
        }
        if caso.verbo == "UPDATE", caso.clausola(punto) == "SET" {
            if let aperta = caso.aperte(prima: punto).last, caso.elemento(aperta - 1)?.e("SET") == true, qui.testo == "=" {
                return "Dopo SET non servono parentesi."
            }
            if qui.tipo == .punto, let dopo, dopo.eNome, let precedente = caso.elemento(punto - 2), precedente.e("SET") || precedente.tipo == .virgola {
                return "Dopo SET scrivi soltanto il nome della colonna: \(dopo.testo)."
            }
            // «SET email IS NULL», «SET email = IS NULL», «SET email IS 'ada@example.org'»
            if qui.e("IS") || qui.e("NULL"), let colonna = caso.elemento(prima.testo == "=" ? punto - 2 : punto - 1), colonna.eNome {
                let valore = qui.e("IS") ? punto + 1 : punto
                if let nuovo = caso.elemento(valore), nuovo.tipo == .testo || nuovo.tipo == .numero { return "In SET il nuovo valore va dopo =: \(colonna.testo) = \(nuovo.testo)." }
                return "Per togliere un dato scrivi \(colonna.testo) = NULL."
            }
        }
        guard ["UPDATE", "DELETE"].contains(caso.verbo), punto == (caso.verbo == "UPDATE" ? 2 : 3), prima.eNome else { return nil }
        if qui.tipo == .virgola || ["JOIN", "LEFT", "INNER"].contains(qui.maiuscolo) {
            return "\(caso.verbo) cambia una tabella sola. Per scegliere le righe in base a un’altra usa WHERE con una query fra parentesi."
        }
        // «DELETE FROM clienti c WHERE …»
        let modifica = caso.verbo == "UPDATE"
        guard qui.eNome, dopo?.maiuscolo ?? "WHERE" == (modifica ? "SET" : "WHERE") else { return nil }
        return caso.eTabella(qui.nomePulito) ? "\(caso.verbo) cambia una tabella sola: togli \(qui.testo)."
            : "Per abbreviare il nome della tabella qui serve AS: \(modifica ? "UPDATE" : "DELETE FROM") \(prima.testo) AS \(qui.testo)."
    }

    /// «FROM clienti WHEN citta = 'Roma'», «FROM clienti AND citta = 'Roma'»: la condizione comincia con un'altra parola.
    func inizioDellaCondizione(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.e("WHEN") || qui.e("AND") || qui.e("OR"), conclude(punto - 1), caso.parteDiCase(punto) == nil,
              !comando[punto...].contains(where: { $0.e("THEN") }) else { return nil }
        if caso.elemento(punto + 1)?.e("SELECT") == true { return Self.dueQuery }
        switch caso.clausola(punto) {
        case "FROM", "SET", "ON": return "La condizione che sceglie le righe comincia con WHERE, non con \(qui.testo)."
        case "JOIN": return "La condizione che collega le due tabelle comincia con ON, non con \(qui.testo)."
        case "GROUP": return "La condizione che sceglie i gruppi comincia con HAVING, non con \(qui.testo)."
        case "WHERE", "HAVING": return "Fra due condizioni scrivi AND oppure OR, non \(qui.testo)."
        default: return nil
        }
    }

    func creazione(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if caso.verbo == "CREATE", qui.tipo == .apre, prima.e("AS"), caso.clausola(punto) == nil {
            return "Dopo AS la query si scrive senza parentesi."
        }
        guard creaTabella, let voce = voce(punto) else { return nil }
        if AltriDatabase.numerazione.contains(qui.maiuscolo) {
            let colonna = comando[voce.lowerBound].eNome ? comando[voce.lowerBound].testo : "id"
            return "In SQLite si numera da sola una colonna INTEGER PRIMARY KEY: scrivi \(colonna) INTEGER PRIMARY KEY, senza \(qui.testo)."
        }
        // «FORIGN KEY (cliente_id) REFERENCES …»: per SQLite è il nome di una colonna.
        if comando[voce.lowerBound].tipo == .nome, !eTipo(voce.lowerBound + 1), let parola = parolaSimile(voce.lowerBound),
           Self.regole.contains(parola) || parola == "CONSTRAINT" {
            return "Forse volevi scrivere \(parola), non \(comando[voce.lowerBound].testo)."
        }
        if let testo = regolaPrimaDellaColonna(voce) ?? regolaDellaTabella(qui, prima) ?? parentesiAccantoAllaColonna(qui, prima, voce) { return testo }
        if qui.e("NOTNULL") { return "NOT NULL si scrive in due parole." }
        if qui.e("AUTOINCREMENT") { return "AUTOINCREMENT va soltanto dopo INTEGER PRIMARY KEY." }
        if qui.e("FOREIGN"), prima.tipo != .virgola, prima.tipo != .apre {
            return caso.elemento(punto + 2)?.tipo == .apre ? "Forse manca una virgola prima di FOREIGN KEY."
                : "Accanto alla colonna basta REFERENCES, senza FOREIGN KEY."
        }
        // «FOREIGN KEY (cliente_id) clienti(id)», «FOREIGN KEY (cliente_id), …»
        if prima.tipo == .chiude, let aperta = caso.apertura(di: punto - 1), aperta > 1, comando[aperta - 1].e("KEY"), comando[aperta - 2].e("FOREIGN"),
           parolaScrittaMale(qui, prima) == nil {
            return qui.eNome ? "Prima di \(qui.testo) manca REFERENCES."
                : "Dopo FOREIGN KEY \(caso.scritto(aperta..<punto)) va REFERENCES, con la tabella collegata."
        }
        // «REFERENCES clienti.id»
        if qui.tipo == .punto, caso.elemento(punto - 2)?.e("REFERENCES") == true, let colonna = caso.elemento(punto + 1), colonna.eNome {
            return "La colonna della tabella collegata va fra parentesi: \(prima.testo)(\(colonna.testo))."
        }
        return nil
    }

    private static let regole: Set<String> = ["PRIMARY", "UNIQUE", "FOREIGN", "CHECK"]
    private static let inFondo = "Le regole che riguardano la tabella vanno in fondo, dopo tutte le colonne"
    private static let primaIlNome = "Prima vanno il nome e il tipo della colonna, poi la regola: "

    /// I tipi più comuni di una colonna. Per SQLite sono nomi come gli altri.
    static let tipi: Set<String> = [
        "INTEGER", "INT", "BIGINT", "SMALLINT", "TEXT", "VARCHAR", "CHAR", "STRING", "REAL", "FLOAT", "DOUBLE", "NUMERIC", "DECIMAL",
        "DATE", "DATETIME", "TIMESTAMP", "TIME", "BOOLEAN", "BOOL", "BLOB",
    ]

    func eTipo(_ i: Int) -> Bool { caso.elemento(i).map { $0.eNome && Self.tipi.contains($0.maiuscolo) } ?? false }

    /// La colonna o la regola di CREATE TABLE in cui si trova la posizione `i`, senza le virgole attorno.
    private func voce(_ i: Int) -> Range<Int>? {
        guard let aperta = caso.aperte(prima: i).first else { return nil }
        func separa(_ j: Int) -> Bool { comando[j].profondita <= comando[aperta].profondita || comando[j].tipo == .virgola && comando[j].profondita == comando[aperta].profondita + 1 }
        return comando.indices[..<i].last(where: separa)! + 1..<(comando.indices[i...].first(where: separa) ?? comando.count)
    }

    /// «UNIQUE nome TEXT NOT NULL», «PRIMARY KEY (id) INTEGER», «NOT NULL nome TEXT»: la regola prima della colonna.
    private func regolaPrimaDellaColonna(_ voce: Range<Int>) -> String? {
        var i = voce.lowerBound, regole: [String] = []
        while let parola = caso.elemento(i), let dopo = caso.elemento(i + 1) {
            if parola.e("UNIQUE") { regole.append("UNIQUE") } else if parola.e("PRIMARY"), dopo.e("KEY") { regole.append("PRIMARY KEY") }
            else if parola.e("NOT"), dopo.e("NULL") { regole.append("NOT NULL") } else if !parola.e("FOREIGN") || !dopo.e("KEY") { break }
            i += parola.e("UNIQUE") ? 1 : 2
        }
        let sola = caso.elemento(i)?.tipo == .apre && caso.elemento(i + 2)?.tipo == .chiude, nome = sola ? i + 1 : i, tipo = sola ? i + 3 : i + 1
        guard i > voce.lowerBound, tipo < voce.upperBound, comando[nome].eNome, eTipo(tipo) else { return nil }
        return Self.primaIlNome + ([comando[nome].testo, caso.scritto(tipo..<voce.upperBound)] + regole).joined(separator: " ") + "."
    }

    /// «PRIMARY KEY corso_id, persona_id», «UNIQUE nome», «PRIMARY KEY (id), nome TEXT», «PRIMARY KEY (corso_id), persona_id»
    private func regolaDellaTabella(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        // Una tabella non può cominciare con una regola.
        if prima.tipo == .apre, Self.regole.contains(qui.maiuscolo) || qui.e("CONSTRAINT") { return Self.inFondo + "." }
        // La regola in corso, oppure quella prima della virgola.
        guard caso.aperte(prima: punto).count == 1, let voce = voce(prima.tipo == .virgola ? punto - 1 : punto) else { return nil }
        let introduce = comando[voce.lowerBound], inizio = introduce.e("CONSTRAINT") ? voce.lowerBound + 2 : voce.lowerBound
        guard inizio < punto, comando[inizio].tipo == .parolaChiave, Self.regole.contains(comando[inizio].maiuscolo) else { return nil }
        let nome = comando[inizio].maiuscolo + (comando[inizio + 1].e("KEY") ? " KEY" : ""), chiave = comando[inizio].e("PRIMARY") || comando[inizio].e("UNIQUE")
        // Da qui in poi soltanto nomi separati da virgole.
        var colonne: [String] = [], i = qui.tipo == .apre ? punto + 1 : punto
        while let colonna = caso.elemento(i), colonna.eNome, [.virgola, .chiude].contains(caso.elemento(i + 1)?.tipo) {
            colonne.append(colonna.testo)
            i += 2
        }
        guard let aperta = comando[inizio..<punto].firstIndex(where: { $0.tipo == .apre }) else {
            guard chiave, qui.eNome, prima.e("KEY") || prima.e("UNIQUE") else { return nil }
            return "Dopo \(nome) le colonne vanno fra parentesi: \(nome) (\((colonne.isEmpty ? [qui.testo] : colonne).joined(separator: ", ")))."
        }
        guard prima.tipo == .virgola || caso.chiusura(di: aperta) == punto - 1 && !comando[inizio].e("FOREIGN") else { return nil }
        let definita = comando[..<voce.lowerBound].contains { $0.profondita == introduce.profondita && uguali($0.nomePulito, colonne.first ?? "") }
        if chiave, definita, let chiusa = caso.chiusura(di: aperta) {
            let tutte = comando[aperta..<chiusa].filter(\.eNome).map(\.testo) + colonne
            return "Le colonne di \(nome) vanno tutte fra le stesse parentesi: \(nome) (\(tutte.joined(separator: ", ")))."
        }
        guard qui.eNome, eTipo(punto + 1) || !eTipo(punto) && parolaScrittaMale(qui, prima) == nil else { return nil }
        return Self.inFondo + ": scrivi \(qui.testo) prima di \(introduce.e("CONSTRAINT") ? "CONSTRAINT" : nome)."
    }

    /// «nome TEXT UNIQUE (nome)», «quota REAL PRIMARY KEY (corso_id, persona_id)», «INTEGER PRIMARY KEY (id)», «(corso_id, persona_id) PRIMARY KEY»
    private func parentesiAccantoAllaColonna(_ qui: TokenSQL, _ prima: TokenSQL, _ voce: Range<Int>) -> String? {
        guard qui.tipo == .apre, caso.aperte(prima: punto).count == 1 else { return nil }
        if prima.tipo == .apre { return "Prima delle colonne va una parentesi sola: togli questa." }
        guard let chiusa = caso.chiusura(di: punto) else { return nil }
        let parentesi = caso.scritto(punto..<chiusa + 1), sola = chiusa == punto + 2 && comando[punto + 1].eNome
        if punto == voce.lowerBound {
            let nomi = comando[punto + 1..<chiusa].allSatisfy { $0.eNome || $0.tipo == .virgola }
            return "Davanti a questa parentesi va la regola, per esempio "
                + "\(!nomi ? "CHECK" : caso.elemento(chiusa + 1)?.e("UNIQUE") == true ? "UNIQUE" : "PRIMARY KEY") \(parentesi)."
        }
        let chiave = prima.e("KEY") && caso.elemento(punto - 2)?.e("PRIMARY") == true
        guard chiave || prima.e("UNIQUE") else { return nil }
        let regola = chiave ? "PRIMARY KEY" : "UNIQUE", stessa = sola && uguali(comando[punto + 1].nomePulito, comando[voce.lowerBound].nomePulito)
        // «INTEGER PRIMARY KEY (id)»
        if sola, eTipo(voce.lowerBound), !eTipo(voce.lowerBound + 1) { return Self.primaIlNome + "\(comando[punto + 1].testo) \(comando[voce.lowerBound].testo) \(regola)." }
        return stessa ? "Accanto alla colonna basta \(regola): togli \(parentesi)." : "Forse manca una virgola prima di \(regola)."
    }

    /// «CREATE TABLE sedi ()», «VALUES ()»
    func parentesiVuote(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.tipo == .chiude, prima.tipo == .apre else { return nil }
        if caso.elemento(punto - 2)?.e("VALUES") == true { return "Fra le parentesi mancano i valori." }
        return creaTabella && caso.aperte(prima: punto).count == 1 ? "Fra le parentesi mancano le colonne della tabella."
            : "Fra queste parentesi non c’è nulla."
    }

    // MARK: Query, clausole e parentesi

    func queryInterna(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if caso.verbo == "WITH", caso.clausola(punto) == nil {
            // «WITH a AS (…), WITH b AS (…)»: il secondo WITH passa per il nome della CTE.
            if qui.e("WITH") && prima.tipo == .chiude || prima.e("WITH") && punto > 1 {
                return "WITH si scrive una volta sola: fra una CTE e la seguente basta la virgola."
            }
            if qui.testo == "=", prima.eNome { return "Dopo \(prima.testo) va AS, non =." }
            if prima.tipo == .chiude, qui.eNome || Self.rango(qui.maiuscolo) ?? 0 > 0, parolaScrittaMale(qui, prima) == nil {
                return caso.elemento(punto + 1)?.e("AS") == true ? "Fra una CTE e la seguente va una virgola."
                    : "Dopo le CTE la query comincia con SELECT."
            }
        }
        if qui.tipo == .apre, ["UNION", "ALL", "EXCEPT", "INTERSECT"].contains(prima.maiuscolo), caso.elemento(punto + 1)?.e("SELECT") == true {
            return "Dopo \(prima.maiuscolo) la query si scrive senza parentesi."
        }
        if qui.eNome, prima.e("ALL") || prima.e("UNION") || prima.e("EXCEPT") || prima.e("INTERSECT")
            || prima.e("AS") && caso.verbo == "CREATE" && caso.clausola(punto) == nil, parolaScrittaMale(qui, prima) == nil {
            return "Dopo \(prima.maiuscolo) la query comincia con SELECT."
        }
        guard qui.e("SELECT") else { return nil }
        if conclude(punto - 1), let aperta = caso.aperte(prima: punto).last, caso.elemento(aperta - 1)?.e("AS") == true {
            return "Prima di questo SELECT manca la parentesi che chiude la CTE."
        }
        if prima.e("AS"), caso.verbo == "WITH" { return "La query di una CTE va scritta fra parentesi." }
        if prima.tipo == .operatore || ["EXISTS", "IN", "FROM", "JOIN"].contains(prima.maiuscolo) {
            return "Una query dentro un’altra va scritta fra parentesi."
        }
        if prima.tipo == .apre, caso.elemento(punto - 2)?.e("VALUES") == true {
            return "Per inserire il risultato di una query togli VALUES e le parentesi."
        }
        let creazione = caso.verbo == "CREATE" && !comando[..<punto].contains { $0.e("AS") }
        if creazione, prima.eNome { return "Dopo \(prima.testo) manca AS." }
        guard prima.tipo == .apre, let nome = caso.elemento(punto - 2), nome.eNome else { return nil }
        if creazione { return "Dopo \(nome.testo) manca AS." }
        if caso.verbo == "WITH", let introduce = caso.elemento(punto - 3),
           introduce.e("WITH") || introduce.tipo == .virgola && caso.clausola(punto - 2) == nil {
            return "Dopo \(nome.testo) manca AS."
        }
        if caso.elemento(punto - 3)?.e("INTO") == true { return "Dopo la tabella la query si scrive senza parentesi." }
        if let parola = Self.piuSimile(nome.testo, ["EXISTS"]) { return "Forse volevi scrivere \(parola), non \(nome.testo)." }
        // «prezzo (SELECT …)»: SQLite legge prezzo come il nome di una funzione.
        return caso.inCondizione(punto - 2) && !Self.funzioni.contains(nome.maiuscolo)
            ? "Fra \(nome.testo) e la query fra parentesi manca un confronto, per esempio =."
            : "Una query dentro una funzione vuole parentesi sue, oltre a quelle della funzione."
    }

    private static let ordine = ["SELECT", "FROM", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT"]

    /// «GROUP BY» e «ORDER BY» sono fatte di due parole.
    static func intera(_ clausola: String) -> String { ["GROUP", "ORDER"].contains(clausola) ? clausola + " BY" : clausola }

    /// La posizione di una clausola nell'ordine in cui vanno scritte.
    static func rango(_ parola: String) -> Int? { ordine.firstIndex(of: parola) }

    func clausole(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.tipo == .parolaChiave else { return nil }
        if caso.verbo == "UPDATE" {
            let set = comando[..<punto].contains { $0.e("SET") }
            if qui.e("SET"), set { return "SET si scrive una volta sola: separa le colonne con una virgola." }
            if qui.e("WHERE"), !set { return "In UPDATE scrivi prima SET con i nuovi valori, poi WHERE." }
            if qui.e("WHERE"), let colonna = caso.elemento(punto - 1), colonna.eNome, let prima = caso.elemento(punto - 2),
               prima.e("SET") || prima.tipo == .virgola { return "Dopo \(colonna.testo) mancano = e il nuovo valore." }
        }
        let precedenti = caso.parole(caso.query(attornoA: punto)).filter { $0.posizione < punto }.map(\.testo)
        if ["JOIN", "LEFT", "INNER"].contains(qui.maiuscolo),
           let dopo = precedenti.first(where: { ["WHERE", "GROUP", "HAVING", "ORDER", "LIMIT"].contains($0) }) {
            return "I collegamenti con JOIN vanno prima di \(Self.intera(dopo)), subito dopo FROM."
        }
        if qui.e("PARTITION"), comando[..<punto].last(where: { $0.tipo == .parolaChiave })?.e("BY") == true {
            return "Dentro OVER scrivi prima PARTITION BY, poi ORDER BY."
        }
        if let rango = Self.rango(qui.maiuscolo), rango > 0 {
            func precedenti(_ i: Int) -> [Int] {
                caso.parole(caso.query(attornoA: i)).filter { $0.posizione < i }.compactMap { Self.rango($0.testo) }
            }
            let fuoriPosto = { (elenco: [Int]) in elenco.contains { $0 >= rango } }
            let interne = precedenti(punto), aperte = caso.aperte(prima: punto)
            let nome = Self.intera(qui.maiuscolo)
            guard fuoriPosto(interne) else { return nil }
            if let ultima = aperte.last, !fuoriPosto(precedenti(ultima)) {
                return "Forse prima di \(nome) manca la parentesi che chiude la query interna."
            }
            guard interne.contains(rango) else {
                // «GROUP BY citta WHERE COUNT(*) > 1»
                if qui.e("WHERE"), interne.contains(3), comando[punto...].contains(where: { ["COUNT", "SUM", "AVG", "MIN", "MAX"].contains($0.maiuscolo) }) {
                    return "Per filtrare i gruppi scrivi HAVING, non WHERE."
                }
                return "Le parti di una query vanno in quest’ordine: SELECT, FROM, WHERE, GROUP BY, HAVING, ORDER BY, LIMIT."
            }
            switch qui.maiuscolo {
            case "WHERE", "HAVING": return "\(nome) compare due volte: unisci le condizioni con AND oppure OR."
            case "ORDER", "GROUP": return "\(nome) compare due volte: scrivi le colonne in un solo \(nome), separate da virgole."
            case "FROM": return "FROM compare due volte: per leggere un’altra tabella usa JOIN."
            default: return "\(nome) compare due volte."
            }
        }
        return nil
    }

    /// «COUNT(* AS n»: dentro le parentesi di una funzione, o di un elenco, non può cominciare un'altra parte della query.
    func parentesiNonChiusa(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if prima.tipo == .apre, !qui.e("SELECT"), !qui.e("WITH"), parolaScrittaMale(qui, prima) == nil,
           let introduce = caso.elemento(punto - 2), introduce.e("EXISTS") || introduce.e("AS") && caso.verbo == "WITH" {
            return Self.senzaSelect
        }
        guard !creaTabella else { return nil }
        let fuori: Set<String> = ["AS", "OVER", "FROM", "JOIN", "ON", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "VALUES"]
        for aperta in caso.aperte(prima: punto).reversed() {
            guard let dopo = caso.elemento(aperta + 1), !dopo.e("SELECT"), !dopo.e("WITH") else { return nil }
            let introduce = caso.elemento(aperta - 1), nome = introduce?.maiuscolo ?? ""
            guard !["FROM", "JOIN", "TRIM", "SUBSTRING"].contains(nome) else { continue }
            // «CAST(prezzo, REAL)», «CAST(prezzo TO REAL)»
            if nome == "CAST", !comando[aperta..<punto].contains(where: { $0.e("AS") }), !qui.e("AS") {
                return "CAST si scrive con AS e il tipo, per esempio CAST(\(caso.riferimento(aperta + 1)) AS REAL)."
            }
            if nome == "OVER", dopo.e("GROUP") { return "Dentro OVER i gruppi si indicano con PARTITION BY, non con GROUP BY." }
            // ORDER BY può stare dentro OVER e, nelle versioni recenti, dentro GROUP_CONCAT.
            let ammesse: Set<String> = nome == "CAST" ? ["AS"] : nome == "OVER" || nome == "GROUP_CONCAT" ? ["ORDER"] : []
            guard let i = ((aperta + 1)...punto).first(where: { i in
                comando[i].tipo == .parolaChiave && comando[i].profondita == comando[aperta].profondita + 1
                    && fuori.subtracting(ammesse).contains(comando[i].maiuscolo)
            }) else { continue }
            if nome == "EXTRACT" { return "SQLite non ha EXTRACT. L’anno di una data si ricava con strftime('%Y', data)." }
            // Se la parentesi è chiusa e contiene FROM, doveva essere una query.
            if comando[i].e("FROM"), introduce?.eNome != true, caso.chiusura(di: aperta) != nil { return Self.senzaSelect }
            return "Prima di \(Self.intera(comando[i].maiuscolo)) manca una parentesi chiusa."
        }
        let conteggio = prima.testo == "*" && caso.elemento(punto - 2)?.tipo == .apre && caso.elemento(punto - 3)?.maiuscolo == "COUNT"
        return conteggio && qui.tipo != .chiude ? "Dopo COUNT(* manca la parentesi chiusa." : nil
    }

    private static let senzaSelect = "La query fra parentesi comincia con SELECT."

    var creaTabella: Bool { caso.verbo == "CREATE" && comando.contains { $0.e("TABLE") } }

    func parentesiInPiu(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        qui.tipo == .chiude && caso.aperte(prima: punto).isEmpty ? "Questa parentesi chiusa è di troppo: nessuna è aperta." : nil
    }
}
