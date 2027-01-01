#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
config="${1:-release}"
case "$config" in
  debug) flags=(-Onone -g) ;;
  release) flags=(-O) ;;
  *) echo "Usage: ./build.sh [debug|release]" >&2; exit 2 ;;
esac
build_root="${DESKPILOT_BUILD_ROOT:-$PWD/build}"
build="$build_root/$config"
output="${APP_OUTPUT:-$build/DeskPilot.app}"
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
mkdir -p "$build" "$(dirname "$output")"
stage="$(mktemp -d "$build/.package.XXXXXXXX")"
cleanup() {
  if [[ -d "$stage/previous" && ! -e "$output" ]]; then
    mv "$stage/previous" "$output" || return
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
app="$stage/DeskPilot.app"
host="$app/Contents/Library/LoginItems/DeskPilotFinder.app"
ext="$host/Contents/PlugIns/DeskFinder.appex"
xpc="$ext/Contents/XPCServices/Launcher.xpc"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$host/Contents/MacOS" "$host/Contents/Resources" "$ext/Contents/MacOS" "$xpc/Contents/MacOS"
swift_args=(--configuration "$config" --scratch-path "$build/swiftpm")
archs=("$(uname -m)")
if [[ "$config" == release ]]; then
  archs=(arm64 x86_64)
  swift_args=(--configuration release --scratch-path "$build/universal" --arch arm64 --arch x86_64)
fi
swift build "${swift_args[@]}" --product DeskPilot
bin="$(swift build "${swift_args[@]}" --show-bin-path)"
cp "$bin/DeskPilot" "$app/Contents/MacOS/"
# Keep the exact shader across Xcode updates that remove the optional Metal
# toolchain. Never reuse a library after the source or deployment target changes.
shader="$app/Contents/Resources/Dashboard.metallib"
source_hash="$(shasum -a 256 Resources/Dashboard.metal | awk '{print $1}')"
cache="$build_root/metal/macos-$MACOSX_DEPLOYMENT_TARGET/$source_hash"
if xcrun -sdk macosx metal --version >/dev/null 2>&1; then
  xcrun -sdk macosx metal -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -c Resources/Dashboard.metal -o "$stage/Dashboard.air"
  xcrun -sdk macosx metallib "$stage/Dashboard.air" -o "$shader"
  mkdir -p "$cache"
  cp "$shader" "$cache/Dashboard.metallib"
  (cd "$cache" && shasum -a 256 Dashboard.metallib > Dashboard.sha256)
elif [[ -s "$cache/Dashboard.metallib" && -s "$cache/Dashboard.sha256" ]] &&
     (cd "$cache" && shasum -a 256 Dashboard.metallib | cmp -s - Dashboard.sha256); then
  echo "Using verified cached Dashboard.metallib for $source_hash"
  cp "$cache/Dashboard.metallib" "$shader"
elif [[ "$config" == release ]]; then
  echo "缺少匹配的神奇效果着色器，已停止 Release 构建。请运行 xcodebuild -downloadComponent MetalToolchain 后重新构建。" >&2
  exit 1
else
  echo "Metal compiler unavailable, using native dashboard transitions for debug" >&2
fi
cp Resources/Info.plist "$app/Contents/"
cp Resources/FinderHost.plist "$host/Contents/Info.plist"
cp Resources/DeskFinder.plist "$ext/Contents/Info.plist"
cp Resources/Launcher.plist "$xpc/Contents/Info.plist"
for lang in en zh-Hans; do
  for bundle in "$app" "$host" "$ext" "$xpc"; do
    mkdir -p "$bundle/Contents/Resources/$lang.lproj"
    case "$bundle" in
      "$app") table=Info ;;
      "$host"|"$ext") table=DeskFinder ;;
      "$xpc") table=Launcher ;;
    esac
    cp "Resources/$lang.lproj/$table.strings" "$bundle/Contents/Resources/$lang.lproj/InfoPlist.strings"
    if [[ "$lang" == en ]]; then
      cp Resources/en.lproj/Localizable.strings "$bundle/Contents/Resources/en.lproj/"
    fi
  done
  for file in "Resources/$lang.lproj/"*.strings; do plutil -lint "$file"; done
done
cp -R Resources/Artwork "$app/Contents/Resources/"
cp -R Resources/Notices "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/Notices/DeskPilot.txt"
# Keep swiftc-generated debug symbols outside the signed plug-in bundles.
for arch in "${archs[@]}"; do
  mkdir "$stage/$arch"
  swiftc -target "$arch-apple-macosx14.0" "${flags[@]}" Finder/Host.swift -o "$stage/$arch/DeskPilotFinder"
  swiftc -target "$arch-apple-macosx14.0" "${flags[@]}" -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain \
    Finder/{Bridge,Extension}.swift Sources/DeskPilot/{MenuIcon,SceneKind,Shared/Localization}.swift -o "$stage/$arch/DeskFinder"
  swiftc -target "$arch-apple-macosx14.0" "${flags[@]}" -parse-as-library Finder/{Bridge,Service}.swift \
    Sources/DeskPilot/{Rule,Runner,Menus,MenuIcon,SceneKind,FinderReveal,Shared/Issue,Shared/Localization,Shared/PrivateFiles,Shared/ProcessIO}.swift -o "$stage/$arch/Launcher"
done
for part in DeskPilotFinder DeskFinder Launcher; do
  lipo -create "$stage"/*/"$part" -output "$stage/$part"
done
mv "$stage/DeskPilotFinder" "$host/Contents/MacOS/"
mv "$stage/DeskFinder" "$ext/Contents/MacOS/"
mv "$stage/Launcher" "$xpc/Contents/MacOS/"
if [[ "$config" == debug ]]; then
  mkdir -p "$build/symbols"
  for symbols in "$stage"/*/*.dSYM; do
    if [[ -d "$symbols" ]]; then ditto "$symbols" "$build/symbols/$(basename "$symbols")"; fi
  done
fi
mkdir "$stage/DeskPilot.iconset"
swiftc -parse-as-library Resources/Icon.swift Sources/DeskPilot/DeskMark.swift -o "$stage/icon"
"$stage/icon" "$stage/DeskPilot.iconset"
iconutil -c icns "$stage/DeskPilot.iconset" -o "$app/Contents/Resources/DeskPilot.icns"
mkdir "$stage/Disk.iconset"
swiftc -parse-as-library Resources/FinderDiskIcon.swift -o "$stage/disk-icon"
"$stage/disk-icon" "$stage/Disk.iconset"
iconutil -c icns "$stage/Disk.iconset" -o "$host/Contents/Resources/Disk.icns"
sign() {
  /usr/bin/codesign --force --options runtime --timestamp=none --sign "$identity" "$@"
}
sign "$xpc"
sign --entitlements Resources/Sandbox.entitlements "$ext"
sign "$host"
sign --entitlements Resources/DeskPilot.entitlements "$app"
/usr/bin/codesign --verify --deep --strict "$app"

if [[ "$identity" != "-" ]]; then
  for part in "$app" "$host" "$ext" "$xpc"; do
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
fi
mv "$app" "$output"
echo "Built $output"
