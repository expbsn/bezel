#!/usr/bin/env bash
# Builds build/Bezel-<version>.dmg: drag Bezel into Applications, no Terminal needed.
#
#   ./scripts/make-dmg.sh
#
# With a "Developer ID Application" certificate in the keychain the app and the DMG are signed
# with it (hardened runtime). If a notarytool profile exists, the DMG is also notarized and
# stapled, so it opens without any warning. Create the profile once with:
#
#   xcrun notarytool store-credentials bezel-notary --apple-id <apple id> --team-id <team id>
#
# Override with DEVELOPER_ID="Developer ID Application: …" and NOTARY_PROFILE=<name>.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Support/Info.plist)}"
PROFILE="${NOTARY_PROFILE:-bezel-notary}"
VERSION="$VERSION" ./scripts/build-app.sh --universal

APP="build/Bezel.app"
IDENTITY="${DEVELOPER_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1)}"

if [[ -n "$IDENTITY" ]]; then
  echo "Signing with $IDENTITY"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
else
  echo "No Developer ID certificate found: the app stays ad-hoc signed, and macOS will warn when it is opened from the DMG."
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Bezel.app"
ln -s /Applications "$STAGE/Applications"

DMG="build/Bezel-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Bezel" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

if [[ -n "$IDENTITY" ]]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  if xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
    echo "Notarizing (takes a few minutes)…"
    xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
    xcrun stapler staple "$DMG"
  else
    echo "Not notarized: no notarytool profile '$PROFILE' (see the top of this script)."
  fi
fi

echo "Built $DMG"
