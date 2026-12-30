import Foundation
import Testing
@testable import SQLForgeCore

// MARK: - Aiuti

/// Gli elementi del testo senza gli spazi: l'unica cosa che l'impaginazione può cambiare.
/// Dentro i commenti su più righe si ammette un rientro diverso.
private func elementi(_ sql: String) -> [String] {
    LettoreSQL.leggi(sql).filter { $0.tipo != .spazio }.map { elemento in
        guard elemento.tipo == .commento else { return elemento.testo }
        return elemento.testo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private func senzaSpazi(_ testo: String) -> String { testo.filter { !$0.isWhitespace } }

/// Tutto ciò che un'esecuzione produce. Il nome di una colonna senza alias ripete il testo della query,
/// perciò lo si confronta senza spazi.
private struct Risultato: Equatable {
    let passi: [String]
    let errore: String?
    let transazioneAperta: Bool
    let variazioni: [String: Variazione]
    let oggetti: [String]

    init(_ sql: String, _ database: String, _ serie: SerieDati) throws {
        let sessione = try Materiali.sessione(database, serie)
        let prima = try sessione.fidato { try Istantanea($0) }
        let esito = sessione.esegui(sql)
        let dopo = try sessione.fidato { try Istantanea($0) }
        passi = esito.istruzioni.map { passo in
            let colonne = passo.tabella.map { $0.colonne.map(senzaSpazi).joined(separator: "|") } ?? "nessuna lettura"
            let righe = passo.tabella.map { "\($0.righeTotali) \($0.righe)" } ?? ""
            return "\(passo.verbo.rawValue) \(passo.righeModificate ?? 0) \(colonne) \(righe)"
        }
        errore = esito.errore.map { "\($0.genere.rawValue) \($0.messaggio) \($0.istruzione)" }
        transazioneAperta = esito.transazioneAperta
        variazioni = dopo.variazioni(rispettoA: prima)
        oggetti = dopo.schema.values.map { "\($0.tipo) \($0.nome) \($0.tabella)" }.sorted()
    }
}

/// Le proprietà che ogni impaginazione deve rispettare, senza eseguire la query.
private func controllaTesto(_ sql: String, _ nome: String = "") {
    let impaginata = FormattatoreSQL.formatta(sql)
    #expect(elementi(impaginata) == elementi(sql), "\(nome): l'impaginazione ha cambiato la query in\n\(impaginata)")
    #expect(FormattatoreSQL.formatta(impaginata) == impaginata, "\(nome): impaginare due volte cambia il testo")
}

// MARK: - Query del corso

@Suite("Impaginazione: le query del corso")
struct ImpaginazioneCorsoTests {
    static let attivita = Materiali.corso.attivitaSQL.map(\.id)
    /// Gli esempi guidati si eseguono soltanto: non passano mai dalla correzione.
    static let daCorreggere = Materiali.corso.attivitaSQL.filter { $0.genere != .esempio }.map(\.id)

    /// La soluzione e l'eventuale query di controllo.
    static func testi(_ id: String) -> [String] {
        let soluzione = Materiali.soluzione(id)
        return [soluzione.sql] + (soluzione.controllo.map { [$0] } ?? [])
    }

    @Test("Ci sono tutte le query del corso")
    func quante() {
        #expect(Self.attivita.count == 152)
        #expect(Self.attivita.flatMap(Self.testi).count == 185)
    }

    @Test("Stessi elementi, stesso risultato e nessun cambiamento alla seconda impaginazione", arguments: attivita)
    func invarianti(_ id: String) throws {
        let database = try #require(Materiali.corso.attivitaSQL(id)).database
        let testi = Self.testi(id)
        testi.forEach { controllaTesto($0, id) }
        let insieme = testi.joined(separator: "\n")
        let impaginate = testi.map(FormattatoreSQL.formatta).joined(separator: "\n")
        for serie in [SerieDati.iniziale, .variante] {
            #expect(try Risultato(impaginate, database, serie) == Risultato(insieme, database, serie))
        }
    }

    @Test("La soluzione impaginata è una risposta corretta", arguments: daCorreggere)
    func accettata(_ id: String) throws {
        let esito = try Materiali.valuta(id, FormattatoreSQL.formatta(Materiali.soluzione(id).sql))
        #expect(esito.giudizio == .corretta)
    }

    static let clausole: Set<String> = [
        "SELECT", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "VALUES", "SET", "UNION", "INTERSECT", "EXCEPT",
    ]

    @Test("Ogni clausola comincia una riga, senza righe vuote né spazi in eccesso", arguments: attivita)
    func disposizione(_ id: String) {
        for sql in Self.testi(id) {
            let impaginata = FormattatoreSQL.formatta(sql)
            let righe = impaginata.components(separatedBy: "\n")
            for (i, riga) in righe.enumerated() {
                let rientro = riga.prefix { $0 == " " }.count
                #expect(Self.rientroRegolare(righe, i), "riga «\(riga)» in\n\(impaginata)")
                #expect(riga.count > rientro && riga.last?.isWhitespace == false, "riga «\(riga)»")
                #expect(!riga.contains("\t") && !riga.dropFirst(rientro).contains("  "), "riga «\(riga)»")
                #expect(riga.count <= 86, "riga di \(riga.count) caratteri «\(riga)»")
            }
            let lista = LettoreSQL.leggi(impaginata)
            for (i, elemento) in lista.enumerated().dropFirst()
            where elemento.tipo == .parolaChiave && elemento.profondita == 0 && Self.clausole.contains(elemento.maiuscolo) {
                #expect(lista[i - 1].testo.contains("\n"), "\(elemento.testo) non comincia una riga in\n\(impaginata)")
            }
        }
    }

    /// I blocchi rientrano di quattro spazi. Le colonne di un SELECT lungo stanno sotto la prima, dopo
    /// «SELECT », i casi di un CASE sotto il primo WHEN, AND e OR finiscono dove finisce WHERE.
    static func rientroRegolare(_ righe: [String], _ i: Int) -> Bool {
        let riga = righe[i], rientro = riga.prefix { $0 == " " }.count
        let testo = riga.dropFirst(rientro)
        if testo.hasPrefix("WHEN ") || testo.hasPrefix("ELSE ") {
            guard let inizio = righe[..<i].last(where: { $0.contains("CASE WHEN ") }),
                  let primo = inizio.range(of: "CASE WHEN ") else { return false }
            return inizio.distance(from: inizio.startIndex, to: primo.lowerBound) + 5 == rientro
        }
        for (parola, clausole) in [("AND ", ["WHERE ", "HAVING "]), ("OR ", ["WHERE ", "HAVING "])] where testo.hasPrefix(parola) {
            guard let inizio = righe[..<i].last(where: { r in clausole.contains { r.drop { $0 == " " }.hasPrefix($0) } }) else { return false }
            let altro = inizio.prefix { $0 == " " }.count, clausola = inizio.dropFirst(altro).prefix { $0 != " " }
            return altro + clausola.count + 1 == rientro + parola.count
        }
        if rientro % 4 == 0 { return true }
        // Una colonna: la riga SELECT da cui dipende è rientrata di sette spazi in meno. Una parte di
        // OVER è rientrata di quattro spazi rispetto alla riga che apre la parentesi.
        return righe[..<i].last { r in
            let altro = r.prefix { $0 == " " }.count
            return altro < rientro && !r.dropFirst(altro).hasPrefix(")")
        }.map { r in
            let altro = r.prefix { $0 == " " }.count
            return altro + 7 == rientro && r.dropFirst(altro).hasPrefix("SELECT ")
                || altro + 4 == rientro && r.hasSuffix(" OVER (")
        } ?? false
    }

    @Test("Le condizioni lunghe si dividono dove legano di meno")
    func condizioni() {
        #expect(FormattatoreSQL.formatta("SELECT id FROM ticket WHERE priorita = 1 AND chiusura IS NULL OR priorita BETWEEN 2 AND 3 AND area = 'Rete'") == """
            SELECT id
            FROM ticket
            WHERE priorita = 1 AND chiusura IS NULL
               OR priorita BETWEEN 2 AND 3 AND area = 'Rete'
            """)
        #expect(FormattatoreSQL.formatta("SELECT area FROM ticket GROUP BY area HAVING COUNT(*) BETWEEN 2 AND 10 AND SUM(CASE WHEN priorita = 1 AND chiusura IS NULL THEN 1 ELSE 0 END) > 0") == """
            SELECT area
            FROM ticket
            GROUP BY area
            HAVING COUNT(*) BETWEEN 2 AND 10
               AND SUM(CASE WHEN priorita = 1 AND chiusura IS NULL THEN 1 ELSE 0 END) > 0
            """)
        #expect(FormattatoreSQL.formatta("SELECT id FROM ticket WHERE CASE WHEN priorita = 1 AND chiusura IS NULL THEN 1 ELSE 0 END = 1 AND area = 'Rete'") == """
            SELECT id
            FROM ticket
            WHERE CASE WHEN priorita = 1 AND chiusura IS NULL THEN 1 ELSE 0 END = 1
              AND area = 'Rete'
            """)
    }

    @Test("IS DISTINCT FROM resta sulla sua riga")
    func confrontoConNull() {
        #expect(FormattatoreSQL.formatta("SELECT id FROM ticket WHERE tecnico_id IS DISTINCT FROM 3 AND chiusura IS NOT DISTINCT FROM NULL")
            == "SELECT id\nFROM ticket\nWHERE tecnico_id IS DISTINCT FROM 3\n  AND chiusura IS NOT DISTINCT FROM NULL")
    }

    /// Alcune impaginazioni osservate e giudicate chiare: una per ogni forma ricorrente nel corso.
    static let esemplari: [(id: String, testo: String)] = [
        ("E03.2", """
            SELECT id, scorte
            FROM prodotti
            ORDER BY scorte, id
            LIMIT 4;
            """),
        ("X23", """
            SELECT cliente_id
            FROM ordini
            WHERE stato = 'pagato'
            INTERSECT
            SELECT cliente_id
            FROM ordini
            WHERE stato = 'aperto';
            """),
        ("E22.3", """
            SELECT c.id, c.nome
            FROM clienti c
            WHERE EXISTS (
                SELECT 1
                FROM ordini o
                WHERE o.cliente_id = c.id
            ) AND NOT EXISTS (
                SELECT 1
                FROM ordini o
                WHERE o.cliente_id = c.id AND o.stato = 'pagato'
            );
            """),
        ("X12", """
            SELECT nome,
                   CASE WHEN scorte = 0 THEN 'esaurito'
                        WHEN scorte <= 5 THEN 'poco'
                        ELSE 'ok' END AS livello
            FROM prodotti;
            """),
        ("X32", """
            SELECT categoria,
                   nome,
                   ROW_NUMBER() OVER (
                       PARTITION BY categoria
                       ORDER BY prezzo DESC, id
                   ) AS posto
            FROM prodotti
            ORDER BY categoria, posto;
            """),
        ("T2.1", """
            SELECT id, oggetto
            FROM ticket
            WHERE chiusura IS NULL
              AND priorita IN (1, 2)
              AND oggetto LIKE 'Errore%';
            """),
        ("E24.3", """
            WITH vendite AS (
                SELECT o.id, SUM(r.qta * r.unitario) AS cent
                FROM ordini o
                JOIN righe r ON r.ordine_id = o.id
                WHERE o.stato = 'pagato'
                GROUP BY o.id
            )
            SELECT ROUND(AVG(cent), 2) AS media
            FROM vendite;
            """),
        ("E28.3", """
            BEGIN;
            INSERT INTO ordini (id, cliente_id, data, stato)
            VALUES (90, 1, '2026-03-10', 'aperto');
            INSERT INTO righe (ordine_id, prodotto_id, qta, unitario)
            VALUES (90, 3, 2, 350);
            COMMIT;
            """),
        ("E29.2", """
            CREATE TABLE note (
                id INTEGER PRIMARY KEY,
                ticket_id INTEGER NOT NULL REFERENCES ticket(id),
                testo TEXT NOT NULL
            );
            """),
    ]

    @Test("Le forme ricorrenti sono impaginate in modo chiaro", arguments: esemplari.indices)
    func esemplare(_ indice: Int) {
        let (id, testo) = Self.esemplari[indice]
        #expect(FormattatoreSQL.formatta(Materiali.soluzione(id).sql) == testo)
    }

    @Test("Gli script degli archivi non cambiano", arguments: ["negozio", "biblioteca", "assistenza"])
    func script(_ nome: String) throws {
        for percorso in ["dati/\(nome).sql", "verifica/\(nome)_variante.sql"] {
            controllaTesto(try String(contentsOf: Materiali.cartella.appendingPathComponent(percorso), encoding: .utf8), percorso)
        }
    }

    // MARK: Spazi e commenti a caso

    /// Riscrive il testo con spazi casuali. Due elementi restano attaccati solo se non si fondono.
    static func rispaziata(_ sql: String, _ caso: inout GeneratoreConSeme) -> String {
        var testo = "", precedente = ""
        for elemento in LettoreSQL.leggi(sql) where elemento.tipo != .spazio {
            let spazio = ["", "", "", " ", "   ", "\n", "\t", "\r\n", "\n\n  "].randomElement(using: &caso)!
            let attaccati = LettoreSQL.leggi(precedente + elemento.testo).map(\.testo)
            testo += spazio.isEmpty && attaccati != [precedente, elemento.testo] ? " " : spazio
            testo += elemento.testo
            precedente = elemento.testo
        }
        return testo
    }

    @Test("Il risultato non dipende dagli spazi del testo di partenza", arguments: 1...5)
    func spaziCasuali(_ seme: Int) {
        var caso = GeneratoreConSeme(UInt64(seme))
        for id in Self.attivita {
            for sql in Self.testi(id) {
                let altra = Self.rispaziata(sql, &caso)
                #expect(elementi(altra) == elementi(sql), "la prova stessa ha rovinato \(id)")
                #expect(FormattatoreSQL.formatta(altra) == FormattatoreSQL.formatta(sql), "\(id) da «\(altra)»")
            }
        }
    }

    /// Inserisce il commento fra due elementi a caso di ogni query e restituisce quelle rovinate.
    static func rovinate(da commento: String, seme: Int) -> [String] {
        var caso = GeneratoreConSeme(UInt64(seme))
        return attivita.compactMap { id in
            var pezzi = LettoreSQL.leggi(Materiali.soluzione(id).sql).map(\.testo)
            pezzi.insert(" \(commento)", at: Int.random(in: 0...pezzi.count, using: &caso))
            let sql = pezzi.joined()
            let impaginata = FormattatoreSQL.formatta(sql)
            let intatta = elementi(impaginata) == elementi(sql) && FormattatoreSQL.formatta(impaginata) == impaginata
            return intatta ? nil : "\(id) diventa\n\(impaginata)"
        }
    }

    @Test("Un commento /* */ in un punto qualsiasi non cambia la query", arguments: 1...5)
    func commentiABlocco(_ seme: Int) {
        let rovinate = Self.rovinate(da: "/* nota */ ", seme: seme)
        let quante = rovinate.count
        #expect(quante == 0, "\(quante) query su 152, per esempio \(rovinate.first ?? "")")
    }

    @Test("Un commento -- in un punto qualsiasi non cambia la query", arguments: 1...5)
    func commentiDiRiga(_ seme: Int) {
        let rovinate = Self.rovinate(da: "-- nota\n", seme: seme)
        let quante = rovinate.count
        #expect(quante == 0, "\(quante) query su 152, per esempio \(rovinate.first ?? "")")
    }
}

// MARK: - Query difficili

/// Una query inventata per mettere in difficoltà l'impaginazione.
struct QueryDifficile: Sendable, CustomTestStringConvertible {
    let nome: String
    let sql: String
    /// La query originale deve funzionare, tranne quando la prova riguarda proprio un errore.
    var conErrore = false
    var testDescription: String { nome }

    init(_ nome: String, _ sql: String, conErrore: Bool = false) {
        self.nome = nome
        self.sql = sql
        self.conErrore = conErrore
    }
}

@Suite("Impaginazione: query difficili")
struct ImpaginazioneDifficileTests {
    static let commenti: [QueryDifficile] = [
        .init("-- in un elenco fra parentesi", "SELECT nome FROM prodotti WHERE categoria IN ( -- elenco\n 'Carta', 'Disegno');"),
        .init("-- dentro una funzione", "SELECT COALESCE(email, -- posta\n 'nessuna') FROM clienti;"),
        .init("-- dentro una sottoquery breve", "SELECT nome FROM prodotti WHERE prezzo > (SELECT AVG(prezzo) -- media\n FROM prodotti);"),
        .init("-- in una sottoquery lunga", "SELECT nome FROM clienti WHERE id IN (SELECT cliente_id -- chi ha ordinato\n FROM ordini -- tutti\n WHERE stato='pagato' AND data >= '2026-01-01');"),
        .init("-- in un comando breve", "SELECT 1 -- uno\n, 2;"),
        .init("-- fra le colonne di CREATE TABLE", "CREATE TABLE t(id INTEGER PRIMARY KEY, -- chiave\n nome TEXT -- nome\n);"),
        .init("-- fra i valori di INSERT", "INSERT INTO clienti (id, nome, -- senza email\n citta) VALUES (50, 'Ivo', 'Lodi');"),
        .init("-- dentro OVER", "SELECT id, SUM(scorte) OVER (PARTITION BY categoria -- gruppo\n ORDER BY id) AS s FROM prodotti ORDER BY id;"),
        .init("-- fra le clausole", "SELECT nome -- il nome\nFROM prodotti -- la tabella\nWHERE scorte > 0 -- disponibili\nORDER BY id;"),
        .init("-- iniziale", "-- titolo\nSELECT nome FROM prodotti;"),
        .init("-- iniziale su un comando breve", "-- titolo\nSELECT 1;"),
        .init("-- finale", "SELECT nome FROM prodotti; -- fine"),
        .init("-- con un apice", "SELECT nome -- l'articolo\nFROM prodotti;"),
        .init("-- con una parentesi", "SELECT nome -- (forse\nFROM prodotti;"),
        .init("-- con a capo di Windows", "SELECT nome -- il nome\r\nFROM prodotti\r\nWHERE scorte > 0\r\nORDER BY id;"),
        .init("-- attaccato a un numero", "SELECT 1--1\n+2;"),
        .init("-- vuoto", "SELECT nome --\nFROM prodotti;"),
        .init("solo un commento", "-- niente da eseguire"),
        .init("/* */ fra gli elementi", "SELECT /* a */ nome /* b */ , /* c */ prezzo /* d */ FROM /* e */ prodotti /* f */;"),
        .init("/* */ dentro una funzione", "SELECT COUNT(/* tutte */ *), ROUND(AVG(prezzo) /* media */, /* cifre */ 1) FROM prodotti;"),
        .init("/* */ con ; e apici", "SELECT nome /* l'articolo; e -- basta */ FROM prodotti;"),
        .init("/* */ su due righe", "SELECT nome\n/* riga 1\n   riga 2 */\nFROM prodotti;"),
        .init("/* */ su due righe in una sottoquery", "SELECT nome FROM clienti WHERE id IN (SELECT cliente_id /* riga 1\nriga 2 */ FROM ordini WHERE stato='pagato' AND data >= '2026-01-01');"),
        .init("commenti fra più comandi", "SELECT 1; /* a */ SELECT 2; -- b\nSELECT 3;"),
    ]

    static let testiENomi: [QueryDifficile] = [
        .init("testo che sembra un commento", "SELECT '-- non è un commento', '/* neppure */', 'a;b', 'L''isola';"),
        .init("testo su due righe", "SELECT 'riga1\nriga2' AS t;"),
        .init("testo su due righe in una sottoquery", "SELECT nome, (SELECT 'riga1\nriga2' || MAX(nome) FROM prodotti WHERE prezzo > 100 AND scorte > 0) AS t FROM clienti;"),
        .init("testo su più righe in una CTE", "WITH a AS (SELECT 'uno\n  due\n\ntre' AS t, nome FROM prodotti WHERE prezzo > 100) SELECT t, LENGTH(t), nome FROM a;"),
        .init("testo su due righe in CREATE TABLE", "CREATE TABLE t(id INTEGER PRIMARY KEY, nota TEXT DEFAULT 'uno\ndue'); INSERT INTO t(id) VALUES(1); SELECT nota, LENGTH(nota) FROM t;"),
        .init("testo con spazi e tabulazioni", "SELECT '  a \t b  ' AS t, LENGTH('  a \t b  ') AS n;"),
        .init("nomi racchiusi", "SELECT nome AS \"Nome; del -- prodotto\", prezzo AS [prezzo in cent], scorte AS `le scorte` FROM prodotti;"),
        .init("nomi con delimitatori raddoppiati", "SELECT 1 AS \"a\"\"b\", 2 AS `c``d`;"),
        .init("tabelle racchiuse", "SELECT \"clienti\".\"nome\", main.ordini.id FROM \"clienti\" JOIN main.ordini ON [ordini].[cliente_id]=\"clienti\".id ORDER BY 2;"),
        .init("accenti ed emoji", "SELECT 'perché 🎉' AS \"città\", 'è' || 'à' AS caffè, '👩‍👩‍👧' AS famiglia;"),
        .init("parole chiave usate come nomi", "SELECT key, plan FROM (SELECT 1 AS key, 2 AS plan);"),
        .init("maiuscole miste", "Select Nome From Prodotti Where Scorte>0 Order By Id;"),
        .init("json", "SELECT '{\"a\":[1,2]}' -> 'a' ->> 0, json_extract('{\"a\":1}', '$.a');"),
        .init("dati binari", "SELECT x'53514C', X'00', TYPEOF(x'');"),
        .init("parametri", "SELECT ?1, :nome, @v, $x;"),
    ]

    static let espressioni: [QueryDifficile] = [
        .init("doppio meno", "SELECT - -1;"),
        .init("doppio meno con le colonne", "SELECT id, - -prezzo AS p FROM prodotti ORDER BY - -prezzo, id;"),
        .init("sottrazione di un numero negativo", "SELECT 5 - - 1, 5 - -1, 5 -(-1), 2-1;"),
        .init("segni in fila", "SELECT - - -2, -(-3), + -4, - +5, ~ -6, - ~7;"),
        .init("doppio meno fra parentesi", "SELECT (- -1) * (- - 2);"),
        .init("meno dopo END, NULL e parentesi", "SELECT CASE WHEN 1 THEN 5 END - 1, NULL - 1, (3) - 1;"),
        .init("numeri", "SELECT .5, 5., 1e3, 1.5E-3, 0x1F, 1e+2, -.5, 3.0;"),
        .init("operatori senza spazi", "SELECT 7%3, 7/2, 7<<1, 7>>1, 7&3, 7|8, ~7, 7<>3, 7!=3, 7==7, NOT 1, 'a'||'b'||'c', 1<2, 1>=2;"),
        .init("asterisco e barra", "SELECT COUNT(*)/2, 3*(2+1)/COUNT(*), p.* FROM prodotti p;"),
        .init("CASE annidati", "SELECT CASE WHEN prezzo>1000 THEN CASE scorte WHEN 0 THEN 'x' ELSE 'y' END ELSE 'z' END AS k FROM prodotti;"),
        .init("BETWEEN con AND", "SELECT id FROM prodotti WHERE prezzo BETWEEN 100 AND 500 AND NOT scorte BETWEEN 1 AND 5 ORDER BY id;"),
        .init("LIKE con ESCAPE e COLLATE", "SELECT nome FROM prodotti WHERE nome LIKE '%\\_%' ESCAPE '\\' OR nome NOT LIKE 'P%' ORDER BY nome COLLATE NOCASE DESC NULLS LAST;"),
        .init("GLOB come operatore e funzione", "SELECT nome FROM prodotti WHERE nome GLOB 'P*' AND GLOB('P*', nome);"),
        .init("IS DISTINCT FROM", "SELECT id FROM clienti WHERE email IS NOT DISTINCT FROM NULL ORDER BY id;"),
        .init("ISNULL e NOTNULL", "SELECT id, email ISNULL, email NOTNULL, email NOT NULL FROM clienti ORDER BY id;"),
        .init("CAST", "SELECT CAST(prezzo AS REAL)/100, CAST('12' AS INTEGER) FROM prodotti ORDER BY id LIMIT 2;"),
        .init("IN senza valori", "SELECT COUNT(*) FROM prodotti WHERE id IN ();"),
        .init("valori riga", "SELECT id FROM righe JOIN ordini ON (ordine_id, qta) = (ordini.id, 1) ORDER BY id;"),
        .init("tutto attaccato", "SELECT(1),(SELECT 2),EXISTS(SELECT 1 FROM clienti WHERE id IN(1,2)AND id NOT IN(3));"),
        .init("ordinamento con CASE", "SELECT id FROM prodotti ORDER BY CASE WHEN scorte=0 THEN 1 ELSE 0 END, -prezzo, id;"),
    ]

    static let letture: [QueryDifficile] = [
        .init("CTE ricorsiva", "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<10) SELECT i, i*i FROM n ORDER BY i DESC LIMIT 3 OFFSET 2;"),
        .init("CTE che parte da VALUES", "WITH RECURSIVE g(d) AS (VALUES('2026-03-01') UNION ALL SELECT DATE(d,'+1 day') FROM g WHERE d<'2026-03-05') SELECT d FROM g;"),
        .init("due CTE", "WITH a AS (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id), b(x) AS (SELECT MAX(n) FROM a) SELECT a.cliente_id FROM a, b WHERE a.n = b.x ORDER BY 1;"),
        .init("CTE materializzate", "WITH a AS MATERIALIZED (SELECT 1 AS x), b AS NOT MATERIALIZED (SELECT 2 AS y) SELECT * FROM a CROSS JOIN b;"),
        .init("CTE dentro una sottoquery", "SELECT nome FROM clienti WHERE id IN (WITH g AS (SELECT cliente_id, COUNT(*) AS n FROM ordini GROUP BY cliente_id) SELECT cliente_id FROM g WHERE n > 1) ORDER BY id;"),
        .init("finestre con WINDOW", "SELECT id, SUM(scorte) OVER w, AVG(scorte) OVER (w ROWS BETWEEN 1 PRECEDING AND 1 FOLLOWING), LAG(nome,1,'-') OVER (ORDER BY id) FROM prodotti WINDOW w AS (PARTITION BY categoria ORDER BY id) ORDER BY id;"),
        .init("finestra con GROUPS ed EXCLUDE", "SELECT id, SUM(id) OVER (ORDER BY id GROUPS BETWEEN 1 PRECEDING AND CURRENT ROW EXCLUDE CURRENT ROW) FROM clienti ORDER BY id;"),
        .init("FILTER e ordinamento in GROUP_CONCAT", "SELECT categoria, COUNT(*) FILTER (WHERE scorte = 0) AS z, GROUP_CONCAT(nome, ', ' ORDER BY nome) FROM prodotti GROUP BY categoria ORDER BY 1;"),
        .init("DISTINCT e ALL nelle funzioni", "SELECT COUNT(DISTINCT categoria), COUNT(ALL nome), MIN(DISTINCT prezzo) FROM prodotti;"),
        .init("NATURAL LEFT OUTER JOIN e USING", "SELECT * FROM ordini NATURAL LEFT OUTER JOIN righe LEFT JOIN clienti USING (id) ORDER BY 1, 2 LIMIT 5;"),
        .init("join esterni", "SELECT c.id, o.id FROM clienti c FULL OUTER JOIN ordini o ON o.cliente_id=c.id INNER JOIN righe r ON r.ordine_id=o.id ORDER BY 1,2;"),
        .init("sottoquery in FROM", "SELECT t.categoria, t.n FROM (SELECT categoria, COUNT(*) AS n FROM prodotti GROUP BY categoria HAVING COUNT(*) > 1) AS t ORDER BY t.n DESC, t.categoria;"),
        .init("sottoquery su tre livelli", "SELECT nome FROM clienti WHERE id IN (SELECT cliente_id FROM ordini WHERE id IN (SELECT ordine_id FROM righe WHERE prodotto_id IN (SELECT id FROM prodotti WHERE categoria = 'Carta' AND prezzo > 100))) ORDER BY nome;"),
        .init("sottoquery correlata", "SELECT c.nome,(SELECT COUNT(*) FROM ordini o WHERE o.cliente_id=c.id AND o.stato='pagato' AND o.data>='2026-01-01') AS n FROM clienti c ORDER BY c.id;"),
        .init("sottoquery dentro CASE", "SELECT nome, CASE WHEN prezzo > (SELECT AVG(prezzo) FROM prodotti WHERE scorte > 0 AND categoria <> 'Carta') THEN 'caro' ELSE 'economico' END AS f FROM prodotti ORDER BY id;"),
        .init("operazioni fra insiemi in parentesi", "SELECT * FROM (SELECT nome FROM clienti UNION ALL SELECT nome FROM prodotti EXCEPT SELECT 'Ada') ORDER BY nome LIMIT 4;"),
        .init("solo VALUES", "VALUES (1,'a'),(2,'b');"),
        .init("EXPLAIN QUERY PLAN", "EXPLAIN QUERY PLAN SELECT * FROM ordini WHERE cliente_id=1;"),
        .init("PRAGMA e lettura", "PRAGMA table_info(clienti); SELECT COUNT(*) FROM clienti;"),
        .init("spazi e righe vuote", "  SELECT\t\tnome\r\n\r\nFROM\n\n\nprodotti\n;\n\n"),
        .init("senza punto e virgola", "SELECT nome FROM prodotti WHERE id = 1"),
        .init("punti e virgola ripetuti", ";;SELECT 1;;SELECT 2;"),
    ]

    static let scritture: [QueryDifficile] = [
        .init("INSERT di più righe", "INSERT INTO clienti (id,nome,citta) VALUES (50,'a','b'),(51,'c','d'),(52,'e','f'); SELECT COUNT(*) FROM clienti;"),
        .init("INSERT con SELECT", "INSERT INTO clienti (id,nome,citta) SELECT id+100, nome, citta FROM clienti WHERE citta='Roma'; SELECT id FROM clienti ORDER BY id;"),
        .init("INSERT OR IGNORE", "INSERT OR IGNORE INTO clienti(id,nome,citta) VALUES(1,'Z','Y'),(60,'Z','Y'); SELECT id, nome FROM clienti ORDER BY id;"),
        .init("ON CONFLICT e RETURNING", "INSERT INTO clienti (id,nome,citta) VALUES (1,'Z','Y') ON CONFLICT (id) DO UPDATE SET nome=excluded.nome WHERE excluded.nome<>'' RETURNING id,nome;"),
        .init("REPLACE come comando e funzione", "REPLACE INTO clienti (id,nome,citta) VALUES (8,'x','y'); SELECT REPLACE(nome,'x','z') FROM clienti WHERE id = 8;"),
        .init("UPDATE con FROM", "UPDATE prodotti SET scorte=scorte+r.q FROM (SELECT prodotto_id, SUM(qta) AS q FROM righe GROUP BY prodotto_id) AS r WHERE r.prodotto_id=prodotti.id; SELECT id,scorte FROM prodotti ORDER BY id;"),
        .init("UPDATE di più colonne", "UPDATE clienti SET (nome,citta)=('x','y') WHERE id=1; SELECT * FROM clienti WHERE id=1;"),
        .init("DELETE con sottoquery", "DELETE FROM righe WHERE ordine_id IN (SELECT id FROM ordini WHERE stato='annullato' OR data < '2026-01-01'); SELECT COUNT(*) FROM righe;"),
        .init("trigger con più comandi", "CREATE TRIGGER t AFTER UPDATE OF scorte ON prodotti FOR EACH ROW WHEN new.scorte<old.scorte BEGIN INSERT INTO righe VALUES(1,8,1,1); UPDATE clienti SET nome='x;y' WHERE id=2; END; UPDATE prodotti SET scorte=1 WHERE id=1; SELECT nome FROM clienti ORDER BY id;"),
        .init("RAISE in un trigger", "CREATE TRIGGER t BEFORE DELETE ON clienti BEGIN SELECT RAISE(ABORT, 'vietato; davvero'); END; DELETE FROM clienti WHERE id=8;", conErrore: true),
        .init("CREATE TABLE con molti vincoli", "CREATE TABLE IF NOT EXISTS voti (id INTEGER PRIMARY KEY AUTOINCREMENT, cliente_id INTEGER NOT NULL DEFAULT (1) REFERENCES clienti(id) ON DELETE CASCADE ON UPDATE SET NULL, voto REAL CHECK (voto BETWEEN 0 AND 10), quando TEXT DEFAULT CURRENT_TIMESTAMP, UNIQUE (cliente_id, voto), FOREIGN KEY (cliente_id) REFERENCES clienti (id)) STRICT; INSERT INTO voti(voto) VALUES(7.5); SELECT * FROM voti; PRAGMA table_info(voti);"),
        .init("CREATE TABLE con SELECT", "CREATE TABLE copia AS SELECT * FROM prodotti WHERE prezzo > 500; SELECT COUNT(*) FROM copia;"),
        .init("indice parziale", "CREATE UNIQUE INDEX i ON clienti (nome COLLATE NOCASE DESC, citta) WHERE email IS NOT NULL; PRAGMA index_info(i);"),
        .init("vista con i nomi delle colonne", "CREATE VIEW v (a, b) AS SELECT nome, prezzo FROM prodotti WHERE scorte > 0; SELECT * FROM v ORDER BY b, a;"),
        .init("ALTER e DROP", "ALTER TABLE clienti ADD COLUMN eta INTEGER DEFAULT 0; ALTER TABLE clienti RENAME COLUMN eta TO anni; UPDATE clienti SET anni=id*2; DROP TABLE righe; SELECT id, anni FROM clienti ORDER BY id;"),
        .init("SAVEPOINT", "SAVEPOINT a; UPDATE prodotti SET scorte=0; ROLLBACK TO SAVEPOINT a; RELEASE SAVEPOINT a; SELECT SUM(scorte) FROM prodotti;"),
        .init("transazione lasciata aperta", "BEGIN IMMEDIATE; UPDATE prodotti SET scorte=scorte+1 WHERE id=1; SELECT scorte FROM prodotti WHERE id=1;"),
        .init("errore a metà", "UPDATE prodotti SET scorte=1 WHERE id=1; UPDATE prodotti SET scorte=-1 WHERE id=2; UPDATE prodotti SET scorte=3 WHERE id=3;", conErrore: true),
    ]

    @Test("Le query di prova sono almeno quaranta")
    func quante() {
        let tutte = [Self.commenti, Self.testiENomi, Self.espressioni, Self.letture, Self.scritture].flatMap { $0 }
        #expect(tutte.count == 99 && Set(tutte.map(\.sql)).count == tutte.count)
    }

    private func controlla(_ prova: QueryDifficile) throws {
        controllaTesto(prova.sql, prova.nome)
        let impaginata = FormattatoreSQL.formatta(prova.sql)
        for serie in [SerieDati.iniziale, .variante] {
            let atteso = try Risultato(prova.sql, "negozio", serie)
            #expect((atteso.errore != nil) == prova.conErrore, "la query di prova dà \(atteso.errore ?? "nessun errore")")
            #expect(try Risultato(impaginata, "negozio", serie) == atteso, "serie \(serie.rawValue): risultato diverso")
        }
    }

    @Test("Commenti", arguments: commenti) func conCommenti(_ prova: QueryDifficile) throws { try controlla(prova) }
    @Test("Testi e nomi", arguments: testiENomi) func conTesti(_ prova: QueryDifficile) throws { try controlla(prova) }
    @Test("Espressioni", arguments: espressioni) func conEspressioni(_ prova: QueryDifficile) throws { try controlla(prova) }
    @Test("Letture", arguments: letture) func diLettura(_ prova: QueryDifficile) throws { try controlla(prova) }
    @Test("Scritture e strutture", arguments: scritture) func diScrittura(_ prova: QueryDifficile) throws { try controlla(prova) }
}

// MARK: - Testi casuali

@Suite("Impaginazione e lettura di testi casuali")
struct TestiCasualiTests {
    /// Pezzi validi presi uno per uno: insieme formano quasi sempre una query sbagliata.
    static let pezzi = [
        "SELECT", "FROM", "WHERE", "GROUP BY", "HAVING", "ORDER BY", "LIMIT", "UNION ALL", "VALUES", "SET", "JOIN", "LEFT JOIN",
        "NATURAL", "WITH", "AS", "CREATE TABLE", "CREATE VIEW", "INSERT INTO", "DELETE", "UPDATE", "CASE", "WHEN", "END", "IN",
        "NOT", "AND", "BETWEEN", "OVER", "EXISTS", "CHECK", "nome", "c.nome", "\"Nome; del\"", "[a b]", "'testo'", "'L''isola; --'",
        "12", "1.5", ".5", "x'00'", "COUNT", "(", "(", "(", "(", ")", ")", ")", ")", ",", ",", ";", "+", "-", "~", "*", "/", "||",
        "<=", "=", "->>", "?1", ":v", "/* nota */",
    ]

    @Test("Una successione casuale di elementi resta la stessa", arguments: 1...10)
    func successioni(_ seme: Int) {
        var caso = GeneratoreConSeme(UInt64(seme))
        for _ in 0..<200 {
            var scelti: [String] = []
            for _ in 0..<Int.random(in: 1...40, using: &caso) {
                let pezzo = Self.pezzi.randomElement(using: &caso)!
                // Il doppio meno ha già le sue prove fra le query difficili.
                if scelti.last == "-", pezzo.hasPrefix("-") { continue }
                scelti.append(pezzo)
            }
            controllaTesto(scelti.joined(separator: " "), "seme \(seme)")
        }
    }

    /// Frammenti scelti per confondere la lettura: delimitatori aperti, segni a metà, caratteri invisibili.
    static let frammenti = [
        "'", "'", "\"", "\"", "`", "[", "]", "(", ")", "-", "--", "/*", "*/", "/", "*", ";", ",", ".", "..", "x'", "X'0", "0x", "1e", "1e+",
        "1.5", "12abc", "?", "?1", ":", ":a", "@", "$", "#", "|", "||", "<", ">", "=", "!", "&", "~", "%", "+", "->", "->>", "\\", "{", "}",
        " ", "  ", "\n", "\t", "\r\n", "\r", "\u{0}", "\u{1}", "\u{FEFF}", "\u{A0}", "\u{301}", "\u{2028}", "è", "e\u{301}", "🎉", "👩‍👩‍👧", "’", "“",
        "SELECT", "FROM", "BEGIN", "END", "CREATE TRIGGER", "nome", "_", "EXPLAIN QUERY PLAN",
    ]

    /// Ciò che `LettoreSQL` promette per qualunque testo.
    private func controllaLettura(_ sql: String) {
        let lista = LettoreSQL.leggi(sql)
        let ricostruito = lista.map(\.testo).joined()
        #expect(ricostruito.utf8.elementsEqual(sql.utf8), "da \(sql.debugDescription) a \(ricostruito.debugDescription)")
        var fine = sql.startIndex
        for elemento in lista {
            let contiguo = elemento.intervallo.lowerBound == fine && elemento.intervallo.upperBound > fine
            #expect(contiguo, "\(sql.debugDescription): intervallo di «\(elemento.testo)»")
            #expect(sql[elemento.intervallo].utf8.elementsEqual(elemento.testo.utf8) && elemento.profondita >= 0)
            fine = elemento.intervallo.upperBound
        }
        #expect(fine == sql.endIndex)
    }

    @Test("La lettura ricostruisce esattamente un testo malformato", arguments: 1...20)
    func malformati(_ seme: Int) throws {
        var caso = GeneratoreConSeme(UInt64(1_000 + seme))
        let spiegatore = SpiegatoreErrori(Materiali.corso)
        let sessione = try Materiali.sessione("negozio", .iniziale, .lettura)
        for giro in 0..<300 {
            let sql = (0..<Int.random(in: 0...30, using: &caso)).map { _ in Self.frammenti.randomElement(using: &caso)! }.joined()
            controllaLettura(sql)
            // Nessuno di questi deve fermare l'applicazione.
            _ = AnalisiSQL(sql).istruzioni.map(\.verbo)
            _ = FormattatoreSQL.formatta(sql)
            if giro % 10 == 0, let errore = sessione.esegui(sql).errore {
                _ = spiegatore.spiega(errore, sql: sql, database: "negozio")
            }
        }
    }

    @Test("Byte casuali letti come testo", arguments: 1...5)
    func byteCasuali(_ seme: Int) {
        var caso = GeneratoreConSeme(UInt64(2_000 + seme))
        for _ in 0..<300 {
            let byte = (0..<Int.random(in: 0...60, using: &caso)).map { _ in UInt8.random(in: 0...255, using: &caso) }
            let sql = String(decoding: byte, as: UTF8.self)
            controllaLettura(sql)
            _ = FormattatoreSQL.formatta(sql)
        }
    }

    /// Mentre si scrive, l'editor legge ogni stato intermedio della query.
    @Test("Ogni query del corso è leggibile anche a metà")
    func prefissi() {
        for id in ImpaginazioneCorsoTests.attivita {
            let sql = Materiali.soluzione(id).sql
            for lunghezza in 0...sql.count {
                let ricostruito = LettoreSQL.leggi(String(sql.prefix(lunghezza))).map(\.testo).joined()
                #expect(ricostruito == sql.prefix(lunghezza))
            }
        }
    }

    @Test("Il tipo di ogni elemento è quello giusto")
    func tipi() {
        let attesi: [(String, TokenSQL.Tipo)] = [
            ("SELECT", .parolaChiave), ("select", .parolaChiave), ("nome", .nome), ("città_2", .nome), ("a$b", .nome),
            ("\"a b\"", .nomeRacchiuso), ("[a b]", .nomeRacchiuso), ("`a b`", .nomeRacchiuso), ("'L''isola'", .testo), ("x'0A'", .testo),
            ("12", .numero), ("1.5", .numero), (".5", .numero), ("5.", .numero), ("1e-3", .numero), ("0x1F", .numero),
            ("||", .operatore), ("<=", .operatore), ("<>", .operatore), ("!=", .operatore), ("->>", .operatore), ("->", .operatore),
            ("*", .operatore), ("(", .apre), (")", .chiude), (",", .virgola), (".", .punto), (";", .puntoEVirgola),
            ("?1", .parametro), (":a", .parametro), ("@a", .parametro), ("$a", .parametro), ("-- fine", .commento), ("/* a */", .commento),
            ("/* aperto", .commento), (" \n\t", .spazio), ("'aperto", .sconosciuto), ("\"aperto", .sconosciuto), ("[aperto", .sconosciuto), ("\\", .sconosciuto),
        ]
        for (testo, tipo) in attesi {
            let lista = LettoreSQL.leggi(testo)
            #expect(lista.count == 1 && lista.first?.tipo == tipo, "«\(testo)» letto come \(lista.map { "\($0.tipo) \($0.testo)" })")
        }
    }
}

// MARK: - Testi lunghi e annidati

@Suite("Impaginazione: testi lunghi", .serialized)
struct TestiLunghiTests {
    static let inserimento = "INSERT INTO prodotti (id, nome, prezzo) VALUES "
        + (1...3_000).map { "(\($0), 'Articolo \($0)', \($0 * 10))" }.joined(separator: ", ") + ";"

    private func secondi(_ lavoro: () -> Void) -> Double {
        let inizio = DispatchTime.now().uptimeNanoseconds
        lavoro()
        return Double(DispatchTime.now().uptimeNanoseconds - inizio) / 1e9
    }

    @Test("La lettura di un testo da 100 KB è immediata")
    func lettura() {
        var quanti = 0
        let durata = secondi { quanti = LettoreSQL.leggi(Self.inserimento).count }
        #expect(quanti > 30_000)
        #expect(durata < 1, "\(durata) s")
    }

    /// Il tempo cresce con il quadrato della lunghezza: con il doppio delle righe si aspetta quattro volte tanto.
    @Test("Impaginare un INSERT da 3000 righe non blocca l'interfaccia")
    func inserimentoLungo() {
        var impaginato = ""
        let durata = secondi { impaginato = FormattatoreSQL.formatta(Self.inserimento) }
        #expect(elementi(impaginato) == elementi(Self.inserimento))
        #expect(durata < 1, "\(Self.inserimento.utf8.count / 1_024) KB impaginati in \(durata) s")
    }

    /// SQLite esegue senza problemi 400 sottoquery annidate in FROM: l'impaginazione deve reggere lo stesso testo.
    @Test("Impaginare 400 sottoquery annidate non fa chiudere l'applicazione")
    func annidamentoProfondo() async throws {
        await #expect(processExitsWith: .success) {
            let sql = "SELECT * FROM " + String(repeating: "(SELECT * FROM ", count: 400) + "clienti" + String(repeating: ")", count: 400)
            guard try Materiali.sessione("negozio").esegui(sql).errore == nil else { fatalError("SQLite rifiuta la query di prova") }
            suThreadSecondario { _ = FormattatoreSQL.formatta(sql) }
        }
    }
}
