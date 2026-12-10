"""Sauvegarde et restauration de session de la production éphémère (deploy/terraform/aws/files/microcrm.sh), sans AWS ni
Docker : `aws` range les objets dans un dossier, `docker` note les commandes reçues."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "deploy" / "terraform" / "aws" / "files" / "microcrm.sh"

AWS = r"""#!/usr/bin/env bash
echo "aws $*" >>"$FAKE/appels"
bucket=$FAKE/seau
path() { echo "$bucket/${1#s3://exemple/}"; }
case "$1 $2" in
  "s3 cp")
    args=(); for a in "${@:3}"; do [[ $a == --* || $a == AES256 ]] || args+=("$a"); done
    src=${args[0]} dst=${args[1]}
    [[ -z "${FAIL_UPLOAD:-}" || $dst != s3://* ]] || exit 1
    [[ $src == s3://* ]] && src=$(path "$src")
    [[ $dst == s3://* ]] && { dst=$(path "$dst"); mkdir -p "$(dirname "$dst")"; }
    if [[ $dst == - ]]; then cat "$src"; else cp "$src" "$dst"; fi ;;
  "s3api list-objects-v2")
    keys=$(cd "$bucket" && find . -type f | sed 's|^\./||' | sort | tr '\n' '\t')
    echo "${keys:-None}" ;;
  "sns publish") ;;
  *) exit 1 ;;
esac
"""
DOCKER = r"""#!/usr/bin/env bash
echo "docker $*" >>"$FAKE/appels"
case "$*" in
  *"pg_dump "*) echo "contenu-de-la-base" ;;
  *"pg_restore --list"*) grep -q contenu-de-la-base ;;
  *pg_restore*) cat >"$FAKE/restaure" ;;
  *) cat >/dev/null 2>&1 </dev/null ;;
esac
"""


class SessionTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        (self.folder / "seau").mkdir()
        (self.folder / "etc").mkdir()
        (self.folder / "etc" / "config").write_text("BUCKET=exemple\nIMAGE_PREFIX=ghcr.io/exemple/\n"
                                                     "ALERT_TOPIC=sujet-exemple\n")
        for name, content in (("aws", AWS), ("docker", DOCKER)):
            (self.folder / name).write_text(content)
            (self.folder / name).chmod(0o755)

    def run_tool(self, *arguments, **environment):
        env = {**os.environ, "PATH": f"{self.folder}:{os.environ['PATH']}", "FAKE": str(self.folder),
               "MICROCRM_ETC": str(self.folder / "etc"), "MICROCRM_APP": str(self.folder), **environment}
        return subprocess.run(["bash", str(SCRIPT), *arguments], env=env, capture_output=True, text=True, timeout=30,
                              check=False)

    def put(self, key, content="contenu-de-la-base\n"):
        path = self.folder / "seau" / key
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)

    def calls(self):
        path = self.folder / "appels"
        return path.read_text() if path.exists() else ""

    def test_save_session_depose_la_copie_et_la_relit(self):
        result = self.run_tool("save-session")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.folder / "seau" / "sessions" / "derniere.dump").read_text(), "contenu-de-la-base\n")
        self.assertIn("aws s3 cp --only-show-errors s3://exemple/sessions/derniere.dump", self.calls())

    def test_save_session_echoue_si_l_envoi_echoue(self):
        result = self.run_tool("save-session", FAIL_UPLOAD="1")
        self.assertNotEqual(result.returncode, 0)

    def test_premiere_session_seau_vide(self):
        result = self.run_tool("restore-session")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Première session", result.stdout)
        self.assertNotIn("pg_restore", self.calls())

    def test_restaure_la_derniere_session_sur_un_schema_vide(self):
        self.put("sessions/derniere.dump")
        result = self.run_tool("restore-session")
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        self.assertIn("DROP SCHEMA public CASCADE", calls)
        self.assertLess(calls.index("DROP SCHEMA"), calls.index("--single-transaction"))
        self.assertEqual((self.folder / "restaure").read_text(), "contenu-de-la-base\n")

    def test_sauvegardes_sans_copie_de_session_refuse_la_base_vide(self):
        self.put("microcrm-20261201T020000Z.dump")
        result = self.run_tool("restore-session")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("copie de session", result.stderr)

    def test_copie_illisible_ne_detruit_rien(self):
        self.put("sessions/derniere.dump", "abime\n")
        result = self.run_tool("restore-session")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("DROP SCHEMA", self.calls())

    def test_echeance_depassee_alerte(self):
        self.put("sessions/echeance", "1000\n")
        result = self.run_tool("check-expiry")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("aws sns publish --topic-arn sujet-exemple", self.calls())

    def test_echeance_future_ou_absente_n_alerte_pas(self):
        self.assertEqual(self.run_tool("check-expiry").returncode, 0)
        self.put("sessions/echeance", "99999999999\n")
        self.assertEqual(self.run_tool("check-expiry").returncode, 0)
        self.assertNotIn("sns", self.calls())

    def test_echeance_illisible_alerte(self):
        self.put("sessions/echeance", "demain\n")
        result = self.run_tool("check-expiry")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("sns publish", self.calls())


if __name__ == "__main__":
    unittest.main()
