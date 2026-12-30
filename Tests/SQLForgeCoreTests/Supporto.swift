import Foundation
import SQLite3
@testable import SQLForgeCore

/// Quante volte allungare i tempi massimi su un Mac lento: variabile COLLAUDO_LENTEZZA.
let lentezza = Double(ProcessInfo.processInfo.environment["COLLAUDO_LENTEZZA"] ?? "") ?? 1

/// L'app usa l'SQLite di macOS, che cambia con il sistema: 3.39 in macOS 13, 3.43 in macOS 14 e 15.
let versioneSQLite = sqlite3_libversion_number()

/// Annuncia l'esecuzione e preme «Interrompi» da un altro thread, come fa l'interfaccia. Il thread è
/// dedicato: nella coda globale la richiesta aspetterebbe che si liberi un core occupato dalle altre prove.
func interrompi(_ sessione: SessioneSQL, fra attesa: Double) {
    sessione.annuncia()
    Thread.detachNewThread {
        Thread.sleep(forTimeInterval: attesa)
        sessione.interrompi()
    }
}

/// I materiali del corso nella cartella del progetto. Solo i test conoscono questo percorso:
/// l'app li cerca nel proprio pacchetto.
enum Materiali {
    static let cartella = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Risorse/Corso_SQL", isDirectory: true)

    static let corso: MaterialeCorso = {
        do { return try CaricatoreCorso.carica(da: cartella) } catch { fatalError(error.localizedDescription) }
    }()

    static let correttore = Correttore(corso)

    static func valuta(_ id: String, _ sql: String) throws -> EsitoVerifica {
        try correttore.valuta(id, risposta: sql)
    }

    static func soluzione(_ id: String) -> SoluzioneSQL { corso.chiavi.soluzioni[id]! }

    static func sessione(_ database: String, _ serie: SerieDati = .iniziale,
                         _ politica: PoliticaSQL = .laboratorio) throws -> SessioneSQL {
        try corso.archivi.nuovaSessione(database: database, serie: serie, politica: politica)
    }
}
