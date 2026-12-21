import AVFoundation
import CoreMedia
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Offline Media Converter Models & Error Types

enum OfflineAudioExportFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case m4a
    case wav
    case aiff
    case caf
    case alac
    case flac

    var id: String { rawValue }

    var title: String {
        switch self {
        case .m4a: return "M4A (AAC)"
        case .wav: return "WAV (PCM)"
        case .aiff: return "AIFF (PCM)"
        case .caf: return "CAF (32-bit Float)"
        case .alac: return "M4A (ALAC Lossless)"
        case .flac: return "FLAC (Lossless)"
        }
    }

    var shortBadge: String {
        switch self {
        case .m4a: return "M4A"
        case .wav: return "WAV"
        case .aiff: return "AIFF"
        case .caf: return "CAF"
        case .alac: return "ALAC"
        case .flac: return "FLAC"
        }
    }

    var fileExtension: String {
        switch self {
        case .m4a, .alac: return "m4a"
        case .wav: return "wav"
        case .aiff: return "aiff"
        case .caf: return "caf"
        case .flac: return "flac"
        }
    }

    var subtitle: String {
        switch self {
        case .m4a: return "Nhỏ gọn, tương thích tối đa iOS & mọi thiết bị"
        case .wav: return "PCM 16-bit không nén chuẩn phòng thu"
        case .aiff: return "PCM không nén chuẩn Apple Audio"
        case .caf: return "Core Audio Float32 chất lượng gốc"
        case .alac: return "Lossless Apple gốc, hỗ trợ siêu mượt trên iPhone"
        case .flac: return "Nén không mất dữ liệu chuẩn Hi-Res"
        }
    }

    static var speedNormalizeFormats: [OfflineAudioExportFormat] {
        [.m4a, .wav, .caf]
    }

    static var trimMergeFormats: [OfflineAudioExportFormat] {
        [.m4a, .wav, .flac]
    }
}

enum OfflineVideoExportFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case mp4H264
    case mp4HEVC
    case movH264
    case movHEVC
    case extractM4A
    case extractWAV

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mp4H264: return "MP4 (H.264)"
        case .mp4HEVC: return "MP4 (HEVC / H.265)"
        case .movH264: return "MOV (H.264)"
        case .movHEVC: return "MOV (HEVC)"
        case .extractM4A: return "Tách nhạc M4A (AAC)"
        case .extractWAV: return "Tách nhạc WAV (PCM)"
        }
    }

    var shortBadge: String {
        switch self {
        case .mp4H264: return "MP4"
        case .mp4HEVC: return "HEVC"
        case .movH264: return "MOV"
        case .movHEVC: return "MOV·H265"
        case .extractM4A: return "→ M4A"
        case .extractWAV: return "→ WAV"
        }
    }

    var fileExtension: String {
        switch self {
        case .mp4H264, .mp4HEVC: return "mp4"
        case .movH264, .movHEVC: return "mov"
        case .extractM4A: return "m4a"
        case .extractWAV: return "wav"
        }
    }

    var isAudioExtraction: Bool {
        self == .extractM4A || self == .extractWAV
    }
}

enum OfflineImageExportFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case jpeg
    case png
    case heic
    case tiff
    case webp
    case pdf

    var id: String { rawValue }

    var title: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG (Không nén mất)"
        case .heic: return "HEIC (Siêu nhẹ iOS)"
        case .tiff: return "TIFF"
        case .webp: return "WebP"
        case .pdf: return "PDF (Tài liệu ảnh)"
        }
    }

    var shortBadge: String {
        rawValue.uppercased()
    }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        case .tiff: return "tiff"
        case .webp: return "webp"
        case .pdf: return "pdf"
        }
    }

    var supportsQuality: Bool {
        self == .jpeg || self == .heic || self == .webp
    }

    var utTypeIdentifier: CFString {
        switch self {
        case .jpeg: return UTType.jpeg.identifier as CFString
        case .png: return UTType.png.identifier as CFString
        case .heic: return UTType.heic.identifier as CFString
        case .tiff: return UTType.tiff.identifier as CFString
        case .webp: return UTType.webP.identifier as CFString
        case .pdf: return UTType.pdf.identifier as CFString
        }
    }
}

struct SpeedNormalizeOptions: Sendable {
    var rate: Float = 1.0                   // 0.5 ... 2.0
    var pitchSemitones: Float = 0.0         // -12 ... +12 (0 = natural pitch preservation)
    var normalizeLoudness: Bool = true
    var targetLUFS: Double = -14.0          // ITU-R BS.1770-4 integrated LUFS target
    var truePeakCeilingDB: Double = -1.0    // True-peak soft limiter ceiling (-1.0 dBTP)
    var outputFormat: OfflineAudioExportFormat = .m4a
}

struct SpeedNormalizeResult: Sendable {
    let outputURL: URL
    let measuredLUFS: Double
    let appliedGainDB: Double
    let peakDBTP: Double
    let durationSeconds: Double
}

struct ConverterClipItem: Identifiable, Hashable, Sendable {
    let id = UUID()
    var title: String
    var fileURL: URL
    var startSeconds: Double
    var endSeconds: Double
    var totalDuration: Double
    var waveform: [Float]

    var clipDuration: Double { max(0.2, endSeconds - startSeconds) }
}

enum OfflineMediaConverterError: LocalizedError, Sendable {
    case invalidInput(String)
    case missingAudioTrack
    case missingVideoTrack
    case engineSetupFailed(String)
    case exportFailed(String)
    case unsupportedDestinationFormat(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput(let msg): return msg
        case .missingAudioTrack: return "Tệp không có track âm thanh hợp lệ."
        case .missingVideoTrack: return "Tệp không có track video hợp lệ."
        case .engineSetupFailed(let msg): return "Lỗi khởi tạo bộ xử lý ngoại tuyến: \(msg)"
        case .exportFailed(let msg): return "Xuất tệp thất bại: \(msg)"
        case .unsupportedDestinationFormat(let fmt): return "Thiết bị không hỗ trợ mã hóa sang định dạng \(fmt)."
        }
    }
}

// MARK: - ITU-R BS.1770-4 K-Weighting Integrated Loudness Meter

private final class KWeightingBiquad {
    private var b0: Double = 1
    private var b1: Double = 0
    private var b2: Double = 0
    private var a1: Double = 0
    private var a2: Double = 0
    private var z1: Double = 0
    private var z2: Double = 0

    /// Stage 1: +4 dB high-shelf head-acoustics pre-filter (~1681.97 Hz)
    static func makePreFilter(sampleRate: Double) -> KWeightingBiquad {
        let f = KWeightingBiquad()
        let f0 = 1681.974450955533
        let gDB = 3.999843853973347
        let q = 0.7071752369554196
        let k = tan(.pi * f0 / max(8000, sampleRate))
        let vh = pow(10.0, gDB / 20.0)
        let vb = pow(vh, 0.4996667741545416)
        let a0 = 1.0 + k / q + k * k
        f.b0 = (vh + vb * k / q + k * k) / a0
        f.b1 = 2.0 * (k * k - vh) / a0
        f.b2 = (vh - vb * k / q + k * k) / a0
        f.a1 = 2.0 * (k * k - 1.0) / a0
        f.a2 = (1.0 - k / q + k * k) / a0
        return f
    }

    /// Stage 2: 38.135 Hz RLB high-pass filter
    static func makeHighPass(sampleRate: Double) -> KWeightingBiquad {
        let f = KWeightingBiquad()
        let f0 = 38.13547087602444
        let q = 0.5003270373238773
        let k = tan(.pi * f0 / max(8000, sampleRate))
        let a0 = 1.0 + k / q + k * k
        f.b0 = 1.0 / a0
        f.b1 = -2.0 / a0
        f.b2 = 1.0 / a0
        f.a1 = 2.0 * (k * k - 1.0) / a0
        f.a2 = (1.0 - k / q + k * k) / a0
        return f
    }

