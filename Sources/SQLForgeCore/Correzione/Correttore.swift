import Foundation

/// Corregge le risposte SQL.
///
/// L'intera risposta viene eseguita una sola volta su ciascuna copia nuova: quella con i dati
/// iniziali e quella con la seconda serie. Se va bene su entrambe, una terza copia con altre righe
/// serve a riconoscere condizioni dimenticate, spareggi mancanti e risposte costruite sui valori.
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

    /// SQLite accetta "Roma" al posto di 'Roma', ma altri database no.
    static func notaVirgolette(_ istruzioni: [EsitoIstruzione]) -> String? {
        guard let testo = istruzioni.flatMap(\.testiFraVirgolette).first else { return nil }
        return "Scrivi i testi fra apici semplici: '\(testo)', non \"\(testo)\". Le virgolette doppie racchiudono i nomi."
    }

    /// Spiega perché l'esecuzione si è fermata, senza ripetere la diagnosi completa.
    static func descrivi(_ errore: ErroreSQL, serie: SerieDati) -> String {
        let dove = serie == .iniziale ? "" : "Sulla seconda serie di dati la risposta si interrompe. "
        switch errore.genere {
        case .bloccato: return dove + (errore.blocco?.spiegazione ?? "Il comando non è consentito.")
        case .tempoScaduto: return dove + "La query ha superato il tempo massimo."
        case .interrotto: return dove + "L’esecuzione è stata interrotta."
        case .memoriaEsaurita: return dove + "La query produce troppi dati."
        case .sqlite: return dove + "SQLite segnala: \(errore.messaggio)."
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

    /// Gli identificativi confrontati nella risposta che la consegna non nomina.
    var identificativiEstranei: [IdentificativoScritto] {
        let numeri = Set(attivita.consegna.split { !$0.isNumber }.map(String.init))
        return risposta
            .flatMap(\.identificativiScritti)
            .filter { !numeri.contains($0.valore) }
            .sorted { ($0.colonna, $0.valore) < ($1.colonna, $1.valore) }
    }

    func generalita(tabelleUsate: Set<String>) -> Riscontro? {
        if tabelleUsate.isEmpty {
            return Riscontro(.generalita, .nonSoddisfatto,
                             "La risposta non legge alcuna tabella: i valori sono scritti a mano.")
        }
        let estranei = identificativiEstranei
        guard !estranei.isEmpty else { return nil }
        let elenco = estranei.map { "\($0.colonna) \($0.valore)" }.joined(separator: ", ")
        return Riscontro(.generalita, .nonSoddisfatto,
                         "La consegna non indica questi identificativi: \(elenco). Descrivi le righe con "
                         + "una condizione, così la query funziona anche quando i dati cambiano.")
    }

    /// Giusta sui dati del corso ma non sulla terza copia: decide chi studia, con un esempio davanti.
    static func soloSuiDatiDelCorso(_ differenza: String) -> Riscontro {
        Riscontro(.generalita, .daRivedere,
                  "Sulle due serie di dati va bene. Con altre righe di prova, però, \(differenza) "
                  + "Rileggi le condizioni della consegna e controlla i valori scritti a mano.")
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
            return Riscontro(.tecnica, .soddisfatto,
                             "Hai usato \(richieste.map(\.nome).joined(separator: " e ")).")
        }
        return Riscontro(.tecnica, .nonSoddisfatto,
                         "La consegna chiede di usare \(mancanti.map(\.nome).joined(separator: " e ")).")
    }

    /// Tabelle e legami, valutati con ciò che il motore ha letto davvero.
    func tabelleELegami(usate: Set<String>, colonne: Set<ColonnaLetta>, risultatoGiusto: Bool)
        -> (tabelle: Riscontro, legami: Riscontro?) {
        let mancanti = riferimento.tabelle.subtracting(usate).sorted()
        let tabelle: Riscontro
        if riferimento.tabelle.isEmpty {
            tabelle = Riscontro(.tabelle, .soddisfatto, "La consegna non chiede di usare altre tabelle.")
        } else if mancanti.isEmpty {
            tabelle = Riscontro(.tabelle, .soddisfatto,
                                "Hai usato \(riferimento.tabelle.sorted().joined(separator: ", ")).")
        } else {
            tabelle = Riscontro(.tabelle, .nonSoddisfatto,
                                "Per rispondere serve anche \(mancanti.joined(separator: ", ")).")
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
                                       ControlliComuni.descrivi(errore, serie: interrotta.serie)))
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
        if let nota = ControlliComuni.notaVirgolette([base.risposta].compactMap { $0 }) { note.append(nota) }

        // Colonne e nomi.
        var colonneGiuste = false, nomiGiusti = false
        if let lettura = base.lettura {
            if case .numeroColonne? = base.confronto?.differenza {
                riscontri.append(Riscontro(.colonne, .nonSoddisfatto, ConfrontoLettura.descrivi(
                    base.confronto!.differenza, colonne: base.atteso.colonne)))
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
            var testo = ConfrontoLettura.descrivi(confronto.differenza, colonne: prova.atteso.colonne)
            if giusto {
                testo = "\(ControlliComuni.righe(prova.lettura?.righeTotali ?? 0)), come richiesto."
            } else if prova.serie == .variante, base.righeGiuste {
                testo += " Sui dati iniziali era giusto: la query dipende dai valori che hai visto."
            }
            riscontri.append(Riscontro(aspetto, giusto ? .soddisfatto : .nonSoddisfatto, testo))
        }

        let entrambe = base.righeGiuste && variante.righeGiuste
        let controllo = entrambe ? try copiaDiControllo() : nil

        let ordinamento = ordinamento(base, variante, controllo)
        if let ordinamento { riscontri.append(ordinamento) }
        let tecnica = comuni.tecnica
        if let tecnica { riscontri.append(tecnica) }
        let arrotondamento = arrotondamento(base, variante)
        if let arrotondamento { riscontri.append(arrotondamento) }
        let data = comuni.dataDellaConsegna
        if let data { riscontri.append(data) }

        // Generalità: valori scritti a mano, poi la copia di controllo.
        let usate = base.traccia.tabelleLette.union(variante.traccia.tabelleLette)
        var generalita: Riscontro?
        if base.lettura != nil { generalita = comuni.generalita(tabelleUsate: usate) }
        if generalita == nil, let controllo, !controllo.stesseRighe, ordinamento?.stato != .nonSoddisfatto {
            generalita = ControlliComuni.soloSuiDatiDelCorso(controllo.differenza)
        }
        if let generalita { riscontri.append(generalita) }

        let (tabelle, legami) = comuni.tabelleELegami(
            usate: usate, colonne: base.traccia.colonneLette.union(variante.traccia.colonneLette),
            risultatoGiusto: entrambe && (controllo?.stesseRighe ?? false))
        if attivita.genere != .esercizio {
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
        let vociTecnica = base.lettura == nil ? riscontri.filter { $0.aspetto == .esecuzione }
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
                     confronto: risposta?.tabella.map { ConfrontoLettura($0, atteso, decimali: regola.decimali) })
    }

    private struct EsitoControllo {
        let stesseRighe: Bool
        let stessaSequenza: Bool
        /// Che cosa cambia rispetto alla soluzione, in parole.
        let differenza: String
    }

    private func copiaDiControllo() throws -> EsitoControllo? {
        // rowid coincide con id solo negli archivi originali.
        guard let atteso = riferimento.letturaDiControllo,
              !comuni.risposta.contains(where: \.usaRowid) else { return nil }
        let sessione = try comuni.materiale.archivi.sessioneDiControllo(
            database: attivita.database, per: .letture, politica: attivita.politica, limiti: limiti)
        let esecuzione = sessione.esegui(comuni.sql)
        guard esecuzione.errore == nil, let lettura = esecuzione.letture.last?.tabella else {
            let motivo = esecuzione.errore.map { ControlliComuni.descrivi($0, serie: .iniziale) } ?? ""
            return EsitoControllo(stesseRighe: false, stessaSequenza: false,
                                  differenza: "la risposta si interrompe. " + motivo)
        }
        return EsitoControllo(
            stesseRighe: Confronto.stesseRighe(lettura.righe, atteso.righe),
            stessaSequenza: Confronto.stessaSequenza(lettura.righe, atteso.righe),
            differenza: "il risultato " + Confronto.esempio("mostra", lettura.righe, atteso.righe) + ".")
    }

    private func ordinamento(_ base: Prova, _ variante: Prova, _ controllo: EsitoControllo?) -> Riscontro? {
        guard attivita.criterio == .sequenza, base.lettura != nil else { return nil }
        let termini = comuni.risposta.last?.terminiOrdinamento ?? 0
        if termini < riferimento.terminiOrdinamento, let testo = comuni.risposta.last?.testoFissoInOrdine {
            return Riscontro(.ordinamento, .nonSoddisfatto,
                             "In ORDER BY hai scritto \(testo) fra apici: è un testo fisso, uguale per tutte le "
                             + "righe, e non ordina nulla. Togli gli apici.")
        }
        if termini == 0 {
            return Riscontro(.ordinamento, .nonSoddisfatto,
                             "Manca ORDER BY nella query principale. Senza, l’ordine delle righe è solo un caso.")
        }
        if termini < riferimento.terminiOrdinamento {
            return Riscontro(.ordinamento, .nonSoddisfatto,
                             "Manca lo spareggio: a parità di valore la consegna indica come ordinare le righe.")
        }
        if base.righeGiuste, base.confronto?.stessaSequenza == false {
            return Riscontro(.ordinamento, .nonSoddisfatto, "Le righe sono giuste, ma non nell’ordine richiesto.")
        }
        if variante.righeGiuste, variante.confronto?.stessaSequenza == false {
            return Riscontro(.ordinamento, .nonSoddisfatto,
                             "Sulla seconda serie di dati le righe non sono nell’ordine richiesto.")
        }
        if let controllo, controllo.stesseRighe, !controllo.stessaSequenza {
            return Riscontro(.ordinamento, .nonSoddisfatto,
                             "Sulle due serie di dati l’ordine torna. Con altre righe di prova, però, no: rileggi i "
                             + "criteri della consegna, la direzione di ciascuno e lo spareggio.")
        }
        guard base.righeGiuste, variante.righeGiuste else {
            return Riscontro(.ordinamento, .daRivedere,
                             "L’ORDER BY c’è, ma le righe non sono quelle richieste: la sequenza non si può controllare.")
        }
        return Riscontro(.ordinamento, .soddisfatto, "L’ordine è quello richiesto, spareggi compresi.")
    }

    private func arrotondamento(_ base: Prova, _ variante: Prova) -> Riscontro? {
        guard let decimali = regola.decimali, base.lettura != nil else { return nil }
        let cifre = decimali == 1 ? "un decimale" : "\(decimali) decimali"
        if [base, variante].contains(where: { $0.confronto?.differenza == .arrotondamento }) {
            return Riscontro(.arrotondamento, .nonSoddisfatto, "La consegna chiede di arrotondare a \(cifre).")
        }
        if base.traccia.funzioni.contains("round") {
            return Riscontro(.arrotondamento, .soddisfatto, "Il valore è arrotondato con ROUND.")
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
        if let generalita, generalita.stato == .nonSoddisfatto { return generalita }
        guard giuste(base) else {
            return Riscontro(.righeIniziali, .nonSoddisfatto, "Sui dati iniziali le righe scelte non sono quelle richieste.")
        }
        guard giuste(variante) else {
            return Riscontro(.righeVariante, .nonSoddisfatto,
                             "Sulla seconda serie di dati le righe scelte non sono quelle richieste.")
        }
        if let generalita { return generalita }
        return Riscontro(.righeVariante, .soddisfatto, "Le righe scelte sono quelle richieste su entrambe le serie.")
    }

    /// Nei compiti d'esame con valori calcolati, il calcolo fa parte della tecnica.
    private func calcoli(_ base: Prova, _ variante: Prova) -> Riscontro? {
        guard attivita.genere == .compito, attivita.id != "F1", attivita.id != "F5" else { return nil }
        for prova in [base, variante] {
            guard let lettura = prova.lettura, prova.esecuzione.errore == nil,
                  ConfrontoLettura.stesseInformazioni(lettura, prova.atteso, decimali: regola.decimali) else {
                let dove = prova.serie == .iniziale ? "sui dati iniziali" : "sulla seconda serie di dati"
                return Riscontro(.tecnica, .nonSoddisfatto, "I valori calcolati non sono quelli richiesti \(dove).")
            }
        }
        return Riscontro(.tecnica, .soddisfatto, "I valori calcolati sono quelli richiesti.")
    }

    private func motivo(_ voci: [Riscontro?]) -> String {
        let presenti = voci.compactMap { $0 }
        let stato = peggiore(presenti.map(\.stato))
        let scelte = presenti.filter { $0.stato == stato }
        return scelte.isEmpty ? "Nessuna tecnica particolare richiesta." : scelte.map(\.spiegazione).joined(separator: " ")
    }

    private func motivoRisultato(_ prova: Prova, _ stato: StatoCriterio, _ riscontri: [Riscontro]) -> String {
        if stato == .soddisfatto { return "Il risultato è completo: colonne, nomi e righe." }
        if let errore = prova.esecuzione.errore { return ControlliComuni.descrivi(errore, serie: prova.serie) }
        guard let confronto = prova.confronto else { return "La risposta non mostra alcun risultato." }
        if confronto.differenza != .nessuna {
            return ConfrontoLettura.descrivi(confronto.differenza, colonne: prova.atteso.colonne)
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
        var problemiStruttura: [String] = []
        var problemiIndici: [String] = []
        var problemiVincoli: [String] = []
        var vincoliProvati = false
        /// Nomi delle colonne di una vista, che la consegna stabilisce.
        var problemiNomi: [String] = []
        var estranei: [String] = []
        var modificheGiuste = false
        var interneGiuste = true
        var riscontroGiusto = false
        /// La lettura chiesta durante la transazione, o quella che più le somiglia.
        var lettura: EsitoIstruzione?
        var letturaGiusta = true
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
        comuni.risposta = decisive.flatMap { AnalisiSQL($0.testo).istruzioni }
        var riscontri: [Riscontro] = []
        var note: [String] = []

        if let interrotta = prove.first(where: { $0.esecuzione.errore != nil }),
           let errore = interrotta.esecuzione.errore {
            riscontri.append(Riscontro(.esecuzione, .nonSoddisfatto,
                                       ControlliComuni.descrivi(errore, serie: interrotta.serie)))
        }

        // Effetti estranei: azzerano il compito, quindi vengono prima di tutto il resto.
        let estranei = Array(NSOrderedSet(array: prove.flatMap(\.estranei))) as? [String] ?? []
        riscontri.append(estranei.isEmpty
            ? Riscontro(.effettiEstranei, .soddisfatto, "Il resto dell’archivio è rimasto intatto.")
            : Riscontro(.effettiEstranei, .nonSoddisfatto, estranei.joined(separator: " ")))

        let transazione = transazione(prove)
        if let transazione { riscontri.append(transazione) }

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
        if let lettura { riscontri.append(lettura) }

        for prova in prove where prova.esecuzione.errore == nil {
            riscontri.append(riscontroModifiche(prova))
        }
        let controlli = prove.filter { $0.esecuzione.errore == nil && !$0.riscontroGiusto }
        if let primo = controlli.first {
            let dove = primo.serie == .iniziale ? "sui dati iniziali" : "sulla seconda serie di dati"
            riscontri.append(Riscontro(.riscontro, .nonSoddisfatto,
                                       "Il controllo eseguito dopo la risposta non dà l’esito previsto \(dove)."))
        } else if prove.allSatisfy({ $0.esecuzione.errore == nil }) {
            riscontri.append(Riscontro(.riscontro, .soddisfatto,
                                       "Il controllo eseguito dopo la risposta conferma lo stato finale."))
        }

        let data = comuni.dataDellaConsegna
        if let data { riscontri.append(data) }
        var generalita = comuni.generalita(tabelleUsate: scenario)
        if generalita == nil, base.completa, variante.completa, let soluzione = riferimento.modificheDiControllo {
            let prova = try ProvaDiControllo(comuni.sql, comuni.materiale, attivita,
                                             viste: Array(soluzione.viste.keys), limiti: limiti)
            generalita = prova.differenza(da: soluzione).map(ControlliComuni.soloSuiDatiDelCorso)
        }
        if let generalita { riscontri.append(generalita) }

        if riferimento.soluzione.controllo?.uppercased().hasPrefix("EXPLAIN") == true,
           !base.esecuzione.istruzioni.contains(where: { $0.verbo == .explain }) {
            note.append("Per leggere il piano esegui EXPLAIN QUERY PLAN seguito dalla SELECT che vuoi osservare.")
        }
        if let nota = ControlliComuni.notaVirgolette(decisive) { note.append(nota) }

        // Tabelle e legami, con ciò che il motore ha letto o scritto.
        let tracce = prove.flatMap { prova in
            prova.esecuzione.istruzioni.filter { $0.verbo.modificaDati || $0.verbo == .create }.map(\.traccia)
                + prova.tracciaVista + [prova.lettura?.traccia].compactMap { $0 }
        }
        var usate = tracce.reduce(into: Set<String>()) { $0.formUnion($1.tabelleLette); $0.formUnion($1.tabelleScritte) }
        let colonne = tracce.reduce(into: Set<ColonnaLetta>()) { $0.formUnion($1.colonneLette) }
        // Una chiave esterna usa la tabella a cui si riferisce, anche se nessuno la legge.
        for prova in prove {
            for nome in riferimento.strutture.keys {
                usate.formUnion(prova.dopo?.schema[nome.lowercased()].map { _ in [nome.lowercased()] } ?? [])
            }
        }
        let (tabelle, legami) = comuni.tabelleELegami(
            usate: usate, colonne: colonne, risultatoGiusto: base.completa && variante.completa)
        let riferimentiEsterni = riscontroRiferimenti(prove)
        if attivita.genere != .esercizio {
            riscontri.append(tabelle)
            if let voce = legami ?? riferimentiEsterni { riscontri.append(voce) }
        }

        let condizioni = condizioni(prove, vincoli, generalita)
        let voceTecnica: [Riscontro?] = regola.transazione != nil
            ? [transazione, lettura, data]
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
                CriterioPunto.risultatoIniziale.rawValue: motivoRisultato(base, riscontri),
                CriterioPunto.risultatoVariante.rawValue: motivoRisultato(variante, riscontri),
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
        elenco += righeEstranee(prova.variazioni, prima,
                                attese: regola.transazione == .annullamento ? interne : prova.atteso.variazioni)
        if elenco.isEmpty, regola.transazione != nil {
            for interna in prova.interne {
                let trovate = righeEstranee(interna, prima, attese: interne)
                elenco += trovate.map { "Dentro la transazione: " + $0.prefix(1).lowercased() + $0.dropFirst() }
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

    private func righeEstranee(_ reali: [String: Variazione], _ prima: Istantanea,
                               attese: [String: Variazione]) -> [String] {
        var elenco: [String] = []
        for (nome, reale) in reali.sorted(by: { $0.key < $1.key }) {
            guard let tabella = prima.tabelle[nome] else {
                // Tabella appena creata: la consegna la vuole vuota.
                if attese[nome] != nil, !reale.dopo.isEmpty {
                    elenco.append("La tabella \(nome) contiene \(ControlliComuni.righe(reale.dopo.count)) di prova: "
                                  + "la consegna chiede solo di crearla.")
                }
                continue
            }
            guard let attesa = attese[nome] else {
                let righe = max(reale.prima.count, reale.dopo.count)
                elenco.append("Hai modificato \(ControlliComuni.righe(righe)) di \(nome), "
                              + "ma la consegna non chiede di toccarle.")
                continue
            }
            func chiave(_ riga: [ValoreSQL]) -> [ValoreSQL] {
                tabella.chiave.isEmpty ? riga : tabella.chiave.compactMap { $0 < riga.count ? riga[$0] : nil }
            }
            let previste = Set((attesa.prima + attesa.dopo).map(chiave))
            let toccate = Set((reale.prima + reale.dopo).map(chiave))
            let inPiu = toccate.subtracting(previste)
            if !inPiu.isEmpty {
                elenco.append("Hai modificato anche \(ControlliComuni.righe(inPiu.count)) di \(nome) "
                              + "che la consegna non indica.")
                continue
            }
            // Stesse righe, ma con colonne cambiate senza motivo.
            func colonneCambiate(_ v: Variazione) -> Set<Int> {
                let vecchie = Dictionary(v.prima.map { (chiave($0), $0) }, uniquingKeysWith: { a, _ in a })
                var indici: Set<Int> = []
                for riga in v.dopo {
                    guard let vecchia = vecchie[chiave(riga)], vecchia.count == riga.count else { continue }
                    for i in riga.indices where !riga[i].equivale(a: vecchia[i]) { indici.insert(i) }
                }
                return indici
            }
            let colonne = colonneCambiate(reale).subtracting(colonneCambiate(attesa)).sorted()
            if !colonne.isEmpty {
                let nomi = colonne.filter { $0 < tabella.colonne.count }.map { tabella.colonne[$0] }
                elenco.append("In \(nome) hai cambiato anche \(nomi.joined(separator: ", ")), non richiesto.")
            }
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
        prova.lettura = interne.last ?? letture.last
        if letture.isEmpty {
            prova.motivoLettura = "Manca la lettura chiesta prima di annullare."
        } else if interne.isEmpty {
            prova.motivoLettura = "La lettura è fuori dalla transazione: va eseguita prima di chiuderla."
        } else if !valoriGiusti.isEmpty {
            prova.motivoLettura = "Il valore mostrato è scritto a mano: rileggilo dalla tabella."
        } else if let tabella = interne.last?.tabella, tabella.colonne.count != richiesta.colonne.count {
            prova.motivoLettura = "La lettura intermedia deve mostrare solo ciò che chiede la consegna "
                + "(\(richiesta.colonne.count == 1 ? "una colonna" : "\(richiesta.colonne.count) colonne"))."
        } else {
            prova.motivoLettura = "La lettura intermedia non mostra il valore previsto "
                + (prova.serie == .iniziale ? "sui dati iniziali." : "sulla seconda serie di dati.")
        }
    }

    private func oggetti(_ prova: inout Prova, _ sessione: SessioneSQL, _ dopo: Istantanea) throws {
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
                let differenze = try StrutturaTabella(sessione, tabella: creato.nome).differenze(da: attesa)
                prova.problemiStruttura += differenze.map { "In \(richiesto.nome): \($0)." }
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
                let lettura = sessione.esegui("SELECT * FROM \(nomeSQL(creato.nome))")
                prova.tracciaVista = lettura.istruzioni.map(\.traccia)
                prova.erroreVista = lettura.errore
                if let errore = lettura.errore {
                    prova.problemiStruttura.append("La vista \(creato.nome) c’è, ma non si può leggere. "
                                                   + ControlliComuni.descrivi(errore, serie: .iniziale))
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
    /// ogni volta su un'altra copia che si butta.
    private func vincoli(_ prova: inout Prova, _ sessione: SessioneSQL) throws {
        guard !prova.atteso.proveVincoli.isEmpty else { return }
        // Gli inserimenti elencano i valori per posizione: con altre colonne darebbero esiti senza senso.
        for (nome, attesa) in riferimento.strutture {
            guard let tabella = prova.dopo?.tabelle[nome.lowercased()],
                  tabella.colonne.map({ $0.lowercased() }) == attesa.colonne.map(\.nome) else { return }
        }
        let contenuto = try sessione.contenuto()
        for gruppo in [prova.atteso.proveVincoli, regola.proveVincoli] {
            let sacrificabile = try SessioneSQL(contenuto: contenuto, politica: .laboratorio)
            for caso in gruppo {
                let accettato = (try? sacrificabile.eseguiFidato(caso.sql)) != nil
                guard accettato != caso.accettato else { continue }
                let comando = caso.sql.trimmingCharacters(in: CharacterSet(charactersIn: "; "))
                prova.problemiVincoli.append(caso.accettato
                    ? "Un inserimento valido viene rifiutato: \(comando)."
                    : "Un inserimento non valido viene accettato: \(comando).")
            }
        }
        prova.vincoliProvati = true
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
        let problemi = primaVoce(prove, \.problemiStruttura)
        if !problemi.isEmpty { return Riscontro(.struttura, .nonSoddisfatto, problemi.joined(separator: " ")) }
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
        guard prova.modificheGiuste else {
            let testo = regola.transazione == .annullamento
                ? "La modifica è rimasta nell’archivio: la consegna chiede di annullarla."
                : prova.variazioni.isEmpty ? "L’archivio non è cambiato: la modifica richiesta non è avvenuta."
                : "Lo stato finale non è quello richiesto."
            return Riscontro(aspetto, .nonSoddisfatto, testo)
        }
        guard prova.interneGiuste else {
            return Riscontro(aspetto, .nonSoddisfatto,
                             "Dentro la transazione la modifica non è quella richiesta.")
        }
        if regola.transazione == .annullamento {
            return Riscontro(aspetto, .soddisfatto, "Alla fine l’archivio è com’era all’inizio.")
        }
        let righe = prova.variazioni.values.reduce(0) { $0 + max($1.prima.count, $1.dopo.count) }
        return Riscontro(aspetto, .soddisfatto,
                         righe == 0 ? "I dati esistenti non sono cambiati."
                             : "Modificate \(ControlliComuni.righe(righe)), come richiesto.")
    }

    /// Per le tabelle create, il collegamento è la chiave esterna dichiarata.
    private func riscontroRiferimenti(_ prove: [Prova]) -> Riscontro? {
        let richieste = riferimento.strutture.values.flatMap(\.esterne)
        guard !richieste.isEmpty else { return nil }
        let mancante = prove.contains { prova in
            prova.problemiStruttura.contains { $0.contains("riferimento") || $0.contains("Non trovo") }
        }
        return mancante
            ? Riscontro(.legami, .nonSoddisfatto, "Il riferimento alla tabella collegata non è quello richiesto.")
            : Riscontro(.legami, .soddisfatto, "La chiave esterna collega le tabelle richieste.")
    }

    private func condizioni(_ prove: [Prova], _ vincoli: Riscontro?, _ generalita: Riscontro?) -> Riscontro {
        if let generalita { return generalita }
        for prova in prove {
            let dove = prova.serie == .iniziale ? "sui dati iniziali" : "sulla seconda serie di dati"
            func no(_ testo: String) -> Riscontro { Riscontro(.modificheIniziali, .nonSoddisfatto, testo) }
            if let errore = prova.esecuzione.errore { return no(ControlliComuni.descrivi(errore, serie: prova.serie)) }
            if !riferimento.strutture.isEmpty {
                if !prova.problemiStruttura.isEmpty { return no(prova.problemiStruttura.joined(separator: " ")) }
                if let vincoli, vincoli.stato != .soddisfatto { return vincoli }
            } else if !riferimento.indici.isEmpty {
                if !prova.problemiIndici.isEmpty { return no(prova.problemiIndici.joined(separator: " ")) }
            } else if !riferimento.oggettiNuovi.isEmpty {
                // Vista: contano le righe che restituisce.
                guard let atteso = prova.atteso.riscontro, let trovato = prova.controllo,
                      ConfrontoLettura.stesseInformazioni(trovato, atteso, decimali: nil) else {
                    return no("Le righe della vista non sono quelle richieste \(dove).")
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
        return presenti.filter { $0.stato == stato }.map(\.spiegazione).joined(separator: " ")
    }

    private func motivoRisultato(_ prova: Prova, _ riscontri: [Riscontro]) -> String {
        if prova.completa { return "Passaggi, stato finale e controllo sono quelli richiesti." }
        if let errore = prova.esecuzione.errore { return ControlliComuni.descrivi(errore, serie: prova.serie) }
        if let estraneo = prova.estranei.first { return estraneo }
        if prova.esecuzione.transazioneAperta { return "La transazione è rimasta aperta." }
        if !prova.letturaGiusta { return prova.motivoLettura }
        if let problema = (prova.problemiStruttura + prova.problemiIndici + prova.problemiVincoli
                           + prova.problemiNomi).first { return problema }
        if !prova.modificheGiuste || !prova.interneGiuste { return riscontroModifiche(prova).spiegazione }
        return "Il controllo eseguito dopo la risposta non dà l’esito previsto."
    }
}
