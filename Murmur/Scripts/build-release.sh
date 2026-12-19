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
#   MURMUR_SIGN_IDENTITY    "Developer ID Application: Name (TEAMID)", already in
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
# Its comparator ignores a "-beta.N" suffix (0.5.3 = 0.5.3-beta.1), but orders
# 0.5.3b1 < 0.5.3b2 < 0.5.3, so a pre-release is stamped that way.
BUNDLE_VERSION="$(printf '%s' "$VERSION" | sed -E 's/-([a-z]+)\.?([0-9]*)$/\1\2/')"
plutil -replace CFBundleVersion -string "$BUNDLE_VERSION" "$APP/Contents/Info.plist"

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

# 3. Sign with entitlements. With MURMUR_SIGN_IDENTITY set to a Developer ID
# Application identity (CI release builds), sign for distribution with the
# hardened runtime and secure timestamps; otherwise ad-hoc, as before.
echo "→ Signing..."
SIGN_IDENTITY="${MURMUR_SIGN_IDENTITY:--}"
sign_target() {
    local target="$1"
    if [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]; then
        codesign --force --options runtime --timestamp \
            --sign "$SIGN_IDENTITY" --entitlements Murmur.entitlements "$target"
    else
        codesign --force --sign - --entitlements Murmur.entitlements "$target"
    fi
}
# Sparkle's nested code keeps Sparkle's own entitlements (Downloader.xpc has
# some), never ours.
sign_nested() {
    if [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]; then
        codesign --force --options runtime --timestamp --preserve-metadata=entitlements \
            --sign "$SIGN_IDENTITY" "$1"
    else
        codesign --force --sign - "$1"
    fi
}
# Inner targets first, then the bundle; no --deep (deprecated). Sparkle's
# documented order: XPC services, Autoupdate, Updater.app, then the framework.
SPARKLE_B="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for nested in "$SPARKLE_B/XPCServices/Installer.xpc" "$SPARKLE_B/XPCServices/Downloader.xpc" \
              "$SPARKLE_B/Autoupdate" "$SPARKLE_B/Updater.app" \
              "$APP/Contents/Frameworks/Sparkle.framework"; do
    [ -e "$nested" ] && sign_nested "$nested"
done
sign_target "$APP/Contents/MacOS/MurmurEngine"
sign_target "$APP/Contents/MacOS/Murmur"
sign_target "$APP"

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

echo ""
echo "Done!"
echo "  App:  $APP"
echo "  DMG:  dist/Murmur-${VERSION}.dmg  ($(du -h "dist/Murmur-${VERSION}.dmg" | cut -f1))"
echo ""
echo "To install: open the DMG and drag Murmur to Applications"
