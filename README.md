# Inset

A floating browser and terminal for macOS that stays out of the way until you need it.
Press **⌘⇧Space** and it slides in; press it again (or **Esc**) and it's gone. Your tabs and
shell sessions keep running in the background.

<p align="center"><img src="Packaging/AppIcon-1024.png" width="128" alt="Inset icon"></p>

- **Browser** — Inset's own interface on the system WebKit engine: tabs (horizontal, vertical,
  compact or hidden), pinned tabs, private tabs, bookmarks, history, downloads, find in page,
  page zoom, website permissions, session restore and local search suggestions. It never opens
  Safari or Chrome.
- **Terminal** — Inset's own xterm-compatible emulator on a real PTY running your login shell:
  256-colour and true-colour, alternate screen (vim, htop, less), mouse reporting, bracketed paste,
  IME, search, split panes and multiple sessions. It never opens Terminal.app.
- **Panel** — hidden, collapsed to a small pill, or expanded; docked to any edge or floating;
  global shortcut, optional screen-edge activation, menu bar icon (removable).

Light mode is white and silver with orange; dark mode is dark navy with light blue and green.
Both follow the system by default and every part of the look can be changed.

| New tab (light) | New tab (dark) | Terminal | Browser |
|---|---|---|---|
| ![](docs/screenshots/newtab-light.jpg) | ![](docs/screenshots/newtab-dark.jpg) | ![](docs/screenshots/terminal-dark.jpg) | ![](docs/screenshots/browser-light.jpg) |

| Split panes | Command palette | Terminal (light) | Browser (dark) |
|---|---|---|---|
| ![](docs/screenshots/split-dark.jpg) | ![](docs/screenshots/palette-dark.jpg) | ![](docs/screenshots/terminal-light.jpg) | ![](docs/screenshots/browser-dark.jpg) |

![Settings](docs/screenshots/settings-dark.jpg)

*Screenshots are captured automatically by CI from the real app running on a macOS runner.*

---

## Install

You don't need Xcode or any developer tools.

### Recommended: one line in Terminal

Open **Terminal** (⌘Space, type *Terminal*) and paste:

```sh
curl -fsSL https://github.com/eetwasherealongtimeago-wq/inset/releases/latest/download/install.sh | bash
```

It downloads the latest release, puts **Inset** in your Applications folder and opens it — with
**no "unidentified developer" warning**. Then press **⌘⇧Space**.

Inset checks GitHub for a newer release about once a day (Settings → Advanced; nothing about you is
sent) and shows a quiet note on the new tab page. **Update** opens a terminal tab in the panel that
shows the exact command, asks *Update now? [y/N]*, and on **y** runs the installer: Inset closes,
updates and reopens with your tabs and settings. Running the one-liner yourself does the same.

To uninstall: `curl -fsSL …/install.sh | bash -s -- --uninstall` (add `--purge` to also delete settings).

<details>
<summary>Why this works without paying Apple</summary>

macOS shows the "can't be opened / unidentified developer" warning only for apps that carry the
*quarantine* flag, which web browsers attach to downloads. Apps without a paid Developer ID can't
get rid of the warning by themselves, but `curl` doesn't add the flag, and the installer clears it
just in case. The app is still code-signed (ad-hoc) and the installer verifies that signature before
installing. Nothing is installed outside the Applications folder and nothing needs your password.
</details>

### Alternative: the disk image

Download **Inset.dmg** from the [Releases page](https://github.com/eetwasherealongtimeago-wq/inset/releases/latest),
open it and drag Inset into Applications. Because the DMG came through a browser, macOS will warn
the first time. Either:

- paste `xattr -dr com.apple.quarantine /Applications/Inset.app && open /Applications/Inset.app` into Terminal, or
- open Inset, click **Done**, then **System Settings → Privacy & Security → Open Anyway**
  (on macOS 13–14 you can right-click Inset → **Open** instead).

The DMG's **Read Me First** file repeats these steps.

![Installer window](docs/screenshots/dmg.jpg)
 Requires **macOS 13 Ventura or later**;
release builds are universal (Apple Silicon and Intel).

---

## Using Inset

| | Default shortcut |
|---|---|
| Show / hide Inset (from anywhere) | **⌘⇧Space** |
| Hide | Esc (⇧Esc from inside the terminal) |
| Collapse to the small pill | ⌘M |
| Browser / Terminal / switch | ⌘1 / ⌘2 / ⌘\\ |
| Command palette | ⇧⌘P |
| Focus mode | ⌃⌘F |
| Always on top | ⌥⌘P |
| Settings | ⌘, |
| New tab or session / close | ⌘T / ⌘W |
| Reopen closed tab · private tab | ⇧⌘T · ⇧⌘N |
| Next / previous tab | ⌃Tab / ⌃⇧Tab · go to tab 1–9: ⌥⌘1…9 |
| Address bar | ⌘L (↑/↓ through suggestions, → accepts the inline completion, ⌘Return opens in a new tab) |
| Back / forward / reload | ⌘[ / ⌘] / ⌘R |
| Find (page or terminal) | ⌘F |
| Bookmark · bookmarks · history · downloads | ⌘D · ⌥⌘B · ⌘Y · ⌥⌘L |
| Split terminal right / down · next pane | ⌘D / ⇧⌘D · ⌘] |
| Clear terminal scrollback | ⌘K |

