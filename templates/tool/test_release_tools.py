"""Prove degli script di `templates/tool/` su app Flutter finte.

    python3 -m unittest discover -s templates/tool -p 'test_*.py'
"""
from __future__ import annotations

import base64
import contextlib
import io
import os
import stat
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import android_keystore
import android_release
import app_paths
import icons_install
import make_icons

try:
    import PIL  # noqa: F401
    HAVE_PILLOW = True
except ImportError:
    HAVE_PILLOW = False

GRADLE = """\
plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.giuliogratz.fermento"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    defaultConfig {
        // TODO: Specify your own unique Application ID.
        applicationId = "com.example.fermento"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
"""


def run(func, *argv: str) -> tuple[int, str]:
    """Esegue `func(argv)` raccogliendo l'output; sys.exit diventa codice."""
    out, err = io.StringIO(), io.StringIO()
    code = 0
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code = func(list(argv)) or 0
        except SystemExit as e:
            code = e.code if isinstance(e.code, int) else 1
    return code, out.getvalue() + err.getvalue()


def make_app(root: Path, name: str = "fermento", gradle: str | None = GRADLE) -> Path:
    root.mkdir(parents=True, exist_ok=True)
    (root / "pubspec.yaml").write_text(f"name: {name}\n", encoding="utf-8")
    if gradle is not None:
        g = root / "android" / "app"
        g.mkdir(parents=True)
        (g / "build.gradle.kts").write_text(gradle, encoding="utf-8")
    return root


class Tmp(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)


class AppPathsTest(Tmp):
    def test_find_app_esplicita_e_non_valida(self) -> None:
        app = make_app(self.root / "a")
        self.assertEqual(app_paths.find_app(str(app)), app.resolve())
        with self.assertRaises(SystemExit):
            with contextlib.redirect_stderr(io.StringIO()):
                app_paths.find_app(str(self.root / "niente"))

    def test_find_app_cartella_attuale(self) -> None:
        app = make_app(self.root / "a")
        self.assertEqual(app_paths.find_app(None, cwd=app), app.resolve())

    def test_find_app_unica_in_apps(self) -> None:
        make_app(self.root / "apps" / "uno")
        self.assertEqual(app_paths.find_app(None, cwd=self.root), (self.root / "apps" / "uno").resolve())

    def test_find_app_ambigua(self) -> None:
        make_app(self.root / "apps" / "uno")
        make_app(self.root / "apps" / "due")
        err = io.StringIO()
        with self.assertRaises(SystemExit), contextlib.redirect_stderr(err):
            app_paths.find_app(None, cwd=self.root)
        self.assertIn("--app", err.getvalue())

    def test_nomi(self) -> None:
        app = make_app(self.root / "a", name="mia_app")
        self.assertEqual(app_paths.pubspec_name(app), "mia_app")
        self.assertEqual(app_paths.display_name("mia_app"), "Mia App")
        self.assertEqual(app_paths.display_name("fermento"), "Fermento")


