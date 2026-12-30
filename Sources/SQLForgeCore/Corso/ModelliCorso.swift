import Foundation

// Modelli dei file in Corso_SQL/contenuti. I nomi e l'ordine dei campi ricalcano i JSON:
// il programma mostra i testi così come sono stati consegnati.

/// Un paragrafo con titolo: introduzione, metodo, glossario, diagnosi e criteri d'esame.
public struct Voce: Hashable, Sendable, Identifiable {
    public let titolo: String
    public let testo: String
    public var id: String { titolo }

    public init(titolo: String, testo: String) {
        self.titolo = titolo
        self.testo = testo
    }
}

extension Voce: Decodable {
    public init(from decoder: Decoder) throws {
        var elenco = try decoder.unkeyedContainer()
        titolo = try elenco.decode(String.self)
        testo = try elenco.decode(String.self)
        guard elenco.isAtEnd else {
            throw DecodingError.dataCorruptedError(
                in: elenco, debugDescription: "attesa una coppia titolo e testo")
        }
    }
}

public struct Fonte: Hashable, Sendable, Identifiable {
    public let nome: String
    public let indirizzo: URL
    public var id: String { nome }
}

/// Come si confronta il risultato di un'attività.
public enum Criterio: String, Codable, Sendable {
    case righeConDuplicati = "righe_con_duplicati"
    case sequenza
    case statoEPassaggi = "stato_e_passaggi"

    public var descrizione: String {
        switch self {
        case .righeConDuplicati:
            return "Contano le righe e le loro ripetizioni. L’ordine è libero."
        case .sequenza:
            return "Contano le righe e il loro ordine, compresi gli spareggi."
        case .statoEPassaggi:
            return "Contano i passaggi e ciò che resta nel database."
        }
    }
}

public struct Esercizio: Decodable, Hashable, Sendable, Identifiable {
    public let id: String
    public let database: String
    public let consegna: String
    public let criterio: Criterio
    public let suggerimento: String
}

/// Una prova SQL di fine modulo (T) o un compito dell'esame (F).
public struct Prova: Decodable, Hashable, Sendable, Identifiable {
    public let id: String
    public let database: String
    public let consegna: String
    public let criterio: Criterio
    public let ripasso: [String]
}

public struct Quiz: Decodable, Hashable, Sendable, Identifiable {
    public let id: String
    public let domanda: String
    public let opzioni: [String: String]

    public var lettere: [String] { opzioni.keys.sorted() }
}

public struct Esempio: Decodable, Hashable, Sendable, Identifiable {
    public let id: String
    public let database: String
    public let sql: String
    public let spiegazione: String
    public let controllo: String?
    public let atteso: EsitoAtteso
}

public struct Lezione: Decodable, Hashable, Sendable, Identifiable {
    public let id: String
    public let titolo: String
    public let prerequisito: String?
    public let teoria: [String]
    public let esempio: Esempio
    public let attenzione: String
    public let esercizi: [Esercizio]

    /// Numero mostrato all'utente: L01 diventa 1.
    public var numero: Int { Int(id.dropFirst()) ?? 0 }
}

public struct Modulo: Decodable, Hashable, Sendable, Identifiable {
    public let id: String
    public let titolo: String
    public let obiettivo: String
    public let lezioni: [Lezione]
    public let quiz: [Quiz]
    public let prova: [Prova]

    public var numero: Int { Int(id.dropFirst()) ?? 0 }
}

public struct Esame: Decodable, Hashable, Sendable {
    public let criteri: [Voce]
    public let prove: [Prova]
}

public struct Corso: Decodable, Hashable, Sendable {
    public let versione: String
    public let lingua: String
    public let dialetto: String
    public let dataRiferimento: String
    public let introduzione: [Voce]
    public let metodo: [Voce]
    public let moduli: [Modulo]
    public let esame: Esame
    public let glossario: [Voce]
    public let diagnosi: [Voce]
    /// Nell'ordine del file. Lo riempie `CaricatoreCorso`, perché un dizionario non lo conserva.
    public internal(set) var fonti: [Fonte] = []

    private enum CodingKeys: String, CodingKey {
        case versione, lingua, dialetto
        case dataRiferimento = "data_riferimento"
        case introduzione, metodo, moduli, esame, glossario, diagnosi
    }

    public var lezioni: [Lezione] { moduli.flatMap(\.lezioni) }

    public func lezione(_ id: String) -> Lezione? { lezioni.first { $0.id == id } }

