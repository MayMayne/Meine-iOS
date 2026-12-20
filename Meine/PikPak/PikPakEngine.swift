import Foundation

// MARK: - PikPak Cloud Drive & Instant Torrent-to-Stream Engine (Swift 6 Actor)

struct PikPakQuotaInfo: Sendable, Equatable {
    var limitBytes: Int64
    var usageBytes: Int64
    var remainingBytes: Int64 { max(0, limitBytes - usageBytes) }
}

struct PikPakMediaStream: Sendable, Hashable {
    var label: String
    var url: String
    var width: Int
    var height: Int
    var mimeType: String
}

struct PikPakFileItem: Identifiable, Hashable, Sendable {
    var id: String
    var parentID: String
    var name: String
    var isFolder: Bool
    var sizeBytes: Int64
    var mimeType: String
    var thumbnailURL: String?
    var webContentLink: String?
    var streams: [PikPakMediaStream]
    var createdAt: String?
    var modifiedAt: String?
    var phase: String

    var bestPlayableURL: String? {
        if let web = webContentLink, !web.isEmpty { return web }
        if let hd = streams.sorted(by: { $0.height > $1.height }).first?.url, !hd.isEmpty { return hd }
        return nil
    }
}

struct PikPakOfflineTask: Identifiable, Sendable, Equatable {
    var id: String
    var name: String
    var fileID: String
    var fileName: String
    var phase: String          // PHASE_TYPE_COMPLETE, PHASE_TYPE_RUNNING, PHASE_TYPE_ERROR, PHASE_TYPE_PENDING
    var progress: Int          // 0...100
    var message: String
    var fileSize: Int64
    var isComplete: Bool { phase == "PHASE_TYPE_COMPLETE" || (!fileID.isEmpty && progress >= 100) }
    var isFailed: Bool { phase == "PHASE_TYPE_ERROR" }
}

enum PikPakError: LocalizedError, Sendable {
    case notSignedIn
    case verificationRequired(String)
    case quotaExceeded(remainingMB: Int)
    case apiError(code: Int, message: String)
    case invalidMagnetOrTorrent
    case offlineTaskFailed(String)
    case streamUnavailable

    var errorDescription: String? {
        switch self {
        case .notSignedIn:
            return "Chưa đăng nhập PikPak."
        case .verificationRequired(let msg):
            return msg.isEmpty ? "PikPak yêu cầu xác minh." : msg
        case .quotaExceeded(let rem):
            return "Dung lượng trống PikPak không đủ (còn \(rem) MB). Hãy xoá bớt tệp cũ trong PikPak hoặc nâng cấp dung lượng."
        case .apiError(_, let msg):
            return msg.isEmpty ? "Lỗi kết nối máy chủ PikPak." : msg
        case .invalidMagnetOrTorrent:
            return "Liên kết Magnet hoặc tệp .torrent không hợp lệ."
        case .offlineTaskFailed(let msg):
            return "PikPak không thể tải ngoại tuyến torrent này: \(msg)"
        case .streamUnavailable:
            return "Tệp PikPak chưa sẵn sàng phát trực tuyến."
        }
    }
}

