import Foundation

/// La soluzione commentata di un'attività, con gli esiti sulle due serie.
public struct SoluzioneCommentata: Hashable, Sendable, Identifiable {
    public let id: String
    public let sql: String
    public let spiegazione: String
    public let controllo: String?
    /// Il comando da cui viene il riscontro quando il testo di `controllo` cambia con la versione di SQLite.
    public let controlloStabile: String?
    public let esiti: [Esito]

    public struct Esito: Hashable, Sendable, Identifiable {
        public let serie: SerieDati
        public let letture: [Tabella]
        public let riscontro: Tabella?
        public var id: String { serie.rawValue }
    }

    /// Il testo impaginato, più comodo da leggere di quello su una sola riga.
    public var sqlImpaginato: String { FormattatoreSQL.formatta(sql) }
}

/// La correzione di una domanda a risposta singola.
public struct EsitoQuiz: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let risposta: String?
    public let corretta: String
    public let testoCorretto: String
    public let spiegazione: String
    public let ripasso: String

    public var giusta: Bool { risposta == corretta }
}

/// Una verifica o un esame consegnati e corretti.
public struct Consegna: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let prova: String
    public let data: Date
    public let quiz: [EsitoQuiz]
    /// Il testo consegnato per ogni attività SQL.
    public let risposte: [String: String]
    /// Le frasi di spiegazione richieste dall'esame.
    public let frasi: [String: String]
    public let correzioni: [EsitoVerifica]
    public var punteggi: [PunteggioProva]
    public var esito: EsitoProva
    /// Quando l'utente ha aperto la revisione per la prima volta.
    public var rivista: Date?

    public func correzione(_ id: String) -> EsitoVerifica? { correzioni.first { $0.attivita == id } }
    public func punteggio(_ id: String) -> PunteggioProva? { punteggi.first { $0.id == id } }

    /// Le lezioni da ripassare, senza ripetizioni e nell'ordine del corso.
    public func ripasso(_ corso: Corso) -> [String] {
        var lezioni = Set(quiz.filter { !$0.giusta }.map(\.ripasso))
        for punteggio in punteggi where punteggio.totale < punteggio.massimo {
            lezioni.formUnion(corso.prova(punteggio.id)?.ripasso ?? [])
        }
        return lezioni.sorted()
    }
}

/// L'unica porta verso le chiavi di correzione.
///
/// Le viste chiedono qui la soluzione di un esercizio; quelle di verifiche ed esame si ottengono
/// solo presentando la consegna già corretta.
public struct Revisore: Sendable {
    private let materiale: MaterialeCorso
    private let correttore: Correttore
    public let regole: RegolePunteggio

    public init(_ materiale: MaterialeCorso, correttore: Correttore) {
        self.materiale = materiale
        self.correttore = correttore
        regole = RegolePunteggio(materiale.valutazione)
    }

    /// Il codice usato per l'esame al posto di un ID di modulo.
    public static let esame = "ESAME"

    /// La soluzione di un esercizio di pratica. Chi la chiede deve registrare la consultazione.
    public func soluzione(esercizio id: String) -> SoluzioneCommentata? {
        guard materiale.corso.esercizio(id) != nil else { return nil }
        return commentata(id)
    }

    /// La soluzione di una prova, disponibile solo dopo la consegna.
    public func soluzione(prova id: String, dopo consegna: Consegna) -> SoluzioneCommentata? {
        guard consegna.risposte[id] != nil || consegna.punteggio(id) != nil else { return nil }
        return commentata(id)
    }

    private func commentata(_ id: String) -> SoluzioneCommentata? {
        guard let soluzione = materiale.chiavi.soluzioni[id] else { return nil }
        let esiti = SerieDati.allCases.compactMap { serie in
            materiale.chiavi.atteso(id, serie: serie).map {
                SoluzioneCommentata.Esito(serie: serie, letture: $0.letture, riscontro: $0.riscontro)
            }
        }
        return SoluzioneCommentata(id: id, sql: soluzione.sql, spiegazione: soluzione.spiegazione,
                                   controllo: soluzione.controllo, controlloStabile: soluzione.atteso.controlloStabile, esiti: esiti)
    }

    /// Corregge una verifica di modulo.
    public func correggi(modulo: Modulo, quiz risposteQuiz: [String: String], sql risposte: [String: String],
                         data: Date = Date()) throws -> Consegna {
        let quiz = try modulo.quiz.map { domanda -> EsitoQuiz in
            guard let chiave = materiale.chiavi.quiz[domanda.id] else {
                throw ErroreMotore(messaggio: "Manca la chiave della domanda \(domanda.id).")
            }
            return EsitoQuiz(id: domanda.id, risposta: risposteQuiz[domanda.id], corretta: chiave.corretta,
                             testoCorretto: chiave.testo, spiegazione: chiave.spiegazione, ripasso: chiave.ripasso)
        }
        let correzioni = try modulo.prova.map { try correttore.valuta($0.id, risposta: risposte[$0.id] ?? "") }
        let punteggi = correzioni.map { PunteggioProva.modulo($0, punti: materiale.valutazione.modulo.puntiPerProva) }
        return Consegna(id: UUID(), prova: modulo.id, data: data, quiz: quiz,
                        risposte: solo(risposte, modulo.prova), frasi: [:], correzioni: correzioni, punteggi: punteggi,
                        esito: regole.modulo(quizCorretti: quiz.filter(\.giusta).count, prove: punteggi))
    }

    /// Corregge l'esame finale.
    public func correggiEsame(sql risposte: [String: String], frasi: [String: String],
                              data: Date = Date()) throws -> Consegna {
        let prove = materiale.corso.esame.prove
        let correzioni = try prove.map { try correttore.valuta($0.id, risposta: risposte[$0.id] ?? "") }
        let punteggi = correzioni.map { PunteggioProva.esame($0, punti: materiale.valutazione.esame.puntiPerCompito) }
        return Consegna(id: UUID(), prova: Self.esame, data: data, quiz: [], risposte: solo(risposte, prove),
                        frasi: frasi, correzioni: correzioni, punteggi: punteggi, esito: regole.esame(prove: punteggi))
    }

    private func solo(_ risposte: [String: String], _ prove: [Prova]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: prove.map { ($0.id, risposte[$0.id] ?? "") })
    }

    /// Registra una voce della griglia di autovalutazione e ricalcola l'esito.
    /// Le voci già stabilite dal programma non si possono cambiare.
    public func autovaluta(_ consegna: Consegna, prova: String, criterio: String, soddisfatto: Bool?) -> Consegna {
        var nuova = consegna
        guard let i = nuova.punteggi.firstIndex(where: { $0.id == prova }),
              let j = nuova.punteggi[i].voci.firstIndex(where: { $0.criterio == criterio }),
              nuova.punteggi[i].voci[j].stato == .daRivedere else { return consegna }
        nuova.punteggi[i].voci[j].autovalutazione = soddisfatto
        nuova.esito = consegna.prova == Self.esame
            ? regole.esame(prove: nuova.punteggi)
            : regole.modulo(quizCorretti: consegna.quiz.filter(\.giusta).count, prove: nuova.punteggi)
        return nuova
    }
}
