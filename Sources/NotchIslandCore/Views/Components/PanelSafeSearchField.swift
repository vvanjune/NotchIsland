import AppKit
import SwiftUI

/// 专为 `.nonactivatingPanel` 悬浮面板设计的原生单行搜索输入框。
/// 完全绕开 SwiftUI `TextField` + `@FocusState` 在非激活面板挂载时的 FocusEngine 递归死锁问题，
/// 仅在用户真实鼠标点击输入框时才请求面板成为 Key Window 接收键盘与输入法输入。
public struct PanelSafeSearchField: NSViewRepresentable {
    @Binding public var text: String
    public let placeholder: String
    public var onFocusChanged: (Bool) -> Void
    public var onSubmit: (() -> Void)?

    public init(
        text: Binding<String>,
        placeholder: String,
        onFocusChanged: @escaping (Bool) -> Void = { _ in },
        onSubmit: (() -> Void)? = nil
    ) {
        self._text = text
        self.placeholder = placeholder
        self.onFocusChanged = onFocusChanged
        self.onSubmit = onSubmit
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> ClickablePanelTextField {
        let field = ClickablePanelTextField(frame: .zero)
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.isBezeled = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.maximumNumberOfLines = 1
        field.lineBreakMode = .byTruncatingTail
        field.font = .systemFont(ofSize: 11.5, weight: .regular)
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: NSColor(white: 1.0, alpha: 0.38),
                .font: NSFont.systemFont(ofSize: 11.5, weight: .regular)
            ]
        )
        field.onRequestFocus = { [weak coordinator = context.coordinator] in
            coordinator?.activateFocusIfNeeded()
        }
        return field
    }

    public func updateNSView(_ nsView: ClickablePanelTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PanelSafeSearchField
        private weak var attachedField: ClickablePanelTextField?

        init(parent: PanelSafeSearchField) {
            self.parent = parent
        }

        func activateFocusIfNeeded() {
            parent.onFocusChanged(true)
        }

        public func controlTextDidBeginEditing(_ obj: Notification) {
            parent.onFocusChanged(true)
        }

        public func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let value = field.stringValue
            if parent.text != value {
                parent.text = value
            }
        }

        public func controlTextDidEndEditing(_ obj: Notification) {
            parent.onFocusChanged(false)
        }

        public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)), let onSubmit = parent.onSubmit {
                onSubmit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if !control.stringValue.isEmpty {
                    control.stringValue = ""
                    parent.text = ""
                } else {
                    control.window?.makeFirstResponder(nil)
                    parent.onFocusChanged(false)
                }
                return true
            }
            return false
        }
    }
}

public final class ClickablePanelTextField: NSTextField {
    var onRequestFocus: (() -> Void)?

    public override func mouseDown(with event: NSEvent) {
        onRequestFocus?()
        if let panel = window as? NotchPanel {
            panel.allowBecomingKey = true
            panel.makeKey()
        }
        super.mouseDown(with: event)
    }
}
