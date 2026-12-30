import SQLForgeCore
import SwiftUI

/// Introduzione e metodo di studio, con le prime righe di «prodotti» accanto alla spiegazione.
struct PaginaIntroduzione: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso

    private var prodotti: TabellaScenario? { corso.materiale.scenario("negozio")?.tabella("prodotti") }

    /// Il testo annuncia le righe «riportate qui sotto»: la tabella va subito dopo quella voce.
    private var vocePrimeRighe: Voce? {
        corso.contenuti.introduzione.first { $0.testo.contains("prime tre righe") } ?? corso.contenuti.introduzione.last
    }

    var body: some View {
        Pagina {
            IntestazionePagina("Introduzione", sovratitolo: "SQL da zero")
            ForEach(corso.contenuti.introduzione) { voce in
                VoceView(voce: voce)
                if voce == vocePrimeRighe, let prodotti {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Le prime tre righe di prodotti").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Colori.testo)
                        TabellaStatica(tabella: Tabella(colonne: prodotti.campi, righe: Array(prodotti.anteprima.prefix(3))))
                    }
                }
            }
            Divider()
            TitoloSezione("Come studiare con questo corso")
            ForEach(corso.contenuti.metodo) { VoceView(voce: $0) }
            Divider()
            Fila(spazio: 10) {
                if let prima = corso.contenuti.lezioni.first {
                    Button { modello.vai(.lezione(prima.id)) } label: {
                        Label("Inizia dalla lezione \(prima.id.dropFirst()): \(prima.titolo)", systemImage: "arrow.right")
                    }
                    .buttonStyle(StilePulsante(principale: true, grande: true))
                }
                Button("Guarda le schede dei dati") { modello.vai(.schede) }.buttonStyle(StilePulsante(grande: true))
            }
        }
        .onAppear {
            guard modello.progressi.introduzioneLetta == nil else { return }
            modello.aggiorna { $0.introduzioneLetta = Date() }
        }
    }
}

/// Le schede dei tre archivi, a tutta pagina.
struct PaginaSchede: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso

    var body: some View {
        Pagina {
            IntestazionePagina("Schede dei dati", testo: "Che cosa contengono i tre archivi del corso, al 10 marzo 2026.")
            SceltaArchivio(archivi: corso.materiale.scenari, scelto: $modello.archivioInVista).frame(maxWidth: 420)
            if let scenario = corso.materiale.scenario(modello.archivioInVista) {
                SchedaScenario(scenario: scenario)
            }
        }
    }
}

/// Un elenco di titolo e testo, con ricerca: glossario ed errori comuni.
struct PaginaVoci: View {
    let titolo: String
    let testo: String
    let voci: [Voce]
    @State private var ricerca = ""

    private var trovate: [Voce] {
        guard !ricerca.isEmpty else { return voci }
        return voci.filter { voce in
            [voce.titolo, voce.testo].contains {
                $0.range(of: ricerca, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    var body: some View {
        Pagina {
            HStack(alignment: .bottom) {
                IntestazionePagina(titolo, testo: testo)
                Spacer()
                CampoRicerca(testo: $ricerca, segnaposto: "Cerca").frame(width: 190)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(trovate) { voce in
                    VoceView(voce: voce).padding(.vertical, 16)
                    Colori.bordo.frame(height: 1)
                }
            }
            if trovate.isEmpty {
                Text("Nessuna voce contiene «\(ricerca)».").font(.lettura).foregroundStyle(Colori.secondario)
            }
        }
    }
}

struct PaginaFonti: View {
    let corso: ModelloApp.Corso

    var body: some View {
        Pagina {
            IntestazionePagina("Fonti", testo: "La documentazione ufficiale di SQLite, in inglese. Per aprirla serve internet.")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(corso.contenuti.fonti) { fonte in
                    Link(destination: fonte.indirizzo) {
                        HStack {
                            Text(fonte.nome).font(.system(size: 15, weight: .medium)).foregroundStyle(Colori.accento)
                            Spacer()
                            Text(fonte.indirizzo.absoluteString).font(.system(size: 12.5)).foregroundStyle(Colori.secondario)
                            Image(systemName: "arrow.up.right").font(.system(size: 11)).foregroundStyle(Colori.secondario)
                        }
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(fonte.nome)
                    Colori.bordo.frame(height: 1)
                }
            }
        }
    }
}
