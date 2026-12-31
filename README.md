<p align="center">
  <img src="assets/icon.png" width="140" alt="RotateMate icon">
</p>

<h1 align="center">RotateMate</h1>

<p align="center">
  A macOS menu bar utility for display management:<br>
  rotation, resolution and refresh rate, main display, mirroring, layout presets, sleep prevention.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black.svg" alt="macOS 13+">
  <img src="https://img.shields.io/badge/dependencies-none-brightgreen.svg" alt="No dependencies">
  <img src="https://img.shields.io/badge/binary-universal-lightgrey.svg" alt="Universal binary">
</p>

<p align="center">
  <a href="README.zh-CN.md">中文说明</a>
</p>

---

<p align="center">
  <img src="assets/settings.png" width="460" alt="RotateMate settings window">
</p>

## Overview

macOS provides no command-line or scripting interface for display rotation, and no mechanism for saving a
multi-display arrangement. These operations are only available through the multi-level
**System Settings → Displays** interface, which is cumbersome in workflows that require frequent switching,
such as reading or coding in portrait orientation, or presenting a screen to others.

RotateMate consolidates these operations into three entry points — menu bar, global hotkey and command line —
with **⌃⌥⌘R** as the default hotkey.

## Features

- **Angle cycling** — the global hotkey cycles through user-selected angles only; unselected angles are never applied (e.g. selecting 0° and 90° restricts switching to landscape and portrait)
- **Settings window** — centralized control of target display, cycle angles, hotkey recording, launch at login and sleep prevention
- **Resolution and refresh rate** — lists all display modes provided by the system, including HiDPI scaled variants, labelled with their actual scale factor
- **Main display switching** — moves the menu bar and Dock to a specified display
- **Mirror / extend** — toggles the mirroring relationship between the external display and the main display
- **Position preservation** — a resolution change keeps the display in its existing position relative to the main display
- **Layout presets** — save and restore the rotation and arrangement of multiple displays
- **Sleep prevention** — inhibits system sleep, optionally keeping the display awake; offers an optional timed prompt and a prompt after wake; a coffee-cup badge is shown on the menu bar icon while active
- **No third-party dependencies** — implemented in Swift against system frameworks only, with no additional runtime components
- **Bilingual interface** — follows the system language (Chinese / English)
- **Scripting support** — every feature has a command-line entry point; status queries support JSON output

## Performance Reference

Test environment: M4 MacBook Air, 4K external display (3840×2160), macOS 27.2.1.

| Operation | Measured result |
| --- | --- |
| Single rotation | 0.34 – 0.43 s |
| Restore a two-display layout | 0.31 s |
| Switch main display | 0.9 – 1.35 s |
| Mirror on / off | ~0.5 s |
| Resolution change | no perceptible delay observed |
| Resolution and scaling after rotation | preserved (1920×1080 @ 60 Hz, 2× scaling) |
| Consecutive rotations | 6 in sequence, no failures |
| Idle CPU usage | 0.00% over 20 s of continuous sampling |
| Resident memory | approximately 75 MB (3 threads) |

These measurements come from a single environment and are provided for reference only; they do not constitute
a performance guarantee for other hardware combinations.

## Requirements

- macOS 13 Ventura or later (developed and tested on macOS 27.2)
- Apple Silicon or Intel Mac; CI release builds are universal binaries, local builds include the architectures supported by the current toolchain
- Rotation requires an external display that supports the feature; built-in displays of Apple Silicon laptops are not supported by the system

## Installation

**Download a release**

Download `RotateMate-1.3.0.zip` from [Releases](../../releases), extract it, and move `RotateMate.app` into
`/Applications`. The application is ad-hoc signed and not notarized; on first launch, use the right-click
menu and select **Open**.

**Build from source**

```bash
git clone https://github.com/ancecn/RotateMate.git
cd RotateMate
./build.sh --install
```

