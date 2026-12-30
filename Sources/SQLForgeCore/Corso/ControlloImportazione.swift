import Foundation

/// I controlli di completezza eseguiti prima di mostrare il corso.
struct ControlloImportazione {
    let corso: Corso
    let scenari: [Scenario]
    let valutazione: Valutazione
    let chiavi: ChiaviCorso
    let archivi: ArchiviDidattici

    private(set) var problemi: [ProblemaImportazione] = []

    init(corso: Corso, scenari: [Scenario], valutazione: Valutazione, chiavi: ChiaviCorso,
         archivi: ArchiviDidattici) {
        self.corso = corso
        self.scenari = scenari
        self.valutazione = valutazione
        self.chiavi = chiavi
        self.archivi = archivi
    }

    private typealias File = CaricatoreCorso.File

    var riepilogo: RiepilogoImportazione {
        let lezioni = corso.lezioni
        return RiepilogoImportazione(
            moduli: corso.moduli.count,
            lezioni: lezioni.count,
            esempi: lezioni.count,
            esercizi: lezioni.reduce(0) { $0 + $1.esercizi.count },
            quiz: corso.moduli.reduce(0) { $0 + $1.quiz.count },
            prove: corso.moduli.reduce(0) { $0 + $1.prova.count },
            compitiEsame: corso.esame.prove.count,
            archivi: scenari.count)
    }

    private mutating func segnala(_ file: String, _ id: String?, _ messaggio: String) {
        problemi.append(ProblemaImportazione(file: file, id: id, messaggio: messaggio))
    }

    private mutating func attendi(_ condizione: Bool, _ file: String, _ id: String?,
                                  _ messaggio: @autoclosure () -> String) {
        if !condizione { segnala(file, id, messaggio()) }
    }

    mutating func esegui() {
        controllaTotali()
        controllaLezioni()
        controllaProve()
        controllaTesti()
        controllaChiavi()
        controllaValutazione()
        controllaArchivi()
    }

    // MARK: Totali e identificativi

    private mutating func controllaTotali() {
        let totali = riepilogo
        attendi(!vuoto(corso.versione), File.corso, "versione", "manca la versione del corso")
        let previsti: [(String, Int, Int)] = [
            ("moduli", totali.moduli, 8), ("lezioni", totali.lezioni, 32),
            ("esercizi", totali.esercizi, 96), ("domande", totali.quiz, 32),
            ("prove di modulo", totali.prove, 16), ("compiti d’esame", totali.compitiEsame, 8),
        ]
        for (nome, trovati, attesi) in previsti {
            attendi(trovati == attesi, File.corso, nil, "\(nome): trovati \(trovati), previsti \(attesi)")
        }
        let idModuli = corso.moduli.map(\.id)
        attendi(idModuli == (1...8).map { "M\($0)" }, File.corso, nil,
                "gli ID dei moduli devono andare da M1 a M8, trovati \(idModuli.joined(separator: ", "))")
        let idLezioni = corso.lezioni.map(\.id)
        attendi(idLezioni == (1...32).map { String(format: "L%02d", $0) }, File.corso, nil,
                "gli ID delle lezioni devono andare da L01 a L32 in ordine")

        let elenchi: [(String, [String])] = [
            ("lezione", idLezioni),
            ("esempio", corso.lezioni.map(\.esempio.id)),
            ("esercizio", corso.lezioni.flatMap(\.esercizi).map(\.id)),
            ("domanda", corso.moduli.flatMap(\.quiz).map(\.id)),
            ("prova", corso.moduli.flatMap(\.prova).map(\.id) + corso.esame.prove.map(\.id)),
        ]
        for (tipo, elenco) in elenchi {
            for (id, ripetizioni) in Dictionary(grouping: elenco, by: { $0 }) where ripetizioni.count > 1 {
                segnala(File.corso, id, "\(tipo) con ID ripetuto")
            }
        }
    }

    // MARK: Lezioni

