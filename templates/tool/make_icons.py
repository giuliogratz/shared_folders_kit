#!/usr/bin/env python3
"""Genera tutte le icone dell'app a partire da una sola immagine.

    python3 tool/make_icons.py [--app DIR] [--master FILE] [--background "#RRGGBB"]

`--master` è un PNG **quadrato** (meglio 1024x1024) col disegno intero
dell'icona; default `assets/icon/<nome>_master.png` (`<nome>` = `name:` del
pubspec). Se il disegno ha lo sfondo trasparente indica `--background` per il
fondo dell'icona adattiva di Android (default: il colore dell'angolo in alto a
sinistra, o bianco se è trasparente).

Serve Pillow (`pip install pillow`) solo per rigenerare le icone; i file
prodotti vanno nel repository, quindi chi compila l'app non ne ha bisogno.

Scrive:
  assets/icon/<nome>_<n>.png (512 256 128 64 48 32) e <nome>.ico (Windows)
  android_overlay/res/       icone Android: mipmap per ogni densità e icona
                             adattiva (primo piano = il disegno al 66%, nella
                             zona sicura; sfondo = tinta unita)

Poi `python3 tool/shared_folders_android_setup.py` (Android: copia
`android_overlay/res` nel progetto) e `python3 tool/icons_install.py`
(Windows e Linux).
"""
from __future__ import annotations

import argparse
import struct
import sys
from io import BytesIO
from pathlib import Path

from app_paths import fail, find_app, pubspec_name

PNG_SIZES = (512, 256, 128, 64, 48, 32)
ICO_SIZES = (16, 24, 32, 48, 64, 128, 256)
MIPMAP = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
# l'icona adattiva è un riquadro di 108dp: 1dp = 1px (mdpi), 1,5 (hdpi), ...
FOREGROUND = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
SAFE = 66 / 108  # la zona sicura (cerchio da 66dp) dentro il riquadro

ADAPTIVE = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
</adaptive-icon>
"""


def load_pillow():
    try:
        from PIL import Image
    except ImportError:
        fail("serve Pillow: `pip install pillow` (solo per rigenerare le icone).")
    return Image


def png_bytes(img) -> bytes:
    b = BytesIO()
    img.save(b, "PNG", optimize=True)
    return b.getvalue()


def write_ico(path: Path, master, sizes=ICO_SIZES) -> None:
    """ICO con voci PNG (ogni misura è ricavata dall'originale, non da un'altra misura)."""
    Image = load_pillow()
    blobs = [(s, png_bytes(master.resize((s, s), Image.LANCZOS))) for s in sizes]
    out = bytearray(struct.pack("<HHH", 0, 1, len(blobs)))
    offset = 6 + 16 * len(blobs)
    for s, data in blobs:
        out += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
    for _, data in blobs:
        out += data
    path.write_bytes(bytes(out))


def background_color(master, given: str | None) -> str:
    """`#RRGGBB`: quello indicato, o l'angolo in alto a sinistra, o bianco."""
    if given:
        g = given.strip()
        if len(g) != 7 or not g.startswith("#"):
            fail("--background va scritto come #RRGGBB")
        int(g[1:], 16)
        return g.upper()
    r, g, b, a = master.getpixel((0, 0))
    if a < 200:
        return "#FFFFFF"
    return f"#{r:02X}{g:02X}{b:02X}"


def write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def generate(app: Path, master_path: Path, background: str | None = None) -> list[Path]:
    Image = load_pillow()
    master = Image.open(master_path).convert("RGBA")
    if master.width != master.height:
        fail(f"{master_path.name} non è quadrata ({master.width}x{master.height})")
    if master.width < 512:
        print(f"attenzione: {master_path.name} è {master.width}px: meglio 1024 per icone nitide")
    slug = pubspec_name(app)
    out: list[Path] = []

    icons = app / "assets" / "icon"
    icons.mkdir(parents=True, exist_ok=True)
    for s in PNG_SIZES:
        p = icons / f"{slug}_{s}.png"
        p.write_bytes(png_bytes(master.resize((s, s), Image.LANCZOS)))
        out.append(p)
    ico = icons / f"{slug}.ico"
    write_ico(ico, master)
    out.append(ico)

    res = app / "android_overlay" / "res"
    for density, s in MIPMAP.items():
        p = res / f"mipmap-{density}" / "ic_launcher.png"
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(png_bytes(master.resize((s, s), Image.LANCZOS)))
        out.append(p)
    for density, box in FOREGROUND.items():
        inner = round(box * SAFE)
        canvas = Image.new("RGBA", (box, box), (0, 0, 0, 0))
        small = master.resize((inner, inner), Image.LANCZOS)
        canvas.paste(small, ((box - inner) // 2, (box - inner) // 2), small)
        p = res / f"drawable-{density}" / "ic_launcher_foreground.png"
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(png_bytes(canvas))
        out.append(p)
    write_text(res / "mipmap-anydpi-v26" / "ic_launcher.xml", ADAPTIVE)
    write_text(
        res / "values" / "ic_launcher_background.xml",
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        f'    <color name="ic_launcher_background">{background_color(master, background)}</color>\n'
        "</resources>\n",
    )
    out += [res / "mipmap-anydpi-v26" / "ic_launcher.xml", res / "values" / "ic_launcher_background.xml"]
    return out


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--app", help="cartella dell'app (con pubspec.yaml); default: quella attuale")
    ap.add_argument("--master", type=Path, help="PNG quadrato di partenza")
    ap.add_argument("--background", help="sfondo dell'icona adattiva, #RRGGBB")
    a = ap.parse_args(argv)
    app = find_app(a.app)
    master = a.master or app / "assets" / "icon" / f"{pubspec_name(app)}_master.png"
    if not master.exists():
        fail(f"manca l'immagine di partenza {master}. Mettila lì o indicala con --master.")
    files = generate(app, master, a.background)
    print(f"scritti {len(files)} file in assets/icon/ e android_overlay/res/")
    return 0


if __name__ == "__main__":
    sys.exit(main())
