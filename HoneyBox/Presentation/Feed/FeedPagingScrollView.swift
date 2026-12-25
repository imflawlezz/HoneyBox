import SwiftUI
import UIKit

/// The album and media pagers share the same snapping and gesture rules.
struct FeedPagingScrollView<Page: View>: UIViewControllerRepresentable {
    let axis: Axis
    let pageCount: Int
    @Binding var currentIndex: Int
    var generation: Int = 0
    var preloadAdjacent = true
    var onIndexChange: (Int) -> Void = { _ in }
    @ViewBuilder var page: (Int) -> Page

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> PagingContainerViewController {
        let container = PagingContainerViewController()
        container.scrollView.axis = axis
        container.scrollView.scrollsToTop = axis == .vertical
        container.scrollView.delegate = context.coordinator
        context.coordinator.container = container
        container.scrollView.onBoundsChange = { [weak coordinator = context.coordinator] size in
            coordinator?.relayout(pageSize: size)
        }
        return container
    }

    func updateUIViewController(_ container: PagingContainerViewController, context: Context) {
        let coordinator = context.coordinator
        if coordinator.parent.generation != generation {
            coordinator.removeAllHosts()
        }
        coordinator.parent = self
        coordinator.relayout(pageSize: container.scrollView.bounds.size)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: FeedPagingScrollView
        weak var container: PagingContainerViewController?
        private(set) var hosts: [Int: UIHostingController<Page>] = [:]
        private var lastPageSize: CGSize = .zero
        private var lastSyncedIndex: Int?

        init(parent: FeedPagingScrollView) {
            self.parent = parent
        }

        private func origin(for index: Int, size: CGSize) -> CGPoint {
            if parent.axis == .horizontal {
                return CGPoint(x: size.width * CGFloat(index), y: 0)
            }
            return CGPoint(x: 0, y: size.height * CGFloat(index))
        }

        func relayout(pageSize: CGSize) {
            guard let container, pageSize.width > 0, pageSize.height > 0 else { return }
            let scroll = container.scrollView
            let count = max(1, parent.pageCount)
            let index = min(max(0, parent.currentIndex), count - 1)
            let sizeChanged = pageSize != lastPageSize
            lastPageSize = pageSize

            scroll.isScrollEnabled = parent.pageCount > 1
            let lastOrigin = origin(for: count - 1, size: pageSize)
            let contentSize = CGSize(width: lastOrigin.x + pageSize.width, height: lastOrigin.y + pageSize.height)
            if scroll.contentSize != contentSize {
                scroll.contentSize = contentSize
            }
            if sizeChanged || index != lastSyncedIndex {
                lastSyncedIndex = index
                scroll.setContentOffset(origin(for: index, size: pageSize), animated: false)
            }

            // Mount neighbors before the next gesture. Their image tasks warm the cache
            // and leave a decoded frame ready to slide in, even on the first swipe.
            let radius = parent.preloadAdjacent ? 1 : 0
            let window = max(0, index - radius)..<min(parent.pageCount, index + radius + 1)
            for existing in hosts.keys where !window.contains(existing) {
                detachHost(at: existing)
            }
            for pageIndex in window {
                let frame = CGRect(origin: origin(for: pageIndex, size: pageSize), size: pageSize)
                if let host = hosts[pageIndex] {
                    host.rootView = parent.page(pageIndex)
                    host.view.frame = frame
                } else {
                    let host = UIHostingController(rootView: parent.page(pageIndex))
                    host.safeAreaRegions = []
                    host.view.backgroundColor = .black
                    host.view.clipsToBounds = true
                    host.view.frame = frame
                    container.addChild(host)
                    scroll.addSubview(host.view)
                    host.didMove(toParent: container)
                    hosts[pageIndex] = host
                }
            }
        }

        func removeAllHosts() {
            for index in hosts.keys {
                detachHost(at: index)
            }
            lastSyncedIndex = nil
        }

        private func detachHost(at index: Int) {
            guard let host = hosts.removeValue(forKey: index) else { return }
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { commitPage(from: scrollView) }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            commitPage(from: scrollView)
        }

        // A tab reselect or status-bar tap can move the viewport without a drag.
        func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
            commitPage(from: scrollView)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            commitPage(from: scrollView)
        }

        private func commitPage(from scrollView: UIScrollView) {
            let horizontal = parent.axis == .horizontal
            let length = horizontal ? scrollView.bounds.width : scrollView.bounds.height
            let offset = horizontal ? scrollView.contentOffset.x : scrollView.contentOffset.y
            guard length > 0, parent.pageCount > 0 else { return }
            let index = min(parent.pageCount - 1, max(0, Int((offset / length).rounded())))
            lastSyncedIndex = index
            guard index != parent.currentIndex else { return }
            parent.currentIndex = index
            parent.onIndexChange(index)
        }
    }
}

final class PagingContainerViewController: UIViewController {
    let scrollView = BoundsPagingScrollView()

    override func loadView() {
        scrollView.isPagingEnabled = true
        scrollView.isDirectionalLockEnabled = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = .black
        view = scrollView
    }
}

final class BoundsPagingScrollView: UIScrollView {
    var axis: Axis = .vertical
    var onBoundsChange: ((CGSize) -> Void)?
    private var lastReported: CGSize = .zero

    func acceptsPan(velocity: CGPoint) -> Bool {
        let horizontal = abs(velocity.x) > abs(velocity.y)
        return horizontal == (axis == .horizontal)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer,
           !acceptsPan(velocity: panGestureRecognizer.velocity(in: self)) {
            return false
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 0, size.height > 0, size != lastReported else { return }
        lastReported = size
        onBoundsChange?(size)
    }
}
