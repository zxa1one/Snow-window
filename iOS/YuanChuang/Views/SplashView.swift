import SwiftUI

/// Snow Window 丝滑入场动画：
/// 像素飘雪缓缓洒下，液态玻璃雪花窗徽标与飘逸手写体标题依次柔焦浮现，约 1.5 秒后无缝切入主界面。
struct SplashView: View {
    let onFinish: () -> Void

    @State private var badgeScale: CGFloat = 0.72
    @State private var badgeOpacity: Double = 0
    @State private var titleOpacity: Double = 0
    @State private var titleOffset: CGFloat = 14
    @State private var subtitleOpacity: Double = 0
    @State private var subtitleOffset: CGFloat = 10
    @State private var snowSpin: Double = -18
    @State private var dismissing: Bool = false

    var body: some View {
        ZStack {
            PixelSnowBackground(snowDensity: 32, showGrid: true)

            VStack(spacing: 18) {
                // 液态玻璃像素八芒雪花徽标
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color.clear)
                        .frame(width: 92, height: 92)
                        .glassCard(cornerRadius: 28, tint: Color(red: 0.45, green: 0.72, blue: 1.0))

                    PixelSnowflakeGlyph(size: 56)
                        .rotationEffect(.degrees(snowSpin))
                }
                .scaleEffect(badgeScale)
                .opacity(badgeOpacity)

                VStack(spacing: 6) {
                    Text("Snow Window")
                        .font(SnowTypography.script(size: 42, bold: true))
                        .foregroundStyle(.primary)
                        .opacity(titleOpacity)
                        .offset(y: titleOffset)

                    Text("Create ideas, anytime.")
                        .font(SnowTypography.editorialItalic(size: 18))
                        .foregroundStyle(.secondary)
                        .opacity(subtitleOpacity)
                        .offset(y: subtitleOffset)
                }
            }
            .scaleEffect(dismissing ? 1.06 : 1.0)
            .opacity(dismissing ? 0 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            finishNow()
        }
        .task {
            withAnimation(.spring(response: 0.65, dampingFraction: 0.78)) {
                badgeScale = 1.0
                badgeOpacity = 1.0
                snowSpin = 0
            }
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.easeOut(duration: 0.55)) {
                titleOpacity = 1.0
                titleOffset = 0
            }
            try? await Task.sleep(for: .milliseconds(180))
            withAnimation(.easeOut(duration: 0.5)) {
                subtitleOpacity = 1.0
                subtitleOffset = 0
            }
            try? await Task.sleep(for: .milliseconds(1050))
            finishNow()
        }
    }

    private func finishNow() {
        guard !dismissing else { return }
        withAnimation(.easeInOut(duration: 0.38)) {
            dismissing = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(360))
            onFinish()
        }
    }
}
