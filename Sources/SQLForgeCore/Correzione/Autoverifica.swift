import CryptoKit
import Foundation

/// Il controllo che l'app può eseguire su sé stessa, anche dopo l'installazione.
///
/// Riproduce le 152 istruzioni di riferimento sulle due serie di dati con lo stesso motore isolato
/// usato per l'utente, confronta gli esiti con i file del corso, corregge le soluzioni con il
/// correttore reale e verifica le chiavi dei quiz.
public struct RapportoAutoverifica: Codable, Hashable, Sendable {
    public struct Voce: Codable, Hashable, Sendable, Identifiable {
        public let id: String
        public let riuscita: Bool
        public let dettaglio: String
    }

    public let versioneSQLite: String
    public let architettura: String
    public let esecuzioni: [Voce]
    public let correzioni: [Voce]
    public let quiz: [Voce]
    public let archiviIntatti: Bool

    public var riuscita: Bool {
        archiviIntatti && !esecuzioni.isEmpty
            && (esecuzioni + correzioni + quiz).allSatisfy(\.riuscita)
    }

    public var fallite: [Voce] { (esecuzioni + correzioni + quiz).filter { !$0.riuscita } }

    /// Il rapporto in forma di testo, per il terminale e per la finestra di controllo.
    public var testo: String {
        func conta(_ voci: [Voce]) -> String { "\(voci.filter(\.riuscita).count) su \(voci.count)" }
        var righe = [
            riuscita ? "Controllo riuscito." : "Il controllo ha trovato problemi.",
            "Motore: SQLite \(versioneSQLite) • architettura \(architettura)",
            "Esecuzioni di riferimento: \(conta(esecuzioni))",
            "Soluzioni accettate dal correttore: \(conta(correzioni))",
            "Chiavi dei quiz: \(conta(quiz))",
            "Archivi originali intatti: \(archiviIntatti ? "sì" : "no")",
        ]
        righe += fallite.map { "• \($0.id): \($0.dettaglio)" }
        return righe.joined(separator: "\n")
    }
}

public enum Autoverifica {
    public static var architettura: String {
        #if arch(arm64)
        return "arm64 (Apple Silicon)"
        #elseif arch(x86_64)
        return "x86_64 (Intel)"
        #else
        return "sconosciuta"
        #endif
    }

    /// Le impronte SHA-256 degli archivi originali nella cartella del corso.
    public static func impronte(_ cartella: URL) -> [String: String] {
        var esito: [String: String] = [:]
        for nome in CaricatoreCorso.nomiArchivi {
            let file = cartella.appendingPathComponent(CaricatoreCorso.File.archivio(nome))
            guard let dati = try? Data(contentsOf: file) else { continue }
            esito[nome] = SHA256.hash(data: dati).map { String(format: "%02x", $0) }.joined()
        }
        return esito
    }

    /// - Parameter avanzamento: riceve quante voci sono state completate e quante sono in tutto.
    public static func esegui(_ materiale: MaterialeCorso, cartella: URL,
                              avanzamento: ((Int, Int) -> Void)? = nil) -> RapportoAutoverifica {
        let prima = impronte(cartella)
        let attivita = materiale.attivitaSQL
        let correttore = Correttore(materiale)
        let domande = materiale.corso.moduli.flatMap(\.quiz)
        let totale = attivita.count * 2 + attivita.filter { $0.genere != .esempio }.count + domande.count
        var fatte = 0
        func avanza() { fatte += 1; avanzamento?(fatte, totale) }

        var esecuzioni: [RapportoAutoverifica.Voce] = []
        for voce in attivita {
            for serie in SerieDati.allCases {
                let problema = riproduci(voce, serie, materiale)
                esecuzioni.append(.init(id: "\(voce.id) • \(serie.titolo.lowercased())", riuscita: problema == nil,
                                        dettaglio: problema ?? "coincide"))
                avanza()
            }
        }
        var correzioni: [RapportoAutoverifica.Voce] = []
        for voce in attivita where voce.genere != .esempio {
            let sql = materiale.chiavi.soluzioni[voce.id]?.sql ?? ""
            do {
                let esito = try correttore.valuta(voce.id, risposta: sql)
                correzioni.append(.init(id: voce.id, riuscita: esito.giudizio == .corretta, dettaglio: esito.sintesi))
            } catch {
                correzioni.append(.init(id: voce.id, riuscita: false, dettaglio: error.localizedDescription))
            }
            avanza()
        }
        let quiz = domande.map { domanda -> RapportoAutoverifica.Voce in
            defer { avanza() }
            let chiave = materiale.chiavi.quiz[domanda.id]
            let giusta = chiave.map { domanda.opzioni[$0.corretta] == $0.testo } ?? false
            return .init(id: domanda.id, riuscita: giusta, dettaglio: giusta ? "coincide" : "chiave non valida")
        }
        return RapportoAutoverifica(
            versioneSQLite: MotoreSQL.versione, architettura: architettura, esecuzioni: esecuzioni,
            correzioni: correzioni, quiz: quiz, archiviIntatti: prima.count == 3 && prima == impronte(cartella))
    }

