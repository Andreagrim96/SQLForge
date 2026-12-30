import Foundation
import Testing
@testable import SQLForgeCore

/// Una risposta e ciò che la correzione deve dire di un singolo aspetto.
struct Motivo: Sendable, CustomTestStringConvertible {
    let id: String
    let sql: String
    let aspetto: Aspetto
    /// Assente quando la voce non deve comparire.
    let stato: StatoCriterio?
    let contiene: [String]
    var nonContiene: [String] = []

    init(_ id: String, _ sql: String, _ aspetto: Aspetto, _ stato: StatoCriterio?, _ contiene: String..., senza: [String] = []) {
        self.id = id
        self.sql = sql
        self.aspetto = aspetto
        self.stato = stato
        self.contiene = contiene
        nonContiene = senza
    }

    var testDescription: String { "\(id) • \(aspetto.titolo) • \(sql)" }
}

/// La correzione deve dire la causa vera, e solo quella.
@Suite("Motivi della correzione")
struct MotiviTests {
    // MARK: Letture

    static let ordine: [Motivo] = [
        .init("E03.3", "SELECT id, titolo, anno FROM libri ORDER BY anno DESC, titolo LIMIT 2;", .ordinamento, .daRivedere, "Controlla il criterio usato a parità di valore"),
        .init("E03.3", "SELECT id, titolo, anno FROM libri ORDER BY anno DESC, titolo LIMIT 2;", .generalita, .daRivedere, "dal criterio usato a parità di valore"),
        .init("E03.3", "SELECT id, titolo, anno FROM libri ORDER BY anno DESC, id LIMIT 2;", .ordinamento, .soddisfatto, "anche a parità di valore"),
        // Un criterio solo: non c'è nulla da dire sulla parità.
        .init("E04.3", "SELECT id, oggetto FROM ticket WHERE priorita <> 3 ORDER BY id;", .ordinamento, .soddisfatto, "L’ordine è quello richiesto", senza: ["parità"]),
        .init("E03.1", "SELECT id, titolo FROM libri ORDER BY id;", .ordinamento, .nonSoddisfatto, "non nell’ordine richiesto", "2 criteri di ordinamento, la risposta ne ha 1", senza: ["Manca un criterio"]),
        .init("E03.1", "SELECT id, titolo FROM libri ORDER BY titolo AND id;", .ordinamento, .nonSoddisfatto, "non nell’ordine richiesto"),
        .init("E03.1", "SELECT id, titolo FROM libri ORDER BY titolo;", .ordinamento, .nonSoddisfatto, "Manca un criterio: a parità di valore"),
        .init("E03.1", "SELECT id, titolo FROM libri WHERE id > 3 ORDER BY titolo;", .ordinamento, .nonSoddisfatto, "2 criteri di ordinamento, la risposta ne ha 1", senza: ["righe sono giuste"]),
        .init("E03.1", "SELECT id, titolo FROM libri;", .ordinamento, .nonSoddisfatto, "Manca ORDER BY"),
        // Il criterio per la parità c'è: manca quello principale.
        .init("F1", "SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 AND chiusura IS NULL ORDER BY id;", .ordinamento, .nonSoddisfatto, "La consegna indica 2 criteri di ordinamento, la risposta ne ha 1", senza: ["Manca un criterio"]),
        // Le righe sono giuste, cambiano solo le colonne.
        .init("F1", "SELECT oggetto, id, apertura FROM ticket WHERE priorita = 1 AND chiusura IS NULL ORDER BY apertura, id;", .ordinamento, .daRivedere, "La sequenza si controlla quando le colonne sono quelle della consegna", senza: ["righe"]),
        .init("T1.1", "SELECT id, titolo, anno FROM libri WHERE anno >= 2020 ORDER BY anno, id;", .ordinamento, .daRivedere, "La sequenza si controlla quando le colonne", senza: ["righe"]),
        .init("F1", "SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 ORDER BY apertura, id;", .ordinamento, .daRivedere, "il risultato non è quello richiesto: la sequenza non si può controllare"),
        .init("E09.3", "SELECT id, prezzo * scorte AS valore FROM prodotti ORDER BY valore DESC, nome LIMIT 3;", .ordinamento, .nonSoddisfatto, "Sui dati iniziali le righe sono giuste, ma non nell’ordine richiesto"),
        .init("E20.2", "SELECT o.cliente_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.cliente_id ORDER BY cent DESC, o.id;", .ordinamento, .nonSoddisfatto, "Sulle due serie di dati l’ordine torna. Con altre righe di prova, però, no"),
    ]

