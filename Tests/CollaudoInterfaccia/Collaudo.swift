import AppKit
import SQLForgeCore
import SQLForgeUI

/// Le parti del collaudo. Ognuna parte da un profilo vuoto e può girare insieme alle altre.
@MainActor
final class Collaudo {
    let automa: Automa
    let materiale: MaterialeCorso
    private(set) var riusciti = 0
    private(set) var falliti: [String] = []

    init(automa: Automa, materiale: MaterialeCorso) {
        self.automa = automa
        self.materiale = materiale
    }

    var corso: Corso { materiale.corso }

    /// Fotografa la pagina e controlla che ciò che si vede sia intero e risponda dove si vede.
    func fotografa(_ nome: String) async throws {
        await controlla(automa.areeSpostate.isEmpty, "\(nome): contenuto spostato \(automa.areeSpostate)")
        await controlla(automa.fuoriDaiLati.isEmpty, "\(nome): fuori dalla finestra \(automa.fuoriDaiLati)")
        func tagliati() -> [String] { automa.testiTagliati + automa.archiviSpezzati + automa.celleTagliate }
        await controlla(tagliati().isEmpty, "\(nome): testi tagliati \(tagliati())")
        try automa.fotografa(nome)
    }

    /// Lo stesso per una pagina con l'anteprima di stampa. PDFKit la disegna a pezzi, quando il documento è già pronto.
    private func fotografaAnteprima(_ nome: String, di altra: NSWindow? = nil) async throws {
        try await automa.attendi("\(nome): le pagine si vedono") {
            self.pdf.map { self.automa.disegnato($0.riquadro, in: altra ?? self.automa.finestra) } == true
        }
        if let altra { try automa.fotografa(nome, di: altra) } else { try await fotografa(nome) }
    }

    /// Lo stesso per una pagina lunga, che entra tutta in una finestra molto alta.
    func fotografaIntera(_ nome: String) async throws {
        try await automa.ridimensiona(altezza: 6000)
        try await fotografa(nome)
        try await automa.ridimensiona()
    }

    /// Su un Mac lento una parte della pagina può arrivare un attimo dopo: prima di dire che manca, si riguarda per un po'.
    func controlla(_ condizione: @autoclosure () -> Bool, _ descrizione: @autoclosure () -> String) async {
        let fine = Date().addingTimeInterval(3 * Automa.lentezza)
        while !condizione() {
            guard Date() < fine else {
                falliti.append(descrizione())
                return print("  ✗ \(falliti.last!)")
            }
            try? await automa.pausa(0.1)
        }
        riusciti += 1
    }

    func esegui(_ parte: String) async {
        do {
            switch parte {
            case "inizio": try await inizio()
            case "percorso": try await percorso()
            case "pratica": try await pratica()
            case "aiuti": try await aiuti()
            case "verifica": try await verifica()
            case "esame": try await esame()
            case "simulatore": try await simulatore()
            case "appunti": try await appunti()
            case "stampa": try await stampa()
            case "scrivi-e-chiudi": try await scriviEChiudi()
            case "ripresa": try await ripresa()
            case "contorno": try await contorno()
            case "stretta": try await stretta()
            default:
                let limiti = parte.split(separator: "-").compactMap { Int($0) }
                guard limiti.count == 2 else { throw Problema("Parte sconosciuta: \(parte)") }
                for lezione in corso.lezioni where (limiti[0]...limiti[1]).contains(lezione.numero) {
                    try await self.lezione(lezione)
                }
            }
        } catch {
            falliti.append(error.localizedDescription)
            print("  ✗ \(error.localizedDescription)")
            try? automa.fotografa("errore-\(parte)")
        }
        print("\(parte): \(riusciti) controlli riusciti, \(falliti.count) falliti")
    }

    // MARK: Primo avvio

    private func inizio() async throws {
        await controlla(automa.mostra("Impara SQL partendo da zero"), "Al primo avvio compare il benvenuto")
        await controlla(automa.pulsante("Leggi l’introduzione") != nil, "Il benvenuto propone l’introduzione")
        await controlla(automa.pulsante("Vai alla lezione 01").map { automa.aVideo($0, interamente: true) } == true,
                        "Il pulsante per L01 è visibile senza scorrere")
        try await fotografa("inizio-primo-avvio")

        try await automa.premi("Leggi l’introduzione")
        try await automa.attendi("si apre l’introduzione") { self.automa.mostra("Come studiare con questo corso") }
        for voce in corso.introduzione + corso.metodo {
            await controlla(automa.mostraTutti([voce.titolo, voce.testo]), "Introduzione: c’è «\(voce.titolo)» per intero")
        }
        let prodotti = materiale.scenario("negozio")?.tabella("prodotti")
        for riga in prodotti?.anteprima.prefix(3) ?? [] {
            await controlla(automa.mostraTutti(riga.map(\.descrizione)), "Introduzione: riga di prodotti \(riga[1].descrizione)")
        }
        try await fotografa("introduzione")
        try await automa.premi("Inizia dalla lezione 01")
        try await automa.attendi("si apre L01") { self.automa.editor("X01") != nil }
        await controlla(true, "Dall’introduzione si passa a L01")

        try await automa.apriSezione("Lezioni")
        try await automa.attendi("compare l’elenco") { self.automa.mostra("32 lezioni in 8 moduli") }
        await controlla(automa.pulsante("Riprendi") != nil, "L’elenco indica da dove riprendere")
        for modulo in corso.moduli {
            await controlla(automa.mostra(modulo.titolo) && automa.mostra(modulo.obiettivo), "Elenco: modulo \(modulo.numero) con obiettivo")
            for lezione in modulo.lezioni {
                await controlla(automa.pulsante("Lezione \(lezione.id.dropFirst()), \(lezione.titolo)") != nil, "Elenco: \(lezione.id)")
            }
        }
        try await fotografa("lezioni")
        try await automa.compila("Cerca nella teoria", "left join")
        await controlla(automa.mostra("Conservare le righe con LEFT JOIN") && !automa.mostra("La prima interrogazione"), "La ricerca trova le lezioni dalla teoria")
        try await fotografa("lezioni-ricerca")
        try await automa.compila("Cerca nella teoria", "")

        // Le altre sezioni si aprono tutte dalla barra laterale e mostrano i testi dei file.
        try await automa.apriSezione("Glossario")
        try await automa.attendi("si apre il glossario") { self.automa.mostra(self.corso.glossario[0].testo) }
        await controlla(automa.mostraTutti(corso.glossario.flatMap { [$0.titolo, $0.testo] }), "Glossario completo")
        try await fotografa("glossario")
        try await automa.apriSezione("Guida agli errori")
        try await automa.attendi("si apre la guida agli errori") { self.automa.mostra(self.corso.diagnosi[0].testo) }
        await controlla(automa.mostraTutti(corso.diagnosi.flatMap { [$0.titolo, $0.testo] }), "Guida agli errori completa")
        try await automa.apriSezione("Fonti")
        try await automa.attendi("si aprono le fonti") { self.automa.mostra(self.corso.fonti[0].nome) }
        await controlla(corso.fonti.allSatisfy { automa.mostra($0.nome) }, "Tutte le \(corso.fonti.count) fonti")
        try await fotografa("fonti")
        try await automa.apriSezione("Schede dei dati")
        try await automa.attendi("si aprono le schede") { self.automa.mostra("Che cosa contengono i tre archivi") }
        for scenario in materiale.scenari {
            try await automa.premi(scenario.titolo, esatta: true)
            try await automa.attendi("compare \(scenario.titolo)") { self.automa.mostra(scenario.regola) }
            await controlla(scenario.tabelle.allSatisfy { automa.mostra($0.significato) }, "Scheda \(scenario.titolo) completa")
            try await fotografa("scheda-\(scenario.database)")
        }
    }

    // MARK: Lezioni

