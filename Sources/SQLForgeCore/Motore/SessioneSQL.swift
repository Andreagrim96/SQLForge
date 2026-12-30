import Foundation
import SQLite3

/// Una copia di esercitazione con la sua connessione.
///
/// Più comandi eseguiti sulla stessa sessione lavorano sulla stessa copia, comprese le
/// transazioni lasciate aperte. Per ripartire dai dati iniziali si crea un'altra sessione.
public final class SessioneSQL: @unchecked Sendable {
    public let politica: PoliticaSQL
    public let limiti: LimitiEsecuzione

    private let blocco = NSRecursiveLock()
    private let guardiano: Guardiano
    private let interruttore = Interruttore()
    private let connessione: ConnessioneSQLite

    /// Chiamato prima di ogni istruzione, quando la connessione è ancora ferma alla precedente.
    typealias Osservatore = (_ verbo: VerboSQL, _ sessione: SessioneSQL) throws -> Void

    init(contenuto: Data?, politica: PoliticaSQL, limiti: LimitiEsecuzione = .attivita) throws {
        self.politica = politica
        self.limiti = limiti
        guardiano = Guardiano(politica: politica)
        connessione = try ConnessioneSQLite(
            contenuto: contenuto, guardiano: guardiano, interruttore: interruttore)
    }

    /// Vero se c'è una transazione aperta e non ancora confermata o annullata.
    public var transazioneAperta: Bool {
        blocco.lock()
        defer { blocco.unlock() }
        return connessione.inTransazione
    }

    /// Ferma la query in corso. Si può chiamare da qualunque thread.
    public func interrompi() { interruttore.richiediArresto() }

    /// Da chiamare prima di affidare `esegui` a un altro thread: se il Mac è carico la query parte in
    /// ritardo, e senza annuncio un «Interrompi» premuto nel frattempo andrebbe perso.
    public func annuncia() { interruttore.annuncia() }

    // MARK: SQL dell'utente

    /// Esegue tutto il testo, un'istruzione dopo l'altra, sulla stessa connessione.
    /// Si ferma al primo errore e restituisce anche ciò che è riuscito prima.
    public func esegui(_ sql: String) -> EsitoEsecuzione {
        esegui(sql, osservatore: nil)
    }

    func esegui(_ sql: String, osservatore: Osservatore?) -> EsitoEsecuzione {
        conPilaAmpia { self.eseguiQui(sql, osservatore: osservatore) }
    }

