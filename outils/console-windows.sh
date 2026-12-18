#!/bin/bash
# Fabrique console/windows/aloa-console-licences.exe : Node.js pour Windows avec la console embarquée
# (Single Executable Application). La version de Node utilisée ici doit être celle de node-win-x64.
set -euo pipefail
cd "$(dirname "$0")/../console"
V=$(node -p 'process.versions.node')
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cat > "$T/sea.json" <<J
{"main":"serveur.cjs","output":"$T/blob","disableExperimentalSEAWarning":true,"useSnapshot":false,"useCodeCache":false,"assets":{"index.html":"index.html"}}
J
node --experimental-sea-config "$T/sea.json"
(cd "$T" && npm pack --silent "node-win-x64@$V" >/dev/null && tar xzf node-win-x64-*.tgz)
cp "$T/package/bin/node.exe" windows/aloa-console-licences.exe
npx --yes postject@1.0.0-alpha.6 windows/aloa-console-licences.exe NODE_SEA_BLOB "$T/blob" \
  --sentinel-fuse NODE_SEA_FUSE_fce680ab2cc467b6e072b8b5df1996b2 --overwrite
ls -la windows/aloa-console-licences.exe
