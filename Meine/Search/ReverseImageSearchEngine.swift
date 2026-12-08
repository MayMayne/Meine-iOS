import Foundation
import ImageIO
import SwiftUI
import UIKit

// MARK: - Reverse Image Search Models (Hentai-Park 4-Category Taxonomy)

enum ReverseSearchCategory: String, CaseIterable, Identifiable, Sendable {
    case general = "Tổng quát"
    case gallery = "Ảnh / Manga"
    case anime = "Anime / Phim"
    case jav = "JAV / Diễn viên"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "globe"
        case .gallery: return "photo.stack"
        case .anime: return "film"
        case .jav: return "person.crop.rectangle"
        }
    }

    var engines: [ReverseSearchEngineID] {
        ReverseSearchEngineID.allCases.filter { $0.category == self }
    }
}

enum ReverseSearchEngineID: String, CaseIterable, Identifiable, Sendable, Hashable {
    // General
    case googleLens
    case yandex
    case baidu
    // Gallery / Doujin / Illustration
    case saucenao
    case iqdb
    case ehentai
    // Anime / Scene
    case traceMoe
    case animeTrace
    // JAV / Actress
    case avScan

    var id: String { rawValue }

    var category: ReverseSearchCategory {
        switch self {
        case .googleLens, .yandex, .baidu: return .general
        case .saucenao, .iqdb, .ehentai: return .gallery
        case .traceMoe, .animeTrace: return .anime
        case .avScan: return .jav
        }
    }

    var displayName: String {
        switch self {
        case .googleLens: return "Google Lens"
        case .yandex: return "Yandex"
        case .baidu: return "Baidu"
        case .saucenao: return "SauceNAO"
        case .iqdb: return "IQDB"
        case .ehentai: return "E-Hentai"
        case .traceMoe: return "trace.moe"
        case .animeTrace: return "AnimeTrace"
        case .avScan: return "AVScan"
        }
    }

    var subtitle: String {
        switch self {
        case .googleLens: return "Tìm đa năng qua trình duyệt"
        case .yandex: return "Ảnh, nhân vật, khung hình"
        case .baidu: return "Minh họa & web Trung Quốc"
        case .saucenao: return "Pixiv, Danbooru, Manga, Doujin"
        case .iqdb: return "Booru & tranh minh họa anime"
        case .ehentai: return "Kho Doujinshi & Gallery"
        case .traceMoe: return "Chính xác đến giây tập Anime"
        case .animeTrace: return "Nhận diện nhân vật Anime/Galgame"
        case .avScan: return "Tìm diễn viên & mã phim"
        }
    }

    var symbol: String {
        switch self {
        case .googleLens: return "viewfinder"
        case .yandex: return "sparkle.magnifyingglass"
        case .baidu: return "pawprint.fill"
        case .saucenao: return "flame.fill"
        case .iqdb: return "square.grid.2x2.fill"
        case .ehentai: return "books.vertical.fill"
        case .traceMoe: return "play.rectangle.fill"
        case .animeTrace: return "person.text.rectangle"
        case .avScan: return "face.smiling"
        }
    }

    var accentHex: String {
        switch self {
        case .googleLens: return "#4285F4"
        case .yandex: return "#FC3F1D"
        case .baidu: return "#2932E1"
        case .saucenao: return "#FF7A00"
        case .iqdb: return "#22C55E"
        case .ehentai: return "#A855F7"
        case .traceMoe: return "#06B6D4"
        case .animeTrace: return "#EC4899"
        case .avScan: return "#F43F5E"
        }
    }

    var defaultEnabled: Bool {
        switch self {
        case .saucenao, .iqdb, .traceMoe, .animeTrace, .yandex: return true
        case .ehentai, .baidu, .googleLens, .avScan: return false
        }
    }
}

struct ReverseSearchHit: Identifiable, Hashable, Sendable {
    let id: String
    let engine: ReverseSearchEngineID
    let title: String
    let subtitle: String?
    let similarity: Double? // 0...100
    let thumbnailURL: String?
    let pageURL: String?
    let extraMetadata: [String: String]

    /// Clean search query suitable for 1-tap cross-source search inside Meine.
    var searchableQuery: String {
        if let clean = extraMetadata["searchQuery"], !clean.isEmpty {
            return clean
        }
        var q = title
        // Strip bracketed artist/scanlation prefixes like [Group] or (Event) for broader Meine hits
        q = q.replacingOccurrences(of: #"^(\s*[\[\(【（][^\]\)】）]{1,42}[\]\)】）]\s*)+"#, with: "", options: .regularExpression)
        q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? title.trimmingCharacters(in: .whitespacesAndNewlines) : q
    }
}

enum ReverseEngineState: Sendable {
    case idle
    case loading
    case results([ReverseSearchHit])
    case interactiveRequired(url: URL, reason: String)
    case empty(String)
    case failed(String)
}

// MARK: - SauceNAO Keychain Storage

enum ReverseSearchCredentialsStore {
    private static let sauceNAOAccount = "reverse.search.saucenao.apikey"

    static func loadSauceNAOKey() -> String {
        guard let data = KeychainStore.get(account: sauceNAOAccount),
              let raw = String(data: data, encoding: .utf8) else { return "" }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func saveSauceNAOKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.remove(account: sauceNAOAccount)
        } else if let data = trimmed.data(using: .utf8) {
            KeychainStore.set(data, account: sauceNAOAccount)
        }
    }
}

// MARK: - EXIF-Normalized Off-MainActor Image Preprocessor

enum ReverseImagePreprocessor {
    static let maxUploadBytes = 1_887_436 // 1.8 MB ceiling (safe across IQDB, SauceNAO, trace.moe, E-Hentai)
    static let maxPixelDimension = 1600

