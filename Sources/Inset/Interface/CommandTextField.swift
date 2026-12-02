import AppKit
import SwiftUI

/// A single-line text field with the keyboard handling search fields need:
/// ↑/↓ to move through suggestions, Return (with modifiers), Escape, focus
/// requests and inline completion (the completed part is selected, so typing
/// replaces it and Delete removes it).
struct CommandTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var font: NSFont
    var textColor: NSColor
    var placeholderColor: NSColor
    var alignment: NSTextAlignment = .left
    /// Bump to take keyboard focus (and select everything).
    var focusRequest: Int = 0
    /// Text shown while not editing (e.g. the compact page address).
    var displayText: String? = nil
    /// Text placed in the field when editing starts (e.g. the full URL).
    var editingText: String? = nil
    var inlineCompletion: ((String) -> String?)? = nil
    var onMove: (Int) -> Bool = { _ in false }
    var onSubmit: (NSEvent.ModifierFlags) -> Void = { _ in }
    var onCancel: () -> Bool = { false }
    var onFocusChange: (Bool) -> Void = { _ in }
    var onTab: () -> Bool = { false }
    /// Called only for edits the user makes (not for programmatic text changes).
    var onUserEdit: (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusAwareTextField {
        let field = FocusAwareTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.usesSingleLineMode = true
        field.delegate = context.coordinator
        field.onFocus = { [weak coordinator = context.coordinator] in coordinator?.didFocus() }
        context.coordinator.field = field
        context.coordinator.lastFocusRequest = focusRequest
        apply(to: field)
        field.stringValue = displayText ?? text
        return field
    }

    func updateNSView(_ field: FocusAwareTextField, context: Context) {
        let c = context.coordinator
        c.parent = self
        apply(to: field)
        if c.isEditing {
            if c.typed != text && field.stringValue != text {
                // Text changed programmatically (e.g. a suggestion was chosen).
                c.typed = text
                field.stringValue = text
            }
        } else {
            let shown = displayText ?? text
            if field.stringValue != shown { field.stringValue = shown }
        }
        if c.lastFocusRequest != focusRequest {
            c.lastFocusRequest = focusRequest
            Task { @MainActor in
                guard let window = field.window else { return }
                window.makeFirstResponder(field)
                field.currentEditor()?.selectAll(nil)
            }
        }
    }

    private func apply(to field: NSTextField) {
        if field.font != font { field.font = font }
        if field.textColor != textColor { field.textColor = textColor }
        if field.alignment != alignment { field.alignment = alignment }
        let ph = NSAttributedString(string: placeholder, attributes: [.foregroundColor: placeholderColor, .font: font])
        if field.placeholderAttributedString != ph {
            field.placeholderAttributedString = ph
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: CommandTextField
        weak var field: FocusAwareTextField?
        var isEditing = false
        var typed = ""
        var lastFocusRequest = 0

        init(_ parent: CommandTextField) {
            self.parent = parent
        }

        func didFocus() {
            isEditing = true
            if let editing = parent.editingText {
                field?.stringValue = editing
                typed = editing
                if parent.text != editing { parent.text = editing }
            } else {
                typed = parent.text
                field?.stringValue = parent.text
            }
            parent.onFocusChange(true)
            Task { @MainActor [weak self] in self?.field?.currentEditor()?.selectAll(nil) }
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field, let editor = field.currentEditor() else { return }
            let value = field.stringValue
            let wasDeletion = value.count < typed.count
            typed = value
            parent.text = value
            parent.onUserEdit(value)
            guard !wasDeletion, let complete = parent.inlineCompletion,
                  editor.selectedRange.location == (value as NSString).length,
                  let suffix = complete(value), !suffix.isEmpty else { return }
            let full = value + suffix
            field.stringValue = full
            let start = (value as NSString).length
            editor.selectedRange = NSRange(location: start, length: (suffix as NSString).length)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            isEditing = false
            parent.onFocusChange(false)
            if let display = parent.displayText { field?.stringValue = display }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): return parent.onMove(1)
            case #selector(NSResponder.moveUp(_:)): return parent.onMove(-1)
            case #selector(NSResponder.insertNewline(_:)):
                // Accept the inline completion as typed text.
                parent.text = field?.stringValue ?? parent.text
                typed = parent.text
                parent.onSubmit(NSApp.currentEvent?.modifierFlags ?? [])
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                return parent.onCancel()
            case #selector(NSResponder.insertTab(_:)):
                return parent.onTab()
            case #selector(NSResponder.moveRight(_:)), #selector(NSResponder.moveToEndOfLine(_:)):
                // Right arrow accepts an inline completion.
                if let field, textView.selectedRange.length > 0,
                   textView.selectedRange.location + textView.selectedRange.length == (field.stringValue as NSString).length {
                    typed = field.stringValue
                    parent.text = typed
                }
                return false
            default:
                return false
            }
        }
    }
}

final class FocusAwareTextField: NSTextField {
    var onFocus: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocus?() }
        return ok
    }
}
