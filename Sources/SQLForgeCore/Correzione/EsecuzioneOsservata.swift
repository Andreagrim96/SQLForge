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
    func differenza(da soluzione: ProvaDiControllo, _ comuni: ControlliComuni) -> String? {
        if let errore = osservata.esecuzione.errore {
            return "la risposta si interrompe. " + comuni.spiega(errore, .iniziale)
        }
        if let testo = Self.differenza(osservata.variazioni, soluzione.osservata.variazioni) { return testo }
        if let attese = soluzione.osservata.interne.last,
           !osservata.interne.contains(where: { EsecuzioneOsservata.uguali($0, attese) }) {
            return Self.differenza(osservata.interne.last ?? [:], attese)
        }
        for (nome, attesa) in soluzione.viste {
            let trovate = viste[nome]?.righe ?? []
            if !Confronto.stesseRighe(trovate, attesa.righe) {
                return "la vista \(nome) " + Confronto.esempio("mostra", trovate, attesa.righe) + "."
            }
        }
        if let attesa = soluzione.osservata.lettureInterne.first?.tabella,
           !osservata.lettureInterne.compactMap(\.tabella).contains(where: {
               ConfrontoLettura($0, attesa, decimali: nil).differenza == .nessuna
           }) {
            return "la lettura intermedia non mostra il valore previsto."
        }
        return nil
    }

    private static func differenza(_ reali: [String: Variazione], _ attese: [String: Variazione]) -> String? {
        for nome in Set(reali.keys).union(attese.keys).sorted() {
            let vuota = Variazione(prima: [], dopo: [])
            let reale = reali[nome] ?? vuota, attesa = attese[nome] ?? vuota
            // Prima le righe toccate, poi i nuovi valori.
            if !Confronto.stesseRighe(reale.prima, attesa.prima) {
                return "in \(nome) " + Confronto.esempio("cambia", reale.prima, attesa.prima) + "."
            }
            if !Confronto.stesseRighe(reale.dopo, attesa.dopo) {
                return "in \(nome) " + Confronto.esempio("scrive", reale.dopo, attesa.dopo) + "."
            }
        }
        return nil
    }
}
