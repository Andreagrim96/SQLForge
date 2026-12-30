import AppKit
import SQLForgeCore

/// Ciò che accompagna chi studia da una lezione all'altra: avanzamento, autovalutazione, soluzioni e revisione delle prove.
extension Collaudo {
    var revisore: Revisore { Revisore(materiale, correttore: Correttore(materiale)) }

    // MARK: Da una lezione all'altra

    /// La prima lezione, dall'elenco fino alla successiva, con un esercizio per ogni modo di svolgerlo.
    func percorso() async throws {
        let prima = corso.lezioni[0], seconda = corso.lezioni[1], recupero = materiale.valutazione.lezione.recupero
        try await automa.apriSezione("Lezioni")
        try await automa.attendi("proposta della prima lezione") { self.automa.mostra("Prossima lezione") }
        try await automa.premi("Apri la lezione")
        try await automa.attendi("«Apri la lezione» apre L01") { self.automa.editor("X01") != nil }
        await controlla(automa.mostra("Svolgi almeno 2 esercizi su 3 senza consultare la soluzione. \(recupero)"), "Una lezione appena aperta dice che cosa serve per completarla")

        try await autovalutazione(prima.esercizi[0])
        await controlla(automa.mostra("Per completare la lezione")
                            && automa.mostra("Hai svolto 1 esercizio su 3 senza consultare la soluzione. Ne servono almeno 2. \(recupero)"),
                        "Dopo un esercizio la lezione dice quanti ne mancano")
        try await secondaSerie(prima.esercizi[1])
        await controlla(automa.mostra("Lezione completata") && automa.mostra("Hai svolto 2 esercizi su 3 senza consultare la soluzione. \(recupero)"),
                        "Con due esercizi la lezione è completata e propone di correggere il terzo")
        try await conLaSoluzione(prima.esercizi[2])
        await controlla(automa.mostra("Hai svolto 2 esercizi su 3"), "Un esercizio svolto dopo la soluzione non conta come autonomo")
        try await fotografaIntera("percorso-lezione")

        try await automa.premi("02  \(seconda.titolo)")
        try await automa.attendi("la lezione seguente apre L02") { self.automa.editor("X02") != nil }
        try await automa.premi("Prerequisito: 01 \(prima.titolo)")
        try await automa.attendi("il prerequisito riporta a L01") { self.automa.editor("X01") != nil }
        try await automa.apriSezione("Lezioni")
        try await automa.attendi("stato delle lezioni") { self.automa.pulsante("Lezione 01, \(prima.titolo), Completata") != nil }
        await controlla(automa.pulsante("Lezione 01")?.valore == "2 su 3 in autonomia", "L’elenco dice quanti esercizi sono svolti in autonomia")
        await controlla(automa.pulsante("Lezione 02, \(seconda.titolo), In corso") != nil && automa.mostra("Riprendi da qui"), "L’elenco propone la lezione aperta e non finita")
        try await fotografa("percorso-elenco")
        try await automa.premi("Riprendi", esatta: true)
        try await automa.attendi("«Riprendi» riapre L02") { self.automa.editor("X02") != nil }
        try await automa.apriSezione("Inizio")
        try await automa.attendi("avanzamento") { self.automa.mostra("1 lezione completata su 32, 0 verifiche superate su 8.") }
        await controlla(automa.pulsante("Lezione 01, \(prima.titolo), Completata") != nil, "Anche l’inizio mostra la lezione completata")

        // L'ultima lezione di un modulo porta alla sua verifica.
        try await apri("L04")
        try await automa.premi("Verifica del modulo 1")
        try await automa.attendi("la lezione porta alla verifica") { self.automa.pulsante("Inizia la verifica") != nil }
        await controlla(automa.mostra("Mancano 3 lezioni di 4 per arrivare preparato."), "La verifica avvisa delle lezioni ancora aperte")
        try await soluzioneDiUnPiano()
    }

