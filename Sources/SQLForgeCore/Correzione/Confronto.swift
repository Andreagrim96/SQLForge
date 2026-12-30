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

    /// Una riga che distingue due elenchi, scelta per essere capita da chi non vede i dati.
    struct Esempio {
        /// «mostra anche…», «non mostra…», «mostra… invece di…».
        let testo: String
        /// La riga c'è in entrambi gli elenchi, ma un numero diverso di volte.
        var ripetizioni: Ripetizioni?
        /// La posizione dell'unico valore sbagliato, in una riga riconoscibile dal primo.
        var colonna: Int?
        /// Mancano soltanto delle righe, senza che ce ne siano di sbagliate.
        var soloMancanti = false
        /// La riga che manca contiene uno zero.
        var mancaUnoZero = false
        /// L'unico valore sbagliato è NULL, e quello giusto zero.
        var nullAlPostoDiZero = false
        enum Ripetizioni { case mancanti, inPiu }
    }

    /// - Parameter note: le righe giuste sui dati che chi studia può vedere. Portarne una come esempio di
    ///   errore confonderebbe: lì la risposta è corretta.
    static func esempio(_ verbo: String, _ trovate: [[ValoreSQL]], _ attese: [[ValoreSQL]], note: [[ValoreSQL]] = []) -> Esempio {
        func testo(_ riga: [ValoreSQL]) -> String {
            let valori = riga.map(\.descrizione).joined(separator: ", ")
            return "«\(valori.count > 90 ? valori.prefix(88) + "…" : valori)»"
        }
        func presente(_ riga: [ValoreSQL], in righe: [[ValoreSQL]]) -> Bool { righe.contains { equivalenti($0, riga) } }
        /// Meglio una riga con un identificativo che nei dati visibili non c'è: nessuno la cercherà lì.
        func aggiunta(_ riga: [ValoreSQL]) -> Bool {
            riga.contains { if case .intero(let n) = $0 { return n > RigheDiControllo.scostamento } else { return false } }
        }
        func scelta(_ righe: [[ValoreSQL]]) -> [ValoreSQL]? {
            let nuove = righe.filter { !presente($0, in: note) }
            return nuove.first(where: aggiunta) ?? nuove.first ?? righe.first
        }

        let inPiu = differenza(trovate, attese), mancanti = differenza(attese, trovate)
        guard let una = scelta(inPiu) else {
            guard let manca = scelta(mancanti) else { return Esempio(testo: "\(verbo) le stesse righe in un ordine diverso") }
            return presente(manca, in: trovate)
                ? Esempio(testo: "\(verbo) \(testo(manca)) meno volte del dovuto", ripetizioni: .mancanti)
                : Esempio(testo: "non \(verbo) \(testo(manca))", soloMancanti: true, mancaUnoZero: manca.contains(.intero(0)))
        }
        guard !mancanti.isEmpty else {
            return presente(una, in: attese)
                ? Esempio(testo: "\(verbo) \(testo(una)) più volte del dovuto", ripetizioni: .inPiu)
                : Esempio(testo: "\(verbo) anche \(testo(una))")
        }
        // La riga giusta da mettere accanto è quella che le somiglia di più: di solito ha lo stesso id.
        func somiglianza(_ a: [ValoreSQL], _ b: [ValoreSQL]) -> Int { zip(a, b).filter { $0.equivale(a: $1) }.count }
        let accanto = mancanti.max { somiglianza(una, $0) < somiglianza(una, $1) }!
        let diverse = zip(una, accanto).enumerated().filter { !$1.0.equivale(a: $1.1) }.map(\.offset)
        let sola = diverse.count == 1 && diverse[0] > 0 ? diverse[0] : nil
        return Esempio(testo: "\(verbo) \(testo(una)) invece di \(testo(accanto))", colonna: sola,
                       nullAlPostoDiZero: sola.map { una[$0].eNullo && accanto[$0] == .intero(0) } ?? false)
    }

    /// Vero se fra i valori di `riga` ci sono tutti quelli di `parte`, in qualunque ordine.
    static func contiene(_ riga: [ValoreSQL], _ parte: [ValoreSQL]) -> Bool {
        var residui = riga
        return parte.allSatisfy { valore in
            guard let i = residui.firstIndex(where: { $0.equivale(a: valore) }) else { return false }
            residui.remove(at: i)
            return true
        }
    }

    /// Ordina i valori dentro ogni riga, per riconoscere le stesse informazioni in colonne
    /// disposte diversamente.
    static func senzaOrdineColonne(_ righe: [[ValoreSQL]]) -> [[ValoreSQL]] {
        righe.map { $0.sorted { $0.chiaveOrdinamento < $1.chiaveOrdinamento } }
    }
}
