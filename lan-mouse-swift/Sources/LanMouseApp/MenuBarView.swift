import SwiftUI
import LanMouseIPC
import ApplicationServices

// MARK: - MenuBarView
//
// Compact popover shown when the user clicks the status bar icon.
// Shows connection status, capture/emulation toggles, a client summary list,
// and links to Settings and Quit.

struct MenuBarView: View {
    @EnvironmentObject var ipc: IPCClient
    let openSettings: () -> Void

    /// Show the warning when capture is off AND the UI process doesn't have AX trust.
    /// If capture is working, permissions are clearly fine regardless of what TCC reports.
    private var needsAccessibility: Bool {
        !ipc.captureStatus.isEnabled && !AXIsProcessTrusted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Image(systemName: "cursorarrow.rays")
                    .foregroundStyle(.secondary)
                Text("Lan Mouse")
                    .font(.headline)
                Spacer()
                Circle()
                    .fill(ipc.isConnected ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                    .help(ipc.isConnected ? "Connected to daemon" : "Daemon not connected")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            // Accessibility permission warning
            if needsAccessibility {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility required")
                            .font(.caption.bold())
                        Text("Input capture needs Accessibility access.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Grant") {
                        // Re-prompt — opens System Settings if already dismissed.
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Divider()
            }

            // Capture / Emulation status
            HStack(spacing: 12) {
                StatusChip(
                    label: "Capture",
                    enabled: ipc.captureStatus.isEnabled,
                    action: {
                        if !ipc.captureStatus.isEnabled {
                            if needsAccessibility {
                                // Open System Settings so the user can grant access,
                                // then the poll loop will send EnableCapture automatically.
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                            } else {
                                ipc.send(.EnableCapture)
                            }
                        }
                    }
                )
                StatusChip(
                    label: "Emulation",
                    enabled: ipc.emulationStatus.isEnabled,
                    action: {
                        if !ipc.emulationStatus.isEnabled { ipc.send(.EnableEmulation) }
                    }
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider()

            // Client list (compact)
            if ipc.clients.isEmpty {
                Text("No clients configured")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(ipc.clients.keys).sorted(), id: \.self) { handle in
                            CompactClientRow(handle: handle)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .frame(maxHeight: 180)
            }

            // Device lifecycle event banner (auto-dismisses after 4 s)
            if let event = ipc.lastDeviceEvent {
                Divider()
                DeviceEventBanner(event: event) {
                    ipc.lastDeviceEvent = nil
                }
            }

            // Connection attempt alert
            if let fp = ipc.pendingConnectionAttempt {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Label("Connection request", systemImage: "exclamationmark.shield")
                        .font(.callout.bold())
                        .foregroundStyle(.orange)
                    Text(fp)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack {
                        Button("Authorize") {
                            ipc.send(.AuthorizeKey("Remote device", fp))
                            ipc.pendingConnectionAttempt = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        Button("Deny") {
                            ipc.pendingConnectionAttempt = nil
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            Divider()

            // Footer actions
            HStack {
                Button("Settings…") { openSettings() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 280)
    }
}

// MARK: - StatusChip

private struct StatusChip: View {
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle()
                    .fill(enabled ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(label)
                    .font(.caption)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
        .help(enabled ? "\(label) is active." : "\(label) is disabled. Click to re-enable.")
    }
}

// MARK: - CompactClientRow
//
// Subscribes to ipc.clients[handle] directly so online/offline and active
// state always reflect live daemon state — same pattern as ClientRowView.

private struct CompactClientRow: View {
    @EnvironmentObject var ipc: IPCClient
    let handle: ClientHandle

    private var entry: IPCClient.ClientEntry? { ipc.clients[handle] }

    var body: some View {
        if let entry {
            HStack(spacing: 8) {
                // Position badge
                Text(entry.config.pos.rawValue.prefix(1).uppercased())
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(entry.state.active ? Color.accentColor : Color.secondary, in: Circle())

                // Hostname or IP
                Text(entry.config.hostname ?? entry.config.fix_ips.first ?? "—")
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                // Online indicator
                if entry.state.alive {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                }

                // Toggle activation
                Toggle("", isOn: Binding(
                    get: { entry.state.active },
                    set: { active in ipc.send(.Activate(handle, active)) }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
    }
}

// MARK: - DeviceEventBanner
//
// Auto-dismisses after 4 s. A new event resets the timer by changing `event`,
// which forces SwiftUI to rebuild the view (via .id()), giving a fresh onAppear.

private struct DeviceEventBanner: View {
    let event: DeviceEvent
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .foregroundStyle(iconColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.bold())
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // Use a stable task that is cancelled and restarted whenever `event` changes.
        .task(id: event) {
            try? await Task.sleep(for: .seconds(4))
            // Only dismiss if this task was not cancelled by a newer event.
            if !Task.isCancelled { onDismiss() }
        }
    }

    private var iconName: String {
        switch event {
        case .connected:     return "network"
        case .entered:       return "arrow.right.circle.fill"
        case .disconnected:  return "network.slash"
        }
    }

    private var iconColor: Color {
        switch event {
        case .connected:     return .green
        case .entered:       return .accentColor
        case .disconnected:  return .secondary
        }
    }

    private var title: String {
        switch event {
        case .connected:     return "Device connected"
        case .entered:       return "Device entered"
        case .disconnected:  return "Device disconnected"
        }
    }

    private var subtitle: String {
        switch event {
        case .connected(let addr, _):          return addr
        case .entered(_, let addr, let pos):   return "\(addr) → \(pos.label)"
        case .disconnected(let addr):          return addr
        }
    }
}