    private mutating func controllaLezioni() {
        var precedenti: [String] = []
        for modulo in corso.moduli {
            attendi(modulo.lezioni.count == 4, File.corso, modulo.id,
                    "lezioni: trovate \(modulo.lezioni.count), previste 4")
            attendi(!modulo.titolo.isEmpty && !modulo.obiettivo.isEmpty, File.corso, modulo.id,
                    "titolo o obiettivo mancante")
            for lezione in modulo.lezioni {
                let numero = String(lezione.id.dropFirst())
                attendi(!lezione.titolo.isEmpty, File.corso, lezione.id, "titolo mancante")
                attendi(!lezione.teoria.isEmpty && lezione.teoria.allSatisfy { !vuoto($0) },
                        File.corso, lezione.id, "teoria mancante o con un paragrafo vuoto")
                attendi(!vuoto(lezione.attenzione), File.corso, lezione.id, "avvertenza mancante")
                attendi(lezione.esercizi.count == 3, File.corso, lezione.id,
                        "esercizi: trovati \(lezione.esercizi.count), previsti 3")

                if let prerequisito = lezione.prerequisito {
                    attendi(precedenti.contains(prerequisito), File.corso, lezione.id,
                            "il prerequisito \(prerequisito) non è una lezione precedente")
                } else {
                    attendi(precedenti.isEmpty, File.corso, lezione.id, "prerequisito mancante")
                }
                precedenti.append(lezione.id)

                let esempio = lezione.esempio
                attendi(esempio.id == "X\(numero)", File.corso, esempio.id,
                        "l’esempio della lezione \(lezione.id) dovrebbe avere ID X\(numero)")
                controllaArchivio(esempio.database, esempio.id)
                attendi(!vuoto(esempio.spiegazione), File.corso, esempio.id, "spiegazione mancante")
                if let soluzione = chiavi.soluzioni[esempio.id] {
                    attendi(soluzione.sql == esempio.sql && soluzione.database == esempio.database
                                && soluzione.controllo == esempio.controllo
                                && soluzione.spiegazione == esempio.spiegazione
                                && soluzione.atteso.equivale(a: esempio.atteso),
                            File.soluzioni, esempio.id, "non corrisponde all’esempio in corso.json")
                }

                for (indice, esercizio) in lezione.esercizi.enumerated() {
                    attendi(esercizio.id == "E\(numero).\(indice + 1)", File.corso, esercizio.id,
                            "l’esercizio \(indice + 1) di \(lezione.id) dovrebbe avere ID E\(numero).\(indice + 1)")
                    controllaArchivio(esercizio.database, esercizio.id)
                    attendi(!vuoto(esercizio.consegna), File.corso, esercizio.id, "consegna mancante")
                    attendi(!vuoto(esercizio.suggerimento), File.corso, esercizio.id, "suggerimento mancante")
                }
            }
        }
    }

    // MARK: Verifiche ed esame

    private mutating func controllaProve() {
        let lezioni = Set(corso.lezioni.map(\.id))
        for modulo in corso.moduli {
            attendi(modulo.quiz.count == 4, File.corso, modulo.id,
                    "domande: trovate \(modulo.quiz.count), previste 4")
            attendi(modulo.prova.count == 2, File.corso, modulo.id,
                    "prove SQL: trovate \(modulo.prova.count), previste 2")
            for (indice, quiz) in modulo.quiz.enumerated() {
                attendi(quiz.id == "Q\(modulo.numero).\(indice + 1)", File.corso, quiz.id,
                        "ID inatteso nel modulo \(modulo.id)")
                attendi(!vuoto(quiz.domanda), File.corso, quiz.id, "domanda mancante")
                attendi(quiz.lettere == ["A", "B", "C"] && quiz.opzioni.values.allSatisfy { !vuoto($0) },
                        File.corso, quiz.id, "servono le opzioni A, B e C")
                guard let chiave = chiavi.quiz[quiz.id] else {
                    segnala(File.soluzioni, quiz.id, "manca la chiave della domanda")
                    continue
                }
                attendi(chiave.id == quiz.id, File.soluzioni, quiz.id, "ID interno diverso: \(chiave.id)")
                attendi(quiz.opzioni[chiave.corretta] == chiave.testo, File.soluzioni, quiz.id,
                        "la risposta corretta non coincide con il testo dell’opzione \(chiave.corretta)")
                attendi(!vuoto(chiave.spiegazione), File.soluzioni, quiz.id, "spiegazione mancante")
                attendi(lezioni.contains(chiave.ripasso), File.soluzioni, quiz.id,
                        "la lezione di ripasso \(chiave.ripasso) non esiste")
            }
            for (indice, prova) in modulo.prova.enumerated() {
                attendi(prova.id == "T\(modulo.numero).\(indice + 1)", File.corso, prova.id,
                        "ID inatteso nel modulo \(modulo.id)")
            }
        }
        attendi(corso.esame.prove.map(\.id) == (1...8).map { "F\($0)" }, File.corso, "esame",
                "i compiti d’esame devono andare da F1 a F8")
        attendi(!corso.esame.criteri.isEmpty, File.corso, "esame", "criteri mancanti")
        for prova in corso.moduli.flatMap(\.prova) + corso.esame.prove {
            controllaArchivio(prova.database, prova.id)
            attendi(!vuoto(prova.consegna), File.corso, prova.id, "consegna mancante")
            attendi(!prova.ripasso.isEmpty && prova.ripasso.allSatisfy(lezioni.contains), File.corso, prova.id,
                    "ripasso mancante o riferito a una lezione che non esiste")
        }
    }

