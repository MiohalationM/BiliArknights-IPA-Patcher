import CoreGraphics
import ImageIO
import IPAPatcherCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct IconCropperSession: Identifiable {
    let id = UUID()
    let image: UIImage
    let sourceData: Data?
    let initialOverlayBiliBadge: Bool
}

@MainActor
final class IconCropperController: ObservableObject {
    weak var canvasView: IconCropCanvasView?

    func resetZoomAndCenter(animated: Bool = true) {
        canvasView?.resetToAspectFillCenter(animated: animated)
    }

    func currentCropRectInImagePixels() -> CGRect? {
        canvasView?.currentCropRectInImagePixels()
    }
}

struct IconCropperSheet: View {
    let session: IconCropperSession
    let onCancel: () -> Void
    let onConfirm: (_ croppedPNGData: Data, _ sourceData: Data?, _ overlayBiliBadge: Bool) -> Void

    @StateObject private var controller = IconCropperController()
    @State private var overlayBiliBadge: Bool
    @State private var isExporting = false
    @State private var errorMessage: String?

    init(
        session: IconCropperSession,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping (_ croppedPNGData: Data, _ sourceData: Data?, _ overlayBiliBadge: Bool) -> Void
    ) {
        self.session = session
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _overlayBiliBadge = State(initialValue: session.initialOverlayBiliBadge)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    let cropSide = max(180, floor(min(geo.size.width - 48, geo.size.height - 28, 310)))
                    ZStack {
                        IconCropCanvasRepresentable(
                            image: session.image,
                            cropSide: cropSide,
                            controller: controller
                        )

                        cropOverlay(canvasSize: geo.size, cropSide: cropSide)
                            .allowsHitTesting(false)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                }
                .background(Color.black)

                // Bottom Controls
                VStack(spacing: 14) {
                    Text("拖动或双指缩放，调整桌面图标显示区域")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))

