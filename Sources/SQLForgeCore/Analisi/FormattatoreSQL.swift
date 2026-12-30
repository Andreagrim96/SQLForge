import Foundation

/// Dispone una query su più righe, cambiando soltanto gli spazi.
public enum FormattatoreSQL {
    /// Lunghezza oltre la quale una sottoquery va a capo.
    private static let larghezza = 58
    /// Lunghezza oltre la quale si va a capo dopo ogni colonna di SELECT, ogni condizione di WHERE e
    /// ogni parte di OVER.
    private static let larghezzaRiga = 66

    public static func formatta(_ sql: String) -> String {
        var istruzioni: [[TokenSQL]] = [[]]
        for elemento in LettoreSQL.leggi(sql) where elemento.tipo != .spazio {
            istruzioni[istruzioni.count - 1].append(elemento)
            if elemento.tipo == .puntoEVirgola, elemento.profondita == 0 { istruzioni.append([]) }
        }
        return istruzioni.filter { !$0.isEmpty }
            .flatMap { blocco($0[...]) }
            .joined(separator: "\n")
    }

    /// Le parole che aprono una nuova riga.
    private static func iniziaRiga(_ e: ArraySlice<TokenSQL>, _ i: Int) -> Bool {
        let parola = e[i]
        guard parola.tipo == .parolaChiave else { return false }
        let prima = i > e.startIndex ? e[i - 1] : nil
        switch parola.maiuscolo {
        case "FROM":
            // «IS DISTINCT FROM» è un confronto, non l'inizio di una clausola.
            return prima != nil && prima?.e("DISTINCT") == false && !e.contains { $0.e("DELETE") }
        case "WHERE", "GROUP", "HAVING", "LIMIT", "UNION", "EXCEPT", "INTERSECT", "VALUES", "SET":
            return prima != nil
        case "ORDER":
            // Dentro OVER l'ordinamento resta sulla riga.
            return prima != nil
        case "JOIN":
            return !(prima.map { ["LEFT", "INNER", "OUTER", "CROSS", "RIGHT", "FULL", "NATURAL"].contains($0.maiuscolo) } ?? false)
        case "LEFT", "INNER", "CROSS", "RIGHT", "FULL", "NATURAL":
            return prima != nil && !(prima?.e("NATURAL") ?? false)
        case "SELECT":
            // Dopo UNION, dopo le CTE oppure dopo AS in CREATE VIEW.
            return prima != nil && prima?.tipo != .apre
        default:
            return false
        }
    }

    /// Le righe di un'istruzione o di una sottoquery, da rientrare tutte insieme.
    /// - Parameter livelli: quante sottoquery la contengono già.
    private static func blocco(_ elementi: ArraySlice<TokenSQL>, livelli: Int = 0) -> [String] {
        let inRiga = inFila(elementi)
        let livello = elementi.first?.profondita ?? 0
        let clausole = elementi.indices.dropFirst().filter {
            elementi[$0].profondita == livello && iniziaRiga(elementi, $0)
        }
        // Un comando breve e senza clausole resta com'è, e così ciò che è annidato oltre ogni misura.
        guard livelli < 50, !clausole.isEmpty || inRiga.count > 1 || inRiga[0].count > larghezza else { return inRiga }
        return zip([elementi.startIndex] + clausole, clausole + [elementi.endIndex]).flatMap { inizio, fine in
            let clausola = elementi[inizio..<fine]
            return elencoColonne(clausola, livelli) ?? elencoCondizioni(clausola, livelli) ?? componi(clausola, livelli)
        }
    }

    /// Un SELECT lungo, con una colonna per riga allineata sotto la prima.
    private static func elencoColonne(_ clausola: ArraySlice<TokenSQL>, _ livelli: Int) -> [String]? {
        let testo = inFila(clausola)
        guard let primo = clausola.first, primo.e("SELECT"), testo.count == 1, testo[0].count > larghezzaRiga
        else { return nil }
        let righe = gruppi(clausola.dropFirst(), primo.profondita).flatMap { colonna($0, livelli) }
        guard let prima = righe.first else { return nil }
        return ["SELECT " + prima] + righe.dropFirst().map { "       " + $0 }
    }

