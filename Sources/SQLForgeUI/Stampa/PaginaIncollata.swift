import Foundation

/// Una pagina web ridotta a ciò che serve in un appunto: il testo e come è scritto.
///
/// Per convertirla, macOS scaricherebbe immagini, stili e script. Negli appunti non servono, e un sito che non
/// risponde terrebbe ferma l'app per minuti.
///
/// La pagina si legge una volta sola, da sinistra a destra e con le regole dei browser: ciò che sta fra le
/// virgolette di un attributo non è un'etichetta, e togliere un pezzo non ne crea un altro.
struct PaginaIncollata {
    private let testo: [UInt8]
    private var qui = 0
    private var pulita: [UInt8] = []
    /// Contenitori che da qui in poi non si chiudono: cercarne la fine ogni volta costerebbe troppo.
    private var maiChiusi: Set<String> = []

    static func senzaIndirizzi(_ pagina: String) -> String {
        var lettura = PaginaIncollata(testo: Array(pagina.utf8))
        while lettura.qui < lettura.testo.count { lettura.avanza() }
        return String(decoding: lettura.pulita, as: UTF8.self)
    }

    private init(testo: [UInt8]) { self.testo = testo }

    // MARK: Che cosa resta

    /// Si tolgono con il loro contenuto, che nella pagina non si legge.
    private static let contenitori: Set = ["script", "style", "title", "noscript", "noframes", "noembed", "iframe", "template"]
    /// Anche questi, ma soltanto se si chiudono: altrimenti un browser mostra ciò che segue.
    private static let figure: Set = ["svg", "object", "video", "audio", "canvas"]

    /// Gli attributi che descrivono il testo. Gli altri si perdono: un indirizzo può stare in molti.
    private static func descrive(_ attributo: String, _ valore: String, in etichetta: String) -> Bool {
        switch attributo {
        case "start", "value", "type", "reversed", "align", "colspan", "rowspan", "size", "face", "dir": return true
        case "href": return etichetta == "a"
        case "style":
            // «url» si può scrivere anche con i codici dei caratteri. Quelli delle virgolette servono ai nomi dei tipi di carattere.
            let stile = ["&quot;", "&apos;", "&#39;", "&#34;"].reduce(valore.lowercased()) { $0.replacingOccurrences(of: $1, with: "") }
            return !["url", "image", "src", "\\", "&"].contains(where: stile.contains)
        default: return false
        }
    }

    // MARK: Lettura

    /// Legge un tratto di testo, un commento o un'etichetta, con il suo contenuto se è da togliere.
    private mutating func avanza() {
        guard testo[qui] == Self.minore else {
            let fine = prossimo(Self.minore, da: qui) ?? testo.count
            pulita += testo[qui..<fine]
            qui = fine
            return
        }
        if inizia("<!--") {
            qui = inizia("<!-->") ? qui + 5 : inizia("<!--->") ? qui + 6 : fineCommento()
        } else if lettera(qui + 1) || inizia("</") && lettera(qui + 2) {
            etichetta()
        } else if inizia("<!") || inizia("<?") || inizia("</") {
            // Dichiarazioni, per esempio DOCTYPE: anche queste non sono testo.
            qui = prossimo(Self.maggiore, da: qui).map { $0 + 1 } ?? testo.count
        } else {
            pulita += "&lt;".utf8
            qui += 1
        }
    }

    /// Un commento lasciato aperto arriva fino in fondo.
    private func fineCommento() -> Int {
        var inizio = qui + 4
        while let trattino = prossimo(UInt8(ascii: "-"), da: inizio) {
            if inizia("-->", da: trattino) { return trattino + 3 }
            if inizia("--!>", da: trattino) { return trattino + 4 }
            inizio = trattino + 1
        }
        return testo.count
    }

