/// Una risposta eseguita su una copia, con ciò che è cambiato alla fine e dentro le transazioni.
struct EsecuzioneOsservata {
    let esecuzione: EsitoEsecuzione
    let prima: Istantanea
    /// Assente se una tabella è diventata troppo grande per confrontarla.
    let dopo: Istantanea?
    /// Le differenze fra lo stato finale e quello iniziale.
    let variazioni: [String: Variazione]
    /// Le modifiche presenti un attimo prima di ogni COMMIT o ROLLBACK.
    let interne: [[String: Variazione]]
    /// Le tabelle diventate troppo grandi, alla fine o dentro una transazione.
    let enormi: Set<String>

    init(_ sql: String, su sessione: SessioneSQL) throws {
        let prima = try sessione.fidato { try Istantanea($0) }
        var interne: [[String: Variazione]] = []
        var enormi: Set<String> = []
        func scatta() throws -> Istantanea? {
            do {
                return try sessione.fidato { try Istantanea($0) }
            } catch let errore as Istantanea.TroppeRighe {
                enormi.insert(errore.tabella)
                return nil
            }
        }
        esecuzione = sessione.esegui(sql) { verbo, sessione in
            guard verbo == .commit || verbo == .rollback, sessione.transazioneAperta,
                  let durante = try scatta() else { return }
            interne.append(durante.variazioni(rispettoA: prima))
        }
        dopo = try scatta()
        variazioni = dopo?.variazioni(rispettoA: prima) ?? [:]
        self.prima = prima
        self.interne = interne
        self.enormi = enormi
    }

    static func uguali(_ a: [String: Variazione], _ b: [String: Variazione]) -> Bool {
        guard Set(a.keys) == Set(b.keys) else { return false }
        return a.allSatisfy { nome, variazione in
            guard let altra = b[nome] else { return false }
            return Confronto.stesseRighe(variazione.prima, altra.prima)
                && Confronto.stesseRighe(variazione.dopo, altra.dopo)
        }
    }

    /// Le letture fatte mentre una transazione era aperta.
    var lettureInterne: [EsitoIstruzione] {
        esecuzione.letture.filter { $0.transazionePrima && $0.transazioneDopo }
    }
}

/// Che cosa cambia sulla terza copia rispetto alla soluzione.
struct DifferenzaDiControllo {
    /// Una frase finita, da scrivere dopo «Con altre righe di prova, però,».
    let testo: String
    var ripetizioni: Confronto.Esempio.Ripetizioni?
    /// La sola colonna con un valore sbagliato.
    var colonna: String?
    /// La risposta arrotonda valori che la consegna vuole interi.
    var arrotondata = false
    /// Mancano soltanto delle righe.
    var soloMancanti = false
    /// La riga che manca contiene uno zero.
    var mancaUnoZero = false
    /// L'unico valore sbagliato è NULL, e quello giusto zero.
    var nullAlPostoDiZero = false
    /// La causa, se è stata provata.
    var causa: String?

    init(_ testo: String) { self.testo = testo }

    /// - Parameter colonne: i nomi delle colonne del risultato, se le righe vengono da una lettura.
    init(_ inizio: String, _ esempio: Confronto.Esempio, colonne: [String] = []) {
        testo = inizio + esempio.testo + "."
        ripetizioni = esempio.ripetizioni
        soloMancanti = esempio.soloMancanti
        mancaUnoZero = esempio.mancaUnoZero
        nullAlPostoDiZero = esempio.nullAlPostoDiZero
        colonna = esempio.colonna.flatMap { $0 < colonne.count ? colonne[$0] : nil }
    }
}

/// Ciò che una risposta fa sulla terza copia, da confrontare con ciò che fa la soluzione.
struct ProvaDiControllo {
    let osservata: EsecuzioneOsservata
    /// Il contenuto delle viste che la consegna chiede di creare.
    let viste: [String: Tabella]

    init(_ sql: String, _ materiale: MaterialeCorso, _ attivita: AttivitaSQL, viste nomi: [String],
         limiti: LimitiEsecuzione = .attivita) throws {
        let sessione = try materiale.archivi.sessioneDiControllo(
            database: attivita.database, per: .modifiche, politica: attivita.politica, limiti: limiti)
        osservata = try EsecuzioneOsservata(sql, su: sessione)
        viste = nomi.reduce(into: [:]) { $0[$1] = try? sessione.leggiVista("SELECT * FROM main.\(nomeSQL($1))") }
    }

    /// La prima differenza rispetto alla soluzione, in parole. Assente se fanno le stesse cose.
    /// - Parameter note: le righe giuste delle viste, sui dati che chi studia può vedere.
    func differenza(da soluzione: ProvaDiControllo, _ comuni: ControlliComuni, note: [[ValoreSQL]]) -> DifferenzaDiControllo? {
        if let errore = osservata.esecuzione.errore {
            return DifferenzaDiControllo("la risposta si interrompe. " + comuni.spiega(errore, .iniziale))
        }
        if let testo = Self.differenza(osservata.variazioni, soluzione.osservata.variazioni) { return testo }
        if let attese = soluzione.osservata.interne.last,
           !osservata.interne.contains(where: { EsecuzioneOsservata.uguali($0, attese) }) {
            return Self.differenza(osservata.interne.last ?? [:], attese)
        }
        for (nome, attesa) in soluzione.viste {
            let trovate = viste[nome]?.righe ?? []
            if !Confronto.stesseRighe(trovate, attesa.righe) {
                return DifferenzaDiControllo("la vista \(nome) ", Confronto.esempio("mostra", trovate, attesa.righe, note: note),
                                             colonne: attesa.colonne)
            }
        }
        let interne = osservata.lettureInterne.compactMap(\.tabella)
        if let attesa = soluzione.osservata.lettureInterne.first?.tabella,
           !interne.contains(where: { ConfrontoLettura($0, attesa, decimali: nil).differenza == .nessuna }) {
            return DifferenzaDiControllo((interne.last.map { ConfrontoLettura.descriviInterna($0, attesa, .iniziale) }
                ?? "manca la lettura intermedia.").replacingOccurrences(of: " sui dati iniziali.", with: ".").conInizialeMinuscola)
        }
        return nil
    }

    private static func differenza(_ reali: [String: Variazione], _ attese: [String: Variazione]) -> DifferenzaDiControllo? {
        for nome in Set(reali.keys).union(attese.keys).sorted() {
            let vuota = Variazione(prima: [], dopo: [])
            let reale = reali[nome] ?? vuota, attesa = attese[nome] ?? vuota
            // Prima le righe toccate, poi i nuovi valori.
            if !Confronto.stesseRighe(reale.prima, attesa.prima) {
                return DifferenzaDiControllo("in \(nome) ", Confronto.esempio("cambia", reale.prima, attesa.prima))
            }
            if !Confronto.stesseRighe(reale.dopo, attesa.dopo) {
                return DifferenzaDiControllo("in \(nome) ", Confronto.esempio("scrive", reale.dopo, attesa.dopo))
            }
        }
        return nil
    }
}
