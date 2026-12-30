/// Le righe aggiunte alla terza copia, quella che controlla se una risposta vale in generale.
///
/// Sono casi che i dati del corso non contengono: un valore proprio sul confine, una riga che
/// soddisfa solo una delle condizioni, una parità. Se una risposta giusta sui dati del corso qui
/// si comporta in modo diverso dalla soluzione, le manca qualcosa. Le righe servono solo alla
/// correzione: nelle attività e nel simulatore non compaiono.
///
/// Gli identificativi decrescono perché l'ordine di inserimento non coincida mai con quello degli id.
/// Le quantità sono scelte in modo che qualche riga valga esattamente quanto la media: cambiandone una
/// si perde il confronto fra «maggiore» e «maggiore o uguale» in E21.2, E24.2, T6.2 e F5. In T6.2 la media è
/// 37 pezzi: un numero scritto a mano che va bene sulle due serie del corso, da 14 a 36, qui sbaglia.
enum RigheDiControllo {
    /// Quanto aumentano gli identificativi delle righe ripetute. Quelli delle righe aggiunte partono da 2000.
    static let scostamento: Int64 = 1000

    static func per(_ database: String) -> String? { archivi[database] }

    /// Gli indici fanno incontrare a SQLite prima l'id maggiore: a parità di valore, chi non ha
    /// scritto lo spareggio ottiene la riga sbagliata.
    static func indici(_ database: String) -> [String] { ordini[database] ?? [] }

