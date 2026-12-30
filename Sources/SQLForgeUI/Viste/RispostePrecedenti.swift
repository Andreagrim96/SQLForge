import SQLForgeCore
import SwiftUI

/// Ciò che si è già scritto per un esercizio. Ricominciando l'editor si svuota, i testi no.
struct RispostePrecedenti: View {
    let progresso: ProgressoEsercizio
    private static let massimo = 20

    var body: some View {
        let risposte = progresso.rispostePrecedenti
        if !risposte.isEmpty {
            Tendina(risposte.count > Self.massimo ? "Le tue ultime \(Self.massimo) risposte" : "Le tue risposte precedenti") {
                ForEach(risposte.prefix(Self.massimo)) { risposta in
                    VStack(alignment: .leading, spacing: 6) {
                        etichetta(risposta)
                        BloccoSQL(sql: risposta.sql)
                    }
                }
            }
        }
        if progresso.risposteRiservate {
            NotaBreve("Le risposte scritte dopo aver visto la soluzione tornano visibili quando risolvi l’esercizio.")
        }
    }

    private func etichetta(_ risposta: RispostaPrecedente) -> some View {
        let (parole, simbolo, colore): (String, String, Color) = {
            switch risposta.tentativo?.giudizio {
            case .corretta: return ("Corretta", "checkmark.circle.fill", Colori.successo)
            case .daRivedere: return ("Da rivedere", "questionmark.circle.fill", Colori.arancio)
            case .nonCorretta: return ("Non corretta", "xmark.circle.fill", Colori.errore)
            case nil: return ("Mai verificata", "pencil", Colori.secondario)
            }
        }()
        return HStack(spacing: 8) {
            EtichettaStato(testo: parole, simbolo: simbolo, colore: colore)
            if let data = risposta.tentativo?.data {
                Text(data.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 12)).foregroundStyle(Colori.secondario)
            }
        }
    }
}
