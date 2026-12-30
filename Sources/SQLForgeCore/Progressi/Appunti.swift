import Foundation

/// Un appunto dell'utente. Il testo formattato è in RTF, che macOS sa leggere e stampare.
public struct Appunto: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var titolo: String
    /// La lezione a cui è collegato, se c'è.
    public var lezione: String?
    public let creato: Date
    public var modificato: Date
    public var rtf: Data
    /// Lo stesso contenuto senza formattazione, per la ricerca e l'anteprima.
    public var testo: String

    public init(titolo: String, lezione: String? = nil, data: Date = Date(), rtf: Data = Data(), testo: String = "") {
        id = UUID()
        self.titolo = titolo
        self.lezione = lezione
        creato = data
        modificato = data
        self.rtf = rtf
        self.testo = testo
    }

    public var vuoto: Bool { testo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public func contiene(_ ricerca: String) -> Bool { [titolo, testo].contengono(ricerca) }
}

extension [String] {
    /// Vero se ogni parola cercata compare in almeno uno dei testi. Maiuscole, accenti e forma
    /// dell'apostrofo non contano: il corso scrive ’, la tastiera '.
    public func contengono(_ ricerca: String) -> Bool {
        func semplice(_ testo: String) -> String { testo.replacingOccurrences(of: "’", with: "'") }
        let testi = map(semplice)
        return semplice(ricerca).split(whereSeparator: \.isWhitespace).allSatisfy { parola in
            testi.contains { $0.range(of: parola, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}

/// Conserva gli appunti in un file separato dai progressi: azzerare il percorso non li tocca.
public final class ArchivioAppunti: @unchecked Sendable {
    public let cartella: URL
    private let blocco = NSLock()

    public init(cartella: URL) { self.cartella = cartella }

    public var file: URL { cartella.appendingPathComponent("appunti.json") }

    /// - Returns: gli appunti e, se il file era illeggibile, dove è stato messo da parte.
    public func carica() -> (appunti: [Appunto], danneggiato: URL?) {
        blocco.lock()
        defer { blocco.unlock() }
        guard FileManager.default.fileExists(atPath: file.path) else { return ([], nil) }
        if let appunti = try? JSONDecoder().decode([Appunto].self, from: Data(contentsOf: file)) { return (appunti, nil) }
        let daParte = cartella.appendingPathComponent("appunti.danneggiato-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: file, to: daParte)
        return ([], daParte)
    }

    public func salva(_ appunti: [Appunto]) throws {
        blocco.lock()
        defer { blocco.unlock() }
        try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
        let codificatore = JSONEncoder()
        codificatore.outputFormatting = [.sortedKeys]
        try codificatore.encode(appunti).write(to: file, options: .atomic)
    }
}
