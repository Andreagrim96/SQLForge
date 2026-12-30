import Foundation

/// Il confronto fra il risultato dell'utente e quello atteso, con la causa della differenza.
struct ConfrontoLettura {
    enum Differenza: Equatable {
        case nessuna
        case numeroColonne(attese: Int, trovate: Int)
        case ordineColonne
        case arrotondamento
        /// I valori sono arrotondati, ma la consegna non lo chiede.
        case arrotondamentoInPiu
        case numeriComeTesto
        case ripetizioni(mancanti: Int, inPiu: Int)
        /// Le righe sono tante quante ne servono, ma alcune contengono valori diversi. Le colonne ci sono
        /// solo quando si riconoscono: per nome, oppure per posizione se il nome di una è un calcolo.
        case valori(righe: Int, su: Int, colonne: [String])
        case righe(mancanti: Int, inPiu: Int)
    }

    let differenza: Differenza
    /// Le righe sono nella sequenza attesa. Ha senso solo quando `differenza` è `.nessuna`.
    let stessaSequenza: Bool

    /// - Parameter arrotondata: la risposta usa ROUND, quindi le cifre possono essere meno del dovuto. Se
    ///   ROUND ha già quelle richieste, a essere sbagliato è il calcolo.
    init(_ trovata: Tabella, _ attesa: Tabella, decimali: Int?, arrotondata: Bool = false) {
        stessaSequenza = Confronto.stessaSequenza(trovata.righe, attesa.righe) && !trovata.troncata
        differenza = Self.differenza(trovata, attesa, decimali, arrotondata)
    }

