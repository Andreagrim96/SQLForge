import SQLForgeCore
import SwiftUI

/// Una lezione, nell'ordine previsto dal corso: teoria, esempio, avvertenza, tre esercizi.
struct PaginaLezione: View {
    @EnvironmentObject private var modello: ModelloApp
    let lezione: Lezione
    let corso: ModelloApp.Corso
    @State private var sezione = "teoria"

    private var modulo: Modulo? { corso.contenuti.modulo(dellaLezione: lezione.id) }

    private var sezioni: [(id: String, titolo: String)] {
        [("teoria", "Teoria"), ("esempio", "Esempio"), ("attenzione", "Attenzione")]
            + lezione.esercizi.map { ($0.id, "Esercizio \($0.id.split(separator: ".").last ?? "")") }
    }

    var body: some View {
        ScrollViewReader { scorri in
            VStack(spacing: 0) {
                indice(scorri)
                Divider()
                GeometryReader { finestra in
                    ScrollView { contenuto(finestra.size.height) }
                        .coordinateSpace(name: PuntoLezione.spazio)
                }
                .onPreferenceChange(PosizioniSezioni.self) { posizioni in
                    let attuale = sezioni.last { (posizioni[$0.id] ?? .infinity) < 140 }?.id ?? "teoria"
                    guard attuale != sezione else { return }
                    sezione = attuale
                    modello.segnaPunto(lezione.id, attuale)
                }
            }
            .background(Colori.sfondo)
            .onAppear {
                modello.archivioInVista = lezione.esempio.database
                guard let punto = modello.puntoRichiesto else { return }
                modello.puntoRichiesto = nil
                // All'inizio della teoria la pagina è già dove serve, con il titolo in vista.
                guard punto != "teoria" else { return }
                // La posizione è nota solo dopo la prima disposizione della pagina.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { scorri.scrollTo(PuntoLezione.ancora(punto), anchor: .top) }
            }
        }
    }

    // MARK: Parti

