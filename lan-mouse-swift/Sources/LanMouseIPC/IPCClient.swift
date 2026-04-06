import Foundation

// MARK: - IPCClient
//
// Connects to the lan-mouse daemon over its Unix domain socket at
// ~/Library/Caches/lan-mouse-socket.sock, exchanges newline-delimited JSON,
// and publishes decoded state as @Published properties for SwiftUI.
//
// Uses raw POSIX sockets (socket/connect/read/write) because NWConnection
// does not support connectionless Unix domain stream sockets without a custom
// TLS/TCP framer — the daemon speaks plain bytes, so BSD sockets are the
// simplest, most reliable path.
//
// All mutations to @Published properties happen on the MainActor.

@MainActor
public final class IPCClient: ObservableObject {

    // MARK: Published state

    @Published public var clients: [ClientHandle: ClientEntry] = [:]
    @Published public var captureStatus: Status = .Disabled
    @Published public var emulationStatus: Status = .Disabled
    @Published public var port: UInt16 = 4242
    @Published public var fingerprint: String = ""
    @Published public var authorizedKeys: [String: String] = [:]
    /// Set when the daemon reports a ConnectionAttempt — cleared after the user acts.
    @Published public var pendingConnectionAttempt: String? = nil
    @Published public var isConnected: Bool = false
    @Published public var lastError: String? = nil
    /// Most recent device lifecycle event (connected/entered/disconnected) for display.
    @Published public var lastDeviceEvent: DeviceEvent? = nil

    // MARK: Public types

    public struct ClientEntry: Identifiable, Sendable, Equatable {
        public let id: ClientHandle
        public var config: ClientConfig
        public var state: ClientState
    }

    // MARK: Private state

    /// Raw file descriptor; -1 when not connected.
    private var fd: Int32 = -1
    /// FileHandle wrapping fd for async reads.
    private var readHandle: FileHandle?
    private var receiveBuffer = Data()
    private static let newline = UInt8(ascii: "\n")
    private var reconnectTask: Task<Void, Never>?

    // MARK: Init

    public init() {}

    // MARK: Connection lifecycle