    static let valori: [Motivo] = [
        .init("E13.1", "SELECT COUNT(*) AS aperti FROM prestiti;", .righeIniziali, .nonSoddisfatto, "La riga è una sola, come richiesto", "la colonna aperti non ha il valore giusto", senza: ["manca"]),
        .init("E13.1", "SELECT COUNT(*) FROM prestiti;", .righeIniziali, .nonSoddisfatto, "la colonna 1 non ha il valore giusto"),
        .init("E09.1", "SELECT nome, prezzo / 100 AS euro FROM prodotti;", .righeIniziali, .nonSoddisfatto, "Il numero di righe è giusto", "la colonna euro ha un valore diverso"),
        .init("E01.1", "SELECT nome FROM prodotti WHERE id < 0;", .righeIniziali, .nonSoddisfatto, "Mancano 10 righe"),
        .init("E07.2", "SELECT titolo FROM libri WHERE titolo LIKE 'B%';", .righeIniziali, .nonSoddisfatto, "Manca 1 riga richiesta"),
        .init("E04.2", "SELECT nome FROM prodotti WHERE prezzo <= 500;", .righeIniziali, .nonSoddisfatto, "C’è 1 riga in più"),
        .init("E09.2", "SELECT id, ROUND(minuti / 60.0, 1) AS ore FROM interventi;", .arrotondamento, .nonSoddisfatto, "arrotondare a 2 decimali"),
        .init("E09.2", "SELECT id, ROUND(minuti / 60.0, 1) AS ore FROM interventi;", .righeIniziali, .nonSoddisfatto, "I valori sono giusti, ma l’arrotondamento non è quello richiesto"),
        .init("E09.2", "SELECT id, ROUND(minuti / 60.0) AS ore FROM interventi;", .arrotondamento, .nonSoddisfatto, "arrotondare a 2 decimali"),
        .init("E09.2", "SELECT id, minuti / 60.0 AS ore FROM interventi;", .arrotondamento, .nonSoddisfatto, "arrotondare a 2 decimali"),
        // Il calcolo è sbagliato, l'arrotondamento no.
        .init("E09.2", "SELECT id, ROUND(minuti / 6.0, 2) AS ore FROM interventi;", .righeIniziali, .nonSoddisfatto, "la colonna ore ha un valore diverso"),
        .init("E09.2", "SELECT id, ROUND(minuti / 60, 2) AS ore FROM interventi;", .righeIniziali, .nonSoddisfatto, "la colonna ore ha un valore diverso", senza: ["arrotondamento"]),
        // 44,0 al posto di 44,4: ROUND è giusto, sono sbagliati i valori.
        .init("E16.2", "SELECT ROUND(100 * COUNT(reso) / COUNT(*), 1) AS percentuale FROM prestiti;", .righeIniziali, .nonSoddisfatto, "la colonna percentuale non ha il valore giusto", senza: ["arrotondamento", "valori sono giusti"]),
        .init("E16.2", "SELECT ROUND(100 * COUNT(reso) / COUNT(*), 1) AS percentuale FROM prestiti;", .arrotondamento, .soddisfatto, "La risposta usa ROUND"),
        .init("E13.2", "SELECT MIN(prezzo) AS minimo, MAX(prezzo) AS massimo, ROUND(AVG(prezzo), 2) AS media FROM prodotti;", .righeVariante, .nonSoddisfatto, "la consegna non lo chiede: togli ROUND", "con altri dati non lo è più", senza: ["dipende dai valori"]),
        .init("E21.1", "SELECT titolo FROM libri ORDER BY anno DESC LIMIT 1;", .righeVariante, .nonSoddisfatto, "Manca 1 riga", "con altri dati non lo è più", senza: ["dipende dai valori"]),
        // I valori mostrati sono giusti, la colonna no.
        .init("E09.3", "SELECT nome, prezzo * scorte AS valore FROM prodotti ORDER BY valore DESC, id LIMIT 3;", .righeIniziali, .nonSoddisfatto, "la colonna nome ha un valore diverso", "Al suo posto la consegna chiede id"),
        .init("E09.1", "SELECT nome, prezzo / 1000.0 AS euro FROM prodotti;", .righeIniziali, .nonSoddisfatto, "la colonna euro ha un valore diverso", senza: ["Al suo posto"]),
    ] + scambiati

    /// «2, reso» e «5, scaduto» al posto di «2, scaduto» e «5, reso»: anche gli id sembrano al posto sbagliato, ma sono giusti.
    static let scambiati: [Motivo] = [SerieDati.iniziale, .variante].flatMap { serie -> [Motivo] in
        let aspetto: Aspetto = serie == .iniziale ? .righeIniziali : .righeVariante
        let febbraio = "FROM ticket WHERE apertura >= '2026-02-01' AND apertura < '2026-03-01' GROUP BY area;"
        return [
            .init("E12.2", "SELECT id, CASE WHEN reso IS NOT NULL THEN 'reso' WHEN scadenza > '2026-03-10' THEN 'scaduto' ELSE 'attivo' END AS stato FROM prestiti;",
                  aspetto, .nonSoddisfatto, "la colonna stato ha un valore diverso", senza: ["colonna id"]),
            .init("T3.1", "SELECT id, CASE WHEN reso < scadenza THEN 'tardi' ELSE 'puntuale' END AS esito FROM prestiti WHERE reso IS NOT NULL;",
                  aspetto, .nonSoddisfatto, "la colonna esito ha un valore diverso", senza: ["colonna id"]),
            .init("F3", "SELECT area, COUNT(*) AS n, COUNT(chiusura) AS aperte, ROUND(100.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*), 1) AS pct \(febbraio)",
                  aspetto, .nonSoddisfatto, "la colonna aperte ha un valore diverso", senza: ["colonna area"]),
            .init("F3", "SELECT area, COUNT(*) AS n, COUNT(chiusura) AS aperte, ROUND(100.0 * COUNT(chiusura) / COUNT(*), 1) AS pct \(febbraio)",
                  aspetto, .nonSoddisfatto, "le colonne aperte e pct hanno valori diversi", senza: ["colonna area"]),
            .init("E13.2", "SELECT MIN(scorte) AS minimo, MAX(scorte) AS massimo, AVG(prezzo) AS media FROM prodotti;",
                  aspetto, .nonSoddisfatto, "le colonne minimo e massimo non hanno i valori giusti", senza: ["media"]),
            .init("E32.3", "SELECT genere, MAX(id), titolo FROM libri GROUP BY genere ORDER BY genere;",
                  aspetto, .nonSoddisfatto, "le colonne 2 e 3 hanno valori diversi", senza: ["titolo"]),
        ]
    }

