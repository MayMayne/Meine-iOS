import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Studio Models & Zero-Click Offline Processing Engine

struct AudioClipSegment: Identifiable, Hashable, Sendable {
    let id = UUID()
    var title: String
    var fileURL: URL
    var startSeconds: Double
    var endSeconds: Double
    var totalDuration: Double

    var clipDuration: Double { max(0.2, endSeconds - startSeconds) }
}

/// Seamless continuous fractional-phase linear resampler for AVAudioFile (zero chunk-boundary clicks or EOF pops!).
private final class SeamlessPCMReader {
    private let file: AVAudioFile
    private let endFrame: AVAudioFramePosition
    private let loop: Bool
    private let chunkCapacity: AVAudioFrameCount = 8192
    private let buffer: AVAudioPCMBuffer
    private var bufL: [Float] = []
    private var bufR: [Float] = []
    private var cursor: Double = 0
    private(set) var finished: Bool = false

    init(file: AVAudioFile, startFrame: AVAudioFramePosition, endFrame: AVAudioFramePosition, loop: Bool) throws {
        self.file = file
        self.endFrame = min(file.length, max(startFrame + 1, endFrame))
        self.loop = loop
        guard let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkCapacity) else {
            throw NSError(domain: "MeineStudio", code: 10, userInfo: [NSLocalizedDescriptionKey: "Không cấp phát được bộ đệm đọc PCM"])
        }
        self.buffer = pcm
        self.file.framePosition = min(max(0, startFrame), max(0, file.length - 1))
        self.bufL.reserveCapacity(Int(chunkCapacity) + 4)
        self.bufR.reserveCapacity(Int(chunkCapacity) + 4)
        refillIfNeeded()
    }

    /// Reads the next linearly interpolated stereo sample and advances fractional cursor by `step`.
    @inline(__always)
    func nextSample(step: Double) -> (Float, Float)? {
        if finished { return nil }
        if Int(cursor) + 1 >= bufL.count {
            refillIfNeeded()
            if finished || bufL.isEmpty { return nil }
        }
        let i0 = min(Int(cursor), bufL.count - 1)
        let i1 = min(i0 + 1, bufL.count - 1)
        let frac = Float(max(0, cursor - Double(i0)))
        let l = bufL[i0] * (1.0 - frac) + bufL[i1] * frac
        let r = bufR[i0] * (1.0 - frac) + bufR[i1] * frac
        cursor += step
        return (l, r)
    }

    private func refillIfNeeded() {
        while Int(cursor) + 1 >= bufL.count {
            // Preserve the last tail sample(s) so interpolation across chunk boundaries is 100% seamless!
            let dropCount = min(Int(cursor), max(0, bufL.count - 1))
            if dropCount > 0 {
                bufL.removeFirst(dropCount)
                bufR.removeFirst(dropCount)
                cursor -= Double(dropCount)
            }

            if file.framePosition >= endFrame {
                if loop && file.length > 0 {
                    file.framePosition = 0
                } else {
                    if Int(cursor) >= bufL.count { finished = true }
                    return
                }
            }

            let remain = endFrame - file.framePosition
            let toRead = AVAudioFrameCount(min(AVAudioFramePosition(chunkCapacity), max(1, remain)))
            buffer.frameLength = 0
            do {
                try file.read(into: buffer, frameCount: toRead)
            } catch {
                finished = true
                return
            }
            let count = Int(buffer.frameLength)
            guard count > 0, let ch = buffer.floatChannelData else {
                if loop && file.length > 0 {
                    file.framePosition = 0
                    continue
                }
                finished = true
                return
            }
            let srcL = ch[0]
            let srcR = buffer.format.channelCount > 1 ? ch[1] : ch[0]
            for i in 0..<count {
                bufL.append(srcL[i])
                bufR.append(srcR[i])
            }
        }
    }
}

enum AudioStudioEngine {
    static func studioExportsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine/StudioExports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Reads real RMS peak buckets from an audio file to draw an accurate interactive waveform.
    static func extractWaveform(url: URL, bucketCount: Int = 64) async -> [Float] {
        await Task.detached(priority: .utility) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let file = try? AVAudioFile(forReading: url), file.length > 0 else {
                return Array(repeating: 0.25, count: bucketCount)
            }
            let total = file.length
            let count = max(16, bucketCount)
            let framesPerBucket = max(AVAudioFramePosition(1), total / AVAudioFramePosition(count))
            let sampleChunk: AVAudioFrameCount = 512
            guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: sampleChunk) else {
                return Array(repeating: 0.25, count: count)
            }
            var peaks = [Float](repeating: 0.08, count: count)
            var maxPeak: Float = 0.001

