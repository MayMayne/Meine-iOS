import CoreGraphics
import Foundation
import SwiftUI
import UIKit
import Vision

// MARK: - Lightweight On-Device OCR + Color-Matched Speech Bubble Mask + Text-Only AI Manga Translator

enum MangaTranslateBackend: String, CaseIterable, Identifiable, Codable, Sendable {
    case aiGateway
    case googleFree

    var id: String { rawValue }

    var label: String {
        switch self {
        case .aiGateway: return "AI đã kết nối (Văn phong truyện)"
        case .googleFree: return "Google Dịch miễn phí (0 token)"
        }
    }

    var shortLabel: String {
        switch self {
        case .aiGateway: return "AI"
        case .googleFree: return "Google"
        }
    }
}

enum MangaOCRSpeed: String, CaseIterable, Identifiable, Codable, Sendable {
    case fast
    case accurate

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fast: return "Nhanh (Tiết kiệm pin)"
        case .accurate: return "Chính xác (Nhật / Hàn / Trung)"
        }
    }
}

struct MangaTargetLanguage: Identifiable, Hashable, Sendable {
    let code: String
    let aiName: String
    let label: String
    var id: String { code }

    static let presets: [MangaTargetLanguage] = [
        MangaTargetLanguage(code: "vi", aiName: "tiếng Việt", label: "Tiếng Việt"),
        MangaTargetLanguage(code: "en", aiName: "English", label: "English"),
        MangaTargetLanguage(code: "zh-CN", aiName: "tiếng Trung Giản thể", label: "中文"),
        MangaTargetLanguage(code: "ja", aiName: "tiếng Nhật", label: "日本語"),
        MangaTargetLanguage(code: "ko", aiName: "tiếng Hàn", label: "한국어")
    ]

    static func forCode(_ code: String) -> MangaTargetLanguage {
        presets.first(where: { $0.code == code }) ?? presets[0]
    }
}

struct TranslatedBubble: Codable, Identifiable, Equatable, Sendable {
    var id: String
    /// Normalized `(0...1)` rect in top-left SwiftUI image coordinate space.
    var rect: CGRect
    var originalText: String
    var translatedText: String
    var bgR: Double
    var bgG: Double
    var bgB: Double
    var fgDark: Bool
    var isVerticalSource: Bool
}

struct MangaBubbleOCRBlock: Equatable, Sendable {
    /// Normalized `(0...1)` rect in top-left SwiftUI coordinate space.
    var rect: CGRect
    var text: String
}

enum MangaBubbleClusterer {
    /// Groups adjacent Vision OCR text lines into unified speech bubbles using Union-Find.
    /// Handles both horizontal (EN/VI/KR/Manhwa) and vertical (JP/ZH Manga) text layouts cleanly.
    static func cluster(_ blocks: [MangaBubbleOCRBlock]) -> [(rect: CGRect, text: String, isVertical: Bool)] {
        let filtered = blocks.filter { block in
            let trimmed = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return false }
            // Filter tiny artifacts & single-digit page numbers at extreme page corners
            if block.rect.height < 0.007 && block.rect.width < 0.015 { return false }
            if trimmed.count <= 2 && trimmed.allSatisfy({ $0.isNumber || $0.isPunctuation }) {
                if block.rect.maxY > 0.94 || block.rect.minY < 0.04 { return false }
            }
            return true
        }
        guard !filtered.isEmpty else { return [] }

