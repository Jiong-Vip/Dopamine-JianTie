#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
    echo "需要 macOS、Xcode iPhoneOS SDK 和 ldid。" >&2
    exit 1
fi
command -v ldid >/dev/null || { echo "请先安装 ldid" >&2; exit 1; }
mkdir -p build dist
export TMPDIR="$PWD/build"
export CLANG_MODULE_CACHE_PATH="$PWD/build/ModuleCache"
bash scripts/check.sh
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
common=(-isysroot "$sdk" -miphoneos-version-min=16.0 -arch arm64 -Os -fobjc-arc -fblocks
        -fvisibility=hidden -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations
        -framework Foundation -framework UIKit -framework CoreGraphics)
xcrun --sdk iphoneos clang "${common[@]}" -arch arm64e -dynamiclib \
    -install_name /var/jb/Library/MobileSubstrate/DynamicLibraries/JianTie.dylib \
    Tweak/Tweak.m Tweak/JianTieLogger.m Tweak/JianTieStore.m Tweak/JianTiePanel.m \
    Tweak/JianTieGestureBridge.m -o build/JianTie.dylib
xcrun --sdk iphoneos clang "${common[@]}" -arch arm64e -dynamiclib \
    -install_name /var/jb/Library/ControlCenter/Bundles/JianTieCC.bundle/JianTieCC \
    "$sdk/System/Library/PrivateFrameworks/ControlCenterUIKit.framework/ControlCenterUIKit.tbd" \
    CC/JianTieCC.m -o build/JianTieCC
ldid -S build/JianTie.dylib
ldid -S build/JianTieCC
xcrun lipo build/JianTie.dylib -verify_arch arm64 arm64e
xcrun lipo build/JianTieCC -verify_arch arm64 arm64e
python3 -B scripts/package.py --tweak build/JianTie.dylib --cc build/JianTieCC --output dist
