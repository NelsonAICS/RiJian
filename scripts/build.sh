#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
args=(-project RiJian.xcodeproj -scheme RiJian -derivedDataPath "$PWD/.build/DerivedData" -destination "platform=macOS,arch=$(uname -m)" -quiet)
case "${1:-release}" in
  test)
    xcodebuild "${args[@]}" -configuration Debug build-for-testing
    xcrun xctest "$PWD/.build/DerivedData/Build/Products/Debug/RiJianTests.xctest"
    ;;
  debug) xcodebuild "${args[@]}" -configuration Debug build ;;
  release)
    xcodebuild "${args[@]}" -configuration Release build
    mkdir -p dist
    ditto ".build/DerivedData/Build/Products/Release/日笺.app" "dist/日笺.app"
    codesign --verify --strict --verbose=2 "dist/日笺.app"
    ;;
  *) echo "Usage: $0 [debug|test|release]"; exit 1 ;;
esac
