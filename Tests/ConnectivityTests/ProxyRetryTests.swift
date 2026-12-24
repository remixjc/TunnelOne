import XCTest
import TunnelOnePolicy
@testable import TunnelOneConnectivity

final class ProxyRetryTests: XCTestCase {
    let failure = SafetyProbe(name: "系统代理访问", ok: false, http: "000")
    let success = SafetyProbe(name: "系统代理访问", ok: true, http: "204")

    func testTLSRetryAndBudget() {
        let error = SystemProxyProbe.diagnostic(URLError(.secureConnectionFailed) as NSError, host: "example.org")
        XCTAssertTrue(error.message.contains("example.org"))
        XCTAssertTrue(error.message.contains("-1200"))
        XCTAssertTrue(error.retryable)
        var budgets: [TimeInterval] = []
        let result = SystemProxyProbe.probeWithRetry(timeout: 9, isCancelled: { false }) { budget in
            budgets.append(budget)
            return budgets.count == 1 ? (failure, true) : (success, false)
        }
        XCTAssertEqual(result, success)
        XCTAssertEqual(budgets.count, 2)
        XCTAssertLessThan(budgets.last!, 9)
        XCTAssertFalse(failure.failureDescription.contains("HTTP 000"))
    }

    func testRetryStopsAfterSecondFailureAndOnCancellation() {
        var calls = 0
        let result = SystemProxyProbe.probeWithRetry(timeout: 9, isCancelled: { false }) { _ in
            calls += 1
            return (failure, true)
        }
        XCTAssertEqual(calls, 2)
        XCTAssertFalse(result.ok)
        calls = 0
        let cancelled = SystemProxyProbe.probeWithRetry(timeout: 9, isCancelled: { calls > 0 }) { _ in
            calls += 1
            return (failure, true)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertFalse(cancelled.ok)
        XCTAssertFalse(SystemProxyProbe.diagnostic(URLError(.serverCertificateUntrusted) as NSError,
                                                    host: "example.org").retryable)
    }
}
