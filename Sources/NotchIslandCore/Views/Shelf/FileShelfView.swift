import AppKit
import Quartz
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ShelfQuickLookCoordinator: NSObject, QLPreviewPanelDataSource {
    static let shared = ShelfQuickLookCoordinator()
    private var previewURL: URL?

    func present(url: URL) {
        previewURL = url
        guard let panel = QLPreviewPanel.shared() else {
            NSWorkspace.shared.open(url)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        1
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated {
            (previewURL as NSURL?)
        }
    }
}

public struct FileShelfView: View {
    @ObservedObject public var shelfManager: FileShelfManager
    @State private var isDropTargeted = false
    @State private var isAirDropTargeted = false

    public init(shelfManager: FileShelfManager) {
        self.shelfManager = shelfManager
    }

    public var body: some View {
        HStack(spacing: 14) {
            airDropDock
                .islandReveal(delay: 0.035, offsetX: -10, offsetY: -10, scale: 0.88, duration: 0.25)
            shelfContentArea
                .islandReveal(delay: 0.06, offsetX: 8, offsetY: -8, scale: 0.92, duration: 0.25)
        }
        .overlay(alignment: .bottom) {
            if let message = shelfManager.failure {
                Button { shelfManager.failure = nil } label: {
                    Text(message + "  ×").font(.caption).padding(6).background(.regularMaterial, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            await shelfManager.cleanupInvalidItems()
        }
    }

    private var airDropDock: some View {
        Button {
            shelfManager.shareViaAirDrop()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(isAirDropTargeted ? Color.accentColor.opacity(0.28) : Color.white.opacity(0.08))
                        .frame(width: 42, height: 42)
                    Image(systemName: "airplayaudio")
                        .font(.system(size: 18, weight: .semibold))
                        .symbolEffect(.pulse, value: isAirDropTargeted)
                        .foregroundStyle(isAirDropTargeted ? Color.accentColor : .white.opacity(0.88))
                }
                .islandReveal(delay: 0.075, offsetY: -4, scale: 0.74, duration: 0.24)
                Text(localized("隔空投送", "AirDrop"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                if !shelfManager.items.isEmpty {
                    Text(localized("投送 \(shelfManager.items.count) 项", "Send (\(shelfManager.items.count))"))
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.44))
                }
            }
            .frame(width: 108, height: 122)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isAirDropTargeted ? Color.accentColor.opacity(0.14) : Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                isAirDropTargeted ? Color.accentColor.opacity(0.75) : Color.white.opacity(0.1),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(SpringPressButtonStyle())
        .disabled(shelfManager.items.isEmpty)
        .opacity(shelfManager.items.isEmpty ? 0.58 : 1.0)
        .onDrop(of: [.fileURL, .image, .url, .plainText], isTargeted: $isAirDropTargeted) { providers in
            shelfManager.acceptDrop(providers: providers) {
                shelfManager.shareViaAirDrop()
            }
        }
    }

    private var shelfContentArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isDropTargeted ? Color.white.opacity(0.08) : Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isDropTargeted ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.12),
                            style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: shelfManager.items.isEmpty ? [6, 5] : [])
                        )
                )

            if shelfManager.items.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 23))
                        .foregroundStyle(.white.opacity(0.52))
                    Text(localized("拖入文件、图片或文字到刘海暂存", "Drop files, images or text here"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(localized("支持直接拖出到微信 / Finder，或一键隔空投送", "Drag into another app or share with AirDrop"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.38))
                }
                .padding(.horizontal, 12)
            } else {
                VStack(spacing: 5) {
                    HStack {
                        Text(localized("已暂存 \(shelfManager.items.count) 项 · 按住卡片直接拖出", "Shelf (\(shelfManager.items.count)) · Drag a card to another app"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.48))
                        Spacer()
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                shelfManager.clearAll()
                            }
                        } label: {
                            Text(localized("清空", "Clear"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.72))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 6)

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8) {
                            ForEach(Array(shelfManager.items.enumerated()), id: \.element.id) { index, item in
                                ShelfItemCard(
                                    item: item,
                                    shelfManager: shelfManager,
                                    revealDelay: index < 6 ? (0.07 + Double(index) * 0.025) : nil,
                                    onQuickLook: { ShelfQuickLookCoordinator.shared.present(url: item.fileURL) },
                                    onReveal: { shelfManager.revealInFinder(item: item) },
                                    onCopy: { shelfManager.copyToClipboard(item: item) },
                                    onShare: { shelfManager.shareViaAirDrop(items: [item]) },
                                    onRemove: {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                            shelfManager.remove(id: item.id)
                                        }
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                    }
                }
            }
        }
        .frame(height: 122)
        .onDrop(of: [.fileURL, .image, .url, .plainText], isTargeted: $isDropTargeted) { providers in
            shelfManager.acceptDrop(providers: providers)
        }
    }
}

private struct ShelfItemCard: View {
    let item: ShelfItem
    let shelfManager: FileShelfManager
    let revealDelay: Double?
    let onQuickLook: () -> Void
    let onReveal: () -> Void
    let onCopy: () -> Void
    let onShare: () -> Void
    let onRemove: () -> Void

    @State private var thumbnail: NSImage?
    @State private var isHovered = false
    @State private var revealed: Bool

    init(
        item: ShelfItem,
        shelfManager: FileShelfManager,
        revealDelay: Double?,
        onQuickLook: @escaping () -> Void,
        onReveal: @escaping () -> Void,
        onCopy: @escaping () -> Void,
        onShare: @escaping () -> Void,
        onRemove: @escaping () -> Void
    ) {
        self.item = item
        self.shelfManager = shelfManager
        self.revealDelay = revealDelay
        self.onQuickLook = onQuickLook
        self.onReveal = onReveal
        self.onCopy = onCopy
        self.onShare = onShare
        self.onRemove = onRemove
        self._revealed = State(initialValue: revealDelay == nil)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 4) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: fallbackSymbol)
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                }
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text(item.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(item.formattedSize)
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(7)
            .frame(width: 84, height: 86)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.13 : 0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(isHovered ? 0.2 : 0.08), lineWidth: 0.75)
                    )
            )
            .onTapGesture(count: 2) {
                onQuickLook()
            }
            .onDrag {
                NSItemProvider(object: item.fileURL as NSURL)
            }
            .contextMenu {
                Button(localized("快速预览 (Quick Look)", "Quick Look"), action: onQuickLook)
                Button(localized("隔空投送", "AirDrop"), action: onShare)
                Button(localized("在访达中显示", "Show in Finder"), action: onReveal)
                Button(localized("复制文件", "Copy File"), action: onCopy)
                Divider()
                Button(localized("从暂存架移除", "Remove from Shelf"), role: .destructive, action: onRemove)
            }

            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.88), .black.opacity(0.65))
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 84, height: 86)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(nil, value: isHovered)
        .instantHover { hovering in
            isHovered = hovering
        }
        .opacity(revealed ? 1.0 : 0.0)
        .scaleEffect(revealed ? (isHovered ? 1.02 : 1.0) : 0.86)
        .offset(y: revealed ? 0 : 10)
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
            if let fast = shelfManager.cachedThumbnail(for: item) {
                thumbnail = fast
                return
            }
            thumbnail = await shelfManager.loadThumbnail(for: item)
        }
    }

    private var fallbackSymbol: String {
        switch item.kind {
        case .file: return "doc.fill"
        case .image: return "photo.fill"
        case .text: return "doc.text.fill"
        case .link: return "link"
        }
    }
}
