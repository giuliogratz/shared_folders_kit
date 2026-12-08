#!/usr/bin/env python3
"""Mette l'icona dell'app nei progetti Windows e Linux generati da `flutter create`.

    python3 tool/icons_install.py            # Windows: sostituisce app_icon.ico
    python3 tool/icons_install.py --linux    # Linux: installa icona e voce di menu
                                             # per l'utente (~/.local/share)

Parametri: `--app DIR`, `--name "Nome"` (nome nel menu), `--comment "..."`,
`--categories "Office;"`, `--exec PERCORSO`.

I file icona sono `assets/icon/<nome>.ico` e `assets/icon/<nome>_<n>.png`
(`<nome>` = `name:` del pubspec; li produce `tool/make_icons.py`).

* Windows: copia `<nome>.ico` in `windows/runner/resources/app_icon.ico`
  (il file che Flutter usa per l'eseguibile e la barra delle applicazioni).
* Linux: Flutter non imposta l'icona da solo. `--linux` copia le PNG in
  `~/.local/share/icons/hicolor/<n>x<n>/apps/<nome>.png` e scrive
  `~/.local/share/applications/<nome>.desktop` che punta all'eseguibile
  compilato (`build/linux/x64/release/bundle/<nome>`, o quello passato con
  `--exec`).

Non serve nessun pacchetto Python.
"""
from __future__ import annotations

import argparse
import os
import shutil
import sys
from pathlib import Path

from app_paths import display_name, fail, find_app, pubspec_name

SIZES = (512, 256, 128, 64, 48, 32)


def windows(app: Path, slug: str) -> Path:
    src = app / "assets" / "icon" / f"{slug}.ico"
    dst = app / "windows" / "runner" / "resources" / "app_icon.ico"
    if not src.exists():
        fail(f"manca {src.relative_to(app)}: lancia prima tool/make_icons.py")
    if not dst.parent.is_dir():
        fail(f"{dst.parent} non esiste. Hai lanciato `flutter create --platforms=windows,...`?")
    shutil.copyfile(src, dst)
    return dst


def desktop_entry(name: str, comment: str, categories: str, exe: Path, slug: str) -> str:
    return (
        "[Desktop Entry]\n"
        "Type=Application\n"
        f"Name={name}\n"
        f"Comment={comment}\n"
        f"Exec={exe}\n"
        f"Icon={slug}\n"
        "Terminal=false\n"
        f"Categories={categories}\n"
    )


def linux(app: Path, slug: str, name: str, comment: str, categories: str, exe: Path) -> Path:
    icons = app / "assets" / "icon"
    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share")
    for s in SIZES:
        src = icons / f"{slug}_{s}.png"
        if not src.exists():
            fail(f"manca {src.relative_to(app)}: lancia prima tool/make_icons.py")
        d = data / "icons" / "hicolor" / f"{s}x{s}" / "apps"
        d.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, d / f"{slug}.png")
    apps = data / "applications"
    apps.mkdir(parents=True, exist_ok=True)
    desktop = apps / f"{slug}.desktop"
    with open(desktop, "w", encoding="utf-8", newline="\n") as f:
        f.write(desktop_entry(name, comment, categories, exe, slug))
    return desktop


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--app", help="cartella dell'app (con pubspec.yaml); default: quella attuale")
    ap.add_argument("--linux", action="store_true", help="installa icona e voce di menu (Linux)")
    ap.add_argument("--exec", type=Path, help="percorso dell'eseguibile per la voce di menu")
    ap.add_argument("--name", help="nome nel menu; default: il nome del pubspec con la maiuscola")
    ap.add_argument("--comment", default="", help="descrizione breve nel menu")
    ap.add_argument("--categories", default="Utility;", help="categorie .desktop, default: Utility;")
    a = ap.parse_args(argv)
    app = find_app(a.app)
    slug = pubspec_name(app)
    if a.linux:
        exe = (a.exec or app / "build" / "linux" / "x64" / "release" / "bundle" / slug).resolve()
        desktop = linux(app, slug, a.name or display_name(slug), a.comment, a.categories, exe)
        print(f"scritto  {desktop}")
        print("Se il menu non si aggiorna: update-desktop-database ~/.local/share/applications")
    else:
        print(f"scritto  {windows(app, slug).relative_to(app)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
