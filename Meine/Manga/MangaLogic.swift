import CoreGraphics
import Foundation
import ImageIO
import UIKit

enum ReadingMode: String, Codable, CaseIterable, Sendable {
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

enum TapZonePreset: String, Codable, CaseIterable, Sendable {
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
    static func openDocument(at url: URL) -> CGPDFDocument? {
        LocalFileAccessBroker.shared.withCoordinatedRead(at: url) { coordinatedURL in
            CGPDFDocument(coordinatedURL as CFURL)
        } ?? nil
    }

    static func pageCount(at url: URL) -> Int {
        openDocument(at: url)?.numberOfPages ?? 0
    }

    static func renderPage(at url: URL, pageIndex: Int, maxPixelWidth: CGFloat = 1800) -> UIImage? {
        guard let doc = openDocument(at: url) else { return nil }
        return renderPage(in: doc, pageIndex: pageIndex, maxPixelWidth: maxPixelWidth)
    }

    static func renderPage(in doc: CGPDFDocument, pageIndex: Int, maxPixelWidth: CGFloat = 1800) -> UIImage? {
        guard pageIndex >= 0,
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

/// Refcounted in-flight manga page download deduplicator with live `URLSessionTask.priority` promotion,
/// tight `8s` request timeout, inferred CDN `Referer`, and automatic MangaDex `uploads.mangadex.org` fallback.
actor MangaPageDownloadCoordinator {
    static let shared = MangaPageDownloadCoordinator()

    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Data?, Never>
    }

    private final class ActiveDownload {
        var task: URLSessionDataTask?
        var priority: Float
        var waiters: [Waiter] = []
        var workTask: Task<Void, Never>?

        init(priority: Float) {
            self.priority = priority
        }
    }

    private var active: [String: ActiveDownload] = [:]

    func fetch(urlString: String, url: URL, highPriority: Bool) async -> Data? {
        if Task.isCancelled { return nil }
        let targetPriority: Float = highPriority ? URLSessionTask.highPriority : URLSessionTask.lowPriority
        let waiterID = UUID()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if Task.isCancelled {
                    cont.resume(returning: nil)
                    return
                }
                if let existing = active[urlString] {
                    existing.waiters.append(Waiter(id: waiterID, continuation: cont))
                    if targetPriority > existing.priority {
                        existing.priority = targetPriority
                        existing.task?.priority = targetPriority
                    }
                    return
                }

                let entry = ActiveDownload(priority: targetPriority)
                entry.waiters.append(Waiter(id: waiterID, continuation: cont))
                active[urlString] = entry

                entry.workTask = Task.detached(priority: highPriority ? .userInitiated : .utility) { [weak self] in
                    let data = await self?.performDownload(urlString: urlString, url: url)
                    await self?.finish(urlString: urlString, data: data)
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(urlString: urlString, waiterID: waiterID) }
        }
    }

    private func cancelWaiter(urlString: String, waiterID: UUID) {
        guard let entry = active[urlString],
              let idx = entry.waiters.firstIndex(where: { $0.id == waiterID }) else { return }
        let removed = entry.waiters.remove(at: idx)
        removed.continuation.resume(returning: nil)
        if entry.waiters.isEmpty {
            entry.task?.cancel()
            entry.workTask?.cancel()
            active.removeValue(forKey: urlString)
        }
    }

    private func finish(urlString: String, data: Data?) {
        guard let entry = active.removeValue(forKey: urlString) else { return }
        let waiters = entry.waiters
        entry.waiters.removeAll()
        for w in waiters {
            w.continuation.resume(returning: data)
        }
    }

    private func setActiveTask(_ task: URLSessionDataTask?, for urlString: String) {
        guard let entry = active[urlString] else {
            task?.cancel()
            return
        }
        entry.task = task
        if let task {
            task.priority = entry.priority
        }
    }

