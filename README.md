# SQLForge

Un'app per Mac per imparare SQL da zero, in italiano. Si legge la spiegazione, si scrive l'interrogazione e la si prova subito su un archivio vero, senza installare altro e senza internet.

![La pagina di una lezione, con la teoria, l'esempio e il risultato](Risorse/schermata.png)

## Installare

1. Scarica il file `.dmg` dall'[ultima versione](../../releases/latest).
2. Aprilo e trascina SQLForge nella cartella Applicazioni.
3. Al primo avvio macOS può bloccare l'app, perché non passa dall'App Store. Apri Impostazioni di Sistema, scegli Privacy e sicurezza e premi «Apri comunque». Serve una volta sola.

Funziona con macOS 13 o successivi, su Mac Intel e Apple Silicon.

## Che cosa contiene

- 32 lezioni in 8 moduli: teoria, esempio da eseguire e modificare, errori da evitare e tre esercizi ciascuna.
- 8 verifiche di modulo e un esame finale, con la revisione di ogni risposta.
- Un simulatore per scrivere qualsiasi interrogazione sui tre archivi del corso: negozio, biblioteca e assistenza.
- Correzione automatica: conta il risultato, non la forma della scrittura.
- Errori spiegati in italiano con il loro rimedio, e un avviso quando un comando funziona ma non fa ciò che sembra.
- Appunti personali, collegati alle lezioni.
- Stampa di lezioni, esercizi, verifiche, soluzioni e appunti, anche in PDF.

Ogni esercizio lavora su una copia nuova dei dati, quindi non si può rovinare nulla. Progressi e appunti restano sul Mac, in `~/Library/Application Support/SQLForge`.

## Sviluppo

Il programma è scritto in Swift, senza librerie esterne. Serve Xcode 26 o successivo.

| Comando | Che cosa fa |
| --- | --- |
| `scripts/prova.sh` | Esegue i test, controlla i materiali del corso e usa l'app come farebbe una persona |
| `scripts/costruisci.sh` | Crea l'app per Intel e Apple Silicon e la mette in `dist/SQLForge-<versione>.dmg` |
| `scripts/prova-dmg.sh <file.dmg>` | Prova l'app del DMG senza rete e senza i file del progetto |
| `scripts/pubblica.sh` | Esegue tutto quanto sopra, poi pubblica su GitHub l'ultimo commit con il suo DMG |

In Xcode apri `Package.swift` e scegli lo schema SQLForge. Per avviare l'app da lì aggiungi allo schema la variabile d'ambiente `SQLFORGE_CORSO`, con il percorso completo di `Risorse/Corso_SQL`: solo nell'app costruita dagli script il corso è già dentro.

### Una versione per ogni commit

Dopo ogni commit su `main` si esegue `scripts/pubblica.sh`. Il numero di versione è `1.0.` seguito dal numero di commit. Se un commit arriva su GitHub senza passare dallo script, il DMG lo costruisce [GitHub Actions](.github/workflows/dmg.yml).

[Prova su altri Mac](.github/workflows/altri-mac.yml) scarica l'ultimo DMG e lo prova su un Mac di GitHub, anche Intel. Si avvia a mano dalla pagina Actions.

### Dove si trovano le cose

| Cartella | Contenuto |
| --- | --- |
| [Risorse/Corso_SQL](Risorse/Corso_SQL) | Testi, archivi e valori attesi del corso, identici agli originali |
| [Sources/SQLForgeCore](Sources/SQLForgeCore) | Lettura del corso, motore SQL isolato, correzione, progressi |
| [Sources/SQLForgeUI](Sources/SQLForgeUI) | Finestre, editor, stampa |
| [Tests](Tests) | Test automatici e collaudo dell'interfaccia |

Il corso si aggiorna sostituendo i file in `Risorse/Corso_SQL`. All'avvio l'app controlla che non manchi nulla: se un file è incompleto spiega che cosa non va e non apre il corso a metà. I test riconoscono i file dalla loro impronta, per accorgersi di una modifica involontaria: dopo un aggiornamento vanno scritte quelle nuove in [ContenutiTests.swift](Tests/SQLForgeCoreTests/ContenutiTests.swift).
