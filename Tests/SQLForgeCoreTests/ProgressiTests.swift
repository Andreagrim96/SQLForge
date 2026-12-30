import AppKit
import CryptoKit
import Foundation
import Testing
@testable import SQLForgeCore

// MARK: - Aiuti

/// Una cartella dei progressi che sparisce alla fine della prova.
private final class CartellaProgressi {
    let url: URL

    init() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sqlforge-progressi-\(UUID().uuidString)", isDirectory: true)
    }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        try? FileManager.default.removeItem(at: url)
    }

    /// Ogni chiamata è un riavvio: un'istanza nuova che conosce solo la cartella.
    func archivio(_ versione: String = "1.0") -> ArchivioProgressi { ArchivioProgressi(cartella: url, versione: versione) }

    var contenuto: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted() }

    func scrivi(_ testo: String, in file: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(testo.utf8).write(to: file)
    }
}

private let regoleLezione = Materiali.corso.valutazione.lezione

/// Un istante senza frazioni di secondo, che il file conserva esattamente.
private func istante(_ secondi: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + secondi) }

private func esito(_ giudizio: EsitoVerifica.Giudizio, _ id: String = "E01.1") -> EsitoVerifica {
    let stato: StatoCriterio = giudizio == .corretta ? .soddisfatto : giudizio == .daRivedere ? .daRivedere : .nonSoddisfatto
    return EsitoVerifica(
        attivita: id, giudizio: giudizio, riscontri: [Riscontro(.righeIniziali, stato, "motivo")], serie: [], note: [],
        modificaEstranea: false, annullamentoEffettivo: nil,
        punti: ElementiPunteggio(tabelleELegami: stato, condizioni: stato, tecnica: stato, risultatoIniziale: stato,
                                 risultatoVariante: stato, motivi: [:]))
}

/// Un esercizio portato in uno dei quattro stati possibili.
private func esercizio(_ stato: ProgressoEsercizio.Stato) -> ProgressoEsercizio {
    var progresso = ProgressoEsercizio(inizio: istante(0))
    switch stato {
    case .daIniziare: break
    case .inCorso: progresso.registra(esito(.nonCorretta), sql: "SELECT 1", data: istante(1))
    case .autonomo: progresso.registra(esito(.corretta), sql: "SELECT 1", data: istante(1))
    case .conSoluzione:
        progresso.mostraSoluzione(data: istante(1))
        progresso.registra(esito(.corretta), sql: "SELECT 1", data: istante(2))
    }
    return progresso
}

private let statiEsercizio: [ProgressoEsercizio.Stato] = [.daIniziare, .inCorso, .autonomo, .conSoluzione]

// MARK: - Esercizi

@Suite("Progressi: regole degli esercizi")
struct RegoleEserciziTests {
    @Test("Un esercizio nuovo è da iniziare, una bozza lo mette in corso")
    func inizio() {
        var e = ProgressoEsercizio()
        #expect(e.stato == .daIniziare && e.bozza.isEmpty && e.tentativi == 0 && e.ripetizioni == 0 && !e.soluzioneConsultata)
        #expect(e.attuale.serie == .iniziale)
        e.bozza = "SELECT"
        #expect(e.stato == .inCorso)
        e.bozza = ""
        #expect(e.stato == .daIniziare)
    }

    @Test("Corretto senza aiuti, o con il solo suggerimento, è autonomo")
    func autonomo() {
        var senza = ProgressoEsercizio()
        senza.registra(esito(.nonCorretta), sql: "SELECT 1")
        #expect(senza.stato == .inCorso)
        senza.registra(esito(.corretta), sql: "SELECT 2")
        #expect(senza.stato == .autonomo && senza.tentativi == 2)

        var conSuggerimento = ProgressoEsercizio()
        conSuggerimento.mostraSuggerimento()
        #expect(conSuggerimento.stato == .inCorso)
        conSuggerimento.registra(esito(.corretta), sql: "SELECT 2")
        #expect(conSuggerimento.stato == .autonomo)
        #expect(conSuggerimento.attuale.tentativi.map(\.conSuggerimento) == [true], "l'aiuto usato resta registrato")
        #expect(conSuggerimento.attuale.tentativi.map(\.conSoluzione) == [false])
    }

    @Test("Corretto dopo aver visto la soluzione non è autonomo")
    func conSoluzione() {
        var e = ProgressoEsercizio()
        e.registra(esito(.nonCorretta), sql: "SELECT 1")
        e.mostraSoluzione()
        #expect(e.stato == .inCorso && e.soluzioneConsultata)
        e.registra(esito(.corretta), sql: "SELECT 2")
        #expect(e.stato == .conSoluzione && e.attuale.tentativi.map(\.conSoluzione) == [false, true])
        // Insistere sullo stesso ciclo non cambia le cose.
        e.registra(esito(.corretta), sql: "SELECT 3")
        #expect(e.stato == .conSoluzione)
    }

    @Test("Guardare la soluzione dopo aver risolto non toglie l'autonomia, e un errore successivo neppure")
    func soluzioneDopo() {
        var e = esercizio(.autonomo)
        e.mostraSoluzione()
        #expect(e.stato == .autonomo && e.soluzioneConsultata)
        e.registra(esito(.nonCorretta), sql: "SELECT 9")
        #expect(e.stato == .autonomo)
        #expect(e.attuale.superato == istante(1), "conta il primo successo")
    }

    @Test("La ripetizione parte da un foglio bianco sui dati diversi e può diventare autonoma")
    func ripetizione() {
        var e = esercizio(.conSoluzione)
        e.mostraSuggerimento(data: istante(3))
        e.bozza = "SELECT 1"
        e.ricomincia(data: istante(10))
        #expect(e.bozza.isEmpty && e.ripetizioni == 1 && e.attuale.serie == .variante)
        #expect(e.attuale.suggerimento == nil && e.attuale.soluzione == nil && e.attuale.tentativi.isEmpty)
        #expect(e.stato == .conSoluzione, "il risultato precedente resta")
        #expect(e.cicli[0].tentativi.count == 1 && e.cicli[0].soluzione == istante(1))
        e.registra(esito(.corretta), sql: "SELECT 2", data: istante(11))
        #expect(e.stato == .autonomo && e.tentativi == 2)
        #expect(e.soluzioneConsultata, "la consultazione resta registrata")
    }