    @inline(__always)
    func process(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

private final class IntegratedLoudnessAccumulator {
    private let preL: KWeightingBiquad
    private let hpL: KWeightingBiquad
    private let preR: KWeightingBiquad
    private let hpR: KWeightingBiquad
    private let framesPer100ms: Int
    private var subBlockSum: Double = 0
    private var subBlockFrames: Int = 0
    private var subBlockEnergies: [Double] = []
    private var totalSumSq: Double = 0
    private var totalFrames: Int = 0

    init(sampleRate: Double) {
        self.preL = KWeightingBiquad.makePreFilter(sampleRate: sampleRate)
        self.hpL = KWeightingBiquad.makeHighPass(sampleRate: sampleRate)
        self.preR = KWeightingBiquad.makePreFilter(sampleRate: sampleRate)
        self.hpR = KWeightingBiquad.makeHighPass(sampleRate: sampleRate)
        self.framesPer100ms = max(1, Int((sampleRate * 0.1).rounded()))
        self.subBlockEnergies.reserveCapacity(4096)
    }

    func feed(left: UnsafePointer<Float>, right: UnsafePointer<Float>, frameCount: Int) {
        for i in 0..<frameCount {
            let yL = hpL.process(preL.process(Double(left[i])))
            let yR = hpR.process(preR.process(Double(right[i])))
            let e = yL * yL + yR * yR
            subBlockSum += e
            subBlockFrames += 1
            totalSumSq += e
            totalFrames += 1
            if subBlockFrames >= framesPer100ms {
                subBlockEnergies.append(subBlockSum / Double(subBlockFrames))
                subBlockSum = 0
                subBlockFrames = 0
            }
        }
    }

    func integratedLUFS() -> Double {
        guard totalFrames > 0 else { return -70.0 }
        // Build overlapping 400ms blocks (sum of 4 consecutive 100ms sub-blocks / 4)
        var blocks400: [Double] = []
        if subBlockEnergies.count >= 4 {
            blocks400.reserveCapacity(subBlockEnergies.count - 3)
            for i in 0...(subBlockEnergies.count - 4) {
                let z = (subBlockEnergies[i] + subBlockEnergies[i + 1] + subBlockEnergies[i + 2] + subBlockEnergies[i + 3]) * 0.25
                blocks400.append(z)
            }
        }

        // Absolute gate: -70 LUFS -> z > 10^((-70 + 0.691) / 10)
        let absGateThreshold = pow(10.0, (-70.0 + 0.691) / 10.0)
        let aboveAbs = blocks400.filter { $0 > absGateThreshold }
        if !aboveAbs.isEmpty {
            let ungatedMean = aboveAbs.reduce(0, +) / Double(aboveAbs.count)
            let ungatedLUFS = -0.691 + 10.0 * log10(max(ungatedMean, 1e-12))
            let relGateThreshold = pow(10.0, (ungatedLUFS - 10.0 + 0.691) / 10.0)
            let aboveRel = aboveAbs.filter { $0 > relGateThreshold }
            if !aboveRel.isEmpty {
                let gatedMean = aboveRel.reduce(0, +) / Double(aboveRel.count)
                return -0.691 + 10.0 * log10(max(gatedMean, 1e-12))
            }
            return ungatedLUFS
        }

        // Fallback for short clips (< 0.4s) or very quiet signals
        let rmsEnergy = totalSumSq / Double(totalFrames)
        return -0.691 + 10.0 * log10(max(rmsEnergy, 1e-10))
    }
}

// MARK: - OfflineAudioProcessor (Speed/Pitch + Two-Pass Loudness + Trimmer/Merger + Media Converter)

enum OfflineAudioProcessor {

    static func exportsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine/OfflineConverterExports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func makeOutputURL(baseName: String, ext: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let filtered = baseName.unicodeScalars.filter { allowed.contains($0) }
        let slug = String(String.UnicodeScalarView(filtered))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
        let safe = slug.isEmpty ? "Meine_Export" : String(slug.prefix(48))
        let stamp = Int(Date().timeIntervalSince1970)
        return exportsDirectory().appendingPathComponent("\(safe)_\(stamp).\(ext)")
    }

    // MARK: 1) Pitch-Preserving Speed + Two-Pass Integrated Loudness Normalization (-14 LUFS / -1.0 dBTP Limiter)

    static func processSpeedAndLoudness(
        inputURL: URL,
        options: SpeedNormalizeOptions,
        outputName: String,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> SpeedNormalizeResult {
        let pass1TempCAF = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-offline-p1-\(UUID().uuidString).caf")
        let pass2TempCAF = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-offline-p2-\(UUID().uuidString).caf")
        defer {
            try? FileManager.default.removeItem(at: pass1TempCAF)
            try? FileManager.default.removeItem(at: pass2TempCAF)
        }

        // Pass 1 & Pass 2 DSP executed off MainActor
        let dspOutcome = try await Task.detached(priority: .userInitiated) { () -> (
            readyURL: URL,
            needsM4AEncode: Bool,
            measuredLUFS: Double,
            appliedGainDB: Double,
            peakDBTP: Double,
            duration: Double
        ) in
            let accessed = inputURL.startAccessingSecurityScopedResource()
            defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

            let sourceFile = try AVAudioFile(forReading: inputURL)
            guard sourceFile.length > 0 else {
                throw OfflineMediaConverterError.invalidInput("Tệp âm thanh đầu vào rỗng.")
            }

            let sampleRate = max(8000.0, sourceFile.processingFormat.sampleRate)
            guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
                throw OfflineMediaConverterError.engineSetupFailed("Không tạo được định dạng stereo Float32.")
            }

            let clampedRate = min(max(options.rate, 0.5), 2.0)
            let clampedPitchCents = min(max(options.pitchSemitones, -12.0), 12.0) * 100.0

            // Configure AVAudioEngine in offline manual rendering mode with AVAudioUnitTimePitch
            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            let timePitch = AVAudioUnitTimePitch()
            timePitch.rate = clampedRate
            timePitch.pitch = clampedPitchCents
            timePitch.overlap = 8.0

            engine.attach(player)
            engine.attach(timePitch)
            engine.connect(player, to: timePitch, format: sourceFile.processingFormat)
            engine.connect(timePitch, to: engine.mainMixerNode, format: sourceFile.processingFormat)

            let maxChunk: AVAudioFrameCount = 4096
            do {
                try engine.enableManualRenderingMode(.offline, format: stereoFormat, maximumFrameCount: maxChunk)
            } catch {
                throw OfflineMediaConverterError.engineSetupFailed(error.localizedDescription)
            }

            guard let renderBuf = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: maxChunk) else {
                throw OfflineMediaConverterError.engineSetupFailed("Không cấp phát được bộ đệm render.")
            }

            let pass1File = try AVAudioFile(
                forWriting: pass1TempCAF,
                settings: stereoFormat.settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )

            try engine.start()
            player.scheduleFile(sourceFile, at: nil)
            player.play()

            let expectedOutputFrames = max(
                AVAudioFramePosition(1),
                AVAudioFramePosition((Double(sourceFile.length) / Double(clampedRate)).rounded(.up))
            )
            let meter = IntegratedLoudnessAccumulator(sampleRate: sampleRate)
            var renderedFrames: AVAudioFramePosition = 0

            while renderedFrames < expectedOutputFrames {
                let remaining = expectedOutputFrames - renderedFrames
                let toRender = AVAudioFrameCount(min(AVAudioFramePosition(maxChunk), remaining))
                renderBuf.frameLength = 0
                let status = try engine.renderOffline(toRender, to: renderBuf)
                switch status {
                case .success:
                    guard renderBuf.frameLength > 0 else { break }
                    if let ch = renderBuf.floatChannelData {
                        let ptrL = ch[0]
                        let ptrR = renderBuf.format.channelCount > 1 ? ch[1] : ch[0]
                        meter.feed(left: ptrL, right: ptrR, frameCount: Int(renderBuf.frameLength))
                    }
                    try pass1File.write(from: renderBuf)
                    renderedFrames += AVAudioFramePosition(renderBuf.frameLength)
                    progress?(min(0.55, (Double(renderedFrames) / Double(expectedOutputFrames)) * 0.55))
                case .insufficientDataFromInputNode:
                    renderedFrames = expectedOutputFrames
                case .cannotDoInCurrentContext:
                    continue
                case .error:
                    throw OfflineMediaConverterError.exportFailed("Lỗi render ngoại tuyến từ AVAudioEngine.")
                @unknown default:
                    renderedFrames = expectedOutputFrames
                }
            }

            player.stop()
            engine.stop()
            engine.disableManualRenderingMode()

            let measuredLUFS = meter.integratedLUFS()
            let gainDB: Double
            if options.normalizeLoudness {
                let rawGain = options.targetLUFS - measuredLUFS
                gainDB = min(max(rawGain, -24.0), 24.0)
            } else {
                gainDB = 0.0
            }
            let linearGain = Float(pow(10.0, gainDB / 20.0))
            let ceiling = Float(pow(10.0, min(max(options.truePeakCeilingDB, -6.0), -0.1) / 20.0))
            let knee = ceiling * 0.86
            let kneeSpan = max(0.001, ceiling - knee)

            // Pass 2: Read Pass-1 Float32 CAF -> apply loudness gain + true-peak soft-knee limiter -> write final format
            let pass1Read = try AVAudioFile(forReading: pass1TempCAF)
            let totalFrames = max(AVAudioFramePosition(1), pass1Read.length)
            let needsM4A = (options.outputFormat == .m4a || options.outputFormat == .alac)
            let directDestURL = needsM4A
                ? pass2TempCAF
                : makeOutputURL(baseName: outputName, ext: options.outputFormat.fileExtension)

            let writeSettings = audioFileSettings(
                for: needsM4A ? .caf : options.outputFormat,
                sampleRate: sampleRate,
                channels: 2
            )
            let outFile = try AVAudioFile(
                forWriting: directDestURL,
                settings: writeSettings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )

            guard let ioBuf = AVAudioPCMBuffer(pcmFormat: stereoFormat, frameCapacity: maxChunk) else {
                throw OfflineMediaConverterError.engineSetupFailed("Không cấp phát được bộ đệm chuẩn hóa.")
            }

            var processedFrames: AVAudioFramePosition = 0
            var maxOutputPeak: Float = 0.0001
            let fadeTailFrames: AVAudioFramePosition = min(192, totalFrames / 4)

            // Previous samples for lightweight 2-point true-peak interpolation guard
            var prevL: Float = 0
            var prevR: Float = 0

            while processedFrames < totalFrames {
                let remain = totalFrames - processedFrames
                let toRead = AVAudioFrameCount(min(AVAudioFramePosition(maxChunk), remain))
                ioBuf.frameLength = 0
                try pass1Read.read(into: ioBuf, frameCount: toRead)
                let count = Int(ioBuf.frameLength)
                guard count > 0, let ch = ioBuf.floatChannelData else { break }
                let ptrL = ch[0]
                let ptrR = ioBuf.format.channelCount > 1 ? ch[1] : ch[0]

                for i in 0..<count {
                    let globalIdx = processedFrames + AVAudioFramePosition(i)
                    var fade: Float = 1.0
                    if fadeTailFrames > 0 && globalIdx >= totalFrames - fadeTailFrames {
                        fade = Float(max(0, totalFrames - 1 - globalIdx)) / Float(fadeTailFrames)
                    }

                    let sL = softLimitTruePeak(ptrL[i] * linearGain * fade, knee: knee, kneeSpan: kneeSpan, ceiling: ceiling)
                    let sR = softLimitTruePeak(ptrR[i] * linearGain * fade, knee: knee, kneeSpan: kneeSpan, ceiling: ceiling)
                    ptrL[i] = sL
                    ptrR[i] = sR

                    let midL = abs((prevL + sL) * 0.5)
                    let midR = abs((prevR + sR) * 0.5)
                    maxOutputPeak = max(maxOutputPeak, abs(sL), abs(sR), midL, midR)
                    prevL = sL
                    prevR = sR
                }

                try outFile.write(from: ioBuf)
                processedFrames += AVAudioFramePosition(count)
                let pass2Weight = needsM4A ? 0.30 : 0.45
                progress?(min(0.96, 0.55 + (Double(processedFrames) / Double(totalFrames)) * pass2Weight))
            }

            let peakDBTP = 20.0 * log10(Double(max(maxOutputPeak, 1e-6)))
            let durationSec = Double(processedFrames) / sampleRate
            return (directDestURL, needsM4A, measuredLUFS, gainDB, peakDBTP, durationSec)
        }.value

        let finalURL: URL
        if dspOutcome.needsM4AEncode {
            let destURL = makeOutputURL(baseName: outputName, ext: "m4a")
            try? FileManager.default.removeItem(at: destURL)
            let cafAsset = AVURLAsset(url: dspOutcome.readyURL)
            guard let exporter = AVAssetExportSession(asset: cafAsset, presetName: AVAssetExportPresetAppleM4A) else {
                throw OfflineMediaConverterError.exportFailed("Không khởi tạo được bộ nén AAC M4A.")
            }
            try await exporter.export(to: destURL, as: .m4a)
            finalURL = destURL
        } else {
            finalURL = dspOutcome.readyURL
        }

        progress?(1.0)
        return SpeedNormalizeResult(
            outputURL: finalURL,
            measuredLUFS: dspOutcome.measuredLUFS,
            appliedGainDB: dspOutcome.appliedGainDB,
            peakDBTP: dspOutcome.peakDBTP,
            durationSeconds: dspOutcome.duration
        )
    }

    @inline(__always)
    private static func softLimitTruePeak(_ x: Float, knee: Float, kneeSpan: Float, ceiling: Float) -> Float {
        let ax = abs(x)
        if ax <= knee { return x }
        let excess = (ax - knee) / kneeSpan
        let limited = knee + kneeSpan * tanh(excess)
        return x >= 0 ? min(limited, ceiling) : -min(limited, ceiling)
    }

    // MARK: 2) Waveform Trimmer & Multi-Clip Merger (M4A / WAV / FLAC / CAF / AIFF)

    static func exportTrimmedAndMerged(
        clips: [ConverterClipItem],
        crossfadeSeconds: Double,
        outputFormat: OfflineAudioExportFormat,
        outputName: String,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard !clips.isEmpty else {
            throw OfflineMediaConverterError.invalidInput("Chưa có đoạn âm thanh nào để cắt hoặc ghép.")
        }

        if outputFormat == .m4a {
            progress?(0.15)
            let segments = clips.map {
                AudioClipSegment(
                    title: $0.title,
                    fileURL: $0.fileURL,
                    startSeconds: $0.startSeconds,
                    endSeconds: $0.endSeconds,
                    totalDuration: $0.totalDuration
                )
            }
            let tempM4A = try await AudioStudioEngine.exportSplicedTrack(
                clips: segments,
                crossfadeSeconds: crossfadeSeconds,
                outputTitle: outputName
            )
            // Move into our converter exports directory cleanly
            let finalURL = makeOutputURL(baseName: outputName, ext: "m4a")
            try? FileManager.default.removeItem(at: finalURL)
            try FileManager.default.moveItem(at: tempM4A, to: finalURL)
            progress?(1.0)
            return finalURL
        }

        // Lossless PCM / FLAC offline splice with equal-power cosine crossfades
        return try await Task.detached(priority: .userInitiated) {
            let accessed = clips.map(\.fileURL).filter { $0.startAccessingSecurityScopedResource() }
            defer { for u in accessed { u.stopAccessingSecurityScopedResource() } }

            // Probe sample rate from first readable clip
            let targetSampleRate: Double = {
                for clip in clips {
                    if let f = try? AVAudioFile(forReading: clip.fileURL), f.processingFormat.sampleRate >= 8000 {
                        return f.processingFormat.sampleRate
                    }
                }
                return 44_100
            }()

            guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: targetSampleRate, channels: 2) else {
                throw OfflineMediaConverterError.engineSetupFailed("Không tạo được định dạng ghép PCM.")
            }

            let destURL = makeOutputURL(baseName: outputName, ext: outputFormat.fileExtension)
            try? FileManager.default.removeItem(at: destURL)
            let outSettings = audioFileSettings(for: outputFormat, sampleRate: targetSampleRate, channels: 2)
            let outFile = try AVAudioFile(
                forWriting: destURL,
                settings: outSettings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )

            // Decode each trimmed segment into normalized stereo Float32 chunks and splice with cosine crossfade tail
            let requestedFade = max(0.0, min(crossfadeSeconds, 5.0))
            var tailL: [Float] = []
            var tailR: [Float] = []

            for (clipIdx, clip) in clips.enumerated() {
                let (segL, segR) = try decodeTrimmedClipToStereo(
                    url: clip.fileURL,
                    startSec: clip.startSeconds,
                    endSec: clip.endSeconds,
                    targetSampleRate: targetSampleRate
                )
                guard !segL.isEmpty else { continue }

                var curL = segL
                var curR = segR

                // Overlap-add previous tail using equal-power cosine curve
                if !tailL.isEmpty {
                    let overlap = min(tailL.count, curL.count)
                    for i in 0..<overlap {
                        let t = Double(i) / Double(max(1, overlap - 1))
                        let gainOut = Float(cos(t * .pi * 0.5))
                        let gainIn = Float(sin(t * .pi * 0.5))
                        curL[i] = max(-0.98, min(0.98, tailL[i] * gainOut + curL[i] * gainIn))
                        curR[i] = max(-0.98, min(0.98, tailR[i] * gainOut + curR[i] * gainIn))
                    }
                    tailL.removeAll(keepingCapacity: true)
                    tailR.removeAll(keepingCapacity: true)
                }

                let isLastClip = (clipIdx == clips.count - 1)
                let holdFrames: Int
                if !isLastClip && requestedFade > 0.05 {
                    let desired = Int((requestedFade * targetSampleRate).rounded())
                    holdFrames = min(desired, curL.count / 2)
                } else {
                    holdFrames = 0
                }

                let writeCount = curL.count - holdFrames
                if writeCount > 0 {
                    try writeStereoArrays(left: curL, right: curR, count: writeCount, to: outFile, format: stereoFormat)
                }
                if holdFrames > 0 {
                    tailL = Array(curL[writeCount..<curL.count])
                    tailR = Array(curR[writeCount..<curR.count])
                }
                progress?(min(0.95, Double(clipIdx + 1) / Double(clips.count) * 0.92))
            }

            if !tailL.isEmpty {
                try writeStereoArrays(left: tailL, right: tailR, count: tailL.count, to: outFile, format: stereoFormat)
            }
            progress?(1.0)
            return destURL
        }.value
    }

