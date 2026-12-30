import Foundation

/// Il comando principale di un'istruzione.
public enum VerboSQL: String, Codable, Sendable {
    case select = "SELECT"
    case insert = "INSERT"
    case update = "UPDATE"
    case delete = "DELETE"
    case begin = "BEGIN"
    case commit = "COMMIT"
    case rollback = "ROLLBACK"
    case rollbackParziale = "ROLLBACK TO"
    case savepoint = "SAVEPOINT"
    case release = "RELEASE"
    case create = "CREATE"
    case drop = "DROP"
    case alter = "ALTER"
    case pragma = "PRAGMA"
    case explain = "EXPLAIN"
    case vacuum = "VACUUM"
    case altro = "ALTRO"

    public var modificaDati: Bool { self == .insert || self == .update || self == .delete }
    public var modificaStruttura: Bool { self == .create || self == .drop || self == .alter }
}

/// Le forme SQL che alcune consegne chiedono espressamente.
public enum Tecnica: String, Codable, Sendable, CaseIterable {
    case inConSottoquery
    case notExists
    case union
    case unionAll
    case except
    case cte

    public var nome: String {
        switch self {
        case .inConSottoquery: return "IN con una sottoquery"
        case .notExists: return "NOT EXISTS"
        case .union: return "UNION"
        case .unionAll: return "UNION ALL"
        case .except: return "EXCEPT"
        case .cte: return "una CTE con WITH"
        }
    }
}

/// Un confronto fra una colonna che identifica le righe e un valore scritto a mano.
public struct IdentificativoScritto: Hashable, Sendable {
    public let colonna: String
    public let valore: String
}

/// L'analisi del testo di una singola istruzione.
public struct AnalisiIstruzione: Sendable {
    /// Gli elementi significativi, senza spazi né commenti.
    public let elementi: [TokenSQL]
    public let verbo: VerboSQL

    init(elementi: [TokenSQL]) {
        self.elementi = elementi
        verbo = Self.verbo(di: elementi)
    }

    private static func verbo(di elementi: [TokenSQL]) -> VerboSQL {
        guard let primo = elementi.first else { return .altro }
        switch primo.maiuscolo {
        case "SELECT", "VALUES": return .select
        case "INSERT", "REPLACE": return .insert
        case "UPDATE": return .update
        case "DELETE": return .delete
        case "BEGIN": return .begin
        case "COMMIT", "END": return .commit
        case "ROLLBACK": return elementi.contains { $0.e("TO") } ? .rollbackParziale : .rollback
        case "SAVEPOINT": return .savepoint
        case "RELEASE": return .release
        case "CREATE": return .create
        case "DROP": return .drop
        case "ALTER": return .alter
        case "PRAGMA": return .pragma
        case "EXPLAIN": return .explain
        case "VACUUM": return .vacuum
        case "WITH":
            // Dopo le CTE, il primo comando fuori dalle parentesi è quello principale.
            for elemento in elementi where elemento.profondita == 0 && elemento.tipo == .parolaChiave {
                switch elemento.maiuscolo {
                case "SELECT", "VALUES": return .select
                case "INSERT", "REPLACE": return .insert
                case "UPDATE": return .update
                case "DELETE": return .delete
                default: continue
                }
            }
            return .altro
        default: return .altro
        }
    }

    // MARK: Ordinamento

    /// Quanti criteri ordinano il risultato finale; zero se manca ORDER BY.
    public var terminiOrdinamento: Int { terminiFinali.map(criteri).reduce(0, +) }

    /// Una posizione in classifica vale quanto i criteri con cui è stata calcolata, un testo fisso nulla.
    private func criteri(_ termine: ArraySlice<TokenSQL>) -> Int {
        guard termine.contains(where: { $0.eNome || $0.tipo == .numero }) else { return 0 }
        // «posto», «c.posto DESC»: solo un nome, senza calcoli.
        let semplice = !termine.contains { $0.tipo == .operatore || $0.tipo == .apre }
        let nome = semplice ? termine.last(where: \.eNome)?.nomePulito : nil
        let classifica = classifiche.first { classifica in
            termine.indices.contains(classifica.inizio)
                || nome.map { uguali($0, classifica.nome ?? "") } == true
        }
        return classifica?.criteri ?? 1
    }

    /// L'ultimo nome del primo criterio: distingue chi ha dimenticato lo spareggio da chi ha
    /// dimenticato l'ordine principale.
    var primoCriterio: String? { terminiFinali.first?.last(where: \.eNome)?.nomePulito.lowercased() }