    private nonisolated static func mangaDexUploadsFallbackURL(for url: URL) -> URL? {
        guard let host = url.host?.lowercased(),
              host.hasSuffix(".mangadex.network") || host.contains("mangadex.network") else { return nil }
        let path = url.path
        if let range = path.range(of: "/data/") {
            let suffix = String(path[range.lowerBound...])
            return URL(string: "https://uploads.mangadex.org\(suffix)")
        }
        if let range = path.range(of: "/data-saver/") {
            let suffix = String(path[range.lowerBound...])
            return URL(string: "https://uploads.mangadex.org\(suffix)")
        }
        return nil
    }

    private func performSingleRequest(urlString: String, url: URL) async -> Data? {
        guard let entry = active[urlString] else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(LiveMangaSourceEngine.userAgent(for: url), forHTTPHeaderField: "User-Agent")
        }
        if req.value(forHTTPHeaderField: "Referer") == nil,
           let ref = LiveMangaSourceEngine.inferredCDNReferer(for: url) {
            req.setValue(ref, forHTTPHeaderField: "Referer")
        }
        if req.value(forHTTPHeaderField: "Accept") == nil {
            req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        }

        let initialPriority = entry.priority
        let result: (Data, URLResponse)? = await withCheckedContinuation { cont in
            let task = MeineNetwork.mangaPageSession.dataTask(with: req) { data, resp, err in
                if let data, let resp, err == nil {
                    cont.resume(returning: (data, resp))
                } else {
                    cont.resume(returning: nil)
                }
            }
            task.priority = initialPriority
            Task { await self.setActiveTask(task, for: urlString) }
            task.resume()
        }
        setActiveTask(nil, for: urlString)

        guard let (data, resp) = result,
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              MangaPageDiskCache.isValidImageData(data, contentType: http.value(forHTTPHeaderField: "Content-Type")) else {
            return nil
        }
        return data
    }

    private func performDownload(urlString: String, url: URL) async -> Data? {
        if let primary = await performSingleRequest(urlString: urlString, url: url) {
            return primary
        }
        guard !Task.isCancelled else { return nil }
        if let fallback = Self.mangaDexUploadsFallbackURL(for: url) {
            return await performSingleRequest(urlString: urlString, url: fallback)
        }
        return nil
    }
}

