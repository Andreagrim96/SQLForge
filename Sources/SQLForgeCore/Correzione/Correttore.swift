import Foundation

/// Corregge le risposte SQL.
///
/// L'intera risposta viene eseguita una sola volta su ciascuna copia nuova: quella con i dati
/// iniziali e quella con la seconda serie. Se va bene su entrambe, una terza copia con altre righe
/// serve a riconoscere condizioni dimenticate, criteri d’ordine mancanti e risposte costruite sui valori.
/// Il testo della soluzione non viene mai confrontato.
public final class Correttore: @unchecked Sendable {
    private let materiale: MaterialeCorso
    private let riferimenti: Riferimenti

    public init(_ materiale: MaterialeCorso) {
        self.materiale = materiale
        riferimenti = Riferimenti(materiale)
    }

    /// Corregge la risposta a un esercizio, a una prova o a un compito d'esame.
    public func valuta(_ id: String, risposta sql: String,
                       limiti: LimitiEsecuzione = .attivita) throws -> EsitoVerifica {
        try conPilaAmpia { Result { try self.valutaQui(id, risposta: sql, limiti: limiti) } }.get()
    }

    private func valutaQui(_ id: String, risposta sql: String,
                           limiti: LimitiEsecuzione) throws -> EsitoVerifica {
        let riferimento = try riferimenti.riferimento(id)
        guard !AnalisiSQL(sql).vuota else { return Self.senzaRisposta(riferimento) }
        if riferimento.attivita.criterio == .statoEPassaggi {
            var verifica = VerificaStato(materiale, riferimento, sql, limiti)
            return try verifica.esegui()
        }
        var verifica = VerificaLettura(materiale, riferimento, sql, limiti)
        return try verifica.esegui()
    }

    private static func senzaRisposta(_ riferimento: Riferimento) -> EsitoVerifica {
        let motivo = "Non c’è ancora una risposta da correggere."
        return EsitoVerifica(
            attivita: riferimento.attivita.id, giudizio: .nonCorretta,
            riscontri: [Riscontro(.esecuzione, .nonSoddisfatto, motivo)],
            serie: [], note: [], modificaEstranea: false,
            annullamentoEffettivo: riferimento.regola.transazione == .annullamento ? false : nil,
            punti: ElementiPunteggio(
                tabelleELegami: .nonSoddisfatto, condizioni: .nonSoddisfatto, tecnica: .nonSoddisfatto,
                risultatoIniziale: .nonSoddisfatto, risultatoVariante: .nonSoddisfatto,
                motivi: Dictionary(uniqueKeysWithValues: CriterioPunto.allCases.map { ($0.rawValue, motivo) })))
    }
}

/// Le cinque voci con cui si assegnano i punti.
public enum CriterioPunto: String, Codable, Sendable, CaseIterable {
    case tabelleELegami
    case condizioni
    case tecnica
    case risultatoIniziale
    case risultatoVariante
}

/// Il più severo fra più stati: basta un requisito mancante per non assegnare il punto.
func peggiore(_ stati: [StatoCriterio]) -> StatoCriterio {
    if stati.contains(.nonSoddisfatto) { return .nonSoddisfatto }
    return stati.contains(.daRivedere) ? .daRivedere : .soddisfatto
}

/// Controlli comuni alle letture e alle modifiche.
struct ControlliComuni {
    let materiale: MaterialeCorso
    let riferimento: Riferimento
    let sql: String
    /// Le istruzioni che formano la risposta. Le letture di prova scritte accanto non contano: il
    /// corso stesso invita a farle.
    var risposta: [AnalisiIstruzione] = []

    var attivita: AttivitaSQL { riferimento.attivita }

    static func righe(_ n: Int) -> String { n == 1 ? "1 riga" : "\(n) righe" }

    /// Per le voci in cui l'errore conta, ma non va spiegato di nuovo.
    static let interrotta = "La risposta si interrompe prima della fine."

    /// Spiega in italiano perché la risposta si è fermata, con il messaggio di SQLite in fondo.
    /// - Parameter testo: il comando eseguito, quando non è l'intera risposta.
    func spiega(_ errore: ErroreSQL, _ serie: SerieDati, testo: String? = nil) -> String {
        let dove = serie == .iniziale ? "" : "Sulla seconda serie di dati la risposta si interrompe. "
        switch errore.genere {
        case .bloccato: return dove + (errore.blocco?.spiegazione ?? "Il comando non è consentito.")
        case .tempoScaduto: return dove + "La query ha superato il tempo massimo."
        case .interrotto: return dove + "L’esecuzione è stata interrotta."
        case .memoriaEsaurita: return dove + "La query produce troppi dati."
        case .sqlite:
            let voce = SpiegatoreErrori(materiale).spiega(errore, sql: testo ?? sql, database: attivita.database)
            return dove + "\(voce.titolo). \(voce.spiegazione) Messaggio di SQLite: \(errore.messaggio)."
        }
    }

    /// I limiti per la seconda serie. Una query fermata sulla prima si fermerebbe di nuovo: inutile
    /// aspettare altrettanto.
    static func limiti(_ limiti: LimitiEsecuzione, dopo errore: ErroreSQL?) -> LimitiEsecuzione {
        guard let genere = errore?.genere, genere == .tempoScaduto || genere == .memoriaEsaurita else { return limiti }
        var brevi = limiti
        brevi.secondi = min(limiti.secondi, 0.5)
        return brevi
    }

    /// Righe e valori sono errori diversi: chi ha scelto bene le righe deve saperlo.
    /// - Parameter vista: « della vista», quando le righe non vengono dalla risposta.
    func righeSbagliate(_ differenza: ConfrontoLettura.Differenza?, _ serie: SerieDati, vista: String = "") -> String {
        let dove = serie == .iniziale ? "Sui dati iniziali " : "Sulla seconda serie di dati "
        switch differenza {
        case .valori(_, _, let colonne)? where colonne.count == 1: return dove + "la colonna \(colonne[0])\(vista) non ha i valori richiesti."
        case .valori?: return dove + "le righe\(vista.isEmpty ? " scelte" : vista), o i loro valori, non sono quelli richiesti."
        case .arrotondamento?, .arrotondamentoInPiu?, .numeriComeTesto?: return dove + "i valori\(vista) non hanno la forma richiesta."
        case .numeroColonne?: return "Le colonne\(vista) non sono quelle della consegna: non si può controllare se le righe sono giuste."
        default: return dove + "le righe\(vista.isEmpty ? " scelte" : vista) non sono quelle richieste."
        }
    }

    /// Gli identificativi confrontati nella risposta che la consegna non nomina.
    var identificativiEstranei: [IdentificativoScritto] {
        let numeri = Set(attivita.consegna.split { !$0.isNumber }.map(String.init))
        return risposta
            .flatMap(\.identificativiScritti)
            .filter { !numeri.contains($0.valore) }
            .sorted { ($0.colonna, $0.valore) < ($1.colonna, $1.valore) }
    }

    /// Per una risposta giusta che elenca gli identificativi invece di descriverli.
    var notaIdentificativi: String? {
        identificativiEstranei.isEmpty ? nil : "Hai scritto gli identificativi uno per uno. Qui va bene; una condizione con <=, >= "
            + "o BETWEEN è più breve e vale anche quando i dati cambiano."
    }

    /// - Parameter confermata: anche sulla copia di controllo la risposta fa ciò che fa la soluzione. Allora gli
    ///   identificativi elencati sono proprio quelli della consegna: «id fino a 3» è anche «id IN (1, 2, 3)».
    func generalita(tabelleUsate: Set<String>, confermata: Bool) -> Riscontro? {
        if tabelleUsate.isEmpty {
            return Riscontro(.generalita, .nonSoddisfatto,
                             "La risposta non legge alcuna tabella: i valori sono scritti a mano.")
        }
        let estranei = identificativiEstranei
        guard !confermata, !estranei.isEmpty else { return nil }
        let elenco = estranei.map { "\($0.colonna) \($0.valore)" }.joined(separator: ", ")
        // «Elimina solo l’intervento con id 3»: qui l'identificativo va scritto, ma quello giusto.
        if AnalisiSQL(riferimento.soluzione.sql).istruzioni.contains(where: { !$0.identificativiScritti.isEmpty }) {
            return Riscontro(.generalita, .nonSoddisfatto,
                             "La consegna non nomina \(elenco): rileggi quale identificativo indica.")
        }
        return Riscontro(.generalita, .nonSoddisfatto,
                         "La consegna non indica questi identificativi: \(elenco). Descrivi le righe con "
                         + "una condizione, così la query funziona anche quando i dati cambiano.")
    }

    /// Mancano righe che LEFT JOIN avrebbe conservato: la causa si vede dal testo.
    func righeSenzaCorrispondenza(_ differenza: DifferenzaDiControllo) -> String? {
        let soluzione = AnalisiSQL(riferimento.soluzione.sql).istruzioni
        guard differenza.soloMancanti, soluzione.contains(where: \.conservaSenzaCorrispondenza) else { return nil }
        if risposta.contains(where: { $0.filtraDopoLeftJoin(in: riferimento.scenario) }),
           !soluzione.contains(where: { $0.filtraDopoLeftJoin(in: riferimento.scenario) }) {
            return "La condizione in WHERE toglie le righe che LEFT JOIN conserva: spostala in ON, dopo AND."
        }
        return risposta.contains(where: \.scartaSenzaCorrispondenza)
            ? "JOIN scarta le righe senza corrispondenza: per conservarle serve LEFT JOIN." : nil
    }

