import AVFoundation
import CoreImage
import CoreVideo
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

enum HardsubOCREngineMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case autoHybrid = "autoHybrid"
    case ppocrLocal = "ppocrLocal"
    case appleVision = "appleVision"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .autoHybrid: return "Tự động (Vision + PP-OCRv6)"
        case .ppocrLocal: return "PP-OCRv6 Cục bộ"
        case .appleVision: return "Apple Vision"
        }
    }

    var shortTitle: String {
        switch self {
        case .autoHybrid: return "Auto Vision + PP-OCRv6"
        case .ppocrLocal: return "PP-OCRv6 Cục bộ"
        case .appleVision: return "Apple Vision"
        }
    }

    var symbol: String {
        switch self {
        case .autoHybrid: return "sparkles.rectangle.stack"
        case .ppocrLocal: return "cpu.fill"
        case .appleVision: return "eye.fill"
        }
    }

    static let userDefaultsKey = "meine.cinema.hardsubOCREngineMode"
}

// MARK: - Edited / OCR-Extracted SRT Persistence Store (With 4s Debounced Background Flush)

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
    private final class DebounceBox: @unchecked Sendable {
        let lock = NSLock()
        let writeQueue = DispatchQueue(label: "app.meine.subtitle.editstore", qos: .utility)
        var pendingByKey: [String: (cues: [SubtitleCue], translated: [Int: String])] = [:]
        var timersByKey: [String: DispatchWorkItem] = [:]
    }

    private static let debounceBox = DebounceBox()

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
        debounceBox.lock.lock()
        debounceBox.pendingByKey.removeValue(forKey: mediaKey)
        if let work = debounceBox.timersByKey.removeValue(forKey: mediaKey) {
            work.cancel()
        }
        debounceBox.lock.unlock()
        writeSynchronously(mediaKey: mediaKey, cues: cues, translatedByCueID: translatedByCueID)
    }

    /// Coalesces rapid live Hardsub OCR cue updates onto a background `4.0s` debounce timer (flushed immediately on `stopLive()`).
    static func scheduleDebouncedSave(
        mediaKey: String,
        cues: [SubtitleCue],
        translatedByCueID: [Int: String],
        delaySeconds: Double = 4.0
    ) {
        guard !mediaKey.isEmpty else { return }
        debounceBox.lock.lock()
        debounceBox.pendingByKey[mediaKey] = (cues, translatedByCueID)
        debounceBox.timersByKey[mediaKey]?.cancel()
        let work = DispatchWorkItem {
            var payload: (cues: [SubtitleCue], translated: [Int: String])? = nil
            debounceBox.lock.lock()
            payload = debounceBox.pendingByKey.removeValue(forKey: mediaKey)
            debounceBox.timersByKey.removeValue(forKey: mediaKey)
            debounceBox.lock.unlock()
            if let payload {
                writeSynchronously(mediaKey: mediaKey, cues: payload.cues, translatedByCueID: payload.translated)
            }
        }
        debounceBox.timersByKey[mediaKey] = work
        debounceBox.lock.unlock()
        debounceBox.writeQueue.asyncAfter(deadline: .now() + max(0.25, delaySeconds), execute: work)
    }

    static func flushPendingSaves() {
        debounceBox.lock.lock()
        let pending = debounceBox.pendingByKey
        debounceBox.pendingByKey.removeAll()
        let timers = debounceBox.timersByKey.values
        debounceBox.timersByKey.removeAll()
        debounceBox.lock.unlock()
        for t in timers { t.cancel() }
        for (key, payload) in pending {
            writeSynchronously(mediaKey: key, cues: payload.cues, translatedByCueID: payload.translated)
        }
    }

    private static func writeSynchronously(mediaKey: String, cues: [SubtitleCue], translatedByCueID: [Int: String]) {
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
        debounceBox.lock.lock()
        if let pending = debounceBox.pendingByKey[mediaKey], !pending.cues.isEmpty {
            debounceBox.lock.unlock()
            return (pending.cues, pending.translated)
        }
        debounceBox.lock.unlock()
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
        debounceBox.lock.lock()
        debounceBox.pendingByKey.removeValue(forKey: mediaKey)
        debounceBox.timersByKey.removeValue(forKey: mediaKey)?.cancel()
        debounceBox.lock.unlock()
        try? FileManager.default.removeItem(at: fileURL(for: mediaKey))
    }

    static func shiftTimings(cues: [SubtitleCue], deltaSeconds: Double) -> [SubtitleCue] {
        cues.map { cue in
            let newStart = max(0, cue.start + deltaSeconds)
            let dur = max(0.25, cue.end - cue.start)
            return SubtitleCue(id: cue.id, start: newStart, end: newStart + dur, text: cue.text)
        }
    }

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

// MARK: - Plane-0 Stride-Safe 32x8 Sobel Glyph-Edge Signature & Hardsub Vision OCR Utilities

struct ROIGlyphEdgeSignature: Sendable, Equatable {
    var bins: [UInt8]
    var activeCellRatio: Float
    var totalEdgeDensity: Float

    var isBlankDialogueFree: Bool {
        totalEdgeDensity < 0.010 && activeCellRatio < 0.025
    }

    static let empty = ROIGlyphEdgeSignature(bins: [], activeCellRatio: 0, totalEdgeDensity: 0)
}

