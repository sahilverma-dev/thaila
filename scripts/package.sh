#!/usr/bin/env bash
# Build a distributable Thaila release and package it as a DMG.
#
# Local / ad-hoc (no Apple Developer account needed):
#   scripts/package.sh
#   -> dist/Thaila-<version>.dmg  (ad-hoc signed; other Macs need right-click > Open)
#
# Developer ID + notarized (requires an Apple Developer account):
#   xcrun notarytool store-credentials "thaila-notary" \
#       --apple-id "you@example.com" --team-id "YOURTEAMID" --password "app-specific-password"
#   SIGN_IDENTITY="Developer ID Application: Your Name (YOURTEAMID)" \
#   DEVELOPMENT_TEAM="YOURTEAMID" NOTARY_PROFILE="thaila-notary" \
#   scripts/package.sh
#
# The notarized DMG passes Gatekeeper on any Mac and can be published on GitHub Releases.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="Thaila"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Thaila/Resources/Info.plist)"
IDENTITY="${SIGN_IDENTITY:--}"
TEAM="${DEVELOPMENT_TEAM:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
HARDENED="NO"
if [ "$IDENTITY" != "-" ]; then
  HARDENED="YES"
fi

BUILD_DIR="$ROOT/build/release"
DIST_DIR="$ROOT/dist"
STAGING="$BUILD_DIR/dmg"
DMG="$DIST_DIR/${APP_NAME}-${VERSION}.dmg"

echo "==> Building ${APP_NAME} ${VERSION} (signing identity: ${IDENTITY})"
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -configuration Release \
  -derivedDataPath "$BUILD_DIR/DerivedData" \
  CODE_SIGN_IDENTITY="$IDENTITY" \
  CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM="$TEAM" \
  ENABLE_HARDENED_RUNTIME="$HARDENED" \
  build | tail -5

APP="$BUILD_DIR/DerivedData/Build/Products/Release/${APP_NAME}.app"
if [ ! -d "$APP" ]; then
  echo "error: built app not found at $APP" >&2
  exit 1
fi

echo "==> Verifying signature"
codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | tail -3 || true

echo "==> Creating DMG"
rm -rf "$STAGING"
mkdir -p "$STAGING" "$DIST_DIR"
cp -R "$APP" "$STAGING/${APP_NAME}.app"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG"
hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$STAGING" \
  -fs HFS+ \
  -format UDZO \
  -ov \
  "$DMG" >/dev/null

if [ -n "$NOTARY_PROFILE" ]; then
  echo "==> Submitting DMG for notarization"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  echo "==> Stapling notarization ticket"
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG" || true
else
  echo "==> Skipping notarization (set NOTARY_PROFILE to submit)"
fi

echo
echo "Done: $DMG"
if [ "$IDENTITY" = "-" ]; then
  echo "This DMG is ad-hoc signed. On another Mac, right-click Thaila.app > Open"
  echo "(or run: xattr -dr com.apple.quarantine /Applications/Thaila.app) once."
fi
