import Foundation
import Testing
@testable import SQLForgeCore

/// Un comando sbagliato, le parole che la spiegazione deve contenere e il comando corretto seguendola.
struct Rimedio: Sendable, CustomTestStringConvertible {
    let sbagliato: String
    let parole: String
    let corretto: String
    var archivio = "negozio"

    init(_ sbagliato: String, _ parole: String, _ corretto: String, archivio: String = "negozio") {
        self.sbagliato = sbagliato
        self.parole = parole
        self.corretto = corretto
        self.archivio = archivio
    }

    var testDescription: String { sbagliato }

    static func spiega(_ sql: String, _ archivio: String) throws -> SpiegazioneErrore? {
        try Materiali.sessione(archivio).esegui(sql).errore.map {
            SpiegatoreErrori(Materiali.corso).spiega($0, sql: sql, database: archivio)
        }
    }
}

/// Chi legge la spiegazione deve poter correggere il comando.
@Suite("Errori: la spiegazione indica il rimedio")
struct RimediTests {
    static let paroleMancanti: [Rimedio] = [
        .init("SELECT * prodotti", "Prima di prodotti manca FROM", "SELECT * FROM prodotti"),
        .init("SELECT nome", "Dopo le colonne scrivi FROM", "SELECT nome FROM prodotti"),
        .init("SELECT nome FROM prodotti prezzo > 100", "manca WHERE", "SELECT nome FROM prodotti WHERE prezzo > 100"),
        .init("SELECT c.nome FROM clienti c JOIN ordini o c.id = o.cliente_id", "manca ON", "SELECT c.nome FROM clienti c JOIN ordini o ON c.id = o.cliente_id"),
        .init("SELECT nome FROM clienti WHERE citta 'Roma'", "Prima di 'Roma' manca un confronto, per esempio =", "SELECT nome FROM clienti WHERE citta = 'Roma'"),
        .init("SELECT nome FROM prodotti WHERE nome 'Pen%'", "per esempio LIKE", "SELECT nome FROM prodotti WHERE nome LIKE 'Pen%'"),
        .init("SELECT nome FROM prodotti WHERE categoria = 'Carta' prezzo > 1", "AND oppure OR", "SELECT nome FROM prodotti WHERE categoria = 'Carta' AND prezzo > 1"),
        .init("SELECT categoria, COUNT(*) FROM prodotti GROUP BY categoria COUNT(*) > 1", "manca HAVING", "SELECT categoria, COUNT(*) FROM prodotti GROUP BY categoria HAVING COUNT(*) > 1"),
        .init("SELECT nome FROM prodotti ORDER BY nome 3", "manca LIMIT", "SELECT nome FROM prodotti ORDER BY nome LIMIT 3"),
        .init("SELECT nome, CASE WHEN scorte = 0 'finito' ELSE 'ok' END FROM prodotti", "manca THEN", "SELECT nome, CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti"),
        .init("SELECT nome, CASE scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti", "Dopo CASE manca WHEN", "SELECT nome, CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti"),
        .init("SELECT nome, WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti", "Prima di WHEN manca CASE", "SELECT nome, CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti"),
        .init("SELECT nome, CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' AS stato FROM prodotti", "Manca END", "SELECT nome, CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END AS stato FROM prodotti"),
        .init("SELECT p nome FROM prodotti p", "p indica la tabella prodotti, non una colonna. Fra p e nome manca il punto", "SELECT p.nome FROM prodotti p"),
        .init("SELECT clienti nome FROM clienti", "clienti è una tabella, non una colonna. Fra clienti e nome manca il punto", "SELECT clienti.nome FROM clienti"),
        .init("SELECT o.id, c.nome FROM ordini o JOIN clienti c ON c id = o.cliente_id", "Fra c e id manca il punto: c.id", "SELECT o.id, c.nome FROM ordini o JOIN clienti c ON c.id = o.cliente_id"),
        .init("SELECT c.nome FROM clienti c WHERE c.id > 1 AND c citta = 'Roma'", "Fra c e citta manca il punto: c.citta", "SELECT c.nome FROM clienti c WHERE c.id > 1 AND c.citta = 'Roma'"),
        .init("SELECT nome FROM clienti WHERE clienti id = 2", "Fra clienti e id manca il punto: clienti.id", "SELECT nome FROM clienti WHERE clienti.id = 2"),
        .init("SELECT nome FROM prodotti BY nome", "Prima di BY manca ORDER oppure GROUP", "SELECT nome FROM prodotti ORDER BY nome"),
        .init("SELECT nome FROM prodotti ORDER nome", "Dopo ORDER manca BY", "SELECT nome FROM prodotti ORDER BY nome"),
        .init("UPDATE clienti email = 'x' WHERE id = 2", "manca SET", "UPDATE clienti SET email = 'x' WHERE id = 2"),
        .init("UPDATE prodotti SET scorte 3 WHERE id = 2", "Dopo scorte manca =", "UPDATE prodotti SET scorte = 3 WHERE id = 2"),
        .init("DELETE righe WHERE ordine_id = 1", "Dopo DELETE manca FROM", "DELETE FROM righe WHERE ordine_id = 1"),
        .init("INSERT clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')", "Dopo INSERT manca INTO", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("INSERT INTO clienti (id, nome, citta) (91, 'Ada', 'Bari')", "manca VALUES", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')", "manca INSERT", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("TABLE sedi (id INTEGER)", "manca CREATE", "CREATE TABLE sedi (id INTEGER)"),
        .init("prodotti SET scorte = 1", "manca UPDATE", "UPDATE prodotti SET scorte = 1"),
        .init("tempi AS (SELECT 1 AS a) SELECT a FROM tempi", "manca WITH", "WITH tempi AS (SELECT 1 AS a) SELECT a FROM tempi"),
        .init("WITH tempi (SELECT 1 AS a) SELECT a FROM tempi", "Dopo tempi manca AS", "WITH tempi AS (SELECT 1 AS a) SELECT a FROM tempi"),
        .init("CREATE VIEW care SELECT nome FROM prodotti", "Dopo care manca AS", "CREATE VIEW care AS SELECT nome FROM prodotti"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY, nome TEXT)", "Dopo PRIMARY manca KEY", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT)"),
        .init("CREATE TABLE sedi (id INTEGER, nome TEXT NOT)", "Dopo NOT manca NULL", "CREATE TABLE sedi (id INTEGER, nome TEXT NOT NULL)"),
        .init("SELECT nome FROM clienti c LEFT ordini o ON o.cliente_id = c.id", "Dopo LEFT manca JOIN", "SELECT nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id"),
        .init("CREATE INDEX per_nome prodotti (nome)", "manca ON", "CREATE INDEX per_nome ON prodotti (nome)"),
        .init("SELECT nome, ROW_NUMBER() (ORDER BY id) AS pos FROM clienti", "manca OVER", "SELECT nome, ROW_NUMBER() OVER (ORDER BY id) AS pos FROM clienti"),
        .init("SELECT nome FROM clienti WHERE email NULL", "scrivi IS NULL", "SELECT nome FROM clienti WHERE email IS NULL"),
        .init("SELECT o id FROM ordini o", "Fra o e id manca il punto: o.id", "SELECT o.id FROM ordini o"),
        .init("SELECT .nome FROM clienti", "Prima del punto manca il nome della tabella", "SELECT clienti.nome FROM clienti"),
        .init("SELECT o FROM ordini o", "per esempio o.id", "SELECT o.id FROM ordini o"),
        .init("SELECT o.id FROM ordini", "scrivilo subito dopo il nome della tabella: ordini o", "SELECT o.id FROM ordini o"),
        .init("SELECT nome FROM clienti WHERE id = (SELECT MAX(cliente_id))", "scrivi FROM e il nome della tabella", "SELECT nome FROM clienti WHERE id = (SELECT MAX(cliente_id) FROM ordini)"),
        .init("SELECT nome prezzo categoria FROM prodotti", "virgola prima di categoria", "SELECT nome prezzo, categoria FROM prodotti"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY nome TEXT)", "virgola prima di nome", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT)"),
    ]