    private func lezione(_ lezione: Lezione) async throws {
        let numero = lezione.id.dropFirst()
        try await automa.apriSezione("Lezioni")
        try await automa.premi("Lezione \(numero), \(lezione.titolo)")
        try await automa.attendi("si apre \(lezione.id)") { self.automa.editor(lezione.esempio.id) != nil }
        // La pagina si legge tutta insieme, per confrontare le posizioni. Se manca qualcosa lo dicono i controlli seguenti.
        let attesi = lezione.teoria + [lezione.esempio.spiegazione, lezione.attenzione] + lezione.esercizi.map(\.consegna)
        try? await automa.attendi("la pagina è completa") { self.automa.mostraTutti(attesi) }
        try await automa.pausa(0.25 * Automa.lentezza)

        let elementi = automa.elementi()
        func posizione(_ testo: String) -> Int? { elementi.firstIndex { $0.testo == testo } }
        let modulo = corso.modulo(dellaLezione: lezione.id)
        await controlla(posizione("\(numero)  \(lezione.titolo)") != nil, "\(lezione.id): titolo")
        await controlla(posizione("Obiettivo del modulo: \(modulo?.obiettivo ?? "")") != nil, "\(lezione.id): obiettivo del modulo")
        if let id = lezione.prerequisito {
            await controlla(automa.pulsante("Prerequisito: \(id.dropFirst())") != nil, "\(lezione.id): collegamento al prerequisito \(id)")
        }

        // Teoria completa, nell'ordine del file, a video e prima dell'esempio.
        guard let teoria = posizione("Teoria"), let esempio = posizione("Esempio guidato") else {
            throw Problema("\(lezione.id): mancano le sezioni Teoria o Esempio guidato")
        }
        let paragrafi = lezione.teoria.map(posizione)
        await controlla(paragrafi.allSatisfy { $0 != nil }, "\(lezione.id): tutti i \(lezione.teoria.count) paragrafi di teoria per intero")
        let indici = [teoria] + paragrafi.compactMap { $0 } + [esempio]
        await controlla(indici == indici.sorted(), "\(lezione.id): teoria in ordine e prima dell’esempio")
        let quote = indici.map { elementi[$0].riquadro.maxY }
        await controlla(quote == quote.sorted(by: >), "\(lezione.id): anche sullo schermo la teoria sta sopra l’esempio")
        await controlla(paragrafi.compactMap { $0 }.allSatisfy { automa.aVideo(elementi[$0], interamente: true) },
                        "\(lezione.id): la teoria si legge appena aperta la lezione")
        try await fotografa("\(lezione.id)-teoria")

        // Esempio, avvertenza ed esercizi, ciascuno con il proprio scenario.
        let scenario = materiale.scenario(lezione.esempio.database)?.titolo ?? ""
        await controlla(elementi[esempio...].first { $0.etichetta.hasPrefix("Scenario ") }?.etichetta == "Scenario \(scenario)",
                        "\(lezione.id): l’esempio indica lo scenario \(scenario)")
        await controlla(automa.editor(lezione.esempio.id)?.string == FormattatoreSQL.formatta(lezione.esempio.sql), "\(lezione.id): SQL dell’esempio")
        await controlla(posizione(lezione.esempio.spiegazione) != nil, "\(lezione.id): spiegazione dell’esempio")
        guard let attenzione = posizione(lezione.attenzione), attenzione > esempio else {
            throw Problema("\(lezione.id): manca l’avvertenza dopo l’esempio")
        }
        var precedente = attenzione
        for (indice, esercizio) in lezione.esercizi.enumerated() {
            guard let consegna = posizione(esercizio.consegna), consegna > precedente else {
                throw Problema("\(esercizio.id): consegna assente o fuori ordine")
            }
            precedente = consegna
            let nome = materiale.scenario(esercizio.database)?.titolo ?? ""
            let etichetta = elementi[..<consegna].last { $0.etichetta.hasPrefix("Scenario ") }?.etichetta
            await controlla(etichetta == "Scenario \(nome)", "\(esercizio.id): scenario \(nome)")
            await controlla(automa.editor(esercizio.id)?.string == "", "\(esercizio.id): editor inizialmente vuoto")
            // Raggiungibile davvero: il pulsante in alto porta l'esercizio a video.
            try await automa.premi("Vai a Esercizio \(indice + 1)")
            try await automa.pausa(0.3)
            await controlla(automa.elementi().first { $0.testo == esercizio.consegna }.map { automa.aVideo($0) } == true, "\(esercizio.id): raggiungibile")
            for pulsante in ["Esegui", "Verifica", "Ripristina i dati", "Suggerimento", "Soluzione commentata"] {
                await controlla(automa.pulsante(pulsante, dopo: esercizio.consegna) != nil, "\(esercizio.id): pulsante «\(pulsante)»")
            }
        }
        try await fotografa("\(lezione.id)-esercizi")

        // L'esempio eseguito davvero deve dare il risultato di riferimento.
        try await automa.premi("Vai a Esempio")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("\(lezione.id): risultato dell’esempio", entro: 12) {
            self.automa.pulsante("Interrompi") == nil && (self.automa.mostra("Il tuo risultato") || self.automa.mostra("Istruzione 1"))
        }
        await controlla(!automa.mostra("SQLite:"), "\(lezione.id): l’esempio non dà errori")
        await controlla(griglie.map(\.numberOfRows) == lezione.esempio.atteso.letture.map(\.righe.count),
                        "\(lezione.id): righe ottenute \(griglie.map(\.numberOfRows))")
        if lezione.esempio.controllo != nil {
            try await automa.premi("Esegui il controllo")
            try await automa.attendi("\(lezione.id): esito del controllo") { self.automa.mostra("Il tuo controllo") }
            // Il testo di un piano cambia con la versione di SQLite: lì si confrontano le colonne dell'indice.
            let confronto = lezione.esempio.atteso.controlloStabile.map { "lette con \($0)." } ?? "Controllo di riferimento"
            await controlla(automa.mostra(confronto), "\(lezione.id): accanto al proprio controllo c’è quello con cui confrontarlo")
        }
        try await fotografa("\(lezione.id)-esempio")

        // Restringendo la finestra le righe vanno a capo, e l'editor cresce con loro.
        automa.finestra.setContentSize(NSSize(width: 900, height: 600))
        try await automa.pausa(0.25)
        await controlla(tuttoVisibile(lezione.esempio.id), "\(lezione.id): in una finestra ristretta l’esempio si legge per intero")
        automa.finestra.setContentSize(NSSize(width: 1280, height: 820))
        try await automa.pausa(0.15)
    }

    /// Vero se l'editor è alto quanto il suo testo.
    private func tuttoVisibile(_ id: String) -> Bool {
        guard let editor = automa.editor(id), let area = editor.enclosingScrollView else { return false }
        return editor.frame.height <= area.contentSize.height + 1
    }

    // MARK: Pratica

