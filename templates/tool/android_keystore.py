#!/usr/bin/env python3
"""Crea la chiave con cui firmare l'app Android (una volta sola).

    python3 tool/android_keystore.py [--app DIR] [--alias ALIAS] [--name "Nome"]
    python3 tool/android_keystore.py --secrets [--app DIR]

Scrive in `<app>/android/`:
  <nome>-release.jks     la chiave
  key.properties         come usarla (letto da build.gradle.kts, vedi android_release.py)
  github-secrets.txt     i valori da mettere nei "secrets" del repository GitHub

`<nome>` è il `name:` del pubspec. Tutti e tre i file sono da escludere da Git
(`.gitignore`). **Conserva una copia della chiave e delle password in un
posto sicuro**: senza la stessa chiave non potrai più aggiornare l'app
installata (andrebbe disinstallata, perdendo i suoi dati).

Con `--secrets` non crea niente: se la chiave c'è già (e `key.properties` con le sue
password) rifà solo `github-secrets.txt`, cioè i tre valori da mettere nei secrets di
GitHub (per esempio perché non li hai mai messi o hai cancellato il file). La chiave
non viene toccata.

Serve `keytool`, che fa parte di Java: lo trova nel PATH, in JAVA_HOME o dentro
Android Studio.
"""
from __future__ import annotations

import argparse
import base64
import os
import re
import secrets
import shutil
import subprocess
import sys
from pathlib import Path

from app_paths import display_name, fail, find_app, pubspec_name


def find_keytool() -> str | None:
    exe = "keytool.exe" if os.name == "nt" else "keytool"
    found = shutil.which("keytool")
    if found:
        return found
    cands: list[Path] = []
    if os.environ.get("JAVA_HOME"):
        cands.append(Path(os.environ["JAVA_HOME"]) / "bin" / exe)
    if os.name == "nt":
        for base in (os.environ.get("ProgramFiles"), os.environ.get("LOCALAPPDATA")):
            if base:
                cands += [Path(base) / "Android" / "Android Studio" / "jbr" / "bin" / exe,
                          Path(base) / "Programs" / "Android Studio" / "jbr" / "bin" / exe]
    elif sys.platform == "darwin":
        cands.append(Path("/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin") / exe)
    else:
        cands += [Path.home() / "android-studio" / "jbr" / "bin" / exe, Path("/opt/android-studio/jbr/bin") / exe]
    for c in cands:
        if c.exists():
            return str(c)
    return None


def create(app: Path, alias: str | None = None, name: str | None = None) -> Path:
    slug = pubspec_name(app)
    alias = alias or slug
    name = name or display_name(slug)
    android = app / "android"
    if not android.is_dir():
        fail(f"{android} non esiste. Lancia prima `flutter create --platforms=android ...`")
    jks = android / f"{slug}-release.jks"
    props = android / "key.properties"
    if jks.exists() or props.exists():
        fail(f"esiste già una chiave ({jks.name} o key.properties). "
             "Non la sovrascrivo: perderla significa non poter più aggiornare l'app.\n"
             "Se ti servono solo i valori per i secrets di GitHub (la CI firma con la chiave di debug "
             "se mancano): `python3 tool/android_keystore.py --secrets`")
    keytool = find_keytool()
    if not keytool:
        fail("non trovo `keytool`. In Android Studio si trova in <cartella>/jbr/bin; "
             "aggiungila al PATH oppure imposta JAVA_HOME.")

    password = secrets.token_urlsafe(18)
    subprocess.run(
        [keytool, "-genkeypair", "-v", "-keystore", str(jks), "-alias", alias,
         "-keyalg", "RSA", "-keysize", "2048", "-validity", "10000",
         "-storetype", "PKCS12", "-storepass", password, "-keypass", password,
         "-dname", f"CN={name}"],
        check=True, stdout=subprocess.DEVNULL,
    )
    with open(props, "w", encoding="utf-8", newline="\n") as f:
        f.write(f"storeFile={jks.name}\nstorePassword={password}\nkeyAlias={alias}\nkeyPassword={password}\n")
    write_secrets(android, jks, password, alias)
    return android


def write_secrets(android: Path, jks: Path, password: str, alias: str) -> Path:
    b64 = base64.b64encode(jks.read_bytes()).decode()
    out = android / "github-secrets.txt"
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("Secrets del repository GitHub (Settings -> Secrets and variables -> Actions):\n\n"
                f"ANDROID_KEYSTORE_PASSWORD\n{password}\n\n"
                f"ANDROID_KEY_ALIAS\n{alias}\n\n"
                f"ANDROID_KEYSTORE_BASE64\n{b64}\n")
    return out


