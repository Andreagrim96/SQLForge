import SQLForgeCore
import SwiftUI

/// Un esercizio della lezione: consegna, editor vuoto, esecuzione, verifica e aiuti progressivi.
struct SchedaEsercizio: View {
    @EnvironmentObject private var modello: ModelloApp
    let lezione: Lezione
    let esercizio: Esercizio
    @StateObject private var area: AreaLavoro
    @State private var esito: EsitoVerifica?
    @State private var testoVerificato: String?
    @State private var verificaInCorso = false
    @State private var erroreInterno: String?
    @State private var chiediSoluzione = false

    init(lezione: Lezione, esercizio: Esercizio, modello: ModelloApp) {
        self.lezione = lezione
        self.esercizio = esercizio
        let progresso = modello.progressi.esercizio(esercizio.id)
        let politica = modello.corso?.materiale.attivitaSQL(esercizio.id)?.politica ?? .lettura
        _area = StateObject(wrappedValue: AreaLavoro(
            id: esercizio.id, database: esercizio.database, serie: progresso.attuale.serie, politica: politica,
            testo: progresso.bozza, corso: modello.corso
        ) { [weak modello] testo in
            modello?.aggiornaEsercizio(esercizio.id, silenzioso: true) { $0.bozza = testo }
        })
    }

    private var progresso: ProgressoEsercizio { modello.progressi.esercizio(esercizio.id) }
    private var ciclo: Ciclo { progresso.attuale }
    private var haProvato: Bool { ciclo.provato != nil }

    /// Chi studia ha confermato proprio la risposta a cui si riferisce la correzione a video.
    private var verificaConfermata: Bool { testoVerificato.map(progresso.confermata) ?? false }

    /// Un esercizio già svolto non ha bisogno di un'altra conferma.
    private var conferma: (() -> Void)? {
        guard ciclo.superato == nil else { return nil }
        return { modello.aggiornaEsercizio(esercizio.id) { $0.dichiaraCorretto() } }
    }

    var body: some View {
        Riquadro {
            VStack(alignment: .leading, spacing: 16) {
                testata
                Paragrafo(esercizio.consegna)
                if area.serie == .variante {
                    NotaBreve("Stai lavorando su dati diversi da quelli della scheda: controlla le righe con una SELECT.")
                }
                EditorSQL(area: area, esegui: esegui, verifica: verifica, quandoAttivo: attiva)
                BarraEsecuzione(area: area, esegui: esegui) {
                    Button(action: verifica) {
                        Label(verificaInCorso ? "Verifica in corso" : "Verifica", systemImage: "checkmark")
                    }
                    .buttonStyle(StilePulsante(principale: true))
                    .disabled(!area.haTesto || verificaInCorso || area.inCorso)
                    .help("Corregge l’intera risposta su due copie nuove (⇧⌘↩)")
                }
                NotaBreve(esercizio.criterio.descrizione)

                if area.esecuzione != nil || area.errore != nil {
                    PannelloEsecuzione(esecuzione: area.esecuzione, errore: area.errore,
                                       risultatoVuoto: modello.risultatoVuoto, superato: area.superato)
                    PulsanteAppunti(area: area, titolo: "Esercizio \(esercizio.id)", consegna: esercizio.consegna, lezione: lezione.id)
                        .buttonStyle(StileCollegamento())
                }
                if let esito {
                    EsitoVerificaView(esito: esito, dichiarato: verificaConfermata, conferma: conferma)
                    if testoVerificato != area.testo { NotaBreve("Hai cambiato il testo dopo questa verifica.") }
                }
                if let erroreInterno { Avviso(.errore, "La verifica non è riuscita", erroreInterno) }
                aiuti
            }
        }
        .onAppear {
            area.azioneEsegui = esegui
            area.azioneVerifica = verifica
        }
        .onDisappear { modello.congeda(area) }
        .confirmationDialog("Aprire la soluzione?", isPresented: $chiediSoluzione) {
            Button("Apri la soluzione") { modello.aggiornaEsercizio(esercizio.id) { $0.mostraSoluzione() } }
            Button("Continuo da solo", role: .cancel) {}
        } message: {
            Text("L’esercizio non conterà come svolto in autonomia. Potrai ripeterlo su dati diversi.")
        }
    }

