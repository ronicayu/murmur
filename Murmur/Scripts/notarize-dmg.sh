#!/bin/bash
# Notarize a signed DMG with Apple and staple the ticket to it.
# usage: Scripts/notarize-dmg.sh dist/Murmur-<version>.dmg
# Environment: APPLE_ID, APPLE_PASSWORD (an app-specific password), APPLE_TEAM_ID.
set -euo pipefail
dmg="${1:?usage: notarize-dmg.sh <dmg>}"
: "${APPLE_ID:?}" "${APPLE_PASSWORD:?}" "${APPLE_TEAM_ID:?}"

xcrun notarytool submit "$dmg" --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" \
    --team-id "$APPLE_TEAM_ID" --wait --timeout 90m --output-format plist > notary.plist
status="$(/usr/libexec/PlistBuddy -c 'Print :status' notary.plist)"
if [ "$status" != "Accepted" ]; then
    id="$(/usr/libexec/PlistBuddy -c 'Print :id' notary.plist)"
    echo "error: notarization $status (submission $id)" >&2
    xcrun notarytool log "$id" --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID" >&2 || true
    rm -f notary.plist
    exit 1
fi
rm -f notary.plist
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
