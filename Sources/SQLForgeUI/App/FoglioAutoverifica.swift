import SQLForgeCore
import SwiftUI

/// Rifà nel programma installato i controlli sui contenuti, sulle query e sugli archivi originali.
struct FoglioAutoverifica: View {
    @EnvironmentObject private var modello: ModelloApp
    @Environment(\.dismiss) private var chiudi
    @State private var avanzamento = 0.0
    @State private var rapporto: RapportoAutoverifica?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Controllo dell’installazione").font(.titoloSezione).foregroundStyle(Colori.testo)
            if let rapporto {
                Avviso(rapporto.riuscita ? .successo : .errore,
                       rapporto.riuscita ? "Tutti i controlli sono riusciti" : "Alcuni controlli non sono riusciti")
                ScrollView {
                    Text(rapporto.testo).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        .foregroundStyle(Colori.testo).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 260)
            } else {
                Text("Eseguo gli esempi e le soluzioni sulle due serie di dati e controllo che gli archivi originali siano intatti.")
                    .font(.system(size: 14)).foregroundStyle(Colori.secondario).fixedSize(horizontal: false, vertical: true)
                ProgressView(value: avanzamento).tint(Colori.accento)
            }
            HStack {
                Spacer()
                Button("Chiudi") { chiudi() }.keyboardShortcut(.defaultAction).buttonStyle(StilePulsante())
            }
        }
        .padding(22)
        .frame(width: 560)
        .background(Colori.scheda)
        .mostraAvvisi(modello)
        .task { await esegui() }
    }

    private func esegui() async {
        guard let corso = modello.corso else { return }
        let materiale = corso.materiale, cartella = corso.cartella
        rapporto = await inSottofondo {
            Autoverifica.esegui(materiale, cartella: cartella) { fatte, totale in
                Task { @MainActor in avanzamento = Double(fatte) / Double(max(1, totale)) }
            }
        }
    }
}
