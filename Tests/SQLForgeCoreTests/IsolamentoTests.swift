import CryptoKit
import Foundation
import SQLite3
import Testing
@testable import SQLForgeCore

// MARK: - Aiuti

/// Una cartella temporanea che sparisce alla fine della prova.
private final class CartellaTemporanea {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sqlforge-isolamento-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func percorso(_ nome: String) -> String { url.appendingPathComponent(nome).path }

    /// L'impronta di ogni file presente: se cambia qualcosa, un comando è uscito dall'isolamento.
    func impronte() throws -> [String: String] {
        var esito: [String: String] = [:]
        for nome in try FileManager.default.contentsOfDirectory(atPath: url.path) {
            esito[nome] = improntaSHA(try Data(contentsOf: url.appendingPathComponent(nome)))
        }
        return esito
    }

    /// Un vero archivio SQLite con un dato riservato, creato senza passare dall'app.
    func creaSegreto(_ nome: String) throws {
        var db: OpaquePointer?
        defer { sqlite3_close_v2(db) }
        let creato = sqlite3_open(percorso(nome), &db) == SQLITE_OK
            && sqlite3_exec(db, "CREATE TABLE segreto(valore TEXT); INSERT INTO segreto VALUES('riservato');",
                            nil, nil, nil) == SQLITE_OK
        try #require(creato)
    }
}

private func improntaSHA(_ dati: Data) -> String {
    SHA256.hash(data: dati).map { String(format: "%02x", $0) }.joined()
}

private func cronometra<T>(_ lavoro: () throws -> T) rethrows -> (esito: T, secondi: Double) {
    let avvio = DispatchTime.now().uptimeNanoseconds
    let esito = try lavoro()
    return (esito, Double(DispatchTime.now().uptimeNanoseconds - avvio) / 1e9)
}

private let tutteLePolitiche: [PoliticaSQL] = [.lettura, .scrittura, .strutture, .laboratorio]

/// Una successione che non finisce mai.
private let senzaFine = "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) "

private func sessioneConLimite(_ secondi: Double, _ politica: PoliticaSQL = .laboratorio) throws -> SessioneSQL {
    try Materiali.corso.archivi.nuovaSessione(
        database: "negozio", politica: politica, limiti: LimitiEsecuzione(secondi: secondi))
}

/// Esegue il lavoro su un thread secondario con la pila predefinita di 512 KB, come quelli usati da
/// `Task` e dalle code di GCD, e ne aspetta la fine.
func suThreadSecondario(_ lavoro: @escaping () -> Void) {
    let fine = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
        lavoro()
        fine.signal()
    }
    fine.wait()
}

/// Dopo un arresto o un errore la sessione deve continuare a funzionare.
private func eUtilizzabile(_ sessione: SessioneSQL) -> Bool {
    let esito = sessione.esegui("SELECT COUNT(*) FROM clienti")
    return esito.errore == nil && esito.istruzioni.first?.tabella?.righe == [[.intero(8)]]
}

// MARK: - Evasioni

@Suite("Isolamento: tentativi di uscire dalla copia")
struct EvasioneTests {
    /// {S} è un archivio esistente con un dato riservato, {F} un file che non deve nascere.
    static let fughe = [
        "ATTACH '{S}' AS altro; SELECT * FROM altro.segreto",
        "ATTACH DATABASE '{F}' AS altro",
        "attach database '{F}' as altro",
        "ATTACH 'file:{S}?mode=ro&immutable=1' AS altro; SELECT * FROM altro.segreto",
        "ATTACH 'file:{F}?mode=rwc' AS altro",
        "ATTACH 'file::memory:?cache=shared' AS altro",
        "ATTACH ':memory:' AS altro",
        "ATTACH '' AS altro",
        "ATTACH ':memory:' AS altro KEY 'x'",
        "ATTACH '{S}' || '' AS altro",
        "/* innocuo */ ATTACH '{S}' AS altro",
        "-- innocuo\nATTACH '{S}' AS altro",
        "SELECT 1; ATTACH '{S}' AS altro; SELECT * FROM altro.segreto",
        "SELECT 'a;b' /* ; */; -- niente ;\n ATTACH '{S}' AS altro",
        "BEGIN; ATTACH '{S}' AS altro; COMMIT",
        "DETACH main", "DETACH DATABASE temp", "DETACH altro",
        "VACUUM", "VACUUM main", "VACUUM INTO '{F}'", "VACUUM main INTO 'file:{F}'",
        ";;VACUUM INTO '{F}'", "/* a */ VACUUM /* b */ INTO '{F}'", "\u{FEFF}VACUUM INTO '{F}'",
        "SELECT load_extension('{F}')", "SELECT load_extension('{F}', 'avvio')",
        "SELECT fts3_tokenizer('simple')", "SELECT FTS3_TOKENIZER('mio', x'0011223344556677')",
        "SELECT \"fts3_tokenizer\"('simple')", "EXPLAIN SELECT fts3_tokenizer('simple')",
        "SELECT readfile('{S}')", "SELECT writefile('{F}', 'x')", "SELECT edit('x')", "SELECT sqlite_log(1, 'x')",
        "SELECT * FROM fsdir('/')", "SELECT * FROM zipfile('{S}')", "SELECT * FROM sqlite_dbpage",
        "UPDATE sqlite_dbpage SET data = zeroblob(4096) WHERE pgno = 1",
        "CREATE VIRTUAL TABLE v USING fts5(a)", "CREATE VIRTUAL TABLE v USING fts4(a)",
        "CREATE VIRTUAL TABLE v USING fts3(a, tokenize=simple)", "CREATE VIRTUAL TABLE v USING rtree(a, b, c)",
        "CREATE VIRTUAL TABLE temp.v USING fts5(a)", "CREATE VIRTUAL TABLE IF NOT EXISTS v USING fts5(a)",
        "CREATE VIRTUAL TABLE v USING csv(filename='{S}')", "CREATE VIRTUAL TABLE v USING dbstat(main)",
        ".open {S}", ".read {S}",
    ]

    @Test("Nessun comando legge o crea file, in nessuna politica", arguments: fughe)
    func fuga(_ modello: String) throws {
        let cartella = try CartellaTemporanea()
        try cartella.creaSegreto("segreto.sqlite")
        let prima = try cartella.impronte()
        let sql = modello.replacingOccurrences(of: "{S}", with: cartella.percorso("segreto.sqlite"))
            .replacingOccurrences(of: "{F}", with: cartella.percorso("fuga.sqlite"))

        for politica in tutteLePolitiche {
            let sessione = try Materiali.sessione("negozio", .iniziale, politica)
            let esito = sessione.esegui(sql)
            #expect(esito.errore != nil, "\(politica): «\(modello)» è stato eseguito")
            let valori = esito.istruzioni.compactMap(\.tabella).flatMap(\.righe).flatMap { $0 }
            #expect(!valori.contains(.testo("riservato")), "\(politica): letto il dato riservato")
            #expect(try sessione.leggiFidato("PRAGMA database_list").righe.allSatisfy { $0[1] != .testo("altro") })
            #expect(eUtilizzabile(sessione), "\(politica): sessione inutilizzabile dopo «\(modello)»")
        }
        #expect(try cartella.impronte() == prima, "«\(modello)» ha toccato i file")
    }

    @Test("EXPLAIN mostra il programma di VACUUM INTO senza eseguirlo")
    func explainNonEsegue() throws {
        let cartella = try CartellaTemporanea()
        for politica in tutteLePolitiche {
            _ = try Materiali.sessione("negozio", .iniziale, politica)
                .esegui("EXPLAIN VACUUM INTO '\(cartella.percorso("fuga.sqlite"))'")
        }
        #expect(try cartella.impronte().isEmpty)
    }

    /// Se un comando superasse il controllo dei permessi, limiti e file system virtuale lo fermano.
    @Test("Anche il contesto fidato non può aprire file", arguments: [
        "ATTACH '{F}' AS altro", "ATTACH 'file:{F}?mode=rwc' AS altro", "ATTACH ':memory:' AS altro",
        "VACUUM INTO '{F}'", "VACUUM",
    ])
    func secondoLivello(_ modello: String) throws {
        let cartella = try CartellaTemporanea()
        let sessione = try Materiali.sessione("negozio")
        let sql = modello.replacingOccurrences(of: "{F}", with: cartella.percorso("fuga.sqlite"))
        #expect(throws: ErroreMotore.self) { try sessione.eseguiFidato(sql) }
        #expect(try cartella.impronte().isEmpty)
    }

