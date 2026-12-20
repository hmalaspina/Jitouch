#!/bin/bash
# Compile the app sources without launching the menu bar agent or its event tap.
set -euo pipefail
cd "$(dirname "$0")/../Jitouch"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
domain="com.jitouch.tests.$(uuidgen)"
flags=(-O0 -fobjc-arc -DJITOUCH_TESTS=1)
swift_flags=(-Onone)
if [[ ${1:-} == --sanitize ]]; then
  swift_flags+=(-g -sanitize=address)
  flags+=(-g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer)
fi
swiftc -swift-version 6 -parse-as-library -whole-module-optimization "${swift_flags[@]}" \
  -pch-output-dir "$work" -import-objc-header JitouchBridge.h -module-name Jitouch -emit-objc-header-path "$work/Jitouch-Swift.h" \
  -emit-object ./*.swift -o "$work/Jitouch.o"
clang "${flags[@]}" -I. -I"$work" -fmodules -include Jitouch_Prefix.pch \
  -DJITOUCH_PREFERENCES_DOMAIN="\"$domain\"" \
  "$work/Jitouch.o" -L"$(dirname "$(xcrun -f swiftc)")/../lib/swift/macosx" \
  -L"$(xcrun --show-sdk-path)/usr/lib/swift" \
  ../Tests/Regression.m Settings.m GestureCatalog.m PrefsWindowController.m \
  GestureCommands.m TrackpadGestures.m MouseGestures.m StrokeInput.m \
  CursorView.m CursorWindow.m \
  KeyUtility.m \
  -F"$(xcrun --show-sdk-path)/System/Library/PrivateFrameworks" \
  -framework Carbon -framework Cocoa -framework SwiftUI -framework IOKit \
  -framework ServiceManagement -framework MultitouchSupport -o "$work/regression"
xcrun ibtool --compile "$work/MainMenu.nib" Base.lproj/MainMenu.xib
"$work/regression" "$work/MainMenu.nib"