    private func eseguiQui(_ sql: String, osservatore: Osservatore?) -> EsitoEsecuzione {
        blocco.lock()
        defer { blocco.unlock() }

        var esito = EsitoEsecuzione()
        if AnalisiSQL(sql).istruzioni.contains(where: { $0.elementiCopiati > Self.massimoElementiCopiati }) {
            esito.errore = ErroreSQL(genere: .memoriaEsaurita, codice: SQLITE_NOMEM, messaggio: "too many CTE references",
                                     posizione: nil, istruzione: 0, blocco: nil)
            esito.transazioneAperta = connessione.inTransazione
            return esito
        }
        let partenza = DispatchTime.now().uptimeNanoseconds
        // SQLite considera finito il testo al primo carattere nullo: al suo posto si mette uno spazio.
        var byte = sql.utf8.map { $0 == 0 ? CChar(32) : CChar(bitPattern: $0) }
        let numero = byte.count
        byte.append(0)
        var spazio = limiti.byte

        interruttore.avvia(limiti)
        defer {
            interruttore.disattiva()
            guardiano.fidato = true
        }

        byte.withUnsafeBufferPointer { memoria in
            guard let base = memoria.baseAddress else { return }
            var inizio = 0
            while inizio < numero {
                guardiano.nuovaIstruzione()
                guardiano.fidato = false

                var istruzione: OpaquePointer?
                var coda: UnsafePointer<CChar>?
                // Con la lunghezza, SQLite applicherebbe il suo limite a tutto il testo che resta. Così lo applica
                // alla singola istruzione, e il testo finisce al carattere nullo aggiunto sopra.
                let rc = sqlite3_prepare_v3(connessione.db, base + inizio, -1, 0, &istruzione, &coda)
                let fine = coda.map { $0 - base } ?? numero
                let testo = Self.testo(base, inizio, max(inizio, fine))
                let analisi = AnalisiSQL(testo).istruzioni.first

                guard rc == SQLITE_OK else {
                    var errore = errore(rc, istruzione: esito.istruzioni.count, inizio: inizio)
                    // Con troppi riferimenti nessuna vista è scritta male, e rileggerle tutte costerebbe caro.
                    if errore.genere == .sqlite, errore.posizione == nil, !errore.messaggio.hasPrefix("too many references"), let analisi {
                        guardiano.fidato = true
                        errore.vista = vistaConErrore(errore.messaggio, lettaDa: analisi.elementi, connessione.viste())
                    }
                    esito.errore = errore
                    return
                }
                // Spazi e commenti dopo l'ultima istruzione.
                guard let istruzione else {
                    inizio = max(fine, inizio + 1)
                    continue
                }
                defer { sqlite3_finalize(istruzione) }
                let verbo = analisi?.verbo ?? .altro

                if verbo == .vacuum {
                    // VACUUM INTO scriverebbe un file: il motore lo rifiuterebbe comunque.
                    guardiano.segnala(.altriArchivi)
                    esito.errore = errore(SQLITE_AUTH, istruzione: esito.istruzioni.count, inizio: inizio)
                    return
                }

                // Un testo con migliaia di istruzioni brevi non passa mai dal controllo periodico.
                if interruttore.deveFermarsi() {
                    esito.errore = errore(SQLITE_INTERRUPT, istruzione: esito.istruzioni.count, inizio: nil)
                    return
                }

                if let osservatore {
                    guardiano.fidato = true
                    try? osservatore(verbo, self)
                    guardiano.fidato = false
                }

                let prima = connessione.inTransazione
                let avvio = DispatchTime.now().uptimeNanoseconds
                let (tabella, codice) = leggiRighe(istruzione, &spazio)
                guard codice == SQLITE_DONE else {
                    esito.errore = errore(codice, istruzione: esito.istruzioni.count, inizio: nil)
                    return
                }
                var eseguita = EsitoIstruzione(
                    testo: testo,
                    verbo: verbo,
                    tabella: tabella,
                    righeModificate: verbo.modificaDati ? Int(sqlite3_changes64(connessione.db)) : nil,
                    transazionePrima: prima,
                    transazioneDopo: connessione.inTransazione,
                    traccia: guardiano.traccia,
                    durata: Double(DispatchTime.now().uptimeNanoseconds - avvio) / 1e9)
                if let analisi {
                    guardiano.fidato = true
                    eseguita.consigli = ConsigliSQL(eseguita, analisi, archivio: connessione).tutti
                    guardiano.fidato = false
                }
                esito.istruzioni.append(eseguita)
                inizio = max(fine, inizio + 1)
            }
        }
        esito.transazioneAperta = connessione.inTransazione
        esito.durata = Double(DispatchTime.now().uptimeNanoseconds - partenza) / 1e9
        return esito
    }

    /// La vista che impedisce di eseguire un comando giusto. Se una vista ne legge un'altra conta la più interna.
    private func vistaConErrore(_ messaggio: String, lettaDa elementi: [TokenSQL], _ viste: [(nome: String, query: String)]) -> VistaConErrore? {
        let nomi = Set(elementi.filter(\.eNome).map { $0.nomePulito.lowercased() })
        // Dentro una vista SQLite scrive «main.cliente» al posto di «cliente».
        func essenziale(_ messaggio: String) -> String { messaggio.replacingOccurrences(of: "main.", with: "") }
        for (i, vista) in viste.enumerated() where nomi.contains(vista.nome.lowercased()) {
            // Una vista può essere scritta male anche quando l'errore è un altro: «DROP TABLE v», per esempio.
            guard let difetto = connessione.difetto(di: vista.query), essenziale(difetto.messaggio) == essenziale(messaggio) else { continue }
            var altre = viste
            altre.remove(at: i)
            return vistaConErrore(messaggio, lettaDa: LettoreSQL.leggi(vista.query), altre)
                ?? VistaConErrore(nome: vista.nome, query: vista.query, messaggio: difetto.messaggio, posizione: difetto.posizione)
        }
        return nil
    }

    /// SQLite copia le CTE mentre prepara la query, quando il tempo massimo ancora non vale: oltre questo limite
    /// servirebbero molti secondi. Una query scritta a mano ne copia al più qualche migliaio.
    private static let massimoElementiCopiati = 200_000.0

    /// - Parameter spazio: i byte che si possono ancora conservare.
    private func leggiRighe(_ istruzione: OpaquePointer, _ spazio: inout Int) -> (Tabella?, Int32) {
        guard sqlite3_column_count(istruzione) > 0 else {
            var rc = sqlite3_step(istruzione)
            while rc == SQLITE_ROW { rc = sqlite3_step(istruzione) }
            return (nil, rc)
        }
        var tabella = Tabella(colonne: ConnessioneSQLite.colonne(istruzione), righe: [], righeTotali: 0)
        while true {
            let rc = sqlite3_step(istruzione)
            guard rc == SQLITE_ROW else { return (tabella, rc) }
            tabella.righeTotali += 1
            guard tabella.righe.count < limiti.righe, spazio > 0 else { continue }
            let riga = ConnessioneSQLite.riga(istruzione)
            for valore in riga {
                switch valore {
                case .testo(let t): spazio -= t.utf8.count + 16
                case .binario(let d): spazio -= d.count + 16
                default: spazio -= 16
                }
            }
            tabella.righe.append(riga)
        }
    }

