import SQLForgeCore
import SwiftUI

/// Tutto ciò che è successo premendo «Esegui»: risultati, righe modificate, transazioni, errori.
struct PannelloEsecuzione: View {
    let esecuzione: EsitoEsecuzione?
    let errore: SpiegazioneErrore?
    /// Il consiglio del corso quando una lettura non restituisce righe.
    var risultatoVuoto: Voce?
    var titolo = "Il tuo risultato"
    var elastico = false
    /// Prove ed esame non danno indicazioni prima della consegna.
    var conConsigli = true
    /// Nel frattempo il testo nell'editor è cambiato.
    var superato = false

    var body: some View {
        Group {
            // Di uno script lunghissimo si prepara solo ciò che si vede.
            if let esecuzione, esecuzione.istruzioni.count > 30 {
                LazyVStack(alignment: .leading, spacing: 14) { contenuto }
            } else {
                VStack(alignment: .leading, spacing: 14) { contenuto }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var contenuto: some View {
        if superato { NotaBreve("Hai cambiato il testo dopo questa esecuzione.") }
        if let esecuzione {
            let piu = esecuzione.istruzioni.count > 1
            ForEach(Array(esecuzione.istruzioni.enumerated()), id: \.offset) { indice, istruzione in
                IstruzioneView(istruzione: istruzione, titolo: piu ? "Istruzione \(indice + 1)" : titolo,
                               mostraTesto: piu, risultatoVuoto: risultatoVuoto, consigli: conConsigli ? istruzione.consigli : [],
                               elastica: elastico && !piu && errore == nil)
            }
            if esecuzione.istruzioni.isEmpty, errore == nil { NotaBreve("Non c’è nessun comando da eseguire.") }
        }
        if let errore { ErroreView(errore: errore) }
    }
}

private struct IstruzioneView: View {
    let istruzione: EsitoIstruzione
    let titolo: String
    let mostraTesto: Bool
    let risultatoVuoto: Voce?
    let consigli: [String]
    let elastica: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(titolo).font(.system(size: 13, weight: .semibold)).foregroundStyle(Colori.testo)
                if mostraTesto {
                    Text(istruzione.testo.split(whereSeparator: \.isWhitespace).joined(separator: " "))
                        .font(.system(size: 12, design: .monospaced)).foregroundStyle(Colori.secondario)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            if let tabella = istruzione.tabella {
                GrigliaRisultati(tabella: tabella, elastica: elastica)
            } else {
                Label(istruzione.descrizioneEffetto, systemImage: istruzione.simboloEffetto)
                    .font(.system(size: 14)).foregroundStyle(Colori.testo)
                    .fixedSize(horizontal: false, vertical: true)
            }
            nota
        }
    }

    /// Che cosa controllare: la causa precisa, se si riconosce, altrimenti il consiglio del corso per un risultato vuoto.
    @ViewBuilder private var nota: some View {
        let vuoto = istruzione.tabella?.righeTotali == 0, titolo = vuoto ? "Nessuna riga soddisfa la richiesta" : "Da controllare"
        if !consigli.isEmpty {
            Avviso(.nota, titolo, consigli.joined(separator: "\n"))
        } else if vuoto, let risultatoVuoto {
            Avviso(.nota, titolo, risultatoVuoto.testo)
        }
    }
}

extension EsitoIstruzione {
    /// Che cosa ha fatto un comando che non restituisce una tabella.
    var descrizioneEffetto: String {
        func righe(_ singolare: String, _ plurale: String) -> String {
            let n = righeModificate ?? 0
            return n == 1 ? "1 riga \(singolare)" : "\(n.formatted()) righe \(plurale)"
        }
        switch verbo {
        case .insert: return righe("inserita", "inserite") + "."
        case .update: return righe("modificata", "modificate") + "."
        case .delete: return righe("eliminata", "eliminate") + "."
        case .begin: return "Transazione aperta. Le modifiche restano provvisorie fino a COMMIT o ROLLBACK."
        case .commit: return "Transazione chiusa. Le modifiche sono confermate."
        case .rollback: return "Transazione chiusa. Le modifiche sono annullate."
        case .savepoint: return "Punto di salvataggio creato."
        case .rollbackParziale: return "Sei tornato al punto di salvataggio. La transazione è ancora aperta."
        case .release: return "Punto di salvataggio chiuso."
        case .create: return oggetto("creat")
        case .drop: return oggetto("eliminat")
        case .alter: return "Struttura modificata."
        default: return "Comando eseguito."
        }
    }

    /// «Tabella creata.», «Indice eliminato.»: che cosa riguarda il comando sta scritto subito dopo il verbo.
    private func oggetto(_ participio: String) -> String {
        let parole = (AnalisiSQL(testo).istruzioni.first?.elementi ?? []).dropFirst().map(\.maiuscolo)
        switch parole.first(where: { !["TEMP", "TEMPORARY", "UNIQUE"].contains($0) }) {
        case "INDEX": return "Indice \(participio)o."
        case "TRIGGER": return "Trigger \(participio)o."
        case "VIEW": return "Vista \(participio)a."
        default: return "Tabella \(participio)a."
        }
    }

    var simboloEffetto: String {
        switch verbo {
        case .begin: return "lock.open"
        case .rollback: return "arrow.uturn.backward"
        default: return "checkmark"
        }
    }
}

/// Un errore spiegato in italiano, con il messaggio originale consultabile.
struct ErroreView: View {
    let errore: SpiegazioneErrore

    var body: some View {
        Avviso(genere: .errore, titolo: errore.titolo, testo: errore.spiegazione) {
            if let consiglio = errore.consiglio {
                Text(consiglio.testo).font(.system(size: 14)).foregroundStyle(Colori.testo)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(errore.riga.map { "SQLite, riga \($0):" } ?? "SQLite:")
                Text(errore.messaggioSQLite).font(.system(size: 12, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 12)).foregroundStyle(Colori.secondario)
            .padding(.top, 2)
        }
    }
}

/// I pulsanti comuni a ogni editor: esegui, interrompi, ripristina, più la transazione aperta.
struct BarraEsecuzione<Altri: View>: View {
    @ObservedObject var area: AreaLavoro
    /// «Esegui» è il pulsante principale solo dove non c'è anche «Verifica».
    var principale = false
    let esegui: () -> Void
    @ViewBuilder var altri: Altri

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Fila {
                if area.inCorso {
                    Button(role: .cancel) { area.interrompi() } label: {
                        Label("Interrompi", systemImage: "stop.fill")
                    }
                    .help("Ferma la query in corso (⌘.)")
                } else {
                    Button(action: esegui) {
                        Label(area.selezione == nil ? "Esegui" : "Esegui la selezione", systemImage: "play.fill")
                    }
                    .buttonStyle(StilePulsante(principale: principale))
                    .disabled(!area.haTesto)
                    .help("Esegue il comando sulla copia di esercitazione (⌘↩)")
                }
                altri
                Button { area.ripristina() } label: {
                    Label("Ripristina i dati", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(StilePulsante())
                .disabled(area.inCorso || !area.usata)
                .help("Riparte da una copia pulita dell’archivio. Il testo e i progressi restano.")
            }
            if area.transazioneAperta {
                Label("Transazione aperta: chiudila con COMMIT o ROLLBACK.", systemImage: "lock.open")
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Colori.arancio)
            }
        }
    }
}

/// Copia negli appunti il comando eseguito e ciò che ha restituito.
struct PulsanteAppunti: View {
    @EnvironmentObject private var modello: ModelloApp
    @ObservedObject var area: AreaLavoro
    let titolo: String
    var consegna: String?
    /// La lezione a cui appartiene l'appunto. Senza, va in quello del simulatore.
    let lezione: String?
    @State private var fatto = false

    var body: some View {
        Button {
            guard let sql = area.testoEseguito else { return }
            modello.salvaNegliAppunti(sql: sql, tabella: area.ultimaLettura, titolo: titolo, consegna: consegna, lezione: lezione)
            fatto = true
        } label: {
            Label(fatto ? "Aggiunto agli appunti" : "Aggiungi agli appunti", systemImage: fatto ? "checkmark" : "note.text.badge.plus")
        }
        .disabled(area.testoEseguito == nil || area.inCorso)
        .onChange(of: area.inCorso) { inCorso in if inCorso { fatto = false } }
    }
}

extension BarraEsecuzione where Altri == EmptyView {
    init(area: AreaLavoro, principale: Bool = false, esegui: @escaping () -> Void) {
        self.init(area: area, principale: principale, esegui: esegui) { EmptyView() }
    }
}

/// Un'azione secondaria: solo testo, nel colore dell'app.
struct StileCollegamento: ButtonStyle {
    @Environment(\.isEnabled) private var attivo

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Colori.accento)
            .opacity(attivo ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .contentShape(Rectangle())
    }
}

/// I pulsanti dell'app. Quello principale è pieno, gli altri hanno solo il bordo.
struct StilePulsante: ButtonStyle {
    var principale = false
    var grande = false
    @Environment(\.isEnabled) private var attivo

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.system(size: grande ? 15 : 13.5, weight: .semibold))
            .foregroundStyle(principale ? Colori.scheda : Colori.testo)
            .padding(.horizontal, grande ? 18 : 13)
            .padding(.vertical, grande ? 10 : 7)
            .background(principale ? Colori.accento : Colori.scheda,
                        in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous)
                .strokeBorder(principale ? Color.clear : Colori.bordo))
            .opacity(attivo ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .contentShape(Rectangle())
    }
}
