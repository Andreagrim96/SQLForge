import AppKit
import SQLForgeCore
import SwiftUI

/// Il punto d'ingresso dell'eseguibile.
public enum Avvio {
    @MainActor
    public static func esegui() {
        if CommandLine.arguments.contains("--autoverifica") { autoverifica() }
        if let aperta = CopiaUnica.riserva(ModelloApp.cartellaDatiPredefinita) {
            mostra(aperta)
            exit(0)
        }
        AppSQLForge.main()
    }

    /// Porta davanti la copia già aperta, invece di aprirne una seconda sugli stessi dati.
    private static func mostra(_ processo: pid_t) {
        // Il collaudo ha dati suoi e lavora in disparte: non deve togliere la tastiera a chi usa il Mac.
        guard ProcessInfo.processInfo.environment["SQLFORGE_DATI"] == nil,
              let pacchetto = NSRunningApplication(processIdentifier: processo)?.bundleURL else { return }
        let apri = Process()
        apri.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        apri.arguments = [pacchetto.path]
        if (try? apri.run()) != nil { apri.waitUntilExit() }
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
