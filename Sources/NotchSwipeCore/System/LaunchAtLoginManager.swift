import Foundation
import ServiceManagement

@MainActor
public final class LaunchAtLoginManager {
    public init() {}

    public var isSupported: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public var isEnabled: Bool {
        guard isSupported else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    public func setEnabled(_ enabled: Bool) -> Bool {
        guard isSupported else { return false }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}
