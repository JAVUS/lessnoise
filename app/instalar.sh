#!/bin/sh
# Compila LessNoise, lo instala en /Applications y lo abre.
# Con --inicio deja activado "Abrir al iniciar sesión".
set -e
cd "$(dirname "$0")"
./compilar.sh
[ "$1" = "--inicio" ] && defaults write local.lessnoise inicioPendiente -bool true
pkill -x LessNoise 2>/dev/null || true
sleep 1
rm -rf /Applications/LessNoise.app
ditto LessNoise.app /Applications/LessNoise.app
rm -rf LessNoise.app
open /Applications/LessNoise.app
echo "Instalado en /Applications/LessNoise.app"