            for b in 0..<count {
                let pos = min(AVAudioFramePosition(b) * framesPerBucket, max(0, total - 1))
                file.framePosition = pos
                buf.frameLength = 0
                let toRead = AVAudioFrameCount(min(AVAudioFramePosition(sampleChunk), total - pos))
                if toRead > 0, (try? file.read(into: buf, frameCount: toRead)) != nil,
                   let ch = buf.floatChannelData, buf.frameLength > 0 {
                    let len = Int(buf.frameLength)
                    let ptr = ch[0]
                    var sumSq: Float = 0
                    for i in 0..<len {
                        let s = ptr[i]
                        sumSq += s * s
                    }
                    let rms = sqrt(sumSq / Float(max(1, len)))
                    peaks[b] = rms
                    if rms > maxPeak { maxPeak = rms }
                }
            }
            return peaks.map { min(1.0, max(0.08, ($0 / maxPeak))) }
        }.value
    }

    static func probeDuration(url: URL) async -> Double {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        if let dur = try? await asset.load(.duration), dur.seconds.isFinite, dur.seconds > 0 {
            return dur.seconds
        }
        if let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 {
            return Double(file.length) / file.processingFormat.sampleRate
        }
        return 0
    }

    /// Exports 1 trimmed clip or multiple spliced clips with smooth linear crossfade volume ramps to a real `.m4a` file.
    static func exportSplicedTrack(
        clips: [AudioClipSegment],
        crossfadeSeconds: Double,
        outputTitle: String
    ) async throws -> URL {
        guard !clips.isEmpty else {
            throw NSError(domain: "MeineStudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "Chưa có đoạn nhạc nào để xuất"])
        }

        let accessedURLs: [URL] = clips.map(\.fileURL).filter { $0.startAccessingSecurityScopedResource() }
        defer {
            for u in accessedURLs { u.stopAccessingSecurityScopedResource() }
        }

        let composition = AVMutableComposition()
        guard let trackA = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
              let trackB = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "MeineStudio", code: 2, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được track ghép âm thanh"])
        }

        let paramsA = AVMutableAudioMixInputParameters(track: trackA)
        let paramsB = AVMutableAudioMixInputParameters(track: trackB)
        var cursor = CMTime.zero
        let requestedFade = max(0, min(crossfadeSeconds, 5.0))
        var insertedCount = 0

        for clip in clips {
            let asset = AVURLAsset(url: clip.fileURL)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            guard let sourceTrack = tracks.first else { continue }
            let assetDur = try await asset.load(.duration)
            let totalSec = assetDur.seconds.isFinite && assetDur.seconds > 0 ? assetDur.seconds : clip.totalDuration
            guard totalSec > 0.1 else { continue }

            let startSec = min(max(0, clip.startSeconds), max(0, totalSec - 0.1))
            let endSec = min(max(startSec + 0.1, clip.endSeconds), totalSec)
            let segDurationSec = max(0.1, endSec - startSec)

            let startTime = CMTime(seconds: startSec, preferredTimescale: 600)
            let segDur = CMTime(seconds: segDurationSec, preferredTimescale: 600)
            let sourceRange = CMTimeRange(start: startTime, duration: segDur)

            let useTrackA = (insertedCount % 2 == 0)
            let targetTrack = useTrackA ? trackA : trackB
            let targetParams = useTrackA ? paramsA : paramsB
            let prevParams = useTrackA ? paramsB : paramsA

            let effectiveFade = insertedCount > 0 ? min(requestedFade, segDurationSec * 0.45, cursor.seconds * 0.45) : 0
            let insertAt = effectiveFade > 0.05
                ? CMTimeSubtract(cursor, CMTime(seconds: effectiveFade, preferredTimescale: 600))
                : cursor

            try targetTrack.insertTimeRange(sourceRange, of: sourceTrack, at: insertAt)

            if effectiveFade > 0.05 {
                let fadeRange = CMTimeRange(start: insertAt, duration: CMTime(seconds: effectiveFade, preferredTimescale: 600))
                prevParams.setVolumeRamp(fromStartVolume: 1.0, toEndVolume: 0.0, timeRange: fadeRange)
                targetParams.setVolumeRamp(fromStartVolume: 0.0, toEndVolume: 1.0, timeRange: fadeRange)
            } else {
                targetParams.setVolume(1.0, at: insertAt)
            }
            cursor = CMTimeAdd(insertAt, segDur)
            insertedCount += 1
        }

        guard insertedCount > 0 else {
            throw NSError(domain: "MeineStudio", code: 7, userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy track âm thanh hợp lệ trong các đoạn đã chọn"])
        }

        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [paramsA, paramsB]

        let destURL = makeOutputURL(title: outputTitle, ext: "m4a")
        try? FileManager.default.removeItem(at: destURL)

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "MeineStudio", code: 3, userInfo: [NSLocalizedDescriptionKey: "Thiết bị không hỗ trợ xuất M4A"])
        }
        exporter.audioMix = audioMix
        try await exporter.compatExport(to: destURL, as: .m4a)
        return destURL
    }

    /// Renders a custom live mix (Deck A + optional Deck B + Procedural Beat Layer + Full DSP FX + Varispeed) offline to `.m4a`
    /// using continuous fractional-phase resampling (zero chunk-boundary clicks or Deck B pops!).
    static func exportCustomMix(
        deckAURL: URL,
        deckBURL: URL?,
        deckAGain: Float,
        deckBGain: Float,
        deckBOffset: Double,
        speedRate: Float,
        dspParams: AudioDSPParameters,
        trimStart: Double,
        trimEnd: Double,
        outputTitle: String
    ) async throws -> URL {
        let tempCAF = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-mix-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: tempCAF) }

        try await Task.detached(priority: .userInitiated) {
            let accA = deckAURL.startAccessingSecurityScopedResource()
            let accB = deckBURL?.startAccessingSecurityScopedResource() ?? false
            defer {
                if accA { deckAURL.stopAccessingSecurityScopedResource() }
                if accB, let deckBURL { deckBURL.stopAccessingSecurityScopedResource() }
            }

            let fileA = try AVAudioFile(forReading: deckAURL)
            let sr = max(8000, fileA.processingFormat.sampleRate)
            let totalSec = Double(fileA.length) / sr
            let startSec = min(max(0, trimStart), max(0, totalSec - 0.2))
            let endSec = min(max(startSec + 0.2, trimEnd), totalSec)
            let startFrame = AVAudioFramePosition(startSec * sr)
            let endFrame = min(fileA.length, AVAudioFramePosition(endSec * sr))
            let readerA = try SeamlessPCMReader(file: fileA, startFrame: startFrame, endFrame: endFrame, loop: false)

            let rate = Double(min(max(speedRate, 0.55), 1.65))
            var readerB: SeamlessPCMReader? = nil
            var stepB: Double = rate
            if let deckBURL, deckBGain > 0.005, let fileB = try? AVAudioFile(forReading: deckBURL), fileB.length > 0 {
                let bStart = AVAudioFramePosition(max(0, deckBOffset) * fileB.processingFormat.sampleRate) % fileB.length
                readerB = try? SeamlessPCMReader(file: fileB, startFrame: max(0, bStart), endFrame: fileB.length, loop: true)
                stepB = (fileB.processingFormat.sampleRate / sr) * rate
            }

            guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else {
                throw NSError(domain: "MeineStudio", code: 4, userInfo: [NSLocalizedDescriptionKey: "Lỗi định dạng âm thanh đầu ra"])
            }
            let outFile = try AVAudioFile(forWriting: tempCAF, settings: stereoFormat.settings)

            let processor = MeineAudioDSPProcessor()
            var offlineParams = dspParams
            offlineParams.outputGain = 1.0
            processor.updateParameters(offlineParams)

            let chunkSize = 4096
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: stereoFormat, frameCapacity: AVAudioFrameCount(chunkSize)),
                  let outCh = outBuf.floatChannelData else {
                throw NSError(domain: "MeineStudio", code: 5, userInfo: [NSLocalizedDescriptionKey: "Không cấp phát được bộ đệm xuất"])
            }
            let dstL = outCh[0]
            let dstR = outCh[1]

            while !readerA.finished {
                var produced = 0
                for i in 0..<chunkSize {
                    guard let (aL, aR) = readerA.nextSample(step: rate) else { break }
                    var l = aL * deckAGain
                    var r = aR * deckAGain
                    if let rb = readerB, let (bL, bR) = rb.nextSample(step: stepB) {
                        l += bL * deckBGain
                        r += bR * deckBGain
                    }
                    dstL[i] = l
                    dstR[i] = r
                    produced += 1
                }
                guard produced > 0 else { break }
                outBuf.frameLength = AVAudioFrameCount(produced)
                processor.processStereo(left: dstL, right: dstR, frameCount: produced, sampleRate: sr)
                try outFile.write(from: outBuf)
            }
        }.value

        let destURL = makeOutputURL(title: outputTitle, ext: "m4a")
        try? FileManager.default.removeItem(at: destURL)
        let cafAsset = AVURLAsset(url: tempCAF)
        guard let exporter = AVAssetExportSession(asset: cafAsset, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "MeineStudio", code: 6, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được bộ nén M4A"])
        }
        try await exporter.compatExport(to: destURL, as: .m4a)
        return destURL
    }

    private static func makeOutputURL(title: String, ext: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let clean = title.unicodeScalars.filter { allowed.contains($0) }
        let slug = String(String.UnicodeScalarView(clean))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
        let safe = slug.isEmpty ? "Meine_Mix" : String(slug.prefix(40))
        let stamp = Int(Date().timeIntervalSince1970)
        return studioExportsDirectory().appendingPathComponent("\(safe)_\(stamp).\(ext)")
    }
}

