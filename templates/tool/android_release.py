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

Il file può essere già stato toccato (a mano, da un'altra versione di questo
script, da un assistente): nel blocco `release` la riga `signingConfig = ...` viene
sostituita **qualunque cosa contenga** (`debug`, `release`, `signingConfigs["debug"]`,
una condizione...), e se manca viene aggiunta. Un blocco `signingConfigs` scritto
a mano che definisce già «release» si toglie (due definizioni fanno fallire
Gradle) e lo script dice che l'ha fatto. Se il file ha una forma che non si sa
modificare, l'errore mostra il blocco `buildTypes` trovato.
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

SIGNING_CONFIGS_TEXT = f"""    // {MARK}:begin signingConfigs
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


def _skip(text: str, i: int) -> int:
    """Se in `i` comincia un commento o una stringa, l'indice subito dopo; altrimenti `i`."""
    if text.startswith("//", i):
        j = text.find("\n", i)
        return len(text) if j < 0 else j
    if text.startswith("/*", i):
        j = text.find("*/", i + 2)
        return len(text) if j < 0 else j + 2
    if text.startswith('"""', i):
        j = text.find('"""', i + 3)
        return len(text) if j < 0 else j + 3
    if text[i] in "\"'":
        q, j = text[i], i + 1
        while j < len(text) and text[j] != q and text[j] != "\n":
            j += 2 if text[j] == "\\" else 1
        return min(j + 1, len(text))
    return i


def matching_brace(text: str, open_idx: int) -> int:
    """Indice della `}` che chiude la `{` in `open_idx` (ignora commenti e stringhe); -1 se non c'è."""
    depth, i = 0, open_idx
    while i < len(text):
        j = _skip(text, i)
        if j != i:
            i = j
            continue
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def find_block(text: str, header: str, start: int = 0, end: int | None = None) -> tuple[int, int, int] | None:
    """Il primo blocco `header { ... }` fra `start` e `end` (header: regex che finisce con la `{`).

    Ritorna (inizio dell'intestazione, indice della `{`, indice della `}`) o None.
    Le intestazioni scritte dentro un commento di riga si ignorano.
    """
    end = len(text) if end is None else end
    for m in re.finditer(header, text[start:end], re.M):
        a = start + m.start()
        if "//" in text[text.rfind("\n", 0, a) + 1: a]:
            continue
        close = matching_brace(text, start + m.end() - 1)
        return None if close < 0 else (a, start + m.end() - 1, close)
    return None


def statement_end(text: str, i: int) -> int:
    """Fine dell'istruzione che comincia in `i` (dopo il `=`): in genere la fine della riga; va
    avanti se ci sono parentesi aperte, un operatore in coda o un `else`/operatore nella riga dopo."""
    depth, j, n = 0, i, len(text)
    while j < n:
        k = _skip(text, j)
        if k != j:
            j = k
            continue
        c = text[j]
        if c in "({[":
            depth += 1
        elif c in ")}]":
            depth -= 1
        elif c == "\n" and depth <= 0:
            last = re.sub(r"\s*//.*$", "", text[max(i, text.rfind("\n", i, j) + 1): j]).rstrip()
            nxt = text[j:].lstrip()
            if not (re.search(r"(\belse|[+\-*/&|?:.,=])$", last) or re.match(r"(else\b|\?:|&&|\|\||\.)", nxt)):
                return j
        j += 1
    return n


def excerpt(text: str, header: str, lines: int = 25) -> str:
    """Le prime righe del blocco `header`, per i messaggi d'errore."""
    found = find_block(text, header)
    if not found:
        return ""
    block = text[found[0]: found[2] + 1].splitlines()
    shown = block[:lines] + (["    ..."] if len(block) > lines else [])
    return "\n".join("    | " + l for l in shown)


BUILD_TYPES = r"^[ \t]*buildTypes\s*\{"
RELEASE = r"^[ \t]*(?:release|(?:getByName|named)\(\s*\"release\"\s*\))\s*\{"
SIGNING_CONFIGS = r"^[ \t]*signingConfigs\s*\{"
DEFINES_RELEASE = re.compile(r'(?:create|register|getByName|named)\(\s*"release"|^\s*release\s*\{', re.M)


