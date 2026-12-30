import AppKit
import Foundation
import PDFKit
@testable import SQLForgeCore
@testable import SQLForgeUI
import Testing

@MainActor
@Suite("Stampa")
struct StampaTests {
    let cartella: CartellaProvvisoria
    let modello: ModelloApp
    let corso: ModelloApp.Corso

    init() throws {
        cartella = try CartellaProvvisoria()
        modello = cartella.modello()
        corso = try #require(modello.corso)
    }

    private var compositore: CompositoreStampa { CompositoreStampa(modello)! }

    @Test("Le esercitazioni contengono tutte le 96 consegne e nessun aiuto non richiesto")
    func esercitazioni() throws {
        let documento = compositore.lezioni(corso.contenuti.lezioni, opzioni: OpzioniStampa(teoria: false, esempio: false))
        let pagine = try pagine(documento)
        for esercizio in corso.contenuti.lezioni.flatMap(\.esercizi) {
            #expect(pagine.contiene(esercizio.consegna), "\(esercizio.id)")
            #expect(!pagine.contiene("Suggerimento: \(esercizio.suggerimento)"), "\(esercizio.id)")
        }
        // Una lezione per foglio: gli esercizi si distribuiscono uno per uno.
        #expect(pagine.count >= 32)
    }

    @Test("Le lezioni complete contengono teoria, esempio, spiegazione e avvertenza")
    func lezioni() throws {
        let pagine = try pagine(compositore.lezioni(corso.contenuti.lezioni, opzioni: OpzioniStampa()))
        for lezione in corso.contenuti.lezioni {
            for testo in lezione.teoria + [lezione.titolo, lezione.esempio.spiegazione, lezione.attenzione] {
                #expect(pagine.contiene(testo), "\(lezione.id)")
            }
        }
    }

    @Test("La stampa contiene solo i suggerimenti già chiesti")
    func suggerimenti() throws {
        let lezione = corso.contenuti.lezioni[0], opzioni = OpzioniStampa(teoria: false, esempio: false, suggerimenti: true)
        #expect(try !pagine(compositore.lezioni([lezione], opzioni: opzioni)).contiene("Suggerimento:"))
        modello.aggiornaEsercizio("E01.2") { $0.mostraSuggerimento() }
        let pagine = try pagine(compositore.lezioni([lezione], opzioni: opzioni))
        #expect(lezione.esercizi.map { pagine.contiene("Suggerimento: \($0.suggerimento)") } == [false, true, false])
    }

    @Test("Lo spazio per scrivere a mano basta per la soluzione impaginata")
    func spazio() throws {
        for (id, soluzione) in corso.materiale.chiavi.soluzioni where !id.hasPrefix("X") {
            let righe = FormattatoreSQL.formatta(soluzione.sql).split(separator: "\n").count
            #expect(corso.materiale.righePerScrivere(id) > righe, "\(id): \(righe)")
        }
    }

    @Test("La stampa contiene solo le soluzioni già aperte o già trovate")
    func soluzioni() throws {
        let lezione = corso.contenuti.lezioni[0], opzioni = OpzioniStampa(teoria: false, esempio: false, soluzioni: true)
        let chiave = try #require(corso.revisore.soluzione(esercizio: "E01.2"))
        #expect(try !pagine(compositore.lezioni([lezione], opzioni: opzioni)).contiene(chiave.spiegazione))
        modello.aggiornaEsercizio("E01.2") { $0.mostraSoluzione() }
        let pagine = try pagine(compositore.lezioni([lezione], opzioni: opzioni))
        #expect(pagine.contiene(chiave.spiegazione))
        #expect(pagine.contiene("Soluzione non ancora aperta."))
    }

