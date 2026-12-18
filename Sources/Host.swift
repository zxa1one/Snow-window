import SwiftUI
import Network
import ScreenCaptureKit
import CoreImage.CIFilterBuiltins

@MainActor final class Host: ObservableObject {
    @Published var targets=[Target]()
    @Published var selected=Set<String>()
    @Published var mode=0
    @Published var control=false
    @Published var state="未共享"
    @Published var showQR=false
    @Published var active=false
    @Published var url=""
    @Published var status=""
    @Published var last:String=""
    @Published var recording=false
    @Published var assist=false
    @Published var refreshing=false
    var server:Server?
    private var current=[Target]()
    private var token=""
    private var inputEnabled=false
    private var demo=false
    private var capturing=false
    private var activity:NSObjectProtocol?
    private var generation=UUID()
    private var sampleText=""
    private var clicks=0
    private var frames=[String:(String,Date)]() // ticket -> target and capture time
    // Pointer button currently held down through 远窗, released automatically if input stops.
    private var held:(button:String,target:Target)?
    private var lastInput=Date()
    private var watchdog:Timer?
    private var readOnly=false
    // Demo-only state, drawn into the practice image so the phone can verify input. Never used for real windows.
    private var cursor=CGPoint(x:0.5,y:0.5)
    private(set) var demoLog=[String]()
    static let holdTimeout:TimeInterval=2.5
    func check(){
        recording=CGPreflightScreenCaptureAccess()
        assist=AXIsProcessTrusted()
        if !assist && !active {control=false}
    }
    func refresh() async {
        check()
        guard recording,!active,!refreshing else{return}
        refreshing=true
        defer{refreshing=false}
        do {
            targets=try await Desktop.list()
            selected.formIntersection(targets.map(\.id))
            if selected.isEmpty, let primaryDisplay = targets.first(where: { $0.screen != nil }) {
                selected.insert(primaryDisplay.id)
            }
            status=targets.isEmpty ? "没有可用的窗口":""
        }catch{status="无法读取窗口，请检查录屏权限后重新打开远窗。"}
    }
    func releaseHeld(){
        guard let h=held else{return}
        held=nil
        if demo {demoLog.append("release \(h.button)")} else {Desktop.release(h.button)}
    }
    func stop(){
        releaseHeld();watchdog?.invalidate();watchdog=nil
        generation=UUID()
        server?.stop();server=nil;active=false;showQR=false;url="";token=""
        last="";state="未共享";current=[];frames=[:];status=""
        if let a=activity {ProcessInfo.processInfo.endActivity(a);activity=nil}
    }
    // Only accept an address reported by Tailscale and assigned to a local VPN tunnel.
    nonisolated static func vpn() throws ->String{
        let choices=["/Applications/Tailscale.app/Contents/MacOS/Tailscale","/opt/homebrew/bin/tailscale","/usr/local/bin/tailscale"]
        guard let path=choices.first(where:FileManager.default.isExecutableFile(atPath:)) else{throw Notice("未检测到 Tailscale。请先在 Mac 和手机安装并登录同一网络。")}
        let p=Process(),pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:path);p.arguments=["ip","-4"]
        p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
        try p.run()
        DispatchQueue.global().asyncAfter(deadline:.now()+5){if p.isRunning {p.terminate()}}
        p.waitUntilExit()
        let ip=String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        let parts=ip.split(separator:".").compactMap{UInt8($0)}
        guard p.terminationStatus==0,parts.count==4,parts[0]==100,(64...127).contains(parts[1]) else{throw Notice("请先连接 Tailscale，并检查其他 VPN 是否冲突。")}
        var first:UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first)==0,let first else {throw Notice("无法读取网络地址")}
        defer{freeifaddrs(first)}
        var ptr:UnsafeMutablePointer<ifaddrs>?=first
        while let row=ptr?.pointee {
            ptr=row.ifa_next
            guard String(cString:row.ifa_name).hasPrefix("utun"),let addr=row.ifa_addr,addr.pointee.sa_family==AF_INET else{continue}
            var buf=[CChar](repeating:0,count:64)
            if getnameinfo(addr,socklen_t(addr.pointee.sa_len),&buf,64,nil,0,NI_NUMERICHOST)==0 && String(cString:buf)==ip {return ip}
        }
        throw Notice("Tailscale 的隧道尚未就绪，请检查连接。")
    }
    func start(sample:Bool=false, openSample:Bool=true, readOnly:Bool=false, singleDemoWindow:Bool=false) async {
        guard !active else{return}
        check()
        current=targets.filter{selected.contains($0.id)}
        demo=sample;self.readOnly=readOnly;inputEnabled = !readOnly && (sample || (control && assist))
        if sample {
            if singleDemoWindow {
                current=[Target(id:"desktop",app:"整个屏幕（全局）",title:"整台 Mac 全局桌面演示")]
            } else {
                current=[Target(id:"test",app:"远窗练习台",title:"模拟对话 · 可安全试用"),Target(id:"other",app:"笔记",title:"切换窗口练习")]
            }
            clicks=0;sampleText="";demoLog=[];cursor=CGPoint(x:0.5,y:0.5)
        }else if current.isEmpty || !recording {status="请先授权并选择要共享的窗口";return}
        let gen=UUID();generation=gen
        active=true;state="正在准备";status=""
        let local=mode==0 || sample
        do{
            let ip:String
            if local {ip="127.0.0.1"}else{ip=try await Task.detached{try Host.vpn()}.value}
            guard generation==gen else{return}
            token=UUID().uuidString+UUID().uuidString
            let port:UInt16=49172
            server=try Server(ip:ip,port:port,ready:{ [weak self] issue in
                guard let self,self.generation==gen else{return}
                if let issue {self.stop();self.status="连接失败，\(issue)";return}
                self.state=sample ? "本机练习":(local ? "仅本机共享":"组网共享中")
                self.url="http://\(ip):\(port)/#"+self.token
                if sample && openSample {self.open()}
                self.watchdog?.invalidate()
                self.watchdog=Timer.scheduledTimer(withTimeInterval:0.5,repeats:true){[weak self] _ in
                    Task{@MainActor in
                        guard let self,self.held != nil,Date().timeIntervalSince(self.lastInput)>Host.holdTimeout else{return}
                        self.releaseHeld()
                    }
                }
                if !sample && self.activity == nil {
                    self.activity=ProcessInfo.processInfo.beginActivity(options:[.idleSystemSleepDisabled,.userInitiatedAllowingIdleSystemSleep],reason:"远窗正在共享")
                }
            },handle:{[weak self] request in
                guard let self,self.generation==gen else{return .error("共享已停止",401)}
                return await self.reply(request,gen)
            })
        }catch{if generation==gen {stop();status=error.localizedDescription}}
    }
    func open(){if let u=URL(string:url){NSWorkspace.shared.open(u)}}
    func qr()->NSImage?{
        let f=CIFilter.qrCodeGenerator()
        f.message=Data(url.utf8);f.correctionLevel="M"
        guard let ci=f.outputImage?.transformed(by:.init(scaleX:6,y:6)),let cg=CIContext().createCGImage(ci,from:ci.extent) else{return nil}
        return NSImage(cgImage:cg,size:.init(width:cg.width,height:cg.height))
    }
    func reply(_ req:Request,_ gen:UUID) async -> Response {
        let types=["/":"text/html; charset=utf-8","/app.css":"text/css","/app.js":"application/javascript"]
        if req.method=="GET",let type=types[req.path],let file=Bundle.main.resourceURL?.appendingPathComponent(req.path=="/" ? "index.html":String(req.path.dropFirst())),let data=try? Data(contentsOf:file){return Response(data,type)}
        guard !token.isEmpty,req.auth=="Bearer "+token else{return .error("请重新扫描 Mac 上的二维码",401)}
        let now=Date().formatted(date:.omitted,time:.standard)
        if last != now {last=now}
        if req.path=="/list",req.method=="GET"{
            let hostName = Foundation.Host.current().localizedName ?? ProcessInfo.processInfo.hostName
            return .json(["items":current.map(\.info),"control":inputEnabled,"demo":demo,"proto":2,"host":hostName])
        }
        guard req.method=="POST",let obj=(try? JSONSerialization.jsonObject(with:req.body)) as? [String:Any],
              let t=current.first(where:{$0.id==obj["id"] as? String}) else{return .error("没有共享这个窗口",403)}
        let key=t.id
        do{
            if req.path=="/frame" {
                if capturing {return .error("画面忙",429)}
                capturing=true;defer{capturing=false}
                let data:Data
                if demo {data=sampleImage(t)}
                else {
                    guard let fresh=try await Desktop.list().first(where:{$0.id==key && $0.pid==t.pid}) else{throw Notice("窗口已关闭、最小化或不可见")}
                    guard generation==gen else{return .error("共享已停止",401)}
                    data=try await Desktop.frame(fresh)
                }
                guard generation==gen else{return .error("共享已停止",401)}
                // Viewing another window revokes tickets of the previous one, so stale taps cannot land after switching.
                frames=frames.filter{Date().timeIntervalSince($0.value.1)<20 && $0.value.0==key}
                return .json(["frame":data.base64EncodedString(),"ticket":issue(key)])
            }
            if req.path=="/action",inputEnabled{
                guard let ticket=obj["ticket"] as? String,let (target,time)=frames[ticket],target==key,Date().timeIntervalSince(time)<20 else{throw Notice("画面已过期，请刷新后再操作")}
                frames.removeAll()
                let action=obj["action"] as? String ?? ""
                // A pressed button belongs to one window; any other action or window first releases it.
                if let h=held,h.target.id != key || !["move","button"].contains(action) {releaseHeld()}
                lastInput=Date()
                if demo {try demoAct(obj)}
                else {try Desktop.act(t,obj,held:held?.button)}
                if action=="button" {
                    let button=obj["button"] as? String=="right" ? "right":"left"
                    if obj["down"] as? Bool==true {held=(button,t)} else {held=nil}
                }
                // Protocol 2: a one-time follow-up ticket for the same window keeps sequential input working
                // without re-capturing. It is validated exactly like a frame ticket. Older clients ignore it.
                return .json(["ok":true,"next":issue(key)])
            }
            return .error("当前仅允许查看",403)
        }catch{return .error(error.localizedDescription,409)}
    }
    private func issue(_ key:String)->String {
        let nonce=UUID().uuidString
        frames[nonce]=(key,Date())
        return nonce
    }
    private func demoAct(_ obj:[String:Any]) throws {
        let action=obj["action"] as? String ?? ""
        func point() throws -> CGPoint {
            guard let x=obj["x"] as? Double,let y=obj["y"] as? Double,(0...1).contains(x),(0...1).contains(y) else{throw Notice("坐标无效")}
            return CGPoint(x:x,y:y)
        }
        switch action {
        case "tap","move","click","scroll":cursor=try point()
        case "button" where obj["down"] as? Bool==true:cursor=try point()
        case "text":
            guard let text=obj["text"] as? String,!text.isEmpty,text.utf16.count<=2000 else{throw Notice("每次最多输入 2000 个字符")}
            let lines=obj["lines"] as? Bool==true
            guard text.unicodeScalars.allSatisfy({(lines && $0=="\n") || !CharacterSet.controlCharacters.contains($0)}) else{throw Notice("请使用单行文字，回车需单独点击")}
            sampleText=text
        case "key":
            guard let k=obj["key"] as? String,Desktop.keyCodes[k] != nil else{throw Notice("不支持的按键")}
        default:break
        }
        clicks+=1
        var entry=action
        for k in ["button","down","count","key","shift","lines","text"] {if let v=obj[k] {entry+=" \(k)=\(v)"}}
        if ["tap","move","click","button","scroll"].contains(action) {entry+=String(format:" @%.2f,%.2f",cursor.x,cursor.y)}
        demoLog.append(entry)
    }
    private func sampleImage(_ t:Target)->Data {
        let image=NSImage(size:NSSize(width:900,height:620))
        image.lockFocus()
        func box(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ hex:Int,_ radius:Int=16){
            NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat(hex>>8 & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1).setFill()
            NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:CGFloat(radius),yRadius:CGFloat(radius)).fill()
        }
        func line(_ s:String,_ x:Int,_ y:Int,_ n:CGFloat,_ c:NSColor = .black){
            (s as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:[.font:NSFont.systemFont(ofSize:n,weight:.medium),.foregroundColor:c])
        }
        if t.id == "desktop" {
            // 逼真的 macOS 全局桌面演示画面（菜单栏 + Codex 窗口 + Dock）
            box(0,0,900,620,0x141b2d,0)
            // 顶部 macOS 菜单栏
            box(0,590,900,30,0x1f2940,0)
            line("   Codex   文件   编辑   视图   窗口",16,597,14,.white)
            line("Wi-Fi  100%  21:12",748,597,14,.lightGray)
            // 居中 Codex 窗口
            box(70,94,760,476,0xf8f9fb,14)
            for (i,h) in [0xff5f57,0xfebc2e,0x28c840].enumerated(){box(92+22*i,542,13,13,h,7)}
            line("Codex · 远窗",402,540,16,.darkGray)
            box(340,425,460,62,0xdce8ff,14)
            line("帮我检查这一轮测试结果并准备发布。",362,445,22)
            line("已完成全部测试，100% 通过。",102,350,24)
            line("需要我继续下一步吗？",102,308,24)
            box(102,226,156,54,0x2056cb,12);line("继续",155,240,22,.white)
            line("全局操控演示  ·  已接收 \(clicks) 次操作",102,178,18,.gray)
            box(96,112,708,54,0xe7ebf0,12)
            let shown=sampleText.replacingOccurrences(of:"\n",with:" ↵ ")
            line(shown.isEmpty ? "可操控整个屏幕：点击、拖动、输入中文或呼出聚焦搜索":String(shown.suffix(28)),114,128,20,.darkGray)
            if held != nil {line("按住拖动中",690,178,18,.systemRed)}
            // 底部 Dock 栏
            box(240,14,420,56,0x26324d,18)
            for (i,h) in [0x3b82f6,0x10b981,0x8b5cf6,0xf59e0b,0xef4444,0x06b6d4].enumerated(){
                box(264+64*i,22,40,40,h,10)
            }
            let cx=cursor.x*900,cy=(1-cursor.y)*620
            NSColor.systemRed.setStroke()
            let ring=NSBezierPath(ovalIn:NSRect(x:cx-13,y:cy-13,width:26,height:26));ring.lineWidth=3.5;ring.stroke()
            image.unlockFocus()
            return NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.jpeg,properties:[.compressionFactor:0.8])!
        }
        box(0,0,900,620,0xf8f9fb,0)
        for (i,h) in [0xff7863,0xffc34a,0x36c595].enumerated(){box(26+25*i,577,16,16,h)}
        line(t.app,380,571,20,.darkGray)
        box(350,430,497,76,0xdce8ff)
        line("请帮我检查这一轮的测试结果。",380,450,28)
        line("已完成 12 项测试，全部通过。",55,340,30)
        line("要继续下一轮吗？",55,288,30)
        box(55,188,200,71,0x2056cb);line("继续",123,204,28,.white)
        line("练习模式  ·  已接收 \(clicks) 次操作",55,120,22,.gray)
        box(45,24,810,78,0xe7ebf0)
        let shown=sampleText.replacingOccurrences(of:"\n",with:" ↵ ")
        line(shown.isEmpty ? "试试下方的文字输入栏":String(shown.suffix(26)),72,46,26,.darkGray)
        if t.id != "test" {line("这是第二个练习窗口",560,340,24,.systemOrange)}
        if held != nil {line("按住拖动中",700,120,22,.systemRed)}
        // Pointer marker at the last demo pointer position (image origin is bottom-left).
        let cx=cursor.x*900,cy=(1-cursor.y)*620
        NSColor.systemRed.setStroke()
        let ring=NSBezierPath(ovalIn:NSRect(x:cx-14,y:cy-14,width:28,height:28));ring.lineWidth=4;ring.stroke()
        image.unlockFocus()
        return NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.jpeg,properties:[:])!
    }
}
