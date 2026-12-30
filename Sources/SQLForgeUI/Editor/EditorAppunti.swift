import AppKit
import SQLForgeCore
import SwiftUI

/// I comandi di formattazione dell'appunto aperto.
@MainActor
final class ComandiTesto: ObservableObject {
    enum Paragrafo: String, CaseIterable, Identifiable {
        case testo = "Testo", titolo = "Titolo", codice = "Codice SQL"
        var id: String { rawValue }

        var attributi: [NSAttributedString.Key: Any] {
            switch self {
            case .testo: return FormatoAppunti.corpo
            case .titolo: return FormatoAppunti.titolo
            case .codice: return FormatoAppunti.codice
            }
        }
    }

    weak var vista: NSTextView?

    func alterna(_ tratto: NSFontTraitMask) {
        let gestore = NSFontManager.shared
        func converti(_ carattere: NSFont, togliere: Bool) -> NSFont {
            togliere ? gestore.convert(carattere, toNotHaveTrait: tratto) : gestore.convert(carattere, toHaveTrait: tratto)
        }
        modifica(tipo: .font) { valore in
            let carattere = valore as? NSFont ?? .systemFont(ofSize: FormatoAppunti.dimensione)
            return gestore.traits(of: carattere).contains(tratto)
        } applica: { valore, attivo in
            converti(valore as? NSFont ?? .systemFont(ofSize: FormatoAppunti.dimensione), togliere: attivo)
        }
    }

    func sottolinea() {
        modifica(tipo: .underlineStyle) { ($0 as? Int ?? 0) != 0 } applica: { _, attivo in
            attivo ? 0 : NSUnderlineStyle.single.rawValue
        }
    }

    /// Cambia un attributo della selezione, oppure di ciò che si sta per scrivere.
    private func modifica(tipo: NSAttributedString.Key, attivo: (Any?) -> Bool, applica: (Any?, Bool) -> Any) {
        guard let vista, let deposito = vista.textStorage else { return }
        let intervallo = vista.selectedRange()
        guard intervallo.length > 0 else {
            let valore = vista.typingAttributes[tipo]
            vista.typingAttributes[tipo] = applica(valore, attivo(valore))
            return
        }
        guard vista.shouldChangeText(in: intervallo, replacementString: nil) else { return }
        let gia = attivo(deposito.attribute(tipo, at: intervallo.location, effectiveRange: nil))
        var nuovi: [(NSRange, Any)] = []
        deposito.enumerateAttribute(tipo, in: intervallo) { valore, parte, _ in nuovi.append((parte, applica(valore, gia))) }
        deposito.beginEditing()
        for (parte, valore) in nuovi { deposito.addAttribute(tipo, value: valore, range: parte) }
        deposito.endEditing()
        vista.didChangeText()
    }

    func applica(_ paragrafo: Paragrafo) {
        guard let vista, let deposito = vista.textStorage else { return }
        let righe = (vista.string as NSString).paragraphRange(for: vista.selectedRange())
        if righe.length > 0 {
            guard vista.shouldChangeText(in: righe, replacementString: nil) else { return }
            deposito.setAttributes(paragrafo.attributi, range: righe)
            vista.didChangeText()
        }
        vista.typingAttributes = paragrafo.attributi
        vista.window?.makeFirstResponder(vista)
    }

