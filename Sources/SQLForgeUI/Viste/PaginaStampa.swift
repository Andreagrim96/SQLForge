import SQLForgeCore
import SwiftUI

/// Che cosa stampare e con quali parti, con l'anteprima accanto.
struct PaginaStampa: View {
    enum Contenuto: String, CaseIterable, Identifiable {
        case esercitazioni = "Esercitazioni"
        case lezioni = "Lezioni complete"
        case appunti = "I miei appunti"
        case verifiche = "Fogli delle verifiche"
        case esame = "Foglio dell’esame"
        case schede = "Schede dei dati"
        var id: String { rawValue }
    }

    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso
    @State private var contenuto = Contenuto.esercitazioni
    @State private var lezioni: Set<String> = []
    @State private var moduli: Set<String> = []
    @State private var archivi: Set<String> = []
    @State private var esclusi: Set<UUID> = []
    @State private var opzioni = OpzioniStampa()
    @State private var documento: DocumentoStampa?
    @State private var dati: Data?

    var body: some View {
        HStack(spacing: 0) {
            ScrollView { scelte.padding(20) }
                .frame(width: 320)
                .background(Colori.scheda)
            Divider()
            VStack(spacing: 0) {
                HStack {
                    TitoloDocumento(documento?.titolo ?? "")
                    Spacer()
                    if let dati, let documento { AzioniStampa(dati: dati, documento: documento) }
                }
                .padding(14)
                .frame(minHeight: 60)
                Divider()
                if let dati {
                    VistaPDF(dati: dati)
                } else {
                    Text(mancanza).font(.lettura).foregroundStyle(Colori.secondario)
                        .frame(maxWidth: 340).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Colori.sfondo)
        }
        .onAppear(perform: prepara)
        .onDisappear { modello.inAnteprima = nil }
        .task(id: Richiesta(contenuto: contenuto, lezioni: lezioni, moduli: moduli, archivi: archivi,
                            esclusi: esclusi, opzioni: opzioni)) { await componi() }
    }

    private struct Richiesta: Equatable {
        let contenuto: Contenuto
        let lezioni: Set<String>
        let moduli: Set<String>
        let archivi: Set<String>
        let esclusi: Set<UUID>
        let opzioni: OpzioniStampa
    }

    // MARK: Scelte

    private var scelte: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Stampa").font(.titoloSezione).foregroundStyle(Colori.testo)
            Picker("Che cosa", selection: $contenuto) {
                ForEach(Contenuto.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.radioGroup).labelsHidden().accessibilityLabel("Che cosa stampare")
            Divider()
            switch contenuto {
            case .esercitazioni, .lezioni:
                parti
                Divider()
                sceltaLezioni
            case .appunti: sceltaAppunti
            case .verifiche:
                spunte("Moduli", corso.contenuti.moduli.map { ($0.id, "\($0.numero)  \($0.titolo)") }, $moduli)
                NotaBreve("Domande e consegne con lo spazio per rispondere. Le risposte non compaiono.")
            case .esame: NotaBreve("Gli otto compiti con lo spazio per rispondere. Le risposte non compaiono.")
            case .schede: spunte("Archivi", corso.materiale.scenari.map { ($0.database, $0.titolo) }, $archivi)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var parti: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("Risposte", selection: $opzioni.risposte) {
                ForEach(OpzioniStampa.Risposte.allCases) { Text($0.titolo).tag($0) }
            }
            Toggle("Suggerimenti già aperti", isOn: $opzioni.suggerimenti)
            Toggle("Soluzioni già aperte o trovate", isOn: $opzioni.soluzioni)
            Toggle("I miei appunti della lezione", isOn: $opzioni.appunti)
        }
        .font(.system(size: 13.5))
    }

    private var sceltaLezioni: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Lezioni").font(.titoloScheda).foregroundStyle(Colori.testo)
                Spacer()
                Button(lezioni.count == corso.contenuti.lezioni.count ? "Nessuna" : "Tutte") {
                    let tutte = Set(corso.contenuti.lezioni.map(\.id))
                    lezioni = lezioni == tutte ? [] : tutte
                }
                .buttonStyle(.borderless)
            }
            ForEach(corso.contenuti.moduli) { modulo in
                VStack(alignment: .leading, spacing: 5) {
                    Toggle("\(modulo.numero)  \(modulo.titolo)", isOn: Binding(
                        get: { modulo.lezioni.allSatisfy { lezioni.contains($0.id) } },
                        set: { lezioni = $0 ? lezioni.union(modulo.lezioni.map(\.id)) : lezioni.subtracting(modulo.lezioni.map(\.id)) }))
                        .font(.system(size: 13.5, weight: .semibold))
                    ForEach(modulo.lezioni) { lezione in
                        Toggle("\(lezione.id.dropFirst())  \(lezione.titolo)", isOn: appartiene(lezione.id, $lezioni))
                            .font(.system(size: 13)).padding(.leading, 18)
                    }
                }
            }
        }
    }

    @ViewBuilder private var sceltaAppunti: some View {
        if modello.appunti.isEmpty {
            NotaBreve("Non hai ancora scritto appunti.")
        } else {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(modello.appunti) { appunto in
                    Toggle(appunto.titolo.isEmpty ? "Senza titolo" : appunto.titolo, isOn: Binding(
                        get: { !esclusi.contains(appunto.id) },
                        set: { if $0 { esclusi.remove(appunto.id) } else { esclusi.insert(appunto.id) } }))
                        .font(.system(size: 13.5)).lineLimit(1)
                }
            }
        }
    }

    private func spunte(_ titolo: String, _ voci: [(String, String)], _ scelte: Binding<Set<String>>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(titolo).font(.titoloScheda).foregroundStyle(Colori.testo)
            ForEach(voci, id: \.0) { id, nome in
                Toggle(nome, isOn: appartiene(id, scelte)).font(.system(size: 13.5))
            }
        }
    }

    private func appartiene(_ id: String, _ insieme: Binding<Set<String>>) -> Binding<Bool> {
        Binding(get: { insieme.wrappedValue.contains(id) },
                set: { if $0 { insieme.wrappedValue.insert(id) } else { insieme.wrappedValue.remove(id) } })
    }

    private var mancanza: String {
        switch contenuto {
        case .appunti: return modello.appunti.isEmpty ? "Quando avrai scritto un appunto potrai stamparlo da qui." : "Scegli almeno un appunto."
        case .esercitazioni, .lezioni: return "Scegli almeno una lezione."
        case .verifiche: return "Scegli almeno un modulo."
        case .schede: return "Scegli almeno un archivio."
        case .esame: return "Preparo l’anteprima."
        }
    }

    // MARK: Documento

    private func prepara() {
        archivi = Set(corso.materiale.scenari.map(\.database))
        moduli = [corso.contenuti.moduli[0].id]
        if let richiesta = modello.lezioneDaStampare {
            lezioni = [richiesta]
            contenuto = .lezioni
            modello.lezioneDaStampare = nil
        } else if lezioni.isEmpty {
            let attuale = modello.progressi.lezioneDaRiprendere(corso.contenuti, regole: corso.regole.lezione)
            lezioni = [attuale?.id ?? corso.contenuti.lezioni[0].id]
        }
    }

    /// Ricompone il documento poco dopo l'ultima scelta, così l'anteprima non insegue ogni clic.
    private func componi() async {
        try? await Task.sleep(nanoseconds: 120_000_000)
        guard !Task.isCancelled, let compositore = CompositoreStampa(modello) else { return }
        let nuovo = nuovoDocumento(compositore)
        let pdf = nuovo.map { ImpaginatoreStampa($0).pdf() }
        documento = nuovo
        dati = pdf
        modello.inAnteprima = pdf.map { ($0, nuovo?.titolo ?? "") }
    }

    private func nuovoDocumento(_ compositore: CompositoreStampa) -> DocumentoStampa? {
        switch contenuto {
        case .esercitazioni, .lezioni:
            let scelte = corso.contenuti.lezioni.filter { lezioni.contains($0.id) }
            guard !scelte.isEmpty else { return nil }
            var opzioni = opzioni
            opzioni.teoria = contenuto == .lezioni
            opzioni.esempio = contenuto == .lezioni
            return compositore.lezioni(scelte, opzioni: opzioni)
        case .appunti:
            let scelti = modello.appunti.filter { !esclusi.contains($0.id) }
            return scelti.isEmpty ? nil : compositore.appunti(scelti)
        case .verifiche:
            let scelti = corso.contenuti.moduli.filter { moduli.contains($0.id) }
            return scelti.isEmpty ? nil : compositore.fogliProve(scelti)
        case .esame: return compositore.fogliEsame()
        case .schede:
            let scelti = corso.materiale.scenari.filter { archivi.contains($0.database) }
            return scelti.isEmpty ? nil : compositore.schede(scelti)
        }
    }
}
