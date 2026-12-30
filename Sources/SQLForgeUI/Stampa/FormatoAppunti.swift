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

    // MARK: Testo che arriva da altri programmi

    /// Il testo formattato copiato in un altro programma, pronto per un appunto.
    /// - Returns: assente se c'è solo testo semplice.
    static func formattato(da banco: NSPasteboard) -> NSAttributedString? {
        let testo = banco.data(forType: .rtfd).flatMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }
            ?? banco.data(forType: .rtf).flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) }
            ?? banco.data(forType: .html).flatMap(pagina)
        return testo.map(pulito)
    }

    /// Un pezzo di pagina web. Spesso non dice come sono codificate le lettere accentate, e potrebbe chiedere in
    /// rete immagini e stili che negli appunti non servono: SQLForge lavora senza internet.
    private static func pagina(_ dati: Data) -> NSAttributedString? {
        let doppi = dati.starts(with: [0xFF, 0xFE]) || dati.starts(with: [0xFE, 0xFF])
        guard let testo = String(data: dati, encoding: doppi ? .utf16 : .utf8) ?? String(data: dati, encoding: .windowsCP1252)
        else { return nil }
        let isolata = #"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">"# + testo
        return NSAttributedString(html: Data(isolata.utf8), options: [.characterEncoding: String.Encoding.utf8.rawValue],
                                  documentAttributes: nil)
    }

    /// Riscrive gli elenchi come quelli dell'app, con numeri e punti nel testo.
    ///
    /// Nel testo formattato i segni stanno nello stile del paragrafo: secondo la versione di macOS
    /// compaiono anche fra i caratteri oppure no, e su carta si perderebbero.
    static func pulito(_ testo: NSAttributedString) -> NSAttributedString {
        let copia = NSMutableAttributedString(attributedString: testo)
        // Le immagini non si salvano: ne resterebbe un quadratino vuoto.
        copia.mutableString.replaceOccurrences(of: "\u{FFFC}", with: "", range: NSRange(location: 0, length: copia.length))
        let intero = copia.string as NSString
        var voci: [(paragrafo: NSRange, segno: String, stile: NSParagraphStyle)] = []
        var inizio = 0
        while inizio < intero.length {
            let paragrafo = intero.paragraphRange(for: NSRange(location: inizio, length: 0))
            if let stile = copia.attribute(.paragraphStyle, at: inizio, effectiveRange: nil) as? NSParagraphStyle,
               let elenco = stile.textLists.last {
                // Un elenco può cominciare da 3, per esempio se nella pagina il codice lo divide in più parti.
                let numero = elenco.startingItemNumber + copia.itemNumber(in: elenco, at: inizio) - 1
                voci.append((paragrafo, elenco.marker(forItemNumber: numero), stile))
            }
            inizio = NSMaxRange(paragrafo)
        }
        // Dal fondo, così gli inizi già trovati restano validi.
        for (paragrafo, segno, stile) in voci.reversed() {
            let normale = NSMutableParagraphStyle()
            normale.setParagraphStyle(stile)
            (normale.textLists, normale.tabStops, normale.firstLineHeadIndent, normale.headIndent) = ([], [], 0, 0)
            copia.addAttribute(.paragraphStyle, value: normale, range: paragrafo)
            let rientro = String(repeating: "    ", count: stile.textLists.count - 1)
            let nuovo = NSAttributedString(string: rientro + segnoSemplice(segno),
                                           attributes: copia.attributes(at: paragrafo.location, effectiveRange: nil))
            let scritto = "\t\(segno)\t"
            let presente = intero.substring(with: paragrafo).hasPrefix(scritto) ? (scritto as NSString).length : 0
            copia.replaceCharacters(in: NSRange(location: paragrafo.location, length: presente), with: nuovo)
        }
        return copia
    }

    private static func segnoSemplice(_ segno: String) -> String {
        if segno.contains(where: { $0.isLetter || $0.isNumber }) { return segno.last?.isPunctuation == true ? segno + " " : segno + ". " }
        return "•◦▪⁃‣-".contains(segno.unicodeScalars.first.map(Character.init) ?? "•") ? VistaAppunti.punto : segno + " "
    }

    /// Fa seguire al testo l'aspetto chiaro o scuro: colori e sfondi incollati da altri programmi si perdono.
    static func adatta(_ testo: NSMutableAttributedString, in intervallo: NSRange) {
        guard intervallo.length > 0 else { return }
        testo.enumerateAttributes(in: intervallo) { attributi, parte, _ in
            if attributi[.foregroundColor] as? NSColor != .textColor {
                testo.addAttribute(.foregroundColor, value: NSColor.textColor, range: parte)
            }
            if attributi[.backgroundColor] != nil { testo.removeAttribute(.backgroundColor, range: parte) }
            for cella in (attributi[.paragraphStyle] as? NSParagraphStyle)?.textBlocks ?? [] {
                cella.backgroundColor = nil
                (cella as? NSTextTableBlock)?.table.backgroundColor = nil
            }
        }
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
