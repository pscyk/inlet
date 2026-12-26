#!/bin/bash
# Package an existing Blood executable. The destination may be an earlier Inlet build.
set -euo pipefail
developer_id=false
if [[ ${1-} == --developer-id ]]; then
    developer_id=true
    shift
fi
if [[ $# != 2 || ! -x "$1" || ! -f "$1" || "$2" != *.app ]]; then
    echo "Usage: $0 [--developer-id] EXECUTABLE OUTPUT.app" >&2
    exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
version=${INLET_VERSION-$(plutil -extract CFBundleShortVersionString raw "$root/Info.plist")}
build=${INLET_BUILD-$(plutil -extract CFBundleVersion raw "$root/Info.plist")}
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! $build =~ ^[1-9][0-9]*$ ]]; then
    echo "Expected INLET_VERSION in X.Y.Z format and a positive integer INLET_BUILD." >&2
    exit 2
fi
if $developer_id; then
    pattern='^Developer ID Application: .+ \(([A-Z0-9]{10})\)$'
    if [[ ! ${INLET_SIGN_IDENTITY-} =~ $pattern ]]; then
        echo "Set INLET_SIGN_IDENTITY to the full Developer ID Application identity including its Team ID." >&2
        exit 2
    fi
    team=${BASH_REMATCH[1]}
fi

mkdir -p "$(dirname "$2")"
parent=$(cd "$(dirname "$2")" && pwd)
target="$parent/$(basename "$2")"
if [[ -e "$target" || -L "$target" ]]; then
    # The local build can replace only an earlier ad hoc Inlet app.
    if $developer_id || [[ -L "$target" ]] ||
        [[ $(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true) != in.cyks.Inlet ]] ||
        [[ $(codesign -dv "$target" 2>&1 || true) != *Signature=adhoc* ]]; then
        echo "Refusing to overwrite $target" >&2
        exit 1
    fi
fi
stage=$(mktemp -d "$parent/.inlet.XXXXXXXX")
cleanup() {
    if [[ -d "$stage/previous.app" && ! -e "$target" ]]; then
        mv "$stage/previous.app" "$target" || return 1
    fi
    rm -r "$stage"
}
trap cleanup EXIT
app="$stage/Inlet.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks" "$stage/Inlet.iconset"
install -m 755 "$1" "$app/Contents/MacOS/Inlet"
install -m 644 "$root/Info.plist" "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$build" "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"
xcrun clang -fobjc-arc -O2 -framework AppKit "$root/tools/icon.m" -o "$stage/icon"
"$stage/icon" "$stage/Inlet.iconset"
iconutil -c icns "$stage/Inlet.iconset" -o "$app/Contents/Resources/Inlet.icns"

adapter=$("$root/tools/media-adapter.sh")
framework="$app/Contents/Frameworks/MediaRemoteAdapter.framework"
ditto --norsrc "$adapter/build/MediaRemoteAdapter.framework" "$framework"
install -m 644 "$adapter/source/bin/mediaremote-adapter.pl" "$app/Contents/Resources/"
install -m 644 "$adapter/source/LICENSE" "$app/Contents/Resources/mediaremote-adapter.LICENSE"

sign_and_verify() {
    local bundle=$1 identifier=$2 requirement
    shift 2
    if $developer_id; then
        codesign --force --sign "$INLET_SIGN_IDENTITY" --options runtime --timestamp "$@" "$bundle"
        # Check both Developer ID certificate extensions and the expected team (Apple TN3127).
        requirement="anchor apple generic and identifier \"$identifier\""
        requirement+=' and certificate 1[field.1.2.840.113635.100.6.2.6] exists'
        requirement+=' and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
        requirement+=" and certificate leaf[subject.OU] = \"$team\""
        codesign --verify --strict --test-requirement "=$requirement" "$bundle"
    else
        codesign --force --sign - --timestamp=none "$bundle"
        codesign --verify --strict "$bundle"
    fi
}
# Sign nested code first. Only the app receives the Automation entitlement.
sign_and_verify "$framework" com.vandenbe.MediaRemoteAdapter
sign_and_verify "$app" in.cyks.Inlet --entitlements "$root/tools/release.entitlements"
codesign --verify --strict --deep "$app"

if [[ -d "$target" ]]; then
    mv "$target" "$stage/previous.app"
fi
mv "$app" "$target"
printf 'Built %s\n' "$target"
