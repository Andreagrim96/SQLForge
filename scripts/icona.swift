// Disegna l'icona di SQLForge e la salva come .icns.
// Uso: swift scripts/icona.swift Risorse/SQLForge.icns
//
// Un archivio a tre dischi: quello in cima è appena uscito dalla forgia.
import AppKit

func colore(_ valore: UInt32, _ alfa: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((valore >> 16) & 0xFF) / 255, green: CGFloat((valore >> 8) & 0xFF) / 255,
            blue: CGFloat(valore & 0xFF) / 255, alpha: alfa)
}

func sfumatura(_ colori: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colori as CFArray, locations: nil)!
}

/// Disegna su una tela di 1024 punti con l'origine in basso a sinistra.
/// - Parameter scala: le ombre non seguono le trasformazioni del contesto, quindi si riducono a mano.
func disegna(_ c: CGContext, scala: CGFloat) {
    func ombra(_ sotto: CGFloat, _ sfocatura: CGFloat, _ colore: CGColor) {
        c.setShadow(offset: CGSize(width: 0, height: -sotto * scala), blur: sfocatura * scala, color: colore)
    }
    // Il riquadro segue la griglia delle icone di macOS: 824 punti con un margine di 100.
    let riquadro = CGRect(x: 100, y: 100, width: 824, height: 824)
    let forma = CGPath(roundedRect: riquadro, cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    ombra(12, 28, colore(0x000000, 0.35))
    c.addPath(forma)
    c.setFillColor(colore(0x173248))
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(forma)
    c.clip()
    c.drawLinearGradient(sfumatura([colore(0x25506D), colore(0x0D1E2C)]), start: CGPoint(x: 512, y: 924),
                         end: CGPoint(x: 512, y: 100), options: [])
    // Il calore del disco in cima illumina lo sfondo.
    c.drawRadialGradient(sfumatura([colore(0xFF9A4D, 0.42), colore(0xFF9A4D, 0)]), startCenter: CGPoint(x: 512, y: 640),
                         startRadius: 0, endCenter: CGPoint(x: 512, y: 640), endRadius: 400, options: [])

    let larghezza: CGFloat = 480, schiaccio: CGFloat = 132, spessore: CGFloat = 96, passo: CGFloat = 136
    func disco(_ base: CGFloat, lato: [CGColor], cima: [CGColor], alone: CGColor?) {
        let x = 512 - larghezza / 2
        let sopra = CGRect(x: x, y: base + spessore - schiaccio / 2, width: larghezza, height: schiaccio)
        let fianco = CGMutablePath()
        fianco.move(to: CGPoint(x: x, y: base + spessore))
        fianco.addLine(to: CGPoint(x: x, y: base))
        fianco.addArc(center: .zero, radius: 1, startAngle: .pi, endAngle: 2 * .pi, clockwise: false,
                      transform: CGAffineTransform(translationX: 512, y: base).scaledBy(x: larghezza / 2, y: schiaccio / 2))
        fianco.addLine(to: CGPoint(x: x + larghezza, y: base + spessore))
        fianco.closeSubpath()
        c.saveGState()
        if let alone { ombra(0, 70, alone) } else { ombra(10, 18, colore(0x000000, 0.45)) }
        c.addPath(fianco)
        c.setFillColor(lato[0])
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(fianco)
        c.clip()
        c.drawLinearGradient(sfumatura(lato), start: CGPoint(x: x, y: 0), end: CGPoint(x: x + larghezza, y: 0), options: [])
        c.restoreGState()
        c.saveGState()
        c.addEllipse(in: sopra)
        c.clip()
        c.drawLinearGradient(sfumatura(cima), start: CGPoint(x: 512, y: sopra.maxY), end: CGPoint(x: 512, y: sopra.minY), options: [])
        c.restoreGState()
    }
    let verde = [colore(0x0F6F65), colore(0x2FA899), colore(0x0B564E)]
    let verdeChiaro = [colore(0x9BE8DA), colore(0x4FC4B2)]
    disco(256, lato: verde, cima: verdeChiaro, alone: nil)
    disco(256 + passo, lato: verde, cima: verdeChiaro, alone: nil)
    disco(256 + 2 * passo, lato: [colore(0xD9571F), colore(0xFFA04F), colore(0xB9420F)],
          cima: [colore(0xFFF0C9), colore(0xFFC069)], alone: colore(0xFF8A3C, 0.9))

    // Le scintille.
    let scintille: [(CGFloat, CGFloat, CGFloat)] = [(396, 772, 15), (470, 838, 20), (566, 790, 13), (642, 850, 17), (700, 768, 11)]
    for (x, y, raggio) in scintille {
        c.saveGState()
        ombra(0, 26, colore(0xFF8A3C))
        c.setFillColor(colore(0xFFD98F))
        c.fillEllipse(in: CGRect(x: x - raggio, y: y - raggio, width: raggio * 2, height: raggio * 2))
        c.restoreGState()
    }
    c.restoreGState()

    // Un filo di luce sul bordo.
    c.addPath(CGPath(roundedRect: riquadro.insetBy(dx: 2, dy: 2), cornerWidth: 184, cornerHeight: 184, transform: nil))
    c.setStrokeColor(colore(0xFFFFFF, 0.14))
    c.setLineWidth(4)
    c.strokePath()
}

func immagine(_ lato: Int) -> Data {
    let mappa = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: lato, pixelsHigh: lato, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        .retagging(with: .sRGB)!
    let c = NSGraphicsContext(bitmapImageRep: mappa)!.cgContext
    c.interpolationQuality = .high
    let scala = CGFloat(lato) / 1024
    c.scaleBy(x: scala, y: scala)
    disegna(c, scala: scala)
    return mappa.representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2 else {
    print("Uso: swift scripts/icona.swift <file.icns>")
    exit(2)
}
let destinazione = URL(fileURLWithPath: CommandLine.arguments[1])
let provvisoria = FileManager.default.temporaryDirectory.appendingPathComponent("SQLForge-\(getpid()).iconset")
try FileManager.default.createDirectory(at: provvisoria, withIntermediateDirectories: true)
for lato in [16, 32, 128, 256, 512] {
    try immagine(lato).write(to: provvisoria.appendingPathComponent("icon_\(lato)x\(lato).png"))
    try immagine(lato * 2).write(to: provvisoria.appendingPathComponent("icon_\(lato)x\(lato)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", provvisoria.path, "-o", destinazione.path]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: provvisoria)
exit(iconutil.terminationStatus)