    @Test("Ripetere e consultare di nuovo la soluzione non rende autonomo")
    func ripetizioneConSoluzione() {
        var e = esercizio(.conSoluzione)
        e.ricomincia()
        e.mostraSoluzione()
        e.registra(esito(.corretta), sql: "SELECT 2")
        #expect(e.stato == .conSoluzione)
    }

    @Test("Ripetere un esercizio già autonomo non lo fa regredire")
    func ripetizioneDopoSuccesso() {
        var e = esercizio(.autonomo)
        e.ricomincia()
        e.registra(esito(.nonCorretta), sql: "SELECT 0")
        #expect(e.stato == .autonomo)
    }

    @Test("Ricominciando, le risposte e la bozza mai verificata restano consultabili")
    func rispostePrecedenti() throws {
        var progresso = ProgressoEsercizio()
        #expect(progresso.rispostePrecedenti.isEmpty)
        func verifica(_ sql: String) throws {
            progresso.bozza = sql
            progresso.registra(try Materiali.valuta("E01.1", sql), sql: sql)
        }
        try verifica("SELECT id FROM prodotti")
        #expect(progresso.rispostePrecedenti.isEmpty, "il testo ancora nell'editor non serve ripeterlo")
        try verifica("SELECT nome FROM prodotti")
        try verifica("SELECT nome FROM prodotti")
        progresso.bozza = "SELECT nome, prezzo"
        #expect(progresso.rispostePrecedenti.map(\.sql) == ["SELECT nome FROM prodotti", "SELECT id FROM prodotti"])
        #expect(progresso.rispostePrecedenti.map { $0.tentativo?.giudizio } == [.corretta, .nonCorretta])
        progresso.ricomincia()
        #expect(progresso.bozza.isEmpty && !progresso.risposteRiservate)
        #expect(progresso.rispostePrecedenti.map(\.sql) == ["SELECT nome, prezzo", "SELECT nome FROM prodotti", "SELECT id FROM prodotti"])
        #expect(progresso.rispostePrecedenti.first?.tentativo == nil)
        #expect(Set(progresso.rispostePrecedenti.map(\.id)).count == 3)
        // Un editor vuoto, o con un solo commento, non è una bozza.
        progresso.bozza = " \n-- poi ci penso\n"
        progresso.ricomincia()
        #expect(progresso.rispostePrecedenti.count == 3)
        let copia = try JSONDecoder().decode(ProgressoEsercizio.self, from: JSONEncoder().encode(progresso))
        #expect(copia == progresso && copia.rispostePrecedenti == progresso.rispostePrecedenti)
    }

    @Test("Ripetendo, ciò che si è scritto dopo la soluzione resta chiuso finché non si risolve l'esercizio")
    func risposteDopoLaSoluzione() throws {
        let giusta = "SELECT nome FROM prodotti", sbagliata = "SELECT id FROM prodotti"
        var progresso = ProgressoEsercizio()
        progresso.registra(try Materiali.valuta("E01.1", sbagliata), sql: sbagliata)
        progresso.mostraSoluzione()
        progresso.registra(try Materiali.valuta("E01.1", giusta), sql: giusta)
        progresso.bozza = "SELECT nome -- copiata"
        #expect(progresso.rispostePrecedenti.map(\.sql) == [giusta, sbagliata])
        progresso.ricomincia()
        #expect(progresso.risposteRiservate)
        #expect(progresso.rispostePrecedenti.map(\.sql) == [sbagliata])
        progresso.registra(try Materiali.valuta("E01.1", giusta), sql: giusta)
        #expect(!progresso.risposteRiservate && progresso.stato == .autonomo)
        #expect(progresso.rispostePrecedenti.map(\.sql) == [giusta, "SELECT nome -- copiata", giusta, sbagliata])
    }

    @Test("L'autovalutazione vale solo su una risposta lasciata da rivedere")
    func autovalutazione() {
        var vuoto = ProgressoEsercizio()
        vuoto.dichiaraCorretto()
        #expect(vuoto.stato == .daIniziare && !vuoto.attuale.dichiarato)

        var sbagliato = esercizio(.inCorso)
        sbagliato.dichiaraCorretto()
        #expect(sbagliato.stato == .inCorso && sbagliato.attuale.superato == nil)

        var daRivedere = ProgressoEsercizio()
        daRivedere.registra(esito(.daRivedere), sql: "SELECT 1")
        #expect(daRivedere.stato == .inCorso)
        var ripensato = daRivedere
        daRivedere.dichiaraCorretto(data: istante(5))
        #expect(daRivedere.stato == .autonomo && daRivedere.attuale.dichiarato && daRivedere.attuale.superato == istante(5))

        ripensato.registra(esito(.nonCorretta), sql: "SELECT 2")
        ripensato.dichiaraCorretto()
        #expect(ripensato.stato == .inCorso, "conta l'ultimo tentativo")

        var aiutato = ProgressoEsercizio()
        aiutato.mostraSoluzione()
        aiutato.registra(esito(.daRivedere), sql: "SELECT 1")
        aiutato.dichiaraCorretto()
        #expect(aiutato.stato == .conSoluzione && !aiutato.soloDichiarato)
    }

    @Test("La conferma vale solo per la risposta confermata, e ripetere l'esercizio non la trasforma in una verifica")
    func confermaMirata() throws {
        var e = ProgressoEsercizio()
        e.registra(esito(.daRivedere), sql: "SELECT 1", data: istante(1))
        #expect(!e.confermata("SELECT 1"))
        e.dichiaraCorretto(data: istante(2))
        e.registra(esito(.daRivedere), sql: "SELECT 2", data: istante(3))
        e.dichiaraCorretto(data: istante(4))
        #expect(e.confermata("SELECT 1") && !e.confermata("SELECT 2"))
        e.registra(esito(.daRivedere), sql: "SELECT 1", data: istante(5))
        #expect(e.confermata("SELECT 1"), "verificarla di nuovo non toglie la conferma")
        #expect(e.stato == .autonomo && e.soloDichiarato)
        e.ricomincia()
        #expect(e.stato == .autonomo && e.soloDichiarato)
        e.registra(esito(.corretta), sql: "SELECT 3", data: istante(6))
        #expect(!e.soloDichiarato)
    }

