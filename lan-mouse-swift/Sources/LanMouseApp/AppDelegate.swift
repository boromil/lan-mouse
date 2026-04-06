import AppKit
import SwiftUI
import LanMouseIPC
import ApplicationServices

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    // MARK: Shared state

    let ipcClient = IPCClient()

    // MARK: Private

    private var statusBarController: StatusBarController?
    private var daemonProcess: Process?
    private var settingsWindowController: NSWindowController?

    // MARK: NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        spawnDaemon()
        ipcClient.startReconnectLoop()

        // Prompt for Accessibility only if not yet granted. The daemon needs this
        // permission to create its CGEventTap. With a stable signing identity the
        // grant persists across rebuilds.
        if !AXIsProcessTrusted() {
            AXIsProcessTrustedWithOptions(
                [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            )
        }
        pollForAccessibility()

        statusBarController = StatusBarController(ipcClient: ipcClient, onOpenSettings: { [weak self] in
            self?.openSettings()
        })
    }

    func applicationWillTerminate(_ notification: Notification) {
        ipcClient.disconnect()
        terminateDaemon()
    }

    // Keep the app alive when the settings window is closed — we live in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // MARK: Open / close settings window

    func openSettings() {
        // Activate first, then change policy — this is the reliable order on macOS 13+.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.setActivationPolicy(.regular)

        if let wc = settingsWindowController, let window = wc.window {
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
            return
        }

        // Build the window fresh. isReleasedWhenClosed = false so the
        // NSWindowController can re-raise it later without a crash.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Lan Mouse"
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self

        // Inject the IPCClient via the environment.
        window.contentView = NSHostingView(
            rootView: SettingsView().environmentObject(ipcClient)
        )

        let wc = NSWindowController(window: window)
        self.settingsWindowController = wc

        // orderFrontRegardless bypasses the normal activation checks and
        // forces the window to the front even for accessory-policy apps.
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Accessibility permission

    // Poll until Accessibility is granted. Once trusted, send EnableCapture once
    // to nudge the daemon's event tap, then stop. Non-AX capture failures are not
    // our responsibility to retry here.
    private var wasAccessibilityGranted = false

    private func pollForAccessibility() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }

            let axTrusted = AXIsProcessTrusted()

            if axTrusted && !self.wasAccessibilityGranted {
                // Newly trusted — nudge daemon to retry the event tap.
                self.ipcClient.send(.EnableCapture)
            }
            self.wasAccessibilityGranted = axTrusted

            // Keep polling only while AX is not yet granted.
            if !axTrusted {
                self.pollForAccessibility()
            }
        }
    }

    // MARK: Dock icon visibility

    private func hideDockIcon() {
        // Defer slightly so the window-close animation finishes before we
        // vanish from the Dock.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: Daemon lifecycle

    private func spawnDaemon() {
        // Look for the daemon binary next to this executable (inside the .app bundle).
        let execDir = Bundle.main.executableURL?.deletingLastPathComponent()
        let candidates: [URL] = [
            execDir?.appendingPathComponent("lan-mouse"),
            URL(fileURLWithPath: "/usr/local/bin/lan-mouse"),
            URL(fileURLWithPath: "/opt/homebrew/bin/lan-mouse"),
        ].compactMap { $0 }

        guard let binaryURL = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            // Daemon not found — IPCClient will fail to connect and surface an error.
            return
        }

        let process = Process()
        process.executableURL = binaryURL
        process.arguments = ["daemon"]
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.ipcClient.isConnected = false
            }
        }
        do {
            try process.run()
            daemonProcess = process
        } catch {
            // Non-fatal: maybe a daemon is already running from another launch.
        }
    }

    private func terminateDaemon() {
        guard let process = daemonProcess, process.isRunning else { return }
        process.interrupt()   // SIGINT — lets the daemon flush config and exit cleanly
        // Wait on a background thread so the main runloop keeps draining
        // (needed for the daemon to finish writing config via IPC).
        DispatchQueue.global().async {
            // Give it 2 seconds, then force-kill.
            let deadline = Date(timeIntervalSinceNow: 2)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if process.isRunning { process.terminate() }
        }
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // When the settings window closes, drop our reference and hide the Dock icon.
        settingsWindowController = nil
        hideDockIcon()
    }
}
