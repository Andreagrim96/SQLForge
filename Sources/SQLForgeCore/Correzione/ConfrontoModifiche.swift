import Foundation

/// Le modifiche a una tabella dell’archivio, riga per riga: quelle fatte accanto a quelle richieste.
/// Le righe si riconoscono dalla chiave primaria. I messaggi non rivelano mai i valori attesi.
struct ConfrontoModifiche {
    enum Effetto: CaseIterable {
        case inserita, modificata, eliminata

        /// «1 riga inserita», «3 righe modificate».
        func participio(plurale: Bool) -> String {
            let radice: String
            switch self {
            case .inserita: radice = "inserit"
            case .modificata: radice = "modificat"
            case .eliminata: radice = "eliminat"
            }
            return radice + (plurale ? "e" : "a")
        }
    }

    private struct Riga {
        let fatto: Effetto?
        let richiesto: Effetto?
        /// Le posizioni delle colonne con un valore diverso da quello richiesto.
        var sbagliate: Set<Int> = []
        /// Le posizioni delle colonne cambiate senza che la consegna lo chieda.
        var inPiu: Set<Int> = []
    }

    let nome: String
    private let colonne: [String]
    private let chiave: [Int]
    private let righe: [Riga]
    private let comandi: [AnalisiIstruzione]

    /// - Parameter comandi: le istruzioni della risposta che scrivono nella tabella.
    init(_ nome: String, _ tabella: Istantanea.Contenuto, fatte: Variazione?, richieste: Variazione?,
         comandi: [AnalisiIstruzione]) {
        self.nome = nome
        self.comandi = comandi
        colonne = tabella.colonne
        chiave = tabella.chiave

        typealias PerChiave = [[ValoreSQL]: [ValoreSQL]]
        func perChiave(_ righe: [[ValoreSQL]]?) -> PerChiave {
            Dictionary((righe ?? []).map { riga in
                (tabella.chiave.isEmpty ? riga : tabella.chiave.compactMap { $0 < riga.count ? riga[$0] : nil }, riga)
            }, uniquingKeysWith: { prima, _ in prima })
        }
        func effetto(_ prima: [ValoreSQL]?, _ dopo: [ValoreSQL]?) -> Effetto? {
            if prima == nil { return dopo == nil ? nil : .inserita }
            return dopo == nil ? .eliminata : .modificata
        }
        func diverse(_ a: [ValoreSQL]?, _ b: [ValoreSQL]?) -> Set<Int> {
            guard let a, let b, a.count == b.count else { return [] }
            return Set(a.indices.filter { !a[$0].equivale(a: b[$0]) })
        }
        let prima = perChiave(fatte?.prima), dopo = perChiave(fatte?.dopo)
        let primaRichiesta = perChiave(richieste?.prima), dopoRichiesto = perChiave(richieste?.dopo)
        // Una colonna che la consegna fa cambiare in qualche riga non è mai «in più».
        let previste = primaRichiesta.reduce(into: Set<Int>()) {
            $0.formUnion(diverse($1.value, dopoRichiesto[$1.key]))
        }
        let chiavi = Set(prima.keys).union(dopo.keys).union(primaRichiesta.keys).union(dopoRichiesto.keys)
        righe = chiavi.map { k in
            Riga(fatto: effetto(prima[k], dopo[k]), richiesto: effetto(primaRichiesta[k], dopoRichiesto[k]),
                 sbagliate: diverse(dopo[k], dopoRichiesto[k]),
                 inPiu: diverse(prima[k], dopo[k]).subtracting(previste))
        }
    }

    /// Quante righe sono state inserite, modificate o eliminate.
    func numero(_ effetto: Effetto) -> Int { righe.filter { $0.fatto == effetto }.count }

    /// Un UPDATE che cambia la chiave fa sparire una riga e ne fa comparire un’altra.
    private var cambiaChiave: Bool {
        !comandi.isEmpty && comandi.allSatisfy { $0.verbo == .update }
            && righe.contains { $0.fatto == .inserita && $0.richiesto == nil }
    }

