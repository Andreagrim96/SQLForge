import SQLForgeCore
import SwiftUI

/// La correzione di una consegna: risposte, motivazioni, punti e lezioni da ripassare.
struct RevisioneProva: View {
    @EnvironmentObject private var modello: ModelloApp
    let prova: ProvaCorrente
    let consegna: Consegna
    let tutte: [Consegna]
    let ripeti: (FoglioProva) -> Void

    private var contenuti: SQLForgeCore.Corso { prova.corso.contenuti }
    private var esito: EsitoProva { consegna.esito }

    var body: some View {
        Pagina {
            IntestazionePagina(prova.titolo, sovratitolo: "Revisione · \(prova.sovratitolo)")
            riepilogo
            ripasso
            if !consegna.quiz.isEmpty {
                TitoloSezione("Domande")
                ForEach(consegna.quiz) { voce in
                    if let quiz = contenuti.quiz(voce.id) { RevisioneQuiz(quiz: quiz, esito: voce) }
                }
            }
            TitoloSezione(prova.eEsame ? "Compiti" : "Prove SQL")
            ForEach(consegna.punteggi) { punteggio in
                if let compito = contenuti.prova(punteggio.id) {
                    RevisioneCompito(prova: prova, compito: compito, punteggio: punteggio, consegna: consegna)
                }
            }
        }
        .onAppear(perform: segnaRivista)
        .onChange(of: consegna.id) { _ in segnaRivista() }
    }

    private func segnaRivista() {
        guard consegna.rivista == nil else { return }
        modello.aggiornaVerifica(prova.id) { progresso in
            guard let i = progresso.consegne.firstIndex(where: { $0.id == consegna.id }) else { return }
            progresso.consegne[i].rivista = Date()
        }
    }

    // MARK: Riepilogo

    private var riepilogo: some View {
        Riquadro {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("\(esito.totale)").font(.system(size: 50, weight: .bold).monospacedDigit()).foregroundColor(colore)
                        + Text(" / \(esito.massimo)").font(.system(size: 24, weight: .semibold).monospacedDigit())
                        .foregroundColor(Colori.secondario)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(esito.stato.descrizione(esame: prova.eEsame)).font(.system(size: 19, weight: .semibold)).foregroundStyle(Colori.testo)
                        Text("Consegna del \(consegna.data.formatted(date: .long, time: .shortened))")
                            .font(.didascalia).foregroundStyle(Colori.secondario)
                    }
                }
                Text(esito.origine).font(.system(size: 14)).foregroundStyle(Colori.secondario)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(esito.requisiti) { requisito in
                        Label(requisito.descrizione, systemImage: requisito.soddisfatto ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 14.5))
                            .foregroundStyle(requisito.soddisfatto ? Colori.successo : Colori.errore)
                            .accessibilityLabel("\(requisito.descrizione): \(requisito.soddisfatto ? "raggiunto" : "non raggiunto")")
                    }
                }
                Fila(spazio: 10) {
                    if compitiDeboli {
                        Button("Ripeti i compiti deboli") { ripeti(FoglioProva(ripetendo: consegna)) }
                            .buttonStyle(StilePulsante(principale: true))
                            .help("Nel nuovo foglio restano le risposte a punteggio pieno")
                    }
                    Button("Ripeti \(prova.eEsame ? "tutto l’esame" : "la verifica")") { ripeti(FoglioProva()) }
                        .buttonStyle(StilePulsante(principale: !esito.stato.raggiunta && !compitiDeboli))
                    Button { modello.stampa { $0.revisione(consegna) } } label: { Label("Stampa la revisione", systemImage: "printer") }
                        .buttonStyle(StilePulsante())
                    if tutte.count > 1 {
                        Picker("Consegna", selection: Binding(get: { consegna.id }, set: { modello.consegnaScelta = $0 })) {
                            ForEach(tutte.reversed()) { voce in
                                Text("\(voce.data.formatted(date: .abbreviated, time: .shortened)), \(voce.esito.totale) su \(voce.esito.massimo) punti").tag(voce.id)
                            }
                        }
                        .labelsHidden().frame(width: 240)
                    }
                }
            }
        }
    }

    /// L'esame non superato si può ripetere solo dove serve, come prevede il corso.
    private var compitiDeboli: Bool {
        prova.eEsame && !esito.stato.raggiunta && consegna.punteggi.contains { $0.totale == $0.massimo }
    }

    private var colore: Color {
        switch esito.stato {
        case .superata, .superataConAutovalutazione: return Colori.successo
        case .daCompletare: return Colori.arancio
        case .nonSuperata: return Colori.errore
        }
    }

    @ViewBuilder private var ripasso: some View {
        let lezioni = consegna.ripasso(contenuti).compactMap { contenuti.lezione($0) }
        let consiglio = prova.corso.consiglio(per: consegna)
        if !lezioni.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                TitoloSezione("Da ripassare")
                if let consiglio { Paragrafo(consiglio) }
                Fila {
                    ForEach(lezioni) { lezione in
                        Button { modello.vai(.lezione(lezione.id)) } label: {
                            Label("\(lezione.id.dropFirst()) \(lezione.titolo)", systemImage: "book")
                        }
                        .buttonStyle(StilePulsante())
                    }
                    ForEach(esercizi(in: consiglio), id: \.id) { esercizio in
                        if let lezione = contenuti.lezione(dellEsercizio: esercizio.id) {
                            Button { modello.vai(.lezione(lezione.id), punto: esercizio.id) } label: {
                                Label("Esercizio \(esercizio.id)", systemImage: "pencil")
                            }
                            .buttonStyle(StilePulsante())
                        }
                    }
                }
            }
        }
    }

    /// Gli esercizi nominati nel consiglio di ripasso, per esempio «Ripeti E03.2 ed E04.2».
    private func esercizi(in testo: String?) -> [Esercizio] {
        (testo ?? "").split { $0.isWhitespace || $0 == "," }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".;:")) }
            .compactMap { contenuti.esercizio($0) }
    }
}

