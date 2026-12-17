import SwiftUI
import UIKit

/// Сенсорная панель: экран телефона работает мышью для страницы на очках.
/// Один палец — курсор, касание — клик, два пальца — прокрутка.
struct TrackpadView: UIViewRepresentable {

    var onMove: (CGPoint) -> Void
    var onTap: () -> Void
    var onDoubleTap: () -> Void
    var onScroll: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let surface = UIView()
        surface.backgroundColor = .clear
        surface.isMultipleTouchEnabled = true
        surface.isUserInteractionEnabled = true

        let move = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleMove(_:))
        )
        move.maximumNumberOfTouches = 1
        surface.addGestureRecognizer(move)

        let scroll = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleScroll(_:))
        )
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        surface.addGestureRecognizer(scroll)

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        surface.addGestureRecognizer(doubleTap)

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.require(toFail: doubleTap)
        surface.addGestureRecognizer(tap)

        return surface
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject {

        var parent: TrackpadView
        private var lastMove: CGPoint = .zero
        private var lastScroll: CGPoint = .zero
        private let haptic = UIImpactFeedbackGenerator(style: .light)

        init(_ parent: TrackpadView) {
            self.parent = parent
            super.init()
            haptic.prepare()
        }

        @objc func handleMove(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let translation = gesture.translation(in: view)

            switch gesture.state {
            case .began:
                lastMove = translation
            case .changed:
                let delta = CGPoint(
                    x: translation.x - lastMove.x,
                    y: translation.y - lastMove.y
                )
                lastMove = translation
                parent.onMove(delta)
            default:
                lastMove = .zero
            }
        }

        @objc func handleScroll(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let translation = gesture.translation(in: view)

            switch gesture.state {
            case .began:
                lastScroll = translation
            case .changed:
                let delta = CGPoint(
                    x: translation.x - lastScroll.x,
                    y: translation.y - lastScroll.y
                )
                lastScroll = translation
                parent.onScroll(delta)
            default:
                lastScroll = .zero
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            haptic.impactOccurred()
            parent.onTap()
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            haptic.impactOccurred()
            parent.onDoubleTap()
        }
    }
}

/// Оформление панели: точечная сетка, чтобы было видно, где можно водить пальцем.
struct TrackpadSurface: View {

    @EnvironmentObject private var settings: Settings
    @State private var active = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .fill(Theme.surface)

            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .stroke(active ? Theme.accent.opacity(0.5) : Theme.hairline, lineWidth: 1)

            VStack(spacing: 7) {
                Image(systemName: "hand.point.up.left")
                    .font(.system(size: 20, weight: .ultraLight))
                Text("Палец — курсор · касание — клик · два пальца — прокрутка")
                    .font(.system(size: 10))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(Theme.textTertiary)
            .opacity(active ? 0 : 1)
            .padding(.horizontal, 24)

            TrackpadView(
                onMove: { delta in
                    active = true
                    StageHost.shared.pointerMove(
                        dx: delta.x * CGFloat(settings.pointerSpeed),
                        dy: delta.y * CGFloat(settings.pointerSpeed)
                    )
                },
                onTap: {
                    StageHost.shared.pointerTap()
                },
                onDoubleTap: {
                    StageHost.shared.pointerTap()
                    StageHost.shared.pointerTap()
                },
                onScroll: { delta in
                    active = true
                    let sign: CGFloat = settings.naturalScroll ? -1 : 1
                    StageHost.shared.pointerScroll(
                        dx: delta.x * sign * 2,
                        dy: delta.y * sign * 2
                    )
                }
            )
        }
        .animation(.easeOut(duration: 0.3), value: active)
    }
}
