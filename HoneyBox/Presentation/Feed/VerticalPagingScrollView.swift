import SwiftUI
import UIKit

/// Full-screen vertical pager: exactly one page per swipe (`isPagingEnabled`).
///
/// - Hosts only a sliding window of pages around `currentIndex` (prev / current / next)
///   to bound decoded images and `AVPlayer`s.
/// - Pages are real child view controllers of a container VC for reliable lifecycle.
/// - `contentInsetAdjustmentBehavior = .never` so UIKit does not double-apply safe-area
///   insets on top of the explicit `safeInsets` passed into each page.
struct VerticalPagingScrollView<Page: View>: UIViewControllerRepresentable {
    let pageCount: Int
    @Binding var currentIndex: Int
    /// Bumped on feed refresh so recycled hosts drop stale per-page state.
    var generation: Int = 0
    /// Real Dynamic Island / tab-bar insets measured outside `.ignoresSafeArea()`.
    var safeInsets: EdgeInsets = EdgeInsets()
    var onIndexChange: (Int) -> Void = { _ in }
    @ViewBuilder var page: (Int) -> Page

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> PagingContainerViewController {
        let container = PagingContainerViewController()
        container.scrollView.delegate = context.coordinator
        context.coordinator.container = container
        context.coordinator.safeInsets = safeInsets
        container.scrollView.onBoundsChange = { [weak coordinator = context.coordinator] size in
            coordinator?.relayout(pageSize: size)
        }
        return container
    }

    func updateUIViewController(_ container: PagingContainerViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.safeInsets = safeInsets
        let scroll = container.scrollView
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentInset = .zero
        scroll.scrollIndicatorInsets = .zero

        if coordinator.generation != generation {
            coordinator.generation = generation
            coordinator.removeAllHosts()
            coordinator.lastSyncedIndex = -1
        }

        let bounds = scroll.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        coordinator.relayout(pageSize: bounds.size)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: VerticalPagingScrollView
        weak var container: PagingContainerViewController?
        /// Index → hosted page (only a sliding window is kept).
        var hosts: [Int: UIHostingController<Page>] = [:]
        var isUserDragging = false
        var safeInsets: EdgeInsets = EdgeInsets()
        var generation: Int = 0
        var lastSyncedIndex: Int = -1
        private var lastPageSize: CGSize = .zero

        init(parent: VerticalPagingScrollView) {
            self.parent = parent
            self.safeInsets = parent.safeInsets
            self.generation = parent.generation
        }

        func relayout(pageSize: CGSize) {
            guard let container, pageSize.width > 0, pageSize.height > 0 else { return }
            lastPageSize = pageSize
            let scroll = container.scrollView

            let expectedHeight = pageSize.height * CGFloat(max(parent.pageCount, 1))
            scroll.contentSize = CGSize(width: pageSize.width, height: expectedHeight)

            let index = parent.currentIndex
            if index != lastSyncedIndex, !isUserDragging {
                let targetY = pageSize.height * CGFloat(max(0, min(parent.pageCount - 1, index)))
                if abs(scroll.contentOffset.y - targetY) > 0.5 {
                    scroll.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
                }
                lastSyncedIndex = index
            }

            syncWindow(around: parent.currentIndex, pageSize: pageSize, in: container)
        }

        func removeAllHosts() {
            guard let container else {
                hosts.removeAll()
                return
            }
            for index in Array(hosts.keys) {
                detachHost(at: index, from: container)
            }
        }

        private func windowIndices(around index: Int) -> Set<Int> {
            guard parent.pageCount > 0 else { return [] }
            let clamped = max(0, min(parent.pageCount - 1, index))
            let lower = max(0, clamped - 1)
            let upper = min(parent.pageCount - 1, clamped + 1)
            return Set(lower...upper)
        }

        private func syncWindow(
            around index: Int,
            pageSize: CGSize,
            in container: PagingContainerViewController
        ) {
            let keep = windowIndices(around: index)
            for existing in Array(hosts.keys) where !keep.contains(existing) {
                detachHost(at: existing, from: container)
            }
            for pageIndex in keep.sorted() {
                attachOrUpdateHost(at: pageIndex, pageSize: pageSize, in: container)
            }
        }

        private func attachOrUpdateHost(
            at index: Int,
            pageSize: CGSize,
            in container: PagingContainerViewController
        ) {
            let frame = CGRect(
                x: 0,
                y: pageSize.height * CGFloat(index),
                width: pageSize.width,
                height: pageSize.height
            )

            if let host = hosts[index] {
                host.rootView = parent.page(index)
                host.view.frame = frame
                host.view.clipsToBounds = true
                return
            }

            let host = UIHostingController(rootView: parent.page(index))
            host.view.backgroundColor = .black
            host.view.clipsToBounds = true
            host.safeAreaRegions = []
            host.view.frame = frame

            container.addChild(host)
            container.scrollView.addSubview(host.view)
            host.didMove(toParent: container)
            hosts[index] = host
        }

        private func detachHost(at index: Int, from container: PagingContainerViewController) {
            guard let host = hosts.removeValue(forKey: index) else { return }
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isUserDragging = true
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard lastPageSize.height > 0, parent.pageCount > 0 else { return }
            // Prefetch adjacent pages while dragging / decelerating.
            let approx = Int((scrollView.contentOffset.y / lastPageSize.height).rounded())
            let clamped = max(0, min(parent.pageCount - 1, approx))
            if let container {
                syncWindow(around: clamped, pageSize: lastPageSize, in: container)
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate {
                isUserDragging = false
                commitPage(from: scrollView)
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            isUserDragging = false
            commitPage(from: scrollView)
        }

        private func commitPage(from scrollView: UIScrollView) {
            let height = scrollView.bounds.height
            guard height > 0, parent.pageCount > 0 else { return }
            let index = Int((scrollView.contentOffset.y / height).rounded())
            let clamped = max(0, min(parent.pageCount - 1, index))
            let targetY = height * CGFloat(clamped)
            if abs(scrollView.contentOffset.y - targetY) > 0.5 {
                scrollView.setContentOffset(CGPoint(x: 0, y: targetY), animated: true)
            }
            lastSyncedIndex = clamped
            if parent.currentIndex != clamped {
                parent.currentIndex = clamped
            }
            parent.onIndexChange(clamped)
            if let container {
                syncWindow(around: clamped, pageSize: CGSize(width: scrollView.bounds.width, height: height), in: container)
            }
        }
    }
}

final class PagingContainerViewController: UIViewController {
    let scrollView = BoundsPagingScrollView()

    override func loadView() {
        view = UIView()
        view.backgroundColor = .black
        scrollView.isPagingEnabled = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.bounces = true
        scrollView.alwaysBounceVertical = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.contentInset = .zero
        scrollView.scrollIndicatorInsets = .zero
        scrollView.backgroundColor = .black
        scrollView.clipsToBounds = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
}

final class BoundsPagingScrollView: UIScrollView {
    var onBoundsChange: ((CGSize) -> Void)?
    private var lastReported: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if abs(size.width - lastReported.width) > 0.5
            || abs(size.height - lastReported.height) > 0.5 {
            lastReported = size
            onBoundsChange?(size)
        }
    }
}
