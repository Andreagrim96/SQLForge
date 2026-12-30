import SQLForgeCore
import SwiftUI

/// Sceglie uno dei tre archivi.
struct SceltaArchivio: View {
    let archivi: [Scenario]
    @Binding var scelto: String

    var body: some View {
        Picker("Archivio", selection: $scelto) {
            ForEach(archivi) { Text($0.titolo).tag($0.database) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("Archivio")
    }
}

/// La scheda di un archivio: racconto, regola, relazioni, tabelle e prime righe.
struct SchedaScenario: View {
    @EnvironmentObject private var modello: ModelloApp
    let scenario: Scenario
    var compatta = false

    var body: some View {
        VStack(alignment: .leading, spacing: compatta ? 14 : 22) {
            Text(scenario.scenario).font(corpo).lineSpacing(3).foregroundStyle(Colori.testo)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Avviso(.nota, "Regola", scenario.regola)
            VStack(alignment: .leading, spacing: 5) {
                Text("Relazioni").font(titolo).foregroundStyle(Colori.testo)
                ForEach(scenario.legami, id: \.self) { legame in
                    Text("\(legame.daTabella).\(legame.daColonna) → \(legame.aTabella).\(legame.aColonna)")
                        .font(.system(size: compatta ? 11.5 : 13, design: .monospaced)).foregroundStyle(Colori.testo)
                        .textSelection(.enabled)
                }
            }
            ForEach(scenario.tabelle, content: tabella)
        }
    }

    private var corpo: Font { compatta ? .system(size: 13) : .lettura }
    private var titolo: Font { compatta ? .system(size: 13, weight: .semibold) : .titoloScheda }

    private func tabella(_ tabella: TabellaScenario) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Nome(testo: tabella.nome, dimensione: compatta ? 14 : 17, grassetto: true)
                Spacer()
                Text("\(tabella.numero) righe").font(.didascalia).foregroundStyle(Colori.secondario)
            }
            Text(tabella.significato).font(.system(size: compatta ? 12.5 : 14.5)).lineSpacing(2)
                .foregroundStyle(Colori.testo).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if compatta {
                Fila(spazio: 5) {
                    ForEach(tabella.campi, id: \.self) { Nome(testo: $0, dimensione: 11.5, riquadro: true) }
                }
            }
            TabellaStatica(tabella: Tabella(colonne: tabella.campi, righe: tabella.anteprima), compatta: compatta)
            Tendina("Definizione SQL") { BloccoSQL(sql: FormattatoreSQL.formatta(tabella.definizione)) }
        }
        .padding(compatta ? 12 : 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Colori.scheda, in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous).strokeBorder(Colori.bordo))
    }
}

/// Il nome di una tabella o di un campo. Un clic lo scrive nell'editor in uso.
private struct Nome: View {
    @EnvironmentObject private var modello: ModelloApp
    let testo: String
    let dimensione: CGFloat
    var grassetto = false
    var riquadro = false

    var body: some View {
        if modello.areaAttiva != nil {
            Button { modello.areaAttiva?.inserisci(testo) } label: { etichetta }
                .buttonStyle(.plain)
                .help("Scrivi «\(testo)» nell’editor")
                .accessibilityLabel("Scrivi \(testo) nell’editor")
        } else {
            etichetta.textSelection(.enabled)
        }
    }

    private var etichetta: some View {
        Text(testo)
            .font(.system(size: dimensione, weight: grassetto ? .semibold : .regular, design: .monospaced))
            .foregroundStyle(modello.areaAttiva == nil ? Colori.testo : Colori.accento)
            .padding(.horizontal, riquadro ? 7 : 0).padding(.vertical, riquadro ? 3 : 0)
            .background(riquadro ? Colori.accentoTenue : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
    }
}