    private mutating func controllaTesti() {
        let gruppi: [(String, [Voce])] = [
            ("introduzione", corso.introduzione), ("metodo", corso.metodo),
            ("glossario", corso.glossario), ("diagnosi", corso.diagnosi), ("esame", corso.esame.criteri),
        ]
        for (nome, voci) in gruppi {
            attendi(!voci.isEmpty && voci.allSatisfy { !vuoto($0.titolo) && !vuoto($0.testo) },
                    File.corso, nome, "sezione assente o con testi vuoti")
        }
        attendi(!corso.fonti.isEmpty, File.corso, "fonti", "sezione assente")
        attendi(corso.lingua == "it" && corso.dialetto == "SQLite", File.corso, nil,
                "sono previsti lingua «it» e dialetto «SQLite»")
    }

    // MARK: Chiavi

    private mutating func controllaChiavi() {
        let attivita: [(String, String)] =
            corso.lezioni.map { ($0.esempio.id, $0.esempio.database) }
            + corso.lezioni.flatMap(\.esercizi).map { ($0.id, $0.database) }
            + corso.moduli.flatMap(\.prova).map { ($0.id, $0.database) }
            + corso.esame.prove.map { ($0.id, $0.database) }
        for (id, database) in attivita {
            guard let soluzione = chiavi.soluzioni[id] else {
                segnala(File.soluzioni, id, "manca la soluzione")
                continue
            }
            attendi(soluzione.id == id, File.soluzioni, id, "ID interno diverso: \(soluzione.id)")
            attendi(soluzione.database == database, File.soluzioni, id,
                    "l’archivio \(soluzione.database) non è quello della consegna (\(database))")
            attendi(!vuoto(soluzione.sql) && !vuoto(soluzione.spiegazione), File.soluzioni, id,
                    "SQL o spiegazione mancante")
            attendi(!soluzione.atteso.letture.isEmpty || soluzione.controllo != nil, File.soluzioni, id,
                    "mancano sia le letture attese sia il controllo finale")
            guard let variante = chiavi.variante[id] else {
                segnala(File.variante, id, "manca l’esito sulla seconda serie di dati")
                continue
            }
            attendi((soluzione.controllo == nil) == (soluzione.atteso.riscontro == nil), File.soluzioni, id,
                    "il controllo finale e il suo riscontro devono esserci entrambi")
            attendi(variante.riscontro?.colonne == soluzione.atteso.riscontro?.colonne
                        && variante.indici == soluzione.atteso.indici
                        && variante.proveVincoli == soluzione.atteso.proveVincoli
                        && variante.controlloStabile == soluzione.atteso.controlloStabile,
                    File.variante, id, "i controlli finali sono diversi da quelli in soluzioni.json")
            attendi(variante.letture.map(\.colonne) == soluzione.atteso.letture.map(\.colonne),
                    File.variante, id, "le colonne attese sono diverse da quelle in soluzioni.json")
        }
        let conosciute = Set(attivita.map(\.0))
        for id in Set(chiavi.soluzioni.keys).subtracting(conosciute).sorted() {
            segnala(File.soluzioni, id, "la soluzione non corrisponde ad alcuna attività del corso")
        }
        for id in Set(chiavi.variante.keys).subtracting(conosciute).sorted() {
            segnala(File.variante, id, "l’esito non corrisponde ad alcuna attività del corso")
        }
        let domande = Set(corso.moduli.flatMap(\.quiz).map(\.id))
        for id in Set(chiavi.quiz.keys).subtracting(domande).sorted() {
            segnala(File.soluzioni, id, "la chiave non corrisponde ad alcuna domanda del corso")
        }
    }

    private mutating func controllaValutazione() {
        let v = valutazione
        attendi(v.lezione.esercizi == 3 && (1...3).contains(v.lezione.autonomiMinimi),
                File.valutazione, "lezione", "valori non coerenti con tre esercizi per lezione")
        let m = v.modulo
        attendi(m.quiz == 4 && m.prove == 2
                    && m.quiz * m.puntiPerQuiz + m.prove * m.puntiPerProva == m.massimo
                    && (1...m.massimo).contains(m.soglia) && (0...m.puntiPerProva).contains(m.minimoPerProva),
                File.valutazione, "modulo", "punti e soglie non coerenti con quattro domande e due prove")
        let e = v.esame
        attendi(e.compiti == 8 && e.compiti * e.puntiPerCompito == e.massimo && (1...e.massimo).contains(e.soglia)
                    && e.minimi.values.allSatisfy { (0...e.puntiPerCompito).contains($0) },
                File.valutazione, "esame", "punti e soglia non coerenti con otto compiti")
        let compiti = Set(corso.esame.prove.map(\.id))
        attendi(Set(e.minimi.keys).isSubset(of: compiti) && compiti.contains(e.rollbackObbligatorio),
                File.valutazione, "esame", "un minimo o il ROLLBACK obbligatorio si riferisce a un compito inesistente")
        for modulo in corso.moduli {
            attendi(v.ripasso[modulo.id].map { !vuoto($0) } ?? false, File.valutazione, modulo.id,
                    "ripasso mancante")
        }
        for id in compiti.sorted() {
            attendi(v.controlliEsame[id].map { !vuoto($0) } ?? false, File.valutazione, id,
                    "controlli d’esame mancanti")
        }
    }

