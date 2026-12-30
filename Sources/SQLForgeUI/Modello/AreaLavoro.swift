import AppKit
import SQLForgeCore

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
    @Published var selezione: String?
    @Published private(set) var inCorso = false
    @Published private(set) var esecuzione: EsitoEsecuzione?
    @Published private(set) var errore: SpiegazioneErrore?
    /// L'esito del controllo successivo di un esempio.
    @Published private(set) var esitoControllo: EsitoEsecuzione?
    @Published private(set) var transazioneAperta = false
    /// Cambia ogni volta che la copia può essere diversa, per aggiornare la scheda.
    @Published private(set) var revisione = 0
    /// Il testo a cui si riferisce l'ultimo risultato.
    @Published private(set) var testoEseguito: String?

    /// Le azioni della scheda che ospita l'editor, richiamate anche dai menu.
    var azioneEsegui: (() -> Void)?
    var azioneVerifica: (() -> Void)?
    /// L'editor a video, per inserire un nome nel punto in cui si sta scrivendo.
    weak var vistaTesto: NSTextView?

    private let corso: ModelloApp.Corso?
    private let quandoCambia: (String) -> Void
    private var sessione: SessioneSQL?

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

    /// Vero se il risultato a video viene da un comando che nell'editor non c'è più.
    var superato: Bool { testoEseguito.map { !testo.contains($0) } ?? false }

    /// L'ultima lettura del risultato mostrato.
    var ultimaLettura: Tabella? { esecuzione?.istruzioni.last { $0.tabella != nil }?.tabella }

    private func apriSessione() throws -> SessioneSQL {
        if let sessione { return sessione }
        guard let corso else { throw ErroreMotoreUI.corsoAssente }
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
        let sql = selezione ?? testo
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
        sessione.annuncia()
        Task {
            let esito = await inSottofondo { sessione.esegui(sql) }
            // Nel frattempo la copia può essere stata ripristinata: quel risultato non serve più.
            guard self.sessione === sessione else { inCorso = false; return }
            esecuzione = esito
            testoEseguito = sql
            transazioneAperta = esito.transazioneAperta
            errore = esito.errore.flatMap { corso?.spiegatore.spiega($0, sql: sql, database: database) }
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
            esitoControllo = await inSottofondo { sessione.esegui(sql) }
            inCorso = false
            revisione += 1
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
        ripristina()
        if let testo { self.testo = testo }
    }

    /// Tabelle e viste presenti ora nella copia.
    func struttura() -> [OggettoArchivio] {
        guard !inCorso, let sessione = try? apriSessione() else { return [] }
        return (try? sessione.struttura()) ?? []
    }

    /// Va a capo prima di ogni clausola, senza cambiare il significato del testo.
    func impagina() {
        guard haTesto, !inCorso else { return }
        sostituisci(FormattatoreSQL.formatta(testo))
    }

    /// Cambia tutto il testo passando dall'editor, così ⌘Z riporta quello di prima.
    func sostituisci(_ nuovo: String) {
        guard let vistaTesto, vistaTesto.window != nil else { testo = nuovo; return }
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
        errore = nil
        testoEseguito = nil
    }
}

enum ErroreMotoreUI: LocalizedError {
    case corsoAssente
    var errorDescription: String? { "I materiali del corso non sono disponibili." }
}

extension SpiegazioneErrore {
    static func interno(_ messaggio: String) -> SpiegazioneErrore {
        SpiegazioneErrore(titolo: "Qualcosa non ha funzionato", spiegazione: messaggio,
                          messaggioSQLite: messaggio)
    }
}
