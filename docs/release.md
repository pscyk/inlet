# Distribute Inlet for macOS

Inlet 0.1.0 (build 1) is a prerelease for Apple Silicon on macOS 15 or later. These instructions prepare a direct download. The ordinary local build uses an ad hoc signature and stays on your Mac.

Start from the intended source revision, run the project checks, and produce a fresh release executable at `build/Inlet`. Both scripts accept that binary as their first positional argument. Neither script invokes Blood.

## Choose a version

The scripts read defaults from `Info.plist`. Set `INLET_VERSION` to three decimal numbers separated by periods and `INLET_BUILD` to a positive integer to override the defaults for a build. Increment the build number for each distribution. These overrides affect the packaged plist and distribution filename. For a permanent version change, also update the source plist and the package version in `package.blood`.

```sh
export INLET_VERSION=0.1.0
export INLET_BUILD=1
tools/package.sh build/Inlet build/Inlet.app
```

Local packaging can replace an earlier ad hoc copy of Inlet at that location. Keep installed apps separate from build output. Check that the executable is arm64 and its minimum macOS version agrees with the plist.

```sh
lipo -archs build/Inlet
xcrun vtool -show-build build/Inlet
```

## Prepare signing and notarization

On a Mac with Apple's developer tools, use an Apple Developer Program team with a **Developer ID Application** certificate and its private key in Keychain. Keep the same team and bundle identifier across releases. Check the installed identities and create a named notary profile once using the interactive prompts. Apple validates those credentials online. Keep passwords and API keys outside the source tree.

```sh
security find-identity -v -p codesigning
xcrun notarytool store-credentials inlet-release
```

Replace the example identity with the full name from the first command, including the ten-character team identifier.

```sh
export INLET_SIGN_IDENTITY='Developer ID Application: Example Company (ABCDE12345)'
export INLET_NOTARY_PROFILE='inlet-release'
```

To test signing alone, run `tools/package.sh --developer-id build/Inlet build/Signed.app` with an unused destination. This contacts Apple's timestamp service. Signing enables the hardened runtime and checks the signature against the expected team, certificate type and bundle identifier, following [Apple TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). It leaves notarization for the release command.

The signed app includes [Apple Events](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events) for player controls and [Calendars](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.personal-information.calendars) for the optional schedule. The user decides whether to grant access. Calendar reading requires full access, and Inlet uses it to display events.

## Prepare the download

**This command sends the signed app to Apple's notary service.** Use a new output directory for each run. It leaves public hosting and announcements to the release owner.

```sh
tools/release.sh build/Inlet dist/0.1.0-1
```

The script checks the signed app locally and submits a ZIP using the stored Keychain profile. It waits for `Accepted`, staples Apple's ticket to the app, and builds a fresh ZIP. It extracts the ZIP to verify the signature, ticket and macOS distribution checks before writing the ZIP and SHA-256 checksum to the requested directory. See Apple's [notarization requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and [custom workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

Save the submission ID printed by the command. If Apple rejects the upload, inspect the log and address its findings before resubmitting. If the connection drops, use the history command to locate the submission.

```sh
xcrun notarytool history --keychain-profile "$INLET_NOTARY_PROFILE"
xcrun notarytool log SUBMISSION_ID --keychain-profile "$INLET_NOTARY_PROFILE"
```

## Check the exact release before publishing

1. Verify the final archive with `(cd dist/0.1.0-1 && shasum -a 256 -c Inlet-0.1.0-1-macOS-arm64.zip.sha256)`.
2. Download the staged ZIP in a browser on a clean Mac. Expand it in Finder, move Inlet to Applications, and open it normally. Preserve quarantine and Gatekeeper checks. Also check first launch offline to exercise the stapled ticket.
3. Test menu bar access, display changes, permission grants and denials, and launch at login. Check both macOS 15 and the current macOS release. Verify controls for both supported players. The brightness sensor uses a private display API, so check that unsupported hardware can still use the rest of Inlet.
4. Share the verified ZIP and matching checksum together. Keep the archive unchanged after verification.

## Before a public release

- Build from a clean detached worktree of the merged commit and run `make verify`. Record the commit and the version. Remove the worktree after packaging.
- Test a fresh install and an upgrade on physical Apple Silicon Macs with macOS 15 and the current macOS. Check a notched laptop, an external monitor, display switching and sleep or wake during a timer.
- Exercise playback, seek, permission denial and revocation with both Music and Spotify. Check volume and brightness on adjustable and fixed devices. Verify that the app still works when the optional DisplayServices brightness function is missing.
- Exercise Calendar consent, revocation, empty schedules, login item registration and removal with the final signed binary in Applications.
- Test the actual Save and Open panels, keyboard navigation, VoiceOver and Reduce Motion. Verify the profiles with a clean user account.
- Download the notarized archive on another Mac and open it normally with Gatekeeper enabled. Check launch, upgrade behavior and the checksum. Never ask users to disable Gatekeeper.

The current build targets direct distribution. It uses a private brightness API and is not prepared for Mac App Store submission.