/// High-throughput Ring-Buffer image loader & decoder for zero-extraction CBZ/ZIP,
/// native PDF comics, local image folders, and remote page URLs.
/// Uses actor-free `MangaPageDiskCache`, deduplicated `MangaPageDownloadCoordinator`,
/// width-aware `CGImageSource` downsampling, 120 MB decoded RAM ceiling, and bounded 4-way CPU decode concurrency.
actor MangaRingBufferCache {
    static let prefetchAhead = 4
    static let retainBehind = 5
    private static let maxConcurrentDecodes = 4
    private static let maxDecodedByteBudget: Int = 120 * 1024 * 1024

    /// Thread-safe synchronous RAM mirror enabling 0ms zero-flash image hits during scroll-back.
    private final class SyncImageBox: @unchecked Sendable {
        private let lock = NSLock()
        private var store: [Int: (image: UIImage, cropped: Bool)] = [:]
        private var ratios: [Int: CGFloat] = [:]

        func getImage(at index: Int, autoCrop: Bool) -> UIImage? {
            lock.lock()
            defer { lock.unlock() }
            if let entry = store[index], entry.cropped == autoCrop { return entry.image }
            return nil
        }

        func getRatio(at index: Int) -> CGFloat? {
            lock.lock()
            defer { lock.unlock() }
            return ratios[index]
        }

        func setImage(_ img: UIImage, at index: Int, autoCrop: Bool) {
            lock.lock()
            store[index] = (img, autoCrop)
            if img.size.width > 0 { ratios[index] = img.size.height / img.size.width }
            lock.unlock()
        }

        func remove(at index: Int) {
            lock.lock()
            store.removeValue(forKey: index)
            lock.unlock()
        }

        func evictOutside(_ range: ClosedRange<Int>) {
            lock.lock()
            for k in store.keys where !range.contains(k) { store.removeValue(forKey: k) }
            lock.unlock()
        }

        func removeAll(clearRatios: Bool = false) {
            lock.lock()
            store.removeAll()
            if clearRatios { ratios.removeAll() }
            lock.unlock()
        }
    }

    private final class SendablePDFBox: @unchecked Sendable {
        let doc: CGPDFDocument
        init(_ doc: CGPDFDocument) { self.doc = doc }
    }

    private let syncMirror = SyncImageBox()
    private var archiveURL: URL?
    private var archiveEntries: [ZIPEntry] = []
    private var pdfURL: URL?
    private var pdfDocumentBox: SendablePDFBox?
    private var pdfPageCount: Int = 0
    private var pageURLs: [String] = []
    private var decoded: [Int: (image: UIImage, cropped: Bool, bytes: Int)] = [:]
    private var decodedTotalBytes: Int = 0
    private var lastAnchorIndex: Int = 0
    private var aspectRatios: [Int: CGFloat] = [:]
    private var inFlight: [Int: (token: UUID, task: Task<UIImage?, Never>, cropped: Bool)] = [:]
    private var targetPixelWidth: Int = 1440
    private var configuredPrefetchAhead: Int = MangaRingBufferCache.prefetchAhead

    private struct DecodeWaiter {
        let id: UUID
        let highPriority: Bool
        let continuation: CheckedContinuation<Bool, Never>
    }

    private var activeDecodes = 0
    private var decodeWaiters: [DecodeWaiter] = []

    private static func estimatedBytes(for image: UIImage) -> Int {
        if let cg = image.cgImage {
            return max(1, cg.bytesPerRow * cg.height)
        }
        let w = Int((image.size.width * image.scale).rounded())
        let h = Int((image.size.height * image.scale).rounded())
        return max(1, w * h * 4)
    }

    private func insertDecoded(_ image: UIImage, at index: Int, autoCrop: Bool) {
        let bytes = Self.estimatedBytes(for: image)
        if let prev = decoded[index] {
            decodedTotalBytes = max(0, decodedTotalBytes - prev.bytes)
        }
        decoded[index] = (image, autoCrop, bytes)
        decodedTotalBytes += bytes
        syncMirror.setImage(image, at: index, autoCrop: autoCrop)
        if image.size.width > 0 {
            aspectRatios[index] = image.size.height / image.size.width
        }
        enforceMemoryBudget(anchor: lastAnchorIndex)
    }

    private func enforceMemoryBudget(anchor: Int) {
        guard decodedTotalBytes > Self.maxDecodedByteBudget, decoded.count > 2 else { return }
        let sortedByDistance = decoded.keys
            .filter { $0 != anchor && $0 != anchor + 1 }
            .sorted { abs($0 - anchor) > abs($1 - anchor) }
        for key in sortedByDistance {
            guard decodedTotalBytes > Self.maxDecodedByteBudget else { break }
            if let removed = decoded.removeValue(forKey: key) {
                decodedTotalBytes = max(0, decodedTotalBytes - removed.bytes)
                syncMirror.remove(at: key)
            }
        }
    }

    nonisolated func syncCachedImage(at index: Int, autoCrop: Bool) -> UIImage? {
        syncMirror.getImage(at: index, autoCrop: autoCrop)
    }

    nonisolated func syncCachedAspectRatio(at index: Int) -> CGFloat? {
        syncMirror.getRatio(at: index)
    }

    /// Quietly downloads the first 1–2 chapter pages into `MangaPageDiskCache` via `MangaPageDownloadCoordinator`
    /// so tapping Read immediately promotes or reuses the same network request!
    nonisolated static func prewarmLeadingPages(urls: [String], count: Int = 2) {
        let slice = Array(urls.prefix(max(1, min(count, 4))))
        guard !slice.isEmpty else { return }
        Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for rawURL in slice {
                    group.addTask {
                        guard !Task.isCancelled else { return }
                        let (cleanURLString, _) = CuuTruyenDRMDescrambler.splitURLAndDRM(rawURL)
                        guard !cleanURLString.isEmpty,
                              let url = MediaLocator.url(for: cleanURLString),
                              !url.isFileURL,
                              MangaPageDiskCache.read(for: cleanURLString) == nil,
                              MangaPageDiskCache.read(for: cleanURLString + "#unscrambled") == nil else { return }
                        if let data = await MangaPageDownloadCoordinator.shared.fetch(
                            urlString: cleanURLString,
                            url: url,
                            highPriority: false
                        ) {
                            MangaPageDiskCache.write(data, for: cleanURLString)
                        }
                    }
                }
            }
        }
    }

    func configure(archivePath: String?, pageURLs: [String], screenPixelWidth: Int = 1440, prefetchAhead: Int = MangaRingBufferCache.prefetchAhead) async -> Int {
        clearDecodedImages()
        aspectRatios.removeAll()
        syncMirror.removeAll(clearRatios: true)
        self.configuredPrefetchAhead = max(2, min(prefetchAhead, 16))
        self.targetPixelWidth = min(max(screenPixelWidth, 1080), 2048)
        self.pageURLs = pageURLs
        self.archiveURL = nil
        self.archiveEntries = []
        self.pdfURL = nil
        self.pdfDocumentBox = nil
        self.pdfPageCount = 0
        self.lastAnchorIndex = 0

        if let archivePath, !archivePath.isEmpty {
            let url = LocalFileAccessBroker.relocateSandboxPathIfNeeded(URL(fileURLWithPath: archivePath))
            _ = await LocalFileAccessHelper.ensureLocalReady(url, timeoutSeconds: 15)
            if url.pathExtension.lowercased() == "pdf" {
                if let doc = MangaPDFRenderer.openDocument(at: url), doc.numberOfPages > 0 {
                    self.pdfURL = url
                    self.pdfDocumentBox = SendablePDFBox(doc)
                    self.pdfPageCount = doc.numberOfPages
                    return doc.numberOfPages
                }
            } else if let entries = LocalFileAccessBroker.shared.withCoordinatedRead(at: url, { coordURL in
                try ZIPStreamArchive.sortedImageEntries(at: coordURL)
            }), !entries.isEmpty {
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

    func pageCacheKey(at index: Int) -> String {
        if let pdfURL { return "pdf:\(pdfURL.path)#\(index)" }
        if let archiveURL, archiveEntries.indices.contains(index) {
            return "zip:\(archiveURL.path)#\(archiveEntries[index].name)"
        }
        if pageURLs.indices.contains(index) { return pageURLs[index] }
        return "page:\(index)"
    }

    func cachedAspectRatio(at index: Int) -> CGFloat? {
        aspectRatios[index]
    }

    func image(at index: Int, autoCrop: Bool, forceReload: Bool = false) async -> UIImage? {
        lastAnchorIndex = index
        if forceReload {
            if let removed = decoded.removeValue(forKey: index) {
                decodedTotalBytes = max(0, decodedTotalBytes - removed.bytes)
            }
            syncMirror.remove(at: index)
            inFlight[index]?.task.cancel()
            inFlight.removeValue(forKey: index)
        }
        if let cached = decoded[index], cached.cropped == autoCrop {
            return cached.image
        }

        let loaded: UIImage?
        let alreadyCropped: Bool
        if let running = inFlight[index], running.cropped == autoCrop {
            alreadyCropped = running.cropped
            loaded = await running.task.value
        } else {
            if let stale = inFlight[index] {
                stale.task.cancel()
                inFlight.removeValue(forKey: index)
            }
            let token = UUID()
            let task = makeDecodeTask(for: index, autoCrop: autoCrop, highPriority: true, bypassDiskCache: forceReload)
            inFlight[index] = (token, task, autoCrop)
            alreadyCropped = autoCrop
            loaded = await task.value
            if inFlight[index]?.token == token {
                inFlight.removeValue(forKey: index)
            }
        }

        guard let loaded else { return nil }
        let finalImage: UIImage
        if autoCrop && !alreadyCropped {
            finalImage = MangaAutoCrop.cropWhitespace(from: loaded)
        } else {
            finalImage = loaded
        }
        // Store single buffer (never retain both raw + cropped bitmaps in RAM simultaneously)
        insertDecoded(finalImage, at: index, autoCrop: autoCrop)
        return finalImage
    }

    /// Prefetches the current visible page FIRST (high priority, preventing visible-page starvation!),
    /// followed by configurable lookahead pages, and evicts pages outside the ring window or byte budget.
    func updateWindow(around current: Int, autoCrop: Bool) {
        let count = totalPages()
        guard count > 0 else { return }
        let safe = min(max(current, 0), count - 1)
        lastAnchorIndex = safe
        let low = max(0, safe - Self.retainBehind)
        let high = min(count - 1, safe + configuredPrefetchAhead)
        let validRange = low...high

        for key in Array(decoded.keys) where !validRange.contains(key) {
            if let removed = decoded.removeValue(forKey: key) {
                decodedTotalBytes = max(0, decodedTotalBytes - removed.bytes)
            }
        }
        syncMirror.evictOutside(validRange)
        for (key, entry) in inFlight where !validRange.contains(key) {
            entry.task.cancel()
            inFlight.removeValue(forKey: key)
        }
        enforceMemoryBudget(anchor: safe)

        // CRITICAL: Enqueue `safe` and `safe + 1` FIRST at highPriority
        // so background prefetches NEVER starve the visible page!
        for idx in safe...high where idx < count {
            if decoded[idx] == nil && inFlight[idx] == nil {
                let isImmediate = (idx <= safe + 1)
                let token = UUID()
                let task = makeDecodeTask(for: idx, autoCrop: autoCrop, highPriority: isImmediate)
                inFlight[idx] = (token, task, autoCrop)
                Task { [weak self] in
                    let img = await task.value
                    await self?.storePrefetched(img, at: idx, token: token, autoCrop: autoCrop)
                }
            }
        }
    }

    /// Evicts all in-memory decoded images for chapters far from the active viewport or on memory pressure.
    func clearDecodedImages() {
        decoded.removeAll()
        decodedTotalBytes = 0
        syncMirror.removeAll(clearRatios: false)
        for entry in inFlight.values { entry.task.cancel() }
        inFlight.removeAll()
    }

    private func storePrefetched(_ img: UIImage?, at index: Int, token: UUID, autoCrop: Bool) {
        guard inFlight[index]?.token == token else { return }
        inFlight.removeValue(forKey: index)
        guard let img else { return }
        insertDecoded(img, at: index, autoCrop: autoCrop)
    }

    /// Cancellable LIFO CPU-decode slot acquisition prioritizing visible pages ahead of background prefetches.
    /// IMPORTANT: Acquired ONLY around CPU image decoding/unscrambling — NEVER held across network HTTP downloads!
    private func acquireDecodeSlot(highPriority: Bool) async -> Bool {
        if Task.isCancelled { return false }
        if activeDecodes < Self.maxConcurrentDecodes {
            activeDecodes += 1
            return true
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if Task.isCancelled {
                    cont.resume(returning: false)
                    return
                }
                decodeWaiters.append(DecodeWaiter(id: waiterID, highPriority: highPriority, continuation: cont))
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
    }

    private func cancelWaiter(id: UUID) {
        if let idx = decodeWaiters.firstIndex(where: { $0.id == id }) {
            let removed = decodeWaiters.remove(at: idx)
            removed.continuation.resume(returning: false)
        }
    }

    private func releaseDecodeSlot() {
        if !decodeWaiters.isEmpty {
            if let hiIdx = decodeWaiters.lastIndex(where: { $0.highPriority }) {
                let next = decodeWaiters.remove(at: hiIdx)
                next.continuation.resume(returning: true)
            } else {
                let next = decodeWaiters.removeLast()
                next.continuation.resume(returning: true)
            }
        } else {
            activeDecodes = max(0, activeDecodes - 1)
        }
    }

    private func makeDecodeTask(for index: Int, autoCrop: Bool, highPriority: Bool, bypassDiskCache: Bool = false) -> Task<UIImage?, Never> {
        let pdfFileURL = pdfURL
        let pdfBox = pdfDocumentBox
        let pdfCount = pdfPageCount
        let archURL = archiveURL
        let entry = archiveEntries.indices.contains(index) ? archiveEntries[index] : nil
        let rawURL = pageURLs.indices.contains(index) ? pageURLs[index] : nil
        let maxW = targetPixelWidth

        return Task.detached(priority: highPriority ? .userInitiated : .utility) { [weak self] in
            guard let self, !Task.isCancelled else { return nil }

            // Stage 1 (I/O & Network): Fetch raw bytes WITHOUT holding a CPU decode slot!
            var fetchedBytes: Data? = nil
            var effectiveDRM: String? = nil
            var cacheKeyToWrite: String? = nil
            var writeUnscrambled = false
            var writeVerifiedRawKey: String? = nil
            var readFromDiskKey: String? = nil

            if let rawURL, pdfFileURL == nil, archURL == nil {
                let (cleanURLString, drmToken) = CuuTruyenDRMDescrambler.splitURLAndDRM(rawURL)
                let unscrambledKey = cleanURLString + "#unscrambled"
                if bypassDiskCache {
                    MangaPageDiskCache.remove(for: cleanURLString)
                    MangaPageDiskCache.remove(for: unscrambledKey)
                }
                if LazyZIPArchiveEngine.isLazyZIPURL(cleanURLString),
                   let localZipEntryURL = try? await LazyZIPArchiveEngine.resolveEntryIfNeeded(urlString: cleanURLString) {
                    fetchedBytes = LocalFileAccessBroker.shared.readDataCoordinated(at: localZipEntryURL)
                    effectiveDRM = drmToken
                } else if let url = MediaLocator.url(for: cleanURLString) {
                    if url.isFileURL {
                        let resolvedURL = LocalFileAccessBroker.relocateSandboxPathIfNeeded(url)
                        _ = await LocalFileAccessHelper.ensureLocalReady(resolvedURL, timeoutSeconds: 10)
                        fetchedBytes = LocalFileAccessBroker.shared.readDataCoordinated(at: resolvedURL)
                        effectiveDRM = drmToken
                    } else if !bypassDiskCache, drmToken != nil, let unscrambledData = MangaPageDiskCache.read(for: unscrambledKey) {
                        // Already unscrambled on disk -> zero re-unscrambling cost!
                        fetchedBytes = unscrambledData
                        effectiveDRM = nil
                        readFromDiskKey = unscrambledKey
                    } else if !bypassDiskCache, let diskData = MangaPageDiskCache.read(for: cleanURLString),
                              MangaPageDiskCache.isValidImageData(diskData) {
                        fetchedBytes = diskData
                        effectiveDRM = drmToken
                        readFromDiskKey = cleanURLString
                        if drmToken != nil {
                            cacheKeyToWrite = unscrambledKey
                            writeUnscrambled = true
                        }
                    } else if let data = await MangaPageDownloadCoordinator.shared.fetch(
                        urlString: cleanURLString,
                        url: url,
                        highPriority: highPriority
                    ), !Task.isCancelled {
                        fetchedBytes = data
                        effectiveDRM = drmToken
                        if drmToken != nil {
                            cacheKeyToWrite = unscrambledKey
                            writeUnscrambled = true
                        } else {
                            writeVerifiedRawKey = cleanURLString
                        }
                    }
                }
            }

            guard !Task.isCancelled else { return nil }

            // Stage 2 (CPU Decode): Acquire bounded decode slot ONLY for actual pixel decoding/unscrambling!
            guard await self.acquireDecodeSlot(highPriority: highPriority) else { return nil }
            defer { Task { await self.releaseDecodeSlot() } }
            guard !Task.isCancelled else { return nil }

            var rawImg: UIImage?
            if let pdfBox, index >= 0, index < pdfCount {
                rawImg = MangaPDFRenderer.renderPage(in: pdfBox.doc, pageIndex: index, maxPixelWidth: CGFloat(maxW))
            } else if let pdfFileURL, index >= 0, index < pdfCount {
                rawImg = MangaPDFRenderer.renderPage(at: pdfFileURL, pageIndex: index, maxPixelWidth: CGFloat(maxW))
            } else if let archURL, let entry {
                if let data = LocalFileAccessBroker.shared.withCoordinatedRead(at: archURL, { coordURL in
                    try ZIPStreamArchive.readEntry(entry, from: coordURL)
                }) {
                    rawImg = Self.decodeWidthAware(data: data, maxPixelWidth: maxW, cuuTruyenDRM: nil)
                }
            } else if let bytes = fetchedBytes {
                rawImg = Self.decodeWidthAware(data: bytes, maxPixelWidth: maxW, cuuTruyenDRM: effectiveDRM)
                if rawImg == nil, let staleDiskKey = readFromDiskKey {
                    MangaPageDiskCache.remove(for: staleDiskKey)
                }
                if writeUnscrambled, let unscrambledImg = rawImg, let saveKey = cacheKeyToWrite {
                    Task.detached(priority: .utility) {
                        if let jpg = unscrambledImg.jpegData(compressionQuality: 0.90) {
                            MangaPageDiskCache.write(jpg, for: saveKey)
                        }
                    }
                } else if rawImg != nil, let rawSaveKey = writeVerifiedRawKey {
                    Task.detached(priority: .utility) {
                        MangaPageDiskCache.write(bytes, for: rawSaveKey)
                    }
                }
            }

            guard let rawImg, !Task.isCancelled else { return nil }
            if autoCrop {
                return MangaAutoCrop.cropWhitespace(from: rawImg)
            }
            return rawImg
        }
    }

    /// Width-aware `CGImageSource` downsampler with integrated Cứu Truyện `drm_data` unscrambling:
    /// cuts RAM by >50% on 4K scans while preserving sharp aspect ratios on tall Webtoon strips.
    private static func decodeWidthAware(data: Data, maxPixelWidth: Int, cuuTruyenDRM: String?) -> UIImage? {
        let cfData = data as CFData
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(cfData, sourceOpts as CFDictionary) else {
            return UIImage(data: data)?.preparingForDisplay() ?? UIImage(data: data)
        }

        // Unscrambled Cứu Truyện DRM pages MUST be reassembled at native strip coordinates first, then downsampled cleanly.
        if let drm = cuuTruyenDRM, !drm.isEmpty,
           let fullCG = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: false] as CFDictionary),
           let unscrambled = CuuTruyenDRMDescrambler.unscramble(image: fullCG, drmDataBase64: drm, maxPixelWidth: maxPixelWidth) {
            let ui = UIImage(cgImage: unscrambled)
            return ui.preparingForDisplay() ?? ui
        }

        var targetMaxDim = maxPixelWidth
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let pw = props[kCGImagePropertyPixelWidth] as? CGFloat,
           let ph = props[kCGImagePropertyPixelHeight] as? CGFloat,
           pw > 0, ph > 0 {
            let exifOrientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1
            if exifOrientation == 1 && pw <= CGFloat(maxPixelWidth) && ph <= 8192 {
                let fullOpts: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: false]
                if let cg = CGImageSourceCreateImageAtIndex(src, 0, fullOpts as CFDictionary) {
                    let ui = UIImage(cgImage: cg)
                    return ui.preparingForDisplay() ?? ui
                }
            }
            let scale = min(CGFloat(maxPixelWidth) / pw, 1.0)
            let scaledH = min(ph * scale, 8192)
            targetMaxDim = max(maxPixelWidth, Int(ceil(max(pw * scale, scaledH))))
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: targetMaxDim
        ]
        if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
            let ui = UIImage(cgImage: cg)
            return ui.preparingForDisplay() ?? ui
        }
        return UIImage(data: data)?.preparingForDisplay() ?? UIImage(data: data)
    }
}