    /// Giusta sui dati del corso ma non sulla terza copia: decide chi studia, con un esempio davanti.
    func soloSuiDatiDelCorso(_ differenza: DifferenzaDiControllo) -> Riscontro {
        let causa: String
        if let precisa = righeSenzaCorrispondenza(differenza) {
            causa = precisa
        } else if differenza.arrotondata {
            causa = "La consegna non chiede di arrotondare: togli ROUND."
        } else if differenza.ripetizioni == .mancanti, risposta.contains(where: \.toglieDoppioni) {
            causa = "La consegna non chiede di togliere le righe uguali."
        } else if differenza.ripetizioni == .inPiu, risposta.contains(where: \.usaJoin) {
            causa = "JOIN ripete una riga per ogni corrispondenza che trova."
        } else {
            let conParentesi = !AnalisiSQL(riferimento.soluzione.sql).istruzioni.contains(where: \.alternaAndOr)
            var cause = conParentesi && risposta.contains(where: \.alternaAndOr) ? ["da AND e OR senza parentesi"] : []
            cause.append("da una condizione dimenticata")
            if risposta.contains(where: \.confrontaAlConfine) { cause.append("da un confronto sbagliato al confine") }
            if differenza.colonna != nil, risposta.contains(where: \.raggruppa) { cause.append("da come raggruppi e riassumi le righe") }
            if risposta.contains(where: \.scegliePerOrdine) { cause.append("dal criterio usato a parità di valore") }
            if risposta.contains(where: \.confrontaConValori) { cause.append("da un valore scritto a mano") }
            causa = "Può dipendere \(cause.inParole(con: "o")): rileggi la consegna"
                + (differenza.colonna.map { " e controlla la colonna \($0)." } ?? ".")
        }
        return Riscontro(.generalita, .daRivedere,
                         "Sulle due serie di dati va bene. Con altre righe di prova, però, \(differenza.testo) \(causa)")
    }

    var dataDellaConsegna: Riscontro? {
        guard attivita.consegna.contains("10 marzo 2026"),
              risposta.contains(where: \.usaDataDiSistema) else { return nil }
        return Riscontro(.dataConsegna, .nonSoddisfatto,
                         "La consegna indica il 10 marzo 2026: scrivi quella data. "
                         + "Con la data del sistema il risultato cambierebbe ogni giorno.")
    }

    /// Un controllo per ciascuna tecnica chiesta dalla consegna.
    var tecnica: Riscontro? {
        let richieste = riferimento.regola.tecniche
        guard !richieste.isEmpty else { return nil }
        let mancanti = richieste.filter { tecnica in !risposta.contains { $0.usa(tecnica) } }
        if mancanti.isEmpty {
            return Riscontro(.tecnica, .soddisfatto, "Hai usato \(richieste.map(\.nome).inParole).")
        }
        if mancanti == [.cte], let nome = risposta.flatMap(\.nomiCTE).last {
            return Riscontro(.tecnica, .nonSoddisfatto, "La CTE \(nome) è scritta, ma la query non la usa.")
        }
        return Riscontro(.tecnica, .nonSoddisfatto,
                         "La consegna chiede di usare \(mancanti.map(\.nome).inParole).")
    }

    /// Tabelle e legami, valutati con ciò che il motore ha letto davvero.
    /// - Parameter errore: la risposta si è fermata, quindi non si sa che cosa avrebbe letto il resto.
    func tabelleELegami(usate: Set<String>, colonne: Set<ColonnaLetta>, risultatoGiusto: Bool, errore: Bool)
        -> (tabelle: Riscontro, legami: Riscontro?) {
        let mancanti = riferimento.tabelle.subtracting(usate).sorted()
        if errore, !mancanti.isEmpty {
            return (Riscontro(.tabelle, .nonSoddisfatto, Self.interrotta), nil)
        }
        let tabelle: Riscontro
        if riferimento.tabelle.isEmpty {
            tabelle = Riscontro(.tabelle, .soddisfatto, "La consegna non chiede di usare altre tabelle.")
        } else if mancanti.isEmpty {
            tabelle = Riscontro(.tabelle, .soddisfatto,
                                "Hai usato \(riferimento.tabelle.sorted().joined(separator: ", ")).")
        } else {
            tabelle = Riscontro(.tabelle, .nonSoddisfatto,
                                "Per rispondere \(mancanti.count == 1 ? "serve" : "servono") anche \(mancanti.inParole).")
        }
        guard !riferimento.colonneDiLegame.isEmpty else { return (tabelle, nil) }

        let nonLette = riferimento.colonneDiLegame.subtracting(colonne)
            .map { "\($0.tabella).\($0.colonna)" }.sorted()
        if !nonLette.isEmpty {
            return (tabelle, Riscontro(.legami, .nonSoddisfatto,
                                       "Il collegamento passa da \(nonLette.joined(separator: ", ")), "
                                       + "che la risposta non consulta."))
        }
        let scritti = risposta.reduce(into: Set<Legame>()) {
            $0.formUnion($1.legamiScritti(in: riferimento.scenario))
        }
        if riferimento.legami.isSubset(of: scritti) || risultatoGiusto {
            return (tabelle, Riscontro(.legami, .soddisfatto, "I collegamenti seguono le chiavi."))
        }
        let dubbi = riferimento.legami.subtracting(scritti).map(\.descrizione).sorted()
        return (tabelle, Riscontro(.legami, .daRivedere,
                                   "Controlla il collegamento \(dubbi.joined(separator: ", ")): "
                                   + "non riesco a riconoscerlo nella risposta."))
    }
}

// MARK: - Consegne di lettura

private struct VerificaLettura {
    private var comuni: ControlliComuni
    private let limiti: LimitiEsecuzione

    private var riferimento: Riferimento { comuni.riferimento }
    private var attivita: AttivitaSQL { comuni.attivita }
    private var regola: RegolaAttivita { riferimento.regola }

    init(_ materiale: MaterialeCorso, _ riferimento: Riferimento, _ sql: String, _ limiti: LimitiEsecuzione) {
        comuni = ControlliComuni(materiale: materiale, riferimento: riferimento, sql: sql)
        self.limiti = limiti
    }

    private struct Prova {
        let serie: SerieDati
        let esecuzione: EsitoEsecuzione
        /// La lettura che si corregge: l'ultima.
        let risposta: EsitoIstruzione?
        let atteso: Tabella
        let confronto: ConfrontoLettura?

        var lettura: Tabella? { risposta?.tabella }
        var traccia: TracciaIstruzione { risposta?.traccia ?? TracciaIstruzione() }
        var righeGiuste: Bool { esecuzione.errore == nil && confronto?.differenza == .nessuna }
    }

    mutating func esegui() throws -> EsitoVerifica {
        let base = try prova(.iniziale, limiti)
        let variante = try prova(.variante, ControlliComuni.limiti(limiti, dopo: base.esecuzione.errore))
        let prove = [base, variante]
        comuni.risposta = base.risposta.map { AnalisiSQL($0.testo).istruzioni }
            ?? AnalisiSQL(comuni.sql).istruzioni.last { $0.verbo == .select }.map { [$0] } ?? []
        var riscontri: [Riscontro] = []
        var note: [String] = []

        // Esecuzione e presenza di un risultato.
        let interrotta = prove.first { $0.esecuzione.errore != nil }
        if let interrotta, let errore = interrotta.esecuzione.errore {
            riscontri.append(Riscontro(.esecuzione, .nonSoddisfatto,
                                       comuni.spiega(errore, interrotta.serie)))
        } else if base.lettura == nil {
            riscontri.append(Riscontro(.esecuzione, .nonSoddisfatto,
                                       "La risposta non mostra alcun risultato. Serve una SELECT."))
        }
        let modificaTentata = interrotta?.esecuzione.errore?.blocco.map { blocco -> Bool in
            if case .soloLettura = blocco { return true }
            return false
        } ?? false

        // Una transazione aperta non cambia una lettura, ma va segnalata.
        if base.esecuzione.transazioneAperta {
            note.append("La risposta lascia aperta una transazione. Chiudila con COMMIT o ROLLBACK.")
        }
        if base.esecuzione.letture.count > 1 {
            var nota = "La risposta contiene più letture: ho corretto l’ultima."
            // Chi aggiunge un controllo dopo la risposta giusta deve sapere che basta spostarla.
            if !base.righeGiuste, let i = base.esecuzione.letture.dropLast().firstIndex(where: { lettura in
                lettura.tabella.map { ConfrontoLettura($0, base.atteso, decimali: nil).differenza == .nessuna } ?? false
            }) {
                nota += " Quella che risponde alla consegna sembra la numero \(i + 1): scrivila per ultima."
            }
            note.append(nota)
        }
        note += base.risposta?.consigli ?? []

        // Colonne e nomi.
        var colonneGiuste = false, nomiGiusti = false
        if let lettura = base.lettura {
            if case .numeroColonne? = base.confronto?.differenza {
                riscontri.append(Riscontro(.colonne, .nonSoddisfatto,
                                           ConfrontoLettura.descrivi(base.confronto!.differenza)))
            } else {
                colonneGiuste = true
                let sbagliati = regola.alias.filter { nome in
                    guard let i = base.atteso.colonne.firstIndex(of: nome) else { return false }
                    return !uguali(lettura.colonne[i], nome)
                }
                nomiGiusti = sbagliati.isEmpty
                if !sbagliati.isEmpty {
                    riscontri.append(Riscontro(.nomi, .nonSoddisfatto, sbagliati.map { nome in
                        let i = base.atteso.colonne.firstIndex(of: nome)! + 1
                        return "La colonna \(i) deve chiamarsi \(nome)."
                    }.joined(separator: " ")))
                } else if !regola.alias.isEmpty {
                    riscontri.append(Riscontro(.nomi, .soddisfatto,
                                               "I nomi richiesti ci sono: \(regola.alias.joined(separator: ", "))."))
                }
                for nome in regola.nomiConsigliati {
                    guard let i = base.atteso.colonne.firstIndex(of: nome),
                          !uguali(lettura.colonne[i], nome) else { continue }
                    note.append("Con AS \(nome) la colonna \(i + 1) avrebbe un nome più leggibile.")
                }
            }
        }

        // Risultato sulle due serie.
        for prova in prove {
            let aspetto: Aspetto = prova.serie == .iniziale ? .righeIniziali : .righeVariante
            guard let confronto = prova.confronto, prova.esecuzione.errore == nil else { continue }
            if case .numeroColonne = confronto.differenza { continue }
            let giusto = confronto.differenza == .nessuna
            var testo = ConfrontoLettura.descrivi(confronto.differenza) + (colonnaScambiata(prova) ?? "")
            if giusto {
                testo = "\(ControlliComuni.righe(prova.lettura?.righeTotali ?? 0)), come richiesto."
            } else if prova.serie == .variante, base.righeGiuste {
                testo += " Sui dati iniziali era giusto: con altri dati non lo è più."
            }
            riscontri.append(Riscontro(aspetto, giusto ? .soddisfatto : .nonSoddisfatto, testo))
        }

        let entrambe = base.righeGiuste && variante.righeGiuste
        let controllo = entrambe ? try copiaDiControllo(note: base.atteso.righe + variante.atteso.righe) : nil

        let ordinamento = ordinamento(base, variante, controllo)
        if let ordinamento { riscontri.append(ordinamento) }
        // Il riscontro spiega già che un testo fra apici non ordina nulla.
        if let testo = comuni.risposta.last?.testoFissoInOrdine, ordinamento?.stato == .nonSoddisfatto { note.removeAll { $0.hasPrefix(testo) } }
        // Senza un risultato la tecnica non si giudica: la risposta può averla scritta più avanti.
        let tecnica = base.lettura == nil ? nil : comuni.tecnica
        if let tecnica { riscontri.append(tecnica) }
        let arrotondamento = arrotondamento(base, variante)
        if let arrotondamento { riscontri.append(arrotondamento) }
        let data = comuni.dataDellaConsegna
        if let data { riscontri.append(data) }

        // Generalità: valori scritti a mano, poi la copia di controllo.
        let usate = base.traccia.tabelleLette.union(variante.traccia.tabelleLette), confermata = controllo?.stesseRighe == true
        var generalita: Riscontro?
        if base.lettura != nil { generalita = comuni.generalita(tabelleUsate: usate, confermata: confermata) }
        if confermata, let nota = comuni.notaIdentificativi { note.append(nota) }
        if generalita == nil, let controllo, !controllo.stesseRighe, ordinamento?.stato != .nonSoddisfatto {
            generalita = comuni.soloSuiDatiDelCorso(controllo.differenza)
        }
        if let generalita { riscontri.append(generalita) }

        let (tabelle, legami) = comuni.tabelleELegami(
            usate: usate, colonne: base.traccia.colonneLette.union(variante.traccia.colonneLette),
            risultatoGiusto: entrambe && (controllo?.stesseRighe ?? false), errore: base.esecuzione.errore != nil)
        if attivita.genere != .esercizio, base.esecuzione.errore == nil {
            riscontri.append(tabelle)
            if let legami { riscontri.append(legami) }
        }

        // Punti.
        func completo(_ prova: Prova) -> StatoCriterio {
            let sequenza = attivita.criterio != .sequenza || prova.confronto?.stessaSequenza == true
            return prova.righeGiuste && colonneGiuste && nomiGiusti && sequenza ? .soddisfatto : .nonSoddisfatto
        }
        let condizioni = condizioni(base, variante, generalita)
        // Senza una lettura di tabelle vere non c'è una tecnica da valutare.
        let vociTecnica = base.lettura == nil
            ? (base.esecuzione.errore == nil ? riscontri.filter { $0.aspetto == .esecuzione }
                : [Riscontro(.tecnica, .nonSoddisfatto, ControlliComuni.interrotta)])
            : usate.isEmpty ? [generalita].compactMap { $0 }
            : [ordinamento, tecnica, arrotondamento, data, calcoli(base, variante)].compactMap { $0 }
        let punti = ElementiPunteggio(
            tabelleELegami: peggiore([tabelle.stato] + (legami.map { [$0.stato] } ?? [])),
            condizioni: condizioni.stato,
            tecnica: peggiore(vociTecnica.map(\.stato)),
            risultatoIniziale: completo(base),
            risultatoVariante: completo(variante),
            motivi: [
                CriterioPunto.tabelleELegami.rawValue: motivo([tabelle, legami]),
                CriterioPunto.condizioni.rawValue: condizioni.spiegazione,
                CriterioPunto.tecnica.rawValue: motivo(vociTecnica),
                CriterioPunto.risultatoIniziale.rawValue: motivoRisultato(base, completo(base), riscontri),
                CriterioPunto.risultatoVariante.rawValue: motivoRisultato(variante, completo(variante), riscontri),
            ])

        return EsitoVerifica(
            attivita: attivita.id, giudizio: giudizio(riscontri), riscontri: riscontri,
            serie: prove.map { prova in
                EsitoSerie(serie: prova.serie, lettura: prova.lettura.map(ridotta), controllo: nil,
                           errore: prova.esecuzione.errore, corrisponde: completo(prova) == .soddisfatto)
            },
            note: note, modificaEstranea: modificaTentata, annullamentoEffettivo: nil, punti: punti)
    }

