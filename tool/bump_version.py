#!/usr/bin/env python3
"""Cambia la versione del kit in tutti i punti in cui compare.

    python3 tool/bump_version.py 0.3.0

Aggiorna `version:` dei pacchetti in `packages/*/pubspec.yaml` e il `ref:`
con cui `packages/flutter` richiede `packages/core` (deve essere sempre il tag
della stessa versione). Poi stampa i comandi per pubblicare: il commit, il
tag `vX.Y.Z` e il push. Non tocca git.

Ricorda di scrivere la voce in CHANGELOG.md.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SEMVER = re.compile(r"^\d+\.\d+\.\d+$")


def bump(root: Path, version: str) -> list[str]:
    """Riscrive i pubspec; restituisce l'elenco dei file cambiati."""
    changed: list[str] = []
    for pubspec in sorted(root.glob("packages/*/pubspec.yaml")):
        text = pubspec.read_text(encoding="utf-8")
        new = re.sub(r"^version:\s*\S+", f"version: {version}", text, count=1, flags=re.M)
        # il ref del kit (solo nelle dipendenze `git:` verso shared_folders_kit)
        new = re.sub(
            r"(url:\s*\S*shared_folders_kit\S*\s+path:\s*\S+\s+ref:\s*)v\d+\.\d+\.\d+",
            rf"\g<1>v{version}",
            new,
        )
        if new != text:
            with open(pubspec, "w", encoding="utf-8", newline="\n") as f:
                f.write(new)
            changed.append(str(pubspec.relative_to(root)))
    return changed


def main(argv: list[str]) -> int:
    if len(argv) != 1 or not SEMVER.match(argv[0]):
        print("uso: python3 tool/bump_version.py X.Y.Z   (per esempio 0.3.0)", file=sys.stderr)
        return 1
    version = argv[0]
    changed = bump(ROOT, version)
    if not changed:
        print(f"niente da cambiare: la versione è già {version}")
    for c in changed:
        print("aggiornato", c)
    print(
        "\nOra, dopo aver scritto CHANGELOG.md:\n"
        f"  git add -A && git commit -m \"Versione {version}\"\n"
        f"  git tag v{version}\n"
        f"  git push origin main v{version}\n"
        f"\nNelle app: cambia `ref: v{version}` (identico in tutti i pubspec che\n"
        "usano il kit) e lancia flutter pub get."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
