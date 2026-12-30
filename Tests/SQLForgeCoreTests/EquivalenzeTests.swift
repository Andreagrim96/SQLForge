import Foundation
import Testing
@testable import SQLForgeCore

/// Una risposta come la scriverebbe uno studente: attività, SQL e ciò che la distingue.
struct RispostaStudente: CustomTestStringConvertible, Sendable {
    let id: String
    let sql: String
    let nota: String

    init(_ id: String, _ sql: String, _ nota: String) {
        self.id = id
        self.sql = sql
        self.nota = nota
    }

    var testDescription: String { "\(id) • \(nota)" }
}

/// Risposte giuste ma scritte in modo diverso dalla soluzione del corso.
///
/// Rifiutarne una è il danno peggiore per chi studia: qui ogni attività ne ha almeno due.
/// Le funzioni usate esistono tutte in SQLite 3.35, la versione minima dichiarata dal corso.
@Suite("Risposte equivalenti")
struct EquivalenzeTests {
    static let casi: [RispostaStudente] = modulo1 + modulo2 + modulo3 + modulo4
        + modulo5 + modulo6 + modulo7 + modulo8 + esame

    static let daCorreggere = Materiali.corso.attivitaSQL.filter { $0.genere != .esempio }
    static let conPunti = Set(daCorreggere.filter { $0.genere != .esercizio }.map(\.id))

    @Test("Ogni attività ha almeno due formulazioni diverse")
    func copertura() {
        let numero = Dictionary(grouping: Self.casi, by: \.id).mapValues(\.count)
        #expect(Self.daCorreggere.count == 120)
        for attivita in Self.daCorreggere {
            #expect(numero[attivita.id, default: 0] >= 2, "\(attivita.id)")
        }
        let note = Set(Self.daCorreggere.map(\.id))
        let sconosciute = Self.casi.map(\.id).filter { !note.contains($0) }
        #expect(sconosciute.isEmpty)
    }

    @Test("Accettata su entrambe le serie", arguments: casi)
    func accettata(_ risposta: RispostaStudente) throws {
        let esito = try Materiali.valuta(risposta.id, risposta.sql)
        let problemi = esito.riscontri.filter { $0.stato != .soddisfatto }
            .map { "\($0.aspetto.titolo): \($0.spiegazione)" }.joined(separator: " • ")
        #expect(esito.giudizio == .corretta, "\(problemi) — \(risposta.sql)")
        #expect(!esito.modificaEstranea)
        let corrispondono = esito.serie.map(\.corrisponde)
        #expect(corrispondono == [true, true])

        // Nelle prove e nell'esame ogni punto deve essere assegnato dal programma, senza
        // chiedere nulla a chi ha risposto bene.
        guard Self.conPunti.contains(risposta.id) else { return }
        let punti = esito.punti
        let stati = [punti.tabelleELegami, punti.condizioni, punti.tecnica,
                     punti.risultatoIniziale, punti.risultatoVariante]
        #expect(stati == Array(repeating: .soddisfatto, count: 5), "\(punti.motivi)")
    }

    // MARK: Riscritture automatiche delle soluzioni

    /// Cambiamenti che non toccano il significato, applicati fuori dagli apici.
    enum Riscrittura: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case maiuscole, minuscole, commenti, istruzioniVuote

        var testDescription: String { rawValue }

