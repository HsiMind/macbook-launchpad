import Foundation
import Testing
@testable import Launchpad

private func geometry() -> FolderDragGeometry {
    FolderDragGeometry(grid: CGRect(x: 100, y: 100, width: 360, height: 400),
                       viewport: CGRect(x: 100, y: 100, width: 360, height: 200),
                       cell: CGSize(width: 100, height: 100), columns: 3)
}

@Test func folderSlotsAndScrolling() {
    var g = geometry()
    #expect(g.slot(at: CGPoint(x: 150, y: 120), count: 4)?.index == 0)
    #expect(g.slot(at: CGPoint(x: 370, y: 240), count: 4)?.index == 3)
    #expect(g.slot(at: CGPoint(x: 150, y: 320), count: 10) == nil)
    #expect(g.scrollTarget(at: CGPoint(x: 200, y: 290)) == 100)
    g.grid.origin.y = -100
    #expect(g.slot(at: CGPoint(x: 260, y: 120), count: 10)?.index == 7)
    #expect(g.scrollTarget(at: CGPoint(x: 200, y: 290)) == nil)
    #expect(g.scrollTarget(at: CGPoint(x: 200, y: 110)) == 100)
}

@MainActor @Test func folderQuickDropAndCancel() {
    let store = LaunchpadStore(persistsLayout: false)
    let folder = Folder(id: UUID(), name: "Test", apps: ["A", "B", "C", "D"])
    store.showLayout([.folder(folder)])
    store.openFolderID = folder.id
    store.folderGeometry = geometry()
    store.folderPanelFrame = CGRect(x: 80, y: 40, width: 400, height: 280)
    store.beginDrag("A", source: .folder(folder.id), at: CGPoint(x: 150, y: 150), iconSize: 64)
    store.updateDrag(to: CGPoint(x: 370, y: 240))
    store.endDrag()
    #expect(store.openFolder?.apps == ["B", "C", "D", "A"])
    #expect(store.mouseFollower == nil)
    store.cancelDrag()
    let before = store.entries
    store.beginDrag("B", source: .folder(folder.id), at: CGPoint(x: 150, y: 150), iconSize: 64)
    store.updateDrag(to: CGPoint(x: 560, y: 140))
    #expect(store.openFolderID == nil)
    #expect(store.entries.last == .app("B"))
    store.cancelDrag()
    #expect(store.entries == before)
    #expect(store.mouseFollower == nil)
    #expect(store.pendingWork == nil)
}
