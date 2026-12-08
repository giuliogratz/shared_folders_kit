#!/usr/bin/env python3
"""Usa una copia locale del kit condiviso (shared_folders_kit) invece di quella
su GitHub, per provare una modifica al kit senza pubblicarla.

    python3 tool/use_local_kit.py                  # ../shared_folders_kit
    python3 tool/use_local_kit.py /percorso/kit    # un'altra posizione
    python3 tool/use_local_kit.py --off            # torna a quello di GitHub

Scrive un `pubspec_overrides.yaml` (ignorato da git, deve stare nel
`.gitignore`) accanto a ogni `pubspec.yaml` che usa il kit, direttamente o
tramite un altro pacchetto dello stesso repository. Cerca nella radice del
repository, in `packages/*` e in `apps/*`. Dopo averlo lanciato (e anche dopo
`--off`) esegui `dart pub get` / `flutter pub get`. Non sovrascrive mai un
`pubspec_overrides.yaml` che non ha creato lui.

Copia di `templates/tool/use_local_kit.py` del kit: se la modifichi, modifica
anche quella.
"""
import re
import sys
from pathlib import Path

MARK = "# creato da tool/use_local_kit.py"
ROOT = Path(__file__).resolve().parent.parent
KIT_PACKAGES = ["shared_folders_core", "shared_folders_flutter"]


def pubspecs():
    yield from sorted(ROOT.glob("pubspec.yaml"))
    for pattern in ("packages/*/pubspec.yaml", "apps/*/pubspec.yaml"):
        yield from sorted(ROOT.glob(pattern))


def package_name(text):
    m = re.search(r"^name:\s*(\S+)", text, re.M)
    return m.group(1) if m else None


def depends_on(text, name):
    return re.search(rf"^\s+{re.escape(name)}:", text, re.M) is not None


def affected():
    """Pacchetti che usano il kit, direttamente o attraverso altri pacchetti."""
    texts = {p: p.read_text(encoding="utf-8") for p in pubspecs()}
    names = set(KIT_PACKAGES)
    found = set()
    changed = True
    while changed:
        changed = False
        for p, t in texts.items():
            if p in found:
                continue
            if any(depends_on(t, n) for n in names):
                found.add(p)
                n = package_name(t)
                if n:
                    names.add(n)
                changed = True
    return sorted(found)


def main(argv):
    off = "--off" in argv
    args = [a for a in argv if not a.startswith("--")]
    targets = [p.parent / "pubspec_overrides.yaml" for p in affected()]

    if off:
        for t in targets:
            if t.exists() and t.read_text(encoding="utf-8").startswith(MARK):
                t.unlink()
                print("tolto   ", t.relative_to(ROOT))
        print("\nOra: dart pub get (nei pacchetti) e flutter pub get (nell'app).")
        return 0

    kit = Path(args[0]).expanduser() if args else ROOT.parent / "shared_folders_kit"
    packages = kit / "packages"
    if not (packages / "core" / "pubspec.yaml").exists():
        print(f"Non trovo il kit in {kit} (manca packages/core/pubspec.yaml).")
        print("Indica il percorso:  python3 tool/use_local_kit.py /percorso/kit")
        return 1
    for pubspec in affected():
        t = pubspec.parent / "pubspec_overrides.yaml"
        if t.exists() and not t.read_text(encoding="utf-8").startswith(MARK):
            print("saltato ", t.relative_to(ROOT), "(esiste già, non è mio)")
            continue
        # pub tratta ogni override come una dipendenza: il pacchetto Flutter
        # va indicato solo dove c'è Flutter (un pacchetto Dart puro non si
        # risolverebbe più). Il pacchetto Flutter esiste dal kit 0.2.0.
        flutter_ok = "sdk: flutter" in pubspec.read_text(encoding="utf-8")
        lines = [f"{MARK}: usa il kit locale. Per toglierlo: --off", "dependency_overrides:"]
        for name, folder in (("shared_folders_core", "core"), ("shared_folders_flutter", "flutter")):
            if name == "shared_folders_flutter" and not flutter_ok:
                continue
            if (packages / folder / "pubspec.yaml").exists():
                lines += [f"  {name}:", f"    path: {(packages / folder).resolve().as_posix()}"]
        t.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print("scritto ", t.relative_to(ROOT))
    print(f"\nKit locale: {kit.resolve()}")
    print("Ora: dart pub get (nei pacchetti) e flutter pub get (nell'app).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