    private func prova(_ serie: SerieDati, _ limiti: LimitiEsecuzione) throws -> Prova {
        let sessione = try comuni.materiale.archivi.nuovaSessione(
            database: attivita.database, serie: serie, politica: attivita.politica, limiti: limiti)
        let esecuzione = sessione.esegui(comuni.sql)
        guard let atteso = comuni.materiale.chiavi.atteso(attivita.id, serie: serie)?.letture.last else {
            throw ErroreMotore(messaggio: "Manca l’esito atteso di \(attivita.id).")
        }
        let risposta = esecuzione.letture.last
        return Prova(serie: serie, esecuzione: esecuzione, risposta: risposta, atteso: atteso,
                     confronto: risposta?.tabella.map {
                         ConfrontoLettura($0, atteso, decimali: regola.decimali, arrotondata: arrotondaMale(risposta))
                     })
    }

    /// Con «nome» al posto di «id» i valori mostrati sono giusti: è sbagliata la colonna.
    private func colonnaScambiata(_ prova: Prova) -> String? {
        guard case .valori(_, _, let colonne)? = prova.confronto?.differenza, colonne.count == 1, let colonna = colonne.first,
              let i = prova.lettura?.colonne.firstIndex(of: colonna),
              i < prova.atteso.colonne.count, !uguali(prova.atteso.colonne[i], colonna) else { return nil }
        let campi = Set(riferimento.scenario.tabelle.flatMap(\.campi))
        guard campi.contains(colonna.lowercased()), campi.contains(prova.atteso.colonne[i].lowercased()) else { return nil }
        return " Al suo posto la consegna chiede \(prova.atteso.colonne[i])."
    }

    /// Vero se la risposta usa ROUND, ma con cifre diverse da quelle della consegna.
    private func arrotondaMale(_ risposta: EsitoIstruzione?) -> Bool {
        guard let risposta, risposta.traccia.funzioni.contains("round") else { return false }
        guard let decimali = regola.decimali else { return true }
        return !AnalisiSQL(risposta.testo).istruzioni.contains { $0.arrotonda(a: decimali) }
    }

    private struct EsitoControllo {
        let stesseRighe: Bool
        let stessaSequenza: Bool
        /// Che cosa cambia rispetto alla soluzione.
        let differenza: DifferenzaDiControllo
    }

    /// - Parameter note: le righe giuste sui dati che chi studia può vedere.
    private func copiaDiControllo(note: [[ValoreSQL]]) throws -> EsitoControllo? {
        // Nella copia per le letture rowid non coincide con id, come invece succede negli archivi del corso.
        let conRowid = comuni.risposta.contains(where: \.usaRowid)
        let sessione = try comuni.materiale.archivi.sessioneDiControllo(
            database: attivita.database, per: conRowid ? .modifiche : .letture, politica: attivita.politica, limiti: limiti)
        guard let atteso = conRowid ? sessione.esegui(riferimento.soluzione.sql).letture.last?.tabella : riferimento.letturaDiControllo
        else { return nil }
        let esecuzione = sessione.esegui(comuni.sql)
        guard esecuzione.errore == nil, let lettura = esecuzione.letture.last?.tabella else {
            let motivo = esecuzione.errore.map { comuni.spiega($0, .iniziale) } ?? ""
            return EsitoControllo(stesseRighe: false, stessaSequenza: false,
                                  differenza: DifferenzaDiControllo("la risposta si interrompe. " + motivo))
        }
        var differenza = DifferenzaDiControllo("il risultato ", Confronto.esempio("mostra", lettura.righe, atteso.righe, note: note),
                                               colonne: atteso.colonne)
        differenza.arrotondata = ConfrontoLettura(lettura, atteso, decimali: regola.decimali, arrotondata: arrotondaMale(esecuzione.letture.last))
            .differenza == .arrotondamentoInPiu
        return EsitoControllo(
            stesseRighe: Confronto.stesseRighe(lettura.righe, atteso.righe),
            stessaSequenza: Confronto.stessaSequenza(lettura.righe, atteso.righe), differenza: differenza)
    }

    private func ordinamento(_ base: Prova, _ variante: Prova, _ controllo: EsitoControllo?) -> Riscontro? {
        guard attivita.criterio == .sequenza, base.lettura != nil else { return nil }
        func no(_ testo: String) -> Riscontro { Riscontro(.ordinamento, .nonSoddisfatto, testo) }
        let termini = comuni.risposta.last?.terminiOrdinamento ?? 0, richiesti = riferimento.terminiOrdinamento
        if termini < richiesti, let testo = comuni.risposta.last?.testoFissoInOrdine {
            return no("In ORDER BY hai scritto \(testo) fra apici: è un testo fisso, uguale per tutte le "
                      + "righe, e non ordina nulla. Togli gli apici.")
        }
        if termini == 0 {
            return no("Manca ORDER BY nella query principale. Senza, l’ordine delle righe è solo un caso.")
        }
        // Prima si guarda la sequenza: se è sbagliata, un criterio in più da solo non la corregge.
        let criteri = "La consegna indica \(richiesti) criteri di ordinamento, la risposta ne ha \(termini)."
        let nota = termini < richiesti ? " " + criteri : ""
        if base.righeGiuste, base.confronto?.stessaSequenza == false {
            return no((variante.righeGiuste ? "Le" : "Sui dati iniziali le") + " righe sono giuste, ma non nell’ordine richiesto." + nota)
        }
        if variante.righeGiuste, variante.confronto?.stessaSequenza == false {
            return no("Sulla seconda serie di dati le righe non sono nell’ordine richiesto." + nota)
        }
        let righeGiuste = base.righeGiuste && variante.righeGiuste
        if termini < richiesti {
            // Manca lo spareggio solo se il primo criterio c'è.
            let principale = comuni.risposta.last?.primoCriterio == AnalisiSQL(riferimento.soluzione.sql).istruzioni.last?.primoCriterio
            return no(righeGiuste && principale
                      ? "Manca un criterio: a parità di valore la consegna indica come ordinare le righe." : criteri)
        }
        if let controllo, controllo.stesseRighe, !controllo.stessaSequenza {
            return no("Sulle due serie di dati l’ordine torna. Con altre righe di prova, però, no: rileggi i criteri "
                      + "della consegna, la direzione di ciascuno e che cosa vale a parità di valore.")
        }
        guard righeGiuste else {
            let colonne = [base, variante].contains { prova in
                switch prova.confronto?.differenza {
                case .ordineColonne, .numeroColonne: return true
                default: return false
                }
            }
            return Riscontro(.ordinamento, .daRivedere, colonne
                             ? "L’ORDER BY c’è. La sequenza si controlla quando le colonne sono quelle della consegna."
                             : "L’ORDER BY c’è, ma il risultato non è quello richiesto: la sequenza non si può controllare.")
        }
        // Con LIMIT un criterio sbagliato non cambia la sequenza, ma le righe che restano.
        if let controllo, !controllo.stesseRighe, comuni.righeSenzaCorrispondenza(controllo.differenza) == nil,
           comuni.risposta.last?.scegliePerOrdine == true {
            return Riscontro(.ordinamento, .daRivedere,
                             "Sulle due serie di dati l’ordine torna. Controlla il criterio usato a parità di valore.")
        }
        let confermato = richiesti > 1 && controllo?.stessaSequenza == true
        return Riscontro(.ordinamento, .soddisfatto,
                         "L’ordine è quello richiesto" + (confermato ? ", anche a parità di valore." : "."))
    }

