import Foundation

/// Un difetto trovato nei materiali, con il file e l'ID in cui si trova.
public struct ProblemaImportazione: Hashable, Sendable, CustomStringConvertible {
    public let file: String
    public let id: String?
    public let messaggio: String

    public var description: String {
        [file, id].compactMap { $0 }.joined(separator: " • ") + " — " + messaggio
    }
}

/// L'importazione si ferma: un corso incompleto non viene mostrato.
public struct ErroreImportazione: Error, LocalizedError, Sendable {
    public let problemi: [ProblemaImportazione]

    public var errorDescription: String? {
        let numero = problemi.count
        return "Il corso non è completo: \(numero) \(numero == 1 ? "problema" : "problemi").\n"
            + problemi.map(\.description).joined(separator: "\n")
    }
}

/// Quanti contenuti sono stati importati.
public struct RiepilogoImportazione: Hashable, Sendable {
    public let moduli: Int
    public let lezioni: Int
    public let esempi: Int
    public let esercizi: Int
    public let quiz: Int
    public let prove: Int
    public let compitiEsame: Int
    public let archivi: Int

    /// Esempi, esercizi, prove e compiti che si eseguono con SQL.
    public var attivitaSQL: Int { esempi + esercizi + prove + compitiEsame }
}

/// Il corso validato, con gli archivi e le chiavi di correzione.
public struct MaterialeCorso: Sendable {
    public let corso: Corso
    public let scenari: [Scenario]
    public let valutazione: Valutazione
    public let archivi: ArchiviDidattici
    public let riepilogo: RiepilogoImportazione
    let chiavi: ChiaviCorso

    public func scenario(_ database: String) -> Scenario? {
        scenari.first { $0.database == database }
    }

    /// Quante righe lasciare su un foglio per rispondere a mano, andando a capo come nelle lezioni.
    ///
    /// Seguono la lunghezza della soluzione, ma per fasce larghe: così non la rivelano.
    public func righePerScrivere(_ attivita: String) -> Int {
        // A mano in una riga stanno circa 55 caratteri.
        let servono = FormattatoreSQL.formatta(chiavi.soluzioni[attivita]?.sql ?? "").split(separator: "\n")
            .reduce(0) { $0 + ($1.count + 54) / 55 }
        return [5, 7, 9, 12, 16, 22].first { $0 > servono } ?? servono + 1
    }
}

public enum CaricatoreCorso {
    enum File {
        static let corso = "contenuti/corso.json"
        static let scenari = "contenuti/scenari.json"
        static let soluzioni = "contenuti/soluzioni.json"
        static let valutazione = "contenuti/valutazione.json"
        static let variante = "verifica/attesi_variante.json"
        static func archivio(_ nome: String) -> String { "dati/\(nome).sqlite" }
        static func scriptVariante(_ nome: String) -> String { "verifica/\(nome)_variante.sql" }
    }

    static let nomiArchivi = ["negozio", "biblioteca", "assistenza"]

    /// Legge e controlla la cartella Corso_SQL. In caso di difetti elenca file e ID coinvolti.
    public static func carica(da cartella: URL) throws -> MaterialeCorso {
        var lettore = Lettore(cartella: cartella)

        var corso: Corso? = lettore.json(File.corso)
        let scenari: [Scenario]? = lettore.json(File.scenari)
        let voci: [String: VoceSoluzione]? = lettore.json(File.soluzioni)
        let valutazione: Valutazione? = lettore.json(File.valutazione)
        let variante: [String: EsitoAtteso]? = lettore.json(File.variante)

        var originali: [String: Data] = [:]
        var script: [String: String] = [:]
        for nome in nomiArchivi {
            originali[nome] = lettore.dati(File.archivio(nome))
            script[nome] = lettore.dati(File.scriptVariante(nome)).map { String(decoding: $0, as: UTF8.self) }
        }
        guard lettore.problemi.isEmpty, let letto = corso, let scenari, let voci, let valutazione, let variante
        else { throw ErroreImportazione(problemi: lettore.problemi) }

        corso?.fonti = fonti(&lettore, letto)
        guard let corso else { throw ErroreImportazione(problemi: lettore.problemi) }

        var soluzioni: [String: SoluzioneSQL] = [:]
        var quiz: [String: ChiaveQuiz] = [:]
        for (id, voce) in voci {
            switch voce {
            case .sql(let soluzione): soluzioni[id] = soluzione
            case .quiz(let chiave): quiz[id] = chiave
            }
        }
        let chiavi = ChiaviCorso(soluzioni: soluzioni, quiz: quiz, variante: variante)

        do {
            try AmbienteSQLite.fissaData(corso.dataRiferimento)
        } catch {
            lettore.segnala(File.corso, "data_riferimento", error.localizedDescription)
        }
        let archivi = ArchiviDidattici(originali: originali, varianti: script)

        var controllo = ControlloImportazione(
            corso: corso, scenari: scenari, valutazione: valutazione, chiavi: chiavi, archivi: archivi)
        controllo.esegui()
        for file in [File.soluzioni, File.variante] {
            guard let dati = lettore.dati(file) else { continue }
            let ripetute = Dictionary(grouping: OrdineChiavi.leggi(dati)) { $0 }
                .filter { $0.value.count > 1 }.keys.sorted()
            for id in ripetute { lettore.segnala(file, id, "ID presente più volte") }
        }

        let problemi = lettore.problemi + controllo.problemi
        guard problemi.isEmpty else { throw ErroreImportazione(problemi: problemi) }

        let materiale = MaterialeCorso(corso: corso, scenari: scenari, valutazione: valutazione,
                                       archivi: archivi, riepilogo: controllo.riepilogo, chiavi: chiavi)
        // Gli esiti forniti devono essere davvero quelli degli archivi: altrimenti una risposta giusta
        // verrebbe bocciata.
        for attivita in materiale.attivitaSQL {
            for serie in SerieDati.allCases {
                if let differenza = Autoverifica.riproduci(attivita, serie, materiale) {
                    lettore.segnala(serie == .iniziale ? File.soluzioni : File.variante, attivita.id, differenza)
                }
            }
        }
        guard lettore.problemi.isEmpty else { throw ErroreImportazione(problemi: lettore.problemi) }
        return materiale
    }

