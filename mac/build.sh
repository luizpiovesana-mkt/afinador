#!/bin/bash
# Monta Afinador.app (Apple Silicon). Precisa só das ferramentas de linha de comando da Apple.
set -e; cd "$(dirname "$0")/.."; A=build/Afinador.app/Contents; rm -rf build; mkdir -p $A/MacOS $A/Resources build/i.iconset
swiftc -O -target arm64-apple-macos12.0 mac/main.swift -o $A/MacOS/Afinador
cp mac/Info.plist $A/; cp index.html icon-180.png manifest.webmanifest $A/Resources/
for s in 16 32 128 256 512; do sips -z $s $s icon-512.png --out build/i.iconset/icon_${s}x${s}.png >/dev/null; done
iconutil -c icns build/i.iconset -o $A/Resources/Afinador.icns
codesign --force -s - build/Afinador.app; codesign --verify --strict build/Afinador.app
(cd build && ditto -c -k --keepParent Afinador.app Afinador-Mac.zip)
