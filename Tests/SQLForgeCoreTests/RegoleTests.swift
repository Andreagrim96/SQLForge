import Foundation
import Testing
@testable import SQLForgeCore

/// Le regole ricavate a mano dalle consegne: nomi di colonna, tecniche, arrotondamenti e transazioni.
/// Se un aggiornamento del corso cambia una consegna, qui si vede quale regola non le corrisponde più.
@Suite("Regole delle attività")
struct RegoleTests {
    static let consegne = Dictionary(uniqueKeysWithValues: Materiali.corso.attivitaSQL.map { ($0.id, $0.consegna) })
    static let conRegola = RegolaAttivita.tabella.keys.sorted()
    static let conNomi = conRegola.filter { !RegolaAttivita.per($0).alias.isEmpty }
    static let conConsigli = conRegola.filter { !RegolaAttivita.per($0).nomiConsigliati.isEmpty }

    /// Vero se `parola` compare intera nel testo, con le stesse maiuscole.
    static func contiene(_ testo: String, _ parola: String) -> Bool {
        testo.range(of: #"(?<![A-Za-z_])"# + NSRegularExpression.escapedPattern(for: parola) + #"(?![A-Za-z_])"#, options: .regularExpression) != nil
    }

    @Test("Ogni regola riguarda un’attività da correggere, e i nomi delle colonne si leggono nella consegna")
    func nomiNellaConsegna() throws {
        for id in Self.conRegola {
            let consegna = try #require(Self.consegne[id], "\(id) non è nel corso")
            #expect(!id.hasPrefix("X"), "\(id): un esempio non si corregge")
            let regola = RegolaAttivita.per(id)
            for nome in regola.alias + regola.nomiConsigliati { #expect(Self.contiene(consegna, nome), "\(id): «\(nome)» non è in «\(consegna)»") }
            #expect(Set(regola.alias).isDisjoint(with: regola.nomiConsigliati), "\(id)")
        }
    }

    /// Un nome chiesto con «come…» che la correzione non controlla lascerebbe passare un'altra intestazione.
    @Test("Ogni nome chiesto con «come» ha la sua regola")
    func nomiDallaConsegna() throws {
        let come = try NSRegularExpression(pattern: #"\bcome ([a-z_]+)\b"#)
        var senzaRegola: [String] = []
        for (id, consegna) in Self.consegne where !id.hasPrefix("X") {
            for trovato in come.matches(in: consegna, range: NSRange(consegna.startIndex..., in: consegna)) {
                let nome = String(consegna[Range(trovato.range(at: 1), in: consegna)!])
                if !RegolaAttivita.per(id).alias.contains(nome) { senzaRegola.append("\(id) \(nome)") }
            }
        }
        // La colonna della vista T8.1 si controlla con la sua struttura; «come zero», in F8, è un valore.
        #expect(senzaRegola.sorted() == ["F8 zero", "T8.1 cent"])
    }

    @Test("Senza un nome di colonna richiesto la risposta non passa", arguments: conNomi)
    func nomiRichiesti(_ id: String) throws {
        let soluzione = Materiali.soluzione(id).sql.trimmingCharacters(in: CharacterSet(charactersIn: "; \n"))
        let colonne = try #require(try Materiali.sessione(Materiali.corso.attivitaSQL(id)!.database, .iniziale, .lettura)
            .esegui(soluzione).letture.last?.tabella?.colonne)
        for nome in RegolaAttivita.per(id).alias {
            #expect(colonne.contains(nome), "\(id): la soluzione non ha la colonna \(nome)")
            // La stessa soluzione, con un'altra intestazione al posto di quella richiesta.
            let elenco = colonne.map { $0 == nome ? "\"\($0)\" AS altra" : "\"\($0)\"" }.joined(separator: ", ")
            let esito = try Materiali.valuta(id, "SELECT \(elenco) FROM (\(soluzione));")
            #expect(esito.giudizio == .nonCorretta, "\(id) senza \(nome)")
            let nomi = esito.riscontri.filter { $0.stato == .nonSoddisfatto && $0.spiegazione.contains(nome) }
            #expect(!nomi.isEmpty, "\(id): nessuna voce nomina \(nome): \(esito.riscontri.map(\.spiegazione))")
        }
    }

    @Test("Un nome soltanto suggerito non toglie nulla: resta una nota", arguments: conConsigli)
    func nomiConsigliati(_ id: String) throws {
        let soluzione = Materiali.soluzione(id).sql
        for nome in RegolaAttivita.per(id).nomiConsigliati {
            // F8 calcola i minuti in una CTE: lì il nome cambia nella SELECT finale.
            let altra = id == "F8" ? soluzione.replacingOccurrences(of: "SELECT tecnico_id,id,minuti FROM pos", with: "SELECT tecnico_id,id,minuti AS altra FROM pos")
                : soluzione.replacingOccurrences(of: "AS \(nome)", with: "AS altra").replacingOccurrences(of: "ORDER BY \(nome)", with: "ORDER BY altra")
            #expect(altra != soluzione, "\(id)")
            let esito = try Materiali.valuta(id, altra)
            #expect(esito.giudizio == .corretta, "\(id): \(esito.riscontri.map(\.spiegazione))")
            #expect(esito.note.contains { $0.contains(nome) }, "\(id): \(esito.note)")
        }
    }

    @Test("Tecniche, decimali e transazioni sono quelle scritte nelle consegne, e nessuna manca")
    func paroleDellaConsegna() {
        for (id, consegna) in Self.consegne where !id.hasPrefix("X") {
            let regola = RegolaAttivita.per(id)
            let unisceTutto = Self.contiene(consegna, "UNION ALL")
            let attese: [(Tecnica, Bool)] = [
                (.inConSottoquery, Self.contiene(consegna, "IN")), (.notExists, Self.contiene(consegna, "NOT EXISTS")),
                (.unionAll, unisceTutto), (.union, !unisceTutto && Self.contiene(consegna, "UNION")),
                (.except, Self.contiene(consegna, "EXCEPT")), (.cte, Self.contiene(consegna, "CTE")),
            ]
            #expect(Set(regola.tecniche) == Set(attese.filter(\.1).map(\.0)), "\(id): \(consegna)")
            let decimali = consegna.contains("un decimale") ? 1 : consegna.contains("due decimali") ? 2 : nil
            #expect(regola.decimali == decimali, "\(id): \(consegna)")
            let fine: FineTransazione? = !consegna.contains("transazione") ? nil : consegna.contains("annulla") ? .annullamento : .conferma
            #expect(regola.transazione == fine, "\(id): \(consegna)")
            if fine == .conferma { #expect(consegna.contains("conferma"), "\(id): \(consegna)") }
        }
    }

    @Test("Le colonne che danno i punti dell’esame esistono nelle soluzioni")
    func colonneChiave() throws {
        for id in Self.conRegola {
            let chiave = RegolaAttivita.per(id).colonneChiave
            guard !chiave.isEmpty else { continue }
            let colonne = try Materiali.valuta(id, Materiali.soluzione(id).sql).esito(.iniziale)?.lettura?.colonne ?? []
            #expect(Set(chiave).isSubset(of: colonne), "\(id): \(chiave) in \(colonne)")
        }
    }

    @Test("Lo scarto ammesso sui decimali è un milionesimo")
    func scartoSuiDecimali() throws {
        #expect(ValoreSQL.tolleranza == 0.000001)
        func media(_ aggiunta: String) throws -> EsitoVerifica.Giudizio {
            try Materiali.valuta("E13.2", "SELECT MIN(prezzo) AS minimo, MAX(prezzo) AS massimo, AVG(prezzo)\(aggiunta) AS media FROM prodotti;").giudizio
        }
        #expect(try media("") == .corretta)
        #expect(try media(" + 0.0000005") == .corretta)
        #expect(try media(" + 0.000002") == .nonCorretta)
    }
}
