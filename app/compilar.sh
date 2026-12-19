#!/bin/sh
# Crea LessNoise.app junto a este archivo. Al recompilar, macOS puede volver a pedir el permiso de micrófono.
set -e
cd "$(dirname "$0")"
A=LessNoise.app/Contents
mkdir -p "$A/MacOS"
cp Info.plist "$A/Info.plist"
swiftc -swift-version 5 -O -parse-as-library -target arm64-apple-macosx15.0 Sources/*.swift -o "$A/MacOS/LessNoise"
codesign --force --sign - LessNoise.app
echo "Listo: $(pwd)/LessNoise.app"
