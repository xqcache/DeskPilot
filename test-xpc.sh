#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
config="${1:-release}"
case "$config" in
  debug|release) ;;
  *) echo "Usage: ./test-xpc.sh [debug|release]" >&2; exit 2 ;;
esac
build="${DESKPILOT_BUILD_ROOT:-$PWD/build}/$config"
app="${APP_OUTPUT:-$build/DeskPilot.app}"
[[ -d "$app" ]] || { echo "Build DeskPilot ($config) before running the XPC test." >&2; exit 1; }
mkdir -p "$build"
stage="$(mktemp -d "$build/.probe.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
dest="$stage/Probe.appex"
mkdir -p "$dest/Contents/MacOS" "$dest/Contents/XPCServices"
cp -R "$app/Contents/Library/LoginItems/DeskPilotFinder.app/Contents/PlugIns/DeskFinder.appex/Contents/XPCServices/Launcher.xpc" "$dest/Contents/XPCServices/"
sed -e 's/local.xqliang.DeskPilot/local.xqliang.DeskProbe/g' -e 's/DeskPilot/DeskProbe/g' Resources/Info.plist > "$dest/Contents/Info.plist"
swiftc -parse-as-library Finder/{Bridge,Probe}.swift Sources/DeskPilot/MenuIcon.swift -o "$dest/Contents/MacOS/DeskProbe"
codesign --force --sign - --timestamp=none --options runtime --entitlements Resources/Sandbox.entitlements "$dest"
"$dest/Contents/MacOS/DeskProbe"
