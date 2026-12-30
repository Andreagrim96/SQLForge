import SQLForgeCore
import SwiftUI

/// La schermata iniziale: da dove cominciare o riprendere, e la mappa dell'intero corso.
struct PaginaInizio: View {
    @EnvironmentObject private var modello: ModelloApp
    let corso: ModelloApp.Corso

    var body: some View {
        Pagina(larghezza: 940) {
            if modello.progressi.primaVolta { benvenuto } else { ripresa }
            mappa
        }
    }

    // MARK: Da dove si parte

    private var benvenuto: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Impara SQL partendo da zero")
                .font(.system(size: 42, weight: .bold)).tracking(-1.1).foregroundStyle(Colori.testo)
                .accessibilityAddTraits(.isHeader)
            Text(corso.contenuti.introduzione.first?.testo ?? "")
                .font(.system(size: 17)).lineSpacing(5).foregroundStyle(Colori.secondario)
                .frame(maxWidth: 680, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Fila(spazio: 10) {
                Button { modello.vai(.introduzione) } label: { Label("Leggi l’introduzione", systemImage: "arrow.right") }
                    .buttonStyle(StilePulsante(principale: true, grande: true))
                if let prima = corso.contenuti.lezioni.first {
                    Button("Vai alla lezione \(prima.id.dropFirst()): \(prima.titolo)") { modello.vai(.lezione(prima.id)) }
                        .buttonStyle(StilePulsante(grande: true))
                }
            }
        }
        .padding(.bottom, 8)
    }

    private var ripresa: some View {
        let completate = modello.progressi.completate(corso.contenuti, regole: corso.regole.lezione)
        let totale = corso.contenuti.lezioni.count
        return VStack(alignment: .leading, spacing: 18) {
            if let lezione = modello.progressi.lezioneDaRiprendere(corso.contenuti, regole: corso.regole.lezione) {
                let iniziata = modello.progressi.lezioniAperte[lezione.id] != nil
                let modulo = corso.contenuti.modulo(dellaLezione: lezione.id)
                VStack(alignment: .leading, spacing: 8) {
                    Sovratitolo(iniziata ? "Riprendi da dove eri" : "La prossima lezione")
                    Text("\(lezione.id.dropFirst())  \(lezione.titolo)")
                        .font(.system(size: 38, weight: .bold)).tracking(-0.9).foregroundStyle(Colori.testo)
                        .accessibilityAddTraits(.isHeader)
                    Text("Modulo \(modulo?.numero ?? 0), \(modulo?.titolo ?? ""). \(modulo?.obiettivo ?? "")")
                        .font(.system(size: 16)).foregroundStyle(Colori.secondario)
                }
                Fila(spazio: 10) {
                    Button { modello.vai(.lezione(lezione.id)) } label: {
                        Label(iniziata ? "Riprendi la lezione" : "Apri la lezione", systemImage: "arrow.right")
                    }
                    .buttonStyle(StilePulsante(principale: true, grande: true))
                    Button("Apri il simulatore") { modello.vai(.simulatore) }.buttonStyle(StilePulsante(grande: true))
                }
            } else if let esame = modello.progressi.verifiche[Revisore.esame], esame.superata, let migliore = esame.migliore {
                IntestazionePagina("Hai completato il corso", testo: "Esame finale superato con \(migliore.esito.totale) punti su "
                                   + "\(migliore.esito.massimo). Nel simulatore puoi continuare a esercitarti; le lezioni restano qui per ripassare.")
                Fila(spazio: 10) {
                    Button("Apri il simulatore") { modello.vai(.simulatore) }
                        .buttonStyle(StilePulsante(principale: true, grande: true))
                    Button("Rivedi l’esame") { modello.vai(.esame) }.buttonStyle(StilePulsante(grande: true))
                }
            } else {
                IntestazionePagina("Hai completato tutte le lezioni", testo: "Ora puoi affrontare l’esame finale o ripassare le parti che vuoi.")
                Button("Vai all’esame finale") { modello.vai(.esame) }
                    .buttonStyle(StilePulsante(principale: true, grande: true))
            }
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(completate), total: Double(totale)).tint(Colori.accento)
                NotaBreve("\(completate) \(completate == 1 ? "lezione completata" : "lezioni completate") su \(totale), "
                          + "\(verificheSuperate) \(verificheSuperate == 1 ? "verifica superata" : "verifiche superate") "
                          + "su \(corso.contenuti.moduli.count).")
            }
            .frame(maxWidth: 460, alignment: .leading)
        }
        .padding(.bottom, 8)
    }

    private var verificheSuperate: Int {
        corso.contenuti.moduli.filter { modello.progressi.verifiche[$0.id]?.superata == true }.count
    }

    // MARK: Mappa

    /// Il corso come una tabella: una riga per modulo, una cella per lezione.
    private var mappa: some View {
        VStack(alignment: .leading, spacing: 12) {
            TitoloSezione("Il percorso")
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("Modulo").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Lezioni").padding(.leading, 4).frame(width: CellaLezione.larghezza * 4, alignment: .leading)
                    Text("Verifica").padding(.leading, 4).frame(width: CellaVerifica.larghezza, alignment: .leading)
                }
                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Colori.testo)
                .padding(.horizontal, 16).frame(height: 32)
                .background(Colori.testataTabella)
                ForEach(corso.contenuti.moduli) { modulo in
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(modulo.numero)  \(modulo.titolo)").font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(Colori.testo)
                            Text(modulo.obiettivo).font(.system(size: 12.5)).foregroundStyle(Colori.secondario)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(modulo.lezioni) { CellaLezione(lezione: $0, stato: modello.stato($0)) }
                        CellaVerifica(modulo: modulo, progresso: modello.progressi.verifiche[modulo.id])
                    }
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    Colori.bordo.frame(height: 1)
                }
                esame
            }
            .background(Colori.scheda)
            .clipShape(RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Misure.raggio, style: .continuous).strokeBorder(Colori.bordo))
            Fila(spazio: 18) {
                ForEach([StatoLezione.daIniziare, .inCorso, .completata], id: \.self) { EtichettaStato.lezione($0) }
            }
        }
    }

    private var esame: some View {
        Button { modello.vai(.esame) } label: {
            HStack {
                Text("Esame finale").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Colori.testo)
                Text("\(corso.contenuti.esame.prove.count) compiti sull’archivio Assistenza").font(.system(size: 12.5))
                    .foregroundStyle(Colori.secondario)
                Spacer()
                EtichettaStato.verifica(modello.progressi.verifiche[Revisore.esame], esame: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct CellaLezione: View {
    static let larghezza: CGFloat = 70

    @EnvironmentObject private var modello: ModelloApp
    let lezione: Lezione
    let stato: StatoLezione
    @State private var sopra = false

    var body: some View {
        Button { modello.vai(.lezione(lezione.id)) } label: {
            HStack(spacing: 5) {
                Text(lezione.id.dropFirst()).font(.system(size: 14, weight: .semibold).monospacedDigit())
                Image(systemName: EtichettaStato.lezione(stato).simbolo).font(.system(size: 11))
            }
            .foregroundStyle(stato == .daIniziare ? Colori.testo : EtichettaStato.lezione(stato).colore)
            .frame(width: Self.larghezza - 8, height: 34)
            .background(sfondo, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { sopra = $0 }
        .help(lezione.titolo)
        .frame(width: Self.larghezza)
        .accessibilityLabel("Lezione \(lezione.id.dropFirst()), \(lezione.titolo), \(EtichettaStato.lezione(stato).testo)")
    }

    private var sfondo: Color {
        if sopra { return Colori.testataTabella }
        switch stato {
        case .daIniziare: return Colori.incavo
        case .inCorso: return Colori.avviso
        case .completata: return Colori.sfondoSuccesso
        }
    }
}

private struct CellaVerifica: View {
    static let larghezza: CGFloat = 96

    @EnvironmentObject private var modello: ModelloApp
    let modulo: Modulo
    let progresso: ProgressoVerifica?
    @State private var sopra = false

    var body: some View {
        let etichetta = EtichettaStato.verifica(progresso)
        Button { modello.vai(.verifica(modulo.id)) } label: {
            HStack(spacing: 5) {
                Text(punti).font(.system(size: 13, weight: .semibold).monospacedDigit())
                Image(systemName: etichetta.simbolo).font(.system(size: 11))
            }
            .foregroundStyle(etichetta.colore)
            .frame(width: Self.larghezza - 8, height: 34)
            .background(sopra ? Colori.testataTabella : Colori.incavo, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { sopra = $0 }
        .frame(width: Self.larghezza)
        .help("Verifica del modulo \(modulo.numero): \(etichetta.testo)")
        .accessibilityLabel("Verifica del modulo \(modulo.numero), \(etichetta.testo)")
    }

    private var punti: String {
        progresso?.migliore.map { "\($0.esito.totale)/\($0.esito.massimo)" } ?? "Apri"
    }
}
