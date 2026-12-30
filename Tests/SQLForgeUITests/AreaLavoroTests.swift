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
        area.selezione = "SELECT 2;"
        try await area.eseguiEAspetta()
        #expect(area.valori == [["2"]])
        #expect(area.testoEseguito == "SELECT 2;")
        #expect(!area.superato)
        area.selezione = nil
        area.testo = "SELECT 3;"
        #expect(area.superato)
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
