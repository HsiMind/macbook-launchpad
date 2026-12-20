import Foundation
import Testing
@testable import Launchpad

private func geometry() -> FolderDragGeometry {
    FolderDragGeometry(viewport: CGRect(x: 100, y: 100, width: 360, height: 200),
                       cell: CGSize(width: 100, height: 100), columns: 3, rows: 2)
}

@Test func folderSlotsAndPaging() {
    let g = geometry()
    #expect(g.slot(at: CGPoint(x: 150, y: 120), count: 4)?.index == 0)
    #expect(g.slot(at: CGPoint(x: 370, y: 240), count: 4)?.index == 3)
    #expect(g.slot(at: CGPoint(x: 150, y: 320), count: 10) == nil)
    #expect(g.slot(at: CGPoint(x: 260, y: 120), count: 10, page: 1)?.index == 7)
    #expect(g.slot(at: CGPoint(x: 380, y: 290), count: 10, page: 1)?.index == 9)
    #expect(g.slot(at: CGPoint(x: 380, y: 290), count: 10, page: 2) == nil)
    #expect(g.edge(at: CGPoint(x: 460, y: 150), page: 0, count: 2) == 1)
    #expect(g.edge(at: CGPoint(x: 460, y: 150), page: 1, count: 2) == 0)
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

@MainActor @Test func folderHoldAtEdgeThenRelease() async throws {
    let store = LaunchpadStore(persistsLayout: false)
    let folder = Folder(id: UUID(), name: "Test", apps: ["A", "B", "C", "D", "E", "F", "G", "H"])
    store.showLayout([.folder(folder)])
    store.openFolderID = folder.id
    store.folderGeometry = geometry()
    store.folderPager.configure(count: 2, width: 360)
    store.folderPanelFrame = CGRect(x: 80, y: 40, width: 400, height: 280)
    store.beginDrag("A", source: .folder(folder.id), at: CGPoint(x: 150, y: 150), iconSize: 64)
    store.updateDrag(to: CGPoint(x: 455, y: 150))
    try await Task.sleep(for: .milliseconds(520))
    #expect(store.folderPager.page == 1)
    store.updateDrag(to: CGPoint(x: 155, y: 150))
    store.endDrag()
    #expect(store.openFolder?.apps == ["B", "C", "D", "E", "F", "G", "A", "H"])
    #expect(store.pendingWork == nil)
    store.closeFolder()
    store.openFolderID = folder.id
    #expect(store.folderPager.page == 0)
}

@MainActor @Test func cancellingFolderDragRestoresPageAndOrder() async throws {
    let store = LaunchpadStore(persistsLayout: false)
    let folder = Folder(id: UUID(), name: "Test", apps: (0..<19).map(String.init))
    store.showLayout([.folder(folder)])
    store.openFolderID = folder.id
    store.folderGeometry = geometry()
    store.folderPager.configure(count: 4, width: 360)
    store.folderPager.step(1)
    store.beginDrag("7", source: .folder(folder.id), at: CGPoint(x: 260, y: 150), iconSize: 64)
    store.updateDrag(to: CGPoint(x: 455, y: 150))
    try await Task.sleep(for: .milliseconds(520))
    #expect(store.folderPager.page == 2)
    #expect(store.openFolder != folder)
    store.cancelDrag()
    #expect(store.openFolder == folder)
    #expect(store.folderPager.page == 1)
    #expect(store.pendingWork == nil)
    #expect(store.mouseFollower == nil)
}

@MainActor @Test func cancelledHoldCannotRestartUntilNextPress() {
    let store = LaunchpadStore(persistsLayout: false)
    store.showLayout([.app("A")])
    store.beginDrag("A", source: .grid, at: .zero, iconSize: 64)
    store.cancelDrag(mouseDown: true)
    store.beginDrag("A", source: .grid, at: .zero, iconSize: 64)
    #expect(store.drag == nil)
    store.suppressDragUntilMouseDown = false
    store.beginDrag("A", source: .grid, at: .zero, iconSize: 64)
    #expect(store.drag?.id == "A")
    store.cancelDrag(mouseDown: false)
}
