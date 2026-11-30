import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Studio Models & Offline Processing Engine

struct AudioClipSegment: Identifiable, Hashable, Sendable {
    let id = UUID()
    var title: String
    var fileURL: URL
    var startSeconds: Double
    var endSeconds: Double
    var totalDuration: Double

    var clipDuration: Double { max(0.2, endSeconds - startSeconds) }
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

        let composition = AVMutableComposition()
        guard let trackA = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
              let trackB = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "MeineStudio", code: 2, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được track ghép âm thanh"])
        }

        let paramsA = AVMutableAudioMixInputParameters(track: trackA)
        let paramsB = AVMutableAudioMixInputParameters(track: trackB)
        var cursor = CMTime.zero
        let requestedFade = max(0, min(crossfadeSeconds, 5.0))

        for (index, clip) in clips.enumerated() {
            let asset = AVURLAsset(url: clip.fileURL)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            guard let sourceTrack = tracks.first else { continue }
            let assetDur = try await asset.load(.duration)
            let totalSec = assetDur.seconds.isFinite && assetDur.seconds > 0 ? assetDur.seconds : clip.totalDuration

            let startSec = min(max(0, clip.startSeconds), max(0, totalSec - 0.1))
            let endSec = min(max(startSec + 0.1, clip.endSeconds), totalSec)
            let segDurationSec = max(0.1, endSec - startSec)

            let startTime = CMTime(seconds: startSec, preferredTimescale: 600)
            let segDur = CMTime(seconds: segDurationSec, preferredTimescale: 600)
            let sourceRange = CMTimeRange(start: startTime, duration: segDur)

            let useTrackA = (index % 2 == 0)
            let targetTrack = useTrackA ? trackA : trackB
            let targetParams = useTrackA ? paramsA : paramsB
            let prevParams = useTrackA ? paramsB : paramsA

            let effectiveFade = index > 0 ? min(requestedFade, segDurationSec * 0.45, cursor.seconds * 0.45) : 0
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
        }

        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [paramsA, paramsB]

        let destURL = makeOutputURL(title: outputTitle, ext: "m4a")
        try? FileManager.default.removeItem(at: destURL)

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "MeineStudio", code: 3, userInfo: [NSLocalizedDescriptionKey: "Thiết bị không hỗ trợ xuất M4A"])
        }
        exporter.audioMix = audioMix
        try await exporter.export(to: destURL, as: .m4a)
        return destURL
    }

    /// Renders a custom live mix (Deck A + optional Deck B + Procedural Beat Layer + Full DSP FX + Varispeed) offline to `.m4a`.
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
            let fileA = try AVAudioFile(forReading: deckAURL)
            let sr = max(8000, fileA.processingFormat.sampleRate)
            let totalSec = Double(fileA.length) / sr
            let startSec = min(max(0, trimStart), max(0, totalSec - 0.2))
            let endSec = min(max(startSec + 0.2, trimEnd), totalSec)
            let startFrame = AVAudioFramePosition(startSec * sr)
            let endFrame = min(fileA.length, AVAudioFramePosition(endSec * sr))
            let srcFramesTotal = max(AVAudioFramePosition(1), endFrame - startFrame)
            fileA.framePosition = startFrame

            let fileB: AVAudioFile? = deckBURL.flatMap { try? AVAudioFile(forReading: $0) }
            if let fileB, fileB.length > 0 {
                let bStart = AVAudioFramePosition(max(0, deckBOffset) * fileB.processingFormat.sampleRate) % fileB.length
                fileB.framePosition = max(0, bStart)
            }

            guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else {
                throw NSError(domain: "MeineStudio", code: 4, userInfo: [NSLocalizedDescriptionKey: "Lỗi định dạng âm thanh đầu ra"])
            }
            let outFile = try AVAudioFile(forWriting: tempCAF, settings: stereoFormat.settings)

            let processor = MeineAudioDSPProcessor()
            var offlineParams = dspParams
            offlineParams.outputGain = 1.0
            processor.updateParameters(offlineParams)

            let rate = Double(min(max(speedRate, 0.55), 1.65))
            let chunkSize = 4096
            guard let inBufA = AVAudioPCMBuffer(pcmFormat: fileA.processingFormat, frameCapacity: AVAudioFrameCount(chunkSize * 2)),
                  let outBuf = AVAudioPCMBuffer(pcmFormat: stereoFormat, frameCapacity: AVAudioFrameCount(chunkSize)) else {
                throw NSError(domain: "MeineStudio", code: 5, userInfo: [NSLocalizedDescriptionKey: "Không cấp phát được bộ đệm xuất"])
            }

            var renderedSourceFrames: Double = 0
            let maxSourceFrames = Double(srcFramesTotal)

            while renderedSourceFrames < maxSourceFrames {
                let remainingSrc = maxSourceFrames - renderedSourceFrames
                let neededSrcInt = min(Int(ceil(Double(chunkSize) * rate)) + 2, Int(ceil(remainingSrc)))
                guard neededSrcInt > 0 else { break }

                inBufA.frameLength = 0
                let canReadA = min(AVAudioFramePosition(neededSrcInt), fileA.length - fileA.framePosition)
                guard canReadA > 0 else { break }
                try fileA.read(into: inBufA, frameCount: AVAudioFrameCount(canReadA))
                guard let chA = inBufA.floatChannelData, inBufA.frameLength > 0 else { break }

                let readLenA = Int(inBufA.frameLength)
                let srcAL = chA[0]
                let srcAR = inBufA.format.channelCount > 1 ? chA[1] : chA[0]
                let outCount = min(chunkSize, max(1, Int(Double(readLenA) / rate)))
                outBuf.frameLength = AVAudioFrameCount(outCount)
                guard let outCh = outBuf.floatChannelData else { break }
                let dstL = outCh[0]
                let dstR = outCh[1]

                // Linear varispeed resampling of Deck A
                for i in 0..<outCount {
                    let pos = Double(i) * rate
                    let i0 = min(readLenA - 1, Int(pos))
                    let i1 = min(readLenA - 1, i0 + 1)
                    let frac = Float(pos - Double(i0))
                    let sL = srcAL[i0] * (1.0 - frac) + srcAL[i1] * frac
                    let sR = srcAR[i0] * (1.0 - frac) + srcAR[i1] * frac
                    dstL[i] = sL * deckAGain
                    dstR[i] = sR * deckAGain
                }

                // Optional Deck B blend (auto-looped, rate-matched)
                if let fileB, deckBGain > 0.005, fileB.length > 0 {
                    let bRatio = (fileB.processingFormat.sampleRate / sr) * rate
                    let needB = max(1, Int(ceil(Double(outCount) * bRatio)) + 2)
                    if let inBufB = AVAudioPCMBuffer(pcmFormat: fileB.processingFormat, frameCapacity: AVAudioFrameCount(needB)) {
                        if fileB.framePosition >= fileB.length - 1 { fileB.framePosition = 0 }
                        let canReadB = min(AVAudioFramePosition(needB), fileB.length - fileB.framePosition)
                        if canReadB > 0 {
                            try? fileB.read(into: inBufB, frameCount: AVAudioFrameCount(canReadB))
                            if let chB = inBufB.floatChannelData, inBufB.frameLength > 0 {
                                let lenB = Int(inBufB.frameLength)
                                let bL = chB[0]
                                let bR = inBufB.format.channelCount > 1 ? chB[1] : chB[0]
                                for i in 0..<outCount {
                                    let idx = min(lenB - 1, Int(Double(i) * bRatio))
                                    dstL[i] += bL[idx] * deckBGain
                                    dstR[i] += bR[idx] * deckBGain
                                }
                            }
                        }
                    }
                }

                // Run the EXACT real-time DSP kernel (EQ, Bass, 8D, Concert Hall, Lo-Fi/Remix/Drill, Ambient Beat!)
                processor.processStereo(left: dstL, right: dstR, frameCount: outCount, sampleRate: sr)
                try outFile.write(from: outBuf)
                renderedSourceFrames += Double(readLenA)
            }
        }.value

        let destURL = makeOutputURL(title: outputTitle, ext: "m4a")
        try? FileManager.default.removeItem(at: destURL)
        let cafAsset = AVURLAsset(url: tempCAF)
        guard let exporter = AVAssetExportSession(asset: cafAsset, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "MeineStudio", code: 6, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được bộ nén M4A"])
        }
        try await exporter.export(to: destURL, as: .m4a)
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

