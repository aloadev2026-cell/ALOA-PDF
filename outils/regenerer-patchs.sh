#!/bin/bash
# À lancer dans un checkout de PdfCraft où la branche ALOA est à jour :
#   - le commit « ALOA PDF : textes » est rebrand.py appliqué à la version de base ;
#   - les commits suivants sont les changements ALOA (un patch chacun).
# Usage : outils/regenerer-patchs.sh <checkout pdfcraft> <commit textes> <tag de base>
set -euo pipefail
ici=$(cd "$(dirname "$0")/.." && pwd)
rm -f "$ici"/patches/*.patch
git -C "$1" format-patch --binary --zero-commit -N "$2..HEAD" -o "$ici/patches" >/dev/null
echo "$3" > "$ici/patches/BASE"
ls "$ici/patches"
