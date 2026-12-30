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
        .init("SELECT nome FROM clienti citta NOT IN ('Roma', 'Bari')", "Prima di citta manca WHERE", "SELECT nome FROM clienti WHERE citta NOT IN ('Roma', 'Bari')"),
        .init("SELECT nome FROM clienti citta NOT LIKE 'R%'", "Prima di citta manca WHERE", "SELECT nome FROM clienti WHERE citta NOT LIKE 'R%'"),
        .init("SELECT nome FROM clienti WHERE NOT IN ('Roma', 'Bari')", "manca la colonna da confrontare", "SELECT nome FROM clienti WHERE citta NOT IN ('Roma', 'Bari')"),
        // Un CASE scritto dopo ha il suo END: qui manca quello del primo.
        .init("SELECT CASE WHEN scorte < 5 THEN 'poco' ELSE 'ok' AS stato, CASE WHEN prezzo > 1000 THEN 'caro' ELSE 'base' END AS fascia FROM prodotti", "Manca END alla fine di CASE",
              "SELECT CASE WHEN scorte < 5 THEN 'poco' ELSE 'ok' END AS stato, CASE WHEN prezzo > 1000 THEN 'caro' ELSE 'base' END AS fascia FROM prodotti"),
        .init("SELECT CASE WHEN scorte < 5 THEN 'poco' ELSE 'ok', CASE WHEN prezzo > 1000 THEN 'caro' ELSE 'base' END FROM prodotti", "Manca END alla fine di CASE",
              "SELECT CASE WHEN scorte < 5 THEN 'poco' ELSE 'ok' END, CASE WHEN prezzo > 1000 THEN 'caro' ELSE 'base' END FROM prodotti"),
        .init("SELECT CASE WHEN scorte < 5 THEN 'poco' ELSE 'ok' FROM prodotti ORDER BY CASE WHEN prezzo > 5 THEN 1 ELSE 2 END", "Manca END alla fine di CASE",
              "SELECT CASE WHEN scorte < 5 THEN 'poco' ELSE 'ok' END FROM prodotti ORDER BY CASE WHEN prezzo > 5 THEN 1 ELSE 2 END"),
        // CASE: dopo ELSE va soltanto un valore, e il titolo segue END.
        .init("SELECT nome, CASE WHEN prezzo > 100 THEN 'caro' ELSE prezzo < 50 THEN 'economico' END FROM prodotti", "scrivi WHEN al posto di ELSE",
              "SELECT nome, CASE WHEN prezzo > 100 THEN 'caro' WHEN prezzo < 50 THEN 'economico' END FROM prodotti"),
        .init("SELECT nome, CASE WHEN prezzo > 100 THEN 'caro' ELSE prezzo < 50 END THEN 'economico' END FROM prodotti", "scrivi WHEN al posto di ELSE",
              "SELECT nome, CASE WHEN prezzo > 100 THEN 'caro' WHEN prezzo < 50 THEN 'economico' END FROM prodotti"),
        .init("SELECT nome, CASE WHEN prezzo > 100 THEN 'caro' ELSE 'economico' AS fascia END FROM prodotti", "AS va dopo END",
              "SELECT nome, CASE WHEN prezzo > 100 THEN 'caro' ELSE 'economico' END AS fascia FROM prodotti"),
        .init("SELECT nome, CASE WHEN prezzo > 100 THEN 'caro' END ELSE 'economico' END FROM prodotti", "END ha già chiuso CASE: ELSE va prima di END",
              "SELECT nome, CASE WHEN prezzo > 100 THEN 'caro' ELSE 'economico' END FROM prodotti"),
        .init("SELECT nome, CASE categoria WHEN 'Carta' ELSE 'altro' END FROM prodotti", "Dopo il valore di WHEN manca THEN",
              "SELECT nome, CASE categoria WHEN 'Carta' THEN 'carta' ELSE 'altro' END FROM prodotti"),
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
        .init("SELECT nome FROM prodotti WHERE prezzo > 1.500,00", "con il punto: 1500.00.", "SELECT nome FROM prodotti WHERE prezzo > 1500.00"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 1.000.000", "1000000", "SELECT nome FROM prodotti WHERE prezzo > 1000000"),
        .init("SELECT nome FROM clienti WHERE citta = Reggio Emilia", "'Reggio Emilia'", "SELECT nome FROM clienti WHERE citta = 'Reggio Emilia'"),
        .init("SELECT nome FROM prodotti WHERE nome LIKE %pen%", "LIKE '%pen%'", "SELECT nome FROM prodotti WHERE nome LIKE '%pen%'"),
        .init("INSERT INTO libri VALUES (91, 'L'isola', 'Romanzo', 2026)", "'L''isola'", "INSERT INTO libri VALUES (91, 'L''isola', 'Romanzo', 2026)", archivio: "biblioteca"),
    ]

    static let ordine: [Rimedio] = [
        .init("SELECT nome FROM prodotti ORDER BY DESC prezzo", "DESC si scrive dopo la colonna", "SELECT nome FROM prodotti ORDER BY prezzo DESC"),
        .init("SELECT nome, RANK() OVER (ORDER BY prezzo decrescente) FROM prodotti", "Al posto di decrescente scrivi DESC", "SELECT nome, RANK() OVER (ORDER BY prezzo DESC) FROM prodotti"),
        .init("SELECT nome FROM prodotti ORDER BY prezzo DESCENDING", "Al posto di DESCENDING scrivi DESC", "SELECT nome FROM prodotti ORDER BY prezzo DESC"),
        .init("SELECT nome FROM prodotti ORDER BY prezzo crescente, nome", "Al posto di crescente scrivi ASC", "SELECT nome FROM prodotti ORDER BY prezzo ASC, nome"),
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

    /// Abitudini di altri database, di altri linguaggi o dell'italiano.
    static let altreUsanze: [Rimedio] = [
        .init("SELECT nome FROM clienti FETCH FIRST 3 ROWS ONLY", "scrivi LIMIT in fondo", "SELECT nome FROM clienti LIMIT 3"),
        .init("SELECT nome FROM clienti MINUS SELECT nome FROM prodotti", "scrivi EXCEPT, non MINUS", "SELECT nome FROM clienti EXCEPT SELECT nome FROM prodotti"),
        .init("SELECT nome // i nomi\nFROM clienti", "due trattini: --", "SELECT nome -- i nomi\nFROM clienti"),
        .init("SELECT nome # i nomi\nFROM clienti", "due trattini: --", "SELECT nome -- i nomi\nFROM clienti"),
        .init("SELECT prezzo // 100 FROM prodotti", "basta una barra sola", "SELECT prezzo / 100 FROM prodotti"),
        .init("SELECT nome, prezzo x 2 FROM prodotti", "Per moltiplicare scrivi *, non x", "SELECT nome, prezzo * 2 FROM prodotti"),
        .init("SELECT id FROM ordini WHERE data >= DATE '2026-01-01'", "togli DATE", "SELECT id FROM ordini WHERE data >= '2026-01-01'"),
        .init("UPDATE prodotti SET prezzo += 10 WHERE id = 1", "prezzo = prezzo + 10", "UPDATE prodotti SET prezzo = prezzo + 10 WHERE id = 1"),
        .init("SELECT nome FROM prodotti ORDER BY prezzo decrescente", "Al posto di decrescente scrivi DESC", "SELECT nome FROM prodotti ORDER BY prezzo DESC"),
        .init("SELECT strftime(%Y, data) FROM ordini", "strftime('%Y', …)", "SELECT strftime('%Y', data) FROM ordini"),
        .init("SELECT nome, IF scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti", "senza IF", "SELECT nome, CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti"),
        .init("SELECT nome, CASE IF scorte = 0 THEN 'finito' END FROM prodotti", "Dopo CASE scrivi WHEN, non IF", "SELECT nome, CASE WHEN scorte = 0 THEN 'finito' END FROM prodotti"),
        .init("SELECT YEAR(data) FROM ordini", "strftime('%Y', data)", "SELECT strftime('%Y', data) FROM ordini"),
        .init("SELECT o.id FROM ordini o WHERE MONTH(o.data) = 3", "strftime('%m', o.data)", "SELECT o.id FROM ordini o WHERE strftime('%m', o.data) = '03'"),
        .init("SELECT LEN(nome) FROM clienti", "si scrive LENGTH(nome)", "SELECT LENGTH(nome) FROM clienti"),
        .init("SELECT LEFT(nome, 1) FROM clienti", "SUBSTR(nome, 1, 3)", "SELECT SUBSTR(nome, 1, 1) FROM clienti"),
        .init("SELECT AVERAGE(prezzo) FROM prodotti", "si scrive AVG(prezzo)", "SELECT AVG(prezzo) FROM prodotti"),
        .init("SELECT NVL(email, 'assente') FROM clienti", "COALESCE(email, 'assente')", "SELECT COALESCE(email, 'assente') FROM clienti"),
        .init("SELECT ISNULL(email, 'assente') FROM clienti", "COALESCE(email, 'assente')", "SELECT COALESCE(email, 'assente') FROM clienti"),
        .init("SELECT nome FROM clienti WHERE ISNULL(email)", "scrivi email IS NULL", "SELECT nome FROM clienti WHERE email IS NULL"),
        .init("SELECT prezzo + 10% FROM prodotti", "% non indica una percentuale. Per il 10% di un valore moltiplicalo per 0.1", "SELECT prezzo + prezzo * 0.1 FROM prodotti"),
        .init("UPDATE prodotti SET prezzo = prezzo + 10%", "moltiplicalo per 0.1", "UPDATE prodotti SET prezzo = prezzo + prezzo * 0.1"),
        .init("SELECT nome FROM clienti DOVE citta = 'Roma'", "WHERE, non DOVE", "SELECT nome FROM clienti WHERE citta = 'Roma'"),
        .init("SELECT NOW()", "date('now'). Negli esercizi usa la data scritta nella consegna", "SELECT date('now')"),
        .init("TRUNCATE TABLE righe", "scrivi DELETE FROM", "DELETE FROM righe"),
        .init("START TRANSACTION", "comincia con BEGIN", "BEGIN; ROLLBACK"),
        .init("SHOW TABLES", "sono nella scheda dei dati", "SELECT * FROM clienti"),
        .init("USE negozio", "scrivi subito la query", "SELECT nome FROM clienti"),
        .init("SELECT nome FROM clienti c dove c.id = 1", "scrivere WHERE, non dove", "SELECT nome FROM clienti c WHERE c.id = 1"),
    ]

    static let confronti: [Rimedio] = [
        .init("SELECT nome FROM clienti WHERE citta IS IN ('Roma')", "Scrivi IN, senza IS", "SELECT nome FROM clienti WHERE citta IN ('Roma')"),
        .init("SELECT nome FROM clienti WHERE citta <> IN ('Roma')", "Scrivi NOT IN, senza <>", "SELECT nome FROM clienti WHERE citta NOT IN ('Roma')"),
        .init("SELECT nome FROM clienti WHERE citta = LIKE 'R%'", "Scrivi LIKE, senza =", "SELECT nome FROM clienti WHERE citta LIKE 'R%'"),
        .init("SELECT nome FROM clienti WHERE citta IN = ('Roma')", "Scrivi IN, senza =", "SELECT nome FROM clienti WHERE citta IN ('Roma')"),
        .init("SELECT nome FROM clienti WHERE id NOT 1", "scrivi <>, per esempio id <> 1", "SELECT nome FROM clienti WHERE id <> 1"),
        .init("SELECT nome FROM clienti WHERE citta NOT = 'Roma'", "per esempio citta <> 'Roma'", "SELECT nome FROM clienti WHERE citta <> 'Roma'"),
        .init("SELECT nome FROM clienti WHERE id =! 1", "Per «diverso da» scrivi <>", "SELECT nome FROM clienti WHERE id <> 1"),
        .init("SELECT nome FROM clienti WHERE email NOT IS NULL", "scrivi IS NOT NULL", "SELECT nome FROM clienti WHERE email IS NOT NULL"),
        .init("SELECT nome FROM clienti WHERE email IS NOT = NULL", "IS NOT NULL, senza =", "SELECT nome FROM clienti WHERE email IS NOT NULL"),
        .init("SELECT nome FROM clienti WHERE email IS vuota", "mancante scrivi IS NULL", "SELECT nome FROM clienti WHERE email IS NULL"),
        .init("SELECT nome FROM clienti WHERE email IS NOT vuota", "presente scrivi IS NOT NULL", "SELECT nome FROM clienti WHERE email IS NOT NULL"),
        .init("SELECT nome FROM clienti WHERE citta = 'Roma', 'Bari'", "usa IN e un elenco fra parentesi", "SELECT nome FROM clienti WHERE citta IN ('Roma', 'Bari')"),
        .init("SELECT nome FROM clienti WHERE citta = 'Roma' 'Bari'", "usa IN e un elenco fra parentesi", "SELECT nome FROM clienti WHERE citta IN ('Roma', 'Bari')"),
        .init("SELECT nome FROM clienti WHERE citta <> 'Roma', 'Bari'", "usa NOT IN e un elenco fra parentesi", "SELECT nome FROM clienti WHERE citta NOT IN ('Roma', 'Bari')"),
        .init("SELECT nome FROM clienti WHERE citta LIKE 'R%', 'B%'", "ripeti la condizione dopo OR", "SELECT nome FROM clienti WHERE citta LIKE 'R%' OR citta LIKE 'B%'"),
        .init("SELECT nome FROM prodotti WHERE prezzo BETWEEN 100 200", "due limiti uniti da AND", "SELECT nome FROM prodotti WHERE prezzo BETWEEN 100 AND 200"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 100 100", "100 è scritto due volte", "SELECT nome FROM prodotti WHERE prezzo > 100"),
        .init("SELECT nome FROM clienti WHERE citta uguale 'Roma'", "«uguale» non è un confronto di SQL: usa =", "SELECT nome FROM clienti WHERE citta = 'Roma'"),
        .init("SELECT nome FROM clienti c WHERE c.id EXISTS (SELECT 1 FROM ordini WHERE cliente_id = c.id)", "togli c.id", "SELECT nome FROM clienti c WHERE EXISTS (SELECT 1 FROM ordini WHERE cliente_id = c.id)"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 10 euro", "togli euro", "SELECT nome FROM prodotti WHERE prezzo > 10"),
        .init("SELECT nome FROM prodotti WHERE prezzo > 5€", "5€ non è un numero: scrivi soltanto 5", "SELECT nome FROM prodotti WHERE prezzo > 5"),
        .init("SELECT nome FROM prodotti WHERE prezzo > €5", "senza il simbolo della moneta", "SELECT nome FROM prodotti WHERE prezzo > 5"),
        .init("SELECT nome FROM clienti WHERE nome = ''Ada''", "un apice solo per parte: 'Ada'", "SELECT nome FROM clienti WHERE nome = 'Ada'"),
        .init("SELECT nome FROM clienti WHERE citta = `Reggio Emilia`", "fra apici singoli: 'Reggio Emilia'", "SELECT nome FROM clienti WHERE citta = 'Reggio Emilia'"),
        .init("SELECT citta, COUNT(*) FROM clienti GROUP BY citta WHERE COUNT(*) > 1", "scrivi HAVING, non WHERE", "SELECT citta, COUNT(*) FROM clienti GROUP BY citta HAVING COUNT(*) > 1"),
        .init("SELECT nome FROM clienti WHERE nome = Ada'", "manca l’apice di apertura: 'Ada'", "SELECT nome FROM clienti WHERE nome = 'Ada'"),
        .init("SELECT id FROM ordini WHERE data >= 2026-01-01'", "l’apice di apertura: '2026-01-01'", "SELECT id FROM ordini WHERE data >= '2026-01-01'"),
        .init("SELECT nome FROM clienti WHERE citta IN ('Roma, 'Bari')", "manca l’apice che chiude 'Roma'", "SELECT nome FROM clienti WHERE citta IN ('Roma', 'Bari')"),
        .init("SELECT nome FROM prodotti HAVING prezzo > 100", "Per scegliere le singole righe usa WHERE", "SELECT nome FROM prodotti WHERE prezzo > 100"),
    ]

    static let modifiche: [Rimedio] = [
        .init("UPDATE clienti c SET citta = 'Bari' WHERE c.id = 1", "qui serve AS: UPDATE clienti AS c", "UPDATE clienti AS c SET citta = 'Bari' WHERE c.id = 1"),
        .init("UPDATE clienti SET clienti.citta = 'Bari' WHERE id = 1", "soltanto il nome della colonna: citta", "UPDATE clienti SET citta = 'Bari' WHERE id = 1"),
        .init("UPDATE clienti SET (citta = 'Bari') WHERE id = 1", "Dopo SET non servono parentesi", "UPDATE clienti SET citta = 'Bari' WHERE id = 1"),
        .init("UPDATE clienti SET citta = 'Bari' IF id = 1", "Al posto di IF serve WHERE", "UPDATE clienti SET citta = 'Bari' WHERE id = 1"),
        .init("INSERT INTO clienti (91, 'Zoe', 'Bari', NULL)", "Prima dei valori manca VALUES", "INSERT INTO clienti VALUES (91, 'Zoe', 'Bari', NULL)"),
        .init("CREATE TABLE sedi (id INTEGER, nome TEXT NOTNULL)", "NOT NULL si scrive in due parole", "CREATE TABLE sedi (id INTEGER, nome TEXT NOT NULL)"),
        .init("UPDATE FROM clienti SET citta = 'Bari'", "togli FROM", "UPDATE clienti SET citta = 'Bari'"),
        .init("DELETE FROM righe r WHERE r.ordine_id = 1", "qui serve AS: DELETE FROM righe AS r", "DELETE FROM righe AS r WHERE r.ordine_id = 1"),
        .init("DELETE FROM righe JOIN ordini ON ordine_id = ordini.id", "DELETE cambia una tabella sola", "DELETE FROM righe WHERE ordine_id IN (SELECT id FROM ordini)"),
        .init("INSERT INTO clienti SET nome = 'Zoe'", "Con INSERT scrivi le colonne fra parentesi", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Zoe', 'Bari')"),
        .init("INSERT INTO clienti (id, nome, citta) VALUES (SELECT 91, 'Zoe', 'Bari')", "togli VALUES e le parentesi", "INSERT INTO clienti (id, nome, citta) SELECT 91, 'Zoe', 'Bari'"),
        .init("CREATE TABLE sedi (id INTEGER; nome TEXT)", "Fra parentesi si separa con la virgola", "CREATE TABLE sedi (id INTEGER, nome TEXT)"),
        .init("CREATE TABLE sedi ()", "mancano le colonne della tabella", "CREATE TABLE sedi (id INTEGER)"),
        .init("CREATE TABLE sedi-1 (id INTEGER)", "scrivi sedi_1", "CREATE TABLE sedi_1 (id INTEGER)"),
        .init("CREATE TABLE 1sedi (id INTEGER)", "non può cominciare con una cifra", "CREATE TABLE sedi1 (id INTEGER)"),
        .init("CREATE TABLE sedi (id INTEGER AUTOINCREMENT)", "soltanto dopo INTEGER PRIMARY KEY", "CREATE TABLE sedi (id INTEGER PRIMARY KEY AUTOINCREMENT)"),
        .init("CREATE TABLE sedi (id INT PRIMARY KEY AUTOINCREMENT)", "INTEGER PRIMARY KEY, scritto per intero", "CREATE TABLE sedi (id INTEGER PRIMARY KEY AUTOINCREMENT)"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY AUTO_INCREMENT, nome TEXT)", "scrivi id INTEGER PRIMARY KEY, senza AUTO_INCREMENT", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT)"),
        .init("CREATE TABLE sedi (nome TEXT, codice INT NOT NULL AUTO_INCREMENT)", "scrivi codice INTEGER PRIMARY KEY, senza AUTO_INCREMENT", "CREATE TABLE sedi (nome TEXT, codice INTEGER PRIMARY KEY)"),
        .init("CREATE TABLE iscrizioni (corso_id INTEGER, persona_id INTEGER, PRIMARY KEY corso_id, persona_id)", "fra parentesi: PRIMARY KEY (corso_id, persona_id)",
              "CREATE TABLE iscrizioni (corso_id INTEGER, persona_id INTEGER, PRIMARY KEY (corso_id, persona_id))"),
        .init("CREATE TABLE sedi (id INTEGER, nome TEXT, UNIQUE nome)", "fra parentesi: UNIQUE (nome)", "CREATE TABLE sedi (id INTEGER, nome TEXT, UNIQUE (nome))"),
        // Le regole della tabella prima di una sua colonna.
        .init("CREATE TABLE sedi (id INTEGER, UNIQUE (nome), nome TEXT)", "nome è definita più avanti. Le regole che riguardano la tabella vanno in fondo", "CREATE TABLE sedi (id INTEGER, nome TEXT, UNIQUE (nome))"),
        .init("CREATE TABLE sedi (id INTEGER, PRIMARY KEY (id), nome TEXT)", "scrivi nome prima di PRIMARY KEY", "CREATE TABLE sedi (id INTEGER, nome TEXT, PRIMARY KEY (id))"),
        .init("CREATE TABLE sedi (id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id), cliente_id INTEGER)", "cliente_id è definita più avanti",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, PRIMARY KEY (id) nome TEXT)", "scrivi nome prima di PRIMARY KEY", "CREATE TABLE sedi (id INTEGER, nome TEXT, PRIMARY KEY (id))"),
        .init("CREATE TABLE sedi (id INTEGER, CONSTRAINT chiave PRIMARY KEY (id), nome TEXT)", "scrivi nome prima di CONSTRAINT", "CREATE TABLE sedi (id INTEGER, nome TEXT, CONSTRAINT chiave PRIMARY KEY (id))"),
        .init("CREATE TABLE sedi (PRIMARY KEY (id), id INTEGER)", "Le regole che riguardano la tabella vanno in fondo, dopo tutte le colonne.", "CREATE TABLE sedi (id INTEGER, PRIMARY KEY (id))"),
        // La regola scritta prima della sua colonna.
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY, UNIQUE nome TEXT NOT NULL)", "poi la regola: nome TEXT NOT NULL UNIQUE.", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL UNIQUE)"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY, UNIQUE (nome) TEXT NOT NULL)", "poi la regola: nome TEXT NOT NULL UNIQUE.", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL UNIQUE)"),
        .init("CREATE TABLE sedi (nome TEXT, PRIMARY KEY id INTEGER)", "poi la regola: id INTEGER PRIMARY KEY.", "CREATE TABLE sedi (nome TEXT, id INTEGER PRIMARY KEY)"),
        .init("CREATE TABLE sedi (PRIMARY KEY (id) INTEGER, nome TEXT)", "poi la regola: id INTEGER PRIMARY KEY.", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT)"),
        .init("CREATE TABLE sedi (id INTEGER, NOT NULL nome TEXT)", "poi la regola: nome TEXT NOT NULL.", "CREATE TABLE sedi (id INTEGER, nome TEXT NOT NULL)"),
        .init("CREATE TABLE sedi (id INTEGER, FOREIGN KEY cliente_id INTEGER REFERENCES clienti(id))", "poi la regola: cliente_id INTEGER REFERENCES clienti(id).",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER REFERENCES clienti(id))"),
        // Le parentesi di una regola, da sola o accanto alla colonna.
        .init("CREATE TABLE sedi (id INTEGER, nome TEXT UNIQUE (nome))", "Accanto alla colonna basta UNIQUE: togli (nome).", "CREATE TABLE sedi (id INTEGER, nome TEXT UNIQUE)"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY (id), nome TEXT)", "Accanto alla colonna basta PRIMARY KEY: togli (id).", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT)"),
        .init("CREATE TABLE sedi (id INTEGER, nome TEXT UNIQUE (id, nome))", "Forse manca una virgola prima di UNIQUE", "CREATE TABLE sedi (id INTEGER, nome TEXT, UNIQUE (id, nome))"),
        .init("CREATE TABLE sedi (nome TEXT, INTEGER PRIMARY KEY (id))", "poi la regola: id INTEGER PRIMARY KEY.", "CREATE TABLE sedi (nome TEXT, id INTEGER PRIMARY KEY)"),
        .init("CREATE TABLE sedi (a INTEGER, b INTEGER, CHECK (a > 0), (b > 0))", "per esempio CHECK (b > 0)", "CREATE TABLE sedi (a INTEGER, b INTEGER, CHECK (a > 0), CHECK (b > 0))"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY AUTOINCREMENT nome TEXT)", "Forse manca una virgola prima di nome", "CREATE TABLE sedi (id INTEGER PRIMARY KEY AUTOINCREMENT, nome TEXT)"),
        .init("CREATE TABLE sedi (cliente_id INTEGER REFERENCES clienti(id) ON DELETE CASCADE nome TEXT)", "Forse manca una virgola prima di nome",
              "CREATE TABLE sedi (cliente_id INTEGER REFERENCES clienti(id) ON DELETE CASCADE, nome TEXT)"),
        .init("CREATE TABLE sedi (id INTEGER, nome TEXT, (id, nome) UNIQUE)", "per esempio UNIQUE (id, nome)", "CREATE TABLE sedi (id INTEGER, nome TEXT, UNIQUE (id, nome))"),
        .init("CREATE TABLE sedi ((id INTEGER, nome TEXT)", "Prima delle colonne va una parentesi sola: togli questa.", "CREATE TABLE sedi (id INTEGER, nome TEXT)"),
        .init("CREATE TABLE preferiti (a INTEGER, b INTEGER, PRIMARY KEY (a b))", "Forse manca una virgola prima di b", "CREATE TABLE preferiti (a INTEGER, b INTEGER, PRIMARY KEY (a, b))"),
        .init("CREATE TABLE preferiti (a INTEGER, b INTEGER, PRIMARY KEY (a), b)", "vanno tutte fra le stesse parentesi: PRIMARY KEY (a, b).", "CREATE TABLE preferiti (a INTEGER, b INTEGER, PRIMARY KEY (a, b))"),
        .init("CREATE TABLE preferiti (a INTEGER, b INTEGER, UNIQUE (a), (b))", "vanno tutte fra le stesse parentesi: UNIQUE (a, b).", "CREATE TABLE preferiti (a INTEGER, b INTEGER, UNIQUE (a, b))"),
        .init("CREATE TABLE sedi (id INTEGER, PRIMARY KEY (id, nome TEXT)", "una parentesi chiusa prima di questa colonna", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT)"),
        // Il nome della regola scritto male: dopo le colonne SQLite lo legge come una colonna.
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FORIGN KEY (cliente_id) REFERENCES clienti(id))", "Forse volevi scrivere FOREIGN, non FORIGN",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, nome TEXT, PRIMARY KEY (id), UNIQE (nome))", "Forse volevi scrivere UNIQUE, non UNIQE", "CREATE TABLE sedi (id INTEGER, nome TEXT, PRIMARY KEY (id), UNIQUE (nome))"),
        .init("CREATE TABLE sedi (id INTEGER, COSTRAINT chiave PRIMARY KEY (id))", "Forse volevi scrivere CONSTRAINT, non COSTRAINT", "CREATE TABLE sedi (id INTEGER, CONSTRAINT chiave PRIMARY KEY (id))"),
        // Gli errori dentro FOREIGN KEY non riguardano l'ordine delle colonne.
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti id)", "va fra parentesi: clienti(id)",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti.id)", "va fra parentesi: clienti(id)",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id) ON DELETE SET NUL)", "Forse volevi scrivere NULL, non NUL",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id) ON DELETE SET NULL)"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, CONSTRAINT legame FOREIGN KEY (cliente_id) clienti(id))", "Prima di clienti manca REFERENCES",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, CONSTRAINT legame FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCE clienti(id))", "Forse volevi scrivere REFERENCES, non REFERENCE",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id))", "Dopo FOREIGN KEY (cliente_id) va REFERENCES",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER REFERENCES clienti nota TEXT)", "Forse manca una virgola prima di nota", "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER REFERENCES clienti, nota TEXT)"),
        .init("CREATE TABLE sedi (id INTEGER, UNIQUE (nomi), nome TEXT)", "Forse cercavi nome", "CREATE TABLE sedi (id INTEGER, nome TEXT, UNIQUE (nome))"),
        // UPDATE e DELETE non hanno JOIN.
        .init("DELETE FROM righe WHERE ordini.stato = 'annullato'", "non legge la tabella ordini. DELETE cambia una tabella sola: per scegliere le righe in base a un’altra usa WHERE con una query fra parentesi",
              "DELETE FROM righe WHERE ordine_id IN (SELECT id FROM ordini WHERE stato = 'annullato')"),
        .init("DELETE FROM righe WHERE stato = 'annullato'", "esiste in ordini, che questa parte della query non legge. DELETE cambia una tabella sola",
              "DELETE FROM righe WHERE ordine_id IN (SELECT id FROM ordini WHERE stato = 'annullato')"),
        // La colonna da cambiare è di un'altra tabella: a destra di = si legge un valore, a sinistra no.
        .init("UPDATE clienti SET stato = 'pagato' WHERE id = 1", "stato non è una colonna di clienti, ma di ordini. UPDATE cambia soltanto la tabella che nomina: scrivi UPDATE ordini SET stato = 'pagato'.",
              "UPDATE ordini SET stato = 'pagato' WHERE id = 1"),
        .init("UPDATE ordini SET stato = 'aperto', nome = UPPER(stato) WHERE id = 1", "ma di clienti e prodotti. UPDATE cambia soltanto la tabella che nomina: scrivi UPDATE clienti SET nome = …",
              "UPDATE clienti SET nome = UPPER(nome) WHERE id = 1"),
        .init("UPDATE righe SET unitario = prodotti.prezzo WHERE ordine_id = 1", "UPDATE cambia una tabella sola: per leggere un valore da un’altra scrivi una query fra parentesi",
              "UPDATE righe SET unitario = (SELECT prezzo FROM prodotti WHERE id = prodotto_id) WHERE ordine_id = 1"),
        .init("DELETE FROM righe WHERE ordine_id IN (SELECT id FROM ordini WHERE clienti.id = 3)", "non legge la tabella clienti. Collegala con JOIN",
              "DELETE FROM righe WHERE ordine_id IN (SELECT ordini.id FROM ordini JOIN clienti ON clienti.id = cliente_id WHERE clienti.id = 3)"),
        .init("CREATE VIEW care AS SELECT nome FROM prodotti; DROP TABLE care", "scrivi DROP VIEW care", "CREATE VIEW care AS SELECT nome FROM prodotti; DROP VIEW care"),
        .init("CREATE TABLE sedi (id INTEGER); DROP VIEW sedi", "scrivi DROP TABLE sedi", "CREATE TABLE sedi (id INTEGER); DROP TABLE sedi"),
        .init("CREATE VIEW care AS SELECT nome FROM prodotti; CREATE INDEX i ON care (nome)", "Crea l’indice sulla tabella da cui li legge", "CREATE INDEX i ON prodotti (nome)"),
        .init("CREATE VIEW care AS SELECT nome FROM prodotti; ALTER TABLE care ADD COLUMN x TEXT", "eliminala con DROP VIEW e creala di nuovo",
              "CREATE VIEW care AS SELECT nome FROM prodotti; DROP VIEW care; CREATE VIEW care AS SELECT nome, prezzo FROM prodotti"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY, codice TEXT PRIMARY KEY)", "una sola PRIMARY KEY", "CREATE TABLE sedi (id INTEGER, codice TEXT, PRIMARY KEY (id, codice))"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente) REFERENCES clienti(id))", "FOREIGN KEY nomina la colonna cliente",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER FOREIGN KEY REFERENCES clienti(id))", "basta REFERENCES, senza FOREIGN KEY",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) clienti(id))", "Prima di clienti manca REFERENCES",
              "CREATE TABLE sedi (id INTEGER, cliente_id INTEGER, FOREIGN KEY (cliente_id) REFERENCES clienti(id))"),
        .init("CREATE TABLE sedi (id INTEGER, stato TEXT DEFAULT)", "Dopo DEFAULT manca il valore", "CREATE TABLE sedi (id INTEGER, stato TEXT DEFAULT 'aperta')"),
        .init("CREATE VIEW care AS (SELECT nome FROM prodotti)", "Dopo AS la query si scrive senza parentesi", "CREATE VIEW care AS SELECT nome FROM prodotti"),
        .init("DROP righe", "Dopo DROP va TABLE, VIEW oppure INDEX", "DROP TABLE righe"),
    ]

    static let calcoli: [Rimedio] = [
        // «CASE citta WHEN …» confronta con un valore: le condizioni vogliono CASE da solo.
        .init("SELECT CASE citta WHEN 'Roma' oppure 'Milano' THEN 'grande' ELSE 'altra' END FROM clienti", "Scrivi WHEN 'Roma' THEN 'grande' WHEN 'Milano' THEN 'grande'.",
              "SELECT CASE citta WHEN 'Roma' THEN 'grande' WHEN 'Milano' THEN 'grande' ELSE 'altra' END FROM clienti"),
        .init("SELECT CASE scorte WHEN 1, 2 THEN prezzo * 2 ELSE prezzo END FROM prodotti", "Con CASE scorte ogni WHEN vuole un valore solo. Scrivi un WHEN per ogni valore",
              "SELECT CASE scorte WHEN 1 THEN prezzo * 2 WHEN 2 THEN prezzo * 2 ELSE prezzo END FROM prodotti"),
        .init("SELECT CASE p.prezzo WHEN < 300 THEN 'A' ELSE 'B' END FROM prodotti p", "Per un confronto togli p.prezzo dopo CASE e scrivilo dopo ogni WHEN: CASE WHEN p.prezzo < 300.",
              "SELECT CASE WHEN p.prezzo < 300 THEN 'A' ELSE 'B' END FROM prodotti p"),
        .init("SELECT CASE email WHEN IS NULL THEN 'manca' ELSE 'c''è' END FROM clienti", "CASE WHEN email IS NULL.", "SELECT CASE WHEN email IS NULL THEN 'manca' ELSE 'c''è' END FROM clienti"),
        .init("SELECT SUM() FROM prodotti", "Fra le parentesi di SUM manca il valore", "SELECT SUM(prezzo) FROM prodotti"),
        .init("SELECT SUM(*) FROM prodotti", "l’asterisco si usa soltanto con COUNT", "SELECT COUNT(*) FROM prodotti"),
        .init("SELECT COUNT(nome, citta) FROM clienti", "COUNT vuole una colonna sola", "SELECT COUNT(nome) FROM clienti"),
        .init("SELECT COUNT(citta DISTINCT) FROM clienti", "subito dopo la parentesi: COUNT(DISTINCT citta)", "SELECT COUNT(DISTINCT citta) FROM clienti"),
        .init("SELECT COUNT(c.citta) DISTINCT FROM clienti c", "COUNT(DISTINCT c.citta)", "SELECT COUNT(DISTINCT c.citta) FROM clienti c"),
        .init("SELECT COUNT(citta, DISTINCT) FROM clienti", "COUNT(DISTINCT citta)", "SELECT COUNT(DISTINCT citta) FROM clienti"),
        .init("SELECT COUNT DISTINCT citta FROM clienti", "vuole le parentesi: COUNT(DISTINCT citta)", "SELECT COUNT(DISTINCT citta) FROM clienti"),
        .init("SELECT DISTINCT nome, DISTINCT citta FROM clienti", "una volta sola, subito dopo SELECT", "SELECT DISTINCT nome, citta FROM clienti"),
        .init("SELECT nome, LAG(prezzo) FROM prodotti", "LAG(prezzo) OVER (ORDER BY id)", "SELECT nome, LAG(prezzo) OVER (ORDER BY id) FROM prodotti"),
        .init("SELECT nome, LEAD(p.prezzo, 2) AS dopo FROM prodotti p", "LEAD(p.prezzo, 2) OVER (ORDER BY id)", "SELECT nome, LEAD(p.prezzo, 2) OVER (ORDER BY id) AS dopo FROM prodotti p"),
        .init("SELECT nome, NTILE(4) FROM prodotti", "NTILE(4) OVER (ORDER BY id)", "SELECT nome, NTILE(4) OVER (ORDER BY id) FROM prodotti"),
        .init("SELECT nome, ROW_NUMBER() AS n, RANK() OVER (ORDER BY id) FROM clienti", "ROW_NUMBER() OVER (ORDER BY id)", "SELECT nome, ROW_NUMBER() OVER (ORDER BY id) AS n, RANK() OVER (ORDER BY id) FROM clienti"),
        .init("SELECT COUNT(DISTINCT *) FROM clienti", "vuole il nome di una colonna, non l’asterisco", "SELECT COUNT(DISTINCT citta) FROM clienti"),
        .init("SELECT DISTINCT(*) FROM clienti", "SELECT DISTINCT *", "SELECT DISTINCT * FROM clienti"),
        .init("SELECT COALESCE(email) FROM clienti", "separati da una virgola", "SELECT COALESCE(email, '') FROM clienti"),
        .init("SELECT ROUND(AVG(prezzo, 2)) FROM prodotti", "ROUND(AVG(…), 2)", "SELECT ROUND(AVG(prezzo), 2) FROM prodotti"),
        .init("SELECT CAST(prezzo, REAL) FROM prodotti", "CAST(prezzo AS REAL)", "SELECT CAST(prezzo AS REAL) FROM prodotti"),
        .init("SELECT nome, CASE WHEN scorte = 0 THEN 'finito', ELSE 'ok' END FROM prodotti", "senza virgole", "SELECT nome, CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti"),
        .init("SELECT nome, ROW_NUMBER() OVER (GROUP BY categoria) FROM prodotti", "PARTITION BY, non con GROUP BY", "SELECT nome, ROW_NUMBER() OVER (PARTITION BY categoria) FROM prodotti"),
        .init("SELECT nome, ROW_NUMBER() OVER prezzo FROM prodotti", "Dopo OVER servono le parentesi", "SELECT nome, ROW_NUMBER() OVER (ORDER BY prezzo) FROM prodotti"),
        .init("SELECT nome, ROW_NUMBER(prezzo) OVER (ORDER BY prezzo) FROM prodotti", "parentesi vuote: ROW_NUMBER()", "SELECT nome, ROW_NUMBER() OVER (ORDER BY prezzo) FROM prodotti"),
        .init("SELECT nome, RANK() OVER (ORDER BY prezzo) AS p FROM prodotti HAVING p = 1", "mettila in una CTE e usa WHERE",
              "WITH t AS (SELECT nome, RANK() OVER (ORDER BY prezzo) AS p FROM prodotti) SELECT nome FROM t WHERE p = 1"),
    ]

    static let queryENomi: [Rimedio] = [
        .init("WITH media AS (SELECT AVG(prezzo) AS m FROM prodotti) SELECT nome FROM prodotti WHERE prezzo > media", "media è una CTE, non una colonna. Per usarla scrivi (SELECT m FROM media).",
              "WITH media AS (SELECT AVG(prezzo) AS m FROM prodotti) SELECT nome FROM prodotti WHERE prezzo > (SELECT m FROM media)"),
        .init("WITH tot AS (SELECT SUM(scorte) FROM prodotti) SELECT nome, scorte * 100.0 / tot FROM prodotti", "Per usarla scrivi (SELECT * FROM tot).",
              "WITH tot AS (SELECT SUM(scorte) FROM prodotti) SELECT nome, scorte * 100.0 / (SELECT * FROM tot) FROM prodotti"),
        .init("WITH soglia AS (SELECT 100 AS valore) SELECT nome FROM prodotti WHERE prezzo > soglia", "Per usarla scrivi (SELECT valore FROM soglia).",
              "WITH soglia AS (SELECT 100 AS valore) SELECT nome FROM prodotti WHERE prezzo > (SELECT valore FROM soglia)"),
        .init("WITH medie AS (SELECT categoria, AVG(prezzo) AS m FROM prodotti GROUP BY categoria) SELECT p.nome FROM prodotti p WHERE prezzo > medie", "Per usarla collega medie con JOIN",
              "WITH medie AS (SELECT categoria, AVG(prezzo) AS m FROM prodotti GROUP BY categoria) SELECT p.nome FROM prodotti p JOIN medie ON medie.categoria = p.categoria WHERE prezzo > m"),
        .init("WITH tot AS (SELECT SUM(scorte) AS s FROM prodotti) SELECT tot FROM tot", "Scrivi il nome di una sua colonna, per esempio s.", "WITH tot AS (SELECT SUM(scorte) AS s FROM prodotti) SELECT s FROM tot"),
        .init("SELECT nome FROM SELECT nome FROM clienti", "Una query dentro un’altra va scritta fra parentesi", "SELECT nome FROM (SELECT nome FROM clienti)"),
        .init("WITH a AS (SELECT 1 AS x) WITH b AS (SELECT 2 AS y) SELECT x, y FROM a, b", "WITH si scrive una volta sola", "WITH a AS (SELECT 1 AS x), b AS (SELECT 2 AS y) SELECT x, y FROM a, b"),
        .init("WITH WITH a AS (SELECT 1 AS x) SELECT x FROM a", "WITH è scritto due volte", "WITH a AS (SELECT 1 AS x) SELECT x FROM a"),
        .init("WITH a = (SELECT 1 AS x) SELECT x FROM a", "Dopo a va AS, non =", "WITH a AS (SELECT 1 AS x) SELECT x FROM a"),
        .init("WITH a AS (SELECT 1 AS x) FROM a", "la query comincia con SELECT", "WITH a AS (SELECT 1 AS x) SELECT x FROM a"),
        .init("WITH a AS (SELECT COUNT(*) FROM clienti) SELECT n FROM a", "a non mostra una colonna chiamata n", "WITH a AS (SELECT COUNT(*) AS n FROM clienti) SELECT n FROM a"),
        .init("WITH a AS (SELECT nome FROM clienti) SELECT citta FROM a", "a non mostra una colonna chiamata citta. Aggiungila", "WITH a AS (SELECT nome, citta FROM clienti) SELECT citta FROM a"),
        .init("WITH a AS (SELECT nome FROM clienti) SELECT nme FROM a", "a non mostra una colonna chiamata nme. Forse cercavi nome", "WITH a AS (SELECT nome FROM clienti) SELECT nome FROM a"),
        .init("WITH a(x, y) AS (SELECT 1) SELECT x FROM a", "elencate 2 colonne, ma la sua query ne mostra 1", "WITH a(x) AS (SELECT 1) SELECT x FROM a"),
        .init("SELECT nome FROM clienti UNION (SELECT nome FROM prodotti)", "Dopo UNION la query si scrive senza parentesi", "SELECT nome FROM clienti UNION SELECT nome FROM prodotti"),
        .init("SELECT nome FROM clienti OFFSET 2", "OFFSET si scrive dopo LIMIT", "SELECT nome FROM clienti LIMIT 5 OFFSET 2"),
        .init("SELECT nome FROM clienti LIMIT tre", "vogliono un numero, non tre", "SELECT nome FROM clienti LIMIT 3"),
        .init("SELECT nome FROM prodotti ORDER BY prezzo ASC DESC", "non tutti e due", "SELECT nome FROM prodotti ORDER BY prezzo DESC"),
        .init("SELECT nome FROM prodotti ORDER BY prezzo, DESC", "senza virgola in mezzo", "SELECT nome FROM prodotti ORDER BY prezzo DESC"),
        .init("SELECT nome FROM prodotti ORDER BY DESC", "Prima di DESC manca la colonna", "SELECT nome FROM prodotti ORDER BY prezzo DESC"),
        .init("SELECT nome FROM clienti JOIN ordini USING id", "fra parentesi: USING (id)", "SELECT nome FROM clienti JOIN ordini USING (id)"),
        .init("SELECT c.nome FROM clienti c OUTER JOIN ordini o ON o.cliente_id = c.id", "OUTER JOIN non esiste", "SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id"),
        .init("SELECT nome -- commento FROM prodotti", "FROM è dentro un commento", "SELECT nome -- commento\nFROM prodotti"),
        .init("SELECT nome; prezzo FROM prodotti", "fra due colonne va una virgola", "SELECT nome, prezzo FROM prodotti"),
        .init("SELECT nome, prezzo AS prezzo medio FROM prodotti", "scrivi prezzo_medio", "SELECT nome, prezzo AS prezzo_medio FROM prodotti"),
        .init("SELECT nome, prezzo AS prezzo-medio FROM prodotti", "scrivi prezzo_medio", "SELECT nome, prezzo AS prezzo_medio FROM prodotti"),
        .init("SELECT nome, prezzo AS 1prezzo FROM prodotti", "non può cominciare con una cifra", "SELECT nome, prezzo AS prezzo1 FROM prodotti"),
        .init("WITH a(x) AS (SELECT 1, 2) SELECT x FROM a", "è elencata 1 colonna, ma la sua query ne mostra 2", "WITH a(x, y) AS (SELECT 1, 2) SELECT x FROM a"),
        .init("SELECT tutto FROM clienti", "scrivi l’asterisco: SELECT *", "SELECT * FROM clienti"),
        .init("SELECT nome FROM clienti WHERE citta = \"Roma'", "usa gli apici: 'Roma'", "SELECT nome FROM clienti WHERE citta = 'Roma'"),
        .init("SELECT nome FROM clienti WHERE citta = \"Roma AND email IS NULL", "usa gli apici: 'Roma'", "SELECT nome FROM clienti WHERE citta = 'Roma' AND email IS NULL"),
        .init("SELECT prodotti* FROM prodotti", "manca il punto: prodotti.*", "SELECT prodotti.* FROM prodotti"),
    ]

    /// Virgole, congiunzioni e punti e virgola messi al posto di altro.
    static let elenchi: [Rimedio] = [
        .init("SELECT nome FROM clienti ORDER BY citta e nome", "si separano con la virgola, non con e", "SELECT nome FROM clienti ORDER BY citta, nome"),
        .init("SELECT nome e citta FROM clienti", "si separano con la virgola, non con e", "SELECT nome, citta FROM clienti"),
        .init("SELECT nome, e citta FROM clienti", "Dopo la virgola non va e", "SELECT nome, citta FROM clienti"),
        .init("SELECT nome FROM clienti WHERE citta IN ('Bari' o 'Torino')", "si separano con la virgola, non con o", "SELECT nome FROM clienti WHERE citta IN ('Bari', 'Torino')"),
        .init("SELECT nome FROM clienti WHERE citta IN ('Bari', AND 'Torino')", "Dopo la virgola non va AND", "SELECT nome FROM clienti WHERE citta IN ('Bari', 'Torino')"),
        .init("SELECT nome FROM prodotti ORDER BY prezzo DESC THEN nome", "si separano con la virgola, non con THEN", "SELECT nome FROM prodotti ORDER BY prezzo DESC, nome"),
        .init("INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada' e 'Bari')", "si separano con la virgola, non con e", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("SELECT nome FROM prodotti ORDER BY nome, ORDER BY prezzo", "ORDER BY si scrive una volta sola: dopo la virgola va subito la colonna", "SELECT nome FROM prodotti ORDER BY nome, prezzo"),
        .init("SELECT categoria FROM prodotti GROUP BY categoria, GROUP BY nome", "GROUP BY si scrive una volta sola", "SELECT categoria FROM prodotti GROUP BY categoria, nome"),
        .init("SELECT nome, SELECT prezzo FROM prodotti", "SELECT si scrive una volta sola", "SELECT nome, prezzo FROM prodotti"),
        .init("SELECT nome, SELECT COUNT(*) FROM righe FROM prodotti", "va scritta fra parentesi", "SELECT nome, (SELECT COUNT(*) FROM righe) FROM prodotti"),
        .init("SELECT c.nome FROM clienti c, FROM ordini o", "FROM si scrive una volta sola", "SELECT c.nome FROM clienti c JOIN ordini o ON o.cliente_id = c.id"),
        .init("SELECT nome, AS cliente FROM clienti", "davanti ad AS non va la virgola", "SELECT nome AS cliente FROM clienti"),
        .init("SELECT nome FROM clienti WHERE citta = 'Roma', ORDER BY nome", "La virgola prima di ORDER BY è di troppo", "SELECT nome FROM clienti WHERE citta = 'Roma' ORDER BY nome"),
        .init("SELECT nome FROM clienti WHERE citta = 'Roma', AND nome = 'Ada'", "La virgola prima di AND è di troppo", "SELECT nome FROM clienti WHERE citta = 'Roma' AND nome = 'Ada'"),
        .init("SELECT nome FROM clienti WHERE citta = 'Roma', id > 2", "Fra due condizioni scrivi AND oppure OR", "SELECT nome FROM clienti WHERE citta = 'Roma' AND id > 2"),
        .init("SELECT nome FROM clienti WHERE id IN (SELECT cliente_id FROM ordini WHERE id > 1, stato = 'pagato')", "Fra due condizioni scrivi AND oppure OR",
              "SELECT nome FROM clienti WHERE id IN (SELECT cliente_id FROM ordini WHERE id > 1 AND stato = 'pagato')"),
        .init("SELECT SUM(CASE WHEN scorte = 0, prezzo > 1 THEN 1 ELSE 0 END) FROM prodotti", "Fra due condizioni scrivi AND oppure OR", "SELECT SUM(CASE WHEN scorte = 0 AND prezzo > 1 THEN 1 ELSE 0 END) FROM prodotti"),
        .init("SELECT CASE WHEN scorte = 0, THEN 'finito' END FROM prodotti", "senza virgole", "SELECT CASE WHEN scorte = 0 THEN 'finito' END FROM prodotti"),
        .init("SELECT CASE WHEN scorte, = 0 THEN 'finito' END FROM prodotti", "La virgola prima di = è di troppo", "SELECT CASE WHEN scorte = 0 THEN 'finito' END FROM prodotti"),
        .init("SELECT CASE WHEN scorte = 0 THEN 'finito', 'ok' END FROM prodotti", "va un altro WHEN, ELSE oppure END", "SELECT CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti"),
        .init("SELECT CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok', 'poco' END FROM prodotti", "Dopo ELSE va un valore solo", "SELECT CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti"),
        .init("SELECT CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok', nome FROM prodotti", "Manca END", "SELECT CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END, nome FROM prodotti"),
        .init("SELECT nome FROM prodotti WHERE prezzo = 1, 2", "usa IN e un elenco", "SELECT nome FROM prodotti WHERE prezzo IN (1, 2)"),
        .init("SELECT nome FROM prodotti WHERE prezzo = 1,2", "il punto: 1.2. Per confrontare con più valori usa IN", "SELECT nome FROM prodotti WHERE prezzo = 1.2"),
        .init("UPDATE prodotti SET prezzo = prezzo * 1,1 WHERE id = 1", "con il punto: 1.1.", "UPDATE prodotti SET prezzo = prezzo * 1.1 WHERE id = 1"),
        .init("INSERT INTO prodotti (id, nome, categoria, prezzo, scorte) VALUES (91, 'Colla', 'Ufficio', 10,5, 3)", "con il punto: 10.5", "INSERT INTO prodotti (id, nome, categoria, prezzo, scorte) VALUES (91, 'Colla', 'Ufficio', 10.5, 3)"),
        // Un valore dimenticato o di troppo non è un decimale scritto con la virgola.
        .init("INSERT INTO righe VALUES (1,4,2)", "un valore per ciascuna, nello stesso ordine.", "INSERT INTO righe VALUES (1,4,2,100)"),
        .init("INSERT INTO interventi (ticket_id,minuti) VALUES (1,4,25)", "un valore per ciascuna, nello stesso ordine.", "INSERT INTO interventi (ticket_id,minuti) VALUES (1,25)", archivio: "assistenza"),
        .init("INSERT INTO clienti (id, nome, citta, email) VALUES (91, 'Ada', 'Bari', IS NULL)", "soltanto NULL, senza IS", "INSERT INTO clienti (id, nome, citta, email) VALUES (91, 'Ada', 'Bari', NULL)"),
        .init("SELECT nome FROM clienti WHERE id = (SELECT MAX(id) FROM clienti;)", "Prima di una parentesi chiusa non va il punto e virgola", "SELECT nome FROM clienti WHERE id = (SELECT MAX(id) FROM clienti)"),
        .init("SELECT COALESCE(email; NULL) FROM clienti", "il punto e virgola prima di NULL", "SELECT COALESCE(email, NULL) FROM clienti"),
        .init("INSERT INTO clienti (id, nome, citta); VALUES (91, 'Ada', 'Bari')", "Il punto e virgola prima di VALUES ha già chiuso", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("SELECT CASE WHEN scorte = 0 THEN 'finito'; ELSE 'ok' END FROM prodotti", "Il punto e virgola prima di ELSE ha già chiuso", "SELECT CASE WHEN scorte = 0 THEN 'finito' ELSE 'ok' END FROM prodotti"),
    ]

    /// Date scritte a parole o senza apici.
    static let date: [Rimedio] = [
        .init("SELECT id FROM ordini WHERE data >= 1 febbraio 2026", "anno, mese e giorno: '2026-02-01'", "SELECT id FROM ordini WHERE data >= '2026-02-01'"),
        .init("SELECT id FROM ordini WHERE data >= marzo 2026 AND stato = 'pagato'", "'2026-03-01'", "SELECT id FROM ordini WHERE data >= '2026-03-01' AND stato = 'pagato'"),
        .init("SELECT date(scadenza, +7 days) FROM prestiti", "fra apici singoli: '+7 days'", "SELECT date(scadenza, '+7 days') FROM prestiti", archivio: "biblioteca"),
        .init("SELECT date(scadenza, -1 mese) FROM prestiti", "fra apici singoli: '-1 months'", "SELECT date(scadenza, '-1 months') FROM prestiti", archivio: "biblioteca"),
        .init("SELECT id FROM prestiti p WHERE p.scadenza + 7 days < '2026-03-10'", "date(p.scadenza, '+7 days')", "SELECT id FROM prestiti p WHERE date(p.scadenza, '+7 days') < '2026-03-10'", archivio: "biblioteca"),
        .init("SELECT data + INTERVAL 1 YEAR FROM ordini", "date(data, '+1 years')", "SELECT date(data, '+1 years') FROM ordini"),
        .init("SELECT DATE_SUB('2026-03-10', INTERVAL 7 DAY)", "date('2026-03-10', '-7 days')", "SELECT date('2026-03-10', '-7 days')"),
        .init("SELECT data + INTERVAL '7 days' FROM ordini", "date(data, '+7 days')", "SELECT date(data, '+7 days') FROM ordini"),
    ]

    /// Una parola giusta nel posto di un'altra.
    static let paroleScambiate: [Rimedio] = [
        .init("SELECT nome FROM clienti WHEN citta = 'Roma'", "comincia con WHERE, non con WHEN", "SELECT nome FROM clienti WHERE citta = 'Roma'"),
        .init("SELECT nome FROM clienti AND citta = 'Roma'", "comincia con WHERE, non con AND", "SELECT nome FROM clienti WHERE citta = 'Roma'"),
        .init("UPDATE prodotti SET prezzo = 5 WHEN scorte = 0", "comincia con WHERE, non con WHEN", "UPDATE prodotti SET prezzo = 5 WHERE scorte = 0"),
        .init("SELECT c.nome FROM clienti c JOIN ordini o WHEN o.cliente_id = c.id", "comincia con ON, non con WHEN", "SELECT c.nome FROM clienti c JOIN ordini o ON o.cliente_id = c.id"),
        .init("SELECT categoria FROM prodotti GROUP BY categoria WHEN COUNT(*) > 1", "comincia con HAVING, non con WHEN", "SELECT categoria FROM prodotti GROUP BY categoria HAVING COUNT(*) > 1"),
        .init("SELECT nome FROM prodotti WHERE scorte = 0 WHEN prezzo > 5", "scrivi AND oppure OR, non WHEN", "SELECT nome FROM prodotti WHERE scorte = 0 AND prezzo > 5"),
        .init("SELECT nome WHEN scorte = 0 THEN 'finito' END FROM prodotti", "Prima di WHEN manca CASE", "SELECT nome, CASE WHEN scorte = 0 THEN 'finito' END FROM prodotti"),
        .init("SELECT nome FROM prodotti WHERE nome LIKE %'pen'%", "LIKE '%pen%'", "SELECT nome FROM prodotti WHERE nome LIKE '%pen%'"),
        .init("SELECT nome FROM prodotti WHERE nome LIKE (Pen%)", "LIKE 'Pen%'", "SELECT nome FROM prodotti WHERE nome LIKE 'Pen%'"),
        .init("SELECT nome FROM prodotti WHERE nome LIKE 'Pen'%", "LIKE 'Pen%'", "SELECT nome FROM prodotti WHERE nome LIKE 'Pen%'"),
        .init("SELECT nome FROM prodotti WHERE nome LIKE '%'pen'%' AND prezzo > 1", "LIKE '%pen%'", "SELECT nome FROM prodotti WHERE nome LIKE '%pen%' AND prezzo > 1"),
        // «on» è anche una parola di SQL.
        .init("SELECT titolo FROM libri WHERE titolo LIKE % on % ORDER BY id", "LIKE '%on%'", "SELECT titolo FROM libri WHERE titolo LIKE '%on%' ORDER BY id", archivio: "biblioteca"),
        .init("SELECT nome FROM prodotti WHERE nome LIKE %penna rossa%", "LIKE '%penna rossa%'", "SELECT nome FROM prodotti WHERE nome LIKE '%penna rossa%'"),
        .init("SELECT nome FROM prodotti WHERE nome LIKE Pen% scorte > 1", "LIKE 'Pen%'", "SELECT nome FROM prodotti WHERE nome LIKE 'Pen%' AND scorte > 1"),
        .init("SELECT nome FROM clienti EXPECT SELECT nome FROM prodotti", "scrivere EXCEPT, non EXPECT", "SELECT nome FROM clienti EXCEPT SELECT nome FROM prodotti"),
        .init("SELECT nome FROM clienti UNION ALLL SELECT nome FROM prodotti", "scrivere ALL, non ALLL", "SELECT nome FROM clienti UNION ALL SELECT nome FROM prodotti"),
        .init("SELECT nome FROM clienti SELECT nome FROM prodotti", "UNION, UNION ALL oppure EXCEPT", "SELECT nome FROM clienti UNION SELECT nome FROM prodotti"),
        .init("SELECT nome FROM clienti AND SELECT nome FROM prodotti", "UNION, UNION ALL oppure EXCEPT", "SELECT nome FROM clienti UNION ALL SELECT nome FROM prodotti"),
        .init("UPDATE clienti SET email IS NULL WHERE id = 1", "scrivi email = NULL", "UPDATE clienti SET email = NULL WHERE id = 1"),
        .init("UPDATE clienti SET email IS 'ada@example.org' WHERE id = 1", "email = 'ada@example.org'", "UPDATE clienti SET email = 'ada@example.org' WHERE id = 1"),
        .init("UPDATE clienti SET nome = 'Ada', email = IS NULL WHERE id = 1", "scrivi email = NULL", "UPDATE clienti SET nome = 'Ada', email = NULL WHERE id = 1"),
        .init("DELETE FROM righe ordini WHERE ordine_id = 1", "una tabella sola: togli ordini", "DELETE FROM righe WHERE ordine_id = 1"),
        .init("INSERT INTO clienti c (id, nome, citta) VALUES (91, 'Ada', 'Bari')", "basta il nome della tabella: togli c", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("INSERT INTO clienti (id, nome, citta) VALUES (id = 91, 'Ada', 'Bari')", "soltanto i valori, nell’ordine delle colonne: togli id =", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Ada', 'Bari')"),
        .init("CREATE TABLE prove (id INTEGER, esito TEXT CHECK (esito IN (ok, ko)))", "Se è un testo, scrivilo fra apici singoli: 'ok'", "CREATE TABLE prove (id INTEGER, esito TEXT CHECK (esito IN ('ok', 'ko')))"),
        .init("BEGIN; UPDATE prodotti SET scorte = 1 WHERE id = 1; ROLLBACK; COMMIT", "L’ha già chiusa ROLLBACK: togli COMMIT", "BEGIN; UPDATE prodotti SET scorte = 1 WHERE id = 1; ROLLBACK"),
        .init("UPDATE prodotti SET scorte = 1 WHERE id = 1; COMMIT", "Scrivi BEGIN prima delle modifiche", "BEGIN; UPDATE prodotti SET scorte = 1 WHERE id = 1; COMMIT"),
    ]

    /// Nomi dati con AS usati dove non valgono, tabelle e colonne scambiate, viste con un errore dentro.
    static let nomiFuoriPosto: [Rimedio] = [
        .init("SELECT prezzo * scorte AS cent, cent / 100.0 FROM prodotti", "cent è un nome dato con AS in questa stessa query: qui SQLite non lo conosce ancora", "SELECT prezzo * scorte AS cent, prezzo * scorte / 100.0 FROM prodotti"),
        .init("SELECT p.prezzo * 2 AS doppio, p.doppio FROM prodotti p", "doppio è un nome dato con AS in questa stessa query", "SELECT p.prezzo * 2 AS doppio, p.prezzo * 2 FROM prodotti p"),
        .init("WITH t AS (SELECT categoria, COUNT(*) AS n FROM prodotti GROUP BY categoria) SELECT nome, n FROM prodotti", "n è una colonna di t, che questa parte della query non legge",
              "WITH t AS (SELECT categoria, COUNT(*) AS n FROM prodotti GROUP BY categoria) SELECT nome, n FROM prodotti p JOIN t ON t.categoria = p.categoria"),
        .init("WITH t AS (SELECT categoria, COUNT(*) AS n FROM prodotti GROUP BY categoria) SELECT MAX(n)", "Dopo le colonne scrivi FROM t.",
              "WITH t AS (SELECT categoria, COUNT(*) AS n FROM prodotti GROUP BY categoria) SELECT MAX(n) FROM t"),
        .init("SELECT c.nome FROM clienti c JOIN (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id) t ON t.cliente_id = c.id WHERE c.n > 1", "n è una colonna di t",
              "SELECT c.nome FROM clienti c JOIN (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id) t ON t.cliente_id = c.id WHERE t.n > 1"),
        .init("SELECT nome AS n FROM clienti UNION SELECT n FROM prodotti", "n è un nome dato con AS in un’altra query", "SELECT nome AS n FROM clienti UNION SELECT nome FROM prodotti"),
        .init("SELECT nome, CASE WHEN prezzo > 100 THEN fascia = 'A' ELSE 'B' END AS fascia FROM prodotti", "Dopo THEN scrivi soltanto il risultato: THEN 'A'", "SELECT nome, CASE WHEN prezzo > 100 THEN 'A' ELSE 'B' END AS fascia FROM prodotti"),
        .init("SELECT nome.clienti FROM clienti", "dopo va la colonna: scrivi clienti.nome", "SELECT clienti.nome FROM clienti"),
        // La colonna compare anche da sola, ma non è il nome di una query.
        .init("SELECT nome.clienti FROM clienti ORDER BY nome", "dopo va la colonna: scrivi clienti.nome", "SELECT clienti.nome FROM clienti ORDER BY nome"),
        // Una CTE nominata ma non letta, letta con un altro nome, o senza quella colonna.
        .init("WITH medie AS (SELECT AVG(prezzo) AS media FROM prodotti) SELECT nome FROM prodotti WHERE prezzo > medie.media", "non legge medie, quindi non trova la sua colonna media. Per usarla scrivi (SELECT media FROM medie)",
              "WITH medie AS (SELECT AVG(prezzo) AS media FROM prodotti) SELECT nome FROM prodotti WHERE prezzo > (SELECT media FROM medie)"),
        .init("WITH medie AS (SELECT AVG(prezzo) AS media FROM prodotti) SELECT nome FROM prodotti WHERE prezzo > media", "media è una colonna di medie, che questa parte della query non legge. Per usarla scrivi (SELECT media FROM medie)",
              "WITH medie AS (SELECT AVG(prezzo) AS media FROM prodotti) SELECT nome FROM prodotti WHERE prezzo > (SELECT media FROM medie)"),
        .init("WITH tot AS (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id) SELECT nome, tot.n FROM clienti", "non legge tot, quindi non trova la sua colonna n. Per usarla collega tot con JOIN",
              "WITH tot AS (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id) SELECT nome, tot.n FROM clienti JOIN tot ON cliente_id = id"),
        .init("WITH tot AS (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id) SELECT nome, tot.n FROM clienti LEFT JOIN tot t ON cliente_id = id", "In questa query tot si chiama t: scrivi t.n",
              "WITH tot AS (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id) SELECT nome, t.n FROM clienti LEFT JOIN tot t ON cliente_id = id"),
        .init("WITH tot AS (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id) SELECT t.quanti FROM tot t", "t non mostra una colonna chiamata quanti. Aggiungila alla query che definisce tot",
              "WITH tot AS (SELECT cliente_id, COUNT(*) AS quanti FROM ordini GROUP BY cliente_id) SELECT t.quanti FROM tot t"),
        .init("WITH ultimo AS (SELECT MAX(id) AS u FROM clienti) DELETE FROM clienti WHERE id = ultimo.u AND id > 90", "Per usarla scrivi (SELECT u FROM ultimo)",
              "WITH ultimo AS (SELECT MAX(id) AS u FROM clienti) DELETE FROM clienti WHERE id = (SELECT u FROM ultimo) AND id > 90"),
        .init("SELECT nome.c FROM clienti c", "dopo va la colonna: scrivi c.nome", "SELECT c.nome FROM clienti c"),
        .init("DROP TABLE righe; SELECT * FROM righe", "la tabella righe non c’è più: è stata eliminata", "SELECT * FROM righe"),
        .init("CREATE VIEW v AS SELECT r.quantita FROM righe r; SELECT * FROM v", "nella query della vista v. La tabella righe non ha una colonna chiamata quantita", "CREATE VIEW v AS SELECT r.qta FROM righe r; SELECT * FROM v"),
        .init("CREATE VIEW v AS SELECT nome FROM clientti; SELECT nome FROM v", "nella query della vista v. Nell’archivio Negozio non c’è una tabella chiamata clientti. Forse cercavi clienti", "CREATE VIEW v AS SELECT nome FROM clienti; SELECT nome FROM v"),
        .init("CREATE VIEW a AS SELECT nome FROM clienti WHERE citta = Roma; CREATE VIEW b AS SELECT * FROM a; SELECT * FROM b", "nella query della vista a. Nessuna delle tabelle usate ha una colonna chiamata Roma. Se è un testo, scrivilo fra apici singoli: 'Roma'",
              "CREATE VIEW a AS SELECT nome FROM clienti WHERE citta = 'Roma'; CREATE VIEW b AS SELECT * FROM a; SELECT * FROM b"),
        // La vista è sbagliata, ma l'errore è un altro.
        .init("CREATE VIEW v AS SELECT cita FROM clienti; DROP TABLE v", "scrivi DROP VIEW v", "CREATE VIEW v AS SELECT cita FROM clienti; DROP VIEW v"),
        .init("CREATE VIEW incassi AS SELECT cita FROM clienti; SELECT SUM(prezzo) AS incassi FROM prodotto", "non c’è una tabella chiamata prodotto. Forse cercavi prodotti",
              "CREATE VIEW incassi AS SELECT cita FROM clienti; SELECT SUM(prezzo) AS incassi FROM prodotti"),
        .init("CREATE VIEW a AS SELECT nme FROM clienti; SELECT cognome FROM clienti", "Nessuna delle tabelle usate ha una colonna chiamata cognome", "CREATE VIEW a AS SELECT nme FROM clienti; SELECT nome FROM clienti"),
        .init("CREATE VIEW a AS SELECT * FROM b; CREATE VIEW b AS SELECT * FROM a; SELECT * FROM a", "legge la vista stessa", "CREATE VIEW b AS SELECT nome FROM clienti; CREATE VIEW a AS SELECT * FROM b; SELECT * FROM a"),
        .init("CREATE VIEW a(x, y) AS SELECT nome FROM clienti; SELECT * FROM a", "sono elencate 2 colonne, ma la sua query ne mostra 1", "CREATE VIEW a(x) AS SELECT nome FROM clienti; SELECT * FROM a"),
    ]

    @Test("Chi segue la spiegazione ottiene un comando che funziona",
          arguments: paroleMancanti + parentesi + operatori + ordine)
    func rimedio(_ caso: Rimedio) throws { try controlla(caso) }

    @Test("Anche chi viene da altri linguaggi trova il rimedio",
          arguments: altreUsanze + confronti + modifiche + calcoli + queryENomi)
    func rimedioInsolito(_ caso: Rimedio) throws { try controlla(caso) }

    @Test("La spiegazione distingue gli errori che si somigliano",
          arguments: elenchi + date + paroleScambiate + nomiFuoriPosto)
    func rimedioPreciso(_ caso: Rimedio) throws { try controlla(caso) }

    private func controlla(_ caso: Rimedio) throws {
        let s = try #require(try Rimedio.spiega(caso.sbagliato, caso.archivio), "nessun errore")
        #expect(s.spiegazione.contains(caso.parole), "\(s.titolo). \(s.spiegazione)")
        // Con troppi o pochi valori la spiegazione parla di decimali soltanto se due valori possono essere un numero solo.
        if s.titolo == "Numero di valori sbagliato" { #expect(s.spiegazione.contains("numero solo") == caso.parole.contains("con il punto")) }
        // Il nome già scritto non è un suggerimento.
        for trovato in s.spiegazione.matches(of: #/chiamata (\w+)\..*Forse cercavi (\w+)\./#) { #expect(!uguali(String(trovato.1), String(trovato.2))) }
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
}
