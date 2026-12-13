import AppKit
import SwiftUI

/// 超宽自动平滑滚动跑马灯，带边缘渐隐遮罩与切歌平滑复位
public struct SmoothMarqueeText: View {
    public let text: String
    public let font: Font
    public let nsFont: NSFont
    public let color: Color
    public var speed: CGFloat = 26
    public var pauseDuration: TimeInterval = 1.6
    public var gap: CGFloat = 32

    @State private var containerWidth: CGFloat = 0
    @State private var textWidth: CGFloat = 0
    @State private var cycleStartDate: Date = Date()

    public init(
        text: String,
        font: Font,
        nsFont: NSFont,
        color: Color,
        speed: CGFloat = 26,
        pauseDuration: TimeInterval = 1.6,
        gap: CGFloat = 32
    ) {
        self.text = text
        self.font = font
        self.nsFont = nsFont
        self.color = color
        self.speed = speed
        self.pauseDuration = pauseDuration
        self.gap = gap
    }

    private var needsScrolling: Bool {
        containerWidth > 4 && textWidth > containerWidth + 2
    }

    public var body: some View {
        GeometryReader { geo in
            Group {
                if needsScrolling {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                        let offset = currentOffset(at: timeline.date)
                        HStack(spacing: gap) {
                            singleLabel
                            singleLabel
                        }
                        .offset(x: -offset)
                    }
                    .mask(edgeFadeMask)
                } else {
                    singleLabel
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onAppear {
                containerWidth = geo.size.width
                recalculateTextWidth()
            }
            .onChange(of: geo.size.width) { _, newWidth in
                containerWidth = newWidth
            }
            .onChange(of: text) { _, _ in
                recalculateTextWidth()
                cycleStartDate = Date()
            }
        }
        .frame(height: nsFont.ascender - nsFont.descender + 4)
        .clipped()
    }

    private var singleLabel: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    private var edgeFadeMask: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .black, location: 0.06),
                .init(color: .black, location: 0.92),
                .init(color: .clear, location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func recalculateTextWidth() {
        let attributes: [NSAttributedString.Key: Any] = [.font: nsFont]
        let measured = (text as NSString).size(withAttributes: attributes).width
        textWidth = ceil(measured)
    }

    private func currentOffset(at date: Date) -> CGFloat {
        let distance = textWidth + gap
        guard distance > 0, speed > 0 else { return 0 }
        let scrollDuration = TimeInterval(distance / speed)
        let totalCycle = pauseDuration + scrollDuration
        let elapsed = max(0, date.timeIntervalSince(cycleStartDate))
        let inCycle = elapsed.truncatingRemainder(dividingBy: totalCycle)
        if inCycle <= pauseDuration {
            return 0
        }
        return CGFloat(inCycle - pauseDuration) * speed
    }
}
