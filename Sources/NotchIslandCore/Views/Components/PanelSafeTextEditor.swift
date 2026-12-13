import AppKit
import SwiftUI

/// 专为 `.nonactivatingPanel` 悬浮面板设计的原生多行文本编辑器。
/// 仅在用户点击或主动请求焦点时才让面板成为 Key Window，避免非激活面板中的 SwiftUI 焦点死锁。
public struct PanelSafeTextEditor: NSViewRepresentable {
    @Binding public var text: String
    public var autoFocus: Bool
    public var onFocusChanged: (Bool) -> Void
    public var onCancel: () -> Void

    public init(
        text: Binding<String>,
        autoFocus: Bool = false,
        onFocusChanged: @escaping (Bool) -> Void = { _ in },
        onCancel: @escaping () -> Void = {}
    ) {
        self._text = text
        self.autoFocus = autoFocus
        self.onFocusChanged = onFocusChanged
        self.onCancel = onCancel
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = ClickablePanelTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 11.5, weight: .regular)
        textView.textColor = .white
        textView.insertionPointColor = .white
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        textView.onRequestFocus = { [weak coordinator = context.coordinator] in
            coordinator?.activateFocusIfNeeded()
        }
        textView.onCancelKey = { [weak coordinator = context.coordinator] in
            coordinator?.handleCancel()
        }

        scrollView.documentView = textView

        if autoFocus {
            DispatchQueue.main.async {
                if let panel = textView.window as? NotchPanel {
                    panel.allowBecomingKey = true
                    panel.makeKey()
                }
                textView.window?.makeFirstResponder(textView)
                context.coordinator.activateFocusIfNeeded()
            }
        }

        return scrollView
    }

    public func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = nsView.documentView as? ClickablePanelTextView else { return }
        if textView.string != text {
            let selected = textView.selectedRanges
            textView.string = text
            textView.selectedRanges = selected
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PanelSafeTextEditor

        init(parent: PanelSafeTextEditor) {
            self.parent = parent
        }

        func activateFocusIfNeeded() {
            parent.onFocusChanged(true)
        }

        func handleCancel() {
            parent.onFocusChanged(false)
            parent.onCancel()
        }

        public func textDidBeginEditing(_ notification: Notification) {
            parent.onFocusChanged(true)
        }

        public func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            let value = textView.string
            if parent.text != value {
                parent.text = value
            }
        }

        public func textDidEndEditing(_ notification: Notification) {
            parent.onFocusChanged(false)
        }
    }
}

public final class ClickablePanelTextView: NSTextView {
    var onRequestFocus: (() -> Void)?
    var onCancelKey: (() -> Void)?

    public override func mouseDown(with event: NSEvent) {
        onRequestFocus?()
        if let panel = window as? NotchPanel {
            panel.allowBecomingKey = true
            panel.makeKey()
        }
        super.mouseDown(with: event)
    }

    public override func cancelOperation(_ sender: Any?) {
        window?.makeFirstResponder(nil)
        onCancelKey?()
    }
}
