#!/usr/bin/env python3
"""Rassemble ce que l'installeur ALOA PDF embarque : les deux programmes, les modèles OCR et
toutes les mentions de licence (obligatoires pour chaque copie distribuée).

  python3 outils/preparer.py <pdfcraft> <dossier des .exe> <modeles> <craft-fonts> <sortie>
"""
import pathlib, shutil, sys

src, binaires, modeles, polices, sortie = map(pathlib.Path, sys.argv[1:6])
if sortie.exists():
    shutil.rmtree(sortie)
(sortie / "LICENCES").mkdir(parents=True)
for exe in ("aloa-pdf.exe", "aloa-pdf-cli.exe"):
    shutil.copy2(binaires / exe, sortie / exe)
shutil.copytree(modeles, sortie / "models")
if not list((sortie / "models").glob("*.onnx")):
    sys.exit("aucun modèle OCR")
L = sortie / "LICENCES"
for nom, cible in (("LICENSE-MIT", "LICENSE-MIT.txt"), ("LICENSE-APACHE", "LICENSE-APACHE.txt"), ("NOTICE", "NOTICE.txt"),
                   ("ATTRIBUTION.md", "ATTRIBUTION.txt"), ("assets/app-icon/LICENSE-document.txt", "LICENSE-document.txt")):
    if (src / nom).exists():
        shutil.copy2(src / nom, L / cible)
for motif in ("assets/fonts/OFL-*.txt", "assets/icons/LICENSE-*.txt"):
    for f in src.glob(motif):
        shutil.copy2(f, L / f.name)
for f in (src / "licenses").rglob("*"):
    if f.is_file():
        nom = "_".join(f.relative_to(src / "licenses").parts)
        shutil.copy2(f, L / (nom if nom.endswith(".txt") else nom + ".txt"))
for f in polices.glob("fonts/*/OFL.txt"):
    shutil.copy2(f, L / f"OFL-{f.parent.name}.txt")
print(f"{len(list(L.iterdir()))} fichiers de licence")
