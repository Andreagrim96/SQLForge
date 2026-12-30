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
        let versione = try #require(cartella.modello().corso).contenuti.versione
        try Data(#"{"formato":99,"versioneCorso":"\#(versione)"}"#.utf8).write(to: cartella.url.appendingPathComponent("progressi-\(versione).json"))
        try Data("rovinato".utf8).write(to: ArchivioAppunti(cartella: cartella.url).file)
        let avviso = try #require(cartella.modello().avviso)
        #expect(avviso.contains("versione più recente di SQLForge") && avviso.contains("progressi-\(versione).piu-recente"))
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
        try modello.azzeraProgressi()
        modello.salvaSubito()
        #expect(modello.destinazione == .inizio)
        #expect(modello.progressi.esercizi.isEmpty)
        #expect(modello.progressi.primaVolta)
        #expect(modello.appunti.map(\.titolo) == ["Da tenere"])
        let copia = try #require(cartella.file.first { $0.hasPrefix("copia dei progressi") })
        #expect(copia.wholeMatch(of: #/copia dei progressi \d{4}-\d\d-\d\d \d\d\.\d\d\.\d\d\.json/#) != nil, "\(copia)")
        try modello.importa(da: cartella.url.appendingPathComponent(copia))
        #expect(modello.progressi.esercizio("E01.1").bozza == "SELECT nome FROM prodotti;")
    }

    @Test("La copia prima di azzerare c’è anche senza lezioni aperte, e senza copia non si azzera")
    func copiaPromessa() throws {
        for lavora in [{ $0.simulatore.bozze["negozio"] = "SELECT 1;" },
                       { $0.verifiche["M1"] = ProgressoVerifica() }] as [(inout Progressi) -> Void] {
            let cartella = try CartellaProvvisoria()
            let modello = cartella.modello()
            modello.aggiorna(lavora)
            try modello.azzeraProgressi()
            #expect(cartella.file.contains { $0.hasPrefix("copia dei progressi") })
            #expect(modello.progressi.vuoti)
        }
        let cartella = try CartellaProvvisoria()
        let modello = cartella.modello()
        modello.aggiornaEsercizio("E01.1") { $0.bozza = "SELECT 1;" }
        cartella.scrivibile = false
        defer { cartella.scrivibile = true }
        #expect(throws: ErroreMotore.self) { try modello.azzeraProgressi() }
        #expect(modello.progressi.esercizio("E01.1").bozza == "SELECT 1;")
    }

    @Test("Una copia dell’app rimasta ferma non cancella il lavoro fatto nel frattempo")
    func dueCopie() throws {
        let cartella = try CartellaProvvisoria()
        let ferma = cartella.modello(), usata = cartella.modello()
        usata.aggiornaEsercizio("E01.1") { $0.bozza = "SELECT nome FROM prodotti;" }
        usata.nuovoAppunto(titolo: "Da tenere")
        usata.salvaSubito()
        ferma.salvaSubito()
        let dopo = cartella.modello()
        #expect(dopo.progressi.esercizio("E01.1").bozza == "SELECT nome FROM prodotti;")
        #expect(dopo.appunti.map(\.titolo) == ["Da tenere"])
    }

    @Test("Chi scrive senza mai fermarsi viene salvato lo stesso")
    func scritturaContinua() async throws {
        let cartella = try CartellaProvvisoria()
        let modello = cartella.modello()
        let appunto = modello.nuovoAppunto(titolo: "")
        var testo = ""
        // Come se l'app si chiudesse di colpo: conta solo ciò che è già nel file.
        try await attendi("un salvataggio mentre si scrive", entro: 5) {
            testo += "a"
            modello.scriviAppunto(appunto, rtf: Data(), testo: testo)
            return ArchivioAppunti(cartella: cartella.url).carica().appunti.first?.testo.isEmpty == false
        }
    }

    @Test("Se i dati non si salvano l’avviso è uno solo, dice quali sono e il salvataggio si ritenta")
    func salvataggioImpossibile() async throws {
        let cartella = try CartellaProvvisoria()
        let modello = cartella.modello()
        cartella.scrivibile = false
        defer { cartella.scrivibile = true }
        let appunto = modello.nuovoAppunto(titolo: "Uno")
        modello.salvaSubito()
        try await attendi("avviso") { modello.avviso != nil }
        #expect(modello.avviso?.hasPrefix("Non riesco a salvare gli appunti.") == true, "\(modello.avviso ?? "")")
        modello.avviso = nil
        for titolo in ["Due", "Tre"] {
            modello.aggiornaAppunto(appunto) { $0.titolo = titolo }
            modello.salvaSubito()
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        #expect(modello.avviso == nil)
        cartella.scrivibile = true
        modello.salvaSubito()
        #expect(cartella.modello().appunti.map(\.titolo) == ["Tre"], "ciò che mancava si salva appena si può")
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

    @Test("Una lezione da finire si riapre dove la si era lasciata, una completata dall’inizio")
    func puntoDiRipresa() throws {
        let modello = try CartellaProvvisoria().modello()
        modello.vai(.lezione("L03"))
        #expect(modello.puntoRichiesto == nil)
        modello.segnaPunto("L03", "E03.2")
        modello.vai(.schede)
        modello.vai(.lezione("L03"))
        #expect(modello.puntoRichiesto == "E03.2")
        modello.vai(.schede)
        modello.vai(.lezione("L03"), punto: "E03.1")
        #expect(modello.puntoRichiesto == "E03.1", "un punto indicato vale più di quello ricordato")
        for id in ["E03.1", "E03.2"] {
            let esito = try #require(modello.corso).correttore.valuta(id, risposta: chiave(id, modello))
            modello.aggiornaEsercizio(id) { $0.registra(esito, sql: "") }
        }
        modello.vai(.schede)
        modello.vai(.lezione("L03"))
        #expect(modello.puntoRichiesto == nil)
        modello.vai(.schede)
        modello.tornaIndietro()
        #expect(modello.puntoRichiesto == "E03.2", "tornando indietro si ritrova la pagina com’era")
    }

    private func chiave(_ id: String, _ modello: ModelloApp) throws -> String {
        try #require(modello.corso?.materiale.chiavi.soluzioni[id]).sql
    }

    @Test("Una consegna si registra una volta sola, anche se si preme due volte o si cambia pagina")
    func consegnaUnica() async throws {
        let modello = try CartellaProvvisoria().modello()
        let corso = try #require(modello.corso)
        let prova = ProvaCorrente(corso.contenuti.moduli[0], corso)
        modello.vai(.verifica("M1"))
        modello.aggiornaVerifica("M1") { $0.foglio = FoglioProva() }
        modello.consegna(prova)
        modello.consegna(prova)
        #expect(modello.inCorrezione == ["M1"])
        modello.vai(.schede)
        // Ciò che si scrive mentre il programma corregge non fa più parte della consegna.
        modello.aggiornaVerifica("M1") { $0.foglio?.sql["T1.1"] = "SELECT 1;" }
        try await attendi("correzione") { modello.inCorrezione.isEmpty }
        #expect(modello.progressi.verifiche["M1"]?.consegne.count == 1)
        #expect(modello.progressi.verifiche["M1"]?.foglio == nil)

        modello.aggiornaVerifica("M1") { $0.foglio = FoglioProva() }
        modello.consegna(prova)
        try modello.azzeraProgressi()
        try await attendi("correzione") { modello.inCorrezione.isEmpty }
        #expect(modello.progressi.verifiche.isEmpty, "dopo l’azzeramento quel foglio non c’è più")
    }

    @Test("L’esito di una verifica lenta vale solo per il tentativo da cui è partita")
    func verificaLenta() throws {
        let modello = try CartellaProvvisoria().modello(), sql = "SELECT nome FROM prodotti;"
        let esito = try #require(modello.corso).correttore.valuta("E01.1", risposta: sql)
        func inizio() -> Date? { modello.progressi.esercizi["E01.1"]?.attuale.inizio }
        func registra(_ ciclo: Date?) -> Bool { modello.registra(esito, sql: sql, esercizio: "E01.1", ciclo: ciclo) }
        #expect(registra(inizio()) && registra(inizio()))
        let primo = inizio()
        #expect(modello.progressi.esercizi["E01.1"]?.attuale.tentativi.count == 2)

        modello.aggiornaEsercizio("E01.1") { $0.ricomincia() }
        #expect(!registra(primo) && modello.progressi.esercizi["E01.1"]?.attuale.tentativi.count == 0)
        #expect(registra(inizio()))
        let secondo = inizio()
        try modello.azzeraProgressi()
        #expect(!registra(secondo) && modello.progressi.esercizi.isEmpty)
    }

    @Test("Una prova superata e riaperta risulta in corso")
    func provaRiaperta() throws {
        let modello = try CartellaProvvisoria().modello()
        let corso = try #require(modello.corso)
        let prova = ProvaCorrente(corso.contenuti.moduli[0], corso)
        var foglio = FoglioProva()
        for quiz in prova.quiz { foglio.quiz[quiz.id] = corso.materiale.chiavi.quiz[quiz.id]?.corretta }
        for compito in prova.prove { foglio.sql[compito.id] = try chiave(compito.id, modello) }
        var progresso = ProgressoVerifica()
        progresso.consegne = [try prova.correggi(foglio)]
        #expect(EtichettaStato.verifica(progresso).testo == "Superata, 10 su 10")
        progresso.foglio = FoglioProva()
        #expect(EtichettaStato.verifica(progresso).testo == "Superata, 10 su 10, di nuovo in corso")
    }

    @Test("Il simulatore riapre l’archivio vuoto che si stava usando")
    func archivioVuoto() async throws {
        let cartella = try CartellaProvvisoria()
        let primo = cartella.modello()
        primo.aggiorna { $0.simulatore.archivio = ProgressoSimulatore.vuoto; $0.simulatore.bozze["vuoto"] = "SELECT 1;" }
        primo.salvaSubito()
        let area = cartella.modello().simulatore
        #expect(area.database == nil && area.testo == "SELECT 1;")
        try await area.eseguiEAspetta()
        #expect(area.valori == [["1"]] && area.errore == nil)
    }

    @Test("Un nome non finisce in un editor che non si vede")
    func editorNascosto() throws {
        let modello = try CartellaProvvisoria().modello()
        modello.scriviNellEditor("clienti")
        #expect(modello.avviso == nil, "senza un editor in uso i nomi non sono nemmeno cliccabili")
        let area = AreaLavoro(id: "E01.1", database: "negozio", politica: .lettura, testo: "SELECT", corso: modello.corso)
        modello.areaAttiva = area
        modello.scriviNellEditor("clienti")
        #expect(area.testo == "SELECT")
        #expect(modello.avviso?.hasPrefix("Fai clic nell’editor") == true)
        modello.congeda(area)
        #expect(modello.areaAttiva == nil)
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
        modello.documento = nil
        modello.vai(.lezione("L07"))
        modello.stampaAttuale()
        #expect(modello.destinazione == .stampa)
        #expect(modello.lezioneDaStampare == "L07")
    }

    @Test("«Stampa» usa la consegna scelta nella revisione e l’anteprima già aperta")
    func stampaCioCheSiVede() throws {
        let modello = try CartellaProvvisoria().modello()
        let corso = try #require(modello.corso)
        let prova = ProvaCorrente(corso.contenuti.moduli[0], corso)
        var foglio = FoglioProva()
        let prima = try prova.correggi(foglio)
        for quiz in prova.quiz { foglio.quiz[quiz.id] = corso.materiale.chiavi.quiz[quiz.id]?.corretta }
        let seconda = try prova.correggi(foglio)
        modello.aggiornaVerifica("M1") { $0.consegne = [prima, seconda] }
        modello.vai(.verifica("M1"))
        func punti() throws -> Bool {
            modello.documento = nil
            modello.stampaAttuale()
            return try pagine(#require(modello.documento)).contiene("Punti: 4 su 10")
        }
        #expect(try punti())
        modello.consegnaScelta = prima.id
        #expect(try !punti())
        modello.vai(.verifiche)
        modello.vai(.verifica("M1"))
        #expect(try punti(), "tornando alla pagina si rivede l’ultima")

        var stampati: [String] = []
        modello.stampante = { stampati.append($1) }
        modello.inAnteprima = (Data(), "Revisione")
        modello.stampaAttuale()
        modello.documento = nil
        modello.vai(.stampa)
        modello.inAnteprima = (Data(), "Esercitazioni")
        modello.stampaAttuale()
        modello.inAnteprima = nil
        modello.stampaAttuale()
        #expect(stampati == ["Revisione", "Esercitazioni"])
    }
}
