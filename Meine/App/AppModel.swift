import AVFoundation
import AVKit
import Foundation
import MediaPlayer
import Combine
import SwiftUI
import UIKit
import WidgetKit

struct SleepTimerState: Equatable {
    var deadline: Date?
    var endOfTrack: Bool
    var fadeStarted: Date?
}

struct VaultRecord: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(sourceID.rawValue)/\(itemID)" }
    var sourceID: SourceID
    var itemID: String
    var title: String
    var kind: MediaKind
    var symbol: String
    var seriesID: String? = nil
    var workDetailURL: String? = nil

    init(
        sourceID: SourceID,
        itemID: String,
        title: String,
        kind: MediaKind,
        symbol: String,
        seriesID: String? = nil,
        workDetailURL: String? = nil
    ) {
        self.sourceID = sourceID
        self.itemID = itemID
        self.title = title
        self.kind = kind
        self.symbol = symbol
        self.seriesID = seriesID
        self.workDetailURL = workDetailURL
    }

    private enum CodingKeys: String, CodingKey {
        case sourceID, itemID, title, kind, symbol, seriesID, workDetailURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceID = try c.decode(SourceID.self, forKey: .sourceID)
        itemID = try c.decode(String.self, forKey: .itemID)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(MediaKind.self, forKey: .kind)
        symbol = try c.decode(String.self, forKey: .symbol)
        seriesID = try c.decodeIfPresent(String.self, forKey: .seriesID)
        workDetailURL = try c.decodeIfPresent(String.self, forKey: .workDetailURL)
    }
}

struct AIPresetTemplate: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var symbol: String
    var summary: String
    var genrePrompt: String
    var pronounRules: String
    var customPrompt: String
    var negative: [String]

    init(
        id: String,
        name: String,
        symbol: String = "sparkles",
        summary: String = "",
        genrePrompt: String,
        pronounRules: String = "",
        customPrompt: String,
        negative: [String]
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.summary = summary
        self.genrePrompt = genrePrompt
        self.pronounRules = pronounRules
        self.customPrompt = customPrompt
        self.negative = negative
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, symbol, summary, genrePrompt, pronounRules, customPrompt, negative
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? "sparkles"
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        genrePrompt = try c.decodeIfPresent(String.self, forKey: .genrePrompt) ?? ""
        pronounRules = try c.decodeIfPresent(String.self, forKey: .pronounRules) ?? ""
        customPrompt = try c.decodeIfPresent(String.self, forKey: .customPrompt) ?? ""
        negative = try c.decodeIfPresent([String].self, forKey: .negative) ?? []
    }

    static func defaultLibrary() -> [AIPresetTemplate] {
        NovelGenreLibrary.all.map { g in
            AIPresetTemplate(
                id: g.id,
                name: g.name,
                symbol: g.symbol,
                summary: g.summary,
                genrePrompt: g.genrePrompt,
                pronounRules: g.pronounRules,
                customPrompt: g.customPrompt,
                negative: g.negative
            )
        }
    }
}

struct SourceBrowseState: Sendable {
    var sort: SourceBrowseSort = .popular
    var selectedGenre: SourceGenre? = nil
    var selectedGenres: [SourceGenre] = []
    var genreMatchAll: Bool = true
    var genres: [SourceGenre] = []
    var items: [CatalogItem] = []
    var works: [CatalogWork] = []
    var currentPage: Int = 1
    var hasNextPage: Bool = false
    var isLoading: Bool = false
    var isStreamingPartial: Bool = false
    var isLoadingGenres: Bool = false
    var errorMessage: String? = nil
}

@MainActor
final class AppModel: ObservableObject {
    @Published var theme = ThemeStore()
    @Published var sources: [SourceManifest] = [] {
        didSet { refreshActiveCanvasSourceDesign() }
    }
    @Published var progressByKey: [String: ProgressSnapshot] = [:]
    private var recentSnapshotsCache: [ProgressSnapshot]? = nil
    var sortedRecentSnapshots: [ProgressSnapshot] {
        if let recentSnapshotsCache { return recentSnapshotsCache }
        let sorted = progressByKey.values.sorted { $0.updatedAt > $1.updatedAt }
        recentSnapshotsCache = sorted
        return sorted
    }
    @Published var vault: [VaultRecord] = []
    @Published var publicCollections: [VaultCollection] = []
    @Published var privateCollections: [VaultCollection] = []
    @Published var privateVaultUnlocked = false
    @Published var privateVaultPINHash: PasswordHash? = nil

    @Published var contexts: [String: StoryAIContext] = [:]
    @Published var translatedChapters: [String: String] = [:]
    @Published var translatedChapterIDs: Set<String> = []
    @Published var pendingBackgroundTranslations: [PendingTranslationJob] = []
    @Published var presets: [AIPresetTemplate] = []
    @Published var phoneticRules: [PhoneticRule] = []
    @Published var customFonts: [CustomFontRecord] = []
    @Published var mangaTranslationSettings = MangaTranslationSettings()
    @Published var cinemaDefaults = CinemaPlayerDefaults()
    @Published var mangaReaderDefaults = MangaReaderDefaults()
    @Published var novelReaderDefaults = NovelReaderDefaults()
    @Published var shortsDefaults = ShortsPlayerDefaults()
    @Published var localBookmarks: [LocalFolderBookmark] = []
    @Published var linkedStorageProfiles: [LinkedStorageProfile] = [] {
        didSet { syncShareExtensionTargets() }
    }
    @Published var activeLinkedStorageID: String? = nil
    @Published var pendingMagnetURL: String? = nil
    @Published var pendingVaultTabRequest: String? = nil
    @Published var pendingVaultTransientRoute: Route? = nil
    static let cloudTransientSourceID = SourceID(rawValue: "cloud.vault.transient")
    @Published var dismissedDocumentsSubpaths: Set<String> = []
    @Published var browseStates: [String: SourceBrowseState] = [:]
    @Published var sourceRuntimeByID: [String: SourceRuntimeRecord] = [:] {
        didSet { refreshActiveCanvasSourceDesign() }
    }

    var activeLinkedStorageProfile: LinkedStorageProfile? {
        guard let id = activeLinkedStorageID else { return nil }
        return linkedStorageProfiles.first(where: { $0.id == id })
    }

    /// Opens a file directly from Cloud Vault Browser or PikPak instant torrent-to-stream without polluting user sources.
    func openTransientCloudItem(_ item: CatalogItem, titlePrefix: String) {
        let sid = Self.cloudTransientSourceID
        transientSearchItems["\(sid.rawValue)::\(item.id)"] = item
        switch item.kind {
        case .cinema, .shortFilm, .shorts:
            cinemaSession.presentFullscreen(sourceID: sid, item: item)
        case .music:
            activeAudioSourceID = sid
            activeAudioItem = item
            activeAudioQueueEntries = [AudioQueueEntry(sourceID: sid, item: item)]
            activeAudioQueue = [item]
            activeAudioQueueIndex = 0
            presentMiniPlayer = true
        case .manga, .novel:
            pendingVaultTransientRoute = .item(sid.rawValue, item.id)
        }
    }

    @Published var passwords: [String: PasswordHash] = [:]
    @Published var unlocked: Set<String> = [] {
        didSet { refreshActiveCanvasSourceDesign() }
    }
    @Published var sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
    @Published var cacheQuotaGB: Double = 2
    @Published var allowBackgroundTranslate = false
    @Published var hudMessage: String? = nil
    @Published var persistentErrorBanner: String? = nil
    @Published var activeBackgroundStatus: String? = nil
    @Published var pendingClipboard: SourceManifest? = nil
    @Published var activeDownloadPickerTarget: WorkDownloadPickerTarget? = nil
    /// Cross-modal trigger (e.g., from Reverse Image Search "Tìm trong Meine") to switch to Home and expand live search.
    @Published var pendingCrossSourceSearch: String? = nil
    @Published var aiConfig = AIGatewayConfig.empty
    @Published var aiProviders: [AIProviderInstance] = []
    @Published var activeAIProviderID: String? = nil
    @Published var activeTTSProviderID: String? = nil
    @Published var includeSecretsInBackup = false

    private var isRestoringPersistence = false
    @Published var showNSFWContent: Bool = false {
        didSet {
            guard !isRestoringPersistence, oldValue != showNSFWContent else { return }
            invalidateAllCatalogViewsForNSFWChange()
            persistSoon()
        }
    }
    @Published var customMergeGroups: [CustomSourceMergeGroup] = []
    @Published var activeMergeGroupID: String? = nil
    @Published var mergedUpstreamIDsBySource: [String: [String]] = [:]
    @Published var customSubPageMergePresets: [SourceSubPageMergePreset] = []
    @Published var torrServerConfig = TorrServerConfig() {
        didSet {
            guard !isRestoringPersistence, oldValue != torrServerConfig else { return }
            persistSoon()
        }
    }
    @Published var favoriteLiveChannelIDs: Set<String> = []
    @Published var offlineTTSVoiceID: String = ""

    func saveTorrServerPassword(_ password: String) {
        TorrServerEngine.savePassword(password)
    }

    func loadTorrServerPassword() -> String {
        TorrServerEngine.loadSavedPassword() ?? ""
    }

    // Isolated per-source workspace vs user-opted Merged Hub with fixed templates
    static let activeHomeSourceDefaultsKey = "meine.activeHomeSourceID"
    @Published var activeHomeSourceID: String? = nil {
        didSet { refreshActiveCanvasSourceDesign() }
    }
    @Published var isMergedHome = false {
        didSet { refreshActiveCanvasSourceDesign() }
    }
    @Published var mergedTemplate: MergedHomeTemplate = .shelf
    @Published var mergedSourceIDs: Set<String> = []
    @Published var activeUpstreamIDsBySource: [String: [String]] = [:]
    @Published var savedMihonRepos: [SavedMihonRepo] = []
    @Published var pendingMihonRepoURL: String? = nil
    private var hydratedUpstreamKeys: Set<String> = []
    private var failedBrowseUpstreamsBySource: [String: Set<String>] = [:]
    @Published private(set) var autoFailoverGeneration: Int = 0
    private static let rootTabOrderKey = "meine.ui.rootTabOrder.v1"
    private static let hiddenRootTabsKey = "meine.ui.hiddenRootTabs.v1"
    private static let rememberLastTabKey = "meine.ui.rememberLastTab.v1"
    private static let lastOpenedTabKey = "meine.ui.lastOpenedTab.v1"
    private static let cinemaSeriesSpeedKey = "meine.cinema.seriesSpeed.v1"
    private static let cinemaSeriesSubtitleKey = "meine.cinema.seriesSubtitle.v1"
    private static let cinemaItemSubOffsetKey = "meine.cinema.itemSubOffset.v1"
    private static let audioVizPresetKey = "meine.audio.visualizerPreset.v1"
    private static let audioVizPaletteKey = "meine.audio.visualizerPalette.v1"

    @Published var rootTabOrder: [MeineRootTab] = MeineRootTab.defaultOrder {
        didSet {
            let raw = rootTabOrder.map(\.rawValue)
            UserDefaults.standard.set(raw, forKey: Self.rootTabOrderKey)
        }
    }
    @Published var hiddenRootTabs: Set<MeineRootTab> = [] {
        didSet {
            let safe = hiddenRootTabs.filter(\.canBeHidden)
            if safe != hiddenRootTabs {
                hiddenRootTabs = safe
                return
            }
            UserDefaults.standard.set(safe.map(\.rawValue), forKey: Self.hiddenRootTabsKey)
        }
    }
    @Published var rememberLastOpenedTab: Bool = true {
        didSet {
            UserDefaults.standard.set(rememberLastOpenedTab, forKey: Self.rememberLastTabKey)
        }
    }
    var orderedVisibleRootTabs: [MeineRootTab] {
        var seen = Set<MeineRootTab>()
        var result: [MeineRootTab] = []
        for t in rootTabOrder where !hiddenRootTabs.contains(t) && !seen.contains(t) {
            seen.insert(t)
            result.append(t)
        }
        for t in MeineRootTab.defaultOrder where !hiddenRootTabs.contains(t) && !seen.contains(t) {
            seen.insert(t)
            result.append(t)
        }
        if !result.contains(.settings) { result.append(.settings) }
        if !result.contains(.home) { result.insert(.home, at: 0) }
        return result
    }

    @Published var activeRootTab: Int = 0 {
        didSet {
            refreshActiveCanvasSourceDesign()
            if rememberLastOpenedTab {
                UserDefaults.standard.set(activeRootTab, forKey: Self.lastOpenedTabKey)
            }
        }
    }
    @Published var audioVisualizerPresetRaw: String = UserDefaults.standard.string(forKey: "meine.audio.visualizerPreset.v1") ?? "audioTunnel" {
        didSet { UserDefaults.standard.set(audioVisualizerPresetRaw, forKey: Self.audioVizPresetKey) }
    }
    @Published var audioVisualizerPaletteRaw: String = UserDefaults.standard.string(forKey: "meine.audio.visualizerPalette.v1") ?? "neonCyber" {
        didSet { UserDefaults.standard.set(audioVisualizerPaletteRaw, forKey: Self.audioVizPaletteKey) }
    }

    struct ShareUploadDeletePrompt: Identifiable, Hashable, Sendable {
        let id = UUID()
        var fileName: String
        var serverName: String
        var localPathsToDelete: [String]
    }
    @Published var pendingShareUploadDeletePrompt: ShareUploadDeletePrompt? = nil
    private var isRunningBackgroundTranslations: Bool = false
    private var memoryWarningObserverToken: NSObjectProtocol? = nil

    func savedPlaybackRate(forSeriesKey key: String) -> Float? {
        guard cinemaDefaults.rememberPerSeriesPlaybackSpeed, !key.isEmpty else { return nil }
        let dict = UserDefaults.standard.dictionary(forKey: Self.cinemaSeriesSpeedKey) as? [String: Double]
        guard let v = dict?[key], v >= 0.25, v <= 4.0 else { return nil }
        return Float(v)
    }

    func savePlaybackRate(_ rate: Float, forSeriesKey key: String) {
        guard cinemaDefaults.rememberPerSeriesPlaybackSpeed, !key.isEmpty else { return }
        var dict = (UserDefaults.standard.dictionary(forKey: Self.cinemaSeriesSpeedKey) as? [String: Double]) ?? [:]
        dict[key] = Double(min(max(rate, 0.25), 4.0))
        if dict.count > 200 {
            let trimmed = Dictionary(uniqueKeysWithValues: Array(dict.suffix(150)))
            dict = trimmed
        }
        UserDefaults.standard.set(dict, forKey: Self.cinemaSeriesSpeedKey)
    }

    func savedSubtitlePreference(forSeriesKey key: String) -> String? {
        guard cinemaDefaults.rememberSubtitleSelection, !key.isEmpty else { return nil }
        let dict = UserDefaults.standard.dictionary(forKey: Self.cinemaSeriesSubtitleKey) as? [String: String]
        return dict?[key]
    }

    func saveSubtitlePreference(_ identifier: String, forSeriesKey key: String) {
        guard cinemaDefaults.rememberSubtitleSelection, !key.isEmpty else { return }
        var dict = (UserDefaults.standard.dictionary(forKey: Self.cinemaSeriesSubtitleKey) as? [String: String]) ?? [:]
        dict[key] = identifier
        if dict.count > 200 {
            dict = Dictionary(uniqueKeysWithValues: Array(dict.suffix(150)))
        }
        UserDefaults.standard.set(dict, forKey: Self.cinemaSeriesSubtitleKey)
    }

    func savedSubtitleDelay(forItemKey key: String) -> Double? {
        guard !key.isEmpty else { return nil }
        let dict = UserDefaults.standard.dictionary(forKey: Self.cinemaItemSubOffsetKey) as? [String: Double]
        return dict?[key]
    }

    func saveSubtitleDelay(_ offset: Double, forItemKey key: String) {
        guard !key.isEmpty else { return }
        var dict = (UserDefaults.standard.dictionary(forKey: Self.cinemaItemSubOffsetKey) as? [String: Double]) ?? [:]
        if abs(offset) < 0.01 {
            dict.removeValue(forKey: key)
        } else {
            dict[key] = min(max(offset, -30.0), 30.0)
        }
        if dict.count > 300 {
            dict = Dictionary(uniqueKeysWithValues: Array(dict.suffix(200)))
        }
        UserDefaults.standard.set(dict, forKey: Self.cinemaItemSubOffsetKey)
    }

    private func restoreTabMenuPreferences() {
        if let rawOrder = UserDefaults.standard.stringArray(forKey: Self.rootTabOrderKey) {
            let mapped = rawOrder.compactMap(MeineRootTab.init(rawValue:))
            if !mapped.isEmpty {
                var dedup: [MeineRootTab] = []
                for t in mapped where !dedup.contains(t) { dedup.append(t) }
                for t in MeineRootTab.defaultOrder where !dedup.contains(t) { dedup.append(t) }
                rootTabOrder = dedup
            }
        }
        if let rawHidden = UserDefaults.standard.stringArray(forKey: Self.hiddenRootTabsKey) {
            hiddenRootTabs = Set(rawHidden.compactMap(MeineRootTab.init(rawValue:)).filter(\.canBeHidden))
        }
        if UserDefaults.standard.object(forKey: Self.rememberLastTabKey) != nil {
            rememberLastOpenedTab = UserDefaults.standard.bool(forKey: Self.rememberLastTabKey)
        }
        if rememberLastOpenedTab,
           UserDefaults.standard.object(forKey: Self.lastOpenedTabKey) != nil {
            let savedTag = UserDefaults.standard.integer(forKey: Self.lastOpenedTabKey)
            let savedTab = MeineRootTab.fromLegacyTag(savedTag)
            if orderedVisibleRootTabs.contains(savedTab) {
                activeRootTab = savedTab.legacyTag
            }
        }
    }

    func syncShareExtensionTargets() {
        let options = linkedStorageProfiles.map { profile in
            MeineShareServerOption(
                id: profile.id,
                name: profile.name,
                kindLabel: profile.kind.shortTitle,
                remoteFolder: profile.remoteBasePath
            )
        }
        MeineShareHandoffBridge.saveServerOptions(options)
    }

    func drainShareExtensionInbox() {
        let pending = MeineShareHandoffBridge.drainPendingItems()
        guard !pending.isEmpty else { return }
        for item in pending {
            if let sharedURLStr = item.sharedURLString, let sharedURL = URL(string: sharedURLStr) {
                handleIncomingExternalURL(sharedURL)
                continue
            }
            guard let stagedURL = MeineShareHandoffBridge.stagedFileURL(for: item),
                  FileManager.default.fileExists(atPath: stagedURL.path) else {
                continue
            }
            switch item.destinationKind {
            case .linkedServer:
                guard let profileID = item.targetProfileID,
                      let profile = linkedStorageProfiles.first(where: { $0.id == profileID }) else {
                    importStagedShareFileLocally(stagedURL, fileName: item.originalFileName, intoDownloads: false)
                    MeineShareHandoffBridge.cleanupStagedItem(item)
                    continue
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.showHUD("Đang đẩy \(item.originalFileName) lên \(profile.name)…")
                    let secret = LinkedStorageVault.load(for: profile.id) ?? LinkedStorageSecret()
                    let folder = item.targetRemoteFolder.flatMap { $0.isEmpty ? nil : $0 } ?? profile.remoteBasePath
                    let trimmedFolder = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    let relPath = trimmedFolder.isEmpty ? item.originalFileName : "\(trimmedFolder)/\(item.originalFileName)"
                    do {
                        _ = try await CloudStorageRouter.shared.upload(
                            localFileURL: stagedURL,
                            relativePath: relPath,
                            profile: profile,
                            secret: secret
                        )
                        self.showHUD("Đã tải lên \(profile.name): \(item.originalFileName)")
                        if item.askDeleteLocalAfterUpload {
                            var deletable: [String] = [stagedURL.path]
                            if let origStr = item.originalSourceURLString,
                               let origURL = URL(string: origStr),
                               origURL.isFileURL,
                               FileManager.default.isDeletableFile(atPath: origURL.path) {
                                deletable.append(origURL.path)
                            }
                            self.pendingShareUploadDeletePrompt = ShareUploadDeletePrompt(
                                fileName: item.originalFileName,
                                serverName: profile.name,
                                localPathsToDelete: deletable
                            )
                        } else {
                            MeineShareHandoffBridge.cleanupStagedItem(item)
                        }
                    } catch {
                        self.showError("Tải lên \(profile.name) thất bại: \(error.localizedDescription)")
                        self.importStagedShareFileLocally(stagedURL, fileName: item.originalFileName, intoDownloads: true)
                        MeineShareHandoffBridge.cleanupStagedItem(item)
                    }
                }
            case .downloads:
                importStagedShareFileLocally(stagedURL, fileName: item.originalFileName, intoDownloads: true)
                MeineShareHandoffBridge.cleanupStagedItem(item)
            case .localLibrary:
                importStagedShareFileLocally(stagedURL, fileName: item.originalFileName, intoDownloads: false)
                MeineShareHandoffBridge.cleanupStagedItem(item)
            }
        }
    }

    private func importStagedShareFileLocally(_ stagedURL: URL, fileName: String, intoDownloads: Bool) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folderName = intoDownloads ? "MeineDownloads" : "Thư viện Meine"
        let destDir = docs.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        let destURL = destDir.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            try? FileManager.default.removeItem(at: destURL)
        }
        if (try? FileManager.default.copyItem(at: stagedURL, to: destURL)) != nil {
            handleIncomingExternalURL(destURL)
            showHUD("Đã nhận từ Share: \(fileName)")
        }
    }

    @Published var presentedDetailSourceID: SourceID? = nil {
        didSet { refreshActiveCanvasSourceDesign() }
    }
    let cinemaSession = CinemaSessionManager()

    /// Cached active source design updated ONLY when its resolved value actually changes,
    /// preventing background catalog hydration / `sources` mutations from invalidating the root canvas & colorScheme!
    @Published private(set) var cachedActiveCanvasSourceDesign: SourceDesignTheme? = nil

    private func computeActiveCanvasSourceDesign() -> SourceDesignTheme? {
        if let detailID = presentedDetailSourceID,
           let src = source(byID: detailID) {
            return src.design
        }
        guard activeRootTab == 0, !isMergedHome else { return nil }
        return selectedHomeSource?.design
    }

    private func refreshActiveCanvasSourceDesign() {
        let next = computeActiveCanvasSourceDesign()
        if next != cachedActiveCanvasSourceDesign {
            cachedActiveCanvasSourceDesign = next
        }
    }

    func saveMihonRepo(name: String, repoURL: String, shortName: String = "EXT") {
        let normalized = MihonRepoParser.normalizedRepoURLString(from: repoURL)
        guard !normalized.isEmpty else { return }
        let lowerNorm = normalized.lowercased()
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = cleanName.isEmpty ? (URL(string: normalized)?.host ?? "Kho tiện ích") : cleanName
        if let idx = savedMihonRepos.firstIndex(where: { $0.repoURL.lowercased() == lowerNorm }) {
            if savedMihonRepos[idx].id != SavedMihonRepo.officialKeiyoushi.id && !cleanName.isEmpty {
                savedMihonRepos[idx].name = resolvedName
            }
            if !shortName.isEmpty {
                savedMihonRepos[idx].shortName = shortName
            }
        } else {
            let repoID = "repo.\(StableHash.sha256Hex(of: lowerNorm).prefix(10))"
            savedMihonRepos.append(SavedMihonRepo(
                id: repoID,
                name: resolvedName,
                repoURL: normalized,
                shortName: shortName.isEmpty ? "EXT" : shortName,
                addedAt: Date()
            ))
        }
        persistSoon()
    }

    func removeMihonRepo(id: String) {
        savedMihonRepos.removeAll { $0.id == id }
        persistSoon()
    }

    /// Dedicated isolated bundle ID for Hentai-Park 18+ sources so they NEVER merge into Keiyoushi or safe SFW sources.
    nonisolated static let defaultHentaiParkBundleID = SourceID(rawValue: "hentaipark.meine.bundle")
    nonisolated static let defaultVaxNovelBundleID = SourceID(rawValue: "vax.meine.novel")
    nonisolated static let defaultVaxMovieBundleID = SourceID(rawValue: "vax.meine.movie")
    nonisolated static let defaultVaxAnimeBundleID = SourceID(rawValue: "vax.meine.anime")
    nonisolated static let defaultVaxShortBundleID = SourceID(rawValue: "vax.meine.short")
    nonisolated static let defaultVaxTVBundleID = SourceID(rawValue: "vax.meine.tv")
    nonisolated static let defaultVaxVideoClipsBundleID = SourceID(rawValue: "vax.meine.video_clips")
    nonisolated static let defaultMeineMusicBundleID = SourceID(rawValue: "meine.music.bundle")
    nonisolated static let defaultMeineAudioBundleID = SourceID(rawValue: "meine.audio.bundle")

    private static let preferredMusicQualityDefaultsKey = "meine.audio.preferredQuality.v1"
    @Published var preferredMusicQuality: MeineMusicQuality = MeineMusicQuality(
        rawValue: UserDefaults.standard.string(forKey: "meine.audio.preferredQuality.v1") ?? ""
    ) ?? .high320 {
        didSet {
            UserDefaults.standard.set(preferredMusicQuality.rawValue, forKey: Self.preferredMusicQualityDefaultsKey)
        }
    }

    nonisolated static func defaultVaxBundleID(for category: VaxRepoCategory) -> SourceID {
        switch category {
        case .novel: return defaultVaxNovelBundleID
        case .movie: return defaultVaxMovieBundleID
        case .anime: return defaultVaxAnimeBundleID
        case .short: return defaultVaxShortBundleID
        case .tv: return defaultVaxTVBundleID
        case .videoClips: return defaultVaxVideoClipsBundleID
        }
    }

    func defaultHentaiParkMergeTargetID() -> SourceID? {
        if let existing = sources.first(where: { $0.id == Self.defaultHentaiParkBundleID }) {
            return existing.id
        }
        return nil
    }

    func defaultVaxMergeTargetID(for category: VaxRepoCategory) -> SourceID? {
        let targetID = Self.defaultVaxBundleID(for: category)
        if let existing = sources.first(where: { $0.id == targetID }) {
            return existing.id
        }
        return nil
    }

    func defaultMeineMusicMergeTargetID() -> SourceID? {
        if let existing = sources.first(where: { $0.id == Self.defaultMeineMusicBundleID }) {
            return existing.id
        }
        return nil
    }

    /// Collects all enabled `.meineMusic` upstreams across every installed source (for shared LX failover & MusicFree lyrics waterfall).
    func allInstalledMusicUpstreams(includeDisabled: Bool = false) -> [UpstreamDescriptor] {
        var out: [UpstreamDescriptor] = []
        var seen: Set<String> = []
        for src in sources {
            for up in src.upstreams where (includeDisabled || up.enabled) && up.kind == .meineMusic {
                if seen.insert(up.id).inserted {
                    out.append(up)
                }
            }
        }
        return out
    }

    /// Picks the best existing manga source to merge newly added Keiyoushi sites into (preferring active manga source or default Keiyoushi bundle).
    func defaultKeiyoushiMergeTargetID() -> SourceID? {
        func isMangaBundle(_ src: SourceManifest) -> Bool {
            if src.id == Self.defaultHentaiParkBundleID
                || src.id == Self.defaultVaxNovelBundleID
                || src.id == Self.defaultVaxMovieBundleID
                || src.id == Self.defaultVaxAnimeBundleID
                || src.id == Self.defaultVaxShortBundleID
                || src.id == Self.defaultVaxTVBundleID
                || src.id == Self.defaultVaxVideoClipsBundleID
                || src.id == Self.defaultMeineMusicBundleID
                || src.id == Self.defaultMeineAudioBundleID {
                return false
            }
            return src.id.rawValue == "meine.manga.verified-bundle"
                || src.id.rawValue == "keiyoushi.meine.manga"
                || src.upstreams.contains(where: {
                    ($0.kind == .wpManga || $0.kind == .mangadex || $0.kind == .cuutruyen || $0.kind == .otruyen)
                        && ($0.config["isAnime"]?.bool != true && $0.config["defaultKind"]?.string != "cinema")
                })
        }
        if let active = selectedHomeSource, isMangaBundle(active) {
            return active.id
        }
        if let kei = sources.first(where: { $0.id.rawValue == "meine.manga.verified-bundle" || $0.id.rawValue == "keiyoushi.meine.manga" }) {
            return kei.id
        }
        return sources.first(where: isMangaBundle)?.id
    }

    /// Lightweight source switch persisted in UserDefaults (zero full-library JSON serialization on tab tap).
    func setActiveHomeSource(_ id: String?) {
        activeHomeSourceID = id
        drivePrewarmTask?.cancel()
        drivePrewarmTask = nil
        if let id {
            UserDefaults.standard.set(id, forKey: Self.activeHomeSourceDefaultsKey)
            if let src = source(byID: SourceID(rawValue: id)) {
                prewarmLeadingDriveVideos(for: src)
            }
        } else {
            UserDefaults.standard.removeObject(forKey: Self.activeHomeSourceDefaultsKey)
        }
    }

    func prewarmLeadingDriveVideos(for source: SourceManifest) {
        // Intentional no-op: avoid firing speculative Google Drive download probes on folder open/tab switch,
        // which triggered Google HTTP 429 rate limits on brand-new files!
        drivePrewarmTask?.cancel()
        drivePrewarmTask = nil
    }

    func cancelBackgroundDrivePrewarm() {
        drivePrewarmTask?.cancel()
        drivePrewarmTask = nil
    }

    func effectiveUpstreamIDs(for source: SourceManifest) -> Set<String> {
        let activeUps = source.browsableUpstreams(includeNSFW: effectiveShowNSFW(for: source.id))
        guard activeUps.count > 1 else { return [] }
        let validSet = Set(activeUps.map(\.id))
        let saved = (activeUpstreamIDsBySource[source.id.rawValue] ?? []).filter { validSet.contains($0) }
        if !saved.isEmpty {
            return Set(saved)
        }
        let failed = failedBrowseUpstreamsBySource[source.id.rawValue] ?? []
        if let healthyFirst = activeUps.first(where: { !failed.contains($0.id) }) {
            return Set([healthyFirst.id])
        }
        return Set([activeUps[0].id])
    }

    func markSourceHealthy(_ sourceID: SourceID, itemCount: Int? = nil, latencyMs: Int = 0) {
        let rawKey = sourceID.rawValue
        sourceHydrationErrors.removeValue(forKey: rawKey)
        var rec = runtimeRecord(for: sourceID)
        guard !rec.isPaused else { return }
        let count = max(itemCount ?? 0, source(byID: sourceID)?.catalog.count ?? 0)
        guard count > 0 else { return }
        let currentHealthyCount: Int = {
            if case .healthy(_, let c) = rec.health { return c }
            return -1
        }()
        if !rec.health.isHealthy || rec.lastError != nil || count > currentHealthyCount {
            let prevMs: Int = {
                if case .healthy(let ms, _) = rec.health, ms > 0 { return ms }
                return 1
            }()
            rec.health = .healthy(latencyMs: latencyMs > 0 ? latencyMs : prevMs, itemCount: count)
            rec.lastError = nil
            rec.lastUpdatedAt = Date()
            rec.consecutiveFailures = 0
            sourceRuntimeByID[rawKey] = rec
            persistSoon()
        }
    }

    func setSelectedUpstreamIDs(_ ids: Set<String>, for sourceID: SourceID, autoHydrate: Bool = true) {
        guard let src = source(byID: sourceID) else { return }
        let activeUps = src.browsableUpstreams(includeNSFW: effectiveShowNSFW(for: sourceID))
        guard activeUps.count > 1 else { return }
        let validSet = Set(activeUps.map(\.id))
        var clamped = ids.intersection(validSet)
        if clamped.isEmpty {
            clamped = Set([activeUps[0].id])
        }
        let ordered = activeUps.map(\.id).filter { clamped.contains($0) }
        let key = sourceID.rawValue
        let previous = Set((activeUpstreamIDsBySource[key] ?? [activeUps[0].id]).filter { validSet.contains($0) })
        activeUpstreamIDsBySource[key] = ordered
        let newBrowseKey = browseStateKey(sourceID: sourceID, upstreamIDs: clamped)
        let sourcePrefix = "\(key)::"
        for (bKey, task) in activeBrowseTasks where (bKey == key || bKey.hasPrefix(sourcePrefix)) && bKey != newBrowseKey {
            task.cancel()
            activeBrowseTasks.removeValue(forKey: bKey)
            if var st = browseStates[bKey], st.isLoading {
                st.isLoading = false
                browseStates[bKey] = st
            }
        }
        persistSoon()

        guard autoHydrate, src.hasDynamicUpstream else { return }
        let countsByUp = worksByUpstream(for: src).byUpstream
        var missingIDs = Set<String>()
        for uid in ordered {
            guard let desc = activeUps.first(where: { $0.id == uid }), desc.kind != .local && desc.kind != .directMedia else { continue }
            let emptyCatalogForSite = countsByUp[uid]?.isEmpty ?? true
            if emptyCatalogForSite && !hydratedUpstreamKeys.contains("\(key)::\(uid)") {
                missingIDs.insert(uid)
            }
        }
        if !missingIDs.isEmpty {
            Task(priority: .userInitiated) {
                await self.rehydrateSource(sourceID, force: true, upstreamIDs: missingIDs)
            }
        } else if previous != clamped {
            let incNSFW = effectiveShowNSFW(for: sourceID)
            if UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: incNSFW, upstreamIDs: clamped) {
                loadGenresIfNeeded(sourceID: sourceID, upstreamIDs: clamped)
            }
        }
    }

    /// Canonical per-series key for Manga AI translation glossary, pronouns, synopsis, and negative correction rules.
    func mangaContextKey(for item: CatalogItem) -> String {
        let base = (item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? item.seriesID!
            : item.id
        return "manga:\(base)"
    }

    /// Active source design governing canvas pigment blending & color-scheme polarity across Home and WorkDetailView.
    var activeCanvasSourceDesign: SourceDesignTheme? {
        cachedActiveCanvasSourceDesign
    }

    /// Canonical single source of truth for dark vs light canvas polarity across Home, WorkDetailView, and chrome.
    func canvasIsDark(for design: SourceDesignTheme?) -> Bool {
        if theme.homeBackdropMode.forcesDarkCanvas { return true }
        if let bgHex = design?.backgroundHex?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bgHex.isEmpty {
            let rgb = HexColor.parse(bgHex)
            return RelativeLuminance.value(r: rgb.r, g: rgb.g, b: rgb.b) < 0.42
        }
        if let scheme = design?.colorScheme?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if scheme == "dark" { return true }
            if scheme == "light" { return false }
        }
        return theme.ink == .light
    }

    /// True whenever the active canvas (backdrop shader, custom dark source, or global theme) requires dark-mode polarity.
    var effectiveCanvasIsDark: Bool {
        canvasIsDark(for: activeCanvasSourceDesign)
    }

    var effectiveColorScheme: ColorScheme {
        effectiveCanvasIsDark ? .dark : .light
    }

    var activeAIProviderLabel: String {
        if let active = aiProviders.first(where: { $0.id == activeAIProviderID }) {
            return active.label
        }
        return aiConfig.provider.title
    }

    var selectedHomeSource: SourceManifest? {
        if let id = activeHomeSourceID,
           let found = source(byID: SourceID(rawValue: id)),
           (!found.passwordProtected || unlocked.contains(found.id.rawValue)) {
            return found
        }
        return visibleSources.first
    }

    var effectiveMergedSources: [SourceManifest] {
        let vis = visibleSources
        if mergedSourceIDs.isEmpty { return vis }
        let picked = vis.filter { mergedSourceIDs.contains($0.id.rawValue) }
        return picked.isEmpty ? vis : picked
    }

    var activeCustomMergeGroup: CustomSourceMergeGroup? {
        guard let gid = activeMergeGroupID else { return nil }
        return customMergeGroups.first(where: { $0.id == gid })
    }

    /// Returns the sub-sites / upstreams selected for `source` in Merged Hub mode (honoring per-source sub-page selection in active merge groups!).
    func effectiveMergedUpstreams(for source: SourceManifest) -> Set<String> {
        let validIDs = Set(source.browsableUpstreams(includeNSFW: effectiveShowNSFW(for: source.id)).map(\.id))
        guard !validIDs.isEmpty else { return [] }
        if let grp = activeCustomMergeGroup,
           let picked = grp.upstreamIDsBySource?[source.id.rawValue], !picked.isEmpty {
            let scoped = Set(picked).intersection(validIDs)
            if !scoped.isEmpty { return scoped }
        }
        if let picked = mergedUpstreamIDsBySource[source.id.rawValue], !picked.isEmpty {
            let scoped = Set(picked).intersection(validIDs)
            if !scoped.isEmpty { return scoped }
        }
        return effectiveUpstreamIDs(for: source)
    }

    /// Infers the dominant `MediaKind` for a source (Manga, Cinema, Novel, Music, Shorts) so "Tìm toàn nguồn"
    /// searches ALL sources of the active source's kind rather than pulling unrelated categories.
    func primarySearchKind(for source: SourceManifest?) -> MediaKind? {
        guard let source else { return nil }
        var votes: [MediaKind: Int] = [:]
        for up in source.browsableUpstreams(includeNSFW: effectiveShowNSFW(for: source.id)) {
            if let k = Self.inferredMediaKind(for: up) {
                votes[k, default: 0] += 3
            }
        }
        for item in source.catalog.prefix(40) {
            let normalized: MediaKind = (item.kind == .shortFilm) ? .cinema : item.kind
            votes[normalized, default: 0] += 1
        }
        if let best = votes.max(by: { $0.value < $1.value })?.key {
            return best
        }
        let loweredName = source.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
        if loweredName.contains("truyen tranh") || loweredName.contains("manga") || loweredName.contains("comic") || loweredName.contains("hentai") { return .manga }
        if loweredName.contains("truyen chu") || loweredName.contains("novel") || loweredName.contains("sach") { return .novel }
        if loweredName.contains("nhac") || loweredName.contains("music") || loweredName.contains("audio") || loweredName.contains("spotify") { return .music }
        if loweredName.contains("phim ngan") || loweredName.contains("short") { return .shorts }
        if loweredName.contains("phim") || loweredName.contains("film") || loweredName.contains("anime") || loweredName.contains("tv") { return .cinema }
        return nil
    }

    /// Returns all visible source IDs sharing the same media domain as `activeSource` (for domain-scoped "Toàn nguồn" search).
    func sameKindSourceIDs(for activeSource: SourceManifest?) -> (kind: MediaKind?, sourceIDs: Set<String>) {
        guard let activeSource else {
            return (nil, Set(visibleSources.map(\.id.rawValue)))
        }
        guard let kind = primarySearchKind(for: activeSource) else {
            return (nil, Set(visibleSources.map(\.id.rawValue)))
        }
        let matched = visibleSources.filter { src in
            if src.id == activeSource.id { return true }
            if let k = primarySearchKind(for: src) {
                return k == kind || (kind == .cinema && k == .shortFilm) || (kind == .shortFilm && k == .cinema)
            }
            return src.catalog.contains(where: { $0.kind == kind })
        }
        let ids = Set(matched.map(\.id.rawValue))
        return (kind, ids.isEmpty ? [activeSource.id.rawValue] : ids)
    }

    // Shared background audio playback engine (survives navigating away from AudioPlayerView so Novel TTS ducking works)
    let audioEngine = AudioPlaybackEngine()
    let activeLyrics = ActiveLyricsSession()
    @Published var musicWidgets: [MusicWidgetConfig] = MusicWidgetConfig.defaultPair
    let downloads = OfflineDownloadManager()
    @Published var activeAudioArtwork: UIImage? = nil
    @Published var activeMediaPlayerTokens: Set<UUID> = []
    @Published var mediaPlayerActiveCount: Int = 0
    var isInMediaPlayer: Bool {
        get { !activeMediaPlayerTokens.isEmpty || mediaPlayerActiveCount > 0 }
        set {
            if !newValue {
                activeMediaPlayerTokens.removeAll()
                mediaPlayerActiveCount = 0
            } else if activeMediaPlayerTokens.isEmpty && mediaPlayerActiveCount == 0 {
                mediaPlayerActiveCount = 1
            }
        }
    }
    func enterMediaPlayer(token: UUID) {
        activeMediaPlayerTokens.insert(token)
    }
    func leaveMediaPlayer(token: UUID) {
        activeMediaPlayerTokens.remove(token)
    }
    func enterMediaPlayer() {
        mediaPlayerActiveCount += 1
    }
    func leaveMediaPlayer() {
        mediaPlayerActiveCount = max(0, mediaPlayerActiveCount - 1)
    }
    @Published var isAudioPlayerVisible = false
    @Published var presentMiniPlayer = false
    private var lastBackgroundAudioProgressSaveAt: Date = .distantPast
    @Published var spokenWordPlaybackRate: Float = {
        let v = UserDefaults.standard.float(forKey: "meine.audio.spokenWordRate.v1")
        return (v >= 0.5 && v <= 3.5) ? v : 1.0
    }() {
        didSet {
            let clamped = min(max(spokenWordPlaybackRate, 0.75), 3.0)
            if clamped != spokenWordPlaybackRate {
                spokenWordPlaybackRate = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: "meine.audio.spokenWordRate.v1")
        }
    }
    @Published var spokenWordPresetRaw: String = UserDefaults.standard.string(forKey: "meine.audio.spokenWordPreset.v1") ?? "voiceClarity" {
        didSet {
            UserDefaults.standard.set(spokenWordPresetRaw, forKey: "meine.audio.spokenWordPreset.v1")
        }
    }
    @Published var spokenWordSmartVoiceBoost: Bool = {
        if UserDefaults.standard.object(forKey: "meine.audio.spokenWordSmartBoost.v1") == nil { return true }
        return UserDefaults.standard.bool(forKey: "meine.audio.spokenWordSmartBoost.v1")
    }() {
        didSet {
            UserDefaults.standard.set(spokenWordSmartVoiceBoost, forKey: "meine.audio.spokenWordSmartBoost.v1")
        }
    }
    @Published var spokenWordTrimSilence: Bool = UserDefaults.standard.bool(forKey: "meine.audio.spokenWordTrimSilence.v1") {
        didSet {
            UserDefaults.standard.set(spokenWordTrimSilence, forKey: "meine.audio.spokenWordTrimSilence.v1")
        }
    }
    @Published var audioExperienceOverrides: [String: AudioExperienceOverride] = {
        guard let raw = UserDefaults.standard.dictionary(forKey: "meine.audio.experienceOverrides.v1") as? [String: String] else {
            return [:]
        }
        var out: [String: AudioExperienceOverride] = [:]
        for (k, v) in raw {
            if let mode = AudioExperienceOverride(rawValue: v), mode != .auto {
                out[k] = mode
            }
        }
        return out
    }() {
        didSet {
            var raw: [String: String] = [:]
            for (k, v) in audioExperienceOverrides where v != .auto {
                raw[k] = v.rawValue
            }
            UserDefaults.standard.set(raw, forKey: "meine.audio.experienceOverrides.v1")
        }
    }

    func setAudioExperienceOverride(_ overrideMode: AudioExperienceOverride, forSource sourceID: SourceID) {
        let key = "source::\(sourceID.rawValue)"
        if overrideMode == .auto {
            audioExperienceOverrides.removeValue(forKey: key)
        } else {
            audioExperienceOverrides[key] = overrideMode
        }
        MediaRemoteCoordinator.shared.refreshCommands()
    }

    func setAudioExperienceOverride(_ overrideMode: AudioExperienceOverride, forTrackID itemID: String) {
        let key = "track::\(itemID)"
        if overrideMode == .auto {
            audioExperienceOverrides.removeValue(forKey: key)
        } else {
            audioExperienceOverrides[key] = overrideMode
        }
        MediaRemoteCoordinator.shared.refreshCommands()
    }

    func audioExperienceOverride(for item: CatalogItem, in sourceID: SourceID?) -> AudioExperienceOverride {
        if let trackOv = audioExperienceOverrides["track::\(item.id)"] {
            return trackOv
        }
        if let sid = sourceID, let srcOv = audioExperienceOverrides["source::\(sid.rawValue)"] {
            return srcOv
        }
        return .auto
    }

    func resolvedAudioExperience(for item: CatalogItem, in sourceID: SourceID?) -> AudioExperienceKind {
        let src = sourceID.flatMap { source(byID: $0) }
        return Self.classifyAudioExperience(
            item: item,
            source: src,
            overrideMode: audioExperienceOverride(for: item, in: sourceID)
        )
    }

    nonisolated static func classifyAudioExperience(
        item: CatalogItem,
        source: SourceManifest?,
        overrideMode: AudioExperienceOverride = .auto
    ) -> AudioExperienceKind {
        let streamLower = (item.streamURL ?? item.detailURL ?? "").lowercased()
        let hay = "\(item.title) \(item.subtitle) \(item.artist ?? "") \(item.genres.joined(separator: " ")) \(source?.name ?? "")".lowercased()
        let isLive = item.isLiveChannel
            || ((streamLower.contains(".m3u8") || streamLower.hasPrefix("rtmp://"))
                && (hay.contains("radio") || hay.contains("vov") || hay.contains("fm ") || hay.contains("trực tiếp") || hay.contains("live")))

        switch overrideMode {
        case .music:
            return .music
        case .spokenWord:
            if isLive { return .liveRadio }
            if hay.contains("podcast") { return .podcast }
            return .audiobook
        case .auto:
            break
        }

        if let source {
            if source.id == defaultMeineMusicBundleID {
                return .music
            }
            if source.id == defaultMeineAudioBundleID || source.defaultAudioMode?.lowercased() == "spokenword" {
                if isLive { return .liveRadio }
                if hay.contains("podcast") { return .podcast }
                return .audiobook
            }
            let matchingUpstream: UpstreamDescriptor? = {
                if let matched = source.upstreams.first(where: { Self.itemMatchesUpstream(item, upstreamID: $0.id) }) {
                    return matched
                }
                return source.upstreams.count == 1 ? source.upstreams.first : nil
            }()
            if let up = matchingUpstream {
                if up.kind == .meineMusic { return .music }
                if up.config["defaultAudioMode"]?.string?.lowercased() == "spokenword" {
                    return isLive ? .liveRadio : (hay.contains("podcast") ? .podcast : .audiobook)
                }
                if up.kind == .vbookJS {
                    let pType = (up.config["pluginType"]?.string ?? "").lowercased()
                    if ["audio", "audiobook", "podcast", "radio", "asmr"].contains(pType) {
                        if pType == "radio" || isLive { return .liveRadio }
                        if pType == "podcast" || hay.contains("podcast") { return .podcast }
                        return .audiobook
                    }
                }
                if up.kind == .hentaiPark {
                    let hpType = (up.config["type"]?.string ?? "").lowercased()
                    let hpCat = (up.config["category"]?.string ?? "").lowercased()
                    if hpType == "voice" || hpCat == "asmr" || hpCat == "voice" {
                        return .audiobook
                    }
                }
            } else if !source.upstreams.isEmpty && source.upstreams.allSatisfy({ up in
                (up.kind == .vbookJS && ["audio", "audiobook", "podcast", "radio", "asmr"].contains((up.config["pluginType"]?.string ?? "").lowercased()))
                    || (up.kind == .hentaiPark && ((up.config["type"]?.string ?? "").lowercased() == "voice" || (up.config["category"]?.string ?? "").lowercased() == "asmr"))
            }) {
                return isLive ? .liveRadio : (hay.contains("podcast") ? .podcast : .audiobook)
            }
        }

        if MeineMusicUpstreamEngine.isTrackScheme(item.streamURL) || MeineMusicUpstreamEngine.isTrackScheme(item.detailURL) {
            return .music
        }
        if isLive { return .liveRadio }
        if streamLower.contains(".m4b") { return .audiobook }
        let spokenTokens = [
            "truyện ma", "truyen ma", "truyện audio", "truyen audio", "sách nói", "sach noi",
            "audiobook", "audio book", "asmr", "drama cd", "đọc truyện đêm khuya", "radio truyện"
        ]
        if spokenTokens.contains(where: { hay.contains($0) }) {
            return .audiobook
        }
        if hay.contains("podcast") {
            return .podcast
        }
        return .music
    }

    func saveBackgroundAudioProgressIfNeeded(force: Bool = false) {
        guard let track = activeAudioItem,
              let sid = activeAudioSourceID else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastBackgroundAudioProgressSaveAt) < 5.0 {
            return
        }
        let exp = resolvedAudioExperience(for: track, in: sid)
        guard exp != .liveRadio else { return }
        let sec = max(0, audioEngine.effectiveAudioSeconds)
        guard sec > 0.5 || force else { return }
        let dur = audioEngine.duration > 1.0 ? audioEngine.duration : nil
        lastBackgroundAudioProgressSaveAt = now
        saveProgress(ProgressSnapshot(
            ref: MediaRef(sourceID: sid, itemID: ItemID(rawValue: track.id), kind: .music),
            updatedAt: now,
            payload: .music(
                seconds: sec,
                trackID: track.id,
                repeatMode: activeAudioRepeatMode,
                shuffle: activeAudioShuffle,
                duration: dur
            )
        ), isBackgroundAutoSave: true)
    }

    var isSourceImportSheetPresented = false
    @Published var isSearchingSource = false
    var isPresentingSystemPicker = false
    var isOAuthSheetPresented = false
    @Published var hydratingSourceIDs: Set<String> = []
    @Published var updatingSourceIDs: Set<String> = []
    @Published var loadingSplitCatalogIDs: Set<String> = []
    @Published var sourceHydrationErrors: [String: String] = [:]
    @Published var activeAudioSourceID: SourceID? = nil
    @Published var activeAudioItem: CatalogItem? = nil
    @Published var activeAudioQueue: [CatalogItem] = []
    @Published var activeAudioQueueEntries: [AudioQueueEntry] = []
    @Published var activeAudioQueueIndex: Int = 0
    @Published var audioQueueRefreshVersion: Int = 0
    private var activeSourceUpdateTasks: [String: Task<SourceUpdateOutcome, Never>] = [:]
    private var autoUpgradedLegacyCloudSourceIDs: Set<String> = []
    @Published var activeAudioRepeatMode: RepeatMode = .off
    @Published var activeAudioShuffle: Bool = false
    @Published var audioBands: [Float] = Array(repeating: 0, count: 10)
    @Published var audioBassBoost: Float = 0
    @Published var audioCrossfade: Double = 3
    @Published var audioReplayGainEnabled: Bool = true
    @Published var audioGaplessEnabled: Bool = true
    @Published var audioPreset: AudioEQPreset = .flat
    @Published var audioSpatialMode: SpatialAudioMode = .normal
    @Published var audioSpeedPreset: AudioSpeedPreset = .normal
    @Published var audioVibeMode: AudioVibeMode = .none
    @Published var audioAmbientLayer: AmbientBeatLayer = .none
    @Published var audioAmbientLevel: Float = 0.35
    @Published var audioPlayerTemplate: AudioPlayerTemplate = .appleMusic
    @Published var audioLandscapeTemplate: AudioLandscapeTemplate = .splitStudio
    @Published var audioBackdropMode: AudioBackdropMode = .blurredArtwork
    @Published var audioCustomBackdropBlur: Double = 4.0
    @Published var audioArtworkBackdropBlur: Double = 24.0
    @Published var audioLyricsBackdropBlur: Double = 16.0
    @Published var audioLyricsBlurMatchesPlayer: Bool = false
    @Published var audioCustomBackdropGlobal: Bool = false
    @Published var audioLyricDisplayStyle: LyricDisplayStyle = .standard
    @Published var audioLyricAutoMatchFormat: Bool = true
    @Published var audioLyricStyleByFormat: [String: LyricDisplayStyle] = [:]
    @Published var audioLyricFontScale: Double = 1.0
    @Published var audioLyricAlignment: LyricTextAlignment = .leading
    @Published var audioLyricEffectColorMode: LyricEffectColorMode = .artworkAuto
    @Published var audioLyricEffectColorHex: String = "#7DD3FC"
    @Published var audioEffectPalette: AudioEffectPalette = .albumAuto
    @Published var audioLyricOffset: Double = 0
    @Published var audioLyricDeviceOffsets: [String: Double] = [:]
    @Published var audioTrackLyricOffsets: [String: Double] = [:]
    @Published var disabledLyricsTrackIDs: Set<String> = []
    @Published var audioLyricChibi: LyricChibiMascot = .none
    @Published var audioCustomChibiID: String? = nil
    @Published var audioAutomixEnabled: Bool = false
    @Published var audioAutomixDuration: Double = 7.0
    @Published var lyricTranslationLanguage: LyricTranslationLanguage = .vi
    @Published var novelAmbientSound: NovelAmbientSound = .off
    @Published var novelAmbientVolume: Double = 0.35
    @Published var novelSystemVoiceID: String = ""
    @Published var novelAIVoiceOverride: String = ""
    @Published var pendingPlaylistEntries: [AudioQueueEntry]? = nil
    @Published var forceResumeOnPlayerOpen: Bool = false
    @Published var activeAutomixNextIndex: Int? = nil

    private var lastWidgetReloadAt: Date = .distantPast
    private var widgetReloadTask: Task<Void, Never>?
    private var widgetWriteTask: Task<Void, Never>?
    private var lastWidgetArtworkSignature: String = ""
    private var widgetArtworkRevision: Int = 0
    private var lastWidgetTrackID: String = ""
    private var lastWidgetWasPlaying: Bool = false

    func deviceLyricOffset(forDeviceKey key: String) -> Double {
        audioLyricDeviceOffsets[key] ?? 0
    }

    func trackLyricOffset(forTrackKey key: String) -> Double {
        min(max(audioTrackLyricOffsets[key] ?? 0, -5.0), 5.0)
    }

    func setTrackLyricOffset(_ value: Double, forTrackKey key: String) {
        let clamped = (min(max(value, -5.0), 5.0) * 10.0).rounded() / 10.0
        if abs(clamped) < 0.01 {
            audioTrackLyricOffsets.removeValue(forKey: key)
        } else {
            if audioTrackLyricOffsets.count >= 400, audioTrackLyricOffsets[key] == nil,
               let firstKey = audioTrackLyricOffsets.keys.first {
                audioTrackLyricOffsets.removeValue(forKey: firstKey)
            }
            audioTrackLyricOffsets[key] = clamped
        }
        persistSoon()
    }

    func effectiveLyricOffset(forDeviceKey key: String) -> Double {
        let global = min(max(audioLyricOffset, -5.0), 5.0)
        let dev = min(max(audioLyricDeviceOffsets[key] ?? 0, -5.0), 5.0)
        return min(max(global + dev, -8.0), 8.0)
    }

    func setDeviceLyricOffset(_ value: Double, forDeviceKey key: String) {
        let clamped = (min(max(value, -5.0), 5.0) * 10).rounded() / 10
        if abs(clamped) < 0.01 {
            audioLyricDeviceOffsets.removeValue(forKey: key)
        } else {
            audioLyricDeviceOffsets[key] = clamped
        }
        persistSoon()
    }

    func isLyricsDisabled(forTrackID trackID: String) -> Bool {
        disabledLyricsTrackIDs.contains(trackID)
    }

    func setLyricsDisabled(_ disabled: Bool, forTrackID trackID: String) {
        if disabled {
            disabledLyricsTrackIDs.insert(trackID)
        } else {
            disabledLyricsTrackIDs.remove(trackID)
        }
        persistSoon()
    }

    // Persistence dirty flags, auto-dismiss tasks & debounced background save handle (non-observed)
    private var passwordsDirty = false
    private var bookmarksDirty = false
    private var pinDirty = false
    private var privateVaultDirty = false
    private var translatedChaptersDirty = false
    private var translatedChaptersLoaded = false
    private var dirtySourceIDs: Set<String> = []
    private var removedSourceIDs: Set<String> = []
    private var lastPersistedSourceVersion: [String: UInt64] = [:]
    private var persistDebounceTask: Task<Void, Never>?
    private var hudDismissTask: Task<Void, Never>?
    private var errorDismissTask: Task<Void, Never>?
    private var lastCloudHydrationAt: [String: Date] = [:]
    private var activeHydrationTasks: [String: Task<Void, Never>] = [:]
    private var activeHydrationRunIDs: [String: UUID] = [:]
    private var activeBrowseTasks: [String: Task<Void, Never>] = [:]
    private var activePrefetchTasks: [String: Task<Void, Never>] = [:]
    private var drivePrewarmTask: Task<Void, Never>? = nil
    private var cachedLiveTVSignature: String = ""
    private var cachedLiveTVChannels: [(source: SourceManifest, item: CatalogItem)] = []
    private static var cachedOfflineVoicesByPrefix: [String: [AVSpeechSynthesisVoice]] = [:]
    private var isSyncingDocumentsSources = false
    private var hydratedWorkEpisodes: [String: [CatalogItem]] = [:]
    private var hydratedWorkMetadata: [String: CatalogWork] = [:]
    private var hydratedWorkEpisodeLookup: [String: [String: CatalogItem]] = [:]
    private var hydratedWorkDetailURLs: [String: String] = [:]
    private var hydratedAliasToWorkKey: [String: String] = [:]
    private var hydratedWorkOrder: [String] = []
    private var metadataHarvestVersions: [String: UInt64] = [:]

    // O(1) Memoized CatalogWorkGrouper, item-by-ID, Home metrics & pre-folded search index caches
    struct SourceSearchEntry: Sendable {
        let sourceID: SourceID
        let work: CatalogWork
        let creators: [(role: CreatorRole, name: String)]
        let episodeTitles: [String]
        let foldedHaystack: String
    }

    struct SourceHomeMetrics: Sendable {
        let musicItems: [CatalogItem]
        let shortsItems: [CatalogItem]
        let lyricMusicCount: Int
        let mosaicCovers: [String]
        let sduiHasContinueRail: Bool
        let sduiHasHero: Bool
        let sduiHasShorts: Bool
        let featuredWorkIDs: Set<String>
    }

    private struct CatalogVersionStamp: Equatable, Sendable {
        let version: UInt64
        let count: Int
        let firstID: String?
        let lastID: String?
    }

    private var sourceIndexByID: [SourceID: Int] = [:]
    private var sourceCatalogVersions: [String: UInt64] = [:]
    private var workGroupCache: [String: (stamp: CatalogVersionStamp, works: [CatalogWork], byID: [String: CatalogWork])] = [:]
    private var worksByUpstreamCache: [String: (stamp: CatalogVersionStamp, byUpstream: [String: [CatalogWork]], untagged: [CatalogWork])] = [:]
    private var itemLookupCache: [String: (stamp: CatalogVersionStamp, byID: [String: CatalogItem])] = [:]
    private var searchIndexCache: [String: (stamp: CatalogVersionStamp, entries: [SourceSearchEntry])] = [:]
    private var homeMetricsCache: [String: (stamp: CatalogVersionStamp, metrics: SourceHomeMetrics)] = [:]
    private var genresCache: [String: (stampKey: String, genres: [(name: String, count: Int)])] = [:]
    private var transientSearchOrder: [String] = []
    private var pendingHarvestQueue: [SourceID: [(String, HarvestedAudioMetadata)]] = [:]
    private var harvestFlushTask: Task<Void, Never>?
    private var cachedSupportDirURL: URL?

    private func rebuildSourceIndex() {
        var map: [SourceID: Int] = Dictionary(minimumCapacity: sources.count)
        for (idx, src) in sources.enumerated() {
            map[src.id] = idx
        }
        sourceIndexByID = map
    }

    func source(byID id: SourceID) -> SourceManifest? {
        if let idx = sourceIndexByID[id], sources.indices.contains(idx), sources[idx].id == id {
            return sources[idx]
        }
        if let idx = sources.firstIndex(where: { $0.id == id }) {
            sourceIndexByID[id] = idx
            return sources[idx]
        }
        return nil
    }

    private func catalogStamp(for source: SourceManifest) -> CatalogVersionStamp {
        let ver = sourceCatalogVersions[source.id.rawValue] ?? 0
        return CatalogVersionStamp(
            version: ver,
            count: source.catalog.count,
            firstID: source.catalog.first?.id,
            lastID: source.catalog.last?.id
        )
    }

    private func invalidateSourceCaches(for sourceID: SourceID, markDirty: Bool = true) {
        let key = sourceID.rawValue
        let nextVer = (sourceCatalogVersions[key] ?? 0) &+ 1
        sourceCatalogVersions[key] = nextVer
        workGroupCache.removeValue(forKey: key)
        worksByUpstreamCache.removeValue(forKey: key)
        itemLookupCache.removeValue(forKey: key)
        searchIndexCache.removeValue(forKey: key)
        homeMetricsCache.removeValue(forKey: key)
        let prefix = "\(key)|"
        genresCache = genresCache.filter { !$0.key.hasPrefix("all|") && !$0.key.hasPrefix(prefix) }
        if markDirty {
            dirtySourceIDs.insert(key)
        } else if !dirtySourceIDs.contains(key) {
            lastPersistedSourceVersion[key] = nextVer
        }
    }

    nonisolated static func buildWorkGroupBundle(
        items: [CatalogItem],
        sourceID: SourceID,
        upstreamIDs: [String]
    ) -> (works: [CatalogWork], byID: [String: CatalogWork], byUpstream: [String: [CatalogWork]], untagged: [CatalogWork]) {
        let works = CatalogWorkGrouper.group(items: items, sourceID: sourceID)
        var lookup: [String: CatalogWork] = Dictionary(minimumCapacity: works.count * 2)
        let upstreamSet = Set(upstreamIDs)
        var buckets: [String: [CatalogWork]] = Dictionary(minimumCapacity: upstreamIDs.count)
        for uid in upstreamIDs {
            buckets[uid] = []
        }
        var untagged: [CatalogWork] = []

        for work in works {
            lookup[work.id] = work
            if let sid = work.primaryItem.seriesID, !sid.isEmpty, lookup[sid] == nil {
                lookup[sid] = work
            }
            var matchedUIDs: Set<String> = []
            for ep in work.episodes {
                if lookup[ep.id] == nil {
                    lookup[ep.id] = work
                }
                for tag in ep.tags where tag.hasPrefix("up:") {
                    let uid = String(tag.dropFirst(3))
                    if upstreamSet.contains(uid) {
                        matchedUIDs.insert(uid)
                    }
                }
                for idx in ep.id.indices where ep.id[idx] == "-" || ep.id[idx] == ":" {
                    let prefix = String(ep.id[..<idx])
                    if upstreamSet.contains(prefix) {
                        matchedUIDs.insert(prefix)
                    }
                }
            }
            if matchedUIDs.isEmpty {
                untagged.append(work)
            } else {
                for uid in matchedUIDs {
                    buckets[uid, default: []].append(work)
                }
            }
        }
        return (works, lookup, buckets, untagged)
    }

    func groupedWorks(for source: SourceManifest) -> [CatalogWork] {
        let key = source.id.rawValue
        let stamp = catalogStamp(for: source)
        if let hit = workGroupCache[key], hit.stamp == stamp {
            return hit.works
        }
        let works = CatalogWorkGrouper.group(items: source.catalog, sourceID: source.id)
        var lookup: [String: CatalogWork] = Dictionary(minimumCapacity: works.count * 2)
        for work in works {
            lookup[work.id] = work
            if let sid = work.primaryItem.seriesID, !sid.isEmpty, lookup[sid] == nil {
                lookup[sid] = work
            }
            for ep in work.episodes where lookup[ep.id] == nil {
                lookup[ep.id] = work
            }
        }
        workGroupCache[key] = (stamp, works, lookup)
        return works
    }

    func worksByUpstream(for source: SourceManifest) -> (byUpstream: [String: [CatalogWork]], untagged: [CatalogWork]) {
        let key = source.id.rawValue
        let stamp = catalogStamp(for: source)
        if let hit = worksByUpstreamCache[key], hit.stamp == stamp {
            return (hit.byUpstream, hit.untagged)
        }
        let upstreamIDs = source.upstreams.map(\.id)
        let upstreamSet = Set(upstreamIDs)
        var buckets: [String: [CatalogWork]] = Dictionary(minimumCapacity: upstreamIDs.count)
        for uid in upstreamIDs {
            buckets[uid] = []
        }
        var untagged: [CatalogWork] = []
        for work in groupedWorks(for: source) {
            var matchedUIDs: Set<String> = []
            for ep in work.episodes {
                for tag in ep.tags where tag.hasPrefix("up:") {
                    let uid = String(tag.dropFirst(3))
                    if upstreamSet.contains(uid) {
                        matchedUIDs.insert(uid)
                    }
                }
                for idx in ep.id.indices where ep.id[idx] == "-" || ep.id[idx] == ":" {
                    let prefix = String(ep.id[..<idx])
                    if upstreamSet.contains(prefix) {
                        matchedUIDs.insert(prefix)
                    }
                }
            }
            if matchedUIDs.isEmpty {
                untagged.append(work)
            } else {
                for uid in matchedUIDs {
                    buckets[uid, default: []].append(work)
                }
            }
        }
        worksByUpstreamCache[key] = (stamp, buckets, untagged)
        return (buckets, untagged)
    }

    func work(forWorkID workID: String, in source: SourceManifest) -> CatalogWork? {
        let cleanID = workID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else { return nil }
        let sidRaw = source.id.rawValue
        let suffixToken = "::\(cleanID)"

        func findInBrowseState(_ bState: SourceBrowseState) -> CatalogWork? {
            if let exactWork = bState.works.first(where: {
                let wid = $0.id.trimmingCharacters(in: .whitespacesAndNewlines)
                return wid == cleanID || $0.episodes.contains(where: { $0.id == cleanID })
            }) {
                return exactWork
            }
            let exactItems = bState.items.filter {
                $0.id == cleanID || $0.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) == cleanID
            }
            if !exactItems.isEmpty {
                return CatalogWorkGrouper.buildWork(from: exactItems, sourceID: source.id)
            }
            if !cleanID.contains("::") {
                if let suffixedWork = bState.works.first(where: {
                    $0.id.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(suffixToken)
                }) {
                    return suffixedWork
                }
            }
            return nil
        }

        // 1) Priority #1: Search the currently active browse tab state (prevents cross-upstream ID collision on Ranking taps!)
        let activeKey = browseStateKey(sourceID: source.id, upstreamIDs: effectiveUpstreamIDs(for: source))
        if let activeState = browseStates[activeKey], let hit = findInBrowseState(activeState) {
            return hit
        }

        // 2) Search remaining live browseStates in deterministic sorted key order
        let browsePrefix = "\(sidRaw)::"
        for bKey in browseStates.keys.sorted() where bKey != activeKey && (bKey == sidRaw || bKey.hasPrefix(browsePrefix)) {
            if let bState = browseStates[bKey], let hit = findInBrowseState(bState) {
                return hit
            }
        }

        // 3) Search grouped static/hydrated source catalog
        _ = groupedWorks(for: source)
        if let byID = workGroupCache[sidRaw]?.byID {
            if let hit = byID[cleanID] ?? byID[workID] {
                return hit
            }
            if !cleanID.contains("::"),
               let hit = workGroupCache[sidRaw]?.works.first(where: { $0.id.hasSuffix(suffixToken) }) {
                return hit
            }
        }

        // 3.5) Search already-hydrated multi-episode works (including aliased legacy Vault episode IDs)
        let scopedKey = "\(sidRaw)::\(cleanID)"
        let hydratedKey = hydratedAliasToWorkKey[scopedKey] ?? scopedKey
        if let hydratedEps = hydratedWorkEpisodes[hydratedKey], !hydratedEps.isEmpty {
            var built = CatalogWorkGrouper.buildWork(from: hydratedEps, sourceID: source.id)
            if let knownURL = hydratedWorkDetailURLs[hydratedKey],
               (built.detailURL == nil || UpstreamRunner.isEpisodeMediaScheme(built.detailURL)) {
                built.detailURL = knownURL
            }
            return built
        }
        for (hKey, hydratedEps) in hydratedWorkEpisodes where hKey.hasPrefix(browsePrefix) && !hydratedEps.isEmpty {
            if hydratedEps.contains(where: {
                $0.id == cleanID || $0.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) == cleanID
            }) {
                var built = CatalogWorkGrouper.buildWork(from: hydratedEps, sourceID: source.id)
                if let knownURL = hydratedWorkDetailURLs[hKey],
                   (built.detailURL == nil || UpstreamRunner.isEpisodeMediaScheme(built.detailURL)) {
                    built.detailURL = knownURL
                }
                return built
            }
        }

        // 4) Search transient works & search items
        if let transientWork = transientWorksByKey[scopedKey] {
            return transientWork
        }
        if let transientItem = transientSearchItems[scopedKey] ?? transientSearchItems["\(sidRaw)::\(workID)"] {
            var enriched = transientItem
            if let knownURL = resolvedKnownWorkDetailURL(sourceID: source.id, item: enriched) {
                enriched.workDetailURL = knownURL
            }
            return CatalogWorkGrouper.buildWork(from: [enriched], sourceID: source.id)
        }
        // 5) Search persisted lightweight snapshots for Vault / Collections / Continue Watching-Reading across cold restarts
        let pinnedMatch: CatalogItem? = {
            if let direct = pinnedItemSnapshots[scopedKey] ?? pinnedItemSnapshots["\(sidRaw)::\(workID)"] {
                return direct
            }
            if let vRec = vault.first(where: {
                $0.sourceID == source.id && ($0.itemID == cleanID || $0.seriesID == cleanID)
            }) {
                return pinnedItemSnapshots["\(sidRaw)::\(vRec.itemID)"]
            }
            return nil
        }()
        if var pinned = pinnedMatch {
            // If we already hydrated this series under its canonical seriesID, prefer the full multi-episode work!
            if let pSID = pinned.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !pSID.isEmpty {
                let seriesKey = hydratedAliasToWorkKey["\(sidRaw)::\(pSID)"] ?? "\(sidRaw)::\(pSID)"
                if let hydratedEps = hydratedWorkEpisodes[seriesKey], !hydratedEps.isEmpty {
                    var built = CatalogWorkGrouper.buildWork(from: hydratedEps, sourceID: source.id)
                    if let knownURL = hydratedWorkDetailURLs[seriesKey],
                       (built.detailURL == nil || UpstreamRunner.isEpisodeMediaScheme(built.detailURL)) {
                        built.detailURL = knownURL
                    }
                    return built
                }
            }
            if let knownURL = resolvedKnownWorkDetailURL(sourceID: source.id, item: pinned) {
                pinned.workDetailURL = knownURL
            }
            return CatalogWorkGrouper.buildWork(from: [pinned], sourceID: source.id)
        }
        return nil
    }

    func workByItemID(for source: SourceManifest) -> [String: CatalogWork] {
        _ = groupedWorks(for: source)
        return workGroupCache[source.id.rawValue]?.byID ?? [:]
    }

    func itemByID(for source: SourceManifest) -> [String: CatalogItem] {
        let key = source.id.rawValue
        let stamp = catalogStamp(for: source)
        if let hit = itemLookupCache[key], hit.stamp == stamp {
            return hit.byID
        }
        var map: [String: CatalogItem] = Dictionary(minimumCapacity: source.catalog.count)
        for item in source.catalog {
            map[item.id] = item
        }
        itemLookupCache[key] = (stamp, map)
        return map
    }

    func homeMetrics(for source: SourceManifest) -> SourceHomeMetrics {
        let key = source.id.rawValue
        let stamp = catalogStamp(for: source)
        if let hit = homeMetricsCache[key], hit.stamp == stamp {
            return hit.metrics
        }
        _ = groupedWorks(for: source)
        let workByID = workGroupCache[key]?.byID ?? [:]
        let lyricTags: Set<String> = ["LRC", "ELRC", "TTML", "YRC", "KRC", "QRC", "LYRIC"]

        var musicItems: [CatalogItem] = []
        var shortsItems: [CatalogItem] = []
        var lyricCount = 0
        var mosaicCovers: [String] = []
        var seenCovers = Set<String>()

        for item in source.catalog {
            if item.kind == .music {
                musicItems.append(item)
                let hasLyric = item.lyricsURL != nil || item.lyrics != nil || !item.lyricOptions.isEmpty
                    || item.tags.contains(where: { lyricTags.contains($0.uppercased()) })
                if hasLyric { lyricCount += 1 }
            } else if item.kind == .shorts {
                shortsItems.append(item)
            }
            if mosaicCovers.count < 4, let c = item.coverURL, !c.isEmpty, seenCovers.insert(c).inserted {
                mosaicCovers.append(c)
            }
        }

        var hasContinue = false
        var hasHero = false
        var hasShorts = false
        var featuredIDs = Set<String>()

        func inspect(_ node: SDUINode, insideTabs: Bool) {
            switch node {
            case .continueRail:
                hasContinue = true
            case .spotlightHero(let itemID, _):
                hasHero = true
                if let itemID, let w = workByID[itemID] {
                    featuredIDs.insert(w.id)
                    if w.kind == .shorts { hasShorts = true }
                } else if let firstWork = workGroupCache[key]?.works.first {
                    featuredIDs.insert(firstWork.id)
                }
            case .hero(let itemIDs, _):
                hasHero = true
                for rawID in itemIDs.prefix(3) {
                    if let w = workByID[rawID] {
                        featuredIDs.insert(w.id)
                        if w.kind == .shorts { hasShorts = true }
                    }
                }
            case .parallaxBanner(let itemID, _):
                hasHero = true
                if let w = workByID[itemID] {
                    featuredIDs.insert(w.id)
                    if w.kind == .shorts { hasShorts = true }
                }
            case .bannerCard(_, _, _, _, let itemID):
                hasHero = true
                if let itemID, let w = workByID[itemID] {
                    featuredIDs.insert(w.id)
                    if w.kind == .shorts { hasShorts = true }
                }
            case .customBanner(_, _, _, _, let actionItemID):
                hasHero = true
                if let actionItemID, let w = workByID[actionItemID] {
                    featuredIDs.insert(w.id)
                    if w.kind == .shorts { hasShorts = true }
                }
            case .bentoShowcase(let itemIDs):
                for rawID in itemIDs.prefix(4) {
                    if let w = workByID[rawID] {
                        if !insideTabs { featuredIDs.insert(w.id) }
                        if w.kind == .shorts { hasShorts = true }
                    }
                }
            case .mediaCard(let itemID):
                if let w = workByID[itemID], w.kind == .shorts { hasShorts = true }
            case .deckCarousel(let itemIDs):
                for rawID in itemIDs {
                    if let w = workByID[rawID], w.kind == .shorts { hasShorts = true }
                }
            case .workShelf(_, let kind, _, _), .workGrid(_, let kind, _, _):
                if kind?.lowercased() == "shorts" { hasShorts = true }
            case .vStack(let children, _), .hStack(let children, _), .zStack(let children), .glassCard(let children, _), .grid(_, let children):
                for child in children { inspect(child, insideTabs: insideTabs) }
            case .scroll(_, let child):
                inspect(child, insideTabs: insideTabs)
            case .sourceTabs(let tabs):
                for tab in tabs {
                    for child in tab.children { inspect(child, insideTabs: true) }
                }
            default:
                break
            }
        }
        if let root = source.home {
            inspect(root, insideTabs: false)
        }

        let metrics = SourceHomeMetrics(
            musicItems: musicItems,
            shortsItems: shortsItems,
            lyricMusicCount: lyricCount,
            mosaicCovers: mosaicCovers,
            sduiHasContinueRail: hasContinue,
            sduiHasHero: hasHero,
            sduiHasShorts: hasShorts,
            featuredWorkIDs: featuredIDs
        )
        homeMetricsCache[key] = (stamp, metrics)
        return metrics
    }

    // Cinema, Shorts & Audio Amplifier (Preamp -12...+12 dB + Volume Boost 100%...300%)
    @Published var seriesSkipMarkers: [String: SeriesSkipMarkers] = [:]
    @Published var cinemaAudioMode: CinemaAudioMode = .standard
    @Published var cinemaVolumeBoost: Double = 1.0
    @Published var cinemaPreampDB: Double = 0.0
    @Published var shortsVolumeBoost: Double = 1.0
    @Published var shortsPreampDB: Double = 0.0
    @Published var audioPreampDB: Double = 0.0
    @Published var audioVolumeBoost: Double = 1.0
    private var localTTSObserver: NSObjectProtocol?
    @Published var cinemaHLSAdBlockEnabled: Bool = true
    @Published var cinemaBurnInAdDetectEnabled: Bool = false
    @Published var cinemaBurnInAutoSkip: Bool = false
    @Published var cinemaCustomAdKeywords: [String] = []
    @Published var cinemaBannerMaskFraction: Double = 0.0

    func skipMarkers(for seriesKey: String) -> SeriesSkipMarkers? {
        seriesSkipMarkers[seriesKey]
    }

    func saveSkipMarkers(_ markers: SeriesSkipMarkers) {
        seriesSkipMarkers[markers.seriesKey] = markers
        persistSoon()
    }

    func clearSkipMarkers(for seriesKey: String) {
        seriesSkipMarkers.removeValue(forKey: seriesKey)
        persistSoon()
    }

    // Cinema Custom Color Grading Presets & Per-Movie Attachment (v3.0)
    @Published var cinemaCustomColorPresets: [CinemaColorPreset] = []
    @Published var cinemaGlobalColorPresetID: String = CinemaColorPreset.originalID
    @Published var cinemaSeriesColorPresetMap: [String: String] = [:]
    var transientSearchItems: [String: CatalogItem] = [:]
    var transientWorksByKey: [String: CatalogWork] = [:]
    var pinnedItemSnapshots: [String: CatalogItem] = [:]
    private var pinnedSnapshotsDirty: Bool = false

    var allCinemaColorPresets: [CinemaColorPreset] {
        CinemaColorPreset.builtInPresets + cinemaCustomColorPresets
    }

    func cinemaColorPreset(id: String) -> CinemaColorPreset? {
        allCinemaColorPresets.first(where: { $0.id == id })
    }

    func effectiveCinemaColorPreset(forSeriesKey seriesKey: String) -> CinemaColorPreset {
        if let attachedID = cinemaSeriesColorPresetMap[seriesKey],
           let found = cinemaColorPreset(id: attachedID) {
            return found
        }
        return cinemaColorPreset(id: cinemaGlobalColorPresetID) ?? CinemaColorPreset.builtInPresets[0]
    }

    func hasAttachedColorPreset(forSeriesKey seriesKey: String) -> Bool {
        cinemaSeriesColorPresetMap[seriesKey] != nil
    }

    func assignCinemaColorPreset(presetID: String, forSeriesKey seriesKey: String?, applyGlobally: Bool) {
        if applyGlobally {
            cinemaGlobalColorPresetID = presetID
            if let seriesKey {
                cinemaSeriesColorPresetMap.removeValue(forKey: seriesKey)
            }
        } else if let seriesKey {
            cinemaSeriesColorPresetMap[seriesKey] = presetID
        }
        persistSoon()
    }

    func clearAttachedColorPreset(forSeriesKey seriesKey: String) {
        cinemaSeriesColorPresetMap.removeValue(forKey: seriesKey)
        persistSoon()
    }

    func upsertCinemaColorPreset(_ preset: CinemaColorPreset) {
        var clean = preset
        clean.isBuiltIn = false
        let trimmed = clean.name.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.name = trimmed.isEmpty ? "Preset màu tùy chỉnh" : trimmed
        if let idx = cinemaCustomColorPresets.firstIndex(where: { $0.id == clean.id }) {
            cinemaCustomColorPresets[idx] = clean
        } else {
            cinemaCustomColorPresets.append(clean)
        }
        persistSoon()
    }

    func deleteCinemaColorPreset(id: String) {
        cinemaCustomColorPresets.removeAll { $0.id == id }
        if cinemaGlobalColorPresetID == id {
            cinemaGlobalColorPresetID = CinemaColorPreset.originalID
        }
        for (k, v) in cinemaSeriesColorPresetMap where v == id {
            cinemaSeriesColorPresetMap.removeValue(forKey: k)
        }
        persistSoon()
    }

    private var didLoad = false
    private var didCheckETags = false
    private var privateVaultLoaded = false
    private var activeScopedURLs: [String: URL] = [:]
    private var backgroundAdvanceTask: Task<Void, Never>?
    var backgroundPrefetchTask: Task<Void, Never>?
    var activeAudioDSPCacheTask: Task<Void, Never>?
    private var backgroundAutomixTask: Task<Void, Never>?
    private var backgroundAutomixArmedTrackID: String?
    var audioShuffleOrder: [Int] = []
    private var peekedNextShuffleIndex: Int? = nil
    private var peekedShuffleSignature: String = ""
    private var metadataHarvestTasks: [String: Task<Void, Never>] = [:]

    func invalidatePeekedShuffleIndex() {
        peekedNextShuffleIndex = nil
        peekedShuffleSignature = ""
    }

    func pinAudioCacheNeighbors(prev: CatalogItem?, current: CatalogItem?, next: CatalogItem?) {
        let qTag = preferredMusicQuality.rawValue
        var keys: Set<String> = []
        for item in [prev, current, next].compactMap({ $0 }) {
            keys.insert(AudioStreamCache.canonicalCacheKey(for: item, qualityTag: qTag))
        }
        Task(priority: .utility) {
            await AudioStreamCache.shared.pin(keys: keys)
        }
    }

    /// Resolves a playable direct URL for `meine-music://`, `vbook://chap|`, or `hentaipark://audio|` tracks
    /// and registers required HTTP headers in `CloudHTTPAuthRegistry` without interrupting active playback.
    func resolveDirectStreamURLIfNeeded(for track: CatalogItem, sourceIDKey: String?) async -> URL? {
        if let raw = track.streamURL, let local = MediaLocator.url(for: raw), local.isFileURL {
            return local
        }
        let musicRaw: String? = MeineMusicUpstreamEngine.isTrackScheme(track.streamURL)
            ? track.streamURL
            : (MeineMusicUpstreamEngine.isTrackScheme(track.detailURL) ? track.detailURL : nil)
        if let musicRaw {
            guard let resolved = await MeineMusicUpstreamEngine.resolveTrackStream(
                trackURL: musicRaw,
                preferredQuality: preferredMusicQuality,
                installedUpstreams: allInstalledMusicUpstreams(),
                forceRefresh: false
            ), let url = MediaLocator.url(for: resolved.streamURL) else {
                return nil
            }
            if !resolved.headers.isEmpty {
                let allowHTTP = url.scheme?.lowercased() == "http"
                if let h = url.host {
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: resolved.headers, allowHTTP: allowHTTP, sourceID: sourceIDKey)
                }
                CloudHTTPAuthRegistry.shared.register(urlPrefix: resolved.streamURL, headers: resolved.headers, sourceID: sourceIDKey)
                if HLSAdCleaner.isHLSURL(url) {
                    CloudHTTPAuthRegistry.shared.register(
                        urlPrefix: url.deletingLastPathComponent().absoluteString,
                        headers: resolved.headers,
                        sourceID: sourceIDKey
                    )
                }
            }
            return url
        }
        let vbookRaw: String? = {
            if let s = track.streamURL, s.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(s) { return s }
            if let d = track.detailURL, d.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(d) { return d }
            return nil
        }()
        if let vbookRaw {
            guard let resolved = await VBookUpstreamEngine.resolvePlayableTrack(detailSchemeURL: vbookRaw),
                  !resolved.streamURL.isEmpty,
                  let url = MediaLocator.url(for: resolved.streamURL) else {
                return nil
            }
            if !resolved.headers.isEmpty {
                let allowHTTP = url.scheme?.lowercased() == "http"
                if let h = url.host {
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: resolved.headers, allowHTTP: allowHTTP, sourceID: sourceIDKey)
                }
                CloudHTTPAuthRegistry.shared.register(urlPrefix: resolved.streamURL, headers: resolved.headers, sourceID: sourceIDKey)
            }
            return url
        }
        let hpRaw: String? = {
            if let s = track.streamURL, s.hasPrefix("hentaipark://audio|") { return s }
            if let d = track.detailURL, d.hasPrefix("hentaipark://audio|") { return d }
            return nil
        }()
        if let hpRaw {
            guard let resolved = await HentaiParkUpstreamEngine.resolveAudioStream(audioSchemeURL: hpRaw),
                  !resolved.streamURL.isEmpty,
                  let url = MediaLocator.url(for: resolved.streamURL) else {
                return nil
            }
            if !resolved.headers.isEmpty {
                let allowHTTP = url.scheme?.lowercased() == "http"
                if let h = url.host {
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: resolved.headers, allowHTTP: allowHTTP, sourceID: sourceIDKey)
                }
                CloudHTTPAuthRegistry.shared.register(urlPrefix: resolved.streamURL, headers: resolved.headers, sourceID: sourceIDKey)
            }
            return url
        }
        if let raw = track.streamURL,
           let url = MediaLocator.url(for: raw),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            if let hdrs = track.httpHeaders, !hdrs.isEmpty, let h = url.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: hdrs, allowHTTP: scheme == "http", sourceID: sourceIDKey)
            }
            return url
        }
        return nil
    }

    func tickBackgroundAudio(now: Date) {
        guard let currentTrack = activeAudioItem else { return }
        let experience = resolvedAudioExperience(for: currentTrack, in: activeAudioSourceID)
        let isSpoken = experience.isSpokenWord
        // Check `shouldAdvance` BEFORE `guard audioEngine.playing` because track completion flips `playing = false`!
        if audioEngine.shouldAdvance {
            audioEngine.shouldAdvance = false
            saveBackgroundAudioProgressIfNeeded(force: true)
            advanceBackgroundAudio()
            return
        }
        guard audioEngine.playing else { return }
        let effectiveCrossfade = (isSpoken || audioAutomixEnabled || audioEngine.isAutomixing) ? 0 : audioCrossfade
        audioEngine.tick(date: now, crossfade: effectiveCrossfade, replayGain: audioReplayGainEnabled)
        if !isSpoken {
            audioEngine.syncAutomixState()
        }
        saveBackgroundAudioProgressIfNeeded(force: false)

        let fadeWindow: TimeInterval = isSpoken ? 8.0 : 60.0
        if let deadline = sleepTimer.deadline {
            let remaining = deadline.timeIntervalSince(now)
            if remaining <= 0 {
                audioEngine.pause()
                if isSpoken && experience != .liveRadio {
                    let rewound = max(0, audioEngine.effectiveAudioSeconds - 10.0)
                    audioEngine.seek(to: rewound)
                }
                saveBackgroundAudioProgressIfNeeded(force: true)
                sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
                audioEngine.setSleepGain(1.0)
                publishBackgroundNowPlaying()
                return
            }
            if remaining <= fadeWindow, sleepTimer.fadeStarted == nil {
                sleepTimer.fadeStarted = now
            }
        }
        let gain = SleepFade.gain(now: now, fadeStarted: sleepTimer.fadeStarted, window: fadeWindow)
        audioEngine.setSleepGain(gain)
        if gain <= 0 {
            audioEngine.pause()
            if isSpoken && experience != .liveRadio {
                let rewound = max(0, audioEngine.effectiveAudioSeconds - 10.0)
                audioEngine.seek(to: rewound)
            }
            saveBackgroundAudioProgressIfNeeded(force: true)
            sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
            audioEngine.setSleepGain(1.0)
            publishBackgroundNowPlaying()
            return
        }

        // Handle DJ Automix, equal-power crossfade, and gapless micro-crossfade ONLY for music tracks!
        if !isSpoken {
            let done = audioEngine.consumeAutomixCompleted()
            if done.completed {
                backgroundAutomixArmedTrackID = nil
                let plannedIdx = activeAutomixNextIndex
                activeAutomixNextIndex = nil
                if !sleepTimer.endOfTrack, let nextIdx = plannedIdx ?? resolvedNextBackgroundIndex() {
                    if done.promoted {
                        completePromotedBackgroundAdvance(to: nextIdx)
                    } else {
                        advanceBackgroundTo(index: nextIdx, seek: max(0, done.elapsedSeconds))
                    }
                } else {
                    audioEngine.cancelAutomix()
                    advanceBackgroundAudio()
                }
                return
            }

            if activeAudioRepeatMode != .one && !sleepTimer.endOfTrack && !audioEngine.isAutomixing && backgroundAutomixArmedTrackID != currentTrack.id {
                let isDJAutomix = audioAutomixEnabled
                let isCrossfade = !isDJAutomix && audioCrossfade > 0.1
                let isGapless = !isDJAutomix && !isCrossfade && audioGaplessEnabled
                let mixDur: Double
                if isDJAutomix {
                    mixDur = min(max(3.5, audioAutomixDuration), max(3.5, audioEngine.duration * 0.25))
                } else if isCrossfade {
                    mixDur = min(audioCrossfade, max(0.5, audioEngine.duration * 0.25))
                } else if isGapless {
                    mixDur = 0.08
                } else {
                    mixDur = 0
                }
                if mixDur > 0 {
                    let minTrackDur = isDJAutomix ? 18.0 : (isCrossfade ? 10.0 : 4.0)
                    let preArmLead = isDJAutomix ? max(mixDur + 14.0, 20.0) : (isCrossfade ? max(mixDur + 12.0, 16.0) : 6.0)
                    let remaining = audioEngine.duration - audioEngine.seconds
                    if audioEngine.duration > minTrackDur && remaining <= preArmLead && remaining > 0.12 {
                        triggerBackgroundAutomix(
                            currentTrack: currentTrack,
                            duration: mixDur,
                            isDJAutomix: isDJAutomix,
                            isCrossfade: isCrossfade
                        )
                    }
                }
            }
        }

        if audioEngine.shouldAdvance {
            audioEngine.shouldAdvance = false
            saveBackgroundAudioProgressIfNeeded(force: true)
            advanceBackgroundAudio()
        }
    }

    func resolvedNextBackgroundIndex() -> Int? {
        let count = !activeAudioQueueEntries.isEmpty ? activeAudioQueueEntries.count : activeAudioQueue.count
        guard count > 0 else { return nil }
        if activeAudioShuffle && count > 1 {
            if audioShuffleOrder.count == count, let pos = audioShuffleOrder.firstIndex(of: activeAudioQueueIndex) {
                let step = pos + 1
                if audioShuffleOrder.indices.contains(step) {
                    return audioShuffleOrder[step]
                }
                if activeAudioRepeatMode != .all {
                    return nil
                }
            }
            let sig = "\(activeAudioQueueIndex)|\(count)|\(activeAudioItem?.id ?? "")|\(activeAudioRepeatMode.rawValue)"
            if peekedShuffleSignature == sig,
               let peeked = peekedNextShuffleIndex,
               peeked >= 0 && peeked < count && peeked != activeAudioQueueIndex {
                return peeked
            }
            let candidates = (0..<count).filter { $0 != activeAudioQueueIndex }
            let chosen = candidates.randomElement() ?? ((activeAudioQueueIndex + 1) % count)
            peekedNextShuffleIndex = chosen
            peekedShuffleSignature = sig
            return chosen
        }
        invalidatePeekedShuffleIndex()
        let nextIdx = activeAudioQueueIndex + 1
        if nextIdx < count { return nextIdx }
        if activeAudioRepeatMode == .all { return 0 }
        return nil
    }

    private func resolvedPreviousBackgroundIndex() -> Int? {
        let count = !activeAudioQueueEntries.isEmpty ? activeAudioQueueEntries.count : activeAudioQueue.count
        guard count > 0 else { return nil }
        if activeAudioShuffle && count > 1 {
            if audioShuffleOrder.count == count, let pos = audioShuffleOrder.firstIndex(of: activeAudioQueueIndex) {
                let step = pos - 1
                if audioShuffleOrder.indices.contains(step) {
                    return audioShuffleOrder[step]
                }
                if activeAudioRepeatMode == .all, let last = audioShuffleOrder.last {
                    return last
                }
                return activeAudioQueueIndex
            }
            let candidates = (0..<count).filter { $0 != activeAudioQueueIndex }
            return candidates.randomElement() ?? ((activeAudioQueueIndex - 1 + count) % count)
        }
        let prevIdx = activeAudioQueueIndex - 1
        if prevIdx >= 0 { return prevIdx }
        if activeAudioRepeatMode == .all { return count - 1 }
        return 0
    }

    private func backgroundEntry(at index: Int) -> AudioQueueEntry? {
        if activeAudioQueueEntries.indices.contains(index) {
            return activeAudioQueueEntries[index]
        }
        if activeAudioQueue.indices.contains(index), let sid = activeAudioSourceID {
            return AudioQueueEntry(sourceID: sid, item: activeAudioQueue[index])
        }
        return nil
    }

    private func triggerBackgroundAutomix(
        currentTrack: CatalogItem,
        duration mixDuration: Double,
        isDJAutomix: Bool = true,
        isCrossfade: Bool = false
    ) {
        guard let nextIdx = resolvedNextBackgroundIndex(),
              let nextEntry = backgroundEntry(at: nextIdx),
              nextEntry.item.id != currentTrack.id else { return }
        let trackID = currentTrack.id
        backgroundAutomixArmedTrackID = trackID
        backgroundAutomixTask?.cancel()
        let currentSrcID = activeAudioSourceID
        let currentSrcKey = currentSrcID?.rawValue
        let nextSrcID = nextEntry.sourceID
        let nextSrcKey = nextSrcID.rawValue
        let nextTrack = nextEntry.item
        let qTag = preferredMusicQuality.rawValue

        backgroundAutomixTask = Task {
            let offlineNext = downloads.localMediaURL(sourceID: nextSrcID, itemID: nextTrack.id)
            var nextDirectURL: URL? = nil
            var nextLocalURL: URL? = offlineNext
            if nextLocalURL == nil, let raw = nextTrack.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
                nextLocalURL = url
            }
            if nextLocalURL == nil {
                nextLocalURL = await AudioStreamCache.shared.cachedURL(for: nextTrack, qualityTag: qTag)
            }
            if nextLocalURL == nil {
                nextDirectURL = await resolveDirectStreamURLIfNeeded(for: nextTrack, sourceIDKey: nextSrcKey)
                guard !Task.isCancelled, activeAudioItem?.id == trackID else { return }
                let isDriveOrDeferred = nextDirectURL.map {
                    DrivePublicResolver.isGoogleDriveDownloadURL($0)
                        || CloudDriveResolver.isDeferredCloudURL($0)
                        || CloudMediaTypeSniffer.isGoogleHTTPSHost($0)
                } ?? false
                let isCloud = nextDirectURL.map { CloudMediaTypeSniffer.isCloudHost($0) } ?? false
                let shouldDownloadNext = !isDriveOrDeferred && (isDJAutomix || audioEngine.isUsingLocalDSPEngine || !isCloud)
                if shouldDownloadNext, let direct = nextDirectURL, !HLSAdCleaner.isHLSURL(direct) {
                    nextLocalURL = await AudioStreamCache.shared.cacheInBackground(
                        item: nextTrack,
                        sourceIDKey: nextSrcKey,
                        resolvedDirectURL: direct,
                        qualityTag: qTag
                    )
                }
            }
            guard !Task.isCancelled,
                  !sleepTimer.endOfTrack,
                  activeAudioItem?.id == trackID else { return }

            let nextIsExtended = nextLocalURL.map {
                AudioFormatSupport.requiresExtendedDecoder(badge: nextTrack.badge, url: $0)
            } ?? false
            let usableNextLocal: URL? = nextIsExtended ? nil : nextLocalURL

            // Resolve/upgrade current track onto RingBuffer when DJ Automix is active and a local file is available.
            var currentLocalURL: URL? = audioEngine.resolvedLocalEngineURL
            if currentLocalURL == nil, let raw = currentTrack.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
                currentLocalURL = url
            }
            if currentLocalURL == nil, let cSid = currentSrcID {
                currentLocalURL = downloads.localMediaURL(sourceID: cSid, itemID: currentTrack.id)
            }
            if currentLocalURL == nil {
                currentLocalURL = await AudioStreamCache.shared.cachedURL(for: currentTrack, qualityTag: qTag)
            }
            if !audioEngine.isUsingLocalDSPEngine && isDJAutomix && usableNextLocal != nil {
                if currentLocalURL == nil {
                    let curDirect = await resolveDirectStreamURLIfNeeded(for: currentTrack, sourceIDKey: currentSrcKey)
                    if let curDirect, !HLSAdCleaner.isHLSURL(curDirect) {
                        currentLocalURL = await AudioStreamCache.shared.cacheInBackground(
                            item: currentTrack,
                            sourceIDKey: currentSrcKey,
                            resolvedDirectURL: curDirect,
                            qualityTag: qTag
                        )
                    }
                }
                if let currentLocalURL, !Task.isCancelled, activeAudioItem?.id == trackID {
                    await audioEngine.ensureLocalStudioEngine(localURL: currentLocalURL, originalItem: currentTrack)
                }
            }

            // Analyze intro/outro cue points & gated ReplayGain off MainActor for local files.
            var currentOutroCue: Double = 0
            if isDJAutomix, let curLocal = currentLocalURL ?? audioEngine.resolvedLocalEngineURL {
                let cueA = await Task.detached(priority: .utility) {
                    analyzeAudioCuePoints(at: curLocal)
                }.value
                currentOutroCue = cueA.outroCueSeconds
            }
            var nextCue = AudioCueAnalysis(introCueSeconds: 0, outroCueSeconds: 0, replayGainLinear: 1.0, rms: 0.24, peak: 0.92, duration: 0)
            if let localB = usableNextLocal {
                nextCue = await Task.detached(priority: .utility) {
                    analyzeAudioCuePoints(at: localB)
                }.value
            }
            let introOffset = isDJAutomix ? nextCue.introCueSeconds : 0

            guard !Task.isCancelled, activeAudioItem?.id == trackID, !sleepTimer.endOfTrack else { return }

            let fallbackStreamTarget: URL? = usableNextLocal ?? nextDirectURL
            let nextIsDrive = fallbackStreamTarget.map {
                !$0.isFileURL && (DrivePublicResolver.isGoogleDriveDownloadURL($0) || CloudMediaTypeSniffer.isGoogleHTTPSHost($0))
            } ?? false
            // Pre-load dual-AVPlayer fallback when RingBuffer isn't active (skip Drive preload on gapless-only to avoid extra quota calls).
            if !audioEngine.isUsingLocalDSPEngine {
                guard let streamTarget = fallbackStreamTarget,
                      !(nextIsDrive && !isDJAutomix && !isCrossfade) else { return }
                audioEngine.prepareCrossfadeNext(
                    url: streamTarget,
                    itemID: nextTrack.id,
                    title: nextTrack.title,
                    badge: nextTrack.badge,
                    sourceIDKey: nextSrcKey,
                    startOffset: introOffset
                )
            } else if usableNextLocal == nil {
                return
            }

            // Wait during the early pre-arm window until we actually reach the mix point.
            while !Task.isCancelled {
                guard activeAudioItem?.id == trackID,
                      !sleepTimer.endOfTrack,
                      activeAudioRepeatMode != .one,
                      !audioEngine.isAutomixing else { return }
                if audioEngine.playing {
                    let targetEnd = (isDJAutomix && currentOutroCue > 0)
                        ? min(audioEngine.duration, currentOutroCue)
                        : audioEngine.duration
                    let liveRemaining = targetEnd - audioEngine.seconds
                    if liveRemaining <= mixDuration {
                        break
                    }
                }
                try? await Task.compatSleep(milliseconds: 100)
            }

            let modeStillOn = isDJAutomix
                ? audioAutomixEnabled
                : (isCrossfade ? (!audioAutomixEnabled && audioCrossfade > 0.1) : (!audioAutomixEnabled && audioCrossfade <= 0.1 && audioGaplessEnabled))
            guard !Task.isCancelled,
                  modeStillOn,
                  !sleepTimer.endOfTrack,
                  activeAudioRepeatMode != .one,
                  audioEngine.playing,
                  activeAudioItem?.id == trackID,
                  !audioEngine.isAutomixing else { return }

            let liveRemaining = max(0.06, audioEngine.duration - audioEngine.seconds - 0.05)
            let safeMix = min(mixDuration, liveRemaining)
            let showBanner = isDJAutomix || isCrossfade
            if audioEngine.isUsingLocalDSPEngine, let localB = usableNextLocal {
                activeAutomixNextIndex = nextIdx
                audioEngine.startAutomix(
                    nextURL: localB,
                    nextTitle: nextTrack.title,
                    duration: safeMix,
                    deckBOffsetSeconds: introOffset,
                    nextItemID: nextTrack.id,
                    nextRMS: nextCue.rms,
                    nextPeak: nextCue.peak,
                    nextReplayGain: nextCue.replayGainLinear,
                    nextBadge: nextTrack.badge,
                    nextSourceIDKey: nextSrcKey,
                    showBanner: showBanner
                )
                publishBackgroundNowPlaying()
            } else if !audioEngine.isUsingLocalDSPEngine, let streamTarget = fallbackStreamTarget {
                activeAutomixNextIndex = nextIdx
                audioEngine.startAutomix(
                    nextURL: streamTarget,
                    nextTitle: nextTrack.title,
                    duration: safeMix,
                    deckBOffsetSeconds: introOffset,
                    nextItemID: nextTrack.id,
                    nextRMS: nextCue.rms,
                    nextPeak: nextCue.peak,
                    nextReplayGain: nextCue.replayGainLinear,
                    nextBadge: nextTrack.badge,
                    nextSourceIDKey: nextSrcKey,
                    showBanner: showBanner
                )
                publishBackgroundNowPlaying()
            }
        }
    }

    private func completePromotedBackgroundAdvance(to nextIdx: Int) {
        saveBackgroundAudioProgressIfNeeded(force: true)
        guard let entry = backgroundEntry(at: nextIdx) else { return }
        backgroundAdvanceTask?.cancel()
        backgroundPrefetchTask?.cancel()
        backgroundPrefetchTask = nil
        activeAudioDSPCacheTask?.cancel()
        activeAudioDSPCacheTask = nil
        backgroundAutomixTask?.cancel()
        backgroundAutomixTask = nil
        backgroundAutomixArmedTrackID = nil
        activeAutomixNextIndex = nil
        invalidatePeekedShuffleIndex()

        let track = entry.item
        let sid = entry.sourceID
        let trackID = track.id
        activeAudioQueueIndex = nextIdx
        activeAudioSourceID = sid
        activeAudioItem = track
        activeAudioArtwork = nil

        let experience = resolvedAudioExperience(for: track, in: sid)
        let isSpoken = experience.isSpokenWord
        let installedMusic = isSpoken ? [] : allInstalledMusicUpstreams()
        activeLyrics.hydrateInBackground(
            track: track,
            sourceID: sid,
            downloads: downloads,
            installedMusicUpstreams: installedMusic,
            onArtworkLoaded: { [weak self] img, _, _ in
                guard let self, self.activeAudioItem?.id == trackID else { return }
                self.activeAudioArtwork = img
                self.publishBackgroundNowPlaying()
            },
            onLyricsLoaded: { [weak self] in
                guard let self, self.activeAudioItem?.id == trackID else { return }
                self.syncHomeScreenWidgets()
            }
        )
        publishBackgroundNowPlaying()
        syncHomeScreenWidgets(forceImmediate: true)

        guard experience != .liveRadio else { return }
        var playable = track
        if let activeURL = audioEngine.resolvedLocalEngineURL ?? audioEngine.resolvedActiveStreamURL {
            playable.streamURL = activeURL.absoluteString
        }
        scheduleBackgroundCacheAndPrefetchForTrack(
            track: track,
            playable: playable,
            sourceID: sid,
            isSpoken: isSpoken,
            qualityTag: preferredMusicQuality.rawValue
        )
    }

    private func advanceBackgroundAudio() {
        saveBackgroundAudioProgressIfNeeded(force: true)
        if sleepTimer.endOfTrack {
            activeAutomixNextIndex = nil
            audioEngine.cancelAutomix()
            audioEngine.pause()
            sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
            publishBackgroundNowPlaying()
            return
        }
        if activeAudioRepeatMode == .one, let track = activeAudioItem {
            playBackgroundTrack(track, seek: 0)
            return
        }
        guard let idx = resolvedNextBackgroundIndex() else {
            audioEngine.pause()
            publishBackgroundNowPlaying()
            return
        }
        advanceBackgroundTo(index: idx, seek: 0)
    }

    private func advanceBackgroundTo(index idx: Int, seek: Double) {
        saveBackgroundAudioProgressIfNeeded(force: true)
        guard let entry = backgroundEntry(at: idx) else {
            audioEngine.pause()
            publishBackgroundNowPlaying()
            return
        }
        invalidatePeekedShuffleIndex()
        activeAudioQueueIndex = idx
        activeAudioSourceID = entry.sourceID
        activeAudioItem = entry.item
        playBackgroundTrack(entry.item, seek: seek)
    }

    // MARK: - Public Global Music Playback, Customizable Widget CRUD & System Music/Lyrics PiP

    func playNextAudioTrack() {
        guard let idx = resolvedNextBackgroundIndex() else { return }
        advanceBackgroundTo(index: idx, seek: 0)
    }

    func playPreviousAudioTrack() {
        if audioEngine.effectiveAudioSeconds > 3.5 {
            audioEngine.seek(to: 0)
            publishBackgroundNowPlaying()
            return
        }
        guard let idx = resolvedPreviousBackgroundIndex() else { return }
        advanceBackgroundTo(index: idx, seek: 0)
    }

    func startMusicPlaybackFromWidget(sourceID: SourceID, item: CatalogItem, openPlayer: Bool = false) {
        if activeAudioItem?.id == item.id && activeAudioSourceID == sourceID && audioEngine.hasActiveSession {
            if openPlayer {
                presentMiniPlayer = true
            } else {
                AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
                audioEngine.toggle()
                publishBackgroundNowPlaying()
            }
            return
        }
        let catalogAudio = source(byID: sourceID)?.catalog.filter { $0.kind == .music } ?? [item]
        let queue = catalogAudio.contains(where: { $0.id == item.id }) ? catalogAudio : ([item] + catalogAudio)
        let idx = queue.firstIndex(where: { $0.id == item.id }) ?? 0
        activeAudioSourceID = sourceID
        activeAudioItem = item
        activeAudioQueue = queue
        activeAudioQueueEntries = queue.map { AudioQueueEntry(sourceID: sourceID, item: $0) }
        activeAudioQueueIndex = idx
        audioShuffleOrder = []
        invalidatePeekedShuffleIndex()
        if openPlayer {
            presentMiniPlayer = true
        }
        playBackgroundTrack(item, seek: 0)
    }

    func upsertMusicWidget(_ config: MusicWidgetConfig) {
        var sanitized = config
        sanitized.family = sanitized.style.family
        if !sanitized.style.supportedSizes.contains(sanitized.size) {
            sanitized.size = sanitized.style.defaultSize
        }
        if let idx = musicWidgets.firstIndex(where: { $0.id == sanitized.id }) {
            musicWidgets[idx] = sanitized
        } else {
            musicWidgets.append(sanitized)
        }
        syncHomeScreenWidgets(forceImmediate: true)
        persistSoon()
    }

    func removeMusicWidget(id: String) {
        musicWidgets.removeAll { $0.id == id }
        syncHomeScreenWidgets(forceImmediate: true)
        persistSoon()
    }

    func moveMusicWidgets(from source: IndexSet, to destination: Int) {
        musicWidgets.move(fromOffsets: source, toOffset: destination)
        syncHomeScreenWidgets(forceImmediate: true)
        persistSoon()
    }

    func activeHomeMusicWidget() -> MusicWidgetConfig {
        return musicWidgets.first(where: { $0.family == .musicCard })
            ?? musicWidgets.first
            ?? MusicWidgetConfig(family: .musicCard, style: .cdCrystal, size: .medium, surface: .albumTinted, accentMode: .albumAuto)
    }

    /// Publishes the latest Now Playing metadata, downsampled `<= 240px` artwork, and bounded `<= 35` upcoming
    /// time-synced lyric cues into the shared App Group container so iOS Home Screen & Lock Screen widgets stay live.
    func syncHomeScreenWidgets(forceImmediate: Bool = false) {
        let track = activeAudioItem
        if let track, let sid = activeAudioSourceID,
           isHistoryExcluded(sourceID: sid, itemID: ItemID(rawValue: track.id), item: track) {
            clearWidgetSnapshot()
            return
        }
        // Never overwrite a valid previously-synced track snapshot with an empty idle placeholder at cold launch
        // before any track has been played or explicitly dismissed.
        if track == nil && lastWidgetTrackID.isEmpty && !forceImmediate {
            return
        }
        let trackID = track?.id ?? ""
        let title = track?.title ?? (activeLyrics.title.isEmpty ? "Chưa phát bài hát nào" : activeLyrics.title)
        let artist = track?.artist ?? track?.subtitle ?? (activeLyrics.artist.isEmpty ? "Mở Meine để bắt đầu nghe nhạc" : activeLyrics.artist)
        let sourceName: String = {
            if let sid = activeAudioSourceID, let src = source(byID: sid) {
                return src.name
            }
            return "Meine Music"
        }()
        let isPlaying = audioEngine.playing
        let elapsed = max(0, audioEngine.effectiveAudioSeconds)
        let duration = max(0, audioEngine.duration)
        let palette = activeLyrics.artworkPalette
        let accentHex = (palette.first ?? theme.filledAccentColor).toHexString()
        let secondaryHex = (palette.dropFirst().first ?? palette.first ?? Color(hex: "#EC4899")).toHexString()

        let lyricsDisabled = !trackID.isEmpty && isLyricsDisabled(forTrackID: trackID)
        let offset = activeLyrics.timeOffset
        var widgetCues: [MeineWidgetLyricCue] = []
        var curLine = ""
        var curTrans = ""
        var nextLine = ""

        if !lyricsDisabled && !activeLyrics.lines.isEmpty {
            let lines = activeLyrics.lines
            let isSynced = activeLyrics.syncMode != .unsynced
            if isSynced {
                let effectiveT = elapsed + offset
                var activeIdx = 0
                for (idx, line) in lines.enumerated() {
                    if line.time <= effectiveT + 0.15 {
                        activeIdx = idx
                    } else {
                        break
                    }
                }
                let startSlice = max(0, activeIdx)
                var lastAddedTime: Double = -.greatestFiniteMagnitude
                for idx in startSlice..<lines.count {
                    guard widgetCues.count < 35 else { break }
                    let line = lines[idx]
                    let cleanText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleanText.isEmpty else { continue }
                    let adjustedTime = max(0, line.time - offset)
                    if widgetCues.isEmpty || (adjustedTime - lastAddedTime) >= 1.5 {
                        let trans: String? = activeLyrics.showAITranslation
                            ? (activeLyrics.aiTranslations[line.id] ?? line.translation)
                            : nil
                        widgetCues.append(MeineWidgetLyricCue(time: adjustedTime, text: cleanText, translation: trans))
                        lastAddedTime = adjustedTime
                    }
                }
                if lines.indices.contains(activeIdx) {
                    curLine = lines[activeIdx].text
                    if activeLyrics.showAITranslation {
                        curTrans = activeLyrics.aiTranslations[lines[activeIdx].id] ?? lines[activeIdx].translation ?? ""
                    }
                    if activeIdx + 1 < lines.count {
                        nextLine = lines[activeIdx + 1].text
                    }
                }
            } else {
                curLine = lines.first?.text ?? ""
                nextLine = lines.dropFirst().first?.text ?? ""
            }
        }

        let artwork = activeAudioArtwork
        let artSig = artwork.map { "\(trackID):\(ObjectIdentifier($0).hashValue)" } ?? "\(trackID):none"
        let artworkChanged = artSig != lastWidgetArtworkSignature
        if artworkChanged {
            lastWidgetArtworkSignature = artSig
            widgetArtworkRevision &+= 1
        }
        let rev = widgetArtworkRevision
        let importantTransition = forceImmediate || (trackID != lastWidgetTrackID) || (isPlaying != lastWidgetWasPlaying) || artworkChanged
        lastWidgetTrackID = trackID
        lastWidgetWasPlaying = isPlaying

        let snapshot = MeineWidgetPlaybackSnapshot(
            trackID: trackID,
            title: title,
            artist: artist,
            album: track?.subtitle ?? "",
            sourceName: sourceName,
            isPlaying: isPlaying,
            elapsedSeconds: elapsed,
            durationSeconds: duration,
            snapshotDate: Date(),
            accentHex: accentHex,
            secondaryHex: secondaryHex,
            hasArtworkFile: artwork != nil,
            artworkRevision: rev,
            lyricCues: widgetCues,
            currentLyricLine: curLine,
            nextLyricLine: nextLine,
            currentLyricTranslation: curTrans,
            activeCardStyleRaw: activeHomeMusicWidget().style.rawValue
        )

        // Write the compact JSON snapshot synchronously first (<0.5ms) on immediate transitions so swiping straight
        // to the Home Screen NEVER races against app suspension before WidgetKit reads the new track!
        if forceImmediate && !artworkChanged {
            MeineWidgetAppGroup.saveSnapshot(snapshot, artworkJPEG: nil, removeArtwork: false)
            lastWidgetReloadAt = Date()
            widgetReloadTask?.cancel()
            widgetReloadTask = nil
            MeineWidgetAppGroup.reloadAllMeineWidgets()
            return
        }

        let capturedArtwork = artworkChanged ? artwork : nil
        let shouldRemoveArtwork = artworkChanged && artwork == nil
        let previousWrite = widgetWriteTask
        final class BGTaskBox: @unchecked Sendable {
            let lock = NSLock()
            var id: UIBackgroundTaskIdentifier = .invalid
            func finish() {
                let toEnd: UIBackgroundTaskIdentifier = lock.withLock {
                    let cur = id
                    id = .invalid
                    return cur
                }
                if toEnd != .invalid {
                    Task { @MainActor in
                        UIApplication.shared.endBackgroundTask(toEnd)
                    }
                }
            }
        }
        let bgBox = BGTaskBox()
        let startedID = UIApplication.shared.beginBackgroundTask(withName: "MeineWidgetSync") {
            bgBox.finish()
        }
        bgBox.lock.withLock { bgBox.id = startedID }

        widgetWriteTask = Task(priority: .userInitiated) { [weak self] in
            defer { bgBox.finish() }
            // Serialize writes so an older artwork downsample can never overwrite a newer track snapshot
            await previousWrite?.value
            guard !Task.isCancelled else { return }
            let jpegData: Data? = capturedArtwork.flatMap { Self.downsampleWidgetArtworkJPEG($0, maxPixelDimension: 240) }
            guard !Task.isCancelled else { return }
            MeineWidgetAppGroup.saveSnapshot(snapshot, artworkJPEG: jpegData, removeArtwork: shouldRemoveArtwork)

            await MainActor.run { [weak self] in
                guard let self else { return }
                let now = Date()
                if importantTransition && now.timeIntervalSince(self.lastWidgetReloadAt) >= 0.25 {
                    self.lastWidgetReloadAt = now
                    self.widgetReloadTask?.cancel()
                    self.widgetReloadTask = nil
                    MeineWidgetAppGroup.reloadAllMeineWidgets()
                } else if self.widgetReloadTask == nil || importantTransition {
                    self.widgetReloadTask?.cancel()
                    self.widgetReloadTask = Task { @MainActor [weak self] in
                        try? await Task.compatSleep(milliseconds: importantTransition ? 250 : 650)
                        guard !Task.isCancelled, let self else { return }
                        self.lastWidgetReloadAt = Date()
                        self.widgetReloadTask = nil
                        MeineWidgetAppGroup.reloadAllMeineWidgets()
                    }
                }
            }
        }
    }

    /// Forces an immediate artwork+metadata flush and verifies shared container round-trip for Widget Studio diagnostics.
    @discardableResult
    func forceWidgetSyncNow() -> String {
        lastWidgetArtworkSignature = ""
        syncHomeScreenWidgets(forceImmediate: true)
        if let gid = MeineWidgetAppGroup.activeAppGroupID {
            let trackLabel = activeAudioItem?.title ?? "Chưa phát bài hát"
            return "Đã đồng bộ \"\(trackLabel)\" qua \(gid)"
        }
        return MeineWidgetAppGroup.diagnosticsSummary()
    }

    private nonisolated static func downsampleWidgetArtworkJPEG(_ image: UIImage, maxPixelDimension: CGFloat) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let maxSide = max(size.width, size.height)
        let scale = maxSide > maxPixelDimension ? (maxPixelDimension / maxSide) : 1.0
        let targetSize = CGSize(
            width: max(1, (size.width * scale).rounded()),
            height: max(1, (size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: 0.72)
    }

    func installGlobalMusicRemoteCommands() {
        MediaRemoteCoordinator.shared.register(
            owner: .music,
            handlers: MediaRemoteCoordinator.Handlers(
                onPlay: { [weak self] in
                    guard let self else { return }
                    AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
                    MediaRemoteCoordinator.shared.activate(.music)
                    self.audioEngine.resume()
                    self.publishBackgroundNowPlaying()
                },
                onPause: { [weak self] in
                    guard let self else { return }
                    self.saveBackgroundAudioProgressIfNeeded(force: true)
                    self.audioEngine.pause()
                    self.publishBackgroundNowPlaying()
                },
                onToggle: { [weak self] in
                    guard let self else { return }
                    if !self.audioEngine.playing {
                        AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
                        MediaRemoteCoordinator.shared.activate(.music)
                    } else {
                        self.saveBackgroundAudioProgressIfNeeded(force: true)
                    }
                    self.audioEngine.toggle()
                    self.publishBackgroundNowPlaying()
                },
                onNext: { [weak self] in
                    self?.playNextAudioTrack()
                },
                onPrevious: { [weak self] in
                    self?.playPreviousAudioTrack()
                },
                onSeek: { [weak self] target in
                    guard let self else { return }
                    self.audioEngine.seek(to: target)
                    self.saveBackgroundAudioProgressIfNeeded(force: true)
                    self.publishBackgroundNowPlaying()
                },
                onSkipBackward: { [weak self] delta in
                    guard let self else { return }
                    let step = delta > 0 ? delta : 15.0
                    self.audioEngine.seek(to: max(0, self.audioEngine.effectiveAudioSeconds - step))
                    self.saveBackgroundAudioProgressIfNeeded(force: true)
                    self.publishBackgroundNowPlaying()
                },
                onSkipForward: { [weak self] delta in
                    guard let self else { return }
                    let step = delta > 0 ? delta : 30.0
                    let dur = self.audioEngine.duration
                    let raw = self.audioEngine.effectiveAudioSeconds + step
                    self.audioEngine.seek(to: dur > 0 ? min(dur, raw) : raw)
                    self.saveBackgroundAudioProgressIfNeeded(force: true)
                    self.publishBackgroundNowPlaying()
                },
                preferSkipIntervals: { [weak self] in
                    guard let self, let track = self.activeAudioItem else { return false }
                    let exp = self.resolvedAudioExperience(for: track, in: self.activeAudioSourceID)
                    return exp.isSpokenWord && exp != .liveRadio
                }
            )
        )
        if MediaRemoteCoordinator.shared.activeOwner == .none {
            MediaRemoteCoordinator.shared.activate(.music)
        }
    }

    private func playBackgroundTrack(_ track: CatalogItem, seek: Double = 0) {
        backgroundAdvanceTask?.cancel()
        backgroundPrefetchTask?.cancel()
        backgroundPrefetchTask = nil
        activeAudioDSPCacheTask?.cancel()
        activeAudioDSPCacheTask = nil
        backgroundAutomixTask?.cancel()
        backgroundAutomixArmedTrackID = nil
        activeAutomixNextIndex = nil
        invalidatePeekedShuffleIndex()
        audioEngine.cancelAutomix()
        cinemaSession.stopPiPIfActive()
        ShortsPlayerPool.shared.stopPiPIfActive()
        AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
        MediaRemoteCoordinator.shared.activate(.music)
        MediaRemoteCoordinator.shared.refreshCommands()

        let trackID = track.id
        let sid = activeAudioSourceID ?? sources.first?.id ?? Self.cloudTransientSourceID
        let experience = resolvedAudioExperience(for: track, in: sid)
        let isSpoken = experience.isSpokenWord
        activeAudioArtwork = nil

        // Hydrate artwork + lyrics in background; for spoken-word audio skip external MusicFree lyrics APIs while still loading attached .lrc/.vtt subtitles!
        let installedMusic = isSpoken ? [] : allInstalledMusicUpstreams()
        activeLyrics.hydrateInBackground(
            track: track,
            sourceID: sid,
            downloads: downloads,
            installedMusicUpstreams: installedMusic,
            onArtworkLoaded: { [weak self] img, _, _ in
                guard let self, self.activeAudioItem?.id == trackID else { return }
                self.activeAudioArtwork = img
                self.publishBackgroundNowPlaying()
            },
            onLyricsLoaded: { [weak self] in
                guard let self, self.activeAudioItem?.id == trackID else { return }
                self.syncHomeScreenWidgets()
            }
        )
        syncHomeScreenWidgets(forceImmediate: true)

        backgroundAdvanceTask = Task {
            let preferredQ = preferredMusicQuality
            let offlineHLS = downloads.localHLSPlaylistURL(sourceID: sid, itemID: trackID)
            let offlineURL = downloads.localMediaURL(sourceID: sid, itemID: trackID)
            let cachedLocal: URL?
            if let offlineHLS, let loopback = await LocalMediaHeaderProxy.shared.offlineHLSURL(forLocalPlaylist: offlineHLS) {
                cachedLocal = loopback
            } else if let offlineURL {
                cachedLocal = offlineURL
            } else {
                cachedLocal = await AudioStreamCache.shared.cachedURL(for: track, qualityTag: preferredQ.rawValue)
            }
            guard !Task.isCancelled, activeAudioItem?.id == trackID else { return }
            var playable = track
            let musicSchemeRaw: String? = MeineMusicUpstreamEngine.isTrackScheme(track.streamURL)
                ? track.streamURL
                : (MeineMusicUpstreamEngine.isTrackScheme(track.detailURL) ? track.detailURL : nil)
            let vbookChapRaw: String? = {
                if let s = track.streamURL, s.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(s) { return s }
                if let d = track.detailURL, d.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(d) { return d }
                return nil
            }()
            let hentaiParkAudioRaw: String? = {
                if let s = track.streamURL, s.hasPrefix("hentaipark://audio|") { return s }
                if let d = track.detailURL, d.hasPrefix("hentaipark://audio|") { return d }
                return nil
            }()
            let directHTTPAudioURL: String? = {
                guard let raw = track.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !raw.isEmpty else { return nil }
                let low = raw.lowercased()
                guard low.hasPrefix("http://") || low.hasPrefix("https://") else { return nil }
                return raw
            }()
            let isDirectAudioExtension: (String) -> Bool = { raw in
                let low = raw.lowercased()
                let noQuery = low.components(separatedBy: "?").first?.components(separatedBy: "#").first ?? low
                return [".mp3", ".m4a", ".wav", ".flac", ".aac", ".ogg", ".opus", ".m3u8"].contains { noQuery.hasSuffix($0) }
            }

            if let cachedLocal {
                playable.streamURL = cachedLocal.absoluteString
            } else if let musicSchemeRaw {
                let allMusic = allInstalledMusicUpstreams()
                guard let resolvedMusic = await MeineMusicUpstreamEngine.resolveTrackStream(
                    trackURL: musicSchemeRaw,
                    preferredQuality: preferredQ,
                    installedUpstreams: allMusic,
                    forceRefresh: false
                ), let resolvedURL = MediaLocator.url(for: resolvedMusic.streamURL) else {
                    guard !Task.isCancelled, activeAudioItem?.id == trackID else { return }
                    showHUD("Không lấy được luồng phát nhạc từ plugin")
                    return
                }
                guard !Task.isCancelled, activeAudioItem?.id == trackID else { return }
                if !resolvedMusic.headers.isEmpty {
                    let allowHTTP = resolvedURL.scheme?.lowercased() == "http"
                    if let h = resolvedURL.host {
                        CloudHTTPAuthRegistry.shared.register(host: h, headers: resolvedMusic.headers, allowHTTP: allowHTTP, sourceID: sid.rawValue)
                    }
                    CloudHTTPAuthRegistry.shared.register(urlPrefix: resolvedMusic.streamURL, headers: resolvedMusic.headers, sourceID: sid.rawValue)
                }
                playable.streamURL = resolvedMusic.streamURL
                activeLyrics.updateStreamMetadata(
                    trackID: trackID,
                    quality: resolvedMusic.actualQuality,
                    provider: resolvedMusic.providerName,
                    isPreview: resolvedMusic.isPreview
                )
            } else if let vbookChapRaw {
                VaxUpstreamEngine.clearResolveDiagnostic()
                // `resolvePlayableTrack` delegates directly to `resolvePlayableTrackDetailed`; call detailed once to
                // inspect primary stream, direct HTTP(S) mirror fallbacks, and web-only diagnostics without a duplicate run.
                let detailed = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: vbookChapRaw)
                guard !Task.isCancelled, activeAudioItem?.id == trackID else { return }
                let resolved: (streamURL: String, headers: [String: String], mirrors: [String])? = {
                    guard let detailed else { return nil }
                    if let primary = detailed.streamURL, !primary.isEmpty {
                        return (primary, detailed.headers, detailed.mirrors)
                    }
                    if let mirrorURL = detailed.mirrors.first(where: {
                        let low = $0.lowercased()
                        return low.hasPrefix("http://") || low.hasPrefix("https://")
                    }) {
                        let hdrs = detailed.mirrorHeaders[mirrorURL] ?? detailed.headers
                        return (mirrorURL, hdrs, detailed.mirrors.filter { $0 != mirrorURL })
                    }
                    if let webAudio = detailed.webCandidates.first(where: { cand in
                        guard let u = cand.url?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
                        let low = u.lowercased()
                        return (low.hasPrefix("http://") || low.hasPrefix("https://")) && isDirectAudioExtension(u)
                    }), let webAudioURL = webAudio.url?.trimmingCharacters(in: .whitespacesAndNewlines) {
                        let hdrs = webAudio.headers.isEmpty ? detailed.headers : webAudio.headers
                        return (webAudioURL, hdrs, detailed.mirrors)
                    }
                    return nil
                }()
                if let resolved, !resolved.streamURL.isEmpty {
                    playable.streamURL = resolved.streamURL
                    if !resolved.headers.isEmpty {
                        playable.httpHeaders = resolved.headers
                        if let resolvedURL = MediaLocator.url(for: resolved.streamURL) {
                            let allowHTTP = resolvedURL.scheme?.lowercased() == "http"
                            if let h = resolvedURL.host {
                                CloudHTTPAuthRegistry.shared.register(host: h, headers: resolved.headers, allowHTTP: allowHTTP, sourceID: sid.rawValue)
                            }
                            CloudHTTPAuthRegistry.shared.register(urlPrefix: resolved.streamURL, headers: resolved.headers, sourceID: sid.rawValue)
                        }
                    }
                    if !resolved.mirrors.isEmpty {
                        playable.mirrors = resolved.mirrors
                    }
                } else if let detailed, !detailed.webCandidates.isEmpty {
                    showHUD("Nguồn âm thanh chỉ hỗ trợ phát qua trình phát Web")
                    return
                } else {
                    if let diag = VaxUpstreamEngine.takeLastResolveDiagnostic(), !diag.isEmpty {
                        showHUD("Không lấy được luồng âm thanh: \(diag)")
                    } else {
                        showHUD("Không lấy được luồng âm thanh từ nguồn này")
                    }
                    return
                }
            } else if let hentaiParkAudioRaw {
                if let direct = directHTTPAudioURL, isDirectAudioExtension(direct) {
                    playable.streamURL = direct
                } else {
                    let resolved = await HentaiParkUpstreamEngine.resolveAudioStream(audioSchemeURL: hentaiParkAudioRaw)
                    guard !Task.isCancelled, activeAudioItem?.id == trackID else { return }
                    if let resolved, !resolved.streamURL.isEmpty {
                        playable.streamURL = resolved.streamURL
                        if !resolved.headers.isEmpty {
                            playable.httpHeaders = resolved.headers
                            if let resolvedURL = MediaLocator.url(for: resolved.streamURL) {
                                let allowHTTP = resolvedURL.scheme?.lowercased() == "http"
                                if let h = resolvedURL.host {
                                    CloudHTTPAuthRegistry.shared.register(host: h, headers: resolved.headers, allowHTTP: allowHTTP, sourceID: sid.rawValue)
                                }
                                CloudHTTPAuthRegistry.shared.register(urlPrefix: resolved.streamURL, headers: resolved.headers, sourceID: sid.rawValue)
                            }
                        }
                    } else if let direct = directHTTPAudioURL {
                        playable.streamURL = direct
                    } else {
                        showHUD("Không lấy được luồng âm thanh ASMR/Voice từ nguồn này")
                        return
                    }
                }
            } else if let linkedDeferred = downloads.linkedPlaybackDeferredURL(sourceID: sid, itemID: trackID) {
                playable.streamURL = linkedDeferred.absoluteString
            }
            if isSpoken {
                audioEngine.applyAudioMode(
                    spatial: .normal,
                    speed: .normal,
                    vibe: .none,
                    ambientLayer: .none,
                    ambientLevel: 0
                )
                audioEngine.applySpokenWordProfile(
                    enabled: true,
                    rate: spokenWordPlaybackRate,
                    presetRaw: spokenWordPresetRaw,
                    smartVoiceBoost: spokenWordSmartVoiceBoost,
                    trimSilence: spokenWordTrimSilence
                )
            } else {
                audioEngine.applySpokenWordProfile(
                    enabled: false,
                    rate: 1.0,
                    presetRaw: "off",
                    smartVoiceBoost: false,
                    trimSilence: false
                )
                audioEngine.applyAudioMode(
                    spatial: audioSpatialMode,
                    speed: audioSpeedPreset,
                    vibe: audioVibeMode,
                    ambientLayer: audioAmbientLayer,
                    ambientLevel: audioAmbientLevel
                )
            }
            let effectiveSeek: Double = {
                if seek > 0 { return seek }
                if isSpoken, experience != .liveRadio,
                   let snap = progress(for: MediaRef(sourceID: sid, itemID: ItemID(rawValue: trackID), kind: .music)),
                   case .music(let savedSec, _, _, _, let savedDur) = snap.payload,
                   savedSec >= 5.0 {
                    if let d = savedDur, d > 0 {
                        let ratio = ResumePolicy.effectiveAudioCompletionRatio(forDuration: d)
                        if (savedSec / d) < ratio { return savedSec }
                    } else {
                        return savedSec
                    }
                }
                return seek
            }()
            audioEngine.play(item: playable, seek: effectiveSeek, bands: isSpoken ? Array(repeating: 0, count: 10) : audioBands, bass: isSpoken ? 0 : audioBassBoost, replayGain: isSpoken ? false : audioReplayGainEnabled, sourceIDKey: sid.rawValue) { [weak self] msg in
                self?.showHUD(msg)
            }
            publishBackgroundNowPlaying()
            guard experience != .liveRadio else { return }
            scheduleBackgroundCacheAndPrefetchForTrack(
                track: track,
                playable: playable,
                sourceID: sid,
                isSpoken: isSpoken,
                qualityTag: preferredQ.rawValue
            )
        }
    }

    private func scheduleBackgroundCacheAndPrefetchForTrack(
        track: CatalogItem,
        playable: CatalogItem,
        sourceID sid: SourceID,
        isSpoken: Bool,
        qualityTag qTag: String
    ) {
        let trackID = track.id
        let prevItem = resolvedPreviousBackgroundIndex().flatMap { $0 != activeAudioQueueIndex ? backgroundEntry(at: $0)?.item : nil }
        let followingEntry = resolvedNextBackgroundIndex().flatMap { backgroundEntry(at: $0) }
        pinAudioCacheNeighbors(prev: prevItem, current: track, next: followingEntry?.item)

        let automixOn = !isSpoken && audioAutomixEnabled
        let trackURL = playable.streamURL.flatMap(MediaLocator.url)
        let isGoogleDriveTrack = trackURL.map {
            !$0.isFileURL && (DrivePublicResolver.isGoogleDriveDownloadURL($0) || CloudMediaTypeSniffer.isGoogleHTTPSHost($0))
        } ?? false
        let isCloudTrack = trackURL.map {
            !$0.isFileURL && (CloudDriveResolver.isDeferredCloudURL($0) || DrivePublicResolver.isGoogleDriveDownloadURL($0) || CloudMediaTypeSniffer.isCloudHost($0))
        } ?? false
        let directURLForCache: URL? = (trackURL?.isFileURL == true) ? nil : trackURL

        backgroundPrefetchTask?.cancel()
        backgroundPrefetchTask = Task(priority: .utility) { [weak self] in
            try? await Task.compatSleep(milliseconds: 1200)
            guard !Task.isCancelled else { return }
            let (needsLocalFile, tooLongForCache, alreadyLocal) = await MainActor.run { [weak self] () -> (Bool, Bool, Bool) in
                guard let self, self.activeAudioItem?.id == trackID else { return (false, true, true) }
                let dur = self.audioEngine.duration
                let longTrack = isSpoken && (dur <= 0 || dur > 35 * 60)
                // Never trigger a duplicate whole-file Drive/audiobook download solely for Automix while streaming!
                let needs = self.audioEngine.requiresLocalEngineFallback || (automixOn && !isGoogleDriveTrack)
                return (needs, longTrack, self.audioEngine.isUsingLocalDSPEngine)
            }
            if !alreadyLocal && !tooLongForCache && (needsLocalFile || (!isSpoken && !isCloudTrack)) {
                let saved = await AudioStreamCache.shared.cacheInBackground(
                    item: track,
                    sourceIDKey: sid.rawValue,
                    resolvedDirectURL: directURLForCache,
                    qualityTag: qTag
                )
                guard !Task.isCancelled else { return }
                if let saved {
                    await MainActor.run { [weak self] in
                        guard let self, self.activeAudioItem?.id == trackID else { return }
                        if self.audioEngine.requiresLocalEngineFallback {
                            Task { await self.audioEngine.upgradeToLocalDSPIfNeeded(localURL: saved, originalItem: playable) }
                        } else if automixOn {
                            Task { await self.audioEngine.ensureLocalStudioEngine(localURL: saved, originalItem: playable) }
                        }
                    }
                }
            }
            guard !Task.isCancelled, !isSpoken, let followingEntry, followingEntry.item.id != track.id else { return }
            let nextItem = followingEntry.item
            let nextSrcKey = followingEntry.sourceID.rawValue
            var nextResolvedURL: URL? = nil
            if AudioStreamCache.isVirtualTrackScheme(nextItem.streamURL) || AudioStreamCache.isVirtualTrackScheme(nextItem.detailURL) {
                let alreadyCached = await AudioStreamCache.shared.cachedURL(for: nextItem, qualityTag: qTag) != nil
                if !alreadyCached, let self, self.activeAudioItem?.id == trackID {
                    nextResolvedURL = await self.resolveDirectStreamURLIfNeeded(for: nextItem, sourceIDKey: nextSrcKey)
                }
            }
            guard !Task.isCancelled else { return }
            await AudioStreamCache.shared.prefetchNext(
                item: nextItem,
                sourceIDKey: nextSrcKey,
                resolvedDirectURL: nextResolvedURL,
                qualityTag: qTag
            )
        }
    }

    func publishBackgroundNowPlaying() {
        guard let track = activeAudioItem else { return }
        if MediaRemoteCoordinator.shared.activeOwner == .music || (!cinemaSession.isPiPActive && !ShortsPlayerPool.shared.isPiPActive) {
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: track.title,
                MPMediaItemPropertyArtist: track.artist ?? track.subtitle,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: audioEngine.effectiveAudioSeconds,
                MPMediaItemPropertyPlaybackDuration: audioEngine.duration,
                MPNowPlayingInfoPropertyPlaybackRate: audioEngine.playing ? Double(audioEngine.effectiveVarispeedRate) : 0.0
            ]
            if let art = activeAudioArtwork {
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: art.size) { _ in art }
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
        syncHomeScreenWidgets()
    }

    private var themeChangeCancellable: AnyCancellable?

    init() {
        // v5.28 Clean Slate: zero built-in default sources; users paste/add only the sources they want!
        sources = []
        presets = AIPresetTemplate.defaultLibrary()
        themeChangeCancellable = theme.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        audioEngine.onHUDMessage = { [weak self] msg in
            self?.showHUD(msg)
        }
        audioEngine.onTrackDidFinish = { [weak self] in
            guard let self, !self.isAudioPlayerVisible else { return }
            self.audioEngine.shouldAdvance = false
            self.advanceBackgroundAudio()
        }
        audioEngine.onRefreshExpiredCloudItem = { [weak self] sourceIDKey, itemID, titleHint in
            guard let self else { return nil }
            return await self.refreshExpiredCloudItem(sourceIDKey: sourceIDKey, itemID: itemID, titleHint: titleHint)
        }
        MeineWidgetCommandRouter.shared.register { [weak self] cmd in
            guard let self else { return }
            switch cmd {
            case .togglePlayPause:
                if !self.audioEngine.playing {
                    AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
                    MediaRemoteCoordinator.shared.activate(.music)
                }
                self.audioEngine.toggle()
                self.publishBackgroundNowPlaying()
            case .nextTrack:
                self.playNextAudioTrack()
            case .previousTrack:
                self.playPreviousAudioTrack()
            }
        }
        downloads.activeLinkedProfileProvider = { [weak self] in
            self?.activeLinkedStorageProfile
        }
        downloads.linkedProfileLookup = { [weak self] id in
            self?.linkedStorageProfiles.first(where: { $0.id == id })
        }
        localTTSObserver = NotificationCenter.default.addObserver(
            forName: LocalAIModelManager.didActivateLocalTTSNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let providerID = note.userInfo?["providerID"] as? String
            let voiceID = note.userInfo?["voiceID"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let providerID, !providerID.isEmpty {
                    self.activeTTSProviderID = providerID
                }
                if let voiceID, !voiceID.isEmpty {
                    self.novelAIVoiceOverride = voiceID
                    self.cinemaDefaults.subtitleDubbingAIVoiceOverride = voiceID
                }
                self.novelReaderDefaults.ttsUseGateway = true
                self.cinemaDefaults.subtitleDubbingUseAI = true
                UserDefaults.standard.set(false, forKey: "meine.tts.userForcedSystem")
                self.persistSoon()
            }
        }
        downloads.sourceNameLookup = { [weak self] sid in
            self?.source(byID: sid)?.name ?? "Meine"
        }
        downloads.sourceLookup = { [weak self] sid in
            self?.source(byID: sid)
        }
        downloads.allMusicUpstreamsProvider = { [weak self] in
            self?.allInstalledMusicUpstreams() ?? []
        }
        // Load persisted library Phase 1 (<15ms) before Frame 1 renders so the user never sees a SampleCatalog flash.
        restoreTabMenuPreferences()
        memoryWarningObserverToken = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.recentSnapshotsCache = nil
                // Evict inactive browse states and cap in-memory translated chapters under RAM pressure
                let keepKey = self.activeHomeSourceID ?? ""
                if self.browseStates.count > 2 {
                    self.browseStates = self.browseStates.filter { $0.key == keepKey }
                }
                if self.translatedChapters.count > 40 && !self.translatedChaptersDirty {
                    self.translatedChapters.removeAll(keepingCapacity: false)
                    self.translatedChaptersLoaded = false
                }
            }
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            loadPersisted()
            syncShareExtensionTargets()
            installGlobalMusicRemoteCommands()
            if activeAudioItem != nil || MeineWidgetAppGroup.loadSnapshot() == nil {
                syncHomeScreenWidgets(forceImmediate: true)
            }
            Task { @MainActor [weak self] in
                self?.drainShareExtensionInbox()
            }
            Task {
                await AIGatewayClient.shared.setAuthRefreshHandler { [weak self] in
                    guard let self else { return nil }
                    return await self.ensureFreshActiveAIConfig(forceRefresh: true)
                }
            }
        }
    }

    /// Re-hydrates an expiring cloud source on demand (e.g. legacy pre-v5.23 OneDrive/SharePoint/Gofile/Yandex/Alist link returning HTTP 401/403/410),
    /// syncs ALL matching tracks in the active audio queue, bumps `audioQueueRefreshVersion`, and returns the fresh `CatalogItem`.
    func refreshExpiredCloudItem(
        sourceIDKey: String,
        itemID: String,
        titleHint: String? = nil
    ) async -> CatalogItem? {
        let sid = SourceID(rawValue: sourceIDKey)
        guard source(byID: sid) != nil else { return nil }
        let outcome = await updateSource(sid, showFeedback: false)
        guard outcome.succeeded || outcome.itemCount > 0,
              let refreshedSource = source(byID: sid) else {
            return nil
        }

        let byID = Dictionary(refreshedSource.catalog.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        var byTitleKind: [String: [CatalogItem]] = [:]
        for it in refreshedSource.catalog {
            let k = "\(it.kind.rawValue)|\(it.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
            byTitleKind[k, default: []].append(it)
        }

        func matchFresh(for old: CatalogItem) -> CatalogItem? {
            if let direct = byID[old.id] { return direct }
            let k = "\(old.kind.rawValue)|\(old.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
            if let matches = byTitleKind[k], matches.count == 1 {
                return matches[0]
            }
            return nil
        }

        var anyQueueUpdated = false
        if !activeAudioQueueEntries.isEmpty {
            for i in activeAudioQueueEntries.indices where activeAudioQueueEntries[i].sourceID == sid {
                if let fresh = matchFresh(for: activeAudioQueueEntries[i].item) {
                    activeAudioQueueEntries[i].item = fresh
                    anyQueueUpdated = true
                }
            }
        }
        if !activeAudioQueue.isEmpty && activeAudioSourceID == sid {
            for i in activeAudioQueue.indices {
                if let fresh = matchFresh(for: activeAudioQueue[i]) {
                    activeAudioQueue[i] = fresh
                    anyQueueUpdated = true
                }
            }
        }
        if let active = activeAudioItem, activeAudioSourceID == sid, let fresh = matchFresh(for: active) {
            activeAudioItem = fresh
            anyQueueUpdated = true
        }
        if anyQueueUpdated {
            audioQueueRefreshVersion &+= 1
        }

        if let direct = byID[itemID] {
            return direct
        }
        if let hint = titleHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !hint.isEmpty {
            let matches = refreshedSource.catalog.filter {
                $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == hint
            }
            if matches.count == 1 {
                return matches[0]
            }
        }
        return nil
    }

    // MARK: - Linked Download Storage Vault Management

    func saveLinkedStorageProfile(
        _ profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        activate: Bool = true
    ) {
        if let idx = linkedStorageProfiles.firstIndex(where: { $0.id == profile.id }) {
            linkedStorageProfiles[idx] = profile
        } else {
            linkedStorageProfiles.append(profile)
        }
        if let secret, !secret.isEmpty {
            LinkedStorageVault.save(secret, for: profile.id)
        }
        if activate {
            activeLinkedStorageID = profile.id
        }
        CloudDriveResolver.syncLinkedProfiles(linkedStorageProfiles)
        persistSoon()
    }

    func removeLinkedStorageProfile(_ id: String) {
        linkedStorageProfiles.removeAll { $0.id == id }
        LinkedStorageVault.remove(for: id)
        if activeLinkedStorageID == id {
            activeLinkedStorageID = linkedStorageProfiles.first?.id
        }
        CloudDriveResolver.syncLinkedProfiles(linkedStorageProfiles)
        persistSoon()
    }

    func setActiveLinkedStorage(_ id: String?) {
        if let id, linkedStorageProfiles.contains(where: { $0.id == id }) {
            activeLinkedStorageID = id
        } else {
            activeLinkedStorageID = nil
        }
        persistSoon()
    }

    var visibleSources: [SourceManifest] {
        sources.filter { source in
            if sourceRuntimeByID[source.id.rawValue]?.isPaused == true { return false }
            return !source.passwordProtected || unlocked.contains(source.id.rawValue)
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

    func isSourceExcludedFromHistory(_ sourceID: SourceID) -> Bool {
        sourceRuntimeByID[sourceID.rawValue]?.excludeFromHistory == true
    }

    func isUpstreamExcludedFromHistory(sourceID: SourceID, upstreamID: String) -> Bool {
        guard !upstreamID.isEmpty else { return false }
        return sourceRuntimeByID[sourceID.rawValue]?.historyExcludedUpstreamIDs.contains(upstreamID) == true
    }

    func resolvedUpstreamID(for sourceID: SourceID, itemID: ItemID, item: CatalogItem? = nil) -> String? {
        let resolved = item ?? self.item(sourceID: sourceID, itemID: itemID.rawValue)
        if let resolved {
            for tag in resolved.tags where tag.hasPrefix("up:") {
                let candidate = String(tag.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        if let src = source(byID: sourceID) {
            let orderedUpstreams = src.upstreams.sorted { $0.id.count > $1.id.count }
            if let resolved,
               let matched = orderedUpstreams.first(where: { Self.itemMatchesUpstream(resolved, upstreamID: $0.id) }) {
                return matched.id
            }
            let rawID = itemID.rawValue
            if let matched = orderedUpstreams.first(where: { rawID.hasPrefix("\($0.id)-") || rawID.hasPrefix("\($0.id):") }) {
                return matched.id
            }
            if src.upstreams.count == 1 {
                return src.upstreams[0].id
            }
        }
        return nil
    }

    func isHistoryExcluded(
        sourceID: SourceID,
        itemID: ItemID? = nil,
        item: CatalogItem? = nil,
        upstreamID: String? = nil
    ) -> Bool {
        if isSourceExcludedFromHistory(sourceID) {
            return true
        }
        guard let excludedSet = sourceRuntimeByID[sourceID.rawValue]?.historyExcludedUpstreamIDs,
              !excludedSet.isEmpty else {
            return false
        }
        if let upstreamID = upstreamID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !upstreamID.isEmpty,
           excludedSet.contains(upstreamID) {
            return true
        }
        let effectiveItemID = itemID ?? item.map { ItemID(rawValue: $0.id) }
        if let effectiveItemID,
           let resolvedUp = resolvedUpstreamID(for: sourceID, itemID: effectiveItemID, item: item),
           excludedSet.contains(resolvedUp) {
            return true
        }
        if let item {
            for upID in excludedSet where Self.itemMatchesUpstream(item, upstreamID: upID) {
                return true
            }
        }
        if let rawID = effectiveItemID?.rawValue {
            for upID in excludedSet where rawID.hasPrefix("\(upID)-") || rawID.hasPrefix("\(upID):") {
                return true
            }
        }
        return false
    }

    func snapshotMatchesUpstream(_ snap: ProgressSnapshot, upstreamID: String) -> Bool {
        guard !upstreamID.isEmpty else { return false }
        if snap.upstreamID == upstreamID {
            return true
        }
        if let resolved = item(sourceID: snap.ref.sourceID, itemID: snap.ref.itemID.rawValue),
           Self.itemMatchesUpstream(resolved, upstreamID: upstreamID) {
            return true
        }
        let rawID = snap.ref.itemID.rawValue
        return rawID.hasPrefix("\(upstreamID)-") || rawID.hasPrefix("\(upstreamID):")
    }

    func progressCount(forSource sourceID: SourceID, upstreamID: String? = nil) -> Int {
        progressByKey.values.reduce(into: 0) { count, snap in
            guard snap.ref.sourceID == sourceID else { return }
            if let upstreamID {
                if snapshotMatchesUpstream(snap, upstreamID: upstreamID) {
                    count += 1
                }
            } else {
                count += 1
            }
        }
    }

    func setSourceExcludeFromHistory(_ sourceID: SourceID, excluded: Bool, clearExisting: Bool = false) {
        var rec = runtimeRecord(for: sourceID)
        rec.excludeFromHistory = excluded
        sourceRuntimeByID[sourceID.rawValue] = rec
        if excluded,
           let sid = activeAudioSourceID,
           sid == sourceID,
           isHistoryExcluded(sourceID: sid, item: activeAudioItem) {
            clearWidgetSnapshot()
        }
        if clearExisting {
            clearProgressCompletely(forSource: sourceID)
        } else {
            persistSoon(immediate: true)
        }
    }

    func setUpstreamExcludeFromHistory(sourceID: SourceID, upstreamID: String, excluded: Bool, clearExisting: Bool = false) {
        guard !upstreamID.isEmpty else { return }
        var rec = runtimeRecord(for: sourceID)
        if excluded {
            rec.historyExcludedUpstreamIDs.insert(upstreamID)
        } else {
            rec.historyExcludedUpstreamIDs.remove(upstreamID)
        }
        sourceRuntimeByID[sourceID.rawValue] = rec
        if excluded,
           let sid = activeAudioSourceID,
           sid == sourceID,
           isHistoryExcluded(sourceID: sid, item: activeAudioItem) {
            clearWidgetSnapshot()
        }
        if clearExisting {
            clearProgressCompletely(forSource: sourceID, upstreamID: upstreamID)
        } else {
            persistSoon(immediate: true)
        }
    }

    /// Short-lived tombstone map preventing in-flight background audio/cinema teardown callbacks from resurrecting just-deleted history entries.
    private var recentlyDeletedProgressKeys: [String: Date] = [:]

    func markProgressKeysDeleted(_ keys: Set<String>, allDeleted: Bool = false) {
        let now = Date()
        recentlyDeletedProgressKeys = recentlyDeletedProgressKeys.filter { now.timeIntervalSince($0.value) < 8.0 }
        if allDeleted {
            recentlyDeletedProgressKeys["*"] = now
        }
        for k in keys {
            recentlyDeletedProgressKeys[k] = now
        }
    }

    private func isProgressKeyRecentlyDeleted(_ key: String) -> Bool {
        let now = Date()
        if let allAt = recentlyDeletedProgressKeys["*"], now.timeIntervalSince(allAt) < 4.0 {
            return true
        }
        if let deletedAt = recentlyDeletedProgressKeys[key], now.timeIntervalSince(deletedAt) < 8.0 {
            return true
        }
        return false
    }

    func saveProgress(_ snapshot: ProgressSnapshot, isBackgroundAutoSave: Bool = false) {
        let resolvedItem = item(sourceID: snapshot.ref.sourceID, itemID: snapshot.ref.itemID.rawValue)
        let upID = snapshot.upstreamID ?? resolvedUpstreamID(for: snapshot.ref.sourceID, itemID: snapshot.ref.itemID, item: resolvedItem)
        if isHistoryExcluded(sourceID: snapshot.ref.sourceID, itemID: snapshot.ref.itemID, item: resolvedItem, upstreamID: upID) {
            return
        }
        let key = progressKey(snapshot.ref)
        if isBackgroundAutoSave && isProgressKeyRecentlyDeleted(key) {
            return
        }
        if !isBackgroundAutoSave {
            recentlyDeletedProgressKeys.removeValue(forKey: key)
        }
        let existing = progressByKey[key]
        if case let .cinema(pos, dur, completed) = snapshot.payload, !completed {
            if dur.components.seconds < 1 {
                return
            }
            if existing == nil && pos.components.seconds < 3 {
                return
            }
        }
        if let existing {
            if existing.payload == snapshot.payload { return }
            // Avoid rewriting library.json every 5s for tiny sub-second video/audio drift
            switch (existing.payload, snapshot.payload) {
            case let (.cinema(a, d1, c1), .cinema(b, d2, c2))
                where c1 == c2 && abs(a.components.seconds - b.components.seconds) < 2 && abs(d1.components.seconds - d2.components.seconds) < 1:
                return
            case let (.music(a, t1, r1, s1, _), .music(b, t2, r2, s2, _))
                where t1 == t2 && r1 == r2 && s1 == s2 && abs(a - b) < 2.0:
                return
            case let (.mangaWebtoon(y1), .mangaWebtoon(y2))
                where abs(y1 - y2) < 40.0:
                return
            default:
                break
            }
        }
        var stamped = snapshot
        if stamped.upstreamID == nil {
            stamped.upstreamID = upID
        }
        progressByKey[key] = stamped
        recentSnapshotsCache = nil
        if let resolvedItem {
            recordPinnedItemSnapshot(sourceID: snapshot.ref.sourceID, item: resolvedItem)
        }
        persistSoon(immediate: false, debounceMs: 2_000)
    }

    private func clearWidgetSnapshot() {
        widgetWriteTask?.cancel()
        widgetWriteTask = nil
        widgetReloadTask?.cancel()
        widgetReloadTask = nil
        lastWidgetTrackID = ""
        lastWidgetArtworkSignature = ""
        lastWidgetWasPlaying = false
        MeineWidgetAppGroup.clearSnapshot()
    }

    private func protectedPinnedItemKeys() -> Set<String> {
        var keep = Set<String>()
        func addSeriesIfKnown(sourceIDRaw: String, itemIDRaw: String) {
            let scoped = "\(sourceIDRaw)::\(itemIDRaw)"
            if let pinned = pinnedItemSnapshots[scoped] ?? transientSearchItems[scoped],
               let series = pinned.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines),
               !series.isEmpty {
                keep.insert("\(sourceIDRaw)::\(series)")
            }
        }
        for rec in vault {
            let sidRaw = rec.sourceID.rawValue
            keep.insert("\(sidRaw)::\(rec.itemID)")
            addSeriesIfKnown(sourceIDRaw: sidRaw, itemIDRaw: rec.itemID)
        }
        for snap in progressByKey.values {
            let sidRaw = snap.ref.sourceID.rawValue
            let iid = snap.ref.itemID.rawValue
            keep.insert("\(sidRaw)::\(iid)")
            addSeriesIfKnown(sourceIDRaw: sidRaw, itemIDRaw: iid)
        }
        for col in publicCollections + privateCollections {
            for ref in col.items {
                let sidRaw = ref.sourceID.rawValue
                let iid = ref.itemID.rawValue
                keep.insert("\(sidRaw)::\(iid)")
                addSeriesIfKnown(sourceIDRaw: sidRaw, itemIDRaw: iid)
            }
        }
        return keep
    }

    private func collectProgressKeysToRemove(for ref: MediaRef, includeSiblingEpisodes: Bool) -> (progressKeys: Set<String>, seriesKeys: Set<String>) {
        let targetKey = progressKey(ref)
        var keysToRemove: Set<String> = progressByKey[targetKey] != nil ? [targetKey] : []
        var seriesKeys = Set<String>()
        let sidRaw = ref.sourceID.rawValue
        let iid = ref.itemID.rawValue
        let resolved = item(sourceID: ref.sourceID, itemID: iid)
        let resolvedSeries = resolved?.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let resolvedSeries, !resolvedSeries.isEmpty {
            seriesKeys.insert("\(sidRaw)::\(resolvedSeries)")
        }
        guard includeSiblingEpisodes else {
            return (keysToRemove, seriesKeys)
        }
        var workItemIDs: Set<String> = [iid]
        if let resolvedSeries, !resolvedSeries.isEmpty {
            workItemIDs.insert(resolvedSeries)
        }
        if let src = source(byID: ref.sourceID) {
            let primaryLookupID = (resolvedSeries?.isEmpty == false) ? resolvedSeries! : iid
            if let matchedWork = work(forWorkID: primaryLookupID, in: src) ?? work(forWorkID: iid, in: src) {
                let wid = matchedWork.id.trimmingCharacters(in: .whitespacesAndNewlines)
                if !wid.isEmpty {
                    workItemIDs.insert(wid)
                    seriesKeys.insert("\(sidRaw)::\(wid)")
                }
                for ep in matchedWork.episodes {
                    workItemIDs.insert(ep.id)
                }
            }
        }
        for (k, snap) in progressByKey where snap.ref.sourceID == ref.sourceID {
            let snapIID = snap.ref.itemID.rawValue
            if workItemIDs.contains(snapIID) {
                keysToRemove.insert(k)
                continue
            }
            if let snapSeries = item(sourceID: snap.ref.sourceID, itemID: snapIID)?.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines),
               !snapSeries.isEmpty,
               workItemIDs.contains(snapSeries) {
                keysToRemove.insert(k)
            }
        }
        return (keysToRemove, seriesKeys)
    }

    private func purgeArtifactsForRemovedRefs(_ removedRefs: [MediaRef], precomputedSeriesKeys: Set<String> = []) {
        guard !removedRefs.isEmpty || !precomputedSeriesKeys.isEmpty else { return }
        var removedKeys = precomputedSeriesKeys
        for ref in removedRefs {
            let sidRaw = ref.sourceID.rawValue
            let iid = ref.itemID.rawValue
            let primaryKey = "\(sidRaw)::\(iid)"
            removedKeys.insert(primaryKey)
            let candidate = pinnedItemSnapshots[primaryKey]
                ?? transientSearchItems[primaryKey]
                ?? source(byID: ref.sourceID).flatMap { itemByID(for: $0)[iid] }
                ?? item(sourceID: ref.sourceID, itemID: iid)
            if let series = candidate?.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !series.isEmpty {
                removedKeys.insert("\(sidRaw)::\(series)")
            }
        }

        let protected = protectedPinnedItemKeys()
        var removedAnyPinned = false
        for key in removedKeys where !protected.contains(key) {
            if pinnedItemSnapshots.removeValue(forKey: key) != nil {
                removedAnyPinned = true
            }
        }
        if removedAnyPinned {
            pinnedSnapshotsDirty = true
        }

        var removedAnyTransient = false
        for key in removedKeys where !protected.contains(key) {
            if transientSearchItems.removeValue(forKey: key) != nil {
                removedAnyTransient = true
            }
            transientWorksByKey.removeValue(forKey: key)
        }
        if removedAnyTransient {
            transientSearchOrder.removeAll { removedKeys.contains($0) && !protected.contains($0) }
        }

        let defaults = UserDefaults.standard
        for ref in removedRefs {
            defaults.removeObject(forKey: "meine.spoken.bookmarks.v1.\(ref.sourceID.rawValue)::\(ref.itemID.rawValue)")
        }

        if let audioSID = activeAudioSourceID, let audioItem = activeAudioItem {
            let audioKey = "\(audioSID.rawValue)::\(audioItem.id)"
            let audioSeriesKey = audioItem.seriesID.flatMap { raw -> String? in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : "\(audioSID.rawValue)::\(trimmed)"
            }
            if removedKeys.contains(audioKey) || (audioSeriesKey.map { removedKeys.contains($0) } ?? false) {
                stopAndClearActiveAudioForDeletedHistory()
            }
        }

        if let cinemaSID = cinemaSession.activeSourceID, let cinemaItem = cinemaSession.activeItem {
            let cinemaKey = "\(cinemaSID.rawValue)::\(cinemaItem.id)"
            let cinemaSeriesKey = cinemaItem.seriesID.flatMap { raw -> String? in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : "\(cinemaSID.rawValue)::\(trimmed)"
            }
            if removedKeys.contains(cinemaKey) || (cinemaSeriesKey.map { removedKeys.contains($0) } ?? false) {
                cinemaSession.dismissCompletely()
            }
        }
    }

    private func stopAndClearActiveAudioForDeletedHistory() {
        audioEngine.stop()
        clearWidgetSnapshot()
        // Advance save timestamp to NOW (never .distantPast!) so background ticker cannot resurrect the deleted track.
        lastBackgroundAudioProgressSaveAt = Date()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        activeLyrics.reset()
        activeAudioItem = nil
        activeAudioSourceID = nil
        activeAudioArtwork = nil
        activeAudioQueue = []
        activeAudioQueueEntries = []
        activeAudioQueueIndex = 0
        presentMiniPlayer = false
    }

    func removeProgress(for ref: MediaRef) {
        removeProgressCompletely(for: ref, includeSiblingEpisodes: false)
    }

    func removeProgressCompletely(for ref: MediaRef, includeSiblingEpisodes: Bool = true) {
        removeProgressBatch(refs: [ref], includeSiblingEpisodes: includeSiblingEpisodes)
    }

    func removeProgressBatch(refs: [MediaRef], includeSiblingEpisodes: Bool = false) {
        guard !refs.isEmpty else { return }
        var keysToRemove = Set<String>()
        var seriesKeys = Set<String>()
        for ref in refs {
            let collected = collectProgressKeysToRemove(for: ref, includeSiblingEpisodes: includeSiblingEpisodes)
            keysToRemove.formUnion(collected.progressKeys)
            seriesKeys.formUnion(collected.seriesKeys)
            keysToRemove.insert(progressKey(ref))
        }
        markProgressKeysDeleted(keysToRemove)
        var nextProgress = progressByKey
        var removedRefs: [MediaRef] = []
        removedRefs.reserveCapacity(keysToRemove.count)
        for k in keysToRemove {
            if let snap = nextProgress.removeValue(forKey: k) {
                removedRefs.append(snap.ref)
            }
        }
        if removedRefs.isEmpty {
            removedRefs = refs
        }
        recentSnapshotsCache = nil
        progressByKey = nextProgress
        purgeArtifactsForRemovedRefs(removedRefs, precomputedSeriesKeys: seriesKeys)
        persistImmediatelySynchronously()
    }

    func clearProgressCompletely(forSource sourceID: SourceID, upstreamID: String? = nil) {
        let sidRaw = sourceID.rawValue
        var keysToRemove = Set<String>()
        var removedRefs: [MediaRef] = []
        var seriesKeys = Set<String>()
        for (k, snap) in progressByKey where snap.ref.sourceID == sourceID {
            if let upstreamID, !snapshotMatchesUpstream(snap, upstreamID: upstreamID) {
                continue
            }
            keysToRemove.insert(k)
            removedRefs.append(snap.ref)
            if let series = item(sourceID: sourceID, itemID: snap.ref.itemID.rawValue)?.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines),
               !series.isEmpty {
                seriesKeys.insert("\(sidRaw)::\(series)")
            }
        }
        markProgressKeysDeleted(keysToRemove)
        var nextProgress = progressByKey
        for k in keysToRemove {
            nextProgress.removeValue(forKey: k)
        }
        recentSnapshotsCache = nil
        progressByKey = nextProgress
        purgeArtifactsForRemovedRefs(removedRefs, precomputedSeriesKeys: seriesKeys)

        let prefix = "\(sidRaw)::"
        let protected = protectedPinnedItemKeys()
        var removedAnyPinned = false
        for (k, pinnedItem) in Array(pinnedItemSnapshots) where k.hasPrefix(prefix) && !protected.contains(k) {
            if let upstreamID, !Self.itemMatchesUpstream(pinnedItem, upstreamID: upstreamID) {
                continue
            }
            pinnedItemSnapshots.removeValue(forKey: k)
            removedAnyPinned = true
        }
        if removedAnyPinned {
            pinnedSnapshotsDirty = true
        }

        var removedAnyTransient = false
        for (k, tItem) in Array(transientSearchItems) where k.hasPrefix(prefix) && !protected.contains(k) {
            if let upstreamID, !Self.itemMatchesUpstream(tItem, upstreamID: upstreamID) {
                continue
            }
            transientSearchItems.removeValue(forKey: k)
            transientWorksByKey.removeValue(forKey: k)
            removedAnyTransient = true
        }
        if removedAnyTransient {
            transientSearchOrder.removeAll { transientSearchItems[$0] == nil }
        }

        if upstreamID == nil {
            let defaults = UserDefaults.standard
            let bookmarkPrefix = "meine.spoken.bookmarks.v1.\(sidRaw)::"
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(bookmarkPrefix) {
                defaults.removeObject(forKey: key)
            }
        }

        if let audioSID = activeAudioSourceID, audioSID == sourceID, let audioItem = activeAudioItem {
            let matchesAudio = upstreamID.map { Self.itemMatchesUpstream(audioItem, upstreamID: $0) } ?? true
            if matchesAudio {
                stopAndClearActiveAudioForDeletedHistory()
            }
        }

        persistImmediatelySynchronously()
    }

    func clearAllProgressCompletely() {
        let allKeys = Set(progressByKey.keys)
        markProgressKeysDeleted(allKeys, allDeleted: true)
        recentSnapshotsCache = nil
        progressByKey = [:]

        let protected = protectedPinnedItemKeys()
        let beforePinned = pinnedItemSnapshots.count
        pinnedItemSnapshots = pinnedItemSnapshots.filter { protected.contains($0.key) }
        if pinnedItemSnapshots.count != beforePinned {
            pinnedSnapshotsDirty = true
        }

        transientSearchItems.removeAll()
        transientSearchOrder.removeAll()
        transientWorksByKey.removeAll()

        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("meine.spoken.bookmarks.v1.") {
            defaults.removeObject(forKey: key)
        }

        stopAndClearActiveAudioForDeletedHistory()
        cinemaSession.dismissCompletely()
        ShortsPlayerPool.shared.stopPiPIfActive()
        ShortsPlayerPool.shared.pause()
        persistImmediatelySynchronously()
    }

    func showHUD(_ message: String, duration: TimeInterval = 2.5) {
        let clamped = min(max(duration, 1.5), 5.0)
        let anim = UIAccessibility.isReduceMotionEnabled ? MeineMotion.reducedFade : MeineMotion.quickState
        hudDismissTask?.cancel()
        withAnimation(anim) {
            hudMessage = message
        }
        hudDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if self.hudMessage == message {
                let dismissAnim = UIAccessibility.isReduceMotionEnabled ? MeineMotion.reducedFade : MeineMotion.quickState
                withAnimation(dismissAnim) {
                    self.hudMessage = nil
                }
            }
        }
    }

    /// Surfaces a high-visibility error banner across open drawers/sheets and the root shell,
    /// automatically dismissing after 2–5 seconds (default 4.0s) while remaining immediately dismissible.
    func showError(_ message: String, duration: TimeInterval = 4.0) {
        let clamped = min(max(duration, 2.0), 5.0)
        let anim = UIAccessibility.isReduceMotionEnabled ? MeineMotion.reducedFade : MeineMotion.quickState
        HapticTap.warning()
        errorDismissTask?.cancel()
        withAnimation(anim) {
            persistentErrorBanner = message
        }
        errorDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if self.persistentErrorBanner == message {
                let dismissAnim = UIAccessibility.isReduceMotionEnabled ? MeineMotion.reducedFade : MeineMotion.quickState
                withAnimation(dismissAnim) {
                    self.persistentErrorBanner = nil
                }
            }
        }
    }

    func ensureTranslatedChaptersLoaded() {
        guard !translatedChaptersLoaded else { return }
        translatedChaptersLoaded = true
        let fileURL = supportDir().appendingPathComponent("translated_chapters.json")
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return
        }
        if translatedChapters.isEmpty {
            translatedChapters = decoded
        } else {
            for (k, v) in decoded where translatedChapters[k] == nil {
                translatedChapters[k] = v
            }
        }
    }

    /// Loads `translated_chapters.json` off-MainActor and merges without overwriting newer in-memory entries.
    func ensureTranslatedChaptersLoadedAsync() async {
        guard !translatedChaptersLoaded else { return }
        let fileURL = supportDir().appendingPathComponent("translated_chapters.json")
        let decoded: [String: String]? = await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: fileURL) else { return nil }
            return try? JSONDecoder().decode([String: String].self, from: data)
        }.value
        guard !translatedChaptersLoaded else { return }
        translatedChaptersLoaded = true
        guard let decoded else { return }
        if translatedChapters.isEmpty {
            translatedChapters = decoded
        } else {
            for (k, v) in decoded where translatedChapters[k] == nil {
                translatedChapters[k] = v
            }
        }
    }

    func translatedChapterText(for key: String) -> String? {
        ensureTranslatedChaptersLoaded()
        return translatedChapters[key]
    }

    func markChapterTranslated(chapterID: String, cacheKey: String, text: String) {
        ensureTranslatedChaptersLoaded()
        translatedChapters[cacheKey] = text
        translatedChapterIDs.insert(chapterID)
        translatedChaptersDirty = true
        let cidCopy = chapterID
        let textCopy = text
        Task.detached(priority: .utility) {
            _ = try? await PersonalOverlayVault.shared.savePersonalEdit(
                kind: .novelChapter,
                sourceID: "novel",
                itemID: cidCopy,
                displayTitle: cidCopy,
                textPayload: textCopy
            )
        }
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
        guard !isRunningBackgroundTranslations else { return true }
        isRunningBackgroundTranslations = true
        defer { isRunningBackgroundTranslations = false }
        await ensureTranslatedChaptersLoadedAsync()
        while !Task.isCancelled, let job = pendingBackgroundTranslations.first {
            let key = TranslationContinue.cacheKey(chapterID: job.chapterID, original: job.originalText)
            if translatedChapters[key] != nil {
                translatedChapterIDs.insert(job.chapterID)
                pendingBackgroundTranslations.removeAll { $0.storyID == job.storyID && $0.chapterID == job.chapterID }
                continue
            }
            let segments = job.originalText
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let input = segments.isEmpty ? [job.originalText] : segments
            do {
                let rememberContext = novelReaderDefaults.autoStoryContextMemory
                let activeCtx = rememberContext ? context(for: job.storyID) : StoryAIContext.empty(storyID: job.storyID)
                let translated: [String]
                let usedAI: Bool
                switch job.engineModeRaw {
                case "quickTrans":
                    let mode = QuickTransMode(rawValue: novelReaderDefaults.qtModeRaw) ?? .pure
                    translated = try await QuickTransEngine.shared.translateWithMode(
                        segments: input,
                        context: activeCtx,
                        mode: mode,
                        freedomPercent: novelReaderDefaults.qtAIFreedomPercent
                    )
                    usedAI = mode.usesAI && !(mode == .aiFreedom && novelReaderDefaults.qtAIFreedomPercent <= 0)
                case "googleWeb":
                    translated = try await NonAITranslator.translateGoogleWeb(input)
                    usedAI = false
                case "deepLFree":
                    translated = try await NonAITranslator.translateDeepLFree(input, apiKey: aiConfig.deepLApiKey)
                    usedAI = false
                default:
                    translated = try await AIGatewayClient.shared.translate(segments: input, context: activeCtx)
                    usedAI = true
                }
                let joined = translated.joined(separator: "\n\n")
                if !joined.isEmpty {
                    markChapterTranslated(chapterID: job.chapterID, cacheKey: key, text: joined)
                    if usedAI && rememberContext {
                        let currentCtx = context(for: job.storyID)
                        let freshCfg = await ensureFreshActiveAIConfig()
                        if let enriched = await StoryContextMemoryEngine.shared.scanAndUpdate(
                            storyID: job.storyID,
                            seriesTitle: job.storyID,
                            chapterLabel: job.chapterID,
                            originalExcerpts: input,
                            translatedExcerpts: translated,
                            existingContext: currentCtx,
                            aiConfig: freshCfg,
                            isManga: false
                        ) {
                            updateContext(enriched)
                        }
                    }
                }
                pendingBackgroundTranslations.removeAll { $0.storyID == job.storyID && $0.chapterID == job.chapterID }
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
        scheduleDebouncedPersist()
    }

    private func isValidWorkLevelDetailURL(_ raw: String?) -> Bool {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return false
        }
        return !UpstreamRunner.isEpisodeMediaScheme(trimmed)
    }

    /// Resolves the best known work-level `detailURL` (never an episode media scheme like `vax://video|...`) for an item.
    func resolvedKnownWorkDetailURL(sourceID: SourceID, item: CatalogItem) -> String? {
        if isValidWorkLevelDetailURL(item.workDetailURL) {
            return item.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if isValidWorkLevelDetailURL(item.detailURL) {
            return item.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let sidRaw = sourceID.rawValue
        let cleanSeriesID = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let itemKey = "\(sidRaw)::\(item.id)"
        let seriesKey = cleanSeriesID.isEmpty ? nil : "\(sidRaw)::\(cleanSeriesID)"

        if let sKey = seriesKey {
            let aliased = hydratedAliasToWorkKey[sKey] ?? sKey
            if isValidWorkLevelDetailURL(hydratedWorkDetailURLs[aliased]) {
                return hydratedWorkDetailURLs[aliased]
            }
        }
        let aliasedItemKey = hydratedAliasToWorkKey[itemKey] ?? itemKey
        if isValidWorkLevelDetailURL(hydratedWorkDetailURLs[aliasedItemKey]) {
            return hydratedWorkDetailURLs[aliasedItemKey]
        }

        if let vURL = vault.first(where: { rec in
            guard rec.sourceID == sourceID, isValidWorkLevelDetailURL(rec.workDetailURL) else { return false }
            if rec.itemID == item.id { return true }
            if !cleanSeriesID.isEmpty && (rec.seriesID == cleanSeriesID || rec.itemID == cleanSeriesID) { return true }
            return false
        })?.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines) {
            return vURL
        }

        let candidateKeys = [seriesKey, itemKey].compactMap { $0 }
        for k in candidateKeys {
            if let snap = pinnedItemSnapshots[k] {
                if isValidWorkLevelDetailURL(snap.workDetailURL) {
                    return snap.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if isValidWorkLevelDetailURL(snap.detailURL) {
                    return snap.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            if let tWork = transientWorksByKey[k], isValidWorkLevelDetailURL(tWork.detailURL) {
                return tWork.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let tItem = transientSearchItems[k] {
                if isValidWorkLevelDetailURL(tItem.workDetailURL) {
                    return tItem.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if isValidWorkLevelDetailURL(tItem.detailURL) {
                    return tItem.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        let browsePrefix = "\(sidRaw)::"
        for (bKey, bState) in browseStates where bKey == sidRaw || bKey.hasPrefix(browsePrefix) {
            if let match = bState.works.first(where: { work in
                work.id == item.id
                    || (!cleanSeriesID.isEmpty && work.id == cleanSeriesID)
                    || work.episodes.contains(where: { $0.id == item.id })
            }), isValidWorkLevelDetailURL(match.detailURL) {
                return match.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if let src = source(byID: sourceID) {
            if let match = src.catalog.first(where: {
                $0.id == item.id || (!cleanSeriesID.isEmpty && $0.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) == cleanSeriesID)
            }) {
                if isValidWorkLevelDetailURL(match.workDetailURL) {
                    return match.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if isValidWorkLevelDetailURL(match.detailURL) {
                    return match.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        return nil
    }

    private func vaultRecordMatches(record: VaultRecord, sourceID: SourceID, item: CatalogItem) -> Bool {
        guard record.sourceID == sourceID else { return false }
        if record.itemID == item.id { return true }
        guard item.kind != .music else { return false }
        let cleanSID = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !cleanSID.isEmpty else { return false }
        if record.seriesID == cleanSID || record.itemID == cleanSID { return true }
        if let pinned = pinnedItemSnapshots["\(sourceID.rawValue)::\(record.itemID)"],
           pinned.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) == cleanSID {
            return true
        }
        return false
    }

    func inVault(sourceID: SourceID, item: CatalogItem) -> Bool {
        vault.contains { vaultRecordMatches(record: $0, sourceID: sourceID, item: item) }
    }

    func toggleVault(sourceID: SourceID, item: CatalogItem) {
        if vault.contains(where: { vaultRecordMatches(record: $0, sourceID: sourceID, item: item) }) {
            vault.removeAll { vaultRecordMatches(record: $0, sourceID: sourceID, item: item) }
            showHUD("Đã bỏ khỏi Thư viện riêng")
        } else {
            var saved = item
            let cleanSID = saved.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedSID = (cleanSID?.isEmpty == false) ? cleanSID : nil
            saved.seriesID = normalizedSID
            let workURL = resolvedKnownWorkDetailURL(sourceID: sourceID, item: saved)
            if let workURL {
                saved.workDetailURL = workURL
            }
            let displayTitle: String = {
                guard saved.kind != .music else { return saved.title }
                if let st = saved.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
                    return st
                }
                let normalized = CatalogWorkGrouper.normalizeSeriesTitle(saved.title).trimmingCharacters(in: .whitespacesAndNewlines)
                return normalized.isEmpty ? saved.title : normalized
            }()
            if saved.kind != .music && (saved.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                saved.seriesTitle = displayTitle
            }
            vault.insert(
                VaultRecord(
                    sourceID: sourceID,
                    itemID: saved.id,
                    title: displayTitle,
                    kind: saved.kind,
                    symbol: saved.symbol,
                    seriesID: normalizedSID,
                    workDetailURL: workURL
                ),
                at: 0
            )
            recordPinnedItemSnapshot(sourceID: sourceID, item: saved)
            showHUD("Đã thêm vào Thư viện riêng")
        }
        persistSoon()
    }

    func removeVaultRecord(_ record: VaultRecord) {
        vault.removeAll { $0.sourceID == record.sourceID && $0.itemID == record.itemID }
        showHUD("Đã bỏ khỏi Thư viện riêng")
        persistSoon()
    }

    func itemsForSeries(_ seriesID: String, sourceID: SourceID) -> [CatalogItem] {
        let cleanSeriesID = seriesID.trimmingCharacters(in: .whitespacesAndNewlines)
        let hydrated = hydratedEpisodes(forSeriesID: cleanSeriesID, sourceID: sourceID)
        if !hydrated.isEmpty {
            return hydrated
        }
        guard let source = source(byID: sourceID) else { return [] }
        return source.catalog
            .filter { $0.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) == cleanSeriesID }
            .sorted { lhs, rhs in
                let ls = lhs.season ?? 0
                let rs = rhs.season ?? 0
                if ls != rs { return ls < rs }
                let le = lhs.episode ?? Int.max
                let re = rhs.episode ?? Int.max
                if le != re { return le < re }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
    }

    func item(sourceID: SourceID, itemID: String) -> CatalogItem? {
        let cleanID = itemID.trimmingCharacters(in: .whitespacesAndNewlines)
        let sidRaw = sourceID.rawValue
        if let source = source(byID: sourceID) {
            let map = itemByID(for: source)
            if let found = map[cleanID] ?? map[itemID] {
                return found
            }
        }
        let prefix = "\(sidRaw)::"
        for (workKey, lookup) in hydratedWorkEpisodeLookup where workKey.hasPrefix(prefix) {
            if let found = lookup[cleanID] ?? lookup[itemID] {
                return found
            }
        }
        for (bKey, bState) in browseStates where bKey == sidRaw || bKey.hasPrefix(prefix) {
            if let exactHit = bState.items.first(where: { $0.id == cleanID || $0.id == itemID }) {
                return exactHit
            }
        }
        if let hit = transientSearchItems["\(sidRaw)::\(cleanID)"] ?? transientSearchItems["\(sidRaw)::\(itemID)"] {
            return hit
        }
        for (bKey, bState) in browseStates where bKey == sidRaw || bKey.hasPrefix(prefix) {
            if let seriesHit = bState.items.first(where: {
                $0.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) == cleanID
            }) {
                return seriesHit
            }
        }
        if var pinned = pinnedItemSnapshots["\(sidRaw)::\(cleanID)"] ?? pinnedItemSnapshots["\(sidRaw)::\(itemID)"] {
            if !isValidWorkLevelDetailURL(pinned.workDetailURL),
               let knownURL = resolvedKnownWorkDetailURL(sourceID: sourceID, item: pinned) {
                pinned.workDetailURL = knownURL
            }
            return pinned
        }
        if let downloadedRec = downloads.record(forKey: OfflineDownloadManager.makeKey(sourceID: sourceID, itemID: cleanID))
            ?? downloads.record(forKey: OfflineDownloadManager.makeKey(sourceID: sourceID, itemID: itemID)) {
            return downloads.synthesizeCatalogItem(from: downloadedRec)
        }
        return nil
    }

    /// Universal entry point for long-press `"Tải từ nguồn về"` on any work card across Home, Search, Genre, Merged Hub, and Vault.
    /// Single-item works start downloading immediately; multi-episode/multi-chapter works hydrate if needed and present `WorkDownloadPickerSheet`.
    func triggerSourceDownload(sourceID: SourceID, work: CatalogWork) {
        if work.primaryItem.isLiveChannel {
            showHUD("Kênh truyền hình trực tiếp không hỗ trợ tải offline")
            return
        }
        let src = source(byID: sourceID)
        let cacheKey = UpstreamRunner.workDetailCacheKey(sourceID: sourceID, work: work)
        let cachedWork = WorkDetailCache.shared.peekSync(cacheKey)?.work
        let effectiveWork = cachedWork ?? work

        if effectiveWork.episodes.count > 1 {
            activeDownloadPickerTarget = WorkDownloadPickerTarget(sourceID: sourceID, source: src, work: effectiveWork)
            return
        }

        let primary = effectiveWork.primaryItem
        let needsDetailHydration: Bool = {
            guard cachedWork == nil, let d = effectiveWork.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty else {
                return false
            }
            if primary.streamURL == nil && primary.pageURLs.isEmpty && primary.chapters.isEmpty {
                return true
            }
            let lower = d.lowercased()
            return VaxUpstreamEngine.isDetailScheme(d)
                || lower.hasPrefix("vbook://detail|")
                || lower.hasPrefix("hentaipark://detail|")
                || effectiveWork.shouldOpenDetailView
        }()

        if needsDetailHydration, let src {
            showHUD("Đang lấy danh sách từ nguồn…")
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let hydrated = await UpstreamRunner.fetchWorkDetail(source: src, work: effectiveWork), !hydrated.episodes.isEmpty {
                    self.registerHydratedEpisodes(hydrated.episodes, sourceID: sourceID, workID: hydrated.id, workDetailURL: hydrated.detailURL)
                    if hydrated.episodes.count > 1 {
                        self.activeDownloadPickerTarget = WorkDownloadPickerTarget(sourceID: sourceID, source: src, work: hydrated)
                    } else if let only = hydrated.episodes.first {
                        self.downloads.download(sourceID: sourceID, item: only, source: src) { [weak self] msg in
                            self?.showHUD(msg)
                        }
                        if self.downloads.status(sourceID: sourceID, itemID: only.id).isDownloading {
                            self.showHUD("Đang tải \(only.title) từ nguồn về")
                        }
                    }
                } else {
                    self.downloads.download(sourceID: sourceID, item: primary, source: src) { [weak self] msg in
                        self?.showHUD(msg)
                    }
                }
            }
            return
        }

        downloads.download(sourceID: sourceID, item: primary, source: src) { [weak self] msg in
            self?.showHUD(msg)
        }
        if downloads.status(sourceID: sourceID, itemID: primary.id).isDownloading {
            showHUD("Đang tải \(primary.title) từ nguồn về")
        }
    }

    /// Universal entry point for long-press `"Tải từ nguồn về"` on any single `CatalogItem` (episode, chapter, song, short, or search result).
    func triggerSourceDownload(sourceID: SourceID, item: CatalogItem) {
        if item.isLiveChannel {
            showHUD("Kênh truyền hình trực tiếp không hỗ trợ tải offline")
            return
        }
        if let d = item.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !d.isEmpty,
           item.streamURL == nil,
           item.pageURLs.isEmpty,
           item.chapters.isEmpty,
           (VaxUpstreamEngine.isDetailScheme(d) || d.hasPrefix("vbook://detail|") || d.hasPrefix("hentaipark://detail|")) {
            let work = CatalogWorkGrouper.buildWork(from: [item], sourceID: sourceID)
            triggerSourceDownload(sourceID: sourceID, work: work)
            return
        }
        let src = source(byID: sourceID)
        downloads.download(sourceID: sourceID, item: item, source: src) { [weak self] msg in
            self?.showHUD(msg)
        }
        if downloads.status(sourceID: sourceID, itemID: item.id).isDownloading {
            showHUD("Đang tải \(item.title) từ nguồn về")
        }
    }

    /// Enqueues every undownloaded episode/chapter of `work` directly from its source.
    func downloadAllEpisodesFromWork(sourceID: SourceID, work: CatalogWork) {
        let src = source(byID: sourceID)
        let cacheKey = UpstreamRunner.workDetailCacheKey(sourceID: sourceID, work: work)
        let effectiveWork = WorkDetailCache.shared.peekSync(cacheKey)?.work ?? work
        let eligible = effectiveWork.episodes.filter { ep in
            downloads.isDownloadable(ep)
                && !downloads.isDownloaded(sourceID: sourceID, itemID: ep.id)
                && !downloads.status(sourceID: sourceID, itemID: ep.id).isDownloading
        }
        guard !eligible.isEmpty else {
            showHUD("Tất cả mục hỗ trợ đã được tải hoặc đang tải")
            return
        }
        for ep in eligible {
            downloads.download(sourceID: sourceID, item: ep, source: src) { [weak self] msg in
                if eligible.count == 1 { self?.showHUD(msg) }
            }
        }
        if eligible.count > 1 {
            showHUD("Đang tải \(eligible.count) mục từ nguồn về")
        }
    }

    private static func looksLikeEpisodeOnlyTitle(_ title: String) -> Bool {
        let lower = title.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        guard !lower.isEmpty else { return false }
        if lower.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }) { return true }
        let prefixes = ["tap ", "ep ", "ep.", "episode ", "chuong ", "chap ", "chap.", "chapter ", "phan "]
        return prefixes.contains { lower.hasPrefix($0) }
    }

    func registerHydratedWork(
        _ work: CatalogWork,
        sourceID: SourceID,
        aliasWorkID: String? = nil
    ) {
        let key = "\(sourceID.rawValue)::\(work.id)"
        hydratedWorkMetadata[key] = work
        if let aliasWorkID, !aliasWorkID.isEmpty, aliasWorkID != work.id {
            hydratedWorkMetadata["\(sourceID.rawValue)::\(aliasWorkID)"] = work
        }
        if hydratedWorkMetadata.count > 260 {
            let overflow = hydratedWorkMetadata.count - 200
            for k in hydratedWorkMetadata.keys.prefix(overflow) {
                hydratedWorkMetadata.removeValue(forKey: k)
            }
        }
    }

    func registerHydratedEpisodes(
        _ episodes: [CatalogItem],
        sourceID: SourceID,
        workID: String,
        workDetailURL: String? = nil,
        aliasWorkID: String? = nil
    ) {
        guard !episodes.isEmpty else { return }
        let cleanWorkID = workID.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "\(sourceID.rawValue)::\(cleanWorkID)"
        let resolvedWorkURL: String? = [workDetailURL, episodes.first?.workDetailURL]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty && !UpstreamRunner.isEpisodeMediaScheme($0) })

        let normalizedEpisodes: [CatalogItem]
        if let resolvedWorkURL {
            normalizedEpisodes = episodes.map { ep in
                if isValidWorkLevelDetailURL(ep.workDetailURL) { return ep }
                var copy = ep
                copy.workDetailURL = resolvedWorkURL
                return copy
            }
            hydratedWorkDetailURLs[key] = resolvedWorkURL
        } else {
            normalizedEpisodes = episodes
        }

        hydratedWorkEpisodes[key] = normalizedEpisodes
        hydratedWorkEpisodeLookup[key] = Dictionary(normalizedEpisodes.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        hydratedWorkOrder.removeAll { $0 == key }
        hydratedWorkOrder.append(key)

        let cleanAlias = aliasWorkID?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleanAlias, !cleanAlias.isEmpty, cleanAlias != cleanWorkID {
            let aliasKey = "\(sourceID.rawValue)::\(cleanAlias)"
            hydratedAliasToWorkKey[aliasKey] = key
            if let resolvedWorkURL {
                hydratedWorkDetailURLs[aliasKey] = resolvedWorkURL
            }
        }
        let resolvedSeriesID = normalizedEpisodes.first?.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let resolvedSeriesID, !resolvedSeriesID.isEmpty, resolvedSeriesID != cleanWorkID {
            let seriesKey = "\(sourceID.rawValue)::\(resolvedSeriesID)"
            hydratedAliasToWorkKey[seriesKey] = key
            if let resolvedWorkURL {
                hydratedWorkDetailURLs[seriesKey] = resolvedWorkURL
            }
        }

        // Self-heal persisted Vault records & pinned snapshots so legacy episode-scheme bookmarks recover permanently!
        if let resolvedWorkURL {
            let sidPrefix = "\(sourceID.rawValue)::"
            var matchIDs = Set<String>([cleanWorkID])
            if let cleanAlias, !cleanAlias.isEmpty { matchIDs.insert(cleanAlias) }
            if let resolvedSeriesID, !resolvedSeriesID.isEmpty { matchIDs.insert(resolvedSeriesID) }
            let epIDSet = Set(normalizedEpisodes.map(\.id))
            let resolvedSeriesTitle = normalizedEpisodes.first?.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            var mutatedPersistence = false

            for pKey in Array(pinnedItemSnapshots.keys) where pKey.hasPrefix(sidPrefix) {
                guard var snap = pinnedItemSnapshots[pKey] else { continue }
                let snapSID = snap.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let matches = matchIDs.contains(snap.id)
                    || epIDSet.contains(snap.id)
                    || (!snapSID.isEmpty && matchIDs.contains(snapSID))
                guard matches else { continue }
                var changed = false
                if snap.workDetailURL != resolvedWorkURL {
                    snap.workDetailURL = resolvedWorkURL
                    changed = true
                }
                if let resolvedSeriesID, !resolvedSeriesID.isEmpty, snapSID.isEmpty {
                    snap.seriesID = resolvedSeriesID
                    changed = true
                }
                if let resolvedSeriesTitle, !resolvedSeriesTitle.isEmpty,
                   (snap.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                    snap.seriesTitle = resolvedSeriesTitle
                    changed = true
                }
                if changed {
                    pinnedItemSnapshots[pKey] = snap
                    pinnedSnapshotsDirty = true
                    mutatedPersistence = true
                }
            }

            for idx in vault.indices where vault[idx].sourceID == sourceID {
                let rec = vault[idx]
                let recSID = rec.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let pinnedSID = pinnedItemSnapshots["\(sidPrefix)\(rec.itemID)"]?.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let matches = matchIDs.contains(rec.itemID)
                    || epIDSet.contains(rec.itemID)
                    || (!recSID.isEmpty && matchIDs.contains(recSID))
                    || (!pinnedSID.isEmpty && matchIDs.contains(pinnedSID))
                guard matches else { continue }
                if vault[idx].workDetailURL != resolvedWorkURL {
                    vault[idx].workDetailURL = resolvedWorkURL
                    mutatedPersistence = true
                }
                if let resolvedSeriesID, !resolvedSeriesID.isEmpty, vault[idx].seriesID != resolvedSeriesID {
                    vault[idx].seriesID = resolvedSeriesID
                    mutatedPersistence = true
                }
                if rec.kind != .music,
                   let resolvedSeriesTitle, !resolvedSeriesTitle.isEmpty,
                   Self.looksLikeEpisodeOnlyTitle(rec.title) {
                    vault[idx].title = resolvedSeriesTitle
                    mutatedPersistence = true
                }
            }

            if mutatedPersistence {
                scheduleDebouncedPersist()
            }
        }

        // Bound to last 24 hydrated works so 1,000+ chapter manga never evicts its own chapters!
        while hydratedWorkOrder.count > 24 {
            let evicted = hydratedWorkOrder.removeFirst()
            hydratedWorkEpisodes.removeValue(forKey: evicted)
            hydratedWorkEpisodeLookup.removeValue(forKey: evicted)
            hydratedWorkDetailURLs.removeValue(forKey: evicted)
            hydratedAliasToWorkKey = hydratedAliasToWorkKey.filter { $0.value != evicted }
        }
    }

    func hydratedEpisodes(forSeriesID seriesID: String?, sourceID: SourceID) -> [CatalogItem] {
        guard let rawSID = seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !rawSID.isEmpty else { return [] }
        let directKey = "\(sourceID.rawValue)::\(rawSID)"
        if let direct = hydratedWorkEpisodes[directKey], !direct.isEmpty {
            return direct
        }
        if let aliasedKey = hydratedAliasToWorkKey[directKey],
           let aliased = hydratedWorkEpisodes[aliasedKey], !aliased.isEmpty {
            return aliased
        }
        let prefix = "\(sourceID.rawValue)::"
        for (workKey, episodes) in hydratedWorkEpisodes where workKey.hasPrefix(prefix) {
            if episodes.first?.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) == rawSID
                || episodes.contains(where: { $0.id == rawSID }) {
                return episodes
            }
        }
        return []
    }

    /// Ensures the full series episode/chapter list is hydrated when a player/reader is opened directly on a single saved episode (e.g. from Vault, Collections, or Continue Watching).
    func ensureSeriesEpisodesHydrated(for item: CatalogItem, sourceID: SourceID) async -> [CatalogItem] {
        guard !item.isLiveChannel && item.kind != .music else { return [] }
        let cleanSeriesID = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lookupID = cleanSeriesID.isEmpty ? item.id : cleanSeriesID
        let existingBySeries = itemsForSeries(lookupID, sourceID: sourceID)
        if existingBySeries.count > 1 {
            return existingBySeries
        }
        if lookupID != item.id {
            let existingByItem = hydratedEpisodes(forSeriesID: item.id, sourceID: sourceID)
            if existingByItem.count > 1 {
                return existingByItem
            }
        }
        guard let src = source(byID: sourceID) else { return existingBySeries }
        var seed = item
        if let knownURL = resolvedKnownWorkDetailURL(sourceID: sourceID, item: item) {
            seed.workDetailURL = knownURL
        }
        let work = CatalogWorkGrouper.buildWork(from: [seed], sourceID: sourceID)
        let cacheKey = UpstreamRunner.workDetailCacheKey(sourceID: sourceID, work: work)
        if let cached = WorkDetailCache.shared.peekSync(cacheKey), !cached.work.episodes.isEmpty {
            if cached.work.episodes.count > 1 || !cached.isStale {
                registerHydratedEpisodes(
                    cached.work.episodes,
                    sourceID: sourceID,
                    workID: cached.work.id,
                    workDetailURL: cached.work.detailURL,
                    aliasWorkID: item.id
                )
                return cached.work.episodes
            }
        }
        guard let hydrated = await UpstreamRunner.fetchWorkDetail(source: src, work: work),
              !hydrated.episodes.isEmpty else {
            return existingBySeries
        }
        registerHydratedEpisodes(
            hydrated.episodes,
            sourceID: sourceID,
            workID: hydrated.id,
            workDetailURL: hydrated.detailURL,
            aliasWorkID: item.id
        )
        return hydrated.episodes
    }

    /// Returns ordered distinct editions (`Vietsub`, `Lồng Tiếng`, `Thuyết Minh`, …) present in a work's episodes.
    static func distinctEditions(in episodes: [CatalogItem]) -> [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for ep in episodes {
            guard let ed = ep.edition?.trimmingCharacters(in: .whitespacesAndNewlines), !ed.isEmpty else { continue }
            if seen.insert(ed).inserted {
                ordered.append(ed)
            }
        }
        return ordered
    }

    /// Filters a series' episodes to the same audio/subtitle edition as `item` (so Auto-Next stays on Vietsub or Lồng Tiếng instead of jumping across editions).
    static func episodesInSameEdition(as item: CatalogItem, in episodes: [CatalogItem]) -> [CatalogItem] {
        guard let targetEdition = item.edition?.trimmingCharacters(in: .whitespacesAndNewlines), !targetEdition.isEmpty else {
            return episodes
        }
        let matching = episodes.filter {
            $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == targetEdition
        }
        return matching.isEmpty ? episodes : matching
    }

    /// Finds matching episode items in other available editions (e.g. switching from `Tập 5 · Vietsub` -> `Tập 5 · Lồng Tiếng` mid-playback).
    /// When `strictSameEpisode == true`, never falls back to `edItems.first` if the sibling server doesn't carry the same episode number/ordinal.
    static func siblingEditionMatches(
        for item: CatalogItem,
        in episodes: [CatalogItem],
        strictSameEpisode: Bool = false
    ) -> [(edition: String, item: CatalogItem)] {
        let editions = distinctEditions(in: episodes)
        guard editions.count > 1 else { return [] }
        let sameEditionList = episodesInSameEdition(as: item, in: episodes)
        let ordinalIdx = sameEditionList.firstIndex(where: { $0.id == item.id })
        var results: [(edition: String, item: CatalogItem)] = []
        for ed in editions {
            let edItems = episodes.filter { $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == ed }
            guard !edItems.isEmpty else { continue }
            if item.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == ed {
                results.append((ed, item))
                continue
            }
            if let epNum = item.episode,
               let byNum = edItems.first(where: { $0.episode == epNum && ($0.season == item.season || $0.season == nil || item.season == nil) }) {
                results.append((ed, byNum))
            } else if !strictSameEpisode || item.episode == nil,
                      let ordinalIdx, ordinalIdx < edItems.count {
                results.append((ed, edItems[ordinalIdx]))
            } else if !strictSameEpisode, let first = edItems.first {
                results.append((ed, first))
            }
        }
        return results
    }

    func recordPinnedItemSnapshot(sourceID: SourceID, item: CatalogItem) {
        var slim = item
        slim.chapters = []
        if slim.pageURLs.count > 2 {
            slim.pageURLs = []
        }
        if let rawSID = slim.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) {
            slim.seriesID = rawSID.isEmpty ? nil : rawSID
        }
        let sidRaw = sourceID.rawValue
        let itemKey = "\(sidRaw)::\(slim.id)"
        if !isValidWorkLevelDetailURL(slim.workDetailURL),
           let knownWorkURL = resolvedKnownWorkDetailURL(sourceID: sourceID, item: slim) {
            slim.workDetailURL = knownWorkURL
        }
        pinnedItemSnapshots[itemKey] = slim
        if let sid = slim.seriesID, !sid.isEmpty {
            let seriesKey = "\(sidRaw)::\(sid)"
            if var existingSeries = pinnedItemSnapshots[seriesKey] {
                if let validURL = slim.workDetailURL, isValidWorkLevelDetailURL(validURL),
                   !isValidWorkLevelDetailURL(existingSeries.workDetailURL) {
                    existingSeries.workDetailURL = validURL
                    pinnedItemSnapshots[seriesKey] = existingSeries
                }
            } else {
                pinnedItemSnapshots[seriesKey] = slim
            }
        }
        if pinnedItemSnapshots.count > 650 {
            // Keep items referenced by vault, progressByKey, or collections
            var keepKeys = Set<String>()
            for rec in vault {
                keepKeys.insert("\(rec.sourceID.rawValue)::\(rec.itemID)")
                if let rSID = rec.seriesID, !rSID.isEmpty {
                    keepKeys.insert("\(rec.sourceID.rawValue)::\(rSID)")
                }
            }
            for snap in progressByKey.values { keepKeys.insert("\(snap.ref.sourceID.rawValue)::\(snap.ref.itemID)") }
            for col in publicCollections + privateCollections {
                for ref in col.items { keepKeys.insert("\(ref.sourceID.rawValue)::\(ref.itemID)") }
            }
            keepKeys.insert(itemKey)
            if let sid = slim.seriesID { keepKeys.insert("\(sidRaw)::\(sid)") }
            pinnedItemSnapshots = pinnedItemSnapshots.filter { keepKeys.contains($0.key) }
        }
        pinnedSnapshotsDirty = true
    }

    func registerTransientSearchItem(sourceID: SourceID, item: CatalogItem) {
        var normalized = item
        if let rawSID = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) {
            normalized.seriesID = rawSID.isEmpty ? nil : rawSID
        }
        let sidRaw = sourceID.rawValue
        let primaryKey = "\(sidRaw)::\(normalized.id)"
        if transientSearchItems[primaryKey] == nil {
            transientSearchOrder.append(primaryKey)
        }
        transientSearchItems[primaryKey] = normalized
        if let sid = normalized.seriesID, !sid.isEmpty {
            let seriesKey = "\(sidRaw)::\(sid)"
            if transientSearchItems[seriesKey] == nil {
                transientSearchOrder.append(seriesKey)
            }
            transientSearchItems[seriesKey] = normalized
        }
        // Bound transient cache cleanly at 3200 unique entries without evicting items currently visible in browseStates
        if transientSearchOrder.count > 3200 {
            var activeVisibleKeys = Set<String>()
            for (bKey, bState) in browseStates {
                let bSourcePrefix = bKey.components(separatedBy: "::").first ?? bKey
                for it in bState.items {
                    activeVisibleKeys.insert("\(bSourcePrefix)::\(it.id)")
                    if let s = it.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                        activeVisibleKeys.insert("\(bSourcePrefix)::\(s)")
                    }
                }
            }
            var survivors: [String] = []
            survivors.reserveCapacity(2400)
            var seen = Set<String>()
            let dropQuota = transientSearchOrder.count - 2200
            var dropped = 0
            for k in transientSearchOrder {
                guard seen.insert(k).inserted else { continue }
                if dropped < dropQuota && !activeVisibleKeys.contains(k) {
                    transientSearchItems.removeValue(forKey: k)
                    dropped += 1
                } else {
                    survivors.append(k)
                }
            }
            transientSearchOrder = survivors
        }
    }

    // MARK: - Sources, ETag Refresh, Local Bookmarks & Biometric Lock

    private static func scrubInlineCredentials(from manifest: SourceManifest) -> SourceManifest {
        var cleaned = manifest
        let secretKeys = ["username", "user", "password", "pass", "token", "apiKey", "accessToken", "bearer"]
        let sourceKey = manifest.id.rawValue

        for idx in cleaned.upstreams.indices {
            guard case .object(var dict) = cleaned.upstreams[idx].config else { continue }
            let upID = cleaned.upstreams[idx].id
            let scopedKey = dict["authKeychainID"]?.string ?? "\(sourceKey)::\(upID)"
            var extractedCreds = CloudHTTPAuthRegistry.loadCredentials(forKey: scopedKey)
                ?? CloudHTTPAuthRegistry.loadCredentials(forKey: sourceKey)
                ?? CloudAuthCredentials()
            var foundAny = false
            var modified = false
            if let u = (dict["username"]?.string ?? dict["user"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
                extractedCreds.username = u
                foundAny = true
            }
            if let p = dict["password"]?.string ?? dict["pass"]?.string, !p.isEmpty {
                extractedCreds.password = p
                foundAny = true
            }
            if let t = (dict["token"]?.string ?? dict["accessToken"]?.string ?? dict["bearer"]?.string ?? dict["apiKey"]?.string)?
                .trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                extractedCreds.token = t
                foundAny = true
            }
            for k in secretKeys where dict[k] != nil {
                dict.removeValue(forKey: k)
                modified = true
            }
            if modified {
                cleaned.upstreams[idx].config = .object(dict)
            }
            if foundAny && !extractedCreds.isEmpty {
                CloudHTTPAuthRegistry.saveCredentials(extractedCreds, forKey: scopedKey)
            }
        }
        return cleaned
    }

    func importManifest(_ manifest: SourceManifest, showNSFWOverride: Bool? = nil) {
        var cleanManifest = Self.scrubInlineCredentials(from: manifest)
        _ = Self.reapplyPersistedDomainOverrides(to: &cleanManifest)
        cleanManifest.catalog = MediaFolderGrouper.repairLegacyCatalog(cleanManifest.catalog, sourceID: cleanManifest.id.rawValue)
        CloudHTTPAuthRegistry.shared.registerFromManifest(cleanManifest)

        let manifestID = cleanManifest.id
        let sourceKey = manifestID.rawValue
        sourceHydrationErrors.removeValue(forKey: sourceKey)

        // Apply explicit NSFW override SYNCHRONOUSLY BEFORE resolving effective upstreams or browse tabs
        // so installing 18+ sites (e.g. Dưa Leo Truyện, SayHentai, LXManga) never races or shows empty!
        if let explicitNSFW = showNSFWOverride {
            var rec = runtimeRecord(for: manifestID)
            rec.showNSFWOverride = explicitNSFW
            sourceRuntimeByID[sourceKey] = rec
        }

        invalidateSourceCaches(for: manifestID)
        clearBrowseStates(for: manifestID)
        removedSourceIDs.remove(sourceKey)
        sourceHydrationErrors.removeValue(forKey: sourceKey)
        hydratedUpstreamKeys = hydratedUpstreamKeys.filter { !$0.hasPrefix("\(sourceKey)::") }
        if let index = sources.firstIndex(where: { $0.id == manifestID }) {
            var merged = cleanManifest
            merged.passwordProtected = sources[index].passwordProtected || cleanManifest.passwordProtected
            if merged.design == nil { merged.design = sources[index].design }
            let validUpIDs = Set(merged.upstreams.map(\.id))
            if merged.catalog.isEmpty && !sources[index].catalog.isEmpty {
                merged.catalog = validUpIDs.isEmpty
                    ? sources[index].catalog
                    : sources[index].catalog.filter { item in
                        validUpIDs.contains { Self.itemMatchesUpstream(item, upstreamID: $0) }
                    }
            } else {
                merged.catalog = Self.preserveHarvestedMetadata(incoming: merged.catalog, existing: sources[index].catalog)
            }
            if var sel = activeUpstreamIDsBySource[sourceKey] {
                sel.removeAll { !validUpIDs.contains($0) }
                if sel.isEmpty {
                    activeUpstreamIDsBySource.removeValue(forKey: sourceKey)
                } else {
                    activeUpstreamIDsBySource[sourceKey] = sel
                }
            }
            sources[index] = merged
            Task(priority: .utility) {
                await BrowsePageCache.shared.clear(sourceID: sourceKey)
                await SourceGenreCache.shared.clear(sourceID: sourceKey)
            }
        } else {
            sources.append(cleanManifest)
            rebuildSourceIndex()
        }

        let includeNSFW = effectiveShowNSFW(for: manifestID)
        let defaultUps = effectiveUpstreamIDs(for: cleanManifest)
        let usesBrowseTabs = UpstreamRunner.supportsBrowseTabs(for: cleanManifest, includeNSFW: includeNSFW, upstreamIDs: defaultUps)

        // CRITICAL: Only mark non-browse-tab dynamic empty sources as hydrating SYNCHRONOUSLY;
        // browse-tab sources use `browseState.isLoading` directly so `hydratingSourceIDs` never sticks forever!
        if cleanManifest.hasDynamicUpstream && cleanManifest.catalog.isEmpty && !usesBrowseTabs {
            hydratingSourceIDs.insert(sourceKey)
        } else {
            hydratingSourceIDs.remove(sourceKey)
        }

        // Automatically focus the newly imported source in its own isolated space
        setActiveHomeSource(sourceKey)
        isMergedHome = false
        persistSoon()
        showHUD("Đã nạp nguồn \(cleanManifest.name)")

        // Hydrate ONLY dynamic remote upstreams whose catalog isn't already populated on import (eliminates double-fetch!).
        if cleanManifest.hasDynamicUpstream {
            if !cleanManifest.catalog.isEmpty {
                lastCloudHydrationAt[sourceKey] = Date()
                prefetchLeadingCovers(for: cleanManifest)
                let upCacheKey: String? = defaultUps.isEmpty ? nil : defaultUps.sorted().joined(separator: ",")
                let scopedItems = defaultUps.isEmpty
                    ? cleanManifest.catalog
                    : cleanManifest.catalog.filter { item in defaultUps.contains { Self.itemMatchesUpstream(item, upstreamID: $0) } }
                if !scopedItems.isEmpty {
                    Task(priority: .utility) {
                        let works = CatalogWorkGrouper.group(items: scopedItems, sourceID: manifestID)
                        await BrowsePageCache.shared.set(
                            sourceID: manifestID.rawValue,
                            upstreamID: upCacheKey,
                            sort: .popular,
                            genreSlug: nil,
                            items: scopedItems,
                            works: works,
                            hasNextPage: usesBrowseTabs
                        )
                    }
                }
                if cleanManifest.catalog.contains(where: { $0.kind == .music }) {
                    harvestMetadataForSource(manifestID)
                }
            } else if usesBrowseTabs {
                loadBrowseTab(sourceID: manifestID, upstreamIDs: defaultUps, reset: true)
            } else {
                Task(priority: .userInitiated) {
                    await rehydrateSource(manifestID, force: true, upstreamIDs: defaultUps.isEmpty ? nil : defaultUps)
                }
            }
        } else {
            prefetchLeadingCovers(for: cleanManifest)
            if cleanManifest.catalog.contains(where: { $0.kind == .music }) {
                harvestMetadataForSource(manifestID)
            }
        }
    }

    /// Atomically appends/merges new websites or APIs into an existing multi-site source (e.g. default Keiyoushi bundle),
    /// deduplicating by normalized host/baseURL, preserving existing sites, applying NSFW opt-in synchronously,
    /// selecting the newly added site(s), and loading live content immediately.
    @discardableResult
    func appendUpstreams(
        _ newUpstreams: [UpstreamDescriptor],
        to sourceID: SourceID,
        selectAdded: Bool = true,
        showNSFWOverride: Bool? = nil
    ) -> [String] {
        guard !newUpstreams.isEmpty,
              let sIdx = sources.firstIndex(where: { $0.id == sourceID }) else { return [] }

        func normalizedSiteKey(_ up: UpstreamDescriptor) -> String {
            let profileID = (up.config["linkedProfileID"]?.string ?? "").lowercased()
            let folderPath = (up.config["path"]?.string ?? up.config["folderID"]?.string ?? up.config["folderName"]?.string ?? "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                .lowercased()
            let scriptURL = (up.config["scriptURL"]?.string ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "/sources/vax/", with: "/sources/meine/")
            if !scriptURL.isEmpty {
                return "\(up.kind.rawValue)|script|\(scriptURL)"
            }
            if !profileID.isEmpty || up.kind == .pikpak || up.kind == .local {
                return "\(up.kind.rawValue)|\(profileID)|\(folderPath)|\(up.id.lowercased())"
            }
            if let raw = up.primaryEndpointURL?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")).lowercased(), !raw.isEmpty {
                if let u = URL(string: raw), let host = u.host?.lowercased() {
                    let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                    let lang = (up.config["lang"]?.string ?? "").lowercased()
                    let pathSuffix = folderPath.isEmpty ? u.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() : folderPath
                    if up.kind.isCloudStorage {
                        return "\(up.kind.rawValue)|\(cleanHost)|\(pathSuffix)"
                    }
                    return "\(up.kind.rawValue)|\(cleanHost)|\(lang)"
                }
                return "\(up.kind.rawValue)|\(raw)"
            }
            return up.id.lowercased()
        }

        let sourceKey = sourceID.rawValue
        // Retroactively tag pre-existing untagged items with `up:<firstID>` when converting a single-upstream source into a multi-upstream Personal Source!
        if sources[sIdx].upstreams.count == 1,
           let origUID = sources[sIdx].upstreams.first?.id,
           !origUID.isEmpty {
            let upTag = "up:\(origUID)"
            var cat = sources[sIdx].catalog
            var changed = false
            for idx in cat.indices {
                if !cat[idx].tags.contains(where: { $0.hasPrefix("up:") }) {
                    cat[idx].tags.append(upTag)
                    changed = true
                }
            }
            if changed {
                sources[sIdx].catalog = cat
            }
        }

        var existingUps = sources[sIdx].upstreams
        var existingByKey: [String: Int] = [:]
        var existingIDs = Set<String>()
        for (idx, up) in existingUps.enumerated() {
            existingByKey[normalizedSiteKey(up)] = idx
            existingIDs.insert(up.id)
        }

        var addedOrMatchedIDs: [String] = []
        var newlyAddedCount = 0
        var hasNSFWAdded = false

        for incoming in newUpstreams {
            if incoming.isNSFW { hasNSFWAdded = true }
            let key = normalizedSiteKey(incoming)
            if let matchIdx = existingByKey[key] {
                existingUps[matchIdx].enabled = true
                if existingUps[matchIdx].name?.isEmpty != false, let n = incoming.name, !n.isEmpty {
                    existingUps[matchIdx].name = n
                }
                let matchedID = existingUps[matchIdx].id
                if !addedOrMatchedIDs.contains(matchedID) {
                    addedOrMatchedIDs.append(matchedID)
                }
            } else {
                var cleanUp = incoming
                cleanUp.enabled = true
                if existingIDs.contains(cleanUp.id) {
                    let suffix = String(StableHash.sha256Hex(of: "\(cleanUp.id)|\(key)|\(existingUps.count)").prefix(6))
                    cleanUp.id = "\(cleanUp.id)-\(suffix)"
                }
                existingIDs.insert(cleanUp.id)
                existingByKey[key] = existingUps.count
                existingUps.append(cleanUp)
                addedOrMatchedIDs.append(cleanUp.id)
                newlyAddedCount += 1
            }
        }

        sources[sIdx].upstreams = existingUps
        CloudHTTPAuthRegistry.shared.registerFromManifest(sources[sIdx])

        // Synchronously opt-in NSFW on this source when explicitly requested or when adding 18+ sites
        if let explicitNSFW = showNSFWOverride {
            var rec = runtimeRecord(for: sourceID)
            rec.showNSFWOverride = explicitNSFW
            sourceRuntimeByID[sourceKey] = rec
        } else if hasNSFWAdded {
            var rec = runtimeRecord(for: sourceID)
            rec.showNSFWOverride = true
            sourceRuntimeByID[sourceKey] = rec
        }

        // Select up to 3 added sites (or the first site if user bulk-added > 3) so Home opens fast without a network storm
        if selectAdded && !addedOrMatchedIDs.isEmpty {
            let toSelect = addedOrMatchedIDs.count <= 3 ? addedOrMatchedIDs : [addedOrMatchedIDs[0]]
            activeUpstreamIDsBySource[sourceKey] = toSelect
        }

        invalidateSourceCaches(for: sourceID)
        clearBrowseStates(for: sourceID)
        sourceHydrationErrors.removeValue(forKey: sourceKey)
        setActiveHomeSource(sourceKey)
        isMergedHome = false
        persistSoon()

        let targetName = sources[sIdx].name
        if newlyAddedCount > 0 {
            let label = newlyAddedCount == 1
                ? (newUpstreams.first?.displayTitle ?? "1 trang")
                : "\(newlyAddedCount) trang mới"
            showHUD("Đã thêm \(label) vào \(targetName)")
        } else if let first = newUpstreams.first {
            showHUD("Đã bật lại \(first.displayTitle) trong \(targetName)")
        }

        let updatedSrc = sources[sIdx]
        let includeNSFW = effectiveShowNSFW(for: sourceID)
        let targetUps = effectiveUpstreamIDs(for: updatedSrc)
        let usesBrowseTabs = UpstreamRunner.supportsBrowseTabs(for: updatedSrc, includeNSFW: includeNSFW, upstreamIDs: targetUps)
        Task(priority: .userInitiated) { [weak self] in
            await BrowsePageCache.shared.clear(sourceID: sourceKey)
            await SourceGenreCache.shared.clear(sourceID: sourceKey)
            guard let self else { return }
            if usesBrowseTabs {
                self.loadBrowseTab(sourceID: sourceID, upstreamIDs: targetUps, reset: true)
            } else {
                await self.rehydrateSource(sourceID, force: true, upstreamIDs: targetUps)
            }
        }
        return addedOrMatchedIDs
    }

    // MARK: - V2 Batch & Foreground Clipboard Source Auto-Import Commit Engine

    nonisolated static func normalizedUpstreamSiteKey(_ up: UpstreamDescriptor) -> String {
        switch up.kind {
        case .meineMusic:
            let key = (up.config["key"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let engine = (up.config["engine"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty {
                return "meineMusic|\(engine)|\(key)"
            }
        case .vaxJS:
            let rawScript = up.config["scriptURL"]?.string ?? ""
            let canonScript = MultiSourceTextExtractor.canonicalSourceURLKey(rawScript)
            if !canonScript.isEmpty {
                return "vaxJS|script|\(canonScript)"
            }
            let key = (up.config["key"]?.string ?? up.id).lowercased()
            return "vaxJS|\(key)"
        case .vbookJS:
            let rawZip = up.config["pluginZipURL"]?.string ?? up.config["zipURL"]?.string ?? up.config["path"]?.string ?? ""
            let canonZip = MultiSourceTextExtractor.canonicalSourceURLKey(rawZip)
            if !canonZip.isEmpty {
                return "vbookJS|zip|\(canonZip)"
            }
        case .hentaiPark:
            let key = (up.config["key"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty {
                return "hentaiPark|\(key)"
            }
        case .iptvM3U:
            if let inlineText = up.config["m3uText"]?.string, !inlineText.isEmpty {
                return "iptvM3U|inline|\(StableHash.sha256Hex(of: inlineText).prefix(16))"
            }
            let rawM3U = up.config["m3uURL"]?.string ?? up.config["url"]?.string ?? ""
            let canonM3U = MultiSourceTextExtractor.canonicalSourceURLKey(rawM3U)
            if !canonM3U.isEmpty {
                return "iptvM3U|url|\(canonM3U)"
            }
        case .xtreamCodes:
            let srv = MultiSourceTextExtractor.canonicalSourceURLKey(up.config["serverURL"]?.string ?? up.config["url"]?.string ?? "")
            if !srv.isEmpty {
                return "xtreamCodes|\(srv)|\(up.id.lowercased())"
            }
        case .directMedia:
            let links = up.config["links"]?.string ?? up.config["url"]?.string ?? ""
            if !links.isEmpty {
                return "directMedia|\(StableHash.sha256Hex(of: links).prefix(16))"
            }
        default:
            break
        }

        let profileID = (up.config["linkedProfileID"]?.string ?? "").lowercased()
        let folderPath = (up.config["path"]?.string ?? up.config["folderID"]?.string ?? up.config["folderName"]?.string ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            .lowercased()
        let scriptURL = (up.config["scriptURL"]?.string ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "/sources/vax/", with: "/sources/meine/")
        if !scriptURL.isEmpty {
            return "\(up.kind.rawValue)|script|\(scriptURL)"
        }
        if !profileID.isEmpty || up.kind == .pikpak || up.kind == .local {
            return "\(up.kind.rawValue)|\(profileID)|\(folderPath)|\(up.id.lowercased())"
        }
        if let raw = up.primaryEndpointURL?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), !raw.isEmpty {
            if let u = URL(string: raw.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")),
               let host = u.host?.lowercased() {
                let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                let lang = (up.config["lang"]?.string ?? "").lowercased()
                let pathSuffix = folderPath.isEmpty ? u.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() : folderPath
                if up.kind.isCloudStorage {
                    return "\(up.kind.rawValue)|\(cleanHost)|\(pathSuffix)"
                }
                return "\(up.kind.rawValue)|\(cleanHost)|\(lang)"
            }
            return "\(up.kind.rawValue)|\(raw.lowercased())"
        }
        return up.id.lowercased()
    }

    /// Indexes all installed source `updateURL`s and upstream `repoURL`, `pluginZipURL`, `scriptURL`,
    /// `m3uURL`, `serverURL`, and `primaryEndpointURL` values via `MultiSourceTextExtractor.canonicalSourceURLKey`.
    func installedCanonicalSourceURLs() -> Set<String> {
        var keys = Set<String>()
        keys.reserveCapacity(sources.count * 4)

        func insertIfValid(_ raw: String?) {
            guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !s.isEmpty,
                  !s.contains("{"),
                  !s.contains("}"),
                  !s.lowercased().hasPrefix("pasted://") else {
                return
            }
            let key = MultiSourceTextExtractor.canonicalSourceURLKey(s)
            if !key.isEmpty {
                keys.insert(key)
            }
        }

        for source in sources {
            insertIfValid(source.updateURL?.absoluteString)
            insertIfValid(sourceRuntimeByID[source.id.rawValue]?.repoURL)
            for up in source.upstreams {
                insertIfValid(up.config["repoURL"]?.string)
                insertIfValid(up.config["pluginZipURL"]?.string)
                insertIfValid(up.config["scriptURL"]?.string)
                insertIfValid(up.config["m3uURL"]?.string)
                insertIfValid(up.config["url"]?.string)
                insertIfValid(up.config["serverURL"]?.string)
                insertIfValid(up.primaryEndpointURL)
            }
        }
        return keys
    }

    private func upsertMihonRepoWithoutPersist(_ reg: BatchMihonRepoRegistration) -> Bool {
        let normalized = MihonRepoParser.normalizedRepoURLString(from: reg.repoURL)
        guard !normalized.isEmpty else { return false }
        let lowerNorm = normalized.lowercased()
        let cleanName = reg.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = cleanName.isEmpty ? (URL(string: normalized)?.host ?? "Kho tiện ích") : cleanName
        let shortCode = reg.shortName.isEmpty ? "EXT" : reg.shortName

        if let idx = savedMihonRepos.firstIndex(where: { $0.repoURL.lowercased() == lowerNorm }) {
            var changed = false
            if savedMihonRepos[idx].id != SavedMihonRepo.officialKeiyoushi.id && !cleanName.isEmpty && savedMihonRepos[idx].name != resolvedName {
                savedMihonRepos[idx].name = resolvedName
                changed = true
            }
            if !reg.shortName.isEmpty && savedMihonRepos[idx].shortName != shortCode {
                savedMihonRepos[idx].shortName = shortCode
                changed = true
            }
            return changed
        } else {
            let repoID = "repo.\(StableHash.sha256Hex(of: lowerNorm).prefix(10))"
            savedMihonRepos.append(SavedMihonRepo(
                id: repoID,
                name: resolvedName,
                repoURL: normalized,
                shortName: shortCode,
                addedAt: Date()
            ))
            return true
        }
    }

    /// Commits a batch of resolved source manifests/bundles atomically with 1 `rebuildSourceIndex()`,
    /// 1 `persistSoon()`, `0` cache wipes on unchanged already-installed sources, single-source Home hydration,
    /// and a clear Vietnamese HUD summary.
    @MainActor
    @discardableResult
    func commitBatchImport(_ outcomes: [BatchSourceOutcome], origin: BatchImportOrigin) -> BatchImportSummary {
        var summary = BatchImportSummary()
        var touchedSourceIDs: [SourceID] = []
        var cacheClearSourceKeys: Set<String> = []
        var fallbackAlreadyInstalledID: SourceID? = nil
        var didMutate = false
        var didMutateMetadataOnly = false

        for outcome in outcomes {
            switch outcome {
            case .lyricsIntegratedNote(_, let count):
                summary.lyricsIntegratedCount += max(1, count)

            case .ignoredNonSource:
                summary.ignoredNonSourceCount += 1

            case .failed(_, let reason):
                summary.failedCount += 1
                if summary.firstFailureReason == nil {
                    summary.firstFailureReason = reason
                }

            case .resolved(let entry):
                if let repoReg = entry.savedMihonRepo {
                    if upsertMihonRepoWithoutPersist(repoReg) {
                        didMutateMetadataOnly = true
                    }
                }

                var incoming = Self.scrubInlineCredentials(from: entry.manifest)
                _ = Self.reapplyPersistedDomainOverrides(to: &incoming)
                incoming.catalog = MediaFolderGrouper.repairLegacyCatalog(incoming.catalog, sourceID: incoming.id.rawValue)

                let sourceID = incoming.id
                let sourceKey = sourceID.rawValue

                if let sIdx = sources.firstIndex(where: { $0.id == sourceID }) {
                    // Compare against existing source using `normalizedUpstreamSiteKey`
                    let existing = sources[sIdx]
                    var mergedUps = existing.upstreams
                    var existingByKey: [String: Int] = [:]
                    var existingIDs = Set<String>()
                    for (uIdx, up) in mergedUps.enumerated() {
                        existingByKey[Self.normalizedUpstreamSiteKey(up)] = uIdx
                        existingIDs.insert(up.id)
                    }

                    var newlyAddedUpCount = 0
                    var reEnabledOrFilledCount = 0

                    for incUp in incoming.upstreams {
                        let key = Self.normalizedUpstreamSiteKey(incUp)
                        if let matchIdx = existingByKey[key] {
                            if !entry.isMergeBundle && incoming.upstreams.count == 1 && !mergedUps[matchIdx].enabled && incUp.enabled {
                                mergedUps[matchIdx].enabled = true
                                reEnabledOrFilledCount += 1
                            }
                            if mergedUps[matchIdx].name?.isEmpty != false, let incName = incUp.name, !incName.isEmpty {
                                mergedUps[matchIdx].name = incName
                            }
                        } else {
                            var cleanUp = incUp
                            if !(entry.isMergeBundle || incoming.upstreams.count > 1) {
                                cleanUp.enabled = true
                            }
                            if existingIDs.contains(cleanUp.id) {
                                let suffix = String(StableHash.sha256Hex(of: "\(cleanUp.id)|\(key)|\(mergedUps.count)").prefix(6))
                                cleanUp.id = "\(cleanUp.id)-\(suffix)"
                            }
                            existingIDs.insert(cleanUp.id)
                            existingByKey[key] = mergedUps.count
                            mergedUps.append(cleanUp)
                            newlyAddedUpCount += 1
                        }
                    }

                    let existingItemIDs = Set(existing.catalog.map(\.id))
                    let newCatalogItems = incoming.catalog.filter { !existingItemIDs.contains($0.id) }

                    if newlyAddedUpCount == 0 && reEnabledOrFilledCount == 0 && newCatalogItems.isEmpty {
                        // `.skippedAlreadyInstalled` -> 0 cache wipes!
                        if sources[sIdx].updateURL == nil, let incUpdate = incoming.updateURL {
                            sources[sIdx].updateURL = incUpdate
                            didMutateMetadataOnly = true
                        }
                        summary.skippedAlreadyInstalledCount += 1
                        if fallbackAlreadyInstalledID == nil {
                            fallbackAlreadyInstalledID = sourceID
                        }
                        continue
                    }

                    // `.updatedExisting` -> preserve user domain overrides, password locks, and custom layoutPreset/sections
                    var updated = existing
                    if existing.upstreams.count == 1 && mergedUps.count > 1,
                       let origUID = existing.upstreams.first?.id, !origUID.isEmpty {
                        let upTag = "up:\(origUID)"
                        for cIdx in updated.catalog.indices where !updated.catalog[cIdx].tags.contains(where: { $0.hasPrefix("up:") }) {
                            updated.catalog[cIdx].tags.append(upTag)
                        }
                    }

                    updated.upstreams = mergedUps
                    updated.passwordProtected = existing.passwordProtected || incoming.passwordProtected
                    if var existingDesign = existing.design {
                        if existingDesign.layoutPreset == nil {
                            existingDesign.layoutPreset = incoming.design?.layoutPreset
                        }
                        if existingDesign.sections == nil {
                            existingDesign.sections = incoming.design?.sections
                        }
                        updated.design = existingDesign
                    } else {
                        updated.design = incoming.design
                    }
                    if updated.updateURL == nil {
                        updated.updateURL = incoming.updateURL
                    }
                    if updated.defaultAudioMode == nil {
                        updated.defaultAudioMode = incoming.defaultAudioMode
                    }
                    if let etag = incoming.etag, !etag.isEmpty {
                        updated.etag = etag
                    }
                    if !newCatalogItems.isEmpty {
                        let combinedCatalog = existing.catalog + newCatalogItems
                        updated.catalog = Self.preserveHarvestedMetadata(incoming: combinedCatalog, existing: existing.catalog)
                    }

                    _ = Self.reapplyPersistedDomainOverrides(to: &updated)
                    CloudHTTPAuthRegistry.shared.registerFromManifest(updated)

                    if !entry.preserveDefaultSFW, let explicitNSFW = entry.showNSFWOverride {
                        var rec = runtimeRecord(for: sourceID)
                        rec.showNSFWOverride = explicitNSFW
                        sourceRuntimeByID[sourceKey] = rec
                    }

                    sources[sIdx] = updated
                    invalidateSourceCaches(for: sourceID)
                    clearBrowseStates(for: sourceID)
                    sourceHydrationErrors.removeValue(forKey: sourceKey)
                    hydratedUpstreamKeys = hydratedUpstreamKeys.filter { !$0.hasPrefix("\(sourceKey)::") }
                    cacheClearSourceKeys.insert(sourceKey)

                    summary.updatedSourceCount += 1
                    summary.addedUpstreamCount += newlyAddedUpCount
                    if !touchedSourceIDs.contains(sourceID) {
                        touchedSourceIDs.append(sourceID)
                    }
                    if summary.primaryImportedSourceID == nil {
                        summary.primaryImportedSourceID = sourceID
                        summary.primaryImportedSourceName = updated.name
                    }
                    didMutate = true
                } else {
                    // `.addedNew`
                    CloudHTTPAuthRegistry.shared.registerFromManifest(incoming)
                    removedSourceIDs.remove(sourceKey)
                    sourceHydrationErrors.removeValue(forKey: sourceKey)

                    if !entry.preserveDefaultSFW, let explicitNSFW = entry.showNSFWOverride {
                        var rec = runtimeRecord(for: sourceID)
                        rec.showNSFWOverride = explicitNSFW
                        sourceRuntimeByID[sourceKey] = rec
                    }

                    if sourceID == Self.defaultMeineMusicBundleID && activeUpstreamIDsBySource[sourceKey] == nil {
                        if let pref = entry.preferredInitialUpstreamIDs, !pref.isEmpty {
                            activeUpstreamIDsBySource[sourceKey] = pref
                        } else if let firstRec = incoming.browsableUpstreams(includeNSFW: effectiveShowNSFW(for: sourceID)).first {
                            activeUpstreamIDsBySource[sourceKey] = [firstRec.id]
                        }
                    }

                    sources.append(incoming)
                    invalidateSourceCaches(for: sourceID)

                    summary.addedSourceCount += 1
                    summary.addedUpstreamCount += max(1, incoming.upstreams.count)
                    touchedSourceIDs.append(sourceID)
                    if summary.primaryImportedSourceID == nil {
                        summary.primaryImportedSourceID = sourceID
                        summary.primaryImportedSourceName = incoming.name
                    }
                    didMutate = true
                }
            }
        }

        activeBackgroundStatus = nil

        if !cacheClearSourceKeys.isEmpty {
            let keysToClear = cacheClearSourceKeys
            Task(priority: .utility) {
                for key in keysToClear {
                    await BrowsePageCache.shared.clear(sourceID: key)
                    await SourceGenreCache.shared.clear(sourceID: key)
                }
            }
        }

        if let primaryID = summary.primaryImportedSourceID {
            if origin != .foregroundClipboard || selectedHomeSource == nil || !isMergedHome {
                setActiveHomeSource(primaryID.rawValue)
                if origin != .foregroundClipboard {
                    isMergedHome = false
                }
            }
        } else if origin != .foregroundClipboard, let existingID = fallbackAlreadyInstalledID {
            setActiveHomeSource(existingID.rawValue)
            isMergedHome = false
        }

        if didMutate || didMutateMetadataOnly {
            rebuildSourceIndex()
            persistSoon()
        }

        // Hydrate ONLY the single active/focused Home source (avoiding N-source hydration storms!)
        let focusedSourceID: SourceID? = selectedHomeSource?.id ?? summary.primaryImportedSourceID
        if let focusedID = focusedSourceID,
           touchedSourceIDs.contains(focusedID),
           let focusedManifest = source(byID: focusedID) {
            let focusedKey = focusedID.rawValue
            let includeNSFW = effectiveShowNSFW(for: focusedID)
            let defaultUps = effectiveUpstreamIDs(for: focusedManifest)
            let usesBrowseTabs = UpstreamRunner.supportsBrowseTabs(
                for: focusedManifest,
                includeNSFW: includeNSFW,
                upstreamIDs: defaultUps
            )

            if focusedManifest.hasDynamicUpstream && focusedManifest.catalog.isEmpty && !usesBrowseTabs {
                hydratingSourceIDs.insert(focusedKey)
            } else {
                hydratingSourceIDs.remove(focusedKey)
            }

            if focusedManifest.hasDynamicUpstream {
                if !focusedManifest.catalog.isEmpty {
                    lastCloudHydrationAt[focusedKey] = Date()
                    prefetchLeadingCovers(for: focusedManifest)
                    let upCacheKey: String? = defaultUps.isEmpty ? nil : defaultUps.sorted().joined(separator: ",")
                    let scopedItems = defaultUps.isEmpty
                        ? focusedManifest.catalog
                        : focusedManifest.catalog.filter { item in
                            defaultUps.contains { Self.itemMatchesUpstream(item, upstreamID: $0) }
                        }
                    if !scopedItems.isEmpty {
                        Task(priority: .utility) {
                            let works = CatalogWorkGrouper.group(items: scopedItems, sourceID: focusedID)
                            await BrowsePageCache.shared.set(
                                sourceID: focusedKey,
                                upstreamID: upCacheKey,
                                sort: .popular,
                                genreSlug: nil,
                                items: scopedItems,
                                works: works,
                                hasNextPage: usesBrowseTabs
                            )
                        }
                    }
                    if focusedManifest.catalog.contains(where: { $0.kind == .music }) {
                        harvestMetadataForSource(focusedID)
                    }
                } else if usesBrowseTabs {
                    loadBrowseTab(sourceID: focusedID, upstreamIDs: defaultUps, reset: true)
                } else {
                    Task(priority: .userInitiated) { [weak self] in
                        await self?.rehydrateSource(focusedID, force: true, upstreamIDs: defaultUps.isEmpty ? nil : defaultUps)
                    }
                }
            } else {
                prefetchLeadingCovers(for: focusedManifest)
                if focusedManifest.catalog.contains(where: { $0.kind == .music }) {
                    harvestMetadataForSource(focusedID)
                }
            }
        }

        if let hudText = Self.buildBatchImportHUDMessage(summary: summary, origin: origin) {
            showHUD(hudText, duration: 4.0)
        }

        return summary
    }

    private nonisolated static func buildBatchImportHUDMessage(
        summary: BatchImportSummary,
        origin: BatchImportOrigin
    ) -> String? {
        let added = summary.addedSourceCount
        let updated = summary.updatedSourceCount
        let skipped = summary.skippedAlreadyInstalledCount
        let lyrics = summary.lyricsIntegratedCount

        if added > 0 && updated > 0 {
            var parts: [String] = ["Đã nạp \(added) nguồn mới", "cập nhật \(updated) nguồn"]
            if skipped > 0 { parts.append("bỏ qua \(skipped) nguồn đã có") }
            if lyrics > 0 { parts.append("tích hợp lời nhạc") }
            return parts.joined(separator: " · ")
        }
        if added == 1 && updated == 0 {
            let name = summary.primaryImportedSourceName ?? "nguồn mới"
            if skipped > 0 {
                return "Đã nạp \(name) · bỏ qua \(skipped) nguồn đã có"
            }
            if lyrics > 0 {
                return "Đã nạp \(name) · tích hợp sẵn \(lyrics) plugin lời nhạc"
            }
            return origin == .foregroundClipboard
                ? "Đã tự động nạp nguồn \(name)"
                : "Đã nạp nguồn \(name)"
        }
        if added > 1 && updated == 0 {
            if skipped > 0 {
                return "Đã nạp \(added) nguồn mới · bỏ qua \(skipped) nguồn đã có"
            }
            return origin == .foregroundClipboard
                ? "Đã tự động nạp \(added) nguồn mới từ bộ nhớ tạm"
                : "Đã nạp thành công \(added) nguồn mới"
        }
        if added == 0 && updated > 0 {
            if updated == 1, let name = summary.primaryImportedSourceName {
                if summary.addedUpstreamCount > 0 {
                    return "Đã cập nhật \(name) (+\(summary.addedUpstreamCount) trang mới)"
                }
                return "Đã cập nhật nguồn \(name)"
            }
            return summary.addedUpstreamCount > 0
                ? "Đã cập nhật \(updated) nguồn (+\(summary.addedUpstreamCount) trang mới)"
                : "Đã cập nhật \(updated) nguồn"
        }
        if lyrics > 0 {
            return "Các plugin lời bài hát (\(lyrics)) đã tự động tích hợp sẵn trong trình phát nhạc"
        }
        if skipped > 0 {
            guard origin != .foregroundClipboard else { return nil }
            return skipped == 1
                ? "Nguồn này đã được cài đặt sẵn trong Meine"
                : "Tất cả \(skipped) nguồn đã được cài đặt sẵn"
        }
        guard origin != .foregroundClipboard else { return nil }
        if summary.failedCount > 0, let reason = summary.firstFailureReason, !reason.isEmpty {
            return "Không nạp được nguồn: \(reason)"
        }
        return "Không tìm thấy nguồn hợp lệ trong nội dung đã dán"
    }

    func prefetchLeadingCovers(for source: SourceManifest, limit: Int = 12) {
        let covers = source.catalog.compactMap(\.coverURL).prefix(limit)
        CoverImagePipeline.prefetch(urls: Array(covers), maxPixelSize: 360)
    }

    private nonisolated static func mergeCatalogPreservingOtherUpstreams(
        incoming: [CatalogItem],
        existing: [CatalogItem],
        replacedUpstreamIDs: Set<String>
    ) -> [CatalogItem] {
        guard !replacedUpstreamIDs.isEmpty else { return incoming }
        var out = incoming
        var seen = Set(incoming.map(\.id))
        for item in existing {
            let belongsToReplaced = replacedUpstreamIDs.contains { uid in
                AppModel.itemMatchesUpstream(item, upstreamID: uid)
            }
            if !belongsToReplaced, seen.insert(item.id).inserted {
                out.append(item)
            }
        }
        return out
    }

    func rehydrateSource(_ sourceID: SourceID, force: Bool = false, upstreamIDs: Set<String>? = nil) async {
        let key = sourceID.rawValue
        // Deduplicate concurrent hydration calls for the same source.
        if let existingTask = activeHydrationTasks[key] {
            if !force {
                await existingTask.value
                return
            }
            existingTask.cancel()
            activeHydrationTasks[key] = nil
            activeHydrationRunIDs[key] = nil
        }

        guard let current = source(byID: sourceID),
              current.hasDynamicUpstream else {
            hydratingSourceIDs.remove(key)
            return
        }
        let targetUpstreamIDs: Set<String> = {
            if let explicit = upstreamIDs, !explicit.isEmpty { return explicit }
            return effectiveUpstreamIDs(for: current)
        }()
        if force {
            if targetUpstreamIDs.isEmpty {
                hydratedUpstreamKeys = hydratedUpstreamKeys.filter { !$0.hasPrefix("\(key)::") }
            } else {
                for uid in targetUpstreamIDs {
                    hydratedUpstreamKeys.remove("\(key)::\(uid)")
                }
            }
        } else {
            let countsByUp = worksByUpstream(for: current).byUpstream
            let allRequestedPresent = targetUpstreamIDs.isEmpty
                ? !current.catalog.isEmpty
                : targetUpstreamIDs.allSatisfy { !(countsByUp[$0]?.isEmpty ?? true) }
            if allRequestedPresent,
               let last = lastCloudHydrationAt[key],
               Date().timeIntervalSince(last) < 15 * 60 {
                hydratingSourceIDs.remove(key)
                return
            }
        }

        CloudHTTPAuthRegistry.shared.registerFromManifest(current)
        hydratingSourceIDs.insert(key)
        sourceHydrationErrors.removeValue(forKey: key)

        let runID = UUID()
        activeHydrationRunIDs[key] = runID

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.activeHydrationRunIDs[key] == runID {
                    self.hydratingSourceIDs.remove(key)
                    self.activeHydrationTasks[key] = nil
                    self.activeHydrationRunIDs[key] = nil
                }
            }

            let includeNSFW = self.effectiveShowNSFW(for: sourceID)
            let outcome = await UpstreamRunner.hydrateWithDiagnostics(current, includeNSFW: includeNSFW, upstreamIDs: targetUpstreamIDs) { [weak self] partial in
                guard let strongSelf = self else { return }
                let snapshot: (design: SourceDesignTheme?, passwordProtected: Bool, existingCat: [CatalogItem])? = await MainActor.run {
                    guard !Task.isCancelled,
                          strongSelf.activeHydrationRunIDs[key] == runID,
                          !partial.catalog.isEmpty,
                          let idx = strongSelf.sources.firstIndex(where: { $0.id == partial.id }) else { return nil }
                    return (
                        design: strongSelf.sources[idx].design ?? partial.design,
                        passwordProtected: strongSelf.sources[idx].passwordProtected,
                        existingCat: strongSelf.sources[idx].catalog
                    )
                }
                guard let snap = snapshot else { return }
                // Perform heavy catalog merge, metadata preservation, and work grouping OFF @MainActor
                // so scrolling & video playback stay smooth during large Google Drive folder crawls!
                let (prepared, bundle) = await Task.detached(priority: .userInitiated) {
                    var updated = partial
                    updated.design = snap.design
                    updated.passwordProtected = snap.passwordProtected
                    let combined = AppModel.mergeCatalogPreservingOtherUpstreams(
                        incoming: partial.catalog,
                        existing: snap.existingCat,
                        replacedUpstreamIDs: targetUpstreamIDs
                    )
                    updated.catalog = AppModel.preserveHarvestedMetadata(incoming: combined, existing: snap.existingCat)
                    let allUpIDs = updated.upstreams.map(\.id)
                    let grouped = AppModel.buildWorkGroupBundle(items: updated.catalog, sourceID: sourceID, upstreamIDs: allUpIDs)
                    return (updated, grouped)
                }.value
                await MainActor.run {
                    guard !Task.isCancelled,
                          strongSelf.activeHydrationRunIDs[key] == runID,
                          let idx = strongSelf.sources.firstIndex(where: { $0.id == prepared.id }) else { return }
                    strongSelf.sourceHydrationErrors.removeValue(forKey: key)
                    strongSelf.invalidateSourceCaches(for: sourceID, markDirty: false)
                    strongSelf.sources[idx] = prepared
                    let stamp = strongSelf.catalogStamp(for: prepared)
                    strongSelf.workGroupCache[key] = (stamp, bundle.works, bundle.byID)
                    strongSelf.worksByUpstreamCache[key] = (stamp, bundle.byUpstream, bundle.untagged)
                    strongSelf.prefetchLeadingCovers(for: prepared, limit: 8)
                }
            }

            guard !Task.isCancelled, self.activeHydrationRunIDs[key] == runID else { return }
            let hydrated = outcome.manifest
            let incomingForTargets: [CatalogItem] = targetUpstreamIDs.isEmpty
                ? hydrated.catalog
                : hydrated.catalog.filter { item in
                    targetUpstreamIDs.contains { Self.itemMatchesUpstream(item, upstreamID: $0) }
                }
            let succeededTargetIDs: Set<String> = Set(targetUpstreamIDs.filter { uid in
                incomingForTargets.contains { Self.itemMatchesUpstream($0, upstreamID: uid) }
            })
            if !incomingForTargets.isEmpty,
               let idx = self.sources.firstIndex(where: { $0.id == hydrated.id }) {
                let existingCat = self.sources[idx].catalog
                var updated = hydrated
                updated.design = self.sources[idx].design ?? hydrated.design
                updated.passwordProtected = self.sources[idx].passwordProtected
                let combined = Self.mergeCatalogPreservingOtherUpstreams(
                    incoming: incomingForTargets,
                    existing: existingCat,
                    replacedUpstreamIDs: succeededTargetIDs.isEmpty ? targetUpstreamIDs : succeededTargetIDs
                )
                updated.catalog = Self.preserveHarvestedMetadata(incoming: combined, existing: existingCat)
                if updated.catalog == existingCat && updated.upstreams == self.sources[idx].upstreams {
                    self.lastCloudHydrationAt[key] = Date()
                    for uid in succeededTargetIDs {
                        self.hydratedUpstreamKeys.insert("\(key)::\(uid)")
                    }
                    self.sourceHydrationErrors.removeValue(forKey: key)
                    self.markSourceHealthy(sourceID, itemCount: self.sources[idx].catalog.count)
                    self.prewarmLeadingDriveVideos(for: self.sources[idx])
                    return
                }
                let allUpIDs = updated.upstreams.map(\.id)
                let catalogSnapshot = updated.catalog
                let bundle = await Task.detached(priority: .userInitiated) {
                    AppModel.buildWorkGroupBundle(items: catalogSnapshot, sourceID: sourceID, upstreamIDs: allUpIDs)
                }.value
                guard !Task.isCancelled, self.activeHydrationRunIDs[key] == runID,
                      let commitIdx = self.sources.firstIndex(where: { $0.id == updated.id }) else { return }
                self.lastCloudHydrationAt[key] = Date()
                for uid in succeededTargetIDs {
                    self.hydratedUpstreamKeys.insert("\(key)::\(uid)")
                }
                self.sourceHydrationErrors.removeValue(forKey: key)
                // Clear stale browseStates errors strictly for upstreams that actually succeeded!
                let browsePrefix = "\(key)::"
                for bk in Array(self.browseStates.keys) where bk.hasPrefix(browsePrefix) {
                    let suffix = String(bk.dropFirst(browsePrefix.count))
                    let shouldClear: Bool = if targetUpstreamIDs.isEmpty {
                        true
                    } else if succeededTargetIDs.isEmpty {
                        false
                    } else {
                        succeededTargetIDs.contains { uid in suffix == uid || suffix.contains(uid) }
                    }
                    if shouldClear && self.browseStates[bk]?.errorMessage != nil {
                        self.browseStates[bk]?.errorMessage = nil
                    }
                }
                self.invalidateSourceCaches(for: sourceID)
                self.sources[commitIdx] = updated
                let stamp = self.catalogStamp(for: updated)
                self.workGroupCache[key] = (stamp, bundle.works, bundle.byID)
                self.worksByUpstreamCache[key] = (stamp, bundle.byUpstream, bundle.untagged)
                self.markSourceHealthy(sourceID, itemCount: updated.catalog.count)
                self.persistSoon()
                self.prefetchLeadingCovers(for: updated)
                self.prewarmLeadingDriveVideos(for: updated)
                let seededItems = incomingForTargets
                let upCacheKey: String? = targetUpstreamIDs.isEmpty ? nil : targetUpstreamIDs.sorted().joined(separator: ",")
                let hasMore = UpstreamRunner.supportsBrowseTabs(for: updated, includeNSFW: includeNSFW, upstreamIDs: targetUpstreamIDs)
                Task(priority: .utility) {
                    let seededWorks = CatalogWorkGrouper.group(items: seededItems, sourceID: sourceID)
                    await BrowsePageCache.shared.set(
                        sourceID: sourceID.rawValue,
                        upstreamID: upCacheKey,
                        sort: .popular,
                        genreSlug: nil,
                        items: seededItems,
                        works: seededWorks,
                        hasNextPage: hasMore
                    )
                }
                self.harvestMetadataForSource(sourceID)
            } else {
                // Never stamp hydratedUpstreamKeys or lastCloudHydrationAt on empty result so retrying immediately works!
                if let err = outcome.errorMessage, !err.isEmpty {
                    self.sourceHydrationErrors[key] = err
                } else {
                    self.sourceHydrationErrors[key] = "Không tải được dữ liệu từ nguồn này. Bấm Thử lại hoặc đổi trang trong nguồn."
                }
            }
        }
        activeHydrationTasks[key] = task
        await task.value
    }

    private nonisolated static func preserveHarvestedMetadata(incoming: [CatalogItem], existing: [CatalogItem]) -> [CatalogItem] {
        guard !existing.isEmpty else { return incoming }
        let byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        var byTitleKind: [String: [CatalogItem]] = [:]
        for item in existing {
            let key = "\(item.kind.rawValue)|\(item.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
            byTitleKind[key, default: []].append(item)
        }
        return incoming.map { item in
            let old: CatalogItem? = {
                if let direct = byID[item.id] { return direct }
                let key = "\(item.kind.rawValue)|\(item.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
                if let matches = byTitleKind[key], matches.count == 1 { return matches[0] }
                return nil
            }()
            guard let old else { return item }
            var copy = item
            if copy.coverURL == nil, AudioMetadataHarvester.artworkFileExists(for: old.coverURL) {
                copy.coverURL = old.coverURL
            }
            if copy.duration == nil { copy.duration = old.duration }
            if copy.album == nil { copy.album = old.album }
            if copy.artist == nil { copy.artist = old.artist }
            return copy
        }
    }

    private func preserveHarvestedMetadata(incoming: [CatalogItem], existing: [CatalogItem]) -> [CatalogItem] {
        Self.preserveHarvestedMetadata(incoming: incoming, existing: existing)
    }

    /// Removes stale local `meine-artwork-cache` file URLs off-MainActor and applies any cleanups in ONE batched `sources` assignment.
    func sanitizeStaleCacheCovers() {
        var urlsToCheck = Set<String>()
        for src in sources {
            for item in src.catalog {
                if let cover = item.coverURL, cover.contains("meine-artwork-cache") {
                    urlsToCheck.insert(cover)
                }
            }
        }
        if let activeCover = activeAudioItem?.coverURL, activeCover.contains("meine-artwork-cache") {
            urlsToCheck.insert(activeCover)
        }
        guard !urlsToCheck.isEmpty else { return }
        let snapshot = urlsToCheck
        Task(priority: .utility) { [weak self] in
            let missingURLs: Set<String> = await Task.detached(priority: .utility) {
                var missing = Set<String>()
                for raw in snapshot {
                    if !AudioMetadataHarvester.artworkFileExists(for: raw) {
                        missing.insert(raw)
                    }
                }
                return missing
            }.value
            guard !missingURLs.isEmpty else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                var updatedSources = self.sources
                var changedSourceIDs: [SourceID] = []
                for sIdx in updatedSources.indices {
                    var sourceChanged = false
                    for iIdx in updatedSources[sIdx].catalog.indices {
                        if let cover = updatedSources[sIdx].catalog[iIdx].coverURL,
                           missingURLs.contains(cover) {
                            updatedSources[sIdx].catalog[iIdx].coverURL = nil
                            sourceChanged = true
                        }
                    }
                    if sourceChanged {
                        changedSourceIDs.append(updatedSources[sIdx].id)
                    }
                }
                var changed = false
                if !changedSourceIDs.isEmpty {
                    self.sources = updatedSources
                    for sid in changedSourceIDs {
                        self.invalidateSourceCaches(for: sid)
                    }
                    changed = true
                }
                if let activeCover = self.activeAudioItem?.coverURL, missingURLs.contains(activeCover) {
                    self.activeAudioItem?.coverURL = nil
                    changed = true
                }
                if changed {
                    self.scheduleDebouncedPersist()
                }
            }
        }
    }

    /// Clears harvested local artwork cache references after user empties cache in Settings so tracks cleanly re-harvest.
    func clearHarvestedArtworkReferences() {
        sanitizeStaleCacheCovers()
        if let active = selectedHomeSource, active.catalog.contains(where: { $0.kind == .music }) {
            harvestMetadataForSource(active.id)
        }
    }

    private static func isRateLimitedDriveURL(_ raw: String?) -> Bool {
        guard let raw, !raw.isEmpty else { return false }
        if raw.lowercased().hasPrefix("meine-cloud://") { return true }
        guard let url = URL(string: raw), let host = url.host?.lowercased() else { return false }
        if host == "drive.google.com"
            || host == "docs.google.com"
            || host == "www.googleapis.com"
            || host.hasSuffix(".googleusercontent.com")
            || host == "drive.usercontent.google.com" {
            return true
        }
        return CloudMediaTypeSniffer.isCloudHost(url)
    }

    /// Harvests embedded MP4/ID3 artwork, title, artist, album, duration, and lyrics for a source's music tracks
    /// using bounded concurrency (3 parallel Byte-Range reads) and batched UI updates (every 6 items + final flush).
    func harvestMetadataForSource(_ sourceID: SourceID, limit: Int = 24) {
        guard let src = source(byID: sourceID) else { return }
        let key = sourceID.rawValue
        let currentVersion = sourceCatalogVersions[key] ?? 0
        if let existingTask = metadataHarvestTasks[key], !existingTask.isCancelled,
           metadataHarvestVersions[key] == currentVersion {
            return
        }
        let targets = src.catalog
            .filter {
                $0.kind == .music && $0.streamURL != nil
                    && !Self.isRateLimitedDriveURL($0.streamURL)
                    && ($0.coverURL == nil || $0.coverURL?.contains("meine-artwork-cache") == true || $0.duration == nil)
            }
            .prefix(limit)
        let snapshot = Array(targets)
        guard !snapshot.isEmpty else { return }

        metadataHarvestTasks[key]?.cancel()
        metadataHarvestVersions[key] = currentVersion
        metadataHarvestTasks[key] = Task(priority: .utility) { [weak self] in
            let maxConcurrent = 3
            var cursor = 0
            var pendingBatch: [(String, HarvestedAudioMetadata)] = []
            pendingBatch.reserveCapacity(6)

            await withTaskGroup(of: (String, HarvestedAudioMetadata?).self) { group in
                while cursor < min(maxConcurrent, snapshot.count) {
                    let item = snapshot[cursor]
                    cursor += 1
                    group.addTask {
                        let meta = await AudioMetadataHarvester.shared.harvest(item: item)
                        return (item.id, meta)
                    }
                }
                for await (itemID, meta) in group {
                    if Task.isCancelled { break }
                    if let meta {
                        pendingBatch.append((itemID, meta))
                        if pendingBatch.count >= 6 {
                            let batch = pendingBatch
                            pendingBatch.removeAll(keepingCapacity: true)
                            await MainActor.run { [weak self] in
                                self?.applyHarvestedMetadataBatch(batch, sourceID: sourceID)
                            }
                        }
                    }
                    if cursor < snapshot.count {
                        let nextItem = snapshot[cursor]
                        cursor += 1
                        group.addTask {
                            let meta = await AudioMetadataHarvester.shared.harvest(item: nextItem)
                            return (nextItem.id, meta)
                        }
                    }
                }
            }
            if !Task.isCancelled && !pendingBatch.isEmpty {
                let batch = pendingBatch
                await MainActor.run { [weak self] in
                    self?.applyHarvestedMetadataBatch(batch, sourceID: sourceID)
                }
            }
            await MainActor.run { [weak self] in
                if self?.metadataHarvestVersions[key] == currentVersion {
                    self?.metadataHarvestTasks.removeValue(forKey: key)
                }
            }
        }
    }

    /// Lazily harvests metadata for a single visible music item and coalesces mutations into 1.5s / 8-item batches
    /// so scrolling never triggers per-cell full-app invalidation or multi-MB catalog re-encoding storms.
    func harvestMetadataForItem(sourceID: SourceID, itemID: String) async {
        guard let item = item(sourceID: sourceID, itemID: itemID),
              item.kind == .music,
              item.streamURL != nil,
              !Self.isRateLimitedDriveURL(item.streamURL) else { return }
        let mayNeedHarvest = item.coverURL == nil
            || item.coverURL?.contains("meine-artwork-cache") == true
            || item.duration == nil
        guard mayNeedHarvest else { return }
        if let meta = await AudioMetadataHarvester.shared.harvest(item: item) {
            pendingHarvestQueue[sourceID, default: []].append((itemID, meta))
            let queuedCount = pendingHarvestQueue[sourceID]?.count ?? 0
            if queuedCount >= 8 {
                flushPendingHarvests()
            } else if harvestFlushTask == nil {
                harvestFlushTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    guard !Task.isCancelled else { return }
                    self?.flushPendingHarvests()
                }
            }
        }
    }

    private func flushPendingHarvests() {
        harvestFlushTask?.cancel()
        harvestFlushTask = nil
        let snapshot = pendingHarvestQueue
        pendingHarvestQueue.removeAll(keepingCapacity: true)
        for (sid, batch) in snapshot where !batch.isEmpty {
            applyHarvestedMetadataBatch(batch, sourceID: sid)
        }
    }

    private func applyHarvestedMetadataBatch(_ batch: [(String, HarvestedAudioMetadata)], sourceID: SourceID) {
        guard !batch.isEmpty,
              let sIdx = sources.firstIndex(where: { $0.id == sourceID }) else { return }
        var catalog = sources[sIdx].catalog
        var indexByID: [String: Int] = Dictionary(minimumCapacity: catalog.count)
        for idx in catalog.indices {
            indexByID[catalog[idx].id] = idx
        }
        var anyChanged = false

        for (itemID, meta) in batch {
            guard let iIdx = indexByID[itemID] else { continue }
            var item = catalog[iIdx]
            var changed = false

            if let cover = meta.coverURL, !cover.isEmpty, item.coverURL != cover {
                item.coverURL = cover
                changed = true
            }
            if let dur = meta.duration, dur > 1, item.duration == nil {
                item.duration = dur
                changed = true
            }
            if let rawTitle = meta.title {
                let clean = MediaFolderGrouper.decodeHTMLEntities(rawTitle)
                if !clean.isEmpty, clean != item.title {
                    item.title = clean
                    changed = true
                }
            }
            if let rawArtist = meta.artist {
                let clean = MediaFolderGrouper.decodeHTMLEntities(rawArtist)
                if !clean.isEmpty, (item.artist == nil || item.artist?.contains("&amp;") == true) {
                    item.artist = clean
                    changed = true
                }
            }
            if let rawAlbum = meta.album {
                let clean = MediaFolderGrouper.decodeHTMLEntities(rawAlbum)
                if !clean.isEmpty, item.album == nil {
                    item.album = clean
                    changed = true
                }
            }
            let composedSub: String? = {
                switch (item.artist, item.album) {
                case let (a?, al?) where !a.isEmpty && !al.isEmpty && a.lowercased() != al.lowercased():
                    return "\(a) · \(al)"
                case let (a?, _) where !a.isEmpty:
                    return a
                case let (_, al?) where !al.isEmpty:
                    return al
                default:
                    return nil
                }
            }()
            if let composedSub, composedSub != item.subtitle {
                item.subtitle = composedSub
                changed = true
            }
            if meta.hasEmbeddedLyrics {
                let lyricTags: Set<String> = ["LRC", "ELRC", "TTML", "YRC", "KRC", "QRC", "LYRIC"]
                if !item.tags.contains(where: { lyricTags.contains($0.uppercased()) }) {
                    item.tags.append("LYRIC")
                    changed = true
                }
            }
            if changed {
                catalog[iIdx] = item
                anyChanged = true
                if activeAudioSourceID == sourceID && activeAudioItem?.id == itemID {
                    activeAudioItem = item
                }
            }
        }
        guard anyChanged else { return }
        invalidateSourceCaches(for: sourceID)
        sources[sIdx].catalog = catalog
        scheduleDebouncedPersist()
    }

    func scheduleDebouncedPersist() {
        persistSoon(immediate: false)
    }

    func updateSourceDesign(_ design: SourceDesignTheme?, for sourceID: SourceID) {
        guard let idx = sources.firstIndex(where: { $0.id == sourceID }) else { return }
        sources[idx].design = design
        persistSoon()
    }

    func importLocalFolder(
        _ folderURL: URL,
        preAccessed: Bool = false,
        preBookmarkData: Data? = nil,
        relativeDocumentsSubpath: String? = nil,
        customName: String? = nil,
        templateDesign: SourceDesignTheme? = nil,
        filterKind: MediaKind? = nil,
        allowEmpty: Bool = false,
        completion: (@MainActor (Bool, String?) -> Void)? = nil
    ) {
        let resolvedRelSubpath = relativeDocumentsSubpath ?? LocalFolderManager.relativeSubpathIfInsideDocuments(folderURL)
        let accessed: Bool
        if resolvedRelSubpath != nil {
            accessed = preAccessed
        } else {
            accessed = preAccessed || folderURL.startAccessingSecurityScopedResource()
        }
        let trimmedCustom = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let displayName = trimmedCustom.isEmpty ? folderURL.lastPathComponent : trimmedCustom
        let stableCustomID: SourceID? = resolvedRelSubpath.map { sub in
            SourceID(rawValue: "local.meine.managed.\(StableHash.sha256Hex(of: sub.lowercased()).prefix(12))")
        }

        Task {
            activeBackgroundStatus = "Đang quét thư mục \(displayName)…"
            defer { activeBackgroundStatus = nil }

            let scanOutcome: (report: LocalFolderScanner.FolderScanReport, bookmarkData: Data?) = await Task.detached(priority: .userInitiated) {
                let bookmark: Data?
                if let preBookmarkData, !preBookmarkData.isEmpty {
                    bookmark = preBookmarkData
                } else if resolvedRelSubpath != nil {
                    bookmark = Data()
                } else {
                    bookmark = (try? folderURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
                        ?? (try? folderURL.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil))
                }
                let report = LocalFolderScanner.scanFolderDetailed(folderURL, customSourceID: stableCustomID)
                return (report, bookmark)
            }.value

            var manifest = scanOutcome.report.manifest
            let report = scanOutcome.report
            let bookmarkData = scanOutcome.bookmarkData

            if !trimmedCustom.isEmpty {
                manifest.name = trimmedCustom
            }
            if let templateDesign {
                manifest.design = templateDesign
            }
            if let filterKind {
                let filtered = manifest.catalog.filter { $0.kind == filterKind }
                if !filtered.isEmpty {
                    manifest.catalog = filtered
                }
            }
            guard !manifest.catalog.isEmpty || allowEmpty else {
                if accessed { folderURL.stopAccessingSecurityScopedResource() }
                let msg: String
                if report.permissionDenied {
                    msg = "Chưa có quyền đọc \"\(manifest.name)\". Thử nhập dạng .ZIP."
                } else if report.totalFilesSeen > 0 {
                    let exts = report.unsupportedExtensions.prefix(4).map { ".\($0)" }.joined(separator: ", ")
                    let extHint = exts.isEmpty ? "" : " (\(exts))"
                    msg = "Thư mục \"\(manifest.name)\" có \(report.totalFilesSeen) tệp\(extHint) nhưng chưa có phim, nhạc, truyện hoặc sách hỗ trợ."
                } else {
                    msg = "Thư mục \"\(manifest.name)\" đang trống."
                }
                showError(msg)
                completion?(false, msg)
                return
            }

            let record = LocalFolderBookmark(
                id: UUID().uuidString,
                name: manifest.name,
                bookmarkData: bookmarkData ?? Data(),
                addedAt: Date(),
                filterKindRaw: filterKind?.rawValue,
                sourceIDRaw: manifest.id.rawValue,
                relativeDocumentsSubpath: resolvedRelSubpath
            )
            let removedBookmarks = localBookmarks.filter {
                ($0.sourceIDRaw == manifest.id.rawValue && $0.upstreamID == nil)
                    || (resolvedRelSubpath != nil && $0.relativeDocumentsSubpath == resolvedRelSubpath)
                    || ($0.sourceIDRaw == nil && $0.name == record.name)
            }
            for oldBM in removedBookmarks {
                if let prev = activeScopedURLs.removeValue(forKey: oldBM.id), prev != folderURL {
                    prev.stopAccessingSecurityScopedResource()
                }
            }
            localBookmarks.removeAll { bm in removedBookmarks.contains(where: { $0.id == bm.id }) }
            localBookmarks.append(record)
            bookmarksDirty = true

            if accessed {
                if let prev = activeScopedURLs[record.id], prev != folderURL {
                    prev.stopAccessingSecurityScopedResource()
                }
                activeScopedURLs[record.id] = folderURL
                LocalFileAccessBroker.shared.registerRoot(folderURL, forSourceID: manifest.id.rawValue)
                LocalFileAccessBroker.shared.notifyBookmarksReady()
            }
            importManifest(manifest)
            completion?(true, nil)
        }
    }

    /// Streams a `.zip` folder archive into `Documents/MeineSources/<Name>/` using constant ~512 KB RAM (supports ZIP64 >4 GB),
    /// unwraps single outer directories, scans all media with subfolder structure preserved, and registers a bookmark-free local source.
    func importZIPFolderSource(
        zipURL: URL,
        deleteSourceZIPAfterExtract: Bool = true,
        customName: String? = nil,
        templateDesign: SourceDesignTheme? = nil,
        filterKind: MediaKind? = nil,
        onProgress: (@MainActor (ZIPExtractionProgress) -> Void)? = nil,
        completion: (@MainActor (Bool, String?) -> Void)? = nil
    ) {
        let trimmedCustom = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawBaseName = zipURL.deletingPathExtension().lastPathComponent
        let suggestedName = trimmedCustom.isEmpty ? (rawBaseName.isEmpty ? "Thư mục ZIP" : rawBaseName) : trimmedCustom

        Task {
            activeBackgroundStatus = "Đang nạp \(suggestedName)…"
            defer { activeBackgroundStatus = nil }

            enum ZIPImportOutcome: Sendable {
                case success(destURL: URL, relativeSubpath: String?, externalBookmark: Data, report: LocalFolderScanner.FolderScanReport?, lazyManifest: SourceManifest?, extraction: ZIPExtractionResult?)
                case failure(String)
            }

            let outcome: ZIPImportOutcome = await Task.detached(priority: .userInitiated) {
                let accessed = zipURL.startAccessingSecurityScopedResource()
                defer { if accessed { zipURL.stopAccessingSecurityScopedResource() } }

                let fileSize = (try? zipURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                if fileSize > LazyZIPArchiveEngine.thresholdBytes {
                    do {
                        if deleteSourceZIPAfterExtract,
                           let allocated = LocalFolderManager.allocateUniqueSourceFolder(suggestedName: suggestedName) {
                            let destZIP = allocated.url.appendingPathComponent(zipURL.lastPathComponent)
                            try? FileManager.default.removeItem(at: destZIP)
                            try FileManager.default.moveItem(at: zipURL, to: destZIP)
                            let stableID = SourceID(rawValue: "local.lazyzip.\(StableHash.sha256Hex(of: allocated.relativeSubpath.lowercased()).prefix(12))")
                            let manifest = try LazyZIPArchiveEngine.mountSource(
                                at: destZIP,
                                customSourceID: stableID,
                                displayName: trimmedCustom.isEmpty ? suggestedName : trimmedCustom
                            )
                            guard !manifest.catalog.isEmpty else {
                                try? FileManager.default.removeItem(at: allocated.url)
                                return .failure("Kho ZIP lớn không chứa phim, nhạc, truyện hoặc sách hỗ trợ.")
                            }
                            return .success(destURL: destZIP, relativeSubpath: allocated.relativeSubpath, externalBookmark: Data(), report: nil, lazyManifest: manifest, extraction: nil)
                        } else {
                            let extBookmark = (try? zipURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
                                ?? (try? zipURL.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil))
                                ?? Data()
                            if !extBookmark.isEmpty {
                                LazyZIPArchiveEngine.registerExternalBookmark(extBookmark, forArchivePath: zipURL.path)
                            }
                            let manifest = try LazyZIPArchiveEngine.mountSource(
                                at: zipURL,
                                displayName: trimmedCustom.isEmpty ? suggestedName : trimmedCustom
                            )
                            guard !manifest.catalog.isEmpty else {
                                return .failure("Kho ZIP lớn không chứa phim, nhạc, truyện hoặc sách hỗ trợ.")
                            }
                            return .success(destURL: zipURL, relativeSubpath: nil, externalBookmark: extBookmark, report: nil, lazyManifest: manifest, extraction: nil)
                        }
                    } catch {
                        return .failure("Lỗi đọc mục lục ZIP lớn: \(error.localizedDescription)")
                    }
                }

                defer {
                    if deleteSourceZIPAfterExtract {
                        try? FileManager.default.removeItem(at: zipURL)
                    }
                }

                guard let allocated = LocalFolderManager.allocateUniqueSourceFolder(suggestedName: suggestedName) else {
                    return .failure("Không thể tạo thư mục đích trong Documents/MeineSources.")
                }
                let stableID = SourceID(rawValue: "local.meine.managed.\(StableHash.sha256Hex(of: allocated.relativeSubpath.lowercased()).prefix(12))")

                do {
                    let result = try ZIPStreamArchive.extractArchive(at: zipURL, to: allocated.url) { prog in
                        if let onProgress {
                            Task { @MainActor in
                                onProgress(prog)
                            }
                        }
                    }
                    let report = LocalFolderScanner.scanFolderDetailed(allocated.url, customSourceID: stableID)
                    if report.manifest.catalog.isEmpty {
                        try? FileManager.default.removeItem(at: allocated.url)
                        return .failure("Tệp ZIP đã giải nén (\(result.extractedFileCount) tệp) nhưng không chứa phim, nhạc, truyện hoặc sách hỗ trợ.")
                    }
                    return .success(destURL: allocated.url, relativeSubpath: allocated.relativeSubpath, externalBookmark: Data(), report: report, lazyManifest: nil, extraction: result)
                } catch {
                    try? FileManager.default.removeItem(at: allocated.url)
                    return .failure(error.localizedDescription)
                }
            }.value

            switch outcome {
            case .failure(let message):
                showError(message)
                completion?(false, message)
            case .success(_, let relativeSubpath, let externalBookmark, let report, let lazyManifest, let extraction):
                var manifest: SourceManifest
                if let lm = lazyManifest {
                    manifest = lm
                } else if let rep = report {
                    manifest = rep.manifest
                    if !trimmedCustom.isEmpty {
                        manifest.name = trimmedCustom
                    } else if let unwrapped = extraction?.unwrappedRootFolder, !unwrapped.isEmpty {
                        manifest.name = unwrapped
                    } else {
                        manifest.name = suggestedName
                    }
                } else {
                    showError("Không tạo được danh mục nguồn ZIP.")
                    completion?(false, "Không tạo được danh mục nguồn ZIP.")
                    return
                }
                if let templateDesign {
                    manifest.design = templateDesign
                }
                if let filterKind {
                    let filtered = manifest.catalog.filter { $0.kind == filterKind }
                    if !filtered.isEmpty { manifest.catalog = filtered }
                }

                let record = LocalFolderBookmark(
                    id: UUID().uuidString,
                    name: manifest.name,
                    bookmarkData: externalBookmark,
                    addedAt: Date(),
                    filterKindRaw: filterKind?.rawValue,
                    sourceIDRaw: manifest.id.rawValue,
                    relativeDocumentsSubpath: relativeSubpath
                )
                localBookmarks.removeAll {
                    $0.sourceIDRaw == manifest.id.rawValue || (relativeSubpath != nil && $0.relativeDocumentsSubpath == relativeSubpath)
                }
                localBookmarks.append(record)
                bookmarksDirty = true

                importManifest(manifest)
                if lazyManifest != nil {
                    showHUD("Đã gắn nhanh \(manifest.catalog.count) mục từ ZIP lớn (0s giải nén)")
                } else {
                    showHUD("Đã nhập \(manifest.catalog.count) mục từ ZIP \(manifest.name)")
                }
                completion?(true, nil)
            }
        }
    }

    @discardableResult
    func rescanLocalSource(_ sourceID: SourceID) async -> Bool {
        guard let bookmark = localBookmarks.first(where: { $0.sourceIDRaw == sourceID.rawValue }) else {
            showError("Không tìm thấy đường dẫn thư mục đã lưu cho nguồn này.")
            return false
        }
        activeBackgroundStatus = "Đang quét lại \(bookmark.name)…"
        defer { activeBackgroundStatus = nil }

        let targetSourceID = bookmark.sourceIDRaw.map(SourceID.init(rawValue:))
        let resolved: (url: URL, accessed: Bool, report: LocalFolderScanner.FolderScanReport, freshBookmark: Data?)? = await Task.detached(priority: .userInitiated) {
            if let rel = bookmark.relativeDocumentsSubpath,
               let managed = LocalFolderManager.resolveManagedFolder(relativeSubpath: rel) {
                let cleanedRel = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                let scanRecursive = cleanedRel != "." && cleanedRel != "Thư viện Meine"
                let report = LocalFolderScanner.scanFolderDetailed(managed, customSourceID: targetSourceID, recursive: scanRecursive)
                return (managed, false, report, nil)
            }
            var stale = false
            guard !bookmark.bookmarkData.isEmpty,
                  let url = try? URL(resolvingBookmarkData: bookmark.bookmarkData, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                return nil
            }
            let accessed = url.startAccessingSecurityScopedResource()
            let report = LocalFolderScanner.scanFolderDetailed(url, customSourceID: targetSourceID)
            var fresh: Data? = nil
            if stale {
                fresh = (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
                    ?? (try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil))
            }
            let activeBM = fresh ?? bookmark.bookmarkData
            if !activeBM.isEmpty && url.pathExtension.lowercased() == "zip" {
                LazyZIPArchiveEngine.registerExternalBookmark(activeBM, forArchivePath: url.path)
            }
            return (url, accessed, report, fresh)
        }.value

        guard let resolved else {
            showError("Quyền truy cập thư mục \"\(bookmark.name)\" đã hết hạn. Hãy chọn lại thư mục này.")
            return false
        }
        if resolved.report.permissionDenied {
            if resolved.accessed { resolved.url.stopAccessingSecurityScopedResource() }
            showError("Không đọc được thư mục \"\(bookmark.name)\". Hãy kiểm tra ổ đĩa hoặc cấp quyền lại.")
            return false
        }

        var manifest = resolved.report.manifest
        if let rawKind = bookmark.filterKindRaw, let kind = MediaKind(rawValue: rawKind) {
            let filtered = manifest.catalog.filter { $0.kind == kind }
            if !filtered.isEmpty { manifest.catalog = filtered }
        }
        if !bookmark.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            manifest.name = bookmark.name
        }
        if let fresh = resolved.freshBookmark,
           let bIdx = localBookmarks.firstIndex(where: { $0.id == bookmark.id }) {
            localBookmarks[bIdx].bookmarkData = fresh
            bookmarksDirty = true
        }
        if resolved.accessed {
            if let prev = activeScopedURLs[bookmark.id], prev != resolved.url {
                prev.stopAccessingSecurityScopedResource()
            }
            activeScopedURLs[bookmark.id] = resolved.url
            let brokerKey = bookmark.upstreamID.map { "\(bookmark.sourceIDRaw ?? manifest.id.rawValue)::\($0)" } ?? manifest.id.rawValue
            LocalFileAccessBroker.shared.registerRoot(resolved.url, forSourceID: brokerKey)
            LocalFileAccessBroker.shared.registerRoot(resolved.url, forSourceID: bookmark.sourceIDRaw ?? manifest.id.rawValue)
            LocalFileAccessBroker.shared.notifyBookmarksReady()
        }
        if let upID = bookmark.upstreamID,
           let parentRaw = bookmark.sourceIDRaw,
           let pIdx = sources.firstIndex(where: { $0.id.rawValue == parentRaw }) {
            let upTag = "up:\(upID)"
            let taggedIncoming = manifest.catalog.map { item -> CatalogItem in
                var copy = item
                if !copy.tags.contains(upTag) { copy.tags.append(upTag) }
                return copy
            }
            let others = sources[pIdx].catalog.filter { !$0.tags.contains(upTag) }
            sources[pIdx].catalog = others + preserveHarvestedMetadata(incoming: taggedIncoming, existing: sources[pIdx].catalog)
            invalidateSourceCaches(for: sources[pIdx].id)
            persistSoon()
            showHUD("Đã quét \(taggedIncoming.count) mục từ \(bookmark.name)")
            return true
        }
        if let idx = sources.firstIndex(where: { $0.id == manifest.id }) {
            let existingSource = sources[idx]
            var merged = Self.mergePreservingNonLocalUpstreams(incomingLocal: manifest, existing: existingSource)
            merged.name = existingSource.name
            merged.passwordProtected = existingSource.passwordProtected
            if merged.design == nil { merged.design = existingSource.design }
            merged.catalog = preserveHarvestedMetadata(incoming: merged.catalog, existing: existingSource.catalog)
            invalidateSourceCaches(for: manifest.id)
            sources[idx] = merged
        } else {
            invalidateSourceCaches(for: manifest.id)
            sources.append(manifest)
            rebuildSourceIndex()
        }
        persistSoon()
        showHUD("Đã quét \(manifest.catalog.count) mục từ \(manifest.name)")
        if manifest.catalog.contains(where: { $0.kind == .music }) {
            harvestMetadataForSource(manifest.id)
        }
        return true
    }

    /// Attaches a local folder security-scoped bookmark as an upstream inside a Personal Multi-Type Source
    /// without overwriting or deleting sibling upstreams or revoking their security scopes.
    func attachLocalFolderBookmark(
        name: String,
        bookmarkData: Data,
        filterKind: MediaKind?,
        to sourceID: SourceID,
        upstreamID: String,
        scopedFolderURL: URL? = nil,
        relativeDocumentsSubpath: String? = nil
    ) {
        let bm = LocalFolderBookmark(
            id: UUID().uuidString,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Thư mục máy" : name,
            bookmarkData: bookmarkData,
            addedAt: Date(),
            filterKindRaw: filterKind?.rawValue,
            sourceIDRaw: sourceID.rawValue,
            relativeDocumentsSubpath: relativeDocumentsSubpath,
            upstreamID: upstreamID
        )
        localBookmarks.removeAll { $0.sourceIDRaw == sourceID.rawValue && $0.upstreamID == upstreamID }
        localBookmarks.append(bm)
        if let scopedFolderURL {
            activeScopedURLs[bm.id] = scopedFolderURL
            LocalFileAccessBroker.shared.registerRoot(scopedFolderURL, forSourceID: "\(sourceID.rawValue)::\(upstreamID)")
            LocalFileAccessBroker.shared.notifyBookmarksReady()
        }
        bookmarksDirty = true
        persistSoon()
        rescanLocalBookmarksAsync()
    }

    func deleteLocalBookmark(_ bookmarkID: String) {
        guard let bm = localBookmarks.first(where: { $0.id == bookmarkID }) else { return }
        localBookmarks.removeAll { $0.id == bookmarkID }
        bookmarksDirty = true
        if let scoped = activeScopedURLs.removeValue(forKey: bookmarkID) {
            scoped.stopAccessingSecurityScopedResource()
        }
        if let upID = bm.upstreamID,
           let rawSID = bm.sourceIDRaw,
           let sIdx = sources.firstIndex(where: { $0.id.rawValue == rawSID }) {
            let upTag = "up:\(upID)"
            sources[sIdx].upstreams.removeAll { $0.id == upID }
            sources[sIdx].catalog.removeAll { $0.tags.contains(upTag) }
            invalidateSourceCaches(for: sources[sIdx].id)
            LocalFileAccessBroker.shared.unregisterRoot(forSourceID: "\(rawSID)::\(upID)")
            persistSoon()
            return
        }
        if let rawSID = bm.sourceIDRaw {
            removeSource(SourceID(rawValue: rawSID))
        } else {
            persistSoon()
        }
    }

    /// Saves a newly cut, spliced, or mixed `.m4a` export from AudioMixStudioSheet into the dedicated "Meine Studio" local source.
    func saveExportedStudioTrack(
        url: URL,
        title: String,
        artist: String,
        coverURL: String?,
        duration: Double
    ) {
        let studioSourceID = SourceID(rawValue: "local.meine.studio")
        let item = CatalogItem(
            id: "studio-\(UUID().uuidString)",
            title: title,
            subtitle: artist,
            kind: .music,
            symbol: "waveform.badge.plus",
            streamURL: "meine-studio://\(url.lastPathComponent)",
            coverURL: coverURL,
            badge: "M4A",
            tags: ["Nhạc", "STUDIO", "MIX"],
            duration: duration > 0 ? duration : nil,
            artist: artist,
            album: "Meine Studio",
            seriesID: "meine-studio-mixes"
        )
        invalidateSourceCaches(for: studioSourceID)
        removedSourceIDs.remove(studioSourceID.rawValue)
        if let idx = sources.firstIndex(where: { $0.id == studioSourceID }) {
            sources[idx].catalog.insert(item, at: 0)
        } else {
            let manifest = SourceManifest(
                id: studioSourceID,
                name: "Meine Studio",
                version: "studio-1",
                design: SourceDesignTheme(
                    eyebrow: "STUDIO MIX & CUT",
                    tagline: "Các bản cắt ghép và phối nhạc cá nhân",
                    iconSymbol: "waveform.badge.plus",
                    accentHex: "#6D78F9",
                    defaultLayout: "trackList"
                ),
                upstreams: [],
                mirrors: [],
                home: nil,
                catalog: [item]
            )
            sources.insert(manifest, at: 0)
        }
        persistSoon()
    }

    /// Auto-discovers folders and loose media dropped by the user into `Files › Trên iPhone của tôi › Meine`
    /// (including `Thư viện Meine/Mây`, `Thư viện Meine/*`, `MeineSources/*`, and top-level `Documents/*`).
    @discardableResult
    func syncDocumentsLibrarySources(force: Bool = false) async -> Int {
        guard !isSyncingDocumentsSources else { return 0 }
        isSyncingDocumentsSources = true
        defer { isSyncingDocumentsSources = false }

        if force {
            dismissedDocumentsSubpaths.removeAll()
        }
        let dismissedSnapshot = dismissedDocumentsSubpaths

        // Snapshot existing bookmark/source mappings to avoid duplicate sources
        let existingBySubpath: [String: SourceID] = Dictionary(
            localBookmarks.compactMap { bm -> (String, SourceID)? in
                guard let sub = bm.relativeDocumentsSubpath,
                      let rawID = bm.sourceIDRaw else { return nil }
                return (sub, SourceID(rawValue: rawID))
            },
            uniquingKeysWith: { first, _ in first }
        )

        struct ScannedDocSource: Sendable {
            var folder: LocalFolderManager.DiscoveredDocumentsFolder
            var sourceID: SourceID
            var manifest: SourceManifest
        }

        let scanned: [ScannedDocSource] = await Task.detached(priority: .utility) {
            let discovered = LocalFolderManager.discoverDocumentsSources()
            var out: [ScannedDocSource] = []
            for folder in discovered {
                if !force && dismissedSnapshot.contains(folder.relativeSubpath) {
                    continue
                }
                let sid = existingBySubpath[folder.relativeSubpath]
                    ?? SourceID(rawValue: "local.docs.\(StableHash.sha256Hex(of: folder.relativeSubpath).prefix(16))")
                let report = LocalFolderScanner.scanFolderDetailed(
                    folder.url,
                    customSourceID: sid,
                    recursive: folder.recursive
                )
                guard !report.permissionDenied, !report.manifest.catalog.isEmpty else { continue }
                var manifest = report.manifest
                manifest.name = folder.name
                out.append(ScannedDocSource(folder: folder, sourceID: sid, manifest: manifest))
            }
            return out
        }.value

        var changedCount = 0
        for entry in scanned {
            let sid = entry.sourceID
            let sub = entry.folder.relativeSubpath

            // Ensure bookmark exists so rescan & persistence track this Documents folder cleanly
            if !localBookmarks.contains(where: { $0.relativeDocumentsSubpath == sub || $0.sourceIDRaw == sid.rawValue }) {
                localBookmarks.append(
                    LocalFolderBookmark(
                        id: "docs-\(StableHash.sha256Hex(of: sub).prefix(12))",
                        name: entry.folder.name,
                        bookmarkData: Data(),
                        addedAt: Date(),
                        sourceIDRaw: sid.rawValue,
                        relativeDocumentsSubpath: sub
                    )
                )
                bookmarksDirty = true
            }

            if let idx = sources.firstIndex(where: { $0.id == sid }) {
                let existingSource = sources[idx]
                var incomingManifest = entry.manifest
                if let bm = localBookmarks.first(where: { $0.sourceIDRaw == sid.rawValue || $0.relativeDocumentsSubpath == sub }),
                   let rawKind = bm.filterKindRaw, let kind = MediaKind(rawValue: rawKind) {
                    let filtered = incomingManifest.catalog.filter { $0.kind == kind }
                    if !filtered.isEmpty { incomingManifest.catalog = filtered }
                }
                var merged = Self.mergePreservingNonLocalUpstreams(incomingLocal: incomingManifest, existing: existingSource)
                merged.name = existingSource.name
                merged.passwordProtected = existingSource.passwordProtected
                if merged.design == nil { merged.design = existingSource.design }
                merged.catalog = preserveHarvestedMetadata(incoming: merged.catalog, existing: existingSource.catalog)
                pendingSplitCatalogIDs.remove(sid.rawValue)
                if merged.catalog != existingSource.catalog || merged.upstreams != existingSource.upstreams {
                    invalidateSourceCaches(for: sid)
                    sources[idx] = merged
                    changedCount += 1
                }
            } else {
                var fresh = entry.manifest
                if fresh.design == nil {
                    fresh.design = SourceDesignTheme(
                        tagline: "Thư viện trên iPhone · \(entry.folder.name)",
                        iconSymbol: "folder.fill",
                        accentHex: "#38BDF8"
                    )
                }
                pendingSplitCatalogIDs.remove(sid.rawValue)
                invalidateSourceCaches(for: sid)
                removedSourceIDs.remove(sid.rawValue)
                sources.append(fresh)
                rebuildSourceIndex()
                changedCount += 1
            }
        }

        if changedCount > 0 || (force && !scanned.isEmpty) {
            if activeHomeSourceID == nil || selectedHomeSource?.id.rawValue == "meine.demo",
               let firstNew = scanned.first {
                activeHomeSourceID = firstNew.sourceID.rawValue
            }
            persistSoon()
            LocalFileAccessBroker.shared.notifyBookmarksReady()
            if force {
                showHUD("Đã quét thấy \(scanned.count) thư mục trong Thư viện Meine")
            }
        } else if force {
            showHUD("Không thấy tệp media mới trong Thư viện Meine")
        }
        return scanned.count
    }

    /// Handles `meine://` OAuth deep links, `magnet:` torrents, `tachiyomi://` / `mihon://` repo links, AND files/folders opened from iOS Files, Safari Downloads, AirDrop, or Share Sheet ("Mở bằng Meine").
    func handleIncomingExternalURL(_ url: URL) {
        if !url.isFileURL {
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "magnet" {
                pendingMagnetURL = url.absoluteString
                pendingVaultTabRequest = "cloud"
                activeRootTab = 1
                showHUD("Đã nhận liên kết Magnet — mở Kho Cloud / PikPak…")
                return
            }
            if scheme == "meine" {
                let host = url.host?.lowercased() ?? ""
                if host == "widget" {
                    if activeAudioItem != nil {
                        if !isAudioPlayerVisible {
                            presentMiniPlayer = true
                        }
                    } else {
                        activeRootTab = 0
                    }
                    return
                }
                if host == "share-inbox" {
                    drainShareExtensionInbox()
                    return
                }
                if host == "overlay-repo",
                   let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                   let rawRepoURL = comps.queryItems?.first(where: { $0.name == "url" })?.value,
                   !rawRepoURL.isEmpty {
                    let repoName = comps.queryItems?.first(where: { $0.name == "name" })?.value
                    Task {
                        do {
                            let sub = try await PersonalOverlayVault.shared.subscribeRepo(name: repoName, indexURL: rawRepoURL)
                            await MainActor.run {
                                self.showHUD("Đã thêm kho chia sẻ \"\(sub.name)\" (\(sub.entryCount) mục)")
                            }
                        } catch {
                            await MainActor.run {
                                self.showHUD("Lỗi kho chia sẻ: \(error.localizedDescription)")
                            }
                        }
                    }
                    return
                }
                let handled = AIProviderOAuthSession.shared.handleDeepLinkCallback(url)
                if handled {
                    showHUD("Đã nhận phản hồi đăng nhập OAuth")
                }
            } else if scheme == "tachiyomi" || scheme == "mihon" {
                let normalized = MihonRepoParser.normalizedRepoURLString(from: url.absoluteString)
                if !normalized.isEmpty {
                    let displayHost = URL(string: normalized)?.host ?? "Kho tiện ích"
                    saveMihonRepo(name: displayHost, repoURL: normalized, shortName: "EXT")
                    pendingMihonRepoURL = normalized
                    activeRootTab = 0
                    showHUD("Đang mở kho tiện ích…")
                }
            }
            return
        }

        // Handle `.meineoverlay.json` shared personal/community overlay packs directly
        if url.lastPathComponent.lowercased().hasSuffix(".meineoverlay.json") {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                Task {
                    do {
                        let res = try await PersonalOverlayVault.shared.importPackData(data, asPersonal: true)
                        await MainActor.run {
                            self.showHUD("Đã nhập \(res.importedCount) bản chỉnh sửa từ \"\(res.packName)\"")
                        }
                    } catch {
                        await MainActor.run {
                            self.showHUD("Không đọc được gói chỉnh sửa: \(error.localizedDescription)")
                        }
                    }
                }
                return
            }
        }

        // Handle `.torrent` files directly by converting info-dict to canonical magnet URI and routing to PikPak Cloud Vault!
        if url.pathExtension.lowercased() == "torrent" {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let parsed = try TorrentBencodeParser.parse(data: data)
                pendingMagnetURL = parsed.magnetURI
                pendingVaultTabRequest = "cloud"
                activeRootTab = 1
                showHUD("Đã đọc torrent: \(parsed.displayName)")
            } catch {
                showError("Không thể đọc tệp .torrent: \(error.localizedDescription)")
            }
            return
        }

        // Start security-scoped access BEFORE probing `.isDirectoryKey` (iOS Files external folder URLs fail resourceValues otherwise!)
        let preAccessed = url.startAccessingSecurityScopedResource()
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        if isDir {
            let rel = LocalFolderManager.relativeSubpathIfInsideDocuments(url)
            let bm = rel == nil
                ? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
                : nil
            importLocalFolder(
                url,
                preAccessed: preAccessed,
                preBookmarkData: bm,
                relativeDocumentsSubpath: rel
            )
            return
        }
        if preAccessed { url.stopAccessingSecurityScopedResource() }

        enum ExternalImportOutcome: Sendable {
            case manifest(SourceManifest)
            case manifests([SourceManifest])
            case playlistText(String)
            case folderZIP(URL)
            case mediaItem(CatalogItem)
            case unsupported(String)
        }

        Task {
            let outcome: ExternalImportOutcome = await Task.detached(priority: .userInitiated) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }

                let ext = url.pathExtension.lowercased()
                if ext == "json", let data = try? Data(contentsOf: url) {
                    if let manifest = try? SourceImporter.decode(data: data) {
                        return .manifest(manifest)
                    }
                    if let text = TextEncodingDecoder.decode(data),
                       (text.contains("\"items\"") || text.contains("\"collection\"")) {
                        return .playlistText(text)
                    }
                }

                // Smart `.zip` classification: supports single vBook plugin.zip (real plugin.json), multi-plugin bundles,
                // Meine JSON/M3U zips, AND media folder archives!
                if ext == "zip" {
                    let zipClass = VBookPackageStore.inspectAndStageLocalZIP(at: url)
                    switch zipClass {
                    case .manifests(let list) where !list.isEmpty:
                        return list.count == 1 ? .manifest(list[0]) : .manifests(list)
                    case .vbookBundle(let repo) where !repo.entries.isEmpty:
                        let manifests = repo.entries.map { VBookRepoParser.makeManifest(from: $0, repoURL: repo.repoURL, repoDefaultAudioMode: repo.defaultAudioMode) }
                        return .manifests(manifests)
                    case .mediaFolderArchive(let stagedZIP):
                        return .folderZIP(stagedZIP)
                    default:
                        break
                    }
                }

                let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                    ?? URL(fileURLWithPath: NSTemporaryDirectory())
                let inboxDir = base.appendingPathComponent("Meine/Inbox", isDirectory: true)
                try? FileManager.default.createDirectory(at: inboxDir, withIntermediateDirectories: true)

                let filename = url.lastPathComponent.isEmpty ? "media-\(UUID().uuidString)" : url.lastPathComponent
                let destURL = inboxDir.appendingPathComponent(filename)
                if destURL.standardizedFileURL != url.standardizedFileURL {
                    try? FileManager.default.removeItem(at: destURL)
                    do {
                        try FileManager.default.copyItem(at: url, to: destURL)
                    } catch {
                        return .unsupported("Không thể sao chép tệp \(filename).")
                    }
                }

                if let item = LocalFolderScanner.scanSingleFile(destURL, rootFolderName: "Tệp đã mở") {
                    return .mediaItem(item)
                }
                return .unsupported("Định dạng .\(ext.isEmpty ? "?" : ext) chưa có nội dung nguồn hoặc media đọc được.")
            }.value

            switch outcome {
            case .manifest(let manifest):
                importManifest(manifest)
                showHUD("Đã nạp nguồn \(manifest.name)")
            case .manifests(let list):
                for m in list {
                    importManifest(m)
                }
                showHUD("Đã nạp \(list.count) nguồn từ tệp ZIP")
            case .playlistText(let text):
                if importPublicPlaylistPayload(text) {
                    showHUD("Đã nhập danh sách phát")
                } else {
                    showError("Tệp JSON không đúng chuẩn nguồn hoặc danh sách Meine.")
                }
            case .folderZIP(let tempZIP):
                let parentDir = tempZIP.deletingLastPathComponent()
                let isTempDir = parentDir.lastPathComponent.hasPrefix("meine-zip-")
                    || parentDir.lastPathComponent.hasPrefix("meine-smartzip-")
                importZIPFolderSource(
                    zipURL: tempZIP,
                    deleteSourceZIPAfterExtract: isTempDir,
                    completion: { _, _ in
                        if isTempDir {
                            try? FileManager.default.removeItem(at: parentDir)
                        }
                    }
                )
            case .mediaItem(let item):
                let inboxSourceID = SourceID(rawValue: "local.meine.inbox")
                invalidateSourceCaches(for: inboxSourceID)
                removedSourceIDs.remove(inboxSourceID.rawValue)
                if let idx = sources.firstIndex(where: { $0.id == inboxSourceID }) {
                    sources[idx].catalog.removeAll { $0.id == item.id }
                    sources[idx].catalog.insert(item, at: 0)
                } else {
                    let manifest = SourceManifest(
                        id: inboxSourceID,
                        name: "Tệp đã mở",
                        version: "inbox-1",
                        design: SourceDesignTheme(
                            eyebrow: "TỆP TỪ FILES / CHIA SẺ",
                            tagline: "Phim, nhạc, truyện tranh, sách & tài liệu mở trực tiếp trên máy",
                            iconSymbol: "tray.and.arrow.down.fill",
                            accentHex: "#4F8EF7",
                            defaultLayout: "auto"
                        ),
                        upstreams: [],
                        mirrors: [],
                        home: nil,
                        catalog: [item]
                    )
                    sources.insert(manifest, at: 0)
                }
                activeHomeSourceID = inboxSourceID.rawValue
                isMergedHome = false
                persistSoon()
                showHUD("Đã mở: \(item.title)")
            case .unsupported(let message):
                showError(message)
            }
        }
    }

    func rescanLocalBookmarksAsync() {
        let bookmarks = localBookmarks
        guard !bookmarks.isEmpty else { return }
        Task {
            struct BookmarkScanOutcome: Sendable {
                let bookmark: LocalFolderBookmark
                let url: URL
                let accessed: Bool
                let report: LocalFolderScanner.FolderScanReport
                let freshBookmark: Data?
            }

            let outcomes: [BookmarkScanOutcome] = await Task.detached(priority: .utility) {
                await withTaskGroup(of: BookmarkScanOutcome?.self) { group in
                    var collected: [BookmarkScanOutcome] = []
                    var iterator = bookmarks.makeIterator()
                    let maxConcurrent = 4

                    func enqueueNext() {
                        guard let bookmark = iterator.next() else { return }
                        let targetSourceID = bookmark.sourceIDRaw.map(SourceID.init(rawValue:))
                        group.addTask {
                            if let rel = bookmark.relativeDocumentsSubpath,
                               let managed = LocalFolderManager.resolveManagedFolder(relativeSubpath: rel) {
                                let cleanedRel = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                                let scanRecursive = cleanedRel != "." && cleanedRel != "Thư viện Meine"
                                let report = LocalFolderScanner.scanFolderDetailed(managed, customSourceID: targetSourceID, recursive: scanRecursive)
                                return BookmarkScanOutcome(bookmark: bookmark, url: managed, accessed: false, report: report, freshBookmark: nil)
                            }
                            guard !bookmark.bookmarkData.isEmpty else { return nil }
                            var stale = false
                            guard let url = try? URL(resolvingBookmarkData: bookmark.bookmarkData, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                                return nil
                            }
                            let accessed = url.startAccessingSecurityScopedResource()
                            if accessed {
                                LocalFileAccessBroker.shared.registerRoot(url, forSourceID: targetSourceID?.rawValue ?? url.path)
                            }
                            let report = LocalFolderScanner.scanFolderDetailed(url, customSourceID: targetSourceID)
                            var fresh: Data? = nil
                            if stale {
                                // Never downgrade to `.minimalBookmark` (loses persistent security scope across launches!)
                                fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                            }
                            let activeBM = fresh ?? bookmark.bookmarkData
                            if !activeBM.isEmpty && url.pathExtension.lowercased() == "zip" {
                                LazyZIPArchiveEngine.registerExternalBookmark(activeBM, forArchivePath: url.path)
                            }
                            return BookmarkScanOutcome(bookmark: bookmark, url: url, accessed: accessed, report: report, freshBookmark: fresh)
                        }
                    }

                    for _ in 0..<maxConcurrent { enqueueNext() }
                    for await result in group {
                        if let result { collected.append(result) }
                        enqueueNext()
                    }
                    return collected
                }
            }.value

            var updatedSources = sources
            var refreshedAny = false
            var sourcesChanged = false
            var anyScopedActivated = false
            for resolved in outcomes {
                let bookmark = resolved.bookmark
                var manifest = resolved.report.manifest
                if let fresh = resolved.freshBookmark,
                   let bIdx = localBookmarks.firstIndex(where: { $0.id == bookmark.id }) {
                    localBookmarks[bIdx].bookmarkData = fresh
                    localBookmarks[bIdx].sourceIDRaw = manifest.id.rawValue
                    bookmarksDirty = true
                    refreshedAny = true
                }
                if let rawKind = bookmark.filterKindRaw, let kind = MediaKind(rawValue: rawKind) {
                    let filtered = manifest.catalog.filter { $0.kind == kind }
                    if !filtered.isEmpty { manifest.catalog = filtered }
                }
                if !bookmark.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    manifest.name = bookmark.name
                }
                if resolved.accessed {
                    if let prev = activeScopedURLs[bookmark.id], prev != resolved.url {
                        prev.stopAccessingSecurityScopedResource()
                    }
                    activeScopedURLs[bookmark.id] = resolved.url
                    let brokerKey = bookmark.upstreamID.map { "\(bookmark.sourceIDRaw ?? manifest.id.rawValue)::\($0)" } ?? manifest.id.rawValue
                    LocalFileAccessBroker.shared.registerRoot(resolved.url, forSourceID: brokerKey)
                    LocalFileAccessBroker.shared.registerRoot(resolved.url, forSourceID: bookmark.sourceIDRaw ?? manifest.id.rawValue)
                    anyScopedActivated = true
                }
                if let upID = bookmark.upstreamID,
                   let parentRaw = bookmark.sourceIDRaw,
                   let pIdx = updatedSources.firstIndex(where: { $0.id.rawValue == parentRaw }) {
                    let upTag = "up:\(upID)"
                    let taggedIncoming = manifest.catalog.map { item -> CatalogItem in
                        var copy = item
                        if !copy.tags.contains(upTag) { copy.tags.append(upTag) }
                        return copy
                    }
                    let others = updatedSources[pIdx].catalog.filter { !$0.tags.contains(upTag) }
                    let mergedCat = others + preserveHarvestedMetadata(incoming: taggedIncoming, existing: updatedSources[pIdx].catalog)
                    if mergedCat != updatedSources[pIdx].catalog {
                        invalidateSourceCaches(for: updatedSources[pIdx].id)
                        updatedSources[pIdx].catalog = mergedCat
                        refreshedAny = true
                        sourcesChanged = true
                    }
                    continue
                }
                pendingSplitCatalogIDs.remove(manifest.id.rawValue)
                if let idx = updatedSources.firstIndex(where: { $0.id == manifest.id }) {
                    if resolved.report.permissionDenied || (manifest.catalog.isEmpty && !updatedSources[idx].catalog.isEmpty) {
                        continue
                    }
                    let existingSource = updatedSources[idx]
                    var merged = Self.mergePreservingNonLocalUpstreams(incomingLocal: manifest, existing: existingSource)
                    merged.name = existingSource.name
                    merged.passwordProtected = existingSource.passwordProtected
                    if merged.design == nil { merged.design = existingSource.design }
                    merged.catalog = preserveHarvestedMetadata(incoming: merged.catalog, existing: existingSource.catalog)
                    if merged.catalog != existingSource.catalog || merged.upstreams != existingSource.upstreams {
                        invalidateSourceCaches(for: manifest.id)
                        updatedSources[idx] = merged
                        refreshedAny = true
                        sourcesChanged = true
                    }
                } else if !manifest.catalog.isEmpty {
                    invalidateSourceCaches(for: manifest.id)
                    updatedSources.append(manifest)
                    refreshedAny = true
                    sourcesChanged = true
                }
            }
            if sourcesChanged {
                sources = updatedSources
                rebuildSourceIndex()
            }
            if anyScopedActivated || sourcesChanged {
                LocalFileAccessBroker.shared.notifyBookmarksReady()
            }
            if refreshedAny { persistSoon() }
        }
    }

    private static let v550TemporarilyDisabledUpstreamIDs: Set<String> = [
        "meine.music.mf_cctv", "meine.music.mf_spacedj",
        "vbook-5569c41f64", "vbook-3b874d971f",
        "hp.x", "hp.telegram",
        "vbook-29ff9d1364", "vbook-a7e4f5b936", "vbook-cbdaa400ae", "vbook-d54889baae",
        "vbook-a4ba559219", "vbook-79de9e7560", "vbook-23b9519c7d", "vbook-9ab7a826c5",
        "vbook-f9d54e6eca", "vbook-6a75009c72", "vbook-7869535e0e", "vbook-a6e6e10d12",
        "vbook-1f0ea03b49", "vbook-272c809d00", "vbook-f3ebcfe7bd", "vbook-83cfd820f2",
        "hp.pica", "hp.reddit", "hp.myfans", "hp.fanbox"
    ]

    func applyV552ReenableAndHealthSelfHeal(flagKey: String = "meine.migrated.v552.restore26Enabled") {
        var didMutate = false
        if !UserDefaults.standard.bool(forKey: flagKey) {
            for sIdx in sources.indices {
                var changedSource = false
                for uIdx in sources[sIdx].upstreams.indices {
                    let uid = sources[sIdx].upstreams[uIdx].id
                    if Self.v550TemporarilyDisabledUpstreamIDs.contains(uid),
                       !sources[sIdx].upstreams[uIdx].enabled {
                        sources[sIdx].upstreams[uIdx].enabled = true
                        changedSource = true
                    }
                }
                if changedSource {
                    let sidRaw = sources[sIdx].id.rawValue
                    invalidateSourceCaches(for: sources[sIdx].id, markDirty: !pendingSplitCatalogIDs.contains(sidRaw))
                    didMutate = true
                }
            }
            UserDefaults.standard.set(true, forKey: flagKey)
        }

        // v5.54 additive sync: immediately upgrade saved `vbook-297f168939` (HHPanda 2) to `hhpanda_v2.zip`
        // and inject the 7 new live-verified Kho Lyrics plugins into `meine.catalog.music` for upgrading users!
        let newHHPanda2Zip = "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook/hhpanda_v2.zip"
        let lyricsBase = "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music"
        let v554NewLyricsPlugins: [(id: String, key: String, name: String, file: String, desc: String)] = [
            ("meine.lyrics.mf_lrc_apple_ttml", "mf_lrc_apple_ttml", "LrcApi · Apple Syllable TTML (Từng chữ)", "mf_lrc_apple_ttml.js", "Lời bài hát Karaoke đồng bộ từng âm tiết chuẩn Apple Music TTML & LRC cho nhạc Việt, US-UK, K-Pop, J-Pop, C-Pop."),
            ("meine.lyrics.mf_lrc_vpop", "mf_lrc_vpop", "V-Pop Lyrics · Nhạc Việt (Zing & TTML)", "mf_lrc_vpop.js", "Kho lời bài hát chuyên biệt cho Nhạc Việt (#zingchart LRC chính chủ + Apple Syllable TTML tiếng Việt + LRCLIB)."),
            ("meine.lyrics.mf_lrc_lrclib", "mf_lrc_lrclib", "LRCLIB · Synced LRC (V-Pop & Quốc tế)", "mf_lrc_lrclib.js", "Kho lời mở LRCLIB.net."),
            ("meine.lyrics.mf_lrc_qqmusic", "mf_lrc_qqmusic", "QQ Music · Song Ngữ & LRC", "mf_lrc_qqmusic.js", "Lời bài hát đồng bộ kèm bản dịch song ngữ trực tiếp từ QQ Music MusicU."),
            ("meine.lyrics.mf_lrc_kugou_pro", "mf_lrc_kugou_pro", "KuGou Pro · Synced LRC", "mf_lrc_kugou_pro.js", "Giải mã lời bài hát đồng bộ chính xác theo mã Hash & thời lượng từ máy chủ KuGou KRCS."),
            ("meine.lyrics.mf_lrc_lyricsovh", "mf_lrc_lyricsovh", "Lyrics.ovh · US-UK & Global", "mf_lrc_lyricsovh.js", "Kho lời bài hát quốc tế US-UK, Pop & Indie từ Lyrics.ovh (tự động nâng cấp lên bản đồng bộ LRCLIB nếu có)."),
            ("meine.lyrics.mf_lrc_wangyi", "mf_lrc_wangyi", "WangYi Cloud Lyrics", "mf_lrc_wangyi.js", "Lời bài hát đồng bộ LRC & bản dịch từ WangYi Cloud.")
        ]

        for sIdx in sources.indices {
            var changedSource = false
            for uIdx in sources[sIdx].upstreams.indices where sources[sIdx].upstreams[uIdx].id == "vbook-297f168939" {
                if var cfgObj = sources[sIdx].upstreams[uIdx].config.object,
                   let oldZip = cfgObj["pluginZipURL"]?.string,
                   oldZip != newHHPanda2Zip {
                    cfgObj["pluginZipURL"] = .string(newHHPanda2Zip)
                    sources[sIdx].upstreams[uIdx].config = .object(cfgObj)
                    changedSource = true
                }
            }
            if sources[sIdx].id.rawValue == "meine.catalog.music" {
                let existingIDs = Set(sources[sIdx].upstreams.map(\.id))
                for lp in v554NewLyricsPlugins where !existingIDs.contains(lp.id) {
                    let cfg: JSONValue = .object([
                        "key": .string(lp.key),
                        "name": .string(lp.name),
                        "engine": .string("musicfree"),
                        "role": .string("lyrics"),
                        "tab": .string("lyrics"),
                        "file": .string(lp.file),
                        "scriptURL": .string("\(lyricsBase)/\(lp.file)"),
                        "repoRawBase": .string(lyricsBase),
                        "version": .string("1.0.0"),
                        "description": .string(lp.desc),
                        "defaultKind": .string("music")
                    ])
                    sources[sIdx].upstreams.append(UpstreamDescriptor(
                        id: lp.id,
                        kind: .meineMusic,
                        config: cfg,
                        name: lp.name,
                        category: "Lyrics",
                        isNSFW: false,
                        enabled: true
                    ))
                    changedSource = true
                }
            }
            if changedSource {
                didMutate = true
            }
        }

        for src in sources {
            var rec = runtimeRecord(for: src.id)
            guard !rec.isPaused else { continue }
            if src.upstreams.count > 1 && !src.catalog.isEmpty && (!rec.health.isHealthy || rec.lastError != nil) {
                rec.health = .healthy(latencyMs: 1, itemCount: src.catalog.count)
                rec.lastError = nil
                rec.consecutiveFailures = 0
                sourceRuntimeByID[src.id.rawValue] = rec
                didMutate = true
            }
        }

        if didMutate {
            rebuildSourceIndex()
            persistSoon()
        }
    }

    func refreshSourceETags(force: Bool = false) async {
        let currentBuild = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
        let buildSyncKey = "meine.lastSyncedCatalogBuildVersion"
        let buildChanged = UserDefaults.standard.string(forKey: buildSyncKey) != currentBuild
        if didCheckETags && !force && !buildChanged { return }
        didCheckETags = true
        if !force && !buildChanged {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if Task.isCancelled { return }
        }
        let bypassCache = force || buildChanged
        if bypassCache {
            VaxJSRuntime.shared.clearScriptCache()
            VaxUpstreamEngine.clearDeadHosts()
            MusicFreeJSRuntime.shared.clearScriptCache()
            VBookJSRuntime.clearFastFetchCache()
            if buildChanged {
                await VBookPackageStore.shared.clearAll()
            } else {
                let allVBookZipURLs: [String] = sources.flatMap { src in
                    src.upstreams.compactMap { up -> String? in
                        guard up.kind == .vbookJS else { return nil }
                        return VBookPackageStore.extractZipURL(from: up.config)
                    }
                }
                for z in Set(allVBookZipURLs) {
                    await VBookPackageStore.shared.invalidate(zipURL: z)
                }
            }
        }
        let candidates = sources.filter { $0.updateURL != nil }
        guard !candidates.isEmpty else {
            if buildChanged {
                UserDefaults.standard.set(currentBuild, forKey: buildSyncKey)
            }
            return
        }
        if force {
            activeBackgroundStatus = "Kiểm tra cập nhật nguồn (ETag)…"
        }
        defer {
            if force { activeBackgroundStatus = nil }
        }

        let updates: [(SourceID, SourceManifest)] = await withTaskGroup(of: (SourceID, SourceManifest)?.self) { group in
            var collected: [(SourceID, SourceManifest)] = []
            let maxConcurrent = 3
            var inFlight = 0
            for source in candidates {
                if inFlight >= maxConcurrent {
                    if let done = await group.next() {
                        inFlight -= 1
                        if let item = done { collected.append(item) }
                    }
                }
                inFlight += 1
                group.addTask {
                    guard let fresh = await SourceAutoUpdater.checkForUpdate(source: source, ignoreETag: bypassCache) else { return nil }
                    return (source.id, fresh)
                }
            }
            for await item in group {
                if let item { collected.append(item) }
            }
            return collected
        }

        var updatedCount = 0
        var updatedIDs: [SourceID] = []
        for (sid, rawFresh) in updates {
            if let idx = sources.firstIndex(where: { $0.id == sid }) {
                let merged = mergeRemoteManifestUpdate(fresh: rawFresh, existing: sources[idx])
                CloudHTTPAuthRegistry.shared.registerFromManifest(merged)
                invalidateSourceCaches(for: merged.id)
                let changedZipURLs = (sources[idx].upstreams + merged.upstreams).compactMap { up -> String? in
                    guard up.kind == .vbookJS else { return nil }
                    return VBookPackageStore.extractZipURL(from: up.config)
                }
                for z in Set(changedZipURLs) {
                    await VBookPackageStore.shared.invalidate(zipURL: z)
                }
                sources[idx] = merged
                updatedIDs.append(merged.id)
                updatedCount += 1
            }
        }
        if !updates.isEmpty && buildChanged {
            UserDefaults.standard.set(currentBuild, forKey: buildSyncKey)
        }
        applyV552ReenableAndHealthSelfHeal(flagKey: "meine.migrated.v552.restore26Enabled.postSync")
        if updatedCount > 0 {
            for sid in updatedIDs {
                reloadActiveBrowseStatesInPlace(for: sid)
            }
            persistSoon()
            if force {
                showHUD("Đã cập nhật \(updatedCount) nguồn mới")
            }
        }
    }

    /// Merges a freshly fetched remote manifest (whose JSON often carries `"catalog": []` for dynamic upstream bundles)
    /// without wiping the user's live hydrated catalog, per-upstream `enabled` toggles, or custom design/overrides.
    private func mergeRemoteManifestUpdate(fresh rawFresh: SourceManifest, existing: SourceManifest) -> SourceManifest {
        var fresh = Self.scrubInlineCredentials(from: rawFresh)
        if fresh.design == nil { fresh.design = existing.design }
        fresh.passwordProtected = existing.passwordProtected

        // Preserve user per-upstream enabled toggles by upstream ID
        if !existing.upstreams.isEmpty && !fresh.upstreams.isEmpty {
            var enabledByID: [String: Bool] = [:]
            for up in existing.upstreams {
                enabledByID[up.id] = up.enabled
            }
            for i in fresh.upstreams.indices {
                if let savedEnabled = enabledByID[fresh.upstreams[i].id] {
                    fresh.upstreams[i].enabled = savedEnabled
                }
            }
        }
        _ = Self.reapplyPersistedDomainOverrides(to: &fresh)

        let repairedIncoming = MediaFolderGrouper.repairLegacyCatalog(fresh.catalog, sourceID: fresh.id.rawValue)
        if repairedIncoming.isEmpty && fresh.hasDynamicUpstream && !existing.catalog.isEmpty {
            let activeUpstreamIDs = Set(fresh.upstreams.filter(\.enabled).map(\.id))
            let allFreshUpstreamIDs = Set(fresh.upstreams.map(\.id))
            let retained = existing.catalog.filter { item in
                // Drop items tagged exclusively to an upstream removed or disabled in the updated manifest
                let upTags = item.tags.filter { $0.hasPrefix("up:") }.map { String($0.dropFirst(3)) }
                guard !upTags.isEmpty else { return true }
                return upTags.contains { uid in
                    activeUpstreamIDs.contains(uid) || !allFreshUpstreamIDs.contains(uid) == false && activeUpstreamIDs.contains(uid)
                }
            }
            fresh.catalog = retained
        } else {
            fresh.catalog = preserveHarvestedMetadata(incoming: repairedIncoming, existing: existing.catalog)
        }
        return fresh
    }

    // MARK: - User Domain Override Persistence & Engine Sync

    nonisolated static let upstreamDomainOverridesDefaultsKey = "meine.upstreamDomainOverrides.v1"

    nonisolated static func loadPersistedDomainOverrides() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: upstreamDomainOverridesDefaultsKey) as? [String: String] ?? [:]
    }

    nonisolated static func savePersistedDomainOverrides(_ map: [String: String]) {
        UserDefaults.standard.set(map, forKey: upstreamDomainOverridesDefaultsKey)
    }

    nonisolated static func savePersistedDomainOverride(sourceID: SourceID, upstreamID: String, url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var map = loadPersistedDomainOverrides()
        map["\(sourceID.rawValue)::\(upstreamID)"] = trimmed
        savePersistedDomainOverrides(map)
    }

    nonisolated static func removePersistedDomainOverrides(forSourceID sourceID: SourceID, upstreamID: String? = nil) {
        var map = loadPersistedDomainOverrides()
        let before = map.count
        if let upstreamID {
            map.removeValue(forKey: "\(sourceID.rawValue)::\(upstreamID)")
        } else {
            let prefix = "\(sourceID.rawValue)::"
            map = map.filter { !$0.key.hasPrefix(prefix) }
        }
        if map.count != before {
            UserDefaults.standard.set(map, forKey: upstreamDomainOverridesDefaultsKey)
        }
    }

    nonisolated static func registerUpstreamDomainOverrideInEngines(_ up: UpstreamDescriptor) {
        let cfg = up.config
        let userOv = cfg["userOverrideURL"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch up.kind {
        case .vbookJS:
            let zipURL = cfg["pluginZipURL"]?.string ?? cfg["zipURL"]?.string ?? cfg["path"]?.string
            let effective = !userOv.isEmpty
                ? userOv
                : (cfg["sourceURL"]?.string ?? cfg["baseURL"]?.string ?? "")
            let orig = cfg["originalBaseURL"]?.string ?? ""
            if !userOv.isEmpty || (!orig.isEmpty && !effective.isEmpty && effective.caseInsensitiveCompare(orig) != .orderedSame) {
                VBookDomainOverrideRegistry.shared.setOverride(effective, zipURL: zipURL, upstreamID: up.id)
            }
        case .vaxJS:
            let key = cfg["key"]?.string ?? cfg["pluginID"]?.string ?? up.id
            let scriptURL = cfg["scriptURL"]?.string ?? cfg["file"]?.string
            let orig = cfg["originalBaseURL"]?.string ?? cfg["baseURL"]?.string
            if !userOv.isEmpty {
                VaxDomainOverrideRegistry.shared.setOverride(userOv, key: key, scriptURL: scriptURL, originalURL: orig)
            }
        case .hentaiPark:
            let key = cfg["key"]?.string ?? ""
            let orig = cfg["originalBaseURL"]?.string ?? cfg["homepage"]?.string ?? HentaiParkUpstreamEngine.knownHomepage(for: key)
            if !key.isEmpty && !userOv.isEmpty {
                HentaiParkDomainOverrideRegistry.shared.setOverride(userOv, forKey: key, originalURL: orig)
            }
        default:
            break
        }
    }

    @discardableResult
    nonisolated static func reapplyPersistedDomainOverrides(to manifest: inout SourceManifest) -> Bool {
        let overrides = loadPersistedDomainOverrides()
        var changed = false
        let sidRaw = manifest.id.rawValue
        for i in manifest.upstreams.indices {
            let upID = manifest.upstreams[i].id
            if let savedURL = overrides["\(sidRaw)::\(upID)"], !savedURL.isEmpty {
                let currentOverride = manifest.upstreams[i].config["userOverrideURL"]?.string ?? ""
                if currentOverride != savedURL || manifest.upstreams[i].primaryEndpointURL != savedURL {
                    manifest.upstreams[i] = manifest.upstreams[i].replacingPrimaryURL(savedURL)
                    changed = true
                }
            }
            registerUpstreamDomainOverrideInEngines(manifest.upstreams[i])
        }
        return changed
    }

    func syncDomainOverrideRegistries() {
        for sIdx in sources.indices {
            if Self.reapplyPersistedDomainOverrides(to: &sources[sIdx]) {
                dirtySourceIDs.insert(sources[sIdx].id.rawValue)
            }
        }
    }

    // MARK: - Per-Source Individual Updater, Health Telemetry & Custom Font Vault

    struct SourceUpdateOutcome: Sendable {
        var sourceID: SourceID
        var succeeded: Bool
        var itemCount: Int
        var delta: Int
        var latencyMs: Int
        var message: String
    }

    func runtimeRecord(for sourceID: SourceID) -> SourceRuntimeRecord {
        sourceRuntimeByID[sourceID.rawValue] ?? SourceRuntimeRecord(sourceID: sourceID.rawValue)
    }

    func setSourceRuntime(_ record: SourceRuntimeRecord) {
        sourceRuntimeByID[record.sourceID] = record
        persistSoon()
    }

    func sourceLanguage(for source: SourceManifest, activeUpstreamIDs: Set<String> = []) -> SourceLanguage {
        let override = sourceRuntimeByID[source.id.rawValue]?.preferredLanguage
        let scopedIDs: Set<String> = {
            if !activeUpstreamIDs.isEmpty { return activeUpstreamIDs }
            let visibleUps = source.browsableUpstreams(includeNSFW: effectiveShowNSFW(for: source.id))
            return Set(visibleUps.map(\.id))
        }()
        return SourceLanguage.infer(for: source, runtimeOverride: override, activeUpstreamIDs: scopedIDs)
    }

    func setSourceLanguage(_ language: SourceLanguage?, for sourceID: SourceID) {
        var rec = runtimeRecord(for: sourceID)
        rec.preferredLanguage = language?.rawValue
        setSourceRuntime(rec)
    }

    func setSourcePaused(_ sourceID: SourceID, paused: Bool) {
        var rec = runtimeRecord(for: sourceID)
        rec.isPaused = paused
        sourceRuntimeByID[sourceID.rawValue] = rec
        genresCache.removeAll(keepingCapacity: true)
        persistSoon()
    }

    func setSourceAutoUpdateInterval(_ sourceID: SourceID, interval: SourceAutoUpdateInterval) {
        var rec = runtimeRecord(for: sourceID)
        rec.updatePolicy = interval
        sourceRuntimeByID[sourceID.rawValue] = rec
        persistSoon()
    }

    nonisolated static func mergePreservingNonLocalUpstreams(incomingLocal: SourceManifest, existing: SourceManifest) -> SourceManifest {
        var merged = incomingLocal
        let existingNonLocal = existing.upstreams.filter { $0.kind != .local }
        if !existingNonLocal.isEmpty {
            if let localID = merged.upstreams.first?.id {
                let localTag = "up:\(localID)"
                for i in merged.catalog.indices where !merged.catalog[i].tags.contains(where: { $0.hasPrefix("up:") }) {
                    merged.catalog[i].tags.append(localTag)
                }
            }
            let currentIDs = Set(merged.upstreams.map(\.id))
            let added = existingNonLocal.filter { !currentIDs.contains($0.id) }
            if !added.isEmpty {
                merged.upstreams.append(contentsOf: added)
                let addedIDs = Set(added.map(\.id))
                var seenItemIDs = Set(merged.catalog.map(\.id))
                for item in existing.catalog {
                    if addedIDs.contains(where: { itemMatchesUpstream(item, upstreamID: $0) }),
                       seenItemIDs.insert(item.id).inserted {
                        merged.catalog.append(item)
                    }
                }
            }
        }
        return merged
    }

    func updateSourceManifest(_ updated: SourceManifest) {
        guard let idx = sources.firstIndex(where: { $0.id == updated.id }) else { return }
        var scrubbed = Self.scrubInlineCredentials(from: updated)
        _ = Self.reapplyPersistedDomainOverrides(to: &scrubbed)
        let prev = sources[idx]
        if prev.upstreams.count == 1, scrubbed.upstreams.count > 1, let origID = prev.upstreams.first?.id,
           scrubbed.upstreams.contains(where: { $0.id == origID }) {
            let origTag = "up:\(origID)"
            for i in scrubbed.catalog.indices {
                if !scrubbed.catalog[i].tags.contains(where: { $0.hasPrefix("up:") }) {
                    scrubbed.catalog[i].tags.append(origTag)
                }
            }
        }
        invalidateSourceCaches(for: scrubbed.id)
        sources[idx] = scrubbed
        rebuildSourceIndex()
        Task.detached(priority: .utility) {
            CloudHTTPAuthRegistry.shared.registerFromManifest(scrubbed)
        }
        persistSoon()
    }

    func clearCacheForSource(_ sourceID: SourceID) {
        let key = sourceID.rawValue
        clearBrowseStates(for: sourceID)
        invalidateSourceCaches(for: sourceID, markDirty: false)
        genresCache.removeAll(keepingCapacity: true)
        VaxJSRuntime.shared.clearScriptCache()
        VaxJSRuntime.shared.evictAllPooledContexts()
        VaxUpstreamEngine.clearDeadHosts()
        VBookJSRuntime.clearFastFetchCache()
        SharedDeadHostCache.shared.clearAll()
        MusicFreeJSRuntime.shared.clearScriptCache()
        let prefix = "\(key)::"
        hydratedWorkOrder.removeAll { $0.hasPrefix(prefix) }
        hydratedWorkEpisodes = hydratedWorkEpisodes.filter { !$0.key.hasPrefix(prefix) }
        hydratedWorkEpisodeLookup = hydratedWorkEpisodeLookup.filter { !$0.key.hasPrefix(prefix) }
        hydratedWorkDetailURLs = hydratedWorkDetailURLs.filter { !$0.key.hasPrefix(prefix) }
        hydratedAliasToWorkKey = hydratedAliasToWorkKey.filter { !$0.key.hasPrefix(prefix) && !$0.value.hasPrefix(prefix) }
        transientSearchOrder.removeAll { $0.hasPrefix(prefix) }
        transientSearchItems = transientSearchItems.filter { !$0.key.hasPrefix(prefix) }
        transientWorksByKey = transientWorksByKey.filter { !$0.key.hasPrefix(prefix) }
        Task {
            await BrowsePageCache.shared.clear(sourceID: key)
            await SourceGenreCache.shared.clear(sourceID: key)
            await WPMangaPatternCache.shared.clearAll()
            await WPMangaGenreCache.shared.clearAll()
            await MirrorFailoverCache.shared.clearAll()
            await WorkDetailCache.shared.clearAll()
            await MangaChapterPageCache.shared.clearAll()
            await VBookHomeTabCache.shared.clearAll()
        }
        showHUD("Đã xoá bộ nhớ đệm của nguồn")
    }

    // MARK: - v5.7 Multi-Upstream Controls, NSFW Toggle & Custom Selective Merging

    func effectiveShowNSFW(for sourceID: SourceID) -> Bool {
        if let explicit = sourceRuntimeByID[sourceID.rawValue]?.showNSFWOverride {
            return explicit
        }
        return showNSFWContent
    }

    func setSourceShowNSFW(_ sourceID: SourceID, show: Bool) {
        let key = sourceID.rawValue
        var rec = runtimeRecord(for: sourceID)
        rec.showNSFWOverride = show
        sourceRuntimeByID[key] = rec
        if let src = source(byID: sourceID), var sel = activeUpstreamIDsBySource[key] {
            let validIDs = Set(src.browsableUpstreams(includeNSFW: show).map(\.id))
            sel.removeAll { !validIDs.contains($0) }
            if sel.isEmpty {
                activeUpstreamIDsBySource.removeValue(forKey: key)
            } else {
                activeUpstreamIDsBySource[key] = sel
            }
        }
        clearBrowseStates(for: sourceID)
        invalidateSourceCaches(for: sourceID)
        persistSoon()
        Task { [weak self] in
            await BrowsePageCache.shared.clear(sourceID: key)
            await SourceGenreCache.shared.clear(sourceID: key)
            guard let self, let src = self.source(byID: sourceID) else { return }
            let nextUps = self.effectiveUpstreamIDs(for: src)
            if UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: show, upstreamIDs: nextUps) {
                self.loadBrowseTab(sourceID: sourceID, upstreamIDs: nextUps, reset: true)
            } else {
                _ = await self.updateSource(sourceID, showFeedback: false)
            }
        }
    }

    func toggleUpstreamEnabled(sourceID: SourceID, upstreamID: String, enabled: Bool) {
        guard let sIdx = sources.firstIndex(where: { $0.id == sourceID }),
              let uIdx = sources[sIdx].upstreams.firstIndex(where: { $0.id == upstreamID }) else { return }
        sources[sIdx].upstreams[uIdx].enabled = enabled
        let key = sourceID.rawValue
        if !enabled {
            sources[sIdx].catalog.removeAll { Self.itemMatchesUpstream($0, upstreamID: upstreamID) }
            activeUpstreamIDsBySource[key]?.removeAll { $0 == upstreamID }
            if activeUpstreamIDsBySource[key]?.isEmpty == true {
                activeUpstreamIDsBySource.removeValue(forKey: key)
            }
            hydratedUpstreamKeys.remove("\(key)::\(upstreamID)")
        }
        clearBrowseStates(for: sourceID)
        invalidateSourceCaches(for: sourceID)
        persistSoon()
        Task { [weak self] in
            await BrowsePageCache.shared.clear(sourceID: sourceID.rawValue)
            guard let self, let src = self.source(byID: sourceID) else { return }
            let nextUps = self.effectiveUpstreamIDs(for: src)
            if UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: self.effectiveShowNSFW(for: sourceID), upstreamIDs: nextUps) {
                self.loadBrowseTab(sourceID: sourceID, upstreamIDs: nextUps, reset: true)
            } else {
                _ = await self.updateSource(sourceID, showFeedback: false)
            }
        }
    }

    func updateUpstreamURL(sourceID: SourceID, upstreamID: String, newURL: String) {
        guard let sIdx = sources.firstIndex(where: { $0.id == sourceID }),
              let uIdx = sources[sIdx].upstreams.firstIndex(where: { $0.id == upstreamID }) else { return }
        let updatedUp = sources[sIdx].upstreams[uIdx].replacingPrimaryURL(newURL)
        sources[sIdx].upstreams[uIdx] = updatedUp
        sources[sIdx].catalog.removeAll { Self.itemMatchesUpstream($0, upstreamID: upstreamID) }
        let resolvedPrimary = updatedUp.config["userOverrideURL"]?.string ?? updatedUp.primaryEndpointURL ?? newURL
        Self.savePersistedDomainOverride(sourceID: sourceID, upstreamID: upstreamID, url: resolvedPrimary)
        Self.registerUpstreamDomainOverrideInEngines(updatedUp)
        CloudHTTPAuthRegistry.shared.registerFromManifest(sources[sIdx])

        let key = sourceID.rawValue
        let prefix = "\(key)::"
        hydratedUpstreamKeys.remove("\(key)::\(upstreamID)")
        failedBrowseUpstreamsBySource[key]?.remove(upstreamID)
        genresCache.removeAll(keepingCapacity: true)
        clearBrowseStates(for: sourceID)
        invalidateSourceCaches(for: sourceID)
        VBookJSRuntime.clearFastFetchCache()
        VaxJSRuntime.shared.evictAllPooledContexts()
        VaxUpstreamEngine.clearDeadHosts()
        ParkJSRuntimeHost.shared.clearTransientResponseCache()
        if updatedUp.kind == .hentaiPark, let hpKey = updatedUp.config["key"]?.string, !hpKey.isEmpty {
            ParkJSRuntimeHost.shared.evictPlugin(key: hpKey)
        }
        SharedDeadHostCache.shared.clearAll()
        hydratedWorkOrder.removeAll { $0.hasPrefix(prefix) }
        hydratedWorkEpisodes = hydratedWorkEpisodes.filter { !$0.key.hasPrefix(prefix) }
        hydratedWorkEpisodeLookup = hydratedWorkEpisodeLookup.filter { !$0.key.hasPrefix(prefix) }
        hydratedWorkDetailURLs = hydratedWorkDetailURLs.filter { !$0.key.hasPrefix(prefix) }
        hydratedAliasToWorkKey = hydratedAliasToWorkKey.filter { !$0.key.hasPrefix(prefix) && !$0.value.hasPrefix(prefix) }
        transientSearchOrder.removeAll { $0.hasPrefix(prefix) }
        transientSearchItems = transientSearchItems.filter { !$0.key.hasPrefix(prefix) }
        transientWorksByKey = transientWorksByKey.filter { !$0.key.hasPrefix(prefix) }

        persistSoon()
        showHUD("Đã đổi link cho \(updatedUp.displayTitle)")
        Task { [weak self] in
            await BrowsePageCache.shared.clear(sourceID: key)
            await SourceGenreCache.shared.clear(sourceID: key)
            await WPMangaPatternCache.shared.clearAll()
            await WPMangaGenreCache.shared.clearAll()
            await MirrorFailoverCache.shared.clearAll()
            await WorkDetailCache.shared.clearAll()
            await MangaChapterPageCache.shared.clearAll()
            await VBookHomeTabCache.shared.clearAll()
            guard let self, let liveSrc = self.source(byID: sourceID) else { return }
            let activeUps = self.effectiveUpstreamIDs(for: liveSrc)
            let incNSFW = self.effectiveShowNSFW(for: sourceID)
            if UpstreamRunner.supportsBrowseTabs(for: liveSrc, includeNSFW: incNSFW, upstreamIDs: activeUps) {
                self.loadBrowseTab(sourceID: sourceID, upstreamIDs: activeUps, reset: true)
            } else {
                _ = await self.updateSource(sourceID, showFeedback: true)
            }
        }
    }

    func resetUpstreamURL(sourceID: SourceID, upstreamID: String) {
        guard let sIdx = sources.firstIndex(where: { $0.id == sourceID }),
              let uIdx = sources[sIdx].upstreams.firstIndex(where: { $0.id == upstreamID }) else { return }
        let prevUp = sources[sIdx].upstreams[uIdx]
        let restoredUp = prevUp.restoringOriginalPrimaryURL()
        sources[sIdx].upstreams[uIdx] = restoredUp
        sources[sIdx].catalog.removeAll { Self.itemMatchesUpstream($0, upstreamID: upstreamID) }
        Self.removePersistedDomainOverrides(forSourceID: sourceID, upstreamID: upstreamID)

        let cfg = prevUp.config
        switch prevUp.kind {
        case .vbookJS:
            let zipURL = cfg["pluginZipURL"]?.string ?? cfg["zipURL"]?.string ?? cfg["path"]?.string
            VBookDomainOverrideRegistry.shared.setOverride(nil, zipURL: zipURL, upstreamID: prevUp.id)
        case .vaxJS:
            let vKey = cfg["key"]?.string ?? cfg["pluginID"]?.string ?? prevUp.id
            let scriptURL = cfg["scriptURL"]?.string ?? cfg["file"]?.string
            VaxDomainOverrideRegistry.shared.setOverride(nil, key: vKey, scriptURL: scriptURL)
        case .hentaiPark:
            if let hpKey = cfg["key"]?.string, !hpKey.isEmpty {
                HentaiParkDomainOverrideRegistry.shared.clearOverride(forKey: hpKey)
                ParkJSRuntimeHost.shared.evictPlugin(key: hpKey)
            }
        default:
            break
        }
        CloudHTTPAuthRegistry.shared.registerFromManifest(sources[sIdx])

        let key = sourceID.rawValue
        let prefix = "\(key)::"
        hydratedUpstreamKeys.remove("\(key)::\(upstreamID)")
        failedBrowseUpstreamsBySource[key]?.remove(upstreamID)
        genresCache.removeAll(keepingCapacity: true)
        clearBrowseStates(for: sourceID)
        invalidateSourceCaches(for: sourceID)
        VBookJSRuntime.clearFastFetchCache()
        VaxJSRuntime.shared.evictAllPooledContexts()
        VaxUpstreamEngine.clearDeadHosts()
        ParkJSRuntimeHost.shared.clearTransientResponseCache()
        SharedDeadHostCache.shared.clearAll()
        hydratedWorkOrder.removeAll { $0.hasPrefix(prefix) }
        hydratedWorkEpisodes = hydratedWorkEpisodes.filter { !$0.key.hasPrefix(prefix) }
        hydratedWorkEpisodeLookup = hydratedWorkEpisodeLookup.filter { !$0.key.hasPrefix(prefix) }
        hydratedWorkDetailURLs = hydratedWorkDetailURLs.filter { !$0.key.hasPrefix(prefix) }
        hydratedAliasToWorkKey = hydratedAliasToWorkKey.filter { !$0.key.hasPrefix(prefix) && !$0.value.hasPrefix(prefix) }
        transientSearchOrder.removeAll { $0.hasPrefix(prefix) }
        transientSearchItems = transientSearchItems.filter { !$0.key.hasPrefix(prefix) }
        transientWorksByKey = transientWorksByKey.filter { !$0.key.hasPrefix(prefix) }

        persistSoon()
        showHUD("Đã khôi phục link gốc cho \(restoredUp.displayTitle)")
        Task { [weak self] in
            await BrowsePageCache.shared.clear(sourceID: key)
            await SourceGenreCache.shared.clear(sourceID: key)
            await WPMangaPatternCache.shared.clearAll()
            await WPMangaGenreCache.shared.clearAll()
            await MirrorFailoverCache.shared.clearAll()
            await WorkDetailCache.shared.clearAll()
            await MangaChapterPageCache.shared.clearAll()
            await VBookHomeTabCache.shared.clearAll()
            guard let self, let liveSrc = self.source(byID: sourceID) else { return }
            let activeUps = self.effectiveUpstreamIDs(for: liveSrc)
            let incNSFW = self.effectiveShowNSFW(for: sourceID)
            if UpstreamRunner.supportsBrowseTabs(for: liveSrc, includeNSFW: incNSFW, upstreamIDs: activeUps) {
                self.loadBrowseTab(sourceID: sourceID, upstreamIDs: activeUps, reset: true)
            } else {
                _ = await self.updateSource(sourceID, showFeedback: true)
            }
        }
    }

    func removeUpstream(sourceID: SourceID, upstreamID: String) {
        guard let sIdx = sources.firstIndex(where: { $0.id == sourceID }),
              let uIdx = sources[sIdx].upstreams.firstIndex(where: { $0.id == upstreamID }) else { return }
        let removedTitle = sources[sIdx].upstreams[uIdx].displayTitle
        clearProgressCompletely(forSource: sourceID, upstreamID: upstreamID)
        sourceRuntimeByID[sourceID.rawValue]?.historyExcludedUpstreamIDs.remove(upstreamID)
        sources[sIdx].upstreams.remove(at: uIdx)
        sources[sIdx].catalog.removeAll { Self.itemMatchesUpstream($0, upstreamID: upstreamID) }
        Self.removePersistedDomainOverrides(forSourceID: sourceID, upstreamID: upstreamID)
        let key = sourceID.rawValue
        activeUpstreamIDsBySource[key]?.removeAll { $0 == upstreamID }
        if activeUpstreamIDsBySource[key]?.isEmpty == true {
            activeUpstreamIDsBySource.removeValue(forKey: key)
        }
        hydratedUpstreamKeys.remove("\(key)::\(upstreamID)")
        CloudHTTPAuthRegistry.removeCredentials(forKey: "\(key)::\(upstreamID)")
        clearBrowseStates(for: sourceID)
        invalidateSourceCaches(for: sourceID)
        persistSoon()
        showHUD("Đã xoá \(removedTitle) khỏi nguồn")
    }

    private func invalidateAllCatalogViewsForNSFWChange() {
        for src in sources {
            if sourceRuntimeByID[src.id.rawValue]?.showNSFWOverride == nil && src.hasNSFWUpstreams {
                clearBrowseStates(for: src.id)
                invalidateSourceCaches(for: src.id, markDirty: false)
            }
        }
        genresCache.removeAll(keepingCapacity: true)
    }

    // Selective Merge & Multi-Level Custom Merge Groups (Sources + Sub-Pages + APIs)
    func activateMergeGroup(_ group: CustomSourceMergeGroup) {
        activeMergeGroupID = group.id
        mergedSourceIDs = Set(group.sourceIDs)
        mergedUpstreamIDsBySource = group.upstreamIDsBySource ?? [:]
        isMergedHome = true
        persistSoon()
        showHUD("Đã bật nhóm gộp \(group.name)")
    }

    func saveCustomMergeGroup(
        name: String,
        sourceIDs: Set<String>,
        upstreamIDsBySource: [String: [String]]? = nil,
        subPageTargets: [SourceSubPageTarget]? = nil,
        editingID: String? = nil
    ) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !sourceIDs.isEmpty else { return }
        let orderedIDs = visibleSources.map(\.id.rawValue).filter { sourceIDs.contains($0) }
        let finalIDs = orderedIDs.isEmpty ? Array(sourceIDs) : orderedIDs
        let cleanedUpMap: [String: [String]]? = {
            guard let raw = upstreamIDsBySource else { return nil }
            let filtered = raw.filter { sourceIDs.contains($0.key) && !$0.value.isEmpty }
            return filtered.isEmpty ? nil : filtered
        }()
        let cleanedTargets: [SourceSubPageTarget]? = {
            guard let raw = subPageTargets, !raw.isEmpty else { return nil }
            return raw
        }()
        if let editingID, let idx = customMergeGroups.firstIndex(where: { $0.id == editingID }) {
            customMergeGroups[idx].name = clean
            customMergeGroups[idx].sourceIDs = finalIDs
            customMergeGroups[idx].upstreamIDsBySource = cleanedUpMap
            customMergeGroups[idx].subPageTargets = cleanedTargets
            activeMergeGroupID = editingID
        } else {
            let group = CustomSourceMergeGroup(
                name: clean,
                sourceIDs: finalIDs,
                upstreamIDsBySource: cleanedUpMap,
                subPageTargets: cleanedTargets
            )
            customMergeGroups.append(group)
            activeMergeGroupID = group.id
        }
        mergedSourceIDs = Set(finalIDs)
        mergedUpstreamIDsBySource = cleanedUpMap ?? [:]
        isMergedHome = true
        persistSoon()
        showHUD("Đã lưu nhóm gộp \"\(clean)\"")
    }

    func deleteCustomMergeGroup(id: String) {
        customMergeGroups.removeAll { $0.id == id }
        if activeMergeGroupID == id {
            activeMergeGroupID = nil
        }
        persistSoon()
    }

    func subPageMergePresets(for sourceID: SourceID) -> [SourceSubPageMergePreset] {
        customSubPageMergePresets.filter { $0.sourceID == sourceID.rawValue }
    }

    func saveSubPageMergePreset(
        sourceID: SourceID,
        name: String,
        upstreamIDs: Set<String>,
        customEndpointURLs: [String] = []
    ) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !upstreamIDs.isEmpty else { return }
        let preset = SourceSubPageMergePreset(
            sourceID: sourceID.rawValue,
            name: clean,
            upstreamIDs: Array(upstreamIDs).sorted(),
            customEndpointURLs: customEndpointURLs.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        )
        customSubPageMergePresets.removeAll {
            $0.sourceID == sourceID.rawValue && $0.name.caseInsensitiveCompare(clean) == .orderedSame
        }
        customSubPageMergePresets.append(preset)
        persistSoon()
        showHUD("Đã lưu nhóm trang \"\(clean)\"")
    }

    func deleteSubPageMergePreset(id: String) {
        customSubPageMergePresets.removeAll { $0.id == id }
        persistSoon()
    }

    /// Appends a user-entered custom web page / REST API / RSS endpoint directly inside an existing source so it can be merged with existing sites!
    @discardableResult
    func appendCustomSubPageUpstream(to sourceID: SourceID, title: String, rawURL: String) -> String? {
        let cleanURL = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty, let parsed = URL(string: cleanURL), let host = parsed.host, !host.isEmpty else {
            showHUD("URL không hợp lệ")
            return nil
        }
        guard let idx = sources.firstIndex(where: { $0.id == sourceID }) else { return nil }
        let label = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let upID = "sub-\(StableHash.sha256Hex(of: cleanURL.lowercased()).prefix(10))"
        let lowerURL = cleanURL.lowercased()
        let inferredKind: UpstreamKind = {
            if lowerURL.contains("mangadex.org") { return .mangadex }
            if lowerURL.contains("otruyen") { return .otruyen }
            if lowerURL.contains("cuutruyen") { return .cuutruyen }
            if lowerURL.hasSuffix(".m3u") || lowerURL.hasSuffix(".m3u8") { return .iptvM3U }
            if lowerURL.contains("opds") || lowerURL.hasSuffix(".atom") { return .opds }
            if lowerURL.contains("/api/") || lowerURL.hasSuffix(".json") { return .rest }
            let srcKind = primarySearchKind(for: sources[idx])
            return (srcKind == .manga) ? .wpManga : .rest
        }()
        let cfg: JSONValue = .object([
            "baseURL": .string(cleanURL),
            "url": .string(cleanURL),
            "name": .string(label)
        ])
        let desc = UpstreamDescriptor(
            id: upID,
            kind: inferredKind,
            config: cfg,
            name: label,
            enabled: true
        )
        var ups = sources[idx].upstreams ?? []
        ups.removeAll { $0.id == upID }
        ups.append(desc)
        sources[idx].upstreams = ups
        clearBrowseStates(for: sourceID)
        invalidateSourceCaches(for: sourceID)
        persistSoon()
        showHUD("Đã thêm trang/API \"\(label)\"")
        return upID
    }

    func selectAllMergedSources() {
        activeMergeGroupID = nil
        mergedSourceIDs = Set(visibleSources.map { $0.id.rawValue })
        mergedUpstreamIDsBySource = [:]
        persistSoon()
    }

    func clearMergedSources() {
        activeMergeGroupID = nil
        mergedSourceIDs = []
        mergedUpstreamIDsBySource = [:]
        persistSoon()
    }

    // Live TV Hub Helpers
    static func isLiveTVItem(_ item: CatalogItem) -> Bool {
        guard item.kind == .cinema || (item.kind == .music && item.tags.contains("IPTV")) else { return false }
        let badgeUpper = item.badge?.uppercased() ?? ""
        if badgeUpper == "LIVE" { return true }
        if item.symbol == "tv.fill" { return true }
        if item.tags.contains("IPTV") && badgeUpper != "VOD" && badgeUpper != "SERIES" {
            return true
        }
        return false
    }

    var allLiveTVChannels: [(source: SourceManifest, item: CatalogItem)] {
        let vis = visibleSources
        var sigParts: [String] = []
        sigParts.reserveCapacity(vis.count)
        for src in vis {
            let sid = src.id.rawValue
            let ver = sourceCatalogVersions[sid] ?? 0
            sigParts.append("\(sid):\(ver):\(src.catalog.count)")
        }
        let signature = sigParts.joined(separator: "|")
        if signature == cachedLiveTVSignature {
            return cachedLiveTVChannels
        }
        var out: [(source: SourceManifest, item: CatalogItem)] = []
        for src in vis {
            for item in src.catalog where Self.isLiveTVItem(item) {
                out.append((source: src, item: item))
            }
        }
        cachedLiveTVSignature = signature
        cachedLiveTVChannels = out
        return out
    }

    func isFavoriteLiveChannel(_ itemID: String) -> Bool {
        favoriteLiveChannelIDs.contains(itemID)
    }

    func toggleFavoriteLiveChannel(_ itemID: String) {
        if favoriteLiveChannelIDs.contains(itemID) {
            favoriteLiveChannelIDs.remove(itemID)
        } else {
            favoriteLiveChannelIDs.insert(itemID)
        }
        persistSoon()
    }

    // Offline iOS System Voices (cached statically to avoid repeated XPC IPC stalls inside SwiftUI view bodies)
    static func availableOfflineVoices(preferredLanguagePrefix: String = "vi") -> [AVSpeechSynthesisVoice] {
        let key = preferredLanguagePrefix.lowercased()
        if let cached = cachedOfflineVoicesByPrefix[key] {
            return cached
        }
        let all = AVSpeechSynthesisVoice.speechVoices()
        let sorted = all.sorted { lhs, rhs in
            let lPref = lhs.language.lowercased().hasPrefix(key)
            let rPref = rhs.language.lowercased().hasPrefix(key)
            if lPref != rPref { return lPref }
            if lhs.quality.rawValue != rhs.quality.rawValue {
                return lhs.quality.rawValue > rhs.quality.rawValue
            }
            if lhs.language != rhs.language {
                return lhs.language < rhs.language
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        cachedOfflineVoicesByPrefix[key] = sorted
        return sorted
    }

    /// Updates a single source cleanly (ETag manifest check + Stremio/repo refresh + clean upstream replacement + local rescan)
    /// and updates its per-source health record without touching unrelated sources.
    @discardableResult
    func updateSource(_ sourceID: SourceID, showFeedback: Bool = true) async -> SourceUpdateOutcome {
        let key = sourceID.rawValue
        if let existingTask = activeSourceUpdateTasks[key] {
            return await existingTask.value
        }
        let task = Task<SourceUpdateOutcome, Never> { @MainActor [weak self] in
            guard let self else {
                return SourceUpdateOutcome(sourceID: sourceID, succeeded: false, itemCount: 0, delta: 0, latencyMs: 0, message: "Nguồn không khả dụng.")
            }
            defer { self.activeSourceUpdateTasks.removeValue(forKey: key) }
            return await self.performUpdateSource(sourceID, showFeedback: showFeedback)
        }
        activeSourceUpdateTasks[key] = task
        return await task.value
    }

    private func performUpdateSource(_ sourceID: SourceID, showFeedback: Bool) async -> SourceUpdateOutcome {
        guard let initialIdx = sources.firstIndex(where: { $0.id == sourceID }) else {
            return SourceUpdateOutcome(sourceID: sourceID, succeeded: false, itemCount: 0, delta: 0, latencyMs: 0, message: "Không tìm thấy nguồn.")
        }
        let rawKey = sourceID.rawValue
        updatingSourceIDs.insert(rawKey)
        defer { updatingSourceIDs.remove(rawKey) }

        let start = Date()
        var current = sources[initialIdx]
        let prevCount = current.catalog.count
        var rec = runtimeRecord(for: sourceID)

        // 1) Local folder bookmark -> rescan local files AND hydrate any user-added non-.local APIs attached to it
        if localBookmarks.contains(where: { $0.sourceIDRaw == sourceID.rawValue }) {
            let ok = await rescanLocalSource(sourceID)
            var remoteError: String? = nil
            if let refreshed = source(byID: sourceID) {
                let remoteUps = refreshed.upstreams.filter { $0.kind != .local && $0.enabled }
                if !remoteUps.isEmpty {
                    let includeNSFW = effectiveShowNSFW(for: sourceID)
                    let remoteIDs = Set(remoteUps.map(\.id))
                    let outcome = await Task.detached(priority: .userInitiated) {
                        CloudHTTPAuthRegistry.shared.registerFromManifest(refreshed)
                        return await UpstreamRunner.hydrateWithDiagnostics(
                            refreshed,
                            includeNSFW: includeNSFW,
                            upstreamIDs: remoteIDs
                        )
                    }.value
                    if let idx = sources.firstIndex(where: { $0.id == sourceID }),
                       !outcome.manifest.catalog.isEmpty {
                        let existingCat = sources[idx].catalog
                        let mergedCat = Self.mergeCatalogPreservingOtherUpstreams(
                            incoming: outcome.manifest.catalog,
                            existing: existingCat,
                            replacedUpstreamIDs: remoteIDs
                        )
                        sources[idx].catalog = preserveHarvestedMetadata(incoming: mergedCat, existing: existingCat)
                        invalidateSourceCaches(for: sourceID)
                    }
                    remoteError = outcome.errorMessage
                }
            }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let newCount = source(byID: sourceID)?.catalog.count ?? prevCount
            rec.lastCheckedAt = Date()
            if ok {
                rec.lastUpdatedAt = Date()
                rec.health = .healthy(latencyMs: ms, itemCount: newCount)
                rec.lastError = remoteError
                rec.consecutiveFailures = 0
            } else {
                rec.health = .unreachable(httpCode: nil, message: remoteError ?? "Không thể quét thư mục cục bộ")
                rec.lastError = remoteError ?? "Không thể quét thư mục cục bộ"
                rec.consecutiveFailures += 1
            }
            sourceRuntimeByID[sourceID.rawValue] = rec
            persistSoon()
            return SourceUpdateOutcome(sourceID: sourceID, succeeded: ok, itemCount: newCount, delta: newCount - prevCount, latencyMs: ms, message: ok ? "Đã quét \(newCount) mục" : "Quét thư mục thất bại")
        }

        // 2) Remote manifest updateURL (ETag / Stremio manifest.json) — stage merged candidate without premature empty overwrite!
        var stagedManifestFromRemote = false
        if current.updateURL != nil, let freshRaw = await SourceAutoUpdater.checkForUpdate(source: current, ignoreETag: showFeedback) {
            let liveExisting = source(byID: sourceID) ?? current
            current = mergeRemoteManifestUpdate(fresh: freshRaw, existing: liveExisting)
            stagedManifestFromRemote = true
            let zipURLsToInvalidate = (liveExisting.upstreams + current.upstreams).compactMap { up -> String? in
                guard up.kind == .vbookJS else { return nil }
                return VBookPackageStore.extractZipURL(from: up.config)
            }
            for z in Set(zipURLsToInvalidate) {
                await VBookPackageStore.shared.invalidate(zipURL: z)
            }
            if current.upstreams.isEmpty, let idx = sources.firstIndex(where: { $0.id == sourceID }) {
                invalidateSourceCaches(for: sourceID)
                sources[idx] = current
            }
        } else if showFeedback {
            let activeZipURLs = current.upstreams.compactMap { up -> String? in
                guard up.kind == .vbookJS else { return nil }
                return VBookPackageStore.extractZipURL(from: up.config)
            }
            for z in Set(activeZipURLs) {
                await VBookPackageStore.shared.invalidate(zipURL: z)
            }
        }

        // 3) Rehydrate active dynamic upstreams cleanly honoring per-source / global NSFW preference
        var anyUpstreamError: String? = nil
        var didReplaceCatalog = false
        if !current.upstreams.isEmpty {
            let snapshot = current
            let includeNSFW = effectiveShowNSFW(for: sourceID)
            let allBrowsable = snapshot.browsableUpstreams(includeNSFW: includeNSFW)
            if showFeedback,
               let failedCount = failedBrowseUpstreamsBySource[rawKey]?.count,
               failedCount >= max(1, allBrowsable.count) {
                failedBrowseUpstreamsBySource.removeValue(forKey: rawKey)
            }
            let activeUps = effectiveUpstreamIDs(for: snapshot)
            let usesBrowseTabs = UpstreamRunner.supportsBrowseTabs(for: snapshot, includeNSFW: includeNSFW, upstreamIDs: activeUps)
            var targetUpstreamIDs: Set<String> = usesBrowseTabs ? activeUps : []

            var res = await Task.detached(priority: .userInitiated) { () -> (SourceManifest, String?) in
                CloudHTTPAuthRegistry.shared.registerFromManifest(snapshot)
                let outcome = await UpstreamRunner.hydrateWithDiagnostics(
                    snapshot,
                    includeNSFW: includeNSFW,
                    upstreamIDs: targetUpstreamIDs
                )
                return (outcome.manifest, outcome.errorMessage)
            }.value

            let primaryIncoming: [CatalogItem] = targetUpstreamIDs.isEmpty
                ? res.0.catalog
                : res.0.catalog.filter { item in
                    targetUpstreamIDs.contains { Self.itemMatchesUpstream(item, upstreamID: $0) }
                }

            if usesBrowseTabs && primaryIncoming.isEmpty {
                for uid in targetUpstreamIDs {
                    failedBrowseUpstreamsBySource[rawKey, default: []].insert(uid)
                }
                let failedSoFar = failedBrowseUpstreamsBySource[rawKey] ?? []
                var fallbackUps = Array(allBrowsable.filter { !targetUpstreamIDs.contains($0.id) && !failedSoFar.contains($0.id) }.prefix(3))
                if fallbackUps.isEmpty {
                    fallbackUps = Array(allBrowsable.filter { !targetUpstreamIDs.contains($0.id) }.prefix(3))
                }
                if !fallbackUps.isEmpty {
                    let fallbackIDs = Set(fallbackUps.map(\.id))
                    let fbRes = await Task.detached(priority: .userInitiated) { () -> (SourceManifest, String?) in
                        let outcome = await UpstreamRunner.hydrateWithDiagnostics(
                            snapshot,
                            includeNSFW: includeNSFW,
                            upstreamIDs: fallbackIDs
                        )
                        return (outcome.manifest, outcome.errorMessage)
                    }.value
                    let fbIncoming = fbRes.0.catalog.filter { item in
                        fallbackIDs.contains { Self.itemMatchesUpstream(item, upstreamID: $0) }
                    }
                    if !fbIncoming.isEmpty {
                        res = fbRes
                        targetUpstreamIDs = fallbackIDs
                        if (activeUpstreamIDsBySource[rawKey] ?? []).isEmpty {
                            autoFailoverGeneration &+= 1
                        }
                    }
                }
            }

            anyUpstreamError = res.1

            if let idx = sources.firstIndex(where: { $0.id == sourceID }) {
                let live = sources[idx]
                let incomingCatalog: [CatalogItem] = targetUpstreamIDs.isEmpty
                    ? res.0.catalog
                    : res.0.catalog.filter { item in
                        targetUpstreamIDs.contains { Self.itemMatchesUpstream(item, upstreamID: $0) }
                    }
                let succeededUpstreamIDs: Set<String> = Set(
                    (targetUpstreamIDs.isEmpty ? Set(snapshot.upstreams.map(\.id)) : targetUpstreamIDs).filter { uid in
                        incomingCatalog.contains { Self.itemMatchesUpstream($0, upstreamID: uid) }
                    }
                )
                for uid in succeededUpstreamIDs {
                    failedBrowseUpstreamsBySource[rawKey]?.remove(uid)
                }
                let failedAndEmpty = (res.1 != nil && incomingCatalog.isEmpty && !live.catalog.isEmpty)
                if !failedAndEmpty {
                    var merged = res.0
                    merged.name = live.name
                    merged.passwordProtected = live.passwordProtected
                    merged.design = live.design ?? merged.design
                    if !incomingCatalog.isEmpty {
                        let combined: [CatalogItem]
                        if !succeededUpstreamIDs.isEmpty {
                            combined = Self.mergeCatalogPreservingOtherUpstreams(
                                incoming: incomingCatalog,
                                existing: current.catalog,
                                replacedUpstreamIDs: succeededUpstreamIDs
                            )
                        } else {
                            combined = incomingCatalog
                        }
                        merged.catalog = preserveHarvestedMetadata(incoming: combined, existing: live.catalog)
                        didReplaceCatalog = true
                    } else {
                        // Never blank existing catalog when a dynamic bundle returns 0 items on partial timeout
                        merged.catalog = current.catalog.isEmpty ? live.catalog : current.catalog
                    }
                    invalidateSourceCaches(for: sourceID)
                    sources[idx] = merged
                    current = merged
                } else if stagedManifestFromRemote {
                    // Apply updated upstream descriptors/URLs while keeping live catalog intact
                    var keepCat = current
                    keepCat.name = live.name
                    keepCat.passwordProtected = live.passwordProtected
                    keepCat.design = live.design ?? keepCat.design
                    if keepCat.catalog.isEmpty { keepCat.catalog = live.catalog }
                    invalidateSourceCaches(for: sourceID)
                    sources[idx] = keepCat
                    current = keepCat
                } else {
                    current = live
                }
            }
        }

        // Refresh active browse states in-place (stale-while-revalidate, preserving active genre filters!)
        if didReplaceCatalog || stagedManifestFromRemote || anyUpstreamError == nil {
            reloadActiveBrowseStatesInPlace(for: sourceID)
        }
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        let finalCount = current.catalog.count
        let delta = finalCount - prevCount

        rec.lastCheckedAt = Date()
        if didReplaceCatalog && finalCount > 0 {
            anyUpstreamError = nil
            rec.lastUpdatedAt = Date()
            rec.health = .healthy(latencyMs: ms, itemCount: finalCount)
            rec.lastError = nil
            rec.consecutiveFailures = 0
        } else if let err = anyUpstreamError {
            if current.upstreams.count > 1 && finalCount > 0 {
                rec.health = .degraded(message: err)
                rec.lastError = err
            } else {
                rec.health = .unreachable(httpCode: nil, message: err)
                rec.lastError = err
                rec.consecutiveFailures += 1
            }
        } else if finalCount == 0 && !current.upstreams.isEmpty {
            rec.health = .degraded(message: "Chưa tải được mục nào")
            rec.lastError = "0 mục trả về từ nguồn"
            rec.consecutiveFailures += 1
        } else {
            rec.lastUpdatedAt = Date()
            rec.health = .healthy(latencyMs: ms, itemCount: finalCount)
            rec.lastError = nil
            rec.consecutiveFailures = 0
        }
        sourceRuntimeByID[sourceID.rawValue] = rec
        persistSoon()

        let msg: String = {
            if let err = anyUpstreamError { return err }
            if delta > 0 { return "Đã cập nhật \(current.name): +\(delta) mục mới (\(finalCount) mục)" }
            return "Đã làm mới \(current.name) (\(finalCount) mục · \(ms)ms)"
        }()
        if showFeedback { showHUD(msg) }
        return SourceUpdateOutcome(sourceID: sourceID, succeeded: anyUpstreamError == nil, itemCount: finalCount, delta: delta, latencyMs: ms, message: msg)
    }

    /// Background startup migration (runs strictly AFTER Phase 2a split-catalog load finishes):
    /// Silently upgrades any persisted cloud source whose `UpstreamKind.hasExpiringDownloadURLs == true`
    /// and still stores raw `http(s)://` `streamURL`s (e.g. pre-v5.23 OneDrive/SharePoint `tempauth=` URLs)
    /// into self-healing `meine-cloud://` deferred URLs without requiring a manual rescan!
    func upgradeLegacyExpiringCloudSourcesIfNeeded() async {
        let now = Date()
        var targets: [SourceID] = []
        for src in sources {
            let sid = src.id.rawValue
            guard !autoUpgradedLegacyCloudSourceIDs.contains(sid) else { continue }
            guard !pendingSplitCatalogIDs.contains(sid) else { continue }
            let rec = sourceRuntimeByID[sid]
            if rec?.isPaused == true { continue }
            if (rec?.consecutiveFailures ?? 0) >= 3 { continue }
            if let last = rec?.lastCheckedAt, now.timeIntervalSince(last) < 600 { continue }
            guard src.upstreams.contains(where: { $0.enabled && $0.kind.hasExpiringDownloadURLs }) else { continue }
            // Inspect ONLY `item.streamURL` (never `coverURL`!) so already-migrated sources never re-trigger.
            let hasLegacyRawExpiringStream = src.catalog.contains { item in
                guard let raw = item.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !raw.isEmpty else { return false }
                let lower = raw.lowercased()
                return (lower.hasPrefix("http://") || lower.hasPrefix("https://"))
                    && !CloudDriveResolver.isDeferredCloudURLString(lower)
            }
            if hasLegacyRawExpiringStream {
                autoUpgradedLegacyCloudSourceIDs.insert(sid)
                targets.append(src.id)
            }
        }
        guard !targets.isEmpty else { return }

        await withTaskGroup(of: Void.self) { group in
            var idx = 0
            let maxConcurrent = 2
            func launchNext() {
                guard idx < targets.count else { return }
                let targetID = targets[idx]
                idx += 1
                group.addTask { @MainActor [weak self] in
                    guard let self else { return }
                    _ = await self.updateSource(targetID, showFeedback: false)
                }
            }
            for _ in 0..<min(maxConcurrent, targets.count) { launchNext() }
            for await _ in group {
                launchNext()
            }
        }
    }

    func updateAllSources() async {
        let targets = sources.filter { sourceRuntimeByID[$0.id.rawValue]?.isPaused != true }
        guard !targets.isEmpty else { return }
        activeBackgroundStatus = "Đang cập nhật \(targets.count) nguồn…"
        defer { activeBackgroundStatus = nil }
        var okCount = 0
        var failCount = 0
        var completed = 0
        let total = targets.count

        // Bounded concurrency (max 4 sources concurrently) so slow servers never stall the entire library!
        await withTaskGroup(of: Bool.self) { group in
            var idx = 0
            let maxConcurrent = 4
            func launchNext() {
                guard idx < targets.count else { return }
                let srcID = targets[idx].id
                idx += 1
                group.addTask { @MainActor [weak self] in
                    guard let self else { return false }
                    let out = await self.updateSource(srcID, showFeedback: false)
                    return out.succeeded
                }
            }
            for _ in 0..<min(maxConcurrent, targets.count) { launchNext() }
            for await ok in group {
                completed += 1
                if ok { okCount += 1 } else { failCount += 1 }
                activeBackgroundStatus = "Đang cập nhật nguồn \(completed)/\(total)…"
                launchNext()
            }
        }
        if failCount == 0 {
            showHUD("Đã cập nhật \(okCount) nguồn thành công")
        } else {
            showHUD("Cập nhật xong: \(okCount) thành công · \(failCount) cần kiểm tra")
        }
    }

    /// Batch imports `.ttf`/`.otf`/`.ttc`/`.zip` custom comic & reader fonts off-MainActor.
    func importCustomFonts(from urls: [URL]) async -> Int {
        guard !urls.isEmpty else { return 0 }
        let res = await Task.detached(priority: .userInitiated) {
            CustomFontManager.importFonts(from: urls)
        }.value
        var added = 0
        for rec in res.imported {
            if let idx = customFonts.firstIndex(where: { $0.postScriptName == rec.postScriptName }) {
                customFonts[idx] = rec
            } else {
                customFonts.append(rec)
                added += 1
            }
        }
        if !res.imported.isEmpty {
            persistSoon()
            showHUD("Đã nhập \(res.imported.count) font mới")
        } else if res.skippedCount > 0 {
            showError("Không tìm thấy tệp font .ttf / .otf hợp lệ trong tệp đã chọn.")
        }
        return added
    }

    func deleteCustomFont(_ record: CustomFontRecord) {
        guard !record.isBundled else { return }
        CustomFontManager.deleteCustomFont(record)
        customFonts.removeAll { $0.postScriptName == record.postScriptName }
        for role in MangaFontRole.allCases {
            if mangaTranslationSettings.assignedFontPSName(for: role) == record.postScriptName {
                mangaTranslationSettings.setAssignedFontPSName(nil, for: role)
            }
        }
        if mangaTranslationSettings.singleOverrideFontPSName == record.postScriptName {
            mangaTranslationSettings.singleOverrideFontPSName = nil
        }
        persistSoon()
        showHUD("Đã xoá font \(record.displayName)")
    }

    func removeSource(_ id: SourceID) {
        if let scoped = activeScopedURLs.removeValue(forKey: id.rawValue) {
            scoped.stopAccessingSecurityScopedResource()
        }
        let ownedBookmarks = localBookmarks.filter { $0.sourceIDRaw == id.rawValue }
        for bm in ownedBookmarks {
            if let scoped = activeScopedURLs.removeValue(forKey: bm.id) {
                scoped.stopAccessingSecurityScopedResource()
            }
            if let upID = bm.upstreamID {
                LocalFileAccessBroker.shared.unregisterRoot(forSourceID: "\(id.rawValue)::\(upID)")
            }
        }
        if !ownedBookmarks.isEmpty {
            localBookmarks.removeAll { $0.sourceIDRaw == id.rawValue }
            bookmarksDirty = true
        }
        LocalFileAccessBroker.shared.unregisterRoot(forSourceID: id.rawValue)
        activeHydrationTasks[id.rawValue]?.cancel()
        activeHydrationTasks.removeValue(forKey: id.rawValue)
        activeHydrationRunIDs.removeValue(forKey: id.rawValue)
        clearBrowseStates(for: id)
        hydratingSourceIDs.remove(id.rawValue)
        sourceHydrationErrors.removeValue(forKey: id.rawValue)
        activeUpstreamIDsBySource.removeValue(forKey: id.rawValue)
        hydratedUpstreamKeys = hydratedUpstreamKeys.filter { !$0.hasPrefix("\(id.rawValue)::") }
        CloudHTTPAuthRegistry.shared.clear(forSourceID: id.rawValue)
        CloudHTTPAuthRegistry.removeCredentials(forKey: id.rawValue)
        if let removing = sources.first(where: { $0.id == id }) {
            for up in removing.upstreams {
                CloudHTTPAuthRegistry.removeCredentials(forKey: "\(id.rawValue)::\(up.id)")
            }
        }
        let workPrefix = "\(id.rawValue)::"
        hydratedWorkOrder.removeAll { $0.hasPrefix(workPrefix) }
        for k in hydratedWorkEpisodes.keys where k.hasPrefix(workPrefix) {
            hydratedWorkEpisodes.removeValue(forKey: k)
            hydratedWorkEpisodeLookup.removeValue(forKey: k)
            hydratedWorkDetailURLs.removeValue(forKey: k)
        }
        hydratedAliasToWorkKey = hydratedAliasToWorkKey.filter { !$0.key.hasPrefix(workPrefix) && !$0.value.hasPrefix(workPrefix) }
        metadataHarvestTasks[id.rawValue]?.cancel()
        metadataHarvestTasks.removeValue(forKey: id.rawValue)
        metadataHarvestVersions.removeValue(forKey: id.rawValue)
        lastCloudHydrationAt.removeValue(forKey: id.rawValue)
        let removedNames = Set(sources.filter { $0.id == id }.map(\.name))
        let removedBookmarks = localBookmarks.filter { bm in
            bm.sourceIDRaw == id.rawValue || (bm.sourceIDRaw == nil && removedNames.contains(bm.name))
        }
        for bm in removedBookmarks {
            if let rel = bm.relativeDocumentsSubpath, !rel.isEmpty {
                dismissedDocumentsSubpaths.insert(rel)
            }
        }
        let beforeBM = localBookmarks.count
        localBookmarks.removeAll { bm in
            bm.sourceIDRaw == id.rawValue || (bm.sourceIDRaw == nil && removedNames.contains(bm.name))
        }
        if localBookmarks.count != beforeBM {
            bookmarksDirty = true
        }
        workGroupCache.removeValue(forKey: id.rawValue)
        itemLookupCache.removeValue(forKey: id.rawValue)
        searchIndexCache.removeValue(forKey: id.rawValue)
        homeMetricsCache.removeValue(forKey: id.rawValue)
        sourceCatalogVersions.removeValue(forKey: id.rawValue)
        lastPersistedSourceVersion.removeValue(forKey: id.rawValue)
        dirtySourceIDs.remove(id.rawValue)
        removedSourceIDs.insert(id.rawValue)
        Self.removePersistedDomainOverrides(forSourceID: id)
        clearProgressCompletely(forSource: id)
        sources.removeAll { $0.id == id }
        rebuildSourceIndex()
        unlocked.remove(id.rawValue)
        persistSoon()
    }

    func setPassword(_ password: String, sourceID: SourceID) {
        passwords[sourceID.rawValue] = SourcePasswordHasher.make(password: password)
        passwordsDirty = true
        if let index = sources.firstIndex(where: { $0.id == sourceID }) {
            sources[index].passwordProtected = true
        }
        unlocked.remove(sourceID.rawValue)
        persistSoon()
    }

    func unlock(sourceID: SourceID, password: String) -> Bool {
        guard let stored = passwords[sourceID.rawValue] else {
            return false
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
            privateVaultDirty = true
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
            privateVaultDirty = true
        } else {
            publicCollections.removeAll { $0.id == col.id }
        }
        persistSoon()
    }

    var musicPlaylists: [VaultCollection] {
        visibleCollections.filter { $0.kind == .music && $0.collectionKind == .playlist }
    }

    var shortsPlaylists: [VaultCollection] {
        visibleCollections.filter { $0.kind == .shorts && $0.collectionKind == .playlist }
    }

    func allShortsForContinuousFeed(sourceID: SourceID, startingWith item: CatalogItem) -> [CatalogItem] {
        var combined: [CatalogItem] = []
        if let src = source(byID: sourceID) {
            let activeIDs = effectiveUpstreamIDs(for: src)
            let state = browseState(for: sourceID, upstreamIDs: activeIDs)
            if !state.items.isEmpty {
                combined.append(contentsOf: state.items)
            }
            if !src.catalog.isEmpty {
                combined.append(contentsOf: src.catalog)
            }
        }
        if combined.isEmpty {
            combined = [item]
        }
        return ShortsFeedBuilder.buildContinuousFeed(startingWith: item, in: combined)
    }

    @discardableResult
    func saveSeriesToPlaylist(
        title: String,
        kind: MediaKind,
        sourceID: SourceID,
        items: [CatalogItem]
    ) -> VaultCollection {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = cleanTitle.isEmpty ? "Bộ sưu tập Shorts" : cleanTitle
        for it in items {
            recordPinnedItemSnapshot(sourceID: sourceID, item: it)
        }
        let refs = items.map { mediaRef(sourceID: sourceID, item: $0) }
        if let idx = publicCollections.firstIndex(where: {
            $0.kind == kind && $0.collectionKind == .playlist && $0.title.caseInsensitiveCompare(finalTitle) == .orderedSame
        }) {
            var existing = publicCollections[idx].items
            for ref in refs where !existing.contains(ref) {
                existing.append(ref)
            }
            publicCollections[idx].items = existing
            persistSoon()
            showHUD("Đã cập nhật trọn bộ \(finalTitle) (\(existing.count) tập) trong Playlist")
            return publicCollections[idx]
        }
        let col = VaultCollection(
            title: finalTitle,
            kind: kind,
            collectionKind: .playlist,
            items: refs,
            childCollectionIDs: [],
            isPrivate: false
        )
        publicCollections.insert(col, at: 0)
        persistSoon()
        showHUD("Đã lưu trọn bộ \(finalTitle) (\(refs.count) tập) vào Playlist")
        return col
    }

    func playlistItems(for col: VaultCollection) -> [(sourceID: SourceID, item: CatalogItem)] {
        col.items.compactMap { ref in
            guard let found = item(sourceID: ref.sourceID, itemID: ref.itemID.rawValue) else { return nil }
            return (ref.sourceID, found)
        }
    }

    @discardableResult
    func createQuickMusicPlaylist(
        title: String,
        initialTrack: (sourceID: SourceID, item: CatalogItem)? = nil
    ) -> VaultCollection {
        if let initialTrack {
            recordPinnedItemSnapshot(sourceID: initialTrack.sourceID, item: initialTrack.item)
        }
        let refs: [MediaRef] = initialTrack.map { [mediaRef(sourceID: $0.sourceID, item: $0.item)] } ?? []
        let col = VaultCollection(
            title: title,
            kind: .music,
            collectionKind: .playlist,
            items: refs,
            childCollectionIDs: [],
            isPrivate: false
        )
        publicCollections.insert(col, at: 0)
        persistSoon()
        showHUD(initialTrack == nil ? "Đã tạo playlist \(title)" : "Đã tạo \(title) và thêm bài hát")
        return col
    }

    func addItem(_ item: CatalogItem, sourceID: SourceID, toCollectionID colID: String) {
        recordPinnedItemSnapshot(sourceID: sourceID, item: item)
        let ref = mediaRef(sourceID: sourceID, item: item)
        if let idx = publicCollections.firstIndex(where: { $0.id == colID }) {
            if !publicCollections[idx].items.contains(ref) {
                publicCollections[idx].items.append(ref)
                persistSoon()
            }
            showHUD("Đã thêm vào \(publicCollections[idx].title)")
            return
        }
        if let idx = privateCollections.firstIndex(where: { $0.id == colID }) {
            guard ensureSealedPrivateCollectionsLoaded() else { return }
            if !privateCollections[idx].items.contains(ref) {
                privateCollections[idx].items.append(ref)
                privateVaultDirty = true
                persistSoon()
            }
            showHUD("Đã thêm vào \(privateCollections[idx].title)")
        }
    }

    func removeItem(_ ref: MediaRef, fromCollectionID colID: String) {
        if let idx = publicCollections.firstIndex(where: { $0.id == colID }) {
            publicCollections[idx].items.removeAll { $0 == ref }
            persistSoon()
            return
        }
        if let idx = privateCollections.firstIndex(where: { $0.id == colID }) {
            guard ensureSealedPrivateCollectionsLoaded() else { return }
            privateCollections[idx].items.removeAll { $0 == ref }
            privateVaultDirty = true
            persistSoon()
        }
    }

    func moveItem(inCollectionID colID: String, fromOffsets: IndexSet, toOffset: Int) {
        if let idx = publicCollections.firstIndex(where: { $0.id == colID }) {
            publicCollections[idx].items.move(fromOffsets: fromOffsets, toOffset: toOffset)
            persistSoon()
            return
        }
        if let idx = privateCollections.firstIndex(where: { $0.id == colID }) {
            guard ensureSealedPrivateCollectionsLoaded() else { return }
            privateCollections[idx].items.move(fromOffsets: fromOffsets, toOffset: toOffset)
            privateVaultDirty = true
            persistSoon()
        }
    }

    /// Launches the full Music Player loaded with a custom Playlist queue (preserving per-track SourceID and optionally activating DJ Automix!).
    func playPlaylist(_ col: VaultCollection, startIndex: Int = 0, automix: Bool = false) {
        let resolved = playlistItems(for: col)
        guard !resolved.isEmpty else {
            showHUD("Playlist chưa có bài hát nào")
            return
        }
        let safeIdx = min(max(0, startIndex), resolved.count - 1)
        let first = resolved[safeIdx]
        if automix {
            audioAutomixEnabled = true
            persistSoon()
        }
        let entries = resolved.map { AudioQueueEntry(sourceID: $0.sourceID, item: $0.item) }
        pendingPlaylistEntries = entries
        activeAudioQueueEntries = entries
        activeAudioSourceID = first.sourceID
        activeAudioItem = first.item
        activeAudioQueue = resolved.map(\.item)
        activeAudioQueueIndex = safeIdx
        audioShuffleOrder = []
        invalidatePeekedShuffleIndex()
        forceResumeOnPlayerOpen = true
        presentMiniPlayer = true
    }

    func unlockPrivateVault(pin: String?) async -> Bool {
        if let pin, let hash = privateVaultPINHash {
            let ok = SourcePasswordHasher.verify(password: pin, stored: hash)
            if ok {
                _ = await ensureSealedPrivateCollectionsLoadedAsync()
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
            _ = await ensureSealedPrivateCollectionsLoadedAsync()
            privateVaultUnlocked = true
            showHUD("Đã mở khóa Kho Riêng Tư")
        }
        return ok
    }

    func setPrivateVaultPIN(_ pin: String) {
        _ = ensureSealedPrivateCollectionsLoaded()
        privateVaultPINHash = SourcePasswordHasher.make(password: pin)
        pinDirty = true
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

    // MARK: - Search (Per-Source or Scoped Merged Sources)

    private static nonisolated func buildSearchEntries(sourceID: SourceID, sourceName: String, works: [CatalogWork]) -> [SourceSearchEntry] {
        let locale = Locale(identifier: "vi")
        let foldedSource = sourceName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: locale)
        var entries: [SourceSearchEntry] = []
        entries.reserveCapacity(works.count)
        for work in works {
            let item = work.primaryItem
            let creators = work.allCreators
            let epTitles = work.episodes.count > 1 ? Array(work.episodes.prefix(24).map(\.title)) : []
            let genresText = work.genres.joined(separator: " ")
            let creatorsText = creators.map(\.name).joined(separator: " ")
            var parts = "\(work.title) \(work.subtitle) \(creatorsText) \(item.album ?? "") \(item.badge ?? "") \(work.tags.joined(separator: " ")) \(genresText) \(foldedSource)"
            if !epTitles.isEmpty {
                parts.append(" ")
                parts.append(epTitles.joined(separator: " "))
            }
            let folded = parts.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: locale)
            entries.append(SourceSearchEntry(
                sourceID: sourceID,
                work: work,
                creators: creators,
                episodeTitles: epTitles,
                foldedHaystack: folded
            ))
        }
        return entries
    }

    func search(_ query: String, scopeSourceIDs: Set<String>? = nil) -> [(SourceID, CatalogItem)] {
        let needle = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
        guard !needle.isEmpty else { return [] }
        let pool: [SourceManifest]
        if let scope = scopeSourceIDs, !scope.isEmpty {
            pool = visibleSources.filter { scope.contains($0.id.rawValue) }
        } else {
            pool = visibleSources
        }
        var rows: [(SourceID, CatalogItem)] = []
        for source in pool {
            for item in source.catalog {
                let hay = "\(item.title) \(item.subtitle) \(item.artist ?? "") \(item.badge ?? "") \(item.author ?? "") \(item.director ?? "") \(item.genres.joined(separator: " ")) \(source.name) \(item.tags.joined(separator: " "))"
                    .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
                if hay.contains(needle) { rows.append((source.id, item)) }
            }
        }
        return rows
    }

    // MARK: - Genre Exploration & Discovery (Cinema, Manga, Novel)

    func availableGenres(
        for kind: MediaKind? = nil,
        sourceID: SourceID? = nil,
        upstreamIDs: Set<String> = []
    ) -> [(name: String, count: Int)] {
        let pool: [SourceManifest]
        if let sourceID, let src = source(byID: sourceID) {
            pool = [src]
        } else {
            pool = visibleSources
        }
        let sortedUpKey = (sourceID != nil && !upstreamIDs.isEmpty) ? upstreamIDs.sorted().joined(separator: ",") : ""
        let cacheKey = "\(sourceID?.rawValue ?? "all")|\(sortedUpKey)|\(kind?.rawValue ?? "any")"
        let stampKey = pool.map { "\($0.id.rawValue):\(sourceCatalogVersions[$0.id.rawValue] ?? 0):\($0.catalog.count)" }.joined(separator: ",")
        if let hit = genresCache[cacheKey], hit.stampKey == stampKey {
            return hit.genres
        }

        var counts: [String: (display: String, count: Int)] = [:]
        for src in pool {
            let scopedWorks: [CatalogWork]
            if sourceID != nil && !upstreamIDs.isEmpty {
                let byUp = worksByUpstream(for: src).byUpstream
                var merged: [CatalogWork] = []
                var seenIDs = Set<String>()
                for uid in upstreamIDs {
                    for w in (byUp[uid] ?? []) where seenIDs.insert(w.id).inserted {
                        merged.append(w)
                    }
                }
                scopedWorks = merged
            } else {
                scopedWorks = groupedWorks(for: src)
            }
            for work in scopedWorks {
                if let kind, work.kind != kind { continue }
                var rawCandidates = work.genres
                for t in work.primaryItem.tags where !MovieGenreNormalizer.isNoiseTag(t) {
                    rawCandidates.append(t)
                }
                var seenInWork = Set<String>()
                for raw in rawCandidates {
                    for tok in MovieGenreNormalizer.splitTokens(raw) {
                        guard !MovieGenreNormalizer.isNoiseTag(tok) else { continue }
                        let display = MovieGenreNormalizer.normalize(tok, kind: work.kind) ?? tok.trimmingCharacters(in: .whitespacesAndNewlines)
                        let key = GenreSlugHelper.canonicalKey(display)
                        guard !key.isEmpty, display.count <= 32, seenInWork.insert(key).inserted else { continue }
                        if var existing = counts[key] {
                            existing.count += 1
                            counts[key] = existing
                        } else {
                            counts[key] = (display, 1)
                        }
                    }
                }
            }
        }
        let sorted = counts.values
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.display.localizedCaseInsensitiveCompare(rhs.display) == .orderedAscending
            }
            .map { (name: $0.display, count: $0.count) }
        genresCache[cacheKey] = (stampKey, sorted)
        return sorted
    }

    func worksMatchingGenre(
        _ genre: String,
        kind: MediaKind? = nil,
        sourceID: SourceID? = nil
    ) -> [(sourceID: SourceID, work: CatalogWork)] {
        let trimmed = genre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let pool: [SourceManifest]
        if let sourceID, let src = source(byID: sourceID) {
            pool = [src]
        } else {
            pool = visibleSources
        }
        var out: [(sourceID: SourceID, work: CatalogWork)] = []
        for src in pool {
            for work in groupedWorks(for: src) {
                if let kind, work.kind != kind { continue }
                let candidates = work.genres + work.primaryItem.tags
                if candidates.contains(where: { GenreSlugHelper.matches($0, query: trimmed) }) {
                    out.append((sourceID: src.id, work: work))
                }
            }
        }
        return out
    }

    func liveBrowseGenrePage(
        _ genres: [SourceGenre],
        matchAll: Bool = false,
        page: Int = 1,
        kind: MediaKind? = nil,
        sourceID: SourceID? = nil,
        upstreamIDs: Set<String> = []
    ) async -> (works: [(sourceID: SourceID, work: CatalogWork)], hasNextPage: Bool) {
        let cleanedGenres: [SourceGenre] = genres.compactMap { g in
            let name = g.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let slug = g.slug.trimmingCharacters(in: .whitespacesAndNewlines)
            return SourceGenre(id: g.id.isEmpty ? GenreSlugHelper.slugify(name) : g.id, name: name, slug: slug.isEmpty ? GenreSlugHelper.slugify(name) : slug)
        }
        guard !cleanedGenres.isEmpty else { return ([], false) }

        if let sourceID, let src = source(byID: sourceID) {
            let incNSFW = effectiveShowNSFW(for: src.id)
            let scopedUps = upstreamIDs.isEmpty ? effectiveUpstreamIDs(for: src) : upstreamIDs
            guard UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: incNSFW, upstreamIDs: scopedUps) else {
                return ([], false)
            }
            let pageRes = await UpstreamRunner.fetchCatalogPage(
                source: src,
                sort: .popular,
                page: max(1, page),
                genres: cleanedGenres,
                genreMatchAll: matchAll,
                includeNSFW: incNSFW,
                upstreamIDs: scopedUps
            )
            let filtered = kind == nil ? pageRes.items : pageRes.items.filter { $0.kind == kind }
            let grouped = CatalogWorkGrouper.group(items: filtered, sourceID: src.id)
            for w in grouped {
                registerTransientSearchItem(sourceID: src.id, item: w.primaryItem)
            }
            return (grouped.map { (sourceID: src.id, work: $0) }, pageRes.hasNextPage)
        }

        let candidates: [(SourceManifest, Set<String>, Bool)] = visibleSources.compactMap { src in
            let incNSFW = effectiveShowNSFW(for: src.id)
            let scopedUps = effectiveUpstreamIDs(for: src)
            guard UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: incNSFW, upstreamIDs: scopedUps) else { return nil }
            return (src, scopedUps, incNSFW)
        }
        guard !candidates.isEmpty else { return ([], false) }

        let safePage = max(1, page)
        let fetched: [(SourceID, [CatalogItem], Bool)] = await withTaskGroup(of: (SourceID, [CatalogItem], Bool).self) { group in
            for (src, scopedUps, incNSFW) in candidates.prefix(6) {
                group.addTask {
                    let res = await UpstreamRunner.fetchCatalogPage(
                        source: src,
                        sort: .popular,
                        page: safePage,
                        genres: cleanedGenres,
                        genreMatchAll: matchAll,
                        includeNSFW: incNSFW,
                        upstreamIDs: scopedUps
                    )
                    return (src.id, res.items, res.hasNextPage)
                }
            }
            var list: [(SourceID, [CatalogItem], Bool)] = []
            for await entry in group where !entry.1.isEmpty || entry.2 {
                list.append(entry)
            }
            return list
        }

        var works: [(sourceID: SourceID, work: CatalogWork)] = []
        var anyNext = false
        for (sid, items, hasMore) in fetched {
            if hasMore { anyNext = true }
            let filtered = kind == nil ? items : items.filter { $0.kind == kind }
            let grouped = CatalogWorkGrouper.group(items: filtered, sourceID: sid)
            for w in grouped {
                registerTransientSearchItem(sourceID: sid, item: w.primaryItem)
                works.append((sourceID: sid, work: w))
            }
        }
        return (works, anyNext)
    }

    func liveBrowseGenre(
        _ genre: String,
        kind: MediaKind? = nil,
        sourceID: SourceID? = nil
    ) async -> [(sourceID: SourceID, work: CatalogWork)] {
        let trimmed = genre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let slug = GenreSlugHelper.slugify(trimmed)
        let res = await liveBrowseGenrePage(
            [SourceGenre(id: slug, name: trimmed, slug: slug)],
            matchAll: false,
            page: 1,
            kind: kind,
            sourceID: sourceID
        )
        return res.works
    }

    // MARK: - Tachimanga-Inspired Per-Source & Per-Site Browse Tabs & Pagination

    nonisolated static func itemMatchesUpstream(_ item: CatalogItem, upstreamID: String) -> Bool {
        guard !upstreamID.isEmpty else { return true }
        return item.tags.contains("up:\(upstreamID)")
            || item.id.hasPrefix("\(upstreamID)-")
            || item.id.hasPrefix("\(upstreamID):")
    }

    private func browseStateKey(sourceID: SourceID, upstreamIDs: Set<String>) -> String {
        if !upstreamIDs.isEmpty {
            let joined = upstreamIDs.sorted().joined(separator: ",")
            return "\(sourceID.rawValue)::\(joined)"
        }
        return sourceID.rawValue
    }

    private func browseStateKey(sourceID: SourceID, upstreamID: String?) -> String {
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        return browseStateKey(sourceID: sourceID, upstreamIDs: ids)
    }

    func hasActiveBrowseTask(forSource sourceID: SourceID, upstreamIDs: Set<String> = []) -> Bool {
        let key = browseStateKey(sourceID: sourceID, upstreamIDs: upstreamIDs)
        return activeBrowseTasks[key] != nil
    }

    func clearBrowseStates(for sourceID: SourceID) {
        let base = sourceID.rawValue
        let prefix = "\(base)::"
        browseStates = browseStates.filter { $0.key != base && !$0.key.hasPrefix(prefix) }
        for (k, task) in activeBrowseTasks where k == base || k.hasPrefix(prefix) {
            task.cancel()
            activeBrowseTasks.removeValue(forKey: k)
        }
        for (k, task) in activePrefetchTasks where k == base || k.hasPrefix(prefix) {
            task.cancel()
            activePrefetchTasks.removeValue(forKey: k)
        }
    }

    /// Re-fetches active browse tabs for `sourceID` using stale-while-revalidate so background source updates
    /// NEVER leave the Home canvas blank (`"Chưa có dữ liệu"`) and NEVER reset active genre/sort filters.
    func reloadActiveBrowseStatesInPlace(for sourceID: SourceID) {
        guard let src = source(byID: sourceID) else { return }
        let base = sourceID.rawValue
        let prefix = "\(base)::"
        let incNSFW = effectiveShowNSFW(for: sourceID)

        Task {
            await BrowsePageCache.shared.clear(sourceID: base)
        }

        let existingKeys = browseStates.keys.filter { $0 == base || $0.hasPrefix(prefix) }
        if !existingKeys.isEmpty {
            for bKey in existingKeys {
                let ups: Set<String>
                if bKey.hasPrefix(prefix) {
                    let rawTail = String(bKey.dropFirst(prefix.count))
                    ups = Set(rawTail.split(separator: ",").map(String.init).filter { !$0.isEmpty })
                } else {
                    ups = []
                }
                if UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: incNSFW, upstreamIDs: ups) {
                    let st = browseStates[bKey]
                    loadBrowseTab(
                        sourceID: sourceID,
                        upstreamIDs: ups,
                        sort: st?.sort,
                        genres: st?.selectedGenres,
                        genreMatchAll: st?.genreMatchAll,
                        reset: true
                    )
                }
            }
        } else if selectedHomeSource?.id == sourceID {
            let activeUps = effectiveUpstreamIDs(for: src)
            if UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: incNSFW, upstreamIDs: activeUps) {
                loadBrowseTab(sourceID: sourceID, upstreamIDs: activeUps, reset: true)
            }
        }
    }

    func browseState(for sourceID: SourceID, upstreamID: String? = nil) -> SourceBrowseState {
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        return browseState(for: sourceID, upstreamIDs: ids)
    }

    func browseState(for sourceID: SourceID, upstreamIDs: Set<String>) -> SourceBrowseState {
        browseStates[browseStateKey(sourceID: sourceID, upstreamIDs: upstreamIDs)] ?? SourceBrowseState()
    }

    func loadGenresIfNeeded(sourceID: SourceID, upstreamID: String? = nil) {
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        loadGenresIfNeeded(sourceID: sourceID, upstreamIDs: ids)
    }

    func loadGenresIfNeeded(sourceID: SourceID, upstreamIDs: Set<String>) {
        let key = browseStateKey(sourceID: sourceID, upstreamIDs: upstreamIDs)
        let incNSFW = effectiveShowNSFW(for: sourceID)
        guard let src = source(byID: sourceID),
              UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: incNSFW, upstreamIDs: upstreamIDs) else { return }
        var state = browseStates[key] ?? SourceBrowseState()
        guard state.genres.isEmpty && !state.isLoadingGenres else { return }
        state.isLoadingGenres = true
        browseStates[key] = state
        Task { [weak self] in
            let fetched = await UpstreamRunner.fetchGenres(for: src, includeNSFW: incNSFW, upstreamIDs: upstreamIDs)
            await MainActor.run { [weak self] in
                guard let self else { return }
                var st = self.browseStates[key] ?? SourceBrowseState()
                st.isLoadingGenres = false
                if !fetched.isEmpty {
                    st.genres = fetched
                } else {
                    let local = self.availableGenres(sourceID: sourceID, upstreamIDs: upstreamIDs)
                    st.genres = local.map { SourceGenre(id: GenreSlugHelper.slugify($0.name), name: $0.name, slug: GenreSlugHelper.slugify($0.name)) }
                }
                self.browseStates[key] = st
            }
        }
    }

    /// Clears transient negative caches, dead-host circuit breakers, and fast-fetch HTTP caches so user-triggered
    /// `"Thử lại"` or pull-to-refresh recovers immediately from transient network blips.
    func resetTransientUpstreamCaches(for sourceID: SourceID? = nil) {
        if let sid = sourceID, let src = source(byID: sid) {
            var clearedAnyHost = false
            for up in src.upstreams {
                if let url = up.primaryEndpointURL, !url.isEmpty {
                    SharedDeadHostCache.shared.clearHost(url)
                    VaxUpstreamEngine.clearDeadHost(url)
                    clearedAnyHost = true
                }
                if let override = up.config["userOverrideURL"]?.string, !override.isEmpty {
                    SharedDeadHostCache.shared.clearHost(override)
                    VaxUpstreamEngine.clearDeadHost(override)
                    clearedAnyHost = true
                }
            }
            if !clearedAnyHost {
                SharedDeadHostCache.shared.clearAll()
                VaxUpstreamEngine.clearDeadHosts()
            }
        } else {
            SharedDeadHostCache.shared.clearAll()
            VaxUpstreamEngine.clearDeadHosts()
        }
        HentaiParkUpstreamEngine.clearTransientCaches()
        ParkJSRuntimeHost.shared.clearTransientResponseCache()
        VBookJSRuntime.clearFastFetchCache()
        VaxJSRuntime.shared.clearHTTPAndContextCaches()
        CoverImagePipeline.clearNegativeCache()
        if let sid = sourceID {
            failedBrowseUpstreamsBySource.removeValue(forKey: sid.rawValue)
            sourceHydrationErrors.removeValue(forKey: sid.rawValue)
            Task {
                await BrowsePageCache.shared.clear(sourceID: sid.rawValue)
                await WorkDetailCache.shared.clear(sourceID: sid.rawValue)
                await SourceGenreCache.shared.clear(sourceID: sid.rawValue)
            }
        } else {
            failedBrowseUpstreamsBySource.removeAll()
            sourceHydrationErrors.removeAll()
            Task {
                await BrowsePageCache.shared.clearAll()
                await WorkDetailCache.shared.clearAll()
                await SourceGenreCache.shared.clearAll()
            }
        }
    }

    func loadBrowseTab(
        sourceID: SourceID,
        upstreamID: String? = nil,
        sort: SourceBrowseSort? = nil,
        genre: SourceGenre? = nil,
        clearGenre: Bool = false,
        reset: Bool = true,
        forceNetworkRefresh: Bool = false
    ) {
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        loadBrowseTab(
            sourceID: sourceID,
            upstreamIDs: ids,
            sort: sort,
            genres: genre.map { [$0] },
            genreMatchAll: nil,
            clearGenres: clearGenre,
            reset: reset,
            forceNetworkRefresh: forceNetworkRefresh
        )
    }

    func loadBrowseTab(
        sourceID: SourceID,
        upstreamIDs: Set<String>,
        sort: SourceBrowseSort? = nil,
        genres: [SourceGenre]? = nil,
        genreMatchAll: Bool? = nil,
        clearGenres: Bool = false,
        reset: Bool = true,
        forceNetworkRefresh: Bool = false
    ) {
        let key = browseStateKey(sourceID: sourceID, upstreamIDs: upstreamIDs)
        let incNSFW = effectiveShowNSFW(for: sourceID)
        guard let src = source(byID: sourceID),
              UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: incNSFW, upstreamIDs: upstreamIDs) else { return }
        if forceNetworkRefresh {
            resetTransientUpstreamCaches(for: sourceID)
        }
        activeBrowseTasks[key]?.cancel()
        if reset {
            activePrefetchTasks[key]?.cancel()
            activePrefetchTasks.removeValue(forKey: key)
        }

        var state = browseStates[key] ?? SourceBrowseState()
        if let sort { state.sort = sort }
        if clearGenres {
            state.selectedGenres = []
            state.selectedGenre = nil
        } else if let genres {
            state.selectedGenres = genres
            state.selectedGenre = genres.first
        }
        if let genreMatchAll {
            state.genreMatchAll = genreMatchAll
        }
        let targetPage = reset ? 1 : (state.currentPage + 1)
        state.errorMessage = nil
        sourceHydrationErrors.removeValue(forKey: sourceID.rawValue)

        let chosenSort = state.sort
        let chosenGenres = state.selectedGenres
        let matchAll = state.genreMatchAll
        let upCacheKey: String? = upstreamIDs.isEmpty ? nil : upstreamIDs.sorted().joined(separator: ",")
        let genreCacheKey: String? = chosenGenres.isEmpty
            ? nil
            : "\(matchAll ? "all:" : "any:")\(chosenGenres.map(\.slug).sorted().joined(separator: ","))"

        // Synchronous Frame-0 SWR peek: paint cached items/works in 0.0ms without EVER flashing `isLoading = true`!
        var frame0PaintedCache = false
        if reset && !forceNetworkRefresh,
           let syncHit = BrowsePageCache.shared.peekSync(
            sourceID: sourceID.rawValue,
            upstreamID: upCacheKey,
            sort: chosenSort,
            genreSlug: genreCacheKey,
            includeNSFW: incNSFW
           ),
           !syncHit.page.items.isEmpty {
            let syncWorks = syncHit.page.works.isEmpty
                ? CatalogWorkGrouper.group(items: syncHit.page.items, sourceID: sourceID)
                : syncHit.page.works
            state.items = syncHit.page.items
            state.works = syncWorks
            state.currentPage = 1
            state.hasNextPage = syncHit.page.hasNextPage
            state.isLoading = false
            state.isStreamingPartial = false
            for item in syncHit.page.items {
                registerTransientSearchItem(sourceID: sourceID, item: item)
            }
            browseStates[key] = state
            frame0PaintedCache = true
            markSourceHealthy(sourceID, itemCount: syncHit.page.items.count)
            let covers = syncHit.page.items.compactMap(\.coverURL).prefix(12)
            CoverImagePipeline.prefetch(urls: Array(covers), maxPixelSize: 360)
            WorkDetailPrefetchCoordinator.shared.preflightIdleTopWorks(source: src, works: syncWorks, limit: 4)
            if !syncHit.isStale {
                activeBrowseTasks.removeValue(forKey: key)
                return
            }
        } else {
            state.isLoading = true
            state.isStreamingPartial = false
            browseStates[key] = state
        }

        let existingItems = reset ? [] : state.items

        activeBrowseTasks[key] = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.performBrowseTabLoad(
                sourceID: sourceID,
                upstreamIDs: upstreamIDs,
                key: key,
                src: src,
                chosenSort: chosenSort,
                chosenGenres: chosenGenres,
                matchAll: matchAll,
                targetPage: targetPage,
                existingItems: existingItems,
                reset: reset,
                forceNetworkRefresh: forceNetworkRefresh,
                alreadyPaintedCache: frame0PaintedCache
            )
        }
    }

    func loadBrowseTabAndWait(
        sourceID: SourceID,
        upstreamIDs: Set<String> = [],
        sort: SourceBrowseSort? = nil,
        genres: [SourceGenre]? = nil,
        genreMatchAll: Bool? = nil,
        clearGenres: Bool = false,
        reset: Bool = true,
        forceNetworkRefresh: Bool = false
    ) async {
        loadBrowseTab(
            sourceID: sourceID,
            upstreamIDs: upstreamIDs,
            sort: sort,
            genres: genres,
            genreMatchAll: genreMatchAll,
            clearGenres: clearGenres,
            reset: reset,
            forceNetworkRefresh: forceNetworkRefresh
        )
        let key = browseStateKey(sourceID: sourceID, upstreamIDs: upstreamIDs)
        if let t = activeBrowseTasks[key] {
            await withTaskCancellationHandler {
                await t.value
            } onCancel: {
                t.cancel()
                Task { @MainActor [weak self] in
                    if self?.activeBrowseTasks[key] == t {
                        self?.activeBrowseTasks.removeValue(forKey: key)
                    }
                    if var st = self?.browseStates[key], st.isLoading {
                        st.isLoading = false
                        self?.browseStates[key] = st
                    }
                }
            }
        }
    }

    private func performBrowseTabLoad(
        sourceID: SourceID,
        upstreamIDs: Set<String>,
        key: String,
        src: SourceManifest,
        chosenSort: SourceBrowseSort,
        chosenGenres: [SourceGenre],
        matchAll: Bool,
        targetPage: Int,
        existingItems: [CatalogItem],
        reset: Bool,
        forceNetworkRefresh: Bool = false,
        alreadyPaintedCache: Bool = false
    ) async {
        let upCacheKey: String? = upstreamIDs.isEmpty ? nil : upstreamIDs.sorted().joined(separator: ",")
        let genreCacheKey: String? = chosenGenres.isEmpty
            ? nil
            : "\(matchAll ? "all:" : "any:")\(chosenGenres.map(\.slug).sorted().joined(separator: ","))"
        let incNSFWFlag = effectiveShowNSFW(for: sourceID)

        var paintedCache = alreadyPaintedCache
        if reset && !forceNetworkRefresh && !paintedCache {
            if let cached = await BrowsePageCache.shared.get(sourceID: sourceID.rawValue, upstreamID: upCacheKey, sort: chosenSort, genreSlug: genreCacheKey, includeNSFW: incNSFWFlag),
               !cached.page.items.isEmpty {
                let cachedItems = cached.page.items
                let cachedWorks: [CatalogWork]
                if cached.page.works.isEmpty {
                    cachedWorks = await Task.detached(priority: .userInitiated) {
                        CatalogWorkGrouper.group(items: cachedItems, sourceID: sourceID)
                    }.value
                } else {
                    cachedWorks = cached.page.works
                }
                guard !Task.isCancelled else { return }
                var st = browseStates[key] ?? SourceBrowseState()
                st.items = cachedItems
                st.works = cachedWorks
                st.currentPage = 1
                st.hasNextPage = cached.page.hasNextPage
                st.isLoading = false
                st.isStreamingPartial = false
                st.errorMessage = nil
                for item in cachedItems {
                    registerTransientSearchItem(sourceID: sourceID, item: item)
                }
                browseStates[key] = st
                paintedCache = true
                if !pendingSplitCatalogIDs.contains(sourceID.rawValue),
                   let sIdx = sources.firstIndex(where: { $0.id == sourceID }),
                   sources[sIdx].catalog.isEmpty {
                    sources[sIdx].catalog = cachedItems
                    invalidateSourceCaches(for: sourceID)
                }
                markSourceHealthy(sourceID, itemCount: cachedItems.count)
                let covers = cachedItems.compactMap(\.coverURL).prefix(12)
                CoverImagePipeline.prefetch(urls: Array(covers), maxPixelSize: 360)
                WorkDetailPrefetchCoordinator.shared.preflightIdleTopWorks(source: src, works: cachedWorks, limit: 4)
                if !cached.isStale {
                    activeBrowseTasks.removeValue(forKey: key)
                    return
                }
            } else {
                // Keep stale items visible while loading so switching tabs/genres NEVER flashes a blank screen!
                var st = browseStates[key] ?? SourceBrowseState()
                st.currentPage = 1
                st.isLoading = true
                browseStates[key] = st
            }
        }

        let partialCallback: (@Sendable ([CatalogItem], Bool) async -> Void)?
        if !paintedCache {
            partialCallback = { [weak self] partialItems, _ in
                guard !partialItems.isEmpty else { return }
                let mergedPartial: ([CatalogItem], [CatalogWork]) = await Task.detached(priority: .userInitiated) {
                    var merged = existingItems
                    if reset {
                        merged = partialItems
                    } else {
                        var seen = Set(merged.map(\.id))
                        for item in partialItems where seen.insert(item.id).inserted {
                            merged.append(item)
                        }
                    }
                    let works = CatalogWorkGrouper.group(items: merged, sourceID: sourceID)
                    return (merged, works)
                }.value
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    var st = self.browseStates[key] ?? SourceBrowseState()
                    st.items = mergedPartial.0
                    st.works = mergedPartial.1
                    st.isStreamingPartial = true
                    if mergedPartial.0.count >= 8 {
                        st.isLoading = false
                    }
                    for item in partialItems {
                        self.registerTransientSearchItem(sourceID: sourceID, item: item)
                    }
                    self.browseStates[key] = st
                }
            }
        } else {
            partialCallback = nil
        }

        // Join any in-flight predictive Page N+1 prefetch first, then consume it in 0ms!
        if !reset, let inFlightPrefetch = activePrefetchTasks[key] {
            await inFlightPrefetch.value
            guard !Task.isCancelled else { return }
        }
        let result: CatalogPageResult
        if !reset,
           let prefetched = await BrowsePageCache.shared.takePrefetchedPage(
            sourceID: sourceID.rawValue,
            upstreamID: upCacheKey,
            sort: chosenSort,
            genreSlug: genreCacheKey,
            includeNSFW: incNSFWFlag,
            page: targetPage
           ) {
            result = prefetched
        } else {
            result = await UpstreamRunner.fetchCatalogPage(
                source: src,
                sort: chosenSort,
                page: targetPage,
                genres: chosenGenres,
                genreMatchAll: matchAll,
                includeNSFW: incNSFWFlag,
                upstreamIDs: upstreamIDs,
                onPartialBatch: partialCallback
            )
        }
        guard !Task.isCancelled else { return }

        // Compute deduplicated items + grouped CatalogWorks strictly off-MainActor!
        let groupedPayload: (mergedItems: [CatalogItem], works: [CatalogWork]) = await Task.detached(priority: .userInitiated) {
            var merged = existingItems
            if reset {
                merged = result.items
            } else {
                var seen = Set(merged.map(\.id))
                for item in result.items where seen.insert(item.id).inserted {
                    merged.append(item)
                }
            }
            let works = CatalogWorkGrouper.group(items: merged, sourceID: sourceID)
            return (merged, works)
        }.value
        guard !Task.isCancelled else { return }

        if reset && !result.items.isEmpty {
            await BrowsePageCache.shared.set(
                sourceID: sourceID.rawValue,
                upstreamID: upCacheKey,
                sort: chosenSort,
                genreSlug: genreCacheKey,
                includeNSFW: incNSFWFlag,
                items: groupedPayload.mergedItems,
                works: groupedPayload.works,
                hasNextPage: result.hasNextPage
            )
        }

        var st = browseStates[key] ?? SourceBrowseState()
        st.isLoading = false
        st.isStreamingPartial = false
        if reset && chosenGenres.isEmpty && targetPage == 1 && result.items.isEmpty && !paintedCache,
           (activeUpstreamIDsBySource[sourceID.rawValue] ?? []).isEmpty,
           upstreamIDs.count == 1,
           let failedID = upstreamIDs.first,
           (failedBrowseUpstreamsBySource[sourceID.rawValue]?.count ?? 0) < 3 {
            failedBrowseUpstreamsBySource[sourceID.rawValue, default: []].insert(failedID)
            let nextUps = effectiveUpstreamIDs(for: src)
            if !nextUps.isEmpty && nextUps != upstreamIDs {
                st.errorMessage = nil
                browseStates[key] = st
                activeBrowseTasks.removeValue(forKey: key)
                autoFailoverGeneration &+= 1
                loadBrowseTab(sourceID: sourceID, upstreamIDs: nextUps, sort: chosenSort, reset: true)
                return
            }
        }
        if !reset && result.items.isEmpty {
            // Stop infinite bottom-scroll pagination loop (`IMG_5427.jpeg`) without thrashing `errorMessage` over existing items!
            st.hasNextPage = false
        } else if let err = result.error, result.items.isEmpty {
            if !paintedCache {
                st.errorMessage = err
            }
        } else if reset && chosenGenres.isEmpty && result.items.isEmpty && result.error == nil {
            if !paintedCache {
                let activeName: String = {
                    if upstreamIDs.count == 1,
                       let uid = upstreamIDs.first,
                       let up = src.upstreams.first(where: { $0.id == uid }) {
                        return up.displayTitle
                    }
                    return src.name
                }()
                st.errorMessage = "Nguồn \(activeName) hiện không trả về danh sách trang chủ. Bấm Thử lại hoặc Mở Web để kiểm tra."
            }
        } else if !result.items.isEmpty || !paintedCache {
            if !result.items.isEmpty {
                for id in upstreamIDs {
                    failedBrowseUpstreamsBySource[sourceID.rawValue]?.remove(id)
                }
                if !pendingSplitCatalogIDs.contains(sourceID.rawValue),
                   let sIdx = sources.firstIndex(where: { $0.id == sourceID }),
                   sources[sIdx].catalog.isEmpty {
                    sources[sIdx].catalog = groupedPayload.mergedItems
                    invalidateSourceCaches(for: sourceID)
                }
                markSourceHealthy(sourceID, itemCount: groupedPayload.mergedItems.count)
                if reset {
                    WorkDetailPrefetchCoordinator.shared.preflightIdleTopWorks(source: src, works: groupedPayload.works, limit: 4)
                }
            }
            st.items = groupedPayload.mergedItems
            st.works = groupedPayload.works
            for item in result.items {
                registerTransientSearchItem(sourceID: sourceID, item: item)
            }
            st.currentPage = max(targetPage, result.nextPage - 1)
            st.hasNextPage = result.hasNextPage
            st.errorMessage = nil
            let covers = result.items.compactMap(\.coverURL).prefix(12)
            CoverImagePipeline.prefetch(urls: Array(covers), maxPixelSize: 360)
        }
        browseStates[key] = st
        activeBrowseTasks.removeValue(forKey: key)
    }

    func loadNextBrowsePage(sourceID: SourceID, upstreamID: String? = nil) {
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        loadNextBrowsePage(sourceID: sourceID, upstreamIDs: ids)
    }

    func loadNextBrowsePage(sourceID: SourceID, upstreamIDs: Set<String>) {
        let st = browseState(for: sourceID, upstreamIDs: upstreamIDs)
        guard st.hasNextPage, !st.isLoading else { return }
        loadBrowseTab(sourceID: sourceID, upstreamIDs: upstreamIDs, reset: false)
    }

    func prefetchNextBrowsePageIfNeeded(
        sourceID: SourceID,
        upstreamID: String? = nil,
        currentIndex: Int,
        totalCount: Int
    ) {
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        prefetchNextBrowsePageIfNeeded(sourceID: sourceID, upstreamIDs: ids, currentIndex: currentIndex, totalCount: totalCount)
    }

    /// Predictive Page `N+1` prefetch triggered when the user scrolls past 50% of the current grid,
    /// so reaching the bottom appends the next page in ~0ms with zero spinner wait!
    func prefetchNextBrowsePageIfNeeded(
        sourceID: SourceID,
        upstreamIDs: Set<String>,
        currentIndex: Int,
        totalCount: Int
    ) {
        guard totalCount >= 6, currentIndex >= totalCount / 2 else { return }
        let key = browseStateKey(sourceID: sourceID, upstreamIDs: upstreamIDs)
        let st = browseStates[key] ?? SourceBrowseState()
        guard st.hasNextPage, !st.isLoading, activePrefetchTasks[key] == nil else { return }
        let incNSFW = effectiveShowNSFW(for: sourceID)
        guard let src = source(byID: sourceID),
              UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: incNSFW, upstreamIDs: upstreamIDs) else { return }
        let nextPage = st.currentPage + 1
        let chosenSort = st.sort
        let chosenGenres = st.selectedGenres
        let matchAll = st.genreMatchAll
        let upCacheKey: String? = upstreamIDs.isEmpty ? nil : upstreamIDs.sorted().joined(separator: ",")
        let genreCacheKey: String? = chosenGenres.isEmpty
            ? nil
            : "\(matchAll ? "all:" : "any:")\(chosenGenres.map(\.slug).sorted().joined(separator: ","))"

        activePrefetchTasks[key] = Task(priority: .utility) { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.activePrefetchTasks.removeValue(forKey: key)
                }
            }
            if await BrowsePageCache.shared.hasPrefetchedPage(
                sourceID: sourceID.rawValue,
                upstreamID: upCacheKey,
                sort: chosenSort,
                genreSlug: genreCacheKey,
                includeNSFW: incNSFW,
                page: nextPage
            ) {
                return
            }
            let res = await UpstreamRunner.fetchCatalogPage(
                source: src,
                sort: chosenSort,
                page: nextPage,
                genres: chosenGenres,
                genreMatchAll: matchAll,
                includeNSFW: incNSFW,
                upstreamIDs: upstreamIDs
            )
            guard !Task.isCancelled, !res.items.isEmpty else { return }
            await BrowsePageCache.shared.storePrefetchedPage(
                sourceID: sourceID.rawValue,
                upstreamID: upCacheKey,
                sort: chosenSort,
                genreSlug: genreCacheKey,
                includeNSFW: incNSFW,
                page: nextPage,
                result: res
            )
            let covers = Array(res.items.compactMap(\.coverURL).prefix(8))
            if !covers.isEmpty {
                await MainActor.run {
                    CoverImagePipeline.prefetch(urls: covers, maxPixelSize: 360)
                }
            }
        }
    }

    /// High-speed off-MainActor work search ranked strictly by keyword accuracy (NOT grouped by source),
    /// indexing static catalogs + live-browsed works + cached search items, with optional in-genre and media-kind filtering.
    func fastSearchWorks(
        query: String,
        scopeSourceIDs: Set<String>? = nil,
        scopeUpstreamID: String? = nil,
        scopeUpstreamIDs: Set<String> = [],
        genres: Set<String> = [],
        genreMatchAll: Bool = false,
        kindFilter: MediaKind? = nil,
        limit: Int = 120
    ) async -> [(SourceID, CatalogWork)] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let pool: [SourceManifest]
        if let scope = scopeSourceIDs, !scope.isEmpty {
            pool = visibleSources.filter { scope.contains($0.id.rawValue) }
        } else {
            pool = visibleSources
        }
        guard !pool.isEmpty else { return [] }

        var readyEntries: [SourceSearchEntry] = []
        var missingSpecs: [(key: String, stamp: CatalogVersionStamp, sourceID: SourceID, sourceName: String, cachedWorks: [CatalogWork]?, rawItems: [CatalogItem])] = []
        let poolIDs = Set(pool.map(\.id.rawValue))
        let sourceNameMap = Dictionary(uniqueKeysWithValues: pool.map { ($0.id.rawValue, $0.name) })

        for source in pool {
            let key = source.id.rawValue
            let stamp = catalogStamp(for: source)
            if let hit = searchIndexCache[key], hit.stamp == stamp {
                readyEntries.append(contentsOf: hit.entries)
            } else {
                let cached = (workGroupCache[key]?.stamp == stamp) ? workGroupCache[key]?.works : nil
                missingSpecs.append((key, stamp, source.id, source.name, cached, cached == nil ? source.catalog : []))
            }
        }

        // Also include live-browsed works and previously fetched transient items in scoped sources
        var dynamicWorksBySource: [(SourceID, String, [CatalogWork])] = []
        var seenDynKeys = Set<String>()
        for (bKey, bState) in browseStates where !bState.works.isEmpty {
            let sidRaw = String(bKey.split(separator: "|", maxSplits: 1).first ?? "")
            guard poolIDs.contains(sidRaw), let sName = sourceNameMap[sidRaw] else { continue }
            let fresh = bState.works.filter { seenDynKeys.insert("\(sidRaw)::\($0.id)").inserted }
            if !fresh.isEmpty {
                dynamicWorksBySource.append((SourceID(rawValue: sidRaw), sName, fresh))
            }
        }
        var transientGrouped: [String: [CatalogItem]] = [:]
        for (tKey, tItem) in transientSearchItems {
            let parts = tKey.components(separatedBy: "::")
            guard parts.count >= 2, poolIDs.contains(parts[0]) else { continue }
            transientGrouped[parts[0], default: []].append(tItem)
        }
        for (sidRaw, items) in transientGrouped {
            guard let sName = sourceNameMap[sidRaw] else { continue }
            let sid = SourceID(rawValue: sidRaw)
            let works = CatalogWorkGrouper.group(items: items, sourceID: sid).filter {
                seenDynKeys.insert("\(sidRaw)::\($0.id)").inserted
            }
            if !works.isEmpty {
                dynamicWorksBySource.append((sid, sName, works))
            }
        }

        let readySnapshot = readyEntries
        let missingSnapshot = missingSpecs
        let dynSnapshot = dynamicWorksBySource
        var mergedUpstreamFilter: Set<String> = (scopeSourceIDs?.count == 1) ? scopeUpstreamIDs : []
        if (scopeSourceIDs?.count == 1), let upID = scopeUpstreamID, !upID.isEmpty {
            mergedUpstreamFilter.insert(upID)
        }
        let upstreamFilter = mergedUpstreamFilter
        let genresFilter = genres
        let builtAndFiltered: (built: [(key: String, stamp: CatalogVersionStamp, entries: [SourceSearchEntry])], hits: [(SourceID, CatalogWork)]) = await Task.detached(priority: .userInitiated) {
            var built: [(key: String, stamp: CatalogVersionStamp, entries: [SourceSearchEntry])] = []
            var allEntries = readySnapshot
            for spec in missingSnapshot {
                let works = spec.cachedWorks ?? CatalogWorkGrouper.group(items: spec.rawItems, sourceID: spec.sourceID)
                let entries = AppModel.buildSearchEntries(sourceID: spec.sourceID, sourceName: spec.sourceName, works: works)
                built.append((spec.key, spec.stamp, entries))
                allEntries.append(contentsOf: entries)
            }
            for (sid, sName, dynWorks) in dynSnapshot {
                let dynEntries = AppModel.buildSearchEntries(sourceID: sid, sourceName: sName, works: dynWorks)
                allEntries.append(contentsOf: dynEntries)
            }
            let needle = SearchRelevanceScorer.fold(trimmed)
            guard !needle.isEmpty else { return (built, []) }
            let tokens = needle.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            var scored: [(score: Int, titleLen: Int, sourceID: SourceID, work: CatalogWork)] = []
            var seenWorkKeys = Set<String>()
            for entry in allEntries {
                let dedupeKey = "\(entry.sourceID.rawValue)::\(entry.work.id)"
                guard seenWorkKeys.insert(dedupeKey).inserted else { continue }
                if let kindFilter, entry.work.kind != kindFilter {
                    continue
                }
                if !upstreamFilter.isEmpty {
                    let matchesSite = upstreamFilter.contains { upID in
                        AppModel.itemMatchesUpstream(entry.work.primaryItem, upstreamID: upID)
                            || entry.work.episodes.contains { AppModel.itemMatchesUpstream($0, upstreamID: upID) }
                    }
                    if !matchesSite { continue }
                }
                if !genresFilter.isEmpty {
                    let okGenre = SearchRelevanceScorer.matchesGenres(
                        workGenres: entry.work.genres,
                        workTags: entry.work.tags,
                        selectedGenres: genresFilter,
                        matchAll: genreMatchAll
                    )
                    if !okGenre { continue }
                }
                // Fast pre-check before structured field-weighted scoring
                var anyTokenHit = false
                for token in tokens where entry.foldedHaystack.contains(token) {
                    anyTokenHit = true
                    break
                }
                guard anyTokenHit else { continue }
                if let ann = SearchRelevanceScorer.score(
                    query: trimmed,
                    title: entry.work.title,
                    subtitle: entry.work.subtitle,
                    creators: entry.creators,
                    genres: entry.work.genres,
                    tags: entry.work.tags,
                    episodeTitles: entry.episodeTitles
                ) {
                    scored.append((ann.score, entry.work.title.count, entry.sourceID, entry.work))
                }
            }
            scored.sort { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                if lhs.titleLen != rhs.titleLen { return lhs.titleLen < rhs.titleLen }
                return lhs.work.title.localizedStandardCompare(rhs.work.title) == .orderedAscending
            }
            let top = scored.prefix(limit).map { ($0.sourceID, $0.work) }
            return (built, Array(top))
        }.value

        for item in builtAndFiltered.built {
            searchIndexCache[item.key] = (item.stamp, item.entries)
        }
        return builtAndFiltered.hits
    }

    /// Finds all local works (catalog + live-browsed + transient) attributed to a creator name (`author`, `director`, `cast`, `singer`, `studio`).
    func localWorksForCreator(
        name: String,
        role: CreatorRole?,
        kind: MediaKind? = nil,
        scopeSourceIDs: Set<String>? = nil
    ) -> [(SourceID, CatalogWork)] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let pool: [SourceManifest]
        if let scope = scopeSourceIDs, !scope.isEmpty {
            pool = visibleSources.filter { scope.contains($0.id.rawValue) }
        } else {
            pool = visibleSources
        }
        let poolIDs = Set(pool.map(\.id.rawValue))
        var seen = Set<String>()
        var hits: [(score: Int, sourceID: SourceID, work: CatalogWork)] = []

        func consider(sourceID: SourceID, work: CatalogWork) {
            if let kind, work.kind != kind { return }
            let key = "\(sourceID.rawValue)::\(work.id)"
            guard seen.insert(key).inserted else { return }
            let creators = work.allCreators
            guard SearchRelevanceScorer.matchesCreator(queryName: trimmed, creators: creators) else { return }
            let exactRole = role.map { r in creators.contains(where: { $0.role == r && SearchRelevanceScorer.fold($0.name).contains(SearchRelevanceScorer.fold(trimmed)) }) } ?? false
            hits.append((exactRole ? 2 : 1, sourceID, work))
        }

        for (_, hydrated) in hydratedWorkMetadata {
            guard poolIDs.contains(hydrated.sourceID.rawValue) else { continue }
            consider(sourceID: hydrated.sourceID, work: hydrated)
        }
        for cachedWork in WorkDetailCache.allSyncCachedWorks() {
            guard poolIDs.contains(cachedWork.sourceID.rawValue) else { continue }
            consider(sourceID: cachedWork.sourceID, work: cachedWork)
        }
        for src in pool {
            for w in groupedWorks(for: src) {
                consider(sourceID: src.id, work: w)
            }
        }
        for (bKey, bState) in browseStates where !bState.works.isEmpty {
            let sidRaw = String(bKey.split(separator: "|", maxSplits: 1).first ?? "")
            guard poolIDs.contains(sidRaw) else { continue }
            let sid = SourceID(rawValue: sidRaw)
            for w in bState.works {
                consider(sourceID: sid, work: w)
            }
        }
        for (tKey, tItem) in transientSearchItems {
            let parts = tKey.components(separatedBy: "::")
            guard parts.count >= 2, poolIDs.contains(parts[0]) else { continue }
            let sid = SourceID(rawValue: parts[0])
            consider(sourceID: sid, work: CatalogWorkGrouper.buildWork(from: [tItem], sourceID: sid))
        }
        hits.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.work.title.localizedStandardCompare(rhs.work.title) == .orderedAscending
        }
        return hits.map { ($0.sourceID, $0.work) }
    }

    func liveSearchableSources(scopeSourceIDs: Set<String>? = nil) -> [SourceManifest] {
        let pool: [SourceManifest]
        if let scope = scopeSourceIDs, !scope.isEmpty {
            pool = visibleSources.filter { scope.contains($0.id.rawValue) }
        } else {
            pool = visibleSources
        }
        return pool.filter { $0.hasLiveAPISearch(includeNSFW: effectiveShowNSFW(for: $0.id)) }
    }

    nonisolated private static func filterLiveSearchItems(
        _ rawItems: [CatalogItem],
        genres: Set<String>,
        matchAll: Bool
    ) -> [CatalogItem] {
        guard !genres.isEmpty else { return rawItems }
        let strict = rawItems.filter { item in
            SearchRelevanceScorer.matchesGenres(
                workGenres: item.genres,
                workTags: item.tags,
                selectedGenres: genres,
                matchAll: matchAll
            )
        }
        let hasAnyGenreMetadata = rawItems.contains { !$0.genres.isEmpty || !$0.tags.isEmpty }
        return hasAnyGenreMetadata ? strict : rawItems
    }

    func liveSearchAPI(
        _ query: String,
        scopeSourceIDs: Set<String>? = nil,
        scopeUpstreamID: String? = nil,
        scopeUpstreamIDs: Set<String> = [],
        genres: Set<String> = [],
        genreMatchAll: Bool = false,
        creatorRole: CreatorRole? = nil,
        onPartialBatch: (@MainActor ([(SourceID, CatalogItem)]) -> Void)? = nil
    ) async -> (hits: [(SourceID, CatalogItem)], errors: [String]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], []) }
        let targets = liveSearchableSources(scopeSourceIDs: scopeSourceIDs)
        guard !targets.isEmpty else { return ([], []) }

        let nsfwByID = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, effectiveShowNSFW(for: $0.id)) })
        let scopedSingleSource = scopeSourceIDs?.count == 1
        var resolvedUpstreamIDs: Set<String> = scopedSingleSource ? scopeUpstreamIDs : []
        if scopedSingleSource, let scopeUpstreamID, !scopeUpstreamID.isEmpty {
            resolvedUpstreamIDs.insert(scopeUpstreamID)
        }
        let genreObjects: [SourceGenre] = genres.sorted().map { name in
            let slug = GenreSlugHelper.slugify(name)
            return SourceGenre(id: slug, name: name, slug: slug)
        }
        var allHits: [(SourceID, CatalogItem)] = []
        var errors: [String] = []
        final class MainActorBatchRelay: @unchecked Sendable {
            let handler: @MainActor ([(SourceID, CatalogItem)]) -> Void
            init(_ handler: @escaping @MainActor ([(SourceID, CatalogItem)]) -> Void) {
                self.handler = handler
            }
        }
        let batchRelay: MainActorBatchRelay? = onPartialBatch.map { MainActorBatchRelay($0) }
        await withTaskGroup(of: (SourceID, [CatalogItem], String?).self) { group in
            for source in targets {
                let incNSFW = nsfwByID[source.id] ?? showNSFWContent
                let upIDsFilter = resolvedUpstreamIDs
                let sid = source.id
                let genresSnap = genres
                let matchAllSnap = genreMatchAll
                group.addTask { [weak self] in
                    let upstreamPartial: (@Sendable ([CatalogItem]) async -> Void)?
                    if let batchRelay {
                        upstreamPartial = { partialItems in
                            let filtered = AppModel.filterLiveSearchItems(
                                partialItems,
                                genres: genresSnap,
                                matchAll: matchAllSnap
                            )
                            guard !filtered.isEmpty else { return }
                            await MainActor.run {
                                var batch: [(SourceID, CatalogItem)] = []
                                batch.reserveCapacity(filtered.count)
                                for item in filtered {
                                    self?.registerTransientSearchItem(sourceID: sid, item: item)
                                    batch.append((sid, item))
                                }
                                batchRelay.handler(batch)
                            }
                        }
                    } else {
                        upstreamPartial = nil
                    }

                    let res = await UpstreamRunner.search(
                        source: source,
                        query: trimmed,
                        page: 1,
                        includeNSFW: incNSFW,
                        upstreamIDs: upIDsFilter,
                        genres: genreObjects,
                        genreMatchAll: matchAllSnap,
                        creatorRole: creatorRole,
                        onPartialBatch: upstreamPartial
                    )
                    let finalFiltered = AppModel.filterLiveSearchItems(
                        res.items,
                        genres: genresSnap,
                        matchAll: matchAllSnap
                    )
                    return (sid, finalFiltered, res.error)
                }
            }
            for await (sid, items, err) in group {
                if !items.isEmpty {
                    var batch: [(SourceID, CatalogItem)] = []
                    batch.reserveCapacity(items.count)
                    for item in items {
                        registerTransientSearchItem(sourceID: sid, item: item)
                        let pair = (sid, item)
                        allHits.append(pair)
                        batch.append(pair)
                    }
                    onPartialBatch?(batch)
                }
                if let err, !err.isEmpty {
                    errors.append(err)
                }
            }
        }
        return (allHits, errors)
    }

    // MARK: - Multi-Provider AI Manager (Open Minis Architecture)

    nonisolated static let builtInLocalTextProviderID = "localai.text.offline"
    nonisolated static let builtInLocalMeineVoicesProviderID = "localai.meine-voices"
    nonisolated static let builtInLocalStudio5ProviderID = "localai.studio5"
    nonisolated static let builtInLocalKorvaProviderID = "localai.korva"
    nonisolated static let builtInLocalTTSProviderID = "localai.ttsvn"
    nonisolated static let builtInLocalVieNeuProviderID = "localai.vieneu"

    nonisolated static func isSyntheticBuiltInLocalProviderID(_ id: String) -> Bool {
        id == builtInLocalTextProviderID
            || id == builtInLocalMeineVoicesProviderID
            || id == builtInLocalStudio5ProviderID
            || id == builtInLocalKorvaProviderID
            || id == builtInLocalTTSProviderID
            || id == builtInLocalVieNeuProviderID
    }

    func upsertAIProvider(_ instance: AIProviderInstance, setActiveIfFirst: Bool) {
        if Self.isSyntheticBuiltInLocalProviderID(instance.id) {
            // Never persist synthetic built-in `localai.*` rows as duplicate zombie entries in `aiProviders`
            let trimmedVoice = instance.ttsVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedVoice.isEmpty {
                LocalAIModelManager.shared.preferredLocalTTSVoice = trimmedVoice
            }
            if setActiveIfFirst {
                if instance.hasTextCapability && activeAIProviderID == nil {
                    activeAIProviderID = instance.id
                }
                if instance.hasSpeechCapability && activeTTSProviderID == nil {
                    activeTTSProviderID = instance.id
                }
            }
            syncActiveAIProviderToGateway()
            persistSoon()
            return
        }
        if let idx = aiProviders.firstIndex(where: { $0.id == instance.id }) {
            aiProviders[idx] = instance
        } else {
            aiProviders.append(instance)
        }
        if setActiveIfFirst {
            if instance.hasTextCapability && activeAIProviderID == nil {
                activeAIProviderID = instance.id
            }
            if instance.hasSpeechCapability && activeTTSProviderID == nil {
                activeTTSProviderID = instance.id
            }
        }
        syncActiveAIProviderToGateway()
        persistSoon()
    }

    func deleteAIProvider(_ id: String) {
        aiProviders.removeAll { $0.id == id }
        AIProviderSecretVault.delete(instanceID: id)
        if activeAIProviderID == id {
            activeAIProviderID = textCapableAIProviders.first?.id
        }
        if activeTTSProviderID == id {
            activeTTSProviderID = ttsCapableAIProviders.first?.id
        }
        syncActiveAIProviderToGateway()
        persistSoon()
    }

    func selectActiveAIProvider(_ id: String) {
        guard textCapableAIProviders.contains(where: { $0.id == id }) || aiProviders.contains(where: { $0.id == id }) else { return }
        activeAIProviderID = id
        syncActiveAIProviderToGateway()
        persistSoon()
    }

    nonisolated static func inferredMediaKind(for up: UpstreamDescriptor) -> MediaKind? {
        let cfg = up.config
        if let raw = cfg["defaultKind"]?.string ?? cfg["mediaKind"]?.string ?? cfg["kind"]?.string,
           let parsed = MediaKind.parseFlexible(raw) {
            return parsed
        }
        switch up.kind {
        case .mangadex, .cuutruyen, .otruyen, .hentaiPark, .suwayomi:
            return .manga
        case .wpManga:
            return (cfg["isAnime"]?.bool == true) ? .cinema : .manga
        case .iptvM3U, .xtreamCodes, .stremioAddon, .torrServer:
            return .cinema
        case .meineMusic, .podcastRSS:
            return .music
        case .opds:
            return .novel
        case .rest, .scraper, .graphql:
            let endpoint = (up.primaryEndpointURL ?? "").lowercased()
            if endpoint.contains("phimapi") || endpoint.contains("kkphim") || endpoint.contains("ophim") || endpoint.contains("nguonc") {
                return .cinema
            }
            if endpoint.contains("tytnovel") || endpoint.contains("truyenfull") || endpoint.contains("metruyen") {
                return .novel
            }
            if endpoint.contains("otruyen") || endpoint.contains("mangadex") || endpoint.contains("cuutruyen") {
                return .manga
            }
            return nil
        case .vbookJS:
            if let pt = cfg["pluginType"]?.string?.lowercased() {
                if pt.contains("comic") || pt.contains("manga") { return .manga }
                if pt.contains("video") || pt.contains("movie") || pt.contains("anime") { return .cinema }
                if pt.contains("audio") || pt.contains("music") { return .music }
                return .novel
            }
            return nil
        case .vaxJS:
            if let vt = (cfg["type"]?.string ?? cfg["category"]?.string)?.uppercased() {
                if vt.contains("NOVEL") { return .novel }
                if vt.contains("SHORT") { return .shorts }
                return .cinema
            }
            return nil
        default:
            return nil
        }
    }

    func selectActiveTTSProvider(_ id: String) {
        guard ttsCapableAIProviders.contains(where: { $0.id == id }) || aiProviders.contains(where: { $0.id == id }) else { return }
        activeTTSProviderID = id
        persistSoon()
    }

    func gatewayConfig(for instance: AIProviderInstance, forSpeech: Bool = false) -> AIGatewayConfig {
        if instance.vendor == .localOnDevice {
            let resolvedModel: String
            if forSpeech {
                resolvedModel = instance.effectiveSpeechModel.isEmpty ? "ttsvn-vits" : instance.effectiveSpeechModel
            } else {
                resolvedModel = instance.effectiveTextModel.isEmpty ? "apple-nmt-local" : instance.effectiveTextModel
            }
            let voice = instance.ttsVoiceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? LocalAIModelManager.shared.preferredLocalTTSVoice
                : instance.ttsVoiceID
            return AIGatewayConfig(
                provider: .localOnDevice,
                baseURL: instance.baseURL,
                model: resolvedModel,
                apiKey: "",
                deepLApiKey: aiConfig.deepLApiKey,
                ttsVoiceID: voice,
                useBearerAuth: false,
                appendV1Suffix: false
            )
        }
        let secret = AIProviderSecretVault.load(instanceID: instance.id)
        let cred = secret.effectiveCredential(for: instance.authMode)
        let useBearer = (instance.authMode == .oauthPKCE || instance.authMode == .oauthDeviceCode || instance.authMode == .manualBearer)
            && !(instance.vendor == .openRouter && secret.accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let resolvedKind: ProviderKind = {
            guard instance.vendor == .localTTS else { return instance.vendor.gatewayKind }
            let lower = instance.baseURL.lowercased()
            if lower.contains(":5000") || lower.contains("piper") || lower.contains("/api/tts") {
                return .localPiper
            }
            if lower.contains(":8020") || lower.contains("xtts") || lower.contains("tts_to_audio") {
                return .localXTTS
            }
            return .localKokoro
        }()
        let resolvedModel: String
        if forSpeech {
            let speech = instance.effectiveSpeechModel
            if !speech.isEmpty {
                resolvedModel = speech
            } else if resolvedKind == .gemini || resolvedKind == .antigravity {
                resolvedModel = "gemini-2.5-flash-preview-tts"
            } else {
                resolvedModel = instance.selectedModel
            }
        } else {
            resolvedModel = instance.effectiveTextModel
        }
        let useResponses = !forSpeech && (instance.vendor == .openAI && instance.authMode == .oauthPKCE)
        return AIGatewayConfig(
            provider: resolvedKind,
            baseURL: instance.baseURL,
            model: resolvedModel,
            apiKey: cred,
            deepLApiKey: aiConfig.deepLApiKey,
            ttsVoiceID: instance.ttsVoiceID,
            useBearerAuth: useBearer,
            appendV1Suffix: instance.appendV1Suffix,
            azureHeaderMode: instance.azureHeaderMode,
            customUserAgent: instance.customUserAgent,
            useResponsesAPI: useResponses,
            cloudProjectID: instance.cloudProjectID,
            chatgptAccountID: instance.oauthAccountID,
            copilotHeaders: instance.vendor == .githubCopilot
        )
    }

    /// Model-first: any enabled provider exposing at least one text model — ALWAYS including built-in On-Device Local AI!
    var textCapableAIProviders: [AIProviderInstance] {
        var out = aiProviders.filter {
            $0.isEnabled && $0.hasTextCapability && !Self.isSyntheticBuiltInLocalProviderID($0.id)
        }
        if !out.contains(where: { $0.vendor == .localOnDevice }) {
            out.append(
                AIProviderInstance(
                    id: Self.builtInLocalTextProviderID,
                    label: "AI Cục bộ (Dịch & Xử lý Offline)",
                    vendor: .localOnDevice,
                    authMode: .keyless,
                    isEnabled: true,
                    baseURL: "localai://ondevice",
                    appendV1Suffix: false,
                    selectedModel: "apple-nmt-local",
                    selectedSpeechModel: "ttsvn-vits",
                    ttsVoiceID: LocalAIModelManager.shared.preferredLocalTTSVoice
                )
            )
        }
        return out
    }

    /// Model-first: any enabled provider exposing at least one speech/audio model — ALWAYS surfacing downloaded On-Device Local AI TTS models & Giọng Meine!
    var ttsCapableAIProviders: [AIProviderInstance] {
        var out = aiProviders.filter {
            $0.isEnabled && $0.hasSpeechCapability && !Self.isSyntheticBuiltInLocalProviderID($0.id)
        }
        let localMgr = LocalAIModelManager.shared
        let preferredVoice = localMgr.preferredLocalTTSVoice
        let hasTTSVN = localMgr.hasAnyInstalledTTSVNVoice
        let hasStudio5 = localMgr.installedPackIDs.contains("piper-vi-studio-5")
        let hasVieNeu = localMgr.installedPackIDs.contains("vieneu-tts-v3-nano")
        let hasKorva = localMgr.installedPackIDs.contains("korva-tts-onnx") || localMgr.hasAnyInstalledKorvaVoice
        let hasMeineVoices = localMgr.hasAnyInstalledVoicePack

        let defaultMeineVoiceID: String = {
            if let canonical = LocalAIModelCatalog.canonicalMeineVoicePackID(
                for: preferredVoice,
                extraPacks: localMgr.userImportedVoicePacks
            ), localMgr.installedVoicePackIDs.contains(canonical) {
                return LocalAIModelCatalog.meineVoiceToken(for: canonical)
            }
            if let sel = localMgr.selectedCustomVoicePackID, localMgr.installedVoicePackIDs.contains(sel) {
                return LocalAIModelCatalog.meineVoiceToken(for: sel)
            }
            if let firstInstalled = localMgr.allAvailableVoicePacks.first(where: { localMgr.installedVoicePackIDs.contains($0.id) }) {
                return LocalAIModelCatalog.meineVoiceToken(for: firstInstalled.id)
            }
            return LocalAIModelCatalog.meineVoiceToken(for: "voice-tiktok-vi")
        }()

        let defaultStudio5VoiceID: String = {
            if let canonical = LocalAIModelCatalog.canonicalStudio5Voice(for: preferredVoice) {
                return "studio:\(canonical.id)"
            }
            return "studio:\(LocalAIModelCatalog.studio5Voices[0].id)"
        }()

        let defaultKorvaVoiceID: String = {
            if let canonical = LocalAIModelCatalog.canonicalKorvaVoiceID(for: preferredVoice),
               localMgr.installedKorvaVoiceIDs.contains(canonical) {
                return "korva:\(canonical)"
            }
            if localMgr.installedKorvaVoiceIDs.contains("ngoc_huyen") {
                return "korva:ngoc_huyen"
            }
            let first = localMgr.installedKorvaVoiceIDs.sorted().first ?? "ngoc_huyen"
            return "korva:\(first)"
        }()

        let meineVoicesInstance = AIProviderInstance(
            id: Self.builtInLocalMeineVoicesProviderID,
            label: hasMeineVoices ? "Giọng Meine (Nắng · Mưa · Offline)" : "Giọng Meine (Nắng · Mưa · Tải rời)",
            vendor: .localOnDevice,
            authMode: .keyless,
            isEnabled: true,
            baseURL: "localai://meine-voices",
            appendV1Suffix: false,
            selectedModel: "meine-clone-tts",
            selectedSpeechModel: "meine-clone-tts",
            ttsVoiceID: defaultMeineVoiceID
        )

        let studio5Instance = AIProviderInstance(
            id: Self.builtInLocalStudio5ProviderID,
            label: "AI Cục bộ — Studio 5 Giọng (257h Offline)",
            vendor: .localOnDevice,
            authMode: .keyless,
            isEnabled: true,
            baseURL: "localai://studio5",
            appendV1Suffix: false,
            selectedModel: "piper-studio5",
            selectedSpeechModel: "piper-studio5",
            ttsVoiceID: defaultStudio5VoiceID
        )

        let korvaInstance = AIProviderInstance(
            id: Self.builtInLocalKorvaProviderID,
            label: "AI Cục bộ — KorvaTTS (44.1kHz Offline)",
            vendor: .localOnDevice,
            authMode: .keyless,
            isEnabled: true,
            baseURL: "localai://korva",
            appendV1Suffix: false,
            selectedModel: "korva-tts",
            selectedSpeechModel: "korva-tts",
            ttsVoiceID: defaultKorvaVoiceID
        )

        let vieNeuInstance = AIProviderInstance(
            id: Self.builtInLocalVieNeuProviderID,
            label: "AI Cục bộ — VieNeu-TTS v3 (24kHz Offline)",
            vendor: .localOnDevice,
            authMode: .keyless,
            isEnabled: true,
            baseURL: "localai://vieneu",
            appendV1Suffix: false,
            selectedModel: "vieneu-v3-nano",
            selectedSpeechModel: "vieneu-v3-nano",
            ttsVoiceID: LocalAIModelCatalog.canonicalVieNeuVoiceName(for: preferredVoice) ?? LocalAIModelCatalog.vieNeuNanoVoices[0]
        )

        let ttsvnLabel: String
        if hasTTSVN {
            ttsvnLabel = "AI Cục bộ — TTSVN Offline"
        } else if hasMeineVoices || hasStudio5 || hasKorva || hasVieNeu {
            ttsvnLabel = "AI Cục bộ — TTSVN (Tải giọng lẻ)"
        } else {
            ttsvnLabel = "AI Cục bộ — TTSVN Offline"
        }
        let ttsvnInstance = AIProviderInstance(
            id: Self.builtInLocalTTSProviderID,
            label: ttsvnLabel,
            vendor: .localOnDevice,
            authMode: .keyless,
            isEnabled: true,
            baseURL: "localai://ttsvn",
            appendV1Suffix: false,
            selectedModel: "ttsvn-vits",
            selectedSpeechModel: "ttsvn-vits",
            ttsVoiceID: LocalAIModelCatalog.canonicalTTSVNVoiceID(for: preferredVoice) ?? "viet_thao"
        )

        // Prioritize installed local engines first so newly downloaded models/voices become ready immediately,
        // while keeping "Giọng Meine" cleanly separated as its own dedicated TTS group.
        var installedLocal: [AIProviderInstance] = []
        var downloadableLocal: [AIProviderInstance] = []

        if hasMeineVoices {
            installedLocal.append(meineVoicesInstance)
        } else {
            downloadableLocal.append(meineVoicesInstance)
        }
        if hasStudio5 {
            installedLocal.append(studio5Instance)
        }
        if hasKorva {
            installedLocal.append(korvaInstance)
        }
        if hasVieNeu {
            installedLocal.append(vieNeuInstance)
        }
        if hasTTSVN {
            installedLocal.append(ttsvnInstance)
        } else {
            downloadableLocal.append(ttsvnInstance)
        }

        for candidate in installedLocal + downloadableLocal {
            if !out.contains(where: { $0.id == candidate.id }) {
                out.append(candidate)
            }
        }
        return out
    }

    var activeTTSProviderInstance: AIProviderInstance? {
        if let ttsID = activeTTSProviderID,
           let inst = ttsCapableAIProviders.first(where: { $0.id == ttsID }) {
            return inst
        }
        return ttsCapableAIProviders.first
    }

    func activeTTSGatewayConfig(voiceOverride: String? = nil) -> AIGatewayConfig {
        var cfg: AIGatewayConfig
        if let inst = activeTTSProviderInstance {
            cfg = gatewayConfig(for: inst, forSpeech: true)
            if inst.vendor != .localOnDevice {
                scheduleOAuthRefreshIfExpiring(for: inst)
            }
        } else {
            cfg = aiConfig
        }
        let explicit = (voiceOverride ?? novelAIVoiceOverride).trimmingCharacters(in: .whitespacesAndNewlines)
        if !explicit.isEmpty {
            if cfg.provider == .localOnDevice {
                // Only apply override when it belongs to an authentic Local AI voice (auto-ignore stale OpenAI "nova"/"alloy")
                let userPacks = LocalAIModelManager.shared.userImportedVoicePacks
                if let meineID = LocalAIModelCatalog.canonicalMeineVoicePackID(for: explicit, extraPacks: userPacks) {
                    cfg.ttsVoiceID = LocalAIModelCatalog.meineVoiceToken(for: meineID)
                } else if let korvaID = LocalAIModelCatalog.canonicalKorvaVoiceID(for: explicit) {
                    cfg.ttsVoiceID = "korva:\(korvaID)"
                } else if LocalAIModelCatalog.canonicalTTSVNVoiceID(for: explicit) != nil
                    || LocalAIModelCatalog.canonicalVieNeuVoiceName(for: explicit) != nil {
                    cfg.ttsVoiceID = explicit
                }
            } else {
                cfg.ttsVoiceID = explicit
            }
        }
        return cfg
    }

    func ensureFreshActiveTTSConfig(voiceOverride: String? = nil, forceRefresh: Bool = false) async -> AIGatewayConfig {
        guard let inst = activeTTSProviderInstance else {
            var cfg = await ensureFreshActiveAIConfig(forceRefresh: forceRefresh)
            let explicit = (voiceOverride ?? novelAIVoiceOverride).trimmingCharacters(in: .whitespacesAndNewlines)
            if !explicit.isEmpty { cfg.ttsVoiceID = explicit }
            return cfg
        }
        if inst.vendor == .localOnDevice {
            return activeTTSGatewayConfig(voiceOverride: voiceOverride)
        }
        let targetID = inst.id
        let secret = AIProviderSecretVault.load(instanceID: targetID)
        let shouldAttempt = forceRefresh
            || ((inst.authMode == .oauthPKCE || inst.authMode == .oauthDeviceCode)
                && (inst.tokenExpiresAt == nil || (inst.tokenExpiresAt?.timeIntervalSinceNow ?? 0) < 300)
                && !secret.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        if shouldAttempt {
            if let refreshed = try? await AIProviderOAuthSession.shared.refreshTokenIfNeeded(for: inst, secret: secret, force: forceRefresh || inst.tokenExpiresAt == nil) {
                AIProviderSecretVault.save(refreshed.secret, instanceID: targetID)
                if let idx = aiProviders.firstIndex(where: { $0.id == targetID }) {
                    aiProviders[idx].tokenExpiresAt = refreshed.expiresAt
                    if let nextBase = refreshed.resolvedBaseURL, !nextBase.isEmpty {
                        aiProviders[idx].baseURL = nextBase
                    }
                    persistSoon()
                }
            }
        }
        return activeTTSGatewayConfig(voiceOverride: voiceOverride)
    }

    func syncActiveAIProviderToGateway(persistToKeychain: Bool = true) {
        let active = textCapableAIProviders.first(where: { $0.id == activeAIProviderID })
            ?? aiProviders.first(where: { $0.id == activeAIProviderID })
        if let active {
            aiConfig = gatewayConfig(for: active, forSpeech: false)
            applyAIConfig(persistToKeychain: persistToKeychain)
            if active.vendor != .localOnDevice {
                scheduleOAuthRefreshIfExpiring(for: active)
            }
        }
    }

    private func scheduleOAuthRefreshIfExpiring(for instance: AIProviderInstance) {
        guard let exp = instance.tokenExpiresAt, exp.timeIntervalSinceNow < 300 else { return }
        let targetID = instance.id
        let secret = AIProviderSecretVault.load(instanceID: targetID)
        guard !secret.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if let refreshed = try await AIProviderOAuthSession.shared.refreshTokenIfNeeded(for: instance, secret: secret) {
                    AIProviderSecretVault.save(refreshed.secret, instanceID: targetID)
                    if let idx = self.aiProviders.firstIndex(where: { $0.id == targetID }) {
                        self.aiProviders[idx].tokenExpiresAt = refreshed.expiresAt
                        if let nextBase = refreshed.resolvedBaseURL, !nextBase.isEmpty {
                            self.aiProviders[idx].baseURL = nextBase
                        }
                        self.persistSoon()
                        if self.activeAIProviderID == targetID {
                            self.aiConfig = self.gatewayConfig(for: self.aiProviders[idx], forSpeech: false)
                            self.applyAIConfig()
                        }
                    }
                }
            } catch let err as AIGatewayError {
                if case .httpError(let code, let msg) = err, (code == 400 || code == 401) {
                    if let idx = self.aiProviders.firstIndex(where: { $0.id == targetID }) {
                        self.aiProviders[idx].tokenExpiresAt = nil
                        self.persistSoon()
                    }
                    self.showError(msg)
                }
            } catch {
                // Transient offline errors keep the existing refresh token intact for the next online request.
            }
        }
    }

    func ensureFreshActiveAIConfig(forceRefresh: Bool = false) async -> AIGatewayConfig {
        guard let activeID = activeAIProviderID else {
            return aiConfig
        }
        if let localInst = textCapableAIProviders.first(where: { $0.id == activeID && $0.vendor == .localOnDevice }) {
            let cfg = gatewayConfig(for: localInst, forSpeech: false)
            if aiConfig != cfg {
                aiConfig = cfg
                applyAIConfig(persistToKeychain: false)
            }
            return cfg
        }
        guard let inst = aiProviders.first(where: { $0.id == activeID }) else {
            return aiConfig
        }
        let secret = AIProviderSecretVault.load(instanceID: activeID)
        let shouldAttempt = forceRefresh
            || ((inst.authMode == .oauthPKCE || inst.authMode == .oauthDeviceCode)
                && (inst.tokenExpiresAt == nil || (inst.tokenExpiresAt?.timeIntervalSinceNow ?? 0) < 300)
                && !secret.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        if shouldAttempt {
            do {
                if let refreshed = try await AIProviderOAuthSession.shared.refreshTokenIfNeeded(for: inst, secret: secret, force: forceRefresh || inst.tokenExpiresAt == nil) {
                    AIProviderSecretVault.save(refreshed.secret, instanceID: activeID)
                    if let idx = aiProviders.firstIndex(where: { $0.id == activeID }) {
                        aiProviders[idx].tokenExpiresAt = refreshed.expiresAt
                        if let nextBase = refreshed.resolvedBaseURL, !nextBase.isEmpty {
                            aiProviders[idx].baseURL = nextBase
                        }
                        persistSoon()
                        aiConfig = gatewayConfig(for: aiProviders[idx], forSpeech: false)
                        applyAIConfig()
                    }
                }
            } catch {
                // Keep existing config so gateway surfaces exact error transparently if still failing
            }
        }
        return aiConfig
    }

    func applyAIConfig(persistToKeychain: Bool = true) {
        let config = aiConfig
        Task { await AIGatewayClient.shared.setConfig(config) }
        if persistToKeychain, let data = try? JSONEncoder().encode(aiConfig) {
            KeychainStore.set(data, account: "ai.gateway")
        }
    }

    // MARK: - Persistence & Encrypted Private Vault

    private var pendingSplitCatalogIDs: Set<String> = []

    func loadPersisted() {
        guard !didLoad else { return }
        didLoad = true

        let dir = supportDir()
        let sourcesDir = dir.appendingPathComponent("sources", isDirectory: true)
        var deferredCatalogIDs: [String] = []

        // Phase 1 (Synchronous, <15ms): Load tiny library.json + ONLY the active home source's split catalog for Frame-1 paint.
        if let data = try? Data(contentsOf: dir.appendingPathComponent("library.json")),
           let blob = try? JSONDecoder().decode(LibraryBlob.self, from: data) {
            let defaultsActiveID = UserDefaults.standard.string(forKey: Self.activeHomeSourceDefaultsKey)
            activeHomeSourceID = defaultsActiveID ?? blob.activeHomeSourceID
            isMergedHome = blob.isMergedHome ?? false
            mergedTemplate = blob.mergedTemplate ?? .shelf
            mergedSourceIDs = Set(blob.mergedSourceIDs ?? [])

            do {
                let decoder = JSONDecoder()
                let isSplit = blob.splitSourceCatalogs == true
                var migratedSources = blob.sources
                let primaryID = activeHomeSourceID ?? migratedSources.first?.id.rawValue

                if isSplit {
                    for idx in migratedSources.indices {
                        let sid = migratedSources[idx].id.rawValue
                        if sid == primaryID {
                            let catURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: sid)).json")
                            let catFileSize = (try? catURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                            if catFileSize > 0 && catFileSize <= 262_144,
                               let catData = try? Data(contentsOf: catURL),
                               let items = try? decoder.decode([CatalogItem].self, from: catData) {
                                migratedSources[idx].catalog = items
                            } else if catFileSize > 262_144 {
                                pendingSplitCatalogIDs.insert(sid)
                                let targetSID = migratedSources[idx].id
                                Task.detached(priority: .userInitiated) { [weak self] in
                                    guard let catData = try? Data(contentsOf: catURL),
                                          let items = try? JSONDecoder().decode([CatalogItem].self, from: catData) else { return }
                                    await MainActor.run { [weak self] in
                                        guard let self else { return }
                                        self.pendingSplitCatalogIDs.remove(sid)
                                        if let liveIdx = self.sources.firstIndex(where: { $0.id == targetSID }),
                                           self.sources[liveIdx].catalog.isEmpty {
                                            self.sources[liveIdx].catalog = items
                                            self.invalidateSourceCaches(for: targetSID)
                                        }
                                    }
                                }
                            }
                            lastPersistedSourceVersion[sid] = sourceCatalogVersions[sid] ?? 0
                        } else {
                            deferredCatalogIDs.append(sid)
                            pendingSplitCatalogIDs.insert(sid)
                            lastPersistedSourceVersion[sid] = sourceCatalogVersions[sid] ?? 0
                        }
                    }
                } else {
                    // Migrate legacy monolithic library.json catalogs cleanly into split per-source files on next save
                    for idx in migratedSources.indices {
                        let repaired = MediaFolderGrouper.repairLegacyCatalog(
                            migratedSources[idx].catalog,
                            sourceID: migratedSources[idx].id.rawValue
                        )
                        migratedSources[idx].catalog = repaired
                        dirtySourceIDs.insert(migratedSources[idx].id.rawValue)
                    }
                }

                // Legacy demo cleanup (v5.28: NEVER auto-inject built-in KKPhim or Keiyoushi sources!)
                let migratedDefaultsKey = "meine.migratedDefaults.v513"
                if !UserDefaults.standard.bool(forKey: migratedDefaultsKey) {
                    migratedSources.removeAll { $0.id.rawValue == "meine.demo" }
                    pendingSplitCatalogIDs.remove("meine.demo")
                    deferredCatalogIDs.removeAll { $0 == "meine.demo" }
                    removedSourceIDs.remove("meine.demo")
                    dirtySourceIDs.remove("meine.demo")

                    let demoCatURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: "meine.demo")).json")
                    if FileManager.default.fileExists(atPath: demoCatURL.path) {
                        try? FileManager.default.removeItem(at: demoCatURL)
                    }
                    if activeHomeSourceID == "meine.demo" ||
                        (activeHomeSourceID != nil && !migratedSources.contains(where: { $0.id.rawValue == activeHomeSourceID })) {
                        let nextActive = migratedSources.first?.id.rawValue
                        activeHomeSourceID = nextActive
                        if let nextActive {
                            UserDefaults.standard.set(nextActive, forKey: Self.activeHomeSourceDefaultsKey)
                        } else {
                            UserDefaults.standard.removeObject(forKey: Self.activeHomeSourceDefaultsKey)
                        }
                    }
                    UserDefaults.standard.set(true, forKey: migratedDefaultsKey)
                }

                // One-time v5.19 migration: upgrade default Keiyoushi packs (`meine.manga.verified-bundle`,
                // `keiyoushi.meine.manga`) to Web-first v5.19 — 4 live-verified Vietnamese manga web sites
                // enabled first (Dưa Leo Truyện dualeotruyenxm.com, Nhật Truyện nhattruyenqq.com, NetTruyen
                // nettruyenviet10.com, TruyệnQQ truyenqqko.com), with broken/ISP-blocked APIs (MangaDex VI/EN,
                // Cứu Truyện) temporarily disabled (`enabled: false`), and clear stale pattern/mirror caches!
                let migratedV519Key = "meine.migratedDefaults.v519"
                if !UserDefaults.standard.bool(forKey: migratedV519Key) {
                    WebViewCookieBridge.purgeForbiddenSharedCookies()
                    let freshKei = MeineStarterSources.keiyoushiDefaultManga()
                    let deadLegacyIDs: Set<String> = [
                        "keiyoushi-otruyen-vi",
                        "keiyoushi-truyengg-web",
                        "manga-otruyen-vi",
                        "manga-cuutruyen-vi",
                        "manga-mangadex-vi",
                        "manga-mangadex-en"
                    ]
                    let keiyoushiPackIDs: Set<String> = [
                        "meine.manga.verified-bundle",
                        "keiyoushi.meine.manga"
                    ]
                    for idx in migratedSources.indices where keiyoushiPackIDs.contains(migratedSources[idx].id.rawValue) {
                        let existing = migratedSources[idx]
                        let keiSID = existing.id.rawValue
                        let freshIDs = Set(freshKei.upstreams.map(\.id))
                        let customUserUpstreams = existing.upstreams.filter { up in
                            !deadLegacyIDs.contains(up.id)
                                && !up.id.hasPrefix("manga-")
                                && !freshIDs.contains(up.id)
                        }
                        migratedSources[idx].upstreams = freshKei.upstreams + customUserUpstreams
                        migratedSources[idx].version = freshKei.version
                        migratedSources[idx].design = freshKei.design
                        migratedSources[idx].catalog = []
                        deferredCatalogIDs.removeAll { $0 == keiSID }
                        pendingSplitCatalogIDs.remove(keiSID)
                        let keiSplitURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: keiSID)).json")
                        if FileManager.default.fileExists(atPath: keiSplitURL.path) {
                            try? FileManager.default.removeItem(at: keiSplitURL)
                        }
                        dirtySourceIDs.insert(keiSID)
                    }

                    // Upgrade legacy `.rest` MangaDex / Cứu Truyện upstreams, drop dead OTruyen from `curated-api`,
                    // and temporarily disable `.otruyen` on multi-site web bundles (`mihon.bundle.*`) that have working `.wpManga` sites
                    for sIdx in migratedSources.indices {
                        let sid = migratedSources[sIdx].id.rawValue
                        let hasWorkingWebManga = migratedSources[sIdx].upstreams.contains { $0.kind == .wpManga && $0.enabled }
                        var changed = false
                        var newUps: [UpstreamDescriptor] = []
                        for var up in migratedSources[sIdx].upstreams {
                            if sid == "meine.manga.curated-api" && up.kind == .otruyen {
                                changed = true
                                continue
                            }
                            if sid.hasPrefix("mihon.bundle.") && hasWorkingWebManga && up.kind == .otruyen && up.enabled {
                                up.enabled = false
                                changed = true
                            }
                            let cfg = up.config
                            let candidateURL = (cfg["listURL"]?.string ?? cfg["baseURL"]?.string ?? cfg["url"]?.string ?? "")
                                .replacingOccurrences(of: "{", with: "")
                                .replacingOccurrences(of: "}", with: "")
                            let lowerURL = candidateURL.lowercased()
                            let host = URL(string: candidateURL)?.host?.lowercased() ?? ""
                            if up.kind == .rest && (host == "mangadex.org" || host.hasSuffix(".mangadex.org") || lowerURL.contains("api.mangadex.org")) {
                                var obj = cfg.object ?? [:]
                                obj["baseURL"] = .string(LiveMangaSourceEngine.normalizedMangaDexAPIBase(candidateURL))
                                if obj["lang"]?.string?.isEmpty != false {
                                    obj["lang"] = .string((lowerURL.contains("=en") && !lowerURL.contains("=vi")) ? "en" : "vi")
                                }
                                up.kind = .mangadex
                                up.config = .object(obj)
                                changed = true
                            } else if up.kind == .mangadex {
                                let norm = LiveMangaSourceEngine.normalizedMangaDexAPIBase(cfg["baseURL"]?.string)
                                if cfg["baseURL"]?.string != norm {
                                    var obj = cfg.object ?? [:]
                                    obj["baseURL"] = .string(norm)
                                    up.config = .object(obj)
                                    changed = true
                                }
                            } else if up.kind == .cuutruyen || (up.kind == .rest && host.contains("cuutruyen")) {
                                var obj = cfg.object ?? [:]
                                obj["baseURL"] = .string(LiveMangaSourceEngine.normalizedCuuTruyenAPIBase(candidateURL.isEmpty ? nil : candidateURL))
                                obj["mirrors"] = .array([.string("https://hetcuutruyen.net/api/v2")])
                                up.kind = .cuutruyen
                                up.config = .object(obj)
                                changed = true
                            }
                            newUps.append(up)
                        }
                        if changed {
                            migratedSources[sIdx].upstreams = newUps
                            migratedSources[sIdx].catalog = []
                            deferredCatalogIDs.removeAll { $0 == sid }
                            pendingSplitCatalogIDs.remove(sid)
                            dirtySourceIDs.insert(sid)
                        }
                    }

                    UserDefaults.standard.set(true, forKey: "meine.migratedDefaults.v515")
                    UserDefaults.standard.set(true, forKey: "meine.migratedDefaults.v516")
                    UserDefaults.standard.set(true, forKey: "meine.migratedDefaults.v517")
                    UserDefaults.standard.set(true, forKey: "meine.migratedDefaults.v518")
                    UserDefaults.standard.set(true, forKey: migratedV519Key)
                    UserDefaults.standard.set(false, forKey: "meine.migratedDefaults.v519.cachePurged")
                    scheduleDebouncedPersist()
                }

                // One-time v5.27 migration: rebrand persisted Vax bundles -> Meine (keeping stable SourceIDs
                // `vax.meine.{novel,movie,anime,short}` intact so progress/bookmarks stay 100% preserved),
                // rewrite `/sources/vax/` -> `/sources/meine/`, and purge stale browse caches.
                let migratedV527Key = "meine.migratedRebrand.v527"
                if !UserDefaults.standard.bool(forKey: migratedV527Key) {
                    let rebrandIDs: Set<String> = [
                        Self.defaultVaxNovelBundleID.rawValue,
                        Self.defaultVaxMovieBundleID.rawValue,
                        Self.defaultVaxAnimeBundleID.rawValue,
                        Self.defaultVaxShortBundleID.rawValue,
                        Self.defaultVaxTVBundleID.rawValue
                    ]
                    var rebrandedSIDs: [String] = []
                    for sIdx in migratedSources.indices {
                        let sid = migratedSources[sIdx].id.rawValue
                        var changed = false
                        if rebrandIDs.contains(sid) || migratedSources[sIdx].name.hasPrefix("Vax ") || migratedSources[sIdx].name.hasPrefix("VAX ") {
                            let newName = migratedSources[sIdx].name
                                .replacingOccurrences(of: "VAX ", with: "Meine ")
                                .replacingOccurrences(of: "Vax ", with: "Meine ")
                            if newName != migratedSources[sIdx].name {
                                migratedSources[sIdx].name = newName
                                changed = true
                            }
                            if var design = migratedSources[sIdx].design {
                                var designChanged = false
                                if let eyebrow = design.eyebrow {
                                    let newEyebrow = eyebrow
                                        .replacingOccurrences(of: "VAX ·", with: "MEINE ·")
                                        .replacingOccurrences(of: "Vax ·", with: "MEINE ·")
                                    if newEyebrow != eyebrow {
                                        design.eyebrow = newEyebrow
                                        designChanged = true
                                    }
                                }
                                if let tagline = design.tagline {
                                    let newTagline = tagline
                                        .replacingOccurrences(of: "VAX", with: "Meine")
                                        .replacingOccurrences(of: "Vax", with: "Meine")
                                    if newTagline != tagline {
                                        design.tagline = newTagline
                                        designChanged = true
                                    }
                                }
                                if designChanged {
                                    migratedSources[sIdx].design = design
                                    changed = true
                                }
                            }
                        }
                        var updatedUps = migratedSources[sIdx].upstreams
                        var upsChanged = false
                        for uIdx in updatedUps.indices where updatedUps[uIdx].kind == .vaxJS {
                            if var obj = updatedUps[uIdx].config.object {
                                var cfgMod = false
                                for k in ["scriptURL", "repoRawBase"] {
                                    if let val = obj[k]?.string, val.contains("/sources/vax/") {
                                        obj[k] = .string(val.replacingOccurrences(of: "/sources/vax/", with: "/sources/meine/"))
                                        cfgMod = true
                                    }
                                }
                                if cfgMod {
                                    updatedUps[uIdx].config = .object(obj)
                                    upsChanged = true
                                }
                            }
                            if let upName = updatedUps[uIdx].name, (upName.hasPrefix("Vax ") || upName.hasPrefix("VAX ")) {
                                updatedUps[uIdx].name = upName
                                    .replacingOccurrences(of: "VAX ", with: "Meine ")
                                    .replacingOccurrences(of: "Vax ", with: "Meine ")
                                upsChanged = true
                            }
                        }
                        if upsChanged {
                            migratedSources[sIdx].upstreams = updatedUps
                            changed = true
                        }
                        if changed {
                            migratedSources[sIdx].catalog = []
                            deferredCatalogIDs.removeAll { $0 == sid }
                            pendingSplitCatalogIDs.remove(sid)
                            let splitURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: sid)).json")
                            if FileManager.default.fileExists(atPath: splitURL.path) {
                                try? FileManager.default.removeItem(at: splitURL)
                            }
                            dirtySourceIDs.insert(sid)
                            rebrandedSIDs.append(sid)
                        }
                    }
                    if !rebrandedSIDs.isEmpty {
                        let toPurge = rebrandedSIDs
                        Task {
                            for sid in toPurge {
                                await BrowsePageCache.shared.clear(sourceID: sid)
                            }
                        }
                    }
                    UserDefaults.standard.set(true, forKey: migratedV527Key)
                    scheduleDebouncedPersist()
                }
                sources = migratedSources
                rebuildSourceIndex()
            }
            progressByKey = Dictionary(blob.progress.map { (progressKey($0.ref), $0) }, uniquingKeysWith: { lhs, rhs in
                lhs.updatedAt >= rhs.updatedAt ? lhs : rhs
            })
            recentSnapshotsCache = nil
            vault = blob.vault
            publicCollections = blob.publicCollections ?? []
            contexts = Dictionary(blob.contexts.map { ($0.storyID, $0) }, uniquingKeysWith: { _, latest in latest })
            // Lazy-load translated_chapters.json only when novel reading/translation accesses it.
            if let inlineTranslated = blob.translatedChapters, !inlineTranslated.isEmpty {
                translatedChapters = inlineTranslated
                translatedChaptersDirty = true
                translatedChaptersLoaded = true
            }
            translatedChapterIDs = Set(blob.translatedChapterIDs ?? [])
            pendingBackgroundTranslations = blob.pendingBackgroundTranslations ?? []
            if !blob.presets.isEmpty {
                let hasRichLibrary = blob.presets.contains(where: { !$0.pronounRules.isEmpty && !$0.summary.isEmpty })
                if hasRichLibrary {
                    presets = blob.presets
                } else {
                    let legacyDefaultIDs: Set<String> = ["tien-hiep", "do-thi", "co-trang", "ky-ao"]
                    let userCustom = blob.presets.filter { !legacyDefaultIDs.contains($0.id) }
                    presets = AIPresetTemplate.defaultLibrary() + userCustom
                }
            }
            phoneticRules = blob.phoneticRules ?? []
            customFonts = blob.customFonts ?? []
            theme.background = blob.background
            if let fName = blob.customFontName { theme.customFontName = fName }
            if let lName = blob.lyricFontName { theme.lyricFontName = lName }
            if let metal = blob.metallicFinish { theme.metallicFinish = metal }
            if let tpl = blob.themeUITemplate { theme.uiTemplate = tpl }
            if let hb = blob.homeBackdropMode { theme.homeBackdropMode = hb }
            if let hp = blob.homeEffectPalette { theme.homeEffectPalette = hp }
            if let hwBlur = blob.homeWallpaperBlur { theme.homeWallpaperBlur = min(max(hwBlur, 0.0), 32.0) }
            if let go = blob.glassOpacity { theme.glassOpacity = min(max(go, 0.0), 1.0) }
            if let gf = blob.glassFrost { theme.glassFrost = gf }
            theme.glassTintHex = blob.glassTintHex
            if let studio = blob.uiStudio { theme.uiStudio = studio }
            if let savedWidgets = blob.musicWidgets { musicWidgets = savedWidgets }
            if let markers = blob.seriesSkipMarkers { seriesSkipMarkers = markers }
            if let cam = blob.cinemaAudioMode { cinemaAudioMode = cam }
            if let cvb = blob.cinemaVolumeBoost { cinemaVolumeBoost = min(max(cvb, 1.0), 3.0) }
            if let cpd = blob.cinemaPreampDB { cinemaPreampDB = min(max(cpd, -12.0), 12.0) }
            if let svb = blob.shortsVolumeBoost { shortsVolumeBoost = min(max(svb, 1.0), 3.0) }
            if let spd = blob.shortsPreampDB { shortsPreampDB = min(max(spd, -12.0), 12.0) }
            if let apd = blob.audioPreampDB { audioPreampDB = min(max(apd, -12.0), 12.0) }
            if let avb = blob.audioVolumeBoost { audioVolumeBoost = min(max(avb, 1.0), 3.0) }
            if let hlsAd = blob.cinemaHLSAdBlockEnabled { cinemaHLSAdBlockEnabled = hlsAd }
            if let biAd = blob.cinemaBurnInAdDetectEnabled { cinemaBurnInAdDetectEnabled = biAd }
            if let biAuto = blob.cinemaBurnInAutoSkip { cinemaBurnInAutoSkip = biAuto }
            if let kw = blob.cinemaCustomAdKeywords { cinemaCustomAdKeywords = kw }
            if let mask = blob.cinemaBannerMaskFraction { cinemaBannerMaskFraction = min(max(mask, 0.0), 0.18) }
            if let cPresets = blob.cinemaCustomColorPresets { cinemaCustomColorPresets = cPresets }
            if let gPreset = blob.cinemaGlobalColorPresetID, !gPreset.isEmpty { cinemaGlobalColorPresetID = gPreset }
            if let sMap = blob.cinemaSeriesColorPresetMap { cinemaSeriesColorPresetMap = sMap }
            cacheQuotaGB = blob.cacheQuotaGB
            allowBackgroundTranslate = blob.allowBackgroundTranslate
            if let providers = blob.aiProviders { aiProviders = providers }
            activeAIProviderID = blob.activeAIProviderID
            activeTTSProviderID = blob.activeTTSProviderID
            if let spatial = blob.audioSpatialMode { audioSpatialMode = spatial }
            if let speed = blob.audioSpeedPreset { audioSpeedPreset = speed }
            if let vibe = blob.audioVibeMode { audioVibeMode = vibe }
            if let cf = blob.audioCrossfade { audioCrossfade = min(max(cf, 0.0), 12.0) }
            if let rg = blob.audioReplayGainEnabled { audioReplayGainEnabled = rg }
            if let gl = blob.audioGaplessEnabled { audioGaplessEnabled = gl }
            if let al = blob.audioAmbientLayer { audioAmbientLayer = al }
            if let alv = blob.audioAmbientLevel { audioAmbientLevel = min(max(alv, 0.0), 1.0) }
            if let tpl = blob.audioPlayerTemplate { audioPlayerTemplate = tpl }
            if let lTpl = blob.audioLandscapeTemplate { audioLandscapeTemplate = lTpl }
            if let bg = blob.audioBackdropMode { audioBackdropMode = bg }
            if let cBlur = blob.audioCustomBackdropBlur { audioCustomBackdropBlur = min(max(cBlur, 0.0), 32.0) }
            if let aBlur = blob.audioArtworkBackdropBlur { audioArtworkBackdropBlur = min(max(aBlur, 0.0), 32.0) }
            if let lBlur = blob.audioLyricsBackdropBlur { audioLyricsBackdropBlur = min(max(lBlur, 0.0), 32.0) }
            if let lSync = blob.audioLyricsBlurMatchesPlayer { audioLyricsBlurMatchesPlayer = lSync }
            if let cGlob = blob.audioCustomBackdropGlobal { audioCustomBackdropGlobal = cGlob }
            if let lds = blob.audioLyricDisplayStyle { audioLyricDisplayStyle = lds }
            if let lAuto = blob.audioLyricAutoMatchFormat { audioLyricAutoMatchFormat = lAuto }
            if let lByFmt = blob.audioLyricStyleByFormat { audioLyricStyleByFormat = lByFmt }
            if let lfs = blob.audioLyricFontScale { audioLyricFontScale = min(max(lfs, 0.85), 1.35) }
            if let lAlign = blob.audioLyricAlignment { audioLyricAlignment = lAlign }
            if let lcm = blob.audioLyricEffectColorMode { audioLyricEffectColorMode = lcm }
            if let lch = blob.audioLyricEffectColorHex { audioLyricEffectColorHex = LyricEffectColorMode.normalizeHex(lch) }
            if let nAmb = blob.novelAmbientSound { novelAmbientSound = nAmb }
            if let nVol = blob.novelAmbientVolume { novelAmbientVolume = min(max(nVol, 0.0), 1.0) }
            if let nSys = blob.novelSystemVoiceID { novelSystemVoiceID = nSys }
            if let nVoice = blob.novelAIVoiceOverride { novelAIVoiceOverride = nVoice }
            if let ep = blob.audioEffectPalette { audioEffectPalette = ep }
            if let lo = blob.audioLyricOffset { audioLyricOffset = min(max(lo, -5.0), 5.0) }
            if let ldo = blob.audioLyricDeviceOffsets { audioLyricDeviceOffsets = ldo }
            if let lto = blob.audioTrackLyricOffsets { audioTrackLyricOffsets = lto }
            if let dis = blob.disabledLyricsTrackIDs { disabledLyricsTrackIDs = Set(dis) }
            if let lc = blob.audioLyricChibi { audioLyricChibi = lc }
            audioCustomChibiID = blob.audioCustomChibiID
            if let savedBands = blob.audioBands, savedBands.count == 10 { audioBands = savedBands }
            if let savedBass = blob.audioBassBoost { audioBassBoost = savedBass }
            if let am = blob.audioAutomixEnabled { audioAutomixEnabled = am }
            if let amd = blob.audioAutomixDuration { audioAutomixDuration = amd }
            if let ltl = blob.lyricTranslationLanguage { lyricTranslationLanguage = ltl }
            if let linked = blob.linkedStorageProfiles { linkedStorageProfiles = linked }
            activeLinkedStorageID = blob.activeLinkedStorageID
            CloudDriveResolver.syncLinkedProfiles(linkedStorageProfiles)
            if let dismissed = blob.dismissedDocumentsSubpaths { dismissedDocumentsSubpaths = Set(dismissed) }
            if let mt = blob.mangaTranslationSettings { mangaTranslationSettings = mt }
            isRestoringPersistence = true
            defer { isRestoringPersistence = false }
            if let sr = blob.sourceRuntimeByID { sourceRuntimeByID = sr }
            if let cd = blob.cinemaDefaults { cinemaDefaults = cd }
            if let md = blob.mangaReaderDefaults { mangaReaderDefaults = md }
            if let nd = blob.novelReaderDefaults { novelReaderDefaults = nd }
            if let sd = blob.shortsDefaults { shortsDefaults = sd }
            if let nsfw = blob.showNSFWContent { showNSFWContent = nsfw }
            if let groups = blob.customMergeGroups { customMergeGroups = groups }
            activeMergeGroupID = blob.activeMergeGroupID
            if let upMerge = blob.mergedUpstreamIDsBySource { mergedUpstreamIDsBySource = upMerge }
            if let subPresets = blob.customSubPageMergePresets { customSubPageMergePresets = subPresets }
            if let ts = blob.torrServerConfig { torrServerConfig = ts }
            if let favs = blob.favoriteLiveChannelIDs { favoriteLiveChannelIDs = Set(favs) }
            if let voice = blob.offlineTTSVoiceID { offlineTTSVoiceID = voice }
            if offlineTTSVoiceID.isEmpty, !novelSystemVoiceID.isEmpty {
                offlineTTSVoiceID = novelSystemVoiceID
            }
            if let upMap = blob.activeUpstreamIDsBySource { activeUpstreamIDsBySource = upMap }
            savedMihonRepos = blob.savedMihonRepos ?? []
            // Prune any persisted upstream selections that no longer exist, are disabled, or are lyrics/resolver-only
            for src in sources {
                let sid = src.id.rawValue
                if var sel = activeUpstreamIDsBySource[sid] {
                    let validIDs = Set(src.browsableUpstreams(includeNSFW: true).map(\.id))
                    sel.removeAll { !validIDs.contains($0) }
                    if sel.isEmpty {
                        activeUpstreamIDsBySource.removeValue(forKey: sid)
                    } else {
                        activeUpstreamIDsBySource[sid] = sel
                    }
                }
            }
            audioEngine.apply(bands: audioBands, bass: audioBassBoost)
            audioEngine.applyAudioMode(
                spatial: audioSpatialMode,
                speed: audioSpeedPreset,
                vibe: audioVibeMode,
                ambientLayer: audioAmbientLayer,
                ambientLevel: audioAmbientLevel
            )

            // One-time v5.28 Clean-Slate & Pollution Cleanup Migration — runs STRICTLY AFTER ALL blob.*
            // fields are restored so persisting NEVER clobbers progress, vault, AI providers, or theme!
            let migratedV528Key = "meine.migratedCleanSlate.v528"
            if !UserDefaults.standard.bool(forKey: migratedV528Key) {
                let cleaned = Self.cleanV528Sources(sources)
                var changed = cleaned.changed
                if cleaned.changed {
                    sources = cleaned.sources
                    for sid in cleaned.removedSourceIDs {
                        pendingSplitCatalogIDs.remove(sid)
                        deferredCatalogIDs.removeAll { $0 == sid }
                        dirtySourceIDs.remove(sid)
                        removedSourceIDs.insert(sid)
                        let splitURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: sid)).json")
                        try? FileManager.default.removeItem(at: splitURL)
                    }
                    for sid in cleaned.modifiedSourceIDs {
                        pendingSplitCatalogIDs.remove(sid)
                        deferredCatalogIDs.removeAll { $0 == sid }
                        dirtySourceIDs.insert(sid)
                        let splitURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: sid)).json")
                        try? FileManager.default.removeItem(at: splitURL)
                    }
                    let purgeIDs = Array(cleaned.removedSourceIDs.union(cleaned.modifiedSourceIDs))
                    if !purgeIDs.isEmpty {
                        Task {
                            for sid in purgeIDs {
                                await BrowsePageCache.shared.clear(sourceID: sid)
                                await SourceGenreCache.shared.clear(sourceID: sid)
                            }
                        }
                    }
                }
                let beforeRepos = savedMihonRepos.count
                savedMihonRepos.removeAll { $0.id == SavedMihonRepo.officialKeiyoushi.id }
                if savedMihonRepos.count != beforeRepos {
                    changed = true
                }
                if let active = activeHomeSourceID, !sources.contains(where: { $0.id.rawValue == active }) {
                    activeHomeSourceID = sources.first?.id.rawValue
                    if let nextActive = activeHomeSourceID {
                        UserDefaults.standard.set(nextActive, forKey: Self.activeHomeSourceDefaultsKey)
                    } else {
                        UserDefaults.standard.removeObject(forKey: Self.activeHomeSourceDefaultsKey)
                    }
                    changed = true
                }
                for src in sources {
                    let sid = src.id.rawValue
                    if var sel = activeUpstreamIDsBySource[sid] {
                        let validIDs = Set(src.browsableUpstreams(includeNSFW: true).map(\.id))
                        sel.removeAll { !validIDs.contains($0) }
                        if sel.isEmpty {
                            activeUpstreamIDsBySource.removeValue(forKey: sid)
                        } else {
                            activeUpstreamIDsBySource[sid] = sel
                        }
                    }
                }
                rebuildSourceIndex()
                UserDefaults.standard.set(true, forKey: migratedV528Key)
                if changed {
                    persistSoon(immediate: true)
                }
            }
        } else {
            UserDefaults.standard.set(true, forKey: "meine.migratedCleanSlate.v528")
            rebuildSourceIndex()
        }

        // Restore slim pinned item snapshots (Continue Watching/Reading, Vault, Playlists) so transient browse cards always open after cold restarts.
        let pinnedSnapshotsURL = dir.appendingPathComponent("pinned_item_snapshots.json")
        if let snapData = try? Data(contentsOf: pinnedSnapshotsURL),
           let decodedSnaps = try? JSONDecoder().decode([String: CatalogItem].self, from: snapData) {
            pinnedItemSnapshots = decodedSnaps
        }

        // Re-apply & register any user-customized domain overrides ("Đổi link") into VBook/Vax engines BEFORE initial browse/hydration fires!
        syncDomainOverrideRegistries()

        // Post-paint background reconciler (after 1.5s) to silently prune dead/removed plugins (e.g. 9y02, 56 -> 45 trang) from already-installed Meine vBook bundles.
        Task(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.reconcileInstalledMeineRepoBundles()
        }

        // Wipe any forbidden shared cookies (MangaDex) on startup before API calls fire (Google Drive cookies preserved!)
        WebViewCookieBridge.purgeForbiddenSharedCookies()

        if let active = selectedHomeSource {
            let activeSnap = active
            let includeNSFW = effectiveShowNSFW(for: active.id)
            let targetUps = effectiveUpstreamIDs(for: active)
            let upCacheKey: String? = targetUps.isEmpty ? nil : targetUps.sorted().joined(separator: ",")
            let shouldPurgeV519Caches = UserDefaults.standard.bool(forKey: "meine.migratedDefaults.v519")
                && !UserDefaults.standard.bool(forKey: "meine.migratedDefaults.v519.cachePurged")
            let activeUsesBrowseTabs = UpstreamRunner.supportsBrowseTabs(for: active, includeNSFW: includeNSFW, upstreamIDs: targetUps)
            let activeScopedEmpty = targetUps.isEmpty
                ? active.catalog.isEmpty
                : !active.catalog.contains { item in targetUps.contains { Self.itemMatchesUpstream(item, upstreamID: $0) } }
            // Avoid cold-start double-fetch race: browse-tab sources (KKPhim, Keiyoushi) load directly via `performBrowseTabLoad`!
            let needsHydration = active.hasDynamicUpstream && activeScopedEmpty && !activeUsesBrowseTabs
            let sid = active.id
            let key = sid.rawValue
            if needsHydration {
                hydratingSourceIDs.insert(key)
            }
            prefetchLeadingCovers(for: active, limit: 12)
            // Serialize cache purge BEFORE seeding/hydration so HomeView never races stale disk caches!
            Task(priority: .userInitiated) { [weak self] in
                if shouldPurgeV519Caches {
                    await BrowsePageCache.shared.clear(sourceID: "meine.manga.verified-bundle")
                    await BrowsePageCache.shared.clear(sourceID: "keiyoushi.meine.manga")
                    await BrowsePageCache.shared.clear(sourceID: "meine.manga.curated-api")
                    await SourceGenreCache.shared.clear(sourceID: "meine.manga.verified-bundle")
                    await SourceGenreCache.shared.clear(sourceID: "keiyoushi.meine.manga")
                    await SourceGenreCache.shared.clear(sourceID: "meine.manga.curated-api")
                    await CuuTruyenMirrorCache.shared.clearAll()
                    await WPMangaPatternCache.shared.clearAll()
                    await MirrorFailoverCache.shared.clearAll()
                    UserDefaults.standard.set(true, forKey: "meine.migratedDefaults.v517.cachePurged")
                    UserDefaults.standard.set(true, forKey: "meine.migratedDefaults.v518.cachePurged")
                    UserDefaults.standard.set(true, forKey: "meine.migratedDefaults.v519.cachePurged")
                }
                CloudHTTPAuthRegistry.shared.registerFromManifest(activeSnap)
                if !activeSnap.catalog.isEmpty, activeUsesBrowseTabs {
                    let existing = await BrowsePageCache.shared.get(
                        sourceID: activeSnap.id.rawValue,
                        upstreamID: upCacheKey,
                        sort: .popular,
                        genreSlug: nil
                    )
                    if existing == nil {
                        let scopedItems = targetUps.isEmpty
                            ? activeSnap.catalog
                            : activeSnap.catalog.filter { item in targetUps.contains { AppModel.itemMatchesUpstream(item, upstreamID: $0) } }
                        if !scopedItems.isEmpty {
                            let works = CatalogWorkGrouper.group(items: scopedItems, sourceID: activeSnap.id)
                            await BrowsePageCache.shared.set(
                                sourceID: activeSnap.id.rawValue,
                                upstreamID: upCacheKey,
                                sort: .popular,
                                genreSlug: nil,
                                items: scopedItems,
                                works: works,
                                hasNextPage: true,
                                seedAsStale: true
                            )
                        }
                    }
                }
                guard needsHydration, let self else { return }
                let online = await SourceNetworkAvailability.isOnline()
                if online {
                    await self.rehydrateSource(sid, force: false)
                } else {
                    self.hydratingSourceIDs.remove(key)
                    self.sourceHydrationErrors[key] = "Đang ngoại tuyến. Bấm Thử tải lại khi có mạng."
                }
            }
        }
        if theme.homeBackdropMode == .personalPhoto {
            theme.loadSavedHomeWallpaperAsync()
        }
        let quotaGB = cacheQuotaGB
        Task(priority: .utility) {
            await LRUDiskCache.shared.setQuota(gigabytes: quotaGB, enforceImmediately: false)
        }

        TranslationHubManager.shared.registerGatewayConfigProvider { [weak self] in
            self?.aiConfig ?? .empty
        }
        TranslationHubManager.shared.registerAsyncAIConfigProvider { [weak self] in
            await self?.ensureFreshActiveAIConfig() ?? .empty
        }
        TranslationHubManager.shared.registerSourceProvider { [weak self] sid in
            self?.source(byID: sid)
        }

        BackgroundTranslateScheduler.resumeHandler = { [weak self] in
            guard let self else { return true }
            return await self.runBackgroundTranslationQueue()
        }

        // Phase 2a (Ultra-Fast Split Catalog Hydrator, ~10-25ms): Never wait behind Keychain/Fonts before secondary sources are ready!
        let deferredIDs = deferredCatalogIDs
        self.loadingSplitCatalogIDs = Set(deferredIDs)
        if !deferredIDs.isEmpty {
            Task(priority: .userInitiated) { [weak self] in
                let loadedCatalogs: [(String, [CatalogItem])] = await Task.detached(priority: .userInitiated) {
                    await withTaskGroup(of: (String, [CatalogItem])?.self) { group in
                        let maxConcurrent = 2
                        var inFlight = 0
                        var out: [(String, [CatalogItem])] = []
                        out.reserveCapacity(deferredIDs.count)
                        for sid in deferredIDs {
                            if inFlight >= maxConcurrent {
                                if let pair = await group.next() {
                                    inFlight -= 1
                                    if let pair { out.append(pair) }
                                }
                            }
                            inFlight += 1
                            group.addTask {
                                let catURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: sid)).json")
                                guard let catData = try? Data(contentsOf: catURL),
                                      let items = try? JSONDecoder().decode([CatalogItem].self, from: catData) else {
                                    return nil
                                }
                                return (sid, items)
                            }
                        }
                        for await pair in group {
                            if let pair { out.append(pair) }
                        }
                        return out
                    }
                }.value

                guard let self else { return }
                if !loadedCatalogs.isEmpty {
                    var updatedSources = self.sources
                    var mergedForHeaders: [SourceManifest] = []
                    var anyMerged = false
                    for (sid, items) in loadedCatalogs {
                        guard self.pendingSplitCatalogIDs.remove(sid) != nil else { continue }
                        if let idx = updatedSources.firstIndex(where: { $0.id.rawValue == sid }) {
                            self.invalidateSourceCaches(for: updatedSources[idx].id, markDirty: false)
                            updatedSources[idx].catalog = items
                            self.lastPersistedSourceVersion[sid] = self.sourceCatalogVersions[sid] ?? 0
                            anyMerged = true
                            let src = updatedSources[idx]
                            if src.upstreams.contains(where: { $0.kind == .iptvM3U || $0.kind == .xtreamCodes || $0.kind == .directMedia }) {
                                mergedForHeaders.append(src)
                            }
                        }
                    }
                    if anyMerged {
                        self.sources = updatedSources
                        self.rebuildSourceIndex()
                    }
                    // Register persisted `CatalogItem.httpHeaders` for split-hydrated IPTV/DirectMedia sources immediately!
                    if !mergedForHeaders.isEmpty {
                        let headerBatch = mergedForHeaders
                        Task.detached(priority: .userInitiated) {
                            for src in headerBatch {
                                CloudHTTPAuthRegistry.shared.registerFromManifest(src)
                            }
                        }
                    }
                }
                self.pendingSplitCatalogIDs.removeAll()
                self.loadingSplitCatalogIDs.removeAll()
                self.applyV552ReenableAndHealthSelfHeal()

                // If the user switched to an empty non-browse-tab dynamic source while Phase 2a was running, hydrate it immediately.
                if let active = self.selectedHomeSource, active.hasDynamicUpstream {
                    let includeNSFW = self.effectiveShowNSFW(for: active.id)
                    let targetUps = self.effectiveUpstreamIDs(for: active)
                    let usesBrowseTabs = UpstreamRunner.supportsBrowseTabs(for: active, includeNSFW: includeNSFW, upstreamIDs: targetUps)
                    let scopedEmpty = targetUps.isEmpty
                        ? active.catalog.isEmpty
                        : !active.catalog.contains { item in targetUps.contains { Self.itemMatchesUpstream(item, upstreamID: $0) } }
                    if scopedEmpty && !usesBrowseTabs {
                        await self.rehydrateSource(active.id, force: false)
                    } else if usesBrowseTabs {
                        let bKey = self.browseStateKey(sourceID: active.id, upstreamIDs: targetUps)
                        let bState = self.browseStates[bKey]
                        if (bState?.items.isEmpty ?? true) && !(bState?.isLoading ?? false) {
                            self.loadBrowseTab(sourceID: active.id, upstreamIDs: targetUps, reset: true)
                        }
                    }
                }
                await self.upgradeLegacyExpiringCloudSourcesIfNeeded()
                Task(priority: .utility) { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    guard !Task.isCancelled, let self else { return }
                    let emptyIDs = self.sources.filter { src in
                        !self.runtimeRecord(for: src.id).isPaused
                            && src.hasDynamicUpstream
                            && src.catalog.isEmpty
                            && src.id != self.selectedHomeSource?.id
                    }.prefix(4).map(\.id)
                    for sid in emptyIDs {
                        guard !Task.isCancelled else { break }
                        if self.source(byID: sid)?.catalog.isEmpty == true {
                            _ = await self.updateSource(sid, showFeedback: false)
                        }
                    }
                }
            }
        } else {
            applyV552ReenableAndHealthSelfHeal()
            Task(priority: .utility) { [weak self] in
                await self?.upgradeLegacyExpiringCloudSourcesIfNeeded()
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard !Task.isCancelled, let self else { return }
                let emptyIDs = self.sources.filter { src in
                    !self.runtimeRecord(for: src.id).isPaused
                        && src.hasDynamicUpstream
                        && src.catalog.isEmpty
                        && src.id != self.selectedHomeSource?.id
                }.prefix(4).map(\.id)
                for sid in emptyIDs {
                    guard !Task.isCancelled else { break }
                    if self.source(byID: sid)?.catalog.isEmpty == true {
                        _ = await self.updateSource(sid, showFeedback: false)
                    }
                }
            }
        }

        // Phase 2b (Off-MainActor): Keychain secrets, local_bookmarks.json, fonts, fast cookie hydration (zero WebKit boot) & maintenance.
        let fontsSnapshot = customFonts
        let sourcesSnapshot = sources
        let bookmarksFileURL = dir.appendingPathComponent("local_bookmarks.json")
        Task(priority: .utility) { [weak self] in
            struct Phase2Payload: Sendable {
                var aiGatewayConfig: AIGatewayConfig?
                var passwords: [String: PasswordHash]?
                var pinHash: PasswordHash?
                var bookmarks: [LocalFolderBookmark]?
                var migratedBookmarksFromKeychain: Bool
            }

            let payload: Phase2Payload = await Task.detached(priority: .utility) {
                let decoder = JSONDecoder()
                let gw = KeychainStore.get(account: "ai.gateway").flatMap { try? decoder.decode(AIGatewayConfig.self, from: $0) }
                let pw = KeychainStore.get(account: "source.passwords").flatMap { try? decoder.decode([String: PasswordHash].self, from: $0) }
                let pin = KeychainStore.get(account: "vault.pin").flatMap { try? decoder.decode(PasswordHash.self, from: $0) }

                var bms: [LocalFolderBookmark]? = nil
                var migratedBMs = false
                if let bmData = try? Data(contentsOf: bookmarksFileURL),
                   let decoded = try? decoder.decode([LocalFolderBookmark].self, from: bmData) {
                    bms = decoded
                } else if let kcData = KeychainStore.get(account: "local.bookmarks"),
                          let decoded = try? decoder.decode([LocalFolderBookmark].self, from: kcData) {
                    bms = decoded
                    migratedBMs = true
                }

                CustomFontManager.registerAllSaved(fontsSnapshot)
                WebViewCookieBridge.hydrateSharedHTTPCookiesFast()
                for src in sourcesSnapshot {
                    CloudHTTPAuthRegistry.shared.registerFromManifest(src)
                }
                Task.detached(priority: .background) {
                    ThumbnailDiskCache.trimIfNeeded()
                    MangaPageDiskCache.trimIfNeeded()
                }

                return Phase2Payload(
                    aiGatewayConfig: gw,
                    passwords: pw,
                    pinHash: pin,
                    bookmarks: bms,
                    migratedBookmarksFromKeychain: migratedBMs
                )
            }.value

            guard let self else { return }

            if let config = payload.aiGatewayConfig {
                self.aiConfig = config
                Task { await AIGatewayClient.shared.setConfig(config) }
                if self.aiProviders.isEmpty && (!config.apiKey.isEmpty || config.baseURL != AIGatewayConfig.empty.baseURL) {
                    let vendor: AIProviderVendor = {
                        switch config.provider {
                        case .gemini: return .gemini
                        case .antigravity: return .antigravity
                        case .claude: return .anthropic
                        case .elevenLabs: return .elevenLabs
                        case .azureSpeech: return .azureSpeech
                        case .localPiper, .localKokoro, .localXTTS: return .localTTS
                        default: return .openAI
                        }
                    }()
                    let migrated = AIProviderInstance(
                        vendor: vendor,
                        authMode: config.apiKey.isEmpty ? .keyless : .apiKey,
                        baseURL: config.baseURL,
                        selectedModel: config.model,
                        ttsVoiceID: config.ttsVoiceID
                    )
                    AIProviderSecretVault.save(AIProviderSecret(apiKey: config.apiKey), instanceID: migrated.id)
                    self.aiProviders = [migrated]
                    self.activeAIProviderID = migrated.id
                }
            }
            if !self.aiProviders.isEmpty {
                self.syncActiveAIProviderToGateway(persistToKeychain: false)
            }
            if let map = payload.passwords {
                self.passwords = map
            }
            if let hash = payload.pinHash {
                self.privateVaultPINHash = hash
            }
            if let saved = payload.bookmarks {
                self.localBookmarks = saved
                if payload.migratedBookmarksFromKeychain {
                    self.bookmarksDirty = true
                    self.scheduleDebouncedPersist()
                }
                self.rescanLocalBookmarksAsync()
            }

            // Auto-discover user folders & media dropped into `Files › Trên iPhone của tôi › Meine › Thư viện Meine`
            await self.syncDocumentsLibrarySources(force: false)

            self.sanitizeStaleCacheCovers()
            await self.ensureTranslatedChaptersLoadedAsync()

            // Pre-warm at most 2 Drive video items for ONLY the currently visible source (no launch-time cloud storm).
            if let active = self.selectedHomeSource {
                self.prewarmLeadingDriveVideos(for: active)
                if active.catalog.contains(where: { $0.kind == .music }) {
                    self.harvestMetadataForSource(active.id)
                }
            }
        }
    }

    /// Loads `private_vault.sealed` off-MainActor at most once per launch. Never overwrites an existing sealed file if unreadable.
    @discardableResult
    private func ensureSealedPrivateCollectionsLoadedAsync() async -> Bool {
        if privateVaultLoaded { return true }
        let sealedURL = supportDir().appendingPathComponent("private_vault.sealed")
        let result: (ok: Bool, collections: [VaultCollection]?, upgradeAAD: Bool) = await Task.detached(priority: .userInitiated) {
            if !FileManager.default.fileExists(atPath: sealedURL.path) {
                return (true, nil, false)
            }
            guard let sealed = try? Data(contentsOf: sealedURL),
                  let key = try? VaultCrypto.devicePrivateVaultKey() else {
                return (false, nil, false)
            }
            let plain: Data
            var upgraded = false
            if let v2 = try? VaultCrypto.open(combined: sealed, key: key, authenticating: VaultCrypto.privateVaultAAD) {
                plain = v2
            } else if let legacy = try? VaultCrypto.open(combined: sealed, key: key) {
                plain = legacy
                upgraded = true
            } else {
                return (false, nil, false)
            }
            guard let decoded = try? JSONDecoder().decode([VaultCollection].self, from: plain) else {
                return (false, nil, false)
            }
            return (true, decoded, upgraded)
        }.value
        guard result.ok else { return false }
        if !privateVaultLoaded {
            if let decoded = result.collections {
                privateCollections = decoded
            }
            if result.upgradeAAD {
                privateVaultDirty = true
            }
            privateVaultLoaded = true
        }
        return true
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
              let key = try? VaultCrypto.devicePrivateVaultKey() else {
            return false
        }
        let plain: Data
        if let v2 = try? VaultCrypto.open(combined: sealed, key: key, authenticating: VaultCrypto.privateVaultAAD) {
            plain = v2
        } else if let legacy = try? VaultCrypto.open(combined: sealed, key: key) {
            plain = legacy
            privateVaultDirty = true // Seamlessly upgrade legacy unauthenticated seal to v2 AAD on next persist
        } else {
            return false
        }
        guard let decoded = try? JSONDecoder().decode([VaultCollection].self, from: plain) else {
            return false
        }
        privateCollections = decoded
        privateVaultLoaded = true
        return true
    }

    private func makePersistenceSnapshotAndClearDirtyFlags() -> PersistenceSnapshot {
        // Split heavy per-source catalogs out of library.json so progress/settings saves stay tiny (~15 KB).
        var stubSources: [SourceManifest] = []
        stubSources.reserveCapacity(sources.count)
        var dirtyCatalogs: [String: [CatalogItem]] = [:]

        for src in sources {
            let sid = src.id.rawValue
            let currentVer = sourceCatalogVersions[sid] ?? 0
            if !pendingSplitCatalogIDs.contains(sid) && (dirtySourceIDs.contains(sid) || lastPersistedSourceVersion[sid] != currentVer) {
                dirtyCatalogs[sid] = src.catalog
                lastPersistedSourceVersion[sid] = currentVer
            }
            var stub = src
            stub.catalog = []
            stubSources.append(stub)
        }

        let blob = LibraryBlob(
            sources: stubSources,
            splitSourceCatalogs: true,
            progress: Array(progressByKey.values),
            vault: vault,
            publicCollections: publicCollections,
            contexts: Array(contexts.values),
            translatedChapters: nil, // stored separately in translated_chapters.json for fast library saves
            translatedChapterIDs: Array(translatedChapterIDs),
            pendingBackgroundTranslations: pendingBackgroundTranslations,
            presets: presets,
            phoneticRules: phoneticRules,
            customFonts: customFonts,
            background: theme.background,
            metallicFinish: theme.metallicFinish,
            themeUITemplate: theme.uiTemplate,
            homeBackdropMode: theme.homeBackdropMode,
            homeEffectPalette: theme.homeEffectPalette,
            homeWallpaperBlur: theme.clampedHomeWallpaperBlur,
            glassOpacity: theme.glassOpacity,
            glassFrost: theme.glassFrost,
            glassTintHex: theme.glassTintHex,
            customFontName: theme.customFontName,
            lyricFontName: theme.lyricFontName,
            cacheQuotaGB: cacheQuotaGB,
            allowBackgroundTranslate: allowBackgroundTranslate,
            aiProviders: aiProviders,
            activeAIProviderID: activeAIProviderID,
            activeTTSProviderID: activeTTSProviderID,
            activeHomeSourceID: activeHomeSourceID,
            isMergedHome: isMergedHome,
            mergedTemplate: mergedTemplate,
            mergedSourceIDs: Array(mergedSourceIDs),
            audioSpatialMode: audioSpatialMode,
            audioSpeedPreset: audioSpeedPreset,
            audioVibeMode: audioVibeMode,
            audioPlayerTemplate: audioPlayerTemplate,
            audioBackdropMode: audioBackdropMode,
            audioLyricDisplayStyle: audioLyricDisplayStyle,
            audioLyricFontScale: audioLyricFontScale,
            audioEffectPalette: audioEffectPalette,
            audioLyricOffset: audioLyricOffset,
            audioLyricChibi: audioLyricChibi,
            audioCustomChibiID: audioCustomChibiID,
            audioBands: audioBands,
            audioBassBoost: audioBassBoost,
            audioAutomixEnabled: audioAutomixEnabled,
            audioAutomixDuration: audioAutomixDuration,
            lyricTranslationLanguage: lyricTranslationLanguage,
            seriesSkipMarkers: seriesSkipMarkers,
            cinemaAudioMode: cinemaAudioMode,
            cinemaVolumeBoost: cinemaVolumeBoost,
            cinemaHLSAdBlockEnabled: cinemaHLSAdBlockEnabled,
            cinemaBurnInAdDetectEnabled: cinemaBurnInAdDetectEnabled,
            cinemaBurnInAutoSkip: cinemaBurnInAutoSkip,
            cinemaCustomAdKeywords: cinemaCustomAdKeywords,
            cinemaBannerMaskFraction: cinemaBannerMaskFraction,
            cinemaCustomColorPresets: cinemaCustomColorPresets,
            cinemaGlobalColorPresetID: cinemaGlobalColorPresetID,
            cinemaSeriesColorPresetMap: cinemaSeriesColorPresetMap,
            audioLandscapeTemplate: audioLandscapeTemplate,
            audioCustomBackdropBlur: audioCustomBackdropBlur,
            audioArtworkBackdropBlur: audioArtworkBackdropBlur,
            audioLyricsBackdropBlur: audioLyricsBackdropBlur,
            audioLyricsBlurMatchesPlayer: audioLyricsBlurMatchesPlayer,
            audioCustomBackdropGlobal: audioCustomBackdropGlobal,
            novelAmbientSound: novelAmbientSound,
            novelAmbientVolume: novelAmbientVolume,
            novelSystemVoiceID: novelSystemVoiceID,
            novelAIVoiceOverride: novelAIVoiceOverride,
            audioLyricEffectColorMode: audioLyricEffectColorMode,
            audioLyricEffectColorHex: audioLyricEffectColorHex,
            linkedStorageProfiles: linkedStorageProfiles,
            activeLinkedStorageID: activeLinkedStorageID,
            dismissedDocumentsSubpaths: Array(dismissedDocumentsSubpaths),
            mangaTranslationSettings: mangaTranslationSettings,
            sourceRuntimeByID: sourceRuntimeByID,
            cinemaDefaults: cinemaDefaults,
            mangaReaderDefaults: mangaReaderDefaults,
            novelReaderDefaults: novelReaderDefaults,
            shortsDefaults: shortsDefaults,
            audioCrossfade: audioCrossfade,
            audioReplayGainEnabled: audioReplayGainEnabled,
            audioGaplessEnabled: audioGaplessEnabled,
            audioAmbientLayer: audioAmbientLayer,
            audioAmbientLevel: audioAmbientLevel,
            showNSFWContent: showNSFWContent,
            customMergeGroups: customMergeGroups,
            activeMergeGroupID: activeMergeGroupID,
            mergedUpstreamIDsBySource: mergedUpstreamIDsBySource.isEmpty ? nil : mergedUpstreamIDsBySource,
            customSubPageMergePresets: customSubPageMergePresets.isEmpty ? nil : customSubPageMergePresets,
            torrServerConfig: torrServerConfig,
            favoriteLiveChannelIDs: Array(favoriteLiveChannelIDs),
            offlineTTSVoiceID: offlineTTSVoiceID,
            activeUpstreamIDsBySource: activeUpstreamIDsBySource,
            savedMihonRepos: savedMihonRepos,
            uiStudio: theme.uiStudio,
            musicWidgets: musicWidgets,
            audioLyricAlignment: audioLyricAlignment,
            audioLyricDeviceOffsets: audioLyricDeviceOffsets.isEmpty ? nil : audioLyricDeviceOffsets,
            audioTrackLyricOffsets: audioTrackLyricOffsets.isEmpty ? nil : audioTrackLyricOffsets,
            disabledLyricsTrackIDs: disabledLyricsTrackIDs.isEmpty ? nil : Array(disabledLyricsTrackIDs),
            audioLyricAutoMatchFormat: audioLyricAutoMatchFormat,
            audioLyricStyleByFormat: audioLyricStyleByFormat.isEmpty ? nil : audioLyricStyleByFormat,
            cinemaPreampDB: cinemaPreampDB,
            shortsVolumeBoost: shortsVolumeBoost,
            shortsPreampDB: shortsPreampDB,
            audioPreampDB: audioPreampDB,
            audioVolumeBoost: audioVolumeBoost
        )

        let dir = supportDir()
        let translatedSnapshot: [String: String]? = (translatedChaptersLoaded && translatedChaptersDirty) ? translatedChapters : nil
        let privateSnapshot: [VaultCollection]? = (privateVaultLoaded && privateVaultDirty) ? privateCollections : nil
        let passwordsSnapshot: [String: PasswordHash]? = passwordsDirty ? passwords : nil
        let pinSnapshot: PasswordHash? = pinDirty ? privateVaultPINHash : nil
        let bookmarksSnapshot: [LocalFolderBookmark]? = bookmarksDirty ? localBookmarks : nil
        let pinnedItemsSnapshot: [String: CatalogItem]? = pinnedSnapshotsDirty ? pinnedItemSnapshots : nil
        let removedSnapshot = Array(removedSourceIDs)

        translatedChaptersDirty = false
        privateVaultDirty = false
        passwordsDirty = false
        pinDirty = false
        bookmarksDirty = false
        pinnedSnapshotsDirty = false
        dirtySourceIDs.removeAll()
        removedSourceIDs.removeAll()

        return PersistenceSnapshot(
            dir: dir,
            blob: blob,
            dirtySourceCatalogs: dirtyCatalogs,
            removedSourceIDs: removedSnapshot,
            translatedChapters: translatedSnapshot,
            privateCollections: privateSnapshot,
            passwords: passwordsSnapshot,
            pinHash: pinSnapshot,
            localBookmarks: bookmarksSnapshot,
            pinnedItemSnapshots: pinnedItemsSnapshot
        )
    }

    func persistImmediatelySynchronously() {
        persistDebounceTask?.cancel()
        persistDebounceTask = nil
        let payload = makePersistenceSnapshotAndClearDirtyFlags()
        PersistenceActor.writeSync(payload)
    }

    func persistSoon(immediate: Bool = false, debounceMs: UInt64 = 300) {
        persistDebounceTask?.cancel()
        if immediate {
            let payload = makePersistenceSnapshotAndClearDirtyFlags()
            persistDebounceTask = Task.detached(priority: .userInitiated) {
                await PersistenceActor.shared.write(payload)
            }
        } else {
            let delayNs = debounceMs * 1_000_000
            persistDebounceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, let self else { return }
                let payload = self.makePersistenceSnapshotAndClearDirtyFlags()
                await PersistenceActor.shared.write(payload)
            }
        }
    }

    func makeBackup(pin: String) throws -> Data {
        // Security: Only export Private Vault collections when explicitly unlocked by the user.
        let exportedCollections: [VaultCollection]
        if privateVaultUnlocked {
            _ = ensureSealedPrivateCollectionsLoaded()
            exportedCollections = publicCollections + privateCollections
        } else {
            exportedCollections = publicCollections
        }

        var exportedAISecrets: [String: AIProviderSecret]? = nil
        var exportedCloudSecrets: [String: CloudAuthCredentials]? = nil
        var exportedStorageSecrets: [String: LinkedStorageSecret]? = nil

        if includeSecretsInBackup {
            var aiMap: [String: AIProviderSecret] = [:]
            for provider in aiProviders {
                let sec = AIProviderSecretVault.load(instanceID: provider.id)
                if !sec.apiKey.isEmpty || !sec.accessToken.isEmpty || !sec.refreshToken.isEmpty {
                    aiMap[provider.id] = sec
                }
            }
            if !aiMap.isEmpty { exportedAISecrets = aiMap }

            var cloudMap: [String: CloudAuthCredentials] = [:]
            for src in sources {
                if let creds = CloudHTTPAuthRegistry.loadCredentials(forKey: src.id.rawValue), !creds.isEmpty {
                    cloudMap[src.id.rawValue] = creds
                }
            }
            if !cloudMap.isEmpty { exportedCloudSecrets = cloudMap }

            let storageMap = LinkedStorageVault.exportSecrets(for: linkedStorageProfiles.map(\.id))
            if !storageMap.isEmpty { exportedStorageSecrets = storageMap }
        }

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
            collections: exportedCollections,
            phoneticRules: phoneticRules,
            aiProviderSecrets: exportedAISecrets,
            cloudSecrets: exportedCloudSecrets,
            linkedStorageProfiles: linkedStorageProfiles.isEmpty ? nil : linkedStorageProfiles,
            linkedStorageSecrets: exportedStorageSecrets,
            activeLinkedStorageID: activeLinkedStorageID,
            themeSnapshot: ThemeBackupSnapshot(
                uiTemplateRaw: theme.uiTemplate.rawValue,
                metallicFinishRaw: theme.metallicFinish.rawValue,
                homeBackdropModeRaw: theme.homeBackdropMode.rawValue,
                glassOpacity: theme.clampedGlassOpacity,
                glassFrostRaw: theme.glassFrost.rawValue,
                glassTintHex: theme.glassTintHex,
                uiStudio: theme.uiStudio
            )
        )
        return try BackupCodec.export(payload: payload, pin: pin)
    }

    func restoreBackup(_ data: Data, pin: String, merge: Bool) throws {
        let payload = try BackupCodec.restore(data: data, pin: pin)
        if merge {
            _ = ensureSealedPrivateCollectionsLoaded()
            for source in payload.sources { importManifest(source) }
            for snapshot in payload.progress { progressByKey[progressKey(snapshot.ref)] = snapshot }
            recentSnapshotsCache = nil
            if let v = payload.vault {
                for rec in v where !vault.contains(where: { $0.id == rec.id }) { vault.append(rec) }
            }
            if let cols = payload.collections {
                for c in cols {
                    if c.isPrivate {
                        if !privateCollections.contains(where: { $0.id == c.id }) {
                            privateCollections.append(c)
                            privateVaultDirty = true
                        }
                    } else if !publicCollections.contains(where: { $0.id == c.id }) {
                        publicCollections.append(c)
                    }
                }
            }
            if let profiles = payload.linkedStorageProfiles {
                for p in profiles where !linkedStorageProfiles.contains(where: { $0.id == p.id }) {
                    linkedStorageProfiles.append(p)
                }
                if activeLinkedStorageID == nil {
                    activeLinkedStorageID = payload.activeLinkedStorageID ?? profiles.first?.id
                }
            }
        } else {
            let oldIDs = Set(sources.map(\.id.rawValue))
            let newIDs = Set(payload.sources.map(\.id.rawValue))
            for removed in oldIDs.subtracting(newIDs) {
                removedSourceIDs.insert(removed)
                activeUpstreamIDsBySource.removeValue(forKey: removed)
                CloudHTTPAuthRegistry.shared.clear(forSourceID: removed)
                CloudHTTPAuthRegistry.removeCredentials(forKey: removed)
            }
            workGroupCache.removeAll()
            itemLookupCache.removeAll()
            searchIndexCache.removeAll()
            homeMetricsCache.removeAll()
            sourceCatalogVersions.removeAll()
            lastPersistedSourceVersion.removeAll()
            pendingSplitCatalogIDs.removeAll()
            activeUpstreamIDsBySource.removeAll()
            hydratedUpstreamKeys.removeAll()
            sources = payload.sources.map { Self.scrubInlineCredentials(from: $0) }
            syncDomainOverrideRegistries()
            rebuildSourceIndex()
            for src in sources {
                CloudHTTPAuthRegistry.shared.registerFromManifest(src)
                dirtySourceIDs.insert(src.id.rawValue)
            }
            progressByKey = Dictionary(payload.progress.map { (progressKey($0.ref), $0) }, uniquingKeysWith: { lhs, rhs in
                lhs.updatedAt >= rhs.updatedAt ? lhs : rhs
            })
            recentSnapshotsCache = nil
            contexts = Dictionary(payload.contexts.map { ($0.storyID, $0) }, uniquingKeysWith: { _, latest in latest })
            vault = payload.vault ?? []
            publicCollections = (payload.collections ?? []).filter { !$0.isPrivate }
            let restoredPrivate = (payload.collections ?? []).filter { $0.isPrivate }
            if !restoredPrivate.isEmpty {
                privateCollections = restoredPrivate
                privateVaultLoaded = true
                privateVaultDirty = true
            }
            if let profiles = payload.linkedStorageProfiles {
                linkedStorageProfiles = profiles
                activeLinkedStorageID = payload.activeLinkedStorageID ?? profiles.first?.id
            }
        }
        CloudDriveResolver.syncLinkedProfiles(linkedStorageProfiles)
        if let rules = payload.phoneticRules { phoneticRules = rules }
        theme.background = HSBColor(baseHex: payload.themeHex, saturation: payload.saturation, brightness: payload.brightness)
        if let snap = payload.themeSnapshot {
            if let tpl = AppUIStyleTemplate(rawValue: snap.uiTemplateRaw) { theme.uiTemplate = tpl }
            if let metal = MetallicFinish(rawValue: snap.metallicFinishRaw) { theme.metallicFinish = metal }
            if let hb = HomeBackdropMode(rawValue: snap.homeBackdropModeRaw) { theme.homeBackdropMode = hb }
            theme.glassOpacity = min(max(snap.glassOpacity, 0.0), 1.0)
            if let gf = GlassFrostLevel(rawValue: snap.glassFrostRaw) { theme.glassFrost = gf }
            theme.glassTintHex = snap.glassTintHex
            theme.uiStudio = snap.uiStudio
        }
        if payload.includeSecrets {
            if !payload.apiKeyNote.isEmpty {
                aiConfig.apiKey = payload.apiKeyNote
                applyAIConfig()
            }
            if let aiSecrets = payload.aiProviderSecrets {
                for (id, sec) in aiSecrets {
                    AIProviderSecretVault.save(sec, instanceID: id)
                }
            }
            if let cloudSecrets = payload.cloudSecrets {
                for (key, creds) in cloudSecrets {
                    CloudHTTPAuthRegistry.saveCredentials(creds, forKey: key)
                }
                for src in sources {
                    CloudHTTPAuthRegistry.shared.registerFromManifest(src)
                }
            }
            if let storageSecrets = payload.linkedStorageSecrets {
                for (id, sec) in storageSecrets {
                    LinkedStorageVault.save(sec, for: id)
                }
            }
        }
        persistSoon(immediate: true)
    }

    /// Silently reconciles already-installed Meine vBook bundles (`vbook.bundle.*` / `vbook.*` pointing to
    /// `MayMayne/Meine-iOS/.../sources/meine/vbook*.json`) against the live curated repo index so dead plugins
    /// removed in repo updates (e.g. `9y02`, reducing `56 trang` -> `45 trang` in `IMG_5308.png`) are pruned
    /// automatically while preserving user cherry-picks and manual `"Đổi link"` (`userOverrideURL`) overrides.
    /// One-time v5.40 taxonomy & live-domain reconciliation:
    /// 1) Refreshes unmodified domains (`yanhh3d.you`, `nettruyenar.com`, `dualeotruyenzp.com`) while preserving user `"Đổi link"` overrides.
    /// 2) Splits vertical short plugins (`2048AI`, `91Porna Shorts`, `TikTok`, `FreeReels`, `HuangGuoAI`, `FQ Video`, `Hồng quả`, Vax shorts) into `Meine Short`.
    /// 3) Splits spoken-word audio / ASMR plugins out of novel/video bundles into `Meine Truyện Audio` (`defaultAudioMode = "spokenWord"`),
    ///    migrating `userOverrides`, `progressByKey`, `vault`, and `collections` so zero user history is lost.
    private func performV540TaxonomyAndDomainMigrationIfNeeded() async {
        let flagKey = "meine.migrated.v540.taxonomySplit"
        guard !UserDefaults.standard.bool(forKey: flagKey) else { return }
        var userOverrides = Self.loadPersistedDomainOverrides()
        var dirtySourceIDs: Set<SourceID> = []
        var overridesDirty = false

        let verticalShortZipTokens: [String] = [
            "/2048ai/plugin.zip", "/91porna/plugin.zip", "/tiktok/plugin.zip",
            "/freereels/plugin.zip", "/huangguoai/plugin.zip", "/fq-video/plugin.zip",
            "/video/hongguo/plugin.zip"
        ]
        let spokenAudioZipTokens: [String] = [
            "kychi_kenhtruyenma/plugin.zip", "/audio/zingaudio/plugin.zip", "/audio/machuteam/plugin.zip",
            "/asmrmoon/plugin.zip", "/asmrone/plugin.zip", "/asmr18/plugin.zip",
            "/asmrchive/plugin.zip", "/frostedsakura/plugin.zip", "/japaneseasmr/plugin.zip",
            "/asmrgay/plugin.zip", "/hentaiasmr/plugin.zip"
        ]
        let vaxShortKeys: Set<String> = [
            "nartodrama", "phimngan", "dramabox", "pinedrama", "gamomephim",
            "shortflix", "minidrama", "shortmax", "netshort", "shortaura",
            "shorthot", "xemshort", "yini", "reelshort", "goodshort", "meloshort", "flickreels", "freereels"
        ]

        func migrateItemReferences(from oldSID: SourceID, to newSID: SourceID, movedUpstreamIDs: Set<String>, movedItems: [CatalogItem]) {
            guard oldSID != newSID, !movedUpstreamIDs.isEmpty else { return }
            let movedItemIDs = Set(movedItems.map(\.id))
            for uid in movedUpstreamIDs {
                let oldOvKey = "\(oldSID.rawValue)::\(uid)"
                let newOvKey = "\(newSID.rawValue)::\(uid)"
                if let ov = userOverrides[oldOvKey] {
                    userOverrides[newOvKey] = ov
                    userOverrides.removeValue(forKey: oldOvKey)
                    overridesDirty = true
                }
            }
            guard !movedItemIDs.isEmpty else { return }
            var updatedProgress: [String: ProgressSnapshot] = [:]
            for (k, var snap) in progressByKey {
                if snap.ref.sourceID == oldSID && movedItemIDs.contains(snap.ref.itemID.rawValue) {
                    snap.ref = MediaRef(sourceID: newSID, itemID: snap.ref.itemID, kind: snap.ref.kind)
                    updatedProgress[progressKey(snap.ref)] = snap
                } else {
                    updatedProgress[k] = snap
                }
            }
            progressByKey = updatedProgress
            recentSnapshotsCache = nil

            for idx in vault.indices where vault[idx].sourceID == oldSID && movedItemIDs.contains(vault[idx].itemID) {
                vault[idx].sourceID = newSID
            }
            for cIdx in publicCollections.indices {
                for rIdx in publicCollections[cIdx].items.indices {
                    let r = publicCollections[cIdx].items[rIdx]
                    if r.sourceID == oldSID && movedItemIDs.contains(r.itemID.rawValue) {
                        publicCollections[cIdx].items[rIdx] = MediaRef(sourceID: newSID, itemID: r.itemID, kind: r.kind)
                    }
                }
            }
            for cIdx in privateCollections.indices {
                for rIdx in privateCollections[cIdx].items.indices {
                    let r = privateCollections[cIdx].items[rIdx]
                    if r.sourceID == oldSID && movedItemIDs.contains(r.itemID.rawValue) {
                        privateCollections[cIdx].items[rIdx] = MediaRef(sourceID: newSID, itemID: r.itemID, kind: r.kind)
                    }
                }
            }
        }

        var movedToShort: [(fromSID: SourceID, upstream: UpstreamDescriptor, items: [CatalogItem])] = []
        var movedToAudio: [(fromSID: SourceID, upstream: UpstreamDescriptor, items: [CatalogItem])] = []

        for sIdx in sources.indices {
            var src = sources[sIdx]
            let sid = src.id
            let sidRaw = sid.rawValue
            var srcChanged = false
            var keptUps: [UpstreamDescriptor] = []

            for var up in src.upstreams {
                let hasUserOverride = !(up.config["userOverrideURL"]?.string ?? "").isEmpty
                    || userOverrides["\(sidRaw)::\(up.id)"] != nil

                // 1) Refresh unmodified Vax & Keiyoushi live domains
                if !hasUserOverride, var cfg = up.config.object {
                    if up.kind == .vaxJS && (cfg["key"]?.string?.lowercased() == "yanhh3d") {
                        if cfg["baseURL"]?.string != "https://yanhh3d.you" {
                            cfg["baseURL"] = .string("https://yanhh3d.you")
                            cfg["sourceURL"] = .string("https://yanhh3d.you")
                            up.config = .object(cfg)
                            srcChanged = true
                        }
                    } else if up.kind == .wpManga {
                        let baseLow = (cfg["baseURL"]?.string ?? "").lowercased()
                        if baseLow.contains("nettruyenviet10.com") {
                            cfg["baseURL"] = .string("https://nettruyenar.com")
                            up.config = .object(cfg)
                            srcChanged = true
                        } else if baseLow.contains("dualeotruyenxm.com") {
                            cfg["baseURL"] = .string("https://dualeotruyenzp.com")
                            up.config = .object(cfg)
                            srcChanged = true
                        }
                    } else if up.kind == .vbookJS {
                        let zipLow = (cfg["pluginZipURL"]?.string ?? "").lowercased()
                        let srcLow = (cfg["sourceURL"]?.string ?? "").lowercased()
                        if zipLow.contains("nettruyenviet") && srcLow.contains("nettruyenviet10.com") {
                            cfg["sourceURL"] = .string("https://nettruyenar.com")
                            up.config = .object(cfg)
                            srcChanged = true
                        } else if zipLow.contains("dualeotruyen") && srcLow.contains("dualeotruyenxm.com") {
                            cfg["sourceURL"] = .string("https://dualeotruyenzp.com")
                            up.config = .object(cfg)
                            srcChanged = true
                        }
                    }
                }

                // 2) Split vertical shorts out of non-short bundles (`vax.meine.movie`, `vbook.bundle.*` movie/all)
                let isShortBundle = (sid == Self.defaultVaxShortBundleID)
                    || (src.upstreams.allSatisfy { ($0.config["defaultKind"]?.string ?? "") == "shorts" })
                if !isShortBundle {
                    let zipLow = VBookRepoParser.normalizeGitHubZipURL(up.config["pluginZipURL"]?.string ?? "").lowercased()
                    let isMovedVBookShort = up.kind == .vbookJS && verticalShortZipTokens.contains(where: { zipLow.contains($0) })
                    let isMovedVaxShort = (sid == Self.defaultVaxMovieBundleID)
                        && up.kind == .vaxJS
                        && vaxShortKeys.contains((up.config["key"]?.string ?? "").lowercased())
                    if isMovedVBookShort || isMovedVaxShort {
                        if var cfg = up.config.object {
                            cfg["defaultKind"] = .string(MediaKind.shorts.rawValue)
                            if up.kind == .vbookJS {
                                cfg["pluginType"] = .string("short")
                            } else {
                                cfg["category"] = .string(VaxRepoCategory.short.rawValue)
                                cfg["type"] = .string("SHORT")
                            }
                            up.config = .object(cfg)
                        }
                        var matchingItems = src.catalog.filter { Self.itemMatchesUpstream($0, upstreamID: up.id) }
                        for i in matchingItems.indices { matchingItems[i].kind = .shorts }
                        movedToShort.append((sid, up, matchingItems))
                        src.catalog.removeAll { Self.itemMatchesUpstream($0, upstreamID: up.id) }
                        srcChanged = true
                        continue
                    }
                }

                // 3) Split spoken-word audio plugins out of non-audio mixed/novel/video vBook bundles
                let isDedicatedAudioSource = (sid == Self.defaultMeineAudioBundleID)
                    || (src.defaultAudioMode?.lowercased() == "spokenword")
                    || (!src.upstreams.isEmpty && src.upstreams.allSatisfy {
                        ["audio", "audiobook", "podcast", "radio", "asmr"].contains(($0.config["pluginType"]?.string ?? "").lowercased())
                    })
                if !isDedicatedAudioSource && up.kind == .vbookJS {
                    let zipLow = VBookRepoParser.normalizeGitHubZipURL(up.config["pluginZipURL"]?.string ?? "").lowercased()
                    let pType = (up.config["pluginType"]?.string ?? "").lowercased()
                    if spokenAudioZipTokens.contains(where: { zipLow.contains($0) })
                        || ["audio", "audiobook", "podcast", "radio", "asmr"].contains(pType) {
                        if var cfg = up.config.object {
                            cfg["defaultKind"] = .string(MediaKind.music.rawValue)
                            cfg["pluginType"] = .string("audio")
                            cfg["defaultAudioMode"] = .string("spokenWord")
                            up.config = .object(cfg)
                        }
                        var matchingItems = src.catalog.filter { Self.itemMatchesUpstream($0, upstreamID: up.id) }
                        for i in matchingItems.indices { matchingItems[i].kind = .music }
                        movedToAudio.append((sid, up, matchingItems))
                        src.catalog.removeAll { Self.itemMatchesUpstream($0, upstreamID: up.id) }
                        srcChanged = true
                        continue
                    }
                } else if isDedicatedAudioSource && src.defaultAudioMode == nil {
                    src.defaultAudioMode = "spokenWord"
                    srcChanged = true
                }

                keptUps.append(up)
            }

            if srcChanged && !keptUps.isEmpty {
                src.upstreams = keptUps
                sources[sIdx] = src
                dirtySourceIDs.insert(sid)
            }
        }

        if !movedToShort.isEmpty {
            let shortTargetID = Self.defaultVaxShortBundleID
            let sIdx: Int = {
                if let existing = sources.firstIndex(where: { $0.id == shortTargetID }) {
                    return existing
                }
                let created = SourceManifest(
                    id: shortTargetID,
                    name: VaxRepoCategory.short.displayTitle,
                    version: "5.40",
                    design: SourceDesignTheme(
                        eyebrow: VaxRepoCategory.short.eyebrow,
                        tagline: "Phim ngắn & video dọc lướt liên tục",
                        iconSymbol: VaxRepoCategory.short.symbol,
                        accentHex: VaxRepoCategory.short.accentHex,
                        fontStyle: "cleanSans",
                        cardStyle: "posterBleed",
                        defaultLayout: "grid3"
                    ),
                    upstreams: []
                )
                sources.append(created)
                return sources.count - 1
            }()
            var shortSrc = sources[sIdx]
            var existingUpIDs = Set(shortSrc.upstreams.map(\.id))
            var existingZips = Set(shortSrc.upstreams.compactMap {
                VBookRepoParser.normalizeGitHubZipURL($0.config["pluginZipURL"]?.string ?? "").lowercased()
            }.filter { !$0.isEmpty })
            for record in movedToShort {
                let zipKey = VBookRepoParser.normalizeGitHubZipURL(record.upstream.config["pluginZipURL"]?.string ?? "").lowercased()
                if !existingUpIDs.contains(record.upstream.id) && (zipKey.isEmpty || !existingZips.contains(zipKey)) {
                    shortSrc.upstreams.append(record.upstream)
                    existingUpIDs.insert(record.upstream.id)
                    if !zipKey.isEmpty { existingZips.insert(zipKey) }
                }
                shortSrc.catalog.append(contentsOf: record.items)
                migrateItemReferences(from: record.fromSID, to: shortTargetID, movedUpstreamIDs: [record.upstream.id], movedItems: record.items)
            }
            sources[sIdx] = shortSrc
            dirtySourceIDs.insert(shortTargetID)
        }

        if !movedToAudio.isEmpty {
            let audioTargetID = Self.defaultMeineAudioBundleID
            let aIdx: Int = {
                if let existing = sources.firstIndex(where: { $0.id == audioTargetID || $0.defaultAudioMode == "spokenWord" }) {
                    return existing
                }
                let created = SourceManifest(
                    id: audioTargetID,
                    name: "Meine Truyện Audio & ASMR",
                    version: "5.40",
                    design: SourceDesignTheme(
                        eyebrow: "MEINE · TRUYỆN AUDIO",
                        tagline: "Truyện audio, sách nói, truyện ma & ASMR",
                        iconSymbol: "headphones",
                        accentHex: "#0D9488",
                        fontStyle: "cleanSans",
                        cardStyle: "glass",
                        defaultLayout: "trackList"
                    ),
                    upstreams: [],
                    defaultAudioMode: "spokenWord"
                )
                sources.append(created)
                return sources.count - 1
            }()
            var audioSrc = sources[aIdx]
            audioSrc.defaultAudioMode = "spokenWord"
            var existingUpIDs = Set(audioSrc.upstreams.map(\.id))
            var existingZips = Set(audioSrc.upstreams.compactMap {
                VBookRepoParser.normalizeGitHubZipURL($0.config["pluginZipURL"]?.string ?? "").lowercased()
            }.filter { !$0.isEmpty })
            for record in movedToAudio {
                let zipKey = VBookRepoParser.normalizeGitHubZipURL(record.upstream.config["pluginZipURL"]?.string ?? "").lowercased()
                if !existingUpIDs.contains(record.upstream.id) && (zipKey.isEmpty || !existingZips.contains(zipKey)) {
                    audioSrc.upstreams.append(record.upstream)
                    existingUpIDs.insert(record.upstream.id)
                    if !zipKey.isEmpty { existingZips.insert(zipKey) }
                }
                audioSrc.catalog.append(contentsOf: record.items)
                migrateItemReferences(from: record.fromSID, to: audioSrc.id, movedUpstreamIDs: [record.upstream.id], movedItems: record.items)
            }
            sources[aIdx] = audioSrc
            dirtySourceIDs.insert(audioSrc.id)
        }

        if overridesDirty {
            Self.savePersistedDomainOverrides(userOverrides)
        }
        if !dirtySourceIDs.isEmpty {
            for sid in dirtySourceIDs {
                invalidateSourceCaches(for: sid)
                clearBrowseStates(for: sid)
                await BrowsePageCache.shared.clear(sourceID: sid.rawValue)
                await SourceGenreCache.shared.clear(sourceID: sid.rawValue)
            }
            rebuildSourceIndex()
            persistSoon()
        }
        UserDefaults.standard.set(true, forKey: flagKey)
    }

    /// Silently reconciles already-installed Meine vBook (`vbook.*`, `meine.audio.bundle`) and Meine JS/Vax (`vax.meine.*`)
    /// bundles against the live curated repo indexes on launch — migrating fixed `pluginZipURL`/`scriptURL`/`baseURL` entries
    /// automatically while strictly preserving user-added sources, `enabled` toggles, and manual `"Đổi link"` overrides.
    private nonisolated static func vbookNameKindKey(name: String, kindRaw: String) -> String {
        let normName = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
        return "\(normName)|\(kindRaw.lowercased())"
    }

    func reconcileInstalledMeineRepoBundles() async {
        await performV540TaxonomyAndDomainMigrationIfNeeded()
        let userOverrides = Self.loadPersistedDomainOverrides()
        var reconciledSourceIDs: [SourceID] = []

        // 1) Reconcile `vbook.*` & `meine.audio.bundle`
        let masterRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook.json"
        let candidateSources = sources.filter { src in
            let sid = src.id.rawValue
            guard sid.hasPrefix("vbook.") || sid == Self.defaultMeineAudioBundleID.rawValue else { return false }
            let vbookUps = src.upstreams.filter { $0.kind == .vbookJS }
            guard !vbookUps.isEmpty else { return false }
            if vbookUps.contains(where: { up in
                let repo = (up.config["repoURL"]?.string ?? "").lowercased()
                let zip = (up.config["pluginZipURL"]?.string ?? "").lowercased()
                return (repo.contains("maymayne/meine-ios") && (repo.contains("/sources/meine/vbook") || repo.contains("/sources/meine/audio.json")))
                    || VBookPackageStore.canonicalFixedMeineZipURL(for: zip) != zip
            }) {
                return true
            }
            return (sid.hasPrefix("vbook.bundle.") || sid == Self.defaultMeineAudioBundleID.rawValue) && vbookUps.count >= 4
        }

        if !candidateSources.isEmpty {
            var neededRepos: Set<String> = [masterRepoURL]
            for src in candidateSources {
                for up in src.upstreams where up.kind == .vbookJS {
                    if let r = up.config["repoURL"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                       r.lowercased().contains("maymayne/meine-ios"),
                       (r.lowercased().contains("/sources/meine/vbook") || r.lowercased().contains("/sources/meine/audio.json")) {
                        neededRepos.insert(r)
                    }
                }
            }

            struct IndexedVBookRepo: Sendable {
                var entries: [VBookRepoEntry]
                var byZip: [String: VBookRepoEntry]
                var byNameAndKind: [String: VBookRepoEntry]
            }

            let fetchedByRepo: [String: IndexedVBookRepo] = await Task.detached(priority: .utility) {
                var out: [String: IndexedVBookRepo] = [:]
                for repoURL in neededRepos {
                    guard let idx = try? await VBookRepoParser.fetchRepoIndex(from: repoURL), !idx.entries.isEmpty else {
                        continue
                    }
                    var byZip: [String: VBookRepoEntry] = Dictionary(minimumCapacity: idx.entries.count)
                    var byNameKind: [String: VBookRepoEntry] = Dictionary(minimumCapacity: idx.entries.count)
                    for entry in idx.entries {
                        let key = VBookRepoParser.normalizeGitHubZipURL(entry.path).lowercased()
                        if !key.isEmpty { byZip[key] = entry }
                        let nk = Self.vbookNameKindKey(name: entry.name, kindRaw: entry.mediaKind.rawValue)
                        if !nk.hasPrefix("|") { byNameKind[nk] = entry }
                    }
                    if !byZip.isEmpty {
                        out[repoURL] = IndexedVBookRepo(entries: idx.entries, byZip: byZip, byNameAndKind: byNameKind)
                    }
                }
                return out
            }.value

            if let masterIndexed = fetchedByRepo[masterRepoURL], !masterIndexed.byZip.isEmpty {
                for src in candidateSources {
                    guard let sIdx = sources.firstIndex(where: { $0.id == src.id }) else { continue }
                    var liveSrc = sources[sIdx]
                    let sidRaw = liveSrc.id.rawValue
                    let explicitRepo = liveSrc.upstreams.compactMap { $0.config["repoURL"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first { $0.lowercased().contains("maymayne/meine-ios") && ($0.lowercased().contains("/sources/meine/vbook") || $0.lowercased().contains("/sources/meine/audio.json")) }
                    if let explicitRepo, fetchedByRepo[explicitRepo] == nil {
                        continue
                    }
                    let repoIndexed = explicitRepo.flatMap { fetchedByRepo[$0] } ?? masterIndexed
                    let isFullMeineBundle = (sidRaw.hasPrefix("vbook.bundle.") || sidRaw == Self.defaultMeineAudioBundleID.rawValue) && explicitRepo != nil

                    var sourceChanged = false
                    var keptUpstreams: [UpstreamDescriptor] = []
                    var matchedLiveZipKeys: Set<String> = []
                    var invalidatedZips: Set<String> = []
                    keptUpstreams.reserveCapacity(liveSrc.upstreams.count + 4)

                    for var up in liveSrc.upstreams {
                        guard up.kind == .vbookJS else {
                            keptUpstreams.append(up)
                            continue
                        }
                        let rawZip = up.config["pluginZipURL"]?.string ?? up.config["zipURL"]?.string ?? up.config["path"]?.string ?? ""
                        let zipKey = VBookRepoParser.normalizeGitHubZipURL(rawZip).lowercased()
                        let canonicalZipKey = VBookRepoParser.normalizeGitHubZipURL(VBookPackageStore.canonicalFixedMeineZipURL(for: rawZip)).lowercased()
                        let upName = up.name ?? up.config["pluginName"]?.string ?? ""
                        let upKind = up.config["defaultKind"]?.string ?? ""
                        let nk = Self.vbookNameKindKey(name: upName, kindRaw: upKind)

                        let matchedEntry: VBookRepoEntry? =
                            repoIndexed.byZip[zipKey]
                            ?? repoIndexed.byZip[canonicalZipKey]
                            ?? repoIndexed.byNameAndKind[nk]
                            ?? masterIndexed.byZip[zipKey]
                            ?? masterIndexed.byZip[canonicalZipKey]
                            ?? masterIndexed.byNameAndKind[nk]

                        if let liveEntry = matchedEntry {
                            let liveNormalizedZip = VBookRepoParser.normalizeGitHubZipURL(liveEntry.path)
                            matchedLiveZipKeys.insert(liveNormalizedZip.lowercased())
                            let hasUserOverride = !(up.config["userOverrideURL"]?.string ?? "").isEmpty
                                || userOverrides["\(sidRaw)::\(up.id)"] != nil
                            if var cfgObj = up.config.object {
                                var cfgChanged = false
                                let targetRepo = explicitRepo ?? masterRepoURL
                                if (cfgObj["repoURL"]?.string ?? "").isEmpty {
                                    cfgObj["repoURL"] = .string(targetRepo)
                                    cfgChanged = true
                                }
                                if !liveNormalizedZip.isEmpty && liveNormalizedZip.caseInsensitiveCompare(zipKey) != .orderedSame {
                                    cfgObj["pluginZipURL"] = .string(liveNormalizedZip)
                                    invalidatedZips.insert(rawZip)
                                    invalidatedZips.insert(liveNormalizedZip)
                                    cfgChanged = true
                                }
                                let liveKindRaw = liveEntry.mediaKind.rawValue
                                if cfgObj["defaultKind"]?.string != liveKindRaw {
                                    cfgObj["defaultKind"] = .string(liveKindRaw)
                                    cfgChanged = true
                                }
                                if cfgObj["pluginType"]?.string != liveEntry.type {
                                    cfgObj["pluginType"] = .string(liveEntry.type)
                                    cfgChanged = true
                                }
                                if !hasUserOverride {
                                    let cleanLiveSource = LoadedVBookPackage.sanitizeSourceURL(liveEntry.source)
                                    let curSource = LoadedVBookPackage.sanitizeSourceURL(cfgObj["sourceURL"]?.string)
                                    if !cleanLiveSource.isEmpty && cleanLiveSource.caseInsensitiveCompare(curSource) != .orderedSame {
                                        cfgObj["sourceURL"] = .string(liveEntry.source)
                                        cfgChanged = true
                                    }
                                }
                                if cfgChanged {
                                    up.config = .object(cfgObj)
                                    sourceChanged = true
                                }
                            }
                            if up.isNSFW != liveEntry.isNSFW {
                                up.isNSFW = liveEntry.isNSFW
                                sourceChanged = true
                            }
                            keptUpstreams.append(up)
                        } else {
                            // Preserve user-installed / custom vBook plugins (never silently delete user sources!).
                            keptUpstreams.append(up)
                        }
                    }

                    // Append any newly added entries in the official Meine category bundle
                    if isFullMeineBundle, let explicitRepo {
                        for entry in repoIndexed.entries {
                            let eZipKey = VBookRepoParser.normalizeGitHubZipURL(entry.path).lowercased()
                            guard !eZipKey.isEmpty, !matchedLiveZipKeys.contains(eZipKey) else { continue }
                            if let newUp = VBookRepoParser.makeManifest(from: entry, repoURL: explicitRepo).upstreams.first {
                                keptUpstreams.append(newUp)
                                matchedLiveZipKeys.insert(eZipKey)
                                sourceChanged = true
                            }
                        }
                    }

                    for z in invalidatedZips where !z.isEmpty {
                        await VBookPackageStore.shared.invalidate(zipURL: z)
                    }

                    guard sourceChanged, !keptUpstreams.isEmpty else { continue }
                    liveSrc.upstreams = keptUpstreams
                    let newVBookCount = keptUpstreams.filter { $0.kind == .vbookJS }.count
                    if let rx = try? NSRegularExpression(pattern: #"\(\d+\s*trang\)"#, options: [.caseInsensitive]) {
                        let range = NSRange(liveSrc.name.startIndex..., in: liveSrc.name)
                        let updatedName = rx.stringByReplacingMatches(in: liveSrc.name, options: [], range: range, withTemplate: "(\(newVBookCount) trang)")
                        if updatedName != liveSrc.name { liveSrc.name = updatedName }
                    }
                    sources[sIdx] = liveSrc
                    invalidateSourceCaches(for: liveSrc.id)
                    reconciledSourceIDs.append(liveSrc.id)
                }
            }
        }

        // 2) Reconcile ALL `vax.meine.*` catalogs (`movie.json`, `anime.json`, `short.json`, `novel.json`, `tv.json`, `video_clips.json`)
        let vaxRepoBySourceID: [String: String] = [
            Self.defaultVaxNovelBundleID.rawValue: VaxRepoParser.defaultNovelRepoURL,
            Self.defaultVaxMovieBundleID.rawValue: VaxRepoParser.defaultMovieRepoURL,
            Self.defaultVaxAnimeBundleID.rawValue: VaxRepoParser.defaultAnimeRepoURL,
            Self.defaultVaxShortBundleID.rawValue: VaxRepoParser.defaultShortRepoURL,
            Self.defaultVaxTVBundleID.rawValue: VaxRepoParser.defaultTVRepoURL,
            Self.defaultVaxVideoClipsBundleID.rawValue: VaxRepoParser.defaultVideoClipsRepoURL
        ]
        var vaxTargets: [(sourceID: SourceID, repoURL: String)] = []
        for src in sources {
            let sid = src.id.rawValue
            if let mapped = vaxRepoBySourceID[sid] {
                vaxTargets.append((src.id, mapped))
            } else if let u = src.updateURL?.absoluteString,
                      u.lowercased().contains("maymayne/meine-ios"),
                      VaxRepoParser.isVaxRepoURL(u) {
                vaxTargets.append((src.id, VaxRepoParser.normalizedIndexURL(from: u)))
            }
        }

        if !vaxTargets.isEmpty {
            let uniqueVaxRepos = Set(vaxTargets.map(\.repoURL))
            let fetchedVaxIndexes: [String: VaxRepoIndex] = await Task.detached(priority: .utility) {
                var map: [String: VaxRepoIndex] = [:]
                for rURL in uniqueVaxRepos {
                    if let idx = try? await VaxRepoParser.fetchRepoIndex(from: rURL), !idx.plugins.isEmpty {
                        map[rURL] = idx
                    }
                }
                return map
            }.value

            for target in vaxTargets {
                guard let idx = fetchedVaxIndexes[target.repoURL],
                      let sIdx = sources.firstIndex(where: { $0.id == target.sourceID }) else { continue }
                var liveSrc = sources[sIdx]
                let sidRaw = liveSrc.id.rawValue
                let freshDescriptors = idx.plugins.map { $0.makeUpstreamDescriptor(rawBase: idx.rawBaseURL, category: idx.category) }
                guard !freshDescriptors.isEmpty else { continue }

                var freshByID: [String: UpstreamDescriptor] = [:]
                var freshByFileOrZip: [String: UpstreamDescriptor] = [:]
                for fd in freshDescriptors {
                    freshByID[fd.id.lowercased()] = fd
                    if let f = fd.config["file"]?.string?.lowercased(), !f.isEmpty {
                        freshByFileOrZip[f] = fd
                    }
                    if let z = fd.config["pluginZipURL"]?.string, !z.isEmpty {
                        freshByFileOrZip[VBookRepoParser.normalizeGitHubZipURL(z).lowercased()] = fd
                        freshByFileOrZip[VBookRepoParser.normalizeGitHubZipURL(VBookPackageStore.canonicalFixedMeineZipURL(for: z)).lowercased()] = fd
                    }
                }

                var updatedUpstreams: [UpstreamDescriptor] = []
                var consumedFreshIDs: Set<String> = []
                var srcChanged = false

                for var up in liveSrc.upstreams {
                    let fKey = (up.config["file"]?.string ?? "").lowercased()
                    let zRaw = up.config["pluginZipURL"]?.string ?? ""
                    let zKey = zRaw.isEmpty ? "" : VBookRepoParser.normalizeGitHubZipURL(VBookPackageStore.canonicalFixedMeineZipURL(for: zRaw)).lowercased()
                    let matchedFresh = freshByID[up.id.lowercased()]
                        ?? (!fKey.isEmpty ? freshByFileOrZip[fKey] : nil)
                        ?? (!zKey.isEmpty ? freshByFileOrZip[zKey] : nil)

                    if let fresh = matchedFresh {
                        consumedFreshIDs.insert(fresh.id.lowercased())
                        let hasUserOverride = !(up.config["userOverrideURL"]?.string ?? "").isEmpty
                            || userOverrides["\(sidRaw)::\(up.id)"] != nil
                        var merged = fresh
                        merged.id = up.id
                        merged.enabled = up.enabled
                        if hasUserOverride,
                           let oldObj = up.config.object,
                           var newObj = merged.config.object {
                            if let uo = oldObj["userOverrideURL"] { newObj["userOverrideURL"] = uo }
                            if let bu = oldObj["baseURL"] { newObj["baseURL"] = bu }
                            if let su = oldObj["sourceURL"] { newObj["sourceURL"] = su }
                            merged.config = .object(newObj)
                        }
                        if merged != up {
                            if let oldScript = up.config["scriptURL"]?.string {
                                VaxJSRuntime.shared.clearScriptCache(for: oldScript)
                            }
                            if let newScript = merged.config["scriptURL"]?.string {
                                VaxJSRuntime.shared.clearScriptCache(for: newScript)
                            }
                            if !zRaw.isEmpty {
                                await VBookPackageStore.shared.invalidate(zipURL: zRaw)
                            }
                            up = merged
                            srcChanged = true
                        }
                        updatedUpstreams.append(up)
                    } else {
                        updatedUpstreams.append(up)
                    }
                }

                for fd in freshDescriptors where !consumedFreshIDs.contains(fd.id.lowercased()) {
                    updatedUpstreams.append(fd)
                    srcChanged = true
                }

                if srcChanged {
                    liveSrc.upstreams = updatedUpstreams
                    sources[sIdx] = liveSrc
                    invalidateSourceCaches(for: liveSrc.id)
                    reconciledSourceIDs.append(liveSrc.id)
                }
            }
        }

        if !reconciledSourceIDs.isEmpty {
            rebuildSourceIndex()
            persistSoon()
            for sid in Set(reconciledSourceIDs) {
                await BrowsePageCache.shared.clear(sourceID: sid.rawValue)
                await SourceGenreCache.shared.clear(sourceID: sid.rawValue)
            }
        }
    }

    private func supportDir() -> URL {
        if let cached = cachedSupportDirURL { return cached }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cachedSupportDirURL = dir
        return dir
    }
}

private struct PersistenceSnapshot: Sendable {
    var dir: URL
    var blob: LibraryBlob
    var dirtySourceCatalogs: [String: [CatalogItem]]
    var removedSourceIDs: [String]
    var translatedChapters: [String: String]?
    var privateCollections: [VaultCollection]?
    var passwords: [String: PasswordHash]?
    var pinHash: PasswordHash?
    var localBookmarks: [LocalFolderBookmark]?
    var pinnedItemSnapshots: [String: CatalogItem]?
}

private actor PersistenceActor {
    static let shared = PersistenceActor()

    nonisolated static func writeSync(_ snap: PersistenceSnapshot) {
        let encoder = JSONEncoder()
        let sourcesDir = snap.dir.appendingPathComponent("sources", isDirectory: true)
        let standardProtection: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        let strictProtection: Data.WritingOptions = [.atomic, .completeFileProtection]

        // Crash-safe ordering: persist dirty split source catalog files BEFORE updating library.json stub manifest.
        if !snap.dirtySourceCatalogs.isEmpty || !snap.removedSourceIDs.isEmpty {
            try? FileManager.default.createDirectory(at: sourcesDir, withIntermediateDirectories: true)
            for (sourceID, items) in snap.dirtySourceCatalogs {
                if let catData = try? encoder.encode(items) {
                    let fileURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: sourceID)).json")
                    try? catData.write(to: fileURL, options: standardProtection)
                }
            }
            for removedID in snap.removedSourceIDs {
                let fileURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: removedID)).json")
                try? FileManager.default.removeItem(at: fileURL)
            }
        }

        if let data = try? encoder.encode(snap.blob) {
            try? data.write(to: snap.dir.appendingPathComponent("library.json"), options: standardProtection)
        }
        if let translated = snap.translatedChapters,
           let tData = try? encoder.encode(translated) {
            try? tData.write(to: snap.dir.appendingPathComponent("translated_chapters.json"), options: standardProtection)
        }
        if let priv = snap.privateCollections,
           let plain = try? encoder.encode(priv),
           let vaultKey = try? VaultCrypto.devicePrivateVaultKey(),
           let sealed = try? VaultCrypto.seal(plaintext: plain, key: vaultKey, authenticating: VaultCrypto.privateVaultAAD) {
            try? sealed.write(to: snap.dir.appendingPathComponent("private_vault.sealed"), options: strictProtection)
        }
        if let passwords = snap.passwords, let data = try? encoder.encode(passwords) {
            KeychainStore.set(data, account: "source.passwords")
        }
        if let pin = snap.pinHash, let data = try? encoder.encode(pin) {
            KeychainStore.set(data, account: "vault.pin")
        }
        if let bookmarks = snap.localBookmarks, let data = try? encoder.encode(bookmarks) {
            try? data.write(to: snap.dir.appendingPathComponent("local_bookmarks.json"), options: standardProtection)
        }
        if let pinned = snap.pinnedItemSnapshots, let data = try? encoder.encode(pinned) {
            try? data.write(to: snap.dir.appendingPathComponent("pinned_item_snapshots.json"), options: standardProtection)
        }
    }

    func write(_ snap: PersistenceSnapshot) {
        Self.writeSync(snap)
    }
}

struct LibraryBlob: Codable, Sendable {
    var sources: [SourceManifest]
    var splitSourceCatalogs: Bool?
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
    var metallicFinish: MetallicFinish?
    var themeUITemplate: AppUIStyleTemplate?
    var homeBackdropMode: HomeBackdropMode?
    var homeEffectPalette: AudioEffectPalette?
    var homeWallpaperBlur: Double?
    var glassOpacity: Double?
    var glassFrost: GlassFrostLevel?
    var glassTintHex: String?
    var customFontName: String?
    var lyricFontName: String?
    var cacheQuotaGB: Double
    var allowBackgroundTranslate: Bool
    var aiProviders: [AIProviderInstance]?
    var activeAIProviderID: String?
    var activeTTSProviderID: String?
    var activeHomeSourceID: String?
    var isMergedHome: Bool?
    var mergedTemplate: MergedHomeTemplate?
    var mergedSourceIDs: [String]?
    var audioSpatialMode: SpatialAudioMode?
    var audioSpeedPreset: AudioSpeedPreset?
    var audioVibeMode: AudioVibeMode?
    var audioPlayerTemplate: AudioPlayerTemplate?
    var audioBackdropMode: AudioBackdropMode?
    var audioLyricDisplayStyle: LyricDisplayStyle?
    var audioLyricFontScale: Double?
    var audioEffectPalette: AudioEffectPalette?
    var audioLyricOffset: Double?
    var audioLyricChibi: LyricChibiMascot?
    var audioCustomChibiID: String?
    var audioBands: [Float]?
    var audioBassBoost: Float?
    var audioAutomixEnabled: Bool?
    var audioAutomixDuration: Double?
    var lyricTranslationLanguage: LyricTranslationLanguage?
    var seriesSkipMarkers: [String: SeriesSkipMarkers]?
    var cinemaAudioMode: CinemaAudioMode?
    var cinemaVolumeBoost: Double?
    var cinemaHLSAdBlockEnabled: Bool?
    var cinemaBurnInAdDetectEnabled: Bool?
    var cinemaBurnInAutoSkip: Bool?
    var cinemaCustomAdKeywords: [String]?
    var cinemaBannerMaskFraction: Double?
    var cinemaCustomColorPresets: [CinemaColorPreset]?
    var cinemaGlobalColorPresetID: String?
    var cinemaSeriesColorPresetMap: [String: String]?
    var audioLandscapeTemplate: AudioLandscapeTemplate?
    var audioCustomBackdropBlur: Double?
    var audioArtworkBackdropBlur: Double?
    var audioLyricsBackdropBlur: Double?
    var audioLyricsBlurMatchesPlayer: Bool?
    var audioCustomBackdropGlobal: Bool?
    var novelAmbientSound: NovelAmbientSound?
    var novelAmbientVolume: Double?
    var novelSystemVoiceID: String?
    var novelAIVoiceOverride: String?
    var audioLyricEffectColorMode: LyricEffectColorMode?
    var audioLyricEffectColorHex: String?
    var linkedStorageProfiles: [LinkedStorageProfile]?
    var activeLinkedStorageID: String?
    var dismissedDocumentsSubpaths: [String]?
    var mangaTranslationSettings: MangaTranslationSettings?
    var sourceRuntimeByID: [String: SourceRuntimeRecord]?
    var cinemaDefaults: CinemaPlayerDefaults?
    var mangaReaderDefaults: MangaReaderDefaults?
    var novelReaderDefaults: NovelReaderDefaults?
    var shortsDefaults: ShortsPlayerDefaults?
    var audioCrossfade: Double?
    var audioReplayGainEnabled: Bool?
    var audioGaplessEnabled: Bool?
    var audioAmbientLayer: AmbientBeatLayer?
    var audioAmbientLevel: Float?
    var showNSFWContent: Bool?
    var customMergeGroups: [CustomSourceMergeGroup]?
    var activeMergeGroupID: String?
    var mergedUpstreamIDsBySource: [String: [String]]?
    var customSubPageMergePresets: [SourceSubPageMergePreset]?
    var torrServerConfig: TorrServerConfig?
    var favoriteLiveChannelIDs: [String]?
    var offlineTTSVoiceID: String?
    var activeUpstreamIDsBySource: [String: [String]]?
    var savedMihonRepos: [SavedMihonRepo]?
    var uiStudio: UIStudioConfig?
    var musicWidgets: [MusicWidgetConfig]?
    var audioLyricAlignment: LyricTextAlignment?
    var audioLyricDeviceOffsets: [String: Double]?
    var audioTrackLyricOffsets: [String: Double]?
    var disabledLyricsTrackIDs: [String]?
    var audioLyricAutoMatchFormat: Bool?
    var audioLyricStyleByFormat: [String: LyricDisplayStyle]?
    var cinemaPreampDB: Double?
    var shortsVolumeBoost: Double?
    var shortsPreampDB: Double?
    var audioPreampDB: Double?
    var audioVolumeBoost: Double?
}

extension AppModel {
    struct V528SourceCleanResult: Sendable {
        var sources: [SourceManifest]
        var removedSourceIDs: Set<String>
        var modifiedSourceIDs: Set<String>
        var changed: Bool
    }

    /// Pure testable v5.28 clean-slate & pollution cleanup:
    /// 1. Removes un-customized built-in KKPhim (`meine.live.kkphim`) & Keiyoushi (`meine.manga.verified-bundle`, `keiyoushi.meine.manga`) defaults.
    /// 2. Purges polluted `.meineMusic` upstreams inside `vax.meine.movie` (IMG_5160/IMG_5161).
    /// 3. Purges `role == .lyrics` plugins from `meine.music.bundle` (lyrics APIs auto-wire in the player).
    nonisolated static func cleanV528Sources(_ input: [SourceManifest]) -> V528SourceCleanResult {
        let builtInKKIDs: Set<String> = Set(MeineStarterSources.kkPhimLive().upstreams.map(\.id))
        let builtInKeiIDs: Set<String> = Set(MeineStarterSources.keiyoushiDefaultManga().upstreams.map(\.id))
        let legacyBuiltInKeiPrefixes = ["keiyoushi-", "manga-"]

        var out: [SourceManifest] = []
        var removed: Set<String> = []
        var modified: Set<String> = []
        var changed = false

        for var src in input {
            let sid = src.id.rawValue
            if sid == "meine.live.kkphim" {
                let hasUserCustom = src.upstreams.contains { !builtInKKIDs.contains($0.id) }
                if !hasUserCustom {
                    removed.insert(sid)
                    changed = true
                    continue
                }
            } else if sid == "meine.manga.verified-bundle" || sid == "keiyoushi.meine.manga" {
                let hasUserCustom = src.upstreams.contains { up in
                    !builtInKeiIDs.contains(up.id) && !legacyBuiltInKeiPrefixes.contains(where: { up.id.hasPrefix($0) })
                }
                if !hasUserCustom {
                    removed.insert(sid)
                    changed = true
                    continue
                }
            } else if sid == Self.defaultVaxMovieBundleID.rawValue {
                let before = src.upstreams.count
                src.upstreams.removeAll { $0.kind == .meineMusic }
                if src.upstreams.count != before {
                    src.catalog = []
                    modified.insert(sid)
                    changed = true
                }
            } else if sid == Self.defaultMeineMusicBundleID.rawValue {
                let before = src.upstreams.count
                src.upstreams.removeAll { up in
                    up.kind == .meineMusic && MeineMusicUpstreamEngine.role(for: up.config) == .lyrics
                }
                if src.upstreams.count != before {
                    src.catalog = []
                    modified.insert(sid)
                    changed = true
                }
            }
            out.append(src)
        }
        return V528SourceCleanResult(sources: out, removedSourceIDs: removed, modifiedSourceIDs: modified, changed: changed)
    }
}

struct SavedMihonRepo: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var repoURL: String
    var shortName: String
    var addedAt: Date

    static let officialKeiyoushi = SavedMihonRepo(
        id: "keiyoushi.official",
        name: "Keiyoushi (Chính thức · 1.700+ nguồn)",
        repoURL: "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.json",
        shortName: "KEI",
        addedAt: Date(timeIntervalSince1970: 0)
    )
}

enum AudioSessionOwner: String, Sendable {
    case cinema
    case shorts
    case music
    case novel
    case system
}

@MainActor
final class AudioSessionCoordinator: AudioSessionCoordinating {
    static let shared = AudioSessionCoordinator()
    private(set) var policy: AudioSessionPolicy = .music
    private(set) var activeOwner: AudioSessionOwner = .system
    private var lastAppliedSignature: String = ""

    func applySynchronously(_ policy: AudioSessionPolicy, owner: AudioSessionOwner = .system) {
        self.policy = policy
        self.activeOwner = owner
        let token = Self.token(policy)
        let session = AVAudioSession.sharedInstance()
        let alreadyMatchesLive: Bool = {
            guard lastAppliedSignature == token, session.category == .playback else { return false }
            switch policy {
            case .music:
                return session.mode == .default
                    && session.routeSharingPolicy == .longFormAudio
                    && session.categoryOptions == []
            case .videoExclusive:
                return session.mode == .moviePlayback && session.categoryOptions == []
            case .ttsSolo:
                return session.mode == .spokenAudio && session.categoryOptions == []
            case .ttsDuckedMusic:
                return session.mode == .default
                    && session.categoryOptions.contains(.duckOthers)
                    && session.categoryOptions.contains(.mixWithOthers)
            }
        }()
        if !alreadyMatchesLive {
            switch policy {
            case .music:
                try? session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
            case .videoExclusive:
                // Never pass `.allowAirPlay` on `.playback` (throws OSStatus -50 & silently breaks iOS PiP!)
                try? session.setCategory(.playback, mode: .moviePlayback, options: [])
            case .ttsSolo:
                try? session.setCategory(.playback, mode: .spokenAudio, options: [])
            case .ttsDuckedMusic:
                try? session.setCategory(.playback, mode: .default, options: [.duckOthers, .mixWithOthers])
            }
            lastAppliedSignature = token
        }
        try? session.setActive(true)
        NotificationCenter.default.post(
            name: Notification.Name("meine.audio.policy"),
            object: nil,
            userInfo: ["policy": token, "owner": owner.rawValue]
        )
    }

    func request(_ policy: AudioSessionPolicy) async {
        applySynchronously(policy, owner: .system)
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