    // MARK: 3) Offline Format Converter — Audio (including Video -> Audio extraction)

    static func convertAudio(
        inputURL: URL,
        targetFormat: OfflineAudioExportFormat,
        outputName: String,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let accessed = inputURL.startAccessingSecurityScopedResource()
        defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

        let asset = AVURLAsset(url: inputURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let audioTrack = audioTracks.first else {
            throw OfflineMediaConverterError.missingAudioTrack
        }

        let destURL = makeOutputURL(baseName: outputName, ext: targetFormat.fileExtension)
        try? FileManager.default.removeItem(at: destURL)

        // Fast native Apple AAC M4A path (handles both audio files & extracting audio from MP4/MOV video)
        if targetFormat == .m4a {
            guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                throw OfflineMediaConverterError.exportFailed("Thiết bị không khởi tạo được bộ xuất M4A.")
            }
            let monitor = Task {
                for await state in exporter.states(updateInterval: 0.12) {
                    if case .exporting(let p) = state {
                        progress?(min(0.98, max(0.04, p.fractionCompleted)))
                    }
                }
            }
            defer { monitor.cancel() }
            try await exporter.export(to: destURL, as: .m4a)
            progress?(1.0)
            return destURL
        }

        // General AVAssetReader PCM decode -> target audio format (WAV / AIFF / CAF / ALAC / FLAC)
        let durationSec = (try? await asset.load(.duration).seconds) ?? 0
        let formatDescs = (try? await audioTrack.load(.formatDescriptions)) ?? []
        var sampleRate: Double = 44_100
        var channels: Int = 2
        if let firstDesc = formatDescs.first,
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(firstDesc)?.pointee {
            if asbd.mSampleRate >= 8000 { sampleRate = asbd.mSampleRate }
            if asbd.mChannelsPerFrame >= 1 { channels = min(2, Int(asbd.mChannelsPerFrame)) }
        }

        return try await Task.detached(priority: .userInitiated) {
            let reader = try AVAssetReader(asset: asset)
            let pcmReadSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: pcmReadSettings)
            readerOutput.alwaysCopiesSampleData = false
            guard reader.canAdd(readerOutput) else {
                throw OfflineMediaConverterError.engineSetupFailed("Không đọc được track âm thanh.")
            }
            reader.add(readerOutput)
            guard reader.startReading() else {
                throw OfflineMediaConverterError.exportFailed(reader.error?.localizedDescription ?? "Không bắt đầu đọc âm thanh.")
            }

            if targetFormat == .alac {
                let writer = try AVAssetWriter(outputURL: destURL, fileType: .m4a)
                let alacSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatAppleLossless,
                    AVSampleRateKey: sampleRate,
                    AVNumberOfChannelsKey: channels,
                    AVEncoderBitDepthHintKey: 16
                ]
                let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: alacSettings)
                writerInput.expectsMediaDataInRealTime = false
                guard writer.canAdd(writerInput) else {
                    throw OfflineMediaConverterError.unsupportedDestinationFormat("ALAC")
                }
                writer.add(writerInput)
                writer.startWriting()
                writer.startSession(atSourceTime: .zero)

