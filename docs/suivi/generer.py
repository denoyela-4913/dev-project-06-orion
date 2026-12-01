#!/usr/bin/env python3
"""But : produire le suivi de la mission (README.md, avancement.svg et avancement.png) à partir de etapes.json.

Fonctionnement : etapes.json est la seule source ; le tableau et le schéma en sont tirés, ils ne peuvent donc pas se
contredire. L'image PNG est la photographie du SVG par Chromium sans écran (même moyen que le schéma de la CI).
Usage : python3 docs/suivi/generer.py        (aucun paramètre ; sans Chromium, le PNG n'est pas refait et c'est dit)
"""

import html
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
# Deux couleurs, comme demandé : vert pour une étape terminée, orange sinon. Le texte distingue les deux cas orange.
STATES = {"fait": ("✅ Terminée", "Terminée"), "partiel": ("🟧 En cours", "En cours"),
          "a_faire": ("🟧 À faire", "À faire")}
COLOURS = {True: ("#d5f0d5", "#2e7d32"), False: ("#ffe3c2", "#e07b00")}
WIDTH, HEIGHT = 1500, 500


def box(x, y, step):
    fill, stroke = COLOURS[step["etat"] == "fait"]
    dash = ' stroke-dasharray="8 5"' if step["etat"] == "a_faire" else ""
    lines = [(step["code"], 20, "bold"), (step["court"], 15, "normal"), (STATES[step["etat"]][1], 14, "bold")]
    texts = "".join(
        f'<text x="{x + 94}" y="{y + 30 + rank * 28}" font-size="{size}" font-weight="{weight}" '
        f'text-anchor="middle" fill="#1d1d1d">{html.escape(text)}</text>'
        for rank, (text, size, weight) in enumerate(lines))
    return (f'<rect x="{x}" y="{y}" width="188" height="108" rx="10" fill="{fill}" stroke="{stroke}" '
            f'stroke-width="3"{dash}/>{texts}')


def drawing(data):
    steps = data["etapes"]
    done = sum(step["etat"] == "fait" for step in steps)
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{HEIGHT}" '
             f'viewBox="0 0 {WIDTH} {HEIGHT}" font-family="Arial, Helvetica, sans-serif">',
             '<defs><marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" '
             'orient="auto"><path d="M0 0L10 5L0 10z" fill="#555"/></marker></defs>',
             f'<rect width="{WIDTH}" height="{HEIGHT}" fill="#ffffff"/>',
             f'<text x="30" y="44" font-size="28" font-weight="bold">Mission Orion : avancement au '
             f'{"/".join(reversed(data["date"].split("-")))} — {done} étapes terminées sur {len(steps)}</text>']
    for part, y, title in ((1, 105, "Partie 1 — intégration continue"),
                           (2, 285, "Partie 2 — déploiement, infrastructure et mesure")):
        parts.append(f'<text x="30" y="{y - 18}" font-size="19" font-weight="bold" fill="#333">{title}</text>')
        for rank, step in enumerate(s for s in steps if s["partie"] == part):
            x = 30 + rank * 209
            parts.append(box(x, y, step))
            if rank:
                parts.append(f'<line x1="{x - 21}" y1="{y + 54}" x2="{x - 2}" y2="{y + 54}" stroke="#555" '
                             'stroke-width="2" marker-end="url(#a)"/>')
    for x, done_box, dashed, label in ((30, True, False, "Terminée"), (230, False, False, "En cours"),
                                       (430, False, True, "À faire")):
        fill, stroke = COLOURS[done_box]
        dash = ' stroke-dasharray="6 4"' if dashed else ""
        parts.append(f'<rect x="{x}" y="440" width="34" height="22" rx="4" fill="{fill}" stroke="{stroke}" '
                     f'stroke-width="3"{dash}/><text x="{x + 46}" y="457" font-size="16">{label}</text>')
    return "".join(parts) + "</svg>\n"


