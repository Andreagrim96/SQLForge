import SQLForgeCore
import SwiftUI

/// L'esempio guidato: il risultato di riferimento resta separato da quello di chi studia.
struct SchedaEsempio: View {
    @EnvironmentObject private var modello: ModelloApp
    let lezione: Lezione
    @StateObject private var area: AreaLavoro
    private let originale: String

    init(lezione: Lezione, modello: ModelloApp) {
        self.lezione = lezione
        let esempio = lezione.esempio
        let originale = FormattatoreSQL.formatta(esempio.sql)
        self.originale = originale
        _area = StateObject(wrappedValue: AreaLavoro(
            id: esempio.id, database: esempio.database, politica: .laboratorio,
            testo: modello.progressi.esempi[esempio.id] ?? originale, corso: modello.corso
        ) { [weak modello] testo in
            modello?.aggiorna(silenzioso: true) { $0.esempi[esempio.id] = testo == originale ? nil : testo }
        })
    }

    private var esempio: Esempio { lezione.esempio }
    private var modificato: Bool { area.testo != originale }

    var body: some View {
        Riquadro {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Sovratitolo(esempio.id)
                    Spacer()
                    EtichettaArchivio(scenario: area.scenario)
                }
                EditorSQL(area: area, righeMinime: 2, esegui: esegui, quandoAttivo: attiva)
                BarraEsecuzione(area: area, principale: true, esegui: esegui) {
                    if modificato {
                        Button { area.sostituisci(originale) } label: {
                            Label("Ripristina il testo originale", systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(StilePulsante())
                    }
                }
                if modificato {
                    NotaBreve("Hai cambiato l’esempio. Il risultato di riferimento qui sotto è quello del testo originale.")
                }
                if area.esecuzione != nil || area.errore != nil {
                    PannelloEsecuzione(esecuzione: area.esecuzione, errore: area.errore,
                                       risultatoVuoto: modello.risultatoVuoto, superato: area.superato)
                    PulsanteAppunti(area: area, titolo: "Esempio \(esempio.id)", lezione: lezione.id)
                        .buttonStyle(StileCollegamento())
                }
                riferimento
                VStack(alignment: .leading, spacing: 6) {
                    Text("Spiegazione").font(.titoloScheda).foregroundStyle(Colori.testo)
                    Paragrafo(esempio.spiegazione)
                }
                if let controllo = esempio.controllo { successivo(controllo) }
            }
        }
        .onAppear { area.azioneEsegui = esegui }
        .onDisappear { modello.congeda(area) }
    }

    @ViewBuilder private var riferimento: some View {
        if !esempio.atteso.letture.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text("Risultato di riferimento").font(.titoloScheda).foregroundStyle(Colori.testo)
                ForEach(Array(esempio.atteso.letture.enumerated()), id: \.offset) { _, tabella in
                    TabellaStatica(tabella: tabella)
                }
            }
        }
    }

    /// Un comando da lanciare dopo l'esempio, sulla stessa copia, per vedere che cosa è cambiato.
    private func successivo(_ controllo: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Controllo successivo").font(.titoloScheda).foregroundStyle(Colori.testo)
            BloccoSQL(sql: FormattatoreSQL.formatta(controllo))
            Button { area.eseguiControllo(controllo) } label: {
                Label("Esegui il controllo", systemImage: "play")
            }
            .buttonStyle(StilePulsante())
            .disabled(area.inCorso || area.esecuzione == nil)
            .help("Prima esegui l’esempio: il controllo legge la stessa copia.")
            if area.esecuzione == nil {
                NotaBreve("Prima esegui l’esempio: il controllo legge la stessa copia.")
            }
            if let esito = area.esitoControllo {
                PannelloEsecuzione(esecuzione: esito, errore: area.erroreControllo, titolo: "Il tuo controllo")
            }
            if let riscontro = esempio.atteso.riscontro {
                Text(esempio.atteso.controlloStabile == nil ? "Controllo di riferimento" : "Controllo di riferimento. Il testo del piano può cambiare con la versione di SQLite.")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Colori.testo)
                    .fixedSize(horizontal: false, vertical: true)
                TabellaStatica(tabella: riscontro)
            }
        }
    }

    private func attiva() {
        modello.areaAttiva = area
        modello.archivioInVista = esempio.database
    }

    /// L'esempio intero riparte ogni volta da dati puliti, così il risultato si può ripetere. Una
    /// parte selezionata o una transazione aperta continuano invece sulla stessa copia.
    private func esegui() {
        attiva()
        modello.segnaPunto(lezione.id, "esempio")
        area.esegui(ricomincia: area.selezione == nil && !area.transazioneAperta)
    }
}
