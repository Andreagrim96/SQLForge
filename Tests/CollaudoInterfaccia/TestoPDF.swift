import AppKit
import PDFKit

/// Il PDF mostrato in anteprima: il testo si confronta con i file del corso, le pagine si fotografano.
struct TestoPDF {
    private let documento: PDFDocument
    private let pagine: [String]
    /// La prima pagina occupa quasi tutta la larghezza e comincia in cima al visore.
    let inVista: Bool
    /// La parte visibile della prima pagina, in coordinate della sua finestra.
    let riquadro: NSRect

    @MainActor
    init?(in radice: NSView) {
        func cerca(_ vista: NSView) -> PDFView? {
            (vista as? PDFView) ?? vista.subviews.lazy.compactMap(cerca).first
        }
        guard let visore = cerca(radice), let documento = visore.document, let prima = documento.page(at: 0) else { return nil }
        self.documento = documento
        let foglio = visore.convert(prima.bounds(for: .mediaBox), from: prima)
        inVista = foglio.width > visore.bounds.width * 0.8 && foglio.width <= visore.bounds.width
            && abs(foglio.maxY - visore.bounds.maxY) < 12
        riquadro = visore.convert(foglio.intersection(visore.bounds), to: nil)
        // Testata e numero di pagina spezzerebbero i paragrafi che continuano nella pagina dopo.
        pagine = (0..<documento.pageCount).compactMap { documento.page(at: $0) }.map { pagina in
            let foglio = pagina.bounds(for: .mediaBox)
            let corpo = CGRect(x: 0, y: 50, width: foglio.width, height: foglio.height - 50 - 50)
            return Self.compatta(pagina.selection(for: corpo)?.string ?? "")
        }
    }

    /// Vicino a un trattino basso PDFKit può mescolare due righe: lì basta che una stessa pagina contenga tutte le parole.
    func contains(_ parte: String) -> Bool {
        if pagine.joined().contains(Self.compatta(parte)) { return true }
        guard parte.contains("_") else { return false }
        let parole = parte.split { $0.isWhitespace || $0 == "_" }.map { Self.compatta(String($0)) }
        return pagine.contains { pagina in parole.allSatisfy(pagina.contains) }
    }

    /// Nel PDF le righe vanno a capo, e chi legge le pagine sposta i trattini bassi in righe loro.
    private static func compatta(_ testo: String) -> String {
        testo.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace && $0 != "_" }
    }

    /// Le pagine indicate, affiancate in una sola immagine.
    func tavola(_ pagine: Range<Int>) -> Data? {
        let fogli = pagine.compactMap { documento.page(at: $0) }
        guard let primo = fogli.first?.bounds(for: .mediaBox) else { return nil }
        let scala = 1.6, margine = 12.0
        let passo = primo.width * scala + margine
        guard let immagine = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(passo * Double(fogli.count) + margine), pixelsHigh: Int(primo.height * scala + 2 * margine),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), let contesto = NSGraphicsContext(bitmapImageRep: immagine)?.cgContext else { return nil }
        contesto.setFillColor(gray: 0.6, alpha: 1)
        contesto.fill(CGRect(x: 0, y: 0, width: immagine.pixelsWide, height: immagine.pixelsHigh))
        for (indice, pagina) in fogli.enumerated() {
            contesto.saveGState()
            contesto.translateBy(x: margine + passo * Double(indice), y: margine)
            contesto.scaleBy(x: scala, y: scala)
            contesto.setFillColor(gray: 1, alpha: 1)
            contesto.fill(primo)
            pagina.draw(with: .mediaBox, to: contesto)
            contesto.restoreGState()
        }
        return immagine.representation(using: .png, properties: [:])
    }
}
