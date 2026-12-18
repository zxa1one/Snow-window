import SwiftUI
import UIKit

struct WorkspaceView: View {
    @ObservedObject var store: SessionStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var draftText: String = ""
    @State private var isComposing: Bool = false
    @State private var inputFocused: Bool = false
    // 横屏全屏模式下的按需悬浮层控制
    @State private var landscapeHUDVisible: Bool = true
    @State private var landscapeShowTrackpad: Bool = false
    @State private var landscapeShowKeyboard: Bool = false
    @State private var landscapeShowCompose: Bool = false

    @State private var showNotificationsSheet: Bool = false
    @State private var showDiagnosticsSheet: Bool = false
    @State private var showDisconnectConfirm: Bool = false
    @Namespace private var modePillNamespace

    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    private var displayHostName: String {
        store.hostName.isEmpty ? (store.target?.hostDisplay ?? "我的 Mac") : store.hostName
    }

    private var hasMultipleWindows: Bool {
        store.windows.count > 1
    }

    var body: some View {
        ZStack {
            AmbientGlassBackground()

            if isLandscape {
                landscapeImmersiveBody
            } else {
                portraitGlassBody
            }
        }
        .statusBarHidden(isLandscape && !landscapeHUDVisible)
        .sheet(isPresented: $showNotificationsSheet) {
            NotificationsSheet(store: store)
        }
        .sheet(isPresented: $showDiagnosticsSheet) {
            DiagnosticsSheet(store: store)
        }
        .confirmationDialog("断开与「\(displayHostName)」的连接？", isPresented: $showDisconnectConfirm, titleVisibility: .visible) {
            Button("断开连接", role: .destructive) {
                draftText = ""
                inputFocused = false
                store.disconnect(reason: "已断开连接。停止全部设备访问请在 Mac 端点击「停止共享」。", clearSaved: true)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("断开后将清空本机内存中的画面缓存与会话令牌。")
        }
        .onChange(of: isLandscape) { _, landscape in
            if !landscape {
                landscapeHUDVisible = true
                landscapeShowTrackpad = false
                landscapeShowKeyboard = false
                landscapeShowCompose = false
            }
        }
    }

    // MARK: - 1. 整个横屏沉浸模式（Sharkode 风格液态玻璃悬浮层）

    private var landscapeImmersiveBody: some View {
        ZStack {
            RemoteCanvasView(
                image: store.currentImage,
                cursor: store.cursor,
                showCursor: store.canControl && store.interactionMode == .trackpad,
                isDragging: store.isDragging,
                canControl: store.canControl,
                interactionMode: store.interactionMode,
                resetToken: store.zoomResetToken,
                edgeToEdge: true,
                showZoomOverlay: landscapeHUDVisible && !landscapeShowTrackpad && !landscapeShowKeyboard && !landscapeShowCompose,
                onTapNormalized: { point in
                    Task { await store.tapAt(point) }
                }
            )
            .ignoresSafeArea()
            .accessibilityIdentifier("remoteCanvas")

            if landscapeHUDVisible {
                VStack(spacing: 8) {
                    landscapeFloatingTopBar

                    if let banner = store.bannerMessage {
                        floatingBanner(banner, isError: store.bannerIsError)
                            .frame(maxWidth: 520)
                    }

                    Spacer()

                    if store.canControl {
                        if landscapeShowTrackpad && !landscapeShowCompose && !landscapeShowKeyboard {
                            HStack {
                                Spacer()
                                VStack(spacing: 8) {
                                    HStack {
                                        Text("触控板")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        if store.protoVersion >= 2 {
                                            dragTogglePill
                                        }
                                    }
                                    TrackpadView(
                                        isDragging: store.isDragging,
                                        canControl: store.canControl,
                                        minHeight: 130,
                                        onMove: { dx, dy in store.moveCursor(deltaX: dx, deltaY: dy) },
                                        onClick: { button, count in Task { await store.click(button: button, count: count) } },
                                        onScroll: { dx, dy in Task { await store.scroll(dx: dx, dy: dy) } }
                                    )
                                }
                                .frame(width: 270, height: 175)
                                .padding(10)
                                .glassCard(cornerRadius: 22, clear: true)
                                .transition(.scale(scale: 0.92, anchor: .bottomTrailing).combined(with: .opacity))
                            }
                            .padding(.horizontal, 16)
                        }

                        if landscapeShowKeyboard && !landscapeShowCompose {
                            TransparentKeyboardView(
                                canControl: store.canControl,
                                onTypeChar: { ch in Task { _ = await store.sendText(ch) } },
                                onSendKey: { key, shift, cmd in Task { await store.sendKey(key, shift: shift, cmd: cmd) } },
                                onOpenChineseInput: {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        landscapeShowKeyboard = false
                                        landscapeShowCompose = true
                                        inputFocused = true
                                    }
                                }
                            )
                            .padding(10)
                            .glassCard(cornerRadius: 22, clear: true)
                            .frame(maxWidth: 540)
                            .padding(.horizontal, 16)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        if landscapeShowCompose {
                            HStack(spacing: 8) {
                                composeBar
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        inputFocused = false
                                        landscapeShowCompose = false
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption.bold())
                                        .frame(width: 34, height: 34)
                                        .glassCapsule()
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("dismissKeyboardButton")
                            }
                            .padding(10)
                            .glassCard(cornerRadius: 22)
                            .frame(maxWidth: 560)
                            .padding(.horizontal, 16)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        } else {
                            landscapeBottomPillDock
                        }
                    } else {
                        readOnlyGlassPill
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 10)
                .transition(.opacity)
            } else {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                landscapeHUDVisible = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Circle().fill(statusColor).frame(width: 7, height: 7)
                                Text(displayHostName)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                Image(systemName: "slider.horizontal.3")
                                    .font(.caption2.bold())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .glassCapsule()
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                        .padding(.trailing, 14)
                    }
                    Spacer()
                }
            }
        }
    }

    private var landscapeFloatingTopBar: some View {
        HStack(spacing: 10) {
            hostBadgeView

            if hasMultipleWindows {
                Divider().frame(height: 16).opacity(0.4)
                windowTabsStrip
            }

            if store.canControl {
                wakeButton
            }

            Spacer(minLength: 4)

            topActionButtons(showHideHUD: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .glassCapsule()
        .padding(.horizontal, 14)
    }

    private var landscapeBottomPillDock: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    store.interactionMode = .trackpad
                    landscapeShowKeyboard = false
                    landscapeShowTrackpad.toggle()
                }
            } label: {
                Label("触控板", systemImage: "rectangle.and.hand.point.up.left")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(landscapeShowTrackpad ? .white : .primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassCapsule(active: landscapeShowTrackpad, clear: !landscapeShowTrackpad)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("modeToggleButton")

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    store.interactionMode = .keyboard
                    landscapeShowTrackpad = false
                    landscapeShowKeyboard.toggle()
                }
            } label: {
                Label("键盘", systemImage: "keyboard")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(landscapeShowKeyboard ? .white : .primary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .glassCapsule(active: landscapeShowKeyboard, clear: !landscapeShowKeyboard)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                    store.interactionMode = .directTap
                    landscapeShowTrackpad = false
                    landscapeShowKeyboard = false
                }
            } label: {
                Label("轻点", systemImage: "hand.tap")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(store.interactionMode == .directTap ? .white : .primary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .glassCapsule(active: store.interactionMode == .directTap, clear: store.interactionMode != .directTap)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    landscapeShowTrackpad = false
                    landscapeShowKeyboard = false
                    landscapeShowCompose = true
                    inputFocused = true
                }
            } label: {
                Label("中文", systemImage: "character.textbox")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .glassCapsule(clear: true)
            }
            .buttonStyle(.plain)

            glassQuickKey("回车 ↵", prominent: true) {
                Task { await store.sendKey("enter") }
            }
            .accessibilityIdentifier("remoteEnterButton")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassCapsule()
    }

    // MARK: - 2. 竖屏极简液态玻璃工作台

    private var portraitGlassBody: some View {
        VStack(spacing: 10) {
            // 顶部液态玻璃单行栏（多窗口时才优雅展开窗口切换条）
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    hostBadgeView
                    if store.canControl && !hasMultipleWindows {
                        wakeButton
                    }
                    Spacer(minLength: 4)
                    topActionButtons(showHideHUD: false)
                }
                if hasMultipleWindows {
                    HStack(spacing: 8) {
                        windowTabsStrip
                        if store.canControl {
                            wakeButton
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .glassCard(cornerRadius: 22)
            .padding(.horizontal, 10)
            .padding(.top, 4)

            if let banner = store.bannerMessage {
                floatingBanner(banner, isError: store.bannerIsError)
                    .padding(.horizontal, 10)
            }

            // 紧贴远程画面真实比例的画布（无上下大黑边！）
            RemoteCanvasView(
                image: store.currentImage,
                cursor: store.cursor,
                showCursor: store.canControl && store.interactionMode == .trackpad,
                isDragging: store.isDragging,
                canControl: store.canControl,
                interactionMode: store.interactionMode,
                resetToken: store.zoomResetToken,
                edgeToEdge: false,
                showZoomOverlay: true,
                onTapNormalized: { point in
                    Task { await store.tapAt(point) }
                }
            )
            .padding(.horizontal, 10)
            .accessibilityIdentifier("remoteCanvas")

            if store.canControl {
                // 底部极简透明玻璃操控区
                portraitGlassDock
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                if store.interactionMode != .trackpad || inputFocused {
                    Spacer(minLength: 0)
                }
            } else {
                Spacer(minLength: 0)
                readOnlyGlassPill
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
    }

    private var portraitGlassDock: some View {
        VStack(spacing: 10) {
            // 极简顶行：全部采用苹果原生 Liquid Glass（含液态滑动选中药丸与 GlassEffectContainer 融合）
            HStack(spacing: 8) {
                liquidModePicker
                    .accessibilityIdentifier("modeToggleButton")

                Spacer(minLength: 4)

                liquidRightActionGroup
            }

            // 1. 触控板模式：完全透明的液态玻璃触控板（直接透出背后像素雪花）
            if store.interactionMode == .trackpad && !inputFocused {
                TrackpadView(
                    isDragging: store.isDragging,
                    canControl: store.canControl,
                    minHeight: 160,
                    onMove: { dx, dy in store.moveCursor(deltaX: dx, deltaY: dy) },
                    onClick: { button, count in Task { await store.click(button: button, count: count) } },
                    onScroll: { dx, dy in Task { await store.scroll(dx: dx, dy: dy) } }
                )
                .transition(.opacity)
            }

            // 2. 键盘模式：全透明液态玻璃 Mac 虚拟键盘（每个按键透明玻璃，背后雪花清晰可见）
            if store.interactionMode == .keyboard && !inputFocused {
                TransparentKeyboardView(
                    canControl: store.canControl,
                    onTypeChar: { ch in Task { _ = await store.sendText(ch) } },
                    onSendKey: { key, shift, cmd in Task { await store.sendKey(key, shift: shift, cmd: cmd) } },
                    onOpenChineseInput: { inputFocused = true }
                )
                .transition(.opacity)
            }

            // 3. 底部透明玻璃中文输入栏
            composeBar
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: (store.interactionMode == .trackpad && !inputFocused) ? .infinity : nil)
    }

    // MARK: - 共享子组件（苹果原生 Liquid Glass 分段滑块与按钮组）

    @ViewBuilder
    private var liquidModePicker: some View {
        let content = HStack(spacing: 2) {
            modeSegmentButton(mode: .trackpad, title: "触控板", icon: "rectangle.and.hand.point.up.left")
            modeSegmentButton(mode: .keyboard, title: "键盘", icon: "keyboard")
            modeSegmentButton(mode: .directTap, title: "轻点", icon: "hand.tap")
        }
        .padding(3)

        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 4) {
                content
                    .glassEffect(.clear, in: .capsule)
            }
        } else {
            content
                .glassCapsule(clear: true)
        }
    }

    @ViewBuilder
    private var liquidRightActionGroup: some View {
        let buttons = HStack(spacing: 6) {
            if inputFocused {
                glassQuickKey("回车 ↵", prominent: true) {
                    Task { await store.sendKey("enter") }
                }
                .accessibilityIdentifier("remoteEnterButton")

                Button {
                    inputFocused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.caption.bold())
                        .frame(width: 32, height: 30)
                        .glassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dismissKeyboardButton")
                .accessibilityLabel("收起键盘")
            } else if store.interactionMode == .trackpad {
                if store.protoVersion >= 2 {
                    dragTogglePill
                }
                glassQuickKey("回车 ↵", prominent: true) {
                    Task { await store.sendKey("enter") }
                }
                .accessibilityIdentifier("remoteEnterButton")
            } else if store.interactionMode == .directTap {
                glassQuickKey("回车 ↵", prominent: true) {
                    Task { await store.sendKey("enter") }
                }
                .accessibilityIdentifier("remoteEnterButton")
                glassQuickKey("Esc") {
                    Task { await store.sendKey("escape") }
                }
            }
        }

        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 8) {
                buttons
            }
        } else {
            buttons
        }
    }

    private func modeSegmentButton(mode: InteractionMode, title: String, icon: String) -> some View {
        let active = store.interactionMode == mode
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                store.interactionMode = mode
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.caption2.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? Color.accentColor : .primary.opacity(0.76))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background {
                    if active {
                        if #available(iOS 26.0, *) {
                            Capsule()
                                .fill(Color.clear)
                                .glassEffect(.regular.tint(Color.accentColor.opacity(0.18)).interactive(), in: .capsule)
                                .matchedGeometryEffect(id: "modeLiquidPill", in: modePillNamespace)
                        } else {
                            Capsule()
                                .fill(.thinMaterial)
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.75), lineWidth: 0.9))
                                .matchedGeometryEffect(id: "modeLiquidPill", in: modePillNamespace)
                        }
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private var dragTogglePill: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Task { await store.setDragging(!store.isDragging) }
        } label: {
            Label(store.isDragging ? "释放" : "拖拽", systemImage: store.isDragging ? "lock.open.fill" : "hand.pinch")
                .font(.caption.weight(.semibold))
                .foregroundStyle(store.isDragging ? .red : .primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .glassCapsule(tint: store.isDragging ? .red : nil, active: false, interactive: true, clear: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trackpadDragToggle")
    }

    private var wakeButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await store.raiseCurrentWindow() }
        } label: {
            Label("唤起", systemImage: "sun.max")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .glassCapsule()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("raiseWindowButton")
        .accessibilityLabel("唤醒 Mac 屏幕并置顶当前窗口")
    }

    private var hostBadgeView: some View {
        Menu {
            Section("已连接电脑 · \(displayHostName)") {
                ForEach(store.windows) { win in
                    Button {
                        if store.currentWindow?.id != win.id {
                            draftText = ""
                            store.selectWindow(win)
                        }
                    } label: {
                        let isSelected = store.currentWindow?.id == win.id
                        Label(
                            win.app,
                            systemImage: isSelected ? "checkmark" : (win.desktop ? "display" : "macwindow")
                        )
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .shadow(color: statusColor.opacity(0.75), radius: 4)

                Image(systemName: "desktopcomputer")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(displayHostName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityIdentifier("connectedHostName")

                if hasMultipleWindows {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                if !store.canControl {
                    Text("只读")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.22), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("connectionStatusBadge")
    }

    private var windowTabsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(store.windows) { win in
                    let selected = store.currentWindow?.id == win.id
                    Button {
                        if !selected {
                            draftText = ""
                            store.selectWindow(win)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: win.desktop ? "display" : "macwindow")
                                .font(.caption2)
                            Text(win.app)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(selected ? .white : .primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .glassCapsule(active: selected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("windowTab_\(win.id)")
                }
            }
        }
    }

    private func topActionButtons(showHideHUD: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                showNotificationsSheet = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bell")
                        .font(.caption.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .glassCircle()
                    if store.unreadSimulatedCount > 0 {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 7, height: 7)
                            .offset(x: -5, y: 5)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("notificationsButton")
            .accessibilityLabel("任务提醒（模拟）")

            Button {
                OrientationController.setLandscape(!isLandscape)
            } label: {
                Image(systemName: isLandscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                    .font(.caption.weight(.semibold))
                    .frame(width: 32, height: 32)
                    .glassCircle()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("orientationToggleButton")
            .accessibilityLabel(isLandscape ? "切换回竖屏" : "进入全屏横屏")

            if showHideHUD {
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        landscapeHUDVisible = false
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .glassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("隐藏悬浮工具栏")
            }

            Menu {
                Section("已连接电脑") {
                    Label(displayHostName, systemImage: "laptopcomputer")
                }
                if store.canControl && store.protoVersion >= 2 {
                    Section("Mac 全局快捷键") {
                        Button {
                            Task { await store.sendKey("space", cmd: true) }
                        } label: {
                            Label("聚焦搜索（⌘ Space）", systemImage: "magnifyingglass")
                        }
                        Button {
                            Task { await store.sendKey("tab", cmd: true) }
                        } label: {
                            Label("切换应用（⌘ Tab）", systemImage: "rectangle.stack")
                        }
                        Button {
                            Task { await store.sendKey("c", cmd: true) }
                        } label: {
                            Label("复制（⌘ C）", systemImage: "doc.on.doc")
                        }
                        Button {
                            Task { await store.sendKey("v", cmd: true) }
                        } label: {
                            Label("粘贴（⌘ V）", systemImage: "doc.on.clipboard")
                        }
                        Button {
                            Task { await store.sendKey("escape") }
                        } label: {
                            Label("退出 / 取消（Esc）", systemImage: "escape")
                        }
                    }
                }
                Section("操作") {
                    Button {
                        store.manualRefresh()
                    } label: {
                        Label("立即刷新画面", systemImage: "arrow.clockwise")
                    }
                    Button {
                        store.togglePause()
                    } label: {
                        Label(store.isPaused ? "恢复自动刷新" : "暂停自动刷新", systemImage: store.isPaused ? "play.circle" : "pause.circle")
                    }
                }
                Section("刷新频率") {
                    ForEach(RefreshInterval.allCases) { item in
                        Button {
                            store.updateRefreshInterval(item)
                        } label: {
                            if store.refreshInterval == item {
                                Label(item.label, systemImage: "checkmark")
                            } else {
                                Text(item.label)
                            }
                        }
                    }
                }
                Section {
                    Button {
                        showDiagnosticsSheet = true
                    } label: {
                        Label("刷新与延迟测量", systemImage: "waveform.path.ecg")
                    }
                    Toggle(isOn: $store.rememberSession) {
                        Label("记住本次共享", systemImage: "key")
                    }
                }
                Section {
                    Button(role: .destructive) {
                        showDisconnectConfirm = true
                    } label: {
                        Label("断开连接", systemImage: "xmark.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.caption.weight(.bold))
                    .frame(width: 32, height: 32)
                    .glassCircle()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("moreMenuButton")
        }
    }

    private func floatingBanner(_ text: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .font(.caption)
                .foregroundStyle(isError ? .orange : .accentColor)
            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if case .interrupted = store.connectionState {
                Button("重新配对") {
                    store.disconnect(reason: "连接已中断，请重新扫码或输入链接。", clearSaved: false)
                }
                .font(.caption.bold())
            }
            Button {
                store.showBanner(nil)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .glassCard(cornerRadius: 16, tint: isError ? .orange : .accentColor)
        .accessibilityIdentifier("workspaceBanner")
    }

    private var composeBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ComposedTextInput(
                text: $draftText,
                isComposing: $isComposing,
                isFocused: $inputFocused
            )
            .frame(height: inputFocused ? 62 : 40)
            .glassCard(cornerRadius: 16, tint: inputFocused ? .accentColor : nil, clear: true)

            Button {
                guard !isComposing else {
                    store.showBanner("请先在输入法候选栏确认中文后再发送", isError: false)
                    return
                }
                let textToSend = draftText
                guard !textToSend.isEmpty else { return }
                Task {
                    let ok = await store.sendText(textToSend)
                    if ok && draftText == textToSend {
                        draftText = ""
                    }
                }
            } label: {
                Text(isComposing ? "选词中" : "发送")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 40)
                    .glassCapsule(active: true)
            }
            .buttonStyle(.plain)
            .opacity(draftText.isEmpty || isComposing || store.isSendingAction ? 0.45 : 1.0)
            .disabled(draftText.isEmpty || isComposing || store.isSendingAction)
            .accessibilityIdentifier("sendTextButton")
        }
    }

    private var readOnlyGlassPill: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye")
                .foregroundStyle(.orange)
            Text("当前为只读模式，仅可查看与缩放「\(displayHostName)」的画面。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassCapsule()
        .accessibilityIdentifier("readOnlyNotice")
    }

    private func glassQuickKey(_ title: String, icon: String? = nil, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Group {
                if let icon {
                    Label(title, systemImage: icon)
                } else {
                    Text(title)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(prominent ? Color.accentColor : .primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .glassCapsule(tint: prominent ? .accentColor : nil, active: false, interactive: true, clear: true)
        }
        .buttonStyle(.plain)
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return .green
        case .connecting: return .yellow
        case .interrupted: return .orange
        case .disconnected: return .gray
        }
    }
}
