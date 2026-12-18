#!/usr/bin/env bash
# Source this helper, then call setup_signing_keychain. It installs an EXIT
# trap; callers may use its private signing_temp_dir for temporary packaging.
#
# Mirrors the helper used by ronicayu/markdown-editor so both apps sign the
# same way. Adapt the temp-dir prefix when copying elsewhere.
setup_signing_keychain() {
  if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
    printf 'Signing keys may only be imported on the trusted CI runner.\n' >&2; exit 1
  fi
  local name
  for name in APPLE_CERTIFICATE APPLE_CERTIFICATE_PASSWORD APPLE_SIGNING_IDENTITY APPLE_TEAM_ID RUNNER_TEMP; do
    if [[ -z "${!name:-}" ]]; then printf 'Missing required signing secret: %s\n' "$name" >&2; exit 1; fi
  done
  if [[ "$APPLE_SIGNING_IDENTITY" != 'Developer ID Application: '* ]] || [[ "$APPLE_SIGNING_IDENTITY" != *"($APPLE_TEAM_ID)" ]]; then
    printf 'Use a Developer ID Application identity matching APPLE_TEAM_ID.\n' >&2; exit 1
  fi
  signing_temp_dir=$(mktemp -d "$RUNNER_TEMP/murmur-signing.XXXXXX")
  signing_keychain="$signing_temp_dir/signing.keychain-db"
  local certificate="$signing_temp_dir/certificate.p12" keychain_password item
  keychain_password=$(openssl rand -hex 32)
  printf '::add-mask::%s\n' "$keychain_password"
  signing_original_keychains=()
  while IFS= read -r item; do signing_original_keychains+=("$item"); done < <(security list-keychains -d user | python3 -c 'import shlex,sys; print("\n".join(shlex.split(sys.stdin.read())))')
  trap cleanup_signing_keychain EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  printf '%s' "$APPLE_CERTIFICATE" | base64 --decode > "$certificate"
  chmod 600 "$certificate"
  security create-keychain -p "$keychain_password" "$signing_keychain"
  security set-keychain-settings -lut 7200 "$signing_keychain"
  security unlock-keychain -p "$keychain_password" "$signing_keychain"
  security import "$certificate" -k "$signing_keychain" -P "$APPLE_CERTIFICATE_PASSWORD" -f pkcs12 -T /usr/bin/codesign -T /usr/bin/security
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$signing_keychain" >/dev/null
  security list-keychains -d user -s "$signing_keychain" "${signing_original_keychains[@]}"
  security find-identity -v -p codesigning "$signing_keychain" | grep -F -- "\"$APPLE_SIGNING_IDENTITY\"" >/dev/null
  rm -f "$certificate"
}
cleanup_signing_keychain() {
  security list-keychains -d user -s "${signing_original_keychains[@]}" >/dev/null 2>&1 || true
  security delete-keychain "$signing_keychain" >/dev/null 2>&1 || true
  rm -rf "$signing_temp_dir"
}
