import AVFoundation
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import PDFKit
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Vision

// MARK: - Shared Toolbox Theme & Media Utilities

enum ToolboxMediaError: LocalizedError {
    case invalidImageData
    case photoLibraryDenied
    case foregroundMaskUnavailable
    case encodingFailed(String)
    case pdfLoadFailed
    case noVideoFrames
    case noQRCodeFound
    case cameraUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "Không thể đọc dữ liệu ảnh hợp lệ."
        case .photoLibraryDenied:
            return "Chưa được cấp quyền lưu vào Thư viện Ảnh. Hãy bật quyền trong Cài đặt."
        case .foregroundMaskUnavailable:
            return "Không phát hiện được chủ thể nổi bật trong ảnh này."
        case .encodingFailed(let reason):
            return "Không thể xuất tệp: \(reason)"
        case .pdfLoadFailed:
            return "Không thể mở tệp PDF đã chọn."
        case .noVideoFrames:
            return "Không trích xuất được khung hình từ đoạn video đã chọn."
        case .noQRCodeFound:
            return "Không tìm thấy mã QR nào trong ảnh đã chọn."
        case .cameraUnavailable:
            return "Camera không khả dụng trên thiết bị này."
        }
    }
}

enum ToolboxMediaUtilities {
    static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: max(0, bytes))
    }

    static func normalizedImage(_ image: UIImage, maxDimension: CGFloat? = nil) -> UIImage {
        autoreleasepool {
            let srcSize = image.size
            guard srcSize.width > 0, srcSize.height > 0 else { return image }
            let scaleFactor: CGFloat
            if let maxDim = maxDimension, maxDim > 0 {
                let longest = max(srcSize.width, srcSize.height)
                scaleFactor = longest > maxDim ? (maxDim / longest) : 1.0
            } else {
                scaleFactor = 1.0
            }
            let targetSize = CGSize(
                width: max(1, (srcSize.width * scaleFactor).rounded()),
                height: max(1, (srcSize.height * scaleFactor).rounded())
            )
            if image.imageOrientation == .up, scaleFactor == 1.0, image.scale == 1.0, image.cgImage != nil {
                return image
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = false
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            return renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: targetSize))
            }
        }
    }

    static func decodeDownsampledImage(from data: Data, maxPixelSize: Int) -> UIImage? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                return UIImage(data: data)
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize)
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return UIImage(cgImage: cg)
            }
            return UIImage(data: data)
        }
    }

    static func imageHasAlpha(_ image: UIImage) -> Bool {
        guard let alphaInfo = image.cgImage?.alphaInfo else { return false }
        switch alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly:
            return true
        default:
            return false
        }
    }

    static func saveImageDataToPhotos(_ data: Data, utType: UTType, filename: String) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ToolboxMediaError.photoLibraryDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.uniformTypeIdentifier = utType.identifier
            options.originalFilename = filename
            request.addResource(with: .photo, data: data, options: options)
        }
    }

    struct PhotoExportItem: Sendable {
        let data: Data
        let utType: UTType
        let filename: String
    }

    static func saveBatchImageDataToPhotos(_ items: [PhotoExportItem]) async throws {
        guard !items.isEmpty else { return }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ToolboxMediaError.photoLibraryDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            for item in items {
                autoreleasepool {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.uniformTypeIdentifier = item.utType.identifier
                    options.originalFilename = item.filename
                    request.addResource(with: .photo, data: item.data, options: options)
                }
            }
        }
    }

    static func writeTempExportFile(data: Data, filename: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_toolbox_exports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = filename.replacingOccurrences(of: "/", with: "_")
        let url = dir.appendingPathComponent(safeName)
        try? FileManager.default.removeItem(at: url)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func loadPickedData(from url: URL) -> Data? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        return try? Data(contentsOf: url)
    }
}

private struct ToolboxPickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("meine_toolbox_video_picks", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = dir.appendingPathComponent("vid_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

struct ToolboxCheckerboardView: View {
    var tileSize: CGFloat = 12

    var body: some View {
        Canvas { context, size in
            let light = Color(white: 0.92)
            let dark = Color(white: 0.80)
            let cols = Int(ceil(size.width / tileSize))
            let rows = Int(ceil(size.height / tileSize))
            for row in 0..<rows {
                for col in 0..<cols {
                    let rect = CGRect(
                        x: CGFloat(col) * tileSize,
                        y: CGFloat(row) * tileSize,
                        width: tileSize,
                        height: tileSize
                    )
                    context.fill(Path(rect), with: .color((row + col).isMultiple(of: 2) ? light : dark))
                }
            }
        }
    }
}

struct ToolboxStatusBanner: View {
    let text: String
    var isError: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? Color.orange : Color.green)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            (isError ? Color.orange : Color.green).opacity(0.14),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder((isError ? Color.orange : Color.green).opacity(0.32), lineWidth: 0.75)
        )
    }
}

private struct ToolboxSharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

// MARK: - 1. Subject Cutout Engine & View (Cắt ảnh theo chủ thể AI)

enum CutoutBackgroundPreset: String, CaseIterable, Identifiable {
    case transparent
    case pureWhite
    case obsidian
    case skyPastel
    case sunsetGradient
    case auroraGradient
    case customSolid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .transparent: return "Trong suốt"
        case .pureWhite: return "Trắng"
        case .obsidian: return "Đen"
        case .skyPastel: return "Xanh dịu"
        case .sunsetGradient: return "Hoàng hôn"
        case .auroraGradient: return "Cực quang"
        case .customSolid: return "Tự chọn"
        }
    }
}

enum SubjectCutoutEngine {
    static func extractForeground(from sourceImage: UIImage) throws -> (image: UIImage, usedFallback: Bool) {
        try autoreleasepool {
            let normalized = ToolboxMediaUtilities.normalizedImage(sourceImage, maxDimension: 2200)
            guard let cgInput = normalized.cgImage else {
                throw ToolboxMediaError.invalidImageData
            }
            let ciInput = CIImage(cgImage: cgInput)
            let handler = VNImageRequestHandler(ciImage: ciInput, options: [:])

            // Primary: iOS 17+ VNGenerateForegroundInstanceMaskRequest
            let fgRequest = VNGenerateForegroundInstanceMaskRequest()
            do {
                try handler.perform([fgRequest])
                if let observation = fgRequest.results?.first, !observation.allInstances.isEmpty {
                    let maskPixelBuffer = try observation.generateScaledMaskForImage(
                        forInstances: observation.allInstances,
                        from: handler
                    )
                    let ciMask = CIImage(cvPixelBuffer: maskPixelBuffer)
                    if let cutout = compositeMask(ciInput: ciInput, ciMask: ciMask) {
                        return (cutout, false)
                    }
                }
            } catch {
                // Fall through to person segmentation fallback
            }

            // Fallback: VNGeneratePersonSegmentationRequest
            let personRequest = VNGeneratePersonSegmentationRequest()
            personRequest.qualityLevel = .accurate
            personRequest.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try handler.perform([personRequest])
            if let maskBuffer = personRequest.results?.first?.pixelBuffer {
                let ciMask = CIImage(cvPixelBuffer: maskBuffer)
                if let cutout = compositeMask(ciInput: ciInput, ciMask: ciMask) {
                    return (cutout, true)
                }
            }

            throw ToolboxMediaError.foregroundMaskUnavailable
        }
    }

    private static func compositeMask(ciInput: CIImage, ciMask: CIImage) -> UIImage? {
        let inputExtent = ciInput.extent
        let maskExtent = ciMask.extent
        guard maskExtent.width > 0, maskExtent.height > 0, inputExtent.width > 0, inputExtent.height > 0 else {
            return nil
        }
        let sx = inputExtent.width / maskExtent.width
        let sy = inputExtent.height / maskExtent.height
        let alignedMask = ciMask
            .transformed(by: CGAffineTransform(translationX: -maskExtent.origin.x, y: -maskExtent.origin.y))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: inputExtent.origin.x, y: inputExtent.origin.y))
            .cropped(to: inputExtent)

        let blend = CIFilter.blendWithMask()
        blend.inputImage = ciInput
        blend.backgroundImage = CIImage(color: .clear).cropped(to: inputExtent)
        blend.maskImage = alignedMask

        guard let output = blend.outputImage,
              let cgOut = ToolboxMediaUtilities.sharedCIContext.createCGImage(output, from: inputExtent) else {
            return nil
        }
        return UIImage(cgImage: cgOut, scale: 1.0, orientation: .up)
    }

    static func renderComposite(
        cutout: UIImage,
        preset: CutoutBackgroundPreset,
        customColor: UIColor
    ) -> UIImage {
        if preset == .transparent { return cutout }
        return autoreleasepool {
            let size = cutout.size
            guard size.width > 0, size.height > 0 else { return cutout }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            return renderer.image { ctx in
                let rect = CGRect(origin: .zero, size: size)
                switch preset {
                case .transparent:
                    break
                case .pureWhite:
                    UIColor.white.setFill()
                    ctx.fill(rect)
                case .obsidian:
                    UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1).setFill()
                    ctx.fill(rect)
                case .skyPastel:
                    UIColor(red: 0.86, green: 0.94, blue: 0.99, alpha: 1).setFill()
                    ctx.fill(rect)
                case .customSolid:
                    customColor.setFill()
                    ctx.fill(rect)
                case .sunsetGradient:
                    drawLinearGradient(
                        in: ctx.cgContext,
                        rect: rect,
                        colors: [
                            UIColor(red: 1.0, green: 0.56, blue: 0.42, alpha: 1).cgColor,
                            UIColor(red: 0.62, green: 0.30, blue: 0.72, alpha: 1).cgColor
                        ]
                    )
                case .auroraGradient:
                    drawLinearGradient(
                        in: ctx.cgContext,
                        rect: rect,
                        colors: [
                            UIColor(red: 0.09, green: 0.15, blue: 0.28, alpha: 1).cgColor,
                            UIColor(red: 0.11, green: 0.58, blue: 0.66, alpha: 1).cgColor,
                            UIColor(red: 0.42, green: 0.85, blue: 0.72, alpha: 1).cgColor
                        ]
                    )
                }
                cutout.draw(in: rect)
            }
        }
    }

    private static func drawLinearGradient(in cgContext: CGContext, rect: CGRect, colors: [CGColor]) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: nil) else {
            return
        }
        cgContext.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: rect.width, y: rect.height),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
}

