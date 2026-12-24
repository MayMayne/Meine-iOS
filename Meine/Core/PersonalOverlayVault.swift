import CryptoKit
import Foundation

// MARK: - Personal Source-Overlay Vault (Edit Live Sources + Local/Cloud/Drive Sync + Shareable Community Repos)

enum OverlayPayloadKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case lyrics
    case subtitle
    case novelChapter
    case mangaPage
    case workMetadata

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lyrics: return "Lời bài hát"
        case .subtitle: return "Phụ đề phim"
        case .novelChapter: return "Chương truyện chữ"
        case .mangaPage: return "Bản dịch truyện tranh"
        case .workMetadata: return "Thông tin tác phẩm"
        }
    }

    var symbol: String {
        switch self {
        case .lyrics: return "music.mic"
        case .subtitle: return "captions.bubble.fill"
        case .novelChapter: return "text.book.closed.fill"
        case .mangaPage: return "book.pages.fill"
        case .workMetadata: return "tag.fill"
        }
    }
}

struct OverlayEntryMeta: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var kind: OverlayPayloadKind
    var sourceID: String
    var itemID: String
    var contentFingerprint: String
    var displayTitle: String
    var creatorName: String?
    var languageCode: String
    var note: String?
    var blobSHA256: String
    var byteSize: Int
    var updatedAt: Date
    var authorHandle: String?
    var repoID: String?

    var isCommunityEntry: Bool { repoID != nil }
}

struct OverlayRepoSubscription: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var indexURL: String
    var enabled: Bool
    var lastSyncedAt: Date?
    var entryCount: Int
    var authorHandle: String?

    init(
        id: String = UUID().uuidString,
        name: String,
        indexURL: String,
        enabled: Bool = true,
        lastSyncedAt: Date? = nil,
        entryCount: Int = 0,
        authorHandle: String? = nil
    ) {
        self.id = id
        self.name = name
        self.indexURL = indexURL
        self.enabled = enabled
        self.lastSyncedAt = lastSyncedAt
        self.entryCount = entryCount
        self.authorHandle = authorHandle
    }
}

struct OverlayExportPack: Codable, Sendable {
    var schemaVersion: Int
    var packName: String
    var authorHandle: String?
    var exportedAt: Date
    var entries: [OverlayEntryMeta]
    /// Map of `blobSHA256` -> base64-encoded UTF-8 payload data so a pack is 100% self-contained and shareable!
    var blobsBase64: [String: String]
}

struct OverlaySyncSummary: Sendable {
    var uploadedCount: Int
    var downloadedCount: Int
    var mergedTotal: Int
}

