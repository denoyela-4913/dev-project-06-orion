"""Les tests sont à part des scripts : ajoute au chemin d'import les dossiers des modules testés.

Importé en tête de chaque test qui importe un module de scripts/.
"""
import sys
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent
DOSSIERS = ("qualite", "release", "elk", ".",)
sys.path.extend(str(SCRIPTS / dossier) for dossier in DOSSIERS)
