#!/bin/bash
# Mette il DMG di un commit fra le versioni pubblicate su GitHub. La usano pubblica.sh e il server.
#
# Uso: scripts/rilascia.sh <versione> <file.dmg>
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/ambiente.sh
versione=$1
dmg=$2

note=$(mktemp)
trap 'rm -f "$note"' EXIT
{
  git log -1 --format=%s
  echo
  git log -1 --format=%b | sed '/^Co-Authored-By:/d'
  cat <<FINE

**Come installare.** Apri il DMG e trascina SQLForge nella cartella Applicazioni. Se al primo avvio macOS la blocca, apri Impostazioni di Sistema, scegli Privacy e sicurezza e premi «Apri comunque». Serve una volta sola.

Funziona con macOS 13 o successivi, su Mac Intel e Apple Silicon.

SHA-256 del DMG: \`$(shasum -a 256 "$dmg" | cut -d' ' -f1)\`
FINE
} > "$note"

if gh release view "v$versione" > /dev/null 2>&1; then
  gh release upload "v$versione" "$dmg" --clobber
else
  gh release create "v$versione" "$dmg" --target "$(git rev-parse HEAD)" --title "SQLForge $versione" --notes-file "$note" --latest
fi
gh release view "v$versione" --json assets --jq '.assets[].name' | grep -qx "$(basename "$dmg")" || errore "Il DMG non risulta pubblicato."
