import Foundation

/// Cerca la causa di un errore di scrittura guardando ciò che circonda il punto in cui SQLite si è fermato.
///
/// Chi comincia si fida di ciò che legge: ogni frase afferma solo quello che si vede nel testo. Quando non
/// basta a capire l'errore non c'è una causa, e resta l'indicazione del punto.
struct ErroreDiScrittura {
    let caso: CasoErrore
    let comando: [TokenSQL]
    /// Il primo elemento che SQLite non si aspettava. Vale `comando.count` se l'istruzione finisce prima del previsto.
    let punto: Int

    init(_ caso: CasoErrore) {
        self.caso = caso
        comando = caso.comando
        punto = min(caso.punto ?? caso.comando.count, caso.comando.count)
    }

    /// L'istruzione si interrompe: non c'è un elemento sbagliato, ne manca uno.
    var incompleta: Bool { punto == comando.count }

    var causa: String? {
        guard let prima = caso.elemento(punto - 1) else { return inizio }
        guard let qui = caso.elemento(punto) else {
            return modelloDiLike ?? funzioneSenzaParentesi ?? manca(dopo: punto - 1) ?? virgolaFinale(prima) ?? interrotto ?? nonChiuso ?? seguito
        }
        // Dalla causa più riconoscibile alla più generica: vale la prima che si adatta.
        let cause = [
            apostrofo, ripetizione, dataAParole, spostamento, altreUsanze, confrontiDoppi, negazione, operatori, nomeRiservato, trattino,
            numeri, congiunzione, virgole, tabellaDaModificare, creazione, inizioDellaCondizione, queryInterna, parentesiNonChiusa, parentesiVuote, parolaDelComando, elementoMancante,
            clausole, parentesiInPiu, collegamento, puntoMancante, parolaScrittaMale, testoSenzaApici, separatore,
        ]
        return modelloDiLike ?? funzioneSenzaParentesi ?? cause.lazy.compactMap { $0(qui, prima) }.first
    }

    // MARK: Che cosa manca

    /// Le parole che continuano un comando, e non possono cominciarne uno.
    private static let continuano: Set<String> = ["FROM", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "AND", "OR", "ON", "JOIN",
                                                  "INNER", "LEFT", "UNION", "EXCEPT", "INTERSECT", "SET", "VALUES", "AS"]

    private func chiuso(prima elemento: TokenSQL) -> String {
        "Il punto e virgola prima di \(elemento.testo) ha già chiuso il comando: toglilo."
    }

    /// «INSERT INTO clienti (id, nome); VALUES (91, 'Ada')»: ciò che manca c'è, ma dopo un punto e virgola.
    private var interrotto: String? {
        guard let seguente = caso.seguente, seguente.tipo == .parolaChiave else { return nil }
        let nelCase = caso.parteDiCase(punto) != nil && ["WHEN", "THEN", "ELSE", "END"].contains(seguente.maiuscolo)
        return nelCase || Self.continuano.contains(seguente.maiuscolo) ? chiuso(prima: seguente) : nil
    }

