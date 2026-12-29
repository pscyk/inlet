#!/bin/bash
# Usage: tests/smoke-package.sh [.build/Inlet.app | .build/Inlet.dmg]
# Only run this on a trusted build. The only launch is the offscreen fixture renderer.
set -euo pipefail
if [[ $# -gt 1 ]]; then echo "Expected one Inlet app or disk image." >&2; exit 2; fi
input=${1:-.build/Inlet.app}
root=$(cd "$(dirname "$0")" && pwd)
temp=$(mktemp -d "${TMPDIR:-/tmp}/inlet-package.XXXXXXXX")
temp=$(cd "$temp" && pwd -P)
volume="$temp/mounted"
cleanup() {
    if [[ -d "$volume" && $(stat -f %d "$volume") != "$(stat -f %d "$temp")" ]]; then
        hdiutil detach -quiet "$volume" || { echo "Please eject $volume" >&2; return 1; }
    fi
    rm -rx "$temp"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$temp/home/Library/Preferences" "$temp/Fixture Applications" "$temp/Preview Images"
xcrun clang -fobjc-arc -mmacosx-version-min=15.0 -Wall -Wextra -Werror -framework AppKit \
    "$root/PackageTests.m" -o "$temp/check"
case "$input" in
    *.dmg)
        hdiutil verify -quiet "$input"
        mkdir "$volume"
        hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$volume" "$input"
        [[ $(readlink "$volume/Applications") == /Applications && -s "$volume/.VolumeIcon.icns" ]]
        CFFIXED_USER_HOME="$temp/home" "$temp/check" installer "$volume"
        input="$volume/Inlet.app"
        ;;
    *.app) ;;
    *) echo "Expected an Inlet app or disk image." >&2; exit 2 ;;
esac
# Copy to a path with spaces, eject the image, and run without access to a mounted source.
app="$temp/Fixture Applications/Inlet.app"
ditto "$input" "$app"
if [[ -d "$volume" ]]; then hdiutil detach -quiet "$volume"; fi
contents="$app/Contents"
plist="$contents/Info.plist"
bin="$contents/MacOS/Inlet"
framework="$contents/Frameworks/MediaRemoteAdapter.framework"
codesign --verify --deep --strict "$app"
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == in.cyks.Inlet ]]
[[ $(plutil -extract CFBundleExecutable raw "$plist") == Inlet ]]
[[ $(plutil -extract LSUIElement raw -expect bool "$plist") == true ]]
for key in NSCalendarsFullAccessUsageDescription NSAppleEventsUsageDescription; do
    [[ -n $(plutil -extract "$key" raw -expect string "$plist") ]]
done
[[ -s "$contents/Resources/Inlet.icns" && -s "$contents/Resources/mediaremote-adapter.LICENSE" ]]
/usr/bin/perl -c "$contents/Resources/mediaremote-adapter.pl"
# The nested framework must remain self-contained after the worktree or DMG disappears.
while IFS= read -r -d '' link; do
    if [[ ! -e "$link" || $(readlink "$link") == /* || $(realpath "$link") != "$app/"* ]]; then
        echo "Broken or external bundle link: $link" >&2
        exit 1
    fi
done < <(find "$app" -type l -print0)
minimum=$(plutil -extract LSMinimumSystemVersion raw "$plist")
for binary in "$bin" "$framework/MediaRemoteAdapter"; do
    lipo "$binary" -verify_arch arm64
    xcrun vtool -arch arm64 -show-build "$binary" | awk -v min="$minimum" '
        $1 == "minos" { found=1; if ($2+0 > min+0) exit 1 }
        END { if (!found) exit 1 }'
    xcrun otool -arch arm64 -L "$binary" | awk '
        NR > 1 && $1 !~ /^\/(System\/Library|usr\/lib)\// && $1 !~ /^@rpath\/MediaRemoteAdapter.framework\// {
            print "Unexpected runtime dependency", $1; exit 1
        }'
done
(
    cd "$temp"
    export HOME="$temp/home" CFFIXED_USER_HOME="$temp/home"
    "$bin" --preview "$temp/Preview Images"
    "$temp/check" previews "$temp/Preview Images"
)
codesign --verify --deep --strict "$app"
echo "PASS: relocated app, resource links, media adapter, minimum OS, permissions and signature"
