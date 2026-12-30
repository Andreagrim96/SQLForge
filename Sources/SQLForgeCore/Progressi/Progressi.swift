import Foundation

/// Una verifica richiesta dall'utente su un esercizio.
public struct Tentativo: Codable, Hashable, Sendable {
    public let data: Date
    public let sql: String
    public let giudizio: EsitoVerifica.Giudizio
    public let sintesi: String
    public let conSuggerimento: Bool
    public let conSoluzione: Bool
}

/// Un percorso completo su un esercizio, dal foglio bianco alla soluzione.
///
/// Chi consulta la soluzione può ricominciare: nasce un nuovo ciclo, con l'editor vuoto e gli
/// aiuti di nuovo chiusi, mentre quello precedente resta registrato.
public struct Ciclo: Codable, Hashable, Sendable {
    public var inizio: Date
    /// I dati su cui si esercita l'utente. La ripetizione propone la seconda serie.
    public var serie: SerieDati
    /// La prima esecuzione o verifica. Gli aiuti si aprono solo dopo un tentativo.
    public var provato: Date?
    public var suggerimento: Date?
    public var soluzione: Date?
    public var superato: Date?
    /// Vero se la soluzione era ancora chiusa quando l'esercizio è stato superato.
    public private(set) var autonomo = false
    /// Il programma non poteva decidere e l'utente ha confermato con l'autovalutazione.
    public var dichiarato = false
    public var tentativi: [Tentativo] = []
    /// Il testo rimasto nell'editor quando si è ricominciato, se non era stato verificato.
    public internal(set) var bozzaFinale: String?

    public init(inizio: Date, serie: SerieDati) {
        self.inizio = inizio
        self.serie = serie
    }

    mutating func supera(_ data: Date) {
        guard superato == nil else { return }
        superato = data
        autonomo = soluzione == nil
    }
}

/// Un testo già scritto per un esercizio, da rileggere o da ricopiare.
public struct RispostaPrecedente: Hashable, Sendable, Identifiable {
    public let id: Int
    public let sql: String
    /// Assente per una bozza mai verificata.
    public let tentativo: Tentativo?
}

public struct ProgressoEsercizio: Codable, Hashable, Sendable {
    public enum Stato: String, Sendable {
        case daIniziare
        case inCorso
        /// Svolto correttamente senza consultare la soluzione.
        case autonomo
        /// Corretto, ma dopo aver visto la soluzione.
        case conSoluzione
    }

    /// Il testo presente nell'editor, salvato mentre si scrive.
    public var bozza = ""
    public private(set) var cicli: [Ciclo]

    public init(inizio: Date = Date()) { cicli = [Ciclo(inizio: inizio, serie: .iniziale)] }

    /// Quanti tentativi conservare per ciclo.
    static let massimoTentativi = 50

    public var attuale: Ciclo { cicli[cicli.count - 1] }
    public var ripetizioni: Int { cicli.count - 1 }
    public var tentativi: Int { cicli.reduce(0) { $0 + $1.tentativi.count } }
    public var soluzioneConsultata: Bool { cicli.contains { $0.soluzione != nil } }

    /// Vero quando si ripete l'esercizio e la soluzione vista nei cicli precedenti deve restare chiusa.
    /// Lo sono anche le risposte scritte dopo averla letta: basterebbe ricopiarle.
    public var risposteRiservate: Bool {
        attuale.superato == nil && attuale.soluzione == nil && soluzioneConsultata
    }

