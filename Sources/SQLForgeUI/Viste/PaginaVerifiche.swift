import SQLForgeCore
import SwiftUI

/// L'elenco delle otto verifiche con l'esito migliore di ciascuna.
struct PaginaVerifiche: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso

    var body: some View {
        Pagina {
            IntestazionePagina("Verifiche", testo: "Una per modulo: quattro domande e due prove SQL. Puoi ripeterle quando vuoi.")
            VStack(spacing: 0) {
                ForEach(corso.contenuti.moduli) { modulo in
                    Button { modello.vai(.verifica(modulo.id)) } label: {
                        HStack(spacing: 14) {
                            Text("\(modulo.numero)").font(.system(size: 17, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Colori.accento).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(modulo.titolo).font(.system(size: 15, weight: .medium)).foregroundStyle(Colori.testo)
                                Text("Lezioni \(modulo.lezioni.first?.id.dropFirst() ?? "")–\(modulo.lezioni.last?.id.dropFirst() ?? "")")
                                    .font(.didascalia).foregroundStyle(Colori.secondario)
                            }
                            Spacer()
                            EtichettaStato.verifica(modello.progressi.verifiche[modulo.id])
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Verifica del modulo \(modulo.numero), \(modulo.titolo), "
                                        + EtichettaStato.verifica(modello.progressi.verifiche[modulo.id]).testo)
                    if modulo.id != corso.contenuti.moduli.last?.id { Colori.bordo.frame(height: 1) }
                }
            }
            .background(Colori.scheda, in: RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous).strokeBorder(Colori.bordo))
        }
    }
}

/// Una verifica o l'esame: presentazione, svolgimento oppure revisione dell'ultima consegna.
struct PaginaProva: View {
    @EnvironmentObject private var modello: ModelloApp
    let prova: ProvaCorrente
    @State private var consegnaScelta: UUID?

    private var progresso: ProgressoVerifica { modello.progressi.verifiche[prova.id] ?? ProgressoVerifica() }

    var body: some View {
        Group {
            if progresso.foglio != nil {
                SvolgimentoProva(prova: prova).id(progresso.foglio?.iniziato)
            } else if let consegna = progresso.consegne.first(where: { $0.id == consegnaScelta }) ?? progresso.ultima {
                RevisioneProva(prova: prova, consegna: consegna, tutte: progresso.consegne, scelta: $consegnaScelta) { foglio in
                    consegnaScelta = nil
                    inizia(foglio)
                }
            } else {
                PresentazioneProva(prova: prova) { inizia(FoglioProva()) }
            }
        }
        .onAppear { if let archivio = prova.prove.first?.database { modello.archivioInVista = archivio } }
    }

    private func inizia(_ foglio: FoglioProva) { modello.aggiornaVerifica(prova.id) { $0.foglio = foglio } }
}

private struct PresentazioneProva: View {
    @EnvironmentObject private var modello: ModelloApp
    let prova: ProvaCorrente
    let inizia: () -> Void

    var body: some View {
        Pagina {
            IntestazionePagina(prova.titolo, sovratitolo: prova.sovratitolo)
            if prova.eEsame { ForEach(prova.corso.contenuti.esame.criteri) { VoceView(voce: $0) } }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(prova.regole, id: \.self) { regola in
                    Label(regola, systemImage: "checkmark").labelStyle(StilePunto())
                }
                Label("Durata: \(prova.durata). Non c’è un conto alla rovescia.", systemImage: "clock").labelStyle(StilePunto())
                Label("Suggerimenti e risposte restano nascosti fino alla consegna. Le risposte si salvano da sole.",
                      systemImage: "eye.slash").labelStyle(StilePunto())
            }
            if let mancanti = lezioniMancanti {
                Avviso(.nota, "Lezioni ancora aperte", mancanti)
            }
            Button(prova.eEsame ? "Inizia l’esame" : "Inizia la verifica", action: inizia)
                .buttonStyle(StilePulsante(principale: true, grande: true))
        }
    }

    /// Avvisa senza bloccare: chi conosce già l'argomento può provare subito.
    private var lezioniMancanti: String? {
        let lezioni: [Lezione]
        if case .modulo(let modulo) = prova.genere { lezioni = modulo.lezioni } else { lezioni = prova.corso.contenuti.lezioni }
        let mancanti = lezioni.filter { modello.stato($0) != .completata }
        guard !mancanti.isEmpty else { return nil }
        let quante = mancanti.count == 1 ? "Manca 1 lezione" : "Mancano \(mancanti.count) lezioni"
        return "\(quante) di \(lezioni.count) per arrivare preparato. Puoi comunque iniziare."
    }
}