enum HardsubOCRHelper {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])

    /// Computes a `32x8` localized high-contrast glyph-stroke signature directly on `420f`/`420v` Plane-0 Luma
    /// using exact `CVPixelBufferGetBytesPerRowOfPlane(pb, 0)` stride arithmetic (zero full-frame Metal conversion!).
    nonisolated static func computeROIGlyphEdgeSignature(
        pixelBuffer: CVPixelBuffer,
        zone: HardsubCropZone,
        preferredTransform: CGAffineTransform = .identity
    ) -> ROIGlyphEdgeSignature? {
        guard CVPixelBufferGetPlaneCount(pixelBuffer) >= 1 else { return nil }
        guard CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseRaw = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }
        let luma = baseRaw.assumingMemoryBound(to: UInt8.self)
        let planeW = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let planeH = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let rowStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        guard planeW >= 64, planeH >= 64, rowStride >= planeW else { return nil }

        let norm = mappedTopLeftROIRect(zone: zone, preferredTransform: preferredTransform)
        let x0 = max(0, min(planeW - 4, Int(floor(norm.minX * CGFloat(planeW)))))
        let y0 = max(0, min(planeH - 4, Int(floor(norm.minY * CGFloat(planeH)))))
        let x1 = max(x0 + 4, min(planeW - 2, Int(ceil(norm.maxX * CGFloat(planeW)))))
        let y1 = max(y0 + 4, min(planeH - 2, Int(ceil(norm.maxY * CGFloat(planeH)))))
        let roiW = x1 - x0
        let roiH = y1 - y0
        guard roiW >= 32, roiH >= 16 else { return nil }

        let gridCols = 32
        let gridRows = 8
        var bins = [UInt8](repeating: 0, count: gridCols * gridRows)
        var totalHits = 0
        var totalSamples = 0
        var activeCells = 0

        for gr in 0..<gridRows {
            let cy0 = y0 + (gr * roiH) / gridRows
            let cy1 = max(cy0 + 1, y0 + ((gr + 1) * roiH) / gridRows)
            let stepY = max(1, (cy1 - cy0) / 6)
            for gc in 0..<gridCols {
                let cx0 = x0 + (gc * roiW) / gridCols
                let cx1 = max(cx0 + 2, x0 + ((gc + 1) * roiW) / gridCols)
                let stepX = max(1, (cx1 - cx0) / 6)
                var cellHits = 0
                var cellCount = 0

                var py = cy0
                while py < cy1 {
                    let rowPtr = luma.advanced(by: py * rowStride)
                    let nextRowPtr = luma.advanced(by: (py + 1) * rowStride)
                    var px = cx0
                    while px < cx1 {
                        let c = Int(rowPtr[px])
                        let dx = abs(Int(rowPtr[px + 2]) - c)
                        let dy = abs(Int(nextRowPtr[px]) - c)
                        // Burned-in subtitle strokes have sharp outline-to-fill contrast (dx + dy >= 46)
                        if dx + dy >= 46 {
                            cellHits += 1
                        }
                        cellCount += 1
                        px += stepX
                    }
                    py += stepY
                }

                let ratio = cellCount > 0 ? Float(cellHits) / Float(cellCount) : 0
                let quantized = UInt8(min(255, Int((ratio * 340.0).rounded())))
                bins[gr * gridCols + gc] = quantized
                if ratio >= 0.085 {
                    activeCells += 1
                }
                totalHits += cellHits
                totalSamples += cellCount
            }
        }

        let totalDensity = totalSamples > 0 ? Float(totalHits) / Float(totalSamples) : 0
        let activeRatio = Float(activeCells) / Float(gridCols * gridRows)
        return ROIGlyphEdgeSignature(
            bins: bins,
            activeCellRatio: activeRatio,
            totalEdgeDensity: totalDensity
        )
    }

    /// Computes normalized L1 distance (`0...1`) between two `32x8` glyph-edge signatures.
    nonisolated static func signatureDistance(_ a: ROIGlyphEdgeSignature, _ b: ROIGlyphEdgeSignature) -> Float {
        guard !a.bins.isEmpty, a.bins.count == b.bins.count else { return 1.0 }
        var diffSum = 0
        for i in 0..<a.bins.count {
            diffSum += abs(Int(a.bins[i]) - Int(b.bins[i]))
        }
        return Float(diffSum) / Float(a.bins.count * 255)
    }

    /// Maps top-left normalized `zone` into raw unrotated buffer space when `preferredTransform` carries a 90/180/270 rotation.
    private nonisolated static func mappedTopLeftROIRect(
        zone: HardsubCropZone,
        preferredTransform: CGAffineTransform
    ) -> CGRect {
        let r = zone.normalizedTopLeftRect
        guard !preferredTransform.isIdentity else { return r }
        let angle = atan2(preferredTransform.b, preferredTransform.a)
        let deg = ((angle * 180.0 / .pi).rounded() + 360.0).truncatingRemainder(dividingBy: 360.0)
        if abs(deg - 90) < 20 {
            return CGRect(x: r.minY, y: 1.0 - r.maxX, width: r.height, height: r.width)
        } else if abs(deg - 180) < 20 {
            return CGRect(x: 1.0 - r.maxX, y: 1.0 - r.maxY, width: r.width, height: r.height)
        } else if abs(deg - 270) < 20 {
            return CGRect(x: 1.0 - r.maxY, y: r.minX, width: r.height, height: r.width)
        }
        return r
    }

    /// Renders ONLY the Y-flipped subtitle ROI strip from `pixelBuffer` into a pre-cropped `CGImage` (4.5x less GPU work than full-frame!).
    nonisolated static func cgImageForROI(
        from pixelBuffer: CVPixelBuffer,
        zone: HardsubCropZone,
        preferredTransform: CGAffineTransform = .identity
    ) -> CGImage? {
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
        let ext = ci.extent
        guard ext.width >= 64, ext.height >= 64 else { return nil }
        let norm = zone.normalizedTopLeftRect
        // CoreImage uses bottom-left origin -> flip Y axis (`1.0 - norm.maxY`)!
        let ciCrop = CGRect(
            x: floor(ext.minX + norm.minX * ext.width),
            y: floor(ext.minY + (1.0 - norm.maxY) * ext.height),
            width: floor(norm.width * ext.width),
            height: floor(norm.height * ext.height)
        ).intersection(ext)
        guard ciCrop.width >= 32, ciCrop.height >= 16 else { return nil }
        return sharedCIContext.createCGImage(ci, from: ciCrop)
    }

    /// Captures ONLY the ROI strip of a VLC drawable `UIView` at `scale = 1.0` (15x lighter than `@3x` full-screen `drawHierarchy`).
    @MainActor
    static func captureVLCROICGImage(from view: UIView, zone: HardsubCropZone) -> CGImage? {
        let bounds = view.bounds
        guard bounds.width > 48, bounds.height > 48 else { return nil }
        let norm = zone.normalizedTopLeftRect
        let roiRect = CGRect(
            x: floor(bounds.minX + norm.minX * bounds.width),
            y: floor(bounds.minY + norm.minY * bounds.height),
            width: max(32, floor(norm.width * bounds.width)),
            height: max(20, floor(norm.height * bounds.height))
        )
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        let renderer = UIGraphicsImageRenderer(size: roiRect.size, format: fmt)
        let img = renderer.image { _ in
            let drawRect = CGRect(
                x: -roiRect.minX,
                y: -roiRect.minY,
                width: bounds.width,
                height: bounds.height
            )
            view.drawHierarchy(in: drawRect, afterScreenUpdates: false)
        }
        return img.cgImage
    }

    /// Crops `cgImage` to `zone` (unless `isPreCroppedROI == true`) and runs Vision `.accurate` OCR returning clean joined hardsub text.
    nonisolated static func recognizeHardsub(
        in cgImage: CGImage,
        zone: HardsubCropZone,
        language: HardsubSourceLanguage,
        effectiveLanguages: [String]? = nil,
        isPreCroppedROI: Bool = false
    ) -> String? {
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let targetCG: CGImage
        if isPreCroppedROI {
            guard w >= 32, h >= 16 else { return nil }
            targetCG = cgImage
        } else {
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
            targetCG = cropped
        }

        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = effectiveLanguages ?? language.recognitionLanguages
        req.minimumTextHeight = 0.048

        let handler = VNImageRequestHandler(cgImage: targetCG, options: [:])
        do {
            try handler.perform([req])
        } catch {
            return nil
        }
        guard let obs = req.results, !obs.isEmpty else { return nil }

        let lines: [(y: CGFloat, text: String)] = obs.compactMap { item in
            guard let top = item.topCandidates(1).first, top.confidence >= 0.40 else { return nil }
            let clean = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= 140 else { return nil }
            if clean.count == 1 && clean.unicodeScalars.allSatisfy({ $0.isASCII }) { return nil }
            return (item.boundingBox.midY, clean)
        }
        guard !lines.isEmpty else { return nil }

        let sorted = lines.sorted { $0.y > $1.y }
        let joined = sorted.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    /// Runs 2-stage on-device `PP-OCRv6` (`detectAndRecognizePPOCRBlocks` + tight-band `recognizeTextPPOCR` fallback) on the subtitle ROI strip.
    nonisolated static func recognizeHardsubPPOCR(
        in cgImage: CGImage,
        zone: HardsubCropZone,
        isPreCroppedROI: Bool = false
    ) async -> String? {
        let ppInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("pp-ocrv6-onnx")
        }
        guard ppInstalled else { return nil }

        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let targetROI: CGImage
        if isPreCroppedROI {
            guard w >= 32, h >= 16 else { return nil }
            targetROI = cgImage
        } else {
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
            targetROI = cropped
        }

        // 1. Primary 2-stage DBNet + CTC PP-OCRv6 detection on the ROI band (handles 1-line and 2-line hardsubs accurately)
        let detectedBlocks = await LocalAIRuntimeEngine.shared.detectAndRecognizePPOCRBlocks(
            cgImage: targetROI,
            maxSide: 736
        )
        let validBlocks: [LocalPPOCRDetectedBlock] = detectedBlocks.compactMap { blk in
            guard blk.confidence >= 0.44 else { return nil }
            let clean = blk.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= 140 else { return nil }
            if clean.count == 1 && clean.unicodeScalars.allSatisfy({ $0.isASCII }) { return nil }
            return LocalPPOCRDetectedBlock(normalizedRect: blk.normalizedRect, text: clean, confidence: blk.confidence)
        }
        if !validBlocks.isEmpty {
            let sorted = validBlocks.sorted { a, b in
                if abs(a.normalizedRect.midY - b.normalizedRect.midY) > 0.14 {
                    return a.normalizedRect.midY < b.normalizedRect.midY
                }
                return a.normalizedRect.minX < b.normalizedRect.minX
            }
            var rows: [[LocalPPOCRDetectedBlock]] = []
            for blk in sorted {
                if let lastRow = rows.last,
                   let anchor = lastRow.first,
                   abs(blk.normalizedRect.midY - anchor.normalizedRect.midY) <= 0.14 {
                    rows[rows.count - 1].append(blk)
                } else {
                    rows.append([blk])
                }
            }
            let joined = rows
                .map { row in row.sorted { $0.normalizedRect.minX < $1.normalizedRect.minX }.map(\.text).joined(separator: " ") }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                return joined
            }
        }

        // 2. Fallback direct CTC recognition on central subtitle band when a single wide line fills the crop
        let roiW = CGFloat(targetROI.width)
        let roiH = CGFloat(targetROI.height)
        let bandRect = CGRect(
            x: floor(roiW * 0.06),
            y: floor(roiH * 0.28),
            width: floor(roiW * 0.88),
            height: floor(roiH * 0.56)
        ).intersection(CGRect(x: 0, y: 0, width: roiW, height: roiH))
        guard bandRect.width >= 48, bandRect.height >= 16,
              let subCrop = targetROI.cropping(to: bandRect),
              let pp = await LocalAIRuntimeEngine.shared.recognizeTextPPOCR(cgImage: subCrop),
              pp.confidence >= 0.54,
              pp.text.count >= 2 else {
            return nil
        }
        return pp.text
    }

    /// Multi-mode (`Auto Vision + PP-OCRv6` / `PP-OCRv6 Cục bộ` / `Apple Vision`) hardsub recognizer.
    nonisolated static func recognizeHardsubWithLocalFallback(
        in cgImage: CGImage,
        zone: HardsubCropZone,
        language: HardsubSourceLanguage,
        effectiveLanguages: [String]? = nil,
        isPreCroppedROI: Bool = false,
        engineMode: HardsubOCREngineMode = .autoHybrid
    ) async -> String? {
        switch engineMode {
        case .appleVision:
            return recognizeHardsub(
                in: cgImage,
                zone: zone,
                language: language,
                effectiveLanguages: effectiveLanguages,
                isPreCroppedROI: isPreCroppedROI
            )

        case .ppocrLocal:
            if language != .vietnamese,
               let ppText = await recognizeHardsubPPOCR(in: cgImage, zone: zone, isPreCroppedROI: isPreCroppedROI) {
                return ppText
            }
            return recognizeHardsub(
                in: cgImage,
                zone: zone,
                language: language,
                effectiveLanguages: effectiveLanguages,
                isPreCroppedROI: isPreCroppedROI
            )

        case .autoHybrid:
            if let visionText = recognizeHardsub(
                in: cgImage,
                zone: zone,
                language: language,
                effectiveLanguages: effectiveLanguages,
                isPreCroppedROI: isPreCroppedROI
            ) {
                return visionText
            }
            guard language != .vietnamese else { return nil }
            return await recognizeHardsubPPOCR(in: cgImage, zone: zone, isPreCroppedROI: isPreCroppedROI)
        }
    }

    nonisolated static func cgImage(from pixelBuffer: CVPixelBuffer, preferredTransform: CGAffineTransform = .identity) -> CGImage? {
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

    /// Fast `32x8` edge-energy fingerprint on a pre-cropped or full `CGImage` (used for VLC & batch `AVAssetImageGenerator`).
    nonisolated static func roiLumaFingerprint(
        cgImage: CGImage,
        zone: HardsubCropZone,
        isPreCroppedROI: Bool = false
    ) -> [UInt8] {
        let target: CGImage
        if isPreCroppedROI {
            target = cgImage
        } else {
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
            target = cropped
        }
        let gw = 32
        let gh = 8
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
        ctx.draw(target, in: CGRect(x: 0, y: 0, width: gw, height: gh))
        return pixels
    }

    nonisolated static func lumaDiff(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 255.0 }
        var sum = 0
        var maxCellDiff = 0
        for i in 0..<a.count {
            let d = abs(Int(a[i]) - Int(b[i]))
            sum += d
            if d > maxCellDiff { maxCellDiff = d }
        }
        let mean = Double(sum) / Double(a.count)
        return max(mean, Double(maxCellDiff) * 0.22)
    }

    nonisolated static func textSimilarity(_ a: String, _ b: String) -> Double {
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

    nonisolated static func normalizeForComparison(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: #"[\s\p{P}]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Classifies dominant CJK script markers for guarded `.auto` Vision language narrowing.
    nonisolated static func classifyCJKScript(in text: String) -> String? {
        var hasKana = false
        var hasHangul = false
        var hanCount = 0
        var asciiAlphaCount = 0
        var totalLetters = 0

        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x309F).contains(v) || (0x30A0...0x30FF).contains(v) {
                hasKana = true
                totalLetters += 1
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) {
                hasHangul = true
                totalLetters += 1
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                hanCount += 1
                totalLetters += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) {
                asciiAlphaCount += 1
                totalLetters += 1
            }
        }
        guard totalLetters >= 2 else { return nil }
        // Never classify mostly-Latin title/credit lines as locking out CJK!
        if Double(asciiAlphaCount) / Double(totalLetters) > 0.70 {
            return nil
        }
        if hasHangul { return "ko" }
        if hasKana { return "ja" }
        if hanCount >= 2 { return "zh" }
        return nil
    }
}

