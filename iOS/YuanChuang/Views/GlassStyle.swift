import SwiftUI
import UIKit

// MARK: - 飘逸字体辅助（Snell Roundhand + 优雅斜体衬线）

enum SnowTypography {
    static func script(size: CGFloat, bold: Bool = false) -> Font {
        let name = bold ? "SnellRoundhand-Bold" : "SnellRoundhand"
        if UIFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: bold ? .bold : .regular, design: .serif).italic()
    }

    static func editorialItalic(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if UIFont(name: "Georgia-Italic", size: size) != nil {
            return .custom("Georgia-Italic", size: size)
        }
        return .system(size: size, weight: weight, design: .serif).italic()
    }

    static func editorialSerif(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

// MARK: - 像素八芒羽毛雪花精灵工厂（D8 八重对称高精度像素艺术，预渲染保证 60fps 流畅）

private enum PixelSnowSpriteFactory {
    /// 35x35 纤细镂空八芒像素雪花（中心极细通透，八个角严格等长 R=17，突出 8 个锋利羽毛末端）
    /// 仅定义第一象限八分之一 (0 <= y <= x <= 17)，由 D8 八重对称展开。
    /// 色阶：3 = 纯白主脊与尖端，2 = 纤细冰晶羽枝，1 = 边缘微光像素
    private static let largeOctant: [(Int, Int, Int)] = [
        // 1. 中心微核 + 极细 1px 主轴脊线 (y == 0, x = 0...17)
        (0,0,3),(1,0,3),(2,0,3),(3,0,3),(4,0,3),(5,0,3),(6,0,3),(7,0,3),(8,0,3),
        (9,0,3),(10,0,3),(11,0,3),(12,0,3),(13,0,3),(14,0,3),(15,0,3),(16,0,3),(17,0,3),
        // 主轴外段三组镂空 V 型羽枝（刻意留白不粘连，越到末端越收尖突出尖角）
        // 第一组羽枝（起点 x=7，向外斜展）
        (8,1,2),(9,2,2),(10,3,2),(11,4,1),
        // 第二组羽枝（起点 x=10，向外斜展）
        (11,1,2),(12,2,2),(13,3,1),
        // 第三组末端细羽（起点 x=13，收尖突出角尖）
        (14,1,2),(15,2,1),
        (16,1,1),

        // 2. 极细 1px 45° 对角主脊线 (x == y, 1...12，实际长度 12*1.414 ≈ 17，与主轴严格等长！)
        (1,1,3),(2,2,3),(3,3,3),(4,4,3),(5,5,3),(6,6,3),(7,7,3),(8,8,3),(9,9,3),(10,10,3),(11,11,3),(12,12,3),
        // 对角线外段镂空斜羽（起点 6, 8, 10，突出对角锋利尖端）
        // 第一组对角羽枝（起点 (6,6)，向水平侧斜出）
        (7,6,2),(8,6,2),(9,5,2),(10,5,1),
        // 第二组对角羽枝（起点 (8,8)）
        (9,8,2),(10,8,2),(11,7,1),
        // 第三组末端细羽（起点 (10,10)）
        (11,10,2),(12,10,1),

        // 3. 八芒夹角深处的极小悬浮冰晶点（完全镂空不连成方块）
        (5,2,1),(6,2,2),(5,3,1)
    ]

    /// 21x21 中号纤细八芒像素雪花（中心镂空，8 个角等长 R=10）
    private static let mediumOctant: [(Int, Int, Int)] = [
        // 主轴 (0...10)
        (0,0,3),(1,0,3),(2,0,3),(3,0,3),(4,0,3),(5,0,3),(6,0,3),(7,0,3),(8,0,3),(9,0,3),(10,0,3),
        // 主轴末端两组纤细羽刺
        (6,1,2),(7,2,1),
        (8,1,2),(9,1,1),
        // 45° 对角线 (1...7，7*1.414 ≈ 9.9，与主轴等长)
        (1,1,3),(2,2,3),(3,3,3),(4,4,3),(5,5,3),(6,6,3),(7,7,3),
        // 对角末端羽刺
        (5,4,2),(6,4,1),
        (7,6,2)
    ]

    /// 9x9 小号纤细八芒星 (R=4)
    private static let smallOctant: [(Int, Int, Int)] = [
        (0,0,3),(1,0,3),(2,0,2),(3,0,2),(4,0,3),
        (1,1,2),(2,2,2),(3,3,3)
    ]

    static func makeSprite(gridSize: Int, octant: [(Int, Int, Int)], isDark: Bool) -> CGImage? {
        let half = gridSize / 2
        var grid = Array(repeating: Array(repeating: 0, count: gridSize), count: gridSize)

        for (x, y, level) in octant {
            let pts = [
                ( x,  y), (-x,  y), ( x, -y), (-x, -y),
                ( y,  x), (-y,  x), ( y, -x), (-y, -x)
            ]
            for (px, py) in pts {
                let gx = half + px
                let gy = half + py
                if gx >= 0 && gx < gridSize && gy >= 0 && gy < gridSize {
                    grid[gy][gx] = max(grid[gy][gx], level)
                }
            }
        }

        // 每个逻辑像素 2x2 实体像素，锐利无抗锯齿
        let cell = 2
        let pxSize = gridSize * cell
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        // 纯净雪白 / 银霜色阶
        let c3: UIColor = isDark
            ? UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1.00)
            : UIColor(red: 0.62, green: 0.66, blue: 0.72, alpha: 0.94)
        let c2: UIColor = isDark
            ? UIColor(red: 0.94, green: 0.96, blue: 0.99, alpha: 0.86)
            : UIColor(red: 0.76, green: 0.80, blue: 0.85, alpha: 0.86)
        let c1: UIColor = isDark
            ? UIColor(red: 0.86, green: 0.90, blue: 0.95, alpha: 0.56)
            : UIColor(red: 0.86, green: 0.89, blue: 0.93, alpha: 0.72)

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: pxSize, height: pxSize), format: format)
        let img = renderer.image { ctx in
            ctx.cgContext.setShouldAntialias(false)
            ctx.cgContext.interpolationQuality = .none
            for row in 0..<gridSize {
                for col in 0..<gridSize {
                    let v = grid[row][col]
                    guard v > 0 else { continue }
                    let color = v == 3 ? c3 : (v == 2 ? c2 : c1)
                    color.setFill()
                    ctx.fill(CGRect(x: col * cell, y: row * cell, width: cell, height: cell))
                }
            }
        }
        return img.cgImage
    }

    static let largeLight = makeSprite(gridSize: 35, octant: largeOctant, isDark: false)
    static let largeDark  = makeSprite(gridSize: 35, octant: largeOctant, isDark: true)
    static let mediumLight = makeSprite(gridSize: 21, octant: mediumOctant, isDark: false)
    static let mediumDark  = makeSprite(gridSize: 21, octant: mediumOctant, isDark: true)
    static let smallLight = makeSprite(gridSize: 9, octant: smallOctant, isDark: false)
    static let smallDark  = makeSprite(gridSize: 9, octant: smallOctant, isDark: true)
}

