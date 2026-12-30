import AppKit
import SQLForgeCore

/// Un documento da stampare o salvare in PDF, descritto a blocchi.
struct DocumentoStampa: Identifiable {
    let id = UUID()
    let titolo: String
    let blocchi: [BloccoStampa]

    /// Il nome proposto per il file, senza caratteri scomodi.
    var nomeFile: String {
        titolo.map { "/:\\?%*|\"<>".contains($0) ? "-" : String($0) }.joined()
    }
}

indirect enum BloccoStampa {
    case titolo(String)
    case sezione(String)
    case etichetta(String)
    case testo(String)
    case nota(String)
    case codice(String)
    case tabella(Tabella)
    case avviso(titolo: String, testo: String)
    /// Righe vuote su cui scrivere a mano.
    case righe(Int)
    /// Testo già formattato, come gli appunti.
    case formattato(NSAttributedString)
    case spazio(CGFloat)
    case interruzione
    /// Blocchi da tenere nella stessa pagina, se ci stanno.
    case insieme([BloccoStampa])

    /// Vero se introduce ciò che segue.
    fileprivate var intesta: Bool {
        switch self {
        case .titolo, .sezione, .etichetta: return true
        default: return false
        }
    }
}

/// Dispone i blocchi sulle pagine e li disegna. Produce un PDF, che è anche ciò che si stampa:
/// l'anteprima corrisponde sempre al foglio.
@MainActor
final class ImpaginatoreStampa {
    nonisolated static let a4 = CGSize(width: 595.2, height: 841.8)

    private struct Elemento {
        let riquadro: CGRect
        let disegna: (CGRect) -> Void
    }

    private let documento: DocumentoStampa
    private let foglio: CGSize
    /// Serve solo a misurare: la pagina non finisce mai e non c'è niente da tenere insieme.
    private let soloMisura: Bool
    private let margini = NSEdgeInsets(top: 62, left: 54, bottom: 56, right: 54)
    private var pagine: [[Elemento]] = [[]]
    private var y: CGFloat = 0

    private var larghezza: CGFloat { foglio.width - margini.left - margini.right }
    private var altezza: CGFloat { foglio.height - margini.top - margini.bottom }
    private var residuo: CGFloat { altezza - y }

    init(_ documento: DocumentoStampa, foglio: CGSize = ImpaginatoreStampa.a4) {
        self.documento = documento
        self.foglio = foglio
        soloMisura = false
        disponi(documento.blocchi)
        while pagine.count > 1, pagine.last?.isEmpty == true { pagine.removeLast() }
    }

    private init(daMisurare blocchi: [BloccoStampa], larghezza: CGFloat) {
        documento = DocumentoStampa(titolo: "", blocchi: blocchi)
        foglio = CGSize(width: larghezza, height: 100_000)
        soloMisura = true
        // Appena sotto il bordo: il primo blocco conserva così lo spazio che lo separa da ciò che precede.
        y = 0.01
        disponi(blocchi)
    }

    // MARK: PDF

