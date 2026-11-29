import Foundation
import MediaPlayer
import Observation
import SwiftUI

struct SleepTimerState: Equatable {
    var deadline: Date?
    var endOfTrack: Bool
    var fadeStarted: Date?
}

struct VaultRecord: Codable, Hashable, Identifiable {
    var id: String { "\(sourceID.rawValue)/\(itemID)" }
    var sourceID: SourceID
    var itemID: String
    var title: String
    var kind: MediaKind
    var symbol: String
}

struct AIPresetTemplate: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var genrePrompt: String
    var customPrompt: String
    var negative: [String]
}

@MainActor
@Observable
final class AppModel {
    var theme = ThemeStore()
    var sources: [SourceManifest] = []
    var progressByKey: [String: ProgressSnapshot] = [:]
    var vault: [VaultRecord] = []
    var publicCollections: [VaultCollection] = []
    var privateCollections: [VaultCollection] = []
    var privateVaultUnlocked = false
    var privateVaultPINHash: PasswordHash?

    var contexts: [String: StoryAIContext] = [:]
    var translatedChapters: [String: String] = [:]
    var translatedChapterIDs: Set<String> = []
    var pendingBackgroundTranslations: [PendingTranslationJob] = []
    var presets: [AIPresetTemplate] = []
    var phoneticRules: [PhoneticRule] = []
    var customFonts: [CustomFontRecord] = []
    var localBookmarks: [LocalFolderBookmark] = []

    var passwords: [String: PasswordHash] = [:]
    var unlocked: Set<String> = []
    var sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
    var cacheQuotaGB: Double = 2
    var allowBackgroundTranslate = false
    var hudMessage: String?
    var persistentErrorBanner: String?
    var activeBackgroundStatus: String?
    var pendingClipboard: SourceManifest?
    var aiConfig = AIGatewayConfig.empty
    var includeSecretsInBackup = false

    // Shared background audio playback engine (survives navigating away from AudioPlayerView so Novel TTS ducking works)
    let audioEngine = AudioPlaybackEngine()
    var isInMediaPlayer = false
    var isAudioPlayerVisible = false
    var activeAudioSourceID: SourceID?
    var activeAudioItem: CatalogItem?
    var activeAudioQueue: [CatalogItem] = []
    var activeAudioQueueIndex: Int = 0
    var activeAudioRepeatMode: RepeatMode = .off
    var activeAudioShuffle: Bool = false
    var audioBands: [Float] = Array(repeating: 0, count: 10)
    var audioBassBoost: Float = 0
    var audioCrossfade: Double = 3
    var audioReplayGainEnabled: Bool = true
    var audioGaplessEnabled: Bool = true
    var audioPreset: AudioEQPreset = .flat

    private var didLoad = false
    private var didCheckETags = false
    private var privateVaultLoaded = false
    private var activeScopedURLs: [String: URL] = [:]

    func tickBackgroundAudio(now: Date) {
        guard activeAudioItem != nil, audioEngine.playing else { return }
        audioEngine.tick(date: now, crossfade: audioCrossfade, replayGain: audioReplayGainEnabled)

        if let deadline = sleepTimer.deadline {
            let remaining = deadline.timeIntervalSince(now)
            if remaining <= 0 {
                audioEngine.pause()
                sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
                audioEngine.setSleepGain(1.0)
                publishBackgroundNowPlaying()
                return
            }
            if remaining <= 60, sleepTimer.fadeStarted == nil {
                sleepTimer.fadeStarted = now
            }
        }
        let gain = SleepFade.gain(now: now, fadeStarted: sleepTimer.fadeStarted)
        audioEngine.setSleepGain(gain)
        if gain <= 0 {
            audioEngine.pause()
            publishBackgroundNowPlaying()
            return
        }

        if audioEngine.shouldAdvance {
            audioEngine.shouldAdvance = false
            advanceBackgroundAudio()
        }
    }

