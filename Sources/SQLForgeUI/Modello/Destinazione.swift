import Foundation

/// Le schermate dell'app. Il codice testuale serve a riaprire l'ultima al prossimo avvio.
public enum Destinazione: Hashable, Sendable {
    case inizio
    case introduzione
    case lezioni
    case lezione(String)
    case verifiche
    case verifica(String)
    case esame
    case simulatore
    case appunti
    case schede
    case glossario
    case errori
    case fonti
    case stampa

    public var codice: String {
        switch self {
        case .inizio: return "inizio"
        case .introduzione: return "introduzione"
        case .lezioni: return "lezioni"
        case .lezione(let id): return "lezione/\(id)"
        case .verifiche: return "verifiche"
        case .verifica(let id): return "verifica/\(id)"
        case .esame: return "esame"
        case .simulatore: return "simulatore"
        case .appunti: return "appunti"
        case .schede: return "schede"
        case .glossario: return "glossario"
        case .errori: return "errori"
        case .fonti: return "fonti"
        case .stampa: return "stampa"
        }
    }

    public init?(codice: String) {
        let parti = codice.split(separator: "/", maxSplits: 1).map(String.init)
        switch (parti.first, parti.count > 1 ? parti[1] : nil) {
        case ("lezione", let id?): self = .lezione(id)
        case ("verifica", let id?): self = .verifica(id)
        default:
            let semplici: [Destinazione] = [
                .inizio, .introduzione, .lezioni, .verifiche, .esame, .simulatore, .appunti,
                .schede, .glossario, .errori, .fonti, .stampa,
            ]
            guard let trovata = semplici.first(where: { $0.codice == codice }) else { return nil }
            self = trovata
        }
    }

    /// La voce della barra laterale da evidenziare.
    var voceLaterale: Destinazione {
        switch self {
        case .lezione: return .lezioni
        case .verifica: return .verifiche
        default: return self
        }
    }

    var titolo: String {
        switch self {
        case .inizio: return "Inizio"
        case .introduzione: return "Introduzione"
        case .lezioni, .lezione: return "Lezioni"
        case .verifiche, .verifica: return "Verifiche"
        case .esame: return "Esame finale"
        case .simulatore: return "Simulatore SQL"
        case .appunti: return "Appunti"
        case .schede: return "Schede dei dati"
        case .glossario: return "Glossario"
        case .errori: return "Guida agli errori"
        case .fonti: return "Fonti"
        case .stampa: return "Stampa"
        }
    }

    var simbolo: String {
        switch self {
        case .inizio: return "house"
        case .introduzione: return "signpost.right"
        case .lezioni, .lezione: return "book"
        case .verifiche, .verifica: return "checklist"
        case .esame: return "graduationcap"
        case .simulatore: return "terminal"
        case .appunti: return "note.text"
        case .schede: return "tablecells"
        case .glossario: return "character.book.closed"
        case .errori: return "stethoscope"
        case .fonti: return "link"
        case .stampa: return "printer"
        }
    }
}
