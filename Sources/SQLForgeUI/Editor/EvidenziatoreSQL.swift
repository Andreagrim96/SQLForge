import AppKit
import SQLForgeCore
import SwiftUI

/// Colora il testo SQL. Usa lo stesso lettore che riconosce le tecniche nella correzione.
enum EvidenziatoreSQL {
    static func colore(_ elemento: TokenSQL, seguitoDa successivo: TokenSQL?) -> NSColor {
        switch elemento.tipo {
        case .parolaChiave: return Colori.Editor.parola
        case .testo: return Colori.Editor.stringa
        case .numero: return Colori.Editor.numero
        case .commento: return Colori.Editor.commento
        case .operatore, .virgola, .punto, .puntoEVirgola, .apre, .chiude: return Colori.Editor.operatore
        case .nome: return successivo?.tipo == .apre ? Colori.Editor.funzione : Colori.Editor.testo
        case .nomeRacchiuso, .parametro, .spazio: return Colori.Editor.testo
        case .sconosciuto: return Colori.Editor.sospetto
        }
    }

    static func carattere(_ dimensione: CGFloat, grassetto: Bool = false) -> NSFont {
        .monospacedSystemFont(ofSize: dimensione, weight: grassetto ? .semibold : .regular)
    }

    /// - Parameter rientro: gli spazi all'inizio della riga. Se è troppo lunga, continua un po' più a destra.
    static func stile(_ dimensione: CGFloat, rientro: Int = 0) -> NSParagraphStyle {
        let stile = NSMutableParagraphStyle()
        stile.lineSpacing = 3
        stile.headIndent = CGFloat(min(rientro, 24) + 4) * carattere(dimensione).maximumAdvancement.width
        return stile
    }

    static func attributi(_ dimensione: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: carattere(dimensione), .foregroundColor: Colori.Editor.testo, .paragraphStyle: stile(dimensione)]
    }

    /// Applica i colori a un testo già presente nell'editor, senza cambiarne il contenuto.
    static func colora(_ deposito: NSTextStorage, dimensione: CGFloat) {
        let testo = deposito.string
        let tutto = NSRange(location: 0, length: (testo as NSString).length)
        deposito.beginEditing()
        deposito.setAttributes(attributi(dimensione), range: tutto)
        var stili: [Int: NSParagraphStyle] = [0: stile(dimensione)]
        (testo as NSString).enumerateSubstrings(in: tutto, options: .byParagraphs) { riga, _, intervallo, _ in
            let rientro = riga?.prefix { $0 == " " }.count ?? 0
            guard rientro > 0 else { return }
            let stile = stili[rientro] ?? stile(dimensione, rientro: rientro)
            stili[rientro] = stile
            deposito.addAttribute(.paragraphStyle, value: stile, range: intervallo)
        }
        let elementi = LettoreSQL.leggi(testo)
        for (indice, elemento) in elementi.enumerated() where elemento.tipo != .spazio {
            let successivo = elementi.indices.contains(indice + 1) ? elementi[indice + 1] : nil
            let intervallo = NSRange(elemento.intervallo, in: testo)
            deposito.addAttribute(.foregroundColor, value: colore(elemento, seguitoDa: successivo), range: intervallo)
            if elemento.tipo == .parolaChiave {
                deposito.addAttribute(.font, value: carattere(dimensione, grassetto: true), range: intervallo)
            }
        }
        deposito.endEditing()
    }

    static func attribuito(_ sql: String, dimensione: CGFloat) -> AttributedString {
        let deposito = NSTextStorage(string: sql)
        colora(deposito, dimensione: dimensione)
        var testo = AttributedString()
        deposito.enumerateAttributes(in: NSRange(location: 0, length: deposito.length)) { attributi, intervallo, _ in
            var parte = AttributedString((deposito.string as NSString).substring(with: intervallo))
            if let colore = attributi[.foregroundColor] as? NSColor { parte.foregroundColor = Color(nsColor: colore) }
            if let carattere = attributi[.font] as? NSFont { parte.font = Font(carattere) }
            testo += parte
        }
        return testo
    }
}

/// Un blocco di SQL da leggere, selezionabile e con il pulsante per copiarlo.
struct BloccoSQL: View {
    let sql: String
    @AppStorage("dimensioneEditor") private var dimensione = 14.0
    @State private var copiato = false

    var body: some View {
        Text(EvidenziatoreSQL.attribuito(sql, dimensione: dimensione))
            .lineSpacing(4)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .padding(.trailing, 28)
            .background(Colori.notte, in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(sql, forType: .string)
                    copiato = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copiato = false }
                } label: {
                    Image(systemName: copiato ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(nsColor: Colori.Editor.operatore))
                        .padding(9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(copiato ? "Copiato" : "Copia il comando")
                .accessibilityLabel(copiato ? "Copiato" : "Copia il comando")
            }
    }
}
