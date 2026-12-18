import AppKit
import ScreenCaptureKit
import ApplicationServices
import IOKit.pwr_mgt

struct Target:Identifiable {
    let id:String
    let app:String
    let title:String
    var window:SCWindow? = nil
    var screen:SCDisplay? = nil
    var pid:pid_t? {window?.owningApplication?.processID}
    var bounds:CGRect {window?.frame ?? screen?.frame ?? .zero}
    var info:[String:Any] { ["id":id,"app":app,"title":title,"desktop":screen != nil] }
}
struct Notice:LocalizedError {
    let reason:String
    init(_ reason:String){self.reason=reason}
    var errorDescription:String? {reason}
}
@MainActor enum Desktop {
    static func list() async throws -> [Target] {
        let content=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        let windows=content.windows.compactMap{w -> Target? in
            guard let a=w.owningApplication,a.processID != getpid(),w.windowLayer==0,w.frame.width>=160,w.frame.height>=110 else{return nil}
            let title=w.title?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            return Target(id:"w\(w.windowID)",app:a.applicationName,title:title.isEmpty ? "窗口 \(w.windowID)":title,window:w)
        }
        let displays = content.displays.enumerated().map { i, d in
            let name = content.displays.count == 1 ? "整个屏幕（全局操控）" : "显示器 \(i + 1)（全局操控）"
            return Target(id: "d\(d.displayID)", app: name, title: "可操控整台 Mac 与所有应用", screen: d)
        }
        return displays + windows
    }
    static func frame(_ t:Target) async throws -> Data {
        let filter:SCContentFilter
        if let w=t.window {filter=SCContentFilter(desktopIndependentWindow:w)}
        else if let d=t.screen {filter=SCContentFilter(display:d,excludingWindows:[])}
        else {throw Notice("找不到窗口")}
        let size=filter.contentRect.size
        guard size.width>1,size.height>1 else{throw Notice("窗口不可见")}
        let factor=min(1.5,1550/max(size.width,size.height))
        let config=SCStreamConfiguration()
        config.width=Int(size.width*factor);config.height=Int(size.height*factor)
        config.ignoreShadowsSingleWindow=true
        config.showsCursor=true
        let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        guard let data=NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.72]) else{throw Notice("画面暂不可用")}
        return data
    }
    // Only send window input if the shared window is the topmost normal window.
    static func liveRect(_ t:Target,at point:CGPoint?=nil) throws -> CGRect {
        if let d=t.screen {return CGDisplayBounds(d.displayID)}
        guard let w=t.window,let pid=t.pid,
              NSWorkspace.shared.frontmostApplication?.processIdentifier==pid,
              let rows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]]
        else {throw Notice("请先点「唤起」，把目标窗口切到前台")}
        for row in rows {
            guard let raw=row[kCGWindowBounds as String] as? NSDictionary,
                  let r=CGRect(dictionaryRepresentation:raw),
                  (row[kCGWindowAlpha as String] as? Double ?? 1)>0 else{continue}
            if row[kCGWindowNumber as String] as? UInt32 == w.windowID && row[kCGWindowOwnerPID as String] as? Int32 == pid {return r}
            if let p=point,r.contains(p) {throw Notice("点击处有遮挡，请先唤起目标窗口")}
            if (row[kCGWindowLayer as String] as? Int)==0 && r.width>40 && r.height>40 {break}
        }
        throw Notice("目标窗口不在前台，已取消操作。请先点「唤起」")
    }
    /// 点亮可能处于黑屏/息屏状态的显示器（系统级用户活动声明）
    static func wakeDisplay() {
        var assertionID: IOPMAssertionID = 0
        let reason = "远窗正在唤醒 Mac 屏幕" as CFString
        if IOPMAssertionDeclareUserActivity(reason, kIOPMUserActiveLocal, &assertionID) == kIOReturnSuccess {
            IOPMAssertionRelease(assertionID)
        }
    }
    static func raise(_ t:Target) throws {
        wakeDisplay()
        guard let pid=t.pid,let a=NSRunningApplication(processIdentifier:pid),let target=t.window else{return}
        a.activate(options:[])
        var value:CFTypeRef?
        let app=AXUIElementCreateApplication(pid)
        guard AXUIElementCopyAttributeValue(app,kAXWindowsAttribute as CFString,&value) == .success,
              let windows=value as? [AXUIElement] else{return}
        let matches=windows.filter{ item in
            var title:CFTypeRef?
            AXUIElementCopyAttributeValue(item,kAXTitleAttribute as CFString,&title)
            return (title as? String)==target.title
        }
        if matches.count==1 {AXUIElementPerformAction(matches[0],kAXRaiseAction as CFString)}
    }
    // Keys allowed for the "key" action. Legacy actions enter/escape/delete map here too.
    static let keyCodes:[String:CGKeyCode]=["enter":36,"tab":48,"space":49,"delete":51,"escape":53,"forwarddelete":117,
                                          "left":123,"right":124,"down":125,"up":126,"home":115,"end":119,"pageup":116,"pagedown":121,
                                          "a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,"q":12,"w":13,"e":14,"r":15,
                                          "y":16,"t":17,"o":31,"u":32,"i":34,"p":35,"l":37,"j":38,"k":40,"n":45,"m":46]
    static func key(_ code:CGKeyCode,shift:Bool=false,cmd:Bool=false){
        var flags:CGEventFlags = []
        if shift {flags.insert(.maskShift)}
        if cmd {flags.insert(.maskCommand)}
        for down in [true,false] {
            let e=CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:down)
            if !flags.isEmpty {e?.flags = flags}
            e?.post(tap:.cghidEventTap)
        }
    }
    static func type(_ t:Target,_ text:String) throws {
        for part in chunks(text) {
            _=try liveRect(t)
            for down in [true,false] {
                let e=CGEvent(keyboardEventSource:nil,virtualKey:0,keyDown:down)
                e?.keyboardSetUnicodeString(stringLength:part.count,unicodeString:part)
                e?.post(tap:.cghidEventTap)
            }
        }
    }
    static func point(_ rect:CGRect,_ args:[String:Any]) throws -> CGPoint {
        guard let x=args["x"] as? Double, let y=args["y"] as? Double,
              (0...1).contains(x),(0...1).contains(y) else{throw Notice("坐标无效")}
        return CGPoint(x:rect.minX+min(rect.width-1,rect.width*x),y:rect.minY+min(rect.height-1,rect.height*y))
    }
    static func mouse(_ kind:CGEventType,_ p:CGPoint,_ button:CGMouseButton,clicks:Int64=1){
        let e=CGEvent(mouseEventSource:nil,mouseType:kind,mouseCursorPosition:p,mouseButton:button)
        e?.setIntegerValueField(.mouseEventClickState,value:clicks)
        e?.post(tap:.cghidEventTap)
    }
    /// Releases a held button at the current pointer location. Never throws: used when a session ends or input times out.
    static func release(_ button:String){
        let p=CGEvent(source:nil)?.location ?? .zero
        if button=="right" {mouse(.rightMouseUp,p,.right)} else {mouse(.leftMouseUp,p,.left)}
    }
    /// `held` is the button currently pressed through 远窗 ("left"/"right"), tracked by Host.
    static func act(_ t:Target,_ args:[String:Any],held:String?=nil) throws {
        guard AXIsProcessTrusted() else {throw Notice("请在 Mac 授予辅助功能权限")}
        let action=args["action"] as? String ?? ""
        if action=="raise" {try raise(t);return}
        // Releasing a button must work even if the window lost focus.
        if action=="button",(args["down"] as? Bool)==false {release(args["button"] as? String ?? "left");return}
        let rect=try liveRect(t)
        guard rect.width>1,rect.height>1 else{throw Notice("目标不可用")}
        switch action {
        case "move":
            let p=try point(rect,args)
            _=try liveRect(t,at:p)
            switch held {
            case "left"?: mouse(.leftMouseDragged,p,.left)
            case "right"?: mouse(.rightMouseDragged,p,.right)
            default: mouse(.mouseMoved,p,.left)
            }
        case "button":
            let p=try point(rect,args)
            _=try liveRect(t,at:p)
            if args["button"] as? String=="right" {mouse(.rightMouseDown,p,.right)} else {mouse(.leftMouseDown,p,.left)}
        case "click":
            let p=try point(rect,args)
            _=try liveRect(t,at:p)
            let right=args["button"] as? String=="right"
            let count=min(2,max(1,args["count"] as? Int ?? 1))
            for n in 1...count {
                if right {mouse(.rightMouseDown,p,.right,clicks:Int64(n));mouse(.rightMouseUp,p,.right,clicks:Int64(n))}
                else {mouse(.leftMouseDown,p,.left,clicks:Int64(n));mouse(.leftMouseUp,p,.left,clicks:Int64(n))}
            }
        case "scroll":
            let p=try point(rect,args)
            _=try liveRect(t,at:p)
            let dx=Int32(max(-2000,min(2000,args["dx"] as? Double ?? 0)))
            let dy=Int32(max(-2000,min(2000,args["dy"] as? Double ?? 0)))
            let e=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:2,wheel1:dy,wheel2:dx,wheel3:0)
            e?.location=p;e?.post(tap:.cghidEventTap)
        case "key":
            guard let name=args["key"] as? String,let code=keyCodes[name] else{throw Notice("不支持的按键")}
            key(code,shift:args["shift"] as? Bool ?? false,cmd:args["cmd"] as? Bool ?? false)
        case "text" where args["lines"] as? Bool==true:
            // Multi-line text: newlines become Shift+Return so chat apps insert a line break instead of sending.
            guard let text=args["text"] as? String,!text.isEmpty,text.utf16.count<=2000 else{throw Notice("每次最多输入 2000 个字符")}
            guard text.unicodeScalars.allSatisfy({$0=="\n" || !CharacterSet.controlCharacters.contains($0)}) else {throw Notice("文字中含有不支持的控制字符")}
            for (i,line) in text.components(separatedBy:"\n").enumerated() {
                if i>0 {_=try liveRect(t);key(36,shift:true)}
                if !line.isEmpty {try type(t,line)}
            }
        case "tap","up","down":
            guard let x=args["x"] as? Double, let y=args["y"] as? Double,
                  (0...1).contains(x),(0...1).contains(y) else{throw Notice("坐标无效")}
            let p=CGPoint(x:rect.minX+min(rect.width-1,rect.width*x),y:rect.minY+min(rect.height-1,rect.height*y))
            _=try liveRect(t,at:p)
            if action=="tap" {
                for kind in [CGEventType.leftMouseDown,.leftMouseUp] {
                    let e=CGEvent(mouseEventSource:nil,mouseType:kind,mouseCursorPosition:p,mouseButton:.left)
                    e?.setIntegerValueField(.mouseEventClickState,value:1)
                    e?.post(tap:.cghidEventTap)
                }
            }else{
                let e=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:action=="up" ? 360:-360,wheel2:0,wheel3:0)
                e?.location=p;e?.post(tap:.cghidEventTap)
            }
        case "text":
            guard let text=args["text"] as? String,!text.isEmpty,text.utf16.count<=2000 else{throw Notice("每次最多输入 2000 个字符")}
            guard text.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0)}) else {throw Notice("请使用单行文字，回车需单独点击")}
            try type(t,text)
        case "enter","escape","delete":
            key(keyCodes[action]!)
        default:throw Notice("未知操作")
        }
    }
    static func chunks(_ text:String)->[[UniChar]] {
        var result=[[UniChar]](),part=[UniChar]()
        for scalar in text.unicodeScalars {
            if part.count+scalar.utf16.count>18 {result.append(part);part=[]}
            part.append(contentsOf:scalar.utf16)
        }
        if !part.isEmpty {result.append(part)}
        return result
    }
}