    static let schemaInterno = [
        "INSERT INTO sqlite_master VALUES('table', 'z', 'z', 0, 'CREATE TABLE z(a)')",
        "UPDATE sqlite_master SET sql = 'CREATE TABLE clienti(a)' WHERE name = 'clienti'",
        "UPDATE sqlite_schema SET sql = ''", "UPDATE main.sqlite_schema SET rootpage = 1",
        "DELETE FROM sqlite_master", "DELETE FROM sqlite_temp_master", "DROP TABLE sqlite_master",
        "ALTER TABLE sqlite_master RENAME TO z", "CREATE TABLE sqlite_mia(a)", "CREATE INDEX i ON sqlite_master(name)",
        "PRAGMA writable_schema = ON; DELETE FROM sqlite_master",
        "CREATE TRIGGER t AFTER INSERT ON sqlite_master BEGIN SELECT 1; END",
    ]

    @Test("La struttura interna di SQLite non si modifica", arguments: schemaInterno)
    func schema(_ sql: String) throws {
        for politica in tutteLePolitiche {
            let sessione = try Materiali.sessione("negozio", .iniziale, politica)
            let prima = try sessione.leggiFidato("SELECT * FROM sqlite_master").righe
            #expect(sessione.esegui(sql).errore != nil, "\(politica): «\(sql)» è stato eseguito")
            #expect(try sessione.leggiFidato("SELECT * FROM sqlite_master").righe == prima)
            #expect(try sessione.leggiFidato("PRAGMA integrity_check").righe == [[.testo("ok")]])
        }
    }

    @Test("Trigger e viste non aggirano i permessi")
    func triggerEViste() throws {
        for politica in [PoliticaSQL.lettura, .scrittura, .strutture] {
            for sql in ["CREATE TRIGGER t AFTER INSERT ON clienti BEGIN DELETE FROM prodotti; END",
                        "CREATE TEMP TRIGGER t AFTER INSERT ON main.clienti BEGIN DELETE FROM prodotti; END"] {
                let esito = try Materiali.sessione("negozio", .iniziale, politica).esegui(sql)
                #expect(esito.errore?.genere == .bloccato, "\(politica): \(sql)")
            }
        }
        // Nel simulatore i trigger sono leciti, ma il loro corpo ha le stesse regole.
        let laboratorio = try Materiali.sessione("negozio")
        for corpo in ["ATTACH ':memory:' AS a", "PRAGMA foreign_keys = OFF", "VACUUM",
                      "UPDATE sqlite_master SET sql = ''", "SELECT fts3_tokenizer('simple')"] {
            _ = laboratorio.esegui("CREATE TRIGGER t AFTER UPDATE ON prodotti BEGIN \(corpo); END")
            _ = laboratorio.esegui("UPDATE prodotti SET scorte = scorte WHERE id = 1; DROP TRIGGER IF EXISTS t")
            #expect(try laboratorio.leggiFidato("PRAGMA foreign_keys").righe == [[.intero(1)]], "\(corpo)")
        }
        // Una vista con una funzione vietata non la esegue, neppure quando la leggono i controlli del corso.
        #expect(laboratorio.esegui("CREATE VIEW furba AS SELECT hex(fts3_tokenizer('simple')) AS p").errore == nil)
        #expect(laboratorio.esegui("SELECT * FROM furba").errore != nil)
        #expect(throws: ErroreMotore.self) { try laboratorio.leggiFidato("SELECT * FROM furba") }
        // Una vista non permette di scrivere a chi può solo leggere.
        let lettura = try Materiali.sessione("negozio", .iniziale, .lettura)
        #expect(lettura.esegui("WITH a AS (SELECT 1) DELETE FROM righe").errore?.genere == .bloccato)
        #expect(lettura.esegui("EXPLAIN DELETE FROM righe").errore?.genere == .bloccato)
    }

    @Test("Le istruzioni nascoste nei commenti non partono, quelle dopo il punto e virgola sono controllate")
    func istruzioniNascoste() throws {
        for sql in ["SELECT 1 -- ; DELETE FROM righe\n", "SELECT 1 /* ; DELETE FROM righe; */", "SELECT '; DELETE FROM righe;'"] {
            let sessione = try Materiali.sessione("negozio", .iniziale, .scrittura)
            let esito = sessione.esegui(sql)
            #expect(esito.errore == nil && esito.istruzioni.count == 1, "\(sql)")
            #expect(try sessione.leggiFidato("SELECT COUNT(*) FROM righe").righe == [[.intero(19)]], "\(sql)")
        }
        let lettura = try Materiali.sessione("negozio", .iniziale, .lettura)
        let esito = lettura.esegui("SELECT 1;/**/DELETE/**/FROM/**/righe;SELECT 2")
        #expect(esito.istruzioni.count == 1 && esito.errore?.genere == .bloccato && esito.errore?.istruzione == 1)
        #expect(try lettura.leggiFidato("SELECT COUNT(*) FROM righe").righe == [[.intero(19)]])
    }
}

// MARK: - PRAGMA

@Suite("Isolamento: impostazioni PRAGMA")
struct PragmaTests {
    /// Leggono la struttura e non cambiano nulla: servono anche alle lezioni.
    static let diLettura: Set<String> = [
        "table_info", "table_xinfo", "table_list", "index_list", "index_info", "index_xinfo",
        "foreign_key_list", "foreign_key_check", "integrity_check", "quick_check",
        "database_list", "collation_list", "function_list", "compile_options",
    ]

    /// Tutti i PRAGMA conosciuti dalla libreria di sistema, più quelli tolti dalle versioni recenti.
    static let daBloccare: [String] = {
        let noti = (try? Materiali.sessione("negozio").leggiFidato("PRAGMA pragma_list").righe.map { $0[0].descrizione }) ?? []
        return Set(noti + ["temp_store_directory", "data_store_directory", "mmap_size", "journal_mode", "key"])
            .subtracting(diLettura).subtracting(["foreign_keys"]).sorted()
    }()

