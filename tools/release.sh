#!/bin/bash
# Explicit distribution workflow. This sends a signed disk image to Apple's notary service.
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
trap 'rm -rx "$stage"' EXIT
app="$stage/Inlet.app"
"$root/tools/package.sh" --developer-id "$1" "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
build=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
name="Inlet-$version-$build-macOS-arm64"
archive="$name.zip"
image="$name.dmg"
syspolicy_check notary-submission "$app"
"$root/tools/dmg.sh" "$app" "$stage/$image"
codesign --sign "$INLET_SIGN_IDENTITY" --timestamp --identifier in.cyks.Inlet.dmg "$stage/$image"
codesign --verify --strict "$stage/$image"
hdiutil verify -quiet "$stage/$image"

echo "Submitting Inlet $version ($build) to Apple for notarization."
result="$stage/result.plist"
if ! xcrun notarytool submit "$stage/$image" --keychain-profile "$INLET_NOTARY_PROFILE" \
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

# Apple issues tickets for the disk image and its nested app in one submission.
xcrun stapler staple "$stage/$image"
xcrun stapler validate "$stage/$image"
codesign --verify --strict "$stage/$image"
hdiutil verify -quiet "$stage/$image"

# The ZIP carries a separately stapled copy of that same app.
xcrun stapler staple "$app"
ditto -c -k --keepParent "$app" "$stage/$archive"
ditto -x -k "$stage/$archive" "$stage/check"
unpacked="$stage/check/Inlet.app"
codesign --verify --deep --strict "$unpacked"
xcrun stapler validate "$unpacked"
syspolicy_check distribution "$unpacked"
(
    cd "$stage"
    for file in "$image" "$archive"; do
        shasum -a 256 "$file" > "$file.sha256"
        shasum -a 256 -c "$file.sha256"
    done
)

# An exclusive mkdir also protects against a second release finishing first.
mkdir "$output"
mv "$stage/$image" "$stage/$image.sha256" "$stage/$archive" "$stage/$archive.sha256" "$output/"
printf 'Verified %s and %s with SHA-256 checksums in %s\n' "$image" "$archive" "$output"
