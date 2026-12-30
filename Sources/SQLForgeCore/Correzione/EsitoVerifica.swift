import Foundation

public enum StatoCriterio: String, Codable, Sendable {
    case soddisfatto
    case nonSoddisfatto
    /// Il programma non può stabilirlo con certezza: serve l'autovalutazione.
    case daRivedere
}

/// I singoli aspetti controllati in una risposta.
public enum Aspetto: String, Codable, Sendable, CaseIterable {
    case esecuzione
    case colonne
    case nomi
    case righeIniziali
    case righeVariante
    case ordinamento
    case tecnica
    case arrotondamento
    case dataConsegna
    case generalita
    case tabelle
    case legami
    case modificheIniziali
    case modificheVariante
    case effettiEstranei
    case letturaInterna
    case transazione
    case riscontro
    case struttura
    case indici
    case vincoli

    public var titolo: String {
        switch self {
        case .esecuzione: return "Esecuzione"
        case .colonne: return "Colonne"
        case .nomi: return "Nomi richiesti"
        case .righeIniziali: return "Risultato sui dati iniziali"
        case .righeVariante: return "Risultato sulla seconda serie"
        case .ordinamento: return "Ordinamento"
        case .tecnica: return "Tecnica richiesta"
        case .arrotondamento: return "Arrotondamento"
        case .dataConsegna: return "Data della consegna"
        case .generalita: return "Risposta generale"
        case .tabelle: return "Tabelle"
        case .legami: return "Legami fra tabelle"
        case .modificheIniziali: return "Modifiche sui dati iniziali"
        case .modificheVariante: return "Modifiche sulla seconda serie"
        case .effettiEstranei: return "Nessun effetto estraneo"
        case .letturaInterna: return "Lettura intermedia"
        case .transazione: return "Transazione"
        case .riscontro: return "Controllo finale"
        case .struttura: return "Oggetto creato"
        case .indici: return "Indice"
        case .vincoli: return "Vincoli"
        }
    }
}

/// L'esito di un controllo, con una spiegazione per chi studia.
public struct Riscontro: Codable, Hashable, Sendable, Identifiable {
    public let aspetto: Aspetto
    public let stato: StatoCriterio
    public let spiegazione: String

    public var id: String { aspetto.rawValue }

    public init(_ aspetto: Aspetto, _ stato: StatoCriterio, _ spiegazione: String) {
        self.aspetto = aspetto
        self.stato = stato
        self.spiegazione = spiegazione
    }
}

/// Che cosa ha prodotto la risposta su una delle due serie di dati.
public struct EsitoSerie: Codable, Hashable, Sendable {
    public let serie: SerieDati
    /// Il risultato confrontato con quello atteso.
    public let lettura: Tabella?
    /// Il controllo eseguito dal programma dopo la risposta, sulla stessa copia.
    public let controllo: Tabella?
    public let errore: ErroreSQL?
    public let corrisponde: Bool
}

/// La correzione completa di una risposta SQL.
public struct EsitoVerifica: Codable, Hashable, Sendable {
    public enum Giudizio: String, Codable, Sendable {
        case corretta
        case daRivedere
        case nonCorretta
    }

    public let attivita: String
    public let giudizio: Giudizio
    public let riscontri: [Riscontro]
    public let serie: [EsitoSerie]
    /// Consigli che non cambiano il giudizio.
    public let note: [String]
    /// La risposta ha cambiato qualcosa che la consegna non chiede.
    public let modificaEstranea: Bool
    /// Vero solo se il motore ha eseguito ROLLBACK su una transazione aperta che conteneva modifiche
    /// tentate. Assente quando la consegna non chiede di annullare.
    public let annullamentoEffettivo: Bool?
    /// Le prove raccolte per l'assegnazione dei punti.
    public let punti: ElementiPunteggio

    public func riscontro(_ aspetto: Aspetto) -> Riscontro? {
        riscontri.first { $0.aspetto == aspetto }
    }

    public func esito(_ serie: SerieDati) -> EsitoSerie? {
        self.serie.first { $0.serie == serie }
    }

    /// La prima serie su cui la risposta si è interrotta. Di solito l'errore è lo stesso su entrambe.
    public var interrotta: EsitoSerie? { serie.first { $0.errore != nil } }

    /// Una frase che riassume la correzione.
    public var sintesi: String {
        switch giudizio {
        case .corretta: return "Risposta corretta su entrambe le serie di dati."
        case .daRivedere:
            return riscontri.first { $0.stato == .daRivedere }?.spiegazione ?? "Serve una revisione."
        case .nonCorretta:
            return riscontri.first { $0.stato == .nonSoddisfatto }?.spiegazione ?? "La risposta non è corretta."
        }
    }
}

/// I fatti da cui si ricavano i punti di prove ed esame, già ridotti a tre stati.
public struct ElementiPunteggio: Codable, Hashable, Sendable {
    public var tabelleELegami: StatoCriterio
    /// Le righe scelte sono quelle giuste, a prescindere da nomi e disposizione delle colonne.
    public var condizioni: StatoCriterio
    public var tecnica: StatoCriterio
    public var risultatoIniziale: StatoCriterio
    public var risultatoVariante: StatoCriterio
    /// Motivo mostrato accanto a ciascun punto.
    public var motivi: [String: String]
}

extension String {
    /// Per continuare una frase dopo i due punti. Le parole tutte maiuscole restano come sono.
    var conInizialeMinuscola: String {
        dropFirst().first?.isUppercase == true ? self : prefix(1).lowercased() + dropFirst()
    }
}

extension [String] {
    /// «id», «id e nome», «id, nome e citta».
    var inParole: String { inParole(con: "e") }

    func inParole(con congiunzione: String) -> String {
        guard let ultimo = last, count > 1 else { return first ?? "" }
        return dropLast().joined(separator: ", ") + " \(congiunzione) " + ultimo
    }

    /// Ogni voce una volta sola, nell’ordine in cui compare.
    var senzaRipetizioni: [String] {
        var viste: Set<String> = []
        return filter { viste.insert($0).inserted }
    }
}