    private func arrotondamento(_ base: Prova, _ variante: Prova) -> Riscontro? {
        guard let decimali = regola.decimali, base.lettura != nil else { return nil }
        let cifre = decimali == 1 ? "un decimale" : "\(decimali) decimali"
        if [base, variante].contains(where: { $0.confronto?.differenza == .arrotondamento }) {
            return Riscontro(.arrotondamento, .nonSoddisfatto, "La consegna chiede di arrotondare a \(cifre).")
        }
        if base.traccia.funzioni.contains("round") {
            return Riscontro(.arrotondamento, .soddisfatto, "La risposta usa ROUND.")
        }
        guard base.righeGiuste, variante.righeGiuste else {
            return Riscontro(.arrotondamento, .daRivedere,
                             "Controlla l’arrotondamento a \(cifre): non trovo la funzione ROUND.")
        }
        return Riscontro(.arrotondamento, .daRivedere,
                         "I valori coincidono, ma non trovo ROUND. Verifica che l’arrotondamento a \(cifre) "
                         + "valga anche con altri dati.")
    }

    /// Le righe scelte sono quelle giuste? Nell'esame bastano le colonne che le identificano.
    private func condizioni(_ base: Prova, _ variante: Prova, _ generalita: Riscontro?) -> Riscontro {
        func giuste(_ prova: Prova) -> Bool {
            guard prova.esecuzione.errore == nil, let lettura = prova.lettura else { return false }
            if attivita.genere == .compito, !regola.colonneChiave.isEmpty {
                return ConfrontoLettura.stesseColonne(regola.colonneChiave, lettura, prova.atteso,
                                                      decimali: regola.decimali)
            }
            return ConfrontoLettura.stesseInformazioni(lettura, prova.atteso, decimali: regola.decimali)
        }
        func sbagliate(_ prova: Prova) -> String { comuni.righeSbagliate(prova.confronto?.differenza, prova.serie) }
        if let generalita, generalita.stato == .nonSoddisfatto { return generalita }
        if base.esecuzione.errore != nil { return Riscontro(.righeIniziali, .nonSoddisfatto, ControlliComuni.interrotta) }
        guard giuste(base) else { return Riscontro(.righeIniziali, .nonSoddisfatto, sbagliate(base)) }
        guard giuste(variante) else { return Riscontro(.righeVariante, .nonSoddisfatto, sbagliate(variante)) }
        if let generalita { return generalita }
        return Riscontro(.righeVariante, .soddisfatto, "Le righe scelte sono quelle richieste su entrambe le serie.")
    }

    /// Nei compiti d'esame con valori calcolati, il calcolo fa parte della tecnica. Le righe in più o in
    /// meno tolgono già altri punti.
    private func calcoli(_ base: Prova, _ variante: Prova) -> Riscontro? {
        guard attivita.genere == .compito, attivita.id != "F1", attivita.id != "F5" else { return nil }
        var incerti = false
        for prova in [base, variante] {
            func giusti(_ lettura: Tabella) -> Bool? {
                ConfrontoLettura.stesseInformazioni(lettura, prova.atteso, decimali: regola.decimali) ? true
                    : ConfrontoLettura.stessiValori(chiave: regola.colonneChiave, lettura, prova.atteso, decimali: regola.decimali)
            }
            // Se anche la chiave è un conteggio, contare altre righe cambia tutto: il calcolo può essere giusto lo stesso.
            if let lettura = prova.lettura, prova.esecuzione.errore == nil, giusti(lettura) == nil, comuni.risposta.contains(where: \.raggruppa),
               !Set(regola.colonneChiave).isDisjoint(with: regola.alias) {
                incerti = true
                continue
            }
            guard let lettura = prova.lettura, prova.esecuzione.errore == nil, giusti(lettura) == true else {
                let dove = prova.serie == .iniziale ? "sui dati iniziali" : "sulla seconda serie di dati"
                return Riscontro(.tecnica, .nonSoddisfatto, "I valori calcolati non sono quelli richiesti \(dove).")
            }
        }
        if incerti {
            return Riscontro(.tecnica, .daRivedere, "Le righe contate sono altre, quindi il calcolo non si può controllare: "
                             + "confrontalo con quello della soluzione.")
        }
        return Riscontro(.tecnica, .soddisfatto, "I valori calcolati sono quelli richiesti.")
    }

    private func motivo(_ voci: [Riscontro?]) -> String {
        let presenti = voci.compactMap { $0 }
        let stato = peggiore(presenti.map(\.stato))
        let scelte = presenti.filter { $0.stato == stato }
        return scelte.isEmpty ? "Nessuna tecnica particolare richiesta."
            : scelte.map(\.spiegazione).senzaRipetizioni.joined(separator: " ")
    }

    private func motivoRisultato(_ prova: Prova, _ stato: StatoCriterio, _ riscontri: [Riscontro]) -> String {
        if stato == .soddisfatto { return "Il risultato è completo: colonne, nomi e righe." }
        if prova.esecuzione.errore != nil { return ControlliComuni.interrotta }
        guard let confronto = prova.confronto else { return "La risposta non mostra alcun risultato." }
        if confronto.differenza != .nessuna {
            return ConfrontoLettura.descrivi(confronto.differenza)
        }
        if attivita.criterio == .sequenza, !confronto.stessaSequenza {
            return "Le righe sono giuste, ma non nell’ordine richiesto."
        }
        return riscontri.first { $0.aspetto == .nomi }?.spiegazione ?? "Il risultato non è completo."
    }
}

/// Le tabelle salvate con una correzione servono a rileggerla: bastano le prime righe.
func ridotta(_ tabella: Tabella) -> Tabella {
    Tabella(colonne: tabella.colonne, righe: Array(tabella.righe.prefix(200)), righeTotali: tabella.righeTotali)
}

func giudizio(_ riscontri: [Riscontro]) -> EsitoVerifica.Giudizio {
    switch peggiore(riscontri.map(\.stato)) {
    case .soddisfatto: return .corretta
    case .daRivedere: return .daRivedere
    case .nonSoddisfatto: return .nonCorretta
    }
}

// MARK: - Consegne che modificano dati o struttura

private struct VerificaStato {
    private var comuni: ControlliComuni
    private let limiti: LimitiEsecuzione

    private var riferimento: Riferimento { comuni.riferimento }
    private var attivita: AttivitaSQL { comuni.attivita }
    private var regola: RegolaAttivita { riferimento.regola }

    init(_ materiale: MaterialeCorso, _ riferimento: Riferimento, _ sql: String, _ limiti: LimitiEsecuzione) {
        comuni = ControlliComuni(materiale: materiale, riferimento: riferimento, sql: sql)
        self.limiti = limiti
    }

    /// Tutto ciò che si osserva eseguendo la risposta su una serie di dati.
    private struct Prova {
        let serie: SerieDati
        let atteso: EsitoAtteso
        let osservata: EsecuzioneOsservata
        var esecuzione: EsitoEsecuzione { osservata.esecuzione }
        var dopo: Istantanea? { osservata.dopo }
        var variazioni: [String: Variazione] { osservata.variazioni }
        var interne: [[String: Variazione]] { osservata.interne }
        var controllo: Tabella?
        var tracciaVista: [TracciaIstruzione] = []
        /// Una vista si può creare anche quando la sua query non funziona: l'errore arriva leggendola.
        var erroreVista: ErroreSQL?
        var spiegazioneVista = ""
        var problemiStruttura: [String] = []
        var problemiIndici: [String] = []
        var problemiVincoli: [String] = []
        var vincoliProvati = false
        /// Le tabelle create hanno le chiavi esterne richieste.
        var riferimentiGiusti = false
        /// Nomi delle colonne di una vista, che la consegna stabilisce.
        var problemiNomi: [String] = []
        var estranei: [String] = []
        var modificheGiuste = false
        var interneGiuste = true
        var riscontroGiusto = false
        /// La lettura chiesta durante la transazione, o quella che più le somiglia.
        var lettura: EsitoIstruzione?
        var letturaGiusta = true
        /// Una lettura fatta al momento giusto mostra il valore temporaneo, anche se con altre righe o colonne.
        var letturaUtile = false
        var motivoLettura = ""

        var completa: Bool {
            esecuzione.errore == nil && !esecuzione.transazioneAperta && modificheGiuste && interneGiuste
                && riscontroGiusto && letturaGiusta && estranei.isEmpty && problemiStruttura.isEmpty
                && problemiIndici.isEmpty && problemiVincoli.isEmpty
        }
    }

