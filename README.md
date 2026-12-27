<p align="center">
  <img src="assets/icon.png" width="140" alt="RotateMate icon">
</p>

<h1 align="center">RotateMate</h1>

<p align="center">
  A menu bar utility for the display chores macOS buries three levels deep:<br>
  rotate, switch resolution, pick the main screen, mirror, save an arrangement, keep the Mac awake.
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

## Why this exists

macOS has no command-line interface for rotating a display, and no way to save a multi-monitor arrangement
at all. The only route is **System Settings → Displays**, three clicks deep, and it interrupts whatever you
were reading.

Vertical monitors, coding in portrait, showing a document to someone across the desk — people flip their
external display all day long. This turns that into **⌃⌥⌘R**.

## Features

- **One keystroke** — global hotkey cycles through the angles *you* picked, e.g. only 0° and 90°
- **Settings window** — target display, rotation cycle, hotkey recorder, launch at login, sleep guard
- **Resolution & refresh rate** — every mode the display supports, HiDPI variants labelled with their real scale
- **Main display switch** — move the menu bar and Dock without dragging that tiny white bar
- **Mirror / extend** — one click for meeting-room projection
- **Nothing moves when you rescale** — a resolution change keeps the display on the same side of the main screen
- **Layout presets** — save the whole arrangement, restore it after re-plugging a dock
- **Sleep guard** — block system sleep during long exports, optionally keep the screen lit; a coffee-cup badge appears on the menu bar icon while it is on
- **Zero dependencies** — pure Swift against system frameworks, no Homebrew, no helper daemon
- **Bilingual UI** — Chinese on Chinese systems, English everywhere else
- **Scriptable** — every action has a CLI counterpart with JSON output

## Performance

Measured on an M4 MacBook Air with a 4K external display (3840×2160), macOS 27.2.1:

| Action | Result |
| --- | --- |
| One rotation | 0.34 – 0.43 s |
| Restore a two-display layout | 0.31 s |
| Switch main display | 0.9 – 1.35 s |
| Mirror / unmirror | ~0.5 s |
| Resolution change | immediate |
| Resolution & HiDPI after rotation | preserved (1920×1080 @ 60 Hz, 2× scaling) |
| Rapid consecutive rotations | 6 toggles back to back, no failures |
| Idle CPU | 0.00% over 20 s of sampling |
| Resident memory | about 75 MB, 3 threads |

These are numbers from one machine, not a guarantee.

## Requirements

- macOS 13 Ventura or later (developed and tested on macOS 27.2)
- Apple Silicon or Intel Mac — CI release builds are universal; a local build covers whatever your
  toolchain supports
- One external display that supports rotation — most do; a laptop's built-in panel does not on Apple Silicon

## Install

**Download a release**

Grab `RotateMate-1.2.0.zip` from [Releases](../../releases), unzip, drag `RotateMate.app` into
`/Applications`. The app is ad-hoc signed, so on first launch use right-click → **Open**.

**Build from source**

```bash
git clone https://github.com/ancecn/RotateMate.git
cd RotateMate
./build.sh --install
```

