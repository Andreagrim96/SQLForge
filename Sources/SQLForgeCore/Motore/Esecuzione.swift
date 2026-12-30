import Foundation

/// Limiti di una singola esecuzione.
public struct LimitiEsecuzione: Sendable {
    /// Tempo massimo per l'intero testo.
    public var secondi: Double
    /// Righe conservate per ogni lettura. Le altre vengono contate ma non tenute in memoria.
    public var righe: Int
    /// Memoria approssimativa per i valori conservati, in tutte le letture del testo.
    public var byte: Int
    /// Memoria che la query può chiedere mentre lavora, per esempio per ordinare.
    public var memoria: Int

    public init(secondi: Double = 10, righe: Int = 5_000, byte: Int = 32_000_000, memoria: Int = 1_000_000_000) {
        self.secondi = secondi
        self.righe = righe
        self.byte = byte
        self.memoria = memoria
    }

    public static let attivita = LimitiEsecuzione()
    public static let simulatore = LimitiEsecuzione(secondi: 60, righe: 20_000)
}

/// Un errore durante l'esecuzione del testo scritto dall'utente.
public struct ErroreSQL: Codable, Hashable, Sendable, Error {
    public enum Genere: String, Codable, Sendable {
        /// Errore segnalato da SQLite.
        case sqlite
        /// Comando fermato dalle regole di isolamento.
        case bloccato
        /// L'utente ha premuto «Interrompi».
        case interrotto
        /// La query ha superato il tempo massimo.
        case tempoScaduto
        /// La query ha chiesto troppa memoria.
        case memoriaEsaurita
    }

    public let genere: Genere
    public let codice: Int32
    /// Il messaggio originale di SQLite.
    public let messaggio: String
    /// Posizione nel testo dell'utente, in byte UTF-8, quando SQLite la indica.
    public let posizione: Int?
    /// Quale istruzione ha dato errore, contando da zero.
    public let istruzione: Int
    public let blocco: MotivoBlocco?
    /// La vista in cui si trova l'errore, quando il comando che la legge è scritto bene.
    public internal(set) var vista: VistaConErrore?

    /// L'errore riferito alla query della vista che lo contiene.
    var nellaVista: ErroreSQL? {
        vista.map {
            ErroreSQL(genere: .sqlite, codice: codice, messaggio: $0.messaggio, posizione: $0.posizione, istruzione: 0, blocco: nil)
        }
    }
}

/// Una vista che non si può leggere. SQLite la crea senza controllarla: l'errore arriva al comando che la usa.
public struct VistaConErrore: Codable, Hashable, Sendable {
    public let nome: String
    /// La query della vista, che comincia con SELECT o WITH.
    public let query: String
    public let messaggio: String
    /// Posizione nella query, in byte UTF-8.
    public let posizione: Int?
}

/// Che cosa è successo eseguendo un'istruzione.
public struct EsitoIstruzione: Codable, Hashable, Sendable {
    public let testo: String
    public let verbo: VerboSQL
    /// Presente quando l'istruzione restituisce colonne, anche con zero righe.
    public let tabella: Tabella?
    /// Righe inserite, modificate o eliminate.
    public let righeModificate: Int?
    public let transazionePrima: Bool
    public let transazioneDopo: Bool
    public let traccia: TracciaIstruzione
    public let durata: Double
    /// Che cosa conviene scrivere diversamente, anche se il comando funziona.
    public internal(set) var consigli: [String] = []

    /// I valori scritti fra virgolette doppie. Per SQL sarebbero nomi: SQLite li legge come testi solo
    /// perché una colonna con quel nome non c'è.
    var testiFraVirgolette: [String] {
        guard testo.contains("\"") else { return [] }
        return AnalisiSQL(testo).istruzioni.flatMap(\.nomiAlPostoDiValori)
            .filter { !traccia.colonneLette.map(\.colonna).contains($0.lowercased()) }
    }
}

/// Il risultato di «Esegui» sull'intero testo o sulla parte selezionata.
public struct EsitoEsecuzione: Codable, Hashable, Sendable {
    public var istruzioni: [EsitoIstruzione] = []
    public var errore: ErroreSQL?
    public var transazioneAperta = false
    public var durata: Double = 0

    public init() {}

    /// Le letture dell'utente, esclusi i piani di EXPLAIN.
    public var letture: [EsitoIstruzione] {
        istruzioni.filter { $0.tabella != nil && $0.verbo != .explain && $0.verbo != .pragma }
    }
}
