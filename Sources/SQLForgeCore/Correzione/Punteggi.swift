import Foundation

/// Un punto (o più) assegnato a una voce della griglia.
public struct VocePunteggio: Codable, Hashable, Sendable, Identifiable {
    public let criterio: String
    public let titolo: String
    public let massimo: Int
    public let stato: StatoCriterio
    public let motivo: String
    /// La scelta dell'utente nella griglia di autovalutazione, quando il programma non può decidere.
    public var autovalutazione: Bool?

    public var id: String { criterio }

    public var puntiVerificati: Int { stato == .soddisfatto ? massimo : 0 }
    public var puntiDichiarati: Int { stato == .daRivedere && autovalutazione == true ? massimo : 0 }
    public var inAttesa: Bool { stato == .daRivedere && autovalutazione == nil }
}

/// I punti di una prova di modulo o di un compito d'esame.
public struct PunteggioProva: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public var voci: [VocePunteggio]
    /// Una modifica estranea alla consegna azzera la singola prova.
    public let azzerata: Bool
    public let annullamentoEffettivo: Bool?

    public var massimo: Int { voci.reduce(0) { $0 + $1.massimo } }
    public var verificati: Int { azzerata ? 0 : voci.reduce(0) { $0 + $1.puntiVerificati } }
    public var dichiarati: Int { azzerata ? 0 : voci.reduce(0) { $0 + $1.puntiDichiarati } }
    public var totale: Int { verificati + dichiarati }
    public var inAttesa: Int { azzerata ? 0 : voci.filter(\.inAttesa).reduce(0) { $0 + $1.massimo } }

    /// Prova di modulo: un punto per tabelle e legami, uno per la logica, uno per il risultato
    /// completo su entrambe le serie.
    static func modulo(_ esito: EsitoVerifica, punti: Int) -> PunteggioProva {
        let p = esito.punti
        typealias Parte = (criterio: CriterioPunto, stato: StatoCriterio, dove: SerieDati?)
        func motivo(_ parti: [Parte]) -> String {
            let testi = parti.map { p.motivi[$0.criterio.rawValue] ?? "" }
            // Ciò che vale per tutte le parti si dice una volta sola.
            if Set(testi).count == 1 { return testi[0] }
            let stato = peggiore(parti.map(\.stato))
            return zip(parti, testi).filter { $0.0.stato == stato }
                .map { parte, testo in parte.dove.map { "\($0.titolo): \(testo.conInizialeMinuscola)" } ?? testo }
                .joined(separator: " ")
        }
        let risultati: [Parte] = [(.risultatoIniziale, p.risultatoIniziale, .iniziale), (.risultatoVariante, p.risultatoVariante, .variante)]
        let logica: [Parte] = [(.condizioni, p.condizioni, nil), (.tecnica, p.tecnica, nil)]
        // Il file assegna tre punti a tre voci di uguale peso.
        let peso = punti / 3
        return PunteggioProva(id: esito.attivita, voci: [
            VocePunteggio(criterio: "tabelle", titolo: "Tabelle e legami", massimo: peso,
                          stato: p.tabelleELegami, motivo: p.motivi[CriterioPunto.tabelleELegami.rawValue] ?? ""),
            VocePunteggio(criterio: "logica", titolo: "Logica della richiesta", massimo: peso,
                          stato: peggiore(logica.map(\.stato)), motivo: motivo(logica)),
            VocePunteggio(criterio: "risultato", titolo: "Risultato completo sulle due serie", massimo: peso,
                          stato: peggiore(risultati.map(\.stato)), motivo: motivo(risultati)),
        ], azzerata: esito.modificaEstranea, annullamentoEffettivo: esito.annullamentoEffettivo)
    }

    /// Compito d'esame: cinque voci valutate separatamente.
    static func esame(_ esito: EsitoVerifica, punti: Int) -> PunteggioProva {
        let p = esito.punti
        let peso = punti / 5
        let voci: [(CriterioPunto, String, StatoCriterio)] = [
            (.tabelleELegami, "Tabelle e collegamenti", p.tabelleELegami),
            (.condizioni, "Condizioni", p.condizioni),
            (.tecnica, "Tecnica richiesta", p.tecnica),
            (.risultatoIniziale, "Risultato sui dati iniziali", p.risultatoIniziale),
            (.risultatoVariante, "Risultato sulla seconda serie", p.risultatoVariante),
        ]
        return PunteggioProva(id: esito.attivita, voci: voci.map { criterio, titolo, stato in
            VocePunteggio(criterio: criterio.rawValue, titolo: titolo, massimo: peso, stato: stato,
                          motivo: p.motivi[criterio.rawValue] ?? "")
        }, azzerata: esito.modificaEstranea, annullamentoEffettivo: esito.annullamentoEffettivo)
    }
}

/// Un requisito per superare una verifica o l'esame.
public struct Requisito: Codable, Hashable, Sendable, Identifiable {
    public let descrizione: String
    public let soddisfatto: Bool
    public var id: String { descrizione }
}

