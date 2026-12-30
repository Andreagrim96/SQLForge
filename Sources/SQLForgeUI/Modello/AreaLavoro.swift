import AppKit
import SQLForgeCore

/// Una parte del testo dell'editor e il punto in cui comincia, contato come fa `NSTextView`.
struct Brano: Equatable {
    let testo: String
    var inizio = 0
}

/// Un editor con la propria copia dell'archivio.
///
/// «Esegui» lavora sempre sulla stessa copia, così si possono provare più comandi di seguito.
/// «Ripristina» ne crea una nuova e non tocca né il testo né i progressi.
@MainActor
final class AreaLavoro: ObservableObject, Identifiable {
    let id: String
    let politica: PoliticaSQL
    let limiti: LimitiEsecuzione

    @Published private(set) var database: String?
    @Published private(set) var serie: SerieDati
    @Published var testo: String {
        didSet {
            guard testo != oldValue else { return }
            quandoCambia(testo)
        }
    }
    /// La parte selezionata nell'editor, se non è vuota.
    @Published var selezione: Brano?
    @Published private(set) var inCorso = false
    @Published private(set) var esecuzione: EsitoEsecuzione?
    @Published private(set) var errore: SpiegazioneErrore?
    /// L'esito del controllo successivo di un esempio.
    @Published private(set) var esitoControllo: EsitoEsecuzione?
    @Published private(set) var erroreControllo: SpiegazioneErrore?
    @Published private(set) var transazioneAperta = false
    /// Cambia ogni volta che la copia può essere diversa, per aggiornare la scheda.
    @Published private(set) var revisione = 0
    /// Ciò a cui si riferisce l'ultimo risultato: tutto il testo o la parte selezionata.
    @Published private(set) var eseguito: Brano?
    private var eseguitaParte = false

    /// Le azioni della scheda che ospita l'editor, richiamate anche dai menu.
    var azioneEsegui: (() -> Void)?
    var azioneVerifica: (() -> Void)?
    /// L'editor a video, per inserire un nome nel punto in cui si sta scrivendo.
    weak var vistaTesto: NSTextView?

    private let corso: ModelloApp.Corso?
    private let quandoCambia: (String) -> Void
    private var sessione: SessioneSQL?
    private var ultimaStruttura: [OggettoArchivio] = []

    init(id: String, database: String?, serie: SerieDati = .iniziale, politica: PoliticaSQL,
         limiti: LimitiEsecuzione = .attivita, testo: String = "", corso: ModelloApp.Corso?,
         quandoCambia: @escaping (String) -> Void = { _ in }) {
        self.id = id
        self.database = database
        self.serie = serie
        self.politica = politica
        self.limiti = limiti
        self.testo = testo
        self.corso = corso
        self.quandoCambia = quandoCambia
    }

