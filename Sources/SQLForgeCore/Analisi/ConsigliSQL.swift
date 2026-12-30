import Foundation

/// Che cosa conviene scrivere diversamente in un comando che SQLite esegue senza errori.
///
/// Chi comincia vede un risultato strano e non sa perché: SQL ha accettato il testo, ma gli ha dato un altro
/// significato. Ogni frase resta vera anche quando il comando era voluto proprio così.
struct ConsigliSQL: StrutturaComando {
    let comando: [TokenSQL]
    private let analisi: AnalisiIstruzione
    private let esito: EsitoIstruzione
    private let archivio: ConnessioneSQLite
    /// Dopo questo momento non si fanno altre prove: toglierebbero tempo alle istruzioni che seguono.
    private let termine = DispatchTime.now() + 0.5

    /// - Parameter archivio: la copia su cui il comando è stato eseguito, per riconoscere tabelle e colonne.
    init(_ esito: EsitoIstruzione, _ analisi: AnalisiIstruzione, archivio: ConnessioneSQLite) {
        comando = analisi.elementi
        self.analisi = analisi
        self.esito = esito
        self.archivio = archivio
    }

    var tutti: [String] {
        // Un testo enorme non è scritto a mano.
        guard esito.testo.utf8.count < 10_000 else { return [] }
        let regole = [
            virgoletteDoppie, nullFraApici, confrontoConNull, nullInElenco, caseConValore, valoreDaSolo, colonnaDaSola, confrontiDiSeguito,
            maiVeroOSempre, segniFraCondizioni, calcoliConTesti, colonnaFraApici, modelloDiLike, percentualeSenzaLike, elencoInUnTesto,
            limitiInvertiti, andFraColonne, tipoComeNome, tipoSconosciuto, numerazioneAutomatica, assegnazioneConSegno, dataSenzaApici, dataInAltraForma, migliaia, decimaliConVirgola, divisioneIntera, virgolaMancante,
            distinctFraParentesi, soloLaPrimaRiga, senzaGruppi, fuoriDaiGruppi, senzaCollegamento, leftJoinFiltrato, conteggioConLeftJoin,
            notInConNull,
        ]
        let trovati = regole.compactMap { $0() }
        // Un valore che non c'è spiega il risultato vuoto soltanto se il comando è scritto bene.
        return trovati.isEmpty ? [testoAssente()].compactMap { $0 } : trovati
    }

    // MARK: Parti del comando

    private static let uguaglianze: Set<String> = ["=", "=="], differenze: Set<String> = ["<>", "!="]
    private static let ordini: Set<String> = ["<", ">", "<=", ">="]

    /// Vero per un numero o un testo scritto a mano.
    private func letterale(_ i: Int) -> Bool { [.testo, .numero].contains(elemento(i)?.tipo) }

    /// La colonna che comincia nella posizione `i` e il suo ultimo elemento: «o.stato» ne ha tre.
    private func colonna(da i: Int) -> (testo: String, fine: Int)? {
        guard elemento(i)?.eNome == true else { return nil }
        let fine = elemento(i + 1)?.tipo == .punto ? i + 2 : i
        guard elemento(fine)?.eNome == true, elemento(fine + 1)?.tipo != .apre else { return nil }
        return (riferimento(i), fine)
    }

    /// La colonna che finisce nella posizione `i` e il suo primo elemento.
    private func colonna(finoA i: Int) -> (testo: String, inizio: Int)? {
        guard elemento(i)?.eNome == true else { return nil }
        return (riferimento(cheFinisceIn: i), elemento(i - 1)?.tipo == .punto ? i - 2 : i)
    }

