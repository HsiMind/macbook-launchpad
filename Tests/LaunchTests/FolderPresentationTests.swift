import SwiftUI
import Testing
@testable import Launchpad

@Test func folderPagesFitScreenAndStayStable() {
    for size in [CGSize(width: 1024, height: 640), CGSize(width: 1440, height: 900),
                 CGSize(width: 2560, height: 1440)] {
        let layout = GridLayout(size: size, insets: EdgeInsets(top: 32, leading: 0, bottom: 74, trailing: 0),
                                columns: 7, rows: 5, preferredIcon: 0, horizontalSpacing: 0,
                                verticalSpacing: 0, labelSize: 13)
        let full = FolderLayout(count: 18, layout: layout)
        #expect(full.columns == 6)
        #expect(full.rows == 3)
        for count in [0, 1, 3, 9, 16, 18, 19, 101] {
            let grid = FolderLayout(count: count, layout: layout)
            #expect(grid.width <= size.width)
            #expect(CGFloat(grid.rows) * grid.cell.height + 130 < size.height - 106)
            #expect(grid.columns * grid.rows >= min(count, 18))
            if count > 18 { #expect(grid.width == full.width && grid.rows == full.rows) }
        }
    }
}

@MainActor @Test func folderOpeningKeepsSourceAndDoesNotRewindClosingPage() {
    let store = LaunchpadStore(persistsLayout: false)
    let folder = Folder(id: UUID(), name: "Preview", apps: (0..<40).map(String.init))
    store.showLayout([.folder(folder)])
    let key = LaunchpadStore.frameKey(LayoutEntry.folder(folder).id, inFolder: false)
    let frame = CGRect(x: 120, y: 80, width: 180, height: 140)
    store.cellFrames[key] = frame
    store.openFolderID = folder.id
    store.cellFrames[key] = .zero
    #expect(store.folderSourceFrame == frame)
    let old = store.folderPager
    old.configure(count: 3, width: 900)
    old.step(1)
    store.closeFolder()
    #expect(old.page == 1)
    store.openFolderID = folder.id
    #expect(store.folderPager !== old)
    #expect(store.folderPager.page == 0)
}
