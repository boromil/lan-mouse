import SwiftUI
import AppKit
import LanMouseIPC

// MARK: - Application entry point
//
// The settings window is managed directly by AppDelegate (NSWindowController),
// so we don't declare a Scene here. The app lives entirely in the menu bar.

@main
struct LanMouseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // No windows are declared here; AppDelegate owns the settings NSWindow.
        // We need at least one Scene to satisfy the App protocol — use Settings
        // which SwiftUI keeps dormant unless explicitly opened.
        Settings {
            EmptyView()
        }
    }
}
