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

/// Bounded thread-safe registry mapping primary manga page image URLs to backup CDN/mirror URLs
/// (e.g. `data-sv1` / `data-sv2` / `data-original` / `data-cdn` or vBook `fallback` entries).
final class MangaImageFallbackRegistry: @unchecked Sendable {
    static let shared = MangaImageFallbackRegistry()

    private let lock = NSLock()
    private let maxEntries = 2048
    private var entries: [String: [String]] = [:]
    private var insertionOrder: [String] = []

    func register(primary: String, fallbacks: [String]) {
        let cleanPrimary = CuuTruyenDRMDescrambler.splitURLAndDRM(primary)
            .cleanURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPrimary.isEmpty, !fallbacks.isEmpty else { return }

        var cleaned: [String] = []
        var seen: Set<String> = [cleanPrimary]
        for raw in fallbacks {
            let candidate = CuuTruyenDRMDescrambler.splitURLAndDRM(raw)
                .cleanURL
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !candidate.isEmpty,
                  (candidate.hasPrefix("http://") || candidate.hasPrefix("https://")),
                  seen.insert(candidate).inserted else { continue }
            cleaned.append(candidate)
            if cleaned.count >= 4 { break }
        }
        guard !cleaned.isEmpty else { return }

        lock.lock()
        if var existing = entries[cleanPrimary] {
            var existingSet = Set(existing)
            for item in cleaned where existingSet.insert(item).inserted {
                existing.append(item)
                if existing.count >= 4 { break }
            }
            entries[cleanPrimary] = existing
        } else {
            if insertionOrder.count >= maxEntries {
                let dropCount = min(256, insertionOrder.count)
                for key in insertionOrder.prefix(dropCount) {
                    entries.removeValue(forKey: key)
                }
                insertionOrder.removeFirst(dropCount)
            }
            entries[cleanPrimary] = cleaned
            insertionOrder.append(cleanPrimary)
        }
        lock.unlock()
    }

    func fallbacks(for primary: String) -> [String] {
        let cleanPrimary = CuuTruyenDRMDescrambler.splitURLAndDRM(primary)
            .cleanURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPrimary.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        return entries[cleanPrimary] ?? []
    }
}