    /// Esegue la soluzione su una copia nuova e restituisce la prima differenza dagli esiti forniti.
    static func riproduci(_ attivita: AttivitaSQL, _ serie: SerieDati, _ materiale: MaterialeCorso) -> String? {
        guard let soluzione = materiale.chiavi.soluzioni[attivita.id],
              let atteso = materiale.chiavi.atteso(attivita.id, serie: serie) else { return "manca la soluzione" }
        do {
            let sessione = try materiale.archivi.nuovaSessione(
                database: attivita.database, serie: serie, politica: attivita.politica)
            let prima = try sessione.fidato { try Istantanea($0) }
            let esito = sessione.esegui(soluzione.sql)
            if let errore = esito.errore { return "errore: \(errore.messaggio)" }
            if esito.transazioneAperta { return "transazione rimasta aperta" }

            let letture = esito.letture.compactMap(\.tabella)
            guard letture.count == atteso.letture.count else { return "numero di letture diverso" }
            for (trovata, attesa) in zip(letture, atteso.letture) {
                guard trovata.colonne == attesa.colonne else { return "intestazioni diverse" }
                let uguali = attivita.criterio == .sequenza
                    ? Confronto.stessaSequenza(trovata.righe, attesa.righe)
                    : Confronto.stesseRighe(trovata.righe, attesa.righe)
                guard uguali else { return "righe diverse" }
            }

            let dopo = try sessione.fidato { try Istantanea($0) }
            let variazioni = dopo.variazioni(rispettoA: prima)
            guard Set(variazioni.keys) == Set(atteso.variazioni.keys) else { return "tabelle modificate diverse" }
            for (nome, attesa) in atteso.variazioni {
                guard let trovata = variazioni[nome], Confronto.stesseRighe(trovata.prima, attesa.prima),
                      Confronto.stesseRighe(trovata.dopo, attesa.dopo) else { return "variazioni diverse in \(nome)" }
            }
            if let riscontro = atteso.riscontro, let controllo = soluzione.controllo {
                if atteso.controlloStabile != nil, try sessione.leggiFidato(controllo).righe.isEmpty {
                    return "piano di esecuzione assente"
                }
                let trovato = try sessione.leggiFidato(atteso.controlloStabile ?? controllo)
                guard trovato.colonne == riscontro.colonne,
                      Confronto.stessaSequenza(trovato.righe, riscontro.righe) else { return "riscontro diverso" }
            }
            for (nome, colonne) in atteso.indici {
                guard try sessione.leggiFidato("PRAGMA index_info(\(nomeSQL(nome)))").righe
                    .map({ $0[2].descrizione }) == colonne else { return "indice \(nome) diverso" }
            }
            if !atteso.proveVincoli.isEmpty {
                let sacrificabile = try SessioneSQL(contenuto: sessione.contenuto(), politica: .laboratorio)
                for caso in atteso.proveVincoli
                where ((try? sacrificabile.eseguiFidato(caso.sql)) != nil) != caso.accettato {
                    return "vincolo diverso dal previsto: \(caso.sql)"
                }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