**Every** Inset shortcut can be changed, disabled, reset, exported and imported in
**Settings → Keyboard Shortcuts**, with conflict detection. Browser and terminal shortcuts are
context-sensitive (⌘T is a tab in the browser and a session in the terminal). Shell control keys
(⌃C, ⌃D, ⌃R…) are never intercepted.

More:

- **Search field tricks.** Type a keyword and a space to use another engine (`w glass` searches
  Wikipedia, `g`, `gh`, `d`…). Suggestions come from your history, bookmarks, open tabs and recent
  searches, all on this Mac. Search-engine suggestions over the network are **off** by default.
- **Panel.** Drag the empty part of the tab bar or the rail to move it; drop it against a screen
  edge to dock it there; double-click to re-dock. Drag its inner edges to resize.
- **Collapsed pill.** Click it to expand (the panel grows out of it), drag it along the edge.
  A dot appears when a terminal has new output or a download is running.
- **When Inset loses focus** it can hide (default), collapse, fade, or stay — Settings → Panel.
- **Menu bar icon.** Click it for Show / Hide / Open Browser / Open Terminal / Settings / Quit /
  Force Quit. It can be removed; Inset stays reachable through its shortcut. If you remove the
  icon *and* the shortcut, Inset turns the icon back on so you can never lock yourself out.
- **Launching Inset again** from Finder or Spotlight shows the running copy (there is only ever one).

---

## Look and feel

The background is a layered material: base colour → slowly drifting, deforming colour blobs →
soft lighting → matte frosted glass → fine grain → the interface. It is most visible on the new
tab page, which is otherwise just a centred search field. Websites are never covered by effects.

Each blob has a **radial opacity profile**. By default the centre is mostly transparent, opacity
builds through the middle, peaks in the outer region and fades smoothly at the edge — so you see
diffused light rather than solid circles. When two blobs drift close together they **merge like liquid**: a neck of
colour grows between them and their colours blend, the way droplets of water join (toggle and
merge distance in Settings → Appearance → Animated Background, next to **Movement Speed**). Settings → Appearance has a visual profile editor
(drag points, add and remove them, type exact values), per-blob colour/size/position/opacity,
shape and motion controls, and independent glass opacity, blur, matte, frost, saturation,
brightness, vibrancy, grain, reflection, borders, corners and shadows — separately for light and
dark appearance, with per-region overrides (new tab page, toolbar, tab bar, search field,
terminal, rail, settings, collapsed pill).

Built-in presets: **Inset** (default), **Graphite**, **Frost**, **Midnight**, **Silver**,
**Aurora**, **Solid** and **Clear**. You can save, duplicate, rename, delete, export and import
your own.

## Background editor

**Settings → Background → Open Editor** (or *Edit Background…* in the command palette) opens a
full editor window. Changes show in the panel as you make them.

- **Layers** — Photo, **Video** (muted, looping, paused while the panel is hidden), **Shape**
  (rectangle, ellipse, polygon, star; solid or gradient fill, outline, glow), **Text** (font, weight,
  size, colour, alignment, spacing, shadow), Gradient (linear, radial, angular), Color, Blobs (the
  liquid blobs), Grain and Frosted Glass. Reorder by dragging, hide, lock, rename, duplicate.
- **Canvas** — the panel at its real proportions. Click a shape or text to select it, drag to move
  (snaps to the centre; Shift locks the axis), drag the corner handle to resize and the round handle
  to rotate (Shift for 15° steps). Drop pictures or videos onto it. Zoom from 25% to 200%.
- **Inspector** — opacity, blend mode, blur, hue, position, scale, rotation, plus everything specific
  to the layer (photo adjustments and tint, video speed and colour, gradient stops, blob colours…).
- **Keyframes** — click the ◆ next to a value to animate it. The **timeline** shows every layer's
  keys; drag them to retime, pick an easing (linear, ease in/out, hold) or type an exact value. The
  timeline loops, plays back and forth, or plays once, 1–120 seconds long.
- **Motion presets** — Drift, Slow Zoom, Pan, Rotate, Sway, Breathe or Color Cycle, on their own or
  on top of keyframes.
- **Interactive** — a layer can react to the pointer: **Parallax** (give layers different strengths
  for depth), **Follow**, **Tilt** in 3D, or **Spotlight** (only shows around the pointer).
