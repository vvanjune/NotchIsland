import SwiftUI

public struct MusicExpandedView: View {
    @ObservedObject public var engine: UnifiedMediaEngine
    @ObservedObject public var settings: AppSettings
    public let albumArtNamespace: Namespace.ID

    @State private var showVolumeSlider = false
    @State private var volumeDraft: Double = 0.5
    @State private var isDraggingVolume = false

    public init(
        engine: UnifiedMediaEngine,
        settings: AppSettings,
        albumArtNamespace: Namespace.ID
    ) {
        self.engine = engine
        self.settings = settings
        self.albumArtNamespace = albumArtNamespace
    }

    private var tintColor: Color {
        settings.artworkTinting ? engine.accentColor : .white
    }

    public var body: some View {
        if !engine.snapshot.hasMeaningfulTrack {
            emptyStateView
        } else {
            HStack(alignment: .top, spacing: 18) {
                albumArtworkBlock
                controlsColumn
                    .frame(height: Self.artworkSide)
            }
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .onAppear {
                volumeDraft = engine.snapshot.volume
            }
            .onChange(of: engine.snapshot.volume) { _, newValue in
                if !isDraggingVolume {
                    volumeDraft = newValue
                }
            }
        }
    }

    private static let artworkSide: CGFloat = 118

    private var emptyStateView: some View {
        HStack(alignment: .center, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                    )
                Image(systemName: "music.quarternote.3")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .frame(width: Self.artworkSide, height: Self.artworkSide)
            .islandReveal(delay: 0.04, offsetX: -8, offsetY: -12, scale: 0.84, duration: 0.26)

            VStack(alignment: .leading, spacing: 6) {
                Text(localized("暂无正在播放的媒体", "Nothing playing"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .islandReveal(delay: 0.065, offsetY: -8, scale: 0.94, duration: 0.24)
                Text(localized("打开 Apple Music、Spotify 或任意网页/系统音频，即刻联动灵动岛。", "Play a track in Apple Music, Spotify or your browser."))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(2)
                    .islandReveal(delay: 0.09, offsetY: -6, scale: 0.95, duration: 0.24)

                Button {
                    engine.togglePlayPause()
                } label: {
                    Label(localized("唤醒播放", "Play"), systemImage: "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 5.5)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(SpringPressButtonStyle())
                .foregroundStyle(.white)
                .padding(.top, 3)
                .islandReveal(delay: 0.115, offsetY: 6, scale: 0.86, duration: 0.24)
            }
            Spacer()
        }
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var albumArtworkBlock: some View {
        Button {
            engine.openCurrentPlayerApp()
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let image = engine.albumArt {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            Color.white.opacity(0.1)
                            Image(systemName: "music.note")
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                .frame(width: Self.artworkSide, height: Self.artworkSide)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                )
                .scaleEffect(engine.snapshot.isPlaying ? 1.0 : 0.93)
                .animation(.spring(duration: 0.26, bounce: 0), value: engine.snapshot.isPlaying)

                let showBadge = !(engine.isUsingAppIconFallback && engine.snapshot.artworkData == nil)
                if showBadge, let badge = playerAppIcon(for: engine.snapshot.bundleIdentifier) {
                    Image(nsImage: badge)
                        .resizable()
                        .frame(width: 23, height: 23)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .shadow(color: .black.opacity(0.55), radius: 3, y: 1.5)
                        .offset(x: 4, y: 4)
                        .id(engine.snapshot.bundleIdentifier)
                        .islandReveal(delay: 0.13, offsetX: -4, offsetY: -4, scale: 0.58, duration: 0.24)
                }
            }
            // Keep the glow out of the layout bounds so left/right black margins stay strictly equal.
            .background {
                if settings.visualTheme == .ambientGlow && engine.snapshot.isPlaying {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [tintColor.opacity(0.42), .clear],
                                center: .center,
                                startRadius: 6,
                                endRadius: 66
                            )
                        )
                        .frame(width: 120, height: 120)
                        .islandReveal(delay: 0.08, offsetY: 0, scale: 0.75, duration: 0.30)
                }
            }
            .frame(width: Self.artworkSide, height: Self.artworkSide)
        }
        .buttonStyle(.plain)
        .islandReveal(delay: 0.04, offsetX: -8, offsetY: -16, scale: 0.80, duration: 0.26)
        .help(localized("点击打开播放器", "Open player"))
    }

    private var controlsColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    SmoothMarqueeText(
                        text: engine.snapshot.title,
                        font: .system(size: 15.5, weight: .semibold),
                        nsFont: .systemFont(ofSize: 15.5, weight: .semibold),
                        color: .white
                    )
                    SmoothMarqueeText(
                        text: subtitleText,
                        font: .system(size: 12, weight: .medium),
                        nsFont: .systemFont(ofSize: 12, weight: .medium),
                        color: settings.artworkTinting ? tintColor.opacity(0.9) : .white.opacity(0.6)
                    )
                }
                .padding(.top, -2)
                .islandReveal(delay: 0.06, offsetY: -10, scale: 0.92, duration: 0.25)

                if engine.supportsFavorite {
                    IslandControlIconButton(
                        systemName: engine.snapshot.isFavorite ? "heart.fill" : "heart",
                        isActive: engine.snapshot.isFavorite,
                        activeColor: Color(red: 1.0, green: 0.34, blue: 0.44),
                        size: 13
                    ) {
                        engine.toggleFavorite()
                    }
                    .islandReveal(delay: 0.095, offsetY: -8, scale: 0.68, duration: 0.24)
                }