                var writtenFrames: Double = 0
                while let sampleBuf = readerOutput.copyNextSampleBuffer() {
                    while !writerInput.isReadyForMoreMediaData && writer.status == .writing {
                        try await Task.sleep(nanoseconds: 4_000_000)
                    }
                    guard writer.status == .writing else { break }
                    writerInput.append(sampleBuf)
                    writtenFrames += Double(CMSampleBufferGetNumSamples(sampleBuf))
                    if durationSec > 0.1 {
                        progress?(min(0.95, (writtenFrames / sampleRate) / durationSec))
                    }
                }
                writerInput.markAsFinished()
                await writer.finishWriting()
                if writer.status != .completed {
                    throw OfflineMediaConverterError.exportFailed(writer.error?.localizedDescription ?? "Lỗi mã hóa ALAC.")
                }
                progress?(1.0)
                return destURL
            }

            // WAV / AIFF / CAF / FLAC via AVAudioFile
            guard let pcmFormat = AVAudioFormat(
                standardFormatWithSampleRate: sampleRate,
                channels: AVAudioChannelCount(channels)
            ) else {
                throw OfflineMediaConverterError.engineSetupFailed("Định dạng kênh PCM không hợp lệ.")
            }

            let outSettings = audioFileSettings(for: targetFormat, sampleRate: sampleRate, channels: channels)
            let outFile: AVAudioFile
            do {
                outFile = try AVAudioFile(
                    forWriting: destURL,
                    settings: outSettings,
                    commonFormat: .pcmFormatFloat32,
                    interleaved: false
                )
            } catch {
                throw OfflineMediaConverterError.unsupportedDestinationFormat("\(targetFormat.title): \(error.localizedDescription)")
            }

            var writtenFrames: Double = 0
            while let sampleBuf = readerOutput.copyNextSampleBuffer() {
                guard let blockBuf = CMSampleBufferGetDataBuffer(sampleBuf) else { continue }
                let byteLen = CMBlockBufferGetDataLength(blockBuf)
                guard byteLen > 0 else { continue }
                let floatCount = byteLen / MemoryLayout<Float>.size
                let frameCount = floatCount / channels
                guard frameCount > 0 else { continue }

                var interleaved = [Float](repeating: 0, count: floatCount)
                let copyStatus = interleaved.withUnsafeMutableBytes { rawBuf -> OSStatus in
                    guard let base = rawBuf.baseAddress else { return -1 }
                    return CMBlockBufferCopyDataBytes(blockBuf, atOffset: 0, dataLength: byteLen, destination: base)
                }
                guard copyStatus == kCMBlockBufferNoErr else { continue }

                guard let outBuf = AVAudioPCMBuffer(
                    pcmFormat: pcmFormat,
                    frameCapacity: AVAudioFrameCount(frameCount)
                ), let chData = outBuf.floatChannelData else { continue }
                outBuf.frameLength = AVAudioFrameCount(frameCount)

                if channels == 1 {
                    let dst = chData[0]
                    for f in 0..<frameCount { dst[f] = interleaved[f] }
                } else {
                    let dstL = chData[0]
                    let dstR = chData[1]
                    for f in 0..<frameCount {
                        dstL[f] = interleaved[f * 2]
                        dstR[f] = interleaved[f * 2 + 1]
                    }
                }
                try outFile.write(from: outBuf)
                writtenFrames += Double(frameCount)
                if durationSec > 0.1 {
                    progress?(min(0.97, (writtenFrames / sampleRate) / durationSec))
                }
            }

            if reader.status == .failed {
                throw OfflineMediaConverterError.exportFailed(reader.error?.localizedDescription ?? "Lỗi đọc nguồn âm thanh.")
            }
            progress?(1.0)
            return destURL
        }.value
    }

    // MARK: 4) Offline Format Converter — Video (MP4 H.264 / HEVC / MOV / Extract Audio)

    static func convertVideo(
        inputURL: URL,
        targetFormat: OfflineVideoExportFormat,
        outputName: String,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        if targetFormat == .extractM4A {
            return try await convertAudio(inputURL: inputURL, targetFormat: .m4a, outputName: outputName, progress: progress)
        }
        if targetFormat == .extractWAV {
            return try await convertAudio(inputURL: inputURL, targetFormat: .wav, outputName: outputName, progress: progress)
        }

        let accessed = inputURL.startAccessingSecurityScopedResource()
        defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

        let asset = AVURLAsset(url: inputURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else {
            throw OfflineMediaConverterError.missingVideoTrack
        }

        let primaryPreset: String
        let fallbackPreset: String
        let fileType: AVFileType

        switch targetFormat {
        case .mp4H264:
            primaryPreset = AVAssetExportPresetHighestQuality
            fallbackPreset = AVAssetExportPreset1920x1080
            fileType = .mp4
        case .mp4HEVC:
            primaryPreset = AVAssetExportPresetHEVCHighestQuality
            fallbackPreset = AVAssetExportPresetHEVC1920x1080
            fileType = .mp4
        case .movH264:
            primaryPreset = AVAssetExportPresetHighestQuality
            fallbackPreset = AVAssetExportPreset1920x1080
            fileType = .mov
        case .movHEVC:
            primaryPreset = AVAssetExportPresetHEVCHighestQuality
            fallbackPreset = AVAssetExportPresetHEVC1920x1080
            fileType = .mov
        case .extractM4A, .extractWAV:
            primaryPreset = AVAssetExportPresetAppleM4A
            fallbackPreset = AVAssetExportPresetAppleM4A
            fileType = .m4a
        }

        guard let exporter = AVAssetExportSession(asset: asset, presetName: primaryPreset)
                ?? AVAssetExportSession(asset: asset, presetName: fallbackPreset)
                ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
            throw OfflineMediaConverterError.unsupportedDestinationFormat(targetFormat.title)
        }

        let destURL = makeOutputURL(baseName: outputName, ext: targetFormat.fileExtension)
        try? FileManager.default.removeItem(at: destURL)
        exporter.shouldOptimizeForNetworkUse = true

        let monitor = Task {
            for await state in exporter.states(updateInterval: 0.12) {
                if case .exporting(let p) = state {
                    progress?(min(0.98, max(0.03, p.fractionCompleted)))
                }
            }
        }
        defer { monitor.cancel() }

        try await exporter.export(to: destURL, as: fileType)
        progress?(1.0)
        return destURL
    }

    // MARK: 5) Offline Format Converter — Image (JPEG / PNG / HEIC / TIFF / WebP / PDF)

    static func convertImage(
        inputURL: URL,
        targetFormat: OfflineImageExportFormat,
        quality: Double = 0.88,
        outputName: String
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let accessed = inputURL.startAccessingSecurityScopedResource()
            defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

            let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let imgSource = CGImageSourceCreateWithURL(inputURL as CFURL, srcOpts as CFDictionary),
                  let cgImage = CGImageSourceCreateImageAtIndex(imgSource, 0, nil) else {
                throw OfflineMediaConverterError.invalidInput("Không giải mã được tệp hình ảnh.")
            }

            let clampedQ = min(max(quality, 0.1), 1.0)
            let destURL = makeOutputURL(baseName: outputName, ext: targetFormat.fileExtension)
            try? FileManager.default.removeItem(at: destURL)

            if targetFormat == .pdf {
                let uiImg = UIImage(cgImage: cgImage)
                let pageRect = CGRect(origin: .zero, size: CGSize(width: cgImage.width, height: cgImage.height))
                let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
                try renderer.writePDF(to: destURL) { ctx in
                    ctx.beginPage()
                    uiImg.draw(in: pageRect)
                }
                return destURL
            }

            guard let destination = CGImageDestinationCreateWithURL(
                destURL as CFURL,
                targetFormat.utTypeIdentifier,
                1,
                nil
            ) else {
                throw OfflineMediaConverterError.unsupportedDestinationFormat(targetFormat.title)
            }

            var props: [CFString: Any] = [:]
            if targetFormat.supportsQuality {
                props[kCGImageDestinationLossyCompressionQuality] = clampedQ
            }
            CGImageDestinationAddImage(destination, cgImage, props as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw OfflineMediaConverterError.unsupportedDestinationFormat(targetFormat.title)
            }
            return destURL
        }.value
    }

    // MARK: - Private PCM Helpers

    private static func audioFileSettings(
        for format: OfflineAudioExportFormat,
        sampleRate: Double,
        channels: Int
    ) -> [String: Any] {
        switch format {
        case .wav:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]
        case .aiff:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: true
            ]
        case .caf:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false
            ]
        case .flac:
            return [
                AVFormatIDKey: kAudioFormatFLAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels
            ]
        case .m4a, .alac:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false
            ]
        }
    }

    private static func decodeTrimmedClipToStereo(
        url: URL,
        startSec: Double,
        endSec: Double,
        targetSampleRate: Double
    ) throws -> ([Float], [Float]) {
        let srcFile = try AVAudioFile(forReading: url)
        let srcSR = max(8000.0, srcFile.processingFormat.sampleRate)
        let totalSec = Double(srcFile.length) / srcSR
        let sSec = min(max(0.0, startSec), max(0.0, totalSec - 0.1))
        let eSec = min(max(sSec + 0.1, endSec), totalSec)
        let startFrame = AVAudioFramePosition(sSec * srcSR)
        let endFrame = min(srcFile.length, AVAudioFramePosition(eSec * srcSR))
        guard endFrame > startFrame else { return ([], []) }

        srcFile.framePosition = startFrame
        let chunkCap: AVAudioFrameCount = 8192
        guard let buf = AVAudioPCMBuffer(pcmFormat: srcFile.processingFormat, frameCapacity: chunkCap) else {
            return ([], [])
        }

        var rawL: [Float] = []
        var rawR: [Float] = []
        let expectedSrc = Int(endFrame - startFrame)
        rawL.reserveCapacity(expectedSrc)
        rawR.reserveCapacity(expectedSrc)

        var pos = startFrame
        while pos < endFrame {
            let toRead = AVAudioFrameCount(min(AVAudioFramePosition(chunkCap), endFrame - pos))
            buf.frameLength = 0
            try srcFile.read(into: buf, frameCount: toRead)
            let n = Int(buf.frameLength)
            guard n > 0, let ch = buf.floatChannelData else { break }
            let pL = ch[0]
            let pR = buf.format.channelCount > 1 ? ch[1] : ch[0]
            for i in 0..<n {
                rawL.append(pL[i])
                rawR.append(pR[i])
            }
            pos += AVAudioFramePosition(n)
        }

        // Fast path when sample rates match
        if abs(srcSR - targetSampleRate) < 1.0 {
            return (rawL, rawR)
        }

        // Linear resample to target sample rate
        let ratio = srcSR / targetSampleRate
        let outCount = max(1, Int((Double(rawL.count) / ratio).rounded()))
        var outL = [Float](repeating: 0, count: outCount)
        var outR = [Float](repeating: 0, count: outCount)
        let maxIdx = max(0, rawL.count - 1)
        for i in 0..<outCount {
            let srcPos = Double(i) * ratio
            let i0 = min(Int(srcPos), maxIdx)
            let i1 = min(i0 + 1, maxIdx)
            let frac = Float(srcPos - Double(i0))
            outL[i] = rawL[i0] * (1.0 - frac) + rawL[i1] * frac
            outR[i] = rawR[i0] * (1.0 - frac) + rawR[i1] * frac
        }
        return (outL, outR)
    }

    private static func writeStereoArrays(
        left: [Float],
        right: [Float],
        count: Int,
        to file: AVAudioFile,
        format: AVAudioFormat
    ) throws {
        let chunk = 4096
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk)),
              let ch = buf.floatChannelData else { return }
        let dstL = ch[0]
        let dstR = ch[1]
        var offset = 0
        while offset < count {
            let n = min(chunk, count - offset)
            buf.frameLength = AVAudioFrameCount(n)
            for i in 0..<n {
                dstL[i] = left[offset + i]
                dstR[i] = right[offset + i]
            }
            try file.write(from: buf)
            offset += n
        }
    }
}