Xcode Command Line Tools are required (`xcode-select --install`). See [Development](#development).

## Usage

### Menu bar

```
External 4K · Landscape 0°
────────────────────────
Landscape         0°   ✓
Portrait left     90°
Upside down      180°
Portrait right   270°
────────────────────────
Cycle (0° → 90°)            ⌃⌥⌘R
Prevent system sleep
────────────────────────
Target display            ▸
Make main display         ▸
Mirror / extend
Resolution                ▸
Layout                    ▸
────────────────────────
Settings…                   ⌘,
About RotateMate 1.3.0
Quit                        ⌘Q
```

### Settings window

The settings window contains three groups:

- **Rotation** — target display selection, cycle angle checkboxes, and global hotkey recording (click the button, press the new key combination; Esc cancels)
- **Startup & power** — launch at login, prevent system sleep, keep the display awake, timed prompt, wake prompt
- **Displays** — resolution, main display, mirroring, layout presets

Regarding cycle angles: the hotkey cycles only through the checked angles. With only 0° and 90° checked,
switching is restricted to landscape and portrait and never enters the upside-down state.

Regarding the sleep indicator: while sleep prevention is active, a coffee-cup badge (matching the semantics
of the system's `caffeinate`) is shown next to the rotation arrow in the menu bar icon. The badge reflects
whether the `caffeinate` process is actually running. Command-line `sleep on/off` and the menu bar process
synchronize through a distributed notification, so the icon updates in real time.

<p align="center"><img src="assets/icon-states.png" width="420" alt="Sleep prevention badge, both states"></p>

### Timed and wake prompts

A sleep guard left running for hours is easy to forget, and it keeps consuming power in situations where
battery life is the priority. Two optional reminders are available:

- **Timed prompt** — when enabled, a duration can be set (1–1440 minutes, default 120). When it elapses, a prompt
  appears with a 10-second countdown; with no choice in that window the guard keeps running and the clock restarts.
  Choosing "Stop blocking sleep" restores the system sleep policy. When the option is disabled, no prompt appears.
- **Wake prompt** — when enabled, a prompt appears after the Mac wakes from sleep while the guard is still running,
  with the same options and countdown. Closing and reopening the lid, or any other sleep/wake cycle, triggers it.

<p align="center"><img src="assets/prompt.png" width="420" alt="Timed prompt window"></p>

In the prompt, "Stop blocking sleep" is the default button (Enter) and "Keep it on" maps to Esc; when the countdown
expires the prompt is treated as "keep it on". Both reminders require the menu bar app to be running, since a
command-line process exits immediately and cannot host a window. A guard started with `RotateMate sleep on` is
covered as well: its start time is recorded in
`~/Library/Application Support/RotateMate/caffeinate.started`.

### Command line

```bash
RotateMate toggle                 # cycle to the next selected angle (external display by default)
RotateMate set 90                 # set a specific angle (0 / 90 / 180 / 270)
RotateMate next                   # rotate 90° clockwise
RotateMate angles 0,180           # set the angles participating in the cycle
RotateMate status                 # print orientation, resolution and position of each display
RotateMate json                   # print status as JSON for scripting
RotateMate mode list              # list supported resolutions and refresh rates
RotateMate mode 2560x1440@60      # switch resolution and refresh rate
RotateMate main external          # make the external display the main display
RotateMate mirror on              # enable mirroring
RotateMate layout save            # save the current layout (restore with layout restore)
RotateMate hotkey ctrl+opt+cmd+r  # set the global hotkey
RotateMate sleep on               # prevent system sleep
RotateMate sleep off              # restore the system sleep policy
RotateMate login on               # enable launch at login
RotateMate prefs                  # open the settings window
```

```console
$ RotateMate status
Built-in Retina Display [main] | Landscape 0° | 1470×956 @60Hz (2.0x) | position(0,0) | id=1
External 4K | Landscape 0° | 1920×1080 @60Hz (2.0x) | position(-1920,0) | id=3
Cycle: 0/90  Shortcut: ⌃⌥⌘R
Sleep guard: off  Login item: on
```

The target display argument accepts `external` (default), `internal`, a display ID, or a fragment of the
display name:

```bash
RotateMate toggle "External 4K"
RotateMate set 180 3
```

`--allow-internal` lifts the built-in display restriction; it is only applicable to Intel MacBooks where the
system supports built-in rotation.

## Implementation

macOS exposes an interface for reading the rotation angle (`CGDisplayRotation`) but no public interface for
setting it. This implementation combines two layers:

1. **CoreGraphics (public)** — enumerate displays and display modes, compute the target origin (preserving the
   relative position to the main display), and commit changes through the
   `CGBeginDisplayConfiguration` / `CGCompleteDisplayConfiguration` transaction.
2. **SkyLight (private symbol)** — `SLSSetDisplayRotation(displayID, degrees)` sets the rotation angle.

Both calls occur within the *same* display configuration transaction, avoiding intermediate states; the
transaction commits only when the complete configuration is valid. Layout restoration uses the same
mechanism: all rotation and origin changes are committed in a single transaction.

Resolution, main-display and mirroring features use only public CoreGraphics calls
(`CGConfigureDisplayWithDisplayMode`, `CGConfigureDisplayOrigin`, `CGConfigureDisplayMirrorOfDisplay`).

Resolution switching includes three additional safeguards, each derived from issues observed on real hardware:

- The new origin is committed in the same transaction as the display mode; otherwise the system rearranges the display to the right of the main display.
- After committing, the actual mode is read back and compared field by field. When a scaled mode exceeds the link's capacity, the system may substitute a lower-density mode with the same logical size; on detecting a substitution, the application rolls back to the previous mode and reports an error.
- Every failure path explicitly calls `CGCancelDisplayConfiguration`. An uncancelled transaction causes subsequent display configuration requests to fail with error code 1014 until the display sleeps or is reconnected.

In addition, a sleeping display returns no mode list and rejects configuration requests, so the relevant
operations wake the display first.

Sleep prevention reuses the system's `/usr/bin/caffeinate` rather than implementing a custom power assertion:
in menu bar mode its lifetime is bound to the main process and it is released automatically when the
application exits; in command-line mode it is tracked via a PID file, survives terminal closure, and leaves
no residue after a reboot.

**Risk note**: this implementation depends on one private symbol. The symbol has been present across multiple
macOS releases, but Apple may change it in a future version. If that occurs, the application reports an
explicit error ("This macOS version doesn't expose the rotation API") rather than failing silently; adapting
requires approximately a single symbol-name replacement.

### Comparison with existing approaches

`displayplacer` was evaluated early in development. On macOS 27 it produced corrupted output parameters
(`degree:574235237`, `res:1819242530x578380649`), returned a failure status even when the rotation had taken
effect, and added roughly 10 seconds of delay per invocation; its exit codes were unreliable.

The AppleScript UI-scripting approach requires Accessibility permission, takes several seconds per operation,
and is prone to breaking when the System Settings interface is redesigned.

## Limitations

1. **Built-in displays cannot be rotated on Apple Silicon.** The system does not support this; forcing the operation may leave the panel in a state requiring a reboot. The application rejects such requests outright.
2. **Dependence on one private symbol.** See the risk note under Implementation.
3. **Layout presets record rotation and position only, not resolution.** Resolution is adjusted separately in the settings window.
4. **Scaled modes exceeding the panel's physical pixel count may be rejected by the system.** For example, 3360×1890 on a 4K panel requires a 6720-pixel-wide buffer, which some link bandwidths cannot carry; the application then reports an explicit error and keeps the previous mode.
5. **Not notarized.** Builds are ad-hoc signed; the first launch requires right-click → Open.
6. **Hotplug.** A reconnected display may receive a new ID; layout presets fall back to name matching. If both change, reselect the target display in the menu.
7. **The timed and wake prompts require the menu bar app.** With only `sleep on` from the command line and no menu bar process running, no prompt appears.

## Development

```
RotateMate.swift         all source code (CLI, settings window and menu bar share one binary)
tools/make_icon.swift    application icon drawing code (no hand-designed binary assets)
build.sh                 universal build, icon generation and packaging
rotatemate.sh            command-line wrapper script
```

```bash
./build.sh              # build RotateMate.app
./build.sh --install    # build and replace /Applications/RotateMate.app
./build.sh --package    # build and produce dist/RotateMate-<version>.zip
swift tools/make_icon.swift preview   # render four icon candidates to /tmp for comparison
```

Debug helpers (none require screen recording permission):

```bash
RotateMate.app/Contents/MacOS/RotateMate selftest          # check status item, menu, hotkey and settings window
RotateMate.app/Contents/MacOS/RotateMate render-ui ui.png  # render the settings window offscreen
RotateMate.app/Contents/MacOS/RotateMate menu-dump --click 8  # simulate clicking resolution submenu item 9
RotateMate.app/Contents/MacOS/RotateMate render-icon icon.png  # render both menu bar icon states (light/dark background)
RotateMate.app/Contents/MacOS/RotateMate render-prompt prompt.png  # render the prompt window offscreen
RotateMate.app/Contents/MacOS/RotateMate prompt-test autooff --answer disable  # show the prompt, answer it automatically
```

The following environment variables exist for verification and screenshots; normal use does not require them:
`RM_AUTO_OFF_SECONDS` (override the timed prompt interval in seconds), `RM_PROMPT_AUTO=keep|disable` (answer the
prompt automatically), `RM_WAKE_TEST_DELAY` (simulate one wake-from-sleep cycle), `RM_DEBUG_LOG` (write the
scheduling trace to a file), `RM_DEMO_DISPLAY_NAME` (replace the external display name when rendering screenshots).

## AI-assisted development

This project was built with AI programming, disclosed here with thanks.

The Swift source, build scripts, icon-drawing code and all documentation were written by **Doubao**,
ByteDance's AI assistant. Requirements, design decisions, on-hardware verification and maintenance are by
[@ancecn](https://github.com/ancecn). Every feature was tested on a physical Mac before release — including
the bugs only real hardware exposes (a sleeping display rejecting every configuration, macOS silently
substituting scaled modes).

A full human–AI collaboration: the human judges and accepts, the AI implements and verifies. If you are
considering your first open-source project, let this repo show that the barrier is lower than it looks.

## Acknowledgements

If you reference this project's implementation ideas (the SkyLight rotation call, origin computation, or the
mode verification procedure), a mention in your project documentation is appreciated. This is a request at
the level of community convention, not a license condition: the MIT license governs copying and distribution
of code, not the referencing of ideas.

This project also benefits from prior community work: `displayplacer` and the community discussions
surrounding `SLSSetDisplayRotation` provided valuable reference points.

## License

[MIT](LICENSE), Copyright (c) 2026 ancecn. Use, modification and distribution (including commercial use) are
permitted, provided the copyright notice and license text are retained.