    mutating func esegui() throws -> EsitoVerifica {
        let base = try prova(.iniziale, limiti)
        let variante = try prova(.variante, ControlliComuni.limiti(limiti, dopo: base.esecuzione.errore ?? base.erroreVista))
        let prove = [base, variante]
        // Contano le modifiche alle tabelle dello scenario e gli oggetti creati. Le righe di prova
        // inserite in una tabella nuova e poi tolte sono un controllo di chi studia.
        let scenario = Set(riferimento.scenario.tabelle.map { $0.nome.lowercased() })
        let decisive = base.esecuzione.istruzioni.filter { istruzione in
            istruzione.verbo == .create
                || istruzione.verbo.modificaDati && !istruzione.traccia.tabelleScritte.isDisjoint(with: scenario)
        }
        comuni.risposta = (decisive.isEmpty ? base.esecuzione.istruzioni : decisive).flatMap { AnalisiSQL($0.testo).istruzioni }
        // Dopo un errore il resto non viene eseguito: ciò che sembra mancare può essere scritto più avanti.
        // Basta una serie arrivata in fondo per sapere che cosa contiene la risposta.
        let interrotta = prove.allSatisfy { $0.esecuzione.errore != nil }
        func giudicabile(_ voce: Riscontro?) -> Riscontro? {
            interrotta && voce?.stato == .nonSoddisfatto ? nil : voce
        }
        var riscontri: [Riscontro] = []
        var note: [String] = []

        if let fermata = prove.first(where: { $0.esecuzione.errore != nil }), let errore = fermata.esecuzione.errore {
            riscontri.append(Riscontro(.esecuzione, .nonSoddisfatto, comuni.spiega(errore, fermata.serie)))
        }

        // Effetti estranei: azzerano il compito, quindi vengono prima di tutto il resto. Basta la prima
        // serie che ne ha: sull'altra sono gli stessi, con altri numeri.
        var estranei = base.estranei
        if estranei.isEmpty, let primo = variante.estranei.first {
            estranei = ["Sulla seconda serie di dati " + primo.conInizialeMinuscola] + variante.estranei.dropFirst()
        }
        riscontri.append(estranei.isEmpty
            ? Riscontro(.effettiEstranei, .soddisfatto, "Il resto dell’archivio è rimasto intatto.")
            : Riscontro(.effettiEstranei, .nonSoddisfatto, estranei.joined(separator: " ")))

        let transazione = transazione(prove)
        if let voce = giudicabile(transazione) { riscontri.append(voce) }

        // Oggetti creati.
        let struttura = riscontroStruttura(prove)
        if let struttura { riscontri.append(struttura) }
        let indici = riscontroIndici(prove)
        if let indici { riscontri.append(indici) }
        let vincoli = riscontroVincoli(prove)
        if let vincoli { riscontri.append(vincoli) }

        let nomi = primaVoce(prove, \.problemiNomi)
        if !nomi.isEmpty { riscontri.append(Riscontro(.nomi, .nonSoddisfatto, nomi.joined(separator: " "))) }

        // Lettura chiesta durante la transazione.
        let lettura = riscontroLettura(prove)
        if let voce = giudicabile(lettura) { riscontri.append(voce) }

        for prova in prove where prova.esecuzione.errore == nil {
            riscontri.append(riscontroModifiche(prova))
        }
        if let voce = riscontroFinale(prove, riscontri) { riscontri.append(voce) }

        let data = comuni.dataDellaConsegna
        if let data { riscontri.append(data) }
        // Senza una modifica non c'è una scelta da giudicare: «WHERE libro_id = 2» in EXPLAIN è una prova.
        var differenza: DifferenzaDiControllo?, confermata = false
        if base.completa, variante.completa, let soluzione = riferimento.modificheDiControllo {
            let prova = try ProvaDiControllo(comuni.sql, comuni.materiale, attivita,
                                             viste: Array(soluzione.viste.keys), limiti: limiti)
            differenza = prova.differenza(da: soluzione, comuni, note: prove.flatMap { $0.atteso.riscontro?.righe ?? [] })
            confermata = differenza == nil
        }
        var generalita = decisive.isEmpty ? nil : comuni.generalita(tabelleUsate: scenario, confermata: confermata)
        if generalita == nil { generalita = differenza.map(comuni.soloSuiDatiDelCorso) }
        if confermata, !decisive.isEmpty, let nota = comuni.notaIdentificativi { note.append(nota) }
        if let generalita { riscontri.append(generalita) }

        if riferimento.soluzione.controllo?.uppercased().hasPrefix("EXPLAIN") == true,
           !base.esecuzione.istruzioni.contains(where: { $0.verbo == .explain }) {
            note.append("Per leggere il piano esegui EXPLAIN QUERY PLAN seguito dalla SELECT che vuoi osservare.")
        }
        note += decisive.flatMap(\.consigli).senzaRipetizioni
        if let nota = senzaDimostrazione(base) { note.append(nota) }

        // Tabelle e legami, con ciò che il motore ha letto o scritto.
        let tracce = prove.flatMap { prova in
            prova.esecuzione.istruzioni.filter { $0.verbo.modificaDati || $0.verbo == .create }.map(\.traccia)
                + prova.tracciaVista + [prova.lettura?.traccia].compactMap { $0 }
        }
        // Per controllare le chiavi esterne SQLite legge altre tabelle da solo: contano quelle scritte
        // nella risposta.
        let nominate = Set(AnalisiSQL(comuni.sql).istruzioni.flatMap(\.elementi)
            .filter(\.eNome).map { $0.nomePulito.lowercased() })
        var usate = tracce.reduce(into: Set<String>()) { $0.formUnion($1.tabelleLette); $0.formUnion($1.tabelleScritte) }
            .intersection(nominate)
        var colonne = tracce.reduce(into: Set<ColonnaLetta>()) { $0.formUnion($1.colonneLette) }
            .filter { nominate.contains($0.tabella) }
        // Una vista che manca, o che non si può leggere, non mostra che cosa consulta: vale ciò che è scritto.
        if riferimento.oggettiNuovi.values.contains(where: { $0.tipo == "view" }),
           prove.allSatisfy({ $0.tracciaVista.isEmpty || $0.erroreVista != nil }) {
            usate.formUnion(nominate.intersection(scenario))
            colonne.formUnion(riferimento.colonneDiLegame)
        }
        // Una chiave esterna usa la tabella a cui si riferisce, anche se nessuno la legge.
        for prova in prove {
            for nome in riferimento.strutture.keys {
                usate.formUnion(prova.dopo?.schema[nome.lowercased()].map { _ in [nome.lowercased()] } ?? [])
            }
        }
        let (tabelle, legami) = comuni.tabelleELegami(
            usate: usate, colonne: colonne, risultatoGiusto: base.completa && variante.completa, errore: interrotta)
        let riferimentiEsterni = riscontroRiferimenti(prove, errore: interrotta)
        if attivita.genere != .esercizio, !interrotta {
            riscontri.append(tabelle)
            if let voce = legami ?? riferimentiEsterni { riscontri.append(voce) }
        }

        let condizioni = condizioni(prove, vincoli, generalita)
        let ignota = Riscontro(.tecnica, .nonSoddisfatto, ControlliComuni.interrotta)
        // Una colonna in più costa il risultato, non la tecnica: il valore è stato letto prima di annullare.
        let letta = lettura?.stato == .nonSoddisfatto && prove.allSatisfy { $0.letturaGiusta || $0.letturaUtile }
            ? Riscontro(.letturaInterna, .soddisfatto, "La lettura durante la transazione mostra il valore temporaneo.") : lettura
        let voceTecnica: [Riscontro?] = regola.transazione != nil
            ? [transazione, letta, data].map { $0 != nil && giudicabile($0) == nil ? ignota : $0 }
            : (riferimento.indici.isEmpty ? [struttura, data] : [indici, data])
        let effettivo = regola.transazione == .annullamento
            ? prove.allSatisfy { Self.annulla($0.esecuzione) } : nil

        let punti = ElementiPunteggio(
            tabelleELegami: peggiore([tabelle, legami, riferimentiEsterni].compactMap { $0?.stato }),
            condizioni: condizioni.stato,
            tecnica: base.esecuzione.istruzioni.isEmpty ? .nonSoddisfatto
                : peggiore(voceTecnica.compactMap { $0?.stato }),
            risultatoIniziale: base.completa ? .soddisfatto : .nonSoddisfatto,
            risultatoVariante: variante.completa ? .soddisfatto : .nonSoddisfatto,
            motivi: [
                CriterioPunto.tabelleELegami.rawValue: motivo([tabelle, legami, riferimentiEsterni]),
                CriterioPunto.condizioni.rawValue: condizioni.spiegazione,
                CriterioPunto.tecnica.rawValue: motivo(voceTecnica),
                CriterioPunto.risultatoIniziale.rawValue: motivoRisultato(base),
                CriterioPunto.risultatoVariante.rawValue: motivoRisultato(variante),
            ])

        return EsitoVerifica(
            attivita: attivita.id, giudizio: giudizio(riscontri), riscontri: riscontri,
            serie: prove.map { prova in
                EsitoSerie(serie: prova.serie, lettura: prova.lettura?.tabella.map(ridotta),
                           controllo: prova.controllo.map(ridotta), errore: prova.esecuzione.errore,
                           corrisponde: prova.completa)
            },
            note: note, modificaEstranea: !estranei.isEmpty, annullamentoEffettivo: effettivo, punti: punti)
    }

    // MARK: Raccolta delle prove

    private func prova(_ serie: SerieDati, _ limiti: LimitiEsecuzione) throws -> Prova {
        guard let atteso = comuni.materiale.chiavi.atteso(attivita.id, serie: serie) else {
            throw ErroreMotore(messaggio: "Manca l’esito atteso di \(attivita.id).")
        }
        let sessione = try comuni.materiale.archivi.nuovaSessione(
            database: attivita.database, serie: serie, politica: attivita.politica, limiti: limiti)
        let osservata = try EsecuzioneOsservata(comuni.sql, su: sessione)
        var prova = Prova(serie: serie, atteso: atteso, osservata: osservata)
        prova.estranei = osservata.enormi.sorted().map { "La tabella \($0) contiene migliaia di righe non richieste." }
        guard let dopo = osservata.dopo else { return prova }

        prova.estranei += estranei(prova, dopo, sessione)
        prova.modificheGiuste = EsecuzioneOsservata.uguali(prova.variazioni, atteso.variazioni)
        if regola.transazione != nil {
            let attese = riferimento.modificheInterne[serie] ?? [:]
            prova.interneGiuste = prova.interne.contains { EsecuzioneOsservata.uguali($0, attese) }
        }
        lettura(&prova)
        try oggetti(&prova, sessione, dopo)
        try controlloFinale(&prova, sessione)
        if prova.esecuzione.errore == nil, !sessione.transazioneAperta { try vincoli(&prova, sessione) }
        return prova
    }

