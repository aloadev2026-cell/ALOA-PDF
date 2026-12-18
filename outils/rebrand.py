#!/usr/bin/env python3
"""Passe un checkout de PdfCraft (et les catalogues craft-i18n) sous la marque ALOA.

  python3 aloa/rebrand.py textes  <pdfcraft>     textes et identifiants du code
  python3 aloa/rebrand.py langues <craft-i18n>   memes textes dans les traductions

Ne touche jamais a LICENSE-*, NOTICE, ATTRIBUTION*, licenses/ : la licence MIT impose de les garder.
"""
import pathlib, re, subprocess, sys
NOM, EXE = "ALOA PDF", "aloa-pdf"

def ligne(l):
    l = re.sub(r"\bPdfCraft\b", NOM, l)
    return re.sub(r"\bpdfcraft-cli\b(?!/)", EXE + "-cli", l)

def textes(racine):
    sortie = subprocess.run(["git", "ls-files", "crates", "apps"], cwd=racine, capture_output=True, text=True, check=True).stdout.split("\n")
    for f in sortie:
        if not f.endswith(".rs") or f.endswith("profile_root.rs"):   # profile_root : canal Nightly, jamais compile ici
            continue
        p = pathlib.Path(racine, f); src = open(p, encoding="utf8", newline="").read(); out = []
        for l in src.split("\n"):
            if l.lstrip().startswith("//"):
                out.append(l); continue
            n = ligne(l)
            # identifiants propres, pour cohabiter avec un PdfCraft d'origine
            n = n.replace('id: "pdfcraft"', f'id: "{EXE}"').replace('LogNames::new("pdfcraft")', f'LogNames::new("{EXE}")')
            n = re.sub(r"CARGO_BIN_EXE_pdfcraft(-cli)?", lambda m: f"CARGO_BIN_EXE_{EXE}{m[1] or ''}", n)
            n = n.replace('"PdfCraftData"', '"ALOA PDF Data"')
            out.append(n)
        new = "\n".join(out)
        if new != src: p.write_text(new, encoding="utf8", newline="")

# Textes nouveaux, absents des catalogues d'origine.
NOUVEAUX = {
  "fr": {
    "Contact ALOA technical support": "Contacter le support technique ALOA",
    "Support address copied: {mail}. If no email window opens, paste it into your email software.": "Adresse du support copiée : {mail}. Si aucune fenêtre de message ne s'ouvre, collez-la dans votre messagerie.",
    "ALOA INFORMATIQUE website": "Site web d'ALOA INFORMATIQUE",
    "PDF software supplied by ALOA INFORMATIQUE.": "Logiciel PDF proposé par ALOA INFORMATIQUE.",
    "Read, edit and secure your PDFs — everything stays on your computer.": "Lisez, modifiez et sécurisez vos PDF : tout reste sur votre ordinateur.",
    "Need help?": "Besoin d'aide ?",
    "Support": "Support",
    "Email ALOA technical support at {mail}.": "Écrivez au support technique ALOA : {mail}.",
    "Open-source notices": "Mentions open source",
    "Files you open in ALOA PDF appear here": "Les fichiers que vous ouvrez dans ALOA PDF apparaissent ici",
    "Only web (http, https) and email addresses open, and ALOA PDF asks first, as for other links.": "Seules les adresses web (http, https) et e-mail s'ouvrent, et ALOA PDF demande d'abord confirmation, comme pour les autres liens.",
    "ALOA PDF's checks now find no problems for {level}. This is not a validator result. Save to keep the changes.": "Les contrôles d'ALOA PDF ne trouvent plus de problème pour {level}. Ce n'est pas le résultat d'un validateur. Enregistrez pour conserver les modifications.",
    "ALOA PDF's checks found no problems for {level}. This is not a validator result.": "Les contrôles d'ALOA PDF n'ont trouvé aucun problème pour {level}. Ce n'est pas le résultat d'un validateur.",
  }
}
for _l in pathlib.Path(__file__).with_name("traductions-fr.tsv").read_text(encoding="utf8").splitlines():
    if _l.startswith("\t"):
        _, _a, _b = _l.split("\t"); NOUVEAUX["fr"][_a] = _b
RETIRES = re.compile(r"ArtCraft|Discord")

def langues(racine):
    for d in sorted(pathlib.Path(racine, "locales").iterdir()):
        for nom in ("pdfcraft.tsv", "common.tsv"):
            p = d / nom
            if not p.exists(): continue
            ls = []
            for l in open(p, encoding="utf8", newline="").read().split("\n"):
                if l.startswith("#"): ls.append(l); continue
                if RETIRES.search(l): continue
                n = ligne(l)
                if d.name == "fr" and n.count("\t") >= 2:      # elision : de PdfCraft -> d'ALOA PDF
                    a, b, c = n.split("\t", 2)
                    c = re.sub(r"\b([Dd])e ALOA", r"\1'ALOA", c); c = re.sub(r"\b([Qq]u)e ALOA", r"\1'ALOA", c)
                    n = "\t".join((a, b, c))
                if d.name == "fr": n = re.sub(r"\tPart of\t.*", "\tPart of\tProposé par", n)
                ls.append(n)
            if nom == "pdfcraft.tsv":
                deja = {x.split("\t")[1] for x in ls if x.count("\t") >= 2}
                while ls and not ls[-1]: ls.pop()
                ls += [f"\t{k}\t{v}" for k, v in NOUVEAUX.get(d.name, {}).items() if k not in deja] + [""]
            p.write_text("\n".join(ls), encoding="utf8", newline="")

if __name__ == "__main__":
    {"textes": textes, "langues": langues}[sys.argv[1]](sys.argv[2])
