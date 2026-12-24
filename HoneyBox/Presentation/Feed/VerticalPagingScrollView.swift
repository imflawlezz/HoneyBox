import SwiftUI
import UIKit

/// Full-screen vertical pager: exactly one page per swipe (`isPagingEnabled`).
///
/// - `contentInsetAdjustmentBehavior = .never` so UIKit does **not** double-apply
///   safe-area insets on top of the explicit `safeInsets` passed into each page.
/// - Hosted SwiftUI roots use `safeAreaRegions = []` (insets are zero inside); pages
///   must pad chrome using the measured `safeInsets` from `FeedView`.
struct VerticalPagingScrollView<Page: View>: UIViewRepresentable {
    let pageCount: Int
    @Binding var currentIndex: Int
    /// Real Dynamic Island / tab-bar insets measured outside `.ignoresSafeArea()`.
    var safeInsets: EdgeInsets = EdgeInsets()
    var onIndexChange: (Int) -> Void = { _ in }
    @ViewBuilder var page: (Int) -> Page

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> BoundsPagingScrollView {
        let scroll = BoundsPagingScrollView()
        scroll.isPagingEnabled = true
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.bounces = true
        scroll.alwaysBounceVertical = true
        // Critical: do not let UIKit auto-inset; Feed cards pad via `safeInsets`.
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentInset = .zero
        scroll.scrollIndicatorInsets = .zero
        scroll.backgroundColor = .black
        scroll.clipsToBounds = true
        scroll.delegate = context.coordinator
        context.coordinator.scrollView = scroll
        context.coordinator.safeInsets = safeInsets
        scroll.onBoundsChange = { [weak coordinator = context.coordinator] size in
            coordinator?.relayout(pageSize: size)
        }
        return scroll
    }

    func updateUIView(_ scroll: BoundsPagingScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.safeInsets = safeInsets
        // Keep UIKit from re-applying safe-area content insets after rotation / trait changes.
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentInset = .zero
        scroll.scrollIndicatorInsets = .zero
        let bounds = scroll.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        context.coordinator.relayout(pageSize: bounds.size)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: VerticalPagingScrollView
        weak var scrollView: BoundsPagingScrollView?
        var hosts: [UIHostingController<Page>] = []
        var isUserDragging = false
        var safeInsets: EdgeInsets = EdgeInsets()
        private var lastPageSize: CGSize = .zero

        init(parent: VerticalPagingScrollView) {
            self.parent = parent
            self.safeInsets = parent.safeInsets
        }

        func relayout(pageSize: CGSize) {
            guard let scroll = scrollView, pageSize.width > 0, pageSize.height > 0 else { return }
            lastPageSize = pageSize
            ensureHosts(count: parent.pageCount, pageSize: pageSize, in: scroll)
            for index in 0..<parent.pageCount {
                updateHost(at: index, pageSize: pageSize)
            }

            let expectedHeight = pageSize.height * CGFloat(max(parent.pageCount, 1))
            scroll.contentSize = CGSize(width: pageSize.width, height: expectedHeight)

            let targetY = pageSize.height * CGFloat(parent.currentIndex)
            if abs(scroll.contentOffset.y - targetY) > pageSize.height * 0.4, !isUserDragging {
                scroll.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
            }
        }

        func ensureHosts(count: Int, pageSize: CGSize, in scroll: UIScrollView) {
            while hosts.count > count {
                let host = hosts.removeLast()
                host.view.removeFromSuperview()
            }
            while hosts.count < count {
                let index = hosts.count
                let host = UIHostingController(rootView: parent.page(index))
                host.view.backgroundColor = .black
                host.view.clipsToBounds = true
                host.safeAreaRegions = []
                scroll.addSubview(host.view)
                hosts.append(host)
            }
            for (index, host) in hosts.enumerated() {
                host.view.frame = CGRect(
                    x: 0,
                    y: pageSize.height * CGFloat(index),
                    width: pageSize.width,
                    height: pageSize.height
                )
            }
        }

        func updateHost(at index: Int, pageSize: CGSize) {
            guard hosts.indices.contains(index) else { return }
            let host = hosts[index]
            host.rootView = parent.page(index)
            host.view.frame = CGRect(
                x: 0,
                y: pageSize.height * CGFloat(index),
                width: pageSize.width,
                height: pageSize.height
            )
            host.view.clipsToBounds = true
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isUserDragging = true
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
            // Snap exactly to page bounds (prevents multi-page drift).
            let targetY = height * CGFloat(clamped)
            if abs(scrollView.contentOffset.y - targetY) > 0.5 {
                scrollView.setContentOffset(CGPoint(x: 0, y: targetY), animated: true)
            }
            if parent.currentIndex != clamped {
                parent.currentIndex = clamped
            }
            parent.onIndexChange(clamped)
        }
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
