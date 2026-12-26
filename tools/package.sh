#!/bin/bash
# Package an existing Blood executable. The destination may be an earlier Inlet build.
set -euo pipefail
if [[ $# != 2 || ! -x "$1" || ! -f "$1" || "$2" != *.app ]]; then
    echo "Usage: $0 EXECUTABLE OUTPUT.app" >&2
    exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$(dirname "$2")"
parent=$(cd "$(dirname "$2")" && pwd)
target="$parent/$(basename "$2")"
if [[ -L "$target" ]] || { [[ -e "$target" ]] &&
    [[ $(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true) != in.cyks.Inlet ]]; }; then
    echo "Refusing to overwrite $target" >&2
    exit 1
fi
stage=$(mktemp -d "$parent/.inlet.XXXXXXXX")
cleanup() {
    if [[ -d "$stage/previous.app" && ! -e "$target" ]]; then
        mv "$stage/previous.app" "$target" || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
app="$stage/Inlet.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/Inlet.iconset"
install -m 755 "$1" "$app/Contents/MacOS/Inlet"
install -m 644 "$root/Info.plist" "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"
xcrun clang -fobjc-arc -O2 -framework AppKit "$root/tools/icon.m" -o "$stage/icon"
"$stage/icon" "$stage/Inlet.iconset"
iconutil -c icns "$stage/Inlet.iconset" -o "$app/Contents/Resources/Inlet.icns"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"

if [[ -d "$target" ]]; then
    mv "$target" "$stage/previous.app"
fi
mv "$app" "$target"
printf 'Built %s\n' "$target"
