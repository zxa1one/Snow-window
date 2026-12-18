import XCTest
import UIKit
@testable import YuanChuang

final class MockTransport: RemoteTransport, @unchecked Sendable {
    var listResult: Result<ListResponse, Error> = .success(
        ListResponse(
            items: [
                RemoteWindow(id: "test", app: "远窗练习台", title: "模拟对话", desktop: false),
                RemoteWindow(id: "other", app: "笔记", title: "切换窗口练习", desktop: false)
            ],
            control: true,
            demo: true,
            proto: 2,
            host: "测试用 MacBook Pro"
        )
    )
    var frameResult: ((String) -> Result<FrameResponse, Error>)?
    var actionHandler: (([String: Any]) -> Result<ActionResponse, Error>)?

    private(set) var actionCallCount = 0
    private(set) var lastActionPayload: [String: Any]?

    private static let tinyJPEG: String = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20))
        let img = renderer.image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        return (img.jpegData(compressionQuality: 0.7) ?? Data()).base64EncodedString()
    }()

    func list(target: PairingTarget) async throws -> ListResponse {
        try listResult.get()
    }

    func frame(target: PairingTarget, windowId: String) async throws -> (FrameResponse, Int) {
        if let frameResult {
            let resp = try frameResult(windowId).get()
            return (resp, resp.frame.count)
        }
        let resp = FrameResponse(frame: Self.tinyJPEG, ticket: "ticket-\(windowId)-\(UUID().uuidString)")
        return (resp, resp.frame.count)
    }

    func action(target: PairingTarget, payload: [String: Any]) async throws -> ActionResponse {
        actionCallCount += 1
        lastActionPayload = payload
        if let actionHandler {
            return try actionHandler(payload).get()
        }
        return ActionResponse(ok: true, next: "next-\(UUID().uuidString)")
    }
}

final class SessionTests: XCTestCase {

    func testPairingTargetValidation() throws {
        // 模拟器允许回环
        let local = try PairingTarget.parse("http://127.0.0.1:49172/#tok123", allowLoopback: true)
        XCTAssertEqual(local.token, "tok123")
        XCTAssertTrue(local.isLoopback)

        // 真机禁止 127.0.0.1 并给出清晰提示
        XCTAssertThrowsError(try PairingTarget.parse("http://127.0.0.1:49172/#tok123", allowLoopback: false)) { err in
            XCTAssertEqual(err as? PairingError, .loopbackOnDevice)
        }

        // 允许 Tailscale 100.64.0.0/10 与局域网私网
        let ts = try PairingTarget.parse("http://100.92.10.8:49172/#secret", allowLoopback: false)
        XCTAssertEqual(ts.hostDisplay, "100.92.10.8:49172")
        let lan = try PairingTarget.parse("http://192.168.1.25:49172/#secret", allowLoopback: false)
        XCTAssertEqual(lan.hostDisplay, "192.168.1.25:49172")

        // 拒绝公网 HTTP 地址
        XCTAssertThrowsError(try PairingTarget.parse("http://8.8.8.8:49172/#secret", allowLoopback: false)) { err in
            if case .untrustedAddress = err as? PairingError { } else {
                XCTFail("应拒绝公网 HTTP 地址")
            }
        }

        // 缺少 token 被拒
        XCTAssertThrowsError(try PairingTarget.parse("http://100.92.10.8:49172/", allowLoopback: false)) { err in
            XCTAssertEqual(err as? PairingError, .missingToken)
        }
    }

    @MainActor
    func testUnauthorizedTokenDisconnects() async {
        let mock = MockTransport()
        mock.listResult = .failure(RemoteClientError.unauthorized("请重新扫描 Mac 上的二维码"))
        let store = SessionStore(client: mock)

        await store.connect(rawURL: "http://127.0.0.1:49172/#bad", allowLoopback: true)
        XCTAssertEqual(store.connectionState, .disconnected)
        XCTAssertNil(store.target)
        XCTAssertNotNil(store.pairingError)
    }

    @MainActor
    func testReadOnlyBlocksActions() async {
        let mock = MockTransport()
        mock.listResult = .success(
            ListResponse(
                items: [RemoteWindow(id: "test", app: "只读窗口", title: "测试", desktop: false)],
                control: false,
                demo: true,
                proto: 2,
                host: "测试用 MacBook Pro"
            )
        )
        let store = SessionStore(client: mock)
        await store.connect(rawURL: "http://127.0.0.1:49172/#tok", allowLoopback: true)
        XCTAssertFalse(store.canControl)

        let ok = await store.sendText("不应该发送")
        XCTAssertFalse(ok)
        XCTAssertEqual(mock.actionCallCount, 0)
    }

    @MainActor
    func testNetworkTimeoutNeverAutoRetriesAction() async {
        let mock = MockTransport()
        mock.actionHandler = { _ in
            .failure(RemoteClientError.network("请求超时，未自动重试。"))
        }
        let store = SessionStore(client: mock)
        await store.connect(rawURL: "http://127.0.0.1:49172/#tok", allowLoopback: true)
        _ = await store.fetchSingleFrame()

        let ok = await store.sendText("中文测试不重复发送")
        XCTAssertFalse(ok)
        XCTAssertEqual(mock.actionCallCount, 1, "网络超时后绝不能自动重发写操作")
        if case .interrupted = store.connectionState { } else {
            XCTFail("应进入连接中断状态")
        }
    }

    @MainActor
    func testSwitchWindowUsesNewWindowTicket() async {
        let mock = MockTransport()
        let store = SessionStore(client: mock)
        await store.connect(rawURL: "http://127.0.0.1:49172/#tok", allowLoopback: true)
        _ = await store.fetchSingleFrame()

        let second = store.windows[1]
        store.selectWindow(second)
        _ = await store.fetchSingleFrame()

        let ok = await store.sendKey("enter")
        XCTAssertTrue(ok)
        XCTAssertEqual(mock.lastActionPayload?["id"] as? String, "other")
        let usedTicket = mock.lastActionPayload?["ticket"] as? String ?? ""
        XCTAssertTrue(usedTicket.hasPrefix("ticket-other-"), "切窗后必须使用新窗口的票据")
    }
}