// MARK: - Live Rolling 4.5 Hz + Ahead-of-Playhead HLS Lookahead & Batch Hardsub OCR Engine

@MainActor
@Observable
final class CinemaHardsubOCREngine {
    var isLiveRunning = false
    var isBatchExtracting = false
    var cropZone: HardsubCropZone = .bottom24 {
        didSet {
            lastEdgeSignature = .empty
            lastAuxEdgeSignature = .empty
        }
    }
    var sourceLanguage: HardsubSourceLanguage = .auto {
        didSet {
            resetAutoLanguageNarrowing()
        }
    }
    var ocrEngineMode: HardsubOCREngineMode = {
        if let raw = UserDefaults.standard.string(forKey: HardsubOCREngineMode.userDefaultsKey),
           let saved = HardsubOCREngineMode(rawValue: raw) {
            return saved
        }
        return .autoHybrid
    }() {
        didSet {
            UserDefaults.standard.set(ocrEngineMode.rawValue, forKey: HardsubOCREngineMode.userDefaultsKey)
            lastEdgeSignature = .empty
            lastAuxEdgeSignature = .empty
        }
    }
    var preferLocalOnDeviceTranslation: Bool = UserDefaults.standard.bool(forKey: "meine.cinema.hardsubPreferLocalAI") {
        didSet {
            UserDefaults.standard.set(preferLocalOnDeviceTranslation, forKey: "meine.cinema.hardsubPreferLocalAI")
        }
    }
    var liveAITranslate = true
    var translationEngine: LiveSTTTranslationEngine = .aiHybrid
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
    @ObservationIgnored private var auxLookaheadTask: Task<Void, Never>?
    @ObservationIgnored private var batchTask: Task<Void, Never>?
    @ObservationIgnored private var videoOutput: AVPlayerItemVideoOutput?
    @ObservationIgnored private weak var attachedItem: AVPlayerItem?
    @ObservationIgnored private var transformLoadedForItemID: ObjectIdentifier?
    @ObservationIgnored private var attachedTransform: CGAffineTransform = .identity

