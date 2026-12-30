import AppKit
import SQLForgeCore
import SwiftUI

/// Il punto d'ingresso dell'eseguibile.
public enum Avvio {
    @MainActor
    public static func esegui() {
        let argomenti = CommandLine.arguments
        if argomenti.contains("--autoverifica") { autoverifica() }
        AppSQLForge.main()
    }

    /// Controlla l'installazione dal Terminale, senza aprire finestre.
    private static func autoverifica() -> Never {
        guard let cartella = ModelloApp.cartellaMateriali else {
            print("La cartella Corso_SQL non è nel pacchetto dell’app.")
            exit(2)
        }
        do {
            let materiale = try CaricatoreCorso.carica(da: cartella)
            let rapporto = Autoverifica.esegui(materiale, cartella: cartella)
            print(rapporto.testo)
            exit(rapporto.riuscita ? 0 : 1)
        } catch {
            print(error.localizedDescription)
            exit(2)
        }
    }
}

struct AppSQLForge: App {
    @NSApplicationDelegateAdaptor(Delegato.self) private var delegato
    @StateObject private var modello = ModelloApp.predefinito()

    var body: some Scene {
        Window("SQLForge", id: "principale") {
            FinestraPrincipale(modello: modello)
                .onAppear { delegato.modello = modello }
        }
        .defaultSize(width: 1280, height: 820)
        .commands { ComandiApp(modello: modello) }
        Settings { Impostazioni(modello: modello) }
    }
}

@MainActor
final class Delegato: NSObject, NSApplicationDelegate {
    weak var modello: ModelloApp?

    func applicationWillFinishLaunching(_ notification: Notification) { Tema.scelto.applica() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) { modello?.salvaSubito() }
}
