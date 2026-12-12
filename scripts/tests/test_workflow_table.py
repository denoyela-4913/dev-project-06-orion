"""Le tableau « Qui lance quoi » de docs/CI.md et les noms affichés des workflows AWS disent quel script tourne.

Les scripts AWS ne portent pas le nom de leur workflow : sans ce contrôle, le lien écrit pourrait mentir en silence.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / ".github" / "workflows"
# Workflow AWS -> script cité par son nom affiché (celui de la cible actuelle, EKS).
MAIN_SCRIPT = {
    "staging-aws.yml": "staging_eks.sh",
    "promote.yml": "eks_aws.sh",
    "production-aws-stop.yml": "eks_aws.sh",
}


def launched(workflow):
    """Les scripts de scripts/aws/ que le workflow cite hors commentaires."""
    lines = (WORKFLOWS / workflow).read_text().splitlines()
    code = "\n".join(line for line in lines if not line.lstrip().startswith("#"))
    return set(re.findall(r"scripts/aws/(\w+\.sh)", code))


def table_row(workflow):
    section = (ROOT / "docs" / "CI.md").read_text().partition("\n## Qui lance quoi\n")[2].partition("\n## ")[0]
    rows = [line for line in section.splitlines() if line.startswith("|") and f"`{workflow}`" in line]
    return rows[0] if len(rows) == 1 else ""


class WorkflowTableTests(unittest.TestCase):
    def test_each_script_launched_by_a_workflow_is_in_its_row(self):
        for workflow, main in MAIN_SCRIPT.items():
            with self.subTest(workflow=workflow):
                self.assertIn(main, launched(workflow))
                row = table_row(workflow)
                for script in launched(workflow):
                    self.assertIn(script, row, f"docs/CI.md, « Qui lance quoi » : {workflow} lance {script}")

    def test_the_displayed_name_cites_the_script(self):
        for workflow, main in MAIN_SCRIPT.items():
            with self.subTest(workflow=workflow):
                name = re.search(r"^name: (.*)$", (WORKFLOWS / workflow).read_text(), flags=re.M).group(1)
                self.assertIn(main, name)


if __name__ == "__main__":
    unittest.main()
