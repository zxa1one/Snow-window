import SwiftUI
import UIKit

/// 极简液态玻璃多点触控板（无多余物理按键堆砌，完全依靠自然手势）：
/// - 单指滑动：移动远程鼠标指针
/// - 单指轻点：左键单击；双击：左键双击
/// - 双指轻点：右键单击；双指滑动：平滑滚动
struct TrackpadView: View {
    let isDragging: Bool
    let canControl: Bool
    var minHeight: CGFloat = 150
    let onMove: (CGFloat, CGFloat) -> Void
    let onClick: (String, Int) -> Void
    let onScroll: (Double, Double) -> Void

    var body: some View {
        ZStack {
            TrackpadSurfaceRepresentable(
                enabled: canControl,
                onMove: onMove,
                onSingleTap: { onClick("left", 1) },
                onDoubleTap: { onClick("left", 2) },
                onTwoFingerTap: { onClick("right", 1) },
                onTwoFingerScroll: onScroll
            )

            VStack(spacing: 5) {
                Image(systemName: isDragging ? "hand.draw.fill" : "hand.point.up.left")
                    .font(.body.weight(.medium))
                    .foregroundStyle(isDragging ? .red : .secondary.opacity(0.6))
                Text(isDragging ? "拖拽按住中 · 点上方释放" : "轻点左键 · 双指右键与滚动")
                    .font(.caption2)
                    .foregroundStyle(isDragging ? .red : .secondary.opacity(0.8))
            }
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity)
        .glassCard(cornerRadius: 20, tint: isDragging ? .red : nil, interactive: false, clear: true)
        .accessibilityIdentifier("trackpadSurface")
    }
}

private struct TrackpadSurfaceRepresentable: UIViewRepresentable {
    let enabled: Bool
    let onMove: (CGFloat, CGFloat) -> Void
    let onSingleTap: () -> Void
    let onDoubleTap: () -> Void
    let onTwoFingerTap: () -> Void
    let onTwoFingerScroll: (Double, Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let singlePan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSinglePan(_:)))
        singlePan.minimumNumberOfTouches = 1
        singlePan.maximumNumberOfTouches = 1

        let twoPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerPan(_:)))
        twoPan.minimumNumberOfTouches = 2
        twoPan.maximumNumberOfTouches = 2

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.numberOfTouchesRequired = 1

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.numberOfTouchesRequired = 1
        singleTap.require(toFail: doubleTap)

        let twoFingerTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerTap(_:)))
        twoFingerTap.numberOfTapsRequired = 1
        twoFingerTap.numberOfTouchesRequired = 2

        view.addGestureRecognizer(singlePan)
        view.addGestureRecognizer(twoPan)
        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(twoFingerTap)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
        uiView.isUserInteractionEnabled = enabled
    }

    final class Coordinator: NSObject {
        var parent: TrackpadSurfaceRepresentable
        private var lastPanPoint: CGPoint = .zero
        private var scrollAccumX: CGFloat = 0
        private var scrollAccumY: CGFloat = 0
        private var lastScrollSent: CFAbsoluteTime = 0

        init(_ parent: TrackpadSurfaceRepresentable) {
            self.parent = parent
        }

        @objc func handleSinglePan(_ g: UIPanGestureRecognizer) {
            guard let view = g.view, view.bounds.width > 1, view.bounds.height > 1 else { return }
            let loc = g.location(in: view)
            switch g.state {
            case .began:
                lastPanPoint = loc
            case .changed:
                let dx = loc.x - lastPanPoint.x
                let dy = loc.y - lastPanPoint.y
                lastPanPoint = loc
                let speed = hypot(dx, dy)
                let gain: CGFloat = speed > 16 ? 1.55 : 1.15
                let normX = (dx * gain) / max(view.bounds.width, 240)
                let normY = (dy * gain) / max(view.bounds.height * 1.4, 200)
                parent.onMove(normX, normY)
            default:
                break
            }
        }

        @objc func handleTwoFingerPan(_ g: UIPanGestureRecognizer) {
            guard let view = g.view else { return }
            let translation = g.translation(in: view)
            g.setTranslation(.zero, in: view)
            scrollAccumX += translation.x
            scrollAccumY += translation.y

            let now = CFAbsoluteTimeGetCurrent()
            if g.state == .ended || now - lastScrollSent >= 0.14 {
                if abs(scrollAccumX) > 4 || abs(scrollAccumY) > 4 {
                    let dx = Double(scrollAccumX * 2.4)
                    let dy = Double(scrollAccumY * 2.4)
                    scrollAccumX = 0
                    scrollAccumY = 0
                    lastScrollSent = now
                    parent.onTwoFingerScroll(dx, dy)
                }
            }
        }

        @objc func handleSingleTap(_ g: UITapGestureRecognizer) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            parent.onSingleTap()
        }

        @objc func handleDoubleTap(_ g: UITapGestureRecognizer) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            parent.onDoubleTap()
        }

        @objc func handleTwoFingerTap(_ g: UITapGestureRecognizer) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            parent.onTwoFingerTap()
        }
    }
}