actor PikPakEngine {
    static let shared = PikPakEngine()

    private static let driveBase = "https://api-drive.mypikpak.com/drive/v1"
    private static let userBase = "https://user.mypikpak.com/v1"

    private let session: URLSession
    private var refreshTokenTask: Task<Bool, Never>?
    private var verificationTask: Task<Bool, Never>?
    private var streamURLCache: [String: (url: URL, headers: [String: String], expiresAt: Date)] = [:]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 40
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.waitsForConnectivity = true
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - Deferred URL Helpers (`meine-cloud://pikpak/<fileID>`)

    nonisolated static func deferredURL(fileID: String, preferredName: String? = nil) -> String {
        var url = "meine-cloud://pikpak/\(fileID)"
        if let name = preferredName?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed), !name.isEmpty {
            url += "?name=\(name)"
        }
        return url
    }

    nonisolated static func extractFileID(fromDeferredURL url: URL) -> String? {
        guard url.scheme?.lowercased() == "meine-cloud",
              url.host?.lowercased() == "pikpak" else { return nil }
        let fid = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return fid.isEmpty ? nil : fid
    }

    // MARK: - Quota & Storage Info

    func fetchQuota() async throws -> PikPakQuotaInfo {
        let obj = try await authorizedJSONRequest(path: "/about", method: "GET")
        let quota = obj["quota"] as? [String: Any] ?? [:]
        let limit = Self.parseInt64(quota["limit"]) ?? (6 * 1024 * 1024 * 1024)
        let usage = Self.parseInt64(quota["usage"]) ?? 0
        return PikPakQuotaInfo(limitBytes: limit, usageBytes: usage)
    }

    // MARK: - Folder Listing, Search, Folder Creation, Rename, Delete

    func listFiles(parentID: String = "", pageToken: String? = nil, limit: Int = 100) async throws -> (files: [PikPakFileItem], nextPageToken: String?) {
        var comps = URLComponents(string: "\(Self.driveBase)/files")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "parent_id", value: parentID),
            URLQueryItem(name: "limit", value: "\(max(1, min(limit, 200)))"),
            URLQueryItem(name: "thumbnail_size", value: "SIZE_LARGE"),
            URLQueryItem(name: "with_audit", value: "true"),
            URLQueryItem(name: "filters", value: #"{"trashed":{"eq":false},"phase":{"eq":"PHASE_TYPE_COMPLETE"}}"#)
        ]
        if let pt = pageToken, !pt.isEmpty {
            items.append(URLQueryItem(name: "page_token", value: pt))
        }
        comps.queryItems = items
        let obj = try await authorizedJSONRequest(fullURL: comps.url!, method: "GET")
        let rawList = obj["files"] as? [[String: Any]] ?? []
        let parsed = rawList.compactMap(Self.parseFileItem)
        let next = (obj["next_page_token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return (parsed, next)
    }

    /// Recursively collects playable media files inside a PikPak folder (bounded to 3 levels / 120 items).
    func listPlayableFilesRecursively(folderID: String, maxDepth: Int = 3) async throws -> [PikPakFileItem] {
        var results: [PikPakFileItem] = []
        var queue: [(id: String, depth: Int)] = [(folderID, 0)]
        var visited = Set<String>()

        while !queue.isEmpty && results.count < 120 {
            let cur = queue.removeFirst()
            guard visited.insert(cur.id).inserted else { continue }
            let page = try await listFiles(parentID: cur.id, limit: 100)
            for f in page.files {
                if f.isFolder {
                    if cur.depth < maxDepth {
                        queue.append((f.id, cur.depth + 1))
                    }
                } else {
                    results.append(f)
                }
            }
        }
        return results
    }

    func fetchFileDetail(fileID: String) async throws -> PikPakFileItem {
        let obj = try await authorizedJSONRequest(
            path: "/files/\(fileID)?thumbnail_size=SIZE_LARGE&usage=FETCH",
            method: "GET"
        )
        guard let item = Self.parseFileItem(obj) else {
            throw PikPakError.streamUnavailable
        }
        return item
    }

    /// Resolves a fresh playable CDN URL for a PikPak file ID (preferring direct high-speed `web_content_link` or highest-res stream).
    func resolvePlayableStream(fileID: String, forceRefresh: Bool = false) async throws -> (url: URL, headers: [String: String], item: PikPakFileItem?) {
        if !forceRefresh, let cached = streamURLCache[fileID], cached.expiresAt > Date() {
            return (cached.url, cached.headers, nil)
        }
        let detail = try await fetchFileDetail(fileID: fileID)
        guard let rawURL = detail.bestPlayableURL, let url = URL(string: rawURL) else {
            throw PikPakError.streamUnavailable
        }
        let headers: [String: String] = [
            "User-Agent": LiveMangaSourceEngine.browserUA,
            "Referer": "https://mypikpak.com/"
        ]
        // PikPak signed CDN links live ~2–4h; cache for 25 min for instant replays & seeks
        let now = Date()
        if streamURLCache.count > 128 {
            streamURLCache = streamURLCache.filter { $0.value.expiresAt > now }
            if streamURLCache.count > 128 {
                let keep = streamURLCache.sorted { $0.value.expiresAt > $1.value.expiresAt }.prefix(96)
                streamURLCache = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
            }
        }
        streamURLCache[fileID] = (url, headers, now.addingTimeInterval(25 * 60))
        return (url, headers, detail)
    }

    func createFolder(name: String, parentID: String = "") async throws -> PikPakFileItem {
        let body: [String: Any] = [
            "kind": "drive#folder",
            "name": name,
            "parent_id": parentID
        ]
        let obj = try await authorizedJSONRequest(path: "/files", method: "POST", jsonBody: body)
        let fileObj = (obj["file"] as? [String: Any]) ?? obj
        guard let item = Self.parseFileItem(fileObj) else {
            throw PikPakError.apiError(code: 500, message: "Không tạo được thư mục trên PikPak.")
        }
        return item
    }

    /// Ensures a named folder exists under root (e.g. `MeineStreamCache` or `MeineTorrents`).
    func ensureFolder(named folderName: String, parentID: String = "") async throws -> String {
        let listed = try await listFiles(parentID: parentID, limit: 100)
        if let existing = listed.files.first(where: { $0.isFolder && $0.name.caseInsensitiveCompare(folderName) == .orderedSame }) {
            return existing.id
        }
        let created = try await createFolder(name: folderName, parentID: parentID)
        return created.id
    }

    func deleteFiles(ids: [String], permanently: Bool = false) async throws {
        guard !ids.isEmpty else { return }
        let path = permanently ? "/files:batchDelete" : "/files:batchTrash"
        _ = try await authorizedJSONRequest(path: path, method: "POST", jsonBody: ["ids": ids])
        for id in ids { streamURLCache.removeValue(forKey: id) }
    }

    func renameFile(fileID: String, newName: String) async throws -> PikPakFileItem {
        let obj = try await authorizedJSONRequest(
            path: "/files/\(fileID)",
            method: "PATCH",
            jsonBody: ["name": newName]
        )
        guard let item = Self.parseFileItem(obj) else {
            throw PikPakError.apiError(code: 500, message: "Không đổi tên được tệp PikPak.")
        }
        return item
    }

    // MARK: - Torrent / Magnet Cloud Offline Download -> Instant Stream & Save!

    /// Submits a `magnet:?` or HTTP link to PikPak's cloud offline downloader (`UPLOAD_TYPE_URL`),
    /// optionally saving permanently in the user's chosen PikPak folder (or `/MeineStreamCache` for temporary streams).
    func addOfflineDownload(
        magnetOrURL: String,
        parentID: String = "",
        preferredName: String? = nil,
        enforceFreeTierQuotaCheck: Bool = false
    ) async throws -> PikPakOfflineTask {
        let clean = magnetOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw PikPakError.invalidMagnetOrTorrent }

        if enforceFreeTierQuotaCheck {
            if let quota = try? await fetchQuota(), quota.remainingBytes < 120 * 1024 * 1024 {
                throw PikPakError.quotaExceeded(remainingMB: Int(quota.remainingBytes / (1024 * 1024)))
            }
        }

        var body: [String: Any] = [
            "kind": "drive#file",
            "upload_type": "UPLOAD_TYPE_URL",
            "url": ["url": clean],
            "folder_type": parentID.isEmpty ? "DOWNLOAD" : ""
        ]
        if !parentID.isEmpty {
            body["parent_id"] = parentID
        }
        if let name = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            body["name"] = name
        }

        let obj = try await authorizedJSONRequest(path: "/files", method: "POST", jsonBody: body)
        let taskObj = (obj["task"] as? [String: Any]) ?? [:]
        let fileObj = (obj["file"] as? [String: Any]) ?? [:]
        return Self.parseOfflineTask(taskObj: taskObj, fallbackFileObj: fileObj)
    }

    func listOfflineTasks(limit: Int = 50) async throws -> [PikPakOfflineTask] {
        var comps = URLComponents(string: "\(Self.driveBase)/tasks")!
        comps.queryItems = [
            URLQueryItem(name: "type", value: "offline"),
            URLQueryItem(name: "limit", value: "\(max(1, min(limit, 100)))"),
            URLQueryItem(name: "filters", value: #"{"phase":{"in":"PHASE_TYPE_RUNNING,PHASE_TYPE_ERROR,PHASE_TYPE_PENDING,PHASE_TYPE_COMPLETE"}}"#)
        ]
        let obj = try await authorizedJSONRequest(fullURL: comps.url!, method: "GET")
        let tasks = obj["tasks"] as? [[String: Any]] ?? []
        return tasks.map { Self.parseOfflineTask(taskObj: $0, fallbackFileObj: [:]) }
    }

    func fetchOfflineTask(taskID: String) async throws -> PikPakOfflineTask {
        let obj = try await authorizedJSONRequest(path: "/tasks/\(taskID)", method: "GET")
        return Self.parseOfflineTask(taskObj: obj, fallbackFileObj: [:])
    }

    /// Polls a PikPak offline download task until instant cloud cache hit / completion (with progress callback & clean cancellation).
    func waitForOfflineCompletion(
        initialTask: PikPakOfflineTask,
        timeoutSeconds: TimeInterval = 45,
        onProgress: (@Sendable (PikPakOfflineTask) -> Void)? = nil
    ) async throws -> PikPakOfflineTask {
        var current = initialTask
        onProgress?(current)
        if current.isComplete && !current.fileID.isEmpty {
            return current
        }
        if current.isFailed {
            throw PikPakError.offlineTaskFailed(current.message)
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        var attempt = 0
        while Date() < deadline {
            try Task.checkCancellation()
            let delayMs: UInt64 = attempt < 4 ? 750 : 1800
            try await Task.sleep(nanoseconds: delayMs * 1_000_000)
            attempt += 1

            if !current.id.isEmpty, let refreshed = try? await fetchOfflineTask(taskID: current.id) {
                current = refreshed
                onProgress?(current)
                if current.isComplete && !current.fileID.isEmpty {
                    return current
                }
                if current.isFailed {
                    throw PikPakError.offlineTaskFailed(current.message)
                }
            }
        }
        return current
    }

    /// One-shot Stremio / Magnet instant cloud bridge: pushes `magnet:` to `/MeineStreamCache`,
    /// awaits instant cloud hit, selects the best matching video file (respecting optional filename / `SxxExx` hint),
    /// and returns a ready-to-play CDN stream URL + saved file ID!
    func resolveMagnetToStream(
        magnetURI: String,
        preferredFileName: String? = nil,
        episodeHint: (season: Int?, episode: Int?)? = nil,
        saveToPermanentFolder: Bool = false
    ) async throws -> (streamURL: URL, headers: [String: String], fileItem: PikPakFileItem) {
        let folderName = saveToPermanentFolder ? "MeineTorrents" : "MeineStreamCache"
        let folderID = (try? await ensureFolder(named: folderName)) ?? ""
        let initialTask = try await addOfflineDownload(
            magnetOrURL: magnetURI,
            parentID: folderID,
            preferredName: preferredFileName,
            enforceFreeTierQuotaCheck: !saveToPermanentFolder
        )
        let done = try await waitForOfflineCompletion(initialTask: initialTask, timeoutSeconds: 40)
        guard !done.fileID.isEmpty else {
            throw PikPakError.offlineTaskFailed("Torrent vẫn đang tải nền trên máy chủ PikPak (\(done.progress)%). Mở tab PikPak trong Kho lưu trữ để xem khi hoàn tất.")
        }

        let rootFile = try await fetchFileDetail(fileID: done.fileID)
        let targetFile: PikPakFileItem
        if rootFile.isFolder {
            let children = try await listPlayableFilesRecursively(folderID: rootFile.id)
            guard let picked = Self.pickBestVideoFile(
                from: children,
                preferredName: preferredFileName,
                episodeHint: episodeHint
            ) else {
                throw PikPakError.streamUnavailable
            }
            targetFile = picked
        } else {
            targetFile = rootFile
        }

        let resolved = try await resolvePlayableStream(fileID: targetFile.id, forceRefresh: false)
        return (resolved.url, resolved.headers, resolved.item ?? targetFile)
    }

    /// Selects the highest-priority video file from a multi-file torrent folder (matching filename or `SxxExx` when provided, else largest non-sample video).
    nonisolated static func pickBestVideoFile(
        from files: [PikPakFileItem],
        preferredName: String? = nil,
        episodeHint: (season: Int?, episode: Int?)? = nil
    ) -> PikPakFileItem? {
        let videos = files.filter { f in
            guard !f.isFolder else { return false }
            let ext = (f.name as NSString).pathExtension.lowercased()
            return LocalFolderScanner.videoExts.contains(ext) || f.mimeType.lowercased().hasPrefix("video/")
        }
        let candidates = videos.isEmpty ? files.filter { !$0.isFolder } : videos
        guard !candidates.isEmpty else { return nil }

        if let pref = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !pref.isEmpty {
            if let exact = candidates.first(where: { $0.name.lowercased() == pref }) {
                return exact
            }
            if let contains = candidates.first(where: { $0.name.lowercased().contains(pref) }) {
                return contains
            }
        }

        if let ep = episodeHint?.episode {
            let sNum = episodeHint?.season
            let epTokens: [String] = {
                var arr: [String] = []
                if let s = sNum {
                    arr.append(String(format: "s%02de%02d", s, ep))
                    arr.append("s\(s)e\(ep)")
                    arr.append("\(s)x\(String(format: "%02d", ep))")
                }
                arr.append(String(format: "e%02d", ep))
                arr.append("ep\(ep)")
                arr.append(" - \(String(format: "%02d", ep))")
                return arr
            }()
            if let matched = candidates.first(where: { f in
                let low = f.name.lowercased()
                return epTokens.contains(where: { low.contains($0) })
            }) {
                return matched
            }
        }

        let nonSamples = candidates.filter { !$0.name.lowercased().contains("sample") }
        let pool = nonSamples.isEmpty ? candidates : nonSamples
        return pool.max(by: { $0.sizeBytes < $1.sizeBytes })
    }

    // MARK: - Authorized Request Pipeline with Coalesced Token Refresh + Transparent Human Verification Waterfall

    private func authorizedJSONRequest(
        path: String,
        method: String,
        jsonBody: [String: Any]? = nil
    ) async throws -> [String: Any] {
        guard let url = URL(string: "\(Self.driveBase)\(path)") else {
            throw PikPakError.apiError(code: 400, message: "URL PikPak không hợp lệ.")
        }
        return try await authorizedJSONRequest(fullURL: url, method: method, jsonBody: jsonBody)
    }

    private func authorizedJSONRequest(
        fullURL: URL,
        method: String,
        jsonBody: [String: Any]? = nil,
        attempt: Int = 0
    ) async throws -> [String: Any] {
        guard var sess = PikPakAuthSession.shared.currentSession(), !sess.accessToken.isEmpty else {
            throw PikPakError.notSignedIn
        }
        if !sess.isAccessTokenFresh && !sess.refreshToken.isEmpty {
            _ = await coalesceTokenRefresh()
            if let refreshed = PikPakAuthSession.shared.currentSession() {
                sess = refreshed
            }
        }

        var req = URLRequest(url: fullURL)
        req.httpMethod = method
        req.setValue(sess.authorizationHeader, forHTTPHeaderField: "Authorization")
        req.setValue(sess.deviceID, forHTTPHeaderField: "X-Device-Id")
        req.setValue(sess.clientID, forHTTPHeaderField: "X-Client-Id")
        req.setValue(sess.clientVersion, forHTTPHeaderField: "X-Client-Version")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let cap = sess.captchaToken, !cap.isEmpty, sess.isCaptchaTokenFresh {
            req.setValue(cap, forHTTPHeaderField: "X-Captcha-Token")
        }
        if let jsonBody {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }

        let (data, resp) = try await session.data(for: req)
        let http = resp as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]

        if (200..<300).contains(status) {
            return obj
        }

        let errCode = (obj["error_code"] as? Int) ?? status
        let errKey = ((obj["error"] as? String) ?? "").lowercased()
        let errDesc = (obj["error_description"] as? String) ?? (obj["message"] as? String) ?? ""

        // 1) Access token expired (401 / error_code 16 / unauthenticated) -> coalesced OAuth refresh
        if (status == 401 || errCode == 16 || errKey.contains("unauthenticated")) && attempt < 2 {
            let refreshed = await coalesceTokenRefresh()
            if refreshed {
                return try await authorizedJSONRequest(fullURL: fullURL, method: method, jsonBody: jsonBody, attempt: attempt + 1)
            }
        }

        // 2) Captcha / verification required (error_code 9 / captcha_invalid / verification_required)
        let isCaptchaChallenge = (errCode == 9) || errKey.contains("captcha") || errDesc.lowercased().contains("captcha")
        if isCaptchaChallenge && attempt < 2 {
            PikPakAuthSession.shared.clearCaptchaToken()
            // Step 2A: Try silent offscreen refresh in the already-signed-in persistent WKWebsiteDataStore
            let silentOK = await Task { @MainActor in
                let refresher = PikPakOffscreenTokenRefresher()
                return await refresher.refreshTokensSilently(timeoutSeconds: 5.5)
            }.value
            if silentOK {
                return try await authorizedJSONRequest(fullURL: fullURL, method: method, jsonBody: jsonBody, attempt: attempt + 1)
            }
            // Step 2B: Present coalesced human-solved PikPak verification WebView sheet (NEVER bypasses CAPTCHA!)
            let verifyURL = (obj["error_url"] as? String).flatMap { URL(string: $0) }
            let verified = await coalesceHumanVerification(
                reason: "PikPak yêu cầu xác minh tài khoản để tiếp tục truy cập.",
                verificationURL: verifyURL
            )
            if verified {
                return try await authorizedJSONRequest(fullURL: fullURL, method: method, jsonBody: jsonBody, attempt: attempt + 1)
            }
            throw PikPakError.verificationRequired(errDesc)
        }

        if errKey.contains("space") || errKey.contains("quota") || errDesc.lowercased().contains("not enough space") {
            let q = (try? await fetchQuota())
            let remMB = Int((q?.remainingBytes ?? 0) / (1024 * 1024))
            throw PikPakError.quotaExceeded(remainingMB: remMB)
        }

        throw PikPakError.apiError(code: errCode, message: errDesc.isEmpty ? "PikPak trả về lỗi HTTP \(status)" : errDesc)
    }

    private func coalesceTokenRefresh() async -> Bool {
        if let existing = refreshTokenTask {
            return await existing.value
        }
        let task = Task<Bool, Never> {
            guard let cur = PikPakAuthSession.shared.currentSession(),
                  !cur.refreshToken.isEmpty,
                  let url = URL(string: "\(Self.userBase)/auth/token") else {
                return false
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(cur.deviceID, forHTTPHeaderField: "X-Device-Id")
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            let payload: [String: Any] = [
                "client_id": cur.clientID,
                "grant_type": "refresh_token",
                "refresh_token": cur.refreshToken
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
            guard let (data, resp) = try? await self.session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let newAccess = obj["access_token"] as? String, !newAccess.isEmpty else {
                return false
            }
            let newRefresh = obj["refresh_token"] as? String
            let exp = (obj["expires_in"] as? Double) ?? Double((obj["expires_in"] as? Int) ?? 7200)
            PikPakAuthSession.shared.updateTokens(
                accessToken: newAccess,
                refreshToken: newRefresh,
                expiresInSeconds: exp
            )
            return true
        }
        refreshTokenTask = task
        let ok = await task.value
        refreshTokenTask = nil
        return ok
    }

    private func coalesceHumanVerification(reason: String, verificationURL: URL?) async -> Bool {
        if let existing = verificationTask {
            return await existing.value
        }
        let task = Task<Bool, Never> {
            await PikPakVerificationCoordinator.shared.requestHumanVerification(
                reason: reason,
                verificationURL: verificationURL
            )
        }
        verificationTask = task
        let ok = await task.value
        verificationTask = nil
        return ok
    }

    // MARK: - DTO Parsers

    nonisolated static func parseFileItem(_ dict: [String: Any]) -> PikPakFileItem? {
        guard let id = dict["id"] as? String, !id.isEmpty,
              let name = dict["name"] as? String else { return nil }
        let kind = (dict["kind"] as? String) ?? ""
        let isFolder = kind.lowercased().contains("folder")
        let size = parseInt64(dict["size"]) ?? 0
        let mime = (dict["mime_type"] as? String) ?? (isFolder ? "inode/directory" : "application/octet-stream")
        let thumb = (dict["thumbnail_link"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let webLink = (dict["web_content_link"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let phase = (dict["phase"] as? String) ?? "PHASE_TYPE_COMPLETE"

        var parsedStreams: [PikPakMediaStream] = []
        if let medias = dict["medias"] as? [[String: Any]] {
            for m in medias {
                let linkObj = m["link"] as? [String: Any]
                guard let u = (linkObj?["url"] as? String) ?? (m["url"] as? String), !u.isEmpty else { continue }
                let label = (m["media_name"] as? String) ?? (m["resolution_name"] as? String) ?? "Stream"
                let vInfo = m["video"] as? [String: Any]
                let w = (vInfo?["width"] as? Int) ?? 0
                let h = (vInfo?["height"] as? Int) ?? 0
                let mt = (m["mime_type"] as? String) ?? "video/mp4"
                parsedStreams.append(PikPakMediaStream(label: label, url: u, width: w, height: h, mimeType: mt))
            }
        }

        return PikPakFileItem(
            id: id,
            parentID: (dict["parent_id"] as? String) ?? "",
            name: name,
            isFolder: isFolder,
            sizeBytes: size,
            mimeType: mime,
            thumbnailURL: thumb,
            webContentLink: webLink,
            streams: parsedStreams,
            createdAt: dict["created_time"] as? String,
            modifiedAt: dict["modified_time"] as? String,
            phase: phase
        )
    }

    nonisolated static func parseOfflineTask(taskObj: [String: Any], fallbackFileObj: [String: Any]) -> PikPakOfflineTask {
        let id = (taskObj["id"] as? String) ?? ""
        let fileID = (taskObj["file_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (fallbackFileObj["id"] as? String)
            ?? ""
        let name = (taskObj["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (taskObj["file_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (fallbackFileObj["name"] as? String)
            ?? "Torrent"
        let fileName = (taskObj["file_name"] as? String) ?? (fallbackFileObj["name"] as? String) ?? name
        let phase = (taskObj["phase"] as? String) ?? (fallbackFileObj["phase"] as? String) ?? "PHASE_TYPE_RUNNING"
        let progress = (taskObj["progress"] as? Int) ?? (phase == "PHASE_TYPE_COMPLETE" ? 100 : 0)
        let message = (taskObj["message"] as? String) ?? ""
        let size = parseInt64(taskObj["file_size"]) ?? parseInt64(fallbackFileObj["size"]) ?? 0
        return PikPakOfflineTask(
            id: id,
            name: name,
            fileID: fileID,
            fileName: fileName,
            phase: phase,
            progress: progress,
            message: message,
            fileSize: size
        )
    }

    private nonisolated static func parseInt64(_ raw: Any?) -> Int64? {
        if let n = raw as? Int64 { return n }
        if let n = raw as? Int { return Int64(n) }
        if let n = raw as? NSNumber { return n.int64Value }
        if let s = raw as? String, let v = Int64(s) { return v }
        return nil
    }
}
