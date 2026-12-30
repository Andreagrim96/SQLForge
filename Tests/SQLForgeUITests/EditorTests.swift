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

    /// «citta» diventava «città», «qta» «eta», -- un trattino lungo, e i comandi copiati dagli appunti non funzionavano.
    @Test("Né l’editor SQL né gli appunti lasciano a macOS la libertà di riscrivere le parole")
    func testoComeScritto() async throws {
        let cartella = try CartellaProvvisoria(), modello = cartella.modello()
        let area = AreaLavoro(id: "E01.1", database: "negozio", politica: .lettura, corso: modello.corso), finestra = aperta([area])
        let (foglio, appunto) = try await appunto(modello)
        for vista in [try #require(area.vistaTesto), appunto] {
            #expect(!vista.isAutomaticQuoteSubstitutionEnabled && !vista.isAutomaticDashSubstitutionEnabled)
            #expect(!vista.isAutomaticTextReplacementEnabled && !vista.isAutomaticSpellingCorrectionEnabled)
            if #available(macOS 14, *) { #expect(vista.inlinePredictionType == .no) }
            if #available(macOS 15, *) { #expect(vista.mathExpressionCompletionType == .no) }
        }
        #expect(appunto.isContinuousSpellCheckingEnabled, "gli errori restano sottolineati")
        (finestra.contentView, foglio.contentView) = (nil, nil)
    }

    /// La pagina degli appunti con dentro un appunto vuoto, in una finestra mai mostrata.
    private func appunto(_ modello: ModelloApp) async throws -> (NSWindow, VistaAppunti) {
        modello.appuntoAperto = modello.nuovoAppunto(titolo: "")
        let finestra = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
        finestra.isReleasedWhenClosed = false
        finestra.contentView = NSHostingView(rootView: PaginaAppunti(corso: try #require(modello.corso)).environmentObject(modello))
        finestra.contentView?.layoutSubtreeIfNeeded()
        try await attendi("la pagina degli appunti è pronta") { trova(VistaAppunti.self, in: finestra.contentView) != nil }
        let vista = try #require(trova(VistaAppunti.self, in: finestra.contentView))
        finestra.makeFirstResponder(vista)
        return (finestra, vista)
    }

    @Test("Scrivere il titolo subito dopo il testo non toglie «Annulla» al testo")
    func titoloSubitoDopo() async throws {
        let cartella = try CartellaProvvisoria(), modello = cartella.modello()
        let (finestra, vista) = try await appunto(modello)
        vista.insertText("prima riga", replacementRange: vista.selectedRange())
        try await Task.sleep(nanoseconds: 50_000_000)
        let titolo = try #require(trova(NSTextField.self, in: finestra.contentView) { $0.placeholderString == "Titolo" })
        finestra.makeFirstResponder(titolo)
        (titolo.currentEditor() as? NSTextView)?.insertText("JOIN", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await attendi("il titolo arriva all’appunto") { modello.appunti.first?.titolo == "JOIN" }
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(vista.string == "prima riga" && modello.appunti.first?.testo == vista.string)
        #expect(vista.selectedRange().location == 10, "il cursore resta dov’era")
        vista.undoManager?.undo()
        #expect(vista.string.isEmpty)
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

    @Test("Con «Elenco puntato» il cursore resta davanti alla stessa lettera", arguments: [
        ("uno\ndue\ntre", NSRange(location: 6, length: 0), "uno\n• due\ntre", NSRange(location: 8, length: 0)),
        ("uno\n\ntre", NSRange(location: 4, length: 0), "uno\n• \ntre", NSRange(location: 6, length: 0)),
        ("", NSRange(location: 0, length: 0), "• ", NSRange(location: 2, length: 0)),
        ("uno\ndue\ntre", NSRange(location: 1, length: 5), "• uno\n• due\ntre", NSRange(location: 3, length: 7)),
        ("• uno\ndue", NSRange(location: 3, length: 4), "• uno\n• due", NSRange(location: 3, length: 6)),
        ("• uno\n• due", NSRange(location: 1, length: 8), "uno\ndue", NSRange(location: 0, length: 5)),
    ])
    func cursoreNellElenco(_ prima: String, _ scelta: NSRange, _ dopo: String, _ resta: NSRange) {
        let (vista, comandi) = vista(prima)
        vista.setSelectedRange(scelta)
        comandi.elenco()
        #expect(vista.string == dopo && vista.selectedRange() == resta, "\(vista.string.debugDescription) \(vista.selectedRange())")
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

    @Test("A capo in mezzo a un elenco non raddoppia il punto", arguments: [
        ("• uno\n• due", NSRange(location: 6, length: 0), "• uno\n\n• due", 7),
        ("• uno\n• due", NSRange(location: 7, length: 0), "• uno\n\n• due", 8),
        ("• uno\n• due", NSRange(location: 8, length: 0), "• uno\n• \n• due", 11),
        ("• uno\n• due", NSRange(location: 9, length: 0), "• uno\n• d\n• ue", 12),
        ("  • uno", NSRange(location: 0, length: 0), "\n  • uno", 1),
        ("  • uno", NSRange(location: 7, length: 0), "  • uno\n  • ", 12),
        ("• uno\n• due", NSRange(location: 0, length: 11), "\n", 1),
        ("• uno\n• due", NSRange(location: 3, length: 6), "• u\n• ue", 6),
        // La selezione finisce prima del testo della voce seguente, o dentro il suo punto.
        ("• uno\n• due", NSRange(location: 3, length: 3), "• u\n• due", 6),
        ("• uno\n• due", NSRange(location: 3, length: 4), "• u\n• due", 6),
        ("• uno\n• due", NSRange(location: 5, length: 1), "• uno\n• due", 8),
        ("• uno\n  • due", NSRange(location: 3, length: 5), "• u\n• due", 6),
        ("• uno\ndue", NSRange(location: 3, length: 3), "• u\n• due", 6),
    ])
    func aCapoNelMezzo(_ prima: String, _ scelta: NSRange, _ dopo: String, _ cursore: Int) {
        let (vista, _) = vista(prima)
        vista.setSelectedRange(scelta)
        vista.insertNewline(nil)
        #expect(vista.string == dopo && vista.selectedRange() == NSRange(location: cursore, length: 0),
                "\(vista.string.debugDescription) \(vista.selectedRange())")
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

    private func dimensioni(_ vista: NSTextView) -> [String: CGFloat] {
        var trovate: [String: CGFloat] = [:]
        vista.textStorage?.enumerateAttribute(.font, in: NSRange(location: 0, length: vista.textStorage?.length ?? 0)) { carattere, dove, _ in
            let testo = (vista.string as NSString).substring(with: dove).trimmingCharacters(in: .whitespacesAndNewlines)
            if !testo.isEmpty { trovate[testo] = (carattere as? NSFont)?.pointSize }
        }
        return trovate
    }

    /// AppKit darebbe al testo la dimensione del punto in cui arriva: titoli piccoli e codice grande.
    @Test("Tagliare, incollare e mettere in elenco non cambiano la dimensione dei caratteri")
    func dimensioniConservate() throws {
        let (vista, comandi) = vista("")
        let brano = NSMutableAttributedString(string: "Titolo\n", attributes: FormatoAppunti.titolo)
        brano.append(NSAttributedString(string: "testo\n", attributes: FormatoAppunti.corpo))
        brano.append(NSAttributedString(string: "SELECT 1;", attributes: FormatoAppunti.codice))
        vista.textStorage?.setAttributedString(brano)
        let prima = dimensioni(vista)
        #expect(Set(prima.values).count == 3, "\(prima)")

        let banco = NSPasteboard.withUniqueName()
        defer { banco.releaseGlobally() }
        banco.setData(brano.rtf, forType: .rtf)
        for punto in [0, 9, brano.length] {
            vista.textStorage?.setAttributedString(brano)
            vista.setSelectedRange(NSRange(location: 0, length: brano.length))
            vista.delete(nil)
            vista.typingAttributes = punto == 0 ? FormatoAppunti.corpo : punto == 9 ? FormatoAppunti.codice : FormatoAppunti.titolo
            let scritto = vista.typingAttributes[.font] as? NSFont
            #expect(vista.readSelection(from: banco))
            #expect(dimensioni(vista) == prima)
            #expect(vista.typingAttributes[.font] as? NSFont == scritto, "chi continua a scrivere conserva il suo stile")
        }
        vista.textStorage?.setAttributedString(brano)
        vista.setSelectedRange(NSRange(location: 0, length: brano.length))
        comandi.elenco()
        #expect(vista.string == "• Titolo\n• testo\n• SELECT 1;")
        comandi.elenco()
        #expect(vista.string == brano.string && dimensioni(vista) == prima)
    }

    @Test("Un elenco che comincia da 3, o diviso da un comando, conserva i suoi numeri", arguments: [
        ("<ol start=\"3\"><li>terzo</li><li>quarto</li></ol>", ["3. terzo", "4. quarto"]),
        ("<ol><li>uno</li></ol><pre>SELECT 1;</pre><ol start=\"2\"><li>due</li></ol>", ["1. uno", "SELECT 1;", "2. due"]),
        ("<ol start=\"0\"><li>uno</li><li>due</li></ol>", ["0. uno", "1. due"]),
    ])
    func numeriDegliElenchi(_ html: String, _ attese: [String]) throws {
        let banco = NSPasteboard.withUniqueName()
        defer { banco.releaseGlobally() }
        banco.setString(html, forType: .html)
        let (vista, _) = vista("")
        #expect(vista.readSelection(from: banco))
        #expect(vista.string.split(separator: "\n").map(String.init) == attese, "\(vista.string)")
        // Riaperto dal file salvato, i numeri sono ancora quelli.
        var salvato = Appunto(titolo: "")
        salvato.rtf = try #require(vista.textStorage?.rtf)
        #expect(salvato.contenuto.string == vista.string)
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
        #expect(vista.readSelection(from: banco))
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
    }

    @Test("Il testo semplice prende lo stile del punto in cui si incolla")
    func incollaSemplice() throws {
        let banco = NSPasteboard.withUniqueName()
        defer { banco.releaseGlobally() }
        banco.setString("<b>LIMIT</b> 5", forType: .html)
        banco.setString("LIMIT 5", forType: .string)
        let (vista, _) = vista("")
        vista.typingAttributes = FormatoAppunti.codice
        // «Incolla e adegua lo stile» chiede il testo semplice anche quando ce n'è uno formattato.
        #expect(vista.readSelection(from: banco, type: .string))
        #expect(vista.string == "LIMIT 5" && !grassetto(vista, 0))
        #expect((vista.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.isFixedPitch == true)
        #expect(vista.readSelection(from: banco) && vista.string.hasPrefix("LIMIT 5LIMIT 5") && grassetto(vista, 7))
    }

    /// Le pagine copiate da un browser portano con sé gli indirizzi delle immagini, e non sempre la codifica.
    @Test("Una pagina web si incolla con gli accenti giusti e senza chiedere nulla in rete", arguments: [
        ("", String.Encoding.utf8), ("<meta charset=\"iso-8859-1\">", .utf8), ("<meta charset=\"utf-8\">", .utf8),
        ("", .utf16), ("", .windowsCP1252),
    ])
    func incollaPagina(_ intestazione: String, _ codifica: String.Encoding) throws {
        let sito = try SitoMuto()
        let pagina = """
            \(intestazione)<link rel="stylesheet" href="\(sito.indirizzo)/stile.css"><style>@import url("\(sito.indirizzo)/altro.css");</style>
            <p style="background-image:url(\(sito.indirizzo)/sfondo.png)">Città: è <b>più</b> l’<img src="\(sito.indirizzo)/foto.png">ultima</p>
            """
        let banco = NSPasteboard.withUniqueName()
        defer { banco.releaseGlobally() }
        banco.setData(pagina.data(using: codifica), forType: .html)
        let (vista, _) = vista("")
        #expect(vista.readSelection(from: banco))
        #expect(vista.string.trimmingCharacters(in: .newlines) == "Città: è più l’ultima")
        #expect(!sito.contattato, "ha chiesto \(sito.indirizzo)")
    }

    /// Dove una pagina può nascondere un indirizzo. `@` è il sito, che non risponde mai.
    private static let richieste = [
        "<img src=@/a.png>", "<IMG alt='a>b' SRC='@/a.png'>", "<img alt=\"senza fine src=x> <b title=\" src=@/a.png>", "<img srcset=\"@/a.png 1x\">",
        "<picture><source srcset='@/a.png'><img></picture>", "<input type=image src=@/a.png>", "<table background=\"@/a.png\"><tr><td>x</table>",
        "<body background=@/a.png>", "<iframe src=\"@/a.html\"></iframe>", "<object data=\"@/a.svg\"></object>", "<embed src=\"@/a.svg\">",
        "<video poster=\"@/a.png\" src=\"@/a.mp4\"></video>", "<svg><image href=\"@/a.png\"/></svg>", "<base href=\"@/\"><img src=a.png>",
        "<link rel=stylesheet href=@/a.css>", "<link rel=preload as=image href=@/a.png>", "<style>p { background: url(@/a.png) }</style>",
        "<div style='background:&#117;rl(@/a.png)'>x</div>", "<script src=@/a.js></script>", "<script>new Image().src = '@/a.png'</script>",
        "<meta http-equiv=refresh content=\"0;url=@/\">", "<!-- \" --><img src=@/a.png>", "<style>@import url(@/a.css);",
        "<div style=\"background:&bsol;75rl(@/a.png)\">x</div>", "<sty<!--x-->le>p{background:url(@/a.png)}</style>", "<<!--x-->img src=@/a.png>",
        "<img src=\"data:image/png;base64,\(String(repeating: "A", count: 200_000))\"><img src=@/a.png>", "<svg/><img src=@/a.png>",
    ]

    @Test("Nessun indirizzo di una pagina incollata arriva a macOS", arguments: richieste)
    func senzaIndirizzi(_ pezzo: String) throws {
        let sito = try SitoMuto()
        let pulita = PaginaIncollata.senzaIndirizzi("<p>Prima</p>" + pezzo.replacingOccurrences(of: "@/", with: sito.indirizzo + "/"))
        // Nel testo un indirizzo può restare, come lo mostrerebbe un browser; dentro un'etichetta o uno stile no.
        let richiamo = pulita.range(of: "<[^<>]*" + NSRegularExpression.escapedPattern(for: sito.indirizzo), options: .regularExpression)
        #expect(pulita.hasPrefix("<p>Prima</p>") && richiamo == nil && !pulita.contains("<style"), "\(pulita.prefix(500))")
        let testo = NSAttributedString(html: Data(pulita.utf8), documentAttributes: nil)
        #expect(testo?.string.hasPrefix("Prima") == true && !sito.contattato)
    }

    @Test("Di una pagina incollata resta tutto ciò che descrive il testo", arguments: [
        ("<ol start=\"3\" class=\"x\"><li value=4>uno</li></ol>", "<ol start=\"3\"><li value=\"4\">uno</li></ol>"),
        ("<span style=\"font-weight: 700; font-family: &quot;Segoe UI&quot;\" data-a='1'>b</span>", "<span style=\"font-weight: 700; font-family: &quot;Segoe UI&quot;\">b</span>"),
        ("<a href=\"https://sqlite.org/lang.html\" target=_blank>guida</a>", "<a href=\"https://sqlite.org/lang.html\">guida</a>"),
        ("<TD colspan = \"2\" align='right' width=10>", "<td colspan=\"2\" align=\"right\">"),
        ("<br/><hr noshade><p>", "<br><hr><p>"),
        ("se a < b, https://sqlite.org e &lt;img src=\"x\"&gt;", "se a &lt; b, https://sqlite.org e &lt;img src=\"x\"&gt;"),
        ("<!DOCTYPE html><!--StartFragment--><b>x</b><!--EndFragment-->", "<b>x</b>"),
        ("uno <b>due</b> tre <i class=x", "uno <b>due</b> tre "),
        // Ciò che somiglia all'inizio di un blocco da togliere non deve portarsi via il resto della pagina.
        ("uno<svg-icon name=\"x\"></svg-icon> due", "uno<svg-icon></svg-icon> due"),
        ("<a title=\"The <style> element\" href=\"https://sqlite.org\">uno</a> due", "<a href=\"https://sqlite.org\">uno</a> due"),
        ("<button data-icona='<svg viewBox=\"0 0 1 1\"/>'>uno</button> due", "<button>uno</button> due"),
        ("uno<svg width=\"1\"/> due<svg><path d=\"M0\"/></SVG > tre<svg> quattro", "uno due tre quattro"),
        ("uno<!--x--!> due<!--> tre<!---> quattro<p title=\"<!-- nota\">cinque", "uno due tre quattro<p>cinque"),
        ("uno<video src=x>Il browser non lo mostra</video> due", "uno due"),
        ("<textarea>se a <b </textarea> uno", "<textarea>se a &lt;b </textarea> uno"),
        ("<p title=\"mai chiuso>uno</p> due", "<p>uno</p> due"),
        ("<a href='x\"y'>uno</a>", "<a href=\"x&quot;y\">uno</a>"),
    ])
    func soloIlTesto(_ pagina: String, _ attesa: String) {
        #expect(PaginaIncollata.senzaIndirizzi(pagina) == attesa)
        #expect(PaginaIncollata.senzaIndirizzi(attesa) == attesa, "ripulita, una pagina pulita resta com’è")
    }

    /// Una pagina scritta male non deve costare un tempo che cresce con il quadrato della sua lunghezza.
    @Test("Anche una pagina enorme e scritta male si pulisce subito", .timeLimit(.minutes(2)), arguments: [
        ("<svg>a", "aaa"), ("<a title=\"x>'", "<a>'<a>'"), ("<", "&lt;&lt;"), ("<!--a--", ""), ("<b x=", ""), ("<style>", ""),
    ])
    func pagineEnormi(_ pezzo: String, _ inizio: String) {
        let pulita = PaginaIncollata.senzaIndirizzi(String(repeating: pezzo, count: 1_000_000 / pezzo.utf8.count))
        #expect(inizio.isEmpty ? pulita.isEmpty : pulita.hasPrefix(inizio))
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
