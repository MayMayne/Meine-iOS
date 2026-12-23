import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VideoToolbox

// MARK: - Offline Video Tool Options & Models

enum OfflineVideoToolKind: String, CaseIterable, Identifiable, Sendable {
    case convertFPS
    case merge
    case reverse
    case compress
    case livePhoto
    case extractSubtitle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .convertFPS: return "Đổi FPS"
        case .merge: return "Ghép video"
        case .reverse: return "Đảo ngược"
        case .compress: return "Nén video"
        case .livePhoto: return "Live Photo"
        case .extractSubtitle: return "Trích SRT"
        }
    }

    var subtitle: String {
        switch self {
        case .convertFPS: return "Chuyển đổi 24–60 fps, giữ nguyên HDR 10-bit"
        case .merge: return "Nối nhiều video khác hướng & độ phân giải"
        case .reverse: return "Phát ngược hình ảnh & âm thanh an toàn RAM"
        case .compress: return "Giảm dung lượng với HEVC / H.264 tùy chỉnh"
        case .livePhoto: return "Tạo Live Photo chuẩn Apple và lưu vào Ảnh"
        case .extractSubtitle: return "Trích phụ đề nhúng MKV / MP4 / MOV ra SRT"
        }
    }

    var symbol: String {
        switch self {
        case .convertFPS: return "speedometer"
        case .merge: return "film.stack"
        case .reverse: return "arrow.uturn.backward.circle"
        case .compress: return "arrow.down.right.and.arrow.up.left"
        case .livePhoto: return "livephoto"
        case .extractSubtitle: return "captions.bubble"
        }
    }
}

enum OfflineTargetFPS: Int, CaseIterable, Identifiable, Sendable {
    case fps24 = 24
    case fps25 = 25
    case fps30 = 30
    case fps48 = 48
    case fps50 = 50
    case fps60 = 60

    var id: Int { rawValue }
    var title: String { "\(rawValue) fps" }
}

enum OfflineMergeContainer: String, CaseIterable, Identifiable, Sendable {
    case mp4
    case mov

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mp4: return "MP4"
        case .mov: return "MOV"
        }
    }

    var fileType: AVFileType {
        switch self {
        case .mp4: return .mp4
        case .mov: return .mov
        }
    }
}

enum OfflineCompressResolution: String, CaseIterable, Identifiable, Sendable {
    case original
    case p1080
    case p720
    case p480

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Giữ nguyên"
        case .p1080: return "1080p"
        case .p720: return "720p"
        case .p480: return "480p"
        }
    }

    var maxShortEdge: CGFloat? {
        switch self {
        case .original: return nil
        case .p1080: return 1080
        case .p720: return 720
        case .p480: return 480
        }
    }
}

enum OfflineVideoCodec: String, CaseIterable, Identifiable, Sendable {
    case hevc
    case h264

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hevc: return "HEVC"
        case .h264: return "H.264"
        }
    }

    var detail: String {
        switch self {
        case .hevc: return "Nhỏ hơn ~35–45%, hỗ trợ HDR 10-bit"
        case .h264: return "Tương thích tối đa mọi thiết bị"
        }
    }

    var avCodec: AVVideoCodecType {
        switch self {
        case .hevc: return .hevc
        case .h264: return .h264
        }
    }
}

struct OfflineVideoHDRProfile: Sendable, Equatable {
    var isHDR: Bool
    var isPQ: Bool
    var isHLG: Bool
    var colorPrimaries: String?
    var transferFunction: String?
    var ycbcrMatrix: String?

    static let sdr = OfflineVideoHDRProfile(
        isHDR: false,
        isPQ: false,
        isHLG: false,
        colorPrimaries: nil,
        transferFunction: nil,
        ycbcrMatrix: nil
    )

    var badgeTitle: String? {
        guard isHDR else { return nil }
        if isPQ { return "HDR10 (PQ)" }
        if isHLG { return "HDR (HLG)" }
        return "HDR 10-bit"
    }
}

struct OfflineVideoInfo: Sendable, Equatable {
    var url: URL
    var fileName: String
    var fileSizeBytes: Int64
    var durationSeconds: Double
    var naturalSize: CGSize
    var encodedSize: CGSize
    var preferredTransform: CGAffineTransform
    var nominalFrameRate: Float
    var estimatedBitRate: Float
    var codecFourCC: String
    var hdrProfile: OfflineVideoHDRProfile
    var hasAudio: Bool

    var isHDR: Bool { hdrProfile.isHDR }

    var resolutionLabel: String {
        "\(Int(naturalSize.width.rounded()))×\(Int(naturalSize.height.rounded()))"
    }

    var fpsLabel: String {
        guard nominalFrameRate > 0 else { return "—" }
        let rounded = (nominalFrameRate * 100).rounded() / 100
        if abs(rounded - rounded.rounded()) < 0.05 {
            return "\(Int(rounded.rounded())) fps"
        }
        return String(format: "%.2f fps", rounded)
    }

    var fileSizeLabel: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}

struct OfflineCompressionEstimate: Sendable, Equatable {
    var outputSize: CGSize
    var targetVideoBitrateBps: Int
    var targetAudioBitrateBps: Int
    var estimatedSizeBytes: Int64
    var estimatedReductionPercent: Double
}

struct OfflineCompressionResult: Sendable, Equatable {
    var outputURL: URL
    var originalSizeBytes: Int64
    var compressedSizeBytes: Int64
    var outputSize: CGSize
    var codec: OfflineVideoCodec

    var savedBytes: Int64 {
        max(0, originalSizeBytes - compressedSizeBytes)
    }

    var reductionPercent: Double {
        guard originalSizeBytes > 0 else { return 0 }
        return (Double(originalSizeBytes - compressedSizeBytes) / Double(originalSizeBytes)) * 100.0
    }
}

struct OfflineLivePhotoPackage: Sendable, Equatable {
    var photoURL: URL
    var pairedVideoURL: URL
    var assetIdentifier: String
    var keyframeSeconds: Double
    var clipDurationSeconds: Double
}

enum OfflineVideoToolError: LocalizedError, Sendable {
    case noVideoTrack
    case invalidInput(String)
    case readerFailed(String)
    case writerFailed(String)
    case exportFailed(String)
    case livePhotoFailed(String)
    case photoLibraryDenied
    case cancelled

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            return "Không tìm thấy luồng video hợp lệ trong tệp đã chọn."
        case .invalidInput(let msg):
            return msg
        case .readerFailed(let msg):
            return "Không thể đọc dữ liệu video: \(msg)"
        case .writerFailed(let msg):
            return "Không thể ghi tệp video đầu ra: \(msg)"
        case .exportFailed(let msg):
            return "Xuất video thất bại: \(msg)"
        case .livePhotoFailed(let msg):
            return "Không thể tạo Live Photo: \(msg)"
        case .photoLibraryDenied:
            return "Meine chưa có quyền lưu vào Thư viện Ảnh. Hãy cấp quyền trong Cài đặt iOS."
        case .cancelled:
            return "Đã hủy tác vụ xử lý video."
        }
    }
}

// MARK: - Thread-Safe Synchronization Helpers

private final class OfflineCancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        let v = cancelled
        lock.unlock()
        return v
    }
}

private final class OfflineOneShotGate: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false

    func tryEnter() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if fired { return false }
        fired = true
        return true
    }
}

private final class OfflinePumpBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}

// MARK: - 100% Offline Video Processing Engine (AVFoundation / VideoToolbox / ImageIO / Photos)

enum OfflineVideoToolsEngine {

    static func exportsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = docs.appendingPathComponent("MeineVideoTools", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func makeExportURL(baseName: String, suffix: String, ext: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let clean = baseName.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "_" }
            .reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = clean.isEmpty ? "video" : String(clean.prefix(40))
        let stamp = Int(Date().timeIntervalSince1970)
        return exportsDirectory().appendingPathComponent("\(safe)_\(suffix)_\(stamp).\(ext)")
    }

