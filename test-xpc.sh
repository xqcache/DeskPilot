#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="$PWD/build/Probe.appex"
mkdir -p "$dest/Contents/MacOS" "$dest/Contents/XPCServices"
cp -R "${APP_OUTPUT:-build/DeskPilot.app}"/Contents/PlugIns/DeskFinder.appex/Contents/XPCServices/Launcher.xpc "$dest/Contents/XPCServices/"
sed -e 's/local.xqliang.DeskPilot/local.xqliang.DeskProbe/g' -e 's/DeskPilot/DeskProbe/g' Resources/Info.plist > "$dest/Contents/Info.plist"
swiftc -parse-as-library Finder/{Bridge,Probe}.swift Sources/DeskPilot/MenuIcon.swift -o "$dest/Contents/MacOS/DeskProbe"
codesign --force --sign - --timestamp=none --options runtime --entitlements Resources/Sandbox.entitlements "$dest"
"$dest/Contents/MacOS/DeskProbe"