        var parent = Array(0..<filtered.count)
        func find(_ x: Int) -> Int {
            var cur = x
            while parent[cur] != cur {
                parent[cur] = parent[parent[cur]]
                cur = parent[cur]
            }
            return cur
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[ra] = rb }
        }

        for i in 0..<filtered.count {
            let a = filtered[i].rect
            let aVertical = a.height > a.width * 1.45
            for j in (i + 1)..<filtered.count {
                let b = filtered[j].rect
                let bVertical = b.height > b.width * 1.45

                let hGap = max(0, max(a.minX - b.maxX, b.minX - a.maxX))
                let vGap = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
                let xOverlap = max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
                let yOverlap = max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))

                let lineH = max(min(a.height, b.height), 0.012)
                let colW = max(min(a.width, b.width), 0.014)

                // Horizontal lines stacked vertically inside a speech bubble
                let stackMatch = vGap <= lineH * 1.35
                    && (xOverlap > 0 || hGap <= min(a.width, b.width) * 0.45)
                    && abs(a.midX - b.midX) <= max(a.width, b.width) * 0.85

                // Side-by-side fragments on the same line
                let sameLineMatch = hGap <= lineH * 1.4
                    && yOverlap >= min(a.height, b.height) * 0.45

                // Vertical Japanese/Chinese columns side-by-side inside a tall speech bubble
                let verticalColumnMatch = (aVertical && bVertical)
                    && hGap <= colW * 1.45
                    && (yOverlap > 0 || vGap <= colW * 1.2)
                    && abs(a.midY - b.midY) <= max(a.height, b.height) * 0.7

                if stackMatch || sameLineMatch || verticalColumnMatch {
                    union(i, j)
                }
            }
        }

        var groups: [Int: [MangaBubbleOCRBlock]] = [:]
        for i in 0..<filtered.count {
            groups[find(i), default: []].append(filtered[i])
        }

        var result: [(rect: CGRect, text: String, isVertical: Bool)] = []
        result.reserveCapacity(groups.count)
        for (_, items) in groups {
            var box = items[0].rect
            for item in items.dropFirst() {
                box = box.union(item.rect)
            }
            let verticalCount = items.filter { $0.rect.height > $0.rect.width * 1.45 }.count
            let isVertical = verticalCount > items.count / 2

            let ordered: [MangaBubbleOCRBlock]
            if isVertical {
                // Japanese/Chinese vertical manga reads right-to-left, top-to-bottom
                ordered = items.sorted { lhs, rhs in
                    if abs(lhs.rect.midX - rhs.rect.midX) > 0.018 {
                        return lhs.rect.midX > rhs.rect.midX
                    }
                    return lhs.rect.minY < rhs.rect.minY
                }
            } else {
                ordered = items.sorted { lhs, rhs in
                    if abs(lhs.rect.midY - rhs.rect.midY) > min(lhs.rect.height, rhs.rect.height) * 0.55 {
                        return lhs.rect.minY < rhs.rect.minY
                    }
                    return lhs.rect.minX < rhs.rect.minX
                }
            }

            let joined = ordered
                .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: isVertical ? "" : " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !joined.isEmpty else { continue }

            // Inflate bubble bounds gently so all original glyphs are cleanly covered by the color-matched mask
            let padX = min(0.016, max(0.008, box.width * 0.08))
            let padY = min(0.012, max(0.006, box.height * 0.12))
            let padded = CGRect(
                x: max(0, box.minX - padX),
                y: max(0, box.minY - padY),
                width: min(1 - max(0, box.minX - padX), box.width + padX * 2),
                height: min(1 - max(0, box.minY - padY), box.height + padY * 2)
            )
            result.append((rect: padded, text: joined, isVertical: isVertical))
        }

        // Sort bubbles top-to-bottom for clean translation order
        return result.sorted { lhs, rhs in
            if abs(lhs.rect.minY - rhs.rect.minY) > 0.04 {
                return lhs.rect.minY < rhs.rect.minY
            }
            return lhs.rect.minX < rhs.rect.minX
        }
    }
}

