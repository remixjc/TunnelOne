// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// A nil path means the physical network is unavailable. Keep the last
/// applied path separate from a pending change that may still bounce back.
struct PhysicalPathFilter {
    private var applied: String?
    private var initialized = false
    mutating func schedule(_ path: String?) -> Bool {
        defer { initialized = true }
        guard initialized, let path else { applied = path; return false }
        return path != applied
    }
    mutating func commit(_ path: String) { applied = path }
}

struct TunnelHealth {
    let handshake: Bool?
    let traffic: (sent: UInt64, received: UInt64)?

    static func defaultHandshake(_ config: String) -> Bool? {
        var handshook = false, isDefault = false
        for line in config.split(separator: "\n") {
            if line.hasPrefix("public_key=") {
                if isDefault { return handshook }
                handshook = false
            } else if line == "allowed_ip=0.0.0.0/0" {
                isDefault = true
            } else if line.hasPrefix("last_handshake_time_sec=") {
                handshook = (Int(line.dropFirst("last_handshake_time_sec=".count)) ?? 0) > 0
            }
        }
        return isDefault ? handshook : nil
    }

    var needsRecovery: Bool {
        handshake == false || traffic.map { $0.received == 0 } == true
    }

    var checks: [SafetyProbe] {
        var result = [SafetyProbe]()
        if let handshake {
            result.append(SafetyProbe(name: "WireGuard 握手", ok: handshake, http: "",
                detail: handshake ? "默认路由节点已握手" : "未收到默认路由节点的握手确认"))
        }
        if let traffic {
            result.append(SafetyProbe(name: "隧道双向通信", ok: traffic.sent > 0 && traffic.received > 0,
                http: "", detail: "已发送 \(traffic.sent) B，已接收 \(traffic.received) B"))
        }
        return result
    }
}
