import Testing
import Foundation
@testable import Launchpad

@Test func flickAndPause() {
    var swipe = PageMotion()
    for i in 0..<6 { swipe.sample(dx: -19, dy: 3, time: Double(i) * 0.009) }
    #expect(swipe.step(width: 1440, at: 0.05) == 1)
    #expect(swipe.step(width: 1440, at: 0.2) == 0)
    #expect(swipe.offset(width: 1440, page: 0, count: 4) == -114)
}

@Test func axisAndResistance() {
    var swipe = PageMotion()
    swipe.sample(dx: 2, dy: 9, time: 0)
    swipe.sample(dx: -250, dy: 60, time: 0.02)
    #expect(swipe.distance == 69)
    let first = swipe.offset(width: 1000, page: 0, count: 4)
    #expect(first > 0 && first < 34)
    swipe.sample(dx: 0, dy: 4000, time: 0.04)
    #expect(swipe.offset(width: 1000, page: 0, count: 4) < 130)
    #expect(swipe.step(width: 1000, at: 0.05) == -1)
}

@Test func dragBoundaries() {
    #expect(DragPaging.direction(x: 12, width: 1440, page: 0, count: 4) == 0)
    #expect(DragPaging.direction(x: 1420, width: 1440, page: 2, count: 4) == 1)
    #expect(DragPaging.direction(x: 1420, width: 1440, page: 3, count: 4) == 0)
    #expect(DragPaging.direction(x: 12, width: 1440, page: 2, count: 4) == -1)
    #expect(DragPaging.direction(x: 720, width: 1440, page: 2, count: 4) == 0)
}

@MainActor @Test func dragReleaseAndRollback() {
    let store = LaunchpadStore(persistsLayout: false)
    let items = (0..<39).map { LayoutEntry.app("app-\($0)") }
    store.showLayout(items)
    store.viewportWidth = 1000
    store.pageGridFrames[1] = CGRect(x: 1150, y: 100, width: 700, height: 500)
    store.beginDrag(items[0].id, source: .grid, at: .zero, iconSize: 72)
    store.moveEntry(items[0].id, toIndex: 36)
    store.goToPage(1)
    store.cancelDrag(mouseDown: false)
    #expect(store.entries == items)
    #expect(store.currentPage == 0)
    store.beginDrag(items[0].id, source: .grid, at: .zero, iconSize: 72)
    store.crossedPage = true
    store.goToPage(1)
    store.pointer.location = CGPoint(x: 990, y: 300)
    store.endDrag()
    #expect(store.entries.last == items[0])
    #expect(store.entries.count == items.count)
    #expect(store.pendingWork == nil)
}

@MainActor @Test func heldEdgeRepeatsAndStopsAtLastPage() async throws {
    let store = LaunchpadStore(persistsLayout: false)
    let original = (0..<75).map { LayoutEntry.app("item-\($0)") }
    store.showLayout(original)
    store.viewportWidth = 1000
    store.beginDrag(original[0].id, source: .grid, at: .zero, iconSize: 72)
    store.updateDrag(to: CGPoint(x: 985, y: 300))
    try await Task.sleep(for: .milliseconds(1250))
    #expect(store.currentPage == 2)
    #expect(store.pendingWork == nil)
    store.cancelDrag()
    #expect(store.currentPage == 0)
    #expect(store.entries == original)
}

@MainActor @Test func leavingEdgeCancelsDelayedFlip() async throws {
    let store = LaunchpadStore(persistsLayout: false)
    store.showLayout((0..<70).map { .app("item-\($0)") })
    store.viewportWidth = 1000
    store.beginDrag("item-0", source: .grid, at: .zero, iconSize: 72)
    store.updateDrag(to: CGPoint(x: 990, y: 250))
    store.updateDrag(to: CGPoint(x: 450, y: 250))
    try await Task.sleep(for: .milliseconds(500))
    #expect(store.currentPage == 0)
    #expect(store.pendingWork == nil)
    store.cancelDrag()
}