    /// Un WHERE o HAVING lungo, con una condizione per riga. Se c'è un OR si va a capo solo lì: gli AND
    /// legano di più e restano insieme.
    private static func elencoCondizioni(_ clausola: ArraySlice<TokenSQL>, _ livelli: Int) -> [String]? {
        let testo = inFila(clausola)
        guard let primo = clausola.first, primo.e("WHERE") || primo.e("HAVING"), testo.count == 1,
              testo[0].count > larghezzaRiga, !clausola.contains(where: { $0.e("SELECT") }) else { return nil }
        var uniti: [Int] = [], alternativi: [Int] = []
        var intervalli = 0, casi = 0
        for i in clausola.indices where clausola[i].profondita == primo.profondita {
            switch clausola[i].tipo == .parolaChiave ? clausola[i].maiuscolo : "" {
            case "CASE": casi += 1
            case "END": casi -= 1
            case "BETWEEN" where casi == 0: intervalli += 1
            case "AND" where casi == 0:
                if intervalli > 0 { intervalli -= 1 } else { uniti.append(i) }
            case "OR" where casi == 0: alternativi.append(i)
            default: break
            }
        }
        let tagli = alternativi.isEmpty ? uniti : alternativi
        guard !tagli.isEmpty else { return nil }
        return zip([clausola.startIndex] + tagli, tagli + [clausola.endIndex]).flatMap { inizio, fine in
            // AND e OR finiscono dove finisce WHERE, così le condizioni sono una sotto l'altra.
            let margine = String(repeating: " ", count: primo.testo.count - clausola[inizio].testo.count)
            return componi(clausola[inizio..<fine], livelli).map { margine + $0 }
        }
    }

    /// PARTITION BY, ORDER BY e ROWS di una finestra, uno per riga.
    private static func finestra(_ interno: ArraySlice<TokenSQL>) -> [String]? {
        let livello = interno.first?.profondita
        let parti = interno.indices.filter {
            interno[$0].profondita == livello && interno[$0].tipo == .parolaChiave
                && ["PARTITION", "ORDER", "ROWS", "RANGE", "GROUPS"].contains(interno[$0].maiuscolo)
        }
        guard parti.count > 1 else { return nil }
        let inizi = [interno.startIndex] + parti.filter { $0 > interno.startIndex }
        return zip(inizi, inizi.dropFirst() + [interno.endIndex]).flatMap { inFila(interno[$0..<$1]) }.filter { !$0.isEmpty }
    }

    /// Una voce di SELECT. Un CASE con più casi ne mostra uno per riga.
    private static func colonna(_ voce: ArraySlice<TokenSQL>, _ livelli: Int) -> [String] {
        let livello = voce.first?.profondita ?? 0
        let casi = voce.indices.filter {
            voce[$0].profondita == livello && (voce[$0].e("WHEN") || voce[$0].e("ELSE"))
        }
        guard let caso = voce.firstIndex(where: { $0.profondita == livello && $0.e("CASE") }),
              casi.filter({ voce[$0].e("WHEN") }).count > 1 else { return componi(voce, livelli) }
        let margine = String(repeating: " ", count: inFila(voce[...caso])[0].count + 1)
        let altri = Array(casi.dropFirst())
        return componi(voce[..<altri[0]], livelli) + zip(altri, altri.dropFirst() + [voce.endIndex]).flatMap { inizio, fine in
            componi(voce[inizio..<fine], livelli).map { margine + $0 }
        }
    }

    /// Gli elementi uno dopo l'altro, andando a capo solo dentro le parentesi che lo richiedono.
    private static func componi(_ elementi: ArraySlice<TokenSQL>, _ livelli: Int) -> [String] {
        var righe: [String] = []
        var corrente = ""
        var i = elementi.startIndex
        let creaTabella = elementi.first?.e("CREATE") ?? false && elementi.contains { $0.e("TABLE") }
        let lunga = inFila(elementi)[0].count + 7 > larghezzaRiga

        func aggiungi(_ testo: [String], _ indice: Int) {
            if !corrente.isEmpty, indice > elementi.startIndex, spazio(elementi, indice - 1, indice) { corrente += " " }
            corrente += testo[0]
            for riga in testo.dropFirst() {
                righe.append(corrente)
                corrente = riga
            }
        }

        while i < elementi.endIndex {
            let elemento = elementi[i]
            guard elemento.tipo == .apre else {
                aggiungi(finoAFineRiga(elemento) ? [elemento.testo, ""] : [elemento.testo], i)
                i += 1
                continue
            }
            let fine = chiusura(elementi, i)
            let interno = elementi[(i + 1)..<fine]
            let testo = inFila(interno)
            let sottoquery = interno.first.map { $0.e("SELECT") || $0.e("WITH") } ?? false
            let campi = creaTabella && !sottoquery && righe.isEmpty && !corrente.contains("(")
                && interno.contains { $0.tipo == .virgola && $0.profondita == elemento.profondita + 1 }
            if fine == elementi.endIndex {
                aggiungi(["("] + (interno.isEmpty ? [] : testo), i)
            } else if sottoquery && (testo.count > 1 || corrente.count + testo[0].count > larghezza) {
                aggiungi(["("] + rientrate(blocco(interno, livelli: livelli + 1)) + [")"], i)
            } else if lunga, i > elementi.startIndex, elementi[i - 1].e("OVER"), let parti = finestra(interno) {
                aggiungi(["("] + rientrate(parti) + [")"], i)
            } else if campi {
                let voci = gruppi(interno, elemento.profondita + 1).flatMap(inFila).filter { !$0.isEmpty }
                aggiungi(["("] + rientrate(voci) + [")"], i)
            } else {
                aggiungi(["(" + testo[0]] + testo.dropFirst(), i)
                corrente += ")"
            }
            i = min(fine + 1, elementi.endIndex)
        }
        if !corrente.isEmpty { righe.append(corrente) }
        return righe
    }

