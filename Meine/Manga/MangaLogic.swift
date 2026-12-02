import CoreGraphics
import Foundation
import UIKit

enum ReadingMode: String, Codable, CaseIterable {
    case webtoon
    case singleVertical
    case singleHorizontalLTR
    case singleHorizontalRTL
    case dualPage

    var isHorizontal: Bool {
        switch self {
        case .singleHorizontalLTR, .singleHorizontalRTL, .dualPage:
            return true
        case .webtoon, .singleVertical:
            return false
        }
    }

    var reversesDirection: Bool {
        self == .singleHorizontalRTL
    }

    var symbol: String {
        switch self {
        case .webtoon: return "arrow.up.and.down.text.horizontal"
        case .singleVertical: return "rectangle.portrait.on.rectangle.portrait"
        case .singleHorizontalLTR: return "arrow.right.doc.on.clipboard"
        case .singleHorizontalRTL: return "book.pages"
        case .dualPage: return "rectangle.split.2x1"
        }
    }

    var accessibilityName: String {
        switch self {
        case .webtoon: return "Webtoon dọc"
        case .singleVertical: return "Trang đơn dọc"
        case .singleHorizontalLTR: return "Trang đơn ngang (Trái → Phải)"
        case .singleHorizontalRTL: return "Trang đơn ngang (Phải → Trái)"
        case .dualPage: return "Trang đôi (Ngang / iPad)"
        }
    }
}

enum TapZonePreset: String, Codable, CaseIterable {
    case leftRight
    case outerEdges
    case lShape
    case kindle

    var accessibilityName: String {
        switch self {
        case .leftRight: return "Trái / Phải"
        case .outerEdges: return "Viền ngoài"
        case .lShape: return "Chữ L"
        case .kindle: return "Kiểu Kindle"
        }
    }
}

enum TapZoneAction {
    case previous
    case next
    case menu
}

enum TapZoneMap {
    static func action(
        preset: TapZonePreset,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat
    ) -> TapZoneAction {
        guard width > 0, height > 0 else { return .menu }
        let clampedX = min(max(x, 0), width)
        let clampedY = min(max(y, 0), height)
        switch preset {
        case .kindle:
            if clampedX < width * 0.2 { return .previous }
            if clampedY < height * 0.18 && clampedX <= width * 0.8 { return .menu }
            return .next
        case .leftRight:
            if clampedX < width * 0.35 { return .previous }
            if clampedX > width * 0.65 { return .next }
            return .menu
        case .outerEdges:
            if clampedX < width * 0.2 { return .previous }
            if clampedX > width * 0.8 { return .next }
            return .menu
        case .lShape:
            if clampedY > height * 0.75 || clampedX > width * 0.7 { return .next }
            if clampedX < width * 0.3 { return .previous }
            return .menu
        }
    }
}

enum MangaAutoCrop {
    static func contentRect(
        width: Int,
        height: Int,
        isWhite: (Int, Int) -> Bool
    ) -> CGRect {
        guard width > 0, height > 0 else { return .zero }
        let lastX = width - 1
        let lastY = height - 1

        var minX = 0
        var foundLeft = false
        while minX < width {
            var columnWhite = true
            var y = 0
            while y < height {
                if !isWhite(minX, y) {
                    columnWhite = false
                    break
                }
                y += 1
            }
            if !columnWhite {
                foundLeft = true
                break
            }
            minX += 1
        }
        if !foundLeft {
            return CGRect(x: 0, y: 0, width: width, height: height)
        }

        var maxX = lastX
        while maxX > minX {
            var columnWhite = true
            var y = 0
            while y < height {
                if !isWhite(maxX, y) {
                    columnWhite = false
                    break
                }
                y += 1
            }
            if !columnWhite { break }
            maxX -= 1
        }

        var minY = 0
        while minY < height {
            var rowWhite = true
            var x = minX
            while x <= maxX {
                if !isWhite(x, minY) {
                    rowWhite = false
                    break
                }
                x += 1
            }
            if !rowWhite { break }
            minY += 1
        }

        var maxY = lastY
        while maxY > minY {
            var rowWhite = true
            var x = minX
            while x <= maxX {
                if !isWhite(x, maxY) {
                    rowWhite = false
                    break
                }
                x += 1
            }
            if !rowWhite { break }
            maxY -= 1
        }

        let cropWidth = max(1, maxX - minX + 1)
        let cropHeight = max(1, maxY - minY + 1)
        return CGRect(x: minX, y: minY, width: cropWidth, height: cropHeight)
    }

