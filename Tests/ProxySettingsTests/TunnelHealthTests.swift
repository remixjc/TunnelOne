import XCTest
@testable import TunnelOnePolicy

final class TunnelHealthTests: XCTestCase {
    func testDefaultPeerOnly() {
        let config = "public_key=a\nlast_handshake_time_sec=23\nallowed_ip=10.0.0.0/8\n"
        XCTAssertNil(TunnelHealth.defaultHandshake(config))
        XCTAssertEqual(TunnelHealth.defaultHandshake(config + "public_key=b\nlast_handshake_time_sec=0\nallowed_ip=0.0.0.0/0\n"), false)
        XCTAssertEqual(TunnelHealth.defaultHandshake(config + "public_key=b\nallowed_ip=0.0.0.0/0\nlast_handshake_time_sec=2\n"), true)
    }

    func testPathBounceAndReconnect() {
        var path = PhysicalPathFilter()
        XCTAssertFalse(path.schedule("en1"))
        XCTAssertFalse(path.schedule("en1"))
        XCTAssertTrue(path.schedule("en0"))
        XCTAssertFalse(path.schedule("en1"))
        XCTAssertFalse(path.schedule(nil))
        XCTAssertTrue(path.schedule("en1"))
        path.commit("en1")
        XCTAssertFalse(path.schedule("en1"))
    }

    func testRecoveryBoundAndNoFalseSuccess() throws {
        for success in [false, true] {
            let env = SystemProxySafetyStartTests.Environment()
            let policy = SystemProxySafetyStart(environment: env)
            let source = try policy.prepare()
            env.connect()
            env.directOK = false
            var attempts = 0
            let report = try policy.verifyStartup(source, interface: env.owner, checkDirect: true,
                isCancelled: { false }, health: {
                    TunnelHealth(handshake: true, traffic: (300, env.directOK ? 200 : 0))
                }, recover: { attempts += 1; env.directOK = success; return true },
                refresh: { source }, progress: { _ in })
            XCTAssertEqual(attempts, 1)
            XCTAssertEqual(report.checks.count, 4)
            XCTAssertEqual(report.result, success ? "connected-and-checked" : "failed")
            XCTAssertEqual(report.checks[1].ok, success)
        }
    }

    func testProxyRefreshDoesNotRebindHealthyTunnel() throws {
        let env = SystemProxySafetyStartTests.Environment()
        let policy = SystemProxySafetyStart(environment: env)
        let source = try policy.prepare()
        env.connect()
        env.proxyOK = false
        let report = try policy.verifyStartup(source, interface: env.owner, checkDirect: true,
            isCancelled: { false }, health: { TunnelHealth(handshake: true, traffic: (50, 50)) },
            recover: { XCTFail(); return false }, refresh: { env.proxyOK = true; return source }, progress: { _ in })
        XCTAssertEqual(report.result, "connected-and-checked")
    }
}
