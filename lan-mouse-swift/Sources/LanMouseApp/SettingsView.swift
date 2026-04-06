import SwiftUI
import LanMouseIPC

// MARK: - SettingsView
//
// Full settings window with three tabs: Clients, Network, Security.

struct SettingsView: View {
    @EnvironmentObject var ipc: IPCClient
    @State private var selectedTab = "clients"

    var body: some View {
        TabView(selection: $selectedTab) {
            ClientsTab()
                .tabItem { Label("Clients", systemImage: "desktopcomputer") }
                .tag("clients")

            NetworkTab()
                .tabItem { Label("Network", systemImage: "network") }
                .tag("network")

            SecurityTab()
                .tabItem { Label("Security", systemImage: "lock.shield") }
                .tag("security")
        }
        .frame(minWidth: 560, minHeight: 420)
        .sheet(item: Binding(
            get: { ipc.pendingConnectionAttempt.map { AuthorizationRequest(fingerprint: $0) } },
            set: { ipc.pendingConnectionAttempt = $0?.fingerprint }
        )) { request in
            AuthorizationView(fingerprint: request.fingerprint)
                .environmentObject(ipc)
        }
        // Error banner
        .safeAreaInset(edge: .bottom) {
            if let err = ipc.lastError {
                HStack {
                    Label(err, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.white)
                    Spacer()
                    Button("Dismiss") { ipc.lastError = nil }
                        .foregroundStyle(.white)
                }
                .padding(10)
                .background(Color.red.opacity(0.85), in: Rectangle())
            }
        }
    }
}

// Wrapper so it conforms to Identifiable for .sheet(item:)
private struct AuthorizationRequest: Identifiable {
    let fingerprint: String
    var id: String { fingerprint }
}

// MARK: - Clients Tab

private struct ClientsTab: View {
    @EnvironmentObject var ipc: IPCClient
    @State private var selection: ClientHandle? = nil

    var sortedClients: [IPCClient.ClientEntry] {
        Array(ipc.clients.values).sorted { $0.id < $1.id }
    }

    var body: some View {
        VStack(spacing: 0) {
            if ipc.clients.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No Clients")
                        .font(.headline)
                    Text("Add a client to start sharing your mouse and keyboard.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(sortedClients) { entry in
                            ClientRowView(handle: entry.id)
                                .environmentObject(ipc)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selection = selection == entry.id ? nil : entry.id
                                }
                                .background(selection == entry.id ? Color.accentColor.opacity(0.08) : Color.clear)
                            if entry.id != sortedClients.last?.id {
                                Divider().padding(.leading, 10)
                            }
                        }
                    }
                }
            }

            Divider()

            // Toolbar
            HStack {
                Button {
                    ipc.send(.Create)
                } label: {
                    Image(systemName: "plus")
                }
                .help("Add client")

                Button {
                    if let sel = selection {
                        ipc.send(.Delete(sel))
                        selection = nil
                    }
                } label: {
                    Image(systemName: "minus")
                }
                .help("Remove selected client")
                .disabled(selection == nil || ipc.clients.isEmpty)

                Spacer()

                Button("Save Configuration") {
                    ipc.send(.SaveConfiguration)
                }
                .help("Persist current configuration to disk")
            }
            .padding(8)
        }
    }
}

// MARK: - Network Tab

private struct NetworkTab: View {
    @EnvironmentObject var ipc: IPCClient
    @State private var portText: String = ""

    var body: some View {
        Form {
            Section("Listen Port") {
                HStack {
                    TextField("Port", text: $portText)
                        .frame(width: 80)
                        .onAppear { portText = String(ipc.port) }
                        .onChange(of: ipc.port, perform: { newPort in portText = String(newPort) })
                        .onSubmit { applyPort() }
                    Button("Apply") { applyPort() }
                }
                Text("UDP port the daemon listens on for incoming connections. Default: 4242.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Subsystems") {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Input Capture")
                            .font(.callout.bold())
                        Text("Captures mouse and keyboard input when cursor crosses a screen edge.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if ipc.captureStatus.isEnabled {
                        Label("Active", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Re-enable") { ipc.send(.EnableCapture) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                HStack {
                    VStack(alignment: .leading) {
                        Text("Input Emulation")
                            .font(.callout.bold())
                        Text("Replays received mouse and keyboard events on this machine.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if ipc.emulationStatus.isEnabled {
                        Label("Active", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Re-enable") { ipc.send(.EnableEmulation) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func applyPort() {
        guard let p = UInt16(portText) else { return }
        ipc.send(.ChangePort(p))
    }
}

// MARK: - Security Tab

private struct SecurityTab: View {
    @EnvironmentObject var ipc: IPCClient

    var body: some View {
        Form {
            Section("This Device") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Public Key Fingerprint")
                        .font(.callout.bold())
                    if ipc.fingerprint.isEmpty {
                        Text("Unavailable")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(ipc.fingerprint)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Authorized Devices") {
                if ipc.authorizedKeys.isEmpty {
                    Text("No authorized devices.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(ipc.authorizedKeys.sorted(by: { $0.key < $1.key })), id: \.key) { desc, fp in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(desc.isEmpty ? "Unnamed device" : desc)
                                    .font(.callout)
                                Text(fp)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                ipc.send(.RemoveAuthorizedKey(fp))
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}