    /// Un testo fra apici usato come criterio: è uguale per tutte le righe, quindi non ordina nulla.
    public var testoFissoInOrdine: String? {
        terminiFinali.first { termine in
            termine.first?.tipo == .testo && !termine.contains { $0.eNome || $0.tipo == .numero }
        }?.first?.testo
    }

    /// I criteri dell'ORDER BY principale. Quelli dentro una sottoquery, una CTE o OVER non ordinano
    /// il risultato finale.
    private var terminiFinali: [ArraySlice<TokenSQL>] {
        guard let inizio = elementi.indices.last(where: { i in
            elementi[i].e("ORDER") && elementi[i].profondita == 0 && i + 1 < elementi.count && elementi[i + 1].e("BY")
        }) else { return [] }
        let coda = elementi[(inizio + 2)...]
        let fine = coda.firstIndex { $0.profondita == 0 && $0.e("LIMIT") } ?? coda.endIndex
        return coda[..<fine].split { $0.profondita == 0 && $0.tipo == .virgola }
    }

    /// Le funzioni che numerano tutte le righe del risultato, senza PARTITION BY.
    private var classifiche: [(inizio: Int, nome: String?, criteri: Int)] {
        elementi.indices.compactMap { i in
            // ROW_NUMBER ( ) OVER ( … ) AS nome, oppure OVER finestra
            guard elementi[i].e("OVER"), i >= 3, i + 1 < elementi.count, ["ROW_NUMBER", "RANK", "DENSE_RANK"].contains(elementi[i - 3].maiuscolo),
                  let aperta = elementi[i + 1].tipo == .apre ? i + 1 : finestra(chiamata: elementi[i + 1].nomePulito) else { return nil }
            let livello = elementi[aperta].profondita + 1
            let finestra = elementi[(aperta + 1)..<max(aperta + 1, dopoParentesi(aperta) - 1)]
            guard !finestra.contains(where: { $0.profondita == livello && $0.e("PARTITION") }) else { return nil }
            var j = aperta == i + 1 ? dopoParentesi(aperta) : i + 2
            if j < elementi.count, elementi[j].e("AS") { j += 1 }
            return (i - 3, j < elementi.count && elementi[j].eNome ? elementi[j].nomePulito : nomeInCTE(i),
                    finestra.filter { $0.profondita == livello && $0.tipo == .virgola }.count + 1)
        }
    }

    /// La parentesi che apre la definizione di «WINDOW nome AS (…)».
    private func finestra(chiamata nome: String) -> Int? {
        elementi.indices.dropFirst().dropLast(2).first { i in
            (elementi[i - 1].e("WINDOW") || elementi[i - 1].tipo == .virgola) && uguali(elementi[i].nomePulito, nome)
                && elementi[i + 1].e("AS") && elementi[i + 2].tipo == .apre
        }.map { $0 + 2 }
    }

    /// Il nome che «WITH c(id, posto) AS (SELECT id, …)» dà alla colonna in cui si trova la posizione `i`.
    private func nomeInCTE(_ i: Int) -> String? {
        guard let cte = cte.first(where: { $0.query.contains(i) }), elementi[cte.posizione + 1].tipo == .apre else { return nil }
        let nomi = elementi[(cte.posizione + 1)..<cte.query.lowerBound].filter(\.eNome).map(\.nomePulito)
        let livello = elementi[cte.query.lowerBound].profondita + 1
        let posto = elementi[cte.query.lowerBound..<i].filter { $0.tipo == .virgola && $0.profondita == livello }.count
        return posto < nomi.count ? nomi[posto] : nil
    }

    // MARK: Tecniche

    public func usa(_ tecnica: Tecnica) -> Bool {
        switch tecnica {
        case .inConSottoquery:
            let cte = Set(nomiCTE.map { $0.lowercased() })
            return elementi.indices.contains { i in
                guard elementi[i].e("IN"), i + 1 < elementi.count else { return false }
                // «IN aperti», con aperti nome di una CTE, equivale a «IN (SELECT * FROM aperti)».
                if elementi[i + 1].eNome { return cte.contains(elementi[i + 1].nomePulito.lowercased()) }
                return elementi[i + 1].tipo == .apre && i + 2 < elementi.count
                    && (elementi[i + 2].e("SELECT") || elementi[i + 2].e("WITH"))
            }
        case .notExists:
            return elementi.indices.contains { i in
                guard elementi[i].e("NOT") else { return false }
                var j = i + 1
                while j < elementi.count, elementi[j].tipo == .apre { j += 1 }
                return j < elementi.count && elementi[j].e("EXISTS")
            }
        case .union:
            return elementi.indices.contains { i in
                elementi[i].e("UNION") && !(i + 1 < elementi.count && elementi[i + 1].e("ALL"))
            }
        case .unionAll:
            return elementi.indices.contains { i in
                elementi[i].e("UNION") && i + 1 < elementi.count && elementi[i + 1].e("ALL")
            }
        case .except:
            return elementi.contains { $0.e("EXCEPT") }
        case .cte:
            // Una CTE dichiarata ma mai letta non conta.
            return nomiCTE.contains { nome in
                elementi.indices.contains { i in
                    elementi[i].eNome && uguali(elementi[i].nomePulito, nome)
                        && i > 0 && (elementi[i - 1].e("FROM") || elementi[i - 1].e("JOIN")
                                     || elementi[i - 1].e("IN") || elementi[i - 1].tipo == .virgola)
                }
            }
        }
    }

