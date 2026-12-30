import Foundation

/// Un elemento del testo SQL. Serve all'evidenziazione, all'impaginazione degli esempi e al
/// riconoscimento delle tecniche; l'esecuzione usa sempre la separazione fatta da SQLite.
public struct TokenSQL: Hashable, Sendable {
    public enum Tipo: Sendable {
        case parolaChiave
        case nome
        /// Un nome racchiuso fra "virgolette", [parentesi quadre] o `apici inversi`.
        case nomeRacchiuso
        case testo
        case numero
        case operatore
        case apre, chiude, virgola, punto, puntoEVirgola
        case parametro
        case commento
        case spazio
        case sconosciuto
    }

    public let tipo: Tipo
    public let testo: String
    public let intervallo: Range<String.Index>
    /// Quante parentesi sono aperte. Una parentesi tonda ha la profondità di ciò che la circonda.
    public let profondita: Int

    /// Il testo in maiuscolo, per confrontare le parole chiave.
    public var maiuscolo: String { testo.uppercased() }

    /// Il nome senza le virgolette che lo racchiudono.
    public var nomePulito: String {
        guard tipo == .nomeRacchiuso, testo.count >= 2 else { return testo }
        let interno = String(testo.dropFirst().dropLast())
        switch testo.first {
        case "\"": return interno.replacingOccurrences(of: "\"\"", with: "\"")
        case "`": return interno.replacingOccurrences(of: "``", with: "`")
        default: return interno
        }
    }

    /// Il contenuto di un testo fra apici singoli.
    public var valoreTesto: String? {
        guard tipo == .testo, testo.first == "'", testo.count >= 2 else { return nil }
        return String(testo.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
    }

    public func e(_ parola: String) -> Bool { tipo == .parolaChiave && maiuscolo == parola }

    public var eNome: Bool { tipo == .nome || tipo == .nomeRacchiuso }
}

public enum LettoreSQL {
    public static let paroleChiave: Set<String> = [
        "ABORT", "ACTION", "ADD", "AFTER", "ALL", "ALTER", "ANALYZE", "AND", "AS", "ASC", "ATTACH",
        "AUTOINCREMENT", "BEFORE", "BEGIN", "BETWEEN", "BY", "CASCADE", "CASE", "CAST", "CHECK",
        "COLLATE", "COLUMN", "COMMIT", "CONFLICT", "CONSTRAINT", "CREATE", "CROSS", "CURRENT",
        "CURRENT_DATE", "CURRENT_TIME", "CURRENT_TIMESTAMP", "DATABASE", "DEFAULT", "DEFERRABLE",
        "DEFERRED", "DELETE", "DESC", "DETACH", "DISTINCT", "DROP", "EACH", "ELSE", "END", "ESCAPE",
        "EXCEPT", "EXCLUSIVE", "EXISTS", "EXPLAIN", "FAIL", "FILTER", "FIRST", "FOLLOWING", "FOR",
        "FOREIGN", "FROM", "FULL", "GLOB", "GROUP", "HAVING", "IF", "IGNORE", "IMMEDIATE", "IN",
        "INDEX", "INDEXED", "INITIALLY", "INNER", "INSERT", "INSTEAD", "INTERSECT", "INTO", "IS",
        "ISNULL", "JOIN", "KEY", "LAST", "LEFT", "LIKE", "LIMIT", "MATCH", "MATERIALIZED", "NATURAL",
        "NO", "NOT", "NOTHING", "NOTNULL", "NULL", "NULLS", "OF", "OFFSET", "ON", "OR", "ORDER",
        "OUTER", "OVER", "PARTITION", "PLAN", "PRAGMA", "PRECEDING", "PRIMARY", "QUERY", "RAISE",
        "RANGE", "RECURSIVE", "REFERENCES", "REGEXP", "REINDEX", "RELEASE", "RENAME", "REPLACE",
        "RESTRICT", "RETURNING", "RIGHT", "ROLLBACK", "ROW", "ROWS", "SAVEPOINT", "SELECT", "SET",
        "TABLE", "TEMP", "TEMPORARY", "THEN", "TO", "TRANSACTION", "TRIGGER", "UNBOUNDED", "UNION",
        "UNIQUE", "UPDATE", "USING", "VACUUM", "VALUES", "VIEW", "VIRTUAL", "WHEN", "WHERE",
        "WINDOW", "WITH", "WITHOUT",
    ]

