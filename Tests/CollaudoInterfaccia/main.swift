import AppKit
import SQLForgeCore
import SQLForgeUI

// Uso: CollaudoInterfaccia <cartella delle foto> <parte> [profilo]
// Parti: inizio, 1-32 (un intervallo di lezioni), percorso, pratica, aiuti, verifica, esame, simulatore, appunti, stampa,
//        contorno (installazione, impostazioni, menu), stretta (finestra piccola),
//        scrivi-e-chiudi e poi ripresa (con lo stesso profilo).
// seconda-copia non è una parte: la avvia «scrivi-e-chiudi» per aprire l'app due volte sugli stessi dati.

setvbuf(stdout, nil, _IOLBF, 0)
let argomenti = CommandLine.arguments
guard argomenti.count >= 3 else {
    print("Uso: CollaudoInterfaccia <cartella delle foto> <parte> [profilo]")
    exit(2)
}
let cartella = URL(fileURLWithPath: argomenti[1], isDirectory: true)
let parte = argomenti[2]
let profilo = argomenti.count > 3 ? argomenti[3] : "profilo-\(parte)"
let dati = cartella.appendingPathComponent(profilo)
try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
if !["ripresa", "seconda-copia"].contains(parte) { try? FileManager.default.removeItem(at: dati) }
// L'app legge i progressi da qui invece che dal profilo di chi usa il Mac.
setenv("SQLFORGE_DATI", dati.path, 1)

// Gli argomenti sono per il collaudo: macOS non deve prenderli per documenti da aprire.
UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])

// Una parte che non finisce è un difetto: meglio dirlo che restare in attesa.
let limite = 75 * Automa.lentezza
DispatchQueue.global().asyncAfter(deadline: .now() + limite) {
    print("  ✗ \(parte) non è terminata in \(Int(limite)) secondi")
    exit(3)
}

MainActor.assumeIsolated {
    if parte == "seconda-copia" {
        // Deve chiudersi da sola. Se invece si apre, lo dice con un'uscita diversa da zero.
        DispatchQueue.main.async { exit(4) }
        return Avvio.esegui()
    }
    Task { @MainActor in
        do {
            NSApp.setActivationPolicy(.accessory)
            guard let materiali = ModelloApp.cartellaMateriali else { throw Problema("Materiali non trovati") }
            let collaudo = Collaudo(automa: try await Automa(cartella: cartella), materiale: try CaricatoreCorso.carica(da: materiali))
            await collaudo.esegui(parte)
            // La chiusura normale salva i progressi, come quando l'utente esce.
            if !collaudo.falliti.isEmpty { exit(1) }
            NSApp.terminate(nil)
        } catch {
            print("  ✗ \(error.localizedDescription)")
            exit(1)
        }
    }
    Avvio.esegui()
}