// MARK: - Interactive Cut, Splice & DJ Mix Studio Sheet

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

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum StudioTab: String, CaseIterable, Identifiable {
        case cutSplice = "Cắt & Ghép"
        case liveMix = "Tự Mix (DJ)"
        var id: String { rawValue }
    }

    @State private var activeTab: StudioTab = .cutSplice
    @State private var localTrackURL: URL?
    @State private var loadingLocal = true
    @State private var waveform: [Float] = Array(repeating: 0.25, count: 64)
    @State private var trackDuration: Double = 30

    // Cut & Splice state
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 30
    @State private var loopPreviewActive = false
    @State private var clips: [AudioClipSegment] = []
    @State private var spliceCrossfade: Double = 1.5
    @State private var outputName: String = ""
    @State private var showAddTrackPicker = false
    @State private var showLibraryPicker = false

    // Live DJ Mix state
    @State private var deckBURL: URL?
    @State private var deckBTitle: String = "Chưa chọn bài Deck B"
    @State private var deckAGain: Float = 1.0
    @State private var deckBGain: Float = 0.65
    @State private var crossfader: Double = 0.35 // 0 = full A, 1 = full B
    @State private var deckBOffset: Double = 0
    @State private var customRate: Double = 1.0
    @State private var customReverb: Double = 0.0
    @State private var showDeckBFilePicker = false
    @State private var showDeckBLibraryPicker = false

    // Export state
    @State private var exporting = false
    @State private var exportedURL: URL?
    @State private var showExportShare = false
    @State private var statusBanner: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("Chế độ Studio", selection: $activeTab) {
                        ForEach(StudioTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    if let statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(statusBanner)
                                .font(.caption.weight(.medium))
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if loadingLocal {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Đang chuẩn bị bản âm thanh cục bộ để cắt ghép & mix…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else if activeTab == .cutSplice {
                        cutAndSpliceSection
                    } else {
                        liveDJMixSection
                    }
                }
                .padding(20)
            }
            .navigationTitle("Phòng thu Cắt & Mix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        engine.setLoopRegion(start: 0, end: 0, enabled: false)
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showAddTrackPicker) {
                DocumentPicker(contentTypes: [.audio, .data, .item]) { url in
                    Task { await appendExternalClip(url: url) }
                }
            }
            .sheet(isPresented: $showDeckBFilePicker) {
                DocumentPicker(contentTypes: [.audio, .data, .item]) { url in
                    deckBURL = url
                    deckBTitle = url.deletingPathExtension().lastPathComponent
                    applyLiveDeckB()
                }
            }
            .sheet(isPresented: $showLibraryPicker) {
                LibraryMusicPickerSheet(title: "Thêm bài vào chuỗi ghép") { chosen in
                    Task { await appendLibraryClip(chosen) }
                }
            }
            .sheet(isPresented: $showDeckBLibraryPicker) {
                LibraryMusicPickerSheet(title: "Chọn bài cho Deck B") { chosen in
                    Task { await attachLibraryDeckB(chosen) }
                }
            }
            .sheet(isPresented: $showExportShare) {
                if let exportedURL {
                    ShareSheet(items: [exportedURL])
                }
            }
        }
        .presentationDetents([.large])
        .task { await prepareLocalAudio() }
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
                        .background(app.theme.primaryColor.opacity(0.16), in: Capsule())
                }

                // Interactive Waveform Preview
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
                            set: { v in
                                trimStart = min(v, max(0, trimEnd - 0.5))
                                if loopPreviewActive { syncLoopPreview() }
                            }
                        ),
                        in: 0...max(trackDuration, 1)
                    )
                    .tint(app.theme.filledAccentColor)

                    Slider(
                        value: Binding(
                            get: { trimEnd },
                            set: { v in
                                trimEnd = max(v, min(trackDuration, trimStart + 0.5))
                                if loopPreviewActive { syncLoopPreview() }
                            }
                        ),
                        in: 0...max(trackDuration, 1)
                    )
                    .tint(.orange)
                }

                // Quick Trim Presets
                HStack(spacing: 8) {
                    quickTrimChip("30s đầu") {
                        trimStart = 0
                        trimEnd = min(trackDuration, 30)
                        if loopPreviewActive { syncLoopPreview() }
                    }
                    quickTrimChip("Điệp khúc giữa") {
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
                            loopPreviewActive ? "Dừng nghe thử đoạn" : "Nghe thử vòng lặp",
                            systemImage: loopPreviewActive ? "stop.circle.fill" : "repeat.circle.fill"
                        )
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(loopPreviewActive ? .orange : app.theme.filledAccentColor)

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
                            statusBanner = "Đã thêm đoạn cắt vào chuỗi ghép (\(clips.count) đoạn)"
                        }
                    } label: {
                        Label("Thêm đoạn ghép", systemImage: "plus.rectangle.on.rectangle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            // Multi-Clip Splice Queue
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Chuỗi ghép (\(clips.count) đoạn)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Menu {
                        Button {
                            showLibraryPicker = true
                        } label: {
                            Label("Chọn từ Thư viện nhạc", systemImage: "music.note.list")
                        }
                        Button {
                            showAddTrackPicker = true
                        } label: {
                            Label("Nhập tệp âm thanh (Tệp)", systemImage: "folder")
                        }
                    } label: {
                        Label("Ghép thêm bài", systemImage: "plus.circle.fill")
                            .font(.caption.weight(.semibold))
                    }
                }

                if clips.isEmpty {
                    Text("Nếu chuỗi trống, bấm Xuất sẽ cắt trực tiếp đoạn đã chọn ở trên. Thêm nhiều đoạn hoặc nhiều bài để ghép nối mượt bằng crossfade.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(clips.enumerated()), id: \.element.id) { idx, seg in
                        HStack(spacing: 10) {
                            Text("\(idx + 1)")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .frame(width: 24, height: 24)
                                .background(app.theme.primaryColor.opacity(0.22), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(seg.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text("Thời lượng: \(TimeCodes.format(seg.clipDuration))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                clips.remove(at: idx)
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    HStack {
                        Text("Crossfade nối đoạn")
                            .font(.caption)
                        Spacer()
                        Text(String(format: "%.1fs", spliceCrossfade))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $spliceCrossfade, in: 0...5, step: 0.5)
                        .tint(app.theme.filledAccentColor)
                }

                TextField("Tên bản cắt / ghép", text: $outputName)
                    .textFieldStyle(.roundedBorder)

                exportActionRow(isMixMode: false)
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    // MARK: - Tab 2: Live DJ & Beat Mix Studio

    private var liveDJMixSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Vibe FX Picker (Original / Lo-Fi / Remix / Drill / Bass+)
            VStack(alignment: .leading, spacing: 10) {
                Text("Phong cách phối (Vibe FX)")
                    .font(.subheadline.weight(.semibold))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 102), spacing: 8)], spacing: 8) {
                    ForEach(AudioVibeMode.allCases) { mode in
                        let selected = vibeMode == mode
                        Button {
                            HapticTap.selection()
                            vibeMode = mode
                            if mode == .lofi && customRate == 1.0 {
                                customRate = 0.93
                                engine.setCustomVarispeedRate(Float(customRate))
                            } else if mode == .none {
                                customRate = Double(speedPreset.varispeedRate)
                                engine.setCustomVarispeedRate(Float(customRate))
                            }
                            onApplyLiveDSP()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mode.symbol).font(.caption)
                                Text(mode.title).font(.caption.weight(selected ? .semibold : .medium))
                            }
                            .foregroundStyle(selected ? .white : .primary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 8)
                            .background(selected ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor.opacity(0.65), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(vibeMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            // Ambient / Beat Layer Synth (Rain, Vinyl, Lo-Fi Beat, Drill 808 Beat, Club Beat)
            VStack(alignment: .leading, spacing: 10) {
                Text("Lớp nhịp trống & không khí (Mix trực tiếp)")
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
                            .foregroundStyle(selected ? .white : .primary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 10)
                            .background(selected ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if ambientLayer != .none {
                    HStack {
                        Text("Âm lượng lớp trống / nền")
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
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            // Dual-Deck DJ Mashup (Deck A + Deck B)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Phối 2 bài cùng lúc (Deck A + Deck B)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if deckBURL != nil {
                        Button("Bỏ Deck B", role: .destructive) {
                            deckBURL = nil
                            deckBTitle = "Chưa chọn bài Deck B"
                            applyLiveDeckB()
                        }
                        .font(.caption)
                    }
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("DECK A · BÀI HIỆN TẠI")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Text(currentTrack.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(app.theme.primaryColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Menu {
                        Button {
                            showDeckBLibraryPicker = true
                        } label: {
                            Label("Chọn từ Thư viện nhạc", systemImage: "music.note.list")
                        }
                        Button {
                            showDeckBFilePicker = true
                        } label: {
                            Label("Chọn từ ứng dụng Tệp", systemImage: "folder")
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("DECK B · GHÉP TRỘN")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.orange)
                            Text(deckBTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                if deckBURL != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Crossfader (Deck A ⇄ Deck B)")
                                .font(.caption)
                            Spacer()
                            Text("A \(Int(deckAGain * 100))% · B \(Int(deckBGain * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $crossfader, in: 0...1)
                            .tint(.orange)
                            .onChange(of: crossfader) { _, v in
                                deckAGain = Float(min(1.0, (1.0 - v) * 1.45))
                                deckBGain = Float(min(1.0, v * 1.45))
                                engine.updateDeckMixGains(gainA: deckAGain, gainB: deckBGain)
                            }
                    }
                }

                Divider()

                // Master Pitch/Speed, Reverb & Bass Fine Tuning
                HStack {
                    Text("Tốc độ & Cao độ (Varispeed)")
                        .font(.caption)
                    Spacer()
                    Text(String(format: "%.2fx", customRate))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                Slider(value: $customRate, in: 0.70...1.40, step: 0.01)
                    .tint(app.theme.filledAccentColor)
                    .onChange(of: customRate) { _, val in
                        engine.setCustomVarispeedRate(Float(val))
                    }

                HStack {
                    Text("Độ vang phòng (Reverb)")
                        .font(.caption)
                    Spacer()
                    Text("\(Int(customReverb * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $customReverb, in: 0...0.75, step: 0.02)
                    .tint(app.theme.filledAccentColor)
                    .onChange(of: customReverb) { _, val in
                        engine.setCustomReverbMix(Float(val))
                    }

                HStack {
                    Text("Bass Boost (72Hz Low-Shelf)")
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

                TextField("Tên bản Mix xuất ra", text: $outputName)
                    .textFieldStyle(.roundedBorder)

                exportActionRow(isMixMode: true)
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var waveformCanvas: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let dur = max(trackDuration, 0.1)
            let startFrac = trimStart / dur
            let endFrac = trimEnd / dur

            ZStack(alignment: .leading) {
                HStack(alignment: .center, spacing: 2) {
                    ForEach(Array(waveform.enumerated()), id: \.offset) { idx, level in
                        let frac = Double(idx) / Double(max(1, waveform.count - 1))
                        let inRange = frac >= startFrac && frac <= endFrac
                        Capsule()
                            .fill(inRange ? app.theme.filledAccentColor : Color.secondary.opacity(0.28))
                            .frame(maxWidth: .infinity, minHeight: 8, maxHeight: max(10, CGFloat(level) * geo.size.height))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Trim selection frame overlay
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(app.theme.filledAccentColor, lineWidth: 2)
                    .background(app.theme.filledAccentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(app.theme.elevatedSurfaceColor.opacity(0.70), in: Capsule())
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
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: "waveform.badge.plus")
                    }
                    Text(exporting ? "Đang xuất M4A…" : (isMixMode ? "Xuất bản Mix (.m4a)" : "Xuất đoạn cắt/ghép (.m4a)"))
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(app.theme.filledAccentColor)
            .disabled(exporting || localTrackURL == nil)

            if exportedURL != nil {
                Button {
                    showExportShare = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - Actions

    private func prepareLocalAudio() async {
        loadingLocal = true
        outputName = "\(currentTrack.title) (\(activeTab == .liveMix ? "Mix" : "Cut"))"
        customRate = Double(engine.effectiveVarispeedRate)
        customReverb = Double(engine.effectiveReverbMix)

        let resolved: URL?
        if let raw = currentTrack.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
            resolved = url
        } else if let cached = await AudioStreamCache.shared.cachedURL(for: currentTrack) {
            resolved = cached
        } else {
            resolved = await AudioStreamCache.shared.cacheInBackground(item: currentTrack)
        }

        localTrackURL = resolved
        if let resolved {
            let dur = await AudioStudioEngine.probeDuration(url: resolved)
            trackDuration = max(dur, engine.duration, 1)
            trimStart = 0
            trimEnd = trackDuration
            waveform = await AudioStudioEngine.extractWaveform(url: resolved, bucketCount: 64)
            // Ensure engine is on local ring-buffer mode so Loop & Deck B work live!
            engine.ensureLocalStudioEngine(localURL: resolved, originalItem: currentTrack)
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
        engine.configureDeckB(url: deckBURL, gainA: deckAGain, gainB: deckBGain, offsetSeconds: deckBOffset)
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
        return await AudioStreamCache.shared.cacheInBackground(item: item)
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
    @Environment(AppModel.self) private var app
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
        NavigationStack {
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
