import Foundation

/// Ciò che si sa di un errore segnalato da SQLite: il messaggio e l'istruzione che lo ha causato.
struct CasoErrore {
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

    /// - Parameters:
    ///   - elementi: tutto il testo eseguito, senza spazi né commenti.
    ///   - qui: l'elemento indicato da SQLite, se c'è.
    init(_ errore: ErroreSQL, elementi: [TokenSQL], qui: Int?, scenario: Scenario?) {
        messaggio = errore.messaggio
        self.scenario = scenario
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

    // MARK: L'istruzione

    var verbo: String { comando.first?.maiuscolo ?? "" }

    func elemento(_ i: Int) -> TokenSQL? { comando.indices.contains(i) ? comando[i] : nil }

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

    /// Vero se il nome può precedere un punto: è una tabella letta dalla query, o il nome che vi riceve.
    func precedeUnPunto(_ nome: String) -> Bool {
        citate.contains { uguali($0.alias ?? $0.tabella.nome, nome) }
            || comando.indices.contains { comando[$0].eNome && uguali(comando[$0].nomePulito, nome) && elemento($0 + 1)?.tipo == .punto }
    }

    /// La query più interna che contiene la posizione `i`: comincia dopo la parentesi che la racchiude,
    /// o dopo UNION, e finisce prima della parentesi chiusa o dell'UNION seguente.
    func query(attornoA i: Int) -> Range<Int> {
        let unioni: Set<String> = ["UNION", "EXCEPT", "INTERSECT"]
        var inizio = 0, chiuse = 0
        for j in stride(from: min(i, comando.count) - 1, through: 0, by: -1) {
            if comando[j].tipo == .chiude { chiuse += 1; continue }
            if comando[j].tipo == .apre {
                if chiuse > 0 { chiuse -= 1; continue }
                guard j + 1 < comando.count, comando[j + 1].e("SELECT") || comando[j + 1].e("WITH") else { continue }
                inizio = j + 1
                break
            }
            if chiuse == 0, unioni.contains(comando[j].maiuscolo), comando[j].tipo == .parolaChiave {
                inizio = j + (elemento(j + 1)?.e("ALL") == true ? 2 : 1)
                break
            }
        }
        guard inizio < comando.count else { return inizio..<inizio }
        let livello = comando[inizio].profondita
        let fine = comando.indices[max(inizio, min(i, comando.count))...].first { j in
            comando[j].profondita < livello
                || comando[j].profondita == livello && comando[j].tipo == .parolaChiave && unioni.contains(comando[j].maiuscolo)
        }
        return inizio..<(fine ?? comando.count)
    }

    /// Le parole chiave scritte direttamente nella query, non dentro le sue parentesi.
    func parole(_ query: Range<Int>) -> [(posizione: Int, testo: String)] {
        guard let primo = elemento(query.lowerBound), !query.isEmpty else { return [] }
        return query.filter { comando[$0].tipo == .parolaChiave && comando[$0].profondita == primo.profondita }
            .map { ($0, comando[$0].maiuscolo) }
    }

    /// La parte della query in cui si trova la posizione `i`: SELECT, FROM, JOIN, WHERE, GROUP…
    func clausola(_ i: Int) -> String? {
        let parti: Set<String> = ["SELECT", "FROM", "JOIN", "ON", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "SET", "VALUES", "INTO"]
        return parole(query(attornoA: i)).last { $0.posizione < i && parti.contains($0.testo) }?.testo
    }

    /// Le parentesi aperte prima della posizione `i` e non ancora chiuse, dalla più esterna.
    func aperte(prima i: Int) -> [Int] {
        var pila: [Int] = []
        for j in comando[..<min(i, comando.count)].indices {
            if comando[j].tipo == .apre { pila.append(j) } else if comando[j].tipo == .chiude { _ = pila.popLast() }
        }
        return pila
    }

    /// La parentesi che chiude quella aperta nella posizione `i`.
    func chiusura(di i: Int) -> Int? {
        comando.indices[(i + 1)...].first { comando[$0].tipo == .chiude && comando[$0].profondita == comando[i].profondita }
    }

    /// Quante parentesi racchiudono la posizione `i`, contate come nella profondità degli elementi.
    private func livello(_ i: Int) -> Int { aperte(prima: i).count + (comando.first?.profondita ?? 0) }

    /// Vero se la posizione `i` è fra le parentesi di OVER.
    func inOver(_ i: Int) -> Bool { aperte(prima: i).last.map { elemento($0 - 1)?.e("OVER") == true } ?? false }

    /// La parte di un CASE ancora aperto in cui si trova la posizione `i`: CASE, WHEN, THEN o ELSE.
    func parteDiCase(_ i: Int) -> String? {
        let livello = livello(i), inizio = (aperte(prima: i).last ?? -1) + 1
        var parti: [String] = []
        for elemento in comando[inizio..<min(i, comando.count)] where elemento.tipo == .parolaChiave && elemento.profondita == livello {
            switch elemento.maiuscolo {
            case "CASE": parti.append("CASE")
            case "WHEN", "THEN", "ELSE": if !parti.isEmpty { parti[parti.count - 1] = elemento.maiuscolo }
            case "END": _ = parti.popLast()
            default: break
            }
        }
        return parti.last
    }

    /// Vero se nella posizione `i` si sta scrivendo una condizione.
    func inCondizione(_ i: Int) -> Bool {
        if let parte = parteDiCase(i) { return parte == "WHEN" }
        if let aperta = aperte(prima: i).last, elemento(aperta - 1)?.e("CHECK") == true { return true }
        return !inOver(i) && ["WHERE", "HAVING", "ON"].contains(clausola(i))
    }

    private static let confronti: Set<String> = ["=", "==", "<>", "!=", "<", ">", "<=", ">=", "IS", "IN", "LIKE", "GLOB", "BETWEEN"]

    /// Vero se l'elemento `i` confronta due valori.
    func eConfronto(_ i: Int) -> Bool { elemento(i).map { Self.confronti.contains($0.maiuscolo) && !$0.eNome } ?? false }

    /// Vero se la condizione che arriva alla posizione `i` contiene già un confronto.
    func confronta(prima i: Int) -> Bool {
        let livello = livello(i)
        for j in stride(from: i - 1, through: 0, by: -1) where comando[j].profondita <= livello {
            if comando[j].profondita < livello { return false }
            if eConfronto(j) || comando[j].e("EXISTS") { return true }
            guard ["WHERE", "ON", "HAVING", "WHEN", "AND", "OR", "NOT"].contains(comando[j].maiuscolo) else { continue }
            // Una condizione fra parentesi è già completa.
            if limiteDiBetween(j) || elemento(j + 1)?.tipo == .apre { return true }
            if !comando[j].e("NOT") { return false }
        }
        return false
    }

    /// Vero se dalla posizione `i` comincia un confronto, come «scorte > 0» o «o.stato = 'pagato'».
    func iniziaUnConfronto(_ i: Int) -> Bool {
        guard let primo = elemento(i) else { return false }
        if primo.e("NOT") || primo.e("EXISTS") { return true }
        guard primo.eNome || primo.tipo == .numero || primo.tipo == .testo else { return false }
        var fine = i
        while elemento(fine + 1)?.tipo == .punto, elemento(fine + 2)?.eNome == true { fine += 2 }
        if elemento(fine + 1)?.tipo == .apre { fine = chiusura(di: fine + 1) ?? fine }
        return eConfronto(fine + 1) || elemento(fine + 1)?.e("NOT") == true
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
        var testo = comando[i].testo, fine = i
        while let dopo = elemento(fine + 1) {
            let attaccato = comando[fine].intervallo.upperBound == dopo.intervallo.lowerBound
            let parola = dopo.tipo == .nome || dopo.tipo == .numero
            guard parola || attaccato && (dopo.testo == "-" || dopo.tipo == .punto || dopo.tipo == .parametro) else { break }
            testo += (attaccato ? "" : " ") + dopo.testo
            fine += 1
        }
        return testo
    }

    /// Vero se l'AND nella posizione `i` separa i due limiti di BETWEEN, invece di unire due condizioni.
    func limiteDiBetween(_ i: Int) -> Bool {
        let livello = comando[i].profondita
        for j in stride(from: i - 1, through: 0, by: -1) where comando[j].profondita <= livello {
            if comando[j].profondita < livello { return false }
            if comando[j].e("BETWEEN") { return true }
            if ["AND", "OR", "WHERE", "ON", "HAVING", "SELECT"].contains(comando[j].maiuscolo) { return false }
        }
        return false
    }
}
