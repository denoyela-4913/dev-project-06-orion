"""Journaux d'une autre machine : Filebeat de l'application (compose.agent.yaml) et signature de son certificat."""

import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ELK = ROOT / "deploy" / "elk"


def image(name):
    return re.findall(r"image: (docker\.elastic\.co/beats/filebeat\S+)", (ELK / name).read_text())


class AgentCompose(unittest.TestCase):
    def test_meme_image_que_la_pile(self):
        self.assertEqual(image("compose.agent.yaml"), image("compose.yaml"))
        self.assertEqual(len(image("compose.agent.yaml")), 1)

    def test_logstash_n_est_publie_que_sur_demande(self):
        base = (ELK / "compose.yaml").read_text()
        self.assertNotIn("5044:5044", base)
        self.assertIn("${LOGSTASH_BIND:?}:5044:5044", (ELK / "compose.remote.yaml").read_text())


@unittest.skipUnless(shutil.which("openssl"), "openssl absent")
class SignatureDuCertificatDeLAgent(unittest.TestCase):
    """Une copie de scripts/elk/elk.sh signe, avec sa propre autorité, une demande faite ailleurs."""

    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.root = Path(cls.folder.name)
        (cls.root / "scripts" / "elk").mkdir(parents=True)
        (cls.root / "deploy" / "elk").mkdir(parents=True)
        shutil.copy(ROOT / "scripts" / "elk" / "elk.sh", cls.root / "scripts" / "elk")
        subprocess.run(["bash", cls.root / "scripts" / "elk" / "elk.sh", "init"], check=True, capture_output=True, timeout=120)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def run_command(self, *command, **options):
        return subprocess.run(command, cwd=self.root, capture_output=True, text=True, timeout=60, **options)

    def test_certificat_client_signe_par_l_autorite(self):
        self.run_command("openssl", "req", "-new", "-newkey", "rsa:2048", "-noenc", "-subj", "/CN=filebeat",
                         "-keyout", "agent.key", "-out", "agent.csr",
                         # Une demande qui voudrait être une autorité ne doit pas l'obtenir.
                         "-addext", "basicConstraints=CA:TRUE", check=True)
        signed = self.run_command("bash", "scripts/elk/elk.sh", "sign-agent", input=(self.root / "agent.csr").read_text())
        self.assertEqual(signed.returncode, 0, signed.stderr)
        (self.root / "agent.crt").write_text(signed.stdout)
        verified = self.run_command("openssl", "verify", "-purpose", "sslclient", "-CAfile",
                                    "deploy/elk/certs/ca/ca.crt", "agent.crt")
        self.assertEqual(verified.returncode, 0, verified.stderr)
        text = self.run_command("openssl", "x509", "-in", "agent.crt", "-noout", "-text", check=True).stdout
        self.assertIn("CA:FALSE", text)
        self.assertNotIn("CA:TRUE", text)
        self.assertNotIn("TLS Web Server Authentication", text)


if __name__ == "__main__":
    unittest.main()