    /// Divide il testo in elementi, conservando spazi e commenti. La concatenazione degli
    /// elementi restituisce sempre il testo di partenza.
    public static func leggi(_ sql: String) -> [TokenSQL] {
        var elementi: [TokenSQL] = []
        let byte = sql.utf8
        var i = byte.startIndex
        var profondita = 0

        func carattere(_ indice: String.Index, _ avanti: Int = 0) -> UInt8? {
            guard let j = byte.index(indice, offsetBy: avanti, limitedBy: byte.endIndex),
                  j < byte.endIndex else { return nil }
            return byte[j]
        }
        func aggiungi(_ tipo: TokenSQL.Tipo, fino fine: String.Index, livello: Int? = nil) {
            elementi.append(TokenSQL(tipo: tipo, testo: String(sql[i..<fine]),
                                     intervallo: i..<fine, profondita: livello ?? profondita))
            i = fine
        }
        func scorri(da inizio: String.Index, mentre condizione: (UInt8) -> Bool) -> String.Index {
            var j = inizio
            while j < byte.endIndex, condizione(byte[j]) { j = byte.index(after: j) }
            return j
        }
        /// Arriva dopo il delimitatore finale; se raddoppiato, il delimitatore fa parte del testo.
        func chiusura(di delimitatore: UInt8) -> String.Index? {
            var j = byte.index(after: i)
            while j < byte.endIndex {
                if byte[j] == delimitatore {
                    let dopo = byte.index(after: j)
                    if dopo < byte.endIndex, byte[dopo] == delimitatore {
                        j = byte.index(after: dopo)
                        continue
                    }
                    return dopo
                }
                j = byte.index(after: j)
            }
            return nil
        }

        while i < byte.endIndex {
            let c = byte[i]
            switch c {
            case UInt8(ascii: " "), 9, 10, 11, 12, 13:
                aggiungi(.spazio, fino: scorri(da: i) { $0 == 32 || (9...13).contains($0) })

            case UInt8(ascii: "-") where carattere(i, 1) == UInt8(ascii: "-"):
                aggiungi(.commento, fino: scorri(da: i) { $0 != 10 })

            case UInt8(ascii: "/") where carattere(i, 1) == UInt8(ascii: "*"):
                var j = byte.index(i, offsetBy: 2)
                var chiuso = false
                while j < byte.endIndex {
                    if byte[j] == UInt8(ascii: "*"), carattere(j, 1) == UInt8(ascii: "/") {
                        j = byte.index(j, offsetBy: 2)
                        chiuso = true
                        break
                    }
                    j = byte.index(after: j)
                }
                aggiungi(.commento, fino: chiuso ? j : byte.endIndex)

            case UInt8(ascii: "'"):
                if let fine = chiusura(di: c) {
                    aggiungi(.testo, fino: fine)
                } else {
                    aggiungi(.sconosciuto, fino: byte.endIndex)
                }

            case UInt8(ascii: "\""), UInt8(ascii: "`"):
                if let fine = chiusura(di: c) {
                    aggiungi(.nomeRacchiuso, fino: fine)
                } else {
                    aggiungi(.sconosciuto, fino: byte.endIndex)
                }

            case UInt8(ascii: "["):
                let j = scorri(da: i) { $0 != UInt8(ascii: "]") }
                if j < byte.endIndex {
                    aggiungi(.nomeRacchiuso, fino: byte.index(after: j))
                } else {
                    aggiungi(.sconosciuto, fino: byte.endIndex)
                }

            case UInt8(ascii: "("):
                aggiungi(.apre, fino: byte.index(after: i))
                profondita += 1

            case UInt8(ascii: ")"):
                profondita = max(0, profondita - 1)
                aggiungi(.chiude, fino: byte.index(after: i))

            case UInt8(ascii: ","): aggiungi(.virgola, fino: byte.index(after: i))
            case UInt8(ascii: ";"): aggiungi(.puntoEVirgola, fino: byte.index(after: i))

            case UInt8(ascii: "."):
                if let dopo = carattere(i, 1), eCifra(dopo), !precedeNome(elementi) {
                    aggiungi(.numero, fino: fineNumero(byte, da: i))
                } else {
                    aggiungi(.punto, fino: byte.index(after: i))
                }

            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                aggiungi(.numero, fino: fineNumero(byte, da: i))

            case UInt8(ascii: "?"):
                aggiungi(.parametro, fino: scorri(da: byte.index(after: i), mentre: eCifra))

            case UInt8(ascii: ":"), UInt8(ascii: "@"), UInt8(ascii: "$"), UInt8(ascii: "#"):
                let fine = scorri(da: byte.index(after: i), mentre: eDiNome)
                aggiungi(fine > byte.index(after: i) ? .parametro : .sconosciuto, fino: fine)

            case UInt8(ascii: "|"), UInt8(ascii: "<"), UInt8(ascii: ">"), UInt8(ascii: "="),
                 UInt8(ascii: "!"), UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "*"),
                 UInt8(ascii: "/"), UInt8(ascii: "%"), UInt8(ascii: "&"), UInt8(ascii: "~"):
                let coppie: Set<String> = ["||", "<=", ">=", "<>", "!=", "==", "<<", ">>", "->"]
                var lunghezza = 1
                if let dopo = carattere(i, 1), dopo < 128,
                   coppie.contains(String(UnicodeScalar(c)) + String(UnicodeScalar(dopo))) {
                    lunghezza = 2
                    if c == UInt8(ascii: "-"), carattere(i, 2) == UInt8(ascii: ">") { lunghezza = 3 }
                }
                aggiungi(.operatore, fino: byte.index(i, offsetBy: lunghezza))

            case 0xEF where carattere(i, 1) == 0xBB && carattere(i, 2) == 0xBF:
                // Il segno d'ordine dei byte: per SQLite, all'inizio di un elemento, è uno spazio.
                aggiungi(.spazio, fino: byte.index(i, offsetBy: 3))

            default:
                if eDiNome(c) {
                    // X'53' è un dato binario, non un nome seguito da un testo.
                    if c == UInt8(ascii: "x") || c == UInt8(ascii: "X"),
                       carattere(i, 1) == UInt8(ascii: "'") {
                        let j = scorri(da: byte.index(i, offsetBy: 2)) { $0 != UInt8(ascii: "'") }
                        if j < byte.endIndex {
                            aggiungi(.testo, fino: byte.index(after: j))
                        } else {
                            aggiungi(.sconosciuto, fino: byte.endIndex)
                        }
                        continue
                    }
                    let fine = scorri(da: i, mentre: eDiNome)
                    let parola = sql[i..<fine].uppercased()
                    aggiungi(paroleChiave.contains(parola) ? .parolaChiave : .nome, fino: fine)
                } else {
                    aggiungi(.sconosciuto, fino: byte.index(after: i))
                }
            }
        }
        return elementi
    }