    /// Aggiunge o toglie il punto elenco dalle righe selezionate.
    func elenco() {
        guard let vista, let deposito = vista.textStorage else { return }
        let righe = (vista.string as NSString).paragraphRange(for: vista.selectedRange())
        let brano = NSMutableAttributedString(attributedString: deposito.attributedSubstring(from: righe))
        let testo = brano.string as NSString
        let punto = VistaAppunti.punto
        let lungo = (punto as NSString).length
        var inizi: [Int] = []
        var posizione = 0
        repeat {
            inizi.append(posizione)
            posizione = NSMaxRange(testo.lineRange(for: NSRange(location: posizione, length: 0)))
        } while posizione < testo.length
        let puntate = Set(inizi.filter { testo.substring(from: $0).hasPrefix(punto) })
        // Dal fondo, così gli inizi già trovati restano validi. Il resto della riga conserva il suo stile.
        for inizio in inizi.reversed() {
            if puntate.count == inizi.count {
                brano.deleteCharacters(in: NSRange(location: inizio, length: lungo))
            } else if !puntate.contains(inizio) {
                var attributi = inizio < brano.length ? brano.attributes(at: inizio, effectiveRange: nil) : vista.typingAttributes
                attributi[.underlineStyle] = nil
                if let carattere = attributi[.font] as? NSFont {
                    attributi[.font] = NSFontManager.shared.convert(carattere, toNotHaveTrait: [.boldFontMask, .italicFontMask])
                }
                brano.insert(NSAttributedString(string: punto, attributes: attributi), at: inizio)
            }
        }
        vista.insertText(brano, replacementRange: righe)
    }
}

/// L'editor degli appunti: testo formattato, elenchi e codice.
struct EditorAppunti: NSViewRepresentable {
    let appunto: Appunto
    let comandi: ComandiTesto
    let cambia: (Data, String) -> Void

    func makeCoordinator() -> Coordinatore { Coordinatore(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let vista = VistaAppunti(frame: .zero)
        context.coordinator.segui(vista)
        vista.comandi = comandi
        vista.isRichText = true
        vista.importsGraphics = false
        vista.allowsUndo = true
        vista.usesFindBar = true
        vista.isIncrementalSearchingEnabled = true
        vista.drawsBackground = false
        vista.isAutomaticQuoteSubstitutionEnabled = false
        vista.isAutomaticDashSubstitutionEnabled = false
        vista.isContinuousSpellCheckingEnabled = true
        vista.textContainerInset = NSSize(width: 14, height: 14)
        vista.isVerticallyResizable = true
        vista.autoresizingMask = [.width]
        vista.textContainer?.widthTracksTextView = true
        vista.setAccessibilityLabel("Testo dell’appunto")
        let scorrimento = NSScrollView()
        scorrimento.hasVerticalScroller = true
        scorrimento.autohidesScrollers = true
        scorrimento.drawsBackground = false
        scorrimento.borderType = .noBorder
        scorrimento.documentView = vista
        comandi.vista = vista
        context.coordinator.carica(appunto, in: vista)
        return scorrimento
    }

    func updateNSView(_ scorrimento: NSScrollView, context: Context) {
        guard let vista = scorrimento.documentView as? VistaAppunti else { return }
        context.coordinator.genitore = self
        comandi.vista = vista
        // Ricarica solo se il testo è cambiato altrove, per esempio con «Aggiungi agli appunti».
        if context.coordinator.scritto != appunto.rtf || context.coordinator.id != appunto.id {
            context.coordinator.carica(appunto, in: vista)
        }
    }

    @MainActor
    final class Coordinatore: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var genitore: EditorAppunti
        private(set) var id: UUID?
        private(set) var scritto = Data()
        private weak var vista: NSTextView?
        /// Solo di questo appunto: annullare qui non tocca gli altri testi della finestra, e viceversa.
        private let annullamenti = UndoManager()

        init(_ genitore: EditorAppunti) { self.genitore = genitore }

        func segui(_ vista: NSTextView) {
            self.vista = vista
            vista.delegate = self
            vista.textStorage?.delegate = self
            // Quando si annulla o si ripristina la vista non chiama `textDidChange`, ma ciò che torna a
            // video va salvato lo stesso.
            for avviso in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(registra), name: avviso, object: annullamenti)
            }
        }

        func carica(_ appunto: Appunto, in vista: NSTextView) {
            id = appunto.id
            scritto = appunto.rtf
            let testo = appunto.contenuto
            vista.textStorage?.setAttributedString(testo)
            vista.typingAttributes = testo.length > 0
                ? vista.textStorage?.attributes(at: testo.length - 1, effectiveRange: nil) ?? [:] : FormatoAppunti.corpo
            annullamenti.removeAllActions()
        }

        func undoManager(for vista: NSTextView) -> UndoManager? { annullamenti }

        func textDidChange(_ notification: Notification) { registra() }

        @objc private func registra() {
            // Durante la composizione di un carattere accentato il testo non è ancora quello definitivo.
            guard let vista, !vista.hasMarkedText(), let deposito = vista.textStorage,
                  let rtf = deposito.rtf, rtf != scritto else { return }
            scritto = rtf
            genitore.cambia(rtf, deposito.string)
        }

        /// Ciò che entra da altri programmi, comunque arrivi, prende i colori dell'app.
        nonisolated func textStorage(_ deposito: NSTextStorage, willProcessEditing modifiche: NSTextStorageEditActions,
                                     range: NSRange, changeInLength: Int) {
            FormatoAppunti.adatta(deposito, in: range)
        }
    }
}

