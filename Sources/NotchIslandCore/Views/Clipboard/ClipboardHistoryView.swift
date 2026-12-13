import AppKit
import SwiftUI

public struct ClipboardHistoryView: View {
    @ObservedObject public var clipboardManager: ClipboardManager
    public var onSearchFocusChanged: (Bool) -> Void

    @State private var searchText = ""
    @State private var activeFilter: ClipboardFilter = .all
    @State private var isSearchEditing = false

    public init(
        clipboardManager: ClipboardManager,
        onSearchFocusChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.clipboardManager = clipboardManager
        self.onSearchFocusChanged = onSearchFocusChanged
    }

    private var visibleItems: [ClipboardItem] {
        clipboardManager.filteredItems(searchText: searchText, filter: activeFilter)
    }

    public var body: some View {
        VStack(spacing: 8) {
            topToolbar
            contentBody
        }
        .overlay(alignment: .bottom) {
            if let message = clipboardManager.failure {
                Button { clipboardManager.failure = nil } label: {
                    Text(message + "  ×").font(.caption).padding(6).background(.regularMaterial, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onDisappear {
            if isSearchEditing {
                isSearchEditing = false
                onSearchFocusChanged(false)
            }
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(isSearchEditing ? 0.85 : 0.45))

                PanelSafeSearchField(
                    text: $searchText,
                    placeholder: localized("搜索剪贴板…", "Search clipboard…")
                ) { focused in
                    isSearchEditing = focused
                    onSearchFocusChanged(focused)
                }
                .frame(height: 17)

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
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
                            .strokeBorder(Color.white.opacity(isSearchEditing ? 0.36 : 0.1), lineWidth: 0.75)
                    )
            )
            .frame(width: 192)
            .islandReveal(delay: 0.03, offsetX: -8, offsetY: -6, scale: 0.96, duration: 0.24)

            HStack(spacing: 4) {
                ForEach(Array(ClipboardFilter.allCases.enumerated()), id: \.element.id) { idx, filter in
                    Button {
                        withAnimation(.spring(duration: 0.20, bounce: 0)) {
                            activeFilter = filter
                        }
                    } label: {
                        Text(filter.title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(activeFilter == filter ? .black : .white.opacity(0.72))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(activeFilter == filter ? Color.white : Color.white.opacity(0.08))
                            )
                    }
                    .buttonStyle(SpringPressButtonStyle())
                    .islandReveal(delay: 0.05 + Double(idx) * 0.022, offsetY: -6, scale: 0.84, duration: 0.23)
                }
            }

            Spacer(minLength: 4)

            if !clipboardManager.items.isEmpty {
                Text(localized("\(visibleItems.count) 条", "\(visibleItems.count)"))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.38))
                    .islandReveal(delay: 0.11, offsetX: 6, offsetY: -5, scale: 0.88, duration: 0.23)

                Button {
                    withAnimation(.spring(duration: 0.22, bounce: 0)) {
                        clipboardManager.clearUnpinned()
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(SpringPressButtonStyle())
                .islandReveal(delay: 0.13, offsetX: 8, offsetY: -5, scale: 0.74, duration: 0.24)
                .help(localized("清空未置顶记录", "Clear unpinned items"))
            }
        }
        .frame(height: 26)
    }

    @ViewBuilder
    private var contentBody: some View {
        if visibleItems.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.4))
                Text(clipboardManager.items.isEmpty ? localized("复制文本、链接或截图后自动记录在此", "Copied text, links and screenshots appear here") : localized("未找到匹配的剪贴板内容", "No matches"))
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
                LazyHStack(spacing: 10) {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                        ClipboardCard(
                            item: item,
                            clipboardManager: clipboardManager,
                            isJustCopied: clipboardManager.copiedBannerItemID == item.id,
                            revealDelay: index < 5 ? (0.06 + Double(index) * 0.028) : nil,
                            onCopy: { clipboardManager.copyToPasteboard(item: item) },
                            onTogglePin: {
                                withAnimation(.spring(duration: 0.22, bounce: 0)) {
                                    clipboardManager.togglePin(id: item.id)
                                }
                            },
                            onDelete: {
                                withAnimation(.spring(duration: 0.22, bounce: 0)) {
                                    clipboardManager.delete(id: item.id)
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
            }
            .frame(height: 94)
            .padding(.horizontal, -4)
        }
    }
}

private struct ClipboardCard: View {
    let item: ClipboardItem
    let clipboardManager: ClipboardManager
    let isJustCopied: Bool
    let revealDelay: Double?
    let onCopy: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var thumbnail: NSImage?
    @State private var isHovered = false
    @State private var isPressed = false
    @State private var revealed: Bool