- Undo / redo (⌘Z / ⇧⌘Z), separate backgrounds for light and dark mode, a library, and **export /
  import** as one file with the pictures and videos included.

Animation and pointer effects only run while the background is on screen, at the frame rate your
performance settings allow.

![Background editor](docs/screenshots/editor-dark.jpg)

## Actions

**Settings → Actions** lets you make your own commands from blocks that run one after another, and
give them a shortcut (inside Inset or from any app), a place in the command palette, or the menu bar.

| Category | Blocks |
|---|---|
| Browser | Open Website (new / current / private tab), Search the Web, Reload, Go Back, Close Tab |
| Terminal | Run Command (optionally wait until it finishes), Type in Terminal, New Session (in a folder), Stop Running Command, Clear |
| Inset | Show / Hide / Collapse, Switch to Browser or Terminal, Focus Mode, Light/Dark, Apply Theme Preset, Apply Background |
| Mac | Open App, Open File or Folder, Copy Text, Show Message |
| Flow | Wait, Ask for Text, **Repeat** (blocks inside), **If / Otherwise** (blocks inside), Run Another Action, Stop |

Text fields understand `{input}` (from Ask for Text), `{clipboard}`, `{url}`, `{title}`, `{date}` and
`{time}`; inside commands these values are shell-quoted automatically. Start from a template, drag
blocks to reorder them, and export / import actions. Imported actions show you every command and
website they will open before their first run, and never take over a shortcut by themselves.

Your actions are shown as a list — click one to open it in its own full-width editor screen. Turn on
**Run in Background** for an action and it does its work without opening or focusing the panel:
commands still run and tabs still open, but whatever you're looking at is left undisturbed. It applies
however the action is triggered (shortcut, command palette or menu bar).

![Actions editor](docs/screenshots/blocks-light.jpg)

## Macros & Typing

**Settings → Macros & Typing** (right below Keyboard Shortcuts):

- **Macro recorder** — click *Record New Macro*, wait for the countdown, type in any app, then press
  **⌥⌘.** (or click Stop in the small floating bar). Play it back from its shortcut (in any app or only
  in Inset), the command palette, or an Actions block, at 0.25–4× speed, with recorded or even timing,
  repeated up to 100 times. Only the keyboard is recorded.
- **Auto typer** — paste or write text and Inset types it into the frontmost app at the speed you
  choose (10–200 wpm). Each key's timing comes from the keyboard layout you pick (QWERTY, Colemak,
  Dvorak, QWERTZ, AZERTY): alternating hands is quicker than one hand, the same finger twice is
  slowest, longer reaches, Shift and the number row take longer, and common letter pairs are fast.
  *Natural* rhythm adds pauses between words, after punctuation and between paragraphs. Start it with
  *Type Now* (after a countdown), its own shortcut, the palette, or an Actions block.
- **⌥⌘.** stops recording, playback or typing at any time (changeable).

Macros are a list too — click one to open its editor on its own screen, with the permissions, auto
typer and stop shortcut staying on the main page.

Permissions are two switches at the top of the page: **Record Keystrokes** (Input Monitoring) and
**Type and Play Back** (Accessibility). Turning one on brings up macOS's own confirmation; approve
Inset there and the switch flips on by itself. macOS requires this one-time approval for any app —
nothing can grant it silently. The installer signs Inset with a certificate it creates on your Mac
(kept in its own keychain under `~/Library/Application Support/Inset/Signing`), so the approval
survives updates.

![Macros](docs/screenshots/macros-dark.jpg)

The **show/hide animation** can be Slide, Grow, Fade, Drop or None (Settings → Panel → Animation).

## Battery and performance

Inset is a background utility and is built to cost nothing while you aren't looking at it.

- **Hidden or collapsed:** no rendering at all. The background renderer is paused (not just
  covered), title polling stops, and edge activation only listens for mouse movement if you've
  turned it on. Shells and downloads keep running.
- **Background animation:** one GPU pass (Metal) at reduced resolution; it animates only while the
  new tab page (or the terminal, if it shows through) is on screen, and is otherwise a still image.
  **Balanced** (default) runs it at 30 FPS on power, 15 FPS on battery, and stops entirely in Low
  Power Mode or when the Mac is hot. **Battery Saver**, **High Quality** and **Custom** modes exist.
- **Tabs:** new tabs don't create a web view until you visit something; restored tabs load when
  opened; inactive tabs are suspended after a while and under memory pressure (never while playing
  media or using the camera/microphone).
- **Terminal:** output is read in large batches off the main thread; the view redraws at most once
  per display refresh.
- macOS **Reduce Motion** is respected.

## Privacy and security

- No telemetry, no accounts, no analytics. Logs stay in Console.app.
- The only request Inset makes on its own is the daily update check to `api.github.com` (turn it
  off in Settings → Advanced).
