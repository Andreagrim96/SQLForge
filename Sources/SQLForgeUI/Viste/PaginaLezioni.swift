import SQLForgeCore
import SwiftUI

/// L'elenco delle lezioni per modulo, con lo stato e il punto da cui riprendere.
struct PaginaLezioni: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso
    @State private var ricerca = ""

    private var daRiprendere: Lezione? {
        modello.progressi.lezioneDaRiprendere(corso.contenuti, regole: corso.regole.lezione)
    }

    var body: some View {
        Pagina {
            HStack(alignment: .bottom) {
                IntestazionePagina("Lezioni", testo: "32 lezioni in 8 moduli, dalla prima query alla progettazione di una tabella.")
                Spacer()
                CampoRicerca(testo: $ricerca, segnaposto: "Cerca nella teoria").frame(width: 200)
            }
            if ricerca.isEmpty, let lezione = daRiprendere { riprendi(lezione) }
            ForEach(corso.contenuti.moduli) { modulo in
                let trovate = modulo.lezioni.filter(corrisponde)
                if !trovate.isEmpty { sezione(modulo, trovate) }
            }
            if !ricerca.isEmpty, !corso.contenuti.lezioni.contains(where: corrisponde) {
                Text("Nessuna lezione parla di «\(ricerca)».").font(.lettura).foregroundStyle(Colori.secondario)
            }
        }
    }

    private func corrisponde(_ lezione: Lezione) -> Bool {
        let parole = ricerca.split(separator: " ")
        let testi = [lezione.titolo, lezione.esempio.sql, lezione.attenzione] + lezione.teoria
        return parole.allSatisfy { parola in
            testi.contains { $0.range(of: parola, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    private func riprendi(_ lezione: Lezione) -> some View {
        let iniziata = modello.progressi.lezioniAperte[lezione.id] != nil
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Sovratitolo(iniziata ? "Riprendi da qui" : "Prossima lezione")
                Text("\(lezione.id.dropFirst())  \(lezione.titolo)").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Colori.testo)
            }
            Spacer()
            Button(iniziata ? "Riprendi" : "Apri la lezione") {
                modello.vai(.lezione(lezione.id), punto: modello.progressi.puntoLezione[lezione.id])
            }
            .buttonStyle(StilePulsante(principale: true, grande: true))
        }
        .padding(18)
        .background(Colori.accentoTenue, in: RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous))
    }

    private func sezione(_ modulo: Modulo, _ lezioni: [Lezione]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Sovratitolo("Modulo \(modulo.numero)")
                TitoloSezione(modulo.titolo)
                Text(modulo.obiettivo).font(.system(size: 14.5)).foregroundStyle(Colori.secondario)
            }
            VStack(spacing: 0) {
                ForEach(lezioni) { lezione in
                    RigaLezione(lezione: lezione, stato: modello.stato(lezione),
                                autonomi: modello.progressi.autonomi(in: lezione)) { modello.vai(.lezione(lezione.id)) }
                    if ricerca.isEmpty || lezione.id != lezioni.last?.id { Colori.bordo.frame(height: 1) }
                }
                if ricerca.isEmpty { verifica(modulo) }
            }
            .background(Colori.scheda, in: RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous).strokeBorder(Colori.bordo))
        }
        .padding(.top, 8)
    }

    private func verifica(_ modulo: Modulo) -> some View {
        let progresso = modello.progressi.verifiche[modulo.id]
        return Button { modello.vai(.verifica(modulo.id)) } label: {
            HStack(spacing: 14) {
                Image(systemName: "checklist").frame(width: 28).foregroundStyle(Colori.accento)
                Text("Verifica del modulo").font(.system(size: 15, weight: .medium)).foregroundStyle(Colori.testo)
                Spacer()
                EtichettaStato.verifica(progresso)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct RigaLezione: View {
    let lezione: Lezione
    let stato: StatoLezione
    let autonomi: Int
    let apri: () -> Void
    @State private var sopra = false

    var body: some View {
        Button(action: apri) {
            HStack(spacing: 14) {
                Text(lezione.id.dropFirst()).font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Colori.accento).frame(width: 28)
                Text(lezione.titolo).font(.system(size: 15, weight: .medium)).foregroundStyle(Colori.testo)
                Spacer()
                if stato != .daIniziare {
                    Text("\(autonomi) su \(lezione.esercizi.count) in autonomia").font(.didascalia)
                        .foregroundStyle(Colori.secondario)
                }
                EtichettaStato.lezione(stato)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(sopra ? Colori.incavo : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { sopra = $0 }
        .accessibilityLabel("Lezione \(lezione.id.dropFirst()), \(lezione.titolo), \(EtichettaStato.lezione(stato).testo)")
    }
}

extension EtichettaStato {
    static func verifica(_ progresso: ProgressoVerifica?, esame: Bool = false) -> EtichettaStato {
        if let migliore = progresso?.migliore, progresso?.superata == true {
            return .init(testo: "\(esame ? "Superato" : "Superata"), \(migliore.esito.totale) su \(migliore.esito.massimo)",
                         simbolo: "checkmark.circle.fill", colore: Colori.successo)
        }
        if progresso?.foglio != nil {
            return .init(testo: "In corso", simbolo: "circle.lefthalf.filled", colore: Colori.arancio)
        }
        if let ultima = progresso?.ultima {
            let attesa = ultima.esito.stato == .daCompletare
            return .init(testo: attesa ? "Da completare" : "Da ripetere, \(ultima.esito.totale) su \(ultima.esito.massimo)",
                         simbolo: "arrow.counterclockwise.circle", colore: Colori.arancio)
        }
        return .init(testo: "Da iniziare", simbolo: "circle", colore: Colori.secondario)
    }
}

struct CampoRicerca: View {
    @Binding var testo: String
    let segnaposto: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Colori.secondario).font(.system(size: 12))
            TextField(segnaposto, text: $testo).textFieldStyle(.plain).font(.system(size: 13))
            if !testo.isEmpty {
                Button { testo = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(Colori.secondario)
                    .accessibilityLabel("Cancella la ricerca")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Colori.scheda, in: RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Misure.raggioPiccolo, style: .continuous).strokeBorder(Colori.bordo))
    }
}
