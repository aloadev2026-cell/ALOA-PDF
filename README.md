# ALOA PDF

Version ALOA INFORMATIQUE de [PdfCraft](https://github.com/storytold/pdfcraft) (MIT OR Apache-2.0),
avec licence par poste et mises à jour automatiques. Support : technique@aloa-informatique.com

## Ce que contient ce dépôt

| Dossier | Rôle |
|---|---|
| `patches/` | Les changements ALOA, appliqués sur PdfCraft après `outils/rebrand.py` ; `patches/BASE` est la version PdfCraft sur laquelle ils ont été écrits |
| `outils/` | `rebrand.py` (textes et traductions), `preparer.py` (fichiers de l'installeur et licences), `regenerer-patchs.sh` |
| `.github/workflows/aloa-pdf.yml` | Chaque jour : nouvelle version PdfCraft ? → marque ALOA → compilation Windows → installeur → brouillon sur le serveur |
| `supabase/` | Base des licences (`migrations/`) et fonction `licence` (activation, contrôle, lien de mise à jour) |
| `console/` | La console admin (page Claude reliée au connecteur Supabase du projet) |

## Fonctionnement

- **Licence** : une clé `ALOA-XXXX-XXXX-XXXX-XXXX` par client, pour N postes, jusqu'à une date. Sans licence
  valide, ALOA PDF n'affiche que l'écran d'activation, et `aloa-pdf-cli` refuse de travailler.
- **Contrôle** : au démarrage puis toutes les 12 h, le poste demande un jeton signé (Ed25519, clé dans le
  coffre Supabase). Hors ligne, le dernier jeton vaut 7 jours au plus, jamais après la fin de la licence.
- **Mises à jour** : une version publiée depuis la console est proposée aux seuls postes sous licence,
  téléchargée en tâche de fond, vérifiée (SHA-256 signé), puis installée à la fermeture ou tout de suite.
- **Nouvelle version PdfCraft** : le workflow la recompile sous la marque ALOA et la dépose en brouillon.
  Si un patch ne s'applique plus, rien n'est publié et une issue est ouverte.

## À configurer une fois

1. Secrets du dépôt (*Settings → Secrets and variables → Actions*) : `SUPABASE_URL`
   (`https://jueydqsdhcjofoclrjjw.supabase.co`) et `SUPABASE_SECRET_KEY` (clé secrète du projet).
2. Supabase : plan Pro, puis *Storage → Settings* : limite de taille des fichiers à 300 Mo
   (l'installeur fait environ 115 Mo ; le plan gratuit plafonne à 50 Mo).
3. Signature (facultatif) : `WINDOWS_CERTIFICATE` + `WINDOWS_CERTIFICATE_PASSWORD`, ou les six secrets
   `AZURE_*` d'Azure Artifact Signing. Sans eux, l'installeur n'est pas signé.

## Reprendre un patch qui ne s'applique plus

```bash
git clone https://github.com/storytold/pdfcraft && cd pdfcraft
git checkout -b aloa vX.Y.Z && python3 ../aloa-pdf/outils/rebrand.py textes . && git commit -qam "textes"
git am -3 ../aloa-pdf/patches/*.patch      # corriger les conflits, git am --continue
../aloa-pdf/outils/regenerer-patchs.sh . <commit textes> vX.Y.Z
```

## Licences

Le code de PdfCraft reste sous MIT OR Apache-2.0 : les textes `LICENSE-*`, `NOTICE` et le dossier `LICENCES`
de l'installeur doivent accompagner chaque copie. Les modèles OCR (CC BY-SA 4.0) restent des fichiers
lisibles à côté du programme. Le nom et le logo ALOA appartiennent à ALOA INFORMATIQUE.
