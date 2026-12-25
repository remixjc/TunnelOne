// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if SWIFT_PACKAGE
import TunnelOnePolicy
#endif

/// URLSession uses CFNetwork's HTTP/HTTPS/SOCKS/PAC selection and bypass rules.
/// Preflight uses a captured dictionary; verification uses effective system
/// settings (nil), so an explicitly forced proxy cannot mask a sync failure.
enum SystemProxyProbe {
    /// Domestic traffic is checked through the user's actual system proxy
    /// rules. A DIRECT rule remains a valid result because Clash still made
    /// the routing decision.
    static let domesticURL = URL(string: "https://www.baidu.com/")!
    static func run(snapshot: SystemProxySnapshot?, isCancelled: @escaping () -> Bool,
                    url: URL = domesticURL,
                    timeout: TimeInterval = 9) -> SafetyProbe {
        return probeWithRetry(timeout: timeout, isCancelled: isCancelled) { remaining in
            let operation = Operation(snapshot: snapshot, url: url, timeout: remaining)
            let result = operation.run(isCancelled: isCancelled)
            return (result, operation.retryable)
        }
    }

    // A fresh session retries the same HTTPS request with the same proxy rules.
    // Both attempts share one deadline. Certificate errors are terminal.
    static func probeWithRetry(timeout: TimeInterval, isCancelled: () -> Bool,
                               attempt: (TimeInterval) -> (SafetyProbe, Bool)) -> SafetyProbe {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let cancelled = SafetyProbe(name: "系统代理访问", ok: false, http: "000", detail: "代理检查已取消。")
        guard !isCancelled() else { return cancelled }
        let (first, retryable) = attempt(timeout)
        guard !isCancelled() else { return cancelled }
        guard !first.ok, retryable, deadline - ProcessInfo.processInfo.systemUptime > 0.8 else { return first }
        for _ in 0..<3 {
            Thread.sleep(forTimeInterval: 0.1)
            if isCancelled() { return cancelled }
        }
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0.5 else { return first }
        let result = attempt(remaining).0
        return isCancelled() ? cancelled : result
    }

    static func diagnostic(_ error: NSError, host: String) -> (message: String, retryable: Bool) {
        let code = "（\(error.domain) \(error.code)）"
        guard error.domain == NSURLErrorDomain else { return ("系统代理请求失败" + code, false) }
        switch error.code {
        case NSURLErrorSecureConnectionFailed:
            return ("无法与 \(host) 建立安全连接" + code + "。请检查代理节点能否访问该网站，或切换节点后重试。", true)
        case NSURLErrorNetworkConnectionLost:
            return ("连接中断" + code + "。请等待网络稳定后重试。", true)
        case NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateNotYetValid, NSURLErrorServerCertificateHasUnknownRoot:
            return ("无法验证 \(host) 的证书" + code + "。请检查系统时间和代理的 HTTPS 设置。", false)
        case NSURLErrorCannotConnectToHost, NSURLErrorNotConnectedToInternet, NSURLErrorTimedOut:
            return ("无法通过当前代理规则访问 \(host)" + code + "。请检查网络和代理服务后重试。", false)
        default:
            return ("系统代理请求失败" + code, false)
        }
    }

    private final class Operation: NSObject, URLSessionDataDelegate {
        let configuration: URLSessionConfiguration
        let url: URL
        let timeout: TimeInterval
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var code = 0
        private(set) var retryable = false
        var error: Error?
        var usedProxy: Bool?

        init(snapshot: SystemProxySnapshot?, url: URL, timeout: TimeInterval) {
            self.url = url
            self.timeout = timeout
            configuration = .ephemeral
            configuration.connectionProxyDictionary = snapshot?.dictionary
            configuration.timeoutIntervalForRequest = min(7, timeout)
            configuration.timeoutIntervalForResource = timeout
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            configuration.urlCredentialStorage = nil
        }

        func run(isCancelled: () -> Bool) -> SafetyProbe {
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            session.dataTask(with: url).resume()
            let deadline = ProcessInfo.processInfo.systemUptime + timeout
            while done.wait(timeout: .now() + 0.1) == .timedOut {
                if isCancelled() || ProcessInfo.processInfo.systemUptime >= deadline {
                    return SafetyProbe(name: "系统代理访问", ok: false, http: "000",
                                       detail: isCancelled() ? "代理检查已取消。" : "系统代理访问超时。",
                                       transport: "系统代理规则")
                }
            }
            lock.lock(); defer { lock.unlock() }
            let domestic = url.host == SystemProxyProbe.domesticURL.host
            let ok = domestic ? (200...399).contains(code) : code == 204
            let detail: String?
            if code == 407 { detail = "系统代理要求认证，无法自动取得该用户的代理凭据。" }
            else if code != 0 && !ok { detail = domestic ? "国内检测网站返回了异常状态。请检查代理规则。" : "检测网站应返回 HTTP 204。请检查是否需要登录网络或调整代理规则。" }
            else if let error = error, code == 0 {
                let diagnostic = SystemProxyProbe.diagnostic(error as NSError, host: url.host ?? "检测网站")
                detail = diagnostic.message
                retryable = diagnostic.retryable
            } else { detail = nil }
            let path = usedProxy.map { $0 ? "系统代理规则（代理）" : "系统代理规则（DIRECT）" } ?? "系统代理规则"
            return SafetyProbe(name: "系统代理访问", ok: ok, http: code == 0 ? "000" : String(code),
                               detail: detail, transport: path)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            lock.lock()
            code = (response as? HTTPURLResponse)?.statusCode ?? 0
            lock.unlock()
            completionHandler(.cancel) // The status is enough; never download a page body.
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            lock.lock(); code = response.statusCode; lock.unlock()
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        didFinishCollecting metrics: URLSessionTaskMetrics) {
            lock.lock()
            usedProxy = metrics.transactionMetrics.last?.isProxyConnection
            lock.unlock()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            self.error = error
            lock.unlock()
            done.signal()
        }
    }
}