/// 可复用的大号像素八芒雪花视图（供入场动画等展示）
struct PixelSnowflakeGlyph: View {
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat = 54

    var body: some View {
        if let cg = (colorScheme == .dark ? PixelSnowSpriteFactory.largeDark : PixelSnowSpriteFactory.largeLight) {
            Image(decorative: cg, scale: 1.0)
                .interpolation(.none)
                .resizable()
                .frame(width: size, height: size)
        }
    }
}

// MARK: - 像素飘雪动态背景（八芒羽毛像素雪花 + 极细格纹画布）

struct PixelSnowBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    var snowDensity: Int = 36
    var showGrid: Bool = true

    private enum FlakeKind {
        case large     // 25x25 八芒羽毛大雪花
        case medium    // 15x15 八芒中雪花
        case small     // 7x7 小冰晶星
    }

    private struct Flake {
        let xSeed: Double
        let ySeed: Double
        let speed: Double
        let drawSize: CGFloat
        let swayAmp: Double
        let swayFreq: Double
        let phase: Double
        let spinSpeed: Double
        let kind: FlakeKind
        let opacity: Double
    }

    private let flakes: [Flake]

    init(snowDensity: Int = 36, showGrid: Bool = true) {
        self.snowDensity = snowDensity
        self.showGrid = showGrid
        var items: [Flake] = []
        var s: UInt64 = 0x5EED_2026
        func nextUnit() -> Double {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return Double((s >> 33) & 0xFFFF) / Double(0xFFFF)
        }
        for i in 0..<snowDensity {
            let depth = nextUnit()
            let kind: FlakeKind
            let drawSize: CGFloat
            if i % 4 == 0 {
                kind = .large
                drawSize = 46 + CGFloat(depth) * 20 // 46~66pt 纤细修长八芒大雪花
            } else if i % 2 == 0 {
                kind = .medium
                drawSize = 24 + CGFloat(depth) * 12 // 24~36pt 中号八芒雪花
            } else {
                kind = .small
                drawSize = 11 + CGFloat(depth) * 6  // 11~17pt 远景小星芒
            }
            let dir = (i % 2 == 0) ? 1.0 : -1.0
            items.append(Flake(
                xSeed: nextUnit(),
                ySeed: nextUnit(),
                speed: 11 + depth * 19,
                drawSize: drawSize,
                swayAmp: 10 + nextUnit() * 18,
                swayFreq: 0.30 + nextUnit() * 0.65,
                phase: nextUnit() * .pi * 2,
                spinSpeed: dir * (0.12 + nextUnit() * 0.25),
                kind: kind,
                opacity: 0.36 + depth * 0.56
            ))
        }
        self.flakes = items
    }

    var body: some View {
        ZStack {
            // 1. 清透雪境底色（浅色类似高级网格纸暖雪白，深色为静谧冬夜靛蓝黑）
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.045, green: 0.058, blue: 0.105),
                        Color(red: 0.062, green: 0.082, blue: 0.145),
                        Color(red: 0.035, green: 0.045, blue: 0.082)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                // 柔和极光/雪夜微光，增强 Liquid Glass 光学折射
                Circle()
                    .fill(Color(red: 0.28, green: 0.58, blue: 0.98).opacity(0.22))
                    .frame(width: 340, height: 340)
                    .blur(radius: 95)
                    .offset(x: -110, y: -220)

                Circle()
                    .fill(Color(red: 0.48, green: 0.42, blue: 0.96).opacity(0.16))
                    .frame(width: 300, height: 300)
                    .blur(radius: 95)
                    .offset(x: 130, y: 210)
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.945, green: 0.950, blue: 0.960),
                        Color(red: 0.932, green: 0.938, blue: 0.950),
                        Color(red: 0.920, green: 0.928, blue: 0.942)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: 360, height: 360)
                    .blur(radius: 90)
                    .offset(x: 110, y: -200)

                Circle()
                    .fill(Color(red: 0.86, green: 0.88, blue: 0.92).opacity(0.45))
                    .frame(width: 320, height: 320)
                    .blur(radius: 85)
                    .offset(x: -110, y: 220)
            }

            // 2. 极细极简格纹 + 60fps 像素飘雪 Canvas
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    // 极细网格底纹（像素感 & 像参考图的设计画布质感）
                    if showGrid {
                        let step: CGFloat = 18
                        var gridPath = Path()
                        var x: CGFloat = 0
                        while x <= size.width {
                            gridPath.move(to: CGPoint(x: x, y: 0))
                            gridPath.addLine(to: CGPoint(x: x, y: size.height))
                            x += step
                        }
                        var y: CGFloat = 0
                        while y <= size.height {
                            gridPath.move(to: CGPoint(x: 0, y: y))
                            gridPath.addLine(to: CGPoint(x: size.width, y: y))
                            y += step
                        }
                        let gridColor = colorScheme == .dark
                            ? Color.white.opacity(0.035)
                            : Color(red: 0.45, green: 0.55, blue: 0.68).opacity(0.08)
                        context.stroke(gridPath, with: .color(gridColor), lineWidth: 0.5)
                    }

                    // 绘制预渲染的锐利像素八芒羽毛雪花（最近邻无模糊 + 缓慢自转飘落）
                    let isDark = (colorScheme == .dark)
                    let largeImg = (isDark ? PixelSnowSpriteFactory.largeDark : PixelSnowSpriteFactory.largeLight)
                        .map { context.resolve(Image(decorative: $0, scale: 1.0).interpolation(.none)) }
                    let mediumImg = (isDark ? PixelSnowSpriteFactory.mediumDark : PixelSnowSpriteFactory.mediumLight)
                        .map { context.resolve(Image(decorative: $0, scale: 1.0).interpolation(.none)) }
                    let smallImg = (isDark ? PixelSnowSpriteFactory.smallDark : PixelSnowSpriteFactory.smallLight)
                        .map { context.resolve(Image(decorative: $0, scale: 1.0).interpolation(.none)) }

                    let h = max(size.height + 90, 120)
                    for flake in flakes {
                        let rawY = (flake.ySeed * h + t * flake.speed).truncatingRemainder(dividingBy: h) - 45
                        let sway = sin(t * flake.swayFreq + flake.phase) * flake.swayAmp
                        let rawX = flake.xSeed * size.width + sway
                        let px = floor(rawX / 2.0) * 2.0
                        let py = floor(rawY / 2.0) * 2.0
                        let sz = flake.drawSize
                        let resolved: GraphicsContext.ResolvedImage? = switch flake.kind {
                        case .large: largeImg
                        case .medium: mediumImg
                        case .small: smallImg
                        }
                        guard let resolved else { continue }

                        // 离散阶梯旋转（每 7.5° 一步），保留复古像素动画的灵动韵味
                        let rawAngle = t * flake.spinSpeed + flake.phase
                        let steppedAngle = floor(rawAngle / (.pi / 24.0)) * (.pi / 24.0)

                        context.drawLayer { layer in
                            layer.opacity = isDark ? flake.opacity : flake.opacity * 0.82
                            layer.translateBy(x: px, y: py)
                            layer.rotate(by: .radians(steppedAngle))
                            layer.draw(resolved, in: CGRect(x: -sz * 0.5, y: -sz * 0.5, width: sz, height: sz))
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

/// 兼容旧引用别名
typealias AmbientGlassBackground = PixelSnowBackground

// MARK: - 苹果原生 Liquid Glass（iOS 26+ .glassEffect，低版本优雅降级）

struct LiquidGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat
    var tint: Color?
    var interactive: Bool
    var clear: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if clear {
            // 真正通透的无色水晶玻璃：不把背后像素雪花糊成一片白，保留细腻的液态高光折射边框
            content
                .background {
                    ZStack {
                        shape.fill(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.09), Color.white.opacity(0.03)]
                                    : [Color.white.opacity(0.32), Color.white.opacity(0.10)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        if let tint {
                            shape.fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.12))
                        }
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.36), Color.white.opacity(0.08), Color.white.opacity(0.18)]
                                : [Color.white.opacity(0.92), Color(red: 0.72, green: 0.76, blue: 0.82).opacity(0.45), Color.white.opacity(0.65)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
                }
        } else if #available(iOS 26.0, *) {
            let base = tint.map { Glass.regular.tint($0.opacity(0.28)) } ?? Glass.regular
            let finalGlass = interactive ? base.interactive() : base
            content
                .glassEffect(finalGlass, in: shape)
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint {
                            shape.fill(tint.opacity(colorScheme == .dark ? 0.18 : 0.12))
                        }
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.34 : 0.80),
                                Color.white.opacity(colorScheme == .dark ? 0.08 : 0.24)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                }
        }
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var tint: Color?
    var active: Bool
    var interactive: Bool
    var clear: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            let style: Glass = clear ? .clear : .regular
            let resolvedTint: Color? = active ? (tint ?? Color.accentColor) : tint
            let base: Glass = if let resolvedTint {
                style.tint(resolvedTint.opacity(active ? 0.72 : (clear ? 0.14 : 0.22)))
            } else {
                style
            }
            let finalGlass = interactive ? base.interactive() : base
            content
                .glassEffect(finalGlass, in: .capsule)
        } else {
            content
                .background {
                    ZStack {
                        if active {
                            Capsule().fill((tint ?? Color.accentColor).gradient)
                        } else if clear {
                            Capsule().fill(Color.white.opacity(colorScheme == .dark ? 0.05 : 0.16))
                        } else {
                            Capsule().fill(.ultraThinMaterial)
                        }
                    }
                }
                .overlay {
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(active ? 0.45 : (colorScheme == .dark ? 0.28 : 0.78)),
                                Color.white.opacity(active ? 0.12 : (colorScheme == .dark ? 0.06 : 0.20))
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
                }
        }
    }
}

struct LiquidGlassCircleModifier: ViewModifier {
    var tint: Color?
    var interactive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            let base = tint.map { Glass.regular.tint($0.opacity(0.25)) } ?? Glass.regular
            content.glassEffect(interactive ? base.interactive() : base, in: .circle)
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.8))
        }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false, clear: Bool = false) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive, clear: clear))
    }

    func glassCapsule(tint: Color? = nil, active: Bool = false, interactive: Bool = true, clear: Bool = false) -> some View {
        modifier(LiquidGlassCapsuleModifier(tint: tint, active: active, interactive: interactive, clear: clear))
    }

    func glassCircle(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(LiquidGlassCircleModifier(tint: tint, interactive: interactive))
    }
}

// MARK: - 主动横竖屏切换

enum OrientationController {
    @MainActor
    static func setLandscape(_ landscape: Bool) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first else { return }
        let mask: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait
        let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        scene.requestGeometryUpdate(prefs) { _ in }
    }
}
