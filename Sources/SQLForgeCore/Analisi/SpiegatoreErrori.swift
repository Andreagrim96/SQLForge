import Foundation

/// Un errore SQL raccontato in italiano, con il messaggio originale a disposizione.
public struct SpiegazioneErrore: Hashable, Sendable {
    public let titolo: String
    public let spiegazione: String
    /// Il consiglio della guida agli errori del corso, quando riguarda questo caso.
    public let consiglio: Voce?
    public let messaggioSQLite: String
    /// La parte di testo indicata da SQLite, da evidenziare nell'editor.
    public let intervallo: Range<String.Index>?
    /// Riga del testo, contando da uno.
    public let riga: Int?

    public init(titolo: String, spiegazione: String, consiglio: Voce? = nil, messaggioSQLite: String,
                intervallo: Range<String.Index>? = nil, riga: Int? = nil) {
        self.titolo = titolo
        self.spiegazione = spiegazione
        self.consiglio = consiglio
        self.messaggioSQLite = messaggioSQLite
        self.intervallo = intervallo
        self.riga = riga
    }
}

/// Traduce gli errori di SQLite usando la sezione «diagnosi» del corso e la scheda dell'archivio.
public struct SpiegatoreErrori: Sendable {
    private let diagnosi: [Voce]
    private let scenari: [Scenario]

    public init(_ materiale: MaterialeCorso) {
        diagnosi = materiale.corso.diagnosi
        scenari = materiale.scenari
    }

    private typealias Testo = (titolo: String, spiegazione: String, consiglio: Voce?)

    private func consiglio(_ inizio: String) -> Voce? { diagnosi.first { $0.titolo.hasPrefix(inizio) } }

    /// - Parameter sql: il testo eseguito, a cui si riferisce la posizione dell'errore.
    public func spiega(_ errore: ErroreSQL, sql: String, database: String?) -> SpiegazioneErrore {
        let elementi = LettoreSQL.leggi(sql)
        var intervallo: Range<String.Index>?
        var riga: Int?
        if let posizione = errore.posizione, posizione <= sql.utf8.count {
            let indice = sql.utf8.index(sql.utf8.startIndex, offsetBy: posizione)
            // Si contano i byte: per Swift «\r\n» è un carattere solo, diverso da «\n».
            riga = sql.utf8[..<indice].filter { $0 == UInt8(ascii: "\n") }.count + 1
            intervallo = elementi.first { $0.intervallo.contains(indice) }?.intervallo
        }
        let testo: Testo
        switch errore.genere {
        case .bloccato:
            testo = ("Comando non disponibile qui", errore.blocco?.spiegazione ?? "Il comando non è consentito.", nil)
        case .interrotto:
            testo = ("Query interrotta", "Hai fermato l’esecuzione. Il testo è rimasto nell’editor.", nil)
        case .tempoScaduto:
            testo = ("La query impiega troppo tempo",
                     "L’ho fermata prima che bloccasse il programma. Spesso succede quando manca il collegamento "
                     + "fra due tabelle in ON, oppure quando una CTE ricorsiva non si conclude.",
                     consiglio("Totale troppo alto"))
        case .memoriaEsaurita:
            testo = ("La query produce troppi dati",
                     "L’ho fermata prima che riempisse la memoria del Mac. Spesso succede quando manca il collegamento "
                     + "fra due tabelle in ON: ogni riga dell’una si combina con tutte le righe dell’altra.",
                     consiglio("Totale troppo alto"))
        case .sqlite:
            let significativi = elementi.filter { $0.tipo != .spazio && $0.tipo != .commento }
            testo = sqlite(Caso(
                messaggio: errore.messaggio,
                scenario: scenari.first { $0.database == database },
                elementi: significativi,
                punto: intervallo.flatMap { qui in significativi.firstIndex { $0.intervallo == qui } }))
        }
        return SpiegazioneErrore(titolo: testo.titolo, spiegazione: testo.spiegazione, consiglio: testo.consiglio,
                                 messaggioSQLite: errore.messaggio, intervallo: intervallo, riga: riga)
    }

