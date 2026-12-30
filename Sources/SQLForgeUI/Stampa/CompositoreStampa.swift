import AppKit
import SQLForgeCore

/// Che cosa stampare accanto alle consegne.
struct OpzioniStampa: Equatable {
    enum Risposte: String, CaseIterable, Identifiable {
        case spazio, mie, nessuna
        var id: String { rawValue }
        var titolo: String {
            switch self {
            case .spazio: return "Spazio per scrivere a mano"
            case .mie: return "Le mie risposte"
            case .nessuna: return "Solo le consegne"
            }
        }
    }

    var teoria = true
    var esempio = true
    var esercizi = true
    var suggerimenti = false
    var risposte = Risposte.spazio
    var soluzioni = false
    var appunti = false
}

/// Compone i documenti da stampare a partire dai contenuti del corso e dal lavoro dell'utente.
@MainActor
struct CompositoreStampa {
    let corso: ModelloApp.Corso
    let progressi: Progressi
    let appunti: [Appunto]

    init?(_ modello: ModelloApp) {
        guard let corso = modello.corso else { return nil }
        self.corso = corso
        progressi = modello.progressi
        appunti = modello.appunti
    }

    // MARK: Lezioni ed esercizi

    func lezioni(_ lezioni: [Lezione], opzioni: OpzioniStampa) -> DocumentoStampa {
        let titolo = lezioni.count == 1
            ? "Lezione \(lezioni[0].id.dropFirst()) – \(lezioni[0].titolo)"
            : (opzioni.teoria ? "Lezioni ed esercizi" : "Esercitazioni")
        var blocchi: [BloccoStampa] = []
        for (indice, lezione) in lezioni.enumerated() {
            if indice > 0 { blocchi.append(.interruzione) }
            blocchi += self.lezione(lezione, opzioni)
        }
        return DocumentoStampa(titolo: titolo, blocchi: blocchi)
    }

    private func lezione(_ lezione: Lezione, _ opzioni: OpzioniStampa) -> [BloccoStampa] {
        let modulo = corso.contenuti.modulo(dellaLezione: lezione.id)
        var blocchi: [BloccoStampa] = [
            .etichetta("Modulo \(modulo?.numero ?? 0) · \(modulo?.titolo ?? "")"),
            .titolo("\(lezione.id.dropFirst())  \(lezione.titolo)"),
        ]
        if opzioni.teoria {
            blocchi.append(.nota(modulo?.obiettivo ?? ""))
            blocchi.append(.sezione("Teoria"))
            blocchi += lezione.teoria.map { .testo($0) }
        }
        if opzioni.esempio {
            let esempio = lezione.esempio
            blocchi.append(.sezione("Esempio guidato"))
            blocchi.append(.etichetta("Scenario \(nome(esempio.database)) · \(esempio.id)"))
            blocchi.append(.codice(FormattatoreSQL.formatta(esempio.sql)))
            blocchi += esempio.atteso.letture.map { .tabella($0) }
            blocchi.append(.testo(esempio.spiegazione))
            if let controllo = esempio.controllo {
                blocchi.append(.etichetta("Controllo successivo"))
                blocchi.append(.codice(FormattatoreSQL.formatta(controllo)))
                if let riscontro = esempio.atteso.riscontro, esempio.atteso.controlloStabile == nil {
                    blocchi.append(.tabella(riscontro))
                }
            }
        }
        if opzioni.teoria || opzioni.esempio {
            blocchi.append(.avviso(titolo: "Attenzione", testo: lezione.attenzione))
        }
        if opzioni.esercizi {
            blocchi.append(.sezione("Esercizi"))
            blocchi += lezione.esercizi.flatMap { esercizio($0, opzioni) }
        }
        let scritti = opzioni.appunti ? appunti.filter { $0.lezione == lezione.id && !$0.vuoto } : []
        if !scritti.isEmpty { blocchi.append(.sezione("I miei appunti")) }
        for appunto in scritti {
            if scritti.count > 1 { blocchi.append(.etichetta(appunto.titolo.isEmpty ? "Senza titolo" : appunto.titolo)) }
            blocchi.append(.formattato(appunto.contenuto))
        }
        return blocchi
    }

    private func esercizio(_ esercizio: Esercizio, _ opzioni: OpzioniStampa) -> [BloccoStampa] {
        let progresso = progressi.esercizio(esercizio.id)
        var consegna: [BloccoStampa] = [
            .etichetta("\(esercizio.id) · Scenario \(nome(esercizio.database))"),
            .testo(esercizio.consegna),
        ]
        // Come le soluzioni: la stampa contiene solo gli aiuti già chiesti.
        if opzioni.suggerimenti, progresso.cicli.contains(where: { $0.suggerimento != nil }) {
            consegna.append(.nota("Suggerimento: \(esercizio.suggerimento)"))
        }
        var blocchi: [BloccoStampa] = []
        switch opzioni.risposte {
        case .spazio: blocchi.append(.insieme(consegna + [.righe(corso.materiale.righePerScrivere(esercizio.id))]))
        case .mie: blocchi.append(.insieme(consegna + risposta(progresso)))
        case .nessuna: blocchi.append(.insieme(consegna))
        }
        if opzioni.soluzioni { blocchi += soluzione(esercizio, progresso) }
        return blocchi
    }

