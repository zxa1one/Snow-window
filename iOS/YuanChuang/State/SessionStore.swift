import Foundation
import SwiftUI
import UIKit

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case interrupted(String)

    var isLive: Bool {
        if case .connected = self { return true }
        return false
    }

    var label: String {
        switch self {
        case .disconnected: return "未连接"
        case .connecting: return "正在连接"
        case .connected: return "已连接"
        case .interrupted: return "连接中断"
        }
    }
}

@MainActor
final class SessionStore: ObservableObject {
    // MARK: - 连接与窗口状态
    @Published var connectionState: ConnectionState = .disconnected
    @Published var target: PairingTarget?
    @Published var windows: [RemoteWindow] = []
    @Published var currentWindow: RemoteWindow?
    @Published var canControl: Bool = false
    @Published var isDemo: Bool = false
    @Published var protoVersion: Int = 1
    @Published var hostName: String = ""

    // MARK: - 画面与交互状态
    @Published var currentImage: UIImage?
    @Published var lastUpdated: Date?
    @Published var refreshInterval: RefreshInterval = .standard
    @Published var isPaused: Bool = false
    @Published var interactionMode: InteractionMode = .trackpad
    @Published var cursor: CGPoint = CGPoint(x: 0.5, y: 0.5)
    @Published var isDragging: Bool = false
    @Published var isSendingAction: Bool = false
    @Published var rememberSession: Bool = false {
        didSet {
            if !rememberSession {
                KeychainStore.delete()
            } else if let raw = currentRawURL {
                KeychainStore.save(raw)
            }
        }
    }

    // MARK: - 提示、性能与模拟提醒
    @Published var bannerMessage: String?
    @Published var bannerIsError: Bool = false
    @Published var pairingError: String?
    @Published var metrics = LatencyMetrics()
    @Published var simulatedEvents: [SimulatedTaskEvent] = []
    @Published var zoomResetToken = UUID()

    // MARK: - 内部并发与票据控制
    private let client: RemoteTransport
    private var currentRawURL: String?
    private var ticket: String?
    private var ticketIssuedAt: Date?
    private var epoch: UInt64 = 0
    private var pollTask: Task<Void, Never>?
    private var moveTask: Task<Void, Never>?
    private var pendingMovePoint: CGPoint?
    private var bannerTask: Task<Void, Never>?
    private var isInBackground: Bool = false

    private let ticketMaxAge: TimeInterval = 18.0

    var unreadSimulatedCount: Int {
        simulatedEvents.filter { !$0.isRead }.count
    }

    var isShowingWorkspace: Bool {
        target != nil && !windows.isEmpty
    }

    init(client: RemoteTransport = RemoteClient()) {
        self.client = client
    }

    /// App 启动时检查是否有启动测试参数或用户记住的会话。
    func bootstrapIfNeeded() {
        let args = ProcessInfo.processInfo.arguments
        if let mIdx = args.firstIndex(of: "-mode"), mIdx + 1 < args.count {
            if args[mIdx + 1] == "keyboard" { interactionMode = .keyboard }
        }
        if let idx = args.firstIndex(of: "-demoURL"), idx + 1 < args.count {
            let demoURL = args[idx + 1]
            Task { await connect(rawURL: demoURL) }
            return
        }
        if let saved = KeychainStore.load(), !saved.isEmpty {
            rememberSession = true
            Task { await connect(rawURL: saved) }
        }
    }

    // MARK: - 配对与断开

    func connect(rawURL: String, allowLoopback: Bool = PairingTarget.defaultAllowLoopback) async {
        pairingError = nil
        let parsed: PairingTarget
        do {
            parsed = try PairingTarget.parse(rawURL, allowLoopback: allowLoopback)
        } catch {
            pairingError = error.localizedDescription
            return
        }

        cancelTasks()
        epoch &+= 1
        let myEpoch = epoch
        connectionState = .connecting
        showBanner(nil)

        do {
            let list = try await client.list(target: parsed)
            guard epoch == myEpoch else { return }
            guard !list.items.isEmpty else {
                connectionState = .disconnected
                pairingError = "Mac 端当前没有共享任何窗口。"
                return
            }

            target = parsed
            currentRawURL = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if rememberSession, let raw = currentRawURL {
                KeychainStore.save(raw)
            }
            windows = list.items
            canControl = list.control
            isDemo = list.demo
            protoVersion = list.proto ?? 1
            let cleanedHost = list.host?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            hostName = cleanedHost.isEmpty ? parsed.hostDisplay : cleanedHost
            connectionState = .connected
            metrics.reset()
            simulatedEvents = SimulatedTaskEvent.sampleEvents(for: list.items)

            if let first = list.items.first {
                selectWindow(first)
            }
        } catch let err as RemoteClientError {
            guard epoch == myEpoch else { return }
            handleConnectionFailure(err)
        } catch is CancellationError {
            return
        } catch {
            guard epoch == myEpoch else { return }
            connectionState = .disconnected
            pairingError = error.localizedDescription
        }
    }

