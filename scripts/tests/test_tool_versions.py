"""Versions des outils du poste comparées à celles de la CI : un avertissement, jamais un blocage.

La référence est .github/workflows/ci.yml, qui n'est recopiée nulle part. Les outils sont de faux programmes.
"""

import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / ".github" / "workflows"
LIBRARY = ROOT / "scripts" / "lib" / "lib_versions.sh"
PATTERNS = {
    "helm": r"uses: azure/setup-helm@.*\n\s+with:\n(?:\s+#.*\n)*\s+version: v([0-9.]+)",
    "kind": r"uses: helm/kind-action@.*\n\s+with:\n(?:\s+#.*\n)*\s+version: v([0-9.]+)",
    "terraform": r"terraform_version: ([0-9.]+)",
}


def ci_version(tool):
    return re.search(PATTERNS[tool], (WORKFLOWS / "ci.yml").read_text()).group(1)


class Reference(unittest.TestCase):
    def test_tous_les_workflows_ont_les_versions_de_ci_yml(self):
        for tool, pattern in PATTERNS.items():
            for path in WORKFLOWS.glob("*.yml"):
                for found in re.findall(pattern, path.read_text()):
                    with self.subTest(tool=tool, workflow=path.name):
                        self.assertEqual(found, ci_version(tool))


class Avertissement(unittest.TestCase):
    def warn(self, tool, output):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        fake = Path(directory.name) / tool
        if output is not None:
            fake.write_text(f'#!/bin/sh\necho "{output}"\n')
            fake.chmod(0o755)
        # PATH réduit au faux programme et aux commandes de base : un outil « absent » l'est vraiment.
        env = {**os.environ, "PATH": f"{directory.name}{os.pathsep}/usr/bin{os.pathsep}/bin"}
        command = f'set -euo pipefail; . "{LIBRARY}"; warn_tool_versions {tool}; echo suite'
        return subprocess.run(["bash", "-c", command], env=env, capture_output=True, text=True, timeout=30)

    def outputs(self, version):
        return {"helm": f"v{version}+gabc123", "kind": f"kind v{version} go1.26.7 linux/amd64",
                "terraform": f"Terraform v{version}"}

    def test_une_autre_version_avertit_sans_bloquer(self):
        for tool, output in self.outputs("0.0.1").items():
            with self.subTest(tool=tool):
                result = self.warn(tool, output)
                self.assertEqual((result.returncode, result.stdout), (0, "suite\n"), result.stderr)
                self.assertIn(f"ATTENTION : {tool} 0.0.1 sur ce poste, la CI utilise {ci_version(tool)}", result.stderr)

    def test_la_version_de_la_ci_ne_dit_rien(self):
        for tool in PATTERNS:
            with self.subTest(tool=tool):
                result = self.warn(tool, self.outputs(ci_version(tool))[tool])
                self.assertEqual((result.returncode, result.stderr), (0, ""))

    def test_un_outil_absent_ou_illisible_ne_bloque_pas(self):
        for output in (None, "pas de version ici"):
            with self.subTest(output=output):
                # « kind » : ni dans /usr/bin ni dans /bin sur la CI comme sur un poste.
                result = self.warn("kind", output)
                self.assertEqual((result.returncode, result.stdout), (0, "suite\n"), result.stderr)


if __name__ == "__main__":
    unittest.main()
