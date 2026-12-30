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
    ]

    static let tecniche: [Motivo] = [
        // WITH è scritto, ma la risposta si ferma per un nome sbagliato.
        .init("E24.1", "WITH totali AS (SELECT ticket_id, SUM(minuti) AS minuti FROM interventi GROUP BY ticket_id) SELECT MAX(minuti) AS massimo FROM totale;", .tecnica, nil),
        .init("E24.1", "WITH totali AS (SELECT ticket_id, SUM(minuti) AS minuti FROM interventi GROUP BY ticket_id) SELECT MAX(m) AS massimo FROM (SELECT SUM(minuti) AS m FROM interventi GROUP BY ticket_id);", .tecnica, .nonSoddisfatto, "La CTE totali è scritta, ma la query non la usa"),
        .init("E24.1", "SELECT MAX(m) AS massimo FROM (SELECT SUM(minuti) AS m FROM interventi GROUP BY ticket_id);", .tecnica, .nonSoddisfatto, "La consegna chiede di usare una CTE con WITH"),
        .init("T1.1", "SELECT titolo, anno, FROM libri;", .tabelle, nil),
    ]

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
    ]

    static let tutti: [[Motivo]] = [ordine, valori, tecniche, modifiche, estranei, transazioni, oggetti]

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
