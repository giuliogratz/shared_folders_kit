#!/usr/bin/env python3
"""Installa nel progetto Android di un'app lo strato nativo di
`shared_folders_flutter`: accesso ai file (permessi) e ponte verso Dart.

    python3 tool/shared_folders_android_setup.py            # dalla cartella dell'app
    python3 tool/shared_folders_android_setup.py --check    # dice solo se è già installato

(`tool/shared_folders_android_setup.py` dell'app è un breve lanciatore che
trova questo script nel pacchetto: vedi `templates/tool/` del kit.)

Cosa fa, in modo idempotente (si può rilanciare dopo ogni aggiornamento del
kit o dopo aver rigenerato `android/`):

* copia `SharedFoldersPlugin.kt` in `android/app/src/main/kotlin/<package>/`
  (il package è il `namespace` di `android/app/build.gradle(.kts)`);
* registra il plugin nel `MainActivity` (se è quello generato da
  `flutter create` lo riscrive; se è già personalizzato aggiunge una riga in
  `configureFlutterEngine`; se non riesce, dice cosa aggiungere a mano);
* aggiunge al manifest i permessi di archiviazione e
  `requestLegacyExternalStorage` (Android 10). Il testo aggiunto sta fra
  commenti `shared-folders:begin` / `shared-folders:end`; un permesso già
  dichiarato dall'app non viene duplicato;
* se esiste `android_overlay/res/` (le icone prodotte da `tool/make_icons.py`)
  lo copia in `android/app/src/main/res/`, sopra quelle predefinite di Flutter.
  Toglie ciò che definirebbe due volte la stessa risorsa (Gradle rifiuta
  «Duplicate resources»): lo stesso colore in un altro file di `values/`
  (per esempio `ic_launcher_background` in `colors.xml`, come lo crea Android
  Studio) e la stessa icona con un'altra estensione (`ic_launcher.webp` accanto
  a `ic_launcher.png`). Ogni cosa tolta è stampata.

Non serve nessun pacchetto Flutter in più.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

TEMPLATES = Path(__file__).resolve().parent.parent / "android"
MARK = "shared-folders"

# (nome, attributi aggiuntivi)
PERMISSIONS = [
    ("android.permission.MANAGE_EXTERNAL_STORAGE", ""),
    ("android.permission.READ_EXTERNAL_STORAGE", ' android:maxSdkVersion="29"'),
    ("android.permission.WRITE_EXTERNAL_STORAGE", ' android:maxSdkVersion="29"'),
]

REGISTER_LINE = "flutterEngine.plugins.add(SharedFoldersPlugin())"
KOTLIN_FILE = "SharedFoldersPlugin.kt"
IMPORT_ENGINE = "import io.flutter.embedding.engine.FlutterEngine"


class SetupError(Exception):
    pass


# ---------------------------------------------------------------------------
# lettura del progetto


def find_namespace(android_app: Path) -> str | None:
    """Il `namespace` dichiarato nel build.gradle dell'app (è il package vero)."""
    for name in ("build.gradle.kts", "build.gradle"):
        g = android_app / name
        if g.exists():
            m = re.search(r"""namespace\s*=?\s*["']([\w.]+)["']""", g.read_text(encoding="utf-8"))
            if m:
                return m.group(1)
    return None


def find_main_activity(main: Path) -> Path | None:
    hits = sorted(p for p in main.rglob("MainActivity.*") if p.suffix in (".kt", ".java"))
    return hits[0] if hits else None


def package_of(source: str) -> str | None:
    m = re.search(r"^\s*package\s+([\w.]+)", source, re.M)
    return m.group(1) if m else None


def template(name: str, pkg: str) -> str:
    path = TEMPLATES / (name + ".tmpl")
    if not path.exists():
        raise SetupError(f"manca il modello {path}")
    src = path.read_text(encoding="utf-8")
    new, n = re.subn(r"^package\s+\S+", f"package {pkg}", src, count=1, flags=re.M)
    if n != 1:
        raise SetupError(f"{path.name} non ha la riga `package`")
    return new


