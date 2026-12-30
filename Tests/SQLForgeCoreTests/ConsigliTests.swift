import Foundation
import Testing
@testable import SQLForgeCore

/// Un comando che SQLite esegue, ma che non fa quello che sembra, e ciò che il consiglio deve dire.
struct ComandoFrainteso: CustomTestStringConvertible, Sendable {
    let sql: String
    let parole: [String]
    /// Lo stesso comando scritto bene: non riceve consigli.
    let corretto: String?
    let archivio: String

    init(_ sql: String, _ parole: [String], _ corretto: String?, archivio: String = "negozio") {
        self.sql = sql
        self.parole = parole
        self.corretto = corretto
        self.archivio = archivio
    }

    var testDescription: String { sql }
}

/// I consigli sui comandi che SQLite esegue senza errori.
@Suite("Consigli")
struct ConsigliTests {
    private static func consigli(_ sql: String, _ archivio: String) throws -> [String] {
        let esito = try Materiali.sessione(archivio).esegui(sql)
        #expect(esito.errore == nil, "\(esito.errore?.messaggio ?? "")")
        return esito.istruzioni.flatMap(\.consigli)
    }

    // MARK: I casi

    static let testi: [ComandoFrainteso] = [
        .init("SELECT nome FROM clienti WHERE citta = \"Roma\"", ["ha letto \"Roma\" come un testo", "'Roma'"], "SELECT nome FROM clienti WHERE citta = 'Roma'"),
        .init("INSERT INTO clienti (id, nome, citta) VALUES (91, \"D'Angelo\", 'Bari')", ["'D''Angelo'"], nil),
        // L'apostrofo è già doppio: non va raddoppiato ancora.
        .init("INSERT INTO clienti (id, nome, citta) VALUES (91, \"D''Angelo\", 'Bari')", ["gli apici singoli: 'D''Angelo'."], nil),
        .init("SELECT 'nome' FROM clienti", ["'nome' fra apici è un testo, uguale in ogni riga"], "SELECT nome FROM clienti"),
        .init("SELECT nome FROM prodotti ORDER BY 'prezzo' DESC", ["'prezzo' fra apici è un testo"], "SELECT nome FROM prodotti ORDER BY prezzo DESC"),
        .init("SELECT COUNT(DISTINCT 'citta') FROM clienti", ["'citta' fra apici è un testo"], "SELECT COUNT(DISTINCT citta) FROM clienti"),
        .init("SELECT nome FROM clienti WHERE 'citta' = 'Roma'", ["'citta' fra apici è un testo"], "SELECT nome FROM clienti WHERE 'Roma' = citta"),
        .init("SELECT nome + ' ' + citta FROM clienti", ["Per unire due testi scrivi ||, non +."], "SELECT nome || ' ' || citta FROM clienti"),
        .init("SELECT nome + citta FROM clienti", ["scrivi ||, non +."], "SELECT prezzo + scorte FROM prodotti"),
        .init("SELECT nome | ' ' | citta FROM clienti", ["scrivi ||, non |."], nil),
        .init("CREATE TABLE gente (nome VARCHAR(20), citta VARCHAR(20)); SELECT nome + citta FROM gente", ["scrivi ||, non +."], nil),
        .init("SELECT SUM(nome) FROM prodotti", ["SUM calcola con i numeri, mentre nome contiene testi"], "SELECT SUM(prezzo) FROM prodotti"),
        .init("SELECT nome FROM clienti WHERE nome LIKE 'A*'", ["è %, non *: LIKE 'A%'"], "SELECT nome FROM clienti WHERE nome LIKE 'A%'"),
        .init("SELECT nome FROM clienti WHERE nome LIKE NOT 'A%'", ["scrivi NOT LIKE"], "SELECT nome FROM clienti WHERE nome NOT LIKE 'A%'"),
        .init("SELECT nome FROM clienti WHERE nome LIKE 'd'", ["Senza % LIKE cerca il testo intero", "LIKE '%d%'"], "SELECT nome FROM clienti WHERE nome LIKE 'ada'"),
        .init("SELECT nome FROM clienti WHERE nome LIKE '--a'", ["trattino basso _, non con -"], "SELECT nome FROM clienti WHERE nome LIKE '__a'"),
        .init("SELECT nome FROM clienti WHERE nome LIKE 'A??'", ["trattino basso _, non con ?"], "SELECT nome FROM clienti WHERE nome LIKE 'Zz_'"),
        .init("SELECT nome FROM clienti WHERE nome = 'A%'", ["soltanto con LIKE: scrivi LIKE 'A%'"], nil),
        .init("SELECT nome FROM clienti WHERE nome <> '%a'", ["scrivi NOT LIKE '%a'"], nil),
        .init("SELECT nome FROM clienti WHERE citta IN ('Roma, Bari')", ["un testo solo", "IN ('Roma', 'Bari')"], "SELECT nome FROM clienti WHERE citta IN ('Roma', 'Bari')"),
    ]

    static let valoriAssenti: [ComandoFrainteso] = [
        .init("SELECT nome FROM clienti WHERE citta = 'roma'", ["In citta c’è 'Roma', non 'roma'", "distingue le maiuscole"], "SELECT nome FROM clienti WHERE LOWER(citta) = 'roma'"),
        .init("SELECT nome FROM clienti c WHERE c.citta IN ('Napoli', ' Roma')", ["In c.citta c’è 'Roma', non ' Roma'", "anche gli spazi"], nil),
        .init("DELETE FROM clienti WHERE citta = 'Rome'", ["In citta non c’è 'Rome'. Forse cercavi 'Roma'."], "DELETE FROM clienti WHERE citta = 'Roma' AND id > 90"),
        .init("CREATE TABLE gente (citta VARCHAR(20)); INSERT INTO gente VALUES ('Bari'); SELECT * FROM gente WHERE citta = 'bari'", ["In citta c’è 'Bari'"], nil),
        .init("SELECT id FROM ordini WHERE stato = 'spedito'", ["In stato non c’è 'spedito'", "'annullato', 'aperto', 'pagato'"], "SELECT id FROM ordini WHERE stato = 'pagato' AND data > '2030-01-01'"),
        // «nome» esiste in tutte e due le tabelle, ma o.id viene soltanto da una.
        .init("SELECT o.id FROM ordini o JOIN clienti c ON c.id = o.cliente_id JOIN prodotti p ON p.id = o.id WHERE c.nome = 'penna'", ["In c.nome non c’è 'penna'"],
              "SELECT CASE WHEN citta = 'Napoli' THEN 1 ELSE 0 END FROM clienti WHERE id > 90"),
    ]