    /// Decodes raw file/network image data into an EXIF-upright `UIImage` strictly off-MainActor.
    nonisolated static func normalizeImageData(_ data: Data, maxPixelSize: Int = maxPixelDimension) -> UIImage? {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let src = CGImageSourceCreateWithData(data as CFData, sourceOpts as CFDictionary) {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: max(320, maxPixelSize)
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
            }
        }
        guard let fallback = UIImage(data: data) else { return nil }
        return normalizeOrientation(fallback, maxPixelSize: maxPixelSize)
    }

    /// Normalizes a `UIImage` (e.g. from Photos/Pasteboard/Frame capture) to upright `.up` orientation and bounded dimension.
    nonisolated static func normalizeOrientation(_ image: UIImage, maxPixelSize: Int = maxPixelDimension) -> UIImage {
        let pixelW = image.size.width * image.scale
        let pixelH = image.size.height * image.scale
        let longest = max(pixelW, pixelH)
        let scaleFactor: CGFloat = longest > CGFloat(maxPixelSize) ? (CGFloat(maxPixelSize) / max(longest, 1)) : 1.0
        let targetSize = CGSize(
            width: max(1, (pixelW * scaleFactor).rounded()),
            height: max(1, (pixelH * scaleFactor).rounded())
        )
        if image.imageOrientation == .up && scaleFactor >= 0.999 && image.scale == 1.0 {
            return image
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    /// Crops an already-upright normalized `UIImage` using normalized 0...1 coordinates and produces <= 1.8 MB JPEG data.
    nonisolated static func cropAndEncodeJPEG(
        normalizedImage: UIImage,
        normalizedCropRect: CGRect? = nil,
        maxBytes: Int = maxUploadBytes
    ) -> (image: UIImage, jpegData: Data)? {
        let upright = normalizeOrientation(normalizedImage)
        var working = upright

        if let crop = normalizedCropRect {
            let clampedX = min(max(crop.origin.x, 0), 0.98)
            let clampedY = min(max(crop.origin.y, 0), 0.98)
            let clampedW = min(max(crop.size.width, 0.02), 1.0 - clampedX)
            let clampedH = min(max(crop.size.height, 0.02), 1.0 - clampedY)
            if (clampedX > 0.005 || clampedY > 0.005 || clampedW < 0.995 || clampedH < 0.995),
               let cg = upright.cgImage {
                let pixelRect = CGRect(
                    x: (clampedX * CGFloat(cg.width)).rounded(),
                    y: (clampedY * CGFloat(cg.height)).rounded(),
                    width: max(8, (clampedW * CGFloat(cg.width)).rounded()),
                    height: max(8, (clampedH * CGFloat(cg.height)).rounded())
                ).intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
                if let croppedCG = cg.cropping(to: pixelRect) {
                    working = UIImage(cgImage: croppedCG, scale: 1.0, orientation: .up)
                }
            }
        }

        // Iteratively compress JPEG quality (and downscale if still huge) until <= 1.8 MB
        let qualities: [CGFloat] = [0.86, 0.72, 0.58, 0.45]
        for q in qualities {
            if let data = working.jpegData(compressionQuality: q), data.count <= maxBytes {
                return (working, data)
            }
        }
        let smaller = normalizeOrientation(working, maxPixelSize: 1024)
        for q in [CGFloat(0.72), 0.55, 0.40] {
            if let data = smaller.jpegData(compressionQuality: q), data.count <= maxBytes {
                return (smaller, data)
            }
        }
        guard let fallback = smaller.jpegData(compressionQuality: 0.35) else { return nil }
        return (smaller, fallback)
    }
}

// MARK: - Reverse Image Search Engine (9 Engines, Zero CAPTCHA Bypass, Pure Testable Parsers)

enum ReverseImageSearchEngine {
    static let engineTimeout: TimeInterval = 15.0

    struct MultipartPart: Sendable {
        let name: String
        let filename: String?
        let contentType: String?
        let data: Data
    }

    static func buildMultipartBody(parts: [MultipartPart], boundary: String) -> Data {
        var body = Data()
        for part in parts {
            body.append(Data("--\(boundary)\r\n".utf8))
            if let filename = part.filename {
                body.append(Data("Content-Disposition: form-data; name=\"\(part.name)\"; filename=\"\(filename)\"\r\n".utf8))
                if let ct = part.contentType {
                    body.append(Data("Content-Type: \(ct)\r\n".utf8))
                }
            } else {
                body.append(Data("Content-Disposition: form-data; name=\"\(part.name)\"\r\n".utf8))
            }
            body.append(Data("\r\n".utf8))
            body.append(part.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }

    static func search(
        engine: ReverseSearchEngineID,
        jpegData: Data,
        sourceImageURL: URL? = nil,
        sauceNAOKey: String? = nil
    ) async -> ReverseEngineState {
        switch engine {
        case .googleLens:
            return searchGoogleLens(sourceImageURL: sourceImageURL)
        case .yandex:
            return await searchYandex(jpegData: jpegData, sourceImageURL: sourceImageURL)
        case .baidu:
            return await searchBaidu(jpegData: jpegData)
        case .saucenao:
            return await searchSauceNAO(jpegData: jpegData, apiKey: sauceNAOKey)
        case .iqdb:
            return await searchIQDB(jpegData: jpegData)
        case .ehentai:
            return await searchEHentai(jpegData: jpegData)
        case .traceMoe:
            return await searchTraceMoe(jpegData: jpegData)
        case .animeTrace:
            return await searchAnimeTrace(jpegData: jpegData)
        case .avScan:
            return await searchAVScan(jpegData: jpegData)
        }
    }

    // MARK: - 1. Google Lens (Honest Interactive Handoff — Zero CAPTCHA Bypass)

    private static func searchGoogleLens(sourceImageURL: URL?) -> ReverseEngineState {
        if let imgURL = sourceImageURL,
           let encoded = imgURL.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let lensURL = URL(string: "https://lens.google.com/uploadbyurl?url=\(encoded)") {
            return .interactiveRequired(
                url: lensURL,
                reason: "Google Lens yêu cầu mở trực tiếp trong trình duyệt tương tác để xem kết quả đầy đủ."
            )
        }
        return .interactiveRequired(
            url: URL(string: "https://lens.google.com/")!,
            reason: "Google Lens yêu cầu tải ảnh trực tiếp trên trình duyệt Google (không vượt xác minh tự động)."
        )
    }

    // MARK: - 2. Yandex Images

    private static func searchYandex(jpegData: Data, sourceImageURL: URL?) async -> ReverseEngineState {
        if let imgURL = sourceImageURL,
           let encoded = imgURL.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let directURL = URL(string: "https://yandex.com/images/search?rpt=imageview&url=\(encoded)") {
            var req = URLRequest(url: directURL, timeoutInterval: engineTimeout)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                let html = String(data: data, encoding: .utf8) ?? ""
                let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if status == 403 || status == 429 || isYandexCaptchaHTML(html) {
                    return .interactiveRequired(
                        url: directURL,
                        reason: "Yandex yêu cầu xác minh SmartCaptcha — nhấn để hoàn tất trực tiếp."
                    )
                }
                let hits = parseYandexHTML(html)
                if !hits.isEmpty { return .results(hits) }
                return .interactiveRequired(url: directURL, reason: "Mở trang kết quả Yandex Images trực tiếp.")
            } catch {
                return .interactiveRequired(url: directURL, reason: "Không thể tải trực tiếp (\(error.localizedDescription)). Mở Yandex trong WebView.")
            }
        }

        let boundary = "MeineYandex\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        guard let uploadURL = URL(string: "https://yandex.com/images-apir/upload?rpt=imageview&format=json&request=%7B%22blocks%22%3A%5B%7B%22block%22%3A%22cbir-uploader__get-cbir-id%22%7D%5D%7D") else {
            return .failed("URL Yandex không hợp lệ.")
        }
        var req = URLRequest(url: uploadURL, timeoutInterval: engineTimeout)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://yandex.com/images/", forHTTPHeaderField: "Referer")
        req.httpBody = buildMultipartBody(
            parts: [MultipartPart(name: "upfile", filename: "query.jpg", contentType: "image/jpeg", data: jpegData)],
            boundary: boundary
        )

        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let rawText = String(data: data, encoding: .utf8) ?? ""
            if status == 403 || status == 429 || isYandexCaptchaHTML(rawText) {
                return .interactiveRequired(
                    url: URL(string: "https://yandex.com/images/")!,
                    reason: "Yandex yêu cầu xác minh SmartCaptcha trực tiếp trên trình duyệt."
                )
            }
            if let cbirURL = parseYandexUploadRedirectURL(from: data) {
                var resReq = URLRequest(url: cbirURL, timeoutInterval: engineTimeout)
                resReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                let (pageData, pageResp) = try await MeineNetwork.apiSession.data(for: resReq)
                let pageStatus = (pageResp as? HTTPURLResponse)?.statusCode ?? 0
                let html = String(data: pageData, encoding: .utf8) ?? ""
                if pageStatus == 403 || pageStatus == 429 || isYandexCaptchaHTML(html) {
                    return .interactiveRequired(url: cbirURL, reason: "Yandex yêu cầu xác minh trực tiếp để xem kết quả.")
                }
                let hits = parseYandexHTML(html)
                if !hits.isEmpty { return .results(hits) }
                return .interactiveRequired(url: cbirURL, reason: "Ảnh đã tải lên Yandex — mở trang kết quả để xem toàn bộ.")
            }
            let fallbackHits = parseYandexHTML(rawText)
            if !fallbackHits.isEmpty { return .results(fallbackHits) }
            return .interactiveRequired(
                url: URL(string: "https://yandex.com/images/")!,
                reason: "Yandex yêu cầu tải ảnh trực tiếp trên trang web."
            )
        } catch {
            return .failed("Yandex lỗi kết nối: \(error.localizedDescription)")
        }
    }

    static func isYandexCaptchaHTML(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("smartcaptcha") || lower.contains("showcaptcha") || lower.contains("captcha-wrapper") || lower.contains("are you a robot")
    }

    static func parseYandexUploadRedirectURL(from data: Data) -> URL? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let blocks = obj["blocks"] as? [[String: Any]] {
            for block in blocks {
                if let params = block["params"] as? [String: Any],
                   let urlStr = params["url"] as? String {
                    if urlStr.hasPrefix("http") { return URL(string: urlStr) }
                    return URL(string: "https://yandex.com/images/search?\(urlStr)")
                }
                if let params = block["params"] as? [String: Any],
                   let cbirId = params["cbirId"] as? String, !cbirId.isEmpty {
                    let enc = cbirId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cbirId
                    return URL(string: "https://yandex.com/images/search?rpt=imageview&cbir_id=\(enc)")
                }
            }
        }
        if let urlStr = obj["url"] as? String, let u = URL(string: urlStr) {
            return u
        }
        return nil
    }

    static func parseYandexHTML(_ html: String) -> [ReverseSearchHit] {
        var hits: [ReverseSearchHit] = []
        var seen = Set<String>()

        // Match Yandex CBIR embedded JSON sites (`"title":"...","url":"https://..."`)
        let pattern = #""title"\s*:\s*"([^"]{2,160})"[^\}]{0,400}?"url"\s*:\s*"(https?:\\?/\\?/[^"]+)""#
        if let rx = try? NSRegularExpression(pattern: pattern, options: []) {
            let ns = html as NSString
            let matches = rx.matches(in: html, range: NSRange(location: 0, length: ns.length))
            for m in matches.prefix(20) {
                guard m.numberOfRanges >= 3 else { continue }
                let rawTitle = decodeJSONEscapes(ns.substring(with: m.range(at: 1)))
                let rawURL = decodeJSONEscapes(ns.substring(with: m.range(at: 2)))
                guard !rawTitle.isEmpty, !rawURL.isEmpty, !rawURL.contains("yandex.com/images"),
                      seen.insert(rawURL).inserted else { continue }
                let host = URL(string: rawURL)?.host
                hits.append(ReverseSearchHit(
                    id: "yandex-\(StableHash.sha256Hex(of: rawURL).prefix(12))",
                    engine: .yandex,
                    title: rawTitle,
                    subtitle: host,
                    similarity: nil,
                    thumbnailURL: nil,
                    pageURL: rawURL,
                    extraMetadata: ["source": host ?? "Yandex"]
                ))
            }
        }
        return hits
    }

    // MARK: - 3. Baidu Graph Reverse Search

    private static func searchBaidu(jpegData: Data) async -> ReverseEngineState {
        let boundary = "MeineBaidu\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        guard let uploadURL = URL(string: "https://graph.baidu.com/upload?from=pc") else {
            return .failed("URL Baidu không hợp lệ.")
        }
        var req = URLRequest(url: uploadURL, timeoutInterval: engineTimeout)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://graph.baidu.com/", forHTTPHeaderField: "Referer")
        req.httpBody = buildMultipartBody(
            parts: [
                MultipartPart(name: "image", filename: "query.jpg", contentType: "image/jpeg", data: jpegData),
                MultipartPart(name: "tn", filename: nil, contentType: nil, data: Data("pc".utf8)),
                MultipartPart(name: "from", filename: nil, contentType: nil, data: Data("pc".utf8))
            ],
            boundary: boundary
        )

        do {
            let (data, _) = try await MeineNetwork.apiSession.data(for: req)
            guard let pageURL = parseBaiduUploadURL(from: data) else {
                return .empty("Baidu không trả về trang kết quả cho ảnh này.")
            }
            var pageReq = URLRequest(url: pageURL, timeoutInterval: engineTimeout)
            pageReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            let (pageData, _) = try await MeineNetwork.apiSession.data(for: pageReq)
            let html = String(data: pageData, encoding: .utf8) ?? ""
            let hits = parseBaiduResultsHTML(html, fallbackPageURL: pageURL.absoluteString)
            if !hits.isEmpty { return .results(hits) }
            return .interactiveRequired(url: pageURL, reason: "Baidu đã nhận ảnh — nhấn để xem toàn bộ kết quả trên trang Baidu.")
        } catch {
            return .failed("Baidu lỗi kết nối: \(error.localizedDescription)")
        }
    }

    static func parseBaiduUploadURL(from data: Data) -> URL? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let inner = obj["data"] as? [String: Any] else { return nil }
        if let urlStr = inner["url"] as? String, let u = URL(string: urlStr) {
            return u
        }
        if let sign = inner["sign"] as? String, !sign.isEmpty {
            return URL(string: "https://graph.baidu.com/s?card_key=&entrance=GENERAL&extUiData%5BisLogoShow%5D=1&f=all&isLogoShow=1&session_id=&sign=\(sign)&tpl_from=pc")
        }
        return nil
    }

    static func parseBaiduResultsHTML(_ html: String, fallbackPageURL: String) -> [ReverseSearchHit] {
        var hits: [ReverseSearchHit] = []
        var seen = Set<String>()
        let pattern = #""fromPageTitle"\s*:\s*"([^"]{2,160})"[^\}]{0,400}?"fromURL"\s*:\s*"(https?:\\?/\\?/[^"]+)""#
        if let rx = try? NSRegularExpression(pattern: pattern) {
            let ns = html as NSString
            for m in rx.matches(in: html, range: NSRange(location: 0, length: ns.length)).prefix(18) {
                guard m.numberOfRanges >= 3 else { continue }
                let title = stripHTMLTags(decodeJSONEscapes(ns.substring(with: m.range(at: 1))))
                let urlStr = decodeJSONEscapes(ns.substring(with: m.range(at: 2)))
                guard !title.isEmpty, !urlStr.isEmpty, seen.insert(urlStr).inserted else { continue }
                hits.append(ReverseSearchHit(
                    id: "baidu-\(StableHash.sha256Hex(of: urlStr).prefix(12))",
                    engine: .baidu,
                    title: title,
                    subtitle: URL(string: urlStr)?.host,
                    similarity: nil,
                    thumbnailURL: nil,
                    pageURL: urlStr,
                    extraMetadata: ["source": "Baidu"]
                ))
            }
        }
        // Fallback: check `"title":"...","url":"..."` if `fromPageTitle` wasn't present
        if hits.isEmpty {
            let altPattern = #""title"\s*:\s*"([^"]{2,120})"[^\}]{0,250}?"url"\s*:\s*"(https?:\\?/\\?/[^"]+)""#
            if let rx = try? NSRegularExpression(pattern: altPattern) {
                let ns = html as NSString
                for m in rx.matches(in: html, range: NSRange(location: 0, length: ns.length)).prefix(12) {
                    guard m.numberOfRanges >= 3 else { continue }
                    let title = stripHTMLTags(decodeJSONEscapes(ns.substring(with: m.range(at: 1))))
                    let urlStr = decodeJSONEscapes(ns.substring(with: m.range(at: 2)))
                    guard !title.isEmpty, !urlStr.isEmpty, !urlStr.contains("baidu.com/static"),
                          seen.insert(urlStr).inserted else { continue }
                    hits.append(ReverseSearchHit(
                        id: "baidu-\(StableHash.sha256Hex(of: urlStr).prefix(12))",
                        engine: .baidu,
                        title: title,
                        subtitle: URL(string: urlStr)?.host,
                        similarity: nil,
                        thumbnailURL: nil,
                        pageURL: urlStr,
                        extraMetadata: ["source": "Baidu", "page": fallbackPageURL]
                    ))
                }
            }
        }
        return hits
    }

    // MARK: - 4. SauceNAO

    private static func searchSauceNAO(jpegData: Data, apiKey: String?) async -> ReverseEngineState {
        let key = (apiKey ?? ReverseSearchCredentialsStore.loadSauceNAOKey()).trimmingCharacters(in: .whitespacesAndNewlines)
        var components = URLComponents(string: "https://saucenao.com/search.php")!
        var queryItems = [
            URLQueryItem(name: "output_type", value: "2"),
            URLQueryItem(name: "numres", value: "12"),
            URLQueryItem(name: "db", value: "999")
        ]
        if !key.isEmpty {
            queryItems.append(URLQueryItem(name: "api_key", value: key))
        }
        components.queryItems = queryItems
        guard let url = components.url else { return .failed("URL SauceNAO không hợp lệ.") }

        let boundary = "MeineSauce\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var req = URLRequest(url: url, timeoutInterval: engineTimeout)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = buildMultipartBody(
            parts: [MultipartPart(name: "file", filename: "query.jpg", contentType: "image/jpeg", data: jpegData)],
            boundary: boundary
        )

        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 429 {
                return .failed("SauceNAO đã chạm giới hạn lượt miễn phí (429). Thêm API Key trong phần Cài đặt bên trên để mở rộng.")
            }
            if status == 403 {
                return .failed("SauceNAO API Key không hợp lệ hoặc bị từ chối (403).")
            }
            let hits = parseSauceNAOJSON(data)
            return hits.isEmpty ? .empty("Không tìm thấy kết quả trùng khớp trên SauceNAO.") : .results(hits)
        } catch {
            return .failed("SauceNAO lỗi kết nối: \(error.localizedDescription)")
        }
    }

    static func parseSauceNAOJSON(_ data: Data) -> [ReverseSearchHit] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }
        var hits: [ReverseSearchHit] = []
        for (idx, item) in results.enumerated() {
            let header = item["header"] as? [String: Any] ?? [:]
            let d = item["data"] as? [String: Any] ?? [:]
            let simStr = header["similarity"] as? String ?? "\(header["similarity"] ?? "")"
            let sim = Double(simStr)
            let thumb = header["thumbnail"] as? String
            let indexName = header["index_name"] as? String ?? "SauceNAO"
            let extURLs = d["ext_urls"] as? [String] ?? []

            let titleCandidate = [
                d["title"] as? String,
                d["eng_name"] as? String,
                d["jp_name"] as? String,
                d["source"] as? String,
                d["material"] as? String,
                d["characters"] as? String
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first(where: { !$0.isEmpty }) ?? indexName

            let creator = [
                d["member_name"] as? String,
                d["author_name"] as? String,
                d["creator"] as? String,
                (d["creator"] as? [String])?.joined(separator: ", ")
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first(where: { !$0.isEmpty })

            var meta: [String: String] = ["Index": indexName]
            if let creator { meta["Tác giả"] = creator }
            if let material = d["material"] as? String, !material.isEmpty { meta["Tác phẩm"] = material }
            if let chars = d["characters"] as? String, !chars.isEmpty { meta["Nhân vật"] = chars }
            if let part = d["part"] as? String, !part.isEmpty { meta["Tập / Phần"] = part }
            if let pixiv = d["pixiv_id"] { meta["Pixiv ID"] = "\(pixiv)" }
            if let danbooru = d["danbooru_id"] { meta["Danbooru ID"] = "\(danbooru)" }
            if let gelbooru = d["gelbooru_id"] { meta["Gelbooru ID"] = "\(gelbooru)" }
            if let src = d["source"] as? String, !src.isEmpty { meta["searchQuery"] = src }

            let subtitleParts = [creator, d["part"] as? String, indexName].compactMap { $0 }.filter { !$0.isEmpty }
            hits.append(ReverseSearchHit(
                id: "saucenao-\(idx)-\(StableHash.sha256Hex(of: (extURLs.first ?? titleCandidate) + "\(idx)").prefix(10))",
                engine: .saucenao,
                title: titleCandidate,
                subtitle: subtitleParts.isEmpty ? nil : subtitleParts.joined(separator: " · "),
                similarity: sim,
                thumbnailURL: thumb,
                pageURL: extURLs.first,
                extraMetadata: meta
            ))
        }
        return hits.sorted { ($0.similarity ?? 0) > ($1.similarity ?? 0) }
    }

    // MARK: - 5. IQDB

    private static func searchIQDB(jpegData: Data) async -> ReverseEngineState {
        guard let url = URL(string: "https://iqdb.org/") else { return .failed("URL IQDB không hợp lệ.") }
        let boundary = "MeineIQDB\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var parts: [MultipartPart] = [
            MultipartPart(name: "file", filename: "query.jpg", contentType: "image/jpeg", data: jpegData)
        ]
        for svc in ["1", "2", "3", "4", "5", "6", "10", "11", "13"] {
            parts.append(MultipartPart(name: "service[]", filename: nil, contentType: nil, data: Data(svc.utf8)))
        }
        var req = URLRequest(url: url, timeoutInterval: engineTimeout)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = buildMultipartBody(parts: parts, boundary: boundary)

        do {
            let (data, _) = try await MeineNetwork.apiSession.data(for: req)
            let html = String(data: data, encoding: .utf8) ?? ""
            let hits = parseIQDBHTML(html)
            return hits.isEmpty ? .empty("IQDB không tìm thấy ảnh tương đồng.") : .results(hits)
        } catch {
            return .failed("IQDB lỗi kết nối: \(error.localizedDescription)")
        }
    }

    static func parseIQDBHTML(_ html: String) -> [ReverseSearchHit] {
        var hits: [ReverseSearchHit] = []
        let tablePattern = #"<table[^>]*>([\s\S]*?)</table>"#
        guard let tableRx = try? NSRegularExpression(pattern: tablePattern, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        let tables = tableRx.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for (idx, tbl) in tables.enumerated() {
            let block = ns.substring(with: tbl.range(at: 1))
            if block.contains("Your image") || !block.contains("similarity") { continue }
            guard let link = firstCapture(in: block, pattern: #"href=["']((?:https?:)?//[^"']+)["']"#) else { continue }
            let normalizedLink = link.hasPrefix("//") ? "https:\(link)" : link
            let rawThumb = firstCapture(in: block, pattern: #"<img[^>]+src=["']([^"']+)["']"#)
            let thumb: String? = rawThumb.map { t in
                if t.hasPrefix("http") { return t }
                if t.hasPrefix("//") { return "https:\(t)" }
                return "https://iqdb.org\(t.hasPrefix("/") ? "" : "/")\(t)"
            }
            let simVal = firstCapture(in: block, pattern: #"(\d{1,3}(?:\.\d+)?)%\s*similarity"#).flatMap(Double.init)
            let dims = firstCapture(in: block, pattern: #"(\d{2,5}\s*[×x]\s*\d{2,5})"#)
            let alt = firstCapture(in: block, pattern: #"alt=["']([^"']+)["']"#)
            let host = URL(string: normalizedLink)?.host?.replacingOccurrences(of: "www.", with: "") ?? "IQDB"
            let matchLabel = block.contains("Best match") ? "Khớp tốt nhất" : (block.contains("Additional match") ? "Kết quả bổ sung" : "Tương đồng")

            var meta: [String: String] = ["Nguồn": host, "Loại": matchLabel]
            if let dims { meta["Kích thước"] = dims }
            if let alt, !alt.isEmpty { meta["Tags"] = alt }

            let title: String
            if let alt, !alt.isEmpty, alt.count < 90 {
                title = alt
            } else {
                title = "\(host) · \(matchLabel)"
            }

            hits.append(ReverseSearchHit(
                id: "iqdb-\(idx)-\(StableHash.sha256Hex(of: normalizedLink).prefix(10))",
                engine: .iqdb,
                title: title,
                subtitle: [host, dims].compactMap { $0 }.joined(separator: " · "),
                similarity: simVal,
                thumbnailURL: thumb,
                pageURL: normalizedLink,
                extraMetadata: meta
            ))
        }
        return hits.sorted { ($0.similarity ?? 0) > ($1.similarity ?? 0) }
    }

    // MARK: - 6. E-Hentai Reverse Image Lookup (with Cookie: nw=1)

    private static func searchEHentai(jpegData: Data) async -> ReverseEngineState {
        guard let url = URL(string: "https://upld.e-hentai.org/image_lookup.php") else {
            return .failed("URL E-Hentai không hợp lệ.")
        }
        let boundary = "MeineEH\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let parts: [MultipartPart] = [
            MultipartPart(name: "sfile", filename: "query.jpg", contentType: "image/jpeg", data: jpegData),
            MultipartPart(name: "f_sfile", filename: nil, contentType: nil, data: Data("File Search".utf8)),
            MultipartPart(name: "fs_similar", filename: nil, contentType: nil, data: Data("on".utf8)),
            MultipartPart(name: "fs_covers", filename: nil, contentType: nil, data: Data("on".utf8))
        ]
        var req = URLRequest(url: url, timeoutInterval: engineTimeout)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("nw=1", forHTTPHeaderField: "Cookie")
        req.setValue("https://e-hentai.org/", forHTTPHeaderField: "Referer")
        req.httpBody = buildMultipartBody(parts: parts, boundary: boundary)

        do {
            let (data, _) = try await MeineNetwork.apiSession.data(for: req)
            let html = String(data: data, encoding: .utf8) ?? ""
            let hits = parseEHentaiHTML(html)
            return hits.isEmpty ? .empty("Không tìm thấy gallery khớp trên E-Hentai.") : .results(hits)
        } catch {
            return .failed("E-Hentai lỗi kết nối: \(error.localizedDescription)")
        }
    }

    static func parseEHentaiHTML(_ html: String) -> [ReverseSearchHit] {
        var hits: [ReverseSearchHit] = []
        var seen = Set<String>()
        // Match gallery anchors `<a href="https://e-hentai.org/g/12345/abcdef/"><div class="glink">Title</div></a>`
        let pattern = #"href=["'](https://e-hentai\.org/g/\d+/[a-f0-9]+/?)["'][^>]*>[\s\S]{0,240}?<div[^>]*class=["'][^"']*glink[^"']*["'][^>]*>([\s\S]*?)</div>"#
        if let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            let ns = html as NSString
            let matches = rx.matches(in: html, range: NSRange(location: 0, length: ns.length))
            for (idx, m) in matches.prefix(24).enumerated() {
                guard m.numberOfRanges >= 3 else { continue }
                let link = ns.substring(with: m.range(at: 1))
                let title = decodeHTMLEntities(stripHTMLTags(ns.substring(with: m.range(at: 2)))).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, seen.insert(link).inserted else { continue }
                // Look slightly before the anchor for a thumbnail `img`
                let lookbackStart = max(0, m.range.location - 900)
                let snippet = ns.substring(with: NSRange(location: lookbackStart, length: m.range.location - lookbackStart))
                let thumb = lastCapture(in: snippet, pattern: #"(?:data-src|src)=["'](https://[^"']+\.(?:jpg|jpeg|png|webp))["']"#)
                hits.append(ReverseSearchHit(
                    id: "eh-\(idx)-\(StableHash.sha256Hex(of: link).prefix(10))",
                    engine: .ehentai,
                    title: title,
                    subtitle: "E-Hentai Gallery",
                    similarity: nil,
                    thumbnailURL: thumb,
                    pageURL: link,
                    extraMetadata: ["Gallery": link]
                ))
            }
        }
        return hits
    }

    // MARK: - 7. trace.moe (Anime Scene Lookup)

    private static func searchTraceMoe(jpegData: Data) async -> ReverseEngineState {
        guard let url = URL(string: "https://api.trace.moe/search?anilistInfo") else {
            return .failed("URL trace.moe không hợp lệ.")
        }
        let boundary = "MeineTraceMoe\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var req = URLRequest(url: url, timeoutInterval: engineTimeout)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = buildMultipartBody(
            parts: [MultipartPart(name: "image", filename: "scene.jpg", contentType: "image/jpeg", data: jpegData)],
            boundary: boundary
        )

        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 429 {
                return .failed("trace.moe tạm giới hạn tốc độ (429). Thử lại sau vài giây.")
            }
            let hits = parseTraceMoeJSON(data)
            return hits.isEmpty ? .empty("trace.moe không tìm thấy cảnh Anime trùng khớp.") : .results(hits)
        } catch {
            return .failed("trace.moe lỗi kết nối: \(error.localizedDescription)")
        }
    }

    static func parseTraceMoeJSON(_ data: Data) -> [ReverseSearchHit] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["result"] as? [[String: Any]] else { return [] }
        var hits: [ReverseSearchHit] = []
        for (idx, entry) in list.prefix(12).enumerated() {
            let simRaw = (entry["similarity"] as? Double) ?? 0
            let simPercent = simRaw <= 1.0 ? simRaw * 100.0 : simRaw
            let fromSec = (entry["from"] as? Double) ?? 0
            let toSec = (entry["to"] as? Double) ?? fromSec
            let epText: String? = {
                if let epInt = entry["episode"] as? Int { return "Tập \(epInt)" }
                if let epStr = entry["episode"] as? String, !epStr.isEmpty { return "Tập \(epStr)" }
                return nil
            }()
            let thumb = entry["image"] as? String
            let filename = entry["filename"] as? String ?? "Anime Scene"

            var title = filename
            var anilistID: Int?
            var nativeTitle: String?
            if let anilist = entry["anilist"] as? [String: Any] {
                anilistID = anilist["id"] as? Int
                if let titles = anilist["title"] as? [String: Any] {
                    let romaji = titles["romaji"] as? String
                    let english = titles["english"] as? String
                    nativeTitle = titles["native"] as? String
                    title = [english, romaji, nativeTitle].compactMap { $0 }.first(where: { !$0.isEmpty }) ?? filename
                }
            }
            let timeSpan = "\(TimeCodes.format(fromSec)) – \(TimeCodes.format(toSec))"
            let sub = [epText, timeSpan].compactMap { $0 }.joined(separator: " · ")
            let pageURL = anilistID.map { "https://anilist.co/anime/\($0)" }
            var meta: [String: String] = ["Thời điểm": timeSpan, "Tệp gốc": filename, "searchQuery": title]
            if let epText { meta["Tập"] = epText }
            if let nativeTitle, !nativeTitle.isEmpty { meta["Tên gốc"] = nativeTitle }
            if let vid = entry["video"] as? String { meta["Clip xem trước"] = vid }

            hits.append(ReverseSearchHit(
                id: "tracemoe-\(idx)-\(anilistID ?? idx)-\(Int(fromSec))",
                engine: .traceMoe,
                title: title,
                subtitle: sub,
                similarity: simPercent,
                thumbnailURL: thumb,
                pageURL: pageURL,
                extraMetadata: meta
            ))
        }
        return hits.sorted { ($0.similarity ?? 0) > ($1.similarity ?? 0) }
    }

    // MARK: - 8. AnimeTrace (Character & Galgame Identifier)

    private static func searchAnimeTrace(jpegData: Data) async -> ReverseEngineState {
        guard let url = URL(string: "https://api.animetrace.com/v1/search") else {
            return .failed("URL AnimeTrace không hợp lệ.")
        }
        let boundary = "MeineAnimeTrace\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var req = URLRequest(url: url, timeoutInterval: engineTimeout)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = buildMultipartBody(
            parts: [
                MultipartPart(name: "file", filename: "char.jpg", contentType: "image/jpeg", data: jpegData),
                MultipartPart(name: "model", filename: nil, contentType: nil, data: Data("anime_model_lovelive".utf8)),
                MultipartPart(name: "is_multi", filename: nil, contentType: nil, data: Data("1".utf8))
            ],
            boundary: boundary
        )

        do {
            let (data, _) = try await MeineNetwork.apiSession.data(for: req)
            let hits = parseAnimeTraceJSON(data)
            return hits.isEmpty ? .empty("AnimeTrace không nhận diện được nhân vật trong ảnh.") : .results(hits)
        } catch {
            return .failed("AnimeTrace lỗi kết nối: \(error.localizedDescription)")
        }
    }

    static func parseAnimeTraceJSON(_ data: Data) -> [ReverseSearchHit] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["data"] as? [[String: Any]] else { return [] }
        var hits: [ReverseSearchHit] = []
        var seen = Set<String>()
        for (entryIdx, entry) in entries.enumerated() {
            guard let chars = entry["character"] as? [[String: Any]] else { continue }
            for (cIdx, c) in chars.enumerated() {
                let name = (c["character"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let work = (c["work"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !name.isEmpty || !work.isEmpty else { continue }
                let dedupeKey = "\(name)|\(work)"
                guard seen.insert(dedupeKey).inserted else { continue }
                let q = (work.isEmpty ? name : work).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                hits.append(ReverseSearchHit(
                    id: "animetrace-\(entryIdx)-\(cIdx)-\(StableHash.sha256Hex(of: dedupeKey).prefix(8))",
                    engine: .animeTrace,
                    title: name.isEmpty ? work : name,
                    subtitle: work.isEmpty ? "Nhân vật Anime" : work,
                    similarity: nil,
                    thumbnailURL: nil,
                    pageURL: q.isEmpty ? nil : "https://myanimelist.net/search/all?q=\(q)",
                    extraMetadata: [
                        "Nhân vật": name,
                        "Tác phẩm": work,
                        "searchQuery": work.isEmpty ? name : work
                    ]
                ))
            }
        }
        return hits
    }

    // MARK: - 9. AVScan (JAV Actress & Cover Reverse Lookup)

    private static func searchAVScan(jpegData: Data) async -> ReverseEngineState {
        guard let url = URL(string: "https://xslist.org/search") else {
            return .failed("URL AVScan không hợp lệ.")
        }
        let boundary = "MeineAVScan\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var req = URLRequest(url: url, timeoutInterval: engineTimeout)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://xslist.org/", forHTTPHeaderField: "Referer")
        req.httpBody = buildMultipartBody(
            parts: [
                MultipartPart(name: "pic", filename: "face.jpg", contentType: "image/jpeg", data: jpegData),
                MultipartPart(name: "lg", filename: nil, contentType: nil, data: Data("en".utf8))
            ],
            boundary: boundary
        )

        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let text = String(data: data, encoding: .utf8) ?? ""
            if status == 403 || status == 429 || text.lowercased().contains("cf-challenge") {
                return .interactiveRequired(
                    url: URL(string: "https://xslist.org/en")!,
                    reason: "AVScan yêu cầu xác minh trực tiếp trên trình duyệt."
                )
            }
            let hits = parseAVScanResponse(data)
            if !hits.isEmpty { return .results(hits) }
            return .empty("Không tìm thấy khuôn mặt/bìa trùng khớp trên AVScan.")
        } catch {
            return .failed("AVScan lỗi kết nối: \(error.localizedDescription)")
        }
    }

    static func parseAVScanResponse(_ data: Data) -> [ReverseSearchHit] {
        // Support both JSON (`{"results":[{"name":"...","url":"...","score":...}]}`) and HTML (`<a href=".../model/...">`)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = (obj["results"] as? [[String: Any]]) ?? (obj["data"] as? [[String: Any]]) {
            var hits: [ReverseSearchHit] = []
            for (idx, row) in list.prefix(15).enumerated() {
                let name = (row["name"] as? String) ?? (row["title"] as? String) ?? ""
                guard !name.isEmpty else { continue }
                let page = row["url"] as? String
                let thumb = (row["avatar"] as? String) ?? (row["image"] as? String)
                let score = (row["score"] as? Double) ?? (row["similarity"] as? Double)
                let sim = score.map { $0 <= 1.0 ? $0 * 100.0 : $0 }
                hits.append(ReverseSearchHit(
                    id: "avscan-\(idx)-\(StableHash.sha256Hex(of: name + (page ?? "")).prefix(8))",
                    engine: .avScan,
                    title: name,
                    subtitle: row["code"] as? String ?? "AVScan",
                    similarity: sim,
                    thumbnailURL: thumb,
                    pageURL: page,
                    extraMetadata: ["searchQuery": name]
                ))
            }
            if !hits.isEmpty { return hits }
        }

        let html = String(data: data, encoding: .utf8) ?? ""
        var hits: [ReverseSearchHit] = []
        var seen = Set<String>()
        let pattern = #"<a[^>]+href=["'](https?://[^"']*(?:model|actress|video)[^"']*)["'][^>]*>([\s\S]{1,160}?)</a>"#
        if let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            let ns = html as NSString
            for (idx, m) in rx.matches(in: html, range: NSRange(location: 0, length: ns.length)).prefix(16).enumerated() {
                guard m.numberOfRanges >= 3 else { continue }
                let link = ns.substring(with: m.range(at: 1))
                let name = decodeHTMLEntities(stripHTMLTags(ns.substring(with: m.range(at: 2)))).trimmingCharacters(in: .whitespacesAndNewlines)
                guard name.count >= 2, seen.insert(link).inserted else { continue }
                hits.append(ReverseSearchHit(
                    id: "avscan-html-\(idx)-\(StableHash.sha256Hex(of: link).prefix(8))",
                    engine: .avScan,
                    title: name,
                    subtitle: URL(string: link)?.host ?? "AVScan",
                    similarity: nil,
                    thumbnailURL: nil,
                    pageURL: link,
                    extraMetadata: ["searchQuery": name]
                ))
            }
        }
        return hits
    }

    // MARK: - String Helpers

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = rx.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func lastCapture(in text: String, pattern: String) -> String? {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = rx.matches(in: text, range: NSRange(location: 0, length: ns.length)).last,
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func decodeJSONEscapes(_ raw: String) -> String {
        if let data = "\"\(raw)\"".data(using: .utf8),
           let decoded = try? JSONDecoder().decode(String.self, from: data) {
            return decoded
        }
        return raw.replacingOccurrences(of: "\\/", with: "/")
    }

    private static func stripHTMLTags(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeHTMLEntities(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}
