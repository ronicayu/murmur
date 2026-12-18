#!/usr/bin/env bash
set -euo pipefail

# Notarize and staple the release DMG produced by build-release.sh.
# Usage: notarize-macos.sh <path-to-dmg>
# Requires: APPLE_ID, APPLE_PASSWORD, APPLE_TEAM_ID (notarytool credentials)

if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
  printf 'Run notarization through GitHub Actions.\n' >&2
  exit 1
fi
for name in APPLE_ID APPLE_PASSWORD APPLE_TEAM_ID; do
  if [[ -z "${!name:-}" ]]; then printf 'Missing required notarization variable: %s\n' "$name" >&2; exit 1; fi
done
dmg="${1-}"
if [[ -z "$dmg" || ! -f "$dmg" ]]; then printf 'Usage: notarize-macos.sh <path-to-dmg>\n' >&2; exit 1; fi

echo "→ Submitting $dmg for notarization..."
xcrun notarytool submit "$dmg" \
  --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID" \
  --wait --timeout 30m

echo "→ Stapling and validating..."
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"

echo "→ Notarized: $dmg"