    @Test("Le proprie risposte si stampano con il loro giudizio")
    func risposte() throws {
        let sql = "SELECT nome FROM prodotti;"
        let esito = try corso.correttore.valuta("E01.1", risposta: sql)
        modello.aggiornaEsercizio("E01.1") { $0.bozza = sql; $0.registra(esito, sql: sql) }
        func stampate() throws -> [String] {
            try pagine(compositore.lezioni([corso.contenuti.lezioni[0]], opzioni: OpzioniStampa(teoria: false, esempio: false, risposte: .mie)))
        }
        #expect(try stampate().contiene(sql + "Svolto senza consultare la soluzione."))
        #expect(try stampate().contiene("Non ancora svolto."))

        // Una bozza nuova non eredita il giudizio della risposta di prima.
        modello.aggiornaEsercizio("E01.1") { $0.bozza = "SELECT nome FROM" }
        #expect(try stampate().contiene("SELECT nome FROM Risposta mai verificata."))
        // Ripetendo, si ristampa l'ultima risposta finché non ce n'è un'altra.
        modello.aggiornaEsercizio("E01.1") { $0.bozza = sql; $0.ricomincia() }
        #expect(try stampate().contiene(sql + "Svolto senza consultare la soluzione."))

        let sbagliata = "SELECT id FROM clienti;"
        let respinta = try corso.correttore.valuta("E01.2", risposta: sbagliata)
        modello.aggiornaEsercizio("E01.2") { $0.bozza = sbagliata; $0.registra(respinta, sql: sbagliata) }
        #expect(try stampate().contiene(sbagliata + "Risposta non corretta."))
        // Ciò che è stato scritto dopo la soluzione resta chiuso finché si ripete.
        modello.aggiornaEsercizio("E01.1") { $0.mostraSoluzione(); $0.registra(esito, sql: sql); $0.ricomincia() }
        modello.aggiornaEsercizio("E01.2") { $0 = ProgressoEsercizio(); $0.mostraSoluzione(); $0.registra(respinta, sql: sbagliata); $0.ricomincia() }
        #expect(try stampate().contiene("Da ripetere."))
        #expect(try !stampate().contiene(sbagliata))
    }

