import Foundation

/// Come deve concludersi la transazione chiesta da una consegna.
public enum FineTransazione: String, Codable, Sendable {
    case conferma
    case annullamento
}

/// Ciò che una consegna chiede oltre ai valori del risultato.
///
/// I file del corso descrivono queste richieste a parole. Qui sono riportate una per una, con lo
/// stesso ID; `RegoleTests` controlla che ogni nome e ogni tecnica compaia davvero nel testo.
struct RegolaAttivita {
    /// Nomi di colonna chiesti espressamente, per esempio «come euro».
    var alias: [String] = []
    /// Nomi che la consegna suggerisce senza imporli: la loro assenza produce solo una nota.
    var nomiConsigliati: [String] = []
    var tecniche: [Tecnica] = []
    /// Cifre decimali dell'arrotondamento richiesto.
    var decimali: Int?
    var transazione: FineTransazione?
    /// Colonne che dimostrano di aver scelto le righe giuste. Servono ai punti dell'esame.
    var colonneChiave: [String] = []
    /// Inserimenti oltre a quelli del corso, nell'ordine: ogni valore ammesso dalla consegna, la
    /// possibilità di ripetere ciò che la consegna non vuole univoco e valori lontani dagli esempi.
    var proveVincoli: [ProvaVincolo] = []

    static func per(_ id: String) -> RegolaAttivita { tabella[id] ?? RegolaAttivita() }

    static let tabella: [String: RegolaAttivita] = [
        // Modulo 1
        "E02.1": .init(alias: ["centesimi"]),
        // Modulo 2
        "E08.3": .init(nomiConsigliati: ["contatto"]),
        // Modulo 3
        "E09.1": .init(alias: ["euro"]),
        "E09.2": .init(alias: ["ore"], decimali: 2),
        "E09.3": .init(alias: ["valore"]),
        "E10.1": .init(alias: ["lunghezza"]),
        "E10.2": .init(alias: ["voce"]),
        "E10.3": .init(alias: ["scheda"]),
        "E11.2": .init(alias: ["proroga"]),
        "E11.3": .init(alias: ["giorni"]),
        "E12.1": .init(nomiConsigliati: ["classe"]),
        "E12.2": .init(nomiConsigliati: ["stato"]),
        "E12.3": .init(nomiConsigliati: ["fascia"]),
        "T3.1": .init(nomiConsigliati: ["esito"]),
        "T3.2": .init(alias: ["articolo", "euro"]),
        // Modulo 4
        "E13.1": .init(alias: ["aperti"]),
        "E13.2": .init(alias: ["minimo", "massimo", "media"]),
        "E13.3": .init(alias: ["totale", "serviti"]),
        "E14.1": .init(alias: ["quanti"]),
        "E14.2": .init(alias: ["n"]),
        "E14.3": .init(alias: ["n"], nomiConsigliati: ["mese"]),
        "E15.1": .init(alias: ["n"]),
        "E15.2": .init(alias: ["n"]),
        "E15.3": .init(alias: ["pezzi"]),
        "E16.1": .init(alias: ["mancanti"]),
        "E16.2": .init(alias: ["percentuale"], decimali: 1),
        "E16.3": .init(alias: ["n", "critici"]),
        "T4.1": .init(alias: ["n"]),
        "T4.2": .init(alias: ["pct"], decimali: 1),
        // Modulo 5
        "E18.2": .init(alias: ["n"]),
        "E18.3": .init(alias: ["aperti"]),
        "E19.3": .init(alias: ["minuti"]),
        "E20.1": .init(alias: ["cent"]),
        "E20.2": .init(alias: ["cent"]),
        "E20.3": .init(alias: ["n", "pezzi"]),
        "T5.1": .init(alias: ["n"]),
        "T5.2": .init(alias: ["cent"]),
        // Modulo 6
        "E21.3": .init(tecniche: [.inConSottoquery]),
        "E23.1": .init(tecniche: [.union]),
        "E23.2": .init(tecniche: [.unionAll]),
        "E23.3": .init(tecniche: [.except]),
        "E24.1": .init(alias: ["massimo"], tecniche: [.cte]),
        "E24.2": .init(alias: ["n"], tecniche: [.cte]),
        "E24.3": .init(alias: ["media"], tecniche: [.cte], decimali: 2),
        "T6.1": .init(tecniche: [.notExists]),
        "T6.2": .init(alias: ["pezzi"], tecniche: [.cte]),
        // Modulo 7
        "E28.1": .init(transazione: .annullamento),
        "E28.2": .init(transazione: .conferma),
        "E28.3": .init(transazione: .conferma),
        "T7.1": .init(transazione: .annullamento),
        "T7.2": .init(transazione: .conferma),
        // Modulo 8
        "E29.1": .init(proveVincoli: [
            .init(sql: "INSERT INTO sedi VALUES (1,'Est');", accettato: true),
            .init(sql: "INSERT INTO sedi VALUES (2,'Ovest');", accettato: true),
            .init(sql: "INSERT INTO sedi VALUES (3,'Sede centrale di Reggio Calabria');", accettato: true),
        ]),
        "E29.2": .init(proveVincoli: [
            .init(sql: "INSERT INTO note VALUES (1,1,'prima');", accettato: true),
            .init(sql: "INSERT INTO note VALUES (2,1,'seconda');", accettato: true),
            .init(sql: "INSERT INTO note VALUES (3,2,'prima');", accettato: true),
        ]),
        "E29.3": .init(proveVincoli: [
            .init(sql: "INSERT INTO soglie VALUES (1,0);", accettato: true),
            .init(sql: "INSERT INTO soglie VALUES (2,5);", accettato: true),
            .init(sql: "INSERT INTO soglie VALUES (3,5);", accettato: true),
            .init(sql: "INSERT INTO soglie VALUES (4,-1);", accettato: false),
            .init(sql: "INSERT INTO soglie VALUES (5,1000000);", accettato: true),
            .init(sql: "INSERT INTO soglie VALUES (6,-20);", accettato: false),
        ]),
        "E32.1": .init(alias: ["pos"]),
        "E32.2": .init(alias: ["cumulata"]),
        // Esame
        "F1": .init(colonneChiave: ["id"]),
        "F2": .init(alias: ["referente", "giorni"], colonneChiave: ["id"]),
        "F3": .init(alias: ["n", "aperte", "pct"], decimali: 1, colonneChiave: ["area", "n"]),
        "F4": .init(alias: ["n", "minuti"], colonneChiave: ["id"]),
        "F5": .init(tecniche: [.cte], colonneChiave: ["id"]),
        "F6": .init(transazione: .annullamento),
        "F7": .init(proveVincoli: [
            .init(sql: "INSERT INTO controlli VALUES (1,1,'ok');", accettato: true),
            .init(sql: "INSERT INTO controlli VALUES (2,1,'ko');", accettato: true),
            .init(sql: "INSERT INTO controlli VALUES (3,2,'ok');", accettato: true),
            .init(sql: "INSERT INTO controlli VALUES (4,2,'no');", accettato: false),
            .init(sql: "INSERT INTO controlli VALUES (5,2,'k');", accettato: false),
            .init(sql: "INSERT INTO controlli VALUES (6,2,'boh');", accettato: false),
            .init(sql: "INSERT INTO controlli VALUES (7,2,'OK');", accettato: false),
        ]),
        "F8": .init(nomiConsigliati: ["minuti"], colonneChiave: ["tecnico_id", "id"]),
    ]
}
