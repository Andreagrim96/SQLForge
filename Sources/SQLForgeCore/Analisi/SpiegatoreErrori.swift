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

    /// - Parameters:
    ///   - sql: il testo eseguito, a cui si riferisce la posizione dell'errore.
    ///   - righePrima: quante righe dell'editor lo precedono, se ne è stata eseguita solo una parte.
    public func spiega(_ errore: ErroreSQL, sql: String, database: String?, righePrima: Int = 0) -> SpiegazioneErrore {
        if let vista = errore.vista, let interno = errore.nellaVista {
            let voce = spiega(interno, sql: vista.query, database: database)
            return SpiegazioneErrore(titolo: voce.titolo, spiegazione: "L’errore è nella query della vista \(vista.nome). \(voce.spiegazione)",
                                     consiglio: voce.consiglio, messaggioSQLite: errore.messaggio)
        }
        let elementi = LettoreSQL.leggi(sql)
        var indicato: TokenSQL?
        var riga: Int?
        if let posizione = errore.posizione, posizione <= sql.utf8.count {
            let indice = sql.utf8.index(sql.utf8.startIndex, offsetBy: posizione)
            // Si contano i byte: per Swift «\r\n» è un carattere solo, diverso da «\n».
            riga = righePrima + sql.utf8[..<indice].filter { $0 == UInt8(ascii: "\n") }.count + 1
            indicato = elementi.first { $0.intervallo.contains(indice) }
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
            let caso = CasoErrore(errore, testo: elementi, indicato: indicato, scenario: scenari.first { $0.database == database })
            testo = sqlite(caso)
            // SQLite si ferma anche dopo il carattere da riscrivere: a video si segna quello.
            indicato = caso.comando.first(where: \.daRiscrivere) ?? indicato
        }
        return SpiegazioneErrore(titolo: testo.titolo, spiegazione: testo.spiegazione, consiglio: testo.consiglio,
                                 messaggioSQLite: errore.messaggio, intervallo: indicato?.intervallo, riga: riga)
    }

    private func sqlite(_ caso: CasoErrore) -> Testo {
        caratteri(caso) ?? nomi(caso) ?? scrittura(caso) ?? funzioni(caso) ?? modifiche(caso) ?? risultato(caso)
            ?? ("SQLite non può eseguire il comando",
                caso.punto == nil
                    ? "Rileggi l’istruzione e confronta i nomi con la scheda dei dati."
                    : "Rileggi l’istruzione partendo dal punto segnalato e confronta i nomi con la scheda dei dati.", nil)
    }

    // MARK: Caratteri che SQL non riconosce

    private func caratteri(_ caso: CasoErrore) -> Testo? {
        if caso.comando.contains(where: \.conVirgoletteTipografiche) {
            return ("Virgolette tipografiche",
                    "Nel testo ci sono virgolette o apici curvi (‘ ’ “ ”), che SQL non riconosce. "
                    + "Riscrivili come apici singoli: 'Roma'.", consiglio("near"))
        }
        if caso.comando.contains(where: \.conSpazioSpeciale) {
            return ("Spazio non riconosciuto",
                    "Nel testo c’è uno spazio speciale, che sembra normale ma per SQL fa parte di un nome. "
                    + "Capita copiando da una pagina web: cancellalo e scrivi uno spazio.", consiglio("near"))
        }
        if caso.comando.contains(where: \.conTrattinoLungo) {
            return ("Trattino non riconosciuto",
                    "Nel testo c’è un trattino lungo (– o —), che SQL non riconosce. "
                    + "Per una sottrazione o un numero negativo scrivi -, per un commento scrivi --.", consiglio("near"))
        }
        guard caso.contiene("unrecognized token") else { return nil }
        let aperto = caso.comando.last { $0.tipo == .sconosciuto }?.testo ?? ""
        let spiegazione: String
        switch aperto.first {
        case "'":
            spiegazione = ErroreDiScrittura.apiceCurvo(aperto.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: "); \n")))
                ?? senzaApiceIniziale(caso).map { "Prima di \($0) manca l’apice di apertura: \(testoSQL($0))." }
                ?? "Un testo fra apici è stato aperto ma non chiuso. Se il testo contiene un apostrofo, scrivilo doppio: 'L''isola'."
        case "\"", "`", "[":
            // «"Roma'»: il testo finisce all'apice, altrimenti se ne vede la prima parola.
            let interno = aperto.dropFirst()
            let testo = interno.firstIndex(of: "'").map { interno[..<$0] } ?? interno.prefix { $0.isLetter || $0.isNumber }
            spiegazione = "Un nome fra virgolette è stato aperto ma non chiuso. "
                + "Se è un testo, usa gli apici: \(testoSQL(testo.isEmpty ? "Penna" : String(testo)))."
        default:
            spiegazione = simbolo(caso.fra("\"", "\"") ?? "", caso)
        }
        return ("Simbolo non riconosciuto", spiegazione, consiglio("near"))
    }

    /// Per «citta = Reggio Emilia'» è Reggio Emilia: l'apice in fondo chiude un testo mai aperto.
    private func senzaApiceIniziale(_ caso: CasoErrore) -> String? {
        guard let fine = caso.comando.lastIndex(where: { $0.tipo == .sconosciuto }), caso.comando[fine].testo.allSatisfy({ "'; \n".contains($0) })
        else { return nil }
        var inizio = fine
        while let prima = caso.elemento(inizio - 1) {
            let attaccato = prima.intervallo.upperBound == caso.comando[inizio].intervallo.lowerBound
            guard inizio < fine || attaccato, prima.tipo == .nome || prima.tipo == .numero || attaccato && (prima.testo == "-" || prima.tipo == .punto)
            else { break }
            inizio -= 1
        }
        return inizio < fine ? caso.testoContinuo(da: inizio) : nil
    }

    private func simbolo(_ testo: String, _ caso: CasoErrore) -> String {
        guard let primo = testo.first else { return "SQLite non riconosce un simbolo." }
        if primo == "!" { return "Per «diverso da» scrivi <>." }
        if primo == "#" { return "Un commento comincia con due trattini: -- così." }
        guard primo.isNumber, let i = caso.comando.firstIndex(where: { $0.testo == testo }) else { return "SQLite non riconosce \(testo)." }
        // «AS 1prezzo» dà un nome, «prezzo > 5€» confronta con un numero.
        let prima = caso.elemento(i - 1), introducono: Set<String> = ["AS", "TABLE", "VIEW", "INDEX", "INTO", "FROM", "JOIN", "UPDATE"]
        let nome = prima.map { introducono.contains($0.maiuscolo) || $0.eNome || $0.tipo == .chiude || caso.verbo == "CREATE" } ?? false
        return nome ? "Un nome non può cominciare con una cifra, come \(testo)."
            : "\(testo) non è un numero: scrivi soltanto \(testo.prefix { $0.isNumber || $0 == "." }) oppure, se è un testo, \(testoSQL(testo))."
    }

    // MARK: Nomi

    private func nomi(_ caso: CasoErrore) -> Testo? {
        if let nome = caso.dopo("no such table: ") {
            return ("Tabella non trovata", tabellaNonTrovata(nome, caso), consiglio("no such table"))
        }
        if let testo = caso.dopo("no such column: ") ?? caso.messaggio.components(separatedBy: " has no column named ").dropFirst().first {
            // Alcune versioni di SQLite aggiungono un consiglio in inglese dopo il nome.
            let nome = testo.components(separatedBy: " - ")[0]
            // Senza FROM nessuna colonna si può trovare: il consiglio sui nomi porterebbe fuori strada.
            if let punto = caso.punto, senzaFrom(caso, punto) {
                let query = caso.aperte(prima: punto).contains { caso.elemento($0 + 1)?.e("SELECT") == true }
                    ? "La query fra parentesi" : "La query"
                return ("Manca FROM", caso.fromCommentato
                        ? "FROM è dentro un commento: SQL non legge ciò che segue -- sulla stessa riga, né ciò che sta fra /* e */."
                        : interrotta(caso)
                        ?? "\(query) nomina la colonna \(nome), ma non dice da quale tabella leggerla. "
                          + "Dopo le colonne scrivi FROM e il nome della tabella.", nil)
            }
            return ("Colonna non trovata", colonnaNonTrovata(nome, caso), consiglio("no such column"))
        }
        if let nome = caso.dopo("ambiguous column name: ") {
            return ("Nome di colonna ambiguo",
                    "La colonna \(nome) esiste in più di una delle tabelle collegate e SQLite non sa quale usare.",
                    consiglio("ambiguous"))
        }
        if let nome = caso.dopo("no such function: ") {
            // «citta ('Bari', 'Roma')»: davanti alla parentesi c'è una colonna.
            if caso.citate.contains(where: { $0.tabella.haCampo(nome) }) {
                let condizione = caso.punto.map(caso.inCondizione) ?? false
                return ("Funzione non trovata", "\(nome) è una colonna, non una funzione. "
                        + (condizione ? "Per confrontarla con più valori scrivi \(nome) IN, poi l’elenco fra parentesi."
                            : "Prima della parentesi manca qualcosa, per esempio una virgola."), nil)
            }
            let rimedio = AltriDatabase.funzione(nome, argomento: caso.punto.flatMap(caso.argomento))
                ?? Self.piuSimile(nome, Self.funzioniNote + ["NOT"]).map { "Forse volevi scrivere \($0)." }
            return ("Funzione non trovata",
                    "SQLite non conosce la funzione \(nome). " + (rimedio ?? "Controlla come è scritta. "
                    + "Alcune funzioni esistono in altri database, ma non in SQLite."), nil)
        }
        if let nome = caso.fra("view ", " is circularly defined") {
            return ("Vista che legge sé stessa", "La query della vista \(nome) legge la vista stessa, direttamente o attraverso un’altra vista.", nil)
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

    /// «SELECT nome; FROM prodotti», «SELECT nome; prezzo FROM prodotti».
    private func interrotta(_ caso: CasoErrore) -> String? {
        guard let seguente = caso.seguente, seguente.e("FROM") || seguente.eNome else { return nil }
        return "Il punto e virgola prima di \(seguente.testo) ha già chiuso il comando: "
            + (seguente.eNome ? "fra due colonne va una virgola." : "toglilo.")
    }

    private static let funzioniNote = [
        "COUNT", "SUM", "AVG", "MIN", "MAX", "ROUND", "ABS", "UPPER", "LOWER", "LENGTH", "TRIM", "SUBSTR", "REPLACE", "COALESCE",
        "IFNULL", "NULLIF", "DATE", "STRFTIME", "JULIANDAY", "ROW_NUMBER", "RANK", "DENSE_RANK", "GROUP_CONCAT",
    ]

    private func tabellaNonTrovata(_ nomeCompleto: String, _ caso: CasoErrore) -> String {
        let parti = nomeCompleto.components(separatedBy: ".")
        let nome = parti.last ?? nomeCompleto
        if parti.count > 1, !["main", "temp"].contains(parti[0].lowercased()) {
            return "Davanti al punto c’è \(parti[0]), che qui non indica un archivio. Scrivi soltanto il nome della tabella."
        }
        // «IN 'Bari'» per SQLite cerca le righe della tabella Bari.
        let comando = caso.comando
        if let i = comando.indices.dropFirst().first(where: { comando[$0 - 1].e("IN") && uguali(comando[$0].valoreTesto ?? "", nome) }) {
            return "Dopo IN i valori vanno fra parentesi: IN (\(comando[i].testo))."
        }
        guard let scenario = caso.scenario else { return "La tabella \(nome) non esiste in questa copia." }
        if scenario.tabella(nome) != nil {
            return "In questa copia la tabella \(nome) non c’è più: è stata eliminata. Per riaverla ripristina la copia."
        }
        var testo = "Nell’archivio \(scenario.titolo) non c’è una tabella chiamata \(nome)."
        if let altro = scenari.first(where: { $0.database != scenario.database && $0.tabella(nome) != nil }) {
            testo += " Si trova nell’archivio \(altro.titolo): qui lo scenario attivo è un altro."
        } else if let simile = Self.piuSimile(nome, caso.nomiCTE + caso.creati + scenario.tabelle.map(\.nome)) {
            testo += " Forse cercavi \(simile)."
        } else {
            testo += " Le tabelle sono \(scenario.tabelle.map(\.nome).joined(separator: ", "))."
        }
        return testo
    }

    /// Vero se la query che nomina la colonna non legge alcuna tabella. Una sottoquery può usare quelle esterne.
    private func senzaFrom(_ caso: CasoErrore, _ punto: Int) -> Bool {
        let query = caso.query(attornoA: punto)
        return caso.elemento(query.lowerBound)?.e("SELECT") == true
            && !caso.parole(query).contains { $0.testo == "FROM" }
    }

    private func colonnaNonTrovata(_ nomeCompleto: String, _ caso: CasoErrore) -> String {
        let parti = nomeCompleto.components(separatedBy: ".").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        let nome = parti.last ?? nomeCompleto
        if parti.count > 1 { return colonnaNonTrovata(nome, di: parti[parti.count - 2], caso) }

        let punto = caso.punto ?? caso.comando.indices.first {
            caso.comando[$0].eNome && uguali(caso.comando[$0].nomePulito, nome) && caso.elemento($0 - 1)?.tipo != .punto
        }
        let scrittura = ErroreDiScrittura(caso)
        if let testo = scrittura.modelloDiLike ?? scrittura.funzioneSenzaParentesi ?? punto.flatMap({ nonColonna(nome, $0, caso) }) { return testo }
        if ErroreDiScrittura.funzioni.contains(nome.uppercased()) {
            return "\(nome) è una funzione: dopo il nome vanno le parentesi, per esempio \(nome)(…)."
        }
        // «VALUES (id = 91, nome = 'Ada')»
        if let punto, caso.verbo == "INSERT", caso.clausola(punto) == "VALUES", caso.elemento(punto + 1)?.testo == "=" {
            return "Dopo VALUES vanno soltanto i valori, nell’ordine delle colonne: togli \(nome) =."
        }
        // Le colonne della tabella che si sta creando.
        if caso.verbo == "CREATE", caso.comando.contains(where: { $0.e("TABLE") }) {
            if let testo = definitaDopo(nome, caso) { return testo }
            let simile = Self.piuSimile(nome, caso.colonneCreate).map { " Forse cercavi \($0)." }
            // «CHECK (esito IN (ok, ko))»
            let testo = punto.flatMap { caso.attendeUnValore($0) ? " Se è un testo, scrivilo fra apici singoli: \(testoSQL(nome))." : nil }
            return "La tabella che stai creando non ha una colonna chiamata \(nome)." + (simile ?? testo ?? "")
        }
        // «SELECT o id»: davanti c'è il nome di una tabella.
        if let citata = caso.citate.first(where: { uguali($0.alias ?? $0.tabella.nome, nome) }) {
            let tabella = citata.tabella, breve = citata.alias != nil
            let indica = breve ? "\(nome) indica la tabella \(tabella.nome), non una colonna. " : "\(nome) è una tabella, non una colonna. "
            if let colonna = punto.flatMap({ caso.elemento($0 + 1) }), colonna.eNome, tabella.haCampo(colonna.nomePulito) {
                return indica + "Fra \(nome) e \(colonna.testo) manca il punto: \(nome).\(colonna.testo)."
            }
            if breve {
                return indica + "Per leggere una sua colonna scrivi il punto e il nome, per esempio "
                    + "\(nome).\(tabella.campi.first ?? "id")."
            }
        }

        if let testo = punto.flatMap({ colonnaDaCambiare(nome, $0, caso) ?? nomeDato(nome, $0, caso) ?? nomeDiCTE(nome, $0, caso) }) { return testo }

        var testo = "Nessuna delle tabelle usate ha una colonna chiamata \(nome)."
        let prima = punto.flatMap { caso.elemento($0 - 1) }
        if prima?.e("SELECT") == true, Self.piuSimile(nome, ["DISTINCT"]) != nil {
            return testo + " Forse volevi scrivere DISTINCT."
        }
        if prima?.e("IS") == true || prima?.e("NOT") == true, Self.piuSimile(nome, ["NULL"]) != nil {
            return testo + " Forse volevi scrivere NULL."
        }
        let citate = caso.citate.map(\.tabella)
        let valore = punto.map(caso.attendeUnValore) ?? false
        let apici = "scrivilo fra apici singoli: \(testoSQL(punto.map(caso.testoContinuo) ?? nome))."
        if !valore, let cte = punto.flatMap(caso.unicaCTE) {
            let altre = (citate.flatMap(\.campi) + caso.nomiDati).filter { !uguali($0, nome) }
            return "\(cte) non mostra una colonna chiamata \(nome). " + (Self.piuSimile(nome, altre)
                .map { "Forse cercavi \($0)." } ?? "Aggiungila alla query che definisce \(cte), oppure dalle quel nome con AS.")
        }
        if let scenario = caso.scenario, !citate.contains(where: { $0.haCampo(nome) }),
           case let altre = scenario.tabelle.filter({ $0.haCampo(nome) }), !altre.isEmpty {
            testo = "La colonna \(nome) esiste in \(altre.map(\.nome).joined(separator: ", ")), che questa parte della query non legge."
                + (punto.flatMap { unaTabellaSola($0, caso) } ?? "")
        } else if citate.contains(where: { $0.haCampo(nome) }) {
            testo = "La colonna \(nome) esiste in \(citate.filter { $0.haCampo(nome) }.map(\.nome).joined(separator: ", ")), "
                + "ma non arriva fino a questa parte della query."
        } else if let simile = Self.piuSimile(nome, citate.flatMap(\.campi) + caso.nomiDati) {
            testo += " Forse cercavi \(simile)." + (valore ? " Se invece è un testo, " + apici : "")
        } else if valore {
            testo += " Se è un testo, " + apici
        } else if citate.count == 1 {
            testo += " Le colonne di \(citate[0].nome) sono \(citate[0].campi.joined(separator: ", "))."
        }
        return testo
    }

    /// «UPDATE clienti SET stato = 'pagato'»: la colonna da cambiare è di un'altra tabella.
    private func colonnaDaCambiare(_ nome: String, _ punto: Int, _ caso: CasoErrore) -> String? {
        guard caso.verbo == "UPDATE", let tabella = caso.elemento(1).flatMap({ caso.scenario?.tabella($0.nomePulito) }), !tabella.haCampo(nome),
              let prima = caso.elemento(punto - 1), prima.e("SET") || prima.tipo == .virgola && caso.aperte(prima: punto).isEmpty,
              caso.elemento(punto + 1)?.testo == "=", caso.clausola(punto) == "SET",
              let altre = caso.scenario?.tabelle.filter({ $0.haCampo(nome) }).map(\.nome), let altra = altre.first else { return nil }
        let valore = caso.elemento(punto + 2).flatMap { nuovo -> String? in
            let dopo = caso.elemento(punto + 3)
            return [.testo, .numero].contains(nuovo.tipo) && (dopo == nil || dopo?.tipo == .virgola || dopo?.e("WHERE") == true) ? nuovo.testo + "." : nil
        } ?? "…"
        return "\(nome) non è una colonna di \(tabella.nome), ma di \(altre.inParole). UPDATE cambia soltanto la tabella che nomina: "
            + "scrivi UPDATE \(altra) SET \(nome) = \(valore)"
    }

    /// «WITH media AS (…) … WHERE prezzo > media»: una CTE è una tabella, e il suo valore sta in una colonna.
    private func nomeDiCTE(_ nome: String, _ punto: Int, _ caso: CasoErrore) -> String? {
        guard let cte = caso.nomiCTE.first(where: { uguali($0, nome) }) else { return nil }
        let inizio = "\(cte) è una CTE, non una colonna. ", colonna = caso.primaColonna(dellaCTE: cte)
        guard caso.fonti(visteDa: punto).contains(where: { uguali($0.nome ?? "", cte) }) else { return inizio + perLeggere(colonna ?? "…", da: cte, punto, caso) }
        return colonna.flatMap { $0 == "*" ? nil : inizio + "Scrivi il nome di una sua colonna, per esempio \($0)." }
    }

    /// «prezzo * scorte AS cent, cent / 100.0»: un nome dato con AS, usato dove SQLite non lo conosce.
    private func nomeDato(_ nome: String, _ punto: Int, _ caso: CasoErrore) -> String? {
        // «THEN fascia = 'A'»: dopo THEN va il valore, non un'assegnazione.
        if let prima = caso.elemento(punto - 1), prima.e("THEN") || prima.e("ELSE"), caso.elemento(punto + 1)?.testo == "=",
           let valore = caso.elemento(punto + 2) {
            return "Dopo \(prima.maiuscolo) scrivi soltanto il risultato: \(prima.maiuscolo) \(valore.testo)."
        }
        let comando = caso.comando
        guard let dato = comando.indices.dropFirst().first(where: {
            comando[$0].eNome && comando[$0 - 1].e("AS") && uguali(comando[$0].nomePulito, nome) && caso.elemento($0 + 1)?.tipo != .apre
        }) else { return nil }
        let qui = caso.query(attornoA: punto)
        if caso.query(attornoA: dato) == qui {
            return "\(nome) è un nome dato con AS in questa stessa query: qui SQLite non lo conosce ancora. Al suo posto ripeti il calcolo."
        }
        guard let query = caso.queryConNome(cheContiene: dato) else {
            return "\(nome) è un nome dato con AS in un’altra query del comando: qui non si può usare."
        }
        return "\(nome) è una colonna di \(query), che questa parte della query non legge. " + perLeggere(nome, da: query, punto, caso)
    }

    /// Come usare la colonna di una CTE che la query attorno al punto dell'errore non legge.
    private func perLeggere(_ nome: String, da cte: String, _ punto: Int, _ caso: CasoErrore) -> String {
        let qui = caso.query(attornoA: punto), parole = caso.parole(qui).map(\.testo)
        // «WHERE n > media.m»: di una riga sola basta leggere il valore.
        if caso.daUnaRiga(cte), parole.contains("FROM") || parole.contains("UPDATE") { return "Per usarla scrivi (SELECT \(nome) FROM \(cte))." }
        if parole.contains("UPDATE") || parole.contains("DELETE") { return "Per usarla scrivi una query fra parentesi che legga \(cte)." }
        return parole.contains("FROM") ? "Per usarla collega \(cte) con JOIN." : "Dopo le colonne scrivi FROM \(cte)."
    }

    /// UPDATE e DELETE non hanno JOIN: un'altra tabella si legge in una query fra parentesi. Niente per le query, comprese quelle interne.
    private func unaTabellaSola(_ punto: Int, _ caso: CasoErrore) -> String? {
        let verbo = AnalisiIstruzione(elementi: caso.comando).verbo
        guard verbo == .update || verbo == .delete, !caso.aperte(prima: punto).contains(where: { caso.elemento($0 + 1)?.e("SELECT") == true })
        else { return nil }
        return " \(verbo.rawValue) cambia una tabella sola: per " + (caso.clausola(punto) == "SET"
            ? "leggere un valore da un’altra scrivi una query fra parentesi."
            : "scegliere le righe in base a un’altra usa WHERE con una query fra parentesi.")
    }

    /// «UNIQUE (nome), nome TEXT»: la colonna c'è, ma SQLite non l'ha ancora letta.
    private func definitaDopo(_ nome: String, _ caso: CasoErrore) -> String? {
        caso.colonneCreate.contains { uguali($0, nome) }
            ? "\(nome) è definita più avanti. Le regole che riguardano la tabella vanno in fondo, dopo tutte le colonne." : nil
    }

    /// Una parola che SQLite ha preso per una colonna, ma che voleva dire altro.
    private func nonColonna(_ nome: String, _ punto: Int, _ caso: CasoErrore) -> String? {
        let prima = caso.elemento(punto - 1)
        if ["ASC", "DESC"].contains(nome.uppercased()) {
            // «ORDER BY DESC», «ORDER BY prezzo DESC, ASC»: non c'è una colonna a cui riferirlo.
            let prima = prima?.tipo == .virgola ? caso.elemento(punto - 2) : prima
            return prima.map { $0.e("BY") || $0.e("DESC") || $0.e("ASC") } == true ? "Prima di \(nome) manca la colonna."
                : "\(nome) si scrive subito dopo la colonna, senza virgola in mezzo."
        }
        if prima?.e("SELECT") == true, ["TUTTO", "TUTTI", "TUTTE"].contains(nome.uppercased()), caso.elemento(punto + 1)?.e("FROM") == true {
            return "Per leggere tutte le colonne scrivi l’asterisco: SELECT *."
        }
        // «SELECT nome, e citta»
        if prima?.tipo == .virgola, ["E", "ED", "O", "POI"].contains(nome.uppercased()), caso.elemento(punto + 1)?.eNome == true {
            return "Dopo la virgola non va \(nome): scrivi subito l’elemento seguente."
        }
        if nome.uppercased() == "INTERVAL" { return AltriDatabase.funzione("DATEADD", argomento: nil) }
        if nome.contains(where: { "€£$".contains($0) }) { return "Un numero si scrive da solo, senza il simbolo della moneta." }
        if caso.clausola(punto) == "LIMIT" { return "LIMIT e OFFSET vogliono un numero, non \(nome)." }
        // «email IS vuota»: dopo IS va soltanto NULL.
        let negato = prima?.e("NOT") == true, simili = caso.citate.flatMap(\.tabella.campi) + ["NULL"]
        guard caso.elemento(negato ? punto - 2 : punto - 1)?.e("IS") == true, caso.elemento(punto + 1)?.tipo != .punto,
              Self.piuSimile(nome, simili) == nil else { return nil }
        return "Per cercare un dato \(negato ? "presente scrivi IS NOT NULL" : "mancante scrivi IS NULL")."
    }

    /// Per «o.id», dove `davanti` è ciò che precede il punto.
    private func colonnaNonTrovata(_ nome: String, di davanti: String, _ caso: CasoErrore) -> String {
        let citate = caso.citate
        // «clienti.nome» non funziona dopo «FROM clienti c»: da lì in poi la tabella si chiama c.
        if let citata = citate.first(where: { uguali($0.tabella.nome, davanti) }), let alias = citata.alias,
           !citate.contains(where: { uguali($0.tabella.nome, davanti) && $0.alias == nil }) {
            return "In questa query la tabella \(citata.tabella.nome) si chiama \(alias): scrivi \(alias).\(nome)."
        }
        if let tabella = citate.first(where: { uguali($0.alias ?? $0.tabella.nome, davanti) })?.tabella {
            if tabella.haCampo(nome) {
                return "\(davanti).\(nome) esiste, ma non arriva fino a questa parte della query."
            }
            if Self.piuSimile(nome, tabella.campi) == nil, let testo = caso.punto.flatMap({ nomeDato(nome, $0, caso) }) { return testo }
            return "La tabella \(tabella.nome) non ha una colonna chiamata \(nome). "
                + (Self.piuSimile(nome, tabella.campi).map { "Forse cercavi \($0)." }
                    ?? "Le sue colonne sono \(tabella.campi.joined(separator: ", ")).")
        }
        let punto = caso.punto ?? caso.comando.indices.first { i in
            uguali(caso.comando[i].nomePulito, davanti) && caso.elemento(i + 1)?.tipo == .punto && uguali(caso.elemento(i + 2)?.nomePulito ?? "", nome)
        } ?? 0
        if let tabella = caso.scenario?.tabella(davanti), !caso.nomiCTE.contains(where: { uguali($0, davanti) }) {
            return "Il comando non legge la tabella \(tabella.nome)."
                + (unaTabellaSola(punto, caso) ?? (caso.comando.contains { $0.e("FROM") } ? " Collegala con JOIN." : ""))
        }
        // Una CTE o una query fra parentesi con un nome: le sue colonne sono quelle della query che la definisce.
        let fonti = caso.fonti(visteDa: punto), cte = caso.nomiCTE.first { uguali($0, davanti) }
        if let fonte = fonti.first(where: { uguali($0.chiamata, davanti) }) {
            let origine = fonte.nome ?? davanti, definita = fonte.nome == nil || caso.nomiCTE.contains { uguali($0, origine) }
            return "\(davanti) non mostra una colonna chiamata \(nome). "
                + (definita ? "Aggiungila alla query che definisce \(origine)." : "Controlla i nomi scritti quando hai creato \(origine).")
        }
        if let fonte = fonti.first(where: { uguali($0.nome ?? "", davanti) }) {
            return "In questa query \(davanti) si chiama \(fonte.chiamata): scrivi \(fonte.chiamata).\(nome)."
        }
        if let cte { return "Questa parte della query non legge \(cte), quindi non trova la sua colonna \(nome). " + perLeggere(nome, da: cte, punto, caso) }
        // «titolo.libri»
        if citate.contains(where: { uguali($0.alias ?? $0.tabella.nome, nome) && $0.tabella.haCampo(davanti) }) {
            return "Davanti al punto va la tabella, dopo va la colonna: scrivi \(nome).\(davanti)."
        }
        let testo = "Davanti al punto c’è \(davanti), che in questa query non è il nome di una tabella."
        if let simile = Self.piuSimile(davanti, citate.map { $0.alias ?? $0.tabella.nome } + caso.nomiCTE) {
            return testo + " Forse cercavi \(simile)."
        }
        // «FROM ordini WHERE o.stato»: manca l'abbreviazione dopo la tabella.
        let possibili = davanti.count > 3 ? [] : citate.filter { $0.alias == nil && $0.tabella.haCampo(nome) }.map(\.tabella.nome)
        let breve = possibili.first { $0.hasPrefix(davanti.lowercased()) } ?? (possibili.count == 1 ? possibili[0] : nil)
        return testo + (breve.map { " Se \(davanti) abbrevia \($0), scrivilo subito dopo il nome della tabella: \($0) \(davanti)." } ?? "")
    }

    // MARK: Scrittura del comando

    private func scrittura(_ caso: CasoErrore) -> Testo? {
        let errore = ErroreDiScrittura(caso)
        // Con il punto e virgola finale SQLite scrive «near ";"», senza scrive «incomplete input»: è lo stesso errore.
        if caso.contiene("incomplete input") || caso.contiene("near \";\": syntax error") && errore.incompleta {
            return ("Il comando è incompleto",
                    "Il comando finisce prima del previsto. " + (errore.causa ?? "Controlla se manca una parentesi chiusa, "
                    + "un END oppure l’ultima parte di una condizione."), consiglio("near"))
        }
        if caso.contiene("syntax error") {
            let titolo = "Il comando non è scritto correttamente"
            guard let vicino = caso.fra("near \"", "\": syntax"), !vicino.isEmpty else {
                return (titolo, "SQLite non riesce a leggere il comando.", consiglio("near"))
            }
            let causa = caso.punto == nil ? nil : errore.causa
            // Un segno da solo, come una virgola, si confonderebbe con la punteggiatura della frase.
            let segno = !vicino.contains { $0.isLetter || $0.isNumber }
            return (titolo, "SQLite si è fermato vicino a \(segno ? "«\(vicino)»" : vicino)."
                    + (causa.map { " " + $0 } ?? ""), consiglio("near"))
        }
        if caso.contiene("no tables specified") {
            return ("Manca FROM", "Con l’asterisco devi indicare da quale tabella leggere, per esempio SELECT * FROM prodotti;", nil)
        }
        if caso.contiene("JOIN clause is required before ON") {
            return ("Manca JOIN", "ON segue JOIN e il nome della tabella da collegare.", nil)
        }
        if let tipo = caso.dopo("unknown join type: ") {
            return ("Collegamento non riconosciuto", "\(tipo) JOIN non esiste. Scrivi JOIN, oppure LEFT JOIN per tenere "
                    + "anche le righe senza corrispondenza.", nil)
        }
        if caso.contiene("has more than one primary key") {
            return ("Più di una chiave primaria", "Una tabella ha una sola PRIMARY KEY. Se la formano più colonne, scrivile insieme "
                    + "in fondo all’elenco: PRIMARY KEY (ordine_id, prodotto_id).", nil)
        }
        if caso.contiene("in foreign key definition"), let nome = caso.fra("unknown column \"", "\"") {
            return ("Colonna non trovata", definitaDopo(nome, caso) ?? "FOREIGN KEY nomina la colonna \(nome), che la tabella non definisce.", nil)
        }
        if caso.contiene("AUTOINCREMENT is only allowed") {
            return ("AUTOINCREMENT fuori posto", "AUTOINCREMENT va soltanto dopo INTEGER PRIMARY KEY, scritto per intero.", nil)
        }
        if caso.contiene("clause should come after") {
            return ("L’ordinamento va in fondo",
                    "Quando unisci più query, ORDER BY e LIMIT si scrivono una volta sola, dopo l’ultima.", nil)
        }
        return nil
    }

    // MARK: Funzioni e gruppi

    private func funzioni(_ caso: CasoErrore) -> Testo? {
        let gruppo = "Funzione di gruppo nel punto sbagliato"
        if caso.contiene("not allowed in the GROUP BY clause") {
            return (gruppo, "In GROUP BY vanno le colonne che formano i gruppi. Totali e conteggi si calcolano dopo.", nil)
        }
        if caso.contiene("misuse of aggregate", "misuse of aliased aggregate") {
            // Una query fra parentesi senza FROM usa le righe di quella esterna.
            if let punto = caso.punto, caso.clausola(punto) == "SELECT",
               !caso.parole(caso.query(attornoA: punto)).contains(where: { $0.testo == "FROM" }) {
                return ("Manca FROM", "La query che usa \(caso.comando[punto].testo) non dice da quale tabella leggere i dati. "
                        + "Dopo le colonne scrivi FROM e il nome della tabella.", nil)
            }
            return (gruppo, aggregato(caso), nil)
        }
        if caso.contiene("misuse of window function"), let funzione = senzaOver(caso) {
            return ("Manca OVER", "Una funzione finestra richiede OVER, per esempio \(funzione) OVER (ORDER BY id).", nil)
        }
        if caso.contiene("no such window") {
            return ("Mancano le parentesi", "Dopo OVER servono le parentesi, per esempio OVER (ORDER BY id).", nil)
        }
        if caso.contiene("misuse of window function", "misuse of aliased window function") {
            return ("Funzione finestra nel punto sbagliato",
                    "Una funzione finestra si calcola dopo WHERE. Mettila in una CTE e filtra il suo risultato "
                    + "nella query esterna.", nil)
        }
        if caso.contiene("GROUP BY clause is required before HAVING", "HAVING clause on a non-aggregate") {
            return ("HAVING senza gruppi", "HAVING filtra i gruppi: prima serve GROUP BY. " + (caso.comando.contains { $0.e("OVER") }
                ? "Per filtrare il risultato di una funzione finestra mettila in una CTE e usa WHERE nella query esterna."
                : "Per scegliere le singole righe usa WHERE."), nil)
        }
        if caso.contiene("DISTINCT aggregates must have exactly one argument") {
            return ("Numero di argomenti sbagliato", "Fra le parentesi, dopo DISTINCT va una colonna sola.", nil)
        }
        if caso.contiene("wrong number of arguments") {
            return ("Numero di argomenti sbagliato", argomenti(caso), nil)
        }
        return nil
    }

    /// La funzione finestra scritta senza OVER, anche quando un'altra lo ha: «RANK()», «LAG(prezzo)».
    private func senzaOver(_ caso: CasoErrore) -> String? {
        let finestra: Set<String> = ["ROW_NUMBER", "RANK", "DENSE_RANK", "PERCENT_RANK", "CUME_DIST", "NTILE", "LAG", "LEAD", "FIRST_VALUE",
                                     "LAST_VALUE", "NTH_VALUE"]
        for i in caso.comando.indices where finestra.contains(caso.comando[i].maiuscolo) && caso.elemento(i + 1)?.tipo == .apre {
            guard let chiusa = caso.chiusura(di: i + 1), caso.elemento(chiusa + 1)?.e("OVER") != true else { continue }
            let argomenti = caso.comando[(i + 2)..<chiusa], semplici: Set<TokenSQL.Tipo> = [.nome, .numero, .testo, .punto, .virgola]
            let scritti = argomenti.map { $0.tipo == .virgola ? ", " : $0.testo }.joined()
            return "\(caso.comando[i].maiuscolo)(\(argomenti.allSatisfy { semplici.contains($0.tipo) } ? scritti : "…"))"
        }
        return nil
    }

    private func argomenti(_ caso: CasoErrore) -> String {
        let nome = caso.fra("function ", "(") ?? "usata", punto = caso.punto
        if let punto, caso.elemento(punto + 1)?.tipo == .apre, caso.elemento(punto + 2)?.tipo == .chiude {
            return "Fra le parentesi di \(nome) manca il valore, di solito il nome di una colonna."
        }
        // «ROUND(AVG(prezzo, 2))»: il numero di decimali è finito fra le parentesi di AVG.
        if let punto, caso.aperte(prima: punto).last.flatMap({ caso.elemento($0 - 1) })?.maiuscolo == "ROUND", nome.uppercased() != "ROUND" {
            return "Chiudi la parentesi di \(nome) prima della virgola: ROUND(\(nome)(…), 2)."
        }
        let asterisco = punto.map { caso.elemento($0 + 2)?.testo == "*" } ?? false
        return AltriDatabase.argomenti(nome, conAsterisco: asterisco)
            ?? "La funzione \(nome) riceve troppi o troppo pochi valori fra parentesi."
    }

    /// COUNT, SUM, AVG, MIN o MAX dove non si possono usare. Il rimedio dipende da ciò che si vuole fare: HAVING per
    /// scegliere i gruppi, una query fra parentesi per confrontare ogni riga con un totale.
    private func aggregato(_ caso: CasoErrore) -> String {
        guard let punto = caso.punto else {
            return "Qui una funzione di gruppo non si può usare direttamente. Calcola il suo valore in una query fra parentesi."
        }
        let parole = caso.parole(caso.query(attornoA: punto)).map(\.testo)
        // Dentro le parentesi di un'altra funzione di gruppo, come in MAX(COUNT(*)).
        let esterna = caso.aperte(prima: punto).last.flatMap { caso.elemento($0 - 1)?.maiuscolo }
        if let esterna, ["COUNT", "SUM", "AVG", "MIN", "MAX"].contains(esterna) {
            return "Una funzione di gruppo non può contenerne un’altra. Calcola la prima in una CTE o in una sottoquery, "
                + "poi la seconda sul suo risultato."
        }
        // Se WHERE usa il nome dato con AS, SQLite indica la funzione scritta in SELECT.
        let clausola = caso.clausola(punto)
        guard clausola == "WHERE" || clausola == "SELECT" && parole.contains("WHERE") else {
            return clausola == "ORDER" && !parole.contains("GROUP")
                ? "Per ordinare in base a un conteggio o a un totale servono i gruppi: aggiungi GROUP BY prima di ORDER BY."
                : "Qui una funzione di gruppo non si può usare direttamente. Calcola il suo valore in una query fra parentesi."
        }
        let gruppi = "Per filtrare i gruppi usa HAVING dopo GROUP BY."
        if parole.contains("GROUP") {
            return "WHERE sceglie le righe prima che si formino i gruppi, quindi non può usare COUNT, SUM, AVG, MIN e MAX. " + gruppi
        }
        let inizio = "COUNT, SUM, AVG, MIN e MAX riassumono più righe, mentre WHERE ne guarda una per volta. "
        let confronto = "Per confrontare ogni riga con un totale o con un massimo, calcolalo in una query fra parentesi."
        return inizio + (clausola == "WHERE" && !confrontaConUnNumero(caso, punto) ? confronto : gruppi + " " + confronto)
    }

    /// Vero per «COUNT(*) > 1» e «1 < COUNT(*)», falso per «prezzo = MAX(prezzo)».
    private func confrontaConUnNumero(_ caso: CasoErrore, _ punto: Int) -> Bool {
        let chiusa = caso.comando.indices.first { $0 > punto + 1 && caso.comando[$0].tipo == .chiude
            && caso.comando[$0].profondita == caso.comando[punto].profondita }
        let dopo = chiusa.flatMap { caso.elemento($0 + 1)?.tipo == .operatore ? caso.elemento($0 + 2)?.tipo : nil }
        let prima = caso.elemento(punto - 1)?.tipo == .operatore ? caso.elemento(punto - 2)?.tipo : nil
        return dopo == .numero || prima == .numero
    }

    // MARK: Modifiche e transazioni

    private func modifiche(_ caso: CasoErrore) -> Testo? {
        if caso.contiene("constraint failed") {
            return ("La modifica viola una regola", vincolo(caso.messaggio), consiglio("constraint failed"))
        }
        if caso.contiene("foreign key mismatch"), let tabella = caso.fra("referencing \"", "\"") {
            let esempio = caso.scenario?.tabella(tabella)?.haCampo("id") == true ? ", per esempio \(tabella)(id)" : ""
            return ("Riferimento a una colonna senza chiave",
                    "La chiave esterna indica una colonna di \(tabella) che non è una chiave. "
                    + "Dopo REFERENCES va la chiave primaria\(esempio).", consiglio("constraint failed"))
        }
        if caso.contiene("cannot start a transaction within a transaction") {
            return ("Una transazione è già aperta",
                    "Prima di un nuovo BEGIN chiudi quella in corso con COMMIT o ROLLBACK, "
                    + "oppure ripristina la copia.", consiglio("constraint failed"))
        }
        if caso.contiene("no transaction is active") {
            let ultima = caso.verbiPrecedenti.last { ["COMMIT", "END", "ROLLBACK"].contains($0) }
            return ("Nessuna transazione aperta",
                    "COMMIT e ROLLBACK chiudono una transazione iniziata con BEGIN, e qui nessuna è aperta. "
                    + (ultima.map { "L’ha già chiusa \($0): togli \(caso.verbo)." } ?? "Scrivi BEGIN prima delle modifiche."), nil)
        }
        if caso.contiene("all VALUES must have") {
            return ("Numero di valori sbagliato",
                    "Dopo VALUES, ogni gruppo fra parentesi deve avere lo stesso numero di valori.", nil)
        }
        if let cte = caso.fra("table ", " has "), let valori = caso.fra(" has ", " values for "), let colonne = caso.fra(" values for ", " columns"),
           caso.nomiCTE.contains(where: { uguali($0, cte) }) {
            return colonneElencate(cte, colonne, valori)
        }
        if let colonne = caso.fra("expected ", " columns for '"), let vista = caso.fra("columns for '", "'"),
           let valori = caso.messaggio.components(separatedBy: "but got ").dropFirst().last {
            return colonneElencate(vista, colonne, valori)
        }
        if caso.contiene("values were supplied", "values for") {
            return ("Numero di valori sbagliato",
                    "I valori non corrispondono alle colonne. Scrivi i nomi delle colonne dopo la tabella "
                    + "e un valore per ciascuna, nello stesso ordine." + (decimale(caso) ?? ""), nil)
        }
        if let vista = caso.dopo("use DROP VIEW to delete view ") {
            return ("È una vista, non una tabella", "Per eliminare \(vista) scrivi DROP VIEW \(vista).", nil)
        }
        if let tabella = caso.dopo("use DROP TABLE to delete table ") {
            return ("È una tabella, non una vista", "Per eliminare \(tabella) scrivi DROP TABLE \(tabella).", nil)
        }
        if caso.contiene("views may not be indexed") {
            return ("Una vista non ha indici", "Una vista non contiene dati suoi. Crea l’indice sulla tabella da cui li legge.", nil)
        }
        if caso.contiene("column to a view", "may not be altered") {
            return ("Una vista non si modifica", "Per cambiare le colonne di una vista eliminala con DROP VIEW e creala di nuovo.", nil)
        }
        if caso.contiene("because it is a view") {
            return ("Una vista non si modifica",
                    "Una vista mostra dati che stanno in altre tabelle. Modifica la tabella di origine.", nil)
        }
        if caso.contiene("datatype mismatch") {
            let modifica = caso.comando.contains { $0.e("INSERT") || $0.e("UPDATE") }
            return ("Tipo di valore non adatto",
                    modifica ? "Una chiave INTEGER PRIMARY KEY accetta solo numeri interi."
                        : "LIMIT e OFFSET vogliono un numero intero.", nil)
        }
        return nil
    }

    /// «VALUES (91, 'Colla', 10,5)»: c'è un valore di troppo, e una sola virgola è senza spazio, fra due numeri. Se nessuna virgola
    /// ha uno spazio accanto non si può dire quale separa dei decimali.
    private func decimale(_ caso: CasoErrore) -> String? {
        let numeri = caso.messaggio.split(separator: " ").compactMap { Int($0) }
        // «table t has 3 columns but 4 values were supplied», «4 values for 3 columns»
        guard numeri.count >= 2, case let (prima, dopo) = (numeri[numeri.count - 2], numeri[numeri.count - 1]),
              (caso.contiene("supplied") ? dopo - prima : prima - dopo) == 1 else { return nil }
        let comando = caso.comando
        let strette = comando.indices.filter { i in
            comando[i].tipo == .virgola && i + 1 < comando.count && comando[i].intervallo.upperBound == comando[i + 1].intervallo.lowerBound
        }
        guard strette.count == 1, let numero = caso.conDecimali(strette[0]) else { return nil }
        return " Se \(comando[strette[0] - 1].testo),\(comando[strette[0] + 1].testo) è un numero solo, scrivilo con il punto: \(numero)."
    }

    /// «WITH a(x, y) AS (SELECT 1)»
    private func colonneElencate(_ nome: String, _ colonne: String, _ valori: String) -> Testo {
        ("Le colonne non corrispondono", "Accanto al nome di \(nome) \(colonne == "1" ? "è elencata 1 colonna" : "sono elencate \(colonne) colonne"), "
            + "ma la sua query ne mostra \(valori).", nil)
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

    private func risultato(_ caso: CasoErrore) -> Testo? {
        if caso.contiene("do not have the same number of result columns") {
            return ("Le due query non hanno le stesse colonne",
                    "UNION, UNION ALL, EXCEPT e INTERSECT uniscono risultati con lo stesso numero di colonne.", nil)
        }
        if caso.contiene("row value misused"), let elenco = elencoFuoriPosto(caso) { return ("Più valori dove ne serve uno", elenco, nil) }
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

    /// Un elenco di valori o di colonne fra parentesi dove ne serve uno solo.
    private func elencoFuoriPosto(_ caso: CasoErrore) -> String? {
        var elenco = false
        for i in caso.comando.indices.dropFirst() where caso.comando[i].tipo == .apre {
            let prima = caso.comando[i - 1], livello = caso.comando[i].profondita + 1
            let interno = caso.comando[(i + 1)...].prefix { $0.profondita >= livello }
            guard interno.contains(where: { $0.tipo == .virgola && $0.profondita == livello }), interno.first?.e("SELECT") != true
            else { continue }
            elenco = elenco || !prima.eNome && !prima.e("IN") && !prima.e("VALUES")
            if ["=", "=="].contains(prima.testo) { return "Per confrontare con più valori scrivi IN al posto di \(prima.testo)." }
            if ["<>", "!="].contains(prima.testo) { return "Per escludere più valori scrivi NOT IN al posto di \(prima.testo)." }
            if prima.e("BY"), i > 1 { return "Dopo \(caso.comando[i - 2].maiuscolo) BY scrivi le colonne senza parentesi." }
            if prima.e("SELECT") || prima.e("DISTINCT") { return "Dopo \(prima.maiuscolo) scrivi le colonne senza parentesi." }
        }
        return elenco ? "Fra parentesi c’è un elenco, ma in questo punto serve un valore solo." : nil
    }

    // MARK: Nomi simili

    /// Il nome più vicino, se la differenza è di una o due lettere.
    static func piuSimile(_ nome: String, _ candidati: [String], distanza massima: Int? = nil) -> String? {
        let cercato = nome.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        // Proporre lo stesso nome non aiuta.
        return candidati.filter { !uguali($0, nome) }.map { ($0, distanza(cercato, $0.lowercased())) }
            // Fra nomi di una lettera sola la distanza non dice nulla.
            .filter { $0.1 < cercato.count && $0.1 <= massima ?? (cercato.count <= 4 ? 1 : 2) }
            // A parità di distanza vince chi ha la stessa iniziale: DSC è DESC, non ASC.
            .min { ($0.1, $0.0.first?.lowercased() == cercato.first?.lowercased() ? 0 : 1, $0.0)
                < ($1.1, $1.0.first?.lowercased() == cercato.first?.lowercased() ? 0 : 1, $1.0) }?.0
    }

    /// Quante lettere cambiano fra due parole. Due lettere scambiate di posto, come in FORM, contano una volta.
    private static func distanza(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var righe = [Array(0...b.count)]
        for i in 1...a.count {
            var riga = [i]
            for j in 1...b.count {
                var minimo = min(righe[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1), righe[i - 1][j] + 1, riga[j - 1] + 1)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { minimo = min(minimo, righe[i - 2][j - 2] + 1) }
                riga.append(minimo)
            }
            righe.append(riga)
        }
        return righe[a.count][b.count]
    }
}

private extension TokenSQL {
    /// Un testo o un commento può contenere qualunque carattere; altrove questi sono errori.
    private var libero: Bool { tipo == .testo || tipo == .sconosciuto || tipo == .nomeRacchiuso }

    /// Vero se contiene un carattere che somiglia a uno di SQL.
    var daRiscrivere: Bool { conVirgoletteTipografiche || conSpazioSpeciale || conTrattinoLungo }

    /// Virgolette e apici «tipografici», che SQL non riconosce come delimitatori.
    var conVirgoletteTipografiche: Bool { !libero && testo.contains { "‘’“”´".contains($0) } }

    /// I trattini che i programmi di scrittura mettono al posto di «-» e di «--», e il segno meno della matematica.
    var conTrattinoLungo: Bool { !libero && testo.contains { "–—−".contains($0) } }

    /// Per esempio lo spazio unificatore, che si scrive anche con Opzione e barra spaziatrice.
    var conSpazioSpeciale: Bool { !libero && testo.unicodeScalars.contains(where: \.properties.isWhitespace) }
}
