import SwiftUI
import UIKit

/// UIScrollView-backed pinch / double-tap zoom for a single image.
struct ZoomableScrollView<Content: View>: UIViewRepresentable {
    var minZoom: CGFloat = 1
    var maxZoom: CGFloat = 4
    @ViewBuilder var content: () -> Content

    func makeCoordinator() -> Coordinator {
        Coordinator(minZoom: minZoom, maxZoom: maxZoom)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = minZoom
        scroll.maximumZoomScale = maxZoom
        scroll.bouncesZoom = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.backgroundColor = .clear

        let hosted = UIHostingController(rootView: content())
        hosted.view.backgroundColor = .clear
        hosted.view.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(hosted.view)
        context.coordinator.host = hosted

        NSLayoutConstraint.activate([
            hosted.view.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            hosted.view.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            hosted.view.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            hosted.view.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            hosted.view.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            hosted.view.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)

        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.host?.rootView = content()
        scroll.minimumZoomScale = minZoom
        scroll.maximumZoomScale = maxZoom
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var host: UIHostingController<Content>?
        let minZoom: CGFloat
        let maxZoom: CGFloat

        init(minZoom: CGFloat, maxZoom: CGFloat) {
            self.minZoom = minZoom
            self.maxZoom = maxZoom
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            host?.view
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scroll = gesture.view as? UIScrollView else { return }
            if scroll.zoomScale > minZoom + 0.01 {
                scroll.setZoomScale(minZoom, animated: true)
            } else {
                let point = gesture.location(in: host?.view)
                let target = min(maxZoom, minZoom * 2.5)
                let size = scroll.bounds.size
                let width = size.width / target
                let height = size.height / target
                let rect = CGRect(
                    x: point.x - width / 2,
                    y: point.y - height / 2,
                    width: width,
                    height: height
                )
                scroll.zoom(to: rect, animated: true)
            }
        }
    }
}