private struct RevisioneQuiz: View {
    @EnvironmentObject private var modello: ModelloApp
    let quiz: Quiz
    let esito: EsitoQuiz

    var body: some View {
        Riquadro {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Sovratitolo(quiz.id)
                    Spacer()
                    EtichettaStato(testo: esito.giusta ? "1 punto" : "0 punti",
                                   simbolo: esito.giusta ? "checkmark.circle.fill" : "xmark.circle.fill",
                                   colore: esito.giusta ? Colori.successo : Colori.errore)
                }
                Paragrafo(quiz.domanda)
                riga("La tua risposta", esito.risposta.map { "\($0). \(quiz.opzioni[$0] ?? "")" } ?? "Nessuna")
                if !esito.giusta { riga("Risposta corretta", "\(esito.corretta). \(esito.testoCorretto)") }
                Paragrafo(esito.spiegazione)
                if !esito.giusta { CollegamentoLezione(id: esito.ripasso) }
            }
        }
    }

    private func riga(_ titolo: String, _ testo: String) -> some View {
        (Text(titolo + "  ").font(.system(size: 13, weight: .semibold)).foregroundColor(Colori.secondario)
            + Text(testo).font(.system(size: 15, weight: .medium)).foregroundColor(Colori.testo))
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct CollegamentoLezione: View {
    @EnvironmentObject private var modello: ModelloApp
    let id: String

    var body: some View {
        if let lezione = modello.corso?.contenuti.lezione(id) {
            Button { modello.vai(.lezione(id)) } label: {
                Label("Ripassa la lezione \(id.dropFirst()): \(lezione.titolo)", systemImage: "book")
            }
            .buttonStyle(.plain).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Colori.accento)
        }
    }
}

private struct RevisioneCompito: View {
    @EnvironmentObject private var modello: ModelloApp
    let prova: ProvaCorrente
    let compito: Prova
    let punteggio: PunteggioProva
    let consegna: Consegna

