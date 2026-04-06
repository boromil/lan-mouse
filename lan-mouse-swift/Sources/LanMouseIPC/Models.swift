import Foundation

// MARK: - Core types mirroring lan-mouse-ipc/src/lib.rs

public typealias ClientHandle = UInt64

/// Screen edge where a client sits.
/// Serialised as lowercase strings: "left", "right", "top", "bottom".
public enum Position: String, Codable, CaseIterable, Sendable, Equatable {
    case left
    case right
    case top
    case bottom

    public var opposite: Position {
        switch self {
        case .left:   return .right
        case .right:  return .left
        case .top:    return .bottom
        case .bottom: return .top
        }
    }

    public var label: String {
        switch self {
        case .left:   return "Left"
        case .right:  return "Right"
        case .top:    return "Top"
        case .bottom: return "Bottom"
        }
    }
}

/// Capture / emulation subsystem status.
public enum Status: String, Codable, Sendable, Equatable {
    case Disabled
    case Enabled

    public var isEnabled: Bool { self == .Enabled }
}

/// Per-client configuration set by the user.
public struct ClientConfig: Codable, Sendable, Equatable {
    /// Remote hostname, if set.
    public var hostname: String?
    /// User-supplied fixed IPs (serialised as strings by serde).
    public var fix_ips: [String]
    /// UDP port to connect to on the remote (default 4242).
    public var port: UInt16
    /// Which screen edge this client sits on.
    public var pos: Position
    /// Optional shell command to run when entering this client.
    public var cmd: String?

    public init(
        hostname: String? = nil,
        fix_ips: [String] = [],
        port: UInt16 = 4242,
        pos: Position = .left,
        cmd: String? = nil
    ) {
        self.hostname = hostname
        self.fix_ips = fix_ips
        self.port = port
        self.pos = pos
        self.cmd = cmd
    }
}

/// Runtime state of a client, maintained by the daemon.
public struct ClientState: Codable, Sendable, Equatable {
    /// Whether events should flow to/from this client.
    public var active: Bool
    /// The socket address last seen for this client (string form of SocketAddr).
    public var active_addr: String?
    /// Whether the client is reachable.
    public var alive: Bool
    /// IPs resolved from DNS.
    public var dns_ips: [String]
    /// All known IPs for this client.
    public var ips: [String]   // HashSet serialises to JSON array
    /// Client currently has keys pressed (affects disconnect behaviour).
    public var has_pressed_keys: Bool
    /// DNS resolution is in progress.
    public var resolving: Bool

    public init() {
        self.active = false
        self.active_addr = nil
        self.alive = false
        self.dns_ips = []
        self.ips = []
        self.has_pressed_keys = false
        self.resolving = false
    }
}

/// A transient device lifecycle event surfaced to the UI as a brief notification.
public enum DeviceEvent: Sendable, Equatable {
    case connected(addr: String, fingerprint: String)
    case entered(fingerprint: String, addr: String, pos: Position)
    case disconnected(addr: String)
}
