import SwiftUI
import LanMouseIPC

// MARK: - ClientRowView
//
// Expandable row showing full per-client configuration.
// Lives inside the Clients tab of SettingsView.
//
// NOTE: The row subscribes to `ipc.clients[handle]` directly rather than
// holding a snapshot passed by the parent. This ensures live state updates
// (online/offline, active toggle, resolving, IPs) always appear immediately
// without depending on SwiftUI's struct-diff heuristics for the parent list.

struct ClientRowView: View {
    @EnvironmentObject var ipc: IPCClient
    /// The handle is stable for the lifetime of this row.
    let handle: ClientHandle

    @State private var expanded = false
    @State private var hostname: String = ""
    @State private var portText: String = ""
    @State private var fixIpsText: String = ""  // comma-separated
    @State private var cmd: String = ""

    // Current snapshot — nil means the client was deleted while expanded.
    private var entry: IPCClient.ClientEntry? { ipc.clients[handle] }

    var body: some View {
        if let entry {
            rowContent(entry)
        }
    }

    @ViewBuilder
    private func rowContent(_ entry: IPCClient.ClientEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // --- Summary row ---
            HStack(spacing: 10) {
                positionBadge(entry)

                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.config.hostname ?? entry.config.fix_ips.first ?? "New client")
                        .font(.callout.bold())
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if entry.state.alive {
                            Label("Online", systemImage: "circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Label("Offline", systemImage: "circle")
                                .foregroundStyle(.secondary)
                        }
                        if entry.state.resolving {
                            Label("Resolving…", systemImage: "arrow.triangle.2.circlepath")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption2)
                }

                Spacer()

                Toggle("Active", isOn: Binding(
                    get: { entry.state.active },
                    set: { ipc.send(.Activate(handle, $0)) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help(entry.state.active ? "Deactivate this client" : "Activate this client")

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
            }

            // --- Expanded detail form ---
            // Text fields are seeded when the panel opens (onChange of expanded).
            // They are NOT re-seeded on every daemon State echo, so typing is
            // never interrupted by the round-trip acknowledgement.
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    Divider()

                    LabeledContent("Hostname") {
                        TextField("e.g. laptop.local", text: $hostname)
                            .onSubmit { applyHostname() }
                    }

                    LabeledContent("Port") {
                        HStack {
                            TextField("4242", text: $portText)
                                .frame(width: 60)
                                .onSubmit { applyPort() }
                            Button("Apply") { applyPort() }
                                .controlSize(.small)
                        }
                    }

                    LabeledContent("Position") {
                        Picker("", selection: Binding(
                            get: { entry.config.pos },
                            set: { ipc.send(.UpdatePosition(handle, $0)) }
                        )) {
                            ForEach(Position.allCases, id: \.self) { pos in
                                Text(pos.label).tag(pos)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 220)
                    }

                    LabeledContent("Fixed IPs") {
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("192.168.1.5, 10.0.0.2", text: $fixIpsText)
                                .onSubmit { applyFixIps() }
                            Text("Comma-separated. Leave empty to rely on DNS.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent("Enter Hook") {
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("Shell command…", text: $cmd)
                                .onSubmit { applyCmd() }
                            Text("Runs when the cursor enters this client.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Resolved IPs — deduplicated, dns_ips first, then extras from ips set.
                    // Only shown when there is at least one known address.
                    if !entry.state.dns_ips.isEmpty || !entry.state.ips.isEmpty {
                        let allIps = entry.state.dns_ips + entry.state.ips
                            .filter { !entry.state.dns_ips.contains($0) }
                        LabeledContent("Resolved IPs") {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(allIps, id: \.self) { ip in
                                    HStack(spacing: 4) {
                                        Text(ip)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                        // Mark the currently active address
                                        if let addr = entry.state.active_addr, addr.hasPrefix(ip) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(.green)
                                                .font(.caption2)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    HStack {
                        Button("Resolve DNS") {
                            ipc.send(.ResolveDns(handle))
                        }
                        .controlSize(.small)

                        Spacer()

                        Button("Remove Client", role: .destructive) {
                            ipc.send(.Delete(handle))
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.bottom, 10)
                .padding(.leading, 28)
                .onAppear { seedFields(entry) }
            }
        }
        .padding(.horizontal, 10)
    }

    // MARK: - Field seeding
    //
    // Called once when the detail panel opens. Not called again while editing,
    // so the daemon's echo of a prior edit can't clobber in-progress text.

    private func seedFields(_ entry: IPCClient.ClientEntry) {
        hostname = entry.config.hostname ?? ""
        portText = String(entry.config.port)
        fixIpsText = entry.config.fix_ips.joined(separator: ", ")
        cmd = entry.config.cmd ?? ""
    }

    // MARK: Apply helpers

    private func applyHostname() {
        let v = hostname.isEmpty ? nil : hostname
        ipc.send(.UpdateHostname(handle, v))
    }

    private func applyPort() {
        guard let p = UInt16(portText) else { return }
        ipc.send(.UpdatePort(handle, p))
    }

    private func applyFixIps() {
        let ips = fixIpsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        ipc.send(.UpdateFixIps(handle, ips))
    }

    private func applyCmd() {
        let v = cmd.isEmpty ? nil : cmd
        ipc.send(.UpdateEnterHook(handle, v))
    }

    // MARK: Helpers

    private func positionBadge(_ entry: IPCClient.ClientEntry) -> some View {
        Text(entry.config.pos.rawValue.prefix(1).uppercased())
            .font(.caption.bold())
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(entry.state.active ? Color.accentColor : Color.secondary, in: Circle())
    }
}