    var scenario: Scenario? { database.flatMap { corso?.materiale.scenario($0) } }
    var haTesto: Bool { !testo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Vero se la copia attuale può essere diversa dai dati iniziali o c'è un risultato a video.
    @Published private(set) var usata = false

    var testoEseguito: String? { eseguito?.testo }

    /// Vero se il risultato a video viene da un comando che nell'editor non c'è più. Di una selezione
    /// conta che ci sia ancora quel brano, altrimenti il testo dev'essere lo stesso.
    var superato: Bool {
        guard let testoEseguito else { return false }
        if eseguitaParte { return !testo.contains(testoEseguito) }
        return testo.trimmingCharacters(in: .whitespacesAndNewlines)
            != testoEseguito.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Vero se chi studia ha l'editor davanti agli occhi.
    var inVista: Bool { vistaTesto.map { $0.window != nil && !$0.visibleRect.isEmpty } ?? false }

    /// L'ultima lettura del risultato mostrato.
    var ultimaLettura: Tabella? { esecuzione?.istruzioni.last { $0.tabella != nil }?.tabella }

    private func apriSessione() throws -> SessioneSQL {
        if let sessione { return sessione }
        guard let corso else { throw ErroreMotore(messaggio: "I materiali del corso non sono disponibili.") }
        let nuova = try database.map {
            try corso.materiale.archivi.nuovaSessione(database: $0, serie: serie, politica: politica, limiti: limiti)
        } ?? corso.materiale.archivi.sessioneVuota(limiti: limiti)
        sessione = nuova
        return nuova
    }

    /// Esegue il testo, o solo la parte selezionata, sulla copia attuale.
    /// - Parameter ricomincia: parte da una copia nuova, come per gli esempi.
    func esegui(ricomincia: Bool = false, alTermine: ((EsitoEsecuzione) -> Void)? = nil) {
        guard !inCorso, haTesto else { return }
        if ricomincia { sessione = nil }
        let brano = selezione ?? Brano(testo: testo), parte = selezione != nil
        let righePrima = testo.utf16.prefix(brano.inizio).filter { $0 == 10 }.count
        let sessione: SessioneSQL
        do {
            sessione = try apriSessione()
        } catch {
            errore = SpiegazioneErrore.interno(error.localizedDescription)
            return
        }
        inCorso = true
        usata = true
        errore = nil
        esitoControllo = nil
        erroreControllo = nil
        sessione.annuncia()
        Task {
            let esito = await inSottofondo { sessione.esegui(brano.testo) }
            // Nel frattempo la copia può essere stata ripristinata: quel risultato non serve più, ma
            // ora si può leggere la struttura della copia nuova.
            guard self.sessione === sessione else {
                inCorso = false
                revisione += 1
                return
            }
            esecuzione = esito
            eseguito = brano
            eseguitaParte = parte
            transazioneAperta = esito.transazioneAperta
            errore = esito.errore.flatMap {
                corso?.spiegatore.spiega($0, sql: brano.testo, database: database, righePrima: righePrima)
            }
            inCorso = false
            revisione += 1
            alTermine?(esito)
        }
    }

    /// Esegue un comando di controllo sulla stessa copia, dopo quello dell'utente.
    func eseguiControllo(_ sql: String) {
        guard !inCorso, let sessione else { return }
        inCorso = true
        sessione.annuncia()
        Task {
            let esito = await inSottofondo { sessione.esegui(sql) }
            inCorso = false
            revisione += 1
            guard self.sessione === sessione else { return }
            esitoControllo = esito
            erroreControllo = esito.errore.flatMap { corso?.spiegatore.spiega($0, sql: sql, database: database) }
        }
    }

    func interrompi() { sessione?.interrompi() }

    /// La scheda non è più a video: ferma la query e scioglie i riferimenti alla vista.
    func congeda() {
        interrompi()
        azioneEsegui = nil
        azioneVerifica = nil
    }

    /// Riparte dai dati iniziali. Il testo resta nell'editor.
    func ripristina() {
        sessione?.interrompi()
        sessione = nil
        usata = false
        pulisciRisultati()
        transazioneAperta = false
        revisione += 1
    }

    func cambia(database: String?, serie: SerieDati, testo: String? = nil) {
        self.database = database
        self.serie = serie
        ultimaStruttura = []
        ripristina()
        if let testo { mostra(testo) }
    }

    /// Passa a un altro testo, che non è una modifica di quello di prima: ⌘Z non deve riportarlo.
    private func mostra(_ nuovo: String) {
        testo = nuovo
        guard let vistaTesto, vistaTesto.string != nuovo else { return }
        vistaTesto.string = nuovo
        vistaTesto.undoManager?.removeAllActions()
        vistaTesto.didChangeText()
    }

    /// Tabelle e viste presenti ora nella copia. Durante una query sono quelle di prima.
    func struttura() -> [OggettoArchivio] {
        guard !inCorso else { return ultimaStruttura }
        ultimaStruttura = (try? apriSessione().struttura()) ?? []
        return ultimaStruttura
    }

    /// Va a capo prima di ogni clausola, senza cambiare il significato del testo.
    func impagina() {
        guard haTesto, !inCorso else { return }
        sostituisci(FormattatoreSQL.formatta(testo))
    }

    /// Cambia tutto il testo passando dall'editor, così ⌘Z riporta quello di prima.
    func sostituisci(_ nuovo: String) {
        guard let vistaTesto, vistaTesto.window != nil else { testo = nuovo; return }
        // Altrimenti la sostituzione si unisce a ciò che si stava scrivendo, e ⌘Z toglie tutto insieme.
        vistaTesto.breakUndoCoalescing()
        vistaTesto.insertText(nuovo, replacementRange: NSRange(location: 0, length: (vistaTesto.string as NSString).length))
    }

    /// Scrive un nome nel punto del cursore, aggiungendo gli spazi necessari.
    func inserisci(_ nome: String) {
        guard let vistaTesto, vistaTesto.window != nil else {
            testo += (testo.isEmpty || testo.last?.isWhitespace == true ? "" : " ") + nome
            return
        }
        let contenuto = vistaTesto.string as NSString
        let punto = vistaTesto.selectedRange()
        let prima = punto.location > 0 ? contenuto.substring(with: NSRange(location: punto.location - 1, length: 1)) : " "
        let attaccato = " \n\t(.,".contains(prima)
        vistaTesto.window?.makeFirstResponder(vistaTesto)
        vistaTesto.insertText((attaccato ? "" : " ") + nome, replacementRange: punto)
    }

    /// Toglie i risultati a video, per esempio quando si ricomincia un esercizio.
    func pulisciRisultati() {
        esecuzione = nil
        esitoControllo = nil
        erroreControllo = nil
        errore = nil
        eseguito = nil
    }
}

extension SpiegazioneErrore {
    static func interno(_ messaggio: String) -> SpiegazioneErrore {
        SpiegazioneErrore(titolo: "Qualcosa non ha funzionato", spiegazione: messaggio,
                          messaggioSQLite: messaggio)
    }
}
