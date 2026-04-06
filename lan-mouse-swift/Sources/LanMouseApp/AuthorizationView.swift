import SwiftUI
import LanMouseIPC

// MARK: - AuthorizationView
//
// Sheet shown when an unknown device tries to connect.
// Allows the user to authorize (with a display name) or dismiss.

struct AuthorizationView: View {
    @EnvironmentObject var ipc: IPCClient
    @Environment(\.dismiss) private var dismiss

    let fingerprint: String
    @State private var description: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "person.badge.shield.checkmark")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading) {
                    Text("Connection Request")
                        .font(.title2.bold())
                    Text("A device wants to connect to this machine.")
                        .foregroundStyle(.secondary)
                }
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fingerprint")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(fingerprint)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            LabeledContent("Display Name") {
                TextField("e.g. Work Laptop", text: $description)
            }

            Text("Only authorize devices you recognize. Authorized devices can control your mouse and keyboard.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Button("Deny") {
                    ipc.pendingConnectionAttempt = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Authorize") {
                    ipc.send(.AuthorizeKey(description.isEmpty ? "Remote device" : description, fingerprint))
                    ipc.pendingConnectionAttempt = nil
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(fingerprint.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}