    public var nomiCTE: [String] { cte.map(\.nome) }

    /// Gli elementi della query che definisce una CTE, comprese le parentesi.
    func query(dellaCTE nome: String) -> Range<Int>? { cte.first { uguali($0.nome, nome) }?.query }

    /// Le CTE: la posizione del nome e la query fra parentesi.
    private var cte: [(nome: String, posizione: Int, query: Range<Int>)] {
        var trovate: [(nome: String, posizione: Int, query: Range<Int>)] = []
        var i = 0
        while i < elementi.count {
            guard elementi[i].e("WITH") else { i += 1; continue }
            let livello = elementi[i].profondita
            var j = i + 1
            if j < elementi.count, elementi[j].e("RECURSIVE") { j += 1 }
            while j < elementi.count, elementi[j].eNome {
                let posizione = j
                j += 1
                // Elenco facoltativo dei nomi di colonna.
                if j < elementi.count, elementi[j].tipo == .apre { j = dopoParentesi(j) }
                guard j < elementi.count, elementi[j].e("AS") else { break }
                j += 1
                if j < elementi.count, elementi[j].e("NOT") { j += 1 }
                if j < elementi.count, elementi[j].e("MATERIALIZED") { j += 1 }
                guard j < elementi.count, elementi[j].tipo == .apre else { break }
                trovate.append((elementi[posizione].nomePulito, posizione, j..<dopoParentesi(j)))
                j = dopoParentesi(j)
                guard j < elementi.count, elementi[j].tipo == .virgola,
                      elementi[j].profondita == livello else { break }
                j += 1
            }
            i += 1
        }
        return trovate
    }

    /// Quanti elementi copia SQLite preparando la query: ogni CTE è ricopiata in ogni punto che la legge, insieme
    /// con quelle che legge a sua volta. Se ciascuna legge due volte la precedente, le copie raddoppiano a ogni passo.
    var elementiCopiati: Double {
        let cte = self.cte
        guard !cte.isEmpty else { return 0 }
        let posto = Dictionary(cte.enumerated().map { ($1.nome.lowercased(), $0) }) { a, _ in a }
        let definizioni = Set(cte.map(\.posizione))
        // Per ogni CTE, chi la legge: un'altra CTE, oppure niente se è la query principale.
        var lettori: [[Int?]] = cte.map { _ in [] }
        for (i, elemento) in elementi.enumerated() where elemento.eNome && !definizioni.contains(i) {
            // «totali.somma» nomina una colonna, non legge la CTE.
            guard let letta = posto[elemento.nomePulito.lowercased()], i + 1 == elementi.count || elementi[i + 1].tipo != .punto else { continue }
            lettori[letta].append(cte.indices.filter { cte[$0].query.contains(i) }.min { cte[$0].query.count < cte[$1].query.count })
        }
        var copie: [Int: Double] = [:]
        func conta(_ i: Int) -> Double {
            if let gia = copie[i] { return gia }
            // Una CTE ricorsiva legge sé stessa senza copiarsi.
            copie[i] = 0
            let totale = lettori[i].reduce(0) { $0 + ($1.map(conta) ?? 1) }
            copie[i] = totale
            return totale
        }
        return cte.indices.reduce(0) { $0 + conta($1) * Double(cte[$1].query.count) }
    }

    /// L'indice che segue la parentesi chiusa corrispondente a quella aperta in `inizio`.
    private func dopoParentesi(_ inizio: Int) -> Int {
        let livello = elementi[inizio].profondita
        var j = inizio + 1
        while j < elementi.count {
            if elementi[j].tipo == .chiude, elementi[j].profondita == livello { return j + 1 }
            j += 1
        }
        return elementi.count
    }