    /// Ciò che si sa di un errore segnalato da SQLite.
    private struct Caso {
        let messaggio: String
        let scenario: Scenario?
        /// Gli elementi del testo, senza spazi né commenti.
        let elementi: [TokenSQL]
        /// L'elemento su cui SQLite si è fermato.
        let punto: Int?

        func contiene(_ parti: String...) -> Bool { parti.contains { messaggio.contains($0) } }

        func dopo(_ prefisso: String) -> String? {
            messaggio.hasPrefix(prefisso) ? String(messaggio.dropFirst(prefisso.count)) : nil
        }

        func fra(_ inizio: String, _ fine: String) -> String? {
            guard let a = messaggio.range(of: inizio),
                  let b = messaggio.range(of: fine, range: a.upperBound..<messaggio.endIndex) else { return nil }
            return String(messaggio[a.upperBound..<b.lowerBound])
        }

        /// «clienti.nome» non funziona dopo «FROM clienti c»: da lì in poi la tabella si chiama c.
        func alias(di colonna: String) -> String? {
            let parti = colonna.components(separatedBy: ".")
            guard parti.count == 2, scenario?.tabella(parti[0]) != nil else { return nil }
            for i in elementi.indices.dropFirst() where elementi[i].eNome && uguali(elementi[i].nomePulito, parti[0]) {
                guard elementi[i - 1].e("FROM") || elementi[i - 1].e("JOIN") || elementi[i - 1].tipo == .virgola else { continue }
                let resto = elementi[(i + 1)...].drop { $0.e("AS") }
                guard let alias = resto.first, alias.eNome else { return nil }
                return "In questa query la tabella \(parti[0]) si chiama \(alias.testo): scrivi \(alias.testo).\(parti[1])."
            }
            return nil
        }

        /// La parte della query in cui si trova l'errore: SELECT, WHERE, ORDER…
        var clausola: String? {
            guard let punto else { return nil }
            return elementi[..<punto].last {
                $0.tipo == .parolaChiave && ["SELECT", "SET", "WHERE", "GROUP", "HAVING", "ORDER"].contains($0.maiuscolo)
            }?.maiuscolo
        }
    }

    private func sqlite(_ caso: Caso) -> Testo {
        caratteri(caso) ?? nomi(caso) ?? scrittura(caso) ?? funzioni(caso) ?? modifiche(caso) ?? risultato(caso)
            ?? ("SQLite non può eseguire il comando",
                caso.punto == nil
                    ? "Rileggi l’istruzione e confronta i nomi con la scheda dei dati."
                    : "Rileggi l’istruzione partendo dal punto segnalato e confronta i nomi con la scheda dei dati.", nil)
    }

    // MARK: Caratteri che SQL non riconosce

