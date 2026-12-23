import AppKit
import Foundation

@MainActor
public enum NotchSwipeEntry {
    private static var delegate: AppDelegate?

    public static func run() {
        let app = NSApplication.shared
        let appDelegate = AppDelegate()
        delegate = appDelegate
        app.delegate = appDelegate
        app.run()
    }
}
