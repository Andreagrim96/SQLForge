import Foundation

/// La struttura di una tabella creata dall'utente o dalla soluzione.
struct StrutturaTabella: Equatable {
    struct Colonna: Equatable {
        let nome: String
        let tipo: String
        let obbligatoria: Bool
        let predefinito: ValoreSQL
        let chiave: Int64
    }

    struct Esterna: Equatable {
        let colonna: String
        let tabella: String
        /// Vuoto quando la definizione cita solo la tabella: vale la sua chiave primaria.
        let destinazione: String?
        let regole: String
    }

    let colonne: [Colonna]
    let esterne: [Esterna]
    /// Le colonne che non ammettono ripetizioni, oltre alla chiave primaria. Il vincolo UNIQUE e un
    /// indice UNIQUE valgono allo stesso modo.
    let univoche: Set<[String]>

    init(_ sessione: SessioneSQL, tabella: String) throws {
        colonne = try sessione.leggiFidato("PRAGMA main.table_info(\(nomeSQL(tabella)))").righe.map { r in
            var chiave: Int64 = 0
            if case .intero(let n) = r[5] { chiave = n }
            return Colonna(nome: r[1].descrizione.lowercased(), tipo: r[2].descrizione.uppercased(),
                           // Su una chiave primaria NOT NULL è superfluo: si accetta con o senza.
                           obbligatoria: r[3] == .intero(1) || chiave > 0,
                           predefinito: r[4], chiave: chiave)
        }
        esterne = try sessione.leggiFidato("PRAGMA main.foreign_key_list(\(nomeSQL(tabella)))").righe.map { r in
            Esterna(colonna: r[3].descrizione.lowercased(), tabella: r[2].descrizione.lowercased(),
                    destinazione: r[4].eNullo ? nil : r[4].descrizione.lowercased(),
                    regole: "\(r[5].descrizione)/\(r[6].descrizione)".uppercased())
        }.sorted { ($0.colonna, $0.tabella) < ($1.colonna, $1.tabella) }
        let primaria = colonne.filter { $0.chiave > 0 }.map(\.nome).sorted()
        univoche = try sessione.leggiFidato("PRAGMA main.index_list(\(nomeSQL(tabella)))").righe
            .filter { $0[2] == .intero(1) && $0[4] == .intero(0) }
            .reduce(into: []) { trovate, indice in
                let campi = try sessione.leggiFidato("PRAGMA main.index_info(\(nomeSQL(indice[1].descrizione)))").righe
                    .map { $0[2].descrizione.lowercased() }.sorted()
                if campi != primaria { trovate.insert(campi) }
            }
    }

    /// Le differenze rispetto alla struttura richiesta, in parole semplici.
    func differenze(da attesa: StrutturaTabella) -> [String] {
        var elenco: [String] = []
        let nomi = colonne.map(\.nome), attesi = attesa.colonne.map(\.nome)
        if nomi != attesi {
            let mancanti = attesi.filter { !nomi.contains($0) }
            let inPiu = nomi.filter { !attesi.contains($0) }
            if !mancanti.isEmpty {
                elenco.append((mancanti.count == 1 ? "manca la colonna " : "mancano le colonne ") + mancanti.inParole)
            }
            if !inPiu.isEmpty {
                elenco.append(inPiu.count == 1 ? "la colonna \(inPiu[0]) non è richiesta"
                              : "le colonne \(inPiu.inParole) non sono richieste")
            }
            if mancanti.isEmpty, inPiu.isEmpty { elenco.append("le colonne sono in un ordine diverso dalla consegna") }
        }
        for richiesta in attesa.colonne {
            guard let reale = colonne.first(where: { $0.nome == richiesta.nome }) else { continue }
            if reale.tipo != richiesta.tipo {
                elenco.append("\(reale.nome) deve essere di tipo \(richiesta.tipo)"
                              + (reale.tipo.isEmpty ? "" : ", non \(reale.tipo)"))
            }
            if (reale.chiave > 0) != (richiesta.chiave > 0) {
                elenco.append(richiesta.chiave > 0 ? "\(reale.nome) deve essere la chiave primaria"
                              : "\(reale.nome) non deve far parte della chiave primaria")
            } else if reale.obbligatoria != richiesta.obbligatoria {
                elenco.append(richiesta.obbligatoria ? "\(reale.nome) deve essere obbligatorio (NOT NULL)"
                              : "\(reale.nome) può restare senza valore: NOT NULL non è richiesto")
            }
            if reale.predefinito != richiesta.predefinito {
                elenco.append("\(reale.nome) ha un valore predefinito non richiesto")
            }
        }
        // Per una colonna con un altro nome basta quello: i suoi vincoli non si possono confrontare.
        for campi in attesa.univoche.subtracting(univoche).filter({ $0.allSatisfy(nomi.contains) }).map(\.inParole).sorted() {
            elenco.append("\(campi) deve essere univoco (UNIQUE)")
        }
        for campi in univoche.subtracting(attesa.univoche).filter({ $0.allSatisfy(attesi.contains) })
            .sorted(by: { $0.inParole < $1.inParole }) {
            elenco.append("\(campi.inParole) \(campi.count == 1 ? "è" : "insieme sono") UNIQUE, ma la consegna non lo chiede")
        }
        for richiesta in attesa.esterne where nomi.contains(richiesta.colonna) {
            guard let reale = esterna(come: richiesta) else {
                elenco.append("manca il riferimento da \(richiesta.colonna) a "
                              + "\(richiesta.tabella)(\(richiesta.destinazione ?? "id"))")
                continue
            }
            if reale.regole != richiesta.regole {
                elenco.append("il riferimento a \(reale.tabella) ha regole ON UPDATE o ON DELETE non richieste")
            }
        }
        for reale in esterne where attesi.contains(reale.colonna)
            && !attesa.esterne.contains(where: { $0.colonna == reale.colonna && $0.tabella == reale.tabella }) {
            elenco.append("il riferimento da \(reale.colonna) a \(reale.tabella) non è richiesto")
        }
        return elenco
    }

