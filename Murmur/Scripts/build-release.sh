#!/bin/bash
set -euo pipefail

# Build Murmur release app bundle with icon and proper Info.plist.
# The release workflow runs this same script, so a local build and a CI
# build produce the same bundle.
# Usage: ./Scripts/build-release.sh [version]
#   version  defaults to CFBundleShortVersionString in Info.plist; CI passes
#            the git tag without its leading "v".
# Output: dist/Murmur.app and dist/Murmur-<version>.dmg
#
# Environment (all optional):
#   APPLE_SIGNING_IDENTITY  "Developer ID Application: Name (TEAMID)", already in
#                           a keychain. Without it the app is signed ad hoc.
#   SPARKLE_PUBLIC_KEY      base64 public key of the update feed. Without it the
#                           app has no update feed and offers no update check.
#   SPARKLE_FEED_URL        defaults to the feed on this repository's Pages site.

cd "$(dirname "$0")/.."

VERSION="${1-$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)}"
# The version ends up in a file name and in Info.plist.
if [[ ! "$VERSION" =~ ^[0-9A-Za-z][0-9A-Za-z._+-]*$ ]]; then
    echo "error: invalid version '$VERSION'" >&2
    exit 1
fi
echo "Building Murmur v${VERSION}..."

# 1. Build release binary
echo "→ Compiling..."
swift build -c release

BINARY=".build/arm64-apple-macosx/release/Murmur"
if [ ! -f "$BINARY" ]; then
    BINARY=".build/release/Murmur"
fi

# 2. Assemble app bundle from scratch
APP="dist/Murmur.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

# Copy binary
cp "$BINARY" "$APP/Contents/MacOS/Murmur"

# The speech engine runs in this helper process. Without it the app still
# works, with the engine inside its own process, and keeps gigabytes of
# memory for good; so a build without it is an error.
ENGINE="$(dirname "$BINARY")/MurmurEngine"
if [ ! -f "$ENGINE" ]; then
    echo "error: $ENGINE was not built" >&2
    exit 1
fi
cp "$ENGINE" "$APP/Contents/MacOS/MurmurEngine"

# Copy Info.plist, add icon key and stamp the version
cp Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || \
/usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon" "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
# Sparkle compares CFBundleVersion, so it has to grow with every release.
plutil -replace CFBundleVersion -string "$VERSION" "$APP/Contents/Info.plist"

# Updates: Sparkle only starts when the plist names a feed and its public key.
if [ -n "${SPARKLE_PUBLIC_KEY:-}" ]; then
    plutil -insert SUFeedURL -string "${SPARKLE_FEED_URL:-https://ronicayu.github.io/murmur/appcast.xml}" "$APP/Contents/Info.plist"
    plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$APP/Contents/Info.plist"
    plutil -insert SURequireSignedFeed -bool true "$APP/Contents/Info.plist"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool true "$APP/Contents/Info.plist"
    plutil -insert SUAllowsAutomaticUpdates -bool false "$APP/Contents/Info.plist"
    plutil -insert SUSendProfileInfo -bool false "$APP/Contents/Info.plist"
fi

# Copy resources
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

# Copy SPM resource bundle if it exists (contains bundled resources)
BUNDLE=".build/arm64-apple-macosx/release/Murmur_Murmur.bundle"
if [ -d "$BUNDLE" ]; then
    cp -R "$BUNDLE" "$APP/Contents/Resources/"
fi

# Sparkle.framework comes from the package's binary artifact.
SPARKLE_FRAMEWORK="$(find .build/artifacts/sparkle -type d -name Sparkle.framework -path '*macos-arm64_x86_64*' | head -1)"
if [ -z "$SPARKLE_FRAMEWORK" ]; then
    echo "error: Sparkle.framework not found; run 'swift package resolve'" >&2
    exit 1
fi
mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE_FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"

# 3. Sign with entitlements
echo "→ Signing..."
if [ -n "${APPLE_SIGNING_IDENTITY:-}" ]; then
    # Developer ID, hardened runtime, inside out: Apple rejects a bundle whose
    # nested code was signed by a later --deep pass or without a timestamp.
    SPARKLE_B="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
    sign() { codesign --force --timestamp --options runtime --sign "$APPLE_SIGNING_IDENTITY" "$@"; }
    for nested in "$SPARKLE_B/XPCServices/Installer.xpc" "$SPARKLE_B/XPCServices/Downloader.xpc" \
                  "$SPARKLE_B/Autoupdate" "$SPARKLE_B/Updater.app"; do
        [ -e "$nested" ] && sign "$nested"
    done
    sign "$APP/Contents/Frameworks/Sparkle.framework"
    sign "$APP/Contents/MacOS/MurmurEngine"
    sign --entitlements Murmur.entitlements "$APP"
    codesign --verify --deep --strict --verbose=2 "$APP"
else
    codesign --force --deep --sign - --entitlements Murmur.entitlements "$APP"
fi

# 4. Create DMG with Applications shortcut (drag-to-install)
echo "→ Creating DMG..."
rm -rf dist/dmg-stage
mkdir -p dist/dmg-stage
cp -R "$APP" dist/dmg-stage/
ln -s /Applications dist/dmg-stage/Applications

rm -f "dist/Murmur-${VERSION}.dmg"
hdiutil create -volname "Murmur" -srcfolder dist/dmg-stage \
    -ov -format UDZO "dist/Murmur-${VERSION}.dmg" 2>/dev/null
rm -rf dist/dmg-stage
if [ -n "${APPLE_SIGNING_IDENTITY:-}" ]; then
    codesign --force --timestamp --sign "$APPLE_SIGNING_IDENTITY" "dist/Murmur-${VERSION}.dmg"
fi

echo ""
echo "Done!"
echo "  App:  $APP"
echo "  DMG:  dist/Murmur-${VERSION}.dmg  ($(du -h "dist/Murmur-${VERSION}.dmg" | cut -f1))"
echo ""
echo "To install: open the DMG and drag Murmur to Applications"
