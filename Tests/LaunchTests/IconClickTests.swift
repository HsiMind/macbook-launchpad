import SwiftUI
import Testing
@testable import Launchpad

@MainActor @Test func iconReceivesSingleClick() async throws {
    _ = NSApplication.shared
    let store = LaunchpadStore(persistsLayout: false)
    let app = try #require(store.apps.values.first)
    var taps = 0
    let cell = AppCell(app: app, iconSize: 90)
        .frame(width: 160, height: 140)
        .contentShape(Rectangle())
        .onTapGesture { taps += 1 }
        .modifier(IconHold(store: store))
        .arrangeGesture(store, id: app.id, source: .grid, iconSize: 90)
        .contextMenu { Text("Open") }
    let panel = LauncherPanel(contentRect: NSRect(x: -3000, y: -3000, width: 160, height: 140),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    defer { panel.close() }
    panel.contentView = NSHostingView(rootView: cell)
    panel.makeKeyAndOrderFront(nil)
    panel.contentView?.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(80))
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: 80, y: 80),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        NSApp.sendEvent(event)
        try await Task.sleep(for: .milliseconds(60))
    }
    #expect(taps == 1)
    #expect(store.drag == nil)
    #expect(!store.isEditing)
}

// Explicit local smoke test only. Normal test runs never open external apps.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["LAUNCH_CHECK_CALCULATOR"] == "1"))
func realCalculatorClick() async throws {
    _ = NSApplication.shared
    let store = LaunchpadStore(persistsLayout: false)
    let app = try #require(store.apps.values.first { $0.bundleID?.lowercased() == "com.apple.calculator" })
    store.showLayout([.app(app.id)])
    var requests = 0
    store.didLaunch = { _ in requests += 1 }
    let size = CGSize(width: 1400, height: 900)
    let grid = GridLayout(size: size, insets: EdgeInsets(), columns: 7, rows: 5, preferredIcon: 90,
                          horizontalSpacing: 0, verticalSpacing: 0, labelSize: 13)
    let page = PageView(store: store, page: 0, entries: store.entries, layout: grid)
        .frame(width: grid.gridSize.width, height: grid.gridSize.height)
    let panel = LauncherPanel(contentRect: NSRect(origin: CGPoint(x: -3000, y: -3000), size: grid.gridSize),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    defer { panel.close() }
    panel.contentView = NSHostingView(rootView: page)
    panel.makeKeyAndOrderFront(nil)
    panel.contentView?.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(150))
    let point = CGPoint(x: grid.cell.width / 2, y: grid.gridSize.height - grid.cell.height / 2 + 10)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(NSEvent.mouseEvent(with: type, location: point,
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        NSApp.sendEvent(event)
        try await Task.sleep(for: .milliseconds(60))
    }
    #expect(requests == 1)
    try await Task.sleep(for: .seconds(2))
    let bundle = try #require(app.bundleID)
    #expect(!NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty)
}