    private func esterna(come richiesta: Esterna) -> Esterna? {
        esterne.first {
            $0.colonna == richiesta.colonna && $0.tabella == richiesta.tabella
                && ($0.destinazione == nil || $0.destinazione == richiesta.destinazione)
        }
    }

    /// Vero se le chiavi esterne sono proprio quelle richieste.
    func stessiRiferimenti(di attesa: StrutturaTabella) -> Bool {
        esterne.count == attesa.esterne.count
            && attesa.esterne.allSatisfy { esterna(come: $0)?.regole == $0.regole }
    }
}

/// Le caratteristiche di un indice che contano per la consegna.
struct StrutturaIndice: Equatable {
    let tabella: String
    let colonne: [String]
    let univoco: Bool
    let parziale: Bool

    init?(_ sessione: SessioneSQL, nome: String, schema: Istantanea) throws {
        guard let oggetto = schema.schema[nome.lowercased()], oggetto.tipo == "index" else { return nil }
        tabella = oggetto.tabella.lowercased()
        colonne = try sessione.leggiFidato("PRAGMA main.index_info(\(nomeSQL(nome)))").righe
            .map { $0[2].descrizione.lowercased() }
        let elenco = try sessione.leggiFidato("PRAGMA main.index_list(\(nomeSQL(oggetto.tabella)))").righe
        let voce = elenco.first { uguali($0[1].descrizione, nome) }
        univoco = voce?[2] == .intero(1)
        parziale = voce.map { $0.count > 4 && $0[4] == .intero(1) } ?? false
    }
}

/// Ciò che la soluzione del corso fa davvero, ricavato eseguendola una volta con lo stesso motore.
struct Riferimento {
    let attivita: AttivitaSQL
    let soluzione: SoluzioneSQL
    let regola: RegolaAttivita
    let scenario: Scenario
    let tabelle: Set<String>
    let legami: Set<Legame>
    /// Le chiavi esterne che la soluzione consulta.
    let colonneDiLegame: Set<ColonnaLetta>
    let terminiOrdinamento: Int
    /// Oggetti che la consegna chiede di creare, per nome.
    let oggettiNuovi: [String: OggettoSchema]
    let strutture: [String: StrutturaTabella]
    let indici: [String: StrutturaIndice]
    /// Le modifiche presenti un attimo prima di COMMIT o ROLLBACK.
    let modificheInterne: [SerieDati: [String: Variazione]]
    /// Le tabelle consultate dalla lettura chiesta durante la transazione.
    let tabelleLettura: Set<String>
    /// Il risultato sulla terza copia, solo per le consegne di lettura.
    let letturaDiControllo: Tabella?
    /// Gli effetti sulla terza copia, solo per le consegne che modificano dati o creano viste.
    let modificheDiControllo: ProvaDiControllo?
}

/// Calcola i riferimenti la prima volta che servono e poi li conserva.
final class Riferimenti: @unchecked Sendable {
    private let materiale: MaterialeCorso
    private let blocco = NSLock()
    private var pronti: [String: Riferimento] = [:]

    init(_ materiale: MaterialeCorso) { self.materiale = materiale }

