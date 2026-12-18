import SwiftUI
import UIKit

/// 基于 UIScrollView 的高性能远程画面画布：
/// - 支持 1x ~ 4x 原生双指缩放与放大后平移
/// - 精确映射点击位置到窗口归一化坐标 (0...1, 0...1)
/// - 触控板模式下在画面上叠加远程鼠标准星
struct RemoteCanvasView: View {
    let image: UIImage?
    let cursor: CGPoint
    let showCursor: Bool
    let isDragging: Bool
    let canControl: Bool
    let interactionMode: InteractionMode
    let resetToken: UUID
    var edgeToEdge: Bool = false
    var showZoomOverlay: Bool = true
    let onTapNormalized: (CGPoint) -> Void

    @State private var currentZoom: CGFloat = 1.0
    @State private var targetZoom: CGFloat? = nil

    private var imageAspect: CGFloat {
        guard let image, image.size.height > 1 else { return 16.0 / 10.0 }
        return image.size.width / image.size.height
    }

    var body: some View {
        ZStack {
            if edgeToEdge {
                Color.black.opacity(0.92)
            } else {
                Color.black.opacity(0.12)
            }

            if let image {
                ZoomableImageRepresentable(
                    image: image,
                    cursor: cursor,
                    showCursor: showCursor,
                    isDragging: isDragging,
                    allowDirectTap: canControl && interactionMode == .directTap,
                    resetToken: resetToken,
                    requestedZoom: $targetZoom,
                    currentZoom: $currentZoom,
                    onTapNormalized: onTapNormalized
                )
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("正在获取窗口画面…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            }

            // 右下角液态玻璃缩放胶囊
            if image != nil && showZoomOverlay {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        zoomOverlay
                    }
                }
                .padding(edgeToEdge ? 14 : 8)
            }
        }
        .modifier(CanvasAspectModifier(edgeToEdge: edgeToEdge, aspect: imageAspect))
        .clipShape(RoundedRectangle(cornerRadius: edgeToEdge ? 0 : 18, style: .continuous))
        .overlay {
            if !edgeToEdge {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.32), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            }
        }
    }

    private var zoomOverlay: some View {
        HStack(spacing: 2) {
            Button {
                targetZoom = max(1.0, currentZoom - 0.5)
            } label: {
                Image(systemName: "minus")
                    .font(.caption.bold())
                    .frame(width: 28, height: 28)
            }
            .disabled(currentZoom <= 1.02)
            .accessibilityLabel("缩小画面")

            Button {
                targetZoom = 1.0
            } label: {
                Text("\(Int(round(currentZoom * 100)))%")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .frame(minWidth: 38, minHeight: 28)
            }
            .accessibilityLabel("重置缩放")

            Button {
                targetZoom = min(4.0, currentZoom + 0.5)
            } label: {
                Image(systemName: "plus")
                    .font(.caption.bold())
                    .frame(width: 28, height: 28)
            }
            .disabled(currentZoom >= 3.98)
            .accessibilityLabel("放大画面")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 6)
        .glassCapsule()
    }
}

private struct CanvasAspectModifier: ViewModifier {
    let edgeToEdge: Bool
    let aspect: CGFloat

    func body(content: Content) -> some View {
        if edgeToEdge {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            content.aspectRatio(aspect, contentMode: .fit)
        }
    }
}

private struct ZoomableImageRepresentable: UIViewRepresentable {
    let image: UIImage
    let cursor: CGPoint
    let showCursor: Bool
    let isDragging: Bool
    let allowDirectTap: Bool
    let resetToken: UUID
    @Binding var requestedZoom: CGFloat?
    @Binding var currentZoom: CGFloat
    let onTapNormalized: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> CanvasScrollView {
        let scroll = CanvasScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1.0
        scroll.maximumZoomScale = 4.0
        scroll.bouncesZoom = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.backgroundColor = .clear
        scroll.contentInsetAdjustmentBehavior = .never

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        scroll.containerView.addGestureRecognizer(tap)
        scroll.containerView.isUserInteractionEnabled = true

        scroll.updateImage(image)
        scroll.updateCursor(normalized: cursor, visible: showCursor, dragging: isDragging)
        return scroll
    }

