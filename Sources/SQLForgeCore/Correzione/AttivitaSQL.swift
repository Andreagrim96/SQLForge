import Foundation

/// Una qualsiasi attività da svolgere con SQL, con i soli dati visibili durante lo svolgimento.
public struct AttivitaSQL: Hashable, Sendable, Identifiable {
    public enum Genere: String, Sendable, Codable {
        case esempio, esercizio, prova, compito
    }

    public let id: String
    public let genere: Genere
    public let database: String
    public let consegna: String
    public let criterio: Criterio
    public let ripasso: [String]
    /// Le operazioni che la consegna richiede e che quindi sono permesse all'utente.
    public let politica: PoliticaSQL
}

extension MaterialeCorso {
    /// Tutte le 152 attività SQL, nell'ordine del corso.
    public var attivitaSQL: [AttivitaSQL] {
        var elenco: [AttivitaSQL] = []
        for modulo in corso.moduli {
            for lezione in modulo.lezioni {
                elenco.append(attivita(lezione.esempio, lezione))
                elenco += lezione.esercizi.map { attivita($0, lezione) }
            }
            elenco += modulo.prova.map { attivita($0, .prova) }
        }
        return elenco + corso.esame.prove.map { attivita($0, .compito) }
    }

    public func attivitaSQL(_ id: String) -> AttivitaSQL? {
        if let prova = corso.prova(id) {
            return attivita(prova, corso.esame.prove.contains { $0.id == id } ? .compito : .prova)
        }
        for lezione in corso.lezioni {
            if lezione.esempio.id == id { return attivita(lezione.esempio, lezione) }
            if let esercizio = lezione.esercizi.first(where: { $0.id == id }) {
                return attivita(esercizio, lezione)
            }
        }
        return nil
    }

    private func attivita(_ esempio: Esempio, _ lezione: Lezione) -> AttivitaSQL {
        let criterio: Criterio = esempio.controllo == nil ? .righeConDuplicati : .statoEPassaggi
        return AttivitaSQL(id: esempio.id, genere: .esempio, database: esempio.database,
                           consegna: lezione.titolo, criterio: criterio, ripasso: [lezione.id],
                           politica: .laboratorio)
    }

    private func attivita(_ esercizio: Esercizio, _ lezione: Lezione) -> AttivitaSQL {
        AttivitaSQL(id: esercizio.id, genere: .esercizio, database: esercizio.database,
                    consegna: esercizio.consegna, criterio: esercizio.criterio, ripasso: [lezione.id],
                    politica: politica(esercizio.id, esercizio.criterio))
    }

    private func attivita(_ prova: Prova, _ genere: AttivitaSQL.Genere) -> AttivitaSQL {
        AttivitaSQL(id: prova.id, genere: genere, database: prova.database, consegna: prova.consegna,
                    criterio: prova.criterio, ripasso: prova.ripasso,
                    politica: politica(prova.id, prova.criterio))
    }

    /// Le consegne di lettura non modificano nulla. Fra le altre, solo quelle che creano oggetti
    /// ricevono i comandi sulla struttura.
    private func politica(_ id: String, _ criterio: Criterio) -> PoliticaSQL {
        guard criterio == .statoEPassaggi, let soluzione = chiavi.soluzioni[id] else { return .lettura }
        let creaOggetti = AnalisiSQL(soluzione.sql).istruzioni.contains { $0.verbo.modificaStruttura }
        return creaOggetti ? .strutture : .scrittura
    }
}
