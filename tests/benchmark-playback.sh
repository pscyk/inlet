#!/bin/bash
# Measure bitmap redraws, not wall-clock performance, GPU work or battery usage.
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d "${TMPDIR:-/tmp}/inlet-playback.XXXXXXXX")
trap 'rm -rx "$temp"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$temp/native" "$temp/home/Library/Preferences"
cp ./*.blood "$temp/"
cp native/{Bridge.h,Media.h,Access.h,Access.m,Paint.m} tests/PlaybackFixture.m "$temp/native/"
# Leave the worktree package and its Blood store alone. Link only the real
# renderer, accessibility bridge, and offscreen fixture in the temporary package.
sed -i '' 's|^ *c_sources:.*|            c_sources: ["native/Paint.m", "native/Access.m", "native/PlaybackFixture.m"]|' "$temp/package.blood"
(
    cd "$temp"
    unset BLOOD_DB BLOOD_DAEMON
    "${BLOOD:-blood}" build -o playback
    export CFFIXED_USER_HOME="$temp/home" HOME="$temp/home"
    echo "Synthetic playback, 5 s warmup and 30 s measured per case"
    for updates in 0 1; do
        for pinned in 0 1; do
            PINNED=$pinned UPDATES=$updates ./playback
        done
    done
)
