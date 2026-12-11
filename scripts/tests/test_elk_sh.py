"""Export et import par scripts/elk/elk.sh, sans ELK : `python3` est un programme factice qui note ce qu'il reçoit."""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "elk" / "elk.sh"
PYTHON = '''#!/bin/sh
dir="$(dirname "$1")/../../artifacts/elk-archive"
case "$2" in
  export) mkdir -p "$dir"; echo '{}' >"$dir/manifest.json"; echo journaux >"$dir/logs.ndjson.gz" ;;
  import) ls "$dir" >"$SEEN/importes" ;;
esac
'''


class ElkShArchive(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        (self.folder / "python3").write_text(PYTHON)
        (self.folder / "python3").chmod(0o755)
        (self.folder / "depot" / "scripts" / "elk").mkdir(parents=True)
        self.script = self.folder / "depot" / "scripts" / "elk" / "elk.sh"
        shutil.copy(SCRIPT, self.script)

    def run_script(self, *arguments, **environment):
        env = {key: value for key, value in os.environ.items() if key != "ELK_ARCHIVE_DIR"}
        env.update({"PATH": f"{self.folder}:{os.environ['PATH']}", "SEEN": str(self.folder)}, **environment)
        return subprocess.run(["bash", str(self.script), *arguments], env=env, capture_output=True, text=True,
                              timeout=30, check=False)

    def test_export_range_l_archive_a_cote_du_depot_pour_son_seul_proprietaire(self):
        result = self.run_script("export")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        archives = list((self.folder / "elk-archives" / "local").iterdir())
        self.assertEqual(len(archives), 1)
        self.assertEqual(sorted(path.name for path in archives[0].iterdir()), ["logs.ndjson.gz", "manifest.json"])
        self.assertEqual(archives[0].stat().st_mode & 0o077, 0)
        self.assertIn(str(archives[0].resolve()), result.stdout)

    def test_import_depose_l_archive_demandee_et_elle_seule(self):
        source = self.folder / "une-archive"
        source.mkdir()
        (source / "manifest.json").write_text("{}")
        stale = self.folder / "depot" / "artifacts" / "elk-archive"
        stale.mkdir(parents=True)
        (stale / "tableaux-de-bord.ndjson").write_text("ancien")
        result = self.run_script("import", str(source))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.folder / "importes").read_text().split(), ["manifest.json"])

    def test_import_sans_archive_echoue(self):
        for arguments in (("import",), ("import", str(self.folder))):
            with self.subTest(arguments=arguments):
                self.assertNotEqual(self.run_script(*arguments).returncode, 0)
                self.assertFalse((self.folder / "importes").exists())


if __name__ == "__main__":
    unittest.main()