    static let assenti: [ComandoFrainteso] = [
        .init("SELECT nome FROM clienti WHERE email = NULL", ["= NULL non è mai vero, nemmeno quando il dato manca", "scrivi IS NULL"], "SELECT nome FROM clienti WHERE email IS NULL"),
        .init("SELECT nome FROM clienti WHERE email <> NULL", ["<> NULL non è mai vero, nemmeno quando il dato c’è", "scrivi IS NOT NULL"], "SELECT nome FROM clienti WHERE email IS NOT NULL"),
        .init("SELECT CASE WHEN email = NULL THEN 'manca' ELSE 'c''è' END FROM clienti", ["scrivi IS NULL"], nil),
        .init("UPDATE clienti SET email = NULL WHERE citta = NULL", ["scrivi IS NULL"], "UPDATE clienti SET email = NULL WHERE citta IS NULL"),
        .init("SELECT nome FROM clienti WHERE email <> 'NULL'", ["'NULL' fra apici è un testo", "IS NOT NULL"], nil),
        .init("INSERT INTO clienti (id, nome, citta, email) VALUES (91, 'Ada', 'Bari', \"null\")", ["'NULL' fra apici è un testo"],
              "INSERT INTO clienti (id, nome, citta, email) VALUES (91, 'Ada', 'Bari', NULL)"),
        .init("SELECT nome FROM clienti WHERE citta IN ('Roma', NULL)", ["non trova i dati mancanti"], nil),
        .init("SELECT nome FROM clienti WHERE citta NOT IN ('Roma', NULL)", ["NOT IN non trova mai righe: togli NULL"], nil),
        .init("SELECT nome FROM tecnici WHERE id NOT IN (SELECT tecnico_id FROM ticket)", ["restituisce anche un NULL", "NOT EXISTS"],
              "SELECT nome FROM tecnici WHERE id NOT IN (SELECT tecnico_id FROM ticket WHERE tecnico_id IS NOT NULL AND id < 3)", archivio: "assistenza"),
    ]

