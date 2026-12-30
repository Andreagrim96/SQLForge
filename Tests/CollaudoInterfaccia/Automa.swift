import AppKit
import SwiftUI

/// Un elemento dell'interfaccia visto come lo vede VoiceOver.
struct Elemento {
    let oggetto: NSObject
    let ruolo: String
    let etichetta: String
    let valore: String
    /// In coordinate dello schermo, con l'origine in basso a sinistra.
    let riquadro: NSRect
    let attivo: Bool

    var testo: String { etichetta.isEmpty ? valore : etichetta }
    /// Le parole di una pagina nell'anteprima di stampa: PDFKit dà loro posizioni sue, anche fuori dalla finestra.
    var diUnPDF: Bool { String(describing: type(of: oggetto)).contains("PDF") }
}

struct Problema: LocalizedError {
    let testo: String
    init(_ testo: String) { self.testo = testo }
    var errorDescription: String? { testo }
}

/// Usa l'app dall'interno: legge gli elementi accessibili, preme i pulsanti, scrive e fotografa.
///
/// Non serve il permesso di Accessibilità, perché non controlla altri programmi. La finestra è
/// trasparente e dietro le altre, così chi usa il Mac non viene disturbato.
@MainActor
final class Automa {
    /// Quante volte aspettare di più su un Mac lento: variabile COLLAUDO_LENTEZZA.
    nonisolated static let lentezza = Double(ProcessInfo.processInfo.environment["COLLAUDO_LENTEZZA"] ?? "") ?? 1
    /// Con COLLAUDO_SCHERMO la finestra si vede e le foto riprendono lo schermo vero.
    static let aSchermo = ProcessInfo.processInfo.environment["COLLAUDO_SCHERMO"] != nil

    let finestra: NSWindow
    let cartella: URL

    init(cartella: URL) async throws {
        self.cartella = cartella
        var trovata: NSWindow?
        for _ in 0..<200 {
            trovata = NSApp.windows.first { $0.contentView != nil && $0.styleMask.contains(.titled) }
            if trovata != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard let trovata else { throw Problema("La finestra principale non si è aperta.") }
        finestra = trovata
        finestra.setContentSize(NSSize(width: 1280, height: 820))
        if Self.aSchermo {
            finestra.orderFrontRegardless()
        } else {
            finestra.alphaValue = 0
            finestra.ignoresMouseEvents = true
            finestra.orderBack(nil)
        }
        // SwiftUI prepara gli elementi accessibili solo se qualcuno li chiede, come fa VoiceOver.
        NSApp.setValue(true, forAccessibilita: "AXEnhancedUserInterface")
        try await pausa(0.6)
    }

    /// Cambia le dimensioni della finestra, anche oltre l'altezza dello schermo.
    func ridimensiona(larghezza: CGFloat = 1280, altezza: CGFloat = 820) async throws {
        // macOS tiene dentro lo schermo solo le finestre che si possono allargare con il mouse.
        finestra.styleMask.remove(.resizable)
        finestra.setContentSize(NSSize(width: larghezza, height: altezza))
        try await pausa(0.5)
        let ottenuta = finestra.contentRect(forFrameRect: finestra.frame).height
        finestra.styleMask.insert(.resizable)
        guard abs(ottenuta - altezza) < 1 else { throw Problema("La finestra è alta \(ottenuta) punti invece di \(altezza).") }
    }

    /// Toglie dalla vista un foglio o un'altra finestra aperta dalla prova.
    func nascondi(_ finestra: NSWindow?) { if !Self.aSchermo { finestra?.alphaValue = 0 } }

    /// Lascia lavorare l'app e fa passare un evento, come ogni tasto e ogni clic di una persona: è allora che macOS
    /// chiude un passo di ⌘Z. Senza, si annullerebbero insieme cose scritte in momenti diversi.
    func pausa(_ secondi: Double) async throws {
        if let evento = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(evento, atStart: false)
        }
        try await Task.sleep(nanoseconds: UInt64(secondi * 1e9))
    }