    /// Quando il programma non può decidere, conferma chi studia: una voce per volta.
    private func autovalutazione(_ esercizio: Esercizio) async throws {
        try await automa.scrivi("SELECT DISTINCT nome FROM prodotti;", in: esercizio.id)
        try await automa.premi("Verifica", dopo: esercizio.consegna, esatta: true)
        try await automa.attendi("risposta da rivedere") { self.automa.mostra("Quasi: una parte va rivista") }
        await controlla(automa.mostra("La consegna non chiede di togliere le righe uguali."), "La correzione dice che cosa rivedere")
        await controlla(automa.pulsante("Conferma l’autovalutazione")?.attivo == false, "Senza spunte non si può confermare")
        let voci = automa.elementi().filter { $0.ruolo == "AXCheckBox" && $0.testo.hasSuffix(": la mia risposta soddisfa la consegna.") }.map(\.testo)
        await controlla(!voci.isEmpty, "C’è una voce da spuntare per ogni parte da rivedere")
        for voce in voci { try await automa.premi(voce, esatta: true) }
        try await automa.premi("Vai a Esercizio 1")
        try await automa.pausa(0.3)
        try await fotografa("percorso-autovalutazione")
        try await automa.premi("Conferma l’autovalutazione")
        try await automa.attendi("conferma registrata") { self.automa.mostra("Confermata con l’autovalutazione") }
        await controlla(automa.mostra("Svolto, con autovalutazione"), "L’esercizio risulta svolto con autovalutazione")
    }

    /// Una risposta giusta solo per caso: il corso ha otto clienti, l'altra serie di dati dieci.
    private func secondaSerie(_ esercizio: Esercizio) async throws {
        try await automa.scrivi("SELECT id, nome, citta FROM clienti WHERE id <= 8;", in: esercizio.id)
        try await automa.premi("Verifica", dopo: esercizio.consegna, esatta: true)
        try await automa.attendi("risposta respinta") { self.automa.mostra("Non ancora") }
        let righe = celle(try await tabella(in: "La tua risposta sulla seconda serie di dati", dopo: esercizio.consegna))
        await controlla(righe.count == 8 && righe.first == ["1", "Ada", "Roma"], "Si può vedere che cosa dà la risposta sulla seconda serie: \(righe.count) righe")
        try await automa.premi("Vai a Esercizio 2")
        try await automa.pausa(0.3)
        try await fotografa("percorso-seconda-serie")
        try await automa.scrivi(soluzione(esercizio.id), in: esercizio.id)
        try await automa.premi("Verifica", dopo: esercizio.consegna, esatta: true)
        try await automa.attendi("risposta accettata") { self.automa.mostra("Svolto in autonomia") }
    }

    private func conLaSoluzione(_ esercizio: Esercizio) async throws {
        try await apriSoluzione(esercizio)
        let spiegazione = chiavi[esercizio.id]?["spiegazione"] as? String ?? "?"
        await controlla(automa.mostraTutti([spiegazione]), "La soluzione è accompagnata dalla spiegazione")
        func tabelle() -> [String] { automa.elementi().filter { $0.testo.hasPrefix("Tabella con ") }.map(\.testo) }
        let prima = tabelle().count
        try await automa.premi("Esito sulla seconda serie di dati", dopo: esercizio.consegna)
        try await automa.attendi("esito sulla seconda serie") { tabelle().count == prima + 1 }
        try await automa.scrivi(soluzione(esercizio.id), in: esercizio.id)
        try await automa.premi("Verifica", dopo: esercizio.consegna, esatta: true)
        try await automa.attendi("svolto con la soluzione") { self.automa.mostra("Svolto dopo la soluzione") }
        await controlla(true, "Dopo la soluzione l’esercizio non risulta svolto in autonomia")
    }

    /// Un tentativo, il suggerimento e poi la soluzione.
    private func apriSoluzione(_ esercizio: Esercizio) async throws {
        try await automa.scrivi("SELECT 1;", in: esercizio.id)
        try await automa.premi("Esegui", dopo: esercizio.consegna)
        try await automa.premi("Suggerimento", dopo: esercizio.consegna)
        try await automa.premi("Soluzione commentata", dopo: esercizio.consegna)
        try await premiNelDialogo("Apri la soluzione")
        try await automa.attendi("soluzione di \(esercizio.id)") { self.automa.mostra("Va bene anche una query scritta in modo diverso") }
    }

