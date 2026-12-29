#!/bin/sh
set -eu
cd "$(dirname "$0")"
temp=$(mktemp -d "${TMPDIR:-/tmp}/inlet-tests.XXXXXXXX")
cleanup() {
    if [ -f "$temp/access" ]; then unlink "$temp/access"; fi
    if [ -f "$temp/relaunch" ]; then unlink "$temp/relaunch"; fi
    if [ -f "$temp/preferences" ]; then unlink "$temp/preferences"; fi
    if [ -f "$temp/wave" ]; then unlink "$temp/wave"; fi
    if [ -f "$temp/calendar" ]; then unlink "$temp/calendar"; fi
    if [ -f "$temp/timer" ]; then unlink "$temp/timer"; fi
    if [ -f "$temp/shortcut" ]; then unlink "$temp/shortcut"; fi
    if [ -f "$temp/media" ]; then unlink "$temp/media"; fi
    rmdir "$temp/home/Library/Preferences" "$temp/home/Library" "$temp/home" "$temp"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$temp/home/Library/Preferences"
clang -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=15.0 \
    -framework AppKit -framework UniformTypeIdentifiers \
    PreferencesTests.m -o "$temp/preferences"
CFFIXED_USER_HOME="$temp/home" "$temp/preferences"
clang -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=15.0 \
    -framework AppKit -framework CoreServices -framework ApplicationServices -framework CoreAudio -framework IOKit \
    MediaTests.m -o "$temp/media"
CFFIXED_USER_HOME="$temp/home" "$temp/media"
clang -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=15.0 -framework AppKit -framework EventKit CalendarTests.m -o "$temp/calendar"
CFFIXED_USER_HOME="$temp/home" "$temp/calendar"
clang -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=15.0 -framework AppKit -framework CoreGraphics \
    -framework QuartzCore WaveTests.m ../native/Access.m -o "$temp/wave"
CFFIXED_USER_HOME="$temp/home" "$temp/wave"
clang -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=15.0 -framework AppKit \
    -I../native AccessTests.m ../native/Access.m -o "$temp/access"
CFFIXED_USER_HOME="$temp/home" "$temp/access"
clang -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=15.0 \
    -framework AppKit -framework ServiceManagement -framework UniformTypeIdentifiers \
    RelaunchTests.m -o "$temp/relaunch"
domain="Inlet.TestRelaunch.$(uuidgen)"
for phase in first again reset; do
    CFFIXED_USER_HOME="$temp/home" "$temp/relaunch" "$domain" "$phase"
done
clang -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=15.0 -framework Foundation TimerTests.m -o "$temp/timer"
CFFIXED_USER_HOME="$temp/home" "$temp/timer"
clang -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=15.0 -framework AppKit -framework Carbon ShortcutTests.m -o "$temp/shortcut"
CFFIXED_USER_HOME="$temp/home" "$temp/shortcut"
