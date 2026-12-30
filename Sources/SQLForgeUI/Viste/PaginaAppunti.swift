import SQLForgeCore
import SwiftUI

/// Gli appunti dell'utente: elenco con ricerca a sinistra, testo a destra.
struct PaginaAppunti: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso
    @State private var ricerca = ""

    private var trovati: [Appunto] {
        modello.appunti.filter { ricerca.isEmpty || $0.contiene(ricerca) }.sorted { $0.modificato > $1.modificato }
    }

    private var aperto: Appunto? { modello.appunti.first { $0.id == modello.appuntoAperto } }

    var body: some View {
        HSplitView {
            elenco.frame(minWidth: 210, idealWidth: 260, maxWidth: 360, maxHeight: .infinity)
            Group {
                if let aperto {
                    FoglioAppunto(appunto: aperto, corso: corso).id(aperto.id)
                } else {
                    vuoto
                }
            }
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Colori.sfondo)
        .onAppear { if aperto == nil { modello.appuntoAperto = trovati.first?.id } }
    }

    private var elenco: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Text("Appunti").font(.titoloSezione).foregroundStyle(Colori.testo)
                    Spacer()
                    Button { modello.appuntoAperto = modello.nuovoAppunto(titolo: "") } label: {
                        Label("Nuovo", systemImage: "square.and.pencil")
                    }
                    .help("Nuovo appunto (⌘N)")
                }
                CampoRicerca(testo: $ricerca, segnaposto: "Cerca negli appunti")
            }
            .padding(14)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(trovati) { appunto in
                        VoceAppunto(appunto: appunto, scelto: appunto.id == modello.appuntoAperto) {
                            modello.appuntoAperto = appunto.id
                        }
                    }
                }
                .padding(8)
            }
            if !modello.appunti.isEmpty {
                Divider()
                Button { modello.stampa { $0.appunti(modello.appunti) } } label: { Label("Stampa tutti", systemImage: "printer") }
                    .buttonStyle(.borderless).padding(10)
            }
        }
        .background(Colori.scheda)
    }

    private var vuoto: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(modello.appunti.isEmpty ? "Scrivi qui quello che vuoi ricordare" : "Scegli un appunto")
                .font(.titoloSezione).foregroundStyle(Colori.testo)
            Text("Puoi collegare un appunto a una lezione, aggiungere comandi e risultati dal simulatore e stampare tutto.")
                .font(.lettura).foregroundStyle(Colori.secondario).fixedSize(horizontal: false, vertical: true)
            Button("Nuovo appunto") { modello.appuntoAperto = modello.nuovoAppunto(titolo: "") }
                .buttonStyle(StilePulsante(principale: true))
        }
        .frame(maxWidth: 420, alignment: .leading)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct VoceAppunto: View {
    let appunto: Appunto
    let scelto: Bool
    let apri: () -> Void

    var body: some View {
        Button(action: apri) {
            VStack(alignment: .leading, spacing: 3) {
                Text(appunto.titolo.isEmpty ? "Senza titolo" : appunto.titolo).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Colori.testo).lineLimit(1)
                Text(appunto.vuoto ? "Vuoto" : appunto.testo.split(whereSeparator: \.isNewline).prefix(2).joined(separator: " "))
                    .font(.system(size: 12.5)).foregroundStyle(Colori.secondario).lineLimit(2)
                Text(dettagli).font(.system(size: 11)).foregroundStyle(Colori.secondario)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(scelto ? Colori.accentoTenue : .clear,
                        in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(scelto ? .isSelected : [])
    }

    private var dettagli: String {
        let data = appunto.modificato.formatted(date: .abbreviated, time: .shortened)
        return appunto.lezione.map { "Lezione \($0.dropFirst()), \(data)" } ?? data
    }
}

/// Un appunto aperto: titolo, lezione collegata, formattazione e testo.
struct FoglioAppunto: View {
    @EnvironmentObject private var modello: ModelloApp
    let appunto: Appunto
    let corso: ModelloApp.Corso
    @StateObject private var comandi = ComandiTesto()
    @State private var titolo: String
    @State private var chiediElimina = false

    init(appunto: Appunto, corso: ModelloApp.Corso) {
        self.appunto = appunto
        self.corso = corso
        _titolo = State(initialValue: appunto.titolo)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Titolo", text: $titolo).textFieldStyle(.plain).font(.system(size: 25, weight: .bold))
                    .foregroundStyle(Colori.testo)
                    .onChange(of: titolo) { nuovo in modello.aggiornaAppunto(appunto.id) { $0.titolo = nuovo } }
                HStack(spacing: 10) {
                    BarraFormato(comandi: comandi)
                    Spacer()
                    Menu(appunto.lezione.flatMap { corso.contenuti.lezione($0) }.map { "Lezione \($0.id.dropFirst())" } ?? "Collega a una lezione") {
                        if appunto.lezione != nil {
                            Button("Nessuna lezione") { modello.aggiornaAppunto(appunto.id) { $0.lezione = nil } }
                            Divider()
                        }
                        ForEach(corso.contenuti.moduli) { modulo in
                            Menu("\(modulo.numero)  \(modulo.titolo)") {
                                ForEach(modulo.lezioni) { lezione in
                                    Button("\(lezione.id.dropFirst())  \(lezione.titolo)") {
                                        modello.aggiornaAppunto(appunto.id) { $0.lezione = lezione.id }
                                    }
                                }
                            }
                        }
                    }
                    .fixedSize()
                    if let lezione = appunto.lezione {
                        Button("Apri") { modello.vai(.lezione(lezione)) }.help("Apri la lezione collegata")
                    }
                    // Dal modello e non da qui: questa vista si aggiorna solo quando si smette di scrivere.
                    Button { modello.stampa { $0.appunti(modello.appunti.filter { $0.id == appunto.id }) } } label: { Image(systemName: "printer") }
                        .help("Stampa l’appunto").accessibilityLabel("Stampa l’appunto")
                    Button { chiediElimina = true } label: { Image(systemName: "trash") }
                        .help("Elimina l’appunto").accessibilityLabel("Elimina l’appunto")
                }
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
            Divider()
            // Anche qui dal modello: con il testo di prima l'editor lo ricaricherebbe, e ⌘Z non riporterebbe più nulla.
            EditorAppunti(appunto: modello.appunti.first { $0.id == appunto.id } ?? appunto, comandi: comandi) { rtf, testo in
                modello.scriviAppunto(appunto.id, rtf: rtf, testo: testo)
            }
            .padding(.horizontal, 6)
        }
        .background(Colori.scheda)
        .confirmationDialog("Eliminare questo appunto?", isPresented: $chiediElimina) {
            Button("Elimina", role: .destructive) { modello.eliminaAppunto(appunto.id) }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Non si può recuperare.")
        }
    }
}