/// L'esito complessivo di una verifica di modulo o dell'esame.
public struct EsitoProva: Codable, Hashable, Sendable {
    public enum Stato: String, Codable, Sendable {
        /// Tutti i requisiti sono raggiunti con i soli punti verificati dal programma.
        case superata
        /// I requisiti sono raggiunti contando anche i punti dichiarati nell'autovalutazione.
        case superataConAutovalutazione
        /// Mancano punti, ma alcune voci aspettano ancora l'autovalutazione.
        case daCompletare
        case nonSuperata

        public var raggiunta: Bool { self == .superata || self == .superataConAutovalutazione }
    }

    public let stato: Stato
    public let puntiVerificati: Int
    public let puntiDichiarati: Int
    public let puntiInAttesa: Int
    public let massimo: Int
    public let soglia: Int
    public let requisiti: [Requisito]

    public var totale: Int { puntiVerificati + puntiDichiarati }

    /// Quanti punti ha accertato il programma e quanti li ha dichiarati chi studia.
    public var origine: String {
        var testo = (puntiVerificati == 1 ? "1 punto verificato" : "\(puntiVerificati) punti verificati") + " dal programma"
        if puntiDichiarati > 0 {
            testo += ", \(puntiDichiarati) \(puntiDichiarati == 1 ? "dichiarato" : "dichiarati") nell’autovalutazione"
        }
        return testo + (puntiInAttesa > 0 ? ". \(puntiInAttesa) in attesa della tua autovalutazione." : ".")
    }
}

/// Applica le regole di valutazione.json. Ogni soglia viene dal file.
public struct RegolePunteggio: Sendable {
    let valutazione: Valutazione

    public init(_ valutazione: Valutazione) { self.valutazione = valutazione }

    /// Verifica di modulo: soglia sul totale e minimo in ciascuna delle due prove.
    public func modulo(quizCorretti: Int, prove: [PunteggioProva]) -> EsitoProva {
        let r = valutazione.modulo
        let puntiQuiz = quizCorretti * r.puntiPerQuiz
        func requisiti(_ punti: (PunteggioProva) -> Int) -> [Requisito] {
            let totale = puntiQuiz + prove.reduce(0) { $0 + punti($1) }
            return [Requisito(descrizione: "Almeno \(r.soglia) punti su \(r.massimo)", soddisfatto: totale >= r.soglia)]
                + prove.map { prova in
                    Requisito(descrizione: "Almeno \(r.minimoPerProva) su \(r.puntiPerProva) in \(prova.id)",
                              soddisfatto: punti(prova) >= r.minimoPerProva)
                }
        }
        return esito(prove, base: puntiQuiz, massimo: r.massimo, soglia: r.soglia,
                     completa: prove.count == r.prove, requisiti: requisiti)
    }

    /// Esame: soglia sul totale, minimi nei compiti indicati e annullamento effettivo.
    public func esame(prove: [PunteggioProva]) -> EsitoProva {
        let r = valutazione.esame
        let annullato = prove.first { $0.id == r.rollbackObbligatorio }?.annullamentoEffettivo == true
        func requisiti(_ punti: (PunteggioProva) -> Int) -> [Requisito] {
            let totale = prove.reduce(0) { $0 + punti($1) }
            return [Requisito(descrizione: "Almeno \(r.soglia) punti su \(r.massimo)", soddisfatto: totale >= r.soglia)]
                + r.minimi.sorted { $0.key < $1.key }.map { id, minimo in
                    Requisito(descrizione: "Almeno \(minimo) su \(r.puntiPerCompito) in \(id)",
                              soddisfatto: (prove.first { $0.id == id }.map(punti) ?? 0) >= minimo)
                }
                // Lo accerta solo il motore: nessuna autovalutazione può sostituirlo.
                + [Requisito(descrizione: "ROLLBACK eseguito davvero in \(r.rollbackObbligatorio)", soddisfatto: annullato)]
        }
        return esito(prove, base: 0, massimo: r.massimo, soglia: r.soglia,
                     completa: prove.count == r.compiti, requisiti: requisiti)
    }

    private func esito(_ prove: [PunteggioProva], base: Int, massimo: Int, soglia: Int, completa: Bool,
                       requisiti: ((PunteggioProva) -> Int) -> [Requisito]) -> EsitoProva {
        let conVerificati = requisiti(\.verificati)
        let conDichiarati = requisiti(\.totale)
        let possibili = requisiti { $0.totale + $0.inAttesa }
        let stato: EsitoProva.Stato
        if !completa {
            stato = .nonSuperata
        } else if conVerificati.allSatisfy(\.soddisfatto) {
            stato = .superata
        } else if conDichiarati.allSatisfy(\.soddisfatto) {
            stato = .superataConAutovalutazione
        } else if possibili.allSatisfy(\.soddisfatto) {
            stato = .daCompletare
        } else {
            stato = .nonSuperata
        }
        return EsitoProva(
            stato: stato,
            puntiVerificati: base + prove.reduce(0) { $0 + $1.verificati },
            puntiDichiarati: prove.reduce(0) { $0 + $1.dichiarati },
            puntiInAttesa: prove.reduce(0) { $0 + $1.inAttesa },
            massimo: massimo, soglia: soglia, requisiti: conDichiarati)
    }
}
