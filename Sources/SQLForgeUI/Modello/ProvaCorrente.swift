import SQLForgeCore
import SwiftUI

/// Una verifica di modulo o l'esame, visti allo stesso modo dalle schermate.
///
/// Durante lo svolgimento contiene solo domande e consegne: le chiavi arrivano con la consegna.
struct ProvaCorrente: Identifiable {
    enum Genere { case modulo(Modulo), esame }

    let genere: Genere
    let corso: ModelloApp.Corso

    init(_ modulo: Modulo, _ corso: ModelloApp.Corso) {
        genere = .modulo(modulo)
        self.corso = corso
    }

    init(esame corso: ModelloApp.Corso) {
        genere = .esame
        self.corso = corso
    }

    var id: String {
        if case .modulo(let modulo) = genere { return modulo.id }
        return Revisore.esame
    }

    var titolo: String {
        if case .modulo(let modulo) = genere { return modulo.titolo }
        return "Esame finale"
    }

    var sovratitolo: String {
        if case .modulo(let modulo) = genere { return "Verifica del modulo \(modulo.numero)" }
        return "SQL da zero"
    }

    var nomeCorto: String { eEsame ? "esame" : "verifica" }
    var eEsame: Bool { id == Revisore.esame }

    var quiz: [Quiz] {
        if case .modulo(let modulo) = genere { return modulo.quiz }
        return []
    }

    var prove: [Prova] {
        if case .modulo(let modulo) = genere { return modulo.prova }
        return corso.contenuti.esame.prove
    }

    var durata: String { eEsame ? "90 minuti, indicativi" : "25–35 minuti, indicativi" }

    /// Le regole in parole, con i numeri di valutazione.json. Quelle dell'esame sono già nel testo del corso.
    var regole: [String] {
        guard !eEsame else { return [] }
        let r = corso.regole.modulo
        return [
            "\(r.quiz) domande a risposta singola da \(r.puntiPerQuiz) punto e \(r.prove) prove SQL da \(r.puntiPerProva) punti.",
            "Si supera con almeno \(r.soglia) punti su \(r.massimo) e almeno \(r.minimoPerProva) su \(r.puntiPerProva) in ciascuna prova.",
            "Una modifica che la consegna non chiede vale zero punti per quella prova.",
        ]
    }

    func correggi(_ foglio: FoglioProva) throws -> Consegna {
        switch genere {
        case .modulo(let modulo): return try corso.revisore.correggi(modulo: modulo, quiz: foglio.quiz, sql: foglio.sql)
        case .esame: return try corso.revisore.correggiEsame(sql: foglio.sql, frasi: foglio.frasi)
        }
    }
}
