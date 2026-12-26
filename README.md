# Inlet

A customizable Dynamic Island for Apple Silicon Macs. Hover at the top of your display to see the time, control playback, start a timer or check your next meetings. Move away and the panel folds around the camera. On a display without a notch, it becomes a floating pill.

**0.1.2 preview** · macOS 15 or later · Apple Silicon · English interface

<p>
  <img alt="Inlet showing the clock and playback controls over a dusk landscape" width="460" src="docs/images/today.png">
  <img alt="Inlet playback controls with a black background and animated bars" width="460" src="docs/images/now-playing.png">
</p>

## Install from a DMG

1. Quit any running copy of Inlet.
2. Open the disk image and drag **Inlet** onto **Applications**.
3. Eject the image. Open **Inlet** from Applications.

This preview is ad hoc signed for local testing. Downloaded copies may be blocked by Gatekeeper until a Developer ID signed, notarized release is available.

## Use the island

Open Inlet.app. It lives at the top of the screen and has no Dock icon. **Right-click the island** to open Settings. Quit Inlet is always at the bottom right of Settings.

| Gesture | Result |
| --- | --- |
| Hover or click | Expand the island. Auto opens a running timer first, then active music, then Today. |
| Select the sun, note, timer or calendar | Open that tab. A horizontal swipe also switches tabs. |
| Click the pin | Keep the panel open while working in another app. |
| Click the black center of the header | Collapse immediately. |
| Scroll vertically on the compact island or Player | Adjust system volume. Disable this in Behavior if needed. |
| Option-click | Pin the panel and enter keyboard mode. Move between buttons with Tab, Shift-Tab or arrows. Press Return or Space to select. Escape closes the panel. |

Volume, brightness, audio output, battery, Caps Lock and timer alerts stay beside the notch. A newly playing title briefly expands below it with the track and artist. Browsers can also report videos as tracks. Disable these banners in **Alerts** while keeping the compact indicator and manual playback controls.

Select a timer preset, adjust the duration with the minus and plus buttons and start it. The timer includes sleep time. Quitting Inlet ends the timer. The circular arrow resets it.

## Calendar

<img alt="Choosing a calendar in Inlet" width="460" src="docs/images/calendar.png">

1. In **System Settings → Internet Accounts**, sign in to the Google account you want and enable Calendars.
2. In Inlet, open **Calendar → Choose account** and enter the email address shown on your primary calendar. Inlet never asks for a password.
3. Select **Allow calendar access**. EventKit requires full access even to read events. Inlet only requests events from the single matching calendar. It never writes to a calendar.

The panel displays up to three ongoing or upcoming events over seven calendar days. The arrow opens today's calendar in your browser. Selecting a row opens its date with the selected account as a browser hint. Check the active browser account if you use several Google logins.

Inlet matches the primary address to an exact calendar title on a Google or Gmail CalDAV source, then saves the calendar and source IDs on this Mac. A missing match, a custom account description or a changed ID may require reconnecting. Inlet never falls back to another calendar. Use the account name in the panel to change or disconnect it.

## Make it yours

<img alt="Appearance preferences with landscape, color, idle and display selectors" width="460" src="docs/images/settings.png">

- **Appearance** provides four landscapes, three music backdrops, six accent colors, four idle layouts and a choice of the notched or main display.
- **Behavior** controls the opening gesture and delay, closing delay, default tab, swipes, volume scrolling, haptics and motion. The system Reduce Motion preference takes priority.
- **Alerts** controls volume, brightness, power, audio devices, Caps Lock, new track banners and timer sounds separately.
- **General** imports and exports preferences, resets defaults with a second confirmation and lets you opt in to opening at login after moving Inlet to Applications.

Changes take effect immediately. Try the [Quiet](profiles/Quiet.json), [Tide](profiles/Tide.json) or [Dusk](profiles/Dusk.json) profiles with **General → Import**. Export first to keep your previous choices. See the [settings reference](docs/settings.md) for the full JSON format.

## Data and permissions

Inlet has no account, analytics, remote service or update agent. Settings stay in macOS user defaults. Exported profiles contain only appearance and behavior choices. They cannot grant permissions, register login items, or include event and track details.

- The month grid works without permission. Account details, calendar IDs and event data are excluded from preference exports. Event titles and times remain in memory. Revoke access in System Settings → Privacy & Security → Calendars. [Calendar data handling](docs/calendar.md) also covers optional one-time local snapshots.
- **Now Playing** reads the current macOS media session, including YouTube in Firefox and other browsers that publish metadata. The app uses the title, artist, playback state, position and cover supplied by that session. The artwork or player icon stays on the left and the animated bars stay on the right. Both the banner and player default to pure black. Choose **Appearance → Music backdrop** to use your landscape or the cover as a background. Cover mode uses your landscape when artwork is missing. The animated bars indicate playback without recording audio. Inlet does not inspect browser tabs or history. Playback actions and seeking depend on what the player supports.
- The app bundles [MediaRemote Adapter 0.9.1](https://github.com/ungive/mediaremote-adapter/tree/ca788dc4375c50433e64c7891a8002eda2018a3d) under its BSD 3-Clause license. It uses the system Perl executable and a private macOS media API. An OS update may affect support. The full license is included in the app resources.
- When the system session is unavailable, Music and Spotify can announce tracks locally. Their fallback controls may request Automation access. Other players have best-effort system media keys. No separate player extension is required.
- Brightness alerts rely on an optional private display API. Unsupported output devices may have no adjustable system volume. System overlays may still appear alongside Inlet. It does not suppress macOS controls, operate on the lock screen or mirror third-party Live Activities.

## Build from source

Install Xcode Command Line Tools, CMake and [Blood 0.0.22](https://github.com/anomalyco/blood/releases/tag/v0.0.22) with its matching standard library. Make sure `blood --version` resolves to that version. Run these commands inside a feature worktree.

```sh
make verify
open .build/Inlet.app
```

The first package build fetches the pinned media adapter source archive and checks its SHA-256 digest before compiling. Subsequent builds reuse the local archive. Users installing the DMG do not need CMake or Blood.

`make dmg` creates a drag-to-Applications installer at `.build/Inlet.dmg` and verifies it on a fresh read-only mount. Use `make dmg DMG=.build/Inlet-next.dmg` to keep a previous image.

`make verify` runs the Blood tests, isolated native settings and playback tests, checks, lint, strict native compilation, release build, local packaging, preview rendering and signature verification. `make app` builds just the local app. `make smoke` briefly exercises the actual panel on your desktop without issuing playback or volume commands.

The local build is ad hoc signed for development. Follow [the distribution guide](docs/release.md) to prepare a Developer ID signed, notarized download. No publishing or notarization happens during a local build.

## Source map

The entry point, state machine, layout, drawing commands, settings, interaction and animations are written in Blood. The Objective-C files in `native/` bridge AppKit, system services and the accessibility tree. There is no browser or JavaScript runtime.

| Files | Role |
| --- | --- |
| `main.blood`, `model.blood`, `events.blood` | Event loop, countdown, alerts, gestures and actions |
| `island.blood`, `controls.blood`, `today.blood`, `pages.blood` | Geometry, compact activities, tabs, control drawing and hit testing |
| `landscape.blood` | Procedurally drawn scenery, cached at launch and on theme changes |
| `preferences.blood`, `settings.blood` | Option schema, defaults and settings UI |
| `bridge.blood`, `native/` | Foreign function interface and macOS adapters |
| `model_tests.blood`, `tests/` | Behavioral and preference regression checks |

Inlet is an independent implementation with original artwork. It is unaffiliated with Apple or Alcove.
