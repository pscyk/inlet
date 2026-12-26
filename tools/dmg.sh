#!/bin/bash
# Build a read-only drag-install image without opening Finder or running the app.
set -euo pipefail
if [[ $# != 2 || ! -d "$1" || "$1" != *.app || "$2" != *.dmg ]]; then
    echo "Usage: $0 INPUT.app NEW_OUTPUT.dmg" >&2
    exit 2
fi
if [[ -e "$2" || -L "$2" ]]; then
    echo "Refusing to overwrite $2" >&2
    exit 1
fi
source_app=$(cd "$1" && pwd -P)
if [[ $(plutil -extract CFBundleIdentifier raw "$source_app/Contents/Info.plist") != in.cyks.Inlet ]]; then
    echo "Expected an Inlet app bundle." >&2
    exit 1
fi
codesign --verify --deep --strict "$source_app"
root=$(cd "$(dirname "$0")/.." && pwd)
# Check the nearest existing parent before creating directories inside the input bundle.
ancestor=$(dirname "$2")
while [[ ! -d "$ancestor" ]]; do ancestor=$(dirname "$ancestor"); done
if [[ "$(cd "$ancestor" && pwd -P)/" == "$source_app/"* ]]; then
    echo "Choose an output outside the input app." >&2
    exit 1
fi
mkdir -p "$(dirname "$2")"
parent=$(cd "$(dirname "$2")" && pwd -P)
output="$parent/$(basename "$2")"
if [[ "$output" == "$source_app/"* ]]; then
    echo "Choose an output outside the input app." >&2
    exit 1
fi
stage=$(mktemp -d "$parent/.inlet-dmg.XXXXXXXX")
volume="$stage/volume"
detach_volume() {
    local attempt
    for attempt in 1 2 3 4 5; do
        if hdiutil detach -quiet "$volume"; then return 0; fi
        sleep 1
    done
    echo "Could not detach $volume. Leaving temporary files in $stage." >&2
    return 1
}
cleanup() {
    # Never recursively remove a directory while it is a mount point.
    if [[ -d "$volume" && $(stat -f %d "$volume") != "$(stat -f %d "$stage")" ]]; then
        detach_volume || return 1
    fi
    rm -rx "$stage"
}
trap cleanup EXIT
mkdir "$volume"
xcrun clang -fobjc-arc -O2 -framework AppKit -framework CoreServices "$root/tools/dmg.m" -o "$stage/layout"
kib=$(du -sk "$source_app" | cut -f1)
hdiutil create -quiet -size "$((kib / 1024 + 32))m" -fs HFS+ -volname Inlet "$stage/writable.dmg"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" -readwrite "$stage/writable.dmg"
touch "$volume/.metadata_never_index"
ditto "$source_app" "$volume/Inlet.app"
ln -s /Applications "$volume/Applications"
cp "$source_app/Contents/Resources/Inlet.icns" "$volume/.VolumeIcon.icns"
SetFile -a C "$volume"
mkdir "$volume/.background"
"$stage/layout" "$volume"
detach_volume
hdiutil convert -quiet -format UDZO -o "$stage/Inlet.dmg" "$stage/writable.dmg"
hdiutil verify -quiet "$stage/Inlet.dmg"

# Check the compressed copy on a fresh, read-only mount.
mkdir -p "$volume"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" -readonly "$stage/Inlet.dmg"
[[ $(readlink "$volume/Applications") == /Applications && -s "$volume/.DS_Store" &&
   -s "$volume/.background/Inlet.tiff" && -s "$volume/.VolumeIcon.icns" ]]
codesign --verify --deep --strict "$volume/Inlet.app"
cmp "$source_app/Contents/MacOS/Inlet" "$volume/Inlet.app/Contents/MacOS/Inlet"
detach_volume
mv -n "$stage/Inlet.dmg" "$output"
[[ ! -e "$stage/Inlet.dmg" ]]
printf 'Verified %s\n' "$output"