    /// Vero se la query prende l'ora dal sistema invece di usare la data della consegna.
    public var usaDataDiSistema: Bool {
        let funzioni: Set<String> = ["DATE", "TIME", "DATETIME", "JULIANDAY", "UNIXEPOCH", "STRFTIME"]
        return elementi.indices.contains { i in
            let elemento = elementi[i]
            if elemento.tipo == .parolaChiave,
               ["CURRENT_DATE", "CURRENT_TIME", "CURRENT_TIMESTAMP"].contains(elemento.maiuscolo) {
                return true
            }
            if elemento.valoreTesto?.trimmingCharacters(in: .whitespaces).lowercased() == "now" {
                return true
            }
            guard elemento.tipo == .nome, funzioni.contains(elemento.maiuscolo), i + 2 < elementi.count,
                  elementi[i + 1].tipo == .apre else { return false }
            // date() equivale a date('now'), strftime('%Y') a strftime('%Y', 'now').
            return elementi[i + 2].tipo == .chiude
                || elemento.maiuscolo == "STRFTIME" && i + 3 < elementi.count && elementi[i + 3].tipo == .chiude
        }
    }

    /// Vero se il testo nomina l'identificativo interno di riga, che dipende dalla copia.
    public var usaRowid: Bool {
        elementi.contains { $0.eNome && ["rowid", "oid", "_rowid_"].contains($0.nomePulito.lowercased()) }
    }

    /// I nomi fra virgolette doppie che stanno dove ci si aspetta un valore: dopo un confronto, dentro
    /// IN o VALUES, nei risultati di CASE. Quelli definiti altrove nell'istruzione sono nomi veri.
    var nomiAlPostoDiValori: [String] {
        let introducono = Set(["LIKE", "GLOB", "BETWEEN", "THEN", "ELSE"])
        var valori: [String] = [], definiti: Set<String> = []
        var elenchi: [Int] = []
        for i in elementi.indices {
            let elemento = elementi[i], prima = i > 0 ? elementi[i - 1] : nil
            elenchi.removeAll { elemento.profondita < $0 }
            if elemento.tipo == .apre, let prima, prima.e("IN") || prima.e("VALUES") { elenchi.append(elemento.profondita + 1) }
            guard elemento.eNome else { continue }
            let dopoPunto = prima?.tipo == .punto || i + 1 < elementi.count && elementi[i + 1].tipo == .punto
            let atteso = prima.map { p in
                p.tipo == .operatore || introducono.contains(p.maiuscolo)
                    || elenchi.last == elemento.profondita && (p.tipo == .apre || p.tipo == .virgola)
            } ?? false
            if atteso, !dopoPunto {
                if elemento.testo.first == "\"" { valori.append(elemento.nomePulito) }
            } else {
                definiti.insert(elemento.nomePulito.lowercased())
            }
        }
        return valori.filter { !definiti.contains($0.lowercased()) }
    }

    /// Vero per un UPDATE o un DELETE senza WHERE.
    var riguardaTutteLeRighe: Bool {
        (verbo == .update || verbo == .delete) && !elementi.contains { $0.profondita == 0 && $0.e("WHERE") }
    }

    /// Vero se la risposta tiene solo le prime righe di un ordine, con LIMIT o con una classifica: a
    /// parità di valore il criterio usato decide quali righe restano.
    var scegliePerOrdine: Bool {
        elementi.contains { $0.e("ORDER") } && elementi.contains { $0.e("LIMIT") || $0.e("OVER") }
    }

    /// Vero se la query toglie le righe uguali, con DISTINCT, GROUP BY o un'unione.
    var toglieDoppioni: Bool {
        elementi.contains { ["DISTINCT", "GROUP", "EXCEPT", "INTERSECT"].contains($0.maiuscolo) } || usa(.union)
    }

    /// Vero se una condizione confronta con un numero o un testo scritto da chi risponde.
    var confrontaConValori: Bool {
        // Zero vuol dire «nessuno». In «pos = 1» il numero è il primo posto di una classifica, non un valore letto nei dati.
        let classifica = elementi.contains { $0.e("OVER") }
        return elementi.indices.dropFirst().contains { i in
            guard elementi[i].tipo == .numero || elementi[i].tipo == .testo, elementi[i].testo != "0", !(classifica && elementi[i].testo == "1") else { return false }
            return ["=", "==", "<>", "!=", "<", ">", "<=", ">=", "LIKE", "BETWEEN"].contains(elementi[i - 1].maiuscolo)
                || i > 1 && elementi[i - 1].tipo == .apre && elementi[i - 2].e("IN")
        }
    }

    /// Vero se conta anche il valore di confine: «prezzo > 300» o «prezzo >= 300».
    var confrontaAlConfine: Bool { elementi.contains { ["<", ">", "<=", ">=", "BETWEEN"].contains($0.maiuscolo) } }

