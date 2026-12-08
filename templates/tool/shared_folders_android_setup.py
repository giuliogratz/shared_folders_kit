#!/usr/bin/env python3
"""Lanciatore di `tool/android_setup.py` del pacchetto `shared_folders_flutter`.

Va copiato nella cartella `tool/` dell'app. Trova il pacchetto (dal repo
condiviso, scaricato da `flutter pub get`) leggendo
`.dart_tool/package_config.json`, così lo script che si esegue è sempre quello
della versione del kit che l'app usa.

    flutter pub get
    python3 tool/shared_folders_android_setup.py              # dalla cartella dell'app
    python3 tool/shared_folders_android_setup.py --check      # dice solo se è installato
    python3 tool/shared_folders_android_setup.py --app apps/granaio   # app in una sottocartella

Gli argomenti passano allo script vero (`--help` li elenca).
"""
from __future__ import annotations

import json
import runpy
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse
from urllib.request import url2pathname

PACKAGE = "shared_folders_flutter"


def app_dir(argv: list[str]) -> Path:
    for i, a in enumerate(argv):
        if a == "--app" and i + 1 < len(argv):
            return Path(argv[i + 1]).resolve()
        if a.startswith("--app="):
            return Path(a.split("=", 1)[1]).resolve()
    return Path.cwd()


def package_root(app: Path) -> Path:
    cfg = app / ".dart_tool" / "package_config.json"
    if not cfg.exists():
        sys.exit(f"errore: manca {cfg}. Lancia prima `flutter pub get` nella cartella dell'app "
                 "(o indica l'app con --app).")
    data = json.loads(cfg.read_text(encoding="utf-8"))
    for p in data.get("packages", []):
        if p.get("name") == PACKAGE:
            uri = p["rootUri"]
            if uri.startswith("file:"):
                return Path(url2pathname(urlparse(uri).path))
            return (cfg.parent / unquote(uri)).resolve()
    sys.exit(f"errore: {PACKAGE} non è fra le dipendenze di {app / 'pubspec.yaml'}.")


def main() -> None:
    root = package_root(app_dir(sys.argv[1:]))
    script = root / "tool" / "android_setup.py"
    if not script.exists():
        sys.exit(f"errore: {script} non esiste: la versione del kit in uso è troppo vecchia?")
    sys.argv = [str(script), *sys.argv[1:]]
    sys.path.insert(0, str(script.parent))
    runpy.run_path(str(script), run_name="__main__")


if __name__ == "__main__":
    main()
