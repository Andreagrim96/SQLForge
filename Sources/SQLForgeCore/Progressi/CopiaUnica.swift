import Darwin
import Foundation

/// Riserva i dati di chi studia a una sola copia dell'app per volta.
///
/// Due copie aperte insieme avrebbero in memoria progressi diversi e, salvando, l'una cancellerebbe
/// il lavoro dell'altra. Il blocco appartiene al processo: macOS lo scioglie quando finisce, anche
/// se si chiude di colpo.
public enum CopiaUnica {
    /// - Parameter pazienza: per quanti secondi riprovare. Chi chiude l'app e la riapre subito può
    ///   trovare quella di prima che sta ancora salvando.
    /// - Returns: il processo che sta già usando la cartella, oppure `nil` se ora è di chi chiama.
    public static func riserva(_ cartella: URL, pazienza: TimeInterval = 1) -> pid_t? {
        try? FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
        let file = open(cartella.appendingPathComponent(".in-uso").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        // Dove il blocco non si può mettere, per esempio su certi dischi di rete, l'app si apre lo stesso.
        guard file >= 0 else { return nil }
        let fine = Date().addingTimeInterval(pazienza)
        while flock(file, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK else { return nil }
            guard Date() < fine else {
                var cifre = [UInt8](repeating: 0, count: 16)
                let lette = read(file, &cifre, cifre.count)
                close(file)
                return pid_t(String(decoding: cifre.prefix(max(0, lette)), as: UTF8.self)) ?? 0
            }
            usleep(50_000)
        }
        // Il file resta aperto finché vive il processo, e con lui il blocco.
        ftruncate(file, 0)
        _ = Data("\(getpid())".utf8).withUnsafeBytes { write(file, $0.baseAddress, $0.count) }
        return nil
    }
}
