import AppKit
import SwiftUI
import LanMouseIPC

// MARK: - StatusBarController
//
// Owns the NSStatusItem and manages the popover lifecycle.

@MainActor
final class StatusBarController {

    private var statusItem: NSStatusItem
    private var popover: NSPopover
    private var eventMonitor: Any?
    private let ipcClient: IPCClient
    private let onOpenSettings: () -> Void

    init(ipcClient: IPCClient, onOpenSettings: @escaping () -> Void) {
        self.ipcClient = ipcClient
        self.onOpenSettings = onOpenSettings

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = true

        // Template image — try compiled asset catalog first, then direct PNG path,
        // then SF Symbol. All three candidates use isTemplate so the image adapts
        // to dark / light menu bar automatically.
        if let button = statusItem.button {
            let image: NSImage? = menuBarImage()
            button.image = image
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        popover.contentViewController = NSHostingController(
            rootView: MenuBarView(openSettings: { [weak self] in
                self?.closePopover()
                onOpenSettings()
            })
            .environmentObject(ipcClient)
        )

        // Close popover when clicking outside
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.popover.isShown else { return }
            self.closePopover()
        }
    }

    deinit {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            closePopover()
        } else {
            openPopover(sender)
        }
    }

    private func openPopover(_ sender: NSStatusBarButton) {
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func closePopover() {
        popover.performClose(nil)
    }

    // MARK: Icon loading
    //
    // SPM in debug mode copies .xcassets as raw files rather than compiling them
    // into a .car, so NSImage(named:) can't find catalog assets. We therefore
    // try three sources in priority order:
    //   1. Compiled asset catalog  (works after actool / release builds)
    //   2. Raw PNG inside the SPM bundle  (works in debug SPM builds)
    //   3. SF Symbol fallback  (always available, no external files needed)

    private func menuBarImage() -> NSImage? {
        // 1. Compiled catalog
        if let img = NSImage(named: "MenuBarIcon") {
            img.isTemplate = true
            return img
        }

        // 2. Raw PNG from SPM bundle (debug builds)
        let spmBundleName = "LanMouse_LanMouseApp"
        if let bundleURL = Bundle.main.url(forResource: spmBundleName, withExtension: "bundle"),
           let spmBundle = Bundle(url: bundleURL) {
            // Try the compiled .car path first, then the raw xcassets path.
            let pngCandidates: [String?] = [
                spmBundle.path(forResource: "MenuBarIcon", ofType: "png"),
                // raw xcassets layout used by SPM debug
                bundleURL
                    .appendingPathComponent("Assets.xcassets/MenuBarIcon.imageset/MenuBarIcon.png")
                    .path,
            ]
            for path in pngCandidates.compactMap({ $0 }) {
                if let img = NSImage(contentsOfFile: path) {
                    img.isTemplate = true
                    // Scale to 18 pt status-bar size
                    img.size = NSSize(width: 18, height: 18)
                    return img
                }
            }
        }

        // 3. SF Symbol fallback
        let sym = NSImage(systemSymbolName: "cursorarrow.rays",
                          accessibilityDescription: "Lan Mouse")
        sym?.isTemplate = true
        return sym
    }
}