    @Test("I fogli delle prove contengono le consegne e nessuna risposta")
    func prove() throws {
        let verifiche = try pagine(compositore.fogliProve(corso.contenuti.moduli)), esame = try pagine(compositore.fogliEsame())
        for modulo in corso.contenuti.moduli {
            for quiz in modulo.quiz {
                #expect(verifiche.contieneParole(quiz.domanda), "\(quiz.id)")
                let spiegazione = try #require(corso.materiale.chiavi.quiz[quiz.id]).spiegazione
                #expect(!verifiche.contiene(spiegazione), "\(quiz.id)")
            }
            for prova in modulo.prova { #expect(verifiche.contiene(prova.consegna)) }
        }
        for prova in corso.contenuti.esame.prove { #expect(esame.contiene(prova.consegna)) }
        for (id, soluzione) in corso.materiale.chiavi.soluzioni where id.hasPrefix("T") || id.hasPrefix("F") {
            #expect(!(verifiche + esame).contiene(soluzione.sql), "\(id)")
        }
    }

    @Test("La correzione stampata contiene risposte, soluzioni, punti e la spiegazione degli errori, una volta sola")
    func correzione() throws {
        let modulo = corso.contenuti.moduli[0], risposte = ["T1.1": "SELECT id FROM libri;", "T1.2": "SELECT cita\nFROM clienti;"]
        let consegna = try corso.revisore.correggi(modulo: modulo, quiz: [:], sql: risposte)
        let pagine = try pagine(compositore.revisione(consegna))
        for prova in modulo.prova {
            #expect(pagine.contiene(prova.consegna))
            #expect(try pagine.contiene(#require(corso.materiale.chiavi.soluzioni[prova.id]).spiegazione))
        }
        #expect(pagine.contiene("FROM clienti; Colonna non trovata Nessuna delle tabelle usate ha una colonna chiamata cita."))
        #expect(pagine.contiene("Messaggio di SQLite, riga 1: no such column: cita."))
        #expect(pagine.contiene("Risultato completo sulle due serie: 0 punti. La risposta si interrompe prima della fine."))
        #expect(pagine.joined().components(separatedBy: compatta("Colonna non trovata")).count == 2)

        // Di un compito lasciato in bianco non serve spiegare ogni voce.
        let esame = try SQLForgeUITests.pagine(compositore.revisione(corso.revisore.correggiEsame(sql: ["F1": "SELECT id FROM ticket;", "F2": " \n"], frasi: [:])))
        #expect(esame.contiene("Nessuna risposta."))
        #expect(!esame.contiene("Non c’è ancora una risposta"))
        #expect(esame.contiene("Tabelle e collegamenti: 1 punto verificato."))
    }

    @Test("La revisione stampata dice che cosa controllare, perché un compito è azzerato e che cosa ripassare")
    func revisione() throws {
        let chiavi = corso.materiale.chiavi.soluzioni, avviso = "Compito azzerato" + corso.compitoAzzerato
        let sbagliato = try pagine(compositore.revisione(corso.revisore.correggiEsame(sql: ["F1": "DELETE FROM ticket; SELECT 1;"], frasi: [:])))
        #expect(sbagliato.contiene(avviso))
        #expect(corso.regole.controlliEsame.count == 8)
        for controllo in corso.regole.controlliEsame.values { #expect(sbagliato.contiene("Che cosa controllare" + controllo)) }
        #expect(sbagliato.contiene("Da ripassare"))

        let giuste = Dictionary(uniqueKeysWithValues: corso.contenuti.esame.prove.compactMap { prova in chiavi[prova.id].map { (prova.id, $0.sql) } })
        let giusto = try pagine(compositore.revisione(corso.revisore.correggiEsame(sql: giuste, frasi: [:])))
        #expect(!giusto.contiene(avviso) && !giusto.contiene("Da ripassare"))
        let modulo = corso.contenuti.moduli[1]
        #expect(try pagine(compositore.revisione(corso.revisore.correggi(modulo: modulo, quiz: [:], sql: [:])))
            .contiene(#require(corso.regole.ripasso[modulo.id])))
    }

    @Test("Un titolo non resta mai da solo in fondo alla pagina, un gruppo non si divide")
    func titoli() throws {
        // Testi di lunghezza diversa spostano ciò che segue in ogni punto della pagina.
        for righe in stride(from: 1, through: 60, by: 1) {
            let prima = BloccoStampa.testo(Array(repeating: "riga", count: righe).joined(separator: "\n"))
            let conTitolo = try pagine(DocumentoStampa(titolo: "Prova", blocchi: [prima, .sezione("SEZIONE"), .testo("contenuto")]))
            #expect(try #require(conTitolo.first { $0.contains("SEZIONE") }).contains("contenuto"), "con \(righe) righe prima")
            let conGruppo = try pagine(DocumentoStampa(titolo: "Prova", blocchi: [
                prima, .insieme([.etichetta("gruppo"), .testo("consegna"), .codice("SELECT 1;"), .nota("giudizio")]),
            ]))
            #expect(try #require(conGruppo.first { $0.contains("GRUPPO") }).contains("giudizio"), "con \(righe) righe prima")
        }
    }

    @Test("Una tabella con molte colonne resta nei margini e non spezza date e numeri")
    func tabellaLarga() async throws {
        let area = modello.simulatore
        area.testo = "SELECT * FROM ordini AS o JOIN righe AS r ON r.ordine_id = o.id JOIN prodotti AS p ON p.id = r.prodotto_id;"
        try await area.eseguiEAspetta()
        let unione = try #require(area.ultimaLettura)
        #expect(unione.colonne.count == 13)
        let larghissima = Tabella(colonne: (1...20).map { "colonna_\($0)" }, righe: [Array(repeating: .testo("parola-senza-spazi"), count: 20)])
        // Con colonne tutte uguali le date non ci starebbero: lo spazio lo devono cedere i testi.
        let conTesti = Tabella(colonne: ["id", "d1", "d2", "d3", "d4", "t1", "t2", "t3"], righe: [
            [.intero(1)] + Array(repeating: .testo("2026-03-10"), count: 4) + Array(repeating: .testo("un testo lungo da mandare a capo più volte"), count: 3),
        ])
        for tabella in [unione, larghissima, conTesti] {
            let documento = DocumentoStampa(titolo: "Larga", blocchi: [.tabella(tabella)])
            let pdf = try #require(PDFDocument(data: ImpaginatoreStampa(documento).pdf())), pagina = try #require(pdf.page(at: 0))
            let foglio = pagina.bounds(for: .mediaBox)
            let testo = try #require(pagina.selection(for: CGRect(x: 0, y: 50, width: foglio.width, height: foglio.height - 100)))
            #expect(testo.bounds(for: pagina).maxX <= foglio.width - 54 + 1)
            for data in Set(tabella.righe.flatMap { $0.map(\.descrizione) }) where data.hasPrefix("20") {
                #expect(testo.string?.contains(data) == true, "\(data)")
            }
        }
    }

    @Test("Le colonne cedono spazio dai testi più lunghi")
    func larghezze() {
        // Tutto va a capo fra le parole: chi ha più testo cede di più.
        #expect(ImpaginatoreStampa.stringi([50, 300, 150], parole: [50, 60, 40], in: 325) == [50, 180, 95])
        // Le parole non ci stanno: si spezzano le più lunghe.
        #expect(ImpaginatoreStampa.stringi([50, 300, 150], parole: [50, 300, 150], in: 250) == [50, 100, 100])
    }

    @Test("Un testo più lungo di una pagina continua nella successiva senza perdite")
    func testoLungo() throws {
        let parole = (1...4000).map { "p\($0)" }
        let righe = (1...300).map { "SELECT \($0);" }
        let pagine = try pagine(DocumentoStampa(titolo: "Lungo", blocchi: [
            .testo(parole.joined(separator: " ")), .codice(righe.joined(separator: "\n")),
            .tabella(Tabella(colonne: ["n"], righe: (1...200).map { [.intero(Int64($0 + 70_000))] })),
        ]))
        #expect(pagine.count > 8)
        #expect(pagine.contiene(parole.joined()))
        for riga in righe { #expect(pagine.contiene(riga)) }
        for numero in 70_001...70_200 { #expect(pagine.contiene(String(numero))) }
    }

    @Test("Gli appunti si stampano con testo, comandi e valori distinti")
    func appunti() throws {
        let tabella = Tabella(colonne: ["nota"], righe: [[.testo("")], [.nullo], [.intero(0)]])
        modello.salvaNegliAppunti(sql: "SELECT nota FROM prova;", tabella: tabella, titolo: "Esempio X01", lezione: "L01")
        modello.nuovoAppunto(titolo: "Vuoto")
        let documento = compositore.appunti(modello.appunti)
        #expect(documento.titolo == "I miei appunti")
        let pagine = try pagine(documento)
        #expect(pagine.count == 2)
        #expect(pagine.contiene("SELECT nota FROM prova;"))
        #expect(pagine.contiene("''NULL0"))
        #expect(pagine.contiene("Nessun testo."))
    }

    @Test("Con la lezione si stampano tutti i suoi appunti scritti")
    func appuntiDellaLezione() throws {
        modello.nuovoAppunto(titolo: "Primo", lezione: "L01", contenuto: NSAttributedString(string: "Prima nota"))
        modello.nuovoAppunto(titolo: "Secondo", lezione: "L01", contenuto: NSAttributedString(string: "Altra nota"))
        modello.nuovoAppunto(titolo: "Vuoto", lezione: "L01")
        let pagine = try pagine(compositore.lezioni([corso.contenuti.lezioni[0]], opzioni: OpzioniStampa(appunti: true)))
        for testo in ["I miei appunti", "PRIMO", "Prima nota", "SECONDO", "Altra nota"] { #expect(pagine.contiene(testo), "\(testo)") }
        #expect(!pagine.contiene("VUOTO"))
    }

    @Test("La stampa del simulatore riporta anche l’esito dei comandi senza tabella")
    func effetti() async throws {
        let area = modello.simulatore
        area.testo = "BEGIN; UPDATE prodotti SET scorte = 0 WHERE id = 1; SELECT id FROM prodotti WHERE scorte = 0; ROLLBACK;"
        try await area.eseguiEAspetta()
        let pagine = try pagine(compositore.risultato(titolo: "Prova", scenario: area.scenario, sql: area.testo, esecuzione: area.esecuzione))
        for testo in ["Transazione aperta.", "1 riga modificata.", "Le modifiche sono annullate."] { #expect(pagine.contiene(testo), "\(testo)") }
    }

    @Test("Il nome del file non contiene caratteri vietati")
    func nomeFile() {
        #expect(DocumentoStampa(titolo: "A/B: \"C\"?", blocchi: []).nomeFile == "A-B- -C--")
    }
}