// MARK: - PhotosPicker Transferables & FileExporter Wrapper

private struct ConverterPickedVideoFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meine_conv_picks", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = dir.appendingPathComponent("vid_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

private struct ConverterExportFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .audio, .movie, .image, .pdf] }
    var fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    init(configuration: ReadConfiguration) throws {
        self.fileURL = FileManager.default.temporaryDirectory
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: fileURL, options: .immediate)
    }
}

// MARK: - Interactive Draggable Waveform Trimmer Canvas

private struct InteractiveWaveformTrimmerView: View {
    var waveform: [Float]
    var duration: Double
    @Binding var trimStart: Double
    @Binding var trimEnd: Double
    var accentColor: Color
    var handleColor: Color

    @State private var draggingStart: Bool = false
    @State private var draggingEnd: Bool = false

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            let safeDur = max(duration, 0.5)
            let startFrac = min(max(trimStart / safeDur, 0), 1)
            let endFrac = min(max(trimEnd / safeDur, startFrac), 1)
            let startX = CGFloat(startFrac) * width
            let endX = CGFloat(endFrac) * width

            ZStack(alignment: .leading) {
                // Waveform bars
                Canvas { ctx, size in
                    let bars = max(1, waveform.count)
                    let step = size.width / CGFloat(bars)
                    let bw = max(2.0, step * 0.60)
                    let midY = size.height * 0.5
                    for i in 0..<bars {
                        let frac = Double(i) / Double(max(1, bars - 1))
                        let inRange = frac >= startFrac && frac <= endFrac
                        let amp = CGFloat(min(max(waveform[i], 0.08), 1.0))
                        let bh = max(6, amp * (size.height - 16))
                        let x = CGFloat(i) * step + (step - bw) * 0.5
                        let rect = CGRect(x: x, y: midY - bh * 0.5, width: bw, height: bh)
                        ctx.fill(
                            Path(roundedRect: rect, cornerRadius: bw * 0.5),
                            with: .color(inRange ? accentColor : Color.secondary.opacity(0.28))
                        )
                    }
                }

                // Selected region highlight frame
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(accentColor.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(accentColor.opacity(0.65), lineWidth: 1.5)
                    )
                    .frame(width: max(12, endX - startX), height: height - 4)
                    .offset(x: startX)
                    .allowsHitTesting(false)

                // Draggable start handle
                trimHandlePill(color: accentColor, isActive: draggingStart)
                    .position(x: max(10, min(width - 10, startX)), y: height * 0.5)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if !draggingStart {
                                    draggingStart = true
                                    HapticTap.selection()
                                }
                                let f = min(max(Double(value.location.x / width), 0), 1)
                                trimStart = min(f * safeDur, max(0, trimEnd - 0.5))
                            }
                            .onEnded { _ in draggingStart = false }
                    )

                // Draggable end handle
                trimHandlePill(color: handleColor, isActive: draggingEnd)
                    .position(x: max(10, min(width - 10, endX)), y: height * 0.5)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if !draggingEnd {
                                    draggingEnd = true
                                    HapticTap.selection()
                                }
                                let f = min(max(Double(value.location.x / width), 0), 1)
                                trimEnd = max(f * safeDur, min(safeDur, trimStart + 0.5))
                            }
                            .onEnded { _ in draggingEnd = false }
                    )
            }
        }
        .frame(height: 92)
    }

    private func trimHandlePill(color: Color, isActive: Bool) -> some View {
        ZStack {
            Capsule(style: .continuous)
                .fill(color)
                .frame(width: isActive ? 14 : 11, height: 68)
                .shadow(color: color.opacity(0.45), radius: isActive ? 6 : 2)
            Capsule(style: .continuous)
                .fill(Color.white.opacity(0.9))
                .frame(width: 2.5, height: 26)
        }
        .frame(width: 34, height: 84)
        .contentShape(Rectangle())
    }
}

