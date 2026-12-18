#!/usr/bin/env bash
# Fetch the pinned Sparkle SDK (sign_update lives in it) and print its folder.
set -euo pipefail
VERSION=2.10.1
SHA256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
dir="${1:-${RUNNER_TEMP:-/tmp}/sparkle-sdk}"
mkdir -p "$dir"
archive="$dir/Sparkle-$VERSION.tar.xz"
curl -fsSL --retry 3 -o "$archive" \
    "https://github.com/sparkle-project/Sparkle/releases/download/$VERSION/Sparkle-$VERSION.tar.xz"
echo "$SHA256  $archive" | shasum -a 256 -c - >&2
tar -xJf "$archive" -C "$dir" bin
echo "$dir"