    /// Le risposte di tutti i cicli, dalla più recente. Lo stesso testo verificato più volte di
    /// seguito conta una volta sola; quello ancora nell'editor non compare.
    public var rispostePrecedenti: [RispostaPrecedente] {
        let riservate = risposteRiservate
        var risposte: [RispostaPrecedente] = []
        func aggiungi(_ sql: String, _ tentativo: Tentativo?) {
            if risposte.last?.sql == sql { risposte.removeLast() }
            risposte.append(RispostaPrecedente(id: risposte.count, sql: sql, tentativo: tentativo))
        }
        for ciclo in cicli {
            for tentativo in ciclo.tentativi where !(riservate && tentativo.conSoluzione) {
                aggiungi(tentativo.sql, tentativo)
            }
            if let testo = ciclo.bozzaFinale, !(riservate && ciclo.soluzione != nil) { aggiungi(testo, nil) }
        }
        if risposte.last?.sql == bozza { risposte.removeLast() }
        return risposte.reversed()
    }

    /// L'ultima verifica chiesta proprio su questo testo.
    public func ultimoTentativo(con sql: String) -> Tentativo? {
        cicli.reversed().lazy.compactMap { $0.tentativi.last { $0.sql == sql } }.first
    }

    /// Vero se l'esercizio è svolto solo grazie all'autovalutazione, senza una risposta che il
    /// programma abbia riconosciuto corretta.
    public var soloDichiarato: Bool { stato == .autonomo && !cicli.contains { $0.autonomo && !$0.dichiarato } }

    /// Vero se l'utente ha confermato con l'autovalutazione proprio questa risposta.
    public func confermata(_ sql: String) -> Bool {
        cicli.contains { ciclo in
            guard ciclo.dichiarato, let superato = ciclo.superato else { return false }
            return ciclo.tentativi.last { $0.data <= superato }?.sql == sql
        }
    }

    public var stato: Stato {
        if cicli.contains(where: \.autonomo) { return .autonomo }
        if cicli.contains(where: { $0.superato != nil }) { return .conSoluzione }
        let toccato = !bozza.isEmpty || cicli.count > 1 || attuale.provato != nil
            || attuale.suggerimento != nil || attuale.soluzione != nil
        return toccato ? .inCorso : .daIniziare
    }

    private mutating func modifica(_ cambia: (inout Ciclo) -> Void) { cambia(&cicli[cicli.count - 1]) }

    /// L'utente ha eseguito qualcosa, anche senza chiedere la verifica.
    public mutating func registraProva(data: Date = Date()) {
        modifica { if $0.provato == nil { $0.provato = data } }
    }

    public mutating func registra(_ esito: EsitoVerifica, sql: String, data: Date = Date()) {
        modifica { ciclo in
            if ciclo.provato == nil { ciclo.provato = data }
            ciclo.tentativi.append(Tentativo(
                data: data, sql: sql, giudizio: esito.giudizio, sintesi: esito.sintesi,
                conSuggerimento: ciclo.suggerimento != nil, conSoluzione: ciclo.soluzione != nil))
            if ciclo.tentativi.count > Self.massimoTentativi { ciclo.tentativi.removeFirst() }
            if esito.giudizio == .corretta { ciclo.supera(data) }
        }
    }

    /// Conferma un tentativo che il programma ha lasciato da rivedere.
    public mutating func dichiaraCorretto(data: Date = Date()) {
        guard attuale.tentativi.last?.giudizio == .daRivedere, attuale.superato == nil else { return }
        modifica { $0.supera(data); $0.dichiarato = true }
    }

    public mutating func mostraSuggerimento(data: Date = Date()) {
        modifica { if $0.suggerimento == nil { $0.suggerimento = data } }
    }

    public mutating func mostraSoluzione(data: Date = Date()) {
        modifica { if $0.soluzione == nil { $0.soluzione = data } }
    }

    /// Riparte da un foglio bianco. Di norma si passa alla seconda serie di dati.
    public mutating func ricomincia(serie: SerieDati = .variante, data: Date = Date()) {
        let testo = bozza
        if !AnalisiSQL(testo).vuota, testo != attuale.tentativi.last?.sql { modifica { $0.bozzaFinale = testo } }
        bozza = ""
        cicli.append(Ciclo(inizio: data, serie: serie))
    }
}