/// Decodes Cứu Truyện `#v4|dy-h|...` XOR-encrypted `drm_data` strip tables and reassembles scrambled manga pages cleanly.
enum CuuTruyenDRMDescrambler {
    static let urlFragmentPrefix = "#meine_ct_drm="
    private static let xorKeyBytes: [UInt8] = Array("3141592653589793".utf8)

    struct Strip: Equatable, Sendable {
        let destY: Int
        let height: Int
    }

    static func attachDRM(_ drmDataBase64: String?, to imageURL: String) -> String {
        guard let drm = drmDataBase64?.trimmingCharacters(in: .whitespacesAndNewlines), !drm.isEmpty else {
            return imageURL
        }
        let encoded = drm.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? drm
        return "\(imageURL)\(urlFragmentPrefix)\(encoded)"
    }

    static func splitURLAndDRM(_ rawURL: String) -> (cleanURL: String, drmDataBase64: String?) {
        guard let range = rawURL.range(of: urlFragmentPrefix) else {
            return (rawURL, nil)
        }
        let clean = String(rawURL[..<range.lowerBound])
        let rawFrag = String(rawURL[range.upperBound...])
        let decoded = rawFrag.removingPercentEncoding ?? rawFrag
        return (clean, decoded.isEmpty ? nil : decoded)
    }

