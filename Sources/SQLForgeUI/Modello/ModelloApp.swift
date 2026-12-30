import AppKit
import Combine
import SQLForgeCore
import SwiftUI

/// Lo stato dell'app: contenuti, progressi, appunti e navigazione.
@MainActor
public final class ModelloApp: ObservableObject {
    /// Il corso pronto all'uso, con gli strumenti per correggerlo.
    struct Corso {
        let materiale: MaterialeCorso
        let correttore: Correttore
        let revisore: Revisore
        let spiegatore: SpiegatoreErrori
        let cartella: URL

        init(_ materiale: MaterialeCorso, cartella: URL) {
            self.materiale = materiale
            self.cartella = cartella
            correttore = Correttore(materiale)
            revisore = Revisore(materiale, correttore: correttore)
            spiegatore = SpiegatoreErrori(materiale)
        }

        var contenuti: SQLForgeCore.Corso { materiale.corso }
        var regole: Valutazione { materiale.valutazione }
    }

    enum Fase {
        case pronto(Corso)
        /// I materiali non superano i controlli: l'app mostra la diagnosi invece del corso.
        case bloccato(String)
    }

    let fase: Fase
    private(set) var progressi: Progressi
    private(set) var appunti: [Appunto]
    @Published private(set) var destinazione: Destinazione
    /// Avvisi da mostrare all'utente, per esempio un file di progressi recuperato.
    @Published var avviso: String?
    /// Il pannello a destra con schede dei dati e appunti. Nel simulatore ha una scelta a parte e parte
    /// chiuso, perché lì la struttura dell'archivio è già a sinistra.
    var pannelloAperto: Bool {
        get { destinazione == .simulatore ? pannelloSimulatore : pannelloStudio }
        set {
            if destinazione == .simulatore { pannelloSimulatore = newValue } else { pannelloStudio = newValue }
        }
    }
    @Published private var pannelloStudio = UserDefaults.standard.object(forKey: "pannelloAperto") as? Bool ?? true {
        didSet { UserDefaults.standard.set(pannelloStudio, forKey: "pannelloAperto") }
    }
    @Published private var pannelloSimulatore = UserDefaults.standard.bool(forKey: "pannelloSimulatore") {
        didSet { UserDefaults.standard.set(pannelloSimulatore, forKey: "pannelloSimulatore") }
    }
    enum SchedaPannello: String { case dati, appunti }
    @Published var schedaPannello = SchedaPannello.dati
    /// L'archivio mostrato nel pannello: segue l'attività su cui si lavora.
    @Published var archivioInVista = "negozio"
    /// L'appunto aperto nella sezione Appunti.
    @Published var appuntoAperto: UUID?
    /// Il punto della lezione da portare in vista appena si apre.
    @Published var puntoRichiesto: String?
    /// L'area di lavoro usata per ultima: a lei si riferiscono i comandi del menu.
    @Published var areaAttiva: AreaLavoro?
    /// Il foglio «Controllo dell'installazione».
    @Published var controlloAperto = false
    /// Un documento pronto da stampare, che apre l'anteprima.
    @Published var documento: DocumentoStampa?
    /// La lezione da proporre aprendo la pagina di stampa.
    var lezioneDaStampare: String?

    private(set) lazy var simulatore = creaSimulatore()

    private var indietro: [Destinazione] = []
    private var avanti: [Destinazione] = []
    private let archivioProgressi: ArchivioProgressi
    private let archivioAppunti: ArchivioAppunti
    private var salvataggio: DispatchWorkItem?
    private var aggiornamentoElenco: DispatchWorkItem?
    private let coda = DispatchQueue(label: "sqlforge.salvataggio", qos: .utility)