    /// Modifiche che la consegna non chiede, nello stato finale e dentro la transazione.
    private func estranei(_ prova: Prova, _ dopo: Istantanea, _ sessione: SessioneSQL) -> [String] {
        var elenco: [String] = []
        let prima = prova.osservata.prima
        let nuovi = dopo.schema.filter { prima.schema[$0.key] == nil }
        let attesi = Set(riferimento.oggettiNuovi.keys)
        for (nome, oggetto) in nuovi.sorted(by: { $0.key < $1.key })
        where !attesi.contains(nome) && !realizzaUnVincolo(oggetto, dopo, sessione) {
            let tipo = ["table": "la tabella", "view": "la vista", "index": "l’indice", "trigger": "il trigger"]
            elenco.append("La consegna non chiede di creare \(tipo[oggetto.tipo] ?? "l’oggetto") \(oggetto.nome).")
        }
        for (nome, oggetto) in prima.schema.sorted(by: { $0.key < $1.key }) {
            guard let attuale = dopo.schema[nome] else {
                elenco.append("È scomparso \(oggetto.nome), che doveva restare.")
                continue
            }
            if attuale.sql != oggetto.sql {
                elenco.append("È cambiata la struttura di \(oggetto.nome), che doveva restare com’era.")
            }
        }
        // Una modifica richiesta ma non annullata non è estranea: manca il ROLLBACK, e lo dice il
        // controllo sulla transazione.
        let interne = riferimento.modificheInterne[prova.serie] ?? [:]
        elenco += righeEstranee(prova.variazioni, prova,
                                attese: regola.transazione == .annullamento ? interne : prova.atteso.variazioni)
        if elenco.isEmpty, regola.transazione != nil {
            for interna in prova.interne {
                let trovate = righeEstranee(interna, prova, attese: interne)
                guard let prima = trovate.first else { continue }
                return ["Dentro la transazione " + prima.conInizialeMinuscola] + trovate.dropFirst()
            }
        }
        return elenco
    }

    /// Un indice UNIQUE su una tabella appena creata equivale al vincolo UNIQUE chiesto dalla consegna.
    private func realizzaUnVincolo(_ oggetto: OggettoSchema, _ dopo: Istantanea, _ sessione: SessioneSQL) -> Bool {
        guard oggetto.tipo == "index",
              let struttura = riferimento.strutture.first(where: { uguali($0.key, oggetto.tabella) })?.value,
              let indice = try? StrutturaIndice(sessione, nome: oggetto.nome, schema: dopo) else { return false }
        return indice.univoco && !indice.parziale && struttura.univoche.contains(indice.colonne.sorted())
    }

    /// Le istruzioni della risposta che scrivono in una tabella.
    private func comandi(_ prova: Prova, su tabella: String) -> [AnalisiIstruzione] {
        prova.esecuzione.istruzioni
            .filter { $0.verbo.modificaDati && $0.traccia.tabelleScritte.contains(tabella) }
            .flatMap { AnalisiSQL($0.testo).istruzioni }
    }

    /// Le modifiche che la consegna chiede su una serie, anche quando poi vanno annullate.
    private func richieste(_ serie: SerieDati) -> [String: Variazione] {
        regola.transazione == nil ? comuni.materiale.chiavi.atteso(attivita.id, serie: serie)?.variazioni ?? [:]
            : riferimento.modificheInterne[serie] ?? [:]
    }

    private func righeEstranee(_ reali: [String: Variazione], _ prova: Prova,
                               attese: [String: Variazione]) -> [String] {
        var elenco: [String] = []
        for (nome, reale) in reali.sorted(by: { $0.key < $1.key }) {
            guard let tabella = prova.osservata.prima.tabelle[nome] else {
                // Tabella appena creata: la consegna la vuole vuota.
                if attese[nome] != nil, !reale.dopo.isEmpty {
                    elenco.append("La tabella \(nome) contiene \(ControlliComuni.righe(reale.dopo.count)) di prova: "
                                  + "la consegna chiede solo di crearla.")
                }
                continue
            }
            let confronto = ConfrontoModifiche(nome, tabella, fatte: reale, richieste: attese[nome],
                                               comandi: comandi(prova, su: nome))
            elenco += confronto.estranee(prevista: SerieDati.allCases.contains { richieste($0)[nome] != nil })
        }
        return elenco
    }

    /// Cerca la lettura richiesta. Altre letture, prima o dopo, sono ammesse.
    private func lettura(_ prova: inout Prova) {
        guard let richiesta = prova.atteso.letture.first else {
            prova.lettura = prova.esecuzione.letture.last
            return
        }
        let letture = prova.esecuzione.letture
        let interne = regola.transazione == nil ? letture : prova.osservata.lettureInterne
        let valoriGiusti = interne.filter { istruzione in
            istruzione.tabella.map { ConfrontoLettura($0, richiesta, decimali: nil).differenza == .nessuna } ?? false
        }
        if let trovata = valoriGiusti.first(where: {
            $0.traccia.tabelleLette.isSuperset(of: riferimento.tabelleLettura)
        }) {
            prova.lettura = trovata
            return
        }
        prova.letturaGiusta = false
        let utile = interne.last { istruzione in
            istruzione.traccia.tabelleLette.isSuperset(of: riferimento.tabelleLettura)
                && istruzione.tabella.map { ConfrontoLettura.mostra($0, richiesta, dopo: prova.atteso.riscontro?.righe ?? []) } == true
        }
        prova.letturaUtile = utile != nil
        prova.lettura = utile ?? interne.last ?? letture.last
        if prova.esecuzione.errore != nil {
            prova.motivoLettura = ControlliComuni.interrotta
        } else if letture.isEmpty {
            prova.motivoLettura = "Manca la lettura chiesta prima di annullare."
        } else if interne.isEmpty {
            prova.motivoLettura = "La lettura è fuori dalla transazione: va eseguita prima di chiuderla."
        } else if !valoriGiusti.isEmpty {
            prova.motivoLettura = "Il valore mostrato è scritto a mano: rileggilo dalla tabella."
        } else if let tabella = prova.lettura?.tabella {
            prova.motivoLettura = ConfrontoLettura.descriviInterna(tabella, richiesta, prova.serie)
        }
    }

    /// «…poi annulla e dimostra che l'assegnazione iniziale è rimasta invariata»: serve una lettura dopo ROLLBACK.
    /// Il controllo finale la fa comunque, quindi non costa punti.
    private func senzaDimostrazione(_ prova: Prova) -> String? {
        guard regola.transazione == .annullamento, attivita.consegna.contains("dimostra"), let finale = prova.atteso.riscontro,
              let annullata = prova.esecuzione.istruzioni.lastIndex(where: { $0.verbo == .rollback }) else { return nil }
        let dopo = prova.esecuzione.istruzioni[annullata...].compactMap(\.tabella)
        return dopo.contains { ConfrontoLettura.mostra($0, finale, dopo: []) } ? nil
            : "Per dimostrare che alla fine nulla è cambiato, ripeti la lettura dopo ROLLBACK. Qui l’ha fatto il controllo finale."
    }

    private func oggetti(_ prova: inout Prova, _ sessione: SessioneSQL, _ dopo: Istantanea) throws {
        prova.riferimentiGiusti = riferimento.strutture.keys.allSatisfy { dopo.schema[$0.lowercased()]?.tipo == "table" }
        for (nome, richiesto) in riferimento.oggettiNuovi.sorted(by: { $0.key < $1.key }) {
            let etichetta = ["table": "la tabella", "view": "la vista", "index": "l’indice"][richiesto.tipo] ?? "l’oggetto"
            guard let creato = dopo.schema[nome] else {
                let testo = "Non trovo \(etichetta) \(richiesto.nome)."
                if richiesto.tipo == "index" { prova.problemiIndici.append(testo) } else { prova.problemiStruttura.append(testo) }
                continue
            }
            guard creato.tipo == richiesto.tipo else {
                prova.problemiStruttura.append("\(richiesto.nome) esiste, ma non è \(etichetta) richiesta.")
                continue
            }
            switch richiesto.tipo {
            case "table":
                guard let attesa = riferimento.strutture[richiesto.nome] else { break }
                let struttura = try StrutturaTabella(sessione, tabella: creato.nome)
                prova.problemiStruttura += struttura.differenze(da: attesa).map { "In \(richiesto.nome): \($0)." }
                if !struttura.stessiRiferimenti(di: attesa) { prova.riferimentiGiusti = false }
            case "index":
                guard let atteso = riferimento.indici[richiesto.nome],
                      let reale = try StrutturaIndice(sessione, nome: creato.nome, schema: dopo) else { break }
                if reale.tabella != atteso.tabella {
                    prova.problemiIndici.append("\(richiesto.nome) deve riguardare la tabella \(atteso.tabella).")
                } else if reale.colonne != atteso.colonne {
                    prova.problemiIndici.append("\(richiesto.nome) deve contenere, in quest’ordine: "
                                                + "\(atteso.colonne.joined(separator: ", ")).")
                } else if reale.univoco {
                    prova.problemiIndici.append("\(richiesto.nome) è UNIQUE: aggiunge un vincolo che la consegna non chiede.")
                } else if reale.parziale {
                    prova.problemiIndici.append("\(richiesto.nome) ha una condizione WHERE: la consegna lo chiede su tutte le righe.")
                }
            case "view":
                // Interrogata come farebbe l'utente, la vista rivela tabelle e colonne che usa.
                let interrogazione = "SELECT * FROM \(nomeSQL(creato.nome))"
                let lettura = sessione.esegui(interrogazione)
                prova.tracciaVista = lettura.istruzioni.map(\.traccia)
                prova.erroreVista = lettura.errore
                if let errore = lettura.errore {
                    prova.problemiStruttura.append("La vista \(creato.nome) c’è, ma non si può leggere.")
                    prova.spiegazioneVista = " " + comuni.spiega(errore.nellaVista ?? errore, .iniziale,
                                                                 testo: errore.vista?.query ?? interrogazione)
                }
            default: break
            }
        }
        // Gli indici già presenti nell'archivio devono restare come nell'esito atteso.
        for (nome, colonne) in prova.atteso.indici where riferimento.oggettiNuovi[nome.lowercased()] == nil {
            if try StrutturaIndice(sessione, nome: nome, schema: dopo)?.colonne != colonne.map({ $0.lowercased() }) {
                prova.problemiIndici.append("L’indice \(nome) non è quello previsto.")
            }
        }
    }

