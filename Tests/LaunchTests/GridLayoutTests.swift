import SwiftUI
import Testing
@testable import Launchpad

@Test func classicGridOnLaptopAndDesktop() {
    for size in [CGSize(width: 1280, height: 800), CGSize(width: 2560, height: 1440)] {
        let shape = GridLayout.automaticGrid(size: size, insets: EdgeInsets(top: 32, leading: 0, bottom: 80, trailing: 0))
        #expect(shape.columns == 7)
        #expect(shape.rows == 5)
    }
}

@Test func gridRespectsDockAndOversizedPreferences() {
    let size = CGSize(width: 1024, height: 768)
    let layout = GridLayout(size: size, insets: EdgeInsets(top: 28, leading: 118, bottom: 0, trailing: 0),
        columns: 12, rows: 8, preferredIcon: 128, horizontalSpacing: 100, verticalSpacing: 100, labelSize: 17)
    #expect(layout.gridSize.width <= size.width - 236)
    #expect(layout.iconSize + GridLayout.titleHeight(17) + GridLayout.titleGap <= layout.cell.height)
    #expect(layout.iconSize < layout.cell.width)
}

@Test func customGridUsesRequestedSpacing() {
    let layout = GridLayout(size: CGSize(width: 1440, height: 900), insets: EdgeInsets(), columns: 7, rows: 5,
        preferredIcon: 72, horizontalSpacing: 38, verticalSpacing: 20, labelSize: 13)
    #expect(layout.cell.width == 110)
    #expect(layout.cell.height == 112)
    #expect(layout.gridSize == CGSize(width: 770, height: 560))
}
