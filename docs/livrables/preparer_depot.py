#!/usr/bin/env python3
"""But : préparer l'archive à déposer sur la plateforme, nommée comme le demande « Livrables et soutenance (option B) ».

Fonctionnement : dans ~/orion-depot (hors du dépôt, car les noms portent l'identité de l'auteur), écrit les trois
livrables : 1. le lien public du dépôt (lu dans `git remote`), 2. la documentation CI/CD (documentation
d'infrastructure suivie du plan de CD, réunies par pdfunite), 3. le rapport de performance ; puis les zippe sous
<Titre>_<Nom>_<Prenom>.zip. Régénérer les PDF avant, s'ils ont changé.
Usage : python3 docs/livrables/preparer_depot.py <Nom> <Prenom> <mmaaaa>   (mmaaaa : démarrage du projet)
"""

import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
TITLE = "MicroCRM_Option_B"


def main():
    args = sys.argv[1:]
    if len(args) != 3 or not all(re.fullmatch(r"[A-Za-zÀ-ÿ-]+", a) for a in args[:2]) \
            or not re.fullmatch(r"(0[1-9]|1[0-2])20\d\d", args[2]):
        print(__doc__.split("Usage : ")[1].strip(), file=sys.stderr)
        raise SystemExit(2)
    last, first, date = args
    browser = shutil.which("chromium-browser") or shutil.which("chromium")
    if not browser or not shutil.which("pdfunite"):
        raise SystemExit("ÉCHEC: chromium et pdfunite (poppler-utils) sont nécessaires")

    url = subprocess.run(["git", "remote", "get-url", "origin"], cwd=HERE, check=True, capture_output=True,
                         text=True, timeout=30).stdout.strip()
    url = re.sub(r"^git@github\.com:", "https://github.com/", url).removesuffix(".git")

    out = Path.home() / "orion-depot"
    out.mkdir(exist_ok=True)
    names = [out / f"{last}_{first}_{number}_option B_{label}_{date}.pdf" for number, label in
             ((1, "lien"), (2, "documentation CI-CD"), (3, "rapport de performance"))]

    # Le Chromium installé par snap ne voit pas /tmp : fichiers intermédiaires sous le dossier personnel.
    with tempfile.TemporaryDirectory(dir=Path.home(), prefix="depot-") as folder:
        page = Path(folder) / "lien.html"
        page.write_text(f"""<!doctype html><meta charset="utf-8">
<body style="font-family: Arial, sans-serif; margin: 2cm">
<h1>MicroCRM (Orion), Option B : lien du dépôt</h1>
<p><a href="{url}">{url}</a></p>
<p>Dépôt public sur GitHub, accepté par le mentor à la place de GitLab. Il contient : Dockerfile ; images publiées
sur GitHub Container Registry (jointes à chaque version par leur empreinte) ; infrastructure en code (deploy/, sans
identifiants) ; pipeline CI/CD (.github/workflows/) ; scripts de test, de déploiement et de sauvegarde (scripts/) ;
README avec les instructions de déploiement.</p>
""", encoding="utf-8")
        printed = Path(folder) / "lien.pdf"
        subprocess.run([browser, "--headless", "--disable-gpu", "--no-pdf-header-footer",
                        f"--print-to-pdf={printed}", page.as_uri()], check=True, capture_output=True, timeout=120)
        shutil.copyfile(printed, names[0])

    docs = HERE / "documentation"
    subprocess.run(["pdfunite", str(docs / "documentation_infrastructure.pdf"), str(docs / "plan_cd.pdf"),
                    str(names[1])], check=True, timeout=60)
    shutil.copyfile(HERE / "rapport_performance" / "rapport_performance.pdf", names[2])

    archive = out / f"{TITLE}_{last}_{first}.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as bundle:
        for name in names:
            bundle.write(name, name.name)
    print(f"généré : {archive}")
    for name in names:
        print(f"  {name.name}")


if __name__ == "__main__":
    main()