def _unescape(text: str) -> str:
    """Le sequenze con la barra rovesciata di un file .properties (come `java.util.Properties`)."""
    out, i = [], 0
    while i < len(text):
        c = text[i]
        if c != "\\" or i + 1 >= len(text):
            out.append(c)
            i += 1
            continue
        n = text[i + 1]
        if n == "u" and re.fullmatch(r"[0-9a-fA-F]{4}", text[i + 2: i + 6]):
            out.append(chr(int(text[i + 2: i + 6], 16)))
            i += 6
        else:
            out.append({"t": "\t", "n": "\n", "r": "\r", "f": "\f"}.get(n, n))
            i += 2
    return "".join(out)


def read_properties(path: Path) -> dict[str, str]:
    r"""Legge un file .properties come Gradle (`java.util.Properties.load`): `chiave=valore`,
    `chiave:valore` o `chiave valore`; commenti `#`/`!`; righe continuate con `\` in coda;
    `\:`, `\=` e `\\` nei valori (Android Studio scrive i percorsi Windows così:
    `C\:\\Users\\nome\\chiave.jks` vuol dire `C:\Users\nome\chiave.jks`)."""
    logical: list[str] = []
    pending = ""
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.lstrip(" \t\f")
        if not pending and (not line or line[0] in "#!"):
            continue
        slashes = len(line) - len(line.rstrip("\\"))
        if slashes % 2:  # barra finale non raddoppiata: la riga continua
            pending += line[:-1]
            continue
        logical.append(pending + line)
        pending = ""
    if pending:
        logical.append(pending)
    values: dict[str, str] = {}
    for line in logical:
        i = 0
        while i < len(line) and line[i] not in "=: \t\f":
            i += 2 if line[i] == "\\" else 1
        key, rest = line[:i], line[i:].lstrip(" \t\f")
        if rest[:1] in ("=", ":"):
            rest = rest[1:].lstrip(" \t\f")
        values[_unescape(key)] = _unescape(rest)
    return values


def secrets_from_existing(app: Path) -> Path:
    """Rifà `github-secrets.txt` dalla chiave che c'è già, senza toccarla."""
    android = app / "android"
    props = android / "key.properties"
    if not props.exists():
        fail(f"manca {props}: senza le password non posso ricavare i secrets. "
             "Se hai la chiave (.jks) e ricordi password e alias, scrivi key.properties così:\n"
             "  storeFile=<nome>.jks\n  storePassword=<password>\n  keyAlias=<alias>\n  keyPassword=<password>")
    values = read_properties(props)
    missing = [k for k in ("storeFile", "storePassword", "keyAlias") if not values.get(k)]
    if missing:
        fail(f"in key.properties mancano: {', '.join(missing)}")
    jks = (android / values["storeFile"]).resolve()
    if not jks.is_file():
        fail(f"key.properties indica {values['storeFile']} ma {jks} non esiste")
    password, alias = values["storePassword"], values["keyAlias"]
    if values.get("keyPassword", password) != password:
        fail("la password della chiave è diversa da quella dell'archivio: il workflow di release "
             "usa un'unica password (ANDROID_KEYSTORE_PASSWORD) per tutte e due. Fai una copia della "
             "chiave con la stessa password (keytool -importkeystore ...) oppure crea una chiave nuova.")
    keytool = find_keytool()
    if keytool:
        r = subprocess.run([keytool, "-list", "-keystore", str(jks), "-alias", alias, "-storepass", password],
                           capture_output=True, text=True)
        if r.returncode != 0:
            # le righe «Picked up JAVA_TOOL_OPTIONS...» della JVM non sono l'errore
            lines = [l for l in (r.stdout + r.stderr).strip().splitlines() if l and not l.startswith("Picked up")]
            fail(f"la password o l'alias in key.properties non aprono la chiave ({jks.name}); "
                 f"keytool dice: {lines[-1] if lines else '?'}")
    return write_secrets(android, jks, password, alias)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--app", help="cartella dell'app (con pubspec.yaml); default: quella attuale")
    ap.add_argument("--alias", help="alias della chiave; default: il nome del pubspec")
    ap.add_argument("--name", help="nome nel certificato; default: il nome del pubspec con la maiuscola")
    ap.add_argument("--secrets", action="store_true",
                    help="non crea niente: rifà github-secrets.txt dalla chiave già presente")
    a = ap.parse_args(argv)
    if a.secrets:
        out = secrets_from_existing(find_app(a.app))
        print("Scritto", out)
        print("Mettine i tre valori nei secrets del repository GitHub (Settings -> Secrets and variables ->")
        print("Actions), poi cancella il file: contiene la password e la chiave.")
        return 0
    android = create(find_app(a.app), a.alias, a.name)
    print("Creati in", android)
    print("  la chiave (.jks), key.properties, github-secrets.txt")
    print("Fai subito una copia sicura della chiave e delle password (in key.properties).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