enum MangaBubbleColorSampler {
    /// Zero-copy 2.3 KB (`24x24` sRGB RGBA8) perimeter median color sampler.
    /// Samples strictly around the bubble's outer edge so interior black text strokes never corrupt the fill color.
    static func sampleBackgroundColor(in cgImage: CGImage, normalizedRect: CGRect) -> (r: Double, g: Double, b: Double, fgDark: Bool) {
        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        guard imgW > 8, imgH > 8 else { return (0.98, 0.98, 0.98, true) }

        let cropRect = CGRect(
            x: max(0, floor(normalizedRect.minX * imgW)),
            y: max(0, floor(normalizedRect.minY * imgH)),
            width: max(4, ceil(normalizedRect.width * imgW)),
            height: max(4, ceil(normalizedRect.height * imgH))
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard cropRect.width >= 4, cropRect.height >= 4,
              let patch = cgImage.cropping(to: cropRect) else {
            return (0.98, 0.98, 0.98, true)
        }

        let side = 24
        var pixels = [UInt8](repeating: 255, count: side * side * 4) // 2,304 bytes total
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (0.98, 0.98, 0.98, true)
        }
        ctx.interpolationQuality = .low
        ctx.draw(patch, in: CGRect(x: 0, y: 0, width: side, height: side))

        var rs: [UInt8] = []
        var gs: [UInt8] = []
        var bs: [UInt8] = []
        rs.reserveCapacity(side * 8)
        gs.reserveCapacity(side * 8)
        bs.reserveCapacity(side * 8)

        // Sample the 2px perimeter ring (avoids center text ink and outer frame borders)
        for y in 0..<side {
            for x in 0..<side {
                let onBorder = (x <= 1 || x >= side - 2 || y <= 1 || y >= side - 2)
                guard onBorder else { continue }
                let off = (y * side + x) * 4
                rs.append(pixels[off])
                gs.append(pixels[off + 1])
                bs.append(pixels[off + 2])
            }
        }
        guard !rs.isEmpty else { return (0.98, 0.98, 0.98, true) }
        rs.sort()
        gs.sort()
        bs.sort()
        let mid = rs.count / 2
        let r = Double(rs[mid]) / 255.0
        let g = Double(gs[mid]) / 255.0
        let b = Double(bs[mid]) / 255.0
        let lum = RelativeLuminance.value(r: r, g: g, b: b)
        return (r, g, b, lum > 0.38)
    }
}

