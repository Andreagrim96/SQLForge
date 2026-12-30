import Foundation
import Testing
@testable import SQLForgeCore

/// Le regole di valutazione.json: punti, soglie, minimi, ROLLBACK, modifiche estranee e
/// autovalutazione. Prima con punteggi costruiti a mano, poi con consegne vere corrette dal
/// `Revisore`, come fa il programma.
@Suite("Punteggi e soglie")
struct PunteggiTests {
    static let revisore = Revisore(Materiali.corso, correttore: Materiali.correttore)
    static let moduli = Materiali.corso.corso.moduli.map(\.id)

    /// Una prova con i punti già decisi: prima i verificati, poi i dichiarati, poi quelli in attesa
    /// di autovalutazione. Le voci che restano sono perse.
    static func prova(_ id: String, _ verificati: Int, dichiarati: Int = 0, inAttesa: Int = 0, su massimo: Int,
                      azzerata: Bool = false, annullamento: Bool? = nil) -> PunteggioProva {
        let voci = (0..<massimo).map { i -> VocePunteggio in
            let sospesa = i >= verificati && i < verificati + dichiarati + inAttesa
            return VocePunteggio(criterio: "voce\(i + 1)", titolo: "Voce \(i + 1)", massimo: 1,
                                 stato: i < verificati ? .soddisfatto : sospesa ? .daRivedere : .nonSoddisfatto,
                                 motivo: "", autovalutazione: sospesa && i < verificati + dichiarati ? true : nil)
        }
        return PunteggioProva(id: id, voci: voci, azzerata: azzerata, annullamentoEffettivo: annullamento)
    }

    /// Gli otto compiti con i punti indicati, da F1 a F8.
    static func compiti(_ punti: [Int], annullato: Bool?) -> [PunteggioProva] {
        punti.enumerated().map { i, n in
            prova("F\(i + 1)", n, su: 5, annullamento: i == 5 ? annullato : nil)
        }
    }

    // MARK: Regole del modulo

    struct CasoModulo: CustomTestStringConvertible, Sendable {
        let quiz: Int, prima: Int, seconda: Int, superata: Bool, nota: String
        init(_ quiz: Int, _ prima: Int, _ seconda: Int, _ superata: Bool, _ nota: String) {
            (self.quiz, self.prima, self.seconda, self.superata, self.nota) = (quiz, prima, seconda, superata, nota)
        }
        var testDescription: String { "\(quiz)/4 + \(prima)/3 + \(seconda)/3 • \(nota)" }
    }

    @Test("Verifica di modulo", arguments: [
        CasoModulo(4, 1, 3, false, "8 su 10 ma una prova da 1 su 3"),
        CasoModulo(4, 3, 1, false, "8 su 10 ma l’altra prova da 1 su 3"),
        CasoModulo(3, 2, 3, true, "esattamente 8 su 10 con 2/3 e 3/3"),
        CasoModulo(3, 3, 2, true, "esattamente 8 su 10 con 3/3 e 2/3"),
        CasoModulo(4, 2, 2, true, "esattamente 8 su 10 con entrambe le prove al minimo"),
        CasoModulo(2, 3, 3, true, "esattamente 8 su 10 con due domande sbagliate"),
        CasoModulo(3, 2, 2, false, "7 su 10"),
        CasoModulo(1, 3, 3, false, "7 su 10 con le prove perfette"),
        CasoModulo(4, 0, 3, false, "una prova da zero"),
        CasoModulo(4, 3, 3, true, "punteggio pieno"),
        CasoModulo(0, 0, 0, false, "nessun punto"),
    ])
    func modulo(_ caso: CasoModulo) {
        let prove = [Self.prova("T1.1", caso.prima, su: 3), Self.prova("T1.2", caso.seconda, su: 3)]
        let esito = Self.revisore.regole.modulo(quizCorretti: caso.quiz, prove: prove)
        #expect(esito.stato == (caso.superata ? .superata : .nonSuperata))
        #expect(esito.stato.raggiunta == caso.superata)
        #expect(esito.totale == caso.quiz + caso.prima + caso.seconda)
        #expect(esito.massimo == 10 && esito.soglia == 8 && esito.puntiDichiarati == 0)
        // I requisiti dicono quale condizione manca.
        let requisiti = esito.requisiti.map(\.soddisfatto)
        #expect(requisiti == [esito.totale >= 8, caso.prima >= 2, caso.seconda >= 2])
    }

    @Test("Verifica di modulo: tutte le combinazioni di punti", arguments: 0...4)
    func moduloCompleto(_ quiz: Int) {
        for prima in 0...3 {
            for seconda in 0...3 {
                let prove = [Self.prova("T1.1", prima, su: 3), Self.prova("T1.2", seconda, su: 3)]
                let esito = Self.revisore.regole.modulo(quizCorretti: quiz, prove: prove)
                let attesa = quiz + prima + seconda >= 8 && prima >= 2 && seconda >= 2
                #expect(esito.stato == (attesa ? .superata : .nonSuperata), "\(quiz) + \(prima) + \(seconda)")
            }
        }
    }

    // MARK: Regole dell'esame

    struct CasoEsame: CustomTestStringConvertible, Sendable {
        let punti: [Int], annullato: Bool?, superato: Bool, nota: String
        init(_ punti: [Int], annullato: Bool?, _ superato: Bool, _ nota: String) {
            (self.punti, self.annullato, self.superato, self.nota) = (punti, annullato, superato, nota)
        }
        var testDescription: String { "\(punti.reduce(0, +))/40 • \(nota)" }
    }

