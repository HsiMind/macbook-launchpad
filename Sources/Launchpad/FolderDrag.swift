import SwiftUI

/// Grid coordinates are stable while the icons themselves animate or are recycled.
struct FolderDragGeometry {
    var grid = CGRect.zero
    var viewport = CGRect.zero
    var cell = CGSize.zero
    var columns = 0

    func slot(at point: CGPoint, count: Int) -> (index: Int, rect: CGRect)? {
        guard count > 0, columns > 0, cell.width > 0, cell.height > 0,
              viewport.contains(point), !grid.isEmpty else { return nil }
        let left = grid.midX - CGFloat(columns) * cell.width / 2
        let col = min(columns - 1, max(0, Int((point.x - left) / cell.width)))
        let row = max(0, Int((point.y - grid.minY) / cell.height))
        let index = min(count - 1, row * columns + col)
        let rect = CGRect(x: left + CGFloat(index % columns) * cell.width,
                          y: grid.minY + CGFloat(index / columns) * cell.height,
                          width: cell.width, height: cell.height)
        return (index, rect)
    }

    func scrollTarget(at point: CGPoint) -> CGFloat? {
        guard viewport.contains(point), cell.height > 0, grid.height > viewport.height + 1 else { return nil }
        let band = min(28, cell.height * 0.25)
        let offset = viewport.minY - grid.minY
        let limit = grid.height - viewport.height
        if point.y < viewport.minY + band, offset > 1 { return max(0, offset - cell.height) }
        if point.y > viewport.maxY - band, offset < limit - 1 { return min(limit, offset + cell.height) }
        return nil
    }
}

private struct FolderViewport: ViewModifier {
    let store: LaunchpadStore
    @State private var position = ScrollPosition(edge: .top)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(launchpadSpace)) } action: {
                store.folderGeometry.viewport = $0
            }
            .onAppear {
                store.scrollFolder = { y in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.17)) { position.scrollTo(y: y) }
                }
            }
            .onDisappear {
                guard store.openFolderID == nil else { return }
                store.scrollFolder = nil
                store.folderGeometry = FolderDragGeometry()
            }
    }
}

extension View {
    func folderDragViewport(store: LaunchpadStore) -> some View {
        modifier(FolderViewport(store: store))
    }

    func folderDragGrid(store: LaunchpadStore, columns: Int, cell: CGSize) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(launchpadSpace)) } action: {
            store.folderGeometry.grid = $0
            store.folderGeometry.columns = columns
            store.folderGeometry.cell = cell
        }
        .onChange(of: columns) { _, value in store.folderGeometry.columns = value }
        .onChange(of: cell) { _, value in store.folderGeometry.cell = value }
    }
}
