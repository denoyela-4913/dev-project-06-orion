#!/usr/bin/env python3
"""But : produire les PDF de la documentation d'infrastructure et du plan de déploiement continu.

Fonctionnement : pandoc fait de chaque fichier Markdown une page HTML autonome (schémas compris), imprimée en A4 par
Chromium sans écran. Schémas à refaire avant, s'ils ont changé : dessiner_schema_cloud.py, ../render_schema.py.
Usage : python3 docs/livrables/documentation/generer_pdf.py        (aucun paramètre ; pandoc et chromium)
"""

import shutil
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
DOCUMENTS = ("documentation_infrastructure", "plan_cd")
STYLE = """<style>
@page { size: A4; margin: 15mm 14mm; }
body { font-family: Arial, Helvetica, sans-serif; font-size: 10pt; line-height: 1.4; max-width: none; padding: 0; }
h1.title { font-size: 18pt; margin-bottom: 2pt; } .subtitle { color: #555; margin-top: 0; }
h2 { font-size: 13pt; border-bottom: 1px solid #999; padding-bottom: 2pt; margin-top: 15pt; }
h3 { font-size: 11pt; } h4 { font-size: 10pt; } h2, h3, h4 { break-after: avoid; }
table { border-collapse: collapse; width: 100%; font-size: 9pt; margin: 6pt 0; }
th, td { border: 1px solid #bbb; padding: 3pt 5pt; text-align: left; vertical-align: top; }
tr { break-inside: avoid; }
blockquote { border-left: 4px solid #e07b00; background: #fff3e6; margin: 8pt 0; padding: 6pt 10pt; }
pre { background: #f5f5f5; padding: 6pt 8pt; font-size: 8pt; white-space: pre-wrap; break-inside: avoid; }
code { font-size: 8.5pt; }
figure { margin: 8pt 0; break-inside: avoid; } figcaption { font-size: 9pt; color: #444; }
img.schema { width: 100%; border: 1px solid #bbb; }
</style>"""


def main():
    browser = shutil.which("chromium-browser") or shutil.which("chromium")
    if not browser or not shutil.which("pandoc"):
        raise SystemExit("ÉCHEC: pandoc et chromium sont nécessaires")
    # Le Chromium installé par snap ne voit pas /tmp : fichiers intermédiaires sous le dossier personnel.
    with tempfile.TemporaryDirectory(dir=Path.home(), prefix="documentation-") as folder:
        style = Path(folder) / "style.html"
        style.write_text(STYLE)
        for name in DOCUMENTS:
            page, printed = Path(folder) / f"{name}.html", Path(folder) / f"{name}.pdf"
            subprocess.run(["pandoc", f"{name}.md", "-s", "--embed-resources", "-H", str(style), "-o", str(page)],
                           cwd=HERE, check=True, timeout=120)
            subprocess.run([browser, "--headless", "--disable-gpu", "--no-pdf-header-footer",
                            f"--print-to-pdf={printed}", page.as_uri()], check=True, capture_output=True,
                           timeout=120)
            shutil.copyfile(printed, HERE / f"{name}.pdf")
            print(f"généré : {name}.pdf")


if __name__ == "__main__":
    main()
