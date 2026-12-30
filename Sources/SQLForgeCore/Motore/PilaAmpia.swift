import Foundation

/// Esegue un lavoro dove c'è abbastanza spazio per la ricorsione.
///
/// Preparando una query, SQLite chiama sé stesso per ogni sottoquery. I thread secondari hanno solo
/// 512 KB di pila: con alcune centinaia di livelli finirebbero e l'app si chiuderebbe. In quel caso
/// il lavoro passa a un thread più capiente, mentre quello che chiama aspetta.
func conPilaAmpia<T>(_ lavoro: @escaping () -> T) -> T {
    if pthread_get_stacksize_np(pthread_self()) >= 4 << 20 { return lavoro() }
    var esito: T?
    let fine = DispatchSemaphore(value: 0)
    let thread = Thread {
        esito = lavoro()
        fine.signal()
    }
    thread.stackSize = 16 << 20
    thread.qualityOfService = Thread.current.qualityOfService
    thread.start()
    fine.wait()
    return esito!
}
