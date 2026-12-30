import Foundation
import Testing
@testable import SQLForgeCore

/// Un errore realistico da principiante e ciò che la correzione deve dire.
struct ErroreStudente: CustomTestStringConvertible, Sendable {
    let id: String
    let sql: String
    let nota: String
    /// Il riscontro che deve spiegare l'errore, quando la specifica chiede proprio quel controllo.
    let aspetto: Aspetto?
    /// Vero se la risposta cambia dati o oggetti che la consegna non nomina: azzera la prova.
    /// Assente quando la modifica è quella richiesta ma non viene annullata: la specifica pretende
    /// il rifiuto, non dice se valga anche come modifica estranea.
    let estranea: Bool?

    init(_ id: String, _ sql: String, _ nota: String, _ aspetto: Aspetto? = nil, estranea: Bool? = false) {
        self.id = id
        self.sql = sql
        self.nota = nota
        self.aspetto = aspetto
        self.estranea = estranea
    }

    var testDescription: String { "\(id) • \(nota)" }
}

/// Risposte sbagliate che non devono passare.
@Suite("Risposte da rifiutare")
struct RifiutiTests {
    /// Errori che il programma può accertare: il giudizio dev'essere «non corretta».
    static let casi: [ErroreStudente] = modulo1 + modulo2 + modulo3 + modulo4
        + modulo5 + modulo6 + modulo7 + modulo8 + esame

    static let conPunti = Set(Materiali.corso.attivitaSQL
        .filter { $0.genere == .prova || $0.genere == .compito }.map(\.id))

    @Test("Ogni attività ha almeno due errori realistici")
    func copertura() {
        let numero = Dictionary(grouping: Self.casi, by: \.id).mapValues(\.count)
        let attivita = Materiali.corso.attivitaSQL.filter { $0.genere != .esempio }.map(\.id)
        #expect(attivita.count == 120)
        for id in attivita { #expect(numero[id, default: 0] >= 2, "\(id)") }
        let note = Set(attivita)
        let sconosciute = (Self.casi + Self.nascosti).map(\.id).filter { !note.contains($0) }
        #expect(sconosciute.isEmpty)
    }

    @Test("Rifiutata con una spiegazione", arguments: casi)
    func rifiutata(_ errore: ErroreStudente) throws {
        let esito = try Materiali.valuta(errore.id, errore.sql)
        #expect(esito.giudizio == .nonCorretta, "\(errore.sql)")
        let sbagliati = esito.riscontri.filter { $0.stato == .nonSoddisfatto }
        let muti = sbagliati.filter { $0.spiegazione.isEmpty }
        #expect(!sbagliati.isEmpty)
        #expect(muti.isEmpty)
        if let aspetto = errore.aspetto {
            let trovati = sbagliati.map(\.aspetto)
            #expect(trovati.contains(aspetto), "\(trovati.map(\.titolo)) — \(errore.sql)")
        }
        if let estranea = errore.estranea { #expect(esito.modificaEstranea == estranea, "\(errore.sql)") }

        guard Self.conPunti.contains(errore.id) else { return }
        let punti = esito.punti
        let stati = [punti.tabelleELegami, punti.condizioni, punti.tecnica,
                     punti.risultatoIniziale, punti.risultatoVariante]
        let persi = stati.filter { $0 == .nonSoddisfatto }.count
        #expect(esito.modificaEstranea || persi > 0, "Una risposta sbagliata non può avere cinque punti: \(errore.sql)")
    }

    /// Errori che le due serie di dati non rivelano, perché per caso danno le stesse righe.
    ///
    /// La specifica vieta di «attribuire un superamento automatico basato solo su valori
    /// coincidenti» e LEGGIMI ricorda che due insiemi di prova non dimostrano la correttezza
    /// generale: qui basta che il programma non dichiari corretta la risposta.
    /// La media calcolata sui dati visibili, o un numero vicino, darebbe le stesse righe sulle due serie del corso.
    @Test("Una soglia scritta a mano al posto della media non passa", arguments: 14...36)
    func sogliaScrittaAMano(_ soglia: Int) throws {
        for pezzi in ["\(soglia)", "\(soglia).5"] {
            let esito = try Materiali.valuta("T6.2", """
                WITH tot AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria)
                SELECT categoria, pezzi FROM tot WHERE pezzi > \(pezzi);
                """)
            #expect(esito.serie.map(\.corrisponde) == [true, true] && esito.giudizio == .daRivedere, "\(pezzi)")
        }
    }

    @Test("Un errore che i dati non rivelano non passa come corretto", arguments: nascosti)
    func nonPassa(_ errore: ErroreStudente) throws {
        let esito = try Materiali.valuta(errore.id, errore.sql)
        #expect(esito.giudizio != .corretta, "\(errore.sql)")
        guard Self.conPunti.contains(errore.id) else { return }
        let punti = esito.punti
        let stati = [punti.tabelleELegami, punti.condizioni, punti.tecnica,
                     punti.risultatoIniziale, punti.risultatoVariante]
        let pieni = stati.filter { $0 == .soddisfatto }.count
        #expect(pieni < 5, "Cinque punti verificati a una risposta sbagliata: \(errore.sql)")
    }

    // MARK: Istruzioni di contorno

    /// La risposta corretta è l'ultima lettura, come dice la nota del programma: ciò che manca lì
    /// non può arrivare da un'altra istruzione scritta prima.
    static let contorno: [ErroreStudente] = [
        // La tecnica imposta compare solo in una prova iniziale.
        .init("E21.3", """
            SELECT id FROM clienti WHERE id IN (SELECT cliente_id FROM ordini);
            SELECT DISTINCT c.id, c.nome FROM clienti c JOIN ordini o ON o.cliente_id = c.id WHERE o.stato = 'aperto';
            """, "IN solo nella prova iniziale", .tecnica),
        .init("T6.1", """
            SELECT t.id FROM ticket t WHERE NOT EXISTS (SELECT 1 FROM interventi i WHERE i.ticket_id = t.id);
            SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND id NOT IN (SELECT ticket_id FROM interventi);
            """, "NOT EXISTS solo nella prova iniziale", .tecnica),
        .init("T6.2", """
            WITH tot AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria) SELECT AVG(pezzi) FROM tot;
            SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria
            HAVING SUM(scorte) > (SELECT AVG(p) FROM (SELECT SUM(scorte) AS p FROM prodotti GROUP BY categoria));
            """, "CTE solo nella prova iniziale", .tecnica),
        .init("F5", """
            WITH aperti AS (SELECT id FROM ticket WHERE chiusura IS NULL) SELECT COUNT(*) FROM aperti;
            SELECT id, oggetto FROM (SELECT t.id, t.oggetto, COALESCE(SUM(i.minuti), 0) AS m FROM ticket t
                                     LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.chiusura IS NULL GROUP BY t.id)
            WHERE m > (SELECT AVG(m) FROM (SELECT COALESCE(SUM(i.minuti), 0) AS m FROM ticket t
                                           LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.chiusura IS NULL GROUP BY t.id));
            """, "CTE solo nella prova iniziale", .tecnica),
        // Il risultato è scritto a mano, dopo aver guardato la tabella.
        .init("E02.2", """
            SELECT * FROM libri;
            SELECT 'Romanzo' AS genere UNION SELECT 'Giallo' UNION SELECT 'Saggio' UNION SELECT 'Poesia';
            """, "valori scritti a mano dopo una lettura", .generalita),
        .init("E07.2", "SELECT * FROM libri; SELECT 'Il ponte' AS titolo;", "valore scritto a mano dopo una lettura", .generalita),
        .init("T3.2", """
            SELECT * FROM prodotti;
            SELECT 'AGENDA' AS articolo, 60 AS euro UNION SELECT 'ASTUCCIO', 0;
            """, "valori scritti a mano dopo una lettura", .generalita),
    ]

    @Test("Tecnica e tabelle si cercano nella lettura corretta, non nelle istruzioni di contorno", arguments: contorno)
    func soloNelContorno(_ errore: ErroreStudente) throws {
        let esito = try Materiali.valuta(errore.id, errore.sql)
        #expect(esito.giudizio == .nonCorretta, "\(errore.sql)")
        let sbagliati = esito.riscontri.filter { $0.stato == .nonSoddisfatto }.map(\.aspetto)
        if let aspetto = errore.aspetto {
            #expect(sbagliati.contains(aspetto), "\(sbagliati.map(\.titolo)) — \(errore.sql)")
        }
    }

    // MARK: Spiegazioni

    /// La modifica è proprio quella chiesta dalla consegna, ma resta nell'archivio.
    static let nonAnnullate: [ErroreStudente] = [
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorte FROM prodotti WHERE id = 3; COMMIT;", "COMMIT"),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorte FROM prodotti WHERE id = 3;", "ROLLBACK dimenticato"),
        .init("T7.1", "BEGIN; INSERT INTO lettori (id, nome, citta) VALUES (92, 'Tea', 'Bari'); SELECT nome FROM lettori WHERE id = 92; COMMIT;", "COMMIT"),
        .init("T7.1", "BEGIN; INSERT INTO lettori (id, nome, citta) VALUES (92, 'Tea', 'Bari'); SELECT nome FROM lettori WHERE id = 92;", "ROLLBACK dimenticato"),
        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9; COMMIT;
            """, "COMMIT"),
        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            """, "ROLLBACK dimenticato"),
    ]

    @Test("Chi non annulla legge che manca ROLLBACK, non che la modifica era fuori consegna", arguments: nonAnnullate)
    func spiegazioneAnnullamento(_ errore: ErroreStudente) throws {
        let esito = try Materiali.valuta(errore.id, errore.sql)
        #expect(esito.giudizio == .nonCorretta)
        #expect(esito.annullamentoEffettivo == false)
        let transazione = try #require(esito.riscontro(.transazione))
        #expect(transazione.stato == .nonSoddisfatto)
        #expect(transazione.spiegazione.contains("ROLLBACK"), "\(transazione.spiegazione)")
        // La consegna chiede proprio quella modifica: dire il contrario confonde.
        let smentite = esito.riscontri.map(\.spiegazione).filter { $0.contains("la consegna non chiede di toccarl") }
        #expect(smentite.isEmpty, "\(smentite)")
    }