    func celle(_ griglia: NSTableView) -> [[String]] {
        (0..<griglia.numberOfRows).map { riga in
            (0..<griglia.numberOfColumns).map { colonna in
                (griglia.view(atColumn: colonna, row: riga, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue ?? ""
            }
        }
    }

    var griglie: [NSTableView] { automa.viste(NSTableView.self).filter { !($0 is NSOutlineView) } }

    /// Le celle della prima tabella di risultati.
    var primeCelle: [[String]] { griglie.first.map(celle) ?? [] }

    /// Quanto spazio resta fra la barra della lezione e l'inizio di un esercizio.
    func distanza(_ esercizio: String) -> CGFloat {
        let barra = automa.pulsante("Vai a Esercizio \(esercizio.suffix(1))")?.riquadro.minY ?? 0
        return barra - (automa.elementi().first { $0.testo == esercizio }?.riquadro.maxY ?? 0)
    }

    func apri(_ id: String) async throws {
        guard let lezione = corso.lezione(id) else { throw Problema("Lezione \(id) assente") }
        try await automa.apriSezione("Lezioni")
        try await automa.premi("Lezione \(id.dropFirst()), \(lezione.titolo)")
        try await automa.attendi("si apre \(id)") { self.automa.editor(lezione.esempio.id) != nil }
    }

    private func pratica() async throws {
        try await apri("L01")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("risultato di X01") { self.griglie.first?.numberOfRows == 10 }
        await controlla(primeCelle.contains(["Penna", "40"]), "X01: 10 righe, fra cui Penna con 40 pezzi")
        await controlla(griglie.first?.tableColumns.map(\.title) == ["nome", "scorte"], "X01: nomi delle colonne")
        await controlla(automa.mostra("10 righe, 2 colonne"), "X01: numero di righe e colonne")

        // Esempio modificato: riferimento separato e testo originale recuperabile.
        try await automa.scrivi("SELECT nome FROM prodotti WHERE scorte = 0;", in: "X01")
        try await automa.attendi("compare «Ripristina il testo originale»") { self.automa.pulsante("Ripristina il testo originale") != nil }
        await controlla(automa.mostra("Il risultato di riferimento qui sotto è quello del testo originale"), "Esempio modificato: il riferimento resta separato")
        try await fotografa("esempio-modificato")
        try await automa.premi("Ripristina il testo originale")
        await controlla(automa.editor("X01")?.string == FormattatoreSQL.formatta(corso.lezioni[0].esempio.sql), "Esempio: testo originale ripristinato")

        // E01.1 con la scorciatoia da tastiera, poi la verifica.
        try await automa.scrivi("SELECT nome FROM prodotti;", in: "E01.1")
        try await automa.tasto("\r", codice: 36, .command)
        try await automa.attendi("risultato di E01.1") { self.griglie.contains { $0.numberOfColumns == 1 && $0.numberOfRows == 10 } }
        await controlla(true, "E01.1: ⌘↩ esegue e mostra 10 nomi")
        await controlla(!automa.mostra("Risposta corretta"), "«Esegui» non corregge")
        try await automa.tasto("\r", codice: 36, [.command, .shift])
        try await automa.attendi("E01.1 corretta") { self.automa.mostra("Risposta corretta") }
        await controlla(automa.mostra("Svolto in autonomia"), "E01.1: registrato come svolto in autonomia")
        try await fotografa("esercizio-corretto")

        // Un errore SQL: spiegazione in italiano, messaggio di SQLite, testo conservato.
        let sbagliata = "SELECT id, nome, cità FROM clienti;"
        try await automa.scrivi(sbagliata, in: "E01.2")
        try await automa.premi("Esegui", dopo: corso.lezioni[0].esercizi[1].consegna)
        try await automa.attendi("spiegazione dell’errore") { self.automa.mostra("no such column: cità") }
        await controlla(automa.editor("E01.2")?.string == sbagliata, "Dopo un errore il testo resta nell’editor")
        await controlla(automa.mostra("Confronta il campo con la scheda."), "L’errore usa la guida del corso")
        try await automa.premi("Verifica", dopo: corso.lezioni[0].esercizi[1].consegna, esatta: true)
        try await automa.attendi("errore nella verifica") { self.automa.mostra("Forse cercavi citta. Messaggio di SQLite: no such column: cità.") }
        await controlla(true, "Anche «Verifica» spiega l’errore in italiano e riporta il messaggio di SQLite")
        try await automa.premi("Vai a Esercizio 2")
        try await automa.pausa(0.3)
        await controlla((30...70).contains(distanza("E01.2")), "Il salto lascia un po’ di spazio sopra l’esercizio: \(distanza("E01.2"))")
        try await fotografa("errore-sql")

        // Risposta sbagliata: la verifica spiega che cosa manca.
        try await automa.scrivi("SELECT nome, citta FROM clienti;", in: "E01.2")
        await controlla(automa.mostra("Hai cambiato il testo dopo questa esecuzione."), "Un risultato superato viene segnalato")
        try await automa.premi("Verifica", dopo: corso.lezioni[0].esercizi[1].consegna, esatta: true)
        // «Non ancora» è già a video dalla verifica precedente: cambia soltanto il motivo.
        try await automa.attendi("la verifica toglie l’errore del comando precedente") { !self.automa.mostra("no such column: cità") }
        await controlla(automa.mostra("Non ancora"), "E01.2 respinta")
        try await fotografa("esercizio-non-corretto")

        // Un comando che funziona ma non fa ciò che sembra: lo dice un consiglio sotto il risultato.
        try await automa.scrivi("SELECT nome citta FROM clienti;", in: "E01.2")
        try await automa.premi("Esegui", dopo: corso.lezioni[0].esercizi[1].consegna)
        try await automa.attendi("consiglio sulla virgola") { self.automa.mostra("Senza una virgola davanti, citta dà soltanto un titolo") }
        await controlla(automa.mostra("8 righe, 1 colonna"), "Il consiglio accompagna il risultato")
        try await fotografa("esercizio-consiglio")

        // E01.3 passa alla biblioteca, anche nella scheda dei dati.
        try await automa.scrivi("SELECT titolo, anno FROM libri;", in: "E01.3")
        try await automa.premi("Esegui", dopo: corso.lezioni[0].esercizi[2].consegna)
        try await automa.attendi("risultato di E01.3") { self.griglie.contains { $0.numberOfRows == 8 && $0.numberOfColumns == 2 } }
        await controlla(automa.mostra("Segui libri e lettori."), "La scheda dei dati passa alla Biblioteca")
        try await automa.premi("Verifica", dopo: corso.lezioni[0].esercizi[2].consegna, esatta: true)
        try await automa.attendi("lezione completata") { self.automa.mostra("Lezione completata") }
        await controlla(true, "Con 2 esercizi su 3 la lezione risulta completata")
        try await fotografa("lezione-completata")
        await controlla(automa.pulsante("02  Nomi e valori distinti") != nil, "Alla fine si passa alla lezione successiva")
        try await editorIndipendenti()
        try await esempiDiSeguito()
    }

    /// Negli esempi ogni comando continua dal precedente: le lezioni chiedono di ripetere una modifica e di leggere la vista appena creata.
    private func esempiDiSeguito() async throws {
        try await apri("L26")
        for _ in 1...2 { try await automa.premi("Esegui", dopo: "Esempio guidato") }
        try await automa.premi("Esegui il controllo")
        try await automa.attendi("controllo di X26") { !self.griglie.isEmpty }
        await controlla(primeCelle == [["1", "50"]], "X26: due esecuzioni di seguito portano la Penna a 50 pezzi, non \(primeCelle)")
        try await apri("L30")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("vista creata") { self.automa.mostra("Vista creata.") }
        try await automa.scrivi("SELECT * FROM aperti ORDER BY priorita, id;", in: "X30")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("lettura della vista") { !self.griglie.isEmpty }
        await controlla(griglie.first?.numberOfRows == 7, "X30: la vista appena creata si legge con il comando seguente")
    }

    /// In una lezione gli editor sono quattro: annullare o scrivere un nome riguarda solo quello in uso.
    private func editorIndipendenti() async throws {
        guard let primo = automa.editor("E01.1"), let terzo = automa.editor("E01.3") else { throw Problema("Mancano gli editor") }
        let scritti = (primo.string, terzo.string)
        terzo.window?.makeFirstResponder(terzo)
        terzo.breakUndoCoalescing()
        terzo.insertText("SELECT 1;", replacementRange: NSRange(location: 0, length: (terzo.string as NSString).length))
        for _ in 0..<6 {
            automa.annulla()
            try await automa.pausa(0.05)
        }
        await controlla(terzo.string != "SELECT 1;" && primo.string == scritti.0,
                        "⌘Z agisce solo sull’editor in uso: \(terzo.string) / \(primo.string)")
        try await automa.scrivi(scritti.1, in: "E01.3")

        // L'editor in uso è il terzo: se non si vede, un nome della scheda non ci finisce di nascosto.
        try await automa.premi("Vai a Esercizio 3")
        try await automa.pausa(0.3)
        try await automa.premi("Scrivi titolo nell’editor")
        await controlla(terzo.string == scritti.1 + " titolo", "Un nome della scheda si scrive nell’editor in uso: \(terzo.string)")
        try await automa.premi("Vai a Teoria")
        try await automa.pausa(0.3)
        try await automa.premi("Scrivi titolo nell’editor")
        try await automa.attendi("avviso") { self.automa.finestra.attachedSheet != nil }
        automa.nascondi(automa.finestra.attachedSheet)
        await controlla(automa.elementi(in: automa.finestra.attachedSheet).contains { $0.testo.hasPrefix("Fai clic nell’editor") },
                        "Se l’editor in uso non si vede, l’app chiede dove scrivere")
        await controlla(terzo.string == scritti.1 + " titolo", "Un editor fuori vista non cambia")
        try await premiNelDialogo("Va bene")
        try await automa.attendi("l’avviso si chiude") { self.automa.finestra.attachedSheet == nil }

        // Una transazione aperta nell'esempio prosegue con il comando seguente.
        try await automa.scrivi("BEGIN; UPDATE prodotti SET scorte = 0;", in: "X01")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("transazione aperta") { self.automa.mostra("Transazione aperta: chiudila") }
        try await automa.scrivi("ROLLBACK; SELECT SUM(scorte) > 0 AS ci_sono FROM prodotti;", in: "X01")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("transazione annullata") { self.automa.mostra("Le modifiche sono annullate.") }
        await controlla(!automa.mostra("Nessuna transazione aperta"), "Nell’esempio si può chiudere una transazione con un secondo comando")
    }

    private func aiuti() async throws {
        // Dati modificati, ripristino e transazione aperta.
        try await apri("L27")
        let lezione = corso.lezione("L27")!, primo = lezione.esercizi[0]
        await controlla(automa.pulsante("Suggerimento", dopo: primo.consegna)?.attivo == false, "Il suggerimento è chiuso prima di un tentativo")
        await controlla(automa.pulsante("Soluzione commentata", dopo: primo.consegna)?.attivo == false, "La soluzione è chiusa prima del suggerimento")
        let tabella = materiale.scenario(primo.database)!.tabelle.last!.nome
        try await automa.scrivi("BEGIN; SELECT COUNT(*) FROM \(tabella);", in: primo.id)
        try await automa.premi("Esegui", dopo: primo.consegna)
        try await automa.attendi("transazione aperta") { self.automa.mostra("Transazione aperta: chiudila") }
        await controlla(true, "Una transazione aperta viene segnalata")
        try await automa.premi("Ripristina i dati", dopo: primo.consegna)
        try await automa.attendi("transazione chiusa") { !self.automa.mostra("Transazione aperta: chiudila") }
        await controlla(automa.editor(primo.id)?.string.isEmpty == false, "Il ripristino dei dati conserva il testo")

        try await automa.premi("Suggerimento", dopo: primo.consegna)
        try await automa.attendi("compare il suggerimento") { self.automa.mostra(primo.suggerimento) }
        await controlla(true, "Il suggerimento si apre su richiesta")
        try await automa.premi("Vai a Esercizio 1")
        try await automa.premi("Soluzione commentata", dopo: primo.consegna)
        try await automa.attendi("richiesta di conferma") { self.dialogo != nil }
        try await premiNelDialogo("Apri la soluzione")
        try await automa.attendi("compare la soluzione") { self.automa.mostra("Va bene anche una query scritta in modo diverso") }
        await controlla(automa.mostra("Esito sui dati iniziali"), "La soluzione mostra gli esiti")
        try await fotografa("soluzione-commentata")
        try await automa.premi("Ripeti su dati diversi", dopo: primo.consegna)
        try await automa.attendi("nuovo ciclo") { self.automa.mostra("Stai lavorando su dati diversi") }
        await controlla(automa.editor(primo.id)?.string == "", "La ripetizione riparte dal foglio bianco")
        await controlla(!automa.mostra("Va bene anche una query scritta in modo diverso"), "La ripetizione richiude la soluzione")
        await controlla(automa.mostra("tornano visibili quando risolvi l’esercizio"), "Ripetendo, i testi scritti dopo la soluzione restano chiusi")
        try await fotografa("ripetizione")
        let giusta = Revisore(materiale, correttore: Correttore(materiale)).soluzione(esercizio: primo.id)!.sqlImpaginato
        try await automa.scrivi(giusta, in: primo.id)
        try await automa.premi("Verifica", dopo: primo.consegna, esatta: true)
        try await automa.attendi("ripetizione corretta") { self.automa.mostra("Risposta corretta") }
        await controlla(automa.mostra("Svolto in autonomia"), "La ripetizione riuscita conta come svolta in autonomia")
        try await automa.premi("Le tue risposte precedenti", dopo: primo.consegna)
        try await automa.attendi("compaiono le risposte precedenti") { self.automa.mostra("Mai verificata") }
        await controlla(automa.mostra("BEGIN; SELECT COUNT(*) FROM \(tabella);"), "Il testo tolto dall’editor si può rileggere e copiare")
        try await fotografa("risposte-precedenti")

        // L'esito in arrivo riguarda la risposta di adesso: ricominciando finirebbe nel ciclo nuovo.
        let lenta = "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 2000000) SELECT COUNT(*) FROM n;"
        try await automa.scrivi(lenta, in: primo.id)
        try await automa.premi("Verifica", dopo: primo.consegna, esatta: true)
        try await automa.attendi("«Ripeti» aspetta l’esito") { self.automa.pulsante("Ripeti su dati diversi", dopo: primo.consegna)?.attivo == false }
        try await automa.attendi("la verifica finisce", entro: 20) { self.automa.pulsante("Ripeti su dati diversi", dopo: primo.consegna)?.attivo == true }
        await controlla(true, "Durante una verifica non si può ricominciare l’esercizio")

        // Query senza fine: si può interrompere e l'app resta reattiva.
        try await automa.premi("Vai a Esercizio 2")
        let secondo = lezione.esercizi[1]
        try await automa.scrivi("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT COUNT(*) FROM n;", in: secondo.id)
        try await automa.premi("Esegui", dopo: secondo.consegna)
        try await automa.attendi("compare «Interrompi»") { self.automa.pulsante("Interrompi") != nil }
        let inizio = Date()
        try await automa.premi("Interrompi")
        try await automa.attendi("la query si ferma", entro: 3) { self.automa.pulsante("Interrompi") == nil }
        let attesa = Date().timeIntervalSince(inizio)
        await controlla(attesa < 2 * Automa.lentezza, "Una query senza fine si interrompe subito: \(attesa) secondi")
        try await fotografa("query-interrotta")
    }

    // MARK: Verifiche ed esame

    /// La cartella dei dati di questa prova.
    private var cartellaDati: URL { URL(fileURLWithPath: String(cString: getenv("SQLFORGE_DATI"))) }

    /// La finestra di conferma agganciata a quella principale.
    var dialogo: NSWindow? { automa.finestra.attachedSheet ?? NSApp.windows.first { $0.isVisible && $0 is NSPanel && $0 !== automa.finestra && $0.sheetParent != nil } }

    /// Chiude il foglio aperto sopra la finestra con il suo pulsante «Chiudi».
    private func chiudiFoglio() async throws {
        var chiudi: Elemento?
        try await automa.attendi("nel foglio c’è «Chiudi»") {
            chiudi = self.automa.finestra.attachedSheet.flatMap { self.automa.elementi(in: $0).first { $0.ruolo == "AXButton" && $0.testo == "Chiudi" } }
            return chiudi != nil
        }
        _ = (chiudi?.oggetto as AnyObject?)?.accessibilityPerformPress?()
        try await automa.attendi("il foglio si chiude") { self.automa.finestra.attachedSheet == nil }
        try await automa.pausa(0.2)
    }

    func premiNelDialogo(_ titolo: String, _ dialogo: NSWindow? = nil) async throws {
        func cerca(_ vista: NSView) -> NSButton? {
            if let pulsante = vista as? NSButton, pulsante.title == titolo { return pulsante }
            return vista.subviews.lazy.compactMap(cerca).first
        }
        var pulsante: NSButton?
        try await automa.attendi("nella conferma c’è «\(titolo)»") {
            let finestra = dialogo ?? self.dialogo
            self.automa.nascondi(finestra)
            pulsante = finestra?.contentView.flatMap(cerca)
            return pulsante != nil
        }
        pulsante?.performClick(nil)
    }

    private func verifica() async throws {
        let modulo = corso.moduli[0]
        try await automa.apriSezione("Verifiche")
        try await automa.attendi("elenco delle verifiche") { self.automa.mostra("Una per modulo") }
        await controlla(corso.moduli.allSatisfy { automa.pulsante("Verifica del modulo \($0.numero), \($0.titolo)") != nil }, "Otto verifiche in elenco")
        try await fotografa("verifiche")
        try await automa.premi("Verifica del modulo 1, \(modulo.titolo)")
        try await automa.attendi("presentazione") { self.automa.pulsante("Inizia la verifica") != nil }
        try await fotografa("verifica-presentazione")
        try await automa.premi("Inizia la verifica")
        try await automa.attendi("foglio della verifica") { self.automa.editor("T1.1") != nil }
        for quiz in modulo.quiz {
            await controlla(automa.mostra(quiz.domanda), "\(quiz.id): domanda")
            await controlla(quiz.lettere.allSatisfy { automa.pulsante("Risposta \($0): \(quiz.opzioni[$0]!)") != nil }, "\(quiz.id): opzioni")
        }
        for vietato in ["Suggerimento", "Soluzione", "Verifica "] {
            await controlla(automa.pulsante(vietato) == nil, "Durante la prova non c’è «\(vietato)»")
        }
        // Le stesse risposte per tutte: alcune giuste, altre no. Le prove SQL sono una giusta e una con un errore.
        for quiz in modulo.quiz { try await automa.premi("Risposta A: \(quiz.opzioni["A"]!)") }
        try await automa.scrivi("SELECT titolo anno FROM libri;", in: "T1.1")
        try await automa.premi("Esegui", dopo: modulo.prova[0].consegna)
        try await automa.attendi("primo risultato di T1.1") { self.griglie.first?.numberOfColumns == 1 }
        await controlla(!automa.mostra("Senza una virgola davanti"), "Durante la prova «Esegui» non dà consigli")
        // Una colonna di troppo: la sequenza resta da giudicare a chi studia.
        let risposte = ["T1.1": "SELECT id, titolo, anno FROM libri WHERE anno >= 2020 ORDER BY anno, id;", "T1.2": "SELECT DISTINCT cita FROM clienti;"]
        try await automa.scrivi(risposte["T1.1"]!, in: "T1.1")
        try await automa.premi("Esegui", dopo: modulo.prova[0].consegna)
        try await automa.attendi("risultato di T1.1") { self.griglie.first?.numberOfColumns == 3 }
        await controlla(!automa.mostra("Risposta corretta"), "Durante la prova «Esegui» non dà giudizi")
        try await automa.scrivi(risposte["T1.2"]!, in: "T1.2")
        try await fotografa("verifica-in-corso")
        try await consegna()
        await controlla(automa.mostra("Non superata"), "La verifica incompleta non è superata")
        await controlla(automa.mostra("Almeno 8 punti su 10") && automa.mostra("Almeno 2 su 3 in T1.1"), "La revisione elenca i requisiti")
        await controlla(automa.mostra("Da ripassare"), "La revisione indica le lezioni da ripassare")
        await controlla(automa.mostra("La tua risposta"), "La revisione mostra le risposte date")
        await controlla(automa.testi.filter { $0.testo == "Colonna non trovata" }.count == 1, "La revisione spiega l’errore, una volta sola")
        try await fotografa("verifica-revisione")
        try await fotografaIntera("verifica-revisione-intera")
        let attesa = try revisore.correggi(modulo: modulo, quiz: Dictionary(uniqueKeysWithValues: modulo.quiz.map { ($0.id, "A") }), sql: risposte)
        try await controllaRevisione(attesa, risultatoDi: "T1.1")
        try await revisioneStretta()
        try await collegamentiDiRipasso(attesa)
        try await automa.premi("Ripeti la verifica")
        try await automa.attendi("nuovo foglio") { self.automa.editor("T1.1")?.string == "" }
        await controlla(true, "La verifica si può ripetere da un foglio bianco")

        for quiz in modulo.quiz {
            let giusta = chiavi[quiz.id]?["corretta"] as? String ?? ""
            try await automa.premi("Risposta \(giusta): \(quiz.opzioni[giusta] ?? "")")
        }
        for prova in modulo.prova { try await automa.scrivi(soluzione(prova.id), in: prova.id) }
        try await consegna()
        await controlla(automa.mostra("10 punti verificati dal programma.") && automa.mostra("Superata"), "Con le risposte giuste la verifica è superata, 10 su 10")
        try await automa.apriSezione("Verifiche")
        try await automa.attendi("esito in elenco") { self.automa.mostra("Superata, 10 su 10") }
        await controlla(true, "L’elenco riporta l’esito migliore")
    }

    /// Le soluzioni lette dal file del corso: l'app non le mostra prima della consegna.
    lazy var chiavi: [String: [String: Any]] = {
        guard let cartella = ModelloApp.cartellaMateriali,
              let dati = try? Data(contentsOf: cartella.appendingPathComponent("contenuti/soluzioni.json")) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: dati)) as? [String: [String: Any]] ?? [:]
    }()