- History, bookmarks, searches and settings are JSON files in `~/Library/Application Support/Inset/`.
- Private tabs use a separate, non-persistent website data store and aren't recorded.
- Websites can't reach the terminal: Inset registers no URL schemes and exposes no scripting
  bridge to web content; non-web links (mailto:, app links) are only handed to macOS when clicked.
- TLS validation is WebKit's and is never bypassed. Downloads are never opened automatically.
- Camera and microphone access is asked per site (remembered only if you tick the box).

**Why Inset isn't sandboxed:** a real terminal has to run any program you type, which the App
Sandbox forbids. So Inset is distributed outside the Mac App Store — signed with Developer ID and
notarized when those credentials are available (see below), otherwise ad-hoc signed and installed
with the script above.

---

## Building from source

Everything is a Swift package; Xcode is optional (it can open `Package.swift`).

```sh
xcode-select --install            # once: Apple's free Command Line Tools
swift test                        # unit tests (also run on Linux)
scripts/build_app.sh              # → dist/Inset.app (Apple Silicon, ad-hoc signed)
ARCHS="arm64 x86_64" scripts/build_app.sh   # universal binary
scripts/make_dmg.sh               # → dist/Inset-<version>.dmg (uses create-dmg if installed)
python3 scripts/generate_icon.py  # regenerate icons (Pillow + NumPy)
```

Deployment target: **macOS 13.0**. Toolchain: Swift 5.9+ (CI uses the Xcode 16 toolchain on
macOS 15, Apple Silicon).

### Cloud builds and releases

Every push runs `.github/workflows/build.yml`:

1. core unit tests on Linux and macOS,
2. builds the app on an Apple Silicon macOS runner,
3. launches the **real app** in each state (new tab, browser, terminal, split panes, settings,
   command palette, collapsed) in light and dark mode and captures screenshots,
4. packages the DMG, screenshots the installer window,
5. installs and uninstalls the built app with `install.sh` as a test,
6. uploads `Inset.app.zip`, the DMG and the screenshots as artifacts.

Pushing a tag like `v1.0.1`, or running the workflow manually with **release** ticked, builds a
universal binary and publishes a GitHub Release with `Inset.dmg`, `Inset.app.zip` and `install.sh`
(the one-line installer always fetches the latest release).

### Signing and notarization (optional)

With an [Apple Developer Program](https://developer.apple.com/programs/) membership, add these
repository secrets and every build is Developer ID signed, notarized and stapled, so the DMG opens
with a plain double-click:

| Secret | What it is |
|---|---|
| `MACOS_CERT_P12` | *Developer ID Application* certificate exported as .p12, base64-encoded |
| `MACOS_CERT_PASSWORD` | the .p12 password |
| `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD` | for `notarytool` (app-specific password) |

Locally: `SIGN_IDENTITY="Developer ID Application: …" scripts/build_app.sh` and
`NOTARY_PROFILE=<keychain profile> scripts/make_dmg.sh`.

---

## Project layout

```
Package.swift
Sources/CPTY/                C shim: forkpty, window size, process info (async-signal-safe)
Sources/InsetCore/           Platform-independent engine (Foundation only, tested on Linux)
  Terminal/                  VT/xterm emulator, key encoding, PTY process
  Browser/                   address resolution, library, search assistance
  Config/                    the whole settings model (tolerant JSON, per-category reset)
  Appearance/                blob motion/shape/opacity-profile maths, CPU reference renderer, presets
  Shortcuts/                 actions, scopes, defaults, conflict detection
Sources/Inset/               The macOS app
  App/                       lifecycle, menus, status item, demo mode for CI
  Panel/                     floating panel, collapsed pill, screen-edge activation
  Appearance/                design tokens, Metal ambient renderer (+ shader), thumbnails
  Interface/                 root layout, section rail, tab strip, command palette, components
  Browser/                   WebKit tabs, toolbar, new tab page, suggestions, library, downloads
  Terminal/                  terminal view/renderer, sessions, split panes, colour schemes
  Settings/                  settings window, all pages, gradient editor, shortcut recorder
  Shortcuts/                 Carbon global hotkeys, layout-aware key names
  Performance/               power-source / low-power / thermal monitoring
  Persistence/               settings and session stores
Tests/InsetCoreTests/        emulator, PTY, key encoding, search, config, ambient maths, shortcuts
Packaging/                   Info.plist, entitlements, AppIcon.icns, Branding/ (SVG masters, variants)
scripts/                     build_app.sh, make_dmg.sh, notarize.sh, generate_icon.py, …
install.sh                   the one-line installer / updater / uninstaller
```

No third-party dependencies: AppKit, SwiftUI, WebKit, Metal, Carbon (hotkeys), IOKit (power
state) and ServiceManagement (launch at login).
