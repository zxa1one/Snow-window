import SwiftUI

@main struct WindowLink:App {
    @StateObject var host=Host()
    var body:some Scene{
        Window("远窗",id:"main"){
            Home(h:host).onDisappear{host.stop()}
        }.windowResizability(.contentSize).windowStyle(.hiddenTitleBar)
    }
}
struct Home:View {
    @ObservedObject var h:Host
    @Environment(\.openURL) var openURL
    let brand=Color(red:0.16,green:0.36,blue:0.9)
    var body:some View{
        VStack(alignment:.leading,spacing:20) {
            HStack(spacing:12){
                Image(systemName:"macbook.and.iphone").font(.system(size:25)).foregroundStyle(.white).frame(width:50,height:50).background(brand,in:RoundedRectangle(cornerRadius:14))
                VStack(alignment:.leading,spacing:3){
                    Text("远窗").font(.title.bold())
                    Text("用手机接手这台 Mac 上的工作").foregroundStyle(.secondary)
                }
                Spacer()
                Circle().fill(h.active ? Color.green:Color.gray).frame(width:8,height:8)
                Text(h.state).fontWeight(.medium)
            }
            Divider()
            if h.active {
                VStack(spacing:14){
                    if h.url.isEmpty {ProgressView()}
                    else if h.url.hasPrefix("http://127.") {
                        Image(systemName:"macwindow").font(.system(size:58)).foregroundStyle(brand)
                        Text("当前只能在这台 Mac 打开").font(.title2.bold())
                        Button("在浏览器打开"){h.open()}.buttonStyle(.borderedProminent).controlSize(.large)
                        Button("复制连接链接（供 iOS 模拟器调试）"){
                            NSPasteboard.general.clearContents();NSPasteboard.general.setString(h.url,forType:.string)
                        }
                        Text("用手机时，请先停止，再选择「手机组网」。").foregroundStyle(.secondary)
                    }else{
                        if h.showQR,let image=h.qr(){
                            Image(nsImage:image).interpolation(.none).resizable().frame(width:184,height:184).padding(12).background(.white,in:RoundedRectangle(cornerRadius:10))
                        }else{
                            Image(systemName:"qrcode").font(.system(size:60)).foregroundStyle(brand)
                        }
                        Button(h.showQR ? "隐藏二维码":"显示手机连接二维码"){h.showQR.toggle()}
                        Text("两端连接 Tailscale 后，用系统相机扫码。二维码等同于本次访问权限。").font(.callout)
                        Text("扫码后请隐藏二维码。停止共享会断开所有设备。").foregroundStyle(.secondary)
                    }
                    if !h.last.isEmpty {Text("最近一次访问  "+h.last).monospacedDigit()}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                HStack{
                    Text("关闭本窗口也会停止共享").foregroundStyle(.secondary)
                    Spacer()
                    Button("停止共享"){h.showQR=false;h.stop()}.buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
                }
            }else{
                HStack(alignment:.top,spacing:24){
                    VStack(alignment:.leading,spacing:14){
                        Text("连接方式").font(.headline)
                        Picker("",selection:$h.mode){
                            Text("本机").tag(0);Text("手机组网").tag(1)
                        }.pickerStyle(.segmented).labelsHidden()
                        if h.mode==1 {
                            Text("在 Mac 和手机登录同一 Tailscale 网络。开启共享后，手机扫码连接。").fixedSize(horizontal:false,vertical:true)
                            Link("获取 Tailscale ↗",destination:URL(string:"https://tailscale.com/download")!)
                        }else{
                            Text("在 Mac 浏览器预览。手机访问请切换到「手机组网」。").fixedSize(horizontal:false,vertical:true)
                        }
                        Divider()
                        Text("系统权限").font(.headline)
                        permission("屏幕录制",h.recording,"ScreenCapture")
                        permission("辅助功能",h.assist,"Accessibility")
                        Toggle("允许点击和键盘输入",isOn:$h.control).toggleStyle(.switch).disabled(!h.assist)
                        Text("控制会影响前台应用与真实桌面。仅在自己信任的设备上使用。").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }.frame(width:211,alignment:.leading)
                    Divider()
                    VStack(alignment:.leading,spacing:12){
                        HStack{
                            Text("共享范围").font(.headline)
                            Spacer()
                            Button("刷新",systemImage:"arrow.clockwise"){Task{await h.refresh()}}.disabled(h.refreshing)
                        }
                        if h.targets.isEmpty {
                            VStack(spacing:12){
                                Image(systemName:"macwindow.on.rectangle").font(.system(size:38)).foregroundStyle(.tertiary)
                                Text(h.recording ? "点击刷新来读取窗口":"开启屏幕录制后，选择要看的窗口").foregroundStyle(.secondary)
                                if !h.recording {
                                    Button("开启屏幕录制"){if !CGRequestScreenCaptureAccess(){settings("ScreenCapture")};h.check()}
                                }
                                Text("系统如有提示，请退出并重新打开远窗。").font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(.quaternary.opacity(0.4),in:RoundedRectangle(cornerRadius:14))
                        }else{
                            ScrollView{
                                VStack(spacing:10){
                                    ForEach(h.targets){t in
                                        Toggle(isOn:Binding(get:{h.selected.contains(t.id)},set:{v in
                                            if v {h.selected.insert(t.id)}else{h.selected.remove(t.id)}
                                        })){
                                            VStack(alignment:.leading,spacing:3){
                                                Text(t.app).fontWeight(.semibold)
                                                Text(t.title).lineLimit(1).foregroundStyle(t.screen != nil ? Color.orange:Color.secondary)
                                            }.frame(maxWidth:.infinity,alignment:.leading)
                                        }.toggleStyle(.checkbox).padding(10).background(.quaternary.opacity(0.45),in:RoundedRectangle(cornerRadius:9))
                                    }
                                }
                            }
                        }
                    }.frame(maxWidth:.infinity)
                }
                if !h.status.isEmpty {Text(h.status).foregroundStyle(.orange).lineLimit(2)}
                HStack{
                    Button("试用模拟窗口"){Task{await h.start(sample:true)}}.controlSize(.large)
                    Text("无需授予权限").foregroundStyle(.secondary)
                    Spacer()
                    Button(h.control ? "开始共享与控制":"开始只读共享"){Task{await h.start()}}.buttonStyle(.borderedProminent).controlSize(.large).disabled(h.selected.isEmpty || !h.recording || h.refreshing)
                }
            }
        }.tint(brand).padding(30).frame(width:690,height:595)
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in h.check()}
        .onAppear{h.check()}
    }
    func permission(_ name:String,_ allowed:Bool,_ key:String)->some View{
        HStack{
            Label(name,systemImage:allowed ? "checkmark.circle.fill":"circle").foregroundStyle(allowed ? Color.green:Color.primary)
            Spacer()
            Button(allowed ? "已允许":"设置"){settings(key)}.disabled(allowed)
        }
    }
    func settings(_ key:String){
        openURL(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+key)!)
    }
}