    func disconnect(reason: String? = nil, clearSaved: Bool = true) {
        let wasDragging = isDragging
        let activeTarget = target
        let activeWindow = currentWindow
        let activeTicket = ticket

        cancelTasks()
        epoch &+= 1
        ticket = nil
        ticketIssuedAt = nil
        isDragging = false
        isSendingAction = false
        currentImage = nil
        lastUpdated = nil
        windows = []
        currentWindow = nil
        target = nil
        currentRawURL = nil
        canControl = false
        hostName = ""
        connectionState = .disconnected
        simulatedEvents = []
        if clearSaved {
            KeychainStore.delete()
            rememberSession = false
        }
        if let reason {
            pairingError = reason
        }

        // 若断开前仍处于拖拽按住状态，尽力发一次释放通知（不阻塞断开，主机也有 2.5 秒兜底自动释放）
        if wasDragging, let activeTarget, let activeWindow, let activeTicket {
            let payload: [String: Any] = [
                "id": activeWindow.id,
                "ticket": activeTicket,
                "action": "button",
                "button": "left",
                "down": false,
                "x": Double(cursor.x),
                "y": Double(cursor.y)
            ]
            let client = self.client
            Task.detached {
                _ = try? await client.action(target: activeTarget, payload: payload)
            }
        }
    }

    // MARK: - 窗口切换与刷新循环

    func selectWindow(_ window: RemoteWindow) {
        if isDragging {
            Task { await setDragging(false) }
        }
        cancelTasks()
        epoch &+= 1
        ticket = nil
        ticketIssuedAt = nil
        currentWindow = window
        currentImage = nil
        lastUpdated = nil
        isPaused = false
        cursor = CGPoint(x: 0.5, y: 0.5)
        zoomResetToken = UUID()
        showBanner(nil)

        startPollingLoop()
    }

    func togglePause() {
        isPaused.toggle()
        if isPaused {
            pollTask?.cancel()
            pollTask = nil
        } else {
            startPollingLoop()
        }
    }

    func updateRefreshInterval(_ interval: RefreshInterval) {
        refreshInterval = interval
        if !isPaused {
            startPollingLoop()
        }
    }