    // Single auxiliary muted lookahead HLS AVPlayer mutex (disabled in Shorts & under serious thermal state)
    @ObservationIgnored private var auxPlayer: AVPlayer?
    @ObservationIgnored private var auxVideoOutput: AVPlayerItemVideoOutput?
    @ObservationIgnored private var auxStreamKey: String = ""

    @ObservationIgnored private var lastEdgeSignature: ROIGlyphEdgeSignature = .empty
    @ObservationIgnored private var lastAuxEdgeSignature: ROIGlyphEdgeSignature = .empty
    @ObservationIgnored private var lastFingerprint: [UInt8] = []
    @ObservationIgnored private var translationCache: [String: String] = [:]
    @ObservationIgnored private var translationOrder: [String] = []
    @ObservationIgnored private var inFlightTranslations: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var pendingCuesForOriginal: [String: [SubtitleCue]] = [:]
    @ObservationIgnored private var recentDialogueHistory: [(source: String, translated: String)] = []
    @ObservationIgnored private var translationContextProvider: (@MainActor () -> LiveSTTTranslationContext)?

    // Guarded `.auto` language narrowing counters
    @ObservationIgnored private var autoScriptCounts: [String: Int] = [:]
    @ObservationIgnored private var narrowedRecognitionLanguages: [String]? = nil

    @ObservationIgnored private nonisolated(unsafe) var resignObserver: NSObjectProtocol?

