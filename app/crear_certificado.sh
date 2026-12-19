#!/bin/sh
# Opcional, una sola vez: crea un certificado local para firmar LessNoise.
# Con él, macOS deja de pedir el permiso de micrófono cada vez que recompilas.
# El certificado queda en tu llavero de inicio de sesión y solo sirve en esta Mac.
set -e
N="LessNoise Local"
if security find-certificate -c "$N" >/dev/null 2>&1; then echo "El certificado \"$N\" ya existe."; exit 0; fi
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
P=$(uuidgen)
cat > "$D/c.cnf" <<CNF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$N
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$D/c.cnf" -keyout "$D/k.pem" -out "$D/c.pem" 2>/dev/null
openssl pkcs12 -export -inkey "$D/k.pem" -in "$D/c.pem" -name "$N" -out "$D/c.p12" -passout "pass:$P"
security import "$D/c.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$P" -T /usr/bin/codesign >/dev/null
echo "Certificado \"$N\" creado. Ahora ejecuta ./compilar.sh"
