import AppKit
import SQLForgeCore
import SwiftUI

/// L'editor SQL: colori, nomi suggeriti, scorciatoie e altezza che segue il testo.
struct EditorSQL: View {
    @ObservedObject var area: AreaLavoro
    var segnaposto = "Scrivi qui il comando SQL"
    var righeMinime = 4
    var righeMassime = 18
    /// Occupa tutto lo spazio disponibile, come nel simulatore.
    var elastico = false
    var esegui: () -> Void = {}
    var verifica: (() -> Void)?
    var quandoAttivo: () -> Void = {}

    @AppStorage("dimensioneEditor") private var dimensione = 14.0
    @State private var altezza: CGFloat = 0

    private var rigaAlta: CGFloat { ceil(dimensione * 1.22) + 3 }
    private var minima: CGFloat { rigaAlta * CGFloat(righeMinime) + 24 }
    private var massima: CGFloat { rigaAlta * CGFloat(righeMassime) + 24 }

    var body: some View {
        TestoSQL(
            area: area, testo: $area.testo, selezione: $area.selezione, altezza: $altezza, scorre: elastico || altezza > massima, dimensione: dimensione,
            errore: intervalloErrore, nomi: nomi, etichetta: "Editor SQL per \(area.id)",
            esegui: esegui, verifica: verifica, quandoAttivo: quandoAttivo)
        // Senza un minimo uguale all'altezza scelta, SwiftUI lo schiaccia quando nella scheda compaiono altri testi.
        .frame(minHeight: elastico ? minima : altezzaScelta, idealHeight: elastico ? nil : altezzaScelta,
               maxHeight: elastico ? .infinity : altezzaScelta)
        .overlay(alignment: .topLeading) {
            if area.testo.isEmpty {
                Text(segnaposto)
                    .font(.system(size: dimensione, design: .monospaced))
                    .foregroundStyle(Color(nsColor: Colori.Editor.commento))
                    .padding(.leading, 17).padding(.top, 12)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
    }

    private var altezzaScelta: CGFloat { min(max(altezza, minima), massima) }

    /// L'errore va evidenziato solo finché il testo è quello che l'ha prodotto.
    private var intervalloErrore: NSRange? {
        guard let intervallo = area.errore?.intervallo, let eseguito = area.eseguito else { return nil }
        // Lo stesso comando può comparire più volte: conta quello eseguito.
        let ora = area.testo as NSString
        let brano = NSRange(location: eseguito.inizio, length: (eseguito.testo as NSString).length)
        guard NSMaxRange(brano) <= ora.length, ora.substring(with: brano) == eseguito.testo else { return nil }
        let relativo = NSRange(intervallo, in: eseguito.testo)
        return NSRange(location: brano.location + relativo.location, length: relativo.length)
    }

    /// Tabelle e campi dell'archivio attivo, da proporre durante la scrittura.
    private var nomi: [String] {
        guard let scenario = area.scenario else { return [] }
        return Array(Set(scenario.tabelle.map(\.nome) + scenario.tabelle.flatMap(\.campi))).sorted()
    }
}

extension NSTextView {
    /// In SQL gli apici devono restare dritti e le parole come sono state scritte.
    func lasciaIlTestoComeScritto() {
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        // Con questi due basta uno spazio per accettare la parola, o il risultato, che macOS propone.
        if #available(macOS 14, *) { inlinePredictionType = .no }
        if #available(macOS 15, *) { mathExpressionCompletionType = .no }
    }
}

private struct TestoSQL: NSViewRepresentable {
    let area: AreaLavoro
    @Binding var testo: String
    @Binding var selezione: Brano?
    @Binding var altezza: CGFloat
    /// Il testo non ci sta tutto: solo allora serve la barra, che dove è sempre visibile toglie spazio alle righe.
    let scorre: Bool
    let dimensione: CGFloat
    let errore: NSRange?
    let nomi: [String]
    let etichetta: String
    let esegui: () -> Void
    let verifica: (() -> Void)?
    let quandoAttivo: () -> Void

    func makeCoordinator() -> Coordinatore { Coordinatore(self) }

    func makeNSView(context: Context) -> ScorrimentoEditor {
        let scorrimento = ScorrimentoEditor()
        scorrimento.autohidesScrollers = true
        scorrimento.drawsBackground = true
        scorrimento.backgroundColor = Colori.Editor.sfondo
        scorrimento.borderType = .noBorder

        let vista = VistaTestoSQL(frame: .zero)
        context.coordinator.segui(vista)
        vista.isRichText = false
        vista.importsGraphics = false
        vista.allowsUndo = true
        vista.drawsBackground = true
        vista.backgroundColor = Colori.Editor.sfondo
        vista.insertionPointColor = .white
        vista.selectedTextAttributes = [.backgroundColor: Colori.Editor.selezione]
        vista.lasciaIlTestoComeScritto()
        vista.isContinuousSpellCheckingEnabled = false
        vista.isGrammarCheckingEnabled = false
        vista.isAutomaticLinkDetectionEnabled = false
        vista.isAutomaticDataDetectionEnabled = false
        vista.isAutomaticTextCompletionEnabled = false
        vista.textContainerInset = NSSize(width: 12, height: 12)
        vista.isVerticallyResizable = true
        vista.isHorizontallyResizable = false
        vista.autoresizingMask = [.width]
        vista.textContainer?.widthTracksTextView = true
        vista.setAccessibilityLabel(etichetta)
        scorrimento.documentView = vista
        return scorrimento
    }

    func updateNSView(_ scorrimento: ScorrimentoEditor, context: Context) {
        context.coordinator.genitore = self
        guard let vista = scorrimento.documentView as? VistaTestoSQL else { return }
        if scorrimento.hasVerticalScroller != scorre { scorrimento.hasVerticalScroller = scorre }
        area.vistaTesto = vista
        vista.esegui = esegui
        vista.verifica = verifica
        vista.quandoAttivo = quandoAttivo
        vista.nomi = nomi
        vista.typingAttributes = EvidenziatoreSQL.attributi(dimensione)
        // Mentre si compone una lettera accentata il testo è provvisorio: riscriverlo la sposterebbe.
        if vista.string != testo, !vista.hasMarkedText() {
            vista.string = testo
            context.coordinator.annullamenti.removeAllActions()
            context.coordinator.colora()
        } else if context.coordinator.dimensioneApplicata != dimensione {
            context.coordinator.colora()
        }
        context.coordinator.segna(errore)
        context.coordinator.misura()
    }

    @MainActor
    final class Coordinatore: NSObject, NSTextViewDelegate {
        var genitore: TestoSQL
        private(set) weak var vista: VistaTestoSQL?
        var dimensioneApplicata: CGFloat = 0
        private var erroreSegnato: NSRange?
        /// Solo di questo editor: in una pagina ce ne sono diversi, e ⌘Z non deve toccare gli altri.
        let annullamenti = UndoManager()

        init(_ genitore: TestoSQL) { self.genitore = genitore }

        func segui(_ vista: VistaTestoSQL) {
            self.vista = vista
            vista.delegate = self
            vista.quandoCambiaLarghezza = { [weak self] in self?.misura() }
            for avviso in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(registra), name: avviso, object: annullamenti)
            }
        }

        func undoManager(for vista: NSTextView) -> UndoManager? { annullamenti }

        func textDidChange(_ notification: Notification) { registra() }

        @objc private func registra() {
            guard let vista else { return }
            // Durante la composizione di un carattere accentato non si tocca il testo.
            guard !vista.hasMarkedText() else { return }
            colora()
            genitore.testo = vista.string
            misura()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            // La selezione si legge al momento di comunicarla: scrivendo sopra un testo selezionato
            // cambia due volte di seguito e conta solo l'ultima.
            DispatchQueue.main.async { self.comunicaSelezione() }
        }

        private func comunicaSelezione() {
            guard let vista else { return }
            let intervallo = vista.selectedRange()
            let parte = (vista.string as NSString).substring(with: intervallo)
            let nuova = parte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : Brano(testo: parte, inizio: intervallo.location)
            if nuova != genitore.selezione { genitore.selezione = nuova }
        }

        func textView(_ textView: NSTextView, completions parole: [String], forPartialWordRange intervallo: NSRange,
                      indexOfSelectedItem indice: UnsafeMutablePointer<Int>?) -> [String] {
            let parte = (textView.string as NSString).substring(with: intervallo).lowercased()
            guard !parte.isEmpty else { return [] }
            let chiavi = ["SELECT", "FROM", "WHERE", "GROUP BY", "ORDER BY", "HAVING", "LIMIT", "JOIN", "LEFT JOIN",
                          "DISTINCT", "COUNT", "SUM", "AVG", "MIN", "MAX", "ROUND", "COALESCE", "CASE", "WHEN",
                          "THEN", "ELSE", "END", "BETWEEN", "LIKE", "IS NULL", "IS NOT NULL", "EXISTS", "UNION",
                          "EXCEPT", "INSERT INTO", "VALUES", "UPDATE", "SET", "DELETE FROM", "BEGIN", "COMMIT",
                          "ROLLBACK", "CREATE TABLE", "CREATE VIEW", "CREATE INDEX", "PARTITION BY", "ROW_NUMBER"]
            return genitore.nomi.filter { $0.hasPrefix(parte) } + chiavi.filter { $0.lowercased().hasPrefix(parte) }
        }

        func colora() {
            guard let vista, let deposito = vista.textStorage else { return }
            let selezione = vista.selectedRanges
            EvidenziatoreSQL.colora(deposito, dimensione: genitore.dimensione)
            vista.selectedRanges = selezione
            dimensioneApplicata = genitore.dimensione
            erroreSegnato = nil
        }

        func segna(_ intervallo: NSRange?) {
            guard intervallo != erroreSegnato, let deposito = vista?.textStorage else { return }
            let tutto = NSRange(location: 0, length: deposito.length)
            deposito.removeAttribute(.underlineStyle, range: tutto)
            deposito.removeAttribute(.underlineColor, range: tutto)
            if let intervallo, NSMaxRange(intervallo) <= deposito.length {
                let stile = NSUnderlineStyle.thick.rawValue | NSUnderlineStyle.patternDot.rawValue
                deposito.addAttributes([.underlineStyle: stile, .underlineColor: Colori.Editor.sospetto], range: intervallo)
            }
            erroreSegnato = intervallo
        }

        func misura() {
            guard let vista, let contenitore = vista.textContainer, let disposizione = vista.layoutManager else { return }
            disposizione.ensureLayout(for: contenitore)
            let nuova = ceil(disposizione.usedRect(for: contenitore).height) + vista.textContainerInset.height * 2
            guard abs(nuova - genitore.altezza) > 0.5 else { return }
            DispatchQueue.main.async { self.genitore.altezza = nuova }
        }
    }
}