// MARK: - OfflineMediaConverterView (3 Tabs: Cắt & Ghép · Tốc độ & Chuẩn hóa · Chuyển định dạng)

struct OfflineMediaConverterView: View {
    @Environment(AppModel.self) private var app

    enum ConverterTab: String, CaseIterable, Identifiable {
        case trimMerge = "Cắt & Ghép"
        case speedNormalize = "Tốc độ & Chuẩn hóa"
        case formatConvert = "Chuyển định dạng"
        var id: String { rawValue }
    }

    enum FormatMediaCategory: String, CaseIterable, Identifiable {
        case audio = "Âm thanh"
        case video = "Video"
        case image = "Hình ảnh"
        var id: String { rawValue }
    }

    private enum ActivePickerSheet: Identifiable {
        case trimSourceAudio
        case meineTrimAudio
        case appendClipAudio
        case speedSourceAudio
        case meineSpeedAudio
        case convertSourceFile
        case meineConvertMedia
        case shareFile(URL)

        var id: String {
            switch self {
            case .trimSourceAudio: return "trimSourceAudio"
            case .meineTrimAudio: return "meineTrimAudio"
            case .appendClipAudio: return "appendClipAudio"
            case .speedSourceAudio: return "speedSourceAudio"
            case .meineSpeedAudio: return "meineSpeedAudio"
            case .convertSourceFile: return "convertSourceFile"
            case .meineConvertMedia: return "meineConvertMedia"
            case .shareFile(let u): return "share:\(u.lastPathComponent)"
            }
        }
    }

    @State private var activeTab: ConverterTab = .trimMerge
    @State private var activeSheet: ActivePickerSheet? = nil
    @State private var showFileExporter: Bool = false

    // Tab 1: Trim & Merge
    @State private var trimAudioURL: URL? = nil
    @State private var trimTitle: String = ""
    @State private var trimDuration: Double = 30
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 30
    @State private var trimWaveform: [Float] = Array(repeating: 0.25, count: 64)
    @State private var mergeClips: [ConverterClipItem] = []
    @State private var crossfadeSeconds: Double = 1.5
    @State private var trimOutputFormat: OfflineAudioExportFormat = .m4a
    @State private var trimOutputName: String = ""

    // Tab 2: Speed & Loudness Normalization
    @State private var speedAudioURL: URL? = nil
    @State private var speedDuration: Double = 0
    @State private var playbackRate: Double = 1.0
    @State private var pitchSemitones: Double = 0.0
    @State private var normalizeLoudness: Bool = true
    @State private var targetLUFS: Double = -14.0
    @State private var speedOutputFormat: OfflineAudioExportFormat = .m4a
    @State private var speedOutputName: String = ""
    @State private var lastSpeedStats: SpeedNormalizeResult? = nil

    // Tab 3: Format Converter
    @State private var mediaCategory: FormatMediaCategory = .audio
    @State private var convertSourceURL: URL? = nil
    @State private var convertSourceSizeBytes: Int64 = 0
    @State private var targetAudioFormat: OfflineAudioExportFormat = .m4a
    @State private var targetVideoFormat: OfflineVideoExportFormat = .mp4H264
    @State private var targetImageFormat: OfflineImageExportFormat = .jpeg
    @State private var imageQuality: Double = 0.88
    @State private var convertOutputName: String = ""
    @State private var pickedPhotoItem: PhotosPickerItem? = nil

