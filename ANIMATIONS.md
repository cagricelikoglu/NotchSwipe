# NotchSwipe — Animation Model & Specification

This document summarizes the visual architecture, layer hierarchy, physics parameters, and invariants in `NotchSwipe`.

Source files:
- `Sources/NotchSwipeCore/UI/NotchVisualLayer.swift` — layers, GPU animations, `CVDisplayLink` loop, spring physics, and procedural `CGPath` generators
- `Sources/NotchSwipeCore/Core/GestureStateMachine.swift` — gesture phases, thresholds, and Apple rubber-band stretch mapping
- `Sources/NotchSwipeCore/UI/NotchInteractionView.swift` — event → state machine → visual layer bridge
- `Sources/NotchSwipeCore/Core/NotchGeometry.swift` — overlay padding and notch bounds
- `Sources/NotchSwipeCore/System/SpaceTransitionMonitor.swift` — trackpad & programmatic Space transition continuity
- `Tests/NotchSwipeTests/NotchVisualLayerTests.swift` — geometry, symmetry, straight top-cut, Reduce Motion, and interruptibility tests

---

## 1. Coordinate System & Bounds

- `isFlipped = true` / `isGeometryFlipped = true` (`y = 0` is the top bezel / notch root, `+y` points downward).
- Overlay padding (`NotchGeometry`):
  - `horizontalPadding = 76.0`
  - `bottomPadding = 22.0`
- Visual notch rectangle (`NotchVisualLayer`):
  - `contourOutset = 1.4`
  - `visualNotchRect = (minX - 1.4, minY, width + 2.8, height + 1.4)`
- Corner radii (`h = max(1, visualNotchRect.height)`):
  - Top bezel termination: **straight vertical cut** (`lineCap = .butt`, zero shoulder flare)
  - `bottomR = min(11.0, h * 0.34)`

---

## 2. Layer Hierarchy (Z-Order: bottom to top)

| # | Layer | Type | Mask / Style | Role |
|---|---|---|---|---|
| 0 | `auroraGlowContainerLayer` | `CALayer` | Mask: `auroraGlowMask` (`lineWidth: 5.4`, `white @ 0.9`, `shadowColor: white`, `shadowRadius: 4.2` dynamic, `shadowOpacity: 1.0`, `round`). Sublayer: `auroraGlowGradientLayer` | Outward metallic bloom halo hugging the traveling wave crest |
| 1 | `contrastBackdropLayer` | `CAShapeLayer` | Stroke: `black @ 0.52`, `lineWidth: 3.2`, `butt` cap, `round` join | Contrast armor over bright light-mode wallpapers |
| 2 | `waveObsidianFillLayer` | `CAShapeLayer` | Fill: `sRGB(0.025, 0.025, 0.04, 0.96)` | Liquid obsidian extension of the physical black notch |
| 3 | `primaryWaveContainerLayer` | `CALayer` | Mask: `primaryWaveMask` (fill `white`). Sublayer: `primaryWaveGradientLayer` | Subtle inner metallic sheen inside the liquid wave body |
| 4 | `hoverContainerLayer` | `CALayer` | Mask: `hoverStrokeMask` (stroke `white`, `lineWidth: 2.0`, `butt` cap, `round` join). Sublayer: `hoverGradientLayer` | Primary Mercury Chrome contour (notch + outer wave perimeter) |
| 5 | `doubleTapSheenLayer` | `CAShapeLayer` | Stroke: `white`, `lineWidth: 2.0` (dynamic), `round` | Specular crest highlight during double-tap surge and slipstream drag |

### Unified Mercury Chrome / Liquid Titanium Spectrum
- `type = .axial`, `startPoint = (0, 0.5)`, `endPoint = (1, 0.5)`
- `frame = (0, 0, boundsSize.width * 2, boundsSize.height)`
- Palette cycle: `["#FFFFFF", "#E2E8F0", "#94A3B8", "#CBD5E1", "#F8FAFC"]`
- 11 stops: `cycle + cycle + [cycle[0]]`, `locations = [0.0, 0.1, ..., 1.0]` (`0.0...0.5` and `0.5...1.0` are pixel-identical for seamless infinite horizontal flow).

---

## 3. Interaction → Animation State Flow

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Hovering: mouseEntered (pressedButtons == 0) / A1 + A2(0.94, 0.18s)
    Idle --> SpaceTransition: DockSwipe or activeSpaceDidChange / A1 + A2(0.94, 0.08s)
    SpaceTransition --> Idle: settled & !hover / A2(0.0, 0.18s)
    Hovering --> Idle: mouseExited / A2(0.0, 0.22s) + stopFlowOnComplete
    Hovering --> Pressed: mouseDown / A2(0.96, 0.10s)
    Pressed --> Dragging: abs(dx) > 6.0 / A5 (live)
    Pressed --> Hovering: mouseUp (tap) / A3 (0.18s) + haptic(.alignment)
    Pressed --> Hovering: mouseUp (double-tap <= 0.35s) / A4 (0.38s) + haptic(.levelChange)
    Dragging --> Pressed: abs(dx) <= 6.0
    Dragging --> SpringCancel: mouseUp (abs(dx) < 34.0) or cancel / A6 (ζ=0.98, 0.21s)
    Dragging --> SpringCommit: mouseUp (abs(dx) >= 34.0) / A7 (ζ=0.84, 0.22s) + Recoil(0.34s)
    SpringCancel --> Idle: settled & !hover & !spaceTransition
    SpringCancel --> Hovering: settled & (hover || spaceTransition)
    SpringCommit --> Idle: settled & !hover & !spaceTransition
    SpringCommit --> Hovering: settled & (hover || spaceTransition)
    Dragging --> Dragging: pointer drag (active spring/ripple interrupted immediately)
