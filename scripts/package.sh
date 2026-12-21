#!/bin/bash
# Build an isolated Release copy. Only --notarize sends a ZIP to Apple.
set -euo pipefail
cd "$(dirname "$0")/.."

mode=${1:---local}
case "$mode" in
  --local) ;;
  --distribution|--notarize)
    : "${DEVELOPER_ID_APPLICATION:?Set DEVELOPER_ID_APPLICATION to the full Developer ID Application certificate name}"
    if [[ "$DEVELOPER_ID_APPLICATION" != "Developer ID Application: "* ]] ||
       ! security find-identity -v -p codesigning | grep -Fq "\"$DEVELOPER_ID_APPLICATION\""; then
      echo "No matching Developer ID Application signing identity in the keychain." >&2
      exit 1
    fi
    if [[ "$mode" == --notarize ]]; then
      : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a saved notarytool keychain profile}"
    fi
    ;;
  *) echo "Usage: $0 [--local|--distribution|--notarize]" >&2; exit 2 ;;
esac

out="$PWD/build/packages"
mkdir -p "$out"
work=$(mktemp -d "$out/.package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
xcodebuild -quiet -project jitouch/Jitouch/Jitouch.xcodeproj -scheme Jitouch \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$work/derived" build
app="$work/derived/Build/Products/Release/Jitouch.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")

suffix=local
if [[ "$mode" != --local ]]; then
  codesign --force --timestamp --options runtime --sign "$DEVELOPER_ID_APPLICATION" \
    --entitlements scripts/Distribution.entitlements "$app"
  codesign --display --verbose=4 "$app" 2>&1 | grep '^Authority=Developer ID Application:'
  suffix=developer-id
fi
codesign --verify --strict --deep "$app"
if [[ "$mode" == --notarize ]]; then
  ditto -c -k --keepParent "$app" "$work/submission.zip"
  xcrun notarytool submit "$work/submission.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose "$app"
  suffix=notarized
fi

archive="Jitouch-$version-$suffix.zip"
ditto -c -k --keepParent "$app" "$work/$archive"
ditto -x -k "$work/$archive" "$work/verify"
codesign --verify --strict --deep "$work/verify/Jitouch.app"
mv "$work/$archive" "$out/$archive"
(cd "$out" && shasum -a 256 "$archive" > "$archive.sha256" && shasum -c "$archive.sha256")
echo "$out/$archive"
