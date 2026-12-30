import SQLForgeCore
import SwiftUI

/// L'ambiente libero: si scrive qualsiasi comando su una copia di uno degli archivi.
struct PaginaSimulatore: View {
    @EnvironmentObject private var modello: ModelloApp
    @ObservedObject var area: AreaLavoro
    let corso: ModelloApp.Corso
    @State private var oggetti: [OggettoArchivio] = []
    @State private var cronologiaAperta = false

    private static let vuoto = "vuoto"

    var body: some View {
        VStack(spacing: 0) {
            barra
            Divider()
            HSplitView {
                struttura.frame(minWidth: 180, idealWidth: 220, maxWidth: 320, maxHeight: .infinity)
                VSplitView {
                    EditorSQL(area: area, segnaposto: "Scrivi un comando, per esempio SELECT * FROM \(oggetti.first?.nome ?? "prodotti");",
                              righeMinime: 5, elastico: true, esegui: esegui, quandoAttivo: attiva)
                        .padding(14)
                        .frame(minHeight: 130, idealHeight: 230)
                    risultati.frame(minHeight: 140, maxHeight: .infinity)
                }
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Colori.sfondo)
        .onAppear {
            area.azioneEsegui = esegui
            attiva()
            aggiornaStruttura()
        }
        .onDisappear { area.azioneEsegui = nil }
        .onChange(of: area.revisione) { _ in aggiornaStruttura() }
    }

    // MARK: Barra

    private var barra: some View {
        HStack(spacing: 10) {
            Picker("Archivio", selection: Binding(get: { area.database ?? Self.vuoto }, set: { cambia($0, area.serie) })) {
                ForEach(corso.materiale.scenari) { Text($0.titolo).tag($0.database) }
                Divider()
                Text("Archivio vuoto").tag(Self.vuoto)
            }
            .fixedSize()
            if area.database != nil {
                Picker("Dati", selection: Binding(get: { area.serie }, set: { cambia(area.database ?? Self.vuoto, $0) })) {
                    ForEach(SerieDati.allCases, id: \.self) { Text($0.titolo).tag($0) }
                }
                .labelsHidden().fixedSize()
                .help("La seconda serie contiene gli stessi tipi di dati con valori diversi")
            }
            Spacer()
            Button { area.impagina() } label: { Label("Impagina", systemImage: "text.alignleft") }
                .disabled(!area.haTesto || area.inCorso)
                .help("Va a capo prima di ogni clausola, senza cambiare il significato")
            Button { cronologiaAperta = true } label: { Label("Cronologia", systemImage: "clock.arrow.circlepath") }
                .popover(isPresented: $cronologiaAperta, arrowEdge: .bottom) { cronologia }
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Colori.scheda)
    }

    private var cronologia: some View {
        let comandi = modello.progressi.simulatore.cronologia.reversed()
        return VStack(alignment: .leading, spacing: 0) {
            if comandi.isEmpty {
                NotaBreve("Qui trovi i comandi che esegui nel simulatore.").padding(18)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(comandi)) { comando in
                        Button { riprendi(comando) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(comando.sql).font(.system(size: 12, design: .monospaced)).lineLimit(3)
                                    .foregroundStyle(Colori.testo).multilineTextAlignment(.leading)
                                Text("\(nome(comando.archivio)), \(comando.data.formatted(date: .abbreviated, time: .shortened))\(comando.riuscito ? "" : ", con errore")")
                                    .font(.system(size: 11)).foregroundStyle(Colori.secondario)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
            }
            .frame(maxHeight: 380)
        }
        .frame(width: 400)
    }

    // MARK: Struttura

    private var struttura: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if oggetti.isEmpty {
                    NotaBreve("Nessuna tabella. Creane una con CREATE TABLE.").padding(.horizontal, 6)
                }
                ForEach(oggetti) { oggetto in
                    OggettoView(oggetto: oggetto, area: area)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Colori.scheda)
    }

    // MARK: Risultati

    private var risultati: some View {
        VStack(alignment: .leading, spacing: 12) {
            BarraEsecuzione(area: area, principale: true, esegui: esegui) {
                PulsanteAppunti(area: area, titolo: nome(area.database ?? Self.vuoto), lezione: nil).buttonStyle(StilePulsante())
                Button { modello.stampaAttuale() } label: { Label("Stampa", systemImage: "printer") }
                    .buttonStyle(StilePulsante())
                    .disabled(area.testoEseguito == nil)
            }
            if area.esecuzione == nil, area.errore == nil {
                Text("Il risultato compare qui. Puoi leggere, modificare e creare tabelle: lavori su una copia, gli archivi del corso non cambiano.")
                    .font(.system(size: 14)).foregroundStyle(Colori.secondario)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else if soloTabella {
                pannello
            } else {
                ScrollView { pannello.padding(.bottom, 10) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Una sola tabella occupa tutto lo spazio e scorre da sé.
    private var soloTabella: Bool {
        area.errore == nil && area.esecuzione?.istruzioni.count == 1
            && (area.esecuzione?.istruzioni.first?.tabella?.righeTotali ?? 0) > 0
    }

    private var pannello: some View {
        PannelloEsecuzione(esecuzione: area.esecuzione, errore: area.errore, risultatoVuoto: modello.risultatoVuoto,
                           titolo: "Risultato", elastico: soloTabella, superato: area.superato)
    }

    // MARK: Azioni

    private func attiva() {
        modello.areaAttiva = area
        if let database = area.database { modello.archivioInVista = database }
    }

    private func aggiornaStruttura() { oggetti = area.struttura() }

    private func nome(_ database: String) -> String { corso.materiale.scenario(database)?.titolo ?? "Archivio vuoto" }

    private func esegui() {
        attiva()
        let archivio = area.database ?? Self.vuoto, sql = area.selezione ?? area.testo
        area.esegui { esito in
            let comando = ComandoEseguito(archivio: archivio, sql: sql.trimmingCharacters(in: .whitespacesAndNewlines),
                                          riuscito: esito.errore == nil)
            modello.aggiorna { $0.simulatore.registra(comando) }
        }
    }

    /// Ogni archivio conserva il proprio testo: cambiando scenario non si perde nulla.
    private func cambia(_ nuovo: String, _ serie: SerieDati) {
        guard nuovo != (area.database ?? Self.vuoto) || serie != area.serie else { return }
        let stessoArchivio = nuovo == (area.database ?? Self.vuoto)
        modello.aggiorna { $0.simulatore.archivio = nuovo; $0.simulatore.serie = serie }
        area.cambia(database: nuovo == Self.vuoto ? nil : nuovo, serie: serie,
                    testo: stessoArchivio ? nil : modello.progressi.simulatore.bozze[nuovo] ?? "")
        attiva()
    }

    private func riprendi(_ comando: ComandoEseguito) {
        cronologiaAperta = false
        cambia(comando.archivio, area.serie)
        area.testo = comando.sql
    }

}

/// Una tabella o vista dell'archivio, con i campi e le righe presenti adesso.
private struct OggettoView: View {
    let oggetto: OggettoArchivio
    let area: AreaLavoro
    @State private var aperto = true

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Button { aperto.toggle() } label: {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(aperto ? 90 : 0)).frame(width: 14, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Colori.secondario)
                .accessibilityLabel(aperto ? "Chiudi \(oggetto.nome)" : "Apri \(oggetto.nome)")
                Button { area.inserisci(oggetto.nome) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: oggetto.vista ? "eye" : "tablecells").font(.system(size: 11))
                        Text(oggetto.nome).font(.system(size: 13, weight: .semibold, design: .monospaced))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Colori.accento)
                .help("Scrivi «\(oggetto.nome)» nell’editor")
                Spacer(minLength: 4)
                if let righe = oggetto.righe {
                    Text(righe.formatted()).font(.system(size: 11).monospacedDigit()).foregroundStyle(Colori.secondario)
                        .help(righe == 1 ? "1 riga" : "\(righe) righe")
                        .accessibilityLabel(righe == 1 ? "1 riga" : "\(righe) righe")
                }
            }
            if aperto {
                ForEach(oggetto.colonne) { colonna in
                    Button { area.inserisci(colonna.nome) } label: {
                        HStack(spacing: 5) {
                            Text(colonna.nome).font(.system(size: 12, design: .monospaced)).foregroundStyle(Colori.testo)
                            if colonna.chiave {
                                Image(systemName: "key.fill").font(.system(size: 8)).foregroundStyle(Colori.arancio)
                                    .accessibilityLabel("chiave primaria")
                            }
                            Spacer(minLength: 4)
                            Text(colonna.tipo.lowercased()).font(.system(size: 10.5)).foregroundStyle(Colori.secondario)
                        }
                        .padding(.leading, 22).padding(.vertical, 1.5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Scrivi «\(colonna.nome)» nell’editor")
                }
            }
        }
        .padding(.vertical, 4)
    }
}
