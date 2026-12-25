#!/usr/bin/env bash
# Confere a atualização: troca apps assinados de verdade, em uma pasta temporária, e tenta enganar com versões falsas.
# Rode antes: ./build.sh --no-open e swift build. Nunca abre os apps nem toca no instalado.
set -u
cd "$(dirname "$0")"; ROOT="$PWD"
APP="$ROOT/build/Disk Lens.app"
W="$(mktemp -d)"; W="$(cd "$W" && pwd -P)"
trap 'rm -rf "$W"' EXIT
sign() { codesign --force --sign "$1" --identifier com.gril0.disk-lens.mcp "$2/Contents/MacOS/disk-lens-mcp" 2>/dev/null; codesign --force --sign "$1" "$2" 2>/dev/null; }
make() { # pasta versão assinatura
  mkdir -p "$W/$1"; ditto "$APP" "$W/$1/Disk Lens.app"
  plutil -replace DiskLensVersion -string "$2" "$W/$1/Disk Lens.app/Contents/Info.plist"; sign "$3" "$W/$1/Disk Lens.app"
}
image() { hdiutil create -quiet -volname "Disk Lens" -srcfolder "$W/$1" -format UDZO -fs HFS+ "$W/$1.dmg"; }
version() { defaults read "$W/instalado/Disk Lens.app/Contents/Info" DiskLensVersion; }
update() { "$ROOT/.build/debug/DiskLens" --teste-atualizacao "$W/instalado/Disk Lens.app" "$W/$1.dmg" "$2"; }
failed=0
expect() { # nome, resultado esperado, versão esperada, saída
  if [[ "$4" == "$2"* ]] && [ "$(version)" = "$3" ] && codesign --verify --deep --strict "$W/instalado/Disk Lens.app" 2>/dev/null; then echo "ok $1"; else echo "FALHOU $1: $4, ficou $(version)"; failed=1; fi
}

make instalado 0.2.1-beta "Disk Lens Local"
make nova 0.2.2-beta "Disk Lens Local"; image nova
make falsa 0.2.9-beta -; image falsa
make mexida 0.2.9-beta "Disk Lens Local"; echo "x" >> "$W/mexida/Disk Lens.app/Contents/Resources/Disk Lens.mcpb"; image mexida
make velha 0.2.0-beta "Disk Lens Local"; image velha
echo "nada" > "$W/quebrada.dmg"

expect "assinatura de outra pessoa é recusada" recusado 0.2.1-beta "$(update falsa 0.2.9-beta)"
expect "arquivo mexido depois de assinado é recusado" recusado 0.2.1-beta "$(update mexida 0.2.9-beta)"
expect "versão mais velha é recusada" recusado 0.2.1-beta "$(update velha 0.2.0-beta)"
expect "versão diferente da anunciada é recusada" recusado 0.2.1-beta "$(update nova 0.2.3-beta)"
expect "arquivo quebrado é recusado" recusado 0.2.1-beta "$(update quebrada 0.2.9-beta)"
expect "versão certa é instalada" trocado 0.2.2-beta "$(update nova 0.2.2-beta)"
[ -z "$(ls -A "$W/instalado" | grep -v '^Disk Lens.app$')" ] && echo "ok nenhuma sobra na pasta" || { echo "FALHOU sobrou algo na pasta"; failed=1; }
[ -z "$(mount | grep disk-lens-)" ] && echo "ok nenhuma imagem montada" || { echo "FALHOU imagem montada"; failed=1; }
exit "$failed"
