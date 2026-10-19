#!/bin/zsh
# Compila, monta o ClaudeBar.app e instala em /Applications
set -e
cd "$(dirname "$0")"

swift build -c release

APP="build/ClaudeBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/ClaudeBar "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
codesign --force -s - "$APP"

pkill -x ClaudeBar 2>/dev/null && while pgrep -x ClaudeBar >/dev/null; do sleep 0.2; done || true
rm -rf /Applications/ClaudeBar.app
cp -R "$APP" /Applications/
open /Applications/ClaudeBar.app
echo "✳ ClaudeBar instalado em /Applications/ClaudeBar.app"
