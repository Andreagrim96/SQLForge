import AppKit
import Foundation
@testable import SQLForgeCore
@testable import SQLForgeUI
import SwiftUI
import Testing

@MainActor
@Suite("Editor")
struct EditorTests {
    @Test("Parole chiave, testi, numeri e commenti hanno colori diversi")
    func colori() {
        let sql = "SELECT nome, 'FROM' FROM clienti WHERE id = 12 -- SELECT"
        let deposito = NSTextStorage(string: sql, attributes: EvidenziatoreSQL.attributi(14))
        EvidenziatoreSQL.colora(deposito, dimensione: 14)
        func colore(_ parte: String, _ quale: Int = 0) -> NSColor? {
            var posizione = sql.startIndex, trovata = sql.range(of: parte)!
            for _ in 0..<quale { posizione = trovata.upperBound; trovata = sql.range(of: parte, range: posizione..<sql.endIndex)! }
            return deposito.attribute(.foregroundColor, at: sql.utf16.distance(from: sql.startIndex, to: trovata.lowerBound),
                                      effectiveRange: nil) as? NSColor
        }
        #expect(colore("SELECT") == Colori.Editor.parola)
        #expect(colore("nome") == Colori.Editor.testo)
        #expect(colore("FROM") == Colori.Editor.stringa)
        #expect(colore("FROM", 1) == Colori.Editor.parola)
        #expect(colore("12") == Colori.Editor.numero)
        #expect(colore("SELECT", 1) == Colori.Editor.commento)
        #expect(deposito.string == sql)
    }

    /// Mette l'editor in una finestra mai mostrata: così esiste davvero, senza comparire sullo schermo.
    private func aperta(_ aree: [AreaLavoro]) -> NSWindow {
        let finestra = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        finestra.isReleasedWhenClosed = false
        finestra.contentView = NSHostingView(rootView: VStack { ForEach(aree) { EditorSQL(area: $0) } })
        finestra.contentView?.layoutSubtreeIfNeeded()
        return finestra
    }

    /// Come da tastiera: ogni chiamata è un passo a sé per «Annulla».
    private func scrivi(_ testo: String, _ area: AreaLavoro) async throws {
        let vista = try #require(area.vistaTesto)
        vista.window?.makeFirstResponder(vista)
        vista.breakUndoCoalescing()
        vista.insertText(testo, replacementRange: NSRange(location: 0, length: (vista.string as NSString).length))
        try await Task.sleep(nanoseconds: 50_000_000)
    }

    @Test("Annullare in un editor SQL non tocca gli altri della stessa pagina")
    func editorIndipendenti() async throws {
        let modello = try CartellaProvvisoria().modello()
        let aree = ["E01.1", "E01.2"].map { AreaLavoro(id: $0, database: "negozio", politica: .lettura, corso: modello.corso) }
        let finestra = aperta(aree)
        try await scrivi("SELECT nome FROM prodotti;", aree[0])
        try await scrivi("SELECT 1;", aree[1])
        for _ in 0..<5 { aree[1].vistaTesto?.undoManager?.undo() }
        #expect(aree[1].testo.isEmpty)
        #expect(aree[0].testo == "SELECT nome FROM prodotti;")
        aree[1].vistaTesto?.undoManager?.redo()
        #expect(aree[1].testo == "SELECT 1;", "anche ciò che si ripristina è salvato")
        finestra.contentView = nil
    }