def remove_foreign_release_configs(text: str, notes: list[str]) -> str:
    """Toglie i blocchi `signingConfigs { ... }` non del kit che definiscono già «release»:
    due definizioni dello stesso nome fanno fallire Gradle."""
    pos = 0
    while True:
        found = find_block(text, SIGNING_CONFIGS, pos)
        if not found:
            return text
        a, _brace, close = found
        before = text[:a]
        ours = before.rfind(f"// {MARK}:begin signingConfigs") > before.rfind(f"// {MARK}:end signingConfigs")
        if ours or not DEFINES_RELEASE.search(text[a: close + 1]):
            pos = close + 1
            continue
        end = close + 1
        for _ in range(2):  # la riga di chiusura e una riga vuota
            if text[end: end + 1] == "\n":
                end += 1
        text = text[:a] + text[end:]
        notes.append("tolto il blocco `signingConfigs` scritto a mano, che definiva già «release»: "
                     "la firma è ora quella del kit")
        pos = a


def indent_of(text: str, idx: int) -> str:
    return re.match(r"[ \t]*", text[text.rfind("\n", 0, idx) + 1:]).group(0)


def patch(text: str, app_id: str | None, notes: list[str] | None = None) -> str:
    """Il nuovo testo di build.gradle.kts; in `notes` le modifiche non ovvie fatte a codice altrui."""
    notes = [] if notes is None else notes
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

    text = remove_foreign_release_configs(text, notes)

    bt = find_block(text, BUILD_TYPES)
    if not bt:
        fail("non trovo il blocco `buildTypes {` in build.gradle.kts\n" + excerpt(text, r"^android\s*\{", 40))
    if f"{MARK}:begin signingConfigs" not in text:
        text = text[: bt[0]] + SIGNING_CONFIGS_TEXT + text[bt[0]:]
        bt = find_block(text, BUILD_TYPES)
        assert bt is not None

    rel = find_block(text, RELEASE, bt[1] + 1, bt[2])
    if rel is None:
        ind = indent_of(text, bt[0]) + "    "
        text = text[: bt[1] + 1] + f"\n{ind}release {{\n{ind}    {RELEASE_SIGNING}\n{ind}}}" + text[bt[1] + 1:]
        notes.append("in `buildTypes` mancava il blocco `release { }`: aggiunto")
    else:
        a, brace, close = rel
        sm = re.search(r"^([ \t]*)signingConfig\s*=\s*", text[brace + 1: close], re.M)
        if sm:
            first = brace + 1 + sm.start()
            last = statement_end(text, brace + 1 + sm.end())
            old = text[first + len(sm.group(1)): last].strip()
            if old != RELEASE_SIGNING:
                text = text[:first] + sm.group(1) + RELEASE_SIGNING + text[last:]
                if old != 'signingConfig = signingConfigs.getByName("debug")':
                    notes.append(f"nel blocco release `{old}` sostituito con la firma del kit")
        else:
            ind = indent_of(text, a) + "    "
            text = text[: brace + 1] + f"\n{ind}{RELEASE_SIGNING}" + text[brace + 1:]
            notes.append("nel blocco release mancava `signingConfig`: aggiunto")

    # controllo finale: meglio fermarsi che scrivere un file che Gradle rifiuta
    problems = []
    if text.count('create("release")') != 1:
        problems.append('`create("release")` deve comparire una volta sola')
    if text.count(RELEASE_SIGNING) != 1:
        problems.append("la riga della firma non compare una volta sola")
    if problems:
        fail("build.gradle.kts ha una forma che non so sistemare da solo ("
             + "; ".join(problems) + ").\n" + excerpt(text, BUILD_TYPES)
             + "\nCorreggilo a mano (o incolla il file in una chat) e rilancia.")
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
    notes: list[str] = []
    new = patch(text, a.app_id, notes)
    for n in notes:
        print(f"nota: {n}")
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