```

---

## 4. Animation Catalog

| ID | Animation | Trigger | Driver | Timing / Physics | Behavior | Reduce Motion |
|---|---|---|---|---|---|---|
| **A1** | Gradient Flow | hover, press, drag, tap, double-tap, space transition | `CABasicAnimation` (`transform.translation.x`) | `4.2s`, `infinity` | `linear`, `0 → -width` | Disabled |
| **A2** | Contour / Wave Opacity | hover, press, tap, double-tap, transition, settle | `CATransaction` | `0.08s – 0.22s` | `easeInEaseOut` (contour) | Enabled |
| **A3** | Single-Tap Stroke Pulse | single tap (`distance <= 6`) | `CAKeyframeAnimation` (`hoverStrokeMask.lineWidth`) | `0.18s` | `easeOut`, `[2.0, 2.6, 2.0]` @ `[0, 0.35, 1]` | Disabled (opacity & haptic kept) |
| **A4** | Double-Tap Surge (Model 1B) | double-tap (`dt <= 0.35s`) | `CVDisplayLink` | `0.38s`, `amp = 4.4` | Symmetric center-outward Gaussian ripple | Disabled (opacity & haptic kept) |
| **A5** | Slipstream Drag (Model 2C) | `mouseDragged` (`abs(dx) > 6`) | Immediate (`setDisableActions(true)`) | Live | Rubber-band curve + volume conservation + velocity bloom | Geometry enabled (flow disabled) |
| **A6** | Spring Back — Cancel | release with `abs(dx) < 34` or cancel | `CVDisplayLink` | `response = 0.21s`, `ζ = 0.98` | Zero-crossing clamped | Instant reset |
| **A7** | Spring Back + Recoil — Commit | `mouseUp` with `abs(dx) >= 34` | `CVDisplayLink` | `response = 0.22s`, `ζ = 0.84`, recoil `0.34s` | Opposite-edge sweeping crest wave | Instant reset |
| **A8** | Rest Contour | `configure`, reset, settle | `traceUnifiedNotchContourPath` | Immediate | `stretchX = 0` straight-cut rest contour | Enabled |

---

## 5. Mathematical Models

### A1. Synchronized GPU Gradient Flow
- `key = "notchswipe.gradient.flow"`, `keyPath = "transform.translation.x"`
- `fromValue = 0.0`, `toValue = -bounds.width`, `duration = 4.2`, `repeatCount = .infinity`, `timing = .linear`, `isRemovedOnCompletion = false`
- Shared `beginTime = CACurrentMediaTime()` across `auroraGlowGradientLayer`, `hoverGradientLayer`, and `primaryWaveGradientLayer`.

### A4. Double-Tap Surge (Model 1B)
- `duration = 0.38s`, `maxAmplitude = 4.4`, `samplesPerHalf = 64` (129 samples, `s ∈ [-1, 1]`, `s = 0` bottom center, `±1` straight top edges)
- `u = clamp(elapsed / 0.38, 0, 1)`, `easedU = 1 - pow(1 - u, 1.25)`, `waveCenter = easedU * 1.20`
- `env = sin(π * u)`, `tipFade = 1 - smoothstep((|s| - 0.86) / 0.14)`
- `crest = exp(-(|s| - waveCenter)² / (2 * 0.17²))`, `disp = 4.4 * env * crest * tipFade`
- `pt = (x + nx * disp, max(topY, y + ny * disp))`
- Opacities: `fill = 0.96 * env`, `innerSheen = 0.34 * env`, `glow = 0.42 * env` (`shadowRadius = 4.2`), `sheen = 0.85 * env` (`lineWidth = 2.0 + 1.2 * env`)
- Haptic: `.levelChange`

### A5. Slipstream Drag (Model 2C)
- Elastic rubber-band input (`GestureStateMachine`): `clickDeadzone = 6.0`, `dragTriggerThreshold = 34.0`, `c = 0.65`, `dim = 78.0`
  - `stretchX = sign(dx) * (|dx| * dim * c) / (dim + c * |dx|)`
  - `progress = min(1.0, |dx| / dragTriggerThreshold)`
- Velocity EMA: for `0.001 < dt < 0.15s`, `dragVelocity = dragVelocity * 0.35 + instantVel * 0.65`, else `0`.
- Sampling: `sideSamples = 56`, `bottomSamples = 44`.
- Pulled edge: `span = |stretchX| * 0.96`, `ampBoost = 2.0 * pullNorm + 3.0 * velBoost`, `waveX = anchorX + dir * (botR + span) * t^0.90`, `waveY = wavePointY(t, power: 1.28)`.
- Opposite edge (volume conservation): inward tuck `x += dir * (2.2 * min(1, pullNorm) + 0.8 * velBoost) * sin(π * t)`.
- Opacity & bloom (`activeEnv = max(min(1, pullNorm * 1.15), surgeEnv)`):
  - `fillAlpha = 0.96 * activeEnv`
  - `innerSheenAlpha = (0.36 + 0.16 * velBoost + 0.12 * readyBoost) * activeEnv`
  - `glowAlpha = min(1.0, (0.58 + 0.24 * velBoost + 0.14 * readyBoost) * activeEnv)`
  - `glowRadius = 4.2 + 1.2 * min(1, pullNorm) + 2.0 * velBoost`
  - `crestAlpha = min(1.0, (0.76 + 0.18 * readyBoost) * maxCrest * activeEnv)`
  - `crestLineWidth = 2.0 + (1.0 + 0.40 * velBoost) * maxCrest * activeEnv`

### A6 & A7. Damped Spring + Commit Recoil
- Semi-implicit Euler (`dt` clamped to `[1/240, 1/30]`):
  - `ω = 2π / response`, `k = ω²`, `c = 2 * ζ * ω`
  - `accel = -k * stretch - c * v`, `v += accel * dt`, `stretch += v * dt`
- Zero-crossing lock prevents pulled side from flipping to the opposite wall.
- **Cancel (`pulse = false`):** `ζ = 0.98`, `response = 0.21`, velocity handoff `clamp(dragVelocity * 0.22, -200, 200)`.
- **Commit (`pulse = true`):** `ζ = 0.84`, `response = 0.22`, velocity handoff `clamp(dragVelocity * 0.25, -240, 240) - dir * 95.0`, recoil wave `0.34s`.
- Settle condition: `|stretch| < 0.05 && |v| < 0.05 && !isSlipstreamRecoilRunning`.

---

## 6. Design Invariants

1. Paths never exceed overlay bounds (`horizontalPadding = 76`, `bottomPadding = 22`).
2. `y >= topY` everywhere (no geometry ever rises above the top display bezel).
3. Rest contour terminates vertically at `topY` with zero outward shoulder flare (`lineCap = .butt`).
4. When `reduceMotionProvider() == true`, gradient flow, tap stroke pulse, surge ripple, spring, and recoil are disabled.
5. Every animation is immediately interruptible by a new `updateDrag` or `stopAllAnimationsAndReset`.
6. Public/testable API signatures (`traceUnifiedNotchContourPath`, `traceFilledGraphicWavePath`, `traceExpandedNotchContourPath`, `traceAuroraSurgePaths`, `traceAuroraSlipstreamPaths`) remain stable and symmetric.

---

## 7. JSON Summary

```json
{
  "coordinateSystem": { "flipped": true, "outset": 1.4, "topCut": "straight-vertical", "padding": { "x": 76, "bottom": 22 } },
  "palette": ["#FFFFFF", "#E2E8F0", "#94A3B8", "#CBD5E1", "#F8FAFC"],
  "animations": {
    "gradientFlow": { "api": "CABasicAnimation", "keyPath": "transform.translation.x", "duration": 4.2, "repeat": "infinite", "timing": "linear", "reduceMotion": false },
    "hoverOpacity": { "api": "CATransaction", "timing": "easeInEaseOut", "targets": { "enter": [0.94, 0.18], "spaceTransition": [0.94, 0.08], "exit": [0.0, 0.22], "press": [0.96, 0.10], "tap": [0.98, 0.08], "doubleTap": [1.0, 0.08] } },
    "tapStrokePulse": { "api": "CAKeyframeAnimation", "keyPath": "lineWidth", "values": [2.0, 2.6, 2.0], "keyTimes": [0.0, 0.35, 1.0], "duration": 0.18, "timing": "easeOut", "haptic": "alignment", "reduceMotion": false },
    "auroraSurge": { "model": "1B", "api": "CVDisplayLink", "duration": 0.38, "maxAmplitude": 4.4, "sigma": 0.17, "crestThreshold": 0.22, "haptic": "levelChange", "reduceMotion": false },
    "auroraSlipstream": {
      "model": "2C",
      "dragMapping": { "deadzone": 6.0, "triggerThreshold": 34.0, "c": 0.65, "dim": 78.0 },
      "springCancel": { "dampingRatio": 0.98, "response": 0.21, "velocityHandoff": 0.22, "velocityClamp": 200 },
      "springCommit": { "dampingRatio": 0.84, "response": 0.22, "velocityHandoff": 0.25, "velocityClamp": 240, "impulse": -95.0, "recoilDuration": 0.34 },
      "settleThreshold": { "stretch": 0.05, "velocity": 0.05 }
    }
  }
}
```