    private mutating func etichetta() {
        let chiude = inizia("</")
        qui += chiude ? 2 : 1
        let nome = parola(fino: "/>")
        var scritta = (chiude ? "</" : "<") + nome, chiusaInSe = false
        while qui < testo.count, testo[qui] != Self.maggiore {
            chiusaInSe = testo[qui] == Self.barra
            if chiusaInSe || spazio(qui) { qui += 1; continue }
            let attributo = parola(fino: "/>="), valore = valore()
            if !chiude, Self.descrive(attributo, valore, in: nome) {
                scritta += " \(attributo)=\"\(valore.replacingOccurrences(of: "\"", with: "&quot;"))\""
            }
        }
        // Un'etichetta che arriva in fondo senza chiudersi non conta, come nei browser.
        guard qui < testo.count else { return }
        qui += 1
        if Self.contenitori.contains(nome) {
            if !chiude { qui = chiusura(di: nome) ?? testo.count }
        } else if Self.figure.contains(nome) {
            if !chiude, !(chiusaInSe && nome == "svg"), let fine = chiusura(di: nome) { qui = fine }
        } else {
            pulita += (scritta + ">").utf8
            guard nome == "textarea", !chiude else { return }
            // Qui dentro le etichette sono testo.
            let fine = chiusura(di: nome) ?? testo.count
            for byte in testo[qui..<fine] { if byte == Self.minore { pulita += "&lt;".utf8 } else { pulita.append(byte) } }
            qui = fine
        }
    }

    /// Il valore dell'attributo appena letto, vuoto se non c'è.
    private mutating func valore() -> String {
        var inizio = qui
        while spazio(inizio) { inizio += 1 }
        guard inizio < testo.count, testo[inizio] == UInt8(ascii: "=") else { return "" }
        inizio += 1
        while spazio(inizio) { inizio += 1 }
        qui = inizio
        guard inizio < testo.count, testo[inizio] != Self.maggiore else { return "" }
        // Le virgolette mai chiuse porterebbero via il resto della pagina: allora il valore finisce allo spazio.
        if [UInt8(ascii: "\""), UInt8(ascii: "'")].contains(testo[inizio]), let fine = prossimo(testo[inizio], da: inizio + 1) {
            qui = fine + 1
            return String(decoding: testo[inizio + 1..<fine], as: UTF8.self)
        }
        return parola(fino: ">", minuscola: false)
    }

    /// Dove comincia l'etichetta che chiude il contenitore appena aperto.
    private mutating func chiusura(di nome: String) -> Int? {
        guard !maiChiusi.contains(nome) else { return nil }
        let cercata = "</" + nome
        var inizio = qui
        while let trovato = prossimo(Self.minore, da: inizio) {
            let dopo = trovato + cercata.utf8.count
            if inizia(cercata, da: trovato), dopo >= testo.count || spazio(dopo) || [Self.barra, Self.maggiore].contains(testo[dopo]) { return trovato }
            inizio = trovato + 1
        }
        maiChiusi.insert(nome)
        return nil
    }

    // MARK: Caratteri

    private static let minore = UInt8(ascii: "<"), maggiore = UInt8(ascii: ">"), barra = UInt8(ascii: "/")

    /// Legge almeno un carattere, poi si ferma a uno spazio o a uno dei segni indicati.
    private mutating func parola(fino segni: String, minuscola: Bool = true) -> String {
        let inizio = qui
        qui += 1
        while qui < testo.count, !spazio(qui), !segni.utf8.contains(testo[qui]) { qui += 1 }
        let letta = String(decoding: testo[inizio..<qui], as: UTF8.self)
        return minuscola ? letta.lowercased() : letta
    }

    private func prossimo(_ byte: UInt8, da inizio: Int) -> Int? { inizio < testo.count ? testo[inizio...].firstIndex(of: byte) : nil }

    private func spazio(_ i: Int) -> Bool {
        guard i < testo.count else { return false }
        switch testo[i] {
        case 0x20, 0x09, 0x0A, 0x0C, 0x0D: return true
        default: return false
        }
    }

    private func lettera(_ i: Int) -> Bool { i < testo.count && (0x61...0x7A).contains(testo[i] | 0x20) }

    /// Vero se da qui comincia `atteso`, scritto in minuscolo; nella pagina può essere anche maiuscolo.
    private func inizia(_ atteso: String, da inizio: Int? = nil) -> Bool {
        var i = inizio ?? qui
        for byte in atteso.utf8 {
            guard i < testo.count, testo[i] == byte || lettera(i) && testo[i] | 0x20 == byte else { return false }
            i += 1
        }
        return true
    }
}