    @Test("F6 senza le due condizioni: il punto delle condizioni non risulta ottenuto")
    func condizioniF6() throws {
        // Nella variante il ticket 9 è già del tecnico 1: senza condizioni la modifica lo tocca.
        let esito = try Materiali.valuta("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9;
            SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;
            """)
        #expect(esito.giudizio == .nonCorretta)
        #expect(esito.modificaEstranea)
        #expect(esito.punti.condizioni == .nonSoddisfatto,
                "\(esito.punti.motivi[CriterioPunto.condizioni.rawValue] ?? "")")
    }

    @Test("In una consegna di lettura il messaggio nomina il comando scritto davvero", arguments: [
        ("INSERT", "INSERT INTO prodotti (id, nome, categoria, prezzo, scorte) VALUES (99, 'Gomma', 'Scrittura', 90, 5);"),
        ("UPDATE", "UPDATE prodotti SET scorte = 0;"),
        ("DELETE", "DELETE FROM righe;"),
        ("CREATE VIEW", "CREATE VIEW elenco AS SELECT nome FROM prodotti;"),
        ("CREATE TABLE", "CREATE TABLE elenco (nome TEXT);"),
        ("CREATE INDEX", "CREATE INDEX idx_nome ON prodotti (nome);"),
        ("DROP TABLE", "DROP TABLE righe;"),
        ("ALTER TABLE", "ALTER TABLE prodotti ADD COLUMN nota TEXT;"),
    ] as [(String, String)])
    func comandoBloccato(_ comando: String, _ sql: String) throws {
        let esito = try Materiali.valuta("E01.1", sql + " SELECT nome FROM prodotti;")
        #expect(esito.giudizio == .nonCorretta)
        let spiegazione = esito.riscontro(.esecuzione)?.spiegazione ?? ""
        #expect(spiegazione.contains("Il comando \(comando) "), "\(spiegazione)")
    }

    // MARK: Modulo 1

    static let modulo1: [ErroreStudente] = [
        .init("E01.1", "SELECT nome, scorte FROM prodotti;", "colonna in più", .colonne),
        .init("E01.1", "SELECT * FROM prodotti;", "tutte le colonne", .colonne),
        .init("E01.1", "SELECT nome FROM prodotti LIMIT 10;", "numero di righe preso dal risultato", .righeVariante),
        .init("E01.1", """
            SELECT 'Penna' AS nome UNION ALL SELECT 'Matita' UNION ALL SELECT 'Quaderno' UNION ALL SELECT 'Agenda'
            UNION ALL SELECT 'Zaino' UNION ALL SELECT 'Astuccio' UNION ALL SELECT 'Blocco'
            UNION ALL SELECT 'Righello' UNION ALL SELECT 'Pennello' UNION ALL SELECT 'Cartella';
            """, "valori copiati a mano", .generalita),
        .init("E01.2", "SELECT nome, citta FROM clienti;", "manca id", .colonne),
        .init("E01.2", "SELECT id, citta, nome FROM clienti;", "colonne scambiate", .righeIniziali),
        .init("E01.2", "SELECT id, nome, città FROM clienti;", "campo scritto con l’accento", .esecuzione),
        .init("E01.3", "SELECT anno, titolo FROM libri;", "colonne scambiate", .righeIniziali),
        .init("E01.3", "SELECT nome, prezzo FROM prodotti;", "tabella di un altro scenario", .esecuzione),
        .init("E01.3", "SELECT titolo FROM libri;", "manca l’anno", .colonne),

        .init("E02.1", "SELECT nome, prezzo FROM prodotti;", "alias richiesto mancante", .nomi),
        .init("E02.1", "SELECT nome AS centesimi, prezzo FROM prodotti;", "alias sulla colonna sbagliata", .nomi),
        .init("E02.1", "SELECT nome, prezzo / 100.0 AS centesimi FROM prodotti;", "conversione non richiesta", .righeIniziali),
        .init("E02.2", "SELECT genere FROM libri;", "ripetizioni non eliminate", .righeIniziali),
        .init("E02.2", "SELECT DISTINCT genere, titolo FROM libri;", "DISTINCT su due colonne", .colonne),
        .init("E02.2", "SELECT 'Romanzo' AS genere UNION SELECT 'Giallo' UNION SELECT 'Saggio' UNION SELECT 'Poesia';",
              "valori costanti senza tabella, giusti su entrambe le serie", .generalita),
        .init("E02.3", "SELECT area, priorita FROM ticket;", "ripetizioni non eliminate", .righeIniziali),
        .init("E02.3", "SELECT DISTINCT priorita, area FROM ticket;", "colonne scambiate", .righeIniziali),
        .init("E02.3", "SELECT area, priorita FROM ticket GROUP BY area;", "gruppo su una sola colonna", .righeIniziali),

        .init("E03.1", "SELECT id, titolo FROM libri ORDER BY titolo;", "spareggio mancante", .ordinamento),
        .init("E03.1", "SELECT id, titolo FROM libri ORDER BY titolo, id DESC;", "spareggio al contrario", .ordinamento),
        .init("E03.1", "SELECT id, titolo FROM (SELECT id, titolo FROM libri ORDER BY titolo, id);", "ordine solo nella sottoquery", .ordinamento),
        .init("E03.1", "SELECT titolo, id FROM libri ORDER BY titolo, id;", "colonne scambiate", .righeIniziali),
        .init("E03.2", "SELECT id, scorte FROM prodotti ORDER BY scorte LIMIT 4;", "spareggio mancante", .ordinamento),
        .init("E03.2", "SELECT id, scorte FROM prodotti ORDER BY scorte DESC, id LIMIT 4;", "ordine al contrario", .righeIniziali),
        .init("E03.2", "SELECT id, scorte FROM prodotti ORDER BY scorte, id;", "LIMIT dimenticato", .righeIniziali),
        .init("E03.2", """
            SELECT id, scorte FROM (SELECT id, scorte, ROW_NUMBER() OVER (ORDER BY scorte) AS posto FROM prodotti)
            WHERE posto <= 4 ORDER BY posto;
            """, "classifica senza spareggio", .ordinamento),
        .init("E03.3", "SELECT id, titolo, anno FROM libri ORDER BY anno DESC LIMIT 2;", "spareggio mancante", .ordinamento),
        .init("E03.3", "SELECT id, titolo, anno FROM libri ORDER BY anno, id LIMIT 2;", "dal più vecchio", .righeIniziali),
        .init("E03.3", "SELECT id, titolo, anno FROM libri WHERE anno >= 2024 ORDER BY anno DESC, id;", "soglia ricavata dal risultato", .righeVariante),

        .init("E04.1", "SELECT id, nome FROM clienti WHERE citta = 'roma';", "maiuscola dimenticata", .righeIniziali),
        .init("E04.1", "SELECT id, nome FROM clienti WHERE id IN (1, 3, 7);", "id copiati dal risultato", .generalita),
        .init("E04.1", "SELECT id, nome FROM clienti WHERE citta = Roma;", "apici dimenticati", .esecuzione),
        .init("E04.2", "SELECT nome FROM prodotti WHERE prezzo <= 500;", "<= al posto di <", .righeIniziali),
        .init("E04.2", "SELECT nome FROM prodotti WHERE prezzo < 5;", "euro confrontati con centesimi", .righeIniziali),
        .init("E04.3", "SELECT id, oggetto FROM ticket WHERE priorita <> 3;", "ordine giusto solo per caso", .ordinamento),
        .init("E04.3", "SELECT id, oggetto FROM ticket WHERE priorita = 3 ORDER BY id;", "condizione al contrario", .righeIniziali),
        .init("E04.3", "SELECT id, oggetto FROM ticket WHERE priorita <> 3 ORDER BY id DESC;", "ordine al contrario", .ordinamento),

        .init("T1.1", "SELECT id, titolo FROM libri WHERE anno > 2020 ORDER BY anno, id;", "anno di confine escluso", .righeIniziali),
        .init("T1.1", "SELECT id, titolo FROM libri WHERE anno >= 2020 ORDER BY anno;", "spareggio mancante", .ordinamento),
        .init("T1.1", "SELECT id, titolo, anno FROM libri WHERE anno >= 2020 ORDER BY anno, id;", "colonna in più", .colonne),
        .init("T1.1", "SELECT id, titolo FROM libri WHERE anno >= 2020 ORDER BY id;", "ordine sbagliato", .ordinamento),
        .init("T1.2", "SELECT id, nome FROM prodotti ORDER BY prezzo, id LIMIT 2;", "scorte non controllate", .righeIniziali),
        .init("T1.2", "SELECT id, nome FROM prodotti WHERE scorte >= 0 ORDER BY prezzo, id LIMIT 2;", "zero non è positivo", .righeIniziali),
        .init("T1.2", "SELECT id, nome FROM prodotti WHERE scorte > 0 ORDER BY prezzo LIMIT 2;", "spareggio mancante", .ordinamento),
    ]

    // MARK: Modulo 2

    static let modulo2: [ErroreStudente] = [
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' OR prezzo > 300;", "OR al posto di AND", .righeIniziali),
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' AND prezzo / 100 > 3;", "divisione intera", .righeIniziali),
        .init("E05.2", "SELECT titolo FROM libri WHERE genere = 'Romanzo';", "negazione dimenticata", .righeIniziali),
        .init("E05.2", "SELECT titolo FROM libri WHERE genere <> 'romanzo';", "maiuscola dimenticata", .righeIniziali),
        .init("E05.3", "SELECT id FROM ticket WHERE area = 'Rete' OR area = 'Hardware' AND priorita = 1;", "parentesi mancanti", .righeIniziali),
        .init("E05.3", "SELECT id FROM ticket WHERE area = 'Rete' AND area = 'Hardware' AND priorita = 1;", "due aree nella stessa riga", .righeIniziali),
        .init("E05.3", "SELECT id FROM ticket WHERE id IN (2, 5, 8);", "id copiati dal risultato", .generalita),

        .init("E06.1", "SELECT nome, citta FROM clienti WHERE citta = 'Bari' AND citta = 'Torino';", "AND al posto di OR", .righeIniziali),
        .init("E06.1", "SELECT nome, citta FROM clienti WHERE citta = 'Bari' OR 'Torino';", "secondo confronto incompleto", .righeIniziali),
        .init("E06.2", "SELECT titolo, anno FROM libri WHERE anno > 2018 AND anno < 2022;", "estremi esclusi", .righeIniziali),
        .init("E06.2", "SELECT titolo, anno FROM libri WHERE anno BETWEEN 2022 AND 2018;", "estremi invertiti", .righeIniziali),
        .init("E06.3", "SELECT id, nome FROM prodotti WHERE (categoria <> 'Carta' OR categoria <> 'Disegno') AND scorte BETWEEN 1 AND 10 ORDER BY id;", "condizione sempre vera", .righeIniziali),
        .init("E06.3", "SELECT id, nome FROM prodotti WHERE categoria NOT IN ('Carta', 'Disegno') AND scorte BETWEEN 0 AND 10 ORDER BY id;", "zero incluso", .righeIniziali),
        .init("E06.3", "SELECT id, nome FROM prodotti WHERE categoria NOT IN ('Carta', 'Disegno') AND scorte BETWEEN 1 AND 10;", "ordine giusto solo per caso", .ordinamento),

        .init("E07.1", "SELECT nome FROM prodotti WHERE nome LIKE '%Pen%';", "contiene al posto di inizia", .righeVariante),
        .init("E07.1", "SELECT nome FROM prodotti WHERE nome = 'Pen%';", "= al posto di LIKE", .righeIniziali),
        .init("E07.2", "SELECT titolo FROM libri WHERE titolo LIKE 'on%';", "inizia al posto di contiene", .righeIniziali),
        .init("E07.2", "SELECT titolo FROM libri WHERE titolo LIKE '%o%n%';", "lettere non vicine", .righeIniziali),
        .init("E07.3", "SELECT id, nome FROM clienti WHERE nome LIKE '%a';", "lunghezza non controllata", .righeIniziali),
        .init("E07.3", "SELECT id, nome FROM clienti WHERE nome LIKE '_a';", "un solo carattere prima della a", .righeIniziali),

        .init("E08.1", "SELECT id, nome FROM clienti WHERE email <> NULL;", "NULL confrontato con <>", .righeIniziali),
        .init("E08.1", "SELECT id, nome FROM clienti WHERE email IS NULL;", "condizione al contrario", .righeIniziali),
        .init("E08.2", "SELECT id, oggetto FROM ticket WHERE chiusura = NULL AND tecnico_id = NULL;", "NULL confrontato con =", .righeIniziali),
        .init("E08.2", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL;", "aperti anche con tecnico", .righeIniziali),
        .init("E08.2", "SELECT id, oggetto FROM ticket WHERE id IN (4, 9);", "id copiati dal risultato", .generalita),
        .init("E08.3", "SELECT id, email AS contatto FROM clienti;", "NULL non sostituiti", .righeIniziali),
        .init("E08.3", "SELECT id, COALESCE(email, 'Assente') AS contatto FROM clienti;", "testo con la maiuscola", .righeIniziali),
        .init("E08.3", "SELECT id, CASE email WHEN NULL THEN 'assente' ELSE email END AS contatto FROM clienti;", "WHEN NULL non è mai vero", .righeIniziali),

        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE chiusura = NULL AND priorita IN (1, 2) AND oggetto LIKE 'Errore%';", "NULL confrontato con =", .righeIniziali),
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND priorita = 1 OR priorita = 2 AND oggetto LIKE 'Errore%';", "parentesi mancanti", .righeIniziali),
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND priorita IN (1, 2);", "oggetto non controllato", .righeIniziali),
        .init("T2.1", "SELECT oggetto, id FROM ticket WHERE chiusura IS NULL AND priorita IN (1, 2) AND oggetto LIKE 'Errore%';", "colonne scambiate", .righeIniziali),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE email = NULL AND citta IN ('Bari', 'Milano');", "NULL confrontato con =", .righeIniziali),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE email IS NULL;", "città non controllata", .righeIniziali),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE id IN (2, 6, 8);", "id copiati dal risultato, giusti su entrambe le serie", .generalita),
    ]

    // MARK: Modulo 3

    static let modulo3: [ErroreStudente] = [
        .init("E09.1", "SELECT nome, prezzo / 100 AS euro FROM prodotti;", "divisione intera", .righeIniziali),
        .init("E09.1", "SELECT nome, prezzo / 100.0 FROM prodotti;", "alias richiesto mancante", .nomi),
        .init("E09.2", "SELECT id, minuti / 60.0 AS ore FROM interventi;", "arrotondamento mancante", .arrotondamento),
        .init("E09.2", "SELECT id, ROUND(minuti / 60, 2) AS ore FROM interventi;", "divisione intera", .righeIniziali),
        .init("E09.2", "SELECT id, ROUND(minuti / 60.0, 1) AS ore FROM interventi;", "un decimale al posto di due", .righeIniziali),
        .init("E09.3", "SELECT id, prezzo * scorte AS valore FROM prodotti ORDER BY valore DESC LIMIT 3;", "spareggio mancante", .ordinamento),
        .init("E09.3", "SELECT id, prezzo * scorte AS valore FROM prodotti ORDER BY prezzo DESC, id LIMIT 3;", "ordine per prezzo", .righeIniziali),
        .init("E09.3", "SELECT id, prezzo * scorte AS valore FROM prodotti ORDER BY valore DESC, id DESC LIMIT 3;", "spareggio al contrario", .ordinamento),

        .init("E10.1", "SELECT titolo, LENGTH(titolo) FROM libri;", "alias richiesto mancante", .nomi),
        .init("E10.1", "SELECT LENGTH(titolo) AS lunghezza, titolo FROM libri;", "colonne scambiate", .righeIniziali),
        .init("E10.2", "SELECT LOWER(oggetto) AS voce FROM ticket WHERE LENGTH(oggetto) > 12;", "confine sbagliato", .righeIniziali),
        .init("E10.2", "SELECT LOWER(oggetto) AS voce FROM ticket WHERE LENGTH(oggetto) >= 11;", ">= al posto di >", .righeIniziali),
        .init("E10.2", "SELECT oggetto AS voce FROM ticket WHERE LENGTH(oggetto) > 11;", "minuscolo dimenticato", .righeIniziali),
        .init("E10.3", "SELECT nome || ' / ' || email AS scheda FROM clienti;", "NULL cancella tutto il testo", .righeIniziali),
        .init("E10.3", "SELECT nome || '/' || COALESCE(email, 'n.d.') AS scheda FROM clienti;", "spazi mancanti", .righeIniziali),
        .init("E10.3", "SELECT COALESCE(nome || ' / ' || email, 'n.d.') AS scheda FROM clienti;", "nome perso con l’email", .righeIniziali),

        .init("E11.1", "SELECT id FROM ordini WHERE data > '2026-02-01' AND data < '2026-03-01';", "primo giorno escluso", .righeIniziali),
        .init("E11.1", "SELECT id FROM ordini WHERE data BETWEEN '2026-02-01' AND '2026-03-01';", "primo marzo incluso", .righeIniziali),
        .init("E11.2", "SELECT id, date(scadenza, '+7 days') AS proroga FROM prestiti;", "anche i prestiti resi", .righeIniziali),
        .init("E11.2", "SELECT id, scadenza + 7 AS proroga FROM prestiti WHERE reso IS NULL;", "somma su un testo", .righeIniziali),
        .init("E11.3", "SELECT id, julianday(chiusura) - julianday(apertura) AS giorni FROM ticket;", "anche i ticket aperti", .righeIniziali),
        .init("E11.3", "SELECT id, chiusura - apertura AS giorni FROM ticket WHERE chiusura IS NOT NULL;", "differenza fra testi", .righeIniziali),
        .init("E11.3", "SELECT id, julianday(apertura) - julianday(chiusura) AS giorni FROM ticket WHERE chiusura IS NOT NULL;", "date invertite", .righeIniziali),

        .init("E12.1", "SELECT id, CASE WHEN priorita = 1 THEN 'urgente' END AS classe FROM ticket;", "ELSE dimenticato", .righeIniziali),
        .init("E12.1", "SELECT id, CASE WHEN priorita <= 2 THEN 'urgente' ELSE 'normale' END AS classe FROM ticket;", "soglia sbagliata", .righeIniziali),
        .init("E12.2", """
            SELECT id, CASE WHEN reso IS NOT NULL THEN 'reso' WHEN scadenza <= '2026-03-10' THEN 'scaduto'
                            ELSE 'attivo' END AS stato FROM prestiti;
            """, "il termine del 10 marzo è ancora valido", .righeIniziali),
        .init("E12.2", """
            SELECT id, CASE WHEN scadenza < '2026-03-10' THEN 'scaduto' WHEN reso IS NOT NULL THEN 'reso'
                            ELSE 'attivo' END AS stato FROM prestiti;
            """, "scadenza controllata prima del reso", .righeIniziali),
        .init("E12.2", """
            SELECT id, CASE WHEN reso IS NOT NULL THEN 'reso' WHEN scadenza < date('now') THEN 'scaduto'
                            ELSE 'attivo' END AS stato FROM prestiti;
            """, "data del sistema", .dataConsegna),
        .init("E12.3", "SELECT id, CASE WHEN prezzo < 1000 THEN 'B' WHEN prezzo < 300 THEN 'A' ELSE 'C' END AS fascia FROM prodotti;", "soglie in ordine sbagliato", .righeIniziali),
        .init("E12.3", "SELECT id, CASE WHEN prezzo < 300 THEN 'A' WHEN prezzo < 1000 THEN 'B' END AS fascia FROM prodotti;", "ELSE dimenticato", .righeIniziali),
        .init("E12.3", "SELECT id, CASE WHEN prezzo < 3 THEN 'A' WHEN prezzo < 10 THEN 'B' ELSE 'C' END AS fascia FROM prodotti;", "soglie in euro", .righeIniziali),

        .init("T3.1", "SELECT id, CASE WHEN reso >= scadenza THEN 'tardi' ELSE 'puntuale' END AS esito FROM prestiti WHERE reso IS NOT NULL;", "reso nell’ultimo giorno utile", .righeIniziali),
        .init("T3.1", "SELECT id, CASE WHEN reso > scadenza THEN 'tardi' ELSE 'puntuale' END AS esito FROM prestiti;", "anche i prestiti aperti", .righeIniziali),
        .init("T3.1", "SELECT id, CASE WHEN reso > scadenza THEN 'in ritardo' ELSE 'puntuale' END AS esito FROM prestiti WHERE reso IS NOT NULL;", "etichetta diversa", .righeIniziali),
        .init("T3.2", "SELECT nome AS articolo, prezzo * scorte / 100.0 AS euro FROM prodotti WHERE nome LIKE 'A%';", "maiuscolo dimenticato", .righeIniziali),
        .init("T3.2", "SELECT UPPER(nome) AS articolo, prezzo * scorte / 100.0 AS euro FROM prodotti WHERE nome LIKE '%A%';", "contiene al posto di inizia", .righeIniziali),
        .init("T3.2", "SELECT UPPER(nome) AS articolo, prezzo * scorte / 100.0 FROM prodotti WHERE nome LIKE 'A%';", "alias richiesto mancante", .nomi),
    ]

    // MARK: Modulo 4

    static let modulo4: [ErroreStudente] = [
        .init("E13.1", "SELECT COUNT(reso) AS aperti FROM prestiti;", "contati quelli restituiti", .righeIniziali),
        .init("E13.1", "SELECT COUNT(*) AS aperti FROM prestiti WHERE reso = NULL;", "NULL confrontato con =", .righeIniziali),
        .init("E13.1", "SELECT 5 AS aperti;", "valore copiato dal risultato", .generalita),
        .init("E13.2", "SELECT MIN(prezzo) AS minimo, MAX(prezzo) AS massimo, SUM(prezzo) / COUNT(*) AS media FROM prodotti;", "media con divisione intera", .righeVariante),
        .init("E13.2", "SELECT MAX(prezzo) AS minimo, MIN(prezzo) AS massimo, AVG(prezzo) AS media FROM prodotti;", "minimo e massimo scambiati", .righeIniziali),
        .init("E13.3", "SELECT SUM(minuti) AS totale, COUNT(ticket_id) AS serviti FROM interventi;", "COUNT senza DISTINCT", .righeIniziali),
        .init("E13.3", "SELECT SUM(minuti) AS serviti, COUNT(DISTINCT ticket_id) AS totale FROM interventi;", "alias scambiati", .nomi),

        .init("E14.1", "SELECT stato, COUNT(*) AS quanti FROM ordini GROUP BY stato;", "ordine giusto solo per caso", .ordinamento),
        .init("E14.1", "SELECT stato, COUNT(*) AS quanti FROM ordini GROUP BY stato ORDER BY stato DESC;", "ordine al contrario", .ordinamento),
        .init("E14.2", "SELECT area, priorita, COUNT(*) AS n FROM ticket GROUP BY area;", "manca una chiave del gruppo", .righeIniziali),
        .init("E14.2", "SELECT area, priorita, COUNT(*) FROM ticket GROUP BY area, priorita;", "alias richiesto mancante", .nomi),
        .init("E14.3", "SELECT strftime('%m', data) AS mese, COUNT(*) AS n FROM ordini WHERE stato = 'pagato' GROUP BY mese ORDER BY mese;", "mese senza anno", .righeIniziali),
        .init("E14.3", "SELECT strftime('%Y-%m', data) AS mese, COUNT(*) AS n FROM ordini GROUP BY mese ORDER BY mese;", "stato non controllato", .righeIniziali),
        .init("E14.3", "SELECT strftime('%Y-%m', data) AS mese, COUNT(*) AS n FROM ordini WHERE stato = 'pagato' GROUP BY mese;", "ordine giusto solo per caso", .ordinamento),

        .init("E15.1", "SELECT genere, COUNT(*) AS n FROM libri GROUP BY genere HAVING COUNT(*) > 2;", "> al posto di >=", .righeIniziali),
        .init("E15.1", "SELECT genere, COUNT(*) AS n FROM libri WHERE COUNT(*) >= 2 GROUP BY genere;", "conteggio in WHERE", .esecuzione),
        .init("E15.2", "SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id HAVING COUNT(*) >= 2;", "stato non controllato", .righeIniziali),
        .init("E15.2", "SELECT cliente_id, COUNT(*) AS n FROM ordini WHERE stato = 'pagato' GROUP BY cliente_id HAVING COUNT(*) > 2;", "> al posto di >=", .righeIniziali),
        .init("E15.3", "SELECT categoria, SUM(scorte) AS pezzi FROM prodotti WHERE scorte < 20 GROUP BY categoria ORDER BY pezzi, categoria;", "filtro sulle righe al posto del totale", .righeIniziali),
        .init("E15.3", "SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria HAVING SUM(scorte) < 20 ORDER BY pezzi;", "spareggio mancante", .ordinamento),

        .init("E16.1", "SELECT citta, COUNT(*) AS mancanti FROM clienti WHERE email IS NULL GROUP BY citta;", "città con zero perse", .righeIniziali),
        .init("E16.1", "SELECT citta, SUM(CASE WHEN email IS NULL THEN 1 END) AS mancanti FROM clienti GROUP BY citta;", "NULL al posto di zero", .righeIniziali),
        .init("E16.1", "SELECT citta, COUNT(email IS NULL) AS mancanti FROM clienti GROUP BY citta;", "COUNT conta anche i falsi", .righeIniziali),
        .init("E16.2", "SELECT 100 * COUNT(reso) / COUNT(*) AS percentuale FROM prestiti;", "divisione intera", .righeIniziali),
        .init("E16.2", "SELECT 100.0 * COUNT(reso) / COUNT(*) AS percentuale FROM prestiti;", "arrotondamento mancante", .arrotondamento),
        .init("E16.2", "SELECT ROUND(COUNT(reso) * 1.0 / COUNT(*), 1) AS percentuale FROM prestiti;", "frazione al posto della percentuale", .righeIniziali),
        .init("E16.3", "SELECT area, COUNT(*) AS n, SUM(CASE WHEN priorita = 1 THEN 1 ELSE 0 END) AS critici FROM ticket GROUP BY area;", "urgenti anche chiusi", .righeIniziali),
        .init("E16.3", "SELECT area, COUNT(*) AS n, COUNT(*) AS critici FROM ticket WHERE priorita = 1 AND chiusura IS NULL GROUP BY area;", "WHERE riduce anche il totale", .righeIniziali),

        .init("T4.1", "SELECT area, COUNT(*) AS n FROM ticket GROUP BY area HAVING COUNT(*) >= 2 ORDER BY area;", "anche i chiusi", .righeIniziali),
        .init("T4.1", "SELECT area, COUNT(*) AS n FROM ticket WHERE chiusura IS NULL GROUP BY area HAVING COUNT(*) > 2 ORDER BY area;", "> al posto di >=", .righeIniziali),
        .init("T4.1", "SELECT area, COUNT(*) AS n FROM ticket WHERE chiusura IS NULL GROUP BY area HAVING COUNT(*) >= 2;", "ordine giusto solo per caso", .ordinamento),
        .init("T4.1", "SELECT area, COUNT(*) AS n FROM ticket WHERE chiusura IS NULL GROUP BY area HAVING COUNT(*) >= 2 ORDER BY n;", "ordine per conteggio, giusto solo per caso", .ordinamento),
        .init("T4.2", "SELECT categoria, 100 * SUM(CASE WHEN scorte = 0 THEN 1 ELSE 0 END) / COUNT(*) AS pct FROM prodotti GROUP BY categoria;", "divisione intera", .righeIniziali),
        .init("T4.2", "SELECT categoria, ROUND(100.0 * COUNT(*) / COUNT(*), 1) AS pct FROM prodotti WHERE scorte = 0 GROUP BY categoria;", "categorie con zero perse", .righeIniziali),
        .init("T4.2", "SELECT categoria, 100.0 * SUM(CASE WHEN scorte = 0 THEN 1 ELSE 0 END) / COUNT(*) AS pct FROM prodotti GROUP BY categoria;", "arrotondamento mancante", .arrotondamento),
    ]

    // MARK: Modulo 5

    static let modulo5: [ErroreStudente] = [
        .init("E17.1", "SELECT o.id, c.citta FROM ordini o, clienti c WHERE o.stato = 'pagato';", "legame dimenticato", .righeIniziali),
        .init("E17.1", "SELECT o.id, c.citta FROM ordini o JOIN clienti c ON c.id = o.id WHERE o.stato = 'pagato';", "legame fra due id", .righeIniziali),
        .init("E17.2", "SELECT p.id, l.titolo FROM prestiti p JOIN libri l ON l.id = p.libro_id;", "anche i prestiti resi", .righeIniziali),
        .init("E17.2", "SELECT p.id, l.titolo FROM prestiti p JOIN libri l ON l.id = p.id WHERE p.reso IS NULL;", "legame sbagliato", .righeIniziali),
        .init("E17.3", "SELECT t.id, t.oggetto, s.nome FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id;", "LEFT JOIN tiene i non assegnati", .righeIniziali),
        .init("E17.3", "SELECT t.id, s.nome, t.oggetto FROM ticket t JOIN tecnici s ON s.id = t.tecnico_id;", "colonne scambiate", .righeIniziali),

        .init("E18.1", "SELECT c.id, c.nome FROM clienti c JOIN ordini o ON o.cliente_id = c.id WHERE o.id IS NULL;", "JOIN al posto di LEFT JOIN", .righeIniziali),
        .init("E18.1", "SELECT c.id, c.nome FROM clienti c LEFT JOIN ordini o ON o.cliente_id = c.id AND o.stato = 'pagato' WHERE o.id IS NULL;", "considerati solo i pagati", .righeIniziali),
        .init("E18.1", "SELECT id, nome FROM clienti WHERE id IN (7, 8);", "id copiati dal risultato", .generalita),
        .init("E18.2", "SELECT l.id, COUNT(*) AS n FROM lettori l LEFT JOIN prestiti p ON p.lettore_id = l.id GROUP BY l.id;", "COUNT(*) conta anche chi non ha prestiti", .righeIniziali),
        .init("E18.2", "SELECT l.id, COUNT(p.id) AS n FROM lettori l JOIN prestiti p ON p.lettore_id = l.id GROUP BY l.id;", "JOIN perde gli zeri", .righeIniziali),
        .init("E18.3", "SELECT s.id, COUNT(t.id) AS aperti FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id GROUP BY s.id;", "anche i ticket chiusi", .righeIniziali),
        .init("E18.3", "SELECT s.id, COUNT(*) AS aperti FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id AND t.chiusura IS NULL GROUP BY s.id;", "COUNT(*) al posto di COUNT(t.id)", .righeIniziali),

        .init("E19.1", "SELECT p.id, l.nome, b.titolo FROM prestiti p JOIN lettori l ON l.id = p.lettore_id JOIN libri b ON b.id = p.libro_id WHERE b.genere = 'Giallo' AND p.reso IS NULL;", "esclusi i restituiti", .righeIniziali),
        .init("E19.1", "SELECT p.id, l.nome, b.titolo FROM prestiti p JOIN lettori l ON l.id = p.libro_id JOIN libri b ON b.id = p.libro_id WHERE b.genere = 'Giallo';", "chiave esterna sbagliata", .righeIniziali),
        .init("E19.2", "SELECT o.id, p.nome, r.qta FROM righe r JOIN ordini o ON o.id = r.ordine_id JOIN prodotti p ON p.id = r.prodotto_id;", "stato non controllato", .righeIniziali),
        .init("E19.2", "SELECT o.id, p.nome, r.qta FROM righe r JOIN ordini o ON o.id = r.ordine_id JOIN prodotti p ON p.id = r.ordine_id WHERE o.stato = 'pagato';", "chiave sbagliata verso prodotti", .righeIniziali),
        .init("E19.3", "SELECT s.id, SUM(i.minuti) AS minuti FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id GROUP BY s.id;", "anche chi non ha interventi", .righeIniziali),
        .init("E19.3", "SELECT s.id, SUM(i.minuti) AS minuti FROM tecnici s JOIN ticket t ON t.tecnico_id = s.id JOIN interventi i ON i.ticket_id = t.id GROUP BY s.nome;", "due persone con lo stesso nome fuse", .righeVariante),

        .init("E20.1", "SELECT SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id;", "stato non controllato", .righeIniziali),
        .init("E20.1", "SELECT SUM(r.qta * p.prezzo) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id JOIN prodotti p ON p.id = r.prodotto_id WHERE o.stato = 'pagato';", "prezzo di oggi al posto di quello storico", .righeIniziali),
        .init("E20.1", "SELECT 13910 AS cent;", "valore copiato dal risultato", .generalita),
        .init("E20.2", "SELECT o.cliente_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id JOIN clienti c ON c.id = o.cliente_id WHERE o.stato = 'pagato' GROUP BY c.nome ORDER BY cent DESC, o.cliente_id;", "clienti 1 e 6 fusi per nome", .righeIniziali),
        .init("E20.2", "SELECT o.cliente_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.cliente_id ORDER BY cent DESC;", "spareggio mancante", .ordinamento),
        .init("E20.2", """
            WITH incassi AS (SELECT o.cliente_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id
                             WHERE o.stato = 'pagato' GROUP BY o.cliente_id),
            classifica AS (SELECT cliente_id, cent, ROW_NUMBER() OVER (ORDER BY cent DESC) AS posto FROM incassi)
            SELECT cliente_id, cent FROM classifica ORDER BY posto;
            """, "classifica senza spareggio", .ordinamento),
        .init("E20.3", "SELECT p.categoria, COUNT(o.id) AS n, SUM(r.qta) AS pezzi FROM righe r JOIN ordini o ON o.id = r.ordine_id JOIN prodotti p ON p.id = r.prodotto_id WHERE o.stato = 'pagato' GROUP BY p.categoria;", "COUNT senza DISTINCT dopo un JOIN", .righeIniziali),
        .init("E20.3", "SELECT p.categoria, COUNT(DISTINCT o.id) AS n, SUM(r.qta) AS pezzi FROM righe r JOIN ordini o ON o.id = r.ordine_id JOIN prodotti p ON p.id = r.prodotto_id GROUP BY p.categoria;", "stato non controllato", .righeIniziali),

        .init("T5.1", "SELECT b.id, b.titolo, COUNT(p.id) AS n FROM libri b LEFT JOIN prestiti p ON p.libro_id = b.id WHERE p.reso IS NULL GROUP BY b.id, b.titolo;", "condizione in WHERE al posto di ON", .righeIniziali),
        .init("T5.1", "SELECT b.id, b.titolo, COUNT(p.id) AS n FROM libri b JOIN prestiti p ON p.libro_id = b.id AND p.reso IS NULL GROUP BY b.id, b.titolo;", "JOIN perde gli zeri", .righeIniziali),
        .init("T5.1", "SELECT b.id, b.titolo, COUNT(*) AS n FROM libri b LEFT JOIN prestiti p ON p.libro_id = b.id AND p.reso IS NULL GROUP BY b.id, b.titolo;", "COUNT(*) al posto di COUNT(p.id)", .righeIniziali),
        .init("T5.2", "SELECT c.citta, SUM(r.qta * r.unitario) AS cent FROM clienti c JOIN ordini o ON o.cliente_id = c.id JOIN righe r ON r.ordine_id = o.id GROUP BY c.citta ORDER BY cent DESC, c.citta;", "stato non controllato", .righeIniziali),
        .init("T5.2", "SELECT c.citta, SUM(r.qta * r.unitario) AS cent FROM clienti c JOIN ordini o ON o.cliente_id = c.id JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY c.citta ORDER BY cent DESC;", "spareggio mancante", .ordinamento),
        .init("T5.2", "SELECT c.citta, SUM(r.qta * r.unitario) AS cent FROM clienti c JOIN ordini o ON o.cliente_id = c.id JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY c.id ORDER BY cent DESC, c.citta;", "gruppo per cliente al posto di città", .righeIniziali),
    ]

    // MARK: Modulo 6

    static let modulo6: [ErroreStudente] = [
        .init("E21.1", "SELECT titolo FROM libri ORDER BY anno DESC LIMIT 1;", "un solo libro anche a pari anno", .righeVariante),
        .init("E21.1", "SELECT titolo FROM libri WHERE anno = MAX(anno);", "MAX fuori da una sottoquery", .esecuzione),
        .init("E21.2", "SELECT id, minuti FROM interventi WHERE minuti > AVG(minuti);", "AVG fuori da una sottoquery", .esecuzione),
        .init("E21.2", "SELECT id, minuti FROM interventi GROUP BY id HAVING minuti > AVG(minuti);", "media di ogni singola riga", .righeIniziali),
        .init("E21.3", "SELECT DISTINCT c.id, c.nome FROM clienti c JOIN ordini o ON o.cliente_id = c.id WHERE o.stato = 'aperto';", "IN richiesto ma non usato", .tecnica),
        .init("E21.3", "SELECT id, nome FROM clienti WHERE id IN (SELECT id FROM ordini WHERE stato = 'aperto');", "colonna interna sbagliata", .righeIniziali),
        .init("E21.3", "SELECT id, nome FROM clienti WHERE id IN (1, 2, 3);", "id copiati dal risultato", .generalita),

        .init("E22.1", "SELECT b.id, b.titolo FROM libri b WHERE NOT EXISTS (SELECT 1 FROM prestiti);", "sottoquery non collegata", .righeIniziali),
        .init("E22.1", "SELECT id, titolo FROM libri WHERE id IN (6, 8);", "id copiati dal risultato", .generalita),
        .init("E22.2", "SELECT id, nome FROM tecnici WHERE id NOT IN (SELECT tecnico_id FROM ticket);", "NOT IN con un NULL nell’elenco", .righeIniziali),
        .init("E22.2", "SELECT id, nome FROM tecnici WHERE id = 5;", "id copiato, giusto su entrambe le serie", .generalita),
        .init("E22.3", "SELECT c.id, c.nome FROM clienti c WHERE NOT EXISTS (SELECT 1 FROM ordini o WHERE o.cliente_id = c.id AND o.stato = 'pagato');", "compare anche chi non ha ordini", .righeIniziali),
        .init("E22.3", "SELECT c.id, c.nome FROM clienti c WHERE EXISTS (SELECT 1 FROM ordini o WHERE o.cliente_id = c.id AND o.stato <> 'pagato');", "un non pagato non basta", .righeIniziali),

        .init("E23.1", "SELECT citta FROM lettori WHERE id <= 3 UNION ALL SELECT citta FROM lettori WHERE id >= 4;", "UNION ALL tiene le ripetizioni", .righeIniziali),
        .init("E23.1", "SELECT DISTINCT citta FROM lettori;", "UNION richiesto ma non usato", .tecnica),
        .init("E23.2", "SELECT cliente_id FROM ordini WHERE stato = 'pagato' UNION SELECT cliente_id FROM ordini WHERE stato = 'aperto';", "UNION perde le ripetizioni", .righeIniziali),
        .init("E23.2", "SELECT cliente_id FROM ordini WHERE stato IN ('pagato', 'aperto');", "UNION ALL richiesto ma non usato", .tecnica),
        .init("E23.3", "SELECT ticket_id FROM interventi EXCEPT SELECT id FROM ticket;", "sottrazione al contrario", .righeIniziali),
        .init("E23.3", "SELECT id FROM ticket WHERE id NOT IN (SELECT ticket_id FROM interventi);", "EXCEPT richiesto ma non usato", .tecnica),

        .init("E24.1", "SELECT MAX(totale) AS massimo FROM (SELECT SUM(minuti) AS totale FROM interventi GROUP BY ticket_id);", "CTE richiesta ma non usata", .tecnica),
        .init("E24.1", "WITH tempi AS (SELECT ticket_id, minuti AS totale FROM interventi) SELECT MAX(totale) AS massimo FROM tempi;", "singolo intervento al posto del totale", .righeIniziali),
        .init("E24.1", "WITH finta AS (SELECT 1) SELECT MAX(totale) AS massimo FROM (SELECT SUM(minuti) AS totale FROM interventi GROUP BY ticket_id);", "CTE dichiarata ma mai letta", .tecnica),
        .init("E24.2", "SELECT lettore_id, COUNT(*) AS n FROM prestiti GROUP BY lettore_id HAVING COUNT(*) > (SELECT AVG(n) FROM (SELECT COUNT(*) AS n FROM prestiti GROUP BY lettore_id));", "CTE richiesta ma non usata", .tecnica),
        .init("E24.2", """
            WITH usi AS (SELECT l.id AS lettore_id, COUNT(p.id) AS n FROM lettori l LEFT JOIN prestiti p ON p.lettore_id = l.id GROUP BY l.id)
            SELECT lettore_id, n FROM usi WHERE n > (SELECT AVG(n) FROM usi);
            """, "media anche di chi non ha prestiti", .righeVariante),
        .init("E24.3", """
            WITH vendite AS (SELECT o.id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.id)
            SELECT AVG(cent) AS media FROM vendite;
            """, "arrotondamento mancante", .arrotondamento),
        .init("E24.3", """
            WITH vendite AS (SELECT r.qta * r.unitario AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato')
            SELECT ROUND(AVG(cent), 2) AS media FROM vendite;
            """, "media delle righe al posto degli ordini", .righeIniziali),

        .init("T6.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND id NOT IN (SELECT ticket_id FROM interventi);", "NOT EXISTS richiesto ma non usato", .tecnica),
        .init("T6.1", "SELECT t.id, t.oggetto FROM ticket t WHERE t.chiusura IS NULL AND NOT EXISTS (SELECT 1 FROM interventi);", "sottoquery non collegata", .righeIniziali),
        .init("T6.1", "SELECT t.id, t.oggetto FROM ticket t WHERE t.chiusura IS NULL AND NOT EXISTS (SELECT 1 FROM interventi i WHERE i.id = t.id);", "legame fra due id", .righeIniziali),
        .init("T6.2", "SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria HAVING SUM(scorte) > (SELECT AVG(p) FROM (SELECT SUM(scorte) AS p FROM prodotti GROUP BY categoria));", "CTE richiesta ma non usata", .tecnica),
        .init("T6.2", """
            WITH tot AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria)
            SELECT categoria, pezzi FROM tot WHERE pezzi > (SELECT AVG(scorte) FROM prodotti);
            """, "media dei prodotti al posto delle categorie", .righeIniziali),
    ]

    // MARK: Modulo 7

    static let modulo7: [ErroreStudente] = [
        .init("E25.1", "INSERT INTO clienti (id, nome, citta, email) VALUES (91, 'Dario', 'Genova', '');", "testo vuoto al posto di NULL", .modificheIniziali),
        .init("E25.1", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Genova', 'Dario');", "nome e città scambiati", .modificheIniziali),
        .init("E25.1", "INSERT INTO clienti (id, nome, citta) VALUES (91, 'Dario', 'Genova'), (92, 'Dario', 'Genova');", "una riga in più", .effettiEstranei, estranea: true),
        .init("E25.2", "INSERT INTO libri (id, titolo, genere, anno) VALUES (91, 'L’isola', 'Romanzo', 2026);", "apostrofo tipografico", .modificheIniziali),
        .init("E25.2", "INSERT INTO libri (id, titolo, genere, anno) VALUES (91, 'L'isola', 'Romanzo', 2026);", "apostrofo non raddoppiato", .esecuzione),
        .init("E25.3", "INSERT INTO interventi VALUES (91, 25, 4);", "valori scambiati", .esecuzione),
        .init("E25.3", "INSERT INTO interventi (id, ticket_id, minuti) VALUES (91, 5, 25);", "ticket sbagliato", .modificheIniziali),
        .init("E25.3", "INSERT INTO interventi VALUES (91, 4, 25); UPDATE ticket SET chiusura = '2026-03-10' WHERE id = 4;", "ticket chiuso senza richiesta", .effettiEstranei, estranea: true),

        .init("E26.1", "UPDATE clienti SET email = 'bruno@example.org', citta = 'Roma' WHERE id = 2;", "colonna modificata in più", .effettiEstranei, estranea: true),
        .init("E26.1", "UPDATE clienti SET email = 'bruno@example.org' WHERE id = 4;", "cliente sbagliato", .effettiEstranei, estranea: true),
        .init("E26.1", "UPDATE clienti SET email = 'bruno@example.org';", "WHERE dimenticato: l’email è univoca", .esecuzione),
        .init("E26.2", "UPDATE prodotti SET scorte = scorte + 3;", "WHERE dimenticato", .effettiEstranei, estranea: true),
        .init("E26.2", "UPDATE prodotti SET scorte = scorte + 3 WHERE scorte <= 2;", "WHERE troppo largo", .effettiEstranei, estranea: true),
        .init("E26.2", "UPDATE prodotti SET scorte = scorte + 3 WHERE id IN (2, 6);", "id copiati dai dati iniziali", .effettiEstranei, estranea: true),
        .init("E26.3", "UPDATE ticket SET tecnico_id = 5 WHERE chiusura IS NULL AND tecnico_id IS NULL;", "priorità non controllata", .effettiEstranei, estranea: true),
        .init("E26.3", "UPDATE ticket SET tecnico_id = 5 WHERE priorita = 1 AND chiusura IS NULL AND tecnico_id = NULL;", "NULL confrontato con =", .modificheIniziali),
        .init("E26.3", "UPDATE ticket SET tecnico_id = 5 WHERE id = 9;", "id copiato dai dati iniziali", .effettiEstranei, estranea: true),

        .init("E27.1", "DELETE FROM clienti WHERE id = 8;", "ordini non controllati", .esecuzione),
        .init("E27.1", "DELETE FROM clienti WHERE NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = clienti.id);", "eliminati tutti i clienti senza ordini", .effettiEstranei, estranea: true),
        .init("E27.2", "DELETE FROM interventi WHERE ticket_id = 3;", "ticket_id al posto di id", .effettiEstranei, estranea: true),
        .init("E27.2", "DELETE FROM interventi WHERE ticket_id = 2;", "identificativo di un’altra colonna, che sceglie la riga giusta", .generalita),
        .init("E27.2", "DELETE FROM interventi;", "WHERE dimenticato", .effettiEstranei, estranea: true),
        .init("E27.3", "DELETE FROM libri WHERE id IN (6, 8);", "id copiati dai dati iniziali", .generalita),
        .init("E27.3", "DELETE FROM libri WHERE NOT EXISTS (SELECT 1 FROM prestiti);", "sottoquery non collegata", .modificheIniziali),

        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorte FROM prodotti WHERE id = 3; COMMIT;", "COMMIT al posto di ROLLBACK", .transazione, estranea: nil),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorte FROM prodotti WHERE id = 3;", "ROLLBACK mancante", .transazione, estranea: nil),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; ROLLBACK; SELECT scorte FROM prodotti WHERE id = 3;", "lettura fuori dalla transazione", .letturaInterna),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10; SELECT scorte FROM prodotti WHERE id = 3; ROLLBACK;", "tocca tutti i prodotti, anche se poi annulla", .effettiEstranei, estranea: true),
        .init("E28.1", "UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT scorte FROM prodotti WHERE id = 3; UPDATE prodotti SET scorte = scorte - 10 WHERE id = 3;", "valore ripristinato a mano, senza transazione", .transazione),
        .init("E28.2", "UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;", "transazione mancante", .transazione),
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3; ROLLBACK;", "ROLLBACK al posto di COMMIT", .transazione),
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = '2026-03-10' WHERE id = 3;", "COMMIT mancante", .transazione),
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = date('now') WHERE id = 3; COMMIT;", "data del sistema", .dataConsegna),
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = '2026-03-10' WHERE lettore_id = 1; COMMIT;", "tutti i prestiti del lettore", .effettiEstranei, estranea: true),
        .init("E28.2", "BEGIN; UPDATE prestiti SET reso = '2026-03-10' WHERE libro_id = 5; COMMIT;", "libro al posto del prestito, che sceglie la riga giusta", .generalita),
        .init("E28.3", """
            BEGIN; INSERT INTO ordini VALUES (90, 1, '2026-03-10', 'aperto'); COMMIT;
            BEGIN; INSERT INTO righe VALUES (90, 3, 2, 350); COMMIT;
            """, "due transazioni al posto di una", .transazione),
        .init("E28.3", "BEGIN; INSERT INTO righe VALUES (90, 3, 2, 350); INSERT INTO ordini VALUES (90, 1, '2026-03-10', 'aperto'); COMMIT;", "dettaglio prima dell’ordine", .esecuzione),
        .init("E28.3", "BEGIN; INSERT INTO ordini VALUES (90, 1, '2026-03-10', 'aperto'); COMMIT;", "manca la riga", .modificheIniziali),

        .init("T7.1", "BEGIN; INSERT INTO lettori VALUES (92, 'Tea', 'Bari'); SELECT nome FROM lettori WHERE id = 92; COMMIT;", "COMMIT al posto di ROLLBACK", .transazione, estranea: nil),
        .init("T7.1", "BEGIN; INSERT INTO lettori VALUES (92, 'Tea', 'Bari'); ROLLBACK; SELECT nome FROM lettori WHERE id = 92;", "lettura dopo l’annullamento", .letturaInterna),
        .init("T7.1", "INSERT INTO lettori VALUES (92, 'Tea', 'Bari'); SELECT nome FROM lettori WHERE id = 92; DELETE FROM lettori WHERE id = 92;", "riga cancellata a mano, senza transazione", .transazione),
        .init("T7.1", "BEGIN; INSERT INTO lettori VALUES (92, 'Tea', 'Bari'); DELETE FROM lettori WHERE id = 6; SELECT nome FROM lettori WHERE id = 92; ROLLBACK;", "altra riga toccata, anche se poi annullata", .effettiEstranei, estranea: true),
        .init("T7.2", """
            BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta'; COMMIT;
            BEGIN; DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7); COMMIT;
            """, "due transazioni al posto di una", .transazione),
        .init("T7.2", "BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta'; DELETE FROM clienti WHERE id = 7; COMMIT;", "ordini non controllati", .esecuzione),
        .init("T7.2", "BEGIN; UPDATE prodotti SET scorte = scorte + 2; DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7); COMMIT;", "WHERE dimenticato", .effettiEstranei, estranea: true),
        .init("T7.2", "BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta'; DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7); ROLLBACK;", "ROLLBACK al posto di COMMIT", .transazione),
        .init("T7.2", "BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE id IN (3, 4, 7); DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7); COMMIT;", "id copiati al posto della categoria", .generalita),
    ]

    // MARK: Modulo 8

    static let modulo8: [ErroreStudente] = [
        .init("E29.1", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL);", "UNIQUE mancante", .vincoli),
        .init("E29.1", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT UNIQUE);", "NOT NULL mancante"),
        .init("E29.1", "CREATE TABLE sedi (id INTEGER, nome TEXT NOT NULL UNIQUE);", "chiave primaria mancante"),
        .init("E29.1", "CREATE TABLE sede (id INTEGER PRIMARY KEY, nome TEXT NOT NULL UNIQUE);", "nome della tabella sbagliato", estranea: true),
        .init("E29.1", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL UNIQUE, citta TEXT);", "colonna in più", .struttura),
        .init("E29.2", "CREATE TABLE note (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL, testo TEXT NOT NULL);", "riferimento mancante"),
        .init("E29.2", "CREATE TABLE note (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES tecnici(id), testo TEXT NOT NULL);", "riferimento alla tabella sbagliata"),
        .init("E29.2", "CREATE TABLE note (id INTEGER PRIMARY KEY, ticket_id INTEGER REFERENCES ticket(id), testo TEXT NOT NULL);", "ticket_id non obbligatorio"),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL);", "CHECK mancante", .vincoli),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL CHECK (minimo > 0));", "zero escluso dal CHECK", .vincoli),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY, minimo INTEGER NOT NULL CHECK (minimo >= 0));", "riferimento mancante"),

        .init("E30.1", "CREATE VIEW in_prestito AS SELECT id, libro_id, scadenza FROM prestiti WHERE reso IS NULL;", "nome della vista sbagliato", estranea: true),
        .init("E30.1", "CREATE VIEW in_corso AS SELECT id, libro_id, scadenza, reso FROM prestiti WHERE reso IS NULL;", "colonna in più"),
        .init("E30.1", "CREATE VIEW in_corso AS SELECT id, libro_id, scadenza FROM prestiti;", "filtro mancante"),
        .init("E30.1", "CREATE TABLE in_corso AS SELECT id, libro_id, scadenza FROM prestiti WHERE reso IS NULL;", "tabella al posto della vista"),
        .init("E30.2", "CREATE VIEW disponibili AS SELECT id, nome, prezzo FROM prodotti WHERE scorte >= 0;", "zero non è positivo"),
        .init("E30.2", "CREATE VIEW disponibili AS SELECT id, prezzo, nome FROM prodotti WHERE scorte > 0;", "colonne scambiate"),
        .init("E30.3", "CREATE VIEW carico AS SELECT tecnico_id, COUNT(*) AS n FROM ticket WHERE chiusura IS NULL GROUP BY tecnico_id;", "gruppo senza tecnico"),
        .init("E30.3", "CREATE VIEW carico AS SELECT tecnico_id, COUNT(*) FROM ticket WHERE chiusura IS NULL AND tecnico_id IS NOT NULL GROUP BY tecnico_id;", "nome n mancante"),
        .init("E30.3", "CREATE VIEW carico AS SELECT tecnico_id, COUNT(*) AS n FROM ticket WHERE tecnico_id IS NOT NULL GROUP BY tecnico_id;", "anche i ticket chiusi"),

        .init("E31.1", "CREATE INDEX idx_libro ON prestiti (libro_id);", "nome dell’indice sbagliato", estranea: true),
        .init("E31.1", "CREATE INDEX idx_prestiti_libro ON prestiti (lettore_id);", "colonna sbagliata", .indici),
        .init("E31.1", "CREATE UNIQUE INDEX idx_prestiti_libro ON prestiti (libro_id);", "UNIQUE su una colonna con ripetizioni", .esecuzione),
        .init("E31.2", "CREATE INDEX idx_ticket_area_p ON ticket (priorita, area);", "colonne invertite", .indici),
        .init("E31.2", "CREATE INDEX idx_ticket_area_p ON ticket (area);", "manca la priorità", .indici),
        .init("E31.3", "CREATE INDEX idx_prodotti_cat_p ON prodotti (prezzo, categoria);", "colonne invertite", .indici),
        .init("E31.3", "CREATE INDEX idx_prodotti_cat_p ON prodotti (categoria);", "manca il prezzo", .indici),

        .init("E32.1", "SELECT area, id, ROW_NUMBER() OVER (ORDER BY apertura, id) AS pos FROM ticket ORDER BY area, pos;", "PARTITION BY mancante", .righeIniziali),
        .init("E32.1", "SELECT area, id, RANK() OVER (PARTITION BY area ORDER BY apertura) AS pos FROM ticket ORDER BY area, pos;", "pari merito con la stessa posizione", .righeVariante),
        .init("E32.1", "SELECT area, id, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura, id) AS pos FROM ticket;", "ordine giusto solo per caso", .ordinamento),
        .init("E32.1", "SELECT area, id, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura, id) AS pos FROM ticket ORDER BY area;", "posizione dimenticata nell’ordine", .ordinamento),
        .init("E32.2", "SELECT id, SUM(scorte) OVER () AS cumulata FROM prodotti ORDER BY id;", "totale generale su ogni riga", .righeIniziali),
        .init("E32.2", "SELECT id, SUM(scorte) OVER (ORDER BY id) AS cumulata FROM prodotti;", "ordine giusto solo per caso", .ordinamento),
        .init("E32.3", "SELECT genere, id, titolo FROM libri l WHERE anno = (SELECT MAX(anno) FROM libri x WHERE x.genere = l.genere) ORDER BY genere;", "due libri a pari anno", .righeIniziali),
        .init("E32.3", """
            WITH classifica AS (SELECT genere, id, titolo, ROW_NUMBER() OVER (PARTITION BY genere ORDER BY anno DESC, id) AS pos FROM libri)
            SELECT genere, id, titolo FROM classifica WHERE pos = 1;
            """, "ordine giusto solo per caso", .ordinamento),
        .init("E32.3", """
            WITH classifica AS (SELECT genere, id, titolo, ROW_NUMBER() OVER (PARTITION BY genere ORDER BY anno, id) AS pos FROM libri)
            SELECT genere, id, titolo FROM classifica WHERE pos = 1 ORDER BY genere;
            """, "libro più vecchio", .righeIniziali),

        .init("T8.1", "CREATE VIEW pagamenti AS SELECT o.id, SUM(r.qta * r.unitario) AS totale FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.id;", "nomi delle colonne sbagliati"),
        .init("T8.1", "CREATE VIEW pagamenti AS SELECT o.id AS ordine_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id GROUP BY o.id;", "stato non controllato"),
        .init("T8.1", "CREATE VIEW pagamenti AS SELECT o.id AS ordine_id, SUM(r.qta * p.prezzo) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id JOIN prodotti p ON p.id = r.prodotto_id WHERE o.stato = 'pagato' GROUP BY o.id;", "prezzo di oggi al posto di quello storico"),
        .init("T8.1", """
            CREATE VIEW pagamenti AS SELECT o.id AS ordine_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.id;
            CREATE TABLE copia AS SELECT * FROM pagamenti;
            """, "tabella creata in più", .effettiEstranei, estranea: true),
        .init("T8.2", """
            WITH c AS (SELECT area, id, oggetto, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura, id) AS pos FROM ticket)
            SELECT area, id, oggetto FROM c WHERE pos = 1 ORDER BY area;
            """, "anche i ticket chiusi", .righeIniziali),
        .init("T8.2", """
            WITH c AS (SELECT area, id, oggetto, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura, id) AS pos FROM ticket WHERE chiusura IS NULL)
            SELECT area, id, oggetto FROM c WHERE pos = 1;
            """, "ordine giusto solo per caso", .ordinamento),
        .init("T8.2", """
            WITH c AS (SELECT area, id, oggetto, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura DESC, id) AS pos FROM ticket WHERE chiusura IS NULL)
            SELECT area, id, oggetto FROM c WHERE pos = 1 ORDER BY area;
            """, "aperto da meno tempo", .righeIniziali),
    ]

    // MARK: Esame

    static let esame: [ErroreStudente] = [
        .init("F1", "SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 AND chiusura IS NULL ORDER BY apertura;", "spareggio fra 8 e 9 mancante", .ordinamento),
        .init("F1", "SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 ORDER BY apertura, id;", "anche i ticket chiusi", .righeIniziali),
        .init("F1", "SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 AND chiusura = NULL ORDER BY apertura, id;", "NULL confrontato con =", .righeIniziali),
        .init("F1", "SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 AND chiusura IS NULL ORDER BY apertura DESC, id;", "prima i più recenti", .ordinamento),
        .init("F1", "SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 AND chiusura IS NULL;", "ordine giusto solo per caso", .ordinamento),

        .init("F2", """
            SELECT t.id, s.nome AS referente, julianday('2026-03-10') - julianday(t.apertura) AS giorni
            FROM ticket t JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL ORDER BY t.id;
            """, "JOIN perde i ticket senza tecnico", .righeIniziali),
        .init("F2", """
            SELECT t.id, COALESCE(s.nome, 'da assegnare') AS referente, julianday('now') - julianday(t.apertura) AS giorni
            FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL ORDER BY t.id;
            """, "data del sistema", .dataConsegna),
        .init("F2", """
            SELECT t.id, s.nome AS referente, julianday('2026-03-10') - julianday(t.apertura) AS giorni
            FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL ORDER BY t.id;
            """, "NULL non sostituiti", .righeIniziali),
        .init("F2", """
            SELECT t.id, COALESCE(s.nome, 'da assegnare') AS referente, julianday('2026-03-10') - julianday(t.apertura) AS giorni
            FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL;
            """, "ordine giusto solo per caso", .ordinamento),

        .init("F3", """
            SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte, ROUND(100.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*), 1) AS pct
            FROM ticket WHERE apertura >= '2026-02-01' AND apertura <= '2026-03-01' GROUP BY area;
            """, "primo marzo incluso", .righeIniziali),
        .init("F3", """
            SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte, 100.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*) AS pct
            FROM ticket WHERE apertura >= '2026-02-01' AND apertura < '2026-03-01' GROUP BY area;
            """, "arrotondamento mancante", .arrotondamento),
        .init("F3", """
            SELECT area, COUNT(*) AS n, COUNT(*) AS aperte, ROUND(100.0 * COUNT(*) / COUNT(*), 1) AS pct
            FROM ticket WHERE apertura >= '2026-02-01' AND apertura < '2026-03-01' AND chiusura IS NULL GROUP BY area;
            """, "esclusi quelli poi chiusi", .righeIniziali),

        .init("F4", """
            SELECT s.id, COUNT(t.id) AS n, COALESCE(SUM(i.minuti), 0) AS minuti
            FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id
            GROUP BY s.id ORDER BY s.id;
            """, "COUNT senza DISTINCT dopo un JOIN", .righeIniziali),
        .init("F4", """
            SELECT s.id, COUNT(DISTINCT t.id) AS n, SUM(i.minuti) AS minuti
            FROM tecnici s JOIN ticket t ON t.tecnico_id = s.id JOIN interventi i ON i.ticket_id = t.id
            GROUP BY s.id ORDER BY s.id;
            """, "JOIN perde il tecnico 5", .righeIniziali),
        .init("F4", """
            SELECT s.id, COUNT(DISTINCT t.id) AS n, SUM(i.minuti) AS minuti
            FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id
            GROUP BY s.id ORDER BY s.id;
            """, "NULL al posto di zero", .righeIniziali),
        .init("F4", """
            SELECT s.id, COUNT(DISTINCT t.id) AS n, COALESCE(SUM(DISTINCT i.minuti), 0) AS minuti
            FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id
            GROUP BY s.id ORDER BY s.id;
            """, "SUM(DISTINCT) perde durate uguali", .righeIniziali),

        .init("F5", """
            WITH v AS (SELECT t.id, t.oggetto, SUM(i.minuti) AS m FROM ticket t JOIN interventi i ON i.ticket_id = t.id
                       WHERE t.chiusura IS NULL GROUP BY t.id, t.oggetto)
            SELECT id, oggetto FROM v WHERE m > (SELECT AVG(m) FROM v);
            """, "media senza i ticket a zero", .righeIniziali),
        .init("F5", """
            SELECT t.id, t.oggetto FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.chiusura IS NULL
            GROUP BY t.id, t.oggetto HAVING COALESCE(SUM(i.minuti), 0) > (SELECT AVG(m) FROM (
                SELECT COALESCE(SUM(j.minuti), 0) AS m FROM ticket u LEFT JOIN interventi j ON j.ticket_id = u.id
                WHERE u.chiusura IS NULL GROUP BY u.id));
            """, "CTE richiesta ma non usata", .tecnica),
        .init("F5", """
            WITH v AS (SELECT t.id, t.oggetto, COALESCE(SUM(i.minuti), 0) AS m FROM ticket t LEFT JOIN interventi i ON i.ticket_id = t.id
                       GROUP BY t.id, t.oggetto)
            SELECT id, oggetto FROM v WHERE m > (SELECT AVG(m) FROM v);
            """, "anche i ticket chiusi", .righeIniziali),

        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;
            """, "assegnazione non controllata: sulla variante il ticket è già del tecnico 1", .letturaInterna, estranea: true),
        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9; COMMIT;
            """, "COMMIT al posto di ROLLBACK", .transazione, estranea: nil),
        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            """, "ROLLBACK mancante", .transazione, estranea: nil),
        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; ROLLBACK;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            """, "lettura solo dopo l’annullamento", .letturaInterna),
        .init("F6", "SELECT id, tecnico_id FROM ticket WHERE id = 9;", "archivio intatto senza alcuna prova", .transazione),
        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;
            """, "tocca anche il ticket 4, poi annulla", .effettiEstranei, estranea: true),
        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            UPDATE ticket SET tecnico_id = NULL WHERE id = 9 AND tecnico_id = 5; COMMIT;
            """, "ripristino a mano al posto di ROLLBACK", .transazione),

        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL);
            CREATE INDEX idx_controlli_ticket ON controlli (ticket_id);
            """, "CHECK mancante", .vincoli),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL, esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko')));
            CREATE INDEX idx_controlli_ticket ON controlli (ticket_id);
            """, "riferimento mancante"),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT CHECK (esito IN ('ok', 'ko')));
            CREATE INDEX idx_controlli_ticket ON controlli (ticket_id);
            """, "esito non obbligatorio"),
        .init("F7", "CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko')));", "indice mancante", .indici),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko')));
            CREATE INDEX idx_controlli_ticket ON controlli (esito);
            """, "indice sulla colonna sbagliata", .indici),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko')));
            CREATE INDEX idx_controlli_ticket ON controlli (ticket_id);
            CREATE INDEX idx_controlli_esito ON controlli (esito);
            """, "indice creato in più", .effettiEstranei, estranea: true),

        .init("F8", """
            WITH tempi AS (SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti FROM ticket t
                           LEFT JOIN interventi i ON i.ticket_id = t.id GROUP BY t.tecnico_id, t.id),
            pos AS (SELECT tecnico_id, id, minuti, ROW_NUMBER() OVER (PARTITION BY tecnico_id ORDER BY minuti DESC, id) AS rn FROM tempi)
            SELECT tecnico_id, id, minuti FROM pos WHERE rn = 1 ORDER BY tecnico_id;
            """, "compare il gruppo senza tecnico", .righeIniziali),
        .init("F8", """
            WITH tempi AS (SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti FROM ticket t
                           LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id),
            pos AS (SELECT tecnico_id, id, minuti, ROW_NUMBER() OVER (PARTITION BY tecnico_id ORDER BY minuti DESC, id DESC) AS rn FROM tempi)
            SELECT tecnico_id, id, minuti FROM pos WHERE rn = 1 ORDER BY tecnico_id;
            """, "a parità vince il ticket 8", .righeIniziali),
        .init("F8", """
            WITH tempi AS (SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti FROM ticket t
                           LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id)
            SELECT tecnico_id, id, minuti FROM tempi a
            WHERE minuti = (SELECT MAX(minuti) FROM tempi b WHERE b.tecnico_id = a.tecnico_id) ORDER BY tecnico_id;
            """, "due ticket a pari merito", .righeIniziali),
    ]

    // MARK: Errori che i dati non rivelano

    static let nascosti: [ErroreStudente] = [
        // Condizioni dimenticate.
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta';", "prezzo non controllato"),
        .init("E08.2", "SELECT id, oggetto FROM ticket WHERE tecnico_id IS NULL;", "chiusura non controllata"),
        .init("E07.3", "SELECT id, nome FROM clienti WHERE LENGTH(nome) = 3;", "finale non controllato"),
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND oggetto LIKE 'Errore%';", "priorità non controllata"),
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE priorita IN (1, 2) AND oggetto LIKE 'Errore%';", "chiusura non controllata"),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE citta IN ('Bari', 'Milano');", "email non controllata"),
        .init("T2.2", "SELECT id, nome FROM clienti WHERE citta = 'Bari' OR citta = 'Milano' AND email IS NULL;", "parentesi mancanti"),
        .init("T6.1", "SELECT t.id, t.oggetto FROM ticket t WHERE NOT EXISTS (SELECT 1 FROM interventi i WHERE i.ticket_id = t.id);", "chiusura non controllata"),
        .init("E19.3", "SELECT t.tecnico_id AS id, SUM(i.minuti) AS minuti FROM ticket t JOIN interventi i ON i.ticket_id = t.id GROUP BY t.tecnico_id;", "gruppo dei ticket senza tecnico non escluso"),
        .init("E26.3", "UPDATE ticket SET tecnico_id = 5 WHERE priorita = 1 AND tecnico_id IS NULL;", "chiusura non controllata"),
        .init("F6", """
            BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;
            """, "chiusura non controllata"),
        .init("F2", """
            SELECT t.id, s.nome AS referente, julianday('2026-03-10') - julianday(t.apertura) AS giorni
            FROM ticket t JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL
            UNION ALL
            SELECT id, 'da assegnare', julianday('2026-03-10') - julianday(apertura) FROM ticket WHERE tecnico_id IS NULL
            ORDER BY id;
            """, "chiusura non controllata nel secondo ramo"),

        .init("E15.2", "SELECT cliente_id, COUNT(*) AS n FROM ordini WHERE stato <> 'aperto' GROUP BY cliente_id HAVING COUNT(*) >= 2;", "ordini annullati contati fra i pagati"),
        .init("E15.2", "SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id, stato HAVING stato <> 'aperto' AND COUNT(*) >= 2;", "annullati e pagati in gruppi separati"),

        // Confini e unità.
        .init("T1.1", "SELECT id, titolo FROM libri WHERE anno >= 2019 ORDER BY anno, id;", "soglia sbagliata di un anno"),
        .init("T1.2", "SELECT id, nome FROM prodotti WHERE scorte > 1 ORDER BY prezzo, id LIMIT 2;", "un pezzo solo trattato come zero"),
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE priorita IN (1, 2) AND chiusura IS NULL AND oggetto LIKE '%Errore%';", "Errore cercato ovunque e non all’inizio"),
        .init("E30.2", "CREATE VIEW disponibili AS SELECT id, nome, prezzo FROM prodotti WHERE scorte > 1;", "un pezzo solo trattato come zero"),

        // Modelli di LIKE più larghi o più stretti. Il primo è l'errore spiegato nella lezione 7.
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND priorita IN (1, 2) AND oggetto LIKE 'Errore %';", "spazio obbligatorio dopo Errore"),
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND priorita IN (1, 2) AND oggetto LIKE 'Err%';", "solo l’inizio di Errore"),
        .init("T2.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND priorita IN (1, 2) AND oggetto LIKE 'E%';", "solo l’iniziale"),
        .init("E07.1", "SELECT nome FROM prodotti WHERE nome LIKE 'Pe%';", "solo l’inizio di Pen"),
        .init("E07.1", "SELECT nome FROM prodotti WHERE nome LIKE 'Penn%';", "una lettera di troppo"),
        .init("E07.3", "SELECT id, nome FROM clienti WHERE nome LIKE '__a%';", "simbolo % dopo la a"),
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' AND prezzo >= 300;", ">= al posto di >"),
        .init("T6.2", """
            WITH tot AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria)
            SELECT categoria, pezzi FROM tot WHERE pezzi >= (SELECT AVG(pezzi) FROM tot);
            """, ">= al posto di >"),
        .init("T6.2", """
            WITH tot AS (SELECT categoria, SUM(scorte) AS pezzi FROM prodotti WHERE scorte > 0 GROUP BY categoria)
            SELECT categoria, pezzi FROM tot WHERE pezzi > (SELECT AVG(pezzi) FROM tot);
            """, "le categorie senza pezzi non entrano nella media"),
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' AND prezzo > 3;", "euro confrontati con centesimi"),
        .init("E06.3", "SELECT id, nome FROM prodotti WHERE categoria NOT IN ('Carta', 'Disegno') AND scorte > 1 AND scorte < 10 ORDER BY id;", "estremi esclusi"),
        .init("E11.1", "SELECT id FROM ordini WHERE strftime('%m', data) = '02';", "febbraio di qualsiasi anno"),
        .init("E12.2", "SELECT id, CASE WHEN reso IS NOT NULL THEN 'reso' WHEN scadenza < '2026-03-09' THEN 'scaduto' ELSE 'attivo' END AS stato FROM prestiti;", "data di un giorno prima"),
        .init("E12.3", "SELECT id, CASE WHEN prezzo <= 300 THEN 'A' WHEN prezzo <= 1000 THEN 'B' ELSE 'C' END AS fascia FROM prodotti;", "<= al posto di <"),
        .init("E15.3", "SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria HAVING SUM(scorte) <= 20 ORDER BY pezzi, categoria;", "<= al posto di <"),
        .init("E21.2", "SELECT id, minuti FROM interventi WHERE minuti >= (SELECT AVG(minuti) FROM interventi);", ">= al posto di >"),
        .init("E24.2", """
            WITH usi AS (SELECT lettore_id, COUNT(*) AS n FROM prestiti GROUP BY lettore_id)
            SELECT lettore_id, n FROM usi WHERE n >= (SELECT AVG(n) FROM usi);
            """, ">= al posto di >"),
        .init("E23.1", "SELECT citta FROM lettori WHERE id <= 3 UNION SELECT citta FROM lettori WHERE id > 4;", "lettore 4 dimenticato"),
        .init("T3.2", "SELECT UPPER(nome) AS articolo, prezzo * scorte / 100 AS euro FROM prodotti WHERE nome LIKE 'A%';", "divisione intera"),
        .init("T3.2", "SELECT UPPER(nome) AS articolo, prezzo / 100 * scorte AS euro FROM prodotti WHERE nome LIKE 'A%';", "divisione intera prima del prodotto"),
        .init("F3", """
            SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte, ROUND(100.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*), 1) AS pct
            FROM ticket WHERE strftime('%m', apertura) = '02' GROUP BY area;
            """, "febbraio di qualsiasi anno"),
        .init("F3", """
            SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte, ROUND(100.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*), 1) AS pct
            FROM ticket WHERE apertura LIKE '2026-02%' AND area IN ('Accessi', 'Hardware', 'Rete', 'Software') GROUP BY area;
            """, "aree copiate dai dati"),

        // Valori ricavati dal risultato.
        .init("E05.2", "SELECT titolo FROM libri WHERE genere IN ('Giallo', 'Saggio', 'Poesia');", "generi copiati dai dati"),
        .init("E06.2", "SELECT titolo, anno FROM libri WHERE anno IN (2018, 2020, 2022);", "anni copiati dal risultato"),
        .init("E07.2", "SELECT titolo FROM libri WHERE titolo = 'Il ponte';", "titolo copiato dal risultato"),
        .init("E07.3", "SELECT id, nome FROM clienti WHERE nome = 'Ada';", "nome copiato dal risultato"),
        .init("E19.1", """
            SELECT p.id, l.nome, b.titolo FROM prestiti p JOIN lettori l ON l.id = p.lettore_id JOIN libri b ON b.id = p.libro_id
            WHERE b.titolo IN ('Il ponte', 'Una stanza');
            """, "titoli copiati dal risultato"),
        .init("E21.1", "SELECT titolo FROM libri WHERE anno = 2025;", "anno massimo copiato"),
        .init("E21.2", "SELECT id, minuti FROM interventi WHERE minuti > 29.58;", "media copiata"),
        .init("E22.2", "SELECT id, nome FROM tecnici WHERE nome = 'Sara';", "nome copiato dal risultato"),
        .init("E22.2", "SELECT id, nome FROM tecnici WHERE nome NOT IN (SELECT s.nome FROM tecnici s JOIN ticket t ON t.tecnico_id = s.id);", "tecnici confrontati per nome"),
        .init("E22.1", "SELECT id, titolo FROM libri WHERE titolo NOT IN (SELECT b.titolo FROM libri b JOIN prestiti p ON p.libro_id = b.id);", "libri confrontati per titolo"),
        .init("E27.3", "DELETE FROM libri WHERE titolo NOT IN (SELECT b.titolo FROM libri b JOIN prestiti p ON p.libro_id = b.id);", "libri eliminati per titolo"),
        .init("E26.1", "UPDATE clienti SET email = 'bruno@example.org' WHERE nome = 'Bruno';", "cliente cercato per nome e non per id"),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = 22 WHERE id = 3; SELECT scorte FROM prodotti WHERE id = 3; ROLLBACK;", "totale scritto a mano al posto di aggiungere 10"),

        // Modifiche che sui due archivi di prova toccano per caso le righe giuste.
        .init("E27.1", "DELETE FROM clienti WHERE nome = 'Gaia' AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = clienti.id);", "cliente cercato per nome e non per id"),
        .init("T7.2", """
            BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE nome IN ('Quaderno', 'Agenda', 'Blocco');
            DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7); COMMIT;
            """, "nomi copiati al posto della categoria"),
        .init("T7.2", """
            BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta' AND scorte > 0;
            DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7); COMMIT;
            """, "prodotti esauriti esclusi"),
        .init("T7.2", """
            BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta';
            DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7 AND stato = 'aperto'); COMMIT;
            """, "controllati solo gli ordini aperti"),
        .init("T7.2", """
            BEGIN; UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta';
            DELETE FROM clienti WHERE nome = 'Fabio' AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = clienti.id); COMMIT;
            """, "cliente cercato per nome e non per id"),

        // Lettura intermedia finta, o che non cerca la riga come chiede la consegna.
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE id = 3; SELECT 22 AS scorte; ROLLBACK;", "lettura intermedia scritta a mano"),
        .init("E28.1", "BEGIN; UPDATE prodotti SET scorte = scorte + 10 WHERE nome = 'Quaderno'; SELECT scorte FROM prodotti WHERE nome = 'Quaderno'; ROLLBACK;", "prodotto cercato per nome e non per id"),
        .init("T7.1", "BEGIN; INSERT INTO lettori (id, nome, citta) VALUES (92, 'Tea', 'Bari'); SELECT 'Tea' AS nome; ROLLBACK;", "lettura intermedia scritta a mano"),
        .init("T7.1", "BEGIN; INSERT INTO lettori (id, nome, citta) VALUES (92, 'Tea', 'Bari'); SELECT nome FROM lettori WHERE nome = 'Tea'; ROLLBACK;", "lettore cercato per nome e non per id"),
        .init("T7.1", "BEGIN; INSERT INTO lettori (id, nome, citta) VALUES (92, 'Tea', 'Bari'); SELECT nome FROM lettori ORDER BY id DESC LIMIT 1; ROLLBACK;", "preso l’ultimo lettore e non il 92"),

        // Righe perse o contate in modo diverso.
        .init("E01.1", "SELECT DISTINCT nome FROM prodotti;", "DISTINCT perde i duplicati"),
        .init("E01.3", "SELECT DISTINCT titolo, anno FROM libri;", "DISTINCT perde i duplicati"),
        .init("E05.1", "SELECT nome, prezzo FROM prodotti WHERE categoria = 'Carta' AND prezzo > 300 GROUP BY nome;", "GROUP BY perde gli omonimi"),
        .init("E06.1", "SELECT nome, citta FROM clienti WHERE citta = 'Bari' UNION SELECT nome, citta FROM clienti WHERE citta = 'Torino';", "UNION perde gli omonimi"),
        .init("E23.2", "SELECT cliente_id FROM ordini WHERE stato = 'pagato' UNION ALL SELECT DISTINCT cliente_id FROM ordini WHERE stato = 'aperto';", "DISTINCT nella seconda query"),
        .init("F4", "SELECT s.id, COUNT(DISTINCT t.oggetto) AS n, COALESCE(SUM(i.minuti), 0) AS minuti FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id GROUP BY s.id ORDER BY s.id;", "contati gli oggetti diversi e non i ticket"),
        .init("E06.1", "SELECT DISTINCT nome, citta FROM clienti WHERE citta IN ('Bari', 'Torino');", "DISTINCT perde i duplicati"),
        .init("E18.2", "SELECT l.id, COUNT(DISTINCT p.libro_id) AS n FROM lettori l LEFT JOIN prestiti p ON p.lettore_id = l.id GROUP BY l.id;", "libri diversi al posto dei prestiti"),
        .init("E18.3", "SELECT s.id, COUNT(t.id) AS aperti FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id WHERE t.chiusura IS NULL GROUP BY s.id;", "condizione in WHERE al posto di ON"),
        .init("E22.2", "SELECT s.id, s.nome FROM tecnici s WHERE NOT EXISTS (SELECT 1 FROM ticket t WHERE t.tecnico_id = s.id AND t.chiusura IS NULL);", "considerati solo i ticket aperti"),
        .init("F5", """
            WITH v AS (SELECT t.id, t.oggetto, t.chiusura, COALESCE(SUM(i.minuti), 0) AS m FROM ticket t
                       LEFT JOIN interventi i ON i.ticket_id = t.id GROUP BY t.id, t.oggetto, t.chiusura)
            SELECT id, oggetto FROM v WHERE chiusura IS NULL AND m > (SELECT AVG(m) FROM v);
            """, "media di tutti i ticket e non dei soli aperti"),
        .init("F5", """
            WITH v AS (SELECT t.id, t.oggetto, COALESCE(i.minuti, 0) AS m FROM ticket t
                       LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.chiusura IS NULL)
            SELECT DISTINCT id, oggetto FROM v WHERE m > (SELECT AVG(m) FROM v);
            """, "una riga per intervento e non per ticket"),
        .init("F5", """
            WITH v AS (SELECT t.id, t.oggetto, COALESCE(MAX(i.minuti), 0) AS m FROM ticket t
                       LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.chiusura IS NULL GROUP BY t.id, t.oggetto)
            SELECT id, oggetto FROM v WHERE m > (SELECT AVG(m) FROM v);
            """, "intervento più lungo al posto del totale"),
        .init("F5", """
            WITH v AS (SELECT t.id, t.oggetto, COALESCE(SUM(DISTINCT i.minuti), 0) AS m FROM ticket t
                       LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.chiusura IS NULL GROUP BY t.id, t.oggetto)
            SELECT id, oggetto FROM v WHERE m > (SELECT AVG(m) FROM v);
            """, "durate uguali sommate una volta sola"),
        .init("F8", """
            WITH tempi AS (SELECT t.tecnico_id, t.id, COALESCE(SUM(DISTINCT i.minuti), 0) AS minuti FROM ticket t
                           LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id),
            pos AS (SELECT tecnico_id, id, minuti, ROW_NUMBER() OVER (PARTITION BY tecnico_id ORDER BY minuti DESC, id) AS rn FROM tempi)
            SELECT tecnico_id, id, minuti FROM pos WHERE rn = 1 ORDER BY tecnico_id;
            """, "durate uguali sommate una volta sola"),
        .init("T8.1", """
            CREATE VIEW pagamenti AS SELECT o.id AS ordine_id, SUM(DISTINCT r.qta * r.unitario) AS cent
            FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.id;
            """, "righe dello stesso importo sommate una volta sola"),
        .init("F8", """
            WITH tempi AS (SELECT t.tecnico_id, t.id, SUM(i.minuti) AS minuti FROM ticket t
                           JOIN interventi i ON i.ticket_id = t.id WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id),
            pos AS (SELECT tecnico_id, id, minuti, ROW_NUMBER() OVER (PARTITION BY tecnico_id ORDER BY minuti DESC, id) AS rn FROM tempi)
            SELECT tecnico_id, id, minuti FROM pos WHERE rn = 1 ORDER BY tecnico_id;
            """, "persi i tecnici con soli ticket a zero minuti"),

        // Ordini giusti per caso.
        .init("E20.2", "SELECT o.cliente_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY o.cliente_id ORDER BY cent DESC, o.id;", "a parità l’ordine e non il cliente"),
        .init("E20.2", "SELECT c.id AS cliente_id, SUM(r.qta * r.unitario) AS cent FROM clienti c JOIN ordini o ON o.cliente_id = c.id JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY c.id ORDER BY cent DESC, c.nome;", "a parità il nome e non l’id"),
        .init("E09.3", "SELECT id, prezzo * scorte AS valore FROM prodotti ORDER BY valore DESC LIMIT 3;", "spareggio mancante"),
        .init("E09.3", "SELECT id, prezzo * scorte AS valore FROM prodotti ORDER BY valore DESC, categoria LIMIT 3;", "a parità la categoria e non l’id"),
        .init("E09.3", "SELECT id, prezzo * scorte AS valore FROM prodotti ORDER BY valore DESC, prezzo DESC LIMIT 3;", "a parità il prezzo e non l’id"),
        .init("E15.3", "SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria HAVING SUM(scorte) < 20 ORDER BY pezzi, nome;", "a parità un nome qualsiasi del gruppo"),
        .init("T5.2", "SELECT c.citta, SUM(r.qta * r.unitario) AS cent FROM clienti c JOIN ordini o ON o.cliente_id = c.id JOIN righe r ON r.ordine_id = o.id WHERE o.stato = 'pagato' GROUP BY c.citta ORDER BY cent DESC, c.nome;", "a parità il cliente e non la città"),
        .init("T8.2", """
            WITH c AS (SELECT area, id, oggetto, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura, tecnico_id) AS pos FROM ticket WHERE chiusura IS NULL)
            SELECT area, id, oggetto FROM c WHERE pos = 1 ORDER BY area;
            """, "a parità il tecnico e non l’id"),
        .init("T5.2", """
            SELECT c.citta, SUM(r.qta * r.unitario) AS cent
            FROM clienti c JOIN ordini o ON o.cliente_id = c.id JOIN righe r ON r.ordine_id = o.id
            WHERE o.stato = 'pagato' GROUP BY c.citta ORDER BY c.citta DESC, cent DESC;
            """, "ordine per città decrescente e non per incasso"),
        .init("T5.2", """
            SELECT c.citta, SUM(r.qta * r.unitario) AS cent
            FROM clienti c JOIN ordini o ON o.cliente_id = c.id JOIN righe r ON r.ordine_id = o.id
            WHERE o.stato = 'pagato' GROUP BY c.citta ORDER BY cent DESC, c.citta DESC;
            """, "a parità di incasso le città al contrario"),
        .init("E14.1", "SELECT stato, COUNT(*) AS quanti FROM ordini GROUP BY stato ORDER BY quanti;", "ordine per quantità"),
        .init("E14.1", "SELECT stato, COUNT(*) AS quanti FROM ordini GROUP BY stato ORDER BY 'stato';", "ordine per un testo fisso"),
        .init("T4.1", "SELECT area, COUNT(*) AS n FROM ticket WHERE chiusura IS NULL GROUP BY area HAVING COUNT(*) >= 2 ORDER BY 'area';", "ordine per un testo fisso"),
        .init("E15.3", "SELECT categoria, SUM(scorte) AS pezzi FROM prodotti GROUP BY categoria HAVING SUM(scorte) < 20 ORDER BY categoria, pezzi;", "chiavi dell’ordine invertite"),
        .init("E32.1", "SELECT area, id, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura) AS pos FROM ticket ORDER BY area, pos;", "spareggio mancante nella finestra"),
        .init("E32.3", """
            WITH classifica AS (SELECT genere, id, titolo, ROW_NUMBER() OVER (PARTITION BY genere ORDER BY anno DESC) AS pos FROM libri)
            SELECT genere, id, titolo FROM classifica WHERE pos = 1 ORDER BY genere;
            """, "spareggio mancante nella finestra"),
        .init("T8.2", """
            WITH c AS (SELECT area, id, oggetto, ROW_NUMBER() OVER (PARTITION BY area ORDER BY apertura) AS pos FROM ticket WHERE chiusura IS NULL)
            SELECT area, id, oggetto FROM c WHERE pos = 1 ORDER BY area;
            """, "spareggio mancante nella finestra"),
        .init("T8.2", """
            SELECT area, id, oggetto FROM (SELECT area, id, oggetto, MIN(apertura) FROM ticket WHERE chiusura IS NULL GROUP BY area)
            ORDER BY area;
            """, "a parità l’id lo sceglie il caso"),
        .init("E32.3", """
            SELECT genere, id, titolo FROM (SELECT genere, id, titolo, MAX(anno) FROM libri GROUP BY genere) ORDER BY genere;
            """, "a parità l’id lo sceglie il caso"),
        // LEGGIMI: per il tecnico 1 i ticket 5 e 8 sono pari, a 90 minuti.
        .init("F8", """
            WITH tempi AS (SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti FROM ticket t
                           LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id),
            pos AS (SELECT tecnico_id, id, minuti, ROW_NUMBER() OVER (PARTITION BY tecnico_id ORDER BY minuti DESC) AS rn FROM tempi)
            SELECT tecnico_id, id, minuti FROM pos WHERE rn = 1 ORDER BY tecnico_id;
            """, "spareggio mancante nella finestra"),
        .init("F8", """
            WITH tempi AS (SELECT t.tecnico_id, t.id, COALESCE(SUM(i.minuti), 0) AS minuti FROM ticket t
                           LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.tecnico_id IS NOT NULL GROUP BY t.tecnico_id, t.id)
            SELECT tecnico_id, id, MAX(minuti) AS minuti FROM tempi GROUP BY tecnico_id ORDER BY tecnico_id;
            """, "a parità l’id lo sceglie il caso"),
        .init("E12.2", """
            SELECT id, CASE WHEN reso IS NOT NULL THEN 'reso' WHEN scadenza < strftime('%Y-%m-%d') THEN 'scaduto'
                            ELSE 'attivo' END AS stato FROM prestiti;
            """, "data del sistema sottintesa"),

        // Vincoli più larghi o più stretti di quelli chiesti.
        .init("E29.1", "CREATE TABLE sedi (id INTEGER PRIMARY KEY, nome TEXT NOT NULL UNIQUE CHECK (LENGTH(nome) <= 20));", "nomi lunghi rifiutati"),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL CHECK (minimo BETWEEN 0 AND 100));", "massimo non richiesto"),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL CHECK (minimo <> -1));", "escluso solo -1"),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id),
                                    esito TEXT NOT NULL CHECK (esito LIKE '%k%'));
            CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);
            """, "ammesso ogni testo con una k"),
        .init("E29.2", "CREATE TABLE note (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL UNIQUE REFERENCES ticket(id), testo TEXT NOT NULL);", "una sola nota per ticket"),
        .init("E29.2", "CREATE TABLE note (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), testo TEXT NOT NULL UNIQUE);", "testo univoco non richiesto"),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL CHECK (minimo = 0));", "ammesso solo lo zero"),
        .init("E29.3", "CREATE TABLE soglie (prodotto_id INTEGER PRIMARY KEY REFERENCES prodotti(id), minimo INTEGER NOT NULL UNIQUE CHECK (minimo >= 0));", "minimo univoco non richiesto"),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id),
                                    esito TEXT NOT NULL CHECK (esito = 'ok' OR 'ko'));
            CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);
            """, "OR senza ripetere la colonna: ko viene rifiutato"),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id),
                                    esito TEXT NOT NULL CHECK (esito = 'ok'));
            CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);
            """, "ammesso solo ok"),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id),
                                    esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko', 'no')));
            CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);
            """, "ammesso un terzo valore"),
        .init("F7", """
            CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL UNIQUE REFERENCES ticket(id),
                                    esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko')));
            CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);
            """, "un solo controllo per ticket"),
    ]
}