                    Toggle(isOn: $overlayBiliBadge) {
                        HStack(spacing: 8) {
                            Image(systemName: "app.badge")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(AppTheme.brandCyan)
                            Text("右下角叠加「B」角标")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                        }
                    }
                    .tint(AppTheme.brandCyan)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                    )

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Button {
                        confirmCrop()
                    } label: {
                        HStack(spacing: 8) {
                            if isExporting {
                                ProgressView()
                                    .tint(.white)
                                    .controlSize(.small)
                            }
                            Text(isExporting ? "正在生成高清图标…" : "应用裁切")
                        }
                    }
                    .buttonStyle(AppPrimaryButtonStyle())
                    .disabled(isExporting)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 22)
                .background(Color(red: 0.08, green: 0.09, blue: 0.11))
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("裁切桌面图标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color(red: 0.08, green: 0.09, blue: 0.11), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        onCancel()
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .disabled(isExporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("重置") {
                        controller.resetZoomAndCenter(animated: true)
                    }
                    .foregroundStyle(AppTheme.brandCyan)
                    .disabled(isExporting)
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isExporting)
    }

    @ViewBuilder
    private func cropOverlay(canvasSize: CGSize, cropSide: CGFloat) -> some View {
        let radius = cropSide * 0.23
        let cropOrigin = CGPoint(
            x: floor((canvasSize.width - cropSide) * 0.5),
            y: floor((canvasSize.height - cropSide) * 0.5)
        )
        let cropRect = CGRect(origin: cropOrigin, size: CGSize(width: cropSide, height: cropSide))

        ZStack {
            // Dimmed outer backdrop with an exact iOS continuous squircle cutout
            Path { path in
                path.addRect(CGRect(origin: .zero, size: canvasSize))
                path.addPath(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .path(in: cropRect)
                )
            }
            .fill(Color.black.opacity(0.64), style: FillStyle(eoFill: true))

            // Subtle 3x3 rule-of-thirds grid clipped inside squircle
            ZStack {
                Path { path in
                    let step = cropSide / 3.0
                    for idx in 1...2 {
                        let offset = step * CGFloat(idx)
                        path.move(to: CGPoint(x: offset, y: 0))
                        path.addLine(to: CGPoint(x: offset, y: cropSide))
                        path.move(to: CGPoint(x: 0, y: offset))
                        path.addLine(to: CGPoint(x: cropSide, y: offset))
                    }
                }
                .stroke(Color.white.opacity(0.22), lineWidth: 0.6)

                if overlayBiliBadge {
                    let badgeSize = cropSide * 0.34
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text("B")
                                .font(.system(size: badgeSize * 0.60, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: badgeSize, height: badgeSize)
                                .background(
                                    RoundedRectangle(cornerRadius: badgeSize * 0.28, style: .continuous)
                                        .fill(AppTheme.brandCyan)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: badgeSize * 0.28, style: .continuous)
                                                .strokeBorder(Color(red: 0.055, green: 0.075, blue: 0.11), lineWidth: 3)
                                        )
                                )
                                .padding(cropSide * 0.065)
                        }
                    }
                }
            }
            .frame(width: cropSide, height: cropSide)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.88), lineWidth: 1.25)
            )
            .position(x: cropRect.midX, y: cropRect.midY)
        }
    }

    private func confirmCrop() {
        guard !isExporting else { return }
        guard let cgImage = session.image.cgImage,
              let cropRect = controller.currentCropRectInImagePixels() else {
            errorMessage = "无法获取当前裁切区域，请重试。"
            return
        }

        isExporting = true
        errorMessage = nil
        let badgeOn = overlayBiliBadge
        let rawSourceData = session.sourceData

        Task.detached(priority: .userInitiated) {
            do {
                let pngData = try IconCropImageProcessor.renderCroppedSquarePNG(
                    from: cgImage,
                    cropRect: cropRect,
                    outputPixelSize: 1024
                )
                await MainActor.run {
                    isExporting = false
                    onConfirm(pngData, rawSourceData, badgeOn)
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Native UIScrollView Pinch & Drag Cropper Canvas

private struct IconCropCanvasRepresentable: UIViewRepresentable {
    let image: UIImage
    let cropSide: CGFloat
    let controller: IconCropperController

    func makeUIView(context: Context) -> IconCropCanvasView {
        let view = IconCropCanvasView(image: image, cropSide: cropSide)
        controller.canvasView = view
        return view
    }

    func updateUIView(_ uiView: IconCropCanvasView, context: Context) {
        controller.canvasView = uiView
        uiView.updateCropSide(cropSide)
    }
}

@MainActor
final class IconCropCanvasView: UIView, UIScrollViewDelegate {
    private let scrollView = UIScrollView()
    private let imageView: UIImageView
    private let imagePixelSize: CGSize
    private var cropSide: CGFloat
    private var lastLayoutBounds: CGRect = .zero
    private var lastAppliedCropSide: CGFloat = 0

    init(image: UIImage, cropSide: CGFloat) {
        let pixelW = CGFloat(image.cgImage?.width ?? Int(image.size.width * image.scale))
        let pixelH = CGFloat(image.cgImage?.height ?? Int(image.size.height * image.scale))
        self.imagePixelSize = CGSize(width: max(1, pixelW), height: max(1, pixelH))
        self.cropSide = cropSide
        self.imageView = UIImageView(image: image)
        super.init(frame: .zero)

        backgroundColor = .black
        clipsToBounds = true

        scrollView.delegate = self
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceHorizontal = true
        scrollView.alwaysBounceVertical = true
        scrollView.decelerationRate = .fast
        scrollView.contentInsetAdjustmentBehavior = .never
        addSubview(scrollView)

        imageView.frame = CGRect(origin: .zero, size: imagePixelSize)
        imageView.contentMode = .scaleToFill
        imageView.backgroundColor = UIColor(red: 0.055, green: 0.071, blue: 0.094, alpha: 1.0)
        scrollView.addSubview(imageView)
        scrollView.contentSize = imagePixelSize

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateCropSide(_ newSide: CGFloat) {
        guard abs(newSide - cropSide) > 0.5 else { return }
        cropSide = newSide
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }
        scrollView.frame = bounds

        let geometryChanged = (bounds != lastLayoutBounds) || abs(cropSide - lastAppliedCropSide) > 0.5
        guard geometryChanged else { return }
        let isFirstLayout = (lastLayoutBounds == .zero)
        lastLayoutBounds = bounds
        lastAppliedCropSide = cropSide

        let leftInset = max(0, floor((bounds.width - cropSide) * 0.5))
        let topInset = max(0, floor((bounds.height - cropSide) * 0.5))
        let rightInset = max(0, bounds.width - leftInset - cropSide)
        let bottomInset = max(0, bounds.height - topInset - cropSide)
        scrollView.contentInset = UIEdgeInsets(
            top: topInset,
            left: leftInset,
            bottom: bottomInset,
            right: rightInset
        )

        let minScale = max(cropSide / imagePixelSize.width, cropSide / imagePixelSize.height)
        scrollView.minimumZoomScale = minScale
        scrollView.maximumZoomScale = max(minScale * 5.0, 4.0)

        if isFirstLayout || scrollView.zoomScale < minScale {
            resetToAspectFillCenter(animated: false)
        }
    }

    func resetToAspectFillCenter(animated: Bool) {
        let minScale = scrollView.minimumZoomScale
        guard minScale > 0 else { return }
        let apply = {
            self.scrollView.zoomScale = minScale
            let scaledW = self.imagePixelSize.width * minScale
            let scaledH = self.imagePixelSize.height * minScale
            let offsetX = (scaledW - self.cropSide) * 0.5 - self.scrollView.contentInset.left
            let offsetY = (scaledH - self.cropSide) * 0.5 - self.scrollView.contentInset.top
            self.scrollView.contentOffset = CGPoint(x: offsetX, y: offsetY)
        }
        if animated {
            UIView.animate(
                withDuration: 0.26,
                delay: 0,
                usingSpringWithDamping: 0.85,
                initialSpringVelocity: 0.3,
                options: [.beginFromCurrentState, .allowUserInteraction],
                animations: apply
            )
        } else {
            apply()
        }
    }

    func currentCropRectInImagePixels() -> CGRect {
        let scale = max(scrollView.zoomScale, 0.0001)
        let visX = (scrollView.contentOffset.x + scrollView.contentInset.left) / scale
        let visY = (scrollView.contentOffset.y + scrollView.contentInset.top) / scale
        let side = cropSide / scale

        let clampedSide = min(side, min(imagePixelSize.width, imagePixelSize.height))
        let clampedX = min(max(0, visX), max(0, imagePixelSize.width - clampedSide))
        let clampedY = min(max(0, visY), max(0, imagePixelSize.height - clampedSide))
        return CGRect(x: clampedX, y: clampedY, width: clampedSide, height: clampedSide)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        let minScale = scrollView.minimumZoomScale
        if scrollView.zoomScale > minScale * 1.15 {
            resetToAspectFillCenter(animated: true)
        } else {
            let targetScale = min(minScale * 2.2, scrollView.maximumZoomScale)
            let pointInImage = gesture.location(in: imageView)
            let scaledW = imagePixelSize.width * targetScale
            let scaledH = imagePixelSize.height * targetScale
            let rawOffsetX = pointInImage.x * targetScale - (scrollView.contentInset.left + cropSide * 0.5)
            let rawOffsetY = pointInImage.y * targetScale - (scrollView.contentInset.top + cropSide * 0.5)
            let minOffsetX = -scrollView.contentInset.left
            let maxOffsetX = max(minOffsetX, scaledW + scrollView.contentInset.right - scrollView.bounds.width)
            let minOffsetY = -scrollView.contentInset.top
            let maxOffsetY = max(minOffsetY, scaledH + scrollView.contentInset.bottom - scrollView.bounds.height)
            let clampedOffset = CGPoint(
                x: min(max(rawOffsetX, minOffsetX), maxOffsetX),
                y: min(max(rawOffsetY, minOffsetY), maxOffsetY)
            )
            UIView.animate(
                withDuration: 0.26,
                delay: 0,
                usingSpringWithDamping: 0.85,
                initialSpringVelocity: 0.3,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.scrollView.zoomScale = targetScale
                self.scrollView.contentOffset = clampedOffset
            }
        }
    }
}

// MARK: - Low-Memory EXIF-Normalized Decode & 1024px Square PNG Export

enum IconCropImageProcessor {
    /// Decodes user image data off-main-thread with EXIF orientation applied and max dimension capped
    /// so 48 MP HEIC/RAW photos never spike memory while remaining crisp for zooming.
    nonisolated static func decodeUprightImage(from data: Data, maxPixelSize: Int = 4096) throws -> UIImage {
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw PatchError.invalidCustomIcon("无法解码所选图片，请确认是有效的 PNG / JPEG / HEIC 图片。")
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              cgImage.width > 0, cgImage.height > 0 else {
            throw PatchError.invalidCustomIcon("无法解析所选图片的图像内容，请更换一张图片。")
        }
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
    }

    /// Encodes the normalized upright image for future re-cropping, preserving alpha for transparent PNGs
    /// instead of flattening transparency onto white JPEG pixels.
    nonisolated static func encodePreservedSource(from image: UIImage) -> Data? {
        if let cgImage = image.cgImage {
            switch cgImage.alphaInfo {
            case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly:
                return image.pngData()
            default:
                break
            }
        }
        return image.jpegData(compressionQuality: 0.90) ?? image.pngData()
    }

    /// Crops `cropRect` (in upright pixel coordinates of `cgImage`) and renders a crisp opaque sRGB square PNG.
    nonisolated static func renderCroppedSquarePNG(
        from cgImage: CGImage,
        cropRect: CGRect,
        outputPixelSize: Int = 1024
    ) throws -> Data {
        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        guard imgW > 0, imgH > 0 else {
            throw PatchError.invalidCustomIcon("源图片尺寸无效。")
        }

        let intRect = CGRect(
            x: floor(min(max(0, cropRect.origin.x), max(0, imgW - 1))),
            y: floor(min(max(0, cropRect.origin.y), max(0, imgH - 1))),
            width: max(1, round(min(cropRect.size.width, imgW))),
            height: max(1, round(min(cropRect.size.height, imgH)))
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        let croppedCG = cgImage.cropping(to: intRect) ?? cgImage

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: outputPixelSize,
                  height: outputPixelSize,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            throw PatchError.invalidCustomIcon("无法创建图标渲染画布。")
        }

        let fullRect = CGRect(x: 0, y: 0, width: outputPixelSize, height: outputPixelSize)
        // Match AppIconGenerator opaque dark backdrop for transparent PNGs.
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.055, 0.071, 0.094, 1.0])!)
        ctx.fill(fullRect)
        ctx.interpolationQuality = .high
        ctx.draw(croppedCG, in: fullRect)

        guard let rendered = ctx.makeImage() else {
            throw PatchError.invalidCustomIcon("生成裁切图标失败。")
        }

        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            outData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw PatchError.invalidCustomIcon("创建 PNG 编码器失败。")
        }
        CGImageDestinationAddImage(dest, rendered, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw PatchError.invalidCustomIcon("编码裁切图标 PNG 失败。")
        }
        return outData as Data
    }
}
