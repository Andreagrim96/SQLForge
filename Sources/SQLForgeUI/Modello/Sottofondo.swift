import Foundation

/// Svolge un lavoro lungo senza fermare l'interfaccia, su un thread tutto suo.
///
/// SQLite occupa il thread finché la query non è finita. Quelli condivisi da Swift sono pochi:
/// una query lenta li toglierebbe a tutto il resto.
func inSottofondo<T: Sendable>(_ lavoro: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { continua in
        let thread = Thread { continua.resume(returning: lavoro()) }
        // Lo spazio che serve a SQLite per le query molto annidate.
        thread.stackSize = 16 << 20
        thread.qualityOfService = .userInitiated
        thread.start()
    }
}
