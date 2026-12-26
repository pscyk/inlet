# Inlet

A customizable Dynamic Island for Apple Silicon Macs. Hover at the top of your display to see the time, control playback, start a timer or check today's calendar. Move away and the panel folds around the camera. On a display without a notch, it becomes a floating pill.

**0.1.0 preview** · macOS 15 or later · Apple Silicon · English interface

<p>
  <img alt="Inlet showing the clock and playback controls over a dusk landscape" width="460" src="docs/images/today.png">
  <img alt="Tide landscape with a running timer" width="460" src="docs/images/scene-2.png">
</p>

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

Select a timer preset, adjust the duration with the minus and plus buttons and start it. The timer includes sleep time. Quitting Inlet ends the timer. The circular arrow resets it.

## Make it yours

<img alt="Appearance preferences with landscape, color, idle and display selectors" width="460" src="docs/images/settings.png">

- **Appearance** provides four landscapes, six accent colors, four idle layouts and a choice of the notched or main display.
- **Behavior** controls the opening gesture and delay, closing delay, default tab, swipes, volume scrolling, haptics and motion. The system Reduce Motion preference takes priority.
- **Alerts** controls volume, brightness, power, audio devices, Caps Lock, new track banners and timer sounds separately.
- **General** imports and exports preferences, resets defaults with a second confirmation and lets you opt in to opening at login after moving Inlet to Applications.

Changes take effect immediately. Try the [Quiet](profiles/Quiet.json), [Tide](profiles/Tide.json) or [Dusk](profiles/Dusk.json) profiles with **General → Import**. Export first to keep your previous choices. See the [settings reference](docs/settings.md) for the full JSON format.

## Data and permissions

Inlet has no account, analytics, remote service or update agent. Settings stay in macOS user defaults. Exported profiles contain only appearance and behavior choices. They cannot grant permissions, register login items, or include event and track details.

- The month grid works without connecting Calendar. **Connect Calendar** asks macOS for full calendar access because EventKit requires that level to read events. Inlet only reads today's remaining events and displays up to three. Revoke access in System Settings → Privacy & Security → Calendars.
- Music and Spotify can announce track changes locally. When you use a player control, macOS may request Automation access for that player. Permission enables position queries, seeking and available local Music artwork. Without it, a new track or playback change may be needed before information appears. Spotify uses fallback artwork. There is no network artwork fetch.
- Other apps receive best-effort system playback keys when Music and Spotify are unavailable. macOS may restrict these keys. Other apps do not provide track details to Inlet. The animated bars indicate playback and do not record or analyze audio.
- Brightness alerts rely on an optional private display API. Unsupported output devices may have no adjustable system volume. System overlays may still appear alongside Inlet. It does not suppress macOS controls, operate on the lock screen or mirror third-party Live Activities.

## Build from source

Install Xcode Command Line Tools and [Blood 0.0.22](https://github.com/anomalyco/blood/releases/tag/v0.0.22) with its matching standard library. Make sure `blood --version` resolves to that version. Run these commands inside a feature worktree.

```sh
make verify
open build/Inlet.app
```

`make verify` runs the Blood tests, isolated native settings tests, checks, lint, strict native compilation, release build, local packaging, preview rendering and signature verification. `make app` builds just the local app. `make smoke` briefly exercises the actual panel on your desktop without issuing playback or volume commands.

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
