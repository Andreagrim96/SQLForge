import AppKit
import Foundation
import PDFKit
@testable import SQLForgeCore
@testable import SQLForgeUI

let materiali = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Risorse/Corso_SQL", isDirectory: true)

/// Una cartella dei dati tutta per un test, cancellata alla fine.
final class CartellaProvvisoria {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("SQLForge-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    @MainActor func modello() -> ModelloApp { ModelloApp(materiali: materiali, dati: url) }
    var file: [String] { (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [] }

    /// Falso per simulare un disco su cui non si può scrivere.
    var scrivibile = true {
        didSet { try? FileManager.default.setAttributes([.posixPermissions: scrivibile ? 0o755 : 0o555], ofItemAtPath: url.path) }
    }
}

struct Scaduto: Error, CustomStringConvertible {
    let description: String
}

/// Conta solo il tempo in cui il thread principale era libero: le prove sulla stampa, che girano
/// insieme alle altre, lo occupano anche per qualche secondo di seguito.
@MainActor
func attendi(_ che: String, entro secondi: Double = 10, _ condizione: () -> Bool) async throws {
    var trascorsi = 0.0
    while !condizione() {
        guard trascorsi < secondi else { throw Scaduto(description: "Non è successo entro \(secondi) secondi: \(che)") }
        let prima = Date()
        try await Task.sleep(nanoseconds: 10_000_000)
        trascorsi += min(Date().timeIntervalSince(prima), 0.05)
    }
}

extension AreaLavoro {
    /// Esegue e aspetta la fine.
    func eseguiEAspetta(ricomincia: Bool = false) async throws {
        esegui(ricomincia: ricomincia)
        try await attendi("fine dell’esecuzione") { !self.inCorso }
    }

    var valori: [[String]] { ultimaLettura?.righe.map { $0.map(\.descrizione) } ?? [] }
}

/// Le pagine di un documento, come testo senza spazi: nel PDF le righe vanno a capo.
@MainActor
func pagine(_ documento: DocumentoStampa) throws -> [String] {
    let impaginatore = ImpaginatoreStampa(documento)
    guard let pdf = PDFDocument(data: impaginatore.pdf()) else { throw Scaduto(description: "PDF non leggibile") }
    return (0..<pdf.pageCount).map { indice in
        guard let pagina = pdf.page(at: indice) else { return "" }
        let foglio = pagina.bounds(for: .mediaBox)
        // Fuori testata e numero di pagina, che spezzerebbero i paragrafi.
        let corpo = CGRect(x: 0, y: 50, width: foglio.width, height: foglio.height - 100)
        return compatta(pagina.selection(for: corpo)?.string ?? "")
    }
}

/// PDFKit mette i trattini bassi in righe loro, quindi non si confrontano.
func compatta(_ testo: String) -> String {
    testo.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace && $0 != "_" }
}

extension [String] {
    func contiene(_ testo: String) -> Bool { joined().contains(compatta(testo)) }

    /// Vero se una stessa pagina contiene tutte le parole. Serve dove PDFKit, rileggendo il PDF,
    /// scambia l'ordine di due righe.
    func contieneParole(_ testo: String) -> Bool {
        let parole = testo.split(whereSeparator: \.isWhitespace).map { compatta(String($0)) }
        return contains { pagina in parole.allSatisfy(pagina.contains) }
    }
}