    /// Il testo di un piano cambia con la versione di SQLite: accanto alla soluzione ci sono le colonne dell'indice.
    private func soluzioneDiUnPiano() async throws {
        let esercizio = corso.lezione("L31")!.esercizi[2]
        try await apri("L31")
        try await apriSoluzione(esercizio)
        await controlla(automa.mostra("lette con PRAGMA index_info(idx_prodotti_cat_p)."), "E31.3: la soluzione dice che cosa cercare nel piano")
        try await fotografaIntera("percorso-piano")
    }

    /// Apre una tendina e restituisce la tabella che contiene.
    private func tabella(in tendina: String, dopo inizio: String) async throws -> NSTableView {
        let prima = Set(griglie.map(ObjectIdentifier.init))
        try await automa.premi(tendina, dopo: inizio, esatta: true)
        var nuova: NSTableView?
        try await automa.attendi("«\(tendina)» si apre") {
            nuova = self.griglie.first { !prima.contains(ObjectIdentifier($0)) }
            return nuova != nil
        }
        return nuova!
    }

    // MARK: Revisione

    /// Ogni risposta consegnata è a video con il suo esito, uguale a quello che calcola il correttore.
    func controllaRevisione(_ attesa: Consegna, risultatoDi scelta: String) async throws {
        await controlla(automa.mostra(attesa.esito.origine), "Revisione: da dove vengono i punti")
        for requisito in attesa.esito.requisiti {
            await controlla(automa.mostra("\(requisito.descrizione): \(requisito.soddisfatto ? "raggiunto" : "non raggiunto")"), "Revisione: \(requisito.descrizione)")
        }
        let codici = attesa.quiz.map(\.id) + attesa.punteggi.map(\.id)
        func controllaRiquadro(_ id: String, _ testi: [String]) async {
            func assenti() -> [String] { testi.filter { !riquadro(id, fra: codici).contains($0) } }
            await controlla(assenti().isEmpty, "Revisione di \(id), mancano: \(assenti())")
        }
        for esito in attesa.quiz {
            let opzioni = corso.quiz(esito.id)?.opzioni ?? [:]
            var testi = [esito.giusta ? "1 punto" : "0 punti", esito.spiegazione]
            testi.append("La tua risposta  " + (esito.risposta.map { "\($0). \(opzioni[$0] ?? "")" } ?? "Nessuna"))
            if !esito.giusta { testi += ["Risposta corretta  \(esito.corretta). \(esito.testoCorretto)", ripassa(esito.ripasso)] }
            await controllaRiquadro(esito.id, testi)
        }
        for punteggio in attesa.punteggi {
            let id = punteggio.id, risposta = attesa.risposte[id] ?? "", compito = corso.prova(id)
            var testi = ["\(punteggio.totale) su \(punteggio.massimo) punti", compito?.consegna ?? "?", "Soluzione commentata"]
            testi += risposta.isEmpty ? ["Nessuna risposta."] : [risposta] + punteggio.voci.flatMap { ["\($0.titolo): \(punti($0))"] + ($0.motivo.isEmpty ? [] : [$0.motivo]) }
            testi += (attesa.correzione(id)?.serie ?? []).filter { $0.lettura != nil || $0.controllo != nil }.map { "Il tuo risultato: \($0.serie.titolo.lowercased())" }
            if let frase = attesa.frasi[id], !frase.isEmpty { testi.append("Spiegazione: \(frase)") }
            if punteggio.azzerata { testi += ["Compito azzerato", "La risposta ha modificato qualcosa che la consegna non chiede. \(materiale.valutazione.modificaEstranea)"] }
            if let controllo = materiale.valutazione.controlliEsame[id] { testi.append(controllo) }
            if punteggio.totale < punteggio.massimo { testi += (compito?.ripasso ?? []).map(ripassa) }
            await controllaRiquadro(id, testi)
        }
        if let lettura = attesa.correzione(scelta)?.serie.first?.lettura {
            let righe = celle(try await tabella(in: "Il tuo risultato: dati iniziali", dopo: corso.prova(scelta)?.consegna ?? ""))
            await controlla(righe == lettura.righe.map { $0.map(\.descrizione) }, "Revisione di \(scelta): il risultato ottenuto")
        }
    }