// MARK: - Interactive Cut, Splice & DJ Mix Studio Sheet (Single Unified .sheet(item:), Zero Collisions!)

struct AudioMixStudioSheet: View {
    var currentTrack: CatalogItem
    var engine: AudioPlaybackEngine
    @Binding var spatialMode: SpatialAudioMode
    @Binding var speedPreset: AudioSpeedPreset
    @Binding var vibeMode: AudioVibeMode
    @Binding var ambientLayer: AmbientBeatLayer
    @Binding var ambientLevel: Float
    @Binding var bassBoost: Float
    var bands: [Float]
    var onApplyLiveDSP: () -> Void

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    enum StudioTab: String, CaseIterable, Identifiable {
        case cutSplice = "Cắt & Ghép"
        case liveMix = "Mix DJ"
        var id: String { rawValue }
    }

    enum ActiveSubSheet: Identifiable {
        case addClipFile
        case addClipLibrary
        case deckBFile
        case deckBLibrary
        case shareExport(URL)

        var id: String {
            switch self {
            case .addClipFile: return "addClipFile"
            case .addClipLibrary: return "addClipLibrary"
            case .deckBFile: return "deckBFile"
            case .deckBLibrary: return "deckBLibrary"
            case .shareExport(let u): return "share:\(u.lastPathComponent)"
            }
        }
    }

