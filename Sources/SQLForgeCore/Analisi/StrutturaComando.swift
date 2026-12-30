/// Domande sulla forma di un comando: in quale query e in quale sua parte si trova una posizione, quali parentesi
/// la racchiudono, se lì si scrive una condizione o un valore. Valgono anche quando il comando è sbagliato.
protocol StrutturaComando {
    /// Gli elementi di una sola istruzione, senza spazi, commenti e punto e virgola.
    var comando: [TokenSQL] { get }
}

private let confronti: Set<String> = ["=", "==", "<>", "!=", "<", ">", "<=", ">=", "IS", "IN", "LIKE", "GLOB", "BETWEEN"]

extension StrutturaComando {
    var verbo: String { comando.first?.maiuscolo ?? "" }

    func elemento(_ i: Int) -> TokenSQL? { comando.indices.contains(i) ? comando[i] : nil }

    /// La colonna che comincia nella posizione `i`: «o.stato» per intero, oppure l'elemento da solo.
    func riferimento(_ i: Int) -> String {
        guard comando[i].eNome, elemento(i + 1)?.tipo == .punto, let colonna = elemento(i + 2), colonna.eNome else { return comando[i].testo }
        return "\(comando[i].testo).\(colonna.testo)"
    }

    /// Lo stesso, per la colonna che finisce nella posizione `i`.
    func riferimento(cheFinisceIn i: Int) -> String {
        elemento(i - 1)?.tipo == .punto && elemento(i - 2)?.eNome == true ? riferimento(i - 2) : comando[i].testo
    }

    /// Gli elementi come sono scritti nel comando, con uno spazio dove ne avevano almeno uno.
    func scritto(_ parte: Range<Int>) -> String {
        parte.reduce(into: "") { testo, i in
            if i > parte.lowerBound, comando[i - 1].intervallo.upperBound != comando[i].intervallo.lowerBound { testo += " " }
            testo += comando[i].testo
        }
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

    /// Un numero con la virgola dei decimali, come 10,5: SQL ci vede due numeri.
    /// - Parameter i: la posizione della virgola.
    /// - Returns: il numero come si scrive in SQL. «1.500,00» diventa 1500.00.
    func conDecimali(_ i: Int) -> String? {
        guard elemento(i)?.tipo == .virgola, let prima = elemento(i - 1), let dopo = elemento(i + 1), prima.tipo == .numero, dopo.tipo == .numero,
              prima.intervallo.upperBound == comando[i].intervallo.lowerBound, comando[i].intervallo.upperBound == dopo.intervallo.lowerBound
        else { return nil }
        let migliaia = prima.testo.wholeMatch(of: #/[1-9]\d{0,2}\.\d{3}/#) != nil
        return "\(migliaia ? prima.testo.replacingOccurrences(of: ".", with: "") : prima.testo).\(dopo.testo)"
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

    /// La parentesi aperta che corrisponde a quella chiusa nella posizione `i`.
    func apertura(di i: Int) -> Int? {
        comando[..<i].lastIndex { $0.tipo == .apre && $0.profondita == comando[i].profondita }
    }

    /// Quante parentesi racchiudono la posizione `i`, contate come nella profondità degli elementi.
    func livello(_ i: Int) -> Int { aperte(prima: i).count + (comando.first?.profondita ?? 0) }

    /// Vero se la posizione `i` è fra le parentesi di OVER.
    func inOver(_ i: Int) -> Bool { aperte(prima: i).last.map { elemento($0 - 1)?.e("OVER") == true } ?? false }

    /// La parte di un CASE ancora aperto in cui si trova la posizione `i`: CASE, WHEN, THEN o ELSE.
    func parteDiCase(_ i: Int) -> String? { caseAperto(i)?.parte }

    /// Il CASE che contiene la posizione `i`: dove comincia, la parte in cui si trova `i` e il primo WHEN.
    private func caseAperto(_ i: Int) -> (inizio: Int, parte: String, when: Int?)? {
        let livello = livello(i), inizio = (aperte(prima: i).last ?? -1) + 1
        var aperti: [(inizio: Int, parte: String, when: Int?)] = []
        for j in inizio..<max(inizio, min(i, comando.count)) where comando[j].tipo == .parolaChiave && comando[j].profondita == livello {
            switch comando[j].maiuscolo {
            case "CASE": aperti.append((j, "CASE", nil))
            case "WHEN", "THEN", "ELSE":
                guard !aperti.isEmpty else { continue }
                aperti[aperti.count - 1].parte = comando[j].maiuscolo
                if comando[j].e("WHEN"), aperti[aperti.count - 1].when == nil { aperti[aperti.count - 1].when = j }
            case "END": _ = aperti.popLast()
            default: break
            }
        }
        return aperti.last
    }

    /// Ciò che è scritto dopo CASE, se nella posizione `i` va un valore da confrontare con quello: citta in «CASE citta WHEN 'Roma'».
    func valoreDiCase(_ i: Int) -> Range<Int>? {
        guard let aperto = caseAperto(i), aperto.parte == "WHEN", let when = aperto.when, when > aperto.inizio + 1 else { return nil }
        return aperto.inizio + 1..<when
    }

    /// END che chiude il CASE aperto nella posizione `i`. Quello di un CASE scritto dopo non conta.
    func fineDelCase(_ i: Int) -> Int? {
        let livello = livello(i)
        var interni = 0
        for j in min(i, comando.count)..<comando.count where comando[j].profondita <= livello {
            if comando[j].profondita < livello { return nil }
            if comando[j].e("CASE") { interni += 1 }
            guard comando[j].e("END") else { continue }
            if interni == 0 { return j }
            interni -= 1
        }
        return nil
    }

    /// Per due valori scritti nello stesso WHEN: «WHEN 'Roma' THEN 'grande' WHEN 'Milano' THEN 'grande'».
    func unWhenPerValore(_ primo: Int, _ secondo: Int) -> String {
        guard let then = comando.indices[secondo...].first(where: { comando[$0].e("THEN") }), let risultato = elemento(then + 1),
              risultato.tipo == .testo || risultato.tipo == .numero, elemento(then + 2)?.tipo == .parolaChiave
        else { return "Scrivi un WHEN per ogni valore, ciascuno con il suo THEN." }
        return "Scrivi " + [primo, secondo].map { "WHEN \(comando[$0].testo) THEN \(risultato.testo)" }.joined(separator: " ") + "."
    }

    /// Le singole condizioni di una parte della query, unite fra loro da AND e OR.
    func condizioni(_ parte: Range<Int>?, _ livello: Int) -> [Range<Int>] {
        guard let parte, !parte.isEmpty else { return [] }
        let unioni = parte.filter { (comando[$0].e("AND") && !limiteDiBetween($0) || comando[$0].e("OR")) && comando[$0].profondita == livello }
        return zip([parte.lowerBound] + unioni.map { $0 + 1 }, unioni + [parte.upperBound]).filter { $0 < $1 }.map { $0..<$1 }
    }

    /// Vero se nella posizione `i` si sta scrivendo una condizione.
    func inCondizione(_ i: Int) -> Bool {
        if let parte = parteDiCase(i) { return parte == "WHEN" && valoreDiCase(i) == nil }
        if let aperta = aperte(prima: i).last, elemento(aperta - 1)?.e("CHECK") == true { return true }
        return !inOver(i) && ["WHERE", "HAVING", "ON"].contains(clausola(i))
    }

    /// Vero se l'elemento `i` confronta due valori.
    func eConfronto(_ i: Int) -> Bool { elemento(i).map { confronti.contains($0.maiuscolo) && !$0.eNome } ?? false }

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
