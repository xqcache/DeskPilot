#!/bin/bash
set -euo pipefail
out="$1"
stage="$(mktemp -d "$out/.mic-pkg.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/root" "$stage/remove"
ditto --norsrc --noextattr "$out/DeskPilotMic.driver" "$stage/root/DeskPilotMic.driver"
codesign --verify --strict --all-architectures "$stage/root/DeskPilotMic.driver"
lipo "$stage/root/DeskPilotMic.driver/Contents/MacOS/DeskPilotMic" -verify_arch x86_64
lipo "$stage/root/DeskPilotMic.driver/Contents/MacOS/DeskPilotMic" -verify_arch arm64
pkgbuild --analyze --root "$stage/root" "$stage/bundles.plist"
if /usr/libexec/PlistBuddy -c "Print :0" "$stage/bundles.plist" >/dev/null 2>&1; then
  plutil -replace 0.BundleIsRelocatable -bool NO "$stage/bundles.plist"
fi
pkgbuild --root "$stage/root" --component-plist "$stage/bundles.plist" --ownership recommended \
  --identifier local.xqliang.DeskPilot.Mic.pkg --version 1.0.0 \
  --install-location /Library/Audio/Plug-Ins/HAL "$stage/DeskPilotMic.pkg"
cp "$(dirname "$0")/postinstall" "$stage/remove/postinstall"
chmod 755 "$stage/remove/postinstall"
pkgbuild --nopayload --scripts "$stage/remove" --identifier local.xqliang.DeskPilot.Mic.remove \
  --version 1.0.0 "$stage/Uninstall-DeskPilotMic.pkg"
mv "$stage/"*.pkg "$out/"