/// Actor-isolated, RAM+disk cached on-device Vision OCR + color-matched text-only Manga Bubble Translator.
actor MangaBubbleTranslationEngine {
    static let shared = MangaBubbleTranslationEngine()

    private let cacheRoot: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineMangaTrans", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private var memoryCache: [String: [TranslatedBubble]] = [:]
    private var lruOrder: [String] = []
    private var inFlight: [String: Task<[TranslatedBubble], Error>] = [:]
    private var diskWriteCount: Int = 0

    func cachedBubbles(
        pageKey: String,
        targetLang: String,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed = .fast,
        autoCrop: Bool = false
    ) -> [TranslatedBubble]? {
        let key = Self.cacheKey(pageKey: pageKey, targetLang: targetLang, backend: backend, ocrSpeed: ocrSpeed, autoCrop: autoCrop)
        if let hit = memoryCache[key] { return hit }
        let file = cacheRoot.appendingPathComponent("\(key).json")
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe),
           let decoded = try? JSONDecoder().decode([TranslatedBubble].self, from: data) {
            storeMemory(decoded, for: key)
            return decoded
        }
        return nil
    }

    func invalidate(
        pageKey: String,
        targetLang: String,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed = .fast,
        autoCrop: Bool = false
    ) {
        let key = Self.cacheKey(pageKey: pageKey, targetLang: targetLang, backend: backend, ocrSpeed: ocrSpeed, autoCrop: autoCrop)
        memoryCache.removeValue(forKey: key)
        lruOrder.removeAll { $0 == key }
        inFlight[key]?.cancel()
        inFlight.removeValue(forKey: key)
        try? FileManager.default.removeItem(at: cacheRoot.appendingPathComponent("\(key).json"))
    }

    func clearAllCache() {
        memoryCache.removeAll()
        lruOrder.removeAll()
        for t in inFlight.values { t.cancel() }
        inFlight.removeAll()
        guard let files = try? FileManager.default.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil) else { return }
        for f in files { try? FileManager.default.removeItem(at: f) }
    }

    func usageBytes() -> Int {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        var total = 0
        for u in files {
            total += (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }

    func translatePage(
        image: UIImage,
        pageKey: String,
        seriesTitle: String,
        targetLanguage: MangaTargetLanguage,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed,
        autoCrop: Bool = false,
        aiConfig: AIGatewayConfig?
    ) async throws -> [TranslatedBubble] {
        let key = Self.cacheKey(pageKey: pageKey, targetLang: targetLanguage.code, backend: backend, ocrSpeed: ocrSpeed, autoCrop: autoCrop)
        if let hit = cachedBubbles(pageKey: pageKey, targetLang: targetLanguage.code, backend: backend, ocrSpeed: ocrSpeed, autoCrop: autoCrop) {
            return hit
        }
        if let existing = inFlight[key] {
            return try await existing.value
        }

        let task = Task<[TranslatedBubble], Error> {
            // 1) On-device Vision OCR + bubble clustering + 2.3 KB border color sampling (strictly off MainActor)
            let detected: [(rect: CGRect, text: String, isVertical: Bool, color: (r: Double, g: Double, b: Double, fgDark: Bool))] = try await Task.detached(priority: .userInitiated) {
                guard let cgImage = image.cgImage else { return [] }
                let rawBlocks = try Self.runVisionOCR(cgImage: cgImage, speed: ocrSpeed)
                let clusters = MangaBubbleClusterer.cluster(rawBlocks)
                return clusters.map { cluster in
                    let color = MangaBubbleColorSampler.sampleBackgroundColor(in: cgImage, normalizedRect: cluster.rect)
                    return (cluster.rect, cluster.text, cluster.isVertical, color)
                }
            }.value

            guard !detected.isEmpty else { return [] }
            try Task.checkCancellation()

            // 2) Single compact text-only translation batch (zero images uploaded!)
            let sourceTexts = detected.map(\.text)
            let translatedTexts: [String]
            switch backend {
            case .aiGateway:
                translatedTexts = try await AIGatewayClient.shared.translateMangaBubbles(
                    texts: sourceTexts,
                    seriesTitle: seriesTitle,
                    targetLanguage: targetLanguage.aiName,
                    using: aiConfig
                )
            case .googleFree:
                translatedTexts = try await NonAITranslator.translateGoogleWeb(
                    sourceTexts,
                    targetLang: targetLanguage.code
                )
            }

            var bubbles: [TranslatedBubble] = []
            bubbles.reserveCapacity(detected.count)
            for (idx, item) in detected.enumerated() {
                let rawTrans = idx < translatedTexts.count
                    ? translatedTexts[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                    : item.text
                let finalTrans = rawTrans.isEmpty ? item.text : rawTrans
                bubbles.append(TranslatedBubble(
                    id: "\(key)-\(idx)",
                    rect: item.rect,
                    originalText: item.text,
                    translatedText: finalTrans,
                    bgR: item.color.r,
                    bgG: item.color.g,
                    bgB: item.color.b,
                    fgDark: item.color.fgDark,
                    isVerticalSource: item.isVertical
                ))
            }
            return bubbles
        }

        inFlight[key] = task
        do {
            let result = try await task.value
            inFlight.removeValue(forKey: key)
            storeMemory(result, for: key)
            if let encoded = try? JSONEncoder().encode(result) {
                let file = cacheRoot.appendingPathComponent("\(key).json")
                try? encoded.write(to: file, options: .atomic)
                diskWriteCount &+= 1
                if diskWriteCount % 16 == 0 {
                    trimDiskCacheIfNeeded(maxBytes: 40 * 1024 * 1024)
                }
            }
            return result
        } catch {
            inFlight.removeValue(forKey: key)
            throw error
        }
    }

    private func trimDiskCacheIfNeeded(maxBytes: Int) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        var entries: [(url: URL, size: Int, modified: Date)] = []
        var total = 0
        for url in urls {
            let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = vals?.fileSize ?? 0
            let mod = vals?.contentModificationDate ?? .distantPast
            total += sz
            entries.append((url, sz, mod))
        }
        guard total > maxBytes else { return }
        entries.sort { $0.modified < $1.modified }
        let target = Int(Double(maxBytes) * 0.75)
        for item in entries {
            guard total > target else { break }
            try? fm.removeItem(at: item.url)
            total -= item.size
        }
    }

    private func storeMemory(_ bubbles: [TranslatedBubble], for key: String) {
        memoryCache[key] = bubbles
        lruOrder.removeAll { $0 == key }
        lruOrder.append(key)
        while lruOrder.count > 40 {
            let oldest = lruOrder.removeFirst()
            memoryCache.removeValue(forKey: oldest)
        }
    }

    private static func cacheKey(
        pageKey: String,
        targetLang: String,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed,
        autoCrop: Bool
    ) -> String {
        StableHash.sha256Hex(of: "mb3|\(pageKey)|\(targetLang)|\(backend.rawValue)|\(ocrSpeed.rawValue)|\(autoCrop ? 1 : 0)")
    }

    private nonisolated static func runVisionOCR(cgImage: CGImage, speed: MangaOCRSpeed) throws -> [MangaBubbleOCRBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = (speed == .fast) ? .fast : .accurate
        request.usesLanguageCorrection = (speed == .accurate)
        request.automaticallyDetectsLanguage = true
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        try handler.perform([request])

        guard let observations = request.results, !observations.isEmpty else { return [] }
        var blocks: [MangaBubbleOCRBlock] = []
        blocks.reserveCapacity(observations.count)
        for obs in observations {
            guard let top = obs.topCandidates(1).first else { continue }
            let text = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, top.confidence >= 0.25 else { continue }
            // Convert Vision's bottom-left origin to SwiftUI's top-left normalized coordinate system
            let b = obs.boundingBox
            let topLeftRect = CGRect(
                x: max(0, min(1, b.origin.x)),
                y: max(0, min(1, 1.0 - b.origin.y - b.size.height)),
                width: max(0, min(1, b.size.width)),
                height: max(0, min(1, b.size.height))
            )
            blocks.append(MangaBubbleOCRBlock(rect: topLeftRect, text: text))
        }
        return blocks
    }
}

/// Renders color-matched speech-bubble masks + auto-fitted translated dialogue directly over a manga page.
struct MangaBubbleOverlayView: View {
    let bubbles: [TranslatedBubble]
    var peekOriginal: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .topLeading) {
                ForEach(bubbles) { bubble in
                    let bx = bubble.rect.minX * w
                    let by = bubble.rect.minY * h
                    let bw = max(24, bubble.rect.width * w)
                    let bh = max(18, bubble.rect.height * h)
                    let corner = min(bw, bh) * 0.24
                    let fillColor = Color(red: bubble.bgR, green: bubble.bgG, blue: bubble.bgB)
                    let inkColor: Color = bubble.fgDark
                        ? Color(red: 0.07, green: 0.08, blue: 0.10)
                        : Color(red: 0.97, green: 0.98, blue: 1.0)
                    let baseFont = min(max(sqrt((bw * bh) / Double(max(bubble.translatedText.count, 4))) * 0.92, 9.5), 18.0)

                    ZStack {
                        // Soft feathered outer edge for organic blend into comic paper
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .fill(fillColor)
                            .shadow(color: fillColor.opacity(0.85), radius: 2.2)

                        Text(bubble.translatedText)
                            .font(.system(size: baseFont, weight: .semibold, design: .rounded))
                            .foregroundStyle(inkColor)
                            .multilineTextAlignment(.center)
                            .lineSpacing(1.2)
                            .minimumScaleFactor(0.42)
                            .padding(.horizontal, max(3, bw * 0.05))
                            .padding(.vertical, max(2, bh * 0.05))
                    }
                    .frame(width: bw, height: bh)
                    .position(x: bx + bw / 2, y: by + bh / 2)
                }
            }
            .opacity(peekOriginal ? 0.0 : 1.0)
            .animation(.easeOut(duration: 0.16), value: peekOriginal)
        }
        .allowsHitTesting(false)
    }
}
