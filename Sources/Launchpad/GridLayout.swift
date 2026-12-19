import SwiftUI

/// The measured slot includes its share of spacing, keeping drag and display geometry identical.
struct GridLayout {
    let columns: Int
    let rows: Int
    let iconSize: CGFloat
    let cell: CGSize
    let gridSize: CGSize
    let topInset: CGFloat
    let bottomInset: CGFloat

    static let titleGap: CGFloat = 3
    static func titleHeight(_ fontSize: CGFloat) -> CGFloat { ceil(fontSize * 1.3) }
    @MainActor static var fontSize: CGFloat { CGFloat(Preferences.shared.labelSize) }
    @MainActor static var iconOffset: CGFloat { (titleGap + titleHeight(fontSize)) / 2 }

    private static func area(_ size: CGSize, _ insets: EdgeInsets) -> (width: CGFloat, height: CGFloat, top: CGFloat) {
        let top = insets.top + min(42, size.height * 0.028)
        let margin = max(insets.leading + 12, insets.trailing + 12, size.width * 0.09)
        // Search band, gap above icons, page indicator and Dock.
        return (max(1, size.width - 2 * margin), max(1, size.height - top - 44 - 30 - 48 - insets.bottom), top)
    }

    init(size: CGSize, insets: EdgeInsets, columns: Int, rows: Int, preferredIcon: CGFloat,
         horizontalSpacing: CGFloat, verticalSpacing: CGFloat, labelSize: CGFloat) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
        let area = Self.area(size, insets)
        topInset = area.top
        bottomInset = insets.bottom + 48
        let maxWidth = area.width / CGFloat(self.columns)
        let maxHeight = area.height / CGFloat(self.rows)
        let title = Self.titleGap + Self.titleHeight(labelSize)
        let limit = min(maxWidth - 8, maxHeight - title - 4)
        let desired = preferredIcon > 0 ? preferredIcon : min(128, maxWidth * 0.67, maxHeight * 0.74)
        iconSize = max(1, floor(min(desired, limit)))
        let width = horizontalSpacing > 0 ? iconSize + horizontalSpacing : min(maxWidth, max(180, iconSize * 1.85))
        let height = verticalSpacing > 0 ? iconSize + title + verticalSpacing : maxHeight
        cell = CGSize(width: min(width, maxWidth), height: min(height, maxHeight))
        gridSize = CGSize(width: cell.width * CGFloat(self.columns), height: cell.height * CGFloat(self.rows))
    }

    // Keep page positions stable across standard screens. Only drop slots on compact displays.
    static func automaticGrid(size: CGSize, insets: EdgeInsets) -> (columns: Int, rows: Int) {
        let area = area(size, insets)
        return (max(4, min(7, Int(area.width / 104))), max(3, min(5, Int(area.height / 88))))
    }

    @MainActor static func fittingGrid(size: CGSize, insets: EdgeInsets) -> (columns: Int, rows: Int) {
        let prefs = Preferences.shared
        return prefs.autoGrid ? automaticGrid(size: size, insets: insets) : (prefs.columns, prefs.rows)
    }
}