    /// - Parameters:
    ///   - materiali: la cartella Corso_SQL. Nell'app è dentro il pacchetto.
    ///   - dati: dove salvare progressi e appunti.
    public init(materiali: URL?, dati: URL) {
        var versione = "sconosciuta"
        if let materiali {
            do {
                let materiale = try CaricatoreCorso.carica(da: materiali)
                versione = materiale.corso.versione
                fase = .pronto(Corso(materiale, cartella: materiali))
            } catch {
                fase = .bloccato(error.localizedDescription)
            }
        } else {
            fase = .bloccato("La cartella Corso_SQL non è nel pacchetto dell’app. Reinstalla SQLForge.")
        }

        archivioProgressi = ArchivioProgressi(cartella: dati, versione: versione)
        archivioAppunti = ArchivioAppunti(cartella: dati)
        let (letti, provenienza) = archivioProgressi.carica()
        progressi = letti
        let (note, danneggiati) = archivioAppunti.carica()
        appunti = note.sorted { $0.modificato > $1.modificato }
        destinazione = letti.primaVolta ? .inizio
            : letti.ultimaSchermata.flatMap(Destinazione.init(codice:)) ?? .inizio

        switch provenienza {
        case .nuovo, .ripreso: break
        case .recuperato(let file):
            avviso = "Il file dei progressi era danneggiato. Ho ripreso la copia della sessione precedente "
                + "e conservato l’originale in \(file.lastPathComponent)."
        case .ricominciato(let file):
            avviso = "Il file dei progressi era danneggiato e non c’era una copia valida. "
                + "L’originale è conservato in \(file.lastPathComponent)."
        case .piuRecente(let file):
            avviso = "I tuoi progressi sono stati salvati da una versione più recente di SQLForge, che questa non sa leggere. "
                + "Sono al sicuro in \(file.lastPathComponent). Aggiorna l’app e importali dalle Impostazioni."
        }
        if let danneggiati {
            let altro = "Il file degli appunti era danneggiato. L’originale è conservato in \(danneggiati.lastPathComponent)."
            avviso = [avviso, altro].compactMap { $0 }.joined(separator: "\n\n")
        }
        if case .lezione(let id) = destinazione {
            // Si riprende dal punto della lezione in cui si era rimasti.
            if corso?.contenuti.lezione(id) == nil { destinazione = .inizio } else { puntoRichiesto = letti.puntoLezione[id] }
        }
        if case .verifica(let id) = destinazione, corso?.contenuti.modulo(id) == nil { destinazione = .inizio }
    }