    private var correzione: EsitoVerifica? { consegna.correzione(compito.id) }
    private var risposta: String { consegna.risposte[compito.id] ?? "" }
    private var inBianco: Bool { risposta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Riquadro {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 10) {
                    Sovratitolo(compito.id)
                    EtichettaArchivio(scenario: prova.corso.materiale.scenario(compito.database))
                    Spacer()
                    Text("\(punteggio.totale) su \(punteggio.massimo) punti").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(punteggio.totale == punteggio.massimo ? Colori.successo : Colori.testo)
                }
                Paragrafo(compito.consegna)
                Text("La tua risposta").font(.titoloScheda).foregroundStyle(Colori.testo)
                if inBianco {
                    Text("Nessuna risposta.").font(.system(size: 14)).foregroundStyle(Colori.secondario)
                } else {
                    BloccoSQL(sql: risposta)
                }
                if let frase = consegna.frasi[compito.id], !frase.isEmpty {
                    Text("Spiegazione: \(frase)").font(.system(size: 14.5)).foregroundStyle(Colori.testo)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                risultati
                if punteggio.azzerata {
                    Avviso(.errore, "Compito azzerato", prova.corso.compitoAzzerato)
                }
                if !inBianco { griglia }
                if let controllo = prova.corso.regole.controlliEsame[compito.id] {
                    Avviso(.nota, "Che cosa controllare", controllo)
                }
                if let soluzione = prova.corso.revisore.soluzione(prova: compito.id, dopo: consegna) {
                    Tendina("Soluzione commentata") { SoluzioneView(soluzione: soluzione) }
                }
                if punteggio.totale < punteggio.massimo {
                    VStack(alignment: .leading, spacing: 6) { ForEach(compito.ripasso, id: \.self) { CollegamentoLezione(id: $0) } }
                }
            }
        }
    }

    @ViewBuilder private var risultati: some View {
        ForEach(correzione?.serie ?? [], id: \.serie) { esito in
            if let tabella = esito.lettura ?? esito.controllo {
                Tendina("Il tuo risultato: \(esito.serie.titolo.lowercased())") { GrigliaRisultati(tabella: tabella, righeVisibili: 8) }
            }
        }
        if let interrotta = correzione?.interrotta, let errore = interrotta.errore {
            if interrotta.serie == .variante { NotaBreve("Sulla seconda serie di dati la risposta si è interrotta.") }
            ErroreView(errore: prova.corso.spiegatore.spiega(errore, sql: risposta, database: compito.database))
        }
    }

    /// Una voce per criterio. Dove il programma non può decidere, sceglie chi studia.
    private var griglia: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Punti").font(.titoloScheda).foregroundStyle(Colori.testo)
            ForEach(punteggio.voci) { voce in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: voce.stato.simbolo).font(.system(size: 13)).foregroundStyle(voce.stato.colore)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(voce.titolo): \(voce.descrizionePunti)").font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Colori.testo)
                        if !voce.motivo.isEmpty {
                            Text(voce.motivo).font(.system(size: 13.5)).foregroundStyle(Colori.testo)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if voce.stato == .daRivedere, !punteggio.azzerata { autovalutazione(voce) }
                    }
                }
            }
        }
        .textSelection(.enabled)
    }

    private func autovalutazione(_ voce: VocePunteggio) -> some View {
        let domanda = "Confronta la tua risposta con la soluzione. Il requisito è soddisfatto?"
        return VStack(alignment: .leading, spacing: 5) {
            // Come etichetta della scelta la domanda non andrebbe a capo, e nelle finestre strette allargherebbe la pagina.
            Text(domanda).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            Picker(domanda, selection: Binding(
                get: { voce.autovalutazione },
                set: { valore in
                    let nuova = prova.corso.revisore.autovaluta(consegna, prova: compito.id, criterio: voce.criterio, soddisfatto: valore)
                    modello.aggiornaVerifica(prova.id) { progresso in
                        guard let i = progresso.consegne.firstIndex(where: { $0.id == consegna.id }) else { return }
                        progresso.consegne[i] = nuova
                    }
                }
            )) {
                Text("Da decidere").tag(Bool?.none)
                Text("Sì").tag(Bool?.some(true))
                Text("No").tag(Bool?.some(false))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 300)
        }
        .font(.system(size: 13))
    }
}