    private static let archivi: [String: String] = [
        "negozio": """
            -- Quattro prodotti con lo stesso valore delle scorte, il più alto: fra loro l'ordine degli id
            -- è diverso da quello di ogni altra colonna.
            UPDATE prodotti SET scorte = 30 WHERE id = 3;
            UPDATE prodotti SET scorte = 3 WHERE id IN (5, 1005);
            UPDATE prodotti SET scorte = 64 WHERE id = 1001;
            UPDATE prodotti SET scorte = 15 WHERE id = 1008;
            -- Un nome che comincia per Pen ma non per Penn.
            UPDATE prodotti SET nome = 'Pendaglio', scorte = 1 WHERE id = 1009;
            -- Nomi di tre lettere che non finiscono in a, un nome più lungo con la a al terzo posto, email
            -- presenti e assenti nelle stesse città, un secondo Bruno.
            INSERT INTO clienti VALUES
                (2005, 'Diana', 'Modena', 'diana@example.org'),
                (2004, 'Ivo', 'Lecce', 'ivo@example.org'),
                (2003, 'Eva', 'Torino', NULL),
                (2002, 'Ugo', 'Milano', 'ugo@example.org'),
                (2001, 'Bruno', 'Bari', 'altro.bruno@example.org');
            -- Prezzi e scorte sui confini delle consegne: 299, 300 e 301; 499, 500 e 501; 999, 1000 e 1001;
            -- un pezzo, dieci, undici. Due coppie di categorie con gli stessi pezzi in totale, una che non ne ha
            -- e una appena sopra la media: chi dimentica quella vuota nel fare la media la perde.
            INSERT INTO prodotti VALUES
                (2015, 'Vaso', 'Giardino', 200, 40),
                (2014, 'Cornice', 'Legno', 700, 0),
                (2013, 'Compasso', 'Disegno', 1500, 7),
                (2012, 'Penna rossa', 'Scrittura', 150, 27),
                (2011, 'Lampada', 'Arredo', 499, 1),
                (2010, 'Gesso', 'Vernici', 50, 1),
                (2009, 'Album', 'Carta', 299, 5),
                (2008, 'Astina', 'Accessori', 150, 1),
                (2007, 'Raccoglitore', 'Carta', 300, 4),
                (2006, 'Evidenziatore', 'Scrittura', 1000, 1),
                (2005, 'Fogli', 'Carta', 301, 0),
                (2004, 'Nastro', 'Ufficio', 1001, 10),
                (2003, 'Colla', 'Ufficio', 501, 10),
                (2002, 'Timbro', 'Tecnico', 500, 11),
                (2001, 'Perno', 'Tecnico', 999, 8);
            -- Un altro febbraio, ordini annullati accanto a quelli pagati, il cliente 7 con un solo ordine
            -- annullato, il cliente 2 con due ordini aperti.
            INSERT INTO ordini VALUES
                (2008, 2, '2026-03-12', 'aperto'),
                (2007, 2005, '2025-03-02', 'pagato'),
                (2003, 2001, '2025-02-10', 'annullato'),
                (2002, 2002, '2025-02-11', 'annullato'),
                (2001, 2004, '2025-02-28', 'pagato'),
                (2004, 2002, '2026-02-15', 'annullato'),
                (2005, 2003, '2025-03-01', 'pagato'),
                (2006, 7, '2026-02-20', 'annullato');
            -- Due righe dello stesso importo nello stesso ordine; tre clienti, in tre città, con lo stesso
            -- incasso: l'ordine dei clienti, delle città e degli ordini è sempre diverso.
            INSERT INTO righe VALUES
                (2008, 1, 1, 150), (2007, 2006, 1, 300), (2007, 2005, 1, 300),
                (2003, 1, 1, 150), (2002, 1, 1, 150), (2001, 2006, 2, 300),
                (2004, 1, 1, 150), (2005, 2006, 1, 600), (2006, 2011, 1, 499);
            """,
        "biblioteca": """
            -- Ogni lettore ai due lati del confine di E23.1 ha una città che non si ripete.
            UPDATE lettori SET citta = 'Trento' WHERE id = 1;
            UPDATE lettori SET citta = 'Siena' WHERE id = 3;
            UPDATE lettori SET citta = 'Udine' WHERE id = 4;
            INSERT INTO lettori VALUES (2001, 'Rita', 'Lecce'), (2000, 'Tea', 'Pisa');
            -- Anni appena fuori dagli intervalli, un genere nuovo, un altro titolo con «on».
            INSERT INTO libri VALUES
                (2004, 'Zodiaco', 'Romanzo', 2017),
                (2003, 'Monti', 'Giallo', 2026),
                (2002, 'Lampi', 'Fumetto', 2019),
                (2001, 'Nodi', 'Saggio', 2021);
            -- Una scadenza il 9 e una il 10 marzo; un reso il giorno stesso della scadenza e uno il giorno
            -- dopo. Dei due libri intitolati Voci uno solo è stato prestato: il titolo non basta a distinguerli.
            INSERT INTO prestiti VALUES
                (2006, 1006, 1006, '2025-06-02', '2025-06-16', '2025-06-12'),
                (2005, 1006, 5, '2025-06-01', '2025-06-15', '2025-06-10'),
                (2004, 2001, 2002, '2026-02-01', '2026-02-15', '2026-02-16'),
                (2003, 1, 2, '2026-02-20', '2026-03-09', NULL),
                (2002, 2001, 2003, '2026-02-24', '2026-03-10', NULL),
                (2001, 2001, 2003, '2026-01-02', '2026-01-16', '2026-01-16');
            """,
        "assistenza": """
            -- Il ticket 9 è chiuso ma ancora senza tecnico.
            UPDATE ticket SET chiusura = '2026-03-05' WHERE id = 9;
            -- «Errore» da solo, una parola che comincia allo stesso modo, due ticket del tecnico 2 con lo
            -- stesso oggetto.
            UPDATE ticket SET oggetto = 'Errore' WHERE id = 1012;
            UPDATE ticket SET oggetto = 'Errata stampa' WHERE id = 8;
            UPDATE ticket SET oggetto = 'Errore rete' WHERE id = 7;
            -- Fra due ticket aperti nello stesso giorno, quello con l'id minore ha il tecnico maggiore.
            UPDATE ticket SET tecnico_id = 1 WHERE id = 1002;
            INSERT INTO tecnici VALUES (2003, 'Dino', 'Pisa'), (2002, 'Rita', 'Bari'), (2001, 'Ugo', 'Roma');
            -- Ogni riga soddisfa solo alcune delle condizioni chieste insieme: urgente ma chiuso, senza
            -- tecnico ma chiuso, «Errore» non all'inizio, un altro febbraio. Un'area che i dati del corso non
            -- hanno: un suo ticket è aperto, di febbraio, perché mostrare anche le aree a zero non è un errore.
            -- Delle due Sara una sola ha un ticket: il nome non basta a distinguerle.
            INSERT INTO ticket VALUES
                (2008, 'Cavo lento', 'Rete', 3, '2025-03-03', '2025-03-04', 1005),
                (2007, 'Linea muta', 'Telefonia', 3, '2026-02-17', NULL, NULL),
                (2006, 'Cuffie mute', 'Telefonia', 1, '2025-04-07', '2025-04-08', NULL),
                (2005, 'Errore vecchio', 'Rete', 3, '2025-01-15', '2025-01-20', NULL),
                (2004, 'Un Errore raro', 'Software', 1, '2026-01-31', NULL, 2003),
                (2003, 'Stampante', 'Hardware', 2, '2025-02-10', '2025-02-12', 2002),
                (2002, 'Errore disco', 'Hardware', 1, '2026-02-03', '2026-02-05', NULL),
                (2001, 'Errore rete', 'Rete', 3, '2026-02-10', NULL, 2);
            -- Tre durate uguali sullo stesso ticket e un ticket senza tecnico con del lavoro registrato.
            INSERT INTO interventi VALUES
                (2008, 2008, 35), (2007, 2007, 45), (2006, 2002, 40), (2005, 2001, 105), (2004, 2001, 105), (2003, 2001, 105),
                (2002, 2003, 95), (2001, 2003, 40);
            """,
    ]

    private static let ordini: [String: [String]] = [
        "negozio": ["clienti(citta, id DESC)", "prodotti(categoria, id DESC)", "ordini(cliente_id, id DESC)",
                    "righe(ordine_id DESC, prodotto_id DESC)"],
        "biblioteca": ["libri(genere, id DESC)", "prestiti(lettore_id, id DESC)", "prestiti(libro_id, id DESC)"],
        "assistenza": ["ticket(tecnico_id, id DESC)", "ticket(area, id DESC)", "interventi(ticket_id, id DESC)"],
    ]
}
