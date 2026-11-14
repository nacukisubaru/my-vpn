#!/bin/bash
set -e
cd "$(dirname "$0")"
APP="MyVPN.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 -framework AppKit MyVPN.swift -o "$APP/Contents/MacOS/MyVPN"
codesign --force --deep --sign - "$APP" 2>/dev/null || true
echo "built: $PWD/$APP"
