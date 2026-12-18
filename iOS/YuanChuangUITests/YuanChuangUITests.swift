import XCTest

final class YuanChuangUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var screenshotDir: URL? {
        guard let path = ProcessInfo.processInfo.environment["YC_SHOT_DIR"], !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func saveShot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        if let dir = screenshotDir {
            try? shot.pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        }
        let att = XCTAttachment(screenshot: shot)
        att.name = name
        att.lifetime = .keepAlways
        add(att)
    }

    func testPairingScreenRenders() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipSplash"]
        app.launch()
        XCTAssertTrue(app.buttons["scanQRButton"].waitForExistence(timeout: 6))
        saveShot("01_pairing")
    }

    /// 完整端到端演示（需要环境变量 YC_DEMO_DIR 指向运行中的 DemoHost 工作目录）
    func testEndToEndDemoFlow() throws {
        guard let demoDirPath = ProcessInfo.processInfo.environment["YC_DEMO_DIR"], !demoDirPath.isEmpty else {
            throw XCTSkip("未提供 YC_DEMO_DIR，跳过端到端演示测试")
        }
        let demoDir = URL(fileURLWithPath: demoDirPath, isDirectory: true)
        let linkFile = demoDir.appendingPathComponent("link")
        let cmdFile = demoDir.appendingPathComponent("cmd")

        func readLink(differentFrom old: String? = nil) throws -> String {
            for _ in 0..<80 {
                if let raw = try? String(contentsOf: linkFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
                   !raw.isEmpty, raw != old {
                    return raw
                }
                Thread.sleep(forTimeInterval: 0.1)
            }
            XCTFail("未读取到演示主机链接")
            return ""
        }

        let validURL = try readLink()
        let basePart = validURL.components(separatedBy: "#").first ?? "http://127.0.0.1:49172/"
        let wrongURL = "\(basePart)#wrong-token-12345"

        // 1. 验证错误令牌被拒
        let app = XCUIApplication()
        app.launchArguments = ["-skipSplash", "-demoURL", wrongURL]
        app.launch()
        XCTAssertTrue(app.otherElements["pairingErrorBanner"].waitForExistence(timeout: 6) ||
                      app.staticTexts.matching(NSPredicate(format: "label CONTAINS '二维码'")).firstMatch.waitForExistence(timeout: 6))
        saveShot("02_wrong_token")
        app.terminate()

        // 2. 使用合法令牌连接 Mac 演示服务
        app.launchArguments = ["-skipSplash", "-demoURL", validURL]
        app.launch()
        XCTAssertTrue(app.buttons["windowTab_test"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.2)
        saveShot("03_workspace_trackpad")

        // 3. 触控板操作：左键点击、右键点击、按住拖拽再释放
        let leftBtn = app.buttons["trackpadLeftClick"]
        XCTAssertTrue(leftBtn.waitForExistence(timeout: 4))
        leftBtn.tap()
        Thread.sleep(forTimeInterval: 0.5)

        let dragBtn = app.buttons["trackpadDragToggle"]
        dragBtn.tap()
        Thread.sleep(forTimeInterval: 0.4)
        dragBtn.tap()
        Thread.sleep(forTimeInterval: 0.4)

        // 4. 输入多行中文并明确点击发送，验证画面更新
        let input = app.textViews["remoteTextInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText("请检查测试结果\n确认继续")
        Thread.sleep(forTimeInterval: 0.4)
        saveShot("04_chinese_keyboard_visible")

        let sendBtn = app.buttons["sendTextButton"]
        XCTAssertTrue(sendBtn.isEnabled)
        sendBtn.tap()
        Thread.sleep(forTimeInterval: 0.8)
        let dismissBtn = app.buttons["dismissKeyboardButton"]
        if dismissBtn.exists {
            dismissBtn.tap()
            Thread.sleep(forTimeInterval: 0.4)
        }
        saveShot("05_chinese_sent")

        // 5. 切换窗口到「笔记」
        let otherTab = app.buttons["windowTab_other"]
        XCTAssertTrue(otherTab.waitForExistence(timeout: 4))
        otherTab.tap()
        Thread.sleep(forTimeInterval: 1.0)
        saveShot("06_switched_window")

        // 6. 打开模拟任务提醒面板并点击关闭
        app.buttons["notificationsButton"].tap()
        Thread.sleep(forTimeInterval: 0.6)
        saveShot("07_simulated_notifications")
        app.buttons["关闭"].tap()
        Thread.sleep(forTimeInterval: 0.4)

        // 7. 打开刷新与延迟测量面板
        app.buttons["moreMenuButton"].tap()
        Thread.sleep(forTimeInterval: 0.4)
        let diagItem = app.buttons["刷新与延迟测量"]
        if diagItem.waitForExistence(timeout: 3) {
            diagItem.tap()
            Thread.sleep(forTimeInterval: 0.6)
            saveShot("08_diagnostics_metrics")
            app.buttons["完成"].tap()
            Thread.sleep(forTimeInterval: 0.4)
        }

        // 8. 横屏截图
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 0.8)
        saveShot("09_landscape")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 0.6)

        // 9. 停止共享后旧会话失效
        try "stop".write(to: cmdFile, atomically: true, encoding: .utf8)
        Thread.sleep(forTimeInterval: 0.8)
        app.buttons["manualRefreshButton"].tap()
        Thread.sleep(forTimeInterval: 1.0)
        saveShot("10_host_stopped")
        app.terminate()

        // 10. 切换为只读共享模式并验证只读界面
        try "readonly".write(to: cmdFile, atomically: true, encoding: .utf8)
        let readOnlyURL = try readLink(differentFrom: validURL)
        app.launchArguments = ["-skipSplash", "-demoURL", readOnlyURL]
        app.launch()
        XCTAssertTrue(app.buttons["windowTab_test"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertFalse(app.buttons["sendTextButton"].exists, "只读模式不应显示发送按钮")
        saveShot("11_readonly_mode")
        app.terminate()
    }
}