    public func modulo(_ id: String) -> Modulo? { moduli.first { $0.id == id } }

    public func modulo(dellaLezione id: String) -> Modulo? {
        moduli.first { $0.lezioni.contains { $0.id == id } }
    }

    public func esercizio(_ id: String) -> Esercizio? {
        lezioni.lazy.flatMap(\.esercizi).first { $0.id == id }
    }

    public func prova(_ id: String) -> Prova? {
        esame.prove.first { $0.id == id } ?? moduli.lazy.flatMap(\.prova).first { $0.id == id }
    }

    public func quiz(_ id: String) -> Quiz? {
        moduli.lazy.flatMap(\.quiz).first { $0.id == id }
    }

    /// La lezione da ripassare per un esercizio E si ricava dal numero fra E e il punto.
    public func lezione(dellEsercizio id: String) -> Lezione? {
        lezioni.first { $0.esercizi.contains { $0.id == id } }
    }
}

// MARK: - Scenari

public struct TabellaScenario: Decodable, Hashable, Sendable, Identifiable {
    public let nome: String
    public let significato: String
    public let numero: Int
    public let campi: [String]
    public let anteprima: [[ValoreSQL]]
    public let definizione: String
    public var id: String { nome }

    func haCampo(_ nome: String) -> Bool { campi.contains { uguali($0, nome) } }
}

public struct Scenario: Decodable, Hashable, Sendable, Identifiable {
    public let database: String
    public let titolo: String
    public let scenario: String
    public let relazioni: [String]
    public let regola: String
    public let tabelle: [TabellaScenario]
    public var id: String { database }

    public func tabella(_ nome: String) -> TabellaScenario? {
        tabelle.first { $0.nome.caseInsensitiveCompare(nome) == .orderedSame }
    }

    /// I legami scritti nel file come «tabella.colonna → tabella.colonna».
    public var legami: [Legame] { relazioni.compactMap(Legame.init(relazione:)) }

    /// Le colonne con il nome delle cose, scritte subito dopo id: nome, titolo, oggetto. Due righe possono averlo uguale.
    var nomiDelleCose: Set<String> {
        Set(tabelle.map(\.campi).filter { $0.count > 1 && $0[0] == "id" && !$0[1].hasSuffix("_id") }.map { $0[1] })
    }
}

/// Una chiave esterna fra due tabelle.
public struct Legame: Hashable, Sendable {
    public let daTabella: String
    public let daColonna: String
    public let aTabella: String
    public let aColonna: String

    public init(daTabella: String, daColonna: String, aTabella: String, aColonna: String) {
        self.daTabella = daTabella
        self.daColonna = daColonna
        self.aTabella = aTabella
        self.aColonna = aColonna
    }

    init?(relazione: String) {
        let parti = relazione.components(separatedBy: "→")
            .map { $0.trimmingCharacters(in: .whitespaces).components(separatedBy: ".") }
        guard parti.count == 2, parti.allSatisfy({ $0.count == 2 }) else { return nil }
        self.init(daTabella: parti[0][0], daColonna: parti[0][1],
                  aTabella: parti[1][0], aColonna: parti[1][1])
    }

    public var descrizione: String { "\(daTabella).\(daColonna) = \(aTabella).\(aColonna)" }
}

// MARK: - Esiti attesi e chiavi

public struct Variazione: Codable, Hashable, Sendable {
    public var prima: [[ValoreSQL]]
    public var dopo: [[ValoreSQL]]

    public init(prima: [[ValoreSQL]], dopo: [[ValoreSQL]]) {
        self.prima = prima
        self.dopo = dopo
    }
}

public struct ProvaVincolo: Codable, Hashable, Sendable {
    public let sql: String
    public let accettato: Bool
}

/// L'esito di riferimento di un'attività su una delle due serie di dati.
public struct EsitoAtteso: Decodable, Hashable, Sendable {
    public let letture: [Tabella]
    public let variazioni: [String: Variazione]
    public let riscontro: Tabella?
    public let indici: [String: [String]]
    public let proveVincoli: [ProvaVincolo]
    public let controlloStabile: String?

    private enum CodingKeys: String, CodingKey {
        case letture, variazioni, riscontro, indici
        case proveVincoli = "prove_vincoli"
        case controlloStabile = "controllo_stabile"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        letture = try c.decode([Tabella].self, forKey: .letture)
        variazioni = try c.decodeIfPresent([String: Variazione].self, forKey: .variazioni) ?? [:]
        riscontro = try c.decodeIfPresent(Tabella.self, forKey: .riscontro)
        indici = try c.decodeIfPresent([String: [String]].self, forKey: .indici) ?? [:]
        proveVincoli = try c.decodeIfPresent([ProvaVincolo].self, forKey: .proveVincoli) ?? []
        controlloStabile = try c.decodeIfPresent(String.self, forKey: .controlloStabile)
    }
}

