import AppKit
import SQLForgeCore
import SwiftUI
import UniformTypeIdentifiers

struct Impostazioni: View {
    @ObservedObject var modello: ModelloApp
    @AppStorage("dimensioneEditor") private var dimensione = 14.0
    @AppStorage("aspetto") private var aspetto = Tema.sistema
    @State private var chiediAzzera = false
    @State private var messaggio: String?

    var body: some View {
        Form {
            Section {
                Picker("Aspetto", selection: $aspetto) { ForEach(Tema.allCases) { Text($0.rawValue).tag($0) } }
                Slider(value: $dimensione, in: 11...22, step: 1) { Text("Testo dell’editor: \(Int(dimensione)) punti") }
                Text(EvidenziatoreSQL.attribuito("SELECT nome, scorte FROM prodotti;", dimensione: dimensione))
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Colori.notte, in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
            }
            Section("Progressi e appunti") {
                HStack {
                    Button("Esporta i progressi…", action: esporta)
                    Button("Importa i progressi…", action: importa)
                    Button("Mostra nel Finder") { NSWorkspace.shared.activateFileViewerSelecting([modello.cartellaDati]) }
                }
                Button("Azzera i progressi…", role: .destructive) { chiediAzzera = true }
                Text("Progressi e appunti restano su questo Mac. Azzerare i progressi non cancella gli appunti.")
                    .font(.didascalia).foregroundStyle(Colori.secondario).fixedSize(horizontal: false, vertical: true)
                if let messaggio { Text(messaggio).font(.didascalia) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Azzerare tutti i progressi?", isPresented: $chiediAzzera) {
            Button("Azzera", role: .destructive) {
                prova(seRiesce: "Progressi azzerati.", altrimenti: "Azzeramento non riuscito.") { try modello.azzeraProgressi() }
            }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Risposte, tentativi, verifiche ed esami ripartono da zero. Una copia resta nella cartella dei dati e si può reimportare.")
        }
    }

    private func esporta() {
        let pannello = NSSavePanel()
        pannello.allowedContentTypes = [.json]
        pannello.nameFieldStringValue = "Progressi SQLForge.json"
        guard pannello.runModal() == .OK, let file = pannello.url else { return }
        prova(seRiesce: "Progressi esportati.", altrimenti: "Esportazione non riuscita.") { try modello.esporta(in: file) }
    }

    private func importa() {
        let pannello = NSOpenPanel()
        pannello.allowedContentTypes = [.json]
        pannello.message = "I progressi importati sostituiscono quelli attuali. Una copia resta nella cartella dei dati."
        guard pannello.runModal() == .OK, let file = pannello.url else { return }
        prova(seRiesce: "Progressi importati.", altrimenti: "Importazione non riuscita.") { try modello.importa(da: file) }
    }

    private func prova(seRiesce: String, altrimenti: String, _ azione: () throws -> Void) {
        do {
            try azione()
            messaggio = seRiesce
        } catch { messaggio = "\(altrimenti) \(error.localizedDescription)" }
    }
}