    // MARK: Archivi

    private mutating func controllaArchivio(_ nome: String, _ id: String) {
        attendi(scenari.contains { $0.database == nome }, File.corso, id,
                "l’archivio «\(nome)» non è descritto in scenari.json")
    }

    private mutating func controllaArchivi() {
        attendi(Set(scenari.map(\.database)) == Set(CaricatoreCorso.nomiArchivi) && scenari.count == 3,
                File.scenari, nil, "sono previsti gli archivi negozio, biblioteca e assistenza")
        for scenario in scenari {
            let file = File.archivio(scenario.database)
            do {
                let copia = try archivi.nuovaSessione(database: scenario.database, politica: .lettura)
                attendi(try copia.leggiFidato("PRAGMA integrity_check").righe == [[.testo("ok")]],
                        file, nil, "l’archivio è danneggiato")
                attendi(try copia.leggiFidato("PRAGMA foreign_key_check").righe.isEmpty,
                        file, nil, "ci sono collegamenti fra tabelle non validi")
                try controlla(copia, scenario, file)
            } catch {
                segnala(file, nil, error.localizedDescription)
                continue
            }
            do {
                let copia = try archivi.nuovaSessione(
                    database: scenario.database, serie: .variante, politica: .lettura)
                attendi(try copia.leggiFidato("PRAGMA foreign_key_check").righe.isEmpty,
                        File.scriptVariante(scenario.database), nil,
                        "la seconda serie contiene collegamenti non validi")
            } catch {
                segnala(File.scriptVariante(scenario.database), nil, error.localizedDescription)
            }
        }
    }

    private mutating func controlla(_ copia: SessioneSQL, _ scenario: Scenario, _ file: String) throws {
        let contenuto = try copia.fidato { try Istantanea($0) }
        attendi(!vuoto(scenario.titolo) && !vuoto(scenario.scenario) && !vuoto(scenario.regola),
                File.scenari, scenario.database, "titolo, scenario o regola mancante")
        attendi(Set(contenuto.tabelle.keys) == Set(scenario.tabelle.map(\.nome)), file, nil,
                "le tabelle non sono quelle descritte in scenari.json")
        for (nome, volte) in Dictionary(grouping: scenario.tabelle, by: \.nome) where volte.count > 1 {
            segnala(File.scenari, nome, "tabella descritta più volte")
        }
        for descritta in scenario.tabelle {
            attendi(!vuoto(descritta.significato), File.scenari, descritta.nome, "manca il significato della tabella")
            attendi(descritta.anteprima.count == min(3, descritta.numero), File.scenari, descritta.nome,
                    "l’anteprima deve avere le prime tre righe")
            guard let reale = contenuto.tabelle[descritta.nome] else { continue }
            attendi(reale.colonne == descritta.campi, file, descritta.nome,
                    "le colonne non coincidono con scenari.json")
            attendi(reale.righe.count == descritta.numero, file, descritta.nome,
                    "righe: trovate \(reale.righe.count), previste \(descritta.numero)")
            attendi(Confronto.stessaSequenza(Array(reale.righe.prefix(descritta.anteprima.count)), descritta.anteprima),
                    file, descritta.nome, "l’anteprima in scenari.json non coincide con le prime righe")
            attendi(contenuto.schema[descritta.nome].map { compatta($0.sql) } == compatta(descritta.definizione),
                    file, descritta.nome, "la definizione non coincide con scenari.json")
        }
        attendi(scenario.legami.count == scenario.relazioni.count, File.scenari, scenario.database,
                "una relazione non è nel formato tabella.colonna → tabella.colonna")
        let legami = try scenario.tabelle.flatMap { tabella in
            try copia.leggiFidato("PRAGMA foreign_key_list(\(nomeSQL(tabella.nome)))").righe.map {
                Legame(daTabella: tabella.nome, daColonna: $0[3].descrizione,
                       aTabella: $0[2].descrizione, aColonna: $0[4].descrizione)
            }
        }
        attendi(Set(legami) == Set(scenario.legami), File.scenari, scenario.database,
                "le relazioni non sono quelle dell’archivio")
    }

    private func compatta(_ sql: String) -> String {
        LettoreSQL.leggi(sql).filter { $0.tipo != .spazio }.map(\.maiuscolo).joined(separator: " ")
    }

    private func vuoto(_ testo: String) -> Bool {
        testo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