    private static func rientrate(_ righe: [String]) -> [String] { righe.map { $0.isEmpty ? "" : "    " + $0 } }

    /// Divide un elenco dopo le virgole del livello indicato.
    private static func gruppi(_ elementi: ArraySlice<TokenSQL>, _ livello: Int) -> [ArraySlice<TokenSQL>] {
        var gruppi: [ArraySlice<TokenSQL>] = []
        var inizio = elementi.startIndex
        for i in elementi.indices where elementi[i].tipo == .virgola && elementi[i].profondita == livello {
            // «id INTEGER, -- la chiave»: il commento riguarda la voce che lo precede.
            let ultimo = i + 1 < elementi.endIndex && finoAFineRiga(elementi[i + 1]) ? i + 1 : i
            gruppi.append(elementi[inizio...ultimo])
            inizio = ultimo + 1
        }
        if inizio < elementi.endIndex { gruppi.append(elementi[inizio...]) }
        return gruppi
    }

    /// Gli elementi uno dopo l'altro, su una riga sola. Si va a capo soltanto dopo un commento --.
    private static func inFila(_ elementi: ArraySlice<TokenSQL>) -> [String] {
        var righe = [""]
        for i in elementi.indices {
            if i > elementi.startIndex, finoAFineRiga(elementi[i - 1]) {
                righe.append("    ")
            } else if i > elementi.startIndex, spazio(elementi, i - 1, i) {
                righe[righe.count - 1] += " "
            }
            righe[righe.count - 1] += elementi[i].testo
        }
        // Chi chiama può così aggiungere una parentesi chiusa senza farla finire nel commento.
        if let ultimo = elementi.last, finoAFineRiga(ultimo) { righe.append("") }
        return righe
    }

    /// Un commento -- arriva fino alla fine della riga: ciò che segue deve andare a capo.
    private static func finoAFineRiga(_ elemento: TokenSQL) -> Bool {
        elemento.tipo == .commento && elemento.testo.utf8.starts(with: "--".utf8)
    }

    private static func chiusura(_ elementi: ArraySlice<TokenSQL>, _ inizio: Int) -> Int {
        let livello = elementi[inizio].profondita
        return elementi[(inizio + 1)...].firstIndex { $0.tipo == .chiude && $0.profondita == livello }
            ?? elementi.endIndex
    }

    /// Serve uno spazio fra due elementi vicini?
    private static func spazio(_ e: ArraySlice<TokenSQL>, _ a: Int, _ b: Int) -> Bool {
        let prima = e[a], dopo = e[b]
        if prima.tipo == .commento || dopo.tipo == .commento { return true }
        if prima.tipo == .punto || dopo.tipo == .punto { return false }
        if prima.tipo == .apre || dopo.tipo == .chiude { return false }
        if dopo.tipo == .virgola || dopo.tipo == .puntoEVirgola { return false }
        if dopo.tipo == .apre {
            // Il nome di una funzione resta attaccato alla sua parentesi.
            if prima.eNome {
                let ancoraPrima = a > e.startIndex ? e[a - 1] : nil
                return ["INTO", "TABLE", "WITH", "EXISTS"].contains(ancoraPrima?.maiuscolo ?? "")
            }
            return !(prima.e("CHECK") || prima.e("REPLACE") || prima.e("GLOB") || prima.e("LIKE")
                     || prima.e("CAST"))
        }
        // Due segni meno attaccati aprirebbero un commento.
        if prima.testo == "-", dopo.testo.hasPrefix("-") { return true }
        if prima.tipo == .operatore, prima.testo == "-" || prima.testo == "+" || prima.testo == "~" {
            // Segno di un numero, non operazione fra due valori.
            guard a > e.startIndex else { return false }
            let ancoraPrima = e[a - 1]
            let segno = ancoraPrima.tipo == .operatore || ancoraPrima.tipo == .apre
                || ancoraPrima.tipo == .virgola || ancoraPrima.tipo == .parolaChiave
            return !segno
        }
        return true
    }
}
