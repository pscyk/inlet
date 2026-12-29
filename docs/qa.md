# Inlet 0.2.0 preview verification

Tested on an Apple Silicon Mac running macOS 26.4.1 with Blood 0.0.22. This report covers the local ad hoc build. Public distribution still needs a Developer ID signed and notarized build.

The published `v0.2.0-rc.1` image predates the review fixes for idle player selection, calendar reminders, tip persistence and accessibility. Its original test run covered 37 Blood tests. The following results describe the updated source.

## Automated checks

| Check | Result |
| --- | --- |
| Blood unit tests | 41 passed on the reviewed source, including tip dismissal during expansion, timer acknowledgement and out-of-order meeting reminders |
| Eight native suites | Passed. Preferences, playback and volume adapters, Calendar, animation, accessibility, relaunch, timer storage and shortcuts |
| Build and static checks | Blood check and lint, strict Clang, plist validation and shell syntax passed |
| Render checks | 30 synthetic previews decoded. Checks cover notched and floating shapes, controls, compact indicators, meeting card, first-use hint and pinned completion |
| DMG | Verified signature and checksum, Finder layout, icon positions, both background resolutions, Applications shortcut, app copy to a new path with spaces, and launch in preview mode after eject |
| Runtime | Launching an isolated copy twice left a single instance. A paused timer retained its remaining time across quit and relaunch. Reset restored its initial length. Closing Settings returned to the prior tab. |

The suites use doubles for global shortcut registration, media control commands, audio writes, permission changes and login registration. They use local synthetic data for calendar identity, schedule filtering and reminders. They do not issue commands to a real player or change system volume. The album-art bars indicate playback and do not sample audio.

## Playback workload

Run `make benchmark`. It advances a synthetic clock through five warm-up seconds and 30 measured seconds, exercising the real Blood event loop, paint commands and accessibility registration with a mock host. The baseline is the 0.1.2 render loop, measured using equivalent fixtures before the layer change.

| Case | 0.1.2 bitmap redraws | 0.2.0 bitmap redraws |
| --- | ---: | ---: |
| Compact with steady metadata | 333 | 1 |
| Pinned Player with steady metadata | 334 | 26 |
| Compact with one metadata update per second | 336 | 30 |
| Pinned Player with one update per second | 337 | 30 |

All four candidate cases kept five animated layers. This measures redraw scheduling. The fixture excludes the live compositor, audio and display hardware, real media processes and physical user input. Battery life and whole-system CPU use require separate measurements.

## Remaining release checks

1. Follow [the signing and distribution guide](release.md) using the exact commit intended for release. Validate the notarized download from a separate machine with Gatekeeper enabled.
2. Test Apple Silicon on macOS 15 and a second physical display. Include display hot-plugging, sleep, wake, fullscreen apps and a change of time zone during a running timer.
3. Exercise actual keyboard shortcut conflicts, VoiceOver, Reduce Motion, real trackpad swipes and fixed-volume devices. Test live Music, Spotify and browser transport and seek operations.
4. Check login registration, calendar authorization and revocation, account switching, a five-minute event boundary and a calendar resync on the signed build.
5. Recheck the private brightness and media integrations after OS changes. Normal quit and SIGTERM clean up the media helper. A hard kill may leave it running until its next write.
