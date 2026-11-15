#!/bin/bash
set -e
cd "$(dirname "$0")"
APP="MyVPN.app"
ROOT="$(cd ../../.. && pwd)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
# Чтобы приложение из /Applications знало, где лежит репозиторий с engine.py,
# vpn-smart.sh и .tools. При переносе репозитория пересобери/переустанови.
printf '%s\n' "$ROOT" > "$APP/Contents/Resources/repo-path.txt"
swiftc -O -swift-version 5 -framework AppKit MyVPN.swift -o "$APP/Contents/MacOS/MyVPN"
codesign --force --deep --sign - "$APP" 2>/dev/null || true
echo "built: $PWD/$APP"
