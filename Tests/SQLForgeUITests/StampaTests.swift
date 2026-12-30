import AppKit
import Foundation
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
        let pagine = try pagine(compositore.lezioni(corso.contenuti.lezioni, opzioni: OpzioniStampa(suggerimenti: true)))
        for lezione in corso.contenuti.lezioni {
            for testo in lezione.teoria + [lezione.titolo, lezione.esempio.spiegazione, lezione.attenzione]
                + lezione.esercizi.map(\.suggerimento) {
                #expect(pagine.contiene(testo), "\(lezione.id)")
            }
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
        let pagine = try pagine(compositore.lezioni([corso.contenuti.lezioni[0]], opzioni: OpzioniStampa(teoria: false, esempio: false, risposte: .mie)))
        #expect(pagine.contiene(sql))
        #expect(pagine.contiene("Svolto senza consultare la soluzione."))
        #expect(pagine.contiene("Non ancora svolto."))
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

    @Test("Un titolo non resta mai da solo in fondo alla pagina")
    func titoli() throws {
        // Testi di lunghezza diversa spostano il titolo in ogni punto della pagina.
        for righe in stride(from: 1, through: 60, by: 1) {
            let documento = DocumentoStampa(titolo: "Prova", blocchi: [
                .testo(Array(repeating: "riga", count: righe).joined(separator: "\n")), .sezione("SEZIONE"), .testo("contenuto"),
            ])
            let pagine = try pagine(documento)
            let pagina = try #require(pagine.first { $0.contains("SEZIONE") })
            #expect(pagina.contains("contenuto"), "con \(righe) righe prima")
        }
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

    @Test("Il nome del file non contiene caratteri vietati")
    func nomeFile() {
        #expect(DocumentoStampa(titolo: "A/B: \"C\"?", blocchi: []).nomeFile == "A-B- -C--")
    }
}
