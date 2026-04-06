import Foundation

// MARK: - FrontendEvent
//
// Mirrors the Rust enum `FrontendEvent` in lan-mouse-ipc/src/lib.rs.
// Decoded from newline-delimited JSON sent by the daemon.

public enum FrontendEvent: Sendable {
    /// A new client was created.
    case Created(ClientHandle, ClientConfig, ClientState)
    /// No such client exists.
    case NoSuchClient(ClientHandle)
    /// Client state/config changed.
    case State(ClientHandle, ClientConfig, ClientState)
    /// A client was deleted.
    case Deleted(ClientHandle)
    /// Listen port changed; optional error reason if it failed.
    case PortChanged(UInt16, String?)
    /// Full client list (initial sync).
    case Enumerate([(ClientHandle, ClientConfig, ClientState)])
    /// Generic error notification from the daemon.
    case Error(String)
    /// Input capture subsystem status changed.
    case CaptureStatus(Status)
    /// Input emulation subsystem status changed.
    case EmulationStatus(Status)
    /// Authorized key map was updated: [description: fingerprint]
    case AuthorizedUpdated([String: String])
    /// This device's DTLS public-key fingerprint.
    case PublicKeyFingerprint(String)
    /// A new remote device connected.
    case DeviceConnected(addr: String, fingerprint: String)
    /// An incoming device crossed a screen edge.
    case DeviceEntered(fingerprint: String, addr: String, pos: Position)
    /// An incoming device disconnected.
    case IncomingDisconnected(String)
    /// An unknown device wants to connect (approval required).
    case ConnectionAttempt(fingerprint: String)
}

// MARK: Decodable

extension FrontendEvent: Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: RawCodingKey.self)
        guard let key = container.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Expected a keyed FrontendEvent variant"))
        }
        switch key.stringValue {
        case "Created":
            var arr = try container.nestedUnkeyedContainer(forKey: key)
            let handle = try arr.decode(ClientHandle.self)
            let config = try arr.decode(ClientConfig.self)
            let state  = try arr.decode(ClientState.self)
            self = .Created(handle, config, state)

        case "NoSuchClient":
            let handle = try container.decode(ClientHandle.self, forKey: key)
            self = .NoSuchClient(handle)

        case "State":
            var arr = try container.nestedUnkeyedContainer(forKey: key)
            let handle = try arr.decode(ClientHandle.self)
            let config = try arr.decode(ClientConfig.self)
            let state  = try arr.decode(ClientState.self)
            self = .State(handle, config, state)

        case "Deleted":
            let handle = try container.decode(ClientHandle.self, forKey: key)
            self = .Deleted(handle)

        case "PortChanged":
            var arr = try container.nestedUnkeyedContainer(forKey: key)
            let port   = try arr.decode(UInt16.self)
            let reason = try arr.decodeIfPresent(String.self)
            self = .PortChanged(port, reason)

        case "Enumerate":
            // Array of [handle, config, state] tuples
            var arr = try container.nestedUnkeyedContainer(forKey: key)
            var clients: [(ClientHandle, ClientConfig, ClientState)] = []
            while !arr.isAtEnd {
                var tuple = try arr.nestedUnkeyedContainer()
                let handle = try tuple.decode(ClientHandle.self)
                let config = try tuple.decode(ClientConfig.self)
                let state  = try tuple.decode(ClientState.self)
                clients.append((handle, config, state))
            }
            self = .Enumerate(clients)

        case "Error":
            let msg = try container.decode(String.self, forKey: key)
            self = .Error(msg)

        case "CaptureStatus":
            let status = try container.decode(Status.self, forKey: key)
            self = .CaptureStatus(status)

        case "EmulationStatus":
            let status = try container.decode(Status.self, forKey: key)
            self = .EmulationStatus(status)

        case "AuthorizedUpdated":
            let map = try container.decode([String: String].self, forKey: key)
            self = .AuthorizedUpdated(map)

        case "PublicKeyFingerprint":
            let fp = try container.decode(String.self, forKey: key)
            self = .PublicKeyFingerprint(fp)

        case "DeviceConnected":
            let inner = try container.nestedContainer(keyedBy: RawCodingKey.self, forKey: key)
            let addr = try inner.decode(String.self, forKey: .init("addr"))
            let fp   = try inner.decode(String.self, forKey: .init("fingerprint"))
            self = .DeviceConnected(addr: addr, fingerprint: fp)

        case "DeviceEntered":
            let inner = try container.nestedContainer(keyedBy: RawCodingKey.self, forKey: key)
            let fp   = try inner.decode(String.self, forKey: .init("fingerprint"))
            let addr = try inner.decode(String.self, forKey: .init("addr"))
            let pos  = try inner.decode(Position.self, forKey: .init("pos"))
            self = .DeviceEntered(fingerprint: fp, addr: addr, pos: pos)

        case "IncomingDisconnected":
            let addr = try container.decode(String.self, forKey: key)
            self = .IncomingDisconnected(addr)

        case "ConnectionAttempt":
            let inner = try container.nestedContainer(keyedBy: RawCodingKey.self, forKey: key)
            let fp = try inner.decode(String.self, forKey: .init("fingerprint"))
            self = .ConnectionAttempt(fingerprint: fp)

        default:
            throw DecodingError.dataCorrupted(.init(
                codingPath: [key],
                debugDescription: "Unknown FrontendEvent variant: \(key.stringValue)"
            ))
        }
    }
}