    /// Crops white margins from an actual UIImage scan using a fast downsampled luminance pass.
    static func cropWhitespace(from image: UIImage, threshold: UInt8 = 242) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let origW = cgImage.width
        let origH = cgImage.height
        guard origW > 32, origH > 32 else { return image }

        let sampleW = min(origW, 200)
        let sampleH = max(1, Int(Double(origH) * Double(sampleW) / Double(origW)))
        var pixels = [UInt8](repeating: 255, count: sampleW * sampleH)
        let graySpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return image }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        let box = contentRect(width: sampleW, height: sampleH) { x, y in
            pixels[y * sampleW + x] >= threshold
        }
        guard box.width >= CGFloat(sampleW) * 0.25, box.height >= CGFloat(sampleH) * 0.25 else {
            return image
        }
        let scaleX = CGFloat(origW) / CGFloat(sampleW)
        let scaleY = CGFloat(origH) / CGFloat(sampleH)
        let cropRect = CGRect(
            x: max(0, floor(box.origin.x * scaleX)),
            y: max(0, floor(box.origin.y * scaleY)),
            width: min(CGFloat(origW), ceil(box.width * scaleX)),
            height: min(CGFloat(origH), ceil(box.height * scaleY))
        ).intersection(CGRect(x: 0, y: 0, width: origW, height: origH))

        guard let cropped = cgImage.cropping(to: cropRect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
}

/// Thread-safe CoreGraphics PDF page renderer for scanned comics, manga PDFs, and artbooks.
enum MangaPDFRenderer {
    static func pageCount(at url: URL) -> Int {
        CGPDFDocument(url as CFURL)?.numberOfPages ?? 0
    }

    static func renderPage(at url: URL, pageIndex: Int, maxPixelWidth: CGFloat = 1800) -> UIImage? {
        guard let doc = CGPDFDocument(url as CFURL),
              pageIndex >= 0,
              pageIndex < doc.numberOfPages,
              let page = doc.page(at: pageIndex + 1) else {
            return nil
        }
        let mediaBox = page.getBoxRect(.mediaBox)
        guard mediaBox.width > 1, mediaBox.height > 1 else { return nil }
        let rotated = (page.rotationAngle % 180) != 0
        let pageW = rotated ? mediaBox.height : mediaBox.width
        let pageH = rotated ? mediaBox.width : mediaBox.height
        let scale = min(maxPixelWidth / pageW, 3600.0 / pageH, 3.0)
        let renderSize = CGSize(
            width: max(1, floor(pageW * scale)),
            height: max(1, floor(pageH * scale))
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: renderSize, format: format)
        let image = renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: renderSize)
            UIColor.white.setFill()
            ctx.fill(rect)
            let cgCtx = ctx.cgContext
            cgCtx.saveGState()
            cgCtx.translateBy(x: 0, y: renderSize.height)
            cgCtx.scaleBy(x: scale, y: -scale)
            let unscaledRect = CGRect(x: 0, y: 0, width: pageW, height: pageH)
            let drawTransform = page.getDrawingTransform(.mediaBox, rect: unscaledRect, rotate: 0, preserveAspectRatio: true)
            cgCtx.concatenate(drawTransform)
            cgCtx.interpolationQuality = .high
            cgCtx.drawPDFPage(page)
            cgCtx.restoreGState()
        }
        return image.preparingForDisplay() ?? image
    }
}

