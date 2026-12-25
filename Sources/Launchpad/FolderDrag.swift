import SwiftUI

/// Page-local geometry never shifts with the animated page strip.
struct FolderDragGeometry {
    var viewport = CGRect.zero
    var cell = CGSize.zero
    var columns = 0
    var rows = 0

    func slot(at point: CGPoint, count: Int, page: Int = 0) -> (index: Int, rect: CGRect)? {
        let capacity = columns * rows
        let start = page * capacity
        guard page >= 0, count > start, columns > 0, rows > 0, cell.width > 0, cell.height > 0,
              viewport.insetBy(dx: -30, dy: 0).contains(point) else { return nil }
        let left = viewport.midX - CGFloat(columns) * cell.width / 2
        let col = min(columns - 1, max(0, Int((point.x - left) / cell.width)))
        let row = min(rows - 1, max(0, Int((point.y - viewport.minY) / cell.height)))
        let local = min(count - start - 1, row * columns + col)
        return (start + local, frame(local: local))
    }

    func frame(local: Int) -> CGRect {
        guard columns > 0, rows > 0, local >= 0, local < columns * rows, !viewport.isEmpty else { return .zero }
        let left = viewport.midX - CGFloat(columns) * cell.width / 2
        return CGRect(x: left + CGFloat(local % columns) * cell.width,
                      y: viewport.minY + CGFloat(local / columns) * cell.height,
                      width: cell.width, height: cell.height)
    }

    func edge(at point: CGPoint, page: Int, count: Int) -> Int {
        guard viewport.insetBy(dx: -30, dy: 0).contains(point) else { return 0 }
        let band = min(26, cell.width * 0.18)
        if point.x < viewport.minX + band && page > 0 { return -1 }
        if point.x > viewport.maxX - band && page + 1 < count { return 1 }
        return 0
    }
}

@MainActor @Observable
final class FolderPager {
    private(set) var page = 0
    private(set) var offset: CGFloat = 0
    private(set) var count = 1
    private var width: CGFloat = 0
    private let input = PageInput()

    func configure(count: Int, width: CGFloat) {
        cancelMotion()
        self.count = max(1, count)
        self.width = width
        page = min(page, self.count - 1)
    }

    func reset() {
        configure(count: 1, width: 0)
    }

    func cancelMotion() {
        input.cancel()
        offset = 0
    }

    func step(_ delta: Int) {
        let next = min(count - 1, max(0, page + delta))
        withAnimation(PageInput.animation(from: page, to: next)) {
            cancelMotion()
            page = next
        }
    }

    func handleScroll(_ event: NSEvent) -> Bool {
        input.handle(event, width: width, page: page, count: count,
                     update: { offset = $0 }, finish: { [weak self] in self?.step($0) })
    }
}

/// Read the continuously changing offset outside the icon grid.
private struct FolderSwipeOffset: ViewModifier {
    let pager: FolderPager
    func body(content: Content) -> some View {
        content.offset(x: pager.offset)
    }
}

struct FolderPages<Content: View>: View {
    let store: LaunchpadStore
    let pager: FolderPager
    let folder: Folder
    let columns: Int
    let rows: Int
    let cell: CGSize
    @ViewBuilder let content: (String) -> Content
    @State private var neighborsReady = false

    var body: some View {
        let capacity = max(1, columns * rows)
        let count = max(1, (folder.apps.count + capacity - 1) / capacity)
        let page = min(pager.page, count - 1)
        // Defer offscreen cells until the first panel layout has completed.
        // An immediate swipe or drag always gets both neighboring pages.
        let radius = neighborsReady || pager.offset != 0 || store.drag != nil ? 1 : 0
        let width = cell.width * CGFloat(columns)
        let height = cell.height * CGFloat(rows)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                ForEach(max(0, page - radius)...min(count - 1, page + radius), id: \.self) { index in
                    let start = index * capacity
                    let end = min(folder.apps.count, start + capacity)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell.width), spacing: 0), count: columns), spacing: 0) {
                        ForEach(folder.apps[start..<end], id: \.self) { path in content(path) }
                    }
                    .frame(width: width, height: height, alignment: .top)
                    .allowsHitTesting(index == page)
                    .accessibilityHidden(index != page)
                    .offset(x: CGFloat(index - page) * width)
                    .transition(.identity)
                }
            }
            .frame(width: width, height: height)
            .modifier(FolderSwipeOffset(pager: pager))
            .clipped()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(launchpadSpace)) } action: { frame in
                guard store.openFolderID == folder.id, store.folderPager === pager else { return }
                store.folderGeometry.viewport = frame
            }
            if count > 1 {
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { target in
                        Button { pager.step(target - page) } label: {
                            Circle().fill(.white.opacity(target == page ? 0.94 : 0.34))
                                .frame(width: 6, height: 6)
                                .frame(width: min(19, width / CGFloat(count)), height: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(target + 1) / \(count)")
                        .accessibilityAddTraits(target == page ? .isSelected : [])
                    }
                }
            }
        }
        .task(id: count) {
            guard count > 1 else { return }
            try? await Task.sleep(for: .milliseconds(50))
            if !Task.isCancelled { neighborsReady = true }
        }
        .onChange(of: [CGFloat(count), CGFloat(columns), CGFloat(rows), cell.width, cell.height], initial: true) {
            configurePages(count: count, width: width)
        }
        .onDisappear {
            guard store.folderPager === pager else { return }
            pager.reset()
            store.folderGeometry = FolderDragGeometry()
        }
    }

    private func configurePages(count: Int, width: CGFloat) {
        guard store.openFolderID == folder.id, store.folderPager === pager else { return }
        store.folderGeometry.columns = columns
        store.folderGeometry.rows = rows
        store.folderGeometry.cell = cell
        pager.configure(count: count, width: width)
        if store.pendingFolderReveal == folder.id {
            store.pendingFolderReveal = nil
            pager.step(count - 1 - pager.page)
        }
    }
}
