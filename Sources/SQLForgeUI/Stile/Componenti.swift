import SQLForgeCore
import SwiftUI

/// Un riquadro con bordo sottile, la base di quasi tutte le schermate.
struct Riquadro<Contenuto: View>: View {
    var margine: CGFloat = 20
    @ViewBuilder let contenuto: Contenuto

    var body: some View {
        contenuto
            .padding(margine)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Colori.scheda, in: RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous).strokeBorder(Colori.bordo))
    }
}

/// La piccola etichetta in maiuscolo sopra i titoli, come nel manuale.
struct Sovratitolo: View {
    let testo: String
    init(_ testo: String) { self.testo = testo }

    var body: some View {
        Text(testo.uppercased())
            .font(.system(size: 11, weight: .bold))
            .tracking(1.1)
            .foregroundStyle(Colori.accento)
            .accessibilityLabel(testo)
    }
}

/// Il titolo di una sezione dentro una pagina.
struct TitoloSezione: View {
    let testo: String
    init(_ testo: String) { self.testo = testo }

    var body: some View {
        Text(testo)
            .font(.titoloSezione)
            .foregroundStyle(Colori.testo)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Il nome dello scenario attivo, sempre visibile accanto a ogni attività.
struct EtichettaArchivio: View {
    let scenario: Scenario?
    var serie: SerieDati = .iniziale

    var body: some View {
        let aspetto = AspettoArchivio.di(scenario?.database ?? "")
        HStack(spacing: 6) {
            Image(systemName: aspetto.simbolo).imageScale(.small)
            Text(scenario?.titolo ?? "Archivio vuoto").fontWeight(.semibold)
            if serie == .variante { Text("· dati diversi") }
        }
        .font(.system(size: 12))
        .foregroundStyle(aspetto.colore)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(aspetto.colore.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scenario \(scenario?.titolo ?? "vuoto")\(serie == .variante ? ", dati diversi" : "")")
    }
}

/// Un riquadro colorato per avvertenze, errori ed esiti.
struct Avviso<Aggiunta: View>: View {
    enum Genere { case attenzione, errore, successo, nota }

    let genere: Genere
    let titolo: String
    var testo: String?
    @ViewBuilder var aggiunta: Aggiunta

    private var simbolo: String {
        switch genere {
        case .attenzione: return "exclamationmark.triangle.fill"
        case .errore: return "xmark.octagon.fill"
        case .successo: return "checkmark.circle.fill"
        case .nota: return "info.circle.fill"
        }
    }

    private var colore: Color {
        switch genere {
        case .attenzione: return Colori.bordoAvviso
        case .errore: return Colori.errore
        case .successo: return Colori.successo
        case .nota: return Colori.accento
        }
    }

    private var sfondo: Color {
        switch genere {
        case .attenzione: return Colori.avviso
        case .errore: return Colori.sfondoErrore
        case .successo: return Colori.sfondoSuccesso
        case .nota: return Colori.accentoTenue
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Image(systemName: simbolo).foregroundStyle(colore).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(titolo).font(.system(size: 14, weight: .semibold)).foregroundStyle(Colori.testo)
                if let testo {
                    Text(testo).font(.system(size: 14)).foregroundStyle(Colori.testo)
                        .fixedSize(horizontal: false, vertical: true)
                }
                aggiunta
            }
            .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(sfondo, in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
    }
}

extension Avviso where Aggiunta == EmptyView {
    init(_ genere: Genere, _ titolo: String, _ testo: String? = nil) {
        self.init(genere: genere, titolo: titolo, testo: testo) { EmptyView() }
    }
}

/// Lo stato di un esercizio, con simbolo e parole: il colore da solo non basta.
struct EtichettaStato: View {
    let testo: String
    let simbolo: String
    let colore: Color

    var body: some View {
        Label(testo, systemImage: simbolo)
            .labelStyle(.titleAndIcon)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(colore)
    }

    static func esercizio(_ stato: ProgressoEsercizio.Stato, dichiarato: Bool) -> EtichettaStato? {
        switch stato {
        case .daIniziare: return nil
        case .inCorso: return .init(testo: "In corso", simbolo: "pencil", colore: Colori.arancio)
        case .autonomo:
            return .init(testo: dichiarato ? "Svolto, con autovalutazione" : "Svolto in autonomia",
                         simbolo: "checkmark.circle.fill", colore: Colori.successo)
        case .conSoluzione:
            return .init(testo: "Svolto dopo la soluzione", simbolo: "checkmark.circle", colore: Colori.secondario)
        }
    }

    static func lezione(_ stato: StatoLezione) -> EtichettaStato {
        switch stato {
        case .daIniziare: return .init(testo: "Da iniziare", simbolo: "circle", colore: Colori.secondario)
        case .inCorso: return .init(testo: "In corso", simbolo: "circle.lefthalf.filled", colore: Colori.arancio)
        case .completata: return .init(testo: "Completata", simbolo: "checkmark.circle.fill", colore: Colori.successo)
        }
    }
}

/// Una colonna di lettura centrata, dentro una pagina che scorre.
struct Pagina<Contenuto: View>: View {
    var larghezza: CGFloat = Misure.colonna
    @ViewBuilder let contenuto: Contenuto

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { contenuto }
                .frame(maxWidth: larghezza, alignment: .leading)
                .padding(.horizontal, 36)
                .padding(.vertical, 32)
                .frame(maxWidth: .infinity)
        }
        .background(Colori.sfondo)
    }
}

/// Titolo e introduzione di una pagina.
struct IntestazionePagina: View {
    let sovratitolo: String?
    let titolo: String
    var testo: String?

    init(_ titolo: String, sovratitolo: String? = nil, testo: String? = nil) {
        self.titolo = titolo
        self.sovratitolo = sovratitolo
        self.testo = testo
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let sovratitolo { Sovratitolo(sovratitolo) }
            Text(titolo)
                .font(.titoloPagina).tracking(-0.6)
                .foregroundStyle(Colori.testo)
                .accessibilityAddTraits(.isHeader)
            if let testo {
                Text(testo).font(.system(size: 16)).foregroundStyle(Colori.secondario)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Un paragrafo di lettura, selezionabile per copiarlo negli appunti.
struct Paragrafo: View {
    let testo: String
    init(_ testo: String) { self.testo = testo }

    var body: some View {
        Text(testo)
            .font(.lettura)
            .lineSpacing(5)
            .foregroundStyle(Colori.testo)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Una nota breve sotto un controllo o un risultato.
struct NotaBreve: View {
    let testo: String
    init(_ testo: String) { self.testo = testo }

    var body: some View {
        Text(testo).font(.system(size: 13)).foregroundStyle(Colori.secondario)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Una voce con titolo e testo, come nel metodo e nel glossario.
struct VoceView: View {
    let voce: Voce

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(voce.titolo).font(.titoloScheda).foregroundStyle(Colori.testo)
                .accessibilityAddTraits(.isHeader)
            Paragrafo(voce.testo)
        }
    }
}

extension View {
    /// Il testo di aiuto che appare fermando il puntatore, letto anche da VoiceOver.
    func aiuto(_ testo: String) -> some View { help(testo).accessibilityHint(testo) }
}

/// Mette i pulsanti in fila e li manda a capo quando manca spazio.
struct Fila: Layout {
    var spazio: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let righe = disponi(subviews, larghezza: proposal.width ?? .infinity)
        return CGSize(width: righe.map(\.larghezza).max() ?? 0,
                      height: righe.map(\.altezza).reduce(0, +) + spazio * CGFloat(max(0, righe.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for riga in disponi(subviews, larghezza: bounds.width) {
            var x = bounds.minX
            for (indice, misura) in riga.elementi {
                subviews[indice].place(at: CGPoint(x: x, y: y + (riga.altezza - misura.height) / 2),
                                       proposal: ProposedViewSize(misura))
                x += misura.width + spazio
            }
            y += riga.altezza + spazio
        }
    }

    private struct Riga {
        var elementi: [(Int, CGSize)] = []
        var larghezza: CGFloat = 0
        var altezza: CGFloat = 0
    }

    private func disponi(_ subviews: Subviews, larghezza: CGFloat) -> [Riga] {
        var righe = [Riga()]
        for (indice, vista) in subviews.enumerated() {
            var misura = vista.sizeThatFits(.unspecified)
            // Un elemento più largo della pagina va a capo al suo interno.
            if misura.width > larghezza { misura = vista.sizeThatFits(ProposedViewSize(width: larghezza, height: nil)) }
            let occupata = righe[righe.count - 1].larghezza
            if occupata > 0, occupata + spazio + misura.width > larghezza { righe.append(Riga()) }
            var riga = righe[righe.count - 1]
            riga.larghezza += (riga.elementi.isEmpty ? 0 : spazio) + misura.width
            riga.altezza = max(riga.altezza, misura.height)
            riga.elementi.append((indice, misura))
            righe[righe.count - 1] = riga
        }
        return righe
    }
}
