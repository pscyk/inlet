<div align="center">

<img src="docs/images/icon.png" width="112" height="112" alt="Inlet app icon" />

# Inlet

### Your Mac's notch, finally doing something cool.

A fast, deeply customizable Dynamic Island for Apple Silicon Macs — built natively in [Blood](https://github.com/anomalyco/blood) & AppKit.<br/>
**Zero Electron. Zero accounts. Zero telemetry.**

<p>
  <a href="https://github.com/pscyk/inlet/releases/tag/v0.2.0-rc.1">
    <img src="https://img.shields.io/badge/release-v0.2.0%20preview-FF995C?style=for-the-badge&labelColor=18181B" alt="v0.2.0 preview" />
  </a>
  <img src="https://img.shields.io/badge/macOS-15%2B%20·%20Apple%20Silicon-27272A?style=for-the-badge&labelColor=18181B" alt="macOS 15+ Apple Silicon" />
  <img src="https://img.shields.io/badge/native-Blood%20%26%20AppKit-27272A?style=for-the-badge&labelColor=18181B" alt="Built with Blood and AppKit" />
  <img src="https://img.shields.io/badge/privacy-100%25%20Local-27272A?style=for-the-badge&labelColor=18181B" alt="100% Local" />
</p>

<p>
  <a href="https://github.com/pscyk/inlet/releases/tag/v0.2.0-rc.1"><strong>Download Preview</strong></a>
  &nbsp;·&nbsp;
  <a href="#around-the-notch">Around the Notch</a>
  &nbsp;·&nbsp;
  <a href="#four-spaces-one-hover-away">Features</a>
  &nbsp;·&nbsp;
  <a href="#make-it-yours">Themes</a>
  &nbsp;·&nbsp;
  <a href="#feel-it-in-your-fingertips">Gestures</a>
  &nbsp;·&nbsp;
  <a href="#build-from-source">Build from Source</a>
</p>

<br/>

<img src="docs/images/hero-mac.png" width="100%" alt="Inlet expanded around the MacBook Pro notch over a dusk macOS desktop, showing the clock, upcoming Design review card, and Now Playing controls" />

</div>

<br/>

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>Fluid &amp; genuinely native</strong><br/>
      Written in Blood, AppKit, and Core Animation. No Chromium, no JS runtime — playback bars animate on their own compositor layer while the app sleeps.
    </td>
    <td width="50%" valign="top">
      <strong>Made for the notch (and beyond)</strong><br/>
      Hugs your MacBook's camera cutout with seamless concave shoulders, or lifts off into a sleek floating capsule on non-notched displays.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>Now Playing everywhere</strong><br/>
      Controls Apple Music, Spotify, and browser media like YouTube in Firefox — with dancing equalizer bars, track banners, and swipe-to-skip.
    </td>
    <td width="50%" valign="top">
      <strong>Timers that never forget</strong><br/>
      1–99 minute countdowns with live <code>−1</code>, <code>+1</code>, and <code>+5 min</code> nudges that survive sleep, quit, and relaunch.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>Quiet system HUDs</strong><br/>
      Volume, brightness, audio output switches, battery, Caps Lock, and 5-minute meeting cues peek cleanly beside the camera instead of taking over your screen.
    </td>
    <td width="50%" valign="top">
      <strong>Procedural landscapes &amp; themes</strong><br/>
      Four mountain-and-tide panoramas painted in code — <strong>Dusk</strong>, <strong>Lilac</strong>, <strong>Tide</strong>, and <strong>Stone</strong> — paired with six accents and portable JSON profiles.
    </td>
  </tr>
</table>

---

## Around the notch

Most of the day, Inlet stays completely out of your way. The moment music starts, a timer runs, or you nudge the volume, your MacBook's notch quietly comes alive.

<p align="center">
  <img src="docs/images/mac-notch-states.png" width="100%" alt="Four MacBook Pro notch states: Without Activity (Clean Notch and Idle at a Glance with date and battery) and With Activity (Now Playing with artwork and dancing bars, and Active Timer with circular arc and 18:10 countdown)" />
</p>

- **Without activity — choose your calm.** Keep it completely invisible (**Clean**), or tuck subtle wings beside the camera with **Date & Battery**, **Time & Weekday**, or **Power Percentage**.
- **With activity — alive at a glance.** When music plays, cover art sits on the left and five accent-matched bars dance on the right. When a timer runs, a radial ring and monospaced countdown hug the notch until time's up.

---

## Live banners & compact HUDs

Start a new song and Inlet unfurls a crisp banner underneath the notch — great when a track kicks off inside a buried browser tab. System alerts stay strictly beside the camera so they never get in your way.

<p align="center">
  <img src="docs/images/mac-live-activities.png" width="100%" alt="Inlet new track banner dropping below the MacBook notch, alongside compact notch HUDs for Volume (42%), Brightness (66%), Audio Output (Headphones), and a 5-minute meeting cue" />
</p>

Every alert category — **Volume**, **Brightness**, **Power & Low Battery**, **Audio Output**, **Caps Lock**, **New Track Banners**, **Timer Sound**, and **5-Minute Meeting Cues** — can be toggled independently in **Alerts**.

---

## No notch? No problem.

Plugged into a Studio Display, ultrawide monitor, iMac, or Mac mini? Inlet automatically transforms into a free-standing floating pill hovering 3 pt below the top edge — complete with inline volume and brightness sliders.

<p align="center">
  <img src="docs/images/mac-no-notch.png" width="100%" alt="Inlet on a non-notched macOS display showing a compact floating music pill, an inline 66% brightness slider capsule, and a floating track banner" />
</p>

---

## Four spaces, one hover away

Drift your cursor to the top center of the screen (or hit `⌃⌥I`) and Inlet expands into a tactile four-tab dashboard. In **Auto** mode, it smartly opens a running timer first, then active music, then Today.

<p align="center">
  <img src="docs/images/mac-tabs.png" width="100%" alt="All four expanded Inlet tabs inside MacBook notch frames: Today with dusk landscape, Now Playing with landscape music backdrop, Timer counting down 18:10, and Calendar with month grid" />
</p>

- **Today** — Live clock over your chosen procedural panorama, quick transport controls, and an optional **Next up** card when a meeting is within 24 hours.
- **Now Playing** — Full scrubber, system volume slider, dancing bars, and three backdrop styles: **Pure Black**, your **Landscape**, or the **Album Cover** (automatically falling back to your landscape when art is missing).
- **Timer** — Quick presets (`5m`, `10m`, `25m`, `45m`), 1–99 min fine-tuning, live `−1` / `+1` / `+5 min` adjustments, and an estimated finish time. Paused or running timers persist across sleep, quit, and relaunch. If you're pinned to another tab when it finishes, a compact **Time's up** pill appears in the battery slot instead of interrupting you.
- **Calendar** — Always-ready month grid (no permissions needed) plus an optional read-only 7-day agenda from a single Google Calendar synced via macOS Internet Accounts.

<details>
<summary><strong>How to connect your Google Calendar (read-only, no passwords)</strong></summary>

<br/>

1. Open **System Settings → Internet Accounts**, sign in to your Google account, and turn on **Calendars**.
2. In Inlet, open the **Calendar** tab, click **Choose account**, and enter the email address shown on your primary calendar. Inlet never asks for a password.
3. Click **Allow calendar access**. EventKit requires full access even for read-only apps; Inlet only reads events from that single matched calendar and never writes to it.

- Shows up to three ongoing or upcoming events over the next 7 days. Clicking a row opens that date in `calendar.google.com` with your account as a browser hint.
- Turn on **Alerts → Next event on Today and 5-minute alert** to see your next timed meeting on Today plus a discreet 4-second cue (`📅` + `5m`, no event title) beside the camera five minutes before it starts.
- Inlet matches your exact primary calendar on a Google/Gmail CalDAV source and never silently falls back to another calendar. See [Calendar data handling](docs/calendar.md) for privacy details and optional one-time local snapshots.

</details>

---

## Make it yours

Right-click the island anywhere to open **Settings** — every tweak takes effect instantaneously.

<p align="center">
  <img src="docs/images/mac-themes.png" width="100%" alt="Inlet Appearance settings alongside all four procedurally drawn landscapes: Dusk with Apricot, Lilac with Iris, Tide with Sky, and Stone with Mint" />
</p>

| Section | What you can customize |
| --- | --- |
| **Appearance** | 4 procedural landscapes (`Dusk`, `Lilac`, `Tide`, `Stone`), 3 music backdrops (`Black`, `Scene`, `Cover`), 6 accent colors, 4 idle layouts (`Date`, `Time`, `Clean`, `Power`), and notched vs. main display targeting. |
| **Behavior** | Hover speed (`Fast`, `Med`, `Slow`, or `Click` only), auto-close delay, default tab, scroll-for-volume, tab swipes, closed-island swipe-to-skip, trackpad haptics, and transitions (respects macOS Reduce Motion). |
| **Alerts** | Independent switches for volume, brightness, power, audio output, Caps Lock, track banners, timer chime, and upcoming meeting reminders. |
| **General** | Launch at login, one-click JSON profile import/export, double-confirm reset, and opt-in `⌃⌥I` global shortcut. |

**Try a built-in profile** via **General → Import…** (export yours first to keep your setup):

| Profile | Vibe |
| --- | --- |
| [**Dusk**](profiles/Dusk.json) | Warm Apricot sunset defaults — balanced and expressive. |
| [**Tide**](profiles/Tide.json) | Deep teal waters, Sky accent, clock & weekday idle wings, landscape player backdrop, relaxed hover delays. |
| [**Quiet**](profiles/Quiet.json) | Click-only, Clean invisible notch, Stone & Silver palette, reduced motion, minimal alerts. |

See the [settings reference](docs/settings.md) for the complete 19-key JSON schema.

---

## Feel it in your fingertips

Inlet lives quietly at the top of your display with **no Dock icon**. Right-click the island anytime for Settings (and **Quit Inlet** at the bottom right).

| Gesture | What happens |
| --- | --- |
| **Hover or click** | Expand the island (`Auto` opens a running timer first, then active music, then Today). |
| **Horizontal swipe** | Glide smoothly between Today, Now Playing, Timer, and Calendar. |
| **Swipe closed island** | Skip tracks without even opening the panel — swipe left for next, right for previous *(opt-in in Behavior)*. |
| **Scroll vertically** | Adjust system volume directly on the compact island or Player *(toggleable in Behavior)*. |
| **Click the pin** | Keep the island open while you work in other apps. |
| **Click the black center** | Collapse immediately around the camera. |
| **Option-click** (`⌥`-click) | Pin the island and enter full keyboard navigation mode. |

> [!TIP]
> **Keyboard navigation:** Turn on **General → Open and pin Inlet with `⌃⌥I`** to summon Inlet from anywhere (off by default so it never steals an existing shortcut). Once focused, press `1`–`4` to jump tabs, `⌘,` for Settings, `Tab` / `Shift-Tab` / arrows to move focus (or nudge the scrubber by `±10s` and volume by `±5%`), `Return`/`Space` to activate, and `Esc` to close.

---

## Quick install

Requires **macOS 15 or later** on **Apple Silicon**.

1. Download the latest DMG from [**Releases**](https://github.com/pscyk/inlet/releases/tag/v0.2.0-rc.1) (quit any earlier copy of Inlet first).
2. Open the disk image and drag **Inlet** into **Applications**.
3. Eject the image and launch **Inlet** from Applications.

> [!NOTE]
> The **0.2.0 preview** is ad hoc signed for local testing. Downloaded copies may be blocked by Gatekeeper until a Developer ID signed and notarized release is published.

---

## Privacy & under the hood

Inlet has **no account, no analytics, no remote servers, and no background updater**. Preferences and timer state live solely in macOS user defaults. Exported JSON profiles contain only your 19 appearance and behavior settings — never permissions, login items, calendar IDs, event titles, or track history.

<details>
<summary><strong>Media sessions, permissions &amp; technical notes</strong></summary>

<br/>

- **Now Playing** reads the active macOS media session (including YouTube in Firefox and other browsers that publish session metadata) to show title, artist, state, progress, and cover art. The animated bars indicate playback without ever recording audio, and Inlet never inspects browser tabs or history. Playback actions and seeking depend on what each player supports.
- Bundles [MediaRemote Adapter 0.9.1](https://github.com/ungive/mediaremote-adapter/tree/ca788dc4375c50433e64c7891a8002eda2018a3d) under its BSD 3-Clause license (included in app resources). It uses the system Perl executable and a private macOS media API; future macOS updates may affect support.
- When the system session is unavailable, Apple Music and Spotify can still report tracks locally (their fallback controls may request Automation access); other players use best-effort system media keys. No browser extension is needed.
- **Brightness alerts** use an optional private display API. Fixed-volume output devices may not expose adjustable volume. Inlet does not suppress native macOS overlays, run on the lock screen, or mirror third-party Live Activities.
- **Calendar access** is strictly read-only and revocable anytime in **System Settings → Privacy & Security → Calendars**.

</details>

---

## Build from source

Install **Xcode Command Line Tools**, **CMake**, and [**Blood 0.0.22**](https://github.com/anomalyco/blood/releases/tag/v0.0.22) with its matching standard library (verify `blood --version`), then run:

```sh
make verify
open .build/Inlet.app
```

The first build downloads and SHA-256 verifies the pinned MediaRemote Adapter source archive (cached locally for subsequent builds). End users installing a DMG do not need Blood or CMake.

<details>
<summary><strong>More build targets, benchmarks &amp; architecture source map</strong></summary>

<br/>

### Make targets

| Command | Purpose |
| --- | --- |
| `make app` | Build just the local ad hoc `.build/Inlet.app` bundle. |
| `make verify` | Run Blood unit tests, 8 native Objective-C test suites, lint, strict Clang checks, local packaging, 30 preview renders, and signature verification. |
| `make smoke` | Briefly exercise the live panel on your desktop with synthetic media and sensor state. |
| `make dmg` | Build and verify a drag-to-Applications installer at `.build/Inlet.dmg` (pass `DMG=.build/Inlet-next.dmg` to preserve an existing image). |
| `make benchmark` | Run four 30-second offscreen playback redraw scenarios (see [docs/qa.md](docs/qa.md) for measured results — 1 bitmap redraw over 30s of steady compact playback vs. 333 in 0.1.2). |
| `make installer-test DMG=.build/QA.dmg` | Mount a fresh DMG, copy to a path with spaces, eject, and rerun package checks. |

Local builds are ad hoc signed for development. Follow [the distribution guide](docs/release.md) to prepare a Developer ID signed and notarized download.

### Source map

Blood drives the entry point, state machine, layout, drawing, interaction, settings, and transitions. The Objective-C files in `native/` bridge to AppKit, Core Animation, system services, and VoiceOver/accessibility.

| Files | Role |
| --- | --- |
| `main.blood`, `model.blood`, `events.blood` | Event loop, countdown, alerts, gestures, and actions |
| `timer.blood`, `glance.blood`, `quick.blood`, `interaction.blood` | Timer recovery, calendar cues, shortcuts, and click handling |
| `island.blood`, `controls.blood`, `today.blood`, `pages.blood` | Silhouette geometry, compact activities, tabs, controls, and hit testing |
| `landscape.blood` | Procedurally drawn mountain-and-tide scenery, cached on launch/theme switch |
| `preferences.blood`, `settings.blood` | Option schema, defaults, and live Settings UI |
| `bridge.blood`, `native/` | Foreign function interface and macOS AppKit/system adapters |
| `model_tests.blood`, `tests/` | Behavioral, playback, calendar, accessibility, and packaging regression tests |

</details>

---

<p align="center">
  <sub>Inlet is an independent open-source implementation with original artwork. Unaffiliated with Apple or Alcove.</sub>
</p>
