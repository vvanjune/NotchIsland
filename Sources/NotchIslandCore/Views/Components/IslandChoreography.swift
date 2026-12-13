import SwiftUI

/// 灵动岛展开与切换 Tab 时的统一干脆动效原语（零回弹、零过冲、磁吸落位）。
/// 采用跨帧 `.task` 触发，确保每一帧 120Hz 顺滑且不被外层事务吞并。
public enum IslandMotion {
    /// 灵动岛外壳展开：零回弹干脆舒展
    public static let shellOpen = Animation.spring(duration: 0.30, bounce: 0)

    /// 灵动岛外壳收起：利落收敛
    public static let shellClose = Animation.spring(duration: 0.24, bounce: 0)

    /// 内部组件干脆落位曲线（严格 bounce = 0，无回弹拖尾）
    public static func itemSpring(duration: Double = 0.25) -> Animation {
        Animation.spring(duration: duration, bounce: 0)
    }

    /// 图标/圆形按钮干脆显现曲线（无回弹）
    public static func popSpring(duration: Double = 0.24) -> Animation {
        Animation.spring(duration: duration, bounce: 0)
    }
}

/// 跨帧安全的交错入场修饰符（零回弹，干脆到位）。
public struct IslandStaggerRevealModifier: ViewModifier {
    let delay: Double
    let offsetX: CGFloat
    let offsetY: CGFloat
    let startScale: CGFloat
    let startRotation: Double
    let duration: Double

    @State private var revealed = false

    public func body(content: Content) -> some View {
        content
            .opacity(revealed ? 1.0 : 0.0)
            .scaleEffect(revealed ? 1.0 : startScale)
            .rotationEffect(.degrees(revealed ? 0.0 : startRotation))
            .offset(x: revealed ? 0 : offsetX, y: revealed ? 0 : offsetY)
            .task {
                guard !revealed else { return }
                let waitNs = UInt64(max(0.016, delay) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: waitNs)
                guard !Task.isCancelled else { return }
                withAnimation(IslandMotion.itemSpring(duration: duration)) {
                    revealed = true
                }
            }
    }
}

public extension View {
    /// 为灵动岛内的组件/按钮附加干脆利落、无回弹的交错入场动画。
    func islandReveal(
        delay: Double = 0.02,
        offsetX: CGFloat = 0,
        offsetY: CGFloat = -10,
        scale: CGFloat = 0.84,
        rotation: Double = 0,
        duration: Double = 0.25
    ) -> some View {
        modifier(
            IslandStaggerRevealModifier(
                delay: delay,
                offsetX: offsetX,
                offsetY: offsetY,
                startScale: scale,
                startRotation: rotation,
                duration: duration
            )
        )
    }
}