    /// Giuste sulle due serie, sbagliate con le righe aggiunte dal programma: l'esempio e la causa devono essere veri.
    static let nascosti: [Motivo] = [
        .init("E01.1", "SELECT DISTINCT nome FROM prodotti;", .generalita, .daRivedere, "«Cartella» meno volte del dovuto", "La consegna non chiede di togliere le righe uguali", senza: ["Può dipendere"]),
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' AND prezzo > 300 GROUP BY nome;", .generalita, .daRivedere, "«Blocco, 350» meno volte del dovuto", "righe uguali", senza: ["Può dipendere"]),
        .init("E06.1", "SELECT nome, citta FROM clienti WHERE citta = 'Bari' UNION SELECT nome, citta FROM clienti WHERE citta = 'Torino';", .generalita, .daRivedere, "«Gaia, Bari» meno volte del dovuto", senza: ["Può dipendere"]),
        .init("E21.3", "SELECT c.id, c.nome FROM clienti c JOIN ordini o ON o.cliente_id = c.id WHERE o.stato = 'aperto';", .generalita, .daRivedere, "«2, Bruno» più volte del dovuto", "JOIN ripete una riga per ogni corrispondenza", senza: ["Può dipendere"]),
        // I ticket 2 e 9 si vedono anche nell'archivio aperto, dove sono giusti: non servono da esempio.
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE priorita IN (1, 2) AND oggetto LIKE 'Errore%';", .generalita, .daRivedere, "mostra anche «2002, Errore disco»", "da una condizione dimenticata o da un valore scritto a mano"),
        .init("T6.1", "SELECT t.id, t.oggetto FROM ticket t WHERE NOT EXISTS (SELECT 1 FROM interventi i WHERE i.ticket_id = t.id);", .generalita, .daRivedere, "mostra anche «2006, Cuffie mute»", "da una condizione dimenticata: rileggi", senza: ["scritto a mano", "AND"]),
        .init("E12.3", "SELECT id, CASE WHEN prezzo <= 300 THEN 'A' WHEN prezzo <= 1000 THEN 'B' ELSE 'C' END AS fascia FROM prodotti;", .generalita, .daRivedere, "invece di", "da un confronto sbagliato al confine", "controlla la colonna fascia"),
        .init("E21.2", "SELECT id, minuti FROM interventi WHERE minuti >= (SELECT AVG(minuti) FROM interventi);", .generalita, .daRivedere, "da una condizione dimenticata o da un confronto sbagliato al confine: rileggi", senza: ["scritto a mano"]),
        // «pos = 1» è il primo posto, non un valore copiato dai dati.
        .init("E32.3", "WITH c AS (SELECT genere, id, titolo, ROW_NUMBER() OVER (PARTITION BY genere ORDER BY anno DESC) AS pos FROM libri) SELECT genere, id, titolo FROM c WHERE pos = 1 ORDER BY genere;", .generalita, .daRivedere, "da una condizione dimenticata o dal criterio usato a parità di valore", senza: ["scritto a mano", "raggruppi"]),
        // Le righe che LEFT JOIN conserva: la causa si legge nella risposta.
        .init("E18.3", "SELECT s.id, COUNT(t.id) AS aperti FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id WHERE t.chiusura IS NULL GROUP BY s.id;", .generalita, .daRivedere, "non mostra «1002, 0»", "toglie le righe che LEFT JOIN conserva: spostala in ON", senza: ["Può dipendere"]),
        .init("F8", ticketPiuLungo(), .generalita, .daRivedere, "serve LEFT JOIN, con COALESCE per avere zero", senza: ["Può dipendere"]),
        .init("F8", ticketPiuLungo(), .ordinamento, .soddisfatto, "L’ordine è quello richiesto", senza: ["parità"]),
        .init("F8", ticketPiuLungo(minuti: "COALESCE(SUM(i.minuti), 0)"), .generalita, .daRivedere, "per conservarle serve LEFT JOIN.", senza: ["COALESCE"]),
        .init("F8", ticketPiuLungo("LEFT JOIN"), .generalita, .daRivedere, "«2003, 2004, NULL» invece di «2003, 2004, 0»", "usa COALESCE", senza: ["Può dipendere"]),
        .init("F8", ticketPiuLungo("LEFT JOIN"), .ordinamento, .soddisfatto, senza: ["parità"]),
        // C'è un JOIN, ma non è lui a togliere la riga: con LEFT JOIN mancherebbe ancora.
        .init("F8", ticketPiuLungo("JOIN tecnici s ON s.id = t.tecnico_id LEFT JOIN", minuti: "COALESCE(SUM(i.minuti), 0)", e: "AND minuti > 0"),
              .generalita, .daRivedere, "non mostra «2003, 2004, 0»", "da una condizione di troppo", senza: ["JOIN", "COALESCE", "dimenticata"]),
        .init("F8", """
            WITH m AS (SELECT t.tecnico_id, t.id, (SELECT SUM(i.minuti) FROM interventi i WHERE i.ticket_id = t.id) AS minuti FROM ticket t WHERE t.tecnico_id IS NOT NULL),
                 mx AS (SELECT tecnico_id, MAX(minuti) AS mm FROM m GROUP BY tecnico_id)
            SELECT m.tecnico_id, MIN(m.id) AS id, m.minuti FROM m JOIN mx ON mx.tecnico_id = m.tecnico_id AND mx.mm = m.minuti
            GROUP BY m.tecnico_id ORDER BY m.tecnico_id;
            """, .generalita, .daRivedere, "da una somma rimasta NULL invece di zero", senza: ["LEFT JOIN"]),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE email IS NULL AND citta = 'Bari' OR citta = 'Milano';", .generalita, .daRivedere, "da AND e OR senza parentesi, da una condizione dimenticata"),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE citta = 'Bari' OR citta = 'Milano';", .generalita, .daRivedere, "da una condizione dimenticata", senza: ["parentesi"]),
        // rowid segue l'id: il confronto con altre righe si fa lo stesso.
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' ORDER BY rowid;", .generalita, .daRivedere, "mostra anche «Raccoglitore, 300»"),
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND oggetto LIKE 'Errore%' ORDER BY rowid;", .generalita, .daRivedere, "mostra anche «2001, Errore rete»"),
        // Una categoria senza pezzi e un'area che negli archivi del corso non c'è.
        .init("E15.3", "SELECT categoria, SUM(scorte) AS pezzi FROM prodotti WHERE scorte > 0 GROUP BY categoria HAVING SUM(scorte) < 20 ORDER BY pezzi, categoria;", .generalita, .daRivedere, "non mostra «Legno, 0»", "da una condizione di troppo", senza: ["dimenticata"]),
        .init("E05.3", "SELECT id FROM ticket WHERE priorita = 1 AND area <> 'Software';", .generalita, .daRivedere, "mostra anche «2006»"),
        // Due libri con lo stesso titolo finiscono nello stesso gruppo, o si scambiano uno per l'altro.
        .init("T5.1", "SELECT b.id, b.titolo, COUNT(p.id) AS n FROM libri b LEFT JOIN prestiti p ON p.libro_id = b.id AND p.reso IS NULL GROUP BY b.titolo;", .generalita, .daRivedere, "dal raggruppamento per titolo invece che per id", "controlla la colonna n", senza: ["scritto a mano", "riassumi"]),
        .init("E22.1", "SELECT id, titolo FROM libri WHERE titolo NOT IN (SELECT b.titolo FROM libri b JOIN prestiti p ON p.libro_id = b.id);", .generalita, .daRivedere, "non mostra «6, Voci»", "dal confronto per titolo invece che per id", senza: ["condizione"]),
        .init("E22.2", "SELECT id, nome FROM tecnici WHERE nome NOT IN (SELECT s.nome FROM tecnici s JOIN ticket t ON t.tecnico_id = s.id);", .generalita, .daRivedere, "non mostra «5, Sara»", "dal confronto per nome invece che per id"),
        .init("E27.3", "DELETE FROM libri WHERE titolo NOT IN (SELECT b.titolo FROM libri b JOIN prestiti p ON p.libro_id = b.id);", .generalita, .daRivedere, "in libri non cambia", "dal confronto per titolo invece che per id"),
    ]

    /// Il ticket più lungo di ogni tecnico: cambia il modo di unire gli interventi e di sommarne i minuti.
    static func ticketPiuLungo(_ unione: String = "JOIN", minuti: String = "SUM(i.minuti)", e filtro: String = "") -> String {
        """
        WITH tempi AS (SELECT t.tecnico_id, t.id, \(minuti) AS minuti FROM ticket t \(unione) interventi i ON i.ticket_id = t.id
                       WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id),
             pos AS (SELECT tecnico_id, id, minuti, ROW_NUMBER() OVER (PARTITION BY tecnico_id ORDER BY minuti DESC, id) AS rn FROM tempi)
        SELECT tecnico_id, id, minuti FROM pos WHERE rn = 1 \(filtro) ORDER BY tecnico_id;
        """
    }

    /// Un id scritto a mano è sbagliato solo dove la consegna chiede una condizione.
    static let identificativi: [Motivo] = [
        // «Id fino a 3» è anche «1, 2 e 3».
        .init("E23.1", "SELECT citta FROM lettori WHERE id IN (1, 2, 3) UNION SELECT citta FROM lettori WHERE id >= 4;", .generalita, nil),
        .init("F6", "BEGIN; UPDATE ticket SET tecnico_id = 4 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;", .generalita, nil),
        .init("E27.2", "DELETE FROM interventi WHERE id = 4;", .generalita, .nonSoddisfatto, "La consegna non nomina id 4: rileggi quale identificativo indica", senza: ["condizione"]),
        // Nei dati del corso l'intervento 3 è l'unico del ticket 2: le righe tornano, la condizione no.
        .init("E27.2", "DELETE FROM interventi WHERE ticket_id = 2;", .generalita, .nonSoddisfatto, "La consegna non nomina ticket_id 2"),
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = '2026-03-10' WHERE libro_id = 5; COMMIT;", .generalita, .nonSoddisfatto, "La consegna non nomina libro_id 5"),
        .init("E27.2", "DELETE FROM interventi WHERE id = 3 AND ticket_id = 2;", .generalita, nil),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE id IN (6, 7);", .generalita, .nonSoddisfatto, "Descrivi le righe con una condizione"),
        // Una prova con EXPLAIN non sceglie righe, e un testo al posto di un id è un altro errore.
        .init("E31.1", "EXPLAIN QUERY PLAN SELECT * FROM prestiti WHERE libro_id = 2;", .generalita, nil),
        .init("E17.1", "SELECT o.id, c.nome FROM ordini o JOIN clienti c ON c.id = o.cliente_id = 'pagato';", .generalita, nil),
    ]

    static let tecniche: [Motivo] = [
        // WITH è scritto, ma la risposta si ferma per un nome sbagliato.
        .init("E24.1", "WITH totali AS (SELECT ticket_id, SUM(minuti) AS minuti FROM interventi GROUP BY ticket_id) SELECT MAX(minuti) AS massimo FROM totale;", .tecnica, nil),
        .init("E24.1", "WITH totali AS (SELECT ticket_id, SUM(minuti) AS minuti FROM interventi GROUP BY ticket_id) SELECT MAX(m) AS massimo FROM (SELECT SUM(minuti) AS m FROM interventi GROUP BY ticket_id);", .tecnica, .nonSoddisfatto, "La CTE totali è scritta, ma la query non la usa"),
        .init("E24.1", "SELECT MAX(m) AS massimo FROM (SELECT SUM(minuti) AS m FROM interventi GROUP BY ticket_id);", .tecnica, .nonSoddisfatto, "La consegna chiede di usare una CTE con WITH"),
        .init("T1.1", "SELECT titolo, anno, FROM libri;", .tabelle, nil),
    ]

    /// Che cosa non va nella lettura chiesta durante la transazione: il valore provvisorio, di solito, c'è.
    static let intermedie: [Motivo] = {
        func f6(_ lettura: String) -> String {
            "BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; \(lettura) ROLLBACK; SELECT id, tecnico_id FROM ticket WHERE id = 9;"
        }
        let vista = ["il valore previsto"]
        return [
            .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorte FROM prodotti; ROLLBACK;",
                  .letturaInterna, .nonSoddisfatto, "mostra anche altre 9 righe: con WHERE scegli soltanto quella richiesta", senza: vista),
            .init("F6", f6("SELECT id, tecnico_id FROM ticket;"), .letturaInterna, .nonSoddisfatto, "mostra anche altre 11 righe", senza: vista),
            .init("F6", f6("SELECT id, tecnico_id FROM ticket WHERE id IN (8, 9);"), .letturaInterna, .nonSoddisfatto, "mostra anche un’altra riga", senza: vista),
            .init("F6", f6("SELECT tecnico_id, id FROM ticket WHERE id = 9;"), .letturaInterna, .nonSoddisfatto,
                  "Nella lettura intermedia i valori ci sono tutti, ma le colonne non sono nell’ordine", senza: vista),
            .init("F6", f6("SELECT tecnico_id FROM ticket WHERE id = 9;"), .letturaInterna, .nonSoddisfatto,
                  "mostra una colonna: la consegna ne chiede 2", senza: vista + ["solo"]),
            .init("F6", f6("SELECT * FROM ticket WHERE id = 9;"), .letturaInterna, .nonSoddisfatto, "mostra 7 colonne: la consegna ne chiede 2", senza: vista),
            .init("T7.1", "BEGIN; INSERT INTO lettori VALUES (92, 'Tea', 'Bari'); SELECT id, nome FROM lettori WHERE id = 92; ROLLBACK;",
                  .letturaInterna, .nonSoddisfatto, "mostra 2 colonne: la consegna ne chiede una", senza: vista),
            // Qui il valore provvisorio non si vede davvero.
            .init("F6", f6("SELECT id, tecnico_id FROM ticket WHERE id = 8;"), .letturaInterna, .nonSoddisfatto, "non mostra il valore previsto"),
        ]
    }()

    // MARK: Modifiche

    static let modifiche: [Motivo] = [
        .init("E25.1", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Genova', 'Dario');", .modificheIniziali, .nonSoddisfatto, "In clienti le colonne nome e citta non hanno i valori richiesti", senza: ["Genova", "Dario"]),
        .init("E25.1", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Genova', 'Dario');", .riscontro, nil),
        .init("E25.2", "INSERT INTO libri VALUES (91, 'L''isola', 'romanzo', 2026);", .modificheIniziali, .nonSoddisfatto, "In libri la colonna genere non ha il valore richiesto"),
        .init("E25.3", "INSERT INTO interventi (id, ticket_id, minuti) VALUES (91, 4, '25 minuti');", .modificheIniziali, .nonSoddisfatto, "In interventi la colonna minuti non ha il valore richiesto"),
        .init("E25.1", "INSERT INTO clienti (id, nome, citta) VALUES (90, 'Dario', 'Genova');", .modificheIniziali, .nonSoddisfatto, "In clienti manca 1 riga da inserire"),
        .init("E25.1", "INSERT INTO clienti (id, nome, citta) VALUES (90, 'Dario', 'Genova');", .effettiEstranei, .nonSoddisfatto, "Hai inserito 1 riga in clienti che la consegna non indica"),
        .init("E25.1", "SELECT 1;", .modificheIniziali, .nonSoddisfatto, "L’archivio non è cambiato"),
        .init("E26.2", "UPDATE prodotti SET scorte = 3 + 1 WHERE scorte = 0;", .modificheIniziali, .nonSoddisfatto, "In 2 righe di prodotti la colonna scorte non ha il valore richiesto"),
        .init("E26.2", "UPDATE prodotti SET scorte = scorte + 3 WHERE id = 2;", .modificheIniziali, .nonSoddisfatto, "In prodotti 1 riga da modificare è rimasta com’era"),
        .init("E27.3", "DELETE FROM libri WHERE id = 6;", .modificheIniziali, .nonSoddisfatto, "In libri 1 riga da eliminare c’è ancora"),
        .init("E27.2", "UPDATE interventi SET minuti = 1 WHERE id = 3;", .modificheIniziali, .nonSoddisfatto, "In interventi 1 riga andava eliminata, non modificata"),
        .init("E26.1", "DELETE FROM ordini WHERE cliente_id = 2 AND 0; UPDATE clienti SET email = 'bruno@example.org' WHERE id = 2;", .modificheIniziali, .soddisfatto, "1 riga modificata, come richiesto"),
        .init("E27.3", "DELETE FROM libri WHERE NOT EXISTS (SELECT 1 FROM prestiti p WHERE p.libro_id = libri.id);", .modificheIniziali, .soddisfatto, "2 righe eliminate, come richiesto"),
        .init("E28.3", "BEGIN; INSERT INTO ordini VALUES (90, 1, '2026-03-10', 'aperto'); INSERT INTO righe VALUES (90, 3, 2, 350); COMMIT;", .modificheIniziali, .soddisfatto, "2 righe inserite, come richiesto"),
        .init("E30.1", "CREATE TABLE in_corso AS SELECT id, libro_id, scadenza FROM prestiti WHERE reso IS NULL;", .modificheIniziali, .nonSoddisfatto, "La consegna non chiede di cambiare i dati"),
        .init("E26.3", "UPDATE ticket SET tecnico_id = 5 WHERE id = 9;", .modificheVariante, .nonSoddisfatto, "Con questi dati non c’era nulla da cambiare"),
        .init("E29.1", "CREATE TABLE sede (id INTEGER PRIMARY KEY, nome TEXT NOT NULL UNIQUE);", .modificheIniziali, .nonSoddisfatto, "Manca la tabella sedi"),
    ]

    static let estranei: [Motivo] = [
        // Una frase sola, con il numero di righe della prima serie, e il rimedio.
        .init("E26.2", "UPDATE prodotti SET scorte = scorte + 3;", .effettiEstranei, .nonSoddisfatto, "Hai modificato anche 8 righe di prodotti che la consegna non indica. Senza WHERE il comando riguarda tutte le righe.", senza: ["10 righe"]),
        .init("E27.2", "DELETE FROM interventi;", .effettiEstranei, .nonSoddisfatto, "Hai eliminato anche 11 righe di interventi", "Senza WHERE", senza: ["14 righe", "modificato"]),
        .init("E26.3", "UPDATE ticket SET tecnico_id = 5 WHERE id = 9;", .effettiEstranei, .nonSoddisfatto, "Sulla seconda serie di dati hai modificato 1 riga di ticket che la consegna non indica", senza: ["Senza WHERE", "toccare"]),
        .init("E26.1", "UPDATE clienti SET email = 'bruno@example.org' WHERE id = 2; DELETE FROM righe WHERE ordine_id = 1;", .effettiEstranei, .nonSoddisfatto, "di righe, ma la consegna non chiede di toccare questa tabella"),
        .init("E26.1", "UPDATE clienti SET email = 'bruno@example.org', citta = 'Roma', nome = 'Ugo' WHERE id = 2;", .effettiEstranei, .nonSoddisfatto, "In clienti hai cambiato anche le colonne nome e citta: la consegna non lo chiede"),
        .init("E26.1", "UPDATE clienti SET id = 95 WHERE id = 8;", .effettiEstranei, .nonSoddisfatto, "In clienti hai cambiato id, che identifica le righe", senza: ["eliminato", "inserito"]),
        .init("F6", "BEGIN; UPDATE ticket SET tecnico_id = 5; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;", .effettiEstranei, .nonSoddisfatto, "Dentro la transazione hai modificato anche", "Senza WHERE"),
    ]

    static let transazioni: [Motivo] = [
        // Manca COMMIT o BEGIN: la modifica è giusta e non va detta sbagliata.
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;", .modificheIniziali, .soddisfatto, "1 riga modificata, come richiesto"),
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;", .transazione, .nonSoddisfatto, "chiudila con COMMIT"),
        .init("E28.2", "UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;", .modificheVariante, .soddisfatto),
        .init("E28.2", "UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;", .transazione, .nonSoddisfatto, "aprila con BEGIN"),
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = '2026-03-10' WHERE id = 4;", .modificheIniziali, .nonSoddisfatto, "In prestiti 1 riga da modificare è rimasta com’era"),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 1 WHERE id = 3; SELECT scorte FROM prodotti WHERE id = 3; ROLLBACK;", .modificheIniziali, .nonSoddisfatto, "Dentro la transazione in prodotti la colonna scorte non ha il valore richiesto"),
        .init("F6", "SELECT id, tecnico_id FROM ticket WHERE id = 9;", .modificheIniziali, .nonSoddisfatto, "La modifica richiesta non è avvenuta", senza: ["Dentro la transazione"]),
        // ROLLBACK è scritto, ma un errore ferma tutto prima: non va detto che manca.
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorta FROM prodotti WHERE id = 3; ROLLBACK;", .transazione, nil),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorta FROM prodotti WHERE id = 3; ROLLBACK;", .letturaInterna, nil),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorta FROM prodotti WHERE id = 3; ROLLBACK;", .esecuzione, .nonSoddisfatto, "Forse cercavi scorte"),
        // Nella seconda serie il ticket 9 ha già un tecnico.
        .init("F6", "BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; SELECT id, tecnico_id FROM ticket WHERE id = 9;", .modificheVariante, .soddisfatto, "Con questi dati non c’era nulla da cambiare"),
        .init("E28.2", "BEGIN; COMMIT; UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;", .modificheIniziali, .nonSoddisfatto, "La modifica c’è, ma è avvenuta fuori dalla transazione"),
    ]

    static let oggetti: [Motivo] = [
        .init("E30.1", "CREATE VIEW in_corso AS SELECT id, libro_id, scadenza FROM prestiti;", .riscontro, .nonSoddisfatto, "Sui dati iniziali la vista in_corso non dà il risultato richiesto", "4 righe in più"),
        .init("E30.2", "CREATE VIEW disponibili AS SELECT id, nome, prezzo / 100.0 AS prezzo FROM prodotti WHERE scorte > 0;", .riscontro, .nonSoddisfatto, "la colonna prezzo ha un valore diverso"),
        .init("E30.2", "CREATE VIEW disponibili AS SELECT id, nome FROM prodotti WHERE scorte > 0;", .riscontro, .nonSoddisfatto, "La consegna chiede 3 colonne, la risposta ne mostra 2"),
        .init("E30.1", "CREATE VIEW corso AS SELECT id, libro_id, scadenza FROM prestiti WHERE reso IS NULL;", .riscontro, nil),
        .init("E29.1", "CREATE TABLE sedi (codice INTEGER PRIMARY KEY, sede TEXT NOT NULL UNIQUE);", .struttura, .nonSoddisfatto, "In sedi: mancano le colonne id e nome. In sedi: le colonne codice e sede non sono richieste.", senza: ["UNIQUE"]),
        .init("E29.1", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, sede TEXT NOT NULL UNIQUE);", .struttura, .nonSoddisfatto, "In sedi: manca la colonna nome. In sedi: la colonna sede non è richiesta."),
        // La seconda riga valida dipende dalla prima: si ferma lì, con la regola che la rifiuta.
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL CHECK (minimo > 0));", .vincoli, .nonSoddisfatto, "Un inserimento valido viene rifiutato: INSERT INTO soglie VALUES (1,0).", "CHECK constraint failed: minimo > 0", senza: ["non valido", "(1,2)"]),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL);", .vincoli, .nonSoddisfatto, "Un inserimento non valido viene accettato"),
        .init("E29.2", "CREATE TABLE note (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(area), testo TEXT NOT NULL);", .vincoli, .nonSoddisfatto, "Dopo REFERENCES va la chiave primaria"),
        .init("E29.1", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT UNIQUE);", .struttura, .nonSoddisfatto, "nome deve essere obbligatorio (NOT NULL)"),
        .init("E29.1", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL, UNIQUE (id, nome));", .struttura, .nonSoddisfatto, "nome deve essere univoco (UNIQUE)", "id e nome insieme sono UNIQUE, ma la consegna non lo chiede"),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL CHECK (minimo BETWEEN 0 AND 100));", .vincoli, .nonSoddisfatto, "Un inserimento valido viene rifiutato: INSERT INTO soglie VALUES (5,1000000)"),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL CHECK (minimo <> -1));", .vincoli, .nonSoddisfatto, "Un inserimento non valido viene accettato: INSERT INTO soglie VALUES (6,-20)"),
        // Le prove aggiunte dal programma si fanno solo se quelle del corso riescono: una frase basta.
        .init("F7", "CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL); CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);", .vincoli, .nonSoddisfatto, "viene accettato: INSERT INTO controlli VALUES (2,1,'forse')", senza: ["'boh'", "'k'"]),
        .init("F7", "CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko', 'boh'))); CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);", .vincoli, .nonSoddisfatto, "Un inserimento non valido viene accettato", "'boh'"),
        // LIKE non distingue maiuscole e minuscole.
        .init("F7", "CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL CHECK (esito LIKE 'ok' OR esito LIKE 'ko')); CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);", .vincoli, .nonSoddisfatto, "Un inserimento non valido viene accettato: INSERT INTO controlli VALUES (7,2,'OK')"),
    ]

    /// La vista c'è ma non si può leggere, o ha un altro nome: tabelle e collegamenti sono scritti lo stesso.
    static let viste: [Motivo] = {
        let query = "SELECT o.id AS ordine_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.id;"
        let difettose = [query.replacingOccurrences(of: "r.qta", with: "r.quantita"), query.replacingOccurrences(of: "SELECT o.id", with: "SELECT ordini.id"),
                         query.replacingOccurrences(of: "'pagato'", with: "pagato")].map { "CREATE VIEW pagamenti AS " + $0 }
        let altre = ["CREATE VIEW pagamento AS " + query, query]
        return zip(difettose, ["La tabella righe non ha una colonna chiamata quantita. Le sue colonne sono ordine_id, prodotto_id, qta, unitario.",
                               "la tabella ordini si chiama o: scrivi o.id", "scrivilo fra apici singoli: 'pagato'"])
            .map { .init("T8.1", $0, .struttura, .nonSoddisfatto, "La vista pagamenti c’è, ma non si può leggere", $1, senza: ["Davanti al punto"]) }
            + altre.map { .init("T8.1", $0, .struttura, .nonSoddisfatto, "Non trovo la vista pagamenti") }
            + (difettose + altre).flatMap { [.init("T8.1", $0, .tabelle, .soddisfatto, "Hai usato ordini, righe"),
                                             .init("T8.1", $0, .legami, .soddisfatto, "seguono le chiavi")] }
    }()

    static let tabelle: [Motivo] = [
        .init("T5.2", "SELECT ordine_id, SUM(qta * unitario) AS cent FROM righe GROUP BY ordine_id ORDER BY cent DESC;", .tabelle, .nonSoddisfatto, "Per rispondere servono anche clienti e ordini."),
    ]

    static let tutti: [[Motivo]] = [ordine, valori, nascosti, identificativi, tecniche, intermedie, modifiche, estranei, transazioni, oggetti, viste, tabelle]

    @Test("La spiegazione dice la causa vera", arguments: tutti.flatMap { $0 })
    func motivo(_ caso: Motivo) throws {
        let esito = try Materiali.valuta(caso.id, caso.sql)
        let voci = esito.riscontri.map { "\($0.aspetto.titolo): \($0.spiegazione)" }.joined(separator: "\n")
        let voce = esito.riscontro(caso.aspetto)
        #expect(voce?.stato == caso.stato, "\(voci)")
        for parole in caso.contiene { #expect(voce?.spiegazione.contains(parole) == true, "manca «\(parole)» in: \(voce?.spiegazione ?? "nessuna voce")") }
        for parole in caso.nonContiene { #expect(voce?.spiegazione.contains(parole) != true, "fuori luogo «\(parole)» in: \(voce?.spiegazione ?? "")") }
    }

    @Test("Una risposta sbagliata ha almeno una spiegazione e nessuna frase ripetuta", arguments: RifiutiTests.casi)
    func senzaRipetizioni(_ errore: ErroreStudente) throws {
        let esito = try Materiali.valuta(errore.id, errore.sql)
        for voce in esito.riscontri {
            let frasi = voce.spiegazione.components(separatedBy: ". ")
            #expect(Set(frasi).count == frasi.count, "\(voce.spiegazione)")
        }
        #expect(Set(esito.note).count == esito.note.count)
        controllaPunti(esito)
    }

    @Test("Anche i punti di una risposta giusta hanno un motivo", arguments: Materiali.corso.chiavi.soluzioni.keys.filter { !$0.hasPrefix("E") }.sorted())
    func motiviDellaSoluzione(_ id: String) throws {
        controllaPunti(try Materiali.valuta(id, Materiali.soluzione(id).sql))
    }

    private func controllaPunti(_ esito: EsitoVerifica) {
        let voci = esito.attivita.hasPrefix("T") ? PunteggioProva.modulo(esito, punti: 3).voci
            : esito.attivita.hasPrefix("F") ? PunteggioProva.esame(esito, punti: 5).voci : []
        for voce in voci {
            let pulito = voce.motivo.trimmingCharacters(in: .whitespaces)
            #expect(!pulito.isEmpty && voce.motivo == pulito && !pulito.contains("  "), "\(voce.titolo): «\(voce.motivo)»")
        }
    }

    /// La lezione 8 mette in guardia proprio da questo: il risultato è giusto, la condizione no.
    @Test("'NULL' fra apici resta accettato dove il risultato è giusto, ma con un consiglio")
    func nullFraApici() throws {
        let lettura = try Materiali.valuta("E08.1", "SELECT id, nome FROM clienti WHERE email <> 'NULL';")
        #expect(lettura.giudizio == .corretta && lettura.note.contains { $0.contains("IS NOT NULL") }, "\(lettura.note)")
        let inserimento = try Materiali.valuta("E25.1", "INSERT INTO clienti VALUES (91, 'Dario', 'Genova', 'NULL');")
        #expect(inserimento.giudizio == .nonCorretta && inserimento.note.contains { $0.contains("è un testo") })
        #expect(inserimento.riscontro(.modificheIniziali)?.spiegazione.contains("la colonna email") == true)
    }

    /// Giuste, ma si può fare meglio: la nota non toglie punti.
    @Test("Una risposta giusta può avere una nota su ciò che manca", arguments: [
        ("E23.1", "SELECT citta FROM lettori WHERE id IN (1, 2, 3) UNION SELECT citta FROM lettori WHERE id >= 4;", "identificativi uno per uno"),
        ("E23.1", "SELECT citta FROM lettori WHERE id <= 3 UNION SELECT citta FROM lettori WHERE id >= 4;", nil),
        ("E27.2", "DELETE FROM interventi WHERE id = 3 AND ticket_id = 2;", nil),
        ("F6", Materiali.soluzione("F6").sql, "ripeti la lettura dopo ROLLBACK"),
        ("F6", Materiali.soluzione("F6").sql + " SELECT id, tecnico_id FROM ticket WHERE id = 8;", "ripeti la lettura dopo ROLLBACK"),
        ("F6", Materiali.soluzione("F6").sql + " SELECT id, tecnico_id FROM ticket WHERE id = 9;", nil),
        ("F6", Materiali.soluzione("F6").sql + " SELECT * FROM ticket;", nil),
        // Il consiglio sulla divisione rilegge i dati: non deve aggiungere altri dieci pezzi.
        ("E28.1", """
            BEGIN;
            WITH m AS (SELECT id, prezzo / scorte AS x FROM prodotti WHERE scorte > 0)
            UPDATE prodotti SET scorte = scorte + 10 WHERE id IN (SELECT id FROM m WHERE id = 3) RETURNING id, scorte;
            SELECT scorte FROM prodotti WHERE id = 3;
            ROLLBACK;
            """, "la divisione scarta i decimali"),
        // Qui la consegna non chiede di dimostrare nulla.
        ("E28.1", Materiali.soluzione("E28.1").sql, nil),
        ("T7.1", Materiali.soluzione("T7.1").sql, nil),
    ] as [(String, String, String?)])
    func noteDelleRisposteGiuste(_ id: String, _ sql: String, _ nota: String?) throws {
        let esito = try Materiali.valuta(id, sql)
        #expect(esito.giudizio == .corretta, "\(esito.riscontri.map(\.spiegazione))")
        if let nota { #expect(esito.note.contains { $0.contains(nota) }, "\(esito.note)") } else { #expect(esito.note.isEmpty, "\(esito.note)") }
    }

    // MARK: Motivi dei punti

    @Test("Nei punti di una prova il motivo riguarda ciò che è scritto nella risposta")
    func motiviDeiPunti() throws {
        // La risposta si ferma: non si sa quali tabelle avrebbe letto.
        let interrotta = try Materiali.valuta("T1.1", "SELECT titolo, anno, FROM libri;").punti
        for voce in CriterioPunto.allCases {
            #expect(interrotta.motivi[voce.rawValue] == "La risposta si interrompe prima della fine.", "\(voce)")
        }
        // Per controllare le chiavi esterne SQLite legge ordini da solo: nella risposta non c'è.
        let senzaOrdini = try Materiali.valuta("T7.2", """
            BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta'; DELETE FROM clienti WHERE id = 7; COMMIT;
            """).punti
        #expect(senzaOrdini.tabelleELegami == .nonSoddisfatto)
        #expect(senzaOrdini.motivi["tabelleELegami"]?.contains("Per rispondere serve anche ordini.") == true, "\(senzaOrdini.motivi)")
        // Senza BEGIN la modifica c'è, ma il punto del risultato si perde per la transazione.
        let senzaBegin = try Materiali.valuta("T7.2", """
            UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta';
            DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7);
            """).punti
        #expect(senzaBegin.tabelleELegami == .soddisfatto && senzaBegin.risultatoIniziale == .nonSoddisfatto)
        #expect(senzaBegin.motivi["risultatoIniziale"] == "La modifica c’è, ma non dentro una transazione.", "\(senzaBegin.motivi)")
        let vista = try Materiali.valuta("T8.1", "CREATE VIEW pagamento AS SELECT 1;").punti
        #expect(vista.motivi["condizioni"] == "Non trovo la vista pagamenti.")
        // Nella seconda serie il ticket 9 ha già un tecnico: anche con COMMIT lo stato finale è quello richiesto. Il motivo lo spiega.
        let confermata = try Materiali.valuta("F6", Materiali.soluzione("F6").sql.replacingOccurrences(of: "ROLLBACK", with: "COMMIT")).punti
        #expect(confermata.risultatoIniziale == .nonSoddisfatto && confermata.risultatoVariante == .soddisfatto && confermata.tecnica == .nonSoddisfatto)
        #expect(confermata.motivi["risultatoVariante"]?.hasSuffix("serviva comunque ROLLBACK.") == true, "\(confermata.motivi)")
        #expect(try Materiali.valuta("F6", Materiali.soluzione("F6").sql).punti.motivi["risultatoVariante"] == "Passaggi, stato finale e controllo sono quelli richiesti.")
    }

    @Test("Righe e valori sbagliati si distinguono, e un errore solo non toglie due punti")
    func righeOValori() throws {
        func punti(_ id: String, _ sql: String) throws -> (condizioni: String?, tecnica: StatoCriterio) {
            let punti = try Materiali.valuta(id, sql).punti
            return (punti.motivi["condizioni"], punti.tecnica)
        }
        let uguale = try punti("T3.1", "SELECT id, CASE WHEN reso >= scadenza THEN 'tardi' ELSE 'puntuale' END AS esito FROM prestiti WHERE reso IS NOT NULL;")
        #expect(uguale.condizioni == "Sui dati iniziali la colonna esito non ha i valori richiesti.")
        let euro = try punti("T8.1", "CREATE VIEW pagamenti AS SELECT o.id AS ordine_id, SUM(r.qta * r.unitario) / 100.0 AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.id;")
        #expect(euro.condizioni == "Sui dati iniziali la colonna cent della vista non ha i valori richiesti.")
        // Le righe sono giuste, ma senza id non si riconoscono.
        let senzaId = try punti("T1.1", "SELECT titolo FROM libri WHERE anno >= 2020 ORDER BY anno, id;")
        #expect(senzaId.condizioni == "Le colonne non sono quelle della consegna: non si può controllare se le righe sono giuste.")
        // Con una colonna in più le altre si riconoscono dal nome: le righe si controllano lo stesso.
        for (id, sql) in [
            ("T1.1", "SELECT id, titolo, anno FROM libri WHERE anno > 2020 ORDER BY anno, id;"),
            ("T2.1", "SELECT id, oggetto, priorita FROM ticket WHERE chiusura IS NULL AND priorita IN (1, 2);"),
            ("F2", "SELECT t.id, COALESCE(s.nome, 'da assegnare') AS referente, julianday('2026-03-10') - julianday(t.apertura) AS giorni, t.area FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id ORDER BY t.id;"),
            ("T8.1", "CREATE VIEW pagamenti AS SELECT o.id AS ordine_id, SUM(r.qta * r.unitario) AS cent, o.stato FROM ordini o JOIN righe r ON r.ordine_id = o.id GROUP BY o.id;"),
        ] {
            let motivo = try punti(id, sql).condizioni
            #expect(motivo?.hasPrefix("Sui dati iniziali le righe") == true && motivo?.contains("non sono quelli richiesti") == true, "\(id): \(motivo ?? "")")
        }
        #expect(try punti("T1.1", "SELECT id, titolo, anno FROM libri WHERE anno >= 2020 ORDER BY anno, id;").condizioni == "Le righe scelte sono quelle richieste su entrambe le serie.")

        // I calcoli sono giusti in ogni riga richiesta: mancano, o avanzano, soltanto righe.
        let giorni = "SELECT t.id, COALESCE(s.nome, 'da assegnare') AS referente, julianday('2026-03-10') - julianday(t.apertura) AS giorni FROM ticket t"
        let tempi = "WITH tempi AS (SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id GROUP BY t.tecnico_id, t.id)"
        for (id, sql) in [
            ("F2", giorni + " LEFT JOIN tecnici s ON s.id = t.tecnico_id ORDER BY t.id;"),
            ("F2", giorni + " JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL ORDER BY t.id;"),
            ("F4", "SELECT s.id, COUNT(DISTINCT t.id) AS n, COALESCE(SUM(i.minuti), 0) AS minuti FROM tecnici s JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id GROUP BY s.id ORDER BY s.id;"),
            ("F3", """
                SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte, ROUND(100.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*), 1) AS pct
                FROM ticket GROUP BY area;
                """),
            ("F8", tempi + ", pos AS (SELECT tecnico_id, id, minuti, ROW_NUMBER() OVER (PARTITION BY tecnico_id ORDER BY minuti DESC, id) AS rn FROM tempi) SELECT tecnico_id, id, minuti FROM pos WHERE rn = 1 ORDER BY tecnico_id;"),
        ] {
            let esito = try punti(id, sql)
            #expect(esito.condizioni?.hasPrefix("Sui dati iniziali le righe scelte") == true, "\(id): \(esito.condizioni ?? "")")
            #expect(esito.tecnica == .daRivedere, "\(id): i calcoli non vanno detti sbagliati")
        }
    }

    @Test("Quanti punti ha accertato il programma, al singolare e al plurale")
    func origineDeiPunti() {
        func origine(_ verificati: Int, _ dichiarati: Int = 0, _ attesa: Int = 0) -> String {
            EsitoProva(stato: .nonSuperata, puntiVerificati: verificati, puntiDichiarati: dichiarati, puntiInAttesa: attesa,
                       massimo: 10, soglia: 8, requisiti: []).origine
        }
        #expect(origine(1) == "1 punto verificato dal programma.")
        #expect(origine(10) == "10 punti verificati dal programma.")
        #expect(origine(7, 1) == "7 punti verificati dal programma, 1 dichiarato nell’autovalutazione.")
        #expect(origine(0, 2, 1) == "0 punti verificati dal programma, 2 dichiarati nell’autovalutazione. 1 in attesa della tua autovalutazione.")
    }
}