/// 5-page-ahead Ring-Buffer asynchronous image loader & decoder for zero-extraction CBZ/ZIP,
/// native PDF comics, local image folders, and remote page URLs. Evicts distant pages automatically to stay <60 MB RAM.
actor MangaRingBufferCache {
    static let prefetchAhead = 5
    static let retainBehind = 2

    private var archiveURL: URL?
    private var archiveEntries: [ZIPEntry] = []
    private var pdfURL: URL?
    private var pdfPageCount: Int = 0
    private var pageURLs: [String] = []
    private var decoded: [Int: UIImage] = [:]
    private var croppedDecoded: [Int: UIImage] = [:]
    private var inFlight: [Int: Task<UIImage?, Never>] = [:]

    func configure(archivePath: String?, pageURLs: [String]) async -> Int {
        decoded.removeAll()
        croppedDecoded.removeAll()
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
        self.pageURLs = pageURLs
        self.archiveURL = nil
        self.archiveEntries = []
        self.pdfURL = nil
        self.pdfPageCount = 0

        if let archivePath, !archivePath.isEmpty {
            let url = URL(fileURLWithPath: archivePath)
            _ = await LocalFileAccessHelper.ensureLocalReady(url, timeoutSeconds: 15)
            if url.pathExtension.lowercased() == "pdf" {
                let count = MangaPDFRenderer.pageCount(at: url)
                if count > 0 {
                    self.pdfURL = url
                    self.pdfPageCount = count
                    return count
                }
            } else if let entries = try? ZIPStreamArchive.sortedImageEntries(at: url), !entries.isEmpty {
                self.archiveURL = url
                self.archiveEntries = entries
                return entries.count
            }
        }
        return pageURLs.count
    }

    func totalPages() -> Int {
        if pdfPageCount > 0 { return pdfPageCount }
        if !archiveEntries.isEmpty { return archiveEntries.count }
        return pageURLs.count
    }

    func image(at index: Int, autoCrop: Bool) async -> UIImage? {
        if autoCrop, let cached = croppedDecoded[index] {
            return cached
        }
        if !autoCrop, let cached = decoded[index] {
            return cached
        }

        let baseImage: UIImage?
        if let existing = decoded[index] {
            baseImage = existing
        } else if let running = inFlight[index] {
            baseImage = await running.value
        } else {
            let task = makeDecodeTask(for: index)
            inFlight[index] = task
            baseImage = await task.value
            inFlight[index] = nil
            if let baseImage {
                decoded[index] = baseImage
            }
        }

        guard let baseImage else { return nil }
        if autoCrop {
            let cropped = MangaAutoCrop.cropWhitespace(from: baseImage)
            croppedDecoded[index] = cropped
            return cropped
        }
        return baseImage
    }

    /// Prefetches the next 5 pages in background and evicts pages outside the ring window.
    func updateWindow(around current: Int, autoCrop: Bool) {
        let count = totalPages()
        guard count > 0 else { return }
        let safe = min(max(current, 0), count - 1)
        let low = max(0, safe - Self.retainBehind)
        let high = min(count - 1, safe + Self.prefetchAhead)
        let validRange = low...high

        // Evict distant pages immediately to keep RAM low
        for key in decoded.keys where !validRange.contains(key) {
            decoded.removeValue(forKey: key)
            croppedDecoded.removeValue(forKey: key)
        }
        for (key, task) in inFlight where !validRange.contains(key) {
            task.cancel()
            inFlight.removeValue(forKey: key)
        }

        // Schedule prefetch for next 5 pages safely
        if safe + 1 <= high {
            for idx in (safe + 1)...high where idx < count {
                if decoded[idx] == nil && inFlight[idx] == nil {
                    let task = makeDecodeTask(for: idx)
                    inFlight[idx] = task
                    Task { [weak self] in
                        let img = await task.value
                        await self?.storePrefetched(img, at: idx, autoCrop: autoCrop)
                    }
                }
            }
        }
    }

    /// Evicts all in-memory decoded images for chapters far from the active viewport while preserving archive/URL configuration.
    func clearDecodedImages() {
        decoded.removeAll()
        croppedDecoded.removeAll()
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
    }

    private func storePrefetched(_ img: UIImage?, at index: Int, autoCrop: Bool) {
        inFlight[index] = nil
        guard let img else { return }
        decoded[index] = img
        if autoCrop {
            croppedDecoded[index] = MangaAutoCrop.cropWhitespace(from: img)
        }
    }

    private func makeDecodeTask(for index: Int) -> Task<UIImage?, Never> {
        let pdfFileURL = pdfURL
        let pdfCount = pdfPageCount
        let archURL = archiveURL
        let entry = archiveEntries.indices.contains(index) ? archiveEntries[index] : nil
        let rawURL = pageURLs.indices.contains(index) ? pageURLs[index] : nil

        return Task.detached(priority: .userInitiated) {
            if let pdfFileURL, index >= 0, index < pdfCount {
                return MangaPDFRenderer.renderPage(at: pdfFileURL, pageIndex: index)
            }
            if let archURL, let entry {
                guard let data = try? ZIPStreamArchive.readEntry(entry, from: archURL) else { return nil }
                return UIImage(data: data)?.preparingForDisplay() ?? UIImage(data: data)
            }
            guard let rawURL, let url = MediaLocator.url(for: rawURL) else { return nil }
            if url.isFileURL {
                _ = await LocalFileAccessHelper.ensureLocalReady(url, timeoutSeconds: 10)
                guard let data = try? Data(contentsOf: url) else { return nil }
                return UIImage(data: data)?.preparingForDisplay() ?? UIImage(data: data)
            }
            let cacheKey = "manga_\(StableHash.sha256Hex(of: rawURL))"
            if let cached = await LRUDiskCache.shared.get(key: cacheKey),
               let img = UIImage(data: cached) {
                return img.preparingForDisplay() ?? img
            }
            var req = URLRequest(url: url)
            req.timeoutInterval = 25
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, response) = try? await MeineNetwork.imageSession.data(for: req),
                  (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0),
                  let img = UIImage(data: data) else { return nil }
            try? await LRUDiskCache.shared.put(key: cacheKey, data: data)
            return img.preparingForDisplay() ?? img
        }
    }
}

