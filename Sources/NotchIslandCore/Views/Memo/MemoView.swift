import AppKit
import SwiftUI

public struct MemoView: View {
    private static let cardWidth: CGFloat = 168
    private static let cardSpacing: CGFloat = 10
    private static let cardStride: CGFloat = cardWidth + cardSpacing

    @ObservedObject public var memoManager: MemoManager
    public var onFocusChanged: (Bool) -> Void
    public var onDragReorderingChanged: (Bool) -> Void

    @State private var draftText = ""
    @State private var isDraftFocused = false
    @State private var editingMemoID: UUID?
    @State private var editingText = ""
    @State private var isEditorFocused = false
    @State private var draggingMemoID: UUID?
    @State private var dragStartIndex: Int?
    @State private var dragVisualOffset: CGFloat = 0

    public init(
        memoManager: MemoManager,
        onFocusChanged: @escaping (Bool) -> Void = { _ in },
        onDragReorderingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.memoManager = memoManager
        self.onFocusChanged = onFocusChanged
        self.onDragReorderingChanged = onDragReorderingChanged
    }

    private var editingItem: MemoItem? {
        guard let editingMemoID else { return nil }
        return memoManager.items.first { $0.id == editingMemoID }
    }

    public var body: some View {
        VStack(spacing: 8) {
            if let item = editingItem {
                editorHeader(for: item)
                editorBody
            } else {
                listToolbar
                listBody
            }
        }
        .overlay(alignment: .bottom) {
            if let message = memoManager.failure {
                Button { memoManager.failure = nil } label: {
                    Text(message + "  ×")
                        .font(.caption)
                        .padding(6)
                        .background(.regularMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onDisappear {
            commitActiveEdit()
            if draggingMemoID != nil {
                draggingMemoID = nil
                dragStartIndex = nil
                dragVisualOffset = 0
                onDragReorderingChanged(false)
            }
            if isDraftFocused || isEditorFocused {
                isDraftFocused = false
                isEditorFocused = false
                onFocusChanged(false)
            }
        }
    }

    private var listToolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "note.text.badge.plus")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(isDraftFocused ? 0.85 : 0.45))

                PanelSafeSearchField(
                    text: $draftText,
                    placeholder: localized("记一条备忘，回车保存…", "Quick memo, press Return…"),
                    onFocusChanged: { focused in
                        isDraftFocused = focused
                        onFocusChanged(focused)
                    },
                    onSubmit: submitDraft
                )
                .frame(height: 17)

                if !draftText.isEmpty {
                    Button {
                        draftText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.08))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(isDraftFocused ? 0.36 : 0.1), lineWidth: 0.75)
                    )
            )
            .frame(maxWidth: .infinity)

            Button(action: submitDraft) {
                HStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                    Text(localized("添加", "Add"))
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(canSubmitDraft ? Color.black : Color.white.opacity(0.45))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(canSubmitDraft ? Color.white : Color.white.opacity(0.08))
                )
            }
            .buttonStyle(SpringPressButtonStyle())
            .disabled(!canSubmitDraft)

            if !memoManager.items.isEmpty {
                Text(localized("\(memoManager.items.count) 条", "\(memoManager.items.count)"))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.38))

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        memoManager.clearUnpinned()
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(SpringPressButtonStyle())
                .help(localized("清空未置顶备忘", "Clear unpinned memos"))
            }
        }
        .frame(height: 26)
    }

    @ViewBuilder
    private var listBody: some View {
        if memoManager.items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "note.text")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.4))
                Text(localized("在上方输入内容并回车，随手记录待办与灵感", "Type above and press Return to jot down quick notes"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 92)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                    )
            )
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Self.cardSpacing) {
                    ForEach(memoManager.items) { item in
                        let isDragging = draggingMemoID == item.id
                        MemoCard(
                            item: item,
                            isJustCopied: memoManager.copiedBannerItemID == item.id,
                            isDragging: isDragging,
                            onEdit: { beginEditing(item) },
                            onCopy: { memoManager.copyToPasteboard(item: item) },
                            onTogglePin: {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    memoManager.togglePin(id: item.id)
                                }
                            },
                            onDelete: {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    memoManager.delete(id: item.id)
                                }
                            }
                        )
                        .offset(x: isDragging ? dragVisualOffset : 0)
                        .zIndex(isDragging ? 10 : 0)
                        .gesture(
                            DragGesture(minimumDistance: 6, coordinateSpace: .named("memoCardRow"))
                                .onChanged { value in
                                    handleMemoDragChanged(itemID: item.id, translationX: value.translation.width)
                                }
                                .onEnded { _ in
                                    endMemoDrag()
                                }
                        )
                    }
                }
                .coordinateSpace(name: "memoCardRow")
                .padding(.vertical, 2)
            }
            .frame(height: 92)
        }
    }

    private func editorHeader(for item: MemoItem) -> some View {
        HStack(spacing: 8) {
            Button {
                finishEditing()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .bold))
                    Text(localized("完成", "Done"))
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white))
            }
            .buttonStyle(SpringPressButtonStyle())

            Text(localized("正在编辑备忘 · Esc 退出", "Editing memo · Esc to finish"))
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.45))

            Spacer()

            Button {
                commitActiveEdit()
                if let latest = memoManager.items.first(where: { $0.id == item.id }) {
                    memoManager.copyToPasteboard(item: latest)
                }
            } label: {
                Image(systemName: memoManager.copiedBannerItemID == item.id ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(memoManager.copiedBannerItemID == item.id ? .green : .white.opacity(0.7))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(SpringPressButtonStyle())
            .help(localized("复制内容", "Copy"))

            Button {
                memoManager.togglePin(id: item.id)
            } label: {
                Image(systemName: item.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(item.isPinned ? .yellow : .white.opacity(0.68))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(item.isPinned ? 0.16 : 0.08)))
            }
            .buttonStyle(SpringPressButtonStyle())
            .help(item.isPinned ? localized("取消置顶", "Unpin") : localized("置顶备忘", "Pin"))

            Button {
                let id = item.id
                editingMemoID = nil
                editingText = ""
                isEditorFocused = false
                onFocusChanged(false)
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                    memoManager.delete(id: id)
                }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(SpringPressButtonStyle())
            .help(localized("删除备忘", "Delete"))
        }
        .frame(height: 26)
    }

    private var editorBody: some View {
        PanelSafeTextEditor(
            text: $editingText,
            autoFocus: true,
            onFocusChanged: { focused in
                isEditorFocused = focused
                onFocusChanged(focused)
            },
            onCancel: {
                finishEditing()
            }
        )
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .frame(height: 92)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.white.opacity(isEditorFocused ? 0.34 : 0.14), lineWidth: 0.85)
                )
        )
    }

    private var canSubmitDraft: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitDraft() {
        let text = draftText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            _ = memoManager.add(text)
        }
        draftText = ""
    }

    private func beginEditing(_ item: MemoItem) {
        isDraftFocused = false
        editingMemoID = item.id
        editingText = item.content
    }

    private func commitActiveEdit() {
        guard let id = editingMemoID else { return }
        memoManager.update(id: id, content: editingText)
    }

    private func finishEditing() {
        commitActiveEdit()
        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
            editingMemoID = nil
            editingText = ""
        }
        isEditorFocused = false
        onFocusChanged(false)
    }

    private func handleMemoDragChanged(itemID: UUID, translationX: CGFloat) {
        guard let currentIndex = memoManager.items.firstIndex(where: { $0.id == itemID }) else { return }
        if draggingMemoID != itemID {
            draggingMemoID = itemID
            dragStartIndex = currentIndex
            onDragReorderingChanged(true)
        }
        guard let startIndex = dragStartIndex else { return }

        var index = currentIndex
        var offset = translationX - CGFloat(index - startIndex) * Self.cardStride
        let threshold = Self.cardStride * 0.5

        if offset > threshold, index + 1 < memoManager.items.count {
            let targetID = memoManager.items[index + 1].id
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                memoManager.move(id: itemID, to: targetID)
            }
            index += 1
            offset = translationX - CGFloat(index - startIndex) * Self.cardStride
        } else if offset < -threshold, index - 1 >= 0 {
            let targetID = memoManager.items[index - 1].id
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                memoManager.move(id: itemID, to: targetID)
            }
            index -= 1
            offset = translationX - CGFloat(index - startIndex) * Self.cardStride
        }

        dragVisualOffset = offset
    }

    private func endMemoDrag() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
            dragVisualOffset = 0
            draggingMemoID = nil
        }
        dragStartIndex = nil
        onDragReorderingChanged(false)
    }
}