actor PersonalOverlayVault {
    static let shared = PersonalOverlayVault()

    static let cloudFolderName = "MeineOverlayVault"
    static let cloudPackFileName = "overlay-pack.meineoverlay.json"

    private let rootURL: URL
    private let blobsDir: URL
    private let personalIndexURL: URL
    private let subscriptionsURL: URL
    private let communityIndexURL: URL

    private var personalEntries: [OverlayEntryMeta] = []
    private var subscriptions: [OverlayRepoSubscription] = []
    private var communityEntries: [OverlayEntryMeta] = []
    private var didLoad = false

    init(customRootURL: URL? = nil) {
        let base: URL
        if let customRootURL {
            base = customRootURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            base = appSupport
                .appendingPathComponent("Meine", isDirectory: true)
                .appendingPathComponent("OverlayVault", isDirectory: true)
        }
        self.rootURL = base
        self.blobsDir = base.appendingPathComponent("blobs", isDirectory: true)
        self.personalIndexURL = base.appendingPathComponent("index.json")
        self.subscriptionsURL = base.appendingPathComponent("subscriptions.json")
        self.communityIndexURL = base.appendingPathComponent("community-index.json")
    }

    // MARK: - Portable Content Fingerprinting

    nonisolated static func contentFingerprint(
        kind: OverlayPayloadKind,
        title: String,
        creator: String? = nil,
        episodeOrChapter: String? = nil
    ) -> String {
        let t = SearchRelevanceScorer.fold(title)
        let c = SearchRelevanceScorer.fold(creator ?? "")
        let e = SearchRelevanceScorer.fold(episodeOrChapter ?? "")
        let seed = "\(kind.rawValue)|\(t)|\(c)|\(e)"
        let digest = SHA256.hash(data: Data(seed.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Lazy Load & Persistence

    private func ensureLoaded() {
        guard !didLoad else { return }
        didLoad = true
        let fm = FileManager.default
        try? fm.createDirectory(at: blobsDir, withIntermediateDirectories: true)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: personalIndexURL),
           let loaded = try? dec.decode([OverlayEntryMeta].self, from: data) {
            personalEntries = loaded
        }
        if let data = try? Data(contentsOf: subscriptionsURL),
           let loaded = try? dec.decode([OverlayRepoSubscription].self, from: data) {
            subscriptions = loaded
        }
        if let data = try? Data(contentsOf: communityIndexURL),
           let loaded = try? dec.decode([OverlayEntryMeta].self, from: data) {
            communityEntries = loaded
        }
    }

    private func persistIndexes() {
        let fm = FileManager.default
        try? fm.createDirectory(at: blobsDir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(personalEntries) {
            try? data.write(to: personalIndexURL, options: .atomic)
        }
        if let data = try? enc.encode(subscriptions) {
            try? data.write(to: subscriptionsURL, options: .atomic)
        }
        if let data = try? enc.encode(communityEntries) {
            try? data.write(to: communityIndexURL, options: .atomic)
        }
    }

    private func writeBlob(_ data: Data) throws -> String {
        let hash = Self.sha256Hex(of: data)
        let file = blobsDir.appendingPathComponent(hash)
        if !FileManager.default.fileExists(atPath: file.path) {
            try data.write(to: file, options: .atomic)
        }
        return hash
    }

    private func readBlob(sha256: String) -> Data? {
        let file = blobsDir.appendingPathComponent(sha256)
        return try? Data(contentsOf: file)
    }

    // MARK: - CRUD & Dual-Key Lookup (Personal Local > Community Repo > Live Source)

    @discardableResult
    func savePersonalEdit(
        kind: OverlayPayloadKind,
        sourceID: String,
        itemID: String,
        displayTitle: String,
        creatorName: String? = nil,
        episodeOrChapter: String? = nil,
        languageCode: String = "vi",
        note: String? = nil,
        authorHandle: String? = nil,
        textPayload: String
    ) throws -> OverlayEntryMeta {
        ensureLoaded()
        let normalized = textPayload
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let data = Data(normalized.utf8)
        let hash = try writeBlob(data)
        let fp = Self.contentFingerprint(
            kind: kind,
            title: displayTitle,
            creator: creatorName,
            episodeOrChapter: episodeOrChapter
        )
        let entryID = "\(kind.rawValue)::\(sourceID)::\(itemID)"
        let meta = OverlayEntryMeta(
            id: entryID,
            kind: kind,
            sourceID: sourceID,
            itemID: itemID,
            contentFingerprint: fp,
            displayTitle: displayTitle,
            creatorName: creatorName,
            languageCode: languageCode,
            note: note,
            blobSHA256: hash,
            byteSize: data.count,
            updatedAt: Date(),
            authorHandle: authorHandle,
            repoID: nil
        )
        personalEntries.removeAll { $0.id == entryID }
        personalEntries.insert(meta, at: 0)
        persistIndexes()
        return meta
    }

    /// Resolves the highest-precedence overlay text for a live-source item:
    /// 1. Personal local exact `(sourceID, itemID)`
    /// 2. Personal local portable `contentFingerprint`
    /// 3. Enabled community repo exact `(sourceID, itemID)`
    /// 4. Enabled community repo portable `contentFingerprint`
    func loadOverlayText(
        kind: OverlayPayloadKind,
        sourceID: String,
        itemID: String,
        title: String,
        creator: String? = nil,
        episodeOrChapter: String? = nil
    ) -> (text: String, meta: OverlayEntryMeta)? {
        ensureLoaded()
        let fp = Self.contentFingerprint(
            kind: kind,
            title: title,
            creator: creator,
            episodeOrChapter: episodeOrChapter
        )
        let enabledRepoIDs = Set(subscriptions.filter(\.enabled).map(\.id))

        let candidates: [OverlayEntryMeta] = [
            personalEntries.first(where: { $0.kind == kind && $0.sourceID == sourceID && $0.itemID == itemID }),
            personalEntries.first(where: { $0.kind == kind && $0.contentFingerprint == fp }),
            communityEntries.first(where: { entry in
                entry.kind == kind && entry.sourceID == sourceID && entry.itemID == itemID
                    && (entry.repoID.map { enabledRepoIDs.contains($0) } ?? false)
            }),
            communityEntries.first(where: { entry in
                entry.kind == kind && entry.contentFingerprint == fp
                    && (entry.repoID.map { enabledRepoIDs.contains($0) } ?? false)
            })
        ].compactMap { $0 }

        for meta in candidates {
            if let data = readBlob(sha256: meta.blobSHA256),
               let text = String(data: data, encoding: .utf8),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (text, meta)
            }
        }
        return nil
    }

    func textPayload(for entry: OverlayEntryMeta) -> String? {
        ensureLoaded()
        guard let data = readBlob(sha256: entry.blobSHA256) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func listPersonalEntries(kind: OverlayPayloadKind? = nil) -> [OverlayEntryMeta] {
        ensureLoaded()
        let filtered = kind.map { k in personalEntries.filter { $0.kind == k } } ?? personalEntries
        return filtered.sorted { $0.updatedAt > $1.updatedAt }
    }

    func listCommunityEntries(kind: OverlayPayloadKind? = nil) -> [OverlayEntryMeta] {
        ensureLoaded()
        let enabledRepoIDs = Set(subscriptions.filter(\.enabled).map(\.id))
        let filtered = communityEntries.filter { entry in
            guard entry.repoID.map({ enabledRepoIDs.contains($0) }) ?? false else { return false }
            return kind == nil || entry.kind == kind
        }
        return filtered.sorted { $0.updatedAt > $1.updatedAt }
    }

    func listSubscriptions() -> [OverlayRepoSubscription] {
        ensureLoaded()
        return subscriptions
    }

    func deletePersonalEntry(id: String) {
        ensureLoaded()
        personalEntries.removeAll { $0.id == id }
        persistIndexes()
    }

    func toggleSubscription(id: String, enabled: Bool) {
        ensureLoaded()
        if let idx = subscriptions.firstIndex(where: { $0.id == id }) {
            subscriptions[idx].enabled = enabled
            persistIndexes()
        }
    }

    func removeSubscription(id: String) {
        ensureLoaded()
        subscriptions.removeAll { $0.id == id }
        communityEntries.removeAll { $0.repoID == id }
        persistIndexes()
    }

    // MARK: - Shareable Export & Import (.meineoverlay.json)

    func exportPackData(
        packName: String,
        authorHandle: String? = nil,
        entryIDs: Set<String>? = nil
    ) throws -> Data {
        ensureLoaded()
        let selected: [OverlayEntryMeta]
        if let entryIDs, !entryIDs.isEmpty {
            selected = personalEntries.filter { entryIDs.contains($0.id) }
        } else {
            selected = personalEntries
        }
        var blobs: [String: String] = [:]
        for entry in selected {
            if let data = readBlob(sha256: entry.blobSHA256) {
                blobs[entry.blobSHA256] = data.base64EncodedString()
            }
        }
        let pack = OverlayExportPack(
            schemaVersion: 1,
            packName: packName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Meine Overlay Pack" : packName,
            authorHandle: authorHandle,
            exportedAt: Date(),
            entries: selected,
            blobsBase64: blobs
        )
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(pack)
    }

    @discardableResult
    func importPackData(_ data: Data, asPersonal: Bool = true, repoID: String? = nil) throws -> (packName: String, importedCount: Int) {
        ensureLoaded()
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let pack = try dec.decode(OverlayExportPack.self, from: data)
        var imported = 0

        for (hash, b64) in pack.blobsBase64 {
            if let raw = Data(base64Encoded: b64) {
                let file = blobsDir.appendingPathComponent(hash)
                if !FileManager.default.fileExists(atPath: file.path) {
                    try? raw.write(to: file, options: .atomic)
                }
            }
        }

        for var entry in pack.entries {
            guard readBlob(sha256: entry.blobSHA256) != nil else { continue }
            if asPersonal {
                entry.repoID = nil
                if let existingIdx = personalEntries.firstIndex(where: { $0.id == entry.id }) {
                    if entry.updatedAt >= personalEntries[existingIdx].updatedAt {
                        personalEntries[existingIdx] = entry
                        imported += 1
                    }
                } else {
                    personalEntries.append(entry)
                    imported += 1
                }
            } else if let repoID {
                entry.repoID = repoID
                let scopedID = "\(repoID)::\(entry.id)"
                entry.id = scopedID
                communityEntries.removeAll { $0.id == scopedID }
                communityEntries.append(entry)
                imported += 1
            }
        }
        personalEntries.sort { $0.updatedAt > $1.updatedAt }
        persistIndexes()
        return (pack.packName, imported)
    }

    // MARK: - Community Repository Subscriptions

    func subscribeRepo(name: String?, indexURL rawURL: String) async throws -> OverlayRepoSubscription {
        ensureLoaded()
        let cleanURL = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: cleanURL), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw NSError(domain: "MeineOverlayVault", code: 400, userInfo: [NSLocalizedDescriptionKey: "URL kho chia sẻ không hợp lệ."])
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Meine/6.8", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw NSError(domain: "MeineOverlayVault", code: status, userInfo: [NSLocalizedDescriptionKey: "Không tải được kho chia sẻ (HTTP \(status))."])
        }
        let repoID = "repo-\(Self.sha256Hex(of: Data(cleanURL.lowercased().utf8)).prefix(12))"
        let imported = try importPackData(data, asPersonal: false, repoID: repoID)
        let displayName = (name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? name!.trimmingCharacters(in: .whitespacesAndNewlines)
            : imported.packName
        let sub = OverlayRepoSubscription(
            id: repoID,
            name: displayName,
            indexURL: cleanURL,
            enabled: true,
            lastSyncedAt: Date(),
            entryCount: imported.importedCount
        )
        subscriptions.removeAll { $0.id == repoID }
        subscriptions.insert(sub, at: 0)
        persistIndexes()
        return sub
    }

    func refreshAllSubscriptions() async -> (refreshed: Int, errors: [String]) {
        ensureLoaded()
        let subs = subscriptions.filter(\.enabled)
        var refreshed = 0
        var errors: [String] = []
        for sub in subs {
            do {
                _ = try await subscribeRepo(name: sub.name, indexURL: sub.indexURL)
                refreshed += 1
            } catch {
                errors.append("\(sub.name): \(error.localizedDescription)")
            }
        }
        return (refreshed, errors)
    }

    // MARK: - Cloud / Google Drive / iCloud Drive Sync (via CloudStorageRouter)

    func syncWithCloud(
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?
    ) async throws -> OverlaySyncSummary {
        ensureLoaded()
        let folderPath = Self.cloudFolderName
        let remoteRelativePath = "\(folderPath)/\(Self.cloudPackFileName)"
        var downloadedCount = 0

        // 1. Try pulling existing remote pack and LWW-merging into local personal vault
        if let items = try? await CloudStorageRouter.shared.list(path: folderPath, profile: profile, secret: secret),
           let remotePackItem = items.first(where: { $0.name.caseInsensitiveCompare(Self.cloudPackFileName) == .orderedSame }) {
            let tmpDownload = FileManager.default.temporaryDirectory
                .appendingPathComponent("meine-overlay-pull-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: tmpDownload) }
            try await CloudStorageRouter.shared.download(item: remotePackItem, profile: profile, secret: secret, to: tmpDownload)
            if let remoteData = try? Data(contentsOf: tmpDownload) {
                let res = try importPackData(remoteData, asPersonal: true)
                downloadedCount = res.importedCount
            }
        } else {
            try? await CloudStorageRouter.shared.createFolder(name: folderPath, inPath: "", profile: profile, secret: secret)
        }

        // 2. Upload merged local personal vault back to Cloud / Google Drive / iCloud Drive
        let mergedData = try exportPackData(packName: "Meine Personal Vault (\(profile.name))")
        let tmpUpload = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-overlay-push-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUpload) }
        try mergedData.write(to: tmpUpload, options: .atomic)
        _ = try await CloudStorageRouter.shared.upload(
            localFileURL: tmpUpload,
            relativePath: remoteRelativePath,
            profile: profile,
            secret: secret
        )
        return OverlaySyncSummary(
            uploadedCount: personalEntries.count,
            downloadedCount: downloadedCount,
            mergedTotal: personalEntries.count
        )
    }
}