private struct StilePunto: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.icon.font(.system(size: 12, weight: .semibold)).foregroundStyle(Colori.accento).frame(width: 18)
            configuration.title.font(.lettura).foregroundStyle(Colori.testo).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: Svolgimento

/// Il foglio della prova. Nessuna vista qui dentro riceve chiavi, esiti attesi o suggerimenti.
private struct SvolgimentoProva: View {
    @EnvironmentObject private var modello: ModelloApp
    let prova: ProvaCorrente
    @State private var chiediConsegna = false
    @State private var chiediAbbandono = false
    @State private var correzioneInCorso = false
    @State private var errore: String?

    private var foglio: FoglioProva { modello.progressi.verifiche[prova.id]?.foglio ?? FoglioProva() }
    private var totale: Int { prova.quiz.count + prova.prove.count }

    var body: some View {
        Pagina {
            IntestazionePagina(prova.titolo, sovratitolo: prova.sovratitolo)
            Text("Durata: \(prova.durata). Le risposte si salvano mentre scrivi: puoi uscire e riprendere.")
                .font(.system(size: 14)).foregroundStyle(Colori.secondario)
            if !prova.quiz.isEmpty {
                TitoloSezione("Domande")
                ForEach(prova.quiz) { quiz in
                    DomandaQuiz(quiz: quiz, scelta: foglio.quiz[quiz.id]) { lettera in
                        modello.aggiornaVerifica(prova.id) { $0.foglio?.quiz[quiz.id] = lettera }
                    }
                }
                TitoloSezione("Prove SQL")
            }
            ForEach(prova.prove) { SchedaProva(prova: $0, contenitore: prova, modello: modello) }
            if let errore { Avviso(.errore, "La correzione non è riuscita", errore) }
            Divider()
            Fila(spazio: 10) {
                Button { chiediConsegna = true } label: {
                    Label(correzioneInCorso ? "Correzione in corso" : "Consegna", systemImage: "paperplane")
                }
                .buttonStyle(StilePulsante(principale: true, grande: true))
                .disabled(correzioneInCorso)
                Button("Abbandona") { chiediAbbandono = true }.buttonStyle(StilePulsante(grande: true)).disabled(correzioneInCorso)
            }
        }
        .confirmationDialog("Vuoi consegnare?", isPresented: $chiediConsegna) {
            Button("Consegna") { consegna() }
            Button("Continua a rispondere", role: .cancel) {}
        } message: {
            Text(messaggioConsegna)
        }
        .confirmationDialog("Vuoi abbandonare?", isPresented: $chiediAbbandono) {
            Button("Abbandona e cancella le risposte", role: .destructive) {
                modello.aggiornaVerifica(prova.id) { $0.foglio = nil }
            }
            Button("Continua", role: .cancel) {}
        } message: {
            Text("Le risposte di questo tentativo vengono cancellate. Le consegne precedenti restano.")
        }
    }

    private var messaggioConsegna: String {
        let date = foglio.risposteDate(su: prova.quiz, prova.prove)
        let base = "Dopo la consegna non puoi più cambiare le risposte. Vedrai correzione, punti e soluzioni."
        guard date < totale else { return base }
        let mancano = totale - date
        return (mancano == 1 ? "Manca 1 risposta" : "Mancano \(mancano) risposte") + " su \(totale). " + base
    }

