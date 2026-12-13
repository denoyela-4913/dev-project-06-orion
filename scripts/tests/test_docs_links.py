"""Les manuels ne renvoient qu'à ce qui existe : fichiers liés, sections visées, scripts cités dans les commandes.

Un script renommé ou un titre reformulé casserait sinon un renvoi sans que rien ne le signale.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MANUALS = [ROOT / "README.md", *sorted((ROOT / "docs").glob("*.md")), *sorted((ROOT / "deploy").rglob("*.md"))]
LINK = re.compile(r"\[(?:[^\[\]]|\[[^\]]*\])*\]\(([^)\s]+)\)")
SCRIPT = re.compile(r"(?<![\w/-])scripts/[\w/-]+\.(?:sh|py)\b")


def anchors(path):
    """Les ancres que GitHub donne aux titres d'un document."""
    found, fenced = {}, False
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("```"):
            fenced = not fenced
        elif not fenced and line.startswith("#"):
            slug = re.sub(r"[^\w\- ]", "", line.lstrip("#").strip().lower()).replace(" ", "-")
            count = found.get(slug, -1) + 1
            found[slug] = count
            if count:
                found[f"{slug}-{count}"] = 0
    return set(found)


class DocumentationLinkTests(unittest.TestCase):
    def test_relative_links_point_to_an_existing_file_and_section(self):
        for manual in MANUALS:
            for target in LINK.findall(manual.read_text(encoding="utf-8")):
                if re.match(r"[a-z]+:", target):
                    continue
                path, _, anchor = target.partition("#")
                linked = (manual.parent / path).resolve() if path else manual
                with self.subTest(manual=str(manual.relative_to(ROOT)), link=target):
                    self.assertTrue(linked.exists(), "fichier introuvable")
                    if anchor and linked.suffix == ".md":
                        self.assertIn(anchor, anchors(linked), "section introuvable")

    def test_cited_scripts_exist(self):
        for manual in MANUALS:
            for script in set(SCRIPT.findall(manual.read_text(encoding="utf-8"))):
                with self.subTest(manual=str(manual.relative_to(ROOT)), script=script):
                    self.assertTrue((ROOT / script).is_file(), "script introuvable")


if __name__ == "__main__":
    unittest.main()