    /// Aspetta che una condizione diventi vera, controllandola di continuo.
    func attendi(_ che: String, entro secondi: Double = 6, _ condizione: () -> Bool) async throws {
        let fine = Date().addingTimeInterval(secondi * Self.lentezza)
        while !condizione() {
            guard Date() < fine else { throw Problema("Non è successo entro \(Int(secondi)) secondi: \(che).") }
            try await pausa(0.05)
        }
    }

    // MARK: Lettura

    /// Tutti gli elementi accessibili, nell'ordine in cui li legge VoiceOver.
    func elementi(in radice: NSObject? = nil) -> [Elemento] {
        var trovati: [Elemento] = []
        var visti = Set<ObjectIdentifier>()
        func visita(_ oggetto: NSObject, _ profondita: Int) {
            guard profondita < 80, visti.insert(ObjectIdentifier(oggetto)).inserted else { return }
            // I nodi di SwiftUI rispondono ai metodi di accessibilità senza dichiarare il protocollo.
            let nodo = oggetto as AnyObject
            let ruolo: NSAccessibility.Role? = nodo.accessibilityRole?() ?? nil
            let etichetta: String? = nodo.accessibilityLabel?() ?? nil
            let valore: Any? = nodo.accessibilityValue?() ?? nil
            trovati.append(Elemento(
                oggetto: oggetto, ruolo: ruolo?.rawValue ?? "", etichetta: etichetta ?? "",
                valore: valore.map { "\($0)" } ?? "", riquadro: nodo.accessibilityFrame?() ?? .zero,
                attivo: nodo.isAccessibilityEnabled?() ?? false))
            let figli: [Any]? = nodo.accessibilityChildren?() ?? nil
            for figlio in figli ?? [] {
                if let figlio = figlio as? NSObject { visita(figlio, profondita + 1) }
            }
        }
        visita(radice ?? finestra, 0)
        return trovati
    }

    /// I testi a video, nell'ordine di lettura.
    var testi: [Elemento] { elementi().filter { ["AXStaticText", "AXHeading"].contains($0.ruolo) } }

    func mostra(_ testo: String) -> Bool { elementi().contains { $0.testo.contains(testo) } }

    /// Vero se ognuno di questi testi è a video per intero.
    func mostraTutti(_ attesi: [String]) -> Bool {
        let presenti = Set(elementi().map(\.testo))
        return attesi.allSatisfy(presenti.contains)
    }

    private static let premibili = ["AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton"]

    /// Il primo pulsante con quell'etichetta. Con `dopo` lo cerca più avanti nella pagina.
    func pulsante(_ etichetta: String, dopo inizio: String? = nil, esatta: Bool = false, ruolo: String? = nil) -> Elemento? {
        var elenco = elementi()[...]
        if let inizio {
            guard let indice = elenco.firstIndex(where: { $0.testo == inizio }) else { return nil }
            elenco = elenco[indice...]
        }
        return elenco.first { elemento in
            (ruolo.map { $0 == elemento.ruolo } ?? Self.premibili.contains(elemento.ruolo))
                && (esatta ? elemento.testo == etichetta : elemento.testo.hasPrefix(etichetta))
        }
    }

    /// Vero se l'elemento sta dentro la parte visibile della finestra.
    func aVideo(_ elemento: Elemento, interamente: Bool = false) -> Bool {
        guard elemento.riquadro.width > 1, elemento.riquadro.height > 1 else { return false }
        let area = finestra.convertToScreen(finestra.contentLayoutRect)
        return interamente ? area.insetBy(dx: -1, dy: -1).contains(elemento.riquadro) : area.intersects(elemento.riquadro)
    }

    // MARK: Azioni

