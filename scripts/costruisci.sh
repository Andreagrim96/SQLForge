#!/bin/bash
# Costruisce SQLForge.app per Intel e Apple Silicon e la mette in un DMG.
#
# Uso: scripts/costruisci.sh [versione]
# Risultato: dist/SQLForge-<versione>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/ambiente.sh

versione=${1:-$(versione)}
dmg="dist/SQLForge-$versione.dmg"
mkdir -p .build dist

compila() {
  swift build -c release --arch "$1" --product SQLForge --scratch-path ".build/$1" > ".build/$1.log" 2>&1 ||
    { tail -40 ".build/$1.log" >&2; return 1; }
  echo "Compilato per $1"
}
compila arm64 & arm=$!
compila x86_64 & intel=$!
wait $arm
wait $intel

# L'app si monta fuori dal progetto: in una cartella seguita da iCloud, macOS aggiunge ai pacchetti
# attributi che la firma non ammette.
cantiere=$(mktemp -d)
trap 'rm -rf "$cantiere"' EXIT
disco="$cantiere/disco"
app="$disco/SQLForge.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create .build/arm64/release/SQLForge .build/x86_64/release/SQLForge -output "$app/Contents/MacOS/SQLForge"
strip -x "$app/Contents/MacOS/SQLForge" 2>/dev/null
# I percorsi degli strumenti di sviluppo non servono a chi usa l'app.
otool -l "$app/Contents/MacOS/SQLForge" | sed -n 's/^ *path \(.*\) (offset .*/\1/p' | sort -u | while read -r percorso; do
  case $percorso in /usr/lib/swift | @loader_path) ;; *) install_name_tool -delete_rpath "$percorso" "$app/Contents/MacOS/SQLForge" 2>/dev/null ;; esac
done
dichiara_sdk "$app/Contents/MacOS/SQLForge"
cp Risorse/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$versione" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${versione##*.}" "$app/Contents/Info.plist"
cp Risorse/SQLForge.icns "$app/Contents/Resources/"
cp -R Risorse/Corso_SQL Risorse/it.lproj "$app/Contents/Resources/"
find "$app" -name .DS_Store -delete
xattr -cr "$app"

# Senza un certificato Developer ID la firma è locale: basta a macOS per avviare l'app,
# ma chi la scarica deve confermare il primo avvio.
codesign --force --sign - "$app" 2>/dev/null
codesign --verify --deep --strict "$app"
for architettura in arm64 x86_64; do
  lipo -archs "$app/Contents/MacOS/SQLForge" | grep -qw "$architettura" || errore "Manca la versione per $architettura."
done

cp "Risorse/Come installare.txt" "$disco/"
ln -s /Applications "$disco/Applicazioni"
for tentativo in 1 2 3; do
  # Sui server di compilazione hdiutil a volte trova il volume occupato: si riprova.
  hdiutil create -quiet -volname SQLForge -srcfolder "$disco" -fs HFS+ -format UDZO -ov "$dmg" && break
  [ "$tentativo" -lt 3 ] || errore "Il DMG non è stato creato."
  sleep 3
done
hdiutil verify -quiet "$dmg"
echo "$dmg"
