import Foundation
import Testing
@testable import SQLForgeCore

/// Un errore da principiante e la spiegazione che deve ricevere.
struct ErroreTipico: Sendable, CustomTestStringConvertible {
    let sql: String
    var archivio = "negozio"
    /// L'inizio del messaggio originale di SQLite: garantisce che la prova riguardi l'errore giusto.
    let messaggio: String
    var titolo: String?
    /// Parole che la spiegazione deve contenere, tutte.
    var contiene: [String] = []
    /// Parole fra cui basta trovarne una: ci sono molti modi di dirlo bene.
    var unaFra: [String] = []
    /// Affermazioni false o fuori luogo in questo caso.
    var nonContiene: [String] = []
    /// L'inizio del titolo della voce di «diagnosi», oppure nil quando nessuna riguarda il caso.
    var consiglio: String?
    /// Il testo che deve risultare evidenziato.
    var indicato: String?
    var riga: Int?

    var testDescription: String { sql.replacingOccurrences(of: "\n", with: "⏎").replacingOccurrences(of: "\r", with: "␍") }

    static let generico = "SQLite non può eseguire il comando"

    /// Esegue il testo e restituisce l'errore con la sua spiegazione.
    func spiega() throws -> (errore: ErroreSQL, spiegazione: SpiegazioneErrore) {
        let errore = try #require(try Materiali.sessione(archivio).esegui(sql).errore, "nessun errore")
        return (errore, SpiegatoreErrori(Materiali.corso).spiega(errore, sql: sql, database: archivio))
    }
}

/// Ciò che vale per qualunque errore.
private func controllaRegoleComuni(_ errore: ErroreSQL, _ s: SpiegazioneErrore, _ sql: String) {
    #expect(s.messaggioSQLite == errore.messaggio && !s.messaggioSQLite.isEmpty, "il messaggio originale resta consultabile")
    // Una frase finita, oppure un esempio di SQL che termina con il punto e virgola.
    #expect(!s.titolo.isEmpty && [".", ";"].contains { s.spiegazione.hasSuffix($0) }, "frase interrotta: \(s.spiegazione)")
    #expect(!s.spiegazione.contains(errore.messaggio) || errore.genere == .bloccato, "la spiegazione ripete l'inglese: \(s.spiegazione)")
    if let consiglio = s.consiglio { #expect(Materiali.corso.corso.diagnosi.contains(consiglio)) }
    guard let posizione = errore.posizione else {
        #expect(s.intervallo == nil && s.riga == nil)
        return
    }
    let prima = Array(sql.utf8.prefix(posizione))
    // Un ritorno a capo è \n, \r\n oppure il vecchio \r.
    var riga = 1
    for (i, byte) in prima.enumerated() where byte == 10 || (byte == 13 && (i + 1 >= sql.utf8.count || Array(sql.utf8)[i + 1] != 10)) { riga += 1 }
    #expect(s.riga == riga, "riga \(s.riga ?? 0) invece di \(riga)")
    if let intervallo = s.intervallo {
        let inizio = sql.utf8.distance(from: sql.startIndex, to: intervallo.lowerBound)
        let fine = sql.utf8.distance(from: sql.startIndex, to: intervallo.upperBound)
        // SQLite si ferma dopo un trattino lungo o una virgoletta curva: si evidenzia il segno da riscrivere.
        let daRiscrivere = sql[intervallo].contains { "–—−‘’“”".contains($0) }
        #expect((inizio <= posizione || (daRiscrivere && inizio <= fine)) && (posizione < fine || daRiscrivere),
                "evidenziato «\(sql[intervallo])», l'errore è al byte \(posizione)")
    }
}