    private func advanceBackgroundAudio() {
        if sleepTimer.endOfTrack {
            audioEngine.pause()
            sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
            publishBackgroundNowPlaying()
            return
        }
        if activeAudioRepeatMode == .one, let track = activeAudioItem {
            audioEngine.play(item: track, seek: 0, bands: audioBands, bass: audioBassBoost, replayGain: audioReplayGainEnabled) { _ in }
            publishBackgroundNowPlaying()
            return
        }
        guard !activeAudioQueue.isEmpty else {
            audioEngine.pause()
            publishBackgroundNowPlaying()
            return
        }
        let resolvedIdx: Int?
        if activeAudioShuffle && activeAudioQueue.count > 1 {
            let candidates = activeAudioQueue.indices.filter { $0 != activeAudioQueueIndex }
            resolvedIdx = candidates.randomElement() ?? ((activeAudioQueueIndex + 1) % activeAudioQueue.count)
        } else {
            let nextIdx = activeAudioQueueIndex + 1
            if activeAudioQueue.indices.contains(nextIdx) {
                resolvedIdx = nextIdx
            } else if activeAudioRepeatMode == .all {
                resolvedIdx = 0
            } else {
                resolvedIdx = nil
            }
        }
        guard let idx = resolvedIdx else {
            audioEngine.pause()
            publishBackgroundNowPlaying()
            return
        }
        activeAudioQueueIndex = idx
        let nextTrack = activeAudioQueue[idx]
        activeAudioItem = nextTrack
        audioEngine.play(item: nextTrack, seek: 0, bands: audioBands, bass: audioBassBoost, replayGain: audioReplayGainEnabled) { _ in }
        publishBackgroundNowPlaying()
    }

