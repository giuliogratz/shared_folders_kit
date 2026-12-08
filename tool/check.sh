#!/usr/bin/env bash
# Esegue, per ogni pacchetto di packages/, risoluzione delle dipendenze, controllo del
# formato, analisi statica e test. NON si ferma al primo errore: alla fine
# stampa un riepilogo di tutti i passaggi falliti.
#
# Uso:   bash tool/check.sh
# Per salvare l'output da mandare a chi ti aiuta:
#        bash tool/check.sh 2>&1 | tee check.log
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
failed=()

for pkg in "$root"/packages/*/; do
  name="$(basename "$pkg")"
  echo
  echo "=== $name"
  cd "$pkg" || continue

  if ! dart pub get; then
    failed+=("$name: dart pub get")
    continue
  fi
  dart format --output=none --set-exit-if-changed . || failed+=("$name: formato (dart format .)")
  dart analyze --fatal-infos || failed+=("$name: analisi statica (dart analyze)")
  dart test || failed+=("$name: test (dart test)")
done

echo
if [ ${#failed[@]} -gt 0 ]; then
  echo "=== RIEPILOGO: passaggi falliti"
  printf ' - %s\n' "${failed[@]}"
  exit 1
fi
echo "Tutto ok."
