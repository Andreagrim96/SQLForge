import Foundation

/// I tre archivi del corso. Gli originali sono byte in sola lettura: ogni attività lavora su
/// una copia in memoria creata al momento.
public final class ArchiviDidattici: @unchecked Sendable {
    private let originali: [String: Data]
    private let varianti: [String: String]
    private let blocco = NSLock()
    private var copieDiControllo: [String: Data] = [:]

    init(originali: [String: Data], varianti: [String: String]) {
        self.originali = originali
        self.varianti = varianti
    }

    public var nomi: [String] { originali.keys.sorted() }

    /// Una copia pulita. Per la seconda serie applica una sola volta lo script di variante.
    public func nuovaSessione(database: String, serie: SerieDati = .iniziale, politica: PoliticaSQL,
                              limiti: LimitiEsecuzione = .attivita) throws -> SessioneSQL {
        guard let dati = originali[database] else {
            throw ErroreMotore(messaggio: "L’archivio «\(database)» non esiste.")
        }
        let sessione = try SessioneSQL(contenuto: dati, politica: politica, limiti: limiti)
        if serie == .variante {
            guard let script = varianti[database] else {
                throw ErroreMotore(messaggio: "Manca la seconda serie di dati di «\(database)».")
            }
            try sessione.eseguiFidato(script)
        }
        return sessione
    }

    /// Un archivio senza tabelle, per creare tutto da zero nel simulatore.
    public func sessioneVuota(limiti: LimitiEsecuzione = .simulatore) throws -> SessioneSQL {
        try SessioneSQL(contenuto: nil, politica: .laboratorio, limiti: limiti)
    }

    /// A che cosa serve la terza copia.
    enum UsoControllo: String {
        case letture, modifiche
    }

    /// Una terza copia usata solo per controllare che la risposta sia generale.
    ///
    /// Ogni riga dei dati iniziali compare due volte, la seconda con identificativi aumentati di
    /// 1000, così nascono parità ovunque; `RigheDiControllo` aggiunge i casi sui confini. Per le
    /// letture le righe sono anche salvate al contrario: un ordine corretto solo per caso, o uno
    /// spareggio mancante, qui viene alla luce. Per le modifiche la struttura resta quella originale.
    func sessioneDiControllo(database: String, per uso: UsoControllo, politica: PoliticaSQL,
                             limiti: LimitiEsecuzione = .attivita) throws -> SessioneSQL {
        let nome = "\(database)/\(uso.rawValue)"
        blocco.lock()
        let pronta = copieDiControllo[nome]
        blocco.unlock()
        if let pronta { return try SessioneSQL(contenuto: pronta, politica: politica, limiti: limiti) }

        let dati = try copiaDiControllo(database, uso)
        blocco.lock()
        copieDiControllo[nome] = dati
        blocco.unlock()
        return try SessioneSQL(contenuto: dati, politica: politica, limiti: limiti)
    }

    private func copiaDiControllo(_ database: String, _ uso: UsoControllo) throws -> Data {
        let origine = try nuovaSessione(database: database, politica: .laboratorio)
        let copia = try SessioneSQL(contenuto: nil, politica: .laboratorio)
        try copia.eseguiFidato("PRAGMA foreign_keys = OFF")
        let contenuto = try origine.fidato { try Istantanea($0) }
        let scostamento: Int64 = 1000

        for (nome, tabella) in contenuto.tabelle {
            guard let oggetto = contenuto.schema[nome] else { continue }
            // INT PRIMARY KEY si comporta come INTEGER PRIMARY KEY, ma non decide la posizione
            // fisica delle righe.
            try copia.eseguiFidato(uso == .modifiche ? oggetto.sql : oggetto.sql.replacingOccurrences(
                of: "INTEGER PRIMARY KEY", with: "INT PRIMARY KEY"))
            let esterne = try origine.leggiFidato("PRAGMA foreign_key_list(\(nomeSQL(oggetto.nome)))")
                .righe.map { $0[3].descrizione }
            let univoche = try Self.colonneUnivoche(origine, tabella: oggetto.nome)
            let daSpostare = Set(tabella.chiave.map { tabella.colonne[$0] } + esterne)
            let doppie = tabella.righe.map { riga in
                zip(tabella.colonne, riga).map { colonna, valore -> ValoreSQL in
                    if daSpostare.contains(colonna), case .intero(let n) = valore {
                        return .intero(n + scostamento)
                    }
                    if univoche.contains(colonna), case .testo(let t) = valore { return .testo("bis." + t) }
                    return valore
                }
            }
            for riga in (tabella.righe + doppie).reversed() {
                let valori = riga.map(Self.letterale).joined(separator: ", ")
                try copia.eseguiFidato("INSERT INTO \(nomeSQL(oggetto.nome)) VALUES (\(valori))")
            }
        }
        guard try coerente(copia) else {
            throw ErroreMotore(messaggio: "La copia di controllo di «\(database)» non è coerente.")
        }
        var aggiunte = RigheDiControllo.per(database).map { [$0] } ?? []
        if uso == .letture {
            aggiunte += RigheDiControllo.indici(database).enumerated().map {
                "CREATE INDEX controllo_\($0.offset) ON \($0.element)"
            }
        }
        // Se un'edizione futura del corso cambia gli archivi, la copia resta utile anche senza aggiunte.
        try copia.eseguiFidato("BEGIN")
        let riuscite = (try? aggiunte.forEach(copia.eseguiFidato)) != nil
        try copia.eseguiFidato(riuscite && coerente(copia) ? "COMMIT" : "ROLLBACK")
        return try copia.contenuto()
    }

    private func coerente(_ sessione: SessioneSQL) throws -> Bool {
        try sessione.leggiFidato("PRAGMA foreign_key_check").righe.isEmpty
    }

    private static func colonneUnivoche(_ sessione: SessioneSQL, tabella: String) throws -> Set<String> {
        var nomi: Set<String> = []
        for indice in try sessione.leggiFidato("PRAGMA index_list(\(nomeSQL(tabella)))").righe
        where indice[2] == .intero(1) && indice[3] == .testo("u") {
            let campi = try sessione.leggiFidato("PRAGMA index_info(\(nomeSQL(indice[1].descrizione)))").righe
            nomi.formUnion(campi.map { $0[2].descrizione })
        }
        return nomi
    }

    private static func letterale(_ valore: ValoreSQL) -> String {
        switch valore {
        case .testo(let t): return "'" + t.replacingOccurrences(of: "'", with: "''") + "'"
        case .binario(let d): return "X'" + d.map { String(format: "%02X", $0) }.joined() + "'"
        default: return valore.descrizione
        }
    }
}