    private func publishBackgroundNowPlaying() {
        guard let track = activeAudioItem else { return }
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist ?? track.subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: audioEngine.seconds,
            MPMediaItemPropertyPlaybackDuration: audioEngine.duration,
            MPNowPlayingInfoPropertyPlaybackRate: audioEngine.playing ? 1.0 : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    init() {
        sources = [SampleCatalog.bundledManifest()]
        presets = [
            AIPresetTemplate(
                id: "tien-hiep",
                name: "Tiên Hiệp Cổ Phong",
                genrePrompt: "Tiên hiệp cổ phong, văn phong trang trọng, giữ nguyên tên chiêu thức và cảnh giới theo âm Hán-Việt.",
                customPrompt: "Xưng hô ngôi thứ nhất là Ta/Tại hạ, giọng văn hào sảng.",
                negative: ["giọng hiện đại", "tiếng lóng", "từ tiếng Anh"]
            ),
            AIPresetTemplate(
                id: "do-thi",
                name: "Đô Thị Hiện Đại",
                genrePrompt: "Đô thị hiện đại, đối thoại tự nhiên, ngắn gọn, giữ tên riêng.",
                customPrompt: "",
                negative: ["văn cổ", "sáo ngữ"]
            ),
            AIPresetTemplate(
                id: "co-trang",
                name: "Cổ Trang Cung Đấu",
                genrePrompt: "Cổ trang trang nhã, giữ tôn ti thứ bậc và danh xưng triều đình chuẩn mực.",
                customPrompt: "",
                negative: ["khẩu ngữ hiện đại", "dịch máy cứng nhắc"]
            ),
            AIPresetTemplate(
                id: "ky-ao",
                name: "Kỳ Ảo Tây Phương",
                genrePrompt: "Kỳ ảo phương Tây giàu hình ảnh, giữ tên phép thuật và địa danh nhất quán.",
                customPrompt: "",
                negative: ["thuật ngữ tiên hiệp"]
            )
        ]
    }

    var visibleSources: [SourceManifest] {
        sources.filter { source in
            !source.passwordProtected || unlocked.contains(source.id.rawValue)
        }
    }

    var visibleCollections: [VaultCollection] {
        privateVaultUnlocked ? (publicCollections + privateCollections) : publicCollections
    }

    func mediaRef(sourceID: SourceID, item: CatalogItem) -> MediaRef {
        MediaRef(sourceID: sourceID, itemID: ItemID(rawValue: item.id), kind: item.kind)
    }

    func progressKey(_ ref: MediaRef) -> String {
        "\(ref.sourceID.rawValue)|\(ref.itemID.rawValue)|\(ref.kind.rawValue)"
    }

    func progress(for ref: MediaRef) -> ProgressSnapshot? {
        progressByKey[progressKey(ref)]
    }

    func saveProgress(_ snapshot: ProgressSnapshot) {
        let key = progressKey(snapshot.ref)
        if let existing = progressByKey[key], existing == snapshot { return }
        progressByKey[key] = snapshot
        persistSoon()
    }

    func removeProgress(for ref: MediaRef) {
        progressByKey.removeValue(forKey: progressKey(ref))
        persistSoon()
    }

    func showHUD(_ message: String) {
        withAnimation(MeineMotion.quickState) {
            hudMessage = message
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if hudMessage == message {
                withAnimation(MeineMotion.quickState) {
                    hudMessage = nil
                }
            }
        }
    }

    /// Surfaces a persistent, user-dismissible error banner visible inside BOTH open drawers/sheets and the root shell.
    /// Enforces strict Error Transparency (Section 9.1): critical API errors never vanish after 2s or hide behind sheets.
    func showError(_ message: String) {
        HapticTap.warning()
        withAnimation(MeineMotion.quickState) {
            persistentErrorBanner = message
        }
    }

    func markChapterTranslated(chapterID: String, cacheKey: String, text: String) {
        translatedChapters[cacheKey] = text
        translatedChapterIDs.insert(chapterID)
    }

    func enqueueBackgroundTranslations(_ jobs: [PendingTranslationJob]) {
        guard !jobs.isEmpty else { return }
        let existingKeys = Set(pendingBackgroundTranslations.map { "\($0.storyID)|\($0.chapterID)" })
        for job in jobs where !existingKeys.contains("\(job.storyID)|\(job.chapterID)") {
            pendingBackgroundTranslations.append(job)
        }
        persistSoon()
    }

    func runBackgroundTranslationQueue() async -> Bool {
        guard allowBackgroundTranslate, !pendingBackgroundTranslations.isEmpty else { return true }
        while !pendingBackgroundTranslations.isEmpty && !Task.isCancelled {
            let job = pendingBackgroundTranslations.first!
            let key = TranslationContinue.cacheKey(chapterID: job.chapterID, original: job.originalText)
            if translatedChapters[key] != nil {
                translatedChapterIDs.insert(job.chapterID)
                pendingBackgroundTranslations.removeFirst()
                continue
            }
            let segments = job.originalText
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let input = segments.isEmpty ? [job.originalText] : segments
            do {
                let translated: [String]
                switch job.engineModeRaw {
                case "googleWeb":
                    translated = try await NonAITranslator.translateGoogleWeb(input)
                case "deepLFree":
                    translated = try await NonAITranslator.translateDeepLFree(input, apiKey: aiConfig.deepLApiKey)
                default:
                    translated = try await AIGatewayClient.shared.translate(segments: input, context: context(for: job.storyID))
                }
                let joined = translated.joined(separator: "\n\n")
                if !joined.isEmpty {
                    markChapterTranslated(chapterID: job.chapterID, cacheKey: key, text: joined)
                }
                pendingBackgroundTranslations.removeFirst()
                persistSoon()
            } catch let err as AIGatewayError {
                showError(err.hudText)
                return false
            } catch {
                return false
            }
        }
        return true
    }

    func context(for storyID: String) -> StoryAIContext {
        contexts[storyID] ?? StoryAIContext.empty(storyID: storyID)
    }

    func updateContext(_ ctx: StoryAIContext) {
        contexts[ctx.storyID] = ctx
        persistSoon()
    }

    func inVault(sourceID: SourceID, item: CatalogItem) -> Bool {
        vault.contains { $0.sourceID == sourceID && $0.itemID == item.id }
    }

    func toggleVault(sourceID: SourceID, item: CatalogItem) {
        if let index = vault.firstIndex(where: { $0.sourceID == sourceID && $0.itemID == item.id }) {
            vault.remove(at: index)
            showHUD("Đã bỏ khỏi Thư viện riêng")
        } else {
            vault.insert(VaultRecord(sourceID: sourceID, itemID: item.id, title: item.title, kind: item.kind, symbol: item.symbol), at: 0)
            showHUD("Đã thêm vào Thư viện riêng")
        }
        persistSoon()
    }

    func itemsForSeries(_ seriesID: String, sourceID: SourceID) -> [CatalogItem] {
        guard let source = sources.first(where: { $0.id == sourceID }) else { return [] }
        return source.catalog.filter { $0.seriesID == seriesID }.sorted { ($0.episode ?? 0) < ($1.episode ?? 0) }
    }

    func item(sourceID: SourceID, itemID: String) -> CatalogItem? {
        sources.first { $0.id == sourceID }?.catalog.first { $0.id == itemID }
    }

    // MARK: - Sources, ETag Refresh, Local Bookmarks & Biometric Lock

    func importManifest(_ manifest: SourceManifest) {
        if let index = sources.firstIndex(where: { $0.id == manifest.id }) {
            var merged = manifest
            merged.passwordProtected = sources[index].passwordProtected || manifest.passwordProtected
            sources[index] = merged
        } else {
            sources.append(manifest)
        }
        persistSoon()
        showHUD("Đã nạp nguồn \(manifest.name)")

        // Hydrate any dynamic upstreams (Google Drive Public, REST, Scraper) in background
        if !manifest.upstreams.isEmpty {
            Task {
                let hydrated = await UpstreamRunner.hydrate(manifest)
                if hydrated.catalog.count > manifest.catalog.count,
                   let idx = sources.firstIndex(where: { $0.id == hydrated.id }) {
                    sources[idx] = hydrated
                    persistSoon()
                }
            }
        }
    }

    func importLocalFolder(_ folderURL: URL) {
        let accessed = folderURL.startAccessingSecurityScopedResource()
        if let bookmark = try? folderURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            let record = LocalFolderBookmark(
                id: UUID().uuidString,
                name: folderURL.lastPathComponent,
                bookmarkData: bookmark,
                addedAt: Date()
            )
            localBookmarks.removeAll { $0.name == record.name }
            localBookmarks.append(record)
        }
        Task {
            let manifest = await Task.detached(priority: .userInitiated) {
                LocalFolderScanner.scanFolder(folderURL)
            }.value
            if accessed {
                if let prev = activeScopedURLs[manifest.id.rawValue], prev != folderURL {
                    prev.stopAccessingSecurityScopedResource()
                }
                activeScopedURLs[manifest.id.rawValue] = folderURL
            }
            importManifest(manifest)
        }
    }

