## Summary
Describe the change and why it improves NotchSwipe.

## Verification
- [ ] `swift test` passes with zero warnings/failures
- [ ] `./scripts/bundle.sh` builds and signs `dist/NotchSwipe.app`
- [ ] `./scripts/privacy_check.sh` passes
- [ ] Verified behavior with **Reduce Motion** enabled (if UI/animation changed)
- [ ] Verified no idle CPU/GPU timers or `CVDisplayLink` leaks at rest
