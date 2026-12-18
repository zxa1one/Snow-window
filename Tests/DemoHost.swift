import SwiftUI
// 演示主机：只运行「练习模式」模拟窗口，供 iOS 模拟器联调与自动化测试。
// 用法：DemoHost <工作目录>
// 工作目录中：link = 当前连接链接；events = 模拟窗口收到的操作记录（仅演示数据）；
// 写入 cmd 文件可控制：restart（停止并重新共享，旧令牌失效）、readonly（只读共享）、control（可控制共享）、stop、quit。
@main struct DemoHost {
    @MainActor static func main() async throws {
        _=NSApplication.shared
        let dir=URL(fileURLWithPath:CommandLine.arguments[1])
        let link=dir.appendingPathComponent("link"),events=dir.appendingPathComponent("events"),cmd=dir.appendingPathComponent("cmd")
        let h=Host()
        let single = CommandLine.arguments.contains("--single")
        var readOnly=false
        func share() async throws {
            await h.start(sample:true,openSample:false,readOnly:readOnly,singleDemoWindow:single)
            for _ in 0..<50 where h.url.isEmpty {try await Task.sleep(for:.milliseconds(100))}
            guard !h.url.isEmpty else{print("failed",h.status);exit(3)}
            try h.url.write(to:link,atomically:true,encoding:.utf8)
            print("demo host ready",readOnly ? "readonly":"control")
        }
        try await share()
        var written=""
        while true {
            try await Task.sleep(for:.milliseconds(100))
            let log=h.demoLog.joined(separator:"\n")
            if log != written {written=log;try log.write(to:events,atomically:true,encoding:.utf8)}
            guard let c=try? String(contentsOf:cmd,encoding:.utf8) else{continue}
            try? FileManager.default.removeItem(at:cmd)
            switch c.trimmingCharacters(in:.whitespacesAndNewlines) {
            case "quit":h.stop();exit(0)
            case "stop":h.stop();try? FileManager.default.removeItem(at:link);print("demo host stopped")
            case "readonly":h.stop();readOnly=true;try await share()
            case "control":h.stop();readOnly=false;try await share()
            default:h.stop();try await share()
            }
        }
    }
}