    /// L'ultima risposta scritta, con un giudizio che riguarda proprio quel testo.
    private func risposta(_ progresso: ProgressoEsercizio) -> [BloccoStampa] {
        if !AnalisiSQL(progresso.bozza).vuota { return [.codice(progresso.bozza), .nota(giudizio(progresso.bozza, progresso))] }
        if let ultima = progresso.rispostePrecedenti.first { return [.codice(ultima.sql), .nota(giudizio(ultima.sql, progresso))] }
        return [.nota(progresso.risposteRiservate
            ? "Da ripetere. Le risposte scritte dopo aver visto la soluzione tornano visibili quando risolvi l’esercizio."
            : "Non ancora svolto.")]
    }

    private func giudizio(_ sql: String, _ progresso: ProgressoEsercizio) -> String {
        guard let tentativo = progresso.ultimoTentativo(con: sql) else { return "Risposta mai verificata." }
        switch tentativo.giudizio {
        case .nonCorretta: return "Risposta non corretta."
        case .daRivedere where !progresso.confermata(sql): return "Risposta da rivedere."
        case .corretta, .daRivedere:
            return "Svolto \(tentativo.conSoluzione ? "dopo aver consultato" : "senza consultare") la soluzione"
                + (tentativo.giudizio == .daRivedere ? ", con autovalutazione." : ".")
        }
    }

    /// La stampa non è una scorciatoia: contiene solo le soluzioni già viste o già trovate.
    private func soluzione(_ esercizio: Esercizio, _ progresso: ProgressoEsercizio) -> [BloccoStampa] {
        guard progresso.soluzioneConsultata || progresso.stato == .autonomo,
              let soluzione = corso.revisore.soluzione(esercizio: esercizio.id) else {
            return [.nota("Soluzione non ancora aperta. Dopo un tentativo puoi consultarla nella lezione.")]
        }
        return [.insieme([.etichetta("Soluzione \(esercizio.id)"), .codice(soluzione.sqlImpaginato),
                          .testo(soluzione.spiegazione)])]
    }

    // MARK: Verifiche

    /// I fogli delle verifiche da svolgere a mano. Non contengono risposte.
    func fogliProve(_ moduli: [Modulo]) -> DocumentoStampa {
        let regole = corso.regole.modulo
        var blocchi: [BloccoStampa] = []
        for (indice, modulo) in moduli.enumerated() {
            if indice > 0 { blocchi.append(.interruzione) }
            blocchi += [
                .etichetta("Verifica del modulo \(modulo.numero)"),
                .titolo(modulo.titolo),
                .nota("Punti: \(regole.quiz) domande da \(regole.puntiPerQuiz) e \(regole.prove) prove da \(regole.puntiPerProva). "
                      + "Si supera con almeno \(regole.soglia) su \(regole.massimo) e almeno \(regole.minimoPerProva) su "
                      + "\(regole.puntiPerProva) in ciascuna prova."),
                .sezione("Domande"),
            ]
            for quiz in modulo.quiz {
                blocchi.append(.insieme([.etichetta(quiz.id), .testo(quiz.domanda)]
                    + quiz.lettere.map { .testo("☐  \($0)   \(quiz.opzioni[$0] ?? "")") }))
            }
            blocchi.append(.sezione("Prove SQL"))
            blocchi += modulo.prova.map(consegnaVuota)
        }
        let titolo = moduli.count == 1 ? "Verifica \(moduli[0].numero) – \(moduli[0].titolo)" : "Verifiche"
        return DocumentoStampa(titolo: titolo, blocchi: blocchi)
    }

    func fogliEsame() -> DocumentoStampa {
        var blocchi: [BloccoStampa] = [.etichetta("SQL da zero"), .titolo("Esame finale")]
        for voce in corso.contenuti.esame.criteri { blocchi += [.sezione(voce.titolo), .testo(voce.testo)] }
        blocchi.append(.sezione("Compiti"))
        for prova in corso.contenuti.esame.prove {
            blocchi.append(.insieme([
                .etichetta("\(prova.id) · Scenario \(nome(prova.database))"), .testo(prova.consegna),
                .righe(corso.materiale.righePerScrivere(prova.id)),
                .nota("In una frase, che cosa rappresenta una riga o che cosa cambia?"), .righe(1),
            ]))
        }
        return DocumentoStampa(titolo: "Esame finale", blocchi: blocchi)
    }

