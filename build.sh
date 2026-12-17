#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
output="${APP_OUTPUT:-build/DeskPilot.app}"
if [[ -f .signing-identity ]]; then
  identity="$(cat .signing-identity)"
  if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]] || [[ "${SIGN_IDENTITY:-$identity}" != "$identity" ]]; then
    echo "本机签名已锁定，请检查 .signing-identity 和 SIGN_IDENTITY。" >&2
    exit 1
  fi
elif [[ "${SIGN_IDENTITY:-}" == "-" && "${GITHUB_ACTIONS:-}" == true ]]; then
  identity="-"
else
  echo "没有固定本机签名身份。请先执行 ./configure-signing.sh。" >&2
  exit 1
fi
if [[ "$identity" != "-" ]]; then
  cert=".local-signing/DeskPilot.cer"
  fingerprint="$(/usr/bin/shasum -a 1 "$cert" | awk '{print toupper($1)}')"
  available="$(/usr/bin/security find-identity -p codesigning |
    awk '/"DeskPilot Local Code Signing"/ {print $2}')"
  if [[ "$identity" != "$fingerprint" ]] || ! grep -Fxq "$identity" <<< "$available" ||
      ! /usr/bin/openssl x509 -inform DER -in "$cert" -checkend 0 -noout >/dev/null; then
    echo "专属签名身份与本地证书不符、证书已过期或钥匙串无法使用。原应用保持不变。" >&2
    exit 1
  fi
fi

# Sign a fresh bundle so previous files or failed signing cannot affect a running copy.
mkdir -p build/DeskPilot.iconset "$(dirname "$output")"
stage="$(mktemp -d build/.package.XXXXXXXX)"
app="$stage/DeskPilot.app"
ext="$app/Contents/PlugIns/DeskFinder.appex"
xpc="$ext/Contents/XPCServices/Launcher.xpc"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$ext/Contents/MacOS" "$xpc/Contents/MacOS"
swift build -c release
bin="$(swift build -c release --show-bin-path)"
cp "$bin/DeskPilot" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/DeskFinder.plist "$ext/Contents/Info.plist"
cp Resources/Launcher.plist "$xpc/Contents/Info.plist"
cp -R Resources/Artwork "$app/Contents/Resources/"
cp -R Resources/Notices "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/Notices/DeskPilot.txt"
swiftc -O -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain Finder/{Bridge,Extension}.swift Sources/DeskPilot/{MenuIcon,SceneKind}.swift -o "$ext/Contents/MacOS/DeskFinder"
swiftc -O -parse-as-library Finder/{Bridge,Service}.swift Sources/DeskPilot/{Rule,Runner,Menus,MenuIcon,SceneKind,FinderReveal}.swift -o "$xpc/Contents/MacOS/Launcher"
swiftc -parse-as-library Resources/Icon.swift -o build/icon
build/icon
iconutil -c icns build/DeskPilot.iconset -o "$app/Contents/Resources/DeskPilot.icns"
sign() {
  /usr/bin/codesign --force --options runtime --timestamp=none --sign "$identity" "$@"
}
sign "$xpc"
sign --entitlements Resources/Sandbox.entitlements "$ext"
sign --entitlements Resources/DeskPilot.entitlements "$app"
/usr/bin/codesign --verify --deep --strict "$app"

if [[ "$identity" != "-" ]]; then
  for part in "$app" "$ext" "$xpc"; do
    /usr/bin/codesign --verify --strict -R="certificate leaf = H\"$identity\"" "$part"
    dr="$(/usr/bin/codesign -d -r- "$part" 2>&1 | sed -n 's/^designated => //p')"
    if [[ "$dr" != *"certificate "* || "$dr" == *"cdhash "* || "$dr" != *"identifier "* ]]; then
      echo "未获得稳定的签名要求，已取消替换。" >&2
      exit 1
    fi
    previous="$output${part#"$app"}"
    if [[ -d "$previous" ]]; then
      old="$(/usr/bin/codesign -d -r- "$previous" 2>&1 | sed -n 's/^designated => //p')"
      if [[ "$old" != "cdhash "* && "$old" != "$dr" ]]; then
        echo "检测到原有签名身份或应用标识变化，已取消替换。" >&2
        exit 1
      fi
    fi
  done
fi
if [[ -e "$output" ]]; then
  [[ -d "$output" && ! -L "$output" && -f "$output/Contents/MacOS/DeskPilot" ]] || exit 1
  mv "$output" "$stage/previous"
  if ! mv "$app" "$output"; then
    mv "$stage/previous" "$output"
    exit 1
  fi
  echo "Previous build retained at $stage/previous"
else
  mv "$app" "$output"
  rmdir "$stage"
fi
echo "Built $output"
