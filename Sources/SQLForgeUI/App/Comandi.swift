import AppKit
import SwiftUI

/// Le voci di menu con le loro scorciatoie.
struct ComandiApp: Commands {
    @ObservedObject var modello: ModelloApp
    @AppStorage("dimensioneEditor") private var dimensione = 14.0

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nuovo appunto") {
                modello.appuntoAperto = modello.nuovoAppunto(titolo: "")
                modello.vai(.appunti)
            }
            .keyboardShortcut("n")
        }
        // «Trova», «Ortografia e grammatica» e «Trasformazioni» di macOS, che agiscono sul testo in cui si scrive.
        TextEditingCommands()
        CommandGroup(replacing: .printItem) {
            Button("Stampa…") { modello.stampaAttuale() }.keyboardShortcut("p")
        }
        CommandGroup(after: .sidebar) {
            Button(modello.pannelloAperto ? "Nascondi scheda dati e appunti" : "Mostra scheda dati e appunti") {
                modello.pannelloAperto.toggle()
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
            Divider()
            Button("Ingrandisci il testo dell’editor") { dimensione = min(22, dimensione + 1) }.keyboardShortcut("+")
            Button("Riduci il testo dell’editor") { dimensione = max(11, dimensione - 1) }.keyboardShortcut("-")
        }
        CommandMenu("Vai") {
            Button("Indietro") { modello.tornaIndietro() }.keyboardShortcut("[").disabled(!modello.puoTornareIndietro)
            Button("Avanti") { modello.vaiAvanti() }.keyboardShortcut("]").disabled(!modello.puoAndareAvanti)
            Divider()
            ForEach(Array(Self.pagine.enumerated()), id: \.element) { indice, pagina in
                Button(pagina.titolo) { modello.vai(pagina) }
                    .keyboardShortcut(KeyEquivalent(Character(String(indice + 1))))
            }
        }
        CommandMenu("SQL") {
            Button("Esegui") { modello.areaAttiva?.azioneEsegui?() }.keyboardShortcut(.return)
                .disabled(modello.areaAttiva == nil)
            Button("Verifica") { modello.areaAttiva?.azioneVerifica?() }.keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(modello.areaAttiva?.azioneVerifica == nil)
            Button("Interrompi") { modello.areaAttiva?.interrompi() }.keyboardShortcut(".")
                .disabled(modello.areaAttiva == nil)
            Divider()
            Button("Ripristina i dati") { modello.areaAttiva?.ripristina() }.keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(modello.areaAttiva == nil)
            Button("Impagina il testo") { modello.areaAttiva?.impagina() }.keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(modello.areaAttiva == nil)
        }
        CommandGroup(replacing: .help) {
            Button("Introduzione al corso") { modello.vai(.introduzione) }
            Button("Guida agli errori") { modello.vai(.errori) }
            Divider()
            Button("Controlla l’installazione…") { modello.controlloAperto = true }.disabled(modello.corso == nil)
        }
    }

    private static let pagine: [Destinazione] = [
        .inizio, .lezioni, .verifiche, .esame, .simulatore, .appunti, .schede, .stampa,
    ]
}
