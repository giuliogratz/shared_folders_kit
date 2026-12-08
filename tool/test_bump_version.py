"""Prove di bump_version.py:  python3 -m unittest discover -s tool -p 'test_*.py'"""
from __future__ import annotations

import contextlib
import io
import tempfile
import unittest
from pathlib import Path

import bump_version as b

CORE = "name: shared_folders_core\nversion: 0.2.0\npublish_to: none\n"
FLUTTER = """\
name: shared_folders_flutter
version: 0.2.0
dependencies:
  flutter:
    sdk: flutter
  shared_folders_core:
    git:
      url: https://github.com/giuliogratz/shared_folders_kit.git
      path: packages/core
      ref: v0.2.0
  other:
    git:
      url: https://example.org/other.git
      path: x
      ref: v0.2.0
"""


class BumpTest(unittest.TestCase):
    def test_cambia_versione_e_ref_del_kit(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for name, text in (("core", CORE), ("flutter", FLUTTER)):
                (root / "packages" / name).mkdir(parents=True)
                (root / "packages" / name / "pubspec.yaml").write_text(text, encoding="utf-8")
            changed = b.bump(root, "0.3.1")
            self.assertEqual(changed, ["packages/core/pubspec.yaml", "packages/flutter/pubspec.yaml"])
            core = (root / "packages/core/pubspec.yaml").read_text(encoding="utf-8")
            fl = (root / "packages/flutter/pubspec.yaml").read_text(encoding="utf-8")
            self.assertIn("version: 0.3.1", core)
            self.assertIn("version: 0.3.1", fl)
            self.assertIn("path: packages/core\n      ref: v0.3.1", fl)
            self.assertIn("path: x\n      ref: v0.2.0", fl, "le altre dipendenze git non si toccano")
            self.assertEqual(b.bump(root, "0.3.1"), [], "idempotente")

    def test_versione_non_valida(self) -> None:
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(b.main(["0.3"]), 1)
            self.assertEqual(b.main(["v0.3.0"]), 1)
            self.assertEqual(b.main([]), 1)

    def test_il_kit_vero_e_coerente(self) -> None:
        """Nel repository: stessa versione ovunque e ref = versione."""
        import re
        root = b.ROOT
        versions = {
            p.parent.name: re.search(r"^version:\s*(\S+)", p.read_text(encoding="utf-8"), re.M).group(1)
            for p in root.glob("packages/*/pubspec.yaml")
        }
        self.assertEqual(len(set(versions.values())), 1, versions)
        (version,) = set(versions.values())
        fl = (root / "packages/flutter/pubspec.yaml").read_text(encoding="utf-8")
        self.assertIn(f"ref: v{version}", fl)


if __name__ == "__main__":
    unittest.main()
