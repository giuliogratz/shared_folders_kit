#!/usr/bin/env python3
"""Mette in un'app gli strumenti di rilascio del kit (workflow, script, pacchetto Linux).

    python3 tool/scaffold_app.py /percorso/del/repo-app --app-id io.github.giuliogratz.fermento
    python3 tool/scaffold_app.py /percorso/del/repo-app --app-id ... --app-dir apps/granaio

Cosa scrive nel repository dell'app (`<repo>`):

    <repo>/tool/                       app_paths.py, use_local_kit.py,
                                       shared_folders_android_setup.py,
                                       android_keystore.py, android_release.py,
                                       make_icons.py, icons_install.py
    <repo>/.github/workflows/          ci.yml, release.yml (con nome, id, versione di Flutter)
    <repo>/packaging/linux/install.sh  installazione per l'utente su Linux

Il nome dell'app (e dell'eseguibile) è il `name:` del suo `pubspec.yaml`.
Un file già presente **non si sovrascrive** (si dice se è uguale o diverso);
`--force` lo sostituisce. `--dry-run` mostra cosa farebbe. Non tocca mai
`.gitignore`: stampa le righe che mancano (le chiavi di firma NON devono finire
su Git).

Le guide sono in `docs/RILASCIO.md`.
"""
from __future__ import annotations

import argparse
import os
import re
import stat
import sys
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent
TEMPLATES = KIT / "templates"

