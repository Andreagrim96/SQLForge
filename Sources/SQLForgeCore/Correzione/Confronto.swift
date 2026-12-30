import Foundation

/// Confronti fra righe, con lo scarto ammesso sui decimali.
enum Confronto {
    static func equivalenti(_ a: [ValoreSQL], _ b: [ValoreSQL]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.equivale(a: $1) }
    }

    /// Stesse righe nello stesso ordine.
    static func stessaSequenza(_ a: [[ValoreSQL]], _ b: [[ValoreSQL]]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy(equivalenti)
    }

    /// Stesse righe con lo stesso numero di ripetizioni, in qualunque ordine.
    static func stesseRighe(_ a: [[ValoreSQL]], _ b: [[ValoreSQL]]) -> Bool {
        a.count == b.count && differenza(a, b).isEmpty
    }

    /// Le righe di `a` che non trovano una corrispondenza in `b`, contando le ripetizioni.
    static func differenza(_ a: [[ValoreSQL]], _ b: [[ValoreSQL]]) -> [[ValoreSQL]] {
        // Le righe identiche si eliminano subito; lo scarto sui decimali riguarda solo le altre.
        var disponibili: [[ValoreSQL]: Int] = [:]
        for riga in b { disponibili[riga, default: 0] += 1 }
        var sospese: [[ValoreSQL]] = []
        for riga in a {
            if let n = disponibili[riga], n > 0 {
                disponibili[riga] = n - 1
            } else {
                sospese.append(riga)
            }
        }
        var residue = disponibili.flatMap { Array(repeating: $0.key, count: $0.value) }
        guard !residue.isEmpty else { return sospese }
        return sospese.filter { riga in
            guard let i = residue.firstIndex(where: { equivalenti($0, riga) }) else { return true }
            residue.remove(at: i)
            return false
        }
    }

    /// Una riga che distingue i due elenchi: «mostra anche…», «non mostra…», «mostra… invece di…».
    static func esempio(_ verbo: String, _ trovate: [[ValoreSQL]], _ attese: [[ValoreSQL]]) -> String {
        func testo(_ riga: [ValoreSQL]) -> String {
            let valori = riga.map(\.descrizione).joined(separator: ", ")
            return "«\(valori.count > 90 ? valori.prefix(88) + "…" : valori)»"
        }
        switch (differenza(trovate, attese).first, differenza(attese, trovate).first) {
        case (let inPiu?, let manca?): return "\(verbo) \(testo(inPiu)) invece di \(testo(manca))"
        case (let inPiu?, nil): return "\(verbo) anche \(testo(inPiu))"
        case (nil, let manca?): return "non \(verbo) \(testo(manca))"
        case (nil, nil): return "\(verbo) le stesse righe in un ordine diverso"
        }
    }

    /// Ordina i valori dentro ogni riga, per riconoscere le stesse informazioni in colonne
    /// disposte diversamente.
    static func senzaOrdineColonne(_ righe: [[ValoreSQL]]) -> [[ValoreSQL]] {
        righe.map { $0.sorted { $0.chiaveOrdinamento < $1.chiaveOrdinamento } }
    }
}
