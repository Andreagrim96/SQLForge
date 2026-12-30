import Foundation
@testable import SQLForgeCore
@testable import SQLForgeUI
import Testing

@MainActor
@Suite("Area di lavoro")
struct AreaLavoroTests {
    let cartella: CartellaProvvisoria
    let modello: ModelloApp

    init() throws {
        cartella = try CartellaProvvisoria()
        modello = cartella.modello()
    }

    private func area(_ testo: String, limiti: LimitiEsecuzione = .attivita) -> AreaLavoro {
        AreaLavoro(id: "prova", database: "negozio", politica: .laboratorio, limiti: limiti, testo: testo, corso: modello.corso)
    }

    @Test("Le modifiche restano sulla copia fino al ripristino, il testo resta sempre")
    func ripristino() async throws {
        let area = area("DELETE FROM righe; DELETE FROM ordini;")
        #expect(!area.usata)
        try await area.eseguiEAspetta()
        area.testo = "SELECT COUNT(*) FROM ordini;"
        try await area.eseguiEAspetta()
        #expect(area.valori == [["0"]])
        #expect(area.usata)
        area.ripristina()
        #expect(area.testo == "SELECT COUNT(*) FROM ordini;")
        #expect(area.esecuzione == nil && !area.usata)
        try await area.eseguiEAspetta()
        #expect(area.valori == [["12"]])
    }

    @Test("L’esempio riparte ogni volta da dati puliti")
    func esempioRipetibile() async throws {
        let area = area("UPDATE prodotti SET scorte = scorte + 1 WHERE id = 1; SELECT scorte FROM prodotti WHERE id = 1;")
        for _ in 0..<3 {
            try await area.eseguiEAspetta(ricomincia: true)
            #expect(area.valori == [["41"]])
        }
    }

    @Test("Con una selezione si esegue solo quella parte")
    func selezione() async throws {
        let area = area("SELECT 1; SELECT 2;")
        area.selezione = Brano(testo: "SELECT 2;", inizio: 10)
        try await area.eseguiEAspetta()
        #expect(area.valori == [["2"]])
        #expect(area.testoEseguito == "SELECT 2;")
        #expect(!area.superato)
        area.selezione = nil
        area.testo = "SELECT 3;"
        #expect(area.superato)
    }

    @Test("L’errore di una selezione indica la riga dell’editor")
    func rigaDellaSelezione() async throws {
        let area = area("SELECT nom FROM clienti;\r\n-- città 🏙\nSELECT 1;\nSELECT nom FROM clienti;")
        try await area.eseguiEAspetta()
        #expect(area.errore?.riga == 1)
        let ultima = (area.testo as NSString).range(of: "SELECT nom FROM clienti;", options: .backwards)
        area.selezione = Brano(testo: "SELECT nom FROM clienti;", inizio: ultima.location)
        try await area.eseguiEAspetta()
        #expect(area.errore?.riga == 4)
        area.selezione = Brano(testo: "\nSELECT nom FROM clienti;", inizio: ultima.location - 1)
        try await area.eseguiEAspetta()
        #expect(area.errore?.riga == 4, "la selezione può cominciare dalla fine della riga prima")
    }

    @Test("Le tabelle mostrano quante righe contengono, una vista non le conta")
    func righeDelleTabelle() async throws {
        let area = area("""
            CREATE VIEW infinita AS WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT i FROM n;
            DELETE FROM righe WHERE ordine_id = 1;
            """)
        try await area.eseguiEAspetta()
        let inizio = Date(), oggetti = area.struttura()
        #expect(Date().timeIntervalSince(inizio) < 0.5)
        #expect(oggetti.first { $0.nome == "infinita" }?.righe == nil)
        #expect(oggetti.first { $0.nome == "infinita" }?.colonne.map(\.nome) == ["i"])
        #expect(oggetti.first { $0.nome == "clienti" }?.righe == 8)
        #expect(oggetti.filter { !$0.vista }.allSatisfy { $0.righe != nil })
    }

    @Test("Aggiungere una condizione a un comando già eseguito rende vecchio il suo risultato")
    func risultatoSuperato() async throws {
        let area = area("SELECT nome FROM prodotti")
        try await area.eseguiEAspetta()
        #expect(!area.superato)
        area.testo += "\n"
        #expect(!area.superato, "una riga vuota in fondo non cambia nulla")
        area.testo = "SELECT nome FROM prodotti WHERE prezzo > 100;"
        #expect(area.superato)
    }