def write(path: Path, text: str) -> None:
    """Scrive sempre con fine riga LF (anche su Windows), come vuole .gitattributes."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


# ---------------------------------------------------------------------------
# MainActivity


def add_import(text: str, line: str) -> str:
    if line in text:
        return text
    imports = list(re.finditer(r"^import .*$", text, re.M))
    if imports:
        i = imports[-1].end()
        return text[:i] + "\n" + line + text[i:]
    m = re.search(r"^\s*package\s+[\w.]+.*$", text, re.M)
    if not m:
        raise SetupError("MainActivity senza riga `package`")
    return text[: m.end()] + "\n\n" + line + text[m.end():]


def registration(indent: str) -> str:
    return (
        f"{indent}// {MARK}:begin\n"
        f"{indent}{REGISTER_LINE}\n"
        f"{indent}// {MARK}:end\n"
    )


def patch_main_activity(text: str, pkg: str) -> tuple[str, str]:
    """Restituisce (nuovo testo, esito). Esito: 'ok', 'gia' o 'manuale'."""
    if f"{MARK}:begin" in text or "SharedFoldersPlugin" in text:
        return text, "gia"

    # 1. la classe generata da `flutter create`: senza corpo
    m = re.search(
        r"^class\s+MainActivity\s*:\s*(FlutterActivity|FlutterFragmentActivity)\(\)[ \t]*$",
        text,
        re.M,
    )
    if m:
        body = (
            f"class MainActivity : {m.group(1)}() {{\n"
            "    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {\n"
            "        super.configureFlutterEngine(flutterEngine)\n"
            f"{registration('        ')}"
            "    }\n"
            "}"
        )
        text = text[: m.start()] + body + text[m.end():]
        return add_import(text, IMPORT_ENGINE), "ok"

    # 2. già personalizzata, con configureFlutterEngine: dopo la chiamata a super
    m = re.search(
        r"override\s+fun\s+configureFlutterEngine\(\s*(\w+)\s*:\s*FlutterEngine\s*\)\s*\{",
        text,
    )
    if m:
        engine = m.group(1)
        sup = re.search(rf"^([ \t]*)super\.configureFlutterEngine\(\s*{engine}\s*\)[ \t]*$", text[m.end():], re.M)
        if sup:
            at = m.end() + sup.end()
            line = registration(sup.group(1)).replace("flutterEngine.", f"{engine}.")
            return text[:at] + "\n" + line.rstrip("\n") + text[at:], "ok"
        return text, "manuale"

    # 3. classe con corpo ma senza configureFlutterEngine
    m = re.search(
        r"^class\s+MainActivity\s*:\s*(FlutterActivity|FlutterFragmentActivity)\(\)\s*\{[ \t]*$",
        text,
        re.M,
    )
    if m:
        method = (
            "\n    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {\n"
            "        super.configureFlutterEngine(flutterEngine)\n"
            f"{registration('        ')}"
            "    }\n"
        )
        text = text[: m.end()] + method + text[m.end():]
        return add_import(text, IMPORT_ENGINE), "ok"

    return text, "manuale"


MANUAL = f"""\
    Aggiungi a mano, in MainActivity, dopo super.configureFlutterEngine(...):

        {REGISTER_LINE}

    (con `import io.flutter.embedding.engine.FlutterEngine` se manca)."""


# ---------------------------------------------------------------------------
# manifest


def patch_manifest(text: str) -> tuple[str, list[str]]:
    """Aggiunge permessi e archiviazione "legacy". Restituisce (testo, note)."""
    notes: list[str] = []

    # 1. permessi mancanti, prima di <application
    if f"{MARK}:begin permissions" not in text:
        missing = [(n, a) for n, a in PERMISSIONS if f'android:name="{n}"' not in text]
        have = [n for n, _ in PERMISSIONS if all(n != m[0] for m in missing)]
        if have:
            notes.append("permessi già dichiarati: " + ", ".join(h.rsplit(".", 1)[1] for h in have))
        if missing:
            m = re.search(r"^[ \t]*<application\b", text, re.M)
            if not m:
                raise SetupError("nel manifest manca <application>")
            block = f"    <!-- {MARK}:begin permissions -->\n"
            for n, a in missing:
                block += f'    <uses-permission android:name="{n}"{a}/>\n'
            block += f"    <!-- {MARK}:end permissions -->\n\n"
            text = text[: m.start()] + block + text[m.start():]

    # 2. <application ...>: archiviazione "legacy" (Android 10)
    m = re.search(r"<application\b[^>]*>", text)
    if not m:
        raise SetupError("nel manifest manca <application>")
    tag = m.group(0)
    if "requestLegacyExternalStorage" not in tag:
        new = tag.replace("<application", '<application\n        android:requestLegacyExternalStorage="true"', 1)
        text = text[: m.start()] + new + text[m.end():]
    return text, notes


# ---------------------------------------------------------------------------
# comandi


RESOURCE_SUFFIXES = {".png", ".webp", ".jpg", ".jpeg", ".gif", ".xml"}


def drop_value_clashes(src_text: str, dst: Path, app: Path) -> None:
    """Toglie dagli altri file di `values/` i colori che l'overlay definisce (nome uguale)."""
    for name in re.findall(r'<color\s+name="([^"]+)"', src_text):
        n = re.escape(name)
        patterns = (
            rf'^[ \t]*<color\s+name="{n}"[^>]*?(?:/>|>.*?</color>)[ \t]*\n?',
            rf'^[ \t]*<item\s+name="{n}"\s+type="color"[^>]*?(?:/>|>.*?</item>)[ \t]*\n?',
        )
        for other in sorted(dst.parent.glob("*.xml")):
            if other == dst:
                continue
            text = other.read_text(encoding="utf-8")
            new = text
            for pat in patterns:
                new = re.sub(pat, "", new, flags=re.M | re.S)
            if new != text:
                write(other, new)
                print(f"tolto    il colore {name} da {other.relative_to(app)} "
                      f"(è già in {dst.relative_to(app)}: due definizioni fanno fallire Gradle)")