    func rescanLocalBookmarksAsync() {
        let bookmarks = localBookmarks
        guard !bookmarks.isEmpty else { return }
        Task {
            for bookmark in bookmarks {
                var stale = false
                guard let url = try? URL(resolvingBookmarkData: bookmark.bookmarkData, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                    continue
                }
                let accessed = url.startAccessingSecurityScopedResource()
                let manifest = await Task.detached(priority: .utility) {
                    LocalFolderScanner.scanFolder(url)
                }.value
                if accessed {
                    if let prev = activeScopedURLs[manifest.id.rawValue], prev != url {
                        prev.stopAccessingSecurityScopedResource()
                    }
                    activeScopedURLs[manifest.id.rawValue] = url
                }
                if let idx = sources.firstIndex(where: { $0.id == manifest.id }) {
                    var merged = manifest
                    merged.passwordProtected = sources[idx].passwordProtected
                    sources[idx] = merged
                } else {
                    sources.append(manifest)
                }
            }
        }
    }

    func refreshSourceETags(force: Bool = false) async {
        if didCheckETags && !force { return }
        didCheckETags = true
        let candidates = sources.filter { $0.updateURL != nil }
        guard !candidates.isEmpty else { return }
        activeBackgroundStatus = "Kiểm tra cập nhật nguồn (ETag)…"
        defer { activeBackgroundStatus = nil }

        var updatedCount = 0
        for source in candidates {
            if let fresh = await SourceAutoUpdater.checkForUpdate(source: source),
               let idx = sources.firstIndex(where: { $0.id == source.id }) {
                sources[idx] = fresh
                updatedCount += 1
            }
        }
        if updatedCount > 0 {
            persistSoon()
            showHUD("Đã cập nhật ngầm \(updatedCount) nguồn mới")
        }
    }