    func soluzione(_ id: String) -> String { chiavi[id]?["sql"] as? String ?? "" }

    func consegna() async throws {
        try await automa.premi("Consegna", esatta: true)
        try await automa.attendi("conferma della consegna") { self.dialogo != nil }
        try await premiNelDialogo("Consegna")
        try await automa.attendi("revisione", entro: 40) { self.automa.mostra("punti verificati dal programma") }
        try await automa.pausa(0.4)
    }

    private func esame() async throws {
        try await automa.apriSezione("Esame finale")
        try await automa.attendi("presentazione dell’esame") { self.automa.pulsante("Inizia l’esame") != nil }
        await controlla(corso.esame.criteri.allSatisfy { automa.mostra($0.testo) }, "L’esame mostra i criteri")
        await controlla(automa.mostra("90 minuti, indicativi"), "La durata è indicativa")
        try await fotografa("esame-presentazione")
        try await automa.premi("Inizia l’esame")
        try await automa.attendi("compiti dell’esame") { self.automa.editor("F8") != nil }
        await controlla(corso.esame.prove.allSatisfy { automa.mostra($0.consegna) && automa.editor($0.id) != nil }, "Otto compiti con il loro editor")
        await controlla(corso.esame.prove.allSatisfy { prova in
            materiale.valutazione.controlliEsame[prova.id].map { !automa.mostra($0) } ?? true
        }, "I controlli dell’esame restano nascosti fino alla consegna")
        // F6 senza ROLLBACK: il database torna com'era solo in apparenza.
        let confermato = """
            BEGIN;
            UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            COMMIT;
            """
        try await automa.scrivi(confermato, in: "F6")
        try await automa.premi("Esegui", dopo: corso.esame.prove[5].consegna)
        try await automa.attendi("risultato di F6") { !self.griglie.isEmpty }
        await controlla(primeCelle == [["9", "5"]], "F6: durante la transazione il ticket 9 ha il tecnico 5")
        try await fotografa("esame-in-corso")
        // F3 arrotonda senza ROUND, quindi un punto lo decide chi studia. F7 crea anche una tabella che nessuno ha chiesto.
        let risposte = ["F1": soluzione("F1"), "F6": confermato, "F7": soluzione("F7") + " CREATE TABLE altra (testo TEXT);", "F3": """
            SELECT area, COUNT(*) AS n, COUNT(*) - COUNT(chiusura) AS aperte,
                   CAST(1000.0 * (COUNT(*) - COUNT(chiusura)) / COUNT(*) + 0.5 AS INTEGER) / 10.0 AS pct
            FROM ticket WHERE apertura >= '2026-02-01' AND apertura < '2026-03-01' GROUP BY area;
            """]
        for (id, risposta) in risposte where id != "F6" { try await automa.scrivi(risposta, in: id) }
        let frase = "Una riga è un ticket urgente ancora aperto."
        try await automa.compila("La tua spiegazione", frase)
        try await consegna()
        // F1 vale 5 punti e F3 4. F6 ne conserva 3: tabella, condizioni e seconda serie, dove il ticket è già assegnato e nulla cambia.
        await controlla(automa.mostra("Non superato") && automa.mostra("12 punti verificati dal programma. 1 in attesa"), "F1 giusto, F3 da rivedere, F6 confermato: 12 punti, non superato")
        await controlla(automa.mostra("ROLLBACK eseguito davvero in F6: non raggiunto"), "Senza ROLLBACK il requisito di F6 manca")
        await controlla(automa.mostra(materiale.valutazione.controlliEsame["F6"]!), "Dopo la consegna compaiono i controlli dell’esame")
        try await fotografa("esame-revisione")
        try await fotografaIntera("esame-revisione-intera")
        let attesa = try revisore.correggiEsame(sql: risposte, frasi: ["F1": frase])
        try await controllaRevisione(attesa, risultatoDi: "F3")
        try await autovalutazioneInRevisione(attesa, "F3")

        // Si ripetono solo i compiti deboli, poi l'esame riesce e si stampa.
        try await automa.premi("Ripeti i compiti deboli")
        try await automa.attendi("foglio con i compiti deboli") { self.automa.editor("F1") != nil }
        await controlla(automa.editor("F1")?.string == soluzione("F1") && automa.editor("F6")?.string == "", "Restano solo le risposte a punteggio pieno")
        for prova in corso.esame.prove.dropFirst() { try await automa.scrivi(soluzione(prova.id), in: prova.id) }
        try await consegna()
        await controlla(automa.mostra("40 punti verificati dal programma.") && automa.mostra("Superato"), "Con le risposte giuste l’esame è superato, 40 su 40")
        try await fotografa("esame-superato")
        try await automa.menu("Stampa…")
        try await automa.attendi("anteprima della revisione") { self.pdf?.contains("Punti: 40 su 40") == true }
        automa.nascondi(automa.finestra.attachedSheet)
        try pagine("pagine-revisione")
        try await chiudiFoglio()
    }

