import SwiftUI

/// 苹果灵动岛/物理刘海融合外形（用于实心填充与裁剪）：顶部向外凹出顺滑耳弧贴合屏幕顶部边缘，底部为连续圆角矩形
public struct DynamicIslandShape: Shape {
    public var topCornerRadius: CGFloat
    public var bottomCornerRadius: CGFloat

    public init(topCornerRadius: CGFloat = 6, bottomCornerRadius: CGFloat = 12) {
        self.topCornerRadius = topCornerRadius
        self.bottomCornerRadius = bottomCornerRadius
    }

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        var path = DynamicIslandOpenBorderShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: bottomCornerRadius
        ).path(in: rect)
        path.closeSubpath()
        return path
    }
}

/// 开口描边专用形状：仅描绘左右耳弧、两侧竖边与底部圆角，绝不闭合 y = 0 最顶边，
/// 彻底消除展开时岛体最顶部与屏幕物理边缘之间的白色描边亮线。
public struct DynamicIslandOpenBorderShape: Shape {
    public var topCornerRadius: CGFloat
    public var bottomCornerRadius: CGFloat

    public init(topCornerRadius: CGFloat = 6, bottomCornerRadius: CGFloat = 12) {
        self.topCornerRadius = topCornerRadius
        self.bottomCornerRadius = bottomCornerRadius
    }

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        let topR = max(0, min(topCornerRadius, rect.width / 4))
        let botR = max(0, min(bottomCornerRadius, min((rect.width - topR * 2) / 2, rect.height - topR)))

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // 左上外凹耳弧
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topR, y: rect.minY + topR),
            control: CGPoint(x: rect.minX + topR, y: rect.minY)
        )

        // 左侧垂直边
        path.addLine(to: CGPoint(x: rect.minX + topR, y: rect.maxY - botR))

        // 左下圆角
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topR + botR, y: rect.maxY),
            control: CGPoint(x: rect.minX + topR, y: rect.maxY)
        )

        // 底边
        path.addLine(to: CGPoint(x: rect.maxX - topR - botR, y: rect.maxY))

        // 右下圆角
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - topR, y: rect.maxY - botR),
            control: CGPoint(x: rect.maxX - topR, y: rect.maxY)
        )

        // 右侧垂直边
        path.addLine(to: CGPoint(x: rect.maxX - topR, y: rect.minY + topR))

        // 右上外凹耳弧（到顶边右端点即止，绝不往回画 y = minY 顶边线）
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - topR, y: rect.minY)
        )

        return path
    }
}

/// 严格以父容器水平中心 `rect.midX` 为轴对称展开/收起的灵动岛形状。
/// 通过在固定尺寸画布内插值宽高，彻底杜绝 macOS 上 `origin.x` 与 `bounds.width` 不同步导致的左右不对称感。
public struct CenteredDynamicIslandShape: Shape {
    public var islandWidth: CGFloat
    public var islandHeight: CGFloat
    public var topCornerRadius: CGFloat
    public var bottomCornerRadius: CGFloat

    public init(
        islandWidth: CGFloat,
        islandHeight: CGFloat,
        topCornerRadius: CGFloat = 6,
        bottomCornerRadius: CGFloat = 12
    ) {
        self.islandWidth = islandWidth
        self.islandHeight = islandHeight
        self.topCornerRadius = topCornerRadius
        self.bottomCornerRadius = bottomCornerRadius
    }

    public var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(islandWidth, islandHeight),
                AnimatablePair(topCornerRadius, bottomCornerRadius)
            )
        }
        set {
            islandWidth = newValue.first.first
            islandHeight = newValue.first.second
            topCornerRadius = newValue.second.first
            bottomCornerRadius = newValue.second.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        let w = min(rect.width, max(0, islandWidth))
        let h = min(rect.height, max(0, islandHeight))
        let centered = CGRect(x: rect.midX - w / 2.0, y: rect.minY, width: w, height: h)
        return DynamicIslandShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: bottomCornerRadius
        ).path(in: centered)
    }
}

/// 与 `CenteredDynamicIslandShape` 严格同步插值的中心对称开口描边形状
public struct CenteredDynamicIslandOpenBorderShape: Shape {
    public var islandWidth: CGFloat
    public var islandHeight: CGFloat
    public var topCornerRadius: CGFloat
    public var bottomCornerRadius: CGFloat

    public init(
        islandWidth: CGFloat,
        islandHeight: CGFloat,
        topCornerRadius: CGFloat = 6,
        bottomCornerRadius: CGFloat = 12
    ) {
        self.islandWidth = islandWidth
        self.islandHeight = islandHeight
        self.topCornerRadius = topCornerRadius
        self.bottomCornerRadius = bottomCornerRadius
    }

    public var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(islandWidth, islandHeight),
                AnimatablePair(topCornerRadius, bottomCornerRadius)
            )
        }
        set {
            islandWidth = newValue.first.first
            islandHeight = newValue.first.second
            topCornerRadius = newValue.second.first
            bottomCornerRadius = newValue.second.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        let w = min(rect.width, max(0, islandWidth))
        let h = min(rect.height, max(0, islandHeight))
        let centered = CGRect(x: rect.midX - w / 2.0, y: rect.minY, width: w, height: h)
        return DynamicIslandOpenBorderShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: bottomCornerRadius
        ).path(in: centered)
    }
}

/// 悬浮胶囊模式下同样严格水平居中插值的圆角矩形形状
public struct CenteredRoundedRectShape: Shape {
    public var islandWidth: CGFloat
    public var islandHeight: CGFloat
    public var cornerRadius: CGFloat

    public init(islandWidth: CGFloat, islandHeight: CGFloat, cornerRadius: CGFloat) {
        self.islandWidth = islandWidth
        self.islandHeight = islandHeight
        self.cornerRadius = cornerRadius
    }

    public var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get {
            AnimatablePair(AnimatablePair(islandWidth, islandHeight), cornerRadius)
        }
        set {
            islandWidth = newValue.first.first
            islandHeight = newValue.first.second
            cornerRadius = newValue.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        let w = min(rect.width, max(0, islandWidth))
        let h = min(rect.height, max(0, islandHeight))
        let centered = CGRect(x: rect.midX - w / 2.0, y: rect.minY, width: w, height: h)
        return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: centered)
    }
}

/// 屏幕左上角/右上角圆角凹角遮罩形状
public struct ScreenCornerCutoutShape: Shape {
    public enum Corner: Sendable {
        case topLeft
        case topRight
    }

    public let corner: Corner

    public init(corner: Corner) {
        self.corner = corner
    }

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        switch corner {
        case .topLeft:
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.maxY),
                control: CGPoint(x: rect.minX, y: rect.minY)
            )
            path.closeSubpath()
        case .topRight:
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.minY),
                control: CGPoint(x: rect.maxX, y: rect.minY)
            )
            path.closeSubpath()
        }
        return path
    }
}

public struct TopScreenCornersOverlayView: View {
    public let radius: CGFloat

    public init(radius: CGFloat) {
        self.radius = radius
    }

    public var body: some View {
        HStack {
            ScreenCornerCutoutShape(corner: .topLeft)
                .fill(.black)
                .frame(width: radius, height: radius)
            Spacer()
            ScreenCornerCutoutShape(corner: .topRight)
                .fill(.black)
                .frame(width: radius, height: radius)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}