def links(step):
    return " · ".join(f"[{name}]({target})" for name, target in step["preuves"]) or "—"


def page(data):
    steps = data["etapes"]
    counts = {state: sum(step["etat"] == state for step in steps) for state in STATES}
    day = "/".join(reversed(data["date"].split("-")))
    lines = [
        "# Suivi de la mission : où en est-on ?", "",
        "<!-- Fichier généré par generer.py à partir de etapes.json : ne pas le modifier à la main. -->", "",
        f"**État au {day} : {counts['fait']} étapes terminées sur {len(steps)}**, {counts['partiel']} en cours, "
        f"{counts['a_faire']} à faire.", "", "![Avancement des étapes](avancement.svg)", "",
        "## Les étapes", "",
        "Liste du [descriptif de la mission](<../inputs/PROJET_6-DESCRIPTIF-COMPLET-MISSION-13-étapes.pdf>) : "
        "13 étapes (6 en partie 1, 7 en partie 2 avec l'étape préalable).", "",
        "| Étape | Intitulé | État | Ce qui est fait | Ce qui reste | Preuves |",
        "|---|---|---|---|---|---|"]
    lines += [f"| {s['code']} | {s['titre']} | {STATES[s['etat']][0]} | {s['fait']} | {s['reste']} | {links(s)} |"
              for s in steps]
    lines += ["", "## Les livrables", "", "| Livrable | État | Remarque |", "|---|---|---|"]
    for item in data["livrables"]:
        name = f"[{item['nom']}]({item['lien']})" if item["lien"] else item["nom"]
        lines.append(f"| {name} | {STATES[item['etat']][0]} | {item['remarque']} |")
    lines += [
        "", "## Comment lire ce suivi", "",
        "- **Terminée** : les résultats attendus par le sujet sont dans le dépôt. C'est une évaluation faite à partir "
        "du dépôt, **pas une validation du mentor**.",
        "- Une étape dont un élément demandé manque reste **en cours**, même si une autre solution fonctionne.",
        "- La soutenance et la validation par le mentor ne sont pas suivies ici.",
        "- Détail technique : [dernier lot](../SESSION.md) et [tâches](../BACKLOG.md).", "",
        "## Mettre à jour", "",
        "Modifier [`etapes.json`](etapes.json) (états : `fait`, `partiel`, `a_faire`), puis lancer "
        "`python3 docs/suivi/generer.py` et commiter les quatre fichiers.", ""]
    return "\n".join(lines)


def photograph(source, target):
    browser = shutil.which("chromium-browser") or shutil.which("chromium")
    if not browser:
        print("Chromium absent : avancement.png n'a pas été refait.")
        return
    # Le Chromium installé par snap ne voit pas /tmp : fichiers intermédiaires sous le dossier personnel.
    with tempfile.TemporaryDirectory(dir=Path.home(), prefix="suivi-") as folder:
        page_file, shot = Path(folder) / "page.html", Path(folder) / "shot.png"
        page_file.write_text(f'<body style="margin:0">{source.read_text()}</body>')
        subprocess.run([browser, "--headless", "--disable-gpu", "--hide-scrollbars",
                        f"--window-size={WIDTH},{HEIGHT}", f"--screenshot={shot}", page_file.as_uri()],
                       check=True, capture_output=True, timeout=90)
        shutil.copyfile(shot, target)


def main():
    data = json.loads((HERE / "etapes.json").read_text())
    unknown = {item["etat"] for item in data["etapes"] + data["livrables"]} - set(STATES)
    if unknown:
        raise SystemExit(f"état inconnu dans etapes.json : {unknown}")
    (HERE / "avancement.svg").write_text(drawing(data))
    (HERE / "README.md").write_text(page(data))
    photograph(HERE / "avancement.svg", HERE / "avancement.png")
    print("Suivi généré : docs/suivi/README.md, avancement.svg, avancement.png")


if __name__ == "__main__":
    main()