    var raggruppa: Bool { elementi.contains { $0.e("GROUP") } }

    /// Vero se la query collega più tabelle.
    var usaJoin: Bool { elementi.contains { $0.e("JOIN") } }

    var conservaSenzaCorrispondenza: Bool { elementi.contains { $0.e("LEFT") } }

    /// Vero se una condizione tiene soltanto alcune righe, invece di collegarne due.
    var filtra: Bool { confrontaConValori || confrontaAlConfine || elementi.contains { $0.e("IS") || $0.e("LIKE") } }

    /// Vero se la query toglie le righe trovate da un'altra, con EXCEPT, NOT EXISTS o «NOT IN (SELECT …)».
    var esclude: Bool {
        elementi.contains { $0.e("EXCEPT") } || usa(.notExists) || elementi.indices.dropLast(3).contains { i in
            elementi[i].e("NOT") && elementi[i + 1].e("IN") && elementi[i + 3].e("SELECT")
        }
    }

    /// Vero se la query mette un valore al posto di NULL.
    var sostituisceNull: Bool { elementi.contains { ["COALESCE", "IFNULL", "TOTAL", "CASE", "IIF"].contains($0.maiuscolo) } }

    /// Le colonne con il nome delle cose confrontate fra loro: «nome NOT IN (SELECT nome …)», «s.nome = c.nome».
    func confrontiPerNome(in scenario: Scenario) -> Set<String> {
        let nomi = scenario.nomiDelleCose
        func colonna(_ i: Int) -> String? { elementi.indices.contains(i) && elementi[i].eNome ? elementi[i].nomePulito.lowercased() : nil }
        // «c.nome»: la posizione della colonna, quando la precede il nome della tabella.
        func dopoIlPunto(_ i: Int) -> Int? { elementi.indices.contains(i + 1) && elementi[i + 1].tipo == .punto ? i + 2 : nil }
        return elementi.indices.reduce(into: []) { trovati, i in
            let prima: String?, dopo: String?
            if ["=", "=="].contains(elementi[i].testo) {
                guard i > 1, elementi[i - 2].tipo == .punto, let destra = dopoIlPunto(i + 1) else { return }
                (prima, dopo) = (colonna(i - 1), colonna(destra))
            } else if elementi[i].e("IN"), i > 0, elementi.indices.contains(i + 3), elementi[i + 2].e("SELECT") {
                let destra = elementi[i + 3].e("DISTINCT") ? i + 4 : i + 3
                (prima, dopo) = (colonna(elementi[i - 1].e("NOT") ? i - 2 : i - 1), colonna(dopoIlPunto(destra) ?? destra))
            } else { return }
            if let prima, prima == dopo, nomi.contains(prima) { trovati.insert(prima) }
        }
    }

    /// Le colonne con il nome delle cose scritte in un GROUP BY senza identificativi: «GROUP BY titolo».
    func gruppiPerNome(in scenario: Scenario) -> Set<String> {
        let nomi = scenario.nomiDelleCose, fine: Set<String> = ["HAVING", "ORDER", "LIMIT", "WINDOW", "UNION", "EXCEPT", "INTERSECT"]
        return elementi.indices.dropLast().reduce(into: []) { trovati, i in
            guard elementi[i].e("GROUP") else { return }
            let gruppo = elementi[(i + 2)...].prefix { $0.profondita >= elementi[i].profondita && !($0.tipo == .parolaChiave && fine.contains($0.maiuscolo)) }
            let colonne = Set(gruppo.filter(\.eNome).map { $0.nomePulito.lowercased() })
            if !colonne.contains(where: { $0 == "id" || $0.hasSuffix("_id") }) { trovati.formUnion(colonne.intersection(nomi)) }
        }
    }

    /// WHERE che giudica anche la tabella di un LEFT JOIN, e toglie righe che quello aveva conservato:
    /// «LEFT JOIN ticket t ON … WHERE t.chiusura IS NULL».
    struct FiltroDopoLeftJoin {
        /// L'ultimo elemento di ON. Assente con USING.
        let fineDiOn: Int?
        /// Da WHERE alla fine delle sue condizioni.
        let dove: Range<Int>
        /// Le condizioni sulla tabella di LEFT JOIN, e le altre.
        let condizioni: [Range<Int>], altre: [Range<Int>]
    }

