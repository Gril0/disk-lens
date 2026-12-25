#!/bin/sh
# Abre a ponte que vem dentro do Disk Lens.app. O plugin não traz programa próprio.
for app in "$HOME/Applications/Disk Lens.app" "/Applications/Disk Lens.app"; do
  bridge="$app/Contents/MacOS/disk-lens-mcp"
  [ -x "$bridge" ] && exec "$bridge"
done
echo "Não encontrei o Disk Lens em Aplicativos. Instale em https://github.com/Gril0/disk-lens" >&2
exit 1