    private static func fonti(_ lettore: inout Lettore, _ corso: Corso) -> [Fonte] {
        struct SoloFonti: Decodable { let fonti: [String: String] }
        guard let dati = lettore.dati(File.corso),
              let mappa = (try? JSONDecoder().decode(SoloFonti.self, from: dati))?.fonti else { return [] }
        let ordine = OrdineChiavi.leggi(dati, percorso: ["fonti"])
        for (nome, volte) in Dictionary(grouping: ordine, by: { $0 }) where volte.count > 1 {
            lettore.segnala(File.corso, nome, "fonte ripetuta")
        }
        return ordine.compactMap { nome in
            if let indirizzo = mappa[nome].flatMap(URL.init(string:)), indirizzo.host != nil {
                return Fonte(nome: nome, indirizzo: indirizzo)
            }
            lettore.segnala(File.corso, nome, "la fonte non ha un indirizzo valido")
            return nil
        }
    }

    /// Una voce di soluzioni.json: una chiave di quiz oppure SQL di riferimento.
    private enum VoceSoluzione: Decodable {
        case sql(SoluzioneSQL)
        case quiz(ChiaveQuiz)

        private enum Chiavi: String, CodingKey { case corretta }

        init(from decoder: Decoder) throws {
            if try decoder.container(keyedBy: Chiavi.self).contains(.corretta) {
                self = .quiz(try ChiaveQuiz(from: decoder))
            } else {
                self = .sql(try SoluzioneSQL(from: decoder))
            }
        }
    }

    private struct Lettore {
        let cartella: URL
        var problemi: [ProblemaImportazione] = []

        mutating func segnala(_ file: String, _ id: String?, _ messaggio: String) {
            problemi.append(ProblemaImportazione(file: file, id: id, messaggio: messaggio))
        }

        mutating func dati(_ file: String) -> Data? {
            do {
                return try Data(contentsOf: cartella.appendingPathComponent(file))
            } catch {
                segnala(file, nil, "il file manca o non è leggibile")
                return nil
            }
        }

        mutating func json<T: Decodable>(_ file: String) -> T? {
            guard let dati = dati(file) else { return nil }
            do {
                return try JSONDecoder().decode(T.self, from: DecimaliJSON.conserva(dati))
            } catch let errore as DecodingError {
                let (percorso, motivo) = Self.descrivi(errore, dati)
                segnala(file, percorso.isEmpty ? nil : percorso, motivo)
            } catch {
                segnala(file, nil, error.localizedDescription)
            }
            return nil
        }

        private static func descrivi(_ errore: DecodingError, _ dati: Data) -> (String, String) {
            /// L'ID più vicino al punto rovinato oppure, se non c'è, il percorso per arrivarci.
            func percorso(_ contesto: DecodingError.Context) -> String {
                var qui = try? JSONSerialization.jsonObject(with: dati)
                var id: String?
                for chiave in contesto.codingPath {
                    if let indice = chiave.intValue {
                        let elenco = qui as? [Any] ?? []
                        qui = elenco.indices.contains(indice) ? elenco[indice] : nil
                    } else {
                        qui = (qui as? [String: Any])?[chiave.stringValue]
                    }
                    id = (qui as? [String: Any])?["id"] as? String ?? id
                }
                return id ?? contesto.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }
                    .joined(separator: " › ")
            }
            switch errore {
            case .keyNotFound(let chiave, let contesto):
                return (percorso(contesto), "manca il campo «\(chiave.stringValue)»")
            case .valueNotFound(_, let contesto):
                return (percorso(contesto), "il valore è assente")
            case .typeMismatch(_, let contesto):
                return (percorso(contesto), "il valore non ha il tipo previsto")
            case .dataCorrupted(let contesto):
                guard let campo = contesto.codingPath.last?.stringValue else { return ("", "il file non è un JSON valido") }
                return (percorso(contesto), "il campo «\(campo)» ha un valore non previsto")
            @unknown default:
                return ("", "il contenuto non è valido")
            }
        }
    }
}
