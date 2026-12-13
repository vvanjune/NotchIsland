import AppKit
import ImageIO
import SwiftUI

public struct ProcessedArtwork: @unchecked Sendable {
    public let generation: UInt64
    public let digest: String
    public let image: NSImage
    public let accentNSColor: NSColor
}

public enum ArtworkProcessor {
    public static func processArtworkData(
        _ data: Data,
        generation: UInt64,
        digest: String,
        maxPixelSize: CGFloat = 256
    ) -> ProcessedArtwork? {
        guard !data.isEmpty,
              let downsampled = downsampleImage(data: data, maxPixelSize: maxPixelSize) else {
            return nil
        }

        let accent = extractVibrantAccentColor(from: downsampled)
        return ProcessedArtwork(
            generation: generation,
            digest: digest,
            image: downsampled,
            accentNSColor: accent
        )
    }

    public static func downsampleImage(data: Data, maxPixelSize: CGFloat = 256) -> NSImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return NSImage(data: data)
        }

        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return NSImage(data: data)
        }

        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    public static func extractVibrantAccentColor(from image: NSImage) -> NSColor {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return NSColor(calibratedWhite: 0.88, alpha: 1.0)
        }

        let sampleSize = 24
        let bytesPerPixel = 4
        let bytesPerRow = sampleSize * bytesPerPixel
        var rawData = [UInt8](repeating: 0, count: sampleSize * sampleSize * bytesPerPixel)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: &rawData,
                  width: sampleSize,
                  height: sampleSize,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return NSColor(calibratedWhite: 0.88, alpha: 1.0)
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        var weightedR: Double = 0
        var weightedG: Double = 0
        var weightedB: Double = 0
        var totalWeight: Double = 0

        for idx in stride(from: 0, to: rawData.count, by: 4) {
            let a = Double(rawData[idx + 3]) / 255.0
            guard a > 0.25 else { continue }
            let r = Double(rawData[idx]) / 255.0
            let g = Double(rawData[idx + 1]) / 255.0
            let b = Double(rawData[idx + 2]) / 255.0

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let saturation = maxC > 0 ? (delta / maxC) : 0
            let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b

            // 跳过死黑或纯白像素，给中高饱和度像素更高权重
            if luminance < 0.08 || luminance > 0.96 { continue }
            let weight = (0.35 + saturation * 2.2) * (0.5 + min(luminance, 0.75))

            weightedR += r * weight
            weightedG += g * weight
            weightedB += b * weight
            totalWeight += weight
        }

        guard totalWeight > 0 else {
            return NSColor(calibratedRed: 0.85, green: 0.87, blue: 0.92, alpha: 1.0)
        }

        let avgR = weightedR / totalWeight
        let avgG = weightedG / totalWeight
        let avgB = weightedB / totalWeight

        let baseColor = NSColor(srgbRed: avgR, green: avgG, blue: avgB, alpha: 1.0)
        return ensureMinimumBrightness(for: baseColor, minBrightness: 0.68)
    }

    public static func ensureMinimumBrightness(for color: NSColor, minBrightness: CGFloat) -> NSColor {
        guard let hsb = color.usingColorSpace(.sRGB) else { return color }
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        hsb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let targetBrightness = max(brightness, minBrightness)
        let targetSaturation = saturation > 0.08 ? max(saturation, 0.35) : saturation
        return NSColor(hue: hue, saturation: targetSaturation, brightness: targetBrightness, alpha: 1.0)
    }
}