struct SubjectCutoutToolView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var originalImage: UIImage?
    @State private var cutoutImage: UIImage?
    @State private var compositedImage: UIImage?
    @State private var showOriginal = false
    @State private var backgroundPreset: CutoutBackgroundPreset = .transparent
    @State private var customBackgroundColor: Color = Color(hex: "#177A94")
    @State private var isProcessing = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var sharePayload: ToolboxSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                importBar

                previewCard

                if cutoutImage != nil {
                    backgroundControlsCard
                    exportActionsCard
                }

                if let statusMessage {
                    ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                }
            }
            .padding(16)
        }
        .background(Color.clear)
        .navigationTitle("Cắt chủ thể AI")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onChange(of: photoPickerItem) { _, newItem in
            guard let newItem else { return }
            loadImageFromPicker(newItem)
        }
        .onChange(of: backgroundPreset) { _, _ in
            refreshComposite()
        }
        .onChange(of: customBackgroundColor) { _, _ in
            if backgroundPreset == .customSolid {
                refreshComposite()
            }
        }
        .sheet(isPresented: $showFileImporter) {
            DocumentPicker(contentTypes: [.image]) { url in
                if let data = ToolboxMediaUtilities.loadPickedData(from: url),
                   let img = UIImage(data: data) {
                    applySourceImage(img)
                } else {
                    setStatus("Không thể mở tệp ảnh đã chọn.", error: true)
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var importBar: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $photoPickerItem, matching: .images) {
                Label("Chọn từ Ảnh", systemImage: "photo.on.rectangle.angled")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
            }
            .buttonStyle(.plain)

            Button {
                showFileImporter = true
            } label: {
                Label("Chọn Tệp", systemImage: "folder")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var previewCard: some View {
        VStack(spacing: 12) {
            ZStack {
                ToolboxCheckerboardView(tileSize: 12)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if let displayImage = (showOriginal ? originalImage : (compositedImage ?? cutoutImage ?? originalImage)) {
                    Image(uiImage: displayImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 340)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(6)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "person.and.background.dotted")
                            .font(.system(size: 42, weight: .light))
                            .foregroundStyle(accent)
                        Text("Chọn ảnh để tách chủ thể tự động 100% Offline")
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)
                        Text("Hỗ trợ Vision Foreground Mask & tách người thông minh")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(28)
                }

                if isProcessing {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.ultraThinMaterial)
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.large)
                        Text("Đang phân tách chủ thể bằng AI Offline…")
                            .font(.footnote.weight(.semibold))
                    }
                }
            }
            .frame(minHeight: 240, maxHeight: 360)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )

            if cutoutImage != nil {
                Picker("Chế độ xem", selection: $showOriginal) {
                    Text("Đã tách nền").tag(false)
                    Text("Ảnh gốc").tag(true)
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var backgroundControlsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nền đầu ra")
                .font(.subheadline.weight(.semibold))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CutoutBackgroundPreset.allCases) { preset in
                        let selected = backgroundPreset == preset
                        Button {
                            HapticTap.selection()
                            backgroundPreset = preset
                        } label: {
                            Text(preset.title)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    selected ? accent : Color.primary.opacity(0.08),
                                    in: Capsule()
                                )
                                .foregroundStyle(selected ? (app?.theme.filledAccentInkColor ?? .white) : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if backgroundPreset == .customSolid {
                ColorPicker("Chọn màu nền tùy chỉnh", selection: $customBackgroundColor, supportsOpacity: false)
                    .font(.subheadline)
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var exportActionsCard: some View {
        HStack(spacing: 10) {
            Button {
                saveResultToPhotos()
            } label: {
                Label("Lưu PNG vào Ảnh", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
            }
            .buttonStyle(.plain)

            Button {
                exportResultFile()
            } label: {
                Label("Lưu File / Chia sẻ", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func loadImageFromPicker(_ item: PhotosPickerItem) {
        isProcessing = true
        statusMessage = nil
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let img = UIImage(data: data) else {
                    await MainActor.run {
                        isProcessing = false
                        setStatus("Không thể tải ảnh từ thư viện.", error: true)
                    }
                    return
                }
                await MainActor.run {
                    applySourceImage(img)
                }
            } catch {
                await MainActor.run {
                    isProcessing = false
                    setStatus(error.localizedDescription, error: true)
                }
            }
        }
    }

    private func applySourceImage(_ image: UIImage) {
        originalImage = ToolboxMediaUtilities.normalizedImage(image, maxDimension: 2200)
        cutoutImage = nil
        compositedImage = nil
        showOriginal = false
        isProcessing = true
        statusMessage = nil

        let input = image
        let preset = backgroundPreset
        let customUIColor = UIColor(customBackgroundColor)

        Task.detached(priority: .userInitiated) {
            do {
                let result = try SubjectCutoutEngine.extractForeground(from: input)
                let composed = SubjectCutoutEngine.renderComposite(
                    cutout: result.image,
                    preset: preset,
                    customColor: customUIColor
                )
                await MainActor.run {
                    self.cutoutImage = result.image
                    self.compositedImage = composed
                    self.isProcessing = false
                    HapticTap.success()
                    let modeNote = result.usedFallback
                        ? "Đã tách nền (chế độ phân tách người)."
                        : "Đã tách chủ thể sắc nét bằng Vision Foreground Mask."
                    self.setStatus(modeNote, error: false)
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.warning()
                    self.setStatus(error.localizedDescription, error: true)
                }
            }
        }
    }

    private func refreshComposite() {
        guard let cutout = cutoutImage else { return }
        let preset = backgroundPreset
        let uiColor = UIColor(customBackgroundColor)
        Task.detached(priority: .userInitiated) {
            let rendered = SubjectCutoutEngine.renderComposite(cutout: cutout, preset: preset, customColor: uiColor)
            await MainActor.run {
                self.compositedImage = rendered
            }
        }
    }

    private func saveResultToPhotos() {
        guard let image = compositedImage ?? cutoutImage,
              let pngData = image.pngData() else {
            setStatus("Không tạo được dữ liệu PNG.", error: true)
            return
        }
        Task {
            do {
                let name = "meine_cutout_\(Int(Date().timeIntervalSince1970)).png"
                try await ToolboxMediaUtilities.saveImageDataToPhotos(pngData, utType: .png, filename: name)
                await MainActor.run {
                    HapticTap.success()
                    setStatus("Đã lưu ảnh PNG (\(ToolboxMediaUtilities.formatBytes(Int64(pngData.count)))) vào Thư viện Ảnh.", error: false)
                }
            } catch {
                await MainActor.run {
                    HapticTap.warning()
                    setStatus(error.localizedDescription, error: true)
                }
            }
        }
    }

    private func exportResultFile() {
        guard let image = compositedImage ?? cutoutImage,
              let pngData = image.pngData() else {
            setStatus("Không tạo được dữ liệu PNG.", error: true)
            return
        }
        do {
            let url = try ToolboxMediaUtilities.writeTempExportFile(
                data: pngData,
                filename: "meine_cutout_\(Int(Date().timeIntervalSince1970)).png"
            )
            sharePayload = ToolboxSharePayload(items: [url])
        } catch {
            setStatus(error.localizedDescription, error: true)
        }
    }

    private func setStatus(_ text: String, error: Bool) {
        statusMessage = text
        statusIsError = error
    }
}

// MARK: - 2. Grid Crop Engine & View (Cắt lưới ảnh)

struct GridCropTile: Identifiable {
    let id = UUID()
    let index: Int
    let row: Int
    let col: Int
    let image: UIImage
}

enum GridCropPreset: String, CaseIterable, Identifiable {
    case g2x2 = "2×2"
    case g3x3 = "3×3"
    case g3x1 = "3×1"
    case g1x3 = "1×3"
    case g2x3 = "2×3"

    var id: String { rawValue }

    var rows: Int {
        switch self {
        case .g2x2: return 2
        case .g3x3: return 3
        case .g3x1: return 3
        case .g1x3: return 1
        case .g2x3: return 2
        }
    }

    var cols: Int {
        switch self {
        case .g2x2: return 2
        case .g3x3: return 3
        case .g3x1: return 1
        case .g1x3: return 3
        case .g2x3: return 3
        }
    }
}

enum GridCropEngine {
    static func crop(image: UIImage, rows: Int, cols: Int) -> [GridCropTile] {
        let safeRows = max(1, min(6, rows))
        let safeCols = max(1, min(6, cols))
        let normalized = ToolboxMediaUtilities.normalizedImage(image, maxDimension: 4096)
        guard let cgImage = normalized.cgImage else { return [] }

        let totalW = cgImage.width
        let totalH = cgImage.height
        guard totalW >= safeCols, totalH >= safeRows else { return [] }

        var tiles: [GridCropTile] = []
        tiles.reserveCapacity(safeRows * safeCols)

        var idx = 1
        for r in 0..<safeRows {
            let y0 = Int((Double(r) * Double(totalH) / Double(safeRows)).rounded(.down))
            let y1 = (r == safeRows - 1) ? totalH : Int((Double(r + 1) * Double(totalH) / Double(safeRows)).rounded(.down))
            let tileH = max(1, y1 - y0)

            for c in 0..<safeCols {
                autoreleasepool {
                    let x0 = Int((Double(c) * Double(totalW) / Double(safeCols)).rounded(.down))
                    let x1 = (c == safeCols - 1) ? totalW : Int((Double(c + 1) * Double(totalW) / Double(safeCols)).rounded(.down))
                    let tileW = max(1, x1 - x0)

                    let cropRect = CGRect(x: x0, y: y0, width: tileW, height: tileH)
                    if let croppedCG = cgImage.cropping(to: cropRect) {
                        let tileImg = UIImage(cgImage: croppedCG, scale: 1.0, orientation: .up)
                        tiles.append(GridCropTile(index: idx, row: r, col: c, image: tileImg))
                    }
                    idx += 1
                }
            }
        }
        return tiles
    }
}

struct GridCropToolView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var sourceImage: UIImage?
    @State private var rows: Int = 3
    @State private var cols: Int = 3
    @State private var croppedTiles: [GridCropTile] = []
    @State private var isProcessing = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var sharePayload: ToolboxSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $photoPickerItem, matching: .images) {
                        Label("Chọn ảnh", systemImage: "photo.on.rectangle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Chọn Tệp", systemImage: "folder")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                gridOverlayPreviewCard

                controlsCard

                if !croppedTiles.isEmpty {
                    croppedResultCard
                }

                if let statusMessage {
                    ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                }
            }
            .padding(16)
        }
        .background(Color.clear)
        .navigationTitle("Cắt lưới ảnh")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onChange(of: photoPickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        sourceImage = ToolboxMediaUtilities.normalizedImage(img, maxDimension: 3600)
                        croppedTiles = []
                        statusMessage = nil
                    }
                }
            }
        }
        .sheet(isPresented: $showFileImporter) {
            DocumentPicker(contentTypes: [.image]) { url in
                if let data = ToolboxMediaUtilities.loadPickedData(from: url),
                   let img = UIImage(data: data) {
                    sourceImage = ToolboxMediaUtilities.normalizedImage(img, maxDimension: 3600)
                    croppedTiles = []
                    statusMessage = nil
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var gridOverlayPreviewCard: some View {
        VStack(spacing: 8) {
            if let sourceImage {
                GeometryReader { geo in
                    let fitted = aspectFittedRect(imageSize: sourceImage.size, container: geo.size)
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: sourceImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)

                        // Live grid overlay directly over exact fitted image bounds
                        Canvas { context, _ in
                            let strokeColor = Color.white.opacity(0.92)
                            let shadowColor = Color.black.opacity(0.45)

                            var border = Path()
                            border.addRect(fitted)
                            context.stroke(border, with: .color(shadowColor), lineWidth: 3)
                            context.stroke(border, with: .color(strokeColor), lineWidth: 1.5)

                            if cols > 1 {
                                for c in 1..<cols {
                                    let x = fitted.minX + fitted.width * CGFloat(c) / CGFloat(cols)
                                    var line = Path()
                                    line.move(to: CGPoint(x: x, y: fitted.minY))
                                    line.addLine(to: CGPoint(x: x, y: fitted.maxY))
                                    context.stroke(line, with: .color(shadowColor), lineWidth: 3)
                                    context.stroke(line, with: .color(strokeColor), lineWidth: 1.5)
                                }
                            }
                            if rows > 1 {
                                for r in 1..<rows {
                                    let y = fitted.minY + fitted.height * CGFloat(r) / CGFloat(rows)
                                    var line = Path()
                                    line.move(to: CGPoint(x: fitted.minX, y: y))
                                    line.addLine(to: CGPoint(x: fitted.maxX, y: y))
                                    context.stroke(line, with: .color(shadowColor), lineWidth: 3)
                                    context.stroke(line, with: .color(strokeColor), lineWidth: 1.5)
                                }
                            }
                        }

                        // Tile index badges
                        ForEach(0..<(rows * cols), id: \.self) { index in
                            let r = index / cols
                            let c = index % cols
                            let cellW = fitted.width / CGFloat(cols)
                            let cellH = fitted.height / CGFloat(rows)
                            Text("\(index + 1)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.55), in: Capsule())
                                .position(
                                    x: fitted.minX + cellW * (CGFloat(c) + 0.5),
                                    y: fitted.minY + cellH * (CGFloat(r) + 0.5)
                                )
                        }
                    }
                }
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "square.grid.3x3")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(accent)
                    Text("Chọn ảnh để chia lưới Instagram / ghép mảnh")
                        .font(.subheadline.weight(.medium))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 200)
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mẫu lưới nhanh")
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 8) {
                ForEach(GridCropPreset.allCases) { preset in
                    let isSelected = rows == preset.rows && cols == preset.cols
                    Button {
                        HapticTap.selection()
                        rows = preset.rows
                        cols = preset.cols
                    } label: {
                        Text(preset.rawValue)
                            .font(.caption.weight(.bold).monospacedDigit())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                isSelected ? accent : Color.primary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .foregroundStyle(isSelected ? (app?.theme.filledAccentInkColor ?? .white) : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Stepper("Số hàng (Rows): \(rows)", value: $rows, in: 1...6)
                .font(.subheadline)
            Stepper("Số cột (Cols): \(cols)", value: $cols, in: 1...6)
                .font(.subheadline)

            Button {
                runCrop()
            } label: {
                HStack {
                    if isProcessing { ProgressView().tint(app?.theme.filledAccentInkColor ?? .white) }
                    Text("Cắt thành \(rows * cols) mảnh (\(rows)×\(cols))")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(sourceImage == nil ? Color.gray.opacity(0.35) : accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
            }
            .buttonStyle(.plain)
            .disabled(sourceImage == nil || isProcessing)
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var croppedResultCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Kết quả (\(croppedTiles.count) mảnh)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("Nhấn mảnh để chia sẻ")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: max(1, min(cols, 4)))
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(croppedTiles) { tile in
                    Button {
                        shareSingleTile(tile)
                    } label: {
                        ZStack(alignment: .topLeading) {
                            Image(uiImage: tile.image)
                                .resizable()
                                .scaledToFill()
                                .frame(minHeight: 72, maxHeight: 110)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            Text("\(tile.index)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.6), in: Capsule())
                                .padding(4)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                Button {
                    saveAllTilesToPhotos()
                } label: {
                    Label("Lưu tất cả vào Ảnh", systemImage: "square.and.arrow.down.on.square")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(.plain)

                Button {
                    shareAllTiles()
                } label: {
                    Label("Chia sẻ tất cả", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private func aspectFittedRect(imageSize: CGSize, container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }

    private func runCrop() {
        guard let sourceImage else { return }
        isProcessing = true
        statusMessage = nil
        let r = rows
        let c = cols
        Task.detached(priority: .userInitiated) {
            let tiles = GridCropEngine.crop(image: sourceImage, rows: r, cols: c)
            await MainActor.run {
                self.croppedTiles = tiles
                self.isProcessing = false
                HapticTap.success()
                self.statusIsError = false
                self.statusMessage = "Đã cắt xong \(tiles.count) mảnh lưới \(r)×\(c)."
            }
        }
    }

    private func saveAllTilesToPhotos() {
        let tiles = croppedTiles
        guard !tiles.isEmpty else { return }
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            let stamp = Int(Date().timeIntervalSince1970)
            var items: [ToolboxMediaUtilities.PhotoExportItem] = []
            for tile in tiles {
                autoreleasepool {
                    if let data = tile.image.pngData() {
                        items.append(ToolboxMediaUtilities.PhotoExportItem(
                            data: data,
                            utType: .png,
                            filename: "meine_grid_\(stamp)_\(tile.index).png"
                        ))
                    }
                }
            }
            do {
                try await ToolboxMediaUtilities.saveBatchImageDataToPhotos(items)
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.success()
                    self.statusIsError = false
                    self.statusMessage = "Đã lưu đủ \(items.count) ảnh vào Thư viện Ảnh."
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.warning()
                    self.statusIsError = true
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func shareSingleTile(_ tile: GridCropTile) {
        guard let data = tile.image.pngData() else { return }
        if let url = try? ToolboxMediaUtilities.writeTempExportFile(data: data, filename: "meine_grid_tile_\(tile.index).png") {
            sharePayload = ToolboxSharePayload(items: [url])
        }
    }

    private func shareAllTiles() {
        let stamp = Int(Date().timeIntervalSince1970)
        var urls: [URL] = []
        for tile in croppedTiles {
            autoreleasepool {
                if let data = tile.image.pngData(),
                   let url = try? ToolboxMediaUtilities.writeTempExportFile(data: data, filename: "meine_grid_\(stamp)_\(tile.index).png") {
                    urls.append(url)
                }
            }
        }
        guard !urls.isEmpty else { return }
        sharePayload = ToolboxSharePayload(items: urls)
    }
}

// MARK: - 3. Image & PDF Compression Engine & View (Nén ảnh & Nén PDF)

enum ImageCompressionFormat: String, CaseIterable, Identifiable {
    case jpeg = "JPEG"
    case heic = "HEIC"
    case png = "PNG"

    var id: String { rawValue }

    var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .heic: return .heic
        case .png: return .png
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .png: return "png"
        }
    }
}

enum ImageMaxEdgeOption: Int, CaseIterable, Identifiable {
    case original = 0
    case px2048 = 2048
    case px1600 = 1600
    case px1280 = 1280
    case px800 = 800

    var id: Int { rawValue }

    var label: String {
        self == .original ? "Gốc" : "\(rawValue)px"
    }

    var maxEdge: CGFloat? {
        self == .original ? nil : CGFloat(rawValue)
    }
}

struct ImageCompressionOutput {
    let data: Data
    let utType: UTType
    let fileExtension: String
    let width: Int
    let height: Int
    let previewImage: UIImage?
}

struct PDFCompressionOutput {
    let data: Data
    let fileURL: URL
    let pageCount: Int
    let originalBytes: Int64
    let compressedBytes: Int64
}

enum MediaCompressionEngine {
    static func compressImage(
        sourceData: Data,
        format: ImageCompressionFormat,
        quality: Double,
        maxEdge: CGFloat?
    ) throws -> ImageCompressionOutput {
        try autoreleasepool {
            guard let rawImage = UIImage(data: sourceData) else {
                throw ToolboxMediaError.invalidImageData
            }
            let resized = ToolboxMediaUtilities.normalizedImage(rawImage, maxDimension: maxEdge)
            guard let cgImage = resized.cgImage else {
                throw ToolboxMediaError.invalidImageData
            }
            let clampedQuality = min(max(quality, 0.1), 1.0)

            var chosenType = format.utType
            var chosenExt = format.fileExtension
            let mutableData = NSMutableData()

            var destination = CGImageDestinationCreateWithData(
                mutableData,
                chosenType.identifier as CFString,
                1,
                nil
            )

            // Graceful fallback if HEIC hardware encoder is unavailable (e.g. simulator)
            if destination == nil, format == .heic {
                chosenType = .jpeg
                chosenExt = "jpg"
                destination = CGImageDestinationCreateWithData(
                    mutableData,
                    UTType.jpeg.identifier as CFString,
                    1,
                    nil
                )
            }

            guard let dest = destination else {
                throw ToolboxMediaError.encodingFailed("Không khởi tạo được bộ mã hóa ảnh.")
            }

            var props: [CFString: Any] = [:]
            if chosenType != .png {
                props[kCGImageDestinationLossyCompressionQuality] = clampedQuality
            }
            CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
            guard CGImageDestinationFinalize(dest) else {
                throw ToolboxMediaError.encodingFailed("Ghi ảnh nén thất bại.")
            }

            let outData = mutableData as Data
            let preview = ToolboxMediaUtilities.decodeDownsampledImage(from: outData, maxPixelSize: 1200)
            return ImageCompressionOutput(
                data: outData,
                utType: chosenType,
                fileExtension: chosenExt,
                width: cgImage.width,
                height: cgImage.height,
                previewImage: preview
            )
        }
    }

    static func compressPDF(
        url: URL,
        dpi: Int,
        jpegQuality: Double,
        onProgress: @Sendable @escaping (Double) -> Void
    ) throws -> PDFCompressionOutput {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        let originalBytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        guard let document = PDFDocument(url: url), document.pageCount > 0 else {
            throw ToolboxMediaError.pdfLoadFailed
        }

        let pageCount = document.pageCount
        let scale = max(0.5, CGFloat(dpi) / 72.0)
        let quality = CGFloat(min(max(jpegQuality, 0.3), 0.9))

        let defaultBounds = document.page(at: 0)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 595, height: 842)
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: defaultBounds)

        let compressedData = pdfRenderer.pdfData { pdfContext in
            for idx in 0..<pageCount {
                autoreleasepool {
                    guard let page = document.page(at: idx) else { return }
                    let mediaBox = page.bounds(for: .mediaBox)
                    guard mediaBox.width > 1, mediaBox.height > 1 else { return }

                    let maxRenderEdge: CGFloat = 3400
                    let rawW = mediaBox.width * scale
                    let rawH = mediaBox.height * scale
                    let clampFactor = min(1.0, maxRenderEdge / max(rawW, rawH))
                    let pixelSize = CGSize(
                        width: max(1, (rawW * clampFactor).rounded()),
                        height: max(1, (rawH * clampFactor).rounded())
                    )

                    let imgFormat = UIGraphicsImageRendererFormat()
                    imgFormat.scale = 1.0
                    imgFormat.opaque = true
                    let pageImg = UIGraphicsImageRenderer(size: pixelSize, format: imgFormat).image { imgCtx in
                        UIColor.white.setFill()
                        imgCtx.fill(CGRect(origin: .zero, size: pixelSize))

                        let cg = imgCtx.cgContext
                        cg.saveGState()
                        cg.translateBy(x: 0, y: pixelSize.height)
                        cg.scaleBy(x: pixelSize.width / mediaBox.width, y: -pixelSize.height / mediaBox.height)
                        cg.translateBy(x: -mediaBox.origin.x, y: -mediaBox.origin.y)
                        page.draw(with: .mediaBox, to: cg)
                        cg.restoreGState()
                    }

                    pdfContext.beginPage(withBounds: CGRect(origin: .zero, size: mediaBox.size), pageInfo: [:])
                    if let jpegData = pageImg.jpegData(compressionQuality: quality),
                       let redecoded = UIImage(data: jpegData) {
                        redecoded.draw(in: CGRect(origin: .zero, size: mediaBox.size))
                    } else {
                        pageImg.draw(in: CGRect(origin: .zero, size: mediaBox.size))
                    }
                }
                onProgress(Double(idx + 1) / Double(pageCount))
            }
        }

        let baseName = url.deletingPathExtension().lastPathComponent
        let outURL = try ToolboxMediaUtilities.writeTempExportFile(
            data: compressedData,
            filename: "\(baseName)_compressed_\(dpi)dpi.pdf"
        )
        return PDFCompressionOutput(
            data: compressedData,
            fileURL: outURL,
            pageCount: pageCount,
            originalBytes: originalBytes,
            compressedBytes: Int64(compressedData.count)
        )
    }
}

struct MediaCompressionToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case image = "Nén Ảnh"
        case pdf = "Nén PDF"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var app: AppModel?
    @State private var mode: Mode = .image

    // Image state
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var showImageFileImporter = false
    @State private var sourceImageData: Data?
    @State private var originalImageDimensions: CGSize = .zero
    @State private var imageFormat: ImageCompressionFormat = .jpeg
    @State private var imageQuality: Double = 0.72
    @State private var maxEdgeOption: ImageMaxEdgeOption = .original
    @State private var imageOutput: ImageCompressionOutput?
    @State private var imageTask: Task<Void, Never>?

    // PDF state
    @State private var showPDFImporter = false
    @State private var selectedPDFURL: URL?
    @State private var selectedPDFSize: Int64 = 0
    @State private var selectedPDFPageCount: Int = 0
    @State private var pdfDPI: Int = 110
    @State private var pdfJPEGQuality: Double = 0.65
    @State private var pdfProgress: Double = 0
    @State private var pdfOutput: PDFCompressionOutput?

    @State private var isProcessing = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var sharePayload: ToolboxSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Chế độ nén", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                if mode == .image {
                    imageCompressionSection
                } else {
                    pdfCompressionSection
                }

                if let statusMessage {
                    ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                }
            }
            .padding(16)
        }
        .background(Color.clear)
        .navigationTitle("Nén ảnh & PDF")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onChange(of: photoPickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    await MainActor.run {
                        loadSourceImageData(data)
                    }
                }
            }
        }
        .onChange(of: imageFormat) { _, _ in scheduleImageCompression() }
        .onChange(of: imageQuality) { _, _ in scheduleImageCompression() }
        .onChange(of: maxEdgeOption) { _, _ in scheduleImageCompression() }
        .sheet(isPresented: $showImageFileImporter) {
            DocumentPicker(contentTypes: [.image]) { url in
                if let data = ToolboxMediaUtilities.loadPickedData(from: url) {
                    loadSourceImageData(data)
                }
            }
        }
        .sheet(isPresented: $showPDFImporter) {
            DocumentPicker(contentTypes: [.pdf]) { url in
                loadPDFMetadata(url)
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var imageCompressionSection: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                PhotosPicker(selection: $photoPickerItem, matching: .images) {
                    Label("Chọn Ảnh", systemImage: "photo")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(.plain)

                Button {
                    showImageFileImporter = true
                } label: {
                    Label("Chọn Tệp", systemImage: "folder")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if let output = imageOutput, let sourceData = sourceImageData {
                VStack(spacing: 12) {
                    if let preview = output.previewImage {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    sizeComparisonView(
                        originalBytes: Int64(sourceData.count),
                        compressedBytes: Int64(output.data.count),
                        detailLeft: "\(Int(originalImageDimensions.width))×\(Int(originalImageDimensions.height))",
                        detailRight: "\(output.width)×\(output.height) · \(output.fileExtension.uppercased())"
                    )
                }
                .padding(14)
                .meineSurface(.card, cornerRadius: 20)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(accent)
                    Text("Chọn ảnh để nén JPEG / HEIC / PNG & giảm dung lượng")
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(32)
                .meineSurface(.card, cornerRadius: 20)
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("Định dạng đầu ra")
                    .font(.subheadline.weight(.semibold))
                Picker("Định dạng", selection: $imageFormat) {
                    ForEach(ImageCompressionFormat.allCases) { fmt in
                        Text(fmt.rawValue).tag(fmt)
                    }
                }
                .pickerStyle(.segmented)

                if imageFormat != .png {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Chất lượng nén")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(Int((imageQuality * 100).rounded()))%")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(accent)
                        }
                        Slider(value: $imageQuality, in: 0.10...1.0, step: 0.05)
                    }
                } else {
                    Text("PNG nén không mất dữ liệu — giảm kích thước cạnh tối đa để thu nhỏ dung lượng hiệu quả.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Cạnh tối đa")
                        .font(.subheadline.weight(.medium))
                    HStack(spacing: 6) {
                        ForEach(ImageMaxEdgeOption.allCases) { opt in
                            let selected = maxEdgeOption == opt
                            Button {
                                HapticTap.selection()
                                maxEdgeOption = opt
                            } label: {
                                Text(opt.label)
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(selected ? accent : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .foregroundStyle(selected ? (app?.theme.filledAccentInkColor ?? .white) : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
            .meineSurface(.card, cornerRadius: 20)

            if let output = imageOutput {
                HStack(spacing: 10) {
                    Button {
                        saveCompressedImageToPhotos(output)
                    } label: {
                        Label("Lưu vào Ảnh", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        shareCompressedImage(output)
                    } label: {
                        Label("Chia sẻ / File", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var pdfCompressionSection: some View {
        VStack(spacing: 16) {
            Button {
                showPDFImporter = true
            } label: {
                Label(
                    selectedPDFURL == nil ? "Chọn tệp PDF từ Tệp" : "Đổi tệp PDF khác",
                    systemImage: "doc.richtext"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
            }
            .buttonStyle(.plain)

            if let url = selectedPDFURL {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        MeineIconBadge(systemName: "doc.fill", tint: .red, size: 40, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            Text("\(selectedPDFPageCount) trang · \(ToolboxMediaUtilities.formatBytes(selectedPDFSize))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    if let pdfOutput {
                        Divider()
                        sizeComparisonView(
                            originalBytes: pdfOutput.originalBytes,
                            compressedBytes: pdfOutput.compressedBytes,
                            detailLeft: "\(pdfOutput.pageCount) trang",
                            detailRight: "\(pdfDPI) DPI · Q\(Int(pdfJPEGQuality * 100))%"
                        )
                    }
                }
                .padding(14)
                .meineSurface(.card, cornerRadius: 20)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.zipper")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(accent)
                    Text("Chọn tệp PDF để nén lại theo DPI & chất lượng ảnh")
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(32)
                .meineSurface(.card, cornerRadius: 20)
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("Độ phân giải (DPI)")
                    .font(.subheadline.weight(.semibold))

                HStack(spacing: 8) {
                    ForEach([72, 110, 150, 200], id: \.self) { dpi in
                        let selected = pdfDPI == dpi
                        Button {
                            HapticTap.selection()
                            pdfDPI = dpi
                        } label: {
                            Text("\(dpi) DPI")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(selected ? accent : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(selected ? (app?.theme.filledAccentInkColor ?? .white) : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Chất lượng JPEG mỗi trang")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(Int((pdfJPEGQuality * 100).rounded()))%")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    Slider(value: $pdfJPEGQuality, in: 0.30...0.90, step: 0.05)
                }

                if isProcessing {
                    ProgressView(value: pdfProgress) {
                        Text("Đang nén PDF (\(Int((pdfProgress * 100).rounded()))%)…")
                            .font(.caption.weight(.medium))
                    }
                }

                Button {
                    runPDFCompression()
                } label: {
                    Text(isProcessing ? "Đang xử lý…" : "Bắt đầu nén PDF")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(selectedPDFURL == nil ? Color.gray.opacity(0.35) : accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(.plain)
                .disabled(selectedPDFURL == nil || isProcessing)

                if let pdfOutput {
                    Button {
                        sharePayload = ToolboxSharePayload(items: [pdfOutput.fileURL])
                    } label: {
                        Label("Lưu vào Tệp / Chia sẻ PDF đã nén", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .meineSurface(.card, cornerRadius: 20)
        }
    }

    private func sizeComparisonView(
        originalBytes: Int64,
        compressedBytes: Int64,
        detailLeft: String,
        detailRight: String
    ) -> some View {
        let delta = originalBytes > 0
            ? Double(originalBytes - compressedBytes) / Double(originalBytes) * 100.0
            : 0.0
        let saved = delta >= 0

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Gốc")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(ToolboxMediaUtilities.formatBytes(originalBytes))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                Text(detailLeft)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text("Sau nén")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(ToolboxMediaUtilities.formatBytes(compressedBytes))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(saved ? .green : .orange)
                Text(detailRight)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(saved ? String(format: "-%.1f%%", delta) : String(format: "+%.1f%%", abs(delta)))
                .font(.caption.weight(.bold).monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background((saved ? Color.green : Color.orange).opacity(0.16), in: Capsule())
                .foregroundStyle(saved ? Color.green : Color.orange)
        }
    }

    private func loadSourceImageData(_ data: Data) {
        sourceImageData = data
        statusMessage = nil
        if let img = UIImage(data: data) {
            originalImageDimensions = CGSize(
                width: img.size.width * img.scale,
                height: img.size.height * img.scale
            )
        }
        scheduleImageCompression()
    }

    private func scheduleImageCompression() {
        imageTask?.cancel()
        guard let data = sourceImageData else { return }
        let fmt = imageFormat
        let q = imageQuality
        let edge = maxEdgeOption.maxEdge

        imageTask = Task {
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .userInitiated) {
                try? MediaCompressionEngine.compressImage(sourceData: data, format: fmt, quality: q, maxEdge: edge)
            }.value
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.imageOutput = result
            }
        }
    }

    private func saveCompressedImageToPhotos(_ output: ImageCompressionOutput) {
        Task {
            do {
                let name = "meine_compressed_\(Int(Date().timeIntervalSince1970)).\(output.fileExtension)"
                try await ToolboxMediaUtilities.saveImageDataToPhotos(output.data, utType: output.utType, filename: name)
                await MainActor.run {
                    HapticTap.success()
                    statusIsError = false
                    statusMessage = "Đã lưu ảnh nén (\(ToolboxMediaUtilities.formatBytes(Int64(output.data.count)))) vào Thư viện Ảnh."
                }
            } catch {
                await MainActor.run {
                    HapticTap.warning()
                    statusIsError = true
                    statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func shareCompressedImage(_ output: ImageCompressionOutput) {
        do {
            let url = try ToolboxMediaUtilities.writeTempExportFile(
                data: output.data,
                filename: "meine_compressed_\(Int(Date().timeIntervalSince1970)).\(output.fileExtension)"
            )
            sharePayload = ToolboxSharePayload(items: [url])
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    private func loadPDFMetadata(_ url: URL) {
        selectedPDFURL = url
        pdfOutput = nil
        statusMessage = nil
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        selectedPDFSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        selectedPDFPageCount = PDFDocument(url: url)?.pageCount ?? 0
    }

    private func runPDFCompression() {
        guard let url = selectedPDFURL else { return }
        isProcessing = true
        pdfProgress = 0
        statusMessage = nil
        let dpi = pdfDPI
        let quality = pdfJPEGQuality

        Task.detached(priority: .userInitiated) {
            do {
                let out = try MediaCompressionEngine.compressPDF(url: url, dpi: dpi, jpegQuality: quality) { p in
                    Task { @MainActor in
                        self.pdfProgress = p
                    }
                }
                await MainActor.run {
                    self.pdfOutput = out
                    self.isProcessing = false
                    HapticTap.success()
                    self.statusIsError = false
                    self.statusMessage = "Đã nén xong \(out.pageCount) trang PDF (\(ToolboxMediaUtilities.formatBytes(out.compressedBytes)))."
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.warning()
                    self.statusIsError = true
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 4. Watermark Engine, Preset Store & View (Chèn Watermark chữ / ảnh)

enum WatermarkKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case text
    case image
    var id: String { rawValue }
    var title: String { self == .text ? "Chữ" : "Logo / Ảnh" }
}

enum WatermarkPosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case topLeft, topCenter, topRight
    case middleLeft, center, middleRight
    case bottomLeft, bottomCenter, bottomRight
    case tiledDiagonal

    var id: String { rawValue }

    static let gridPositions: [WatermarkPosition] = [
        .topLeft, .topCenter, .topRight,
        .middleLeft, .center, .middleRight,
        .bottomLeft, .bottomCenter, .bottomRight
    ]

    var shortLabel: String {
        switch self {
        case .topLeft: return "↖"
        case .topCenter: return "↑"
        case .topRight: return "↗"
        case .middleLeft: return "←"
        case .center: return "•"
        case .middleRight: return "→"
        case .bottomLeft: return "↙"
        case .bottomCenter: return "↓"
        case .bottomRight: return "↘"
        case .tiledDiagonal: return "Phủ chéo"
        }
    }
}

struct WatermarkPreset: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var kind: WatermarkKind = .text
    var text: String = "© Meine"
    var fontSize: Double = 36
    var colorHex: String = "#FFFFFF"
    var hasShadow: Bool = true
    var logoPNGData: Data? = nil
    var logoScale: Double = 0.22
    var position: WatermarkPosition = .bottomRight
    var opacity: Double = 0.72
    var rotationDegrees: Double = 0
    var marginPercent: Double = 0.05
    var tileDensity: Double = 3.0
}

@MainActor
@Observable
final class WatermarkPresetStore {
    static let shared = WatermarkPresetStore()
    private let storageKey = "meine.tools.watermark.presets.v1"

    private(set) var presets: [WatermarkPreset] = []

    init() {
        load()
    }

    func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([WatermarkPreset].self, from: data),
           !decoded.isEmpty {
            presets = decoded
            return
        }
        presets = [
            WatermarkPreset(
                name: "Chữ ký góc phải",
                kind: .text,
                text: "© Meine Studio",
                fontSize: 34,
                colorHex: "#FFFFFF",
                hasShadow: true,
                position: .bottomRight,
                opacity: 0.78,
                rotationDegrees: 0,
                marginPercent: 0.045
            ),
            WatermarkPreset(
                name: "Phủ chéo bản quyền",
                kind: .text,
                text: "BẢN QUYỀN · MEINE",
                fontSize: 30,
                colorHex: "#FFFFFF",
                hasShadow: false,
                position: .tiledDiagonal,
                opacity: 0.28,
                rotationDegrees: -28,
                marginPercent: 0.04,
                tileDensity: 3.0
            ),
            WatermarkPreset(
                name: "Nhãn trung tâm",
                kind: .text,
                text: "PREVIEW ONLY",
                fontSize: 54,
                colorHex: "#F3D289",
                hasShadow: true,
                position: .center,
                opacity: 0.52,
                rotationDegrees: -15,
                marginPercent: 0.05
            )
        ]
    }

    func savePreset(_ preset: WatermarkPreset) {
        if let idx = presets.firstIndex(where: { $0.id == preset.id }) {
            presets[idx] = preset
        } else {
            presets.insert(preset, at: 0)
        }
        persist()
    }

    func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

enum WatermarkEngine {
    static func apply(preset: WatermarkPreset, to baseImage: UIImage, maxDimension: CGFloat? = nil) -> UIImage {
        autoreleasepool {
            let normalized = ToolboxMediaUtilities.normalizedImage(baseImage, maxDimension: maxDimension)
            let size = normalized.size
            guard size.width > 0, size.height > 0 else { return normalized }

            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = !ToolboxMediaUtilities.imageHasAlpha(normalized)
            let renderer = UIGraphicsImageRenderer(size: size, format: format)

            return renderer.image { ctx in
                normalized.draw(in: CGRect(origin: .zero, size: size))
                let cg = ctx.cgContext

                let stamp = buildStampImage(preset: preset, canvasSize: size)
                guard let stamp, stamp.size.width > 0, stamp.size.height > 0 else { return }

                let alpha = CGFloat(min(max(preset.opacity, 0.05), 1.0))
                let radians = CGFloat(preset.rotationDegrees * .pi / 180.0)

                if preset.position == .tiledDiagonal {
                    cg.saveGState()
                    cg.setAlpha(alpha)
                    let density = max(1.5, min(6.0, preset.tileDensity))
                    let stepX = max(stamp.size.width * 1.45, size.width / CGFloat(density))
                    let stepY = max(stamp.size.height * 2.1, size.height / CGFloat(density))
                    let diag = hypot(size.width, size.height)
                    cg.translateBy(x: size.width / 2, y: size.height / 2)
                    cg.rotate(by: radians)

                    var y = -diag / 2
                    var row = 0
                    while y <= diag / 2 {
                        let stagger = row.isMultiple(of: 2) ? 0 : stepX * 0.5
                        var x = -diag / 2 - stepX
                        while x <= diag / 2 + stepX {
                            let drawRect = CGRect(
                                x: x + stagger - stamp.size.width / 2,
                                y: y - stamp.size.height / 2,
                                width: stamp.size.width,
                                height: stamp.size.height
                            )
                            stamp.draw(in: drawRect)
                            x += stepX
                        }
                        y += stepY
                        row += 1
                    }
                    cg.restoreGState()
                } else {
                    let margin = min(size.width, size.height) * CGFloat(min(max(preset.marginPercent, 0.0), 0.25))
                    let center = anchorCenter(
                        position: preset.position,
                        canvasSize: size,
                        stampSize: stamp.size,
                        margin: margin
                    )
                    cg.saveGState()
                    cg.setAlpha(alpha)
                    cg.translateBy(x: center.x, y: center.y)
                    cg.rotate(by: radians)
                    let drawRect = CGRect(
                        x: -stamp.size.width / 2,
                        y: -stamp.size.height / 2,
                        width: stamp.size.width,
                        height: stamp.size.height
                    )
                    stamp.draw(in: drawRect)
                    cg.restoreGState()
                }
            }
        }
    }

    private static func buildStampImage(preset: WatermarkPreset, canvasSize: CGSize) -> UIImage? {
        let baseScale = max(canvasSize.width, canvasSize.height) / 1000.0
        switch preset.kind {
        case .text:
            let content = preset.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { return nil }
            let scaledFontSize = max(12, CGFloat(preset.fontSize) * baseScale)
            let font = UIFont.systemFont(ofSize: scaledFontSize, weight: .bold)
            let rgb = HexColor.parse(preset.colorHex)
            let uiColor = UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: uiColor
            ]
            if preset.hasShadow {
                let shadow = NSShadow()
                shadow.shadowColor = UIColor.black.withAlphaComponent(0.65)
                shadow.shadowOffset = CGSize(width: 0, height: max(1, scaledFontSize * 0.06))
                shadow.shadowBlurRadius = max(2, scaledFontSize * 0.14)
                attrs[.shadow] = shadow
            }
            let attributed = NSAttributedString(string: content, attributes: attrs)
            let bounds = attributed.boundingRect(
                with: CGSize(width: canvasSize.width * 0.92, height: canvasSize.height * 0.92),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            ).integral
            let pad = max(8, (scaledFontSize * 0.25).rounded())
            let renderSize = CGSize(width: max(4, bounds.width + pad * 2), height: max(4, bounds.height + pad * 2))
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1.0
            fmt.opaque = false
            return UIGraphicsImageRenderer(size: renderSize, format: fmt).image { _ in
                attributed.draw(in: CGRect(x: pad, y: pad, width: bounds.width, height: bounds.height))
            }

        case .image:
            guard let data = preset.logoPNGData,
                  let rawLogo = UIImage(data: data),
                  rawLogo.size.width > 0, rawLogo.size.height > 0 else { return nil }
            let targetWidth = max(24, canvasSize.width * CGFloat(min(max(preset.logoScale, 0.06), 0.75)))
            let aspect = rawLogo.size.height / rawLogo.size.width
            let targetSize = CGSize(width: targetWidth.rounded(), height: max(24, (targetWidth * aspect).rounded()))
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1.0
            fmt.opaque = false
            return UIGraphicsImageRenderer(size: targetSize, format: fmt).image { _ in
                rawLogo.draw(in: CGRect(origin: .zero, size: targetSize))
            }
        }
    }

    private static func anchorCenter(
        position: WatermarkPosition,
        canvasSize: CGSize,
        stampSize: CGSize,
        margin: CGFloat
    ) -> CGPoint {
        let leftX = margin + stampSize.width / 2
        let centerX = canvasSize.width / 2
        let rightX = canvasSize.width - margin - stampSize.width / 2
        let topY = margin + stampSize.height / 2
        let midY = canvasSize.height / 2
        let bottomY = canvasSize.height - margin - stampSize.height / 2

        switch position {
        case .topLeft: return CGPoint(x: leftX, y: topY)
        case .topCenter: return CGPoint(x: centerX, y: topY)
        case .topRight: return CGPoint(x: rightX, y: topY)
        case .middleLeft: return CGPoint(x: leftX, y: midY)
        case .center, .tiledDiagonal: return CGPoint(x: centerX, y: midY)
        case .middleRight: return CGPoint(x: rightX, y: midY)
        case .bottomLeft: return CGPoint(x: leftX, y: bottomY)
        case .bottomCenter: return CGPoint(x: centerX, y: bottomY)
        case .bottomRight: return CGPoint(x: rightX, y: bottomY)
        }
    }
}

struct WatermarkToolView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @State private var presetStore = WatermarkPresetStore.shared
    @State private var config = WatermarkPreset(name: "Tùy chỉnh")
    @State private var textColor: Color = .white

    @State private var pickedPhotoItems: [PhotosPickerItem] = []
    @State private var pickedLogoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var sourceImages: [UIImage] = []
    @State private var selectedImageIndex: Int = 0
    @State private var previewImage: UIImage?
    @State private var previewTask: Task<Void, Never>?

    @State private var showSavePresetAlert = false
    @State private var newPresetName = ""
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var sharePayload: ToolboxSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                importHeader

                previewSection

                presetsSection

                watermarkControlsSection

                if !sourceImages.isEmpty {
                    exportSection
                }

                if let statusMessage {
                    ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                }
            }
            .padding(16)
        }
        .background(Color.clear)
        .navigationTitle("Chèn Watermark")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onChange(of: pickedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            loadPickedImages(items)
        }
        .onChange(of: pickedLogoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data),
                   let normalizedPNG = ToolboxMediaUtilities.normalizedImage(img, maxDimension: 1024).pngData() {
                    await MainActor.run {
                        config.logoPNGData = normalizedPNG
                        config.kind = .image
                        schedulePreview()
                    }
                }
            }
        }
        .onChange(of: textColor) { _, newColor in
            config.colorHex = newColor.toHexString()
            schedulePreview()
        }
        .onChange(of: config) { _, _ in
            schedulePreview()
        }
        .onChange(of: selectedImageIndex) { _, _ in
            schedulePreview()
        }
        .alert("Lưu cấu hình Watermark", isPresented: $showSavePresetAlert) {
            TextField("Tên cấu hình (VD: Logo Shop)", text: $newPresetName)
            Button("Hủy", role: .cancel) {}
            Button("Lưu") {
                let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                var toSave = config
                toSave.id = UUID()
                toSave.name = trimmed
                presetStore.savePreset(toSave)
                HapticTap.success()
                statusIsError = false
                statusMessage = "Đã lưu cấu hình \"\(trimmed)\"."
            }
        } message: {
            Text("Lưu lại chữ/logo, vị trí, độ mờ và góc xoay để dùng lại chỉ với 1 chạm.")
        }
        .sheet(isPresented: $showFileImporter) {
            MultiDocumentPicker(contentTypes: [.image]) { urls in
                var loaded: [UIImage] = []
                for url in urls.prefix(20) {
                    if let data = ToolboxMediaUtilities.loadPickedData(from: url),
                       let img = UIImage(data: data) {
                        loaded.append(ToolboxMediaUtilities.normalizedImage(img, maxDimension: 2600))
                    }
                }
                if !loaded.isEmpty {
                    sourceImages = loaded
                    selectedImageIndex = 0
                    schedulePreview()
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var importHeader: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $pickedPhotoItems, maxSelectionCount: 20, matching: .images) {
                Label(
                    sourceImages.isEmpty ? "Chọn 1 hoặc nhiều Ảnh" : "Đổi ảnh (\(sourceImages.count))",
                    systemImage: "photo.stack"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
            }
            .buttonStyle(.plain)

            Button {
                showFileImporter = true
            } label: {
                Label("Chọn Tệp", systemImage: "folder")
                    .font(.subheadline.weight(.semibold))
                    .frame(height: 44)
                    .padding(.horizontal, 14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var previewSection: some View {
        VStack(spacing: 10) {
            if let display = previewImage ?? (sourceImages.indices.contains(selectedImageIndex) ? sourceImages[selectedImageIndex] : nil) {
                Image(uiImage: display)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 290)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "signature")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(accent)
                    Text("Chọn 1 ảnh hoặc nhiều ảnh để đóng dấu Watermark hàng loạt")
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
            }

            if sourceImages.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(sourceImages.indices, id: \.self) { idx in
                            Button {
                                selectedImageIndex = idx
                            } label: {
                                Image(uiImage: sourceImages[idx])
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 52, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(selectedImageIndex == idx ? accent : Color.clear, lineWidth: 2.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Cấu hình đã lưu", systemImage: "bookmark.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    newPresetName = config.kind == .text ? (config.text.isEmpty ? "Cấu hình mới" : String(config.text.prefix(18))) : "Logo Watermark"
                    showSavePresetAlert = true
                } label: {
                    Label("Lưu cấu hình", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }

            if presetStore.presets.isEmpty {
                Text("Chưa có cấu hình nào được lưu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presetStore.presets) { preset in
                            HStack(spacing: 6) {
                                Button {
                                    HapticTap.selection()
                                    config = preset
                                    textColor = Color(hex: preset.colorHex)
                                    schedulePreview()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: preset.kind == .text ? "textformat" : "photo")
                                            .font(.caption2)
                                        Text(preset.name)
                                            .font(.caption.weight(.semibold))
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    HapticTap.light()
                                    presetStore.deletePreset(id: preset.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var watermarkControlsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Loại Watermark", selection: $config.kind) {
                ForEach(WatermarkKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            if config.kind == .text {
                TextField("Nội dung Watermark", text: $config.text)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Text("Cỡ chữ: \(Int(config.fontSize))")
                        .font(.subheadline)
                    Spacer()
                    Toggle("Đổ bóng", isOn: $config.hasShadow)
                        .labelsHidden()
                    Text("Bóng")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Slider(value: $config.fontSize, in: 14...110, step: 2)

                ColorPicker("Màu chữ", selection: $textColor, supportsOpacity: false)
                    .font(.subheadline)
            } else {
                HStack(spacing: 12) {
                    if let logoData = config.logoPNGData, let logo = UIImage(data: logoData) {
                        Image(uiImage: logo)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 48, height: 48)
                            .background(ToolboxCheckerboardView(tileSize: 6))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    PhotosPicker(selection: $pickedLogoItem, matching: .images) {
                        Label(config.logoPNGData == nil ? "Chọn ảnh Logo / PNG" : "Đổi Logo", systemImage: "photo.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    if config.logoPNGData != nil {
                        Button("Xóa", role: .destructive) {
                            config.logoPNGData = nil
                        }
                        .font(.caption.weight(.semibold))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Tỷ lệ kích thước Logo")
                            .font(.subheadline)
                        Spacer()
                        Text("\(Int((config.logoScale * 100).rounded()))%")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    Slider(value: $config.logoScale, in: 0.08...0.65, step: 0.02)
                }
            }

            Divider()

            Text("Vị trí đặt Watermark")
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 14) {
                let gridCols = Array(repeating: GridItem(.fixed(42), spacing: 6), count: 3)
                LazyVGrid(columns: gridCols, spacing: 6) {
                    ForEach(WatermarkPosition.gridPositions) { pos in
                        let selected = config.position == pos
                        Button {
                            HapticTap.selection()
                            config.position = pos
                        } label: {
                            Text(pos.shortLabel)
                                .font(.subheadline.weight(.bold))
                                .frame(width: 42, height: 34)
                                .background(selected ? accent : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .foregroundStyle(selected ? (app?.theme.filledAccentInkColor ?? .white) : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    HapticTap.selection()
                    config.position = .tiledDiagonal
                    if config.rotationDegrees == 0 {
                        config.rotationDegrees = -28
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "square.grid.3x3.topleft.filled")
                            .font(.title3)
                        Text("Phủ chéo\ntoàn ảnh")
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 114)
                    .background(
                        config.position == .tiledDiagonal ? accent : Color.primary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .foregroundStyle(config.position == .tiledDiagonal ? (app?.theme.filledAccentInkColor ?? .white) : .primary)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Độ mờ (Opacity)")
                        .font(.subheadline)
                    Spacer()
                    Text("\(Int((config.opacity * 100).rounded()))%")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(accent)
                }
                Slider(value: $config.opacity, in: 0.08...1.0, step: 0.02)

                HStack {
                    Text("Góc xoay")
                        .font(.subheadline)
                    Spacer()
                    Text("\(Int(config.rotationDegrees.rounded()))°")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(accent)
                }
                Slider(value: $config.rotationDegrees, in: -180...180, step: 1)

                if config.position == .tiledDiagonal {
                    HStack {
                        Text("Mật độ phủ")
                            .font(.subheadline)
                        Spacer()
                        Text(String(format: "%.1fx", config.tileDensity))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    Slider(value: $config.tileDensity, in: 1.5...5.5, step: 0.5)
                } else {
                    HStack {
                        Text("Khoảng cách lề")
                            .font(.subheadline)
                        Spacer()
                        Text("\(Int((config.marginPercent * 100).rounded()))%")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    Slider(value: $config.marginPercent, in: 0.0...0.20, step: 0.01)
                }
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var exportSection: some View {
        VStack(spacing: 10) {
            if isExporting {
                ProgressView(value: exportProgress) {
                    Text("Đang xử lý \(Int((exportProgress * 100).rounded()))%…")
                        .font(.caption)
                }
            }

            HStack(spacing: 10) {
                Button {
                    exportAll(saveToPhotos: true)
                } label: {
                    Label(
                        sourceImages.count > 1 ? "Lưu tất cả (\(sourceImages.count)) vào Ảnh" : "Lưu vào Ảnh",
                        systemImage: "square.and.arrow.down"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(.plain)
                .disabled(isExporting)

                Button {
                    exportAll(saveToPhotos: false)
                } label: {
                    Label("Chia sẻ", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(height: 46)
                        .padding(.horizontal, 16)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isExporting)
            }
        }
    }

    private func loadPickedImages(_ items: [PhotosPickerItem]) {
        Task {
            var loaded: [UIImage] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    loaded.append(ToolboxMediaUtilities.normalizedImage(img, maxDimension: 2600))
                }
            }
            await MainActor.run {
                sourceImages = loaded
                selectedImageIndex = 0
                statusMessage = nil
                schedulePreview()
            }
        }
    }

    private func schedulePreview() {
        previewTask?.cancel()
        guard sourceImages.indices.contains(selectedImageIndex) else {
            previewImage = nil
            return
        }
        let img = sourceImages[selectedImageIndex]
        let snapshot = config
        previewTask = Task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            let rendered = await Task.detached(priority: .userInitiated) {
                WatermarkEngine.apply(preset: snapshot, to: img, maxDimension: 960)
            }.value
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.previewImage = rendered
            }
        }
    }

    private func exportAll(saveToPhotos: Bool) {
        guard !sourceImages.isEmpty else { return }
        isExporting = true
        exportProgress = 0
        statusMessage = nil
        let images = sourceImages
        let snapshot = config

        Task.detached(priority: .userInitiated) {
            let stamp = Int(Date().timeIntervalSince1970)
            var photoItems: [ToolboxMediaUtilities.PhotoExportItem] = []
            var shareURLs: [URL] = []

            for (idx, img) in images.enumerated() {
                autoreleasepool {
                    let rendered = WatermarkEngine.apply(preset: snapshot, to: img, maxDimension: nil)
                    if let data = rendered.jpegData(compressionQuality: 0.93) {
                        let filename = "meine_watermark_\(stamp)_\(idx + 1).jpg"
                        if saveToPhotos {
                            photoItems.append(ToolboxMediaUtilities.PhotoExportItem(data: data, utType: .jpeg, filename: filename))
                        } else if let url = try? ToolboxMediaUtilities.writeTempExportFile(data: data, filename: filename) {
                            shareURLs.append(url)
                        }
                    }
                }
                let p = Double(idx + 1) / Double(images.count)
                await MainActor.run { self.exportProgress = p }
            }

            if saveToPhotos {
                do {
                    try await ToolboxMediaUtilities.saveBatchImageDataToPhotos(photoItems)
                    await MainActor.run {
                        self.isExporting = false
                        HapticTap.success()
                        self.statusIsError = false
                        self.statusMessage = "Đã đóng dấu & lưu \(photoItems.count) ảnh vào Thư viện Ảnh."
                    }
                } catch {
                    await MainActor.run {
                        self.isExporting = false
                        HapticTap.warning()
                        self.statusIsError = true
                        self.statusMessage = error.localizedDescription
                    }
                }
            } else {
                await MainActor.run {
                    self.isExporting = false
                    if !shareURLs.isEmpty {
                        self.sharePayload = ToolboxSharePayload(items: shareURLs)
                    }
                }
            }
        }
    }
}

// MARK: - 5. GIF Studio Engine & View (Tạo GIF & Tách khung GIF)

struct ExtractedGIFFrame: Identifiable {
    let id = UUID()
    let index: Int
    let image: UIImage
    let delaySeconds: Double
}

struct ReorderableGIFSourceFrame: Identifiable {
    let id = UUID()
    let image: UIImage
}

enum GIFStudioEngine {
    static func encodeGIF(
        from images: [UIImage],
        fps: Int,
        targetWidth: Int,
        loopCount: Int,
        onProgress: @Sendable @escaping (Double) -> Void
    ) throws -> (url: URL, data: Data) {
        guard !images.isEmpty else {
            throw ToolboxMediaError.encodingFailed("Chưa có ảnh nào để tạo GIF.")
        }
        let clampedFPS = max(2, min(24, fps))
        let delay = 1.0 / Double(clampedFPS)
        let widthLimit = CGFloat(max(320, min(960, targetWidth)))

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_toolbox_exports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let outURL = dir.appendingPathComponent("meine_gif_\(Int(Date().timeIntervalSince1970)).gif")
        try? FileManager.default.removeItem(at: outURL)

        guard let destination = CGImageDestinationCreateWithURL(
            outURL as CFURL,
            UTType.gif.identifier as CFString,
            images.count,
            nil
        ) else {
            throw ToolboxMediaError.encodingFailed("Không thể tạo đích xuất GIF.")
        }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: max(0, loopCount)
            ]
        ]
        CGImageDestinationSetProperties(destination, fileProps as CFDictionary)

        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay,
                kCGImagePropertyGIFUnclampedDelayTime: delay
            ]
        ]

        // Use first frame's aspect ratio so all frames share clean uniform canvas dimensions
        let firstNorm = ToolboxMediaUtilities.normalizedImage(images[0], maxDimension: widthLimit)
        let aspect = firstNorm.size.width > 0 ? (firstNorm.size.height / firstNorm.size.width) : 1.0
        let canvasSize = CGSize(
            width: min(widthLimit, max(64, firstNorm.size.width)).rounded(),
            height: max(64, (min(widthLimit, max(64, firstNorm.size.width)) * aspect).rounded())
        )

        for (idx, img) in images.enumerated() {
            autoreleasepool {
                let fmt = UIGraphicsImageRendererFormat()
                fmt.scale = 1.0
                fmt.opaque = true
                let frameImg = UIGraphicsImageRenderer(size: canvasSize, format: fmt).image { ctx in
                    UIColor.black.setFill()
                    ctx.fill(CGRect(origin: .zero, size: canvasSize))
                    let scale = max(canvasSize.width / max(1, img.size.width), canvasSize.height / max(1, img.size.height))
                    let drawW = img.size.width * scale
                    let drawH = img.size.height * scale
                    let drawRect = CGRect(
                        x: (canvasSize.width - drawW) / 2,
                        y: (canvasSize.height - drawH) / 2,
                        width: drawW,
                        height: drawH
                    )
                    img.draw(in: drawRect)
                }
                if let cg = frameImg.cgImage {
                    CGImageDestinationAddImage(destination, cg, frameProps as CFDictionary)
                }
            }
            onProgress(Double(idx + 1) / Double(images.count))
        }

        guard CGImageDestinationFinalize(destination) else {
            throw ToolboxMediaError.encodingFailed("Hoàn tất tệp GIF thất bại.")
        }
        let data = try Data(contentsOf: outURL)
        return (outURL, data)
    }

    static func encodeVideoToGIF(
        videoURL: URL,
        startSeconds: Double,
        durationSeconds: Double,
        fps: Int,
        targetWidth: Int,
        loopCount: Int,
        onProgress: @Sendable @escaping (Double) -> Void
    ) async throws -> (url: URL, data: Data) {
        let clampedFPS = max(2, min(20, fps))
        let clampedDuration = max(0.3, min(15.0, durationSeconds))
        let frameCount = max(2, min(240, Int((clampedDuration * Double(clampedFPS)).rounded())))
        let delay = 1.0 / Double(clampedFPS)
        let maxW = CGFloat(max(320, min(960, targetWidth)))

        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxW, height: maxW)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_toolbox_exports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let outURL = dir.appendingPathComponent("meine_video_gif_\(Int(Date().timeIntervalSince1970)).gif")
        try? FileManager.default.removeItem(at: outURL)

        var extractedCGImages: [CGImage] = []
        extractedCGImages.reserveCapacity(frameCount)

        for idx in 0..<frameCount {
            let t = startSeconds + (Double(idx) / Double(clampedFPS))
            let cmTime = CMTime(seconds: t, preferredTimescale: 600)
            if let result = try? await generator.image(at: cmTime) {
                extractedCGImages.append(result.image)
            }
            onProgress(Double(idx + 1) / Double(frameCount) * 0.75)
        }

        guard !extractedCGImages.isEmpty else {
            throw ToolboxMediaError.noVideoFrames
        }

        guard let destination = CGImageDestinationCreateWithURL(
            outURL as CFURL,
            UTType.gif.identifier as CFString,
            extractedCGImages.count,
            nil
        ) else {
            throw ToolboxMediaError.encodingFailed("Không tạo được bộ mã hóa GIF.")
        }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: max(0, loopCount)]
        ]
        CGImageDestinationSetProperties(destination, fileProps as CFDictionary)

        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay,
                kCGImagePropertyGIFUnclampedDelayTime: delay
            ]
        ]

        for (idx, cg) in extractedCGImages.enumerated() {
            autoreleasepool {
                CGImageDestinationAddImage(destination, cg, frameProps as CFDictionary)
            }
            onProgress(0.75 + Double(idx + 1) / Double(extractedCGImages.count) * 0.25)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw ToolboxMediaError.encodingFailed("Không thể lưu tệp GIF.")
        }
        let data = try Data(contentsOf: outURL)
        return (outURL, data)
    }

    static func extractFrames(from gifData: Data, maxFrames: Int = 240) throws -> [ExtractedGIFFrame] {
        guard let source = CGImageSourceCreateWithData(gifData as CFData, nil) else {
            throw ToolboxMediaError.invalidImageData
        }
        let count = min(CGImageSourceGetCount(source), maxFrames)
        guard count > 0 else {
            throw ToolboxMediaError.invalidImageData
        }

        var frames: [ExtractedGIFFrame] = []
        frames.reserveCapacity(count)

        for idx in 0..<count {
            autoreleasepool {
                guard let cg = CGImageSourceCreateImageAtIndex(source, idx, nil) else { return }
                var delay = 0.1
                if let props = CGImageSourceCopyPropertiesAtIndex(source, idx, nil) as? [CFString: Any],
                   let gifDict = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
                    if let unclamped = gifDict[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0 {
                        delay = unclamped
                    } else if let clamped = gifDict[kCGImagePropertyGIFDelayTime] as? Double, clamped > 0 {
                        delay = clamped
                    }
                }
                frames.append(ExtractedGIFFrame(index: idx + 1, image: UIImage(cgImage: cg), delaySeconds: delay))
            }
        }
        return frames
    }

    static func animatedPreviewImage(from gifData: Data) -> UIImage? {
        guard let frames = try? extractFrames(from: gifData, maxFrames: 120), !frames.isEmpty else {
            return UIImage(data: gifData)
        }
        let totalDuration = max(0.2, frames.reduce(0) { $0 + max(0.02, $1.delaySeconds) })
        return UIImage.animatedImage(with: frames.map(\.image), duration: totalDuration)
    }
}

private struct AnimatedGIFPreviewView: UIViewRepresentable {
    let gifData: Data

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        if context.coordinator.lastHash != gifData.hashValue {
            context.coordinator.lastHash = gifData.hashValue
            uiView.image = GIFStudioEngine.animatedPreviewImage(from: gifData)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var lastHash: Int = 0 }
}

struct GIFStudioToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case imagesToGIF = "Ảnh → GIF"
        case videoToGIF = "Video → GIF"
        case extractFrames = "Tách khung"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var app: AppModel?
    @State private var mode: Mode = .imagesToGIF

    // Images -> GIF
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var sourceFrames: [ReorderableGIFSourceFrame] = []
    @State private var imgFPS: Int = 6
    @State private var imgWidth: Int = 640
    @State private var loopCount: Int = 0

    // Video -> GIF
    @State private var pickedVideoItem: PhotosPickerItem?
    @State private var showVideoFileImporter = false
    @State private var showMeineVideoPicker = false
    @State private var videoURL: URL?
    @State private var videoDuration: Double = 0
    @State private var trimStart: Double = 0
    @State private var trimDuration: Double = 4.0
    @State private var videoFPS: Int = 10
    @State private var videoWidth: Int = 480

    // Output GIF
    @State private var outputGIFURL: URL?
    @State private var outputGIFData: Data?

    // Extract GIF
    @State private var pickedGIFPhoto: PhotosPickerItem?
    @State private var showGIFFileImporter = false
    @State private var extractedFrames: [ExtractedGIFFrame] = []
    @State private var selectedFrameIDs: Set<UUID> = []

    @State private var isProcessing = false
    @State private var progress: Double = 0
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var sharePayload: ToolboxSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Chế độ GIF Studio", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                switch mode {
                case .imagesToGIF:
                    imagesToGIFSection
                case .videoToGIF:
                    videoToGIFSection
                case .extractFrames:
                    extractFramesSection
                }

                if mode != .extractFrames, let gifData = outputGIFData, let gifURL = outputGIFURL {
                    generatedGIFCard(data: gifData, url: gifURL)
                }

                if let statusMessage {
                    ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                }
            }
            .padding(16)
        }
        .background(Color.clear)
        .navigationTitle("Studio GIF")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var added: [ReorderableGIFSourceFrame] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = ToolboxMediaUtilities.decodeDownsampledImage(from: data, maxPixelSize: 1200) {
                        added.append(ReorderableGIFSourceFrame(image: img))
                    }
                }
                await MainActor.run {
                    sourceFrames.append(contentsOf: added)
                    pickedPhotos = []
                }
            }
        }
        .onChange(of: pickedVideoItem) { _, item in
            guard let item else { return }
            Task {
                if let picked = try? await item.loadTransferable(type: ToolboxPickedVideo.self) {
                    await loadVideoAsset(picked.url)
                }
            }
        }
        .onChange(of: pickedGIFPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await MainActor.run { runExtractGIFFrames(data: data) }
                }
            }
        }
        .sheet(isPresented: $showVideoFileImporter) {
            DocumentPicker(contentTypes: [.movie, .video]) { url in
                Task { await loadVideoAsset(url) }
            }
        }
        .sheet(isPresented: $showMeineVideoPicker) {
            MeineMediaFilePickerSheet(kind: .video, allowsMultiple: false, initiallySelected: []) { urls in
                if let url = urls.first { Task { await loadVideoAsset(url) } }
            }
        }
        .sheet(isPresented: $showGIFFileImporter) {
            DocumentPicker(contentTypes: [.gif, .image]) { url in
                if let data = ToolboxMediaUtilities.loadPickedData(from: url) {
                    runExtractGIFFrames(data: data)
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var imagesToGIFSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                PhotosPicker(selection: $pickedPhotos, maxSelectionCount: 30, matching: .images) {
                    Label("Thêm ảnh (\(sourceFrames.count))", systemImage: "plus.rectangle.on.rectangle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(.plain)

                if !sourceFrames.isEmpty {
                    Button("Xóa hết", role: .destructive) {
                        sourceFrames.removeAll()
                        outputGIFData = nil
                        outputGIFURL = nil
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                }
            }

            if !sourceFrames.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(sourceFrames.enumerated()), id: \.element.id) { idx, item in
                            VStack(spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    Image(uiImage: item.image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 78, height: 78)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                    Text("\(idx + 1)")
                                        .font(.caption2.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Color.black.opacity(0.6), in: Capsule())
                                        .padding(4)
                                }

                                HStack(spacing: 8) {
                                    Button {
                                        if idx > 0 { sourceFrames.swapAt(idx, idx - 1) }
                                    } label: {
                                        Image(systemName: "chevron.left")
                                            .font(.caption2.weight(.bold))
                                    }
                                    .disabled(idx == 0)

                                    Button(role: .destructive) {
                                        sourceFrames.remove(at: idx)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption2)
                                    }

                                    Button {
                                        if idx + 1 < sourceFrames.count { sourceFrames.swapAt(idx, idx + 1) }
                                    } label: {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.bold))
                                    }
                                    .disabled(idx + 1 >= sourceFrames.count)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Stepper("Tốc độ: \(imgFPS) FPS", value: $imgFPS, in: 2...24)
                HStack {
                    Text("Chiều rộng: \(imgWidth) px")
                    Spacer()
                }
                Slider(value: Binding(get: { Double(imgWidth) }, set: { imgWidth = Int(($0 / 80).rounded() * 80) }), in: 320...960, step: 80)

                Stepper(loopCount == 0 ? "Lặp lại: Vô hạn" : "Lặp lại: \(loopCount) lần", value: $loopCount, in: 0...10)
            }
            .font(.subheadline)

            if isProcessing {
                ProgressView(value: progress)
            }

            Button {
                runEncodeImagesToGIF()
            } label: {
                Text(isProcessing ? "Đang tạo GIF…" : "Tạo ảnh động GIF")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(sourceFrames.count < 2 ? Color.gray.opacity(0.35) : accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
            }
            .buttonStyle(.plain)
            .disabled(sourceFrames.count < 2 || isProcessing)
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var videoToGIFSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Button {
                    HapticTap.light()
                    showMeineVideoPicker = true
                } label: {
                    Label("Kho Meine", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(accent)
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                PhotosPicker(selection: $pickedVideoItem, matching: .videos) {
                    Label("Ảnh", systemImage: "film")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                Button {
                    showVideoFileImporter = true
                } label: {
                    Label("Tệp", systemImage: "folder")
                        .font(.caption.weight(.semibold))
                        .frame(height: 44)
                        .padding(.horizontal, 14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
            }

            if let videoURL, videoDuration > 0 {
                let remaining = max(0.5, videoDuration - trimStart)
                let maxClip = min(15.0, remaining)
                let effectiveDur = min(trimDuration, maxClip)
                let startUpper = max(0.2, videoDuration - 0.5)
                VStack(alignment: .leading, spacing: 10) {
                    Text(videoURL.lastPathComponent)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(String(format: "Tổng độ dài: %.1fs · Trích từ %.1fs đến %.1fs (%.1fs)", videoDuration, trimStart, min(videoDuration, trimStart + effectiveDur), effectiveDur))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(String(format: "Bắt đầu: %.1fs", trimStart))
                        .font(.subheadline)
                    Slider(value: $trimStart, in: 0...startUpper, step: 0.1)
                        .disabled(videoDuration <= 0.6)

                    Text(String(format: "Độ dài đoạn (tối đa 15s): %.1fs", effectiveDur))
                        .font(.subheadline)
                    if maxClip > 0.55 {
                        Slider(value: $trimDuration, in: 0.5...maxClip, step: 0.5)
                    }

                    Stepper("Tốc độ: \(videoFPS) FPS", value: $videoFPS, in: 2...20)
                        .font(.subheadline)
                    Text("Chiều rộng: \(videoWidth) px")
                        .font(.subheadline)
                    Slider(value: Binding(get: { Double(videoWidth) }, set: { videoWidth = Int(($0 / 80).rounded() * 80) }), in: 320...960, step: 80)
                }
            } else {
                Text("Chọn video để cắt đoạn (tối đa 15s) thành GIF.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if isProcessing {
                ProgressView(value: progress)
            }

            Button {
                runEncodeVideoToGIF()
            } label: {
                Text(isProcessing ? "Đang chuyển Video → GIF…" : "Chuyển thành GIF")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(videoURL == nil ? Color.gray.opacity(0.35) : accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
            }
            .buttonStyle(.plain)
            .disabled(videoURL == nil || isProcessing)
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var extractFramesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                PhotosPicker(selection: $pickedGIFPhoto, matching: .images) {
                    Label("Chọn GIF từ Ảnh", systemImage: "photo.on.rectangle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(.plain)

                Button {
                    showGIFFileImporter = true
                } label: {
                    Label("Mở tệp .gif", systemImage: "folder")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if !extractedFrames.isEmpty {
                HStack {
                    Text("\(extractedFrames.count) khung hình")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button(selectedFrameIDs.count == extractedFrames.count ? "Bỏ chọn" : "Chọn tất cả") {
                        if selectedFrameIDs.count == extractedFrames.count {
                            selectedFrameIDs.removeAll()
                        } else {
                            selectedFrameIDs = Set(extractedFrames.map(\.id))
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                }

                let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(extractedFrames) { frame in
                        let isSelected = selectedFrameIDs.contains(frame.id)
                        Button {
                            HapticTap.selection()
                            if isSelected { selectedFrameIDs.remove(frame.id) } else { selectedFrameIDs.insert(frame.id) }
                        } label: {
                            VStack(spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: frame.image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(height: 88)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isSelected ? accent : .white)
                                        .shadow(radius: 2)
                                        .padding(5)
                                }
                                Text("#\(frame.index) · \(Int((frame.delaySeconds * 1000).rounded()))ms")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        saveExtractedFrames(onlySelected: !selectedFrameIDs.isEmpty)
                    } label: {
                        Label(
                            selectedFrameIDs.isEmpty ? "Lưu tất cả (PNG)" : "Lưu \(selectedFrameIDs.count) khung đã chọn",
                            systemImage: "square.and.arrow.down"
                        )
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Chọn tệp .gif để tách từng khung hình ra PNG.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private func generatedGIFCard(data: Data, url: URL) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("Xem trước GIF động")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(ToolboxMediaUtilities.formatBytes(Int64(data.count)))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(accent)
            }

            AnimatedGIFPreviewView(gifData: data)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 10) {
                Button {
                    saveGIFToPhotos(data: data)
                } label: {
                    Label("Lưu GIF vào Ảnh", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(.plain)

                Button {
                    sharePayload = ToolboxSharePayload(items: [url])
                } label: {
                    Label("Chia sẻ GIF", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private func loadVideoAsset(_ url: URL) async {
        let asset = AVURLAsset(url: url)
        let dur = (try? await asset.load(.duration).seconds) ?? 0
        await MainActor.run {
            videoURL = url
            videoDuration = max(0, dur.isFinite ? dur : 0)
            trimStart = 0
            trimDuration = min(4.0, max(0.5, videoDuration))
            statusMessage = nil
        }
    }

    private func runEncodeImagesToGIF() {
        let imgs = sourceFrames.map(\.image)
        guard imgs.count >= 2 else { return }
        isProcessing = true
        progress = 0
        statusMessage = nil
        let fps = imgFPS
        let width = imgWidth
        let loops = loopCount

        Task.detached(priority: .userInitiated) {
            do {
                let res = try GIFStudioEngine.encodeGIF(from: imgs, fps: fps, targetWidth: width, loopCount: loops) { p in
                    Task { @MainActor in self.progress = p }
                }
                await MainActor.run {
                    self.outputGIFURL = res.url
                    self.outputGIFData = res.data
                    self.isProcessing = false
                    HapticTap.success()
                    self.statusIsError = false
                    self.statusMessage = "Đã tạo GIF từ \(imgs.count) ảnh (\(ToolboxMediaUtilities.formatBytes(Int64(res.data.count))))."
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.warning()
                    self.statusIsError = true
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func runEncodeVideoToGIF() {
        guard let url = videoURL else { return }
        isProcessing = true
        progress = 0
        statusMessage = nil
        let start = trimStart
        let maxClip = min(15.0, max(0.5, videoDuration - start))
        let dur = min(trimDuration, maxClip)
        let fps = videoFPS
        let width = videoWidth
        let loops = loopCount

        Task.detached(priority: .userInitiated) {
            do {
                let res = try await GIFStudioEngine.encodeVideoToGIF(
                    videoURL: url,
                    startSeconds: start,
                    durationSeconds: dur,
                    fps: fps,
                    targetWidth: width,
                    loopCount: loops
                ) { p in
                    Task { @MainActor in self.progress = p }
                }
                await MainActor.run {
                    self.outputGIFURL = res.url
                    self.outputGIFData = res.data
                    self.isProcessing = false
                    HapticTap.success()
                    self.statusIsError = false
                    self.statusMessage = "Đã chuyển video sang GIF (\(ToolboxMediaUtilities.formatBytes(Int64(res.data.count))))."
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.warning()
                    self.statusIsError = true
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func runExtractGIFFrames(data: Data) {
        isProcessing = true
        statusMessage = nil
        Task.detached(priority: .userInitiated) {
            do {
                let frames = try GIFStudioEngine.extractFrames(from: data)
                await MainActor.run {
                    self.extractedFrames = frames
                    self.selectedFrameIDs = []
                    self.isProcessing = false
                    HapticTap.success()
                    self.statusIsError = false
                    self.statusMessage = "Đã tách thành công \(frames.count) khung hình từ GIF."
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.warning()
                    self.statusIsError = true
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func saveGIFToPhotos(data: Data) {
        Task {
            do {
                try await ToolboxMediaUtilities.saveImageDataToPhotos(
                    data,
                    utType: .gif,
                    filename: "meine_studio_\(Int(Date().timeIntervalSince1970)).gif"
                )
                await MainActor.run {
                    HapticTap.success()
                    statusIsError = false
                    statusMessage = "Đã lưu GIF động vào Thư viện Ảnh."
                }
            } catch {
                await MainActor.run {
                    HapticTap.warning()
                    statusIsError = true
                    statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func saveExtractedFrames(onlySelected: Bool) {
        let targets = onlySelected
            ? extractedFrames.filter { selectedFrameIDs.contains($0.id) }
            : extractedFrames
        guard !targets.isEmpty else { return }
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            let stamp = Int(Date().timeIntervalSince1970)
            var batch: [ToolboxMediaUtilities.PhotoExportItem] = []
            for frame in targets {
                autoreleasepool {
                    if let png = frame.image.pngData() {
                        batch.append(ToolboxMediaUtilities.PhotoExportItem(
                            data: png,
                            utType: .png,
                            filename: "meine_gif_frame_\(stamp)_\(frame.index).png"
                        ))
                    }
                }
            }
            do {
                try await ToolboxMediaUtilities.saveBatchImageDataToPhotos(batch)
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.success()
                    self.statusIsError = false
                    self.statusMessage = "Đã lưu \(batch.count) khung PNG vào Thư viện Ảnh."
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.warning()
                    self.statusIsError = true
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 6. QR Code Studio Engine, Scanner & View (Tạo & Quét mã QR)

enum QRErrorCorrectionLevel: String, CaseIterable, Identifiable {
    case L = "L"
    case M = "M"
    case Q = "Q"
    case H = "H"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .L: return "L (7%)"
        case .M: return "M (15%)"
        case .Q: return "Q (25%)"
        case .H: return "H (30%)"
        }
    }
}

enum QRContentTemplate: String, CaseIterable, Identifiable {
    case textURL = "Văn bản / URL"
    case wifi = "Wi-Fi"
    case contact = "Danh bạ"
    var id: String { rawValue }
}

enum QRCodeStudioEngine {
    static func generateHDQRImage(
        payload: String,
        foreground: UIColor,
        background: UIColor,
        correctionLevel: QRErrorCorrectionLevel,
        centerLogo: UIImage?,
        logoScale: CGFloat = 0.22,
        outputSize: CGFloat = 1024
    ) -> UIImage? {
        guard !payload.isEmpty, let data = payload.data(using: .utf8) else { return nil }
        return autoreleasepool {
            let qrFilter = CIFilter.qrCodeGenerator()
            qrFilter.message = data
            qrFilter.correctionLevel = correctionLevel.rawValue
            guard let qrCI = qrFilter.outputImage else { return nil }

            let colorFilter = CIFilter.falseColor()
            colorFilter.inputImage = qrCI
            colorFilter.color0 = CIColor(color: foreground)
            colorFilter.color1 = CIColor(color: background)
            guard let coloredCI = colorFilter.outputImage,
                  let rawCG = ToolboxMediaUtilities.sharedCIContext.createCGImage(coloredCI, from: coloredCI.extent) else {
                return nil
            }

            let canvas = CGSize(width: outputSize, height: outputSize)
            let quietZone = (outputSize * 0.08).rounded()
            let qrRect = CGRect(
                x: quietZone,
                y: quietZone,
                width: outputSize - quietZone * 2,
                height: outputSize - quietZone * 2
            )

            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1.0
            fmt.opaque = true
            return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
                background.setFill()
                ctx.fill(CGRect(origin: .zero, size: canvas))

                let cg = ctx.cgContext
                cg.saveGState()
                cg.interpolationQuality = .none
                cg.translateBy(x: 0, y: outputSize)
                cg.scaleBy(x: 1, y: -1)
                let flippedRect = CGRect(
                    x: qrRect.origin.x,
                    y: outputSize - qrRect.maxY,
                    width: qrRect.width,
                    height: qrRect.height
                )
                cg.draw(rawCG, in: flippedRect)
                cg.restoreGState()

                if let centerLogo {
                    let ratio = min(max(logoScale, 0.14), 0.28)
                    let logoDim = (qrRect.width * ratio).rounded()
                    let badgePad = (logoDim * 0.12).rounded()
                    let badgeRect = CGRect(
                        x: (outputSize - (logoDim + badgePad * 2)) / 2,
                        y: (outputSize - (logoDim + badgePad * 2)) / 2,
                        width: logoDim + badgePad * 2,
                        height: logoDim + badgePad * 2
                    )
                    let badgePath = UIBezierPath(roundedRect: badgeRect, cornerRadius: badgeRect.width * 0.22)
                    background.setFill()
                    badgePath.fill()

                    let logoRect = badgeRect.insetBy(dx: badgePad, dy: badgePad)
                    let clipPath = UIBezierPath(roundedRect: logoRect, cornerRadius: logoRect.width * 0.18)
                    cg.saveGState()
                    clipPath.addClip()
                    centerLogo.draw(in: logoRect)
                    cg.restoreGState()
                }
            }
        }
    }

    static func detectQRCodes(in image: UIImage) throws -> [String] {
        try autoreleasepool {
            let normalized = ToolboxMediaUtilities.normalizedImage(image, maxDimension: 2200)
            guard let cg = normalized.cgImage else {
                throw ToolboxMediaError.invalidImageData
            }
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            try handler.perform([request])
            let payloads = (request.results ?? [])
                .compactMap(\.payloadStringValue)
                .filter { !$0.isEmpty }
            if !payloads.isEmpty {
                return payloads
            }
            // Secondary fallback via CoreImage CIDetector
            if let fallback = QRCodeRenderer.detectQRCode(in: normalized), !fallback.isEmpty {
                return [fallback]
            }
            throw ToolboxMediaError.noQRCodeFound
        }
    }

    static func buildWiFiPayload(ssid: String, password: String, encryption: String) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ":", with: "\\:")
        }
        let sec = encryption == "nopass" ? "nopass" : encryption
        return "WIFI:T:\(sec);S:\(esc(ssid));P:\(esc(password));;"
    }

    static func buildVCardPayload(name: String, phone: String, email: String) -> String {
        var lines = ["BEGIN:VCARD", "VERSION:3.0"]
        if !name.isEmpty { lines.append("FN:\(name)") }
        if !phone.isEmpty { lines.append("TEL:\(phone)") }
        if !email.isEmpty { lines.append("EMAIL:\(email)") }
        lines.append("END:VCARD")
        return lines.joined(separator: "\n")
    }
}

private struct QRStudioLiveScannerRepresentable: UIViewControllerRepresentable {
    var isScanningActive: Bool
    var torchOn: Bool
    var onDetected: (String) -> Void

    func makeUIViewController(context: Context) -> QRStudioCameraController {
        let vc = QRStudioCameraController()
        vc.onDetected = onDetected
        return vc
    }

    func updateUIViewController(_ uiViewController: QRStudioCameraController, context: Context) {
        uiViewController.onDetected = onDetected
        uiViewController.setScanningActive(isScanningActive)
        uiViewController.setTorch(torchOn)
    }
}

private final class QRStudioCameraController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onDetected: ((String) -> Void)?
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "meine.tools.qr.camera.session")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var isConfigured = false
    private var activeScanning = true
    private var lastValue: String = ""
    private var lastEmitTime: CFAbsoluteTime = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        setScanningActive(activeScanning)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setTorch(false)
        let captureSession = session
        sessionQueue.async {
            if captureSession.isRunning { captureSession.stopRunning() }
        }
    }

    private func configureIfNeeded() {
        guard !isConfigured else { return }
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.beginConfiguration()
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            if output.availableMetadataObjectTypes.contains(.qr) {
                output.metadataObjectTypes = [.qr]
            }
        }
        session.commitConfiguration()
        isConfigured = true

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
    }

    func setScanningActive(_ active: Bool) {
        activeScanning = active
        guard isConfigured else { return }
        let captureSession = session
        sessionQueue.async {
            if active && !captureSession.isRunning {
                captureSession.startRunning()
            } else if !active && captureSession.isRunning {
                captureSession.stopRunning()
            }
        }
    }

    func setTorch(_ enabled: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        try? device.lockForConfiguration()
        device.torchMode = enabled ? .on : .off
        device.unlockForConfiguration()
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue, !value.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self, self.activeScanning else { return }
            let now = CFAbsoluteTimeGetCurrent()
            if value == self.lastValue && (now - self.lastEmitTime) < 2.0 { return }
            self.lastValue = value
            self.lastEmitTime = now
            self.onDetected?(value)
        }
    }
}

struct QRCodeStudioView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case generate = "Tạo mã QR"
        case scan = "Quét & Đọc QR"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.openURL) private var openURL
    @State private var mode: Mode = .generate

    // Generator state
    @State private var template: QRContentTemplate = .textURL
    @State private var plainText: String = "https://github.com"
    @State private var wifiSSID: String = ""
    @State private var wifiPassword: String = ""
    @State private var wifiEncryption: String = "WPA"
    @State private var contactName: String = ""
    @State private var contactPhone: String = ""
    @State private var contactEmail: String = ""

    @State private var fgColor: Color = .black
    @State private var bgColor: Color = .white
    @State private var correctionLevel: QRErrorCorrectionLevel = .M
    @State private var logoPickerItem: PhotosPickerItem?
    @State private var centerLogo: UIImage?
    @State private var logoScale: Double = 0.22
    @State private var generatedQR: UIImage?

    // Scanner state
    @State private var cameraAuthStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var isCameraRunning = true
    @State private var torchOn = false
    @State private var scanPhotoItem: PhotosPickerItem?
    @State private var showQRFileImporter = false
    @State private var scannedPayloads: [String] = []
    @State private var latestPayload: String?

    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var sharePayload: ToolboxSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    private var activePayload: String {
        switch template {
        case .textURL:
            return plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        case .wifi:
            let ssid = wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ssid.isEmpty else { return "" }
            return QRCodeStudioEngine.buildWiFiPayload(ssid: ssid, password: wifiPassword, encryption: wifiEncryption)
        case .contact:
            let n = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
            let p = contactPhone.trimmingCharacters(in: .whitespacesAndNewlines)
            let e = contactEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !n.isEmpty || !p.isEmpty || !e.isEmpty else { return "" }
            return QRCodeStudioEngine.buildVCardPayload(name: n, phone: p, email: e)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Chế độ QR", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                if mode == .generate {
                    generatorSection
                } else {
                    scannerSection
                }

                if let statusMessage {
                    ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                }
            }
            .padding(16)
        }
        .background(Color.clear)
        .navigationTitle("Mã QR Studio")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onAppear {
            regenerateQR()
            cameraAuthStatus = AVCaptureDevice.authorizationStatus(for: .video)
        }
        .onChange(of: activePayload) { _, _ in regenerateQR() }
        .onChange(of: fgColor) { _, _ in regenerateQR() }
        .onChange(of: bgColor) { _, _ in regenerateQR() }
        .onChange(of: correctionLevel) { _, _ in regenerateQR() }
        .onChange(of: logoScale) { _, _ in regenerateQR() }
        .onChange(of: logoPickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        centerLogo = ToolboxMediaUtilities.normalizedImage(img, maxDimension: 512)
                        if correctionLevel == .L || correctionLevel == .M {
                            correctionLevel = .H
                        }
                        regenerateQR()
                    }
                }
            }
        }
        .onChange(of: scanPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run { decodeQRFromImage(img) }
                }
            }
        }
        .sheet(isPresented: $showQRFileImporter) {
            DocumentPicker(contentTypes: [.image]) { url in
                if let data = ToolboxMediaUtilities.loadPickedData(from: url),
                   let img = UIImage(data: data) {
                    decodeQRFromImage(img)
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var generatorSection: some View {
        VStack(spacing: 16) {
            // Preview Card
            VStack(spacing: 12) {
                if let qr = generatedQR {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 230, height: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 56, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("Nhập nội dung để tạo mã QR")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 220, height: 220)
                }

                if generatedQR != nil {
                    HStack(spacing: 10) {
                        Button {
                            saveQRToPhotos()
                        } label: {
                            Label("Lưu PNG HD", systemImage: "square.and.arrow.down")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            shareQR()
                        } label: {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(16)
            .meineSurface(.card, cornerRadius: 20)

            // Input Form Card
            VStack(alignment: .leading, spacing: 12) {
                Picker("Loại dữ liệu", selection: $template) {
                    ForEach(QRContentTemplate.allCases) { tpl in
                        Text(tpl.rawValue).tag(tpl)
                    }
                }
                .pickerStyle(.segmented)

                switch template {
                case .textURL:
                    TextField("Nhập liên kết URL hoặc văn bản…", text: $plainText, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                case .wifi:
                    TextField("Tên Wi-Fi (SSID)", text: $wifiSSID)
                        .textFieldStyle(.roundedBorder)
                    TextField("Mật khẩu Wi-Fi", text: $wifiPassword)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Bảo mật", selection: $wifiEncryption) {
                        Text("WPA/WPA2").tag("WPA")
                        Text("WEP").tag("WEP")
                        Text("Không mật khẩu").tag("nopass")
                    }
                    .pickerStyle(.segmented)
                case .contact:
                    TextField("Họ tên", text: $contactName)
                        .textFieldStyle(.roundedBorder)
                    TextField("Số điện thoại", text: $contactPhone)
                        .keyboardType(.phonePad)
                        .textFieldStyle(.roundedBorder)
                    TextField("Email", text: $contactEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .textFieldStyle(.roundedBorder)
                }
            }
            .padding(14)
            .meineSurface(.card, cornerRadius: 20)

            // Style Card
            VStack(alignment: .leading, spacing: 12) {
                Text("Tùy biến giao diện QR")
                    .font(.subheadline.weight(.semibold))

                ColorPicker("Màu mã QR (Foreground)", selection: $fgColor, supportsOpacity: false)
                    .font(.subheadline)
                ColorPicker("Màu nền (Background)", selection: $bgColor, supportsOpacity: false)
                    .font(.subheadline)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Mức sửa lỗi (Error Correction)")
                        .font(.subheadline)
                    Picker("Sửa lỗi", selection: $correctionLevel) {
                        ForEach(QRErrorCorrectionLevel.allCases) { lvl in
                            Text(lvl.label).tag(lvl)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Divider()

                HStack(spacing: 12) {
                    if let centerLogo {
                        Image(uiImage: centerLogo)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    PhotosPicker(selection: $logoPickerItem, matching: .images) {
                        Label(centerLogo == nil ? "Thêm Logo ở giữa" : "Đổi Logo", systemImage: "photo.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    if centerLogo != nil {
                        Button("Bỏ Logo", role: .destructive) {
                            centerLogo = nil
                            regenerateQR()
                        }
                        .font(.caption.weight(.semibold))
                    }
                }

                if centerLogo != nil {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Kích thước Logo: \(Int((logoScale * 100).rounded()))%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(value: $logoScale, in: 0.14...0.26, step: 0.01)
                    }
                }
            }
            .padding(14)
            .meineSurface(.card, cornerRadius: 20)
        }
    }

    private var scannerSection: some View {
        VStack(spacing: 16) {
            // Camera scanner box
            VStack(spacing: 12) {
                if AVCaptureDevice.default(for: .video) == nil {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.metering.unknown")
                            .font(.system(size: 36))
                            .foregroundStyle(.secondary)
                        Text("Thiết bị không có Camera. Hãy dùng chức năng đọc QR từ Ảnh bên dưới.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                } else if cameraAuthStatus == .authorized {
                    ZStack {
                        QRStudioLiveScannerRepresentable(
                            isScanningActive: isCameraRunning,
                            torchOn: torchOn
                        ) { detected in
                            handleScannedCode(detected)
                        }
                        .frame(height: 270)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(accent, lineWidth: 2.5)
                            .frame(width: 180, height: 180)
                    }

                    HStack(spacing: 10) {
                        Button {
                            isCameraRunning.toggle()
                        } label: {
                            Label(isCameraRunning ? "Tạm dừng" : "Tiếp tục quét", systemImage: isCameraRunning ? "pause.fill" : "play.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            torchOn.toggle()
                        } label: {
                            Label(torchOn ? "Tắt đèn" : "Đèn flash", systemImage: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(torchOn ? Color.yellow.opacity(0.25) : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                } else if cameraAuthStatus == .notDetermined {
                    VStack(spacing: 10) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 42, weight: .light))
                            .foregroundStyle(accent)
                        Text("Cần quyền Camera để quét mã QR trực tiếp")
                            .font(.subheadline.weight(.medium))
                        Button("Cấp quyền Camera") {
                            AVCaptureDevice.requestAccess(for: .video) { granted in
                                DispatchQueue.main.async {
                                    cameraAuthStatus = granted ? .authorized : .denied
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.fill.badge.ellipsis")
                            .font(.system(size: 36))
                            .foregroundStyle(.orange)
                        Text("Quyền Camera đang bị tắt.")
                            .font(.subheadline.weight(.semibold))
                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                            Button("Mở Cài đặt") { openURL(settingsURL) }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                }

                HStack(spacing: 10) {
                    PhotosPicker(selection: $scanPhotoItem, matching: .images) {
                        Label("Đọc QR từ Ảnh", systemImage: "doc.viewfinder")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showQRFileImporter = true
                    } label: {
                        Label("Từ Tệp", systemImage: "folder")
                            .font(.subheadline.weight(.semibold))
                            .frame(height: 44)
                            .padding(.horizontal, 14)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .meineSurface(.card, cornerRadius: 20)

            // Latest scanned result card
            if let latestPayload {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Kết quả mã QR", systemImage: "checkmark.seal.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                        Spacer()
                        Text(classifyPayload(latestPayload))
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.15), in: Capsule())
                            .foregroundStyle(accent)
                    }

                    Text(latestPayload)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = latestPayload
                            HapticTap.success()
                            statusIsError = false
                            statusMessage = "Đã sao chép nội dung mã QR."
                        } label: {
                            Label("Sao chép", systemImage: "doc.on.doc")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                        }
                        .buttonStyle(.plain)

                        if let url = extractOpenableURL(from: latestPayload) {
                            Button {
                                openURL(url)
                            } label: {
                                Label("Mở URL", systemImage: "safari")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 42)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
                .meineSurface(.card, cornerRadius: 20)
            }

            if scannedPayloads.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Lịch sử phiên quét (\(scannedPayloads.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(scannedPayloads, id: \.self) { code in
                        Button {
                            latestPayload = code
                        } label: {
                            HStack {
                                Text(code)
                                    .font(.caption.monospaced())
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "doc.on.doc")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .meineSurface(.card, cornerRadius: 20)
            }
        }
    }

    private func regenerateQR() {
        let payload = activePayload
        guard !payload.isEmpty else {
            generatedQR = nil
            return
        }
        generatedQR = QRCodeStudioEngine.generateHDQRImage(
            payload: payload,
            foreground: UIColor(fgColor),
            background: UIColor(bgColor),
            correctionLevel: correctionLevel,
            centerLogo: centerLogo,
            logoScale: CGFloat(logoScale)
        )
    }

    private func saveQRToPhotos() {
        guard let qr = generatedQR, let data = qr.pngData() else { return }
        Task {
            do {
                try await ToolboxMediaUtilities.saveImageDataToPhotos(
                    data,
                    utType: .png,
                    filename: "meine_qr_\(Int(Date().timeIntervalSince1970)).png"
                )
                await MainActor.run {
                    HapticTap.success()
                    statusIsError = false
                    statusMessage = "Đã lưu mã QR HD (1024×1024 PNG) vào Thư viện Ảnh."
                }
            } catch {
                await MainActor.run {
                    HapticTap.warning()
                    statusIsError = true
                    statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func shareQR() {
        guard let qr = generatedQR, let data = qr.pngData() else { return }
        if let url = try? ToolboxMediaUtilities.writeTempExportFile(data: data, filename: "meine_qr_\(Int(Date().timeIntervalSince1970)).png") {
            sharePayload = ToolboxSharePayload(items: [url])
        }
    }

    private func handleScannedCode(_ code: String) {
        HapticTap.success()
        latestPayload = code
        if !scannedPayloads.contains(code) {
            scannedPayloads.insert(code, at: 0)
        }
        statusIsError = false
        statusMessage = "Đã nhận diện mã QR thành công."
    }

    private func decodeQRFromImage(_ image: UIImage) {
        Task.detached(priority: .userInitiated) {
            do {
                let results = try QRCodeStudioEngine.detectQRCodes(in: image)
                await MainActor.run {
                    if let first = results.first {
                        self.handleScannedCode(first)
                        for extra in results.dropFirst() where !self.scannedPayloads.contains(extra) {
                            self.scannedPayloads.append(extra)
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    HapticTap.warning()
                    self.statusIsError = true
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func classifyPayload(_ payload: String) -> String {
        let lower = payload.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return "URL" }
        if lower.hasPrefix("wifi:") { return "Wi-Fi" }
        if lower.hasPrefix("begin:vcard") { return "vCard" }
        if lower.hasPrefix("mailto:") { return "Email" }
        if lower.hasPrefix("tel:") { return "Điện thoại" }
        return "Văn bản"
    }

    private func extractOpenableURL(from payload: String) -> URL? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto", "tel", "sms"].contains(scheme) else {
            return nil
        }
        return url
    }
}

// MARK: - 7. EXIF & GPS Inspector + Privacy Stripper (Xem & Xóa EXIF/GPS)

struct ExifFieldItem: Identifiable {
    let id = UUID()
    let label: String
    let value: String
}

struct ExifGPSCoordinate {
    let latitude: Double
    let longitude: Double
    let altitudeMeters: Double?

    var formatted: String {
        String(format: "%.6f, %.6f", latitude, longitude)
    }

    var appleMapsURL: URL? {
        URL(string: String(format: "https://maps.apple.com/?ll=%.6f,%.6f&q=Vi+tri+anh", latitude, longitude))
    }
}

struct ExifMetadataSection: Identifiable {
    var id: String { section }
    let section: String
    let items: [ExifFieldItem]
}

struct ExifInspectionReport {
    let fileSizeBytes: Int64
    let pixelWidth: Int
    let pixelHeight: Int
    let cameraFields: [ExifFieldItem]
    let exposureFields: [ExifFieldItem]
    let imageFields: [ExifFieldItem]
    let gps: ExifGPSCoordinate?
    let rawSections: [ExifMetadataSection]

    var hasSensitiveMetadata: Bool {
        gps != nil || !cameraFields.isEmpty || !exposureFields.isEmpty
    }
}

enum ExifInspectorEngine {
    static func inspect(data: Data) -> ExifInspectionReport {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
            return ExifInspectionReport(
                fileSizeBytes: Int64(data.count),
                pixelWidth: 0,
                pixelHeight: 0,
                cameraFields: [],
                exposureFields: [],
                imageFields: [],
                gps: nil,
                rawSections: []
            )
        }

        let pixelW = (props[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
        let pixelH = (props[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
        let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let gpsDict = props[kCGImagePropertyGPSDictionary as String] as? [String: Any] ?? [:]

        var camera: [ExifFieldItem] = []
        if let make = tiff[kCGImagePropertyTIFFMake as String] as? String {
            camera.append(.init(label: "Hãng máy", value: make))
        }
        if let model = tiff[kCGImagePropertyTIFFModel as String] as? String {
            camera.append(.init(label: "Thiết bị", value: model))
        }
        if let lens = exif[kCGImagePropertyExifLensModel as String] as? String {
            camera.append(.init(label: "Ống kính", value: lens))
        }
        if let software = tiff[kCGImagePropertyTIFFSoftware as String] as? String {
            camera.append(.init(label: "Phần mềm", value: software))
        }
        if let dateOrig = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String {
            camera.append(.init(label: "Ngày chụp", value: dateOrig))
        } else if let dateTiff = tiff[kCGImagePropertyTIFFDateTime as String] as? String {
            camera.append(.init(label: "Ngày ghi", value: dateTiff))
        }

        var exposure: [ExifFieldItem] = []
        if let isos = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber], let firstISO = isos.first {
            exposure.append(.init(label: "ISO", value: "ISO \(firstISO.intValue)"))
        }
        if let expTime = (exif[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue, expTime > 0 {
            let formatted = expTime < 1.0 ? "1/\(Int((1.0 / expTime).rounded())) s" : String(format: "%.2f s", expTime)
            exposure.append(.init(label: "Tốc độ màn trập", value: formatted))
        }
        if let fNum = (exif[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue, fNum > 0 {
            exposure.append(.init(label: "Khẩu độ", value: String(format: "f/%.1f", fNum)))
        }
        if let focal = (exif[kCGImagePropertyExifFocalLength as String] as? NSNumber)?.doubleValue, focal > 0 {
            let eq35 = (exif[kCGImagePropertyExifFocalLenIn35mmFilm as String] as? NSNumber)?.intValue
            let text = eq35 != nil ? String(format: "%.1f mm (%d mm eq)", focal, eq35 ?? 0) : String(format: "%.1f mm", focal)
            exposure.append(.init(label: "Tiêu cự", value: text))
        }
        if let bias = (exif[kCGImagePropertyExifExposureBiasValue as String] as? NSNumber)?.doubleValue {
            exposure.append(.init(label: "Bù sáng (EV)", value: String(format: "%+.1f EV", bias)))
        }
        if let flash = (exif[kCGImagePropertyExifFlash as String] as? NSNumber)?.intValue {
            exposure.append(.init(label: "Đèn Flash", value: (flash & 1) == 1 ? "Có bật" : "Không bật"))
        }

        var imageInfo: [ExifFieldItem] = []
        if pixelW > 0 && pixelH > 0 {
            let mp = Double(pixelW * pixelH) / 1_000_000.0
            imageInfo.append(.init(label: "Độ phân giải", value: String(format: "%d × %d (%.1f MP)", pixelW, pixelH, mp)))
        }
        imageInfo.append(.init(label: "Dung lượng", value: ToolboxMediaUtilities.formatBytes(Int64(data.count))))
        if let colorModel = props[kCGImagePropertyColorModel as String] as? String {
            imageInfo.append(.init(label: "Hệ màu", value: colorModel))
        }
        if let profile = props[kCGImagePropertyProfileName as String] as? String {
            imageInfo.append(.init(label: "Không gian màu", value: profile))
        }
        if let depth = (props[kCGImagePropertyDepth as String] as? NSNumber)?.intValue {
            imageInfo.append(.init(label: "Độ sâu màu", value: "\(depth)-bit"))
        }
        if let dpiW = (props[kCGImagePropertyDPIWidth as String] as? NSNumber)?.intValue {
            imageInfo.append(.init(label: "DPI", value: "\(dpiW)"))
        }

        var gps: ExifGPSCoordinate?
        if let rawLat = (gpsDict[kCGImagePropertyGPSLatitude as String] as? NSNumber)?.doubleValue,
           let rawLon = (gpsDict[kCGImagePropertyGPSLongitude as String] as? NSNumber)?.doubleValue {
            let latRef = (gpsDict[kCGImagePropertyGPSLatitudeRef as String] as? String)?.uppercased() ?? "N"
            let lonRef = (gpsDict[kCGImagePropertyGPSLongitudeRef as String] as? String)?.uppercased() ?? "E"
            let lat = latRef == "S" ? -abs(rawLat) : abs(rawLat)
            let lon = lonRef == "W" ? -abs(rawLon) : abs(rawLon)
            var alt: Double?
            if let rawAlt = (gpsDict[kCGImagePropertyGPSAltitude as String] as? NSNumber)?.doubleValue {
                let altRef = (gpsDict[kCGImagePropertyGPSAltitudeRef as String] as? NSNumber)?.intValue ?? 0
                alt = altRef == 1 ? -abs(rawAlt) : abs(rawAlt)
            }
            gps = ExifGPSCoordinate(latitude: lat, longitude: lon, altitudeMeters: alt)
        }

        var rawSections: [ExifMetadataSection] = []
        for (key, value) in props.sorted(by: { $0.key < $1.key }) {
            if let dict = value as? [String: Any], !dict.isEmpty {
                let cleanSection = key.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
                let items = dict.sorted(by: { $0.key < $1.key }).map { k, v in
                    ExifFieldItem(label: k, value: stringifyMetaValue(v))
                }
                rawSections.append(ExifMetadataSection(section: cleanSection, items: items))
            }
        }

        return ExifInspectionReport(
            fileSizeBytes: Int64(data.count),
            pixelWidth: pixelW,
            pixelHeight: pixelH,
            cameraFields: camera,
            exposureFields: exposure,
            imageFields: imageInfo,
            gps: gps,
            rawSections: rawSections
        )
    }

    /// Strips 100% of EXIF, GPS, TIFF, IPTC, XMP, and MakerNote metadata by re-encoding normalized pixel data cleanly.
    static func stripAllMetadata(from data: Data) throws -> (data: Data, utType: UTType, fileExtension: String) {
        try autoreleasepool {
            guard let rawImage = UIImage(data: data) else {
                throw ToolboxMediaError.invalidImageData
            }
            let cleanImage = ToolboxMediaUtilities.normalizedImage(rawImage, maxDimension: nil)
            let hasAlpha = ToolboxMediaUtilities.imageHasAlpha(cleanImage)
            if hasAlpha, let pngData = cleanImage.pngData() {
                return (pngData, .png, "png")
            }
            if let jpegData = cleanImage.jpegData(compressionQuality: 0.95) {
                return (jpegData, .jpeg, "jpg")
            }
            throw ToolboxMediaError.encodingFailed("Không thể tạo bản ảnh sạch EXIF.")
        }
    }

    private static func stringifyMetaValue(_ value: Any) -> String {
        if let arr = value as? [Any] {
            return arr.map { "\($0)" }.joined(separator: ", ")
        }
        return "\(value)"
    }
}

struct ExifInspectorToolView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.openURL) private var openURL
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var rawData: Data?
    @State private var previewImage: UIImage?
    @State private var report: ExifInspectionReport?
    @State private var showRawMetadata = false
    @State private var isProcessing = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var sharePayload: ToolboxSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $photoPickerItem, matching: .images) {
                        Label("Chọn từ Ảnh", systemImage: "photo.on.rectangle.angled")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Chọn Tệp gốc", systemImage: "folder")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if let report {
                    headerPreviewCard(report: report)

                    if let gps = report.gps {
                        gpsCard(gps: gps)
                    }

                    if !report.cameraFields.isEmpty {
                        metadataSectionCard(title: "Máy ảnh & Ống kính", icon: "camera.fill", items: report.cameraFields)
                    }

                    if !report.exposureFields.isEmpty {
                        metadataSectionCard(title: "Thông số chụp", icon: "dial.medium.fill", items: report.exposureFields)
                    }

                    if !report.imageFields.isEmpty {
                        metadataSectionCard(title: "Thông tin ảnh & Màu sắc", icon: "photo.fill", items: report.imageFields)
                    }

                    privacyStripCard

                    if !report.rawSections.isEmpty {
                        DisclosureGroup("Tất cả thẻ Metadata thô (\(report.rawSections.count) nhóm)", isExpanded: $showRawMetadata) {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(report.rawSections) { group in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(group.section)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(accent)
                                        ForEach(group.items) { item in
                                            HStack(alignment: .top) {
                                                Text(item.label)
                                                    .font(.caption2.monospaced())
                                                    .foregroundStyle(.secondary)
                                                Spacer(minLength: 8)
                                                Text(item.value)
                                                    .font(.caption2.monospaced())
                                                    .multilineTextAlignment(.trailing)
                                                    .textSelection(.enabled)
                                            }
                                            Divider().opacity(0.4)
                                        }
                                    }
                                }
                            }
                            .padding(.top, 8)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(14)
                        .meineSurface(.card, cornerRadius: 20)
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.aperture")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(accent)
                        Text("Xem đầy đủ EXIF, thông số máy ảnh, tọa độ GPS và xóa sạch siêu dữ liệu để bảo vệ quyền riêng tư.")
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(32)
                    .meineSurface(.card, cornerRadius: 20)
                }

                if let statusMessage {
                    ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                }
            }
            .padding(16)
        }
        .background(Color.clear)
        .navigationTitle("Xem EXIF & GPS")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onChange(of: photoPickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await MainActor.run { inspectData(data) }
                }
            }
        }
        .sheet(isPresented: $showFileImporter) {
            DocumentPicker(contentTypes: [.image]) { url in
                if let data = ToolboxMediaUtilities.loadPickedData(from: url) {
                    inspectData(data)
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private func headerPreviewCard(report: ExifInspectionReport) -> some View {
        HStack(spacing: 14) {
            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("\(report.pixelWidth) × \(report.pixelHeight) px")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                Text(ToolboxMediaUtilities.formatBytes(report.fileSizeBytes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Label(
                        report.gps != nil ? "Có tọa độ GPS" : "Không có GPS",
                        systemImage: report.gps != nil ? "location.fill" : "location.slash"
                    )
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((report.gps != nil ? Color.orange : Color.green).opacity(0.16), in: Capsule())
                    .foregroundStyle(report.gps != nil ? Color.orange : Color.green)
                }
            }
            Spacer()
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private func gpsCard(gps: ExifGPSCoordinate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Vị trí GPS ghi trong ảnh", systemImage: "mappin.and.ellipse")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            HStack {
                Text("Tọa độ")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(gps.formatted)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .textSelection(.enabled)
            }

            if let alt = gps.altitudeMeters {
                HStack {
                    Text("Độ cao")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f m", alt))
                        .font(.subheadline.monospacedDigit())
                }
            }

            HStack(spacing: 10) {
                if let mapURL = gps.appleMapsURL {
                    Button {
                        openURL(mapURL)
                    } label: {
                        Label("Mở trên Apple Maps", systemImage: "map.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    UIPasteboard.general.string = gps.formatted
                    HapticTap.success()
                    statusIsError = false
                    statusMessage = "Đã sao chép tọa độ GPS."
                } label: {
                    Label("Sao chép", systemImage: "doc.on.doc")
                        .font(.caption.weight(.semibold))
                        .frame(height: 38)
                        .padding(.horizontal, 14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private func metadataSectionCard(title: String, icon: String, items: [ExifFieldItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)

            ForEach(items) { item in
                HStack(alignment: .top) {
                    Text(item.label)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(item.value)
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private var privacyStripCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Bảo vệ quyền riêng tư", systemImage: "shield.lefthalf.filled")
                .font(.subheadline.weight(.semibold))
            Text("Loại bỏ hoàn toàn GPS, model máy ảnh, ống kính, ngày chụp và mọi thẻ EXIF/IPTC/MakerNote trước khi chia sẻ.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    stripAndExport(saveToPhotos: true)
                } label: {
                    Label("Xóa sạch EXIF & GPS (Lưu bản sạch)", systemImage: "checkmark.shield.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Color.green, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(isProcessing)

                Button {
                    stripAndExport(saveToPhotos: false)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isProcessing)
            }
        }
        .padding(14)
        .meineSurface(.card, cornerRadius: 20)
    }

    private func inspectData(_ data: Data) {
        rawData = data
        statusMessage = nil
        previewImage = ToolboxMediaUtilities.decodeDownsampledImage(from: data, maxPixelSize: 480)
        report = ExifInspectorEngine.inspect(data: data)
    }

    private func stripAndExport(saveToPhotos: Bool) {
        guard let rawData else { return }
        isProcessing = true
        statusMessage = nil

        Task.detached(priority: .userInitiated) {
            do {
                let clean = try ExifInspectorEngine.stripAllMetadata(from: rawData)
                let verified = ExifInspectorEngine.inspect(data: clean.data)
                if saveToPhotos {
                    let filename = "meine_clean_\(Int(Date().timeIntervalSince1970)).\(clean.fileExtension)"
                    try await ToolboxMediaUtilities.saveImageDataToPhotos(clean.data, utType: clean.utType, filename: filename)
                    await MainActor.run {
                        self.isProcessing = false
                        HapticTap.success()
                        self.statusIsError = false
                        let gpsCheck = verified.gps == nil ? "0 GPS, 0 EXIF" : "Đã xử lý"
                        self.statusMessage = "Đã lưu bản ảnh sạch (\(gpsCheck) · \(ToolboxMediaUtilities.formatBytes(Int64(clean.data.count)))) vào Thư viện Ảnh."
                    }
                } else {
                    let url = try ToolboxMediaUtilities.writeTempExportFile(
                        data: clean.data,
                        filename: "meine_clean_\(Int(Date().timeIntervalSince1970)).\(clean.fileExtension)"
                    )
                    await MainActor.run {
                        self.isProcessing = false
                        self.sharePayload = ToolboxSharePayload(items: [url])
                    }
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    HapticTap.warning()
                    self.statusIsError = true
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }
}
