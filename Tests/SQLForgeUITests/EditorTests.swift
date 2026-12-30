import AppKit
import Foundation
@testable import SQLForgeCore
@testable import SQLForgeUI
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
