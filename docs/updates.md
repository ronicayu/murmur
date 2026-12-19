# Updates and releases

Murmur updates itself with [Sparkle](https://sparkle-project.org). **Check for
Updates…** in the menu bar menu looks for a new version; Sparkle also checks in
the background once the user agrees at the second launch.

## How an update reaches a Mac

1. The tag `vX.Y.Z` starts `.github/workflows/release.yml`.
2. The workflow signs the app with the Developer ID certificate
   (`.github/scripts/sign-macos.sh`, which runs `Murmur/Scripts/build-release.sh`),
   sends the DMG to Apple for notarization and staples the ticket
   (`.github/scripts/notarize-macos.sh`).
3. The DMG goes to the GitHub release. A plain `X.Y.Z` release (not
   `-beta.N`) is also added to `appcast.xml` on the `gh-pages` branch, which
   Pages serves at `https://ronicayu.github.io/murmur/appcast.xml`.
4. `sign_update` signs the DMG and then the feed with the Sparkle private key.
   The app has the matching public key, requires a signed feed and verifies the
   DMG before it unpacks it.

Without `SPARKLE_PUBLIC_KEY` the build has no update feed and no
**Check for Updates…** entry. Without `SPARKLE_PRIVATE_KEY` the feed step is
skipped with a warning.

`build-release.sh` signs inside out: Sparkle's `Installer.xpc` and
`Downloader.xpc`, `Autoupdate`, `Updater.app` and `Sparkle.framework` (all with
the hardened runtime and a timestamp, without our entitlements), then
`MurmurEngine`, `Murmur` and the bundle.

## Updates without administrator rights

Sparkle installs an update by replacing the whole `Murmur.app`, so it needs
write access to the folder that holds the app. On a standard account
`/Applications` belongs to `root:admin` and Sparkle asks for a password.

When that happens **and** the user owns `Murmur.app` itself, Murmur installs
the update by exchanging the bundle's `Contents` folder instead. Writing inside
a user-owned bundle needs no elevation. This is the same design as
`markdown-editor`, in `Services/SelfUpdate.swift` and `Services/UpdateService.swift`.

1. Sparkle checks the signed feed and shows its normal "update available"
   window. If the user chooses **Install**, Murmur downloads the DMG itself into
   `~/Library/Caches/com.murmur.app/SelfUpdate/` (on the app's volume).
2. Before anything is mounted, the DMG's `sparkle:edSignature` is checked
   against the app's `SUPublicEDKey`. The DMG is then mounted read-only and the
   one app with Murmur's bundle identifier is copied out.
3. The copy must have the version the feed advertises and be newer than the
   running one, must carry an update key, and must satisfy the running app's
   designated requirement (same identifier and Developer ID team) under strict
   nested-code validation.
4. When the user restarts, or at the next quit, `renamex_np(RENAME_SWAP)`
   exchanges `Contents` in one step. The result is checked in place and swapped
   back if the check fails. A small helper reopens the app after it exits. The
   replaced contents are deleted at the next launch.

Sparkle installs as usual when it can already write the app's folder, when the
bundle is not user-owned or is locked, when the app is ad-hoc signed, when the
feed item is a delta or a package, or when the stage folder is on another
volume.

## Set-up (once)

Signing and notarization use the repository secrets that
`.github/scripts/signing-keychain.sh`, `sign-macos.sh` and `notarize-macos.sh`
read: `APPLE_CERTIFICATE`, `APPLE_CERTIFICATE_PASSWORD`,
`APPLE_SIGNING_IDENTITY`, `APPLE_ID`, `APPLE_PASSWORD` and `APPLE_TEAM_ID`.
Updates need one more secret, `SPARKLE_PRIVATE_KEY`.

Repository variable: `SPARKLE_PUBLIC_KEY`, the base64 public key that matches
the private key. Make the pair with `generate_keys --account murmur-updates`
from the Sparkle release; `generate_keys -x` exports the private key.

Turn on Pages for the `gh-pages` branch (Settings → Pages) after the first
release has created it.

## Local release build

```
cd Murmur
swift package resolve
MURMUR_SIGN_IDENTITY="Developer ID Application: …" SPARKLE_PUBLIC_KEY=… \
    ./Scripts/build-release.sh 0.6.0
```

Without `MURMUR_SIGN_IDENTITY` the app is signed ad hoc. Notarization runs only
in CI.

`CFBundleVersion` is the release version, because Sparkle compares it. A pre-release tag `vX.Y.Z-beta.N` is stamped `X.Y.ZbetaN`: Sparkle ignores a `-beta.N` suffix but orders `0.5.3beta1 < 0.5.3beta2 < 0.5.3rc1 < 0.5.3`.
