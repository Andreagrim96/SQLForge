import Foundation

/// Ciò che si sa di un errore segnalato da SQLite: il messaggio e l'istruzione che lo ha causato.
struct CasoErrore: StrutturaComando {
    let messaggio: String
    let scenario: Scenario?
    /// Gli elementi dell'istruzione sbagliata, senza spazi, commenti e punto e virgola finale.
    let comando: [TokenSQL]
    /// L'elemento su cui SQLite si è fermato. Vale `comando.count` se è il punto e virgola finale.
    let punto: Int?
    /// Prima di questa istruzione ce n'è un'altra, chiusa dal punto e virgola.
    let seguePuntoEVirgola: Bool
    /// La prima parola dell'istruzione seguente.
    let seguente: TokenSQL?
    /// Le tabelle e le viste create dalle istruzioni precedenti.
    let creati: [String]
    /// La prima parola di ogni istruzione precedente.
    let verbiPrecedenti: [String]
    /// Un commento contiene FROM: di solito ha nascosto il resto della query.
    let fromCommentato: Bool

    /// - Parameters:
    ///   - testo: tutti gli elementi del testo eseguito.
    ///   - indicato: l'elemento indicato da SQLite, se c'è.
    init(_ errore: ErroreSQL, testo: [TokenSQL], indicato: TokenSQL?, scenario: Scenario?) {
        let elementi = testo.filter { $0.tipo != .spazio && $0.tipo != .commento }
        let qui = indicato.flatMap { elementi.firstIndex(of: $0) }
        messaggio = errore.messaggio
        self.scenario = scenario
        fromCommentato = testo.contains { $0.tipo == .commento && $0.maiuscolo.contains("FROM ") }
        let precedenti: ArraySlice<TokenSQL>
        if let qui {
            let inizio = (elementi[..<qui].lastIndex { $0.tipo == .puntoEVirgola } ?? -1) + 1
            precedenti = elementi[..<inizio]
            let fine = elementi[qui...].firstIndex { $0.tipo == .puntoEVirgola } ?? elementi.count
            comando = Array(elementi[inizio..<fine])
            punto = qui - inizio
            seguePuntoEVirgola = inizio > 0
            seguente = elementi[fine...].first { $0.tipo != .puntoEVirgola }
        } else {
            // SQLite conta le istruzioni saltando quelle vuote.
            let istruzioni = elementi.split { $0.tipo == .puntoEVirgola }
            let i = min(errore.istruzione, istruzioni.count - 1)
            comando = i < 0 ? [] : Array(istruzioni[i])
            punto = nil
            seguePuntoEVirgola = i > 0
            seguente = i + 1 < istruzioni.count ? istruzioni[i + 1].first : nil
            precedenti = i > 0 ? elementi[..<istruzioni[i].startIndex] : []
        }
        verbiPrecedenti = precedenti.split { $0.tipo == .puntoEVirgola }.compactMap { $0.first?.maiuscolo }
        creati = precedenti.indices.filter { precedenti[$0].e("TABLE") || precedenti[$0].e("VIEW") }.compactMap { i in
            precedenti[(i + 1)...].first { !$0.e("IF") && !$0.e("NOT") && !$0.e("EXISTS") }
        }.filter(\.eNome).map(\.nomePulito)
    }

    // MARK: Il messaggio

    func contiene(_ parti: String...) -> Bool { parti.contains { messaggio.contains($0) } }

    func dopo(_ prefisso: String) -> String? {
        messaggio.hasPrefix(prefisso) ? String(messaggio.dropFirst(prefisso.count)) : nil
    }

    func fra(_ inizio: String, _ fine: String) -> String? {
        guard let a = messaggio.range(of: inizio),
              let b = messaggio.range(of: fine, range: a.upperBound..<messaggio.endIndex) else { return nil }
        return String(messaggio[a.upperBound..<b.lowerBound])
    }

    // MARK: I nomi

    /// Una tabella dell'archivio nominata nell'istruzione, con il nome che vi riceve.
    struct Citazione {
        let tabella: TabellaScenario
        let alias: String?
    }

    var citate: [Citazione] {
        comando.indices.dropFirst().compactMap { i in
            guard comando[i].eNome, let tabella = scenario?.tabella(comando[i].nomePulito),
                  comando[i - 1].tipo == .virgola
                    || ["FROM", "JOIN", "INTO", "UPDATE", "ON"].contains(comando[i - 1].maiuscolo),
                  elemento(i + 1)?.tipo != .punto else { return nil }
            let seguente = comando[(i + 1)...].drop { $0.e("AS") }.first
            return Citazione(tabella: tabella, alias: seguente.flatMap { $0.eNome ? $0.testo : nil })
        }
    }

