#!/bin/sh
# Abre a ponte que vem dentro do Disk Lens.app. O plugin e a extensão não trazem programa próprio.
found=$(/usr/bin/mdfind "kMDItemCFBundleIdentifier == 'com.gril0.disk-lens'" 2>/dev/null | /usr/bin/head -n 1)
for app in "$HOME/Applications/Disk Lens.app" "/Applications/Disk Lens.app" "$found"; do
  bridge="$app/Contents/MacOS/disk-lens-mcp"
  [ -x "$bridge" ] && exec "$bridge"
done
echo "Não encontrei o Disk Lens neste Mac. Instale em https://github.com/Gril0/disk-lens" >&2
exit 1
