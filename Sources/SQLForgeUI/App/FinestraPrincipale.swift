import SQLForgeCore
import SwiftUI

/// La finestra dell'app, oppure la diagnosi se i materiali non sono completi.
public struct FinestraPrincipale: View {
    @ObservedObject private var modello: ModelloApp
    @AppStorage("aspetto") private var aspetto = Tema.sistema

    public init(modello: ModelloApp) { self.modello = modello }

    public var body: some View {
        Group {
            switch modello.fase {
            case .pronto(let corso): Struttura(corso: corso)
            case .bloccato(let diagnosi): PaginaDiagnosi(testo: diagnosi)
            }
        }
        .environmentObject(modello)
        .tint(Colori.accento)
        .onChange(of: aspetto) { $0.applica() }
        .mostraAvvisi(modello, quando: modello.documento == nil && !modello.controlloAperto)
        .sheet(item: $modello.documento) { FoglioAnteprima(documento: $0).environmentObject(modello) }
        .sheet(isPresented: $modello.controlloAperto) { FoglioAutoverifica().environmentObject(modello) }
    }
}

extension View {
    /// Gli avvisi dell'app. Con un foglio aperto li mostra il foglio: dietro non si vedrebbero.
    func mostraAvvisi(_ modello: ModelloApp, quando attivi: Bool = true) -> some View {
        alert("Avviso", isPresented: Binding(get: { attivi && modello.avviso != nil }, set: { if !$0 { modello.avviso = nil } })) {
            Button("Va bene") { modello.avviso = nil }
        } message: {
            Text(modello.avviso ?? "")
        }
    }
}

enum Tema: String, CaseIterable, Identifiable {
    case sistema = "Come il sistema", chiaro = "Chiaro", scuro = "Scuro"
    var id: String { rawValue }

    /// Quello scelto nelle Impostazioni.
    static var scelto: Tema { UserDefaults.standard.string(forKey: "aspetto").flatMap(Tema.init) ?? .sistema }

    /// Vale per tutta l'app, comprese le finestre di sistema come quella di stampa.
    @MainActor func applica() {
        switch self {
        case .sistema: NSApp.appearance = nil
        case .chiaro: NSApp.appearance = NSAppearance(named: .aqua)
        case .scuro: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Barra laterale, pagina e pannello di consultazione.
private struct Struttura: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso
    @AppStorage("larghezzaPannello") private var larghezzaPannello = 330.0

    var body: some View {
        NavigationSplitView {
            BarraLaterale().navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 280)
        } detail: {
            GeometryReader { spazio in
                // In una finestra stretta il pannello cede spazio alla pagina.
                let larghezza = min(larghezzaPannello, max(270, spazio.size.width * 0.42))
                HStack(spacing: 0) {
                    pagina.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if modello.pannelloAperto, modello.destinazione.conPannello {
                        Maniglia(larghezza: Binding(get: { larghezza }, set: { larghezzaPannello = $0 }))
                        PannelloLaterale(corso: corso).frame(width: larghezza)
                    }
                }
            }
            .background(Colori.sfondo)
            .navigationTitle(titolo)
            .toolbar { strumenti }
        }
        .frame(minWidth: 900, minHeight: 600)
    }

    @ViewBuilder private var pagina: some View {
        let contenuti = corso.contenuti
        switch modello.destinazione {
        case .inizio: PaginaInizio(corso: corso)
        case .introduzione: PaginaIntroduzione(corso: corso)
        case .lezioni: PaginaLezioni(corso: corso)
        case .lezione(let id):
            if let lezione = contenuti.lezione(id) { PaginaLezione(lezione: lezione, corso: corso).id(id) }
        case .verifiche: PaginaVerifiche(corso: corso)
        case .verifica(let id):
            if let modulo = contenuti.modulo(id) { PaginaProva(prova: ProvaCorrente(modulo, corso)).id(id) }
        case .esame: PaginaProva(prova: ProvaCorrente(esame: corso)).id(Revisore.esame)
        case .simulatore: PaginaSimulatore(area: modello.simulatore, corso: corso).id(ObjectIdentifier(modello.simulatore))
        case .appunti: PaginaAppunti(corso: corso)
        case .schede: PaginaSchede(corso: corso)
        case .glossario:
            PaginaVoci(titolo: "Glossario", testo: "Le parole che ricorrono nel corso.", voci: contenuti.glossario).id("glossario")
        case .errori:
            PaginaVoci(titolo: "Guida agli errori", testo: "Che cosa controllare quando una query non funziona o dà un risultato inatteso.",
                       voci: contenuti.diagnosi).id("errori")
        case .fonti: PaginaFonti(corso: corso)
        case .stampa: PaginaStampa(corso: corso)
        }
    }

    private var titolo: String {
        switch modello.destinazione {
        case .lezione(let id): return "Lezione \(id.dropFirst())"
        case .verifica(let id): return "Verifica del modulo \(id.dropFirst())"
        default: return modello.destinazione.titolo
        }
    }

    @ToolbarContentBuilder private var strumenti: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { modello.tornaIndietro() } label: { Label("Indietro", systemImage: "chevron.left") }
                .disabled(!modello.puoTornareIndietro).help("Indietro (⌘[)")
            Button { modello.vaiAvanti() } label: { Label("Avanti", systemImage: "chevron.right") }
                .disabled(!modello.puoAndareAvanti).help("Avanti (⌘])")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { modello.stampaAttuale() } label: { Label("Stampa", systemImage: "printer") }.help("Stampa (⌘P)")
            Button { modello.pannelloAperto.toggle() } label: { Label("Scheda dati e appunti", systemImage: "sidebar.right") }
                .disabled(!modello.destinazione.conPannello)
                .help("Mostra o nasconde la scheda dei dati e gli appunti (⌥⌘0)")
        }
    }
}

