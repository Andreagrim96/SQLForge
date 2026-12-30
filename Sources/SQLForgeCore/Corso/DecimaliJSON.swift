import Foundation

/// SQL distingue 23.0 da 23, JSONDecoder no. Qui ogni decimale di un file prende la forma
/// {"reale": 23.0}, che `ValoreSQL` sa leggere.
enum DecimaliJSON {
    static func conserva(_ dati: Data) -> Data {
        let byte = [UInt8](dati)
        let numerici = Set("0123456789.eE+-".utf8)
        var uscita: [UInt8] = []
        uscita.reserveCapacity(byte.count + byte.count / 8)
        var i = 0
        while i < byte.count {
            var fine = i + 1
            if byte[i] == UInt8(ascii: "\"") {
                while fine < byte.count, byte[fine] != UInt8(ascii: "\"") { fine += byte[fine] == UInt8(ascii: "\\") ? 2 : 1 }
                fine = min(fine + 1, byte.count)
            } else if byte[i] == UInt8(ascii: "-") || (48...57).contains(byte[i]) {
                while fine < byte.count, numerici.contains(byte[fine]) { fine += 1 }
                if byte[i..<fine].contains(UInt8(ascii: ".")) {
                    uscita += "{\"reale\":".utf8
                    uscita += byte[i..<fine]
                    uscita.append(UInt8(ascii: "}"))
                    i = fine
                    continue
                }
            }
            uscita += byte[i..<fine]
            i = fine
        }
        return Data(uscita)
    }
}
