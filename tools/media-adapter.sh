#!/bin/bash
# Build ungive/mediaremote-adapter v0.9.1 from its unmodified source. The
# adapter is bundled as a resource, not linked to the Blood executable.
set -euo pipefail
revision=ca788dc4375c50433e64c7891a8002eda2018a3d
sha256=bccf5d8b06592c55385f804e9a55b36d45feffdc801f7e4733f40a9e571d3e26
root=$(cd "$(dirname "$0")/.." && pwd)
cache="$root/.build/media-adapter/$revision"
archive="$cache/source.tar.gz"

if ! command -v cmake >/dev/null; then
    echo 'Building Inlet from source requires CMake to compile MediaRemoteAdapter.' >&2
    exit 1
fi

verify_archive() {
    local result
    result=$(shasum -a 256 < "$1")
    if [[ ${result%% *} != "$sha256" ]]; then
        echo "Unexpected SHA-256 for the MediaRemoteAdapter source at $1." >&2
        exit 1
    fi
}

mkdir -p "$cache/source"
if [[ ! -f "$archive" ]]; then
    download=$(mktemp "$cache/.download.XXXXXXXX")
    trap 'if [[ -f "$download" ]]; then rm "$download"; fi' EXIT
    curl -q --fail --silent --show-error --location --proto '=https' --retry 2 --max-time 90 \
        "https://codeload.github.com/ungive/mediaremote-adapter/tar.gz/$revision" -o "$download"
    verify_archive "$download"
    mv "$download" "$archive"
else
    verify_archive "$archive"
fi

# Restore the pinned source on each invocation while preserving CMake's object cache.
tar -xzf "$archive" -C "$cache/source" --strip-components 1
cmake -S "$cache/source" -B "$cache/build" -G 'Unix Makefiles' \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 >&2
cmake --build "$cache/build" --target MediaRemoteAdapter --parallel 4 >&2
printf '%s\n' "$cache"