    static let condizioni: [ComandoFrainteso] = [
        .init("SELECT nome FROM clienti WHERE citta = 'Roma' OR 'Bari'", ["Dopo OR 'Bari' da solo non confronta nulla", "citta IN ('Roma', 'Bari')"],
              "SELECT nome FROM clienti WHERE citta = 'Roma' OR citta = 'Bari'"),
        .init("SELECT nome FROM clienti c WHERE c.citta <> 'Roma' AND 'Bari'", ["c.citta NOT IN ('Roma', 'Bari')"], nil),
        .init("SELECT nome FROM clienti WHERE nome LIKE 'A%' OR 'B%'", ["nome LIKE 'A%' OR nome LIKE 'B%'"], "SELECT nome FROM clienti WHERE nome LIKE 'A%' OR nome LIKE 'B%'"),
        .init("SELECT nome FROM clienti WHERE citta IN ('Roma' OR 'Bari')", ["si separano con la virgola"], nil),
        .init("SELECT nome FROM clienti WHERE 'Roma'", ["Dopo WHERE 'Roma' da solo non confronta nulla"], nil),
        .init("SELECT nome FROM clienti WHERE email", ["La colonna email da sola non confronta nulla", "email IS NOT NULL"], "SELECT nome FROM clienti WHERE email NOTNULL"),
        .init("SELECT nome FROM clienti WHERE NOT email", ["email IS NULL"], "SELECT nome FROM clienti WHERE email ISNULL"),
        .init("SELECT c.nome FROM clienti c JOIN ordini o ON c.id", ["Dopo ON va l’uguaglianza fra le due colonne"], "SELECT c.nome FROM clienti c JOIN ordini o ON (o.cliente_id = c.id)"),
        .init("SELECT nome FROM prodotti WHERE 100 < prezzo < 200", ["il secondo usa il risultato del primo", "BETWEEN"], "SELECT nome FROM prodotti WHERE 100 < prezzo AND prezzo < 200"),
        .init("SELECT nome FROM clienti WHERE citta = 'Roma' AND citta = 'Bari'", ["non sono mai vere insieme", "citta IN ('Roma', 'Bari')"], nil),
        .init("SELECT nome FROM clienti WHERE citta <> 'Roma' OR citta <> 'Bari'", ["OR non esclude nulla", "citta NOT IN ('Roma', 'Bari')"], "SELECT nome FROM clienti WHERE citta <> 'Roma' AND citta <> 'Bari'"),
        .init("SELECT nome FROM clienti WHERE citta = 'Roma' || citta = 'Bari'", ["Il segno || non unisce due condizioni: scrivi OR"], "SELECT nome FROM clienti WHERE nome || citta = 'AdaRoma'"),
        .init("SELECT nome FROM clienti WHERE nome LIKE 'A%' | citta = 'Bari'", ["Il segno | non unisce due condizioni: scrivi OR"], nil),
        .init("SELECT nome FROM prodotti WHERE scorte > 0 & prezzo < 500", ["Il segno & non unisce due condizioni: scrivi AND"], nil),
        // Con un valore dopo CASE ogni WHEN cerca un valore, non una condizione.
        .init("SELECT CASE citta WHEN 'Roma' OR 'Milano' THEN 'grande' ELSE 'altra' END FROM clienti", ["'Roma' OR 'Milano' vale soltanto 0 oppure 1", "Scrivi WHEN 'Roma' THEN 'grande' WHEN 'Milano' THEN 'grande'."],
              "SELECT CASE citta WHEN 'Roma' THEN 'grande' WHEN 'Milano' THEN 'grande' ELSE 'altra' END FROM clienti"),
        .init("SELECT CASE p.prezzo WHEN p.prezzo < 300 THEN 'A' ELSE 'B' END FROM prodotti p", ["una condizione vale soltanto 0 oppure 1", "Togli p.prezzo dopo CASE: CASE WHEN p.prezzo < 300."],
              "SELECT CASE WHEN p.prezzo < 300 THEN 'A' ELSE 'B' END FROM prodotti p"),
        .init("SELECT CASE email WHEN NULL THEN 'manca' ELSE 'c''è' END FROM clienti", ["WHEN NULL non è mai vero, nemmeno quando il dato manca", "CASE WHEN email IS NULL."],
              "SELECT CASE WHEN email IS NULL THEN 'manca' ELSE 'c''è' END FROM clienti"),
        .init("SELECT CASE email WHEN NOT NULL THEN 'c''è' ELSE 'manca' END FROM clienti", ["nemmeno quando il dato c’è", "CASE WHEN email IS NOT NULL."],
              "SELECT CASE WHEN email IS NOT NULL THEN 'c''è' ELSE 'manca' END FROM clienti"),
        .init("SELECT nome FROM prodotti WHERE prezzo BETWEEN 500 AND 200", ["BETWEEN 200 AND 500"], "SELECT nome FROM prodotti WHERE prezzo BETWEEN 200 AND 500"),
        .init("SELECT id FROM ordini WHERE data BETWEEN '2026-03-31' AND '2026-01-01'", ["BETWEEN '2026-01-01' AND '2026-03-31'"], "SELECT id FROM ordini WHERE data BETWEEN '2026-01-01' AND '2026-03-31'"),
        // Con una colonna di numeri contano i numeri, anche fra apici.
        .init("SELECT nome FROM prodotti WHERE prezzo BETWEEN '1500' AND '90'", ["BETWEEN '90' AND '1500'"], "SELECT nome FROM prodotti WHERE prezzo BETWEEN '90' AND '1500'"),
        .init("SELECT nome, prezzo BETWEEN 500 AND 200, scorte FROM prodotti", ["BETWEEN 200 AND 500"], "SELECT nome, prezzo BETWEEN 60 AND 2 * 60 FROM prodotti"),
        .init("SELECT id FROM ordini WHERE strftime('%d', data) BETWEEN '10' AND '5'", ["Il primo limite", "BETWEEN '05' AND '10'"], "SELECT id FROM ordini WHERE strftime('%d', data) BETWEEN '05' AND '10'"),
        .init("SELECT id FROM ordini WHERE strftime('%d', data) BETWEEN '5' AND '10'", ["'5' viene dopo '10'", "BETWEEN '05' AND '10'"], "SELECT id FROM ordini WHERE strftime('%d', data) BETWEEN '05' AND '10'"),
        .init("SELECT id FROM ordini WHERE strftime('%d', data) BETWEEN '20' AND '10'", ["BETWEEN '10' AND '20'"], nil),
    ]