    private func consegna() {
        let foglio = foglio, prova = prova
        correzioneInCorso = true
        errore = nil
        Task {
            let risultato = await inSottofondo { Result { try prova.correggi(foglio) } }
            correzioneInCorso = false
            switch risultato {
            case .success(let consegna):
                modello.aggiornaVerifica(prova.id) { $0.consegne.append(consegna); $0.foglio = nil }
            case .failure(let problema):
                errore = problema.localizedDescription
            }
        }
    }
}

private struct DomandaQuiz: View {
    let quiz: Quiz
    let scelta: String?
    let rispondi: (String) -> Void

    var body: some View {
        Riquadro {
            VStack(alignment: .leading, spacing: 12) {
                Sovratitolo(quiz.id)
                Paragrafo(quiz.domanda)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(quiz.lettere, id: \.self) { lettera in
                        let attiva = scelta == lettera
                        Button { rispondi(lettera) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Image(systemName: attiva ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(attiva ? Colori.accento : Colori.secondario)
                                Text(lettera).font(.system(size: 15, weight: .semibold)).foregroundStyle(Colori.testo)
                                Text(quiz.opzioni[lettera] ?? "").font(.lettura).foregroundStyle(Colori.testo)
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(attiva ? Colori.accentoTenue : .clear,
                                        in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Risposta \(lettera): \(quiz.opzioni[lettera] ?? "")")
                        .accessibilityAddTraits(attiva ? .isSelected : [])
                    }
                }
            }
        }
    }
}

/// Una consegna SQL della prova: si può eseguire, ma non verificare.
private struct SchedaProva: View {
    @EnvironmentObject private var modello: ModelloApp
    let prova: Prova
    let contenitore: ProvaCorrente
    @StateObject private var area: AreaLavoro
    @State private var frase: String

    init(prova: Prova, contenitore: ProvaCorrente, modello: ModelloApp) {
        self.prova = prova
        self.contenitore = contenitore
        let foglio = modello.progressi.verifiche[contenitore.id]?.foglio
        let politica = contenitore.corso.materiale.attivitaSQL(prova.id)?.politica ?? .lettura
        let chiave = contenitore.id, id = prova.id
        _frase = State(initialValue: foglio?.frasi[id] ?? "")
        _area = StateObject(wrappedValue: AreaLavoro(
            id: id, database: prova.database, politica: politica, testo: foglio?.sql[id] ?? "", corso: contenitore.corso
        ) { [weak modello] testo in
            modello?.aggiornaVerifica(chiave, silenzioso: true) { $0.foglio?.sql[id] = testo }
        })
    }

    var body: some View {
        Riquadro {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Sovratitolo(prova.id)
                    Spacer()
                    EtichettaArchivio(scenario: area.scenario)
                }
                Paragrafo(prova.consegna)
                EditorSQL(area: area, esegui: esegui, quandoAttivo: attiva)
                BarraEsecuzione(area: area, esegui: esegui)
                if area.esecuzione != nil || area.errore != nil {
                    PannelloEsecuzione(esecuzione: area.esecuzione, errore: area.errore, superato: area.superato)
                }
                if contenitore.eEsame {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("In una frase, che cosa rappresenta una riga o che cosa cambia?")
                            .font(.system(size: 13.5, weight: .medium)).foregroundStyle(Colori.testo)
                        TextField("La tua spiegazione", text: $frase, axis: .vertical)
                            .textFieldStyle(.roundedBorder).font(.system(size: 14)).lineLimit(1...4)
                            .onChange(of: frase) { nuova in
                                modello.aggiornaVerifica(contenitore.id, silenzioso: true) { $0.foglio?.frasi[prova.id] = nuova }
                            }
                    }
                }
            }
        }
        .onAppear { area.azioneEsegui = esegui }
        .onDisappear { area.congeda() }
    }

    private func attiva() {
        modello.areaAttiva = area
        modello.archivioInVista = prova.database
    }

    private func esegui() {
        attiva()
        area.esegui()
    }
}
