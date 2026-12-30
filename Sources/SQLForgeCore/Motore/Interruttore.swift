import Foundation

/// Ferma una query su richiesta dell'utente, allo scadere del tempo o quando occupa troppa memoria.
///
/// SQLite lo consulta ogni poche migliaia di operazioni, quindi si può premere «Interrompi»
/// da un altro thread senza toccare la connessione.
final class Interruttore: @unchecked Sendable {
    enum Motivo: Sendable { case richiesta, tempo, memoria }

    private let blocco = NSLock()
    private var richiesto = false
    private var annunciata = false
    private var scadenza: UInt64?
    private var memoriaMassima = UInt64.max
    private var fermato: Motivo?

    /// Un'esecuzione sta per cominciare su un altro thread. Una richiesta di arresto arrivata
    /// prima della partenza vale anche per lei.
    func annuncia() {
        blocco.lock()
        defer { blocco.unlock() }
        richiesto = false
        annunciata = true
    }

    func avvia(_ limiti: LimitiEsecuzione) {
        blocco.lock()
        defer { blocco.unlock() }
        if !annunciata { richiesto = false }
        annunciata = false
        fermato = nil
        scadenza = DispatchTime.now().uptimeNanoseconds + UInt64(limiti.secondi * 1_000_000_000)
        memoriaMassima = Self.memoriaUsata + UInt64(limiti.memoria)
    }

    /// Dopo questa chiamata i controlli interni del corso non vengono più fermati.
    func disattiva() {
        blocco.lock()
        defer { blocco.unlock() }
        richiesto = false
        scadenza = nil
        memoriaMassima = .max
    }

    func richiediArresto() {
        blocco.lock()
        defer { blocco.unlock() }
        richiesto = true
    }

    var motivo: Motivo? {
        blocco.lock()
        defer { blocco.unlock() }
        return fermato
    }

    /// Risponde `true` quando la query va interrotta.
    func deveFermarsi() -> Bool {
        blocco.lock()
        defer { blocco.unlock() }
        if richiesto {
            fermato = .richiesta
        } else if let scadenza, DispatchTime.now().uptimeNanoseconds > scadenza {
            fermato = .tempo
        } else if memoriaMassima != .max, Self.memoriaUsata > memoriaMassima {
            fermato = .memoria
        } else {
            return false
        }
        return true
    }

    /// La memoria occupata dal programma, in byte. SQLite non pone limiti a quella che usa per
    /// ordinare: un prodotto cartesiano con ORDER BY può riempire quella del Mac in pochi secondi.
    private static var memoriaUsata: UInt64 {
        var dati = task_vm_info_data_t()
        var numero = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let rc = withUnsafeMutablePointer(to: &dati) { puntatore in
            puntatore.withMemoryRebound(to: integer_t.self, capacity: Int(numero)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &numero)
            }
        }
        return rc == KERN_SUCCESS ? dati.phys_footprint : 0
    }
}
