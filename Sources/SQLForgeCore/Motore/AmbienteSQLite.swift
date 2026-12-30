import Foundation
import SQLite3

/// Il livello più basso dell'isolamento: un file system virtuale di SQLite che non apre file.
///
/// Tutti gli archivi didattici vivono in memoria. Le connessioni passano da questo strato, che
/// - rifiuta qualunque apertura, eliminazione o ricerca di file, anche se un comando superasse
///   gli altri controlli;
/// - risponde «10 marzo 2026» quando SQLite chiede l'ora, così `date('now')` e `CURRENT_DATE`
///   danno la data didattica del corso su qualunque computer e in qualunque giorno.
enum AmbienteSQLite {
    static let nomeVFS = "sqlforge-isolato"

    /// Millisecondi del giorno giuliano usati da SQLite come «adesso».
    private static let blocco = NSLock()
    private static var istante: sqlite3_int64 = giulianoMillisecondi(diUnix: 1_773_100_800)

    /// Il giorno giuliano 2440587,5 corrisponde all'inizio del tempo Unix.
    private static func giulianoMillisecondi(diUnix secondi: Int64) -> sqlite3_int64 {
        210_866_760_000_000 + secondi * 1000
    }

    /// Fissa la data didattica letta da corso.json, nel formato AAAA-MM-GG.
    static func fissaData(_ data: String) throws {
        let formato = DateFormatter()
        formato.calendar = Calendar(identifier: .gregorian)
        formato.locale = Locale(identifier: "en_US_POSIX")
        formato.timeZone = TimeZone(identifier: "UTC")
        formato.dateFormat = "yyyy-MM-dd"
        formato.isLenient = false
        guard let giorno = formato.date(from: data) else {
            throw ErroreMotore(messaggio: "data di riferimento non valida: \(data)")
        }
        blocco.lock()
        defer { blocco.unlock() }
        istante = giulianoMillisecondi(diUnix: Int64(giorno.timeIntervalSince1970))
    }

    private static func adesso() -> sqlite3_int64 {
        blocco.lock()
        defer { blocco.unlock() }
        return istante
    }

    /// Registra il file system virtuale una sola volta per processo.
    static let registrato: Bool = {
        guard sqlite3_initialize() == SQLITE_OK, let base = sqlite3_vfs_find(nil) else { return false }
        let copia = UnsafeMutablePointer<sqlite3_vfs>.allocate(capacity: 1)
        copia.initialize(to: base.pointee)
        copia.pointee.pNext = nil
        copia.pointee.zName = UnsafePointer(strdup(nomeVFS))
        copia.pointee.xOpen = { _, _, file, _, _ in
            file?.pointee.pMethods = nil
            return SQLITE_CANTOPEN
        }
        copia.pointee.xDelete = { _, _, _ in SQLITE_IOERR }
        copia.pointee.xAccess = { _, _, _, risposta in
            risposta?.pointee = 0
            return SQLITE_OK
        }
        copia.pointee.xCurrentTimeInt64 = { _, uscita in
            uscita?.pointee = AmbienteSQLite.adesso()
            return SQLITE_OK
        }
        copia.pointee.xCurrentTime = { _, uscita in
            uscita?.pointee = Double(AmbienteSQLite.adesso()) / 86_400_000
            return SQLITE_OK
        }
        return sqlite3_vfs_register(copia, 0) == SQLITE_OK
    }()

    static var versione: String { String(cString: sqlite3_libversion()) }
}

/// Un errore interno del motore, diverso dagli errori nel testo SQL dell'utente.
public struct ErroreMotore: Error, LocalizedError, Sendable {
    public let messaggio: String
    public var errorDescription: String? { messaggio }
}

/// Informazioni sul motore usato dall'app.
public enum MotoreSQL {
    public static var versione: String { AmbienteSQLite.versione }
    /// La versione minima dichiarata dal corso è la 3.35.
    public static var compatibile: Bool { sqlite3_libversion_number() >= 3_035_000 }
}
