import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pure CoreGraphics/ImageIO AppIcon set generator (macOS + iOS, no UIKit/AppKit dependency).
/// Produces a complete opaque sRGB `ABAppIcon*.png` set for both iPhone and iPad, with an optional
/// vector "B" badge overlay in the bottom-right corner.
public enum AppIconGenerator {
    public struct IconSpec: Sendable, Hashable {
        public let filename: String
        public let pixelSize: Int

        public init(filename: String, pixelSize: Int) {
            self.filename = filename
            self.pixelSize = pixelSize
        }
    }

    /// Exact filenames and pixel sizes referenced by `HostInfoPlistPatcher`'s `CFBundleIcons` & `CFBundleIcons~ipad`.
    public static let requiredIconSpecs: [IconSpec] = [
        IconSpec(filename: "ABAppIcon29x29@2x.png", pixelSize: 58),
        IconSpec(filename: "ABAppIcon29x29@3x.png", pixelSize: 87),
        IconSpec(filename: "ABAppIcon40x40@2x.png", pixelSize: 80),
        IconSpec(filename: "ABAppIcon40x40@3x.png", pixelSize: 120),
        IconSpec(filename: "ABAppIcon60x60@2x.png", pixelSize: 120),
        IconSpec(filename: "ABAppIcon60x60@3x.png", pixelSize: 180),
        IconSpec(filename: "ABAppIcon76x76~ipad.png", pixelSize: 76),
        IconSpec(filename: "ABAppIcon76x76@2x~ipad.png", pixelSize: 152),
        IconSpec(filename: "ABAppIcon83.5x83.5@2x~ipad.png", pixelSize: 167),
    ]

    public static let minimumSourceDimension = 16
    private static let defaultNormalizedSquareSide = 1024
    private static let maxThumbnailPixelSize = 4096

    /// Generates all 9 `ABAppIcon*.png` entries keyed by `appRoot + filename`.
    public static func generateIconSet(
        from imageData: Data,
        appRoot: String,
        overlayBiliBadge: Bool = false
    ) throws -> [String: Data] {
        let squareImage = try decodeAndNormalizeSquareImage(from: imageData)
        var pngBySize: [Int: Data] = [:]
        var result: [String: Data] = [:]
        result.reserveCapacity(requiredIconSpecs.count)

        for spec in requiredIconSpecs {
            let pngData: Data
            if let cached = pngBySize[spec.pixelSize] {
                pngData = cached
            } else {
                pngData = try renderSquareIconPNG(
                    from: squareImage,
                    pixelSize: spec.pixelSize,
                    overlayBiliBadge: overlayBiliBadge
                )
                pngBySize[spec.pixelSize] = pngData
            }
            result[appRoot + spec.filename] = pngData
        }
        return result
    }

    /// Generates a single preview PNG (e.g., for SwiftUI Home Screen preview card).
    public static func generatePreviewPNG(
        from imageData: Data,
        pixelSize: Int = 256,
        overlayBiliBadge: Bool = false
    ) throws -> Data {
        let clampedSize = max(32, min(pixelSize, 1024))
        let squareImage = try decodeAndNormalizeSquareImage(from: imageData)
        return try renderSquareIconPNG(
            from: squareImage,
            pixelSize: clampedSize,
            overlayBiliBadge: overlayBiliBadge
        )
    }

    /// Validates that `imageData` decodes to a usable image.
    public static func validateImageData(_ imageData: Data) throws {
        _ = try decodeAndNormalizeSquareImage(from: imageData)
    }

    internal static func decodeAndNormalizeSquareImage(
        from imageData: Data,
        targetSquareSide: Int = defaultNormalizedSquareSide
    ) throws -> CGImage {
        guard !imageData.isEmpty else {
            throw PatchError.invalidCustomIcon("图标图片数据为空")
        }
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil) else {
            throw PatchError.invalidCustomIcon("无法解析所选图片（支持 PNG / JPEG / HEIC 等常见图片格式）")
        }

