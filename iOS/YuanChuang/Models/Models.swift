import Foundation
import CoreGraphics

// MARK: - 配对地址与安全校验

enum PairingError: LocalizedError, Equatable {
    case emptyInput
    case invalidFormat
    case missingToken
    case loopbackOnDevice
    case untrustedAddress(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请输入或扫描 Mac 上远窗显示的连接链接。"
        case .invalidFormat:
            return "连接链接格式不正确，应类似 http://100.x.x.x:49172/#令牌"
        case .missingToken:
            return "链接中缺少会话令牌（# 后面的部分），请重新扫码或完整复制。"
        case .loopbackOnDevice:
            return "真机上的 127.0.0.1 指向手机自身，无法连到 Mac。请在 Mac 端切换到「手机组网」并连接 Tailscale 后再扫码。"
        case .untrustedAddress(let host):
            return "为保护隐私，仅允许通过本机回环、Tailscale 私网（100.64.0.0/10）或局域网私网使用 HTTP 连接，已拒绝：\(host)"
        }
    }
}

struct PairingTarget: Equatable {
    let baseURL: URL
    let token: String
    let hostDisplay: String
    let isLoopback: Bool

    /// 解析完整链接（如 `http://127.0.0.1:49172/#<token>`）或手动输入。
    /// 不记录完整链接或令牌。
    static func parse(_ raw: String, allowLoopback: Bool = Self.defaultAllowLoopback) throws -> PairingTarget {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PairingError.emptyInput }

        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else {
            throw PairingError.invalidFormat
        }

        let token = (components.fragment ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw PairingError.missingToken }

        let loopback = isLoopbackHost(host)
        if loopback && !allowLoopback {
            throw PairingError.loopbackOnDevice
        }
        if scheme == "http" && !isAllowedPrivateHTTP(host) {
            throw PairingError.untrustedAddress(host)
        }

        var baseComponents = URLComponents()
        baseComponents.scheme = scheme
        baseComponents.host = host
        baseComponents.port = components.port
        baseComponents.path = "/"
        guard let baseURL = baseComponents.url else {
            throw PairingError.invalidFormat
        }

        let display = components.port.map { "\(host):\($0)" } ?? host
        return PairingTarget(baseURL: baseURL, token: token, hostDisplay: display, isLoopback: loopback)
    }

    static var defaultAllowLoopback: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    static func isLoopbackHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || lower == "::1" || lower == "127.0.0.1" {
            return true
        }
        return lower.hasPrefix("127.")
    }

    /// 仅允许本机回环、Tailscale CGNAT (100.64.0.0/10)、RFC1918 私网、链路本地与 .local。
    static func isAllowedPrivateHTTP(_ host: String) -> Bool {
        let lower = host.lowercased()
        if isLoopbackHost(lower) || lower.hasSuffix(".local") || lower.hasSuffix(".ts.net") {
            return true
        }
        let parts = lower.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return false }
        let a = parts[0], b = parts[1]
        if a == 10 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 100 && (64...127).contains(b) { return true } // Tailscale
        if a == 169 && b == 254 { return true }
        return false
    }
}

// MARK: - 协议响应模型

struct RemoteWindow: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let app: String
    let title: String
    let desktop: Bool
}

struct ListResponse: Codable {
    let items: [RemoteWindow]
    let control: Bool
    let demo: Bool
    let proto: Int?
    let host: String?
}

struct FrameResponse: Codable {
    let frame: String
    let ticket: String
}

struct ActionResponse: Codable {
    let ok: Bool
    let next: String?
}

struct ErrorResponse: Codable {
    let error: String
}

// MARK: - 交互设置与性能测量

enum RefreshInterval: Double, CaseIterable, Identifiable {
    case fast = 0.65
    case standard = 1.4
    case saver = 5.0
    case manual = 0.0

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .fast: return "流畅 · 0.65 秒"
        case .standard: return "标准 · 1.4 秒"
        case .saver: return "省流量 · 5 秒"
        case .manual: return "仅手动刷新"
        }
    }
}

