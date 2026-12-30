#!/bin/bash
# Prova l'app così come la riceve chi scarica il DMG: senza rete e senza i file del progetto.
#
# Uso: scripts/prova-dmg.sh <file.dmg> [parti del collaudo dell'interfaccia...]
# Il collaudo dell'interfaccia si fa solo se scripts/prova.sh ne ha già compilato il programma.
set -euo pipefail
dmg=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
shift
cd "$(dirname "$0")/.."
. scripts/ambiente.sh
progetto=$PWD
collaudo="$progetto/.build/collaudo/CollaudoInterfaccia"

cantiere=$(mktemp -d)
trap 'hdiutil detach -quiet "$cantiere/disco" 2>/dev/null || true; rm -rf "$cantiere"' EXIT
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$cantiere/disco" "$dmg" 2>/dev/null ||
  errore "Il DMG non si apre: se è già aperto, espellilo e riprova."
[ -L "$cantiere/disco/Applicazioni" ] || errore "Nel DMG manca il collegamento ad Applicazioni."
ditto "$cantiere/disco/SQLForge.app" "$cantiere/SQLForge.app"
app="$cantiere/SQLForge.app"
eseguibile="$app/Contents/MacOS/SQLForge"

codesign --verify --deep --strict "$app"
[ "$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")" = 13.0 ] || errore "Versione minima di macOS sbagliata."
echo "SQLForge $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"), $(lipo -archs "$eseguibile")"
diff -r -x .DS_Store "$progetto/Risorse/Corso_SQL" "$app/Contents/Resources/Corso_SQL" > /dev/null || errore "I materiali nel DMG non sono quelli del progetto."

# Qui dentro la rete è chiusa e la cartella del progetto non si può leggere.
unset SQLFORGE_CORSO
export REGOLE="(deny network*)(deny file-read* (subpath \"$progetto/Risorse\") (subpath \"$progetto/Sources\"))"
for architettura in arm64 x86_64; do
  arch -$architettura /usr/bin/true 2>/dev/null || { echo "$architettura: non si può provare su questo Mac"; continue; }
  (cd / && sandbox-exec -p "(version 1)(allow default)$REGOLE" arch -$architettura "$eseguibile" --autoverifica)
done

if [ -x "$collaudo" ]; then
  # Il programma di collaudo usa le risorse del pacchetto in cui si trova.
  cp "$collaudo" "$app/Contents/MacOS/CollaudoInterfaccia"
  mkdir -p "$progetto/.build/foto-dmg"
  cd /
  "$progetto/scripts/collauda-interfaccia.sh" "$app/Contents/MacOS/CollaudoInterfaccia" "$progetto/.build/foto-dmg" "$@"
fi
