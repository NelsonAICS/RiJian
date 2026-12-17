#!/bin/bash
# Build the installer from the Release product, never a running copy in dist/.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
kind="${1:-all}"
case "$kind" in
  all|dmg|pkg) ;;
  *) echo "Usage: $0 [all|pkg|dmg]" >&2; exit 2 ;;
esac

assets="$PWD/scripts/installer"
out="$PWD/dist"
build="$PWD/.build/Packaging"
mkdir -p "$out" "$build"
if [[ "$kind" != pkg ]]; then
  dmgbuild="$PWD/.build/dmg-tools/bin/dmgbuild"
  if [[ ! -x "$dmgbuild" ]]; then dmgbuild="$(command -v dmgbuild || true)"; fi
  if [[ ! -x "$dmgbuild" ]]; then
    echo "请按 README 安装 dmgbuild，或运行 ./scripts/package.sh pkg 只生成安装器。" >&2
    exit 1
  fi
fi

xcodebuild -quiet -project RiJian.xcodeproj -scheme RiJian -configuration Release \
  -derivedDataPath "$build/DerivedData" -destination 'generic/platform=macOS' build
work="$(mktemp -d "$build/stage.XXXXXXXX")"
mounted=false
cleanup() {
  if $mounted; then
    hdiutil detach "$work/mount" -quiet || return
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
mkdir "$work/payload"
app="$work/payload/日笺.app"
ditto "$build/DerivedData/Build/Products/Release/日笺.app" "$app"
info="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
minimum="$(plutil -extract LSMinimumSystemVersion raw "$info")"
identifier="$(plutil -extract CFBundleIdentifier raw "$info")"
name="日笺-$version-macOS"
check_app() {
  codesign --verify --all-architectures --strict "$1"
  lipo "$1/Contents/MacOS/日笺" -verify_arch arm64 x86_64
  cmp "$app/Contents/MacOS/日笺" "$1/Contents/MacOS/日笺"
  for scene in 晨湖 晴湖 暮湖 月湖; do
    test -s "$1/Contents/Resources/$scene.png"
  done
  for template in 简明日报 每周回顾 项目进展; do
    test -f "$1/Contents/Resources/模板-$template.md"
  done
}
check_app "$app"

build_pkg() {
  # Never relocate an upgrade over a matching bundle in a build directory.
  pkgbuild --analyze --root "$work/payload" "$work/components.plist"
  plutil -replace 0.BundleIsRelocatable -bool NO "$work/components.plist"
  plutil -replace 0.BundleIsVersionChecked -bool YES "$work/components.plist"
  plutil -replace 0.BundleHasStrictIdentifier -bool YES "$work/components.plist"
  plutil -replace 0.BundleOverwriteAction -string upgrade "$work/components.plist"
  pkgbuild --root "$work/payload" --install-location /Applications \
    --component-plist "$work/components.plist" --identifier "$identifier.installer" \
    --version "$version" "$work/RiJian.pkg"
  cat > "$work/Distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>日笺 $version</title>
  <welcome file="Welcome.html" mime-type="text/html"/>
  <conclusion file="Conclusion.html" mime-type="text/html"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
  <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
  <volume-check><allowed-os-versions><os-version min="$minimum"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="app"/></choices-outline>
  <choice id="app" title="日笺" visible="false"><pkg-ref id="$identifier.installer"/></choice>
  <pkg-ref id="$identifier.installer" version="$version" onConclusion="none">RiJian.pkg</pkg-ref>
</installer-gui-script>
XML
  productbuild --distribution "$work/Distribution.xml" --resources "$assets/pkg" \
    --package-path "$work" "$work/$name.pkg"
  pkgutil --expand-full "$work/$name.pkg" "$work/unpacked"
  check_app "$work/unpacked/RiJian.pkg/Payload/日笺.app"
  grep -q 'install-location="/Applications"' "$work/unpacked/RiJian.pkg/PackageInfo"
}

build_dmg() {
  xcrun swift "$assets/Background.swift" "$app/Contents/Resources/晨湖.png" "$work"
  (cd "$work" && "$dmgbuild" -s "$assets/dmg.json" "日笺" "$name.dmg")
  hdiutil verify -quiet "$work/$name.dmg"
  mkdir "$work/mount"
  hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$work/mount" "$work/$name.dmg" -quiet
  mounted=true
  test "$(readlink "$work/mount/Applications")" = /Applications
  test -s "$work/mount/.DS_Store"
  check_app "$work/mount/日笺.app"
  hdiutil detach "$work/mount" -quiet
  mounted=false
}

if [[ "$kind" != dmg ]]; then build_pkg; fi
if [[ "$kind" != pkg ]]; then build_dmg; fi
for artifact in "$work/$name".{pkg,dmg}; do
  if [[ -f "$artifact" ]]; then
    mv -f "$artifact" "$out/"
    (cd "$out" && shasum -a 256 "$(basename "$artifact")" | tee "$(basename "$artifact").sha256")
  fi
done