    private static func makeTempURL(prefix: String, ext: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meine_vtools_tmp", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(prefix)_\(UUID().uuidString).\(ext)")
    }

    private static func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private static func evenDimension(_ value: CGFloat) -> Int {
        let rounded = max(2, Int((value / 2.0).rounded()) * 2)
        return rounded
    }

    private static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        let printable = bytes.map { (32...126).contains($0) ? $0 : 32 }
        return (String(bytes: printable, encoding: .ascii) ?? "").trimmingCharacters(in: .whitespaces)
    }

    private static func inspectHDRProfile(formatDescriptions: [CMFormatDescription]) -> (codec: String, hdr: OfflineVideoHDRProfile) {
        guard let desc = formatDescriptions.first else {
            return ("", .sdr)
        }
        let codec = fourCCString(CMFormatDescriptionGetMediaSubType(desc))
        let transfer = CMFormatDescriptionGetExtension(desc, extensionKey: kCVImageBufferTransferFunctionKey) as? String
        let primaries = CMFormatDescriptionGetExtension(desc, extensionKey: kCVImageBufferColorPrimariesKey) as? String
        let matrix = CMFormatDescriptionGetExtension(desc, extensionKey: kCVImageBufferYCbCrMatrixKey) as? String

        let hlgConst = kCVImageBufferTransferFunction_ITU_R_2100_HLG as String
        let pqConst = kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String
        let bt2020Const = kCVImageBufferColorPrimaries_ITU_R_2020 as String

        let isHLG = (transfer == hlgConst) || (transfer == AVVideoTransferFunction_ITU_R_2100_HLG)
        let isPQ = (transfer == pqConst) || (transfer == AVVideoTransferFunction_SMPTE_ST_2084_PQ)
        let lowerCodec = codec.lowercased()
        let isDolbyVision = (lowerCodec == "dvh1" || lowerCodec == "dvhe" || lowerCodec == "dva1" || lowerCodec == "dvav")
        let isBT2020 = (primaries == bt2020Const) || (primaries == AVVideoColorPrimaries_ITU_R_2020)
        let isHDR = isHLG || isPQ || isDolbyVision || (isBT2020 && (lowerCodec == "hvc1" || lowerCodec == "hev1"))

        let profile = OfflineVideoHDRProfile(
            isHDR: isHDR,
            isPQ: isPQ,
            isHLG: isHLG || (isHDR && !isPQ),
            colorPrimaries: primaries,
            transferFunction: transfer,
            ycbcrMatrix: matrix
        )
        return (codec, profile)
    }

    private static func orientedSize(naturalSize: CGSize, transform: CGAffineTransform) -> CGSize {
        let rect = CGRect(origin: .zero, size: naturalSize).applying(transform)
        return CGSize(width: abs(rect.width), height: abs(rect.height))
    }

    private static func buildVideoWriterSettings(
        width: Int,
        height: Int,
        codec: OfflineVideoCodec,
        bitrateBps: Int,
        expectedFPS: Int,
        hdrProfile: OfflineVideoHDRProfile,
        preserveHDR: Bool
    ) -> [String: Any] {
        let effectiveHDR = preserveHDR && hdrProfile.isHDR && codec == .hevc
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: max(250_000, bitrateBps),
            AVVideoExpectedSourceFrameRateKey: max(15, min(120, expectedFPS)),
            AVVideoMaxKeyFrameIntervalKey: max(24, min(120, expectedFPS * 2)),
            kVTCompressionPropertyKey_RealTime as String: false
        ]

        if codec == .hevc {
            compression[AVVideoProfileLevelKey] = effectiveHDR
                ? (kVTProfileLevel_HEVC_Main10_AutoLevel as String)
                : (kVTProfileLevel_HEVC_Main_AutoLevel as String)
        } else {
            compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }

        var settings: [String: Any] = [
            AVVideoCodecKey: codec.avCodec,
            AVVideoWidthKey: max(2, width),
            AVVideoHeightKey: max(2, height),
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: compression
        ]

        if effectiveHDR {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: hdrProfile.isPQ
                    ? AVVideoTransferFunction_SMPTE_ST_2084_PQ
                    : AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020
            ]
        } else {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        }

        return settings
    }

    // MARK: - Probe Video & Thumbnail Preview

    static func probeVideo(at url: URL) async throws -> OfflineVideoInfo {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let asset = AVURLAsset(url: url)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let vTrack = videoTracks.first else {
            throw OfflineVideoToolError.noVideoTrack
        }
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        let rawNatural = (try? await vTrack.load(.naturalSize)) ?? CGSize(width: 1920, height: 1080)
        let transform = (try? await vTrack.load(.preferredTransform)) ?? .identity
        let displaySize = orientedSize(naturalSize: rawNatural, transform: transform)
        let fps = (try? await vTrack.load(.nominalFrameRate)) ?? 30
        let bitrate = (try? await vTrack.load(.estimatedDataRate)) ?? 0
        let formatDescs = (try? await vTrack.load(.formatDescriptions)) ?? []
        let (codec, hdr) = inspectHDRProfile(formatDescriptions: formatDescs)

        return OfflineVideoInfo(
            url: url,
            fileName: url.lastPathComponent,
            fileSizeBytes: fileSize(at: url),
            durationSeconds: duration.isFinite ? max(0, duration) : 0,
            naturalSize: displaySize,
            encodedSize: rawNatural,
            preferredTransform: transform,
            nominalFrameRate: fps,
            estimatedBitRate: bitrate,
            codecFourCC: codec,
            hdrProfile: hdr,
            hasAudio: !audioTracks.isEmpty
        )
    }

    static func generatePreviewFrame(
        at url: URL,
        seconds: Double,
        maxSize: CGSize = CGSize(width: 720, height: 720)
    ) async -> UIImage? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maxSize
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.15, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.15, preferredTimescale: 600)

        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        guard let result = try? await generator.compatImage(at: target) else { return nil }
        return UIImage(cgImage: result.image)
    }

    // MARK: - 1. Convert FPS (24–60 fps, Preserving 10-bit HDR / HEVC Main10 + Audio Pass-Through)

    static func convertFPS(
        inputURL: URL,
        targetFPS: OfflineTargetFPS,
        preserveHDR: Bool = true,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> URL {
        let accessed = inputURL.startAccessingSecurityScopedResource()
        defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

        onProgress?(0.02, "Đang phân tích luồng video & HDR…")
        let info = try await probeVideo(at: inputURL)
        guard info.durationSeconds > 0.05 else {
            throw OfflineVideoToolError.invalidInput("Video quá ngắn để chuyển đổi FPS.")
        }

        let asset = AVURLAsset(url: inputURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw OfflineVideoToolError.noVideoTrack
        }
        let audioTrack = (try? await asset.loadTracks(withMediaType: .audio))?.first

        let useHDR = preserveHDR && info.isHDR
        let outWidth = evenDimension(info.encodedSize.width)
        let outHeight = evenDimension(info.encodedSize.height)
        let fpsInt = targetFPS.rawValue

        // Estimate appropriate bitrate preserving source quality scaled cleanly with target FPS
        let srcFPS = max(15.0, Double(info.nominalFrameRate > 1 ? info.nominalFrameRate : 30))
        let fpsRatio = max(0.75, min(2.0, Double(fpsInt) / srcFPS))
        let pixelRefBitrate = Double(outWidth * outHeight) * (useHDR ? 0.18 : 0.12) * pow(Double(fpsInt) / 30.0, 0.7)
        let baseBitrate = info.estimatedBitRate > 200_000
            ? max(Double(info.estimatedBitRate) * fpsRatio, pixelRefBitrate * 0.75)
            : pixelRefBitrate
        let targetBitrate = min(55_000_000, max(1_500_000, Int(baseBitrate)))

        // Use `.mov` when HDR 10-bit to guarantee universal QuickTime/Photos HEVC Main10 + passthrough audio support
        let outputExt = useHDR ? "mov" : "mp4"
        let outputFileType: AVFileType = useHDR ? .mov : .mp4
        let outputURL = makeExportURL(
            baseName: inputURL.deletingPathExtension().lastPathComponent,
            suffix: "\(fpsInt)fps\(useHDR ? "_HDR10" : "")",
            ext: outputExt
        )
        try? FileManager.default.removeItem(at: outputURL)

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw OfflineVideoToolError.readerFailed(error.localizedDescription)
        }

        let pixelFormat: OSType = useHDR
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let videoReaderOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat]
        )
        videoReaderOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoReaderOutput) else {
            throw OfflineVideoToolError.readerFailed("Không thể cấu hình bộ giải mã video.")
        }
        reader.add(videoReaderOutput)

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: outputFileType)
            writer.shouldOptimizeForNetworkUse = true
        } catch {
            throw OfflineVideoToolError.writerFailed(error.localizedDescription)
        }

        let videoSettings = buildVideoWriterSettings(
            width: outWidth,
            height: outHeight,
            codec: .hevc,
            bitrateBps: targetBitrate,
            expectedFPS: fpsInt,
            hdrProfile: info.hdrProfile,
            preserveHDR: useHDR
        )
        let videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoWriterInput.expectsMediaDataInRealTime = false
        videoWriterInput.transform = info.preferredTransform

        let pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoWriterInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
                kCVPixelBufferWidthKey as String: outWidth,
                kCVPixelBufferHeightKey as String: outHeight
            ]
        )
        guard writer.canAdd(videoWriterInput) else {
            throw OfflineVideoToolError.writerFailed("Thiết bị không hỗ trợ cấu hình mã hóa \(useHDR ? "HEVC 10-bit HDR" : "HEVC").")
        }
        writer.add(videoWriterInput)

        // Audio pass-through (falls back cleanly to AAC encode if source codec is incompatible with container)
        var audioReaderOutput: AVAssetReaderTrackOutput? = nil
        var audioWriterInput: AVAssetWriterInput? = nil
        if let aTrack = audioTrack {
            let audioFormatHint = ((try? await aTrack.load(.formatDescriptions)) ?? []).first
            let passthroughInput = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: nil,
                sourceFormatHint: audioFormatHint
            )
            passthroughInput.expectsMediaDataInRealTime = false

            let passthroughReaderOut = AVAssetReaderTrackOutput(track: aTrack, outputSettings: nil)
            passthroughReaderOut.alwaysCopiesSampleData = false

            if writer.canAdd(passthroughInput) && reader.canAdd(passthroughReaderOut) {
                writer.add(passthroughInput)
                reader.add(passthroughReaderOut)
                audioWriterInput = passthroughInput
                audioReaderOutput = passthroughReaderOut
            } else {
                let pcmReadOut = AVAssetReaderTrackOutput(
                    track: aTrack,
                    outputSettings: [
                        AVFormatIDKey: kAudioFormatLinearPCM,
                        AVSampleRateKey: 48_000,
                        AVNumberOfChannelsKey: 2,
                        AVLinearPCMBitDepthKey: 16,
                        AVLinearPCMIsFloatKey: false,
                        AVLinearPCMIsBigEndianKey: false,
                        AVLinearPCMIsNonInterleaved: false
                    ]
                )
                let aacWriteIn = AVAssetWriterInput(
                    mediaType: .audio,
                    outputSettings: [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVSampleRateKey: 48_000,
                        AVNumberOfChannelsKey: 2,
                        AVEncoderBitRateKey: 192_000
                    ]
                )
                aacWriteIn.expectsMediaDataInRealTime = false
                if writer.canAdd(aacWriteIn) && reader.canAdd(pcmReadOut) {
                    writer.add(aacWriteIn)
                    reader.add(pcmReadOut)
                    audioWriterInput = aacWriteIn
                    audioReaderOutput = pcmReadOut
                }
            }
        }

        guard reader.startReading() else {
            throw OfflineVideoToolError.readerFailed(reader.error?.localizedDescription ?? "Không khởi chạy được bộ đọc video.")
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw OfflineVideoToolError.writerFailed(writer.error?.localizedDescription ?? "Không khởi chạy được bộ ghi video.")
        }
        writer.startSession(atSourceTime: .zero)

        let stageText = useHDR
            ? "Đang chuyển đổi \(fpsInt) fps (HEVC Main10 HDR)…"
            : "Đang chuyển đổi sang \(fpsInt) fps…"
        onProgress?(0.05, stageText)

        let totalFrames = max(1, Int((info.durationSeconds * Double(fpsInt)).rounded()))
        let timescale = CMTimeScale(fpsInt * 1000)
        let cancelToken = OfflineCancelToken()

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let gate = OfflineOneShotGate()
                let group = DispatchGroup()
                let errBox = OfflinePumpBox<Error?>(nil)
                let errLock = NSLock()

                func recordError(_ err: Error) {
                    errLock.lock()
                    if errBox.value == nil { errBox.value = err }
                    errLock.unlock()
                }

                // Video retiming pump (strictly 2 CVPixelBuffers in memory at any instant)
                final class VideoRetimeState: @unchecked Sendable {
                    var frameIndex: Int = 0
                    var currentSample: (pts: Double, buffer: CVPixelBuffer)? = nil
                    var nextSample: (pts: Double, buffer: CVPixelBuffer)? = nil
                    var readerExhausted = false
                    var finished = false
                    var lastProgress: Double = 0.05
                }
                let vState = VideoRetimeState()
                let videoQueue = DispatchQueue(label: "meine.vtools.fps.video", qos: .userInitiated)
                let readerBox = OfflinePumpBox(reader)
                let writerBox = OfflinePumpBox(writer)
                let vOutBox = OfflinePumpBox(videoReaderOutput)
                let vInBox = OfflinePumpBox(videoWriterInput)
                let adaptorBox = OfflinePumpBox(pixelAdaptor)

                func pullNextDecodedFrame() -> (pts: Double, buffer: CVPixelBuffer)? {
                    while let sample = vOutBox.value.copyNextSampleBuffer() {
                        if let pb = CMSampleBufferGetImageBuffer(sample) {
                            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                            return (pts.isFinite ? max(0, pts) : 0, pb)
                        }
                    }
                    vState.readerExhausted = true
                    return nil
                }

                group.enter()
                vInBox.value.requestMediaDataWhenReady(on: videoQueue) {
                    guard !vState.finished else { return }

                    while vInBox.value.isReadyForMoreMediaData {
                        if cancelToken.isCancelled {
                            vState.finished = true
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        if vState.frameIndex >= totalFrames {
                            vState.finished = true
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        if vState.currentSample == nil && !vState.readerExhausted {
                            vState.currentSample = pullNextDecodedFrame()
                            vState.nextSample = vState.readerExhausted ? nil : pullNextDecodedFrame()
                        }

                        guard var curr = vState.currentSample else {
                            vState.finished = true
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        let targetPTS = CMTime(value: Int64(vState.frameIndex) * 1000, timescale: timescale)
                        let targetSec = targetPTS.seconds

                        // Advance 2-frame sliding window to straddle targetSec
                        while let nxt = vState.nextSample, nxt.pts <= targetSec {
                            curr = nxt
                            vState.currentSample = curr
                            vState.nextSample = vState.readerExhausted ? nil : pullNextDecodedFrame()
                        }

                        let chosenBuffer: CVPixelBuffer = {
                            if let nxt = vState.nextSample, abs(nxt.pts - targetSec) < abs(curr.pts - targetSec) {
                                return nxt.buffer
                            }
                            return curr.buffer
                        }()

                        if !adaptorBox.value.append(chosenBuffer, withPresentationTime: targetPTS) {
                            let msg = writerBox.value.error?.localizedDescription ?? "Không ghi được khung hình tại \(vState.frameIndex)."
                            recordError(OfflineVideoToolError.writerFailed(msg))
                            vState.finished = true
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        vState.frameIndex += 1
                        let progress = 0.05 + 0.90 * (Double(vState.frameIndex) / Double(totalFrames))
                        if progress - vState.lastProgress >= 0.02 || vState.frameIndex == totalFrames {
                            vState.lastProgress = progress
                            onProgress?(min(0.95, progress), stageText)
                        }
                    }
                }

                // Concurrent audio pass-through pump (prevents AVAssetWriter interleaving stalls)
                if let aOut = audioReaderOutput, let aIn = audioWriterInput {
                    let audioQueue = DispatchQueue(label: "meine.vtools.fps.audio", qos: .userInitiated)
                    let aOutBox = OfflinePumpBox(aOut)
                    let aInBox = OfflinePumpBox(aIn)
                    let aFinished = OfflinePumpBox(false)

                    group.enter()
                    aInBox.value.requestMediaDataWhenReady(on: audioQueue) {
                        guard !aFinished.value else { return }
                        while aInBox.value.isReadyForMoreMediaData {
                            if cancelToken.isCancelled {
                                aFinished.value = true
                                aInBox.value.markAsFinished()
                                group.leave()
                                return
                            }
                            if let sample = aOutBox.value.copyNextSampleBuffer() {
                                if !aInBox.value.append(sample) {
                                    aFinished.value = true
                                    aInBox.value.markAsFinished()
                                    group.leave()
                                    return
                                }
                            } else {
                                aFinished.value = true
                                aInBox.value.markAsFinished()
                                group.leave()
                                return
                            }
                        }
                    }
                }

                group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    guard gate.tryEnter() else { return }
                    if cancelToken.isCancelled {
                        readerBox.value.cancelReading()
                        writerBox.value.cancelWriting()
                        try? FileManager.default.removeItem(at: outputURL)
                        continuation.resume(throwing: OfflineVideoToolError.cancelled)
                        return
                    }
                    errLock.lock()
                    let capturedErr = errBox.value
                    errLock.unlock()
                    if let capturedErr {
                        readerBox.value.cancelReading()
                        writerBox.value.cancelWriting()
                        try? FileManager.default.removeItem(at: outputURL)
                        continuation.resume(throwing: capturedErr)
                        return
                    }
                    continuation.resume()
                }
            }
        } onCancel: {
            cancelToken.cancel()
        }

        if Task.isCancelled || cancelToken.isCancelled {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw OfflineVideoToolError.cancelled
        }

        onProgress?(0.97, "Đang hoàn tất tệp video…")
        await writer.finishWriting()

        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: outputURL)
            throw OfflineVideoToolError.writerFailed(writer.error?.localizedDescription ?? "Hoàn tất ghi video thất bại.")
        }

        onProgress?(1.0, "Hoàn tất chuyển đổi \(fpsInt) fps!")
        return outputURL
    }

    // MARK: - 2. Merge Multiple Videos (Transform & Orientation Aligned AVMutableComposition)

    static func mergeVideos(
        inputURLs: [URL],
        container: OfflineMergeContainer = .mp4,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> URL {
        guard inputURLs.count >= 2 else {
            throw OfflineVideoToolError.invalidInput("Hãy chọn ít nhất 2 video để ghép.")
        }

        let accessedURLs = inputURLs.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            for u in accessedURLs { u.stopAccessingSecurityScopedResource() }
        }

        onProgress?(0.03, "Đang chuẩn hóa hướng & độ phân giải \(inputURLs.count) video…")

        let composition = AVMutableComposition()
        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw OfflineVideoToolError.exportFailed("Không khởi tạo được track video ghép.")
        }
        let compAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        )

        var unifiedRenderSize: CGSize = .zero
        var maxFPS: Float = 30
        var hasAnyHDR = false
        var hasAnyAudio = false
        var cursor = CMTime.zero
        var instructions: [AVMutableVideoCompositionInstruction] = []

        for (index, url) in inputURLs.enumerated() {
            if Task.isCancelled { throw OfflineVideoToolError.cancelled }

            let asset = AVURLAsset(url: url)
            guard let srcVideo = try await asset.loadTracks(withMediaType: .video).first else {
                throw OfflineVideoToolError.invalidInput("Video #\(index + 1) không có hình ảnh hợp lệ.")
            }
            let srcAudio = (try? await asset.loadTracks(withMediaType: .audio))?.first
            let trackRange = try await srcVideo.load(.timeRange)
            let assetDur = try await asset.load(.duration)
            let segDuration: CMTime = {
                if trackRange.duration.isNumeric && CMTimeCompare(trackRange.duration, .zero) > 0 {
                    return trackRange.duration
                }
                return assetDur
            }()
            guard segDuration.isNumeric && CMTimeCompare(segDuration, .zero) > 0 else { continue }

            let rawNat = try await srcVideo.load(.naturalSize)
            let prefTransform = try await srcVideo.load(.preferredTransform)
            let display = orientedSize(naturalSize: rawNat, transform: prefTransform)
            let fps = (try? await srcVideo.load(.nominalFrameRate)) ?? 30
            if fps > maxFPS { maxFPS = fps }

            let formatDescs = (try? await srcVideo.load(.formatDescriptions)) ?? []
            if inspectHDRProfile(formatDescriptions: formatDescs).hdr.isHDR {
                hasAnyHDR = true
            }

            if unifiedRenderSize == .zero {
                // Anchor output canvas on the first clip's aspect/orientation, capped safely at 4K
                let maxEdge: CGFloat = 3840
                let scaleDown = min(1.0, maxEdge / max(1, max(display.width, display.height)))
                unifiedRenderSize = CGSize(
                    width: CGFloat(evenDimension(display.width * scaleDown)),
                    height: CGFloat(evenDimension(display.height * scaleDown))
                )
            }

            let srcStart = trackRange.start.isNumeric ? trackRange.start : .zero
            let srcRange = CMTimeRange(start: srcStart, duration: segDuration)
            try compVideoTrack.insertTimeRange(srcRange, of: srcVideo, at: cursor)

            if let srcAudio, let compAudioTrack {
                let audioRange = (try? await srcAudio.load(.timeRange)) ?? srcRange
                let audioStart = audioRange.start.isNumeric ? audioRange.start : .zero
                let audioDur = CMTimeMinimum(segDuration, audioRange.duration.isNumeric ? audioRange.duration : segDuration)
                if CMTimeCompare(audioDur, .zero) > 0 {
                    try? compAudioTrack.insertTimeRange(CMTimeRange(start: audioStart, duration: audioDur), of: srcAudio, at: cursor)
                    hasAnyAudio = true
                }
            }

            // Build exact normalized orientation + aspect-fit transform for this clip into unifiedRenderSize
            let rawBounds = CGRect(origin: .zero, size: rawNat).applying(prefTransform)
            let normalized = prefTransform.concatenating(
                CGAffineTransform(translationX: -rawBounds.minX, y: -rawBounds.minY)
            )
            let safeW = max(1.0, rawBounds.width)
            let safeH = max(1.0, rawBounds.height)
            let fitScale = min(unifiedRenderSize.width / safeW, unifiedRenderSize.height / safeH)
            let fittedW = safeW * fitScale
            let fittedH = safeH * fitScale
            let offsetX = (unifiedRenderSize.width - fittedW) * 0.5
            let offsetY = (unifiedRenderSize.height - fittedH) * 0.5

            let finalTransform = normalized
                .concatenating(CGAffineTransform(scaleX: fitScale, y: fitScale))
                .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY))

            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideoTrack)
            layerInstruction.setTransform(finalTransform, at: cursor)

            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: cursor, duration: segDuration)
            instruction.layerInstructions = [layerInstruction]
            instructions.append(instruction)

            cursor = CMTimeAdd(cursor, segDuration)
        }

        if !hasAnyAudio, let compAudioTrack {
            composition.removeTrack(compAudioTrack)
        }

        guard !instructions.isEmpty && CMTimeCompare(cursor, .zero) > 0 else {
            throw OfflineVideoToolError.invalidInput("Không có đoạn video hợp lệ nào để ghép.")
        }

        let targetFPS = Int32(max(24, min(60, Int(maxFPS.rounded()))))
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = unifiedRenderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: targetFPS)
        videoComposition.instructions = instructions

        let presetName: String = (hasAnyHDR && container == .mov)
            ? AVAssetExportPresetHEVCHighestQuality
            : AVAssetExportPresetHighestQuality
        guard let exporter = AVAssetExportSession(asset: composition, presetName: presetName)
            ?? AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw OfflineVideoToolError.exportFailed("Không khởi tạo được trình xuất ghép video.")
        }

        let outputURL = makeExportURL(
            baseName: inputURLs.first?.deletingPathExtension().lastPathComponent ?? "merged",
            suffix: "merged_\(inputURLs.count)clips",
            ext: container.rawValue
        )
        try? FileManager.default.removeItem(at: outputURL)

        exporter.videoComposition = videoComposition
        exporter.shouldOptimizeForNetworkUse = true

        onProgress?(0.10, "Đang ghép và xuất \(inputURLs.count) video (\(container.title))…")

        do {
            try await exporter.compatExport(to: outputURL, as: container.fileType) { rawFrac in
                let frac = 0.10 + 0.88 * min(1.0, max(0.0, rawFrac))
                onProgress?(frac, "Đang ghép video… \(Int((rawFrac * 100).rounded()))%")
            }
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: outputURL)
            throw OfflineVideoToolError.cancelled
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw OfflineVideoToolError.exportFailed(error.localizedDescription)
        }

        onProgress?(1.0, "Đã ghép xong \(inputURLs.count) video!")
        return outputURL
    }

    // MARK: - 3. Reverse Video (Strictly Bounded-RAM Chunked Reverse + Reversed PCM Audio)

    static func reverseVideo(
        inputURL: URL,
        reverseAudio: Bool = true,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> URL {
        let accessed = inputURL.startAccessingSecurityScopedResource()
        defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

        onProgress?(0.02, "Đang phân tích video để đảo ngược…")
        let info = try await probeVideo(at: inputURL)
        guard info.durationSeconds > 0.1 else {
            throw OfflineVideoToolError.invalidInput("Video quá ngắn để đảo ngược.")
        }

        let asset = AVURLAsset(url: inputURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw OfflineVideoToolError.noVideoTrack
        }
        let audioTrack = reverseAudio ? (try? await asset.loadTracks(withMediaType: .audio))?.first : nil

        let useHDR = info.isHDR
        let outWidth = evenDimension(info.encodedSize.width)
        let outHeight = evenDimension(info.encodedSize.height)
        let fps = max(15.0, min(120.0, Double(info.nominalFrameRate > 1 ? info.nominalFrameRate : 30)))

        // Dynamic chunk sizing keeps peak uncompressed frame RAM <= ~110 MB even at 4K 60fps
        let bytesPerFrame = Double(outWidth * outHeight) * (useHDR ? 3.0 : 1.5)
        let maxFramesPerChunk = max(12, min(60, Int((110.0 * 1024.0 * 1024.0) / max(1.0, bytesPerFrame))))
        let chunkDuration = max(0.5, min(2.0, Double(maxFramesPerChunk) / fps))

        let totalDuration = info.durationSeconds
        var chunks: [(start: Double, end: Double)] = []
        var cursor: Double = 0
        while cursor < totalDuration {
            let nextEnd = min(totalDuration, cursor + chunkDuration)
            chunks.append((start: cursor, end: nextEnd))
            cursor = nextEnd
        }

        let outputExt = useHDR ? "mov" : "mp4"
        let outputFileType: AVFileType = useHDR ? .mov : .mp4
        let tempReversedVideoURL = makeTempURL(prefix: "rev_video", ext: outputExt)
        defer { try? FileManager.default.removeItem(at: tempReversedVideoURL) }

        let targetBitrate = info.estimatedBitRate > 300_000
            ? min(45_000_000, max(1_500_000, Int(info.estimatedBitRate)))
            : min(35_000_000, max(2_000_000, Int(Double(outWidth * outHeight) * (useHDR ? 0.16 : 0.11))))

        let pixelFormat: OSType = useHDR
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

        // Phase 1 (0% -> 75%): Chunked reverse video decoding & encoding on dedicated serial queue
        let videoProgressSpan: Double = (audioTrack != nil) ? 0.72 : 0.94
        let cancelToken = OfflineCancelToken()

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let workerQueue = DispatchQueue(label: "meine.vtools.reverse.video", qos: .userInitiated)
                let assetBox = OfflinePumpBox(asset)
                let trackBox = OfflinePumpBox(videoTrack)

                workerQueue.async {
                    do {
                        let writer = try AVAssetWriter(outputURL: tempReversedVideoURL, fileType: outputFileType)
                        writer.shouldOptimizeForNetworkUse = true

                        let videoSettings = buildVideoWriterSettings(
                            width: outWidth,
                            height: outHeight,
                            codec: .hevc,
                            bitrateBps: targetBitrate,
                            expectedFPS: Int(fps.rounded()),
                            hdrProfile: info.hdrProfile,
                            preserveHDR: useHDR
                        )
                        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
                        videoInput.expectsMediaDataInRealTime = false
                        videoInput.transform = info.preferredTransform

                        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                            assetWriterInput: videoInput,
                            sourcePixelBufferAttributes: [
                                kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
                                kCVPixelBufferWidthKey as String: outWidth,
                                kCVPixelBufferHeightKey as String: outHeight
                            ]
                        )
                        guard writer.canAdd(videoInput) else {
                            throw OfflineVideoToolError.writerFailed("Không thêm được luồng video đảo ngược.")
                        }
                        writer.add(videoInput)
                        guard writer.startWriting() else {
                            throw OfflineVideoToolError.writerFailed(writer.error?.localizedDescription ?? "Không khởi chạy bộ ghi đảo ngược.")
                        }
                        writer.startSession(atSourceTime: .zero)

                        var lastWrittenPTS = CMTime.invalid
                        let totalChunks = max(1, chunks.count)

                        for revIdx in 0..<totalChunks {
                            if cancelToken.isCancelled {
                                writer.cancelWriting()
                                throw OfflineVideoToolError.cancelled
                            }

                            let chunkIndex = totalChunks - 1 - revIdx
                            let chunk = chunks[chunkIndex]
                            let isLastChunk = (chunkIndex == totalChunks - 1)
                            let stageMsg = "Đang đảo ngược hình ảnh đoạn \(revIdx + 1)/\(totalChunks)…"
                            let baseProgress = 0.04 + videoProgressSpan * (Double(revIdx) / Double(totalChunks))
                            onProgress?(baseProgress, stageMsg)

                            try autoreleasepool {
                                let chunkReader = try AVAssetReader(asset: assetBox.value)
                                let startCM = CMTime(seconds: chunk.start, preferredTimescale: 60000)
                                let durCM = CMTime(seconds: max(0.05, chunk.end - chunk.start), preferredTimescale: 60000)
                                chunkReader.timeRange = CMTimeRange(start: startCM, duration: durCM)

                                let chunkOutput = AVAssetReaderTrackOutput(
                                    track: trackBox.value,
                                    outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat]
                                )
                                chunkOutput.alwaysCopiesSampleData = false
                                guard chunkReader.canAdd(chunkOutput) else {
                                    throw OfflineVideoToolError.readerFailed("Không đọc được đoạn video #\(chunkIndex + 1).")
                                }
                                chunkReader.add(chunkOutput)
                                guard chunkReader.startReading() else {
                                    throw OfflineVideoToolError.readerFailed(chunkReader.error?.localizedDescription ?? "Lỗi đọc đoạn video.")
                                }

                                var frameBuffer: [(pts: Double, buffer: CVPixelBuffer)] = []
                                frameBuffer.reserveCapacity(maxFramesPerChunk + 4)

                                while let sample = chunkOutput.copyNextSampleBuffer() {
                                    if cancelToken.isCancelled {
                                        chunkReader.cancelReading()
                                        throw OfflineVideoToolError.cancelled
                                    }
                                    let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                                    guard pts.isFinite else { continue }
                                    // Avoid duplicate boundary frames between consecutive chunks
                                    let inLower = pts >= chunk.start - 0.0005
                                    let inUpper = isLastChunk ? (pts <= chunk.end + 0.08) : (pts < chunk.end - 0.0005)
                                    guard inLower && inUpper,
                                          let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
                                    frameBuffer.append((pts: pts, buffer: pb))
                                }

                                chunkReader.cancelReading()
                                frameBuffer.sort { $0.pts > $1.pts }

                                for entry in frameBuffer {
                                    if cancelToken.isCancelled {
                                        throw OfflineVideoToolError.cancelled
                                    }
                                    while !videoInput.isReadyForMoreMediaData {
                                        if cancelToken.isCancelled {
                                            throw OfflineVideoToolError.cancelled
                                        }
                                        Thread.sleep(forTimeInterval: 0.004)
                                    }
                                    let revSec = max(0.0, totalDuration - entry.pts)
                                    var ptsCM = CMTime(seconds: revSec, preferredTimescale: 60000)
                                    if lastWrittenPTS.isValid && CMTimeCompare(ptsCM, lastWrittenPTS) <= 0 {
                                        ptsCM = CMTimeAdd(lastWrittenPTS, CMTime(value: 1, timescale: 600))
                                    }
                                    if !adaptor.append(entry.buffer, withPresentationTime: ptsCM) {
                                        throw OfflineVideoToolError.writerFailed(
                                            writer.error?.localizedDescription ?? "Lỗi ghi khung hình đảo ngược."
                                        )
                                    }
                                    lastWrittenPTS = ptsCM
                                }

                                frameBuffer.removeAll(keepingCapacity: false)
                            }
                        }

                        videoInput.markAsFinished()
                        let finishSem = DispatchSemaphore(value: 0)
                        writer.finishWriting {
                            finishSem.signal()
                        }
                        finishSem.wait()

                        guard writer.status == .completed else {
                            throw OfflineVideoToolError.writerFailed(writer.error?.localizedDescription ?? "Hoàn tất video đảo ngược thất bại.")
                        }
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancelToken.cancel()
        }

        if Task.isCancelled || cancelToken.isCancelled {
            throw OfflineVideoToolError.cancelled
        }

        let finalOutputURL = makeExportURL(
            baseName: inputURL.deletingPathExtension().lastPathComponent,
            suffix: "reversed",
            ext: outputExt
        )
        try? FileManager.default.removeItem(at: finalOutputURL)

        // Phase 2 (76% -> 92%): Chunked Reverse PCM Audio + Phase 3 (92% -> 100%): Lossless Passthrough Mux
        if let aTrack = audioTrack {
            onProgress?(0.78, "Đang đảo ngược luồng âm thanh PCM…")
            let tempReversedM4A = try await buildReversedAudioM4A(
                asset: asset,
                audioTrack: aTrack,
                totalDuration: totalDuration,
                onProgress: { audioFrac in
                    onProgress?(0.78 + 0.14 * audioFrac, "Đang đảo ngược âm thanh…")
                }
            )
            defer { try? FileManager.default.removeItem(at: tempReversedM4A) }

            if Task.isCancelled { throw OfflineVideoToolError.cancelled }

            onProgress?(0.93, "Đang ghép hình ảnh & âm thanh đảo ngược…")
            try await muxVideoAndAudioPassthrough(
                videoURL: tempReversedVideoURL,
                audioURL: tempReversedM4A,
                outputURL: finalOutputURL,
                fileType: outputFileType
            )
        } else {
            try FileManager.default.moveItem(at: tempReversedVideoURL, to: finalOutputURL)
        }

        onProgress?(1.0, "Hoàn tất đảo ngược video!")
        return finalOutputURL
    }

    /// Reverses an audio track in 4-second PCM chunks (<= 1.6 MB RAM per chunk) preserving L/R stereo channel order.
    private static func buildReversedAudioM4A(
        asset: AVURLAsset,
        audioTrack: AVAssetTrack,
        totalDuration: Double,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let sampleRate: Double = 48_000
        let channelCount = 2
        let tempCAF = makeTempURL(prefix: "rev_audio", ext: "caf")
        defer { try? FileManager.default.removeItem(at: tempCAF) }

        let cancelToken = OfflineCancelToken()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let audioQueue = DispatchQueue(label: "meine.vtools.reverse.audio", qos: .userInitiated)
                let assetBox = OfflinePumpBox(asset)
                let trackBox = OfflinePumpBox(audioTrack)

                audioQueue.async {
                    do {
                        guard let pcmFormat = AVAudioFormat(
                            commonFormat: .pcmFormatFloat32,
                            sampleRate: sampleRate,
                            channels: AVAudioChannelCount(channelCount),
                            interleaved: false
                        ) else {
                            throw OfflineVideoToolError.writerFailed("Không tạo được định dạng âm thanh PCM.")
                        }
                        let outCAF = try AVAudioFile(forWriting: tempCAF, settings: pcmFormat.settings)

                        let chunkSeconds: Double = 4.0
                        var ranges: [(start: Double, end: Double)] = []
                        var cur: Double = 0
                        while cur < totalDuration {
                            let end = min(totalDuration, cur + chunkSeconds)
                            ranges.append((cur, end))
                            cur = end
                        }

                        let readSettings: [String: Any] = [
                            AVFormatIDKey: kAudioFormatLinearPCM,
                            AVSampleRateKey: sampleRate,
                            AVNumberOfChannelsKey: channelCount,
                            AVLinearPCMBitDepthKey: 32,
                            AVLinearPCMIsFloatKey: true,
                            AVLinearPCMIsBigEndianKey: false,
                            AVLinearPCMIsNonInterleaved: false
                        ]

                        for revIdx in 0..<ranges.count {
                            if cancelToken.isCancelled {
                                throw OfflineVideoToolError.cancelled
                            }
                            let range = ranges[ranges.count - 1 - revIdx]
                            try autoreleasepool {
                                let reader = try AVAssetReader(asset: assetBox.value)
                                reader.timeRange = CMTimeRange(
                                    start: CMTime(seconds: range.start, preferredTimescale: 48_000),
                                    duration: CMTime(seconds: max(0.02, range.end - range.start), preferredTimescale: 48_000)
                                )
                                let output = AVAssetReaderTrackOutput(track: trackBox.value, outputSettings: readSettings)
                                output.alwaysCopiesSampleData = false
                                guard reader.canAdd(output) else { return }
                                reader.add(output)
                                guard reader.startReading() else { return }

                                var interleavedSamples: [Float] = []
                                interleavedSamples.reserveCapacity(Int(chunkSeconds * sampleRate) * channelCount)

                                while let sample = output.copyNextSampleBuffer() {
                                    guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
                                    let byteLen = CMBlockBufferGetDataLength(block)
                                    let floatCount = byteLen / MemoryLayout<Float>.size
                                    guard floatCount > 0 else { continue }
                                    var slice = [Float](repeating: 0, count: floatCount)
                                    let status = slice.withUnsafeMutableBytes { dst -> OSStatus in
                                        guard let base = dst.baseAddress else { return kCMBlockBufferBadLengthParameterErr }
                                        return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: floatCount * MemoryLayout<Float>.size, destination: base)
                                    }
                                    if status == kCMBlockBufferNoErr {
                                        interleavedSamples.append(contentsOf: slice)
                                    }
                                }
                                reader.cancelReading()

                                let frameCount = interleavedSamples.count / channelCount
                                guard frameCount > 0,
                                      let outBuffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(frameCount)),
                                      let chData = outBuffer.floatChannelData else { return }

                                let dstL = chData[0]
                                let dstR = chData[1]
                                // Write reversed frame order while strictly preserving L/R channels
                                for i in 0..<frameCount {
                                    let srcFrame = frameCount - 1 - i
                                    dstL[i] = interleavedSamples[srcFrame * channelCount]
                                    dstR[i] = interleavedSamples[srcFrame * channelCount + 1]
                                }
                                outBuffer.frameLength = AVAudioFrameCount(frameCount)
                                try outCAF.write(from: outBuffer)
                            }
                            onProgress?(Double(revIdx + 1) / Double(max(1, ranges.count)) * 0.8)
                        }

                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancelToken.cancel()
        }

        let m4aURL = makeTempURL(prefix: "rev_audio", ext: "m4a")
        try? FileManager.default.removeItem(at: m4aURL)
        let cafAsset = AVURLAsset(url: tempCAF)
        guard let exporter = AVAssetExportSession(asset: cafAsset, presetName: AVAssetExportPresetAppleM4A) else {
            throw OfflineVideoToolError.exportFailed("Không khởi tạo được bộ mã hóa âm thanh AAC.")
        }
        try await exporter.compatExport(to: m4aURL, as: .m4a)
        onProgress?(1.0)
        return m4aURL
    }

    private static func muxVideoAndAudioPassthrough(
        videoURL: URL,
        audioURL: URL,
        outputURL: URL,
        fileType: AVFileType
    ) async throws {
        let comp = AVMutableComposition()
        let vAsset = AVURLAsset(url: videoURL)
        let aAsset = AVURLAsset(url: audioURL)

        guard let vTrack = try await vAsset.loadTracks(withMediaType: .video).first,
              let compV = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw OfflineVideoToolError.noVideoTrack
        }
        let vDur = try await vAsset.load(.duration)
        let vTransform = (try? await vTrack.load(.preferredTransform)) ?? .identity
        try compV.insertTimeRange(CMTimeRange(start: .zero, duration: vDur), of: vTrack, at: .zero)
        compV.preferredTransform = vTransform

        if let aTrack = try? await aAsset.loadTracks(withMediaType: .audio).first,
           let compA = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let aDur = try await aAsset.load(.duration)
            let muxDur = CMTimeMinimum(vDur, aDur)
            if CMTimeCompare(muxDur, .zero) > 0 {
                try? compA.insertTimeRange(CMTimeRange(start: .zero, duration: muxDur), of: aTrack, at: .zero)
            }
        }

        guard let exporter = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else {
            throw OfflineVideoToolError.exportFailed("Không khởi tạo được trình ghép passthrough.")
        }
        exporter.shouldOptimizeForNetworkUse = true
        try await exporter.compatExport(to: outputURL, as: fileType)
    }

    // MARK: - 4. Compress Video (Configurable Resolution, Codec, Bitrate/Quality + Size Estimation)

    static func estimateCompression(
        for info: OfflineVideoInfo,
        resolution: OfflineCompressResolution,
        codec: OfflineVideoCodec,
        quality: Double
    ) -> OfflineCompressionEstimate {
        let clampedQ = min(1.0, max(0.15, quality))
        let srcEncodedW = max(2, info.encodedSize.width)
        let srcEncodedH = max(2, info.encodedSize.height)
        let shortEdge = min(srcEncodedW, srcEncodedH)

        let scale: CGFloat = {
            guard let maxShort = resolution.maxShortEdge, shortEdge > maxShort else { return 1.0 }
            return maxShort / shortEdge
        }()

        let outW = evenDimension(srcEncodedW * scale)
        let outH = evenDimension(srcEncodedH * scale)
        let outDisplaySize = orientedSize(
            naturalSize: CGSize(width: outW, height: outH),
            transform: info.preferredTransform
        )

        let fps = max(15.0, min(60.0, Double(info.nominalFrameRate > 1 ? info.nominalFrameRate : 30)))
        let ref1080Bps: Double = (codec == .hevc) ? 5_200_000.0 : 8_000_000.0
        let pixelScale = Double(outW * outH) / (1920.0 * 1080.0)
        let fpsScale = pow(fps / 30.0, 0.65)
        let qualityCurve = 0.14 + 0.86 * pow(clampedQ, 1.35)

        var targetVideoBps = Int((ref1080Bps * pixelScale * fpsScale * qualityCurve).rounded())
        targetVideoBps = min(32_000_000, max(250_000, targetVideoBps))

        if info.estimatedBitRate > 300_000 && clampedQ < 0.96 {
            let capFromSource = Int(Double(info.estimatedBitRate) * (0.25 + 0.72 * clampedQ))
            targetVideoBps = min(targetVideoBps, max(250_000, capFromSource))
        }

        let audioBps: Int = {
            guard info.hasAudio else { return 0 }
            return clampedQ >= 0.5 ? 128_000 : 96_000
        }()

        let duration = max(0.5, info.durationSeconds)
        let estimatedBytes = Int64(Double(targetVideoBps + audioBps) / 8.0 * duration * 1.03)
        let reduction: Double = {
            guard info.fileSizeBytes > 0 else { return 0 }
            return max(-20, min(95, (Double(info.fileSizeBytes - estimatedBytes) / Double(info.fileSizeBytes)) * 100.0))
        }()

        return OfflineCompressionEstimate(
            outputSize: outDisplaySize,
            targetVideoBitrateBps: targetVideoBps,
            targetAudioBitrateBps: audioBps,
            estimatedSizeBytes: estimatedBytes,
            estimatedReductionPercent: reduction
        )
    }

    static func compressVideo(
        inputURL: URL,
        resolution: OfflineCompressResolution,
        codec: OfflineVideoCodec,
        quality: Double,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> OfflineCompressionResult {
        let accessed = inputURL.startAccessingSecurityScopedResource()
        defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

        onProgress?(0.02, "Đang tính toán thông số nén tối ưu…")
        let info = try await probeVideo(at: inputURL)
        guard info.durationSeconds > 0.05 else {
            throw OfflineVideoToolError.invalidInput("Video quá ngắn để nén.")
        }

        let est = estimateCompression(for: info, resolution: resolution, codec: codec, quality: quality)
        let asset = AVURLAsset(url: inputURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw OfflineVideoToolError.noVideoTrack
        }
        let audioTrack = (try? await asset.loadTracks(withMediaType: .audio))?.first

        let srcEncodedW = max(2, info.encodedSize.width)
        let srcEncodedH = max(2, info.encodedSize.height)
        let shortEdge = min(srcEncodedW, srcEncodedH)
        let scale: CGFloat = {
            guard let maxShort = resolution.maxShortEdge, shortEdge > maxShort else { return 1.0 }
            return maxShort / shortEdge
        }()
        let outEncodedW = evenDimension(srcEncodedW * scale)
        let outEncodedH = evenDimension(srcEncodedH * scale)

        let preserveHDR = info.isHDR && codec == .hevc
        let pixelFormat: OSType = preserveHDR
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

        let outputURL = makeExportURL(
            baseName: inputURL.deletingPathExtension().lastPathComponent,
            suffix: "\(resolution.rawValue)_\(codec.rawValue)",
            ext: "mp4"
        )
        try? FileManager.default.removeItem(at: outputURL)

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw OfflineVideoToolError.readerFailed(error.localizedDescription)
        }

        let videoReaderOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat]
        )
        videoReaderOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoReaderOutput) else {
            throw OfflineVideoToolError.readerFailed("Không đọc được luồng video nguồn.")
        }
        reader.add(videoReaderOutput)

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
            writer.shouldOptimizeForNetworkUse = true
        } catch {
            throw OfflineVideoToolError.writerFailed(error.localizedDescription)
        }

        let fpsInt = max(24, min(60, Int((info.nominalFrameRate > 1 ? info.nominalFrameRate : 30).rounded())))
        let videoSettings = buildVideoWriterSettings(
            width: outEncodedW,
            height: outEncodedH,
            codec: codec,
            bitrateBps: est.targetVideoBitrateBps,
            expectedFPS: fpsInt,
            hdrProfile: info.hdrProfile,
            preserveHDR: preserveHDR
        )
        let videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoWriterInput.expectsMediaDataInRealTime = false
        videoWriterInput.transform = info.preferredTransform
        guard writer.canAdd(videoWriterInput) else {
            throw OfflineVideoToolError.writerFailed("Không thêm được bộ mã hóa \(codec.title).")
        }
        writer.add(videoWriterInput)

        var audioReaderOutput: AVAssetReaderTrackOutput? = nil
        var audioWriterInput: AVAssetWriterInput? = nil
        if let aTrack = audioTrack {
            let pcmOut = AVAssetReaderTrackOutput(
                track: aTrack,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: 44_100,
                    AVNumberOfChannelsKey: 2,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsNonInterleaved: false
                ]
            )
            pcmOut.alwaysCopiesSampleData = false
            let aacIn = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 44_100,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: max(64_000, est.targetAudioBitrateBps)
                ]
            )
            aacIn.expectsMediaDataInRealTime = false
            if reader.canAdd(pcmOut) && writer.canAdd(aacIn) {
                reader.add(pcmOut)
                writer.add(aacIn)
                audioReaderOutput = pcmOut
                audioWriterInput = aacIn
            }
        }

        guard reader.startReading() else {
            throw OfflineVideoToolError.readerFailed(reader.error?.localizedDescription ?? "Không khởi chạy bộ đọc nén.")
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw OfflineVideoToolError.writerFailed(writer.error?.localizedDescription ?? "Không khởi chạy bộ nén video.")
        }
        writer.startSession(atSourceTime: .zero)

        let stageText = "Đang nén \(codec.title) (\(resolution.title))…"
        onProgress?(0.05, stageText)

        try await pumpInterleavedSamples(
            reader: reader,
            writer: writer,
            videoOutput: videoReaderOutput,
            videoInput: videoWriterInput,
            audioOutput: audioReaderOutput,
            audioInput: audioWriterInput,
            totalDuration: info.durationSeconds,
            outputURL: outputURL,
            progressStart: 0.05,
            progressSpan: 0.90,
            stageText: stageText,
            onProgress: onProgress
        )

        onProgress?(0.97, "Đang hoàn tất tệp nén…")
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: outputURL)
            throw OfflineVideoToolError.writerFailed(writer.error?.localizedDescription ?? "Hoàn tất nén video thất bại.")
        }

        let compressedBytes = fileSize(at: outputURL)
        onProgress?(1.0, "Nén video hoàn tất!")

        return OfflineCompressionResult(
            outputURL: outputURL,
            originalSizeBytes: info.fileSizeBytes,
            compressedSizeBytes: compressedBytes,
            outputSize: est.outputSize,
            codec: codec
        )
    }

    // MARK: - 5. Video -> Live Photo (MakerApple["17"] Still + QuickTime Content ID + still-image-time Track + PHPhotoLibrary)

    static func prepareLivePhoto(
        inputURL: URL,
        keyframeSeconds: Double,
        clipDuration: Double = 2.5,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> OfflineLivePhotoPackage {
        let accessed = inputURL.startAccessingSecurityScopedResource()
        defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

        onProgress?(0.05, "Đang trích xuất ảnh chính (Keyframe)…")
        let info = try await probeVideo(at: inputURL)
        guard info.durationSeconds > 0.3 else {
            throw OfflineVideoToolError.livePhotoFailed("Video quá ngắn để tạo Live Photo.")
        }

        let asset = AVURLAsset(url: inputURL)
        guard let srcVideoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw OfflineVideoToolError.noVideoTrack
        }
        let srcAudioTrack = (try? await asset.loadTracks(withMediaType: .audio))?.first

        let clampedKeyTime = min(max(0, keyframeSeconds), max(0, info.durationSeconds - 0.05))
        let requestedDur = min(3.0, max(1.5, clipDuration))
        let effectiveDur = min(requestedDur, info.durationSeconds)
        var clipStart = clampedKeyTime - effectiveDur * 0.5
        clipStart = max(0, min(clipStart, max(0, info.durationSeconds - effectiveDur)))
        let clipEnd = min(info.durationSeconds, clipStart + effectiveDur)
        let actualClipDur = max(0.3, clipEnd - clipStart)
        let stillOffsetInClip = min(max(0.0, clampedKeyTime - clipStart), max(0.0, actualClipDur - 0.04))

        let assetIdentifier = UUID().uuidString

        // Step 1: Extract keyframe still image & inject `kCGImagePropertyMakerAppleDictionary["17"] = assetIdentifier`
        let imageGen = AVAssetImageGenerator(asset: asset)
        imageGen.appliesPreferredTrackTransform = true
        imageGen.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
        imageGen.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)
        let keyResult: (image: CGImage, actualTime: CMTime)
        do {
            keyResult = try await imageGen.compatImage(at: CMTime(seconds: clampedKeyTime, preferredTimescale: 600))
        } catch {
            throw OfflineVideoToolError.livePhotoFailed("Không trích xuất được khung hình ảnh chính: \(error.localizedDescription)")
        }

        if Task.isCancelled { throw OfflineVideoToolError.cancelled }

        let photoURL = makeExportURL(
            baseName: inputURL.deletingPathExtension().lastPathComponent,
            suffix: "livephoto_img",
            ext: "jpg"
        )
        try? FileManager.default.removeItem(at: photoURL)

        guard let destination = CGImageDestinationCreateWithURL(
            photoURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw OfflineVideoToolError.livePhotoFailed("Không tạo được tệp ảnh JPEG cho Live Photo.")
        }
        let imageProperties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.93,
            kCGImagePropertyMakerAppleDictionary: [
                "17": assetIdentifier
            ]
        ]
        CGImageDestinationAddImage(destination, keyResult.image, imageProperties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: photoURL)
            throw OfflineVideoToolError.livePhotoFailed("Không ghi được metadata Apple Maker cho ảnh tĩnh.")
        }

        onProgress?(0.25, "Đang tạo video cặp Live Photo (\(String(format: "%.1fs", actualClipDur)))…")

        // Step 2: Trim 1.5-3.0s composition so output video & audio timestamps begin cleanly at CMTime.zero
        let trimComp = AVMutableComposition()
        guard let compVideo = trimComp.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw OfflineVideoToolError.livePhotoFailed("Không khởi tạo được track cắt video Live Photo.")
        }
        let trimRange = CMTimeRange(
            start: CMTime(seconds: clipStart, preferredTimescale: 600),
            duration: CMTime(seconds: actualClipDur, preferredTimescale: 600)
        )
        try compVideo.insertTimeRange(trimRange, of: srcVideoTrack, at: .zero)
        compVideo.preferredTransform = info.preferredTransform

        var compAudio: AVMutableCompositionTrack? = nil
        if let srcAudioTrack,
           let aTrack = trimComp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? aTrack.insertTimeRange(trimRange, of: srcAudioTrack, at: .zero)
            compAudio = aTrack
        }

        // Step 3: Write `.mov` with `com.apple.quicktime.content.identifier` + `com.apple.quicktime.still-image-time` track
        let pairedVideoURL = makeExportURL(
            baseName: inputURL.deletingPathExtension().lastPathComponent,
            suffix: "livephoto_mov",
            ext: "mov"
        )
        try? FileManager.default.removeItem(at: pairedVideoURL)

        let reader = try AVAssetReader(asset: trimComp)
        let useHDR = info.isHDR
        let pixelFormat: OSType = useHDR
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let vReadOut = AVAssetReaderTrackOutput(
            track: compVideo,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat]
        )
        vReadOut.alwaysCopiesSampleData = false
        guard reader.canAdd(vReadOut) else {
            throw OfflineVideoToolError.livePhotoFailed("Không đọc được đoạn video cắt.")
        }
        reader.add(vReadOut)

        let writer = try AVAssetWriter(outputURL: pairedVideoURL, fileType: .mov)
        writer.shouldOptimizeForNetworkUse = true

        // Top-level QuickTime Content Identifier matching MakerApple["17"]
        let contentIDItem = AVMutableMetadataItem()
        contentIDItem.key = "com.apple.quicktime.content.identifier" as NSString
        contentIDItem.keySpace = .quickTimeMetadata
        contentIDItem.value = assetIdentifier as NSString
        contentIDItem.dataType = kCMMetadataBaseDataType_UTF8 as String
        writer.metadata = [contentIDItem]

        // Cap paired Live Photo video dimension safely at 1440p for snappy iOS Photos decoding
        let maxEdge: CGFloat = 1920
        let scaleDown = min(1.0, maxEdge / max(1, max(info.encodedSize.width, info.encodedSize.height)))
        let outW = evenDimension(info.encodedSize.width * scaleDown)
        let outH = evenDimension(info.encodedSize.height * scaleDown)
        let fpsInt = max(24, min(60, Int((info.nominalFrameRate > 1 ? info.nominalFrameRate : 30).rounded())))

        let videoSettings = buildVideoWriterSettings(
            width: outW,
            height: outH,
            codec: useHDR ? .hevc : .h264,
            bitrateBps: min(14_000_000, max(3_500_000, Int(Double(outW * outH) * 0.14))),
            expectedFPS: fpsInt,
            hdrProfile: info.hdrProfile,
            preserveHDR: useHDR
        )
        let vWriteIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vWriteIn.expectsMediaDataInRealTime = false
        vWriteIn.transform = info.preferredTransform
        guard writer.canAdd(vWriteIn) else {
            throw OfflineVideoToolError.livePhotoFailed("Không thêm được luồng video Live Photo.")
        }
        writer.add(vWriteIn)

        // Optional AAC audio track
        var aReadOut: AVAssetReaderTrackOutput? = nil
        var aWriteIn: AVAssetWriterInput? = nil
        if let compAudio {
            let pcmOut = AVAssetReaderTrackOutput(
                track: compAudio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: 44_100,
                    AVNumberOfChannelsKey: 2,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsNonInterleaved: false
                ]
            )
            pcmOut.alwaysCopiesSampleData = false
            let aacIn = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 44_100,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: 128_000
                ]
            )
            aacIn.expectsMediaDataInRealTime = false
            if reader.canAdd(pcmOut) && writer.canAdd(aacIn) {
                reader.add(pcmOut)
                writer.add(aacIn)
                aReadOut = pcmOut
                aWriteIn = aacIn
            }
        }

        // Timed metadata track: `com.apple.quicktime.still-image-time` (boxed SInt8 = 0 at stillOffsetInClip)
        let stillKey = "com.apple.quicktime.still-image-time"
        let keySpaceRaw = AVMetadataKeySpace.quickTimeMetadata.rawValue
        let metadataSpec: NSDictionary = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as NSString: "\(keySpaceRaw)/\(stillKey)",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as NSString: kCMMetadataBaseDataType_SInt8 as String
        ]
        var metadataDesc: CMFormatDescription? = nil
        let specStatus = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [metadataSpec] as CFArray,
            formatDescriptionOut: &metadataDesc
        )
        guard specStatus == noErr, let validMetadataDesc = metadataDesc else {
            throw OfflineVideoToolError.livePhotoFailed("Không khởi tạo được track metadata still-image-time.")
        }

        let metaWriteIn = AVAssetWriterInput(
            mediaType: .metadata,
            outputSettings: nil,
            sourceFormatHint: validMetadataDesc
        )
        metaWriteIn.expectsMediaDataInRealTime = false
        let metaAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaWriteIn)
        guard writer.canAdd(metaWriteIn) else {
            throw OfflineVideoToolError.livePhotoFailed("Không gắn được track metadata still-image-time vào MOV.")
        }
        writer.add(metaWriteIn)

        guard reader.startReading() else {
            throw OfflineVideoToolError.readerFailed(reader.error?.localizedDescription ?? "Không đọc được video Live Photo.")
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw OfflineVideoToolError.writerFailed(writer.error?.localizedDescription ?? "Không ghi được MOV Live Photo.")
        }
        writer.startSession(atSourceTime: .zero)

        // Emit `still-image-time` timed metadata track immediately after starting session
        let stillCM = CMTime(seconds: stillOffsetInClip, preferredTimescale: 600)
        let frameDurCM = CMTime(value: 1, timescale: Int32(max(24, fpsInt)))
        let stillItem = AVMutableMetadataItem()
        stillItem.key = stillKey as NSString
        stillItem.keySpace = .quickTimeMetadata
        stillItem.value = NSNumber(value: Int8(0))
        stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String

        if CMTimeCompare(stillCM, .zero) > 0 {
            let leadingEmpty = AVTimedMetadataGroup(
                items: [],
                timeRange: CMTimeRange(start: .zero, duration: stillCM)
            )
            metaAdaptor.append(leadingEmpty)
        }
        let stillGroup = AVTimedMetadataGroup(
            items: [stillItem],
            timeRange: CMTimeRange(start: stillCM, duration: frameDurCM)
        )
        metaAdaptor.append(stillGroup)
        metaWriteIn.markAsFinished()

        try await pumpInterleavedSamples(
            reader: reader,
            writer: writer,
            videoOutput: vReadOut,
            videoInput: vWriteIn,
            audioOutput: aReadOut,
            audioInput: aWriteIn,
            totalDuration: actualClipDur,
            outputURL: pairedVideoURL,
            progressStart: 0.28,
            progressSpan: 0.60,
            stageText: "Đang mã hóa video cặp Live Photo…",
            onProgress: onProgress
        )

        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: photoURL)
            try? FileManager.default.removeItem(at: pairedVideoURL)
            throw OfflineVideoToolError.livePhotoFailed(writer.error?.localizedDescription ?? "Hoàn tất video Live Photo thất bại.")
        }

        return OfflineLivePhotoPackage(
            photoURL: photoURL,
            pairedVideoURL: pairedVideoURL,
            assetIdentifier: assetIdentifier,
            keyframeSeconds: clampedKeyTime,
            clipDurationSeconds: actualClipDur
        )
    }

    static func saveLivePhotoToPhotos(_ package: OfflineLivePhotoPackage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw OfflineVideoToolError.photoLibraryDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let photoOptions = PHAssetResourceCreationOptions()
            photoOptions.shouldMoveFile = false
            request.addResource(with: .photo, fileURL: package.photoURL, options: photoOptions)

            let videoOptions = PHAssetResourceCreationOptions()
            videoOptions.shouldMoveFile = false
            request.addResource(with: .pairedVideo, fileURL: package.pairedVideoURL, options: videoOptions)
        }
    }

    static func createAndSaveLivePhoto(
        inputURL: URL,
        keyframeSeconds: Double,
        clipDuration: Double = 2.5,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> OfflineLivePhotoPackage {
        let package = try await prepareLivePhoto(
            inputURL: inputURL,
            keyframeSeconds: keyframeSeconds,
            clipDuration: clipDuration,
            onProgress: onProgress
        )
        if Task.isCancelled { throw OfflineVideoToolError.cancelled }
        onProgress?(0.92, "Đang lưu Live Photo vào Thư viện Ảnh…")
        try await saveLivePhotoToPhotos(package)
        onProgress?(1.0, "Đã lưu Live Photo vào Thư viện Ảnh!")
        return package
    }

    static func saveVideoToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw OfflineVideoToolError.photoLibraryDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    // MARK: - Shared Interleaved AVAssetReader -> AVAssetWriter Pump

    private static func pumpInterleavedSamples(
        reader: AVAssetReader,
        writer: AVAssetWriter,
        videoOutput: AVAssetReaderTrackOutput,
        videoInput: AVAssetWriterInput,
        audioOutput: AVAssetReaderTrackOutput?,
        audioInput: AVAssetWriterInput?,
        totalDuration: Double,
        outputURL: URL,
        progressStart: Double,
        progressSpan: Double,
        stageText: String,
        onProgress: (@Sendable (Double, String) -> Void)?
    ) async throws {
        let cancelToken = OfflineCancelToken()

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let gate = OfflineOneShotGate()
                let group = DispatchGroup()
                let errBox = OfflinePumpBox<Error?>(nil)
                let errLock = NSLock()

                func recordError(_ err: Error) {
                    errLock.lock()
                    if errBox.value == nil { errBox.value = err }
                    errLock.unlock()
                }

                let readerBox = OfflinePumpBox(reader)
                let writerBox = OfflinePumpBox(writer)
                let vOutBox = OfflinePumpBox(videoOutput)
                let vInBox = OfflinePumpBox(videoInput)
                let vFinished = OfflinePumpBox(false)
                let lastProg = OfflinePumpBox(progressStart)
                let videoQueue = DispatchQueue(label: "meine.vtools.pump.video", qos: .userInitiated)

                group.enter()
                vInBox.value.requestMediaDataWhenReady(on: videoQueue) {
                    guard !vFinished.value else { return }
                    while vInBox.value.isReadyForMoreMediaData {
                        if cancelToken.isCancelled {
                            vFinished.value = true
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                        if let sample = vOutBox.value.copyNextSampleBuffer() {
                            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                            if !vInBox.value.append(sample) {
                                let msg = writerBox.value.error?.localizedDescription ?? "Không ghi được mẫu video."
                                recordError(OfflineVideoToolError.writerFailed(msg))
                                vFinished.value = true
                                vInBox.value.markAsFinished()
                                group.leave()
                                return
                            }
                            if totalDuration > 0 && pts.isFinite {
                                let p = progressStart + progressSpan * min(1.0, max(0.0, pts / totalDuration))
                                if p - lastProg.value >= 0.02 {
                                    lastProg.value = p
                                    onProgress?(p, stageText)
                                }
                            }
                        } else {
                            vFinished.value = true
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                    }
                }

                if let audioOutput, let audioInput {
                    let aOutBox = OfflinePumpBox(audioOutput)
                    let aInBox = OfflinePumpBox(audioInput)
                    let aFinished = OfflinePumpBox(false)
                    let audioQueue = DispatchQueue(label: "meine.vtools.pump.audio", qos: .userInitiated)

                    group.enter()
                    aInBox.value.requestMediaDataWhenReady(on: audioQueue) {
                        guard !aFinished.value else { return }
                        while aInBox.value.isReadyForMoreMediaData {
                            if cancelToken.isCancelled {
                                aFinished.value = true
                                aInBox.value.markAsFinished()
                                group.leave()
                                return
                            }
                            if let sample = aOutBox.value.copyNextSampleBuffer() {
                                if !aInBox.value.append(sample) {
                                    aFinished.value = true
                                    aInBox.value.markAsFinished()
                                    group.leave()
                                    return
                                }
                            } else {
                                aFinished.value = true
                                aInBox.value.markAsFinished()
                                group.leave()
                                return
                            }
                        }
                    }
                }

                group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    guard gate.tryEnter() else { return }
                    if cancelToken.isCancelled {
                        readerBox.value.cancelReading()
                        writerBox.value.cancelWriting()
                        try? FileManager.default.removeItem(at: outputURL)
                        continuation.resume(throwing: OfflineVideoToolError.cancelled)
                        return
                    }
                    errLock.lock()
                    let err = errBox.value
                    errLock.unlock()
                    if let err {
                        readerBox.value.cancelReading()
                        writerBox.value.cancelWriting()
                        try? FileManager.default.removeItem(at: outputURL)
                        continuation.resume(throwing: err)
                        return
                    }
                    continuation.resume()
                }
            }
        } onCancel: {
            cancelToken.cancel()
        }
    }
}

