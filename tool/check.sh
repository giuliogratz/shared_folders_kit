#!/usr/bin/env bash
# Esegue, per ogni pacchetto di packages/, risoluzione delle dipendenze, controllo del
# formato, analisi statica e test; poi le prove degli script Python. NON si ferma
# al primo errore: alla fine stampa un riepilogo di tutti i passaggi falliti.
#
# I pacchetti che usano Flutter si controllano solo se `flutter` è nel PATH
# (altrimenti si saltano e lo dice); lì il nucleo si prende da ../core invece
# che dal tag su GitHub.
#
# Uso:   bash tool/check.sh
# Per salvare l'output da mandare a chi ti aiuta:
#        bash tool/check.sh 2>&1 | tee check.log
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
failed=()
skipped=()

for pkg in "$root"/packages/*/; do
  name="$(basename "$pkg")"
  echo
  echo "=== $name"
  cd "$pkg" || continue

  if grep -q 'sdk: flutter' pubspec.yaml; then
    if ! command -v flutter >/dev/null 2>&1; then
      echo "(saltato: serve Flutter, che qui non c'è)"
      skipped+=("$name: serve Flutter")
      continue
    fi
    if [ ! -e pubspec_overrides.yaml ]; then
      printf '# creato da tool/check.sh: il nucleo locale invece del tag su GitHub\ndependency_overrides:\n  shared_folders_core:\n    path: ../core\n' > pubspec_overrides.yaml
    fi
    if ! flutter pub get; then
      failed+=("$name: flutter pub get")
      continue
    fi
    dart format --output=none --set-exit-if-changed . || failed+=("$name: formato (dart format .)")
    flutter analyze --fatal-infos || failed+=("$name: analisi statica (flutter analyze)")
    if [ -d test ]; then
      flutter test || failed+=("$name: test (flutter test)")
    fi
    continue
  fi

  if ! dart pub get; then
    failed+=("$name: dart pub get")
    continue
  fi
  dart format --output=none --set-exit-if-changed . || failed+=("$name: formato (dart format .)")
  dart analyze --fatal-infos || failed+=("$name: analisi statica (dart analyze)")
  dart test || failed+=("$name: test (dart test)")
done

# Script Python (installazione Android, cambio di versione): solo libreria standard.
py="$(command -v python3 || command -v python || true)"
if [ -n "$py" ]; then
  for dir in tool templates/tool packages/flutter/tool; do
    echo
    echo "=== python: $dir"
    "$py" -m unittest discover -s "$root/$dir" -p 'test_*.py' || failed+=("python: $dir")
  done
else
  skipped+=("script Python: python3 non trovato")
fi

echo
if [ ${#skipped[@]} -gt 0 ]; then
  echo "=== SALTATI"
  printf ' - %s\n' "${skipped[@]}"
  echo
fi
if [ ${#failed[@]} -gt 0 ]; then
  echo "=== RIEPILOGO: passaggi falliti"
  printf ' - %s\n' "${failed[@]}"
  exit 1
fi
echo "Tutto ok."
