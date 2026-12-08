#!/usr/bin/env python3
"""Prepara l'app Android per essere distribuita: identificativo e firma.

    python3 tool/android_release.py --app-id io.github.tuonome.fermento   # cambia l'id
    python3 tool/android_release.py                                       # solo la firma
    python3 tool/android_release.py --app DIR                             # app in una sottocartella

Agisce su `android/app/build.gradle.kts` (generato da `flutter create`), in modo
idempotente:

* `--app-id`: imposta `applicationId`. È l'identità dell'app su Android:
  cambiandolo Android la considera un'altra app (si installa accanto alla
  vecchia, con dati propri). Scegli l'id **prima** di usarla davvero.
  Il `namespace` (cioè il package del codice Kotlin) NON si tocca: non ha
  alcun rapporto con l'id.
* firma: il build "release" usa `android/key.properties` se esiste (crealo con
  `tool/android_keystore.py`), altrimenti la chiave di debug, come prima.
  Il testo aggiunto è fra commenti `release-tools:begin` / `release-tools:end`.

Funziona con il Kotlin DSL (`build.gradle.kts`, il default di Flutter da anni);
con un vecchio `build.gradle` (Groovy) si ferma e lo dice.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

from app_paths import fail, find_app

MARK = "release-tools"

PROPS = f"""// {MARK}:begin signing
// Chiave di firma per le versioni "release": android/key.properties (non va nel
// repository). Senza quel file si usa la chiave di debug.
val keystoreProps = Properties().apply {{
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use {{ load(it) }}
}}
// {MARK}:end signing

"""

# `java.util.Properties` scritto per intero non funziona nei file .kts (`java`
# indica l'estensione Java del progetto): serve l'import in cima al file.
IMPORT = "import java.util.Properties\n"

SIGNING_CONFIGS = f"""    // {MARK}:begin signingConfigs
    signingConfigs {{
        create("release") {{
            if (keystoreProps.isNotEmpty()) {{
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
                storeFile = rootProject.file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
            }}
        }}
    }}
    // {MARK}:end signingConfigs

"""

RELEASE_SIGNING = (
    'signingConfig = if (keystoreProps.isNotEmpty()) signingConfigs.getByName("release") '
    'else signingConfigs.getByName("debug")'
)

APP_ID = re.compile(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+")


def patch(text: str, app_id: str | None) -> str:
    if app_id:
        text, n = re.subn(r'applicationId\s*=\s*"[^"]*"', f'applicationId = "{app_id}"', text, count=1)
        if n != 1:
            fail('non trovo `applicationId = "..."` in build.gradle.kts')

    # il blocco delle proprietà si riscrive sempre (versioni vecchie dello script)
    text = re.sub(rf"// {MARK}:begin signing\n.*?// {MARK}:end signing\n\n?", "", text, flags=re.S)
    m = re.search(r"^android\s*\{", text, re.M)
    if not m:
        fail("non trovo il blocco `android {` in build.gradle.kts")
    text = text[: m.start()] + PROPS + text[m.start():]
    if IMPORT not in text:
        text = IMPORT + "\n" + text

    if f"{MARK}:begin signingConfigs" not in text:
        m = re.search(r"^[ \t]*buildTypes\s*\{", text, re.M)
        if not m:
            fail("non trovo il blocco `buildTypes {` in build.gradle.kts")
        text = text[: m.start()] + SIGNING_CONFIGS + text[m.start():]

    if RELEASE_SIGNING not in text:
        text, n = re.subn(
            r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)', RELEASE_SIGNING, text, count=1
        )
        if n != 1:
            fail('non trovo `signingConfig = signingConfigs.getByName("debug")` nel blocco release')
    return text


def write(path: Path, text: str) -> None:
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--app", help="cartella dell'app (con pubspec.yaml); default: quella attuale")
    ap.add_argument("--app-id", help="nuovo applicationId, per esempio io.github.tuonome.fermento")
    a = ap.parse_args(argv)
    if a.app_id and not APP_ID.fullmatch(a.app_id):
        fail("l'id va scritto come `it.tuonome.app`: almeno due parti separate da punti, "
             "minuscole, cifre e _, ogni parte inizia con una lettera")
    app = find_app(a.app)
    gradle = app / "android" / "app" / "build.gradle.kts"
    if not gradle.exists():
        if (app / "android" / "app" / "build.gradle").exists():
            fail("il progetto usa build.gradle (Groovy), non build.gradle.kts: questo script non lo "
                 "modifica. Rigenera android/ con `flutter create --platforms=android .` o aggiungi "
                 "a mano la firma.")
        fail(f"{gradle} non esiste. Lancia prima `flutter create --platforms=android ...`")
    text = gradle.read_text(encoding="utf-8")
    new = patch(text, a.app_id)
    if new != text:
        write(gradle, new)
        print(f"aggiornato {gradle.relative_to(app)}")
    else:
        print(f"già a posto {gradle.relative_to(app)}")
    m = re.search(r'applicationId\s*=\s*"([^"]*)"', new)
    print(f"applicationId: {m.group(1) if m else '?'}")
    if m and m.group(1).startswith("com.example."):
        print("attenzione: è ancora l'id di esempio; cambialo con --app-id prima di usare l'app davvero")
    return 0


if __name__ == "__main__":
    sys.exit(main())
