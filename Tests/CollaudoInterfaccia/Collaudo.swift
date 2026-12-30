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
    private func fotografa(_ nome: String) throws {
        let spostate = automa.areeSpostate, tagliati = automa.testiTagliati + automa.archiviSpezzati
        controlla(spostate.isEmpty, "\(nome): contenuto spostato \(spostate)")
        controlla(tagliati.isEmpty, "\(nome): testi tagliati \(tagliati)")
        try automa.fotografa(nome)
    }

    /// Lo stesso per una pagina con l'anteprima di stampa. PDFKit la disegna a pezzi, quando il documento è già pronto.
    private func fotografaAnteprima(_ nome: String, di altra: NSWindow? = nil) async throws {
        try await automa.attendi("\(nome): le pagine si vedono") {
            self.pdf.map { self.automa.disegnato($0.riquadro, in: altra ?? self.automa.finestra) } == true
        }
        if let altra { try automa.fotografa(nome, di: altra) } else { try fotografa(nome) }
    }

    /// Lo stesso per una pagina lunga, che entra tutta in una finestra molto alta.
    private func fotografaIntera(_ nome: String) async throws {
        try await automa.ridimensiona(altezza: 6000)
        try fotografa(nome)
        try await automa.ridimensiona(altezza: 820)
    }

    func controlla(_ condizione: Bool, _ descrizione: String) {
        if condizione {
            riusciti += 1
        } else {
            falliti.append(descrizione)
            print("  ✗ \(descrizione)")
        }
    }

    func esegui(_ parte: String) async {
        do {
            switch parte {
            case "inizio": try await inizio()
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
        controlla(automa.mostra("Impara SQL partendo da zero"), "Al primo avvio compare il benvenuto")
        controlla(automa.pulsante("Leggi l’introduzione") != nil, "Il benvenuto propone l’introduzione")
        guard let prima = automa.pulsante("Vai alla lezione 01") else { throw Problema("Dall’inizio non si raggiunge L01") }
        controlla(automa.aVideo(prima, interamente: true), "Il pulsante per L01 è visibile senza scorrere")
        try fotografa("inizio-primo-avvio")

        try await automa.premi("Leggi l’introduzione")
        try await automa.attendi("si apre l’introduzione") { self.automa.mostra("Come studiare con questo corso") }
        let testi = automa.testi.map(\.testo)
        for voce in corso.introduzione + corso.metodo {
            controlla(testi.contains(voce.titolo) && testi.contains(voce.testo), "Introduzione: c’è «\(voce.titolo)» per intero")
        }
        let prodotti = materiale.scenario("negozio")?.tabella("prodotti")
        for riga in prodotti?.anteprima.prefix(3) ?? [] {
            controlla(riga.allSatisfy { testi.contains($0.descrizione) }, "Introduzione: riga di prodotti \(riga[1].descrizione)")
        }
        try fotografa("introduzione")
        try await automa.premi("Inizia dalla lezione 01")
        try await automa.attendi("si apre L01") { self.automa.editor("X01") != nil }
        controlla(true, "Dall’introduzione si passa a L01")

        try await automa.apriSezione("Lezioni")
        try await automa.attendi("compare l’elenco") { self.automa.mostra("32 lezioni in 8 moduli") }
        controlla(automa.pulsante("Riprendi") != nil, "L’elenco indica da dove riprendere")
        for modulo in corso.moduli {
            controlla(automa.mostra(modulo.titolo) && automa.mostra(modulo.obiettivo), "Elenco: modulo \(modulo.numero) con obiettivo")
            for lezione in modulo.lezioni {
                controlla(automa.pulsante("Lezione \(lezione.id.dropFirst()), \(lezione.titolo)") != nil, "Elenco: \(lezione.id)")
            }
        }
        try fotografa("lezioni")
        try await automa.compila("Cerca nella teoria", "left join")
        controlla(automa.mostra("Conservare le righe con LEFT JOIN") && !automa.mostra("La prima interrogazione"), "La ricerca trova le lezioni dalla teoria")
        try fotografa("lezioni-ricerca")
        try await automa.compila("Cerca nella teoria", "")

        // Le altre sezioni si aprono tutte dalla barra laterale e mostrano i testi dei file.
        try await automa.apriSezione("Glossario")
        try await automa.attendi("si apre il glossario") { self.automa.mostra(self.corso.glossario[0].testo) }
        let glossario = automa.testi.map(\.testo)
        controlla(corso.glossario.allSatisfy { glossario.contains($0.titolo) && glossario.contains($0.testo) }, "Glossario completo")
        try fotografa("glossario")
        try await automa.apriSezione("Guida agli errori")
        try await automa.attendi("si apre la guida agli errori") { self.automa.mostra(self.corso.diagnosi[0].testo) }
        let diagnosi = automa.testi.map(\.testo)
        controlla(corso.diagnosi.allSatisfy { diagnosi.contains($0.titolo) && diagnosi.contains($0.testo) }, "Guida agli errori completa")
        try await automa.apriSezione("Fonti")
        try await automa.attendi("si aprono le fonti") { self.automa.mostra(self.corso.fonti[0].nome) }
        controlla(corso.fonti.allSatisfy { automa.mostra($0.nome) }, "Tutte le \(corso.fonti.count) fonti")
        try fotografa("fonti")
        try await automa.apriSezione("Schede dei dati")
        try await automa.attendi("si aprono le schede") { self.automa.mostra("Che cosa contengono i tre archivi") }
        for scenario in materiale.scenari {
            try await automa.premi(scenario.titolo, esatta: true)
            try await automa.attendi("compare \(scenario.titolo)") { self.automa.mostra(scenario.regola) }
            controlla(scenario.tabelle.allSatisfy { automa.mostra($0.significato) }, "Scheda \(scenario.titolo) completa")
            try fotografa("scheda-\(scenario.database)")
        }
    }

    // MARK: Lezioni

    private func lezione(_ lezione: Lezione) async throws {
        let numero = lezione.id.dropFirst()
        try await automa.apriSezione("Lezioni")
        try await automa.premi("Lezione \(numero), \(lezione.titolo)")
        try await automa.attendi("si apre \(lezione.id)") { self.automa.editor(lezione.esempio.id) != nil }
        try await automa.pausa(0.25)

        let elementi = automa.elementi()
        func posizione(_ testo: String) -> Int? { elementi.firstIndex { $0.testo == testo } }
        let modulo = corso.modulo(dellaLezione: lezione.id)
        controlla(posizione("\(numero)  \(lezione.titolo)") != nil, "\(lezione.id): titolo")
        controlla(posizione("Obiettivo del modulo: \(modulo?.obiettivo ?? "")") != nil, "\(lezione.id): obiettivo del modulo")
        if let id = lezione.prerequisito {
            controlla(automa.pulsante("Prerequisito: \(id.dropFirst())") != nil, "\(lezione.id): collegamento al prerequisito \(id)")
        }

        // Teoria completa, nell'ordine del file, a video e prima dell'esempio.
        guard let teoria = posizione("Teoria"), let esempio = posizione("Esempio guidato") else {
            throw Problema("\(lezione.id): mancano le sezioni Teoria o Esempio guidato")
        }
        let paragrafi = lezione.teoria.map(posizione)
        controlla(paragrafi.allSatisfy { $0 != nil }, "\(lezione.id): tutti i \(lezione.teoria.count) paragrafi di teoria per intero")
        let indici = [teoria] + paragrafi.compactMap { $0 } + [esempio]
        controlla(indici == indici.sorted(), "\(lezione.id): teoria in ordine e prima dell’esempio")
        let quote = indici.map { elementi[$0].riquadro.maxY }
        controlla(quote == quote.sorted(by: >), "\(lezione.id): anche sullo schermo la teoria sta sopra l’esempio")
        controlla(paragrafi.compactMap { $0 }.allSatisfy { automa.aVideo(elementi[$0], interamente: true) },
                  "\(lezione.id): la teoria si legge appena aperta la lezione")
        try fotografa("\(lezione.id)-teoria")

        // Esempio, avvertenza ed esercizi, ciascuno con il proprio scenario.
        let scenario = materiale.scenario(lezione.esempio.database)?.titolo ?? ""
        controlla(elementi[esempio...].first { $0.etichetta.hasPrefix("Scenario ") }?.etichetta == "Scenario \(scenario)",
                  "\(lezione.id): l’esempio indica lo scenario \(scenario)")
        controlla(automa.editor(lezione.esempio.id)?.string == FormattatoreSQL.formatta(lezione.esempio.sql), "\(lezione.id): SQL dell’esempio")
        controlla(posizione(lezione.esempio.spiegazione) != nil, "\(lezione.id): spiegazione dell’esempio")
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
            controlla(etichetta == "Scenario \(nome)", "\(esercizio.id): scenario \(nome)")
            controlla(automa.editor(esercizio.id)?.string == "", "\(esercizio.id): editor inizialmente vuoto")
            // Raggiungibile davvero: il pulsante in alto porta l'esercizio a video.
            try await automa.premi("Vai a Esercizio \(indice + 1)")
            try await automa.pausa(0.3)
            let ora = automa.elementi()
            controlla(ora.first { $0.testo == esercizio.consegna }.map { automa.aVideo($0) } == true, "\(esercizio.id): raggiungibile")
            for pulsante in ["Esegui", "Verifica", "Ripristina i dati", "Suggerimento", "Soluzione commentata"] {
                controlla(automa.pulsante(pulsante, dopo: esercizio.consegna) != nil, "\(esercizio.id): pulsante «\(pulsante)»")
            }
        }
        try fotografa("\(lezione.id)-esercizi")

        // L'esempio eseguito davvero deve dare il risultato di riferimento.
        try await automa.premi("Vai a Esempio")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("\(lezione.id): risultato dell’esempio", entro: 12) {
            self.automa.pulsante("Interrompi") == nil && (self.automa.mostra("Il tuo risultato") || self.automa.mostra("Istruzione 1"))
        }
        controlla(!automa.mostra("SQLite:"), "\(lezione.id): l’esempio non dà errori")
        let griglie = automa.viste(NSTableView.self).filter { !($0 is NSOutlineView) }
        controlla(griglie.map(\.numberOfRows) == lezione.esempio.atteso.letture.map(\.righe.count),
                  "\(lezione.id): righe ottenute \(griglie.map(\.numberOfRows))")
        if lezione.esempio.controllo != nil {
            try await automa.premi("Esegui il controllo")
            try await automa.attendi("\(lezione.id): esito del controllo") { self.automa.mostra("Il tuo controllo") }
        }
        try fotografa("\(lezione.id)-esempio")
    }

    // MARK: Pratica

    private func celle(_ griglia: NSTableView) -> [[String]] {
        (0..<griglia.numberOfRows).map { riga in
            (0..<griglia.numberOfColumns).map { colonna in
                (griglia.view(atColumn: colonna, row: riga, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue ?? ""
            }
        }
    }

    private var griglie: [NSTableView] { automa.viste(NSTableView.self).filter { !($0 is NSOutlineView) } }

    private func apri(_ id: String) async throws {
        guard let lezione = corso.lezione(id) else { throw Problema("Lezione \(id) assente") }
        try await automa.apriSezione("Lezioni")
        try await automa.premi("Lezione \(id.dropFirst()), \(lezione.titolo)")
        try await automa.attendi("si apre \(id)") { self.automa.editor(lezione.esempio.id) != nil }
    }

    private func pratica() async throws {
        try await apri("L01")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("risultato di X01") { self.griglie.first?.numberOfRows == 10 }
        let righe = celle(griglie[0])
        controlla(righe.contains(["Penna", "40"]), "X01: 10 righe, fra cui Penna con 40 pezzi")
        controlla(griglie[0].tableColumns.map(\.title) == ["nome", "scorte"], "X01: nomi delle colonne")
        controlla(automa.mostra("10 righe, 2 colonne"), "X01: numero di righe e colonne")

        // Esempio modificato: riferimento separato e testo originale recuperabile.
        try await automa.scrivi("SELECT nome FROM prodotti WHERE scorte = 0;", in: "X01")
        try await automa.attendi("compare «Ripristina il testo originale»") { self.automa.pulsante("Ripristina il testo originale") != nil }
        controlla(automa.mostra("Il risultato di riferimento qui sotto è quello del testo originale"), "Esempio modificato: il riferimento resta separato")
        try fotografa("esempio-modificato")
        try await automa.premi("Ripristina il testo originale")
        controlla(automa.editor("X01")?.string == FormattatoreSQL.formatta(corso.lezioni[0].esempio.sql), "Esempio: testo originale ripristinato")

        // E01.1 con la scorciatoia da tastiera, poi la verifica.
        try await automa.scrivi("SELECT nome FROM prodotti;", in: "E01.1")
        try await automa.tasto("\r", codice: 36, .command)
        try await automa.attendi("risultato di E01.1") { self.griglie.contains { $0.numberOfColumns == 1 && $0.numberOfRows == 10 } }
        controlla(true, "E01.1: ⌘↩ esegue e mostra 10 nomi")
        controlla(!automa.mostra("Risposta corretta"), "«Esegui» non corregge")
        try await automa.tasto("\r", codice: 36, [.command, .shift])
        try await automa.attendi("E01.1 corretta") { self.automa.mostra("Risposta corretta") }
        controlla(automa.mostra("Svolto in autonomia"), "E01.1: registrato come svolto in autonomia")
        try fotografa("esercizio-corretto")

        // Un errore SQL: spiegazione in italiano, messaggio di SQLite, testo conservato.
        let sbagliata = "SELECT id, nome, cità FROM clienti;"
        try await automa.scrivi(sbagliata, in: "E01.2")
        try await automa.premi("Esegui", dopo: corso.lezioni[0].esercizi[1].consegna)
        try await automa.attendi("spiegazione dell’errore") { self.automa.mostra("no such column: cità") }
        controlla(automa.editor("E01.2")?.string == sbagliata, "Dopo un errore il testo resta nell’editor")
        controlla(automa.mostra("Confronta il campo con la scheda."), "L’errore usa la guida del corso")
        try await automa.premi("Verifica", dopo: corso.lezioni[0].esercizi[1].consegna, esatta: true)
        try await automa.attendi("errore nella verifica") { self.automa.mostra("Forse cercavi citta. Messaggio di SQLite: no such column: cità.") }
        controlla(true, "Anche «Verifica» spiega l’errore in italiano e riporta il messaggio di SQLite")
        try await automa.premi("Vai a Esercizio 2")
        try await automa.pausa(0.3)
        let barra = automa.pulsante("Vai a Esercizio 2")?.riquadro.minY ?? 0
        let scheda = automa.elementi().first { $0.testo == "E01.2" }?.riquadro.maxY ?? 0
        controlla((30...70).contains(barra - scheda), "Il salto lascia un po’ di spazio sopra l’esercizio: \(barra - scheda)")
        try fotografa("errore-sql")

        // Risposta sbagliata: la verifica spiega che cosa manca.
        try await automa.scrivi("SELECT nome, citta FROM clienti;", in: "E01.2")
        controlla(automa.mostra("Hai cambiato il testo dopo questa esecuzione."), "Un risultato superato viene segnalato")
        try await automa.premi("Verifica", dopo: corso.lezioni[0].esercizi[1].consegna, esatta: true)
        // «Non ancora» è già a video dalla verifica precedente: cambia soltanto il motivo.
        try await automa.attendi("la verifica toglie l’errore del comando precedente") { !self.automa.mostra("no such column: cità") }
        controlla(automa.mostra("Non ancora"), "E01.2 respinta")
        try fotografa("esercizio-non-corretto")

        // Un comando che funziona ma non fa ciò che sembra: lo dice un consiglio sotto il risultato.
        try await automa.scrivi("SELECT nome citta FROM clienti;", in: "E01.2")
        try await automa.premi("Esegui", dopo: corso.lezioni[0].esercizi[1].consegna)
        try await automa.attendi("consiglio sulla virgola") { self.automa.mostra("Senza una virgola davanti, citta dà soltanto un titolo") }
        controlla(automa.mostra("8 righe, 1 colonna"), "Il consiglio accompagna il risultato")
        try fotografa("esercizio-consiglio")

        // E01.3 passa alla biblioteca, anche nella scheda dei dati.
        try await automa.scrivi("SELECT titolo, anno FROM libri;", in: "E01.3")
        try await automa.premi("Esegui", dopo: corso.lezioni[0].esercizi[2].consegna)
        try await automa.attendi("risultato di E01.3") { self.griglie.contains { $0.numberOfRows == 8 && $0.numberOfColumns == 2 } }
        controlla(automa.mostra("Segui libri e lettori."), "La scheda dei dati passa alla Biblioteca")
        try await automa.premi("Verifica", dopo: corso.lezioni[0].esercizi[2].consegna, esatta: true)
        try await automa.attendi("lezione completata") { self.automa.mostra("Lezione completata") }
        controlla(true, "Con 2 esercizi su 3 la lezione risulta completata")
        try fotografa("lezione-completata")
        controlla(automa.pulsante("02  Nomi e valori distinti") != nil, "Alla fine si passa alla lezione successiva")
        try await editorIndipendenti()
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
        controlla(terzo.string != "SELECT 1;" && primo.string == scritti.0,
                  "⌘Z agisce solo sull’editor in uso: \(terzo.string) / \(primo.string)")
        try await automa.scrivi(scritti.1, in: "E01.3")

        // L'editor in uso è il terzo: se non si vede, un nome della scheda non ci finisce di nascosto.
        try await automa.premi("Vai a Esercizio 3")
        try await automa.pausa(0.3)
        try await automa.premi("Scrivi titolo nell’editor")
        controlla(terzo.string == scritti.1 + " titolo", "Un nome della scheda si scrive nell’editor in uso: \(terzo.string)")
        try await automa.premi("Vai a Teoria")
        try await automa.pausa(0.3)
        try await automa.premi("Scrivi titolo nell’editor")
        try await automa.attendi("avviso") { self.automa.finestra.attachedSheet != nil }
        automa.nascondi(automa.finestra.attachedSheet)
        controlla(automa.elementi(in: automa.finestra.attachedSheet).contains { $0.testo.hasPrefix("Fai clic nell’editor") },
                  "Se l’editor in uso non si vede, l’app chiede dove scrivere")
        controlla(terzo.string == scritti.1 + " titolo", "Un editor fuori vista non cambia")
        try premiNelDialogo("Va bene")
        try await automa.attendi("l’avviso si chiude") { self.automa.finestra.attachedSheet == nil }

        // Una transazione aperta nell'esempio prosegue con il comando seguente.
        try await automa.scrivi("BEGIN; UPDATE prodotti SET scorte = 0;", in: "X01")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("transazione aperta") { self.automa.mostra("Transazione aperta: chiudila") }
        try await automa.scrivi("ROLLBACK; SELECT SUM(scorte) > 0 AS ci_sono FROM prodotti;", in: "X01")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.attendi("transazione annullata") { self.automa.mostra("Le modifiche sono annullate.") }
        controlla(!automa.mostra("Nessuna transazione aperta"), "Nell’esempio si può chiudere una transazione con un secondo comando")
    }

    private func aiuti() async throws {
        // Dati modificati, ripristino e transazione aperta.
        try await apri("L27")
        let lezione = corso.lezione("L27")!, primo = lezione.esercizi[0]
        controlla(automa.pulsante("Suggerimento", dopo: primo.consegna)?.attivo == false, "Il suggerimento è chiuso prima di un tentativo")
        controlla(automa.pulsante("Soluzione commentata", dopo: primo.consegna)?.attivo == false, "La soluzione è chiusa prima del suggerimento")
        let tabella = materiale.scenario(primo.database)!.tabelle.last!.nome
        try await automa.scrivi("BEGIN; SELECT COUNT(*) FROM \(tabella);", in: primo.id)
        try await automa.premi("Esegui", dopo: primo.consegna)
        try await automa.attendi("transazione aperta") { self.automa.mostra("Transazione aperta: chiudila") }
        controlla(true, "Una transazione aperta viene segnalata")
        try await automa.premi("Ripristina i dati", dopo: primo.consegna)
        try await automa.attendi("transazione chiusa") { !self.automa.mostra("Transazione aperta: chiudila") }
        controlla(automa.editor(primo.id)?.string.isEmpty == false, "Il ripristino dei dati conserva il testo")

        try await automa.premi("Suggerimento", dopo: primo.consegna)
        try await automa.attendi("compare il suggerimento") { self.automa.mostra(primo.suggerimento) }
        controlla(true, "Il suggerimento si apre su richiesta")
        try await automa.premi("Vai a Esercizio 1")
        try await automa.premi("Soluzione commentata", dopo: primo.consegna)
        try await automa.attendi("richiesta di conferma") { self.dialogo != nil }
        try premiNelDialogo("Apri la soluzione")
        try await automa.attendi("compare la soluzione") { self.automa.mostra("Va bene anche una query scritta in modo diverso") }
        controlla(automa.mostra("Esito sui dati iniziali"), "La soluzione mostra gli esiti")
        try fotografa("soluzione-commentata")
        try await automa.premi("Ripeti su dati diversi", dopo: primo.consegna)
        try await automa.attendi("nuovo ciclo") { self.automa.mostra("Stai lavorando su dati diversi") }
        controlla(automa.editor(primo.id)?.string == "", "La ripetizione riparte dal foglio bianco")
        controlla(!automa.mostra("Va bene anche una query scritta in modo diverso"), "La ripetizione richiude la soluzione")
        controlla(automa.mostra("tornano visibili quando risolvi l’esercizio"), "Ripetendo, i testi scritti dopo la soluzione restano chiusi")
        try fotografa("ripetizione")
        let giusta = Revisore(materiale, correttore: Correttore(materiale)).soluzione(esercizio: primo.id)!.sqlImpaginato
        try await automa.scrivi(giusta, in: primo.id)
        try await automa.premi("Verifica", dopo: primo.consegna, esatta: true)
        try await automa.attendi("ripetizione corretta") { self.automa.mostra("Risposta corretta") }
        controlla(automa.mostra("Svolto in autonomia"), "La ripetizione riuscita conta come svolta in autonomia")
        try await automa.premi("Le tue risposte precedenti", dopo: primo.consegna)
        try await automa.attendi("compaiono le risposte precedenti") { self.automa.mostra("Mai verificata") }
        controlla(automa.mostra("BEGIN; SELECT COUNT(*) FROM \(tabella);"), "Il testo tolto dall’editor si può rileggere e copiare")
        try fotografa("risposte-precedenti")

        // L'esito in arrivo riguarda la risposta di adesso: ricominciando finirebbe nel ciclo nuovo.
        let lenta = "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 2000000) SELECT COUNT(*) FROM n;"
        try await automa.scrivi(lenta, in: primo.id)
        try await automa.premi("Verifica", dopo: primo.consegna, esatta: true)
        try await automa.attendi("«Ripeti» aspetta l’esito") { self.automa.pulsante("Ripeti su dati diversi", dopo: primo.consegna)?.attivo == false }
        try await automa.attendi("la verifica finisce", entro: 20) { self.automa.pulsante("Ripeti su dati diversi", dopo: primo.consegna)?.attivo == true }
        controlla(true, "Durante una verifica non si può ricominciare l’esercizio")

        // Query senza fine: si può interrompere e l'app resta reattiva.
        try await automa.premi("Vai a Esercizio 2")
        let secondo = lezione.esercizi[1]
        try await automa.scrivi("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT COUNT(*) FROM n;", in: secondo.id)
        try await automa.premi("Esegui", dopo: secondo.consegna)
        try await automa.attendi("compare «Interrompi»") { self.automa.pulsante("Interrompi") != nil }
        let inizio = Date()
        try await automa.premi("Interrompi")
        try await automa.attendi("la query si ferma", entro: 3) { self.automa.pulsante("Interrompi") == nil }
        controlla(Date().timeIntervalSince(inizio) < 2, "Una query senza fine si interrompe subito")
        try fotografa("query-interrotta")
    }

    // MARK: Verifiche ed esame

    /// La cartella dei dati di questa prova.
    private var cartellaDati: URL { URL(fileURLWithPath: String(cString: getenv("SQLFORGE_DATI"))) }

    /// La finestra di conferma agganciata a quella principale.
    private var dialogo: NSWindow? { automa.finestra.attachedSheet ?? NSApp.windows.first { $0.isVisible && $0 is NSPanel && $0 !== automa.finestra && $0.sheetParent != nil } }

    /// Chiude il foglio aperto sopra la finestra con il suo pulsante «Chiudi».
    private func chiudiFoglio() async throws {
        guard let foglio = automa.finestra.attachedSheet,
              let chiudi = automa.elementi(in: foglio).first(where: { $0.ruolo == "AXButton" && $0.testo == "Chiudi" }) else {
            throw Problema("Nel foglio aperto manca «Chiudi».")
        }
        _ = (chiudi.oggetto as AnyObject).accessibilityPerformPress?()
        try await automa.attendi("il foglio si chiude") { self.automa.finestra.attachedSheet == nil }
        try await automa.pausa(0.2)
    }

    private func premiNelDialogo(_ titolo: String, _ dialogo: NSWindow? = nil) throws {
        guard let dialogo = dialogo ?? self.dialogo, let contenuto = dialogo.contentView else { throw Problema("Nessuna finestra di conferma") }
        automa.nascondi(dialogo)
        func cerca(_ vista: NSView) -> NSButton? {
            if let pulsante = vista as? NSButton, pulsante.title == titolo { return pulsante }
            return vista.subviews.lazy.compactMap(cerca).first
        }
        guard let pulsante = cerca(contenuto) else { throw Problema("Nella conferma manca «\(titolo)»") }
        pulsante.performClick(nil)
    }

    private func verifica() async throws {
        let modulo = corso.moduli[0]
        try await automa.apriSezione("Verifiche")
        try await automa.attendi("elenco delle verifiche") { self.automa.mostra("Una per modulo") }
        controlla(corso.moduli.allSatisfy { automa.pulsante("Verifica del modulo \($0.numero), \($0.titolo)") != nil }, "Otto verifiche in elenco")
        try fotografa("verifiche")
        try await automa.premi("Verifica del modulo 1, \(modulo.titolo)")
        try await automa.attendi("presentazione") { self.automa.pulsante("Inizia la verifica") != nil }
        try fotografa("verifica-presentazione")
        try await automa.premi("Inizia la verifica")
        try await automa.attendi("foglio della verifica") { self.automa.editor("T1.1") != nil }
        for quiz in modulo.quiz {
            controlla(automa.mostra(quiz.domanda), "\(quiz.id): domanda")
            controlla(quiz.lettere.allSatisfy { automa.pulsante("Risposta \($0): \(quiz.opzioni[$0]!)") != nil }, "\(quiz.id): opzioni")
        }
        for vietato in ["Suggerimento", "Soluzione", "Verifica "] {
            controlla(automa.pulsante(vietato) == nil, "Durante la prova non c’è «\(vietato)»")
        }
        // Le stesse risposte per tutte: alcune giuste, altre no. Le prove SQL sono una giusta e una con un errore.
        for quiz in modulo.quiz { try await automa.premi("Risposta A: \(quiz.opzioni["A"]!)") }
        try await automa.scrivi("SELECT titolo anno FROM libri;", in: "T1.1")
        try await automa.premi("Esegui", dopo: modulo.prova[0].consegna)
        try await automa.attendi("primo risultato di T1.1") { self.griglie.first?.numberOfColumns == 1 }
        controlla(!automa.mostra("Senza una virgola davanti"), "Durante la prova «Esegui» non dà consigli")
        try await automa.scrivi("SELECT titolo, anno FROM libri;", in: "T1.1")
        try await automa.premi("Esegui", dopo: modulo.prova[0].consegna)
        try await automa.attendi("risultato di T1.1") { self.griglie.first?.numberOfColumns == 2 }
        controlla(!automa.mostra("Risposta corretta"), "Durante la prova «Esegui» non dà giudizi")
        try await automa.scrivi("SELECT DISTINCT cita FROM clienti;", in: "T1.2")
        try fotografa("verifica-in-corso")
        try await consegna()
        controlla(automa.mostra("Non superata"), "La verifica incompleta non è superata")
        controlla(automa.mostra("Almeno 8 punti su 10") && automa.mostra("Almeno 2 su 3 in T1.1"), "La revisione elenca i requisiti")
        controlla(automa.mostra("Da ripassare"), "La revisione indica le lezioni da ripassare")
        controlla(automa.mostra("La tua risposta"), "La revisione mostra le risposte date")
        controlla(automa.testi.filter { $0.testo == "Colonna non trovata" }.count == 1, "La revisione spiega l’errore, una volta sola")
        try fotografa("verifica-revisione")
        try await fotografaIntera("verifica-revisione-intera")
        try await automa.premi("Ripeti la verifica")
        try await automa.attendi("nuovo foglio") { self.automa.editor("T1.1")?.string == "" }
        controlla(true, "La verifica si può ripetere da un foglio bianco")

        for quiz in modulo.quiz {
            let giusta = chiavi[quiz.id]?["corretta"] as? String ?? ""
            try await automa.premi("Risposta \(giusta): \(quiz.opzioni[giusta] ?? "")")
        }
        for prova in modulo.prova { try await automa.scrivi(soluzione(prova.id), in: prova.id) }
        try await consegna()
        controlla(automa.mostra("10 punti verificati dal programma.") && automa.mostra("Superata"), "Con le risposte giuste la verifica è superata, 10 su 10")
        try await automa.apriSezione("Verifiche")
        try await automa.attendi("esito in elenco") { self.automa.mostra("Superata, 10 su 10") }
        controlla(true, "L’elenco riporta l’esito migliore")
    }

    /// Le soluzioni lette dal file del corso: l'app non le mostra prima della consegna.
    private lazy var chiavi: [String: [String: Any]] = {
        guard let cartella = ModelloApp.cartellaMateriali,
              let dati = try? Data(contentsOf: cartella.appendingPathComponent("contenuti/soluzioni.json")) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: dati)) as? [String: [String: Any]] ?? [:]
    }()

    private func soluzione(_ id: String) -> String { chiavi[id]?["sql"] as? String ?? "" }

    private func consegna() async throws {
        try await automa.premi("Consegna", esatta: true)
        try await automa.attendi("conferma della consegna") { self.dialogo != nil }
        try premiNelDialogo("Consegna")
        try await automa.attendi("revisione", entro: 40) { self.automa.mostra("punti verificati dal programma") }
        try await automa.pausa(0.4)
    }

    private func esame() async throws {
        try await automa.apriSezione("Esame finale")
        try await automa.attendi("presentazione dell’esame") { self.automa.pulsante("Inizia l’esame") != nil }
        controlla(corso.esame.criteri.allSatisfy { automa.mostra($0.testo) }, "L’esame mostra i criteri")
        controlla(automa.mostra("90 minuti, indicativi"), "La durata è indicativa")
        try fotografa("esame-presentazione")
        try await automa.premi("Inizia l’esame")
        try await automa.attendi("compiti dell’esame") { self.automa.editor("F8") != nil }
        controlla(corso.esame.prove.allSatisfy { automa.mostra($0.consegna) && automa.editor($0.id) != nil }, "Otto compiti con il loro editor")
        controlla(corso.esame.prove.allSatisfy { prova in
            materiale.valutazione.controlliEsame[prova.id].map { !automa.mostra($0) } ?? true
        }, "I controlli dell’esame restano nascosti fino alla consegna")
        // F6 senza ROLLBACK: il database torna com'era solo in apparenza.
        try await automa.scrivi("""
            BEGIN;
            UPDATE ticket SET tecnico_id = 5 WHERE id = 9 AND chiusura IS NULL AND tecnico_id IS NULL;
            SELECT id, tecnico_id FROM ticket WHERE id = 9;
            COMMIT;
            """, in: "F6")
        try await automa.premi("Esegui", dopo: corso.esame.prove[5].consegna)
        try await automa.attendi("risultato di F6") { !self.griglie.isEmpty }
        controlla(celle(griglie[0]) == [["9", "5"]], "F6: durante la transazione il ticket 9 ha il tecnico 5")
        try fotografa("esame-in-corso")
        try await automa.scrivi(soluzione("F1"), in: "F1")
        try await consegna()
        // F6 conserva tabella, condizioni e seconda serie, dove il ticket è già assegnato e nulla cambia.
        controlla(automa.mostra("Non superato") && automa.mostra("8 punti verificati dal programma."), "Con F1 giusto e F6 confermato: 8 punti, non superato")
        controlla(automa.mostra("ROLLBACK eseguito davvero in F6: non raggiunto"), "Senza ROLLBACK il requisito di F6 manca")
        controlla(automa.mostra(materiale.valutazione.controlliEsame["F6"]!), "Dopo la consegna compaiono i controlli dell’esame")
        try fotografa("esame-revisione")
        try await fotografaIntera("esame-revisione-intera")

        // Si ripetono solo i compiti deboli, poi l'esame riesce e si stampa.
        try await automa.premi("Ripeti i compiti deboli")
        try await automa.attendi("foglio con i compiti deboli") { self.automa.editor("F1") != nil }
        controlla(automa.editor("F1")?.string == soluzione("F1") && automa.editor("F6")?.string == "", "Restano solo le risposte a punteggio pieno")
        for prova in corso.esame.prove.dropFirst() { try await automa.scrivi(soluzione(prova.id), in: prova.id) }
        try await consegna()
        controlla(automa.mostra("40 punti verificati dal programma.") && automa.mostra("Superato"), "Con le risposte giuste l’esame è superato, 40 su 40")
        try fotografa("esame-superato")
        try automa.menu("Stampa…")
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
        controlla(!inItaliano || menu == ["SQLForge", "File", "Modifica", "Vista", "Vai", "SQL", "Finestra", "Aiuto"],
                  "I menu dell’app sono in italiano: \(menu)")
        let trova = automa.voce("f")
        controlla(trova.map { !inItaliano || $0.title.hasPrefix("Trova") } == true, "⌘F cerca nel testo: \(trova?.title ?? "manca")")
        try automa.menu("Controlla l’installazione…")
        try await automa.attendi("foglio del controllo") { self.automa.finestra.attachedSheet != nil }
        automa.nascondi(automa.finestra.attachedSheet)
        try await automa.attendi("fine del controllo", entro: 40) {
            self.automa.finestra.attachedSheet.map { self.automa.elementi(in: $0).contains { $0.testo == "Tutti i controlli sono riusciti" } } == true
        }
        controlla(true, "Il controllo dell’installazione riesce anche dalla finestra")
        if let foglio = automa.finestra.attachedSheet { try automa.fotografa("controllo-installazione", di: foglio) }
        try await chiudiFoglio()

        let prima = Set(NSApp.windows.map(ObjectIdentifier.init))
        try automa.menu("Impostazioni…", "Settings…")
        var impostazioni: NSWindow?
        try await automa.attendi("finestra delle impostazioni") {
            impostazioni = NSApp.windows.first { !prima.contains(ObjectIdentifier($0)) && $0.styleMask.contains(.titled) }
            automa.nascondi(impostazioni)
            return impostazioni != nil
        }
        try await automa.pausa(0.5)
        if let impostazioni {
            controlla(automa.elementi(in: impostazioni).contains { $0.testo == "Azzera i progressi…" }, "Le impostazioni permettono di azzerare i progressi")
            try automa.fotografa("impostazioni", di: impostazioni)
            impostazioni.close()
        }

        for (voce, atteso) in [("Lezioni", "32 lezioni in 8 moduli"), ("Schede dei dati", "Che cosa contengono i tre archivi"), ("Inizio", "Impara SQL partendo da zero")] {
            try automa.menu(voce)
            try await automa.attendi("il menu apre \(voce)") { self.automa.mostra(atteso) }
        }
        controlla(true, "Il menu Vai apre le sezioni")
        try automa.menu("Indietro")
        try await automa.attendi("ritorno alle schede") { self.automa.mostra("Che cosa contengono i tre archivi") }
        controlla(true, "«Indietro» riporta alla pagina precedente")
    }

    /// Alla dimensione minima i comandi restano interi e raggiungibili.
    private func stretta() async throws {
        automa.finestra.setContentSize(NSSize(width: 900, height: 600))
        try await automa.pausa(0.5)
        func interi(_ pulsanti: [String], dopo inizio: String? = nil, _ dove: String) {
            let difettosi = pulsanti.filter { nome in
                guard let pulsante = automa.pulsante(nome, dopo: inizio), automa.aVideo(pulsante, interamente: true) else { return true }
                // Le voci della lezione si abbreviano: «Vai a Esercizio 1» diventa «1».
                let scritta = nome == "Lezioni" ? "" : nome.replacingOccurrences(of: "Vai a ", with: "").replacingOccurrences(of: "Esercizio ", with: "")
                return !automa.intero(pulsante, scritta: scritta)
            }
            controlla(difettosi.isEmpty, "\(dove) in piccolo: fuori vista o tagliati \(difettosi)")
        }
        interi(["Inizio", "Fonti", "Vai alla lezione 01"], "Inizio")
        try fotografa("piccola-inizio")
        try await apri("L05")
        interi(["Lezioni", "Vai a Teoria", "Vai a Esempio", "Vai a Attenzione", "Vai a Esercizio 1", "Vai a Esercizio 2", "Vai a Esercizio 3"], "Lezione")
        try await automa.premi("Vai a Esercizio 1")
        try await automa.pausa(0.3)
        interi(["Esegui", "Verifica"], dopo: corso.lezione("L05")!.esercizi[0].consegna, "Esercizio")
        try fotografa("piccola-esercizio")
        try await frasiLunghe()
        for (sezione, pulsanti) in [("Simulatore SQL", ["Esegui", "Impagina", "Cronologia"]), ("Appunti", ["Nuovo"]), ("Stampa", ["Salva come PDF", "Stampa"]),
                                    ("Schede dei dati", ["Negozio"]), ("Verifiche", []), ("Esame finale", [])] {
            try await automa.apriSezione(sezione)
            try await automa.pausa(0.7)
            interi(pulsanti, sezione)
            try fotografa("piccola-\(sezione.lowercased().replacingOccurrences(of: " ", with: "-"))")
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
            try fotografa("piccola-\(id)")
        }

        try await apri("L24")
        let esercizio = corso.lezione("L24")!.esercizi[1], giusta = FormattatoreSQL.formatta(soluzione(esercizio.id))
        func alto(_ quando: String) throws {
            guard let editor = automa.editor(esercizio.id), let area = editor.enclosingScrollView else { throw Problema("Manca l’editor") }
            controlla(editor.string.components(separatedBy: "\n").count > 4 && editor.frame.height <= area.contentSize.height + 1,
                      "\(quando): l’editor mostra tutta la risposta, \(area.contentSize.height) punti su \(editor.frame.height)")
            try fotografa("piccola-\(esercizio.id)-\(quando)")
        }
        for (testo, pulsante, atteso) in [(giusta, "Esegui", "Il tuo risultato"), (giusta, "Verifica", "Risposta corretta"),
                                          (giusta.replacingOccurrences(of: "FROM", with: "FORM"), "Esegui", "SQLite, riga")] {
            try await automa.scrivi(testo, in: esercizio.id)
            try await automa.premi(pulsante, dopo: esercizio.consegna, esatta: true)
            try await automa.attendi("\(pulsante): \(atteso)") { self.automa.mostra(atteso) }
            try await automa.premi("Vai a Esercizio 2")
            try await automa.pausa(0.4)
            try alto(atteso)
        }
        try await automa.premi("Suggerimento", dopo: esercizio.consegna)
        try await automa.premi("Soluzione commentata", dopo: esercizio.consegna)
        try await automa.attendi("compare la soluzione") { self.automa.mostra("Va bene anche una query scritta in modo diverso") }
        try await automa.pausa(0.3)
        try alto("Soluzione")

        try await automa.apriSezione("Esame finale")
        try await automa.premi("Inizia l’esame")
        try await automa.attendi("compiti dell’esame") { self.automa.editor("F8") != nil }
        try await automa.pausa(0.3)
        try fotografa("piccola-esame-in-corso")
    }

    // MARK: Simulatore

    private func simulatore() async throws {
        try await automa.apriSezione("Simulatore SQL")
        try await automa.attendi("compare il simulatore") { self.automa.editor("simulatore") != nil }
        controlla(["clienti", "prodotti", "ordini", "righe"].allSatisfy { automa.mostra($0) }, "Il simulatore elenca le tabelle")
        try fotografa("simulatore-vuoto")
        try await automa.scrivi("SELECT nome, email FROM clienti ORDER BY id;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("risultato") { self.griglie.first?.numberOfRows == 8 }
        controlla(celle(griglie[0]).contains { $0[1] == "NULL" }, "I valori NULL sono riconoscibili")
        try fotografa("simulatore")
        try await automa.scrivi("SELECT nome FROM clienti WHERE citta = 'roma';", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("consiglio sulle maiuscole") { self.automa.mostra("In citta c’è 'Roma', non 'roma'") }
        controlla(griglie.first?.numberOfRows == 0 && automa.mostra("Nessuna riga soddisfa la richiesta"), "Il simulatore spiega perché non trova nulla")
        try fotografa("simulatore-consiglio")
        try await automa.scrivi("CREATE TABLE prova(id INTEGER PRIMARY KEY, nota TEXT);\nINSERT INTO prova(nota) VALUES (''), (NULL), ('0');\nSELECT * FROM prova;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("nuova tabella") { self.automa.mostra("Istruzione 3") }
        controlla(automa.mostra("Tabella creata.") && automa.mostra("3 righe inserite."), "Comandi sulla struttura e sui dati")
        controlla(celle(griglie[0]).map { $0[1] } == ["'' (testo vuoto)", "NULL", "0"], "Testo vuoto, NULL e zero sono distinti")
        try fotografa("simulatore-istruzioni")
        try await automa.premi("Aggiungi agli appunti")
        try await automa.premi("Ripristina i dati")
        try await automa.scrivi("ATTACH 'altro.db' AS altro;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("comando bloccato") { self.automa.mostra("not authorized") }
        controlla(true, "ATTACH è bloccato con una spiegazione")
        try fotografa("simulatore-bloccato")
        try await automa.scrivi("SELECT * FROM prova;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("tabella sparita") { self.automa.mostra("no such table: prova") }
        controlla(true, "Dopo il ripristino la tabella creata non c’è più")
        try automa.menu("Impagina il testo")
        try await automa.attendi("testo impaginato") { self.automa.editor("simulatore")?.string.contains("\nFROM prova") == true }
        controlla(true, "Il menu SQL agisce sull’editor in uso")
        try await cronologia()
        try await scriptLungo()
        try await rientro()
        try await automa.apriSezione("Appunti")
        try await automa.attendi("appunto del simulatore") { self.automa.mostra("Prove nel simulatore") }
        controlla(automa.viste(NSTextView.self).contains { $0.string.contains("CREATE TABLE prova") && $0.string.contains("1   \'\'\n2   NULL\n3   0") }, "Comando e risultato sono negli appunti")
        try fotografa("appunti-dal-simulatore")
    }

    /// Riprendere un comando non deve far perdere ciò che c'era nell'editor.
    private func cronologia() async throws {
        let bozza = "SELECT nome FROM clienti -- da finire", comando = "SELECT nome, email FROM clienti ORDER BY id;"
        try await automa.scrivi(bozza, in: "simulatore")
        try await automa.premi("Cronologia")
        try await automa.attendi("elenco dei comandi") { self.finestraCronologia != nil }
        automa.nascondi(finestraCronologia)
        let voce = finestraCronologia.flatMap { automa.elementi(in: $0).first { $0.ruolo == "AXButton" && $0.testo.contains(comando) } }
        guard let voce else { throw Problema("Nella cronologia manca il primo comando") }
        _ = (voce.oggetto as AnyObject).accessibilityPerformPress?()
        try await automa.attendi("comando ripreso") { self.automa.editor("simulatore")?.string == comando }
        automa.finestra.makeFirstResponder(automa.editor("simulatore"))
        automa.annulla()
        controlla(automa.editor("simulatore")?.string == bozza, "⌘Z riporta il testo che c’era prima di riprendere un comando")
        try await automa.attendi("la cronologia si chiude") { self.finestraCronologia == nil }
    }

    /// Con mille istruzioni si preparano solo i riquadri a video, ma si arriva fino in fondo.
    private func scriptLungo() async throws {
        let righe = (1...1000).map { "INSERT INTO tante VALUES (\($0));" }.joined(separator: "\n")
        try await automa.scrivi("CREATE TABLE tante(n INTEGER);\n\(righe)\nSELECT COUNT(*) AS quante FROM tante;", in: "simulatore")
        try await automa.premi("Esegui")
        try await automa.attendi("primi riquadri") { self.automa.mostra("Istruzione 2") }
        controlla(!automa.mostra("Istruzione 900"), "Di uno script lunghissimo si prepara solo ciò che si vede")
        try fotografa("simulatore-script-lungo")
        let risultati = automa.viste(NSScrollView.self).filter { !($0.documentView is NSTextView) && !($0.documentView is NSTableView) }
            .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
        try await automa.attendi("ultimo riquadro") {
            guard let risultati, let contenuto = risultati.documentView else { return false }
            contenuto.scroll(NSPoint(x: 0, y: contenuto.isFlipped ? contenuto.frame.height : 0))
            return self.griglie.contains { self.celle($0) == [["1000"]] }
        }
        controlla(automa.mostra("Istruzione 1002"), "Scorrendo si arriva all’ultimo risultato")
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
        controlla(["clienti", "prodotti", "ordini", "righe"].allSatisfy { automa.mostra($0) }, "Con una query in corso le tabelle restano in elenco")
        try fotografa("simulatore-in-corso")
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
        let carattere = testo.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        controlla(carattere.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true, "⌘B mette in grassetto")
        testo.setSelectedRange(NSRange(location: 0, length: (testo.string as NSString).length))
        try await automa.premi("Elenco puntato")
        controlla(testo.string == "• SELECT sceglie le colonne.\n• FROM indica la tabella.", "Elenco puntato")
        let grassetti = [0, 2, 9, 32].map { posizione in
            (testo.textStorage?.attribute(.font, at: posizione, effectiveRange: nil) as? NSFont)
                .map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) }
        }
        controlla(grassetti == [false, true, false, false], "L’elenco puntato conserva lo stile di ogni parola: \(grassetti)")
        try await automa.pausa(1.2)
        try fotografa("appunti")
        try automa.menu("Stampa…")
        try await automa.attendi("anteprima di stampa") { self.automa.finestra.attachedSheet != nil }
        automa.nascondi(automa.finestra.attachedSheet)
        try await automa.attendi("appunto impaginato") { self.pdf?.contains("• FROM indica la tabella.") == true && self.pdf?.inVista == true }
        if let foglio = automa.finestra.attachedSheet { try await fotografaAnteprima("anteprima-appunto", di: foglio) }
        try pagine("pagine-appunto")
        controlla(true, "Un appunto si stampa dal menu")
        try await chiudiFoglio()
        automa.finestra.makeFirstResponder(testo)
        if let trova = automa.voce("f"), let azione = trova.action { testo.tryToPerform(azione, with: trova) }
        try await automa.attendi("«Trova» apre la barra di ricerca") { testo.enclosingScrollView?.isFindBarVisible == true }
        try fotografa("appunti-trova")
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
        controlla(automa.mostra("Aggiunto agli appunti"), "L’esercizio conferma di essere negli appunti")
        try await automa.premi("Appunti", ruolo: "AXRadioButton")
        try await automa.attendi("appunto della lezione") { self.testoAppunto != nil }
        guard let accanto = testoAppunto else { return }
        controlla(["Esercizio E01.1", esercizio.consegna, "SELECT nome FROM prodotti;", "Quaderno"].allSatisfy(accanto.string.contains),
                  "L’appunto contiene consegna, comando e risultato")
        automa.finestra.makeFirstResponder(accanto)
        accanto.setSelectedRange(NSRange(location: (accanto.string as NSString).length, length: 0))
        accanto.insertText("Da ricordare", replacementRange: accanto.selectedRange())
        let scritto = accanto.textStorage?.attribute(.font, at: (accanto.string as NSString).length - 1, effectiveRange: nil) as? NSFont
        controlla(scritto?.isFixedPitch == false, "Dopo un risultato si continua a scrivere in testo normale")
        try await automa.premi("Esegui", dopo: "Esempio guidato")
        try await automa.premi("Aggiungi agli appunti", dopo: "Esempio guidato")
        try await automa.attendi("appunto aggiornato") { self.testoAppunto?.string.contains("Esempio X01") == true }
        controlla(testoAppunto?.string.contains("Da ricordare") == true, "Aggiungere un risultato conserva ciò che si è scritto")
        try fotografa("appunti-accanto")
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
        controlla(testo.string == scritto, "«Annulla» riporta il testo cancellato, a video e nel file")

        let permessi = { try FileManager.default.setAttributes([.posixPermissions: $0], ofItemAtPath: self.cartellaDati.path) }
        try permessi(0o555)
        defer { try? permessi(0o755) }
        testo.insertText(" fine", replacementRange: NSRange(location: (testo.string as NSString).length, length: 0))
        try automa.menu("Stampa…")
        try await automa.attendi("avviso sopra l’anteprima") { self.automa.finestra.attachedSheet?.attachedSheet != nil }
        let anteprima = automa.finestra.attachedSheet
        automa.nascondi(anteprima)
        if let avviso = anteprima?.attachedSheet {
            controlla(automa.elementi(in: avviso).contains { $0.testo.hasPrefix("Non riesco a salvare gli appunti.") },
                      "L’avviso dice che non si salvano gli appunti e si vede con l’anteprima aperta")
            try premiNelDialogo("Va bene", avviso)
        }
        try await automa.attendi("l’avviso si chiude") { anteprima?.attachedSheet == nil }
        try await chiudiFoglio()
        try permessi(0o755)
        testo.insertText(".", replacementRange: NSRange(location: (testo.string as NSString).length, length: 0))
        try await automa.attendi("salvataggio riuscito") { archivio.carica().appunti.first?.testo.hasSuffix(" fine.") == true }
        controlla(true, "Quando il disco torna disponibile si salva tutto")
    }

    private func incollaPagina(in testo: NSTextView) async throws {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("<p>Perché:</p><ol><li>prima <b>WHERE</b></li><li>poi GROUP BY</li></ol>", forType: .html)
        automa.finestra.makeFirstResponder(testo)
        testo.selectAll(nil)
        try automa.menu("Incolla", "Paste")
        try await automa.attendi("pagina incollata") { testo.string.contains("GROUP BY") }
        controlla(testo.string.hasPrefix("Perché:\n1. prima WHERE\n2. poi GROUP BY"), "«Incolla» riscrive accenti ed elenchi di una pagina web")
    }

    private var testoAppunto: NSTextView? { automa.viste(NSTextView.self).first { $0.accessibilityLabel() == "Testo dell’appunto" } }

    private func stampa() async throws {
        try await automa.apriSezione("Stampa")
        try await automa.attendi("anteprima", entro: 10) { self.pdf != nil }
        controlla(pdf?.contains(corso.lezioni[0].esercizi[0].consegna) == true, "Le esercitazioni contengono le consegne")
        try await automa.attendi("la pagina riempie l’anteprima") { self.pdf?.inVista == true }
        try await fotografaAnteprima("stampa-esercitazioni")
        try pagine("pagine-esercitazioni")
        try await automa.premi("Lezioni complete")
        try await automa.attendi("lezione completa", entro: 10) { self.pdf?.contains("Esempio guidato") == true }
        controlla(corso.lezioni[0].teoria.allSatisfy { pdf?.contains($0) == true }, "La lezione stampata contiene tutta la teoria")
        try await automa.attendi("la lezione riempie l’anteprima") { self.pdf?.inVista == true }
        try await fotografaAnteprima("stampa-lezione")
        try pagine("pagine-lezione")
        let inizio = Date()
        try await automa.premi("Tutte")
        try await automa.attendi("tutto il corso", entro: 40) { self.pdf?.contains(self.corso.lezioni[31].esercizi[2].consegna) == true }
        print("  Corso intero impaginato in \(String(format: "%.1f", Date().timeIntervalSince(inizio))) secondi")
        let intero = pdf
        let assenti = corso.lezioni.flatMap { $0.teoria + $0.esercizi.map(\.consegna) }.filter { intero?.contains($0) != true }
        controlla(assenti.isEmpty, "Si stampano tutte le 32 lezioni con i 96 esercizi. Mancano: \(assenti)")
        try pagine("pagine-corso", 60..<64)
        for (scelta, atteso) in [("Fogli delle verifiche", corso.moduli[0].quiz[0].domanda),
                                 ("Foglio dell’esame", corso.esame.prove[7].consegna),
                                 ("Schede dei dati", materiale.scenari[2].regola)] {
            try await automa.premi(scelta, ruolo: "AXRadioButton")
            try await automa.attendi("anteprima: \(scelta)", entro: 10) { self.pdf?.contains(atteso) == true }
            controlla(true, "Stampa: \(scelta)")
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
        controlla(true, "Bozza scritta")

        // Una seconda copia sugli stessi dati cancellerebbe il lavoro della prima: deve lasciarle il posto.
        let altra = Process()
        altra.executableURL = Bundle.main.executableURL
        altra.arguments = [automa.cartella.path, "seconda-copia", cartellaDati.lastPathComponent]
        try altra.run()
        try await automa.attendi("la seconda copia si chiude") { !altra.isRunning }
        controlla(altra.terminationStatus == 0, "Aprendo l’app due volte resta aperta solo la prima")
    }

    /// Da eseguire sullo stesso profilo dopo «scrivi-e-chiudi», in un altro processo.
    private func ripresa() async throws {
        try await automa.attendi("si riapre L05") { self.automa.editor("X05") != nil }
        controlla(automa.editor("E05.1")?.string == "SELECT nome FROM prodotti WHERE prezzo > 100 AND", "Dopo il riavvio la bozza c’è ancora")
        try await automa.apriSezione("Inizio")
        try await automa.attendi("pagina iniziale") { self.automa.mostra("Riprendi da dove eri") }
        controlla(automa.mostra("05  Più condizioni insieme"), "L’inizio propone la lezione lasciata a metà")
        try fotografa("inizio-ripresa")
        try await automa.premi("Riprendi la lezione")
        try await automa.attendi("si riapre la lezione") { self.automa.editor("E05.1") != nil }
        try await automa.pausa(0.6)
        let consegna = automa.elementi().first { $0.testo == self.corso.lezione("L05")!.esercizi[0].consegna }
        controlla(consegna.map { automa.aVideo($0) } == true, "La lezione riprende dall’esercizio lasciato")
        try fotografa("ripresa")

        // In una finestra alta anche l'ultimo esercizio arriva in cima, e lì si ritorna.
        try await automa.ridimensiona(altezza: 1500)
        try await automa.premi("Vai a Esercizio 3")
        try await automa.pausa(0.6)
        func distanza() -> CGFloat {
            let barra = automa.pulsante("Vai a Esercizio 3")?.riquadro.minY ?? 0
            return barra - (automa.elementi().first { $0.testo == "E05.3" }?.riquadro.maxY ?? 0)
        }
        controlla((30...70).contains(distanza()), "L’ultimo esercizio arriva in cima alla pagina: \(distanza())")
        try await automa.apriSezione("Lezioni")
        try await automa.premi("Lezione 05")
        try await automa.attendi("si riapre la lezione") { self.automa.editor("E05.3") != nil }
        try await automa.pausa(0.6)
        controlla((30...70).contains(distanza()), "Dall’elenco si torna al punto lasciato: \(distanza())")
    }
}