/// Il foglio di una verifica o dell'esame non ancora consegnato.
public struct FoglioProva: Codable, Hashable, Sendable {
    public var iniziato: Date
    public var quiz: [String: String] = [:]
    public var sql: [String: String] = [:]
    public var frasi: [String: String] = [:]

    public init(iniziato: Date = Date()) { self.iniziato = iniziato }

    /// Un foglio nuovo che conserva solo i compiti già svolti a punteggio pieno.
    public init(ripetendo consegna: Consegna, iniziato: Date = Date()) {
        self.init(iniziato: iniziato)
        for punteggio in consegna.punteggi where punteggio.totale == punteggio.massimo {
            sql[punteggio.id] = consegna.risposte[punteggio.id]
            frasi[punteggio.id] = consegna.frasi[punteggio.id]
        }
    }

    public func risposteDate(su domande: [Quiz], _ prove: [Prova]) -> Int {
        domande.filter { quiz[$0.id] != nil }.count
            + prove.filter { !AnalisiSQL(sql[$0.id] ?? "").vuota }.count
    }
}

public struct ProgressoVerifica: Codable, Hashable, Sendable {
    public var foglio: FoglioProva?
    public var consegne: [Consegna] = []

    public init() {}

    public var superata: Bool { consegne.contains { $0.esito.stato.raggiunta } }
    public var ultima: Consegna? { consegne.last }
    /// La consegna che rappresenta la prova. Averla superata conta più dei punti: all'esame si può
    /// arrivare a 38 su 40 e non superarlo, perché manca un requisito.
    public var migliore: Consegna? {
        consegne.max {
            $0.esito.stato.raggiunta == $1.esito.stato.raggiunta
                ? $0.esito.totale < $1.esito.totale : $1.esito.stato.raggiunta
        }
    }
}

public struct ComandoEseguito: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let data: Date
    public let archivio: String
    public let sql: String
    public let riuscito: Bool

    public init(data: Date = Date(), archivio: String, sql: String, riuscito: Bool) {
        id = UUID()
        self.data = data
        self.archivio = archivio
        self.sql = sql
        self.riuscito = riuscito
    }
}

public struct ProgressoSimulatore: Codable, Hashable, Sendable {
    /// Il nome con cui si ricorda l'archivio vuoto, che non è fra quelli del corso.
    public static let vuoto = "vuoto"

    public var archivio = "negozio"
    public var serie: SerieDati = .iniziale
    /// Un testo per ogni archivio, così cambiando scenario non si perde nulla.
    public var bozze: [String: String] = [:]
    public var cronologia: [ComandoEseguito] = []

    public init() {}

    /// Il database da aprire. Assente per l'archivio vuoto.
    public var database: String? { archivio == Self.vuoto ? nil : archivio }

    public mutating func registra(_ comando: ComandoEseguito) {
        if let ultimo = cronologia.last, ultimo.sql == comando.sql, ultimo.archivio == comando.archivio {
            cronologia.removeLast()
        }
        cronologia.append(comando)
        if cronologia.count > 200 { cronologia.removeFirst(cronologia.count - 200) }
    }
}

/// Lo stato di una lezione nel percorso.
public enum StatoLezione: String, Sendable {
    case daIniziare
    case inCorso
    /// Raggiunto il numero minimo di esercizi svolti in autonomia.
    case completata
}

/// Tutto ciò che l'utente ha fatto, per una versione del corso. Gli ID sono quelli dei file.
public struct Progressi: Codable, Hashable, Sendable {
    public static let formatoAttuale = 1