/// Lascia scorrere la pagina quando il testo dell'editor è già tutto visibile.
final class ScorrimentoEditor: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        let contenuto = documentView?.frame.height ?? 0
        if contenuto <= contentView.bounds.height + 1 {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

final class VistaTestoSQL: NSTextView {
    var esegui: () -> Void = {}
    var verifica: (() -> Void)?
    var quandoAttivo: () -> Void = {}
    /// In una finestra più stretta le righe lunghe vanno a capo, e il testo diventa più alto.
    var quandoCambiaLarghezza: () -> Void = {}
    var nomi: [String] = []

    override func setFrameSize(_ nuova: NSSize) {
        let prima = frame.width
        super.setFrameSize(nuova)
        if frame.width != prima { quandoCambiaLarghezza() }
    }

    override func becomeFirstResponder() -> Bool {
        let accettato = super.becomeFirstResponder()
        if accettato { DispatchQueue.main.async { self.quandoAttivo() } }
        return accettato
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let invio = event.keyCode == 36 || event.keyCode == 76
        guard window?.firstResponder === self, invio, event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        if event.modifierFlags.contains(.shift) {
            guard let verifica else { return true }
            verifica()
        } else {
            esegui()
        }
        return true
    }

    /// Il tasto Tab rientra di due spazi. Con ⌃Tab si passa al controllo successivo.
    override func insertTab(_ sender: Any?) { insertText("  ", replacementRange: selectedRange()) }

    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(self) }

    /// La nuova riga riprende il rientro di quella precedente.
    override func insertNewline(_ sender: Any?) {
        let testo = string as NSString
        let riga = testo.lineRange(for: NSRange(location: selectedRange().location, length: 0))
        let rientro = testo.substring(with: riga).prefix { $0 == " " || $0 == "\t" }
        insertText("\n" + rientro, replacementRange: selectedRange())
    }

    /// Da altri programmi arriva solo il testo, senza stili né virgolette sostituite.
    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Taglia", action: #selector(cut(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Copia", action: #selector(copy(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Incolla", action: #selector(paste(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Completa il nome", action: #selector(complete(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Seleziona tutto", action: #selector(selectAll(_:)), keyEquivalent: "")
        return menu
    }
}
