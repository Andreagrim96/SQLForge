import CryptoKit
import Foundation
import SQLite3
import Testing
@testable import SQLForgeCore

private typealias File = CaricatoreCorso.File

// MARK: - Una copia da danneggiare

/// Una copia della cartella Corso_SQL, con gli attrezzi per rovinarla. Sparisce alla fine della prova.
final class CopiaCorso {
    typealias Oggetto = NSMutableDictionary
    typealias Elenco = NSMutableArray

    struct DannoNonApplicato: Error { let motivo: String }

    let cartella: URL

    init(nome: String = "Corso_SQL") throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("sqlforge-importazione-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        cartella = base.appendingPathComponent(nome, isDirectory: true)
        try FileManager.default.copyItem(at: Materiali.cartella, to: cartella)
    }

    deinit { try? FileManager.default.removeItem(at: cartella.deletingLastPathComponent()) }

    func url(_ file: String) -> URL { cartella.appendingPathComponent(file) }

    /// I problemi segnalati, oppure nil quando l'importazione è stata accettata.
    func problemi() throws -> [ProblemaImportazione]? {
        do {
            _ = try CaricatoreCorso.carica(da: cartella)
            return nil
        } catch let errore as ErroreImportazione {
            return errore.problemi
        }
    }

    // MARK: File

    func elimina(_ file: String) throws { try FileManager.default.removeItem(at: url(file)) }

    func scrivi(_ file: String, _ dati: Data) throws { try dati.write(to: url(file)) }

    func scrivi(_ file: String, _ testo: String) throws { try scrivi(file, Data(testo.utf8)) }

    func tronca(_ file: String) throws {
        let dati = try Data(contentsOf: url(file))
        try scrivi(file, dati.prefix(dati.count / 2))
    }

    /// Modifica un archivio della copia senza passare dall'app.
    func archivio(_ nome: String, _ sql: String) throws {
        var db: OpaquePointer?
        defer { sqlite3_close_v2(db) }
        guard sqlite3_open(url(File.archivio(nome)).path, &db) == SQLITE_OK,
              sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
        else { throw DannoNonApplicato(motivo: String(cString: sqlite3_errmsg(db))) }
    }

    // MARK: JSON

    func json(_ file: String, _ modifica: (Any) throws -> Void) throws {
        let radice = try JSONSerialization.jsonObject(with: Data(contentsOf: url(file)), options: .mutableContainers)
        try modifica(radice)
        try scrivi(file, JSONSerialization.data(withJSONObject: radice))
    }

    /// Il primo livello di un file che contiene un oggetto.
    func radice(_ file: String, _ modifica: (Oggetto) throws -> Void) throws {
        try json(file) { try modifica(Self.oggetto($0)) }
    }

    /// La voce di soluzioni.json, attesi_variante.json o valutazione.json con questa chiave.
    func voce(_ file: String, _ chiave: String, _ modifica: (Oggetto) throws -> Void) throws {
        try radice(file) { try modifica(Self.oggetto($0[chiave])) }
    }

    /// La parte «atteso» di una soluzione.
    func atteso(_ id: String, _ modifica: (Oggetto) throws -> Void) throws {
        try voce(File.soluzioni, id) { try modifica(Self.oggetto($0["atteso"])) }
    }

    /// Un oggetto di corso.json riconosciuto dal suo ID: modulo, lezione, esempio, esercizio, domanda o prova.
    func corso(_ id: String, _ modifica: (Oggetto) throws -> Void) throws {
        try elenco(con: id) { elenco, posto in try modifica(Self.oggetto(elenco[posto])) }
    }

    /// L'elenco di corso.json in cui si trova un ID, con la sua posizione.
    func elenco(con id: String, _ modifica: (Elenco, Int) throws -> Void) throws {
        try json(File.corso) { radice in
            guard let (elenco, posto) = Self.trova(id, in: radice) else { throw DannoNonApplicato(motivo: "manca \(id)") }
            try modifica(elenco, posto)
        }
    }

    func esempio(_ lezione: String, _ modifica: (Oggetto) throws -> Void) throws {
        try corso(lezione) { try modifica(Self.oggetto($0["esempio"])) }
    }

    func scenario(_ database: String, _ modifica: (Oggetto) throws -> Void) throws {
        try json(File.scenari) { radice in
            let scenari = try Self.elenco(radice)
            guard let trovato = scenari.first(where: { ($0 as? Oggetto)?["database"] as? String == database })
            else { throw DannoNonApplicato(motivo: "manca \(database)") }
            try modifica(Self.oggetto(trovato))
        }
    }

    func tabella(_ database: String, _ nome: String, _ modifica: (Oggetto) throws -> Void) throws {
        try scenario(database) { scenario in
            guard let trovata = try Self.elenco(scenario["tabelle"]).first(where: { ($0 as? Oggetto)?["nome"] as? String == nome })
            else { throw DannoNonApplicato(motivo: "manca \(nome)") }
            try modifica(Self.oggetto(trovata))
        }
    }

    /// Ripete una chiave nel testo del file, come farebbe un copia e incolla sbagliato.
    func ripeti(_ chiave: String, in contenitore: String? = nil, _ file: String) throws {
        let dati = try Data(contentsOf: url(file))
        var testo = String(decoding: dati, as: UTF8.self)
        var oggetto = try JSONSerialization.jsonObject(with: dati) as? [String: Any]
        var ricerca = testo.startIndex..<testo.endIndex
        if let contenitore {
            oggetto = oggetto?[contenitore] as? [String: Any]
            guard let inizio = testo.range(of: "\"\(contenitore)\": {") else { throw DannoNonApplicato(motivo: contenitore) }
            ricerca = testo.index(before: inizio.upperBound)..<testo.endIndex
        }
        guard let valore = oggetto?[chiave], let apertura = testo[ricerca].firstIndex(of: "{")
        else { throw DannoNonApplicato(motivo: chiave) }
        let copia = try JSONSerialization.data(withJSONObject: valore, options: .fragmentsAllowed)
        testo.insert(contentsOf: "\"\(chiave)\": \(String(decoding: copia, as: UTF8.self)),", at: testo.index(after: apertura))
        try scrivi(file, testo)
    }

    static func oggetto(_ valore: Any?) throws -> Oggetto {
        guard let oggetto = valore as? Oggetto else { throw DannoNonApplicato(motivo: "atteso un oggetto") }
        return oggetto
    }

    static func elenco(_ valore: Any?) throws -> Elenco {
        guard let elenco = valore as? Elenco else { throw DannoNonApplicato(motivo: "atteso un elenco") }
        return elenco
    }

    private static func trova(_ id: String, in valore: Any) -> (Elenco, Int)? {
        if let oggetto = valore as? Oggetto {
            for figlio in oggetto.allValues { if let trovato = trova(id, in: figlio) { return trovato } }
        } else if let elenco = valore as? Elenco {
            for (posto, figlio) in elenco.enumerated() {
                if (figlio as? Oggetto)?["id"] as? String == id { return (elenco, posto) }
                if let trovato = trova(id, in: figlio) { return trovato }
            }
        }
        return nil
    }
}

/// Un modo di rovinare i materiali e ciò che il messaggio deve indicare.
struct Danno: Sendable, CustomTestStringConvertible {
    let nome: String
    /// I file che il messaggio può indicare. Più d'uno solo quando il difetto sta nel confronto fra due file.
    let file: [String]
    /// L'ID da nominare. Nil quando il difetto riguarda tutto il file.
    let id: String?
    let applica: @Sendable (CopiaCorso) throws -> Void