    func manualRefresh() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            guard let self else { return }
            await self.fetchSingleFrame(expectedEpoch: self.epoch)
            if !self.isPaused && self.refreshInterval != .manual {
                self.startPollingLoop(initialDelay: self.refreshInterval.rawValue)
            }
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background, .inactive:
            isInBackground = true
            if isDragging {
                Task { await setDragging(false) }
            }
            pollTask?.cancel()
            pollTask = nil
            moveTask?.cancel()
            moveTask = nil
            pendingMovePoint = nil
            ticket = nil
            ticketIssuedAt = nil
            epoch &+= 1
        case .active:
            let wasBg = isInBackground
            isInBackground = false
            if wasBg && target != nil && currentWindow != nil && !isPaused {
                startPollingLoop()
            }
        @unknown default:
            break
        }
    }

    private func startPollingLoop(initialDelay: TimeInterval = 0) {
        pollTask?.cancel()
        guard target != nil, currentWindow != nil, !isInBackground else { return }
        let loopEpoch = epoch

        pollTask = Task { [weak self] in
            guard let self else { return }
            if initialDelay > 0 {
                try? await Task.sleep(for: .seconds(initialDelay))
            }
            while !Task.isCancelled && self.epoch == loopEpoch && !self.isInBackground {
                let ok = await self.fetchSingleFrame(expectedEpoch: loopEpoch)
                if Task.isCancelled || self.epoch != loopEpoch { break }
                if self.isPaused || self.refreshInterval == .manual { break }
                let delay = ok ? self.refreshInterval.rawValue : 3.0
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    @discardableResult
    func fetchSingleFrame(expectedEpoch: UInt64? = nil) async -> Bool {
        guard let target, let window = currentWindow else { return false }
        let checkEpoch = expectedEpoch ?? epoch
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (resp, bytes) = try await client.frame(target: target, windowId: window.id)
            guard epoch == checkEpoch else { return false }
            guard let data = Data(base64Encoded: resp.frame),
                  let image = UIImage(data: data) else {
                showBanner("画面解码失败，请重试", isError: true)
                return false
            }
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
            metrics.recordFrame(ms: elapsedMs, bytes: bytes)
            currentImage = image
            ticket = resp.ticket
            ticketIssuedAt = Date()
            lastUpdated = Date()
            if case .interrupted = connectionState {
                showBanner(nil)
            }
            connectionState = .connected
            return true
        } catch let err as RemoteClientError {
            guard epoch == checkEpoch else { return false }
            switch err {
            case .unauthorized(let msg):
                disconnect(reason: msg, clearSaved: true)
            case .busy:
                return true
            case .network(let msg):
                ticket = nil
                ticketIssuedAt = nil
                isDragging = false
                connectionState = .interrupted(msg)
                showBanner(msg, isError: true)
            default:
                ticket = nil
                ticketIssuedAt = nil
                showBanner(err.localizedDescription, isError: true)
            }
            return false
        } catch is CancellationError {
            return false
        } catch {
            guard epoch == checkEpoch else { return false }
            ticket = nil
            ticketIssuedAt = nil
            showBanner(error.localizedDescription, isError: true)
            return false
        }
    }

    // MARK: - 远程操控动作

    /// 发送一次操控动作。网络超时后绝不自动重发。
    @discardableResult
    func sendAction(_ action: String, extra: [String: Any] = [:], refreshAfter: Bool = true) async -> Bool {
        guard let target, let window = currentWindow else { return false }
        guard canControl else {
            showBanner("当前为只读模式，Mac 端未开启控制权限。", isError: true)
            return false
        }
        guard !isSendingAction else { return false }

        let myEpoch = epoch
        isSendingAction = true
        defer { isSendingAction = false }

        // 若票据缺失或即将过期（超过 18 秒），先拉取一帧最新画面获取合法票据
        if !hasFreshTicket {
            let refreshed = await fetchSingleFrame(expectedEpoch: myEpoch)
            guard refreshed, epoch == myEpoch else { return false }
        }

        guard let activeTicket = ticket else {
            showBanner("等待新画面后再操作", isError: true)
            return false
        }

        // 消耗当前一次性票据，暂停轮询避免竞态
        ticket = nil
        ticketIssuedAt = nil
        pollTask?.cancel()

        var payload: [String: Any] = [
            "id": window.id,
            "ticket": activeTicket,
            "action": action
        ]
        for (k, v) in extra { payload[k] = v }

        let start = CFAbsoluteTimeGetCurrent()
        do {
            let resp = try await client.action(target: target, payload: payload)
            guard epoch == myEpoch else { return false }
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
            metrics.recordAction(ms: elapsedMs)

            if let nextTicket = resp.next, !nextTicket.isEmpty {
                ticket = nextTicket
                ticketIssuedAt = Date()
            }
            connectionState = .connected
            if refreshAfter {
                scheduleQuickRefresh(for: myEpoch)
            }
            return true
        } catch let err as RemoteClientError {
            guard epoch == myEpoch else { return false }
            switch err {
            case .unauthorized(let msg):
                disconnect(reason: msg, clearSaved: true)
            case .network(let msg):
                isDragging = false
                connectionState = .interrupted(msg)
                showBanner(msg, isError: true)
            case .conflict(let msg):
                isDragging = false
                showBanner(msg, isError: true)
                scheduleQuickRefresh(for: myEpoch, delay: 0.15)
            default:
                showBanner(err.localizedDescription, isError: true)
                scheduleQuickRefresh(for: myEpoch)
            }
            return false
        } catch is CancellationError {
            return false
        } catch {
            guard epoch == myEpoch else { return false }
            showBanner(error.localizedDescription, isError: true)
            return false
        }
    }

    // 便捷操作封装

    func tapAt(_ normalized: CGPoint) async {
        let clamped = clampPoint(normalized)
        cursor = clamped
        _ = await sendAction("tap", extra: ["x": Double(clamped.x), "y": Double(clamped.y)])
    }

    func click(button: String = "left", count: Int = 1) async {
        if protoVersion >= 2 {
            _ = await sendAction("click", extra: [
                "button": button,
                "count": count,
                "x": Double(cursor.x),
                "y": Double(cursor.y)
            ])
        } else {
            _ = await sendAction("tap", extra: ["x": Double(cursor.x), "y": Double(cursor.y)])
        }
    }

    func setDragging(_ active: Bool) async {
        guard protoVersion >= 2 else {
            showBanner("当前 Mac 主机版本不支持按住拖拽，请更新 Mac 端。", isError: true)
            return
        }
        guard isDragging != active else { return }
        let ok = await sendAction("button", extra: [
            "button": "left",
            "down": active,
            "x": Double(cursor.x),
            "y": Double(cursor.y)
        ], refreshAfter: !active)
        if ok || !active {
            isDragging = active && ok
        }
    }

    /// 触控板相对移动：立即更新本地准星位置，节流向主机发送 move 指令。
    func moveCursor(deltaX: CGFloat, deltaY: CGFloat) {
        guard canControl else { return }
        cursor = clampPoint(CGPoint(x: cursor.x + deltaX, y: cursor.y + deltaY))
        guard protoVersion >= 2 else { return }
        pendingMovePoint = cursor
        if moveTask == nil {
            moveTask = Task { [weak self] in
                guard let self else { return }
                while !Task.isCancelled {
                    guard let pt = self.pendingMovePoint else { break }
                    self.pendingMovePoint = nil
                    _ = await self.sendAction("move", extra: [
                        "x": Double(pt.x),
                        "y": Double(pt.y)
                    ], refreshAfter: false)
                    try? await Task.sleep(for: .milliseconds(65))
                }
                self.moveTask = nil
                if !self.isPaused {
                    self.scheduleQuickRefresh(for: self.epoch, delay: 0.22)
                }
            }
        }
    }

    func scroll(dx: Double, dy: Double) async {
        if protoVersion >= 2 {
            _ = await sendAction("scroll", extra: [
                "dx": dx,
                "dy": dy,
                "x": Double(cursor.x),
                "y": Double(cursor.y)
            ])
        } else {
            let legacy = dy >= 0 ? "up" : "down"
            _ = await sendAction(legacy, extra: ["x": Double(cursor.x), "y": Double(cursor.y)])
        }
    }

    func sendText(_ text: String) async -> Bool {
        guard !text.isEmpty else { return false }
        let hasNewline = text.contains("\n")
        if hasNewline && protoVersion >= 2 {
            return await sendAction("text", extra: ["text": text, "lines": true])
        } else if hasNewline {
            // 兼容旧主机：逐行发送，行间用回车
            let single = text.replacingOccurrences(of: "\n", with: " ")
            return await sendAction("text", extra: ["text": single])
        } else {
            return await sendAction("text", extra: ["text": text])
        }
    }

    @discardableResult
    func sendKey(_ key: String, shift: Bool = false, cmd: Bool = false) async -> Bool {
        if protoVersion >= 2 {
            return await sendAction("key", extra: ["key": key, "shift": shift, "cmd": cmd])
        } else if ["enter", "escape", "delete"].contains(key) {
            return await sendAction(key)
        } else {
            showBanner("当前主机版本不支持此按键", isError: true)
            return false
        }
    }

    func raiseCurrentWindow() async {
        _ = await sendAction("raise")
    }

    func openSimulatedEvent(_ event: SimulatedTaskEvent) {
        if let idx = simulatedEvents.firstIndex(where: { $0.id == event.id }) {
            simulatedEvents[idx].isRead = true
        }
        if let targetWin = windows.first(where: { $0.id == event.targetWindowId }) {
            if currentWindow?.id != targetWin.id {
                selectWindow(targetWin)
            }
            showBanner("已切换至「\(targetWin.app)」窗口（模拟提醒，请确认画面后再决定操作）", isError: false)
        }
    }

    // MARK: - 辅助方法

    private var hasFreshTicket: Bool {
        guard ticket != nil, let issued = ticketIssuedAt else { return false }
        return Date().timeIntervalSince(issued) < ticketMaxAge
    }

    private func scheduleQuickRefresh(for expectedEpoch: UInt64, delay: TimeInterval = 0.25) {
        guard !isInBackground else { return }
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, self.epoch == expectedEpoch else { return }
            await self.fetchSingleFrame(expectedEpoch: expectedEpoch)
            if !Task.isCancelled && self.epoch == expectedEpoch && !self.isPaused && self.refreshInterval != .manual {
                self.startPollingLoop(initialDelay: self.refreshInterval.rawValue)
            }
        }
    }

    private func cancelTasks() {
        pollTask?.cancel()
        pollTask = nil
        moveTask?.cancel()
        moveTask = nil
        pendingMovePoint = nil
    }

    private func handleConnectionFailure(_ err: RemoteClientError) {
        connectionState = .disconnected
        if case .unauthorized = err {
            KeychainStore.delete()
            rememberSession = false
        }
        pairingError = err.localizedDescription
    }

    func showBanner(_ message: String?, isError: Bool = false) {
        bannerTask?.cancel()
        bannerMessage = message
        bannerIsError = isError
        guard message != nil else { return }
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.bannerMessage = nil
        }
    }

    private func clampPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(1, max(0, p.x)), y: min(1, max(0, p.y)))
    }
}
