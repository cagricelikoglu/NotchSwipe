import AppKit
import CoreGraphics
import Foundation

public enum SpaceBoundaryState: Equatable, Sendable {
    case hasAdjacentSpace
    case boundary
    case unknown
}

public protocol SpaceBoundaryDetecting: Sendable {
    @MainActor
    func boundaryState(for direction: SpaceDirection) -> SpaceBoundaryState

    @MainActor
    func currentSpaceID() -> Int64?
}

public extension SpaceBoundaryDetecting {
    @MainActor
    func currentSpaceID() -> Int64? {
        nil
    }
}

public struct SpaceBoundaryDetector: SpaceBoundaryDetecting {
    private typealias MainConnectionIDFn = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

    public init() {}

    @MainActor
    public func boundaryState(for direction: SpaceDirection) -> SpaceBoundaryState {
        guard let managedSpaces = Self.copyManagedDisplaySpaces() else {
            return .unknown
        }
        let preferredUUID = Self.activeNotchDisplayUUID()
        return Self.evaluateBoundaryState(
            for: direction,
            inManagedDisplaySpaces: managedSpaces,
            preferredDisplayUUID: preferredUUID
        )
    }

    @MainActor
    public func currentSpaceID() -> Int64? {
        guard let managedSpaces = Self.copyManagedDisplaySpaces() else {
            return nil
        }
        let preferredUUID = Self.activeNotchDisplayUUID()
        return Self.evaluateCurrentSpaceID(
            inManagedDisplaySpaces: managedSpaces,
            preferredDisplayUUID: preferredUUID
        )
    }

    public static func evaluateCurrentSpaceID(
        inManagedDisplaySpaces displays: [[String: Any]],
        preferredDisplayUUID: String? = nil
    ) -> Int64? {
        guard !displays.isEmpty,
              let display = selectDisplay(from: displays, preferredUUID: preferredDisplayUUID),
              let currentSpaceDict = display["Current Space"] as? [String: Any] else {
            return nil
        }
        return extractSpaceID(from: currentSpaceDict)
    }

    public static func evaluateBoundaryState(
        for direction: SpaceDirection,
        inManagedDisplaySpaces displays: [[String: Any]],
        preferredDisplayUUID: String? = nil
    ) -> SpaceBoundaryState {
        guard !displays.isEmpty else {
            return .unknown
        }

        let targetDisplay = selectDisplay(from: displays, preferredUUID: preferredDisplayUUID)
        guard let display = targetDisplay,
              let currentSpaceDict = display["Current Space"] as? [String: Any],
              let currentSpaceID = extractSpaceID(from: currentSpaceDict),
              let rawSpaces = display["Spaces"] as? [[String: Any]] else {
            return .unknown
        }

        let spaceIDs = rawSpaces.compactMap { extractSpaceID(from: $0) }
        guard !spaceIDs.isEmpty,
              let currentIndex = spaceIDs.firstIndex(of: currentSpaceID) else {
            return .unknown
        }

        switch direction {
        case .left:
            return currentIndex > 0 ? .hasAdjacentSpace : .boundary
        case .right:
            return currentIndex < (spaceIDs.count - 1) ? .hasAdjacentSpace : .boundary
        }
    }

    private static func selectDisplay(
        from displays: [[String: Any]],
        preferredUUID: String?
    ) -> [String: Any]? {
        if let preferredUUID {
            if let match = displays.first(where: {
                ($0["Display Identifier"] as? String)?.caseInsensitiveCompare(preferredUUID) == .orderedSame
            }) {
                return match
            }
        }

        if let mainMatch = displays.first(where: {
            ($0["Display Identifier"] as? String) == "Main"
        }) {
            return mainMatch
        }

        return displays.first
    }

    private static func extractSpaceID(from dictionary: [String: Any]) -> Int64? {
        if let number = dictionary["id64"] as? NSNumber {
            return number.int64Value
        }
        if let number = dictionary["ManagedSpaceID"] as? NSNumber {
            return number.int64Value
        }
        return nil
    }

    private struct SkyLightFunctions: @unchecked Sendable {
        let mainConnectionID: MainConnectionIDFn
        let copyManagedDisplaySpaces: CopyManagedDisplaySpacesFn
    }

    private static let skyLight: SkyLightFunctions? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else {
            return nil
        }
        guard let mainConnSymbol = dlsym(handle, "CGSMainConnectionID"),
              let copySpacesSymbol = dlsym(handle, "CGSCopyManagedDisplaySpaces") else {
            dlclose(handle)
            return nil
        }
        return SkyLightFunctions(
            mainConnectionID: unsafeBitCast(mainConnSymbol, to: MainConnectionIDFn.self),
            copyManagedDisplaySpaces: unsafeBitCast(copySpacesSymbol, to: CopyManagedDisplaySpacesFn.self)
        )
    }()

    private static func copyManagedDisplaySpaces() -> [[String: Any]]? {
        guard let skyLight else {
            return nil
        }

        let connectionID = skyLight.mainConnectionID()
        guard let unmanaged = skyLight.copyManagedDisplaySpaces(connectionID) else {
            return nil
        }

        let cfArray = unmanaged.takeRetainedValue()
        return cfArray as? [[String: Any]]
    }

    @MainActor
    private static func activeNotchDisplayUUID() -> String? {
        let screens = NSScreen.screens
        let targetScreen: NSScreen?
        if let main = NSScreen.main, NotchGeometryProvider.geometry(for: main) != nil {
            targetScreen = main
        } else {
            targetScreen = screens.first { NotchGeometryProvider.geometry(for: $0) != nil } ?? NSScreen.main
        }

        guard let screen = targetScreen,
              let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }

        let displayID = CGDirectDisplayID(screenNumber.uint32Value)
        guard let uuidRef = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return nil
        }
        return CFUUIDCreateString(nil, uuidRef) as String?
    }
}