    /// Il primo elemento dell'istruzione non è un comando.
    private var inizio: String? {
        guard let qui = comando.first else { return nil }
        if qui.tipo == .parolaChiave, Self.continuano.contains(qui.maiuscolo) {
            return caso.seguePuntoEVirgola ? chiuso(prima: qui)
                : "Un comando non può cominciare con \(qui.testo): una lettura comincia con SELECT."
        }
        if qui.tipo == .apre { return "La query principale si scrive senza parentesi attorno." }
        if ["TABLE", "VIEW", "INDEX", "INTO"].contains(qui.maiuscolo) {
            return "Prima di \(qui.testo) manca \(qui.e("INTO") ? "INSERT" : "CREATE")."
        }
        if let rimedio = AltriDatabase.comando(qui.testo) { return rimedio }
        let generica = "Un comando non può cominciare con \(qui.testo): una lettura comincia con SELECT."
        guard qui.tipo != .parolaChiave else { return generica }
        if caso.elemento(1)?.e("SET") == true { return "Prima di \(qui.testo) manca UPDATE." }
        if caso.elemento(1)?.e("AS") == true, caso.elemento(2)?.tipo == .apre { return "Prima di \(qui.testo) manca WITH." }
        let comandi = ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "DROP", "WITH", "BEGIN", "COMMIT", "ROLLBACK", "EXPLAIN"]
        return Self.piuSimile(qui.testo, comandi).map { "Forse volevi scrivere \($0), non \(qui.testo)." } ?? generica
    }

    /// Che cosa manca dopo l'elemento `i`, quando da solo non può chiudere un'istruzione o una sua parte.
    private func manca(dopo i: Int) -> String? {
        guard let elemento = caso.elemento(i) else { return nil }
        let precedente = caso.elemento(i - 1)
        switch elemento.tipo {
        case .punto: return "Dopo il punto manca il nome della colonna."
        case .operatore:
            if asteriscoDelleColonne(i) { return nil }
            if elemento.testo == "*", let precedente, precedente.eNome, caso.precedeUnPunto(precedente.nomePulito) {
                return "Fra \(precedente.testo) e * manca il punto: \(precedente.testo).*."
            }
            // «prezzo + 10%»
            if elemento.testo == "%", let numero = precedente.flatMap({ Double($0.testo) }) {
                return "Per SQL % non indica una percentuale. Per il \(precedente!.testo)% di un valore moltiplicalo per \(numero / 100)."
            }
            return "Dopo \(elemento.testo) manca un valore."
        case .parolaChiave: break
        default: return nil
        }
        let parola = elemento.maiuscolo
        switch parola {
        case "SELECT": return "Dopo SELECT mancano le colonne da leggere."
        case "DISTINCT": return "Dopo SELECT DISTINCT mancano le colonne da leggere."
        case "FROM", "JOIN", "INTO", "UPDATE", "TABLE", "REFERENCES": return "Dopo \(parola) manca il nome della tabella."
        case "WITH": return "Dopo WITH manca il nome della CTE."
        case "VIEW": return "Dopo VIEW manca il nome della vista."
        case "INDEX": return "Dopo INDEX manca il nome dell’indice."
        case "ON" where caso.verbo == "CREATE": return "Dopo ON manca il nome della tabella."
        case "AND" where caso.limiteDiBetween(i): return "Dopo AND manca il secondo limite di BETWEEN."
        case "NOT" where precedente?.e("IS") == true: return "Dopo IS NOT manca NULL."
        case "NOT" where creaTabella: return "Dopo NOT manca NULL."
        case "WHERE", "ON", "HAVING", "AND", "OR", "NOT", "WHEN": return "Dopo \(parola) manca una condizione."
        case "BY": return "Dopo \(precedente.map { $0.maiuscolo + " " } ?? "")BY manca la colonna."
        case "ORDER", "GROUP", "PARTITION": return "Dopo \(parola) manca BY."
        case "AS" where caso.verbo == "CREATE" && caso.clausola(i) == nil: return "Dopo AS manca la query."
        case "AS" where caso.verbo == "WITH" && caso.clausola(i) == nil: return "Dopo AS manca la query, fra parentesi."
        case "AS": return "Dopo AS manca il nome."
        case "LIKE": return "Dopo LIKE manca il testo da cercare, fra apici singoli."
        case "IN": return "Dopo IN serve un elenco fra parentesi."
        case "BETWEEN": return "Dopo BETWEEN servono due limiti uniti da AND."
        case "IS": return "Dopo IS manca NULL oppure NOT NULL."
        case "CASE": return "Dopo CASE manca WHEN con una condizione."
        case "THEN", "ELSE": return "Dopo \(parola) manca un valore."
        case "LIMIT": return "Dopo LIMIT manca il numero di righe."
        case "VALUES": return "Dopo VALUES servono i valori fra parentesi."
        case "SET": return "Dopo SET manca la colonna da cambiare."
        case "EXISTS": return "Dopo EXISTS serve una query fra parentesi."
        case "OVER": return Self.over
        case "SAVEPOINT", "RELEASE", "CONSTRAINT": return "Dopo \(parola) manca un nome."
        case "DEFAULT": return "Dopo DEFAULT manca il valore."
        case "CHECK": return "Dopo CHECK serve una condizione fra parentesi."
        case "USING": return "Dopo USING va la colonna, fra parentesi."
        case "CREATE": return "Dopo CREATE va TABLE, VIEW oppure INDEX."
        case "PRIMARY", "FOREIGN": return "Dopo \(parola) manca KEY."
        case "LEFT", "INNER", "CROSS": return "Dopo \(parola) manca JOIN."
        case "UNION", "EXCEPT", "INTERSECT": return "Dopo \(parola) manca la seconda query."
        case "ALL" where precedente?.e("UNION") == true: return "Dopo UNION ALL manca la seconda query."
        default: return nil
        }
    }

    private static let over = "Dopo OVER servono le parentesi, per esempio OVER (ORDER BY id)."

    /// L'asterisco di `SELECT *`, `COUNT(*)` e `p.*` indica tutte le colonne: non è una moltiplicazione.
    private func asteriscoDelleColonne(_ i: Int) -> Bool {
        guard comando[i].testo == "*", let prima = caso.elemento(i - 1) else { return false }
        return prima.tipo == .apre || prima.tipo == .virgola || prima.tipo == .punto || prima.e("SELECT")
    }

    private func virgolaFinale(_ ultimo: TokenSQL) -> String? {
        ultimo.tipo == .virgola ? "L’ultima virgola annuncia qualcosa che non c’è: completa l’elenco oppure toglila." : nil
    }

    /// CASE senza END, BETWEEN senza AND o una parentesi aperta prima del punto dell'errore.
    private var nonChiuso: String? {
        let aperte = caso.aperte(prima: punto)
        let interno = ((aperte.last ?? -1) + 1)..<punto
        let livello = aperte.count + (comando.first?.profondita ?? 0)
        let parole = interno.filter { comando[$0].tipo == .parolaChiave && comando[$0].profondita == livello }
            .map { comando[$0].maiuscolo }
        if let limiti = parole.lastIndex(of: "BETWEEN"), !parole[limiti...].contains("AND") {
            return "Dopo BETWEEN servono due limiti uniti da AND."
        }
        if let testo = mancaNelCase(prima: punto) { return testo }
        guard !aperte.isEmpty, incompleta else { return nil }
        // «(SELECT MAX(anno) FROM libri;)»
        if caso.seguente?.tipo == .chiude { return "Prima di una parentesi chiusa non va il punto e virgola: toglilo." }
        // «(id INTEGER; nome TEXT)»: il comando è finito dove doveva esserci una virgola.
        if let seguente = caso.seguente, seguente.profondita >= livello, !apreUnComando(seguente), !comando[(aperte.last! + 1)...].contains(where: { $0.e("SELECT") }) {
            return "Fra parentesi si separa con la virgola: il punto e virgola prima di \(seguente.testo) ha già chiuso il comando."
        }
        return aperte.count == 1 ? "Manca una parentesi chiusa." : "Mancano \(aperte.count) parentesi chiuse."
    }

    /// Vero per la prima parola di un comando.
    private func apreUnComando(_ elemento: TokenSQL) -> Bool {
        ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "BEGIN", "COMMIT", "ROLLBACK", "DROP", "WITH", "EXPLAIN"].contains(elemento.maiuscolo)
    }

    private func mancaNelCase(prima i: Int) -> String? {
        let qui = caso.elemento(i), parte = caso.parteDiCase(i)
        switch parte {
        case "CASE": return "Dopo CASE manca WHEN con una condizione."
        case "WHEN": return "Dopo \(caso.valoreDiCase(i) == nil ? "la condizione" : "il valore") di WHEN manca THEN con il risultato."
        case "ELSE" where qui?.e("WHEN") == true: return "ELSE va dopo l’ultimo WHEN."
        case "ELSE" where qui?.e("THEN") == true: return Self.whenAlPostoDiElse
        case "THEN", "ELSE":
            guard caso.fineDelCase(i) != nil else { return "Manca END alla fine di CASE." }
            // «ELSE 'economico' AS fascia END»
            if qui?.e("AS") == true { return "AS va dopo END, che chiude CASE." }
            return parte == "ELSE" ? "Dopo ELSE va un valore solo." : nil
        default: return nil
        }
    }

    /// «ELSE prezzo < 50 THEN 'economico'»
    private static let whenAlPostoDiElse = "Dopo ELSE va soltanto il valore: per un’altra condizione scrivi WHEN al posto di ELSE."

    /// Ciò che un comando richiede ancora, quando è corretto ma troppo corto.
    private var seguito: String? {
        func c(_ parola: String) -> Bool { comando.contains { $0.e(parola) && $0.profondita == 0 } }
        switch caso.verbo {
        case "INSERT" where !c("VALUES") && !c("SELECT"):
            return "Dopo la tabella mancano i valori: scrivi VALUES e, fra parentesi, un valore per ogni colonna."
        case "UPDATE" where !c("SET"): return "Dopo la tabella manca SET, con la colonna da cambiare e il nuovo valore."
        case "UPDATE" where comando.last?.eNome == true && !c("WHERE"):
            return "Dopo \(comando.last!.testo) mancano = e il nuovo valore."
        case "DELETE" where comando.count == 1: return "Dopo DELETE mancano FROM e il nome della tabella."
        case "WITH" where !c("SELECT"): return "Dopo la CTE manca la query che la usa."
        case "EXPLAIN": return "Dopo EXPLAIN QUERY PLAN manca la query da osservare."
        case "CREATE" where c("VIEW") && !c("AS"): return "Dopo il nome della vista mancano AS e la query."
        case "CREATE" where c("TABLE"): return "Dopo il nome della tabella mancano, fra parentesi, le sue colonne."
        case "CREATE" where c("INDEX"):
            return c("ON") ? "Dopo il nome della tabella mancano, fra parentesi, le colonne dell’indice."
                : "Dopo il nome dell’indice mancano ON, la tabella e, fra parentesi, le colonne."
        default: return nil
        }
    }

    /// Un elemento che non può seguire quello prima, perché manca ciò che sta in mezzo.
    private func elementoMancante(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        let iniziaUnValore: Set<String> = ["NOT", "NULL", "CASE", "CAST", "EXISTS", "SELECT", "WITH", "VALUES", "DISTINCT", "ALL"]
        let continua = qui.tipo == .chiude || qui.tipo == .operatore || qui.tipo == .virgola
            || qui.tipo == .parolaChiave && !iniziaUnValore.contains(qui.maiuscolo)
        let parentesi = ["VALUES", "OVER", "IN"].contains(prima.maiuscolo) && qui.tipo != .apre
        let chiave = (prima.e("PRIMARY") || prima.e("FOREIGN")) && !qui.e("KEY")
        let nome = qui.tipo == .apre && (["INTO", "TABLE", "REFERENCES"].contains(prima.maiuscolo) || prima.e("ON") && caso.verbo == "CREATE")
        if continua || parentesi || chiave || nome || prima.tipo == .punto, let testo = manca(dopo: punto - 1) { return testo }
        if qui.tipo == .punto, !prima.eNome { return "Prima del punto manca il nome della tabella." }
        // In «ELSE END)» SQLite legge END come il nome di una colonna.
        if prima.e("END"), let valore = caso.elemento(punto - 2), valore.e("THEN") || valore.e("ELSE") { return manca(dopo: punto - 2) }
        if ["WHEN", "THEN", "ELSE", "END"].contains(qui.maiuscolo), caso.parteDiCase(punto) == nil, parolaScrittaMale(qui, prima) == nil {
            guard prima.e("END"), punto > 1 else { return "Prima di \(qui.maiuscolo) manca CASE." }
            return qui.e("THEN") && caso.parteDiCase(punto - 1) == "ELSE" ? Self.whenAlPostoDiElse
                : "END ha già chiuso CASE: \(qui.maiuscolo) va prima di END."
        }
        if comando.indices.contains(where: { $0 < punto - 1 && comando[$0].e("OVER") && comando[$0 + 1].tipo == .parolaChiave }) {
            return Self.over
        }
        if ["ORDER", "GROUP", "PARTITION"].contains(prima.maiuscolo), !qui.e("BY") { return manca(dopo: punto - 1) }
        return continua ? nonChiuso : nil
    }

    // MARK: Che cosa manca in mezzo

    static let dueQuery = "Fra due query va il punto e virgola. Se vuoi un solo risultato, uniscile con UNION, UNION ALL oppure EXCEPT."

    /// Vero se l'elemento `i` può concludere un valore, un nome o una condizione.
    func conclude(_ i: Int) -> Bool {
        guard let elemento = caso.elemento(i) else { return false }
        return elemento.eNome || [.numero, .testo, .chiude].contains(elemento.tipo)
            || ["NULL", "END", "KEY", "UNIQUE", "AUTOINCREMENT", "CASCADE", "RESTRICT", "DESC", "ASC"].contains(elemento.maiuscolo) || asteriscoDelleColonne(i)
    }

    /// Fra due elementi che non possono stare uno accanto all'altro manca qualcosa.
    private func separatore(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        // «FROM prodotti BY prezzo»: BY passa per un alias, e SQLite si ferma dopo.
        if qui.e("BY") || prima.e("BY") && !["ORDER", "GROUP", "PARTITION"].contains(caso.elemento(punto - 2)?.maiuscolo) {
            return "Prima di BY manca \(caso.inOver(punto) ? "PARTITION oppure ORDER" : "ORDER oppure GROUP")."
        }
        if qui.e("EXISTS"), prima.e("NOT"), conclude(punto - 2) { return manca(fra: punto - 1) }
        if qui.e("OFFSET") || prima.e("OFFSET"), !caso.parole(caso.query(attornoA: punto)).contains(where: { $0.testo == "LIMIT" }) {
            return "OFFSET si scrive dopo LIMIT, per esempio LIMIT 5 OFFSET 2."
        }
        guard conclude(punto - 1) || prima.e("BEGIN") else { return nil }
        if qui.tipo == .parolaChiave, apreUnComando(qui), caso.aperte(prima: punto).isEmpty {
            return qui.e("SELECT") && ["SELECT", "WITH"].contains(caso.verbo) ? Self.dueQuery
                : "Forse manca il punto e virgola che chiude l’istruzione precedente."
        }
        if qui.e("ON") { return "ON segue JOIN e il nome della tabella da collegare." }
        if qui.e("NULL"), caso.inCondizione(punto) { return "Per cercare un dato mancante scrivi IS NULL." }
        if qui.tipo == .apre, let dentro = caso.elemento(punto + 1), dentro.e("PARTITION") || dentro.e("ORDER") {
            return "Prima di questa parentesi manca OVER."
        }
        let comincia = qui.eNome || qui.tipo == .numero || qui.tipo == .testo || qui.tipo == .apre && !prima.eNome
            || ["EXISTS", "CASE", "CAST"].contains(qui.maiuscolo)
        if comincia { return manca(fra: punto) }
        // «SELECT nome o.id», «FROM prodotti scorte > 0»: il nome in più passa per un alias, e SQLite si ferma dopo.
        let prosegue = [.punto, .apre, .operatore].contains(qui.tipo) || caso.eConfronto(punto) || qui.e("NOT") || qui.e("AS")
        guard prosegue, prima.eNome || prima.tipo == .testo, conclude(punto - 2), ["SELECT", "FROM", "JOIN"].contains(caso.clausola(punto - 1))
        else { return nil }
        // «SELECT DISTNCT o.citta»: la parola sbagliata è un elemento più indietro.
        if comando[punto - 2].tipo == .nome, let parola = parolaSimile(punto - 2) {
            return "Forse volevi scrivere \(parola), non \(comando[punto - 2].testo)."
        }
        return manca(fra: punto - 1)
    }

    /// Che cosa manca prima dell'elemento `i`, secondo la parte della query in cui si trova.
    func manca(fra i: Int) -> String? {
        let nome = comando[i].tipo == .apre ? "questa parentesi" : caso.riferimento(i)
        let virgola = "Forse manca una virgola prima di \(nome)."
        let condizioni = valoreInPiu(i) ?? "Fra due condizioni serve AND oppure OR.", confronto = senzaConfronto(i, nome)
        if let parte = caso.parteDiCase(i) {
            if parte == "THEN" { return "Dopo il risultato di THEN va un altro WHEN, ELSE oppure END." }
            guard parte == "WHEN" else { return mancaNelCase(prima: i) }
            let valore = caso.valoreDiCase(i) != nil
            guard valore || caso.confronta(prima: i) else { return confronto }
            // Se THEN c'è, più avanti, le condizioni o i valori sono due.
            let seguente = comando[i...].first { $0.e("THEN") || $0.e("WHEN") || $0.e("END") }
            return seguente?.e("THEN") != true ? mancaNelCase(prima: i) : valore ? piuValoriNelWhen(i) : condizioni
        }
        if let aperta = caso.aperte(prima: i).last, let dopo = caso.elemento(aperta + 1), !dopo.e("SELECT"), !dopo.e("WITH") {
            // Un elenco segue un nome, IN, VALUES, KEY o OVER; le altre parentesi raggruppano condizioni o calcoli.
            let introduce = caso.elemento(aperta - 1)
            if introduce?.eNome == true || introduce?.tipo == .virgola || ["IN", "VALUES", "KEY", "UNIQUE", "OVER"].contains(introduce?.maiuscolo) {
                // «REFERENCES ticket(id, esito TEXT»: con un tipo comincia un'altra colonna, e la parentesi interna è rimasta aperta.
                let colonna = creaTabella && caso.aperte(prima: i).count > 1 && [i, i + 1].contains(where: eTipo)
                return colonna ? "Forse manca una parentesi chiusa prima di questa colonna." : virgola
            }
            return caso.inCondizione(i) ? (caso.confronta(prima: i) ? condizioni : confronto) : nil
        }
        let parole = caso.parole(caso.query(attornoA: i)).map(\.testo)
        let collegata = "Per leggere un’altra tabella serve JOIN."
        switch caso.clausola(i) {
        case "SELECT":
            guard !parole.contains("FROM") else { return nomeDiPiuParole(i) ?? virgola }
            // «SELECT nome prodotti p»: il nome della tabella è passato per un alias.
            if let tabella = [i - 1, i].first(where: { comando[$0].eNome && caso.eTabella(comando[$0].nomePulito) }) {
                return "Prima di \(comando[tabella].testo) manca FROM."
            }
            return asteriscoDelleColonne(i - 1) ? "Prima di \(nome) manca FROM." : virgola
        case "SET" where comando[i - 1].eNome && (caso.elemento(i - 2)?.e("SET") == true || caso.elemento(i - 2)?.tipo == .virgola):
            return "Dopo \(comando[i - 1].testo) manca =."
        case "SET": return parole.contains("WHERE") ? virgola : "Prima di \(nome) manca una virgola, oppure WHERE."
        case "GROUP": return caso.iniziaUnConfronto(i) ? "Prima di \(nome) manca HAVING." : virgola
        case "ORDER": return comando[i].tipo == .numero ? "Prima di \(nome) manca LIMIT, oppure una virgola." : virgola
        case "FROM", "JOIN":
            let parola = caso.clausola(i) == "FROM" ? "WHERE" : "ON"
            // «FROM clienti c dove c.id = 1»
            if estranea(i), caso.iniziaUnConfronto(i + 1) { return "Al posto di \(nome) serve \(parola)." }
            return caso.iniziaUnConfronto(i) ? "Prima di \(nome) manca \(parola)." : collegata
        case "ON" where caso.eTabella(comando[i].nomePulito) && !caso.iniziaUnConfronto(i): return collegata
        case "ON" where caso.confronta(prima: i) && !parole.contains("WHERE"): return "Prima di \(nome) manca WHERE, AND oppure OR."
        case "WHERE", "HAVING", "ON": return caso.confronta(prima: i) ? condizioni : confronto
        default: return nil
        }
    }

    /// «CASE citta WHEN 'Roma' 'Milano'», «CASE citta WHEN 'Roma' oppure 'Milano'», «CASE citta WHEN 'Roma', 'Milano'»
    func piuValoriNelWhen(_ i: Int) -> String? {
        guard let valore = caso.valoreDiCase(i) else { return nil }
        func letterale(_ i: Int) -> Bool { [.testo, .numero].contains(caso.elemento(i)?.tipo) }
        let inizio = "Con CASE \(caso.scritto(valore)) ogni WHEN vuole un valore solo. "
        guard letterale(i - 1), let secondo = [i, i + 1].first(where: letterale) else { return inizio + "Scrivi un WHEN per ogni valore." }
        return inizio + caso.unWhenPerValore(i - 1, secondo)
    }

    /// Vero per una parola che non è una colonna dell'archivio né un nome dato in questa query.
    func estranea(_ i: Int) -> Bool {
        guard comando[i].tipo == .nome, caso.elemento(i + 1)?.tipo != .punto else { return false }
        let noti = (caso.scenario?.tabelle.flatMap(\.campi) ?? []) + caso.nomiDati
        return !noti.contains { uguali($0, comando[i].testo) } && !caso.precedeUnPunto(comando[i].testo)
    }

    /// «citta 'Roma'», «citta uguale 'Roma'», «id EXISTS (…)»: davanti all'elemento `i` c'è una colonna sola.
    private func senzaConfronto(_ i: Int, _ nome: String) -> String {
        if comando[i].e("EXISTS") || comando[i].e("NOT") {
            return "Prima di \(comando[i].e("NOT") ? "NOT EXISTS" : "EXISTS") non va una colonna: togli \(caso.riferimento(cheFinisceIn: i - 1))."
        }
        let dopo = caso.elemento(i + 1), chiude = dopo == nil || dopo?.tipo == .chiude || dopo?.tipo == .operatore || dopo?.e("AND") == true || dopo?.e("OR") == true
        if estranea(i), !chiude {
            return "«\(nome)» non è un confronto di SQL: usa =, <>, <, >, LIKE, IN, BETWEEN oppure IS NULL."
        }
        return "Prima di \(nome) manca un confronto, per esempio \(comando[i].tipo == .testo && nome.contains("%") ? "LIKE" : "=")."
    }

    /// «citta = 'Roma' 'Bari'», «prezzo > 10 euro»: la condizione è completa, e segue un altro valore.
    private func valoreInPiu(_ i: Int) -> String? {
        guard let prima = caso.elemento(i - 1), prima.tipo == .numero || prima.tipo == .testo else { return nil }
        if caso.elemento(i - 2)?.e("BETWEEN") == true { return "Dopo BETWEEN servono due limiti uniti da AND." }
        let dopo = caso.elemento(i + 1), finisce = dopo == nil || dopo?.tipo == .chiude || dopo?.tipo == .parolaChiave && !caso.eConfronto(i + 1)
        if comando[i].tipo == .testo || comando[i].tipo == .numero, finisce { return piuValori(dopo: i - 2) }
        return prima.tipo == .numero && estranea(i) && finisce ? "Un numero si scrive da solo: togli \(comando[i].testo)." : nil
    }

    /// Il confronto nella posizione `i` è seguito da più valori invece che da uno.
    func piuValori(dopo i: Int) -> String? {
        switch caso.elemento(i)?.maiuscolo {
        case "=", "==": return "Per confrontare con più valori usa IN e un elenco fra parentesi."
        case "<>", "!=": return "Per escludere più valori usa NOT IN e un elenco fra parentesi."
        case "LIKE": return "LIKE vuole un modello solo: per cercarne un altro ripeti la condizione dopo OR."
        default: return nil
        }
    }

    /// «AS prezzo medio»: il nome dato a una colonna finisce al primo spazio.
    private func nomeDiPiuParole(_ i: Int) -> String? {
        let colonne = caso.scenario?.tabelle.flatMap(\.campi) ?? []
        guard estranea(i), comando[i - 1].eNome, SpiegatoreErrori.piuSimile(comando[i].testo, colonne) == nil,
              caso.elemento(i - 2)?.e("AS") == true || conclude(i - 2) else { return nil }
        let altre = comando[i...].prefix { $0.eNome }
        guard let dopo = caso.elemento(altre.endIndex), dopo.tipo == .virgola || dopo.e("FROM") else { return nil }
        return "Un nome è fatto di una parola sola: scrivi \(([comando[i - 1]] + altre).map(\.nomePulito).joined(separator: "_"))."
    }
}