/// Refcounted in-flight manga page download deduplicator with live `URLSessionTask.priority` promotion,
/// tight `8s` request timeout, inferred CDN `Referer`, backup CDN fallback, and automatic MangaDex `uploads.mangadex.org` fallback.
actor MangaPageDownloadCoordinator {
    static let shared = MangaPageDownloadCoordinator()

    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Data?, Never>
    }

    private final class ActiveDownload {
        let token = UUID()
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
                let token = entry.token
                entry.waiters.append(Waiter(id: waiterID, continuation: cont))
                active[urlString] = entry

                entry.workTask = Task.detached(priority: highPriority ? .userInitiated : .utility) { [weak self] in
                    let data = await self?.performDownload(urlString: urlString, url: url, token: token)
                    await self?.finish(urlString: urlString, token: token, data: data)
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(urlString: urlString, waiterID: waiterID) }
        }
    }

    func promotePriority(for urlString: String) {
        guard let existing = active[urlString] else { return }
        if URLSessionTask.highPriority > existing.priority {
            existing.priority = URLSessionTask.highPriority
            existing.task?.priority = URLSessionTask.highPriority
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

    private func finish(urlString: String, token: UUID, data: Data?) {
        guard let existing = active[urlString], existing.token == token else { return }
        active.removeValue(forKey: urlString)
        let waiters = existing.waiters
        existing.waiters.removeAll()
        for w in waiters {
            w.continuation.resume(returning: data)
        }
    }

    private func setActiveTask(_ task: URLSessionDataTask?, for urlString: String, token: UUID) {
        guard let entry = active[urlString], entry.token == token else {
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

    private struct SingleRequestOutcome {
        let data: Data?
        let statusCode: Int?
        let transportFailed: Bool
        let isTimeoutOrReset: Bool
    }

    private func performSingleRequest(
        urlString: String,
        url: URL,
        token: UUID,
        refererOverride: String? = nil,
        forceReferer: Bool = false,
        stripReferer: Bool = false,
        timeout: TimeInterval = 8
    ) async -> SingleRequestOutcome {
        guard let entry = active[urlString], entry.token == token else {
            return SingleRequestOutcome(data: nil, statusCode: nil, transportFailed: false, isTimeoutOrReset: false)
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        MeineFastCDN.applyFastTransport(to: &req)
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(LiveMangaSourceEngine.userAgent(for: url), forHTTPHeaderField: "User-Agent")
        }
        if stripReferer {
            req.setValue(nil, forHTTPHeaderField: "Referer")
            req.setValue(nil, forHTTPHeaderField: "Origin")
        } else if forceReferer {
            if let refererOverride, !refererOverride.isEmpty {
                req.setValue(refererOverride, forHTTPHeaderField: "Referer")
            } else {
                req.setValue(nil, forHTTPHeaderField: "Referer")
            }
        } else if req.value(forHTTPHeaderField: "Referer") == nil {
            if let refererOverride, !refererOverride.isEmpty {
                req.setValue(refererOverride, forHTTPHeaderField: "Referer")
            } else if let ref = LiveMangaSourceEngine.inferredCDNReferer(for: url) {
                req.setValue(ref, forHTTPHeaderField: "Referer")
            }
        }
        if req.value(forHTTPHeaderField: "Accept") == nil {
            req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        }
        MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)

        let initialPriority = entry.priority
        let finalReq = req
        let result: (Data?, URLResponse?, Error?) = await withCheckedContinuation { cont in
            let task = MeineNetwork.mangaPageSession.dataTask(with: finalReq) { data, resp, err in
                cont.resume(returning: (data, resp, err))
            }
            task.priority = initialPriority
            Task { await self.setActiveTask(task, for: urlString, token: token) }
            task.resume()
        }
        setActiveTask(nil, for: urlString, token: token)

        if let err = result.2 {
            SharedDeadHostCache.shared.recordTransportError(err, for: url)
            let nsErr = err as NSError
            let timeoutOrReset = nsErr.domain == NSURLErrorDomain
                && (nsErr.code == NSURLErrorTimedOut || nsErr.code == NSURLErrorNetworkConnectionLost)
            let code = (result.1 as? HTTPURLResponse)?.statusCode
            return SingleRequestOutcome(data: nil, statusCode: code, transportFailed: true, isTimeoutOrReset: timeoutOrReset)
        }
        guard let data = result.0,
              let resp = result.1,
              let http = resp as? HTTPURLResponse else {
            let code = (result.1 as? HTTPURLResponse)?.statusCode
            return SingleRequestOutcome(data: nil, statusCode: code, transportFailed: false, isTimeoutOrReset: false)
        }
        SharedDeadHostCache.shared.recordHealthyHost(url.host)
        guard (200..<300).contains(http.statusCode),
              MangaPageDiskCache.isValidImageData(data, contentType: http.value(forHTTPHeaderField: "Content-Type")) else {
            return SingleRequestOutcome(data: nil, statusCode: http.statusCode, transportFailed: false, isTimeoutOrReset: false)
        }
        return SingleRequestOutcome(data: data, statusCode: http.statusCode, transportFailed: false, isTimeoutOrReset: false)
    }

    private func performDownload(urlString: String, url: URL, token: UUID) async -> Data? {
        let inferredReferer = LiveMangaSourceEngine.inferredCDNReferer(for: url)
        let upgraded = MangaImageURLUpgrader.upgrade(url.absoluteString, referer: inferredReferer)
        let primaryTargetURL = URL(string: upgraded.primaryURL) ?? url

        var lastOutcome = await performSingleRequest(
            urlString: urlString,
            url: primaryTargetURL,
            token: token,
            refererOverride: inferredReferer
        )
        if let primaryData = lastOutcome.data {
            return primaryData
        }
        guard !Task.isCancelled else { return nil }

        var activeURL = primaryTargetURL
        var triedURLs: Set<String> = [primaryTargetURL.absoluteString]

        if let fallbackStr = upgraded.fallbackOriginalURL,
           let fallbackURL = URL(string: fallbackStr),
           triedURLs.insert(fallbackURL.absoluteString).inserted {
            let shouldRetryOriginal: Bool = {
                if lastOutcome.transportFailed { return true }
                guard let code = lastOutcome.statusCode else { return true }
                return code == 403 || code == 404 || code == 410 || code >= 400
            }()
            if shouldRetryOriginal {
                let fallbackTry = await performSingleRequest(
                    urlString: urlString,
                    url: fallbackURL,
                    token: token,
                    refererOverride: inferredReferer
                )
                if let fallbackData = fallbackTry.data {
                    return fallbackData
                }
                lastOutcome = fallbackTry
                activeURL = fallbackURL
            }
        }
        guard !Task.isCancelled else { return nil }

        let isRetryableHTTP: (Int?) -> Bool = { code in
            guard let code else { return false }
            return code == 403 || code == 404 || (500..<600).contains(code)
        }

        // 1) On HTTP 403, retry once with alternate Referer (origin `scheme://host/` or stripped Referer).
        if lastOutcome.statusCode == 403 {
            let storedHeaders = CloudHTTPAuthRegistry.shared.headers(for: activeURL)
            let currentRef = storedHeaders.first(where: { $0.key.caseInsensitiveCompare("Referer") == .orderedSame })?.value
                ?? inferredReferer
            let originRef: String? = {
                if let currentRef,
                   let refURL = URL(string: currentRef),
                   let scheme = refURL.scheme,
                   let host = refURL.host {
                    let origin = refURL.port.map { "\(scheme)://\(host):\($0)/" } ?? "\(scheme)://\(host)/"
                    if origin.caseInsensitiveCompare(currentRef) != .orderedSame {
                        return origin
                    }
                }
                return nil
            }()
            let refTry = await performSingleRequest(
                urlString: urlString,
                url: activeURL,
                token: token,
                refererOverride: originRef,
                forceReferer: originRef != nil,
                stripReferer: originRef == nil,
                timeout: 7.0
            )
            if let refData = refTry.data {
                return refData
            }
            lastOutcome = refTry
            guard !Task.isCancelled else { return nil }
        }

        // 2) Try registered backup CDN URLs (e.g. `data-sv1` / `data-sv2` / `data-original` / `data-cdn` / vBook `fallback`).
        if isRetryableHTTP(lastOutcome.statusCode) || lastOutcome.transportFailed {
            let backupStrings = MangaImageFallbackRegistry.shared.fallbacks(for: urlString)
            for fbStr in backupStrings {
                guard !Task.isCancelled else { return nil }
                guard let fbURL = URL(string: fbStr),
                      triedURLs.insert(fbURL.absoluteString).inserted else { continue }
                let fbRef = LiveMangaSourceEngine.inferredCDNReferer(for: fbURL) ?? inferredReferer
                let fbTry = await performSingleRequest(
                    urlString: urlString,
                    url: fbURL,
                    token: token,
                    refererOverride: fbRef,
                    timeout: 7.0
                )
                if let fbData = fbTry.data {
                    return fbData
                }
            }
        }
        guard !Task.isCancelled else { return nil }

        // 3) Retry transient timeout/reset or 5xx once after a short 250ms backoff.
        let isTransientFailure = lastOutcome.isTimeoutOrReset
            || (lastOutcome.statusCode.map { (500..<600).contains($0) } ?? false)
        if isTransientFailure {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return nil }
            let retryTry = await performSingleRequest(
                urlString: urlString,
                url: activeURL,
                token: token,
                refererOverride: inferredReferer,
                timeout: 8.0
            )
            if let retryData = retryTry.data {
                return retryData
            }
            guard !Task.isCancelled else { return nil }
        }

        if let mdFallback = Self.mangaDexUploadsFallbackURL(for: url) {
            return await performSingleRequest(urlString: urlString, url: mdFallback, token: token, timeout: 7.0).data
        }
        return nil
    }
}

/// Lossless independent-tile (`<= 4096 px`) decoded manga/webtoon page representation.
/// Preserves 100% full horizontal resolution on ultra-tall Webtoon strips (`800-1200 × 24,000+ px`)
/// while ensuring no single `UIImage` / Metal texture ever exceeds `4096 px` or pins a `138-384 MB` parent `CGDataProvider`.
struct DecodedMangaPage: @unchecked Sendable {
    static let tileMaxPx: Int = 4096

    let pixelWidth: Int
    let pixelHeight: Int
    let tiles: [UIImage]
    let tilePixelHeights: [Int]
    let estimatedBytes: Int

    var aspectRatio: CGFloat {
        guard pixelWidth > 0 else { return 1.42 }
        return CGFloat(pixelHeight) / CGFloat(pixelWidth)
    }

    var isTiled: Bool {
        tiles.count > 1
    }

    /// Returns the direct `UIImage` ONLY for single-tile pages (`tiles.count == 1`).
    /// Never synthesizes or retains a full-strip `32,000 px` `UIImage` when `tiles.count > 1`!
    var singleImage: UIImage? {
        tiles.count == 1 ? tiles.first : nil
    }

    init(
        pixelWidth: Int,
        pixelHeight: Int,
        tiles: [UIImage],
        tilePixelHeights: [Int],
        estimatedBytes: Int? = nil
    ) {
        self.pixelWidth = max(1, pixelWidth)
        self.pixelHeight = max(1, pixelHeight)
        self.tiles = tiles
        self.tilePixelHeights = tilePixelHeights
        if let estimatedBytes {
            self.estimatedBytes = max(1, estimatedBytes)
        } else {
            var sum = 0
            for t in tiles {
                if let cg = t.cgImage {
                    sum += max(1, cg.bytesPerRow * cg.height)
                } else {
                    let tw = Int((t.size.width * t.scale).rounded())
                    let th = Int((t.size.height * t.scale).rounded())
                    sum += max(1, tw * th * 4)
                }
            }
            self.estimatedBytes = max(1, sum)
        }
    }

    init?(singleUIImage image: UIImage) {
        let cg: CGImage? = {
            if image.imageOrientation == .up, let direct = image.cgImage {
                return direct
            }
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1.0
            fmt.opaque = true
            let sz = CGSize(
                width: max(1, (image.size.width * image.scale).rounded()),
                height: max(1, (image.size.height * image.scale).rounded())
            )
            let rendered = UIGraphicsImageRenderer(size: sz, format: fmt).image { _ in
                image.draw(in: CGRect(origin: .zero, size: sz))
            }
            return rendered.cgImage ?? image.cgImage
        }()
        guard let cg, cg.width > 0, cg.height > 0 else { return nil }
        let normalizedUI = (image.imageOrientation == .up) ? image : UIImage(cgImage: cg)
        self.init(
            pixelWidth: cg.width,
            pixelHeight: cg.height,
            tiles: [normalizedUI],
            tilePixelHeights: [cg.height],
            estimatedBytes: max(1, cg.bytesPerRow * cg.height)
        )
    }

    /// Crops any top-left normalized `[0..1] × [0..1]` region cleanly into an independent `CGImage`,
    /// seamlessly compositing across 1 or 2+ adjacent `4096 px` tiles when a speech bubble or OCR window spans a tile seam.
    func cropCGImage(normalizedRect: CGRect) -> CGImage? {
        guard !tiles.isEmpty, pixelWidth > 0, pixelHeight > 0 else { return nil }
        let clamped = normalizedRect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !clamped.isNull, clamped.width > 0, clamped.height > 0 else { return nil }

        let x0 = max(0, min(pixelWidth - 1, Int(floor(clamped.minX * CGFloat(pixelWidth)))))
        let y0 = max(0, min(pixelHeight - 1, Int(floor(clamped.minY * CGFloat(pixelHeight)))))
        let x1 = max(x0 + 1, min(pixelWidth, Int(ceil(clamped.maxX * CGFloat(pixelWidth)))))
        let y1 = max(y0 + 1, min(pixelHeight, Int(ceil(clamped.maxY * CGFloat(pixelHeight)))))
        let cropW = x1 - x0
        let cropH = y1 - y0
        guard cropW >= 1, cropH >= 1 else { return nil }

        return autoreleasepool {
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: cropW,
                height: cropH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            ctx.interpolationQuality = .high

            var tileTop = 0
            var drewAny = false
            for (idx, tile) in tiles.enumerated() {
                let tileH = idx < tilePixelHeights.count
                    ? tilePixelHeights[idx]
                    : (tile.cgImage?.height ?? Int((tile.size.height * tile.scale).rounded()))
                let tileBottom = tileTop + tileH
                defer { tileTop = tileBottom }

                let interTop = max(y0, tileTop)
                let interBottom = min(y1, tileBottom)
                let interH = interBottom - interTop
                guard interH > 0, let tileCG = tile.cgImage else { continue }

                let scaleX = Double(tileCG.width) / Double(max(1, pixelWidth))
                let scaleY = Double(tileCG.height) / Double(max(1, tileH))
                let localX = max(0, Int(floor(Double(x0) * scaleX)))
                let localY = max(0, Int(floor(Double(interTop - tileTop) * scaleY)))
                let localW = max(1, min(tileCG.width - localX, Int(ceil(Double(cropW) * scaleX))))
                let localH = max(1, min(tileCG.height - localY, Int(ceil(Double(interH) * scaleY))))
                guard let slice = tileCG.cropping(to: CGRect(x: localX, y: localY, width: localW, height: localH)) else {
                    continue
                }

                // CoreGraphics bitmap context has bottom-left origin while y0..y1 is top-down
                let destTopOffset = interTop - y0
                let cgDestY = cropH - destTopOffset - interH
                ctx.draw(slice, in: CGRect(x: 0, y: cgDestY, width: cropW, height: interH))
                drewAny = true
            }
            return drewAny ? ctx.makeImage() : nil
        }
    }

    /// Builds a lightweight (`<= maxPixelEdge`) representative `UIImage` for Reverse Image Search
    /// without ever allocating or holding a `138 MB` full-strip bitmap on tiled Webtoons.
    func makeSearchThumbnail(maxPixelEdge: Int = 1600) -> UIImage? {
        guard !tiles.isEmpty, pixelWidth > 0, pixelHeight > 0 else { return nil }
        let safeMax = max(320, maxPixelEdge)

        if tiles.count == 1, let first = tiles.first {
            if max(pixelWidth, pixelHeight) <= safeMax {
                return first
            }
            guard let cg = first.cgImage else { return first }
            return Self.downsampleCGToUIImage(cg, maxPixelEdge: safeMax)
        }

        // For tall multi-tile Webtoon strips, extract a crisp panel-proportioned window (~1.75:1) from the upper-center content
        // so Reverse Image Search engines receive sharp full-width artwork instead of a 60×1600 vertical thread.
        let panelPixelH = min(pixelHeight, max(pixelWidth, Int((Double(pixelWidth) * 1.75).rounded())))
        let startPixelY: Int = {
            if pixelHeight <= panelPixelH { return 0 }
            // Skip potential top banner/logo margin (~12% down, clamped safely)
            return min(pixelHeight - panelPixelH, max(0, min(pixelHeight / 6, pixelWidth / 2)))
        }()
        let normRect = CGRect(
            x: 0,
            y: CGFloat(startPixelY) / CGFloat(pixelHeight),
            width: 1.0,
            height: CGFloat(panelPixelH) / CGFloat(pixelHeight)
        )
        if let panelCG = cropCGImage(normalizedRect: normRect) {
            if max(panelCG.width, panelCG.height) <= safeMax {
                return UIImage(cgImage: panelCG)
            }
            return Self.downsampleCGToUIImage(panelCG, maxPixelEdge: safeMax)
        }
        return tiles.first
    }

    private static func downsampleCGToUIImage(_ cg: CGImage, maxPixelEdge: Int) -> UIImage? {
        let w = cg.width
        let h = cg.height
        guard w > 0, h > 0 else { return nil }
        let scale = min(1.0, Double(maxPixelEdge) / Double(max(w, h)))
        let dstW = max(1, Int((Double(w) * scale).rounded()))
        let dstH = max(1, Int((Double(h) * scale).rounded()))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return UIImage(cgImage: cg) }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        guard let out = ctx.makeImage() else { return UIImage(cgImage: cg) }
        return UIImage(cgImage: out)
    }
}

