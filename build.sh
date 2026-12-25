#!/usr/bin/env bash
# Compila, monta "build/Disk Lens.app", assina e abre.
#   ./build.sh            compila e abre da pasta do projeto
#   ./build.sh --install  compila, instala em ~/Applications e abre de lá (necessário para abrir junto com o Mac)
#   ./build.sh --no-open  só compila
#   ./build.sh --dmg      compila para Apple Silicon e Intel e gera o instalador para distribuir, em build/
set -euo pipefail
cd "$(dirname "$0")"

if [ "${1:-}" = "--dmg" ]; then
  # no instalador, cada programa leva os dois chips; uma pasta de trabalho para cada um, para não se misturarem
  swift build -c release --arch arm64 --scratch-path .build/arm & ARM=$!
  swift build -c release --arch x86_64 --scratch-path .build/intel & INTEL=$!
  wait "$ARM"; wait "$INTEL"
  mkdir -p build/universal
  for product in DiskLens disk-lens-mcp; do lipo -create ".build/arm/release/$product" ".build/intel/release/$product" -output "build/universal/$product"; done
  BIN="build/universal/DiskLens"
else
  # no dia a dia, só o chip deste Mac, que compila mais rápido
  swift build -c release --product DiskLens
  swift build -c release --product disk-lens-mcp
  BIN="$(swift build -c release --show-bin-path)/DiskLens"
fi
APP="build/Disk Lens.app"
VERSION="$(cat VERSION)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DiskLens"
cp "$(dirname "$BIN")/disk-lens-mcp" "$APP/Contents/MacOS/disk-lens-mcp" # ponte do plugin do Claude
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
./extension/build.sh "$APP/Contents/Resources/Disk Lens.mcpb" # para a aba Chat do app do Claude
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.gril0.disk-lens</string>
  <key>CFBundleName</key><string>Disk Lens</string>
  <key>CFBundleExecutable</key><string>DiskLens</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION%%-*}</string>
  <key>CFBundleVersion</key><string>$(git rev-list --count HEAD 2>/dev/null || echo 1)</string>
  <key>DiskLensVersion</key><string>$VERSION</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
if security find-certificate -c "Disk Lens Local" >/dev/null 2>&1; then
  codesign --force --sign "Disk Lens Local" --identifier com.gril0.disk-lens.mcp "$APP/Contents/MacOS/disk-lens-mcp"
  codesign --force --sign "Disk Lens Local" "$APP"
else
  codesign --force --sign - --identifier com.gril0.disk-lens.mcp "$APP/Contents/MacOS/disk-lens-mcp"
  codesign --force --sign - "$APP"
  echo "dica: rode ./make-cert.sh uma vez, para o macOS não esquecer o Acesso Total ao Disco a cada compilação"
fi
echo "pronto: $APP ($VERSION)"

if [ "${1:-}" = "--dmg" ]; then
  DMG="build/Disk-Lens-$VERSION.dmg"
  STAGE="$(mktemp -d)"
  trap 'rm -rf "$STAGE"' EXIT
  ditto "$APP" "$STAGE/Disk Lens.app" # a cópia comum pode estragar a assinatura
  ln -s /Applications "$STAGE/Aplicativos"
  cp docs/PRIMEIRA-ABERTURA.txt "$STAGE/Leia antes de abrir.txt"
  rm -f "$DMG"
  hdiutil create -quiet -volname "Disk Lens" -srcfolder "$STAGE" -format UDZO -fs HFS+ "$DMG"
  hdiutil verify -quiet "$DMG"
  (cd build && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
  exit 0
fi

if [ "${1:-}" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  pkill -x DiskLens 2>/dev/null || true
  rm -rf "$HOME/Applications/Disk Lens.app"
  cp -R "$APP" "$HOME/Applications/Disk Lens.app"
  APP="$HOME/Applications/Disk Lens.app"
  echo "instalado: $APP"
fi

if [ "${1:-}" != "--no-open" ]; then
  pkill -x DiskLens 2>/dev/null || true
  open "$APP"
fi