final class VistaAppunti: NSTextView {
    static let punto = "• "
    weak var comandi: ComandiTesto?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self,
              event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "b": comandi?.alterna(.boldFontMask)
        case "i": comandi?.alterna(.italicFontMask)
        case "u": comandi?.sottolinea()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func paste(_ sender: Any?) {
        if !incollaFormattato(da: .general) { super.paste(sender) }
    }

    /// Il testo formattato entra con gli elenchi già riscritti come quelli dell'app.
    /// - Returns: falso se c'è solo testo semplice, che prende lo stile del punto in cui si incolla.
    func incollaFormattato(da banco: NSPasteboard) -> Bool {
        guard banco.availableType(from: [.rtfd, .rtf, .html]) != nil,
              let testo = banco.readObjects(forClasses: [NSAttributedString.self])?.first as? NSAttributedString else { return false }
        insertText(FormatoAppunti.pulito(testo), replacementRange: selectedRange())
        return true
    }

    /// Negli elenchi la riga nuova riceve il suo punto. Una riga vuota chiude l'elenco.
    override func insertNewline(_ sender: Any?) {
        let testo = string as NSString
        let riga = testo.paragraphRange(for: selectedRange())
        let contenuto = testo.substring(with: riga).trimmingCharacters(in: .newlines)
        let punto = contenuto.prefix { $0 == " " } + Self.punto
        guard contenuto.hasPrefix(punto) else { return super.insertNewline(sender) }
        if contenuto == punto {
            insertText("", replacementRange: NSRange(location: riga.location, length: (contenuto as NSString).length))
        } else {
            insertText("\n" + punto, replacementRange: selectedRange())
        }
    }
}

/// I pulsanti di formattazione sopra l'editor.
struct BarraFormato: View {
    let comandi: ComandiTesto

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                ForEach(ComandiTesto.Paragrafo.allCases) { stile in Button(stile.rawValue) { comandi.applica(stile) } }
            } label: { Image(systemName: "textformat") }
                .menuStyle(.borderlessButton).fixedSize().help("Stile del paragrafo")
                .accessibilityLabel("Stile del paragrafo")
            pulsante("bold", "Grassetto (⌘B)") { comandi.alterna(.boldFontMask) }
            pulsante("italic", "Corsivo (⌘I)") { comandi.alterna(.italicFontMask) }
            pulsante("underline", "Sottolineato (⌘U)") { comandi.sottolinea() }
            pulsante("list.bullet", "Elenco puntato") { comandi.elenco() }
        }
    }

    private func pulsante(_ simbolo: String, _ nome: String, azione: @escaping () -> Void) -> some View {
        Button(action: azione) { Image(systemName: simbolo).frame(width: 26, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.borderless).help(nome).accessibilityLabel(nome)
    }
}