    /// Il nome di una colonna, senza quello della tabella che la precede.
    private func nome(_ colonna: String) -> String {
        (colonna.split(separator: ".").last ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "\"`[]")).lowercased()
    }

    /// Vero se la condizione finisce prima della posizione `i`: «(scorte) > 0» continua anche dopo la parentesi.
    private func finisceCondizione(_ i: Int) -> Bool {
        guard let dopo = comando[min(i, comando.count)...].firstIndex(where: { $0.tipo != .chiude }) else { return true }
        return comando[dopo].tipo == .parolaChiave && !eConfronto(dopo) && !["NOT", "ISNULL", "NOTNULL", "COLLATE"].contains(comando[dopo].maiuscolo)
    }

    /// Dove finisce ciò che si confronta con il valore nella posizione `i`, in un elenco IN, fra i limiti di BETWEEN o con un segno.
    private func confrontato(con i: Int) -> Int? {
        var parola = i - 1
        if let aperta = aperte(prima: i).last, elemento(aperta - 1)?.e("IN") == true { parola = aperta - 1 }
        if elemento(i - 1)?.e("AND") == true, limiteDiBetween(i - 1) { parola = comando[..<i].lastIndex { $0.e("BETWEEN") } ?? parola }
        guard eConfronto(parola) else { return nil }
        return elemento(parola - 1)?.e("NOT") == true ? parola - 2 : parola - 1
    }

    /// Vero se nella posizione `i` comincia una condizione.
    private func cominciaCondizione(_ i: Int) -> Bool {
        // Le parentesi di «WHERE (citta …» raggruppano, quelle di «LENGTH(citta)» e «IN (citta» no.
        let prima = comando[..<i].last { $0.tipo != .apre }, apre = elemento(i - 1)?.tipo == .apre
        guard let prima, ["WHERE", "AND", "OR", "ON", "HAVING", "WHEN", "NOT"].contains(prima.maiuscolo), prima.tipo == .parolaChiave else { return false }
        return analisi.verbo != .create && (apre || !limiteDiBetween(i - 1)) && inCondizione(i)
    }

    /// Vero se una delle tabelle lette ha una colonna con questo nome.
    private func esiste(colonna: String) -> Bool { esito.traccia.tabelleLette.contains { archivio.tipo(nome(colonna), in: $0) != nil } }

    /// Vero se la colonna letta nella posizione `i` è stata creata con uno di questi tipi. Falso se viene da una CTE o da una
    /// vista: lì una colonna può contenere altro, anche se ha lo stesso nome di quella della tabella.
    private func colonna(_ colonna: String, letta i: Int, ha tipi: [String]) -> Bool {
        tabelle(di: colonna, letta: i).compactMap { archivio.tipo(nome(colonna), in: $0) }.contains { tipo in tipi.contains(where: tipo.contains) }
    }

    /// Vero se la colonna è stata creata per dei testi, come TEXT e VARCHAR(20), o per delle date, che lo sono.
    private func contieneTesti(_ nome: String, letta i: Int) -> Bool { colonna(nome, letta: i, ha: ["TEXT", "CHAR", "CLOB", "DATE"]) }

    /// Una query, principale o interna, divisa nelle sue parti.
    private struct Lettura {
        /// Da SELECT fino a UNION o alla parentesi che la chiude.
        let tutta: Range<Int>
        /// Le colonne da leggere, fino a FROM.
        let selezione: Range<Int>
        let parti: [String: Range<Int>]
        let livello: Int
        /// Unita ad altre con UNION, EXCEPT o INTERSECT.
        let unita: Bool
    }

    private var letture: [Lettura] {
        let unioni: Set<String> = ["UNION", "EXCEPT", "INTERSECT"]
        let clausole: Set<String> = ["FROM", "WHERE", "GROUP", "HAVING", "WINDOW", "ORDER", "LIMIT"]
        return comando.indices.filter { comando[$0].e("SELECT") }.map { inizio in
            let livello = comando[inizio].profondita
            func qui(_ i: Int) -> Bool { comando[i].profondita == livello && comando[i].tipo == .parolaChiave }
            let fine = comando.indices[(inizio + 1)...].first {
                comando[$0].profondita < livello || qui($0) && unioni.contains(comando[$0].maiuscolo)
            } ?? comando.count
            let confini = (inizio + 1..<fine).filter { qui($0) && clausole.contains(comando[$0].maiuscolo) }
            var parti: [String: Range<Int>] = [:]
            for (n, i) in confini.enumerated() {
                let primo = elemento(i + 1)?.e("BY") == true ? i + 2 : i + 1
                let ultimo = n + 1 < confini.count ? confini[n + 1] : fine
                parti[comando[i].maiuscolo] = min(primo, ultimo)..<ultimo
            }
            let voci = elemento(inizio + 1).map { $0.e("DISTINCT") || $0.e("ALL") } == true ? inizio + 2 : inizio + 1
            let primaUnione = elemento(inizio - 1).map { unioni.contains($0.maiuscolo) || $0.e("ALL") } ?? false
            return Lettura(tutta: inizio..<fine, selezione: min(voci, confini.first ?? fine)..<(confini.first ?? fine), parti: parti, livello: livello,
                           unita: primaUnione || fine < comando.count && comando[fine].profondita == livello)
        }
    }

    /// Le voci separate da virgole di una parte della query.
    private func voci(_ parte: Range<Int>?, _ livello: Int) -> [Range<Int>] {
        guard let parte, !parte.isEmpty else { return [] }
        let virgole = parte.filter { comando[$0].tipo == .virgola && comando[$0].profondita == livello }
        return zip([parte.lowerBound] + virgole.map { $0 + 1 }, virgole + [parte.upperBound]).filter { $0 < $1 }.map { $0..<$1 }
    }

    /// Per «c.nome» e «c.nome AS cliente» la colonna e il titolo che riceve; per un calcolo niente.
    private func soloColonna(_ voce: Range<Int>) -> (testo: String, titolo: String?)? {
        guard let colonna = colonna(da: voce.lowerBound), colonna.fine < voce.upperBound else { return nil }
        let resto = comando[(colonna.fine + 1)..<voce.upperBound]
        guard resto.isEmpty || resto.last!.eNome && (resto.count == 1 || resto.count == 2 && resto.first!.e("AS")) else { return nil }
        return (colonna.testo, resto.last?.nomePulito)
    }

    /// Vero se la voce usa una di queste funzioni sulle righe del gruppo, non in una query interna né con OVER.
    private func riassume(_ voce: Range<Int>, con funzioni: Set<String>) -> Bool {
        voce.contains { funzioni.contains(comando[$0].maiuscolo) && elemento($0 + 1)?.tipo == .apre }
            && !voce.contains { comando[$0].e("SELECT") || comando[$0].e("OVER") }
    }

    /// Una lettura di prova; niente se la query è lenta o se le prove sono già state troppe.
    private func prova(_ sql: String) -> Tabella? {
        guard esito.durata < 0.5, DispatchTime.now() < termine else { return nil }
        return try? archivio.leggi(sql)
    }

    /// Quante righe dà la query fra parentesi aperta nella posizione `aperta`, contando al massimo fino a due.
    /// Niente se da sola non si può eseguire, perché usa colonne della query che la contiene.
    private func righe(dellaQuery aperta: Int, dove condizione: String = "1") -> Int? {
        guard elemento(aperta)?.tipo == .apre, let chiusa = chiusura(di: aperta), !modificata(laQuery: aperta..<chiusa) else { return nil }
        let testo = esito.testo, interna = testo[comando[aperta].intervallo.upperBound..<comando[chiusa].intervallo.lowerBound]
        // Le CTE scritte all'inizio servono anche alla query interna.
        let principale = verbo == "WITH" ? comando.first { $0.profondita == 0 && ["SELECT", "INSERT", "UPDATE", "DELETE"].contains($0.maiuscolo) } : nil
        let cte = principale.map { "\(testo[comando[0].intervallo.lowerBound..<$0.intervallo.lowerBound]), " } ?? "WITH "
        return prova("\(cte)consiglio(valore) AS (\(interna)\n) SELECT 1 FROM consiglio WHERE \(condizione) LIMIT 2")?.righe.count
    }

    /// Vero se il comando può aver cambiato le righe che la query interna trova: eseguita adesso non direbbe quante erano prima.
    private func modificata(laQuery interna: Range<Int>) -> Bool {
        guard analisi.verbo.modificaDati else { return false }
        let principale = comando.firstIndex { $0.profondita == 0 && ["INSERT", "UPDATE", "DELETE"].contains($0.maiuscolo) } ?? 0
        // La query interna può leggere anche una CTE, e la CTE la tabella che cambia.
        let lette = letture.filter { interna.contains($0.tutta.lowerBound) || $0.tutta.lowerBound < principale }
        let cte = Set(analisi.nomiCTE.map { $0.lowercased() })
        guard lette.flatMap(fonti).contains(where: { fonte in
            fonte.nome.map { esito.traccia.tabelleScritte.contains($0.lowercased()) || !archivio.haTabella($0) && !cte.contains($0.lowercased()) } ?? false
        }) else { return false }
        // UPDATE non aggiunge né toglie righe: conta solo se cambia una colonna usata per sceglierle.
        guard analisi.verbo == .update else { return true }
        let cambiate = Set(comando.indices.filter { elemento($0 + 1)?.testo == "=" && clausola($0) == "SET" && comando[$0].eNome }.map { comando[$0].nomePulito.lowercased() })
        return lette.contains { lettura in lettura.tutta.contains { !lettura.selezione.contains($0) && cambiate.contains(comando[$0].nomePulito.lowercased()) } }
    }

    // MARK: Testi e NULL

    private func virgoletteDoppie() -> String? {
        esito.testiFraVirgolette.first { !uguali($0, "NULL") }.map {
            "SQLite ha letto \"\($0)\" come un testo, perché non c’è una colonna con questo nome. "
                // In «"L''isola"» l'apostrofo è già doppio, come va scritto fra apici.
                + "Per i testi usa gli apici singoli: \($0.contains("''") ? "'\($0)'" : testoSQL($0))."
        }
    }

    private func nullFraApici() -> String? {
        guard comando.contains(where: { $0.valoreTesto.map { uguali($0, "NULL") } ?? false })
                || esito.testiFraVirgolette.contains(where: { uguali($0, "NULL") }) else { return nil }
        return "'NULL' fra apici è un testo. Un dato mancante si scrive NULL, senza apici, e si cerca con IS NULL o IS NOT NULL."
    }

    /// «email = NULL»
    private func confrontoConNull() -> String? {
        for i in comando.indices where comando[i].tipo == .operatore && (elemento(i + 1)?.e("NULL") == true || elemento(i - 1)?.e("NULL") == true) {
            let segno = comando[i].testo, diverso = Self.differenze.contains(segno)
            guard diverso || Self.uguaglianze.contains(segno), inCondizione(i) || clausola(i) == "SELECT" else { continue }
            return "Un confronto con \(segno) NULL non è mai vero, nemmeno quando il dato \(diverso ? "c’è" : "manca"). "
                + "Per cercare i dati \(diverso ? "presenti scrivi IS NOT NULL" : "mancanti scrivi IS NULL")."
        }
        return nil
    }

    /// «citta IN ('Roma', NULL)»
    private func nullInElenco() -> String? {
        for i in comando.indices where comando[i].e("IN") && elemento(i + 1)?.tipo == .apre && elemento(i + 2)?.e("SELECT") != true {
            let livello = comando[i + 1].profondita + 1
            guard comando[(i + 2)...].prefix(while: { $0.profondita >= livello }).contains(where: { $0.e("NULL") && $0.profondita == livello })
            else { continue }
            return elemento(i - 1)?.e("NOT") == true ? "Con NULL nell’elenco NOT IN non trova mai righe: togli NULL."
                : "NULL in un elenco IN non trova i dati mancanti: togli NULL e aggiungi OR con IS NULL."
        }
        return nil
    }

    /// «NOT IN (SELECT …)»: basta un NULL nell'elenco per non trovare nulla.
    private func notInConNull() -> String? {
        for i in comando.indices.dropFirst() where comando[i].e("IN") && comando[i - 1].e("NOT") && elemento(i + 2)?.e("SELECT") == true {
            guard let nulli = righe(dellaQuery: i + 1, dove: "valore IS NULL"), nulli > 0 else { continue }
            return "La query fra parentesi restituisce anche un NULL, e così NOT IN non trova nessuna riga. "
                + "Escludilo con IS NOT NULL nella query interna, oppure usa NOT EXISTS."
        }
        return nil
    }

    // MARK: Condizioni

    /// «citta = 'Roma' OR 'Bari'», «citta IN ('Roma' OR 'Bari')»
    private func valoreDaSolo() -> String? {
        for i in comando.indices where (comando[i].e("OR") || comando[i].e("AND")) && letterale(i + 1) && finisceCondizione(i + 2) {
            guard inCondizione(i), !limiteDiBetween(i) else { continue }
            let parola = comando[i].maiuscolo, valore = comando[i + 1].testo
            if let aperta = aperte(prima: i).last, elemento(aperta - 1)?.e("IN") == true {
                return "Fra le parentesi di IN i valori si separano con la virgola: con \(parola) SQL ne calcola uno solo."
            }
            let inizio = "Dopo \(parola) \(valore) da solo non confronta nulla. "
            guard letterale(i - 1), let segno = elemento(i - 2), let colonna = colonna(finoA: i - 3) else {
                return inizio + "Ripeti la colonna e il confronto."
            }
            let primo = comando[i - 1].testo
            if Self.uguaglianze.contains(segno.testo) { return inizio + "Per cercare più valori scrivi \(colonna.testo) IN (\(primo), \(valore))." }
            if Self.differenze.contains(segno.testo) { return inizio + "Per escludere più valori scrivi \(colonna.testo) NOT IN (\(primo), \(valore))." }
            return inizio + "Ripeti la colonna: \(colonna.testo) \(segno.maiuscolo) \(primo) \(parola) \(colonna.testo) \(segno.maiuscolo) \(valore)."
        }
        return nil
    }

    /// «CASE email WHEN NULL», «CASE prezzo WHEN prezzo < 300», «CASE citta WHEN 'Roma' OR 'Milano'»: qui WHEN vuole un valore solo.
    private func caseConValore() -> String? {
        for i in comando.indices.dropFirst() where comando[i - 1].e("WHEN") {
            // «CASE TRUE WHEN prezzo < 300» confronta apposta con una condizione.
            guard let valore = valoreDiCase(i), let colonna = colonna(da: valore.lowerBound), colonna.fine == valore.upperBound - 1,
                  !["TRUE", "FALSE"].contains(colonna.testo.uppercased()), let then = comando.indices[i...].first(where: { comando[$0].e("THEN") }),
                  !comando[i..<then].contains(where: { $0.e("SELECT") }) else { continue }
            let nome = colonna.testo, negato = comando[i].e("NOT")
            func senzaValore(_ condizione: String) -> String { "Togli \(nome) dopo CASE" + (condizione.count > 60 ? "." : ": CASE WHEN \(condizione).") }
            if then == (negato ? i + 2 : i + 1), comando[then - 1].e("NULL") {
                return "WHEN \(negato ? "NOT " : "")NULL non è mai vero, nemmeno quando il dato \(negato ? "c’è" : "manca"). "
                    + senzaValore("\(nome) IS \(negato ? "NOT " : "")NULL")
            }
            let inizio = "Con CASE \(nome) ogni WHEN cerca un valore solo, "
            if (i..<then).contains(where: eConfronto) {
                return inizio + "e una condizione vale soltanto 0 oppure 1. " + senzaValore(scritto(i..<then))
            }
            if then > i + 2, letterale(i), letterale(i + 2), comando[i + 1].e("OR") || comando[i + 1].e("AND") {
                return inizio + "e \(scritto(i..<i + 3)) vale soltanto 0 oppure 1. " + unWhenPerValore(i, i + 2)
            }
        }
        return nil
    }

    /// «WHERE email», «ON c.id», «WHERE 'Roma'»
    private func colonnaDaSola() -> String? {
        for i in comando.indices where cominciaCondizione(i) {
            if comando[i].tipo == .testo, comando[i - 1].e("WHERE"), finisceCondizione(i + 1) {
                return "Dopo WHERE \(comando[i].testo) da solo non confronta nulla. Scrivi anche la colonna e il segno =."
            }
            guard let colonna = colonna(da: i), finisceCondizione(colonna.fine + 1), esiste(colonna: colonna.testo) else { continue }
            let inizio = "La colonna \(colonna.testo) da sola non confronta nulla. "
            if clausola(i) == "ON" { return inizio + "Dopo ON va l’uguaglianza fra le due colonne che collegano le tabelle." }
            // «WHERE scorte» cerca i numeri diversi da zero: con una colonna di testi non trova quasi mai nulla.
            guard contieneTesti(colonna.testo, letta: i) else { continue }
            return inizio + (comando[i - 1].e("NOT") ? "Per cercare i dati mancanti scrivi \(colonna.testo) IS NULL."
                : "Per cercare i dati presenti scrivi \(colonna.testo) IS NOT NULL.")
        }
        return nil
    }

    /// «100 < prezzo < 200»
    private func confrontiDiSeguito() -> String? {
        let segni = Self.ordini.union(Self.uguaglianze)
        for i in comando.indices where comando[i].tipo == .operatore && segni.contains(comando[i].testo) {
            guard let fine = letterale(i + 1) ? i + 1 : colonna(da: i + 1)?.fine, let secondo = elemento(fine + 1),
                  segni.contains(secondo.testo), clausola(i) != "SET" || parteDiCase(i) != nil else { continue }
            let intervallo = Self.ordini.contains(comando[i].testo) && Self.ordini.contains(secondo.testo)
            return "In due confronti di seguito il secondo usa il risultato del primo, non la colonna. "
                + "Scrivi due condizioni unite da AND" + (intervallo ? ", oppure usa BETWEEN." : ".")
        }
        return nil
    }

    /// «citta = 'Roma' AND citta = 'Bari'» non è mai vero, «citta <> 'Roma' OR citta <> 'Bari'» lo è quasi sempre.
    private func maiVeroOSempre() -> String? {
        for i in comando.indices where comando[i].e("AND") || comando[i].e("OR") {
            let insieme = comando[i].e("AND"), segni = insieme ? Self.uguaglianze : Self.differenze
            guard letterale(i - 1), let segno = elemento(i - 2), segni.contains(segno.testo), let prima = colonna(finoA: i - 3),
                  let dopo = colonna(da: i + 1), let altro = elemento(dopo.fine + 1), segni.contains(altro.testo), letterale(dopo.fine + 2),
                  uguali(prima.testo, dopo.testo), comando[i - 1].testo != comando[dopo.fine + 2].testo,
                  finisceCondizione(dopo.fine + 3), cominciaCondizione(prima.inizio), elemento(prima.inizio - 1)?.e("NOT") != true else { continue }
            let elenco = "(\(comando[i - 1].testo), \(comando[dopo.fine + 2].testo))"
            return insieme
                ? "In una riga \(prima.testo) ha un valore solo: queste due condizioni non sono mai vere insieme. "
                    + "Per cercare tutti e due i valori usa OR, oppure \(prima.testo) IN \(elenco)."
                : "Ogni riga ha in \(prima.testo) un valore diverso da almeno uno dei due, quindi OR non esclude nulla. "
                    + "Per escluderli tutti e due usa AND, oppure \(prima.testo) NOT IN \(elenco)."
        }
        return nil
    }

    /// «citta = 'Roma' || citta = 'Bari'», «scorte > 0 & prezzo < 500»
    private func segniFraCondizioni() -> String? {
        for i in comando.indices where ["||", "|", "&"].contains(comando[i].testo) && inCondizione(i) {
            guard letterale(i - 1), eConfronto(i - 2), let dopo = colonna(da: i + 1), eConfronto(dopo.fine + 1) else { continue }
            return "Il segno \(comando[i].testo) non unisce due condizioni: scrivi \(comando[i].testo == "&" ? "AND" : "OR")."
        }
        return nil
    }

    private static let primoLimite = "Il primo limite di BETWEEN deve essere il più piccolo: "

    private func limitiInvertiti() -> String? {
        for i in comando.indices where comando[i].e("BETWEEN") && letterale(i + 1) && elemento(i + 2)?.e("AND") == true && letterale(i + 3) {
            let da = comando[i + 1], a = comando[i + 3]
            // In «BETWEEN 60 AND 2 * 60» il secondo limite non è 2.
            guard finisceCondizione(i + 4) || elemento(i + 4)?.tipo == .virgola, let fine = confrontato(con: i + 1) else { continue }
            let testi = [da, a].compactMap(\.valoreTesto), numeri = [da, a].compactMap { Double($0.valoreTesto ?? $0.testo) }
            // «BETWEEN '10/02/2026' AND '01/03/2026'» ha già il consiglio sulla forma delle date.
            guard !testi.contains(where: { Self.data($0) ?? $0 != $0 }) else { continue }
            func dopo(_ a: String, _ b: String) -> Bool { a != b && !Array(a.utf8).lexicographicallyPrecedes(Array(b.utf8)) }
            let invertiti: Bool
            if numeri.count == 2, !testi.isEmpty {
                // Con una colonna di numeri SQLite legge '90' come 90. Fra testi invece '5' viene dopo '10'.
                let colonna = colonna(finoA: fine), numerica = colonna.map { self.colonna($0.testo, letta: i, ha: ["INT", "REAL", "NUM", "DEC", "FLOA", "DOUB"]) } ?? false
                let funzione = elemento(fine)?.tipo == .chiude ? apertura(di: fine).flatMap { elemento($0 - 1)?.maiuscolo } : nil
                let testuale = colonna.map { contieneTesti($0.testo, letta: i) } ?? ["STRFTIME", "SUBSTR"].contains(funzione)
                guard numerica || testuale && testi.count == 2 else { continue }
                if testuale, testi.allSatisfy({ $0.allSatisfy(\.isNumber) }) {
                    let cifre = testi.map(\.count).max()!, pari = testi.map { "'" + String(repeating: "0", count: cifre - $0.count) + $0 + "'" }
                    if numeri[0] < numeri[1], dopo(testi[0], testi[1]) {
                        return "Fra testi si confronta un carattere per volta, quindi \(da.testo) viene dopo \(a.testo). "
                            + "Scrivili con lo stesso numero di cifre: BETWEEN \(pari[0]) AND \(pari[1])."
                    }
                    if numeri[0] > numeri[1] { return Self.primoLimite + "BETWEEN \(pari[1]) AND \(pari[0])." }
                }
                invertiti = numeri[0] > numeri[1]
            } else if numeri.count == 2 {
                invertiti = numeri[0] > numeri[1]
            } else {
                guard testi.count == 2 else { continue }
                invertiti = dopo(testi[0], testi[1])
            }
            guard invertiti else { continue }
            return Self.primoLimite + "BETWEEN \(a.testo) AND \(da.testo)."
        }
        return nil
    }

    // MARK: Testi

    /// «nome + ' ' + citta», «chiusura - apertura», «SUM(nome)»: SQL calcola con i numeri, e una data è un testo.
    private func calcoliConTesti() -> String? {
        for i in comando.indices.dropFirst() {
            if ["SUM", "AVG"].contains(comando[i - 1].maiuscolo), comando[i].tipo == .apre, let colonna = colonna(da: i + 1),
               elemento(colonna.fine + 1)?.tipo == .chiude, contieneTesti(colonna.testo, letta: i) {
                return "\(comando[i - 1].maiuscolo) calcola con i numeri, mentre \(colonna.testo) contiene testi."
            }
            guard ["+", "-", "|"].contains(comando[i].testo), comando[i].testo != "|" || !inCondizione(i) else { continue }
            let segno = comando[i].testo, prima = colonna(finoA: i - 1)?.testo, dopo = colonna(da: i + 1)?.testo
            let testi = [i - 1, i + 1].compactMap { elemento($0)?.valoreTesto }, colonne = [prima, dopo].compactMap { $0 }.filter { contieneTesti($0, letta: i) }
            /// Una colonna di date oppure una data fra apici.
            func data(_ colonna: String?, _ j: Int) -> String? {
                if let colonna { return colonne.contains(colonna) && contieneDate(colonna, i) ? colonna : nil }
                return elemento(j)?.valoreTesto.flatMap { Self.eData($0) ? "'\($0)'" : nil }
            }
            let inizio = data(prima, i - 1), numero = elemento(i + 1)?.tipo == .numero
            if segno == "-", let inizio, let fine = data(dopo, i + 1) {
                return "Una data è un testo: il segno - non conta i giorni. Scrivi julianday(\(inizio)) - julianday(\(fine))."
            }
            // «data + 7», «'2026-03-10' - 7», «nome + 7»
            if segno != "|", numero, let inizio {
                return "Il segno \(segno) non sposta una data, che è un testo: scrivi date(\(inizio), '\(segno)\(comando[i + 1].testo) days')."
            }
            if numero && segno != "|" && !colonne.isEmpty || segno == "-" && colonne.count == 2 {
                return "Il segno \(segno) calcola con i numeri, mentre \(colonne.inParole) \(colonne.count == 1 ? "contiene" : "contengono") testi."
            }
            if segno != "-", testi.contains(where: { Double($0) == nil }) || colonne.count == 2 { return "Per unire due testi scrivi ||, non \(segno)." }
        }
        return nil
    }

    private static func eData(_ testo: String) -> Bool { testo.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil }

    /// Vero se la colonna letta nella posizione `i` contiene soltanto date, o è stata creata come DATE.
    private func contieneDate(_ colonna: String, _ i: Int) -> Bool {
        let valori = valori(di: colonna, letta: i)
        return valori.isEmpty ? self.colonna(colonna, letta: i, ha: ["DATE"]) : valori.allSatisfy(Self.eData)
    }

    /// «SELECT 'nome' FROM clienti», «ORDER BY 'prezzo'», «SUM('prezzo')», «WHERE 'citta' = 'Roma'»
    private func colonnaFraApici() -> String? {
        let letture = letture
        let trovato = comando.indices.first { i in
            guard let testo = comando[i].valoreTesto, esiste(colonna: testo) else { return false }
            let sola = letture.contains { lettura in
                // Nelle query unite un testo fisso distingue da dove viene ogni riga.
                [lettura.unita ? nil : lettura.selezione, lettura.parti["GROUP"], lettura.parti["ORDER"]].contains { parte in
                    voci(parte, lettura.livello).contains { voce in
                        voce.lowerBound == i && (voce.count == 1 || voce.count == 2 && ["ASC", "DESC"].contains(comando[i + 1].maiuscolo))
                    }
                }
            }
            let primo = elemento(i - 1)?.e("DISTINCT") == true ? i - 1 : i
            let argomento = elemento(primo - 1)?.tipo == .apre && ErroreDiScrittura.funzioni.contains(elemento(primo - 2)?.maiuscolo ?? "")
                && !["STRFTIME", "JULIANDAY"].contains(elemento(primo - 2)?.maiuscolo)
            let confronto = cominciaCondizione(i) && (eConfronto(i + 1) || elemento(i + 1)?.e("NOT") == true) && colonna(da: i + 2) == nil
            return sola || argomento || confronto
        }
        return trovato.map { "\(comando[$0].testo) fra apici è un testo, uguale in ogni riga. Per leggere la colonna togli gli apici." }
    }

    /// «LIKE 'A*'», «LIKE NOT 'A%'», e «LIKE 'Rom'» o «LIKE '--a'» quando non trova nulla.
    private func modelloDiLike() -> String? {
        for i in comando.indices where comando[i].e("LIKE") {
            if elemento(i + 1)?.e("NOT") == true { return "NOT va prima di LIKE: scrivi NOT LIKE." }
            guard let modello = elemento(i + 1)?.valoreTesto, !modello.contains("%") else { continue }
            if modello.contains("*") {
                return "Con LIKE il segno per «qualunque testo» è %, non *: LIKE \(testoSQL(modello.replacingOccurrences(of: "*", with: "%")))."
            }
            guard esito.tabella?.righeTotali == 0, let primo = modello.first else { continue }
            if let segno = modello.contains("?") ? "?" : "-.".contains(primo) ? primo : nil {
                return "Con LIKE un carattere qualunque si indica con il trattino basso _, non con \(segno)."
            }
            if !modello.contains("_") {
                return "Senza % LIKE cerca il testo intero. Per trovare chi contiene \(modello) scrivi LIKE \(testoSQL("%\(modello)%"))."
            }
        }
        return nil
    }

    /// «nome = 'A%'»
    private func percentualeSenzaLike() -> String? {
        for i in comando.indices where Self.uguaglianze.union(Self.differenze).contains(comando[i].testo) {
            guard let testo = elemento(i + 1)?.valoreTesto, testo.hasPrefix("%") || testo.hasSuffix("%"), inCondizione(i) else { continue }
            let like = Self.differenze.contains(comando[i].testo) ? "NOT LIKE" : "LIKE"
            return "Il segno % vale «qualunque testo» soltanto con LIKE: scrivi \(like) \(comando[i + 1].testo)."
        }
        return nil
    }

    /// «IN ('Roma, Bari')»
    private func elencoInUnTesto() -> String? {
        for i in comando.indices where comando[i].e("IN") && elemento(i + 1)?.tipo == .apre && elemento(i + 3)?.tipo == .chiude {
            guard let testo = elemento(i + 2)?.valoreTesto, testo.contains(",") else { continue }
            let valori = testo.split(separator: ",").map { testoSQL($0.trimmingCharacters(in: CharacterSet(charactersIn: " '\""))) }
            return "Fra le parentesi c’è un testo solo. Ogni valore va fra i suoi apici: IN (\(valori.prefix(6).joined(separator: ", ")))."
        }
        return nil
    }

    /// «citta = 'roma'» senza risultati: la colonna contiene altri testi.
    private func testoAssente() -> String? {
        guard esito.tabella.map({ $0.righeTotali == 0 }) ?? (esito.righeModificate == 0) else { return nil }
        let assenti = comando.indices.compactMap { i -> (cercato: String, colonna: String, valori: [String])? in
            guard let cercato = comando[i].valoreTesto, cercato.contains(where: \.isLetter), parteDiCase(i) == nil,
                  let colonna = colonna(confrontataCon: i) else { return nil }
            let valori = valori(di: colonna, letta: i)
            return valori.isEmpty || valori.contains(cercato) ? nil : (cercato, colonna, valori)
        }
        func essenziale(_ testo: String) -> String { testo.lowercased().filter { !$0.isWhitespace } }
        for (cercato, colonna, valori) in assenti {
            guard let simile = valori.first(where: { essenziale($0) == essenziale(cercato) }) else { continue }
            return "In \(colonna) c’è \(testoSQL(simile)), non \(testoSQL(cercato)): "
                + (simile.lowercased() == cercato.lowercased() ? "= distingue le maiuscole dalle minuscole." : "anche gli spazi contano.")
        }
        for (cercato, colonna, valori) in assenti {
            guard let simile = SpiegatoreErrori.piuSimile(cercato, valori) else { continue }
            return "In \(colonna) non c’è \(testoSQL(cercato)). Forse cercavi \(testoSQL(simile))."
        }
        return assenti.first { $0.valori.count < 9 }.map {
            "In \($0.colonna) non c’è \(testoSQL($0.cercato)). I valori presenti sono \($0.valori.map(testoSQL).joined(separator: ", "))."
        }
    }

    /// La colonna uguagliata al valore nella posizione `i`, con = o in un elenco IN. Nessuna se da una parte o
    /// dall'altra c'è un calcolo: in «nome || citta = 'AdaRoma'» il testo cercato non sta in una colonna.
    private func colonna(confrontataCon i: Int) -> String? {
        var fine: Int?
        if let segno = elemento(i - 1), Self.uguaglianze.contains(segno.testo), finisceCondizione(i + 1) { fine = i - 2 }
        if let aperta = aperte(prima: i).last, elemento(aperta - 1)?.e("IN") == true, [.apre, .virgola].contains(elemento(i - 1)?.tipo),
           [.virgola, .chiude].contains(elemento(i + 1)?.tipo) { fine = aperta - 2 }
        guard let fine, let colonna = colonna(finoA: fine), cominciaCondizione(colonna.inizio) else { return nil }
        return colonna.testo
    }

    /// I testi contenuti in una colonna; nessuno se una tabella è troppo grande per guardarla tutta.
    private func valori(di colonna: String, letta i: Int) -> [String] {
        let nome = nome(colonna), righe = 1_000
        var testi: Set<String> = []
        for tabella in tabelle(di: colonna, letta: i) {
            guard let lette = try? archivio.leggi("SELECT \(nomeSQL(nome)) FROM \(nomeSQL(tabella)) LIMIT \(righe + 1)").righe, lette.count <= righe
            else { return [] }
            for case .testo(let testo)? in lette.map(\.first) { testi.insert(testo) }
        }
        return testi.sorted()
    }

    /// Le tabelle da cui può venire la colonna letta nella posizione `i`: «c.nome» soltanto da quella chiamata c.
    /// Nessuna se viene da una CTE, da una query fra parentesi o da una vista, che possono averne cambiato i valori.
    private func tabelle(di colonna: String, letta i: Int) -> [String] {
        let nome = nome(colonna)
        let origine = colonna.contains(".") ? colonna.prefix { $0 != "." }.trimmingCharacters(in: CharacterSet(charactersIn: "\"`[]")) : nil
        func conLaColonna(_ tabelle: [String]) -> [String] { tabelle.filter { archivio.tipo(nome, in: $0) != nil } }
        // Una query interna può usare anche le tabelle di quelle che la contengono.
        for lettura in letture.reversed() where lettura.tutta.contains(i) {
            let usate = fonti(lettura).filter { fonte in origine.map { uguali(fonte.chiamata, $0) } ?? true }
            let trovate = conLaColonna(usate.filter { !$0.temporanea }.compactMap(\.nome))
            if !trovate.isEmpty || usate.contains(where: \.temporanea) { return trovate }
        }
        // In UPDATE e DELETE la colonna viene dalla tabella che cambia.
        return analisi.verbo.modificaDati ? conLaColonna(esito.traccia.tabelleScritte.sorted()) : []
    }

    // MARK: Date e numeri

    /// «data = 2026-03-10», «data = 10/03/2026»
    private func dataSenzaApici() -> String? {
        for i in comando.indices.dropLast(4) where comando[i].tipo == .numero && (comando[i + 1].testo == "-" || comando[i + 1].testo == "/") {
            let parti = comando[i...(i + 4)], testo = parti.map(\.testo).joined()
            guard zip(parti, parti.dropFirst()).allSatisfy({ $0.intervallo.upperBound == $1.intervallo.lowerBound }),
                  let data = Self.data(testo) else { continue }
            return "Senza apici \(testo) è una \(comando[i + 1].testo == "/" ? "divisione" : "sottrazione"). "
                + "Una data si scrive fra apici singoli: '\(data)'."
        }
        return nil
    }

    /// «data = '10/03/2026'», «data = '10 marzo 2026'»
    private func dataInAltraForma() -> String? {
        for i in comando.indices {
            guard let testo = comando[i].valoreTesto, let data = Self.data(testo), data != testo, !dateRiscritte(finoA: confrontato(con: i)) else { continue }
            return "Nell’archivio le date cominciano con l’anno, e mese e giorno hanno due cifre: '\(data)', non '\(testo)'."
        }
        return nil
    }

    /// «strftime('%d/%m/%Y', data) = '10/03/2026'», «giorno || '/' || SUBSTR(…) = '10/03/2026'»: qui la data in altra forma è giusta.
    private func dateRiscritte(finoA i: Int?) -> Bool {
        guard let i, elemento(i)?.tipo == .chiude, let aperta = apertura(di: i) else { return false }
        if elemento(aperta - 2)?.testo == "||" || comando[aperta..<i].contains(where: { $0.testo == "||" }) { return true }
        switch elemento(aperta - 1)?.maiuscolo {
        case "STRFTIME": return elemento(aperta + 1)?.valoreTesto?.hasPrefix("%Y") != true
        case "REPLACE", "SUBSTR", "SUBSTRING", "PRINTF", "FORMAT", "CONCAT", "CONCAT_WS": return true
        default: return false
        }
    }

    /// La data scritta come nell'archivio: 10/03/2026 e 2026-3-10 diventano 2026-03-10.
    private static func data(_ testo: String) -> String? {
        let anno, mese, giorno: Int
        if let m = testo.wholeMatch(of: #/(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})/#) {
            (anno, mese, giorno) = (Int(m.1)!, Int(m.2)!, Int(m.3)!)
        } else if let m = testo.wholeMatch(of: #/(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})/#) {
            (anno, mese, giorno) = (Int(m.3)!, Int(m.2)!, Int(m.1)!)
        } else if let m = testo.wholeMatch(of: #/(\d{1,2}) (\p{L}+) (\d{4})/#), let numero = AltriDatabase.mese(String(m.2)) {
            (anno, mese, giorno) = (Int(m.3)!, numero, Int(m.1)!)
        } else { return nil }
        guard (1...12).contains(mese), (1...31).contains(giorno) else { return nil }
        return String(format: "%04d-%02d-%02d", anno, mese, giorno)
    }

    /// «prezzo > 1.500»
    private func migliaia() -> String? {
        for i in comando.indices.dropFirst() where comando[i].tipo == .numero && comando[i].testo.wholeMatch(of: #/[1-9]\d{0,2}\.\d{3}/#) != nil {
            let calcoli: Set<String> = ["+", "-", "*", "/", "%"]
            guard !calcoli.contains(comando[i - 1].testo), !calcoli.contains(elemento(i + 1)?.testo ?? ""), comando[i].profondita == 0 || inCondizione(i)
                    || elemento(i - 1)?.tipo == .virgola || elemento(i - 1)?.tipo == .apre else { continue }
            let testo = comando[i].testo
            return "Per SQL il punto di \(testo) separa i decimali, non le migliaia. "
                + "Per scrivere le migliaia togli il punto: \(testo.replacingOccurrences(of: ".", with: ""))."
        }
        return nil
    }

    /// «SELECT prezzo * 1,1»: la virgola divide il calcolo in due colonne.
    private func decimaliConVirgola() -> String? {
        for lettura in letture {
            // Fra parentesi la virgola separa gli argomenti, come in ROUND(prezzo / 100,2).
            let virgole = lettura.selezione.filter { comando[$0].tipo == .virgola && comando[$0].profondita == lettura.livello }
            for i in virgole where ["+", "-", "*", "/"].contains(elemento(i - 2)?.testo) {
                guard let numero = conDecimali(i) else { continue }
                return "Per SQL \(comando[i - 1].testo),\(comando[i + 1].testo) sono due valori separati. I decimali si scrivono con il punto: \(numero)."
            }
        }
        return nil
    }

    /// «prezzo / 100»: fra due interi SQLite scarta i decimali.
    private func divisioneIntera() -> String? {
        // I secondi di strftime si dividono apposta per avere giorni interi.
        let volute: Set<String> = ["CAST", "STRFTIME", "UNIXEPOCH"]
        for voce in letture.flatMap({ voci($0.selezione, $0.livello) }) where !voce.contains(where: { volute.contains(comando[$0].maiuscolo) }) {
            for i in voce where comando[i].testo == "/" {
                guard let divisore = elemento(i + 1) else { continue }
                if divisore.testo == "0" { return "Una divisione per zero dà NULL." }
                // «minuti / 60, minuti % 60» divide apposta in ore e minuti.
                let resto = comando.indices.contains { comando[$0].testo == "%" && elemento($0 + 1)?.testo == divisore.testo }
                // Una CTE può avere già i decimali e ROUND dà sempre un numero con la virgola: decide una prova. Se con questi dati
                // non cambia nulla, contano i tipi delle colonne.
                guard !resto, scartaDecimali(i) || fraInteri(i) else { continue }
                return "Fra due numeri interi la divisione scarta i decimali. Per tenerli " + conIDecimali(i)
            }
        }
        return nil
    }

    /// Vero se la divisione nella posizione `i`, fatta con i decimali, cambia il risultato.
    private func scartaDecimali(_ i: Int) -> Bool {
        guard analisi.verbo == .select, let tabella = esito.tabella, !tabella.troncata else { return false }
        let testo = esito.testo, segno = comando[i].intervallo
        let rifatta = prova("\(testo[..<segno.lowerBound])* 1.0 /\(testo[segno.upperBound...])")
        return rifatta.map { !Confronto.stessaSequenza($0.righe, tabella.righe) } ?? false
    }

    /// Che cosa scrivere perché la divisione nella posizione `i` conservi i decimali.
    private func conIDecimali(_ i: Int) -> String {
        if Int(comando[i + 1].testo) != nil { return "dividi per \(comando[i + 1].testo).0." }
        // «100 * COUNT(reso) / COUNT(*)»: basta 100.0. In «100 * (COUNT(reso) / COUNT(*))» sarebbe tardi: la divisione è già fatta.
        var fattore = fattore(finoA: i - 1)
        while let parte = fattore {
            if parte.count == 1, Int(comando[parte.lowerBound].testo) != nil {
                return "scrivi \(comando[parte.lowerBound].testo).0 al posto di \(comando[parte.lowerBound].testo)."
            }
            fattore = elemento(parte.lowerBound - 1)?.testo == "*" ? self.fattore(finoA: parte.lowerBound - 2) : nil
        }
        let generica = "moltiplica prima per 1.0"
        guard let dividendo = self.fattore(finoA: i - 1), let divisore = self.fattore(da: i + 1) else { return generica + "." }
        let esempio = "\(scritto(dividendo)) * 1.0 / \(scritto(divisore))"
        return generica + (esempio.count > 70 ? "." : ": \(esempio).")
    }

    /// Il numero, la colonna, la funzione o la parentesi che comincia nella posizione `i`, con FILTER e OVER.
    private func fattore(da i: Int) -> Range<Int>? {
        if letterale(i) { return i..<(i + 1) }
        if let colonna = colonna(da: i) { return i..<(colonna.fine + 1) }
        let aperta = elemento(i)?.tipo == .apre ? i : i + 1
        guard elemento(aperta)?.tipo == .apre, var fine = chiusura(di: aperta) else { return nil }
        while let seguito = fineSeguito(fine + 1) { fine = seguito }
        return i..<(fine + 1)
    }

    /// Dove finisce «FILTER (WHERE …)», «OVER (…)» oppure «OVER finestra», se comincia nella posizione `i`.
    private func fineSeguito(_ i: Int) -> Int? {
        guard let parola = elemento(i), parola.e("FILTER") || parola.e("OVER") else { return nil }
        return elemento(i + 1)?.tipo == .apre ? chiusura(di: i + 1) : elemento(i + 1) == nil ? nil : i + 1
    }

    /// Lo stesso, per ciò che finisce nella posizione `i`.
    private func fattore(finoA i: Int) -> Range<Int>? {
        if letterale(i) { return i..<(i + 1) }
        let aperta = elemento(i)?.tipo == .chiude ? apertura(di: i) : nil, introduce = (aperta ?? i) - 1
        if fineSeguito(introduce) == i { return fattore(finoA: introduce - 1).map { $0.lowerBound..<(i + 1) } }
        if let colonna = colonna(finoA: i) { return colonna.inizio..<(i + 1) }
        return aperta.map { (elemento(introduce)?.eNome == true ? introduce : $0)..<(i + 1) }
    }

    /// Vero se la divisione nella posizione `i` è senza dubbio fra numeri interi, compresi quelli che moltiplicano il dividendo.
    private func fraInteri(_ i: Int) -> Bool {
        guard let divisore = fattore(da: i + 1), soloInteri(divisore), var dividendo = fattore(finoA: i - 1) else { return false }
        while ["*", "/", "%"].contains(elemento(dividendo.lowerBound - 1)?.testo) {
            guard let altro = fattore(finoA: dividendo.lowerBound - 2) else { return false }
            dividendo = altro.lowerBound..<dividendo.upperBound
        }
        return soloInteri(dividendo)
    }

    /// Vero per un calcolo fatto soltanto con numeri interi, conteggi e colonne INTEGER.
    private func soloInteri(_ parte: Range<Int>) -> Bool {
        var i = parte.lowerBound
        while i < parte.upperBound {
            if let colonna = colonna(da: i) {
                guard self.colonna(colonna.testo, letta: i, ha: ["INT"]) else { return false }
                i = colonna.fine + 1
                continue
            }
            let funzione = elemento(i + 1)?.tipo == .apre
            // COUNT dà un numero intero qualunque cosa conti.
            if let fine = fineSeguito(i) ?? (funzione && comando[i].maiuscolo == "COUNT" ? chiusura(di: i + 1) : nil) { i = fine + 1; continue }
            switch comando[i].tipo {
            case .numero where Int(comando[i].testo) != nil, .operatore, .apre, .chiude: break
            case .nome where funzione && ["SUM", "MIN", "MAX", "ABS"].contains(comando[i].maiuscolo): break
            default: return false
            }
            i += 1
        }
        return true
    }

    // MARK: Colonne, gruppi e tabelle

    /// «UPDATE … SET nome = 'Zoe' AND citta = 'Bari'», «ORDER BY citta AND nome»
    private func andFraColonne() -> String? {
        for i in comando.indices where comando[i].e("AND") && !limiteDiBetween(i) && !inCondizione(i) && parteDiCase(i) == nil {
            switch clausola(i) {
            case "SET":
                let query = query(attornoA: i)
                guard let set = parole(query).last(where: { $0.testo == "SET" && $0.posizione < i })?.posizione else { continue }
                let ultima = (set..<i).last { ($0 == set || comando[$0].tipo == .virgola) && comando[$0].profondita == comando[set].profondita }!
                return "In SET le colonne si separano con la virgola, non con AND: "
                    + "\(comando[ultima + 1].testo) ha ricevuto il risultato di una condizione, non il valore."
            case "SELECT", "GROUP", "ORDER":
                // «scorte > 0 AND prezzo < 500» è una condizione voluta.
                let voce = letture.flatMap { lettura in
                    [lettura.selezione, lettura.parti["GROUP"], lettura.parti["ORDER"]].flatMap { voci($0, lettura.livello) }
                }.last { $0.contains(i) }
                guard let voce, !voce.contains(where: eConfronto) else { continue }
                return "Più colonne si separano con la virgola: con AND SQL calcola una condizione sola."
            default: continue
            }
        }
        return nil
    }

    /// Le colonne e le regole scritte fra le parentesi di CREATE TABLE.
    private var definizioni: [Range<Int>] {
        guard analisi.verbo == .create, let tabella = comando.firstIndex(where: { $0.e("TABLE") }),
              let aperta = comando[tabella...].firstIndex(where: { $0.tipo == .apre }) else { return [] }
        return voci(aperta + 1..<(chiusura(di: aperta) ?? comando.count), comando[aperta].profondita + 1)
    }

    /// «CREATE TABLE sedi (id, INTEGER)», «CREATE TABLE sedi (INTEGER id)»
    private func tipoComeNome() -> String? {
        let tipi: Set<String> = ["INTEGER", "INT", "TEXT", "REAL", "NUMERIC", "VARCHAR"]
        let tipo = definizioni.first {
            // In «text TEXT» il primo è davvero un nome.
            tipi.contains(comando[$0.lowerBound].maiuscolo) && !($0.count > 1 && tipi.contains(comando[$0.lowerBound + 1].maiuscolo))
        }
        return tipo.map { "Qui \(comando[$0.lowerBound].testo) è diventato il nome di una colonna. Prima va il nome e poi il tipo, senza virgola: id INTEGER." }
    }

    /// «id INTEGR PRIMARY KEY», «nome TESTO», «nome TEXT NON NULL»: SQLite accetta come tipo qualunque parola.
    private func tipoSconosciuto() -> String? {
        for voce in definizioni where comando[voce.lowerBound].eNome {
            let parole = voce.dropFirst().prefix { comando[$0].tipo == .nome }
            if let ultima = parole.last, comando[ultima].maiuscolo == "NON", elemento(ultima + 1)?.e("NULL") == true {
                return "SQLite ha letto \(comando[ultima].testo) come parte del tipo, e \(comando[voce.lowerBound].testo) accetta anche i dati mancanti. Scrivi NOT NULL."
            }
            guard let primo = parole.first, !ErroreDiScrittura.tipi.contains(comando[primo].maiuscolo) else { continue }
            let italiani = ["INTERO": "INTEGER", "TESTO": "TEXT", "REALE": "REAL"], tipo = comando[primo].testo
            guard let voluto = italiani[tipo.uppercased()] ?? ErroreDiScrittura.piuSimile(tipo, ["INTEGER", "TEXT", "REAL", "NUMERIC"]) else { continue }
            return "SQLite accetta come tipo qualunque parola, ma \(tipo) non è un tipo che conosce: scrivi \(voluto)."
        }
        return nil
    }

    /// «CREATE TABLE sedi (id INT AUTO_INCREMENT PRIMARY KEY)»: per SQLite è il nome di un tipo, e id resta senza valore.
    private func numerazioneAutomatica() -> String? {
        guard analisi.verbo == .create, comando.contains(where: { $0.e("TABLE") }),
              let i = comando.indices.first(where: { comando[$0].profondita == 1 && AltriDatabase.numerazione.contains(comando[$0].maiuscolo) })
        else { return nil }
        let tipo = elemento(i - 1)?.eNome == true
        guard tipo || elemento(i - 1)?.tipo == .virgola && [.virgola, .chiude].contains(elemento(i + 1)?.tipo) else { return nil }
        return (tipo ? "SQLite non conosce \(comando[i].testo) e lo legge come parte del tipo. " : "Qui \(comando[i].testo) è diventato il nome di una colonna. ")
            + "Per numerare le righe basta scrivere id INTEGER PRIMARY KEY."
    }

    /// «SET prezzo =+ 10»
    private func assegnazioneConSegno() -> String? {
        for i in comando.indices where comando[i].testo == "=" && ["+", "-"].contains(elemento(i + 1)?.testo) && elemento(i + 2)?.tipo == .numero {
            guard comando[i].intervallo.upperBound == comando[i + 1].intervallo.lowerBound, clausola(i) == "SET", parteDiCase(i) == nil,
                  let colonna = elemento(i - 1) else { continue }
            let segno = comando[i + 1].testo, numero = comando[i + 2].testo
            return "Così \(colonna.testo) diventa \(segno == "-" ? segno : "")\(numero). Per \(segno == "-" ? "diminuire" : "aumentare") il valore di prima "
                + "scrivi \(colonna.testo) = \(colonna.testo) \(segno) \(numero)."
        }
        return nil
    }

    /// «SELECT nome citta FROM clienti», «FROM clienti ordini»: il secondo nome diventa un altro nome del primo.
    private func virgolaMancante() -> String? {
        // Anche una CTE ha colonne: sono quelle a cui dà un nome con AS.
        let nomiDati = Set(comando.indices.dropFirst().filter { comando[$0].eNome && comando[$0 - 1].e("AS") }.map { comando[$0].nomePulito.lowercased() })
        let letture = letture
        for (n, lettura) in letture.enumerated() {
            let conCTE = fonti(lettura).contains(where: \.temporanea)
            for (m, voce) in voci(lettura.selezione, lettura.livello).enumerated() where voce.count > 1 {
                let ultimo = comando[voce.upperBound - 1], prima = comando[voce.upperBound - 2]
                // In «SUM(minuti) minuti» il titolo è voluto: è il nome della colonna del calcolo.
                guard prima.eNome || [.chiude, .numero, .testo].contains(prima.tipo), !comando[voce.dropLast()].contains(where: { uguali($0.nomePulito, ultimo.nomePulito) }),
                      esiste(colonna: ultimo.testo) || conCTE && nomiDati.contains(ultimo.nomePulito.lowercased()) else { continue }
                // «l.id lettore_id» dà alla chiave il nome che ha nelle altre tabelle.
                if let sola = soloColonna(voce), nome(sola.testo) == "id", nome(ultimo.testo).hasSuffix("_id"),
                   !tabelle(di: sola.testo, letta: voce.lowerBound).contains(where: { archivio.tipo(nome(ultimo.testo), in: $0) != nil }) { continue }
                // In una UNION ripete il titolo della prima query.
                if lettura.unita, letture[..<n].contains(where: { altra in
                    let voci = altra.unita && altra.livello == lettura.livello ? self.voci(altra.selezione, altra.livello) : []
                    return m < voci.count && uguali(comando[voci[m].upperBound - 1].nomePulito, ultimo.nomePulito)
                }) { continue }
                return "Senza una virgola davanti, \(ultimo.testo) dà soltanto un titolo alla colonna precedente. "
                    + "Per leggere anche la colonna \(ultimo.testo) aggiungi la virgola."
            }
            for fonte in fonti(lettura) where !fonte.conAs {
                guard let alias = fonte.alias, let nome = fonte.nome, !uguali(alias, nome), archivio.haTabella(alias) else { continue }
                return "Qui \(alias) è soltanto un altro nome di \(nome). Per leggere anche la tabella \(alias) serve JOIN."
            }
        }
        return nil
    }

    /// «SELECT DISTINCT(citta), nome»
    private func distinctFraParentesi() -> String? {
        for i in comando.indices where comando[i].e("DISTINCT") && elemento(i - 1)?.e("SELECT") == true && elemento(i + 1)?.tipo == .apre {
            guard let chiusa = chiusura(di: i + 1), elemento(chiusa + 1)?.tipo == .virgola else { continue }
            return "DISTINCT vale per tutta la riga, non soltanto per la colonna fra parentesi: toglie le righe uguali in ogni colonna."
        }
        return nil
    }

    /// «WHERE anno = (SELECT anno FROM libri)»: gli altri database darebbero un errore.
    private func soloLaPrimaRiga() -> String? {
        for i in comando.indices where comando[i].tipo == .operatore && eConfronto(i) && elemento(i + 2)?.e("SELECT") == true {
            guard righe(dellaQuery: i + 1) == 2 else { continue }
            let segno = comando[i].testo, assegna = clausola(i) == "SET" && parteDiCase(i) == nil
            return "La query fra parentesi restituisce più righe, ma \(assegna ? "SET" : segno) usa soltanto la prima. "
                + (assegna ? "Aggiungi una condizione alla query interna, oppure usa MAX, MIN o AVG." : confrontoConPiuRighe(segno))
        }
        return nil
    }

    private func confrontoConPiuRighe(_ segno: String) -> String {
        Self.uguaglianze.contains(segno) ? "Per confrontare con tutte scrivi IN." : Self.differenze.contains(segno) ? "Per escluderle tutte scrivi NOT IN."
            : "Per confrontare con un valore solo usa MAX, MIN o AVG."
    }

    /// «SELECT nome, COUNT(*) FROM clienti»
    private func senzaGruppi() -> String? {
        for lettura in letture where lettura.parti["GROUP"] == nil && lettura.parti["FROM"] != nil {
            let voci = voci(lettura.selezione, lettura.livello)
            guard let funzione = voci.first(where: { riassume($0, con: ["COUNT", "SUM", "AVG"]) }), !voci.contains(where: { riassume($0, con: ["MIN", "MAX"]) }),
                  let colonna = voci.lazy.compactMap(soloColonna).first?.testo, !fonti(lettura).contains(where: puoAvereUnaRiga) else { continue }
            let nome = funzione.first { ["COUNT", "SUM", "AVG"].contains(comando[$0].maiuscolo) }.map { comando[$0].maiuscolo } ?? "COUNT"
            return "Senza GROUP BY \(nome) riassume tutte le righe in una sola, e \(colonna) viene da una riga qualsiasi. "
                + "Per avere un risultato per ogni \(colonna) aggiungi GROUP BY \(colonna)."
        }
        return nil
    }

    /// «SELECT categoria, nome, COUNT(*) FROM prodotti GROUP BY categoria»
    private func fuoriDaiGruppi() -> String? {
        for lettura in letture {
            let gruppi = voci(lettura.parti["GROUP"], lettura.livello), voci = voci(lettura.selezione, lettura.livello)
            // «GROUP BY categoria AND nome» e «GROUP BY 'categoria'» hanno già il loro consiglio.
            guard !gruppi.isEmpty, !gruppi.contains(where: { $0.contains { comando[$0].e("AND") } || comando[$0.lowerBound].tipo == .testo }),
                  !voci.contains(where: { riassume($0, con: ["MIN", "MAX"]) }) else { continue }
            let nomi = Set(gruppi.compactMap { soloColonna($0).map { nome($0.testo) } })
            // Un gruppo per ogni identificativo contiene una riga sola di quella tabella.
            guard !nomi.contains(where: { $0 == "id" || $0.hasSuffix("_id") }) else { continue }
            let numeri = Set(gruppi.compactMap { $0.count == 1 ? Int(comando[$0.lowerBound].testo) : nil })
            for (n, voce) in voci.enumerated() where !numeri.contains(n + 1) {
                guard let colonna = soloColonna(voce), !nomi.contains(nome(colonna.testo)),
                      !(colonna.titolo.map { nomi.contains($0.lowercased()) } ?? false) else { continue }
                return "\(colonna.testo) non è in GROUP BY: in ogni gruppo il suo valore viene da una riga qualsiasi. "
                    + "Aggiungi \(colonna.testo) a GROUP BY, oppure togli la colonna da SELECT."
            }
        }
        return nil
    }

    /// Una tabella dopo FROM, JOIN o una virgola.
    private struct Fonte {
        /// Manca se al posto della tabella c'è una query fra parentesi.
        let nome: String?
        let alias: String?
        let conAs: Bool
        /// Una CTE, una query fra parentesi o una vista: le sue colonne sono il risultato di un'altra query.
        let temporanea: Bool
        /// Vero per una vista: esiste nell'archivio, quindi si può leggere per contarne le righe.
        let vista: Bool
        /// La parola che la introduce: FROM, JOIN, LEFT, CROSS, NATURAL oppure una virgola.
        let introdotta: String
        /// Gli elementi della sua condizione, dopo ON o USING.
        let legame: Range<Int>?
        /// Come la chiama il resto della query.
        var chiamata: String { alias ?? nome ?? "" }
    }

    private func fonti(_ lettura: Lettura) -> [Fonte] {
        guard let from = lettura.parti["FROM"] else { return [] }
        func qui(_ i: Int) -> Bool { comando[i].profondita == lettura.livello }
        let introducono = from.filter { qui($0) && (comando[$0].tipo == .virgola || comando[$0].e("JOIN")) }
        let cte = Set(analisi.nomiCTE.map { $0.lowercased() })
        return ([from.lowerBound - 1] + introducono).enumerated().compactMap { n, prima in
            let inizio = prima + 1, fine = n < introducono.count ? introducono[n] : from.upperBound
            guard inizio < fine else { return nil }
            let interna = comando[inizio].tipo == .apre
            var i = interna ? (chiusura(di: inizio) ?? inizio) + 1 : inizio + 1
            let conAs = i < fine && comando[i].e("AS")
            if conAs { i += 1 }
            let alias = i < fine && comando[i].eNome ? comando[i].nomePulito : nil
            let tipo = [prima - 1, prima - 2].compactMap { elemento($0)?.maiuscolo }.first { ["LEFT", "CROSS", "NATURAL", "RIGHT", "FULL"].contains($0) }
            let condizione = (i..<fine).first { qui($0) && (comando[$0].e("ON") || comando[$0].e("USING")) }
            // «LEFT» prima del JOIN seguente non fa parte della condizione.
            let coda = condizione.map { c in (c + 1..<fine).last { !["LEFT", "INNER", "CROSS", "OUTER", "NATURAL"].contains(comando[$0].maiuscolo) }.map { $0 + 1 } ?? fine }
            let nome = interna ? nil : comando[inizio].nomePulito, daCTE = cte.contains(nome?.lowercased() ?? ""), tabella = archivio.haTabella(nome ?? "")
            return Fonte(nome: nome, alias: alias, conAs: conAs, temporanea: interna || daCTE || !tabella, vista: !interna && !daCTE && !tabella,
                         introdotta: comando[prima].tipo == .virgola ? "," : comando[prima].e("JOIN") ? tipo ?? "JOIN" : "FROM",
                         legame: condizione.flatMap { c in coda.map { c + 1..<max(c + 1, $0) } })
        }
    }

    /// «FROM clienti JOIN ordini», «FROM clienti, ordini»: ogni riga si combina con tutte.
    private func senzaCollegamento() -> String? {
        for lettura in letture {
            let fonti = fonti(lettura)
            guard fonti.count > 1, !fonti.contains(where: puoAvereUnaRiga) else { continue }
            // Una condizione che nomina colonne di due tabelle le collega, anche in WHERE o dentro una funzione. Quella della query
            // esterna, che qui vale -1, ha una riga per volta: due tabelle collegate con lei non si moltiplicano.
            var gruppi = fonti.indices.map { Set([$0]) }
            for condizione in fonti.compactMap(\.legame).flatMap({ condizioni($0, lettura.livello) }) + condizioni(lettura.parti["WHERE"], lettura.livello) {
                let citate = fonti.indices.filter { nomina(condizione, fonti[$0]) } + (nominaAltro(condizione, fonti) ? [-1] : [])
                let unito = gruppi.filter { !$0.isDisjoint(with: citate) }.reduce(Set(citate)) { $0.union($1) }
                gruppi = gruppi.filter { $0.isDisjoint(with: unito) } + (unito.isEmpty ? [] : [unito])
            }
            // La prima senza ON che nessuna condizione unisce a quelle scritte prima.
            let sole = fonti.indices.dropFirst().filter { n in
                fonti[n].legame == nil && !["CROSS", "NATURAL"].contains(fonti[n].introdotta) && gruppi.contains { $0.min() == n }
            }
            // Una tabella con una riga sola non moltiplica nulla.
            guard let sola = sole.first.map({ fonti[$0] }), let nome = sola.nome, let prima = fonti[0].nome, piuRighe(nome) else { continue }
            let coppia = uguali(prima, nome) ? "\(fonti[0].chiamata) e \(sola.chiamata)" : "\(prima) e \(nome)"
            return (sola.introdotta == "," ? "Fra \(coppia) manca il collegamento" : "Dopo JOIN \(nome) manca ON")
                + ": ogni riga si è abbinata a tutte le righe di \(nome). "
                + (sola.introdotta == "," ? "Usa JOIN, poi ON con le colonne uguali nelle due tabelle." : "Scrivi ON e le colonne uguali nelle due tabelle.")
        }
        return nil
    }

    private func piuRighe(_ tabella: String) -> Bool { prova("SELECT 1 FROM \(nomeSQL(tabella)) LIMIT 2")?.righe.count == 2 }

    /// Vero per il risultato di un'altra query, che può essere una riga sola: per una vista basta guardare.
    private func puoAvereUnaRiga(_ fonte: Fonte) -> Bool { fonte.temporanea && !(fonte.vista && piuRighe(fonte.nome ?? "")) }

    /// Vero se fra gli elementi `parte` c'è una colonna della tabella. Di una vista non si conoscono le colonne: vale ogni nome da solo.
    private func nomina(_ parte: Range<Int>, _ fonte: Fonte) -> Bool {
        parte.contains { i in
            guard comando[i].eNome, elemento(i - 1)?.tipo != .punto else { return false }
            if elemento(i + 1)?.tipo == .punto { return uguali(comando[i].nomePulito, fonte.chiamata) }
            return elemento(i + 1)?.tipo != .apre && (fonte.vista || archivio.tipo(comando[i].nomePulito, in: fonte.nome ?? "") != nil)
        }
    }

    /// Vero se fra gli elementi `parte` c'è una colonna che non viene da queste fonti: è della query esterna.
    private func nominaAltro(_ parte: Range<Int>, _ fonti: [Fonte]) -> Bool {
        parte.contains { i in
            let dopo = elemento(i + 1)?.tipo
            guard comando[i].eNome, dopo != .apre, elemento(i - 1)?.tipo != .punto, !fonti.contains(where: { nomina(i..<i + 1, $0) }) else { return false }
            return dopo == .punto || esiste(colonna: comando[i].testo)
        }
    }

    /// «LEFT JOIN ordini o ON … WHERE o.stato = 'pagato'»: WHERE scarta le righe senza corrispondenza.
    private func leftJoinFiltrato() -> String? {
        for lettura in letture {
            guard let condizioni = lettura.parti["WHERE"] else { continue }
            let nomi = Set(fonti(lettura).filter { $0.introdotta == "LEFT" }.map { $0.chiamata.lowercased() })
            guard !condizioni.contains(where: { comando[$0].e("OR") && comando[$0].profondita == lettura.livello }) else { continue }
            for i in condizioni where comando[i].profondita == lettura.livello && nomi.contains(comando[i].nomePulito.lowercased()) {
                guard let colonna = colonna(da: i), colonna.fine > i, let segno = elemento(colonna.fine + 1), !segno.e("IS"),
                      eConfronto(colonna.fine + 1) || segno.e("NOT"), elemento(colonna.fine + 2)?.e("NULL") != true else { continue }
                return "La condizione su \(colonna.testo) in WHERE scarta anche le righe senza corrispondenza. "
                    + "Per tenerle, come fa LEFT JOIN, scrivila in ON dopo AND."
            }
        }
        return nil
    }

    /// «COUNT(*)» con LEFT JOIN vale 1 anche dove non c'è nulla da contare.
    private func conteggioConLeftJoin() -> String? {
        for lettura in letture where lettura.parti["GROUP"] != nil && lettura.parti["WHERE"]?.contains(where: { comando[$0].e("NULL") }) != true {
            // Una tabella collegata per id ha al massimo una riga: lì COUNT(*) conta quelle di partenza.
            guard let sinistra = fonti(lettura).last(where: { $0.introdotta == "LEFT" && !$0.temporanea }), let legame = sinistra.legame,
                  lettura.selezione.contains(where: { comando[$0].maiuscolo == "COUNT" && elemento($0 + 2)?.testo == "*" && elemento($0 + 4)?.e("OVER") != true }),
                  let colonna = legame.lazy.compactMap({ colonna(da: $0) }).first(where: { uguali(String($0.testo.prefix { $0 != "." }), sinistra.chiamata) })?.testo,
                  nome(colonna) != "id" else { continue }
            return "Con LEFT JOIN COUNT(*) conta una riga anche dove manca la corrispondenza. "
                + "Per contare soltanto quelle trovate scrivi COUNT(\(colonna))."
        }
        return nil
    }
}