@Suite("Errori: spiegazioni in italiano")
struct ErroriTests {
    private func controlla(_ caso: ErroreTipico) throws {
        let (errore, s) = try caso.spiega()
        #expect(errore.messaggio.hasPrefix(caso.messaggio), "messaggio inatteso: \(errore.messaggio)")
        controllaRegoleComuni(errore, s, caso.sql)
        if let titolo = caso.titolo { #expect(s.titolo == titolo) }
        for parole in caso.contiene { #expect(s.spiegazione.contains(parole), "manca «\(parole)» in: \(s.spiegazione)") }
        for parole in caso.nonContiene { #expect(!s.spiegazione.contains(parole), "fuorviante «\(parole)» in: \(s.spiegazione)") }
        if !caso.unaFra.isEmpty {
            #expect(caso.unaFra.contains { s.spiegazione.localizedCaseInsensitiveContains($0) }, "nessuna fra \(caso.unaFra) in: \(s.spiegazione)")
        }
        if let consiglio = caso.consiglio { #expect(s.consiglio?.titolo.hasPrefix(consiglio) == true, "consiglio: \(s.consiglio?.titolo ?? "nessuno")") }
        if let indicato = caso.indicato { #expect(s.intervallo.map { String(caso.sql[$0]) } == indicato) }
        if let riga = caso.riga { #expect(s.riga == riga) }
    }

    // MARK: Nomi

    private static let tabella = "Tabella non trovata", colonna = "Colonna non trovata"

    static let nomi: [ErroreTipico] = [
        ErroreTipico(sql: "SELECT * FROM prodoti", messaggio: "no such table: prodoti", titolo: tabella, contiene: ["prodoti", "Forse cercavi prodotti"], consiglio: "no such table"),
        ErroreTipico(sql: "SELECT * FROM prodotto", messaggio: "no such table: prodotto", titolo: tabella, contiene: ["Forse cercavi prodotti"], consiglio: "no such table"),
        ErroreTipico(sql: "SELECT * FROM libri", messaggio: "no such table: libri", titolo: tabella, contiene: ["Si trova nell’archivio Biblioteca"], consiglio: "no such table"),
        ErroreTipico(sql: "SELECT * FROM prodotti", archivio: "biblioteca", messaggio: "no such table: prodotti", titolo: tabella, contiene: ["Biblioteca non c’è", "archivio Negozio"], consiglio: "no such table"),
        ErroreTipico(sql: "SELECT * FROM fatture", messaggio: "no such table: fatture", titolo: tabella, contiene: ["clienti, prodotti, ordini, righe"], nonContiene: ["Forse cercavi"], consiglio: "no such table"),
        ErroreTipico(sql: "UPDATE prodoti SET prezzo = 1", messaggio: "no such table: prodoti", titolo: tabella, contiene: ["Forse cercavi prodotti"], consiglio: "no such table"),
        ErroreTipico(sql: "CREATE INDEX i ON prodoti(prezzo)", messaggio: "no such table: main.prodoti", titolo: tabella, contiene: ["chiamata prodoti", "Forse cercavi prodotti"], consiglio: "no such table"),
        ErroreTipico(sql: "SELECT nme FROM prodotti", messaggio: "no such column: nme", titolo: colonna, contiene: ["nme", "Forse cercavi nome"], consiglio: "no such column", indicato: "nme", riga: 1),
        ErroreTipico(sql: "SELECT nome,\n       prezo\nFROM prodotti", messaggio: "no such column: prezo", titolo: colonna, contiene: ["Forse cercavi prezzo"], consiglio: "no such column", indicato: "prezo", riga: 2),
        ErroreTipico(sql: "SELECT citta FROM prodotti", messaggio: "no such column: citta", titolo: colonna, contiene: ["esiste in clienti"], consiglio: "no such column", indicato: "citta"),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE città = 'Roma'", messaggio: "no such column: città", titolo: colonna, contiene: ["Forse cercavi citta"], consiglio: "no such column", indicato: "città"),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE citta = Roma", messaggio: "no such column: Roma", titolo: colonna, contiene: ["apici singoli: 'Roma'"], consiglio: "no such column", indicato: "Roma"),
        ErroreTipico(sql: "UPDATE prodotti SET prezo = 100 WHERE id = 1", messaggio: "no such column: prezo", titolo: colonna, contiene: ["Forse cercavi prezzo"], consiglio: "no such column"),
        ErroreTipico(sql: "CREATE INDEX i ON prodotti(prezo)", messaggio: "no such column: prezo", titolo: colonna, contiene: ["Forse cercavi prezzo"], consiglio: "no such column", indicato: "prezo"),
        ErroreTipico(sql: "SELECT id FROM clienti JOIN ordini ON clienti.id = ordini.cliente_id", messaggio: "ambiguous column name: id", titolo: "Nome di colonna ambiguo", contiene: ["La colonna id", "più di una"], consiglio: "ambiguous column name", indicato: "id"),
        ErroreTipico(sql: "SELECT LEN(nome) FROM clienti", messaggio: "no such function: LEN", titolo: "Funzione non trovata", contiene: ["LEN"], indicato: "LEN"),
        ErroreTipico(sql: "SELECT NOW()", messaggio: "no such function: NOW", titolo: "Funzione non trovata", contiene: ["NOW"], indicato: "NOW"),
        ErroreTipico(sql: "SELECT ROUND(prezzo, 2, 3) FROM prodotti", messaggio: "wrong number of arguments", titolo: "Numero di argomenti sbagliato", contiene: ["ROUND"], indicato: "ROUND"),
        ErroreTipico(sql: "SELECT SUM() FROM prodotti", messaggio: "wrong number of arguments", titolo: "Numero di argomenti sbagliato", contiene: ["SUM"], indicato: "SUM"),
    ]

    @Test("Tabelle, colonne e funzioni", arguments: nomi)
    func nome(_ caso: ErroreTipico) throws { try controlla(caso) }

    // MARK: Scrittura del comando

    private static let sintassi = "Il comando non è scritto correttamente", incompleto = "Il comando è incompleto", tipografiche = "Virgolette tipografiche"
    private static let ordine = "Le parti di una query vanno in quest’ordine", virgola = "virgola di troppo"

    static let scrittura: [ErroreTipico] = [
        ErroreTipico(sql: "SELEC nome FROM prodotti", messaggio: "near \"SELEC\"", titolo: sintassi, contiene: ["vicino a SELEC"], consiglio: "near", indicato: "SELEC", riga: 1),
        ErroreTipico(sql: "SELECT nome, FROM prodotti", messaggio: "near \"FROM\"", titolo: sintassi, contiene: [virgola], consiglio: "near", indicato: "FROM"),
        ErroreTipico(sql: "SELECT nome,, prezzo FROM prodotti", messaggio: "near \",\"", titolo: sintassi, contiene: [virgola], consiglio: "near", indicato: ","),
        ErroreTipico(sql: "UPDATE prodotti SET prezzo = 100, WHERE id = 1", messaggio: "near \"WHERE\"", titolo: sintassi, contiene: [virgola], consiglio: "near", indicato: "WHERE"),
        ErroreTipico(sql: "CREATE TABLE prova(id INTEGER, nome TEXT,)", messaggio: "near \")\"", titolo: sintassi, contiene: [virgola], consiglio: "near", indicato: ")"),
        ErroreTipico(sql: "SELECT nome FROM prodotti ORDER BY nome WHERE prezzo > 1", messaggio: "near \"WHERE\"", titolo: sintassi, contiene: [ordine], consiglio: "near", indicato: "WHERE"),
        ErroreTipico(sql: "SELECT nome FROM prodotti LIMIT 3 ORDER BY nome", messaggio: "near \"ORDER\"", titolo: sintassi, contiene: [ordine], consiglio: "near", indicato: "ORDER"),
        ErroreTipico(sql: "SELECT categoria, COUNT(*) FROM prodotti HAVING COUNT(*) > 1 GROUP BY categoria", messaggio: "near \"GROUP\"", titolo: sintassi, contiene: [ordine], consiglio: "near", indicato: "GROUP"),
        ErroreTipico(sql: "SELECT nome FROM prodotti\nSELECT nome FROM clienti", messaggio: "near \"SELECT\"", titolo: sintassi, contiene: ["punto e virgola"], consiglio: "near", indicato: "SELECT", riga: 2),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE prezzo => 100", messaggio: "near \">\"", titolo: sintassi, consiglio: "near", indicato: ">"),
        ErroreTipico(sql: "SELECT * FROM ordini JOIN ON clienti.id = ordini.cliente_id", messaggio: "near \"ON\"", titolo: sintassi, consiglio: "near", indicato: "ON"),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE", messaggio: "incomplete input", titolo: incompleto, consiglio: "near"),
        ErroreTipico(sql: "INSERT INTO clienti VALUES(50, 'Ada', 'Roma', NULL", messaggio: "incomplete input", titolo: incompleto, contiene: ["parentesi"], consiglio: "near"),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE id IN (SELECT cliente_id FROM ordini", messaggio: "incomplete input", titolo: incompleto, contiene: ["parentesi"], consiglio: "near"),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE citta = 'Roma", messaggio: "unrecognized token", titolo: "Simbolo non riconosciuto", contiene: ["aperto ma non chiuso", "'L''isola'"], consiglio: "near", indicato: "'Roma"),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE prezzo > 10€", messaggio: "unrecognized token", titolo: "Simbolo non riconosciuto", contiene: ["10€"], nonContiene: ["non chiuso"], consiglio: "near", indicato: "10€"),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE citta = ‘Roma’", messaggio: "no such column", titolo: tipografiche, contiene: ["'Roma'"], consiglio: "near"),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE citta = “Roma”", messaggio: "no such column", titolo: tipografiche, consiglio: "near"),
        // Una virgoletta curva dentro un testo o un commento è lecita e non è la causa.
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE nome = 'D’Angelo' AND citta = Roma", messaggio: "no such column: Roma", titolo: colonna, consiglio: "no such column", indicato: "Roma"),
        ErroreTipico(sql: "-- l’elenco “completo”\nSELECT nme FROM clienti", messaggio: "no such column: nme", titolo: colonna, consiglio: "no such column", indicato: "nme", riga: 2),
        ErroreTipico(sql: "SELECT *", messaggio: "no tables specified", titolo: "Manca FROM", contiene: ["FROM"]),
        // Un apice curvo che chiude un testo aperto bene.
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE citta = 'Roma’", messaggio: "unrecognized token", contiene: ["L’apice che chiude 'Roma' è curvo: riscrivilo dritto"], nonContiene: ["L''isola"]),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE citta = 'Roma’ AND nome = 'Ada'", messaggio: "near \"Ada\"", titolo: sintassi, contiene: ["L’apice che chiude 'Roma' è curvo"]),
        ErroreTipico(sql: "INSERT INTO clienti VALUES (91, 'Dario’, 'Genova', NULL)", messaggio: "near \"Genova\"", titolo: sintassi, contiene: ["L’apice che chiude 'Dario' è curvo"]),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE citta = ‘Roma'", messaggio: "unrecognized token", titolo: tipografiche, contiene: ["'Roma'"], indicato: "‘Roma"),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE citta = 'L’Aquila", messaggio: "unrecognized token", contiene: ["aperto ma non chiuso"], nonContiene: ["curvo"]),
    ]

    private static let trattino = "Trattino non riconosciuto"

    /// Segni che il Mac scrive da solo, o che si copiano da una pagina, al posto di quelli di SQL.
    static let segni: [ErroreTipico] = [
        ErroreTipico(sql: "SELECT nome, prezzo – 10 AS scontato FROM prodotti", messaggio: "near \"10\"", titolo: trattino, contiene: ["scrivi -", "scrivi --"], indicato: "–", riga: 1),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE prezzo > –5", messaggio: "no such column", titolo: trattino, contiene: ["numero negativo"], indicato: "–5"),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE prezzo − 10 > 5", messaggio: "near \"−\"", titolo: trattino, indicato: "−"),
        ErroreTipico(sql: "— tutti i prodotti\nSELECT nome FROM prodotti", messaggio: "near \"—\"", titolo: trattino, contiene: ["per un commento scrivi --"], indicato: "—", riga: 1),
        ErroreTipico(sql: "SELECT nome — il nome\nFROM prodotti", messaggio: "near \"il\"", titolo: trattino, contiene: ["per un commento scrivi --"], indicato: "—", riga: 1),
        ErroreTipico(sql: "SELECT nome, prezzo × 2 FROM prodotti", messaggio: "near \"2\"", titolo: sintassi, contiene: ["Per moltiplicare scrivi *, non ×."]),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE prezzo ÷ 2 > 5", messaggio: "near \"÷\"", titolo: sintassi, contiene: ["Per dividere scrivi /, non ÷."]),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE prezzo ≥ 10", messaggio: "near \"≥\"", titolo: sintassi, contiene: ["scrivi >="]),
        // Dentro un testo, un nome o un commento un trattino lungo è lecito e non è la causa.
        ErroreTipico(sql: "SELECT nom FROM prodotti -- un commento – con trattino", messaggio: "no such column: nom", titolo: "Colonna non trovata", indicato: "nom"),
        ErroreTipico(sql: "SELECT nom /* — */ AS \"a – b\" FROM prodotti WHERE nome = '— x'", messaggio: "no such column: nom", titolo: "Colonna non trovata", indicato: "nom"),
    ]

    @Test("Trattini lunghi, × e ÷ al posto dei segni di SQL", arguments: segni)
    func segno(_ caso: ErroreTipico) throws { try controlla(caso) }

    @Test("Virgole, parentesi, apici e ordine delle parti", arguments: scrittura)
    func scrittura(_ caso: ErroreTipico) throws { try controlla(caso) }

    // MARK: Gruppi, regole e transazioni

    private static let regola = "La modifica viola una regola", gruppo = "Funzione di gruppo nel punto sbagliato"

    static let regole: [ErroreTipico] = [
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE COUNT(*) > 1", messaggio: "misuse of aggregate", titolo: gruppo, contiene: ["WHERE", "HAVING"], indicato: "COUNT"),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE prezzo = MAX(prezzo)", messaggio: "misuse of aggregate", titolo: gruppo, contiene: ["WHERE", "query fra parentesi"], nonContiene: ["HAVING"], indicato: "MAX"),
        ErroreTipico(sql: "SELECT nome FROM prodotti HAVING prezzo > 1", messaggio: "HAVING clause on a non-aggregate", titolo: "HAVING senza gruppi", contiene: ["GROUP BY"]),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE ROW_NUMBER() OVER (ORDER BY id) = 1", messaggio: "misuse of window function", titolo: "Funzione finestra nel punto sbagliato", contiene: ["CTE"], indicato: "ROW_NUMBER"),
        ErroreTipico(sql: "INSERT INTO clienti(id, nome, citta) VALUES(1, 'Ada', 'Roma')", messaggio: "UNIQUE constraint failed", titolo: regola, contiene: ["clienti.id esiste già"], consiglio: "constraint failed"),
        ErroreTipico(sql: "INSERT INTO righe VALUES(1, 1, 1, 1)", messaggio: "UNIQUE constraint failed", titolo: regola, contiene: ["righe.ordine_id, righe.prodotto_id"], consiglio: "constraint failed"),
        ErroreTipico(sql: "INSERT INTO clienti(id, nome) VALUES(50, 'Ada')", messaggio: "NOT NULL constraint failed", titolo: regola, contiene: ["clienti.citta deve avere un valore"], consiglio: "constraint failed"),
        ErroreTipico(sql: "UPDATE prodotti SET scorte = -1 WHERE id = 1", messaggio: "CHECK constraint failed", titolo: regola, contiene: ["scorte>=0"], consiglio: "constraint failed"),
        ErroreTipico(sql: "INSERT INTO ordini VALUES(50, 1, '2026-03-10', 'sospeso')", messaggio: "CHECK constraint failed", titolo: regola, contiene: ["'pagato','aperto','annullato'"], consiglio: "constraint failed"),
        ErroreTipico(sql: "INSERT INTO ordini VALUES(50, 99, '2026-03-10', 'pagato')", messaggio: "FOREIGN KEY constraint failed", titolo: regola, contiene: ["la riga citata non esiste"], consiglio: "constraint failed"),
        ErroreTipico(sql: "DELETE FROM clienti WHERE id = 1", messaggio: "FOREIGN KEY constraint failed", titolo: regola, contiene: ["si riferiscono a quella che vuoi eliminare"], consiglio: "constraint failed"),
        ErroreTipico(sql: "BEGIN; BEGIN", messaggio: "cannot start a transaction", titolo: "Una transazione è già aperta", contiene: ["COMMIT o ROLLBACK"], consiglio: "constraint failed"),
        ErroreTipico(sql: "COMMIT", messaggio: "cannot commit", titolo: "Nessuna transazione aperta", contiene: ["BEGIN"]),
        ErroreTipico(sql: "BEGIN; ROLLBACK; ROLLBACK", messaggio: "cannot rollback", titolo: "Nessuna transazione aperta", contiene: ["BEGIN"]),
        ErroreTipico(sql: "CREATE TABLE clienti(id INTEGER)", messaggio: "table clienti already exists", titolo: "Il nome è già usato", contiene: ["clienti", "ripristina"], consiglio: "Risultato inatteso", indicato: "clienti"),
        ErroreTipico(sql: "CREATE VIEW v AS SELECT 1 AS a;\nCREATE VIEW v AS SELECT 2 AS a;", messaggio: "view v already exists", titolo: "Il nome è già usato", contiene: ["chiamato v"], consiglio: "Risultato inatteso", riga: 2),
        ErroreTipico(sql: "CREATE INDEX i ON clienti(nome); CREATE INDEX i ON clienti(citta)", messaggio: "index i already exists", titolo: "Il nome è già usato", contiene: ["chiamato i"], consiglio: "Risultato inatteso"),
        ErroreTipico(sql: "INSERT INTO clienti VALUES(50, 'Ada', 'Roma')", messaggio: "table clienti has 4 columns", titolo: "Numero di valori sbagliato", contiene: ["nomi delle colonne"]),
        ErroreTipico(sql: "INSERT INTO clienti(id, nome, citta) VALUES(50, 'Ada')", messaggio: "2 values for 3 columns", titolo: "Numero di valori sbagliato"),
        ErroreTipico(sql: "INSERT INTO prodotti VALUES('a', 'x', 'y', 1, 1)", messaggio: "datatype mismatch", titolo: "Tipo di valore non adatto", contiene: ["numeri interi"]),
        ErroreTipico(sql: "SELECT nome FROM prodotti UNION SELECT nome, citta FROM clienti", messaggio: "SELECTs to the left and right", titolo: "Le due query non hanno le stesse colonne", contiene: ["stesso numero di colonne"]),
        ErroreTipico(sql: "SELECT nome FROM prodotti ORDER BY 5", messaggio: "1st ORDER BY term out of range", titolo: "ORDER BY non corrisponde al risultato"),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE id IN (SELECT id, cliente_id FROM ordini)", messaggio: "sub-select returns 2 columns", titolo: "La sottoquery restituisce troppe colonne", contiene: ["una sola colonna"]),
        ErroreTipico(sql: "CREATE VIEW v AS SELECT 1 AS a; INSERT INTO v VALUES(1)", messaggio: "cannot modify v because it is a view", titolo: "Una vista non si modifica"),
        ErroreTipico(sql: "SELECT ZEROBLOB(99999999)", messaggio: "string or blob too big", titolo: "Il comando chiede troppe risorse", contiene: ["limiti"]),
    ]

    @Test("Gruppi, vincoli, transazioni e valori", arguments: regole)
    func regola(_ caso: ErroreTipico) throws { try controlla(caso) }

    // MARK: Spiegazioni che oggi fuorviano

    /// Qui la spiegazione afferma qualcosa di falso, oppure manda a cercare nel posto sbagliato.
    static let fuorvianti: [ErroreTipico] = [
        // La tabella esiste: è il prefisso a essere sbagliato.
        ErroreTipico(sql: "SELECT * FROM negozio.prodotti", messaggio: "no such table: negozio.prodotti", nonContiene: ["non c’è una tabella chiamata prodotti", "Forse cercavi prodotti"]),
        // Gli apici nei commenti non contano.
        ErroreTipico(sql: "-- l'elenco dei prodotti cari\nSELECT nome FROM prodotti WHERE prezzo > 10€", messaggio: "unrecognized token", contiene: ["10€"], nonContiene: ["non chiuso"]),
        ErroreTipico(sql: "SELECT nome -- l'elenco\nFROM prodotti WHERE nome = 'Penna", messaggio: "unrecognized token", contiene: ["non chiuso"]),
        // L'apostrofo curvo è dentro il testo: manca l'apice finale.
        ErroreTipico(sql: "SELECT titolo FROM libri WHERE titolo = 'L’isola;", archivio: "biblioteca", messaggio: "unrecognized token", titolo: "Simbolo non riconosciuto", contiene: ["non chiuso"]),
        ErroreTipico(sql: "SELECT id FROM prodotti WHERE nome = \"Penna", messaggio: "unrecognized token", unaFra: ["virgolett", "non chius"], nonContiene: ["non riconosce ."]),
        // Manca una parentesi, non è sbagliato l'ordine.
        ErroreTipico(sql: "SELECT COUNT(* FROM prodotti", messaggio: "near \"FROM\"", unaFra: ["parentesi"], nonContiene: [ordine]),
        ErroreTipico(sql: "SELECT ROUND(prezzo / 100.0, 2 FROM prodotti", messaggio: "near \"FROM\"", unaFra: ["parentesi"], nonContiene: [ordine]),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE id IN (1, 2 ORDER BY nome", messaggio: "near \"ORDER\"", unaFra: ["parentesi"], nonContiene: [ordine]),
        ErroreTipico(sql: "SELECT CASE WHEN id = 1 THEN 'a' ELSE 'b' FROM clienti", messaggio: "near \"FROM\"", unaFra: ["END"], nonContiene: [ordine]),
        ErroreTipico(sql: "SELECT nome FROM clienti c WHERE NOT EXISTS SELECT 1 FROM ordini", messaggio: "near \"SELECT\"", unaFra: ["parentesi"], nonContiene: ["punto e virgola"]),
        ErroreTipico(sql: "WITH t AS SELECT 1 AS a SELECT * FROM t", messaggio: "near \"SELECT\"", unaFra: ["parentesi"], nonContiene: ["punto e virgola"]),
        ErroreTipico(sql: "SELECT nome, SELECT MAX(prezzo) FROM prodotti", messaggio: "near \"SELECT\"", unaFra: ["parentesi"], nonContiene: [virgola]),
        // Togliere la virgola non risolve: DISTINCT va subito dopo SELECT.
        ErroreTipico(sql: "SELECT nome, DISTINCT citta FROM clienti", messaggio: "near \"DISTINCT\"", nonContiene: [virgola]),
        // Una parola riservata usata come nome.
        ErroreTipico(sql: "CREATE TABLE order(id INTEGER)", messaggio: "near \"order\"", unaFra: ["riservat", "parola chiave", "parola di SQL"], nonContiene: [ordine]),
        ErroreTipico(sql: "SELECT nome AS order FROM prodotti", messaggio: "near \"order\"", unaFra: ["riservat", "parola chiave", "parola di SQL"], nonContiene: [ordine]),
        ErroreTipico(sql: "CREATE TABLE b(id INTEGER, group TEXT)", messaggio: "near \"group\"", unaFra: ["riservat", "parola chiave", "parola di SQL"], nonContiene: [virgola]),
        // Non c'è alcun WHERE.
        ErroreTipico(sql: "SELECT MAX(COUNT(*)) FROM prodotti GROUP BY categoria", messaggio: "misuse of aggregate", nonContiene: ["non possono stare in WHERE"]),
        ErroreTipico(sql: "UPDATE prodotti SET scorte = MAX(scorte)", messaggio: "misuse of aggregate", nonContiene: ["non possono stare in WHERE"]),
        ErroreTipico(sql: "SELECT ROW_NUMBER() FROM prodotti", messaggio: "misuse of window function", contiene: ["OVER"]),
        // Non c'è alcuna chiave.
        ErroreTipico(sql: "SELECT nome FROM prodotti LIMIT 'tre'", messaggio: "datatype mismatch", nonContiene: ["INTEGER PRIMARY KEY"]),
        ErroreTipico(sql: "CREATE TABLE \"tabella mia\"(x); CREATE TABLE \"tabella mia\"(x)", messaggio: "table \"tabella mia\" already exists", contiene: ["tabella mia"]),
        // Lo spazio unificatore arriva copiando da una pagina web o premendo Opzione e barra spaziatrice.
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE nome = 'L'isola'", messaggio: "near \"isola\"", contiene: ["'L''isola'"]),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE prezzo > 10,5", messaggio: "near \",\"", contiene: ["10.5"]),
        ErroreTipico(sql: "SELECT nome FROM prodotti WHERE nome LIKE Pen%", messaggio: "incomplete input", contiene: ["LIKE 'Pen%'"]),
        ErroreTipico(sql: "SELECT clienti.nome FROM clienti c", messaggio: "no such column: clienti.nome", contiene: ["si chiama c", "c.nome"]),
        ErroreTipico(sql: "SELECT * FROM WHERE id = 1", messaggio: "near \"WHERE\"", contiene: ["Dopo FROM manca il nome della tabella"], nonContiene: [ordine]),
        ErroreTipico(sql: "SELECT nome FROM prodotti ORDER nome", messaggio: "near \"nome\"", contiene: ["Dopo ORDER manca BY"]),
        ErroreTipico(sql: "SELECT nome\u{A0}FROM prodotti", messaggio: "no such column", unaFra: ["spazio", "invisibil"], nonContiene: ["chiamata nome\u{A0}FROM"]),
    ]

    @Test("La spiegazione non deve mandare fuori strada", arguments: fuorvianti)
    func fuorviante(_ caso: ErroreTipico) throws { try controlla(caso) }

    /// Errori comuni nelle lezioni che ricevono solo il testo generico «Rileggi l'istruzione…».
    static let senzaSpiegazione: [ErroreTipico] = [
        ErroreTipico(sql: "INSERT INTO clienti(id, nome, cita) VALUES(50, 'Ada', 'Roma')", messaggio: "table clienti has no column named cita", contiene: ["cita"], consiglio: "no such column"),
        ErroreTipico(sql: "SELECT nome, ROW_NUMBER() OVER (ORDER BY prezzo) AS pos FROM prodotti WHERE pos = 1", messaggio: "misuse of aliased window function pos", unaFra: ["CTE", "finestra"]),
        ErroreTipico(sql: "SELECT nome FROM prodotti ORDER BY nome UNION SELECT nome FROM clienti", messaggio: "ORDER BY clause should come after UNION", contiene: ["ORDER BY"]),
        ErroreTipico(sql: "INSERT INTO clienti(id, nome, citta) VALUES(50, 'Ada', 'Roma'), (51, 'Ugo')", messaggio: "all VALUES must have the same number of terms", unaFra: ["valori"]),
        ErroreTipico(sql: "CREATE TABLE b(id INTEGER, id TEXT)", messaggio: "duplicate column name: id", contiene: ["id"], unaFra: ["due volte", "ripet", "già", "stesso nome"]),
        ErroreTipico(sql: "CREATE INDEX clienti ON clienti(nome)", messaggio: "there is already a table named clienti", contiene: ["clienti"], unaFra: ["già"]),
        ErroreTipico(sql: "SELECT nome FROM clienti WHERE id = (SELECT id, nome FROM clienti)", messaggio: "row value misused", unaFra: ["colonna"]),
        ErroreTipico(sql: "SELECT categoria FROM prodotti GROUP BY COUNT(*)", messaggio: "aggregate functions are not allowed in the GROUP BY clause", contiene: ["GROUP BY"]),
        ErroreTipico(sql: "DROP VIEW in_corso", messaggio: "no such view: in_corso", contiene: ["in_corso"]),
        ErroreTipico(sql: "DROP INDEX idx_prova", messaggio: "no such index: idx_prova", contiene: ["idx_prova"]),
        ErroreTipico(sql: "ROLLBACK TO prima", messaggio: "no such savepoint: prima", contiene: ["prima"], unaFra: ["SAVEPOINT"]),
    ]

    @Test("Gli errori delle lezioni non ricevono una spiegazione generica", arguments: senzaSpiegazione)
    func nonGenerico(_ caso: ErroreTipico) throws {
        #expect(try caso.spiega().spiegazione.titolo != ErroreTipico.generico)
        try controlla(caso)
    }

    @Test("Senza una posizione la spiegazione non rimanda a un punto segnalato")
    func puntoSegnalato() throws {
        for caso in Self.nomi + Self.scrittura + Self.regole + Self.fuorvianti + Self.senzaSpiegazione {
            let (errore, s) = try caso.spiega()
            if errore.posizione == nil { #expect(!s.spiegazione.contains("punto segnalato"), "\(caso.sql)") }
        }
    }

    // MARK: Posizione

    static let posizioni: [ErroreTipico] = [
        ErroreTipico(sql: "SELECT 'perché 🎉👩‍💻', prezo FROM prodotti", messaggio: "no such column", indicato: "prezo", riga: 1),
        ErroreTipico(sql: "-- così è più chiaro\n\nSELECT nome\nFROM prodotti\nWHERE prezo > 1", messaggio: "no such column", indicato: "prezo", riga: 5),
        ErroreTipico(sql: "SELECT 'riga 1\nriga 2\nriga 3';\nSELCT 1", messaggio: "near \"SELCT\"", indicato: "SELCT", riga: 4),
        ErroreTipico(sql: "/* a\n b */ SELECT 1;\n  SELECT nome FROM prodotti GROUP categoria", messaggio: "near \"categoria\"", indicato: "categoria", riga: 3),
        ErroreTipico(sql: "SELECT 1;\r\nSELECT 2;\r\nSELCT 3", messaggio: "near \"SELCT\"", indicato: "SELCT", riga: 3),
        ErroreTipico(sql: "SELECT nome\r\nFROM prodotti\r\nWHERE prezo > 1", messaggio: "no such column", indicato: "prezo", riga: 3),
    ]

    @Test("Riga e testo evidenziato sono quelli dell'errore", arguments: posizioni)
    func posizione(_ caso: ErroreTipico) throws { try controlla(caso) }

    // MARK: Blocchi, arresti e robustezza

    @Test("Comandi bloccati, query interrotte e tempo scaduto")
    func altriGeneri() throws {
        let spiegatore = SpiegatoreErrori(Materiali.corso)
        let bloccato = try #require(try Materiali.sessione("negozio").esegui("ATTACH 'x' AS y").errore)
        let blocco = spiegatore.spiega(bloccato, sql: "ATTACH 'x' AS y", database: "negozio")
        #expect(blocco.titolo == "Comando non disponibile qui" && blocco.spiegazione.contains("copia di esercitazione"))
        #expect(blocco.messaggioSQLite == "not authorized" && blocco.intervallo == nil)

        func errore(_ genere: ErroreSQL.Genere) -> ErroreSQL {
            ErroreSQL(genere: genere, codice: 9, messaggio: "interrupted", posizione: nil, istruzione: 0, blocco: nil)
        }
        let interrotto = spiegatore.spiega(errore(.interrotto), sql: "SELECT 1", database: nil)
        #expect(interrotto.titolo == "Query interrotta" && interrotto.spiegazione.contains("Il testo è rimasto"))
        let scaduto = spiegatore.spiega(errore(.tempoScaduto), sql: "SELECT 1", database: nil)
        #expect(scaduto.consiglio?.titolo == "Totale troppo alto" && scaduto.spiegazione.contains("ON"))
    }

    @Test("Una sintassi errata non viene attribuita a un altro archivio quando lo scenario è sconosciuto")
    func senzaScenario() throws {
        let sessione = try Materiali.corso.archivi.sessioneVuota()
        for sql in ["SELECT * FROM prodotti", "SELECT nme FROM (SELECT 1 AS nome)", "SELEC 1"] {
            let errore = try #require(sessione.esegui(sql).errore)
            let s = SpiegatoreErrori(Materiali.corso).spiega(errore, sql: sql, database: nil)
            controllaRegoleComuni(errore, s, sql)
            #expect(!s.spiegazione.contains("Negozio"))
        }
    }

    /// Il testo passato può essere cambiato dopo l'esecuzione: la posizione può non esistere più.
    @Test("Una posizione fuori dal testo o a metà di un carattere non blocca l'app")
    func posizioniImpossibili() {
        let spiegatore = SpiegatoreErrori(Materiali.corso)
        for sql in ["", "è", "🎉", "SELECT 'è'", "a\r\nb"] {
            for posizione in 0...40 {
                for messaggio in ["near \"x\": syntax error", "unrecognized token: \"\"", "no such column: ", "no such table: .", "\" already exists", "constraint failed", ""] {
                    let errore = ErroreSQL(genere: .sqlite, codice: 1, messaggio: messaggio, posizione: posizione, istruzione: 0, blocco: nil)
                    let s = spiegatore.spiega(errore, sql: sql, database: "negozio")
                    #expect(!s.titolo.isEmpty && !s.spiegazione.isEmpty)
                    if posizione > sql.utf8.count { #expect(s.riga == nil && s.intervallo == nil) }
                }
            }
        }
    }

    /// Rovina a caso le 152 query del corso: toglie, ripete o scambia un elemento, taglia il testo.
    @Test("Ogni errore ottenuto rovinando le query del corso ha una spiegazione completa", arguments: 1...6)
    func queryRovinate(_ seme: Int) throws {
        var caso = GeneratoreConSeme(UInt64(seme))
        for attivita in Materiali.corso.attivitaSQL {
            var elementi = LettoreSQL.leggi(Materiali.soluzione(attivita.id).sql).map(\.testo)
            let i = Int.random(in: 0..<elementi.count, using: &caso), j = Int.random(in: 0..<elementi.count, using: &caso)
            switch Int.random(in: 0..<5, using: &caso) {
            case 0: elementi.remove(at: i)
            case 1: elementi.insert(elementi[i], at: i)
            case 2: elementi.swapAt(i, j)
            case 3: elementi = Array(elementi.prefix(i))
            default: elementi[i] = String(elementi[i].dropLast())
            }
            let sql = elementi.joined()
            guard let errore = try Materiali.sessione(attivita.database).esegui(sql).errore else { continue }
            controllaRegoleComuni(errore, SpiegatoreErrori(Materiali.corso).spiega(errore, sql: sql, database: attivita.database), sql)
        }
    }

    /// SQLite accetta "Roma" al posto di 'Roma' quando nessuna colonna si chiama così.
    @Test("Un testo fra virgolette doppie viene segnalato, un nome no", arguments: [
        ("SELECT nome FROM clienti WHERE citta = \"Roma\"", ["Roma"]),
        ("SELECT nome FROM clienti WHERE \"citta\" = 'Roma'", []),
        ("SELECT nome FROM clienti c WHERE c.\"citta\" <> \"Roma\"", ["Roma"]),
        ("SELECT nome FROM clienti WHERE citta IN (\"Roma\", 'Bari', \"Torino\")", ["Roma", "Torino"]),
        ("SELECT nome FROM clienti WHERE citta LIKE \"R%\"", ["R%"]),
        ("SELECT nome FROM clienti WHERE nome = \"citta\"", []),
        ("SELECT nome AS \"Nome cliente\" FROM clienti ORDER BY \"Nome cliente\"", []),
        ("WITH x AS (SELECT citta AS \"dove\" FROM clienti) SELECT COUNT(*) FROM x WHERE 'Roma' = \"dove\"", []),
        ("SELECT CASE WHEN scorte = 0 THEN \"finito\" ELSE \"disponibile\" END AS \"stato\" FROM prodotti", ["finito", "disponibile"]),
        ("INSERT INTO clienti (\"id\", \"nome\", citta) VALUES (90, \"Anna\", \"Bari\")", ["Anna", "Bari"]),
        ("UPDATE clienti SET \"citta\" = \"Bari\" WHERE id = 1", ["Bari"]),
        ("SELECT nome FROM clienti WHERE citta = 'il \"centro\"'", []),
    ])
    func virgoletteDoppie(_ sql: String, _ attesi: [String]) throws {
        let esito = try Materiali.sessione("negozio").esegui(sql)
        #expect(esito.errore == nil)
        #expect(esito.istruzioni.flatMap(\.testiFraVirgolette) == attesi)
    }

    /// E04.1 è una lettura, E28.3 una transazione che inserisce righe.
    @Test("Una risposta giusta con le virgolette doppie resta giusta, con un consiglio", arguments: ["E04.1", "E28.3"])
    func virgoletteNellaCorrezione(_ id: String) throws {
        let giusta = Materiali.soluzione(id).sql, conVirgolette = giusta.replacingOccurrences(of: "'", with: "\"")
        #expect(giusta != conVirgolette)
        let esito = try Materiali.valuta(id, conVirgolette)
        #expect(esito.giudizio == .corretta && esito.note.contains { $0.contains("apici singoli") }, "\(esito.note)")
        #expect(try Materiali.valuta(id, giusta).note.allSatisfy { !$0.contains("apici singoli") })
    }

    @Test("Il nome suggerito è vicino a quello scritto")
    func nomeSimile() {
        let tabelle = ["clienti", "prodotti", "ordini", "righe"]
        for (scritto, atteso) in [("cliente", "clienti"), ("CLIENTE", "clienti"), ("clienté", "clienti"), ("ordine", "ordini"), ("riga", "righe"), ("prodotto", "prodotti")] {
            let trovato = SpiegatoreErrori.piuSimile(scritto, tabelle)
            #expect(trovato == atteso || (scritto == "riga" && trovato == nil), "\(scritto): \(trovato ?? "nessuno")")
        }
        // Lo stesso nome non è un suggerimento.
        for scritto in ["", "x", "fatture", "ab", "🎉", "clienti", "CLIENTI"] { #expect(SpiegatoreErrori.piuSimile(scritto, tabelle) == nil, "\(scritto)") }
        #expect(SpiegatoreErrori.piuSimile("clienti", []) == nil)
    }
}

/// Un generatore casuale ripetibile: lo stesso seme produce sempre la stessa sequenza (SplitMix64).
struct GeneratoreConSeme: RandomNumberGenerator {
    private var stato: UInt64
    init(_ seme: UInt64) { stato = seme &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        stato &+= 0x9E37_79B9_7F4A_7C15
        var z = stato
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