    var testDescription: String { nome }

    init(_ nome: String, _ file: String..., id: String? = nil, applica: @escaping @Sendable (CopiaCorso) throws -> Void) {
        self.nome = nome
        self.file = file
        self.id = id
        self.applica = applica
    }
}

// MARK: - Materiali danneggiati

@Suite("Importazione: ogni danno la blocca e indica file e ID")
struct DanniImportazioneTests {
    private func controlla(_ caso: Danno) throws {
        let copia = try CopiaCorso()
        try caso.applica(copia)
        guard let problemi = try copia.problemi() else {
            Issue.record("«\(caso.nome)»: corso accettato senza alcun avviso")
            return
        }
        let giusti = problemi.filter { problema in
            caso.file.contains(problema.file)
                && (caso.id.map { problema.id == $0 || problema.messaggio.contains($0) } ?? true)
        }
        #expect(!giusti.isEmpty,
                "«\(caso.nome)» deve indicare \(caso.file) \(caso.id ?? ""), invece: \(problemi.prefix(4).map(\.description))")
        // Ciò che l'utente legge contiene ogni problema trovato.
        let testo = ErroreImportazione(problemi: problemi).localizedDescription
        #expect(problemi.allSatisfy { testo.contains($0.description) && !$0.messaggio.isEmpty })
    }

    @Test("La copia intatta si importa, anche riscritta con un altro ordine delle chiavi")
    func copiaIntatta() throws {
        let copia = try CopiaCorso()
        #expect(try copia.problemi() == nil)
        for file in [File.corso, File.scenari, File.soluzioni, File.valutazione, File.variante] { try copia.json(file) { _ in } }
        #expect(try copia.problemi() == nil, "la sola riscrittura non è un danno: gli altri casi sarebbero falsati")
    }

    static let fileNecessari = [File.corso, File.scenari, File.soluzioni, File.valutazione, File.variante]
        + CaricatoreCorso.nomiArchivi.flatMap { [File.archivio($0), File.scriptVariante($0)] }

    @Test("Manca un file", arguments: fileNecessari)
    func fileMancante(_ file: String) throws {
        try controlla(Danno("manca \(file)", file) { try $0.elimina(file) })
    }

    @Test("Un JSON è troncato, vuoto o illeggibile", arguments: fileNecessari.filter { $0.hasSuffix("json") })
    func jsonRovinato(_ file: String) throws {
        try controlla(Danno("troncato", file) { try $0.tronca(file) })
        try controlla(Danno("vuoto", file) { try $0.scrivi(file, "") })
        try controlla(Danno("non è testo UTF-8", file) { try $0.scrivi(file, Data([0xFF, 0xFE, 0x00, 0x7B])) })
        try controlla(Danno("di un altro tipo", file) { try $0.scrivi(file, "42") })
        try controlla(Danno("oggetto vuoto", file) { try $0.scrivi(file, file == File.scenari ? "[]" : "{}") })
    }

    @Test("Il messaggio per un JSON illeggibile è in italiano")
    func messaggioInItaliano() throws {
        let copia = try CopiaCorso()
        try copia.tronca(File.corso)
        let messaggio = try #require(try copia.problemi()?.first).description
        #expect(!messaggio.contains("The given data"), "l'utente legge: \(messaggio)")
    }

    static let contenuti: [Danno] = [
        // Lezioni, esempi ed esercizi
        Danno("manca una lezione", File.corso, id: "L05") { try $0.elenco(con: "L05") { $0.removeObject(at: $1) } },
        Danno("manca l'ultima lezione", File.corso, id: "M8") { try $0.elenco(con: "L32") { $0.removeObject(at: $1) } },
        Danno("manca un esercizio", File.corso, id: "E05.2") { try $0.elenco(con: "E05.2") { $0.removeObject(at: $1) } },
        Danno("manca l'ultimo esercizio", File.corso, id: "L05") { try $0.elenco(con: "E05.3") { $0.removeObject(at: $1) } },
        Danno("un esercizio di troppo", File.corso, id: "L05") { try $0.elenco(con: "E05.3") { $0.add(($0[$1] as! NSDictionary).mutableCopy()) } },
        Danno("lezione con ID doppio", File.corso, id: "L05") { try $0.corso("L06") { $0["id"] = "L05" } },
        Danno("esercizio con ID doppio", File.corso, id: "E05.1") { try $0.corso("E05.2") { $0["id"] = "E05.1" } },
        Danno("esempio con ID doppio", File.corso, id: "X04") { try $0.esempio("L05") { $0["id"] = "X04" } },
        Danno("domanda con ID doppio", File.corso, id: "Q3.1") { try $0.corso("Q3.2") { $0["id"] = "Q3.1" } },
        Danno("prova con ID doppio", File.corso, id: "T4.1") { try $0.corso("T4.2") { $0["id"] = "T4.1" } },
        Danno("compito con ID doppio", File.corso, id: "F2") { try $0.corso("F3") { $0["id"] = "F2" } },
        Danno("esercizi scambiati", File.corso, id: "E05.2") { try $0.elenco(con: "E05.1") { $0.exchangeObject(at: $1, withObjectAt: $1 + 1) } },
        Danno("lezioni scambiate", File.corso, id: "L06") { try $0.elenco(con: "L05") { $0.exchangeObject(at: $1, withObjectAt: $1 + 1) } },
        Danno("moduli scambiati", File.corso, id: "M2") { try $0.elenco(con: "M1") { $0.exchangeObject(at: $1, withObjectAt: $1 + 1) } },
        Danno("ID senza zero iniziale", File.corso, id: "E5.1") { try $0.corso("E05.1") { $0["id"] = "E5.1" } },
        Danno("manca un modulo", File.corso, id: "M8") { try $0.elenco(con: "M8") { $0.removeObject(at: $1) } },
        Danno("prerequisito inesistente", File.corso, id: "L10") { try $0.corso("L10") { $0["prerequisito"] = "L99" } },
        Danno("prerequisito successivo", File.corso, id: "L10") { try $0.corso("L10") { $0["prerequisito"] = "L11" } },
        Danno("prerequisito di sé stessa", File.corso, id: "L10") { try $0.corso("L10") { $0["prerequisito"] = "L10" } },
        Danno("prerequisito assente", File.corso, id: "L10") { try $0.corso("L10") { $0["prerequisito"] = NSNull() } },
        Danno("esercizio su un archivio sconosciuto", File.corso, id: "E07.2") { try $0.corso("E07.2") { $0["database"] = "magazzino" } },
        Danno("esempio su un archivio sconosciuto", File.corso, id: "X07") { try $0.esempio("L07") { $0["database"] = "magazzino" } },
        Danno("prova su un archivio sconosciuto", File.corso, id: "T3.1") { try $0.corso("T3.1") { $0["database"] = "" } },
        Danno("compito su un archivio sconosciuto", File.corso, id: "F5") { try $0.corso("F5") { $0["database"] = "Negozio" } },
        Danno("teoria vuota", File.corso, id: "L12") { try $0.corso("L12") { $0["teoria"] = [] as [String] } },
        Danno("paragrafo di teoria vuoto", File.corso, id: "L12") { try $0.corso("L12") { try CopiaCorso.elenco($0["teoria"])[1] = " \n" } },
        Danno("titolo della lezione vuoto", File.corso, id: "L12") { try $0.corso("L12") { $0["titolo"] = "" } },
        Danno("avvertenza vuota", File.corso, id: "L12") { try $0.corso("L12") { $0["attenzione"] = "" } },
        Danno("obiettivo del modulo vuoto", File.corso, id: "M3") { try $0.corso("M3") { $0["obiettivo"] = "" } },
        Danno("consegna vuota", File.corso, id: "E12.1") { try $0.corso("E12.1") { $0["consegna"] = "" } },
        Danno("suggerimento vuoto", File.corso, id: "E12.1") { try $0.corso("E12.1") { $0["suggerimento"] = " " } },
        Danno("spiegazione dell'esempio vuota", File.corso, id: "X12") { try $0.esempio("L12") { $0["spiegazione"] = "" } },
        Danno("esempio diverso dalla sua chiave", File.soluzioni, id: "X05") { try $0.esempio("L05") { $0["sql"] = "SELECT 1;" } },
        // Domande, prove ed esame
        Danno("domanda senza testo", File.corso, id: "Q5.2") { try $0.corso("Q5.2") { $0["domanda"] = "" } },
        Danno("domanda con due opzioni", File.corso, id: "Q5.2") { try $0.corso("Q5.2") { try CopiaCorso.oggetto($0["opzioni"])["C"] = nil } },
        Danno("opzione vuota", File.corso, id: "Q5.2") { try $0.corso("Q5.2") { try CopiaCorso.oggetto($0["opzioni"])["B"] = "" } },
        Danno("manca una domanda", File.corso, id: "M5") { try $0.elenco(con: "Q5.4") { $0.removeObject(at: $1) } },
        Danno("manca una prova di modulo", File.corso, id: "M4") { try $0.elenco(con: "T4.2") { $0.removeObject(at: $1) } },
        Danno("manca un compito d'esame", File.corso, id: "F8") { try $0.elenco(con: "F8") { $0.removeObject(at: $1) } },
        Danno("consegna della prova vuota", File.corso, id: "T4.1") { try $0.corso("T4.1") { $0["consegna"] = "" } },
        Danno("ripasso verso una lezione inesistente", File.corso, id: "T4.1") { try $0.corso("T4.1") { $0["ripasso"] = ["L13", "L99"] } },
        Danno("compito senza ripasso", File.corso, id: "F4") { try $0.corso("F4") { $0["ripasso"] = [] as [String] } },
        // Testi di consultazione e intestazioni
        Danno("introduzione vuota", File.corso, id: "introduzione") { try $0.radice(File.corso) { $0["introduzione"] = [] as [String] } },
        Danno("metodo con un testo vuoto", File.corso, id: "metodo") { try $0.radice(File.corso) { try CopiaCorso.elenco($0["metodo"])[2] = ["Titolo", ""] } },
        Danno("glossario vuoto", File.corso, id: "glossario") { try $0.radice(File.corso) { $0["glossario"] = [] as [String] } },
        Danno("diagnosi vuota", File.corso, id: "diagnosi") { try $0.radice(File.corso) { $0["diagnosi"] = [] as [String] } },
        Danno("criteri d'esame vuoti", File.corso, id: "esame") { try $0.radice(File.corso) { try CopiaCorso.oggetto($0["esame"])["criteri"] = [] as [String] } },
        Danno("fonti vuote", File.corso, id: "fonti") { try $0.radice(File.corso) { $0["fonti"] = [:] as [String: String] } },
        Danno("fonte senza indirizzo", File.corso, id: "Date") { try $0.radice(File.corso) { try CopiaCorso.oggetto($0["fonti"])["Date"] = "" } },
        Danno("fonte ripetuta", File.corso, id: "Date") { try $0.ripeti("Date", in: "fonti", File.corso) },
        Danno("altra lingua", File.corso) { try $0.radice(File.corso) { $0["lingua"] = "en" } },
        Danno("data di riferimento non valida", File.corso, id: "data_riferimento") { try $0.radice(File.corso) { $0["data_riferimento"] = "10/03/2026" } },
        Danno("data di riferimento impossibile", File.corso, id: "data_riferimento") { try $0.radice(File.corso) { $0["data_riferimento"] = "2026-02-31" } },
        // I progressi sono legati alla versione: senza, corsi diversi si mescolerebbero.
        Danno("versione vuota", File.corso) { try $0.radice(File.corso) { $0["versione"] = "" } },
        // Un campo che manca del tutto, o di un altro tipo, va attribuito alla lezione e non a una posizione.
        Danno("manca il campo titolo", File.corso, id: "L05") { try $0.corso("L05") { $0["titolo"] = nil } },
        Danno("teoria di un altro tipo", File.corso, id: "L05") { try $0.corso("L05") { $0["teoria"] = "un solo testo" } },
        Danno("criterio sconosciuto", File.corso, id: "E12.1") { try $0.corso("E12.1") { $0["criterio"] = "a_occhio" } },
    ]

    @Test("Contenuti del corso", arguments: contenuti)
    func contenuto(_ caso: Danno) throws { try controlla(caso) }

    static let chiavi: [Danno] = [
        Danno("soluzione dell'esercizio mancante", File.soluzioni, id: "E11.3") { try $0.radice(File.soluzioni) { $0["E11.3"] = nil } },
        Danno("soluzione dell'esempio mancante", File.soluzioni, id: "X11") { try $0.radice(File.soluzioni) { $0["X11"] = nil } },
        Danno("soluzione della prova mancante", File.soluzioni, id: "T5.2") { try $0.radice(File.soluzioni) { $0["T5.2"] = nil } },
        Danno("soluzione del compito mancante", File.soluzioni, id: "F8") { try $0.radice(File.soluzioni) { $0["F8"] = nil } },
        Danno("chiave della domanda mancante", File.soluzioni, id: "Q6.4") { try $0.radice(File.soluzioni) { $0["Q6.4"] = nil } },
        Danno("soluzione senza attività", File.soluzioni, id: "E33.1") { try $0.radice(File.soluzioni) { $0["E33.1"] = $0["E11.3"] } },
        Danno("chiave senza domanda", File.soluzioni, id: "Q9.1") { try $0.radice(File.soluzioni) { $0["Q9.1"] = $0["Q6.4"] } },
        Danno("ID scritto due volte in soluzioni.json", File.soluzioni, id: "E11.3") { try $0.ripeti("E11.3", File.soluzioni) },
        Danno("domanda scritta due volte in soluzioni.json", File.soluzioni, id: "Q6.4") { try $0.ripeti("Q6.4", File.soluzioni) },
        Danno("ID interno diverso", File.soluzioni, id: "E11.3") { try $0.voce(File.soluzioni, "E11.3") { $0["id"] = "E11.2" } },
        Danno("archivio diverso dalla consegna", File.soluzioni, id: "E01.3") { try $0.voce(File.soluzioni, "E01.3") { $0["database"] = "negozio" } },
        Danno("SQL vuoto", File.soluzioni, id: "E11.3") { try $0.voce(File.soluzioni, "E11.3") { $0["sql"] = " " } },
        Danno("spiegazione vuota", File.soluzioni, id: "E11.3") { try $0.voce(File.soluzioni, "E11.3") { $0["spiegazione"] = "" } },
        Danno("manca l'esito atteso", File.soluzioni, id: "E11.3") { try $0.voce(File.soluzioni, "E11.3") { $0["atteso"] = nil } },
        Danno("chiave del quiz errata", File.soluzioni, id: "Q1.1") { try $0.voce(File.soluzioni, "Q1.1") { $0["corretta"] = "B" } },
        Danno("chiave del quiz inesistente", File.soluzioni, id: "Q1.1") { try $0.voce(File.soluzioni, "Q1.1") { $0["corretta"] = "D" } },
        Danno("testo della risposta diverso", File.soluzioni, id: "Q1.1") { try $0.voce(File.soluzioni, "Q1.1") { $0["testo"] = "altro" } },
        Danno("ripasso del quiz inesistente", File.soluzioni, id: "Q1.1") { try $0.voce(File.soluzioni, "Q1.1") { $0["ripasso"] = "L99" } },
        Danno("motivazione del quiz vuota", File.soluzioni, id: "Q1.1") { try $0.voce(File.soluzioni, "Q1.1") { $0["spiegazione"] = "" } },
        Danno("esito della variante mancante", File.variante, id: "E11.3") { try $0.radice(File.variante) { $0["E11.3"] = nil } },
        Danno("esito della variante senza attività", File.variante, id: "E33.1") { try $0.radice(File.variante) { $0["E33.1"] = $0["E11.3"] } },
        Danno("ID scritto due volte nella variante", File.variante, id: "E11.3") { try $0.ripeti("E11.3", File.variante) },
        Danno("colonne della variante diverse", File.variante, id: "E11.3") {
            try $0.voce(File.variante, "E11.3") {
                let lettura = try CopiaCorso.oggetto(CopiaCorso.elenco($0["letture"])[0])
                try CopiaCorso.elenco(lettura["colonne"])[0] = "altra"
            }
        },
    ]

    @Test("Soluzioni, chiavi dei quiz ed esiti della variante", arguments: chiavi)
    func chiave(_ caso: Danno) throws { try controlla(caso) }

    /// Un esito atteso a cui manca una parte. Il correttore salta in silenzio i controlli assenti
    /// (oppure boccia risposte giuste), quindi l'importazione è incompleta anche se il file si legge.
    /// Nei materiali consegnati controllo e riscontro ci sono sempre insieme, e le due serie hanno
    /// sempre gli stessi indici, prove_vincoli e controllo_stabile: la mancanza è riconoscibile.
    static let esitiIncompleti: [Danno] = [
        Danno("manca riscontro", File.soluzioni, File.variante, id: "E26.1") { try $0.atteso("E26.1") { $0["riscontro"] = nil } },
        Danno("manca riscontro nella variante", File.variante, id: "E28.1") { try $0.voce(File.variante, "E28.1") { $0["riscontro"] = nil } },
        Danno("manca il controllo finale", File.soluzioni, id: "F6") { try $0.voce(File.soluzioni, "F6") { $0["controllo"] = NSNull() } },
        Danno("mancano le prove sui vincoli", File.soluzioni, File.variante, id: "E29.3") { try $0.atteso("E29.3") { $0["prove_vincoli"] = nil } },
        Danno("mancano le prove sui vincoli nella variante", File.variante, id: "F7") { try $0.voce(File.variante, "F7") { $0["prove_vincoli"] = nil } },
        Danno("mancano gli indici", File.soluzioni, File.variante, id: "E31.2") { try $0.atteso("E31.2") { $0["indici"] = nil } },
        Danno("manca il controllo stabile", File.soluzioni, File.variante, id: "E31.3") { try $0.atteso("E31.3") { $0["controllo_stabile"] = nil } },
        Danno("mancano le variazioni", File.soluzioni, id: "E25.1") { try $0.atteso("E25.1") { $0["variazioni"] = nil } },
        Danno("mancano le variazioni nella variante", File.variante, id: "T7.2") { try $0.voce(File.variante, "T7.2") { $0["variazioni"] = nil } },
        Danno("manca una riga attesa", File.soluzioni, id: "E01.1") {
            try $0.atteso("E01.1") { try CopiaCorso.elenco(CopiaCorso.oggetto(CopiaCorso.elenco($0["letture"])[0])["righe"]).removeLastObject() }
        },
        Danno("manca una riga attesa nella variante", File.variante, id: "E01.1") {
            try $0.voce(File.variante, "E01.1") { try CopiaCorso.elenco(CopiaCorso.oggetto(CopiaCorso.elenco($0["letture"])[0])["righe"]).removeLastObject() }
        },
        Danno("soluzione non eseguibile", File.soluzioni, id: "E05.1") { try $0.voce(File.soluzioni, "E05.1") { $0["sql"] = "SELEC nome FROM prodotti;" } },
    ]

    @Test("Esiti attesi incompleti", arguments: esitiIncompleti)
    func esitoIncompleto(_ caso: Danno) throws { try controlla(caso) }

    @Test("Perché conta: con lo script della variante vuoto una risposta giusta verrebbe bocciata")
    func effettoSulGiudizio() throws {
        let copia = try CopiaCorso()
        try copia.scrivi(File.scriptVariante("negozio"), "")
        guard let corso = try? CaricatoreCorso.carica(da: copia.cartella) else { return }
        let esito = try Correttore(corso).valuta("E01.1", risposta: "SELECT nome FROM prodotti")
        #expect(esito.giudizio == .corretta, "il corso incompleto è stato accettato e ora risponde: \(esito.sintesi)")
    }

    static let valutazione: [Danno] = [
        Danno("soglia del modulo oltre il massimo", File.valutazione, id: "modulo") { try $0.voce(File.valutazione, "modulo") { $0["soglia"] = 11 } },
        Danno("massimo del modulo incoerente", File.valutazione, id: "modulo") { try $0.voce(File.valutazione, "modulo") { $0["massimo"] = 12 } },
        Danno("minimo per prova oltre i punti", File.valutazione, id: "modulo") { try $0.voce(File.valutazione, "modulo") { $0["minimo_per_prova"] = 4 } },
        Danno("numero di domande diverso", File.valutazione, id: "modulo") { try $0.voce(File.valutazione, "modulo") { $0["quiz"] = 5 } },
        Danno("soglia dell'esame oltre il massimo", File.valutazione, id: "esame") { try $0.voce(File.valutazione, "esame") { $0["soglia"] = 41 } },
        Danno("massimo dell'esame incoerente", File.valutazione, id: "esame") { try $0.voce(File.valutazione, "esame") { $0["massimo"] = 50 } },
        Danno("minimo per un compito inesistente", File.valutazione, id: "esame") { try $0.voce(File.valutazione, "esame") { $0["minimi"] = ["F4": 3, "F9": 3] } },
        Danno("ROLLBACK richiesto in un compito inesistente", File.valutazione, id: "esame") { try $0.voce(File.valutazione, "esame") { $0["rollback_obbligatorio"] = "F9" } },
        Danno("esercizi autonomi oltre il numero", File.valutazione, id: "lezione") { try $0.voce(File.valutazione, "lezione") { $0["autonomi_minimi"] = 4 } },
        Danno("nessun esercizio autonomo richiesto", File.valutazione, id: "lezione") { try $0.voce(File.valutazione, "lezione") { $0["autonomi_minimi"] = 0 } },
        Danno("ripasso di un modulo mancante", File.valutazione, id: "M3") { try $0.voce(File.valutazione, "ripasso") { $0["M3"] = nil } },
        Danno("controlli di un compito mancanti", File.valutazione, id: "F5") { try $0.voce(File.valutazione, "controlli_esame") { $0["F5"] = nil } },
        Danno("manca la soglia", File.valutazione, id: "modulo") { try $0.voce(File.valutazione, "modulo") { $0["soglia"] = nil } },
        // Soglie che nessuno può raggiungere, o che tutti superano senza fare nulla.
        Danno("minimo irraggiungibile", File.valutazione, id: "esame") { try $0.voce(File.valutazione, "esame") { $0["minimi"] = ["F4": 6, "F6": 3] } },
        Danno("soglia del modulo a zero", File.valutazione, id: "modulo") { try $0.voce(File.valutazione, "modulo") { $0["soglia"] = 0 } },
        Danno("soglia dell'esame a zero", File.valutazione, id: "esame") { try $0.voce(File.valutazione, "esame") { $0["soglia"] = 0 } },
        Danno("minimo per prova negativo", File.valutazione, id: "modulo") { try $0.voce(File.valutazione, "modulo") { $0["minimo_per_prova"] = -1 } },
    ]

    @Test("Punteggi e soglie", arguments: valutazione)
    func soglia(_ caso: Danno) throws { try controlla(caso) }

    static let scenari: [Danno] = [
        Danno("manca uno scenario", File.scenari) { try $0.json(File.scenari) { try CopiaCorso.elenco($0).removeLastObject() } },
        Danno("scenario ripetuto", File.scenari) { try $0.json(File.scenari) { let e = try CopiaCorso.elenco($0); e.add(e[0]) } },
        Danno("tabella non descritta", File.archivio("negozio"), File.scenari) { try $0.scenario("negozio") { try CopiaCorso.elenco($0["tabelle"]).removeLastObject() } },
        Danno("tabella descritta due volte", File.scenari, File.archivio("negozio"), id: "clienti") {
            try $0.scenario("negozio") { let t = try CopiaCorso.elenco($0["tabelle"]); t.add(t[0]) }
        },
        Danno("campi diversi", File.archivio("negozio"), File.scenari, id: "clienti") { try $0.tabella("negozio", "clienti") { try CopiaCorso.elenco($0["campi"])[1] = "altro" } },
        Danno("numero di righe diverso", File.archivio("biblioteca"), File.scenari, id: "libri") { try $0.tabella("biblioteca", "libri") { $0["numero"] = 3 } },
        Danno("anteprima diversa", File.archivio("negozio"), File.scenari, id: "prodotti") {
            try $0.tabella("negozio", "prodotti") { try CopiaCorso.elenco(CopiaCorso.elenco($0["anteprima"])[0])[1] = "Pinna" }
        },
        Danno("definizione diversa", File.archivio("negozio"), File.scenari, id: "prodotti") { try $0.tabella("negozio", "prodotti") { $0["definizione"] = "CREATE TABLE prodotti(id)" } },
        Danno("relazione verso un campo inesistente", File.scenari, id: "negozio") { try $0.scenario("negozio") { $0["relazioni"] = ["ordini.cliente_id → clienti.codice"] } },
        Danno("relazione malformata", File.scenari, id: "negozio") { try $0.scenario("negozio") { $0["relazioni"] = ["ordini con clienti"] } },
        // Servono alla scheda da consultare mentre si scrive e, le relazioni, anche alla correzione.
        Danno("manca una relazione", File.scenari, File.archivio("negozio"), id: "negozio") { try $0.scenario("negozio") { try CopiaCorso.elenco($0["relazioni"]).removeObject(at: 0) } },
        Danno("anteprima vuota", File.scenari, File.archivio("negozio"), id: "prodotti") { try $0.tabella("negozio", "prodotti") { $0["anteprima"] = [] as [String] } },
        Danno("regola vuota", File.scenari, id: "negozio") { try $0.scenario("negozio") { $0["regola"] = "" } },
        Danno("significato della tabella vuoto", File.scenari, id: "prodotti") { try $0.tabella("negozio", "prodotti") { $0["significato"] = "" } },
    ]

    @Test("Scenari", arguments: scenari)
    func scenario(_ caso: Danno) throws { try controlla(caso) }

    static let archivi: [Danno] = [
        Danno("archivio vuoto", File.archivio("negozio")) { try $0.scrivi(File.archivio("negozio"), "") },
        Danno("archivio che non è SQLite", File.archivio("negozio")) { try $0.scrivi(File.archivio("negozio"), String(repeating: "non sono un archivio ", count: 400)) },
        Danno("archivio troncato", File.archivio("biblioteca")) { try $0.tronca(File.archivio("biblioteca")) },
        Danno("pagina rovinata", File.archivio("assistenza")) {
            var dati = try Data(contentsOf: $0.url(File.archivio("assistenza")))
            for i in 8_192..<8_292 { dati[i] = 0xAA }
            try $0.scrivi(File.archivio("assistenza"), dati)
        },
        Danno("archivi scambiati", File.archivio("negozio")) { try $0.scrivi(File.archivio("negozio"), Data(contentsOf: $0.url(File.archivio("biblioteca")))) },
        Danno("una riga in meno", File.archivio("negozio"), id: "righe") { try $0.archivio("negozio", "DELETE FROM righe WHERE rowid = 19") },
        Danno("una riga in più", File.archivio("biblioteca"), id: "lettori") { try $0.archivio("biblioteca", "INSERT INTO lettori SELECT 99, 'Zeno', citta FROM lettori LIMIT 1") },
        Danno("una tabella in meno", File.archivio("assistenza")) { try $0.archivio("assistenza", "DROP TABLE interventi") },
        Danno("una tabella in più", File.archivio("assistenza")) { try $0.archivio("assistenza", "CREATE TABLE altra(id)") },
        Danno("una colonna in più", File.archivio("negozio"), id: "clienti") { try $0.archivio("negozio", "ALTER TABLE clienti ADD COLUMN telefono TEXT") },
        Danno("collegamento orfano", File.archivio("negozio")) { try $0.archivio("negozio", "UPDATE ordini SET cliente_id = 999 WHERE id = 12") },
        Danno("vincoli persi", File.archivio("negozio"), id: "prodotti") {
            try $0.archivio("negozio", "CREATE TABLE copia AS SELECT * FROM prodotti; DROP TABLE prodotti; ALTER TABLE copia RENAME TO prodotti")
        },
        Danno("script della variante con un errore", File.scriptVariante("negozio")) { try $0.scrivi(File.scriptVariante("negozio"), "INSERT INTO clientela VALUES(1);") },
        Danno("script della variante che rompe i collegamenti", File.scriptVariante("biblioteca")) {
            try $0.scrivi(File.scriptVariante("biblioteca"), "PRAGMA foreign_keys = OFF; UPDATE prestiti SET libro_id = 999;")
        },
        // La seconda serie coinciderebbe con la prima: ogni risposta giusta verrebbe bocciata.
        Danno("script della variante vuoto", File.scriptVariante("negozio"), File.variante) { try $0.scrivi(File.scriptVariante("negozio"), "") },
        Danno("script della variante a metà", File.scriptVariante("negozio"), File.variante) {
            let testo = try String(contentsOf: $0.url(File.scriptVariante("negozio")), encoding: .utf8).components(separatedBy: ";")
            try $0.scrivi(File.scriptVariante("negozio"), testo.prefix(2).joined(separator: ";") + ";")
        },
    ]

    @Test("Archivi e script della seconda serie", arguments: archivi)
    func archivio(_ caso: Danno) throws { try controlla(caso) }

    @Test("Un archivio vuoto non viene spiegato con la memoria insufficiente")
    func messaggioArchivioVuoto() throws {
        let copia = try CopiaCorso()
        try copia.scrivi(File.archivio("negozio"), "")
        let messaggio = try #require(try copia.problemi()?.first).description
        #expect(!messaggio.localizedCaseInsensitiveContains("memoria"), "l'utente legge: \(messaggio)")
    }

    @Test("Più danni insieme sono elencati tutti")
    func piuDanni() throws {
        let copia = try CopiaCorso()
        try copia.corso("L12") { $0["teoria"] = [] as [String] }
        try copia.radice(File.soluzioni) { $0["E11.3"] = nil }
        try copia.radice(File.variante) { $0["F2"] = nil }
        try copia.archivio("negozio", "DELETE FROM righe WHERE rowid = 19")
        let trovati = Set(try #require(try copia.problemi()).map { "\($0.file) \($0.id ?? "")" })
        #expect(trovati.isSuperset(of: ["\(File.corso) L12", "\(File.soluzioni) E11.3", "\(File.variante) F2", "\(File.archivio("negozio")) righe"]),
                "\(trovati)")
    }
}

