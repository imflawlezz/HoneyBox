import SwiftUI
import UIKit

/// The album and media pagers share the same snapping and gesture rules.
struct FeedPagingScrollView<Page: View>: UIViewControllerRepresentable {
    let axis: Axis
    let pageCount: Int
    @Binding var currentIndex: Int
    var generation: Int = 0
    var preloadAdjacent = true
    var allowsPaging = true
    var loops = false
    var onIndexChange: (Int) -> Void = { _ in }
    var onRefresh: (() async -> Void)? = nil
    var refreshTopInset: CGFloat = 0
    @ViewBuilder var page: (Int) -> Page

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> PagingContainerViewController {
        let container = PagingContainerViewController()
        container.scrollView.axis = axis
        container.scrollView.panGestureRecognizer.maximumNumberOfTouches = 1
        container.scrollView.scrollsToTop = axis == .vertical
        container.scrollView.delegate = context.coordinator
        context.coordinator.container = container
        context.coordinator.installRefreshControlIfNeeded()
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
        coordinator.installRefreshControlIfNeeded()
        coordinator.relayout(pageSize: container.scrollView.bounds.size)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: FeedPagingScrollView
        weak var container: PagingContainerViewController?
        private(set) var hosts: [Int: UIHostingController<Page>] = [:]
        private var lastPageSize: CGSize = .zero
        private var lastSyncedSlot: Int?
        // A copy of the opposite end on each side lets UIKit page across the seam.
        private var padding: Int {
            parent.loops && parent.axis == .horizontal && parent.pageCount > 1 ? 1 : 0
        }

        private func pageIndex(for slot: Int) -> Int {
            guard padding > 0 else { return slot }
            return (slot + parent.pageCount - 1) % parent.pageCount
        }
        private var refreshTask: Task<Void, Never>?
        private var isRefreshing = false
        private var armedForRefresh = false
        private lazy var pullHaptic = UIImpactFeedbackGenerator(style: .light)
        private lazy var thresholdHaptic = UIImpactFeedbackGenerator(style: .medium)
        private var lastHapticStep = 0
        private var didFireThresholdHaptic = false
        private let refreshThreshold: CGFloat = 78
        private let refreshHoldInset: CGFloat = 64
        private let hapticStepDistance: CGFloat = 3.5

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
            let count = parent.pageCount + 2 * padding
            let slot = min(max(0, parent.currentIndex), max(0, parent.pageCount - 1)) + padding
            let sizeChanged = pageSize != lastPageSize
            lastPageSize = pageSize

            scroll.isScrollEnabled = parent.pageCount > 1 || parent.onRefresh != nil
            scroll.allowsPaging = parent.allowsPaging
            scroll.alwaysBounceVertical = parent.axis == .vertical && parent.onRefresh != nil
            let lastOrigin = origin(for: max(0, count - 1), size: pageSize)
            let contentSize = CGSize(width: lastOrigin.x + pageSize.width, height: lastOrigin.y + pageSize.height)
            if scroll.contentSize != contentSize {
                scroll.contentSize = contentSize
            }
            if isRefreshing {
                lastSyncedSlot = slot
            } else if sizeChanged || slot != lastSyncedSlot {
                lastSyncedSlot = slot
                scroll.setContentOffset(origin(for: slot, size: pageSize), animated: false)
            }

            // Mount neighbors early so the first swipe has a decoded frame.
            let radius = parent.preloadAdjacent ? 1 : 0
            let window = max(0, slot - radius)..<min(count, slot + radius + 1)
            for existing in hosts.keys where !window.contains(existing) {
                detachHost(at: existing)
            }
            for position in window {
                let frame = CGRect(origin: origin(for: position, size: pageSize), size: pageSize)
                let page = parent.page(pageIndex(for: position))
                if let host = hosts[position] {
                    host.rootView = page
                    if host.view.frame != frame { host.view.frame = frame }
                } else {
                    let host = UIHostingController(rootView: page)
                    host.safeAreaRegions = []
                    host.view.backgroundColor = .black
                    host.view.clipsToBounds = true
                    host.view.frame = frame
                    container.addChild(host)
                    scroll.addSubview(host.view)
                    host.didMove(toParent: container)
                    hosts[position] = host
                }
            }
            if parent.onRefresh != nil { scroll.bringSubviewToFront(container.refreshIndicator) }
        }