    /// Vero se ogni modifica richiesta c’è, con i valori giusti.
    var completo: Bool {
        righe.allSatisfy { $0.richiesto == nil || $0.fatto == $0.richiesto && $0.sbagliate.isEmpty }
    }

    /// Che cosa manca rispetto alla consegna.
    var mancanze: [String] {
        func numero(_ richiesto: Effetto, _ fatto: Effetto?) -> Int {
            righe.filter { $0.richiesto == richiesto && $0.fatto == fatto }.count
        }
        func voce(_ n: Int, _ una: String, _ molte: String) -> String? {
            n == 0 ? nil : "In \(nome) " + (n == 1 ? una : molte.replacingOccurrences(of: "#", with: "\(n)"))
        }
        let elenco = [
            voce(numero(.inserita, nil), "manca 1 riga da inserire.", "mancano # righe da inserire."),
            voce(numero(.eliminata, nil), "1 riga da eliminare c’è ancora.", "# righe da eliminare ci sono ancora."),
            voce(numero(.modificata, nil), "1 riga da modificare è rimasta com’era.",
                 "# righe da modificare sono rimaste com’erano."),
            voce(numero(.eliminata, .modificata), "1 riga andava eliminata, non modificata.",
                 "# righe andavano eliminate, non modificate."),
            cambiaChiave ? nil : voce(numero(.modificata, .eliminata), "1 riga andava modificata, non eliminata.",
                                      "# righe andavano modificate, non eliminate."),
        ].compactMap { $0 }
        let imprecise = righe.filter { !$0.sbagliate.isEmpty }
        let nomi = nomi(imprecise.reduce(into: []) { $0.formUnion($1.sbagliate) })
        guard !nomi.isEmpty else { return elenco }
        let dove = imprecise.count == 1 ? "In \(nome) " : "In \(imprecise.count) righe di \(nome) "
        return elenco + [dove + (nomi.count == 1 ? "la colonna \(nomi[0]) non ha il valore richiesto."
                                 : "le colonne \(nomi.inParole) non hanno i valori richiesti.")]
    }

    /// Le modifiche che la consegna non indica: righe di troppo oppure, sulle righe giuste, colonne
    /// di troppo.
    /// - Parameter prevista: la consegna chiede di cambiare questa tabella, su almeno una serie di dati.
    func estranee(prevista: Bool) -> [String] {
        let diTroppo = righe.filter { $0.richiesto == nil && $0.fatto != nil }
        guard !diTroppo.isEmpty else {
            let nomi = nomi(righe.reduce(into: []) { $0.formUnion($1.inPiu) })
            guard !nomi.isEmpty else { return [] }
            return ["In \(nome) hai cambiato anche \(nomi.count == 1 ? "la colonna" : "le colonne") \(nomi.inParole): "
                    + "la consegna non lo chiede."]
        }
        if cambiaChiave {
            let nomi = nomi(Set(chiave))
            return ["In \(nome) hai cambiato \(nomi.inParole), \(nomi.count == 1 ? "che identifica" : "che identificano") "
                    + "le righe: la consegna non lo chiede."]
        }
        let anche = righe.contains { $0.richiesto != nil && $0.fatto != nil } ? "anche " : ""
        let coda = prevista ? " che la consegna non indica." : ", ma la consegna non chiede di toccare questa tabella."
        var elenco = Effetto.allCases.compactMap { effetto -> String? in
            let n = diTroppo.filter { $0.fatto == effetto }.count
            guard n > 0 else { return nil }
            let verbo: String
            switch effetto {
            case .inserita: verbo = "inserito"
            case .modificata: verbo = "modificato"
            case .eliminata: verbo = "eliminato"
            }
            return "Hai \(verbo) \(anche)\(ControlliComuni.righe(n)) \(effetto == .inserita ? "in" : "di") \(nome)" + coda
        }
        if comandi.contains(where: \.riguardaTutteLeRighe) {
            elenco.append("Senza WHERE il comando riguarda tutte le righe.")
        }
        return elenco
    }

    private func nomi(_ posizioni: Set<Int>) -> [String] {
        posizioni.sorted().filter { $0 < colonne.count }.map { colonne[$0] }
    }
}