// Video picking uses iOS 15+ CompatPhotosPickerItem.loadMovieFileURL() directly.

// MARK: - SwiftUI Offline Video Tools Studio

struct OfflineVideoToolsView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    let initialVideoURL: URL?
    let initialTool: OfflineVideoToolKind
    let showsDismissButton: Bool

    @State private var selectedTool: OfflineVideoToolKind

    // Single-video input state
    @State private var sourceURL: URL? = nil
    @State private var videoInfo: OfflineVideoInfo? = nil
    @State private var isProbingSource = false
    @State private var singlePhotoPickerItem: CompatPhotosPickerItem? = nil

    // Merge multi-video state
    @State private var mergeURLs: [URL] = []
    @State private var mergeInfos: [URL: OfflineVideoInfo] = [:]
    @State private var mergePhotoPickerItems: [CompatPhotosPickerItem] = []
    @State private var mergeContainer: OfflineMergeContainer = .mp4

    // Convert FPS options
    @State private var targetFPS: OfflineTargetFPS = .fps60
    @State private var preserveHDR: Bool = true

    // Reverse options
    @State private var reverseAudio: Bool = true

    // Compress options
    @State private var compressResolution: OfflineCompressResolution = .p1080
    @State private var compressCodec: OfflineVideoCodec = .hevc
    @State private var compressQuality: Double = 0.65
    @State private var lastCompressionResult: OfflineCompressionResult? = nil

    // Live Photo options
    @State private var livePhotoKeyframeSec: Double = 0
    @State private var livePhotoClipDuration: Double = 2.5
    @State private var livePhotoPreviewImage: UIImage? = nil
    @State private var livePhotoPreviewTask: Task<Void, Never>? = nil
    @State private var lastLivePhotoPackage: OfflineLivePhotoPackage? = nil

    // Embedded Subtitle Extractor state
    @State private var embeddedTracks: [EmbeddedSubtitleTrackInfo] = []
    @State private var selectedTrackID: String? = nil
    @State private var isScanningTracks = false

    // Active processing & output state
    @State private var isProcessing = false
    @State private var progressValue: Double = 0
    @State private var progressStage: String = ""
    @State private var processingTask: Task<Void, Never>? = nil
    @State private var exportedURL: URL? = nil
    @State private var exportedIsVideo: Bool = true
    @State private var statusBanner: String? = nil
    @State private var errorMessage: String? = nil
    @State private var isSavingToPhotos = false

    private enum ActiveSheet: Identifiable {
        case pickSingleFile
        case pickSingleMeine
        case pickMergeFiles
        case pickMergeMeine
        case share(URL)

        var id: String {
            switch self {
            case .pickSingleFile: return "pick-single"
            case .pickSingleMeine: return "pick-single-meine"
            case .pickMergeFiles: return "pick-merge"
            case .pickMergeMeine: return "pick-merge-meine"
            case .share(let u): return "share-\(u.path)"
            }
        }
    }

    @State private var activeSheet: ActiveSheet? = nil

    init(
        videoURL: URL? = nil,
        initialTool: OfflineVideoToolKind = .convertFPS,
        showsDismissButton: Bool = false
    ) {
        self.initialVideoURL = videoURL
        self.initialTool = initialTool
        self.showsDismissButton = showsDismissButton
        self._selectedTool = State(initialValue: initialTool)
    }

    private var videoDocumentTypes: [UTType] {
        [.movie, .video, .mpeg4Movie, .quickTimeMovie, .data, .item]
    }

    var body: some View {
        mainScrollContent
            .compatScrollContentBackground(.hidden)
            .background(Color.clear)
            .meineTransparentNavigation()
            .navigationTitle("Studio Video")
            .navigationBarTitleDisplayMode(.inline)
            .hidesMeineTabBar()
            .toolbar {
                dismissToolbarContent
            }
            .sheet(item: $activeSheet) { sheet in
                sheetDestinationView(for: sheet)
            }
            .compatOnChange(of: singlePhotoPickerItem) { _, newItem in
                handleSinglePhotoSelection(newItem)
            }
            .compatOnChange(of: mergePhotoPickerItems) { _, newItems in
                handleMergePhotoSelections(newItems)
            }
            .compatOnChange(of: selectedTool) { _, newTool in
                handleToolSelectionChange(newTool)
            }
            .task {
                if let initial = initialVideoURL, sourceURL == nil {
                    await loadSingleSource(url: initial)
                    await appendMergeURLs([initial])
                }
            }
            .onDisappear {
                processingTask?.cancel()
                livePhotoPreviewTask?.cancel()
            }
    }

    @ToolbarContentBuilder
    private var dismissToolbarContent: some ToolbarContent {
        if showsDismissButton {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") {
                    processingTask?.cancel()
                    dismiss()
                }
            }
        }
    }

    private var mainScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                toolSelectorStrip

                if let banner = statusBanner {
                    statusBannerCard(banner, isError: false)
                }
                if let err = errorMessage {
                    statusBannerCard(err, isError: true)
                }

                if selectedTool == .merge {
                    mergeSourceSection
                } else {
                    singleVideoSourceCard
                }

                toolConfigurationSection

                if isProcessing {
                    activeProgressCard
                }

                if let outURL = exportedURL, !isProcessing {
                    outputResultCard(outURL)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
    }

    @ViewBuilder
    private func sheetDestinationView(for sheet: ActiveSheet) -> some View {
        switch sheet {
        case .pickSingleFile:
            DocumentPicker(contentTypes: videoDocumentTypes, asCopy: true) { pickedURL in
                Task { await loadSingleSource(url: pickedURL) }
            }
        case .pickSingleMeine:
            MeineMediaFilePickerSheet(kind: .video, allowsMultiple: false, initiallySelected: []) { urls in
                if let u = urls.first { Task { await loadSingleSource(url: u) } }
            }
        case .pickMergeFiles:
            MultiDocumentPicker(contentTypes: videoDocumentTypes, asCopy: true) { urls in
                Task { await appendMergeURLs(urls) }
            }
        case .pickMergeMeine:
            MeineMediaFilePickerSheet(kind: .video, allowsMultiple: true, initiallySelected: Set(mergeURLs)) { urls in
                Task { await appendMergeURLs(urls) }
            }
        case .share(let shareURL):
            ShareSheet(items: [shareURL])
        }
    }

    private func handleSinglePhotoSelection(_ newItem: CompatPhotosPickerItem?) {
        guard let newItem else { return }
        Task {
            if let pickedURL = try? await newItem.loadMovieFileURL() {
                await loadSingleSource(url: pickedURL)
            } else {
                errorMessage = "Không thể nạp video từ Thư viện Ảnh."
            }
            singlePhotoPickerItem = nil
        }
    }

    private func handleMergePhotoSelections(_ newItems: [CompatPhotosPickerItem]) {
        guard !newItems.isEmpty else { return }
        let snapshot = newItems
        mergePhotoPickerItems = []
        Task {
            var urls: [URL] = []
            for item in snapshot {
                if let pickedURL = try? await item.loadMovieFileURL() {
                    urls.append(pickedURL)
                }
            }
            if !urls.isEmpty {
                await appendMergeURLs(urls)
            }
        }
    }

    private func handleToolSelectionChange(_ newTool: OfflineVideoToolKind) {
        errorMessage = nil
        if newTool == .extractSubtitle, let url = sourceURL, embeddedTracks.isEmpty {
            Task { await scanEmbeddedSubtitles(url: url) }
        }
        if newTool == .livePhoto, let url = sourceURL, livePhotoPreviewImage == nil {
            scheduleLivePhotoPreview(url: url, seconds: livePhotoKeyframeSec)
        }
    }

    // MARK: - Tool Selector Strip

    private var toolSelectorStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(OfflineVideoToolKind.allCases) { tool in
                        let isSelected = (selectedTool == tool)
                        Button {
                            HapticTap.selection()
                            withAnimation(.compatSnappy(duration: 0.22)) {
                                selectedTool = tool
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tool.symbol)
                                    .font(.caption.weight(.semibold))
                                Text(tool.title)
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .foregroundStyle(isSelected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .background(
                                isSelected ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(
                                        isSelected ? Color.clear : app.theme.chipBorderColor,
                                        lineWidth: 0.75
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isProcessing)
                    }
                }
            }

            HStack(spacing: 10) {
                MeineIconBadge(
                    systemName: selectedTool.symbol,
                    tint: app.theme.filledAccentColor,
                    size: 36,
                    cornerRadius: app.theme.controlCornerRadius
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedTool.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                    Text(selectedTool.subtitle)
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                Spacer(minLength: 4)
            }
            .padding(12)
            .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
        }
    }

    // MARK: - Single Video Source Card

    private var singleVideoSourceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Video nguồn")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                if sourceURL != nil {
                    Text("100% Offline")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(app.theme.successColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(app.theme.successColor.opacity(0.14), in: Capsule())
                }
            }

            if isProbingSource {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Đang đọc thông số video…")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                .padding(.vertical, 8)
            } else if let info = videoInfo {
                VStack(alignment: .leading, spacing: 8) {
                    Text(info.fileName)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(2)

                    CompatFlowChipWrap {
                        metadataPill(TimeCodes.format(info.durationSeconds), symbol: "clock")
                        metadataPill(info.resolutionLabel, symbol: "aspectratio")
                        metadataPill(info.fpsLabel, symbol: "speedometer")
                        metadataPill(info.fileSizeLabel, symbol: "internaldrive")
                        if !info.codecFourCC.isEmpty {
                            metadataPill(info.codecFourCC.uppercased(), symbol: "cpu")
                        }
                        if let hdrBadge = info.hdrProfile.badgeTitle {
                            metadataPill(hdrBadge, symbol: "sparkles", highlight: true)
                        }
                    }
                }
            } else if let url = sourceURL {
                VStack(alignment: .leading, spacing: 4) {
                    Text(url.lastPathComponent)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(2)
                    Text("Định dạng mở rộng (MKV/WebM) — sẵn sàng trích phụ đề SRT")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
            } else {
                Text("Chưa chọn video")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
            }

            let pickerInk = app.theme.inkColor
            let pickerFill = app.theme.chipUnselectedFill
            let pickerRadius = app.theme.controlCornerRadius
            let pickerBorder = app.theme.chipBorderColor
            HStack(spacing: 8) {
                Button {
                    HapticTap.light()
                    activeSheet = .pickSingleMeine
                } label: {
                    Label("Kho Meine", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(app.theme.filledAccentColor)
                        .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: pickerRadius, style: .continuous))
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                .disabled(isProcessing)

                CompatPhotosPicker(selection: $singlePhotoPickerItem, matching: .videos) {
                    Label("Ảnh", systemImage: "photo.on.rectangle")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(pickerInk)
                        .background(pickerFill, in: RoundedRectangle(cornerRadius: pickerRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: pickerRadius, style: .continuous)
                                .strokeBorder(pickerBorder, lineWidth: 0.75)
                        )
                }
                .disabled(isProcessing)

                Button {
                    HapticTap.light()
                    activeSheet = .pickSingleFile
                } label: {
                    Label("Tệp", systemImage: "folder")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                .disabled(isProcessing)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    // MARK: - Merge Video List Section

    private var mergeSourceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Danh sách ghép (\(mergeURLs.count) video)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                if !mergeURLs.isEmpty {
                    Button("Xóa hết", role: .destructive) {
                        mergeURLs.removeAll()
                        mergeInfos.removeAll()
                    }
                    .font(.caption.weight(.semibold))
                    .disabled(isProcessing)
                }
            }

            if mergeURLs.isEmpty {
                Text("Chọn từ 2 video trở lên để ghép.")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(mergeURLs.enumerated()), id: \.offset) { idx, url in
                        let info = mergeInfos[url]
                        HStack(spacing: 10) {
                            Text("\(idx + 1)")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(width: 24, height: 24)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(url.lastPathComponent)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(app.theme.inkColor)
                                    .lineLimit(1)
                                if let info {
                                    Text("\(TimeCodes.format(info.durationSeconds)) · \(info.resolutionLabel) · \(info.fpsLabel)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                }
                            }

                            Spacer(minLength: 4)

                            HStack(spacing: 4) {
                                Button {
                                    moveMergeItem(at: idx, delta: -1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 30, height: 30)
                                }
                                .disabled(idx == 0 || isProcessing)

                                Button {
                                    moveMergeItem(at: idx, delta: 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 30, height: 30)
                                }
                                .disabled(idx == mergeURLs.count - 1 || isProcessing)

                                Button(role: .destructive) {
                                    let removed = mergeURLs.remove(at: idx)
                                    mergeInfos.removeValue(forKey: removed)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .frame(width: 30, height: 30)
                                }
                                .disabled(isProcessing)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    }
                }
            }

            let mergePickerInk = app.theme.inkColor
            let mergePickerFill = app.theme.chipUnselectedFill
            let mergePickerRadius = app.theme.controlCornerRadius
            let mergePickerBorder = app.theme.chipBorderColor
            HStack(spacing: 8) {
                Button {
                    HapticTap.light()
                    activeSheet = .pickMergeMeine
                } label: {
                    Label("Kho Meine", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(app.theme.filledAccentColor)
                        .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: mergePickerRadius, style: .continuous))
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                .disabled(isProcessing)

                CompatPhotosPicker(selection: $mergePhotoPickerItems, maxSelectionCount: 12, matching: .videos) {
                    Label("Ảnh", systemImage: "plus.rectangle.on.rectangle")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(mergePickerInk)
                        .background(mergePickerFill, in: RoundedRectangle(cornerRadius: mergePickerRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: mergePickerRadius, style: .continuous)
                                .strokeBorder(mergePickerBorder, lineWidth: 0.75)
                        )
                }
                .disabled(isProcessing)

                Button {
                    HapticTap.light()
                    activeSheet = .pickMergeFiles
                } label: {
                    Label("Tệp", systemImage: "folder.badge.plus")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                .disabled(isProcessing)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    // MARK: - Tool-Specific Controls

    @ViewBuilder
    private var toolConfigurationSection: some View {
        switch selectedTool {
        case .convertFPS:
            convertFPSControls
        case .merge:
            mergeControls
        case .reverse:
            reverseControls
        case .compress:
            compressControls
        case .livePhoto:
            livePhotoControls
        case .extractSubtitle:
            extractSubtitleControls
        }
    }

    private var convertFPSControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tốc độ khung hình đích")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(app.theme.inkColor)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                ForEach(OfflineTargetFPS.allCases) { fpsOption in
                    let active = (targetFPS == fpsOption)
                    Button {
                        HapticTap.selection()
                        targetFPS = fpsOption
                    } label: {
                        Text(fpsOption.title)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .background(
                                active ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isProcessing)
                }
            }

            Toggle(isOn: $preserveHDR) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bảo toàn 10-bit HDR (HEVC Main10)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Text(
                        videoInfo?.isHDR == true
                            ? "Đã phát hiện nguồn \(videoInfo?.hdrProfile.badgeTitle ?? "HDR") — sẽ giữ nguyên dải màu Rec.2020 10-bit."
                            : "Tự động kích hoạt khi video nguồn là HLG / PQ HDR10. Âm thanh được giữ nguyên (pass-through)."
                    )
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
                }
            }
            .tint(app.theme.filledAccentColor)
            .disabled(isProcessing)

            Button {
                startConvertFPS()
            } label: {
                Label("Chuyển đổi sang \(targetFPS.title)", systemImage: "speedometer")
            }
            .buttonStyle(MeineButtonStyle(.primary))
            .disabled(isProcessing || videoInfo == nil)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var mergeControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Định dạng đầu ra")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(app.theme.inkColor)

            Picker("Định dạng", selection: $mergeContainer) {
                ForEach(OfflineMergeContainer.allCases) { fmt in
                    Text(fmt.title).tag(fmt)
                }
            }
            .pickerStyle(.segmented)
            .disabled(isProcessing)

            Button {
                startMergeVideos()
            } label: {
                Label("Ghép \(mergeURLs.count) video thành \(mergeContainer.title)", systemImage: "film.stack")
            }
            .buttonStyle(MeineButtonStyle(.primary))
            .disabled(isProcessing || mergeURLs.count < 2)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var reverseControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Đảo ngược cả âm thanh", isOn: $reverseAudio)
                .font(.footnote.weight(.semibold))
                .tint(app.theme.filledAccentColor)
                .disabled(isProcessing)

            Button {
                startReverseVideo()
            } label: {
                Label("Bắt đầu đảo ngược video", systemImage: "arrow.uturn.backward.circle.fill")
            }
            .buttonStyle(MeineButtonStyle(.primary))
            .disabled(isProcessing || videoInfo == nil)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var compressControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Độ phân giải đích")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(app.theme.inkColor)

            Picker("Độ phân giải", selection: $compressResolution) {
                ForEach(OfflineCompressResolution.allCases) { res in
                    Text(res.title).tag(res)
                }
            }
            .pickerStyle(.segmented)
            .disabled(isProcessing)

            Text("Bộ mã hóa (Codec)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(app.theme.inkColor)

            HStack(spacing: 8) {
                ForEach(OfflineVideoCodec.allCases) { item in
                    let selected = (compressCodec == item)
                    Button {
                        HapticTap.selection()
                        compressCodec = item
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.footnote.weight(.bold))
                            Text(item.detail)
                                .font(.caption2)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        .background(
                            selected ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                            in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isProcessing)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Chất lượng / Bitrate")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Spacer()
                    Text("\(Int((compressQuality * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                Slider(value: $compressQuality, in: 0.15...1.0, step: 0.05)
                    .tint(app.theme.filledAccentColor)
                    .disabled(isProcessing)
            }

            if let info = videoInfo {
                let est = OfflineVideoToolsEngine.estimateCompression(
                    for: info,
                    resolution: compressResolution,
                    codec: compressCodec,
                    quality: compressQuality
                )
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ước tính đầu ra")
                            .font(.caption2)
                            .foregroundStyle(app.theme.secondaryInkColor)
                        Text(
                            "\(ByteCountFormatter.string(fromByteCount: est.estimatedSizeBytes, countStyle: .file)) · "
                                + String(format: "%.1f Mbps", Double(est.targetVideoBitrateBps) / 1_000_000.0)
                        )
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    }
                    Spacer()
                    if est.estimatedReductionPercent > 0 {
                        Text("Giảm ~\(Int(est.estimatedReductionPercent.rounded()))%")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(app.theme.successColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(app.theme.successColor.opacity(0.14), in: Capsule())
                    }
                }
                .padding(10)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
            }

            Button {
                startCompressVideo()
            } label: {
                Label("Nén video ngay", systemImage: "arrow.down.right.and.arrow.up.left")
            }
            .buttonStyle(MeineButtonStyle(.primary))
            .disabled(isProcessing || videoInfo == nil)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var livePhotoControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let preview = livePhotoPreviewImage {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))

                    HStack(spacing: 4) {
                        Image(systemName: "livephoto")
                            .font(.caption2.weight(.bold))
                        Text("LIVE")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.62), in: Capsule())
                    .padding(10)
                }
            }

            let maxDur = max(0.5, videoInfo?.durationSeconds ?? 1.0)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Khung hình chính (Ảnh bìa)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Spacer()
                    Text(String(format: "%.2fs / %@", livePhotoKeyframeSec, TimeCodes.format(maxDur)))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                Slider(
                    value: Binding(
                        get: { min(livePhotoKeyframeSec, maxDur) },
                        set: { newVal in
                            livePhotoKeyframeSec = newVal
                            if let url = sourceURL {
                                scheduleLivePhotoPreview(url: url, seconds: newVal)
                            }
                        }
                    ),
                    in: 0...maxDur
                )
                .tint(app.theme.filledAccentColor)
                .disabled(isProcessing || videoInfo == nil)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Độ dài đoạn chuyển động")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Spacer()
                    Text(String(format: "%.1f giây", livePhotoClipDuration))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                Slider(value: $livePhotoClipDuration, in: 1.5...3.0, step: 0.1)
                    .tint(app.theme.filledAccentColor)
                    .disabled(isProcessing)
            }

            Button {
                startCreateLivePhoto()
            } label: {
                Label("Tạo & Lưu Live Photo vào Ảnh", systemImage: "livephoto")
            }
            .buttonStyle(MeineButtonStyle(.primary))
            .disabled(isProcessing || videoInfo == nil)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var extractSubtitleControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Track phụ đề nhúng")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                if let url = sourceURL {
                    Button {
                        Task { await scanEmbeddedSubtitles(url: url) }
                    } label: {
                        Label("Quét lại", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                    }
                    .disabled(isScanningTracks || isProcessing)
                }
            }

            if isScanningTracks {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Đang quét phụ đề trong tệp MKV / MP4 / MOV…")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                .padding(.vertical, 6)
            } else if sourceURL == nil {
                Text("Chọn video MKV, MP4 hoặc MOV để trích phụ đề .srt.")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
            } else if embeddedTracks.isEmpty {
                Text("Không phát hiện track phụ đề nhúng nào trong video này.")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
            } else {
                VStack(spacing: 8) {
                    ForEach(embeddedTracks) { track in
                        let isSelected = (selectedTrackID == track.id)
                        Button {
                            HapticTap.selection()
                            selectedTrackID = track.id
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? app.theme.filledAccentColor : app.theme.secondaryInkColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.displayLabel)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(2)
                                    Text(
                                        track.isTextSubtitle
                                            ? "\(track.container) · Track #\(track.trackNumber) · Có thể xuất SRT"
                                            : "\(track.container) · Track #\(track.trackNumber) · Phụ đề ảnh (không xuất văn bản)"
                                    )
                                    .font(.caption2)
                                    .foregroundStyle(track.isTextSubtitle ? app.theme.secondaryInkColor : app.theme.warningColor)
                                }
                                Spacer(minLength: 4)
                            }
                            .padding(10)
                            .background(
                                isSelected ? app.theme.filledAccentColor.opacity(0.12) : app.theme.chipUnselectedFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isProcessing)
                    }
                }

                Button {
                    startExtractSubtitle()
                } label: {
                    Label("Trích xuất ra tệp .SRT", systemImage: "doc.text")
                }
                .buttonStyle(MeineButtonStyle(.primary))
                .disabled(
                    isProcessing
                        || selectedTrackID == nil
                        || !(embeddedTracks.first(where: { $0.id == selectedTrackID })?.isTextSubtitle ?? false)
                )
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    // MARK: - Active Progress & Result Cards

    private var activeProgressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(progressStage.isEmpty ? "Đang xử lý…" : progressStage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                Text("\(Int((progressValue * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }

            ProgressView(value: progressValue, total: 1.0)
                .tint(app.theme.filledAccentColor)

            Button(role: .destructive) {
                HapticTap.warning()
                processingTask?.cancel()
            } label: {
                Label("Hủy tác vụ", systemImage: "xmark.circle.fill")
            }
            .buttonStyle(MeineButtonStyle(.destructive, compact: true))
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.filledAccentColor.opacity(0.35))
    }

    private func outputResultCard(_ outURL: URL) -> some View {
        let outSize = (try? outURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                MeineIconBadge(
                    systemName: "checkmark.seal.fill",
                    tint: app.theme.successColor,
                    size: 36,
                    cornerRadius: app.theme.controlCornerRadius
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tệp đầu ra sẵn sàng")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                    Text(outURL.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Text(ByteCountFormatter.string(fromByteCount: outSize, countStyle: .file))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }

            if let comp = lastCompressionResult, comp.outputURL == outURL {
                let beforeStr = ByteCountFormatter.string(fromByteCount: comp.originalSizeBytes, countStyle: .file)
                let afterStr = ByteCountFormatter.string(fromByteCount: comp.compressedSizeBytes, countStyle: .file)
                HStack {
                    Text("\(beforeStr) → \(afterStr)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Spacer()
                    Text(
                        comp.reductionPercent >= 0
                            ? "Giảm \(String(format: "%.1f%%", comp.reductionPercent))"
                            : "Tăng \(String(format: "%.1f%%", abs(comp.reductionPercent)))"
                    )
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(comp.reductionPercent >= 0 ? app.theme.successColor : app.theme.warningColor)
                }
                .padding(10)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
            }

            HStack(spacing: 10) {
                if exportedIsVideo {
                    Button {
                        saveOutputToPhotos(outURL)
                    } label: {
                        Label(
                            isSavingToPhotos ? "Đang lưu…" : "Lưu vào Ảnh",
                            systemImage: "square.and.arrow.down"
                        )
                    }
                    .buttonStyle(MeineButtonStyle(.primary, compact: true))
                    .disabled(isSavingToPhotos)
                } else if let lp = lastLivePhotoPackage, lp.pairedVideoURL == outURL {
                    Button {
                        resaveLivePhotoToPhotos(lp)
                    } label: {
                        Label(
                            isSavingToPhotos ? "Đang lưu…" : "Lưu lại Live Photo",
                            systemImage: "livephoto"
                        )
                    }
                    .buttonStyle(MeineButtonStyle(.primary, compact: true))
                    .disabled(isSavingToPhotos)
                }

                Button {
                    HapticTap.light()
                    activeSheet = .share(outURL)
                } label: {
                    Label("Chia sẻ / Tệp", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.successColor.opacity(0.35))
    }

    private func statusBannerCard(_ message: String, isError: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? app.theme.warningColor : app.theme.successColor)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(app.theme.inkColor)
            Spacer(minLength: 4)
            Button {
                if isError { errorMessage = nil } else { statusBanner = nil }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .meineSurface(
            .scrollCard,
            cornerRadius: app.theme.controlCornerRadius,
            border: (isError ? app.theme.warningColor : app.theme.successColor).opacity(0.4)
        )
    }

    private func metadataPill(_ text: String, symbol: String, highlight: Bool = false) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.caption2)
            Text(text)
                .font(.caption2.monospacedDigit().weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(highlight ? app.theme.filledAccentInkColor : app.theme.inkColor)
        .background(
            highlight ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
            in: Capsule()
        )
    }

    // MARK: - Actions & Task Execution

    @MainActor
    private func loadSingleSource(url: URL) async {
        sourceURL = url
        errorMessage = nil
        statusBanner = nil
        lastCompressionResult = nil
        lastLivePhotoPackage = nil
        embeddedTracks = []
        selectedTrackID = nil
        isProbingSource = true
        defer { isProbingSource = false }

        do {
            let info = try await OfflineVideoToolsEngine.probeVideo(at: url)
            videoInfo = info
            livePhotoKeyframeSec = min(info.durationSeconds * 0.5, max(0, info.durationSeconds - 0.1))
            if selectedTool == .livePhoto {
                scheduleLivePhotoPreview(url: url, seconds: livePhotoKeyframeSec)
            }
        } catch {
            videoInfo = nil
            // MKV/WebM isn't natively readable by AVURLAsset, but EmbeddedSubtitleExtractor handles it directly
            let ext = url.pathExtension.lowercased()
            if ext == "mkv" || ext == "webm" {
                selectedTool = .extractSubtitle
            } else {
                errorMessage = error.localizedDescription
            }
        }

        if selectedTool == .extractSubtitle {
            await scanEmbeddedSubtitles(url: url)
        }
    }

    @MainActor
    private func appendMergeURLs(_ urls: [URL]) async {
        for url in urls where !mergeURLs.contains(url) {
            mergeURLs.append(url)
            if let info = try? await OfflineVideoToolsEngine.probeVideo(at: url) {
                mergeInfos[url] = info
            }
        }
    }

    private func moveMergeItem(at index: Int, delta: Int) {
        let dest = index + delta
        guard mergeURLs.indices.contains(index), mergeURLs.indices.contains(dest) else { return }
        HapticTap.selection()
        mergeURLs.swapAt(index, dest)
    }

    private func scheduleLivePhotoPreview(url: URL, seconds: Double) {
        livePhotoPreviewTask?.cancel()
        livePhotoPreviewTask = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let img = await OfflineVideoToolsEngine.generatePreviewFrame(at: url, seconds: seconds)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                livePhotoPreviewImage = img
            }
        }
    }

    @MainActor
    private func scanEmbeddedSubtitles(url: URL) async {
        isScanningTracks = true
        defer { isScanningTracks = false }
        let tracks = await EmbeddedSubtitleExtractor.listTracks(in: url)
        embeddedTracks = tracks
        selectedTrackID = tracks.first(where: \.isTextSubtitle)?.id ?? tracks.first?.id
    }

    private struct JobOutcome: Sendable {
        var outputURL: URL
        var message: String
        var compressionResult: OfflineCompressionResult? = nil
        var livePhotoPackage: OfflineLivePhotoPackage? = nil
    }

    private func runJob(
        isVideoOutput: Bool,
        work: @escaping @Sendable (@escaping @Sendable (Double, String) -> Void) async throws -> JobOutcome
    ) {
        processingTask?.cancel()
        errorMessage = nil
        statusBanner = nil
        exportedURL = nil
        isProcessing = true
        progressValue = 0
        progressStage = "Đang khởi tạo…"

        processingTask = Task {
            do {
                let outcome = try await work { prog, stage in
                    Task { @MainActor in
                        self.progressValue = min(1.0, max(0.0, prog))
                        self.progressStage = stage
                    }
                }
                await MainActor.run {
                    self.isProcessing = false
                    self.progressValue = 1.0
                    self.lastCompressionResult = outcome.compressionResult
                    self.lastLivePhotoPackage = outcome.livePhotoPackage
                    self.exportedURL = outcome.outputURL
                    self.exportedIsVideo = isVideoOutput
                    self.statusBanner = outcome.message
                    HapticTap.success()
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isProcessing = false
                    self.statusBanner = "Đã hủy tác vụ."
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    if let toolErr = error as? OfflineVideoToolError, case .cancelled = toolErr {
                        self.statusBanner = toolErr.localizedDescription
                    } else if let subErr = error as? EmbeddedSubtitleExtractorError, case .cancelled = subErr {
                        self.statusBanner = subErr.localizedDescription
                    } else {
                        self.errorMessage = error.localizedDescription
                        HapticTap.warning()
                    }
                }
            }
        }
    }

    private func startConvertFPS() {
        guard let url = sourceURL else { return }
        let fps = targetFPS
        let hdr = preserveHDR
        runJob(isVideoOutput: true) { report in
            let out = try await OfflineVideoToolsEngine.convertFPS(
                inputURL: url,
                targetFPS: fps,
                preserveHDR: hdr,
                onProgress: report
            )
            return JobOutcome(outputURL: out, message: "Đã xuất video \(fps.title) thành công!")
        }
    }

    private func startMergeVideos() {
        let urls = mergeURLs
        let fmt = mergeContainer
        runJob(isVideoOutput: true) { report in
            let out = try await OfflineVideoToolsEngine.mergeVideos(
                inputURLs: urls,
                container: fmt,
                onProgress: report
            )
            return JobOutcome(outputURL: out, message: "Đã ghép \(urls.count) video thành công!")
        }
    }

    private func startReverseVideo() {
        guard let url = sourceURL else { return }
        let revAudio = reverseAudio
        runJob(isVideoOutput: true) { report in
            let out = try await OfflineVideoToolsEngine.reverseVideo(
                inputURL: url,
                reverseAudio: revAudio,
                onProgress: report
            )
            return JobOutcome(outputURL: out, message: "Đã đảo ngược video thành công!")
        }
    }

    private func startCompressVideo() {
        guard let url = sourceURL else { return }
        let res = compressResolution
        let codec = compressCodec
        let quality = compressQuality
        runJob(isVideoOutput: true) { report in
            let result = try await OfflineVideoToolsEngine.compressVideo(
                inputURL: url,
                resolution: res,
                codec: codec,
                quality: quality,
                onProgress: report
            )
            let pct = result.reductionPercent
            let msg = pct >= 0
                ? "Nén hoàn tất — giảm \(String(format: "%.1f%%", pct)) dung lượng!"
                : "Đã nén video thành công!"
            return JobOutcome(
                outputURL: result.outputURL,
                message: msg,
                compressionResult: result
            )
        }
    }

    private func startCreateLivePhoto() {
        guard let url = sourceURL else { return }
        let keySec = livePhotoKeyframeSec
        let clipDur = livePhotoClipDuration
        runJob(isVideoOutput: false) { report in
            let pkg = try await OfflineVideoToolsEngine.createAndSaveLivePhoto(
                inputURL: url,
                keyframeSeconds: keySec,
                clipDuration: clipDur,
                onProgress: report
            )
            return JobOutcome(
                outputURL: pkg.pairedVideoURL,
                message: "Đã tạo & lưu Live Photo vào Thư viện Ảnh!",
                livePhotoPackage: pkg
            )
        }
    }

    private func startExtractSubtitle() {
        guard let url = sourceURL,
              let track = embeddedTracks.first(where: { $0.id == selectedTrackID }) else { return }
        runJob(isVideoOutput: false) { report in
            let srtURL = try await EmbeddedSubtitleExtractor.exportSRT(
                from: url,
                track: track,
                onProgress: { p in
                    report(p, "Đang trích xuất phụ đề \(track.displayLabel)…")
                }
            )
            return JobOutcome(
                outputURL: srtURL,
                message: "Đã xuất tệp phụ đề \(srtURL.lastPathComponent)!"
            )
        }
    }

    private func saveOutputToPhotos(_ url: URL) {
        isSavingToPhotos = true
        Task {
            defer { Task { @MainActor in isSavingToPhotos = false } }
            do {
                try await OfflineVideoToolsEngine.saveVideoToPhotos(url)
                await MainActor.run {
                    statusBanner = "Đã lưu video vào Thư viện Ảnh!"
                    HapticTap.success()
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    HapticTap.warning()
                }
            }
        }
    }

    private func resaveLivePhotoToPhotos(_ pkg: OfflineLivePhotoPackage) {
        isSavingToPhotos = true
        Task {
            defer { Task { @MainActor in isSavingToPhotos = false } }
            do {
                try await OfflineVideoToolsEngine.saveLivePhotoToPhotos(pkg)
                await MainActor.run {
                    statusBanner = "Đã lưu Live Photo vào Thư viện Ảnh!"
                    HapticTap.success()
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    HapticTap.warning()
                }
            }
        }
    }
}

// MARK: - Lightweight Wrapping Flow Layout for Metadata Chips

private struct CompatFlowChipWrap<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 16.0, *) {
            FlowChipWrap(spacing: spacing) {
                content()
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: spacing) {
                    content()
                }
            }
        }
    }
}

@available(iOS 16.0, *)
private struct FlowChipWrap: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
