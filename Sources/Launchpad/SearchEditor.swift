import SwiftUI
import AppKit

/// Keep the native field editor (including its marked text and candidate window)
/// alive while SwiftUI updates the list behind it.
struct SearchEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool

    final class Field: NSTextField {
        var focusChanged: ((Bool) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            (window as? LauncherPanel)?.searchField = self
        }

        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted { focusChanged?(true) }
            return accepted
        }
        override func textDidEndEditing(_ notification: Notification) {
            super.textDidEndEditing(notification)
            focusChanged?(false)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: SearchEditor
        init(_ owner: SearchEditor) { self.owner = owner }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField,
                  (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            owner.text = field.stringValue
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .white
        field.font = .systemFont(ofSize: 14)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.focusChanged = { [weak coordinator = context.coordinator] value in
            if coordinator?.owner.focused != value { coordinator?.owner.focused = value }
        }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.owner = self
        field.setAccessibilityLabel(L("Search"))
        let editor = field.currentEditor() as? NSTextView
        if !focused, editor != nil { field.window?.makeFirstResponder(nil) }
        guard editor?.hasMarkedText() != true else { return }
        if field.stringValue != text {
            field.stringValue = text
            if let editor, editor.string != text { editor.string = text }
        }
    }
}
