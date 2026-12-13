"""Prove dei workflow in `templates/github/`:  python3 -m unittest discover -s tool -p 'test_*.py'

Non si può far girare GitHub Actions qui, quindi:

* si controlla la struttura (ordine dei passi, controlli prima delle operazioni lente);
* lo script del passo «unzip» del job Windows si estrae dal modello e si esegue con bash
  su Linux, con un PATH ripulito (senza `unzip`, senza `cygpath`): così si prova la logica
  del sostituto e delle sue alternative. Il comportamento su un vero runner Windows
  (Git Bash, `cygpath`, `7z.exe`) NON è provato da qui.
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile
import textwrap
import unittest
import zipfile
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent
RELEASE = (KIT / "templates" / "github" / "release.yml").read_text(encoding="utf-8")


def job(name: str) -> str:
    """Il testo del job `name` (da `  name:` fino al job successivo)."""
    m = re.search(rf"^  {name}:\n(.*?)(?=^  \w[\w-]*:\n|\Z)", RELEASE, re.M | re.S)
    assert m, name
    return m.group(1)


def steps(text: str) -> list[str]:
    """I passi di un job: ogni `      - ...` con le sue righe."""
    return re.findall(r"^      - .*?(?=^      - |\Z)", text, re.M | re.S)


def step_script(step: str) -> str:
    """Il contenuto del `run: |` di un passo, senza il rientro YAML."""
    m = re.search(r"^        run: \|\n((?:          .*\n|\n)+)", step, re.M)
    assert m, step
    return textwrap.dedent(m.group(1))


class StrutturaTest(unittest.TestCase):
    def test_windows_prepara_unzip_e_icone_prima_di_flutter(self) -> None:
        names = [re.search(r"- (?:name: |uses: )?(.*)", s).group(1) for s in steps(job("windows"))]
        flutter = next(i for i, n in enumerate(names) if n.startswith("subosito/flutter-action"))
        unzip = next(i for i, n in enumerate(names) if n.startswith("unzip per Git Bash"))
        icone = next(i for i, n in enumerate(names) if n.startswith("Controllo icone"))
        self.assertLess(unzip, flutter, "unzip serve a flutter-action")
        self.assertLess(icone, flutter, "le icone si controllano prima di scaricare Flutter")

    def test_linux_controlla_le_icone_prima_di_compilare(self) -> None:
        text = job("linux")
        self.assertLess(text.index("icons_install.py --check"), text.index("flutter-action"))
        self.assertLess(text.index("icons_install.py --check"), text.index("flutter build linux"))

    def test_il_passo_unzip_non_usa_segnaposto_ne_espressioni(self) -> None:
        script = step_script(next(s for s in steps(job("windows")) if "unzip per Git Bash" in s))
        self.assertNotIn("@@", script)
        self.assertNotIn("${{", script)


class UnzipSostitutoTest(unittest.TestCase):
    """Lo script del passo, eseguito con un PATH minimo (senza unzip, 7z, cygpath, powershell)."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for tool in ("bash", "env", "cat", "mkdir", "chmod", "mktemp", "rm", "dirname", "sleep"):
            found = shutil.which(tool)
            self.assertIsNotNone(found, tool)
            (self.bin / tool).symlink_to(found)
        self.runner_temp = self.root / "runner temp"  # con uno spazio, come capita
        self.runner_temp.mkdir()
        self.github_path = self.root / "github_path"
        self.script = step_script(next(s for s in steps(job("windows")) if "unzip per Git Bash" in s))

    def add_tool(self, name: str, body: str | None = None, link: str | None = None) -> Path:
        dst = self.bin / name
        if link:
            dst.symlink_to(link)
        else:
            dst.write_text("#!/usr/bin/env bash\n" + (body or ""), encoding="utf-8")
            dst.chmod(0o755)
        return dst

    def add_python(self, name: str = "python") -> None:
        import sys
        self.add_tool(name, link=os.path.realpath(sys.executable))

    def env(self) -> dict[str, str]:
        return {"PATH": str(self.bin), "RUNNER_TEMP": str(self.runner_temp),
                "GITHUB_PATH": str(self.github_path), "HOME": str(self.root)}

    def run_step(self) -> subprocess.CompletedProcess:
        self.github_path.write_text("", encoding="utf-8")
        return subprocess.run([str(self.bin / "bash"), "-c", self.script], env=self.env(),
                              capture_output=True, text=True, timeout=60)

    def shim(self) -> Path:
        return self.runner_temp / "unzip-sostituto" / "unzip"

    def make_zip(self) -> Path:
        z = self.root / "archivio con spazio.zip"
        with zipfile.ZipFile(z, "w") as f:
            f.writestr("flutter/bin/flutter.bat", "@echo ciao")
            f.writestr("flutter/packages/uno.txt", "1")
            f.writestr("vuota/", "")
        return z

    def shim_run(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run([str(self.shim()), *args], env=self.env(), capture_output=True,
                              text=True, timeout=60)

    # -- il passo --------------------------------------------------------------------------

    def test_se_unzip_c_e_gia_non_fa_niente(self) -> None:
        self.add_tool("unzip", "exit 0\n")
        r = self.run_step()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("c'è già", r.stdout)
        self.assertFalse(self.shim().exists())
        self.assertEqual(self.github_path.read_text(encoding="utf-8"), "")

    def test_senza_unzip_lo_crea_lo_mette_nel_path_e_lo_prova(self) -> None:
        self.add_python()
        r = self.run_step()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(os.access(self.shim(), os.X_OK))
        self.assertEqual(self.github_path.read_text(encoding="utf-8").strip(), str(self.shim().parent))
        self.assertIn("prova riuscita", r.stdout)

    def test_la_prova_interna_fa_fallire_il_passo_se_il_sostituto_non_funziona(self) -> None:
        self.add_python()
        # un 7z che finge di riuscire ma non estrae niente: la prova deve accorgersene
        self.add_tool("7z", "exit 0\n")
        r = self.run_step()
        self.assertNotEqual(r.returncode, 0)

    # -- il sostituto ------------------------------------------------------------------------

    def test_estrae_con_la_chiamata_di_flutter_action(self) -> None:
        self.add_python()
        self.assertEqual(self.run_step().returncode, 0)
        z = self.make_zip()
        dest = self.root / "cartella di destinazione" / "sotto"
        r = self.shim_run("-q", "-o", str(z), "-d", str(dest))
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual((dest / "flutter/bin/flutter.bat").read_text(encoding="utf-8"), "@echo ciao")
        self.assertTrue((dest / "flutter/packages/uno.txt").exists())
        self.assertTrue((dest / "vuota").is_dir())

    def test_ordine_degli_argomenti_libero_e_sovrascrive(self) -> None:
        self.add_python("python3")  # solo `python3`: la ricerca prova più nomi
        self.assertEqual(self.run_step().returncode, 0)
        z = self.make_zip()
        dest = self.root / "d"
        dest.mkdir()
        (dest / "flutter").mkdir()
        (dest / "flutter" / "packages").mkdir()
        (dest / "flutter/packages/uno.txt").write_text("vecchio", encoding="utf-8")
        r = self.shim_run("-d", str(dest), "-o", "-q", str(z))
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual((dest / "flutter/packages/uno.txt").read_text(encoding="utf-8"), "1")

    def test_errori_chiari(self) -> None:
        self.add_python()
        self.assertEqual(self.run_step().returncode, 0)
        r = self.shim_run("-q", str(self.root / "non-esiste.zip"), "-d", str(self.root / "x"))
        self.assertEqual(r.returncode, 9)
        self.assertIn("non trovo l'archivio", r.stderr)
        r = self.shim_run("-Z", str(self.make_zip()))
        self.assertEqual(r.returncode, 2)
        self.assertIn("opzione non gestita", r.stderr)
        r = self.shim_run(str(self.make_zip()), "-d")
        self.assertEqual(r.returncode, 2)
        bad = self.root / "rotto.zip"
        bad.write_bytes(b"non e uno zip")
        r = self.shim_run("-q", str(bad), "-d", str(self.root / "y"))
        self.assertNotEqual(r.returncode, 0, "un archivio rotto non deve sembrare riuscito")

    def test_preferisce_7z_se_c_e(self) -> None:
        self.add_python()
        log = self.root / "7z.log"
        self.add_tool("7z", f'printf "%s\\n" "$@" > "{log}"\n')
        # lo script prova a estrarre con 7z finto: la prova interna fallisce, ma il passo ha già
        # scritto il sostituto, che qui si chiama a mano
        self.run_step()
        z = self.make_zip()
        r = self.shim_run("-q", "-o", str(z), "-d", str(self.root / "fuori"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(log.read_text(encoding="utf-8").split("\n")[:-1],
                         ["x", "-y", "-bso0", "-bsp0", f"-o{self.root / 'fuori'}", str(z)])

    def test_senza_7z_e_senza_python_usa_powershell(self) -> None:
        self.add_python()
        self.assertEqual(self.run_step().returncode, 0)
        (self.bin / "python").unlink()
        log = self.root / "ps.log"
        self.add_tool("powershell", f'printf "%s\\n" "$@" > "{log}"\n')
        z = self.make_zip()
        r = self.shim_run("-q", "-o", str(z), "-d", str(self.root / "fuori"))
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        text = log.read_text(encoding="utf-8")
        self.assertIn("Expand-Archive", text)
        self.assertIn(str(z), text)
        self.assertIn("-Force", text)

    def test_un_python_che_non_funziona_si_salta(self) -> None:
        # come l'alias `python3` del Microsoft Store: esiste ma non esegue niente
        self.add_python()
        self.assertEqual(self.run_step().returncode, 0)
        (self.bin / "python").unlink()
        self.add_tool("python", "echo 'apri il Microsoft Store' >&2\nexit 9\n")
        self.add_python("python3")
        r = self.shim_run("-q", "-o", str(self.make_zip()), "-d", str(self.root / "ok"))
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue((self.root / "ok" / "flutter/packages/uno.txt").exists())


if __name__ == "__main__":
    unittest.main()