    init(
        item: ClipboardItem,
        clipboardManager: ClipboardManager,
        isJustCopied: Bool,
        revealDelay: Double?,
        onCopy: @escaping () -> Void,
        onTogglePin: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.item = item
        self.clipboardManager = clipboardManager
        self.isJustCopied = isJustCopied
        self.revealDelay = revealDelay
        self.onCopy = onCopy
        self.onTogglePin = onTogglePin
        self.onDelete = onDelete
        self._revealed = State(initialValue: revealDelay == nil)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: badgeIcon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(badgeColor)

                    Text(kindLabel)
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
                .padding(.trailing, isJustCopied ? 0 : (isHovered ? 40 : (item.isPinned ? 22 : 0)))

                cardContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                HStack(spacing: 4) {
                    Text(relativeTimeString(from: item.timestamp))
                    if let meta = item.secondaryMetaText {
                        Text("·")
                        Text(meta)
                            .lineLimit(1)
                    }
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
                                    : (item.isPinned ? Color.yellow.opacity(0.35) : Color.white.opacity(isHovered ? 0.22 : 0.08)),
                                lineWidth: 0.85
                            )
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.08)) {
                    isPressed = true
                }
                onCopy()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(110))
                    withAnimation(.easeOut(duration: 0.12)) {
                        isPressed = false
                    }
                }
            }

            if !isJustCopied && (item.isPinned || isHovered) {
                HStack(spacing: 3) {
                    Button(action: onTogglePin) {
                        Image(systemName: item.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10))
                            .foregroundStyle(item.isPinned ? .yellow : .white.opacity(0.65))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if isHovered {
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
        .animation(nil, value: isHovered)
        .instantHover { hovering in
            isHovered = hovering
        }
        .opacity(revealed ? 1.0 : 0.0)
        .scaleEffect(revealed ? (isPressed ? 0.96 : (isHovered ? 1.015 : 1.0)) : 0.88)
        .offset(y: revealed ? 0 : 12)
        .animation(.easeOut(duration: 0.06), value: isHovered)
        .task {
            guard !revealed, let delay = revealDelay else { return }
            let waitNs = UInt64(max(0.016, delay) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: waitNs)
            guard !Task.isCancelled else { return }
            withAnimation(IslandMotion.itemSpring(duration: 0.24)) {
                revealed = true
            }
        }
        .task(id: item.id) {
            guard item.kind == .image else { return }
            if let fast = clipboardManager.cachedThumbnail(for: item) {
                thumbnail = fast
                return
            }
            thumbnail = await clipboardManager.loadThumbnail(for: item)
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch item.kind {
        case .image:
            HStack(spacing: 8) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            Color.white.opacity(0.08)
                            Image(systemName: "photo")
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                Text(item.previewTitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(2)
            }
        case .link:
            Text(item.previewTitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.cyan.opacity(0.92))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        case .text, .file:
            Text(item.previewTitle)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }

    private var badgeIcon: String {
        switch item.kind {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "folder.fill"
        }
    }

    private var badgeColor: Color {
        switch item.kind {
        case .text: return .white.opacity(0.75)
        case .link: return .cyan
        case .image: return .purple
        case .file: return .orange
        }
    }

    private var kindLabel: String {
        switch item.kind {
        case .text: return localized("文本", "Text")
        case .link: return localized("链接", "Link")
        case .image: return localized("图片", "Image")
        case .file: return localized("文件", "File")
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
