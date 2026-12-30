import AppKit
import SwiftUI

/// I colori del manuale del corso, con una versione per l'aspetto scuro.
enum Colori {
    static let sfondo = dinamico(0xF8F9F7, 0x111A22)
    static let scheda = dinamico(0xFFFFFF, 0x1A2630)
    static let incavo = dinamico(0xF0F4F2, 0x15202A)
    static let bordo = dinamico(0xD5DFDD, 0x2F3F4C)
    static let testo = dinamico(0x1C3143, 0xE8EEF2)
    static let secondario = dinamico(0x53677A, 0xA3B4C1)
    static let accento = dinamico(0x00675C, 0x62CDBB)
    static let accentoTenue = dinamico(0xE1F0ED, 0x1D3B39)
    static let arancio = dinamico(0xA24520, 0xF2A477)
    static let avviso = dinamico(0xFFF1DF, 0x3A2B1E)
    static let bordoAvviso = dinamico(0xB45B2C, 0xD98A5A)
    static let errore = dinamico(0xA3341A, 0xFF9E85)
    static let sfondoErrore = dinamico(0xFBEAE5, 0x40241D)
    static let successo = dinamico(0x0B6B4C, 0x6FD3A8)
    static let sfondoSuccesso = dinamico(0xE3F3EB, 0x17372B)
    static let testataTabella = dinamico(0xD7EAE6, 0x25413E)
    static let rigaAlterna = dinamico(0xF6FAF9, 0x1E2B36)
    static let notte = Color(nsColor: Editor.sfondo)

    /// I colori dell'editor non cambiano con l'aspetto: il codice è sempre su blu notte.
    enum Editor {
        static let sfondo = esadecimale(0x173248)
        static let testo = esadecimale(0xF4F8FB)
        static let parola = esadecimale(0x7FDACB)
        static let stringa = esadecimale(0xFFC799)
        static let numero = esadecimale(0xF4D88A)
        static let funzione = esadecimale(0xA8D1FF)
        static let commento = esadecimale(0x9DB2C1)
        static let operatore = esadecimale(0xCBD9E2)
        static let sospetto = esadecimale(0xFF9E85)
        static let selezione = esadecimale(0x2F5C7C)
    }

    static func esadecimale(_ valore: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((valore >> 16) & 0xFF) / 255, green: CGFloat((valore >> 8) & 0xFF) / 255,
                blue: CGFloat(valore & 0xFF) / 255, alpha: 1)
    }

    private static func dinamico(_ chiaro: UInt32, _ scuro: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { aspetto in
            let eScuro = aspetto.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return esadecimale(eScuro ? scuro : chiaro)
        })
    }
}

enum Misure {
    /// Larghezza massima di una colonna di lettura.
    static let colonna: CGFloat = 860
    static let raggio: CGFloat = 12
    static let raggioPiccolo: CGFloat = 8
}

extension Font {
    static let titoloPagina = Font.system(size: 34, weight: .bold)
    static let titoloSezione = Font.system(size: 21, weight: .semibold)
    static let titoloScheda = Font.system(size: 15, weight: .semibold)
    /// Il corpo delle lezioni, più grande del testo standard di macOS.
    static let lettura = Font.system(size: 15.5)
    static let didascalia = Font.system(size: 12)
}

/// Come si presenta ciascun archivio.
struct AspettoArchivio {
    let simbolo: String
    let colore: Color

    static func di(_ database: String) -> AspettoArchivio {
        switch database {
        case "negozio": return .init(simbolo: "cart", colore: Colori.accento)
        case "biblioteca": return .init(simbolo: "books.vertical", colore: Colori.arancio)
        case "assistenza":
            return .init(simbolo: "wrench.and.screwdriver", colore: dinamicoBlu)
        default: return .init(simbolo: "cylinder.split.1x2", colore: Colori.secondario)
        }
    }

    private static let dinamicoBlu = Color(nsColor: NSColor(name: nil) { aspetto in
        aspetto.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? Colori.esadecimale(0x9CC4F0) : Colori.esadecimale(0x2A5C8F)
    })
}
