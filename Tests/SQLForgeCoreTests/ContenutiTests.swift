import CryptoKit
import Foundation
import Testing
@testable import SQLForgeCore

/// Le 304 esecuzioni di riferimento e le 32 chiavi dei quiz, con il motore isolato dell'app.
@Suite("Contenuti del corso")
struct ContenutiTests {
    static let esecuzioni = Materiali.corso.attivitaSQL.flatMap { voce in
        SerieDati.allCases.map { (voce, $0) }
    }

    @Test("I totali sono quelli previsti")
    func totali() {
        let r = Materiali.corso.riepilogo
        #expect(r.moduli == 8 && r.lezioni == 32 && r.esempi == 32 && r.esercizi == 96)
        #expect(r.quiz == 32 && r.prove == 16 && r.compitiEsame == 8 && r.archivi == 3)
        #expect(r.attivitaSQL == 152)
        #expect(Self.esecuzioni.count == 304)
    }

    @Test("Esecuzione uguale agli esiti forniti", arguments: esecuzioni)
    func esecuzione(_ attivita: AttivitaSQL, _ serie: SerieDati) {
        #expect(Autoverifica.riproduci(attivita, serie, Materiali.corso) == nil, "\(attivita.id) \(serie)")
    }

    @Test("Chiavi dei quiz", arguments: Materiali.corso.corso.moduli.flatMap(\.quiz))
    func chiaveQuiz(_ quiz: Quiz) throws {
        let chiave = try #require(Materiali.corso.chiavi.quiz[quiz.id])
        #expect(quiz.opzioni[chiave.corretta] == chiave.testo)
        #expect(Materiali.corso.corso.lezione(chiave.ripasso) != nil)
    }

    @Test("I file del corso sono identici a quelli consegnati")
    func impronte() throws {
        let previste = [
            "dati/negozio.sqlite": "e2f663bc3632ab58d744f85b1c31369a53b7e24d77e1ba903349d2f05ba31c5e",
            "dati/biblioteca.sqlite": "d84e7b8351da085f03277565aee5a2b33788a9d6b8f3c91edc0f436ae7ad5757",
            "dati/assistenza.sqlite": "0b674e444ecbaee025bfc2dd1e2a17c0780f1e9136119862dc0aa297ce78506a",
            "contenuti/corso.json": "98d149a898583dff7c86ac86152abc0c2248a87fa8453e8783316106bf7f21be",
            "contenuti/scenari.json": "7da49717f6a6611735a090116318f8decd88241c376f394ba9b14395368034ff",
            "contenuti/soluzioni.json": "335804f5d4248eda66bb69906a7e3c5dd841ae06b448b0a1d7c3c3c456d89673",
            "contenuti/valutazione.json": "a4e942e0ad884101229b5ff76e6e154295215c0fa3a3b3f41de8bd37bc38af69",
            "verifica/attesi_variante.json": "b0059b34c79b869989a1f1b702b3253ceefafd70d9eea24f537a3b715f90c045",
            "verifica/assistenza_variante.sql": "bc9cacacc690e7933049be8a04c76d3e31f2d904161feb93fa860f853b19812c",
            "verifica/biblioteca_variante.sql": "05a0b12833b8e1c13fef5089d49100b915ff92c6f64b912cdbf1d5671f4ead28",
            "verifica/negozio_variante.sql": "9070f34e927941ad33397555de7aa79a7a34d80fcae706acc8f6ce86d7d81a55",
        ]
        for (file, attesa) in previste {
            let dati = try Data(contentsOf: Materiali.cartella.appendingPathComponent(file))
            let trovata = SHA256.hash(data: dati).map { String(format: "%02x", $0) }.joined()
            #expect(trovata == attesa, "\(file)")
        }
    }

    @Test("Gli archivi SQLite coincidono con gli script di creazione", arguments: CaricatoreCorso.nomiArchivi)
    func scriptIniziali(_ nome: String) throws {
        let script = try String(contentsOf: Materiali.cartella.appendingPathComponent("dati/\(nome).sql"), encoding: .utf8)
        let ricreato = try SessioneSQL(contenuto: nil, politica: .laboratorio)
        try ricreato.eseguiFidato(script)
        let a = try ricreato.fidato { try Istantanea($0) }
        let b = try Materiali.sessione(nome).fidato { try Istantanea($0) }
        #expect(Set(a.tabelle.keys) == Set(b.tabelle.keys))
        #expect(b.variazioni(rispettoA: a).isEmpty)
    }

    @Test("L'autoverifica dell'app riesce e lascia intatti gli originali")
    func autoverifica() {
        let rapporto = Autoverifica.esegui(Materiali.corso, cartella: Materiali.cartella)
        #expect(rapporto.riuscita, "\(rapporto.testo)")
        #expect(rapporto.esecuzioni.count == 304 && rapporto.correzioni.count == 120 && rapporto.quiz.count == 32)
        #expect(rapporto.archiviIntatti)
    }
}
