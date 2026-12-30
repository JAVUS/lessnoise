#!/bin/sh
# Crea LessNoise.app junto a este archivo.
# Firma con el certificado "LessNoise Local" si existe (ver crear_certificado.sh). Si no, usa una firma local,
# y entonces macOS vuelve a pedir el permiso de micrófono en cada recompilación.
set -e
cd "$(dirname "$0")"
T=$(mktemp -d)
A="$T/LessNoise.app/Contents"
mkdir -p "$A/MacOS" "$A/Resources"
cp Info.plist "$A/Info.plist"
cp AppIcon.icns "$A/Resources/AppIcon.icns"
swiftc -swift-version 5 -O -parse-as-library -target arm64-apple-macosx15.0 Sources/*.swift -o "$A/MacOS/LessNoise"
ID="-"
security find-certificate -c "LessNoise Local" >/dev/null 2>&1 && ID="LessNoise Local"
codesign --force --sign "$ID" "$T/LessNoise.app"
# Se reemplaza al final: si algo falla antes, la app anterior queda intacta.
rm -rf LessNoise.app
mv "$T/LessNoise.app" LessNoise.app
rmdir "$T"
echo "Listo: $(pwd)/LessNoise.app (firma: $ID)"