    static let parentesi: [Rimedio] = [
        .init("SELECT COUNT(* FROM prodotti", "Prima di FROM manca una parentesi chiusa", "SELECT COUNT(*) FROM prodotti"),
        .init("SELECT COUNT(*)) FROM clienti", "parentesi chiusa è di troppo", "SELECT COUNT(*) FROM clienti"),
        .init("SELECT SUM scorte FROM prodotti", "dopo il nome vanno le parentesi, per esempio SUM(…)", "SELECT SUM(scorte) FROM prodotti"),
        .init("SELECT COUNT * FROM clienti", "COUNT vuole le parentesi: COUNT(*)", "SELECT COUNT(*) FROM clienti"),
        .init("SELECT nome FROM prodotti WHERE prezzo = SELECT MAX(prezzo) FROM prodotti", "va scritta fra parentesi", "SELECT nome FROM prodotti WHERE prezzo = (SELECT MAX(prezzo) FROM prodotti)"),
        .init("SELECT COALESCE(SELECT MAX(prezzo) FROM prodotti, 0)", "parentesi sue", "SELECT COALESCE((SELECT MAX(prezzo) FROM prodotti), 0)"),
        .init("SELECT nome FROM clienti WHERE citta IN 'Bari'", "IN ('Bari')", "SELECT nome FROM clienti WHERE citta IN ('Bari')"),
        .init("SELECT nome FROM clienti WHERE citta = ('Bari', 'Roma')", "scrivi IN al posto di =", "SELECT nome FROM clienti WHERE citta IN ('Bari', 'Roma')"),
        .init("SELECT nome FROM clienti WHERE citta ('Bari', 'Roma')", "citta è una colonna, non una funzione", "SELECT nome FROM clienti WHERE citta IN ('Bari', 'Roma')"),
        .init("SELECT nome FROM clienti WHERE citta NOT ('Bari', 'Roma')", "scrivi NOT IN", "SELECT nome FROM clienti WHERE citta NOT IN ('Bari', 'Roma')"),
        .init("SELECT (nome, citta) FROM clienti", "Dopo SELECT scrivi le colonne senza parentesi", "SELECT nome, citta FROM clienti"),
        .init("WITH t AS SELECT 1 AS a SELECT a FROM t", "La query di una CTE va scritta fra parentesi", "WITH t AS (SELECT 1 AS a) SELECT a FROM t"),
        .init("WITH t AS (SELECT 1 AS a), SELECT a FROM t", "Dopo l’ultima CTE non va la virgola", "WITH t AS (SELECT 1 AS a) SELECT a FROM t"),
        .init("WITH t AS (SELECT 1 AS a) u AS (SELECT 2 AS b) SELECT a, b FROM t, u", "Fra una CTE e la seguente va una virgola", "WITH t AS (SELECT 1 AS a), u AS (SELECT 2 AS b) SELECT a, b FROM t, u"),
        .init("INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari') (92, 'Ugo', 'Bari')", "Fra un gruppo di valori e il seguente va una virgola", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari'), (92, 'Ugo', 'Bari')"),
        .init("INSERT INTO clienti id, nome, citta VALUES (91, 'Ada', 'Bari')", "le colonne vanno fra parentesi", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("INSERT INTO clienti (id, nome, citta) VALUES 91, 'Ada', 'Bari'", "Dopo VALUES servono i valori fra parentesi", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("CREATE TABLE sedi id INTEGER", "Le colonne della tabella vanno fra parentesi", "CREATE TABLE sedi (id INTEGER)"),
        .init("CREATE TABLE soglie (id INTEGER, minimo INTEGER CHECK minimo > 0)", "Dopo CHECK la condizione va fra parentesi", "CREATE TABLE soglie (id INTEGER, minimo INTEGER CHECK (minimo > 0))"),
        .init("SELECT ROW_NUMBER OVER (ORDER BY id) FROM clienti", "ROW_NUMBER()", "SELECT ROW_NUMBER() OVER (ORDER BY id) FROM clienti"),
        .init("SELECT ROW_NUMBER() OVER ORDER BY id FROM clienti", "OVER (ORDER BY id)", "SELECT ROW_NUMBER() OVER (ORDER BY id) FROM clienti"),
    ]

    static let operatori: [Rimedio] = [
        .init("SELECT nome FROM prodotti WHERE prezzo > = 100", ">= senza spazi", "SELECT nome FROM prodotti WHERE prezzo >= 100"),
        .init("SELECT nome FROM prodotti WHERE prezzo =< 100", "minore o uguale si scrive <=", "SELECT nome FROM prodotti WHERE prezzo <= 100"),
        .init("SELECT nome FROM prodotti WHERE prezzo ≥ 100", "Al posto di ≥ scrivi >=", "SELECT nome FROM prodotti WHERE prezzo >= 100"),
        .init("SELECT nome FROM clienti WHERE email = IS NULL", "IS NULL, senza =", "SELECT nome FROM clienti WHERE email IS NULL"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 100 && scorte > 1", "scrivi AND", "SELECT nome FROM prodotti WHERE prezzo > 100 AND scorte > 1"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 100 e scorte > 1", "AND, non e", "SELECT nome FROM prodotti WHERE prezzo > 100 AND scorte > 1"),
        .init("SELECT nome FROM prodotti WHERE prezzo BETWEEN 100, 200", "scrivi AND, non una virgola", "SELECT nome FROM prodotti WHERE prezzo BETWEEN 100 AND 200"),
        .init("SELECT nome FROM prodotti LIMIT = 5", "Dopo LIMIT va subito il numero", "SELECT nome FROM prodotti LIMIT 5"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 10,5", "I decimali si scrivono con il punto", "SELECT nome FROM prodotti WHERE prezzo > 10.5"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 1.000.000", "1000000", "SELECT nome FROM prodotti WHERE prezzo > 1000000"),
        .init("SELECT nome FROM clienti WHERE citta = Reggio Emilia", "'Reggio Emilia'", "SELECT nome FROM clienti WHERE citta = 'Reggio Emilia'"),
        .init("SELECT nome FROM prodotti WHERE nome LIKE %pen%", "LIKE '%pen%'", "SELECT nome FROM prodotti WHERE nome LIKE '%pen%'"),
        .init("INSERT INTO libri VALUES (91, 'L'isola', 'Romanzo', 2026)", "'L''isola'", "INSERT INTO libri VALUES (91, 'L''isola', 'Romanzo', 2026)", archivio: "biblioteca"),
    ]

    static let ordine: [Rimedio] = [
        .init("SELECT nome FROM prodotti ORDER BY DESC prezzo", "DESC si scrive dopo la colonna", "SELECT nome FROM prodotti ORDER BY prezzo DESC"),
        .init("SELECT TOP 5 nome FROM prodotti", "LIMIT in fondo", "SELECT nome FROM prodotti LIMIT 5"),
        .init("DELETE * FROM righe", "togli l’asterisco", "DELETE FROM righe"),
        .init("DELETE qta FROM righe", "dopo DELETE va subito FROM", "DELETE FROM righe"),
        .init("UPDATE clienti WHERE id = 2 SET email = 'x'", "scrivi prima SET", "UPDATE clienti SET email = 'x' WHERE id = 2"),
        .init("UPDATE clienti SET email = 'x', SET citta = 'Bari' WHERE id = 2", "SET si scrive una volta sola", "UPDATE clienti SET email = 'x', citta = 'Bari' WHERE id = 2"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 1 WHERE scorte > 1", "unisci le condizioni con AND", "SELECT nome FROM prodotti WHERE prezzo > 1 AND scorte > 1"),
        .init("SELECT nome FROM prodotti ORDER BY nome ORDER BY prezzo", "in un solo ORDER BY", "SELECT nome FROM prodotti ORDER BY nome, prezzo"),
        .init("SELECT nome FROM prodotti FROM clienti", "usa JOIN", "SELECT o.id FROM clienti c JOIN ordini o ON o.cliente_id = c.id"),
        .init("SELECT nome FROM FROM prodotti", "FROM è scritto due volte", "SELECT nome FROM prodotti"),
        .init("SELECT nome FROM prodotti; WHERE prezzo > 100", "ha già chiuso il comando", "SELECT nome FROM prodotti WHERE prezzo > 100"),
        .init("SELECT nome; FROM prodotti", "ha già chiuso il comando", "SELECT nome FROM prodotti"),
        .init("SELECT nome FROM clienti ON clienti.id = 1", "ON segue JOIN", "SELECT nome FROM clienti JOIN ordini ON clienti.id = cliente_id"),
        .init("SELECT categoria, COUNT(*) FROM prodotti WHERE COUNT(*) > 1 GROUP BY categoria", "HAVING dopo GROUP BY", "SELECT categoria, COUNT(*) FROM prodotti GROUP BY categoria HAVING COUNT(*) > 1"),
        .init("SELECT nome FROM prodotti WHERE prezzo = MAX(prezzo)", "query fra parentesi", "SELECT nome FROM prodotti WHERE prezzo = (SELECT MAX(prezzo) FROM prodotti)"),
        .init("SELECT MAX(COUNT(*)) FROM prodotti GROUP BY categoria", "in una CTE", "WITH t AS (SELECT COUNT(*) AS n FROM prodotti GROUP BY categoria) SELECT MAX(n) FROM t"),
        .init("SELECT EXTRACT(YEAR FROM data) FROM ordini", "SQLite non ha EXTRACT", "SELECT strftime('%Y', data) FROM ordini"),
        .init("CREATE TABLE prove (id INTEGER, cliente_nome TEXT REFERENCES clienti(nome)); INSERT INTO prove VALUES (1, 'Ada')", "Dopo REFERENCES va la chiave primaria, per esempio clienti(id)", "CREATE TABLE prove (id INTEGER, cliente_id INTEGER REFERENCES clienti(id)); INSERT INTO prove VALUES (1, 1)"),
    ]

    @Test("Chi segue la spiegazione ottiene un comando che funziona",
          arguments: paroleMancanti + parentesi + operatori + ordine)
    func rimedio(_ caso: Rimedio) throws {
        let s = try #require(try Rimedio.spiega(caso.sbagliato, caso.archivio), "nessun errore")
        #expect(s.spiegazione.contains(caso.parole), "\(s.titolo). \(s.spiegazione)")
        let corretto = try Rimedio.spiega(caso.corretto, caso.archivio)
        #expect(corretto == nil, "il comando corretto dà errore: \(corretto?.messaggioSQLite ?? "")")
    }

    /// Senza punto e virgola SQLite dice «incomplete input»; con il punto e virgola indica proprio quello.
    static let interrotti: [(sql: String, parole: String)] = [
        ("SELECT", "mancano le colonne da leggere"), ("SELECT nome FROM", "manca il nome della tabella"),
        ("SELECT nome FROM prodotti WHERE", "manca una condizione"), ("SELECT nome FROM prodotti WHERE prezzo >", "Dopo > manca un valore"),
        ("SELECT nome FROM prodotti WHERE prezzo > 100 AND", "Dopo AND manca una condizione"),
        ("SELECT nome FROM prodotti WHERE prezzo BETWEEN 100", "due limiti uniti da AND"),
        ("SELECT nome FROM prodotti WHERE categoria IN", "un elenco fra parentesi"),
        ("SELECT nome FROM prodotti WHERE (prezzo > 1", "Manca una parentesi chiusa"),
        ("SELECT nome FROM prodotti ORDER", "Dopo ORDER manca BY"), ("SELECT nome FROM prodotti ORDER BY", "manca la colonna"),
        ("SELECT nome FROM prodotti LIMIT", "manca il numero di righe"), ("SELECT nome, prezzo AS", "Dopo AS manca il nome"),
        ("SELECT nome, CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok'", "Manca END"),
        ("SELECT nome FROM clienti JOIN ordini ON", "Dopo ON manca una condizione"), ("SELECT nome FROM clienti UNION", "manca la seconda query"),
        ("SELECT nome FROM clienti WHERE email IS", "NULL oppure NOT NULL"), ("SELECT nome FROM prodotti WHERE nome LIKE Pen%", "LIKE 'Pen%'"),
        ("INSERT INTO clienti", "scrivi VALUES"), ("INSERT INTO clienti (id, nome) VALUES", "i valori fra parentesi"),
        ("UPDATE prodotti", "manca SET"), ("UPDATE prodotti SET prezzo", "mancano = e il nuovo valore"),
        ("DELETE", "mancano FROM e il nome della tabella"), ("CREATE TABLE sedi", "le sue colonne"),
        ("CREATE VIEW care", "mancano AS e la query"), ("CREATE INDEX i ON prodotti", "le colonne dell’indice"),
        ("WITH t AS (SELECT 1 AS a)", "manca la query che la usa"), ("DROP VIEW", "manca il nome della vista"),
    ]

    @Test("Il punto e virgola finale non cambia la spiegazione", arguments: interrotti)
    func puntoEVirgola(_ sql: String, _ parole: String) throws {
        let senza = try #require(try Rimedio.spiega(sql, "negozio")), con = try #require(try Rimedio.spiega(sql + ";", "negozio"))
        #expect(senza.titolo == "Il comando è incompleto" && senza.spiegazione.contains(parole), "\(senza.titolo). \(senza.spiegazione)")
        #expect(con.titolo == senza.titolo && con.spiegazione == senza.spiegazione, "con il punto e virgola: \(con.spiegazione)")
    }

    // MARK: Le query del corso

    private static let parole: Set<String> = ["SELECT", "DISTINCT", "FROM", "WHERE", "JOIN", "ON", "GROUP", "BY", "HAVING", "ORDER", "LIMIT",
                                              "AND", "LIKE", "BETWEEN", "THEN", "CASE", "WHEN", "END", "INSERT", "INTO", "VALUES", "UPDATE",
                                              "SET", "DELETE", "CREATE", "WITH", "OVER", "EXISTS", "COMMIT", "ROLLBACK"]

    /// Toglie o rovina una parola per volta: la spiegazione deve nominare proprio quella.
    @Test("Nelle query del corso la spiegazione ritrova la parola che manca o è scritta male", arguments: [true, false])
    func paroleRitrovate(_ tolta: Bool) throws {
        let spiegatore = SpiegatoreErrori(Materiali.corso)
        var provate = 0, perse: [String] = []
        for attivita in Materiali.corso.attivitaSQL {
            let elementi = LettoreSQL.leggi(Materiali.soluzione(attivita.id).sql)
            var sessione = try Materiali.sessione(attivita.database)
            for (i, elemento) in elementi.enumerated() where Self.parole.contains(elemento.maiuscolo) && (tolta || elemento.testo.count > 3) {
                var testi = elementi.map(\.testo)
                testi[i] = tolta ? "" : String(elemento.testo.dropLast(2)) + String(elemento.testo.suffix(2).reversed())
                let sql = testi.joined()
                guard let errore = sessione.esegui(sql).errore else {
                    // Il testo funziona ancora, magari con un altro significato: si riparte da dati nuovi.
                    sessione = try Materiali.sessione(attivita.database)
                    continue
                }
                if sessione.transazioneAperta { sessione = try Materiali.sessione(attivita.database) }
                provate += 1
                let s = spiegatore.spiega(errore, sql: sql, database: attivita.database)
                if !s.spiegazione.contains(elemento.maiuscolo) { perse.append("\(elemento.maiuscolo) in «\(sql)»: \(s.spiegazione)") }
            }
        }
        #expect(provate > 300 && perse.count * 20 < provate, "\(perse.count) su \(provate)\n\(perse.prefix(40).joined(separator: "\n"))")
    }

    // MARK: Comandi che funzionano, ma non come sembra

    @Test("Un consiglio accompagna i testi fra virgolette, 'NULL' e le date senza apici", arguments: [
        ("SELECT nome FROM clienti WHERE citta = \"Roma\"", ["SQLite ha letto \"Roma\" come un testo", "'Roma'"]),
        ("INSERT INTO clienti (id, nome, citta) VALUES (91, \"D'Angelo\", 'Bari')", ["'D''Angelo'"]),
        ("SELECT nome FROM clienti WHERE email <> 'NULL'", ["'NULL' fra apici è un testo", "IS NOT NULL"]),
        ("INSERT INTO clienti (id, nome, citta, email) VALUES (91, 'Ada', 'Bari', \"null\")", ["'NULL' fra apici è un testo"]),
        ("SELECT id FROM ordini WHERE data >= 2026-03-01", ["Senza apici 2026-03-01 è una sottrazione", "'2026-03-01'"]),
        ("SELECT nome FROM clienti WHERE citta = 'Roma' AND email IS NULL", []),
        ("SELECT id FROM ordini WHERE data >= '2026-03-01'", []),
        ("SELECT nome AS \"Nome\" FROM clienti ORDER BY \"Nome\"", []),
        ("SELECT 2026 - 3 - 1", []),
    ])
    func consigli(_ sql: String, _ parole: [String]) throws {
        let esito = try Materiali.sessione("negozio").esegui(sql)
        #expect(esito.errore == nil)
        let consigli = esito.istruzioni.flatMap(\.consigli)
        #expect(consigli.isEmpty == parole.isEmpty, "\(consigli)")
        for parola in parole { #expect(consigli.contains { $0.contains(parola) }, "manca «\(parola)»: \(consigli)") }
    }
}
