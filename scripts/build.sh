#!/bin/sh
# Build Wakeful.app from the Swift source. Needs only Apple's Command Line Tools
# (install with: xcode-select --install).
#
#   scripts/build.sh            # builds build/Wakeful.app
#   scripts/build.sh install    # also copies it to /Applications and opens it

set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Wakeful.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  "$ROOT"/app/Sources/*.swift -o "$APP/Contents/MacOS/Wakeful"
cp "$ROOT/app/Info.plist" "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"   # ad-hoc signature, enough to run on your own Mac
echo "Built $APP"

if [ "$1" = "install" ]; then
  # Stop the running copy (if any) so the new one can take over.
  launchctl bootout "gui/$(id -u)/com.wakeful.app" 2>/dev/null || \
    osascript -e 'quit app id "com.wakeful.app"' 2>/dev/null || true
  sleep 1
  rm -rf /Applications/Wakeful.app
  cp -R "$APP" /Applications/
  if [ -f "$HOME/Library/LaunchAgents/com.wakeful.app.plist" ]; then
    launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.wakeful.app.plist"
  else
    open /Applications/Wakeful.app
  fi
  echo "Installed to /Applications. Look for the sun or moon in your menu bar."
fi
