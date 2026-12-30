import Foundation
import Testing
@testable import SQLForgeCore

/// I controlli puntuali della specifica (§7), la tabella «Riscontri rapidi» di LEGGIMI.md e le
/// verifiche numeriche di valutazione.json, con i valori scritti qui a mano.
@Suite("Riscontri puntuali")
struct RiscontriRapidiTests {
    /// Il risultato di una lettura eseguita come farebbe l'utente, su una copia nuova.
    static func leggi(_ database: String, _ sql: String, _ serie: SerieDati = .iniziale) throws -> [[ValoreSQL]] {
        let esito = try Materiali.sessione(database, serie, .lettura).esegui(sql)
        #expect(esito.errore == nil, "\(sql)")
        return esito.letture.last?.tabella?.righe ?? []
    }

    /// Le righe confrontate dalla correzione della soluzione del corso su una serie.
    static func lettura(_ id: String, _ serie: SerieDati = .iniziale) throws -> [[ValoreSQL]] {
        let esito = try Materiali.valuta(id, Materiali.soluzione(id).sql)
        #expect(esito.giudizio == .corretta)
        return esito.esito(serie)?.lettura?.righe ?? []
    }

    // MARK: Prime lezioni

    @Test("X01 mostra 10 prodotti, Penna con 40 pezzi e Matita con zero")
    func x01() throws {
        let attivita = try #require(Materiali.corso.attivitaSQL("X01"))
        #expect(attivita.database == "negozio")
        let righe = try Self.leggi(attivita.database, Materiali.soluzione("X01").sql)
        #expect(righe.count == 10)
        #expect(righe.contains([.testo("Penna"), .intero(40)]))
        #expect(righe.contains([.testo("Matita"), .intero(0)]))
    }

    @Test("E01.1 produce 10 nomi sulla base e 12 sulla variante")
    func e011() throws {
        let esito = try Materiali.valuta("E01.1", "select p.nome from prodotti as p order by p.prezzo")
        #expect(esito.giudizio == .corretta)
        #expect(esito.esito(.iniziale)?.lettura?.righeTotali == 10)
        #expect(esito.esito(.variante)?.lettura?.righeTotali == 12)
    }

    @Test("E01.3 passa alla biblioteca, gli altri esercizi di L01 restano al negozio")
    func e013() throws {
        let archivi = ["X01", "E01.1", "E01.2", "E01.3"].map { Materiali.corso.attivitaSQL($0)?.database }
        #expect(archivi == ["negozio", "negozio", "negozio", "biblioteca"])
        #expect(try Materiali.valuta("E01.3", "SELECT titolo, anno FROM libri;").giudizio == .corretta)
        let sbagliato = try Materiali.valuta("E01.3", "SELECT nome, prezzo FROM prodotti;")
        #expect(sbagliato.giudizio == .nonCorretta)
        #expect(sbagliato.esito(.iniziale)?.errore?.messaggio == "no such table: prodotti")
    }

    // MARK: Tabella di LEGGIMI

    @Test("E08.2: ticket 4 e 9, distinti da aperti e da senza responsabile")
    func e082() throws {
        let ids = try Self.lettura("E08.2").compactMap(\.first)
        #expect(Set(ids) == [.intero(4), .intero(9)])
        #expect(try Materiali.valuta("E08.2", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL;").giudizio == .nonCorretta)
        #expect(try Materiali.valuta("E08.2", "SELECT id, oggetto FROM ticket WHERE tecnico_id = NULL AND chiusura = NULL;").giudizio == .nonCorretta)
    }

    @Test("E12.2: il prestito 6 scade il 10 marzo 2026 ed è ancora attivo")
    func e122() throws {
        let scadenza = try Self.leggi("biblioteca", "SELECT scadenza, reso FROM prestiti WHERE id = 6;")
        #expect(scadenza == [[.testo("2026-03-10"), .nullo]])
        for serie in SerieDati.allCases {
            let righe = try Self.lettura("E12.2", serie)
            #expect(righe.contains([.intero(6), .testo("attivo")]))
            #expect(righe.contains([.intero(3), .testo("scaduto")]))
        }
        let inclusivo = Materiali.soluzione("E12.2").sql.replacingOccurrences(of: "scadenza <", with: "scadenza <=")
        #expect(inclusivo != Materiali.soluzione("E12.2").sql)
        #expect(try Materiali.valuta("E12.2", inclusivo).giudizio == .nonCorretta)
    }