    init() {
        resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Synchronously halt Metal CIContext OCR & flush pending SRT edits BEFORE iOS enters background/PiP!
            MainActor.assumeIsolated {
                SubtitleEditStore.flushPendingSaves()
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

    func setTranslationContextProvider(_ provider: (@MainActor () -> LiveSTTTranslationContext)?) {
        translationContextProvider = provider
    }

    private func resetAutoLanguageNarrowing() {
        autoScriptCounts.removeAll()
        narrowedRecognitionLanguages = nil
    }

    private func effectiveRecognitionLanguages() -> [String] {
        if sourceLanguage == .auto, let narrowed = narrowedRecognitionLanguages {
            return narrowed
        }
        return sourceLanguage.recognitionLanguages
    }

    private func observeRecognizedLineForAutoNarrowing(_ text: String) {
        guard sourceLanguage == .auto, narrowedRecognitionLanguages == nil else { return }
        guard let script = HardsubOCRHelper.classifyCJKScript(in: text) else { return }
        let next = (autoScriptCounts[script] ?? 0) + 1
        autoScriptCounts[script] = next
        if script == "ko" && next >= 5 {
            narrowedRecognitionLanguages = ["ko-KR", "en-US"]
        } else if script == "ja" && next >= 5 {
            narrowedRecognitionLanguages = ["ja-JP", "en-US"]
        } else if script == "zh" && next >= 6 && (autoScriptCounts["ja"] ?? 0) == 0 {
            narrowedRecognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        }
    }

    private func cacheTranslation(_ translated: String, for original: String) {
        if translationCache[original] == nil {
            translationOrder.append(original)
            if translationOrder.count > 384 {
                let evict = translationOrder.removeFirst()
                translationCache.removeValue(forKey: evict)
            }
        }
        translationCache[original] = translated
    }

    private func recordDialogueHistory(source: String, translated: String) {
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !t.isEmpty else { return }
        if recentDialogueHistory.last?.source == s {
            recentDialogueHistory[recentDialogueHistory.count - 1] = (s, t)
        } else {
            recentDialogueHistory.append((s, t))
            if recentDialogueHistory.count > 6 {
                recentDialogueHistory.removeFirst(recentDialogueHistory.count - 6)
            }
        }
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
        playbackRate: (@MainActor () -> Double)? = nil,
        isScrubbing: (@MainActor () -> Bool)? = nil,
        lookaheadStreamProvider: (@MainActor () -> (url: URL?, headers: [String: String], allowLookahead: Bool))? = nil,
        aiConfigProvider: @escaping @MainActor () async -> AIGatewayConfig,
        onCueDiscovered: @escaping @MainActor (SubtitleCue, String?) -> Void
    ) {
        stopLive()
        isLiveRunning = true
        lastEdgeSignature = .empty
        lastAuxEdgeSignature = .empty
        lastFingerprint = []
        resetAutoLanguageNarrowing()
        liveOriginalText = ""
        liveTranslatedText = ""
        statusMessage = "Đang quét phụ đề cứng 4.5Hz + AI…"

        if !usingVLC() {
            attachVideoOutputIfNeeded(to: playerProvider().currentItem)
        }

        if let lookaheadStreamProvider {
            startAuxiliaryHLSLookaheadLoop(
                usingVLC: usingVLC,
                currentTime: currentTime,
                isPlaying: isPlaying,
                playbackRate: playbackRate ?? { 1.0 },
                isScrubbing: isScrubbing ?? { false },
                streamProvider: lookaheadStreamProvider,
                aiConfigProvider: aiConfigProvider,
                onCueDiscovered: onCueDiscovered
            )
        }

        liveTask = Task { [weak self] in
            guard let self else { return }
            var activeCueStart: Double = 0
            var activeCueText: String = ""
            var activeCueID: Int = Int(Date().timeIntervalSince1970 * 10) & 0x7FFFF
            var consecutiveBlankTicks: Int = 0
            var ticksSinceLastOCR: Int = 0

            while !Task.isCancelled && self.isLiveRunning {
                try? await Task.sleep(nanoseconds: 220_000_000) // ~4.55 Hz high-cadence scan
                guard !Task.isCancelled && self.isLiveRunning else { break }
                guard UIApplication.shared.applicationState == .active else { continue }
                if isScrubbing?() == true { continue }
                guard isPlaying() else { continue }

                let t = currentTime()
                let zone = self.cropZone
                let lang = self.sourceLanguage
                let effLangs = self.effectiveRecognitionLanguages()
                let ocrMode = self.ocrEngineMode

                var roiCG: CGImage? = nil
                var frameLooksBlank = false
                var frameUnchanged = false

                if usingVLC() {
                    if let view = vlcDrawable(),
                       let captured = HardsubOCRHelper.captureVLCROICGImage(from: view, zone: zone) {
                        let prevFP = self.lastFingerprint
                        let nextFP = HardsubOCRHelper.roiLumaFingerprint(cgImage: captured, zone: zone, isPreCroppedROI: true)
                        self.lastFingerprint = nextFP
                        if !prevFP.isEmpty && HardsubOCRHelper.lumaDiff(prevFP, nextFP) < 3.4 && ticksSinceLastOCR < 7 {
                            frameUnchanged = true
                        } else {
                            roiCG = captured
                        }
                    } else {
                        continue
                    }
                } else {
                    let curItem = playerProvider().currentItem
                    self.attachVideoOutputIfNeeded(to: curItem)
                    await self.ensurePreferredTransformLoadedOnce(for: curItem)
                    guard let output = self.videoOutput else { continue }
                    let hostTime = output.itemTime(forHostTime: CACurrentMediaTime())
                    guard output.hasNewPixelBuffer(forItemTime: hostTime),
                          let pb = output.copyPixelBuffer(forItemTime: hostTime, itemTimeForDisplay: nil) else {
                        continue
                    }

                    let tr = self.attachedTransform
                    let prevSig = self.lastEdgeSignature
                    if let sig = HardsubOCRHelper.computeROIGlyphEdgeSignature(
                        pixelBuffer: pb,
                        zone: zone,
                        preferredTransform: tr
                    ) {
                        self.lastEdgeSignature = sig
                        if sig.isBlankDialogueFree {
                            frameLooksBlank = true
                        } else if !prevSig.bins.isEmpty
                            && !activeCueText.isEmpty
                            && HardsubOCRHelper.signatureDistance(prevSig, sig) < 0.032
                            && ticksSinceLastOCR < 7 {
                            frameUnchanged = true
                        } else {
                            roiCG = HardsubOCRHelper.cgImageForROI(from: pb, zone: zone, preferredTransform: tr)
                        }
                    } else {
                        roiCG = HardsubOCRHelper.cgImageForROI(from: pb, zone: zone, preferredTransform: tr)
                    }
                }

                if frameUnchanged {
                    ticksSinceLastOCR += 1
                    continue
                }

                if frameLooksBlank {
                    consecutiveBlankTicks += 1
                    if consecutiveBlankTicks >= 1 && !activeCueText.isEmpty {
                        let finalCue = SubtitleCue(
                            id: activeCueID,
                            start: activeCueStart,
                            end: max(t, activeCueStart + 0.55),
                            text: activeCueText
                        )
                        onCueDiscovered(finalCue, self.translationCache[activeCueText])
                        activeCueText = ""
                        self.liveOriginalText = ""
                        self.liveTranslatedText = ""
                        self.liveCaptionKey = ""
                    }
                    continue
                }

                guard let cg = roiCG else { continue }
                ticksSinceLastOCR = 0
                let recognized: String? = await Task.detached(priority: .userInitiated) {
                    await HardsubOCRHelper.recognizeHardsubWithLocalFallback(
                        in: cg,
                        zone: zone,
                        language: lang,
                        effectiveLanguages: effLangs,
                        isPreCroppedROI: true,
                        engineMode: ocrMode
                    )
                }.value

                guard !Task.isCancelled && self.isLiveRunning else { break }

                guard let text = recognized else {
                    consecutiveBlankTicks += 1
                    if consecutiveBlankTicks >= 2 && !activeCueText.isEmpty {
                        let finalCue = SubtitleCue(
                            id: activeCueID,
                            start: activeCueStart,
                            end: max(t, activeCueStart + 0.55),
                            text: activeCueText
                        )
                        onCueDiscovered(finalCue, self.translationCache[activeCueText])
                        activeCueText = ""
                        self.liveOriginalText = ""
                        self.liveTranslatedText = ""
                        self.liveCaptionKey = ""
                    }
                    continue
                }

                consecutiveBlankTicks = 0
                self.observeRecognizedLineForAutoNarrowing(text)

                let sim = HardsubOCRHelper.textSimilarity(activeCueText, text)
                if !activeCueText.isEmpty && sim >= 0.78 {
                    // Keep active subtitle on screen; if translation finished in background, sync it
                    if self.liveTranslatedText.isEmpty, let hit = self.translationCache[activeCueText] ?? self.translationCache[text] {
                        self.liveTranslatedText = hit
                    }
                    continue
                }

                // Commit previous cue with exact end time before displaying the new line
                if !activeCueText.isEmpty {
                    let prevCue = SubtitleCue(
                        id: activeCueID,
                        start: activeCueStart,
                        end: max(t, activeCueStart + 0.45),
                        text: activeCueText
                    )
                    onCueDiscovered(prevCue, self.translationCache[activeCueText])
                }

                activeCueID &+= 1
                activeCueStart = max(0, t - 0.14)
                activeCueText = text
                self.liveOriginalText = text
                self.liveCaptionKey = "hs-\(activeCueID)-\(Int(activeCueStart * 10))"

                let immediateCue = SubtitleCue(id: activeCueID, start: activeCueStart, end: activeCueStart + 2.8, text: text)
                if let cached = self.translationCache[text] {
                    self.liveTranslatedText = cached
                    onCueDiscovered(immediateCue, cached)
                } else {
                    self.liveTranslatedText = ""
                    onCueDiscovered(immediateCue, nil)
                    if self.liveAITranslate {
                        self.enqueueLineTranslation(
                            cue: immediateCue,
                            aiConfigProvider: aiConfigProvider,
                            onTranslated: onCueDiscovered
                        )
                    }
                }
            }
        }
    }

    // MARK: - Sequential Forward Muted Auxiliary HLS Lookahead (`[t + 3.5s .. t + 10.5s]`, Zero Seek Loop!)

    private func startAuxiliaryHLSLookaheadLoop(
        usingVLC: @escaping @MainActor () -> Bool,
        currentTime: @escaping @MainActor () -> Double,
        isPlaying: @escaping @MainActor () -> Bool,
        playbackRate: @escaping @MainActor () -> Double,
        isScrubbing: @escaping @MainActor () -> Bool,
        streamProvider: @escaping @MainActor () -> (url: URL?, headers: [String: String], allowLookahead: Bool),
        aiConfigProvider: @escaping @MainActor () async -> AIGatewayConfig,
        onCueDiscovered: @escaping @MainActor (SubtitleCue, String?) -> Void
    ) {
        auxLookaheadTask?.cancel()
        auxLookaheadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var auxOpenText: String = ""
            var auxOpenStart: Double = 0
            var auxCueSeq: Int = 500_000
            var lastRepositionAt: Date = .distantPast
            var auxBlankTicks: Int = 0

            while !Task.isCancelled && self.isLiveRunning {
                try? await Task.sleep(nanoseconds: 240_000_000)
                guard !Task.isCancelled && self.isLiveRunning else { break }
                guard UIApplication.shared.applicationState == .active else {
                    self.auxPlayer?.pause()
                    continue
                }

                // Thermal & mode safety gate
                if ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
                    self.teardownAuxiliaryLookaheadPlayer()
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    continue
                }
                if usingVLC() || isScrubbing() || !isPlaying() {
                    self.auxPlayer?.pause()
                    continue
                }

                let info = streamProvider()
                guard info.allowLookahead,
                      let streamURL = info.url,
                      HLSAdCleaner.isHLSURL(streamURL) else {
                    self.teardownAuxiliaryLookaheadPlayer()
                    continue
                }
                // Only run lookahead on VOD HLS (live IPTV streams have no future segments!)
                if let table = MeineHLSResourceLoader.shared.segmentTable(forStreamURL: streamURL), !table.isVOD {
                    self.teardownAuxiliaryLookaheadPlayer()
                    continue
                }

                self.ensureAuxiliaryLookaheadPlayer(for: streamURL, headers: info.headers)
                guard let aux = self.auxPlayer,
                      let auxItem = aux.currentItem,
                      auxItem.status == .readyToPlay,
                      let auxOut = self.auxVideoOutput else {
                    continue
                }

                let mainT = max(0, currentTime())
                let auxT = max(0, aux.currentTime().seconds.isFinite ? aux.currentTime().seconds : 0)
                let desiredScanRate = Float(min(2.25, max(1.65, playbackRate() + 0.55)))

                // Reposition ONLY when out of window `[mainT + 1.6s .. mainT + 22s]`, with 2.2s cooldown (never seek-loop!)
                if (auxT < mainT + 1.6 || auxT > mainT + 22.0) && Date().timeIntervalSince(lastRepositionAt) >= 2.2 {
                    lastRepositionAt = Date()
                    let target = CMTime(seconds: mainT + 3.8, preferredTimescale: 600)
                    let tol = CMTime(seconds: 0.5, preferredTimescale: 600)
                    _ = await aux.seek(to: target, toleranceBefore: tol, toleranceAfter: tol)
                    if aux.rate != desiredScanRate {
                        aux.rate = desiredScanRate
                    }
                    continue
                }

                // Horizon throttle: pause once `10.5s` ahead, resume smoothly when within `6.5s` ahead
                if auxT > mainT + 10.5 {
                    if aux.rate != 0 { aux.pause() }
                    continue
                } else if aux.rate == 0 && auxT <= mainT + 7.5 {
                    aux.rate = desiredScanRate
                } else if aux.rate > 0 && abs(aux.rate - desiredScanRate) > 0.1 {
                    aux.rate = desiredScanRate
                }

                let itemTime = auxOut.itemTime(forHostTime: CACurrentMediaTime())
                guard auxOut.hasNewPixelBuffer(forItemTime: itemTime),
                      let pb = auxOut.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) else {
                    continue
                }

                let cueTimestamp = itemTime.seconds.isFinite && itemTime.seconds > 0 ? itemTime.seconds : auxT
                let zone = self.cropZone
                let lang = self.sourceLanguage
                let effLangs = self.effectiveRecognitionLanguages()
                let ocrMode = self.ocrEngineMode
                let prevSig = self.lastAuxEdgeSignature

                if let sig = HardsubOCRHelper.computeROIGlyphEdgeSignature(pixelBuffer: pb, zone: zone) {
                    self.lastAuxEdgeSignature = sig
                    if sig.isBlankDialogueFree {
                        auxBlankTicks += 1
                        if auxBlankTicks >= 1 && !auxOpenText.isEmpty {
                            auxCueSeq &+= 1
                            let committed = SubtitleCue(
                                id: auxCueSeq,
                                start: auxOpenStart,
                                end: max(cueTimestamp, auxOpenStart + 0.65),
                                text: auxOpenText
                            )
                            onCueDiscovered(committed, self.translationCache[auxOpenText])
                            auxOpenText = ""
                        }
                        continue
                    }
                    if !prevSig.bins.isEmpty && !auxOpenText.isEmpty && HardsubOCRHelper.signatureDistance(prevSig, sig) < 0.034 {
                        continue
                    }
                }

                guard let roiCG = HardsubOCRHelper.cgImageForROI(from: pb, zone: zone) else { continue }
                let recognized: String? = await Task.detached(priority: .utility) {
                    await HardsubOCRHelper.recognizeHardsubWithLocalFallback(
                        in: roiCG,
                        zone: zone,
                        language: lang,
                        effectiveLanguages: effLangs,
                        isPreCroppedROI: true,
                        engineMode: ocrMode
                    )
                }.value

                guard !Task.isCancelled && self.isLiveRunning else { break }

                guard let text = recognized else {
                    auxBlankTicks += 1
                    if auxBlankTicks >= 2 && !auxOpenText.isEmpty {
                        auxCueSeq &+= 1
                        let committed = SubtitleCue(
                            id: auxCueSeq,
                            start: auxOpenStart,
                            end: max(cueTimestamp, auxOpenStart + 0.65),
                            text: auxOpenText
                        )
                        onCueDiscovered(committed, self.translationCache[auxOpenText])
                        auxOpenText = ""
                    }
                    continue
                }

                auxBlankTicks = 0
                self.observeRecognizedLineForAutoNarrowing(text)

                if !auxOpenText.isEmpty && HardsubOCRHelper.textSimilarity(auxOpenText, text) >= 0.78 {
                    continue
                }

                if !auxOpenText.isEmpty {
                    auxCueSeq &+= 1
                    let prevCommitted = SubtitleCue(
                        id: auxCueSeq,
                        start: auxOpenStart,
                        end: max(cueTimestamp, auxOpenStart + 0.55),
                        text: auxOpenText
                    )
                    onCueDiscovered(prevCommitted, self.translationCache[auxOpenText])
                }

                auxOpenStart = max(0, cueTimestamp - 0.12)
                auxOpenText = text
                auxCueSeq &+= 1
                let lookaheadCue = SubtitleCue(
                    id: auxCueSeq,
                    start: auxOpenStart,
                    end: auxOpenStart + 2.8,
                    text: text
                )
                if let cached = self.translationCache[text] {
                    onCueDiscovered(lookaheadCue, cached)
                } else {
                    onCueDiscovered(lookaheadCue, nil)
                    if self.liveAITranslate {
                        self.enqueueLineTranslation(
                            cue: lookaheadCue,
                            aiConfigProvider: aiConfigProvider,
                            onTranslated: onCueDiscovered
                        )
                    }
                }
            }
        }
    }

    private func ensureAuxiliaryLookaheadPlayer(for streamURL: URL, headers: [String: String]) {
        let key = streamURL.absoluteString
        if auxStreamKey == key, auxPlayer != nil { return }
        teardownAuxiliaryLookaheadPlayer()
        auxStreamKey = key

        let safeHeaders = MeineHLSResourceLoader.segmentSafeHeaders(from: headers, for: streamURL)
        var assetOpts: [String: Any] = [:]
        if !safeHeaders.isEmpty {
            assetOpts["AVURLAssetHTTPHeaderFieldsKey"] = safeHeaders
        }
        let asset = AVURLAsset(url: streamURL, options: assetOpts.isEmpty ? nil : assetOpts)
        if MeineHLSResourceLoader.isCustomHLSScheme(streamURL) {
            asset.resourceLoader.setDelegate(MeineHLSResourceLoader.shared, queue: MeineHLSResourceLoader.shared.loaderQueue)
        }
        let item = AVPlayerItem(asset: asset)
        item.preferredPeakBitRate = 900_000
        item.preferredForwardBufferDuration = 8.0

        let outAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        ]
        let out = AVPlayerItemVideoOutput(pixelBufferAttributes: outAttrs)
        item.add(out)

        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.automaticallyWaitsToMinimizeStalling = true
        if #available(iOS 15.0, *) {
            player.audiovisualBackgroundPlaybackPolicy = .pauses
        }
        self.auxVideoOutput = out
        self.auxPlayer = player
    }

    private func teardownAuxiliaryLookaheadPlayer() {
        auxPlayer?.pause()
        if let out = auxVideoOutput, let item = auxPlayer?.currentItem {
            item.remove(out)
        }
        auxPlayer?.replaceCurrentItem(with: nil)
        auxVideoOutput = nil
        auxPlayer = nil
        auxStreamKey = ""
        lastAuxEdgeSignature = .empty
    }

    // MARK: - Non-Cancelling Concurrent Line Translation (`inFlightTranslations`, Instant Google + Contextual AI Upgrade)

    private func enqueueLineTranslation(
        cue: SubtitleCue,
        aiConfigProvider: @escaping @MainActor () async -> AIGatewayConfig,
        onTranslated: @escaping @MainActor (SubtitleCue, String?) -> Void
    ) {
        let line = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }

        if let cached = translationCache[line] {
            onTranslated(cue, cached)
            return
        }

        // Coalesce identical lines discovered by lookahead & live scanner without ever cancelling!
        pendingCuesForOriginal[line, default: []].append(cue)
        if inFlightTranslations[line] != nil {
            return
        }

        // Bound concurrency to 8 simultaneous lines; evict oldest key reference without cancelling if over cap
        if inFlightTranslations.count >= 8, let oldestKey = inFlightTranslations.keys.first {
            inFlightTranslations.removeValue(forKey: oldestKey)
        }

        let targetLang = targetLanguage
        let preferredEngine = translationEngine
        let forceLocalAI = preferLocalOnDeviceTranslation
        let sourceLangTitle = sourceLanguage == .auto ? "Ngôn ngữ gốc trong phim" : sourceLanguage.title
        let historySnap = recentDialogueHistory
        let ctxSnap = translationContextProvider?() ?? LiveSTTTranslationContext()

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.inFlightTranslations.removeValue(forKey: line)
                self.pendingCuesForOriginal.removeValue(forKey: line)
            }

            let cfg = await aiConfigProvider()
            guard !Task.isCancelled else { return }
            let engineRequestsLocal = forceLocalAI
                || preferredEngine.rawValue.lowercased().contains("local")
                || preferredEngine.title.localizedCaseInsensitiveContains("cục bộ")
                || (preferredEngine != .googleFast && preferredEngine != .ai && preferredEngine != .aiHybrid)
            let isLocalOnDevice = engineRequestsLocal
                || cfg.provider == .localOnDevice
                || ctxSnap.aiConfig.provider == .localOnDevice

            let hasAI: Bool = {
                if isLocalOnDevice || ctxSnap.hasConfiguredAI { return true }
                let trimmedKey = cfg.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedBase = cfg.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedModel = cfg.model.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmedBase.isEmpty && !trimmedModel.isEmpty && (!trimmedKey.isEmpty || cfg.allowsKeylessRequest)
            }()

            let effConfig: AIGatewayConfig = {
                if isLocalOnDevice {
                    let baseCfg = ctxSnap.hasConfiguredAI ? ctxSnap.aiConfig : cfg
                    return AIGatewayConfig(
                        provider: .localOnDevice,
                        baseURL: ProviderKind.localOnDevice.defaultBaseURL,
                        model: ProviderKind.localOnDevice.defaultModel,
                        apiKey: "",
                        deepLApiKey: baseCfg.deepLApiKey,
                        ttsVoiceID: baseCfg.ttsVoiceID,
                        useBearerAuth: false,
                        appendV1Suffix: false
                    )
                }
                return ctxSnap.hasConfiguredAI ? ctxSnap.aiConfig : cfg
            }()
            let effEngine = LiveAudioSubtitleEngine.resolveEffectiveTranslationEngine(
                preferred: preferredEngine,
                hasConfiguredAI: hasAI
            )

            // On-Device Local AI NMT path ("AI Cục bộ"): translate clean subtitle lines directly on device!
            if isLocalOnDevice && effEngine != .googleFast {
                do {
                    let subLines = line
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let segments = subLines.isEmpty ? [line] : subLines
                    let storyCtx = ctxSnap.storyContext ?? StoryAIContext(storyID: ctxSnap.movieTitle.isEmpty ? "hardsub" : ctxSnap.movieTitle)
                    let translatedSegments = try await AIGatewayClient.shared.translate(
                        segments: segments,
                        context: storyCtx,
                        using: effConfig,
                        targetLanguageName: targetLang.title
                    )
                    let joinedLocal = translatedSegments
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .joined(separator: "\n")
                    if !joinedLocal.isEmpty {
                        self.applyBroadcastTranslation(
                            line: line,
                            cue: cue,
                            translated: joinedLocal,
                            recordHistory: true,
                            onTranslated: onTranslated
                        )
                        return
                    }
                } catch {
                    if let batch = try? await NonAITranslator.translateGoogleWeb([line], targetLang: targetLang.rawValue),
                       let fallback = batch.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !fallback.isEmpty {
                        self.applyBroadcastTranslation(
                            line: line,
                            cue: cue,
                            translated: fallback,
                            recordHistory: true,
                            onTranslated: onTranslated
                        )
                    }
                    return
                }
            }

            // Stage 1 (`.googleFast` or `.aiHybrid`): ultra-fast ~100ms Google draft so subtitle never lags behind video!
            var appliedDraft = false
            if effEngine == .googleFast || effEngine == .aiHybrid {
                if let batch = try? await NonAITranslator.translateGoogleWeb([line], targetLang: targetLang.rawValue),
                   let draft = batch.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !draft.isEmpty {
                    appliedDraft = true
                    self.applyBroadcastTranslation(
                        line: line,
                        cue: cue,
                        translated: draft,
                        recordHistory: effEngine == .googleFast,
                        onTranslated: onTranslated
                    )
                }
            }

            // Stage 2 (`.ai` or `.aiHybrid`): character/context-aware AI refinement upgrading the cue in-place
            if effEngine == .ai || effEngine == .aiHybrid {
                do {
                    let aiText: String
                    if targetLang == .vi {
                        aiText = try await AIGatewayClient.shared.translateLiveSubtitle(
                            phrase: line,
                            sourceLanguage: sourceLangTitle,
                            movieTitle: ctxSnap.movieTitle,
                            context: ctxSnap.storyContext,
                            recentHistory: historySnap,
                            using: effConfig
                        )
                    } else {
                        let sys = "Bạn là biên dịch viên phụ đề phim chuyên nghiệp. Chỉ trả về duy nhất câu dịch sang \(targetLang.title), tự nhiên, ngắn gọn, không giải thích."
                        aiText = try await AIGatewayClient.shared.completePrompt(
                            system: sys,
                            user: line,
                            using: effConfig,
                            timeoutSeconds: 12
                        )
                    }
                    let cleanAI = aiText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanAI.isEmpty {
                        self.applyBroadcastTranslation(
                            line: line,
                            cue: cue,
                            translated: cleanAI,
                            recordHistory: true,
                            onTranslated: onTranslated
                        )
                    }
                } catch {
                    if !appliedDraft,
                       let batch = try? await NonAITranslator.translateGoogleWeb([line], targetLang: targetLang.rawValue),
                       let fallback = batch.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !fallback.isEmpty {
                        self.applyBroadcastTranslation(
                            line: line,
                            cue: cue,
                            translated: fallback,
                            recordHistory: true,
                            onTranslated: onTranslated
                        )
                    }
                }
            }
        }
        inFlightTranslations[line] = task
    }

    private func applyBroadcastTranslation(
        line: String,
        cue: SubtitleCue,
        translated: String,
        recordHistory: Bool,
        onTranslated: @MainActor (SubtitleCue, String) -> Void
    ) {
        let clean = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        cacheTranslation(clean, for: line)
        if recordHistory {
            recordDialogueHistory(source: line, translated: clean)
        }
        if liveOriginalText == line || HardsubOCRHelper.textSimilarity(liveOriginalText, line) >= 0.86 {
            liveTranslatedText = clean
            liveCaptionKey = "hs-tr-\(cue.id)-\(clean.hashValue & 0xFFFF)"
        }
        let waitingCues = pendingCuesForOriginal[line] ?? [cue]
        for c in waitingCues {
            onTranslated(c, clean)
        }
    }

    func stopLive() {
        isLiveRunning = false
        liveTask?.cancel()
        liveTask = nil
        auxLookaheadTask?.cancel()
        auxLookaheadTask = nil
        for (_, t) in inFlightTranslations {
            t.cancel()
        }
        inFlightTranslations.removeAll()
        pendingCuesForOriginal.removeAll()
        teardownAuxiliaryLookaheadPlayer()
        attachedTransform = .identity
        transformLoadedForItemID = nil
        lastEdgeSignature = .empty
        detachVideoOutput()
        SubtitleEditStore.flushPendingSaves()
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
        stepSeconds: Double = 1.0,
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
        let ocrMode = ocrEngineMode
        let step = max(0.5, min(stepSeconds, 3.0))

        batchTask = Task { [weak self] in
            guard let self else { return }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 960, height: 540)
            let tol = CMTime(seconds: 0.22, preferredTimescale: 600)
            generator.requestedTimeToleranceBefore = tol
            generator.requestedTimeToleranceAfter = tol

            var sampleTimes: [Double] = []
            var t = 0.4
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
                        if !prevFP.isEmpty && HardsubOCRHelper.lumaDiff(prevFP, nextFP) < 3.4 {
                            return (nextFP, nil, true)
                        }
                        let recognized = await HardsubOCRHelper.recognizeHardsubWithLocalFallback(
                            in: cg,
                            zone: zone,
                            language: lang,
                            engineMode: ocrMode
                        )
                        return (nextFP, recognized, false)
                    }.value
                    lastFP = fp

                    if unchanged {
                        if openText != nil { openEnd = sec + step }
                    } else if let text {
                        if let cur = openText, HardsubOCRHelper.textSimilarity(cur, text) >= 0.78 {
                            openEnd = sec + step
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
                self.statusMessage = "Không thấy phụ đề trong vùng \(zone.title)."
            } else {
                self.statusMessage = "Đã tạo \(extracted.count) câu SRT."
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

    private func ensurePreferredTransformLoadedOnce(for item: AVPlayerItem?) async {
        guard let item else { return }
        let oid = ObjectIdentifier(item)
        guard transformLoadedForItemID != oid else { return }
        transformLoadedForItemID = oid
        if let track = try? await item.asset.loadTracks(withMediaType: .video).first,
           let tr = try? await track.load(.preferredTransform) {
            attachedTransform = tr
        } else {
            attachedTransform = .identity
        }
    }

    private func attachVideoOutputIfNeeded(to item: AVPlayerItem?) {
        guard let item else { return }
        if attachedItem === item, videoOutput != nil { return }
        detachVideoOutput()
        // Bi-planar full-range YpCbCr (`420f`) avoids per-frame YUV->32BGRA conversion overhead and exposes Plane-0 Luma directly!
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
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
        transformLoadedForItemID = nil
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    private var nearestActiveCueID: Int? {
        let validIndices = filteredIndices.filter { editableCues.indices.contains($0) }
        guard !validIndices.isEmpty else { return nil }
        let t = currentPlaybackSeconds
        if let hitIdx = validIndices.first(where: { editableCues[$0].start <= t && t <= editableCues[$0].end }) {
            return editableCues[hitIdx].id
        }
        let nearestIdx = validIndices.min { a, b in
            let ca = editableCues[a]
            let cb = editableCues[b]
            let da = min(abs(ca.start - t), abs(ca.end - t))
            let db = min(abs(cb.start - t), abs(cb.end - t))
            return da < db
        }
        return nearestIdx.flatMap { editableCues.indices.contains($0) ? editableCues[$0].id : nil }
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
                        Text("Nạp SRT hoặc quét Hardsub.")
                    } actions: {
                        Button("Thêm câu tại \(TimeCodes.format(currentPlaybackSeconds))") {
                            addCueAtCurrentTime()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    let visibleRows: [(idx: Int, cueID: Int)] = filteredIndices.compactMap { idx in
                        guard editableCues.indices.contains(idx) else { return nil }
                        return (idx, editableCues[idx].id)
                    }
                    ScrollViewReader { proxy in
                        List {
                            ForEach(visibleRows, id: \.cueID) { row in
                                cueEditorRow(index: row.idx, cueID: row.cueID)
                                    .id(row.cueID)
                            }
                        }
                        .listStyle(.insetGrouped)
                        .meineCenterActiveItem(
                            proxy: proxy,
                            id: nearestActiveCueID,
                            totalCount: visibleRows.count,
                            trigger: searchQuery.isEmpty ? nearestActiveCueID : nil,
                            reduceMotion: reduceMotion
                        )
                    }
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

    private func liveCueIndex(for cueID: Int, fallback idx: Int) -> Int? {
        if editableCues.indices.contains(idx), editableCues[idx].id == cueID {
            return idx
        }
        return editableCues.firstIndex(where: { $0.id == cueID })
    }

    @ViewBuilder
    private func cueEditorRow(index idx: Int, cueID: Int) -> some View {
        if let resolvedIdx = liveCueIndex(for: cueID, fallback: idx),
           editableCues.indices.contains(resolvedIdx) {
            let cue = editableCues[resolvedIdx]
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
                            Text("#\(resolvedIdx + 1) · \(SRTExporter.formatTimestamp(cue.start)) → \(SRTExporter.formatTimestamp(cue.end))")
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
                        editableCues.removeAll { $0.id == cueID }
                        editableTranslations.removeValue(forKey: cueID)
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
                            guard let i = liveCueIndex(for: cueID, fallback: resolvedIdx),
                                  editableCues.indices.contains(i) else { return }
                            editableCues[i].start = max(0, editableCues[i].start - 0.2)
                        }.font(.caption2.monospacedDigit())
                        Button("+0.2s") {
                            guard let i = liveCueIndex(for: cueID, fallback: resolvedIdx),
                                  editableCues.indices.contains(i) else { return }
                            editableCues[i].start = min(editableCues[i].end - 0.2, editableCues[i].start + 0.2)
                        }.font(.caption2.monospacedDigit())
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Cuối:")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button("-0.2s") {
                            guard let i = liveCueIndex(for: cueID, fallback: resolvedIdx),
                                  editableCues.indices.contains(i) else { return }
                            editableCues[i].end = max(editableCues[i].start + 0.25, editableCues[i].end - 0.2)
                        }.font(.caption2.monospacedDigit())
                        Button("+0.2s") {
                            guard let i = liveCueIndex(for: cueID, fallback: resolvedIdx),
                                  editableCues.indices.contains(i) else { return }
                            editableCues[i].end += 0.2
                        }.font(.caption2.monospacedDigit())
                    }
                }
                .buttonStyle(.borderless)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Lời gốc")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Lời thoại gốc…", text: Binding(
                        get: {
                            guard let i = liveCueIndex(for: cueID, fallback: resolvedIdx),
                                  editableCues.indices.contains(i) else { return "" }
                            return editableCues[i].text
                        },
                        set: { newVal in
                            guard let i = liveCueIndex(for: cueID, fallback: resolvedIdx),
                                  editableCues.indices.contains(i) else { return }
                            editableCues[i].text = newVal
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
                        get: { editableTranslations[cueID] ?? "" },
                        set: { newVal in
                            let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty {
                                editableTranslations.removeValue(forKey: cueID)
                            } else {
                                editableTranslations[cueID] = newVal
                            }
                        }
                    ), axis: .vertical)
                    .font(.subheadline)
                    .textFieldStyle(.roundedBorder)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func addCueAtCurrentTime() {
        let nextID = (editableCues.map(\.id).max() ?? -1) + 1
        let start = max(0, currentPlaybackSeconds)
        let newCue = SubtitleCue(id: nextID, start: start, end: start + 3.0, text: "Lời thoại mới")
        editableCues.append(newCue)
        editableCues.sort { $0.start < $1.start }
    }
}

struct HardsubOCREnginePickerBar: View {
    @Bindable var hardsubOCR: CinemaHardsubOCREngine
    var accentColor: Color

    var body: some View {
        let localMgr = LocalAIModelManager.shared
        let ppInstalled = localMgr.installedPackIDs.contains("pp-ocrv6-onnx")

        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(HardsubOCREngineMode.allCases) { mode in
                        let selected = hardsubOCR.ocrEngineMode == mode
                        Button {
                            HapticTap.selection()
                            hardsubOCR.ocrEngineMode = mode
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: mode.symbol)
                                    .font(.caption2)
                                Text(mode.shortTitle)
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(selected ? .white : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                selected ? accentColor : Color.secondary.opacity(0.14),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        HapticTap.selection()
                        hardsubOCR.preferLocalOnDeviceTranslation.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "cpu.fill")
                                .font(.caption2)
                            Text("AI Cục bộ")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(hardsubOCR.preferLocalOnDeviceTranslation ? .white : .primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            hardsubOCR.preferLocalOnDeviceTranslation ? accentColor : Color.secondary.opacity(0.14),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if !ppInstalled {
                if let dlProg = localMgr.activeDownloads["pp-ocrv6-onnx"] {
                    ProgressView(value: dlProg)
                        .tint(accentColor)
                } else {
                    Button {
                        HapticTap.medium()
                        if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "pp-ocrv6-onnx" }) {
                            localMgr.downloadPack(pack)
                        }
                    } label: {
                        Label("Tải gói PP-OCRv6 Cục bộ (14.5 MB)", systemImage: "arrow.down.circle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

