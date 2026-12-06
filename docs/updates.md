# Updates and releases

Murmur updates itself with [Sparkle](https://sparkle-project.org). **Check for
Updates…** in the menu bar menu looks for a new version; Sparkle also checks in
the background once the user agrees at the second launch.

## How an update reaches a Mac

1. The tag `vX.Y.Z` starts `.github/workflows/release.yml`.
2. The workflow signs the app and the DMG with the Developer ID certificate,
   sends the DMG to Apple for notarization and staples the ticket.
3. The DMG goes to the GitHub release. A plain `X.Y.Z` release (not
   `-beta.N`) is also added to `appcast.xml` on the `gh-pages` branch, which
   Pages serves at `https://ronicayu.github.io/murmur/appcast.xml`.
4. `sign_update` signs the DMG and then the feed with the Sparkle private key.
   The app has the matching public key, requires a signed feed and verifies the
   DMG before it unpacks it.

Without the Apple secrets the workflow still builds a DMG, signed ad hoc and
with no update feed. Such a build has no **Check for Updates…** entry.

## Set-up (once)

Repository secrets: `APPLE_CERTIFICATE` (base64 of the Developer ID
Application `.p12`), `APPLE_CERTIFICATE_PASSWORD`, `APPLE_SIGNING_IDENTITY`
(`Developer ID Application: Name (TEAMID)`), `APPLE_ID`, `APPLE_PASSWORD` (an
app-specific password), `APPLE_TEAM_ID`, and `SPARKLE_PRIVATE_KEY`.

Repository variable: `SPARKLE_PUBLIC_KEY`, the base64 public key that matches
the private key. Make the pair with `generate_keys --account murmur-updates`
from the Sparkle release; `generate_keys -x` exports the private key.

Turn on Pages for the `gh-pages` branch (Settings → Pages) after the first
release has created it.

## Local release build

```
cd Murmur
swift package resolve
APPLE_SIGNING_IDENTITY="Developer ID Application: …" SPARKLE_PUBLIC_KEY=… \
    ./Scripts/build-release.sh 0.6.0
./Scripts/notarize-dmg.sh dist/Murmur-0.6.0.dmg     # needs APPLE_ID, APPLE_PASSWORD, APPLE_TEAM_ID
```

`CFBundleVersion` is the release version, because Sparkle compares it.