    /// I nomi dati con AS alle colonne del risultato.
    var nomiDati: [String] {
        comando.indices.dropFirst().filter { comando[$0].eNome && comando[$0 - 1].e("AS") }.map { comando[$0].nomePulito }
    }

    /// Le CTE definite nell'istruzione, anche quando il resto non è corretto.
    var nomiCTE: [String] { AnalisiIstruzione(elementi: comando).nomiCTE }

    /// Vero se il nome è quello di una tabella dell'archivio o di una CTE.
    func eTabella(_ nome: String) -> Bool {
        scenario?.tabella(nome) != nil || nomiCTE.contains { uguali($0, nome) }
    }

    /// Il primo valore fra le parentesi di una funzione, se è una colonna.
    func argomento(di funzione: Int) -> String? {
        guard elemento(funzione + 1)?.tipo == .apre, elemento(funzione + 2)?.eNome == true else { return nil }
        let colonna = riferimento(funzione + 2), fine = funzione + (elemento(funzione + 3)?.tipo == .punto ? 5 : 3)
        return [.chiude, .virgola].contains(elemento(fine)?.tipo) ? colonna : nil
    }

    /// Il nome della CTE o della sottoquery che contiene la posizione `i`, se ne ha uno.
    func queryConNome(cheContiene i: Int) -> String? {
        for aperta in aperte(prima: i).reversed() where elemento(aperta + 1)?.e("SELECT") == true {
            // «WITH t AS (…)»
            if elemento(aperta - 1)?.e("AS") == true, let nome = elemento(aperta - 2), nome.eNome { return nome.nomePulito }
            // «FROM (…) t», «FROM (…) AS t»
            guard elemento(aperta - 1)?.e("IN") != true, let fine = chiusura(di: aperta),
                  let dopo = comando[(fine + 1)...].first(where: { !$0.e("AS") }) else { return nil }
            return dopo.eNome && ["FROM", "JOIN"].contains(clausola(aperta)) ? dopo.nomePulito : nil
        }
        return nil
    }

    /// La CTE da cui legge la query che contiene la posizione `i`, se non legge altro.
    func unicaCTE(attornoA i: Int) -> String? {
        let query = query(attornoA: i)
        let lette = query.filter { j in
            comando[j].eNome && comando[j].profondita == comando[query.lowerBound].profondita && ["FROM", "JOIN"].contains(elemento(j - 1)?.maiuscolo)
        }
        guard lette.count == 1, let nome = lette.first.map({ comando[$0].nomePulito }), nomiCTE.contains(where: { uguali($0, nome) }) else { return nil }
        return nome
    }

    /// Una tabella, una CTE o una query fra parentesi letta dopo FROM o JOIN.
    struct Fonte {
        /// Manca se è una query fra parentesi.
        let nome: String?
        /// Come la chiama il resto della query.
        let chiamata: String
    }

    /// Ciò che può usare la query che contiene la posizione `i`: le sue fonti e, se è fra parentesi, quelle della query attorno.
    /// Una CTE invece vede soltanto le proprie.
    func fonti(visteDa i: Int) -> [Fonte] {
        var query = [query(attornoA: i)]
        for aperta in aperte(prima: i).reversed() where elemento(aperta + 1)?.e("SELECT") == true || elemento(aperta + 1)?.e("WITH") == true {
            if elemento(aperta - 1)?.e("AS") == true { break }
            query.append(self.query(attornoA: aperta))
        }
        return query.filter { !$0.isEmpty }.flatMap { query in
            query.compactMap { j -> Fonte? in
                guard comando[j].profondita == comando[query.lowerBound].profondita, let prima = elemento(j - 1) else { return nil }
                let introduce = ["FROM", "JOIN", "UPDATE"].contains(prima.maiuscolo) && prima.tipo == .parolaChiave
                guard introduce || prima.tipo == .virgola && ["FROM", "JOIN", "ON"].contains(clausola(j)) else { return nil }
                // «main.clienti c», «(SELECT …) AS t»
                let fine = comando[j].tipo == .apre ? chiusura(di: j) ?? j : elemento(j + 1)?.tipo == .punto ? j + 2 : j
                let nome = elemento(fine).flatMap { $0.eNome ? $0.nomePulito : nil }
                let dopo = elemento(fine + 1)?.e("AS") == true ? elemento(fine + 2) : elemento(fine + 1)
                let alias = dopo.flatMap { $0.eNome ? $0.nomePulito : nil }
                return (alias ?? nome).map { Fonte(nome: nome, chiamata: $0) }
            }
        }
    }

