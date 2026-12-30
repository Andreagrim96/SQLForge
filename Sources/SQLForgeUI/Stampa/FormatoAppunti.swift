import AppKit
import SQLForgeCore

/// Gli stili usati negli appunti.
enum FormatoAppunti {
    /// La dimensione del testo normale a video.
    static let dimensione: CGFloat = 14

    static var corpo: [NSAttributedString.Key: Any] {
        let stile = NSMutableParagraphStyle()
        stile.lineSpacing = 3
        stile.paragraphSpacing = 4
        return [.font: NSFont.systemFont(ofSize: dimensione), .foregroundColor: NSColor.textColor, .paragraphStyle: stile]
    }

    static var titolo: [NSAttributedString.Key: Any] {
        let stile = NSMutableParagraphStyle()
        stile.paragraphSpacingBefore = 8
        stile.paragraphSpacing = 4
        return [.font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.textColor,
                .paragraphStyle: stile]
    }

    static var codice: [NSAttributedString.Key: Any] { codice(13) }

    private static func codice(_ dimensione: CGFloat) -> [NSAttributedString.Key: Any] {
        let stile = NSMutableParagraphStyle()
        stile.lineSpacing = 2
        return [.font: NSFont.monospacedSystemFont(ofSize: dimensione, weight: .regular), .foregroundColor: NSColor.textColor,
                .paragraphStyle: stile]
    }

    /// Un comando con il suo risultato, pronto da incollare negli appunti.
    static func estratto(titolo testo: String, consegna: String? = nil, sql: String, tabella: Tabella?) -> NSAttributedString {
        let blocco = NSMutableAttributedString(string: testo + "\n", attributes: titolo)
        if let consegna { blocco.append(NSAttributedString(string: consegna + "\n", attributes: corpo)) }
        blocco.append(NSAttributedString(string: sql.trimmingCharacters(in: .whitespacesAndNewlines), attributes: codice))
        if let tabella {
            let griglia = griglia(tabella)
            // Una tabella larga si rimpicciolisce, così le colonne restano allineate anche su carta.
            let colonne = griglia.split(separator: "\n").map(\.count).max() ?? 0
            blocco.append(NSAttributedString(string: "\n\n" + griglia, attributes: codice(max(8, min(13, 13 * 78 / CGFloat(max(1, colonne)))))))
        }
        // L'ultima riga è di testo normale: chi continua a scrivere non eredita il carattere del codice.
        blocco.append(NSAttributedString(string: "\n", attributes: corpo))
        return blocco
    }

    /// Una tabella allineata con gli spazi, leggibile anche fuori dall'app.
    static func griglia(_ tabella: Tabella, righe massime: Int = 30) -> String {
        // Il testo vuoto si scrive come in SQL, altrimenti sembrerebbe una cella mancante.
        let righe = tabella.righe.prefix(massime).map { $0.map { $0.descrizione.isEmpty ? "''" : $0.descrizione } }
        let tutte = [tabella.colonne] + righe
        let larghezze = tabella.colonne.indices.map { colonna in
            min(32, tutte.map { colonna < $0.count ? $0[colonna].count : 0 }.max() ?? 0)
        }
        func allinea(_ riga: [String]) -> String {
            let celle = zip(riga, larghezze).map { testo, larghezza in
                let corto = testo.count > larghezza ? String(testo.prefix(larghezza - 1)) + "…" : testo
                return corto + String(repeating: " ", count: larghezza - corto.count)
            }.joined(separator: "  ")
            return String(celle.reversed().drop { $0 == " " }.reversed())
        }
        let linea = larghezze.map { String(repeating: "─", count: $0) }.joined(separator: "  ")
        var testo = ([allinea(tabella.colonne), linea] + righe.map(allinea)).joined(separator: "\n")
        if tabella.righeTotali > righe.count { testo += "\n… \(tabella.righeTotali) righe in tutto" }
        return testo
    }
}
