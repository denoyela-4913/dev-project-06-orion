#!/usr/bin/env python3
"""But : produire rapport_performance.pdf à partir de rapport_performance.md.

Fonctionnement : pandoc en fait une page HTML autonome (images comprises), imprimée en A4 par Chromium sans écran.
Les captures sont recadrées par la feuille de style pour retirer le bas vide des pages de Kibana.
Usage : python3 docs/livrables/rapport_performance/generer_pdf.py        (aucun paramètre ; pandoc et chromium)
"""

import shutil
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
STYLE = """<style>
@page { size: A4; margin: 15mm 14mm; }
body { font-family: Arial, Helvetica, sans-serif; font-size: 10.5pt; line-height: 1.4; max-width: none; padding: 0; }
h1.title { font-size: 19pt; margin-bottom: 2pt; } .subtitle { color: #555; margin-top: 0; }
h2 { font-size: 13.5pt; border-bottom: 1px solid #999; padding-bottom: 2pt; margin-top: 16pt; }
h3 { font-size: 11.5pt; } h2, h3 { break-after: avoid; }
table { border-collapse: collapse; width: 100%; font-size: 9.5pt; margin: 6pt 0; }
th, td { border: 1px solid #bbb; padding: 3pt 5pt; text-align: left; vertical-align: top; }
tr { break-inside: avoid; }
blockquote { border-left: 4px solid #e07b00; background: #fff3e6; margin: 8pt 0; padding: 6pt 10pt; }
code { font-size: 9pt; }
figure { margin: 8pt 0; break-inside: avoid; } figcaption { font-size: 9pt; color: #444; }
img.capture { width: 100%; object-fit: cover; object-position: top; border: 1px solid #bbb; }
img.basse { aspect-ratio: 1600 / 1000; } img.haute { aspect-ratio: 1600 / 1420; }
img.k6-resume { aspect-ratio: 1350 / 575; } img.k6-graphes { aspect-ratio: 1400 / 1000; }
</style>"""


def main():
    browser = shutil.which("chromium-browser") or shutil.which("chromium")
    if not browser or not shutil.which("pandoc"):
        raise SystemExit("ÉCHEC: pandoc et chromium sont nécessaires")
    # Le Chromium installé par snap ne voit pas /tmp : fichiers intermédiaires sous le dossier personnel.
    with tempfile.TemporaryDirectory(dir=Path.home(), prefix="rapport-") as folder:
        style, page = Path(folder) / "style.html", Path(folder) / "rapport.html"
        style.write_text(STYLE)
        subprocess.run(["pandoc", "rapport_performance.md", "-s", "--embed-resources", "-H", str(style),
                        "-o", str(page)], cwd=HERE, check=True, timeout=120)
        printed = Path(folder) / "rapport.pdf"
        subprocess.run([browser, "--headless", "--disable-gpu", "--no-pdf-header-footer",
                        f"--print-to-pdf={printed}", page.as_uri()], check=True, capture_output=True, timeout=120)
        shutil.copyfile(printed, HERE / "rapport_performance.pdf")
    print("généré : rapport_performance.pdf")


if __name__ == "__main__":
    main()