Requires Xcode Command Line Tools (`xcode-select --install`). See [Development](#development).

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
About RotateMate 1.2.0
Quit                        ⌘Q
```

### Settings

The window has three groups. **Rotation** picks the target display, which angles take part in the cycle,
and the global shortcut (click the button, press the new combination, Esc cancels). **Startup & power**
controls launch at login and the sleep guard. **Displays** exposes resolution, main display, mirroring and
layout presets.

The cycle angles matter: with only `0°` and `90°` checked, the hotkey flips between landscape and portrait
and never lands on upside-down by accident.

While the sleep guard is on, a small coffee cup (the caffeinate metaphor) sits next to the rotation arrow in
the menu bar. `sleep on/off` from the command line updates the icon live — the two processes stay in sync
through a distributed notification.

<p align="center"><img src="assets/icon-states.png" width="420" alt="Sleep guard badge, both states"></p>

### Command line

```bash
RotateMate toggle                 # next angle in your cycle (external display by default)
RotateMate set 90                 # 0 / 90 / 180 / 270
RotateMate next                   # rotate 90° clockwise
RotateMate angles 0,180           # rebuild the cycle
RotateMate status                 # every display: orientation, resolution, position
RotateMate json                   # machine-readable, for scripts and bars
RotateMate mode list              # supported resolutions and refresh rates
RotateMate mode 2560x1440@60      # switch, HiDPI variant preferred when rate is omitted
RotateMate main external          # move the menu bar to the external display
RotateMate mirror on              # mirror onto the main display
RotateMate layout save            # then later: layout restore
RotateMate hotkey ctrl+opt+cmd+r  # change the global shortcut from a script
RotateMate sleep on               # block system sleep during a long job
RotateMate sleep off              # give the sleep policy back
RotateMate login on               # launch at login
RotateMate prefs                  # open the settings window
```

```console
$ RotateMate status
Built-in Retina Display [main] | Landscape 0° | 1470×956 @60Hz (2.0x) | position(0,0) | id=1
External 4K | Landscape 0° | 1920×1080 @60Hz (2.0x) | position(-1920,0) | id=3
Cycle: 0/90  Shortcut: ⌃⌥⌘R
Sleep guard: off  Login item: on
```

Target selection accepts `external` (default), `internal`, a display id, or a fragment of the display name:

```bash
RotateMate toggle "External 4K"
RotateMate set 180 3
```

`--allow-internal` unlocks rotating the built-in display for Intel MacBooks, where macOS does support it.

## How it works

macOS exposes reading rotation (`CGDisplayRotation`) but not setting it. RotateMate combines two layers:

1. **CoreGraphics (public)** — enumerate displays, list modes, compute the target origin so the display
   keeps its left/right relationship with the main screen, and commit the change through
   `CGBeginDisplayConfiguration` / `CGCompleteDisplayConfiguration`.
2. **SkyLight (private)** — `SLSSetDisplayRotation(displayID, degrees)` sets the actual orientation.

Both calls happen inside the *same* display configuration transaction, so the display flips once instead of
flashing through an intermediate state, and the transaction only commits if the whole configuration is valid.
Layout restore uses the same trick: every rotation and origin goes into one transaction.

Resolution, main-display and mirroring features use only public CoreGraphics calls
(`CGConfigureDisplayWithDisplayMode`, `CGConfigureDisplayOrigin`, `CGConfigureDisplayMirrorOfDisplay`).

A resolution change goes through three extra steps, all of them learned the hard way on real hardware:
the new origin is committed in the *same* transaction (otherwise macOS drops the display on the right of the
main screen), the resulting mode is read back and compared against the request (macOS silently swaps in a
lower-density mode with the same point size when a scaled mode is too large for the link), and every failed
path calls `CGCancelDisplayConfiguration` — a transaction left open makes every later display request fail
with code 1014 until the display sleeps or is re-plugged. A sleeping display enumerates no modes and rejects
every configuration, so the app wakes it first.

The sleep guard does not invent its own power assertion: it runs the system's `/usr/bin/caffeinate`, tied to
the app's lifetime in menu bar mode and tracked by PID in CLI mode, so nothing is left behind after a reboot.

The tradeoff is honest: one private symbol. It has been present for many macOS releases, but Apple can rename
it. If that happens the app reports *"This macOS version doesn't expose the rotation API"* instead of failing
silently, and the project can adapt in one line.

### Why not an existing tool?

`displayplacer` was the starting point during development. On macOS 27 it emitted corrupted arguments
(`degree:574235237`, `res:1819242530x578380649`) and returned a failure status while the screen *did* rotate —
the exit code could not be trusted, and each call stalled for 10 seconds.

AppleScript UI scripting is the other alternative: it needs Accessibility permission, takes seconds per
rotation, and breaks whenever System Settings is redesigned.

## Limitations

1. **Built-in displays can't be rotated on Apple Silicon.** macOS does not support it; forcing it can leave
   the panel in a state that needs a reboot. RotateMate refuses instead of trying.
2. **One private symbol** is used — see above.
3. **Layout presets store rotation and position, not resolution.** A preset restores where and how each display
   is arranged; resolution is a per-display setting you can change from the same window.
4. **Scaled modes above the panel's pixel count can be refused.** 3360×1890 on a 4K panel needs a 6720-pixel
   buffer; on some links macOS rejects it. RotateMate then reports the failure and keeps the previous mode
   instead of leaving a half-applied state.
5. **Not notarized.** Builds are ad-hoc signed, so Gatekeeper asks for a right-click Open the first time.
6. **Hotplug** — if a display comes back with a new id, the preset falls back to matching by name; if both
   change, pick the target again from the menu.

## Development

```
RotateMate.swift         all the source: CLI, settings window and menu bar share one binary
tools/make_icon.swift    draws the app icon from code, no binary assets to design by hand
build.sh                 universal build, icon generation, packaging
rotatemate.sh            thin wrapper for scripting
```

```bash
./build.sh              # build RotateMate.app
./build.sh --install    # build and replace /Applications/RotateMate.app
./build.sh --package    # build and produce dist/RotateMate-<version>.zip
swift tools/make_icon.swift preview   # render four icon candidates to /tmp for comparison
```

Debug helpers (no screen recording permission needed):

```bash
RotateMate.app/Contents/MacOS/RotateMate selftest          # status item, menu, hotkey, settings window
RotateMate.app/Contents/MacOS/RotateMate render-ui ui.png  # draw the settings window offscreen
RotateMate.app/Contents/MacOS/RotateMate menu-dump --click 8  # replay "click item 9" without a mouse
RotateMate.app/Contents/MacOS/RotateMate render-icon icon.png  # render both icon states on light/dark bars
```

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

If you borrow an implementation idea from this project — the SkyLight rotation call, the origin maths, the
mode verification loop — a mention in your README is appreciated. Asking for it is all this project does:
the MIT license covers code, not ideas.

It also stands on the shoulders of other people's debugging: `displayplacer` and the `SLSSetDisplayRotation`
discussions in the community mapped this territory first.

## License

[MIT](LICENSE), Copyright (c) 2026 ancecn. Use it, fork it, ship it — keep the copyright notice and the
license text, that is the whole requirement.
