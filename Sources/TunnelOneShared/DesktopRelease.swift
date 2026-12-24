// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Only offer published releases containing a signed macOS package.
struct DesktopRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let state: String
    }

    let tagName: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    var version: String { String(tagName.dropFirst()) }
    var page: URL { URL(string: "https://github.com/remixjc/TunnelOne/releases/tag/" + tagName)! }

    private static func components(_ value: String) -> [Int]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
              numbers.map(String.init).joined(separator: ".") == value else { return nil }
        return numbers
    }

    enum Failure: Error { case unavailable }

    enum Route: CaseIterable {
        case github, proxy

        func url(_ original: URL) -> URL {
            self == .github ? original : URL(string: "https://gh-proxy.com/" + original.absoluteString)!
        }
    }

    struct CheckResult {
        let release: DesktopRelease?
        let source: Route
        let download: Route?
    }

    var installer: URL {
        URL(string: "https://github.com/remixjc/TunnelOne/releases/download/\(tagName)/TunnelOne-\(version)-macOS-universal-signed.dmg")!
    }

    private final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            // The official installer redirects to GitHub's asset CDN. Never follow feed or mirror redirects.
            guard task.originalRequest?.httpMethod == "HEAD", response.url?.host == "github.com",
                  request.url?.scheme == "https", request.url?.host == "release-assets.githubusercontent.com" else {
                completionHandler(nil)
                return
            }
            var probe = request
            probe.httpMethod = "HEAD"
            completionHandler(probe)
        }
    }

    static func check(current: String) async throws -> CheckResult {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 10
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration, delegate: RedirectPolicy(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        return try await check(current: current) { request in
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                bytes.task.cancel()
                throw Failure.unavailable
            }
            if request.httpMethod == "HEAD" { return (Data(), http) }
            // Bound the response even if the mirror omits Content-Length.
            let limit = 4 * 1024 * 1024
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else {
                    bytes.task.cancel()
                    throw Failure.unavailable
                }
                data.append(byte)
            }
            return (data, http)
        }
    }

    static func check(current: String, send: (URLRequest) async throws -> (Data, HTTPURLResponse)) async throws -> CheckResult {
        let feed = URL(string: "https://api.github.com/repos/remixjc/TunnelOne/releases?per_page=30")!
        for source in Route.allCases {
            try Task.checkCancellation()
            var request = URLRequest(url: source.url(feed), timeoutInterval: source == .github ? 5 : 10)
            request.setValue("TunnelOne", forHTTPHeaderField: "User-Agent")
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            do {
                let (data, response) = try await send(request)
                guard response.statusCode == 200, response.url == request.url else { continue }
                let release = try update(in: data, current: current)
                var download: Route?
                if let release {
                    download = try await probe(release.installer, send: send)
                }
                return CheckResult(release: release, source: source, download: download)
            } catch {
                try Task.checkCancellation()
            }
        }
        throw Failure.unavailable
    }

    private static func probe(_ installer: URL, send: (URLRequest) async throws -> (Data, HTTPURLResponse)) async throws -> Route? {
        for route in Route.allCases {
            try Task.checkCancellation()
            var request = URLRequest(url: route.url(installer), timeoutInterval: 4)
            request.httpMethod = "HEAD"
            request.setValue("TunnelOne", forHTTPHeaderField: "User-Agent")
            guard let (_, response) = try? await send(request),
                  response.statusCode == 200, response.expectedContentLength > 0,
                  response.mimeType == "application/octet-stream" || response.mimeType == "application/x-apple-diskimage"
            else { continue }
            return route
        }
        try Task.checkCancellation()
        return nil
    }

    static func update(in data: Data, current: String) throws -> DesktopRelease? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let releases = try decoder.decode([DesktopRelease].self, from: data)
        let compatible = releases.compactMap { release -> (DesktopRelease, [Int])? in
            guard !release.draft, release.tagName.hasPrefix("v"),
                  let numbers = components(release.version),
                  release.assets.contains(where: {
                      $0.state == "uploaded" && $0.name == "TunnelOne-\(release.version)-macOS-universal-signed.dmg"
                  }) else { return nil }
            return (release, numbers)
        }
        guard let installed = components(current),
              let latest = compatible.max(by: { $0.1.lexicographicallyPrecedes($1.1) }) else {
            throw Failure.unavailable
        }
        return installed.lexicographicallyPrecedes(latest.1) ? latest.0 : nil
    }
}