        func installRefreshControlIfNeeded() {
            guard parent.axis == .vertical, let scroll = container?.scrollView else { return }
            guard parent.onRefresh != nil else {
                scroll.refreshControl = nil
                container?.refreshIndicator.isHidden = true
                return
            }
            scroll.refreshControl = nil
            container?.refreshIndicator.isHidden = false
            updateRefreshChrome(from: scroll)
        }

        private func beginRefreshIfNeeded(from scrollView: UIScrollView) -> Bool {
            guard !isRefreshing, armedForRefresh, parent.axis == .vertical, parent.onRefresh != nil else {
                armedForRefresh = false
                return false
            }
            armedForRefresh = false
            guard parent.currentIndex == 0 else { return false }
            beginRefresh(from: scrollView)
            return true
        }

        private func beginRefresh(from scrollView: UIScrollView) {
            isRefreshing = true
            thresholdHaptic.impactOccurred()
            // Paging snaps overscroll back to 0 on release; hold the inset until reload finishes.
            scrollView.isPagingEnabled = false
            scrollView.contentInset.top = refreshHoldInset
            scrollView.setContentOffset(CGPoint(x: 0, y: -refreshHoldInset), animated: true)
            updateRefreshChrome(from: scrollView)
            refreshTask?.cancel()
            refreshTask = Task { @MainActor in
                await parent.onRefresh?()
                finishRefresh()
            }
        }

        private func finishRefresh() {
            guard let scroll = container?.scrollView else {
                isRefreshing = false
                return
            }
            isRefreshing = false
            scroll.contentInset.top = 0
            if parent.currentIndex == 0 {
                scroll.setContentOffset(.zero, animated: true)
            }
            scroll.isPagingEnabled = true
            updateRefreshChrome(from: scroll)
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            guard parent.onRefresh != nil else { return }
            pullHaptic.prepare()
            thresholdHaptic.prepare()
            lastHapticStep = 0
            didFireThresholdHaptic = false
            armedForRefresh = false
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            updateRefreshChrome(from: scrollView)
        }

        private func pullDistance(from scrollView: UIScrollView) -> CGFloat {
            max(0, -scrollView.contentOffset.y)
        }

        private func updateRefreshChrome(from scrollView: UIScrollView) {
            guard parent.axis == .vertical, parent.onRefresh != nil,
                  let indicator = container?.refreshIndicator else { return }

            let refreshing = isRefreshing
            let pull = pullDistance(from: scrollView)
            let progress = refreshing ? 1 : min(1, pull / refreshThreshold)
            let topInset = parent.refreshTopInset > 0
                ? parent.refreshTopInset
                : (scrollView.window?.safeAreaInsets.top ?? 0)
            let side = FeedRefreshIndicatorView.side
            indicator.update(progress: progress, refreshing: refreshing)
            indicator.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            indicator.center = CGPoint(
                x: scrollView.bounds.midX,
                y: scrollView.contentOffset.y + topInset + 13 + side / 2
            )

            guard scrollView.isDragging, !refreshing else { return }
            let step = Int((pull / hapticStepDistance).rounded(.down))
            if step > lastHapticStep, pull > 8 {
                let intensity = min(1, 0.22 + 0.78 * min(1.2, pull / refreshThreshold))
                pullHaptic.impactOccurred(intensity: intensity)
                lastHapticStep = step
            }
            if pull >= refreshThreshold {
                armedForRefresh = parent.currentIndex == 0
                if !didFireThresholdHaptic {
                    thresholdHaptic.impactOccurred()
                    didFireThresholdHaptic = true
                }
            } else {
                armedForRefresh = false
            }
        }

        func removeAllHosts() {
            for index in hosts.keys {
                detachHost(at: index)
            }
            lastSyncedSlot = nil
        }

