import Foundation
import SQLite3

/// Una connessione a un archivio che vive solo in memoria.
///
/// Il contenuto arriva dai byte del file originale, che quindi non viene mai aperto da SQLite.
final class ConnessioneSQLite {
    private(set) var db: OpaquePointer
    private let guardiano: Guardiano
    private let interruttore: Interruttore

    init(contenuto: Data?, guardiano: Guardiano, interruttore: Interruttore) throws {
        guard AmbienteSQLite.registrato else {
            throw ErroreMotore(messaggio: "Il motore SQLite di sistema non è disponibile.")
        }
        var apertura: OpaquePointer?
        let opzioni = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(":memory:", &apertura, opzioni, AmbienteSQLite.nomeVFS)
        guard rc == SQLITE_OK, let apertura else {
            sqlite3_close_v2(apertura)
            throw ErroreMotore(messaggio: "Impossibile creare la copia di esercitazione (codice \(rc)).")
        }
        db = apertura
        self.guardiano = guardiano
        self.interruttore = interruttore
        guardiano.fidato = true

        sqlite3_extended_result_codes(db, 1)
        do {
            if let contenuto { try carica(contenuto) }
            try esegui("PRAGMA temp_store = MEMORY")
            // Anche un archivio vuoto e le tabelle temporanee hanno un limite, di circa 64 MB.
            try esegui("PRAGMA main.max_page_count = 16384")
            try esegui("PRAGMA temp.max_page_count = 16384")
            try esegui("PRAGMA foreign_keys = ON")
            guard try leggi("PRAGMA foreign_keys").righe.first?.first == .intero(1) else {
                throw ErroreMotore(messaggio: "Il controllo delle chiavi esterne non è attivo.")
            }
        } catch {
            sqlite3_close_v2(db)
            throw error
        }
        imponiLimiti()
        installaControlli()
    }

    deinit {
        sqlite3_set_authorizer(db, nil, nil)
        sqlite3_progress_handler(db, 0, nil, nil)
        sqlite3_close_v2(db)
    }

    private func carica(_ dati: Data) throws {
        let numero = dati.count
        guard numero > 0 else { throw ErroreMotore(messaggio: "L’archivio è vuoto.") }
        guard let memoria = sqlite3_malloc64(sqlite3_uint64(numero)) else {
            throw ErroreMotore(messaggio: "Memoria insufficiente per la copia di esercitazione.")
        }
        dati.copyBytes(to: UnsafeMutableRawBufferPointer(start: memoria, count: numero))
        // Da qui la memoria appartiene a SQLite, che la libera anche in caso di errore.
        let rc = sqlite3_deserialize(
            db, "main", memoria.assumingMemoryBound(to: UInt8.self),
            sqlite3_int64(numero), sqlite3_int64(numero),
            UInt32(SQLITE_DESERIALIZE_FREEONCLOSE | SQLITE_DESERIALIZE_RESIZEABLE))
        guard rc == SQLITE_OK else { throw errore("La copia dell’archivio non è leggibile.") }
        var massimo: sqlite3_int64 = 64 * 1024 * 1024
        sqlite3_file_control(db, "main", SQLITE_FCNTL_SIZE_LIMIT, &massimo)
    }

    private func imponiLimiti() {
        let limiti: [(Int32, Int32)] = [
            // Una sola funzione su testi molto lunghi non si può interrompere: 100 KB bastano al corso.
            (SQLITE_LIMIT_LENGTH, 100_000),
            (SQLITE_LIMIT_LIKE_PATTERN_LENGTH, 500),
            (SQLITE_LIMIT_SQL_LENGTH, 200_000),
            (SQLITE_LIMIT_COLUMN, 200),
            (SQLITE_LIMIT_EXPR_DEPTH, 200),
            (SQLITE_LIMIT_COMPOUND_SELECT, 100),
            (SQLITE_LIMIT_ATTACHED, 0),
            (SQLITE_LIMIT_TRIGGER_DEPTH, 20),
            (SQLITE_LIMIT_WORKER_THREADS, 0),
        ]
        for (codice, valore) in limiti { sqlite3_limit(db, codice, valore) }
    }

    private func installaControlli() {
        sqlite3_set_authorizer(db, { contesto, codice, a, b, c, d in
            let guardiano = Unmanaged<Guardiano>.fromOpaque(contesto!).takeUnretainedValue()
            func testo(_ p: UnsafePointer<CChar>?) -> String? { p.map { String(cString: $0) } }
            return guardiano.autorizza(codice: codice, primo: testo(a), secondo: testo(b),
                                       database: testo(c), origine: testo(d))
        }, Unmanaged.passUnretained(guardiano).toOpaque())
        sqlite3_progress_handler(db, 2_000, { contesto in
            Unmanaged<Interruttore>.fromOpaque(contesto!).takeUnretainedValue().deveFermarsi() ? 1 : 0
        }, Unmanaged.passUnretained(interruttore).toOpaque())
    }

    var inTransazione: Bool { sqlite3_get_autocommit(db) == 0 }

    func errore(_ contesto: String) -> ErroreMotore {
        ErroreMotore(messaggio: "\(contesto) \(String(cString: sqlite3_errmsg(db)))")
    }

    // MARK: Operazioni fidate

