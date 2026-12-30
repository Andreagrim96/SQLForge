import AppKit
import Foundation
@testable import SQLForgeCore
@testable import SQLForgeUI
import Testing

@MainActor
@Suite("Stato dell’app")
struct ModelloTests {
    @Test("Senza materiali l’app mostra la diagnosi invece del corso")
    func senzaMateriali() throws {
        let cartella = try CartellaProvvisoria()
        for materiali in [nil, cartella.url] {
            let modello = ModelloApp(materiali: materiali, dati: cartella.url)
            guard case .bloccato(let diagnosi) = modello.fase else { Issue.record("Il corso si è aperto lo stesso"); return }
            #expect(!diagnosi.isEmpty)
            #expect(modello.corso == nil)
        }
    }

    @Test("Progressi, appunti e pagina aperta si ritrovano al riavvio")
    func riavvio() throws {
        let cartella = try CartellaProvvisoria()
        let primo = cartella.modello()
        #expect(primo.destinazione == .inizio)
        primo.vai(.lezione("L05"))
        primo.segnaPunto("L05", "E05.2")
        primo.aggiornaEsercizio("E05.2") { $0.bozza = "SELECT 1;" }
        let appunto = primo.nuovoAppunto(titolo: "JOIN", contenuto: NSAttributedString(string: "Prima la tabella con tutte le righe."))
        primo.salvaSubito()

        let secondo = cartella.modello()
        #expect(secondo.destinazione == .lezione("L05"))
        #expect(secondo.puntoRichiesto == "E05.2")
        #expect(secondo.progressi.esercizio("E05.2").bozza == "SELECT 1;")
        #expect(secondo.appunti.map(\.id) == [appunto])
        #expect(secondo.appunti.first?.contenuto.string == "Prima la tabella con tutte le righe.")
        #expect(secondo.avviso == nil)
    }

    @Test("Una pagina salvata che non esiste più riporta all’inizio", arguments: ["lezione/L99", "verifica/M99", "sconosciuta"])
    func paginaSparita(codice: String) throws {
        let cartella = try CartellaProvvisoria()
        let primo = cartella.modello()
        primo.aggiorna { $0.introduzioneLetta = Date(); $0.ultimaSchermata = codice }
        primo.salvaSubito()
        #expect(cartella.modello().destinazione == .inizio)
    }

