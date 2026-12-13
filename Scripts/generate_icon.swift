import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputICNSPath = CommandLine.arguments[1]

func renderIconPNGData(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    let size = NSSize(width: pixelSize, height: pixelSize)
    rep.size = size
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    defer { NSGraphicsContext.restoreGraphicsState() }

    let rect = NSRect(origin: .zero, size: size)
    let s = CGFloat(pixelSize)

    // macOS 圆角矩形底板
    let outerInset = s * 0.08
    let outerRect = rect.insetBy(dx: outerInset, dy: outerInset)
    let outerRadius = s * 0.22
    let bgPath = NSBezierPath(roundedRect: outerRect, xRadius: outerRadius, yRadius: outerRadius)

    let bgGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.16, alpha: 1.0),
        NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.04, alpha: 1.0)
    ])
    bgGrad?.draw(in: bgPath, angle: -90)

    NSColor(white: 1.0, alpha: 0.14).setStroke()
    bgPath.lineWidth = max(1, s * 0.012)
    bgPath.stroke()

    // 居中深色灵动岛胶囊
    let pillW = outerRect.width * 0.72
    let pillH = outerRect.height * 0.28
    let pillRect = NSRect(
        x: outerRect.midX - pillW / 2,
        y: outerRect.maxY - outerRect.height * 0.44,
        width: pillW,
        height: pillH
    )
    let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2, yRadius: pillH / 2)
    NSColor.black.setFill()
    pillPath.fill()

    NSColor(calibratedRed: 0.42, green: 0.72, blue: 1.0, alpha: 0.35).setStroke()
    pillPath.lineWidth = max(1, s * 0.012)
    pillPath.stroke()

    // 左侧小封面方块
    let artSize = pillH * 0.56
    let artRect = NSRect(
        x: pillRect.minX + pillH * 0.24,
        y: pillRect.midY - artSize / 2,
        width: artSize,
        height: artSize
    )
    let artPath = NSBezierPath(roundedRect: artRect, xRadius: artSize * 0.24, yRadius: artSize * 0.24)
    let artGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.35, green: 0.72, blue: 1.0, alpha: 1.0),
        NSColor(calibratedRed: 0.72, green: 0.38, blue: 1.0, alpha: 1.0)
    ])
    artGrad?.draw(in: artPath, angle: 45)

    // 右侧 4 根波形柱
    let barHeights: [CGFloat] = [0.38, 0.72, 0.56, 0.42]
    let barW = max(1.5, pillH * 0.07)
    let barGap = barW * 0.85
    let startX = pillRect.maxX - pillH * 0.26 - CGFloat(barHeights.count) * (barW + barGap)
    for (idx, hFactor) in barHeights.enumerated() {
        let bh = pillH * 0.58 * hFactor
        let bx = startX + CGFloat(idx) * (barW + barGap)
        let by = pillRect.midY - bh / 2
        let bRect = NSRect(x: bx, y: by, width: barW, height: bh)
        let bPath = NSBezierPath(roundedRect: bRect, xRadius: barW / 2, yRadius: barW / 2)
        NSColor(calibratedRed: 0.48, green: 0.80, blue: 1.0, alpha: 0.95).setFill()
        bPath.fill()
    }

    // 底部柔和卡片提示条
    let cardW = outerRect.width * 0.62
    let cardH = outerRect.height * 0.16
    let cardRect = NSRect(
        x: outerRect.midX - cardW / 2,
        y: outerRect.minY + outerRect.height * 0.20,
        width: cardW,
        height: cardH
    )
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: cardH * 0.38, yRadius: cardH * 0.38)
    NSColor(white: 1.0, alpha: 0.14).setFill()
    cardPath.fill()

    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

let icnsEntries: [(code: String, px: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

var body = Data()
for entry in icnsEntries {
    guard let png = renderIconPNGData(pixelSize: entry.px),
          let codeData = entry.code.data(using: .ascii),
          codeData.count == 4 else {
        fputs("Failed to render icon \(entry.code)\n", stderr)
        exit(1)
    }
    body.append(codeData)
    appendUInt32BE(&body, UInt32(8 + png.count))
    body.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
appendUInt32BE(&icns, UInt32(8 + body.count))
icns.append(body)

try icns.write(to: URL(fileURLWithPath: outputICNSPath))
print("Generated ICNS at \(outputICNSPath) (\(icns.count) bytes)")
