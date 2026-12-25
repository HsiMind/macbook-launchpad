import Foundation
import Testing
@testable import Launchpad

@MainActor private func hoverStore(_ target: LayoutEntry) -> LaunchpadStore {
    let store = LaunchpadStore(persistsLayout: false)
    store.showLayout([.app("A"), target, .app("D")])
    store.viewportWidth = 1000
    store.pageGridFrames[0] = CGRect(x: 150, y: 100, width: 700, height: 500)
    store.beginDrag("A", source: .grid, at: CGPoint(x: 200, y: 140), iconSize: 72)
    store.updateDrag(to: CGPoint(x: 300, y: 140))
    return store
}

@MainActor @Test func hoverMergeAndRelease() async throws {
    let store = hoverStore(.app("B"))
    try await Task.sleep(for: .milliseconds(465))
    #expect(store.folderTargetID == "B")
    #expect(store.pointer.magnet != nil)
    store.endDrag()
    #expect(store.entries.first?.folder?.apps == ["B", "A"])
    #expect(store.dragOrigin == nil)
    #expect(store.pendingWork == nil)
}

@MainActor @Test func openFolderAndCancelPreview() async throws {
    let folder = Folder(id: UUID(), name: "Test", apps: ["B", "C"])
    let store = hoverStore(.folder(folder))
    let original = store.entries
    try await Task.sleep(for: .milliseconds(950))
    #expect(store.openFolder?.apps == ["B", "C", "A"])
    #expect(store.drag?.source == .folder(folder.id))
    store.folderPanelFrame = CGRect(x: 380, y: 230, width: 420, height: 260)
    store.updateDrag(to: CGPoint(x: 330, y: 166))
    #expect(store.openFolderID == folder.id)
    store.cancelDrag(mouseDown: false)
    #expect(store.entries == original)
    #expect(store.openFolderID == nil)
    #expect(store.mouseFollower == nil)
    #expect(store.pendingWork == nil)
}

@MainActor @Test func dropIntoExpandedFolderAtChosenSlot() async throws {
    let folder = Folder(id: UUID(), name: "Test", apps: ["B", "C"])
    let store = hoverStore(.folder(folder))
    try await Task.sleep(for: .milliseconds(980))
    store.folderPanelFrame = CGRect(x: 300, y: 200, width: 400, height: 200)
    store.folderGeometry = FolderDragGeometry(viewport: CGRect(x: 350, y: 250, width: 300, height: 100),
                                                cell: CGSize(width: 100, height: 100), columns: 3, rows: 1)
    store.updateDrag(to: CGPoint(x: 500, y: 300))
    store.endDrag()
    #expect(store.openFolder?.apps == ["B", "A", "C"])
    #expect(store.entries.count == 2)
    #expect(store.dragOrigin == nil)
    #expect(store.mouseFollower == nil)
}

@MainActor @Test func leaveMagnetCancelsAutoOpen() async throws {
    let folder = Folder(id: UUID(), name: "Test", apps: ["B", "C"])
    let store = hoverStore(.folder(folder))
    try await Task.sleep(for: .milliseconds(400))
    store.updateDrag(to: CGPoint(x: 200, y: 140))
    try await Task.sleep(for: .milliseconds(520))
    #expect(store.openFolderID == nil)
    #expect(store.folderTargetID == nil)
    #expect(store.pointer.magnet == nil)
    store.cancelDrag(mouseDown: false)
}

@MainActor @Test func quickReleaseReordersWithoutMerging() {
    let store = hoverStore(.app("B"))
    store.endDrag()
    #expect(store.entries == [.app("B"), .app("A"), .app("D")])
    #expect(store.pendingWork == nil)
}

@MainActor @Test func releaseDuringFolderPreviewAddsWithoutOpening() async throws {
    let folder = Folder(id: UUID(), name: "Test", apps: ["B", "C"])
    let store = hoverStore(.folder(folder))
    try await Task.sleep(for: .milliseconds(440))
    store.endDrag()
    try await Task.sleep(for: .milliseconds(450))
    #expect(store.entries.first?.folder?.apps == ["B", "C", "A"])
    #expect(store.openFolderID == nil)
    #expect(store.pendingWork == nil)
    #expect(store.drag == nil)
}

@MainActor @Test func dragAcrossPageAndDropInIncompleteRow() async throws {
    let store = LaunchpadStore(persistsLayout: false)
    let original = (0..<39).map { LayoutEntry.app("item-\($0)") }
    store.showLayout(original)
    store.viewportWidth = 1000
    store.pageGridFrames[1] = CGRect(x: 1150, y: 100, width: 700, height: 500)
    store.beginDrag(original[0].id, source: .grid, at: .zero, iconSize: 72)
    store.updateDrag(to: CGPoint(x: 990, y: 300))
    try await Task.sleep(for: .milliseconds(525))
    #expect(store.currentPage == 1)
    store.endDrag()
    #expect(store.entries.last == original.first)
    #expect(store.pointer.location.x == 500)
    #expect(Set(store.entries) == Set(original))
    #expect(store.mouseFollower == nil)
}

@MainActor @Test func quickDropAtFolderCornerDoesNotReorder() {
    let folder = Folder(id: UUID(), name: "游戏", apps: ["B", "C"])
    let store = hoverStore(.folder(folder))
    store.updateDrag(to: CGPoint(x: 339, y: 177))
    store.endDrag()
    #expect(store.entries.first?.folder?.apps == ["B", "C", "A"])
    #expect(store.index(of: "A") == nil)
}

@MainActor @Test func artworkOverlapAcceptsOffCenterGrab() {
    let folder = Folder(id: UUID(), name: "游戏", apps: ["B", "C"])
    let store = hoverStore(.folder(folder))
    store.drag?.grabOffset = CGSize(width: -32, height: 0)
    store.updateDrag(to: CGPoint(x: 359, y: 140))
    store.endDrag()
    #expect(store.entries.first?.folder?.apps == ["B", "C", "A"])
    #expect(store.index(of: "A") == nil)
}
