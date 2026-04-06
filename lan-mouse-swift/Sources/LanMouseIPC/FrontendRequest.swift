import Foundation

// MARK: - FrontendRequest
//
// Mirrors the Rust enum `FrontendRequest` in lan-mouse-ipc/src/lib.rs.
//
// Rust's serde default (externally tagged) serialises enum variants as:
//   {"VariantName": <payload>}
// Unit variants become {"VariantName": null}.
// Tuple variants: single value → {"Variant": value}; multiple → {"Variant": [v1,v2]}
//
// We implement Codable by hand for the mixed-payload enum.

public enum FrontendRequest: Sendable {
    /// Activate (true) or deactivate (false) a client.
    case Activate(ClientHandle, Bool)
    /// Add a new client with default settings.
    case Create
    /// Change the UDP listen port.
    case ChangePort(UInt16)
    /// Delete a client.
    case Delete(ClientHandle)
    /// Request an enumeration of all clients.
    case Enumerate
    /// Trigger DNS resolution for a client.
    case ResolveDns(ClientHandle)
    /// Update the hostname field.
    case UpdateHostname(ClientHandle, String?)
    /// Update per-client UDP port.
    case UpdatePort(ClientHandle, UInt16)
    /// Update screen edge position.
    case UpdatePosition(ClientHandle, Position)
    /// Update fixed IP list.
    case UpdateFixIps(ClientHandle, [String])
    /// Re-enable input capture after it was disabled.
    case EnableCapture
    /// Re-enable input emulation after it was disabled.
    case EnableEmulation
    /// Ask the daemon to broadcast its full current state.
    case Sync
    /// Authorize a remote device by fingerprint. (description, fingerprint)
    case AuthorizeKey(String, String)
    /// Remove an authorized fingerprint.
    case RemoveAuthorizedKey(String)
    /// Update the enter-hook shell command for a client.
    case UpdateEnterHook(ClientHandle, String?)
    /// Persist current configuration to disk.
    case SaveConfiguration
}

// MARK: Encodable

extension FrontendRequest: Encodable {
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: RawCodingKey.self)
        switch self {
        case .Activate(let handle, let active):
            try container.encode([AnyCodable(handle), AnyCodable(active)], forKey: .init("Activate"))
        case .Create:
            try container.encodeNil(forKey: .init("Create"))
        case .ChangePort(let port):
            try container.encode(port, forKey: .init("ChangePort"))
        case .Delete(let handle):
            try container.encode(handle, forKey: .init("Delete"))
        case .Enumerate:
            // Rust: Enumerate() — serialises as {"Enumerate": []}
            try container.encode([String](), forKey: .init("Enumerate"))
        case .ResolveDns(let handle):
            try container.encode(handle, forKey: .init("ResolveDns"))
        case .UpdateHostname(let handle, let hostname):
            try container.encode([AnyCodable(handle), AnyCodable(hostname)], forKey: .init("UpdateHostname"))
        case .UpdatePort(let handle, let port):
            try container.encode([AnyCodable(handle), AnyCodable(port)], forKey: .init("UpdatePort"))
        case .UpdatePosition(let handle, let pos):
            try container.encode([AnyCodable(handle), AnyCodable(pos.rawValue)], forKey: .init("UpdatePosition"))
        case .UpdateFixIps(let handle, let ips):
            try container.encode([AnyCodable(handle), AnyCodable(ips)], forKey: .init("UpdateFixIps"))
        case .EnableCapture:
            try container.encodeNil(forKey: .init("EnableCapture"))
        case .EnableEmulation:
            try container.encodeNil(forKey: .init("EnableEmulation"))
        case .Sync:
            try container.encodeNil(forKey: .init("Sync"))
        case .AuthorizeKey(let desc, let fp):
            try container.encode([AnyCodable(desc), AnyCodable(fp)], forKey: .init("AuthorizeKey"))
        case .RemoveAuthorizedKey(let fp):
            try container.encode(fp, forKey: .init("RemoveAuthorizedKey"))
        case .UpdateEnterHook(let handle, let cmd):
            try container.encode([AnyCodable(handle), AnyCodable(cmd)], forKey: .init("UpdateEnterHook"))
        case .SaveConfiguration:
            try container.encodeNil(forKey: .init("SaveConfiguration"))
        }
    }
}
