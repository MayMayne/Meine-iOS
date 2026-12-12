import AVFoundation
import CoreImage
import CryptoKit
import Foundation
import Observation
import SwiftUI
import UIKit
import Vision

// MARK: - Hardsub OCR Crop Zone & Language Configuration

enum HardsubCropZone: String, Codable, CaseIterable, Identifiable, Sendable {
    case bottom24 = "bottom24"
    case bottom34 = "bottom34"
    case shortsMidBottom = "shortsMidBottom"
    case top22 = "top22"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bottom24: return "Dưới (24%)"
        case .bottom34: return "Dưới rộng (34%)"
        case .shortsMidBottom: return "Shorts (giữa-dưới)"
        case .top22: return "Trên (22%)"
        }
    }

    /// Returns a normalized CGRect in CGImage top-left origin coordinates `(x, y, w, h)` in `0...1`.
    var normalizedTopLeftRect: CGRect {
        switch self {
        case .bottom24:
            return CGRect(x: 0.04, y: 0.74, width: 0.92, height: 0.24)
        case .bottom34:
            return CGRect(x: 0.04, y: 0.64, width: 0.92, height: 0.34)
        case .shortsMidBottom:
            return CGRect(x: 0.04, y: 0.56, width: 0.92, height: 0.30)
        case .top22:
            return CGRect(x: 0.04, y: 0.02, width: 0.92, height: 0.22)
        }
    }
}

enum HardsubSourceLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case chinese = "zh"
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case vietnamese = "vi"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Tự động"
        case .chinese: return "Trung (ZH)"
        case .english: return "Anh (EN)"
        case .japanese: return "Nhật (JA)"
        case .korean: return "Hàn (KO)"
        case .vietnamese: return "Việt (VI)"
        }
    }

    var recognitionLanguages: [String] {
        switch self {
        case .auto: return ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR", "vi-VN"]
        case .chinese: return ["zh-Hans", "zh-Hant", "en-US"]
        case .english: return ["en-US"]
        case .japanese: return ["ja-JP", "en-US"]
        case .korean: return ["ko-KR", "en-US"]
        case .vietnamese: return ["vi-VN", "en-US"]
        }
    }
}

// MARK: - Edited / OCR-Extracted SRT Persistence Store

struct EditedSubtitleRecord: Codable, Sendable {
    var mediaKey: String
    var cues: [SubtitleCueRecord]
    var translatedByCueID: [Int: String]
    var updatedAt: Date

    struct SubtitleCueRecord: Codable, Sendable, Hashable {
        var id: Int
        var start: Double
        var end: Double
        var text: String
    }
}

enum SubtitleEditStore {
    private static func storageDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Meine/EditedSubtitles", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func fileURL(for mediaKey: String) -> URL {
        let digest = SHA256.hash(data: Data(mediaKey.utf8)).map { String(format: "%02x", $0) }.joined()
        return storageDirectory().appendingPathComponent("\(digest).json")
    }

    static func save(mediaKey: String, cues: [SubtitleCue], translatedByCueID: [Int: String]) {
        guard !mediaKey.isEmpty else { return }
        let record = EditedSubtitleRecord(
            mediaKey: mediaKey,
            cues: cues.map { .init(id: $0.id, start: $0.start, end: $0.end, text: $0.text) },
            translatedByCueID: translatedByCueID,
            updatedAt: Date()
        )
        let url = fileURL(for: mediaKey)
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func load(mediaKey: String) -> (cues: [SubtitleCue], translatedByCueID: [Int: String])? {
        guard !mediaKey.isEmpty else { return nil }
        let url = fileURL(for: mediaKey)
        guard let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(EditedSubtitleRecord.self, from: data),
              !record.cues.isEmpty else {
            return nil
        }
        let cues = record.cues.map { SubtitleCue(id: $0.id, start: $0.start, end: $0.end, text: $0.text) }
        return (cues, record.translatedByCueID)
    }

    static func clear(mediaKey: String) {
        guard !mediaKey.isEmpty else { return }
        try? FileManager.default.removeItem(at: fileURL(for: mediaKey))
    }

    /// Shifts all cue start/end times by `deltaSeconds`, clamping safely at `>= 0` and preserving minimum duration.
    static func shiftTimings(cues: [SubtitleCue], deltaSeconds: Double) -> [SubtitleCue] {
        cues.map { cue in
            let newStart = max(0, cue.start + deltaSeconds)
            let dur = max(0.25, cue.end - cue.start)
            return SubtitleCue(id: cue.id, start: newStart, end: newStart + dur, text: cue.text)
        }
    }

    /// Sorts cues chronologically and renumbers IDs sequentially while remapping `translatedByCueID`.
    static func renumberAndSort(
        cues: [SubtitleCue],
        translatedByCueID: [Int: String]
    ) -> (cues: [SubtitleCue], translatedByCueID: [Int: String]) {
        let sorted = cues
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { a, b in
                if abs(a.start - b.start) > 0.001 { return a.start < b.start }
                return a.id < b.id
            }
        var outCues: [SubtitleCue] = []
        var outTrans: [Int: String] = [:]
        outCues.reserveCapacity(sorted.count)
        for (idx, c) in sorted.enumerated() {
            let safeEnd = max(c.end, c.start + 0.35)
            outCues.append(SubtitleCue(id: idx, start: max(0, c.start), end: safeEnd, text: c.text))
            if let t = translatedByCueID[c.id]?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                outTrans[idx] = t
            }
        }
        return (outCues, outTrans)
    }
}