        func applica(_ sql: String) -> String {
            var fuori = true
            var testo = ""
            for c in sql {
                if c == "'" { fuori.toggle() }
                guard fuori, c != "'" else {
                    testo.append(c)
                    continue
                }
                switch self {
                case .maiuscole: testo += c.uppercased()
                case .minuscole: testo += c.lowercased()
                case .commenti: testo += c == " " ? "\n/* nota; con punto e virgola */ -- e un'altra\n" : String(c)
                case .istruzioniVuote: testo.append(c)
                }
            }
            return self == .istruzioniVuote ? "-- risposta\n;" + testo + ";; -- fine" : testo
        }
    }

    @Test("Maiuscole, a capo, commenti e istruzioni vuote non cambiano il giudizio",
          arguments: Riscrittura.allCases, daCorreggere.map(\.id))
    func riscritta(_ forma: Riscrittura, _ id: String) throws {
        let sql = forma.applica(Materiali.soluzione(id).sql)
        let esito = try Materiali.valuta(id, sql)
        let problemi = esito.riscontri.filter { $0.stato != .soddisfatto }.map(\.spiegazione)
        #expect(esito.giudizio == .corretta, "\(problemi) — \(sql)")
        guard Self.conPunti.contains(id) else { return }
        let punti = esito.punti
        let stati = [punti.tabelleELegami, punti.condizioni, punti.tecnica,
                     punti.risultatoIniziale, punti.risultatoVariante]
        #expect(stati == Array(repeating: .soddisfatto, count: 5), "\(punti.motivi)")
    }

    // MARK: Modulo 1

    static let modulo1: [RispostaStudente] = [
        .init("E01.1", "select nome from prodotti", "minuscole, senza punto e virgola"),
        .init("E01.1", """
            SELECT p.nome AS articolo
            FROM prodotti AS p   -- tutto il catalogo
            ORDER BY p.nome;
            """, "alias, commento e ordine facoltativo"),
        .init("E01.2", "SELECT clienti.id, clienti.nome, clienti.citta FROM clienti;", "nomi qualificati"),
        .init("E01.2", "SELECT id AS codice, nome, citta AS \"città\" FROM Clienti ORDER BY citta;", "intestazioni diverse, con accento"),
        .init("E01.3", "SELECT l.titolo, l.anno FROM libri l;", "alias di tabella senza AS"),
        .init("E01.3", """
            /* l'elenco dei libri;
               uno per riga */
            SELECT titolo,
                   anno
            FROM libri
            ORDER BY anno DESC;
            """, "commento con punto e virgola, a capo"),

        .init("E02.1", "SELECT nome, prezzo centesimi FROM prodotti;", "alias senza AS"),
        .init("E02.1", "SELECT p.nome, p.prezzo AS \"centesimi\" FROM prodotti AS p ORDER BY centesimi;", "alias fra virgolette"),
        .init("E02.2", "SELECT genere FROM libri GROUP BY genere;", "GROUP BY al posto di DISTINCT"),
        .init("E02.2", "SELECT genere FROM libri UNION SELECT genere FROM libri;", "UNION elimina le ripetizioni"),
        .init("E02.3", "SELECT area, priorita FROM ticket GROUP BY area, priorita;", "GROUP BY su due colonne"),
        .init("E02.3", "SELECT DISTINCT t.area, t.priorita AS livello FROM ticket t ORDER BY 1, 2;", "nomi qualificati e ordine per posizione"),

        .init("E03.1", "SELECT id, titolo FROM libri ORDER BY 2, 1;", "ordine per posizione"),
        .init("E03.1", "SELECT l.id, l.titolo AS nome FROM libri AS l ORDER BY nome ASC, l.id ASC;", "ordine per alias"),
        .init("E03.1", "SELECT id, titolo FROM libri ORDER BY titolo COLLATE NOCASE, id;", "ordine alfabetico senza maiuscole"),
        .init("E03.2", "WITH c(id, scorte, posto) AS (SELECT id, scorte, ROW_NUMBER() OVER (ORDER BY scorte, id) FROM prodotti) SELECT id, scorte FROM c WHERE posto <= 4 ORDER BY posto;", "posto in classifica, colonne della CTE con un nome"),
        .init("E03.2", "SELECT id, scorte FROM (SELECT id, scorte, ROW_NUMBER() OVER w AS posto FROM prodotti WINDOW w AS (ORDER BY scorte, id)) WHERE posto <= 4 ORDER BY posto;", "posto in classifica, finestra con nome"),
        .init("E03.2", "SELECT p.id, p.scorte FROM prodotti p ORDER BY 2, 1 LIMIT 4 OFFSET 0;", "posizioni e OFFSET"),
        .init("E03.2", """
            SELECT id, scorte
            FROM (SELECT id, scorte, ROW_NUMBER() OVER (ORDER BY scorte, id) AS posto FROM prodotti)
            WHERE posto <= 4
            ORDER BY scorte, id;
            """, "classifica con ROW_NUMBER"),
        .init("E03.2", """
            SELECT id, scorte
            FROM (SELECT id, scorte, ROW_NUMBER() OVER (ORDER BY scorte, id) AS posto FROM prodotti)
            WHERE posto <= 4
            ORDER BY posto;
            """, "ordine per la posizione in classifica, che contiene già lo spareggio"),
        .init("E03.2", "SELECT id, scorte FROM prodotti ORDER BY scorte, id LIMIT 0, 4;", "LIMIT con partenza e quantità"),
        .init("E03.3", "SELECT id, titolo, anno FROM libri ORDER BY 3 DESC, 1 ASC LIMIT 2;", "ordine per posizione"),
        .init("E03.3", """
            WITH recenti AS (SELECT id, titolo, anno FROM libri ORDER BY anno DESC, id LIMIT 2)
            SELECT * FROM recenti ORDER BY anno DESC, id;
            """, "scelta in una CTE"),
        .init("E03.3", "SELECT id, titolo, anno FROM libri ORDER BY -anno, id LIMIT 2;", "segno cambiato al posto di DESC"),

        .init("E04.1", "SELECT c.id, c.nome FROM clienti c WHERE c.citta IN ('Roma');", "IN con un solo valore"),
        .init("E04.1", "SELECT id, nome FROM clienti WHERE NOT citta <> 'Roma' ORDER BY nome;", "doppia negazione"),
        .init("E04.2", "SELECT nome FROM prodotti WHERE prezzo / 100.0 < 5;", "confronto in euro"),
        .init("E04.2", "SELECT nome FROM prodotti WHERE NOT (prezzo >= 5 * 100);", "conversione scritta nel confronto"),
        .init("E04.2", "SELECT nome FROM prodotti WHERE prezzo / 100 < 5;", "divisione intera che qui non cambia le righe"),
        .init("E04.3", "SELECT id, oggetto FROM ticket WHERE priorita != 3 ORDER BY id ASC;", "!= al posto di <>"),
        .init("E04.3", "SELECT t.id, t.oggetto FROM ticket t WHERE t.priorita IN (1, 2) ORDER BY 1;", "le altre due priorità"),

        .init("T1.1", "SELECT l.id, l.titolo FROM libri l WHERE l.anno > 2019 ORDER BY l.anno ASC, l.id ASC;", "confronto stretto con l’anno prima"),
        .init("T1.1", """
            WITH recenti AS (SELECT * FROM libri WHERE NOT anno < 2020)
            SELECT id, titolo FROM recenti ORDER BY anno, 1;
            """, "CTE e negazione"),
        .init("T1.2", "SELECT id, nome FROM prodotti WHERE scorte >= 1 ORDER BY prezzo ASC, id ASC LIMIT 2;", "almeno un pezzo"),
        .init("T1.2", """
            SELECT d.id, d.nome
            FROM (SELECT id, nome, prezzo FROM prodotti WHERE scorte <> 0) AS d
            ORDER BY d.prezzo, d.id
            LIMIT 2;
            """, "filtro in una sottoquery"),
    ]

    // MARK: Modulo 2

    static let modulo2: [RispostaStudente] = [
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' AND prezzo > 300 ORDER BY rowid;", "ordine di rowid"),
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE prezzo / 100.0 > 3 AND categoria IN ('Carta');", "confronto in euro"),
        .init("E05.1", "SELECT nome, prezzo FROM (SELECT * FROM prodotti WHERE categoria = 'Carta') WHERE prezzo >= 301;", "due passaggi"),
        .init("E05.2", "SELECT titolo FROM libri WHERE genere <> 'Romanzo';", "<> al posto di NOT"),
        .init("E05.2", "SELECT l.titolo FROM libri l WHERE l.id NOT IN (SELECT id FROM libri WHERE genere = 'Romanzo');", "esclusione con sottoquery"),
        .init("E05.3", "SELECT id FROM ticket WHERE area IN ('Rete', 'Hardware') AND priorita = 1;", "IN al posto di OR"),
        .init("E05.3", """
            SELECT id FROM ticket WHERE area = 'Rete' AND priorita = 1
            UNION ALL
            SELECT id FROM ticket WHERE area = 'Hardware' AND priorita = 1;
            """, "un elenco per area"),

        .init("E06.1", "SELECT nome, citta FROM clienti WHERE citta = 'Bari' OR citta = 'Torino';", "OR al posto di IN"),
        .init("E06.1", """
            SELECT nome, citta FROM clienti WHERE citta = 'Torino'
            UNION ALL SELECT nome, citta FROM clienti WHERE citta = 'Bari';
            """, "due elenchi accodati"),
        .init("E06.2", "SELECT titolo, anno FROM libri WHERE anno >= 2018 AND anno <= 2022;", "confronti al posto di BETWEEN"),
        .init("E06.2", "SELECT titolo, anno FROM libri WHERE anno > 2017 AND anno < 2023 ORDER BY anno;", "confronti stretti"),
        .init("E06.3", """
            SELECT id, nome FROM prodotti
            WHERE categoria <> 'Carta' AND categoria <> 'Disegno' AND scorte >= 1 AND scorte <= 10
            ORDER BY id;
            """, "confronti separati"),
        .init("E06.3", """
            SELECT p.id, p.nome FROM prodotti p
            WHERE NOT (p.categoria = 'Carta' OR p.categoria = 'Disegno') AND p.scorte > 0 AND p.scorte < 11
            ORDER BY 1;
            """, "NOT davanti a OR"),

        .init("E07.1", "SELECT nome FROM prodotti WHERE substr(nome, 1, 3) = 'Pen';", "SUBSTR al posto di LIKE"),
        .init("E07.1", "SELECT nome FROM prodotti WHERE nome GLOB 'Pen*';", "GLOB al posto di LIKE"),
        .init("E07.2", "SELECT titolo FROM libri WHERE instr(lower(titolo), 'on') > 0;", "INSTR al posto di LIKE"),
        .init("E07.2", "SELECT l.titolo FROM libri l WHERE l.titolo LIKE '%ON%';", "LIKE ignora le maiuscole"),
        .init("E07.3", "SELECT id, nome FROM clienti WHERE LENGTH(nome) = 3 AND nome LIKE '%a';", "lunghezza e finale separati"),
        .init("E07.3", "SELECT id, nome FROM clienti WHERE nome LIKE '%a' AND nome LIKE '___';", "due modelli"),

        .init("E08.1", "SELECT c.id, c.nome FROM clienti AS c WHERE NOT c.email IS NULL;", "negazione di IS NULL"),
        .init("E08.1", "SELECT id, nome FROM clienti EXCEPT SELECT id, nome FROM clienti WHERE email IS NULL;", "differenza fra elenchi"),
        .init("E08.2", "SELECT id, oggetto FROM ticket WHERE tecnico_id IS NULL AND chiusura IS NULL ORDER BY id;", "condizioni invertite"),
        .init("E08.2", """
            SELECT t.id, t.oggetto FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id
            WHERE s.id IS NULL AND t.chiusura IS NULL;
            """, "LEFT JOIN senza corrispondenza"),
        .init("E08.2", """
            SELECT * FROM ticket WHERE id = 4;
            SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND tecnico_id IS NULL;
            """, "prima guarda una riga che conosce"),
        .init("E08.2", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND COALESCE(tecnico_id, 0) = 0;", "COALESCE al posto di IS NULL"),
        .init("E08.3", "SELECT id, IFNULL(email, 'assente') FROM clienti;", "IFNULL, senza alias"),
        .init("E08.3", "SELECT id, CASE WHEN email IS NULL THEN 'assente' ELSE email END AS contatto FROM clienti;", "CASE al posto di COALESCE"),

        .init("T2.1", """
            SELECT id, oggetto FROM ticket
            WHERE chiusura IS NULL AND (priorita = 1 OR priorita = 2) AND oggetto LIKE 'Errore%';
            """, "OR fra parentesi"),
        .init("T2.1", """
            SELECT t.id, t.oggetto FROM ticket t
            WHERE substr(t.oggetto, 1, 6) = 'Errore' AND t.priorita BETWEEN 1 AND 2 AND NOT t.chiusura IS NOT NULL
            ORDER BY t.id;
            """, "SUBSTR, BETWEEN e negazione"),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE (citta = 'Bari' OR citta = 'Milano') AND email IS NULL;", "OR fra parentesi"),
        .init("T2.2", """
            SELECT c.id, c.nome FROM clienti c WHERE c.email IS NULL AND c.citta = 'Milano'
            UNION ALL
            SELECT c.id, c.nome FROM clienti c WHERE c.email IS NULL AND c.citta = 'Bari';
            """, "due elenchi accodati"),
    ]

    // MARK: Modulo 3

    static let modulo3: [RispostaStudente] = [
        .init("E09.1", "SELECT nome, prezzo * 1.0 / 100 AS euro FROM prodotti;", "moltiplicazione per 1.0"),
        .init("E09.1", "SELECT p.nome, ROUND(CAST(p.prezzo AS REAL) / 100, 2) AS euro FROM prodotti p;", "CAST e ROUND superfluo"),
        .init("E09.2", "SELECT id, ROUND(minuti * 1.0 / 60, 2) AS ore FROM interventi;", "moltiplicazione per 1.0"),
        .init("E09.2", """
            WITH durate AS (SELECT id, minuti / 60.0 AS frazione FROM interventi)
            SELECT id, ROUND(frazione, 2) AS ore FROM durate;
            """, "calcolo in una CTE"),
        .init("E09.3", "SELECT id, scorte * prezzo AS valore FROM prodotti ORDER BY 2 DESC, 1 LIMIT 3;", "ordine per posizione"),
        .init("E09.3", """
            SELECT p.id, p.prezzo * p.scorte AS valore FROM prodotti p
            ORDER BY p.prezzo * p.scorte DESC, p.id ASC LIMIT 3;
            """, "calcolo ripetuto in ORDER BY"),

        .init("E10.1", "SELECT titolo, length(titolo) lunghezza FROM libri;", "alias senza AS"),
        .init("E10.1", "SELECT l.titolo, LENGTH(l.titolo) AS lunghezza FROM libri AS l ORDER BY lunghezza DESC;", "ordine facoltativo"),
        .init("E10.2", "SELECT LOWER(oggetto) AS voce FROM ticket WHERE LENGTH(oggetto) >= 12;", "almeno 12 caratteri"),
        .init("E10.2", "SELECT voce FROM (SELECT LOWER(oggetto) AS voce FROM ticket) WHERE LENGTH(voce) > 11;", "filtro sulla colonna calcolata"),
        .init("E10.3", """
            SELECT CASE WHEN email IS NULL THEN nome || ' / n.d.' ELSE nome || ' / ' || email END AS scheda
            FROM clienti;
            """, "CASE al posto di COALESCE"),
        .init("E10.3", "SELECT printf('%s / %s', nome, IFNULL(email, 'n.d.')) AS scheda FROM clienti;", "PRINTF e IFNULL"),

        .init("E11.1", "SELECT id FROM ordini WHERE strftime('%Y-%m', data) = '2026-02';", "anno e mese con STRFTIME"),
        .init("E11.1", "SELECT o.id FROM ordini o WHERE o.data BETWEEN '2026-02-01' AND '2026-02-28';", "BETWEEN fino all’ultimo giorno"),
        .init("E11.1", "SELECT id FROM ordini WHERE data LIKE '2026-02-%';", "prefisso della data"),
        .init("E11.2", "SELECT id, strftime('%Y-%m-%d', scadenza, '+7 days') AS proroga FROM prestiti WHERE NOT reso IS NOT NULL;", "STRFTIME al posto di DATE"),
        .init("E11.2", "SELECT id, date(julianday(scadenza) + 7) AS proroga FROM prestiti WHERE reso IS NULL;", "somma sul giorno giuliano"),
        .init("E11.3", """
            SELECT id, CAST(julianday(chiusura) - julianday(apertura) AS INTEGER) AS giorni
            FROM ticket WHERE chiusura IS NOT NULL;
            """, "giorni come numero intero"),
        .init("E11.3", """
            SELECT id, (strftime('%s', chiusura) - strftime('%s', apertura)) / 86400 AS giorni
            FROM ticket WHERE NOT (chiusura IS NULL);
            """, "secondi divisi per la durata di un giorno"),

        .init("E12.1", "SELECT id, CASE priorita WHEN 1 THEN 'urgente' ELSE 'normale' END AS classe FROM ticket;", "CASE con il campo davanti"),
        .init("E12.1", "SELECT id, IIF(priorita = 1, 'urgente', 'normale') FROM ticket;", "IIF, senza alias"),
        .init("E12.2", """
            SELECT id, CASE WHEN reso IS NULL AND scadenza < '2026-03-10' THEN 'scaduto'
                            WHEN reso IS NULL THEN 'attivo'
                            ELSE 'reso' END AS stato
            FROM prestiti;
            """, "casi in un altro ordine"),
        .init("E12.2", """
            SELECT id, 'reso' AS stato FROM prestiti WHERE reso IS NOT NULL
            UNION ALL SELECT id, 'scaduto' FROM prestiti WHERE reso IS NULL AND julianday(scadenza) < julianday('2026-03-10')
            UNION ALL SELECT id, 'attivo' FROM prestiti WHERE reso IS NULL AND julianday(scadenza) >= julianday('2026-03-10');
            """, "un elenco per ogni stato"),
        .init("E12.3", "SELECT id, CASE WHEN prezzo >= 1000 THEN 'C' WHEN prezzo >= 300 THEN 'B' ELSE 'A' END AS fascia FROM prodotti;", "soglie decrescenti"),
        .init("E12.3", """
            SELECT id, CASE WHEN prezzo < 300 THEN 'A'
                            WHEN prezzo BETWEEN 300 AND 999 THEN 'B'
                            WHEN prezzo >= 1000 THEN 'C' END
            FROM prodotti;
            """, "BETWEEN e tre casi espliciti, senza alias"),

        .init("T3.1", "SELECT id, CASE WHEN reso <= scadenza THEN 'puntuale' ELSE 'tardi' END AS esito FROM prestiti WHERE NOT reso IS NULL;", "caso contrario per primo"),
        .init("T3.1", """
            SELECT p.id, IIF(julianday(p.reso) > julianday(p.scadenza), 'tardi', 'puntuale')
            FROM prestiti p WHERE p.reso IS NOT NULL ORDER BY p.id;
            """, "IIF sui giorni giuliani, senza alias"),
        .init("T3.2", "SELECT UPPER(nome) AS articolo, prezzo / 100.0 * scorte AS euro FROM prodotti WHERE substr(nome, 1, 1) = 'A';", "conversione prima del prodotto"),
        .init("T3.2", """
            SELECT upper(p.nome) articolo, ROUND(p.prezzo * p.scorte / 100.0, 2) euro
            FROM prodotti p WHERE p.nome LIKE 'a%' ORDER BY articolo;
            """, "alias senza AS e ROUND superfluo"),
        .init("T3.2", "SELECT UPPER(nome) AS articolo, prezzo * scorte * 0.01 AS euro FROM prodotti WHERE UPPER(nome) LIKE 'A%';", "per 0.01 al posto di diviso 100.0"),
    ]

    // MARK: Modulo 4

    static let modulo4: [RispostaStudente] = [
        .init("E13.1", "SELECT COUNT(*) - COUNT(reso) AS aperti FROM prestiti;", "differenza fra conteggi"),
        .init("E13.1", "SELECT SUM(CASE WHEN reso IS NULL THEN 1 ELSE 0 END) AS aperti FROM prestiti;", "somma di indicatori"),
        .init("E13.2", "SELECT MIN(prezzo) AS minimo, MAX(prezzo) AS massimo, SUM(prezzo) * 1.0 / COUNT(*) AS media FROM prodotti;", "media calcolata a mano"),
        .init("E13.2", """
            SELECT (SELECT prezzo FROM prodotti ORDER BY prezzo LIMIT 1) AS minimo,
                   (SELECT prezzo FROM prodotti ORDER BY prezzo DESC LIMIT 1) AS massimo,
                   (SELECT AVG(prezzo) FROM prodotti) AS media;
            """, "tre sottoquery scalari"),
        .init("E13.3", """
            SELECT SUM(tempo) AS totale, COUNT(*) AS serviti
            FROM (SELECT ticket_id, SUM(minuti) AS tempo FROM interventi GROUP BY ticket_id);
            """, "prima un totale per ticket"),
        .init("E13.3", """
            SELECT (SELECT SUM(minuti) FROM interventi) AS totale,
                   (SELECT COUNT(*) FROM ticket t WHERE EXISTS (SELECT 1 FROM interventi i WHERE i.ticket_id = t.id)) AS serviti;
            """, "EXISTS al posto di COUNT(DISTINCT)"),

        .init("E14.1", "SELECT stato, COUNT(id) AS quanti FROM ordini GROUP BY stato ORDER BY 1;", "COUNT(id) e ordine per posizione"),
        .init("E14.1", "SELECT DISTINCT stato, COUNT(*) OVER (PARTITION BY stato) AS quanti FROM ordini ORDER BY stato;", "finestra al posto del gruppo"),
        .init("E14.1", "SELECT stato AS 'stato', COUNT(id) AS 'quanti' FROM ordini GROUP BY 1 ORDER BY 1;", "alias fra apici"),
        .init("E14.2", "SELECT area, priorita, COUNT(id) AS n FROM ticket GROUP BY 1, 2;", "gruppi per posizione"),
        .init("E14.2", "SELECT t.area, t.priorita, SUM(1) AS n FROM ticket t GROUP BY t.priorita, t.area ORDER BY n;", "chiavi del gruppo invertite"),
        .init("E14.3", """
            SELECT substr(data, 1, 7) AS mese, COUNT(*) AS n FROM ordini
            WHERE stato = 'pagato' GROUP BY mese ORDER BY 1;
            """, "SUBSTR al posto di STRFTIME"),
        .init("E14.3", """
            WITH pagati AS (SELECT strftime('%Y-%m', data) AS periodo FROM ordini WHERE stato = 'pagato')
            SELECT periodo, COUNT(*) AS n FROM pagati GROUP BY periodo ORDER BY periodo ASC;
            """, "CTE e un altro nome per il mese"),

        .init("E15.1", "SELECT genere, COUNT(id) AS n FROM libri GROUP BY genere HAVING n > 1;", "HAVING sull’alias"),
        .init("E15.1", "SELECT genere, n FROM (SELECT genere, COUNT(*) AS n FROM libri GROUP BY genere) WHERE n >= 2;", "WHERE sul risultato raggruppato"),
        .init("E15.2", "SELECT o.cliente_id, COUNT(o.id) AS n FROM ordini o WHERE o.stato IN ('pagato') GROUP BY o.cliente_id HAVING COUNT(o.id) > 1;", "più di uno"),
        .init("E15.2", """
            WITH pagati AS (SELECT cliente_id, COUNT(*) AS n FROM ordini WHERE stato = 'pagato' GROUP BY cliente_id)
            SELECT * FROM pagati WHERE n >= 2;
            """, "CTE e WHERE"),
        .init("E15.3", "SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria HAVING pezzi < 20 ORDER BY 2, 1;", "alias in HAVING, ordine per posizione"),
        .init("E15.3", """
            WITH totali AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria)
            SELECT categoria, pezzi FROM totali WHERE NOT pezzi >= 20 ORDER BY pezzi ASC, categoria ASC;
            """, "CTE e WHERE"),

        .init("E16.1", "SELECT citta, COUNT(*) - COUNT(email) AS mancanti FROM clienti GROUP BY citta;", "differenza fra conteggi"),
        .init("E16.1", "SELECT citta, COUNT(*) FILTER (WHERE email IS NULL) AS mancanti FROM clienti GROUP BY citta;", "FILTER al posto di CASE"),
        .init("E16.2", "SELECT ROUND(COUNT(reso) * 100.0 / COUNT(*), 1) AS percentuale FROM prestiti;", "senza NULLIF"),
        .init("E16.2", "SELECT ROUND(AVG(CASE WHEN reso IS NULL THEN 0 ELSE 100.0 END), 1) AS percentuale FROM prestiti;", "media di indicatori"),
        .init("E16.2", "SELECT ROUND(AVG(reso IS NOT NULL) * 100, 1) AS percentuale FROM prestiti;", "media di un confronto"),
        .init("E16.3", """
            SELECT area, COUNT(id) AS n, COUNT(CASE WHEN priorita = 1 AND chiusura IS NULL THEN 1 END) AS critici
            FROM ticket GROUP BY area;
            """, "COUNT su CASE senza ELSE"),
        .init("E16.3", """
            SELECT t.area, COUNT(*) AS n,
                   (SELECT COUNT(*) FROM ticket u WHERE u.area = t.area AND u.priorita = 1 AND u.chiusura IS NULL) AS critici
            FROM ticket t GROUP BY t.area;
            """, "sottoquery correlata"),

        .init("T4.1", """
            SELECT area, COUNT(*) - COUNT(chiusura) AS n FROM ticket
            GROUP BY area HAVING COUNT(*) - COUNT(chiusura) >= 2 ORDER BY area;
            """, "differenza fra conteggi, senza WHERE"),
        .init("T4.1", """
            SELECT area, n FROM (SELECT area, COUNT(id) AS n FROM ticket WHERE chiusura IS NULL GROUP BY area)
            WHERE n > 1 ORDER BY 1;
            """, "filtro sul risultato raggruppato"),
        .init("T4.2", "SELECT categoria, ROUND(AVG(CASE WHEN scorte = 0 THEN 100.0 ELSE 0 END), 1) AS pct FROM prodotti GROUP BY categoria;", "media di indicatori"),
        .init("T4.2", """
            SELECT p.categoria, ROUND(COALESCE(e.n, 0) * 100.0 / COUNT(*), 1) AS pct
            FROM prodotti p
            LEFT JOIN (SELECT categoria, COUNT(*) AS n FROM prodotti WHERE scorte = 0 GROUP BY categoria) e
              ON e.categoria = p.categoria
            GROUP BY p.categoria ORDER BY pct DESC;
            """, "esauriti contati a parte"),
        .init("T4.2", "SELECT categoria, ROUND(AVG(scorte = 0) * 100, 1) AS pct FROM prodotti GROUP BY categoria;", "media di un confronto"),
    ]

    // MARK: Modulo 5

    static let modulo5: [RispostaStudente] = [
        .init("E17.1", "SELECT o.id, c.citta FROM clienti c, ordini o WHERE o.cliente_id = c.id AND o.stato = 'pagato';", "legame scritto in WHERE"),
        .init("E17.1", """
            SELECT id, (SELECT citta FROM clienti WHERE clienti.id = ordini.cliente_id) AS citta
            FROM ordini WHERE stato = 'pagato';
            """, "sottoquery al posto di JOIN"),
        .init("E17.2", """
            SELECT prestiti.id, libri.titolo FROM libri
            INNER JOIN prestiti ON prestiti.libro_id = libri.id AND prestiti.reso IS NULL;
            """, "tabelle invertite e filtro in ON"),
        .init("E17.2", """
            WITH aperti AS (SELECT id, libro_id FROM prestiti WHERE reso IS NULL)
            SELECT a.id, l.titolo FROM aperti a JOIN libri l ON a.libro_id = l.id;
            """, "prima gli aperti in una CTE"),
        .init("E17.3", "SELECT t.id, t.oggetto, s.nome FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id WHERE s.id IS NOT NULL;", "LEFT JOIN con filtro"),
        .init("E17.3", """
            SELECT id, oggetto, (SELECT s.nome FROM tecnici s WHERE s.id = ticket.tecnico_id) AS tecnico
            FROM ticket WHERE tecnico_id IS NOT NULL;
            """, "sottoquery al posto di JOIN"),

        .init("E18.1", "SELECT id, nome FROM clienti WHERE id NOT IN (SELECT cliente_id FROM ordini);", "NOT IN"),
        .init("E18.1", "SELECT c.id, c.nome FROM clienti c WHERE NOT EXISTS (SELECT 1 FROM ordini o WHERE o.cliente_id = c.id);", "NOT EXISTS"),
        .init("E18.1", """
            SELECT c.id, c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id
            GROUP BY c.id, c.nome HAVING COUNT(o.id) = 0;
            """, "gruppi con conteggio zero"),
        .init("E18.2", "SELECT l.id, (SELECT COUNT(*) FROM prestiti p WHERE p.lettore_id = l.id) AS n FROM lettori l;", "conteggio correlato"),
        .init("E18.2", """
            WITH usi AS (SELECT lettore_id, COUNT(*) AS quanti FROM prestiti GROUP BY lettore_id)
            SELECT l.id, COALESCE(u.quanti, 0) AS n FROM lettori l LEFT JOIN usi u ON u.lettore_id = l.id;
            """, "conteggi preparati in una CTE"),
        .init("E18.3", """
            SELECT s.id, COUNT(CASE WHEN t.chiusura IS NULL THEN t.id END) AS aperti
            FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id GROUP BY s.id;
            """, "condizione dentro COUNT"),
        .init("E18.3", """
            SELECT s.id, COUNT(a.id) AS aperti
            FROM tecnici s LEFT JOIN (SELECT id, tecnico_id FROM ticket WHERE chiusura IS NULL) a ON a.tecnico_id = s.id
            GROUP BY s.id;
            """, "LEFT JOIN con i soli aperti"),

        .init("E19.1", """
            SELECT p.id, l.nome, b.titolo FROM libri b
            JOIN prestiti p ON p.libro_id = b.id JOIN lettori l ON l.id = p.lettore_id
            WHERE b.genere = 'Giallo';
            """, "si parte dai libri"),
        .init("E19.1", """
            SELECT p.id, (SELECT l.nome FROM lettori l WHERE l.id = p.lettore_id) AS lettore, b.titolo
            FROM prestiti p JOIN (SELECT id, titolo FROM libri WHERE genere = 'Giallo') b ON b.id = p.libro_id;
            """, "sottoquery per il nome"),
        .init("E19.2", """
            SELECT o.id, p.nome, r.qta FROM ordini o, righe r, prodotti p
            WHERE r.ordine_id = o.id AND p.id = r.prodotto_id AND o.stato = 'pagato';
            """, "legami scritti in WHERE"),
        .init("E19.2", """
            SELECT r.ordine_id, p.nome, r.qta FROM righe r JOIN prodotti p ON p.id = r.prodotto_id
            WHERE r.ordine_id IN (SELECT id FROM ordini WHERE stato = 'pagato');
            """, "IN al posto del terzo JOIN"),
        .init("E19.3", """
            SELECT t.tecnico_id, SUM(i.minuti) AS minuti FROM ticket t JOIN interventi i ON i.ticket_id = t.id
            WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id;
            """, "la chiave esterna basta: tecnici non serve"),
        .init("E19.3", """
            WITH tempi AS (SELECT ticket_id, SUM(minuti) AS m FROM interventi GROUP BY ticket_id)
            SELECT s.id, SUM(tempi.m) AS minuti FROM tecnici s
            JOIN ticket t ON t.tecnico_id = s.id JOIN tempi ON tempi.ticket_id = t.id GROUP BY s.id;
            """, "totali per ticket in una CTE"),

        .init("E20.1", "SELECT SUM(qta * unitario) AS cent FROM righe WHERE ordine_id IN (SELECT id FROM ordini WHERE stato = 'pagato');", "IN al posto di JOIN"),
        .init("E20.1", """
            SELECT SUM(totale) AS cent FROM (
                SELECT o.id, SUM(r.unitario * r.qta) AS totale FROM righe r JOIN ordini o ON o.id = r.ordine_id
                WHERE o.stato = 'pagato' GROUP BY o.id);
            """, "somma dei totali per ordine"),
        .init("E20.2", """
            SELECT o.cliente_id, SUM(r.qta * r.unitario) AS cent FROM righe r JOIN ordini o ON o.id = r.ordine_id
            WHERE o.stato = 'pagato' GROUP BY 1 ORDER BY SUM(r.qta * r.unitario) DESC, 1 ASC;
            """, "posizioni e somma ripetuta in ORDER BY"),
        .init("E20.2", """
            WITH totali AS (SELECT ordine_id, SUM(qta * unitario) AS importo FROM righe GROUP BY ordine_id)
            SELECT o.cliente_id, SUM(t.importo) AS cent FROM ordini o JOIN totali t ON t.ordine_id = o.id
            WHERE o.stato = 'pagato' GROUP BY o.cliente_id ORDER BY cent DESC, o.cliente_id;
            """, "totali per ordine in una CTE"),
        .init("E20.2", """
            WITH incassi AS (
                SELECT o.cliente_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id
                WHERE o.stato = 'pagato' GROUP BY o.cliente_id),
            classifica AS (
                SELECT cliente_id, cent, ROW_NUMBER() OVER (ORDER BY cent DESC, cliente_id) AS posto FROM incassi)
            SELECT cliente_id, cent FROM classifica ORDER BY posto;
            """, "ordine per la posizione in classifica, che contiene già lo spareggio"),
        .init("E20.3", """
            SELECT p.categoria, COUNT(DISTINCT r.ordine_id) AS n, SUM(r.qta) AS pezzi
            FROM prodotti p JOIN righe r ON r.prodotto_id = p.id
            WHERE r.ordine_id IN (SELECT id FROM ordini WHERE stato = 'pagato') GROUP BY p.categoria;
            """, "ordini contati sulla chiave esterna"),
        .init("E20.3", """
            WITH vendute AS (
                SELECT p.categoria, o.id AS ordine, SUM(r.qta) AS pezzi
                FROM righe r JOIN ordini o ON o.id = r.ordine_id JOIN prodotti p ON p.id = r.prodotto_id
                WHERE o.stato = 'pagato' GROUP BY p.categoria, o.id)
            SELECT categoria, COUNT(*) AS n, SUM(pezzi) AS pezzi FROM vendute GROUP BY categoria;
            """, "prima una riga per categoria e ordine"),
        .init("E20.3", """
            SELECT * FROM ordini WHERE cliente_id = 1;
            SELECT p.categoria, COUNT(DISTINCT o.id) AS n, SUM(r.qta) AS pezzi
            FROM ordini o JOIN righe r ON r.ordine_id = o.id JOIN prodotti p ON p.id = r.prodotto_id
            WHERE o.stato = 'pagato' GROUP BY p.categoria;
            """, "parte dal cliente 1, come consiglia il ripasso di M5"),

        .init("T5.1", "SELECT b.id, b.titolo, (SELECT COUNT(*) FROM prestiti p WHERE p.libro_id = b.id AND p.reso IS NULL) AS n FROM libri b;", "conteggio correlato"),
        .init("T5.1", """
            SELECT b.id, b.titolo, COUNT(CASE WHEN p.reso IS NULL THEN p.id END) AS n
            FROM libri b LEFT JOIN prestiti p ON p.libro_id = b.id GROUP BY b.id;
            """, "condizione dentro COUNT"),
        .init("T5.1", """
            WITH aperti AS (SELECT libro_id, COUNT(*) AS quanti FROM prestiti WHERE reso IS NULL GROUP BY libro_id)
            SELECT l.id, l.titolo, COALESCE(a.quanti, 0) AS n FROM libri l LEFT JOIN aperti a ON a.libro_id = l.id ORDER BY 1;
            """, "conteggi preparati in una CTE"),
        .init("T5.1", """
            SELECT b.id, b.titolo, COUNT(p.id) AS n
            FROM libri b LEFT JOIN (SELECT * FROM prestiti WHERE reso IS NULL) p ON b.id = p.libro_id
            GROUP BY b.id, b.titolo;
            """, "prestiti aperti in una sottoquery"),
        .init("T5.2", """
            SELECT citta, SUM(qta * unitario) AS cent FROM clienti, ordini, righe
            WHERE ordini.cliente_id = clienti.id AND righe.ordine_id = ordini.id AND stato = 'pagato'
            GROUP BY citta ORDER BY 2 DESC, 1;
            """, "legami scritti in WHERE"),
        .init("T5.2", """
            WITH incassi AS (SELECT o.cliente_id, SUM(r.qta * r.unitario) AS importo FROM ordini o
                             JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.cliente_id)
            SELECT c.citta, SUM(i.importo) AS cent FROM incassi i JOIN clienti c ON c.id = i.cliente_id
            GROUP BY c.citta ORDER BY cent DESC, c.citta ASC;
            """, "prima l’incasso per cliente"),
    ]

    // MARK: Modulo 6

    static let modulo6: [RispostaStudente] = [
        .init("E21.1", "SELECT l.titolo FROM libri l WHERE NOT EXISTS (SELECT 1 FROM libri x WHERE x.anno > l.anno);", "nessun libro più recente"),
        .init("E21.1", "SELECT titolo FROM (SELECT titolo, RANK() OVER (ORDER BY anno DESC) AS posto FROM libri) WHERE posto = 1;", "RANK al posto di MAX"),
        .init("E21.1", "WITH ultimo AS (SELECT MAX(anno) AS anno FROM libri) SELECT l.titolo FROM libri l JOIN ultimo u ON u.anno = l.anno;", "JOIN con l’anno massimo"),
        .init("E21.2", "SELECT id, minuti FROM (SELECT id, minuti, AVG(minuti) OVER () AS media FROM interventi) WHERE minuti > media;", "media con finestra"),
        .init("E21.2", "WITH m AS (SELECT AVG(minuti) AS media FROM interventi) SELECT i.id, i.minuti FROM interventi i CROSS JOIN m WHERE i.minuti > m.media;", "media in una CTE"),
        .init("E21.3", "SELECT c.id, c.nome FROM clienti c WHERE c.id IN (SELECT o.cliente_id FROM ordini o WHERE o.stato = 'aperto') ORDER BY c.id;", "nomi qualificati"),
        .init("E21.3", """
            WITH aperti AS (SELECT DISTINCT cliente_id FROM ordini WHERE stato = 'aperto')
            SELECT id, nome FROM clienti WHERE id IN (SELECT cliente_id FROM aperti);
            """, "IN su una CTE"),
        .init("E21.3", """
            WITH aperti AS (SELECT cliente_id FROM ordini WHERE stato = 'aperto')
            SELECT id, nome FROM clienti WHERE id IN aperti;
            """, "IN seguito dal nome della CTE"),

        .init("E22.1", "SELECT id, titolo FROM libri WHERE id NOT IN (SELECT libro_id FROM prestiti);", "NOT IN"),
        .init("E22.1", "SELECT b.id, b.titolo FROM libri b LEFT JOIN prestiti p ON p.libro_id = b.id WHERE p.id IS NULL;", "LEFT JOIN senza corrispondenza"),
        .init("E22.2", "SELECT s.id, s.nome FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id WHERE t.id IS NULL;", "LEFT JOIN senza corrispondenza"),
        .init("E22.2", "SELECT id, nome FROM tecnici WHERE id NOT IN (SELECT tecnico_id FROM ticket WHERE tecnico_id IS NOT NULL);", "NOT IN senza i NULL"),
        .init("E22.2", """
            SELECT 1 FROM ticket t WHERE t.tecnico_id = 5;
            SELECT s.id, s.nome FROM tecnici s WHERE NOT EXISTS (SELECT 1 FROM ticket t WHERE t.tecnico_id = s.id);
            """, "prova con un id fisso, come consiglia il ripasso di M6"),
        .init("E22.3", """
            SELECT id, nome FROM clienti
            WHERE id IN (SELECT cliente_id FROM ordini) AND id NOT IN (SELECT cliente_id FROM ordini WHERE stato = 'pagato');
            """, "IN e NOT IN"),
        .init("E22.3", """
            SELECT c.id, c.nome FROM clienti c JOIN ordini o ON o.cliente_id = c.id
            GROUP BY c.id, c.nome HAVING SUM(CASE WHEN o.stato = 'pagato' THEN 1 ELSE 0 END) = 0;
            """, "gruppi senza pagati"),

        .init("E23.1", "SELECT citta FROM lettori WHERE id IN (1, 2, 3) UNION SELECT citta FROM lettori WHERE id > 3;", "id fino a 3 elencati"),
        .init("E23.1", "SELECT citta FROM lettori WHERE id = 1 OR id = 2 OR id = 3 UNION SELECT citta FROM lettori WHERE id >= 4;", "id fino a 3 con OR"),
        .init("E23.1", "SELECT citta FROM lettori WHERE id > 3 UNION SELECT citta FROM lettori WHERE id < 4 ORDER BY citta;", "elenchi invertiti e confronti stretti"),
        .init("E23.1", "SELECT l.citta AS luogo FROM lettori l WHERE l.id BETWEEN 1 AND 3 UNION SELECT l.citta FROM lettori l WHERE NOT l.id < 4;", "BETWEEN e negazione"),
        .init("E23.2", "SELECT cliente_id FROM ordini WHERE stato = 'aperto' UNION ALL SELECT cliente_id FROM ordini WHERE stato = 'pagato';", "elenchi invertiti"),
        .init("E23.2", """
            SELECT p.cliente_id AS cliente FROM ordini p WHERE p.stato IN ('pagato')
            UNION ALL
            SELECT a.cliente_id FROM ordini a WHERE a.stato LIKE 'aperto'
            ORDER BY 1;
            """, "alias e ordine facoltativo"),
        .init("E23.3", "SELECT t.id FROM ticket t EXCEPT SELECT i.ticket_id FROM interventi i ORDER BY 1;", "alias e ordine facoltativo"),
        .init("E23.3", "SELECT id FROM ticket EXCEPT SELECT t.id FROM ticket t JOIN interventi i ON i.ticket_id = t.id;", "JOIN nel secondo elenco"),

        .init("E24.1", """
            WITH tempi (ticket, minuti) AS (SELECT ticket_id, SUM(minuti) FROM interventi GROUP BY ticket_id)
            SELECT MAX(minuti) AS massimo FROM tempi;
            """, "nomi delle colonne nella CTE"),
        .init("E24.1", """
            WITH tempi AS (SELECT ticket_id, SUM(minuti) AS totale FROM interventi GROUP BY ticket_id)
            SELECT totale AS massimo FROM tempi ORDER BY totale DESC LIMIT 1;
            """, "primo della classifica al posto di MAX"),
        .init("E24.2", """
            WITH usi AS (SELECT lettore_id, COUNT(*) AS n FROM prestiti GROUP BY lettore_id),
                 media AS (SELECT AVG(n) AS valore FROM usi)
            SELECT usi.lettore_id, usi.n FROM usi, media WHERE usi.n > media.valore;
            """, "due CTE"),
        .init("E24.2", """
            WITH usi AS (SELECT lettore_id, COUNT(*) AS n, AVG(COUNT(*)) OVER () AS media FROM prestiti GROUP BY lettore_id)
            SELECT lettore_id, n FROM usi WHERE n > media;
            """, "media con finestra"),
        .init("E24.3", """
            WITH vendite AS (
                SELECT ordine_id, SUM(qta * unitario) AS cent FROM righe
                WHERE ordine_id IN (SELECT id FROM ordini WHERE stato = 'pagato') GROUP BY ordine_id)
            SELECT ROUND(AVG(cent), 2) AS media FROM vendite;
            """, "IN al posto di JOIN"),
        .init("E24.3", """
            WITH pagati AS (SELECT id FROM ordini WHERE stato = 'pagato'),
                 totali AS (SELECT r.ordine_id, SUM(r.qta * r.unitario) AS cent
                            FROM righe r JOIN pagati p ON p.id = r.ordine_id GROUP BY r.ordine_id)
            SELECT ROUND(SUM(cent) * 1.0 / COUNT(*), 2) AS media FROM totali;
            """, "media calcolata a mano"),

        .init("T6.1", """
            SELECT id, oggetto FROM ticket
            WHERE NOT EXISTS (SELECT * FROM interventi WHERE interventi.ticket_id = ticket.id) AND chiusura IS NULL
            ORDER BY id;
            """, "senza alias"),
        .init("T6.1", """
            WITH aperti AS (SELECT id, oggetto FROM ticket WHERE chiusura IS NULL)
            SELECT a.id, a.oggetto FROM aperti a WHERE NOT EXISTS (SELECT 1 FROM interventi i WHERE i.ticket_id = a.id);
            """, "prima gli aperti in una CTE"),
        .init("T6.2", """
            WITH tot AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria),
                 media AS (SELECT AVG(pezzi) AS valore FROM tot)
            SELECT tot.categoria, tot.pezzi FROM tot JOIN media ON tot.pezzi > media.valore;
            """, "due CTE"),
        .init("T6.2", """
            WITH tot AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria),
                 confronto AS (SELECT categoria, pezzi, AVG(pezzi) OVER () AS media FROM tot)
            SELECT categoria, pezzi FROM confronto WHERE pezzi > media ORDER BY categoria;
            """, "media con finestra"),
        .init("T6.2", """
            WITH tot AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria)
            SELECT categoria, pezzi FROM tot WHERE pezzi > (SELECT SUM(pezzi) * 1.0 / COUNT(*) FROM tot);
            """, "media calcolata a mano"),
    ]

    // MARK: Modulo 7

    static let modulo7: [RispostaStudente] = [
        .init("E25.1", "INSERT INTO clienti VALUES (91, 'Dario', 'Genova', NULL);", "tutte le colonne, NULL esplicito"),
        .init("E25.1", "INSERT INTO clienti (citta, nome, id) VALUES ('Genova', 'Dario', 91);", "colonne in un altro ordine"),
        .init("E25.1", """
            SELECT * FROM clienti WHERE id = 91;
            INSERT INTO clienti (id, nome, citta, email) SELECT 91, 'Dario', 'Genova', NULL;
            SELECT * FROM clienti WHERE id = 91;
            """, "controllo prima e dopo, come insegna L25"),
        .init("E25.2", "INSERT INTO libri VALUES (91, 'L''isola', 'Romanzo', 2026);", "senza elenco delle colonne"),
        .init("E25.2", "insert into libri (titolo, genere, anno, id) values ('L' || char(39) || 'isola', 'Romanzo', 2026, 91);", "apostrofo con CHAR"),
        .init("E25.3", "INSERT INTO interventi VALUES (91, 4, 25);", "senza elenco delle colonne"),
        .init("E25.3", "INSERT INTO interventi (id, ticket_id, minuti) SELECT 91, id, 25 FROM ticket WHERE id = 4;", "solo se il ticket esiste"),

        .init("E26.1", "UPDATE clienti SET email = 'bruno@example.org' WHERE clienti.id IN (2);", "IN con un solo valore"),
        .init("E26.1", """
            SELECT * FROM clienti WHERE id = 2;
            BEGIN;
            UPDATE clienti SET email = 'bruno@example.org' WHERE id = 2;
            COMMIT;
            SELECT * FROM clienti WHERE id = 2;
            """, "in transazione, con controllo prima e dopo"),
        .init("E26.2", "UPDATE prodotti SET scorte = 3 WHERE scorte = 0;", "zero più tre fa tre"),
        .init("E26.2", "UPDATE prodotti SET scorte = scorte + 3 WHERE id IN (SELECT id FROM prodotti WHERE scorte = 0);", "sottoquery per scegliere le righe"),
        .init("E26.2", """
            SELECT id, scorte FROM prodotti WHERE scorte = 0;
            UPDATE prodotti SET scorte = scorte + 3 WHERE scorte = 0;
            SELECT id, scorte FROM prodotti WHERE id IN (2, 6);
            """, "rilettura degli id annotati, come consiglia il ripasso di M7"),
        .init("E26.3", "UPDATE ticket SET tecnico_id = 5 WHERE tecnico_id IS NULL AND chiusura IS NULL AND priorita = 1;", "condizioni in un altro ordine"),
        .init("E26.3", """
            UPDATE ticket SET tecnico_id = 5
            WHERE id IN (SELECT id FROM ticket WHERE priorita < 2 AND COALESCE(chiusura, tecnico_id) IS NULL);
            """, "sottoquery per scegliere le righe"),
        .init("E26.3", """
            SELECT * FROM ticket WHERE id = 9;
            UPDATE ticket SET tecnico_id = 5 WHERE priorita = 1 AND chiusura IS NULL AND tecnico_id IS NULL;
            """, "prima guarda una riga che conosce"),
        .init("E26.3", """
            -- prima BEGIN, poi ROLLBACK; id = 99, date('now')
            UPDATE ticket SET tecnico_id = 5 /* WHERE id = 9 */
            WHERE priorita = 1 AND chiusura IS NULL AND tecnico_id IS NULL;
            """, "parole chiave e numeri nei commenti"),

        .init("E27.1", "DELETE FROM clienti WHERE id = 8 AND id NOT IN (SELECT cliente_id FROM ordini);", "NOT IN"),
        .init("E27.1", "DELETE FROM clienti WHERE id = 8 AND (SELECT COUNT(*) FROM ordini o WHERE o.cliente_id = clienti.id) = 0;", "conteggio uguale a zero"),
        .init("E27.2", "DELETE FROM interventi WHERE interventi.id = 3;", "nome qualificato"),
        .init("E27.2", """
            SELECT * FROM interventi WHERE id = 3;
            DELETE FROM interventi WHERE id = 3;
            SELECT COUNT(*) FROM interventi;
            """, "controllo prima e dopo, come insegna L27"),
        .init("E27.3", "DELETE FROM libri WHERE id NOT IN (SELECT libro_id FROM prestiti);", "NOT IN"),
        .init("E27.3", """
            DELETE FROM libri
            WHERE id IN (SELECT l.id FROM libri l LEFT JOIN prestiti p ON p.libro_id = l.id WHERE p.id IS NULL);
            """, "LEFT JOIN senza corrispondenza"),
        .init("E27.3", """
            DELETE FROM libri WHERE id NOT IN (SELECT libro_id FROM prestiti);
            SELECT id, titolo FROM libri WHERE id IN (6, 8);
            """, "controllo che gli id annotati siano spariti"),

        .init("E28.1", """
            BEGIN TRANSACTION;
            UPDATE prodotti SET scorte = 10 + scorte WHERE id = 3;
            SELECT p.scorte AS durante FROM prodotti p WHERE p.id = 3;
            ROLLBACK TRANSACTION;
            """, "TRANSACTION scritto per esteso"),
        .init("E28.1", """
            PRAGMA foreign_keys = ON;
            SELECT scorte FROM prodotti WHERE id = 3;
            BEGIN IMMEDIATE;
            UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3;
            SELECT scorte FROM prodotti WHERE id = 3;
            ROLLBACK;
            SELECT scorte FROM prodotti WHERE id = 3;
            """, "letture prima, durante e dopo"),
        .init("E28.2", "BEGIN TRANSACTION; UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3; END;", "END al posto di COMMIT"),
        .init("E28.2", """
            BEGIN IMMEDIATE;
            UPDATE prestiti SET reso = date('2026-03-10') WHERE id = 3 AND reso IS NULL;
            SELECT id, reso FROM prestiti WHERE id = 3;
            COMMIT TRANSACTION;
            """, "controllo prima della conferma"),
        .init("E28.2", """
            BEGIN;
            UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;
            SELECT id, reso FROM prestiti WHERE id = 3;
            ROLLBACK; -- era una prova
            BEGIN;
            UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;
            COMMIT;
            """, "prova annullata e poi transazione confermata"),
        .init("E28.3", """
            BEGIN;
            INSERT INTO ordini VALUES (90, 1, '2026-03-10', 'aperto');
            INSERT INTO righe VALUES (90, 3, 2, 350);
            END TRANSACTION;
            """, "senza elenchi di colonne"),
        .init("E28.3", """
            BEGIN;
            INSERT INTO ordini (stato, data, cliente_id, id) VALUES ('aperto', '2026-03-10', 1, 90);
            INSERT INTO righe (unitario, qta, prodotto_id, ordine_id) VALUES (350, 2, 3, last_insert_rowid());
            COMMIT;
            """, "colonne in un altro ordine e last_insert_rowid"),
        .init("E28.3", """
            BEGIN;
            INSERT INTO ordini SELECT 90, 1, '2026-03-10', 'aperto';
            INSERT INTO righe SELECT 90, id, 2, 350 FROM prodotti WHERE id = 3;
            COMMIT;
            """, "INSERT con SELECT"),

        .init("T7.1", """
            BEGIN TRANSACTION;
            INSERT INTO lettori VALUES (92, 'Tea', 'Bari');
            SELECT l.nome AS lettore FROM lettori l WHERE l.id = 92;
            ROLLBACK;
            """, "senza elenco delle colonne"),
        .init("T7.1", """
            begin;
            insert into lettori (citta, id, nome) values ('Bari', 92, 'Tea');
            select nome from lettori where id = 92;
            rollback transaction;
            select nome from lettori where id = 92;
            """, "minuscole e controllo dopo l’annullamento"),
        .init("T7.2", """
            BEGIN;
            DELETE FROM clienti WHERE id = 7 AND id NOT IN (SELECT cliente_id FROM ordini);
            UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta';
            END;
            """, "operazioni in ordine inverso"),
        .init("T7.2", """
            BEGIN TRANSACTION;
            UPDATE prodotti SET scorte = scorte + 2 WHERE id IN (SELECT id FROM prodotti WHERE categoria IN ('Carta'));
            DELETE FROM clienti WHERE id = 7 AND (SELECT COUNT(*) FROM ordini o WHERE o.cliente_id = clienti.id) = 0;
            SELECT id, nome FROM clienti WHERE id = 7;
            COMMIT;
            """, "sottoquery e controllo prima della conferma"),
        .init("T7.2", """
            BEGIN;
            UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta';
            SELECT id, scorte FROM prodotti WHERE id IN (3, 4, 7);
            DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7);
            COMMIT;
            """, "rilettura degli id annotati, come consiglia il ripasso di M7"),
        .init("T7.2", """
            PRAGMA foreign_keys = ON;
            BEGIN;
            UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta';
            DELETE FROM clienti WHERE id = 7 AND id IN (SELECT id FROM clienti EXCEPT SELECT cliente_id FROM ordini);
            COMMIT;
            """, "chiavi esterne attivate ed EXCEPT"),
    ]

    // MARK: Modulo 8

    static let modulo8: [RispostaStudente] = [
        .init("E29.1", "CREATE TABLE sedi (id INTEGER, nome TEXT NOT NULL, PRIMARY KEY (id), UNIQUE (nome));", "vincoli a livello di tabella"),
        .init("E29.1", """
            create table if not exists sedi (
                id integer primary key not null,
                nome text constraint nome_unico unique not null
            );
            PRAGMA table_info(sedi);
            """, "minuscole, vincolo con nome e controllo"),
        .init("E29.1", """
            CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL UNIQUE);
            INSERT INTO sedi VALUES (1, 'Est');
            DELETE FROM sedi WHERE id = 1;
            """, "prova con una riga valida poi tolta, come consiglia il ripasso di M8"),
        .init("E29.1", """
            DROP TABLE IF EXISTS sedi;
            CREATE TABLE IF NOT EXISTS sedi (id INTEGER PRIMARY KEY AUTOINCREMENT, nome TEXT UNIQUE NOT NULL);
            """, "AUTOINCREMENT e DROP IF EXISTS"),
        .init("E29.2", """
            CREATE TABLE note (
                id INTEGER PRIMARY KEY,
                ticket_id INTEGER NOT NULL,
                testo TEXT NOT NULL,
                FOREIGN KEY (ticket_id) REFERENCES ticket (id)
            );
            """, "chiave esterna a livello di tabella"),
        .init("E29.2", """
            CREATE TABLE note (id INTEGER NOT NULL, ticket_id INTEGER NOT NULL REFERENCES ticket,
                               testo TEXT NOT NULL, CONSTRAINT chiave PRIMARY KEY (id));
            """, "riferimento alla chiave sottinteso"),
        .init("E29.3", """
            CREATE TABLE soglie (
                prodotto_id INTEGER,
                minimo INTEGER NOT NULL,
                PRIMARY KEY (prodotto_id),
                FOREIGN KEY (prodotto_id) REFERENCES prodotti (id),
                CHECK (minimo >= 0)
            );
            """, "tutti i vincoli a livello di tabella"),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti, minimo INTEGER CHECK (NOT minimo < 0) NOT NULL);", "CHECK con la negazione"),

        .init("E30.1", """
            CREATE VIEW in_corso (id, libro_id, scadenza) AS
            SELECT p.id, p.libro_id, p.scadenza FROM prestiti p WHERE p.reso IS NULL;
            """, "colonne dichiarate nella vista"),
        .init("E30.1", """
            CREATE VIEW IF NOT EXISTS in_corso AS
            SELECT id, libro_id, scadenza FROM prestiti WHERE NOT (reso IS NOT NULL) ORDER BY scadenza;
            SELECT * FROM in_corso WHERE libro_id = 5;
            """, "negazione e prova della vista"),
        .init("E30.2", "CREATE VIEW disponibili AS SELECT p.id, p.nome, p.prezzo FROM prodotti AS p WHERE p.scorte >= 1;", "almeno un pezzo"),
        .init("E30.2", "CREATE VIEW disponibili AS SELECT id, nome, prezzo FROM prodotti WHERE NOT scorte = 0; SELECT * FROM disponibili ORDER BY prezzo;", "negazione e prova della vista"),
        .init("E30.2", """
            DROP VIEW IF EXISTS disponibili;
            CREATE VIEW disponibili (id, nome, prezzo) AS SELECT id, nome, prezzo FROM prodotti WHERE scorte > 0;
            """, "colonne nella testata e DROP IF EXISTS"),
        .init("E30.3", """
            CREATE VIEW carico AS SELECT tecnico_id, COUNT(id) AS n FROM ticket
            WHERE chiusura IS NULL GROUP BY tecnico_id HAVING tecnico_id IS NOT NULL;
            """, "NULL escluso con HAVING"),
        .init("E30.3", """
            CREATE VIEW carico (tecnico_id, n) AS
            SELECT s.id, COUNT(t.id) FROM tecnici s JOIN ticket t ON t.tecnico_id = s.id
            WHERE t.chiusura IS NULL GROUP BY s.id;
            """, "JOIN con tecnici"),

        .init("E31.1", "CREATE INDEX IF NOT EXISTS idx_prestiti_libro ON prestiti (libro_id ASC); PRAGMA index_info(idx_prestiti_libro);", "con controllo dell’indice"),
        .init("E31.1", """
            EXPLAIN QUERY PLAN SELECT * FROM prestiti WHERE libro_id = 2;
            create index "idx_prestiti_libro" on "prestiti" ("libro_id");
            EXPLAIN QUERY PLAN SELECT * FROM prestiti WHERE libro_id = 2;
            """, "piano prima e dopo la creazione, come insegna L31"),
        .init("E31.2", "CREATE INDEX idx_ticket_area_p ON ticket (area ASC, priorita ASC);", "versi espliciti"),
        .init("E31.2", """
            CREATE INDEX idx_ticket_area_p ON ticket (area, priorita);
            EXPLAIN QUERY PLAN SELECT id FROM ticket WHERE area = 'Rete' AND priorita = 1;
            """, "con lettura del piano"),
        .init("E31.3", """
            CREATE INDEX idx_prodotti_cat_p ON prodotti (categoria, prezzo);
            EXPLAIN QUERY PLAN SELECT prezzo FROM prodotti WHERE categoria = 'Carta' ORDER BY prezzo;
            """, "con il piano su Carta"),
        .init("E31.3", """
            EXPLAIN QUERY PLAN SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' ORDER BY prezzo;
            CREATE INDEX idx_prodotti_cat_p ON prodotti (categoria ASC, prezzo ASC);
            EXPLAIN QUERY PLAN SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' ORDER BY prezzo;
            """, "piano prima e dopo"),

        .init("E32.1", """
            SELECT area, id, ROW_NUMBER() OVER w AS pos FROM ticket
            WINDOW w AS (PARTITION BY area ORDER BY apertura, id) ORDER BY 1, 3;
            """, "finestra con nome"),
        .init("E32.1", """
            SELECT t.area, t.id,
                   (SELECT COUNT(*) FROM ticket x WHERE x.area = t.area
                    AND (x.apertura < t.apertura OR (x.apertura = t.apertura AND x.id <= t.id))) AS pos
            FROM ticket t ORDER BY t.area, pos;
            """, "conteggio correlato"),
        .init("E32.1", """
            SELECT area, id, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura, id) AS pos
            FROM ticket ORDER BY area, apertura, id;
            """, "ordine finale scritto con le chiavi della finestra"),
        .init("E32.2", "SELECT id, SUM(scorte) OVER (ORDER BY id) AS cumulata FROM prodotti ORDER BY id;", "finestra predefinita"),
        .init("E32.2", """
            SELECT p.id, (SELECT SUM(x.scorte) FROM prodotti x WHERE x.id <= p.id) AS cumulata
            FROM prodotti p ORDER BY p.id;
            """, "somma correlata"),
        .init("E32.3", """
            SELECT l.genere, l.id, l.titolo FROM libri l
            WHERE NOT EXISTS (SELECT 1 FROM libri x WHERE x.genere = l.genere
                              AND (x.anno > l.anno OR (x.anno = l.anno AND x.id < l.id)))
            ORDER BY l.genere;
            """, "nessun libro migliore nello stesso genere"),
        .init("E32.3", """
            SELECT DISTINCT genere, FIRST_VALUE(id) OVER w AS id, FIRST_VALUE(titolo) OVER w AS titolo FROM libri
            WINDOW w AS (PARTITION BY genere ORDER BY anno DESC, id) ORDER BY genere;
            """, "FIRST_VALUE al posto di ROW_NUMBER"),

        .init("T8.1", """
            CREATE VIEW pagamenti (ordine_id, cent) AS
            SELECT r.ordine_id, SUM(r.qta * r.unitario) FROM righe r
            WHERE r.ordine_id IN (SELECT id FROM ordini WHERE stato = 'pagato') GROUP BY r.ordine_id;
            """, "colonne dichiarate nella vista e IN"),
        .init("T8.1", """
            CREATE VIEW pagamenti AS
            WITH totali AS (SELECT ordine_id, SUM(unitario * qta) AS cent FROM righe GROUP BY ordine_id)
            SELECT t.ordine_id, t.cent FROM totali t JOIN ordini o ON o.id = t.ordine_id AND o.stato = 'pagato';
            SELECT * FROM pagamenti;
            """, "CTE dentro la vista e prova finale"),
        .init("T8.1", """
            CREATE VIEW pagamenti AS
            SELECT o.id AS ordine_id, (SELECT SUM(r.qta * r.unitario) FROM righe r WHERE r.ordine_id = o.id) AS cent
            FROM ordini o
            WHERE o.stato = 'pagato' AND EXISTS (SELECT 1 FROM righe r WHERE r.ordine_id = o.id);
            """, "sottoquery correlata ed EXISTS"),
        .init("T8.2", """
            SELECT t.area, t.id, t.oggetto FROM ticket t
            WHERE t.chiusura IS NULL
              AND NOT EXISTS (SELECT 1 FROM ticket x WHERE x.area = t.area AND x.chiusura IS NULL
                              AND (x.apertura < t.apertura OR (x.apertura = t.apertura AND x.id < t.id)))
            ORDER BY t.area;
            """, "nessun ticket aperto da più tempo"),
        .init("T8.2", """
            SELECT area, id, oggetto FROM ticket t
            WHERE id = (SELECT x.id FROM ticket x WHERE x.area = t.area AND x.chiusura IS NULL
                        ORDER BY x.apertura, x.id LIMIT 1)
            ORDER BY 1;
            """, "primo dell’area con una sottoquery"),
        .init("T8.2", """
            SELECT area, MIN(id) AS id, oggetto FROM ticket
            WHERE chiusura IS NULL
              AND (area, apertura) IN (SELECT area, MIN(apertura) FROM ticket WHERE chiusura IS NULL GROUP BY area)
            GROUP BY area ORDER BY area;
            """, "coppia area e apertura con IN"),
        // «Per ogni area» si può leggere anche così: con i dati visibili le due letture coincidono.
        .init("T8.2", """
            SELECT a.area, t.id, t.oggetto FROM (SELECT DISTINCT area FROM ticket) a
            LEFT JOIN ticket t ON t.id = (SELECT x.id FROM ticket x WHERE x.area = a.area AND x.chiusura IS NULL ORDER BY x.apertura, x.id LIMIT 1)
            ORDER BY a.area;
            """, "tutte le aree, anche senza ticket aperti"),
    ]

    // MARK: Esame

    static let esame: [RispostaStudente] = [
        .init("F1", """
            -- coda urgente
            select t.id, t.oggetto, t.apertura
            from ticket as t
            where t.chiusura is null and t.priorita in (1)
            order by 3, 1;
            """, "minuscole, commento e ordine per posizione"),
        .init("F1", "SELECT id, oggetto, apertura AS dal FROM ticket WHERE NOT (priorita <> 1 OR chiusura IS NOT NULL) ORDER BY dal ASC, id ASC;", "negazione e ordine per alias"),
        .init("F1", """
            WITH aperti AS (SELECT * FROM ticket WHERE chiusura IS NULL)
            SELECT id, oggetto, apertura FROM aperti WHERE priorita = 1 ORDER BY julianday(apertura), id;
            """, "aperti in una CTE e ordine per giorno giuliano"),
        .init("F1", """
            PRAGMA foreign_keys = ON;
            PRAGMA table_info(ticket);
            SELECT * FROM ticket LIMIT 5;
            SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 AND chiusura IS NULL ORDER BY apertura, id;
            """, "guarda colonne e righe prima di rispondere"),

        .init("F2", """
            SELECT t.id,
                   IFNULL((SELECT s.nome FROM tecnici s WHERE s.id = t.tecnico_id), 'da assegnare') AS referente,
                   CAST(julianday('2026-03-10') - julianday(t.apertura) AS INTEGER) AS giorni
            FROM ticket t WHERE t.chiusura IS NULL ORDER BY 1;
            """, "sottoquery al posto di LEFT JOIN, giorni interi"),
        .init("F2", """
            SELECT t.id, CASE WHEN s.nome IS NULL THEN 'da assegnare' ELSE s.nome END AS referente,
                   (strftime('%s', '2026-03-10') - strftime('%s', t.apertura)) / 86400 AS giorni
            FROM ticket AS t LEFT OUTER JOIN tecnici AS s ON t.tecnico_id = s.id
            WHERE t.chiusura IS NULL ORDER BY t.id ASC;
            """, "CASE e differenza in secondi"),
        .init("F2", """
            SELECT t.id, s.nome AS referente, julianday('2026-03-10') - julianday(t.apertura) AS giorni
            FROM ticket t JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL
            UNION ALL
            SELECT id, 'da assegnare', julianday('2026-03-10') - julianday(apertura)
            FROM ticket WHERE chiusura IS NULL AND tecnico_id IS NULL
            ORDER BY 1;
            """, "assegnati e non assegnati accodati"),
        .init("F2", """
            SELECT date('now');
            SELECT t.id, COALESCE(s.nome, 'da assegnare') AS referente, julianday('2026-03-10') - julianday(t.apertura) AS giorni
            FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL ORDER BY t.id;
            """, "prima prova la data del sistema, poi scrive quella della consegna"),
        .init("F2", """
            WITH aperti AS (
                SELECT id, tecnico_id, julianday('2026-03-10') - julianday(apertura) AS attesa
                FROM ticket WHERE chiusura IS NULL)
            SELECT a.id, IFNULL(s.nome, 'da assegnare') referente, a.attesa giorni
            FROM aperti a LEFT JOIN tecnici s ON s.id = a.tecnico_id ORDER BY a.id;
            """, "aperti in una CTE, alias senza AS"),

        .init("F3", """
            SELECT area, COUNT(*) AS n, SUM(CASE WHEN chiusura IS NULL THEN 1 ELSE 0 END) AS aperte,
                   ROUND(AVG(CASE WHEN chiusura IS NULL THEN 100.0 ELSE 0 END), 1) AS pct
            FROM ticket WHERE strftime('%Y-%m', apertura) = '2026-02' GROUP BY area;
            """, "indicatori e STRFTIME"),
        .init("F3", """
            WITH febbraio AS (SELECT area, chiusura FROM ticket WHERE apertura BETWEEN '2026-02-01' AND '2026-02-28')
            SELECT area, COUNT(*) AS n, COUNT(*) FILTER (WHERE chiusura IS NULL) AS aperte,
                   ROUND(100.0 * COUNT(*) FILTER (WHERE chiusura IS NULL) / COUNT(*), 1) AS pct
            FROM febbraio GROUP BY area ORDER BY pct DESC;
            """, "CTE, BETWEEN e FILTER"),
        .init("F3", """
            SELECT area, COUNT(*) AS n, SUM(chiusura IS NULL) AS aperte, ROUND(AVG(chiusura IS NULL) * 100, 1) AS pct
            FROM ticket WHERE apertura BETWEEN '2026-02-01' AND '2026-02-28' GROUP BY area;
            """, "somma e media di un confronto"),
        .init("F3", """
            SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte,
                   ROUND((COUNT(*) - COUNT(chiusura)) * 100.0 / COUNT(*), 1) AS pct
            FROM ticket WHERE apertura LIKE '2026-02-%' GROUP BY area;
            """, "LIKE sul mese"),
        .init("F3", """
            WITH conteggi AS (
                SELECT area, COUNT(*) AS n, COUNT(CASE WHEN chiusura IS NULL THEN 1 END) AS aperte FROM ticket
                WHERE date(apertura) >= '2026-02-01' AND date(apertura) < date('2026-02-01', '+1 month') GROUP BY area)
            SELECT area, n, aperte, ROUND(CAST(aperte AS REAL) / n * 100, 1) AS pct FROM conteggi;
            """, "conteggi in una CTE, mese calcolato e CAST"),
        .init("F3", """
            SELECT a.area, COUNT(t.id) AS n, COUNT(t.id) - COUNT(t.chiusura) AS aperte,
                   ROUND(CASE WHEN COUNT(t.id) = 0 THEN 0 ELSE 100.0 * (COUNT(t.id) - COUNT(t.chiusura)) / COUNT(t.id) END, 1) AS pct
            FROM (SELECT DISTINCT area FROM ticket) a LEFT JOIN ticket t ON t.area = a.area AND t.apertura LIKE '2026-02%' GROUP BY a.area;
            """, "tutte le aree, anche senza richieste a febbraio"),

        .init("F4", """
            WITH tempi AS (SELECT ticket_id, SUM(minuti) AS m FROM interventi GROUP BY ticket_id)
            SELECT s.id, COUNT(t.id) AS n, COALESCE(SUM(tempi.m), 0) AS minuti
            FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN tempi ON tempi.ticket_id = t.id
            GROUP BY s.id ORDER BY s.id;
            """, "totali per ticket in una CTE"),
        .init("F4", """
            SELECT s.id, (SELECT COUNT(*) FROM ticket t WHERE t.tecnico_id = s.id) AS n,
                   (SELECT COALESCE(SUM(i.minuti), 0) FROM interventi i JOIN ticket t ON t.id = i.ticket_id
                    WHERE t.tecnico_id = s.id) AS minuti
            FROM tecnici s ORDER BY 1;
            """, "due sottoquery correlate"),
        .init("F4", """
            SELECT s.id, COUNT(DISTINCT t.id) AS n, TOTAL(i.minuti) AS minuti
            FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id
            GROUP BY s.id ORDER BY s.id;
            """, "TOTAL, che vale zero sui gruppi vuoti"),
        .init("F4", """
            SELECT s.id, COUNT(DISTINCT t.id) AS n, SUM(IFNULL(i.minuti, 0)) AS minuti
            FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id
            GROUP BY s.id ORDER BY s.id;
            """, "zero messo prima di sommare"),
        .init("F4", """
            WITH assegnati AS (SELECT tecnico_id, COUNT(*) AS n FROM ticket GROUP BY tecnico_id),
            lavoro AS (SELECT t.tecnico_id, SUM(i.minuti) AS minuti FROM ticket t JOIN interventi i ON i.ticket_id = t.id
                       GROUP BY t.tecnico_id)
            SELECT s.id, COALESCE(a.n, 0) AS n, COALESCE(l.minuti, 0) AS minuti
            FROM tecnici s LEFT JOIN assegnati a ON a.tecnico_id = s.id LEFT JOIN lavoro l ON l.tecnico_id = s.id
            ORDER BY s.id;
            """, "due riepiloghi separati"),

        .init("F5", """
            WITH tempi AS (
                SELECT t.id, t.oggetto,
                       (SELECT COALESCE(SUM(minuti), 0) FROM interventi WHERE interventi.ticket_id = t.id) AS totale
                FROM ticket t WHERE t.chiusura IS NULL),
            media AS (SELECT AVG(totale) AS valore FROM tempi)
            SELECT id, oggetto FROM tempi, media WHERE totale > valore;
            """, "sottoquery correlata e due CTE"),
        .init("F5", """
            WITH v AS (
                SELECT t.id, t.oggetto, TOTAL(i.minuti) AS tempo FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id
                WHERE t.chiusura IS NULL GROUP BY t.id),
            c AS (SELECT id, oggetto, tempo, AVG(tempo) OVER () AS media FROM v)
            SELECT id, oggetto FROM c WHERE tempo > media ORDER BY id;
            """, "TOTAL e media con finestra"),
        .init("F5", """
            WITH v AS (
                SELECT t.id, t.oggetto, IFNULL(x.m, 0) AS m FROM ticket t
                LEFT JOIN (SELECT ticket_id, SUM(minuti) AS m FROM interventi GROUP BY ticket_id) x ON x.ticket_id = t.id
                WHERE t.chiusura IS NULL)
            SELECT id, oggetto FROM v WHERE m > (SELECT SUM(m) * 1.0 / COUNT(*) FROM v);
            """, "totali preparati in una sottoquery e media calcolata a mano"),
        .init("F5", """
            WITH v AS (
                SELECT t.id, t.oggetto, COALESCE(SUM(i.minuti), 0) AS m FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id
                GROUP BY t.id, t.oggetto, t.chiusura HAVING t.chiusura IS NULL)
            SELECT id, oggetto FROM v GROUP BY id, oggetto, m HAVING m > (SELECT AVG(m) FROM v);
            """, "filtro sugli aperti in HAVING"),

        .init("F6", """
            BEGIN TRANSACTION;
            UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND tecnico_id IS NULL AND chiusura IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            ROLLBACK;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            """, "rilettura finale che dimostra l’annullamento"),
        .init("F6", """
            PRAGMA foreign_keys = ON;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            BEGIN IMMEDIATE;
            UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND COALESCE(chiusura, tecnico_id) IS NULL;
            SELECT t.id, t.tecnico_id AS assegnato FROM ticket t WHERE t.id = 9;
            ROLLBACK TRANSACTION;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            """, "letture prima, durante e dopo"),

        .init("F7", """
            CREATE TABLE controlli (
                id INTEGER,
                ticket_id INTEGER NOT NULL,
                esito TEXT NOT NULL,
                PRIMARY KEY (id),
                FOREIGN KEY (ticket_id) REFERENCES ticket (id),
                CHECK (esito = 'ok' OR esito = 'ko')
            );
            CREATE INDEX idx_controlli_ticket ON controlli (ticket_id ASC);
            """, "vincoli a livello di tabella"),
        .init("F7", """
            create table if not exists controlli (id integer primary key not null,
                ticket_id integer references ticket not null, esito text check (esito in ('ko', 'ok')) not null);
            create index if not exists idx_controlli_ticket on controlli (ticket_id);
            pragma index_info(idx_controlli_ticket);
            """, "minuscole, riferimento sottinteso e controllo"),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id),
                                    esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko')));
            CREATE INDEX idx_controlli_ticket ON controlli (ticket_id);
            INSERT INTO controlli VALUES (1, 1, 'ok');
            SELECT * FROM controlli WHERE id = 1;
            DELETE FROM controlli WHERE id = 1;
            """, "prova con una riga valida poi tolta, come consiglia il ripasso di M8"),
        .init("F7", """
            CREATE TABLE Controlli (
                ID INTEGER PRIMARY KEY,
                Ticket_ID INTEGER NOT NULL REFERENCES Ticket(ID),
                Esito TEXT NOT NULL CHECK (Esito IN ('ok', 'ko')));
            CREATE INDEX Idx_Controlli_Ticket ON Controlli(Ticket_ID);
            """, "nomi con le maiuscole"),

        .init("F8", """
            WITH tempi AS (
                SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti
                FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id
                WHERE t.tecnico_id IS NOT NULL GROUP BY t.id)
            SELECT a.tecnico_id, a.id, a.minuti FROM tempi a
            WHERE NOT EXISTS (SELECT 1 FROM tempi b WHERE b.tecnico_id = a.tecnico_id
                              AND (b.minuti > a.minuti OR (b.minuti = a.minuti AND b.id < a.id)))
            ORDER BY a.tecnico_id;
            """, "nessun ticket migliore dello stesso tecnico"),
        .init("F8", """
            WITH tempi AS (
                SELECT tecnico_id, id, (SELECT TOTAL(minuti) FROM interventi WHERE interventi.ticket_id = ticket.id) AS tempo
                FROM ticket WHERE tecnico_id IS NOT NULL),
            massimi AS (SELECT tecnico_id, MAX(tempo) AS tempo FROM tempi GROUP BY tecnico_id)
            SELECT m.tecnico_id, MIN(t.id) AS id, m.tempo AS minuti
            FROM massimi m JOIN tempi t ON t.tecnico_id = m.tecnico_id AND t.tempo = m.tempo
            GROUP BY m.tecnico_id, m.tempo ORDER BY m.tecnico_id;
            """, "massimo per tecnico e id minore a parità"),
        .init("F8", """
            SELECT tecnico_id, id, minuti FROM (
                SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti,
                       ROW_NUMBER() OVER (PARTITION BY t.tecnico_id ORDER BY COALESCE(SUM(i.minuti), 0) DESC, t.id) AS rn
                FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id
                WHERE t.tecnico_id IS NOT NULL GROUP BY t.id)
            WHERE rn = 1 ORDER BY tecnico_id;
            """, "finestra sulla query raggruppata"),
        .init("F8", """
            WITH tempi AS (
                SELECT s.id AS tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti
                FROM tecnici s JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id
                GROUP BY s.id, t.id)
            SELECT DISTINCT tecnico_id, FIRST_VALUE(id) OVER w AS id, FIRST_VALUE(minuti) OVER w AS minuti FROM tempi
            WINDOW w AS (PARTITION BY tecnico_id ORDER BY minuti DESC, id) ORDER BY tecnico_id;
            """, "con la tabella tecnici e FIRST_VALUE"),
        .init("F8", """
            WITH tempi AS (
                SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti
                FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id
                WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id)
            SELECT tecnico_id, id, minuti FROM tempi x
            WHERE id = (SELECT id FROM tempi y WHERE y.tecnico_id = x.tecnico_id ORDER BY y.minuti DESC, y.id LIMIT 1)
            ORDER BY tecnico_id;
            """, "primo del tecnico con una sottoquery"),
        .init("F8", """
            SELECT ticket_id, SUM(minuti) FROM interventi WHERE ticket_id IN (5, 8) GROUP BY ticket_id;
            WITH tempi AS (
                SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti
                FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id
                WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id),
            pos AS (SELECT *, ROW_NUMBER() OVER (PARTITION BY tecnico_id ORDER BY minuti DESC, id) AS rn FROM tempi)
            SELECT tecnico_id, id, minuti FROM pos WHERE rn = 1 ORDER BY tecnico_id;
            """, "guarda i due ticket pari e poi risponde"),
    ]
}