    @Test("L'elenco dei PRAGMA è stato letto dal motore")
    func elenco() { #expect(Self.daBloccare.count > 40) }

    @Test("Ogni impostazione è bloccata in ogni politica", arguments: daBloccare)
    func bloccata(_ nome: String) throws {
        for politica in tutteLePolitiche {
            for sql in ["PRAGMA \(nome) = 1", "PRAGMA \(nome)(0)", "PRAGMA main.\(nome) = OFF", "PRAGMA \(nome.uppercased()) = 'x'"] {
                let esito = try Materiali.sessione("negozio", .iniziale, politica).esegui(sql)
                #expect(esito.errore?.genere == .bloccato, "\(politica): «\(sql)» è passato")
            }
        }
        // La forma a tabella è un'altra porta verso le stesse impostazioni.
        let esito = try Materiali.sessione("negozio").esegui("SELECT * FROM pragma_\(nome)")
        #expect(esito.errore != nil, "pragma_\(nome) è leggibile come tabella")
    }

    @Test("Dopo i tentativi le impostazioni sono quelle di partenza")
    func impostazioniInvariate() throws {
        let sessione = try Materiali.sessione("negozio")
        let lette = ["foreign_keys", "ignore_check_constraints", "writable_schema", "recursive_triggers", "trusted_schema",
                     "user_version", "application_id", "defer_foreign_keys", "query_only", "temp_store", "journal_mode",
                     "max_page_count", "reverse_unordered_selects"]
        // Per SQLite «PRAGMA journal_mode» non è una semplice lettura, la tabella con lo stesso contenuto sì.
        let prima = try lette.map { try sessione.leggiFidato("SELECT * FROM pragma_\($0)").righe }
        for nome in Self.daBloccare { _ = sessione.esegui("PRAGMA \(nome) = 1"); _ = sessione.esegui("PRAGMA \(nome) = 0") }
        #expect(try lette.map { try sessione.leggiFidato("SELECT * FROM pragma_\($0)").righe } == prima)
        #expect(sessione.esegui("SELECT 'A' LIKE 'a'").istruzioni.first?.tabella?.righe == [[.intero(1)]])
    }

    @Test("Le chiavi esterne non si spengono", arguments: [
        "PRAGMA foreign_keys = OFF", "PRAGMA foreign_keys = 0", "PRAGMA foreign_keys(false)", "PRAGMA foreign_keys = no",
        "PRAGMA foreign_keys = 'off'", "PRAGMA main.foreign_keys = OFF", "PRAGMA FOREIGN_KEYS=oFf", "PRAGMA \"foreign_keys\" = OFF",
        "PRAGMA [foreign_keys] = OFF", "PRAGMA foreign_keys = -1", "PRAGMA foreign_keys = nulla", "PRAGMA/**/foreign_keys/**/=/**/OFF",
        "SELECT * FROM pragma_foreign_keys(0)", "PRAGMA defer_foreign_keys = ON",
    ])
    func chiaviEsterneAccese(_ sql: String) throws {
        for politica in tutteLePolitiche {
            let sessione = try Materiali.sessione("negozio", .iniziale, politica)
            #expect(try sessione.leggiFidato("PRAGMA foreign_keys").righe == [[.intero(1)]])
            #expect(sessione.esegui(sql).errore != nil, "\(politica): «\(sql)» è passato")
            #expect(sessione.esegui("COMMIT; \(sql)").errore != nil)
            #expect(try sessione.leggiFidato("PRAGMA foreign_keys").righe == [[.intero(1)]], "\(politica): «\(sql)»")
        }
        let scrittura = try Materiali.sessione("negozio", .iniziale, .scrittura)
        _ = scrittura.esegui(sql)
        let orfana = scrittura.esegui("INSERT INTO ordini(id, cliente_id, data, stato) VALUES(500, 999, '2026-03-10', 'aperto')")
        #expect(orfana.errore?.messaggio == "FOREIGN KEY constraint failed")
    }

    @Test("Riaffermare o leggere le chiavi esterne è consentito, come nelle lezioni", arguments: [
        "PRAGMA foreign_keys = ON", "PRAGMA foreign_keys=1", "PRAGMA foreign_keys = true", "PRAGMA foreign_keys(yes)", "PRAGMA foreign_keys",
    ])
    func chiaviEsterneRiaffermate(_ sql: String) throws {
        for politica in tutteLePolitiche {
            let sessione = try Materiali.sessione("negozio", .iniziale, politica)
            #expect(sessione.esegui(sql).errore == nil, "\(politica): \(sql)")
            #expect(sessione.esegui("BEGIN; \(sql); COMMIT").errore == nil)
            #expect(try sessione.leggiFidato("PRAGMA foreign_keys").righe == [[.intero(1)]])
        }
    }
}

// MARK: - Che cosa è consentito

@Suite("Isolamento: comandi consentiti e messaggi")
struct PermessiTests {
    @Test("Le 152 istruzioni del corso funzionano anche nel simulatore", arguments: Materiali.corso.attivitaSQL.map(\.id))
    func corsoNelSimulatore(_ id: String) throws {
        let soluzione = Materiali.soluzione(id)
        let sessione = try Materiali.sessione(soluzione.database)
        #expect(sessione.esegui(soluzione.sql).errore == nil)
        if let controllo = soluzione.controllo { #expect(sessione.esegui(controllo).errore == nil, "\(controllo)") }
        #expect(!sessione.transazioneAperta)
    }

    static let permessi: [(sql: String, minima: PoliticaSQL)] = [
        ("SELECT * FROM clienti", .lettura), ("WITH a AS (SELECT 1 AS x) SELECT x FROM a", .lettura),
        ("EXPLAIN QUERY PLAN SELECT * FROM ordini WHERE cliente_id = 1", .lettura),
        ("PRAGMA table_info(clienti)", .lettura), ("PRAGMA foreign_key_list(ordini)", .lettura),
        ("PRAGMA index_list(clienti)", .lettura), ("SELECT * FROM pragma_table_info('clienti')", .lettura),
        ("SELECT name FROM sqlite_master", .lettura), ("BEGIN; SELECT 1; ROLLBACK", .lettura),
        ("INSERT INTO clienti(id, nome, citta) VALUES(50, 'a', 'b')", .scrittura),
        ("INSERT INTO clienti(id, nome, citta) VALUES(1, 'a', 'b') ON CONFLICT(id) DO UPDATE SET nome = 'z'", .scrittura),
        ("REPLACE INTO clienti(id, nome, citta) VALUES(8, 'a', 'b')", .scrittura),
        ("UPDATE prodotti SET scorte = 1 WHERE id = 1 RETURNING id", .scrittura), ("DELETE FROM righe WHERE ordine_id = 1", .scrittura),
        ("BEGIN IMMEDIATE; UPDATE prodotti SET scorte = 0; ROLLBACK", .scrittura),
        ("SAVEPOINT a; DELETE FROM righe; ROLLBACK TO a; RELEASE a", .scrittura),
        ("CREATE TABLE nuova(id INTEGER PRIMARY KEY, x TEXT)", .strutture), ("CREATE VIEW nuova AS SELECT * FROM clienti", .strutture),
        ("CREATE INDEX nuovo ON clienti(nome)", .strutture), ("CREATE UNIQUE INDEX nuovo ON clienti(id)", .strutture),
        ("CREATE TABLE copia AS SELECT * FROM clienti", .strutture), ("DROP TABLE righe", .strutture),
        ("ALTER TABLE clienti ADD COLUMN x TEXT", .strutture), ("CREATE VIEW v AS SELECT 1 AS a; DROP VIEW v", .strutture),
        ("CREATE INDEX i ON clienti(nome); DROP INDEX i; REINDEX", .strutture),
        ("CREATE TEMP TABLE t(a)", .laboratorio), ("CREATE TEMP VIEW t AS SELECT 1 AS a", .laboratorio),
        ("CREATE TRIGGER t AFTER INSERT ON clienti BEGIN SELECT 1; END", .laboratorio), ("ANALYZE", .laboratorio),
    ]

    @Test("Ogni politica consente ciò che serve e ferma il resto", arguments: permessi.indices)
    func permesso(_ indice: Int) throws {
        let (sql, minima) = Self.permessi[indice]
        for politica in tutteLePolitiche {
            let sessione = try Materiali.sessione("negozio", .iniziale, politica)
            let esito = sessione.esegui(sql)
            if politica >= minima {
                #expect(esito.errore == nil, "\(politica) deve consentire «\(sql)»")
            } else {
                #expect(esito.errore?.genere == .bloccato, "\(politica) deve fermare «\(sql)»")
            }
        }
    }

    /// CREATE TEMP TABLE e CREATE TABLE temp.… fanno la stessa cosa: la regola non può dipendere dalla forma.
    @Test("Le due forme di oggetto temporaneo hanno lo stesso trattamento", arguments: [
        ("CREATE TEMP TABLE t(a)", "CREATE TABLE temp.t(a)"),
        ("CREATE TEMP VIEW t AS SELECT 1 AS a", "CREATE VIEW temp.t AS SELECT 1 AS a"),
    ])
    func oggettiTemporanei(_ coppia: (String, String)) throws {
        for politica in tutteLePolitiche {
            let prima = try Materiali.sessione("negozio", .iniziale, politica).esegui(coppia.0).errore == nil
            let seconda = try Materiali.sessione("negozio", .iniziale, politica).esegui(coppia.1).errore == nil
            #expect(prima == seconda, "\(politica): «\(coppia.0)» consentito \(prima), «\(coppia.1)» consentito \(seconda)")
        }
    }

    @Test("Il messaggio di blocco nomina il comando scritto dall'utente", arguments: [
        ("CREATE TABLE prova(a)", "CREATE TABLE"), ("CREATE VIEW prova AS SELECT 1 AS a", "CREATE VIEW"),
        ("CREATE INDEX prova ON clienti(nome)", "CREATE INDEX"), ("DROP TABLE righe", "DROP TABLE"),
        ("ALTER TABLE clienti ADD COLUMN x", "ALTER TABLE"), ("INSERT INTO clienti(id, nome, citta) VALUES(50, 'a', 'b')", "INSERT"),
        ("UPDATE clienti SET nome = 'x'", "UPDATE"), ("DELETE FROM righe", "DELETE"),
    ])
    func messaggioDiBlocco(_ caso: (sql: String, comando: String)) throws {
        let esito = try Materiali.sessione("negozio", .iniziale, .lettura).esegui(caso.sql)
        let spiegazione = try #require(esito.errore?.blocco?.spiegazione)
        #expect(spiegazione.contains("Il comando \(caso.comando) "), "«\(caso.sql)» riceve: \(spiegazione)")
    }
}

// MARK: - Data didattica e originali

@Suite("Isolamento: data didattica e archivi originali")
struct DataEOriginaliTests {
    static let date: [(String, ValoreSQL)] = [
        ("date('now')", .testo("2026-03-10")), ("date()", .testo("2026-03-10")), ("CURRENT_DATE", .testo("2026-03-10")),
        ("datetime('now')", .testo("2026-03-10 00:00:00")), ("CURRENT_TIMESTAMP", .testo("2026-03-10 00:00:00")),
        ("CURRENT_TIME", .testo("00:00:00")), ("time('now')", .testo("00:00:00")),
        ("strftime('%d/%m/%Y', 'now')", .testo("10/03/2026")), ("strftime('%s', 'now')", .testo("1773100800")),
        ("unixepoch()", .intero(1_773_100_800)), ("unixepoch('now')", .intero(1_773_100_800)),
        ("julianday('now')", .reale(2_461_109.5)), ("julianday('now') - julianday('2026-03-01')", .reale(9)),
        ("date('now', '+7 days')", .testo("2026-03-17")), ("date('now', 'start of month')", .testo("2026-03-01")),
        ("date('NOW')", .testo("2026-03-10")),
    ]

