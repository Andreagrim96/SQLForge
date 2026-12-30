import Foundation

/// Salva i progressi in un file JSON, separato dagli archivi di esercitazione.
///
/// Il nome del file contiene la versione del corso: reinstallare la stessa versione ritrova
/// progressi e tentativi, senza duplicare nulla.
public final class ArchivioProgressi: @unchecked Sendable {
    public enum Provenienza: Equatable, Sendable {
        case nuovo
        case ripreso
        /// Il file era illeggibile: è stato messo da parte e si riparte dalla copia precedente.
        case recuperato(danneggiato: URL)
        /// Il file era illeggibile e non c'era una copia valida.
        case ricominciato(danneggiato: URL)
        /// Il file viene da una versione dell'app più recente di questa: è stato messo da parte intatto.
        case piuRecente(conservato: URL)
    }

    public let cartella: URL
    private let versione: String
    private let blocco = NSLock()

    public init(cartella: URL, versione: String) {
        self.cartella = cartella
        self.versione = versione
    }

    /// La cartella standard dell'app per l'utente corrente.
    public static func cartellaPredefinita() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("SQLForge", isDirectory: true)
    }

    private var nomeSicuro: String {
        versione.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? String($0) : "_" }.joined()
    }

    public var file: URL { cartella.appendingPathComponent("progressi-\(nomeSicuro).json") }
    var precedente: URL { cartella.appendingPathComponent("progressi-\(nomeSicuro).precedente.json") }

    public func carica() -> (Progressi, Provenienza) {
        blocco.lock()
        defer { blocco.unlock() }
        let gestore = FileManager.default
        guard gestore.fileExists(atPath: file.path) else {
            // Un'interruzione durante la sostituzione può lasciare solo la copia precedente.
            if let progressi = try? leggi(precedente) { return (progressi, .ripreso) }
            return (Progressi(versioneCorso: versione), .nuovo)
        }
        let letti = Result { try leggi(file) }
        if case .success(let progressi) = letti {
            // La copia dell'ultima sessione riuscita protegge da un file rovinato.
            try? gestore.removeItem(at: precedente)
            try? gestore.copyItem(at: file, to: precedente)
            return (progressi, .ripreso)
        }
        var piuRecente = false
        if case .failure(let errore) = letti { piuRecente = errore is FormatoPiuRecente }
        let daParte = cartella.appendingPathComponent(
            "progressi-\(nomeSicuro).\(piuRecente ? "piu-recente" : "danneggiato")-\(Int(Date().timeIntervalSince1970)).json")
        try? gestore.moveItem(at: file, to: daParte)
        if piuRecente {
            return ((try? leggi(precedente)) ?? Progressi(versioneCorso: versione), .piuRecente(conservato: daParte))
        }
        if let progressi = try? leggi(precedente) { return (progressi, .recuperato(danneggiato: daParte)) }
        return (Progressi(versioneCorso: versione), .ricominciato(danneggiato: daParte))
    }

    public func salva(_ progressi: Progressi) throws {
        blocco.lock()
        defer { blocco.unlock() }
        try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
        try Self.codifica(progressi).write(to: file, options: .atomic)
    }

    /// Scrive una copia dei progressi dove sceglie l'utente.
    public func esporta(_ progressi: Progressi, in destinazione: URL) throws {
        try Self.codifica(progressi).write(to: destinazione, options: .atomic)
    }

    /// Legge una copia esportata. Rifiuta i file di un'altra versione del corso.
    public func importa(da origine: URL) throws -> Progressi {
        do {
            return try leggi(origine)
        } catch let errore as ErroreMotore {
            throw errore
        } catch is FormatoPiuRecente {
            throw ErroreMotore(messaggio: "Questi progressi sono stati salvati da una versione più recente di SQLForge. "
                               + "Aggiorna l’app e riprova.")
        } catch {
            throw ErroreMotore(messaggio: "Il file scelto non contiene progressi di SQLForge.")
        }
    }

    private struct FormatoPiuRecente: Error {}
    private struct SoloFormato: Decodable { let formato: Int }

    private func leggi(_ file: URL) throws -> Progressi {
        let dati = try Data(contentsOf: file)
        // Un formato futuro può avere campi diversi: si guarda il numero prima di leggere il resto.
        if let formato = try? JSONDecoder().decode(SoloFormato.self, from: dati).formato,
           formato > Progressi.formatoAttuale { throw FormatoPiuRecente() }
        let progressi = try JSONDecoder().decode(Progressi.self, from: dati)
        guard progressi.esercizi.values.allSatisfy({ !$0.cicli.isEmpty }) else {
            throw ErroreMotore(messaggio: "Il file dei progressi è incompleto.")
        }
        guard progressi.versioneCorso == versione else {
            throw ErroreMotore(messaggio: "I progressi appartengono alla versione \(progressi.versioneCorso) del corso.")
        }
        return progressi
    }

    private static func codifica(_ progressi: Progressi) throws -> Data {
        // Le date restano numeri, con le frazioni di secondo: servono a sapere qual è l'ultima lezione aperta.
        let codificatore = JSONEncoder()
        codificatore.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try codificatore.encode(progressi)
    }
}
