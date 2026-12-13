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
    @State private var dragStartIndex: Int = 0
    @State private var dragTargetIndex: Int = 0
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
                dragStartIndex = 0
                dragTargetIndex = 0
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
            .islandReveal(delay: 0.03, offsetX: -8, offsetY: -6, scale: 0.96, duration: 0.24)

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
            .islandReveal(delay: 0.065, offsetY: -6, scale: 0.84, duration: 0.24)

            if !memoManager.items.isEmpty {
                Text(localized("\(memoManager.items.count) 条", "\(memoManager.items.count)"))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.38))
                    .islandReveal(delay: 0.095, offsetX: 6, offsetY: -5, scale: 0.88, duration: 0.23)

                Button {
                    withAnimation(.spring(duration: 0.22, bounce: 0)) {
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
                .islandReveal(delay: 0.12, offsetX: 8, offsetY: -5, scale: 0.74, duration: 0.24)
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
            .islandReveal(delay: 0.06, offsetY: 8, scale: 0.94, duration: 0.24)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Self.cardSpacing) {
                    ForEach(Array(memoManager.items.enumerated()), id: \.element.id) { index, item in
                        let isDragging = draggingMemoID == item.id
                        MemoCard(
                            item: item,
                            isJustCopied: memoManager.copiedBannerItemID == item.id,
                            isDragging: isDragging,
                            isAnyDragging: draggingMemoID != nil,
                            revealDelay: index < 5 ? (0.06 + Double(index) * 0.028) : nil,
                            onEdit: { beginEditing(item) },
                            onCopy: { memoManager.copyToPasteboard(item: item) },
                            onTogglePin: {
                                withAnimation(.spring(duration: 0.22, bounce: 0)) {
                                    memoManager.togglePin(id: item.id)
                                }
                            },
                            onDelete: {
                                withAnimation(.spring(duration: 0.22, bounce: 0)) {
                                    memoManager.delete(id: item.id)
                                }
                            }
                        )
                        .offset(x: memoOffsetX(for: item.id, at: index))
                        .zIndex(isDragging ? 10 : 0)
                        .animation(isDragging ? nil : .spring(duration: 0.22, bounce: 0), value: dragTargetIndex)
                        .simultaneousGesture(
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
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
                .coordinateSpace(name: "memoCardRow")
            }
            .frame(height: 94)
            .padding(.horizontal, -4)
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

    private func memoOffsetX(for itemID: UUID, at index: Int) -> CGFloat {
        guard let draggingMemoID else { return 0 }
        if itemID == draggingMemoID {
            return dragVisualOffset
        }
        if dragStartIndex < dragTargetIndex, index > dragStartIndex, index <= dragTargetIndex {
            return -Self.cardStride
        }
        if dragStartIndex > dragTargetIndex, index >= dragTargetIndex, index < dragStartIndex {
            return Self.cardStride
        }
        return 0
    }

    private func handleMemoDragChanged(itemID: UUID, translationX: CGFloat) {
        let count = memoManager.items.count
        guard count > 1, let startIdx = memoManager.items.firstIndex(where: { $0.id == itemID }) else { return }
        if draggingMemoID != itemID {
            draggingMemoID = itemID
            dragStartIndex = startIdx
            dragTargetIndex = startIdx
            onDragReorderingChanged(true)
        }

        let minOffset = -CGFloat(dragStartIndex) * Self.cardStride
        let maxOffset = CGFloat(count - 1 - dragStartIndex) * Self.cardStride
        let clamped = min(max(translationX, minOffset), maxOffset)
        dragVisualOffset = clamped

        let rawTarget = dragStartIndex + Int((clamped / Self.cardStride).rounded())
        let boundedTarget = min(max(rawTarget, 0), count - 1)
        if boundedTarget != dragTargetIndex {
            dragTargetIndex = boundedTarget
        }
    }

    private func endMemoDrag() {
        guard let itemID = draggingMemoID else { return }
        let items = memoManager.items

        if dragTargetIndex != dragStartIndex, dragTargetIndex < items.count {
            let targetID = items[dragTargetIndex].id
            let residualOffset = dragVisualOffset - CGFloat(dragTargetIndex - dragStartIndex) * Self.cardStride
            var noAnim = Transaction()
            noAnim.disablesAnimations = true
            withTransaction(noAnim) {
                memoManager.move(id: itemID, to: targetID)
                dragStartIndex = dragTargetIndex
                dragVisualOffset = residualOffset
            }
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
                    dragVisualOffset = 0
                    draggingMemoID = nil
                }
                onDragReorderingChanged(false)
            }
            return
        }

        withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
            dragVisualOffset = 0
            draggingMemoID = nil
        }
        onDragReorderingChanged(false)
    }
}