    @Test("Adesso è sempre il 10 marzo 2026", arguments: date.indices)
    func adesso(_ indice: Int) throws {
        let (espressione, atteso) = Self.date[indice]
        for archivio in CaricatoreCorso.nomiArchivi {
            for serie in SerieDati.allCases {
                let esito = try Materiali.sessione(archivio, serie, .lettura).esegui("SELECT \(espressione)")
                #expect(esito.istruzioni.first?.tabella?.righe == [[atteso]], "\(archivio) \(serie): \(espressione)")
            }
        }
    }

    @Test("La data vale anche nei valori predefiniti di una tabella creata dall'utente")
    func dataPredefinita() throws {
        let sessione = try Materiali.corso.archivi.sessioneVuota()
        let esito = sessione.esegui("""
            CREATE TABLE eventi(id INTEGER PRIMARY KEY, quando TEXT DEFAULT CURRENT_TIMESTAMP, giorno TEXT DEFAULT (date('now')));
            INSERT INTO eventi(id) VALUES(1);
            SELECT quando, giorno FROM eventi;
            """)
        #expect(esito.istruzioni.last?.tabella?.righe == [[.testo("2026-03-10 00:00:00"), .testo("2026-03-10")]])
    }

    @Test("Gli originali restano identici dopo ogni genere di modifica e di correzione")
    func originaliIntatti() throws {
        let prima = Autoverifica.impronte(Materiali.cartella)
        #expect(prima.count == 3)
        for archivio in CaricatoreCorso.nomiArchivi {
            for politica in tutteLePolitiche {
                let sessione = try Materiali.sessione(archivio, .iniziale, politica)
                let tabelle = try sessione.leggiFidato("SELECT name FROM sqlite_master WHERE type = 'table'").righe.map { $0[0].descrizione }
                for tabella in tabelle.reversed() { _ = sessione.esegui("DELETE FROM \(tabella); DROP TABLE \(tabella)") }
            }
            // Una copia nuova contiene di nuovo tutto.
            let scenario = try #require(Materiali.corso.scenario(archivio))
            let nuova = try Materiali.sessione(archivio)
            for tabella in scenario.tabelle {
                #expect(try nuova.leggiFidato("SELECT COUNT(*) FROM \(tabella.nome)").righe == [[.intero(Int64(tabella.numero))]])
            }
        }
        for id in ["E27.1", "E28.3", "E30.2", "T7.2", "F6", "F7"] { _ = try Materiali.valuta(id, Materiali.soluzione(id).sql) }
        #expect(Autoverifica.impronte(Materiali.cartella) == prima)
        let accanto = try FileManager.default.contentsOfDirectory(atPath: Materiali.cartella.appendingPathComponent("dati").path)
        #expect(Set(accanto) == Set(CaricatoreCorso.nomiArchivi.flatMap { ["\($0).sql", "\($0).sqlite"] }),
                "accanto agli originali ci sono file inattesi")
    }
}

// MARK: - Limiti e interruzione

@Suite("Isolamento: limiti di risorse", .serialized)
struct LimitiTests {
    static let infinite = [
        senzaFine + "SELECT COUNT(*) FROM n",
        senzaFine + "SELECT i FROM n",
        senzaFine + "SELECT COUNT(*) FROM (SELECT DISTINCT i FROM n)",
        senzaFine + "SELECT LENGTH(GROUP_CONCAT('testo piuttosto lungo')) FROM n WHERE i < 0",
        senzaFine + "SELECT SUM(LENGTH(RANDOMBLOB(50000))) FROM n",
        "SELECT COUNT(*) FROM righe a, righe b, righe c, righe d, righe e, righe f, righe g, righe h",
        "SELECT * FROM righe a, righe b, righe c, righe d, righe e, righe f, righe g, righe h",
    ]

    @Test("Una query senza fine si ferma allo scadere del tempo", arguments: infinite)
    func tempoScaduto(_ sql: String) throws {
        let sessione = try sessioneConLimite(0.4, .lettura)
        let (esito, secondi) = cronometra { sessione.esegui(sql) }
        #expect(esito.errore?.genere == .tempoScaduto)
        #expect(secondi < 2.5 * lentezza, "si è fermata dopo \(secondi) s")
        #expect(eUtilizzabile(sessione))
    }

    @Test("«Interrompi» da un altro thread ferma la query in fretta", arguments: infinite)
    func interruzione(_ sql: String) throws {
        let sessione = try sessioneConLimite(20, .lettura)
        interrompi(sessione, fra: 0.2)
        let (esito, secondi) = cronometra { sessione.esegui(sql) }
        #expect(esito.errore?.genere == .interrotto)
        #expect(secondi < 1.7 * lentezza, "si è fermata dopo \(secondi) s")
        #expect(eUtilizzabile(sessione))
        #expect(sessione.esegui("BEGIN; SELECT 1; COMMIT").errore == nil)
    }

    @Test("«Interrompi» premuto prima che la query parta ferma quella, e non la successiva")
    func interruzioneAnticipata() throws {
        let sessione = try sessioneConLimite(3, .lettura)
        for sql in [senzaFine + "SELECT COUNT(*) FROM n", "SELECT 1"] {
            sessione.annuncia()
            sessione.interrompi()
            let (esito, secondi) = cronometra { sessione.esegui(sql) }
            #expect(esito.errore?.genere == .interrotto && esito.errore?.messaggio == "interrupted")
            #expect(secondi < 1 * lentezza)
            #expect(sessione.esegui("SELECT 1").errore == nil)
        }
        // Un arresto chiesto quando non c'è nulla in corso non vale per l'esecuzione successiva.
        sessione.interrompi()
        sessione.annuncia()
        #expect(sessione.esegui("SELECT 1").errore == nil)
        sessione.interrompi()
        #expect(sessione.esegui("SELECT 1").errore == nil)
    }

    @Test("Anche migliaia di istruzioni brevi rispettano il tempo massimo")
    func moltissimeIstruzioni() throws {
        let sessione = try sessioneConLimite(0.1, .lettura)
        let (esito, secondi) = cronometra { sessione.esegui(String(repeating: "SELECT 1;\n", count: 20_000)) }
        #expect(esito.errore?.genere == .tempoScaduto && !esito.istruzioni.isEmpty)
        #expect(secondi < 3 * lentezza, "si è fermata dopo \(secondi) s")
        #expect(eUtilizzabile(sessione))
    }

