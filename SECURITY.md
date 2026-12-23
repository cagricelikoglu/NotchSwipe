# Security Policy

## Privacy & Permission Scope

NotchSwipe is designed around minimal privileges and zero external telemetry:

- **Accessibility Permission Only:** Required strictly to intercept pointer gestures inside the physical display notch (`CGEventTap`), monitor horizontal Space-swipe transitions, and dispatch Space-switching events.
- **No Sensitive Permissions:** NotchSwipe does **not** request Screen Recording, Input Monitoring, Full Disk Access, Contacts, Microphone, Camera, or Location access.
- **Zero Network Access:** The application makes no outbound network requests and embeds no analytics, crash-reporting, or third-party SDKs.
- **WindowServer Safety on Permission Revocation:** If Accessibility permission is revoked at runtime, NotchSwipe listens for `com.apple.accessibility.api`, tears down active `CGEventTap` ports immediately, and trips a timeout circuit breaker so macOS input handling is never stalled.
- **Transparent Local Builds:** `./scripts/bundle.sh` produces an ad-hoc signed bundle for local builds. Release artifacts include SHA-256 checksums (`SHA256SUMS.txt`).

## Supported Versions

| Version | Supported |
| ------- | --------- |
| `1.0.x` | Yes       |

## Reporting a Vulnerability

If you discover a security or privacy issue (such as unintended input capture outside the notch bounds, privilege escalation, or PII leakage):

1. **Do not** open a public issue with exploit details.
2. Report it privately using GitHub's **Security Advisories** (*Security → Report a vulnerability*) on this repository.
3. Include macOS version, reproduction steps, and expected vs. actual behavior.

We aim to acknowledge reports promptly and publish a fix before public disclosure.
