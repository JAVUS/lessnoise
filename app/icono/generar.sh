#!/bin/sh
# Vuelve a crear app/AppIcon.icns a partir de dibujar.swift.
# Solo hace falta si se cambia el dibujo: el .icns ya viene hecho.
set -e
cd "$(dirname "$0")"
T=$(mktemp -d)
swiftc -O dibujar.swift -o "$T/dibujar"
mkdir "$T/AppIcon.iconset"
"$T/dibujar" "$T/AppIcon.iconset"
iconutil -c icns "$T/AppIcon.iconset" -o ../AppIcon.icns
rm -rf "$T"
echo "Listo: $(cd .. && pwd)/AppIcon.icns"
