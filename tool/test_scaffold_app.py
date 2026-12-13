"""Prove di scaffold_app.py:  python3 -m unittest discover -s tool -p 'test_*.py'"""
from __future__ import annotations

import contextlib
import io
import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

import scaffold_app as s


def run(*argv: str) -> tuple[int, str]:
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = s.main(list(argv))
    return code, out.getvalue() + err.getvalue()


class ScaffoldTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.repo = Path(self._tmp.name)
        (self.repo / "pubspec.yaml").write_text("name: fermento\n", encoding="utf-8")

    def read(self, rel: str) -> str:
        return (self.repo / rel).read_text(encoding="utf-8")

    def test_nome_con_maiuscole_si_rifiuta(self) -> None:
        # il caso reale: `Granaio` nel workflow, `granaio_*.png` sul disco, e Linux li distingue
        (self.repo / "pubspec.yaml").write_text("name: Granaio\n", encoding="utf-8")
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.granaio")
        self.assertEqual(code, 1)
        self.assertIn("«Granaio»", out)
        self.assertIn("minuscole", out)
        self.assertFalse((self.repo / ".github").exists(), "non scrive niente")

    def test_app_nella_radice(self) -> None:
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento",
                        "--comment", "Pane e lievito")
        self.assertEqual(code, 0, out)
        for name in s.TOOL_FILES:
            self.assertTrue((self.repo / "tool" / name).exists(), name)
        rel = self.read(".github/workflows/release.yml")
        self.assertNotIn("@@", rel)
        self.assertIn("NAME: fermento-${{ github.ref_name }}", rel)
        self.assertIn("flutter create --platforms=android --org io.github.giuliogratz --project-name fermento .", rel)
        self.assertIn("python3 tool/android_release.py --app-id io.github.giuliogratz.fermento", rel)
        self.assertIn("working-directory: .", rel)
        self.assertIn("mkdir -p ./dist", rel)
        self.assertIn('flutter-version: ${{ env.FLUTTER_VERSION }}', rel, "le espressioni di GitHub restano")
        self.assertIn('FLUTTER_VERSION: "3.47.5"', rel)
        self.assertIn("android/fermento-release.jks", rel)
        self.assertIn('--title "Fermento $GITHUB_REF_NAME"', rel)
        self.assertIn("giuliogratz/shared_folders_kit", rel)
        ci = self.read(".github/workflows/ci.yml")
        self.assertNotIn("@@", ci)
        self.assertIn("flutter analyze", ci)
        sh = self.read("packaging/linux/install.sh")
        self.assertIn("Name=Fermento", sh)
        self.assertIn("Comment=Pane e lievito", sh)
        self.assertIn('Exec=$here/fermento', sh)
        self.assertIn("$here/icons/fermento_$s.png", sh)
        self.assertTrue((self.repo / "packaging/linux/install.sh").stat().st_mode & stat.S_IXUSR)
        self.assertIn("pubspec_overrides.yaml", out, "ricorda le righe di .gitignore")
        self.assertIn("key.properties", out)

    def test_app_in_sottocartella(self) -> None:
        app = self.repo / "apps" / "granaio"
        app.mkdir(parents=True)
        (app / "pubspec.yaml").write_text("name: granaio\n", encoding="utf-8")
        (self.repo / "pubspec.yaml").unlink()
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.granaio", "--app-dir", "apps/granaio")
        self.assertEqual(code, 0, out)
        rel = self.read(".github/workflows/release.yml")
        self.assertIn("working-directory: apps/granaio", rel)
        self.assertIn("python3 ../../tool/android_release.py", rel)
        self.assertIn("mkdir -p ../../dist", rel)
        self.assertIn("cp ../../packaging/linux/install.sh", rel)
        self.assertNotIn("@@", rel)

    def test_non_sovrascrive_e_force(self) -> None:
        run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento")
        wf = self.repo / ".github/workflows/release.yml"
        wf.write_text("# mio\n", encoding="utf-8")
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento")
        self.assertEqual(code, 0)
        self.assertIn("DIVERSO   .github/workflows/release.yml", out)
        self.assertEqual(wf.read_text(encoding="utf-8"), "# mio\n")
        self.assertIn("uguale    tool/android_release.py", out)
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento", "--force")
        self.assertIn("scritto   .github/workflows/release.yml", out)
        self.assertIn("name: Release", wf.read_text(encoding="utf-8"))

    def test_dry_run_non_scrive(self) -> None:
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento", "--dry-run")
        self.assertEqual(code, 0, out)
        self.assertIn("scriverei", out)
        self.assertFalse((self.repo / "tool").exists())
        self.assertFalse((self.repo / ".github").exists())

    def test_gitignore_segnala_solo_le_righe_mancanti(self) -> None:
        (self.repo / ".gitignore").write_text("*.jks\n**/key.properties\n", encoding="utf-8")
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento")
        tail = out.split("Aggiungi a .gitignore")[1]
        self.assertNotIn("*.jks", tail)
        self.assertIn("github-secrets.txt", tail)
        self.assertIn("pubspec_overrides.yaml", tail)
        self.assertEqual((self.repo / ".gitignore").read_text(encoding="utf-8"), "*.jks\n**/key.properties\n",
                         ".gitignore non si modifica")

    def test_errori(self) -> None:
        self.assertEqual(run(str(self.repo), "--app-id", "fermento")[0], 1)
        self.assertEqual(run(str(self.repo / "niente"), "--app-id", "io.github.x.y")[0], 1)
        (self.repo / "pubspec.yaml").unlink()
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento")
        self.assertEqual(code, 1)
        self.assertIn("pubspec.yaml", out)

    def test_id_con_ultima_parte_diversa_avvisa(self) -> None:
        code, out = run(str(self.repo), "--app-id", "io.github.giuliogratz.altro")
        self.assertEqual(code, 0)
        self.assertIn("attenzione", out)

    def test_i_file_copiati_sono_quelli_dei_modelli(self) -> None:
        run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento")
        for name in s.TOOL_FILES:
            self.assertEqual(self.read(f"tool/{name}"), (s.TEMPLATES / "tool" / name).read_text(encoding="utf-8"))

    def test_gli_script_copiati_funzionano_da_soli(self) -> None:
        """Gli script copiati in `<repo>/tool/` non dipendono dal kit: si importano da lì."""
        run(str(self.repo), "--app-id", "io.github.giuliogratz.fermento")
        import sys
        r = subprocess.run([sys.executable, str(self.repo / "tool" / "android_release.py"), "--help"],
                           capture_output=True, text=True, cwd=self.repo)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("--app-id", r.stdout)
        r = subprocess.run([sys.executable, str(self.repo / "tool" / "shared_folders_android_setup.py"), "--check"],
                           capture_output=True, text=True, cwd=self.repo)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("flutter pub get", r.stderr)


if __name__ == "__main__":
    unittest.main()