    /// Gli elementi della query di una CTE, senza le parentesi e senza ciò che sta in quelle interne.
    private func query(dellaCTE nome: String) -> [Int] {
        guard let query = AnalisiIstruzione(elementi: comando).query(dellaCTE: nome) else { return [] }
        return query.filter { comando[$0].profondita == comando[query.lowerBound].profondita + 1 }
    }

    /// Vero se la CTE dà sempre una riga sola, perché riassume una tabella intera o non ne legge nessuna.
    func daUnaRiga(_ cte: String) -> Bool {
        let query = query(dellaCTE: cte), parole = Set(query.map { comando[$0].maiuscolo })
        guard !query.isEmpty, parole.isDisjoint(with: ["GROUP", "OVER", "UNION"]) else { return false }
        return !parole.contains("FROM") || query.contains { ["COUNT", "SUM", "AVG", "MIN", "MAX"].contains(comando[$0].maiuscolo) && elemento($0 + 1)?.tipo == .apre }
    }

    /// Come si legge la prima colonna di una CTE: con il suo nome, oppure con * se non ne ha uno ma è l'unica.
    func primaColonna(dellaCTE nome: String) -> String? {
        let query = query(dellaCTE: nome), fine = query.first { comando[$0].tipo == .virgola || comando[$0].e("FROM") }
        guard let ultimo = fine.map({ $0 - 1 }) ?? query.last else { return nil }
        return comando[ultimo].eNome ? comando[ultimo].nomePulito : fine.map { comando[$0].e("FROM") } ?? true ? "*" : nil
    }

    /// Le colonne della tabella che il comando sta creando.
    var colonneCreate: [String] {
        guard verbo == "CREATE", comando.contains(where: { $0.e("TABLE") }) else { return [] }
        return comando.indices.dropFirst().filter { i in
            comando[i].eNome && comando[i].profondita == 1 && [.apre, .virgola].contains(comando[i - 1].tipo)
        }.map { comando[$0].nomePulito }
    }

    /// Vero se il nome può precedere un punto: è una tabella letta dalla query, o il nome che vi riceve.
    func precedeUnPunto(_ nome: String) -> Bool {
        citate.contains { uguali($0.alias ?? $0.tabella.nome, nome) }
            || comando.indices.contains { comando[$0].eNome && uguali(comando[$0].nomePulito, nome) && elemento($0 + 1)?.tipo == .punto }
    }

    /// Vero se nella posizione `i` ci si aspetta un valore: dopo un confronto, in un elenco, in un CASE.
    func attendeUnValore(_ i: Int) -> Bool {
        guard let prima = elemento(i - 1) else { return false }
        if let dopo = elemento(i + 1) {
            // «c.nome» e «LENGTH(…)» non sono testi, e nemmeno ciò che entra in un calcolo.
            let attaccato = comando[i].intervallo.upperBound == dopo.intervallo.lowerBound
            if dopo.tipo == .punto || dopo.tipo == .apre || ["+", "*", "/", "%"].contains(dopo.testo) || dopo.testo == "-" && !attaccato {
                return false
            }
        }
        if ["=", "==", "<>", "!=", "<", ">", "<=", ">=", "||"].contains(prima.testo) { return true }
        if ["LIKE", "GLOB", "BETWEEN", "THEN", "ELSE"].contains(prima.maiuscolo) { return true }
        if prima.e("WHEN"), valoreDiCase(i) != nil { return true }
        if prima.e("AND"), limiteDiBetween(i - 1) { return true }
        // Un elenco dopo IN o VALUES, oppure un argomento dopo il primo, come in COALESCE(email, …).
        guard let aperta = aperte(prima: i).last, let introduce = elemento(aperta - 1) else { return false }
        if introduce.e("IN") || introduce.e("VALUES") { return prima.tipo == .apre || prima.tipo == .virgola }
        if introduce.tipo == .virgola, comando[..<aperta].contains(where: { $0.e("VALUES") }) {
            return prima.tipo == .apre || prima.tipo == .virgola
        }
        return introduce.tipo == .nome && prima.tipo == .virgola && !comando[..<aperta].contains { $0.e("INTO") }
    }

    /// Le parole che formano un testo scritto senza apici, come Reggio Emilia o anna@mail.it.
    func testoContinuo(da i: Int) -> String {
        var testo = comando[i].nomePulito, fine = i
        while let dopo = elemento(fine + 1) {
            let attaccato = comando[fine].intervallo.upperBound == dopo.intervallo.lowerBound
            let parola = dopo.tipo == .nome || dopo.tipo == .numero
            guard parola || attaccato && (dopo.testo == "-" || dopo.tipo == .punto || dopo.tipo == .parametro) else { break }
            testo += (attaccato ? "" : " ") + dopo.testo
            fine += 1
        }
        return testo
    }
}
