#!/bin/bash
# Esegue i controlli sul codice: test automatici, materiali del corso e uso della vera app.
#
# Uso: scripts/prova.sh [--senza-interfaccia]
# Le foto delle schermate finiscono in .build/foto.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/ambiente.sh
export SQLFORGE_CORSO="$PWD/Risorse/Corso_SQL"
mkdir -p .build/collaudo

swift build --build-tests > .build/prova.log 2>&1 || { grep -E "error" .build/prova.log | head -20 >&2; errore "La compilazione non è riuscita."; }
prodotti=$(swift build --show-bin-path)
cp "$prodotti/CollaudoInterfaccia" .build/collaudo/CollaudoInterfaccia
dichiara_sdk .build/collaudo/CollaudoInterfaccia
codesign --force --sign - .build/collaudo/CollaudoInterfaccia 2>/dev/null

# I tre controlli non dipendono l'uno dall'altro.
test_automatici() {
  swift test --skip-build > .build/test.log 2>&1 || { grep -E "✘|error:" .build/test.log | head -40 >&2; return 1; }
  grep -E "Test run with" .build/test.log
}
interfaccia() {
  [ "${1:-}" = --senza-interfaccia ] || scripts/collauda-interfaccia.sh .build/collaudo/CollaudoInterfaccia .build/foto
}
test_automatici & uno=$!
"$prodotti/SQLForge" --autoverifica & due=$!
interfaccia "$@" & tre=$!
esito=0
for processo in $uno $due $tre; do wait $processo || esito=1; done
[ $esito = 0 ] || errore "Qualche controllo non è riuscito."
echo "Tutti i controlli sono riusciti."