    /// Esegue comandi del corso, mai testo scritto dall'utente.
    func esegui(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw errore("«\(sql)»:") }
    }

    /// Legge il risultato di un solo comando. Un comando che scrive viene rifiutato: anche una prova fatta su una
    /// query di chi studia, per esempio per un consiglio, non deve cambiare la copia.
    func leggi(_ sql: String) throws -> Tabella {
        var istruzione: OpaquePointer?
        guard sqlite3_prepare_v3(db, sql, -1, 0, &istruzione, nil) == SQLITE_OK, let istruzione else {
            throw errore("«\(sql)»:")
        }
        defer { sqlite3_finalize(istruzione) }
        guard sqlite3_stmt_readonly(istruzione) != 0 else { throw ErroreMotore(messaggio: "«\(sql)» non è una lettura.") }
        var tabella = Tabella(colonne: Self.colonne(istruzione), righe: [])
        while true {
            let rc = sqlite3_step(istruzione)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw errore("«\(sql)»:") }
            tabella.righe.append(Self.riga(istruzione))
        }
        tabella.righeTotali = tabella.righe.count
        return tabella
    }

    func haTabella(_ nome: String) -> Bool { sqlite3_table_column_metadata(db, nil, nome, nil, nil, nil, nil, nil, nil) == SQLITE_OK }

    /// Il tipo dichiarato di una colonna, in maiuscolo; niente se la tabella non ha quella colonna.
    func tipo(_ colonna: String, in tabella: String) -> String? {
        var tipo: UnsafePointer<CChar>?
        guard sqlite3_table_column_metadata(db, nil, tabella, colonna, &tipo, nil, nil, nil, nil) == SQLITE_OK else { return nil }
        return tipo.map { String(cString: $0).uppercased() } ?? ""
    }

    /// L'errore che SQLite segnala preparando una query, senza eseguirla.
    func difetto(di query: String) -> (messaggio: String, posizione: Int?)? {
        var istruzione: OpaquePointer?
        defer { sqlite3_finalize(istruzione) }
        guard sqlite3_prepare_v3(db, query, -1, 0, &istruzione, nil) != SQLITE_OK else { return nil }
        let posizione = sqlite3_error_offset(db)
        return (String(cString: sqlite3_errmsg(db)), posizione < 0 ? nil : Int(posizione))
    }

    /// Le viste presenti nella copia, comprese quelle temporanee, con la query di ciascuna.
    func viste() -> [(nome: String, query: String)] {
        let elenco = try? leggi("""
            SELECT name, sql FROM temp.sqlite_master WHERE type = 'view'
            UNION ALL SELECT name, sql FROM main.sqlite_master WHERE type = 'view'
            """)
        return (elenco?.righe ?? []).compactMap { riga in
            guard case .testo(let nome) = riga[0], case .testo(let sql) = riga[1],
                  let come = LettoreSQL.leggi(sql).first(where: { $0.e("AS") && $0.profondita == 0 }) else { return nil }
            return (nome, String(sql[come.intervallo.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Il contenuto completo dell'archivio, da cui ricavare un'altra copia.
    func serializza() throws -> Data {
        var numero: sqlite3_int64 = 0
        guard let memoria = sqlite3_serialize(db, "main", &numero, 0) else {
            throw errore("Impossibile duplicare la copia di esercitazione.")
        }
        defer { sqlite3_free(memoria) }
        return Data(bytes: memoria, count: Int(numero))
    }

    // MARK: Lettura dei valori

    static func colonne(_ istruzione: OpaquePointer) -> [String] {
        (0..<sqlite3_column_count(istruzione)).map { indice in
            sqlite3_column_name(istruzione, indice).map { String(cString: $0) } ?? ""
        }
    }

    static func riga(_ istruzione: OpaquePointer) -> [ValoreSQL] {
        (0..<sqlite3_column_count(istruzione)).map { valore(istruzione, $0) }
    }

    private static func valore(_ istruzione: OpaquePointer, _ indice: Int32) -> ValoreSQL {
        switch sqlite3_column_type(istruzione, indice) {
        case SQLITE_NULL: return .nullo
        case SQLITE_INTEGER: return .intero(sqlite3_column_int64(istruzione, indice))
        case SQLITE_FLOAT: return .reale(sqlite3_column_double(istruzione, indice))
        case SQLITE_BLOB:
            let numero = Int(sqlite3_column_bytes(istruzione, indice))
            guard numero > 0, let byte = sqlite3_column_blob(istruzione, indice) else {
                return .binario(Data())
            }
            return .binario(Data(bytes: byte, count: numero))
        default:
            guard let byte = sqlite3_column_text(istruzione, indice) else { return .testo("") }
            let numero = Int(sqlite3_column_bytes(istruzione, indice))
            return .testo(String(decoding: UnsafeBufferPointer(start: byte, count: numero), as: UTF8.self))
        }
    }
}

/// Racchiude un nome fra virgolette, raddoppiando quelle interne.
func nomeSQL(_ nome: String) -> String {
    "\"" + nome.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}

/// Una tabella o una colonna come si scrive in un comando: le virgolette servono solo se il nome contiene
/// spazi o segni, comincia con una cifra oppure è una parola di SQL.
public func nomeDaScrivere(_ nome: String) -> String {
    let elementi = LettoreSQL.leggi(nome)
    return elementi.count == 1 && elementi[0].tipo == .nome ? nome : nomeSQL(nome)
}

/// Racchiude un testo fra apici, raddoppiando quelli interni: 'L''isola'.
func testoSQL(_ testo: String) -> String {
    "'" + testo.replacingOccurrences(of: "'", with: "''") + "'"
}
