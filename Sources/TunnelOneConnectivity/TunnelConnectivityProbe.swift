// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network
import NetworkExtension
#if SWIFT_PACKAGE
import TunnelOnePolicy
#endif

protocol ProbeTCPConnection {
    var state: NWTCPConnectionState { get }
    var error: Error? { get }
    func write(_ data: Data, completionHandler: @escaping (Error?) -> Void)
    func readMinimumLength(_ minimum: Int, maximumLength maximum: Int,
                           completionHandler: @escaping (Data?, Error?) -> Void)
    func cancel()
}

extension NWTCPConnection: ProbeTCPConnection {}

/// Require this provider's interface and explicitly bypass system proxies.
enum TunnelConnectivityProbe {
    static let primaryHost = "www.baidu.com"
    // This HTTPS endpoint has a certificate for the IPv4 address itself.
    // No DNS query, custom trust handler or follow-up redirect is needed.
    static let backupHost = "1.12.12.12"

    static func run(provider: NEPacketTunnelProvider, isCancelled: @escaping () -> Bool) -> SafetyProbe {
        if #available(macOS 15, *) {
            guard let interface = provider.virtualInterface else {
                return SafetyProbe(name: "国内直连", ok: false, http: "000",
                                   detail: "本次 WireGuard 接口尚未就绪。",
                                   transport: "WireGuard 隧道内 HTTPS")
            }
            return Operation(connection: DirectTLSConnection(interface: interface, host: primaryHost),
                             isCancelled: isCancelled, makeBackup: {
                DirectTLSConnection(interface: interface, host: backupHost)
            }).run()
        }
        // macOS 13/14 do not expose virtualInterface. Keep their compatibility
        // path; any proxy/path conflict remains a failed check, never success.
        let connection = provider.createTCPConnectionThroughTunnel(
            to: NWHostEndpoint(hostname: primaryHost, port: "443"),
            enableTLS: true, tlsParameters: nil, delegate: nil)
        let operation = Operation(connection: connection, isCancelled: isCancelled)
        return operation.run()
    }

    static func directParameters(interface: Network.NWInterface) -> NWParameters {
        let parameters = NWParameters.tls
        parameters.requiredInterface = interface
        parameters.preferNoProxies = true
        return parameters
    }

    final class DirectTLSConnection: ProbeTCPConnection {
        private let connection: NWConnection
        private let lock = NSLock()
        private var currentState: NWTCPConnectionState = .connecting
        private var currentError: Error?

        var state: NWTCPConnectionState { lock.lock(); defer { lock.unlock() }; return currentState }
        var error: Error? { lock.lock(); defer { lock.unlock() }; return currentError }

        init(interface: Network.NWInterface, host: String) {
            connection = NWConnection(host: NWEndpoint.Host(host), port: 443,
                                      using: TunnelConnectivityProbe.directParameters(interface: interface))
            connection.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                self.lock.lock()
                defer { self.lock.unlock() }
                switch state {
                case .ready: self.currentState = .connected
                case .failed(let error):
                    self.currentState = .disconnected
                    self.currentError = error
                case .cancelled: self.currentState = .cancelled
                case .waiting(let error):
                    self.currentState = .waiting
                    self.currentError = error
                case .setup, .preparing: self.currentState = .connecting
                @unknown default: self.currentState = .invalid
                }
            }
            connection.start(queue: DispatchQueue(label: "TunnelOne.DirectTLS"))
        }

        func write(_ data: Data, completionHandler: @escaping (Error?) -> Void) {
            connection.send(content: data, completion: .contentProcessed { completionHandler($0) })
        }

        func readMinimumLength(_ minimum: Int, maximumLength maximum: Int,
                               completionHandler: @escaping (Data?, Error?) -> Void) {
            connection.receive(minimumIncompleteLength: minimum, maximumLength: maximum) { data, _, _, error in
                completionHandler(data, error)
            }
        }

        func cancel() { connection.cancel() }
    }

    /// Both requests share a serial queue and deadlines. A stalled resolver
    /// must neither block the IP request nor outlive a successful check.
    final class Operation {
        private final class Attempt {
            let connection: ProbeTCPConnection
            let host: String
            var sent = false
            var head = Data()
            var failure: SafetyProbe?

            init(_ connection: ProbeTCPConnection, host: String) {
                self.connection = connection
                self.host = host
            }
        }

        private let primary: Attempt
        private var backup: Attempt?
        private let makeBackup: (() -> ProbeTCPConnection)?
        private let backupDelay: TimeInterval
        private let isCancelled: () -> Bool
        private let connectTimeout: TimeInterval
        private let responseTimeout: TimeInterval
        private let queue = DispatchQueue(label: "TunnelOne.DirectConnectivity")
        private let completed = DispatchSemaphore(value: 0)
        private var result: SafetyProbe?
        private var poll: DispatchSourceTimer?
        private let started = ProcessInfo.processInfo.systemUptime

        init(connection: ProbeTCPConnection, isCancelled: @escaping () -> Bool,
             connectTimeout: TimeInterval = 4, responseTimeout: TimeInterval = 7,
             makeBackup: (() -> ProbeTCPConnection)? = nil, backupDelay: TimeInterval = 0.35) {
            self.primary = Attempt(connection, host: primaryHost)
            self.isCancelled = isCancelled
            self.connectTimeout = connectTimeout
            self.responseTimeout = responseTimeout
            self.makeBackup = makeBackup
            self.backupDelay = backupDelay
        }

        func run() -> SafetyProbe {
            let poll = DispatchSource.makeTimerSource(queue: queue)
            poll.schedule(deadline: .now(), repeating: min(0.05, connectTimeout / 4))
            poll.setEventHandler { [weak self] in self?.update() }
            self.poll = poll
            poll.resume()
            completed.wait()
            return queue.sync { result! }
        }

        private func update() {
            guard result == nil else { return }
            if isCancelled() { cancel(); return }
            let elapsed = ProcessInfo.processInfo.systemUptime - started
            update(primary, elapsed: elapsed)
            guard result == nil else { return }
            if backup == nil, let makeBackup, elapsed >= backupDelay || primary.failure != nil {
                guard elapsed < min(connectTimeout, responseTimeout) else {
                    if let failure = primary.failure { finish(failure) }
                    return
                }
                backup = Attempt(makeBackup(), host: backupHost)
            }
            if let backup { update(backup, elapsed: elapsed) }
        }

        private func update(_ attempt: Attempt, elapsed: TimeInterval) {
            guard attempt.failure == nil else { return }
            if elapsed >= responseTimeout || (!attempt.sent && elapsed >= connectTimeout) {
                let phase = attempt === primary ? "DNS / TCP / TLS" : "TCP / TLS"
                let message = attempt.sent ? "HTTPS 响应超时" : "\(phase) 建连超时"
                complete(attempt, detail: "\(message)（\(Int(elapsed.rounded())) 秒）。")
                return
            }
            switch attempt.connection.state {
            case .connected:
                guard !attempt.sent else { return }
                attempt.sent = true
                let request = Data("HEAD / HTTP/1.1\r\nHost: \(attempt.host)\r\nUser-Agent: TunnelOne-SafetyCheck\r\nAccept: */*\r\nConnection: close\r\n\r\n".utf8)
                attempt.connection.write(request) { [weak self, weak attempt] error in
                    guard let self, let attempt else { return }
                    self.queue.async {
                        guard self.result == nil, attempt.failure == nil else { return }
                        if let error { self.complete(attempt, error: error) }
                        else { self.read(attempt) }
                    }
                }
            case .disconnected, .cancelled, .invalid:
                complete(attempt, error: attempt.connection.error, detail: "HTTPS 连接提前结束。")
            case .connecting, .waiting:
                break
            @unknown default:
                complete(attempt, detail: "HTTPS 连接状态未知。")
            }
        }

        private func read(_ attempt: Attempt) {
            attempt.connection.readMinimumLength(1, maximumLength: 4096) { [weak self, weak attempt] data, error in
                guard let self, let attempt else { return }
                self.queue.async {
                    guard self.result == nil, attempt.failure == nil else { return }
                    if let error { self.complete(attempt, error: error); return }
                    guard let data, !data.isEmpty else {
                        self.complete(attempt, detail: "未返回完整 HTTP 响应头。")
                        return
                    }
                    attempt.head.append(data)
                    do {
                        if let code = try SafetyHTTPResponse.status(in: attempt.head) {
                            self.complete(attempt, http: code)
                        } else { self.read(attempt) }
                    } catch { self.complete(attempt, detail: error.localizedDescription) }
                }
            }
        }

        private func complete(_ attempt: Attempt, http: Int = 0, error: Error? = nil, detail: String? = nil) {
            guard result == nil, attempt.failure == nil else { return }
            if isCancelled() { cancel(); return }
            if (200..<400).contains(http) {
                let name = attempt === primary ? "国内直连" : "国内直连（备用 IP，未验证 DNS）"
                finish(SafetyProbe(name: name, ok: true, http: String(http),
                                   transport: "WireGuard 隧道内 HTTPS · \(attempt.host)"))
                return
            }

            let description = error.map { error -> String in
                let error = error as NSError
                return "\(error.domain) \(error.code)：\(error.localizedDescription)"
            } ?? detail ?? "HTTP \(http)"
            attempt.failure = SafetyProbe(name: "国内直连", ok: false, http: http == 0 ? "000" : String(http),
                                          detail: "\(attempt.host) \(description)", transport: "WireGuard 隧道内 HTTPS")
            attempt.connection.cancel()
            guard let first = primary.failure else { return }
            guard makeBackup != nil else { finish(first); return }
            guard let second = backup?.failure else { return }
            let details = [first.detail, second.detail].compactMap { $0 }.joined(separator: "\n")
            finish(SafetyProbe(name: "国内直连", ok: false, http: first.http == "000" ? second.http : first.http,
                               detail: details, transport: first.transport))
        }

        private func cancel() {
            finish(SafetyProbe(name: "国内直连", ok: false, http: "000", detail: "国内直连检查已取消。",
                               transport: "WireGuard 隧道内 HTTPS"))
        }

        private func finish(_ probe: SafetyProbe) {
            result = probe
            poll?.cancel()
            poll = nil
            if primary.failure == nil { primary.connection.cancel() }
            if let backup, backup.failure == nil { backup.connection.cancel() }
            completed.signal()
        }
    }
}