    private func consegnaVuota(_ prova: Prova) -> BloccoStampa {
        .insieme([.etichetta("\(prova.id) · Scenario \(nome(prova.database))"), .testo(prova.consegna),
                  .righe(corso.materiale.righePerScrivere(prova.id))])
    }

    /// La revisione di una prova consegnata: risposte, motivazioni, punti e ripassi.
    func revisione(_ consegna: Consegna) -> DocumentoStampa {
        let modulo = corso.contenuti.modulo(consegna.prova)
        let titolo = modulo.map { "Verifica \($0.numero) – \($0.titolo)" } ?? "Esame finale"
        let esito = consegna.esito
        var blocchi: [BloccoStampa] = [
            .etichetta("Revisione del \(consegna.data.formatted(date: .long, time: .shortened))"),
            .titolo(titolo),
            .testo("\(esito.stato.descrizione(esame: modulo == nil)). Punti: \(esito.totale) su \(esito.massimo). \(esito.origine)"),
        ]
        blocchi += esito.requisiti.map { .nota(($0.soddisfatto ? "✓  " : "✗  ") + $0.descrizione) }
        if !consegna.quiz.isEmpty {
            blocchi.append(.sezione("Domande"))
            for voce in consegna.quiz {
                guard let quiz = corso.contenuti.quiz(voce.id) else { continue }
                let data = voce.risposta.map { "\($0) – \(quiz.opzioni[$0] ?? "")" } ?? "nessuna"
                blocchi.append(.insieme([
                    .etichetta("\(voce.id) · \(voce.giusta ? "1 punto" : "0 punti")"), .testo(quiz.domanda),
                    .nota("Risposta data: \(data). Risposta corretta: \(voce.corretta) – \(voce.testoCorretto)."),
                    .testo(voce.spiegazione),
                ]))
            }
        }
        blocchi.append(.sezione(modulo == nil ? "Compiti" : "Prove SQL"))
        for punteggio in consegna.punteggi {
            guard let prova = corso.contenuti.prova(punteggio.id) else { continue }
            blocchi.append(.etichetta("\(prova.id) · \(punteggio.totale) su \(punteggio.massimo) punti"))
            blocchi.append(.testo(prova.consegna))
            let risposta = consegna.risposte[prova.id] ?? "", inBianco = risposta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            blocchi.append(inBianco ? .nota("Nessuna risposta.") : .codice(risposta))
            if let frase = consegna.frasi[prova.id], !frase.isEmpty { blocchi.append(.testo("Spiegazione: \(frase)")) }
            if let interrotta = consegna.correzione(prova.id)?.interrotta, let errore = interrotta.errore {
                if interrotta.serie == .variante { blocchi.append(.nota("Sulla seconda serie di dati la risposta si è interrotta.")) }
                blocchi.append(spiegazione(errore, risposta, prova.database))
            }
            if punteggio.azzerata { blocchi.append(.avviso(titolo: "Compito azzerato", testo: corso.compitoAzzerato)) }
            if !inBianco {
                blocchi += punteggio.voci.map { .nota("\($0.titolo): \($0.descrizionePunti). \($0.motivo)") }
            }
            if let controllo = corso.regole.controlliEsame[prova.id] {
                blocchi.append(.avviso(titolo: "Che cosa controllare", testo: controllo))
            }
            if let soluzione = corso.revisore.soluzione(prova: prova.id, dopo: consegna) {
                blocchi.append(.insieme([.etichetta("Soluzione"), .codice(soluzione.sqlImpaginato), .testo(soluzione.spiegazione)]))
            }
        }
        let ripasso = consegna.ripasso(corso.contenuti)
        if !ripasso.isEmpty {
            blocchi.append(.sezione("Da ripassare"))
            if let consiglio = corso.consiglio(per: consegna) { blocchi.append(.testo(consiglio)) }
            blocchi += ripasso.compactMap { corso.contenuti.lezione($0) }.map { .testo("\($0.id.dropFirst())  \($0.titolo)") }
        }
        return DocumentoStampa(titolo: "Revisione – \(titolo)", blocchi: blocchi)
    }

    // MARK: Appunti, schede e risultati

    func appunti(_ scelti: [Appunto]) -> DocumentoStampa {
        var blocchi: [BloccoStampa] = []
        for (indice, appunto) in scelti.enumerated() {
            if indice > 0 { blocchi.append(.interruzione) }
            let lezione = appunto.lezione.flatMap { corso.contenuti.lezione($0) }
            blocchi.append(.etichetta(lezione.map { "Lezione \($0.id.dropFirst()) · \($0.titolo)" } ?? "Appunti"))
            blocchi.append(.titolo(appunto.titolo.isEmpty ? "Senza titolo" : appunto.titolo))
            blocchi.append(.nota("Modificato il \(appunto.modificato.formatted(date: .long, time: .shortened))"))
            blocchi.append(.spazio(6))
            blocchi.append(appunto.vuoto ? .nota("Nessun testo.") : .formattato(appunto.contenuto))
        }
        return DocumentoStampa(titolo: scelti.count == 1 ? (scelti[0].titolo.isEmpty ? "Appunto" : scelti[0].titolo) : "I miei appunti",
                               blocchi: blocchi)
    }