def drop_file_clashes(src: Path, dst: Path, app: Path) -> None:
    """Toglie le copie della stessa risorsa con un'altra estensione (ic_launcher.webp e .png)."""
    for other in sorted(dst.parent.glob(glob_escape(dst.stem) + ".*")):
        if other != dst and other.is_file() and other.suffix.lower() in RESOURCE_SUFFIXES:
            other.unlink()
            print(f"tolto    {other.relative_to(app)} (stessa risorsa di {dst.name}: "
                  "due definizioni fanno fallire Gradle)")


def glob_escape(name: str) -> str:
    return re.sub(r"([\[\]*?])", r"[\1]", name)


def copy_res(app: Path, main: Path) -> int:
    """Copia `android_overlay/res/**` in `android/app/src/main/res/`; restituisce quanti file."""
    src_root = app / "android_overlay" / "res"
    if not src_root.is_dir():
        return 0
    n = 0
    for src in sorted(src_root.rglob("*")):
        if not src.is_file():
            continue
        dst = main / "res" / src.relative_to(src_root)
        dst.parent.mkdir(parents=True, exist_ok=True)
        if dst.parent.name.startswith("values"):
            if src.suffix == ".xml":
                drop_value_clashes(src.read_text(encoding="utf-8"), dst, app)
        elif src.suffix.lower() in RESOURCE_SUFFIXES:
            drop_file_clashes(src, dst, app)
        if src.suffix == ".xml":
            write(dst, src.read_text(encoding="utf-8"))
        else:
            dst.write_bytes(src.read_bytes())
        n += 1
    return n