    @Test("Cambiando archivio durante una query, le sue tabelle compaiono appena la query si ferma")
    func cambioDuranteLaQuery() async throws {
        let area = area("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT COUNT(*) FROM n;", limiti: .simulatore)
        area.esegui()
        try await Task.sleep(nanoseconds: 100_000_000)
        area.cambia(database: "biblioteca", serie: .iniziale, testo: "")
        let revisione = area.revisione
        try await attendi("la query si ferma", entro: 3) { !area.inCorso }
        #expect(area.revisione > revisione, "chi mostra le tabelle deve sapere di rileggerle")
        #expect(area.struttura().map(\.nome).contains("libri"))
    }

    @Test("Ogni comando sulla struttura dice che cosa ha creato o eliminato")
    func effetti() async throws {
        let area = area("""
            CREATE TABLE unici(id INTEGER);
            -- un indice per trovare le righe
            CREATE UNIQUE INDEX per_id ON unici(id);
            CREATE TEMP VIEW trigger_view AS SELECT * FROM unici;
            CREATE TRIGGER dopo AFTER INSERT ON unici BEGIN DELETE FROM unici WHERE id = 0; END;
            DROP TRIGGER dopo; DROP VIEW trigger_view; DROP INDEX per_id; DROP TABLE unici;
            """)
        try await area.eseguiEAspetta()
        #expect(area.errore == nil)
        #expect(area.esecuzione?.istruzioni.map(\.descrizioneEffetto) == [
            "Tabella creata.", "Indice creato.", "Vista creata.", "Trigger creato.",
            "Trigger eliminato.", "Vista eliminata.", "Indice eliminato.", "Tabella eliminata.",
        ])
    }

    @Test("Una query senza fine si interrompe e l’area torna utilizzabile")
    func interruzione() async throws {
        let area = area("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT COUNT(*) FROM n;", limiti: .simulatore)
        area.esegui()
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(area.inCorso)
        area.interrompi()
        try await attendi("la query si ferma", entro: 3) { !area.inCorso }
        #expect(area.errore != nil)
        area.testo = "SELECT 1;"
        try await area.eseguiEAspetta()
        #expect(area.valori == [["1"]] && area.errore == nil)
    }

    /// Con il Mac carico la query parte qualche istante dopo il clic: chi ferma subito non deve aspettare.
    @Test("«Interrompi» premuto subito dopo «Esegui» non va perso")
    func interruzioneImmediata() async throws {
        let area = area("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT COUNT(*) FROM n;", limiti: .simulatore)
        for _ in 0..<10 {
            area.esegui()
            area.interrompi()
            try await attendi("la query si ferma", entro: 3) { !area.inCorso }
            #expect(area.errore != nil && area.esecuzione?.istruzioni.isEmpty == true)
        }
        area.testo = "SELECT 1;"
        try await area.eseguiEAspetta()
        #expect(area.valori == [["1"]] && area.errore == nil)
    }

    @Test("Ripristinare durante una query scarta il suo risultato")
    func ripristinoDuranteLaQuery() async throws {
        let area = area("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT COUNT(*) FROM n;", limiti: .simulatore)
        area.esegui()
        try await Task.sleep(nanoseconds: 100_000_000)
        area.ripristina()
        try await attendi("la query si ferma", entro: 3) { !area.inCorso }
        #expect(area.esecuzione == nil && area.errore == nil)
    }

    @Test("Una transazione aperta viene segnalata finché non si chiude")
    func transazione() async throws {
        let area = area("BEGIN; UPDATE prodotti SET scorte = 0;")
        try await area.eseguiEAspetta()
        #expect(area.transazioneAperta)
        area.testo = "ROLLBACK; SELECT SUM(scorte) > 0 FROM prodotti;"
        try await area.eseguiEAspetta()
        #expect(!area.transazioneAperta)
        #expect(area.valori == [["1"]])
    }

    @Test("Un errore si spiega in italiano e lascia intatto il testo")
    func errore() async throws {
        let area = area("SELECT nme FROM prodotti;")
        try await area.eseguiEAspetta()
        #expect(area.errore?.titolo == "Colonna non trovata")
        #expect(area.errore?.messaggioSQLite == "no such column: nme")
        #expect(area.testo == "SELECT nme FROM prodotti;")
    }

    @Test("I nomi si inseriscono con gli spazi giusti")
    func inserimento() {
        let area = area("")
        for nome in ["SELECT", "nome"] { area.inserisci(nome) }
        #expect(area.testo == "SELECT nome")
    }

    @Test("Ogni archivio ha tabelle e colonne consultabili")
    func struttura() throws {
        let corso = try #require(modello.corso)
        for scenario in corso.materiale.scenari {
            let area = AreaLavoro(id: "s", database: scenario.database, politica: .laboratorio, corso: corso)
            #expect(area.struttura().map(\.nome).sorted() == scenario.tabelle.map(\.nome).sorted())
        }
    }
}