    @Test("Una verifica del programma non risulta dichiarata dall'utente")
    func verificatoNonDichiarato() {
        var e = esercizio(.autonomo)
        e.dichiaraCorretto()
        #expect(!e.attuale.dichiarato)
    }

    @Test("Con il correttore vero: errore SQL, risposta sbagliata, risposta giusta")
    func correzioneReale() throws {
        var e = ProgressoEsercizio()
        e.bozza = "SELEC nome FROM prodotti"
        for (sql, atteso) in [(e.bozza, EsitoVerifica.Giudizio.nonCorretta), ("SELECT id FROM prodotti", .nonCorretta), ("SELECT nome FROM prodotti", .corretta)] {
            let prima = e.bozza
            e.registra(try Materiali.valuta("E01.1", sql), sql: sql)
            #expect(e.attuale.tentativi.last?.giudizio == atteso)
            #expect(e.bozza == prima, "la correzione non deve toccare il testo scritto")
        }
        #expect(e.stato == .autonomo && e.attuale.tentativi.map(\.sql).first == "SELEC nome FROM prodotti")
    }
}

// MARK: - Lezioni e percorso

@Suite("Progressi: lezioni e percorso")
struct PercorsoTests {
    static let combinazioni: [[ProgressoEsercizio.Stato]] = statiEsercizio.flatMap { a in
        statiEsercizio.flatMap { b in statiEsercizio.map { [a, b, $0] } }
    }

    @Test("Una lezione è completata con almeno due esercizi autonomi su tre", arguments: combinazioni)
    func dueSuTre(_ stati: [ProgressoEsercizio.Stato]) throws {
        let lezione = try #require(Materiali.corso.corso.lezione("L05"))
        var progressi = Progressi(versioneCorso: "1.0")
        for (voce, stato) in zip(lezione.esercizi, stati) { progressi.esercizi[voce.id] = esercizio(stato) }
        let autonomi = stati.filter { $0 == .autonomo }.count
        #expect(progressi.autonomi(in: lezione) == autonomi)
        let attesa: StatoLezione = autonomi >= 2 ? .completata : stati.allSatisfy { $0 == .daIniziare } ? .daIniziare : .inCorso
        #expect(progressi.stato(di: lezione, regole: regoleLezione) == attesa)
        progressi.lezioniAperte["L05"] = Date()
        #expect(progressi.stato(di: lezione, regole: regoleLezione) == (attesa == .daIniziare ? .inCorso : attesa))
    }