    func riferimento(_ id: String) throws -> Riferimento {
        blocco.lock()
        let pronto = pronti[id]
        blocco.unlock()
        if let pronto { return pronto }
        let nuovo = try calcola(id)
        blocco.lock()
        pronti[id] = nuovo
        blocco.unlock()
        return nuovo
    }

    private func calcola(_ id: String) throws -> Riferimento {
        guard let attivita = materiale.attivitaSQL(id), let soluzione = materiale.chiavi.soluzioni[id],
              let scenario = materiale.scenario(attivita.database) else {
            throw ErroreMotore(messaggio: "L’attività \(id) non esiste.")
        }
        var interne: [SerieDati: [String: Variazione]] = [:]
        var tracce: [TracciaIstruzione] = []
        var tabelleLettura: Set<String> = []
        var oggettiNuovi: [String: OggettoSchema] = [:]
        var strutture: [String: StrutturaTabella] = [:]
        var indici: [String: StrutturaIndice] = [:]

        for serie in SerieDati.allCases {
            let sessione = try materiale.archivi.nuovaSessione(
                database: attivita.database, serie: serie, politica: attivita.politica)
            let prova = try EsecuzioneOsservata(soluzione.sql, su: sessione)
            guard prova.esecuzione.errore == nil, let dopo = prova.dopo else {
                let motivo = prova.esecuzione.errore?.messaggio ?? "produce troppe righe"
                throw ErroreMotore(messaggio: "La soluzione di \(id) non è eseguibile: \(motivo)")
            }
            interne[serie] = prova.interne.last
            guard serie == .iniziale else { continue }
            tracce = prova.esecuzione.istruzioni.map(\.traccia)
            tabelleLettura = prova.lettureInterne.first?.traccia.tabelleLette ?? []
            oggettiNuovi = dopo.schema.filter { prova.prima.schema[$0.key] == nil }
            for oggetto in oggettiNuovi.values {
                switch oggetto.tipo {
                case "table": strutture[oggetto.nome] = try StrutturaTabella(sessione, tabella: oggetto.nome)
                case "index": indici[oggetto.nome] = try StrutturaIndice(sessione, nome: oggetto.nome, schema: dopo)
                case "view":
                    // Una vista legge le sue tabelle solo quando la si interroga.
                    tracce += sessione.esegui("SELECT * FROM \(nomeSQL(oggetto.nome))").istruzioni.map(\.traccia)
                default: break
                }
            }
        }

        let note = Set(scenario.tabelle.map(\.nome))
        let lette = tracce.reduce(into: Set<String>()) { $0.formUnion($1.tabelleLette) }
        let scritte = tracce.reduce(into: Set<String>()) { $0.formUnion($1.tabelleScritte) }
        let colonne = tracce.reduce(into: Set<ColonnaLetta>()) { $0.formUnion($1.colonneLette) }
        let esterne = Set(scenario.legami.map { ColonnaLetta(tabella: $0.daTabella, colonna: $0.daColonna) })
        let analisi = AnalisiSQL(soluzione.sql).istruzioni
        // Per una chiave esterna SQLite legge anche la tabella collegata, che la soluzione non nomina.
        let nominate = Set(analisi.flatMap(\.elementi).filter(\.eNome).map { $0.nomePulito.lowercased() })

        var letturaDiControllo: Tabella?
        var modificheDiControllo: ProvaDiControllo?
        if attivita.criterio != .statoEPassaggi {
            let copia = try materiale.archivi.sessioneDiControllo(
                database: attivita.database, per: .letture, politica: attivita.politica)
            letturaDiControllo = copia.esegui(soluzione.sql).letture.last?.tabella
        } else if strutture.isEmpty, indici.isEmpty {
            modificheDiControllo = try ProvaDiControllo(
                soluzione.sql, materiale, attivita, viste: oggettiNuovi.values.map(\.nome))
        }

        return Riferimento(
            attivita: attivita, soluzione: soluzione, regola: .per(id), scenario: scenario,
            tabelle: lette.union(scritte).intersection(note).intersection(nominate),
            legami: analisi.reduce(into: []) { $0.formUnion($1.legamiScritti(in: scenario)) },
            colonneDiLegame: colonne.intersection(esterne),
            terminiOrdinamento: attivita.criterio == .sequenza ? (analisi.last?.terminiOrdinamento ?? 0) : 0,
            oggettiNuovi: oggettiNuovi, strutture: strutture, indici: indici,
            modificheInterne: interne, tabelleLettura: tabelleLettura,
            letturaDiControllo: letturaDiControllo, modificheDiControllo: modificheDiControllo)
    }
}
