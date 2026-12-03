#!/usr/bin/env python3
"""But : produire architecture_cloud.svg, schéma de l'infrastructure AWS et de son lien avec la chaîne DevOps.

Fonctionnement : les boîtes et les flèches sont décrites ici et écrites en SVG, sans outil à installer. Le schéma
suit deploy/terraform/aws/ : le modifier avec le code.
Usage : python3 docs/livrables/documentation/dessiner_schema_cloud.py        (aucun paramètre)
"""

import html
from pathlib import Path

TARGET = Path(__file__).resolve().parent / "architecture_cloud.svg"
# Zones : (x, y, largeur, hauteur, titre, fond, trait)
ZONES = [
    (20, 20, 960, 150, "Chaîne DevOps (GitHub)", "#f4f1fa", "#7d5fb2"),
    (20, 230, 220, 420, "Poste de l'opérateur", "#f5f5f5", "#777777"),
    (270, 200, 710, 480, "AWS, région eu-north-1 (Stockholm)", "#fff8ec", "#e07b00"),
    (290, 240, 440, 420, "VPC 10.20.0.0/16 — sous-réseau public 10.20.1.0/24, une zone", "#eef6ee", "#2e7d32"),
    (310, 300, 400, 270, "EC2 t3.small, Ubuntu 24.04, disque chiffré, rôle IAM", "#ffffff", "#2e7d32"),
]
# Boîtes : (x, y, largeur, hauteur, lignes)
BOXES = [
    (40, 65, 250, 85, ["Dépôt et GitHub Actions", "lint, tests, Sonar, Trivy,", "staging sur cluster jetable"]),
    (370, 65, 250, 85, ["GHCR", "images front et back,", "désignées par empreinte"]),
    (700, 65, 260, 85, ["Pré-version GitHub", "images-digests.env,", "notes, chart Helm"]),
    (40, 290, 180, 80, ["Terraform", "crée et détruit", "les ressources"]),
    (40, 420, 180, 80, ["AWS CLI + Session", "Manager : terminal", "et tunnel 4443"]),
    (40, 550, 180, 80, ["Navigateur", "https://localhost:4443"]),
    (330, 340, 360, 55, ["front : Caddy, écoute 127.0.0.1:443 seulement"]),
    (330, 410, 170, 60, ["back : Spring Boot"]),
    (520, 410, 170, 60, ["PostgreSQL 18", "volume Docker"]),
    (330, 490, 360, 60, ["outil microcrm + minuterie systemd (02 h UTC)", "sauvegarde, restauration, déploiement"]),
    (330, 595, 360, 45, ["Groupe de sécurité : aucune entrée ; sortie 80 et 443"]),
    (750, 250, 210, 75, ["S3 : sauvegardes", "chiffré, versionné, privé,", "30 jours, TLS imposé"]),
    (750, 350, 210, 65, ["Systems Manager", "accès sans SSH ni clé"]),
    (750, 440, 210, 65, ["CloudWatch : 3 alarmes", "récupération, redémarrage"]),
    (750, 530, 210, 50, ["SNS : courriel"]),
    (750, 600, 210, 60, ["AWS Budgets", "alerte par courriel"]),
]
# Flèches : (points, libellé, position du libellé)
ARROWS = [
    ([(290, 107), (370, 107)], "publie", (305, 99)),
    ([(620, 107), (700, 107)], "relève", (638, 99)),
    ([(495, 150), (495, 240)], "images tirées par l'instance", (503, 193)),
    ([(220, 330), (270, 330)], "", None),
    ([(220, 460), (270, 460)], "", None),
    ([(130, 550), (130, 500)], "", None),
    ([(710, 520), (730, 520), (730, 288), (750, 288)], "", None),
    ([(750, 382), (712, 382)], "", None),
    ([(855, 505), (855, 530)], "", None),
]


def text(x, y, content, size=13, weight="normal", anchor="start", colour="#111111"):
    return (f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" text-anchor="{anchor}" '
            f'fill="{colour}">{html.escape(content)}</text>')


def main():
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 700" width="1000" height="700" '
             'font-family="Arial, Helvetica, sans-serif"><rect width="1000" height="700" fill="#ffffff"/>',
             '<defs><marker id="f" markerWidth="9" markerHeight="8" refX="8" refY="4" orient="auto">'
             '<path d="M0,0 L9,4 L0,8 z" fill="#333333"/></marker></defs>']
    for x, y, width, height, title, fill, stroke in ZONES:
        parts.append(f'<rect x="{x}" y="{y}" width="{width}" height="{height}" rx="8" fill="{fill}" '
                     f'stroke="{stroke}" stroke-width="1.5"/>')
        parts.append(text(x + 12, y + 22, title, 13, "bold", colour=stroke))
    for x, y, width, height, lines in BOXES:
        parts.append(f'<rect x="{x}" y="{y}" width="{width}" height="{height}" rx="6" fill="#ffffff" '
                     'stroke="#444444"/>')
        first = y + height / 2 - (len(lines) - 1) * 8 + 4
        for index, line in enumerate(lines):
            parts.append(text(x + width / 2, first + index * 16, line, 12.5, "bold" if index == 0 else "normal",
                              "middle"))
    for points, label, place in ARROWS:
        path = " ".join(f"{x},{y}" for x, y in points)
        parts.append(f'<polyline points="{path}" fill="none" stroke="#333333" stroke-width="1.6" marker-end="url(#f)"/>')
        if label:
            parts.append(text(place[0], place[1], label, 11.5))
    parts.append("</svg>\n")
    TARGET.write_text("".join(parts), encoding="utf-8")
    print(f"généré : {TARGET.name}")


if __name__ == "__main__":
    main()
