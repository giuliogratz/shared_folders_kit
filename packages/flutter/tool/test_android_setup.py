"""Prove di android_setup.py su un progetto Android finto.

    python3 -m unittest discover -s tool -p 'test_*.py'     # dalla cartella packages/flutter
"""
from __future__ import annotations

import contextlib
import io
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import android_setup as s

MANIFEST = """\
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="granaio"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTop">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
        <meta-data
            android:name="flutterEmbedding"
            android:value="2" />
    </application>
</manifest>
"""

PRISTINE = """\
package io.github.giuliogratz.granaio

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity()
"""

CUSTOM = """\
package io.github.giuliogratz.granaio

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        // roba dell'app
        doSomething()
    }

    private fun doSomething() {}
}
"""

WITH_BODY = """\
package io.github.giuliogratz.granaio

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
    }
}
"""

GRADLE_KTS = 'android {\n    namespace = "io.github.giuliogratz.granaio"\n    compileSdk = 35\n}\n'


def run(*argv: str) -> tuple[int, str]:
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = s.main(list(argv))
    return code, out.getvalue() + err.getvalue()


class Project:
    def __init__(self, root: Path, activity: str | None = PRISTINE, ext: str = "kt",
                 manifest: str = MANIFEST, gradle: str | None = GRADLE_KTS,
                 gradle_name: str = "build.gradle.kts") -> None:
        self.root = root
        (root / "pubspec.yaml").write_text("name: granaio\n", encoding="utf-8")
        main = root / "android" / "app" / "src" / "main"
        main.mkdir(parents=True)
        (main / "AndroidManifest.xml").write_text(manifest, encoding="utf-8")
        if gradle is not None:
            (root / "android" / "app" / gradle_name).write_text(gradle, encoding="utf-8")
        self.main = main
        self.activity_path = main / "kotlin" / "io" / "github" / "giuliogratz" / "granaio" / f"MainActivity.{ext}"
        if activity is not None:
            self.activity_path.parent.mkdir(parents=True)
            self.activity_path.write_text(activity, encoding="utf-8")

    @property
    def manifest(self) -> str:
        return (self.main / "AndroidManifest.xml").read_text(encoding="utf-8")

    @property
    def activity(self) -> str:
        return self.activity_path.read_text(encoding="utf-8")

    @property
    def plugin(self) -> Path:
        return self.activity_path.parent / "SharedFoldersPlugin.kt"

    def snapshot(self) -> dict[str, bytes]:
        return {str(p.relative_to(self.root)): p.read_bytes() for p in sorted(self.root.rglob("*")) if p.is_file()}


class SetupTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)

    def test_progetto_appena_generato(self) -> None:
        p = Project(self.root)
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        # plugin copiato, con il package giusto
        text = p.plugin.read_text(encoding="utf-8")
        self.assertTrue(text.startswith("package io.github.giuliogratz.granaio\n"))
        self.assertNotIn("__PACKAGE__", text)
        self.assertIn('const val CHANNEL = "shared_folders/android"', text)
        # MainActivity registra il plugin e importa FlutterEngine
        a = p.activity
        self.assertIn("flutterEngine.plugins.add(SharedFoldersPlugin())", a)
        self.assertIn("import io.flutter.embedding.engine.FlutterEngine", a)
        self.assertIn("class MainActivity : FlutterActivity() {", a)
        # manifest
        m = p.manifest
        for perm in ("MANAGE_EXTERNAL_STORAGE", "READ_EXTERNAL_STORAGE", "WRITE_EXTERNAL_STORAGE"):
            self.assertEqual(m.count(f"android.permission.{perm}"), 1, perm)
        self.assertIn('android:maxSdkVersion="29"', m)
        self.assertEqual(m.count("requestLegacyExternalStorage"), 1)
        self.assertLess(m.index("shared-folders:begin permissions"), m.index("<application"))
        # `--check` conferma
        code, out = run("--app", str(self.root), "--check")
        self.assertEqual((code, out.strip()), (0, "installato"))

    def test_idempotente(self) -> None:
        p = Project(self.root)
        self.assertEqual(run("--app", str(self.root))[0], 0)
        before = p.snapshot()
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        self.assertEqual(p.snapshot(), before, "una seconda esecuzione non deve cambiare niente")
        self.assertIn("già a posto", out)

    def test_check_prima_dell_installazione(self) -> None:
        Project(self.root)
        code, out = run("--app", str(self.root), "--check")
        self.assertEqual(code, 1)
        self.assertIn("NON installato", out)
        self.assertIn("manca SharedFoldersPlugin.kt", out)
        self.assertIn("MANAGE_EXTERNAL_STORAGE", out)

    def test_namespace_vince_sul_package_trovato(self) -> None:
        # il package della cartella è quello vecchio, il namespace è quello nuovo
        old = PRISTINE.replace("io.github.giuliogratz.granaio", "com.example.granaio")
        p = Project(self.root, activity=old,
                    gradle='android { namespace "io.github.giuliogratz.granaio" }\n',
                    gradle_name="build.gradle")
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        self.assertIn("package  io.github.giuliogratz.granaio", out)
        self.assertTrue(p.plugin.exists())

    def test_main_activity_personalizzata_con_configure(self) -> None:
        p = Project(self.root, activity=CUSTOM)
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        a = p.activity
        # la riga è dopo super, con il nome del parametro dell'app, e il resto resta
        self.assertIn("super.configureFlutterEngine(engine)\n        // shared-folders:begin\n"
                      "        engine.plugins.add(SharedFoldersPlugin())\n        // shared-folders:end\n"
                      "        // roba dell'app\n        doSomething()", a)
        self.assertEqual(a.count("SharedFoldersPlugin"), 1)

    def test_main_activity_con_corpo_ma_senza_configure(self) -> None:
        p = Project(self.root, activity=WITH_BODY)
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        a = p.activity
        self.assertIn("override fun onCreate(savedInstanceState: Bundle?)", a)
        self.assertIn("override fun configureFlutterEngine(flutterEngine: FlutterEngine)", a)
        self.assertIn("flutterEngine.plugins.add(SharedFoldersPlugin())", a)
        self.assertEqual(a.count("import io.flutter.embedding.engine.FlutterEngine"), 1)
        before = p.snapshot()
        self.assertEqual(run("--app", str(self.root))[0], 0)
        self.assertEqual(p.snapshot(), before)

    def test_import_gia_presente_non_si_duplica(self) -> None:
        p = Project(self.root, activity=PRISTINE.replace(
            "import io.flutter.embedding.android.FlutterActivity",
            "import io.flutter.embedding.android.FlutterActivity\nimport io.flutter.embedding.engine.FlutterEngine"))
        self.assertEqual(run("--app", str(self.root))[0], 0)
        self.assertEqual(p.activity.count("import io.flutter.embedding.engine.FlutterEngine"), 1)

    def test_main_activity_in_java_non_si_tocca(self) -> None:
        java = "package io.github.giuliogratz.granaio;\n\npublic class MainActivity extends FlutterActivity {}\n"
        p = Project(self.root, activity=java, ext="java")
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 2, out)
        self.assertEqual(p.activity, java)
        self.assertIn("flutterEngine.plugins.add(SharedFoldersPlugin())", out)
        # il resto è stato fatto lo stesso
        self.assertTrue(p.plugin.exists())
        self.assertIn("MANAGE_EXTERNAL_STORAGE", p.manifest)

    def test_forma_sconosciuta_dice_cosa_fare(self) -> None:
        weird = "package io.github.giuliogratz.granaio\n\nclass MainActivity : SomethingElse()\n"
        p = Project(self.root, activity=weird)
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 2, out)
        self.assertEqual(p.activity, weird)
        self.assertIn("a mano", out)

    def test_nessuna_main_activity_ne_crea_una(self) -> None:
        p = Project(self.root, activity=None)
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        created = p.main / "kotlin" / "io" / "github" / "giuliogratz" / "granaio" / "MainActivity.kt"
        self.assertTrue(created.exists())
        self.assertIn("SharedFoldersPlugin()", created.read_text(encoding="utf-8"))

    def test_permessi_gia_dichiarati_non_si_duplicano(self) -> None:
        manifest = MANIFEST.replace(
            "    <application",
            '    <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE"/>\n    <application', 1)
        p = Project(self.root, manifest=manifest)
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        m = p.manifest
        self.assertEqual(m.count("android.permission.MANAGE_EXTERNAL_STORAGE"), 1)
        self.assertEqual(m.count("android.permission.READ_EXTERNAL_STORAGE"), 1)
        self.assertIn("permessi già dichiarati: MANAGE_EXTERNAL_STORAGE", out)

    def test_legacy_storage_gia_presente(self) -> None:
        manifest = MANIFEST.replace("<application", '<application\n        android:requestLegacyExternalStorage="false"', 1)
        p = Project(self.root, manifest=manifest)
        self.assertEqual(run("--app", str(self.root))[0], 0)
        self.assertEqual(p.manifest.count("requestLegacyExternalStorage"), 1)
        self.assertIn('requestLegacyExternalStorage="false"', p.manifest, "un valore scelto dall'app non si cambia")

    def test_manifest_assente(self) -> None:
        (self.root / "pubspec.yaml").write_text("name: x\n", encoding="utf-8")
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 1)
        self.assertIn("flutter create", out)

    def test_non_e_un_progetto_flutter(self) -> None:
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 1)
        self.assertIn("pubspec.yaml", out)

    def test_icone_dell_overlay_si_copiano(self) -> None:
        p = Project(self.root)
        res = self.root / "android_overlay" / "res"
        (res / "mipmap-hdpi").mkdir(parents=True)
        (res / "mipmap-hdpi" / "ic_launcher.png").write_bytes(b"\x89PNG fake")
        (res / "values").mkdir()
        (res / "values" / "ic_launcher_background.xml").write_text("<resources/>\n", encoding="utf-8")
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        self.assertIn("copiati  2 file di icona", out)
        dst = p.main / "res"
        self.assertEqual((dst / "mipmap-hdpi" / "ic_launcher.png").read_bytes(), b"\x89PNG fake")
        self.assertEqual((dst / "values" / "ic_launcher_background.xml").read_text(encoding="utf-8"), "<resources/>\n")

    def overlay(self, with_png: bool = True) -> None:
        res = self.root / "android_overlay" / "res"
        (res / "values").mkdir(parents=True)
        (res / "values" / "ic_launcher_background.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
            '    <color name="ic_launcher_background">#2E5E4E</color>\n</resources>\n', encoding="utf-8")
        if with_png:
            (res / "mipmap-hdpi").mkdir()
            (res / "mipmap-hdpi" / "ic_launcher.png").write_bytes(b"\x89PNG nuova")

    def test_colore_gia_in_colors_xml_non_si_duplica(self) -> None:
        # il caso reale: Android Studio (o un assistente) ha messo il colore in colors.xml e Gradle
        # rifiuta «Duplicate resources» quando c'è anche ic_launcher_background.xml
        p = Project(self.root)
        self.overlay()
        values = p.main / "res" / "values"
        values.mkdir(parents=True)
        (values / "colors.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
            '    <color name="ic_launcher_background">#FFFFFF</color>\n'
            '    <color name="accent">#123456</color>\n'
            '    <item name="ic_launcher_background" type="color">#000000</item>\n</resources>\n',
            encoding="utf-8")
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        self.assertIn("tolto    il colore ic_launcher_background da", out)
        colors = (values / "colors.xml").read_text(encoding="utf-8")
        self.assertNotIn("ic_launcher_background", colors)
        self.assertIn('<color name="accent">#123456</color>', colors, "gli altri colori restano")
        self.assertIn("#2E5E4E", (values / "ic_launcher_background.xml").read_text(encoding="utf-8"))
        # rilanciato non c'è più niente da togliere
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        self.assertNotIn("tolto", out)
        defs = sum(f.read_text(encoding="utf-8").count('name="ic_launcher_background"')
                   for f in values.glob("*.xml"))
        self.assertEqual(defs, 1)

    def test_colore_con_altro_nome_o_in_altra_cartella_non_si_tocca(self) -> None:
        p = Project(self.root)
        self.overlay()
        for d in ("values", "values-night"):
            (p.main / "res" / d).mkdir(parents=True)
            (p.main / "res" / d / "colors.xml").write_text(
                '<resources>\n    <color name="ic_launcher_background_dark">#000</color>\n</resources>\n',
                encoding="utf-8")
        before = (p.main / "res" / "values-night" / "colors.xml").read_text(encoding="utf-8")
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        self.assertNotIn("tolto", out)
        self.assertIn("ic_launcher_background_dark", (p.main / "res" / "values" / "colors.xml").read_text(encoding="utf-8"))
        self.assertEqual((p.main / "res" / "values-night" / "colors.xml").read_text(encoding="utf-8"), before)

    def test_stessa_icona_con_altra_estensione_si_toglie(self) -> None:
        p = Project(self.root)
        self.overlay()
        hdpi = p.main / "res" / "mipmap-hdpi"
        hdpi.mkdir(parents=True)
        (hdpi / "ic_launcher.webp").write_bytes(b"RIFF vecchia")
        (hdpi / "ic_launcher_round.webp").write_bytes(b"RIFF tonda")
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        self.assertIn("tolto    ", out)
        self.assertFalse((hdpi / "ic_launcher.webp").exists())
        self.assertEqual((hdpi / "ic_launcher.png").read_bytes(), b"\x89PNG nuova")
        self.assertTrue((hdpi / "ic_launcher_round.webp").exists(), "un'altra risorsa non si tocca")

    def test_senza_overlay_non_copia_nulla(self) -> None:
        p = Project(self.root)
        code, out = run("--app", str(self.root))
        self.assertEqual(code, 0, out)
        self.assertNotIn("icona", out)
        self.assertFalse((p.main / "res").exists())

    def test_fine_riga_lf(self) -> None:
        p = Project(self.root)
        self.assertEqual(run("--app", str(self.root))[0], 0)
        for path in (p.plugin, p.activity_path, p.main / "AndroidManifest.xml"):
            self.assertNotIn(b"\r", path.read_bytes(), path.name)


