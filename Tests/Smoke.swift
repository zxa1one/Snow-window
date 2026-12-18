import SwiftUI
@main struct Smoke {
    @MainActor static func main() async throws {
        _=NSApplication.shared
        let h=Host()
        let test="请确认中文输入法，文件名带有空格 🌎🪐。"
        precondition(Desktop.chunks(test).flatMap{$0} == Array(test.utf16))
        for n in 1...2 {
            await h.start(sample:true,openSample:false)
            for _ in 0..<50 where h.url.isEmpty {try await Task.sleep(for:.milliseconds(100))}
            guard !h.url.isEmpty,h.qr() != nil else{print("failed",h.status);exit(3)}
            let link=URL(fileURLWithPath:CommandLine.arguments[1]+"/link\(n)")
            try h.url.write(to:link,atomically:true,encoding:.utf8)
            for _ in 0..<350 where FileManager.default.fileExists(atPath:link.path){try await Task.sleep(for:.milliseconds(100))}
            h.stop()
        }
    }
}