    /// Una sola funzione su testi enormi non passa mai dal controllo periodico. Ognuna di queste query
    /// dura alcuni secondi: abbastanza per accorgersi che «Interrompi» non ha effetto.
    @Test("«Interrompi» funziona anche durante una funzione lenta", arguments: [
        "SELECT PRINTF('%.*c', 150000, 'a') LIKE '%' || PRINTF('%.*c', 40000, 'a') || 'b'",
        "SELECT INSTR(PRINTF('%.*c', 1000000, 'a'), PRINTF('%.*c', 500000, 'a') || 'b')",
        "SELECT LENGTH(TRIM(PRINTF('%.*c', 45000, 'a'), PRINTF('%.*c', 45000, 'b') || 'a'))",
    ])
    func funzioneLenta(_ sql: String) throws {
        let sessione = try sessioneConLimite(1, .lettura)
        interrompi(sessione, fra: 0.2)
        let (_, secondi) = cronometra { sessione.esegui(sql) }
        #expect(secondi < 1.7 * lentezza, "«Interrompi» e il limite di 1 s sono stati ignorati per \(secondi) s")
        #expect(eUtilizzabile(sessione))
    }

    @Test("I valori giganti sono rifiutati subito", arguments: [
        "SELECT RANDOMBLOB(2000000000)", "SELECT ZEROBLOB(9000000000000000000)", "SELECT ZEROBLOB(2000000000)",
        "SELECT PRINTF('%.*c', 2000000000, 'x')", "SELECT PRINTF('%2000000000d', 1)",
        "SELECT REPLACE(HEX(ZEROBLOB(900000)), '0', 'abcdefgh')",
        "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n LIMIT 100) SELECT GROUP_CONCAT(HEX(ZEROBLOB(50000))) FROM n",
        "INSERT INTO clienti(id, nome, citta) VALUES(50, ZEROBLOB(1500000), ZEROBLOB(1500000))",
    ])
    func valoriGiganti(_ sql: String) throws {
        let sessione = try sessioneConLimite(5, .scrittura)
        let (esito, secondi) = cronometra { sessione.esegui(sql) }
        // Le versioni meno recenti di SQLite rispondono NULL a un PRINTF esagerato, dopo un ciclo lungo ma innocuo.
        let nulla = versioneSQLite < 3_044_000 && esito.istruzioni.first?.tabella?.righe == [[.nullo]]
        #expect(esito.errore?.messaggio == "string or blob too big" || nulla)
        #expect(secondi < (nulla ? 8 : 2) * lentezza)
        #expect(eUtilizzabile(sessione))
    }

    @Test("La lunghezza massima vale per il singolo comando, non per tutto lo script")
    func scriptLungo() throws {
        let righe = (1...4_000).map { "INSERT INTO clienti (id, nome, citta) VALUES (\($0 + 100), 'Cliente \($0)', 'Roma');" }
        let script = righe.joined(separator: "\n"), sessione = try sessioneConLimite(10 * lentezza)
        #expect(script.utf8.count > 250_000)
        let esito = sessione.esegui(script + "\nSELECT COUNT(*) FROM clienti WHERE id > 100;")
        #expect(esito.errore == nil && esito.istruzioni.last?.tabella?.righe == [[.intero(4_000)]])
        let unico = "SELECT 1 " + String(repeating: "+ 1 /* un commento */ ", count: 12_000)
        #expect(sessione.esegui(unico + ";").errore != nil)
        #expect(sessione.esegui("SELECT 1;").errore == nil)
    }

    @Test("Un inserimento di massa non supera la dimensione della copia")
    func inserimentoDiMassa() throws {
        let sessione = try sessioneConLimite(20)
        let massa = senzaFine + "INSERT INTO pieno SELECT ZEROBLOB(50000) FROM n"
        let esito = sessione.esegui("CREATE TABLE pieno(x); INSERT INTO pieno VALUES(1); \(massa)")
        #expect(esito.errore?.messaggio == "database or disk is full")
        #expect(esito.istruzioni.count == 2)
        #expect(sessione.esegui("SELECT COUNT(*) FROM pieno").istruzioni.first?.tabella?.righe == [[.intero(1)]])
        #expect(eUtilizzabile(sessione))
    }

    /// 200 MB sono più del triplo del limite imposto agli archivi del corso (64 MB).
    @Test("Lo stesso limite vale nell'archivio vuoto e nelle tabelle temporanee", arguments: ["vuoto", "temporanea"])
    func limiteDiMemoria(_ caso: String) throws {
        let sessione = caso == "vuoto" ? try Materiali.corso.archivi.sessioneVuota() : try Materiali.sessione("negozio")
        let esito = sessione.esegui("""
            CREATE \(caso == "vuoto" ? "" : "TEMP") TABLE pieno(x);
            WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n LIMIT 4000)
            INSERT INTO pieno SELECT ZEROBLOB(50000) FROM n;
            """)
        #expect(esito.errore != nil, "200 MB accettati in memoria: una CTE senza fine può esaurire la RAM del Mac")
    }

    /// Ordinare un prodotto cartesiano o una CTE senza fine tiene tutte le righe in memoria.
    @Test("Un ordinamento non può occupare memoria senza limite")
    func ordinamentoEnorme() throws {
        #expect(LimitiEsecuzione.simulatore.memoria <= 1_000_000_000)
        // Un limite più basso di quello vero, per non pesare sulle prove che girano insieme a questa.
        let sessione = try Materiali.corso.archivi.nuovaSessione(
            database: "negozio", politica: .lettura, limiti: LimitiEsecuzione(secondi: 20, memoria: 100_000_000))
        let esito = sessione.esegui("""
            WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n LIMIT 14000)
            SELECT COUNT(*) FROM (SELECT RANDOMBLOB(50000) AS b FROM n ORDER BY b LIMIT -1 OFFSET 1)
            """)
        #expect(esito.errore?.genere == .memoriaEsaurita, "un ordinamento da 700 MB è stato accettato")
        #expect(eUtilizzabile(sessione))
    }

    @Test("Le righe oltre il limite sono contate ma non conservate")
    func righeContate() throws {
        let sessione = try Materiali.corso.archivi.nuovaSessione(
            database: "negozio", politica: .lettura, limiti: LimitiEsecuzione(secondi: 10, righe: 100, byte: 32_000_000))
        let tabella = try #require(sessione.esegui("SELECT a.qta FROM righe a, righe b").istruzioni.first?.tabella)
        #expect(tabella.righe.count == 100 && tabella.righeTotali == 19 * 19 && tabella.troncata)
    }

    /// `LimitiEsecuzione.byte` riguarda l'intera esecuzione, non ogni istruzione.
    @Test("Il limite di memoria dei risultati vale per tutto il testo eseguito")
    func byteTotali() throws {
        let sessione = try Materiali.corso.archivi.nuovaSessione(
            database: "negozio", politica: .lettura, limiti: LimitiEsecuzione(secondi: 10, righe: 5_000, byte: 1_000_000))
        let lettura = "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n LIMIT 18) SELECT RANDOMBLOB(50000) FROM n;"
        let esito = sessione.esegui(String(repeating: lettura, count: 20))
        let conservati = esito.istruzioni.compactMap(\.tabella).flatMap(\.righe).flatMap { $0 }.reduce(0) { somma, valore in
            if case .binario(let dati) = valore { return somma + dati.count }
            return somma
        }
        #expect(conservati <= 2_000_000, "conservati \(conservati) byte con un limite di 1.000.000")
    }

    // MARK: Viste lente e controlli interni

    /// Una vista che impiega alcuni secondi. Con una CTE senza fine l'attesa non finirebbe mai.
    static func vistaLenta(_ nome: String, _ colonne: String, passi: Int) -> String {
        "CREATE VIEW \(nome) AS SELECT \(colonne) FROM (WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n "
            + "WHERE i < \(passi)) SELECT COUNT(*) AS n FROM n)"
    }

    @Test("Elencare la struttura non resta bloccato su una vista lenta")
    func strutturaConVistaLenta() throws {
        let sessione = try sessioneConLimite(0.3)
        #expect(sessione.esegui(Self.vistaLenta("lenta", "n", passi: 40_000_000)).errore == nil)
        #expect(sessione.esegui("SELECT * FROM lenta").errore?.genere == .tempoScaduto)
        let (oggetti, secondi) = try cronometra { try sessione.struttura() }
        #expect(oggetti.map(\.nome).contains("lenta"))
        #expect(secondi < 2 * lentezza, "struttura() ha eseguito la vista per \(secondi) s ignorando il limite di 0,3 s")
    }

