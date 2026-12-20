import SwiftUI

/// The visible grid and the drag engine use the same point sizes.
struct FolderLayout {
    let columns: Int
    let rows: Int
    let cell: CGSize
    let width: CGFloat

    init(count: Int, layout: GridLayout) {
        let capacity = max(3, min(6, layout.columns - 1))
        let available = max(1, layout.gridSize.width + 100)
        let widthLimit = min(150, layout.cell.width, available / CGFloat(capacity))
        let height = max(1, min(150, layout.cell.height))
        let rowLimit = min(3, max(1, Int(layout.gridSize.height * 0.72 / height)))
        // Avoid adding a whole page while room for another column remains.
        let ideal = Int(Double(max(1, count)).squareRoot().rounded(.up))
        let needed = (count + rowLimit - 1) / rowLimit
        columns = min(max(1, count), min(capacity, max(3, ideal, needed)))
        rows = min(rowLimit, max(1, (count + columns - 1) / columns))
        cell = CGSize(width: max(1, widthLimit), height: height)
        width = min(max(420, CGFloat(columns) * cell.width + 60), available + 60)
    }
}

/// A single transform keeps the material, title and pages attached during reversal.
struct FolderReveal: ViewModifier, Animatable {
    let origin: CGSize
    let initialScale: CGFloat
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let remaining = 1 - progress
        content
            .scaleEffect(max(0.01, 1 - remaining * (1 - initialScale)))
            .offset(x: origin.width * remaining, y: origin.height * remaining)
            .opacity(min(1, max(0, progress * 2.4)))
    }
}