        // Read header metadata first (zero pixel decode) to reject tiny images immediately
        // and compute a safe downsample size before decoding any pixel buffer.
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawOrientation = (props?[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let clampedTargetSide = max(minimumSourceDimension, min(targetSquareSide, maxThumbnailPixelSize))

        let maxPixelSize: Int
        if let rawWidth = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
           let rawHeight = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue {
            guard rawWidth >= minimumSourceDimension, rawHeight >= minimumSourceDimension else {
                throw PatchError.invalidCustomIcon("图片尺寸过小（\(rawWidth)×\(rawHeight)），请至少提供 \(minimumSourceDimension)×\(minimumSourceDimension) 以上的图片")
            }
            let minDim = min(rawWidth, rawHeight)
            let maxDim = max(rawWidth, rawHeight)
            let idealMax = ceil(Double(clampedTargetSide) * Double(maxDim) / Double(minDim))
            let boundedMax = min(Double(maxThumbnailPixelSize), max(Double(clampedTargetSide), idealMax))
            maxPixelSize = min(maxDim, Int(boundedMax))
        } else {
            maxPixelSize = clampedTargetSide
        }

        // Decode + apply EXIF orientation in a single low-memory pass via ImageIO thumbnailing
        // so large / 48MP iPhone photos never allocate full-resolution bitmaps or transform buffers.
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]

        let oriented: CGImage
        if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) {
            oriented = thumbnail
        } else if let rawImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            oriented = applyEXIFOrientation(rawImage, orientation: rawOrientation)
        } else {
            throw PatchError.invalidCustomIcon("无法解析所选图片（支持 PNG / JPEG / HEIC 等常见图片格式）")
        }

        let width = oriented.width
        let height = oriented.height
        guard width >= minimumSourceDimension, height >= minimumSourceDimension else {
            throw PatchError.invalidCustomIcon("图片尺寸过小（\(width)×\(height)），请至少提供 \(minimumSourceDimension)×\(minimumSourceDimension) 以上的图片")
        }

        if width == height {
            return oriented
        }

        let side = min(width, height)
        let originX = (width - side) / 2
        let originY = (height - side) / 2
        let cropRect = CGRect(x: originX, y: originY, width: side, height: side)
        guard let cropped = oriented.cropping(to: cropRect) else {
            throw PatchError.invalidCustomIcon("裁剪正方形图标失败")
        }
        return cropped
    }

    /// Applies EXIF orientation tags (1...8) into an upright CGImage.
    private static func applyEXIFOrientation(_ image: CGImage, orientation: UInt32) -> CGImage {
        guard orientation >= 2 && orientation <= 8 else { return image }

        let srcW = CGFloat(image.width)
        let srcH = CGFloat(image.height)
        let swapsAxes = (orientation >= 5 && orientation <= 8)
        let dstW = swapsAxes ? image.height : image.width
        let dstH = swapsAxes ? image.width : image.height

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: dstW,
                  height: dstH,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return image
        }

        var transform = CGAffineTransform.identity
        switch orientation {
        case 2: // flip horizontal
            transform = transform.translatedBy(x: srcW, y: 0).scaledBy(x: -1, y: 1)
        case 3: // rotate 180
            transform = transform.translatedBy(x: srcW, y: srcH).rotated(by: .pi)
        case 4: // flip vertical
            transform = transform.translatedBy(x: 0, y: srcH).scaledBy(x: 1, y: -1)
        case 5: // transpose
            transform = transform.translatedBy(x: srcH, y: srcW).rotated(by: -.pi / 2).scaledBy(x: 1, y: -1)
        case 6: // rotate 90 CW
            transform = transform.translatedBy(x: 0, y: srcW).rotated(by: -.pi / 2)
        case 7: // transverse
            transform = transform.rotated(by: .pi / 2).scaledBy(x: 1, y: -1)
        case 8: // rotate 90 CCW
            transform = transform.translatedBy(x: srcH, y: 0).rotated(by: .pi / 2)
        default:
            break
        }

        ctx.concatenate(transform)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: srcW, height: srcH))
        return ctx.makeImage() ?? image
    }

    private static func renderSquareIconPNG(
        from squareImage: CGImage,
        pixelSize: Int,
        overlayBiliBadge: Bool
    ) throws -> Data {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: pixelSize,
                  height: pixelSize,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            throw PatchError.invalidCustomIcon("无法创建图标渲染画布（\(pixelSize)px）")
        }

        let size = CGFloat(pixelSize)
        let fullRect = CGRect(x: 0, y: 0, width: size, height: size)

        // Opaque dark industrial backdrop behind images that contain alpha transparency.
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.055, 0.071, 0.094, 1.0])!)
        ctx.fill(fullRect)

        ctx.interpolationQuality = .high
        ctx.draw(squareImage, in: fullRect)

        if overlayBiliBadge {
            drawBiliBadge(in: ctx, canvasSize: size, colorSpace: colorSpace)
        }

        guard let outputImage = ctx.makeImage() else {
            throw PatchError.invalidCustomIcon("生成图标位图失败（\(pixelSize)px）")
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw PatchError.invalidCustomIcon("无法初始化 PNG 编码器")
        }
        CGImageDestinationAddImage(dest, outputImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw PatchError.invalidCustomIcon("编码自定义图标 PNG 失败（\(pixelSize)px）")
        }
        return mutableData as Data
    }

    /// Draws a crisp, deterministic vector "B" badge in the bottom-right corner (CoreGraphics coords: origin bottom-left).
    private static func drawBiliBadge(in ctx: CGContext, canvasSize: CGFloat, colorSpace: CGColorSpace) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        let margin = canvasSize * 0.065
        let badgeSize = canvasSize * 0.34
        let badgeRect = CGRect(
            x: canvasSize - margin - badgeSize,
            y: margin,
            width: badgeSize,
            height: badgeSize
        )
        let cornerRadius = badgeSize * 0.28
        let badgePath = CGPath(
            roundedRect: badgeRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        // Subtle dark outer halo for separation on bright icons.
        ctx.setShadow(
            offset: CGSize(width: 0, height: -max(1.0, canvasSize * 0.01)),
            blur: max(2.0, canvasSize * 0.03),
            color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.55])
        )

        // Bilibili blue / Arknights cyan fill (#23ADE5).
        ctx.addPath(badgePath)
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.137, 0.678, 0.898, 1.0])!)
        ctx.fillPath()

        ctx.setShadow(offset: .zero, blur: 0, color: nil)

        // Crisp dark border ring.
        ctx.addPath(badgePath)
        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.055, 0.075, 0.11, 0.85])!)
        ctx.setLineWidth(max(1.0, badgeSize * 0.075))
        ctx.strokePath()

        // Pure vector geometric "B" letter (bold, centered inside badgeRect, zero font dependency).
        // Coordinate space: origin bottom-left (CoreGraphics native).
        let glyphW = badgeSize * 0.44
        let glyphH = badgeSize * 0.56
        let gx = badgeRect.midX - glyphW * 0.48
        let gy = badgeRect.midY - glyphH * 0.50
        let stroke = max(1.8, badgeSize * 0.125)

        let topY = gy + glyphH - stroke * 0.5
        let midY = gy + glyphH * 0.51
        let botY = gy + stroke * 0.5
        let leftX = gx + stroke * 0.5
        let topRightX = gx + glyphW * 0.86
        let botRightX = gx + glyphW * 0.96

        let letter = CGMutablePath()
        // Vertical stem + top bowl
        letter.move(to: CGPoint(x: leftX, y: botY))
        letter.addLine(to: CGPoint(x: leftX, y: topY))
        letter.addLine(to: CGPoint(x: gx + glyphW * 0.54, y: topY))
        letter.addCurve(
            to: CGPoint(x: gx + glyphW * 0.56, y: midY),
            control1: CGPoint(x: topRightX, y: topY),
            control2: CGPoint(x: topRightX, y: midY)
        )
        letter.addLine(to: CGPoint(x: leftX, y: midY))

        // Bottom bowl
        letter.move(to: CGPoint(x: gx + glyphW * 0.58, y: midY))
        letter.addCurve(
            to: CGPoint(x: gx + glyphW * 0.56, y: botY),
            control1: CGPoint(x: botRightX, y: midY),
            control2: CGPoint(x: botRightX, y: botY)
        )
        letter.addLine(to: CGPoint(x: leftX, y: botY))

        ctx.addPath(letter)
        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!)
        ctx.setLineWidth(stroke)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }
}