    @Test("La soglia viene da valutazione.json e gli esercizi di altre lezioni non contano")
    func sogliaDalFile() throws {
        let lezione = try #require(Materiali.corso.corso.lezione("L05"))
        var progressi = Progressi(versioneCorso: "1.0")
        for id in ["E05.1", "E05.2", "E06.1", "E06.2"] { progressi.esercizi[id] = esercizio(.autonomo) }
        #expect(regoleLezione.autonomiMinimi == 2 && progressi.stato(di: lezione, regole: regoleLezione) == .completata)
        let severe = try JSONDecoder().decode(
            Valutazione.PerLezione.self, from: Data(#"{"esercizi":3,"autonomi_minimi":3,"recupero":"x"}"#.utf8))
        #expect(progressi.stato(di: lezione, regole: severe) == .inCorso)
    }

    @Test("Chi apre il corso la prima volta parte dall'introduzione e poi da L01")
    func primaVolta() {
        let corso = Materiali.corso.corso
        var progressi = Progressi(versioneCorso: corso.versione)
        #expect(progressi.primaVolta)
        #expect(progressi.prossimaLezione(corso, regole: regoleLezione)?.id == "L01")
        #expect(progressi.lezioneDaRiprendere(corso, regole: regoleLezione)?.id == "L01")
        progressi.introduzioneLetta = istante(0)
        #expect(!progressi.primaVolta && progressi.lezioneDaRiprendere(corso, regole: regoleLezione)?.id == "L01")
    }

    @Test("Si riprende dall'ultima lezione aperta, oppure dalla prima da completare")
    func ripresa() {
        let corso = Materiali.corso.corso
        var progressi = Progressi(versioneCorso: corso.versione)
        for (i, id) in ["L01", "L02", "L07", "L03"].enumerated() { progressi.lezioniAperte[id] = istante(Double(i * 60)) }
        #expect(progressi.lezioneDaRiprendere(corso, regole: regoleLezione)?.id == "L03")
        for id in ["E03.1", "E03.2", "E01.1", "E01.3"] { progressi.esercizi[id] = esercizio(.autonomo) }
        #expect(progressi.lezioneDaRiprendere(corso, regole: regoleLezione)?.id == "L02")
        #expect(progressi.completate(corso, regole: regoleLezione) == 2)
        for lezione in corso.lezioni { for voce in lezione.esercizi { progressi.esercizi[voce.id] = esercizio(.autonomo) } }
        #expect(progressi.completate(corso, regole: regoleLezione) == 32)
        #expect(progressi.lezioneDaRiprendere(corso, regole: regoleLezione) == nil)
    }

    @Test("Nel foglio di una prova contano le domande scelte e l'SQL vero, non i commenti")
    func risposteDate() throws {
        let modulo = try #require(Materiali.corso.corso.modulo("M1"))
        var foglio = FoglioProva(iniziato: istante(0))
        #expect(foglio.risposteDate(su: modulo.quiz, modulo.prova) == 0)
        foglio.quiz = ["Q1.1": "A", "Q1.2": "C", "Q9.9": "A"]
        foglio.sql = ["T1.1": "-- ci penso\n ;", "T1.2": "SELECT 1"]
        #expect(foglio.risposteDate(su: modulo.quiz, modulo.prova) == 3)
    }

    @Test("Una verifica resta superata anche se un tentativo successivo va peggio")
    func consegne() throws {
        let revisore = Revisore(Materiali.corso, correttore: Materiali.correttore)
        let modulo = try #require(Materiali.corso.corso.modulo("M1"))
        let chiavi = Dictionary(uniqueKeysWithValues: modulo.quiz.map { ($0.id, Materiali.corso.chiavi.quiz[$0.id]!.corretta) })
        let sql = Dictionary(uniqueKeysWithValues: modulo.prova.map { ($0.id, Materiali.soluzione($0.id).sql) })
        var progresso = ProgressoVerifica()
        #expect(!progresso.superata && progresso.ultima == nil && progresso.migliore == nil)
        progresso.consegne.append(try revisore.correggi(modulo: modulo, quiz: [:], sql: [:], data: istante(0)))
        #expect(!progresso.superata && progresso.ultima?.esito.totale == 0)
        progresso.consegne.append(try revisore.correggi(modulo: modulo, quiz: chiavi, sql: sql, data: istante(1)))
        #expect(progresso.superata && progresso.migliore?.esito.totale == 10)
        progresso.consegne.append(try revisore.correggi(modulo: modulo, quiz: chiavi, sql: [:], data: istante(2)))
        #expect(progresso.superata && progresso.ultima?.esito.totale == 4 && progresso.migliore?.esito.totale == 10)
    }

    @Test("Il simulatore conserva un testo per ogni archivio e una cronologia limitata")
    func simulatore() {
        var s = ProgressoSimulatore()
        #expect(s.archivio == "negozio" && s.serie == .iniziale)
        s.bozze["negozio"] = "SELECT 1"
        s.archivio = "biblioteca"
        s.bozze["biblioteca"] = "SELECT 2"
        #expect(s.bozze["negozio"] == "SELECT 1")
        for i in 0..<250 { s.registra(ComandoEseguito(archivio: "negozio", sql: "SELECT \(i)", riuscito: i % 2 == 0)) }
        #expect(s.cronologia.count == 200 && s.cronologia.last?.sql == "SELECT 249" && s.cronologia.first?.sql == "SELECT 50")
        s.registra(ComandoEseguito(archivio: "negozio", sql: "SELECT 249", riuscito: true))
        #expect(s.cronologia.count == 200 && s.cronologia.last?.riuscito == true, "lo stesso comando ripetuto occupa una sola voce")
        s.registra(ComandoEseguito(archivio: "biblioteca", sql: "SELECT 249", riuscito: true))
        #expect(s.cronologia.suffix(2).map(\.archivio) == ["negozio", "biblioteca"])
        #expect(Set(s.cronologia.map(\.id)).count == 200)
    }
}

// MARK: - Salvataggio e ripresa

@Suite("Progressi: salvataggio e ripresa dopo il riavvio")
struct SalvataggioTests {
    /// Un percorso con un po' di tutto: aiuti, ripetizioni, bozze difficili, verifiche consegnate e in corso.
    static func percorso() throws -> Progressi {
        let corso = Materiali.corso
        let revisore = Revisore(corso, correttore: Materiali.correttore)
        var p = Progressi(versioneCorso: corso.corso.versione)
        p.introduzioneLetta = istante(0)
        p.lezioniAperte = ["L01": istante(10), "L02": istante(20)]
        p.puntoLezione = ["L01": "E01.3", "L02": "teoria"]
        p.esempi = ["X01": "SELECT nome\nFROM prodotti -- modificato"]
        p.ultimaSchermata = "lezione/L02"

        var primo = ProgressoEsercizio(inizio: istante(11))
        for sql in ["SELEC nome", "SELECT id FROM prodotti"] { primo.registra(try Materiali.valuta("E01.1", sql), sql: sql, data: istante(12)) }
        primo.mostraSuggerimento(data: istante(13))
        primo.mostraSoluzione(data: istante(14))
        primo.registra(try Materiali.valuta("E01.1", "SELECT nome FROM prodotti"), sql: "SELECT nome FROM prodotti", data: istante(15))
        primo.ricomincia(data: istante(16))
        primo.bozza = "SELECT 'L''isola 🎉', \"però\",\t'riga1\r\nriga2' -- «perché» \\ \u{0} \u{2028} fine"
        p.esercizi["E01.1"] = primo
        p.esercizi["E01.2"] = esercizio(.autonomo)

        let modulo = corso.corso.moduli[0]
        var verifica = ProgressoVerifica()
        var consegna = try revisore.correggi(modulo: modulo, quiz: ["Q1.1": "A", "Q1.2": "C"], sql: ["T1.1": Materiali.soluzione("T1.1").sql, "T1.2": "SELECT NULL, 'NULL', ''"], data: istante(30))
        consegna.rivista = istante(31)
        verifica.consegne = [consegna]
        verifica.foglio = FoglioProva(iniziato: istante(40))
        verifica.foglio?.quiz = ["Q1.3": "B"]
        verifica.foglio?.sql = ["T1.1": "SELECT -- a metà"]
        p.verifiche[modulo.id] = verifica
        var esame = ProgressoVerifica()
        esame.foglio = FoglioProva(iniziato: istante(50))
        esame.foglio?.frasi = ["F8": "Ho confrontato i minuti."]
        p.verifiche[Revisore.esame] = esame

        p.simulatore.archivio = "biblioteca"
        p.simulatore.serie = .variante
        p.simulatore.bozze = ["biblioteca": "SELECT * FROM libri", "negozio": "BEGIN;"]
        p.simulatore.registra(ComandoEseguito(data: istante(60), archivio: "biblioteca", sql: "SELECT 1", riuscito: true))
        return p
    }

    @Test("Chiudendo e riaprendo si ritrova tutto")
    func riavvio() throws {
        let cartella = CartellaProgressi(), progressi = try Self.percorso()
        let (nuovi, provenienza) = cartella.archivio().carica()
        #expect(provenienza == .nuovo && nuovi == Progressi(versioneCorso: "1.0"))
        try cartella.archivio().salva(progressi)

        for _ in 1...3 {
            let (letti, provenienza) = cartella.archivio().carica()
            #expect(provenienza == .ripreso && letti == progressi)
            try cartella.archivio().salva(letti)
        }
        let letti = cartella.archivio().carica().0
        let e = try #require(letti.esercizi["E01.1"])
        #expect(e.bozza == progressi.esercizi["E01.1"]?.bozza && e.soluzioneConsultata && e.ripetizioni == 1 && e.tentativi == 3)
        #expect(e.stato == .conSoluzione && letti.esercizi["E01.2"]?.stato == .autonomo)
        #expect(letti.lezioneDaRiprendere(Materiali.corso.corso, regole: regoleLezione)?.id == "L02")
        #expect(letti.verifiche["M1"]?.ultima?.rivista == istante(31))
        #expect(letti.verifiche["M1"]?.foglio?.sql["T1.1"] == "SELECT -- a metà")
        #expect(cartella.contenuto == ["progressi-1.0.json", "progressi-1.0.precedente.json"])
    }

    /// Sfogliando le lezioni con il pulsante «Successiva» se ne aprono più d'una nello stesso secondo.
    @Test("Dopo il riavvio si riprende dalla stessa lezione, anche se aperte in rapida successione")
    func ripresaPrecisa() throws {
        let corso = Materiali.corso.corso
        for giro in 0..<8 {
            var progressi = Progressi(versioneCorso: "1.0")
            for i in 0..<6 { progressi.lezioniAperte[corso.lezioni[i].id] = istante(Double(giro * 100) + 0.1 + Double(i) * 0.15) }
            #expect(progressi.lezioneDaRiprendere(corso, regole: regoleLezione)?.id == "L06")
            let cartella = CartellaProgressi()
            try cartella.archivio().salva(progressi)
            let ripresa = cartella.archivio().carica().0.lezioneDaRiprendere(corso, regole: regoleLezione)?.id
            #expect(ripresa == "L06", "prima del riavvio L06, dopo \(ripresa ?? "nessuna")")
        }
    }

    /// La revisione mostra i risultati salvati: 3.0 non deve diventare 3.
    @Test("I risultati di prove ed esame si rileggono come erano mostrati")
    func valoriMostrati() throws {
        let corso = Materiali.corso, revisore = Revisore(corso, correttore: Materiali.correttore)
        var consegne = try corso.corso.moduli.map { modulo in
            try revisore.correggi(modulo: modulo, quiz: [:], sql: Dictionary(uniqueKeysWithValues: modulo.prova.map { ($0.id, Materiali.soluzione($0.id).sql) }))
        }
        consegne.append(try revisore.correggiEsame(sql: Dictionary(uniqueKeysWithValues: corso.corso.esame.prove.map { ($0.id, Materiali.soluzione($0.id).sql) }), frasi: [:]))
        var progressi = Progressi(versioneCorso: "1.0")
        for consegna in consegne { progressi.verifiche[consegna.prova, default: ProgressoVerifica()].consegne.append(consegna) }
        let cartella = CartellaProgressi()
        try cartella.archivio().salva(progressi)
        let letti = cartella.archivio().carica().0

        for prima in consegne {
            let dopo = try #require(letti.verifiche[prima.prova]?.ultima)
            #expect(dopo.esito == prima.esito && dopo.punteggi == prima.punteggi && dopo.risposte == prima.risposte)
            for (a, b) in zip(prima.correzioni, dopo.correzioni) {
                func mostrate(_ e: EsitoVerifica) -> [[[String]]] { e.serie.compactMap { $0.lettura?.righe.map { $0.map(\.descrizione) } } }
                let (vecchie, nuove) = (mostrate(a), mostrate(b))
                let diverse = zip(vecchie.joined().joined(), nuove.joined().joined()).filter { $0 != $1 }
                #expect(diverse.isEmpty, "\(a.attivita): prima del riavvio «\(diverse.first?.0 ?? "")», dopo «\(diverse.first?.1 ?? "")»")
            }
        }
    }

    @Test("Un risultato con valori infiniti, binari o enormi non impedisce di salvare")
    func valoriInsoliti() throws {
        let revisore = Revisore(Materiali.corso, correttore: Materiali.correttore), modulo = Materiali.corso.corso.moduli[0]
        let sql = "SELECT 9e999 AS a, -9e999 AS b, x'00FF' AS c, 9223372036854775807 AS d, NULL AS e, char(0) || 'x' AS f"
        var progressi = Progressi(versioneCorso: "1.0")
        progressi.verifiche["M1", default: ProgressoVerifica()].consegne.append(try revisore.correggi(modulo: modulo, quiz: [:], sql: ["T1.1": sql]))
        let cartella = CartellaProgressi()
        try cartella.archivio().salva(progressi)
        let (letti, provenienza) = cartella.archivio().carica()
        #expect(provenienza == .ripreso)
        let riga = letti.verifiche["M1"]?.ultima?.correzione("T1.1")?.serie.first?.lettura?.righe.first?.map(\.descrizione)
        #expect(riga == ["Inf", "-Inf", "dati binari (2 byte)", "9223372036854775807", "NULL", "\u{0}x"])
    }

    // MARK: File danneggiati

    static let danneggiati = [
        "", "{", "[]", "null", "{}", "non è un JSON", "\u{0}\u{0}\u{0}", #"{"versioneCorso":"1.0"}"#,
        #"{"formato":1,"versioneCorso":"1.0","introduzioneLetta":"ieri"}"#,
        #"{"formato":1,"versioneCorso":"1.0","esercizi":{"E01.1":{"bozza":7,"cicli":[]}}}"#,
        #"{"formato":1,"versioneCorso":"1.0","esercizi":[]}"#,
    ]

    @Test("Un file rovinato si recupera dalla copia precedente e resta da parte", arguments: danneggiati)
    func recupero(_ rovinato: String) throws {
        let cartella = CartellaProgressi(), progressi = try Self.percorso()
        try cartella.archivio().salva(progressi)
        #expect(cartella.archivio().carica().1 == .ripreso)
        try cartella.scrivi(rovinato, in: cartella.archivio().file)

        let (letti, provenienza) = cartella.archivio().carica()
        guard case .recuperato(let daParte) = provenienza else { Issue.record("provenienza \(provenienza)"); return }
        #expect(letti == progressi)
        #expect(try Data(contentsOf: daParte) == Data(rovinato.utf8), "il file rovinato va conservato com'era")

        // La sessione prosegue: si salva, si riapre e il file messo da parte c'è ancora.
        var seguito = letti
        seguito.puntoLezione["L02"] = "esempio"
        try cartella.archivio().salva(seguito)
        #expect(cartella.archivio().carica() == (seguito, .ripreso))
        #expect(try Data(contentsOf: daParte) == Data(rovinato.utf8))
    }

    @Test("Senza una copia valida si riparte da zero, ma il file rovinato non si perde", arguments: danneggiati)
    func senzaCopia(_ rovinato: String) throws {
        let cartella = CartellaProgressi()
        try cartella.scrivi(rovinato, in: cartella.archivio().file)
        try cartella.scrivi("anche questo è rovinato", in: cartella.archivio().precedente)
        let (letti, provenienza) = cartella.archivio().carica()
        guard case .ricominciato(let daParte) = provenienza else { Issue.record("provenienza \(provenienza)"); return }
        #expect(letti == Progressi(versioneCorso: "1.0"))
        #expect(try Data(contentsOf: daParte) == Data(rovinato.utf8))
    }

    /// `ProgressoEsercizio.attuale` legge l'ultimo ciclo: con un elenco vuoto l'app si chiuderebbe.
    @Test("Un esercizio senza cicli non può arrivare all'interfaccia")
    func cicliVuoti() throws {
        let cartella = CartellaProgressi()
        try cartella.scrivi(#"{"formato":1,"versioneCorso":"1.0","esercizi":{"E01.1":{"bozza":"SELECT 1","cicli":[]}}}"#, in: cartella.archivio().file)
        let letti = cartella.archivio().carica().0
        #expect(letti.esercizi.values.allSatisfy { !$0.cicli.isEmpty }, "aprire E01.1 farebbe chiudere l'app")
    }

    @Test("Se manca solo il file principale si riprende dalla copia precedente")
    func soloCopia() throws {
        let cartella = CartellaProgressi(), progressi = try Self.percorso()
        try cartella.archivio().salva(progressi)
        _ = cartella.archivio().carica()
        try FileManager.default.removeItem(at: cartella.archivio().file)
        #expect(cartella.archivio().carica().0 == progressi)
    }

    @Test("Se non si può scrivere, il salvataggio lo dice e il file resta com'era")
    func cartellaBloccata() throws {
        let cartella = CartellaProgressi(), progressi = try Self.percorso()
        try cartella.archivio().salva(progressi)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: cartella.url.path)
        var cambiati = progressi
        cambiati.puntoLezione = [:]
        #expect(throws: (any Error).self) { try cartella.archivio().salva(cambiati) }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cartella.url.path)
        #expect(cartella.archivio().carica().0 == progressi)
    }

    // MARK: Versioni

    /// Un campo nuovo in un tipo salvato renderebbe illeggibile tutto il file, e chi aggiorna l'app
    /// ripartirebbe da zero. I file sono stati scritti dalla 1.0.1, la prima pubblicata.
    @Test("Chi aggiorna l'app dalla prima versione ritrova progressi, prove consegnate e appunti")
    func primaVersione() throws {
        let origine = Materiali.cartella.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/Salvataggi della 1.0.1")
        let cartella = CartellaProgressi()
        try FileManager.default.copyItem(at: origine, to: cartella.url)

        let (letti, provenienza) = cartella.archivio().carica(), attesi = try Self.percorso()
        #expect(provenienza == .ripreso)
        #expect(letti.lezioniAperte == attesi.lezioniAperte && letti.puntoLezione == attesi.puntoLezione)
        #expect(letti.esempi == attesi.esempi && letti.ultimaSchermata == attesi.ultimaSchermata)
        #expect(letti.simulatore.bozze == attesi.simulatore.bozze && letti.simulatore.cronologia.map(\.sql) == ["SELECT 1"])
        #expect(letti.esercizi["E01.1"]?.bozza == attesi.esercizi["E01.1"]?.bozza)
        #expect(letti.esercizi.mapValues(\.stato) == ["E01.1": .conSoluzione, "E01.2": .autonomo])
        #expect(letti.verifiche["M1"]?.foglio == attesi.verifiche["M1"]?.foglio)
        #expect(letti.verifiche.mapValues { $0.ultima?.esito.totale } == ["M1": 4, "M2": 0, Revisore.esame: 5])
        let errori = letti.verifiche.values.flatMap(\.consegne).flatMap(\.correzioni).compactMap { $0.interrotta?.errore }
        #expect(Set(errori.map(\.genere)) == [.sqlite, .bloccato] && errori.count == 4)

        let (appunti, danneggiato) = ArchivioAppunti(cartella: cartella.url).carica()
        #expect(danneggiato == nil && appunti.map(\.titolo) == ["Le chiavi"])
        #expect(appunti.first.flatMap { NSAttributedString(rtf: $0.rtf, documentAttributes: nil) }?.string == "Una chiave")
    }

    @Test("Ogni versione del corso ha i suoi progressi")
    func versioni() throws {
        let cartella = CartellaProgressi(), progressi = try Self.percorso()
        try cartella.archivio("1.0").salva(progressi)
        let (nuovi, provenienza) = cartella.archivio("2.0").carica()
        #expect(provenienza == .nuovo && nuovi.versioneCorso == "2.0" && nuovi.esercizi.isEmpty)
        var altri = nuovi
        altri.puntoLezione["L01"] = "teoria"
        try cartella.archivio("2.0").salva(altri)
        #expect(cartella.archivio("1.0").carica() == (progressi, .ripreso))
        #expect(cartella.archivio("2.0").carica() == (altri, .ripreso))
    }

    /// Un formato futuro può avere campi con altri significati: conta solo il numero.
    @Test("Un file salvato da un'app più recente non è danneggiato: si conserva e si riparte dalla copia", arguments: [
        #"{"formato":2,"versioneCorso":"1.0","introduzioneLetta":794829600}"#,
        #"{"formato":99,"esercizi":["tutto","diverso"]}"#,
    ])
    func appPiuRecente(_ testo: String) throws {
        let cartella = CartellaProgressi(), progressi = try Self.percorso()
        for copia in [progressi, nil] {
            try cartella.scrivi(testo, in: cartella.archivio().file)
            if let copia {
                try cartella.archivio().esporta(copia, in: cartella.archivio().precedente)
            } else {
                try FileManager.default.removeItem(at: cartella.archivio().precedente)
            }
            let (letti, provenienza) = cartella.archivio().carica()
            guard case .piuRecente(let daParte) = provenienza else { Issue.record("provenienza \(provenienza)"); return }
            #expect(letti == copia ?? Progressi(versioneCorso: "1.0"))
            #expect(daParte.lastPathComponent.contains("piu-recente"))
            #expect(try Data(contentsOf: daParte) == Data(testo.utf8), "il file va conservato com'era")
        }
    }

    @Test("Un file di un'altra versione, o di un'app più recente, non viene usato e non si perde", arguments: [
        #"{"formato":1,"versioneCorso":"2.0","introduzioneLetta":794829600}"#,
        #"{"formato":99,"versioneCorso":"1.0","introduzioneLetta":794829600}"#,
    ])
    func fileEstraneo(_ testo: String) throws {
        let cartella = CartellaProgressi()
        try cartella.scrivi(testo, in: cartella.archivio().file)
        let (letti, _) = cartella.archivio().carica()
        #expect(letti == Progressi(versioneCorso: "1.0"))
        try cartella.archivio().salva(letti)
        let conservati = try cartella.contenuto.filter { try Data(contentsOf: cartella.url.appendingPathComponent($0)) == Data(testo.utf8) }
        #expect(conservati.count == 1, "\(cartella.contenuto)")
    }

    @Test("Un file di oggi si legge anche se mancano campi o ce ne sono di nuovi")
    func campiFuturi() throws {
        let cartella = CartellaProgressi()
        try cartella.scrivi(#"{"formato":1,"versioneCorso":"1.0","novità":{"a":[1]},"puntoLezione":{"L01":"teoria"}}"#, in: cartella.archivio().file)
        let (letti, provenienza) = cartella.archivio().carica()
        #expect(provenienza == .ripreso && letti.puntoLezione == ["L01": "teoria"] && letti.esercizi.isEmpty)
    }

    @Test("Una versione con caratteri particolari non esce dalla cartella")
    func nomeDelFile() throws {
        let cartella = CartellaProgressi()
        for versione in ["../../fuori", "1.0/beta", "..", "", "2 à 🎉"] {
            let archivio = ArchivioProgressi(cartella: cartella.url, versione: versione)
            #expect(archivio.file.deletingLastPathComponent().standardizedFileURL.path == cartella.url.standardizedFileURL.path)
            try archivio.salva(Progressi(versioneCorso: versione))
            #expect(archivio.carica().1 == .ripreso, "\(versione)")
        }
    }

    // MARK: Copie esportate

    @Test("Una copia esportata si reimporta; un altro file è rifiutato con un messaggio in italiano")
    func esportazione() throws {
        let cartella = CartellaProgressi(), progressi = try Self.percorso()
        try cartella.archivio().salva(Progressi(versioneCorso: "1.0"))
        let copia = cartella.url.appendingPathComponent("La mia copia.json")
        try cartella.archivio().esporta(progressi, in: copia)
        #expect(try cartella.archivio().importa(da: copia) == progressi)
        #expect(cartella.archivio().carica().0 == Progressi(versioneCorso: "1.0"), "leggere una copia non sostituisce da sé i progressi")

        func messaggio(_ archivio: ArchivioProgressi, _ url: URL) -> String {
            do { _ = try archivio.importa(da: url); return "accettato" } catch { return error.localizedDescription }
        }
        #expect(messaggio(cartella.archivio("2.0"), copia) == "I progressi appartengono alla versione 1.0 del corso.")
        try cartella.scrivi("{}", in: copia)
        #expect(messaggio(cartella.archivio(), copia) == "Il file scelto non contiene progressi di SQLForge.")
        #expect(messaggio(cartella.archivio(), cartella.url.appendingPathComponent("inesistente")) == "Il file scelto non contiene progressi di SQLForge.")
        try cartella.scrivi(#"{"formato":2,"versioneCorso":"1.0"}"#, in: copia)
        #expect(messaggio(cartella.archivio(), copia).contains("versione più recente"))
    }

    // MARK: Scenari e concorrenza

    @Test("Ripristinare lo scenario lascia intatti i progressi")
    func ripristino() throws {
        let cartella = CartellaProgressi(), progressi = try Self.percorso()
        try cartella.archivio().salva(progressi)
        let prima = try Data(contentsOf: cartella.archivio().file)
        let percorso = cartella.archivio().file.path
        for archivio in CaricatoreCorso.nomiArchivi {
            var sessione = try Materiali.sessione(archivio)
            for sql in ["DROP TABLE clienti; DROP TABLE libri", "ATTACH '\(percorso)' AS progressi", "SELECT readfile('\(percorso)')"] { _ = sessione.esegui(sql) }
            sessione = try Materiali.sessione(archivio)
            let righe = try #require(Materiali.corso.scenario(archivio)?.tabelle.first)
            #expect(sessione.esegui("SELECT COUNT(*) FROM \(righe.nome)").istruzioni.first?.tabella?.righe == [[.intero(Int64(righe.numero))]])
        }
        #expect(try Data(contentsOf: cartella.archivio().file) == prima)
        #expect(cartella.archivio().carica() == (progressi, .ripreso))
    }

    @Test("Salvataggi e letture contemporanei non rovinano il file")
    func contemporanei() throws {
        let cartella = CartellaProgressi(), base = try Self.percorso()
        try cartella.archivio().salva(base)
        let condiviso = cartella.archivio(), blocco = NSLock()
        nonisolated(unsafe) var guai: [String] = []
        DispatchQueue.concurrentPerform(iterations: 120) { i in
            var testo: String?
            if i % 3 == 0 {
                let (letti, provenienza) = (i % 2 == 0 ? condiviso : cartella.archivio()).carica()
                if provenienza != .ripreso || letti.esercizi != base.esercizi { testo = "lettura \(i): \(provenienza)" }
            } else {
                var nuovi = base
                nuovi.ultimaSchermata = "schermata/\(i)"
                do { try condiviso.salva(nuovi) } catch { testo = "salvataggio \(i): \(error)" }
            }
            if let testo { blocco.lock(); guai.append(testo); blocco.unlock() }
        }
        #expect(guai.isEmpty, "\(guai.prefix(3))")
        #expect(cartella.archivio().carica().0.ultimaSchermata?.hasPrefix("schermata/") == true)
    }
}

// MARK: - Appunti

@Suite("Progressi: appunti")
struct AppuntiTests {
    static func rtf(_ testo: String) throws -> Data {
        let formattato = NSMutableAttributedString(string: testo, attributes: [.font: NSFont.systemFont(ofSize: 13)])
        formattato.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 13), range: NSRange(location: 0, length: 6))
        return try formattato.data(from: NSRange(location: 0, length: formattato.length),
                                   documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    @Test("Testo, grassetto e collegamento alla lezione si ritrovano dopo il riavvio")
    func riavvio() throws {
        let cartella = CartellaProgressi()
        #expect(ArchivioAppunti(cartella: cartella.url).carica().appunti.isEmpty)
        let testo = "SELECT sceglie le colonne.\nPerché? «è così» 🎉"
        let appunti = [
            Appunto(titolo: "Prima lezione", lezione: "L01", data: istante(0), rtf: try Self.rtf(testo), testo: testo),
            Appunto(titolo: "Vuoto", data: istante(1)),
        ]
        try ArchivioAppunti(cartella: cartella.url).salva(appunti)
        let (letti, danneggiato) = ArchivioAppunti(cartella: cartella.url).carica()
        #expect(letti == appunti && danneggiato == nil)
        let formattato = try NSAttributedString(data: letti[0].rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        #expect(formattato.string == testo)
        let carattere = try #require(formattato.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(carattere.fontDescriptor.symbolicTraits.contains(.bold))
        #expect(letti[1].vuoto && !letti[0].vuoto)
        // Eliminare un appunto è definitivo e non tocca gli altri.
        try ArchivioAppunti(cartella: cartella.url).salva([letti[0]])
        #expect(ArchivioAppunti(cartella: cartella.url).carica().appunti == [letti[0]])
    }

    @Test("La ricerca ignora maiuscole e accenti e vuole tutte le parole")
    func ricerca() {
        let appunto = Appunto(titolo: "Perché GROUP BY", testo: "Raggruppa le città dei clienti.\nHAVING filtra i gruppi dell’archivio.")
        for si in ["perche", "CITTA", "group clienti", "  having  ", "", "à", "l'archivio", "l’archivio"] {
            #expect(appunto.contiene(si), "«\(si)»")
        }
        for no in ["join", "group join", "clienti prodotti"] { #expect(!appunto.contiene(no), "«\(no)»") }
    }

    @Test("I dati appartengono a una copia dell'app per volta")
    func copiaUnica() {
        let cartella = CartellaProgressi()
        #expect(CopiaUnica.riserva(cartella.url) == nil)
        #expect(CopiaUnica.riserva(cartella.url, pazienza: 0.1) == getpid(), "la seconda sa chi li sta usando")
        #expect(CopiaUnica.riserva(CartellaProgressi().url) == nil, "un'altra cartella è libera")
        #expect(CopiaUnica.riserva(URL(fileURLWithPath: "/dev/null/impossibile")) == nil, "se il blocco non si può mettere, l'app si apre")
    }

    @Test("Appunti e progressi stanno in file separati")
    func separati() throws {
        let cartella = CartellaProgressi()
        let appunto = Appunto(titolo: "Da tenere", data: istante(0), testo: "x")
        try ArchivioAppunti(cartella: cartella.url).salva([appunto])
        try cartella.archivio().salva(try SalvataggioTests.percorso())
        try cartella.archivio().salva(Progressi(versioneCorso: "1.0"))
        #expect(ArchivioAppunti(cartella: cartella.url).carica().appunti == [appunto])
        #expect(cartella.contenuto == ["appunti.json", "progressi-1.0.json"])
    }

    @Test("Un file di appunti rovinato viene segnalato e conservato", arguments: ["", "{}", "[{\"titolo\":\"x\"}]", "[1", "non è un JSON"])
    func rovinato(_ testo: String) throws {
        let cartella = CartellaProgressi(), archivio = ArchivioAppunti(cartella: cartella.url)
        try cartella.scrivi(testo, in: archivio.file)
        let (letti, danneggiato) = archivio.carica()
        #expect(letti.isEmpty)
        let daParte = try #require(danneggiato)
        try archivio.salva([Appunto(titolo: "Nuovo")])
        #expect(try Data(contentsOf: daParte) == Data(testo.utf8))
        #expect(archivio.carica().appunti.count == 1)
    }

    /// Un file presente ma non leggibile non equivale a nessun appunto: il salvataggio successivo lo sostituirebbe.
    @Test("Un file di appunti che non si riesce a leggere non viene perso")
    func nonLeggibile() throws {
        let cartella = CartellaProgressi(), archivio = ArchivioAppunti(cartella: cartella.url)
        try archivio.salva([Appunto(titolo: "Importante", data: istante(0), testo: "da non perdere")])
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: archivio.file.path)
        let (letti, danneggiato) = archivio.carica()
        #expect(letti.isEmpty)
        try? archivio.salva([Appunto(titolo: "Nuovo", data: istante(1))])
        let rimasti = try cartella.contenuto.contains { nome in
            let percorso = cartella.url.appendingPathComponent(nome).path
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: percorso)
            return try String(contentsOfFile: percorso, encoding: .utf8).contains("da non perdere")
        }
        #expect(danneggiato != nil, "l'app non sa che gli appunti esistono")
        #expect(rimasti, "gli appunti di prima sono stati sovrascritti")
    }
}