    static let numeriEDate: [ComandoFrainteso] = [
        .init("SELECT id FROM ordini WHERE data >= 2026-03-01", ["2026-03-01 è una sottrazione", "'2026-03-01'"], "SELECT id FROM ordini WHERE data >= '2026-03-01'"),
        .init("SELECT id FROM ordini WHERE data > 1/3/2026", ["1/3/2026 è una divisione", "'2026-03-01'"], "SELECT 2026 - 3 - 1, 8.0 / 2 / 2"),
        .init("SELECT id FROM ordini WHERE data = '10/03/2026'", ["'2026-03-10', non '10/03/2026'"], nil),
        .init("SELECT id FROM ordini WHERE data = '2026-3-1'", ["'2026-03-01', non '2026-3-1'"], nil),
        .init("SELECT id FROM ordini WHERE data = '1 marzo 2026'", ["'2026-03-01', non '1 marzo 2026'"], nil),
        // Anche ciò che danno date e MAX comincia con l'anno; i limiti in quella forma non si possono dire invertiti.
        .init("SELECT id FROM ordini WHERE date(data) = '10/03/2026'", ["'2026-03-10', non '10/03/2026'"], "SELECT id FROM ordini WHERE date(data) = '2026-03-10'"),
        .init("SELECT cliente_id FROM ordini GROUP BY cliente_id HAVING MAX(data) >= '01/03/2026'", ["'2026-03-01', non '01/03/2026'"], "SELECT cliente_id FROM ordini GROUP BY cliente_id HAVING MAX(data) >= '2026-03-01'"),
        .init("SELECT id FROM ordini WHERE data BETWEEN '10/02/2026' AND '01/03/2026'", ["'2026-02-10', non '10/02/2026'"], "SELECT id FROM ordini WHERE data BETWEEN '2026-02-10' AND '2026-03-01'"),
        .init("SELECT data + 7 FROM ordini", ["non sposta una data", "date(data, '+7 days')"], "SELECT date(data, '+7 days') FROM ordini"),
        .init("SELECT date('2026-03-10') FROM ordini WHERE data > '2026-03-10' - 7", ["date('2026-03-10', '-7 days')"], nil),
        .init("SELECT t.chiusura - t.apertura FROM ticket t", ["non conta i giorni", "julianday(t.chiusura) - julianday(t.apertura)"],
              "SELECT julianday(t.chiusura) - julianday(t.apertura) FROM ticket t", archivio: "assistenza"),
        .init("CREATE TABLE corsi (inizio DATE, fine DATE); SELECT fine - inizio FROM corsi", ["non conta i giorni", "julianday(fine) - julianday(inizio)"], nil),
        .init("SELECT nome FROM prodotti WHERE prezzo > 1.500", ["separa i decimali, non le migliaia", "1500"], "SELECT nome, prezzo * 1.055 FROM prodotti WHERE prezzo > 1500"),
        .init("SELECT nome, prezzo / 100 FROM prodotti", ["scarta i decimali", "100.0"], "SELECT nome, prezzo / 100.0 FROM prodotti"),
        .init("WITH t AS (SELECT prezzo / 100 AS euro FROM prodotti) SELECT euro FROM t", ["dividi per 100.0"], "WITH t AS (SELECT prezzo / 1e2 AS euro FROM prodotti) SELECT euro FROM t"),
        .init("SELECT nome, prezzo * 1,1 AS nuovo FROM prodotti", ["1,1 sono due valori separati", "1.1"], "SELECT nome, prezzo * 1.1, ROUND(prezzo / 100.0,2) AS nuovo FROM prodotti"),
        .init("SELECT COUNT(email) / COUNT(*) FROM clienti", ["scarta i decimali", "moltiplica prima per 1.0: COUNT(email) * 1.0 / COUNT(*)."], "SELECT 1.0 * COUNT(email) / COUNT(*) FROM clienti"),
        // Il numero davanti alla parentesi moltiplica quando i decimali sono già persi.
        .init("SELECT 100.0 * (COUNT(email) / COUNT(*)) FROM clienti", ["moltiplica prima per 1.0: COUNT(email) * 1.0 / COUNT(*)."], "SELECT 100.0 * (COUNT(email) * 1.0 / COUNT(*)) FROM clienti"),
        .init("SELECT 100 * (COUNT(email) / COUNT(*)) FROM clienti", ["COUNT(email) * 1.0 / COUNT(*)."], "SELECT 100 * (COUNT(email) * 1.0 / COUNT(*)) FROM clienti"),
        .init("SELECT SUM(prezzo * 2.0) + SUM(scorte) / COUNT(*) FROM prodotti", ["SUM(scorte) * 1.0 / COUNT(*)."], "SELECT SUM(prezzo * 2.0) + SUM(scorte) * 1.0 / COUNT(*) FROM prodotti"),
        .init("SELECT 100 * p.scorte / SUM(p.scorte) OVER () AS quota FROM prodotti p", ["scrivi 100.0 al posto di 100"], "SELECT 100.0 * p.scorte / SUM(p.scorte) OVER () AS quota FROM prodotti p"),
        // OVER e FILTER fanno parte della funzione.
        .init("SELECT nome, scorte / SUM(scorte) OVER () AS quota FROM prodotti", ["moltiplica prima per 1.0: scorte * 1.0 / SUM(scorte) OVER ()."], "SELECT nome, scorte * 1.0 / SUM(scorte) OVER () AS quota FROM prodotti"),
        .init("SELECT 100 * SUM(scorte) OVER (PARTITION BY categoria) / SUM(scorte) OVER tutte AS quota FROM prodotti WINDOW tutte AS ()", ["scrivi 100.0 al posto di 100"],
              "SELECT 100.0 * SUM(scorte) OVER (PARTITION BY categoria) / SUM(scorte) OVER tutte AS quota FROM prodotti WINDOW tutte AS ()"),
        .init("SELECT COUNT(*) FILTER (WHERE stato = 'pagato') / COUNT(*) AS quota FROM ordini", ["1.0: COUNT(*) FILTER (WHERE stato = 'pagato') * 1.0 / COUNT(*)."],
              "SELECT COUNT(*) FILTER (WHERE stato = 'pagato') * 1.0 / COUNT(*) AS quota FROM ordini"),
        .init("SELECT SUM(scorte) OVER tutte / COUNT(*) OVER tutte AS media FROM prodotti WINDOW tutte AS ()", ["1.0: SUM(scorte) OVER tutte * 1.0 / COUNT(*) OVER tutte."],
              "SELECT SUM(scorte) OVER tutte * 1.0 / COUNT(*) OVER tutte AS media FROM prodotti WINDOW tutte AS ()"),
        // Una divisione fra due colonne, in mezzo ad altre voci: conta ogni divisione, non soltanto la prima.
        .init("SELECT id, prezzo / 2.0, prezzo / scorte FROM prodotti WHERE scorte > 0", ["moltiplica prima per 1.0: prezzo * 1.0 / scorte."], "SELECT id, prezzo / 2.0, prezzo * 1.0 / scorte FROM prodotti WHERE scorte > 0"),
        // Senza righe non c'è nulla da confrontare, ma le colonne sono di interi.
        .init("SELECT id, prezzo / 100 FROM prodotti WHERE id > 900", ["dividi per 100.0"], "SELECT id, prezzo / 100.0 FROM prodotti WHERE id > 900"),
        // Con un numero scritto davanti basta aggiungergli i decimali.
        .init("SELECT ROUND(100 * COUNT(reso) / COUNT(*), 1) AS percentuale FROM prestiti", ["scrivi 100.0 al posto di 100"], "SELECT ROUND(100.0 * COUNT(reso) / COUNT(*), 1) AS percentuale FROM prestiti", archivio: "biblioteca"),
        .init("SELECT id, ROUND(minuti / 60, 2) AS ore FROM interventi", ["dividi per 60.0"], "SELECT id, ROUND(minuti / 60.0, 2) AS ore FROM interventi", archivio: "assistenza"),
        // Moltiplicare per 1.0 dopo la divisione è tardi.
        .init("SELECT id, minuti / 60 * 1.0 AS ore FROM interventi", ["dividi per 60.0"], "SELECT id, minuti * 1.0 / 60 AS ore FROM interventi", archivio: "assistenza"),
        .init("SELECT nome + 3 FROM clienti", ["Il segno + calcola con i numeri, mentre nome contiene testi"], "SELECT nome || 3 FROM clienti"),
        .init("SELECT '2026-03-10' - apertura FROM ticket", ["non conta i giorni", "julianday('2026-03-10') - julianday(apertura)"], "SELECT julianday('2026-03-10') - julianday(apertura) FROM ticket", archivio: "assistenza"),
        .init("SELECT nome, prezzo / 0 FROM prodotti", ["per zero dà NULL"], "SELECT nome, AVG(prezzo) / 100 FROM prodotti GROUP BY nome"),
        .init("UPDATE prodotti SET prezzo =+ 10 WHERE id = 1", ["Così prezzo diventa 10", "prezzo = prezzo + 10"], "UPDATE prodotti SET prezzo = prezzo + 10 WHERE id = 1"),
    ]

