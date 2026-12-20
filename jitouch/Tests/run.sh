#!/bin/bash
# Compile the app sources without launching the menu bar agent or its event tap.
set -euo pipefail
cd "$(dirname "$0")/../Jitouch"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
domain="com.jitouch.tests.$(uuidgen)"
flags=(-O0)
swift_flags=(-Onone)
if [[ ${1:-} == --sanitize ]]; then
  swift_flags+=(-g -sanitize=address)
  flags+=(-g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer)
fi
swiftc -swift-version 6 -parse-as-library -whole-module-optimization "${swift_flags[@]}" \
  -import-objc-header GestureDevice.h -module-name Jitouch -emit-objc-header-path "$work/Jitouch-Swift.h" \
  -emit-object ./*.swift -o "$work/Jitouch.o"
clang "${flags[@]}" -I. -I"$work" -fmodules -include Jitouch_Prefix.pch -Wno-deprecated-declarations -Wno-deprecated-implementations \
  -DJITOUCH_PREFERENCES_DOMAIN="\"$domain\"" \
  "$work/Jitouch.o" -L"$(dirname "$(xcrun -f swiftc)")/../lib/swift/macosx" \
  -L"$(xcrun --show-sdk-path)/usr/lib/swift" \
  ../Tests/Regression.m Settings.m GestureCatalog.m PrefsWindowController.m GesturePreviewView.m \
  CursorView.m CursorWindow.m GestureView.m GestureWindow.m \
  KeyUtility.m SizeHistory.m JitouchAppDelegate.m \
  -F"$(xcrun --show-sdk-path)/System/Library/PrivateFrameworks" \
  -framework Carbon -framework Cocoa -framework IOKit \
  -framework ServiceManagement -framework MultitouchSupport -o "$work/regression"
"$work/regression"