class LauncherTest(unittest.TestCase):
    """Il lanciatore da copiare nell'app trova lo script nel pacchetto."""

    SHIM = Path(__file__).resolve().parents[3] / "templates" / "tool" / "shared_folders_android_setup.py"
    PACKAGE = Path(__file__).resolve().parents[1]

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)

    def _config(self, root_uri: str) -> None:
        import json
        d = self.root / ".dart_tool"
        d.mkdir()
        (d / "package_config.json").write_text(json.dumps({
            "configVersion": 2,
            "packages": [{"name": "shared_folders_flutter", "rootUri": root_uri,
                          "packageUri": "lib/", "languageVersion": "3.5"}],
        }), encoding="utf-8")

    def _run(self, *args: str) -> "subprocess.CompletedProcess[str]":
        return subprocess.run([sys.executable, str(self.SHIM), *args], capture_output=True, text=True, cwd=self.root)

    def test_percorso_assoluto_file_uri(self) -> None:
        p = Project(self.root)
        self._config(self.PACKAGE.as_uri())
        r = self._run()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(p.plugin.exists())
        self.assertIn("flutterEngine.plugins.add(SharedFoldersPlugin())", p.activity)
        r = self._run("--check")
        self.assertEqual((r.returncode, r.stdout.strip()), (0, "installato"))

    def test_percorso_relativo(self) -> None:
        import os
        Project(self.root)
        rel = os.path.relpath(self.PACKAGE, self.root / ".dart_tool").replace(os.sep, "/")
        self._config(rel)
        r = self._run("--check")
        self.assertEqual(r.returncode, 1)  # non ancora installato, ma lo script è stato trovato
        self.assertIn("NON installato", r.stdout)

    def test_app_in_sottocartella(self) -> None:
        sub = self.root / "apps" / "granaio"
        sub.mkdir(parents=True)
        p = Project(sub)
        (sub / ".dart_tool").mkdir()
        import json
        (sub / ".dart_tool" / "package_config.json").write_text(json.dumps({
            "configVersion": 2,
            "packages": [{"name": "shared_folders_flutter", "rootUri": self.PACKAGE.as_uri(),
                          "packageUri": "lib/"}],
        }), encoding="utf-8")
        r = self._run("--app", str(sub))
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(p.plugin.exists())

    def test_senza_pub_get(self) -> None:
        Project(self.root)
        r = self._run()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("flutter pub get", r.stderr)

    def test_pacchetto_non_fra_le_dipendenze(self) -> None:
        import json
        Project(self.root)
        d = self.root / ".dart_tool"
        d.mkdir()
        (d / "package_config.json").write_text(json.dumps({"configVersion": 2, "packages": []}), encoding="utf-8")
        r = self._run()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("non è fra le dipendenze", r.stderr)


if __name__ == "__main__":
    unittest.main()
