import SwiftUI
import UIKit

/// Snow Window 极简首页（像素精致雪花 + Apple Liquid Glass）
struct PairingView: View {
    @ObservedObject var store: SessionStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var manualURL: String = ""
    @State private var showScanner: Bool = false
    @State private var showConnectSheet: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var contentAppeared: Bool = false

    private var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    var body: some View {
        ZStack {
            PixelSnowBackground(snowDensity: 34, showGrid: true)

            VStack(alignment: .leading, spacing: 0) {
                // 顶部：左上仅留飘逸软件名字，右上只留一个「设置」液态玻璃圆按钮
                topHeaderRow
                    .padding(.top, 10)

                // 错误提示或连接状态（以轻盈液态玻璃胶囊悬浮，不破坏留白）
                if let error = store.pairingError {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .padding(.top, 2)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .glassCard(cornerRadius: 18, tint: .orange)
                    .padding(.top, 18)
                    .accessibilityIdentifier("pairingErrorBanner")
                } else if store.connectionState == .connecting {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在连接电脑…")
                            .font(.subheadline.weight(.medium))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassCapsule()
                    .padding(.top, 18)
                }

                Spacer()

                // 左下角飘逸英文标语（「随时创造想法」英文版）
                heroEditorialBlock
                    .opacity(contentAppeared ? 1 : 0)
                    .offset(y: contentAppeared ? 0 : 16)

                // 左下角极简单主按钮：「连接」
                bottomActionRow
                    .padding(.top, 22)
                    .padding(.bottom, 24)
                    .opacity(contentAppeared ? 1 : 0)
                    .offset(y: contentAppeared ? 0 : 12)
            }
            .padding(.horizontal, 20)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.65).delay(0.08)) {
                contentAppeared = true
            }
        }
        .sheet(isPresented: $showScanner) {
            QRScannerView { scanned in
                showScanner = false
                manualURL = scanned
                Task { await store.connect(rawURL: scanned) }
            } onCancel: {
                showScanner = false
            }
        }
        .sheet(isPresented: $showConnectSheet) {
            ConnectSheet(
                store: store,
                manualURL: $manualURL,
                isSimulator: isSimulator,
                onScanQR: {
                    showConnectSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showScanner = true
                    }
                }
            )
            .presentationDetents([.medium])
            .presentationCornerRadius(30)
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheet(store: store)
                .presentationDetents([.medium])
                .presentationCornerRadius(30)
        }
    }

    // MARK: - 顶部：左上仅软件名，右上仅设置

    private var topHeaderRow: some View {
        HStack(spacing: 10) {
            Text("Snow Window")
                .font(SnowTypography.script(size: 31, bold: true))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 8)

            Button {
                showSettingsSheet = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 38, height: 38)
                    .glassCircle()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("manualSettingsButton")
            .accessibilityLabel("设置")
        }
    }

    // MARK: - 左下角飘逸英文标语（"随时创造想法"）

    private var heroEditorialBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Create")
                    .font(SnowTypography.editorialSerif(size: 36, weight: .regular))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .overlay(CornerBracketsOverlay())

                Text("ideas")
                    .font(SnowTypography.script(size: 46, bold: false))
                    .foregroundStyle(.primary.opacity(0.68))
            }

            Text("anytime,")
                .font(SnowTypography.script(size: 48, bold: false))
                .foregroundStyle(.primary.opacity(0.56))
                .padding(.leading, 4)

            Text("anywhere.")
                .font(SnowTypography.script(size: 46, bold: false))
                .foregroundStyle(.primary.opacity(0.64))
                .padding(.leading, 4)
        }
    }

    // MARK: - 左下角极简单按钮：「连接」

    private var bottomActionRow: some View {
        Button {
            showConnectSheet = true
        } label: {
            Text("连接")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                .padding(.horizontal, 34)
                .padding(.vertical, 14)
                .background(
                    Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.92) : Color(red: 0.08, green: 0.09, blue: 0.12))
                )
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
                )
                .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .disabled(store.connectionState == .connecting)
        .accessibilityIdentifier("scanQRButton")
    }
}

/// 四角细线取景框
private struct CornerBracketsOverlay: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let len: CGFloat = 7
            Path { p in
                p.move(to: CGPoint(x: 0, y: len)); p.addLine(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: len, y: 0))
                p.move(to: CGPoint(x: w - len, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: len))
                p.move(to: CGPoint(x: 0, y: h - len)); p.addLine(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: len, y: h))
                p.move(to: CGPoint(x: w - len, y: h)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w, y: h - len))
            }
            .stroke(Color.primary.opacity(0.42), lineWidth: 1.0)
        }
    }
}

// MARK: - 连接电脑液态玻璃弹窗（支持扫码 + 粘贴链接，兼容未来 Mac / Windows）

private struct ConnectSheet: View {
    @ObservedObject var store: SessionStore
    @Binding var manualURL: String
    let isSimulator: Bool
    let onScanQR: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                PixelSnowBackground(snowDensity: 26, showGrid: false)

                VStack(alignment: .leading, spacing: 14) {
                    if !isSimulator {
                        Button {
                            onScanQR()
                        } label: {
                            Label("扫描电脑端二维码", systemImage: "qrcode.viewfinder")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .glassCapsule(active: true)
                        }
                        .buttonStyle(.plain)
                    }

                    Text("输入或粘贴电脑端生成的连接链接（支持 Mac，后续扩展 Windows）：")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("http://127.0.0.1:49172/#令牌", text: $manualURL, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(2...4)
                        .padding(14)
                        .glassCard(cornerRadius: 16)
                        .focused($fieldFocused)
                        .accessibilityIdentifier("manualURLField")

                    HStack(spacing: 10) {
                        Button {
                            if let clip = UIPasteboard.general.string {
                                manualURL = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        } label: {
                            Label("粘贴", systemImage: "doc.on.clipboard")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .glassCapsule()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pasteURLButton")

                        Button {
                            fieldFocused = false
                            let raw = manualURL
                            dismiss()
                            Task { await store.connect(rawURL: raw) }
                        } label: {
                            Text("连接")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .glassCapsule(active: true)
                        }
                        .buttonStyle(.plain)
                        .opacity(manualURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1.0)
                        .disabled(manualURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("manualConnectButton")
                    }

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("连接电脑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 设置液态玻璃弹窗

private struct SettingsSheet: View {
    @ObservedObject var store: SessionStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                PixelSnowBackground(snowDensity: 24, showGrid: false)

                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $store.rememberSession) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("记住本次共享")
                                .font(.subheadline.weight(.medium))
                            Text("仅建议私人设备开启，电脑端停止共享后旧令牌立即失效。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .glassCard(cornerRadius: 18)

                    VStack(alignment: .leading, spacing: 8) {
                        Label("隐私与安全", systemImage: "lock.shield")
                            .font(.subheadline.weight(.semibold))
                        Text("• 仅允许本机回环或 Tailscale / 局域网私网直连，不将控制端口暴露公网。")
                        Text("• 默认不保存屏幕截图、输入文字或对话内容。")
                        Text("• 当前支持 macOS 主机，架构已预留 Windows 主机扩展。")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .glassCard(cornerRadius: 18)

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