    private func caratteri(_ caso: Caso) -> Testo? {
        if caso.elementi.contains(where: \.conVirgoletteTipografiche) {
            return ("Virgolette tipografiche",
                    "Nel testo ci sono virgolette o apici curvi (‘ ’ “ ”), che SQL non riconosce. "
                    + "Riscrivili come apici semplici: 'Roma'.", consiglio("near"))
        }
        if caso.elementi.contains(where: \.conSpazioSpeciale) {
            return ("Spazio non riconosciuto",
                    "Nel testo c’è uno spazio speciale, che sembra normale ma per SQL fa parte di un nome. "
                    + "Capita copiando da una pagina web: cancellalo e scrivi uno spazio.", consiglio("near"))
        }
        guard caso.contiene("unrecognized token") else { return nil }
        let nonChiuso = caso.elementi.last { $0.tipo == .sconosciuto }?.testo.first
        let spiegazione: String
        switch nonChiuso {
        case "'":
            spiegazione = "Un testo fra apici è stato aperto ma non chiuso. Se il testo contiene un apostrofo, "
                + "scrivilo doppio: 'L''isola'."
        case "\"", "`", "[":
            spiegazione = "Un nome fra virgolette è stato aperto ma non chiuso. Se è un testo, usa gli apici: 'Penna'."
        default:
            spiegazione = "SQLite non riconosce \(caso.fra("\"", "\"").flatMap { $0.isEmpty ? nil : $0 } ?? "un simbolo")."
        }
        return ("Simbolo non riconosciuto", spiegazione, consiglio("near"))
    }

    // MARK: Nomi

    private func nomi(_ caso: Caso) -> Testo? {
        if let nome = caso.dopo("no such table: ") {
            return ("Tabella non trovata", tabellaNonTrovata(nome, caso.scenario), consiglio("no such table"))
        }
        if let nome = caso.dopo("no such column: ") ?? caso.messaggio.components(separatedBy: " has no column named ").dropFirst().first {
            return ("Colonna non trovata", caso.alias(di: nome) ?? colonnaNonTrovata(nome, caso.scenario), consiglio("no such column"))
        }
        if let nome = caso.dopo("ambiguous column name: ") {
            return ("Nome di colonna ambiguo",
                    "La colonna \(nome) esiste in più di una delle tabelle collegate e SQLite non sa quale usare.",
                    consiglio("ambiguous"))
        }
        if let nome = caso.dopo("no such function: ") {
            return ("Funzione non trovata",
                    "SQLite non conosce la funzione \(nome). Controlla come è scritta. "
                    + "Alcune funzioni esistono in altri database, ma non in SQLite.", nil)
        }
        if let nome = caso.dopo("no such view: ") { return ("Vista non trovata", "Non c’è una vista chiamata \(nome).", nil) }
        if let nome = caso.dopo("no such index: ") { return ("Indice non trovato", "Non c’è un indice chiamato \(nome).", nil) }
        if let nome = caso.dopo("no such savepoint: ") {
            return ("Punto non trovato", "Non c’è un punto chiamato \(nome). Si crea con SAVEPOINT \(nome).", nil)
        }
        if let nome = caso.dopo("duplicate column name: ") {
            return ("Colonna ripetuta", "La stessa tabella non può avere due volte la colonna \(nome).", nil)
        }
        let esistente = caso.dopo("there is already a table named ")
            ?? (caso.messaggio.hasSuffix(" already exists") ? String(caso.messaggio.dropLast(15).drop { $0 != " " }) : nil)
        if let esistente {
            return ("Il nome è già usato",
                    "Nella copia c’è già un oggetto chiamato \(esistente.trimmingCharacters(in: CharacterSet(charactersIn: " \""))). "
                    + "Se lo hai creato con un’esecuzione precedente, ripristina la copia e riprova. "
                    + "Altrimenti scegli un altro nome.", consiglio("Risultato inatteso"))
        }
        return nil
    }

    private func tabellaNonTrovata(_ nomeCompleto: String, _ scenario: Scenario?) -> String {
        let parti = nomeCompleto.components(separatedBy: ".")
        let nome = parti.last ?? nomeCompleto
        if parti.count > 1, !["main", "temp"].contains(parti[0].lowercased()) {
            return "Davanti al punto c’è \(parti[0]), che qui non indica un archivio. Scrivi soltanto il nome della tabella."
        }
        guard let scenario else { return "La tabella \(nome) non esiste in questa copia." }
        var testo = "Nell’archivio \(scenario.titolo) non c’è una tabella chiamata \(nome)."
        if let altro = scenari.first(where: { $0.database != scenario.database && $0.tabella(nome) != nil }) {
            testo += " Si trova nell’archivio \(altro.titolo): qui lo scenario attivo è un altro."
        } else if let simile = Self.piuSimile(nome, scenario.tabelle.map(\.nome)) {
            testo += " Forse cercavi \(simile)."
        } else {
            testo += " Le tabelle sono \(scenario.tabelle.map(\.nome).joined(separator: ", "))."
        }
        return testo
    }

    private func colonnaNonTrovata(_ nomeCompleto: String, _ scenario: Scenario?) -> String {
        // Alcune versioni di SQLite aggiungono un consiglio in inglese dopo il nome.
        let pulito = nomeCompleto.components(separatedBy: " - ").first ?? nomeCompleto
        let nome = (pulito.components(separatedBy: ".").last ?? pulito).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        var testo = "Nessuna delle tabelle usate ha una colonna chiamata \(nome)."
        let campi = Array(Set(scenario?.tabelle.flatMap(\.campi) ?? []))
        if let campo = campi.first(where: { uguali($0, nome) }), let scenario {
            let tabelle = scenario.tabelle.filter { $0.campi.contains(campo) }.map(\.nome)
            testo = "La colonna \(nome) esiste in \(tabelle.joined(separator: ", ")), "
                + "che questa parte della query non legge\(pulito.contains(".") ? " con quel nome" : "")."
        } else if let simile = Self.piuSimile(nome, campi) {
            testo += " Forse cercavi \(simile)."
        } else if nome.first?.isUppercase == true {
            testo += " Se è un testo da cercare, scrivilo fra apici singoli: '\(nome)'."
        }
        return testo
    }

    // MARK: Scrittura del comando

    private func scrittura(_ caso: Caso) -> Testo? {
        if caso.contiene("syntax error") {
            guard let vicino = caso.fra("near \"", "\": syntax"), !vicino.isEmpty else {
                return ("Il comando non è scritto correttamente", "SQLite non riesce a leggere il comando.", consiglio("near"))
            }
            let causa = ipotesi(caso).map { " " + $0 } ?? ""
            return ("Il comando non è scritto correttamente", "SQLite si è fermato vicino a \(vicino).\(causa)", consiglio("near"))
        }
        if caso.contiene("incomplete input"), caso.elementi.contains(where: { $0.e("LIKE") }), caso.elementi.last?.testo == "%" {
            return ("Il comando è incompleto", "Il modello da cercare con LIKE va fra apici: LIKE 'Pen%'.", consiglio("near"))
        }
        if caso.contiene("incomplete input") {
            return ("Il comando è incompleto",
                    "Il testo finisce prima di quanto SQLite si aspetta. Controlla se manca una parentesi chiusa, "
                    + "un END oppure l’ultima parte di una condizione.", consiglio("near"))
        }
        if caso.contiene("no tables specified") {
            return ("Manca FROM", "Con l’asterisco devi indicare da quale tabella leggere, per esempio SELECT * FROM prodotti;", nil)
        }
        if caso.contiene("clause should come after") {
            return ("L’ordinamento va in fondo",
                    "Quando unisci più query, ORDER BY e LIMIT si scrivono una volta sola, dopo l’ultima.", nil)
        }
        return nil
    }

    private static let clausole: Set<String> = ["FROM", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT"]

    /// Un'ipotesi sulla causa, ricavata da ciò che circonda il punto dell'errore.
    private func ipotesi(_ caso: Caso) -> String? {
        guard let i = caso.punto, i > 0 else { return nil }
        let qui = caso.elementi[i], prima = caso.elementi[i - 1], precedenti = caso.elementi[..<i]
        let clausola = qui.tipo == .parolaChiave && Self.clausole.contains(qui.maiuscolo)

        if qui.e("SELECT"), prima.tipo == .virgola || prima.tipo == .operatore || prima.e("EXISTS") || prima.e("IN") || prima.e("AS") {
            return "Una query dentro un’altra va scritta fra parentesi."
        }
        if prima.tipo == .testo, qui.eNome, prima.intervallo.upperBound == qui.intervallo.lowerBound {
            return "Un apostrofo dentro un testo si scrive doppio: 'L''isola'."
        }
        if qui.tipo == .virgola, prima.tipo == .numero, i + 1 < caso.elementi.count, caso.elementi[i + 1].tipo == .numero {
            return "I decimali si scrivono con il punto: 2.5."
        }
        if qui.e("DISTINCT") { return "DISTINCT si scrive una volta sola, subito dopo SELECT." }
        if qui.e("ORDER") || qui.e("GROUP"), i + 1 == caso.elementi.count || !caso.elementi[i + 1].e("BY") {
            return "\(qui.testo) è una parola riservata di SQL. Come nome scegline un altro."
        }
        if prima.e("ORDER") || prima.e("GROUP") { return "Dopo \(prima.maiuscolo) manca BY." }
        if prima.testo == "=", qui.testo == ">" || qui.testo == "<" {
            return "Maggiore o uguale si scrive >= e minore o uguale si scrive <=."
        }
        if precedenti.filter({ $0.e("CASE") }).count > precedenti.filter({ $0.e("END") }).count, clausola {
            return "Manca END alla fine di CASE."
        }
        if clausola || qui.e("ON") || qui.e("SET") {
            if prima.e("SELECT") { return "Dopo SELECT mancano le colonne da leggere." }
            if prima.e("FROM") || prima.e("JOIN") || prima.e("UPDATE") { return "Dopo \(prima.maiuscolo) manca il nome della tabella." }
            if prima.e("WHERE") || prima.e("ON") || prima.e("HAVING") || prima.e("AND") || prima.e("OR") {
                return "Dopo \(prima.maiuscolo) manca una condizione."
            }
        }
        if prima.tipo == .virgola { return "Subito prima c’è una virgola di troppo." }
        if clausola {
            // Dentro una parentesi che non contiene una sottoquery, una clausola non può cominciare.
            let aperta = precedenti.lastIndex { $0.tipo == .apre && $0.profondita < qui.profondita }
            if let aperta, !caso.elementi[aperta + 1].e("SELECT"), !caso.elementi[aperta + 1].e("WITH") {
                return "Prima di questo punto manca una parentesi chiusa."
            }
            return "Le parti di una query vanno in quest’ordine: SELECT, FROM, WHERE, GROUP BY, HAVING, ORDER BY, LIMIT."
        }
        if ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "BEGIN"].contains(qui.maiuscolo) {
            return "Forse manca il punto e virgola che chiude l’istruzione precedente."
        }
        return nil
    }

    // MARK: Funzioni e gruppi

    private func funzioni(_ caso: Caso) -> Testo? {
        let gruppo = "Funzione di gruppo nel punto sbagliato"
        if caso.contiene("not allowed in the GROUP BY clause") {
            return (gruppo, "In GROUP BY vanno le colonne che formano i gruppi. Totali e conteggi si calcolano dopo.", nil)
        }
        if caso.contiene("misuse of aggregate") {
            return (gruppo,
                    caso.clausola == "WHERE"
                        ? "COUNT, SUM, AVG, MIN e MAX riassumono più righe, quindi non possono stare in WHERE. "
                          + "Per filtrare i gruppi usa HAVING dopo GROUP BY."
                        : "Qui una funzione di gruppo non si può usare direttamente. "
                          + "Calcola prima il suo valore in una sottoquery o in una CTE.", nil)
        }
        if caso.contiene("misuse of window function"), !caso.elementi.contains(where: { $0.e("OVER") }) {
            return ("Manca OVER", "Una funzione finestra richiede OVER, per esempio ROW_NUMBER() OVER (ORDER BY id).", nil)
        }
        if caso.contiene("misuse of window function", "misuse of aliased window function") {
            return ("Funzione finestra nel punto sbagliato",
                    "Una funzione finestra si calcola dopo WHERE. Mettila in una CTE e filtra il suo risultato "
                    + "nella query esterna.", nil)
        }
        if caso.contiene("GROUP BY clause is required before HAVING", "HAVING clause on a non-aggregate") {
            return ("HAVING senza gruppi", "HAVING filtra i gruppi: prima serve GROUP BY.", nil)
        }
        if caso.contiene("wrong number of arguments") {
            return ("Numero di argomenti sbagliato",
                    "La funzione \(caso.fra("function ", "(") ?? "usata") riceve troppi o troppo pochi valori "
                    + "fra parentesi.", nil)
        }
        return nil
    }

    // MARK: Modifiche e transazioni

    private func modifiche(_ caso: Caso) -> Testo? {
        if caso.contiene("constraint failed") {
            return ("La modifica viola una regola", vincolo(caso.messaggio), consiglio("constraint failed"))
        }
        if caso.contiene("cannot start a transaction within a transaction") {
            return ("Una transazione è già aperta",
                    "Prima di un nuovo BEGIN chiudi quella in corso con COMMIT o ROLLBACK, "
                    + "oppure ripristina la copia.", consiglio("constraint failed"))
        }
        if caso.contiene("no transaction is active") {
            return ("Nessuna transazione aperta",
                    "COMMIT e ROLLBACK chiudono una transazione iniziata con BEGIN. "
                    + "Se quella precedente si è già conclusa, ripeti tutta la sequenza.", nil)
        }
        if caso.contiene("all VALUES must have") {
            return ("Numero di valori sbagliato",
                    "Dopo VALUES, ogni gruppo fra parentesi deve avere lo stesso numero di valori.", nil)
        }
        if caso.contiene("values were supplied", "values for") {
            return ("Numero di valori sbagliato",
                    "I valori non corrispondono alle colonne. Scrivi i nomi delle colonne dopo la tabella "
                    + "e un valore per ciascuna, nello stesso ordine.", nil)
        }
        if caso.contiene("because it is a view") {
            return ("Una vista non si modifica",
                    "Una vista mostra dati che stanno in altre tabelle. Modifica la tabella di origine.", nil)
        }
        if caso.contiene("datatype mismatch") {
            let modifica = caso.elementi.contains { $0.e("INSERT") || $0.e("UPDATE") }
            return ("Tipo di valore non adatto",
                    modifica ? "Una chiave INTEGER PRIMARY KEY accetta solo numeri interi."
                        : "LIMIT e OFFSET vogliono un numero intero.", nil)
        }
        return nil
    }

    private func vincolo(_ m: String) -> String {
        let colonna = m.components(separatedBy: "constraint failed: ").last ?? ""
        if m.hasPrefix("UNIQUE") { return "Il valore di \(colonna) esiste già e non può ripetersi." }
        if m.hasPrefix("NOT NULL") { return "\(colonna) deve avere un valore: è obbligatoria." }
        if m.hasPrefix("FOREIGN KEY") {
            return "La modifica romperebbe un collegamento: la riga citata non esiste, oppure altre righe "
                + "si riferiscono a quella che vuoi eliminare."
        }
        if m.hasPrefix("CHECK") { return "Il valore non rispetta la condizione richiesta: \(colonna)." }
        return "Il valore non rispetta le regole della tabella."
    }

    // MARK: Colonne e dimensioni del risultato

    private func risultato(_ caso: Caso) -> Testo? {
        if caso.contiene("do not have the same number of result columns") {
            return ("Le due query non hanno le stesse colonne",
                    "UNION, UNION ALL, EXCEPT e INTERSECT uniscono risultati con lo stesso numero di colonne.", nil)
        }
        if caso.contiene("sub-select returns", "row value misused") {
            return ("La sottoquery restituisce troppe colonne", "In questo punto serve una sola colonna.", nil)
        }
        if caso.contiene("ORDER BY term out of range", "ORDER BY term does not match") {
            return ("ORDER BY non corrisponde al risultato",
                    "Ordina con il nome di una colonna presente nel risultato, oppure con il suo numero.", nil)
        }
        if caso.contiene("too big", "too many", "too long", "is full", "out of memory", "maximum depth", "ecursion limit") {
            return ("Il comando chiede troppe risorse",
                    "La copia di esercitazione ha limiti di dimensione. Riduci la quantità di dati prodotta.", nil)
        }
        return nil
    }

    // MARK: Nomi simili

    /// Il nome più vicino, se la differenza è di una o due lettere.
    static func piuSimile(_ nome: String, _ candidati: [String]) -> String? {
        let cercato = nome.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return candidati.map { ($0, distanza(cercato, $0.lowercased())) }
            .filter { $0.1 <= (cercato.count <= 4 ? 1 : 2) }
            .min { ($0.1, $0.0) < ($1.1, $1.0) }?.0
    }

    private static func distanza(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var riga = Array(0...b.count)
        for i in 1...a.count {
            var diagonale = riga[0]
            riga[0] = i
            for j in 1...b.count {
                let sopra = riga[j]
                riga[j] = a[i - 1] == b[j - 1] ? diagonale : 1 + min(diagonale, sopra, riga[j - 1])
                diagonale = sopra
            }
        }
        return riga[b.count]
    }
}

private extension TokenSQL {
    /// Un testo o un commento può contenere qualunque carattere; altrove questi sono errori.
    private var libero: Bool { tipo == .testo || tipo == .sconosciuto || tipo == .nomeRacchiuso }

    /// Virgolette e apici «tipografici», che SQL non riconosce come delimitatori.
    var conVirgoletteTipografiche: Bool { !libero && testo.contains { "‘’“”´".contains($0) } }

    /// Per esempio lo spazio unificatore, che si scrive anche con Opzione e barra spaziatrice.
    var conSpazioSpeciale: Bool { !libero && testo.unicodeScalars.contains(where: \.properties.isWhitespace) }
}
