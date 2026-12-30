import Foundation
@testable import SQLForgeCore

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