    /// Esegue il controllo del corso sulla stessa copia, dopo la risposta.
    private func controlloFinale(_ prova: inout Prova, _ sessione: SessioneSQL) throws {
        guard let atteso = prova.atteso.riscontro, let controllo = riferimento.soluzione.controllo else {
            prova.riscontroGiusto = true
            return
        }
        guard prova.erroreVista == nil else { return }
        // Una vista può avere le righe giuste e i nomi sbagliati: si distinguono i due casi.
        for (nome, oggetto) in riferimento.oggettiNuovi where oggetto.tipo == "view" {
            guard prova.dopo?.schema[nome]?.tipo == "view",
                  let vista = try? sessione.leggiVista("SELECT * FROM main.\(nomeSQL(oggetto.nome))") else { continue }
            prova.controllo = vista
            if vista.colonne.count != atteso.colonne.count
                || !zip(vista.colonne, atteso.colonne).allSatisfy(uguali) {
                prova.problemiNomi.append("La vista \(oggetto.nome) deve avere le colonne "
                                          + "\(atteso.colonne.joined(separator: ", ")), in quest’ordine.")
            }
        }
        // Il testo di un piano cambia fra versioni di SQLite: vale il controllo stabile.
        let comando = prova.atteso.controlloStabile ?? controllo
        guard let trovato = try? sessione.leggiVista(comando) else { return }
        prova.controllo = comando == controllo ? trovato : (try? sessione.leggiVista(controllo)) ?? trovato

        let maiuscolo = comando.uppercased()
        if maiuscolo.hasPrefix("PRAGMA TABLE_INFO") || maiuscolo.hasPrefix("PRAGMA FOREIGN_KEY_LIST") {
            // Le forme equivalenti, come «integer» o un riferimento senza colonna, sono già valutate
            // confrontando la struttura.
            prova.riscontroGiusto = !trovato.righe.isEmpty && prova.problemiStruttura.isEmpty
        } else if maiuscolo.hasPrefix("PRAGMA INDEX_INFO") {
            // I nomi non distinguono le maiuscole: anche qui vale il confronto già fatto.
            prova.riscontroGiusto = !trovato.righe.isEmpty && prova.problemiIndici.isEmpty
        } else {
            let nomi = zip(trovato.colonne, atteso.colonne).allSatisfy(uguali)
            prova.riscontroGiusto = trovato.colonne.count == atteso.colonne.count && nomi
                && Confronto.stessaSequenza(trovato.righe, atteso.righe)
        }
    }

    /// Prova i vincoli, nell'ordine del corso e poi con gli inserimenti aggiunti dal programma,
    /// ogni volta su un'altra copia che si butta. Quelli aggiunti servono solo se i primi vanno bene.
    private func vincoli(_ prova: inout Prova, _ sessione: SessioneSQL) throws {
        guard !prova.atteso.proveVincoli.isEmpty else { return }
        // Gli inserimenti elencano i valori per posizione: con altre colonne darebbero esiti senza senso.
        for (nome, attesa) in riferimento.strutture {
            guard let tabella = prova.dopo?.tabelle[nome.lowercased()],
                  tabella.colonne.map({ $0.lowercased() }) == attesa.colonne.map(\.nome) else { return }
        }
        let contenuto = try sessione.contenuto()
        prova.vincoliProvati = true
        for gruppo in [prova.atteso.proveVincoli, regola.proveVincoli] where prova.problemiVincoli.isEmpty {
            let sacrificabile = try SessioneSQL(contenuto: contenuto, politica: .laboratorio)
            for caso in gruppo {
                let comando = caso.sql.trimmingCharacters(in: CharacterSet(charactersIn: "; "))
                let errore = sacrificabile.esegui(caso.sql).errore
                if let errore, caso.accettato {
                    prova.problemiVincoli.append("Un inserimento valido viene rifiutato: \(comando). "
                                                 + comuni.spiega(errore, .iniziale, testo: caso.sql))
                    // Gli inserimenti che seguono contano su questa riga: senza, darebbero esiti senza senso.
                    return
                }
                if errore == nil, !caso.accettato {
                    prova.problemiVincoli.append("Un inserimento non valido viene accettato: \(comando).")
                }
            }
        }
    }

    // MARK: Riscontri

    private static func annulla(_ esecuzione: EsitoEsecuzione) -> Bool {
        var modificheInCorso = false
        for istruzione in esecuzione.istruzioni {
            if istruzione.verbo == .begin { modificheInCorso = false }
            if istruzione.verbo.modificaDati, istruzione.transazionePrima { modificheInCorso = true }
            if istruzione.verbo == .rollback, istruzione.transazionePrima, !istruzione.transazioneDopo,
               modificheInCorso { return true }
        }
        return false
    }

    private func transazione(_ prove: [Prova]) -> Riscontro? {
        guard let richiesta = regola.transazione else {
            guard prove.contains(where: \.esecuzione.transazioneAperta) else { return nil }
            return Riscontro(.transazione, .nonSoddisfatto,
                             "La transazione è rimasta aperta: chiudila con COMMIT per confermare.")
        }
        // La forma della transazione è la stessa sulle due serie: si guarda quella arrivata più avanti.
        guard let prova = prove.max(by: { $0.esecuzione.istruzioni.count < $1.esecuzione.istruzioni.count })
        else { return nil }
        let istruzioni = prova.esecuzione.istruzioni
        func no(_ testo: String) -> Riscontro { Riscontro(.transazione, .nonSoddisfatto, testo) }

        guard istruzioni.contains(where: { $0.verbo == .begin && $0.transazioneDopo }) else {
            return no("La consegna chiede una transazione: aprila con BEGIN.")
        }
        if istruzioni.contains(where: { $0.verbo.modificaDati && !$0.transazionePrima }) {
            return no("Una modifica è fuori dalla transazione: deve stare fra BEGIN e "
                      + (richiesta == .conferma ? "COMMIT." : "ROLLBACK."))
        }
        guard istruzioni.contains(where: { $0.verbo.modificaDati }) else {
            return no("Nella transazione non c’è alcuna modifica.")
        }
        // Quante transazioni contengono modifiche, e come si chiudono.
        var chiusure: [VerboSQL] = [], modifiche = false
        for istruzione in istruzioni {
            if istruzione.verbo.modificaDati { modifiche = true }
            if istruzione.verbo == .commit || istruzione.verbo == .rollback, istruzione.transazionePrima {
                if modifiche { chiusure.append(istruzione.verbo) }
                modifiche = false
            }
        }
        if modifiche || prova.esecuzione.transazioneAperta {
            return no("La transazione è rimasta aperta: chiudila con "
                      + (richiesta == .conferma ? "COMMIT." : "ROLLBACK."))
        }
        if richiesta == .annullamento {
            guard chiusure.contains(.rollback) else {
                return no("La modifica è stata confermata, ma la consegna chiede di annullarla con ROLLBACK.")
            }
            if chiusure.contains(.commit) {
                return no("Una delle modifiche è stata confermata, ma la consegna chiede di annullare.")
            }
            return Riscontro(.transazione, .soddisfatto, "La transazione è stata aperta e annullata con ROLLBACK.")
        }
        guard chiusure.contains(.commit) else {
            return no("Le modifiche sono state annullate, ma la consegna chiede di confermarle con COMMIT.")
        }
        // Una prova annullata con ROLLBACK prima della transazione definitiva è lecita.
        guard chiusure.filter({ $0 == .commit }).count == 1 else {
            return no("Le modifiche sono divise in più transazioni: ne serve una sola.")
        }
        return Riscontro(.transazione, .soddisfatto, "Tutte le modifiche sono in una transazione confermata con COMMIT.")
    }

    private func primaVoce(_ prove: [Prova], _ elenco: KeyPath<Prova, [String]>) -> [String] {
        prove.first { !$0[keyPath: elenco].isEmpty }?[keyPath: elenco] ?? []
    }

    private func riscontroStruttura(_ prove: [Prova]) -> Riscontro? {
        let richiesti = riferimento.oggettiNuovi.values.filter { $0.tipo != "index" }
        guard !richiesti.isEmpty else { return nil }
        if let prova = prove.first(where: { !$0.problemiStruttura.isEmpty }) {
            return Riscontro(.struttura, .nonSoddisfatto, prova.problemiStruttura.joined(separator: " ") + prova.spiegazioneVista)
        }
        guard prove.allSatisfy({ $0.dopo != nil }) else { return nil }
        let nomi = richiesti.map { ($0.tipo == "view" ? "la vista " : "la tabella ") + $0.nome }
        return Riscontro(.struttura, .soddisfatto, "Hai creato \(nomi.joined(separator: " e ")).")
    }

    private func riscontroIndici(_ prove: [Prova]) -> Riscontro? {
        guard !riferimento.indici.isEmpty || prove.contains(where: { !$0.problemiIndici.isEmpty }) else { return nil }
        let problemi = primaVoce(prove, \.problemiIndici)
        if !problemi.isEmpty { return Riscontro(.indici, .nonSoddisfatto, problemi.joined(separator: " ")) }
        let nomi = riferimento.indici.sorted { $0.key < $1.key }.map { nome, indice in
            "\(nome) su \(indice.colonne.joined(separator: ", "))"
        }
        return Riscontro(.indici, .soddisfatto, "Hai creato \(nomi.joined(separator: " e ")).")
    }

    private func riscontroVincoli(_ prove: [Prova]) -> Riscontro? {
        guard prove.contains(where: { !$0.atteso.proveVincoli.isEmpty }) else { return nil }
        let problemi = primaVoce(prove, \.problemiVincoli)
        if !problemi.isEmpty { return Riscontro(.vincoli, .nonSoddisfatto, problemi.joined(separator: " ")) }
        guard prove.allSatisfy({ $0.esecuzione.errore == nil && !$0.esecuzione.transazioneAperta }) else { return nil }
        guard prove.allSatisfy(\.vincoliProvati) else {
            return Riscontro(.vincoli, .daRivedere, "I vincoli non si possono provare: la tabella non ha le colonne "
                             + "richieste, nello stesso ordine.")
        }
        return Riscontro(.vincoli, .soddisfatto,
                         "La riga valida è accettata e quelle non valide sono rifiutate.")
    }