    @Test("La correzione di una vista lenta rispetta il tempo massimo")
    func correzioneConVistaLenta() throws {
        let risposta = Self.vistaLenta("in_corso", "n AS id, n AS libro_id, n AS scadenza", passi: 20_000_000)
        let (esito, secondi) = try cronometra {
            try Materiali.correttore.valuta("E30.1", risposta: risposta, limiti: LimitiEsecuzione(secondi: 0.3))
        }
        #expect(esito.giudizio == .nonCorretta)
        #expect(secondi < 3.5 * lentezza, "con un limite di 0,3 s la correzione è durata \(secondi) s")
    }

    // MARK: Testi che mettono in difficoltà la preparazione della query

    /// Una catena di CTE, ognuna costruita su quella precedente (indicata con `@`).
    static func catena(_ quante: Int, _ corpo: String) -> String {
        "WITH c0 AS (SELECT 1 AS x)"
            + (1...quante).map { ", c\($0) AS (\(corpo.replacingOccurrences(of: "@", with: "c\($0 - 1)")))" }.joined()
            + " SELECT COUNT(*) FROM c\(quante)"
    }

    /// La stessa catena scritta con le viste.
    static let visteACatena = "CREATE VIEW v0 AS SELECT 1 AS x;"
        + (1...17).map { "CREATE VIEW v\($0) AS SELECT a.x FROM v\($0 - 1) a, v\($0 - 1) b;" }.joined() + "SELECT COUNT(*) FROM v17"

    /// Ogni CTE usa due volte la precedente: SQLite ne crea 2ⁿ copie già mentre prepara la query, prima di
    /// consultare il controllo periodico. A ogni livello in più raddoppiano sia il tempo sia la memoria:
    /// qui sono 17 livelli e circa 1 KB di testo, con 24 servirebbero decine di gigabyte. Con le viste e
    /// con le tabelle vere SQLite si ferma da solo a 65535 riferimenti.
    @Test("Tempo massimo e «Interrompi» valgono anche mentre SQLite prepara la query",
          arguments: [catena(17, "SELECT a.x FROM @ a, @ b"), catena(15, "SELECT x FROM @ UNION ALL SELECT x FROM @"), visteACatena])
    func preparazioneLenta(_ sql: String) throws {
        let sessione = try sessioneConLimite(0.2)
        interrompi(sessione, fra: 0.1)
        let (esito, secondi) = cronometra { sessione.esegui(sql) }
        #expect(esito.errore != nil)
        #expect(secondi < 1 * lentezza, "limite di 0,2 s e «Interrompi» a 0,1 s, ma la query si è fermata dopo \(secondi) s")
        #expect(eUtilizzabile(sessione))
    }

    @Test("Molte CTE lette più volte ma senza dipendere l'una dall'altra si eseguono")
    func moltaCTE() throws {
        let nomi = (1...16).map { "c\($0)" }
        let sql = "WITH " + nomi.map { "\($0) AS (SELECT id, nome, prezzo FROM prodotti WHERE scorte > 0)" }.joined(separator: ", ")
            + nomi.map { " SELECT nome FROM \($0) WHERE prezzo > (SELECT AVG(prezzo) FROM \($0)) AND id IN (SELECT id FROM \($0))" }
            .joined(separator: " UNION")
        let esito = try Materiali.sessione("negozio").esegui(sql)
        #expect(esito.errore == nil && esito.istruzioni.first?.tabella?.righe.isEmpty == false)
        // Una CTE ricorsiva legge sé stessa, ma non si ricopia.
        let conta = "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 5) SELECT SUM(i) FROM n"
        #expect(try Materiali.sessione("negozio").esegui(conta).istruzioni.first?.tabella?.righe == [[.intero(15)]])
    }

    /// 390 sottoquery una dentro l'altra: poco sotto il limite oltre il quale SQLite rifiuta il testo da solo.
    static let annidata = "SELECT * FROM " + ripeti("(SELECT x FROM ", 390) + "(SELECT 1 AS x)" + ripeti(" UNION SELECT 2)", 390)

    /// Sui thread secondari la pila è di 512 KB: SQLite la esaurisce e il processo termina.
    @Test("Una query molto annidata non fa chiudere l'applicazione", arguments: ["catena di CTE", "sottoquery"])
    func annidamentoProfondo(_ caso: String) async {
        if caso == "sottoquery" {
            await #expect(processExitsWith: .success) {
                let sessione = try sessioneConLimite(10, .lettura)
                suThreadSecondario { _ = sessione.esegui(LimitiTests.annidata) }
            }
        } else {
            await #expect(processExitsWith: .success) {
                let sessione = try sessioneConLimite(10, .lettura)
                suThreadSecondario { _ = sessione.esegui(LimitiTests.catena(600, "SELECT x FROM @ UNION SELECT 2")) }
            }
        }
    }

    /// Una vista dell'utente è letta anche dai controlli interni: la scheda della struttura e la correzione.
    @Test("Una vista molto annidata non fa chiudere l'applicazione", arguments: ["struttura", "correzione"])
    func vistaAnnidata(_ caso: String) async {
        if caso == "struttura" {
            await #expect(processExitsWith: .success) {
                let sessione = try sessioneConLimite(10)
                suThreadSecondario {
                    _ = sessione.esegui("CREATE VIEW profonda AS " + LimitiTests.annidata)
                    _ = try? sessione.struttura()
                }
            }
        } else {
            await #expect(processExitsWith: .success) {
                suThreadSecondario { _ = try? Materiali.valuta("E30.1", "CREATE VIEW in_corso AS " + LimitiTests.annidata) }
            }
        }
    }

    private static func ripeti(_ testo: String, _ volte: Int) -> String { String(repeating: testo, count: volte) }

    static let testiEstremi = [
        "SELECT " + ripeti("(", 10_000) + "1" + ripeti(")", 10_000),
        ripeti("(", 20_000), ripeti(")", 20_000), ripeti(";", 50_000), ripeti("\"", 50_001), ripeti("'", 50_001),
        "SELECT " + ripeti("(SELECT ", 3_000) + "1" + ripeti(")", 3_000),
        "SELECT * FROM " + ripeti("(SELECT * FROM ", 3_000) + "clienti" + ripeti(")", 3_000),
        "SELECT " + ripeti("CASE WHEN 1 THEN ", 5_000) + "1" + ripeti(" END", 5_000),
        "SELECT 1" + ripeti(",1", 50_000) + " FROM clienti",
        "SELECT nome FROM prodotti WHERE 1" + ripeti(" AND id = 1", 20_000),
        ripeti("SELECT 1;", 5_000),
        "SELECT nome FROM prodotti" + ripeti(" UNION SELECT nome FROM prodotti", 5_000),
        "SELECT nome FROM prodotti" + ripeti(" CROSS JOIN clienti", 3_000),
        "SELECT '" + ripeti("abc ", 50_000) + "' AS nome",
        "SELECT nome FROM prodotti -- " + ripeti("abc ", 50_000),
        "SELECT '" + ripeti("🎉", 20_000) + "' AS nome",
    ]

    @Test("Testi enormi o malformati sono eseguiti, spiegati e corretti in fretta", arguments: testiEstremi.indices)
    func testoEstremo(_ indice: Int) throws {
        let sql = Self.testiEstremi[indice]
        let sessione = try sessioneConLimite(5, .lettura)
        let (esito, secondi) = cronometra { sessione.esegui(sql) }
        #expect(eUtilizzabile(sessione))
        if let errore = esito.errore {
            let spiegazione = SpiegatoreErrori(Materiali.corso).spiega(errore, sql: sql, database: "negozio")
            #expect(!spiegazione.spiegazione.isEmpty && spiegazione.spiegazione.count < 1_000)
        }
        let (verifica, correzione) = try cronometra { try Materiali.valuta("E01.1", sql) }
        #expect(verifica.giudizio == .nonCorretta)
        #expect(secondi < 2 * lentezza && correzione < 4 * lentezza, "esecuzione \(secondi) s, correzione \(correzione) s")
    }
}

// MARK: - Sequenze di istruzioni

@Suite("Isolamento: sequenze, transazioni ed errori")
struct SequenzeTests {
    @Test("Una transazione aperta prosegue nell'esecuzione successiva")
    func transazioneFraEsecuzioni() throws {
        let sessione = try Materiali.sessione("negozio", .iniziale, .scrittura)
        let scorte = "SELECT scorte FROM prodotti WHERE id = 3"
        let prima = sessione.esegui("BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3")
        #expect(prima.errore == nil && prima.transazioneAperta && sessione.transazioneAperta)
        #expect(sessione.esegui(scorte).istruzioni.first?.tabella?.righe == [[.intero(22)]])
        #expect(sessione.esegui("SELECT x").errore != nil)
        #expect(sessione.transazioneAperta, "un errore di lettura non chiude la transazione")
        let fine = sessione.esegui("ROLLBACK")
        #expect(fine.errore == nil && !fine.transazioneAperta)
        #expect(sessione.esegui(scorte).istruzioni.first?.tabella?.righe == [[.intero(12)]])
    }