    static func decodeStrips(from drmDataBase64: String) -> [Strip] {
        let cleaned = drmDataBase64
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        guard let raw = Data(base64Encoded: cleaned), !raw.isEmpty else { return [] }
        var decrypted = [UInt8](repeating: 0, count: raw.count)
        let keyCount = xorKeyBytes.count
        for i in 0..<raw.count {
            decrypted[i] = raw[i] ^ xorKeyBytes[i % keyCount]
        }
        guard let text = String(bytes: decrypted, encoding: .utf8), text.hasPrefix("#v4|") else {
            return []
        }
        let tokens = text.dropFirst(4).split(separator: "|")
        var strips: [Strip] = []
        strips.reserveCapacity(tokens.count)
        for token in tokens {
            let parts = token.split(separator: "-")
            guard parts.count == 2,
                  let dy = Int(parts[0]),
                  let h = Int(parts[1]),
                  dy >= 0, h > 0 else { continue }
            strips.append(Strip(destY: dy, height: h))
        }
        return strips
    }

    static func unscramble(image cgImage: CGImage, drmDataBase64: String, maxPixelWidth: Int = 1600) -> CGImage? {
        let strips = decodeStrips(from: drmDataBase64)
        guard !strips.isEmpty else { return nil }
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 0, srcH > 0 else { return nil }

        let scale = min(Double(max(maxPixelWidth, 720)) / Double(srcW), 1.0)
        let outW = max(1, Int((Double(srcW) * scale).rounded()))
        let outH = max(1, min(8192, Int((Double(srcH) * scale).rounded())))
        let actualScaleX = Double(outW) / Double(srcW)
        let actualScaleY = Double(outH) / Double(srcH)

        // Always draw into an sRGB RGBA bitmap context — grayscale B&W scans have a 1-channel CGColorSpace
        // which causes `CGContext(..., bitmapInfo: .premultipliedLast)` to return `nil`!
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high

        var sy = 0
        for strip in strips {
            let clampedH = min(strip.height, srcH - sy)
            guard clampedH > 0 else { break }
            let cropRect = CGRect(x: 0, y: sy, width: srcW, height: clampedH)
            if let slice = cgImage.cropping(to: cropRect) {
                // CoreGraphics origin is bottom-left, while top-down dy=0 is top of image
                let destTopY = Double(strip.destY) * actualScaleY
                let destH = Double(clampedH) * actualScaleY
                let cgY = Double(outH) - destTopY - destH
                ctx.draw(slice, in: CGRect(x: 0, y: cgY, width: Double(srcW) * actualScaleX, height: destH))
            }
            sy += strip.height
        }
        return ctx.makeImage()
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

enum MangaOrientationLock: String, Codable, CaseIterable, Identifiable, Sendable {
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