def installed(app: Path) -> list[str]:
    """Che cosa manca (lista vuota = tutto installato)."""
    main = app / "android" / "app" / "src" / "main"
    problems: list[str] = []
    manifest = main / "AndroidManifest.xml"
    mtext = manifest.read_text(encoding="utf-8") if manifest.exists() else ""
    if not mtext:
        problems.append("manca AndroidManifest.xml")
    else:
        for n, _ in PERMISSIONS:
            if f'android:name="{n}"' not in mtext:
                problems.append(f"permesso {n.rsplit('.', 1)[1]} non dichiarato")
        if "requestLegacyExternalStorage" not in mtext:
            problems.append("manca requestLegacyExternalStorage")
    if not list(main.rglob(KOTLIN_FILE)):
        problems.append(f"manca {KOTLIN_FILE}")
    activity = find_main_activity(main) if main.exists() else None
    if activity is None or "SharedFoldersPlugin" not in activity.read_text(encoding="utf-8"):
        problems.append("il plugin non è registrato in MainActivity")
    return problems


def install(app: Path) -> int:
    android_app = app / "android" / "app"
    main = android_app / "src" / "main"
    manifest = main / "AndroidManifest.xml"
    if not manifest.exists():
        raise SetupError(
            f"{manifest} non esiste. Lancia prima, nella cartella dell'app:\n"
            "  flutter create --platforms=android ."
        )

    activity = find_main_activity(main)
    found = package_of(activity.read_text(encoding="utf-8")) if activity else None
    pkg = find_namespace(android_app) or found
    if not pkg:
        raise SetupError("non riesco a ricavare il package: controlla `namespace` in android/app/build.gradle(.kts)")
    print(f"package  {pkg}")

    target = main / "kotlin" / Path(*pkg.split("."))
    write(target / KOTLIN_FILE, template(KOTLIN_FILE, pkg))
    print(f"scritto  {(target / KOTLIN_FILE).relative_to(app)}")

    manual = False
    if activity is None:
        write(target / "MainActivity.kt", template("MainActivity.kt", pkg))
        print(f"scritto  {(target / 'MainActivity.kt').relative_to(app)}")
    elif activity.suffix == ".java":
        print(f"MainActivity è in Java ({activity.relative_to(app)}): non lo tocco.\n{MANUAL}")
        manual = True
    else:
        text = activity.read_text(encoding="utf-8")
        new, state = patch_main_activity(text, pkg)
        if state == "ok":
            write(activity, new)
            print(f"aggiornato {activity.relative_to(app)}")
        elif state == "gia":
            print(f"già a posto {activity.relative_to(app)}")
        else:
            print(f"MainActivity ha una forma che non so modificare ({activity.relative_to(app)}).\n{MANUAL}")
            manual = True

    n_res = copy_res(app, main)
    if n_res:
        print(f"copiati  {n_res} file di icona in res/")

    mtext = manifest.read_text(encoding="utf-8")
    patched, notes = patch_manifest(mtext)
    if patched != mtext:
        write(manifest, patched)
        print(f"aggiornato {manifest.relative_to(app)}")
    else:
        print(f"già a posto {manifest.relative_to(app)}")
    for n in notes:
        print(f"nota     {n}")

    if manual:
        print("\nQuasi fatto: manca solo il passaggio a mano qui sopra.")
        return 2
    print("\nFatto. Ora: flutter run -d <telefono>")
    return 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Installa lo strato Android di shared_folders_flutter.")
    ap.add_argument("--app", default=".", help="cartella dell'app Flutter (con pubspec.yaml e android/); default: quella attuale")
    ap.add_argument("--check", action="store_true", help="non modifica niente: dice se è già installato")
    args = ap.parse_args(argv)
    app = Path(args.app).resolve()
    if not (app / "pubspec.yaml").exists():
        print(f"errore: {app} non è la cartella di un'app Flutter (manca pubspec.yaml). "
              "Usa --app o lancia lo script da lì.", file=sys.stderr)
        return 1
    try:
        if args.check:
            problems = installed(app)
            if problems:
                print("NON installato:\n - " + "\n - ".join(problems))
                return 1
            print("installato")
            return 0
        return install(app)
    except SetupError as e:
        print(f"errore: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