private struct MemoCard: View {
    let item: MemoItem
    let isJustCopied: Bool
    let isDragging: Bool
    let isAnyDragging: Bool
    let revealDelay: Double?
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @State private var revealed: Bool

    init(
        item: MemoItem,
        isJustCopied: Bool,
        isDragging: Bool,
        isAnyDragging: Bool,
        revealDelay: Double?,
        onEdit: @escaping () -> Void,
        onCopy: @escaping () -> Void,
        onTogglePin: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.item = item
        self.isJustCopied = isJustCopied
        self.isDragging = isDragging
        self.isAnyDragging = isAnyDragging
        self.revealDelay = revealDelay
        self.onEdit = onEdit
        self.onCopy = onCopy
        self.onTogglePin = onTogglePin
        self.onDelete = onDelete
        self._revealed = State(initialValue: revealDelay == nil)
    }

    private var activeHover: Bool {
        isHovered && !isAnyDragging
    }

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
                .padding(.trailing, isJustCopied ? 0 : (activeHover ? 58 : (item.isPinned ? 22 : 0)))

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
                    .fill(Color.white.opacity((activeHover || isDragging) ? 0.12 : 0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(
                                isJustCopied
                                    ? Color.green.opacity(0.75)
                                    : (item.isPinned ? Color.yellow.opacity(0.38) : Color.white.opacity((activeHover || isDragging) ? 0.22 : 0.08)),
                                lineWidth: 0.85
                            )
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.08)) {
                    isPressed = true
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(90))
                    isPressed = false
                    onEdit()
                }
            }

            if !isJustCopied && (item.isPinned || activeHover) {
                HStack(spacing: 2) {
                    if activeHover {
                        Button(action: onCopy) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    Button(action: onTogglePin) {
                        Image(systemName: item.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10))
                            .foregroundStyle(item.isPinned ? .yellow : .white.opacity(0.65))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if activeHover {
                        Button(action: onDelete) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 6)
                .padding(.trailing, 7)
            }
        }
        .frame(width: 168, height: 88)
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .animation(nil, value: activeHover)
        .instantHover { hovering in
            isHovered = hovering
        }
        .opacity(revealed ? 1.0 : 0.0)
        .scaleEffect(revealed ? (isDragging ? 1.03 : (isPressed ? 0.96 : (activeHover ? 1.015 : 1.0))) : 0.88)
        .offset(y: revealed ? 0 : 12)
        .animation(.easeOut(duration: 0.06), value: activeHover)
        .shadow(color: isDragging ? .black.opacity(0.45) : .clear, radius: isDragging ? 8 : 0, y: isDragging ? 3 : 0)
        .animation(.spring(duration: 0.20, bounce: 0), value: isDragging)
        .task {
            guard !revealed, let delay = revealDelay else { return }
            let waitNs = UInt64(max(0.016, delay) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: waitNs)
            guard !Task.isCancelled else { return }
            withAnimation(IslandMotion.itemSpring(duration: 0.24)) {
                revealed = true
            }
        }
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