    @Test("Esame", arguments: [
        CasoEsame([5, 5, 5, 3, 4, 3, 4, 3], annullato: true, true, "esattamente 32 con F4 e F6 a 3 su 5 e ROLLBACK"),
        CasoEsame([5, 5, 5, 3, 4, 3, 4, 3], annullato: false, false, "32 su 40 senza ROLLBACK in F6"),
        CasoEsame([5, 5, 5, 3, 4, 3, 4, 3], annullato: nil, false, "32 su 40 senza notizia del ROLLBACK"),
        CasoEsame([4, 4, 4, 4, 4, 4, 4, 4], annullato: true, true, "32 distribuiti in modo uniforme"),
        CasoEsame([5, 5, 0, 5, 5, 5, 5, 2], annullato: true, true, "32 con un compito a zero diverso da F4 e F6"),
        CasoEsame([5, 5, 5, 3, 4, 3, 4, 2], annullato: true, false, "31 su 40"),
        CasoEsame([5, 5, 5, 2, 5, 5, 5, 5], annullato: true, false, "37 ma F4 a 2 su 5"),
        CasoEsame([5, 5, 5, 5, 5, 2, 5, 5], annullato: true, false, "37 ma F6 a 2 su 5"),
        CasoEsame([5, 5, 5, 5, 5, 5, 5, 5], annullato: false, false, "40 su 40 senza ROLLBACK in F6"),
        CasoEsame([5, 5, 5, 5, 5, 5, 5, 5], annullato: true, true, "punteggio pieno"),
        CasoEsame([5, 5, 5, 5, 5, 0, 5, 5], annullato: true, false, "35 ma F6 azzerato"),
    ])
    func esame(_ caso: CasoEsame) {
        let esito = Self.revisore.regole.esame(prove: Self.compiti(caso.punti, annullato: caso.annullato))
        #expect(esito.stato == (caso.superato ? .superata : .nonSuperata))
        #expect(esito.totale == caso.punti.reduce(0, +))
        #expect(esito.massimo == 40 && esito.soglia == 32)
        let requisiti = esito.requisiti.map(\.soddisfatto)
        #expect(requisiti == [esito.totale >= 32, caso.punti[3] >= 3, caso.punti[5] >= 3, caso.annullato == true])
    }

    @Test("Con meno prove di quelle previste non si supera nulla")
    func consegneIncomplete() {
        let regole = Self.revisore.regole
        #expect(regole.modulo(quizCorretti: 4, prove: [Self.prova("T1.1", 3, su: 3)]).stato == .nonSuperata)
        #expect(regole.modulo(quizCorretti: 4, prove: []).stato == .nonSuperata)
        let sette = Array(Self.compiti(Array(repeating: 5, count: 8), annullato: true).dropFirst())
        #expect(regole.esame(prove: sette).totale == 35)
        #expect(regole.esame(prove: sette).stato == .nonSuperata)
        #expect(regole.esame(prove: []).stato == .nonSuperata)
    }

    @Test("Soglie, minimi e pesi vengono da valutazione.json")
    func soglieDalFile() throws {
        let valutazione = Materiali.corso.valutazione
        #expect(valutazione.lezione.esercizi == 3 && valutazione.lezione.autonomiMinimi == 2)
        #expect(valutazione.modulo.soglia == 8 && valutazione.modulo.massimo == 10)
        #expect(valutazione.modulo.minimoPerProva == 2 && valutazione.modulo.puntiPerProva == 3)
        #expect(valutazione.esame.soglia == 32 && valutazione.esame.massimo == 40)
        #expect(valutazione.esame.minimi == ["F4": 3, "F6": 3])
        #expect(valutazione.esame.rollbackObbligatorio == "F6")

        // Cambiando il file cambiano le regole: nessuna soglia è scritta nel programma.
        let file = Materiali.cartella.appendingPathComponent("contenuti/valutazione.json")
        var testo = try String(contentsOf: file, encoding: .utf8)
        for (vecchio, nuovo) in [("\"soglia\": 8", "\"soglia\": 9"), ("\"soglia\": 32", "\"soglia\": 33"),
                                 ("\"minimo_per_prova\": 2", "\"minimo_per_prova\": 1"), ("\"F4\": 3", "\"F2\": 5")] {
            #expect(testo.components(separatedBy: vecchio).count == 2, "\(vecchio)")
            testo = testo.replacingOccurrences(of: vecchio, with: nuovo)
        }
        let altre = RegolePunteggio(try JSONDecoder().decode(Valutazione.self, from: Data(testo.utf8)))
        func modulo(_ quiz: Int, _ a: Int, _ b: Int) -> EsitoProva {
            altre.modulo(quizCorretti: quiz, prove: [Self.prova("T1.1", a, su: 3), Self.prova("T1.2", b, su: 3)])
        }
        #expect(modulo(3, 2, 3).stato == .nonSuperata)
        #expect(modulo(4, 2, 3).stato == .superata)
        #expect(modulo(4, 3, 1).requisiti.map(\.soddisfatto) == [false, true, true])
        #expect(altre.esame(prove: Self.compiti([5, 5, 5, 3, 4, 3, 4, 3], annullato: true)).stato == .nonSuperata)
        #expect(altre.esame(prove: Self.compiti([5, 5, 5, 2, 5, 3, 5, 3], annullato: true)).stato == .superata)
        #expect(altre.esame(prove: Self.compiti([5, 4, 5, 5, 5, 5, 5, 5], annullato: true)).stato == .nonSuperata)

        // Anche il peso di ogni voce si ricava dai punti indicati nel file.
        let giusta = try Materiali.valuta("T1.1", Materiali.soluzione("T1.1").sql)
        #expect(PunteggioProva.modulo(giusta, punti: 3).verificati == 3)
        #expect(PunteggioProva.modulo(giusta, punti: 6).verificati == 6)
        #expect(PunteggioProva.esame(giusta, punti: 5).verificati == 5)
        #expect(PunteggioProva.esame(giusta, punti: 10).verificati == 10)
    }

    // MARK: Punti verificati e dichiarati

    @Test("I punti dichiarati restano distinti da quelli verificati")
    func dichiaratiDistinti() {
        func esito(_ quiz: Int, _ a: PunteggioProva, _ b: PunteggioProva) -> EsitoProva {
            Self.revisore.regole.modulo(quizCorretti: quiz, prove: [a, b])
        }
        let piena = Self.prova("T4.1", 3, su: 3)

        let inAttesa = esito(2, piena, Self.prova("T4.2", 2, inAttesa: 1, su: 3))
        #expect(inAttesa.stato == .daCompletare && !inAttesa.stato.raggiunta)
        #expect(inAttesa.puntiVerificati == 7 && inAttesa.puntiDichiarati == 0 && inAttesa.puntiInAttesa == 1)
        #expect(inAttesa.totale == 7)

        let dichiarata = esito(2, piena, Self.prova("T4.2", 2, dichiarati: 1, su: 3))
        #expect(dichiarata.stato == .superataConAutovalutazione)
        #expect(dichiarata.puntiVerificati == 7 && dichiarata.puntiDichiarati == 1 && dichiarata.puntiInAttesa == 0)

        // Se bastano i punti verificati, una voce in attesa non toglie il superamento.
        let gia = esito(3, piena, Self.prova("T4.2", 2, inAttesa: 1, su: 3))
        #expect(gia.stato == .superata && gia.puntiVerificati == 8 && gia.puntiInAttesa == 1)

        // Il minimo della singola prova può dipendere dalla voce in attesa.
        #expect(esito(4, piena, Self.prova("T4.2", 1, inAttesa: 1, su: 3)).stato == .daCompletare)
        #expect(esito(4, piena, Self.prova("T4.2", 1, dichiarati: 1, su: 3)).stato == .superataConAutovalutazione)
        // Anche con tutte le voci in attesa la soglia può essere fuori portata.
        #expect(esito(1, piena, Self.prova("T4.2", 2, inAttesa: 1, su: 3)).stato == .nonSuperata)
        #expect(esito(4, piena, Self.prova("T4.2", 0, inAttesa: 1, su: 3)).stato == .nonSuperata)
    }