private struct MemoCard: View {
    let item: MemoItem
    let isJustCopied: Bool
    let isDragging: Bool
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: item.isPinned ? "pin.fill" : "note.text")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(item.isPinned ? Color.yellow : Color.orange.opacity(0.9))

                    Text(localized("备忘", "Memo"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))

                    Spacer(minLength: 2)

                    if isJustCopied {
                        Text(localized("已复制 ✓", "Copied ✓"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.green)
                            .transition(.opacity.combined(with: .scale))
                    }
                }
                .padding(.trailing, (item.isPinned || isHovered) && !isJustCopied ? 52 : 0)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.previewTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(item.previewBody == nil ? 2 : 1)

                    if let body = item.previewBody {
                        Text(body)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                HStack(spacing: 4) {
                    Text(relativeTimeString(from: item.updatedAt))
                    Text("·")
                    Text(item.characterCountText)
                        .lineLimit(1)
                }
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.36))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(width: 168, height: 88)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.12 : 0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(
                                isJustCopied
                                    ? Color.green.opacity(0.75)
                                    : (item.isPinned ? Color.yellow.opacity(0.38) : Color.white.opacity(isHovered ? 0.22 : 0.08)),
                                lineWidth: 0.85
                            )
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .onTapGesture {
                withAnimation(.spring(response: 0.18, dampingFraction: 0.65)) {
                    isPressed = true
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(90))
                    isPressed = false
                    onEdit()
                }
            }

            if !isJustCopied && (item.isPinned || isHovered) {
                HStack(spacing: 2) {
                    if isHovered {
                        Button(action: onCopy) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(localized("复制", "Copy"))
                    }

                    Button(action: onTogglePin) {
                        Image(systemName: item.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10))
                            .foregroundStyle(item.isPinned ? .yellow : .white.opacity(0.65))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(item.isPinned ? localized("取消置顶", "Unpin") : localized("置顶", "Pin"))

                    if isHovered {
                        Button(action: onDelete) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(localized("删除", "Delete"))
                    }
                }
                .padding(.top, 6)
                .padding(.trailing, 7)
            }
        }
        .scaleEffect(isDragging ? 1.03 : (isPressed ? 0.95 : 1.0))
        .shadow(color: isDragging ? .black.opacity(0.45) : .clear, radius: isDragging ? 10 : 0, y: isDragging ? 4 : 0)
        .animation(.spring(response: 0.22, dampingFraction: 0.84), value: isDragging)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        .help(localized("点击编辑，按住拖动可调整顺序", "Click to edit, drag to reorder"))
    }

    private func relativeTimeString(from date: Date) -> String {
        let delta = max(0, Int(Date().timeIntervalSince(date)))
        if delta < 10 { return localized("刚刚", "Just now") }
        if delta < 60 { return localized("\(delta)秒前", "\(delta)s ago") }
        if delta < 3600 { return localized("\(delta / 60)分钟前", "\(delta / 60)m ago") }
        if delta < 86400 { return localized("\(delta / 3600)小时前", "\(delta / 3600)h ago") }
        return localized("\(delta / 86400)天前", "\(delta / 86400)d ago")
    }
}