    private func riscontroLettura(_ prove: [Prova]) -> Riscontro? {
        guard prove.contains(where: { !$0.atteso.letture.isEmpty }) else { return nil }
        if let sbagliata = prove.first(where: { !$0.letturaGiusta }) {
            return Riscontro(.letturaInterna, .nonSoddisfatto, sbagliata.motivoLettura)
        }
        return Riscontro(.letturaInterna, .soddisfatto,
                         "La lettura durante la transazione mostra il valore temporaneo.")
    }

    private func riscontroModifiche(_ prova: Prova) -> Riscontro {
        let aspetto: Aspetto = prova.serie == .iniziale ? .modificheIniziali : .modificheVariante
        func no(_ testo: String) -> Riscontro { Riscontro(aspetto, .nonSoddisfatto, testo) }
        guard prova.modificheGiuste else {
            if regola.transazione == .annullamento {
                return no("La modifica è rimasta nell’archivio: la consegna chiede di annullarla.")
            }
            if prova.variazioni.isEmpty {
                return no("L’archivio non è cambiato: la modifica richiesta non è avvenuta.")
            }
            return no(differenze(prova, prova.variazioni, prova.atteso.variazioni))
        }
        // Se manca BEGIN o COMMIT non c'è nulla da osservare prima della conferma: la modifica è giusta,
        // e del resto parla il controllo sulla transazione.
        if !prova.interneGiuste, !prova.interne.isEmpty || regola.transazione == .annullamento {
            guard let interna = prova.interne.last(where: { !$0.isEmpty }) else {
                // Se la transazione non è stata chiusa, lo dice già il controllo che la riguarda.
                if richieste(prova.serie).isEmpty { return Riscontro(aspetto, .soddisfatto, Self.nullaDaCambiare) }
                return no(prova.variazioni.isEmpty ? "La modifica richiesta non è avvenuta."
                          : "La modifica c’è, ma è avvenuta fuori dalla transazione.")
            }
            let testo = differenze(prova, interna, richieste(prova.serie))
            return no("Dentro la transazione " + testo.conInizialeMinuscola)
        }
        if regola.transazione == .annullamento {
            return Riscontro(aspetto, .soddisfatto, "Alla fine l’archivio è com’era all’inizio.")
        }
        let confronti = prova.variazioni.compactMap { nome, variazione in
            prova.osservata.prima.tabelle[nome].map {
                ConfrontoModifiche(nome, $0, fatte: variazione, richieste: nil, comandi: [])
            }
        }
        let voci = ConfrontoModifiche.Effetto.allCases.compactMap { effetto -> String? in
            let n = confronti.map { $0.numero(effetto) }.reduce(0, +)
            return n == 0 ? nil : "\(ControlliComuni.righe(n)) \(effetto.participio(plurale: n != 1))"
        }
        return Riscontro(aspetto, .soddisfatto, voci.isEmpty ? "I dati esistenti non sono cambiati."
                             : "\(voci.inParole), come richiesto.")
    }

    private static let nullaDaCambiare = "Con questi dati non c’era nulla da cambiare."

    /// Che cosa non torna nelle modifiche fatte, tabella per tabella.
    private func differenze(_ prova: Prova, _ fatte: [String: Variazione], _ attese: [String: Variazione]) -> String {
        if attese.isEmpty {
            return SerieDati.allCases.allSatisfy { richieste($0).isEmpty } ? "La consegna non chiede di cambiare i dati."
                : Self.nullaDaCambiare
        }
        var mancanze: [String] = [], complete = true
        for (nome, attesa) in attese.sorted(by: { $0.key < $1.key }) {
            guard let tabella = prova.osservata.prima.tabelle[nome] else {
                if fatte[nome] == nil { mancanze.append("Manca la tabella \(nome).") }
                continue
            }
            let confronto = ConfrontoModifiche(nome, tabella, fatte: fatte[nome], richieste: attesa,
                                               comandi: comandi(prova, su: nome))
            mancanze += confronto.mancanze
            complete = complete && confronto.completo
        }
        if !mancanze.isEmpty { return mancanze.joined(separator: " ") }
        return complete ? "La modifica richiesta c’è, ma non è la sola." : "Lo stato finale non è quello richiesto."
    }

    /// Il controllo del corso, eseguito dopo la risposta. Se non torna per una causa già detta, tace.
    private func riscontroFinale(_ prove: [Prova], _ riscontri: [Riscontro]) -> Riscontro? {
        guard let prova = prove.first(where: { $0.esecuzione.errore == nil && !$0.riscontroGiusto }) else {
            return prove.contains { $0.esecuzione.errore != nil } ? nil
                : Riscontro(.riscontro, .soddisfatto, "Il controllo eseguito dopo la risposta conferma lo stato finale.")
        }
        let cause: Set<Aspetto> = [.struttura, .indici, .nomi, .modificheIniziali, .modificheVariante]
        let spiegato = riscontri.contains { $0.stato == .nonSoddisfatto && cause.contains($0.aspetto) }
        guard let testo = differenzaVista(prova) ?? (spiegato ? nil : Self.controlloNonRiuscito) else { return nil }
        let dove = prova.serie == .iniziale ? "Sui dati iniziali " : "Sulla seconda serie di dati "
        return Riscontro(.riscontro, .nonSoddisfatto, dove + testo.conInizialeMinuscola)
    }

    private static let controlloNonRiuscito = "Il controllo eseguito dopo la risposta non dà l’esito previsto."

    /// Che cosa mostra di sbagliato una vista che la consegna chiede di creare.
    private func differenzaVista(_ prova: Prova) -> String? {
        guard let vista = riferimento.oggettiNuovi.values.first(where: { $0.tipo == "view" }),
              let trovato = prova.controllo, let atteso = prova.atteso.riscontro else { return nil }
        let differenza = ConfrontoLettura(trovato, atteso, decimali: nil).differenza
        guard differenza != .nessuna else { return nil }
        return "La vista \(vista.nome) non dà il risultato richiesto. " + ConfrontoLettura.descrivi(differenza)
    }

    /// Per le tabelle create, il collegamento è la chiave esterna dichiarata.
    private func riscontroRiferimenti(_ prove: [Prova], errore: Bool) -> Riscontro? {
        let richieste = riferimento.strutture.values.flatMap(\.esterne)
        guard !richieste.isEmpty else { return nil }
        return prove.contains { !$0.riferimentiGiusti }
            ? Riscontro(.legami, .nonSoddisfatto, errore ? ControlliComuni.interrotta
                            : "Il riferimento alla tabella collegata non è quello richiesto.")
            : Riscontro(.legami, .soddisfatto, "La chiave esterna collega le tabelle richieste.")
    }

    private func condizioni(_ prove: [Prova], _ vincoli: Riscontro?, _ generalita: Riscontro?) -> Riscontro {
        if let generalita { return generalita }
        for prova in prove {
            let dove = prova.serie == .iniziale ? "sui dati iniziali" : "sulla seconda serie di dati"
            func no(_ testo: String) -> Riscontro { Riscontro(.modificheIniziali, .nonSoddisfatto, testo) }
            if prova.esecuzione.errore != nil { return no(ControlliComuni.interrotta) }
            if !riferimento.strutture.isEmpty {
                if !prova.problemiStruttura.isEmpty { return no(prova.problemiStruttura.joined(separator: " ")) }
                if let vincoli, vincoli.stato != .soddisfatto { return vincoli }
            } else if !riferimento.indici.isEmpty {
                if !prova.problemiIndici.isEmpty { return no(prova.problemiIndici.joined(separator: " ")) }
            } else if !riferimento.oggettiNuovi.isEmpty {
                // Vista: contano le righe che restituisce.
                if !prova.problemiStruttura.isEmpty { return no(prova.problemiStruttura.joined(separator: " ")) }
                guard let atteso = prova.atteso.riscontro, let trovato = prova.controllo,
                      ConfrontoLettura.stesseInformazioni(trovato, atteso, decimali: nil) else {
                    let confronto = prova.atteso.riscontro.flatMap { atteso in
                        prova.controllo.map { ConfrontoLettura($0, atteso, decimali: nil).differenza }
                    }
                    return no(comuni.righeSbagliate(confronto, prova.serie, vista: " della vista"))
                }
            } else {
                // Conta la modifica in sé: chi la conferma invece di annullarla perde altri punti.
                let attese = regola.transazione == nil ? prova.atteso.variazioni
                    : (riferimento.modificheInterne[prova.serie] ?? [:])
                let giuste = regola.transazione == nil ? prova.modificheGiuste
                    : prova.interneGiuste
                        || prova.interne.isEmpty && EsecuzioneOsservata.uguali(prova.variazioni, attese)
                if !giuste { return no("Le righe modificate non sono quelle richieste \(dove).") }
            }
        }
        return Riscontro(.modificheIniziali, .soddisfatto, "Le condizioni valgono su entrambe le serie di dati.")
    }

    private func motivo(_ voci: [Riscontro?]) -> String {
        let presenti = voci.compactMap { $0 }
        let stato = peggiore(presenti.map(\.stato))
        return presenti.filter { $0.stato == stato }.map(\.spiegazione).senzaRipetizioni.joined(separator: " ")
    }

    private func motivoRisultato(_ prova: Prova) -> String {
        if prova.completa { return "Passaggi, stato finale e controllo sono quelli richiesti." }
        if prova.esecuzione.errore != nil { return ControlliComuni.interrotta }
        if let estraneo = prova.estranei.first { return estraneo }
        if prova.esecuzione.transazioneAperta { return "La transazione è rimasta aperta." }
        if !prova.letturaGiusta { return prova.motivoLettura }
        if let problema = (prova.problemiStruttura + prova.problemiIndici + prova.problemiVincoli
                           + prova.problemiNomi).first { return problema }
        let modifiche = riscontroModifiche(prova)
        if modifiche.stato != .soddisfatto { return modifiche.spiegazione }
        if !prova.interneGiuste { return "La modifica c’è, ma non dentro una transazione." }
        return differenzaVista(prova) ?? Self.controlloNonRiuscito
    }
}