    @Test("Progressi di un’app più recente e appunti rovinati: un solo avviso spiega entrambi")
    func avvisi() throws {
        let cartella = try CartellaProvvisoria()
        try Data(#"{"formato":99,"versioneCorso":"1.0"}"#.utf8).write(to: cartella.url.appendingPathComponent("progressi-1.0.json"))
        try Data("rovinato".utf8).write(to: ArchivioAppunti(cartella: cartella.url).file)
        let avviso = try #require(cartella.modello().avviso)
        #expect(avviso.contains("versione più recente di SQLForge") && avviso.contains("progressi-1.0.piu-recente"))
        #expect(avviso.contains("Il file degli appunti era danneggiato"))
        #expect(cartella.file.count == 2, "i due file originali restano nella cartella: \(cartella.file)")
    }

    @Test("Azzerare i progressi conserva gli appunti e una copia reimportabile")
    func azzera() throws {
        let cartella = try CartellaProvvisoria()
        let modello = cartella.modello()
        modello.vai(.lezione("L01"))
        modello.aggiornaEsercizio("E01.1") { $0.bozza = "SELECT nome FROM prodotti;" }
        modello.nuovoAppunto(titolo: "Da tenere")
        modello.azzeraProgressi()
        modello.salvaSubito()
        #expect(modello.destinazione == .inizio)
        #expect(modello.progressi.esercizi.isEmpty)
        #expect(modello.progressi.primaVolta)
        #expect(modello.appunti.map(\.titolo) == ["Da tenere"])
        let copia = try #require(cartella.file.first { $0.hasPrefix("copia dei progressi") })
        try modello.importa(da: cartella.url.appendingPathComponent(copia))
        #expect(modello.progressi.esercizio("E01.1").bozza == "SELECT nome FROM prodotti;")
    }

    @Test("Un file estraneo non sostituisce i progressi")
    func importazioneSbagliata() throws {
        let cartella = try CartellaProvvisoria()
        let modello = cartella.modello()
        modello.aggiornaEsercizio("E01.1") { $0.bozza = "SELECT 1;" }
        let estraneo = cartella.url.appendingPathComponent("altro.json")
        try Data("{\"nome\": \"altro\"}".utf8).write(to: estraneo)
        #expect(throws: (any Error).self) { try modello.importa(da: estraneo) }
        #expect(modello.progressi.esercizio("E01.1").bozza == "SELECT 1;")
    }

    @Test("Indietro e avanti ripercorrono le pagine")
    func navigazione() throws {
        let modello = try CartellaProvvisoria().modello()
        modello.vai(.lezioni)
        modello.vai(.lezione("L03"))
        modello.vai(.lezione("L03"))
        modello.tornaIndietro()
        #expect(modello.destinazione == .lezioni)
        modello.tornaIndietro()
        #expect(modello.destinazione == .inizio)
        #expect(!modello.puoTornareIndietro)
        modello.vaiAvanti()
        modello.vaiAvanti()
        #expect(modello.destinazione == .lezione("L03"))
        modello.tornaIndietro()
        modello.vai(.simulatore)
        #expect(!modello.puoAndareAvanti)
    }

    @Test("Ogni pagina ha un codice che la riapre")
    func codici() {
        let pagine: [Destinazione] = [.inizio, .introduzione, .lezioni, .lezione("L32"), .verifiche, .verifica("M8"), .esame,
                                      .simulatore, .appunti, .schede, .glossario, .errori, .fonti, .stampa]
        for pagina in pagine { #expect(Destinazione(codice: pagina.codice) == pagina) }
        #expect(Set(pagine.map(\.codice)).count == pagine.count)
        #expect(Destinazione(codice: "") == nil)
    }

    @Test("Un risultato aggiunto agli appunti non cancella ciò che c’era")
    func risultatoNegliAppunti() throws {
        let modello = try CartellaProvvisoria().modello()
        let tabella = Tabella(colonne: ["nota"], righe: [[.testo("")], [.nullo], [.intero(0)]])
        modello.salvaNegliAppunti(sql: "SELECT 1;", tabella: nil, titolo: "Esempio X01", lezione: "L01")
        modello.salvaNegliAppunti(sql: "SELECT nota FROM prova;", tabella: tabella, titolo: "Esercizio E01.1",
                                  consegna: "Mostra la nota.", lezione: "L01")
        #expect(modello.appunti.count == 1)
        let appunto = try #require(modello.appunto(dellaLezione: "L01"))
        #expect(appunto.titolo == "La prima interrogazione")
        let righe = appunto.contenuto.string.split(separator: "\n").map(String.init)
        #expect(righe == ["Esempio X01", "SELECT 1;", "Esercizio E01.1", "Mostra la nota.", "SELECT nota FROM prova;",
                          "nota", "────", "''", "NULL", "0"])
        modello.salvaNegliAppunti(sql: "SELECT 2;", tabella: nil, titolo: "Negozio", lezione: nil)
        #expect(modello.appunti.count == 2)
    }

    @Test("«Stampa» propone il documento della pagina aperta")
    func stampaAttuale() throws {
        let modello = try CartellaProvvisoria().modello()
        let casi: [(Destinazione, String)] = [(.verifica("M2"), "Verifica 2 – Trovare le righe giuste"), (.esame, "Esame finale"),
                                              (.schede, "Scheda Negozio")]
        for (pagina, titolo) in casi {
            modello.vai(pagina)
            modello.documento = nil
            modello.stampaAttuale()
            #expect(modello.documento?.titolo == titolo)
        }
        modello.vai(.lezione("L07"))
        modello.stampaAttuale()
        #expect(modello.destinazione == .stampa)
        #expect(modello.lezioneDaStampare == "L07")
    }
}