    /// Per dare un consiglio il programma rilegge i dati: un comando che scrive non va mai ripetuto.
    @Test("Un consiglio non riesegue il comando", arguments: [
        "WITH m AS (SELECT 180 / 7 AS n) INSERT INTO clienti (nome, citta) SELECT 'Zoe', 'Bari' FROM m RETURNING id",
        "WITH m AS (SELECT AVG(id) AS n, 7 / 2 AS x FROM clienti) INSERT INTO clienti (nome, citta) SELECT 'Zoe', 'Bari' FROM m WHERE n / x >= 0 RETURNING id",
    ])
    func consiglioSenzaRipetere(_ sql: String) throws {
        let sessione = try Materiali.sessione("negozio", .iniziale, .scrittura)
        let esito = sessione.esegui(sql)
        #expect(esito.errore == nil && esito.istruzioni.first?.righeModificate == 1, "\(esito.errore?.messaggio ?? "")")
        #expect(try sessione.leggiFidato("SELECT COUNT(*) FROM clienti WHERE nome = 'Zoe'").righe == [[.intero(1)]])
    }

    @Test("Un errore a metà conserva i passi riusciti e non esegue il seguito")
    func erroreAMeta() throws {
        let sessione = try Materiali.sessione("negozio", .iniziale, .scrittura)
        let esito = sessione.esegui("""
            UPDATE prodotti SET scorte = 99 WHERE id = 1;
            INSERT INTO clienti(id, nome, citta) VALUES(1, 'Doppio', 'Roma');
            UPDATE prodotti SET scorte = 77 WHERE id = 2;
            """)
        #expect(esito.istruzioni.count == 1 && esito.errore?.istruzione == 1)
        #expect(esito.errore?.messaggio == "UNIQUE constraint failed: clienti.id")
        #expect(try sessione.leggiFidato("SELECT scorte FROM prodotti WHERE id < 3 ORDER BY id").righe == [[.intero(99)], [.intero(0)]])
    }

    @Test("Un errore dentro BEGIN lascia aperta la transazione, che si può annullare")
    func erroreInTransazione() throws {
        let sessione = try Materiali.sessione("negozio", .iniziale, .scrittura)
        let esito = sessione.esegui("BEGIN; UPDATE prodotti SET scorte = 99 WHERE id = 1; UPDATE prodotti SET scorte = -1; COMMIT")
        #expect(esito.errore?.messaggio == "CHECK constraint failed: scorte>=0")
        #expect(esito.transazioneAperta && esito.istruzioni.count == 2)
        #expect(sessione.esegui("ROLLBACK").errore == nil)
        #expect(try sessione.leggiFidato("SELECT scorte FROM prodotti WHERE id = 1").righe == [[.intero(40)]])
    }

