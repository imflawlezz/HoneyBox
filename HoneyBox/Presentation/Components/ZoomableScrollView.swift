import SwiftUI
import UIKit

/// Only free zoom takes over one-finger pans from the pager.
enum ViewerZoomMode {
    case fit, fill, free

    var toggled: Self { self == .fit ? .fill : .fit }
}

struct ZoomableScrollView<Content: View>: UIViewControllerRepresentable {
    let aspect: CGFloat?
    let active: Bool
    let mode: ViewerZoomMode
    let edgeTapsEnabled: Bool
    var onTap: (NextEdge?) -> Void
    var onDismiss: () -> Void
    var onZoom: (ViewerZoomMode) -> Void
    @ViewBuilder var content: () -> Content

    func makeUIViewController(context: Context) -> Controller {
        Controller(page: self)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.update(self)
    }

    final class Controller: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        private let scroll = MediaScrollView()
        private let edgeTap = UITapGestureRecognizer()
        private let host: UIHostingController<Content>
        private var page: ZoomableScrollView
        private var viewport: CGSize = .zero
        private var fittedAspect: CGFloat = 0
        private var fillScale: CGFloat = 1
        private var pinching = false
        private var layingOut = false

        init(page: ZoomableScrollView) {
            self.page = page
            host = UIHostingController(rootView: page.content())
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func loadView() {
            view = scroll
            scroll.delegate = self
            scroll.backgroundColor = .black
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.showsHorizontalScrollIndicator = false
            scroll.showsVerticalScrollIndicator = false
            scroll.scrollsToTop = false
            scroll.maximumZoomScale = 6
            scroll.bouncesZoom = true
            scroll.allowsPanning = page.mode == .free
            scroll.pinchGestureRecognizer?.addTarget(self, action: #selector(pinch(_:)))
            scroll.decelerationRate = .fast
            addChild(host)
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            scroll.addSubview(host.view)
            host.didMove(toParent: self)

            // Edge taps can advance immediately. Only center taps wait for a possible zoom.
            edgeTap.addTarget(self, action: #selector(singleTap(_:)))
            edgeTap.delegate = self
            scroll.addGestureRecognizer(edgeTap)
            let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
            double.numberOfTapsRequired = 2
            double.delegate = self
            let single = UITapGestureRecognizer(target: self, action: #selector(singleTap(_:)))
            single.delegate = self
            single.require(toFail: double)
            scroll.addGestureRecognizer(double)
            scroll.addGestureRecognizer(single)
            let dismiss = UIPanGestureRecognizer(target: self, action: #selector(swipeDown(_:)))
            dismiss.maximumNumberOfTouches = 1
            dismiss.delegate = self
            scroll.addGestureRecognizer(dismiss)
        }

        func update(_ newPage: ZoomableScrollView) {
            let previous = page
            page = newPage
            host.rootView = newPage.content()
            if previous.aspect != newPage.aspect { scroll.setNeedsLayout() }
            scroll.allowsPanning = newPage.mode == .free
            if previous.mode != newPage.mode, !pinching, viewport != .zero {
                applyFraming(animated: newPage.active && previous.active)
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let size = scroll.bounds.size
            guard size.width > 0, size.height > 0, !layingOut else { return }
            let aspect = page.aspect ?? size.width / size.height
            guard aspect.isFinite, aspect > 0, viewport != size || fittedAspect != aspect else { return }

            // Preserve a filled frame or a manually chosen focus point through rotation.
            let oldSize = host.view.bounds.size
            let center = visibleCenter
            let oldZoom = scroll.zoomScale
            layingOut = true
            viewport = size
            fittedAspect = aspect
            let width = min(size.width, size.height * aspect)
            let fitted = CGSize(width: width, height: width / aspect)
            fillScale = max(size.width / fitted.width, size.height / fitted.height)
            scroll.setZoomScale(1, animated: false)
            scroll.maximumZoomScale = max(6, fillScale)
            host.view.frame = CGRect(origin: .zero, size: fitted)
            scroll.contentSize = fitted
            scroll.contentOffset = .zero
            centerContent()
            if page.mode == .free, oldZoom > 1.001, oldSize.width > 0, oldSize.height > 0 {
                let focus = CGPoint(x: fitted.width * center.x / oldSize.width,
                                    y: fitted.height * center.y / oldSize.height)
                zoom(to: oldZoom, at: focus, animated: false)
            } else {
                applyFraming(animated: false)
            }
            layingOut = false
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { host.view }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            centerContent()
        }

        @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
            if gesture.state == .began { pinching = true }
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            // Animated changes also call this delegate. Only classify gestures made by the user.
            guard pinching, !layingOut else { return }
            pinching = false
            guard page.active else { return }
            let target: ViewerZoomMode
            if scale <= 1.001 || (scale < 1.035 && scale - 1 < abs(scale - fillScale)) {
                target = .fit
            } else if abs(scale / fillScale - 1) < 0.055 {
                target = .fill
            } else {
                target = .free
            }
            if target == page.mode {
                applyFraming(animated: true)
            } else {
                page.onZoom(target)
            }
        }

        private func centerContent() {
            let size = scroll.contentSize
            host.view.center = CGPoint(x: max(size.width, viewport.width) / 2,
                                       y: max(size.height, viewport.height) / 2)
        }

        private var visibleCenter: CGPoint {
            scroll.convert(CGPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: host.view)
        }

        private func edge(at point: CGPoint) -> NextEdge? {
            guard page.edgeTapsEnabled else { return nil }
            // Measure physical screen edges independently of the current pinch and pan.
            let x = point.x - scroll.bounds.minX
            let width = scroll.bounds.width
            let edge = min(144, width * 0.22)
            return x < edge ? .left : (x > width - edge ? .right : nil)
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: scroll)
            return page.active && page.mode != .free && !pinching && velocity.y > abs(velocity.x) * 1.2
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if recognizer is UIPanGestureRecognizer { return true }
            let atEdge = edge(at: touch.location(in: scroll)) != nil
            return (recognizer === edgeTap) == atEdge
        }

        @objc private func singleTap(_ tap: UITapGestureRecognizer) {
            guard page.active else { return }
            page.onTap(tap === edgeTap ? edge(at: tap.location(in: scroll)) : nil)
        }

        @objc private func swipeDown(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .ended, page.active, page.mode != .free, !pinching else { return }
            let drag = pan.translation(in: scroll)
            guard drag.y > abs(drag.x) else { return }
            if drag.y > min(88, viewport.height * 0.16) || (drag.y > 24 && pan.velocity(in: scroll).y > 650) {
                page.onDismiss()
            }
        }

        @objc private func doubleTap() {
            if page.active { page.onZoom(page.mode.toggled) }
        }

        private func applyFraming(animated: Bool) {
            let animate = animated && !UIAccessibility.isReduceMotionEnabled
            switch page.mode {
            case .fit:
                scroll.setZoomScale(1, animated: animate)
            case .fill:
                let bounds = host.view.bounds
                zoom(to: fillScale, at: CGPoint(x: bounds.midX, y: bounds.midY), animated: animate)
            case .free:
                break
            }
        }

        private func zoom(to scale: CGFloat, at point: CGPoint, animated: Bool) {
            let target = min(scroll.maximumZoomScale, max(1, scale))
            let size = CGSize(width: viewport.width / target, height: viewport.height / target)
            let bounds = host.view.bounds
            let origin = CGPoint(
                x: max(0, min(point.x - size.width / 2, bounds.width - size.width)),
                y: max(0, min(point.y - size.height / 2, bounds.height - size.height))
            )
            scroll.zoom(to: CGRect(origin: origin, size: size), animated: animated)
        }
    }
}

private final class MediaScrollView: UIScrollView {
    var allowsPanning = false

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer, !allowsPanning { return false }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}