class ReleaseTest(Tmp):
    def gradle(self, app: Path) -> str:
        return (app / "android" / "app" / "build.gradle.kts").read_text(encoding="utf-8")

    def test_id_e_firma(self) -> None:
        app = make_app(self.root)
        code, out = run(android_release.main, "--app", str(app), "--app-id", "io.github.giuliogratz.fermento")
        self.assertEqual(code, 0, out)
        g = self.gradle(app)
        self.assertIn('applicationId = "io.github.giuliogratz.fermento"', g)
        self.assertIn('namespace = "io.github.giuliogratz.fermento"', g)
        self.assertTrue(g.startswith("import java.util.Properties\n"))
        self.assertIn("release-tools:begin signing", g)
        self.assertLess(g.index("val keystoreProps"), g.index("android {"))
        self.assertIn('create("release")', g)
        self.assertIn('signingConfigs.getByName("release") else signingConfigs.getByName("debug")', g)
        self.assertNotIn("com.example", out, "id cambiato: nessun avviso")

    def test_idempotente(self) -> None:
        app = make_app(self.root)
        self.assertEqual(run(android_release.main, "--app", str(app), "--app-id", "io.github.giuliogratz.fermento")[0], 0)
        before = self.gradle(app)
        code, out = run(android_release.main, "--app", str(app))
        self.assertEqual(code, 0, out)
        self.assertEqual(self.gradle(app), before)
        self.assertIn("già a posto", out)
        self.assertEqual(before.count("signingConfigs {"), 1)
        self.assertEqual(before.count("import java.util.Properties"), 1)

    def test_senza_app_id_avvisa_dell_id_di_esempio(self) -> None:
        app = make_app(self.root)
        code, out = run(android_release.main, "--app", str(app))
        self.assertEqual(code, 0, out)
        self.assertIn("attenzione", out)
        self.assertIn('applicationId = "com.example.fermento"', self.gradle(app))

    def test_id_non_valido(self) -> None:
        app = make_app(self.root)
        for bad in ("fermento", "Io.github.x", "io..x", "1io.x"):
            code, out = run(android_release.main, "--app", str(app), "--app-id", bad)
            self.assertEqual(code, 1, bad)
        self.assertNotIn("release-tools", self.gradle(app), "con un id sbagliato non si tocca niente")

    def test_groovy_si_ferma_e_lo_dice(self) -> None:
        app = make_app(self.root, gradle=None)
        (app / "android" / "app").mkdir(parents=True)
        (app / "android" / "app" / "build.gradle").write_text("android {}\n", encoding="utf-8")
        code, out = run(android_release.main, "--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("Groovy", out)

    def test_progetto_android_mancante(self) -> None:
        app = make_app(self.root, gradle=None)
        code, out = run(android_release.main, "--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("flutter create", out)


class KeystoreTest(Tmp):
    def fake_keytool(self) -> Path:
        """Un `keytool` finto: scrive il file indicato da -keystore."""
        bindir = self.root / "bin"
        bindir.mkdir()
        py = bindir / "fake_keytool.py"
        py.write_text(
            "import sys\n"
            "a = sys.argv\n"
            "open(a[a.index('-keystore') + 1], 'wb').write(b'FAKE-JKS ' + ' '.join(a).encode())\n",
            encoding="utf-8",
        )
        if os.name == "nt":
            (bindir / "keytool.bat").write_text(f'@python "{py}" %*\n', encoding="utf-8")
        else:
            k = bindir / "keytool"
            k.write_text(f'#!/bin/sh\nexec "{os.sys.executable}" "{py}" "$@"\n', encoding="utf-8")
            k.chmod(k.stat().st_mode | stat.S_IEXEC)
        return bindir

    def test_crea_chiave_e_secrets(self) -> None:
        app = make_app(self.root / "app")
        bindir = self.fake_keytool()
        with mock.patch.dict(os.environ, {"PATH": str(bindir)}):
            code, out = run(android_keystore.main, "--app", str(app))
        self.assertEqual(code, 0, out)
        android = app / "android"
        jks = android / "fermento-release.jks"
        self.assertTrue(jks.exists())
        self.assertIn(b"-dname CN=Fermento", jks.read_bytes())
        self.assertIn(b"-alias fermento", jks.read_bytes())
        props = dict(l.split("=", 1) for l in (android / "key.properties").read_text(encoding="utf-8").splitlines())
        self.assertEqual(props["storeFile"], "fermento-release.jks")
        self.assertEqual(props["keyAlias"], "fermento")
        self.assertEqual(props["storePassword"], props["keyPassword"])
        self.assertGreaterEqual(len(props["storePassword"]), 20)
        secrets_txt = (android / "github-secrets.txt").read_text(encoding="utf-8")
        lines = secrets_txt.splitlines()
        b64 = lines[lines.index("ANDROID_KEYSTORE_BASE64") + 1]
        self.assertEqual(base64.b64decode(b64), jks.read_bytes())
        self.assertIn(props["storePassword"], secrets_txt)

    def test_non_sovrascrive_mai_una_chiave(self) -> None:
        app = make_app(self.root / "app")
        bindir = self.fake_keytool()
        with mock.patch.dict(os.environ, {"PATH": str(bindir)}):
            self.assertEqual(run(android_keystore.main, "--app", str(app))[0], 0)
            before = (app / "android" / "key.properties").read_bytes()
            code, out = run(android_keystore.main, "--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("Non la sovrascrivo", out)
        self.assertEqual((app / "android" / "key.properties").read_bytes(), before)

    def test_alias_e_nome_personalizzati(self) -> None:
        app = make_app(self.root / "app")
        bindir = self.fake_keytool()
        with mock.patch.dict(os.environ, {"PATH": str(bindir)}):
            code, out = run(android_keystore.main, "--app", str(app), "--alias", "chiave1", "--name", "Il Mio Fermento")
        self.assertEqual(code, 0, out)
        data = (app / "android" / "fermento-release.jks").read_bytes()
        self.assertIn(b"-alias chiave1", data)
        self.assertIn(b"CN=Il Mio Fermento", data)

    def test_senza_keytool_dice_cosa_fare(self) -> None:
        app = make_app(self.root / "app")
        with mock.patch.dict(os.environ, {"PATH": str(self.root), "HOME": str(self.root)}, clear=False), \
                mock.patch.dict(os.environ, {"JAVA_HOME": ""}), \
                mock.patch.object(android_keystore, "find_keytool", return_value=None):
            code, out = run(android_keystore.main, "--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("keytool", out)
        self.assertFalse((app / "android" / "key.properties").exists())

    def test_senza_progetto_android(self) -> None:
        app = make_app(self.root / "app", gradle=None)
        code, out = run(android_keystore.main, "--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("flutter create", out)


class IconsInstallTest(Tmp):
    def icons(self, app: Path) -> None:
        d = app / "assets" / "icon"
        d.mkdir(parents=True)
        (d / "fermento.ico").write_bytes(b"ICO")
        for s in icons_install.SIZES:
            (d / f"fermento_{s}.png").write_bytes(f"PNG{s}".encode())

    def test_windows(self) -> None:
        app = make_app(self.root / "app")
        self.icons(app)
        (app / "windows" / "runner" / "resources").mkdir(parents=True)
        code, out = run(icons_install.main, "--app", str(app))
        self.assertEqual(code, 0, out)
        self.assertEqual((app / "windows/runner/resources/app_icon.ico").read_bytes(), b"ICO")

    def test_windows_senza_progetto_o_senza_icona(self) -> None:
        app = make_app(self.root / "app")
        code, out = run(icons_install.main, "--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("make_icons", out)
        self.icons(app)
        code, out = run(icons_install.main, "--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("flutter create", out)

    def test_linux(self) -> None:
        app = make_app(self.root / "app")
        self.icons(app)
        data = self.root / "data"
        with mock.patch.dict(os.environ, {"XDG_DATA_HOME": str(data)}):
            code, out = run(icons_install.main, "--app", str(app), "--linux", "--comment", "Pane e lievito",
                            "--categories", "Office;")
        self.assertEqual(code, 0, out)
        self.assertEqual((data / "icons/hicolor/256x256/apps/fermento.png").read_bytes(), b"PNG256")
        desktop = (data / "applications" / "fermento.desktop").read_text(encoding="utf-8")
        self.assertIn("Name=Fermento\n", desktop)
        self.assertIn("Comment=Pane e lievito\n", desktop)
        self.assertIn("Icon=fermento\n", desktop)
        self.assertIn("Categories=Office;\n", desktop)
        self.assertIn(f"Exec={(app / 'build/linux/x64/release/bundle/fermento').resolve()}\n", desktop)


def image_size(path: Path) -> tuple[int, int]:
    from PIL import Image
    with Image.open(path) as im:
        return im.size


def image_pixel(path: Path, xy: tuple[int, int]) -> tuple[int, ...]:
    from PIL import Image
    with Image.open(path) as im:
        return im.convert("RGBA").getpixel(xy)


@unittest.skipUnless(HAVE_PILLOW, "serve Pillow")
class MakeIconsTest(Tmp):
    def master(self, app: Path, color=(200, 90, 60, 255), size: int = 1024, name: str = "fermento_master.png") -> Path:
        from PIL import Image, ImageDraw
        img = Image.new("RGBA", (size, size), color)
        ImageDraw.Draw(img).ellipse([size // 4, size // 4, size * 3 // 4, size * 3 // 4], fill=(255, 255, 255, 255))
        p = app / "assets" / "icon" / name
        p.parent.mkdir(parents=True, exist_ok=True)
        img.save(p)
        return p

    def test_genera_tutto(self) -> None:
        app = make_app(self.root / "app")
        self.master(app)
        code, out = run(make_icons.main, "--app", str(app))
        self.assertEqual(code, 0, out)
        icons = app / "assets" / "icon"
        for s in make_icons.PNG_SIZES:
            self.assertEqual(image_size(icons / f"fermento_{s}.png"), (s, s))
        ico = (icons / "fermento.ico").read_bytes()
        self.assertEqual(ico[:4], b"\x00\x00\x01\x00")
        self.assertEqual(int.from_bytes(ico[4:6], "little"), len(make_icons.ICO_SIZES))
        res = app / "android_overlay" / "res"
        for density, s in make_icons.MIPMAP.items():
            self.assertEqual(image_size(res / f"mipmap-{density}" / "ic_launcher.png"), (s, s))
        for density, box in make_icons.FOREGROUND.items():
            fg = res / f"drawable-{density}" / "ic_launcher_foreground.png"
            self.assertEqual(image_size(fg), (box, box))
            self.assertEqual(image_pixel(fg, (0, 0))[3], 0, "il bordo del primo piano è trasparente")
            self.assertEqual(image_pixel(fg, (box // 2, box // 2))[:3], (255, 255, 255), "il centro è il disegno")
        self.assertIn("@drawable/ic_launcher_foreground", (res / "mipmap-anydpi-v26/ic_launcher.xml").read_text("utf-8"))
        # sfondo: il colore dell'angolo
        self.assertIn("#C85A3C", (res / "values/ic_launcher_background.xml").read_text("utf-8"))

    def test_sfondo_indicato_e_trasparente(self) -> None:
        app = make_app(self.root / "app")
        self.master(app, color=(0, 0, 0, 0))
        res = app / "android_overlay" / "res" / "values" / "ic_launcher_background.xml"
        self.assertEqual(run(make_icons.main, "--app", str(app))[0], 0)
        self.assertIn("#FFFFFF", res.read_text("utf-8"))
        self.assertEqual(run(make_icons.main, "--app", str(app), "--background", "#102030")[0], 0)
        self.assertIn("#102030", res.read_text("utf-8"))
        code, _ = run(make_icons.main, "--app", str(app), "--background", "rosso")
        self.assertEqual(code, 1)

    def test_master_non_quadrata_o_mancante(self) -> None:
        from PIL import Image
        app = make_app(self.root / "app")
        code, out = run(make_icons.main, "--app", str(app))
        self.assertEqual(code, 1)
        self.assertIn("--master", out)
        p = app / "wide.png"
        Image.new("RGBA", (800, 600), (1, 2, 3, 255)).save(p)
        code, out = run(make_icons.main, "--app", str(app), "--master", str(p))
        self.assertEqual(code, 1)
        self.assertIn("quadrata", out)

    def test_poi_android_setup_le_copia(self) -> None:
        """Le icone prodotte finiscono nel progetto Android (con lo script del pacchetto Flutter)."""
        import sys
        sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "packages" / "flutter" / "tool"))
        import android_setup
        app = make_app(self.root / "app")
        main = app / "android" / "app" / "src" / "main"
        main.mkdir(parents=True)
        (main / "AndroidManifest.xml").write_text(
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <application android:label="x">\n        <activity android:name=".MainActivity">\n'
            '        </activity>\n    </application>\n</manifest>\n', encoding="utf-8")
        self.master(app)
        self.assertEqual(run(make_icons.main, "--app", str(app))[0], 0)
        code, out = run(android_setup.main, "--app", str(app))
        self.assertIn("copiati", out)
        self.assertTrue((main / "res" / "mipmap-xhdpi" / "ic_launcher.png").exists())
        self.assertTrue((main / "res" / "drawable-xxhdpi" / "ic_launcher_foreground.png").exists())


if __name__ == "__main__":
    unittest.main()