    func filtriDopoLeftJoin(in scenario: Scenario) -> [FiltroDopoLeftJoin] {
        let struttura = Struttura(comando: elementi)
        return elementi.indices.compactMap { i in
            guard elementi[i].e("LEFT"), let join = elementi[i...].firstIndex(where: { $0.e("JOIN") }), join + 1 < elementi.count, elementi[join + 1].eNome else { return nil }
            let nome = elementi[join + 1].nomePulito, dopo = elementi.indices.contains(join + 2) && elementi[join + 2].e("AS") ? join + 3 : join + 2
            let chiamata = elementi.indices.contains(dopo) && elementi[dopo].eNome ? elementi[dopo].nomePulito : nome
            let query = struttura.query(attornoA: i), parole = struttura.parole(query)
            guard let da = parole.first(where: { $0.testo == "WHERE" && $0.posizione > join })?.posizione else { return nil }
            let fine = parole.first { $0.posizione > da && ["GROUP", "HAVING", "ORDER", "LIMIT", "WINDOW"].contains($0.testo) }?.posizione ?? query.upperBound
            // Una colonna senza il nome della tabella conta se nessun'altra tabella letta ne ha una uguale.
            let altre = scenario.tabelle.filter { tabella in !uguali(tabella.nome, nome) && elementi[query].contains { $0.eNome && uguali($0.nomePulito, tabella.nome) } }
            func riguarda(_ condizione: Range<Int>) -> Bool {
                condizione.contains { j in
                    guard elementi[j].eNome, elementi[j - 1].tipo != .punto else { return false }
                    if j + 1 < elementi.count, elementi[j + 1].tipo == .punto { return uguali(elementi[j].nomePulito, chiamata) }
                    return scenario.tabella(nome)?.haCampo(elementi[j].nomePulito) == true && !altre.contains { $0.haCampo(elementi[j].nomePulito) }
                }
            }
            // Con OR le condizioni valgono tutte insieme: si spostano insieme.
            let tutte = da + 1..<fine, livello = elementi[da].profondita
            let condizioni = tutte.contains { elementi[$0].e("OR") && elementi[$0].profondita == livello } ? [tutte] : struttura.condizioni(tutte, livello)
            let sue = condizioni.filter(riguarda)
            guard !sue.isEmpty else { return nil }
            let on = parole.first { $0.posizione > join && $0.testo == "ON" }?.posizione
            let seguente = parole.first { $0.posizione > join && ["JOIN", "LEFT", "INNER", "CROSS", "NATURAL", "WHERE"].contains($0.testo) }?.posizione ?? da
            return FiltroDopoLeftJoin(fineDiOn: on.flatMap { $0 < seguente ? seguente - 1 : nil }, dove: da..<fine, condizioni: sue, altre: condizioni.filter { !sue.contains($0) })
        }
    }

    /// Vero se una condizione alterna AND e OR senza parentesi: AND si calcola per primo.
    var alternaAndOr: Bool {
        let struttura = Struttura(comando: elementi)
        let confini: Set<String> = ["SELECT", "FROM", "JOIN", "LEFT", "ON", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "WHEN", "THEN", "ELSE", "END",
                                    "UNION", "EXCEPT", "INTERSECT"]
        return elementi.indices.contains { i in
            guard elementi[i].e("OR") else { return false }
            let livello = elementi[i].profondita
            func conAnd(_ posizioni: [Int]) -> Bool {
                for j in posizioni where elementi[j].profondita <= livello {
                    if elementi[j].profondita < livello || confini.contains(elementi[j].maiuscolo) { return false }
                    if elementi[j].e("AND"), !struttura.limiteDiBetween(j) { return true }
                }
                return false
            }
            return conAnd((0..<i).reversed()) || conAnd(Array((i + 1)..<elementi.count))
        }
    }

    /// Vero se una chiamata a ROUND chiede proprio queste cifre decimali.
    func arrotonda(a decimali: Int) -> Bool {
        elementi.indices.contains { i in
            guard uguali(elementi[i].nomePulito, "ROUND"), i + 1 < elementi.count, elementi[i + 1].tipo == .apre else { return false }
            let chiusa = dopoParentesi(i + 1) - 1
            return elementi[chiusa - 1].testo == "\(decimali)" && elementi[chiusa - 2].tipo == .virgola
        }
    }

    // MARK: Identificativi scritti a mano

