<div align="center">

# HyperTrack — Your Trackpad. Supercharged.

**A spacious, expressive control surface is already beneath your fingers.**
Turn its edges into system controls and its center into a canvas for gestures.

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-111827?logo=apple&logoColor=white)](#requirements)
[![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white)](#requirements)
[![Universal Binary](https://img.shields.io/badge/Universal-arm64%20%2B%20x86__64-5B5BD6)](#installation)
[![License: MIT](https://img.shields.io/badge/License-MIT-2E8B57)](LICENSE)
[![100% Offline](https://img.shields.io/badge/Privacy-100%25%20Offline-087E8B)](#private-by-design)

</div>

---

## A new layer for your trackpad

HyperTrack brings quick controls and expressive gestures to the trackpad you
already use. Hold a trigger key, touch the surface, and let each region do its
part. No extra hardware, account, or cloud service required.

### One surface. Five purposeful zones.

```text
┌──────────────────────────────────────────────────────────────┐
│          TOP EDGE · DYNAMIC NOTCH SHELF · QUICK ACTIONS      │
├──────────────┬─────────────────────────────┬─────────────────┤
│              │                             │                 │
│  LEFT EDGE   │        CENTER CANVAS        │   RIGHT EDGE    │
│  Brightness  │        Gesture Ink          │     Volume      │
│              │     Draw a letter or shape  │                 │
├──────────────┴─────────────────────────────┴─────────────────┤
│            BOTTOM EDGE · MEDIA TIMELINE / PLAY               │
└──────────────────────────────────────────────────────────────┘
```

| Trackpad region | What it does |
| --- | --- |
| **Left edge** | Adjust display brightness |
| **Right edge** | Adjust system volume |
| **Top edge** | Reveal the Dynamic Notch Shelf and select a quick action |
| **Bottom edge** | Scrub the media timeline or toggle play/pause |
| **Center canvas** | Draw a gesture to launch an action |

## Highlights

- **The 3-Second Rule:** Hold your trigger key → control with a trackpad gesture
  → release to complete the action.
- **Ghost-Lock cursor decoupling:** Keep the pointer anchored while you gesture,
  then restore it to its original position—designed for zero pointer jump.
- **Made for either hand:** Choose a left- or right-hand trigger key; keep your
  other hand free to use the trackpad.
- **Private by design:** No telemetry, no analytics, and no HyperTrack cloud
  service. Gesture recognition and controls run locally on your Mac.
- **Make it yours:** Tune controls, arrange quick actions, and create custom
  gestures in the in-app dashboard.

## Installation

### Method 1 · Download

Download **`HyperTrack.dmg`** from the project's
[GitHub Releases](https://github.com/OWNER/REPOSITORY/releases/latest) page.
Open the disk image, drag **HyperTrack.app** to **Applications**, and launch it.

> Replace `OWNER/REPOSITORY` in the link above with the published GitHub
> repository path.

### Method 2 · Build from source

Requirements: macOS 13 or later and Swift 5.10 or later.

```sh
git clone https://github.com/OWNER/REPOSITORY.git
cd REPOSITORY
swift build -c release
```

Swift Package Manager writes the executable to
`.build/release/HyperTrackpad`. For a universal app bundle and disk image, run
the repository's release script:

```sh
./build_release.sh
```

The script builds for both Apple silicon (`arm64`) and Intel (`x86_64`) and
creates `dist/HyperTrack.app` and `dist/HyperTrack.dmg`.

## First-time setup

HyperTrack needs two macOS privacy permissions to monitor gestures and perform
system actions. Grant each separately:

1. **Input Monitoring** — lets HyperTrack receive trackpad and trigger-key input.
   In **System Settings → Privacy & Security → Input Monitoring**, enable
   HyperTrack.
2. **Accessibility** — lets HyperTrack send the system actions needed for
   controls and shortcuts. In **System Settings → Privacy & Security →
   Accessibility**, enable HyperTrack.

If HyperTrack is not listed yet, open the app first, then return to the
permission pane. After changing access, quit and relaunch HyperTrack if macOS
does not apply the permission immediately. Permission status and shortcuts to
these settings are available in the app's Preferences.

### Default gesture cheat sheet

Hold your selected trigger key and draw a single continuous letter in the
center of the trackpad, then release:

| Draw | Action |
| :---: | --- |
| **S** | Area Screenshot |
| **M** | Toggle System Mute |
| **W** | Close Window |
| **C** | Calculator |
| **O** | Quick Notes |

The top shelf also starts with quick actions such as Mute, Screenshot, Desktop,
Notes, and Calculator. Select a shelf item by sliding along the top edge and
releasing.

## Contributing

Contributions, bug reports, and thoughtful feature ideas are welcome. Before
opening a pull request:

1. Keep changes focused and explain the user-visible behavior.
2. Build with `swift build -c release`.
3. Run the lightweight checks with `bash Tests/run_smoke_tests.sh`.
4. Include steps to reproduce or verify any behavior change.

Please open an issue first for larger changes so we can align on the approach.

## Roadmap

Areas to keep improving as HyperTrack grows:

- More built-in gestures and configurable actions.
- Further refinement of onboarding and permission recovery.
- Continued work on gesture feedback, accessibility, and trackpad ergonomics.
- Broader testing across supported macOS versions and Mac hardware.

Have an idea? Start a discussion in Issues.

## Private by design

HyperTrack does not include telemetry or analytics. Trackpad input is processed
locally, and the app does not require an account or cloud connection. Custom
actions that you choose to configure—such as opening a URL or running a
command—may of course interact with other software or services.

## License

HyperTrack is available under the [MIT License](LICENSE).