enum InteractionMode: String, CaseIterable, Identifiable {
    case trackpad = "触控板"
    case keyboard = "键盘"
    case directTap = "直接轻点"

    var id: String { rawValue }
}

struct LatencyMetrics: Equatable {
    private(set) var frameSamplesMs: [Double] = []
    private(set) var actionSamplesMs: [Double] = []
    private(set) var lastFrameBytes: Int = 0
    private(set) var frameCount: Int = 0
    private(set) var actionCount: Int = 0

    mutating func recordFrame(ms: Double, bytes: Int) {
        frameCount += 1
        lastFrameBytes = bytes
        frameSamplesMs.append(ms)
        if frameSamplesMs.count > 40 { frameSamplesMs.removeFirst() }
    }

    mutating func recordAction(ms: Double) {
        actionCount += 1
        actionSamplesMs.append(ms)
        if actionSamplesMs.count > 40 { actionSamplesMs.removeFirst() }
    }

    var avgFrameMs: Int {
        guard !frameSamplesMs.isEmpty else { return 0 }
        return Int(frameSamplesMs.reduce(0, +) / Double(frameSamplesMs.count))
    }

    var p95FrameMs: Int {
        guard !frameSamplesMs.isEmpty else { return 0 }
        let sorted = frameSamplesMs.sorted()
        let idx = min(sorted.count - 1, Int(Double(sorted.count) * 0.95))
        return Int(sorted[idx])
    }

    var avgActionMs: Int {
        guard !actionSamplesMs.isEmpty else { return 0 }
        return Int(actionSamplesMs.reduce(0, +) / Double(actionSamplesMs.count))
    }

    var p95ActionMs: Int {
        guard !actionSamplesMs.isEmpty else { return 0 }
        let sorted = actionSamplesMs.sorted()
        let idx = min(sorted.count - 1, Int(Double(sorted.count) * 0.95))
        return Int(sorted[idx])
    }

    mutating func reset() {
        frameSamplesMs.removeAll()
        actionSamplesMs.removeAll()
        lastFrameBytes = 0
        frameCount = 0
        actionCount = 0
    }
}

// MARK: - 模拟任务提醒（仅界面演示，不自动批准、不编造百分比）

enum TaskEventStatus: String, CaseIterable {
    case needsApproval = "等待确认"
    case runningUnknown = "进行中 · 进度未知"
    case completed = "已完成"
    case failed = "执行失败"
}

struct SimulatedTaskEvent: Identifiable, Equatable {
    let id = UUID()
    let appName: String
    let targetWindowId: String
    let status: TaskEventStatus
    let detail: String
    let timestamp: Date
    let isSimulated: Bool = true
    var isRead: Bool = false

    static func sampleEvents(for windows: [RemoteWindow]) -> [SimulatedTaskEvent] {
        let firstId = windows.first?.id ?? "test"
        let secondId = windows.dropFirst().first?.id ?? firstId
        let firstApp = windows.first?.app ?? "远窗练习台"
        let secondApp = windows.dropFirst().first?.app ?? "笔记"
        let now = Date()
        return [
            SimulatedTaskEvent(
                appName: firstApp,
                targetWindowId: firstId,
                status: .needsApproval,
                detail: "模拟事件：检测到需要确认的操作，请切回窗口查看后再决定是否点击。",
                timestamp: now.addingTimeInterval(-35)
            ),
            SimulatedTaskEvent(
                appName: secondApp,
                targetWindowId: secondId,
                status: .runningUnknown,
                detail: "模拟事件：后台任务正在运行，未获取到官方进度百分比。",
                timestamp: now.addingTimeInterval(-140)
            ),
            SimulatedTaskEvent(
                appName: firstApp,
                targetWindowId: firstId,
                status: .completed,
                detail: "模拟事件：上一轮检查已完成，点击进入对应窗口查看结果。",
                timestamp: now.addingTimeInterval(-420),
                isRead: true
            )
        ]
    }
}