    @Test("Nessuna autovalutazione sostituisce il ROLLBACK di F6")
    func rollbackNonDichiarabile() {
        let regole = Self.revisore.regole
        for annullato in [false, nil] as [Bool?] {
            var compiti = Self.compiti(Array(repeating: 5, count: 8), annullato: annullato)
            compiti[5] = Self.prova("F6", 0, dichiarati: 5, su: 5, annullamento: annullato)
            #expect(regole.esame(prove: compiti).totale == 40)
            #expect(regole.esame(prove: compiti).stato == .nonSuperata)
            // Le voci in attesa non promettono un superamento che non può arrivare.
            compiti[5] = Self.prova("F6", 0, inAttesa: 5, su: 5, annullamento: annullato)
            #expect(regole.esame(prove: compiti).stato == .nonSuperata)
        }
        var compiti = Self.compiti(Array(repeating: 5, count: 8), annullato: true)
        compiti[5] = Self.prova("F6", 2, dichiarati: 1, su: 5, annullamento: true)
        #expect(regole.esame(prove: compiti).stato == .superataConAutovalutazione)
        compiti[5] = Self.prova("F6", 2, inAttesa: 1, su: 5, annullamento: true)
        #expect(regole.esame(prove: compiti).stato == .daCompletare)
    }

    @Test("Una modifica estranea azzera la singola prova, punti dichiarati compresi")
    func azzeramento() {
        let azzerata = Self.prova("T7.2", 1, dichiarati: 1, inAttesa: 1, su: 3, azzerata: true)
        #expect(azzerata.verificati == 0 && azzerata.dichiarati == 0 && azzerata.inAttesa == 0)
        #expect(azzerata.totale == 0 && azzerata.massimo == 3)
        let regole = Self.revisore.regole
        // Le altre prove conservano i loro punti.
        let modulo = regole.modulo(quizCorretti: 4, prove: [Self.prova("T7.1", 3, su: 3), azzerata])
        #expect(modulo.totale == 7 && modulo.stato == .nonSuperata)
        var compiti = Self.compiti(Array(repeating: 5, count: 8), annullato: true)
        compiti[0] = Self.prova("F1", 5, su: 5, azzerata: true)
        #expect(regole.esame(prove: compiti).totale == 35)
        #expect(regole.esame(prove: compiti).stato == .superata)
    }

    // MARK: Consegne vere

