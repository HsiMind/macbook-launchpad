import SwiftUI
import Testing
@testable import Launchpad

@MainActor @Test func nativeSearchAcceptsCommittedText() throws {
    _ = NSApplication.shared
    var query = ""
    var focused = false
    let input = SearchEditor(text: Binding(get: { query }, set: { query = $0 }),
                             focused: Binding(get: { focused }, set: { focused = $0 }))
    let panel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 40),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    defer { panel.close() }
    let host = NSHostingView(rootView: input)
    panel.contentView = host
    host.layoutSubtreeIfNeeded()
    let field = try #require(panel.searchField)
    #expect(panel.makeFirstResponder(field))
    let editor = try #require(field.currentEditor() as? NSTextView)
    let insertion = NSRange(location: NSNotFound, length: 0)
    editor.setMarkedText("wei", selectedRange: NSRange(location: 3, length: 0), replacementRange: insertion)
    #expect(editor.hasMarkedText())
    #expect(query.isEmpty)
    editor.insertText("微", replacementRange: insertion)
    editor.insertText("xin", replacementRange: insertion)
    #expect(query == "微xin")
    #expect(focused)
}