    func premi(_ etichetta: String, dopo inizio: String? = nil, esatta: Bool = false, ruolo: String? = nil) async throws {
        try await attendi("compare il pulsante «\(etichetta)»") {
            self.pulsante(etichetta, dopo: inizio, esatta: esatta, ruolo: ruolo)?.attivo == true
        }
        guard let elemento = pulsante(etichetta, dopo: inizio, esatta: esatta, ruolo: ruolo) else { return }
        // I controlli segmentati non si premono dall'accessibilità: lì serve un clic.
        if (elemento.oggetto as AnyObject).accessibilityPerformPress?() != true {
            guard aVideo(elemento) else { throw Problema("Il pulsante «\(etichetta)» non risponde.") }
            try await clic(NSPoint(x: elemento.riquadro.midX, y: elemento.riquadro.midY))
        }
        try await pausa(0.12)
    }

    /// Un clic vero nel punto indicato, in coordinate dello schermo.
    func clic(_ punto: NSPoint) async throws {
        let locale = finestra.convertPoint(fromScreen: punto)
        func evento(_ tipo: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: tipo, location: locale, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: finestra.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        guard let giu = evento(.leftMouseDown), let su = evento(.leftMouseUp) else { throw Problema("Clic non riuscito.") }
        // In coda, come i clic veri: consegnandoli direttamente alla finestra qualcuno va perso.
        NSApp.postEvent(giu, atStart: false)
        NSApp.postEvent(su, atStart: false)
        try await pausa(0.2)
    }

    /// Apre una sezione dalla barra laterale con un clic del mouse.
    func apriSezione(_ nome: String) async throws {
        try await attendi("nella barra laterale c’è «\(nome)»") { self.pulsante(nome, esatta: true) != nil }
        guard let voce = pulsante(nome, esatta: true) else { return }
        try await clic(NSPoint(x: voce.riquadro.midX, y: voce.riquadro.midY))
    }

    /// Tutte le viste AppKit di un certo tipo.
    func viste<V: NSView>(_ tipo: V.Type) -> [V] {
        var trovate: [V] = []
        func visita(_ vista: NSView) {
            if let vista = vista as? V { trovate.append(vista) }
            vista.subviews.forEach(visita)
        }
        if let radice = finestra.contentView { visita(radice) }
        return trovate
    }

    func editor(_ id: String) -> NSTextView? {
        viste(NSTextView.self).first { $0.accessibilityLabel() == "Editor SQL per \(id)" }
    }

    /// Scrive al posto del testo presente, passando dall'input di tastiera dell'editor.
    func scrivi(_ testo: String, in id: String) async throws {
        try await attendi("compare l’editor di \(id)") { self.editor(id) != nil }
        guard let editor = editor(id) else { return }
        finestra.makeFirstResponder(editor)
        editor.selectAll(nil)
        editor.insertText(testo, replacementRange: editor.selectedRange())
        try await attendi("si chiude il passo di ⌘Z") { editor.undoManager?.groupingLevel == 0 }
    }

    func tasto(_ carattere: String, codice: UInt16, _ modificatori: NSEvent.ModifierFlags) async throws {
        guard let evento = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modificatori, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: finestra.windowNumber, context: nil, characters: carattere, charactersIgnoringModifiers: carattere,
            isARepeat: false, keyCode: codice) else { throw Problema("Tasto non riuscito.") }
        if !finestra.performKeyEquivalent(with: evento) { finestra.sendEvent(evento) }
        try await pausa(0.1)
    }

    /// «Annulla» del menu Modifica. Con l'app in secondo piano macOS lo tiene spento: si manda quindi
    /// lo stesso comando all'editor in uso.
    func annulla() { finestra.firstResponder?.tryToPerform(Selector(("undo:")), with: nil) }

    /// Lo stesso per un comando che si trova dalla sua scorciatoia, come «Incolla» e «Trova».
    func modifica(_ tasto: String) throws {
        guard let voce = voce(tasto), let azione = voce.action else { throw Problema("Nel menu Modifica manca ⌘\(tasto.uppercased()).") }
        finestra.firstResponder?.tryToPerform(azione, with: voce)
    }

