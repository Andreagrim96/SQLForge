import Foundation

/// Date scritte a parole e spostamenti di una data senza apici.
extension ErroreDiScrittura {
    private static let unita = [
        "GIORNO": "days", "GIORNI": "days", "DAY": "days", "DAYS": "days", "MESE": "months", "MESI": "months", "MONTH": "months",
        "MONTHS": "months", "ANNO": "years", "ANNI": "years", "YEAR": "years", "YEARS": "years",
    ]

    /// «data >= 1 febbraio 2026»
    func dataAParole(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        for i in [punto, punto - 1] where estranea(i) {
            guard let mese = AltriDatabase.mese(comando[i].testo) else { continue }
            func numero(_ i: Int, _ ammessi: ClosedRange<Int>) -> Int? { caso.elemento(i).flatMap { Int($0.testo) }.flatMap { ammessi.contains($0) ? $0 : nil } }
            guard numero(i - 1, 1...31) != nil || numero(i + 1, 1000...9999) != nil else { continue }
            let data = String(format: "%04d-%02d-%02d", numero(i + 1, 1000...9999) ?? 2026, mese, numero(i - 1, 1...31) ?? 1)
            return "Una data si scrive fra apici singoli, con anno, mese e giorno: '\(data)'."
        }
        return nil
    }

    /// «date(scadenza, +7 days)», «scadenza + 7 days», «scadenza + INTERVAL 7 DAY»
    func spostamento(_ qui: TokenSQL, _ prima: TokenSQL) -> String? {
        let conIntervallo = prima.maiuscolo == "INTERVAL", parola = conIntervallo ? punto + 1 : punto
        guard let unita = caso.elemento(parola).flatMap({ Self.unita[$0.maiuscolo] }), estranea(parola),
              comando[parola - 1].tipo == .numero, case let i = parola - (conIntervallo ? 3 : 2), let segno = caso.elemento(i),
              segno.tipo == .virgola || ["+", "-"].contains(segno.testo), let data = caso.elemento(i - 1) else { return nil }
        let funzione = caso.aperte(prima: punto).last.flatMap { caso.elemento($0 - 1)?.maiuscolo } ?? ""
        let quanto = "'\(segno.testo == "-" || funzione == "DATE_SUB" ? "-" : "+")\(comando[parola - 1].testo) \(unita)'"
        // «date(scadenza, +7 days)»: lo spostamento è già al suo posto, mancano solo gli apici.
        if data.tipo == .virgola || segno.tipo == .virgola && !conIntervallo {
            return funzione.contains("DA") ? "Lo spostamento di una data va fra apici singoli: \(quanto)." : nil
        }
        let inizio = data.eNome ? caso.riferimento(cheFinisceIn: i - 1) : data.tipo == .testo ? data.testo : "data"
        return "Per spostare una data scrivi date(\(inizio), \(quanto))."
    }
}
