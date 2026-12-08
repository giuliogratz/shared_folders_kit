"""Trova la cartella dell'app Flutter e ne legge i dati base.

Usato dagli altri script di `tool/` (stessa cartella). Solo libreria standard.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path


def fail(msg: str) -> "None":
    print(f"errore: {msg}", file=sys.stderr)
    sys.exit(1)


def find_app(arg: str | None, cwd: Path | None = None) -> Path:
    """La cartella con `pubspec.yaml` dell'app.

    `--app DIR` se indicata; altrimenti la cartella attuale se è un'app;
    altrimenti l'unica `apps/*/pubspec.yaml` sotto la cartella attuale o la
    radice del repository (la cartella sopra `tool/`).
    """
    here = cwd or Path.cwd()
    if arg:
        app = Path(arg).resolve()
        if not (app / "pubspec.yaml").exists():
            fail(f"{app} non è la cartella di un'app Flutter (manca pubspec.yaml).")
        return app
    if (here / "pubspec.yaml").exists():
        return here.resolve()
    roots = [here, Path(__file__).resolve().parent.parent]
    for root in roots:
        found = sorted(root.glob("apps/*/pubspec.yaml"))
        if len(found) == 1:
            return found[0].parent.resolve()
        if len(found) > 1:
            names = ", ".join(str(f.parent.relative_to(root)) for f in found)
            fail(f"più app in apps/ ({names}): indica quale con --app.")
    fail("non trovo l'app: lancia lo script dalla sua cartella (quella con pubspec.yaml) o usa --app.")


def pubspec_name(app: Path) -> str:
    """Il `name:` del pubspec (è anche il nome dell'eseguibile su Linux e Windows)."""
    m = re.search(r"^name:\s*(\S+)", (app / "pubspec.yaml").read_text(encoding="utf-8"), re.M)
    if not m:
        fail(f"manca `name:` in {app / 'pubspec.yaml'}")
    return m.group(1)


def display_name(slug: str) -> str:
    """`fermento` -> `Fermento`, `mia_app` -> `Mia App`."""
    return " ".join(w.capitalize() for w in re.split(r"[_\-\s]+", slug) if w)