    @State private var activeTab: StudioTab = .cutSplice
    @State private var activeSubSheet: ActiveSubSheet?
    @State private var localTrackURL: URL?
    @State private var loadingLocal = true
    @State private var loadErrorMessage: String?
    @State private var waveform: [Float] = Array(repeating: 0.25, count: 64)
    @State private var trackDuration: Double = 30

    // Cut & Splice state
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 30
    @State private var loopPreviewActive = false
    @State private var clips: [AudioClipSegment] = []
    @State private var spliceCrossfade: Double = 1.5
    @State private var outputName: String = ""

    // Live DJ Mix state (synchronized with engine on appear so Deck B persists across reopens)
    @State private var deckBURL: URL?
    @State private var deckBTitle: String = "Chưa chọn bài phụ"
    @State private var deckAGain: Float = 1.0
    @State private var deckBGain: Float = 0.65
    @State private var crossfader: Double = 0.35
    @State private var deckBOffset: Double = 0
    @State private var customRate: Double = 1.0
    @State private var customReverb: Double = 0.0

    // Export state
    @State private var exporting = false
    @State private var exportedURL: URL?
    @State private var statusBanner: String?

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SheetFeedbackBanner()

                    Picker("Chế độ Studio", selection: $activeTab) {
                        ForEach(StudioTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    if let statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(app.theme.successColor)
                            Text(statusBanner)
                                .font(.caption.weight(.medium))
                            Spacer(minLength: 4)
                            Button {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    self.statusBanner = nil
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Đóng thông báo")
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, 2)
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(app.theme.successColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    }

                    if loadingLocal {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Đang chuẩn bị bản nhạc…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
                    } else if let errMsg = loadErrorMessage, localTrackURL == nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(errMsg, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(app.theme.warningColor)
                            Button {
                                Task { await prepareLocalAudio() }
                            } label: {
                                Label("Thử tải lại", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(MeineButtonStyle(.primary))
                        }
                        .padding(16)
                        .background(app.theme.warningColor.opacity(0.12), in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
                    } else if activeTab == .cutSplice {
                        cutAndSpliceSection
                    } else {
                        liveDJMixSection
                    }
                }
                .padding(20)
            }
            .navigationTitle("Phòng thu Mix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        engine.setLoopRegion(start: 0, end: 0, enabled: false)
                        dismiss()
                    }
                }
            }
            .sheet(item: $activeSubSheet) { sheet in
                switch sheet {
                case .addClipFile:
                    DocumentPicker(contentTypes: [.audio, .data, .item]) { url in
                        Task { await appendExternalClip(url: url) }
                    }
                case .addClipLibrary:
                    LibraryMusicPickerSheet(title: "Thêm bài vào chuỗi ghép") { chosen in
                        Task { await appendLibraryClip(chosen) }
                    }
                case .deckBFile:
                    DocumentPicker(contentTypes: [.audio, .data, .item]) { url in
                        deckBURL = url
                        deckBTitle = url.deletingPathExtension().lastPathComponent
                        applyLiveDeckB()
                    }
                case .deckBLibrary:
                    LibraryMusicPickerSheet(title: "Chọn bài phụ") { chosen in
                        Task { await attachLibraryDeckB(chosen) }
                    }
                case .shareExport(let url):
                    ShareSheet(items: [url])
                }
            }
        }
        .compatPresentationDetents([.large])
        .task { await prepareLocalAudio() }
        .task(id: statusBanner) {
            guard statusBanner != nil else { return }
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                statusBanner = nil
            }
        }
        .onDisappear {
            engine.setLoopRegion(start: 0, end: 0, enabled: false)
        }
    }

    // MARK: - Tab 1: Cut & Splice

    private var cutAndSpliceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(currentTrack.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text("\(TimeCodes.format(trimEnd - trimStart))")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(app.theme.chipUnselectedFill, in: Capsule())
                }

                waveformCanvas
                    .frame(height: 82)
                    .padding(.vertical, 6)

                HStack {
                    Text("Bắt đầu: \(formatPrecise(trimStart))")
                        .font(.caption.monospacedDigit())
                    Spacer()
                    Text("Kết thúc: \(formatPrecise(trimEnd))")
                        .font(.caption.monospacedDigit())
                }
                .foregroundStyle(.secondary)

                VStack(spacing: 8) {
                    Slider(
                        value: Binding(
                            get: { trimStart },
                            set: { trimStart = min($0, max(0, trimEnd - 0.5)) }
                        ),
                        in: 0...max(trackDuration, 1),
                        onEditingChanged: { editing in
                            if !editing && loopPreviewActive { syncLoopPreview() }
                        }
                    )
                    .tint(app.theme.filledAccentColor)

                    Slider(
                        value: Binding(
                            get: { trimEnd },
                            set: { trimEnd = max($0, min(trackDuration, trimStart + 0.5)) }
                        ),
                        in: 0...max(trackDuration, 1),
                        onEditingChanged: { editing in
                            if !editing && loopPreviewActive { syncLoopPreview() }
                        }
                    )
                    .tint(app.theme.warningColor)
                }

                HStack(spacing: 8) {
                    quickTrimChip("30s đầu") {
                        trimStart = 0
                        trimEnd = min(trackDuration, 30)
                        if loopPreviewActive { syncLoopPreview() }
                    }
                    quickTrimChip("Điệp khúc") {
                        trimStart = trackDuration * 0.30
                        trimEnd = min(trackDuration, trackDuration * 0.65)
                        if loopPreviewActive { syncLoopPreview() }
                    }
                    quickTrimChip("Toàn bài") {
                        trimStart = 0
                        trimEnd = trackDuration
                        if loopPreviewActive { syncLoopPreview() }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        HapticTap.selection()
                        loopPreviewActive.toggle()
                        syncLoopPreview()
                    } label: {
                        Label(
                            loopPreviewActive ? "Dừng" : "Nghe lặp",
                            systemImage: loopPreviewActive ? "stop.circle.fill" : "repeat.circle.fill"
                        )
                    }
                    .buttonStyle(MeineButtonStyle(.primary, compact: true, fill: loopPreviewActive ? app.theme.warningColor : nil, ink: loopPreviewActive ? app.theme.warningInkColor : nil))

                    Button {
                        HapticTap.light()
                        if let url = localTrackURL {
                            let seg = AudioClipSegment(
                                title: "\(currentTrack.title) (\(TimeCodes.format(trimStart))–\(TimeCodes.format(trimEnd)))",
                                fileURL: url,
                                startSeconds: trimStart,
                                endSeconds: trimEnd,
                                totalDuration: trackDuration
                            )
                            clips.append(seg)
                            statusBanner = "Đã thêm đoạn cắt (\(clips.count) đoạn)"
                        }
                    } label: {
                        Label("Thêm đoạn", systemImage: "plus.rectangle.on.rectangle")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                }
            }
            .padding(16)
            .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Chuỗi ghép (\(clips.count))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Menu {
                        Button {
                            activeSubSheet = .addClipLibrary
                        } label: {
                            Label("Chọn từ Thư viện nhạc", systemImage: "music.note.list")
                        }
                        Button {
                            activeSubSheet = .addClipFile
                        } label: {
                            Label("Nhập tệp âm thanh", systemImage: "folder")
                        }
                    } label: {
                        Label("Thêm bài", systemImage: "plus.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                            )
                    }
                }

                if !clips.isEmpty {
                    ForEach(Array(clips.enumerated()), id: \.element.id) { idx, seg in
                        HStack(spacing: 10) {
                            Text("\(idx + 1)")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(width: 24, height: 24)
                                .background(app.theme.chipUnselectedFill, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(seg.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text(TimeCodes.format(seg.clipDuration))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                clips.removeAll { $0.id == seg.id }
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Xoá đoạn \(seg.title)")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    }

                    HStack {
                        Text("Chuyển đoạn")
                            .font(.caption)
                        Spacer()
                        Text(String(format: "%.1fs", spliceCrossfade))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $spliceCrossfade, in: 0...5, step: 0.5)
                        .tint(app.theme.filledAccentColor)
                }

                TextField("Tên bản xuất", text: $outputName)
                    .textFieldStyle(.roundedBorder)

                exportActionRow(isMixMode: false)
            }
            .padding(16)
            .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )
        }
    }

    // MARK: - Tab 2: Live DJ & Beat Mix Studio

    private var liveDJMixSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Hiệu ứng")
                    .font(.subheadline.weight(.semibold))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                    ForEach(AudioVibeMode.allCases) { mode in
                        let selected = vibeMode == mode
                        Button {
                            HapticTap.selection()
                            let wasLofi = (vibeMode == .lofi)
                            vibeMode = mode
                            if mode == .lofi && abs(customRate - 1.0) < 0.02 {
                                customRate = 0.93
                                engine.setCustomVarispeedRate(Float(customRate))
                            } else if wasLofi && mode != .lofi && abs(customRate - 0.93) < 0.02 {
                                customRate = Double(speedPreset.varispeedRate)
                                engine.clearCustomVarispeedOverride()
                            }
                            onApplyLiveDSP()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mode.symbol).font(.caption)
                                Text(mode.title).font(.caption.weight(selected ? .semibold : .medium)).lineLimit(1)
                            }
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 8)
                            .background(
                                selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1 : 0.65)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )

            VStack(alignment: .leading, spacing: 10) {
                Text("Nhịp nền")
                    .font(.subheadline.weight(.semibold))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], spacing: 8) {
                    ForEach(AmbientBeatLayer.allCases) { layer in
                        let selected = ambientLayer == layer
                        Button {
                            HapticTap.selection()
                            ambientLayer = layer
                            onApplyLiveDSP()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: layer.symbol).font(.caption)
                                Text(layer.title).font(.caption.weight(selected ? .semibold : .medium)).lineLimit(1)
                            }
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 10)
                            .background(
                                selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1 : 0.65)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if ambientLayer != .none {
                    HStack {
                        Text("Âm lượng nhịp nền")
                            .font(.caption)
                        Spacer()
                        Text("\(Int(ambientLevel * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(ambientLevel) },
                            set: {
                                ambientLevel = Float($0)
                                onApplyLiveDSP()
                            }
                        ),
                        in: 0.05...0.95
                    )
                    .tint(app.theme.filledAccentColor)
                }
            }
            .padding(16)
            .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Trộn 2 bài")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if deckBURL != nil {
                        Button("Bỏ bài phụ", role: .destructive) {
                            deckBURL = nil
                            deckBTitle = "Chưa chọn bài phụ"
                            applyLiveDeckB()
                        }
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Bài chính")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Text(currentTrack.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                    )

                    Menu {
                        Button {
                            activeSubSheet = .deckBLibrary
                        } label: {
                            Label("Chọn từ Thư viện nhạc", systemImage: "music.note.list")
                        }
                        Button {
                            activeSubSheet = .deckBFile
                        } label: {
                            Label("Chọn từ ứng dụng Tệp", systemImage: "folder")
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Bài phụ")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.warningColor)
                            Text(deckBTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                        .background(app.theme.warningColor.opacity(0.12), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                .strokeBorder(app.theme.warningColor.opacity(0.28), lineWidth: 0.65)
                        )
                    }
                }

                if deckBURL != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Cân bằng trộn")
                                .font(.caption)
                            Spacer()
                            Text("\(Int(deckAGain * 100))% · \(Int(deckBGain * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $crossfader, in: 0...1)
                            .tint(app.theme.warningColor)
                            .compatOnChange(of: crossfader) { _, v in
                                deckAGain = Float(min(1.0, (1.0 - v) * 1.45))
                                deckBGain = Float(min(1.0, v * 1.45))
                                engine.updateDeckMixGains(gainA: deckAGain, gainB: deckBGain)
                            }
                    }
                }

                Divider()

                HStack {
                    Text("Tốc độ & Cao độ")
                        .font(.caption)
                    Spacer()
                    Text(String(format: "%.2fx", customRate))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                Slider(value: $customRate, in: 0.70...1.40, step: 0.01)
                    .tint(app.theme.filledAccentColor)
                    .compatOnChange(of: customRate) { _, val in
                        engine.setCustomVarispeedRate(Float(val))
                    }

                HStack {
                    Text("Độ vang")
                        .font(.caption)
                    Spacer()
                    Text("\(Int(customReverb * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $customReverb, in: 0...0.75, step: 0.02)
                    .tint(app.theme.filledAccentColor)
                    .compatOnChange(of: customReverb) { _, val in
                        engine.setCustomReverbMix(Float(val))
                    }

                HStack {
                    Text("Tăng Bass")
                        .font(.caption)
                    Spacer()
                    Text("+\(Int(bassBoost)) dB")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(bassBoost) },
                        set: {
                            bassBoost = Float($0)
                            app.audioBassBoost = bassBoost
                            onApplyLiveDSP()
                        }
                    ),
                    in: 0...12,
                    step: 0.5
                )
                .tint(app.theme.filledAccentColor)

                TextField("Tên bản Mix", text: $outputName)
                    .textFieldStyle(.roundedBorder)

                exportActionRow(isMixMode: true)
            }
            .padding(16)
            .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )
        }
    }

    private var waveformCanvas: some View {
        let dur = max(trackDuration, 0.1)
        let startFrac = trimStart / dur
        let endFrac = trimEnd / dur
        let bars = waveform
        let activeColor = app.theme.filledAccentColor
        let inactiveColor = Color.secondary.opacity(0.28)

        return GeometryReader { geo in
            let w = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                Canvas { context, size in
                    let count = max(1, bars.count)
                    let spacing: CGFloat = 2
                    let barW = max(1.5, (size.width - CGFloat(count - 1) * spacing) / CGFloat(count))
                    let midY = size.height * 0.5
                    for idx in 0..<count {
                        let frac = Double(idx) / Double(max(1, count - 1))
                        let inRange = frac >= startFrac && frac <= endFrac
                        let h = max(8, min(size.height, CGFloat(bars[idx]) * size.height))
                        let x = CGFloat(idx) * (barW + spacing)
                        let rect = CGRect(x: x, y: midY - h * 0.5, width: barW, height: h)
                        let path = Path(roundedRect: rect, cornerRadius: barW * 0.5)
                        context.fill(path, with: .color(inRange ? activeColor : inactiveColor))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(activeColor, lineWidth: 2)
                    .background(activeColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .frame(width: max(8, w * CGFloat(endFrac - startFrac)), height: geo.size.height)
                    .offset(x: w * CGFloat(startFrac))
            }
        }
    }

    private func quickTrimChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(app.theme.inkColor)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    app.theme.chipUnselectedFill,
                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                )
        }
        .buttonStyle(.plain)
    }

    private func exportActionRow(isMixMode: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                Task { await runExport(isMixMode: isMixMode) }
            } label: {
                HStack(spacing: 8) {
                    if exporting {
                        ProgressView().controlSize(.small).tint(app.theme.filledAccentInkColor)
                    } else {
                        Image(systemName: "waveform.badge.plus")
                    }
                    Text(exporting ? "Đang xuất…" : (isMixMode ? "Xuất Mix .m4a" : "Xuất .m4a"))
                }
            }
            .buttonStyle(MeineButtonStyle(.primary))
            .disabled(exporting || localTrackURL == nil)

            if let exportedURL {
                Button {
                    activeSubSheet = .shareExport(exportedURL)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false))
                .accessibilityLabel("Chia sẻ tệp vừa xuất")
            }
        }
    }

    // MARK: - Actions

    private func prepareLocalAudio() async {
        loadingLocal = true
        loadErrorMessage = nil
        outputName = "\(currentTrack.title) (\(activeTab == .liveMix ? "Mix" : "Cut"))"
        customRate = Double(engine.effectiveVarispeedRate)
        customReverb = Double(engine.effectiveReverbMix)
        if let activeB = engine.activeDeckBURL {
            deckBURL = activeB
            deckBTitle = engine.activeDeckBTitle ?? activeB.deletingPathExtension().lastPathComponent
        }

        let resolved: URL?
        if let raw = currentTrack.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
            resolved = url
        } else if let cached = await AudioStreamCache.shared.cachedURL(for: currentTrack) {
            resolved = cached
        } else {
            resolved = await AudioStreamCache.shared.cacheInBackground(
                item: currentTrack,
                sourceIDKey: app.activeAudioSourceID?.rawValue
            )
        }

        localTrackURL = resolved
        if let resolved {
            let dur = await AudioStudioEngine.probeDuration(url: resolved)
            trackDuration = max(dur, engine.duration, 1)
            trimStart = 0
            trimEnd = trackDuration
            waveform = await AudioStudioEngine.extractWaveform(url: resolved, bucketCount: 64)
            await engine.ensureLocalStudioEngine(localURL: resolved, originalItem: currentTrack)
        } else {
            loadErrorMessage = "Không tải được tệp âm thanh."
        }
        loadingLocal = false
    }

    private func syncLoopPreview() {
        engine.setLoopRegion(start: trimStart, end: trimEnd, enabled: loopPreviewActive)
        if loopPreviewActive {
            engine.seek(to: trimStart)
            if !engine.playing { engine.resume() }
        }
    }

    private func applyLiveDeckB() {
        engine.configureDeckB(
            url: deckBURL,
            title: deckBURL == nil ? nil : deckBTitle,
            gainA: deckBURL == nil ? 1.0 : deckAGain,
            gainB: deckBURL == nil ? 0 : deckBGain,
            offsetSeconds: deckBOffset
        )
    }

    private func appendExternalClip(url: URL) async {
        let dur = await AudioStudioEngine.probeDuration(url: url)
        let safeDur = max(1, dur)
        clips.append(AudioClipSegment(
            title: url.deletingPathExtension().lastPathComponent,
            fileURL: url,
            startSeconds: 0,
            endSeconds: safeDur,
            totalDuration: safeDur
        ))
        statusBanner = "Đã thêm '\(url.deletingPathExtension().lastPathComponent)' vào chuỗi ghép"
    }

    private func appendLibraryClip(_ item: CatalogItem) async {
        guard let url = await resolvePlayableLocalURL(for: item) else {
            app.showError("Không tải được tệp của bài '\(item.title)'")
            return
        }
        let dur = await AudioStudioEngine.probeDuration(url: url)
        let safeDur = max(1, dur)
        clips.append(AudioClipSegment(
            title: item.title,
            fileURL: url,
            startSeconds: 0,
            endSeconds: safeDur,
            totalDuration: safeDur
        ))
        statusBanner = "Đã thêm '\(item.title)' vào chuỗi ghép"
    }

    private func attachLibraryDeckB(_ item: CatalogItem) async {
        guard let url = await resolvePlayableLocalURL(for: item) else {
            app.showError("Không tải được tệp của bài '\(item.title)'")
            return
        }
        deckBURL = url
        deckBTitle = item.title
        applyLiveDeckB()
        statusBanner = "Deck B đang phát trộn: \(item.title)"
    }

    private func resolvePlayableLocalURL(for item: CatalogItem) async -> URL? {
        if let raw = item.streamURL, let u = MediaLocator.url(for: raw), u.isFileURL {
            return u
        }
        if let cached = await AudioStreamCache.shared.cachedURL(for: item) {
            return cached
        }
        let matchedSourceID = app.sources.first(where: { src in
            src.catalog.contains(where: { $0.id == item.id })
        })?.id.rawValue ?? app.activeAudioSourceID?.rawValue
        return await AudioStreamCache.shared.cacheInBackground(item: item, sourceIDKey: matchedSourceID)
    }

    private func runExport(isMixMode: Bool) async {
        guard let localTrackURL else { return }
        exporting = true
        defer { exporting = false }
        let title = outputName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "\(currentTrack.title) (\(isMixMode ? "Mix" : "Cut"))"
            : outputName.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            let outURL: URL
            if isMixMode {
                let dsp = AudioDSPParameters(
                    eqGains: bands,
                    bassBoostDB: bassBoost,
                    spatialMode: spatialMode,
                    vibeMode: vibeMode,
                    reverbMix: Float(customReverb),
                    outputGain: 1.0,
                    ambientLayer: ambientLayer,
                    ambientLevel: ambientLevel,
                    stereoWidth: vibeMode == .remix ? 1.45 : 1.0
                )
                outURL = try await AudioStudioEngine.exportCustomMix(
                    deckAURL: localTrackURL,
                    deckBURL: deckBURL,
                    deckAGain: deckBURL == nil ? 1.0 : deckAGain,
                    deckBGain: deckBURL == nil ? 0 : deckBGain,
                    deckBOffset: deckBOffset,
                    speedRate: Float(customRate),
                    dspParams: dsp,
                    trimStart: trimStart,
                    trimEnd: trimEnd,
                    outputTitle: title
                )
            } else {
                let targetClips: [AudioClipSegment] = clips.isEmpty
                    ? [AudioClipSegment(title: title, fileURL: localTrackURL, startSeconds: trimStart, endSeconds: trimEnd, totalDuration: trackDuration)]
                    : clips
                outURL = try await AudioStudioEngine.exportSplicedTrack(
                    clips: targetClips,
                    crossfadeSeconds: spliceCrossfade,
                    outputTitle: title
                )
            }
            let outDur = await AudioStudioEngine.probeDuration(url: outURL)
            exportedURL = outURL
            app.saveExportedStudioTrack(
                url: outURL,
                title: title,
                artist: currentTrack.artist ?? "Meine Studio",
                coverURL: currentTrack.coverURL,
                duration: outDur
            )
            statusBanner = "Đã lưu '\(title).m4a' vào nguồn Meine Studio!"
            app.showHUD("Đã lưu bản \(isMixMode ? "Mix" : "Cắt/Ghép") vào Meine Studio")
        } catch {
            app.showError("Xuất âm thanh thất bại: \(error.localizedDescription)")
        }
    }

    private func formatPrecise(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let m = Int(clamped) / 60
        let s = Int(clamped) % 60
        let tenth = Int((clamped - floor(clamped)) * 10)
        return String(format: "%d:%02d.%d", m, s, tenth)
    }
}

// MARK: - Library Track Picker for Splice & Deck B

private struct LibraryMusicPickerSheet: View {
    var title: String
    var onPick: (CatalogItem) -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var allMusic: [CatalogItem] {
        let items = app.sources.flatMap { $0.catalog.filter { $0.kind == .music } }
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return items }
        let q = query.lowercased()
        return items.filter {
            $0.title.lowercased().contains(q) || ($0.artist?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        CompatNavigationStack {
            List(allMusic) { track in
                Button {
                    onPick(track)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "music.note")
                            .foregroundStyle(app.theme.filledAccentColor)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(track.artist ?? track.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            .searchable(text: $query, prompt: "Tìm bài hát trong thư viện")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") { dismiss() }
                }
            }
        }
    }
}