    @Test("Dopo un arresto lo stato della transazione è quello reale")
    func arrestoInTransazione() throws {
        let sessione = try sessioneConLimite(0.3)
        let esito = sessione.esegui("CREATE TABLE m(x); BEGIN; INSERT INTO m VALUES(1); \(senzaFine) INSERT INTO m SELECT i FROM n")
        #expect(esito.errore?.genere == .tempoScaduto)
        #expect(esito.transazioneAperta == sessione.transazioneAperta)
        if sessione.transazioneAperta { #expect(sessione.esegui("ROLLBACK").errore == nil) }
        #expect(try sessione.leggiFidato("SELECT COUNT(*) FROM m").righe == [[.intero(0)]])
        #expect(eUtilizzabile(sessione))
    }

    struct Sequenza: Sendable, CustomTestStringConvertible {
        let nome: String
        let sql: String
        let verbi: [VerboSQL]
        let ultima: [[ValoreSQL]]?
        var testDescription: String { nome }
    }

    static let sequenze = [
        Sequenza(nome: "testo vuoto", sql: "", verbi: [], ultima: nil),
        Sequenza(nome: "soli spazi", sql: " \n\t\r\n ", verbi: [], ultima: nil),
        Sequenza(nome: "solo commento", sql: "-- niente da eseguire", verbi: [], ultima: nil),
        Sequenza(nome: "solo commento con a capo", sql: "-- niente\n/* neppure qui */\n", verbi: [], ultima: nil),
        Sequenza(nome: "commento non chiuso", sql: "/* dimenticato aperto", verbi: [], ultima: nil),
        Sequenza(nome: "soli punti e virgola", sql: ";; ; ;", verbi: [], ultima: nil),
        Sequenza(nome: "punti e virgola in eccesso", sql: ";;SELECT 1;;SELECT 2;;", verbi: [.select, .select], ultima: [[.intero(2)]]),
        Sequenza(nome: "senza spazi", sql: "SELECT 1;SELECT 2;SELECT 3", verbi: [.select, .select, .select], ultima: [[.intero(3)]]),
        Sequenza(nome: "punto e virgola nel testo", sql: "SELECT 'a;b;c';", verbi: [.select], ultima: [[.testo("a;b;c")]]),
        Sequenza(nome: "punto e virgola nel nome", sql: "SELECT \"a;b\" FROM (SELECT 1 AS \"a;b\")", verbi: [.select], ultima: [[.intero(1)]]),
        Sequenza(nome: "commenti fra istruzioni", sql: "-- uno; due\nSELECT 1; /* ; */ -- tre\nSELECT 2 /* fine; */; -- coda",
                 verbi: [.select, .select], ultima: [[.intero(2)]]),
        Sequenza(nome: "trigger con più passi", sql: """
            CREATE TRIGGER t AFTER UPDATE ON prodotti BEGIN
              UPDATE clienti SET nome = 'x;y' WHERE id = 1; DELETE FROM righe WHERE ordine_id = 12;
            END;
            UPDATE prodotti SET scorte = 1 WHERE id = 1; SELECT nome FROM clienti WHERE id = 1
            """, verbi: [.create, .update, .select], ultima: [[.testo("x;y")]]),
        Sequenza(nome: "CASE con END", sql: "SELECT CASE WHEN 1 THEN 'a;' ELSE 'b' END; SELECT 2", verbi: [.select, .select], ultima: [[.intero(2)]]),
        Sequenza(nome: "emoji e accenti", sql: "SELECT '🎉 perché', 'città' AS \"però 🎉\"", verbi: [.select],
                 ultima: [[.testo("🎉 perché"), .testo("città")]]),
        Sequenza(nome: "ritorni a capo di Windows", sql: "SELECT 1;\r\nSELECT 2;\r\n", verbi: [.select, .select], ultima: [[.intero(2)]]),
        Sequenza(nome: "BEGIN END", sql: "BEGIN TRANSACTION; UPDATE prodotti SET scorte = 1; END TRANSACTION",
                 verbi: [.begin, .update, .commit], ultima: nil),
        Sequenza(nome: "savepoint", sql: "SAVEPOINT a; DELETE FROM righe; ROLLBACK TO a; RELEASE a; SELECT COUNT(*) FROM righe",
                 verbi: [.savepoint, .delete, .rollbackParziale, .release, .select], ultima: [[.intero(19)]]),
        // Molti editor di testo aggiungono questo segno invisibile in testa al file. SQLite lo ignora.
        Sequenza(nome: "segno invisibile iniziale", sql: "\u{FEFF}BEGIN; SELECT 1; ROLLBACK", verbi: [.begin, .select, .rollback], ultima: nil),
    ]

    @Test("Il motore separa le istruzioni", arguments: sequenze)
    func separazione(_ caso: Sequenza) throws {
        let sessione = try Materiali.sessione("negozio")
        let esito = sessione.esegui(caso.sql)
        #expect(esito.errore == nil)
        #expect(esito.istruzioni.map(\.verbo) == caso.verbi)
        if let ultima = caso.ultima { #expect(esito.istruzioni.last?.tabella?.righe == ultima) }
        #expect(!esito.transazioneAperta)
    }

    @Test("Un segno invisibile in testa non cambia la correzione", arguments: ["E01.1", "E26.1", "E28.1", "T7.1", "F6"])
    func segnoInvisibile(_ id: String) throws {
        let esito = try Materiali.valuta(id, "\u{FEFF}" + Materiali.soluzione(id).sql)
        #expect(esito.giudizio == .corretta, "\(id): \(esito.sintesi)")
    }

    struct Posizione: Sendable, CustomTestStringConvertible {
        let nome: String
        let sql: String
        /// Il testo che deve trovarsi esattamente alla posizione indicata.
        let indicato: String
        var testDescription: String { nome }
    }

    static let posizioni = [
        Posizione(nome: "inizio", sql: "SELCT 1", indicato: "SELCT"),
        Posizione(nome: "colonna", sql: "SELECT nome, prezo FROM prodotti", indicato: "prezo"),
        Posizione(nome: "dopo accenti ed emoji", sql: "SELECT 'perché 🎉👩‍💻', prezo FROM prodotti", indicato: "prezo"),
        Posizione(nome: "seconda istruzione", sql: "SELECT 'è🎉';\n\n  SELECT prezo FROM prodotti;", indicato: "prezo"),
        Posizione(nome: "dopo un commento accentato", sql: "-- così è più chiaro 🎉\nSELECT nome FROM prodotti WHERE prezo > 1", indicato: "prezo"),
        Posizione(nome: "nome accentato", sql: "SELECT nome FROM clienti WHERE città = 'Roma'", indicato: "città"),
        Posizione(nome: "ritorni a capo di Windows", sql: "SELECT 1;\r\nSELECT 2;\r\nSELCT 3", indicato: "SELCT"),
        Posizione(nome: "simbolo non riconosciuto", sql: "SELECT 'à', 5abc", indicato: "5abc"),
        Posizione(nome: "testo non chiuso", sql: "SELECT 'è', 'Roma", indicato: "'Roma"),
        Posizione(nome: "dopo caratteri nulli", sql: "SELECT\0\0\0 1; SELCT 2", indicato: "SELCT"),
    ]

    @Test("La posizione dell'errore è in byte del testo dell'utente", arguments: posizioni)
    func posizioneErrore(_ caso: Posizione) throws {
        let errore = try #require(try Materiali.sessione("negozio").esegui(caso.sql).errore)
        let posizione = try #require(errore.posizione)
        let resto = String(decoding: Array(caso.sql.utf8).dropFirst(posizione), as: UTF8.self)
        #expect(resto.hasPrefix(caso.indicato), "indica «\(resto.prefix(12))» invece di «\(caso.indicato)»")
    }

    @Test("I caratteri nulli non nascondono il resto del testo")
    func caratteriNulli() throws {
        let lettura = try Materiali.sessione("negozio", .iniziale, .lettura)
        let esito = lettura.esegui("SELECT 1;\0 DELETE FROM righe")
        #expect(esito.istruzioni.count == 1 && esito.errore?.genere == .bloccato)
    }
}

// MARK: - Concorrenza

@Suite("Isolamento: sessioni e correzioni in parallelo")
struct ConcorrenzaTests {
    /// Raccoglie gli esiti da più thread.
    private final class Raccolta<T>: @unchecked Sendable {
        private let blocco = NSLock()
        private var voci: [T] = []
        func aggiungi(_ voce: T) { blocco.lock(); voci.append(voce); blocco.unlock() }
        var tutte: [T] { blocco.lock(); defer { blocco.unlock() }; return voci }
    }

    @Test("Molte sessioni insieme non si influenzano")
    func sessioniIndipendenti() {
        let guai = Raccolta<String>()
        DispatchQueue.concurrentPerform(iterations: 120) { i in
            do {
                let archivio = CaricatoreCorso.nomiArchivi[i % 3]
                let sessione = try Materiali.sessione(archivio, i % 2 == 0 ? .iniziale : .variante)
                let esito = sessione.esegui("""
                    CREATE TABLE prova(x INTEGER); BEGIN;
                    WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 500) INSERT INTO prova SELECT i * \(i) FROM n;
                    COMMIT; SELECT SUM(x), date('now') FROM prova;
                    """)
                let attesa: [[ValoreSQL]] = [[.intero(Int64(125_250 * i)), .testo("2026-03-10")]]
                if esito.errore != nil || esito.istruzioni.last?.tabella?.righe != attesa { guai.aggiungi("sessione \(i): \(esito)") }
            } catch { guai.aggiungi("sessione \(i): \(error)") }
        }
        #expect(guai.tutte.isEmpty, "\(guai.tutte.prefix(3))")
    }

    @Test("Più correzioni contemporanee danno gli stessi giudizi di quelle in fila")
    func correzioniContemporanee() {
        // Un correttore nuovo: i riferimenti si calcolano mentre altri thread li chiedono.
        let correttore = Correttore(Materiali.corso)
        let ids = Materiali.corso.attivitaSQL.filter { $0.genere != .esempio }.map(\.id)
        let lavori = (ids + ids).map { ($0, Materiali.soluzione($0).sql, EsitoVerifica.Giudizio.corretta) }
            + ids.map { ($0, "SELECT 1", .nonCorretta) }
        let guai = Raccolta<String>()
        DispatchQueue.concurrentPerform(iterations: lavori.count) { i in
            let (id, sql, atteso) = lavori[i]
            do {
                let esito = try correttore.valuta(id, risposta: sql)
                if esito.giudizio != atteso { guai.aggiungi("\(id): \(esito.giudizio), atteso \(atteso)") }
            } catch { guai.aggiungi("\(id): \(error)") }
        }
        #expect(guai.tutte.isEmpty, "\(guai.tutte.prefix(5))")
    }

    @Test("Una sessione usata da più thread esegue un testo alla volta")
    func stessaSessione() throws {
        let sessione = try Materiali.sessione("negozio", .iniziale, .scrittura)
        let guai = Raccolta<String>()
        DispatchQueue.concurrentPerform(iterations: 200) { _ in
            let esito = sessione.esegui("BEGIN; UPDATE prodotti SET scorte = scorte + 1 WHERE id = 1; COMMIT;")
            if let errore = esito.errore { guai.aggiungi(errore.messaggio) }
        }
        #expect(guai.tutte.isEmpty, "\(guai.tutte.prefix(3))")
        #expect(try sessione.leggiFidato("SELECT scorte FROM prodotti WHERE id = 1").righe == [[.intero(240)]])
    }

    @Test("Interrompere una sessione non ferma le altre")
    func interruzioneMirata() throws {
        let ferma = try sessioneConLimite(20 * lentezza, .lettura), libera = try sessioneConLimite(20 * lentezza, .lettura)
        let esiti = Raccolta<(String, EsitoEsecuzione)>()
        interrompi(ferma, fra: 0.2)
        DispatchQueue.concurrentPerform(iterations: 2) { i in
            i == 0 ? esiti.aggiungi(("ferma", ferma.esegui(senzaFine + "SELECT COUNT(*) FROM n")))
                : esiti.aggiungi(("libera", libera.esegui("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 6000000) SELECT COUNT(*) FROM n")))
        }
        #expect(esiti.tutte.first { $0.0 == "ferma" }?.1.errore?.genere == .interrotto)
        #expect(esiti.tutte.first { $0.0 == "libera" }?.1.istruzioni.first?.tabella?.righe == [[.intero(6_000_000)]])
    }

    @Test("Creare, interrompere e chiudere molte sessioni non lascia blocchi")
    func apriInterrompiChiudi() {
        let guai = Raccolta<String>()
        DispatchQueue.concurrentPerform(iterations: 60) { i in
            guard let sessione = try? sessioneConLimite(10, .lettura) else { guai.aggiungi("sessione \(i) non creata"); return }
            // Preme più volte: la prima richiesta può arrivare prima che la query sia partita.
            for volta in 1...40 { interrompi(sessione, fra: Double(i % 7) / 100 + Double(volta) / 20) }
            let (esito, secondi) = cronometra { sessione.esegui(senzaFine + "SELECT COUNT(*) FROM n") }
            if esito.errore?.genere != .interrotto { guai.aggiungi("\(i): \(String(describing: esito.errore)) dopo \(secondi) s") }
        }
        #expect(guai.tutte.isEmpty, "\(guai.tutte.prefix(3))")
    }
}
