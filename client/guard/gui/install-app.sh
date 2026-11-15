#!/bin/bash
# Собрать MyVPN.app и положить в /Applications (или ~/Applications без прав).
set -e
cd "$(dirname "$0")"
./build.sh
APP="MyVPN.app"
DEST="/Applications/$APP"

if [ -w /Applications ] && rm -rf "$DEST" 2>/dev/null && cp -R "$APP" "$DEST" 2>/dev/null; then
  :
else
  DEST="$HOME/Applications/$APP"
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
fi

xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
codesign --force --deep --sign - "$DEST" 2>/dev/null || true
echo "установлено: $DEST"
echo "Запуск: Finder → Applications → MyVPN (или Spotlight: MyVPN)"