    static let colonne: [ComandoFrainteso] = [
        .init("SELECT nome citta FROM clienti", ["Senza una virgola davanti, citta"], "SELECT nome AS citta FROM clienti"),
        .init("WITH t AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria) SELECT categoria pezzi FROM t", ["Senza una virgola davanti, pezzi"],
              "WITH t AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria) SELECT categoria, pezzi FROM t"),
        .init("SELECT nome FROM clienti WHERE id = (SELECT cliente_id FROM ordini)", ["= usa soltanto la prima", "scrivi IN"], "SELECT nome FROM clienti WHERE id = (SELECT cliente_id FROM ordini WHERE id = 1)"),
        .init("WITH v AS (SELECT cliente_id AS chi FROM ordini) DELETE FROM clienti WHERE id <> (SELECT chi FROM v) AND id > 90", ["<> usa soltanto la prima", "scrivi NOT IN"],
              "SELECT nome FROM prodotti p WHERE prezzo = (SELECT MAX(prezzo) FROM prodotti WHERE categoria = p.categoria)"),
        .init("SELECT nome FROM prodotti WHERE prezzo > (SELECT prezzo FROM prodotti WHERE categoria = 'Carta')", ["> usa soltanto la prima", "usa MAX, MIN o AVG"],
              "SELECT nome FROM prodotti WHERE prezzo > (SELECT MAX(prezzo) FROM prodotti WHERE categoria = 'Carta')"),
        .init("UPDATE prodotti SET prezzo = (SELECT prezzo FROM prodotti WHERE categoria = 'Carta') WHERE id = 91", ["SET usa soltanto la prima", "MAX, MIN o AVG"],
              "UPDATE prodotti SET prezzo = (SELECT MAX(prezzo) FROM prodotti WHERE categoria = 'Carta') WHERE id = 91"),
        .init("SELECT * FROM clienti ordini", ["Qui ordini è soltanto un altro nome di clienti", "serve JOIN"], "SELECT * FROM clienti c"),
        .init("SELECT DISTINCT(citta), nome FROM clienti", ["DISTINCT vale per tutta la riga"], "SELECT DISTINCT(citta) FROM clienti"),
        .init("UPDATE clienti SET nome = 'Zoe' AND citta = 'Bari' WHERE id = 1", ["non con AND", "nome ha ricevuto il risultato di una condizione"],
              "UPDATE clienti SET nome = 'Zoe', citta = 'Bari' WHERE id = 1 AND citta = 'Roma'"),
        .init("CREATE TABLE sedi (id, INTEGER, nome, TEXT)", ["Qui INTEGER è diventato il nome di una colonna"], "CREATE TABLE sedi (id INTEGER, nome TEXT)"),
        .init("CREATE TABLE sedi (id INTEGER, TEXT nome)", ["Qui TEXT è diventato", "senza virgola: id INTEGER"], "CREATE TABLE note (id INTEGER, text TEXT, date TEXT)"),
        .init("CREATE TABLE sedi (id INT AUTO_INCREMENT PRIMARY KEY, nome TEXT)", ["non conosce AUTO_INCREMENT", "id INTEGER PRIMARY KEY"], "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT)"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY, AUTO_INCREMENT, nome TEXT)", ["AUTO_INCREMENT è diventato il nome di una colonna"], nil),
        // SQLite accetta come tipo qualunque parola.
        .init("CREATE TABLE sedi (id INTEGR PRIMARY KEY, nome TEXT)", ["INTEGR non è un tipo che conosce: scrivi INTEGER"], "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT)"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TESTO NOT NULL)", ["TESTO non è un tipo che conosce: scrivi TEXT"], "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL)"),
        .init("CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NON NULL)", ["ha letto NON come parte del tipo, e nome accetta anche i dati mancanti", "Scrivi NOT NULL"], "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL)"),
        .init("SELECT nome FROM prodotti ORDER BY prezzo AND nome", ["Più colonne si separano con la virgola"], "SELECT nome FROM prodotti ORDER BY prezzo, nome"),
        .init("SELECT nome AND prezzo FROM prodotti", ["Più colonne si separano con la virgola"], "SELECT nome, prezzo > 2 * scorte AND prezzo < 500 FROM prodotti"),
        .init("SELECT categoria, nome, COUNT(*) FROM prodotti GROUP BY categoria AND nome", ["Più colonne si separano con la virgola"], nil),
        .init("SELECT categoria, COUNT(*) FROM prodotti GROUP BY 'categoria'", ["'categoria' fra apici è un testo"], "SELECT categoria AS reparto, COUNT(*) FROM prodotti GROUP BY reparto"),
        .init("UPDATE clienti SET nome = 'Zoe' AND 'Bari' WHERE id = 1", ["In SET le colonne si separano con la virgola"], nil),
        .init("SELECT nome, COUNT(*) FROM clienti", ["Senza GROUP BY COUNT riassume tutte le righe", "GROUP BY nome"], "SELECT nome, COUNT(*) FROM clienti GROUP BY nome"),
        .init("SELECT nome, AVG(prezzo) FROM prodotti", ["Senza GROUP BY AVG riassume"], "SELECT nome, MAX(prezzo), COUNT(*) FROM prodotti"),
        .init("SELECT categoria, nome, COUNT(*) FROM prodotti GROUP BY categoria", ["nome non è in GROUP BY"], "SELECT categoria, MAX(prezzo), nome FROM prodotti GROUP BY categoria"),
        .init("SELECT c.nome FROM clienti c JOIN ordini o", ["Dopo JOIN ordini manca ON"], "SELECT c.nome FROM clienti c CROSS JOIN ordini o"),
        // Collegate fra loro le prime due, la terza resta fuori.
        .init("SELECT c.nome FROM clienti c, ordini o, prodotti p WHERE c.id = o.cliente_id AND p.prezzo BETWEEN 100 AND 200", ["Fra clienti e prodotti manca il collegamento"],
              "SELECT c.nome FROM clienti c, ordini o, righe r WHERE c.id = o.cliente_id AND (r.ordine_id = o.id OR r.ordine_id = 0)"),
        // Collegata alla query esterna soltanto una delle due.
        .init("SELECT o.id FROM ordini o WHERE EXISTS (SELECT 1 FROM clienti c, righe r WHERE c.id = o.cliente_id AND c.citta = 'Roma' AND r.qta > 1)", ["Fra clienti e righe manca il collegamento"],
              "SELECT o.id FROM ordini o WHERE EXISTS (SELECT 1 FROM clienti c, righe r WHERE c.id = o.cliente_id AND r.ordine_id = o.id AND c.citta = 'Roma' AND r.qta > 1)"),
        // Una vista con più righe si comporta come una tabella.
        .init("CREATE VIEW v AS SELECT * FROM prodotti; SELECT nome, COUNT(*) FROM v", ["Senza GROUP BY COUNT riassume tutte le righe"], "CREATE VIEW v AS SELECT COUNT(*) AS n FROM prodotti; SELECT n, COUNT(*) FROM v"),
        .init("CREATE VIEW v AS SELECT * FROM clienti; SELECT v.nome, o.id FROM v, ordini o", ["Fra v e ordini manca il collegamento"], "CREATE VIEW v AS SELECT id AS chi, nome FROM clienti; SELECT nome, o.id FROM v, ordini o WHERE chi = cliente_id"),
        .init("SELECT a.nome, b.nome FROM clienti a, clienti b", ["Fra a e b manca il collegamento", "tutte le righe di clienti"],
              "SELECT a.nome FROM clienti a CROSS JOIN ordini o, righe r WHERE r.ordine_id = o.id"),
        .init("SELECT * FROM clienti c, ordini o WHERE c.citta = 'Roma'", ["Fra clienti e ordini manca il collegamento"], "SELECT * FROM clienti c, ordini o WHERE c.id = o.cliente_id"),
        .init("SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id WHERE o.stato = 'pagato'", ["scarta anche le righe senza corrispondenza", "in ON dopo AND"],
              "SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id AND o.stato = 'pagato' WHERE c.citta = 'Roma'"),
        .init("SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id WHERE NOT (c.id > 3) AND o.stato NOT IN ('annullato')", ["La condizione su o.stato in WHERE"],
              "SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id WHERE o.stato <> 'annullato' OR o.id IS NULL"),
        .init("SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id WHERE o.id = NULL", ["scrivi IS NULL"],
              "SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id WHERE o.id IS NULL"),
        .init("SELECT c.nome, COUNT(*) FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id GROUP BY c.id", ["conta una riga anche dove manca", "COUNT(o.cliente_id)"],
              "SELECT c.nome, COUNT(o.id) FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id GROUP BY c.id"),
    ]

    static let casi: [ComandoFrainteso] = [testi, valoriAssenti, assenti, condizioni, numeriEDate, colonne].flatMap { $0 }

    @Test("Il consiglio dice che cosa è successo davvero", arguments: casi)
    func consiglio(_ caso: ComandoFrainteso) throws {
        let trovati = try Self.consigli(caso.sql, caso.archivio)
        #expect(trovati.count == 1, "\(trovati)")
        for parola in caso.parole { #expect(trovati.contains { $0.contains(parola) }, "manca «\(parola)»: \(trovati)") }
        guard let corretto = caso.corretto else { return }
        #expect(try Self.consigli(corretto, caso.archivio) == [], "\(corretto)")
    }

    // MARK: Nessun falso allarme

    /// Un consiglio fuori posto fa dubitare chi ha scritto bene.
    @Test("Le soluzioni, gli esempi e le risposte accettate non ricevono consigli")
    func nessunConsiglioFuoriPosto() throws {
        var fuoriPosto: [String] = []
        let corso = Materiali.corso
        let testi = corso.attivitaSQL.map { ($0, Materiali.soluzione($0.id).sql) }
            + EquivalenzeTests.casi.map { (corso.attivitaSQL($0.id)!, $0.sql) }
        for (attivita, sql) in testi {
            for serie in [SerieDati.iniziale, .variante] {
                let esito = try Materiali.sessione(attivita.database, serie, attivita.politica).esegui(sql)
                for consiglio in esito.istruzioni.flatMap(\.consigli) { fuoriPosto.append("\(attivita.id): \(consiglio)\n      \(sql)") }
            }
        }
        #expect(fuoriPosto.isEmpty, "\(fuoriPosto.count)\n\(fuoriPosto.joined(separator: "\n"))")
    }

    @Test("Comandi insoliti ma voluti non ricevono consigli", arguments: [
        "SELECT 'Totale', SUM(prezzo) FROM prodotti",
        "SELECT UPPER('nome')",
        "SELECT nome, 'cliente' AS tipo FROM clienti UNION ALL SELECT nome, 'nome' FROM prodotti",
        "SELECT nome FROM clienti WHERE EXISTS (SELECT 1 FROM ordini WHERE cliente_id = clienti.id)",
        "SELECT p.categoria, COUNT(*) FROM prodotti p LEFT JOIN (SELECT categoria, COUNT(*) AS n FROM prodotti GROUP BY categoria) e ON e.categoria = p.categoria GROUP BY p.categoria",
        "SELECT c.citta, COUNT(*) FROM ordini o LEFT JOIN clienti c ON c.id = o.cliente_id GROUP BY c.citta",
        "WITH media AS (SELECT AVG(prezzo) AS m FROM prodotti) SELECT nome FROM prodotti, media WHERE prezzo > m",
        "WITH media AS (SELECT AVG(prezzo) AS m FROM prodotti) SELECT nome, m FROM prodotti JOIN media",
        "SELECT a.nome, b.nome FROM clienti a JOIN clienti b WHERE a.id < b.id",
        "SELECT a.nome FROM clienti a JOIN ordini o JOIN righe r ON o.cliente_id = a.id AND r.ordine_id = o.id",
        "SELECT nome, prezzo, SUM(prezzo) OVER (ORDER BY id) FROM prodotti",
        "SELECT nome, (SELECT COUNT(*) FROM ordini o WHERE o.cliente_id = c.id) FROM clienti c",
        "SELECT CASE WHEN scorte = 0 AND prezzo > 100 THEN 'caro' ELSE 'altro' END, scorte BETWEEN 1 AND 5 FROM prodotti",
        "SELECT nome FROM prodotti WHERE prezzo BETWEEN 100 AND 200 OR scorte BETWEEN 1 AND 5",
        "SELECT strftime('%Y', data) FROM ordini WHERE strftime('%m', data) = '03'",
        "SELECT (strftime('%s', '2026-03-10') - strftime('%s', data)) / 86400 FROM ordini",
        "SELECT nome FROM clienti WHERE nome <> 'Rossi, Ada'",
        "SELECT nome FROM prodotti WHERE (scorte) > 0 AND ((prezzo)) < 500",
        "SELECT nome nome FROM prodotti prodotti",
        "SELECT p.nome nome, SUM(scorte) scorte, ROUND(AVG(p.prezzo) / 100.0, 2) \"prezzo\" FROM prodotti p GROUP BY p.nome",
        "SELECT nome || NULL FROM clienti",
        "SELECT nome, scorte > 0 AS disponibile FROM prodotti WHERE disponibile",
        // Le colonne di una CTE o di una vista contengono altro, anche con lo stesso nome.
        "WITH t AS (SELECT id, julianday('2026-03-10') AS nome, julianday(data) AS data FROM ordini) SELECT nome - data AS giorni FROM t",
        "WITH t AS (SELECT id, CASE WHEN stato = 'pagato' THEN 1 ELSE 0 END AS stato FROM ordini) SELECT SUM(stato) AS pagati, COUNT(*) AS tutti FROM t",
        "WITH t AS (SELECT id, email IS NULL AS email FROM clienti) SELECT id FROM t WHERE email",
        "CREATE VIEW v AS SELECT id, UPPER(citta) AS citta FROM clienti; SELECT id FROM v WHERE citta = 'NAPOLI'",
        "WITH tot AS (SELECT ordine_id AS id, SUM(qta * unitario) / 100.0 AS euro FROM righe GROUP BY ordine_id), rate AS (SELECT id, euro / 3 AS rata FROM tot) SELECT id, ROUND(rata, 2) FROM rate",
        "CREATE TABLE spese (voce TEXT, costo REAL); SELECT voce, costo / 2 FROM spese",
        "SELECT prezzo / 60 AS ore, prezzo % 60 AS minuti FROM prodotti",
        // Dopo la modifica le righe sono altre: quante erano prima non si può più sapere.
        "UPDATE prodotti SET prezzo = 4000 WHERE categoria = (SELECT categoria FROM prodotti WHERE prezzo > 3000)",
        "DELETE FROM clienti WHERE id = (SELECT id FROM clienti WHERE id > 90)",
        // Un titolo che ripete il nome della chiave, o quello della prima query.
        "SELECT o.id ordine_id, SUM(r.qta * r.unitario) totale FROM ordini o JOIN righe r ON r.ordine_id = o.id GROUP BY o.id",
        "SELECT nome AS citta FROM clienti UNION SELECT nome citta FROM prodotti",
        // Un collegamento può stare in una funzione o in un calcolo, e una riga sola non moltiplica nulla.
        "SELECT a.nome, b.nome FROM clienti a, clienti b WHERE LOWER(a.nome) = LOWER(b.nome)",
        "SELECT a.id, b.id FROM ordini a JOIN ordini b WHERE julianday(b.data) - julianday(a.data) = 1",
        "CREATE VIEW media AS SELECT AVG(prezzo) AS m FROM prodotti; SELECT nome, prezzo - m AS scarto FROM prodotti, media",
        "CREATE TABLE soglia (minimo INTEGER); INSERT INTO soglia VALUES (100); SELECT nome FROM prodotti, soglia WHERE prezzo > 50",
        "SELECT strftime('%d/%m/%Y', data) FROM ordini WHERE strftime('%d/%m/%Y', data) = '10/03/2026' OR strftime('%d/%m/%Y', data) IN ('15/03/2026', '16/03/2026')",
        "SELECT id FROM ordini WHERE SUBSTR(data, 9, 2) || '/' || SUBSTR(data, 6, 2) || '/' || SUBSTR(data, 1, 4) = '10/03/2026' OR REPLACE(data, '-', '/') = '2026/03/10'",
        "SELECT CASE citta WHEN 'Roma' THEN 'capitale' ELSE 'altrove' END FROM clienti",
        "SELECT CASE TRUE WHEN prezzo < 300 THEN 'A' WHEN prezzo < 1000 THEN 'B' ELSE 'C' END, CASE prezzo > 300 WHEN 1 THEN 'sì' ELSE 'no' END FROM prodotti",
        // Le tabelle interne sono collegate con la riga della query esterna.
        "SELECT o.id, (SELECT c.nome || r.qta FROM clienti c, righe r WHERE c.id = cliente_id AND r.ordine_id = o.id LIMIT 1) FROM ordini o",
        // Un numero da solo vuol dire «diverso da zero».
        "SELECT nome FROM prodotti WHERE scorte",
        "SELECT nome FROM prodotti WHERE NOT scorte AND prezzo > 100",
        "UPDATE prodotti SET scorte = scorte > 0",
        "SELECT nome FROM clienti WHERE citta <> 'Roma' AND citta = 'Bari'",
        "SELECT nome FROM clienti WHERE citta = 'Bari' AND citta <> 'Roma'",
        "SELECT nome FROM clienti WHERE citta = 'Roma' AND citta = 'Roma'",
        "SELECT nome FROM clienti WHERE NOT citta = 'Roma' AND citta = 'Bari'",
        "SELECT nome FROM prodotti WHERE prezzo = 100 AND prezzo = 50 * 2",
        "SELECT nome FROM prodotti WHERE 2 * prezzo = 200 AND prezzo = 100",
        "SELECT nome FROM prodotti WHERE prezzo > 1.055 * scorte",
        "SELECT nome FROM prodotti WHERE prezzo > 10/20/1000 AND prezzo > 40/10/1000",
        "SELECT nome FROM prodotti WHERE scorte =-1",
        "UPDATE prodotti SET scorte = -1 WHERE id = 999",
        "UPDATE prodotti SET scorte = CASE WHEN scorte =-1 THEN 0 ELSE scorte END",
        "UPDATE prodotti SET nome = 'Carta 100%' WHERE id = 1",
        "SELECT nome FROM clienti WHERE nome LIKE '%*%'",
        "CREATE TABLE spese (id INTEGER, costo REAL); INSERT INTO spese VALUES (1, 7.5); SELECT id, costo / 2 FROM spese",
        "WITH medie AS (SELECT categoria, AVG(prezzo) AS media FROM prodotti GROUP BY categoria) SELECT categoria, media / 2 FROM medie",
        "SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id WHERE o.id ISNULL",
        "SELECT c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id WHERE o.id NOT NULL",
        "SELECT c.nome FROM clienti c LEFT JOIN ordini citta ON citta.cliente_id = c.id WHERE citta = 'Roma'",
        // Il valore assente non ha vuotato il risultato.
        "SELECT nome FROM clienti WHERE citta = 'Roma' OR citta = 'roma'",
        "UPDATE clienti SET citta = 'Bari' WHERE citta IN ('Roma', 'roma')",
        // Senza righe, ma non per colpa del testo cercato.
        "SELECT id FROM ordini WHERE data = '2030-01-01'",
        "UPDATE clienti SET citta = 'Genoa' WHERE id = 999",
        "SELECT nome FROM clienti WHERE citta > ('Zz')",
        "SELECT nome FROM clienti WHERE nome || ' ' || citta = 'Ada Bari'",
        "SELECT nome FROM clienti WHERE nome || citta = 'adaroma'",
        "SELECT nome FROM clienti WHERE email = 'ada@' || citta",
        "SELECT nome FROM clienti WHERE citta IN ('Torino' || nome, nome || 'Bari')",
        "SELECT nome FROM clienti WHERE citta = 'roma' COLLATE NOCASE AND id > 900",
        "WITH t AS (SELECT UPPER(citta) AS citta FROM clienti) SELECT * FROM t WHERE citta = 'roma'",
        "WITH clienti AS (SELECT UPPER(nome) AS nome FROM main.clienti) SELECT c.nome FROM clienti c WHERE c.nome = 'ada'",
        "CREATE INDEX idx_prova ON clienti(citta)",
        "CREATE TABLE prova (id INT PRIMARY KEY, nome VARCHAR(20), costo DECIMAL(10,2), quando DATE, attivo BOOLEAN, note LONGTEXT, valore MONEY, senza_tipo)",
        "CREATE TABLE prova (id INTEGER PRIMARY KEY, prezzo REAL DEFAULT 1.500, stato TEXT CHECK (stato = 'a' OR stato = 'b'))",
    ])
    func comandiVoluti(_ sql: String) throws {
        #expect(try Self.consigli(sql, "negozio") == [])
    }

    @Test("Un testo lunghissimo si esegue senza consigli")
    func testoLunghissimo() throws {
        let valori = (0..<2_000).map { "(\($0 + 100), 'Cliente \($0)', 'Roma', NULL)" }.joined(separator: ", ")
        let esito = try Materiali.sessione("negozio").esegui("INSERT INTO clienti (id, nome, citta, email) VALUES \(valori), (9999, \"x\", 'Bari', NULL)")
        #expect(esito.istruzioni.first?.righeModificate == 2_001 && esito.istruzioni.first?.consigli == [])
    }

    /// Le note della correzione spiegano la causa accanto al riscontro che dice che cosa non torna.
    @Test("La correzione riporta il consiglio una volta sola", arguments: [
        ("E06.1", "SELECT nome, citta FROM clienti WHERE citta = 'Bari' OR 'Torino';", "da solo non confronta nulla", 1),
        ("E26.3", "UPDATE ticket SET tecnico_id = 5 WHERE priorita = 1 AND chiusura IS NULL AND tecnico_id = NULL;", "= NULL non è mai vero", 1),
        // Lo dice già il riscontro sull'ordinamento.
        ("T4.1", "SELECT area, COUNT(*) AS n FROM ticket WHERE chiusura IS NULL GROUP BY area HAVING COUNT(*) >= 2 ORDER BY 'area';", "fra apici è un testo", 0),
    ])
    func noteDellaCorrezione(_ id: String, _ sql: String, _ testo: String, _ volte: Int) throws {
        let esito = try Materiali.valuta(id, sql)
        #expect(esito.giudizio == .nonCorretta)
        #expect(esito.note.filter { $0.contains(testo) }.count == volte, "\(esito.note)")
    }
}
