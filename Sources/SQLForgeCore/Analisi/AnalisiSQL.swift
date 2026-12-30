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
            // ROW_NUMBER ( ) OVER ( … ) AS nome
            guard elementi[i].e("OVER"), i >= 3, i + 1 < elementi.count, elementi[i + 1].tipo == .apre,
                  ["ROW_NUMBER", "RANK", "DENSE_RANK"].contains(elementi[i - 3].maiuscolo) else { return nil }
            let dopo = dopoParentesi(i + 1), livello = elementi[i + 1].profondita + 1
            let finestra = elementi[(i + 2)..<max(i + 2, dopo - 1)]
            guard !finestra.contains(where: { $0.profondita == livello && $0.e("PARTITION") }) else { return nil }
            var j = dopo
            if j < elementi.count, elementi[j].e("AS") { j += 1 }
            return (i - 3, j < elementi.count && elementi[j].eNome ? elementi[j].nomePulito : nil,
                    finestra.filter { $0.profondita == livello && $0.tipo == .virgola }.count + 1)
        }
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

    public var nomiCTE: [String] {
        var nomi: [String] = []
        var i = 0
        while i < elementi.count {
            guard elementi[i].e("WITH") else { i += 1; continue }
            let livello = elementi[i].profondita
            var j = i + 1
            if j < elementi.count, elementi[j].e("RECURSIVE") { j += 1 }
            while j < elementi.count, elementi[j].eNome {
                let nome = elementi[j].nomePulito
                j += 1
                // Elenco facoltativo dei nomi di colonna.
                if j < elementi.count, elementi[j].tipo == .apre { j = dopoParentesi(j) }
                guard j < elementi.count, elementi[j].e("AS") else { break }
                j += 1
                if j < elementi.count, elementi[j].e("NOT") { j += 1 }
                if j < elementi.count, elementi[j].e("MATERIALIZED") { j += 1 }
                guard j < elementi.count, elementi[j].tipo == .apre else { break }
                nomi.append(nome)
                j = dopoParentesi(j)
                guard j < elementi.count, elementi[j].tipo == .virgola,
                      elementi[j].profondita == livello else { break }
                j += 1
            }
            i += 1
        }
        return nomi
    }

    /// Quante copie delle CTE può creare SQLite preparando la query: il prodotto di quante volte
    /// ciascuna viene letta.
    var copieCTE: Double {
        // Ogni nome compare già una volta dove la CTE è definita.
        var letture = Dictionary(nomiCTE.map { ($0.lowercased(), -1) }) { a, _ in a }
        guard !letture.isEmpty else { return 1 }
        for (i, elemento) in elementi.enumerated() where elemento.eNome {
            // «totali.somma» nomina una colonna, non legge la CTE.
            if i + 1 < elementi.count, elementi[i + 1].tipo == .punto { continue }
            letture[elemento.nomePulito.lowercased()]? += 1
        }
        return letture.values.reduce(1) { $0 * Double(max(1, $1)) }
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
        // In «pos = 1» il numero è il primo posto di una classifica, non un valore letto nei dati.
        let classifica = elementi.contains { $0.e("OVER") }
        return elementi.indices.dropFirst().contains { i in
            guard elementi[i].tipo == .numero || elementi[i].tipo == .testo, !(classifica && elementi[i].testo == "1") else { return false }
            return ["=", "==", "<>", "!=", "<", ">", "<=", ">=", "LIKE", "BETWEEN"].contains(elementi[i - 1].maiuscolo)
                || i > 1 && elementi[i - 1].tipo == .apre && elementi[i - 2].e("IN")
        }
    }

    /// Vero se conta anche il valore di confine: «prezzo > 300» o «prezzo >= 300».
    var confrontaAlConfine: Bool { elementi.contains { ["<", ">", "<=", ">=", "BETWEEN"].contains($0.maiuscolo) } }

    var raggruppa: Bool { elementi.contains { $0.e("GROUP") } }

    /// Vero se la query collega più tabelle.
    var usaJoin: Bool { elementi.contains { $0.e("JOIN") } }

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