// MARK: - Hardsub Vision OCR Utilities (Off-Main-Thread Safe)

enum HardsubOCRHelper {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Crops `cgImage` to `zone` and runs Vision `.accurate` OCR returning clean joined hardsub text.
    static func recognizeHardsub(in cgImage: CGImage, zone: HardsubCropZone, language: HardsubSourceLanguage) -> String? {
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        guard w >= 64, h >= 64 else { return nil }
        let norm = zone.normalizedTopLeftRect
        let cropRect = CGRect(
            x: floor(norm.minX * w),
            y: floor(norm.minY * h),
            width: floor(norm.width * w),
            height: floor(norm.height * h)
        ).intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard cropRect.width >= 32, cropRect.height >= 16,
              let cropped = cgImage.cropping(to: cropRect) else {
            return nil
        }

        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = language.recognitionLanguages
        req.minimumTextHeight = 0.055

        let handler = VNImageRequestHandler(cgImage: cropped, options: [:])
        do {
            try handler.perform([req])
        } catch {
            return nil
        }
        guard let obs = req.results, !obs.isEmpty else { return nil }

        // Keep high-confidence horizontal subtitle lines, sorted top-to-bottom (descending Vision minY)
        let lines: [(y: CGFloat, text: String)] = obs.compactMap { item in
            guard let top = item.topCandidates(1).first, top.confidence >= 0.42 else { return nil }
            let clean = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= 140 else { return nil }
            // Ignore obvious single-character noise or pure numeric timestamps / channel watermarks
            if clean.count == 1 && clean.unicodeScalars.allSatisfy({ $0.isASCII }) { return nil }
            return (item.boundingBox.midY, clean)
        }
        guard !lines.isEmpty else { return nil }

        let sorted = lines.sorted { $0.y > $1.y }
        let joined = sorted.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    /// Hybrid Vision + On-Device `PP-OCRv6` hardsub recognizer: uses Apple Vision first and rescues missed/low-confidence
    /// CJK/English subtitle crops via `LocalAIRuntimeEngine.shared.recognizeTextPPOCR` when `pp-ocrv6-onnx` is installed.
    static func recognizeHardsubWithLocalFallback(
        in cgImage: CGImage,
        zone: HardsubCropZone,
        language: HardsubSourceLanguage
    ) async -> String? {
        if let visionText = recognizeHardsub(in: cgImage, zone: zone, language: language) {
            return visionText
        }
        guard language != .vietnamese else { return nil }
        let ppInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("pp-ocrv6-onnx")
        }
        guard ppInstalled else { return nil }

        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let norm = zone.normalizedTopLeftRect
        // Tight single-line lower-center subtitle band inside the zone for CTC line recognizer
        let bandRect = CGRect(
            x: floor((norm.minX + norm.width * 0.06) * w),
            y: floor((norm.minY + norm.height * 0.35) * h),
            width: floor((norm.width * 0.88) * w),
            height: floor((norm.height * 0.48) * h)
        ).intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard bandRect.width >= 48, bandRect.height >= 16,
              let subCrop = cgImage.cropping(to: bandRect),
              let pp = await LocalAIRuntimeEngine.shared.recognizeTextPPOCR(cgImage: subCrop),
              pp.confidence >= 0.56,
              pp.text.count >= 2 else {
            return nil
        }
        return pp.text
    }

