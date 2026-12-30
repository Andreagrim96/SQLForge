import Foundation

/// Apici, segni, virgole e abitudini prese da altri linguaggi.
extension ErroreDiScrittura {
    /// «'L'isola'» e «'Roma, 'Bari'»: il testo finisce al secondo apice, e il resto non si capisce più.
    func apostrofo(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard prima.tipo == .testo, qui.eNome || qui.tipo == .parolaChiave || qui.tipo == .numero,
              prima.intervallo.upperBound == qui.intervallo.lowerBound, let testo = prima.valoreTesto else { return nil }
        // «''Roma''»
        if testo.isEmpty { return "Un testo vuole un apice solo per parte: \(testoSQL(caso.testoContinuo(da: punto)))." }
        return Self.senzaApiceFinale(testo).map { Self.apiceCurvo($0) ?? "Forse manca l’apice che chiude \(testoSQL($0))." }
            ?? "Un apostrofo dentro un testo si scrive doppio: 'L''isola'."
    }

    /// «'Roma’»: il testo si apre con un apice dritto e si chiude con uno curvo, che per SQL ne fa parte.
    static func apiceCurvo(_ testo: some StringProtocol) -> String? {
        guard let ultimo = testo.last, "’‘´".contains(ultimo), testo.count > 1 else { return nil }
        return "L’apice che chiude \(testoSQL(String(testo.dropLast()))) è curvo: riscrivilo dritto."
    }