extension Destinazione {
    /// Le pagine in cui serve avere accanto dati e appunti.
    var conPannello: Bool {
        switch self {
        case .lezione, .verifica, .esame, .simulatore: return true
        default: return false
        }
    }
}

/// Il bordo trascinabile fra pagina e pannello.
private struct Maniglia: View {
    @Binding var larghezza: Double
    @State private var iniziale: Double?

    var body: some View {
        Colori.bordo.frame(width: 1)
            .overlay {
                Color.clear.frame(width: 9).contentShape(Rectangle())
                    .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { gesto in
                            let base = iniziale ?? larghezza
                            iniziale = base
                            larghezza = min(560, max(270, base - gesto.translation.width))
                        }
                        .onEnded { _ in iniziale = nil })
            }
            .accessibilityHidden(true)
    }
}

private struct BarraLaterale: View {
    @EnvironmentObject private var modello: ModelloApp

    private static let gruppi: [(String?, [Destinazione])] = [
        (nil, [.inizio]),
        ("Percorso", [.introduzione, .lezioni, .verifiche, .esame]),
        ("Pratica", [.simulatore, .appunti, .stampa]),
        ("Consultazione", [.schede, .glossario, .errori, .fonti]),
    ]

    // Niente ScrollView: nella barra laterale macOS ne sposterebbe il contenuto sotto il bordo, e
    // tutte le voci ci stanno anche con la finestra alla dimensione minima.
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Self.gruppi, id: \.1) { titolo, voci in
                if let titolo {
                    Text(titolo).font(.system(size: 11, weight: .semibold)).foregroundStyle(Colori.secondario)
                        .padding(.leading, 9).padding(.top, 16).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(voci, id: \.self) { VoceLaterale(voce: $0) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Una sezione nella barra laterale.
///
/// È un pulsante e non la riga di un elenco: da dentro una lezione, un clic su «Lezioni», che è
/// già evidenziata, deve riportare all'elenco.
private struct VoceLaterale: View {
    @EnvironmentObject private var modello: ModelloApp
    let voce: Destinazione
    @State private var sopra = false

    var body: some View {
        let attiva = modello.destinazione.voceLaterale == voce
        Button { modello.vai(voce) } label: {
            HStack(spacing: 9) {
                Image(systemName: voce.simbolo).font(.system(size: 14))
                    .foregroundStyle(attiva ? Colori.accento : Colori.secondario).frame(width: 20)
                Text(voce.titolo).font(.system(size: 13.5, weight: attiva ? .semibold : .regular))
                    .foregroundStyle(Colori.testo)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(attiva ? Colori.accento.opacity(0.16) : sopra ? Colori.testo.opacity(0.06) : .clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { sopra = $0 }
        .accessibilityLabel(voce.titolo)
        .accessibilityAddTraits(attiva ? .isSelected : [])
    }
}

/// Mostrata al posto del corso quando i materiali sono incompleti o alterati.
private struct PaginaDiagnosi: View {
    let testo: String

    var body: some View {
        Pagina {
            IntestazionePagina("Il corso non è completo",
                               testo: "SQLForge controlla i materiali a ogni avvio e non apre un corso incompleto. I tuoi progressi non sono stati toccati.")
            Riquadro {
                Text(testo).font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(Colori.testo)
            }
            Text("Per ripristinarlo, scarica di nuovo SQLForge e sostituisci l’app nella cartella Applicazioni.")
                .font(.lettura).foregroundStyle(Colori.testo)
        }
        .frame(minWidth: 700, minHeight: 480)
    }
}
