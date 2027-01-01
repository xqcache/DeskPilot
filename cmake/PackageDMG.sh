#!/bin/bash
set -euo pipefail

# Copy only the signed application and the two optional driver packages.
root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/install/release/DeskPilot.app"
out="$root/build/release"
layout="$root/cmake/DMGLayout.dat"
info="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
build="$(plutil -extract CFBundleVersion raw "$info")"
archs="$(lipo -archs "$app/Contents/MacOS/DeskPilot")"
case "$archs" in
  arm64|x86_64) arch="$archs" ;;
  "x86_64 arm64"|"arm64 x86_64") arch=universal ;;
  *) echo "Unsupported architectures: $archs" >&2; exit 1 ;;
esac
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ && "$build" =~ ^[0-9]+$ ]] || {
  echo "Invalid DeskPilot version or build number" >&2
  exit 1
}
file="DeskPilot-$version-$build-macOS-$arch.dmg"
work="$(mktemp -d "$out/.dmg.XXXXXXXX")"
payload="$work/payload"
mountpoint="$work/mounted"
cleanup() {
  if [[ -d "$mountpoint" ]] && ! rmdir "$mountpoint" 2>/dev/null; then
    hdiutil detach -quiet "$mountpoint" || {
      echo "Unable to detach $mountpoint. Temporary files retained in $work" >&2
      return
    }
  fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

verify_app() {
  local bundle="$1" host ext part plist bin
  host="$bundle/Contents/Library/LoginItems/DeskPilotFinder.app"
  ext="$bundle/Contents/Library/LoginItems/DeskPilotFinder.app/Contents/PlugIns/DeskFinder.appex"
  codesign --verify --deep --strict --all-architectures "$bundle"
  for part in "$bundle" "$host" "$ext" "$ext/Contents/XPCServices/Launcher.xpc"; do
    plist="$part/Contents/Info.plist"
    bin="$(plutil -extract CFBundleExecutable raw "$plist")"
    if [[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" != "$version" ||
          "$(plutil -extract CFBundleVersion raw "$plist")" != "$build" ||
          "$(lipo -archs "$part/Contents/MacOS/$bin")" != "$archs" ]]; then
      echo "Version or architecture mismatch: $part" >&2
      exit 1
    fi
  done
}

verify_app "$app"
mkdir "$payload" "$mountpoint"
ditto "$app" "$payload/DeskPilot.app"
mkdir "$payload/Optional"
cp "$out/DeskPilotMic.pkg" "$out/Uninstall-DeskPilotMic.pkg" "$payload/Optional/"
ln -s /Applications "$payload/Applications"
cp "$layout" "$payload/.DS_Store"
cp "$app/Contents/Resources/DeskPilot.icns" "$payload/.VolumeIcon.icns"
xcrun SetFile -a C "$payload"
echo "Creating $file"
hdiutil create -quiet -volname "DeskPilot $version ($build)" -fs HFS+ -format UDZO \
  -imagekey zlib-level=9 -srcfolder "$payload" "$work/$file"
hdiutil verify -quiet "$work/$file"
if [[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 27 ]]; then
  diskutil image attach --readOnly --mountOptions nobrowse --mountPoint "$mountpoint" "$work/$file"
else
  hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mountpoint" "$work/$file"
fi
[[ "$(readlink "$mountpoint/Applications")" == /Applications ]]
for pkg in DeskPilotMic.pkg Uninstall-DeskPilotMic.pkg; do cmp "$out/$pkg" "$mountpoint/Optional/$pkg"; done
cmp "$layout" "$mountpoint/.DS_Store"
cmp "$payload/.VolumeIcon.icns" "$mountpoint/.VolumeIcon.icns"
diff -qr "$app" "$mountpoint/DeskPilot.app"
verify_app "$mountpoint/DeskPilot.app"
hdiutil detach -quiet "$mountpoint"

# Both files are ready before the last good image can be replaced.
cd "$work"
shasum -a 256 "$file" > "$file.sha256"
shasum -a 256 -c "$file.sha256"
for name in "$file" "$file.sha256"; do
  if [[ -L "$out/$name" || ( -e "$out/$name" && ! -f "$out/$name" ) ]]; then
    echo "Refusing to replace $out/$name" >&2
    exit 1
  fi
done
if [[ -f "$out/$file" ]]; then ln "$out/$file" previous; fi
# Keep a cancellation from separating the image and its matching checksum.
trap '' INT TERM
mv -f "$file" "$out/$file"
if ! mv -f "$file.sha256" "$out/$file.sha256"; then
  if [[ -f previous ]]; then mv -f previous "$out/$file"; else rm -f "$out/$file"; fi
  exit 1
fi
cd "$out"
echo "Created $out/$file"
cat "$file.sha256"