    // MARK: Contorno e finestra piccola

    /// Impostazioni, controllo dell'installazione e scorciatoie di navigazione.
    private func contorno() async throws {
        let menu = NSApp.mainMenu?.items.map(\.title) ?? []
        // Fuori dal pacchetto dell'app, macOS traduce i propri menu nella lingua del Mac.
        let inItaliano = Bundle.main.localizations.contains("it")
        await controlla(!inItaliano || menu == ["SQLForge", "File", "Modifica", "Vista", "Vai", "SQL", "Finestra", "Aiuto"],
                        "I menu dell’app sono in italiano: \(menu)")
        let trova = automa.voce("f")
        await controlla(trova.map { !inItaliano || $0.title.hasPrefix("Trova") } == true, "⌘F cerca nel testo: \(trova?.title ?? "manca")")
        await controlla(automa.voce("v")?.action == #selector(NSText.paste(_:)), "⌘V incolla")
        try await automa.menu("Controlla l’installazione…")
        try await automa.attendi("foglio del controllo") { self.automa.finestra.attachedSheet != nil }
        automa.nascondi(automa.finestra.attachedSheet)
        try await automa.attendi("fine del controllo", entro: 40) {
            self.automa.finestra.attachedSheet.map { self.automa.elementi(in: $0).contains { $0.testo == "Tutti i controlli sono riusciti" } } == true
        }
        await controlla(true, "Il controllo dell’installazione riesce anche dalla finestra")
        if let foglio = automa.finestra.attachedSheet { try automa.fotografa("controllo-installazione", di: foglio) }
        try await chiudiFoglio()

        let prima = Set(NSApp.windows.map(ObjectIdentifier.init))
        try await automa.menu("Impostazioni…", "Settings…")
        var impostazioni: NSWindow?
        try await automa.attendi("finestra delle impostazioni") {
            impostazioni = NSApp.windows.first { !prima.contains(ObjectIdentifier($0)) && $0.styleMask.contains(.titled) }
            automa.nascondi(impostazioni)
            return impostazioni != nil
        }
        try await automa.pausa(0.5)
        if let impostazioni {
            await controlla(automa.elementi(in: impostazioni).contains { $0.testo == "Azzera i progressi…" }, "Le impostazioni permettono di azzerare i progressi")
            try automa.fotografa("impostazioni", di: impostazioni)
            impostazioni.close()
        }

        for (voce, atteso) in [("Lezioni", "32 lezioni in 8 moduli"), ("Schede dei dati", "Che cosa contengono i tre archivi"), ("Inizio", "Impara SQL partendo da zero")] {
            try await automa.menu(voce)
            try await automa.attendi("il menu apre \(voce)") { self.automa.mostra(atteso) }
        }
        await controlla(true, "Il menu Vai apre le sezioni")
        try await automa.menu("Indietro")
        try await automa.attendi("ritorno alle schede") { self.automa.mostra("Che cosa contengono i tre archivi") }
        await controlla(true, "«Indietro» riporta alla pagina precedente")
    }

    /// Alla dimensione minima i comandi restano interi e raggiungibili.
    private func stretta() async throws {
        automa.finestra.setContentSize(NSSize(width: 900, height: 600))
        try await automa.pausa(0.5)
        func difettosi(_ pulsanti: [String], dopo inizio: String?) -> [String] {
            pulsanti.filter { nome in
                guard let pulsante = automa.pulsante(nome, dopo: inizio), automa.aVideo(pulsante, interamente: true) else { return true }
                // Le voci della lezione si abbreviano: «Vai a Esercizio 1» diventa «1».
                let scritta = nome == "Lezioni" ? "" : nome.replacingOccurrences(of: "Vai a ", with: "").replacingOccurrences(of: "Esercizio ", with: "")
                return !automa.intero(pulsante, scritta: scritta)
            }
        }
        func interi(_ pulsanti: [String], dopo inizio: String? = nil, _ dove: String) async {
            await controlla(difettosi(pulsanti, dopo: inizio).isEmpty, "\(dove) in piccolo: fuori vista o tagliati \(difettosi(pulsanti, dopo: inizio))")
        }
        await interi(["Inizio", "Fonti", "Vai alla lezione 01"], "Inizio")
        try await fotografa("piccola-inizio")
        try await apri("L05")
        await interi(["Lezioni", "Vai a Teoria", "Vai a Esempio", "Vai a Attenzione", "Vai a Esercizio 1", "Vai a Esercizio 2", "Vai a Esercizio 3"], "Lezione")
        try await automa.premi("Vai a Esercizio 1")
        try await automa.pausa(0.3)
        await interi(["Esegui", "Verifica"], dopo: corso.lezione("L05")!.esercizi[0].consegna, "Esercizio")
        try await fotografa("piccola-esercizio")
        try await frasiLunghe()
        for (sezione, pulsanti) in [("Simulatore SQL", ["Esegui", "Impagina", "Cronologia"]), ("Appunti", ["Nuovo"]), ("Stampa", ["Salva come PDF", "Stampa"]),
                                    ("Schede dei dati", ["Negozio"]), ("Verifiche", []), ("Esame finale", [])] {
            try await automa.apriSezione(sezione)
            try await automa.pausa(0.7)
            await interi(pulsanti, sezione)
            try await fotografa("piccola-\(sezione.lowercased().replacingOccurrences(of: " ", with: "-"))")
        }
    }

    /// Le frasi più lunghe vanno a capo e l'editor resta alto quanto la risposta, anche quando sotto compaiono altri testi.
    private func frasiLunghe() async throws {
        for (id, controllo) in [("L28", false), ("L31", true)] {
            try await apri(id)
            try await automa.premi("Esegui", dopo: "Esempio guidato")
            try await automa.attendi("esempio di \(id)") { self.automa.mostra("Istruzione 1") || self.automa.mostra("Il tuo risultato") }
            if controllo {
                try await automa.premi("Esegui il controllo")
                try await automa.attendi("controllo di \(id)") { self.automa.mostra("Il tuo controllo") }
            }
            try await automa.premi("Vai a Esempio")
            try await automa.pausa(0.4)
            try await fotografa("piccola-\(id)")
        }

        try await apri("L24")
        let esercizio = corso.lezione("L24")!.esercizi[1], giusta = FormattatoreSQL.formatta(soluzione(esercizio.id))
        func alto(_ quando: String) async throws {
            await controlla((automa.editor(esercizio.id)?.string.components(separatedBy: "\n").count ?? 0) > 4 && tuttoVisibile(esercizio.id),
                            "\(quando): l’editor mostra tutta la risposta")
            try await fotografa("piccola-\(esercizio.id)-\(quando)")
        }
        for (testo, pulsante, atteso) in [(giusta, "Esegui", "Il tuo risultato"), (giusta, "Verifica", "Risposta corretta"),
                                          (giusta.replacingOccurrences(of: "FROM", with: "FORM"), "Esegui", "SQLite, riga")] {
            try await automa.scrivi(testo, in: esercizio.id)
            try await automa.premi(pulsante, dopo: esercizio.consegna, esatta: true)
            try await automa.attendi("\(pulsante): \(atteso)") { self.automa.mostra(atteso) }
            try await automa.premi("Vai a Esercizio 2")
            try await automa.pausa(0.4)
            try await alto(atteso)
        }
        try await automa.premi("Suggerimento", dopo: esercizio.consegna)
        try await automa.premi("Soluzione commentata", dopo: esercizio.consegna)
        try await automa.attendi("compare la soluzione") { self.automa.mostra("Va bene anche una query scritta in modo diverso") }
        try await automa.pausa(0.3)
        try await alto("Soluzione")

        try await automa.apriSezione("Esame finale")
        try await automa.premi("Inizia l’esame")
        try await automa.attendi("compiti dell’esame") { self.automa.editor("F8") != nil }
        try await automa.pausa(0.3)
        try await fotografa("piccola-esame-in-corso")
    }

    // MARK: Simulatore

    private func simulatore() async throws {
        try await automa.apriSezione("Simulatore SQL")
        try await automa.attendi("compare il simulatore") { self.automa.editor("simulatore") != nil }
        await controlla(["clienti", "prodotti", "ordini", "righe"].allSatisfy { automa.mostra($0) }, "Il simulatore elenca le tabelle")
        try await fotografa("simulatore-vuoto")
        try await automa.scrivi("SELECT nome, email FROM clienti ORDER BY id;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("risultato") { self.griglie.first?.numberOfRows == 8 }
        await controlla(primeCelle.contains { $0.last == "NULL" }, "I valori NULL sono riconoscibili")
        try await fotografa("simulatore")
        try await automa.scrivi("SELECT nome FROM clienti WHERE citta = 'roma';", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("consiglio sulle maiuscole") { self.automa.mostra("In citta c’è 'Roma', non 'roma'") }
        await controlla(griglie.first?.numberOfRows == 0 && automa.mostra("Nessuna riga soddisfa la richiesta"), "Il simulatore spiega perché non trova nulla")
        try await fotografa("simulatore-consiglio")
        try await automa.scrivi("CREATE TABLE prova(id INTEGER PRIMARY KEY, nota TEXT);\nINSERT INTO prova(nota) VALUES (''), (NULL), ('0');\nSELECT * FROM prova;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("nuova tabella") { self.automa.mostra("Istruzione 3") }
        await controlla(automa.mostra("Tabella creata.") && automa.mostra("3 righe inserite."), "Comandi sulla struttura e sui dati")
        await controlla(primeCelle.map(\.last) == ["'' (testo vuoto)", "NULL", "0"], "Testo vuoto, NULL e zero sono distinti")
        try await fotografa("simulatore-istruzioni")
        try await automa.premi("Aggiungi agli appunti")
        try await automa.premi("Ripristina i dati")
        try await automa.scrivi("ATTACH 'altro.db' AS altro;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("comando bloccato") { self.automa.mostra("not authorized") }
        await controlla(true, "ATTACH è bloccato con una spiegazione")
        try await fotografa("simulatore-bloccato")
        try await automa.scrivi("SELECT * FROM prova;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("tabella sparita") { self.automa.mostra("no such table: prova") }
        await controlla(true, "Dopo il ripristino la tabella creata non c’è più")
        try await automa.menu("Impagina il testo")
        try await automa.attendi("testo impaginato") { self.automa.editor("simulatore")?.string.contains("\nFROM prova") == true }
        await controlla(true, "Il menu SQL agisce sull’editor in uso")
        try await cronologia()
        try await scriptLungo()
        try await rientro()
        try await automa.apriSezione("Appunti")
        try await automa.attendi("appunto del simulatore") { self.automa.mostra("Prove nel simulatore") }
        await controlla(automa.viste(NSTextView.self).contains { $0.string.contains("CREATE TABLE prova") && $0.string.contains("1   ''\n2   NULL\n3   0") },
                        "Comando e risultato sono negli appunti")
        try await fotografa("appunti-dal-simulatore")
    }

    /// Riprendere un comando non deve far perdere ciò che c'era nell'editor.
    private func cronologia() async throws {
        let bozza = "SELECT nome FROM clienti -- da finire", comando = "SELECT nome, email FROM clienti ORDER BY id;"
        try await automa.scrivi(bozza, in: "simulatore")
        try await automa.premi("Cronologia")
        try await automa.attendi("elenco dei comandi") { self.finestraCronologia != nil }
        automa.nascondi(finestraCronologia)
        var voce: Elemento?
        try await automa.attendi("nella cronologia c’è il primo comando") {
            voce = self.finestraCronologia.flatMap { self.automa.elementi(in: $0).first { $0.ruolo == "AXButton" && $0.testo.contains(comando) } }
            return voce != nil
        }
        _ = (voce?.oggetto as AnyObject?)?.accessibilityPerformPress?()
        try await automa.attendi("comando ripreso") { self.automa.editor("simulatore")?.string == comando }
        automa.finestra.makeFirstResponder(automa.editor("simulatore"))
        automa.annulla()
        await controlla(automa.editor("simulatore")?.string == bozza, "⌘Z riporta il testo che c’era prima di riprendere un comando")
        try await automa.attendi("la cronologia si chiude") { self.finestraCronologia == nil }
    }

    /// Con mille istruzioni si preparano solo i riquadri a video, ma si arriva fino in fondo.
    private func scriptLungo() async throws {
        let righe = (1...1000).map { "INSERT INTO tante VALUES (\($0));" }.joined(separator: "\n")
        try await automa.scrivi("CREATE TABLE tante(n INTEGER);\n\(righe)\nSELECT COUNT(*) AS quante FROM tante;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("primi riquadri") { self.automa.mostra("Istruzione 2") }
        await controlla(!automa.mostra("Istruzione 900"), "Di uno script lunghissimo si prepara solo ciò che si vede")
        try await fotografa("simulatore-script-lungo")
        try await automa.attendi("ultimo riquadro") {
            let risultati = self.automa.viste(NSScrollView.self).filter { !($0.documentView is NSTextView) && !($0.documentView is NSTableView) }
                .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
            guard let contenuto = risultati?.documentView else { return false }
            contenuto.scroll(NSPoint(x: 0, y: contenuto.isFlipped ? contenuto.frame.height : 0))
            return self.griglie.contains { self.celle($0) == [["1000"]] }
        }
        await controlla(automa.mostra("Istruzione 1002"), "Scorrendo si arriva all’ultimo risultato")
        try await automa.premi("Ripristina i dati")
    }

    /// Si può uscire dal simulatore e tornarci mentre una query lavora.
    private func rientro() async throws {
        try await automa.scrivi("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT COUNT(*) FROM n;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.apriSezione("Schede dei dati")
        try await automa.attendi("schede dei dati") { self.automa.mostra("Che cosa contengono i tre archivi") }
        try await automa.apriSezione("Simulatore SQL")
        try await automa.attendi("simulatore con la query in corso") { self.automa.pulsante("Interrompi") != nil }
        await controlla(["clienti", "prodotti", "ordini", "righe"].allSatisfy { automa.mostra($0) }, "Con una query in corso le tabelle restano in elenco")
        try await fotografa("simulatore-in-corso")
        try await automa.premi("Interrompi")
        try await automa.attendi("la query si ferma", entro: 3) { self.automa.pulsante("Interrompi") == nil }
    }

    private var finestraCronologia: NSWindow? {
        NSApp.windows.first { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
    }

    // MARK: Appunti e stampa

    private func appunti() async throws {
        try await automa.apriSezione("Appunti")
        try await automa.premi("Nuovo appunto")
        try await automa.attendi("editor dell’appunto") { self.testoAppunto != nil }
        guard let testo = testoAppunto else { return }
        automa.finestra.makeFirstResponder(testo)
        testo.insertText("SELECT sceglie le colonne.\nFROM indica la tabella.", replacementRange: testo.selectedRange())
        testo.setSelectedRange(NSRange(location: 0, length: 6))
        try await automa.tasto("b", codice: 11, .command)
        func carattere(_ posizione: Int, di testo: NSTextView) -> NSFont? {
            guard let deposito = testo.textStorage, posizione < deposito.length else { return nil }
            return deposito.attribute(.font, at: posizione, effectiveRange: nil) as? NSFont
        }
        func grassetti(_ posizioni: Int...) -> [Bool?] {
            posizioni.map { carattere($0, di: testo).map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } }
        }
        await controlla(grassetti(0) == [true], "⌘B mette in grassetto")
        testo.setSelectedRange(NSRange(location: 0, length: (testo.string as NSString).length))
        try await automa.premi("Elenco puntato")
        await controlla(testo.string == "• SELECT sceglie le colonne.\n• FROM indica la tabella.", "Elenco puntato")
        await controlla(grassetti(0, 2, 9, 32) == [false, true, false, false], "L’elenco puntato conserva lo stile di ogni parola: \(grassetti(0, 2, 9, 32))")
        try await automa.pausa(1.2)
        try await fotografa("appunti")
        try await automa.menu("Stampa…")
        try await automa.attendi("anteprima di stampa") { self.automa.finestra.attachedSheet != nil }
        automa.nascondi(automa.finestra.attachedSheet)
        try await automa.attendi("appunto impaginato") { self.pdf?.contains("• FROM indica la tabella.") == true && self.pdf?.inVista == true }
        if let foglio = automa.finestra.attachedSheet { try await fotografaAnteprima("anteprima-appunto", di: foglio) }
        try pagine("pagine-appunto")
        await controlla(true, "Un appunto si stampa dal menu")
        try await chiudiFoglio()
        automa.finestra.makeFirstResponder(testo)
        try automa.modifica("f")
        try await automa.attendi("«Trova» apre la barra di ricerca") { testo.enclosingScrollView?.isFindBarVisible == true }
        try await fotografa("appunti-trova")
        testo.enclosingScrollView?.isFindBarVisible = false
        try await appuntiAlSicuro(testo)
        // Solo sui Mac di prova: altrove si cancellerebbe ciò che l'utente ha appena copiato.
        if Automa.aSchermo { try await incollaPagina(in: testo) }

        // Da un esercizio all'appunto della lezione, aperto lì accanto.
        let lezione = corso.lezioni[0], esercizio = lezione.esercizi[0]
        try await apri(lezione.id)
        try await automa.scrivi("SELECT nome FROM prodotti;", in: esercizio.id)
        try await automa.premi("Esegui", dopo: esercizio.consegna)
        try await automa.premi("Aggiungi agli appunti", dopo: esercizio.consegna)
        await controlla(automa.mostra("Aggiunto agli appunti"), "L’esercizio conferma di essere negli appunti")
        try await automa.premi("Appunti", ruolo: "AXRadioButton")
        try await automa.attendi("appunto della lezione") { self.testoAppunto != nil }
        guard let accanto = testoAppunto else { return }
        await controlla(["Esercizio E01.1", esercizio.consegna, "SELECT nome FROM prodotti;", "Quaderno"].allSatisfy(accanto.string.contains),
                        "L’appunto contiene consegna, comando e risultato")
        automa.finestra.makeFirstResponder(accanto)
        accanto.setSelectedRange(NSRange(location: (accanto.string as NSString).length, length: 0))
        accanto.insertText("Da ricordare", replacementRange: accanto.selectedRange())
        await controlla(carattere((accanto.string as NSString).length - 1, di: accanto)?.isFixedPitch == false, "Dopo un risultato si continua a scrivere in testo normale")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.premi("Aggiungi agli appunti", dopo: "Esempio guidato")
        try await automa.attendi("appunto aggiornato") { self.testoAppunto?.string.contains("Esempio X01") == true }
        await controlla(testoAppunto?.string.contains("Da ricordare") == true, "Aggiungere un risultato conserva ciò che si è scritto")
        try await fotografa("appunti-accanto")
    }

    /// Ciò che si vede è ciò che resta nel file, e se il file non si può scrivere lo si viene a sapere.
    private func appuntiAlSicuro(_ testo: NSTextView) async throws {
        let archivio = ArchivioAppunti(cartella: cartellaDati), scritto = testo.string
        automa.finestra.makeFirstResponder(testo)
        testo.selectAll(nil)
        testo.delete(nil)
        try await automa.attendi("appunto svuotato nel file") { archivio.carica().appunti.first?.testo == "" }
        automa.annulla()
        try await automa.attendi("il testo torna nel file dopo «Annulla»") { archivio.carica().appunti.first?.testo == scritto }
        await controlla(testo.string == scritto, "«Annulla» riporta il testo cancellato, a video e nel file")

        let permessi = { try FileManager.default.setAttributes([.posixPermissions: $0], ofItemAtPath: self.cartellaDati.path) }
        try permessi(0o555)
        defer { try? permessi(0o755) }
        testo.insertText(" fine", replacementRange: NSRange(location: (testo.string as NSString).length, length: 0))
        try await automa.menu("Stampa…")
        try await automa.attendi("avviso sopra l’anteprima") { self.automa.finestra.attachedSheet?.attachedSheet != nil }
        let anteprima = automa.finestra.attachedSheet
        automa.nascondi(anteprima)
        if let avviso = anteprima?.attachedSheet {
            await controlla(automa.elementi(in: avviso).contains { $0.testo.hasPrefix("Non riesco a salvare gli appunti.") },
                            "L’avviso dice che non si salvano gli appunti e si vede con l’anteprima aperta")
            try await premiNelDialogo("Va bene", avviso)
        }
        try await automa.attendi("l’avviso si chiude") { anteprima?.attachedSheet == nil }
        try await chiudiFoglio()
        try permessi(0o755)
        testo.insertText(".", replacementRange: NSRange(location: (testo.string as NSString).length, length: 0))
        try await automa.attendi("salvataggio riuscito") { archivio.carica().appunti.first?.testo.hasSuffix(" fine.") == true }
        await controlla(true, "Quando il disco torna disponibile si salva tutto")
    }

    private func incollaPagina(in testo: NSTextView) async throws {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("<p>Perché:</p><ol><li>prima <b>WHERE</b></li><li>poi GROUP BY</li></ol>", forType: .html)
        automa.finestra.makeFirstResponder(testo)
        testo.selectAll(nil)
        try automa.modifica("v")
        try await automa.attendi("pagina incollata") { testo.string.contains("GROUP BY") }
        await controlla(testo.string.hasPrefix("Perché:\n1. prima WHERE\n2. poi GROUP BY"), "«Incolla» riscrive accenti ed elenchi di una pagina web")
    }

    private var testoAppunto: NSTextView? { automa.viste(NSTextView.self).first { $0.accessibilityLabel() == "Testo dell’appunto" } }

    private func stampa() async throws {
        try await automa.apriSezione("Stampa")
        try await automa.attendi("anteprima", entro: 10) { self.pdf != nil }
        await controlla(pdf?.contains(corso.lezioni[0].esercizi[0].consegna) == true, "Le esercitazioni contengono le consegne")
        try await automa.attendi("la pagina riempie l’anteprima") { self.pdf?.inVista == true }
        try await fotografaAnteprima("stampa-esercitazioni")
        try pagine("pagine-esercitazioni")
        try await automa.premi("Lezioni complete")
        try await automa.attendi("lezione completa", entro: 10) { self.pdf?.contains("Esempio guidato") == true }
        await controlla(corso.lezioni[0].teoria.allSatisfy { pdf?.contains($0) == true }, "La lezione stampata contiene tutta la teoria")
        try await automa.attendi("la lezione riempie l’anteprima") { self.pdf?.inVista == true }
        try await fotografaAnteprima("stampa-lezione")
        try pagine("pagine-lezione")
        let inizio = Date()
        try await automa.premi("Tutte")
        try await automa.attendi("tutto il corso", entro: 40) { self.pdf?.contains(self.corso.lezioni[31].esercizi[2].consegna) == true }
        print("  Corso intero impaginato in \(String(format: "%.1f", Date().timeIntervalSince(inizio))) secondi")
        let intero = pdf
        let assenti = corso.lezioni.flatMap { $0.teoria + $0.esercizi.map(\.consegna) }.filter { intero?.contains($0) != true }
        await controlla(assenti.isEmpty, "Si stampano tutte le 32 lezioni con i 96 esercizi. Mancano: \(assenti)")
        try pagine("pagine-corso", 60..<64)
        for (scelta, atteso) in [("Fogli delle verifiche", corso.moduli[0].quiz[0].domanda),
                                 ("Foglio dell’esame", corso.esame.prove[7].consegna),
                                 ("Schede dei dati", materiale.scenari[2].regola)] {
            try await automa.premi(scelta, ruolo: "AXRadioButton")
            try await automa.attendi("anteprima: \(scelta)", entro: 10) { self.pdf?.contains(atteso) == true }
            await controlla(true, "Stampa: \(scelta)")
            let nome = scelta.lowercased().replacingOccurrences(of: " ", with: "-")
            try await fotografaAnteprima("stampa-\(nome)")
            try pagine("pagine-\(nome)")
        }
    }

    /// Il PDF in anteprima nella finestra o nel foglio che la copre.
    private var pdf: TestoPDF? {
        (automa.finestra.attachedSheet?.contentView).flatMap(TestoPDF.init(in:)) ?? automa.finestra.contentView.flatMap(TestoPDF.init(in:))
    }

    /// Salva l'immagine delle pagine come usciranno dalla stampante.
    private func pagine(_ nome: String, _ quali: Range<Int> = 0..<3) throws {
        guard let dati = pdf?.tavola(quali) else { throw Problema("Manca il documento «\(nome)».") }
        try dati.write(to: automa.cartella.appendingPathComponent(nome + ".png"))
    }

    // MARK: Riavvio

    private func scriviEChiudi() async throws {
        try await apri("L05")
        try await automa.scrivi("SELECT nome FROM prodotti WHERE prezzo > 100 AND", in: "E05.1")
        try await automa.premi("Vai a Esercizio 1")
        try await automa.pausa(1.2)
        await controlla(true, "Bozza scritta")

        // Una seconda copia sugli stessi dati cancellerebbe il lavoro della prima: deve lasciarle il posto.
        let altra = Process()
        altra.executableURL = Bundle.main.executableURL
        altra.arguments = [automa.cartella.path, "seconda-copia", cartellaDati.lastPathComponent]
        try altra.run()
        try await automa.attendi("la seconda copia si chiude") { !altra.isRunning }
        await controlla(altra.terminationStatus == 0, "Aprendo l’app due volte resta aperta solo la prima")
    }

    /// Da eseguire sullo stesso profilo dopo «scrivi-e-chiudi», in un altro processo.
    private func ripresa() async throws {
        try await automa.attendi("si riapre L05") { self.automa.editor("X05") != nil }
        await controlla(automa.editor("E05.1")?.string == "SELECT nome FROM prodotti WHERE prezzo > 100 AND", "Dopo il riavvio la bozza c’è ancora")
        try await automa.apriSezione("Inizio")
        try await automa.attendi("pagina iniziale") { self.automa.mostra("Riprendi da dove eri") }
        await controlla(automa.mostra("05  Più condizioni insieme"), "L’inizio propone la lezione lasciata a metà")
        try await fotografa("inizio-ripresa")
        try await automa.premi("Riprendi la lezione")
        try await automa.attendi("si riapre la lezione") { self.automa.editor("E05.1") != nil }
        try await automa.pausa(0.6)
        let consegna = corso.lezione("L05")!.esercizi[0].consegna
        await controlla(automa.elementi().first { $0.testo == consegna }.map { automa.aVideo($0) } == true, "La lezione riprende dall’esercizio lasciato")
        try await fotografa("ripresa")

        // In una finestra alta anche l'ultimo esercizio arriva in cima, e lì si ritorna.
        try await automa.ridimensiona(altezza: 1500)
        try await automa.premi("Vai a Esercizio 3")
        try await automa.pausa(0.6)
        await controlla((30...70).contains(distanza("E05.3")), "L’ultimo esercizio arriva in cima alla pagina: \(distanza("E05.3"))")
        try await automa.apriSezione("Lezioni")
        try await automa.premi("Lezione 05")
        try await automa.attendi("si riapre la lezione") { self.automa.editor("E05.3") != nil }
        try await automa.pausa(0.6)
        await controlla((30...70).contains(distanza("E05.3")), "Dall’elenco si torna al punto lasciato: \(distanza("E05.3"))")
    }
}