// MARK: - Completezza rispetto ai file

@Suite("Importazione: testi e ordine come nei file")
struct CompletezzaImportazioneTests {
    /// Uguali byte per byte. Swift considera uguali anche forme Unicode diverse.
    private func identici(_ a: String?, _ b: Any?) -> Bool { a.map { Array($0.utf8) } == (b as? String).map { Array($0.utf8) } }

    private func identici(_ a: [String], _ b: Any?) -> Bool {
        guard let b = b as? [String], a.count == b.count else { return false }
        return zip(a, b).allSatisfy { identici($0, $1) }
    }

    private func identici(_ voci: [Voce], _ b: Any?) -> Bool {
        guard let b = b as? [[String]], voci.count == b.count else { return false }
        return zip(voci, b).allSatisfy { $1.count == 2 && identici($0.titolo, $1[0]) && identici($0.testo, $1[1]) }
    }

    private static func grezzo(_ file: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: Materiali.cartella.appendingPathComponent(file)))
    }

    private static func oggetto(_ file: String) throws -> [String: Any] { try #require(try grezzo(file) as? [String: Any]) }

    private static func valore(_ grezzo: Any) -> ValoreSQL {
        if grezzo is NSNull { return .nullo }
        if let testo = grezzo as? String { return .testo(testo) }
        let numero = grezzo as! NSNumber
        return CFNumberIsFloatType(numero) ? .reale(numero.doubleValue) : .intero(numero.int64Value)
    }

    private func stesseRighe(_ righe: [[ValoreSQL]], _ grezze: Any?) -> Bool {
        guard let grezze = grezze as? [[Any]], righe.count == grezze.count else { return false }
        return zip(righe, grezze).allSatisfy { riga, g in
            // Anche il tipo dev'essere lo stesso: 23.0 e 23 si mostrano in modo diverso.
            riga == g.map(Self.valore)
        }
    }

    private func stessaTabella(_ tabella: Tabella?, _ grezza: Any?) -> Bool {
        guard let tabella else { return grezza == nil || grezza is NSNull }
        guard let grezza = grezza as? [String: Any] else { return false }
        return identici(tabella.colonne, grezza["colonne"]) && stesseRighe(tabella.righe, grezza["righe"])
            && tabella.righeTotali == tabella.righe.count
    }

    private func stessoEsito(_ esito: EsitoAtteso, _ grezzo: Any?, _ id: String) throws {
        let g = try #require(grezzo as? [String: Any])
        let letture = g["letture"] as? [Any] ?? []
        #expect(esito.letture.count == letture.count, "\(id)")
        for (lettura, grezza) in zip(esito.letture, letture) { #expect(stessaTabella(lettura, grezza), "\(id): letture") }
        #expect(stessaTabella(esito.riscontro, g["riscontro"]), "\(id): riscontro")
        let variazioni = g["variazioni"] as? [String: [String: Any]] ?? [:]
        #expect(Set(esito.variazioni.keys) == Set(variazioni.keys), "\(id): variazioni")
        for (nome, variazione) in esito.variazioni {
            #expect(stesseRighe(variazione.prima, variazioni[nome]?["prima"]) && stesseRighe(variazione.dopo, variazioni[nome]?["dopo"]), "\(id): \(nome)")
        }
        #expect(esito.indici == g["indici"] as? [String: [String]] ?? [:], "\(id): indici")
        let prove = g["prove_vincoli"] as? [[String: Any]] ?? []
        #expect(esito.proveVincoli.count == prove.count, "\(id): prove_vincoli")
        for (prova, grezza) in zip(esito.proveVincoli, prove) {
            #expect(identici(prova.sql, grezza["sql"]) && prova.accettato == grezza["accettato"] as? Bool, "\(id): prove_vincoli")
        }
        #expect(identici(esito.controlloStabile, g["controllo_stabile"]), "\(id): controllo_stabile")
    }

    @Test("I decimali si conservano, i testi non si toccano")
    func decimali() throws {
        func converti(_ testo: String) -> String { String(decoding: DecimaliJSON.conserva(Data(testo.utf8)), as: UTF8.self) }
        #expect(converti(#"{"a":[23.0, -0.5,7,1e3,2.5e-3],"b":"x \" 1.5, 2.0","c 9.5":null}"#)
            == #"{"a":[{"reale":23.0}, {"reale":-0.5},7,1e3,{"reale":2.5e-3}],"b":"x \" 1.5, 2.0","c 9.5":null}"#)
        for rotto in ["", "\"", "\"\\", "[1.5", "-", "[\"a\\"] { #expect(converti(rotto).count >= rotto.count) }
        let ritardi = try #require(Materiali.soluzione("X11").atteso.letture.first)
        #expect(ritardi.righe.map { $0.map(\.descrizione) } == [["3", "23.0"], ["5", "9.0"]])
    }

    @Test("Introduzione, metodo, glossario, diagnosi, criteri e intestazioni")
    func testiGenerali() throws {
        let corso = Materiali.corso.corso, g = try Self.oggetto(File.corso)
        #expect(identici(corso.introduzione, g["introduzione"]) && !corso.introduzione.isEmpty)
        #expect(identici(corso.metodo, g["metodo"]) && !corso.metodo.isEmpty)
        #expect(identici(corso.glossario, g["glossario"]) && !corso.glossario.isEmpty)
        #expect(identici(corso.diagnosi, g["diagnosi"]) && !corso.diagnosi.isEmpty)
        #expect(identici(corso.esame.criteri, (g["esame"] as? [String: Any])?["criteri"]) && !corso.esame.criteri.isEmpty)
        #expect(identici(corso.versione, g["versione"]) && identici(corso.lingua, g["lingua"]) && identici(corso.dialetto, g["dialetto"]))
        #expect(identici(corso.dataRiferimento, g["data_riferimento"]) && corso.dataRiferimento == "2026-03-10")
    }

    /// L'ordine si legge dal testo del file, riga per riga, senza passare dal lettore dell'app.
    @Test("Le fonti sono tutte, nell'ordine del file e con l'indirizzo originale")
    func fonti() throws {
        let testo = try String(contentsOf: Materiali.cartella.appendingPathComponent(File.corso), encoding: .utf8)
        let inizio = try #require(testo.range(of: "\"fonti\": {"))
        let fine = try #require(testo.range(of: "}", range: inizio.upperBound..<testo.endIndex))
        let coppie = testo[inizio.upperBound..<fine.lowerBound].split(separator: "\n").compactMap { riga -> [String]? in
            let parti = riga.components(separatedBy: "\"")
            return parti.count == 5 ? [parti[1], parti[3]] : nil
        }
        #expect(coppie.count > 10)
        #expect(Materiali.corso.corso.fonti.map { [$0.nome, $0.indirizzo.absoluteString] } == coppie)
    }

    @Test("Moduli, lezioni, esercizi, domande, prove ed esame")
    func corsoIntero() throws {
        let corso = Materiali.corso.corso, g = try Self.oggetto(File.corso)
        let moduli = try #require(g["moduli"] as? [[String: Any]])
        #expect(corso.moduli.count == moduli.count)
        for (modulo, gm) in zip(corso.moduli, moduli) {
            #expect(identici(modulo.id, gm["id"]) && identici(modulo.titolo, gm["titolo"]) && identici(modulo.obiettivo, gm["obiettivo"]), "\(modulo.id)")
            let lezioni = try #require(gm["lezioni"] as? [[String: Any]])
            #expect(modulo.lezioni.count == lezioni.count)
            for (lezione, gl) in zip(modulo.lezioni, lezioni) {
                #expect(identici(lezione.id, gl["id"]) && identici(lezione.titolo, gl["titolo"]), "\(lezione.id)")
                #expect(identici(lezione.prerequisito, gl["prerequisito"]), "\(lezione.id): prerequisito")
                #expect(identici(lezione.teoria, gl["teoria"]), "\(lezione.id): teoria")
                #expect(identici(lezione.attenzione, gl["attenzione"]), "\(lezione.id): attenzione")
                let esempio = lezione.esempio, ge = try #require(gl["esempio"] as? [String: Any])
                #expect(identici(esempio.id, ge["id"]) && identici(esempio.database, ge["database"]) && identici(esempio.sql, ge["sql"])
                            && identici(esempio.spiegazione, ge["spiegazione"]) && identici(esempio.controllo, ge["controllo"]), "\(esempio.id)")
                try stessoEsito(esempio.atteso, ge["atteso"], esempio.id)
                let esercizi = try #require(gl["esercizi"] as? [[String: Any]])
                #expect(lezione.esercizi.count == esercizi.count)
                for (e, g) in zip(lezione.esercizi, esercizi) {
                    #expect(identici(e.id, g["id"]) && identici(e.database, g["database"]) && identici(e.consegna, g["consegna"])
                                && identici(e.criterio.rawValue, g["criterio"]) && identici(e.suggerimento, g["suggerimento"]), "\(e.id)")
                }
            }
            let quiz = try #require(gm["quiz"] as? [[String: Any]])
            #expect(modulo.quiz.count == quiz.count)
            for (q, g) in zip(modulo.quiz, quiz) {
                #expect(identici(q.id, g["id"]) && identici(q.domanda, g["domanda"]) && q.opzioni == g["opzioni"] as? [String: String], "\(q.id)")
            }
            try stesseProve(modulo.prova, gm["prova"])
        }
        try stesseProve(corso.esame.prove, (g["esame"] as? [String: Any])?["prove"])
    }

    private func stesseProve(_ prove: [Prova], _ grezze: Any?) throws {
        let grezze = try #require(grezze as? [[String: Any]])
        #expect(prove.count == grezze.count)
        for (p, g) in zip(prove, grezze) {
            #expect(identici(p.id, g["id"]) && identici(p.database, g["database"]) && identici(p.consegna, g["consegna"])
                        && identici(p.criterio.rawValue, g["criterio"]) && identici(p.ripasso, g["ripasso"]), "\(p.id)")
        }
    }

    @Test("Scenari: tabelle, campi, relazioni, anteprime e regole")
    func scenari() throws {
        let grezzi = try #require(try Self.grezzo(File.scenari) as? [[String: Any]])
        #expect(Materiali.corso.scenari.count == grezzi.count)
        for (scenario, g) in zip(Materiali.corso.scenari, grezzi) {
            #expect(identici(scenario.database, g["database"]) && identici(scenario.titolo, g["titolo"]) && identici(scenario.scenario, g["scenario"])
                        && identici(scenario.regola, g["regola"]) && identici(scenario.relazioni, g["relazioni"]), "\(scenario.database)")
            #expect(scenario.legami.count == scenario.relazioni.count)
            let tabelle = try #require(g["tabelle"] as? [[String: Any]])
            #expect(scenario.tabelle.count == tabelle.count)
            for (t, g) in zip(scenario.tabelle, tabelle) {
                #expect(identici(t.nome, g["nome"]) && identici(t.significato, g["significato"]) && t.numero == g["numero"] as? Int
                            && identici(t.campi, g["campi"]) && identici(t.definizione, g["definizione"]) && stesseRighe(t.anteprima, g["anteprima"]), "\(t.nome)")
            }
        }
        let prodotti = try #require(Materiali.corso.scenario("negozio")?.tabella("prodotti"))
        #expect(prodotti.anteprima.count >= 3, "l'introduzione affianca le prime tre righe di prodotti")
    }

    @Test("Le relazioni descritte sono le chiavi esterne reali degli archivi")
    func relazioniReali() throws {
        for scenario in Materiali.corso.scenari {
            let sessione = try Materiali.sessione(scenario.database)
            let reali = try scenario.tabelle.flatMap { tabella in
                try sessione.leggiFidato("PRAGMA foreign_key_list(\(tabella.nome))").righe.map {
                    Legame(daTabella: tabella.nome, daColonna: $0[3].descrizione, aTabella: $0[2].descrizione, aColonna: $0[4].descrizione)
                }
            }
            #expect(Set(reali) == Set(scenario.legami), "\(scenario.database)")
        }
    }

    @Test("Soluzioni, chiavi dei quiz ed esiti delle due serie")
    func chiavi() throws {
        let g = try Self.oggetto(File.soluzioni), chiavi = Materiali.corso.chiavi
        #expect(Set(g.keys) == Set(chiavi.soluzioni.keys).union(chiavi.quiz.keys) && g.count == 184)
        for (id, s) in chiavi.soluzioni {
            let voce = try #require(g[id] as? [String: Any])
            #expect(identici(s.id, voce["id"]) && identici(s.database, voce["database"]) && identici(s.sql, voce["sql"])
                        && identici(s.spiegazione, voce["spiegazione"]) && identici(s.controllo, voce["controllo"]), "\(id)")
            try stessoEsito(s.atteso, voce["atteso"], id)
        }
        for (id, q) in chiavi.quiz {
            let voce = try #require(g[id] as? [String: Any])
            #expect(identici(q.id, voce["id"]) && identici(q.corretta, voce["corretta"]) && identici(q.testo, voce["testo"])
                        && identici(q.spiegazione, voce["spiegazione"]) && identici(q.ripasso, voce["ripasso"]), "\(id)")
        }
        let variante = try Self.oggetto(File.variante)
        #expect(Set(variante.keys) == Set(chiavi.variante.keys) && variante.count == 152)
        for (id, esito) in chiavi.variante { try stessoEsito(esito, variante[id], "\(id) variante") }
    }

    @Test("Punteggi, soglie e ripassi")
    func valutazione() throws {
        let v = Materiali.corso.valutazione, g = try Self.oggetto(File.valutazione)
        let l = try #require(g["lezione"] as? [String: Any]), m = try #require(g["modulo"] as? [String: Any]), e = try #require(g["esame"] as? [String: Any])
        #expect(v.lezione.esercizi == l["esercizi"] as? Int && v.lezione.autonomiMinimi == l["autonomi_minimi"] as? Int && identici(v.lezione.recupero, l["recupero"]))
        #expect([v.modulo.quiz, v.modulo.puntiPerQuiz, v.modulo.prove, v.modulo.puntiPerProva, v.modulo.minimoPerProva, v.modulo.soglia, v.modulo.massimo]
                    == ["quiz", "punti_per_quiz", "prove", "punti_per_prova", "minimo_per_prova", "soglia", "massimo"].map { m[$0] as? Int ?? -1 })
        #expect([v.esame.compiti, v.esame.puntiPerCompito, v.esame.massimo, v.esame.soglia] == ["compiti", "punti_per_compito", "massimo", "soglia"].map { e[$0] as? Int ?? -1 })
        #expect(v.esame.minimi == e["minimi"] as? [String: Int] && identici(v.esame.rollbackObbligatorio, e["rollback_obbligatorio"]))
        #expect(identici(v.modulo.criteri, m["criteri"]) && identici(v.esame.criteri, e["criteri"]) && identici(v.modificaEstranea, g["modifica_estranea"]))
        #expect(v.ripasso == g["ripasso"] as? [String: String] && v.controlliEsame == g["controlli_esame"] as? [String: String])
        // I valori dichiarati nella specifica.
        #expect(v.lezione.autonomiMinimi == 2 && v.modulo.soglia == 8 && v.modulo.massimo == 10 && v.modulo.minimoPerProva == 2)
        #expect(v.esame.soglia == 32 && v.esame.massimo == 40 && v.esame.minimi == ["F4": 3, "F6": 3] && v.esame.rollbackObbligatorio == "F6")
    }

    struct Chiavi: Sendable, CustomTestStringConvertible {
        let json: String
        let percorso: [String]
        let attese: [String]
        var testDescription: String { json }
    }

    @Test("Il lettore dell'ordine riconosce chiavi, ripetizioni e testi che sembrano chiavi", arguments: [
        Chiavi(json: #"{"z":1,"a":2,"m":3}"#, percorso: [], attese: ["z", "a", "m"]),
        Chiavi(json: #"{"a":1,"b":2,"a":3}"#, percorso: [], attese: ["a", "b", "a"]),
        Chiavi(json: #"{"x":{"b":1,"a":{"c":2}},"y":{"d":3}}"#, percorso: ["x"], attese: ["b", "a"]),
        Chiavi(json: #"{"x":{"b":1,"a":{"c":2}},"y":{"d":3}}"#, percorso: ["x", "a"], attese: ["c"]),
        Chiavi(json: #"{"x":[{"b":1},{"b":2}],"y":0}"#, percorso: ["x"], attese: []),
        Chiavi(json: #"{"a":"\"b\": {","c\"d":1,"e":"}"}"#, percorso: [], attese: ["a", "c\"d", "e"]),
        Chiavi(json: #"{"perch\u00e9":1,"città":2,"🎉":3}"#, percorso: [], attese: ["perché", "città", "🎉"]),
        Chiavi(json: "{ \"a\" \n:\t1 ,\r\n \"b\":[\"c\",\"d\"] }", percorso: [], attese: ["a", "b"]),
        Chiavi(json: "{}", percorso: [], attese: []),
        Chiavi(json: "", percorso: [], attese: []),
        Chiavi(json: #"{"a":"\\"#, percorso: [], attese: ["a"]),
    ])
    func ordineDelleChiavi(_ caso: Chiavi) {
        #expect(OrdineChiavi.leggi(Data(caso.json.utf8), percorso: caso.percorso) == caso.attese)
    }
}

// MARK: - Reimportazione

@Suite("Importazione: ripeterla non cambia nulla")
struct ReimportazioneTests {
    @Test("Reimportare la stessa versione dà gli stessi contenuti senza duplicati")
    func stessiContenuti() throws {
        let copia = try CopiaCorso()
        let prima = Materiali.corso
        for _ in 1...3 {
            let ora = try CaricatoreCorso.carica(da: copia.cartella)
            #expect(ora.corso == prima.corso && ora.scenari == prima.scenari && ora.valutazione == prima.valutazione)
            #expect(ora.riepilogo == prima.riepilogo && ora.attivitaSQL == prima.attivitaSQL)
            #expect(ora.chiavi.soluzioni == prima.chiavi.soluzioni && ora.chiavi.quiz == prima.chiavi.quiz && ora.chiavi.variante == prima.chiavi.variante)
            let elenchi: [[String]] = [
                ora.corso.moduli.map(\.id), ora.corso.lezioni.map(\.id), ora.attivitaSQL.map(\.id),
                ora.corso.moduli.flatMap(\.quiz).map(\.id), ora.corso.fonti.map(\.nome), ora.scenari.map(\.database),
            ]
            #expect(elenchi.map { Set($0).count } == elenchi.map(\.count))
        }
    }

    @Test("Reimportare conserva progressi, bozze e tentativi")
    func progressiConservati() throws {
        let copia = try CopiaCorso()
        let cartella = copia.cartella.deletingLastPathComponent().appendingPathComponent("progressi", isDirectory: true)
        let primo = try CaricatoreCorso.carica(da: copia.cartella)
        var progressi = Progressi(versioneCorso: primo.corso.versione)
        progressi.introduzioneLetta = Date()
        for (id, sql) in [("E01.1", "SELECT nome FROM prodotti"), ("E01.1", "SELECT id FROM prodotti")] {
            let esito = try Correttore(primo).valuta(id, risposta: sql)
            progressi.esercizi[id, default: ProgressoEsercizio()].registra(esito, sql: sql)
        }
        progressi.esercizi["E02.1", default: ProgressoEsercizio()].bozza = "SELECT -- da finire"
        try ArchivioProgressi(cartella: cartella, versione: primo.corso.versione).salva(progressi)

        for _ in 1...2 {
            let nuovo = try CaricatoreCorso.carica(da: copia.cartella)
            let (letti, provenienza) = ArchivioProgressi(cartella: cartella, versione: nuovo.corso.versione).carica()
            #expect(provenienza == .ripreso)
            #expect(letti.esercizi["E01.1"]?.tentativi == 2 && letti.esercizi["E02.1"]?.bozza == "SELECT -- da finire")
            #expect(letti.introduzioneLetta != nil && Set(letti.esercizi.keys) == ["E01.1", "E02.1"])
            try ArchivioProgressi(cartella: cartella, versione: nuovo.corso.versione).salva(letti)
        }
    }

    @Test("L'importazione non scrive nella cartella del corso, neppure accanto agli archivi")
    func soloLettura() throws {
        let copia = try CopiaCorso(nome: "Corso SQL – perché 🎉")
        func impronte() throws -> [String: String] {
            var esito: [String: String] = [:]
            for case let file as URL in FileManager.default.enumerator(at: copia.cartella, includingPropertiesForKeys: nil)! where !file.hasDirectoryPath {
                esito[file.lastPathComponent] = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
            }
            return esito
        }
        let prima = try impronte()
        let cartelle = ["", "contenuti", "dati", "verifica"].map { copia.cartella.appendingPathComponent($0).path }
        for percorso in cartelle { try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: percorso) }
        defer { for percorso in cartelle { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: percorso) } }

        let corso = try CaricatoreCorso.carica(da: copia.cartella)
        _ = try Correttore(corso).valuta("E27.1", risposta: Materiali.soluzione("E27.1").sql)
        #expect(try impronte() == prima)
    }

    @Test("I file di consultazione accanto ai dati non vengono importati una seconda volta")
    func fileEstranei() throws {
        let copia = try CopiaCorso()
        for nome in ["Manuale_SQL.html", "Lezioni_SQL.html", "SQL_da_zero.docx", "contenuti/corso copia.json", "contenuti/.DS_Store", "dati/negozio copia.sqlite"] {
            try copia.scrivi(nome, "contenuto da ignorare")
        }
        let corso = try CaricatoreCorso.carica(da: copia.cartella)
        #expect(corso.riepilogo == Materiali.corso.riepilogo && corso.corso == Materiali.corso.corso)
    }
}
