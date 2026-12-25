import AppKit
import QuartzCore
import Testing
@testable import Launchpad

// Exercise the real full-screen panel only when explicitly requested.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["LAUNCH_CHECK_PANEL"] == "1"))
func panelGridResizesAndSettles() async throws {
    _ = NSApplication.shared
    let launcher = LauncherController(store: LaunchpadStore(persistsLayout: false))
    launcher.show()
    defer { launcher.hide() }
    try await Task.sleep(for: .milliseconds(600))
    let panel = try #require(NSApp.windows.compactMap { $0 as? LauncherPanel }.first(where: { $0.isVisible }))
    let root = try #require(panel.contentView)
    let grid = try #require(root.subviews.last)
    #expect(root.bounds.width > 300)
    #expect(root.subviews.first?.frame == root.bounds)
    #expect(grid.frame == root.bounds)
    #expect(grid.subviews.first?.frame == grid.bounds)
    let layer = try #require(grid.layer)
    #expect(CATransform3DIsIdentity(layer.sublayerTransform))
    #expect(panel.alphaValue == 1)
    launcher.hide()
    try await Task.sleep(for: .milliseconds(450))
    #expect(!panel.isVisible)
}