    func pdf() -> Data {
        let dati = NSMutableData()
        var riquadro = CGRect(origin: .zero, size: foglio)
        let informazioni = [kCGPDFContextTitle: documento.titolo, kCGPDFContextCreator: "SQLForge"] as CFDictionary
        guard let consumatore = CGDataConsumer(data: dati as CFMutableData),
              let contesto = CGContext(consumer: consumatore, mediaBox: &riquadro, informazioni) else { return Data() }
        for indice in pagine.indices {
            contesto.beginPDFPage(nil)
            contesto.translateBy(x: 0, y: foglio.height)
            contesto.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: contesto, flipped: true)
            // Su carta si usano sempre i colori chiari, qualunque sia l'aspetto del sistema.
            NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { disegna(pagina: indice) }
            NSGraphicsContext.restoreGraphicsState()
            contesto.endPDFPage()
        }
        contesto.closePDF()
        return dati as Data
    }

    private func disegna(pagina indice: Int) {
        let piccolo: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 8), .foregroundColor: Tinta.grigio]
        let sinistra = NSAttributedString(string: "SQLForge · SQL da zero", attributes: piccolo)
        let destra = NSAttributedString(string: documento.titolo, attributes: piccolo)
        let numero = NSAttributedString(string: "Pagina \(indice + 1) di \(pagine.count)", attributes: piccolo)
        sinistra.draw(at: CGPoint(x: margini.left, y: 32))
        let massima = larghezza - sinistra.size().width - 24
        destra.draw(with: CGRect(x: foglio.width - margini.right - min(massima, destra.size().width), y: 32,
                                 width: massima, height: 12),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        Tinta.riga.setFill()
        CGRect(x: margini.left, y: 46, width: larghezza, height: 0.5).fill()
        numero.draw(at: CGPoint(x: foglio.width - margini.right - numero.size().width, y: foglio.height - 38))
        for elemento in pagine[indice] {
            elemento.disegna(elemento.riquadro.offsetBy(dx: margini.left, dy: margini.top))
        }
    }

    // MARK: Disposizione

    private func nuovaPagina() {
        pagine.append([])
        y = 0
    }

    private func aggiungi(altezza: CGFloat, x: CGFloat = 0, larghezza: CGFloat? = nil,
                          _ disegna: @escaping (CGRect) -> Void) {
        let riquadro = CGRect(x: x, y: y, width: larghezza ?? self.larghezza, height: altezza)
        pagine[pagine.count - 1].append(Elemento(riquadro: riquadro, disegna: disegna))
        y += altezza
    }

    private func spazio(_ punti: CGFloat) { if y > 0 { y = min(altezza, y + punti) } }

    /// Dispone i blocchi in ordine. Un titolo cambia pagina insieme a ciò che introduce.
    private func disponi(_ blocchi: [BloccoStampa]) {
        guard !soloMisura else { return blocchi.forEach(disponi) }
        var resto = blocchi[...]
        while let primo = resto.first {
            let testate = resto.prefix(while: \.intesta)
            guard !testate.isEmpty else {
                disponi(primo)
                resto.removeFirst()
                continue
            }
            resto = resto.dropFirst(testate.count)
            let serve = misura(Array(testate)) + 20 + (resto.first.map(inizio) ?? 0)
            if serve > residuo, serve <= altezza { nuovaPagina() }
            testate.forEach(disponi)
        }
    }

    /// Lo spazio che serve per cominciare un blocco: tutto, se è breve, altrimenti le prime righe.
    private func inizio(di blocco: BloccoStampa) -> CGFloat {
        switch blocco {
        case .testo, .nota, .formattato: return 34
        case .codice, .avviso, .tabella, .insieme:
            let tutto = misura([blocco])
            return tutto <= altezza * 0.6 ? tutto : 70
        default: return 0
        }
    }

    /// Riquadri e tabelle brevi non si spezzano fra due pagine.
    private func nonSpezzare(_ blocco: BloccoStampa) {
        if !soloMisura, y > 0, inizio(di: blocco) > residuo { nuovaPagina() }
    }

    private func disponi(_ blocco: BloccoStampa) {
        switch blocco {
        case .interruzione:
            if !(pagine.last?.isEmpty ?? true) { nuovaPagina() }
        case .spazio(let punti):
            spazio(punti)
        case .titolo(let testo):
            disponi(testo: Tinta.testo(testo, 23, .bold, Tinta.notte, spaziatura: -0.3), prima: 4, dopo: 10)
        case .sezione(let testo):
            disponi(testo: Tinta.testo(testo, 14.5, .semibold, Tinta.notte), prima: 14, dopo: 5)
        case .etichetta(let testo):
            disponi(testo: Tinta.testo(testo.uppercased(), 8, .bold, Tinta.verde, spaziatura: 0.9), prima: 9, dopo: 3)
        case .testo(let testo):
            disponi(testo: Tinta.testo(testo, 10.8, .regular, Tinta.scuro, interlinea: 3), prima: 1, dopo: 6)
        case .nota(let testo):
            disponi(testo: Tinta.testo(testo, 9, .regular, Tinta.grigio, interlinea: 2), prima: 0, dopo: 6)
        case .formattato(let testo):
            disponi(testo: Tinta.perLaCarta(testo), prima: 0, dopo: 8)
        case .codice(let sql):
            nonSpezzare(blocco)
            disponi(testo: Tinta.codice(sql), prima: 3, dopo: 9, sfondo: Tinta.sfondoCodice, margine: 9)
        case .avviso(let titolo, let testo):
            nonSpezzare(blocco)
            let unito = NSMutableAttributedString(attributedString: Tinta.testo(titolo + "\n", 10.5, .semibold, Tinta.arancio, interlinea: 3))
            unito.append(Tinta.testo(testo, 10.5, .regular, Tinta.scuro, interlinea: 3))
            disponi(testo: unito, prima: 4, dopo: 9, sfondo: Tinta.sfondoAvviso, margine: 9)
        case .righe(let numero):
            for _ in 0..<numero {
                if residuo < 22 { nuovaPagina() }
                aggiungi(altezza: 22) { riquadro in
                    Tinta.riga.setFill()
                    CGRect(x: riquadro.minX, y: riquadro.maxY - 0.6, width: riquadro.width, height: 0.6).fill()
                }
            }
            spazio(10)
        case .tabella(let tabella):
            nonSpezzare(blocco)
            disponi(tabella)
        case .insieme(let blocchi):
            if !soloMisura {
                let necessaria = misura(blocchi)
                if necessaria > residuo, necessaria <= altezza { nuovaPagina() }
            }
            disponi(blocchi)
        }
    }

    /// L'altezza occupata da un gruppo di blocchi su una pagina ideale senza fine.
    private func misura(_ blocchi: [BloccoStampa]) -> CGFloat {
        ImpaginatoreStampa(daMisurare: blocchi, larghezza: foglio.width).pagine[0].map(\.riquadro.maxY).max() ?? 0
    }

    /// Dispone un testo dividendolo fra le pagine riga per riga.
    private func disponi(testo: NSAttributedString, prima: CGFloat, dopo: CGFloat,
                         sfondo: NSColor? = nil, margine: CGFloat = 0) {
        guard testo.length > 0 else { return }
        spazio(prima)
        let deposito = NSTextStorage(attributedString: testo)
        let disposizione = NSLayoutManager()
        deposito.addLayoutManager(disposizione)
        var inizio = 0
        while inizio < disposizione.numberOfGlyphs || inizio == 0 {
            var disponibile = residuo - margine * 2
            if disponibile < 14 {
                if y == 0 { break }
                nuovaPagina()
                disponibile = residuo - margine * 2
            }
            let contenitore = NSTextContainer(size: CGSize(width: larghezza - margine * 2, height: disponibile))
            contenitore.lineFragmentPadding = 0
            disposizione.addTextContainer(contenitore)
            let glifi = disposizione.glyphRange(for: contenitore)
            if glifi.length == 0 {
                // Nemmeno una riga entra in ciò che resta: si passa alla pagina seguente.
                guard y > 0 else { break }
                nuovaPagina()
                continue
            }
            let alta = ceil(disposizione.usedRect(for: contenitore).height)
            aggiungi(altezza: alta + margine * 2) { riquadro in
                if let sfondo {
                    sfondo.setFill()
                    NSBezierPath(roundedRect: riquadro, xRadius: 5, yRadius: 5).fill()
                }
                let punto = CGPoint(x: riquadro.minX + margine, y: riquadro.minY + margine)
                // Il deposito deve restare vivo finché si disegna.
                withExtendedLifetime(deposito) {
                    disposizione.drawBackground(forGlyphRange: glifi, at: punto)
                    disposizione.drawGlyphs(forGlyphRange: glifi, at: punto)
                }
            }
            inizio = NSMaxRange(glifi)
            if inizio < disposizione.numberOfGlyphs { nuovaPagina() }
        }
        spazio(dopo)
    }

    private func disponi(_ tabella: Tabella) {
        guard !tabella.colonne.isEmpty else { return }
        spazio(3)
        // Con molte colonne il carattere si riduce, così date e numeri restano interi.
        let corpo = tabella.colonne.count > 10 ? max(5.5, 88 / CGFloat(tabella.colonne.count)) : 8.8
        let imbottitura: CGFloat = tabella.colonne.count > 10 ? 3 : 6
        let numeriche = tabella.colonne.indices.map { colonna in
            let valori = tabella.righe.compactMap { colonna < $0.count ? $0[colonna] : nil }.filter { !$0.eNullo }
            return !valori.isEmpty && valori.allSatisfy(\.eNumero)
        }
        let intestazioni = zip(tabella.colonne, numeriche).map { Tinta.testata($0, corpo, aDestra: $1) }
        let righe = tabella.righe.map { riga in zip(riga, numeriche).map { Tinta.cella($0, corpo, aDestra: $1) } }
        let colonne = tabella.colonne.indices.map { colonna in
            [intestazioni[colonna]] + righe.prefix(300).compactMap { colonna < $0.count ? $0[colonna] : nil }
        }
        func massima(_ misura: (NSAttributedString) -> CGFloat) -> [CGFloat] {
            colonne.map { celle in ceil(celle.map(misura).max() ?? 0) + imbottitura * 2 + 1 }
        }
        var larghezze = massima { $0.size().width }
        if larghezze.reduce(0, +) > larghezza {
            larghezze = Self.stringi(larghezze, parole: massima(\.parolaPiuLarga), in: larghezza)
        }

        func altezzaRiga(_ celle: [NSAttributedString]) -> CGFloat {
            let alte = celle.enumerated().map { colonna, testo in
                testo.boundingRect(with: CGSize(width: larghezze[colonna] - imbottitura * 2, height: 10_000),
                                   options: [.usesLineFragmentOrigin]).height
            }
            return ceil(alte.max() ?? 12) + 7
        }
        func riga(_ celle: [NSAttributedString], sfondo: NSColor?) {
            let alta = min(altezzaRiga(celle), altezza)
            aggiungi(altezza: alta, larghezza: larghezze.reduce(0, +)) { [larghezze] riquadro in
                if let sfondo { sfondo.setFill(); riquadro.fill() }
                Tinta.riga.setFill()
                CGRect(x: riquadro.minX, y: riquadro.maxY - 0.5, width: riquadro.width, height: 0.5).fill()
                var x = riquadro.minX
                for (colonna, testo) in celle.enumerated() {
                    testo.draw(with: CGRect(x: x + imbottitura, y: riquadro.minY + 3.5,
                                            width: larghezze[colonna] - imbottitura * 2, height: riquadro.height - 5),
                               options: [.usesLineFragmentOrigin])
                    x += larghezze[colonna]
                }
            }
        }

        let testata = altezzaRiga(intestazioni)
        if residuo < testata + 34 { nuovaPagina() }
        riga(intestazioni, sfondo: Tinta.testata)
        if righe.isEmpty {
            disponi(testo: Tinta.testo("Nessuna riga.", 9, .regular, Tinta.grigio), prima: 3, dopo: 2)
        }
        for celle in righe {
            if altezzaRiga(celle) > residuo {
                nuovaPagina()
                riga(intestazioni, sfondo: Tinta.testata)
            }
            riga(celle, sfondo: nil)
        }
        if tabella.troncata {
            disponi(testo: Tinta.testo("Prime \(tabella.righe.count) righe su \(tabella.righeTotali).", 8.5, .regular, Tinta.grigio),
                    prima: 4, dopo: 0)
        }
        spazio(10)
    }

    /// Le larghezze delle colonne quando insieme non ci stanno.
    ///
    /// Prima vanno a capo i testi con più parole. Se non basta si spezzano le parole, dalle più lunghe:
    /// date e numeri restano interi finché si può.
    static func stringi(_ intere: [CGFloat], parole: [CGFloat], in larghezza: CGFloat) -> [CGFloat] {
        let minime = parole.reduce(0, +)
        if minime <= larghezza {
            let quota = (larghezza - minime) / max(1, intere.reduce(0, +) - minime)
            return zip(intere, parole).map { $1 + ($0 - $1) * quota }
        }
        var resto = larghezza, mancano = CGFloat(parole.count), limite = larghezza
        for parola in parole.sorted() {
            guard parola * mancano <= resto else { limite = resto / mancano; break }
            resto -= parola
            mancano -= 1
        }
        return parole.map { min($0, limite) }
    }

    // MARK: Aspetto

    private enum Tinta {
        static let notte = Colori.esadecimale(0x152E43)
        static let scuro = Colori.esadecimale(0x1C3143)
        static let verde = Colori.esadecimale(0x00675C)
        static let arancio = Colori.esadecimale(0xA24520)
        static let grigio = Colori.esadecimale(0x5A6C7B)
        static let riga = Colori.esadecimale(0xC3D0CD)
        static let testata = Colori.esadecimale(0xD7EAE6)
        static let sfondoCodice = Colori.esadecimale(0xEEF3F4)
        static let sfondoAvviso = Colori.esadecimale(0xFFF1DF)

        static func testo(_ testo: String, _ dimensione: CGFloat, _ peso: NSFont.Weight, _ colore: NSColor,
                          interlinea: CGFloat = 1, spaziatura: CGFloat = 0) -> NSAttributedString {
            let stile = NSMutableParagraphStyle()
            stile.lineSpacing = interlinea
            return NSAttributedString(string: testo, attributes: [
                .font: NSFont.systemFont(ofSize: dimensione, weight: peso), .foregroundColor: colore,
                .paragraphStyle: stile, .kern: spaziatura,
            ])
        }

        /// Su carta il codice è scuro su fondo chiaro: si legge meglio e consuma meno inchiostro.
        static func codice(_ sql: String) -> NSAttributedString {
            let stile = NSMutableParagraphStyle()
            stile.lineSpacing = 2.5
            // Le righe troppo lunghe proseguono rientrate.
            stile.headIndent = 14
            let testo = NSMutableAttributedString(string: sql, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 9.8, weight: .regular),
                .foregroundColor: scuro, .paragraphStyle: stile,
            ])
            for elemento in LettoreSQL.leggi(sql) {
                let intervallo = NSRange(elemento.intervallo, in: sql)
                switch elemento.tipo {
                case .parolaChiave:
                    testo.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: 9.8, weight: .bold),
                                         .foregroundColor: verde], range: intervallo)
                case .testo: testo.addAttribute(.foregroundColor, value: arancio, range: intervallo)
                case .commento: testo.addAttribute(.foregroundColor, value: grigio, range: intervallo)
                default: break
                }
            }
            return testo
        }

        private static func stileCella(_ aDestra: Bool) -> NSParagraphStyle {
            let stile = NSMutableParagraphStyle()
            stile.lineBreakMode = .byWordWrapping
            stile.alignment = aDestra ? .right : .left
            return stile
        }

        static func testata(_ nome: String, _ corpo: CGFloat, aDestra: Bool) -> NSAttributedString {
            NSAttributedString(string: nome, attributes: [
                .font: NSFont.systemFont(ofSize: corpo, weight: .semibold), .foregroundColor: notte,
                .paragraphStyle: stileCella(aDestra),
            ])
        }

        static func cella(_ valore: ValoreSQL, _ corpo: CGFloat, aDestra: Bool) -> NSAttributedString {
            let stile = stileCella(aDestra)
            if valore.eNullo {
                let corsivo = NSFontManager.shared.convert(NSFont.systemFont(ofSize: corpo), toHaveTrait: .italicFontMask)
                return NSAttributedString(string: "NULL", attributes: [
                    .font: corsivo, .foregroundColor: arancio, .paragraphStyle: stile,
                ])
            }
            let descrizione = valore.descrizione
            return NSAttributedString(string: descrizione.isEmpty ? "(testo vuoto)" : descrizione, attributes: [
                .font: descrizione.isEmpty ? NSFont.systemFont(ofSize: corpo - 0.4)
                    : NSFont.monospacedSystemFont(ofSize: corpo, weight: .regular),
                .foregroundColor: descrizione.isEmpty ? grigio : scuro, .paragraphStyle: stile,
            ])
        }

        /// Gli appunti sono scritti a misura di schermo: su carta si riducono come il resto del testo,
        /// e i colori pensati per lo sfondo scuro tornano leggibili.
        static func perLaCarta(_ testo: NSAttributedString) -> NSAttributedString {
            let copia = NSMutableAttributedString(attributedString: testo)
            let tutto = NSRange(location: 0, length: copia.length)
            let scala = 10.8 / FormatoAppunti.dimensione
            copia.enumerateAttribute(.font, in: tutto) { valore, intervallo, _ in
                let carattere = valore as? NSFont ?? .systemFont(ofSize: FormatoAppunti.dimensione)
                guard let ridotto = NSFont(descriptor: carattere.fontDescriptor, size: max(7, carattere.pointSize * scala)) else { return }
                copia.addAttribute(.font, value: ridotto, range: intervallo)
            }
            copia.enumerateAttribute(.paragraphStyle, in: tutto) { valore, intervallo, _ in
                guard let stile = (valore as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { return }
                stile.lineSpacing *= scala
                stile.paragraphSpacing *= scala
                stile.paragraphSpacingBefore *= scala
                copia.addAttribute(.paragraphStyle, value: stile, range: intervallo)
            }
            copia.enumerateAttribute(.foregroundColor, in: tutto) { valore, intervallo, _ in
                guard let colore = (valore as? NSColor)?.usingColorSpace(.sRGB) else {
                    copia.addAttribute(.foregroundColor, value: scuro, range: intervallo)
                    return
                }
                let luce = 0.299 * colore.redComponent + 0.587 * colore.greenComponent + 0.114 * colore.blueComponent
                if luce > 0.72 { copia.addAttribute(.foregroundColor, value: scuro, range: intervallo) }
            }
            return copia
        }
    }
}

private extension NSAttributedString {
    /// La larghezza della parola più lunga, sotto la quale il testo si spezza.
    var parolaPiuLarga: CGFloat {
        var massima: CGFloat = 0
        (string as NSString).enumerateSubstrings(in: NSRange(location: 0, length: length), options: .byLines) { _, riga, _, _ in
            var inizio = riga.location
            for parola in (self.string as NSString).substring(with: riga).split(separator: " ", omittingEmptySubsequences: false) {
                let lunga = (parola as NSString).length
                massima = max(massima, self.attributedSubstring(from: NSRange(location: inizio, length: lunga)).size().width)
                inizio += lunga + 1
            }
        }
        return massima
    }
}