    private static func differenza(_ trovata: Tabella, _ attesa: Tabella, _ decimali: Int?,
                                   _ arrotondata: Bool) -> Differenza {
        guard trovata.colonne.count == attesa.colonne.count else {
            return .numeroColonne(attese: attesa.colonne.count, trovate: trovata.colonne.count)
        }
        // Un risultato enorme non può essere quello atteso: non serve confrontarlo riga per riga.
        guard !trovata.troncata, trovata.righe.count <= attesa.righe.count + 5_000 else {
            return .righe(mancanti: 0, inPiu: trovata.righeTotali - attesa.righe.count)
        }
        let inPiu = Confronto.differenza(trovata.righe, attesa.righe)
        let mancanti = Confronto.differenza(attesa.righe, trovata.righe)
        if inPiu.isEmpty, mancanti.isEmpty { return .nessuna }

        if let decimali, trovata.righe.count == attesa.righe.count,
           Confronto.stesseRighe(arrotonda(trovata.righe, decimali), attesa.righe)
            || arrotondata && menoCifre(trovata.righe, attesa.righe, decimali) {
            return .arrotondamento
        }
        if decimali == nil, arrotondata, (0...6).contains(where: {
            Confronto.stesseRighe(arrotonda(attesa.righe, $0), trovata.righe)
        }) { return .arrotondamentoInPiu }
        if attesa.colonne.count > 1,
           Confronto.stesseRighe(Confronto.senzaOrdineColonne(trovata.righe),
                                 Confronto.senzaOrdineColonne(attesa.righe)) {
            return .ordineColonne
        }
        if Confronto.stesseRighe(numeriDaTesto(trovata.righe), numeriDaTesto(attesa.righe)) {
            return .numeriComeTesto
        }
        // Le stesse righe, ma ripetute un numero diverso di volte.
        let distinteTrovate = Set(trovata.righe), distinteAttese = Set(attesa.righe)
        if distinteTrovate == distinteAttese {
            return .ripetizioni(mancanti: mancanti.count, inPiu: inPiu.count)
        }
        if trovata.righe.count == attesa.righe.count {
            let sbagliate = colonneSbagliate(trovata, attesa), nomi = sbagliate.map { trovata.colonne[$0] }
            let conNome = nomi.allSatisfy { $0.wholeMatch(of: #/[\p{L}_][\p{L}\d_]*/#) != nil }
            return .valori(righe: inPiu.count, su: trovata.righe.count, colonne: conNome ? nomi : sbagliate.map { "\($0 + 1)" })
        }
        return .righe(mancanti: mancanti.count, inPiu: inPiu.count)
    }

    /// Le colonne con valori diversi, quando si riconoscono.
    private static func colonneSbagliate(_ trovata: Tabella, _ attesa: Tabella) -> [Int] {
        // Un elenco di soli nomi con un nome diverso ha una riga sbagliata, non un valore sbagliato.
        guard attesa.colonne.count > 1 || attesa.righe.count == 1 else { return [] }
        func solo(_ i: Int, _ righe: [[ValoreSQL]]) -> [[ValoreSQL]] { righe.map { [$0[i]] } }
        // La prima colonna senza ripetizioni identifica le righe: con gli stessi id si confrontano a coppie.
        if let chiave = attesa.colonne.indices.first(where: { i in
            Set(solo(i, attesa.righe)).count == attesa.righe.count && Confronto.stesseRighe(solo(i, trovata.righe), solo(i, attesa.righe))
        }) {
            let coppie = trovata.righe.compactMap { riga in
                attesa.righe.first { $0[chiave].equivale(a: riga[chiave]) }.map { (riga, $0) }
            }
            return attesa.colonne.indices.filter { i in coppie.contains { !$0.0[i].equivale(a: $0.1[i]) } }
        }
        // Altrimenti la colonna si riconosce se è una: senza quella, il resto coincide.
        func senza(_ i: Int, _ righe: [[ValoreSQL]]) -> [[ValoreSQL]] {
            righe.map { riga in riga.indices.filter { $0 != i }.map { riga[$0] } }
        }
        let possibili = attesa.colonne.indices.filter { Confronto.stesseRighe(senza($0, trovata.righe), senza($0, attesa.righe)) }
        return possibili.count == 1 ? possibili : []
    }

    /// Vero se i valori sono quelli attesi, arrotondati a meno cifre del richiesto.
    private static func menoCifre(_ trovate: [[ValoreSQL]], _ attese: [[ValoreSQL]], _ decimali: Int) -> Bool {
        guard let cifre = (0..<decimali).first(where: { Confronto.stesseRighe(arrotonda(trovate, $0), trovate) })
        else { return false }
        // I valori attesi sono già arrotondati: i due scarti si sommano.
        let margine = 0.5 * (pow(10, -Double(cifre)) + pow(10, -Double(decimali))) + 1e-9
        var residue = attese
        return trovate.allSatisfy { riga in
            guard let i = residue.firstIndex(where: { attesa in
                zip(riga, attesa).allSatisfy { a, b in
                    if case .reale(let x) = a, case .reale(let y) = b { return abs(x - y) <= margine }
                    return a.equivale(a: b)
                }
            }) else { return false }
            residue.remove(at: i)
            return true
        }
    }

    static func arrotonda(_ righe: [[ValoreSQL]], _ decimali: Int) -> [[ValoreSQL]] {
        let fattore = pow(10, Double(decimali))
        return righe.map { riga in
            riga.map { valore in
                guard case .reale(let d) = valore else { return valore }
                return .reale((d * fattore).rounded() / fattore)
            }
        }
    }

    private static func numeriDaTesto(_ righe: [[ValoreSQL]]) -> [[ValoreSQL]] {
        righe.map { riga in
            riga.map { valore in
                guard case .testo(let t) = valore, let d = Double(t) else { return valore }
                return .reale(d)
            }
        }
    }

    /// Spiega la differenza senza rivelare i valori attesi.
    static func descrivi(_ differenza: Differenza) -> String {
        func righe(_ n: Int) -> String { n == 1 ? "1 riga" : "\(n) righe" }
        switch differenza {
        case .nessuna:
            return "Le righe sono quelle richieste."
        case .numeroColonne(let attese, let trovate):
            return "La consegna chiede \(attese == 1 ? "una colonna" : "\(attese) colonne"), "
                + "la risposta ne mostra \(trovate)."
        case .ordineColonne:
            return "I valori ci sono tutti, ma le colonne non sono nell’ordine della consegna."
        case .arrotondamento:
            return "I valori sono giusti, ma l’arrotondamento non è quello richiesto."
        case .arrotondamentoInPiu:
            return "I valori sono arrotondati, ma la consegna non lo chiede: togli ROUND."
        case .numeriComeTesto:
            return "I valori sembrano giusti, ma alcuni sono testo mentre dovrebbero essere numeri, o viceversa."
        case .ripetizioni(let mancanti, let inPiu):
            if inPiu == 0 {
                return "Mancano delle ripetizioni: \(righe(mancanti)) in meno. "
                    + "Qui le righe uguali vanno conservate."
            }
            return "Alcune righe compaiono troppe volte: \(righe(inPiu)) in più."
        case .valori(_, 1, let colonne):
            let quali = colonne.isEmpty ? "i valori non sono quelli giusti."
                : colonne.count == 1 ? "la colonna \(colonne[0]) non ha il valore giusto."
                : "le colonne \(colonne.inParole) non hanno i valori giusti."
            return "La riga è una sola, come richiesto, ma \(quali)"
        case .valori(let n, _, let colonne) where colonne.isEmpty:
            return "Il numero di righe è giusto, ma \(righe(n)) non "
                + "\(n == 1 ? "corrisponde" : "corrispondono") alla consegna."
        case .valori(let n, _, let colonne):
            return "Il numero di righe è giusto, ma in \(righe(n)) "
                + (colonne.count == 1 ? "la colonna \(colonne[0]) ha un valore diverso da quello richiesto."
                    : "le colonne \(colonne.inParole) hanno valori diversi da quelli richiesti.")
        case .righe(let mancanti, let inPiu):
            if mancanti == 0 {
                return "\(inPiu == 1 ? "C’è 1 riga" : "Ci sono \(inPiu) righe") in più rispetto alla consegna."
            }
            if inPiu == 0 {
                return mancanti == 1 ? "Manca 1 riga richiesta dalla consegna."
                    : "Mancano \(mancanti) righe richieste dalla consegna."
            }
            return "\(righe(inPiu)) non \(inPiu == 1 ? "corrisponde" : "corrispondono") alla consegna "
                + "e \(mancanti == 1 ? "ne manca 1" : "ne mancano \(mancanti)")."
        }
    }

    /// Che cosa non va nella lettura chiesta durante la transazione.
    static func descriviInterna(_ trovata: Tabella, _ attesa: Tabella, _ serie: SerieDati) -> String {
        func colonne(_ n: Int) -> String { n == 1 ? "una colonna" : "\(n) colonne" }
        let differenza = ConfrontoLettura(trovata, attesa, decimali: nil).differenza
        switch differenza {
        case .numeroColonne(let attese, let trovate):
            return "La lettura intermedia mostra \(colonne(trovate)): la consegna ne chiede \(attese == 1 ? "una" : "\(attese)")."
        case .righe(0, let inPiu):
            return "La lettura intermedia mostra anche \(inPiu == 1 ? "un’altra riga" : "altre \(inPiu) righe"): "
                + "con WHERE scegli soltanto \(attesa.righe.count == 1 ? "quella richiesta" : "quelle richieste")."
        case .ordineColonne, .numeriComeTesto, .ripetizioni:
            return "Nella lettura intermedia " + descrivi(differenza).conInizialeMinuscola
        default:
            return "La lettura intermedia non mostra il valore previsto " + (serie == .iniziale ? "sui dati iniziali." : "sulla seconda serie di dati.")
        }
    }

    /// Confronto tollerante, usato solo per assegnare i punti della logica: ignora nomi, ordine
    /// delle righe e delle colonne e arrotondamento.
    static func stesseInformazioni(_ trovata: Tabella, _ attesa: Tabella, decimali: Int?) -> Bool {
        func prepara(_ righe: [[ValoreSQL]]) -> [[ValoreSQL]] {
            decimali.map { arrotonda(righe, $0) } ?? righe
        }
        guard !trovata.troncata else { return false }
        if let righe = proietta(trovata, sulle: attesa.colonne),
           Confronto.stesseRighe(prepara(righe), attesa.righe) { return true }
        guard trovata.colonne.count == attesa.colonne.count else { return false }
        return Confronto.stesseRighe(Confronto.senzaOrdineColonne(prepara(trovata.righe)),
                                     Confronto.senzaOrdineColonne(attesa.righe))
    }

    /// Confronta solo alcune colonne, cercate per nome e altrimenti per posizione.
    static func stesseColonne(_ nomi: [String], _ trovata: Tabella, _ attesa: Tabella, decimali: Int?) -> Bool {
        guard !trovata.troncata, let attese = proietta(attesa, sulle: nomi) else { return false }
        func uguali(_ righe: [[ValoreSQL]]) -> Bool {
            Confronto.stesseRighe(decimali.map { arrotonda(righe, $0) } ?? righe, attese)
        }
        if let righe = proietta(trovata, sulle: nomi), uguali(righe) { return true }
        let posizioni = nomi.compactMap { attesa.colonne.firstIndex(of: $0) }
        guard trovata.colonne.count == attesa.colonne.count else { return false }
        return uguali(trovata.righe.map { riga in posizioni.map { riga[$0] } })
    }

    /// Le righe in comune, riconosciute dalle colonne chiave, hanno gli stessi valori. Chi dimentica una
    /// condizione mostra righe in più o in meno, ma può aver calcolato bene tutte le altre.
    /// - Returns: niente se nessuna riga è in comune: i calcoli non si possono confrontare.
    static func stessiValori(chiave nomi: [String], _ trovata: Tabella, _ attesa: Tabella, decimali: Int?) -> Bool? {
        guard !trovata.troncata, !nomi.isEmpty, let trovate = proietta(trovata, sulle: attesa.colonne) else { return false }
        let posizioni = nomi.compactMap { attesa.colonne.firstIndex(of: $0) }
        let righe = decimali.map { arrotonda(trovate, $0) } ?? trovate
        let coppie = righe.compactMap { riga in
            attesa.righe.first { giusta in posizioni.allSatisfy { giusta[$0].equivale(a: riga[$0]) } }.map { (riga, $0) }
        }
        return coppie.isEmpty ? nil : coppie.allSatisfy { Confronto.equivalenti($0.0, $0.1) }
    }

    /// Vero se una lettura fatta durante la transazione mostra i valori temporanei, anche con altre righe o colonne.
    /// - Parameter dopo: ciò che la stessa lettura dà alla fine. Un valore che non c'è più è temporaneo.
    static func mostra(_ trovata: Tabella, _ attesa: Tabella, dopo: [[ValoreSQL]]) -> Bool {
        if let righe = proietta(trovata, sulle: attesa.colonne) {
            return attesa.righe.allSatisfy { giusta in righe.contains { Confronto.equivalenti($0, giusta) } }
        }
        return attesa.righe.allSatisfy { giusta in
            let temporanei = giusta.filter { valore in !dopo.contains { $0.contains { $0.equivale(a: valore) } } }
            return trovata.righe.contains { riga in
                Confronto.contiene(riga, giusta)
                    || Confronto.contiene(giusta, riga) && (temporanei.isEmpty || riga.contains { valore in temporanei.contains { $0.equivale(a: valore) } })
            }
        }
    }

    /// Vero se la tabella ha queste colonne, una volta ciascuna. Allora si confrontano, anche se ce ne sono altre.
    static func mostra(_ nomi: [String], _ tabella: Tabella) -> Bool { proietta(tabella, sulle: nomi) != nil }

    private static func proietta(_ tabella: Tabella, sulle nomi: [String]) -> [[ValoreSQL]]? {
        var posizioni: [Int] = []
        for nome in nomi {
            let trovate = tabella.colonne.indices.filter { uguali(tabella.colonne[$0], nome) }
            guard trovate.count == 1 else { return nil }
            posizioni.append(trovate[0])
        }
        return tabella.righe.map { riga in posizioni.map { riga[$0] } }
    }
}
