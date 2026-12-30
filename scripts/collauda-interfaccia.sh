#!/bin/bash
# Usa la vera app in una finestra invisibile e ne controlla ogni sezione.
# Le parti hanno profili separati e girano insieme, usando metà dei processori.
#
# Uso: scripts/collauda-interfaccia.sh <eseguibile CollaudoInterfaccia> <cartella delle foto> [parti...]
# Con ASPETTO=Chiaro o ASPETTO=Scuro si sceglie il tema; altrimenti vale quello del sistema.
# REGOLE aggiunge altri divieti a quello di toccare le preferenze di chi usa il Mac.
set -euo pipefail

eseguibile=$1
foto=$2
shift 2
parti=("$@")
if [ ${#parti[@]} -eq 0 ]; then
  # Prima le più lunghe, così finiscono tutte quasi insieme.
  parti=(1-8 9-16 17-24 25-32 esame verifica percorso appunti pratica stretta inizio aiuti stampa simulatore riavvio contorno)
fi
mkdir -p "$foto"
foto=$(cd "$foto" && pwd)
# Ogni prova parte da preferenze vuote e le dimentica alla fine.
regole="(version 1)(allow default)(deny user-preference-write)(deny file-write* (subpath \"$HOME/Library/Preferences\"))${REGOLE:-}"
export eseguibile foto regole ASPETTO="${ASPETTO:-}"

prova() {
  # Con un mouse le barre di scorrimento sono sempre visibili e tolgono spazio: nella finestra piccola è il caso peggiore.
  [ "$1" = stretta ] && barre=Always || barre=Automatic
  sandbox-exec -p "$regole" "$eseguibile" "$foto" "$1" "$2" -AppleShowScrollBars $barre ${ASPETTO:+-aspetto "$ASPETTO"}
}

una() {
  parte=$1
  # Anche il resto della cartella Libreria è provvisorio.
  export CFFIXED_USER_HOME="$foto/casa-$parte"
  mkdir -p "$CFFIXED_USER_HOME/Library"
  esito=0
  if [ "$parte" = riavvio ]; then
    { prova scrivi-e-chiudi profilo-comune && prova ripresa profilo-comune; } > "$foto/$parte.log" 2>&1 || esito=$?
  else
    prova "$parte" "profilo-$parte" > "$foto/$parte.log" 2>&1 || esito=$?
  fi
  grep -E '✗|controlli|secondi' "$foto/$parte.log" || tail -5 "$foto/$parte.log"
  [ $esito -eq 0 ] || echo "  $parte: uscita $esito"
  return $esito
}
export -f prova una

insieme=$(($(sysctl -n hw.ncpu) / 2))
insieme=$((insieme < 2 ? 2 : insieme > 6 ? 6 : insieme))
printf '%s\n' "${parti[@]}" | xargs -P $insieme -I{} bash -c 'una "$1"' _ {}
