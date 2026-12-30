import Foundation

/// Un oggetto della struttura: tabella, vista, indice o trigger.
struct OggettoSchema: Hashable {
    let tipo: String
    let nome: String
    let tabella: String
    let sql: String
}

/// Tutto ciò che contiene un archivio in un dato momento.
struct Istantanea {
    struct Contenuto {
        let colonne: [String]
        /// Posizioni delle colonne che formano la chiave primaria.
        let chiave: [Int]
        let righe: [[ValoreSQL]]
    }

    let tabelle: [String: Contenuto]
    let schema: [String: OggettoSchema]

    /// Oltre questo numero di righe la modifica è certamente estranea: non serve leggerle tutte.
    static let massimoRighe = 20_000

    struct TroppeRighe: Error { let tabella: String }

    init(_ connessione: ConnessioneSQLite) throws {
        let oggetti = try connessione.leggi("""
            SELECT type, name, tbl_name, sql FROM main.sqlite_master
            WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'
            """).righe
        var schema: [String: OggettoSchema] = [:]
        var tabelle: [String: Contenuto] = [:]
        for riga in oggetti {
            let oggetto = OggettoSchema(tipo: riga[0].descrizione, nome: riga[1].descrizione,
                                        tabella: riga[2].descrizione, sql: riga[3].descrizione)
            schema[oggetto.nome.lowercased()] = oggetto
            guard oggetto.tipo == "table" else { continue }
            let nome = nomeSQL(oggetto.nome)
            if case .intero(let n)? = try connessione.leggi("SELECT COUNT(*) FROM main.\(nome)").righe.first?.first,
               n > Self.massimoRighe {
                throw TroppeRighe(tabella: oggetto.nome)
            }
            let campi = try connessione.leggi("PRAGMA main.table_info(\(nome))").righe
            var chiave: [(ordine: Int64, posizione: Int)] = []
            for (posizione, campo) in campi.enumerated() {
                if case .intero(let ordine) = campo[5], ordine > 0 { chiave.append((ordine, posizione)) }
            }
            let contenuto = try connessione.leggi("SELECT * FROM main.\(nome)")
            tabelle[oggetto.nome.lowercased()] = Contenuto(
                colonne: contenuto.colonne,
                chiave: chiave.sorted { $0.ordine < $1.ordine }.map(\.posizione),
                righe: contenuto.righe)
        }
        self.schema = schema
        self.tabelle = tabelle
    }

    /// Le righe scomparse e comparse, tabella per tabella, come in `atteso.variazioni`.
    /// Una tabella nuova compare anche se è vuota.
    func variazioni(rispettoA prima: Istantanea) -> [String: Variazione] {
        var esito: [String: Variazione] = [:]
        for (nome, dopo) in tabelle {
            guard let vecchia = prima.tabelle[nome] else {
                esito[nome] = Variazione(prima: [], dopo: dopo.righe)
                continue
            }
            let tolte = Confronto.differenza(vecchia.righe, dopo.righe)
            let aggiunte = Confronto.differenza(dopo.righe, vecchia.righe)
            if !tolte.isEmpty || !aggiunte.isEmpty {
                esito[nome] = Variazione(prima: tolte, dopo: aggiunte)
            }
        }
        for (nome, vecchia) in prima.tabelle where tabelle[nome] == nil {
            esito[nome] = Variazione(prima: vecchia.righe, dopo: [])
        }
        return esito
    }
}
