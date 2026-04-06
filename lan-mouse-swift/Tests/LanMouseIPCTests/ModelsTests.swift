import XCTest
import Foundation
@testable import LanMouseIPC

// MARK: - FrontendRequest encoding tests
//
// These verify that Swift encodes FrontendRequest variants to the exact JSON
// format that Rust's serde produces, so the daemon can decode them.
//
// Note: requires Xcode SDK (XCTest framework). Run with:
//   xcodebuild test -scheme LanMouseIPCTests
// or on CI GitHub Actions macOS runners (which have Xcode):
//   swift test --package-path lan-mouse-swift

final class FrontendRequestTests: XCTestCase {

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    // MARK: Unit / null variants

    func testCreate() throws {
        XCTAssertEqual(try encode(.Create), #"{"Create":null}"#)
    }

    func testEnumerate() throws {
        XCTAssertEqual(try encode(.Enumerate), #"{"Enumerate":[]}"#)
    }

    func testEnableCapture() throws {
        XCTAssertEqual(try encode(.EnableCapture), #"{"EnableCapture":null}"#)
    }

    func testEnableEmulation() throws {
        XCTAssertEqual(try encode(.EnableEmulation), #"{"EnableEmulation":null}"#)
    }

    func testSync() throws {
        XCTAssertEqual(try encode(.Sync), #"{"Sync":null}"#)
    }

    func testSaveConfiguration() throws {
        XCTAssertEqual(try encode(.SaveConfiguration), #"{"SaveConfiguration":null}"#)
    }

    // MARK: Single-value variants

    func testDelete() throws {
        XCTAssertEqual(try encode(.Delete(42)), #"{"Delete":42}"#)
    }

    func testChangePort() throws {
        XCTAssertEqual(try encode(.ChangePort(4242)), #"{"ChangePort":4242}"#)
    }

    func testResolveDns() throws {
        XCTAssertEqual(try encode(.ResolveDns(7)), #"{"ResolveDns":7}"#)
    }

    func testRemoveAuthorizedKey() throws {
        XCTAssertEqual(try encode(.RemoveAuthorizedKey("abcd1234")), #"{"RemoveAuthorizedKey":"abcd1234"}"#)
    }

    // MARK: Tuple variants

    func testActivateTrue() throws {
        XCTAssertEqual(try encode(.Activate(3, true)), #"{"Activate":[3,true]}"#)
    }

    func testActivateFalse() throws {
        XCTAssertEqual(try encode(.Activate(3, false)), #"{"Activate":[3,false]}"#)
    }

    func testUpdateHostnameSome() throws {
        XCTAssertEqual(try encode(.UpdateHostname(1, "laptop.local")), #"{"UpdateHostname":[1,"laptop.local"]}"#)
    }

    func testUpdateHostnameNone() throws {
        XCTAssertEqual(try encode(.UpdateHostname(1, nil)), #"{"UpdateHostname":[1,null]}"#)
    }

    func testUpdatePort() throws {
        XCTAssertEqual(try encode(.UpdatePort(2, 9090)), #"{"UpdatePort":[2,9090]}"#)
    }

    func testUpdatePositionLeft() throws {
        XCTAssertEqual(try encode(.UpdatePosition(5, .left)), #"{"UpdatePosition":[5,"left"]}"#)
    }

    func testUpdatePositionRight() throws {
        XCTAssertEqual(try encode(.UpdatePosition(5, .right)), #"{"UpdatePosition":[5,"right"]}"#)
    }

    func testUpdateFixIps() throws {
        XCTAssertEqual(try encode(.UpdateFixIps(4, ["192.168.1.1", "10.0.0.2"])), #"{"UpdateFixIps":[4,["192.168.1.1","10.0.0.2"]]}"#)
    }

    func testUpdateFixIpsEmpty() throws {
        XCTAssertEqual(try encode(.UpdateFixIps(4, [])), #"{"UpdateFixIps":[4,[]]}"#)
    }

    func testAuthorizeKey() throws {
        XCTAssertEqual(try encode(.AuthorizeKey("Work Laptop", "deadbeef")), #"{"AuthorizeKey":["Work Laptop","deadbeef"]}"#)
    }

    func testUpdateEnterHookSome() throws {
        XCTAssertEqual(try encode(.UpdateEnterHook(6, "notify-send entered")), #"{"UpdateEnterHook":[6,"notify-send entered"]}"#)
    }

    func testUpdateEnterHookNone() throws {
        XCTAssertEqual(try encode(.UpdateEnterHook(6, nil)), #"{"UpdateEnterHook":[6,null]}"#)
    }

    // MARK: Helper

    private func encode(_ req: FrontendRequest) throws -> String {
        let data = try encoder.encode(req)
        return String(data: data, encoding: .utf8)!
    }
}

// MARK: - FrontendEvent decoding tests

final class FrontendEventTests: XCTestCase {

    private let decoder = JSONDecoder()

    private func decode(_ json: String) throws -> FrontendEvent {
        try decoder.decode(FrontendEvent.self, from: Data(json.utf8))
    }

    func testCreated() throws {
        let json = """
        {"Created":[1,{"hostname":"macbook","fix_ips":[],"port":4242,"pos":"right","cmd":null},{"active":true,"active_addr":null,"alive":true,"dns_ips":[],"ips":[],"has_pressed_keys":false,"resolving":false}]}
        """
        let event = try decode(json)
        guard case .Created(let handle, let config, let state) = event else {
            return XCTFail("Expected .Created")
        }
        XCTAssertEqual(handle, 1)
        XCTAssertEqual(config.hostname, "macbook")
        XCTAssertEqual(config.pos, .right)
        XCTAssertEqual(config.port, 4242)
        XCTAssertTrue(state.active)
        XCTAssertTrue(state.alive)
    }

    func testDeleted() throws {
        let event = try decode(#"{"Deleted":7}"#)
        guard case .Deleted(let handle) = event else { return XCTFail("Expected .Deleted") }
        XCTAssertEqual(handle, 7)
    }

    func testPortChanged() throws {
        let event = try decode(#"{"PortChanged":[9000,null]}"#)
        guard case .PortChanged(let port, let reason) = event else { return XCTFail("Expected .PortChanged") }
        XCTAssertEqual(port, 9000)
        XCTAssertNil(reason)
    }

    func testPortChangedWithError() throws {
        let event = try decode(#"{"PortChanged":[9000,"already in use"]}"#)
        guard case .PortChanged(_, let reason) = event else { return XCTFail("Expected .PortChanged") }
        XCTAssertEqual(reason, "already in use")
    }

    func testCaptureStatusEnabled() throws {
        let event = try decode(#"{"CaptureStatus":"Enabled"}"#)
        guard case .CaptureStatus(let s) = event else { return XCTFail("Expected .CaptureStatus") }
        XCTAssertTrue(s.isEnabled)
    }

    func testEmulationStatusDisabled() throws {
        let event = try decode(#"{"EmulationStatus":"Disabled"}"#)
        guard case .EmulationStatus(let s) = event else { return XCTFail("Expected .EmulationStatus") }
        XCTAssertFalse(s.isEnabled)
    }

    func testPublicKeyFingerprint() throws {
        let event = try decode(#"{"PublicKeyFingerprint":"AA:BB:CC:DD"}"#)
        guard case .PublicKeyFingerprint(let fp) = event else { return XCTFail("Expected .PublicKeyFingerprint") }
        XCTAssertEqual(fp, "AA:BB:CC:DD")
    }

    func testAuthorizedUpdated() throws {
        let event = try decode(#"{"AuthorizedUpdated":{"Work Laptop":"AA:BB"}}"#)
        guard case .AuthorizedUpdated(let map) = event else { return XCTFail("Expected .AuthorizedUpdated") }
        XCTAssertEqual(map["Work Laptop"], "AA:BB")
    }

    func testConnectionAttempt() throws {
        let event = try decode(#"{"ConnectionAttempt":{"fingerprint":"DE:AD:BE:EF"}}"#)
        guard case .ConnectionAttempt(let fp) = event else { return XCTFail("Expected .ConnectionAttempt") }
        XCTAssertEqual(fp, "DE:AD:BE:EF")
    }

    func testDeviceConnected() throws {
        let event = try decode(#"{"DeviceConnected":{"addr":"192.168.1.5:4242","fingerprint":"AA:BB"}}"#)
        guard case .DeviceConnected(let addr, let fp) = event else { return XCTFail("Expected .DeviceConnected") }
        XCTAssertEqual(addr, "192.168.1.5:4242")
        XCTAssertEqual(fp, "AA:BB")
    }

    func testDeviceEntered() throws {
        let event = try decode(#"{"DeviceEntered":{"fingerprint":"AA:BB","addr":"10.0.0.1:4242","pos":"left"}}"#)
        guard case .DeviceEntered(let fp, let addr, let pos) = event else { return XCTFail("Expected .DeviceEntered") }
        XCTAssertEqual(fp, "AA:BB")
        XCTAssertEqual(addr, "10.0.0.1:4242")
        XCTAssertEqual(pos, .left)
    }

    func testEnumerateClients() throws {
        let json = """
        {"Enumerate":[[2,{"hostname":null,"fix_ips":["10.0.0.1"],"port":4242,"pos":"bottom","cmd":null},{"active":false,"active_addr":null,"alive":false,"dns_ips":[],"ips":[],"has_pressed_keys":false,"resolving":false}]]}
        """
        let event = try decode(json)
        guard case .Enumerate(let list) = event else { return XCTFail("Expected .Enumerate") }
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].0, 2)
        XCTAssertNil(list[0].1.hostname)
        XCTAssertEqual(list[0].1.fix_ips, ["10.0.0.1"])
        XCTAssertEqual(list[0].1.pos, .bottom)
    }

    func testError() throws {
        let event = try decode(#"{"Error":"something went wrong"}"#)
        guard case .Error(let msg) = event else { return XCTFail("Expected .Error") }
        XCTAssertEqual(msg, "something went wrong")
    }
}

// MARK: - Position tests

final class PositionTests: XCTestCase {

    func testOpposite() {
        XCTAssertEqual(Position.left.opposite, .right)
        XCTAssertEqual(Position.right.opposite, .left)
        XCTAssertEqual(Position.top.opposite, .bottom)
        XCTAssertEqual(Position.bottom.opposite, .top)
    }

    func testRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for pos in Position.allCases {
            let data = try encoder.encode(pos)
            let decoded = try decoder.decode(Position.self, from: data)
            XCTAssertEqual(decoded, pos)
        }
    }
}
