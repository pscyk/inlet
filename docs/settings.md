# Settings reference

Right-click the island, select **General**, then **Export**. Edit a copy of the file or start with a profile in `profiles/`. Importing a valid file replaces all 19 portable settings immediately. Invalid files leave the previous state intact.

Version 2 files have exactly two top-level fields. The integer `version` is 2. Version 1 exports from 0.1.0 also import, with a black music backdrop. The object `settings` contains all the keys below with integer values. The maximum size is 64 KiB. Extra fields, boolean values, decimal numbers and unknown versions are rejected.

Defaults are zero for every field. Use **Reset defaults** and then **Confirm reset** within four seconds to restore them. Login preferences and macOS permissions are managed separately.

## Appearance and interaction

| Key | Choices in numeric order, starting at 0 |
| --- | --- |
| `accent` | Apricot, Rose, Iris, Sky, Mint, Silver |
| `landscape` | Dusk, Lilac, Tide, Stone |
| `musicBackdrop` | Pure black, selected landscape, album cover with a landscape fallback |
| `idle` | Day and battery, time and weekday, minimal, power percentage |
| `hover` | 140 ms, 320 ms, 650 ms, click only |
| `collapseDelay` | 320 ms, 750 ms, 1800 ms. The settings panel allows at least 900 ms. |
| `defaultPage` | Auto, Today, Player, Timer, Calendar |
| `screen` | Prefer a notched display, always use the primary display |

## Switches

Each switch accepts 0 or 1. Set it to 1 for the following effect.

| Key | Effect |
| --- | --- |
| `reduceMotion` | Skip animations and hold the playback bars still. |
| `disableScroll` | Prevent scrolling over Inlet from changing system volume. |
| `disableSwipe` | Use the tab buttons instead of horizontal swipes. |
| `disableHaptics` | Skip trackpad feedback. |
| `hideVolume` | Hide automatic volume and mute alerts. |
| `hideBrightness` | Hide brightness alerts. |
| `hidePower` | Hide power connection and low battery alerts. |
| `hideCapsLock` | Hide Caps Lock alerts. |
| `hideTracks` | Hide new track banners. The player and compact indicator still work. |
| `hideDevices` | Hide audio output change alerts. |
| `muteTimer` | Keep the timer completion visual and skip the chime. |

## This Mac only

Three features stay off until you enable them in Inlet. They are excluded from the 19 portable preferences. Imports leave their state alone. Reset defaults switches them off.

- **General → Open and pin Inlet with ⌃⌥I** registers Control-Option-I. It uses the physical I key on an ANSI keyboard. Use Option-click if the combination conflicts with accessibility or another app.
- **Behavior → Swipe closed island to skip tracks** lets one horizontal swipe skip a single track while the current player is shown.
- **Alerts → Next event on Today and 5-minute alert** allows the event title to appear on Today. The compact cue never contains the title.

The running or paused countdown, selected calendar, first-use hint and macOS login registration also stay out of profiles. Resetting the appearance or controls does not disconnect the calendar, remove a login item or stop your timer.

## Included profiles

- [Dusk](../profiles/Dusk.json) restores all portable defaults.
- [Quiet](../profiles/Quiet.json) opens only by click, minimizes the idle island and disables animations, volume scrolling, haptics and most banners. Power warnings and timer sounds are retained.
- [Tide](../profiles/Tide.json) uses a blue-green landscape, sky accent, weekday and clock, and longer hover and dismissal delays.
