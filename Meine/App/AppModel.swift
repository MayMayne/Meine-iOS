import Foundation
import MediaPlayer
import Observation
import SwiftUI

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
    var aiProviders: [AIProviderInstance] = []
    var activeAIProviderID: String?
    var activeTTSProviderID: String?
    var includeSecretsInBackup = false

    // Isolated per-source workspace vs user-opted Merged Hub with fixed templates
    var activeHomeSourceID: String?
    var isMergedHome = false
    var mergedTemplate: MergedHomeTemplate = .shelf
    var mergedSourceIDs: Set<String> = []

    var activeAIProviderLabel: String {
        if let active = aiProviders.first(where: { $0.id == activeAIProviderID }) {
            return active.label
        }
        return aiConfig.provider.title
    }

    var selectedHomeSource: SourceManifest? {
        if let id = activeHomeSourceID, let found = visibleSources.first(where: { $0.id.rawValue == id }) {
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

    // Shared background audio playback engine (survives navigating away from AudioPlayerView so Novel TTS ducking works)
    let audioEngine = AudioPlaybackEngine()
    let downloads = OfflineDownloadManager()
    var activeAudioArtwork: UIImage? = nil
    var isInMediaPlayer = false
    var isAudioPlayerVisible = false
    var presentMiniPlayer = false
    var isSourceImportSheetPresented = false
    var isSearchingSource = false
    var isPresentingSystemPicker = false
    var hydratingSourceIDs: Set<String> = []
    var activeAudioSourceID: SourceID?
    var activeAudioItem: CatalogItem?
    var activeAudioQueue: [CatalogItem] = []
    var activeAudioQueueEntries: [AudioQueueEntry] = []
    var activeAudioQueueIndex: Int = 0
    var activeAudioRepeatMode: RepeatMode = .off
    var activeAudioShuffle: Bool = false
    var audioBands: [Float] = Array(repeating: 0, count: 10)
    var audioBassBoost: Float = 0
    var audioCrossfade: Double = 3
    var audioReplayGainEnabled: Bool = true
    var audioGaplessEnabled: Bool = true
    var audioPreset: AudioEQPreset = .flat
    var audioSpatialMode: SpatialAudioMode = .normal
    var audioSpeedPreset: AudioSpeedPreset = .normal
    var audioVibeMode: AudioVibeMode = .none
    var audioAmbientLayer: AmbientBeatLayer = .none
    var audioAmbientLevel: Float = 0.35
    var audioPlayerTemplate: AudioPlayerTemplate = .appleMusic
    var audioLandscapeTemplate: AudioLandscapeTemplate = .splitStudio
    var audioBackdropMode: AudioBackdropMode = .blurredArtwork
    var audioCustomBackdropBlur: Double = 4.0
    var audioArtworkBackdropBlur: Double = 24.0
    var audioLyricsBackdropBlur: Double = 16.0
    var audioLyricsBlurMatchesPlayer: Bool = false
    var audioCustomBackdropGlobal: Bool = false
    var audioLyricDisplayStyle: LyricDisplayStyle = .standard
    var audioLyricFontScale: Double = 1.0
    var audioLyricEffectColorMode: LyricEffectColorMode = .artworkAuto
    var audioLyricEffectColorHex: String = "#7DD3FC"
    var audioEffectPalette: AudioEffectPalette = .albumAuto
    var audioLyricOffset: Double = 0
    var audioAutomixEnabled: Bool = false
    var audioAutomixDuration: Double = 7.0
    var lyricTranslationLanguage: LyricTranslationLanguage = .vi
    var novelAmbientSound: NovelAmbientSound = .off
    var novelAmbientVolume: Double = 0.35
    var novelSystemVoiceID: String = ""
    var novelAIVoiceOverride: String = ""
    var pendingPlaylistEntries: [AudioQueueEntry]? = nil
    var forceResumeOnPlayerOpen: Bool = false
    var activeAutomixNextIndex: Int? = nil

    // Persistence dirty flags, auto-dismiss tasks & debounced background save handle (non-observed)
    @ObservationIgnored private var passwordsDirty = false
    @ObservationIgnored private var bookmarksDirty = false
    @ObservationIgnored private var pinDirty = false
    @ObservationIgnored private var translatedChaptersDirty = false
    @ObservationIgnored private var dirtySourceIDs: Set<String> = []
    @ObservationIgnored private var removedSourceIDs: Set<String> = []
    @ObservationIgnored private var lastPersistedSourceSig: [String: String] = [:]
    @ObservationIgnored private var persistDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var hudDismissTask: Task<Void, Never>?
    @ObservationIgnored private var errorDismissTask: Task<Void, Never>?

    // O(1) Memoized CatalogWorkGrouper, item-by-ID & pre-folded search index caches
    struct SourceSearchEntry: Sendable {
        let sourceID: SourceID
        let work: CatalogWork
        let foldedHaystack: String
    }

    @ObservationIgnored private var workGroupCache: [String: (sig: String, works: [CatalogWork], byID: [String: CatalogWork])] = [:]
    @ObservationIgnored private var itemLookupCache: [String: (sig: String, byID: [String: CatalogItem])] = [:]
    @ObservationIgnored private var searchIndexCache: [String: (sig: String, entries: [SourceSearchEntry])] = [:]

    private func workCacheSignature(for source: SourceManifest) -> String {
        let count = source.catalog.count
        let first = source.catalog.first?.id ?? ""
        let last = source.catalog.last?.id ?? ""
        let mid = count > 2 ? source.catalog[count / 2].id : ""
        let firstCover = source.catalog.first?.coverURL ?? ""
        return "\(count)|\(first)|\(mid)|\(last)|\(firstCover.count)"
    }

    private func invalidateSourceCaches(for sourceID: SourceID) {
        let key = sourceID.rawValue
        workGroupCache.removeValue(forKey: key)
        itemLookupCache.removeValue(forKey: key)
        searchIndexCache.removeValue(forKey: key)
        dirtySourceIDs.insert(key)
    }

    func groupedWorks(for source: SourceManifest) -> [CatalogWork] {
        let key = source.id.rawValue
        let sig = workCacheSignature(for: source)
        if let hit = workGroupCache[key], hit.sig == sig {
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
        workGroupCache[key] = (sig, works, lookup)
        return works
    }

    func work(forWorkID workID: String, in source: SourceManifest) -> CatalogWork? {
        _ = groupedWorks(for: source)
        return workGroupCache[source.id.rawValue]?.byID[workID]
    }

    func itemByID(for source: SourceManifest) -> [String: CatalogItem] {
        let key = source.id.rawValue
        let sig = workCacheSignature(for: source)
        if let hit = itemLookupCache[key], hit.sig == sig {
            return hit.byID
        }
        var map: [String: CatalogItem] = Dictionary(minimumCapacity: source.catalog.count)
        for item in source.catalog {
            map[item.id] = item
        }
        itemLookupCache[key] = (sig, map)
        return map
    }

    // Cinema per-series Intro/Outro skip markers, Audio Mode, and 2-tier In-Stream Ad Blocker preferences
    var seriesSkipMarkers: [String: SeriesSkipMarkers] = [:]
    var cinemaAudioMode: CinemaAudioMode = .standard
    var cinemaVolumeBoost: Double = 1.0
    var cinemaHLSAdBlockEnabled: Bool = true
    var cinemaBurnInAdDetectEnabled: Bool = false
    var cinemaBurnInAutoSkip: Bool = false
    var cinemaCustomAdKeywords: [String] = []
    var cinemaBannerMaskFraction: Double = 0.0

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
    var cinemaCustomColorPresets: [CinemaColorPreset] = []
    var cinemaGlobalColorPresetID: String = CinemaColorPreset.originalID
    var cinemaSeriesColorPresetMap: [String: String] = [:]
    @ObservationIgnored var transientSearchItems: [String: CatalogItem] = [:]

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
    private var backgroundAutomixTask: Task<Void, Never>?
    private var backgroundAutomixArmedTrackID: String?
    private var metadataHarvestTasks: [String: Task<Void, Never>] = [:]

    func tickBackgroundAudio(now: Date) {
        guard let currentTrack = activeAudioItem, audioEngine.playing else { return }
        let effectiveCrossfade = audioAutomixEnabled ? 0 : audioCrossfade
        audioEngine.tick(date: now, crossfade: effectiveCrossfade, replayGain: audioReplayGainEnabled)
        audioEngine.syncAutomixState()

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

        // Handle DJ Automix seamlessly even when AudioPlayerView is minimized to the Mini-Bar!
        let done = audioEngine.consumeAutomixCompleted()
        if done.completed {
            backgroundAutomixArmedTrackID = nil
            let plannedIdx = activeAutomixNextIndex
            activeAutomixNextIndex = nil
            if !sleepTimer.endOfTrack, let nextIdx = plannedIdx ?? resolvedNextBackgroundIndex() {
                advanceBackgroundTo(index: nextIdx, seek: max(0, done.elapsedSeconds))
            } else {
                audioEngine.cancelAutomix()
                advanceBackgroundAudio()
            }
            return
        }

        if audioAutomixEnabled && activeAudioRepeatMode != .one && !sleepTimer.endOfTrack && !audioEngine.isAutomixing {
            let remaining = audioEngine.duration - audioEngine.seconds
            let mixDur = min(max(3.5, audioAutomixDuration), max(3.5, audioEngine.duration * 0.25))
            if audioEngine.duration > 18 && remaining <= mixDur && remaining > 1.2 && backgroundAutomixArmedTrackID != currentTrack.id {
                triggerBackgroundAutomix(currentTrack: currentTrack, duration: min(mixDur, max(2.0, remaining - 0.3)))
            }
        }

        if audioEngine.shouldAdvance {
            audioEngine.shouldAdvance = false
            advanceBackgroundAudio()
        }
    }

    private func resolvedNextBackgroundIndex() -> Int? {
        let count = !activeAudioQueueEntries.isEmpty ? activeAudioQueueEntries.count : activeAudioQueue.count
        guard count > 0 else { return nil }
        if activeAudioShuffle && count > 1 {
            let candidates = (0..<count).filter { $0 != activeAudioQueueIndex }
            return candidates.randomElement() ?? ((activeAudioQueueIndex + 1) % count)
        }
        let nextIdx = activeAudioQueueIndex + 1
        if nextIdx < count { return nextIdx }
        if activeAudioRepeatMode == .all { return 0 }
        return nil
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

    private func triggerBackgroundAutomix(currentTrack: CatalogItem, duration mixDuration: Double) {
        guard let nextIdx = resolvedNextBackgroundIndex(),
              let nextEntry = backgroundEntry(at: nextIdx),
              nextEntry.item.id != currentTrack.id else { return }
        let trackID = currentTrack.id
        backgroundAutomixArmedTrackID = trackID
        backgroundAutomixTask?.cancel()
        backgroundAutomixTask = Task {
            let nextLocalURL: URL? = await {
                if let raw = nextEntry.item.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
                    return url
                }
                if let cached = await AudioStreamCache.shared.cachedURL(for: nextEntry.item) {
                    return cached
                }
                return await AudioStreamCache.shared.cacheInBackground(item: nextEntry.item)
            }()
            guard !Task.isCancelled,
                  audioAutomixEnabled,
                  !sleepTimer.endOfTrack,
                  audioEngine.playing,
                  activeAudioItem?.id == trackID,
                  let nextLocalURL,
                  !AudioFormatSupport.requiresExtendedDecoder(badge: nextEntry.item.badge, url: nextLocalURL) else { return }

            if !audioEngine.isUsingLocalDSPEngine {
                let currentLocal: URL? = await {
                    if let raw = currentTrack.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
                        return url
                    }
                    if let cached = await AudioStreamCache.shared.cachedURL(for: currentTrack) {
                        return cached
                    }
                    return await AudioStreamCache.shared.cacheInBackground(item: currentTrack)
                }()
                guard !Task.isCancelled, activeAudioItem?.id == trackID, let currentLocal else { return }
                await audioEngine.ensureLocalStudioEngine(localURL: currentLocal, originalItem: currentTrack)
            }

            guard !Task.isCancelled,
                  audioAutomixEnabled,
                  !sleepTimer.endOfTrack,
                  audioEngine.playing,
                  activeAudioItem?.id == trackID,
                  audioEngine.isUsingLocalDSPEngine else { return }

            let liveRemaining = max(1.8, audioEngine.duration - audioEngine.seconds - 0.15)
            activeAutomixNextIndex = nextIdx
            audioEngine.startAutomix(nextURL: nextLocalURL, nextTitle: nextEntry.item.title, duration: min(mixDuration, liveRemaining))
            publishBackgroundNowPlaying()
        }
    }

    private func advanceBackgroundAudio() {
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
        guard let entry = backgroundEntry(at: idx) else {
            audioEngine.pause()
            publishBackgroundNowPlaying()
            return
        }
        activeAudioQueueIndex = idx
        activeAudioSourceID = entry.sourceID
        activeAudioItem = entry.item
        playBackgroundTrack(entry.item, seek: seek)
    }

    private func playBackgroundTrack(_ track: CatalogItem, seek: Double = 0) {
        backgroundAdvanceTask?.cancel()
        backgroundAutomixTask?.cancel()
        backgroundAutomixArmedTrackID = nil
        activeAutomixNextIndex = nil
        audioEngine.cancelAutomix()
        let trackID = track.id
        let sid = activeAudioSourceID ?? SourceID(rawValue: "meine.demo")
        activeAudioArtwork = nil
        backgroundAdvanceTask = Task {
            let offlineURL = downloads.localMediaURL(sourceID: sid, itemID: trackID)
            let cachedLocal: URL?
            if let offlineURL {
                cachedLocal = offlineURL
            } else {
                cachedLocal = await AudioStreamCache.shared.cachedURL(for: track)
            }
            guard !Task.isCancelled, activeAudioItem?.id == trackID else { return }
            var playable = track
            if let cachedLocal {
                playable.streamURL = cachedLocal.absoluteString
            }
            audioEngine.applyAudioMode(
                spatial: audioSpatialMode,
                speed: audioSpeedPreset,
                vibe: audioVibeMode,
                ambientLayer: audioAmbientLayer,
                ambientLevel: audioAmbientLevel
            )
            audioEngine.play(item: playable, seek: seek, bands: audioBands, bass: audioBassBoost, replayGain: audioReplayGainEnabled) { _ in }
            publishBackgroundNowPlaying()
            let following = resolvedNextBackgroundIndex().flatMap { backgroundEntry(at: $0)?.item }
            let automixOn = audioAutomixEnabled
            Task.detached(priority: .utility) { [weak self] in
                let saved = await AudioStreamCache.shared.cacheInBackground(item: track)
                if let saved {
                    await Task { @MainActor [weak self] in
                        guard let self, self.activeAudioItem?.id == trackID else { return }
                        if self.audioEngine.requiresLocalEngineFallback {
                            await self.audioEngine.upgradeToLocalDSPIfNeeded(localURL: saved, originalItem: track)
                        } else if automixOn {
                            await self.audioEngine.ensureLocalStudioEngine(localURL: saved, originalItem: track)
                        }
                    }.value
                }
                if let following, following.id != track.id {
                    await AudioStreamCache.shared.prefetchNext(item: following)
                }
            }
        }
    }

    private func publishBackgroundNowPlaying() {
        guard let track = activeAudioItem else { return }
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist ?? track.subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: audioEngine.effectiveAudioSeconds,
            MPMediaItemPropertyPlaybackDuration: audioEngine.duration,
            MPNowPlayingInfoPropertyPlaybackRate: audioEngine.playing ? Double(audioEngine.effectiveVarispeedRate) : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    init() {
        sources = [SampleCatalog.bundledManifest()]
        presets = AIPresetTemplate.defaultLibrary()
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

    func markChapterTranslated(chapterID: String, cacheKey: String, text: String) {
        translatedChapters[cacheKey] = text
        translatedChapterIDs.insert(chapterID)
        translatedChaptersDirty = true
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
        scheduleDebouncedPersist()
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
        if let source = sources.first(where: { $0.id == sourceID }),
           let found = itemByID(for: source)[itemID] {
            return found
        }
        return transientSearchItems["\(sourceID.rawValue)::\(itemID)"]
    }

    func registerTransientSearchItem(sourceID: SourceID, item: CatalogItem) {
        transientSearchItems["\(sourceID.rawValue)::\(item.id)"] = item
        // Bound transient cache cleanly at 300 entries
        if transientSearchItems.count > 300 {
            let overflow = transientSearchItems.count - 200
            for key in transientSearchItems.keys.prefix(overflow) {
                transientSearchItems.removeValue(forKey: key)
            }
        }
    }

    // MARK: - Sources, ETag Refresh, Local Bookmarks & Biometric Lock

    func importManifest(_ manifest: SourceManifest) {
        var cleanManifest = manifest
        cleanManifest.catalog = MediaFolderGrouper.repairLegacyCatalog(manifest.catalog, sourceID: manifest.id.rawValue)

        invalidateSourceCaches(for: cleanManifest.id)
        removedSourceIDs.remove(cleanManifest.id.rawValue)
        if let index = sources.firstIndex(where: { $0.id == cleanManifest.id }) {
            var merged = cleanManifest
            merged.passwordProtected = sources[index].passwordProtected || cleanManifest.passwordProtected
            if merged.design == nil { merged.design = sources[index].design }
            merged.catalog = preserveHarvestedMetadata(incoming: merged.catalog, existing: sources[index].catalog)
            sources[index] = merged
        } else {
            sources.append(cleanManifest)
        }
        // Automatically focus the newly imported source in its own isolated space
        activeHomeSourceID = cleanManifest.id.rawValue
        isMergedHome = false
        persistSoon()
        showHUD("Đã nạp nguồn \(cleanManifest.name)")

        // Hydrate ONLY dynamic remote upstreams (Google Drive Public, REST, Scraper, GraphQL) — never `.local` folders!
        if cleanManifest.hasDynamicUpstream {
            Task {
                await rehydrateSource(cleanManifest.id)
            }
        } else if cleanManifest.catalog.contains(where: { $0.kind == .music }) {
            harvestMetadataForSource(cleanManifest.id)
        }
    }

    func rehydrateSource(_ sourceID: SourceID) async {
        guard let current = sources.first(where: { $0.id == sourceID }),
              current.hasDynamicUpstream else { return }
        hydratingSourceIDs.insert(sourceID.rawValue)
        defer { hydratingSourceIDs.remove(sourceID.rawValue) }

        let hydrated = await UpstreamRunner.hydrate(current)
        if !hydrated.catalog.isEmpty,
           let idx = sources.firstIndex(where: { $0.id == hydrated.id }) {
            var updated = hydrated
            updated.design = sources[idx].design ?? hydrated.design
            updated.passwordProtected = sources[idx].passwordProtected
            updated.catalog = preserveHarvestedMetadata(incoming: updated.catalog, existing: sources[idx].catalog)
            invalidateSourceCaches(for: sourceID)
            sources[idx] = updated
            persistSoon()
            harvestMetadataForSource(sourceID)
        }
    }

    private func preserveHarvestedMetadata(incoming: [CatalogItem], existing: [CatalogItem]) -> [CatalogItem] {
        guard !existing.isEmpty else { return incoming }
        let byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        return incoming.map { item in
            guard let old = byID[item.id] else { return item }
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

    /// Removes stale local `meine-artwork-cache` file URLs whose underlying files were evicted or container-relocated.
    func sanitizeStaleCacheCovers() {
        var changed = false
        for sIdx in sources.indices {
            var sourceChanged = false
            for iIdx in sources[sIdx].catalog.indices {
                if let cover = sources[sIdx].catalog[iIdx].coverURL,
                   cover.contains("meine-artwork-cache"),
                   !AudioMetadataHarvester.artworkFileExists(for: cover) {
                    sources[sIdx].catalog[iIdx].coverURL = nil
                    sourceChanged = true
                    changed = true
                }
            }
            if sourceChanged {
                invalidateSourceCaches(for: sources[sIdx].id)
            }
        }
        if let active = activeAudioItem,
           let cover = active.coverURL,
           cover.contains("meine-artwork-cache"),
           !AudioMetadataHarvester.artworkFileExists(for: cover) {
            activeAudioItem?.coverURL = nil
            changed = true
        }
        if changed { scheduleDebouncedPersist() }
    }

    /// Clears harvested local artwork cache references after user empties cache in Settings so tracks cleanly re-harvest.
    func clearHarvestedArtworkReferences() {
        sanitizeStaleCacheCovers()
        if let active = selectedHomeSource, active.catalog.contains(where: { $0.kind == .music }) {
            harvestMetadataForSource(active.id)
        }
    }

    /// Harvests embedded MP4/ID3 artwork, title, artist, album, duration, and lyrics for a source's music tracks
    /// using bounded concurrency (3 parallel Byte-Range reads) and batched UI updates (every 6 items + final flush).
    func harvestMetadataForSource(_ sourceID: SourceID, limit: Int = 24) {
        guard let src = sources.first(where: { $0.id == sourceID }) else { return }
        let targets = src.catalog
            .filter {
                $0.kind == .music && $0.streamURL != nil
                    && ($0.coverURL == nil || !AudioMetadataHarvester.artworkFileExists(for: $0.coverURL) || $0.duration == nil)
            }
            .prefix(limit)
        let snapshot = Array(targets)
        guard !snapshot.isEmpty else { return }

        metadataHarvestTasks[sourceID.rawValue]?.cancel()
        metadataHarvestTasks[sourceID.rawValue] = Task(priority: .utility) { [weak self] in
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
        }
    }

    /// Lazily harvests metadata for a single visible music item (throttled internally by AudioMetadataHarvester's 3-slot gate).
    func harvestMetadataForItem(sourceID: SourceID, itemID: String) async {
        guard let item = item(sourceID: sourceID, itemID: itemID),
              item.kind == .music,
              item.streamURL != nil else { return }
        let coverMissing = item.coverURL == nil || !AudioMetadataHarvester.artworkFileExists(for: item.coverURL)
        guard coverMissing || item.duration == nil else { return }
        if let meta = await AudioMetadataHarvester.shared.harvest(item: item) {
            applyHarvestedMetadataBatch([(itemID, meta)], sourceID: sourceID)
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
        sources[sIdx].catalog = catalog
        invalidateSourceCaches(for: sourceID)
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
        customName: String? = nil,
        templateDesign: SourceDesignTheme? = nil,
        filterKind: MediaKind? = nil
    ) {
        let accessed = folderURL.startAccessingSecurityScopedResource()
        let trimmedCustom = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let displayName = trimmedCustom.isEmpty ? folderURL.lastPathComponent : trimmedCustom

        Task {
            activeBackgroundStatus = "Đang quét thư mục \(displayName)…"
            defer { activeBackgroundStatus = nil }

            // Perform bookmark creation (full security-scoped options: [] first!) AND folder enumeration completely off MainActor.
            let scanResult: (manifest: SourceManifest, bookmarkData: Data?) = await Task.detached(priority: .userInitiated) {
                let bookmark = (try? folderURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
                    ?? (try? folderURL.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil))
                let scanned = LocalFolderScanner.scanFolder(folderURL)
                return (scanned, bookmark)
            }.value

            var manifest = scanResult.manifest
            let bookmarkData = scanResult.bookmarkData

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
            guard !manifest.catalog.isEmpty else {
                if accessed { folderURL.stopAccessingSecurityScopedResource() }
                showError("Không tìm thấy tệp phim, nhạc, truyện hoặc sách trong thư mục \"\(manifest.name)\".")
                return
            }
            if let bookmarkData {
                let record = LocalFolderBookmark(
                    id: UUID().uuidString,
                    name: manifest.name,
                    bookmarkData: bookmarkData,
                    addedAt: Date(),
                    filterKindRaw: filterKind?.rawValue,
                    sourceIDRaw: manifest.id.rawValue
                )
                localBookmarks.removeAll { $0.sourceIDRaw == manifest.id.rawValue || $0.name == record.name }
                localBookmarks.append(record)
                bookmarksDirty = true
            }
            if accessed {
                if let prev = activeScopedURLs[manifest.id.rawValue], prev != folderURL {
                    prev.stopAccessingSecurityScopedResource()
                }
                activeScopedURLs[manifest.id.rawValue] = folderURL
            }
            importManifest(manifest)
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

    /// Handles files opened from iOS Files, Safari Downloads, AirDrop, or Share Sheet ("Mở bằng Meine").
    func handleIncomingExternalURL(_ url: URL) {
        guard url.isFileURL else { return }
        enum ExternalImportOutcome: Sendable {
            case manifest(SourceManifest)
            case playlistText(String)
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
                return .unsupported("Định dạng .\(ext.isEmpty ? "?" : ext) chưa có nội dung media đọc được.")
            }.value

            switch outcome {
            case .manifest(let manifest):
                importManifest(manifest)
                showHUD("Đã nạp nguồn \(manifest.name)")
            case .playlistText(let text):
                if importPublicPlaylistPayload(text) {
                    showHUD("Đã nhập danh sách phát")
                } else {
                    showError("Tệp JSON không đúng chuẩn nguồn hoặc danh sách Meine.")
                }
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
            var refreshedAny = false
            for bookmark in bookmarks {
                let resolved: (url: URL, accessed: Bool, manifest: SourceManifest, freshBookmark: Data?)? = await Task.detached(priority: .utility) {
                    var stale = false
                    guard let url = try? URL(resolvingBookmarkData: bookmark.bookmarkData, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                        return nil
                    }
                    let accessed = url.startAccessingSecurityScopedResource()
                    let manifest = LocalFolderScanner.scanFolder(url)
                    var fresh: Data? = nil
                    if stale {
                        fresh = (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
                            ?? (try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil))
                    }
                    return (url, accessed, manifest, fresh)
                }.value

                guard let resolved else { continue }
                var manifest = resolved.manifest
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
                    if let prev = activeScopedURLs[manifest.id.rawValue], prev != resolved.url {
                        prev.stopAccessingSecurityScopedResource()
                    }
                    activeScopedURLs[manifest.id.rawValue] = resolved.url
                }
                if let idx = sources.firstIndex(where: { $0.id == manifest.id }) {
                    var merged = manifest
                    merged.name = sources[idx].name
                    merged.passwordProtected = sources[idx].passwordProtected
                    if merged.design == nil { merged.design = sources[idx].design }
                    invalidateSourceCaches(for: manifest.id)
                    sources[idx] = merged
                    refreshedAny = true
                } else if !manifest.catalog.isEmpty {
                    invalidateSourceCaches(for: manifest.id)
                    sources.append(manifest)
                    refreshedAny = true
                }
            }
            if refreshedAny { persistSoon() }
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
            if var fresh = await SourceAutoUpdater.checkForUpdate(source: source),
               let idx = sources.firstIndex(where: { $0.id == source.id }) {
                if fresh.design == nil { fresh.design = sources[idx].design }
                fresh.catalog = MediaFolderGrouper.repairLegacyCatalog(fresh.catalog, sourceID: fresh.id.rawValue)
                invalidateSourceCaches(for: fresh.id)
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
        let removedNames = Set(sources.filter { $0.id == id }.map(\.name))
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
        dirtySourceIDs.remove(id.rawValue)
        lastPersistedSourceSig.removeValue(forKey: id.rawValue)
        removedSourceIDs.insert(id.rawValue)
        sources.removeAll { $0.id == id }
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

    var musicPlaylists: [VaultCollection] {
        visibleCollections.filter { $0.kind == .music && $0.collectionKind == .playlist }
    }

    var shortsPlaylists: [VaultCollection] {
        visibleCollections.filter { $0.kind == .shorts && $0.collectionKind == .playlist }
    }

    func allShortsForContinuousFeed(sourceID: SourceID, startingWith item: CatalogItem) -> [CatalogItem] {
        let catalog = sources.first(where: { $0.id == sourceID })?.catalog ?? [item]
        return ShortsFeedBuilder.buildContinuousFeed(startingWith: item, in: catalog)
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
        forceResumeOnPlayerOpen = true
        presentMiniPlayer = true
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
            var parts = "\(work.title) \(work.subtitle) \(item.artist ?? "") \(item.album ?? "") \(item.badge ?? "") \(item.tags.joined(separator: " ")) \(foldedSource)"
            if work.episodes.count > 1 {
                for ep in work.episodes.prefix(24) {
                    parts.append(" ")
                    parts.append(ep.title)
                }
            }
            let folded = parts.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: locale)
            entries.append(SourceSearchEntry(sourceID: sourceID, work: work, foldedHaystack: folded))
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
                let hay = "\(item.title) \(item.subtitle) \(item.artist ?? "") \(item.badge ?? "") \(source.name) \(item.tags.joined(separator: " "))"
                    .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
                if hay.contains(needle) { rows.append((source.id, item)) }
            }
        }
        return rows
    }

    /// High-speed off-MainActor work search backed by per-source pre-folded search indexes.
    func fastSearchWorks(
        query: String,
        scopeSourceIDs: Set<String>? = nil,
        limit: Int = 80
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

        // Gather already-indexed sources and build any uncached source indexes off-MainActor.
        var readyEntries: [SourceSearchEntry] = []
        var missingSpecs: [(key: String, sig: String, sourceID: SourceID, sourceName: String, works: [CatalogWork])] = []

        for source in pool {
            let key = source.id.rawValue
            let sig = workCacheSignature(for: source)
            if let hit = searchIndexCache[key], hit.sig == sig {
                readyEntries.append(contentsOf: hit.entries)
            } else {
                let works = groupedWorks(for: source)
                missingSpecs.append((key, sig, source.id, source.name, works))
            }
        }

        let builtAndFiltered: (built: [(key: String, sig: String, entries: [SourceSearchEntry])], hits: [(SourceID, CatalogWork)]) = await Task.detached(priority: .userInitiated) {
            var built: [(key: String, sig: String, entries: [SourceSearchEntry])] = []
            var allEntries = readyEntries
            for spec in missingSpecs {
                let entries = AppModel.buildSearchEntries(sourceID: spec.sourceID, sourceName: spec.sourceName, works: spec.works)
                built.append((spec.key, spec.sig, entries))
                allEntries.append(contentsOf: entries)
            }
            let needle = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
            guard !needle.isEmpty else { return (built, []) }
            let tokens = needle.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            var matched: [(SourceID, CatalogWork)] = []
            matched.reserveCapacity(min(limit, 32))
            for entry in allEntries {
                var ok = true
                for token in tokens {
                    if !entry.foldedHaystack.contains(token) {
                        ok = false
                        break
                    }
                }
                if ok {
                    matched.append((entry.sourceID, entry.work))
                    if matched.count >= limit { break }
                }
            }
            return (built, matched)
        }.value

        for item in builtAndFiltered.built {
            searchIndexCache[item.key] = (item.sig, item.entries)
        }
        return builtAndFiltered.hits
    }

    func liveSearchableSources(scopeSourceIDs: Set<String>? = nil) -> [SourceManifest] {
        let pool: [SourceManifest]
        if let scope = scopeSourceIDs, !scope.isEmpty {
            pool = visibleSources.filter { scope.contains($0.id.rawValue) }
        } else {
            pool = visibleSources
        }
        return pool.filter(\.hasLiveAPISearch)
    }

    func liveSearchAPI(_ query: String, scopeSourceIDs: Set<String>? = nil) async -> (hits: [(SourceID, CatalogItem)], errors: [String]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], []) }
        let targets = liveSearchableSources(scopeSourceIDs: scopeSourceIDs)
        guard !targets.isEmpty else { return ([], []) }

        var allHits: [(SourceID, CatalogItem)] = []
        var errors: [String] = []
        await withTaskGroup(of: (SourceID, [CatalogItem], String?).self) { group in
            for source in targets {
                group.addTask {
                    let res = await UpstreamRunner.search(source: source, query: trimmed, page: 1)
                    return (source.id, res.items, res.error)
                }
            }
            for await (sid, items, err) in group {
                for item in items {
                    registerTransientSearchItem(sourceID: sid, item: item)
                    allHits.append((sid, item))
                }
                if let err, !err.isEmpty {
                    errors.append(err)
                }
            }
        }
        return (allHits, errors)
    }

    // MARK: - Multi-Provider AI Manager (Open Minis Architecture)

    func upsertAIProvider(_ instance: AIProviderInstance, setActiveIfFirst: Bool) {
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
            activeAIProviderID = aiProviders.first(where: { $0.hasTextCapability && $0.isEnabled })?.id
        }
        if activeTTSProviderID == id {
            activeTTSProviderID = aiProviders.first(where: { $0.hasSpeechCapability && $0.isEnabled })?.id
        }
        syncActiveAIProviderToGateway()
        persistSoon()
    }

    func selectActiveAIProvider(_ id: String) {
        guard aiProviders.contains(where: { $0.id == id }) else { return }
        activeAIProviderID = id
        syncActiveAIProviderToGateway()
        persistSoon()
    }

    func selectActiveTTSProvider(_ id: String) {
        guard aiProviders.contains(where: { $0.id == id }) else { return }
        activeTTSProviderID = id
        persistSoon()
    }

    func gatewayConfig(for instance: AIProviderInstance, forSpeech: Bool = false) -> AIGatewayConfig {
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

    /// Model-first: any enabled provider exposing at least one text model can translate.
    var textCapableAIProviders: [AIProviderInstance] {
        aiProviders.filter { $0.isEnabled && $0.hasTextCapability }
    }

    /// Model-first: any enabled provider exposing at least one speech/audio model can run TTS.
    var ttsCapableAIProviders: [AIProviderInstance] {
        aiProviders.filter { $0.isEnabled && $0.hasSpeechCapability }
    }

    var activeTTSProviderInstance: AIProviderInstance? {
        if let ttsID = activeTTSProviderID,
           let inst = ttsCapableAIProviders.first(where: { $0.id == ttsID }) {
            return inst
        }
        return ttsCapableAIProviders.first
    }

    func activeTTSGatewayConfig() -> AIGatewayConfig {
        var cfg: AIGatewayConfig
        if let inst = activeTTSProviderInstance {
            cfg = gatewayConfig(for: inst, forSpeech: true)
            scheduleOAuthRefreshIfExpiring(for: inst)
        } else {
            cfg = aiConfig
        }
        let voiceOverride = novelAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !voiceOverride.isEmpty {
            cfg.ttsVoiceID = voiceOverride
        }
        return cfg
    }

    func syncActiveAIProviderToGateway() {
        if let active = aiProviders.first(where: { $0.id == activeAIProviderID }) {
            aiConfig = gatewayConfig(for: active, forSpeech: false)
            applyAIConfig()
            scheduleOAuthRefreshIfExpiring(for: active)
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
                let sourcesDir = dir.appendingPathComponent("sources", isDirectory: true)
                let decoder = JSONDecoder()
                let isSplit = blob.splitSourceCatalogs == true
                var migratedSources = blob.sources

                if isSplit {
                    for idx in migratedSources.indices {
                        let sid = migratedSources[idx].id.rawValue
                        let catURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: sid)).json")
                        if let catData = try? Data(contentsOf: catURL),
                           let items = try? decoder.decode([CatalogItem].self, from: catData) {
                            migratedSources[idx].catalog = items
                            lastPersistedSourceSig[sid] = workCacheSignature(for: migratedSources[idx])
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

                // Keep bundled sample upgraded to current playable catalog version
                if let demoIdx = migratedSources.firstIndex(where: { $0.id.rawValue == "meine.demo" && $0.version != SampleCatalog.currentVersion }) {
                    migratedSources[demoIdx] = SampleCatalog.bundledManifest()
                    dirtySourceIDs.insert("meine.demo")
                }
                sources = migratedSources
            }
            progressByKey = Dictionary(uniqueKeysWithValues: blob.progress.map { (progressKey($0.ref), $0) })
            vault = blob.vault
            publicCollections = blob.publicCollections ?? []
            contexts = Dictionary(uniqueKeysWithValues: blob.contexts.map { ($0.storyID, $0) })
            if let translatedData = try? Data(contentsOf: dir.appendingPathComponent("translated_chapters.json")),
               let splitTranslated = try? JSONDecoder().decode([String: String].self, from: translatedData) {
                translatedChapters = splitTranslated
            } else {
                translatedChapters = blob.translatedChapters ?? [:]
                if !translatedChapters.isEmpty {
                    translatedChaptersDirty = true
                }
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
            if let markers = blob.seriesSkipMarkers { seriesSkipMarkers = markers }
            if let cam = blob.cinemaAudioMode { cinemaAudioMode = cam }
            if let cvb = blob.cinemaVolumeBoost { cinemaVolumeBoost = min(max(cvb, 1.0), 2.0) }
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
            activeHomeSourceID = blob.activeHomeSourceID
            isMergedHome = blob.isMergedHome ?? false
            mergedTemplate = blob.mergedTemplate ?? .shelf
            mergedSourceIDs = Set(blob.mergedSourceIDs ?? [])
            if let spatial = blob.audioSpatialMode { audioSpatialMode = spatial }
            if let speed = blob.audioSpeedPreset { audioSpeedPreset = speed }
            if let vibe = blob.audioVibeMode { audioVibeMode = vibe }
            if let tpl = blob.audioPlayerTemplate { audioPlayerTemplate = tpl }
            if let lTpl = blob.audioLandscapeTemplate { audioLandscapeTemplate = lTpl }
            if let bg = blob.audioBackdropMode { audioBackdropMode = bg }
            if let cBlur = blob.audioCustomBackdropBlur { audioCustomBackdropBlur = min(max(cBlur, 0.0), 32.0) }
            if let aBlur = blob.audioArtworkBackdropBlur { audioArtworkBackdropBlur = min(max(aBlur, 0.0), 32.0) }
            if let lBlur = blob.audioLyricsBackdropBlur { audioLyricsBackdropBlur = min(max(lBlur, 0.0), 32.0) }
            if let lSync = blob.audioLyricsBlurMatchesPlayer { audioLyricsBlurMatchesPlayer = lSync }
            if let cGlob = blob.audioCustomBackdropGlobal { audioCustomBackdropGlobal = cGlob }
            if let lds = blob.audioLyricDisplayStyle { audioLyricDisplayStyle = lds }
            if let lfs = blob.audioLyricFontScale { audioLyricFontScale = min(max(lfs, 0.85), 1.35) }
            if let lcm = blob.audioLyricEffectColorMode { audioLyricEffectColorMode = lcm }
            if let lch = blob.audioLyricEffectColorHex { audioLyricEffectColorHex = LyricEffectColorMode.normalizeHex(lch) }
            if let nAmb = blob.novelAmbientSound { novelAmbientSound = nAmb }
            if let nVol = blob.novelAmbientVolume { novelAmbientVolume = min(max(nVol, 0.0), 1.0) }
            if let nSys = blob.novelSystemVoiceID { novelSystemVoiceID = nSys }
            if let nVoice = blob.novelAIVoiceOverride { novelAIVoiceOverride = nVoice }
            if let ep = blob.audioEffectPalette { audioEffectPalette = ep }
            if let lo = blob.audioLyricOffset { audioLyricOffset = min(max(lo, -5.0), 5.0) }
            if let savedBands = blob.audioBands, savedBands.count == 10 { audioBands = savedBands }
            if let savedBass = blob.audioBassBoost { audioBassBoost = savedBass }
            if let am = blob.audioAutomixEnabled { audioAutomixEnabled = am }
            if let amd = blob.audioAutomixDuration { audioAutomixDuration = amd }
            if let ltl = blob.lyricTranslationLanguage { lyricTranslationLanguage = ltl }
            audioEngine.apply(bands: audioBands, bass: audioBassBoost)
            audioEngine.applyAudioMode(
                spatial: audioSpatialMode,
                speed: audioSpeedPreset,
                vibe: audioVibeMode,
                ambientLayer: audioAmbientLayer,
                ambientLevel: audioAmbientLevel
            )
        }

        theme.loadSavedHomeWallpaperAsync()
        CustomFontManager.registerAllSaved(customFonts)
        Task { await LRUDiskCache.shared.setQuota(gigabytes: cacheQuotaGB) }

        if let data = KeychainStore.get(account: "ai.gateway"),
           let config = try? JSONDecoder().decode(AIGatewayConfig.self, from: data) {
            aiConfig = config
            Task { await AIGatewayClient.shared.setConfig(config) }
            // Migrate legacy single AI config into Manage Providers list on first upgrade
            if aiProviders.isEmpty && (!config.apiKey.isEmpty || config.baseURL != AIGatewayConfig.empty.baseURL) {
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
                aiProviders = [migrated]
                activeAIProviderID = migrated.id
            }
        }
        if !aiProviders.isEmpty {
            syncActiveAIProviderToGateway()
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

        // Clean up any stale local artwork cache paths (e.g. after cache eviction or container UUID change)
        sanitizeStaleCacheCovers()

        // Silently rehydrate public Google Drive sources on launch so newly added .lrc/.ttml/.yrc/.krc sidecars pair automatically!
        let driveSources = visibleSources.filter { src in
            src.upstreams.contains(where: { $0.kind == .googleDrivePublic })
        }
        if !driveSources.isEmpty {
            Task(priority: .utility) { [weak self] in
                for src in driveSources {
                    await self?.rehydrateSource(src.id)
                }
            }
        }

        // Automatically harvest embedded album artwork & track durations for the active source on startup
        if let active = selectedHomeSource, active.catalog.contains(where: { $0.kind == .music }) {
            harvestMetadataForSource(active.id)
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

    private func makePersistenceSnapshotAndClearDirtyFlags() -> PersistenceSnapshot {
        // Split heavy per-source catalogs out of library.json so progress/settings saves stay tiny (~15 KB).
        var stubSources: [SourceManifest] = []
        stubSources.reserveCapacity(sources.count)
        var dirtyCatalogs: [String: [CatalogItem]] = [:]

        for src in sources {
            let sid = src.id.rawValue
            let sig = workCacheSignature(for: src)
            if dirtySourceIDs.contains(sid) || lastPersistedSourceSig[sid] != sig {
                dirtyCatalogs[sid] = src.catalog
                lastPersistedSourceSig[sid] = sig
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
            audioLyricEffectColorHex: audioLyricEffectColorHex
        )

        let dir = supportDir()
        let translatedSnapshot: [String: String]? = translatedChaptersDirty ? translatedChapters : nil
        let privateSnapshot: [VaultCollection]? = privateVaultLoaded ? privateCollections : nil
        let passwordsSnapshot: [String: PasswordHash]? = passwordsDirty ? passwords : nil
        let pinSnapshot: PasswordHash? = pinDirty ? privateVaultPINHash : nil
        let bookmarksSnapshot: [LocalFolderBookmark]? = bookmarksDirty ? localBookmarks : nil
        let removedSnapshot = Array(removedSourceIDs)

        translatedChaptersDirty = false
        passwordsDirty = false
        pinDirty = false
        bookmarksDirty = false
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
            localBookmarks: bookmarksSnapshot
        )
    }

    func persistSoon(immediate: Bool = false) {
        persistDebounceTask?.cancel()
        if immediate {
            let payload = makePersistenceSnapshotAndClearDirtyFlags()
            persistDebounceTask = Task.detached(priority: .utility) {
                await PersistenceActor.shared.write(payload)
            }
        } else {
            persistDebounceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled, let self else { return }
                let payload = self.makePersistenceSnapshotAndClearDirtyFlags()
                await PersistenceActor.shared.write(payload)
            }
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
            let oldIDs = Set(sources.map(\.id.rawValue))
            let newIDs = Set(payload.sources.map(\.id.rawValue))
            for removed in oldIDs.subtracting(newIDs) {
                removedSourceIDs.insert(removed)
            }
            workGroupCache.removeAll()
            itemLookupCache.removeAll()
            searchIndexCache.removeAll()
            lastPersistedSourceSig.removeAll()
            sources = payload.sources
            for src in sources {
                dirtySourceIDs.insert(src.id.rawValue)
            }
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
        persistSoon(immediate: true)
    }

    private func supportDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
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
}

private actor PersistenceActor {
    static let shared = PersistenceActor()

    func write(_ snap: PersistenceSnapshot) {
        let encoder = JSONEncoder()
        let sourcesDir = snap.dir.appendingPathComponent("sources", isDirectory: true)

        // Crash-safe ordering: persist dirty split source catalog files BEFORE updating library.json stub manifest.
        if !snap.dirtySourceCatalogs.isEmpty || !snap.removedSourceIDs.isEmpty {
            try? FileManager.default.createDirectory(at: sourcesDir, withIntermediateDirectories: true)
            for (sourceID, items) in snap.dirtySourceCatalogs {
                if let catData = try? encoder.encode(items) {
                    let fileURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: sourceID)).json")
                    try? catData.write(to: fileURL, options: .atomic)
                }
            }
            for removedID in snap.removedSourceIDs {
                let fileURL = sourcesDir.appendingPathComponent("\(StableHash.sha256Hex(of: removedID)).json")
                try? FileManager.default.removeItem(at: fileURL)
            }
        }

        if let data = try? encoder.encode(snap.blob) {
            try? data.write(to: snap.dir.appendingPathComponent("library.json"), options: .atomic)
        }
        if let translated = snap.translatedChapters,
           let tData = try? encoder.encode(translated) {
            try? tData.write(to: snap.dir.appendingPathComponent("translated_chapters.json"), options: .atomic)
        }
        if let priv = snap.privateCollections,
           let plain = try? encoder.encode(priv),
           let sealed = try? VaultCrypto.seal(plaintext: plain, key: VaultCrypto.devicePrivateVaultKey()) {
            try? sealed.write(to: snap.dir.appendingPathComponent("private_vault.sealed"), options: .atomic)
        }
        if let passwords = snap.passwords, let data = try? encoder.encode(passwords) {
            KeychainStore.set(data, account: "source.passwords")
        }
        if let pin = snap.pinHash, let data = try? encoder.encode(pin) {
            KeychainStore.set(data, account: "vault.pin")
        }
        if let bookmarks = snap.localBookmarks, let data = try? encoder.encode(bookmarks) {
            KeychainStore.set(data, account: "local.bookmarks")
        }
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
