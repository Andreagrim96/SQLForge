import SQLForgeCore
import SwiftUI

/// Il pannello a destra: le schede dei dati e gli appunti, consultabili mentre si scrive SQL.
struct PannelloLaterale: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso

    var body: some View {
        VStack(spacing: 0) {
            Picker("Pannello", selection: $modello.schedaPannello) {
                Text("Scheda dati").tag(ModelloApp.SchedaPannello.dati)
                Text("Appunti").tag(ModelloApp.SchedaPannello.appunti)
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(12)
            Divider()
            switch modello.schedaPannello {
            case .dati: dati
            case .appunti: AppuntoRapido(corso: corso)
            }
        }
        .background(Colori.incavo)
    }

    private var dati: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SceltaArchivio(archivi: corso.materiale.scenari, scelto: $modello.archivioInVista)
                if let scenario = corso.materiale.scenario(modello.archivioInVista) {
                    SchedaScenario(scenario: scenario, compatta: true)
                }
            }
            .padding(14)
        }
    }
}

/// L'appunto della lezione aperta, oppure l'ultimo usato.
private struct AppuntoRapido: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso
    @StateObject private var comandi = ComandiTesto()

    private var lezione: Lezione? {
        if case .lezione(let id) = modello.destinazione { return corso.contenuti.lezione(id) }
        return nil
    }

    private var appunto: Appunto? {
        if let lezione { return modello.appunto(dellaLezione: lezione.id) }
        return modello.appunti.first { $0.id == modello.appuntoAperto } ?? modello.appunti.first
    }

    var body: some View {
        if let appunto {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(appunto.titolo.isEmpty ? "Senza titolo" : appunto.titolo).font(.titoloScheda).lineLimit(1)
                        .foregroundStyle(Colori.testo)
                    Spacer()
                    Button("Apri") { modello.appuntoAperto = appunto.id; modello.vai(.appunti) }
                        .help("Apri nella sezione Appunti")
                }
                BarraFormato(comandi: comandi)
                EditorAppunti(appunto: appunto, comandi: comandi) { rtf, testo in
                    modello.scriviAppunto(appunto.id, rtf: rtf, testo: testo)
                }
                .background(Colori.scheda, in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous).strokeBorder(Colori.bordo))
                .id(appunto.id)
            }
            .padding(14)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(lezione == nil ? "Non hai ancora scritto appunti." : "Non hai ancora appunti per questa lezione.")
                    .font(.system(size: 14)).foregroundStyle(Colori.secondario)
                Button("Nuovo appunto") {
                    if let lezione { modello.apriAppuntoLezione(lezione) }
                    else { modello.appuntoAperto = modello.nuovoAppunto(titolo: "Appunti") }
                }
                .buttonStyle(StilePulsante())
                Spacer()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