enum MangaPageSynth {
    static var placeholderCount: Int { 8 }

    static func ink(for index: Int) -> (red: Double, green: Double, blue: Double) {
        let palette: [(Double, Double, Double)] = [
            (0.95, 0.96, 0.98),
            (0.93, 0.95, 0.97),
            (0.96, 0.94, 0.92),
            (0.92, 0.95, 0.96),
            (0.95, 0.93, 0.96),
            (0.93, 0.96, 0.94),
            (0.97, 0.94, 0.94),
            (0.94, 0.96, 0.93)
        ]
        return palette[index % palette.count]
    }
}

enum MangaOrientationLock: String, CaseIterable, Identifiable {
    case portrait
    case landscape
    case sensor

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .portrait: return "iphone"
        case .landscape: return "iphone.landscape"
        case .sensor: return "gyroscope"
        }
    }

    var accessibilityName: String {
        switch self {
        case .portrait: return "Khóa dọc"
        case .landscape: return "Khóa ngang"
        case .sensor: return "Xoay theo cảm biến"
        }
    }
}

enum MangaAutoscrollStop: Int, CaseIterable, Identifiable {
    case five = 5
    case ten = 10
    case fifteen = 15
    case thirty = 30

    var id: Int { rawValue }
    var minutes: Int { rawValue }
}

// MARK: - Tachimanga Continuous Multi-Chapter Series Resolution

struct MangaChapterPageID: Hashable, Sendable {
    var chapterID: String
    var pageIndex: Int
}

enum MangaSeriesResolver {
    /// Resolves all ordered manga chapters belonging to the same series so the reader can stream
    /// continuously from Chapter N into Chapter N+1 without exiting back to the catalog.
    static func resolveChapters(for item: CatalogItem, in catalog: [CatalogItem]) -> [CatalogItem] {
        let mangaOnly = catalog.filter { $0.kind == .manga }
        if let sid = item.seriesID, !sid.isEmpty {
            var matched = mangaOnly.filter { $0.seriesID == sid }
            if !matched.contains(where: { $0.id == item.id }) {
                matched.append(item)
            }
            return sortChapters(matched)
        }
        // Fallback: infer series prefix for ungrouped local folders (e.g. "Naruto - Chương 1", "Naruto - Chương 2")
        if let prefix = inferredSeriesPrefix(from: item.title), prefix.count >= 3 {
            var matched = mangaOnly.filter { inferredSeriesPrefix(from: $0.title) == prefix }
            if !matched.contains(where: { $0.id == item.id }) {
                matched.append(item)
            }
            if matched.count > 1 {
                return sortChapters(matched)
            }
        }
        return [item]
    }

    static func sortChapters(_ chapters: [CatalogItem]) -> [CatalogItem] {
        chapters.sorted { lhs, rhs in
            let lEp = lhs.episode ?? Int.max
            let rEp = rhs.episode ?? Int.max
            if lEp != rEp { return lEp < rEp }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    static func inferredSeriesPrefix(from title: String) -> String? {
        let patterns = [
            #"\s*[-–—·:|]\s*(?:chương|chuong|chap|chapter|tập|tap|ep\.?|episode|#)\s*\d+.*$"#,
            #"\s+(?:chương|chuong|chap|chapter|tập|tap|ep\.?|episode|#)\s*\d+.*$"#
        ]
        for pattern in patterns {
            if let range = title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                let prefix = title[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty { return prefix.lowercased() }
            }
        }
        return nil
    }
}
