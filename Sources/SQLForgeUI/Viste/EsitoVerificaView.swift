import SQLForgeCore
import SwiftUI

extension StatoCriterio {
    var simbolo: String {
        switch self {
        case .soddisfatto: return "checkmark.circle.fill"
        case .nonSoddisfatto: return "xmark.circle.fill"
        case .daRivedere: return "questionmark.circle.fill"
        }
    }

    var colore: Color {
        switch self {
        case .soddisfatto: return Colori.successo
        case .nonSoddisfatto: return Colori.errore
        case .daRivedere: return Colori.arancio
        }
    }

    var parola: String {
        switch self {
        case .soddisfatto: return "raggiunto"
        case .nonSoddisfatto: return "non raggiunto"
        case .daRivedere: return "da rivedere"
        }
    }
}

/// La correzione di un esercizio, voce per voce.
struct EsitoVerificaView: View {
    let esito: EsitoVerifica
    /// L'utente ha già confermato con l'autovalutazione.
    var dichiarato = false
    var conferma: (() -> Void)?
    @State private var controllati: Set<Aspetto> = []

    private var daRivedere: [Riscontro] { esito.riscontri.filter { $0.stato == .daRivedere } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: simbolo).font(.system(size: 19)).foregroundStyle(colore)
                Text(titolo).font(.system(size: 17, weight: .semibold)).foregroundStyle(Colori.testo)
            }
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(esito.riscontri) { RigaRiscontro(riscontro: $0) }
            }
            if let variante, !variante.righe.isEmpty || !variante.colonne.isEmpty {
                Tendina("La tua risposta sulla seconda serie di dati") {
                    GrigliaRisultati(tabella: variante, righeVisibili: 8)
                }
            }
            ForEach(esito.note, id: \.self) { nota in
                Label(nota, systemImage: "lightbulb").font(.system(size: 13.5)).foregroundStyle(Colori.secondario)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if esito.giudizio == .daRivedere, let conferma, !dichiarato { griglia(conferma) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(sfondo, in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
    }

    /// Le voci che il programma non può stabilire le conferma chi studia, una per una.
    private func griglia(_ conferma: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Autovalutazione").font(.titoloScheda).foregroundStyle(Colori.testo)
            Text("Rileggi la consegna e la tua query. Spunta solo ciò che hai controllato.")
                .font(.system(size: 13.5)).foregroundStyle(Colori.secondario)
            ForEach(daRivedere) { riscontro in
                Toggle(isOn: Binding(
                    get: { controllati.contains(riscontro.aspetto) },
                    set: { if $0 { controllati.insert(riscontro.aspetto) } else { controllati.remove(riscontro.aspetto) } }
                )) {
                    Text("\(riscontro.aspetto.titolo): la mia risposta soddisfa la consegna.").font(.system(size: 14))
                }
            }
            Button("Conferma l’autovalutazione", action: conferma)
                .buttonStyle(StilePulsante())
                .disabled(controllati.count < daRivedere.count)
        }
        .padding(.top, 4)
    }

    /// La seconda serie è utile solo se lì qualcosa non torna.
    private var variante: Tabella? {
        guard esito.giudizio != .corretta, let serie = esito.esito(.variante), !serie.corrisponde else { return nil }
        return serie.lettura
    }

    private var titolo: String {
        switch esito.giudizio {
        case .corretta: return "Risposta corretta"
        case .daRivedere: return dichiarato ? "Confermata con l’autovalutazione" : "Quasi: una parte va rivista"
        case .nonCorretta: return "Non ancora"
        }
    }

    private var simbolo: String {
        switch esito.giudizio {
        case .corretta: return "checkmark.seal.fill"
        case .daRivedere: return "questionmark.circle.fill"
        case .nonCorretta: return "arrow.uturn.backward.circle.fill"
        }
    }

    private var colore: Color {
        switch esito.giudizio {
        case .corretta: return Colori.successo
        case .daRivedere: return Colori.arancio
        case .nonCorretta: return Colori.errore
        }
    }

    private var sfondo: Color {
        switch esito.giudizio {
        case .corretta: return Colori.sfondoSuccesso
        case .daRivedere: return Colori.avviso
        case .nonCorretta: return Colori.sfondoErrore
        }
    }
}

struct RigaRiscontro: View {
    let riscontro: Riscontro

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: riscontro.stato.simbolo).font(.system(size: 13)).foregroundStyle(riscontro.stato.colore)
            VStack(alignment: .leading, spacing: 1) {
                Text(riscontro.aspetto.titolo).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Colori.testo)
                Text(riscontro.spiegazione).font(.system(size: 13.5)).foregroundStyle(Colori.testo)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(riscontro.aspetto.titolo), \(riscontro.stato.parola). \(riscontro.spiegazione)")
    }
}

/// Un contenuto che si apre a richiesta. Tutta la riga del titolo è cliccabile.
struct Tendina<Contenuto: View>: View {
    let titolo: String
    @ViewBuilder let contenuto: Contenuto
    @State private var aperta: Bool

    init(_ titolo: String, aperta: Bool = false, @ViewBuilder contenuto: () -> Contenuto) {
        self.titolo = titolo
        self.contenuto = contenuto()
        _aperta = State(initialValue: aperta)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { aperta.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(aperta ? 90 : 0))
                    Text(titolo).font(.system(size: 13.5, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Colori.accento)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(aperta ? "aperto" : "chiuso")
            if aperta { contenuto }
        }
    }
}

/// Che cosa confrontare quando il controllo è un piano, il cui testo cambia con la versione di SQLite: le colonne dell'indice.
struct ColonneIndice: View {
    let comando: String
    let tabella: Tabella

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Colonne dell’indice").font(.system(size: 13, weight: .semibold)).foregroundStyle(Colori.testo)
            NotaBreve("Nel piano cerca il nome dell’indice: il resto del testo può cambiare con la versione di SQLite. "
                      + "Qui sotto ci sono le colonne dell’indice, lette con \(comando).")
            TabellaStatica(tabella: tabella)
        }
    }
}

/// La soluzione di un'attività con la spiegazione e gli esiti attesi sulle due serie di dati.
struct SoluzioneView: View {
    let soluzione: SoluzioneCommentata

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Soluzione commentata").font(.titoloScheda).foregroundStyle(Colori.testo)
            BloccoSQL(sql: soluzione.sqlImpaginato)
            Paragrafo(soluzione.spiegazione)
            if let controllo = soluzione.controllo {
                Text("Controllo finale").font(.system(size: 13, weight: .semibold)).foregroundStyle(Colori.testo)
                BloccoSQL(sql: FormattatoreSQL.formatta(controllo))
            }
            if let comando = soluzione.controlloStabile, let tabella = soluzione.esiti.first?.riscontro {
                ColonneIndice(comando: comando, tabella: tabella)
            } else {
                ForEach(soluzione.esiti) { esito in
                    let tabelle = esito.letture + [esito.riscontro].compactMap { $0 }
                    if !tabelle.isEmpty {
                        Tendina(esito.serie == .iniziale ? "Esito sui dati iniziali" : "Esito sulla seconda serie di dati",
                                aperta: esito.serie == .iniziale) {
                            ForEach(Array(tabelle.enumerated()), id: \.offset) { _, tabella in
                                TabellaStatica(tabella: tabella)
                            }
                        }
                    }
                }
            }
            Text("Va bene anche una query scritta in modo diverso, se soddisfa la consegna.")
                .font(.system(size: 13)).foregroundStyle(Colori.secondario)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Colori.incavo, in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
    }
}