/// High-throughput Ring-Buffer image loader & decoder for zero-extraction CBZ/ZIP,
/// native PDF comics, local image folders, and remote page URLs.
/// Uses actor-free `MangaPageDiskCache`, deduplicated `MangaPageDownloadCoordinator`,
/// independent `4096 px` tile backing stores (zero `8192 px` height crush!), and dynamic mega-strip concurrency bounds.
actor MangaRingBufferCache {
    static let prefetchAhead = 4
    static let retainBehind = 5
    private static let maxConcurrentDecodes = 4
    private static let maxDecodedByteBudget: Int = 140 * 1024 * 1024

    /// Thread-safe synchronous RAM mirror enabling 0ms zero-flash tile hits during scroll-back.
    private final class SyncPageBox: @unchecked Sendable {
        private let lock = NSLock()
        private var store: [Int: (page: DecodedMangaPage, cropped: Bool)] = [:]
        private var ratios: [Int: CGFloat] = [:]

        func getPage(at index: Int, autoCrop: Bool) -> DecodedMangaPage? {
            lock.lock()
            defer { lock.unlock() }
            if let entry = store[index], entry.cropped == autoCrop { return entry.page }
            return nil
        }

        func getRatio(at index: Int) -> CGFloat? {
            lock.lock()
            defer { lock.unlock() }
            return ratios[index]
        }

        func setPage(_ page: DecodedMangaPage, at index: Int, autoCrop: Bool) {
            lock.lock()
            store[index] = (page, autoCrop)
            if page.pixelWidth > 0 {
                ratios[index] = page.aspectRatio
            }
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

    private let syncMirror = SyncPageBox()
    private var archiveURL: URL?
    private var archiveEntries: [ZIPEntry] = []
    private var pdfURL: URL?
    private var pdfDocumentBox: SendablePDFBox?
    private var pdfPageCount: Int = 0
    private var pageURLs: [String] = []
    private var decoded: [Int: (page: DecodedMangaPage, cropped: Bool, bytes: Int)] = [:]
    private var decodedTotalBytes: Int = 0
    private var lastAnchorIndex: Int = 0
    private var aspectRatios: [Int: CGFloat] = [:]
    private var inFlight: [Int: (token: UUID, task: Task<DecodedMangaPage?, Never>, cropped: Bool)] = [:]
    private var rawPrefetchTasks: [Int: (token: UUID, task: Task<Void, Never>)] = [:]
    private var targetPixelWidth: Int = 1440
    private var configuredPrefetchAhead: Int = MangaRingBufferCache.prefetchAhead
    private var isMegaStripChapter: Bool = false

    private struct DecodeWaiter {
        let id: UUID
        let highPriority: Bool
        let continuation: CheckedContinuation<Bool, Never>
    }

    private var activeDecodes = 0
    private var decodeWaiters: [DecodeWaiter] = []

    private var effectiveMaxConcurrentDecodes: Int {
        isMegaStripChapter ? 2 : Self.maxConcurrentDecodes
    }

    /// Maximum pages ahead to decode into live in-RAM bitmaps (tightened to 1 in mega-strip mode to bound RAM).
    private var effectivePrefetchAhead: Int {
        isMegaStripChapter ? 1 : configuredPrefetchAhead
    }

    /// Maximum pages ahead to download raw compressed bytes into `MangaPageDiskCache` (decoupled from bitmap cap!).
    private var effectiveRawPrefetchAhead: Int {
        if isMegaStripChapter {
            return max(configuredPrefetchAhead, 4)
        }
        if ThermalGovernor.currentTier >= .throttled {
            return effectivePrefetchAhead
        }
        return max(effectivePrefetchAhead, min(8, effectivePrefetchAhead + 3))
    }

    private var effectiveRetainBehind: Int {
        isMegaStripChapter ? 1 : Self.retainBehind
    }

    private func insertDecodedPage(_ page: DecodedMangaPage, at index: Int, autoCrop: Bool) {
        let wasMegaStrip = isMegaStripChapter
        if page.pixelHeight > 8192 {
            isMegaStripChapter = true
        }
        let bytes = page.estimatedBytes
        if let prev = decoded[index] {
            decodedTotalBytes = max(0, decodedTotalBytes - prev.bytes)
        }
        decoded[index] = (page, autoCrop, bytes)
        decodedTotalBytes += bytes
        syncMirror.setPage(page, at: index, autoCrop: autoCrop)
        if page.pixelWidth > 0 {
            aspectRatios[index] = page.aspectRatio
        }
        if !wasMegaStrip && isMegaStripChapter {
            // Immediately tighten decoded bitmap ring window & cancel distant bitmap decodes so 4 mega-strips never decode 552 MB at once,
            // while keeping raw byte downloads prefetching ahead into disk cache!
            let count = max(1, totalPages())
            let anchor = min(max(lastAnchorIndex, 0), count - 1)
            let low = max(0, anchor - 1)
            let high = min(count - 1, anchor + 1)
            let tightRange = low...high
            for key in Array(decoded.keys) where !tightRange.contains(key) {
                if let removed = decoded.removeValue(forKey: key) {
                    decodedTotalBytes = max(0, decodedTotalBytes - removed.bytes)
                }
            }
            syncMirror.evictOutside(tightRange)
            for (key, entry) in inFlight where !tightRange.contains(key) {
                entry.task.cancel()
                inFlight.removeValue(forKey: key)
            }
            scheduleRawDiskPrefetch(around: anchor, decodedHigh: high, count: count)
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

    nonisolated func syncCachedPage(at index: Int, autoCrop: Bool) -> DecodedMangaPage? {
        syncMirror.getPage(at: index, autoCrop: autoCrop)
    }

    nonisolated func syncCachedImage(at index: Int, autoCrop: Bool) -> UIImage? {
        syncMirror.getPage(at: index, autoCrop: autoCrop)?.singleImage
    }

    nonisolated func syncCachedAspectRatio(at index: Int) -> CGFloat? {
        syncMirror.getRatio(at: index)
    }

    private nonisolated static func prewarmSingleRawPage(_ rawURL: String, highPriority: Bool) async {
        guard !Task.isCancelled else { return }
        if rawURL.lowercased().hasPrefix("data:image/") {
            return
        }
        if VBookUpstreamEngine.isVBookImageScriptURL(rawURL) {
            if let diskData = MangaPageDiskCache.read(for: rawURL),
               MangaPageDiskCache.isValidImageData(diskData) {
                return
            }
            if let data = await VBookUpstreamEngine.decodeVBookImageScriptURL(rawURL),
               !Task.isCancelled,
               MangaPageDiskCache.isValidImageData(data) {
                MangaPageDiskCache.write(data, for: rawURL)
            }
            return
        }
        if HentaiParkUpstreamEngine.isLazyComicPageURL(rawURL) {
            if let diskData = MangaPageDiskCache.read(for: rawURL),
               MangaPageDiskCache.isValidImageData(diskData) {
                return
            }
            for attempt in 0...1 {
                guard !Task.isCancelled else { return }
                guard let resolvedRaw = await HentaiParkUpstreamEngine.resolveLazyComicPageURL(rawURL, retry: attempt) else { continue }
                let (cleanResolved, _) = CuuTruyenDRMDescrambler.splitURLAndDRM(resolvedRaw)
                guard let url = MediaLocator.url(for: cleanResolved), !url.isFileURL else { continue }
                if let data = await MangaPageDownloadCoordinator.shared.fetch(
                    urlString: cleanResolved,
                    url: url,
                    highPriority: highPriority
                ), !Task.isCancelled, MangaPageDiskCache.isValidImageData(data) {
                    MangaPageDiskCache.write(data, for: rawURL)
                    return
                }
            }
            return
        }
        let (cleanURLString, _) = CuuTruyenDRMDescrambler.splitURLAndDRM(rawURL)
        guard !cleanURLString.isEmpty,
              !LazyZIPArchiveEngine.isLazyZIPURL(cleanURLString),
              let url = MediaLocator.url(for: cleanURLString),
              !url.isFileURL,
              !MangaPageDiskCache.exists(for: cleanURLString) else { return }
        if let data = await MangaPageDownloadCoordinator.shared.fetch(
            urlString: cleanURLString,
            url: url,
            highPriority: highPriority
        ), !Task.isCancelled {
            MangaPageDiskCache.write(data, for: cleanURLString)
        }
    }

    /// Quietly downloads the first chapter pages (including `vbook-img://` scrambled/custom-header pages)
    /// into `MangaPageDiskCache` so tapping Read immediately promotes or reuses the same work!
    nonisolated static func prewarmLeadingPages(urls: [String], count: Int = 4) {
        let slice = Array(urls.prefix(max(1, min(count, 6))))
        guard !slice.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in
                for (idx, rawURL) in slice.enumerated() {
                    group.addTask {
                        await Self.prewarmSingleRawPage(rawURL, highPriority: idx < 2)
                    }
                }
            }
        }
    }

    func configure(archivePath: String?, pageURLs: [String], screenPixelWidth: Int = 1440, prefetchAhead: Int = MangaRingBufferCache.prefetchAhead) async -> Int {
        clearDecodedImages()
        aspectRatios.removeAll()
        syncMirror.removeAll(clearRatios: true)
        self.isMegaStripChapter = false
        self.configuredPrefetchAhead = max(1, min(prefetchAhead, 16))
        self.targetPixelWidth = min(max(screenPixelWidth, 1290), 2560)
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
            let ext = url.pathExtension.lowercased()
            if ext == "pdf" {
                if let doc = MangaPDFRenderer.openDocument(at: url), doc.numberOfPages > 0 {
                    self.pdfURL = url
                    self.pdfDocumentBox = SendablePDFBox(doc)
                    self.pdfPageCount = doc.numberOfPages
                    return doc.numberOfPages
                }
            } else if ["cbr", "cb7", "cbt", "rar", "7z", "tar"].contains(ext) {
                if let extractedURLs = try? await ExtendedComicArchiveEngine.extractComicImages(from: url),
                   !extractedURLs.isEmpty {
                    self.pageURLs = extractedURLs.map { $0.absoluteString }
                    return extractedURLs.count
                }
            } else if let entries = LocalFileAccessBroker.shared.withCoordinatedRead(at: url, { coordURL in
                try ZIPStreamArchive.sortedImageEntries(at: coordURL)
            }), !entries.isEmpty {
                self.archiveURL = url
                self.archiveEntries = entries
                return entries.count
            } else if let extractedURLs = try? await ExtendedComicArchiveEngine.extractComicImages(from: url),
                      !extractedURLs.isEmpty {
                self.pageURLs = extractedURLs.map { $0.absoluteString }
                return extractedURLs.count
            }
        }
        return self.pageURLs.count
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

    func decodedPage(at index: Int, autoCrop: Bool, forceReload: Bool = false) async -> DecodedMangaPage? {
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
            return cached.page
        }

        let loaded: DecodedMangaPage?
        let alreadyCropped: Bool
        if let running = inFlight[index], running.cropped == autoCrop {
            if pageURLs.indices.contains(index) {
                let rawPageURL = pageURLs[index]
                if !rawPageURL.lowercased().hasPrefix("file://") && !rawPageURL.hasPrefix("/") {
                    let (cleanURL, _) = CuuTruyenDRMDescrambler.splitURLAndDRM(rawPageURL)
                    if !cleanURL.isEmpty {
                        await MangaPageDownloadCoordinator.shared.promotePriority(for: cleanURL)
                    }
                }
            }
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
        let finalPage = (autoCrop && !alreadyCropped) ? Self.applyAutoCropIfSinglePage(loaded) : loaded
        insertDecodedPage(finalPage, at: index, autoCrop: autoCrop)
        return finalPage
    }

    func image(at index: Int, autoCrop: Bool, forceReload: Bool = false) async -> UIImage? {
        guard let page = await decodedPage(at: index, autoCrop: autoCrop, forceReload: forceReload) else {
            return nil
        }
        return page.singleImage ?? page.makeSearchThumbnail(maxPixelEdge: 1600)
    }

    /// Prefetches the current visible page FIRST (high priority, preventing visible-page starvation!),
    /// followed by configurable lookahead pages (decoupling raw byte network prefetch from bitmap decode cap
    /// in mega-strip mode), and evicts pages outside the ring window or byte budget.
    func updateWindow(around current: Int, autoCrop: Bool) {
        let count = totalPages()
        guard count > 0 else { return }
        let safe = min(max(current, 0), count - 1)
        lastAnchorIndex = safe
        let low = max(0, safe - effectiveRetainBehind)
        let high = min(count - 1, safe + effectivePrefetchAhead)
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
                    let page = await task.value
                    await self?.storePrefetched(page, at: idx, token: token, autoCrop: autoCrop)
                }
            }
        }

        scheduleRawDiskPrefetch(around: safe, decodedHigh: high, count: count)
    }

    /// Downloads raw compressed image bytes ahead into `MangaPageDiskCache` beyond the decoded bitmap cap
    /// so mega-strip chapters never stall on HTTP when scrolling forward while RAM stays tightly bounded!
    private func scheduleRawDiskPrefetch(around safe: Int, decodedHigh: Int, count: Int) {
        let isLazyGallery = pageURLs.first.map { HentaiParkUpstreamEngine.isLazyComicPageURL($0) } ?? false
        let effectiveAhead = isLazyGallery ? min(effectiveRawPrefetchAhead, 2) : effectiveRawPrefetchAhead
        let rawHigh = min(count - 1, safe + effectiveAhead)
        let rawRange = (decodedHigh + 1)...max(decodedHigh + 1, rawHigh)
        for (key, entry) in rawPrefetchTasks where key <= decodedHigh || key > rawHigh {
            entry.task.cancel()
            rawPrefetchTasks.removeValue(forKey: key)
        }
        guard pdfURL == nil, archiveURL == nil, decodedHigh < rawHigh else { return }
        for idx in rawRange where idx <= rawHigh && pageURLs.indices.contains(idx) {
            if decoded[idx] != nil || inFlight[idx] != nil || rawPrefetchTasks[idx] != nil {
                continue
            }
            let rawURL = pageURLs[idx]
            if rawURL.lowercased().hasPrefix("file://") || rawURL.hasPrefix("/") {
                continue
            }
            let token = UUID()
            let task = Task.detached(priority: .utility) { [weak self] in
                await Self.prewarmSingleRawPage(rawURL, highPriority: false)
                await self?.finishRawPrefetch(at: idx, token: token)
            }
            rawPrefetchTasks[idx] = (token, task)
        }
    }

    private func finishRawPrefetch(at index: Int, token: UUID) {
        if rawPrefetchTasks[index]?.token == token {
            rawPrefetchTasks.removeValue(forKey: index)
        }
    }

    /// Evicts all in-memory decoded images for chapters far from the active viewport or on memory pressure.
    func clearDecodedImages() {
        decoded.removeAll()
        decodedTotalBytes = 0
        syncMirror.removeAll(clearRatios: false)
        for entry in inFlight.values { entry.task.cancel() }
        inFlight.removeAll()
        for entry in rawPrefetchTasks.values { entry.task.cancel() }
        rawPrefetchTasks.removeAll()
    }

    private func storePrefetched(_ page: DecodedMangaPage?, at index: Int, token: UUID, autoCrop: Bool) {
        guard inFlight[index]?.token == token else { return }
        inFlight.removeValue(forKey: index)
        guard let page else { return }
        insertDecodedPage(page, at: index, autoCrop: autoCrop)
    }

    /// Cancellable LIFO CPU-decode slot acquisition prioritizing visible pages ahead of background prefetches.
    /// IMPORTANT: Acquired ONLY around CPU image decoding/unscrambling — NEVER held across network HTTP downloads!
    private func acquireDecodeSlot(highPriority: Bool) async -> Bool {
        if Task.isCancelled { return false }
        if activeDecodes < effectiveMaxConcurrentDecodes {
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
        if !decodeWaiters.isEmpty && activeDecodes <= effectiveMaxConcurrentDecodes {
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

    private static func applyAutoCropIfSinglePage(_ page: DecodedMangaPage) -> DecodedMangaPage {
        guard page.tiles.count == 1, let first = page.tiles.first else {
            return page
        }
        let cropped = MangaAutoCrop.cropWhitespace(from: first)
        return DecodedMangaPage(singleUIImage: cropped) ?? page
    }

    private func makeDecodeTask(for index: Int, autoCrop: Bool, highPriority: Bool, bypassDiskCache: Bool = false) -> Task<DecodedMangaPage?, Never> {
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
            // Always cache ONLY the raw `cleanURLString` bytes on disk (never write lossy/bloated `#unscrambled` JPEGs!).
            var fetchedBytes: Data? = nil
            var effectiveDRM: String? = nil
            var writeVerifiedRawKey: String? = nil
            var readFromDiskKey: String? = nil

            if let rawURL, pdfFileURL == nil, archURL == nil {
                if rawURL.lowercased().hasPrefix("data:image/") {
                    if let comma = rawURL.firstIndex(of: ",") {
                        let b64 = String(rawURL[rawURL.index(after: comma)...])
                        fetchedBytes = VBookJSRuntime.decodeFlexibleBase64(b64)
                    }
                } else if VBookUpstreamEngine.isVBookImageScriptURL(rawURL) {
                    if bypassDiskCache {
                        MangaPageDiskCache.remove(for: rawURL)
                    }
                    if !bypassDiskCache,
                       let diskData = MangaPageDiskCache.read(for: rawURL),
                       MangaPageDiskCache.isValidImageData(diskData) {
                        fetchedBytes = diskData
                        readFromDiskKey = rawURL
                    } else if let data = await VBookUpstreamEngine.decodeVBookImageScriptURL(rawURL),
                              !Task.isCancelled {
                        fetchedBytes = data
                        writeVerifiedRawKey = rawURL
                    }
                } else if HentaiParkUpstreamEngine.isLazyComicPageURL(rawURL) {
                    if bypassDiskCache {
                        MangaPageDiskCache.remove(for: rawURL)
                    }
                    let lazyDRM: String? = {
                        if let desc = HentaiParkUpstreamEngine.parseLazyComicPageURL(rawURL), desc.jmSegments > 1 {
                            return "jm_strips:\(desc.jmSegments)"
                        }
                        return nil
                    }()
                    if !bypassDiskCache,
                       let diskData = MangaPageDiskCache.read(for: rawURL),
                       MangaPageDiskCache.isValidImageData(diskData) {
                        fetchedBytes = diskData
                        effectiveDRM = lazyDRM
                        readFromDiskKey = rawURL
                    } else {
                        let startAttempt = bypassDiskCache ? 1 : 0
                        for attempt in startAttempt...1 {
                            guard !Task.isCancelled else { break }
                            guard let resolvedRaw = await HentaiParkUpstreamEngine.resolveLazyComicPageURL(rawURL, retry: attempt) else { continue }
                            let (cleanResolved, drmTok) = CuuTruyenDRMDescrambler.splitURLAndDRM(resolvedRaw)
                            guard let url = MediaLocator.url(for: cleanResolved) else { continue }
                            if let data = await MangaPageDownloadCoordinator.shared.fetch(
                                urlString: cleanResolved,
                                url: url,
                                highPriority: highPriority
                            ), !Task.isCancelled, MangaPageDiskCache.isValidImageData(data) {
                                fetchedBytes = data
                                effectiveDRM = drmTok ?? lazyDRM
                                writeVerifiedRawKey = rawURL
                                break
                            }
                        }
                    }
                } else if rawURL.lowercased().hasPrefix("file://") || rawURL.hasPrefix("/") {
                    let localFileURL: URL? = rawURL.hasPrefix("/")
                        ? URL(fileURLWithPath: rawURL)
                        : (URL(string: rawURL) ?? MediaLocator.url(for: rawURL))
                    if let localFileURL {
                        let resolvedURL = LocalFileAccessBroker.relocateSandboxPathIfNeeded(localFileURL)
                        if FileManager.default.fileExists(atPath: resolvedURL.path) {
                            fetchedBytes = (try? Data(contentsOf: resolvedURL))
                                ?? LocalFileAccessBroker.shared.readDataCoordinated(at: resolvedURL)
                        } else {
                            _ = await LocalFileAccessHelper.ensureLocalReady(resolvedURL, timeoutSeconds: 10)
                            fetchedBytes = LocalFileAccessBroker.shared.readDataCoordinated(at: resolvedURL)
                        }
                    }
                } else {
                    let (cleanURLString, drmToken) = CuuTruyenDRMDescrambler.splitURLAndDRM(rawURL)
                    let legacyUnscrambledKey = cleanURLString + "#unscrambled"
                    if bypassDiskCache {
                        MangaPageDiskCache.remove(for: cleanURLString)
                        MangaPageDiskCache.remove(for: legacyUnscrambledKey)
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
                        } else if !bypassDiskCache,
                                  let diskData = MangaPageDiskCache.read(for: cleanURLString),
                                  MangaPageDiskCache.isValidImageData(diskData) {
                            fetchedBytes = diskData
                            effectiveDRM = drmToken
                            readFromDiskKey = cleanURLString
                        } else if let data = await MangaPageDownloadCoordinator.shared.fetch(
                            urlString: cleanURLString,
                            url: url,
                            highPriority: highPriority
                        ), !Task.isCancelled {
                            fetchedBytes = data
                            effectiveDRM = drmToken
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

            var decodedPage: DecodedMangaPage?
            if let pdfBox, index >= 0, index < pdfCount {
                if let img = MangaPDFRenderer.renderPage(in: pdfBox.doc, pageIndex: index, maxPixelWidth: CGFloat(maxW)) {
                    decodedPage = DecodedMangaPage(singleUIImage: img)
                }
            } else if let pdfFileURL, index >= 0, index < pdfCount {
                if let img = MangaPDFRenderer.renderPage(at: pdfFileURL, pageIndex: index, maxPixelWidth: CGFloat(maxW)) {
                    decodedPage = DecodedMangaPage(singleUIImage: img)
                }
            } else if let archURL, let entry {
                if let data = LocalFileAccessBroker.shared.withCoordinatedRead(at: archURL, { coordURL in
                    try ZIPStreamArchive.readEntry(entry, from: coordURL)
                }) {
                    decodedPage = Self.decodeTiledWidthAware(data: data, minRetinaPixelWidth: maxW, cuuTruyenDRM: nil)
                }
            } else if let bytes = fetchedBytes {
                decodedPage = Self.decodeTiledWidthAware(data: bytes, minRetinaPixelWidth: maxW, cuuTruyenDRM: effectiveDRM)
                if decodedPage == nil, let staleDiskKey = readFromDiskKey {
                    MangaPageDiskCache.remove(for: staleDiskKey)
                }
                if decodedPage != nil, let rawSaveKey = writeVerifiedRawKey {
                    Task.detached(priority: .utility) {
                        MangaPageDiskCache.write(bytes, for: rawSaveKey)
                    }
                }
            }

            guard let decodedPage, !Task.isCancelled else { return nil }
            if autoCrop {
                return Self.applyAutoCropIfSinglePage(decodedPage)
            }
            return decodedPage
        }
    }

    /// Horizontal-width-only `CGImageSource` decoder with Independent `4096 px` Tile Backing Store
    /// and lossless full-height Cứu Truyện DRM unscrambling:
    /// - Eliminates the `8192 px` vertical height clamp so `800–1200 × 24,000+ px` Webtoon strips keep 100% native width!
    /// - Slices tall strips (`outH > 4096`) into independent `outW × tileOutH` sRGB bitmaps (`~14 MB` each), releasing `lazyCG` immediately so no tile pins the `138–384 MB` parent `CGDataProvider`.
    static func decodeTiledWidthAware(data: Data, minRetinaPixelWidth: Int, cuuTruyenDRM: String?) -> DecodedMangaPage? {
        let cfData = data as CFData
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(cfData, sourceOpts as CFDictionary) else {
            guard let fallbackUI = UIImage(data: data) else { return nil }
            let ready = fallbackUI.preparingForDisplay() ?? fallbackUI
            return DecodedMangaPage(singleUIImage: ready)
        }

        let lazyOpts: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: false
        ]
        let minRetinaWidth = max(CGFloat(minRetinaPixelWidth), 1290.0)
        let tileMaxPx = DecodedMangaPage.tileMaxPx

        // 1. Cứu Truyện DRM pages: reassemble at 100% full unscrambled height directly into independent `<= 4096 px` tiles!
        if let drm = cuuTruyenDRM, !drm.isEmpty,
           let lazyCG = CGImageSourceCreateImageAtIndex(src, 0, lazyOpts as CFDictionary),
           let drmTiled = CuuTruyenDRMDescrambler.unscrambleToTiledPage(
               image: lazyCG,
               drmDataBase64: drm,
               minRetinaWidth: minRetinaWidth,
               tileMaxPx: tileMaxPx
           ) {
            return drmTiled
        }

        // 2. Check EXIF orientation: if non-upright rotated photo scan, normalize upright via ImageIO transform first
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let exifOrientation = props[kCGImagePropertyOrientation] as? Int,
           exifOrientation != 1 {
            let pw = (props[kCGImagePropertyPixelWidth] as? CGFloat) ?? minRetinaWidth
            let ph = (props[kCGImagePropertyPixelHeight] as? CGFloat) ?? minRetinaWidth
            let maxEdge = Int(ceil(max(pw, ph)))
            if maxEdge <= 8192 {
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: false,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(Int(minRetinaWidth), min(maxEdge, 4096))
                ]
                if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                    let ui = UIImage(cgImage: cg)
                    let ready = ui.preparingForDisplay() ?? ui
                    return DecodedMangaPage(singleUIImage: ready)
                }
            }
        }

        var lazyCG: CGImage? = CGImageSourceCreateImageAtIndex(src, 0, lazyOpts as CFDictionary)
        guard let sourceCG = lazyCG else {
            guard let fallbackUI = UIImage(data: data) else { return nil }
            let ready = fallbackUI.preparingForDisplay() ?? fallbackUI
            return DecodedMangaPage(singleUIImage: ready)
        }

        let pw = sourceCG.width
        let ph = sourceCG.height
        guard pw > 0, ph > 0 else { return nil }

        // Horizontal scale ONLY — NEVER clamp height to 8192!
        let targetWidthPx = max(minRetinaWidth, CGFloat(pw) <= minRetinaWidth * 1.25 ? CGFloat(pw) : minRetinaWidth)
        let scale: CGFloat = (CGFloat(pw) <= targetWidthPx * 1.25) ? 1.0 : (targetWidthPx / CGFloat(pw))
        let outW = max(1, Int((CGFloat(pw) * scale).rounded()))
        let outH = max(1, Int((CGFloat(ph) * scale).rounded()))

        // Fast path for standard unscaled pages (`scale == 1.0 && outH <= 4096`):
        // Skip redundant software `CGContext` blit; decode directly via hardware-accelerated `preparingForDisplay()`!
        if scale == 1.0 && outH <= tileMaxPx {
            let directResult: DecodedMangaPage = autoreleasepool {
                let rawUI = UIImage(cgImage: sourceCG)
                let readyUI = rawUI.preparingForDisplay() ?? rawUI
                let readyCG = readyUI.cgImage ?? sourceCG
                return DecodedMangaPage(
                    pixelWidth: pw,
                    pixelHeight: ph,
                    tiles: [readyUI],
                    tilePixelHeights: [ph],
                    estimatedBytes: max(1, readyCG.bytesPerRow * readyCG.height)
                )
            }
            lazyCG = nil
            return directResult
        }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        // Single scaled page (`scale < 1.0 && outH <= 4096`): render into one independent sRGB bitmap context
        if outH <= tileMaxPx {
            let singleResult: DecodedMangaPage? = autoreleasepool {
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
                ctx.draw(sourceCG, in: CGRect(x: 0, y: 0, width: outW, height: outH))
                guard let renderedCG = ctx.makeImage() else { return nil }
                let ui = UIImage(cgImage: renderedCG)
                return DecodedMangaPage(
                    pixelWidth: outW,
                    pixelHeight: outH,
                    tiles: [ui],
                    tilePixelHeights: [outH],
                    estimatedBytes: max(1, renderedCG.bytesPerRow * renderedCG.height)
                )
            }
            lazyCG = nil
            if let singleResult { return singleResult }
        }

        // Tall Webtoon strip (`outH > 4096`): slice vertically into independent `<= 4096 px` sRGB backing stores!
        let expectedTileCount = (outH + tileMaxPx - 1) / tileMaxPx
        var tiles: [UIImage] = []
        var tileHeights: [Int] = []
        var totalBytes = 0
        tiles.reserveCapacity(expectedTileCount)
        tileHeights.reserveCapacity(expectedTileCount)

        var tileTopOutY = 0
        while tileTopOutY < outH {
            if Task.isCancelled {
                lazyCG = nil
                return nil
            }
            let tileOutH = min(tileMaxPx, outH - tileTopOutY)
            let tileBottomOutY = tileTopOutY + tileOutH

            let builtTile: (UIImage, Int)? = autoreleasepool {
                let srcYf0 = CGFloat(tileTopOutY) / scale
                let srcYf1 = CGFloat(tileBottomOutY) / scale
                let cropY0 = max(0, min(ph - 1, Int(floor(srcYf0))))
                let cropY1 = max(cropY0 + 1, min(ph, Int(ceil(srcYf1))))
                let cropRect = CGRect(x: 0, y: cropY0, width: pw, height: cropY1 - cropY0)
                guard let bandCG = sourceCG.cropping(to: cropRect) else { return nil }

                guard let ctx = CGContext(
                    data: nil,
                    width: outW,
                    height: tileOutH,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return nil }
                ctx.interpolationQuality = .high

                let drawTopY = (CGFloat(cropY0) * scale) - CGFloat(tileTopOutY)
                let drawH = CGFloat(cropY1 - cropY0) * scale
                let cgDrawY = CGFloat(tileOutH) - drawTopY - drawH
                ctx.draw(bandCG, in: CGRect(x: 0, y: cgDrawY, width: CGFloat(outW), height: drawH))

                guard let independentCG = ctx.makeImage() else { return nil }
                let bytes = max(1, independentCG.bytesPerRow * independentCG.height)
                return (UIImage(cgImage: independentCG), bytes)
            }

            guard let (tileImg, tileBytes) = builtTile else {
                lazyCG = nil
                return nil
            }
            tiles.append(tileImg)
            tileHeights.append(tileOutH)
            totalBytes += tileBytes
            tileTopOutY = tileBottomOutY
        }

        // Release lazyCG immediately so parent ImageIO data provider is freed!
        lazyCG = nil
        guard !tiles.isEmpty else { return nil }
        return DecodedMangaPage(
            pixelWidth: outW,
            pixelHeight: outH,
            tiles: tiles,
            tilePixelHeights: tileHeights,
            estimatedBytes: totalBytes
        )
    }
}

/// Decodes Cứu Truyện `#v4|dy-h|...` XOR-encrypted `drm_data` strip tables AND JM (`18comic`) `#meine_jm_strips=<N>`
/// reversed horizontal strip transforms, reassembling scrambled manga pages cleanly at 100% full height.
enum CuuTruyenDRMDescrambler {
    static let urlFragmentPrefix = "#meine_ct_drm="
    static let jmFragmentPrefix = "#meine_jm_strips="
    private static let jmTokenPrefix = "jm_strips:"
    private static let xorKeyBytes: [UInt8] = Array("3141592653589793".utf8)

    struct Strip: Equatable, Sendable {
        let destY: Int
        let height: Int
    }

    private struct PositionedStrip {
        let srcY: Int
        let destY: Int
        let height: Int
    }

    static func attachDRM(_ drmDataBase64: String?, to imageURL: String) -> String {
        guard let drm = drmDataBase64?.trimmingCharacters(in: .whitespacesAndNewlines), !drm.isEmpty else {
            return imageURL
        }
        if drm.hasPrefix(jmTokenPrefix) {
            let countPart = String(drm.dropFirst(jmTokenPrefix.count))
            return "\(imageURL)\(jmFragmentPrefix)\(countPart)"
        }
        let encoded = drm.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? drm
        return "\(imageURL)\(urlFragmentPrefix)\(encoded)"
    }

    static func splitURLAndDRM(_ rawURL: String) -> (cleanURL: String, drmDataBase64: String?) {
        if let range = rawURL.range(of: urlFragmentPrefix) {
            let clean = String(rawURL[..<range.lowerBound])
            let rawFrag = String(rawURL[range.upperBound...])
            let decoded = rawFrag.removingPercentEncoding ?? rawFrag
            return (clean, decoded.isEmpty ? nil : decoded)
        }
        if let jmRange = rawURL.range(of: jmFragmentPrefix) {
            let clean = String(rawURL[..<jmRange.lowerBound])
            let rawNum = String(rawURL[jmRange.upperBound...]).split(separator: "&").first.map(String.init) ?? ""
            if let segments = Int(rawNum), segments > 1 {
                return (clean, "\(jmTokenPrefix)\(segments)")
            }
            return (clean, nil)
        }
        return (rawURL, nil)
    }

    static func decodeJMStrips(segments: Int, imageHeight: Int) -> [Strip] {
        guard segments > 1, imageHeight >= segments else { return [] }
        let stripHeight = imageHeight / segments
        let remainder = imageHeight % segments
        guard stripHeight > 0 else { return [] }
        var strips: [Strip] = []
        strips.reserveCapacity(segments)
        for i in 0..<segments {
            let h = (i == 0) ? (stripHeight + remainder) : stripHeight
            let destY = imageHeight - (stripHeight * (i + 1)) - remainder
            strips.append(Strip(destY: max(0, destY), height: h))
        }
        return strips
    }

    static func resolveStrips(from drmToken: String, imageHeight: Int) -> [Strip] {
        if drmToken.hasPrefix(jmTokenPrefix),
           let segments = Int(drmToken.dropFirst(jmTokenPrefix.count)),
           segments > 1 {
            return decodeJMStrips(segments: segments, imageHeight: imageHeight)
        }
        return decodeStrips(from: drmToken)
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

    /// Reassembles a Cứu Truyện or JM DRM page at 100% full height (no `8192 px` clamp!) for offline `.cbz` export or direct CGImage callers.
    static func unscramble(image cgImage: CGImage, drmDataBase64: String, maxPixelWidth: Int = Int.max) -> CGImage? {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 0, srcH > 0 else { return nil }
        let strips = resolveStrips(from: drmDataBase64, imageHeight: srcH)
        guard !strips.isEmpty else { return nil }

        var positioned: [PositionedStrip] = []
        positioned.reserveCapacity(strips.count)
        var sy = 0
        var maxDestBottom = 0
        for strip in strips {
            let clampedH = min(strip.height, srcH - sy)
            guard clampedH > 0 else { break }
            positioned.append(PositionedStrip(srcY: sy, destY: strip.destY, height: clampedH))
            maxDestBottom = max(maxDestBottom, strip.destY + clampedH)
            sy += strip.height
        }
        let totalSourceHeight = max(srcH, maxDestBottom)

        let effectiveCap = maxPixelWidth <= 0 ? srcW : max(maxPixelWidth, 720)
        let scale = min(Double(effectiveCap) / Double(srcW), 1.0)
        let outW = max(1, Int((Double(srcW) * scale).rounded()))
        let outH = max(1, Int((Double(totalSourceHeight) * scale).rounded()))
        let actualScaleX = Double(outW) / Double(srcW)
        let actualScaleY = Double(outH) / Double(totalSourceHeight)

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

        for item in positioned {
            let cropRect = CGRect(x: 0, y: item.srcY, width: srcW, height: item.height)
            if let slice = cgImage.cropping(to: cropRect) {
                let destTopY = Double(item.destY) * actualScaleY
                let destH = Double(item.height) * actualScaleY
                let cgY = Double(outH) - destTopY - destH
                ctx.draw(slice, in: CGRect(x: 0, y: cgY, width: Double(srcW) * actualScaleX, height: destH))
            }
        }
        return ctx.makeImage()
    }

    /// Reassembles a Cứu Truyện or JM DRM strip at 100% full vertical resolution directly into independent `<= 4096 px` tiles
    /// without ever allocating an intermediate full-strip `18,000+ px` `CGContext` or writing lossy `#unscrambled` JPEGs to disk!
    static func unscrambleToTiledPage(
        image cgImage: CGImage,
        drmDataBase64: String,
        minRetinaWidth: CGFloat,
        tileMaxPx: Int = DecodedMangaPage.tileMaxPx
    ) -> DecodedMangaPage? {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 0, srcH > 0 else { return nil }
        let strips = resolveStrips(from: drmDataBase64, imageHeight: srcH)
        guard !strips.isEmpty else { return nil }

        var positioned: [PositionedStrip] = []
        positioned.reserveCapacity(strips.count)
        var sy = 0
        var maxDestBottom = 0
        for strip in strips {
            let clampedH = min(strip.height, srcH - sy)
            guard clampedH > 0 else { break }
            positioned.append(PositionedStrip(srcY: sy, destY: strip.destY, height: clampedH))
            maxDestBottom = max(maxDestBottom, strip.destY + clampedH)
            sy += strip.height
        }
        guard !positioned.isEmpty else { return nil }
        let totalSourceHeight = max(srcH, maxDestBottom)

        let safeMinW = max(minRetinaWidth, 1290.0)
        let targetWidthPx = max(safeMinW, CGFloat(srcW) <= safeMinW * 1.25 ? CGFloat(srcW) : safeMinW)
        let scale: CGFloat = (CGFloat(srcW) <= targetWidthPx * 1.25) ? 1.0 : (targetWidthPx / CGFloat(srcW))
        let outW = max(1, Int((CGFloat(srcW) * scale).rounded()))
        let outH = max(1, Int((CGFloat(totalSourceHeight) * scale).rounded()))
        let actualScaleX = Double(outW) / Double(srcW)
        let actualScaleY = Double(outH) / Double(totalSourceHeight)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        let expectedTiles = (outH + tileMaxPx - 1) / tileMaxPx
        var tiles: [UIImage] = []
        var tileHeights: [Int] = []
        var totalBytes = 0
        tiles.reserveCapacity(expectedTiles)
        tileHeights.reserveCapacity(expectedTiles)

        var tileTopY = 0
        while tileTopY < outH {
            if Task.isCancelled { return nil }
            let tileOutH = min(tileMaxPx, outH - tileTopY)
            let tileBottomY = tileTopY + tileOutH

            let built: (UIImage, Int)? = autoreleasepool {
                guard let ctx = CGContext(
                    data: nil,
                    width: outW,
                    height: tileOutH,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return nil }
                ctx.interpolationQuality = .high

                let bandTopD = Double(tileTopY)
                let bandBotD = Double(tileBottomY)
                for item in positioned {
                    let destTopY = Double(item.destY) * actualScaleY
                    let destH = Double(item.height) * actualScaleY
                    let destBotY = destTopY + destH
                    guard destBotY > bandTopD && destTopY < bandBotD else { continue }

                    let cropRect = CGRect(x: 0, y: item.srcY, width: srcW, height: item.height)
                    if let slice = cgImage.cropping(to: cropRect) {
                        let localTopY = destTopY - bandTopD
                        let cgY = Double(tileOutH) - localTopY - destH
                        ctx.draw(slice, in: CGRect(x: 0, y: cgY, width: Double(srcW) * actualScaleX, height: destH))
                    }
                }
                guard let independentCG = ctx.makeImage() else { return nil }
                let bytes = max(1, independentCG.bytesPerRow * independentCG.height)
                return (UIImage(cgImage: independentCG), bytes)
            }

            guard let (tileImg, tileBytes) = built else { return nil }
            tiles.append(tileImg)
            tileHeights.append(tileOutH)
            totalBytes += tileBytes
            tileTopY = tileBottomY
        }

        guard !tiles.isEmpty else { return nil }
        return DecodedMangaPage(
            pixelWidth: outW,
            pixelHeight: outH,
            tiles: tiles,
            tilePixelHeights: tileHeights,
            estimatedBytes: totalBytes
        )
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
