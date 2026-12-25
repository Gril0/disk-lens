#!/usr/bin/env bash
# Gera a extensão para a aba Chat do app do Claude: extension/build.sh ARQUIVO.mcpb
# É um zip com o manifesto, o ícone e o mesmo script do plugin, que abre a ponte dentro do Disk Lens.app.
set -euo pipefail
OUT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/server"
sed "s/\"version\": \"[^\"]*\"/\"version\": \"$(cat VERSION)\"/" extension/manifest.json > "$WORK/manifest.json"
cp plugin/scripts/ponte.sh "$WORK/server/ponte.sh"
sips -s format png -Z 512 Resources/AppIcon.icns --out "$WORK/icon.png" >/dev/null
rm -f "$OUT"
(cd "$WORK" && zip -qrX "$OUT" manifest.json icon.png server)
