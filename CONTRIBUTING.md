# Contributing to NotchSwipe

Thanks for your interest in contributing to **NotchSwipe**!

## Design Principles

- **Native & Dependency-Free:** Pure Swift 6, AppKit, and CoreAnimation only.
- **Zero Idle Overhead:** Event-driven architecture with no polling timers or display links running at rest.
- **Privacy First:** No telemetry, no network calls, and minimal macOS permissions.

## Development Workflow

1. Fork the repository and create a feature branch from `main`.
2. Make your changes and add or update unit tests in `Tests/NotchSwipeTests/`.
3. Run the verification suite locally:

   ```bash
   swift test
   ./scripts/bundle.sh
   ./scripts/privacy_check.sh
   ```

4. Open a pull request with a clear summary of the change and how you tested it.

## Licensing & Contributions

NotchSwipe is licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE). By submitting a pull request or other contribution to this repository, you agree that your contribution may be licensed under the project's current license as well as any future commercial or dual-licensed releases by the copyright holder.
