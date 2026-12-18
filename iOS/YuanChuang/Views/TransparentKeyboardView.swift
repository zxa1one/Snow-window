import SwiftUI
import UIKit

/// 全透明液态玻璃 Mac 虚拟键盘（Glass.clear，每个按键通透折射背后雪花）：
/// - 顶部组合键与高频功能行：Esc、⌘、⇧、⌘Space、⌘Tab、⌘C、⌘V、⌘Z
/// - 完整标准 QWERTY 透明玻璃字母键（支持大写/Command 组合）
/// - 底部功能行：Tab、方向键 ← ↑ ↓ →、空格、⌫ 退格、↵ 回车
struct TransparentKeyboardView: View {
    let canControl: Bool
    let onTypeChar: (String) -> Void
    let onSendKey: (_ key: String, _ shift: Bool, _ cmd: Bool) -> Void
    let onOpenChineseInput: () -> Void

    @State private var shiftActive: Bool = false
    @State private var cmdActive: Bool = false

    private let row1 = ["q","w","e","r","t","y","u","i","o","p"]
    private let row2 = ["a","s","d","f","g","h","j","k","l"]
    private let row3 = ["z","x","c","v","b","n","m"]

    var body: some View {
        VStack(spacing: 7) {
            // 第一行：高频控制键 + 透明玻璃功能键
            HStack(spacing: 6) {
                keyButton("Esc", width: nil) {
                    onSendKey("escape", false, false)
                }
                modifierButton("⌘", active: $cmdActive)
                keyButton("Tab", width: nil) {
                    let c = cmdActive; cmdActive = false
                    onSendKey("tab", shiftActive, c)
                    shiftActive = false
                }
                keyButton("聚焦", icon: "magnifyingglass") {
                    onSendKey("space", false, true)
                }
                keyButton("中文", icon: "character.textbox") {
                    onOpenChineseInput()
                }
                keyButton("←", width: 32) { onSendKey("left", shiftActive, cmdActive); resetMods() }
                keyButton("↑", width: 32) { onSendKey("up", shiftActive, cmdActive); resetMods() }
                keyButton("↓", width: 32) { onSendKey("down", shiftActive, cmdActive); resetMods() }
                keyButton("→", width: 32) { onSendKey("right", shiftActive, cmdActive); resetMods() }
            }

            // QWERTY 第一排
            HStack(spacing: 4.5) {
                ForEach(row1, id: \.self) { ch in
                    letterKey(ch)
                }
            }

            // QWERTY 第二排
            HStack(spacing: 4.5) {
                ForEach(row2, id: \.self) { ch in
                    letterKey(ch)
                }
            }
            .padding(.horizontal, 14)

            // QWERTY 第三排 + Shift + 退格
            HStack(spacing: 4.5) {
                modifierButton("⇧", active: $shiftActive, fixedWidth: 42)
                ForEach(row3, id: \.self) { ch in
                    letterKey(ch)
                }
                keyButton("", icon: "delete.left", width: 42) {
                    onSendKey("delete", false, cmdActive)
                    resetMods()
                }
            }

            // 底部空格与回车行
            HStack(spacing: 6) {
                keyButton("⌘C", width: 46) { onSendKey("c", false, true) }
                keyButton("⌘V", width: 46) { onSendKey("v", false, true) }
                keyButton("空格", width: nil) {
                    if cmdActive {
                        onSendKey("space", false, true)
                        resetMods()
                    } else {
                        onTypeChar(" ")
                    }
                }
                keyButton("回车 ↵", width: 78, accent: true) {
                    onSendKey("enter", shiftActive, cmdActive)
                    resetMods()
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
        .disabled(!canControl)
        .accessibilityIdentifier("transparentKeyboard")
    }

    private func letterKey(_ ch: String) -> some View {
        let display = shiftActive ? ch.uppercased() : ch
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if cmdActive {
                onSendKey(ch, shiftActive, true)
            } else {
                onTypeChar(display)
            }
            resetMods()
        } label: {
            Text(display)
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .glassCard(cornerRadius: 10, interactive: true, clear: true)
        }
        .buttonStyle(.plain)
    }

    private func keyButton(_ title: String, icon: String? = nil, width: CGFloat? = nil, accent: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Group {
                if let icon, title.isEmpty {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                } else if let icon {
                    Label(title, systemImage: icon)
                        .font(.system(size: 11, weight: .semibold))
                } else {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(accent ? Color.accentColor : .primary)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .frame(width: width, height: 34)
            .glassCard(cornerRadius: 10, tint: accent ? .accentColor : nil, interactive: true, clear: true)
        }
        .buttonStyle(.plain)
    }

    private func modifierButton(_ symbol: String, active: Binding<Bool>, fixedWidth: CGFloat? = 34) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            active.wrappedValue.toggle()
        } label: {
            Text(symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active.wrappedValue ? .white : .primary)
                .frame(width: fixedWidth, height: 34)
                .glassCard(
                    cornerRadius: 10,
                    tint: active.wrappedValue ? .accentColor : nil,
                    interactive: true,
                    clear: !active.wrappedValue
                )
        }
        .buttonStyle(.plain)
    }

    private func resetMods() {
        shiftActive = false
        cmdActive = false
    }
}