    /// I confronti fra una colonna id e un valore preciso: `id = 4`, `id <> 4`, `id IN (4, 9)`,
    /// `CASE id WHEN 4`. Servono a riconoscere gli elenchi ricavati dal risultato.
    public var identificativiScritti: Set<IdentificativoScritto> {
        var trovati: Set<IdentificativoScritto> = []
        let confronti = ["=", "==", "<>", "!="]
        func eColonnaId(_ i: Int) -> String? {
            guard elementi.indices.contains(i), elementi[i].eNome else { return nil }
            let nome = elementi[i].nomePulito.lowercased()
            return nome == "id" || nome.hasSuffix("_id") ? nome : nil
        }
        // «SET tecnico_id = 5» scrive un valore: a scegliere le righe è WHERE.
        func assegnata(_ i: Int) -> Bool {
            guard i > 0, elementi[i].profondita == 0, elementi[i - 1].e("SET") || elementi[i - 1].tipo == .virgola else { return false }
            return elementi[..<i].last { $0.profondita == 0 && ["SET", "WHERE", "FROM"].contains($0.maiuscolo) }?.e("SET") == true
        }
        for i in elementi.indices where !assegnata(i) {
            if let colonna = eColonnaId(i) {
                // Il nome potrebbe essere un alias: «AS id» non è un confronto.
                if i > 0, elementi[i - 1].e("AS") { continue }
                var j = i + 1
                guard j < elementi.count else { continue }
                if elementi[j].tipo == .operatore, confronti.contains(elementi[j].testo) {
                    j += 1
                    if j < elementi.count, elementi[j].tipo == .numero || elementi[j].tipo == .testo {
                        trovati.insert(.init(colonna: colonna, valore: elementi[j].valoreTesto ?? elementi[j].testo))
                    }
                } else if elementi[j].e("IS"), j + 1 < elementi.count, elementi[j + 1].tipo == .numero {
                    trovati.insert(.init(colonna: colonna, valore: elementi[j + 1].testo))
                } else if elementi[j].e("IN") || (elementi[j].e("NOT") && j + 1 < elementi.count && elementi[j + 1].e("IN")) {
                    j += elementi[j].e("NOT") ? 2 : 1
                    guard j < elementi.count, elementi[j].tipo == .apre else { continue }
                    let fine = dopoParentesi(j)
                    let interni = elementi[(j + 1)..<max(j + 1, fine - 1)]
                    // Una sottoquery è lecita; un elenco di valori no.
                    guard interni.allSatisfy({ $0.tipo == .numero || $0.tipo == .testo || $0.tipo == .virgola }) else { continue }
                    for valore in interni where valore.tipo != .virgola {
                        trovati.insert(.init(colonna: colonna, valore: valore.valoreTesto ?? valore.testo))
                    }
                }
                if i > 0, elementi[i - 1].tipo == .operatore, confronti.contains(elementi[i - 1].testo),
                   i > 1, elementi[i - 2].tipo == .numero {
                    trovati.insert(.init(colonna: colonna, valore: elementi[i - 2].testo))
                }
            }
            if elementi[i].e("CASE") {
                var j = i + 1
                if elementi.indices.contains(j + 1), elementi[j].eNome, elementi[j + 1].tipo == .punto { j += 2 }
                guard let colonna = eColonnaId(j) else { continue }
                let livello = elementi[i].profondita
                for k in (j + 1)..<elementi.count where elementi[k].profondita == livello {
                    if elementi[k].e("END") { break }
                    if elementi[k].e("WHEN"), k + 1 < elementi.count, elementi[k + 1].tipo == .numero {
                        trovati.insert(.init(colonna: colonna, valore: elementi[k + 1].testo))
                    }
                }
            }
        }
        // Nessuna riga ha id zero: «tecnico_id <> 0» esclude solo i valori assenti. Un id è un numero:
        // «id = 'pagato'» è un altro errore.
        return trovati.filter { Int($0.valore).map { $0 != 0 } ?? false }
    }

    // MARK: Legami

    /// Le uguaglianze fra colonne di tabelle diverse scritte nella query, comprese quelle
    /// espresse con IN e una sottoquery o con USING.
    func legamiScritti(in scenario: Scenario) -> Set<Legame> {
        let risolutore = Risolutore(elementi: elementi, scenario: scenario)
        var trovati: Set<Legame> = []

        func registra(_ a: ColonnaLetta?, _ b: ColonnaLetta?) {
            guard let a, let b else { return }
            for legame in scenario.legami {
                let da = ColonnaLetta(tabella: legame.daTabella, colonna: legame.daColonna)
                let verso = ColonnaLetta(tabella: legame.aTabella, colonna: legame.aColonna)
                if (a == da && b == verso) || (a == verso && b == da) { trovati.insert(legame) }
            }
        }

        for i in elementi.indices {
            if elementi[i].tipo == .operatore, ["=", "=="].contains(elementi[i].testo) {
                registra(risolutore.colonna(cheFinisceIn: i - 1), risolutore.colonna(cheIniziaIn: i + 1))
            }
            if elementi[i].e("IN"), i + 2 < elementi.count, elementi[i + 1].tipo == .apre,
               elementi[i + 2].e("SELECT") {
                let sinistra = i > 0 && elementi[i - 1].e("NOT") ? i - 2 : i - 1
                var j = i + 3
                if j < elementi.count, elementi[j].e("DISTINCT") || elementi[j].e("ALL") { j += 1 }
                registra(risolutore.colonna(cheFinisceIn: sinistra), risolutore.colonna(cheIniziaIn: j))
            }
        }
        return trovati
    }
}