TOOL_FILES = [
    "app_paths.py",
    "use_local_kit.py",
    "shared_folders_android_setup.py",
    "android_keystore.py",
    "android_release.py",
    "make_icons.py",
    "icons_install.py",
]
GITIGNORE_LINES = [
    "pubspec_overrides.yaml",
    "**/key.properties",
    "**/github-secrets.txt",
    "*.jks",
    "*.keystore",
    "dist/",
]
APP_ID = re.compile(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+")


class ScaffoldError(Exception):
    pass


def pubspec_name(app: Path) -> str:
    f = app / "pubspec.yaml"
    if not f.exists():
        raise ScaffoldError(f"manca {f}: `--app-dir` deve indicare la cartella con pubspec.yaml")
    m = re.search(r"^name:\s*(\S+)", f.read_text(encoding="utf-8"), re.M)
    if not m:
        raise ScaffoldError(f"manca `name:` in {f}")
    return m.group(1)


def display_name(slug: str) -> str:
    return " ".join(w.capitalize() for w in re.split(r"[_\-\s]+", slug) if w)


def render(text: str, values: dict[str, str]) -> str:
    for k, v in values.items():
        text = text.replace(f"@@{k}@@", v)
    left = re.findall(r"@@[A-Z_]+@@", text)
    if left:
        raise ScaffoldError(f"segnaposto non sostituiti: {sorted(set(left))}")
    return text


def rel_posix(target: Path, start: Path) -> str:
    return Path(os.path.relpath(target, start)).as_posix()


def values_for(repo: Path, app_dir: str, a: argparse.Namespace) -> dict[str, str]:
    app = (repo / app_dir).resolve()
    slug = pubspec_name(app)
    if not re.fullmatch(r"[a-z_][a-z0-9_]*", slug):
        raise ScaffoldError(
            f"il nome dell'app nel pubspec è «{slug}»: per Flutter (`flutter create --project-name`) "
            "un nome di pacchetto è fatto solo di minuscole, cifre e _ (per esempio `granaio`). "
            "Con le maiuscole la CI si rompe e su Linux i file delle icone non si trovano "
            "(Linux distingue maiuscole e minuscole, Windows no). Cambia `name:` nel pubspec "
            "(e gli `import 'package:...'` che lo usano) prima di continuare.")
    parts = a.app_id.split(".")
    if parts[-1] != slug:
        print(f"attenzione: l'id termina con «{parts[-1]}», il nome dell'app è «{slug}». "
              "`flutter create` darebbe all'app un package diverso dall'id; non è un errore "
              "(l'id si imposta con android_release.py), ma conviene che coincidano.")
    return {
        "SLUG": slug,
        "NAME": a.name or display_name(slug),
        "APP_ID": a.app_id,
        "ORG": ".".join(parts[:-1]),
        "APP_DIR": app_dir,
        "TOOL": rel_posix(repo / "tool", app),
        "ROOT": rel_posix(repo, app),
        "FLUTTER_VERSION": a.flutter_version,
        "KIT_REPO": a.kit_repo,
        "COMMENT": a.comment or "",
        "CATEGORIES": a.categories,
    }


def plan(repo: Path, values: dict[str, str]) -> list[tuple[Path, str, bool]]:
    """(destinazione, contenuto, eseguibile) di tutti i file da scrivere."""
    out: list[tuple[Path, str, bool]] = []
    for name in TOOL_FILES:
        src = TEMPLATES / "tool" / name
        out.append((repo / "tool" / name, src.read_text(encoding="utf-8"), False))
    for name in ("ci.yml", "release.yml"):
        text = (TEMPLATES / "github" / name).read_text(encoding="utf-8")
        out.append((repo / ".github" / "workflows" / name, render(text, values), False))
    text = (TEMPLATES / "packaging" / "linux" / "install.sh").read_text(encoding="utf-8")
    out.append((repo / "packaging" / "linux" / "install.sh", render(text, values), True))
    return out


def apply(repo: Path, items: list[tuple[Path, str, bool]], force: bool, dry: bool) -> dict[str, int]:
    counts = {"scritti": 0, "uguali": 0, "saltati": 0}
    for dst, content, executable in items:
        rel = dst.relative_to(repo).as_posix()
        if dst.exists():
            current = dst.read_text(encoding="utf-8")
            if current == content:
                print(f"uguale    {rel}")
                counts["uguali"] += 1
                continue
            if not force:
                print(f"DIVERSO   {rel}  (esiste già: non lo sovrascrivo; --force per sostituirlo)")
                counts["saltati"] += 1
                continue
        print(f"{'scriverei' if dry else 'scritto  '} {rel}")
        counts["scritti"] += 1
        if dry:
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        with open(dst, "w", encoding="utf-8", newline="\n") as f:
            f.write(content)
        if executable:
            dst.chmod(dst.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return counts


def missing_gitignore(repo: Path) -> list[str]:
    f = repo / ".gitignore"
    have = {l.strip() for l in f.read_text(encoding="utf-8").splitlines()} if f.exists() else set()
    return [l for l in GITIGNORE_LINES if l not in have]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("repo", type=Path, help="cartella del repository dell'app")
    ap.add_argument("--app-id", required=True, help="applicationId Android, per esempio io.github.giuliogratz.fermento")
    ap.add_argument("--app-dir", default=".", help="cartella dell'app dentro il repository (default: la radice)")
    ap.add_argument("--name", help="nome mostrato (default: il nome del pubspec con la maiuscola)")
    ap.add_argument("--comment", help="descrizione breve per il menu di Linux")
    ap.add_argument("--categories", default="Utility;", help="categorie .desktop (default: Utility;)")
    ap.add_argument("--flutter-version", default="3.47.5", help="versione di Flutter nei workflow")
    ap.add_argument("--kit-repo", default="giuliogratz/shared_folders_kit", help="repository del kit (utente/nome)")
    ap.add_argument("--force", action="store_true", help="sovrascrive i file già presenti")
    ap.add_argument("--dry-run", action="store_true", help="mostra cosa farebbe, senza scrivere")
    a = ap.parse_args(argv)
    try:
        if not APP_ID.fullmatch(a.app_id):
            raise ScaffoldError("l'id va scritto come `io.github.utente.app`: minuscole, cifre e _, "
                                "almeno due parti separate da punti")
        repo = a.repo.resolve()
        if not repo.is_dir():
            raise ScaffoldError(f"{repo} non è una cartella")
        values = values_for(repo, a.app_dir.strip("/") or ".", a)
        items = plan(repo, values)
    except ScaffoldError as e:
        print(f"errore: {e}", file=sys.stderr)
        return 1

    counts = apply(repo, items, a.force, a.dry_run)
    print(f"\n{counts['scritti']} scritti, {counts['uguali']} già uguali, {counts['saltati']} diversi e lasciati com'erano.")
    missing = missing_gitignore(repo)
    if missing:
        print("\nAggiungi a .gitignore (le chiavi di firma NON devono finire su Git):")
        for line in missing:
            print(f"  {line}")
    print("\nOra: segui docs/RILASCIO.md (id e chiave di firma, secrets su GitHub, tag).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