    /// La voce della barra dei menu con quella scorciatoia, anche dentro un sottomenu.
    func voce(_ tasto: String, _ modificatori: NSEvent.ModifierFlags = .command) -> NSMenuItem? {
        func cerca(_ menu: NSMenu) -> NSMenuItem? {
            menu.delegate?.menuNeedsUpdate?(menu)
            for voce in menu.items {
                if voce.keyEquivalent == tasto, voce.keyEquivalentModifierMask == modificatori { return voce }
                if let trovata = voce.submenu.flatMap(cerca) { return trovata }
            }
            return nil
        }
        return NSApp.mainMenu.flatMap(cerca)
    }

    /// Una voce della barra dei menu, scelta come farebbe l'utente. Più nomi valgono come alternative.
    func menu(_ voci: String...) async throws {
        var trovata: (menu: NSMenu, indice: Int)?
        try await attendi("nella barra dei menu «\(voci[0])» è attiva") {
            for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
                menu.delegate?.menuNeedsUpdate?(menu)
                menu.update()
                if let indice = menu.items.firstIndex(where: { voci.contains($0.title) && $0.isEnabled }) { trovata = (menu, indice) }
            }
            return trovata != nil
        }
        if let trovata { trovata.menu.performActionForItem(at: trovata.indice) }
    }

    /// Scrive in un campo di una riga, trovato dal testo segnaposto.
    func compila(_ segnaposto: String, _ testo: String) async throws {
        func cerca() -> NSTextField? { viste(NSTextField.self).first { $0.placeholderString == segnaposto } }
        try await attendi("compare il campo «\(segnaposto)»") { cerca() != nil }
        guard let campo = cerca() else { return }
        finestra.makeFirstResponder(campo)
        campo.currentEditor()?.selectAll(nil)
        (campo.currentEditor() as? NSTextView)?.insertText(testo, replacementRange: NSRange(location: NSNotFound, length: 0))
        try await pausa(0.3)
    }

    /// Le aree che scorrono il cui contenuto, a riposo, non comincia dove dovrebbe.
    ///
    /// Gli elementi accessibili arrivano da SwiftUI, i clic da AppKit: se le due geometrie non
    /// coincidono, un pulsante si vede in un punto e risponde in un altro.
    var areeSpostate: [String] {
        viste(NSScrollView.self).compactMap { area in
            guard let documento = area.documentView, documento.isFlipped else { return nil }
            let origine = area.contentView.bounds.origin.y
            guard abs(origine + area.contentInsets.top) < 1 else { return nil }
            let cima = documento.convert(NSPoint(x: 0, y: 0), to: nil).y
            let attesa = area.convert(NSPoint(x: 0, y: area.isFlipped ? area.contentInsets.top : area.bounds.height - area.contentInsets.top), to: nil).y
            return abs(cima - attesa) > 1.5 ? "\(type(of: area)): \(attesa - cima) punti" : nil
        }
    }

    /// I testi che non stanno nello spazio ricevuto e finiscono con i puntini.
    ///
    /// Il corpo del carattere non si può chiedere: lo si ricava dall'altezza. Se con nessuno dei corpi
    /// usati dall'app il testo entra nelle righe visibili, è tagliato. Restano fuori le pagine PDF, i
    /// comandi SQL riassunti su una riga, che si leggono per intero nell'editor, e le parole che solo
    /// VoiceOver aggiunge a ciò che si vede.
    var testiTagliati: [String] {
        func suUnaRiga(_ testo: String) -> String { testo.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let editor = viste(NSTextView.self).map { suUnaRiga($0.string) }
        return testi.compactMap { elemento in
            let spazio = elemento.riquadro.size
            let testo = elemento.testo.replacingOccurrences(of: ": (non )?raggiunto$| righe$", with: "", options: .regularExpression)
            guard spazio.width > 1, spazio.height > 1, !testo.isEmpty, !editor.contains(where: { $0.contains(suUnaRiga(testo)) }),
                  !elemento.diUnPDF else { return nil }
            var plausibile = false
            for corpo in Self.corpi {
                for interlinea in [0, 2, 3, 5] as [CGFloat] {
                    let righe = 1 + (spazio.height - corpo.unaRiga) / (corpo.passo + interlinea)
                    guard righe > 0.9, abs(righe - righe.rounded()) < 0.08 else { continue }
                    plausibile = true
                    // Una frase può mescolare corpi vicini: l'8% in più copre la differenza.
                    if Self.righe(testo, corpo.dimensione, in: spazio.width * 1.08 + 1) <= Int(righe.rounded()) { return nil }
                }
            }
            return plausibile ? testo : nil
        }
    }

    /// I testi di una tabella che finiscono con i puntini mentre a destra resta spazio libero.
    var celleTagliate: [String] {
        viste(NSTableView.self).filter { !($0 is NSOutlineView) }.flatMap { tabella -> [String] in
            guard let area = tabella.enclosingScrollView,
                  area.contentSize.width - tabella.tableColumns.reduce(0, { $0 + $1.width }) > 1 else { return [] }
            return (0..<min(tabella.numberOfRows, 40)).flatMap { riga in
                tabella.tableColumns.indices.compactMap { colonna in
                    guard let campo = (tabella.view(atColumn: colonna, row: riga, makeIfNecessary: false) as? NSTableCellView)?.textField,
                          campo.intrinsicContentSize.width > campo.frame.width + 1 else { return nil }
                    return campo.stringValue
                }
            }
        }
    }

    /// I testi e i pulsanti che escono dai lati della finestra. In un'area che scorre in orizzontale è normale.
    var fuoriDaiLati: [String] {
        let bordo = finestra.frame.insetBy(dx: -1, dy: 0)
        let scorrevoli = viste(NSScrollView.self).filter { area in
            guard let contenuto = area.documentView?.frame.size else { return false }
            return contenuto.width > area.contentSize.width + 1 && contenuto.height <= area.contentSize.height + 1
        }.map { finestra.convertToScreen($0.convert($0.bounds, to: nil)) }
        return elementi().filter { elemento in
            let riquadro = elemento.riquadro
            guard elemento.ruolo != "AXScrollBar", !elemento.diUnPDF, !elemento.testo.isEmpty, riquadro.width > 1, riquadro.height > 1 else { return false }
            return (riquadro.minX < bordo.minX || riquadro.maxX > bordo.maxX)
                && !scorrevoli.contains { ($0.minY...$0.maxY).contains(riquadro.midY) }
        }.map(\.testo)
    }

    /// Il nome dell'archivio sta sempre su una riga: spezzato, una parola finirebbe divisa in due.
    var archiviSpezzati: [String] {
        elementi().filter { $0.etichetta.hasPrefix("Scenario ") && $0.riquadro.height > 30 }.map(\.etichetta)
    }

    /// Vero se il pulsante è largo almeno quanto la sua scritta su una riga.
    func intero(_ pulsante: Elemento, scritta: String) -> Bool {
        let larghezza = NSAttributedString(string: scritta, attributes: [.font: NSFont.systemFont(ofSize: 12)]).size().width
        return pulsante.riquadro.width >= larghezza && pulsante.riquadro.height < 44
    }

    /// L'altezza che SwiftUI dà a una riga e a quelle successive, per ogni corpo usato dall'app.
    private static let corpi: [(dimensione: CGFloat, unaRiga: CGFloat, passo: CGFloat)] = {
        let corpi: [CGFloat] = [11, 11.5, 12, 12.5, 13, 13.5, 14, 14.5, 15, 15.5, 16, 17, 19, 21, 24, 25, 34]
        return corpi.map { ($0, altezza("X", $0), altezza("X\nX", $0) - altezza("X", $0)) }
    }()

    private static func altezza(_ testo: String, _ corpo: CGFloat) -> CGFloat {
        NSHostingView(rootView: Text(testo).font(.system(size: corpo)).fixedSize()).fittingSize.height
    }

    private static func righe(_ testo: String, _ corpo: CGFloat, in larghezza: CGFloat) -> Int {
        let deposito = NSTextStorage(string: testo, attributes: [.font: NSFont.systemFont(ofSize: corpo)])
        let impaginatore = NSLayoutManager(), spazio = NSTextContainer(size: NSSize(width: larghezza, height: .greatestFiniteMagnitude))
        spazio.lineFragmentPadding = 0
        impaginatore.addTextContainer(spazio)
        deposito.addLayoutManager(impaginatore)
        var numero = 0
        impaginatore.enumerateLineFragments(forGlyphRange: impaginatore.glyphRange(for: spazio)) { _, _, _, _, _ in numero += 1 }
        return numero
    }

    // MARK: Fotografie

    func fotografa(_ nome: String, di altra: NSWindow? = nil) throws {
        let finestra = altra ?? finestra
        if Self.aSchermo, ripresa(finestra, nome) { return }
        guard let vista = finestra.contentView?.superview ?? finestra.contentView,
              let immagine = vista.bitmapImageRepForCachingDisplay(in: vista.bounds) else {
            throw Problema("Impossibile fotografare «\(nome)».")
        }
        vista.cacheDisplay(in: vista.bounds, to: immagine)
        guard let dati = immagine.representation(using: .png, properties: [:]) else {
            throw Problema("Impossibile salvare «\(nome)».")
        }
        try dati.write(to: cartella.appendingPathComponent(nome + ".png"))
    }
}