    /// - Parameter visibile: l'altezza della parte di pagina che si vede.
    private func contenuto(_ visibile: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 34) {
            intestazione.id("inizio")
            teoria.modifier(PuntoLezione(id: "teoria"))
            VStack(alignment: .leading, spacing: 14) {
                TitoloSezione("Esempio guidato")
                SchedaEsempio(lezione: lezione, modello: modello)
            }
            .modifier(PuntoLezione(id: "esempio"))
            Avviso(.attenzione, "Attenzione", lezione.attenzione)
                .modifier(PuntoLezione(id: "attenzione"))
            VStack(alignment: .leading, spacing: 8) {
                TitoloSezione("Esercizi")
                Text("Tre prove, ciascuna su una propria copia dei dati. «Esegui» mostra il risultato, «Verifica» lo corregge.")
                    .font(.system(size: 14)).foregroundStyle(Colori.secondario)
            }
            .padding(.bottom, -14)
            ForEach(lezione.esercizi) { esercizio in
                SchedaEsercizio(lezione: lezione, esercizio: esercizio, modello: modello)
                    .modifier(PuntoLezione(id: esercizio.id))
            }
            conclusione
        }
        .frame(maxWidth: Misure.colonna, alignment: .leading)
        .padding(.horizontal, 36)
        .padding(.top, 30)
        // In una finestra alta resta spazio sotto, così anche l'ultimo esercizio arriva in cima.
        .padding(.bottom, max(30, visibile - 560))
        .frame(maxWidth: .infinity)
    }

    /// Le parti della lezione, sempre a portata di mano. In una finestra stretta gli esercizi si
    /// riducono al numero.
    private func indice(_ scorri: ScrollViewProxy) -> some View {
        ViewThatFits(in: .horizontal) {
            voci(scorri, brevi: false)
            voci(scorri, brevi: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Colori.scheda)
    }

    private func voci(_ scorri: ScrollViewProxy, brevi: Bool) -> some View {
        HStack(spacing: brevi ? 1 : 4) {
            Button { modello.vai(.lezioni) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                    if !brevi { Text("Lezioni") }
                }
                .font(.system(size: 13)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Colori.accento)
            .accessibilityLabel("Lezioni")
            .padding(.trailing, brevi ? 4 : 10)
            ForEach(sezioni, id: \.id) { voce in
                Button { scorri.scrollTo(PuntoLezione.ancora(voce.id), anchor: .top) } label: {
                    HStack(spacing: 4) {
                        Text(brevi ? voce.titolo.replacingOccurrences(of: "Esercizio ", with: "") : voce.titolo)
                        if svolto(voce.id) { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                    }
                    .font(.system(size: 13, weight: sezione == voce.id ? .semibold : .regular))
                    .foregroundStyle(sezione == voce.id ? Colori.testo : Colori.secondario)
                    .padding(.horizontal, brevi ? 7 : 9).padding(.vertical, 5)
                    .background(sezione == voce.id ? Colori.accentoTenue : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Vai a \(voce.titolo)\(svolto(voce.id) ? ", svolto" : "")")
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func svolto(_ id: String) -> Bool {
        let stato = modello.progressi.esercizi[id]?.stato
        return stato == .autonomo || stato == .conSoluzione
    }

    private var intestazione: some View {
        VStack(alignment: .leading, spacing: 14) {
            IntestazionePagina("\(lezione.id.dropFirst())  \(lezione.titolo)",
                               sovratitolo: "Modulo \(modulo?.numero ?? 0) · \(modulo?.titolo ?? "")")
            Text("Obiettivo del modulo: \(modulo?.obiettivo ?? "")")
                .font(.system(size: 16)).foregroundStyle(Colori.secondario)
            Fila(spazio: 14) {
                if let id = lezione.prerequisito, let prima = corso.contenuti.lezione(id) {
                    Button { modello.vai(.lezione(id)) } label: {
                        Label("Prerequisito: \(id.dropFirst()) \(prima.titolo)", systemImage: "arrow.turn.up.left")
                    }
                    .buttonStyle(.plain).foregroundStyle(Colori.accento)
                } else {
                    Label("Nessun prerequisito: si parte da zero", systemImage: "flag")
                }
                Label("30–45 minuti, indicativi", systemImage: "clock")
                EtichettaStato.lezione(modello.stato(lezione))
            }
            .font(.system(size: 13)).foregroundStyle(Colori.secondario)
        }
    }

    private var teoria: some View {
        VStack(alignment: .leading, spacing: 14) {
            TitoloSezione("Teoria")
            ForEach(Array(lezione.teoria.enumerated()), id: \.offset) { _, paragrafo in
                Paragrafo(paragrafo)
            }
        }
    }

    /// Che cosa resta da fare e dove si va dopo.
    private var conclusione: some View {
        let autonomi = modello.progressi.autonomi(in: lezione)
        let regole = corso.regole.lezione
        let completata = autonomi >= regole.autonomiMinimi
        return VStack(alignment: .leading, spacing: 14) {
            Divider()
            TitoloSezione(completata ? "Lezione completata" : "Per completare la lezione")
            Text(riepilogo(autonomi, regole)).font(.lettura).foregroundStyle(Colori.testo)
                .fixedSize(horizontal: false, vertical: true)
            Fila(spazio: 10) {
                if let seguente {
                    Button { modello.vai(seguente.destinazione) } label: {
                        Label(seguente.titolo, systemImage: "arrow.right")
                    }
                    .buttonStyle(StilePulsante(principale: completata, grande: true))
                }
                Button { modello.apriAppuntoLezione(lezione) } label: { Label("Prendi appunti", systemImage: "square.and.pencil") }
                    .buttonStyle(StilePulsante(grande: true))
            }
        }
    }

    private func riepilogo(_ autonomi: Int, _ regole: Valutazione.PerLezione) -> String {
        func esercizi(_ quanti: Int) -> String { (quanti == 1 ? "1 esercizio" : "\(quanti) esercizi") + " su \(regole.esercizi) senza consultare la soluzione." }
        guard autonomi > 0 else { return "Svolgi almeno \(esercizi(regole.autonomiMinimi)) \(regole.recupero)" }
        let base = "Hai svolto " + esercizi(autonomi)
        if autonomi == regole.esercizi { return base }
        if autonomi >= regole.autonomiMinimi { return base + " " + regole.recupero }
        return base + " Ne servono almeno \(regole.autonomiMinimi). " + regole.recupero
    }

    private var seguente: (titolo: String, destinazione: Destinazione)? {
        if let modulo, modulo.lezioni.last?.id == lezione.id {
            return ("Verifica del modulo \(modulo.numero)", .verifica(modulo.id))
        }
        let tutte = corso.contenuti.lezioni
        guard let indice = tutte.firstIndex(where: { $0.id == lezione.id }), indice + 1 < tutte.count else { return nil }
        let prossima = tutte[indice + 1]
        return ("\(prossima.id.dropFirst())  \(prossima.titolo)", .lezione(prossima.id))
    }
}

/// Segna una parte della lezione e ne comunica la posizione mentre si scorre.
private struct PuntoLezione: ViewModifier {
    static let spazio = "lezione"
    let id: String

    /// Il punto d'arrivo del salto. Il nome è diverso da quello della sezione, che identifica già
    /// la scheda dell'esercizio nell'elenco.
    static func ancora(_ id: String) -> String { "ancora \(id)" }

    func body(content: Content) -> some View {
        content
            .background(GeometryReader { misura in
                Color.clear.preference(key: PosizioniSezioni.self,
                                       value: [id: misura.frame(in: .named(Self.spazio)).minY])
            })
            // Il salto arriva poco sopra la sezione, così il titolo non tocca la barra.
            .background(alignment: .top) {
                Color.clear.frame(height: 1).id(Self.ancora(id)).alignmentGuide(.top) { _ in 18 }
            }
    }
}

private struct PosizioniSezioni: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}
