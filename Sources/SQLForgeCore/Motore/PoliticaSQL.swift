import Foundation
import SQLite3

/// Che cosa può fare l'SQL dell'utente. Ogni attività riceve solo ciò che la consegna richiede.
public enum PoliticaSQL: Int, Sendable, Comparable {
    /// Consegne che chiedono di leggere.
    case lettura
    /// Inserimenti, modifiche, eliminazioni e transazioni.
    case scrittura
    /// Anche tabelle, viste e indici.
    case strutture
    /// Simulatore ed esempi: tutto ciò che resta dentro la copia temporanea.
    case laboratorio

    public static func < (a: PoliticaSQL, b: PoliticaSQL) -> Bool { a.rawValue < b.rawValue }
}

/// Perché un comando è stato bloccato prima dell'esecuzione.
public enum MotivoBlocco: Codable, Hashable, Sendable {
    case altriArchivi
    case impostazione(String)
    case chiaviEsterne
    case soloLettura(String)
    case soloDati(String)
    case nonPrevisto(String)
    case funzione(String)

    public var spiegazione: String {
        switch self {
        case .altriArchivi:
            return "SQLForge lavora solo sulla copia di esercitazione. "
                + "Collegare o salvare altri file qui non è possibile."
        case .impostazione(let nome):
            return "L’impostazione PRAGMA \(nome) può cambiare le regole della copia di prova, "
                + "quindi qui è bloccata. Restano disponibili quelle di sola lettura, "
                + "come PRAGMA table_info(tabella)."
        case .chiaviEsterne:
            return "In SQLForge il controllo delle chiavi esterne resta sempre attivo, "
                + "come richiede il corso."
        case .soloLettura(let verbo):
            return "Questa consegna chiede di leggere i dati, senza modificarli. "
                + "Il comando \(verbo) qui non è previsto. Puoi provarlo nel Simulatore."
        case .soloDati(let verbo):
            return "Questa consegna riguarda i dati e le transazioni, non la struttura "
                + "dell’archivio. Il comando \(verbo) qui non è previsto. Puoi provarlo nel Simulatore."
        case .nonPrevisto(let cosa):
            return "\(cosa) non serve per questa consegna. Puoi fare la prova nel Simulatore."
        case .funzione(let nome):
            return "La funzione \(nome) può uscire dalla copia di esercitazione, quindi è bloccata."
        }
    }
}

/// Una colonna letta da un'istruzione, come la vede il motore.
public struct ColonnaLetta: Hashable, Codable, Sendable {
    public let tabella: String
    public let colonna: String
}

/// Che cosa ha toccato un'istruzione. È la prova, raccolta dal motore, usata per controllare
/// tabelle e legami senza dipendere da come è scritta la query.
public struct TracciaIstruzione: Hashable, Codable, Sendable {
    public var colonneLette: Set<ColonnaLetta> = []
    public var tabelleLette: Set<String> = []
    public var tabelleScritte: Set<String> = []
    public var funzioni: Set<String> = []
    public var transazione: String?
}

/// Riceve da SQLite ogni operazione richiesta durante la preparazione di un'istruzione
/// e decide se consentirla.
final class Guardiano {
    let politica: PoliticaSQL
    /// Vero mentre lavorano i controlli interni del corso.
    var fidato = true
    private(set) var traccia = TracciaIstruzione()
    private(set) var blocco: MotivoBlocco?

    init(politica: PoliticaSQL) {
        self.politica = politica
    }

    func nuovaIstruzione() {
        traccia = TracciaIstruzione()
        blocco = nil
    }

    func segnala(_ motivo: MotivoBlocco) { blocco = motivo }

    /// Le uniche PRAGMA ammesse: leggono la struttura e non cambiano nulla.
    private static let pragmaDiLettura: Set<String> = [
        "table_info", "table_xinfo", "table_list", "index_list", "index_info", "index_xinfo",
        "foreign_key_list", "foreign_key_check", "integrity_check", "quick_check",
        "database_list", "collation_list", "function_list", "compile_options",
    ]

    private static let strutture: Set<Int32> = [
        SQLITE_CREATE_TABLE, SQLITE_CREATE_VIEW, SQLITE_CREATE_INDEX,
        SQLITE_DROP_TABLE, SQLITE_DROP_VIEW, SQLITE_DROP_INDEX,
    ]

    private static let funzioniVietate: Set<String> = [
        "load_extension", "fts3_tokenizer", "readfile", "writefile", "edit", "sqlite_log",
    ]

