import CoreGraphics
import Foundation
import Testing
@testable import NotchSwipeCore

@MainActor
@Suite("MissionControlClickGuard Tests")
struct MissionControlClickGuardTests {
    @Test("startIfNeeded returns false and stays stopped when accessibility trust is missing")
    func startRefusesWithoutTrust() {
        let clickGuard = MissionControlClickGuard(trustProvider: { false })
        let started = clickGuard.startIfNeeded()
        #expect(!started)
        #expect(!clickGuard.isRunning)
    }

    @Test("tapDisabledByTimeout stops guard and delivers onTrustRevoked asynchronously when trust is revoked")
    func tapDisabledWhenTrustRevokedStopsAndNotifiesAsync() async throws {
        var revokedCalled = false

        let clickGuard = MissionControlClickGuard(trustProvider: { false })
        clickGuard.onTrustRevoked = { revokedCalled = true }

        let shouldSwallowTimeout = clickGuard.shouldSwallowEvent(
            type: .tapDisabledByTimeout,
            location: .zero
        )
        #expect(!shouldSwallowTimeout)
        #expect(!clickGuard.isRunning)
        #expect(!revokedCalled) // Must not invoke synchronously inside event tap callback

        try await Task.sleep(for: .milliseconds(30))
        #expect(revokedCalled)
    }

    @Test("tapDisabledByUserInput stops guard and notifies even if trustProvider still returns true")
    func tapDisabledByUserInputStopsEvenWhenTrusted() async throws {
        var revokedCalled = false

        let clickGuard = MissionControlClickGuard(trustProvider: { true })
        clickGuard.onTrustRevoked = { revokedCalled = true }

        let shouldSwallow = clickGuard.shouldSwallowEvent(
            type: .tapDisabledByUserInput,
            location: .zero
        )
        #expect(!shouldSwallow)
        #expect(!clickGuard.isRunning)
        #expect(!revokedCalled)

        try await Task.sleep(for: .milliseconds(30))
        #expect(revokedCalled)
    }

    @Test("Circuit breaker stops guard on repeated tapDisabledByTimeout even when trustProvider returns true")
    func circuitBreakerStopsOnRepeatedTimeouts() async throws {
        var now: TimeInterval = 100.0
        var revokedCalled = false

        let clickGuard = MissionControlClickGuard(
            trustProvider: { true },
            nowProvider: { now },
            maxDisablesInWindow: 2,
            disableWindowDuration: 2.0
        )
        clickGuard.onTrustRevoked = { revokedCalled = true }

        // First timeout within window is tolerated
        let first = clickGuard.shouldSwallowEvent(type: .tapDisabledByTimeout, location: .zero)
        #expect(!first)
        try await Task.sleep(for: .milliseconds(30))
        #expect(!revokedCalled)

        // Second timeout within 2.0s trips circuit breaker
        now = 100.8
        let second = clickGuard.shouldSwallowEvent(type: .tapDisabledByTimeout, location: .zero)
        #expect(!second)
        #expect(!clickGuard.isRunning)
        #expect(!revokedCalled)

        try await Task.sleep(for: .milliseconds(30))
        #expect(revokedCalled)
    }

    @Test("Default configuration stops immediately on first tapDisabledByTimeout without querying trustProvider")
    func defaultConfigStopsImmediatelyOnFirstTimeoutWithoutBlockingOnTrustProvider() async throws {
        var trustProviderCalls = 0
        var revokedCalled = false

        let clickGuard = MissionControlClickGuard(trustProvider: {
            trustProviderCalls += 1
            return true
        })
        clickGuard.onTrustRevoked = { revokedCalled = true }

        let shouldSwallow = clickGuard.shouldSwallowEvent(type: .tapDisabledByTimeout, location: .zero)
        #expect(!shouldSwallow)
        #expect(!clickGuard.isRunning)
        #expect(trustProviderCalls == 0)
        #expect(!revokedCalled)

        try await Task.sleep(for: .milliseconds(30))
        #expect(revokedCalled)
    }
}
