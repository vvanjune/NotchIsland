import SwiftUI

/// 收起态音乐灵动岛（严格三段式对称布局：左翼封面/歌名 + 正中央精确物理刘海宽度 + 右翼歌手/动态频谱）
public struct MusicCompactView: View {
    @ObservedObject public var engine: UnifiedMediaEngine
    @ObservedObject public var settings: AppSettings
    public let geometry: NotchGeometry
    public let wingWidth: CGFloat
    public let topCornerRadius: CGFloat
    public let albumArtNamespace: Namespace.ID

    public init(
        engine: UnifiedMediaEngine,
        settings: AppSettings,
        geometry: NotchGeometry,
        wingWidth: CGFloat,
        topCornerRadius: CGFloat,
        albumArtNamespace: Namespace.ID
    ) {
        self.engine = engine
        self.settings = settings
        self.geometry = geometry
        self.wingWidth = wingWidth
        self.topCornerRadius = topCornerRadius
        self.albumArtNamespace = albumArtNamespace
    }

    public static func iconEdge(for closedHeight: CGFloat) -> CGFloat {
        max(18, min(22, closedHeight - 10))
    }

    public static func verticalMargin(for closedHeight: CGFloat) -> CGFloat {
        let edge = iconEdge(for: closedHeight)
        return max(4, (closedHeight - edge) / 2.0)
    }

    /// 常态双耳单侧净宽：左边距(margin + 1 同心圆补偿) + 封面边长 + 右边距(严格等于底部黑边 margin)
    public static func compactWingWidth(for closedHeight: CGFloat) -> CGFloat {
        let edge = iconEdge(for: closedHeight)
        let margin = verticalMargin(for: closedHeight)
        return (margin + 1) + edge + margin
    }

    private var iconEdge: CGFloat {
        Self.iconEdge(for: geometry.closedSize.height)
    }

    private var margin: CGFloat {
        Self.verticalMargin(for: geometry.closedSize.height)
    }

    private var effectiveTint: Color {
        settings.coloredSpectrum ? engine.accentColor : .white
    }

    public var body: some View {
        HStack(spacing: 0) {
            // 左翼：左边距 margin+1，专辑右边距严格等于底部黑边 margin（贴合物理刘海左边缘）
            HStack(spacing: 6) {
                artworkThumbnail
                    .islandReveal(delay: 0.06, offsetX: 10, offsetY: 0, scale: 0.68, duration: 0.24)

                if engine.sneakPeekVisible {
                    Text(engine.snapshot.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .padding(.leading, margin + 1)
            .padding(.trailing, margin)
            .frame(width: wingWidth, height: geometry.closedSize.height, alignment: .leading)

            // 正中央：精确等于硬件物理刘海宽度（零额外膨胀黑边）
            Color.clear
                .frame(width: geometry.compactCenterCutoutWidth, height: geometry.closedSize.height)

            // 右翼：与左翼严格镜像对称，频谱左边距物理刘海同样等于底部黑边 margin
            HStack(spacing: 6) {
                if engine.sneakPeekVisible {
                    Text(engine.snapshot.artist.isEmpty ? localized("正在播放", "Now Playing") : engine.snapshot.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(settings.artworkTinting ? effectiveTint.opacity(0.9) : .white.opacity(0.68))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }

                AudioSpectrumCanvas(
                    isPlaying: engine.snapshot.isPlaying,
                    tintColor: effectiveTint,
                    barCount: 5, compact: true
                )
                .frame(width: iconEdge, height: max(13, iconEdge - 6))
                .islandReveal(delay: 0.08, offsetX: -10, offsetY: 0, scale: 0.68, duration: 0.24)
            }
            .padding(.leading, margin)
            .padding(.trailing, margin + 1)
            .frame(width: wingWidth, height: geometry.closedSize.height, alignment: .trailing)
        }
        .padding(.horizontal, topCornerRadius)
        .frame(height: geometry.closedSize.height)
    }

    @ViewBuilder
    private var artworkThumbnail: some View {
        Group {
            if let image = engine.albumArt {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .frame(width: iconEdge, height: iconEdge)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
