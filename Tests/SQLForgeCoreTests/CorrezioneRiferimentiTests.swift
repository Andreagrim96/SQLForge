import Foundation
import Testing
@testable import SQLForgeCore

@Suite("Le soluzioni del corso superano la correzione")
struct CorrezioneRiferimentiTests {
    static let daCorreggere = Materiali.corso.attivitaSQL.filter { $0.genere != .esempio }.map(\.id)

    @Test("Soluzione corretta su entrambe le serie", arguments: daCorreggere)
    func soluzioneCorretta(_ id: String) throws {
        let esito = try Materiali.valuta(id, Materiali.soluzione(id).sql)
        #expect(esito.giudizio == .corretta, "\(id): \(esito.riscontri.filter { $0.stato != .soddisfatto })")
        let corrispondono = esito.serie.map(\.corrisponde)
        #expect(corrispondono == [true, true])
        #expect(!esito.modificaEstranea)
        let punti = esito.punti
        let stati = [punti.tabelleELegami, punti.condizioni, punti.tecnica,
                     punti.risultatoIniziale, punti.risultatoVariante]
        #expect(stati == Array(repeating: .soddisfatto, count: 5), "\(id): \(punti.motivi)")
    }
}