    @Test("Una lettera accentata con il tasto morto prende il posto della parola selezionata")
    func tastoMorto() async throws {
        let modello = try CartellaProvvisoria().modello()
        let area = AreaLavoro(id: "E01.1", database: "negozio", politica: .lettura, corso: modello.corso), finestra = aperta([area])
        try await scrivi("SELECT 'caff' AS x", area)
        let vista = try #require(area.vistaTesto), ovunque = NSRange(location: NSNotFound, length: 0)
        vista.setSelectedRange(NSRange(location: 8, length: 4))
        try await Task.sleep(nanoseconds: 50_000_000)
        vista.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: ovunque)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(area.testo == "SELECT 'caff' AS x", "la lettera provvisoria non è ancora testo")
        vista.insertText("é", replacementRange: ovunque)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(vista.string == "SELECT 'é' AS x" && area.testo == vista.string)
        finestra.contentView = nil
    }

    @Test("L’errore è segnato nel comando eseguito, non in una sua copia più in alto")
    func erroreNellaSelezione() async throws {
        let modello = try CartellaProvvisoria().modello()
        let area = AreaLavoro(id: "prova", database: "negozio", politica: .laboratorio, corso: modello.corso), finestra = aperta([area])
        try await scrivi("SELECT nom FROM clienti;\nSELECT 1;\nSELECT nom FROM clienti;", area)
        let vista = try #require(area.vistaTesto), testo = vista.string as NSString
        func segnato() -> NSRange? {
            var trovato: NSRange?
            vista.textStorage?.enumerateAttribute(.underlineStyle, in: NSRange(location: 0, length: testo.length)) { valore, dove, _ in
                if valore != nil { trovato = dove }
            }
            return trovato
        }
        vista.setSelectedRange(testo.range(of: "SELECT nom FROM clienti;", options: .backwards))
        try await attendi("la selezione arriva all’app") { area.selezione != nil }
        try await area.eseguiEAspetta()
        try await attendi("l’errore è segnato") { segnato() != nil }
        #expect(segnato() == testo.range(of: "nom", options: .backwards))
        #expect(area.errore?.riga == 3)
        finestra.contentView = nil
    }

    @Test("La cronologia riporta il comando nel suo archivio, e «Annulla» il testo che c’era")
    func cronologia() async throws {
        let modello = try CartellaProvvisoria().modello()
        let area = modello.simulatore, finestra = aperta([area])
        func annulla() async throws {
            area.vistaTesto?.undoManager?.undo()
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        try await scrivi("SELECT 1 -- da finire", area)
        modello.riprendi(ComandoEseguito(archivio: "negozio", sql: "SELECT 2;", riuscito: true))
        #expect(area.testo == "SELECT 2;")
        try await annulla()
        #expect(area.testo == "SELECT 1 -- da finire")

        modello.riprendi(ComandoEseguito(archivio: "biblioteca", sql: "SELECT * FROM libri;", riuscito: true))
        #expect(area.database == "biblioteca" && area.testo == "SELECT * FROM libri;")
        for _ in 0..<3 { try await annulla() }
        #expect(area.testo.isEmpty, "si torna alla bozza della Biblioteca, non a quella del Negozio: \(area.testo)")
        #expect(modello.progressi.simulatore.bozze["negozio"] == "SELECT 1 -- da finire")

        modello.apriNelSimulatore(ProgressoSimulatore.vuoto, .iniziale)
        #expect(area.database == nil && area.testo.isEmpty && area.struttura().isEmpty)
        modello.apriNelSimulatore("negozio", .iniziale)
        #expect(area.testo == "SELECT 1 -- da finire" && area.vistaTesto?.string == area.testo)
        try await annulla()
        #expect(area.testo == "SELECT 1 -- da finire")
        finestra.contentView = nil
    }

    private func vista(_ testo: String) -> (VistaAppunti, ComandiTesto) {
        let vista = VistaAppunti(frame: NSRect(x: 0, y: 0, width: 400, height: 300)), comandi = ComandiTesto()
        vista.isRichText = true
        vista.comandi = comandi
        comandi.vista = vista
        vista.textStorage?.setAttributedString(NSAttributedString(string: testo, attributes: FormatoAppunti.corpo))
        return (vista, comandi)
    }

    private func grassetto(_ vista: NSTextView, _ posizione: Int) -> Bool {
        (vista.textStorage?.attribute(.font, at: posizione, effectiveRange: nil) as? NSFont)
            .map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false
    }

    @Test("L’elenco puntato si mette e si toglie senza toccare gli stili")
    func elenco() {
        let (vista, comandi) = vista("uno\ndue\ntre")
        vista.setSelectedRange(NSRange(location: 0, length: 3))
        comandi.alterna(.boldFontMask)
        vista.setSelectedRange(NSRange(location: 0, length: 11))
        comandi.elenco()
        #expect(vista.string == "• uno\n• due\n• tre")
        #expect([0, 2, 8].map { grassetto(vista, $0) } == [false, true, false])
        vista.setSelectedRange(NSRange(location: 0, length: (vista.string as NSString).length))
        comandi.elenco()
        #expect(vista.string == "uno\ndue\ntre")
        #expect(grassetto(vista, 0) && !grassetto(vista, 4))
    }

    @Test("Una selezione già in parte puntata riceve un solo punto per riga")
    func elencoMisto() {
        let (vista, comandi) = vista("• uno\ndue")
        vista.setSelectedRange(NSRange(location: 0, length: 9))
        comandi.elenco()
        #expect(vista.string == "• uno\n• due")
    }

    @Test("A capo in un elenco crea la voce seguente, due volte lo chiude")
    func aCapo() {
        let (vista, _) = vista("• uno")
        vista.setSelectedRange(NSRange(location: 5, length: 0))
        vista.insertNewline(nil)
        #expect(vista.string == "• uno\n• ")
        vista.insertNewline(nil)
        #expect(vista.string == "• uno\n")
    }

    @Test("Annullando e ripristinando si salva ciò che torna a video")
    func annulla() async throws {
        var salvati: [String] = []
        let editor = EditorAppunti(appunto: Appunto(titolo: ""), comandi: ComandiTesto()) { _, testo in salvati.append(testo) }
        let coordinatore = editor.makeCoordinator(), vista = VistaAppunti(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        vista.isRichText = true
        vista.allowsUndo = true
        coordinatore.segui(vista)
        vista.insertText("Appunto prezioso", replacementRange: NSRange(location: 0, length: 0))
        vista.breakUndoCoalescing()
        // Ogni giro del ciclo degli eventi è un passo da annullare.
        try await Task.sleep(nanoseconds: 50_000_000)
        vista.insertText("", replacementRange: NSRange(location: 0, length: 16))
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(salvati == ["Appunto prezioso", ""])
        vista.undoManager?.undo()
        #expect(vista.string == "Appunto prezioso" && salvati.last == "Appunto prezioso")
        vista.undoManager?.redo()
        #expect(vista.string.isEmpty && salvati.last == "")
    }

    private static let incollato = """
        <p style="color:black;background:yellow">Ordine:</p><ol><li>FROM e JOIN</li><li>WHERE</li></ol>
        <ul><li>uno<ul><li>dentro</li></ul></li><li>due</li></ul>
        <table><tr><td bgcolor="#ffffff">cella</td></tr></table>
        """

    @Test("Gli elenchi incollati diventano testo e i colori seguono l’aspetto dell’app")
    func incolla() throws {
        let banco = NSPasteboard.withUniqueName()
        defer { banco.releaseGlobally() }
        banco.setString(Self.incollato, forType: .html)
        var salvato = Appunto(titolo: "")
        let editor = EditorAppunti(appunto: salvato, comandi: ComandiTesto()) { rtf, testo in (salvato.rtf, salvato.testo) = (rtf, testo) }
        let coordinatore = editor.makeCoordinator(), vista = VistaAppunti(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        vista.isRichText = true
        coordinatore.segui(vista)
        #expect(vista.incollaFormattato(da: banco))
        vista.insertText("poi scrivo", replacementRange: vista.selectedRange())
        let atteso = ["Ordine:", "1. FROM e JOIN", "2. WHERE", "• uno", "    • dentro", "• due", "cella"]
        #expect(vista.string.split(separator: "\n").map(String.init).prefix(7) == atteso[...], "\(vista.string)")
        #expect(salvato.contenuto.string == vista.string, "riaperto, l’appunto è lo stesso")

        let deposito = try #require(vista.textStorage)
        deposito.enumerateAttributes(in: NSRange(location: 0, length: deposito.length)) { attributi, dove, _ in
            #expect(attributi[.foregroundColor] as? NSColor == .textColor && attributi[.backgroundColor] == nil, "\(dove)")
            for cella in (attributi[.paragraphStyle] as? NSParagraphStyle)?.textBlocks ?? [] { #expect(cella.backgroundColor == nil) }
        }
        #expect(vista.typingAttributes[.foregroundColor] as? NSColor == .textColor)
        banco.clearContents()
        banco.setString("solo testo", forType: .string)
        #expect(!vista.incollaFormattato(da: banco), "il testo semplice prende lo stile del punto in cui si incolla")
    }

    @Test("Un appunto conserva grassetto e carattere del codice dopo il salvataggio")
    func formatoRTF() throws {
        let testo = NSMutableAttributedString(string: "Nota\n", attributes: FormatoAppunti.titolo)
        testo.append(NSAttributedString(string: "SELECT 1;", attributes: FormatoAppunti.codice))
        var appunto = Appunto(titolo: "Prova", lezione: nil)
        appunto.rtf = try #require(testo.rtf)
        let riletto = appunto.contenuto
        #expect(riletto.string == testo.string)
        let codice = riletto.attribute(.font, at: 7, effectiveRange: nil) as? NSFont
        #expect(codice?.isFixedPitch == true)
        #expect((riletto.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 18)
    }

    @Test("Le tabelle negli appunti restano allineate e dicono quante righe mancano")
    func griglia() {
        let righe: [[ValoreSQL]] = (1...40).map { [.intero(Int64($0)), .testo("nome \($0)")] }
        let testo = FormatoAppunti.griglia(Tabella(colonne: ["id", "nome"], righe: righe), righe: 3)
        #expect(testo == "id  nome\n──  ──────\n1   nome 1\n2   nome 2\n3   nome 3\n… 40 righe in tutto")
    }
}
