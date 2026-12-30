# Impostazioni comuni agli script. Si include con: . scripts/ambiente.sh

# I test richiedono Xcode 26 o successivo: gli strumenti da riga di comando non bastano. Se quello
# scelto sul Mac non va bene, si usa il più recente installato.
versione_xcode() { plutil -extract CFBundleShortVersionString raw "$1/Contents/version.plist" 2>/dev/null || echo 0; }

if [ "$(uname)" = Darwin ] && [ -z "${DEVELOPER_DIR:-}" ]; then
  scelto=$(xcode-select -p 2>/dev/null || true)
  scelto=$(versione_xcode "${scelto%/Contents/Developer}")
  if [ "${scelto%%.*}" -lt 26 ]; then
    recente=$(for xcode in /Applications/Xcode*.app; do
      [[ $xcode = *beta* ]] || echo "$(versione_xcode "$xcode") $xcode"
    done | sort -V | tail -1)
    # Se non ce n'è uno adatto restano le impostazioni del Mac.
    [ "${recente%%[. ]*}" -ge 26 ] 2>/dev/null && export DEVELOPER_DIR="${recente#* }/Contents/Developer"
  fi
fi

# Ogni commit ha il suo numero di versione. Uso: versione [commit]
versione() { echo "1.0.$(git rev-list --count "${1:-HEAD}" 2>/dev/null || echo 0)"; }

errore() { echo "$1" >&2; exit 1; }

# L'aspetto dei controlli dipende dalla versione dell'SDK dichiarata nell'eseguibile. «swift build» può
# dichiarare quella minima, che dà all'app un aspetto superato: qui si scrive quella usata davvero.
# Uso: dichiara_sdk <eseguibile>. Va fatto prima della firma.
dichiara_sdk() {
  local sdk provvisorio="$1.sdk"
  sdk=$(xcrun --sdk macosx --show-sdk-version)
  vtool -set-build-version macos 13.0 "$sdk" -replace -output "$provvisorio" "$1" 2>/dev/null
  mv "$provvisorio" "$1"
  chmod +x "$1"
}

# Ctrl-C ferma anche i programmi avviati dagli script. Sui server ci pensa GitHub.
[ -n "${CI:-}" ] || trap 'kill 0' INT
