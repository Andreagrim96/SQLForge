#!/bin/bash
# Pubblica l'ultimo commit di main con il suo DMG. Va eseguito dopo ogni commit.
#
# Uso: scripts/pubblica.sh
# Prova il codice, costruisce il DMG, prova anche quello e poi pubblica: se qualcosa non riesce
# si ferma prima di toccare GitHub.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/ambiente.sh

[ "$(git branch --show-current)" = main ] || errore "Le versioni si pubblicano dal ramo main."
[ -z "$(git status --porcelain)" ] || errore "Ci sono modifiche fuori dal commit: registrale o mettile da parte."
gh auth status > /dev/null 2>&1 || errore "Accedi a GitHub con: gh auth login"
git fetch --quiet origin
if git rev-parse --verify --quiet origin/main > /dev/null; then
  git merge-base --is-ancestor origin/main HEAD || errore "Su GitHub ci sono commit che qui mancano: prima esegui git pull."
fi

commit=$(git rev-parse HEAD)
versione=$(versione)
dmg="dist/SQLForge-$versione.dmg"
scripts/prova.sh
scripts/costruisci.sh "$versione"
scripts/prova-dmg.sh "$dmg" inizio contorno pratica simulatore stampa
# Le prove durano minuti: il DMG deve contenere proprio il commit che si pubblica.
[ "$(git rev-parse HEAD)" = "$commit" ] && [ -z "$(git status --porcelain)" ] ||
  errore "Il progetto è cambiato durante le prove: rilancia lo script."

# Prima il commit, attraverso la sua etichetta, poi il DMG e infine main: quando il controllo su
# GitHub parte, la versione c'è già. Un deposito ancora vuoto ha bisogno di main per primo.
git rev-parse --verify --quiet origin/main > /dev/null || git push --quiet origin main
git tag --force "v$versione" > /dev/null
git push --quiet --force origin "refs/tags/v$versione"
scripts/rilascia.sh "$versione" "$dmg"
git push --quiet origin main
gh release view "v$versione" --json url --jq .url