    /// Per «'Roma, 'Bari'» è Roma: il testo si è chiuso con l'apice che doveva aprire il seguente.
    private static func senzaApiceFinale(_ testo: String) -> String? {
        let parole = testo.split(separator: " ")
        guard let ultima = parole.last, let segno = ultima.last,
              ",(=<>".contains(segno) || ["LIKE", "BETWEEN", "AND", "OR", "THEN", "ELSE"].contains(ultima.uppercased()) else { return nil }
        let inizio = parole.prefix { !LettoreSQL.paroleChiave.contains($0.uppercased()) && !"=<>(".contains($0.first ?? " ") }
        let fine = inizio.firstIndex { $0.last == "," || $0.last == ")" }.map { $0 + 1 } ?? inizio.endIndex
        let voluto = inizio[..<fine].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",)"))
        return voluto.isEmpty ? nil : voluto
    }

    /// «LIKE Pen%», «LIKE %'on'%», «LIKE (%on%)»: il modello è un testo solo.
    var modelloDiLike: String? {
        guard let like = comando[..<punto].lastIndex(where: { $0.e("LIKE") }) else { return nil }
        let inizio = caso.elemento(like + 1)?.tipo == .apre ? like + 2 : like + 1
        func staccato(_ i: Int) -> Bool { i > inizio && comando[i - 1].intervallo.upperBound < comando[i].intervallo.lowerBound }
        var fine = inizio, modello = "", sparsi = false
        while let parte = caso.elemento(fine), fine == inizio || !caso.iniziaUnConfronto(fine) {
            // In «%on%» ON è solo un pezzo del testo cercato.
            let pezzo = parte.tipo == .parolaChiave && modello.last == "%" && (!staccato(fine) || caso.elemento(fine + 1)?.testo == "%")
            guard pezzo || parte.eNome || [.numero, .testo, .punto].contains(parte.tipo) || ["%", "-"].contains(parte.testo) else { break }
            let testo = parte.valoreTesto ?? parte.nomePulito
            // Lo spazio resta fra due parole, non accanto al simbolo %.
            if staccato(fine) {
                sparsi = true
                if modello.last != "%", testo.first != "%" { modello += " " }
            }
            modello += testo
            fine += 1
        }
        let fuori = comando[inizio..<fine].contains { $0.testo == "%" }
        // «LIKE '%'on'%'»: gli apici racchiudono solo i simboli.
        let intorno = !sparsi && fine > inizio + 1 && [comando[inizio], comando[fine - 1]].allSatisfy { $0.valoreTesto.map { $0.allSatisfy { "%_".contains($0) } } ?? false }
        guard fuori || intorno, punto <= fine else { return nil }
        return "Il modello da cercare con LIKE va tutto fra apici singoli: LIKE \(testoSQL(modello))."
    }

    /// Gli elementi scritti senza spazi a partire da `i`, fino a una virgola o a una parentesi, e la posizione dell'ultimo.
    private func attaccati(da i: Int) -> (testo: String, fine: Int) {
        var fine = i
        while let dopo = caso.elemento(fine + 1), ![.virgola, .apre, .chiude].contains(dopo.tipo),
              comando[fine].intervallo.upperBound == dopo.intervallo.lowerBound { fine += 1 }
        return (comando[i...fine].map(\.testo).joined(), fine)
    }

    /// Parole e simboli che vengono da altri database o da altri linguaggi.
    func altreUsanze(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        let precedente = caso.elemento(punto - 2), dopo = caso.elemento(punto + 1)
        func righe(_ parola: TokenSQL, _ seguente: TokenSQL?) -> Bool {
            parola.maiuscolo == "FETCH" && ["FIRST", "NEXT"].contains(seguente?.maiuscolo)
        }
        if prima.maiuscolo == "TOP" && (precedente?.e("SELECT") == true || precedente?.e("DISTINCT") == true) || righe(prima, qui) || righe(qui, dopo) {
            return AltriDatabase.limite
        }
        if qui.maiuscolo == "MINUS" && dopo?.e("SELECT") == true || prima.maiuscolo == "MINUS" && qui.e("SELECT") {
            return "Per togliere le righe di un’altra query scrivi EXCEPT, non MINUS."
        }
        let doppia = qui.testo == "/" && prima.testo == "/" && prima.intervallo.upperBound == qui.intervallo.lowerBound
        if doppia, dopo?.tipo == .numero { return "Per dividere basta una barra sola: /." }
        if doppia || qui.tipo == .parametro && qui.testo.first == "#" { return "Un commento comincia con due trattini: -- così." }
        // «prezzo x 2»: x passa per un alias, e SQLite si ferma dopo.
        for i in [punto, punto - 1] where ["x", "×", "÷"].contains(comando[i].testo.lowercased()) && conclude(i - 1) && !caso.precedeUnPunto("x") {
            if let fattore = caso.elemento(i + 1), fattore.eNome || fattore.tipo == .numero || fattore.tipo == .apre {
                return comando[i].testo == "÷" ? "Per dividere scrivi /, non ÷." : "Per moltiplicare scrivi *, non \(comando[i].testo)."
            }
        }
        if qui.tipo == .testo, prima.tipo == .nome, ["DATE", "DATETIME", "TIMESTAMP"].contains(prima.maiuscolo) {
            return "Una data si scrive soltanto fra apici singoli: togli \(prima.testo)."
        }
        // «prezzo += 10»
        if qui.tipo == .operatore, dopo?.testo == "=", prima.eNome, caso.clausola(punto) == "SET" {
            let valore = caso.elemento(punto + 2).map { $0.eNome || $0.tipo == .numero ? caso.riferimento(punto + 2) : "…" } ?? "…"
            return "Al posto di \(qui.testo)= scrivi per intero \(prima.testo) = \(prima.testo) \(qui.testo) \(valore)."
        }
        // «ORDER BY prezzo DESCENDING», «ORDER BY prezzo decrescente»
        if caso.clausola(punto) == "ORDER" || caso.inOver(punto), qui.tipo == .nome,
           let verso = [("ASCEN", "ASC"), ("CRESC", "ASC"), ("DESCEN", "DESC"), ("DISCEN", "DESC"), ("DECRES", "DESC")].first(where: { qui.maiuscolo.hasPrefix($0.0) })?.1 {
            return "Al posto di \(qui.testo) scrivi \(verso)."
        }
        if qui.e("ISNULL"), dopo?.tipo == .apre {
            guard caso.inCondizione(punto) else { return AltriDatabase.funzione("ISNULL", argomento: caso.argomento(di: punto)) }
            return "Per cercare un dato mancante scrivi \(caso.argomento(di: punto) ?? "la colonna") IS NULL."
        }
        // «LEFT(nome, 1)»: le versioni recenti di SQLite dicono «no such function», le altre si fermano sulla parentesi.
        if qui.tipo == .apre, prima.e("LEFT") || prima.e("RIGHT"), !["FROM", "JOIN"].contains(caso.clausola(punto)) {
            return AltriDatabase.funzione(prima.testo, argomento: caso.argomento(di: punto - 1))
        }
        if qui.testo == "%", prima.tipo == .apre, let funzione = precedente, funzione.maiuscolo == "STRFTIME" {
            return "Il formato va fra apici singoli: \(funzione.testo)(\(testoSQL(attaccati(da: punto).testo)), …)."
        }
        if qui.e("IF"), ["SET", "FROM", "ON"].contains(caso.clausola(punto)), caso.iniziaUnConfronto(punto + 1) { return "Al posto di IF serve WHERE." }
        // «IF scorte = 0 THEN 'esaurito'», «CASE IF scorte = 0 THEN …».
        if let se = comando[..<punto].lastIndex(where: { $0.e("IF") }), comando[se].profondita == caso.livello(punto),
           comando[punto...].contains(where: { $0.e("THEN") }) {
            return caso.elemento(se - 1)?.e("CASE") == true ? "Dopo CASE scrivi WHEN, non IF."
                : "La scelta fra più valori si scrive CASE WHEN … THEN … ELSE … END, senza IF."
        }
        return nil
    }

    /// «IS IN», «= LIKE», «IN =»: due confronti uno dopo l'altro. Con LIKE SQLite si ferma sull'elemento dopo.
    func confrontiDoppi(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        let parole: Set<String> = ["IN", "LIKE", "BETWEEN"], segni: Set<String> = ["=", "==", "<>", "!=", "IS"]
        for i in [punto, punto - 1] where i > 1 {
            let secondo = comando[i], negato = comando[i - 1].e("NOT"), primo = comando[negato ? i - 2 : i - 1]
            if parole.contains(secondo.maiuscolo), segni.contains(primo.maiuscolo) {
                let nega = negato || ["<>", "!="].contains(primo.testo)
                return "Scrivi \(nega ? "NOT " : "")\(secondo.maiuscolo), senza \(primo.maiuscolo)."
            }
            if !negato, parole.contains(primo.maiuscolo), segni.contains(secondo.testo) {
                return "Scrivi \(caso.elemento(i - 2)?.e("NOT") == true ? "NOT " : "")\(primo.maiuscolo), senza \(secondo.testo)."
            }
        }
        return nil
    }

    /// «id NOT 1», «citta NOT = 'Roma'»: NOT da solo non confronta.
    func negazione(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard prima.e("NOT"), conclude(punto - 2) else { return nil }
        guard caso.inCondizione(punto) else {
            // «FROM clienti citta NOT IN ('Roma')»: citta passa per un alias.
            return caso.eConfronto(punto) && conclude(punto - 3) ? manca(fra: punto - 2) : nil
        }
        if qui.tipo == .apre { return "Per escludere più valori scrivi NOT IN, poi l’elenco fra parentesi." }
        if qui.e("IS") { return "NOT va dopo IS: scrivi IS NOT NULL." }
        let valore = ["=", "=="].contains(qui.testo) ? punto + 1 : punto
        guard let secondo = caso.elemento(valore), secondo.eNome || secondo.tipo == .numero || secondo.tipo == .testo else {
            return qui.tipo == .operatore ? "NOT va prima di tutta la condizione, non davanti a \(qui.testo)." : nil
        }
        return "Per «diverso da» scrivi <>, per esempio \(caso.riferimento(cheFinisceIn: punto - 2)) <> \(caso.riferimento(valore))."
    }

    /// «AS prezzo-medio»
    func trattino(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.testo == "-", prima.eNome, let precedente = caso.elemento(punto - 2) else { return nil }
        let nomina = ["AS", "TABLE", "VIEW", "INDEX", "INTO", "FROM", "JOIN", "UPDATE"].contains(precedente.maiuscolo)
        let colonna = creaTabella && caso.aperte(prima: punto).count == 1 && [.apre, .virgola].contains(precedente.tipo)
        guard nomina || colonna else { return nil }
        return "In un nome non va il trattino: scrivi \(attaccati(da: punto - 1).testo.replacingOccurrences(of: "-", with: "_"))."
    }

    func operatori(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        let simboli = ["≥": ">=", "≤": "<=", "≠": "<>"]
        if let simbolo = simboli.first(where: { qui.testo.contains($0.key) }) {
            return "Al posto di \(simbolo.key) scrivi \(simbolo.value)."
        }
        switch (prima.testo, qui.testo) {
        case ("=", ">"), ("=", "<"): return "Maggiore o uguale si scrive >= e minore o uguale si scrive <=."
        case (">", "="), ("<", "="), ("<", ">"), ("!", "="): return "Scrivi \(prima.testo)\(qui.testo) senza spazi in mezzo."
        case ("&", "&"): return "Per unire due condizioni scrivi AND."
        default: break
        }
        if prima.testo == "=" && qui.e("IS") && caso.clausola(punto) != "SET" || prima.e("IS") && qui.testo == "=" {
            return "Per cercare un dato mancante scrivi IS NULL, senza =."
        }
        if qui.testo == "=", prima.e("NOT"), caso.elemento(punto - 2)?.e("IS") == true {
            return "Per cercare un dato presente scrivi IS NOT NULL, senza =."
        }
        if qui.testo == "=", prima.e("LIMIT") { return "Dopo LIMIT va subito il numero di righe." }
        if qui.testo == "*", prima.e("DELETE") { return "DELETE elimina righe intere: togli l’asterisco." }
        if qui.testo == "*", prima.e("DISTINCT"), let funzione = caso.elemento(punto - 3), funzione.eNome {
            return "\(funzione.maiuscolo)(DISTINCT …) vuole il nome di una colonna, non l’asterisco."
        }
        if qui.testo == "*", prima.tipo == .apre {
            if caso.elemento(punto - 2)?.e("DISTINCT") == true { return "DISTINCT si scrive senza parentesi: SELECT DISTINCT *." }
            return caso.elemento(punto - 2)?.e("IN") == true ? "Fra le parentesi di IN vanno i valori, separati da virgole."
                : "Prima di (*) manca COUNT."
        }
        // «prezzo > 100 AND < 200»: ogni condizione ripete la colonna. Con LIKE SQLite si ferma sull'elemento dopo.
        for i in [punto, punto - 1] where caso.eConfronto(i) && (i == punto || prima.e("LIKE")) {
            // In «FROM clienti citta NOT IN (…)» la colonna c'è, manca WHERE.
            guard let introduce = caso.elemento(i - 1), !caso.limiteDiBetween(i - 1), !introduce.e("NOT") || !conclude(i - 2),
                  ["WHERE", "AND", "OR", "ON", "HAVING", "WHEN", "NOT"].contains(introduce.maiuscolo)
                    || introduce.tipo == .apre && caso.inCondizione(i) else { continue }
            // «CASE prezzo WHEN < 300»
            if let valore = caso.valoreDiCase(i) {
                let colonna = caso.scritto(valore), then = comando.indices[i...].first { comando[$0].e("THEN") }
                return "Per un confronto togli \(colonna) dopo CASE e scrivilo dopo ogni WHEN: CASE WHEN \(colonna) "
                    + (then.map { caso.scritto(i..<$0) + "." } ?? "\(comando[i].testo) …")
            }
            return "Prima di \(comando[i].maiuscolo) manca la colonna da confrontare."
        }
        return nil
    }
}