    private static func eCifra(_ c: UInt8) -> Bool { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(c) }

    /// SQLite considera parte di un nome lettere, cifre, `_`, `$` e ogni carattere non ASCII.
    private static func eDiNome(_ c: UInt8) -> Bool {
        eCifra(c) || c == UInt8(ascii: "_") || c == UInt8(ascii: "$") || c >= 128
            || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(c)
            || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(c)
    }

    private static func precedeNome(_ elementi: [TokenSQL]) -> Bool {
        guard let ultimo = elementi.last else { return false }
        return ultimo.eNome || ultimo.tipo == .parolaChiave
    }

    private static func fineNumero(_ byte: String.UTF8View, da inizio: String.Index) -> String.Index {
        var j = inizio
        func a(_ avanti: Int) -> UInt8? {
            guard let k = byte.index(j, offsetBy: avanti, limitedBy: byte.endIndex),
                  k < byte.endIndex else { return nil }
            return byte[k]
        }
        if a(0) == UInt8(ascii: "0"), a(1) == UInt8(ascii: "x") || a(1) == UInt8(ascii: "X") {
            j = byte.index(j, offsetBy: 2)
            while j < byte.endIndex, eDiNome(byte[j]) { j = byte.index(after: j) }
            return j
        }
        while let c = a(0), eCifra(c) { j = byte.index(after: j) }
        if a(0) == UInt8(ascii: ".") {
            j = byte.index(after: j)
            while let c = a(0), eCifra(c) { j = byte.index(after: j) }
        }
        if a(0) == UInt8(ascii: "e") || a(0) == UInt8(ascii: "E") {
            let segno = a(1) == UInt8(ascii: "+") || a(1) == UInt8(ascii: "-")
            if let c = a(segno ? 2 : 1), eCifra(c) {
                j = byte.index(j, offsetBy: segno ? 2 : 1)
                while let c = a(0), eCifra(c) { j = byte.index(after: j) }
            }
        }
        // «12abc» è un errore: lo si tiene unito, così l'evidenziazione lo mostra intero.
        while let c = a(0), eDiNome(c) { j = byte.index(after: j) }
        return j
    }
}