    static func cgImage(from pixelBuffer: CVPixelBuffer, preferredTransform: CGAffineTransform = .identity) -> CGImage? {
        var ci = CIImage(cvPixelBuffer: pixelBuffer)
        if !preferredTransform.isIdentity {
            let angle = atan2(preferredTransform.b, preferredTransform.a)
            let deg = ((angle * 180.0 / .pi).rounded() + 360.0).truncatingRemainder(dividingBy: 360.0)
            let orientation: CGImagePropertyOrientation
            if abs(deg - 90) < 20 {
                orientation = .right
            } else if abs(deg - 180) < 20 {
                orientation = .down
            } else if abs(deg - 270) < 20 {
                orientation = .left
            } else {
                orientation = .up
            }
            if orientation != .up {
                ci = ci.oriented(orientation)
            }
        }
        return sharedCIContext.createCGImage(ci, from: ci.extent)
    }

    /// Fast 16x4 grayscale luma fingerprint of the hardsub ROI to skip Vision OCR on unchanged video frames.
    static func roiLumaFingerprint(cgImage: CGImage, zone: HardsubCropZone) -> [UInt8] {
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let norm = zone.normalizedTopLeftRect
        let cropRect = CGRect(
            x: floor(norm.minX * w),
            y: floor(norm.minY * h),
            width: floor(norm.width * w),
            height: floor(norm.height * h)
        ).intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard let cropped = cgImage.cropping(to: cropRect) else { return [] }
        let gw = 16
        let gh = 4
        var pixels = [UInt8](repeating: 0, count: gw * gh)
        guard let ctx = CGContext(
            data: &pixels,
            width: gw,
            height: gh,
            bitsPerComponent: 8,
            bytesPerRow: gw,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return [] }
        ctx.interpolationQuality = .low
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: gw, height: gh))
        return pixels
    }

    static func lumaDiff(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 255.0 }
        var sum = 0
        for i in 0..<a.count {
            sum += abs(Int(a[i]) - Int(b[i]))
        }
        return Double(sum) / Double(a.count)
    }

    /// Normalized text Dice similarity (`0...1`) for merging adjacent identical/near-identical OCR hardsub frames.
    static func textSimilarity(_ a: String, _ b: String) -> Double {
        let na = normalizeForComparison(a)
        let nb = normalizeForComparison(b)
        if na == nb { return 1.0 }
        if na.isEmpty || nb.isEmpty { return 0.0 }
        let ca = Array(na)
        let cb = Array(nb)
        if ca.count < 2 || cb.count < 2 {
            return na == nb ? 1.0 : 0.0
        }
        var bigramsA: [String: Int] = [:]
        for i in 0..<(ca.count - 1) {
            let key = String([ca[i], ca[i + 1]])
            bigramsA[key, default: 0] += 1
        }
        var overlap = 0
        for i in 0..<(cb.count - 1) {
            let key = String([cb[i], cb[i + 1]])
            if let rem = bigramsA[key], rem > 0 {
                overlap += 1
                bigramsA[key] = rem - 1
            }
        }
        return Double(2 * overlap) / Double((ca.count - 1) + (cb.count - 1))
    }

    static func normalizeForComparison(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: #"[\s\p{P}]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Live Rolling & Batch Hardsub OCR Engine

@MainActor
@Observable
final class CinemaHardsubOCREngine {
    var isLiveRunning = false
    var isBatchExtracting = false
    var cropZone: HardsubCropZone = .bottom24
    var sourceLanguage: HardsubSourceLanguage = .auto
    var liveAITranslate = true
    var targetLanguage: LyricTranslationLanguage = .vi

    var liveOriginalText: String = ""
    var liveTranslatedText: String = ""
    var liveCaptionKey: String = ""
    var statusMessage: String? = nil

    var batchProgress: Double = 0
    var batchCueCount: Int = 0

    /// Display caption matching `LiveAudioSubtitleEngine` shape for seamless overlay rendering.
    var displayCaption: (primary: String, secondary: String?)? {
        let orig = liveOriginalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty else { return nil }
        let trans = liveTranslatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trans.isEmpty && trans != orig {
            return (trans, orig)
        }
        return (orig, nil)
    }

    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var batchTask: Task<Void, Never>?
    @ObservationIgnored private var videoOutput: AVPlayerItemVideoOutput?
    @ObservationIgnored private weak var attachedItem: AVPlayerItem?
    @ObservationIgnored private var attachedTransform: CGAffineTransform = .identity
    @ObservationIgnored private var lastFingerprint: [UInt8] = []
    @ObservationIgnored private var translationCache: [String: String] = [:]
    @ObservationIgnored private var translationOrder: [String] = []
    @ObservationIgnored private var translateTask: Task<Void, Never>?
    @ObservationIgnored private nonisolated(unsafe) var resignObserver: NSObjectProtocol?

    init() {
        resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Synchronously halt Metal CIContext OCR BEFORE iOS enters background/PiP (prevents background GPU SIGKILL!)
            MainActor.assumeIsolated {
                guard let self, self.isLiveRunning else { return }
                self.stopLive()
            }
        }
    }

    deinit {
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    private func cacheTranslation(_ translated: String, for original: String) {
        if translationCache[original] == nil {
            translationOrder.append(original)
            if translationOrder.count > 256 {
                let evict = translationOrder.removeFirst()
                translationCache.removeValue(forKey: evict)
            }
        }
        translationCache[original] = translated
    }

    func startLive(
        player: AVPlayer,
        usingVLC: @escaping @MainActor () -> Bool,
        vlcDrawable: @escaping @MainActor () -> UIView?,
        currentTime: @escaping @MainActor () -> Double,
        isPlaying: @escaping @MainActor () -> Bool,
        aiConfigProvider: @escaping @MainActor () async -> AIGatewayConfig,
        onCueDiscovered: @escaping @MainActor (SubtitleCue, String?) -> Void
    ) {
        startLive(
            playerProvider: { player },
            usingVLC: usingVLC,
            vlcDrawable: vlcDrawable,
            currentTime: currentTime,
            isPlaying: isPlaying,
            aiConfigProvider: aiConfigProvider,
            onCueDiscovered: onCueDiscovered
        )
    }

    func startLive(
        playerProvider: @escaping @MainActor () -> AVPlayer,
        usingVLC: @escaping @MainActor () -> Bool,
        vlcDrawable: @escaping @MainActor () -> UIView?,
        currentTime: @escaping @MainActor () -> Double,
        isPlaying: @escaping @MainActor () -> Bool,
        aiConfigProvider: @escaping @MainActor () async -> AIGatewayConfig,
        onCueDiscovered: @escaping @MainActor (SubtitleCue, String?) -> Void
    ) {
        stopLive()
        isLiveRunning = true
        lastFingerprint = []
        liveOriginalText = ""
        liveTranslatedText = ""
        statusMessage = "Đang quét phụ đề cứng (Hardsub OCR)…"

        if !usingVLC() {
            attachVideoOutputIfNeeded(to: playerProvider().currentItem)
        }

        liveTask = Task { [weak self] in
            guard let self else { return }
            var activeCueStart: Double = 0
            var activeCueText: String = ""
            var activeCueID: Int = Int(Date().timeIntervalSince1970) & 0xFFFF

            while !Task.isCancelled && self.isLiveRunning {
                try? await Task.sleep(nanoseconds: 550_000_000)
                guard !Task.isCancelled && self.isLiveRunning else { break }
                guard UIApplication.shared.applicationState == .active else { continue }
                guard isPlaying() else { continue }

                let t = currentTime()
                let zone = self.cropZone
                let lang = self.sourceLanguage

                var frameCG: CGImage? = nil
                if usingVLC() {
                    if let view = vlcDrawable(), view.bounds.width > 32, view.bounds.height > 32 {
                        let renderer = UIGraphicsImageRenderer(bounds: view.bounds)
                        let img = renderer.image { _ in
                            view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
                        }
                        frameCG = img.cgImage
                    }
                } else {
                    let curItem = playerProvider().currentItem
                    self.attachVideoOutputIfNeeded(to: curItem)
                    if let curItem, let track = try? await curItem.asset.loadTracks(withMediaType: .video).first,
                       let tr = try? await track.load(.preferredTransform) {
                        self.attachedTransform = tr
                    }
                    if let output = self.videoOutput {
                        let hostTime = output.itemTime(forHostTime: CACurrentMediaTime())
                        if output.hasNewPixelBuffer(forItemTime: hostTime),
                           let pb = output.copyPixelBuffer(forItemTime: hostTime, itemTimeForDisplay: nil) {
                            frameCG = HardsubOCRHelper.cgImage(from: pb, preferredTransform: self.attachedTransform)
                        }
                    }
                }

                guard let cg = frameCG else { continue }
                let prevFP = self.lastFingerprint
                let (nextFP, recognized): ([UInt8], String?) = await Task.detached(priority: .userInitiated) {
                    let fp = HardsubOCRHelper.roiLumaFingerprint(cgImage: cg, zone: zone)
                    if !prevFP.isEmpty && HardsubOCRHelper.lumaDiff(prevFP, fp) < 4.2 {
                        return (fp, nil)
                    }
                    let text = await HardsubOCRHelper.recognizeHardsubWithLocalFallback(in: cg, zone: zone, language: lang)
                    return (fp, text)
                }.value

                guard !Task.isCancelled && self.isLiveRunning else { break }
                self.lastFingerprint = nextFP

                // If frame luma didn't change, keep existing caption alive without re-OCR
                if recognized == nil {
                    if !prevFP.isEmpty && HardsubOCRHelper.lumaDiff(prevFP, nextFP) < 4.2 {
                        continue
                    }
                    // ROI changed significantly and no text was detected -> clear live line
                    if !activeCueText.isEmpty {
                        let finalCue = SubtitleCue(
                            id: activeCueID,
                            start: activeCueStart,
                            end: max(t, activeCueStart + 0.8),
                            text: activeCueText
                        )
                        let cachedTrans = self.translationCache[activeCueText]
                        onCueDiscovered(finalCue, cachedTrans)
                        activeCueText = ""
                        self.liveOriginalText = ""
                        self.liveTranslatedText = ""
                        self.liveCaptionKey = ""
                    }
                    continue
                }

                guard let text = recognized else { continue }
                let sim = HardsubOCRHelper.textSimilarity(activeCueText, text)
                if !activeCueText.isEmpty && sim >= 0.76 {
                    // Same subtitle still on screen — extend cleanly
                    continue
                }

                // Commit previous cue before starting the new one
                if !activeCueText.isEmpty {
                    let prevCue = SubtitleCue(
                        id: activeCueID,
                        start: activeCueStart,
                        end: max(t, activeCueStart + 0.6),
                        text: activeCueText
                    )
                    onCueDiscovered(prevCue, self.translationCache[activeCueText])
                }

                activeCueID &+= 1
                activeCueStart = max(0, t - 0.25)
                activeCueText = text
                self.liveOriginalText = text
                self.liveCaptionKey = "hs-\(activeCueID)-\(Int(activeCueStart * 10))"

                if let cached = self.translationCache[text] {
                    self.liveTranslatedText = cached
                    onCueDiscovered(
                        SubtitleCue(id: activeCueID, start: activeCueStart, end: activeCueStart + 3.0, text: text),
                        cached
                    )
                } else {
                    self.liveTranslatedText = ""
                    let immediateCue = SubtitleCue(id: activeCueID, start: activeCueStart, end: activeCueStart + 3.0, text: text)
                    onCueDiscovered(immediateCue, nil)
                    if self.liveAITranslate {
                        self.translateLiveLine(
                            cue: immediateCue,
                            aiConfigProvider: aiConfigProvider,
                            onTranslated: onCueDiscovered
                        )
                    }
                }
            }
        }
    }

    private func translateLiveLine(
        cue: SubtitleCue,
        aiConfigProvider: @escaping @MainActor () async -> AIGatewayConfig,
        onTranslated: @escaping @MainActor (SubtitleCue, String?) -> Void
    ) {
        translateTask?.cancel()
        let line = cue.text
        let targetLang = targetLanguage
        translateTask = Task { [weak self] in
            guard let self else { return }
            let cfg = await aiConfigProvider()
            guard !Task.isCancelled else { return }
            do {
                let translated: String
                if !cfg.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cfg.allowsKeylessRequest {
                    let sys = "Bạn là biên dịch viên phụ đề phim chuyên nghiệp. Chỉ trả về duy nhất câu dịch sang \(targetLang.title), tự nhiên, ngắn gọn, không giải thích."
                    translated = try await AIGatewayClient.shared.completePrompt(
                        system: sys,
                        user: line,
                        using: cfg,
                        timeoutSeconds: 12
                    ).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    let batch = try await NonAITranslator.translateGoogleWeb([line])
                    translated = batch.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                guard !Task.isCancelled, !translated.isEmpty else { return }
                self.cacheTranslation(translated, for: line)
                if self.liveOriginalText == line {
                    self.liveTranslatedText = translated
                    self.liveCaptionKey = "hs-tr-\(cue.id)"
                }
                onTranslated(cue, translated)
            } catch {
                // Keep original OCR text visible if translation fails
            }
        }
    }

    func stopLive() {
        isLiveRunning = false
        liveTask?.cancel()
        liveTask = nil
        translateTask?.cancel()
        translateTask = nil
        attachedTransform = .identity
        detachVideoOutput()
        liveOriginalText = ""
        liveTranslatedText = ""
        liveCaptionKey = ""
        if !isBatchExtracting {
            statusMessage = nil
        }
    }

    func startBatchExtraction(
        asset: AVAsset,
        duration: Double,
        stepSeconds: Double = 1.2,
        onComplete: @escaping @MainActor ([SubtitleCue]) -> Void
    ) {
        cancelBatchExtraction()
        guard duration > 2 else {
            statusMessage = "Không xác định được thời lượng video để quét Hardsub."
            return
        }
        isBatchExtracting = true
        batchProgress = 0
        batchCueCount = 0
        statusMessage = "Đang trích xuất Hardsub thành tệp SRT…"

        let zone = cropZone
        let lang = sourceLanguage
        let step = max(0.5, min(stepSeconds, 3.0))

        batchTask = Task { [weak self] in
            guard let self else { return }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 960, height: 540)
            let tol = CMTime(seconds: 0.25, preferredTimescale: 600)
            generator.requestedTimeToleranceBefore = tol
            generator.requestedTimeToleranceAfter = tol

            var sampleTimes: [Double] = []
            var t = 0.5
            while t < duration {
                sampleTimes.append(t)
                t += step
            }
            guard !sampleTimes.isEmpty else {
                self.isBatchExtracting = false
                self.statusMessage = "Video quá ngắn để quét phụ đề."
                return
            }

            var extracted: [SubtitleCue] = []
            var openText: String? = nil
            var openStart: Double = 0
            var openEnd: Double = 0
            var lastFP: [UInt8] = []

            for (idx, sec) in sampleTimes.enumerated() {
                if Task.isCancelled { break }
                let cm = CMTime(seconds: sec, preferredTimescale: 600)
                let cg: CGImage? = await Task.detached(priority: .utility) {
                    try? generator.copyCGImage(at: cm, actualTime: nil)
                }.value

                if let cg {
                    let prevFP = lastFP
                    let (fp, text, unchanged): ([UInt8], String?, Bool) = await Task.detached(priority: .utility) {
                        let nextFP = HardsubOCRHelper.roiLumaFingerprint(cgImage: cg, zone: zone)
                        if !prevFP.isEmpty && HardsubOCRHelper.lumaDiff(prevFP, nextFP) < 3.8 {
                            return (nextFP, nil, true)
                        }
                        let recognized = await HardsubOCRHelper.recognizeHardsubWithLocalFallback(in: cg, zone: zone, language: lang)
                        return (nextFP, recognized, false)
                    }.value
                    lastFP = fp

                    if unchanged {
                        if openText != nil { openEnd = sec + step }
                    } else if let text {
                        if let cur = openText, HardsubOCRHelper.textSimilarity(cur, text) >= 0.76 {
                            openEnd = sec + step
                            // Keep the longer/clearer OCR capture of the same line
                            if text.count > cur.count { openText = text }
                        } else {
                            if let cur = openText {
                                extracted.append(SubtitleCue(
                                    id: extracted.count,
                                    start: openStart,
                                    end: max(openEnd, openStart + step),
                                    text: cur
                                ))
                            }
                            openText = text
                            openStart = max(0, sec - step * 0.35)
                            openEnd = sec + step
                        }
                    } else if let cur = openText {
                        extracted.append(SubtitleCue(
                            id: extracted.count,
                            start: openStart,
                            end: max(openEnd, openStart + step),
                            text: cur
                        ))
                        openText = nil
                    }
                }

                if idx % 3 == 0 || idx == sampleTimes.count - 1 {
                    self.batchProgress = Double(idx + 1) / Double(sampleTimes.count)
                    self.batchCueCount = extracted.count + (openText != nil ? 1 : 0)
                    self.statusMessage = "Đang quét \(Int(self.batchProgress * 100))% · \(self.batchCueCount) câu SRT"
                }
            }

            if !Task.isCancelled, let cur = openText {
                extracted.append(SubtitleCue(
                    id: extracted.count,
                    start: openStart,
                    end: min(duration, max(openEnd, openStart + step)),
                    text: cur
                ))
            }

            self.isBatchExtracting = false
            if Task.isCancelled {
                self.statusMessage = "Đã dừng quét Hardsub (\(extracted.count) câu)."
            } else if extracted.isEmpty {
                self.statusMessage = "Không phát hiện phụ đề cứng trong vùng \(zone.title). Hãy thử vùng rộng hơn hoặc dùng Quét trực tiếp."
            } else {
                self.statusMessage = "Đã trích xuất \(extracted.count) câu SRT từ Hardsub — có thể dịch AI hoặc chỉnh sửa tay."
                onComplete(extracted)
            }
        }
    }

    func cancelBatchExtraction() {
        batchTask?.cancel()
        batchTask = nil
        isBatchExtracting = false
    }

    func stopAll() {
        stopLive()
        cancelBatchExtraction()
    }

    private func attachVideoOutputIfNeeded(to item: AVPlayerItem?) {
        guard let item else { return }
        if attachedItem === item, videoOutput != nil { return }
        detachVideoOutput()
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
        item.add(output)
        videoOutput = output
        attachedItem = item
    }

    private func detachVideoOutput() {
        if let output = videoOutput, let item = attachedItem {
            item.remove(output)
        }
        videoOutput = nil
        attachedItem = nil
    }
}

// MARK: - Interactive Manual SRT Subtitle Editor Sheet

struct CinemaSubtitleEditorSheet: View {
    let mediaTitle: String
    let currentPlaybackSeconds: Double
    let initialCues: [SubtitleCue]
    let initialTranslations: [Int: String]
    let accentColor: Color
    let onSeekTo: (Double) -> Void
    let onRetranslateCue: (SubtitleCue) async -> String?
    let onSave: ([SubtitleCue], [Int: String]) -> Void
    let onExportSRT: ([SubtitleCue], [Int: String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editableCues: [SubtitleCue] = []
    @State private var editableTranslations: [Int: String] = [:]
    @State private var searchQuery: String = ""
    @State private var retranslatingCueID: Int? = nil

    private var filteredIndices: [Int] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Array(editableCues.indices) }
        return editableCues.indices.filter { idx in
            let cue = editableCues[idx]
            if cue.text.lowercased().contains(q) { return true }
            if let t = editableTranslations[cue.id]?.lowercased(), t.contains(q) { return true }
            return false
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Global timing shift & quick add bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("Dịch mốc:")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        shiftButton("-0.5s", delta: -0.5)
                        shiftButton("-0.1s", delta: -0.1)
                        shiftButton("+0.1s", delta: 0.1)
                        shiftButton("+0.5s", delta: 0.5)
                        Divider().frame(height: 18)
                        Button {
                            HapticTap.light()
                            addCueAtCurrentTime()
                        } label: {
                            Label("Thêm câu", systemImage: "plus.circle.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(accentColor.opacity(0.16), in: Capsule())
                                .foregroundStyle(accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .background(.ultraThinMaterial)

                Divider()

                if editableCues.isEmpty {
                    ContentUnavailableView {
                        Label("Chưa có dòng phụ đề SRT", systemImage: "captions.bubble")
                    } description: {
                        Text("Nạp tệp SRT, quét Hardsub OCR, hoặc chạm \"Thêm câu\" để tự tạo phụ đề.")
                    } actions: {
                        Button("Thêm câu tại \(TimeCodes.format(currentPlaybackSeconds))") {
                            addCueAtCurrentTime()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(filteredIndices, id: \.self) { idx in
                            cueEditorRow(index: idx)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .searchable(text: $searchQuery, prompt: "Tìm câu thoại gốc hoặc bản dịch…")
            .navigationTitle("Chỉnh sửa SRT (\(editableCues.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button {
                        HapticTap.light()
                        let cleaned = SubtitleEditStore.renumberAndSort(
                            cues: editableCues,
                            translatedByCueID: editableTranslations
                        )
                        onExportSRT(cleaned.cues, cleaned.translatedByCueID)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(editableCues.isEmpty)
                    .accessibilityLabel("Xuất tệp SRT")

                    Button("Lưu") {
                        HapticTap.medium()
                        let cleaned = SubtitleEditStore.renumberAndSort(
                            cues: editableCues,
                            translatedByCueID: editableTranslations
                        )
                        onSave(cleaned.cues, cleaned.translatedByCueID)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if editableCues.isEmpty {
                    editableCues = initialCues
                    editableTranslations = initialTranslations
                }
            }
        }
    }

    private func shiftButton(_ label: String, delta: Double) -> some View {
        Button {
            HapticTap.selection()
            editableCues = SubtitleEditStore.shiftTimings(cues: editableCues, deltaSeconds: delta)
        } label: {
            Text(label)
                .font(.caption.monospacedDigit().weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func cueEditorRow(index idx: Int) -> some View {
        let cue = editableCues[idx]
        let isNearPlayback = currentPlaybackSeconds >= cue.start && currentPlaybackSeconds <= cue.end

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    HapticTap.selection()
                    onSeekTo(cue.start)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill")
                            .font(.caption2)
                        Text("#\(idx + 1) · \(SRTExporter.formatTimestamp(cue.start)) → \(SRTExporter.formatTimestamp(cue.end))")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                    }
                    .foregroundStyle(isNearPlayback ? .white : accentColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(isNearPlayback ? accentColor : accentColor.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    HapticTap.light()
                    retranslatingCueID = cue.id
                    let targetCue = cue
                    Task {
                        if let fresh = await onRetranslateCue(targetCue), !fresh.isEmpty {
                            editableTranslations[targetCue.id] = fresh
                        }
                        retranslatingCueID = nil
                    }
                } label: {
                    if retranslatingCueID == cue.id {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accentColor)
                    }
                }
                .buttonStyle(.plain)
                .disabled(retranslatingCueID != nil)
                .accessibilityLabel("Dịch lại câu này bằng AI")

                Button(role: .destructive) {
                    HapticTap.light()
                    let removedID = editableCues[idx].id
                    editableCues.remove(at: idx)
                    editableTranslations.removeValue(forKey: removedID)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red.opacity(0.85))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Xóa câu phụ đề")
            }

            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Text("Đầu:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("-0.2s") {
                        editableCues[idx].start = max(0, editableCues[idx].start - 0.2)
                    }.font(.caption2.monospacedDigit())
                    Button("+0.2s") {
                        editableCues[idx].start = min(editableCues[idx].end - 0.2, editableCues[idx].start + 0.2)
                    }.font(.caption2.monospacedDigit())
                }
                Spacer()
                HStack(spacing: 4) {
                    Text("Cuối:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("-0.2s") {
                        editableCues[idx].end = max(editableCues[idx].start + 0.25, editableCues[idx].end - 0.2)
                    }.font(.caption2.monospacedDigit())
                    Button("+0.2s") {
                        editableCues[idx].end += 0.2
                    }.font(.caption2.monospacedDigit())
                }
            }
            .buttonStyle(.borderless)

            VStack(alignment: .leading, spacing: 4) {
                Text("Lời gốc")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("Lời thoại gốc…", text: Binding(
                    get: { editableCues.indices.contains(idx) ? editableCues[idx].text : "" },
                    set: { newVal in
                        if editableCues.indices.contains(idx) {
                            editableCues[idx].text = newVal
                        }
                    }
                ), axis: .vertical)
                .font(.subheadline)
                .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Bản dịch (tuỳ chỉnh)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accentColor)
                TextField("Nhập bản dịch tiếng Việt…", text: Binding(
                    get: { editableTranslations[cue.id] ?? "" },
                    set: { newVal in
                        let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty {
                            editableTranslations.removeValue(forKey: cue.id)
                        } else {
                            editableTranslations[cue.id] = newVal
                        }
                    }
                ), axis: .vertical)
                .font(.subheadline)
                .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.vertical, 4)
    }

    private func addCueAtCurrentTime() {
        let nextID = (editableCues.map(\.id).max() ?? -1) + 1
        let start = max(0, currentPlaybackSeconds)
        let newCue = SubtitleCue(id: nextID, start: start, end: start + 3.0, text: "Lời thoại mới")
        editableCues.append(newCue)
        editableCues.sort { $0.start < $1.start }
    }
}
