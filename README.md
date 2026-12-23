<p align="center">
  <img src="assets/logo-banner.svg" alt="NotchSwipe — Turn the MacBook display notch into a fluid gesture control for macOS Spaces" width="100%">
</p>

<p align="center">
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-13.0%2B-090B10?logo=apple&logoColor=white" alt="macOS 13.0+"></a>
  <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-PolyForm%20Noncommercial%201.0.0-334155.svg" alt="License: PolyForm Noncommercial 1.0.0"></a>
  <img src="https://img.shields.io/badge/Dependencies-Zero-CBD5E1" alt="Zero Dependencies">
  <a href="README.tr.md"><img src="https://img.shields.io/badge/TR-T%C3%BCrk%C3%A7e%20Kurulum%20K%C4%B1lavuzu-E30A17?labelColor=090B10" alt="Türkçe Kurulum Kılavuzu"></a>
</p>

**NotchSwipe** is a lightweight, native macOS menu bar utility that turns the MacBook display notch into a tactile gesture control for switching Spaces and opening Mission Control.

Built with pure **Swift 6**, **AppKit**, and **CoreAnimation** — zero third-party dependencies, zero network access, and an event-driven architecture designed for ~0% idle CPU and GPU usage.

## Features

- **Swipe Left / Right to Switch Spaces** — Grab the notch and drag horizontally anywhere across the screen (no need to stay inside the menu bar) to glide between adjacent Spaces using native macOS trackpad gesture physics, with a subtle rubber-band boundary peek at the first/last Space and an optional **Invert Swipe Direction** toggle.
- **Double-Click for Mission Control** — Double-click the notch to open Mission Control via the public `NSWorkspace` API, accompanied by a center-outward **Mercury Chrome** liquid surge ripple and luminous specular halo flowing symmetrically along the notch contour.
- **Mercury Chrome & Liquid Obsidian Visuals** — A uniform-width flowing liquid titanium contour (`#FFFFFF → #E2E8F0 → #94A3B8 → #CBD5E1 → #F8FAFC`) wraps cleanly around the physical notch with straight vertical top cuts and stretches into a volume-conserving liquid obsidian slipstream wave with near-critically damped spring recoil (`CVDisplayLink` stops immediately at rest).
- **Space Transition Continuity** — Event-driven Space transition monitoring keeps the metallic notch contour gracefully active during native trackpad and programmatic Space switches, including transient transitions over full-screen Spaces.
- **Accessibility & Reduce Motion Aware** — Respects macOS **Reduce Motion** (`accessibilityDisplayShouldReduceMotion`) by disabling continuous gradient flow, stroke pulse, ripple, and spring display links while preserving crisp static feedback.
- **Edge-Case Safety & WindowServer Protection**:
  - **Window-drag collision guard** ignores notch entry when a mouse button is already held down.
  - **Strict hit-testing** passes every click outside the notch straight through to the menu bar.
  - **TCC revocation circuit breaker** immediately tears down `CGEventTap` ports on Accessibility permission revocation or tap timeout so macOS input never stalls.
  - **Full-screen auto-pause** detects full-screen apps and games via event-driven notifications and hides the overlay (configurable in the menu).
  - **Multi-monitor & sleep/wake aware** updates notch geometry automatically on display changes and wake events.
- **Ultra-Lightweight** — Runs as an `LSUIElement` menu bar accessory with a live status indicator, no Dock icon, no idle render loops, and zero telemetry.

## Requirements

- **macOS 13.0 (Ventura)** or later on **Apple Silicon (`arm64`)**
- A MacBook with a built-in notched display *(safely stays inactive on notchless displays)*
- **Swift 6** / Xcode Command Line Tools (when building from source)

## Build, Test & Run

Run the unit test suite:

```bash
swift test
```

Build and package the ad-hoc signed `.app` bundle:

```bash
./scripts/bundle.sh
```

This creates `dist/NotchSwipe.app`. Move it to `/Applications` and launch it directly, or open it from the repository:

```bash
open dist/NotchSwipe.app
```

To regenerate the application icon (`Resources/AppIcon.icns`) and optional 512px PNG preview:

```bash
swift scripts/generate_icon.swift
# Optional PNG export:
swift scripts/generate_icon.swift --export-png assets/icon-512.png --size 512
```

## Permissions & Privacy

- **Accessibility** (`System Settings → Privacy & Security → Accessibility`) is required **only** to intercept notch click/drag events (`CGEventTap`), observe Space swipe transitions, and dispatch Space-switching gesture events (with `com.apple.symbolichotkeys` IDs `79` and `81` as fallback).
- Double-clicking for Mission Control works via `NSWorkspace` without extra permissions.
- No Screen Recording, Input Monitoring, Network, or Full Disk Access permissions are requested or required.
- See [SECURITY.md](SECURITY.md) for full permission scope and responsible disclosure guidelines.

## Startup Behavior

NotchSwipe starts manually by default. You can optionally enable **Launch at Login** from the NotchSwipe menu bar item (powered by `SMAppService`) or via **System Settings → General → Login Items**.

## Architecture

```text
Sources/
├── NotchSwipe/                 # Executable entry point
└── NotchSwipeCore/
    ├── App/                    # AppDelegate, NotchCoordinator (lifecycle & state)
    ├── Core/                   # GestureStateMachine, NotchGeometry, PreferencesStore
    ├── System/                 # AccessibilityManager, MissionControlClickGuard,
    │                           # SystemActionDispatcher, SpaceBoundaryDetector,
    │                           # SpaceTransitionMonitor, SymbolicHotKeyReader,
    │                           # FullScreenDetector, LaunchAtLoginManager
    └── UI/                     # NotchOverlayWindow, NotchInteractionView,
                                # NotchVisualLayer, StatusBarController
```

For the full animation physics and layer specification, see [ANIMATIONS.md](ANIMATIONS.md).

## Troubleshooting

- **macOS says the app cannot be opened (ad-hoc build):** If you downloaded or moved a locally signed build, remove the quarantine attribute with `xattr -cr /Applications/NotchSwipe.app` and relaunch.
- **Space switching does not respond after granting Accessibility:** macOS sometimes requires a fresh process launch for `CGEvent` posting access to take effect. NotchSwipe detects this automatically and offers **Restart NotchSwipe to Apply Permission** in the menu bar.
- **Space shortcuts disabled:** If fallback shortcuts are disabled in macOS System Settings, the menu bar status links directly to **Keyboard Shortcuts**.

## Privacy Verification

Before contributing or committing changes, run the repository privacy check:

```bash
./scripts/privacy_check.sh
```

It scans repository files for hardcoded home paths, email addresses, Apple Developer Team IDs, and local usernames or hostnames.

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## License

Licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE). Free for personal, educational, and noncommercial use; commercial use or redistribution requires a separate license from the copyright holder. Copyright (c) 2026 NotchSwipe Author.