    func removeSource(_ id: SourceID) {
        if let scoped = activeScopedURLs.removeValue(forKey: id.rawValue) {
            scoped.stopAccessingSecurityScopedResource()
        }
        sources.removeAll { $0.id == id }
        unlocked.remove(id.rawValue)
        persistSoon()
    }

    func setPassword(_ password: String, sourceID: SourceID) {
        passwords[sourceID.rawValue] = SourcePasswordHasher.make(password: password)
        if let index = sources.firstIndex(where: { $0.id == sourceID }) {
            sources[index].passwordProtected = true
        }
        unlocked.remove(sourceID.rawValue)
        persistSoon()
    }

    func unlock(sourceID: SourceID, password: String) -> Bool {
        guard let stored = passwords[sourceID.rawValue] else {
            unlocked.insert(sourceID.rawValue)
            return true
        }
        let ok = SourcePasswordHasher.verify(password: password, stored: stored)
        if ok { unlocked.insert(sourceID.rawValue) }
        return ok
    }

    func unlockWithBiometrics(sourceID: SourceID) async -> Bool {
        let ok = await BiometricAuth.authenticate(reason: "Mở khóa nguồn riêng tư trong Meine")
        if ok {
            unlocked.insert(sourceID.rawValue)
            showHUD("Đã mở khóa bằng sinh trắc học")
        }
        return ok
    }

    func lock(_ sourceID: SourceID) {
        unlocked.remove(sourceID.rawValue)
    }

    // MARK: - Personal Vault Collections (Public JSON/QR & Private AES-GCM-256)

    func createCollection(
        title: String,
        kind: MediaKind,
        collectionKind: VaultCollectionKind,
        items: [MediaRef],
        childCollectionIDs: [String] = [],
        isPrivate: Bool
    ) {
        let col = VaultCollection(
            title: title,
            kind: kind,
            collectionKind: collectionKind,
            items: items,
            childCollectionIDs: childCollectionIDs,
            isPrivate: isPrivate
        )
        if isPrivate {
            guard ensureSealedPrivateCollectionsLoaded() else {
                showError("Không thể giải mã Kho Riêng Tư hiện có để lưu thêm danh sách mới.")
                return
            }
            privateCollections.insert(col, at: 0)
            privateVaultUnlocked = true
        } else {
            publicCollections.insert(col, at: 0)
        }
        persistSoon()
        showHUD(isPrivate ? "Đã mã hóa AES-256 danh sách riêng tư" : "Đã tạo danh sách công khai")
    }

    func deleteCollection(_ col: VaultCollection) {
        if col.isPrivate {
            guard ensureSealedPrivateCollectionsLoaded() else { return }
            privateCollections.removeAll { $0.id == col.id }
        } else {
            publicCollections.removeAll { $0.id == col.id }
        }
        persistSoon()
    }

    func unlockPrivateVault(pin: String?) async -> Bool {
        if let pin, let hash = privateVaultPINHash {
            let ok = SourcePasswordHasher.verify(password: pin, stored: hash)
            if ok {
                _ = ensureSealedPrivateCollectionsLoaded()
                privateVaultUnlocked = true
                showHUD("Đã mở khóa Kho Riêng Tư")
            }
            return ok
        }
        guard BiometricAuth.isAvailable else {
            return false
        }
        let ok = await BiometricAuth.authenticate(reason: "Mở khóa Danh sách & Album Riêng tư trong Meine")
        if ok {
            _ = ensureSealedPrivateCollectionsLoaded()
            privateVaultUnlocked = true
            showHUD("Đã mở khóa Kho Riêng Tư")
        }
        return ok
    }

