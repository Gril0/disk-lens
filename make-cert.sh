#!/usr/bin/env bash
# Cria (uma vez só) o certificado local "Disk Lens Local" nas suas Chaves, só para assinar este app neste Mac.
# Com ele toda compilação tem a mesma identidade, e o macOS não esquece o Acesso Total ao Disco.
# Para desfazer: apague "Disk Lens Local" no Acesso às Chaves.
set -euo pipefail
NAME="Disk Lens Local"
# nos testes do GitHub, um chaveiro só da máquina; no seu Mac, as suas Chaves
KEYCHAIN="${CHAVEIRO:-$HOME/Library/Keychains/login.keychain-db}"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then echo "o certificado \"$NAME\" já existe"; exit 0; fi

# o .p12 do OpenSSL 3 (Homebrew) é recusado pelas Chaves: usa o do macOS
OPENSSL=/usr/bin/openssl
DIR="$(mktemp -d)"
trap 'rm -rf "$DIR"' EXIT
cat > "$DIR/c.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -keyout "$DIR/k.pem" -out "$DIR/c.pem" -days 3650 -config "$DIR/c.cnf" 2>/dev/null
PASS="$("$OPENSSL" rand -hex 16)" # só deste arquivo temporário
"$OPENSSL" pkcs12 -export -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -inkey "$DIR/k.pem" -in "$DIR/c.pem" -out "$DIR/m.p12" -passout "pass:$PASS" -name "$NAME" 2>/dev/null
security import "$DIR/m.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
if [ -n "${CHAVEIRO_SENHA:-}" ]; then # lá não há ninguém para clicar em Sempre Permitir
  security set-key-partition-list -S apple-tool:,apple: -s -k "$CHAVEIRO_SENHA" "$KEYCHAIN" >/dev/null
fi
echo "certificado \"$NAME\" criado. Na primeira assinatura, digite sua senha do Mac e clique em Sempre Permitir."