private struct Struttura: StrutturaComando {
    let comando: [TokenSQL]
}

/// Collega gli alias e i nomi di colonna alle tabelle dello scenario.
private struct Risolutore {
    let elementi: [TokenSQL]
    let scenario: Scenario
    private var alias: [String: Set<String>] = [:]

    init(elementi: [TokenSQL], scenario: Scenario) {
        self.elementi = elementi
        self.scenario = scenario
        for i in elementi.indices where elementi[i].eNome {
            guard let tabella = scenario.tabella(elementi[i].nomePulito)?.nome, i > 0,
                  elementi[i - 1].e("FROM") || elementi[i - 1].e("JOIN") || elementi[i - 1].e("UPDATE")
                    || elementi[i - 1].e("INTO") || elementi[i - 1].tipo == .virgola
                    || (elementi[i - 1].tipo == .punto) || elementi[i - 1].tipo == .apre
            else { continue }
            alias[tabella, default: []].insert(tabella)
            var j = i + 1
            if j < elementi.count, elementi[j].e("AS") { j += 1 }
            if j < elementi.count, elementi[j].eNome {
                alias[elementi[j].nomePulito.lowercased(), default: []].insert(tabella)
            }
        }
    }

    /// La colonna scritta a sinistra di un operatore: `a.id` oppure `id`.
    func colonna(cheFinisceIn i: Int) -> ColonnaLetta? {
        guard elementi.indices.contains(i), elementi[i].eNome else { return nil }
        if i >= 2, elementi[i - 1].tipo == .punto, elementi[i - 2].eNome {
            return risolvi(qualificatore: elementi[i - 2].nomePulito, colonna: elementi[i].nomePulito)
        }
        return risolvi(qualificatore: nil, colonna: elementi[i].nomePulito)
    }

    func colonna(cheIniziaIn i: Int) -> ColonnaLetta? {
        guard elementi.indices.contains(i), elementi[i].eNome else { return nil }
        if i + 2 < elementi.count, elementi[i + 1].tipo == .punto, elementi[i + 2].eNome {
            return risolvi(qualificatore: elementi[i].nomePulito, colonna: elementi[i + 2].nomePulito)
        }
        return risolvi(qualificatore: nil, colonna: elementi[i].nomePulito)
    }

    private func risolvi(qualificatore: String?, colonna: String) -> ColonnaLetta? {
        let nome = colonna.lowercased()
        let proprietarie = scenario.tabelle.filter { $0.campi.contains(nome) }.map(\.nome)
        if let qualificatore, let candidate = alias[qualificatore.lowercased()] {
            let compatibili = candidate.filter { proprietarie.contains($0) }
            if compatibili.count == 1, let tabella = compatibili.first {
                return ColonnaLetta(tabella: tabella, colonna: nome)
            }
        }
        // Senza qualificatore, o con quello di una CTE, basta che il nome sia di una sola tabella.
        if proprietarie.count == 1 { return ColonnaLetta(tabella: proprietarie[0], colonna: nome) }
        // Un id senza qualificatore appartiene all'unica tabella nominata che lo possiede.
        if qualificatore == nil {
            let nominate = Set(alias.values.flatMap { $0 }).filter { proprietarie.contains($0) }
            if nominate.count == 1, let tabella = nominate.first {
                return ColonnaLetta(tabella: tabella, colonna: nome)
            }
        }
        return nil
    }
}

/// L'analisi dell'intera risposta.
public struct AnalisiSQL: Sendable {
    public let istruzioni: [AnalisiIstruzione]

    public init(_ sql: String) {
        var gruppi: [[TokenSQL]] = [[]]
        for elemento in LettoreSQL.leggi(sql) {
            switch elemento.tipo {
            case .spazio, .commento: continue
            case .puntoEVirgola where elemento.profondita == 0: gruppi.append([])
            default: gruppi[gruppi.count - 1].append(elemento)
            }
        }
        istruzioni = gruppi.filter { !$0.isEmpty }.map(AnalisiIstruzione.init)
    }

    /// Vero se il testo non contiene alcun comando.
    public var vuota: Bool { istruzioni.isEmpty }
}

func uguali(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
