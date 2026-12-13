import SwiftUI

/// 根据显示模式限制频谱刷新，暂停时停止绘制
public struct AudioSpectrumCanvas: View {
    public let isPlaying: Bool
    public let tintColor: Color
    private let frameInterval: TimeInterval
    public var barCount: Int = 5

    private static let phaseOffsets: [Double] = [0.0, 1.35, 2.7, 4.05, 5.2]
    private static let freqMultipliers: [Double] = [3.6, 5.1, 4.3, 5.7, 3.9]

    public init(isPlaying: Bool, tintColor: Color, barCount: Int = 5, compact: Bool = false) {
        frameInterval = compact ? 1.0 / 15 : 1.0 / 30
        self.isPlaying = isPlaying
        self.tintColor = tintColor
        self.barCount = barCount
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: !isPlaying)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let count = max(3, barCount)
                let spacing: CGFloat = 2.0
                let totalSpacing = spacing * CGFloat(count - 1)
                let barWidth = max(2.0, (size.width - totalSpacing) / CGFloat(count))
                let maxHeight = size.height

                let gradient = Gradient(colors: [
                    tintColor.opacity(isPlaying ? 0.95 : 0.45),
                    tintColor.opacity(isPlaying ? 0.55 : 0.30)
                ])
                for idx in 0..<count {
                    let phase = Self.phaseOffsets[idx % Self.phaseOffsets.count]
                    let freq = Self.freqMultipliers[idx % Self.freqMultipliers.count]

                    let ratio: CGFloat
                    if isPlaying {
                        let primary = sin(t * freq + phase) * 0.5 + 0.5
                        let secondary = sin(t * (freq * 1.65) + phase * 1.4) * 0.5 + 0.5
                        let combined = primary * 0.65 + secondary * 0.35
                        ratio = 0.24 + CGFloat(combined) * 0.76
                    } else {
                        ratio = 0.22
                    }

                    let barHeight = max(barWidth, maxHeight * ratio)
                    let x = CGFloat(idx) * (barWidth + spacing)
                    let y = (maxHeight - barHeight) / 2.0
                    let barRect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
                    let path = Path(roundedRect: barRect, cornerRadius: barWidth / 2.0)

                    context.fill(
                        path,
                        with: .linearGradient(
                            gradient,
                            startPoint: CGPoint(x: barRect.midX, y: barRect.minY),
                            endPoint: CGPoint(x: barRect.midX, y: barRect.maxY)
                        )
                    )
                }
            }
        }
        .animation(.easeOut(duration: 0.25), value: isPlaying)
    }
}