    func updateUIView(_ scroll: CanvasScrollView, context: Context) {
        context.coordinator.parent = self
        scroll.updateImage(image)
        scroll.updateCursor(normalized: cursor, visible: showCursor, dragging: isDragging)

        if context.coordinator.lastResetToken != resetToken {
            context.coordinator.lastResetToken = resetToken
            scroll.setZoomScale(1.0, animated: false)
            DispatchQueue.main.async {
                currentZoom = 1.0
            }
        }

        if let req = requestedZoom {
            let clamped = min(4.0, max(1.0, req))
            scroll.setZoomScale(clamped, animated: true)
            DispatchQueue.main.async {
                requestedZoom = nil
                currentZoom = clamped
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: ZoomableImageRepresentable
        var lastResetToken: UUID

        init(_ parent: ZoomableImageRepresentable) {
            self.parent = parent
            self.lastResetToken = parent.resetToken
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? CanvasScrollView)?.containerView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            (scrollView as? CanvasScrollView)?.centerContent()
            let scale = scrollView.zoomScale
            DispatchQueue.main.async { [weak self] in
                self?.parent.currentZoom = scale
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard parent.allowDirectTap,
                  let container = gesture.view,
                  container.bounds.width > 1,
                  container.bounds.height > 1 else { return }

            let pt = gesture.location(in: container)
            let nx = min(1, max(0, pt.x / container.bounds.width))
            let ny = min(1, max(0, pt.y / container.bounds.height))
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            (container.superview as? CanvasScrollView)?.flashTapRipple(at: pt)
            parent.onTapNormalized(CGPoint(x: nx, y: ny))
        }
    }
}

private final class CanvasScrollView: UIScrollView {
    let containerView = UIView()
    let imageView = UIImageView()
    private let cursorView = UIView()
    private var imageAspect: CGFloat = 16.0 / 10.0
    private var lastBoundsSize: CGSize = .zero
    private var lastCursor: CGPoint = CGPoint(x: 0.5, y: 0.5)

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleToFill
        containerView.addSubview(imageView)

        cursorView.frame = CGRect(x: 0, y: 0, width: 22, height: 22)
        cursorView.layer.cornerRadius = 11
        cursorView.layer.borderWidth = 2.5
        cursorView.layer.borderColor = UIColor.systemBlue.cgColor
        cursorView.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.18)
        cursorView.isUserInteractionEnabled = false
        containerView.addSubview(cursorView)

        addSubview(containerView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func updateImage(_ image: UIImage) {
        let newAspect = image.size.height > 0 ? image.size.width / image.size.height : 1.5
        imageView.image = image
        if abs(newAspect - imageAspect) > 0.005 {
            imageAspect = newAspect
            layoutFittedContainer()
        }
    }

    func updateCursor(normalized: CGPoint, visible: Bool, dragging: Bool) {
        lastCursor = normalized
        cursorView.isHidden = !visible
        let color: UIColor = dragging ? .systemRed : .systemBlue
        cursorView.layer.borderColor = color.cgColor
        cursorView.backgroundColor = color.withAlphaComponent(dragging ? 0.35 : 0.18)
        positionCursor()
    }

    func flashTapRipple(at point: CGPoint) {
        let ripple = UIView(frame: CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24))
        ripple.layer.cornerRadius = 12
        ripple.layer.borderWidth = 2
        ripple.layer.borderColor = UIColor.tintColor.cgColor
        ripple.backgroundColor = UIColor.tintColor.withAlphaComponent(0.22)
        ripple.isUserInteractionEnabled = false
        containerView.addSubview(ripple)
        UIView.animate(withDuration: 0.35, animations: {
            ripple.transform = CGAffineTransform(scaleX: 1.9, y: 1.9)
            ripple.alpha = 0
        }, completion: { _ in
            ripple.removeFromSuperview()
        })
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastBoundsSize && bounds.width > 1 && bounds.height > 1 {
            lastBoundsSize = bounds.size
            layoutFittedContainer()
        } else {
            centerContent()
        }
    }

    private func layoutFittedContainer() {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let savedZoom = zoomScale
        zoomScale = 1.0

        let viewAspect = bounds.width / bounds.height
        let fittedSize: CGSize
        if imageAspect > viewAspect {
            let w = bounds.width
            fittedSize = CGSize(width: w, height: w / imageAspect)
        } else {
            let h = bounds.height
            fittedSize = CGSize(width: h * imageAspect, height: h)
        }

        containerView.frame = CGRect(origin: .zero, size: fittedSize)
        imageView.frame = containerView.bounds
        contentSize = fittedSize
        zoomScale = savedZoom
        centerContent()
        positionCursor()
    }

    func centerContent() {
        let offsetX = max((bounds.width - contentSize.width) * 0.5, 0)
        let offsetY = max((bounds.height - contentSize.height) * 0.5, 0)
        containerView.center = CGPoint(
            x: contentSize.width * 0.5 + offsetX,
            y: contentSize.height * 0.5 + offsetY
        )
    }

    private func positionCursor() {
        guard containerView.bounds.width > 1, containerView.bounds.height > 1 else { return }
        cursorView.center = CGPoint(
            x: lastCursor.x * containerView.bounds.width,
            y: lastCursor.y * containerView.bounds.height
        )
    }
}
