import SwiftUI

/// 苹果原生风格单行内联时间进度条：悬停/拖动微弹变粗，暂停时零刷新，拖动后乐观锁定防止回跳
public struct InteractiveProgressBar: View {
    @ObservedObject public var engine: UnifiedMediaEngine
    public let accentColor: Color

    @State private var isHovering = false
    @State private var isDragging = false
    @State private var dragPosition: TimeInterval = 0

    public init(engine: UnifiedMediaEngine, accentColor: Color) {
        self.engine = engine
        self.accentColor = accentColor
    }

    public var body: some View {
        let safeDuration = PlaybackTimelineCalculator.safeDuration(engine.snapshot.duration)
        let shouldTick = engine.snapshot.isPlaying && !isDragging && safeDuration > 0

        TimelineView(.animation(minimumInterval: 0.1, paused: !shouldTick)) { timeline in
            let currentPosition = isDragging
                ? dragPosition
                : engine.estimatedPosition(at: timeline.date)
            let progress: CGFloat = safeDuration > 0
                ? CGFloat(min(max(currentPosition / safeDuration, 0), 1))
                : 0

            HStack(spacing: 8) {
                Text(Self.formatTime(currentPosition))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.52))
                    .frame(width: 36, alignment: .trailing)

                GeometryReader { geo in
                    let width = max(1, geo.size.width)
                    let trackHeight: CGFloat = (isDragging || isHovering) ? 7.0 : 4.5
                    let filledWidth = max(0, min(width, width * progress))

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.16))
                            .frame(height: trackHeight)

                        Capsule()
                            .fill(accentColor)
                            .frame(width: max(trackHeight, filledWidth), height: trackHeight)
                            .opacity(safeDuration > 0 ? 1 : 0.3)
                            .animation(isDragging ? nil : .linear(duration: 0.1), value: progress)

                        if (isHovering || isDragging) && safeDuration > 0 {
                            Circle()
                                .fill(.white)
                                .frame(width: 10, height: 10)
                                .shadow(color: .black.opacity(0.38), radius: 2)
                                .offset(x: max(0, min(width - 10, filledWidth - 5)))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(height: 16)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                            isHovering = hovering
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard safeDuration > 0 else { return }
                                if !isDragging {
                                    withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                                        isDragging = true
                                    }
                                }
                                let ratio = min(max(0, value.location.x / width), 1)
                                dragPosition = TimeInterval(ratio) * safeDuration
                            }
                            .onEnded { value in
                                guard safeDuration > 0 else {
                                    isDragging = false
                                    return
                                }
                                let ratio = min(max(0, value.location.x / width), 1)
                                let target = TimeInterval(ratio) * safeDuration
                                isDragging = false
                                engine.seek(to: target)
                            }
                    )
                }
                .frame(height: 16)

                Text(safeDuration > 0 ? Self.formatTime(safeDuration) : "--:--")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.45))
                    .frame(width: 36, alignment: .leading)
            }
        }
    }

    public static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}