    private static func testo(_ base: UnsafePointer<CChar>, _ inizio: Int, _ fine: Int) -> String {
        let parte = UnsafeBufferPointer(start: base + inizio, count: fine - inizio)
        return String(decoding: parte.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func errore(_ rc: Int32, istruzione: Int, inizio: Int?) -> ErroreSQL {
        let db = connessione.db
        var genere = ErroreSQL.Genere.sqlite
        var messaggio = String(cString: sqlite3_errmsg(db))
        if guardiano.blocco != nil {
            genere = .bloccato
            messaggio = "not authorized"
        } else if rc & 0xff == SQLITE_INTERRUPT {
            messaggio = "interrupted"
            switch interruttore.motivo {
            case .tempo: genere = .tempoScaduto
            case .memoria: genere = .memoriaEsaurita
            case .richiesta, nil: genere = .interrotto
            }
        }
        var posizione: Int?
        if let inizio, genere == .sqlite {
            let scarto = sqlite3_error_offset(db)
            if scarto >= 0 { posizione = inizio + Int(scarto) }
        }
        return ErroreSQL(genere: genere, codice: rc, messaggio: messaggio, posizione: posizione,
                         istruzione: istruzione, blocco: guardiano.blocco)
    }

    // MARK: Controlli interni del corso

    /// Esegue un comando del corso sulla stessa copia, fuori dalle regole imposte all'utente.
    func fidato<T>(_ lavoro: (ConnessioneSQLite) throws -> T) rethrows -> T {
        blocco.lock()
        defer { blocco.unlock() }
        let precedente = guardiano.fidato
        guardiano.fidato = true
        defer { guardiano.fidato = precedente }
        return try lavoro(connessione)
    }

    func eseguiFidato(_ sql: String) throws { try fidato { try $0.esegui(sql) } }

    func leggiFidato(_ sql: String) throws -> Tabella { try fidato { try $0.leggi(sql) } }

    /// Come `leggiFidato`, per una lettura che passa da una vista scritta dall'utente: può durare
    /// all'infinito, quindi valgono gli stessi limiti di «Esegui».
    func leggiVista(_ sql: String) throws -> Tabella {
        interruttore.avvia(limiti)
        defer { interruttore.disattiva() }
        return try leggiFidato(sql)
    }

    func contenuto() throws -> Data { try fidato { try $0.serializza() } }

    /// Tabelle, viste e colonne presenti ora nella copia, per la scheda del simulatore.
    public func struttura() throws -> [OggettoArchivio] {
        try conPilaAmpia { Result { try self.strutturaQui() } }.get()
    }

    private func strutturaQui() throws -> [OggettoArchivio] {
        try fidato { connessione in
            let elenco = try connessione.leggi("""
                SELECT type, name FROM main.sqlite_master
                WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'
                ORDER BY type, rowid
                """)
            return elenco.righe.compactMap { riga in
                guard case .testo(let tipo) = riga[0], case .testo(let nome) = riga[1] else { return nil }
                // Una vista rimasta senza la sua tabella non è leggibile: la si elenca comunque.
                let campi = (try? connessione.leggi("PRAGMA main.table_info(\(nomeSQL(nome)))"))?.righe ?? []
                // Una vista non contiene righe: per contarle bisognerebbe eseguire la sua query, che può non finire mai.
                let numero = tipo == "view" ? nil
                    : try? connessione.leggi("SELECT COUNT(*) FROM main.\(nomeSQL(nome))").righe.first?.first
                var righe: Int?
                if case .intero(let n)? = numero { righe = Int(n) }
                return OggettoArchivio(
                    nome: nome, vista: tipo == "view", righe: righe,
                    colonne: campi.map { campo in
                        ColonnaArchivio(nome: campo[1].descrizione, tipo: campo[2].descrizione,
                                        obbligatoria: campo[3] == .intero(1),
                                        chiave: campo[5] != .intero(0))
                    })
            }
        }
    }
}

public struct ColonnaArchivio: Hashable, Sendable, Identifiable {
    public let nome: String
    public let tipo: String
    public let obbligatoria: Bool
    public let chiave: Bool
    public var id: String { nome }
}

public struct OggettoArchivio: Hashable, Sendable, Identifiable {
    public let nome: String
    public let vista: Bool
    public let righe: Int?
    public let colonne: [ColonnaArchivio]
    public var id: String { nome }
}