    /// Start the persistent reconnect loop. Safe to call multiple times — only one loop runs at a time.
    public func startReconnectLoop() {
        guard reconnectTask == nil else { return }
        reconnectTask = Task { @MainActor [weak self] in
            while true {
                guard let self else { return }
                if !self.isConnected {
                    await self.connectOnce()
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Single connection attempt. Returns true on success.
    @discardableResult
    public func connectOnce() async -> Bool {
        // Run the blocking connect() on a background thread.
        let socketPath = Self.socketPath()
        let result = await Task.detached(priority: .utility) {
            Self.posixConnect(path: socketPath)
        }.value

        switch result {
        case .success(let newFd):
            self.fd = newFd
            self.isConnected = true
            self.lastError = nil
            self.startReceiving()
            self.send(.Sync)
            return true
        case .failure(let err):
            // Don't surface transient connection errors while daemon hasn't started yet.
            _ = err
            return false
        }
    }

    public func disconnect() {
        stopReceiving()   // closes fd and nils readHandle
        isConnected = false
    }

    // MARK: Send

    public func send(_ request: FrontendRequest) {
        guard fd >= 0 else {
            lastError = "Not connected to the daemon."
            return
        }
        do {
            let encoder = JSONEncoder()
            var data = try encoder.encode(request)
            data.append(Self.newline)
            let currentFd = fd
            // Fire-and-forget on background queue — write() is synchronous.
            DispatchQueue.global(qos: .utility).async {
                data.withUnsafeBytes { ptr in
                    guard let base = ptr.baseAddress else { return }
                    var sent = 0
                    while sent < data.count {
                        let n = Darwin.write(currentFd, base.advanced(by: sent), data.count - sent)
                        if n <= 0 { break }
                        sent += n
                    }
                }
            }
        } catch {
            lastError = "Encode error: \(error)"
        }
    }

    // MARK: Private — receiving

    private func startReceiving() {
        receiveBuffer = Data()
        guard fd >= 0 else { return }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        self.readHandle = handle
        scheduleRead(handle: handle, capturedFd: fd)
    }

    /// Stop receiving and close the socket, interrupting any in-flight read().
    /// After this call fd is -1 and readHandle is nil.
    private func stopReceiving() {
        readHandle = nil
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }

    /// Schedule a single async read; re-schedules itself until disconnected.
    private func scheduleRead(handle: FileHandle, capturedFd: Int32) {
        let bufSize = 65536
        Task.detached(priority: .utility) { [weak self] in
            // Read a chunk. read() blocks until data is available or EOF/error.
            let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bufSize)
            defer { buf.deallocate() }
            let n = Darwin.read(capturedFd, buf, bufSize)
            let chunk: Data? = n > 0 ? Data(bytes: buf, count: n) : nil
            let isEOF = n == 0
            let readError = n < 0

            await MainActor.run { [weak self] in
                guard let self else { return }
                // Make sure we're still using the same fd — disconnect() may have swapped it.
                guard self.fd == capturedFd else { return }

                if let chunk {
                    self.receiveBuffer.append(chunk)
                    self.drainLines()
                }

                if isEOF || readError {
                    if readError {
                        let e = String(cString: strerror(errno))
                        self.lastError = "Read error: \(e)"
                    }
                    // Socket closed — clean up and let reconnect loop retry.
                    Darwin.close(capturedFd)
                    self.fd = -1
                    self.readHandle = nil
                    self.isConnected = false
                    return
                }

                // Schedule the next read.
                self.scheduleRead(handle: handle, capturedFd: capturedFd)
            }
        }
    }

    // MARK: Private — line parsing

    private func drainLines() {
        while let idx = receiveBuffer.firstIndex(of: Self.newline) {
            let lineData = receiveBuffer[receiveBuffer.startIndex..<idx]
            receiveBuffer = Data(receiveBuffer[receiveBuffer.index(after: idx)...])
            guard !lineData.isEmpty else { continue }
            do {
                let event = try JSONDecoder().decode(FrontendEvent.self, from: lineData)
                handleEvent(event)
            } catch {
                let msg = "Decode error: \(error) — raw: \(String(data: lineData, encoding: .utf8) ?? "<binary>")"
                fputs("[LanMouse] \(msg)\n", stderr)
                lastError = msg
            }
        }
    }

    // MARK: Private — event dispatch

    private func handleEvent(_ event: FrontendEvent) {
        fputs("[LanMouse] event: \(event)\n", stderr)
        switch event {
        case .Created(let handle, let config, let state):
            clients[handle] = ClientEntry(id: handle, config: config, state: state)

        case .State(let handle, let config, let state):
            clients[handle] = ClientEntry(id: handle, config: config, state: state)

        case .Deleted(let handle):
            clients.removeValue(forKey: handle)

        case .NoSuchClient(let handle):
            lastError = "No such client: \(handle)"

        case .Enumerate(let list):
            var updated: [ClientHandle: ClientEntry] = [:]
            for (handle, config, state) in list {
                updated[handle] = ClientEntry(id: handle, config: config, state: state)
            }
            clients = updated

        case .PortChanged(let newPort, let reason):
            if let reason {
                lastError = "Port change failed: \(reason)"
            } else {
                port = newPort
            }

        case .Error(let msg):
            lastError = msg

        case .CaptureStatus(let s):
            captureStatus = s

        case .EmulationStatus(let s):
            emulationStatus = s

        case .AuthorizedUpdated(let map):
            authorizedKeys = map

        case .PublicKeyFingerprint(let fp):
            fingerprint = fp

        case .DeviceConnected(let addr, let fp):
            lastDeviceEvent = .connected(addr: addr, fingerprint: fp)

        case .DeviceEntered(let fp, let addr, let pos):
            lastDeviceEvent = .entered(fingerprint: fp, addr: addr, pos: pos)

        case .IncomingDisconnected(let addr):
            lastDeviceEvent = .disconnected(addr: addr)

        case .ConnectionAttempt(let fp):
            pendingConnectionAttempt = fp
        }
    }

    // MARK: Private — POSIX connect

    nonisolated private static func posixConnect(path: String) -> Result<Int32, Error> {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            return .failure(POSIXError(.init(rawValue: errno) ?? .ENOTSUP))
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)

        let pathBytes = path.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            Darwin.close(fd)
            return .failure(POSIXError(.ENAMETOOLONG))
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { dst in
            pathBytes.withUnsafeBytes { src in
                dst.copyMemory(from: UnsafeRawBufferPointer(start: src.baseAddress, count: min(src.count, dst.count)))
            }
        }

        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sptr in
                Darwin.connect(fd, sptr, addrLen)
            }
        }

        if result != 0 {
            Darwin.close(fd)
            return .failure(POSIXError(.init(rawValue: errno) ?? .ECONNREFUSED))
        }

        return .success(fd)
    }

    // MARK: Socket path

    static func socketPath() -> String {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        return (home as NSString).appendingPathComponent("Library/Caches/lan-mouse-socket.sock")
    }
}