    func setPrivateVaultPIN(_ pin: String) {
        _ = ensureSealedPrivateCollectionsLoaded()
        privateVaultPINHash = SourcePasswordHasher.make(password: pin)
        privateVaultUnlocked = true
        persistSoon()
        showHUD("Đã thiết lập mã PIN Kho Riêng Tư")
    }

    func lockPrivateVault() {
        privateVaultUnlocked = false
    }

    func exportPublicPlaylistJSON(_ collection: VaultCollection) -> String? {
        let nested = collection.childCollectionIDs.compactMap { cid -> MeinePlaylistDocument? in
            guard let child = publicCollections.first(where: { $0.id == cid }) else { return nil }
            return MeinePlaylistDocument(title: child.title, kind: child.kind, collectionKind: child.collectionKind, items: child.items)
        }
        let doc = MeinePlaylistDocument(
            title: collection.title,
            kind: collection.kind,
            collectionKind: collection.collectionKind,
            items: collection.items,
            nestedPlaylists: nested.isEmpty ? nil : nested
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(doc) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func importPublicPlaylistPayload(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let data: Data?
        if trimmed.hasPrefix("{") {
            data = trimmed.data(using: .utf8)
        } else {
            data = Data(base64Encoded: trimmed)
        }
        guard let data, let doc = try? JSONDecoder().decode(MeinePlaylistDocument.self, from: data) else {
            return false
        }
        var childIDs: [String] = []
        if let nested = doc.nestedPlaylists {
            for sub in nested {
                let col = VaultCollection(
                    title: sub.title,
                    kind: sub.kind,
                    collectionKind: sub.collectionKind ?? .playlist,
                    items: sub.items,
                    isPrivate: false
                )
                publicCollections.insert(col, at: 0)
                childIDs.append(col.id)
            }
        }
        let main = VaultCollection(
            title: doc.title,
            kind: doc.kind,
            collectionKind: doc.collectionKind ?? (doc.kind == .novel ? .readingList : .playlist),
            items: doc.items,
            childCollectionIDs: childIDs,
            isPrivate: false
        )
        publicCollections.insert(main, at: 0)
        persistSoon()
        showHUD("Đã nạp danh sách \(doc.title)")
        return true
    }

    // MARK: - Search

    func search(_ query: String) -> [(SourceID, CatalogItem)] {
        let needle = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
        guard !needle.isEmpty else { return [] }
        var rows: [(SourceID, CatalogItem)] = []
        for source in visibleSources {
            for item in source.catalog {
                let hay = "\(item.title) \(item.subtitle) \(item.artist ?? "") \(item.tags.joined(separator: " "))"
                    .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
                if hay.contains(needle) { rows.append((source.id, item)) }
            }
        }
        return rows
    }

    func applyAIConfig() {
        let config = aiConfig
        Task { await AIGatewayClient.shared.setConfig(config) }
        if let data = try? JSONEncoder().encode(aiConfig) {
            KeychainStore.set(data, account: "ai.gateway")
        }
    }

    // MARK: - Persistence & Encrypted Private Vault

    func loadPersisted() {
        guard !didLoad else { return }
        didLoad = true

        let dir = supportDir()
        if let data = try? Data(contentsOf: dir.appendingPathComponent("library.json")),
           let blob = try? JSONDecoder().decode(LibraryBlob.self, from: data) {
            if !blob.sources.isEmpty {
                sources = blob.sources
                // Keep bundled sample upgraded to v2 if user only has v1 demo
                if let demoIdx = sources.firstIndex(where: { $0.id.rawValue == "meine.demo" && $0.version == "1.0" }) {
                    sources[demoIdx] = SampleCatalog.bundledManifest()
                }
            }
            progressByKey = Dictionary(uniqueKeysWithValues: blob.progress.map { (progressKey($0.ref), $0) })
            vault = blob.vault
            publicCollections = blob.publicCollections ?? []
            contexts = Dictionary(uniqueKeysWithValues: blob.contexts.map { ($0.storyID, $0) })
            translatedChapters = blob.translatedChapters ?? [:]
            translatedChapterIDs = Set(blob.translatedChapterIDs ?? [])
            pendingBackgroundTranslations = blob.pendingBackgroundTranslations ?? []
            if !blob.presets.isEmpty { presets = blob.presets }
            phoneticRules = blob.phoneticRules ?? []
            customFonts = blob.customFonts ?? []
            theme.background = blob.background
            if let fName = blob.customFontName { theme.customFontName = fName }
            if let lName = blob.lyricFontName { theme.lyricFontName = lName }
            cacheQuotaGB = blob.cacheQuotaGB
            allowBackgroundTranslate = blob.allowBackgroundTranslate
        }

        CustomFontManager.registerAllSaved(customFonts)
        Task { await LRUDiskCache.shared.setQuota(gigabytes: cacheQuotaGB) }

        if let data = KeychainStore.get(account: "ai.gateway"),
           let config = try? JSONDecoder().decode(AIGatewayConfig.self, from: data) {
            aiConfig = config
            Task { await AIGatewayClient.shared.setConfig(config) }
        }
        if let data = KeychainStore.get(account: "source.passwords"),
           let map = try? JSONDecoder().decode([String: PasswordHash].self, from: data) {
            passwords = map
        }
        if let data = KeychainStore.get(account: "vault.pin"),
           let hash = try? JSONDecoder().decode(PasswordHash.self, from: data) {
            privateVaultPINHash = hash
        }
        if let data = KeychainStore.get(account: "local.bookmarks"),
           let saved = try? JSONDecoder().decode([LocalFolderBookmark].self, from: data) {
            localBookmarks = saved
            rescanLocalBookmarksAsync()
        }

        BackgroundTranslateScheduler.resumeHandler = { [weak self] in
            guard let self else { return true }
            return await self.runBackgroundTranslationQueue()
        }
    }

    /// Loads `private_vault.sealed` at most once per launch. Never overwrites an existing sealed file if unreadable.
    @discardableResult
    private func ensureSealedPrivateCollectionsLoaded() -> Bool {
        if privateVaultLoaded { return true }
        let sealedURL = supportDir().appendingPathComponent("private_vault.sealed")
        if !FileManager.default.fileExists(atPath: sealedURL.path) {
            privateVaultLoaded = true
            return true
        }
        guard let sealed = try? Data(contentsOf: sealedURL),
              let plain = try? VaultCrypto.open(combined: sealed, key: VaultCrypto.devicePrivateVaultKey()),
              let decoded = try? JSONDecoder().decode([VaultCollection].self, from: plain) else {
            return false
        }
        privateCollections = decoded
        privateVaultLoaded = true
        return true
    }

    func persistSoon() {
        let blob = LibraryBlob(
            sources: sources,
            progress: Array(progressByKey.values),
            vault: vault,
            publicCollections: publicCollections,
            contexts: Array(contexts.values),
            translatedChapters: translatedChapters,
            translatedChapterIDs: Array(translatedChapterIDs),
            pendingBackgroundTranslations: pendingBackgroundTranslations,
            presets: presets,
            phoneticRules: phoneticRules,
            customFonts: customFonts,
            background: theme.background,
            customFontName: theme.customFontName,
            lyricFontName: theme.lyricFontName,
            cacheQuotaGB: cacheQuotaGB,
            allowBackgroundTranslate: allowBackgroundTranslate
        )
        let dir = supportDir()
        if let data = try? JSONEncoder().encode(blob) {
            try? data.write(to: dir.appendingPathComponent("library.json"), options: .atomic)
        }
        if privateVaultLoaded {
            if let plain = try? JSONEncoder().encode(privateCollections),
               let sealed = try? VaultCrypto.seal(plaintext: plain, key: VaultCrypto.devicePrivateVaultKey()) {
                try? sealed.write(to: dir.appendingPathComponent("private_vault.sealed"), options: .atomic)
            }
        }
        if let data = try? JSONEncoder().encode(passwords) {
            KeychainStore.set(data, account: "source.passwords")
        }
        if let hash = privateVaultPINHash, let data = try? JSONEncoder().encode(hash) {
            KeychainStore.set(data, account: "vault.pin")
        }
        if let data = try? JSONEncoder().encode(localBookmarks) {
            KeychainStore.set(data, account: "local.bookmarks")
        }
    }

    func makeBackup(pin: String) throws -> Data {
        _ = ensureSealedPrivateCollectionsLoaded()
        let payload = MeineBackupPayload(
            schema: BackupCodec.schema,
            sources: sources,
            progress: Array(progressByKey.values),
            contexts: Array(contexts.values),
            themeHex: theme.background.baseHex,
            saturation: theme.background.saturation,
            brightness: theme.background.brightness,
            includeSecrets: includeSecretsInBackup,
            apiKeyNote: includeSecretsInBackup ? aiConfig.apiKey : "",
            vault: vault,
            collections: publicCollections + privateCollections,
            phoneticRules: phoneticRules
        )
        return try BackupCodec.export(payload: payload, pin: pin)
    }

    func restoreBackup(_ data: Data, pin: String, merge: Bool) throws {
        let payload = try BackupCodec.restore(data: data, pin: pin)
        if merge {
            _ = ensureSealedPrivateCollectionsLoaded()
            for source in payload.sources { importManifest(source) }
            for snapshot in payload.progress { progressByKey[progressKey(snapshot.ref)] = snapshot }
            if let v = payload.vault {
                for rec in v where !vault.contains(where: { $0.id == rec.id }) { vault.append(rec) }
            }
            if let cols = payload.collections {
                for c in cols {
                    if c.isPrivate {
                        if !privateCollections.contains(where: { $0.id == c.id }) { privateCollections.append(c) }
                    } else if !publicCollections.contains(where: { $0.id == c.id }) {
                        publicCollections.append(c)
                    }
                }
            }
        } else {
            sources = payload.sources
            progressByKey = Dictionary(uniqueKeysWithValues: payload.progress.map { (progressKey($0.ref), $0) })
            contexts = Dictionary(uniqueKeysWithValues: payload.contexts.map { ($0.storyID, $0) })
            vault = payload.vault ?? []
            publicCollections = (payload.collections ?? []).filter { !$0.isPrivate }
            privateCollections = (payload.collections ?? []).filter { $0.isPrivate }
            privateVaultLoaded = true
        }
        if let rules = payload.phoneticRules { phoneticRules = rules }
        theme.background = HSBColor(baseHex: payload.themeHex, saturation: payload.saturation, brightness: payload.brightness)
        if payload.includeSecrets, !payload.apiKeyNote.isEmpty {
            aiConfig.apiKey = payload.apiKeyNote
            applyAIConfig()
        }
        persistSoon()
    }

    private func supportDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

struct LibraryBlob: Codable {
    var sources: [SourceManifest]
    var progress: [ProgressSnapshot]
    var vault: [VaultRecord]
    var publicCollections: [VaultCollection]?
    var contexts: [StoryAIContext]
    var translatedChapters: [String: String]?
    var translatedChapterIDs: [String]?
    var pendingBackgroundTranslations: [PendingTranslationJob]?
    var presets: [AIPresetTemplate]
    var phoneticRules: [PhoneticRule]?
    var customFonts: [CustomFontRecord]?
    var background: HSBColor
    var customFontName: String?
    var lyricFontName: String?
    var cacheQuotaGB: Double
    var allowBackgroundTranslate: Bool
}

@MainActor
final class AudioSessionCoordinator: AudioSessionCoordinating {
    static let shared = AudioSessionCoordinator()
    private(set) var policy: AudioSessionPolicy = .music

    func request(_ policy: AudioSessionPolicy) async {
        self.policy = policy
        NotificationCenter.default.post(
            name: Notification.Name("meine.audio.policy"),
            object: nil,
            userInfo: ["policy": Self.token(policy)]
        )
    }

    static func token(_ policy: AudioSessionPolicy) -> String {
        switch policy {
        case .videoExclusive: return "videoExclusive"
        case .music: return "music"
        case .ttsSolo: return "ttsSolo"
        case .ttsDuckedMusic: return "ttsDuckedMusic"
        }
    }
}
