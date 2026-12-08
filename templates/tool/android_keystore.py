#!/usr/bin/env python3
"""Crea la chiave con cui firmare l'app Android (una volta sola).

    python3 tool/android_keystore.py [--app DIR] [--alias ALIAS] [--name "Nome"]

Scrive in `<app>/android/`:
  <nome>-release.jks     la chiave
  key.properties         come usarla (letto da build.gradle.kts, vedi android_release.py)
  github-secrets.txt     i valori da mettere nei "secrets" del repository GitHub

`<nome>` è il `name:` del pubspec. Tutti e tre i file sono da escludere da Git
(`.gitignore`). **Conserva una copia della chiave e delle password in un
posto sicuro**: senza la stessa chiave non potrai più aggiornare l'app
installata (andrebbe disinstallata, perdendo i suoi dati).

Serve `keytool`, che fa parte di Java: lo trova nel PATH, in JAVA_HOME o dentro
Android Studio.
"""
from __future__ import annotations

import argparse
import base64
import os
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
             "Non la sovrascrivo: perderla significa non poter più aggiornare l'app.")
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
    b64 = base64.b64encode(jks.read_bytes()).decode()
    with open(android / "github-secrets.txt", "w", encoding="utf-8", newline="\n") as f:
        f.write("Secrets del repository GitHub (Settings -> Secrets and variables -> Actions):\n\n"
                f"ANDROID_KEYSTORE_PASSWORD\n{password}\n\n"
                f"ANDROID_KEY_ALIAS\n{alias}\n\n"
                f"ANDROID_KEYSTORE_BASE64\n{b64}\n")
    return android


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--app", help="cartella dell'app (con pubspec.yaml); default: quella attuale")
    ap.add_argument("--alias", help="alias della chiave; default: il nome del pubspec")
    ap.add_argument("--name", help="nome nel certificato; default: il nome del pubspec con la maiuscola")
    a = ap.parse_args(argv)
    android = create(find_app(a.app), a.alias, a.name)
    print("Creati in", android)
    print("  la chiave (.jks), key.properties, github-secrets.txt")
    print("Fai subito una copia sicura della chiave e delle password (in key.properties).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
