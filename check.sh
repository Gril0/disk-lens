#!/usr/bin/env bash
# Roda as verificações pelo caminho dos botões, da conversa e das conexões. Termina com erro se alguma falhar.
#   ./check.sh            compila e roda todas
#   ./check.sh fluxo      só uma: fluxo, conversa ou ponte
# Tudo em pastas de mentira: nunca toca nos arquivos, nas Chaves nem no app instalado.
set -uo pipefail
cd "$(dirname "$0")"
swift build || exit 1
failed=0
for name in ${1:-fluxo conversa ponte}; do
  # o limite evita ficar preso; o perl já vem no macOS
  output="$(perl -e 'alarm 240; exec @ARGV' .build/debug/DiskLens "--teste-$name" 2>&1)"; status=$?
  passed="$(grep -c '^ok' <<<"$output")"
  if [ "$status" -ne 0 ] || [ "$passed" -eq 0 ] || grep -q '^FALHOU' <<<"$output"; then
    failed=1; echo "✘ $name: $passed passaram, saída $status"; grep -v '^ok' <<<"$output" | tail -20
  else echo "✔ $name: $passed verificações"; fi
done
exit "$failed"
