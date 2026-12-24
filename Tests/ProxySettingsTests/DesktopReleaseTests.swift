import XCTest
@testable import TunnelOnePolicy

final class DesktopReleaseTests: XCTestCase {
    private func release(_ version: String, draft: Bool = false, signed: Bool = true) -> String {
        let suffix = signed ? "signed" : "preview"
        return """
        {"tag_name":"v\(version)","draft":\(draft),"prerelease":true,
         "assets":[{"name":"TunnelOne-\(version)-macOS-universal-\(suffix).dmg","state":"uploaded"}]}
        """
    }

    func testSignedBetaAndNumericOrdering() throws {
        let entries = [release("0.10.1"), release("0.9.9"), release("3.0.0", draft: true),
                       release("4.0.0", signed: false), release("10.0.0/evil"), release("12.0.1-rc")]
        let data = Data(("[" + entries.joined(separator: ",") + "]").utf8)
        let update = try XCTUnwrap(DesktopRelease.update(in: data, current: "0.9.10"))
        XCTAssertTrue(update.prerelease)
        XCTAssertEqual(update.page.absoluteString, "https://github.com/remixjc/TunnelOne/releases/tag/v0.10.1")
        XCTAssertNil(try DesktopRelease.update(in: data, current: "0.10.1"))
        XCTAssertNil(try DesktopRelease.update(in: data, current: "1.0.0"))
    }

    func testMissingOrInvalidFeedIsNotUpToDate() {
        for feed in ["[]", "invalid", "[\(release("1.0.1", signed: false))]"] {
            XCTAssertThrowsError(try DesktopRelease.update(in: Data(feed.utf8), current: "0.4.1"))
        }
    }

    private func reply(_ request: URLRequest, status: Int = 200, body: String = "",
                       type: String = "application/json") -> (Data, HTTPURLResponse) {
        let headers = ["Content-Type": type, "Content-Length": "12345"]
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status,
                                                httpVersion: nil, headerFields: headers)!)
    }

    func testDirectCurrentVersionSkipsMirrorAndProbes() async throws {
        var calls = 0
        let result = try await DesktopRelease.check(current: "0.4.1") { request in
            calls += 1
            XCTAssertEqual(request.url?.host, "api.github.com")
            return self.reply(request, body: "[\(self.release("0.4.1"))]")
        }
        XCTAssertNil(result.release)
        XCTAssertEqual(result.source, .github)
        XCTAssertEqual(calls, 1)
    }

    func testFeedFallbackDoesNotForceProxyDownload() async throws {
        var requests = [String]()
        let result = try await DesktopRelease.check(current: "0.4.0") { request in
            requests.append(request.httpMethod! + " " + request.url!.absoluteString)
            switch request.url?.host {
            case "api.github.com": return self.reply(request, status: 403)
            case "gh-proxy.com": return self.reply(request, body: "[\(self.release("0.4.1"))]")
            default: return self.reply(request, type: "application/octet-stream")
            }
        }
        XCTAssertEqual(requests, [
            "GET https://api.github.com/repos/remixjc/TunnelOne/releases?per_page=30",
            "GET https://gh-proxy.com/https://api.github.com/repos/remixjc/TunnelOne/releases?per_page=30",
            "HEAD https://github.com/remixjc/TunnelOne/releases/download/v0.4.1/TunnelOne-0.4.1-macOS-universal-signed.dmg"
        ])
        XCTAssertEqual(result.source, .proxy)
        XCTAssertEqual(result.download, .github)
    }

    func testDownloadFallbackAndNoWorkingRoute() async throws {
        for available in [true, false] {
            let result = try await DesktopRelease.check(current: "0.4.0") { request in
                if request.httpMethod == "GET" {
                    return self.reply(request, body: "[\(self.release("0.4.1"))]")
                }
                if request.url?.host == "github.com" { throw URLError(.timedOut) }
                XCTAssertEqual(request.url?.absoluteString,
                    "https://gh-proxy.com/https://github.com/remixjc/TunnelOne/releases/download/v0.4.1/TunnelOne-0.4.1-macOS-universal-signed.dmg")
                return self.reply(request, type: available ? "application/octet-stream" : "text/html")
            }
            XCTAssertEqual(result.source, .github)
            XCTAssertEqual(result.download, available ? .proxy : nil)
            XCTAssertEqual(result.release?.version, "0.4.1")
        }
    }

    func testUnusableFeedsFailClosed() async throws {
        var calls = 0
        do {
            _ = try await DesktopRelease.check(current: "0.4.0") { request in
                calls += 1
                return self.reply(request, body: calls == 1 ? "<html>" : "[\(self.release("1.0.0/evil"))]")
            }
            XCTFail("Expected failure")
        } catch DesktopRelease.Failure.unavailable {
            XCTAssertEqual(calls, 2)
        }
    }
}
