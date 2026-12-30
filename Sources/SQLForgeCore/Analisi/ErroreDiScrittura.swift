import Foundation

/// Cerca la causa di un errore di scrittura guardando ciò che circonda il punto in cui SQLite si è fermato.
///
/// Chi comincia si fida di ciò che legge: ogni frase afferma solo quello che si vede nel testo. Quando non
/// basta a capire l'errore non c'è una causa, e resta l'indicazione del punto.
struct ErroreDiScrittura {
    private let caso: CasoErrore
    private let comando: [TokenSQL]
    /// Il primo elemento che SQLite non si aspettava. Vale `comando.count` se l'istruzione finisce prima del previsto.
    private let punto: Int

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
            return modelloDiLike ?? funzioneSenzaParentesi ?? manca(dopo: punto - 1) ?? virgolaFinale(prima) ?? nonChiuso ?? seguito
        }
        // Dalla causa più riconoscibile alla più generica: vale la prima che si adatta.
        let cause = [
            apostrofo, ripetizione, operatori, nomeRiservato, numeri, virgole, queryInterna, parentesiNonChiusa, parolaDelComando,
            elementoMancante, clausole, parentesiInPiu, collegamento, puntoMancante, parolaScrittaMale, testoSenzaApici, separatore,
        ]
        return modelloDiLike ?? funzioneSenzaParentesi ?? cause.lazy.compactMap { $0(qui, prima) }.first
    }

    // MARK: Che cosa manca

    /// Il primo elemento dell'istruzione non è un comando.
    private var inizio: String? {
        guard let qui = comando.first else { return nil }
        let continua: Set<String> = ["FROM", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "AND", "OR", "ON", "JOIN",
                                     "INNER", "LEFT", "UNION", "EXCEPT", "INTERSECT", "SET", "VALUES", "AS"]
        if qui.tipo == .parolaChiave, continua.contains(qui.maiuscolo) {
            return caso.seguePuntoEVirgola
                ? "Il punto e virgola prima di \(qui.testo) ha già chiuso il comando: toglilo."
                : "Un comando non può cominciare con \(qui.testo): una lettura comincia con SELECT."
        }
        if qui.tipo == .apre { return "La query principale si scrive senza parentesi attorno." }
        if ["TABLE", "VIEW", "INDEX", "INTO"].contains(qui.maiuscolo) {
            return "Prima di \(qui.testo) manca \(qui.e("INTO") ? "INSERT" : "CREATE")."
        }
        guard qui.tipo != .parolaChiave else { return nil }
        if caso.elemento(1)?.e("SET") == true { return "Prima di \(qui.testo) manca UPDATE." }
        if caso.elemento(1)?.e("AS") == true, caso.elemento(2)?.tipo == .apre { return "Prima di \(qui.testo) manca WITH." }
        let comandi = ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "DROP", "WITH", "BEGIN", "COMMIT", "ROLLBACK", "EXPLAIN"]
        return Self.piuSimile(qui.testo, comandi).map { "Forse volevi scrivere \($0), non \(qui.testo)." }
            ?? "Un comando non può cominciare con \(qui.testo): una lettura comincia con SELECT."
    }

    /// Che cosa manca dopo l'elemento `i`, quando da solo non può chiudere un'istruzione o una sua parte.
    private func manca(dopo i: Int) -> String? {
        guard let elemento = caso.elemento(i) else { return nil }
        let precedente = caso.elemento(i - 1)
        switch elemento.tipo {
        case .punto: return "Dopo il punto manca il nome della colonna."
        case .operatore: return asteriscoDelleColonne(i) ? nil : "Dopo \(elemento.testo) manca un valore."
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
        case "SAVEPOINT", "RELEASE": return "Dopo \(parola) manca un nome."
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
        return aperte.count == 1 ? "Manca una parentesi chiusa." : "Mancano \(aperte.count) parentesi chiuse."
    }

    private func mancaNelCase(prima i: Int) -> String? {
        switch caso.parteDiCase(i) {
        case "CASE": return "Dopo CASE manca WHEN con una condizione."
        case "WHEN": return "Dopo la condizione di WHEN manca THEN con il risultato."
        case "ELSE" where caso.elemento(i)?.e("WHEN") == true: return "ELSE va dopo l’ultimo WHEN."
        case "THEN", "ELSE": return "Manca END alla fine di CASE."
        default: return nil
        }
    }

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
            return "Prima di \(qui.maiuscolo) manca CASE."
        }
        if comando.indices.contains(where: { $0 < punto - 1 && comando[$0].e("OVER") && comando[$0 + 1].tipo == .parolaChiave }) {
            return Self.over
        }
        if ["ORDER", "GROUP", "PARTITION"].contains(prima.maiuscolo), !qui.e("BY") { return manca(dopo: punto - 1) }
        return continua ? nonChiuso : nil
    }

    // MARK: Simboli

    /// «'L'isola'»: il testo finisce al secondo apice, e il resto non si capisce più.
    private func apostrofo(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        prima.tipo == .testo && (qui.eNome || qui.tipo == .parolaChiave) && prima.intervallo.upperBound == qui.intervallo.lowerBound
            ? "Un apostrofo dentro un testo si scrive doppio: 'L''isola'." : nil
    }

    /// «LIKE Pen%»: il modello è un testo.
    private var modelloDiLike: String? {
        guard let like = comando.indices.last(where: { comando[$0].e("LIKE") }), like + 1 < comando.count,
              comando[like + 1].tipo != .testo else { return nil }
        var fine = like + 1
        while fine + 1 < comando.count, comando[fine].intervallo.upperBound == comando[fine + 1].intervallo.lowerBound { fine += 1 }
        let modello = comando[(like + 1)...fine].map(\.testo).joined()
        guard modello.contains("%"), punto > like, punto <= fine + 1 else { return nil }
        return "Il modello da cercare con LIKE va fra apici singoli: LIKE \(testoSQL(modello))."
    }

    private func operatori(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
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
        if prima.testo == "=" && qui.e("IS") || prima.e("IS") && qui.testo == "=" {
            return "Per cercare un dato mancante scrivi IS NULL, senza =."
        }
        if qui.testo == "=", prima.e("LIMIT") { return "Dopo LIMIT va subito il numero di righe." }
        if qui.testo == "*", prima.e("DELETE") { return "DELETE elimina righe intere: togli l’asterisco." }
        if qui.testo == "*", prima.tipo == .apre { return "Prima di (*) manca COUNT." }
        if qui.tipo == .apre, prima.e("NOT"), conclude(punto - 2), caso.inCondizione(punto) { return "Per escludere più valori scrivi NOT IN, poi l’elenco fra parentesi." }
        // «prezzo > 100 AND < 200»: ogni condizione ripete la colonna. Con LIKE SQLite si ferma sull'elemento dopo.
        for i in [punto, punto - 1] where caso.eConfronto(i) && (i == punto || prima.e("LIKE")) {
            guard let introduce = caso.elemento(i - 1), !caso.limiteDiBetween(i - 1),
                  ["WHERE", "AND", "OR", "ON", "HAVING", "WHEN", "NOT"].contains(introduce.maiuscolo)
                    || introduce.tipo == .apre && caso.inCondizione(i) else { continue }
            return "Prima di \(comando[i].maiuscolo) manca la colonna da confrontare."
        }
        return nil
    }

    private func numeri(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if qui.tipo == .numero, prima.tipo == .numero, qui.testo.first == ".",
           prima.intervallo.upperBound == qui.intervallo.lowerBound {
            return "Scrivi i numeri senza separare le migliaia: 1000000."
        }
        guard qui.tipo == .virgola, prima.tipo == .numero, caso.elemento(punto + 1)?.tipo == .numero else { return nil }
        // «BETWEEN 10, 20» è un intervallo scritto male, «BETWEEN 10,5 AND 20» un decimale con la virgola.
        if caso.elemento(punto - 2)?.e("BETWEEN") == true, caso.elemento(punto + 2)?.e("AND") != true {
            return "Fra i due limiti di BETWEEN scrivi AND, non una virgola."
        }
        guard let confronto = caso.elemento(punto - 2), confronto.tipo == .operatore || confronto.e("BETWEEN") || confronto.e("AND")
        else { return nil }
        return "I decimali si scrivono con il punto: 2.5."
    }

    private func virgole(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if qui.tipo == .virgola {
            if prima.tipo == .virgola { return "Subito prima c’è una virgola di troppo." }
            if prima.tipo == .apre || prima.e("SELECT") || prima.e("DISTINCT") || prima.e("BY") || prima.e("SET") {
                return "Questa virgola è di troppo: prima non c’è nulla da separare."
            }
            guard prima.tipo != .operatore, prima.tipo != .parolaChiave || prima.e("NULL") else { return nil }
            if caso.elemento(punto - 2)?.e("BETWEEN") == true { return "Fra i due limiti di BETWEEN scrivi AND, non una virgola." }
            if caso.elemento(punto - 2)?.e("IN") == true { return "Dopo IN l’elenco va fra parentesi." }
            guard ["WHERE", "HAVING", "ON"].contains(caso.clausola(punto)), caso.aperte(prima: punto).isEmpty else { return nil }
            // «citta = 'Bari', 'Torino'» elenca valori, «prezzo > 10, scorte > 5» condizioni.
            let segue = caso.elemento(punto + 1)
            return segue?.eNome == true || segue?.e("NOT") == true ? "Fra due condizioni scrivi AND oppure OR, non una virgola."
                : "Per confrontare con più valori usa IN e un elenco fra parentesi."
        }
        guard prima.tipo == .virgola else { return nil }
        if qui.e("SET") { return "SET si scrive una volta sola: dopo la virgola va subito la colonna seguente." }
        if qui.e("DISTINCT") { return "DISTINCT si scrive una volta sola, subito dopo SELECT." }
        if qui.e("WHEN"), caso.parteDiCase(punto) == nil { return "Prima di WHEN manca CASE." }
        if qui.e("SELECT") {
            let cte = caso.verbo == "WITH" && qui.profondita == comando[0].profondita && caso.elemento(punto - 2)?.tipo == .chiude
            return cte && caso.clausola(punto) == nil ? "Dopo l’ultima CTE non va la virgola."
                : "Una query dentro un’altra va scritta fra parentesi."
        }
        let elemento = qui.eNome || qui.tipo == .numero || qui.tipo == .testo || qui.tipo == .apre
        return elemento ? nil : "Subito prima c’è una virgola di troppo."
    }

    // MARK: Query, clausole e parentesi

    private func queryInterna(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if caso.verbo == "WITH", prima.tipo == .chiude, caso.clausola(punto) == nil, qui.eNome, parolaScrittaMale(qui, prima) == nil {
            return caso.elemento(punto + 1)?.e("AS") == true ? "Fra una CTE e la seguente va una virgola."
                : "Dopo le CTE la query comincia con SELECT."
        }
        if qui.eNome, prima.e("ALL") || prima.e("UNION") || prima.e("EXCEPT") || prima.e("INTERSECT")
            || prima.e("AS") && caso.verbo == "CREATE" && caso.clausola(punto) == nil, parolaScrittaMale(qui, prima) == nil {
            return "Dopo \(prima.maiuscolo) la query comincia con SELECT."
        }
        guard qui.e("SELECT") else { return nil }
        if conclude(punto - 1), let aperta = caso.aperte(prima: punto).last, caso.elemento(aperta - 1)?.e("AS") == true {
            return "Prima di questo SELECT manca la parentesi che chiude la CTE."
        }
        if prima.e("AS"), caso.verbo == "WITH" { return "La query di una CTE va scritta fra parentesi." }
        if prima.tipo == .operatore || prima.e("EXISTS") || prima.e("IN") {
            return "Una query dentro un’altra va scritta fra parentesi."
        }
        let creazione = caso.verbo == "CREATE" && !comando[..<punto].contains { $0.e("AS") }
        if creazione, prima.eNome { return "Dopo \(prima.testo) manca AS." }
        guard prima.tipo == .apre, let nome = caso.elemento(punto - 2), nome.eNome else { return nil }
        if creazione { return "Dopo \(nome.testo) manca AS." }
        if caso.verbo == "WITH", let introduce = caso.elemento(punto - 3),
           introduce.e("WITH") || introduce.tipo == .virgola && caso.clausola(punto - 2) == nil {
            return "Dopo \(nome.testo) manca AS."
        }
        if caso.elemento(punto - 3)?.e("INTO") == true { return "Dopo la tabella la query si scrive senza parentesi." }
        if let parola = Self.piuSimile(nome.testo, ["EXISTS"]) { return "Forse volevi scrivere \(parola), non \(nome.testo)." }
        // «prezzo (SELECT …)»: SQLite legge prezzo come il nome di una funzione.
        return caso.inCondizione(punto - 2) && !Self.funzioni.contains(nome.maiuscolo)
            ? "Fra \(nome.testo) e la query fra parentesi manca un confronto, per esempio =."
            : "Una query dentro una funzione vuole parentesi sue, oltre a quelle della funzione."
    }

    private static let ordine = ["SELECT", "FROM", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT"]

    /// «GROUP BY» e «ORDER BY» sono fatte di due parole.
    private static func intera(_ clausola: String) -> String { ["GROUP", "ORDER"].contains(clausola) ? clausola + " BY" : clausola }

    /// La posizione di una clausola nell'ordine in cui vanno scritte.
    private static func rango(_ parola: String) -> Int? { ordine.firstIndex(of: parola) }

    private func clausole(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.tipo == .parolaChiave else { return nil }
        if caso.verbo == "UPDATE" {
            let set = comando[..<punto].contains { $0.e("SET") }
            if qui.e("SET"), set { return "SET si scrive una volta sola: separa le colonne con una virgola." }
            if qui.e("WHERE"), !set { return "In UPDATE scrivi prima SET con i nuovi valori, poi WHERE." }
            if qui.e("WHERE"), let colonna = caso.elemento(punto - 1), colonna.eNome, let prima = caso.elemento(punto - 2),
               prima.e("SET") || prima.tipo == .virgola { return "Dopo \(colonna.testo) mancano = e il nuovo valore." }
        }
        let precedenti = caso.parole(caso.query(attornoA: punto)).filter { $0.posizione < punto }.map(\.testo)
        if ["JOIN", "LEFT", "INNER"].contains(qui.maiuscolo),
           let dopo = precedenti.first(where: { ["WHERE", "GROUP", "HAVING", "ORDER", "LIMIT"].contains($0) }) {
            return "I collegamenti con JOIN vanno prima di \(Self.intera(dopo)), subito dopo FROM."
        }
        if qui.e("PARTITION"), comando[..<punto].last(where: { $0.tipo == .parolaChiave })?.e("BY") == true {
            return "Dentro OVER scrivi prima PARTITION BY, poi ORDER BY."
        }
        if let rango = Self.rango(qui.maiuscolo), rango > 0 {
            func precedenti(_ i: Int) -> [Int] {
                caso.parole(caso.query(attornoA: i)).filter { $0.posizione < i }.compactMap { Self.rango($0.testo) }
            }
            let fuoriPosto = { (elenco: [Int]) in elenco.contains { $0 >= rango } }
            let interne = precedenti(punto), aperte = caso.aperte(prima: punto)
            let nome = Self.intera(qui.maiuscolo)
            guard fuoriPosto(interne) else { return nil }
            if let ultima = aperte.last, !fuoriPosto(precedenti(ultima)) {
                return "Forse prima di \(nome) manca la parentesi che chiude la query interna."
            }
            guard interne.contains(rango) else {
                return "Le parti di una query vanno in quest’ordine: SELECT, FROM, WHERE, GROUP BY, HAVING, ORDER BY, LIMIT."
            }
            switch qui.maiuscolo {
            case "WHERE", "HAVING": return "\(nome) compare due volte: unisci le condizioni con AND oppure OR."
            case "ORDER", "GROUP": return "\(nome) compare due volte: scrivi le colonne in un solo \(nome), separate da virgole."
            case "FROM": return "FROM compare due volte: per leggere un’altra tabella usa JOIN."
            default: return "\(nome) compare due volte."
            }
        }
        return nil
    }

    /// «COUNT(* AS n»: dentro le parentesi di una funzione, o di un elenco, non può cominciare un'altra parte della query.
    private func parentesiNonChiusa(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if prima.tipo == .apre, !qui.e("SELECT"), !qui.e("WITH"), parolaScrittaMale(qui, prima) == nil,
           let introduce = caso.elemento(punto - 2), introduce.e("EXISTS") || introduce.e("AS") && caso.verbo == "WITH" {
            return Self.senzaSelect
        }
        guard !creaTabella else { return nil }
        let fuori: Set<String> = ["AS", "OVER", "FROM", "JOIN", "ON", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "VALUES"]
        for aperta in caso.aperte(prima: punto).reversed() {
            guard let dopo = caso.elemento(aperta + 1), !dopo.e("SELECT"), !dopo.e("WITH") else { return nil }
            let introduce = caso.elemento(aperta - 1), nome = introduce?.maiuscolo ?? ""
            guard !["CAST", "FROM", "JOIN", "TRIM", "SUBSTRING"].contains(nome) else { continue }
            // ORDER BY può stare dentro OVER e, nelle versioni recenti, dentro GROUP_CONCAT.
            let ammesse: Set<String> = nome == "OVER" || nome == "GROUP_CONCAT" ? ["ORDER"] : []
            guard let i = ((aperta + 1)...punto).first(where: { i in
                comando[i].tipo == .parolaChiave && comando[i].profondita == comando[aperta].profondita + 1
                    && fuori.subtracting(ammesse).contains(comando[i].maiuscolo)
            }) else { continue }
            if nome == "EXTRACT" { return "SQLite non ha EXTRACT. L’anno di una data si ricava con strftime('%Y', data)." }
            // Se la parentesi è chiusa e contiene FROM, doveva essere una query.
            if comando[i].e("FROM"), introduce?.eNome != true, caso.chiusura(di: aperta) != nil { return Self.senzaSelect }
            return "Prima di \(Self.intera(comando[i].maiuscolo)) manca una parentesi chiusa."
        }
        let conteggio = prima.testo == "*" && caso.elemento(punto - 2)?.tipo == .apre && caso.elemento(punto - 3)?.maiuscolo == "COUNT"
        return conteggio && qui.tipo != .chiude ? "Dopo COUNT(* manca la parentesi chiusa." : nil
    }

    private static let senzaSelect = "La query fra parentesi comincia con SELECT."

    private var creaTabella: Bool { caso.verbo == "CREATE" && comando.contains { $0.e("TABLE") } }

    private func parentesiInPiu(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        qui.tipo == .chiude && caso.aperte(prima: punto).isEmpty ? "Questa parentesi chiusa è di troppo: nessuna è aperta." : nil
    }

    // MARK: Parole

    /// «FROM FROM»: la stessa parola due volte.
    private func ripetizione(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        // In «clienti c c.id» la seconda c comincia un confronto.
        guard qui.tipo == prima.tipo, qui.tipo == .parolaChiave || qui.tipo == .nome && caso.elemento(punto + 1)?.tipo != .punto,
              uguali(qui.testo, prima.testo), caso.clausola(punto) != "SET" else { return nil }
        return "\(qui.testo) è scritto due volte di seguito."
    }

    static let funzioni: Set<String> = [
        "COUNT", "SUM", "AVG", "MIN", "MAX", "ROUND", "COALESCE", "IFNULL", "NULLIF", "LENGTH", "UPPER", "LOWER", "TRIM", "SUBSTR",
        "STRFTIME", "JULIANDAY", "ROW_NUMBER", "RANK", "DENSE_RANK", "GROUP_CONCAT",
    ]

    /// «SUM scorte»: senza parentesi SQLite legge SUM come il nome di una colonna.
    var funzioneSenzaParentesi: String? {
        for i in comando.indices.dropLast() where i < punto && comando[i].tipo == .nome && Self.funzioni.contains(comando[i].maiuscolo) {
            let introdotta = caso.elemento(i - 1).map {
                [.virgola, .apre, .operatore].contains($0.tipo) || $0.tipo == .parolaChiave && !$0.e("AS")
            } ?? false
            guard introdotta, !caso.nomiDati.contains(where: { uguali($0, comando[i].testo) }) else { continue }
            let dopo = comando[i + 1], argomento: String
            if dopo.testo == "*" { argomento = "*" } else {
                guard dopo.eNome || dopo.tipo == .numero || dopo.tipo == .testo || dopo.e("DISTINCT") || dopo.e("CASE") else { continue }
                argomento = dopo.eNome && caso.elemento(i + 2)?.tipo != .apre ? riferimento(i + 1) : "…"
            }
            return "\(comando[i].testo) vuole le parentesi: \(comando[i].testo)(\(argomento))."
        }
        return nil
    }

    /// «o.stato» per intero, oppure l'elemento da solo.
    private func riferimento(_ i: Int) -> String {
        guard comando[i].eNome, caso.elemento(i + 1)?.tipo == .punto, let colonna = caso.elemento(i + 2), colonna.eNome
        else { return comando[i].testo }
        return "\(comando[i].testo).\(colonna.testo)"
    }

    /// «o id» al posto di «o.id».
    private func puntoMancante(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.eNome, prima.eNome, caso.elemento(punto - 2)?.tipo != .punto, caso.elemento(punto - 2)?.e("AS") != true,
              ![.punto, .apre].contains(caso.elemento(punto + 1)?.tipo), caso.precedeUnPunto(prima.nomePulito), !["FROM", "JOIN"].contains(caso.clausola(punto)) else { return nil }
        return "Fra \(prima.testo) e \(qui.testo) manca il punto: \(prima.testo).\(qui.testo)."
    }

    /// «LEFT JON ordini o»: SQLite aspetta JOIN e si ferma qualche elemento dopo.
    private func collegamento(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard let i = (max(1, punto - 2)...punto).last(where: {
            comando[$0].tipo == .nome && ["LEFT", "INNER", "CROSS", "OUTER"].contains(comando[$0 - 1].maiuscolo)
        }) else { return nil }
        return Self.piuSimile(comando[i].testo, ["JOIN"]).map { "Forse volevi scrivere \($0), non \(comando[i].testo)." }
            ?? "Dopo \(comando[i - 1].maiuscolo) manca JOIN."
    }

    /// Una parola di SQL usata come nome di una colonna, di una tabella o di un oggetto.
    private func nomeRiservato(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard qui.tipo == .parolaChiave else { return nil }
        let riservata = "\(qui.testo) è una parola riservata di SQL. Come nome scegline un altro."
        if qui.e("ORDER") || qui.e("GROUP") {
            guard let dopo = caso.elemento(punto + 1) else { return riservata }
            let alPostoDiUnNome = prima.e("AS") || prima.e("TABLE") || prima.e("SELECT") || [.virgola, .apre, .punto].contains(prima.tipo)
            return !dopo.e("BY") && (alPostoDiUnNome || !dopo.eNome) ? riservata : nil
        }
        let vincoli: Set<String> = ["PRIMARY", "FOREIGN", "UNIQUE", "CHECK", "CONSTRAINT", "NOT", "NULL", "SELECT", "DEFAULT", "REFERENCES"]
        if prima.e("AS") {
            // «prezzo AS FROM prodotti»: manca il nome. «prezzo AS from FROM prodotti»: il nome è from.
            let seguono: Set<String> = ["ON", "AS", "JOIN", "LEFT", "INNER", "CROSS", "UNION", "EXCEPT", "INTERSECT"]
            guard Self.rango(qui.maiuscolo) != nil || seguono.contains(qui.maiuscolo) else { return riservata }
            let dopo = caso.elemento(punto + 1)
            return dopo == nil || dopo?.tipo == .virgola || Self.rango(dopo?.maiuscolo ?? "") != nil ? riservata : nil
        }
        guard caso.verbo == "CREATE", comando.count > 1, comando[1].e("TABLE") else { return nil }
        if prima.e("TABLE") { return riservata }
        // Il nome di una colonna.
        let inElenco = caso.aperte(prima: punto).count == 1 && (prima.tipo == .apre || prima.tipo == .virgola)
        return inElenco && !vincoli.contains(qui.maiuscolo) && caso.elemento(punto + 1)?.eNome == true ? riservata : nil
    }

    /// Ciò che ciascun comando vuole subito dopo le sue prime parole.
    private func parolaDelComando(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        if qui.e("DISTINCT") { return "DISTINCT si scrive una volta sola, subito dopo SELECT." }
        if qui.tipo == .apre {
            if caso.verbo == "INSERT", prima.tipo == .chiude {
                return comando[..<punto].contains { $0.e("VALUES") } ? "Fra un gruppo di valori e il seguente va una virgola."
                    : "Prima dei valori manca VALUES."
            }
            if prima.e("OVER"), let funzione = caso.elemento(punto - 2), funzione.eNome {
                return "Prima di OVER servono le parentesi della funzione: \(funzione.testo)()."
            }
        }
        if prima.e("DESC") || prima.e("ASC"), let precedente = caso.elemento(punto - 2), precedente.e("BY") || precedente.tipo == .virgola {
            return "\(prima.maiuscolo) si scrive dopo la colonna."
        }
        // Una parola scritta male, come FORM o INT, ha già la sua spiegazione.
        guard qui.eNome, parolaScrittaMale(qui, prima) == nil else { return nil }
        if prima.e("CHECK") { return "Dopo CHECK la condizione va fra parentesi." }
        let nome = qui.testo
        switch caso.verbo {
        case "CREATE" where prima.e("CREATE"): return "Dopo CREATE va TABLE, VIEW oppure INDEX."
        case "DELETE" where prima.e("DELETE"):
            return comando.contains { $0.e("FROM") } ? "DELETE elimina righe intere: dopo DELETE va subito FROM." : "Dopo DELETE manca FROM."
        case "INSERT" where prima.e("INSERT"): return "Dopo INSERT manca INTO."
        case "INSERT" where caso.elemento(punto - 2)?.e("INTO") == true: return "Dopo il nome della tabella le colonne vanno fra parentesi."
        case "UPDATE" where punto == 2: return "Dopo il nome della tabella manca SET."
        case "CREATE":
            if prima.e("KEY"), caso.elemento(punto - 2)?.e("FOREIGN") == true {
                return "Dopo FOREIGN KEY la colonna va fra parentesi."
            }
            if caso.elemento(punto - 2)?.e("REFERENCES") == true {
                return "La colonna della tabella collegata va fra parentesi: \(prima.testo)(\(nome))."
            }
            guard caso.aperte(prima: punto).isEmpty else { return nil }
            if comando[..<punto].contains(where: { $0.e("INDEX") }) {
                return comando[..<punto].contains { $0.e("ON") } ? "Le colonne dell’indice vanno fra parentesi."
                    : "Dopo il nome dell’indice manca ON."
            }
            return comando[..<punto].contains { $0.e("TABLE") } ? "Le colonne della tabella vanno fra parentesi." : nil
        default: return nil
        }
    }

    /// Le parole che si possono riconoscere anche con una lettera sbagliata.
    private static let parole = [
        "SELECT", "DISTINCT", "FROM", "WHERE", "GROUP", "ORDER", "HAVING", "LIMIT", "JOIN", "INNER", "LEFT", "AND", "LIKE",
        "BETWEEN", "NULL", "EXISTS", "CASE", "WHEN", "THEN", "ELSE", "END", "DESC", "ASC", "UNION", "EXCEPT", "INTERSECT",
        "INTO", "VALUES", "SET", "TABLE", "VIEW", "INDEX", "PRIMARY", "FOREIGN", "REFERENCES", "UNIQUE", "CHECK", "DEFAULT",
        "TRANSACTION", "PARTITION", "OVER", "ROWS", "NOT",
    ]

    /// Un nome inatteso che somiglia a una parola di SQL. Spesso SQLite si ferma sull'elemento dopo: in
    /// «SELECT nome FORM prodotti» legge FORM come il nome dato alla colonna.
    private func parolaScrittaMale(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        var sospetti = [punto]
        let introducono: Set<String> = ["FROM", "JOIN", "INTO", "UPDATE", "TABLE", "VIEW", "INDEX", "AS"]
        if let precedente = caso.elemento(punto - 2), precedente.tipo != .punto, !introducono.contains(precedente.maiuscolo) {
            sospetti.append(punto - 1)
        }
        // «LEFT JOUN ordini ON»: la parola sbagliata è due elementi più indietro.
        if qui.e("ON"), punto >= 2 { sospetti.append(punto - 2) }
        for i in sospetti where comando[i].tipo == .nome {
            guard let parola = parolaSimile(i) else { continue }
            return "Forse volevi scrivere \(parola)" + (uguali(comando[i].testo, "non") ? "." : ", non \(comando[i].testo).")
        }
        return nil
    }

    private func parolaSimile(_ i: Int) -> String? {
        let testo = comando[i].testo, condizione = caso.inCondizione(i)
        if condizione, !caso.precedeUnPunto(testo) {
            if ["e", "ed"].contains(testo.lowercased()) { return "AND" }
            if ["o", "oppure"].contains(testo.lowercased()) { return "OR" }
        }
        // I nomi dell'archivio, e quelli usati anche altrove nel comando, sono giusti così.
        let noti = caso.scenario?.tabelle.flatMap { [$0.nome] + $0.campi } ?? []
        guard testo.count >= 2, !noti.contains(where: { uguali($0, testo) }),
              comando.filter({ $0.eNome && uguali($0.nomePulito, testo) }).count == 1 else { return nil }
        let dopo = caso.elemento(i + 1), finestra = caso.inOver(i)
        let parole = Self.parole.filter { parola in
            switch parola {
            case "AND": return condizione
            case "ASC", "DESC": return finestra || caso.clausola(i) == "ORDER"
            case "SET": return caso.verbo == "UPDATE"
            case "WHEN", "THEN", "ELSE", "END": return comando[..<i].contains { $0.e("CASE") }
            case "NOT": return ["IN", "LIKE", "BETWEEN", "EXISTS", "NULL"].contains(dopo?.maiuscolo)
            case "OVER": return dopo?.tipo == .apre
            case "ROWS": return finestra
            default: return testo.count >= 3
            }
        }
        return Self.piuSimile(testo, parole)
    }

    /// Più severo che per i nomi dell'archivio: una parola di SQL si riconosce se cambia una lettera sola,
    /// due quando è lunga.
    private static func piuSimile(_ testo: String, _ parole: [String]) -> String? {
        SpiegatoreErrori.piuSimile(testo, parole, distanza: testo.count < 7 ? 1 : 2)
    }

    /// «citta = Reggio Emilia»: più parole di seguito dopo un confronto sono un testo.
    private func testoSenzaApici(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        guard prima.tipo == .nome, !creaTabella, caso.attendeUnValore(punto - 1),
              !caso.citate.contains(where: { $0.tabella.haCampo(prima.testo) }) else { return nil }
        let testo = caso.testoContinuo(da: punto - 1)
        return testo == prima.testo ? nil : "Se è un testo, scrivilo fra apici singoli: \(testoSQL(testo))."
    }

    // MARK: Che cosa manca in mezzo

    /// Vero se l'elemento `i` può concludere un valore, un nome o una condizione.
    private func conclude(_ i: Int) -> Bool {
        guard let elemento = caso.elemento(i) else { return false }
        return elemento.eNome || [.numero, .testo, .chiude].contains(elemento.tipo)
            || ["NULL", "END", "KEY", "UNIQUE", "DESC", "ASC"].contains(elemento.maiuscolo) || asteriscoDelleColonne(i)
    }

    /// Fra due elementi che non possono stare uno accanto all'altro manca qualcosa.
    private func separatore(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        // «FROM prodotti BY prezzo»: BY passa per un alias, e SQLite si ferma dopo.
        if qui.e("BY") || prima.e("BY") && !["ORDER", "GROUP", "PARTITION"].contains(caso.elemento(punto - 2)?.maiuscolo) {
            return "Prima di BY manca \(caso.inOver(punto) ? "PARTITION oppure ORDER" : "ORDER oppure GROUP")."
        }
        if qui.e("EXISTS"), prima.e("NOT"), conclude(punto - 2) { return manca(fra: punto - 1) }
        guard conclude(punto - 1) || prima.e("BEGIN") else { return nil }
        let comandi: Set<String> = ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "BEGIN", "COMMIT", "ROLLBACK", "DROP"]
        if qui.tipo == .parolaChiave, comandi.contains(qui.maiuscolo), caso.aperte(prima: punto).isEmpty {
            return "Forse manca il punto e virgola che chiude l’istruzione precedente."
        }
        if qui.e("ON") { return "ON segue JOIN e il nome della tabella da collegare." }
        if qui.e("NULL"), caso.inCondizione(punto) { return "Per cercare un dato mancante scrivi IS NULL." }
        if qui.tipo == .apre, let dentro = caso.elemento(punto + 1), dentro.e("PARTITION") || dentro.e("ORDER") {
            return "Prima di questa parentesi manca OVER."
        }
        if prima.maiuscolo == "TOP" { return "Per limitare le righe scrivi LIMIT in fondo alla query." }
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
    private func manca(fra i: Int) -> String? {
        let nome = comando[i].tipo == .apre ? "questa parentesi" : riferimento(i)
        let virgola = "Forse manca una virgola prima di \(nome).", condizioni = "Fra due condizioni serve AND oppure OR."
        let modello = comando[i].tipo == .testo && nome.contains("%")
        let confronto = "Prima di \(nome) manca un confronto, per esempio \(modello ? "LIKE" : "=")."
        if let parte = caso.parteDiCase(i) {
            if parte == "THEN" { return "Dopo il risultato di THEN va un altro WHEN, ELSE oppure END." }
            guard parte == "WHEN" else { return mancaNelCase(prima: i) }
            guard caso.confronta(prima: i) else { return confronto }
            // Se THEN c'è, più avanti, le condizioni sono due.
            let seguente = comando[i...].first { $0.e("THEN") || $0.e("WHEN") || $0.e("END") }
            return seguente?.e("THEN") == true ? condizioni : mancaNelCase(prima: i)
        }
        if let aperta = caso.aperte(prima: i).last, let dopo = caso.elemento(aperta + 1), !dopo.e("SELECT"), !dopo.e("WITH") {
            // Un elenco segue un nome, IN, VALUES, KEY o OVER; le altre parentesi raggruppano condizioni o calcoli.
            let introduce = caso.elemento(aperta - 1)
            if introduce?.eNome == true || introduce?.tipo == .virgola || ["IN", "VALUES", "KEY", "OVER"].contains(introduce?.maiuscolo) {
                // «REFERENCES ticket(id, esito TEXT»: in CREATE TABLE una parentesi interna rimasta aperta.
                return creaTabella && caso.aperte(prima: i).count > 1 ? "Forse manca una parentesi chiusa prima di questa colonna." : virgola
            }
            return caso.inCondizione(i) ? (caso.confronta(prima: i) ? condizioni : confronto) : nil
        }
        let parole = caso.parole(caso.query(attornoA: i)).map(\.testo)
        let collegata = "Per leggere un’altra tabella serve JOIN."
        switch caso.clausola(i) {
        case "SELECT":
            guard !parole.contains("FROM") else { return virgola }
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
        case "FROM": return caso.iniziaUnConfronto(i) ? "Prima di \(nome) manca WHERE." : collegata
        case "JOIN": return caso.iniziaUnConfronto(i) ? "Prima di \(nome) manca ON." : collegata
        case "ON" where caso.eTabella(comando[i].nomePulito) && !caso.iniziaUnConfronto(i): return collegata
        case "ON" where caso.confronta(prima: i) && !parole.contains("WHERE"): return "Prima di \(nome) manca WHERE, AND oppure OR."
        case "WHERE", "HAVING", "ON": return caso.confronta(prima: i) ? condizioni : confronto
        default: return nil
        }
    }
}
