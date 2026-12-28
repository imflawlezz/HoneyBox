import SwiftUI
import XCTest
@testable import HoneyBox

final class FeedTests: XCTestCase {
    func testHashtagsPreserveOrderAndDeduplicateByDestination() {
        let work = WorkRef(id: 1, slug: "blue", name: " #Blue Sky ")
        let characters = [
            CharacterSummary(id: 1, slug: "fox", name: "Fox", work: work),
            CharacterSummary(id: 2, slug: "owl", name: "##Owl", work: work),
            CharacterSummary(id: 3, slug: "other-fox", name: "#Fox"),
            CharacterSummary(id: 2, slug: "owl", name: "Owl", work: work),
            CharacterSummary(id: 4, slug: "empty", name: " #  "),
        ]

        XCTAssertEqual(FeedTag.tags(for: characters), [
            FeedTag(title: "#Fox · Blue Sky", destination: .character(1)),
            FeedTag(title: "#Blue Sky", destination: .work(1)),
            FeedTag(title: "#Owl", destination: .character(2)),
            FeedTag(title: "#Fox", destination: .character(3)),
        ])
    }

    @MainActor
    func testVerticalPagerInstallsPullToRefresh() {
        let pager = FeedPagingScrollView(
            axis: .vertical,
            pageCount: 3,
            currentIndex: .constant(0),
            onRefresh: {}
        ) { _ in Color.clear }
        let coordinator = pager.makeCoordinator()
        let container = PagingContainerViewController()
        container.loadViewIfNeeded()
        coordinator.container = container
        coordinator.parent = pager
        coordinator.installRefreshControlIfNeeded()
        coordinator.relayout(pageSize: CGSize(width: 402, height: 874))
        XCTAssertNil(container.scrollView.refreshControl)
        XCTAssertTrue(container.scrollView.alwaysBounceVertical)
        XCTAssertFalse(container.refreshIndicator.isHidden)

        let horizontal = FeedPagingScrollView(
            axis: .horizontal,
            pageCount: 3,
            currentIndex: .constant(0),
            onRefresh: {}
        ) { _ in Color.clear }
        let horizontalCoordinator = horizontal.makeCoordinator()
        let horizontalContainer = PagingContainerViewController()
        horizontalContainer.loadViewIfNeeded()
        horizontalCoordinator.container = horizontalContainer
        horizontalCoordinator.parent = horizontal
        horizontalCoordinator.installRefreshControlIfNeeded()
        XCTAssertNil(horizontalContainer.scrollView.refreshControl)
        XCTAssertTrue(horizontalContainer.refreshIndicator.isHidden)
    }

    @MainActor
    func testResizingKeepsCurrentAlbumAlignedWithViewport() {
        let pager = FeedPagingScrollView(axis: .vertical, pageCount: 4, currentIndex: .constant(2)) { _ in
            Color.clear
        }
        let coordinator = pager.makeCoordinator()
        let container = PagingContainerViewController()
        container.loadViewIfNeeded()
        coordinator.container = container

        for size in [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402)] {
            container.scrollView.bounds.size = size
            coordinator.relayout(pageSize: size)
            XCTAssertEqual(container.scrollView.contentOffset.y, size.height * 2)
            XCTAssertEqual(coordinator.hosts[2]?.view.frame, container.scrollView.bounds)
        }
    }

    @MainActor
    func testScrollToTopRestoresFirstAlbumWithoutAnotherSwipe() {
        var index = 25
        var changes: [Int] = []
        let pager = FeedPagingScrollView(
            axis: .vertical,
            pageCount: 40,
            currentIndex: Binding(get: { index }, set: { index = $0 }),
            onIndexChange: { changes.append($0) }
        ) { _ in Color.clear }
        let coordinator = pager.makeCoordinator()
        let container = PagingContainerViewController()
        container.loadViewIfNeeded()
        coordinator.container = container
        let scroll = container.scrollView
        scroll.bounds.size = CGSize(width: 402, height: 874)
        coordinator.relayout(pageSize: scroll.bounds.size)
        XCTAssertNil(coordinator.hosts[0])

        // Reselecting the tab completes a scroll animation without a drag or status-bar tap.
        scroll.contentOffset = .zero
        coordinator.scrollViewDidEndScrollingAnimation(scroll)
        coordinator.relayout(pageSize: scroll.bounds.size)

        XCTAssertEqual(index, 0)
        XCTAssertEqual(changes, [0])
        XCTAssertEqual(coordinator.hosts.keys.sorted(), [0, 1])
        XCTAssertEqual(coordinator.hosts[0]?.view.frame, scroll.bounds)
        coordinator.scrollViewDidScrollToTop(scroll)
        XCTAssertEqual(changes, [0])
    }

    @MainActor
    func testOnlyDominantAxisAcceptsDiagonalSwipes() {
        let vertical = BoundsPagingScrollView()
        let horizontal = BoundsPagingScrollView()
        horizontal.axis = .horizontal
        for velocity in [CGPoint(x: -250, y: 80), CGPoint(x: 120, y: -50)] {
            XCTAssertTrue(horizontal.acceptsPan(velocity: velocity))
            XCTAssertFalse(vertical.acceptsPan(velocity: velocity))
        }
        for velocity in [CGPoint(x: -40, y: 110), CGPoint(x: 20, y: -125), CGPoint(x: 50, y: 50)] {
            XCTAssertFalse(horizontal.acceptsPan(velocity: velocity))
            XCTAssertTrue(vertical.acceptsPan(velocity: velocity))
        }
    }

    @MainActor
    func testMediaPagingPreloadsOnlyNeighborsAndKeepsPositionOnRotation() {
        var index = 0
        let binding = Binding(get: { index }, set: { index = $0 })
        let pager = FeedPagingScrollView(axis: .horizontal, pageCount: 5, currentIndex: binding) { _ in
            Color.clear
        }
        let coordinator = pager.makeCoordinator()
        let container = PagingContainerViewController()
        container.loadViewIfNeeded()
        coordinator.container = container
        let scroll = container.scrollView
        scroll.bounds.size = CGSize(width: 402, height: 874)
        coordinator.relayout(pageSize: scroll.bounds.size)
        XCTAssertEqual(coordinator.hosts.keys.sorted(), [0, 1])
        let preloaded = coordinator.hosts[1]

        scroll.contentOffset.x = 402
        coordinator.scrollViewDidEndDecelerating(scroll)
        XCTAssertEqual(index, 1)
        coordinator.relayout(pageSize: scroll.bounds.size)
        XCTAssertEqual(coordinator.hosts.keys.sorted(), [0, 1, 2])
        XCTAssertTrue(coordinator.hosts[1] === preloaded)

        scroll.bounds.size = CGSize(width: 874, height: 402)
        coordinator.relayout(pageSize: scroll.bounds.size)
        XCTAssertEqual(coordinator.hosts[1]?.view.frame, scroll.bounds)
        coordinator.parent.preloadAdjacent = false
        coordinator.relayout(pageSize: scroll.bounds.size)
        XCTAssertEqual(Array(coordinator.hosts.keys), [1])
    }
}
