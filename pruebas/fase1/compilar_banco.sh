#!/bin/sh
cd "$(dirname "$0")" && S=../../app/Sources && swiftc -swift-version 5 -O $S/Dispositivos.swift $S/Remuestreador.swift $S/Cadena.swift banco/main.swift -o banco/banco
