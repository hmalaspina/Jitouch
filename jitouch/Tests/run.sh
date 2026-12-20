#!/bin/bash
# Compile the app sources without launching the menu bar agent or its event tap.
set -euo pipefail
cd "$(dirname "$0")/../Jitouch"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
domain="com.jitouch.tests.$(uuidgen)"
flags=(-O0)
if [[ ${1:-} == --sanitize ]]; then
  flags+=(-g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer)
fi
clang "${flags[@]}" -I. -include Jitouch_Prefix.pch -Wno-deprecated-declarations -Wno-deprecated-implementations \
  -DJITOUCH_PREFERENCES_DOMAIN="\"$domain\"" \
  ../Tests/Regression.m Settings.m GestureCatalog.m PrefsWindowController.m ../../prefpane/GesturePreviewView.m \
  CursorView.m CursorWindow.m GestureView.m GestureWindow.m \
  KeyUtility.m SizeHistory.m JitouchAppDelegate.m \
  -F"$(xcrun --show-sdk-path)/System/Library/PrivateFrameworks" \
  -framework Carbon -framework Cocoa -framework IOKit -framework ScriptingBridge \
  -framework ServiceManagement -framework MultitouchSupport -o "$work/regression"
"$work/regression"