    /// I testi di una parte della revisione, dal suo codice al codice seguente.
    private func riquadro(_ id: String, fra codici: [String]) -> ArraySlice<String> {
        let testi = automa.elementi().map(\.testo)
        guard let inizio = testi.firstIndex(of: id) else { return [] }
        return testi[inizio..<(testi[inizio...].firstIndex { $0 != id && codici.contains($0) } ?? testi.endIndex)]
    }

    private func punti(_ voce: VocePunteggio) -> String {
        switch voce.stato {
        case .soddisfatto: return voce.massimo == 1 ? "1 punto verificato" : "\(voce.massimo) punti verificati"
        case .nonSoddisfatto: return "0 punti"
        case .daRivedere: return "da rivedere"
        }
    }

    private func ripassa(_ id: String) -> String { "Ripassa la lezione \(id.dropFirst()): \(corso.lezione(id)?.titolo ?? "?")" }

    /// Il punto che il programma non può decidere lo dichiara chi studia, che può anche ripensarci.
    func autovalutazioneInRevisione(_ attesa: Consegna, _ id: String) async throws {
        guard let punteggio = attesa.punteggio(id), let voce = punteggio.voci.first(where: \.inAttesa) else { throw Problema("In \(id) non c’è niente da rivedere") }
        // La scelta si fa con un clic, quindi deve stare nella finestra.
        try await automa.ridimensiona(altezza: 6000)
        for (scelta, parole, punti) in [("Sì", "1 punto dichiarato", 1), ("No", "0 punti, da autovalutazione", 0)] {
            try await automa.premi(scelta, esatta: true, ruolo: "AXRadioButton")
            await controlla(automa.mostra("\(voce.titolo): \(parole)") && automa.mostra("\(punteggio.totale + punti) su \(punteggio.massimo) punti"),
                            "Autovalutazione di \(id) con «\(scelta)»: \(parole)")
            await controlla(automa.mostra(", 1 dichiarato nell’autovalutazione.") == (punti == 1), "Il riepilogo distingue i punti dichiarati: «\(scelta)»")
        }
        try await automa.ridimensiona()
    }

    /// Con la domanda dell'autovalutazione la pagina resta larga quanto la finestra, e il pannello dei dati non esce dal bordo.
    func revisioneStretta() async throws {
        for larghezza in [1200, 900] as [CGFloat] {
            try await automa.ridimensiona(larghezza: larghezza, altezza: 5000)
            await controlla(automa.mostra("Confronta la tua risposta con la soluzione. Il requisito è soddisfatto?"), "La revisione chiede l’autovalutazione")
            try await fotografa("verifica-revisione-\(Int(larghezza))")
        }
        try await automa.ridimensiona()
    }

    /// Ogni collegamento di ripasso porta dove dice, e «Indietro» riporta alla revisione.
    func collegamentiDiRipasso(_ attesa: Consegna) async throws {
        let consiglio = materiale.valutazione.ripasso[attesa.prova] ?? "?", lezioni = attesa.ripasso(corso)
        await controlla(automa.mostraTutti([consiglio] + lezioni.map { "\($0.dropFirst()) \(corso.lezione($0)?.titolo ?? "?")" }), "La revisione dice che cosa ripassare")
        guard let esercizio = corso.lezioni.flatMap(\.esercizi).first(where: { consiglio.contains($0.id) }), let lezione = lezioni.last,
              let quiz = attesa.quiz.first(where: { !$0.giusta }) else { throw Problema("Nella revisione manca qualcosa da ripassare") }
        for (pulsante, editor) in [("Esercizio \(esercizio.id)", esercizio.id), ("\(lezione.dropFirst()) ", "X\(lezione.dropFirst())"),
                                   (ripassa(quiz.ripasso), "X\(quiz.ripasso.dropFirst())")] {
            try await automa.premi(pulsante)
            try await automa.attendi("«\(pulsante)» apre la lezione") { self.automa.editor(editor) != nil }
            if editor == esercizio.id {
                await controlla((30...70).contains(distanza(esercizio.id)), "Il collegamento porta proprio a \(esercizio.id): \(distanza(esercizio.id))")
            }
            try await automa.menu("Indietro")
            try await automa.attendi("«Indietro» riporta alla revisione") { self.automa.mostra("Da ripassare") }
        }
        await controlla(true, "I collegamenti di ripasso aprono lezioni ed esercizi")
    }
}
