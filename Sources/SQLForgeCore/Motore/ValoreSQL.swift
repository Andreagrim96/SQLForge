import Foundation

/// Un valore letto da SQLite oppure dai file del corso.
///
/// `null` nei file JSON corrisponde a `NULL` di SQL ed è diverso dal testo `"NULL"`,
/// dal testo vuoto e dallo zero.
public enum ValoreSQL: Hashable, Sendable {
    case nullo
    case intero(Int64)
    case reale(Double)
    case testo(String)
    case binario(Data)

    /// Scarto ammesso fra due valori decimali.
    public static let tolleranza = 0.000001

    public var eNullo: Bool {
        if case .nullo = self { return true }
        return false
    }

    public var eNumero: Bool {
        switch self {
        case .intero, .reale: return true
        default: return false
        }
    }

    var comeDouble: Double? {
        switch self {
        case .intero(let n): return Double(n)
        case .reale(let d): return d
        default: return nil
        }
    }

    /// Uguaglianza prevista dal corso: esatta per testi, date e interi, con uno scarto
    /// massimo di 0,000001 quando almeno uno dei due valori è decimale.
    public func equivale(a altro: ValoreSQL) -> Bool {
        switch (self, altro) {
        case (.nullo, .nullo): return true
        case (.intero(let a), .intero(let b)): return a == b
        case (.testo(let a), .testo(let b)):
            // Confronto byte per byte: Swift considera uguali anche forme Unicode diverse.
            return a.utf8.elementsEqual(b.utf8)
        case (.binario(let a), .binario(let b)): return a == b
        default:
            guard let a = comeDouble, let b = altro.comeDouble else { return false }
            return abs(a - b) <= Self.tolleranza
        }
    }

    /// Testo mostrato nelle tabelle dei risultati.
    public var descrizione: String {
        switch self {
        case .nullo: return "NULL"
        case .intero(let n): return String(n)
        case .reale(let d): return Self.descrivi(d)
        case .testo(let t): return t
        case .binario(let dati): return "dati binari (\(dati.count) byte)"
        }
    }

    static func descrivi(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d < 0 ? "-Inf" : "Inf" }
        // Stessa resa di SQLite: quindici cifre significative, sempre con la parte decimale.
        var testo = String(format: "%.15g", locale: Locale(identifier: "en_US_POSIX"), d)
        if !testo.contains(where: { $0 == "." || $0 == "e" || $0 == "E" }) { testo += ".0" }
        return testo
    }

    /// Chiave per ordinare e raggruppare in modo stabile.
    var chiaveOrdinamento: String {
        switch self {
        case .nullo: return "0"
        case .intero(let n): return "1" + String(format: "%030.6f", Double(n))
        case .reale(let d): return "1" + String(format: "%030.6f", d)
        case .testo(let t): return "2" + t
        case .binario(let d): return "3" + d.base64EncodedString()
        }
    }
}

extension ValoreSQL: Codable {
    private enum Chiave: String, CodingKey { case binario, reale }

    public init(from decoder: Decoder) throws {
        if let oggetto = try? decoder.container(keyedBy: Chiave.self) {
            if let dati = try oggetto.decodeIfPresent(Data.self, forKey: .binario) {
                self = .binario(dati)
            } else {
                self = .reale(try oggetto.decode(Double.self, forKey: .reale))
            }
            return
        }
        let singolo = try decoder.singleValueContainer()
        if singolo.decodeNil() {
            self = .nullo
        } else if let n = try? singolo.decode(Int64.self) {
            self = .intero(n)
        } else if let d = try? singolo.decode(Double.self) {
            self = .reale(d)
        } else {
            self = .testo(try singolo.decode(String.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .binario(let dati):
            var oggetto = encoder.container(keyedBy: Chiave.self)
            try oggetto.encode(dati, forKey: .binario)
        case .nullo:
            var singolo = encoder.singleValueContainer()
            try singolo.encodeNil()
        case .intero(let n):
            var singolo = encoder.singleValueContainer()
            try singolo.encode(n)
        case .reale(let d) where d.isFinite && d == d.rounded():
            // Scritto da solo, 60.0 diventerebbe 60 e si rileggerebbe come intero.
            var oggetto = encoder.container(keyedBy: Chiave.self)
            try oggetto.encode(d, forKey: .reale)
        case .reale(let d):
            var singolo = encoder.singleValueContainer()
            // JSON non prevede infinito e NaN.
            if d.isFinite { try singolo.encode(d) } else { try singolo.encode(Self.descrivi(d)) }
        case .testo(let t):
            var singolo = encoder.singleValueContainer()
            try singolo.encode(t)
        }
    }
}

/// Il risultato di una lettura: intestazioni e righe nell'ordine restituito dal motore.
public struct Tabella: Codable, Hashable, Sendable {
    public var colonne: [String]
    public var righe: [[ValoreSQL]]
    /// Righe prodotte dalla query, anche se in memoria ne sono state conservate di meno.
    public var righeTotali: Int

    public init(colonne: [String], righe: [[ValoreSQL]], righeTotali: Int? = nil) {
        self.colonne = colonne
        self.righe = righe
        self.righeTotali = righeTotali ?? righe.count
    }

    public var troncata: Bool { righeTotali > righe.count }

    private enum Chiavi: String, CodingKey { case colonne, righe, righeTotali }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Chiavi.self)
        colonne = try c.decode([String].self, forKey: .colonne)
        righe = try c.decode([[ValoreSQL]].self, forKey: .righe)
        righeTotali = try c.decodeIfPresent(Int.self, forKey: .righeTotali) ?? righe.count
    }
}