                AudioSpectrumCanvas(
                    isPlaying: engine.snapshot.isPlaying,
                    tintColor: settings.coloredSpectrum ? tintColor : .white,
                    barCount: 5
                )
                .frame(width: 24, height: 17)
                .padding(.top, 4)
                .islandReveal(delay: 0.11, offsetX: 10, offsetY: -6, scale: 0.72, duration: 0.24)
            }

            Spacer(minLength: 4)

            InteractiveProgressBar(engine: engine, accentColor: tintColor)
                .islandReveal(delay: 0.08, offsetY: -6, scale: 0.93, duration: 0.24)

            Spacer(minLength: 4)

            transportButtonsRow
        }
    }

    private var subtitleText: String {
        let artist = engine.snapshot.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let album = engine.snapshot.album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty && !album.isEmpty {
            return "\(artist) — \(album)"
        }
        return artist.isEmpty ? album : artist
    }

    /// ZStack 对称排布：核心播放三键永远严格居中，不受右侧音量滑块展开挤压
    private var transportButtonsRow: some View {
        ZStack {
            HStack {
                IslandControlIconButton(
                    systemName: "shuffle",
                    isActive: engine.snapshot.isShuffled,
                    activeColor: tintColor,
                    size: 13
                ) {
                    engine.toggleShuffle()
                }
                .islandReveal(delay: 0.145, offsetX: 12, offsetY: 5, scale: 0.68, duration: 0.24)
                Spacer()
            }

            HStack(spacing: 18) {
                IslandControlIconButton(systemName: "backward.fill", size: 16.5) {
                    engine.previousTrack()
                }
                .islandReveal(delay: 0.115, offsetX: 10, offsetY: 6, scale: 0.68, duration: 0.24)

                Button {
                    engine.togglePlayPause()
                } label: {
                    Image(systemName: engine.snapshot.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(0.15))
                        )
                }
                .buttonStyle(SpringPressButtonStyle())
                .islandReveal(delay: 0.085, offsetY: 8, scale: 0.64, duration: 0.25)

                IslandControlIconButton(systemName: "forward.fill", size: 16.5) {
                    engine.nextTrack()
                }
                .islandReveal(delay: 0.115, offsetX: -10, offsetY: 6, scale: 0.68, duration: 0.24)
            }

            HStack(spacing: 6) {
                Spacer()

                IslandControlIconButton(
                    systemName: engine.snapshot.repeatMode == .one ? "repeat.1" : "repeat",
                    isActive: engine.snapshot.repeatMode != .off,
                    activeColor: tintColor,
                    size: 13
                ) {
                    engine.toggleRepeat()
                }
                .islandReveal(delay: 0.145, offsetX: -10, offsetY: 5, scale: 0.68, duration: 0.24)

                if engine.supportsVolumeControl {
                    HStack(spacing: 5) {
                        IslandControlIconButton(
                            systemName: volumeIconName,
                            isActive: showVolumeSlider,
                            activeColor: tintColor,
                            size: 13
                        ) {
                            withAnimation(.spring(duration: 0.22, bounce: 0)) {
                                showVolumeSlider.toggle()
                            }
                        }
                        .islandReveal(delay: 0.17, offsetX: -12, offsetY: 5, scale: 0.68, duration: 0.24)

                        if showVolumeSlider {
                            volumeSlider
                                .frame(width: 56, height: 14)
                                .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
                        }
                    }
                }
            }
        }
        .frame(height: 36)
    }

    private var volumeIconName: String {
        if volumeDraft <= 0.01 { return "speaker.slash.fill" }
        if volumeDraft < 0.4 { return "speaker.1.fill" }
        if volumeDraft < 0.75 { return "speaker.2.fill" }
        return "speaker.3.fill"
    }

    private var volumeSlider: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: 5)
                Capsule()
                    .fill(.white)
                    .frame(width: max(5, w * CGFloat(volumeDraft)), height: 5)
            }
            .frame(height: 14)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDraggingVolume = true
                        let ratio = Double(min(max(0, value.location.x / w), 1))
                        volumeDraft = ratio
                        engine.setVolume(ratio)
                    }
                    .onEnded { value in
                        let ratio = Double(min(max(0, value.location.x / w), 1))
                        volumeDraft = ratio
                        isDraggingVolume = false
                        engine.setVolume(ratio)
                    }
            )
        }
    }

    @MainActor private static var appIconCache: [String: NSImage] = [:]

    private func playerAppIcon(for bundleID: String) -> NSImage? {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let cached = Self.appIconCache[trimmed] {
            return cached
        }
        guard let icon = UnifiedMediaEngine.resolvePlayerAppIcon(for: trimmed) else {
            return nil
        }
        Self.appIconCache[trimmed] = icon
        return icon
    }
}

public struct IslandControlIconButton: View {
    public let systemName: String
    public var isActive: Bool = false
    public var activeColor: Color = .white
    public var size: CGFloat = 15
    public let action: () -> Void

    @State private var isHovered = false

    public init(
        systemName: String,
        isActive: Bool = false,
        activeColor: Color = .white,
        size: CGFloat = 15,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.isActive = isActive
        self.activeColor = activeColor
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isActive ? activeColor : Color.white.opacity(isHovered ? 0.98 : 0.78))
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.14 : 0.0))
                )
        }
        .buttonStyle(SpringPressButtonStyle())
        .scaleEffect(isHovered ? 1.07 : 1.0)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}

public struct SpringPressButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.90 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