    static func soluzioni(_ prove: [Prova]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: prove.map { ($0.id, Materiali.soluzione($0.id).sql) })
    }

    /// Le prime `giuste` domande con la risposta esatta, le altre con una sbagliata.
    static func quiz(_ modulo: Modulo, giuste: Int) -> [String: String] {
        var risposte: [String: String] = [:]
        for (i, domanda) in modulo.quiz.enumerated() {
            let corretta = Materiali.corso.chiavi.quiz[domanda.id]!.corretta
            risposte[domanda.id] = i < giuste ? corretta : domanda.lettere.first { $0 != corretta }
        }
        return risposte
    }

    static func verifica(_ id: String, giuste: Int, _ cambiate: [String: String]) throws -> Consegna {
        let modulo = try #require(Materiali.corso.corso.modulo(id))
        let sql = soluzioni(modulo.prova).merging(cambiate) { $1 }
        return try revisore.correggi(modulo: modulo, quiz: quiz(modulo, giuste: giuste), sql: sql)
    }

    static func esameFinale(_ cambiati: [String: String] = [:]) throws -> Consegna {
        let sql = soluzioni(Materiali.corso.corso.esame.prove).merging(cambiati) { $1 }
        return try revisore.correggiEsame(sql: sql, frasi: ["F1": "Una riga è un ticket urgente ancora aperto."])
    }

    /// Risposte a cui manca qualcosa di preciso, con i punti che restano.
    enum Parziali {
        // Moduli.
        static let t11 = "SELECT titolo FROM libri WHERE anno >= 2020 ORDER BY anno, id;"
        static let t21 = "SELECT oggetto, id FROM ticket WHERE priorita IN (1, 2) AND chiusura IS NULL AND oggetto LIKE 'Errore%';"
        static let t42 = """
            SELECT categoria, CAST(1000.0 * SUM(CASE WHEN scorte = 0 THEN 1 ELSE 0 END) / COUNT(*) + 0.5 AS INTEGER) / 10.0 AS pct
            FROM prodotti GROUP BY categoria;
            """
        static let t72 = """
            BEGIN;
            UPDATE prodotti SET scorte = scorte + 2;
            DELETE FROM clienti WHERE id = 7 AND NOT EXISTS (SELECT 1 FROM ordini WHERE cliente_id = 7);
            COMMIT;
            """
        // Esame.
        static let f2 = """
            SELECT t.id, COALESCE(s.nome, 'da assegnare'), julianday('2026-03-10') - julianday(t.apertura) AS giorni
            FROM ticket t LEFT JOIN tecnici s ON s.id = t.tecnico_id WHERE t.chiusura IS NULL ORDER BY t.id;
            """
        static let f3 = """
            SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte, ROUND(100.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*), 1)
            FROM ticket WHERE apertura >= '2026-02-01' AND apertura < '2026-03-01' GROUP BY area;
            """
        static let f3SenzaRound = """
            SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte,
                   CAST(1000.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*) + 0.5 AS INTEGER) / 10.0 AS pct
            FROM ticket WHERE apertura >= '2026-02-01' AND apertura < '2026-03-01' GROUP BY area;
            """
        static let f4 = """
            SELECT s.id, COUNT(DISTINCT t.id) AS n, COALESCE(SUM(i.minuti), 0)
            FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id
            GROUP BY s.id ORDER BY s.id;
            """
        static let f5SenzaCTE = """
            SELECT t.id, t.oggetto FROM ticket t
            WHERE t.chiusura IS NULL AND (SELECT COALESCE(SUM(i.minuti), 0) FROM interventi i WHERE i.ticket_id = t.id) >
                (SELECT AVG(m) FROM (SELECT COALESCE(SUM(i.minuti), 0) AS m FROM ticket a
                                     LEFT JOIN interventi i ON i.ticket_id = a.id WHERE a.chiusura IS NULL GROUP BY a.id));
            """
        static let f5 = """
            WITH v AS (SELECT t.id, t.oggetto, COALESCE(SUM(i.minuti), 0) AS m FROM ticket t
                       LEFT JOIN interventi i ON i.ticket_id = t.id WHERE t.chiusura IS NULL GROUP BY t.id, t.oggetto)
            SELECT oggetto, id FROM v WHERE m > (SELECT AVG(m) FROM v);
            """
        static let f6 = """
            BEGIN;
            UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE tecnico_id = 5;
            ROLLBACK;
            """
        static let t71 = "BEGIN; INSERT INTO lettori VALUES (92, 'Tea', 'Bari'); SELECT id, nome FROM lettori WHERE id = 92; ROLLBACK;"
        static let f6TuttaLaRiga = Materiali.soluzione("F6").sql.replacingOccurrences(of: "SELECT id,tecnico_id", with: "SELECT *")
        static let f6Commit = Materiali.soluzione("F6").sql.replacingOccurrences(of: "ROLLBACK", with: "COMMIT")
        static let f6Aperta = Materiali.soluzione("F6").sql.replacingOccurrences(of: "ROLLBACK;", with: "")
    }

    @Test("Con le soluzioni del corso ogni verifica vale 10 su 10", arguments: moduli)
    func moduloPieno(_ id: String) throws {
        let consegna = try Self.verifica(id, giuste: 4, [:])
        #expect(consegna.prova == id && consegna.quiz.count == 4 && consegna.punteggi.count == 2)
        #expect(consegna.esito.stato == .superata)
        #expect(consegna.esito.puntiVerificati == 10 && consegna.esito.puntiDichiarati == 0)
        #expect(consegna.ripasso(Materiali.corso.corso).isEmpty)
    }

    @Test("Con le soluzioni del corso l’esame vale 40 su 40")
    func esamePieno() throws {
        let consegna = try Self.esameFinale()
        let ids = consegna.punteggi.map(\.id)
        #expect(ids == ["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8"])
        #expect(consegna.prova == Revisore.esame)
        #expect(consegna.esito.stato == .superata && consegna.esito.puntiVerificati == 40)
        #expect(consegna.punteggio("F6")?.annullamentoEffettivo == true)
        #expect(consegna.frasi["F1"] == "Una riga è un ticket urgente ancora aperto.")
        #expect(consegna.ripasso(Materiali.corso.corso).isEmpty)
    }

    @Test("8 su 10 con una prova da 1 su 3: non superata")
    func ottoConUnaProvaScarsa() throws {
        let consegna = try Self.verifica("M1", giuste: 4, ["T1.1": Parziali.t11])
        #expect(consegna.punteggio("T1.1")?.totale == 1, "\(consegna.punteggio("T1.1")?.voci ?? [])")
        #expect(consegna.punteggio("T1.2")?.totale == 3)
        #expect(consegna.esito.totale == 8)
        #expect(consegna.esito.stato == .nonSuperata)
        let mancanti = consegna.esito.requisiti.filter { !$0.soddisfatto }
        #expect(mancanti.count == 1 && mancanti.first?.descrizione.contains("T1.1") == true)
    }

    @Test("8 su 10 con 2 su 3 e 3 su 3: superata")
    func ottoEsatti() throws {
        let consegna = try Self.verifica("M2", giuste: 3, ["T2.1": Parziali.t21])
        #expect(consegna.punteggio("T2.1")?.verificati == 2, "\(consegna.punteggio("T2.1")?.voci ?? [])")
        #expect(consegna.punteggio("T2.2")?.verificati == 3)
        #expect(consegna.esito.puntiVerificati == 8 && consegna.esito.puntiDichiarati == 0)
        #expect(consegna.esito.stato == .superata)
        // Una domanda in meno e la stessa verifica non passa.
        #expect(try Self.verifica("M2", giuste: 2, ["T2.1": Parziali.t21]).esito.stato == .nonSuperata)
    }

    @Test("32 su 40 con F4 e F6 a 3 su 5 e ROLLBACK effettivo: superato")
    func trentadueEsatti() throws {
        let consegna = try Self.esameFinale(["F2": Parziali.f2, "F3": Parziali.f3, "F4": Parziali.f4, "F6": Parziali.f6])
        let punti = consegna.punteggi.map(\.verificati)
        #expect(punti == [5, 3, 3, 3, 5, 3, 5, 5], "\(consegna.punteggi.map(\.voci))")
        #expect(consegna.punteggio("F6")?.annullamentoEffettivo == true)
        #expect(consegna.esito.puntiVerificati == 32 && consegna.esito.puntiDichiarati == 0)
        #expect(consegna.esito.stato == .superata)
    }

    @Test("Almeno 32 su 40 ma senza ROLLBACK in F6: non superato", arguments: [Parziali.f6Commit, Parziali.f6Aperta])
    func trentadueSenzaRollback(_ f6: String) throws {
        let consegna = try Self.esameFinale(["F2": Parziali.f2, "F5": Parziali.f5SenzaCTE, "F6": f6])
        let altri = consegna.punteggi.filter { $0.id != "F6" }.reduce(0) { $0 + $1.verificati }
        #expect(altri == 32, "\(consegna.punteggi.map(\.verificati))")
        #expect(consegna.esito.totale >= 32)
        #expect(consegna.punteggio("F6")?.annullamentoEffettivo == false)
        #expect(consegna.esito.stato == .nonSuperata)
        let rollback = consegna.esito.requisiti.first { $0.descrizione.contains("ROLLBACK") }
        #expect(rollback?.soddisfatto == false)

        // Nessuna voce di F6 si può aggiustare con l'autovalutazione.
        var ritoccata = consegna
        for voce in consegna.punteggio("F6")?.voci ?? [] {
            ritoccata = Self.revisore.autovaluta(ritoccata, prova: "F6", criterio: voce.criterio, soddisfatto: true)
        }
        #expect(ritoccata.punteggio("F6")?.annullamentoEffettivo == false)
        #expect(ritoccata.esito.stato == .nonSuperata)
    }

    /// Una colonna in più costa i punti del risultato, come nelle altre prove, ma non fa cadere la soglia.
    @Test("Una colonna in più nella lettura intermedia non fa perdere esame e verifica")
    func colonnaInPiuNellaLettura() throws {
        let esame = try Self.esameFinale(["F6": Parziali.f6TuttaLaRiga])
        #expect(esame.punteggio("F6")?.totale == 3 && esame.esito.totale == 38 && esame.esito.stato == .superata)
        let modulo = try Self.verifica("M7", giuste: 4, ["T7.1": Parziali.t71])
        #expect(modulo.punteggio("T7.1")?.totale == 2 && modulo.esito.totale == 9 && modulo.esito.stato == .superata)
    }

    @Test("ROLLBACK riconosciuto solo se annulla davvero una modifica", arguments: [
        ("BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;", true),
        ("BEGIN IMMEDIATE; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK TRANSACTION;", true),
        ("SELECT id, tecnico_id FROM ticket WHERE id = 9;", false),
        ("BEGIN; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;", false),
        ("BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; COMMIT; BEGIN; ROLLBACK;", false),
        ("UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; BEGIN; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;", false),
        ("-- BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9; ROLLBACK;\nSELECT id, tecnico_id FROM ticket WHERE id = 9;", false),
        ("UPDATE ticket SET tecnico_id = 5 WHERE id = 9; ROLLBACK;", false),
        ("", false),
    ] as [(String, Bool)])
    func annullamentoEffettivo(_ sql: String, _ atteso: Bool) throws {
        let esito = try Materiali.valuta("F6", sql)
        #expect(esito.annullamentoEffettivo == atteso)
        #expect((esito.giudizio == .corretta) == atteso)
    }

    // MARK: Punti separati

    struct CasoPunti: CustomTestStringConvertible, Sendable {
        let id: String, sql: String, punti: [Int], nota: String
        init(_ id: String, _ sql: String, _ punti: [Int], _ nota: String) {
            (self.id, self.sql, self.punti, self.nota) = (id, sql, punti, nota)
        }
        var testDescription: String { "\(id) \(punti) • \(nota)" }
    }

    /// Prove di modulo: tabelle e legami, logica, risultato completo su entrambe le serie.
    @Test("I tre punti di una prova di modulo sono indipendenti", arguments: [
        CasoPunti("T1.1", "SELECT id, titolo FROM libri WHERE anno >= 2020 ORDER BY anno DESC, id;", [1, 0, 0], "ordine sbagliato"),
        CasoPunti("T2.1", Parziali.t21, [1, 1, 0], "colonne scambiate"),
        CasoPunti("T2.2", "SELECT id, nome FROM clienti WHERE email = NULL AND citta IN ('Bari', 'Milano');", [1, 0, 0], "NULL confrontato con ="),
        CasoPunti("T4.2", "SELECT categoria, ROUND(100.0 * SUM(CASE WHEN scorte = 0 THEN 1 ELSE 0 END) / COUNT(*), 1) FROM prodotti GROUP BY categoria;", [1, 1, 0], "alias mancante"),
        CasoPunti("T5.1", "SELECT b.id, b.titolo, COUNT(p.id) AS n FROM libri b JOIN prestiti p ON p.libro_id = b.id AND p.reso IS NULL GROUP BY b.id, b.titolo;", [1, 0, 0], "libri senza prestiti persi"),
        CasoPunti("T5.1", "SELECT id, titolo, 0 AS n FROM libri;", [0, 0, 0], "prestiti mai consultati"),
        CasoPunti("T6.1", "SELECT id, oggetto FROM ticket WHERE chiusura IS NULL AND id NOT IN (SELECT ticket_id FROM interventi);", [1, 0, 1], "NOT IN al posto di NOT EXISTS"),
        CasoPunti("T7.1", Parziali.t71, [1, 1, 0], "una colonna in più nella lettura intermedia"),
        CasoPunti("T7.1", "BEGIN; INSERT INTO lettori VALUES (92, 'Tea', 'Bari'); SELECT id FROM lettori WHERE id = 92; ROLLBACK;", [1, 0, 0], "il nome non si vede"),
        CasoPunti("T7.2", Parziali.t72, [0, 0, 0], "WHERE dimenticato: modifica estranea"),
        CasoPunti("T8.1", "CREATE VIEW pagamenti AS SELECT o.id AS ordine_id, SUM(r.qta * r.unitario) AS cent FROM ordini o JOIN righe r ON r.ordine_id = o.id GROUP BY o.id;", [1, 0, 0], "stato non controllato"),
        CasoPunti("T1.1", "", [0, 0, 0], "risposta vuota"),
        CasoPunti("T1.1", "SELECT id, titolo FROM libro;", [0, 0, 0], "tabella inesistente"),
    ])
    func puntiModulo(_ caso: CasoPunti) throws {
        let trovato = Materiali.corso.corso.moduli.first { $0.prova.contains { $0.id == caso.id } }
        let modulo = try #require(trovato)
        let consegna = try Self.verifica(modulo.id, giuste: 4, [caso.id: caso.sql])
        let punteggio = try #require(consegna.punteggio(caso.id))
        let criteri = punteggio.voci.map(\.criterio)
        #expect(criteri == ["tabelle", "logica", "risultato"])
        let massimi = punteggio.voci.map(\.massimo)
        #expect(massimi == [1, 1, 1])
        let punti = punteggio.azzerata ? [0, 0, 0] : punteggio.voci.map(\.puntiVerificati)
        #expect(punti == caso.punti, "\(punteggio.voci.map { "\($0.titolo): \($0.motivo)" })")
        #expect(punteggio.totale == caso.punti.reduce(0, +))
        let mute = punteggio.voci.filter { $0.motivo.isEmpty }.map(\.titolo)
        #expect(mute.isEmpty, "Ogni voce della revisione deve dire il motivo: \(mute)")
    }

    @Test("Nelle verifiche il motivo del risultato dice a quale serie di dati si riferisce", arguments: [
        ("SELECT titolo, anno FROM libri;", "Dati iniziali: 8 righe non corrispondono alla consegna e ne mancano 6. "
            + "Seconda serie di dati: 9 righe non corrispondono alla consegna e ne mancano 7."),
        ("SELECT id, titolo FROM libri WHERE id IN (2, 3, 4, 5, 7, 8) ORDER BY anno, id;",
         "Seconda serie di dati: manca 1 riga richiesta dalla consegna."),
        // Ciò che vale per entrambe si dice una volta sola.
        ("SELECT id, titolo FROM libri WHERE anno >= 2020;", "Le righe sono giuste, ma non nell’ordine richiesto."),
        ("SELECT id, titolo FROM libri WHERE anno >= 2020 ORDER BY anno, id;", "Il risultato è completo: colonne, nomi e righe."),
        ("SELECT id, titolo FROM libro;", "La risposta si interrompe prima della fine."),
    ])
    func motivoDelRisultato(_ sql: String, _ motivo: String) throws {
        let punteggio = try #require(Self.verifica("M1", giuste: 4, ["T1.1": sql]).punteggio("T1.1"))
        #expect(punteggio.voci.last?.motivo == motivo)
    }

    /// Compiti d'esame: tabelle e collegamenti, condizioni, tecnica, risultato base, risultato variante.
    @Test("I cinque punti di un compito d’esame sono indipendenti", arguments: [
        CasoPunti("F1", "SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 ORDER BY apertura, id;", [1, 0, 0, 0, 0], "ticket chiusi compresi"),
        CasoPunti("F2", Parziali.f2, [1, 1, 1, 0, 0], "alias mancante"),
        CasoPunti("F2", "SELECT id, 'da assegnare' AS referente, julianday('2026-03-10') - julianday(apertura) AS giorni FROM ticket WHERE chiusura IS NULL ORDER BY id;", [0, 1, 0, 0, 0], "tecnici mai consultati"),
        CasoPunti("F3", Parziali.f3, [1, 1, 1, 0, 0], "alias mancante"),
        CasoPunti("F4", Parziali.f4, [1, 1, 1, 0, 0], "alias mancante"),
        CasoPunti("F4", "SELECT s.id, COUNT(t.id) AS n, COALESCE(SUM(i.minuti), 0) AS minuti FROM tecnici s LEFT JOIN ticket t ON t.tecnico_id = s.id LEFT JOIN interventi i ON i.ticket_id = t.id GROUP BY s.id ORDER BY s.id;", [1, 1, 0, 0, 0], "ticket contati una volta per intervento"),
        CasoPunti("F5", Parziali.f5SenzaCTE, [1, 1, 0, 1, 1], "CTE non usata"),
        CasoPunti("F5", Parziali.f5, [1, 1, 1, 0, 0], "colonne scambiate"),
        CasoPunti("F6", Parziali.f6, [1, 1, 0, 1, 0], "lettura che trova il ticket solo sui dati iniziali"),
        CasoPunti("F6", Parziali.f6TuttaLaRiga, [1, 1, 1, 0, 0], "colonne in più nella lettura intermedia"),
        CasoPunti("F7", "CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko')));", [1, 1, 0, 0, 0], "indice mancante"),
        CasoPunti("F7", "CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL); CREATE INDEX idx_controlli_ticket ON controlli(ticket_id);", [1, 0, 1, 0, 0], "CHECK mancante"),
        CasoPunti("F1", "", [0, 0, 0, 0, 0], "risposta vuota"),
    ])
    func puntiEsame(_ caso: CasoPunti) throws {
        let consegna = try Self.esameFinale([caso.id: caso.sql])
        let punteggio = try #require(consegna.punteggio(caso.id))
        let criteri = punteggio.voci.map(\.criterio)
        #expect(criteri == CriterioPunto.allCases.map(\.rawValue))
        let punti = punteggio.voci.map(\.puntiVerificati)
        #expect(punti == caso.punti, "\(punteggio.voci.map { "\($0.titolo): \($0.motivo)" })")
        #expect(punteggio.verificati == caso.punti.reduce(0, +))
        let mute = punteggio.voci.filter { $0.motivo.isEmpty }.map(\.titolo)
        #expect(mute.isEmpty, "Ogni voce della revisione deve dire il motivo: \(mute)")
    }

    static let conPunti = Materiali.corso.attivitaSQL.filter { $0.genere == .prova || $0.genere == .compito }.map(\.id)

    @Test("Ogni punto della soluzione ha un motivo leggibile", arguments: conPunti)
    func motiviCompleti(_ id: String) throws {
        let motivi = try Materiali.valuta(id, Materiali.soluzione(id).sql).punti.motivi
        #expect(Set(motivi.keys) == Set(CriterioPunto.allCases.map(\.rawValue)))
        for (criterio, motivo) in motivi {
            #expect(!motivo.isEmpty, "\(criterio)")
            // Una frase con l'elenco rimasto vuoto, come «Hai usato .», non spiega nulla.
            #expect(!motivo.contains(" ."), "\(criterio): \(motivo)")
        }
    }

    @Test("La spiegazione delle tabelle nomina solo quelle scritte nella soluzione", arguments: conPunti)
    func tabelleNominate(_ id: String) throws {
        func parole(_ testo: String) -> Set<String> {
            Set(testo.lowercased().split { !$0.isLetter && $0 != "_" }.map(String.init))
        }
        let sql = Materiali.soluzione(id).sql
        let motivi = try Materiali.valuta(id, sql).punti.motivi
        let database = Materiali.corso.attivitaSQL(id)?.database ?? ""
        let tabelle = Set(Materiali.corso.scenario(database)?.tabelle.map(\.nome) ?? [])
        #expect(!tabelle.isEmpty)
        // Una tabella letta solo dal motore, per controllare una chiave esterna, non è stata usata
        // da chi ha risposto.
        let nominate = parole(motivi[CriterioPunto.tabelleELegami.rawValue] ?? "").intersection(tabelle)
        let mai = nominate.subtracting(parole(sql)).sorted()
        #expect(mai.isEmpty, "\(mai) non compare nella risposta: \(sql)")
    }

    @Test("F6 senza UPDATE: la tabella giusta è già lì, tecnici non serve")
    func tabelleF6() throws {
        let sql = "BEGIN; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;"
        let punti = try Materiali.valuta("F6", sql).punti
        let motivo = punti.motivi[CriterioPunto.tabelleELegami.rawValue] ?? ""
        #expect(!motivo.contains("tecnici"), "\(motivo)")
    }

    // MARK: Risposte che non si eseguono

    @Test("Una risposta che non è SQL vale zero, come una risposta vuota", arguments: conPunti)
    func parolaACaso(_ id: String) throws {
        let compito = Materiali.corso.attivitaSQL(id)?.genere == .compito
        for risposta in ["", "boh"] {
            let esito = try Materiali.valuta(id, risposta)
            let punteggio = compito ? PunteggioProva.esame(esito, punti: 5) : PunteggioProva.modulo(esito, punti: 3)
            let voci = punteggio.voci.map { "\($0.titolo) \($0.puntiVerificati): \($0.motivo)" }
            #expect(punteggio.verificati == 0, "«\(risposta)» \(voci)")
            #expect(punteggio.inAttesa == 0, "«\(risposta)» \(voci)")
        }
    }

    @Test("31 punti e una parola a caso in F1: esame non superato")
    func trentunoEUnaParola() throws {
        // F3 e F5 perdono i due punti del risultato, gli altri compiti sono perfetti.
        let vuota = try Self.esameFinale(["F1": "", "F3": Parziali.f3, "F5": Parziali.f5])
        #expect(vuota.esito.totale == 31)
        #expect(vuota.esito.stato == .nonSuperata)
        let aCaso = try Self.esameFinale(["F1": "boh", "F3": Parziali.f3, "F5": Parziali.f5])
        #expect(aCaso.esito.totale == 31)
        #expect(aCaso.esito.stato == .nonSuperata)
    }

    @Test("Una modifica estranea azzera il compito anche se poi viene annullata o impedita", arguments: [
        ("F6", "BEGIN; UPDATE ticket SET tecnico_id = 5; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;"),
        ("F6", "BEGIN; UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL; DELETE FROM interventi WHERE id = 1; SELECT id, tecnico_id FROM ticket WHERE id = 9; ROLLBACK;"),
        ("F7", "CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko'))); CREATE INDEX idx_controlli_ticket ON controlli(ticket_id); CREATE TABLE appunti (testo TEXT);"),
        ("F7", "CREATE TABLE controlli (id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), esito TEXT NOT NULL CHECK (esito IN ('ok', 'ko'))); CREATE INDEX idx_controlli_ticket ON controlli(ticket_id); UPDATE ticket SET priorita = 1 WHERE id = 1;"),
        ("F1", "UPDATE ticket SET priorita = 1 WHERE id = 1; SELECT id, oggetto, apertura FROM ticket WHERE priorita = 1 AND chiusura IS NULL ORDER BY apertura, id;"),
    ] as [(String, String)])
    func estraneaAzzera(_ id: String, _ sql: String) throws {
        let consegna = try Self.esameFinale([id: sql])
        let punteggio = try #require(consegna.punteggio(id))
        #expect(punteggio.azzerata)
        #expect(punteggio.totale == 0 && punteggio.inAttesa == 0 && punteggio.massimo == 5)
        #expect(consegna.esito.totale == 35)
        #expect(consegna.esito.stato == (id == "F6" ? .nonSuperata : .superata))
    }

    // MARK: Autovalutazione

    @Test("Una voce non accertabile passa all’autovalutazione e resta fra i punti dichiarati")
    func autovalutazioneModulo() throws {
        let revisore = Self.revisore
        // Valori giusti ma arrotondati senza ROUND: il programma non può garantirlo per ogni dato.
        let consegna = try Self.verifica("M4", giuste: 2, ["T4.2": Parziali.t42])
        let sospesa = consegna.punteggio("T4.2")?.voci.first { $0.inAttesa }
        let voce = try #require(sospesa)
        #expect(voce.criterio == "logica" && !voce.motivo.isEmpty)
        #expect(consegna.esito.stato == .daCompletare)
        #expect(consegna.esito.puntiVerificati == 7 && consegna.esito.puntiInAttesa == 1)

        let dichiarata = revisore.autovaluta(consegna, prova: "T4.2", criterio: "logica", soddisfatto: true)
        #expect(dichiarata.esito.stato == .superataConAutovalutazione)
        #expect(dichiarata.esito.puntiVerificati == 7 && dichiarata.esito.puntiDichiarati == 1)
        #expect(dichiarata.esito.totale == 8 && dichiarata.esito.puntiInAttesa == 0)

        let negata = revisore.autovaluta(dichiarata, prova: "T4.2", criterio: "logica", soddisfatto: false)
        #expect(negata.esito.stato == .nonSuperata && negata.esito.totale == 7)
        let ritirata = revisore.autovaluta(negata, prova: "T4.2", criterio: "logica", soddisfatto: nil)
        #expect(ritirata == consegna)
    }

    @Test("L’autovalutazione completa l’esame solo con il ROLLBACK eseguito")
    func autovalutazioneEsame() throws {
        let revisore = Self.revisore
        let cambiati = ["F2": Parziali.f2, "F3": Parziali.f3SenzaRound, "F4": Parziali.f4, "F5": Parziali.f5]
        let consegna = try Self.esameFinale(cambiati.merging(["F6": Parziali.f6]) { $1 })
        #expect(consegna.esito.puntiVerificati == 31 && consegna.esito.puntiInAttesa == 1,
                "\(consegna.punteggi.map(\.verificati))")
        #expect(consegna.esito.stato == .daCompletare)
        let criterio = CriterioPunto.tecnica.rawValue
        let dichiarata = revisore.autovaluta(consegna, prova: "F3", criterio: criterio, soddisfatto: true)
        #expect(dichiarata.esito.totale == 32 && dichiarata.esito.puntiDichiarati == 1)
        #expect(dichiarata.esito.stato == .superataConAutovalutazione)

        // Stessa autovalutazione, ma F6 è stato confermato: niente superamento, nemmeno promesso.
        let confermato = try Self.esameFinale(["F3": Parziali.f3SenzaRound, "F6": Parziali.f6Commit])
        #expect(confermato.esito.puntiInAttesa == 1 && confermato.esito.stato == .nonSuperata)
        let forzato = revisore.autovaluta(confermato, prova: "F3", criterio: criterio, soddisfatto: true)
        #expect(forzato.esito.totale >= 32 && forzato.esito.stato == .nonSuperata)
    }

    @Test("Un esame superato conta più di uno con più punti a cui manca un requisito")
    func esameMigliore() throws {
        let bocciato = try Self.esameFinale(["F6": Parziali.f6Commit])
        let superato = try Self.esameFinale(["F2": Parziali.f2, "F4": Parziali.f4, "F5": Parziali.f5])
        #expect(!bocciato.esito.stato.raggiunta && superato.esito.stato.raggiunta)
        #expect(bocciato.esito.totale > superato.esito.totale)
        for ordine in [[bocciato, superato], [superato, bocciato]] {
            var progresso = ProgressoVerifica()
            progresso.consegne = ordine
            #expect(progresso.migliore?.id == superato.id)
        }
    }

    @Test("Le voci già decise dal programma non si possono cambiare")
    func vociDecise() throws {
        let consegna = try Self.verifica("M4", giuste: 2, ["T4.1": "SELECT area FROM ticket;", "T4.2": Parziali.t42])
        for punteggio in consegna.punteggi {
            for voce in punteggio.voci where voce.stato != .daRivedere {
                for scelta in [true, false, nil] as [Bool?] {
                    let dopo = Self.revisore.autovaluta(consegna, prova: punteggio.id, criterio: voce.criterio, soddisfatto: scelta)
                    #expect(dopo == consegna, "\(punteggio.id) \(voce.criterio)")
                }
            }
        }
        // Prove o voci che non esistono non cambiano nulla.
        #expect(Self.revisore.autovaluta(consegna, prova: "T1.1", criterio: "logica", soddisfatto: true) == consegna)
        #expect(Self.revisore.autovaluta(consegna, prova: "T4.2", criterio: "altro", soddisfatto: true) == consegna)
    }

    // MARK: Consegna, ripasso e soluzioni

    @Test("Una consegna vuota vale zero e propone tutto il ripasso")
    func consegnaVuota() throws {
        let modulo = try #require(Materiali.corso.corso.modulo("M3"))
        let consegna = try Self.revisore.correggi(modulo: modulo, quiz: [:], sql: [:])
        #expect(consegna.esito.totale == 0 && consegna.esito.puntiInAttesa == 0 && consegna.esito.stato == .nonSuperata)
        let giuste = consegna.quiz.filter(\.giusta)
        #expect(giuste.isEmpty && consegna.quiz.count == 4)
        var attese = Set(modulo.quiz.compactMap { Materiali.corso.chiavi.quiz[$0.id]?.ripasso })
        for prova in modulo.prova { attese.formUnion(prova.ripasso) }
        #expect(consegna.ripasso(Materiali.corso.corso) == attese.sorted())

        let esame = try Self.revisore.correggiEsame(sql: [:], frasi: [:])
        #expect(esame.esito.totale == 0 && esame.esito.stato == .nonSuperata)
        #expect(esame.punteggi.count == 8 && esame.punteggio("F6")?.annullamentoEffettivo == false)
    }

    @Test("Il ripasso riguarda solo ciò che ha perso punti")
    func ripassoMirato() throws {
        let corso = Materiali.corso.corso
        let consegna = try Self.verifica("M1", giuste: 3, ["T1.1": Parziali.t11])
        let primaSbagliata = consegna.quiz.first { !$0.giusta }
        let sbagliata = try #require(primaSbagliata)
        let attese = Set(corso.prova("T1.1")?.ripasso ?? []).union([sbagliata.ripasso])
        #expect(consegna.ripasso(corso) == attese.sorted())
        #expect(sbagliata.risposta != sbagliata.corretta && !sbagliata.spiegazione.isEmpty)
        // Un punto dichiarato chiude la voce: non resta ripasso.
        let m4 = try Self.verifica("M4", giuste: 4, ["T4.2": Parziali.t42])
        #expect(m4.ripasso(corso) == (corso.prova("T4.2")?.ripasso ?? []).sorted())
        let dichiarata = Self.revisore.autovaluta(m4, prova: "T4.2", criterio: "logica", soddisfatto: true)
        #expect(dichiarata.ripasso(corso).isEmpty)
    }

    @Test("La consegna conserva solo le risposte della prova e si rilegge con gli stessi punti")
    func consegnaSalvata() throws {
        let modulo = try #require(Materiali.corso.corso.modulo("M7"))
        var sql = Self.soluzioni(modulo.prova)
        sql["E01.1"] = "SELECT nome FROM prodotti;"
        let verifica = try Self.revisore.correggi(modulo: modulo, quiz: Self.quiz(modulo, giuste: 3), sql: sql)
        #expect(Set(verifica.risposte.keys) == Set(modulo.prova.map(\.id)))

        let esame = try Self.esameFinale(["F3": Parziali.f3SenzaRound])
        let dichiarato = Self.revisore.autovaluta(esame, prova: "F3", criterio: CriterioPunto.tecnica.rawValue, soddisfatto: true)
        for consegna in [verifica, esame, dichiarato] {
            let riletta = try JSONDecoder().decode(Consegna.self, from: JSONEncoder().encode(consegna))
            #expect(riletta.id == consegna.id && riletta.prova == consegna.prova && riletta.data == consegna.data)
            #expect(riletta.quiz == consegna.quiz && riletta.risposte == consegna.risposte && riletta.frasi == consegna.frasi)
            #expect(riletta.punteggi == consegna.punteggi && riletta.esito == consegna.esito)
            #expect(riletta.correzioni.count == consegna.correzioni.count)
            for (dopo, prima) in zip(riletta.correzioni, consegna.correzioni) {
                #expect(dopo.giudizio == prima.giudizio && dopo.riscontri == prima.riscontri && dopo.punti == prima.punti)
                #expect(dopo.annullamentoEffettivo == prima.annullamentoEffettivo)
                #expect(dopo.modificaEstranea == prima.modificaEstranea)
                // Fra 37.0 e 37 non c'è differenza per il corso; fra NULL, zero e testo vuoto sì.
                for (a, b) in zip(dopo.serie, prima.serie) {
                    #expect(a.lettura?.colonne == b.lettura?.colonne && a.controllo?.colonne == b.controllo?.colonne)
                    #expect(Confronto.stessaSequenza(a.lettura?.righe ?? [], b.lettura?.righe ?? []), "\(dopo.attivita)")
                    #expect(Confronto.stessaSequenza(a.controllo?.righe ?? [], b.controllo?.righe ?? []), "\(dopo.attivita)")
                }
            }
        }
    }

    @Test("Le soluzioni di prove ed esame si ottengono solo con la consegna")
    func soluzioniProtette() throws {
        let corso = Materiali.corso.corso
        let revisore = Self.revisore
        let prove = corso.moduli.flatMap(\.prova).map(\.id) + corso.esame.prove.map(\.id)
        #expect(prove.count == 24)
        for id in prove { #expect(revisore.soluzione(esercizio: id) == nil, "\(id)") }
        for id in ["X01", "Q01.1", "ESAME", "M1", "", "e01.1"] {
            #expect(revisore.soluzione(esercizio: id) == nil, "\(id)")
        }
        let esercizi = corso.lezioni.flatMap(\.esercizi).map(\.id)
        #expect(esercizi.count == 96)
        for id in esercizi {
            let soluzione = revisore.soluzione(esercizio: id)
            #expect(soluzione?.id == id && soluzione?.esiti.count == 2, "\(id)")
        }

        // La consegna di un modulo apre le sue prove e nient'altro.
        let m2 = try Self.verifica("M2", giuste: 0, ["T2.1": "", "T2.2": ""])
        for id in prove + ["E01.1", "X01"] {
            let visibile = revisore.soluzione(prova: id, dopo: m2) != nil
            #expect(visibile == ["T2.1", "T2.2"].contains(id), "\(id)")
        }
        let esame = try revisore.correggiEsame(sql: [:], frasi: [:])
        for id in prove {
            let visibile = revisore.soluzione(prova: id, dopo: esame) != nil
            #expect(visibile == id.hasPrefix("F"), "\(id)")
        }
    }
}