extension Automa {
    /// Vero se sullo schermo una pagina bianca contiene già del testo. Senza schermo non c'è niente da aspettare.
    func disegnato(_ riquadro: NSRect, in vista: NSWindow) -> Bool {
        guard Self.aSchermo else { return true }
        // macOS fotografa un foglio insieme alla finestra a cui è attaccato.
        let finestra = vista.sheetParent ?? vista, riquadro = finestra.convertFromScreen(vista.convertToScreen(riquadro))
        let nome = "attesa"
        guard ripresa(finestra, nome) else { return true }
        let file = cartella.appendingPathComponent(nome + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        guard let immagine = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return true }
        let scala = CGFloat(immagine.width) / finestra.frame.width
        // Nell'immagine le righe si contano dall'alto, nella finestra dal basso.
        let area = CGRect(x: riquadro.minX * scala, y: (finestra.frame.height - riquadro.maxY) * scala,
                          width: riquadro.width * scala, height: riquadro.height * scala).integral
        guard let pagina = immagine.cropping(to: area),
              let grigi = CGContext(data: nil, width: pagina.width, height: pagina.height, bitsPerComponent: 8, bytesPerRow: pagina.width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return true }
        grigi.draw(pagina, in: CGRect(x: 0, y: 0, width: pagina.width, height: pagina.height))
        guard let byte = grigi.data?.assumingMemoryBound(to: UInt8.self) else { return true }
        let punti = UnsafeBufferPointer(start: byte, count: pagina.width * pagina.height)
        return punti.lazy.filter { $0 > 240 }.count > punti.count / 2 && punti.lazy.filter { $0 < 110 }.count > 200
    }
}

private extension Automa {
    /// Una schermata vera della finestra, presa da macOS. Falsa se il sistema non la concede.
    func ripresa(_ finestra: NSWindow, _ nome: String) -> Bool {
        finestra.displayIfNeeded()
        let file = cartella.appendingPathComponent(nome + ".png")
        let comando = Process()
        comando.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        comando.arguments = ["-x", "-o", "-l\(finestra.windowNumber)", file.path]
        guard (try? comando.run()) != nil else { return false }
        comando.waitUntilExit()
        return comando.terminationStatus == 0 && FileManager.default.fileExists(atPath: file.path)
    }
}

private extension NSApplication {
    /// L'attributo non ha un'interfaccia moderna: si passa dal metodo storico per nome.
    func setValue(_ valore: Any, forAccessibilita attributo: String) {
        let metodo = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        guard responds(to: metodo) else { return }
        perform(metodo, with: valore, with: attributo)
    }
}