    func autorizza(codice: Int32, primo: String?, secondo: String?, database: String?,
                   origine: String?) -> Int32 {
        if fidato { return SQLITE_OK }
        if let motivo = esamina(codice: codice, primo: primo, secondo: secondo, database: database) {
            if blocco == nil { blocco = motivo }
            return SQLITE_DENY
        }
        return SQLITE_OK
    }

    private func esamina(codice: Int32, primo: String?, secondo: String?,
                         database: String?) -> MotivoBlocco? {
        // CREATE TABLE temp.prova equivale a CREATE TEMP TABLE prova.
        if database == "temp", Self.strutture.contains(codice) { return laboratorio("Un oggetto temporaneo") }
        switch codice {
        case SQLITE_SELECT, SQLITE_RECURSIVE:
            return nil

        case SQLITE_READ:
            if let tabella = primo, !tabella.isEmpty {
                traccia.tabelleLette.insert(tabella.lowercased())
                if let colonna = secondo, !colonna.isEmpty {
                    traccia.colonneLette.insert(
                        ColonnaLetta(tabella: tabella.lowercased(), colonna: colonna.lowercased()))
                }
            }
            return nil

        case SQLITE_FUNCTION:
            let nome = (secondo ?? "").lowercased()
            if Self.funzioniVietate.contains(nome) { return .funzione(nome) }
            traccia.funzioni.insert(nome)
            return nil

        case SQLITE_TRANSACTION:
            traccia.transazione = primo?.uppercased()
            return nil

        case SQLITE_SAVEPOINT:
            return nil

        case SQLITE_INSERT, SQLITE_UPDATE, SQLITE_DELETE:
            let tabella = primo?.lowercased() ?? ""
            // CREATE e DROP aggiornano l'elenco degli oggetti e chiedono poi il permesso con il loro nome.
            // Chi prova a scriverci direttamente viene fermato da SQLite.
            if tabella == "sqlite_master" || tabella == "sqlite_temp_master" { return nil }
            let verbo = codice == SQLITE_INSERT ? "INSERT" : codice == SQLITE_UPDATE ? "UPDATE" : "DELETE"
            if politica < .scrittura { return .soloLettura(verbo) }
            if !tabella.hasPrefix("sqlite_") { traccia.tabelleScritte.insert(tabella) }
            return nil

        case SQLITE_CREATE_TABLE: return struttura("CREATE TABLE")
        case SQLITE_CREATE_VIEW: return struttura("CREATE VIEW")
        case SQLITE_CREATE_INDEX: return struttura("CREATE INDEX")
        case SQLITE_DROP_TABLE: return struttura("DROP TABLE")
        case SQLITE_DROP_VIEW: return struttura("DROP VIEW")
        case SQLITE_DROP_INDEX: return struttura("DROP INDEX")
        case SQLITE_ALTER_TABLE: return struttura("ALTER TABLE")

        case SQLITE_CREATE_TEMP_TABLE, SQLITE_CREATE_TEMP_VIEW, SQLITE_CREATE_TEMP_INDEX,
             SQLITE_DROP_TEMP_TABLE, SQLITE_DROP_TEMP_VIEW, SQLITE_DROP_TEMP_INDEX:
            return laboratorio("Un oggetto temporaneo")
        case SQLITE_CREATE_TRIGGER, SQLITE_DROP_TRIGGER,
             SQLITE_CREATE_TEMP_TRIGGER, SQLITE_DROP_TEMP_TRIGGER:
            return laboratorio("Un trigger")
        case SQLITE_ANALYZE: return laboratorio("ANALYZE")
        case SQLITE_REINDEX:
            // SQLite lo chiede anche per riempire un indice appena creato.
            return politica >= .strutture ? nil : .nonPrevisto("REINDEX")

        case SQLITE_PRAGMA:
            let nome = (primo ?? "").lowercased()
            if Self.pragmaDiLettura.contains(nome) { return nil }
            if nome == "foreign_keys" {
                // Leggerne lo stato o riaffermarlo è innocuo; spegnerlo no.
                guard let valore = secondo?.lowercased() else { return nil }
                return ["on", "1", "true", "yes"].contains(valore) ? nil : .chiaviEsterne
            }
            return .impostazione(nome)

        default:
            // ATTACH, DETACH, tabelle virtuali e ogni codice futuro.
            return .altriArchivi
        }
    }

    private func struttura(_ verbo: String) -> MotivoBlocco? {
        if politica >= .strutture { return nil }
        return politica == .lettura ? .soloLettura(verbo) : .soloDati(verbo)
    }

    private func laboratorio(_ cosa: String) -> MotivoBlocco? {
        politica == .laboratorio ? nil : .nonPrevisto(cosa)
    }
}
