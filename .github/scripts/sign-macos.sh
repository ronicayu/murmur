#!/usr/bin/env bash
set -euo pipefail

# Set up the temporary signing keychain, then build and sign the release.
# Usage: sign-macos.sh   (run from anywhere; reads VERSION from the env)
# Requires: APPLE_CERTIFICATE, APPLE_CERTIFICATE_PASSWORD,
#           APPLE_SIGNING_IDENTITY, APPLE_TEAM_ID, VERSION, RUNNER_TEMP

if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
  printf 'Run this release script through GitHub Actions on a trusted macOS runner.\n' >&2
  exit 1
fi
for name in APPLE_CERTIFICATE APPLE_CERTIFICATE_PASSWORD APPLE_SIGNING_IDENTITY APPLE_TEAM_ID VERSION RUNNER_TEMP; do
  if [[ -z "${!name:-}" ]]; then printf 'Missing required secret/environment variable: %s\n' "$name" >&2; exit 1; fi
done

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=signing-keychain.sh
source "$script_dir/signing-keychain.sh"
setup_signing_keychain

export MURMUR_SIGN_IDENTITY="$APPLE_SIGNING_IDENTITY"
cd "$script_dir/../../Murmur"
./Scripts/build-release.sh "$VERSION"

# The signature must survive bundling and packaging intact.
codesign --verify --deep --strict --verbose=2 "dist/Murmur.app"
