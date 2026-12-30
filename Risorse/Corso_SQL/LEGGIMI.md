# SQL da zero

Il corso è pensato per chi non ha mai fatto una query. L'obiettivo è ottenere e controllare un rapporto su più tabelle e saper intervenire su una copia di prova. Il materiale usa SQLite. Le funzioni per le date, il comportamento dei tipi e alcune forme sintattiche dipendono da questo motore.

## Da dove iniziare

1. Apri **Manuale_SQL.html** in un browser. Contiene tutto il corso, le tabelle iniziali e le risposte apribili. Funziona offline. Per eseguire le query occorre un ambiente SQLite.
2. Usa **SQL_da_zero.docx** come quaderno modificabile da dare al partecipante. Contiene le stesse lezioni, gli esempi, le consegne e i criteri di valutazione. Le soluzioni degli esercizi restano nel manuale digitale e nelle chiavi di correzione.
3. Per la prima lezione apri una copia di **dati/negozio.sqlite**. Prova `SELECT nome, scorte FROM prodotti;`. Devono esserci dieci righe. Fra queste trovi Penna con 40 pezzi e Matita con zero. La posizione è libera.
4. Per esercitarti sugli altri archivi scegli il nome indicato accanto alla consegna. A ogni nuova attività riparti dai dati iniziali. Le operazioni di una singola prova vanno svolte insieme sulla medesima copia.

## Materiali strutturati

I file JSON sono testi UTF-8. Gli identificativi permettono di abbinare ogni consegna alla sua chiave senza confrontare i titoli. Le spiegazioni e le indicazioni sui singoli valori si riferiscono alla serie iniziale.