    func schede(_ scenari: [Scenario]) -> DocumentoStampa {
        var blocchi: [BloccoStampa] = []
        for (indice, scenario) in scenari.enumerated() {
            if indice > 0 { blocchi.append(.interruzione) }
            blocchi += [.etichetta("Scheda dei dati"), .titolo(scenario.titolo), .testo(scenario.scenario),
                        .avviso(titolo: "Regola", testo: scenario.regola), .etichetta("Relazioni")]
            blocchi.append(.codice(scenario.relazioni.joined(separator: "\n")))
            for tabella in scenario.tabelle {
                blocchi.append(.insieme([
                    .sezione(tabella.nome), .testo(tabella.significato),
                    .nota("\(tabella.numero) righe. Ecco le prime \(tabella.anteprima.count)."),
                    .tabella(Tabella(colonne: tabella.campi, righe: tabella.anteprima)),
                ]))
            }
        }
        return DocumentoStampa(titolo: scenari.count == 1 ? "Scheda \(scenari[0].titolo)" : "Schede dei dati", blocchi: blocchi)
    }

    func risultato(titolo: String, scenario: Scenario?, sql: String, esecuzione: EsitoEsecuzione?) -> DocumentoStampa {
        var blocchi: [BloccoStampa] = [
            .etichetta("Scenario \(scenario?.titolo ?? "vuoto")"), .titolo(titolo), .codice(sql),
        ]
        for istruzione in esecuzione?.istruzioni ?? [] {
            guard let tabella = istruzione.tabella else {
                blocchi.append(.nota(istruzione.descrizioneEffetto))
                continue
            }
            blocchi.append(.etichetta("Risultato · \(tabella.righeTotali == 1 ? "1 riga" : "\(tabella.righeTotali) righe")"))
            blocchi.append(.tabella(Tabella(colonne: tabella.colonne, righe: Array(tabella.righe.prefix(500)),
                                            righeTotali: tabella.righeTotali)))
        }
        if let errore = esecuzione?.errore { blocchi.append(spiegazione(errore, sql, scenario?.database)) }
        return DocumentoStampa(titolo: titolo, blocchi: blocchi)
    }

    /// Le stesse informazioni del riquadro che spiega l'errore a video.
    private func spiegazione(_ errore: ErroreSQL, _ sql: String, _ database: String?) -> BloccoStampa {
        let voce = corso.spiegatore.spiega(errore, sql: sql, database: database)
        let riga = voce.riga.map { ", riga \($0)" } ?? ""
        return .avviso(titolo: voce.titolo, testo: [voce.spiegazione, voce.consiglio?.testo, "Messaggio di SQLite\(riga): \(errore.messaggio)."]
            .compactMap { $0 }.joined(separator: " "))
    }

    private func nome(_ database: String) -> String { corso.materiale.scenario(database)?.titolo ?? database }
}

/// Le frasi della revisione, uguali a video e su carta.
extension ModelloApp.Corso {
    var compitoAzzerato: String { "La risposta ha modificato qualcosa che la consegna non chiede. \(regole.modificaEstranea)" }

    /// Che cosa ripassare, se manca ancora qualche punto.
    func consiglio(per consegna: Consegna) -> String? {
        let esito = consegna.esito
        return !esito.stato.raggiunta || esito.totale < esito.massimo ? regole.ripasso[consegna.prova] : nil
    }
}

extension EsitoProva.Stato {
    func descrizione(esame: Bool) -> String {
        let superata = esame ? "superato" : "superata"
        switch self {
        case .superata: return superata.capitalized
        case .superataConAutovalutazione: return superata.capitalized + " contando l’autovalutazione"
        case .daCompletare: return "Da completare con l’autovalutazione"
        case .nonSuperata: return "Non " + superata
        }
    }
}

extension VocePunteggio {
    var descrizionePunti: String {
        switch stato {
        case .soddisfatto: return massimo == 1 ? "1 punto verificato" : "\(massimo) punti verificati"
        case .nonSoddisfatto: return "0 punti"
        case .daRivedere:
            switch autovalutazione {
            case true?: return massimo == 1 ? "1 punto dichiarato" : "\(massimo) punti dichiarati"
            case false?: return "0 punti, da autovalutazione"
            case nil: return "da rivedere"
            }
        }
    }
}