        private func detachHost(at index: Int) {
            guard let host = hosts.removeValue(forKey: index) else { return }
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if beginRefreshIfNeeded(from: scrollView) { return }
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
            let lastSlot = parent.pageCount - 1 + 2 * padding
            let slot = min(lastSlot, max(0, Int((offset / length).rounded())))
            let index = pageIndex(for: slot)
            let canonical = index + padding
            if slot != canonical {
                // Move the mounted pages together so the visible image stays decoded.
                let shift = canonical - slot
                hosts = Dictionary(uniqueKeysWithValues: hosts.map { ($0.key + shift, $0.value) })
                for (position, host) in hosts {
                    host.view.frame.origin = origin(for: position, size: scrollView.bounds.size)
                }
                scrollView.setContentOffset(origin(for: canonical, size: scrollView.bounds.size), animated: false)
            }
            lastSyncedSlot = canonical
            guard index != parent.currentIndex else { return }
            parent.currentIndex = index
            parent.onIndexChange(index)
        }
    }
}

final class PagingContainerViewController: UIViewController {
    let scrollView = BoundsPagingScrollView()
    lazy var refreshIndicator: FeedRefreshIndicatorView = {
        let indicator = FeedRefreshIndicatorView()
        indicator.isUserInteractionEnabled = false
        indicator.isHidden = true
        scrollView.addSubview(indicator)
        return indicator
    }()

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

final class FeedRefreshIndicatorView: UIView {
    static let side: CGFloat = 44

    private let glassView: UIVisualEffectView
    private let track = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let spinner = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        let glass = UIGlassEffect(style: .regular)
        glass.tintColor = UIColor.black.withAlphaComponent(0.28)
        glassView = UIVisualEffectView(effect: glass)
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        isAccessibilityElement = true
        accessibilityLabel = "Refresh feed"
        glassView.cornerConfiguration = .capsule()
        glassView.isUserInteractionEnabled = false
        addSubview(glassView)
        track.fillColor = UIColor.clear.cgColor
        track.lineWidth = 2.5
        ring.fillColor = UIColor.clear.cgColor
        ring.lineWidth = 2.5
        ring.lineCap = .round
        ring.strokeEnd = 0
        glassView.contentView.layer.addSublayer(track)
        glassView.contentView.layer.addSublayer(ring)
        spinner.hidesWhenStopped = true
        glassView.contentView.addSubview(spinner)
        applyAccent()
    }

    required init?(coder: NSCoder) { nil }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        applyAccent()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glassView.frame = bounds
        let ringBounds = glassView.contentView.bounds.insetBy(dx: 11, dy: 11)
        let path = UIBezierPath(ovalIn: ringBounds).cgPath
        track.frame = glassView.contentView.bounds
        ring.frame = glassView.contentView.bounds
        track.path = path
        ring.path = path
        ring.transform = CATransform3DMakeRotation(-.pi / 2, 0, 0, 1)
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    func update(progress: CGFloat, refreshing: Bool) {
        alpha = refreshing ? 1 : min(1, progress / 0.12)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeEnd = refreshing ? 0 : progress
        CATransaction.commit()
        track.isHidden = refreshing
        ring.isHidden = refreshing
        if refreshing {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        accessibilityValue = refreshing ? "Refreshing" : "\(Int(progress * 100)) percent"
    }

    private func applyAccent() {
        let accent = UIColor(named: "AccentColor") ?? tintColor ?? .tintColor
        track.strokeColor = accent.withAlphaComponent(0.22).cgColor
        ring.strokeColor = accent.cgColor
        spinner.color = accent
    }
}

final class BoundsPagingScrollView: UIScrollView {
    var axis: Axis = .vertical
    var allowsPaging = true
    var onBoundsChange: ((CGSize) -> Void)?
    private var lastReported: CGSize = .zero

    func acceptsPan(velocity: CGPoint) -> Bool {
        let horizontal = abs(velocity.x) > abs(velocity.y)
        return horizontal == (axis == .horizontal)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer,
           !allowsPaging || !acceptsPan(velocity: panGestureRecognizer.velocity(in: self)) {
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
