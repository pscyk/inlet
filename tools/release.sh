#!/bin/bash
# Explicit distribution workflow. This sends an app archive to Apple's notary service.
set -euo pipefail
if [[ $# != 2 || ! -f "$1" || ! -x "$1" || -z "$2" ]]; then
    echo "Usage: $0 EXECUTABLE NEW_OUTPUT_DIRECTORY" >&2
    exit 2
fi
if [[ -z ${INLET_SIGN_IDENTITY-} || -z ${INLET_NOTARY_PROFILE-} ]]; then
    echo "Distribution requires INLET_SIGN_IDENTITY and INLET_NOTARY_PROFILE. See docs/release.md." >&2
    exit 2
fi
if [[ -e "$2" || -L "$2" ]]; then
    echo "Refusing to overwrite $2" >&2
    exit 1
fi
if [[ $(lipo -archs "$1") != arm64 ]]; then
    echo "Expected an Apple Silicon arm64 executable." >&2
    exit 1
fi
xcrun --find notarytool >/dev/null
xcrun --find stapler >/dev/null
command -v syspolicy_check >/dev/null

root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$(dirname "$2")"
parent=$(cd "$(dirname "$2")" && pwd)
output="$parent/$(basename "$2")"
stage=$(mktemp -d "$parent/.inlet-release.XXXXXXXX")
trap 'rm -r "$stage"' EXIT
app="$stage/Inlet.app"
"$root/tools/package.sh" --developer-id "$1" "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
build=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
archive="Inlet-$version-$build-macOS-arm64.zip"
syspolicy_check notary-submission "$app"
ditto -c -k --keepParent "$app" "$stage/submission.zip"

echo "Submitting Inlet $version ($build) to Apple for notarization."
result="$stage/result.plist"
if ! xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$INLET_NOTARY_PROFILE" \
        --wait --output-format plist > "$result"; then
    cat "$result" >&2
    exit 1
fi
submission=$(plutil -extract id raw "$result")
status=$(plutil -extract status raw "$result")
printf 'Apple submission %s returned %s\n' "$submission" "$status"
if [[ "$status" != Accepted ]]; then
    echo "Inspect the submission with xcrun notarytool log. See docs/release.md." >&2
    exit 1
fi

# The ticket attaches to the app. Recreate the archive, then test its extracted contents.
xcrun stapler staple "$app"
ditto -c -k --keepParent "$app" "$stage/$archive"
ditto -x -k "$stage/$archive" "$stage/check"
unpacked="$stage/check/Inlet.app"
codesign --verify --deep --strict "$unpacked"
xcrun stapler validate "$unpacked"
syspolicy_check distribution "$unpacked"
(cd "$stage" && shasum -a 256 "$archive" > "$archive.sha256" && shasum -a 256 -c "$archive.sha256")

# An exclusive mkdir also protects against a second release finishing first.
mkdir "$output"
mv "$stage/$archive" "$stage/$archive.sha256" "$output/"
printf 'Verified %s/%s and its SHA-256 checksum.\n' "$output" "$archive"