    // Shared processing & result state
    @State private var isProcessing: Bool = false
    @State private var progressValue: Double = 0
    @State private var statusText: String? = nil
    @State private var errorText: String? = nil
    @State private var exportedURL: URL? = nil
    @State private var exportedSizeBytes: Int64 = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Công cụ chuyển đổi", selection: $activeTab) {
                    ForEach(ConverterTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                if let statusText {
                    bannerView(text: statusText, isError: false)
                }
                if let errorText {
                    bannerView(text: errorText, isError: true)
                }

                if isProcessing {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Đang xử lý…")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int((progressValue * 100).rounded()))%")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                        ProgressView(value: progressValue, total: 1.0)
                            .tint(app.theme.filledAccentColor)
                    }
                    .padding(14)
                    .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
                }

                switch activeTab {
                case .trimMerge:
                    trimAndMergeSection
                case .speedNormalize:
                    speedAndLoudnessSection
                case .formatConvert:
                    formatConverterSection
                }

                if let exportedURL {
                    exportResultCard(url: exportedURL)
                }
            }
            .padding(16)
        }
        .navigationTitle("Cắt, Ghép & Đổi định dạng")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .trimSourceAudio:
                DocumentPicker(contentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .item]) { url in
                    Task { await loadTrimSource(url: url) }
                }
            case .meineTrimAudio:
                MeineMediaFilePickerSheet(kind: .audio, allowsMultiple: false, initiallySelected: []) { urls in
                    if let url = urls.first { Task { await loadTrimSource(url: url) } }
                }
            case .appendClipAudio:
                DocumentPicker(contentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .item]) { url in
                    Task { await appendMergeClip(url: url) }
                }
            case .speedSourceAudio:
                DocumentPicker(contentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .item]) { url in
                    Task { await loadSpeedSource(url: url) }
                }
            case .meineSpeedAudio:
                MeineMediaFilePickerSheet(kind: .audio, allowsMultiple: false, initiallySelected: []) { urls in
                    if let url = urls.first { Task { await loadSpeedSource(url: url) } }
                }
            case .convertSourceFile:
                DocumentPicker(contentTypes: pickerContentTypes(for: mediaCategory)) { url in
                    loadConvertSource(url: url)
                }
            case .meineConvertMedia:
                MeineMediaFilePickerSheet(kind: mediaCategory == .video ? .video : .audio, allowsMultiple: false, initiallySelected: []) { urls in
                    if let url = urls.first { loadConvertSource(url: url) }
                }
            case .shareFile(let url):
                ShareSheet(items: [url])
            }
        }
        .fileExporter(
            isPresented: $showFileExporter,
            document: ConverterExportFileDocument(fileURL: exportedURL ?? FileManager.default.temporaryDirectory),
            contentType: exportedURL.flatMap { UTType(filenameExtension: $0.pathExtension) } ?? .data,
            defaultFilename: exportedURL?.lastPathComponent ?? "Meine_Export"
        ) { result in
            switch result {
            case .success(let saved):
                showStatus("Đã lưu vào Tệp: \(saved.lastPathComponent)")
            case .failure(let err):
                showError("Lưu vào Tệp thất bại: \(err.localizedDescription)")
            }
        }
        .onChange(of: pickedPhotoItem) { _, item in
            guard let item else { return }
            Task { await importFromPhotosPicker(item) }
        }
    }

    // MARK: - Tab 1: Cắt & Ghép

    private var trimAndMergeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardContainer {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trimAudioURL == nil ? "Chưa chọn tệp nhạc" : trimTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if trimAudioURL != nil {
                            Text(TimeCodes.format(trimDuration))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.light()
                            activeSheet = .meineTrimAudio
                        } label: {
                            Label("Kho Meine", systemImage: "music.note.list")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                        Button {
                            activeSheet = .trimSourceAudio
                        } label: {
                            Label("Tệp", systemImage: "folder.badge.plus")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    }
                }

                if trimAudioURL != nil {
                    InteractiveWaveformTrimmerView(
                        waveform: trimWaveform,
                        duration: trimDuration,
                        trimStart: $trimStart,
                        trimEnd: $trimEnd,
                        accentColor: app.theme.filledAccentColor,
                        handleColor: app.theme.warningColor
                    )

                    HStack {
                        Text("Bắt đầu: \(formatPreciseTime(trimStart))")
                        Spacer()
                        Text("Đoạn chọn: \(formatPreciseTime(max(0, trimEnd - trimStart)))")
                            .fontWeight(.semibold)
                            .foregroundStyle(app.theme.filledAccentColor)
                        Spacer()
                        Text("Kết thúc: \(formatPreciseTime(trimEnd))")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        quickChip("30s đầu") {
                            trimStart = 0
                            trimEnd = min(trimDuration, 30)
                        }
                        quickChip("Giữa bài") {
                            trimStart = trimDuration * 0.25
                            trimEnd = trimDuration * 0.75
                        }
                        quickChip("Toàn bài") {
                            trimStart = 0
                            trimEnd = trimDuration
                        }
                        Spacer()
                        Button {
                            guard let url = trimAudioURL else { return }
                            HapticTap.light()
                            let item = ConverterClipItem(
                                title: "\(trimTitle) (\(TimeCodes.format(trimStart))–\(TimeCodes.format(trimEnd)))",
                                fileURL: url,
                                startSeconds: trimStart,
                                endSeconds: trimEnd,
                                totalDuration: trimDuration,
                                waveform: trimWaveform
                            )
                            mergeClips.append(item)
                            showStatus("Đã thêm vào danh sách ghép (\(mergeClips.count) đoạn).")
                        } label: {
                            Label("Thêm đoạn", systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                    }
                }
            }

            // Reorderable multi-clip queue & crossfade
            cardContainer {
                HStack {
                    Text("Danh sách ghép nối (\(mergeClips.count))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        activeSheet = .appendClipAudio
                    } label: {
                        Label("Thêm tệp khác", systemImage: "plus")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                }

                if mergeClips.isEmpty {
                    Text("Thêm nhiều đoạn để ghép nối.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(mergeClips.enumerated()), id: \.element.id) { idx, clip in
                        HStack(spacing: 8) {
                            Text("\(idx + 1)")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(width: 24, height: 24)
                                .background(app.theme.chipUnselectedFill, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(clip.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text(TimeCodes.format(clip.clipDuration))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                guard idx > 0 else { return }
                                mergeClips.swapAt(idx, idx - 1)
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                            .disabled(idx == 0)

                            Button {
                                guard idx + 1 < mergeClips.count else { return }
                                mergeClips.swapAt(idx, idx + 1)
                            } label: {
                                Image(systemName: "arrow.down")
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                            .disabled(idx == mergeClips.count - 1)

                            Button(role: .destructive) {
                                mergeClips.remove(at: idx)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    }

                    HStack {
                        Text("Chuyển mượt Crossfade")
                            .font(.caption)
                        Spacer()
                        Text(String(format: "%.1fs", crossfadeSeconds))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    Slider(value: $crossfadeSeconds, in: 0...5, step: 0.5)
                        .tint(app.theme.filledAccentColor)
                }

                Picker("Định dạng xuất", selection: $trimOutputFormat) {
                    ForEach(OfflineAudioExportFormat.trimMergeFormats) { fmt in
                        Text(fmt.shortBadge).tag(fmt)
                    }
                }
                .pickerStyle(.segmented)

                TextField("Tên tệp đầu ra", text: $trimOutputName)
                    .textFieldStyle(.roundedBorder)

                Button {
                    Task { await runTrimMergeExport() }
                } label: {
                    Label("Xuất bản Cắt & Ghép", systemImage: "scissors")
                }
                .buttonStyle(MeineButtonStyle(.primary))
                .disabled(isProcessing || (trimAudioURL == nil && mergeClips.isEmpty))
            }
        }
    }

    // MARK: - Tab 2: Tốc độ & Chuẩn hóa

    private var speedAndLoudnessSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardContainer {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(speedAudioURL?.lastPathComponent ?? "Chưa chọn tệp nhạc")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if speedDuration > 0 {
                            Text(TimeCodes.format(speedDuration))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.light()
                            activeSheet = .meineSpeedAudio
                        } label: {
                            Label("Kho Meine", systemImage: "music.note.list")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                        Button {
                            activeSheet = .speedSourceAudio
                        } label: {
                            Label("Tệp", systemImage: "folder")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    }
                }
            }

            cardContainer {
                HStack {
                    Text("Tốc độ phát (giữ nguyên cao độ)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%.2fx", playbackRate))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                Slider(value: $playbackRate, in: 0.5...2.0, step: 0.05)
                    .tint(app.theme.filledAccentColor)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach([0.75, 0.85, 1.0, 1.15, 1.25, 1.5, 2.0], id: \.self) { val in
                            quickChip(String(format: "%.2fx", val), active: abs(playbackRate - val) < 0.01) {
                                playbackRate = val
                            }
                        }
                    }
                }

                Divider()

                HStack {
                    Text("Dịch cao độ (Pitch)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(pitchSemitones == 0 ? "0 bán cung (Giữ gốc)" : String(format: "%+.0f bán cung", pitchSemitones))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(pitchSemitones == 0 ? .secondary : app.theme.filledAccentColor)
                }
                Slider(value: $pitchSemitones, in: -12...12, step: 1)
                    .tint(app.theme.filledAccentColor)

                Divider()

                Toggle(isOn: $normalizeLoudness) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Chuẩn hóa âm lượng (Loudness 2-Pass)")
                            .font(.subheadline.weight(.semibold))
                        Text("Đo ITU-R BS.1770 LUFS + giới hạn mềm True-Peak -1.0 dBTP chống vỡ tiếng")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if normalizeLoudness {
                    HStack {
                        Text("Mục tiêu âm lượng")
                            .font(.caption)
                        Spacer()
                        Text(String(format: "%.1f LUFS", targetLUFS))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    Slider(value: $targetLUFS, in: -23.0...(-9.0), step: 0.5)
                        .tint(app.theme.filledAccentColor)
                }

                Picker("Định dạng xuất", selection: $speedOutputFormat) {
                    ForEach(OfflineAudioExportFormat.speedNormalizeFormats) { fmt in
                        Text(fmt.shortBadge).tag(fmt)
                    }
                }
                .pickerStyle(.segmented)

                TextField("Tên tệp đầu ra", text: $speedOutputName)
                    .textFieldStyle(.roundedBorder)

                Button {
                    Task { await runSpeedAndLoudnessExport() }
                } label: {
                    Label("Xử lý & Xuất âm thanh", systemImage: "waveform.badge.magnifyingglass")
                }
                .buttonStyle(MeineButtonStyle(.primary))
                .disabled(isProcessing || speedAudioURL == nil)

                if let stats = lastSpeedStats {
                    HStack(spacing: 12) {
                        statBadge(label: "Đo gốc", value: String(format: "%.1f LUFS", stats.measuredLUFS))
                        statBadge(label: "Bù Gain", value: String(format: "%+.1f dB", stats.appliedGainDB))
                        statBadge(label: "True-Peak", value: String(format: "%.1f dBTP", stats.peakDBTP))
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Chuyển định dạng

    private var formatConverterSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Loại tệp", selection: $mediaCategory) {
                ForEach(FormatMediaCategory.allCases) { cat in
                    Text(cat.rawValue).tag(cat)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: mediaCategory) { _, _ in
                convertSourceURL = nil
                convertSourceSizeBytes = 0
                convertOutputName = ""
            }

            cardContainer {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(convertSourceURL?.lastPathComponent ?? "Chọn tệp \(mediaCategory.rawValue.lowercased()) cần chuyển đổi")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if let convertSourceURL {
                            Text("\(convertSourceURL.pathExtension.uppercased()) · \(formatByteCount(convertSourceSizeBytes))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }

                HStack(spacing: 8) {
                    if mediaCategory == .audio || mediaCategory == .video {
                        Button {
                            HapticTap.light()
                            activeSheet = .meineConvertMedia
                        } label: {
                            Label("Kho Meine", systemImage: "arrow.down.circle.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                    }

                    Button {
                        activeSheet = .convertSourceFile
                    } label: {
                        Label("Tệp", systemImage: "folder")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                    if mediaCategory == .image || mediaCategory == .video {
                        PhotosPicker(
                            selection: $pickedPhotoItem,
                            matching: mediaCategory == .image ? .images : .videos
                        ) {
                            Label("Ảnh", systemImage: "photo.on.rectangle")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            cardContainer {
                Text("Định dạng đích")
                    .font(.subheadline.weight(.semibold))

                switch mediaCategory {
                case .audio:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                        ForEach(OfflineAudioExportFormat.allCases) { fmt in
                            formatOptionButton(
                                title: fmt.title,
                                selected: targetAudioFormat == fmt
                            ) { targetAudioFormat = fmt }
                        }
                    }
                    Text(targetAudioFormat.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                case .video:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], spacing: 8) {
                        ForEach(OfflineVideoExportFormat.allCases) { fmt in
                            formatOptionButton(
                                title: fmt.title,
                                selected: targetVideoFormat == fmt
                            ) { targetVideoFormat = fmt }
                        }
                    }

                case .image:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 8)], spacing: 8) {
                        ForEach(OfflineImageExportFormat.allCases) { fmt in
                            formatOptionButton(
                                title: fmt.title,
                                selected: targetImageFormat == fmt
                            ) { targetImageFormat = fmt }
                        }
                    }
                    if targetImageFormat.supportsQuality {
                        HStack {
                            Text("Chất lượng nén")
                                .font(.caption)
                            Spacer()
                            Text("\(Int((imageQuality * 100).rounded()))%")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                        Slider(value: $imageQuality, in: 0.1...1.0, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }
                }

                TextField("Tên tệp đầu ra", text: $convertOutputName)
                    .textFieldStyle(.roundedBorder)

                Button {
                    Task { await runFormatConversion() }
                } label: {
                    Label("Chuyển đổi ngay", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(MeineButtonStyle(.primary))
                .disabled(isProcessing || convertSourceURL == nil)
            }
        }
    }

    // MARK: - Result Export Card

    private func exportResultCard(url: URL) -> some View {
        let ext = url.pathExtension.lowercased()
        let isAudioFile = ["m4a", "wav", "aiff", "caf", "flac", "mp3"].contains(ext)

        return cardContainer {
            HStack(spacing: 10) {
                Image(systemName: isAudioFile ? "waveform.circle.fill" : "checkmark.seal.fill")
                    .font(.title2)
                    .foregroundStyle(app.theme.successColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(ext.uppercased()) · \(formatByteCount(exportedSizeBytes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                Button {
                    activeSheet = .shareFile(url)
                } label: {
                    Label("Chia sẻ", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(MeineButtonStyle(.primary, compact: true))

                Button {
                    showFileExporter = true
                } label: {
                    Label("Lưu vào Tệp", systemImage: "folder.badge.plus")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
            }

            if isAudioFile {
                Button {
                    Task {
                        let dur = await AudioStudioEngine.probeDuration(url: url)
                        app.saveExportedStudioTrack(
                            url: url,
                            title: url.deletingPathExtension().lastPathComponent,
                            artist: "Meine Converter",
                            coverURL: nil,
                            duration: dur
                        )
                        HapticTap.success()
                        app.showHUD("Đã thêm bản xuất vào Meine Studio")
                    }
                } label: {
                    Label("Thêm vào thư viện Meine Studio", systemImage: "music.note.list")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
            }
        }
    }

    // MARK: - Async Tasks & Actions

    private func loadTrimSource(url: URL) async {
        trimAudioURL = url
        trimTitle = url.deletingPathExtension().lastPathComponent
        trimOutputName = "\(trimTitle)_cut"
        let dur = await AudioStudioEngine.probeDuration(url: url)
        let wave = await AudioStudioEngine.extractWaveform(url: url, bucketCount: 64)
        trimDuration = max(1.0, dur)
        trimStart = 0
        trimEnd = trimDuration
        trimWaveform = wave
    }

    private func appendMergeClip(url: URL) async {
        let dur = max(0.5, await AudioStudioEngine.probeDuration(url: url))
        let wave = await AudioStudioEngine.extractWaveform(url: url, bucketCount: 48)
        let title = url.deletingPathExtension().lastPathComponent
        let item = ConverterClipItem(
            title: title,
            fileURL: url,
            startSeconds: 0,
            endSeconds: dur,
            totalDuration: dur,
            waveform: wave
        )
        mergeClips.append(item)
        showStatus("Đã thêm '\(title)' vào chuỗi ghép.")
    }

    private func loadSpeedSource(url: URL) async {
        speedAudioURL = url
        speedOutputName = "\(url.deletingPathExtension().lastPathComponent)_norm"
        speedDuration = await AudioStudioEngine.probeDuration(url: url)
        lastSpeedStats = nil
    }

    private func loadConvertSource(url: URL) {
        convertSourceURL = url
        convertOutputName = url.deletingPathExtension().lastPathComponent
        convertSourceSizeBytes = fileSize(of: url)
    }

    private func importFromPhotosPicker(_ item: PhotosPickerItem) async {
        defer { pickedPhotoItem = nil }
        do {
            if mediaCategory == .image {
                if let data = try await item.loadTransferable(type: Data.self) {
                    let tempURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent("meine_img_\(UUID().uuidString).dat")
                    try data.write(to: tempURL, options: .atomic)
                    loadConvertSource(url: tempURL)
                    convertOutputName = "Meine_Image"
                }
            } else if mediaCategory == .video {
                if let picked = try await item.loadTransferable(type: ConverterPickedVideoFile.self) {
                    loadConvertSource(url: picked.url)
                    convertOutputName = "Meine_Video"
                }
            }
        } catch {
            showError("Không nhập được tệp từ Thư viện ảnh: \(error.localizedDescription)")
        }
    }

    private func runTrimMergeExport() async {
        isProcessing = true
        progressValue = 0.05
        errorText = nil
        statusText = nil
        defer { isProcessing = false }

        let targetClips: [ConverterClipItem]
        if !mergeClips.isEmpty {
            targetClips = mergeClips
        } else if let url = trimAudioURL {
            targetClips = [
                ConverterClipItem(
                    title: trimTitle,
                    fileURL: url,
                    startSeconds: trimStart,
                    endSeconds: trimEnd,
                    totalDuration: trimDuration,
                    waveform: trimWaveform
                )
            ]
        } else {
            return
        }

        let name = trimOutputName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Meine_Splice"
            : trimOutputName

        do {
            let out = try await OfflineAudioProcessor.exportTrimmedAndMerged(
                clips: targetClips,
                crossfadeSeconds: crossfadeSeconds,
                outputFormat: trimOutputFormat,
                outputName: name,
                progress: { p in
                    Task { @MainActor in progressValue = p }
                }
            )
            exportedURL = out
            exportedSizeBytes = fileSize(of: out)
            HapticTap.success()
            showStatus("Xuất thành công \(out.lastPathComponent)!")
        } catch {
            HapticTap.warning()
            showError(error.localizedDescription)
        }
    }

    private func runSpeedAndLoudnessExport() async {
        guard let url = speedAudioURL else { return }
        isProcessing = true
        progressValue = 0.04
        errorText = nil
        statusText = nil
        defer { isProcessing = false }

        let opts = SpeedNormalizeOptions(
            rate: Float(playbackRate),
            pitchSemitones: Float(pitchSemitones),
            normalizeLoudness: normalizeLoudness,
            targetLUFS: targetLUFS,
            truePeakCeilingDB: -1.0,
            outputFormat: speedOutputFormat
        )
        let name = speedOutputName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Meine_Normalized"
            : speedOutputName

        do {
            let result = try await OfflineAudioProcessor.processSpeedAndLoudness(
                inputURL: url,
                options: opts,
                outputName: name,
                progress: { p in
                    Task { @MainActor in progressValue = p }
                }
            )
            lastSpeedStats = result
            exportedURL = result.outputURL
            exportedSizeBytes = fileSize(of: result.outputURL)
            HapticTap.success()
            showStatus("Đã xử lý & chuẩn hóa âm lượng thành công!")
        } catch {
            HapticTap.warning()
            showError(error.localizedDescription)
        }
    }

    private func runFormatConversion() async {
        guard let src = convertSourceURL else { return }
        isProcessing = true
        progressValue = 0.08
        errorText = nil
        statusText = nil
        defer { isProcessing = false }

        let name = convertOutputName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Meine_Converted"
            : convertOutputName

        do {
            let out: URL
            switch mediaCategory {
            case .audio:
                out = try await OfflineAudioProcessor.convertAudio(
                    inputURL: src,
                    targetFormat: targetAudioFormat,
                    outputName: name,
                    progress: { p in Task { @MainActor in progressValue = p } }
                )
            case .video:
                out = try await OfflineAudioProcessor.convertVideo(
                    inputURL: src,
                    targetFormat: targetVideoFormat,
                    outputName: name,
                    progress: { p in Task { @MainActor in progressValue = p } }
                )
            case .image:
                progressValue = 0.45
                out = try await OfflineAudioProcessor.convertImage(
                    inputURL: src,
                    targetFormat: targetImageFormat,
                    quality: imageQuality,
                    outputName: name
                )
                progressValue = 1.0
            }
            exportedURL = out
            exportedSizeBytes = fileSize(of: out)
            HapticTap.success()
            showStatus("Chuyển đổi hoàn tất: \(out.lastPathComponent)")
        } catch {
            HapticTap.warning()
            showError(error.localizedDescription)
        }
    }

    // MARK: - UI Helpers

    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
        )
    }

    private func formatOptionButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 40)
                .padding(.horizontal, 8)
                .background(
                    selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1.1 : 0.65)
                )
        }
        .buttonStyle(.plain)
    }

    private func quickChip(_ title: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    active ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                    in: Capsule(style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    private func statBadge(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(app.theme.filledAccentColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
    }

    private func bannerView(text: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? app.theme.warningColor : app.theme.successColor)
            Text(text)
                .font(.caption.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    statusText = nil
                    errorText = nil
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            (isError ? app.theme.warningColor : app.theme.successColor).opacity(0.14),
            in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
        )
    }

    private func pickerContentTypes(for category: FormatMediaCategory) -> [UTType] {
        switch category {
        case .audio: return [.audio, .movie, .mpeg4Audio, .mp3, .wav, .item]
        case .video: return [.movie, .mpeg4Movie, .quickTimeMovie, .item]
        case .image: return [.image, .jpeg, .png, .heic, .tiff, .webP, .item]
        }
    }

    private func showStatus(_ msg: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            errorText = nil
            statusText = msg
        }
    }

    private func showError(_ msg: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            statusText = nil
            errorText = msg
        }
    }

    private func formatPreciseTime(_ seconds: Double) -> String {
        let s = max(0, seconds)
        let mins = Int(s) / 60
        let secs = Int(s) % 60
        let tenth = Int((s - floor(s)) * 10)
        return String(format: "%d:%02d.%d", mins, secs, tenth)
    }

    private func fileSize(of url: URL) -> Int64 {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let val = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return Int64(max(0, val))
    }

    private func formatByteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
