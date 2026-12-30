#!/bin/bash
# Elenca i commit di un invio che su GitHub non hanno ancora il DMG, nel formato che serve a dmg.yml.
#
# Uso: scripts/senza-dmg.sh <commit prima dell'invio> <ultimo commit>
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/ambiente.sh
prima=$1
ultimo=$2

# Il primo invio di un ramo, o uno che ne riscrive la storia, non ha un prima: conta l'ultimo commit.
if git merge-base --is-ancestor "$prima" "$ultimo" 2>/dev/null; then
  inviati=$(git rev-list --reverse --first-parent "$prima..$ultimo")
else
  inviati=$(git rev-parse "$ultimo")
fi

mancanti() {
  local elenco=""
  for commit in $inviati; do
    numero=$(versione "$commit")
    # Una bozza non la vede nessuno: è una pubblicazione rimasta a metà.
    pubblicato=$(gh release view "v$numero" --json isDraft,assets \
      --jq '(.isDraft | not) and any(.assets[].name; endswith(".dmg"))' 2>/dev/null || true)
    [ "$pubblicato" = true ] || elenco="$elenco,{\"versione\":\"$numero\",\"commit\":\"$commit\"}"
  done
  echo "[${elenco#,}]"
}

# Una pubblicazione dal Mac può essere ancora in corso.
for tentativo in 1 2 3 4 5 6; do
  esito=$(mancanti)
  [ "$esito" != "[]" ] && [ "$tentativo" -lt 6 ] || break
  sleep "${ATTESA:-15}"
done
echo "$esito"