    /// Il modello dell'app installata.
    public static func predefinito() -> ModelloApp {
        let ambiente = ProcessInfo.processInfo.environment
        let dati = ambiente["SQLFORGE_DATI"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? (try? ArchivioProgressi.cartellaPredefinita())
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("SQLForge")
        return ModelloApp(materiali: cartellaMateriali, dati: dati)
    }

    /// I materiali dentro il pacchetto. La variabile d'ambiente serve solo durante lo sviluppo.
    public nonisolated static var cartellaMateriali: URL? {
        let candidate = [
            Bundle.main.resourceURL?.appendingPathComponent("Corso_SQL", isDirectory: true),
            ProcessInfo.processInfo.environment["SQLFORGE_CORSO"].map { URL(fileURLWithPath: $0, isDirectory: true) },
        ]
        return candidate.compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("contenuti/corso.json").path)
        }
    }

    var cartellaDati: URL { archivioProgressi.cartella }

    var corso: Corso? {
        if case .pronto(let corso) = fase { return corso }
        return nil
    }

    // MARK: Navigazione

    var puoTornareIndietro: Bool { !indietro.isEmpty }
    var puoAndareAvanti: Bool { !avanti.isEmpty }

    func vai(_ nuova: Destinazione, punto: String? = nil) {
        puntoRichiesto = punto
        guard nuova != destinazione else { return }
        indietro.append(destinazione)
        avanti.removeAll()
        apri(nuova)
    }

    func tornaIndietro() {
        guard let precedente = indietro.popLast() else { return }
        avanti.append(destinazione)
        apri(precedente)
    }

    func vaiAvanti() {
        guard let successiva = avanti.popLast() else { return }
        indietro.append(destinazione)
        apri(successiva)
    }

    private func apri(_ nuova: Destinazione) {
        areaAttiva = nuova == .simulatore ? simulatore : nil
        destinazione = nuova
        aggiorna { progressi in
            progressi.ultimaSchermata = nuova.codice
            if case .lezione(let id) = nuova { progressi.lezioniAperte[id] = Date() }
        }
    }

    // MARK: Progressi

    /// Cambia i progressi e li salva poco dopo.
    /// - Parameter silenzioso: per le bozze, che non richiedono di ridisegnare le altre viste.
    func aggiorna(silenzioso: Bool = false, _ modifica: (inout Progressi) -> Void) {
        if !silenzioso { objectWillChange.send() }
        modifica(&progressi)
        pianificaSalvataggio()
    }

    func aggiornaEsercizio(_ id: String, silenzioso: Bool = false, _ modifica: (inout ProgressoEsercizio) -> Void) {
        aggiorna(silenzioso: silenzioso) { progressi in
            var esercizio = progressi.esercizio(id)
            modifica(&esercizio)
            progressi.esercizi[id] = esercizio
        }
    }

    func aggiornaVerifica(_ id: String, silenzioso: Bool = false, _ modifica: (inout ProgressoVerifica) -> Void) {
        aggiorna(silenzioso: silenzioso) { progressi in
            var verifica = progressi.verifiche[id] ?? ProgressoVerifica()
            modifica(&verifica)
            progressi.verifiche[id] = verifica
        }
    }

    func stato(_ lezione: Lezione) -> StatoLezione {
        guard let corso else { return .daIniziare }
        return progressi.stato(di: lezione, regole: corso.regole.lezione)
    }

    /// Ricorda fin dove si è arrivati nella lezione.
    func segnaPunto(_ lezione: String, _ punto: String) {
        guard progressi.puntoLezione[lezione] != punto else { return }
        aggiorna(silenzioso: true) { $0.puntoLezione[lezione] = punto }
    }

    /// Il consiglio del corso per quando una query non trova righe.
    var risultatoVuoto: Voce? { corso?.contenuti.diagnosi.first { $0.titolo == "Risultato vuoto" } }

    private func pianificaSalvataggio() {
        salvataggio?.cancel()
        let lavoro = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.salva() }
        }
        salvataggio = lavoro
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: lavoro)
    }

    private func salva() {
        let progressi = progressi, appunti = appunti
        let archivioProgressi = archivioProgressi, archivioAppunti = archivioAppunti
        coda.async { [weak self] in
            do {
                try archivioProgressi.salva(progressi)
                try archivioAppunti.salva(appunti)
            } catch {
                let motivo = error.localizedDescription
                Task { @MainActor in self?.avviso = "Non riesco a salvare i progressi: \(motivo)" }
            }
        }
    }

    /// Salva senza aspettare. Va chiamato prima di chiudere l'app.
    public func salvaSubito() {
        salvataggio?.cancel()
        salva()
        coda.sync {}
    }

    /// Prima di sostituire i progressi ne mette da parte una copia, che si può reimportare.
    private func conservaCopia() {
        guard !progressi.primaVolta else { return }
        let istante = Date().formatted(.iso8601.timeZone(separator: .omitted).time(includingFractionalSeconds: false))
        let nome = "copia dei progressi \(istante.filter { !":Z".contains($0) }).json"
        try? archivioProgressi.esporta(progressi, in: cartellaDati.appendingPathComponent(nome))
    }

    func azzeraProgressi() {
        guard let corso else { return }
        conservaCopia()
        aggiorna { $0 = Progressi(versioneCorso: corso.contenuti.versione) }
        simulatore = creaSimulatore()
        indietro.removeAll()
        avanti.removeAll()
        apri(.inizio)
        aggiorna { $0.lezioniAperte = [:] }
    }

    func esporta(in file: URL) throws { try archivioProgressi.esporta(progressi, in: file) }

    func importa(da file: URL) throws {
        let letti = try archivioProgressi.importa(da: file)
        conservaCopia()
        aggiorna { $0 = letti }
        simulatore = creaSimulatore()
        apri(.inizio)
    }

    // MARK: Appunti

    @discardableResult
    func nuovoAppunto(titolo: String, lezione: String? = nil, contenuto: NSAttributedString? = nil) -> UUID {
        var appunto = Appunto(titolo: titolo, lezione: lezione)
        if let contenuto {
            appunto.rtf = contenuto.rtf ?? Data()
            appunto.testo = contenuto.string
        }
        objectWillChange.send()
        appunti.insert(appunto, at: 0)
        pianificaSalvataggio()
        return appunto.id
    }

    func aggiornaAppunto(_ id: UUID, _ modifica: (inout Appunto) -> Void) {
        guard let indice = appunti.firstIndex(where: { $0.id == id }) else { return }
        objectWillChange.send()
        modifica(&appunti[indice])
        appunti[indice].modificato = Date()
        pianificaSalvataggio()
    }

    /// Registra ciò che si sta scrivendo senza ridisegnare a ogni tasto: l'elenco si aggiorna
    /// alla prima pausa.
    func scriviAppunto(_ id: UUID, rtf: Data, testo: String) {
        guard let indice = appunti.firstIndex(where: { $0.id == id }) else { return }
        appunti[indice].rtf = rtf
        appunti[indice].testo = testo
        appunti[indice].modificato = Date()
        pianificaSalvataggio()
        aggiornamentoElenco?.cancel()
        let lavoro = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.objectWillChange.send() } }
        aggiornamentoElenco = lavoro
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: lavoro)
    }

    func eliminaAppunto(_ id: UUID) {
        objectWillChange.send()
        appunti.removeAll { $0.id == id }
        if appuntoAperto == id { appuntoAperto = nil }
        pianificaSalvataggio()
    }

    func appunto(dellaLezione id: String) -> Appunto? { appunti.first { $0.lezione == id } }

    /// Apre nel pannello l'appunto della lezione, creandolo se manca.
    func apriAppuntoLezione(_ lezione: Lezione) {
        if appunto(dellaLezione: lezione.id) == nil { nuovoAppunto(titolo: lezione.titolo, lezione: lezione.id) }
        schedaPannello = .appunti
        pannelloAperto = true
    }

    /// Aggiunge SQL e risultato agli appunti della lezione, oppure a un appunto generale.
    func salvaNegliAppunti(sql: String, tabella: Tabella?, titolo: String, consegna: String? = nil, lezione: String?) {
        let blocco = FormatoAppunti.estratto(titolo: titolo, consegna: consegna, sql: sql, tabella: tabella)
        let esistente = lezione.flatMap(appunto(dellaLezione:))
            ?? (lezione == nil ? appunti.first { $0.titolo == "Prove nel simulatore" } : nil)
        if let esistente {
            aggiornaAppunto(esistente.id) { appunto in
                let testo = NSMutableAttributedString(attributedString: appunto.contenuto)
                if testo.length > 0 { testo.append(NSAttributedString(string: "\n\n", attributes: FormatoAppunti.corpo)) }
                testo.append(blocco)
                appunto.rtf = testo.rtf ?? appunto.rtf
                appunto.testo = testo.string
            }
        } else {
            let nome = lezione.flatMap { corso?.contenuti.lezione($0)?.titolo } ?? "Prove nel simulatore"
            nuovoAppunto(titolo: nome, lezione: lezione, contenuto: blocco)
        }
    }

    // MARK: Stampa

    func stampa(_ componi: (CompositoreStampa) -> DocumentoStampa) {
        guard let compositore = CompositoreStampa(self) else { return }
        documento = componi(compositore)
    }

    /// Stampa ciò che si sta guardando.
    func stampaAttuale() {
        guard let corso else { return }
        switch destinazione {
        case .lezione(let id):
            lezioneDaStampare = id
            vai(.stampa)
        case .verifica(let id):
            guard let modulo = corso.contenuti.modulo(id) else { return }
            let progresso = progressi.verifiche[id]
            if progresso?.foglio == nil, let consegna = progresso?.ultima { stampa { $0.revisione(consegna) } }
            else { stampa { $0.fogliProve([modulo]) } }
        case .esame:
            let progresso = progressi.verifiche[Revisore.esame]
            if progresso?.foglio == nil, let consegna = progresso?.ultima { stampa { $0.revisione(consegna) } }
            else { stampa { $0.fogliEsame() } }
        case .appunti where appunti.contains { $0.id == appuntoAperto }:
            stampa { $0.appunti(appunti.filter { $0.id == appuntoAperto }) }
        case .schede:
            if let scenario = corso.materiale.scenario(archivioInVista) { stampa { $0.schede([scenario]) } }
        case .simulatore where simulatore.testoEseguito != nil:
            stampa { $0.risultato(titolo: "Prova nel simulatore", scenario: simulatore.scenario,
                                  sql: simulatore.testoEseguito ?? "", esecuzione: simulatore.esecuzione) }
        default: vai(.stampa)
        }
    }

    // MARK: Simulatore

    private func creaSimulatore() -> AreaLavoro {
        let stato = progressi.simulatore
        return AreaLavoro(
            id: "simulatore", database: stato.archivio, serie: stato.serie, politica: .laboratorio,
            limiti: .simulatore, testo: stato.bozze[stato.archivio] ?? "", corso: corso
        ) { [weak self] testo in
            self?.aggiorna(silenzioso: true) { $0.simulatore.bozze[$0.simulatore.archivio] = testo }
        }
    }
}

extension NSAttributedString {
    var rtf: Data? {
        try? data(from: NSRange(location: 0, length: length),
                  documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }
}

extension Appunto {
    var contenuto: NSAttributedString {
        (try? NSAttributedString(data: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                 documentAttributes: nil))
            ?? NSAttributedString(string: testo, attributes: FormatoAppunti.corpo)
    }
}