    @Test("E20.1: 13.910 centesimi con il prezzo storico e solo gli ordini pagati")
    func e201() throws {
        #expect(try Self.lettura("E20.1") == [[.intero(13_910)]])
        #expect(try Self.lettura("E20.1", .variante) == [[.intero(15_710)]])
        let catalogo = """
            SELECT SUM(r.qta * p.prezzo) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id
            JOIN prodotti p ON p.id = r.prodotto_id WHERE o.stato = 'pagato';
            """
        #expect(try Materiali.valuta("E20.1", catalogo).giudizio == .nonCorretta)
        #expect(try Materiali.valuta("E20.1", "SELECT SUM(qta * unitario) AS cent FROM righe;").giudizio == .nonCorretta)
        #expect(try Materiali.valuta("E20.1", "SELECT 13910 AS cent;").giudizio == .nonCorretta)
    }

    @Test("E20.2: i clienti 1 e 6 si chiamano entrambi Ada e restano separati")
    func e202() throws {
        let nomi = try Self.leggi("negozio", "SELECT nome FROM clienti WHERE id IN (1, 6);")
        #expect(nomi == [[.testo("Ada")], [.testo("Ada")]])
        #expect(try Self.lettura("E20.2") == [[.intero(1), .intero(6510)], [.intero(2), .intero(5450)],
                                              [.intero(3), .intero(1300)], [.intero(6), .intero(650)]])
        let perNome = """
            SELECT MIN(c.id) AS cliente_id, SUM(r.qta * r.unitario) AS cent FROM clienti c
            JOIN ordini o ON o.cliente_id = c.id JOIN righe r ON r.ordine_id = o.id
            WHERE o.stato = 'pagato' GROUP BY c.nome ORDER BY cent DESC, cliente_id;
            """
        #expect(try Materiali.valuta("E20.2", perNome).giudizio == .nonCorretta)
    }

    @Test("E28.1: 12 prima, 22 durante, 12 dopo", arguments: SerieDati.allCases)
    func e281(_ serie: SerieDati) throws {
        #expect(try Self.leggi("negozio", "SELECT scorte FROM prodotti WHERE id = 3;", serie) == [[.intero(12)]])
        let esito = try Materiali.valuta("E28.1", Materiali.soluzione("E28.1").sql)
        #expect(esito.esito(serie)?.lettura?.righe == [[.intero(22)]])
        #expect(esito.esito(serie)?.controllo?.righe == [[.intero(12)]])
        #expect(esito.annullamentoEffettivo == true && !esito.modificaEstranea)
    }

    @Test("F4: il tecnico 5 resta con zero ticket e zero minuti, 355 minuti in tutto")
    func f4() throws {
        let righe = try Self.lettura("F4")
        #expect(righe.contains([.intero(5), .intero(0), .intero(0)]))
        let minuti = righe.compactMap { $0.last?.comeDouble }.reduce(0, +)
        #expect(minuti == 355)
        let variante = try Self.lettura("F4", .variante)
        #expect(variante.contains([.intero(5), .intero(0), .intero(0)]) && variante.count == 6)
        let soloAttivi = Materiali.soluzione("F4").sql.replacingOccurrences(of: "LEFT JOIN", with: "JOIN")
        #expect(try Materiali.valuta("F4", soloAttivi).giudizio == .nonCorretta)
    }

    @Test("F6: il tecnico del ticket 9 va da NULL a 5 e torna NULL, nella variante resta sempre 1", arguments: [
        (SerieDati.iniziale, ValoreSQL.nullo, ValoreSQL.intero(5)),
        (SerieDati.variante, ValoreSQL.intero(1), ValoreSQL.intero(1)),
    ])
    func f6(_ serie: SerieDati, _ prima: ValoreSQL, _ durante: ValoreSQL) throws {
        #expect(try Self.leggi("assistenza", "SELECT tecnico_id FROM ticket WHERE id = 9;", serie) == [[prima]])
        let esito = try Materiali.valuta("F6", Materiali.soluzione("F6").sql)
        #expect(esito.giudizio == .corretta && esito.annullamentoEffettivo == true)
        #expect(esito.esito(serie)?.lettura?.righe == [[.intero(9), durante]])
        #expect(esito.esito(serie)?.controllo?.righe == [[.intero(9), prima]])
    }

    @Test("F8: per il tecnico 1 vince il ticket 5 con 90 minuti, pari al ticket 8", arguments: SerieDati.allCases)
    func f8(_ serie: SerieDati) throws {
        let pari = try Self.leggi("assistenza", """
            SELECT ticket_id, SUM(minuti) FROM interventi WHERE ticket_id IN (5, 8) GROUP BY ticket_id ORDER BY ticket_id;
            """, serie)
        #expect(pari == [[.intero(5), .intero(90)], [.intero(8), .intero(90)]])
        #expect(try Self.lettura("F8", serie).first == [.intero(1), .intero(5), .intero(90)])
        let maggiore = Materiali.soluzione("F8").sql.replacingOccurrences(of: "minuti DESC,id)", with: "minuti DESC,id DESC)")
        #expect(maggiore != Materiali.soluzione("F8").sql)
        #expect(try Materiali.valuta("F8", maggiore).giudizio == .nonCorretta)
    }

    // MARK: Controlli specifici dell'esame e altri valori citati dal corso

    @Test("Gli altri valori citati per l’esame e per le vendite")
    func controlliEsame() throws {
        // F1: gli id 8 e 9 hanno la stessa data di apertura.
        let coda = try Self.lettura("F1")
        let idCoda = coda.compactMap(\.first)
        #expect(idCoda == [.intero(2), .intero(8), .intero(9)])
        #expect(coda[1][2] == coda[2][2] && coda[1][2] == .testo("2026-03-01"))
        // F2: i ticket senza tecnico restano; dal primo al 10 marzo passano 9 giorni.
        let rigaNove = try Self.lettura("F2").first { $0.first == .intero(9) }
        let nove = try #require(rigaNove)
        #expect(nove[1] == .testo("da assegnare") && nove[2].equivale(a: .intero(9)))
        // F3: Rete ha due ticket di febbraio e nessun aperto residuo.
        let rigaRete = try Self.lettura("F3").first { $0.first == .testo("Rete") }
        let rete = try #require(rigaRete)
        #expect(Confronto.equivalenti(rete, [.testo("Rete"), .intero(2), .intero(0), .intero(0)]))
        // F5: 180 minuti ripartiti su sette ticket aperti, zeri compresi.
        let aperti = try Self.leggi("assistenza", """
            SELECT COUNT(*), SUM(m) FROM (SELECT COALESCE(SUM(i.minuti), 0) AS m FROM ticket t
            LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.chiusura IS NULL GROUP BY t.id);
            """)
        #expect(aperti == [[.intero(7), .intero(180)]])
        // X20 e T8.1: l'ordine 1 vale 960 centesimi.
        #expect(try Self.leggi("negozio", Materiali.soluzione("X20").sql).first == [.intero(1), .intero(960)])
        let vista = try Materiali.valuta("T8.1", Materiali.soluzione("T8.1").sql)
        #expect(vista.esito(.iniziale)?.controllo?.righe.first == [.intero(1), .intero(960)])
    }

    // MARK: Rifiuti elencati nella specifica

    @Test("Una query equivalente scritta in un altro modo è accettata")
    func equivalente() throws {
        let esito = try Materiali.valuta("E08.2", """
            -- aperti e ancora da assegnare
            select t.id, t.oggetto
            from ticket as t
            where t.chiusura is null
              and not exists (select 1 from tecnici as s where s.id = t.tecnico_id)
            """)
        #expect(esito.giudizio == .corretta, "\(esito.riscontri)")
    }

    @Test("Duplicati persi, ordine errato, valori fissi e righe estranee sono rifiutati")
    func rifiutiDellaSpecifica() throws {
        // Duplicati persi: UNION al posto di UNION ALL.
        let duplicati = try Materiali.valuta("E23.2", """
            SELECT cliente_id FROM ordini WHERE stato = 'pagato' UNION SELECT cliente_id FROM ordini WHERE stato = 'aperto';
            """)
        #expect(duplicati.giudizio == .nonCorretta)
        #expect(duplicati.riscontro(.righeIniziali)?.spiegazione.contains("ripetizioni") == true)

        // Ordine errato dove è richiesto.
        let ordine = try Materiali.valuta("T1.1", "SELECT id, titolo FROM libri WHERE anno >= 2020 ORDER BY titolo, id;")
        #expect(ordine.giudizio == .nonCorretta)
        #expect(ordine.riscontro(.righeIniziali)?.stato == .soddisfatto)
        #expect(ordine.riscontro(.ordinamento)?.stato == .nonSoddisfatto)

        // Valori fissi: giusti sui dati iniziali, sbagliati sulla variante.
        let nomi = try Self.leggi("negozio", "SELECT nome FROM prodotti;").compactMap(\.first).map { "('\($0.descrizione)')" }
        let fissi = try Materiali.valuta("E01.1", "SELECT column1 AS nome FROM (VALUES \(nomi.joined(separator: ", ")));")
        #expect(fissi.giudizio == .nonCorretta)
        let corrispondono = fissi.serie.map(\.corrisponde)
        #expect(corrispondono == [true, false])

        // Aggiornamento che tocca anche altre righe.
        let estraneo = try Materiali.valuta("E26.2", "UPDATE prodotti SET scorte = scorte + 3;")
        #expect(estraneo.giudizio == .nonCorretta && estraneo.modificaEstranea)
        #expect(estraneo.riscontro(.effettiEstranei)?.stato == .nonSoddisfatto)
    }

    // MARK: Errori, interruzione e archivi originali

    @Test("Un errore SQL conserva il messaggio di SQLite e ciò che era riuscito prima")
    func erroreSQL() throws {
        let esito = try Materiali.valuta("E01.1", "SELECT nome FROM prodotti; SELECT nome FROM prodoti;")
        #expect(esito.giudizio == .nonCorretta)
        let errore = try #require(esito.esito(.iniziale)?.errore)
        #expect(errore.genere == .sqlite && errore.messaggio == "no such table: prodoti" && errore.istruzione == 1)
        #expect(esito.riscontro(.esecuzione)?.spiegazione.contains("no such table: prodoti") == true)
        #expect(esito.esito(.iniziale)?.lettura?.righeTotali == 10)
    }

    @Test("La correzione spiega gli errori in italiano, con il messaggio di SQLite")
    func erroreSpiegato() throws {
        let spiegazione = "Colonna non trovata. Nessuna delle tabelle usate ha una colonna chiamata nme. Forse cercavi nome. "
            + "Messaggio di SQLite: no such column: nme."
        let esercizio = try Materiali.valuta("E01.1", "SELECT nme FROM prodotti;")
        #expect(esercizio.riscontro(.esecuzione)?.spiegazione == spiegazione)

        // Nella revisione l'errore si spiega una volta, in un riquadro: le voci lo ricordano soltanto.
        for (id, sql) in [("F2", "SELECT nme FROM tecnici;"), ("F6", "UPDATE tiket SET tecnico_id = 5;")] {
            let compito = try Materiali.valuta(id, sql)
            #expect(compito.interrotta?.serie == .iniziale)
            for criterio in [CriterioPunto.condizioni, .risultatoIniziale, .risultatoVariante] {
                #expect(compito.punti.motivi[criterio.rawValue] == "La risposta si interrompe prima della fine.", "\(id) \(criterio)")
            }
        }

        // Lo stesso per le modifiche, e per una vista creata ma illeggibile.
        let modifica = try Materiali.valuta("E25.1", "UPDATE prodoti SET scorte = 0;")
        #expect(modifica.riscontro(.esecuzione)?.spiegazione.hasPrefix("Tabella non trovata. ") == true)
        for id in Materiali.corso.corso.lezioni.flatMap(\.esercizi).map(\.id) + ["T7.1", "T8.1", "F6", "F7"] {
            let esito = try Materiali.valuta(id, "SELECT nme FROM prodotti; COMIT;")
            let testi = esito.riscontri.map(\.spiegazione) + esito.punti.motivi.values
            #expect(!testi.contains { $0.contains("SQLite segnala") || $0.hasPrefix("no such") }, "\(id)")
        }
    }

    @Test("Una query senza fine viene fermata e la correzione successiva funziona")
    func tempoScaduto() throws {
        let infinita = "WITH RECURSIVE c(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM c) SELECT COUNT(*) FROM c;"
        let esito = try Materiali.correttore.valuta("E01.1", risposta: infinita, limiti: LimitiEsecuzione(secondi: 0.2))
        #expect(esito.giudizio == .nonCorretta)
        #expect(esito.esito(.iniziale)?.errore?.genere == .tempoScaduto)
        #expect(esito.riscontro(.esecuzione)?.spiegazione.contains("tempo massimo") == true)
        #expect(try Materiali.valuta("E01.1", "SELECT nome FROM prodotti;").giudizio == .corretta)
    }

    @Test("«Interrompi» ferma la query in corso e la sessione resta utilizzabile")
    func interruzione() throws {
        let sessione = try Materiali.sessione("negozio")
        interrompi(sessione, fra: 0.1)
        let esito = sessione.esegui("WITH RECURSIVE c(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM c) SELECT COUNT(*) FROM c;")
        #expect(esito.errore?.genere == .interrotto)
        #expect(sessione.esegui("SELECT nome FROM prodotti;").letture.last?.tabella?.righeTotali == 10)
    }

    @Test("Nessuna risposta, nemmeno distruttiva, tocca gli archivi originali")
    func originaliIntatti() throws {
        func impronte() throws -> [Data] {
            try CaricatoreCorso.nomiArchivi.map {
                try Data(contentsOf: Materiali.cartella.appendingPathComponent("dati/\($0).sqlite"))
            }
        }
        let prima = try impronte()
        let distruttive = [
            ("E01.1", "DELETE FROM prodotti; SELECT nome FROM prodotti;"),
            ("E26.2", "UPDATE prodotti SET scorte = 0;"),
            ("E27.1", "PRAGMA foreign_keys = OFF; DELETE FROM clienti; DELETE FROM ordini; DELETE FROM righe;"),
            ("T7.2", "BEGIN; DELETE FROM righe; DELETE FROM ordini; DELETE FROM clienti; COMMIT;"),
            ("E29.1", "DROP TABLE prestiti; DROP TABLE libri; DROP TABLE lettori;"),
            ("E30.2", "DROP TABLE righe; DROP TABLE prodotti; CREATE TABLE prodotti (id);"),
            ("F6", "BEGIN; DELETE FROM interventi; COMMIT;"),
            ("F7", "ALTER TABLE ticket RENAME TO vecchi; DROP TABLE interventi;"),
        ]
        for (id, sql) in distruttive {
            let esito = try Materiali.valuta(id, sql)
            #expect(esito.giudizio == .nonCorretta, "\(id)")
        }
        #expect(try impronte() == prima)
        // Ogni correzione riparte da una copia pulita: le soluzioni passano ancora.
        for id in distruttive.map(\.0) {
            #expect(try Materiali.valuta(id, Materiali.soluzione(id).sql).giudizio == .corretta, "\(id)")
        }
    }

    @Test("La risposta è eseguita una volta sola per serie")
    func unaSolaEsecuzione() throws {
        // Un secondo passaggio raddoppierebbe l'aumento o urterebbe contro la chiave primaria.
        let aumento = "UPDATE prodotti SET scorte = scorte + 2 WHERE categoria = 'Carta'; "
        let elimina = "DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7); "
        #expect(try Materiali.valuta("T7.2", "BEGIN; " + aumento + elimina + "COMMIT;").giudizio == .corretta)
        #expect(try Materiali.valuta("T7.2", "BEGIN; " + aumento + aumento + elimina + "COMMIT;").giudizio == .nonCorretta)
        #expect(try Materiali.valuta("E25.1", Materiali.soluzione("E25.1").sql).giudizio == .corretta)
    }
}