| Risorsa | Contenuto |
|---|---|
| contenuti/corso.json | Introduzione, metodo, moduli, lezioni, esempi svolti, esercizi, verifiche, esame, glossario, errori e collegamenti alle fonti |
| contenuti/scenari.json | Tabelle, definizioni SQL, campi, significato, relazioni, numerosità e anteprime |
| contenuti/soluzioni.json | Chiave per ID con risposta esatta o SQL di riferimento, spiegazione ed esiti sui dati iniziali |
| contenuti/valutazione.json | Punteggi, regole di superamento, controlli specifici delle otto prove finali e ripassi per modulo |
| dati/*.sqlite | Tre database distinti e popolati, uno per scenario |
| dati/*.sql | Creazione e popolamento dello stesso scenario in un database vuoto |
| verifica/*_variante.sql | Dati aggiuntivi e modifiche da applicare una volta sulla copia iniziale del relativo scenario |
| verifica/attesi_variante.json | Risultati della seconda serie, organizzati per ID |
| verifica/controlla.py | Riscontro ripetibile dei soli materiali di riferimento |

### Un esempio di abbinamento

Nel primo modulo M1 cerca la prima lezione L01. X01 è il suo esempio svolto. La prima attività E01.1 richiede di mostrare soltanto il nome dei prodotti. Il campo database indica negozio. In soluzioni.json cerca la voce E01.1 e confronta le righe con atteso.letture[0].righe. Sono dieci nomi nei dati iniziali e dodici nella variante. Il criterio righe_con_duplicati lascia libero l'ordine.

I prefissi E, Q, T e F indicano rispettivamente i 96 esercizi di pratica, le 32 domande a risposta singola, le 16 prove SQL di fine modulo e gli 8 compiti dell'esame. Le 8 verifiche comprendono ciascuna 4 domande e 2 prove SQL. La proprietà ripasso indica quali lezioni rivedere dopo un errore. Negli esercizi E la lezione di ripasso si ricava direttamente dal numero fra E e il punto.

## Come correggere una prova

- Esamina la consegna prima di leggere la soluzione. Sono valide più formulazioni SQL. Se il compito impone una tecnica specifica come EXISTS, WITH o UNION ALL, valuta anche il suo uso. Valori copiati a mano o elenchi di id ricavati dal risultato non dimostrano la competenza.
- Ogni lettura in atteso.letture conserva le intestazioni e le righe nell'ordine delle colonne. Per **sequenza** richiedi anche l'ordine delle righe, compresi gli spareggi. Per **righe_con_duplicati** confronta le righe senza vincolo di ordine, conservando il numero di occorrenze. Un ordinamento accidentale non sostituisce un ORDER BY richiesto.
- Rispetta gli alias chiesti nella consegna. Per le altre colonne conta il significato. Confronta esattamente testo, date, conteggi e centesimi. Per i risultati decimali considera equivalenti 3 e 3.0 e tollera scarti di rappresentazione fino a 0,000001. Verifica gli arrotondamenti esplicitamente richiesti. Il valore JSON null rappresenta SQL NULL. È diverso da zero, stringa vuota e testo "NULL".
- Per **stato_e_passaggi** confronta anche ciò che rimane nel database. La proprietà variazioni riporta per tabella le righe scomparse o sostituite in prima e le nuove versioni in dopo, nell'ordine dei campi della tabella. Una tabella omessa conserva tutti i dati. Per identificare le righe usa la chiave, anche composta. Un'operazione annullata può non avere variazioni finali.
- La proprietà controllo contiene una lettura successiva sulla stessa copia. Il suo risultato è in atteso.riscontro. Per EXPLAIN QUERY PLAN il testo è variabile. Il riscontro salvato riguarda il comando controllo_stabile e la struttura dell'indice. Valuta il ragionamento sul piano senza imporre che sia scelto un indice particolare.
- Per le transazioni controlla apertura, operazioni, lettura intermedia quando richiesta, conferma o annullamento e stato finale. Una copia intatta da sola non dimostra l'annullamento. Per le viste verifica colonne e righe su entrambe le versioni. Per le tabelle controlla anche chiavi, vincoli e tipi dichiarati. Le prove_vincoli sono in ordine e si eseguono su una copia sacrificabile dopo la creazione della tabella. La prima deve riuscire e le successive sono errori intenzionali.
- Per ciascuna nuova connessione SQLite attiva `PRAGMA foreign_keys = ON;` prima di aprire transazioni. Usa soltanto archivi didattici isolati. Evita prove sui dati reali. Cambiando dati, stato delle chiavi esterne o data di riferimento si invalidano le attese.
- Durante lo studio lascia un primo tentativo libero, poi rivela il suggerimento e solo alla fine la spiegazione. Dopo la correzione chiedi di rifare il ragionamento sulla variante. Nelle verifiche conserva risposte e suggerimenti per la revisione finale.

## Riscontri rapidi sui dati iniziali

| Controllo | Valore | Che cosa intercetta |
|---|---|---|
| E08.2 | Ticket 4 e 9 | Distinzione fra aperto e senza responsabile |
| E12.2 | Prestito 6 attivo | Confronto inclusivo della scadenza |
| E20.1 | 13.910 centesimi | Prezzo storico e stato pagato |
| E20.2 | Clienti 1 e 6 separati | Raggruppamento per nome anziché per id |
| E28.1 | Prima 12, durante 22, dopo 12 | Mancato annullamento |
| F4 | Tecnico 5 con zero ticket e zero minuti | Perdita delle righe senza corrispondenza |
| F6 | Tecnico del ticket 9 da NULL a 5 e di nuovo NULL | Controllo della transazione e dell'assegnazione |
| F8 | Per il tecnico 1 vince il ticket 5 con 90 minuti | Parità con il ticket 8 |

## Verificare l'integrità dei materiali

Il comando facoltativo `python3 verifica/controlla.py`, eseguito dalla cartella estratta con Python 3.9 o successivo e SQLite 3.35 o successivo, riproduce le sole soluzioni fornite. Usa database temporanei in memoria e legge gli originali in sola lettura. Eseguilo con Python in modalità ordinaria, con i controlli assert attivi.

Il riscontro confronta i file SQLite con gli script iniziali, verifica le relazioni e ripete 32 esempi e 120 compiti pratici su due serie, per 304 esecuzioni di riferimento. È un controllo di coerenza dei materiali distribuiti. Per la valutazione di risposte libere restano indispensabili i criteri sopra indicati. Un confronto su due insiemi di prova non garantisce da solo la correttezza generale della query.

La data didattica è il 10 marzo 2026. Gli importi del negozio sono interi in centesimi. Tutti i nominativi, le richieste, i titoli e le operazioni sono dati simulati. I riferimenti tecnici ufficiali sono raccolti in fondo al manuale e in corso.json.

