import Foundation

/// Legge l'ordine delle chiavi in un oggetto JSON.
///
/// Un dizionario Swift non conserva l'ordine del file e, se una chiave è ripetuta, ne tiene una
/// sola in silenzio. Qui servono entrambe le informazioni: l'ordine delle fonti e gli ID doppi.
enum OrdineChiavi {
    /// Le chiavi dell'oggetto raggiunto seguendo `percorso`, comprese le eventuali ripetizioni.
    static func leggi(_ dati: Data, percorso: [String] = []) -> [String] {
        let byte = [UInt8](dati)
        var trovate: [String] = []
        // Per ogni livello aperto: la chiave corrente, oppure nil dentro un elenco.
        var livelli: [(oggetto: Bool, chiave: String?)] = []
        var i = 0

        func percorsoCorrente() -> [String]? {
            var nomi: [String] = []
            for livello in livelli.dropLast() {
                guard livello.oggetto, let chiave = livello.chiave else { return nil }
                nomi.append(chiave)
            }
            return nomi
        }

        while i < byte.count {
            switch byte[i] {
            case UInt8(ascii: "{"): livelli.append((true, nil)); i += 1
            case UInt8(ascii: "["): livelli.append((false, nil)); i += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"): _ = livelli.popLast(); i += 1
            case UInt8(ascii: "\""):
                let inizio = i
                i += 1
                while i < byte.count, byte[i] != UInt8(ascii: "\"") {
                    i += byte[i] == UInt8(ascii: "\\") ? 2 : 1
                }
                i += 1
                var j = i
                while j < byte.count, [32, 9, 10, 13].contains(byte[j]) { j += 1 }
                guard j < byte.count, byte[j] == UInt8(ascii: ":"), livelli.last?.oggetto == true,
                      i <= byte.count,
                      let chiave = try? JSONDecoder().decode(
                        [String].self, from: Data("[".utf8) + Data(byte[inizio..<i]) + Data("]".utf8)).first
                else { continue }
                livelli[livelli.count - 1].chiave = chiave
                if percorsoCorrente() == percorso { trovate.append(chiave) }
            default: i += 1
            }
        }
        return trovate
    }
}