    public var formato = Progressi.formatoAttuale
    public let versioneCorso: String
    public var introduzioneLetta: Date?
    /// Quando ogni lezione è stata aperta l'ultima volta.
    public var lezioniAperte: [String: Date] = [:]
    /// Il punto raggiunto in ogni lezione, per riprendere da lì.
    public var puntoLezione: [String: String] = [:]
    /// Il testo modificato degli esempi. Assente quando è quello originale.
    public var esempi: [String: String] = [:]
    public var esercizi: [String: ProgressoEsercizio] = [:]
    /// Per ID di modulo, più `Revisore.esame`.
    public var verifiche: [String: ProgressoVerifica] = [:]
    public var simulatore = ProgressoSimulatore()
    /// L'ultima schermata aperta, nel formato usato dall'interfaccia.
    public var ultimaSchermata: String?

    public init(versioneCorso: String) { self.versioneCorso = versioneCorso }

    /// I campi aggiunti in futuro non devono rendere illeggibili i file di oggi: a parte la
    /// versione, ciò che manca prende il valore iniziale.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        versioneCorso = try c.decode(String.self, forKey: .versioneCorso)
        formato = try c.decode(Int.self, forKey: .formato)
        introduzioneLetta = try c.decodeIfPresent(Date.self, forKey: .introduzioneLetta)
        lezioniAperte = try c.decodeIfPresent([String: Date].self, forKey: .lezioniAperte) ?? [:]
        puntoLezione = try c.decodeIfPresent([String: String].self, forKey: .puntoLezione) ?? [:]
        esempi = try c.decodeIfPresent([String: String].self, forKey: .esempi) ?? [:]
        esercizi = try c.decodeIfPresent([String: ProgressoEsercizio].self, forKey: .esercizi) ?? [:]
        verifiche = try c.decodeIfPresent([String: ProgressoVerifica].self, forKey: .verifiche) ?? [:]
        simulatore = try c.decodeIfPresent(ProgressoSimulatore.self, forKey: .simulatore) ?? ProgressoSimulatore()
        ultimaSchermata = try c.decodeIfPresent(String.self, forKey: .ultimaSchermata)
    }

    public func esercizio(_ id: String) -> ProgressoEsercizio { esercizi[id] ?? ProgressoEsercizio() }

    public func autonomi(in lezione: Lezione) -> Int {
        lezione.esercizi.filter { esercizi[$0.id]?.stato == .autonomo }.count
    }

    public func stato(di lezione: Lezione, regole: Valutazione.PerLezione) -> StatoLezione {
        if autonomi(in: lezione) >= regole.autonomiMinimi { return .completata }
        let iniziata = lezioniAperte[lezione.id] != nil
            || lezione.esercizi.contains { (esercizi[$0.id]?.stato ?? .daIniziare) != .daIniziare }
        return iniziata ? .inCorso : .daIniziare
    }

    public func completate(_ corso: Corso, regole: Valutazione.PerLezione) -> Int {
        corso.lezioni.filter { stato(di: $0, regole: regole) == .completata }.count
    }

    /// La prima lezione non ancora completata, nell'ordine del corso.
    public func prossimaLezione(_ corso: Corso, regole: Valutazione.PerLezione) -> Lezione? {
        corso.lezioni.first { stato(di: $0, regole: regole) != .completata }
    }

    /// L'ultima lezione aperta, se non è stata completata nel frattempo.
    public func lezioneDaRiprendere(_ corso: Corso, regole: Valutazione.PerLezione) -> Lezione? {
        let recente = lezioniAperte.max { $0.value < $1.value }.flatMap { corso.lezione($0.key) }
        if let recente, stato(di: recente, regole: regole) != .completata { return recente }
        return prossimaLezione(corso, regole: regole)
    }

    /// Vero finché il percorso non è cominciato: si propongono l'introduzione e poi L01.
    public var primaVolta: Bool { introduzioneLetta == nil && lezioniAperte.isEmpty }

    /// Vero se non c'è ancora niente da conservare.
    public var vuoti: Bool {
        primaVolta && esempi.isEmpty && esercizi.isEmpty && verifiche.isEmpty && simulatore == ProgressoSimulatore()
    }
}