    /// In una finestra stretta l'archivio passa nella riga sotto.
    private var testata: some View {
        let archivio = EtichettaArchivio(scenario: area.scenario, serie: area.serie)
        let stato = Group {
            Sovratitolo(esercizio.id)
            EtichettaStato.esercizio(progresso.stato, dichiarato: progresso.soloDichiarato)
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { stato; Spacer(); archivio }
            VStack(alignment: .leading, spacing: 8) { HStack(spacing: 10) { stato }; archivio }
        }
    }

    // MARK: Aiuti

    /// Prima un tentativo, poi il suggerimento, infine la soluzione.
    @ViewBuilder private var aiuti: some View {
        Divider()
        VStack(alignment: .leading, spacing: 14) {
            if ciclo.suggerimento != nil {
                Avviso(.nota, "Suggerimento", esercizio.suggerimento)
            }
            if ciclo.soluzione != nil, let soluzione = modello.corso?.revisore.soluzione(esercizio: esercizio.id) {
                SoluzioneView(soluzione: soluzione)
            }
            Fila {
                if ciclo.suggerimento == nil {
                    Button { modello.aggiornaEsercizio(esercizio.id) { $0.mostraSuggerimento() } } label: {
                        Label("Suggerimento", systemImage: "lightbulb")
                    }
                    .buttonStyle(StilePulsante())
                    .disabled(!haProvato)
                }
                if ciclo.soluzione == nil {
                    Button {
                        // Dopo una risposta corretta la soluzione è solo un confronto.
                        if ciclo.superato != nil {
                            modello.aggiornaEsercizio(esercizio.id) { $0.mostraSoluzione() }
                        } else {
                            chiediSoluzione = true
                        }
                    } label: {
                        Label("Soluzione commentata", systemImage: "text.book.closed")
                    }
                    .buttonStyle(StilePulsante())
                    .disabled(ciclo.superato == nil && ciclo.suggerimento == nil)
                }
                if ciclo.superato != nil || ciclo.soluzione != nil {
                    Button(action: ripeti) {
                        Label("Ripeti su dati diversi", systemImage: "arrow.2.squarepath")
                    }
                    .buttonStyle(StilePulsante())
                    // L'esito in arrivo riguarda la risposta di adesso, non quella ancora da scrivere.
                    .disabled(verificaInCorso)
                    .help("Svuota l’editor, chiude gli aiuti e passa alla seconda serie di dati")
                }
            }
            if let spiegazioneAiuti { NotaBreve(spiegazioneAiuti) }
            RispostePrecedenti(progresso: progresso)
        }
    }

    private var spiegazioneAiuti: String? {
        if ciclo.superato != nil || ciclo.soluzione != nil { return nil }
        if !haProvato { return "Il suggerimento si apre dopo il primo tentativo, la soluzione dopo il suggerimento." }
        if ciclo.suggerimento == nil { return "La soluzione si apre dopo il suggerimento." }
        return nil
    }

    // MARK: Azioni

    private func attiva() {
        modello.areaAttiva = area
        modello.archivioInVista = esercizio.database
        modello.segnaPunto(lezione.id, esercizio.id)
    }

    private func esegui() {
        attiva()
        area.esegui { _ in
            guard !haProvato else { return }
            modello.aggiornaEsercizio(esercizio.id) { $0.registraProva() }
        }
    }

    /// Corregge l'intero testo su copie nuove. La copia di lavoro non viene toccata.
    private func verifica() {
        guard let corso = modello.corso, area.haTesto, !verificaInCorso else { return }
        attiva()
        // Accanto alla correzione non deve restare l'errore di un comando già cambiato.
        if area.superato { area.pulisciRisultati() }
        verificaInCorso = true
        erroreInterno = nil
        let id = esercizio.id, sql = area.testo, correttore = corso.correttore, inizio = modello.progressi.esercizi[id]?.attuale.inizio
        Task {
            let risultato = await inSottofondo { Result { try correttore.valuta(id, risposta: sql) } }
            verificaInCorso = false
            switch risultato {
            case .success(let nuovo):
                guard modello.registra(nuovo, sql: sql, esercizio: id, ciclo: inizio) else { return }
                esito = nuovo
                testoVerificato = sql
            case .failure(let errore):
                erroreInterno = errore.localizedDescription
            }
        }
    }

    private func ripeti() {
        let nuova: SerieDati = area.serie == .iniziale ? .variante : .iniziale
        modello.aggiornaEsercizio(esercizio.id) { $0.ricomincia(serie: nuova) }
        esito = nil
        testoVerificato = nil
        area.cambia(database: esercizio.database, serie: nuova, testo: "")
    }
}
