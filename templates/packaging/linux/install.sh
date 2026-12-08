#!/bin/sh
# Installa @@NAME@@ per l'utente corrente: voce nel menu delle applicazioni e icona.
# Non copia il programma: resta in questa cartella (spostala dove vuoi PRIMA di
# lanciare lo script; se la sposti dopo, rilancialo).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}

for s in 512 256 128 64 48 32; do
  d="$data/icons/hicolor/${s}x${s}/apps"
  mkdir -p "$d"
  cp "$here/icons/@@SLUG@@_$s.png" "$d/@@SLUG@@.png"
done

mkdir -p "$data/applications"
cat > "$data/applications/@@SLUG@@.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=@@NAME@@
Comment=@@COMMENT@@
Exec=$here/@@SLUG@@
Icon=@@SLUG@@
Terminal=false
Categories=@@CATEGORIES@@
DESKTOP

command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$data/applications" || true
echo "Fatto: cerca \"@@NAME@@\" nel menu delle applicazioni."