extension EsitoAtteso {
    /// Gli stessi esiti, anche se un file scrive 23 e l'altro 23.0.
    func equivale(a altro: EsitoAtteso) -> Bool {
        func uguali(_ a: Tabella, _ b: Tabella) -> Bool {
            a.colonne == b.colonne && Confronto.stessaSequenza(a.righe, b.righe)
        }
        let riscontri = [riscontro, altro.riscontro].compactMap { $0 }
        return letture.count == altro.letture.count && zip(letture, altro.letture).allSatisfy(uguali)
            && riscontri.count != 1 && riscontri.first.map { uguali($0, riscontri[1]) } != false
            && variazioni == altro.variazioni && indici == altro.indici
            && proveVincoli == altro.proveVincoli && controlloStabile == altro.controlloStabile
    }
}

/// Una voce di soluzioni.json con SQL: esempi X, esercizi E, prove T e compiti F.
public struct SoluzioneSQL: Decodable, Hashable, Sendable {
    public let id: String
    public let database: String
    public let sql: String
    public let spiegazione: String
    public let controllo: String?
    public let atteso: EsitoAtteso
}

/// La chiave di una domanda a risposta singola.
public struct ChiaveQuiz: Decodable, Hashable, Sendable {
    public let id: String
    public let corretta: String
    public let testo: String
    public let spiegazione: String
    public let ripasso: String
}

/// Le chiavi di correzione, tenute lontane dai contenuti mostrati durante le prove.
///
/// Le viste non le ricevono mai direttamente: passano da `Revisore`, che le concede solo
/// quando il percorso lo consente.
public struct ChiaviCorso: Sendable {
    let soluzioni: [String: SoluzioneSQL]
    let quiz: [String: ChiaveQuiz]
    let variante: [String: EsitoAtteso]

    func atteso(_ id: String, serie: SerieDati) -> EsitoAtteso? {
        serie == .iniziale ? soluzioni[id]?.atteso : variante[id]
    }
}

// MARK: - Valutazione

public struct Valutazione: Decodable, Hashable, Sendable {
    public struct PerLezione: Decodable, Hashable, Sendable {
        public let esercizi: Int
        public let autonomiMinimi: Int
        public let recupero: String
        private enum CodingKeys: String, CodingKey {
            case esercizi, recupero
            case autonomiMinimi = "autonomi_minimi"
        }
    }

    public struct PerModulo: Decodable, Hashable, Sendable {
        public let quiz: Int
        public let puntiPerQuiz: Int
        public let prove: Int
        public let puntiPerProva: Int
        public let minimoPerProva: Int
        public let soglia: Int
        public let massimo: Int
        public let criteri: String
        private enum CodingKeys: String, CodingKey {
            case quiz, prove, soglia, massimo, criteri
            case puntiPerQuiz = "punti_per_quiz"
            case puntiPerProva = "punti_per_prova"
            case minimoPerProva = "minimo_per_prova"
        }
    }

    public struct PerEsame: Decodable, Hashable, Sendable {
        public let compiti: Int
        public let puntiPerCompito: Int
        public let minimi: [String: Int]
        public let rollbackObbligatorio: String
        public let massimo: Int
        public let soglia: Int
        public let criteri: String
        private enum CodingKeys: String, CodingKey {
            case compiti, minimi, massimo, soglia, criteri
            case puntiPerCompito = "punti_per_compito"
            case rollbackObbligatorio = "rollback_obbligatorio"
        }
    }

    public let lezione: PerLezione
    public let modulo: PerModulo
    public let esame: PerEsame
    public let modificaEstranea: String
    public let ripasso: [String: String]
    public let controlliEsame: [String: String]

    private enum CodingKeys: String, CodingKey {
        case lezione, modulo, esame, ripasso
        case modificaEstranea = "modifica_estranea"
        case controlliEsame = "controlli_esame"
    }
}

/// Le due serie di dati su cui si verifica ogni risposta.
public enum SerieDati: String, Codable, Sendable, CaseIterable {
    case iniziale
    case variante

    public var titolo: String {
        switch self {
        case .iniziale: return "Dati iniziali"
        case .variante: return "Seconda serie di dati"
        }
    }
}
