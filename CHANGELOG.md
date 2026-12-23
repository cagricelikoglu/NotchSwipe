# Changelog

All notable changes to **NotchSwipe** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-23

### Added
- Native MacBook notch gesture controls: swipe left/right to switch Spaces and double-click to open Mission Control.
- Full-screen horizontal drag tracking after grabbing the notch (no menu bar vertical boundary cutoff).
- **Mercury Chrome / Liquid Obsidian** visual system: uniform outward-offset liquid titanium contour with straight vertical top cuts, volume-conserving elastic slipstream drag wave, velocity-reactive bloom, and damped spring recoil.
- Double-click **Aurora Surge** feedback rendered in Mercury Chrome: a center-outward liquid ripple with soft metallic halo and specular crest gliding symmetrically to both sides when opening Mission Control.
- **SpaceTransitionMonitor** for smooth visual continuity across native trackpad and programmatic Space transitions (including passive visual overlay over full-screen Spaces).
- Runtime Accessibility/TCC revocation protection: distributed notification listener, immediate `CGEventTap` teardown, and timeout circuit breaker to prevent macOS WindowServer stalls.
- macOS **Reduce Motion** accessibility support.
- Live menu bar status icon with dimmed paused states, dynamic tooltip, and version display.
- Mercury Chrome macOS `AppIcon.icns`, reproducible `scripts/generate_icon.swift` generator, and vector brand assets (`assets/`).
- Full-screen auto-pause, window-drag collision guard, multi-monitor & sleep/wake support, and optional Launch at Login (`SMAppService`).
- GitHub Actions CI & Release workflows, security policy, privacy verification script, and Swift Testing unit test suite.
