import AVFoundation
import AVKit
import Combine
import SwiftUI
import UIKit

// MARK: - Non-Observable Resolution, Series & Lookahead Store (Zero Background Card Re-Renders)

struct ResolvedShortStream {
    var url: URL
    var upstream: URL?
    var expiresAt: Date?
    var subtitles: [VaxSubtitleTrack]
    var mimeType: String? = nil
    var resolvedAt: Date = Date()

    var isExpired: Bool {
        if let expiresAt { return Date() >= expiresAt }
        return false
    }
}

@MainActor
final class ShortsResolutionStore {
    static let maxEntries = 48
    static let defaultTTLSeconds: TimeInterval = 600
    static let inlineHLSTTLSeconds: TimeInterval = 300
    static let cloudTTLSeconds: TimeInterval = 1200
    static let maxTTLSeconds: TimeInterval = 3600

    struct InFlightResolution {
        let token: UUID
        let task: Task<ResolvedShortStream?, Never>
        let includesWebViewSniff: Bool
    }

    private struct InFlightPrefetch {
        let token: UUID
        let task: Task<Void, Never>
    }

    private struct PendingPrefetch {
        let entryID: String
        var priority: Int
        var run: @MainActor () async -> Void
    }

    private var streams: [String: ResolvedShortStream] = [:]
    var hydratedSeriesByKey: [String: [CatalogItem]] = [:]
    var resolvedMirrorsByEntry: [String: [String]] = [:]
    var savedFractionByEntryID: [String: Double] = [:]
    var didAutoRetryExpired: Set<String> = []
    var lastInstantResumedEntryID: String? = nil
    private var inFlightResolutions: [String: InFlightResolution] = [:]
    private var inFlightPrefetches: [String: InFlightPrefetch] = [:]
    private var pendingPrefetches: [PendingPrefetch] = []
    private var maxConcurrentPrefetches: Int = 2
    var lookaheadDebounceTask: Task<Void, Never>?
    var lookaheadCoordinatorTask: Task<Void, Never>?
    var deferredLookaheadTask: Task<Void, Never>?
    var scrollPhase: CompatScrollPhase = .idle

    var count: Int { streams.count }

    static func defaultTTL(for url: URL, upstream: URL?) -> TimeInterval? {
        if url.isFileURL { return nil }
        let host = (url.host ?? "").lowercased()
        if (host == "127.0.0.1" || host == "localhost") && url.path.lowercased().contains("/offline-hls/") {
            return nil
        }
        let s1 = (url.scheme ?? "").lowercased()
        let s2 = (upstream?.scheme ?? "").lowercased()
        if s1 == "meine-hls-inline" || s2 == "meine-hls-inline" {
            return inlineHLSTTLSeconds
        }
        let isCloud: (URL) -> Bool = { u in
            DrivePublicResolver.isGoogleDriveDownloadURL(u)
                || CloudDriveResolver.isDeferredCloudURL(u)
                || CloudMediaTypeSniffer.isCloudHost(u)
                || CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(u)
        }
        if isCloud(url) || (upstream.map(isCloud) ?? false) {
            return cloudTTLSeconds
        }
        return defaultTTLSeconds
    }

    static func makeStream(
        url: URL,
        upstream: URL?,
        expiresAt: Date?,
        subtitles: [VaxSubtitleTrack],
        mimeType: String?
    ) -> ResolvedShortStream {
        let now = Date()
        let effectiveExpiry: Date? = {
            guard let ttl = defaultTTL(for: url, upstream: upstream) else { return nil }
            let ceiling = now.addingTimeInterval(maxTTLSeconds)
            let target = expiresAt ?? now.addingTimeInterval(ttl)
            return min(target, ceiling)
        }()
        return ResolvedShortStream(
            url: url,
            upstream: upstream,
            expiresAt: effectiveExpiry,
            subtitles: subtitles,
            mimeType: mimeType,
            resolvedAt: now
        )
    }

    func stream(for entryID: String) -> ResolvedShortStream? {
        guard let entry = streams[entryID] else { return nil }
        if entry.isExpired {
            streams.removeValue(forKey: entryID)
            return nil
        }
        return entry
    }

    func setStream(
        _ stream: ResolvedShortStream,
        for entryID: String,
        indexByID: [String: Int] = [:],
        anchorIndex: Int? = nil
    ) {
        streams[entryID] = stream
        guard streams.count > Self.maxEntries else { return }
        let now = Date()
        streams = streams.filter { !($0.value.expiresAt.map { now >= $0 } ?? false) }
        while streams.count > Self.maxEntries {
            let victim = streams.keys
                .filter { $0 != entryID }
                .max { lhs, rhs in
                    if let anchor = anchorIndex {
                        let dl = indexByID[lhs].map { abs($0 - anchor) } ?? Int.max
                        let dr = indexByID[rhs].map { abs($0 - anchor) } ?? Int.max
                        if dl != dr { return dl < dr }
                    }
                    let tl = streams[lhs]?.resolvedAt ?? .distantPast
                    let tr = streams[rhs]?.resolvedAt ?? .distantPast
                    return tl > tr
                }
            guard let victim else { break }
            streams.removeValue(forKey: victim)
        }
    }

    func removeStream(for entryID: String) {
        streams.removeValue(forKey: entryID)
    }

    func invalidate(for entryID: String) {
        removeStream(for: entryID)
    }

    func startOrJoinResolution(
        entryID: String,
        allowWebViewSniff: Bool,
        operation: @escaping @MainActor () async -> ResolvedShortStream?
    ) -> (task: Task<ResolvedShortStream?, Never>, includesWebViewSniff: Bool) {
        if let existing = inFlightResolutions[entryID] {
            return (existing.task, existing.includesWebViewSniff)
        }
        let token = UUID()
        let task = Task<ResolvedShortStream?, Never> { @MainActor [weak self] in
            defer {
                if let self, self.inFlightResolutions[entryID]?.token == token {
                    self.inFlightResolutions.removeValue(forKey: entryID)
                }
            }
            return await operation()
        }
        inFlightResolutions[entryID] = InFlightResolution(
            token: token,
            task: task,
            includesWebViewSniff: allowWebViewSniff
        )
        return (task, allowWebViewSniff)
    }

    func setPrefetchConcurrency(_ limit: Int) {
        maxConcurrentPrefetches = max(0, limit)
        if maxConcurrentPrefetches == 0 {
            pendingPrefetches.removeAll()
        } else {
            pumpPrefetches()
        }
    }

    func enqueuePrefetch(
        entryID: String,
        priority: Int,
        run: @escaping @MainActor () async -> Void
    ) {
        guard maxConcurrentPrefetches > 0 else { return }
        if inFlightPrefetches[entryID] != nil { return }
        if let idx = pendingPrefetches.firstIndex(where: { $0.entryID == entryID }) {
            pendingPrefetches[idx].priority = min(pendingPrefetches[idx].priority, priority)
            pendingPrefetches[idx].run = run
        } else {
            pendingPrefetches.append(PendingPrefetch(entryID: entryID, priority: priority, run: run))
        }
        pendingPrefetches.sort { $0.priority < $1.priority }
        pumpPrefetches()
    }

    private func pumpPrefetches() {
        while inFlightPrefetches.count < maxConcurrentPrefetches, !pendingPrefetches.isEmpty {
            let next = pendingPrefetches.removeFirst()
            if inFlightPrefetches[next.entryID] != nil { continue }
            let token = UUID()
            let task = Task<Void, Never>(priority: .utility) { @MainActor [weak self] in
                defer {
                    if let self {
                        if self.inFlightPrefetches[next.entryID]?.token == token {
                            self.inFlightPrefetches.removeValue(forKey: next.entryID)
                        }
                        self.pumpPrefetches()
                    }
                }
                await next.run()
            }
            inFlightPrefetches[next.entryID] = InFlightPrefetch(token: token, task: task)
        }
    }

    func reconcileTasks(keepIDs: Set<String>, activeID: String?) {
        for (id, entry) in inFlightResolutions {
            if !keepIDs.contains(id) || (entry.includesWebViewSniff && id != activeID) {
                entry.task.cancel()
                inFlightResolutions.removeValue(forKey: id)
            }
        }
        pendingPrefetches.removeAll { !keepIDs.contains($0.entryID) }
        for (id, entry) in inFlightPrefetches where !keepIDs.contains(id) {
            entry.task.cancel()
            inFlightPrefetches.removeValue(forKey: id)
        }
        pumpPrefetches()
    }

    func cancelAllTasks() {
        lookaheadDebounceTask?.cancel()
        lookaheadDebounceTask = nil
        lookaheadCoordinatorTask?.cancel()
        lookaheadCoordinatorTask = nil
        deferredLookaheadTask?.cancel()
        deferredLookaheadTask = nil
        for (_, entry) in inFlightResolutions {
            entry.task.cancel()
        }
        inFlightResolutions.removeAll()
        pendingPrefetches.removeAll()
        for (_, entry) in inFlightPrefetches {
            entry.task.cancel()
        }
        inFlightPrefetches.removeAll()
    }
}

// MARK: - Vertical TikTok-Style Shorts Feed (4-Slot Warm Pool + Coalesced 3-5 Ahead Lookahead + Deep Discovery)

struct ShortsFeedView: View {
    var sourceID: SourceID
    var items: [CatalogItem]
    var startID: String
    var initialLockedSeriesTitle: String? = nil
    var isFullScreenCover: Bool = false

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum ShortsModal: Identifiable {
        case actionMenu
        case subtitleSettings
        case seriesPlaylist
        case comments
        case share(String)

        var id: String {
            switch self {
            case .actionMenu: return "actionMenu"
            case .subtitleSettings: return "subtitleSettings"
            case .seriesPlaylist: return "seriesPlaylist"
            case .comments: return "comments"
            case .share(let t): return "share-\(t)"
            }
        }
    }

    @State private var feedEntries: [ShortFeedEntry]
    @State private var baseEntries: [ShortFeedEntry]
    @State private var lockedSeriesTitle: String?
    @State private var activeEntryID: String?
    @State private var skipNextResumeOnAttach = false
    @State private var autoScrollNext = false
    @State private var liked: Set<String> = []
    @State private var hearts: [String: Int] = [:]
    @State private var commentsByItem: [String: [String]] = [:]
    @StateObject private var playbackClockState = ShortsPlaybackClock()
    @State private var pausedIndicator = false
    @State private var cleanMode = false
    @State private var heartBursts: [ShortsHeartBurst] = []
    @State private var lastTapTime: Date = .distantPast
    @State private var lastHold2xEndedAt: Date = .distantPast
    @State private var singleTapTask: Task<Void, Never>?
    @State private var navToken = UUID()
    @State private var activeModal: ShortsModal?
    @State private var commentDraft = ""
    @State private var playbackRate: Float = 1.0
    @State private var isHolding2x = false
    @State private var isDiscoveringMore = false

    // Stream resolution & series caches stored outside SwiftUI observation so background lookahead never re-renders cards
    @State private var resolutionStore = ShortsResolutionStore()
    @State private var activeCardRevision: UInt64 = 0
    @State private var resolutionStatusByID: [String: ShortResolutionStatus] = [:]
    @State private var attemptedMirrorIndexByEntry: [String: Int] = [:]
    @State private var resolveTask: Task<Void, Never>?
    @State private var discoveryTask: Task<Void, Never>?
    @State private var vaultSeriesHydrationTask: Task<Void, Never>?
    @State private var resolveGen: UInt64 = 0
    @State private var selectedSeriesEdition: String? = nil
    @State private var preferredEditionBySeries: [String: String] = [:]
    @State private var activeResolvedItemByEntryID: [String: CatalogItem] = [:]
    @State private var pendingSeekAfterEditionSwitch: Double? = nil

    // Movie-Parity Subtitle, AI Translation, Live Audio STT, Hardsub OCR & TTS Dubbing Stack
    @State private var cues: [SubtitleCue] = []
    @State private var subtitleTracksByEntry: [String: [VaxSubtitleTrack]] = [:]
    @State private var selectedSubtitleTrackURL: String? = nil
    @State private var subtitleDisplayMode: SubtitleDisplayMode = .bilingual
    @State private var cueFontSize: Double = 16
    @State private var cueVerticalOffsetPercent: Double = 8
    @State private var cueTimeOffsetSeconds: Double = 0
    @StateObject private var subtitleTranslator = MovieSubtitleTranslator()
    @StateObject private var liveSTT = LiveAudioSubtitleEngine()
    @State private var keepLiveSTTAcrossSwipes = false
    @StateObject private var hardsubOCR = CinemaHardsubOCREngine()
    @StateObject private var subtitleTTS = SubtitleTTSDriver()
    @State private var subtitleFetchTask: Task<Void, Never>?

    private let pool = ShortsPlayerPool.shared
    @State private var crawler = ShortsDiscoveryCrawler()

    init(
        sourceID: SourceID,
        items: [CatalogItem],
        startID: String,
        initialLockedSeriesTitle: String? = nil,
        isFullScreenCover: Bool = false
    ) {
        self.sourceID = sourceID
        self.items = items
        self.startID = startID
        self.initialLockedSeriesTitle = initialLockedSeriesTitle
        self.isFullScreenCover = isFullScreenCover
        let initial = items.map { ShortFeedEntry(sourceID: sourceID, item: $0) }
        self._feedEntries = State(initialValue: initial)
        self._baseEntries = State(initialValue: initial)
        self._lockedSeriesTitle = State(initialValue: initialLockedSeriesTitle)
    }

    private var currentEntry: ShortFeedEntry? {
        feedEntries.first(where: { $0.id == activeEntryID }) ?? feedEntries.first
    }

    private var currentItem: CatalogItem? {
        currentEntry?.item
    }

    private var currentSourceID: SourceID {
        currentEntry?.sourceID ?? sourceID
    }

    private var hasActiveSubtitleFeature: Bool {
        !cues.isEmpty || liveSTT.isRunning || hardsubOCR.isLiveRunning || subtitleTTS.isEnabled
    }

    var body: some View {
        GeometryReader { geo in
            let rawInsets = geo.safeAreaInsets
            let size = CGSize(
                width: geo.size.width + rawInsets.leading + rawInsets.trailing,
                height: geo.size.height + rawInsets.top + rawInsets.bottom
            )
            let insets = MeineSafeArea.resolved(rawInsets, size: size)
            let isLandscape = size.width > size.height
            let feedAccentHex = app.theme.darkFilledAccentHex

            ZStack {
                Color.black.ignoresSafeArea()
                if feedEntries.isEmpty {
                    emptyView
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(feedEntries) { entry in
                                let snap = makeCardSnapshot(
                                    for: entry,
                                    size: size,
                                    insets: insets,
                                    isLandscape: isLandscape,
                                    accentHex: feedAccentHex
                                )
                                ShortCardView(
                                    snapshot: snap,
                                    pool: pool,
                                    clock: playbackClockState,
                                    cues: snap.isCurrent ? cues : [],
                                    subtitleTranslator: subtitleTranslator,
                                    subtitleDisplayMode: subtitleDisplayMode,
                                    cueFontSize: cueFontSize,
                                    cueVerticalOffsetPercent: cueVerticalOffsetPercent,
                                    cueTimeOffsetSeconds: cueTimeOffsetSeconds,
                                    liveSTT: liveSTT,
                                    hardsubOCR: hardsubOCR,
                                    heartBursts: snap.isCurrent ? heartBursts : [],
                                    reduceMotion: reduceMotion,
                                    onTapVideo: { loc in
                                        handleVideoTap(entry: entry, location: loc)
                                    },
                                    onCenterLongPress: {
                                        openLongPressActionMenu()
                                    },
                                    onHold2xChanged: { holding in
                                        handleHold2xChanged(holding)
                                    },
                                    onSetCleanMode: { targetClean in
                                        setCleanMode(targetClean)
                                    },
                                    onOpenActionMenu: {
                                        openLongPressActionMenu()
                                    },
                                    onCachedPreviewFrame: { sec in
                                        pool.cachedPreviewFrame(near: sec)
                                    },
                                    onRequestPreviewFrame: { sec in
                                        await pool.generatePreviewFrame(at: sec)
                                    },
                                    onRetryResolve: {
                                        resolutionStore.didAutoRetryExpired.remove(entry.id)
                                        resolutionStore.invalidate(for: entry.id)
                                        attach(entry.id, resume: false, forceReload: true)
                                    },
                                    onToggleLike: {
                                        toggleLike(entry)
                                    },
                                    onOpenComments: {
                                        activeModal = .comments
                                    },
                                    onOpenSeriesPlaylist: {
                                        activeModal = .seriesPlaylist
                                    },
                                    onSelectEdition: { targetEd in
                                        switchShortsEdition(to: targetEd, for: entry)
                                    },
                                    onOpenSubtitleSettings: {
                                        activeModal = .subtitleSettings
                                    },
                                    onToggleLiveSTTQuick: {
                                        let next = !liveSTT.isRunning
                                        HapticTap.medium()
                                        Task { await toggleLiveSTT(next) }
                                        app.showHUD(next ? "AI đang nghe thoại → phụ đề (\(liveSTT.language.title))…" : "Đã tắt AI nghe thoại")
                                    },
                                    onToggleVault: {
                                        app.toggleVault(sourceID: entry.sourceID, item: activeResolvedItemByEntryID[entry.id] ?? entry.item)
                                    },
                                    onDownload: {
                                        triggerDownload(for: entry)
                                    },
                                    onShare: {
                                        activeModal = .share(entry.item.title)
                                    },
                                    onCommitSeek: { target in
                                        pool.seek(target, force: true)
                                        subtitleTTS.handleSeek()
                                    }
                                )
                                .frame(width: size.width, height: size.height)
                                .id(entry.id)
                            }
                        }
                        .compatScrollTargetLayout()
                    }
                    .compatScrollTargetBehaviorPaging()
                    .compatScrollPositionID($activeEntryID)
                    .compatOnScrollPhaseChange { oldPhase, newPhase in
                        resolutionStore.scrollPhase = newPhase
                        ScrollMotionGate.shared.isScrolling = newPhase.isScrolling
                        if newPhase == .idle && oldPhase != .idle,
                           let activeEntryID,
                           resolutionStatusByID[activeEntryID] != .resolving {
                            scheduleLookahead(around: activeEntryID, immediate: true)
                        }
                    }
                }

                if !cleanMode {
                    topBar(safeTop: insets.top, insets: insets, isLandscape: isLandscape)
                        .transition(.opacity)
                } else {
                    cleanModeRestoreOverlay(insets: insets, isLandscape: isLandscape)
                        .transition(.opacity)
                }

                if isHolding2x {
                    VStack {
                        HStack(spacing: 5) {
                            Image(systemName: "forward.fill")
                                .font(.caption2.weight(.bold))
                            Text("2x")
                                .font(.caption.monospacedDigit().weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.5))
                        .padding(.top, max(insets.top, 14) + 8)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .enableInteractivePopBack()
        .preferredColorScheme(.dark)
        .compatToolbarHidden(true, forNavigationBar: true, forTabBar: false)
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
        .statusBarHidden(true)
        .onAppear(perform: boot)
        .compatOnChange(of: autoScrollNext) { _, enabled in
            pool.autoLoop = !(enabled || lockedSeriesTitle != nil)
            if app.shortsDefaults.autoScrollNext != enabled {
                app.shortsDefaults.autoScrollNext = enabled
                app.persistSoon()
            }
        }
        .compatOnChange(of: lockedSeriesTitle) { _, locked in
            pool.autoLoop = !(autoScrollNext || locked != nil)
            recordPoolContext()
        }
        .compatOnChange(of: cleanMode) { _, clean in
            if app.shortsDefaults.cleanMode != clean {
                app.shortsDefaults.cleanMode = clean
                app.persistSoon()
            }
        }
        .compatOnChange(of: scenePhase) { _, phase in
            // NOTE: NEVER auto-pause in background! iOS automatic inline System PiP takes over cleanly when leaving the app!
            if phase == .background {
                if let activeEntryID { persist(activeEntryID) }
                // Pause CPU/Mic overlays when leaving foreground (HardsubOCR/LiveSTT also self-halt on willResignActive)
                if hardsubOCR.isLiveRunning {
                    hardsubOCR.stopLive()
                }
            } else if phase == .active {
                pool.ensureAudioSessionActive(force: true)
                if let activeEntryID {
                    scheduleLookahead(around: activeEntryID, immediate: true)
                }
            }
        }
        .onDisappear {
            singleTapTask?.cancel()
            resolveTask?.cancel()
            resolutionStore.cancelAllTasks()
            ShortsPreloader.cancelPrefetch(exceptKeys: [])
            discoveryTask?.cancel()
            vaultSeriesHydrationTask?.cancel()
            vaultSeriesHydrationTask = nil
            subtitleFetchTask?.cancel()
            ScrollMotionGate.shared.isScrolling = false
            PlaybackBandwidthGate.setActive(false)
            playbackClockState.clearScrub()
            liveSTT.stop(dsp: pool.audioDSP)
            hardsubOCR.stopAll()
            subtitleTTS.stop()
            pool.setVolume(1.0)
            pool.onAutoLoopSeek = nil
            if !isFullScreenCover && pool.activeNavigationToken == navToken {
                pool.activeNavigationToken = nil
            }
            pool.onPlayToEnd = nil
            pool.autoLoop = true
            pool.setRate(1.0)
            if let activeEntryID { persist(activeEntryID) }
            let keepPiP = pool.isPiPActive || pool.pendingPiPStart || pool.isFullscreenRestorePresented
            if !keepPiP {
                pool.releaseStandbyPlayer()
                pool.setInlineAutoPiPEnabled(false)
                pool.pause()
                if pool.activeNavigationToken == nil {
                    pool.suspendAndReleaseActiveMedia()
                }
            }
        }
        .compatOnChange(of: activeEntryID) { old, new in
            guard let old, let new, old != new else { return }
            singleTapTask?.cancel()
            playbackClockState.clearScrub()
            heartBursts.removeAll()
            isHolding2x = false
            pool.setRate(playbackRate)
            pool.setVolume(1.0)
            subtitleTTS.handleSeek()
            let wasRunningLiveSTT = keepLiveSTTAcrossSwipes || liveSTT.isRunning
            if liveSTT.isRunning {
                liveSTT.resetForNewMedia(dsp: pool.audioDSP)
            }
            keepLiveSTTAcrossSwipes = wasRunningLiveSTT
            if hardsubOCR.isLiveRunning {
                hardsubOCR.liveOriginalText = ""
                hardsubOCR.liveTranslatedText = ""
            }
            persist(old, explicitSeconds: playbackClockState.seconds)
            resolutionStore.didAutoRetryExpired.remove(old)
            recordPoolContext()
            let shouldResume = !skipNextResumeOnAttach
            skipNextResumeOnAttach = false
            attach(new, resume: shouldResume)
            maybeTriggerDeepDiscovery(around: new)
        }
        .task { await playbackClock() }
        .sheet(item: $activeModal) { modal in
            activeModalSheet(for: modal)
        }
    }

    private func activeModalSheet(for modal: ShortsModal) -> AnyView {
        switch modal {
        case .actionMenu:
            let actionEdCtx = currentEntry.map { editionsAndActiveEpisode(for: $0) }
            return AnyView(
                ShortsActionMenuSheet(
                    entry: currentEntry,
                    sourceName: app.source(byID: currentSourceID)?.name ?? "Nguồn Shorts",
                    playbackRate: playbackRate,
                    autoScrollNext: autoScrollNext,
                    cleanMode: cleanMode,
                    isPiPActive: pool.isPiPActive,
                    isSaved: currentEntry.map { app.inVault(sourceID: $0.sourceID, item: activeResolvedItemByEntryID[$0.id] ?? $0.item) } ?? false,
                    hasActiveSubtitles: hasActiveSubtitleFeature,
                    isDiscovering: isDiscoveringMore,
                    canRandomize: lockedSeriesTitle == nil,
                    availableEditions: actionEdCtx?.editions ?? [],
                    activeEdition: actionEdCtx?.activeEdition,
                    accentHex: app.theme.darkFilledAccentHex,
                    onAudioBoostChanged: { boost, preamp in
                        pool.configureAudioBoost(volumeBoost: boost, preampDB: preamp)
                    },
                    onSelectRate: { rate in
                        playbackRate = rate
                        pool.setRate(rate)
                        HapticTap.selection()
                    },
                    onSelectEdition: { targetEd in
                        if let e = currentEntry {
                            activeModal = nil
                            switchShortsEdition(to: targetEd, for: e)
                        }
                    },
                    onOpenSubtitles: {
                        activeModal = .subtitleSettings
                    },
                    onTogglePiP: {
                        activeModal = nil
                        _ = pool.togglePiP()
                    },
                    onOpenPlaylist: {
                        activeModal = .seriesPlaylist
                    },
                    onToggleAutoScroll: {
                        autoScrollNext.toggle()
                        app.showHUD(autoScrollNext ? "Tự lướt sang video tiếp theo khi hết" : "Lặp lại video hiện tại")
                    },
                    onToggleCleanMode: {
                        activeModal = nil
                        setCleanMode(!cleanMode)
                    },
                    onOpenComments: {
                        activeModal = .comments
                    },
                    onToggleVault: {
                        if let e = currentEntry {
                            app.toggleVault(sourceID: e.sourceID, item: activeResolvedItemByEntryID[e.id] ?? e.item)
                        }
                    },
                    onDownload: {
                        if let e = currentEntry {
                            triggerDownload(for: e)
                        }
                        activeModal = nil
                    },
                    onRandomizeFeed: {
                        activeModal = nil
                        shuffleAndDiscoverNewFeed()
                    },
                    onDismiss: { activeModal = nil }
                )
            )
        case .subtitleSettings:
            return AnyView(
                ShortsSubtitleSettingsSheet(
                    entry: currentEntry,
                    cues: $cues,
                    availableTracks: currentEntry.flatMap { subtitleTracksByEntry[$0.id] } ?? [],
                    selectedTrackURL: $selectedSubtitleTrackURL,
                    displayMode: $subtitleDisplayMode,
                    fontSize: $cueFontSize,
                    verticalOffsetPercent: $cueVerticalOffsetPercent,
                    timeOffsetSeconds: $cueTimeOffsetSeconds,
                    translator: subtitleTranslator,
                    liveSTT: liveSTT,
                    hardsubOCR: hardsubOCR,
                    subtitleTTS: subtitleTTS,
                    isLoadedHLS: pool.isLoadedHLS(),
                    onSelectSubtitleTrack: { track in
                        loadSubtitleTrack(track)
                    },
                    onStartAITranslate: {
                        startAISubtitleTranslation()
                    },
                    onToggleLiveSTT: { enable in
                        Task { @MainActor in
                            await toggleLiveSTT(enable)
                        }
                    },
                    onToggleHardsubOCR: { enable in
                        toggleHardsubOCR(enable)
                    },
                    onToggleTTS: { enable in
                        toggleSubtitleTTS(enable)
                    },
                    onSyncTranslator: {
                        syncSubtitleTranslator()
                    },
                    onDismiss: { activeModal = nil }
                )
            )
        case .seriesPlaylist:
            return AnyView(seriesPlaylistSheet)
        case .comments:
            return AnyView(commentsSheet)
        case .share(let title):
            return AnyView(ShareSheet(items: [title]))
        }
    }

    // MARK: - Snapshot Builder (Isolates Card Rendering from 5Hz Clock & AppModel Dicts)

    private func makeCardSnapshot(
        for entry: ShortFeedEntry,
        size: CGSize,
        insets: EdgeInsets,
        isLandscape: Bool,
        accentHex: String
    ) -> ShortCardSnapshot {
        let isCurrent = entry.id == activeEntryID
        if isCurrent { _ = activeCardRevision }
        let item = entry.item
        let edCtx = editionsAndActiveEpisode(for: entry)
        let eps = edCtx.editionEpisodes
        let playingItem = edCtx.playingItem
        let showBottomPlaylistBar = edCtx.allEpisodes.count > 1 || isVaxShortItem(item)
        let sTitle = ShortsFeedBuilder.seriesDisplayTitle(for: playingItem, episodes: eps)
        let epNumber = playingItem.episode ?? ((eps.firstIndex(where: { $0.id == playingItem.id }) ?? 0) + 1)
        let totalEps = max(playingItem.episodeTotal ?? eps.count, eps.count)
        let resState = resolutionStatusByID[entry.id]
        let playableNow = hasPlayableStream(entry)
        let sourceName = app.source(byID: entry.sourceID)?.name

        return ShortCardSnapshot(
            entry: entry,
            isCurrent: isCurrent,
            isLandscape: isLandscape,
            size: size,
            insets: insets,
            cleanMode: cleanMode,
            playableNow: playableNow,
            isResolvable: isResolvableShort(item),
            resState: resState,
            pausedIndicator: pausedIndicator,
            isLiked: liked.contains(entry.id),
            likeCount: hearts[entry.id, default: 0],
            commentCount: commentsByItem[entry.id, default: []].count,
            isSaved: app.inVault(sourceID: entry.sourceID, item: playingItem),
            downloadStatus: app.downloads.status(sourceID: entry.sourceID, itemID: playingItem.id),
            episodesCount: eps.count,
            seriesTitle: sTitle,
            epNumber: epNumber,
            totalEps: totalEps,
            availableEditions: edCtx.editions,
            activeEdition: edCtx.activeEdition,
            showBottomPlaylistBar: showBottomPlaylistBar,
            isResolvingDetail: (resState == .resolving) && edCtx.allEpisodes.count <= 1,
            savedFraction: isCurrent ? 0 : (resolutionStore.savedFractionByEntryID[entry.id] ?? 0),
            accentHex: accentHex,
            sourceBadge: sourceName,
            hasActiveSubtitles: isCurrent && hasActiveSubtitleFeature
        )
    }

    // MARK: - Top Floating Controls

    private func topBar(safeTop: CGFloat, insets: EdgeInsets, isLandscape: Bool) -> some View {
        let currentIndex = feedEntries.firstIndex(where: { $0.id == activeEntryID }) ?? 0
        let feedAccent = Color(hex: app.theme.darkFilledAccentHex)

        return ShortsScrubDimContainer(clock: playbackClockState, reduceMotion: reduceMotion, dimmedOpacity: 0.0) {
            VStack {
                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        if let activeEntryID { persist(activeEntryID) }
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.backward")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.black.opacity(0.34), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Quay lại")

                    Spacer(minLength: 4)

                    if let lockedTitle = lockedSeriesTitle {
                        HStack(spacing: 6) {
                            Image(systemName: "rectangle.stack.fill")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(feedAccent)
                            Text(lockedTitle)
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                            if initialLockedSeriesTitle == nil {
                                Button {
                                    HapticTap.light()
                                    returnToContinuousFeed()
                                } label: {
                                    Text("Đề xuất")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.white.opacity(0.92), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.leading, 12)
                        .padding(.trailing, initialLockedSeriesTitle == nil ? 6 : 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.36), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                    } else {
                        Button {
                            HapticTap.light()
                            shuffleAndDiscoverNewFeed()
                        } label: {
                            HStack(spacing: 5) {
                                if isDiscoveringMore {
                                    ProgressView()
                                        .progressViewStyle(.circular)
                                        .tint(.white)
                                        .scaleEffect(0.65)
                                } else {
                                    Image(systemName: "shuffle")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(feedAccent)
                                }
                                Text("Đề xuất")
                                    .font(.caption.weight(.bold))
                                Text("·")
                                    .opacity(0.55)
                                Text("\(currentIndex + 1)/\(max(1, feedEntries.count))")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .opacity(0.85)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.36), in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Đề xuất ngẫu nhiên — nhấn để xáo trộn nguồn mới")
                    }

                    Spacer(minLength: 4)

                    if AVPictureInPictureController.isPictureInPictureSupported() {
                        Button {
                            HapticTap.light()
                            let started = pool.togglePiP()
                            if !started && pool.pendingPiPStart {
                                app.showHUD("Đang bật cửa sổ PiP…")
                            } else if !started && !pool.isPiPActive && !pool.hasLoadedItem() {
                                app.showHUD("Đang tải luồng video ngắn…")
                            }
                        } label: {
                            Image(systemName: pool.isPiPActive ? "pip.exit" : "pip.enter")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(pool.isPiPActive ? feedAccent : .white)
                                .frame(width: 40, height: 40)
                                .background(Color.black.opacity(0.34), in: Circle())
                                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(pool.isPiPActive ? "Tắt cửa sổ PiP" : "Xem dạng cửa sổ nổi PiP")
                    }
                }
                .foregroundStyle(.white)
                .padding(.leading, max(insets.leading, isLandscape ? 24 : 12))
                .padding(.trailing, max(insets.trailing, isLandscape ? 24 : 12))
                .padding(.top, max(safeTop, 10) + 4)
                Spacer()
            }
        }
    }

    private func cleanModeRestoreOverlay(insets: EdgeInsets, isLandscape: Bool) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button {
                    setCleanMode(false)
                } label: {
                    Image(systemName: "eye.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 44, height: 44)
                        .background(Color.black.opacity(0.42), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hiện lại giao diện")
                .padding(.trailing, max(insets.trailing, isLandscape ? 24 : 16))
                .padding(.bottom, max(insets.bottom, 16) + 8)
            }
        }
    }

    private func setCleanMode(_ enabled: Bool) {
        guard cleanMode != enabled else { return }
        HapticTap.selection()
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
            cleanMode = enabled
        }
        if enabled {
            app.showHUD("Chế độ tối giản")
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.slash")
                .font(.system(size: 46, weight: .ultraLight))
            Text("Chưa có video ngắn")
                .font(.headline)
        }
        .foregroundStyle(.white.opacity(0.8))
    }

    // MARK: - Gestures (Tap, Double-Tap Like, Edge Hold-2x, Center Long-Press TikTok Menu)

    private func handleHold2xChanged(_ holding: Bool) {
        if holding {
            if !isHolding2x {
                singleTapTask?.cancel()
                singleTapTask = nil
                HapticTap.light()
                isHolding2x = true
                pool.setRate(2.0)
            }
        } else {
            if isHolding2x {
                lastHold2xEndedAt = Date()
                isHolding2x = false
                pool.setRate(playbackRate)
            }
        }
    }

    private func openLongPressActionMenu() {
        singleTapTask?.cancel()
        singleTapTask = nil
        lastHold2xEndedAt = Date()
        HapticTap.medium()
        activeModal = .actionMenu
    }

    private func handleVideoTap(entry: ShortFeedEntry, location: CGPoint) {
        let now = Date()
        guard !isHolding2x, now.timeIntervalSince(lastHold2xEndedAt) > 0.28 else { return }

        if now.timeIntervalSince(lastTapTime) < 0.27 {
            singleTapTask?.cancel()
            singleTapTask = nil
            lastTapTime = now
            triggerDoubleTapLike(entry: entry, at: location)
        } else {
            lastTapTime = now
            singleTapTask?.cancel()
            singleTapTask = Task {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled, !isHolding2x else { return }
                togglePlayPause()
            }
        }
    }

    private func togglePlayPause() {
        HapticTap.light()
        if pool.isPlaying() {
            pool.pause()
            liveSTT.setPlaybackActive(false)
            subtitleTTS.pause()
            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                pausedIndicator = true
            }
        } else {
            pool.play()
            liveSTT.setPlaybackActive(true)
            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                pausedIndicator = false
            }
        }
    }

    private func toggleLike(_ entry: ShortFeedEntry) {
        HapticTap.medium()
        let isLiked = liked.contains(entry.id)
        let likeCount = hearts[entry.id, default: 0]
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
            if isLiked {
                liked.remove(entry.id)
                hearts[entry.id] = max(0, likeCount - 1)
            } else {
                liked.insert(entry.id)
                hearts[entry.id] = likeCount + 1
            }
        }
    }

    private func triggerDoubleTapLike(entry: ShortFeedEntry, at location: CGPoint) {
        HapticTap.medium()
        if !liked.contains(entry.id) {
            liked.insert(entry.id)
            hearts[entry.id, default: 0] += 1
        }
        let burst = ShortsHeartBurst(location: location, angle: Double.random(in: -22...22))
        heartBursts.append(burst)
        Task {
            try? await Task.sleep(nanoseconds: 780_000_000)
            heartBursts.removeAll { $0.id == burst.id }
        }
    }

    private func triggerDownload(for entry: ShortFeedEntry) {
        let status = app.downloads.status(sourceID: entry.sourceID, itemID: entry.item.id)
        HapticTap.light()
        switch status {
        case .completed:
            app.showHUD("Đã lưu offline trong Thư viện")
        case .downloading:
            app.downloads.cancel(key: OfflineDownloadManager.makeKey(sourceID: entry.sourceID, itemID: entry.item.id))
            app.showHUD("Đã huỷ tải")
        case .idle, .failed:
            Task { @MainActor in
                var dlItem = entry.item
                if dlItem.streamURL == nil {
                    if let cached = resolutionStore.stream(for: entry.id) {
                        dlItem.streamURL = (cached.upstream ?? cached.url).absoluteString
                    } else if let resolved = await resolveOrJoinStream(for: entry, updateSeriesCache: false, allowWebViewSniff: true) {
                        dlItem.streamURL = (resolved.upstream ?? resolved.url).absoluteString
                    }
                }
                app.downloads.download(sourceID: entry.sourceID, item: dlItem, source: app.source(byID: entry.sourceID)) { msg in
                    app.showHUD(msg)
                }
            }
        }
    }

    // MARK: - Subtitle, AI Translation, Live STT, Hardsub OCR & TTS Dubbing Controls

    private func configureSubtitleEnginesOnBoot() {
        let d = app.cinemaDefaults
        subtitleDisplayMode = SubtitleDisplayMode(rawValue: d.subtitleDisplayModeRaw) ?? .bilingual
        cueFontSize = max(13, min(26, d.subtitleFontSize))
        cueVerticalOffsetPercent = max(0, min(35, d.subtitleVerticalOffsetPercent))
        cueTimeOffsetSeconds = d.subtitleTimeOffsetSeconds
        hardsubOCR.cropZone = .shortsMidBottom
        liveSTT.sessionOwner = .shorts
        liveSTT.language = LiveSTTLanguage(rawValue: d.liveSTTLanguageRaw) ?? .auto
        liveSTT.autoTranslateToVietnamese = d.liveSTTAutoTranslate
        let userForcedSystem = UserDefaults.standard.bool(forKey: "meine.tts.userForcedSystem")
        if !d.subtitleDubbingUseAI && !userForcedSystem && LocalAIModelManager.shared.hasAnyNeuralTTSBackbone {
            subtitleTTS.useAI = true
        } else {
            subtitleTTS.useAI = d.subtitleDubbingUseAI
        }
        subtitleTTS.baseRate = Double(d.subtitleDubbingRate)
        subtitleTTS.duckingGain = Float(d.subtitleDubbingDuckingVolume)
        subtitleTTS.offlineVoiceID = d.subtitleDubbingVoiceID.isEmpty ? app.offlineTTSVoiceID : d.subtitleDubbingVoiceID
        subtitleTTS.onDuckingChanged = { [pool] gain in
            pool.setVolume(gain)
        }
        pool.configureAudioBoost(volumeBoost: app.shortsVolumeBoost, preampDB: app.shortsPreampDB)
        pool.onAutoLoopSeek = { [subtitleTTS] in
            subtitleTTS.handleSeek()
        }
    }

    private static func pickPreferredSubtitleTrack(from tracks: [VaxSubtitleTrack]) -> VaxSubtitleTrack? {
        guard !tracks.isEmpty else { return nil }
        if let vi = tracks.first(where: { t in
            let l = t.lang.lowercased()
            let lbl = t.label.lowercased()
            return l == "vi" || l == "vie" || l.hasPrefix("vi-") || l.contains("viet")
                || lbl.contains("việt") || lbl.contains("viet") || lbl.contains("vietsub")
        }) {
            return vi
        }
        if let en = tracks.first(where: { t in
            let l = t.lang.lowercased()
            let lbl = t.label.lowercased()
            return l == "en" || l == "eng" || l.hasPrefix("en-") || l.contains("english")
                || lbl.contains("english") || lbl.contains("tiếng anh") || lbl.contains("engsub")
        }) {
            return en
        }
        return tracks.first
    }

    private func applySubtitlesForActiveEntry(_ entry: ShortFeedEntry, tracks: [VaxSubtitleTrack]) {
        subtitleFetchTask?.cancel()
        var deduped: [VaxSubtitleTrack] = []
        var seenURLs = Set<String>()
        for t in tracks where !t.url.isEmpty {
            if seenURLs.insert(t.url).inserted {
                deduped.append(t)
            }
        }
        subtitleTracksByEntry[entry.id] = deduped
        selectedSubtitleTrackURL = nil

        // Check edited subtitle store first
        let mediaKey = "\(entry.sourceID.rawValue)::\(entry.item.id)"
        if let savedEdit = SubtitleEditStore.load(mediaKey: mediaKey), !savedEdit.cues.isEmpty {
            cues = savedEdit.cues
            syncSubtitleTranslator()
            for (cid, trans) in savedEdit.translatedByCueID {
                subtitleTranslator.translatedByCueID[cid] = trans
            }
            return
        }

        // Inline item subtitles if present
        if let inline = entry.item.subtitles, !inline.isEmpty {
            let parsed = SubtitleParser.parse(inline)
            if !parsed.isEmpty {
                cues = parsed
                syncSubtitleTranslator()
                return
            }
        }

        // Prefer Vietnamese -> English -> first track while keeping all tracks selectable in Subtitle sheet
        if let preferred = Self.pickPreferredSubtitleTrack(from: deduped) {
            loadSubtitleTrack(preferred)
        } else {
            cues = []
            syncSubtitleTranslator()
        }
    }

    private func inferSourceRefererForSubtitle(url: URL) -> String? {
        if let entry = currentEntry {
            if let streamStr = entry.item.streamURL, let streamURL = URL(string: streamStr) {
                let hdrs = CloudHTTPAuthRegistry.shared.headers(for: streamURL)
                if let ref = hdrs.first(where: { $0.key.caseInsensitiveCompare("Referer") == .orderedSame })?.value,
                   !ref.isEmpty {
                    return ref
                }
            }
            if let detail = entry.item.detailURL,
               (detail.hasPrefix("http://") || detail.hasPrefix("https://")),
               let dURL = URL(string: detail),
               let scheme = dURL.scheme,
               let host = dURL.host {
                return "\(scheme)://\(host)/"
            }
        }
        let subHdrs = CloudHTTPAuthRegistry.shared.headers(for: url)
        if let ref = subHdrs.first(where: { $0.key.caseInsensitiveCompare("Referer") == .orderedSame })?.value,
           !ref.isEmpty {
            return ref
        }
        if let scheme = url.scheme, let host = url.host {
            return "\(scheme)://\(host)/"
        }
        return nil
    }

    private func loadSubtitleTrack(_ track: VaxSubtitleTrack) {
        subtitleFetchTask?.cancel()
        selectedSubtitleTrackURL = track.url
        if let inline = track.inlineContent, !inline.isEmpty {
            cues = SubtitleParser.parse(inline)
            syncSubtitleTranslator()
            return
        }
        guard let url = URL(string: track.url) else { return }
        let targetEntryID = activeEntryID
        let fallbackReferer = inferSourceRefererForSubtitle(url: url)
        subtitleFetchTask = Task { @MainActor in
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            }
            if req.value(forHTTPHeaderField: "Referer") == nil, let fallbackReferer {
                req.setValue(fallbackReferer, forHTTPHeaderField: "Referer")
            }
            var fetchedData: Data? = nil
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                if code == 403, req.value(forHTTPHeaderField: "Referer") != nil {
                    var retryReq = req
                    retryReq.setValue(nil, forHTTPHeaderField: "Referer")
                    retryReq.setValue(nil, forHTTPHeaderField: "Origin")
                    if let (retryData, retryResp) = try? await MeineNetwork.apiSession.data(for: retryReq),
                       (200..<300).contains((retryResp as? HTTPURLResponse)?.statusCode ?? 0) {
                        fetchedData = retryData
                    }
                } else if (200..<300).contains(code) {
                    fetchedData = data
                }
            }
            guard let rawData = fetchedData,
                  !rawData.isEmpty,
                  !Task.isCancelled,
                  activeEntryID == targetEntryID else { return }
            let decompressed = CinemaSubtitleDecompressor.decompressIfNeeded(rawData)
            let raw = TextEncodingDecoder.decode(decompressed) ?? String(decoding: decompressed, as: UTF8.self)
            let parsed = SubtitleParser.parse(raw)
            if !parsed.isEmpty {
                cues = parsed
                syncSubtitleTranslator()
            }
        }
    }

    private func syncSubtitleTranslator() {
        guard let entry = currentEntry else { return }
        let mediaKey = "\(entry.sourceID.rawValue)::\(entry.item.id)"
        let seriesKey = seriesCacheKey(for: entry)
        subtitleTranslator.bind(
            mediaKey: mediaKey,
            seriesKey: seriesKey,
            movieTitle: entry.item.title,
            cues: cues
        )
    }

    private func startAISubtitleTranslation() {
        guard !cues.isEmpty else {
            app.showHUD("Chưa có phụ đề")
            return
        }
        syncSubtitleTranslator()
        subtitleTranslator.startOrResume(cues: cues, config: app.aiConfig)
    }

    private func toggleLiveSTT(_ enable: Bool) async {
        keepLiveSTTAcrossSwipes = enable
        if !enable {
            liveSTT.stop(dsp: pool.audioDSP)
            return
        }
        guard let entry = currentEntry else { return }
        let title = entry.item.title
        let seriesKey = seriesCacheKey(for: entry)
        liveSTT.sessionOwner = .shorts
        liveSTT.setTranslationContextProvider { [app] in
            LiveSTTTranslationContext(
                movieTitle: title,
                aiConfig: app.aiConfig,
                storyContext: app.contexts[seriesKey]
            )
        }
        _ = await pool.attachAudioDSPForLiveSTT()
        let activeStreamURL = (pool.currentActivePlayer.currentItem?.asset as? AVURLAsset)?.url
            ?? resolutionStore.stream(for: entry.id)?.url
        await liveSTT.startLiveSubtitles(
            streamURL: activeStreamURL,
            isUsingVLC: false,
            dsp: pool.audioDSP,
            isPlaying: { [pool] in pool.isPlaying() },
            isBuffering: { [pool] in pool.isBuffering() },
            playbackRate: { Double(playbackRate) },
            bufferedEnd: { [pool] in
                guard let ranges = pool.currentActivePlayer.currentItem?.loadedTimeRanges else { return 0 }
                var best: Double = 0
                for val in ranges {
                    let r = val.timeRangeValue
                    let end = CMTimeGetSeconds(r.start) + CMTimeGetSeconds(r.duration)
                    if end.isFinite && end > best { best = end }
                }
                return best
            },
            getCurrentTime: { [pool] in pool.currentTime() }
        )
    }

    private func toggleHardsubOCR(_ enable: Bool) {
        if !enable {
            hardsubOCR.stopLive()
            return
        }
        if let entry = currentEntry {
            let title = entry.item.title
            let seriesKey = seriesCacheKey(for: entry)
            hardsubOCR.setTranslationContextProvider { [app] in
                LiveSTTTranslationContext(
                    movieTitle: title,
                    aiConfig: app.aiConfig,
                    storyContext: app.contexts[seriesKey]
                )
            }
        }
        // Auxiliary lookahead AVPlayer is intentionally omitted in ShortsFeedView to keep 2-player swipe pool feather-light!
        hardsubOCR.startLive(
            playerProvider: { [pool] in pool.currentActivePlayer },
            usingVLC: { false },
            vlcDrawable: { nil },
            currentTime: { [pool] in pool.currentTime() },
            isPlaying: { [pool] in pool.isPlaying() },
            aiConfigProvider: { [app] in await app.ensureFreshActiveAIConfig() },
            onCueDiscovered: { _, _ in }
        )
    }

    private func toggleSubtitleTTS(_ enable: Bool) {
        subtitleTTS.isEnabled = enable
        if enable {
            app.showHUD("Đã bật Thuyết minh phụ đề")
        } else {
            subtitleTTS.stop()
            pool.setVolume(1.0)
        }
    }

    // MARK: - TikTok Series Playlist & Full-Series Watch Drawer

    private var seriesPlaylistSheet: some View {
        let activeEntry = currentEntry ?? feedEntries.first
        let edCtx = activeEntry.map { editionsAndActiveEpisode(for: $0) }
        let active = edCtx?.playingItem ?? activeEntry?.item
        let activeSrcID = activeEntry?.sourceID ?? sourceID
        let allEpisodes = edCtx?.allEpisodes ?? feedEntries.map(\.item)
        let editions = edCtx?.editions ?? AppModel.distinctEditions(in: allEpisodes)
        let playingEdition = edCtx?.activeEdition
        let activeEdition: String? = {
            guard editions.count > 1 else { return nil }
            if let chosen = selectedSeriesEdition, editions.contains(chosen) { return chosen }
            if let playingEdition, editions.contains(playingEdition) { return playingEdition }
            if let curEd = active?.edition?.trimmingCharacters(in: .whitespacesAndNewlines), editions.contains(curEd) { return curEd }
            return editions.first
        }()
        let episodes: [CatalogItem] = {
            guard let activeEdition else { return allEpisodes }
            let filtered = allEpisodes.filter { $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == activeEdition }
            return filtered.isEmpty ? allEpisodes : filtered
        }()
        let seriesTitle = active.map { ShortsFeedBuilder.seriesDisplayTitle(for: $0, episodes: episodes) } ?? "Danh sách phát"
        let watchedCount = episodes.filter { isEpisodeCompleted($0, sourceID: activeSrcID) }.count
        let existingPlaylists = app.shortsPlaylists
        let activeEpisodeRowID: String? = {
            if let curID = activeEntryID,
               let hit = episodes.first(where: { ShortFeedEntry(sourceID: activeSrcID, item: $0).id == curID }) {
                return hit.id
            }
            if let resolvedID = activeEntry.flatMap({ activeResolvedItemByEntryID[$0.id]?.id }),
               episodes.contains(where: { $0.id == resolvedID }) {
                return resolvedID
            }
            if let curItemID = active?.id, episodes.contains(where: { $0.id == curItemID }) {
                return curItemID
            }
            return nil
        }()

        return CompatNavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    SheetFeedbackBanner()

                    HStack(alignment: .center, spacing: 12) {
                        if let cover = active?.coverURL {
                            CachedCoverImage(urlString: cover, fallbackSymbol: "play.rectangle.fill")
                                .frame(width: 44, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(seriesTitle)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(episodes.count) tập · Đã xem \(watchedCount)/\(episodes.count)\(activeEdition.map { " · \($0)" } ?? "")")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.72))
                            if let creator = active?.artist, !creator.isEmpty {
                                Text(creator)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }

                    if editions.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(editions, id: \.self) { ed in
                                    let sel = ed == activeEdition
                                    let isPlayingEd = ed == playingEdition
                                    Button {
                                        HapticTap.selection()
                                        selectedSeriesEdition = ed
                                        if let ae = activeEntry, ed != playingEdition {
                                            let targetCount = allEpisodes.filter { $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == ed }.count
                                            if targetCount == 1 {
                                                activeModal = nil
                                                switchShortsEdition(to: ed, for: ae)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            if isPlayingEd {
                                                Image(systemName: "speaker.wave.2.fill")
                                                    .font(.system(size: 10, weight: .bold))
                                            }
                                            Text(ed)
                                                .font(.caption.weight(.semibold))
                                        }
                                        .foregroundStyle(sel ? app.theme.filledAccentInkColor : .white.opacity(0.86))
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 34)
                                        .background(
                                            sel ? app.theme.filledAccentColor : Color.white.opacity(0.10),
                                            in: Capsule()
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            if editions.count > 1,
                               let targetEd = activeEdition,
                               targetEd != playingEdition,
                               let ae = activeEntry {
                                Button {
                                    HapticTap.medium()
                                    activeModal = nil
                                    switchShortsEdition(to: targetEd, for: ae)
                                } label: {
                                    Label("Chuyển sang \(targetEd)", systemImage: "arrow.left.arrow.right")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                            }

                            if episodes.count > 1 {
                                Button {
                                    HapticTap.medium()
                                    if let ae = activeEntry, let activeEdition {
                                        preferredEditionBySeries[seriesCacheKey(for: ae)] = activeEdition
                                    }
                                    let targetID = episodes.contains(where: { $0.id == active?.id }) ? (active?.id ?? episodes[0].id) : episodes[0].id
                                    focusSeriesFeed(episodes: episodes, sourceID: activeSrcID, title: seriesTitle, startAtItemID: targetID)
                                    activeModal = nil
                                } label: {
                                    Label(
                                        lockedSeriesTitle == seriesTitle && (activeEdition == nil || activeEdition == playingEdition)
                                            ? "Đang xem trọn bộ"
                                            : "Xem trọn bộ",
                                        systemImage: "play.rectangle.on.rectangle.fill"
                                    )
                                }
                                .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                            }

                            Button {
                                HapticTap.medium()
                                _ = app.saveSeriesToPlaylist(
                                    title: seriesTitle,
                                    kind: .shorts,
                                    sourceID: activeSrcID,
                                    items: episodes
                                )
                            } label: {
                                Label("Lưu Playlist", systemImage: "text.badge.plus")
                            }
                            .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true, fill: Color.white.opacity(0.11), ink: Color(hex: app.theme.darkFilledAccentHex)))

                            if episodes.contains(where: { app.downloads.isDownloadable($0) }) {
                                Button {
                                    HapticTap.light()
                                    let entries = episodes.map { (sourceID: activeSrcID, item: $0) }
                                    app.downloads.downloadPlaylist(entries: entries) { app.showHUD($0) }
                                } label: {
                                    Label("Tải \(episodes.count) tập", systemImage: "arrow.down.circle")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true, fill: Color.white.opacity(0.11), ink: .white))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.06))

                Divider().overlay(Color.white.opacity(0.10))

                ScrollViewReader { proxy in
                    List {
                        Section {
                            ForEach(Array(episodes.enumerated()), id: \.element.id) { idx, row in
                                let rowEntryID = ShortFeedEntry(sourceID: activeSrcID, item: row).id
                                let isCurrent = rowEntryID == activeEntryID || row.id == activeEpisodeRowID
                                let completed = isEpisodeCompleted(row, sourceID: activeSrcID)
                                let inProgress = app.progress(for: app.mediaRef(sourceID: activeSrcID, item: row)) != nil && !completed

                                Button {
                                    HapticTap.selection()
                                    if let ae = activeEntry, let activeEdition {
                                        preferredEditionBySeries[seriesCacheKey(for: ae)] = activeEdition
                                    }
                                    if episodes.count == 1, let ae = activeEntry {
                                        if let targetEd = row.edition?.trimmingCharacters(in: .whitespacesAndNewlines),
                                           !targetEd.isEmpty,
                                           editions.count > 1 {
                                            activeModal = nil
                                            switchShortsEdition(to: targetEd, for: ae)
                                            return
                                        }
                                        if !feedEntries.contains(where: { $0.id == rowEntryID }) {
                                            focusSeriesFeed(episodes: episodes, sourceID: activeSrcID, title: seriesTitle, startAtItemID: row.id)
                                        } else {
                                            skipNextResumeOnAttach = true
                                            activeEntryID = rowEntryID
                                        }
                                    } else if !feedEntries.contains(where: { $0.id == rowEntryID }) || (episodes.count > 1 && lockedSeriesTitle != seriesTitle) {
                                        focusSeriesFeed(episodes: episodes, sourceID: activeSrcID, title: seriesTitle, startAtItemID: row.id)
                                    } else {
                                        skipNextResumeOnAttach = true
                                        activeEntryID = rowEntryID
                                    }
                                    activeModal = nil
                                } label: {
                                    HStack(spacing: 12) {
                                        Text("Tập \(row.episode ?? (idx + 1))")
                                            .font(.caption.monospacedDigit().weight(.bold))
                                            .foregroundStyle(isCurrent ? app.theme.filledAccentInkColor : .white)
                                            .frame(width: 56, height: 38)
                                            .background(
                                                isCurrent ? app.theme.filledAccentColor : Color.white.opacity(0.10),
                                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            )

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(row.title)
                                                .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            HStack(spacing: 6) {
                                                if let dur = row.duration, dur > 0 {
                                                    Text(TimeCodes.format(dur))
                                                        .font(.caption2.monospacedDigit())
                                                        .foregroundStyle(.white.opacity(0.65))
                                                }
                                                if isCurrent {
                                                    Text("Đang phát")
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                                } else if completed {
                                                    Text("Đã xem")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(app.theme.successColor)
                                                } else if inProgress {
                                                    Text("Đang xem")
                                                        .font(.caption2)
                                                        .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex).opacity(0.82))
                                                }
                                            }
                                        }

                                        Spacer()

                                        if completed {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(app.theme.successColor)
                                        } else if isCurrent {
                                            Image(systemName: "waveform")
                                                .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .frame(minHeight: 54)
                                    .background(
                                        isCurrent ? Color.white.opacity(0.14) : Color.white.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                            .strokeBorder(isCurrent ? Color(hex: app.theme.darkFilledAccentHex).opacity(0.55) : Color.clear, lineWidth: 0.75)
                                    )
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    SourceDownloadContextMenuItems(sourceID: activeSrcID, item: row)
                                }
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                .id(row.id)
                            }
                        } header: {
                            Text(episodes.count > 1 ? "Danh sách tập (\(episodes.count))" : "Video hiện tại")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.75))
                                .textCase(nil)
                        }

                        if !existingPlaylists.isEmpty, let active {
                            Section {
                                ForEach(existingPlaylists) { col in
                                    HStack(spacing: 10) {
                                        Button {
                                            HapticTap.selection()
                                            let resolved = app.playlistItems(for: col)
                                            if let first = resolved.first {
                                                focusSeriesFeed(
                                                    episodes: resolved.map(\.item),
                                                    sourceID: first.sourceID,
                                                    title: col.title,
                                                    startAtItemID: first.item.id
                                                )
                                                activeModal = nil
                                            }
                                        } label: {
                                            HStack(spacing: 10) {
                                                Image(systemName: "rectangle.stack.fill")
                                                    .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(col.title)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(.white)
                                                        .lineLimit(1)
                                                    Text("\(col.items.count) video")
                                                        .font(.caption2)
                                                        .foregroundStyle(.white.opacity(0.68))
                                                }
                                                Spacer()
                                            }
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            HapticTap.light()
                                            app.addItem(active, sourceID: activeSrcID, toCollectionID: col.id)
                                        } label: {
                                            Image(systemName: "plus.circle.fill")
                                                .font(.title3)
                                                .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                                .frame(width: 44, height: 44)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Thêm vào \(col.title)")
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                                }
                            } header: {
                                Text("Danh sách Shorts (\(existingPlaylists.count))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                                    .textCase(nil)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .compatScrollContentBackground(.hidden)
                    .meineCenterActiveItem(
                        proxy: proxy,
                        id: activeEpisodeRowID,
                        totalCount: episodes.count,
                        trigger: "\(activeEdition ?? "")-\(activeEpisodeRowID ?? "")",
                        reduceMotion: reduceMotion
                    )
                }
            }
            .background(Color(hex: "#0D1117").ignoresSafeArea())
            .navigationTitle("Danh sách tập & Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { activeModal = nil }
                }
                if lockedSeriesTitle != nil && initialLockedSeriesTitle == nil {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Về Đề xuất") {
                            returnToContinuousFeed()
                            activeModal = nil
                        }
                    }
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationDragIndicator(.visible)
        .compatPresentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    // MARK: - Local Comments Drawer

    private var commentsSheet: some View {
        let currentKey = activeEntryID ?? "\(sourceID.rawValue)|\(items.first?.id ?? startID)"
        let rows = commentsByItem[currentKey, default: ["Góc quay đẹp quá!", "Chuyển cảnh mượt thật."]]
        return CompatNavigationStack {
            VStack(spacing: 12) {
                List(Array(rows.enumerated()), id: \.offset) { _, text in
                    Text(text).font(.subheadline)
                }
                .listStyle(.plain)

                HStack(spacing: 8) {
                    TextField("Viết bình luận…", text: $commentDraft)
                        .textFieldStyle(.roundedBorder)
                    Button("Gửi") {
                        let clean = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        commentsByItem[currentKey, default: rows].append(clean)
                        commentDraft = ""
                    }
                    .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
            .navigationTitle("Bình luận (\(rows.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { activeModal = nil }
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationCornerRadius(28)
    }

    // MARK: - Deep Random Source Discovery + Continuous Feed Management

    private func maybeTriggerDeepDiscovery(around entryID: String) {
        guard lockedSeriesTitle == nil, !isDiscoveringMore else { return }
        guard let idx = feedEntries.firstIndex(where: { $0.id == entryID }) else { return }
        if idx >= max(0, feedEntries.count - 7) {
            discoverMoreShorts()
        }
    }

    private func discoverMoreShorts(jumpToFirstNew: Bool = false) {
        guard lockedSeriesTitle == nil else { return }
        discoveryTask?.cancel()
        isDiscoveringMore = true
        let allSources = app.sources
        let includeNSFW = app.effectiveShowNSFW(for: sourceID)
        let initialSeed = feedEntries
        let primarySrc = sourceID

        discoveryTask = Task { @MainActor in
            await crawler.configure(
                sources: allSources,
                primarySourceID: primarySrc,
                initialEntries: initialSeed,
                includeNSFW: includeNSFW
            )
            let discovered = await crawler.discoverNextBatch(desiredCount: 10)
            guard !Task.isCancelled else { return }
            isDiscoveringMore = false
            guard !discovered.isEmpty else {
                if jumpToFirstNew {
                    app.showHUD("Đã xáo trộn toàn bộ phim ngắn hiện có")
                }
                return
            }
            let existingIDs = Set(feedEntries.map(\.id))
            let fresh = discovered.filter { !existingIDs.contains($0.id) }
            guard !fresh.isEmpty else { return }
            feedEntries.append(contentsOf: fresh)
            baseEntries = feedEntries
            refreshSavedFractions(for: fresh)
            recordPoolContext()
            if jumpToFirstNew, let target = fresh.first {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.24)) {
                    activeEntryID = target.id
                }
                app.showHUD("Đã tìm thêm \(fresh.count) phim ngắn ngẫu nhiên từ các nguồn")
            } else if let current = activeEntryID {
                scheduleLookahead(around: current, immediate: true)
            }
        }
    }

    private func shuffleAndDiscoverNewFeed() {
        guard lockedSeriesTitle == nil else { return }
        discoveryTask?.cancel()
        isDiscoveringMore = true
        let allSources = app.sources
        let includeNSFW = app.effectiveShowNSFW(for: sourceID)
        let primarySrc = sourceID
        let currentSeed = feedEntries

        discoveryTask = Task { @MainActor in
            await crawler.configure(
                sources: allSources,
                primarySourceID: primarySrc,
                initialEntries: currentSeed,
                includeNSFW: includeNSFW
            )
            await crawler.resetEpochAndShuffle(preferring: primarySrc)
            let discovered = await crawler.discoverNextBatch(desiredCount: 12)
            guard !Task.isCancelled else { return }
            isDiscoveringMore = false

            if !discovered.isEmpty {
                let existingIDs = Set(feedEntries.map(\.id))
                let fresh = discovered.filter { !existingIDs.contains($0.id) }
                if let first = fresh.first {
                    feedEntries.append(contentsOf: fresh)
                    baseEntries = feedEntries
                    refreshSavedFractions(for: fresh)
                    recordPoolContext()
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.25)) {
                        activeEntryID = first.id
                    }
                    app.showHUD("Đã khám phá \(fresh.count) phim ngắn ngẫu nhiên mới")
                    return
                }
            }
            // Fallback: reshuffle existing baseEntries excluding current
            let others = baseEntries.filter { $0.id != activeEntryID }.shuffled()
            if let cur = currentEntry, let next = others.first {
                feedEntries = [cur] + others
                recordPoolContext()
                activeEntryID = next.id
                app.showHUD("Đã xáo trộn lại danh sách phim ngắn")
            }
        }
    }

    private func recordPoolContext() {
        pool.recordFeedContext(
            sourceID: currentSourceID,
            items: feedEntries.map(\.item),
            activeID: currentItem?.id,
            lockedSeriesTitle: lockedSeriesTitle,
            entries: feedEntries
        )
    }

    private func seriesCacheKey(for entry: ShortFeedEntry) -> String {
        if let sid = entry.item.seriesID, !sid.isEmpty {
            return "\(entry.sourceID.rawValue)::\(sid)"
        }
        return entry.id
    }

    private func isVaxShortItem(_ item: CatalogItem) -> Bool {
        VaxUpstreamEngine.isDetailScheme(item.detailURL) || VaxUpstreamEngine.isVideoScheme(item.detailURL)
    }

    private func isVBookShortItem(_ item: CatalogItem) -> Bool {
        guard let d = item.detailURL else { return false }
        return d.hasPrefix("vbook://detail|") || d.hasPrefix("vbook://chap|")
    }

    private func isHentaiParkShortItem(_ item: CatalogItem) -> Bool {
        guard let d = item.detailURL else { return false }
        return d.hasPrefix("hentaipark://detail|") || d.hasPrefix("hentaipark://video|")
    }

    private func isResolvableShort(_ item: CatalogItem) -> Bool {
        if isVaxShortItem(item) || isVBookShortItem(item) || isHentaiParkShortItem(item) { return true }
        if let raw = item.streamURL, let url = MediaLocator.url(for: raw) {
            return CloudDriveResolver.isDeferredCloudURL(url) || DrivePublicResolver.isGoogleDriveDownloadURL(url)
        }
        return false
    }

    private func seriesEpisodes(for entry: ShortFeedEntry) -> [CatalogItem] {
        let key = seriesCacheKey(for: entry)
        if let cached = resolutionStore.hydratedSeriesByKey[key], !cached.isEmpty {
            return cached
        }
        if let sid = entry.item.seriesID, !sid.isEmpty {
            let appHydrated = app.hydratedEpisodes(forSeriesID: sid, sourceID: entry.sourceID)
            if !appHydrated.isEmpty {
                return appHydrated
            }
        }
        let appByItem = app.hydratedEpisodes(forSeriesID: entry.item.id, sourceID: entry.sourceID)
        if !appByItem.isEmpty {
            return appByItem
        }
        let sourceCatalog = app.source(byID: entry.sourceID)?.catalog ?? []
        let sameSourceFeed = feedEntries.filter { $0.sourceID == entry.sourceID }.map(\.item)
        let merged = sourceCatalog.isEmpty ? sameSourceFeed : (sourceCatalog + sameSourceFeed)
        return ShortsFeedBuilder.seriesEpisodes(for: entry.item, in: merged)
    }

    private func editionsAndActiveEpisode(for entry: ShortFeedEntry) -> (
        seriesKey: String,
        allEpisodes: [CatalogItem],
        editions: [String],
        activeEdition: String?,
        editionEpisodes: [CatalogItem],
        playingItem: CatalogItem
    ) {
        let key = seriesCacheKey(for: entry)
        let allEpisodes = seriesEpisodes(for: entry)
        let editions = AppModel.distinctEditions(in: allEpisodes)
        let playingItem = activeResolvedItemByEntryID[entry.id] ?? entry.item
        let activeEdition: String? = {
            if editions.count > 1 {
                if let pref = preferredEditionBySeries[key], editions.contains(pref) {
                    return pref
                }
                if let pEd = playingItem.edition?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !pEd.isEmpty, editions.contains(pEd) {
                    return pEd
                }
                if let eEd = entry.item.edition?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !eEd.isEmpty, editions.contains(eEd) {
                    return eEd
                }
                return editions.first
            }
            return editions.first
        }()
        let editionEpisodes: [CatalogItem] = {
            guard editions.count > 1, let activeEdition else { return allEpisodes }
            let filtered = allEpisodes.filter {
                $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == activeEdition
            }
            return filtered.isEmpty ? allEpisodes : filtered
        }()
        return (key, allEpisodes, editions, activeEdition, editionEpisodes, playingItem)
    }

    private func switchShortsEdition(to targetEdition: String, for entry: ShortFeedEntry) {
        let ctx = editionsAndActiveEpisode(for: entry)
        guard ctx.editions.contains(targetEdition) else { return }
        let targetEpisodes = ctx.allEpisodes.filter {
            $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == targetEdition
        }
        guard !targetEpisodes.isEmpty else { return }

        preferredEditionBySeries[ctx.seriesKey] = targetEdition
        selectedSeriesEdition = targetEdition

        let currentPlaying = ctx.playingItem
        let targetEp: CatalogItem = {
            if let epNum = currentPlaying.episode,
               let byNum = targetEpisodes.first(where: {
                   $0.episode == epNum && ($0.season == currentPlaying.season || $0.season == nil || currentPlaying.season == nil)
               }) {
                return byNum
            }
            if let ordIdx = ctx.editionEpisodes.firstIndex(where: { $0.id == currentPlaying.id }),
               targetEpisodes.indices.contains(ordIdx) {
                return targetEpisodes[ordIdx]
            }
            return targetEpisodes[0]
        }()

        let currentSec = (entry.id == activeEntryID) ? pool.currentTime() : 0
        if currentSec > 1.5 {
            pendingSeekAfterEditionSwitch = currentSec
        } else {
            pendingSeekAfterEditionSwitch = nil
        }

        let seriesTitle = ShortsFeedBuilder.seriesDisplayTitle(for: targetEp, episodes: targetEpisodes)

        if targetEpisodes.count > 1 {
            focusSeriesFeed(
                episodes: targetEpisodes,
                sourceID: entry.sourceID,
                title: seriesTitle,
                startAtItemID: targetEp.id,
                silentHUD: true
            )
            let newEntryID = ShortFeedEntry(sourceID: entry.sourceID, item: targetEp).id
            activeResolvedItemByEntryID[newEntryID] = targetEp
            if let firstEntry = feedEntries.first {
                let newKey = seriesCacheKey(for: firstEntry)
                resolutionStore.hydratedSeriesByKey[newKey] = ctx.allEpisodes
                preferredEditionBySeries[newKey] = targetEdition
            }
        } else {
            let replacement = ShortFeedEntry(sourceID: entry.sourceID, item: targetEp)
            let replKey = seriesCacheKey(for: replacement)
            resolutionStore.hydratedSeriesByKey[replKey] = ctx.allEpisodes
            if let firstSID = ctx.allEpisodes.first?.seriesID, !firstSID.isEmpty {
                resolutionStore.hydratedSeriesByKey["\(entry.sourceID.rawValue)::\(firstSID)"] = ctx.allEpisodes
            }
            preferredEditionBySeries[replKey] = targetEdition
            activeResolvedItemByEntryID[replacement.id] = targetEp

            if let idx = feedEntries.firstIndex(where: { $0.id == entry.id }) {
                feedEntries[idx] = replacement
                if let bIdx = baseEntries.firstIndex(where: { $0.id == entry.id }) {
                    baseEntries[bIdx] = replacement
                }
                refreshSavedFractions(for: [replacement])
                recordPoolContext()
                if replacement.id == entry.id {
                    resolutionStore.invalidate(for: replacement.id)
                    attach(replacement.id, resume: true, immediateLookahead: true, forceReload: true)
                } else {
                    skipNextResumeOnAttach = true
                    activeEntryID = replacement.id
                }
            } else {
                focusSeriesFeed(
                    episodes: targetEpisodes,
                    sourceID: entry.sourceID,
                    title: seriesTitle,
                    startAtItemID: targetEp.id,
                    silentHUD: true
                )
            }
        }
        activeCardRevision &+= 1
        app.showHUD("Đã chuyển sang bản \(targetEdition)")
    }

    private func isEpisodeCompleted(_ row: CatalogItem, sourceID sid: SourceID) -> Bool {
        let snap = app.progress(for: app.mediaRef(sourceID: sid, item: row))
        if case .cinema(_, _, let done) = snap?.payload { return done }
        return false
    }

    private func focusSeriesFeed(
        episodes: [CatalogItem],
        sourceID sid: SourceID,
        title: String,
        startAtItemID: String,
        silentHUD: Bool = false
    ) {
        guard !episodes.isEmpty else { return }
        let entries = episodes.map { ShortFeedEntry(sourceID: sid, item: $0) }
        let targetEntry = entries.first(where: { $0.item.id == startAtItemID }) ?? entries[0]
        let isSameClip = (targetEntry.id == activeEntryID)
        if !isSameClip, let activeEntryID {
            persist(activeEntryID)
        }
        feedEntries = entries
        lockedSeriesTitle = title
        refreshSavedFractions(for: entries)
        pool.autoLoop = false
        recordPoolContext()
        if isSameClip {
            if pendingSeekAfterEditionSwitch != nil {
                resolutionStore.invalidate(for: targetEntry.id)
                attach(targetEntry.id, resume: true, immediateLookahead: true, forceReload: true)
            } else {
                scheduleLookahead(around: targetEntry.id, immediate: true)
            }
        } else {
            skipNextResumeOnAttach = true
            activeEntryID = targetEntry.id
            scheduleLookahead(around: targetEntry.id, immediate: true)
        }
        if !silentHUD {
            app.showHUD("Đang xem trọn bộ: \(title)")
        }
    }

    private func returnToContinuousFeed() {
        let current = activeEntryID
        feedEntries = baseEntries
        lockedSeriesTitle = nil
        refreshSavedFractions(for: baseEntries)
        pool.autoLoop = !autoScrollNext
        recordPoolContext()
        if let current, feedEntries.contains(where: { $0.id == current }) {
            scheduleLookahead(around: current, immediate: true)
        } else if let first = feedEntries.first {
            activeEntryID = first.id
        }
        app.showHUD("Đã quay lại luồng lướt liên tục")
    }

    private func advanceToNextShort() {
        guard let currentID = activeEntryID,
              let idx = feedEntries.firstIndex(where: { $0.id == currentID }) else { return }
        let nextIdx = idx + 1
        guard feedEntries.indices.contains(nextIdx) else {
            pool.seek(0, force: true)
            subtitleTTS.handleSeek()
            pool.play()
            return
        }
        let nextID = feedEntries[nextIdx].id
        withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.25)) {
            activeEntryID = nextID
        }
    }

    private func resolvedPlayURL(for entry: ShortFeedEntry) -> URL? {
        if app.downloads.localHLSPlaylistURL(sourceID: entry.sourceID, itemID: entry.item.id) != nil {
            return resolutionStore.stream(for: entry.id)?.url
        }
        if let local = app.downloads.localMediaURL(sourceID: entry.sourceID, itemID: entry.item.id) {
            return local
        }
        if let cached = resolutionStore.stream(for: entry.id) {
            return cached.url
        }
        guard let raw = entry.item.streamURL, !raw.isEmpty, let url = MediaLocator.url(for: raw) else { return nil }
        if ShortsPlayerPool.isBlockedUnresolvedScheme(url) {
            return nil
        }
        if CloudDriveResolver.isDeferredCloudURL(url) || DrivePublicResolver.isGoogleDriveDownloadURL(url) {
            return nil
        }
        return url
    }

    private func hasPlayableStream(_ entry: ShortFeedEntry) -> Bool {
        pool.canInstantResume(entryID: entry.id) || resolvedPlayURL(for: entry) != nil
    }

    private func boot() {
        LocalMediaHeaderProxy.shared.startListenerInBackground()
        if !isFullScreenCover {
            pool.activeNavigationToken = navToken
        }
        configureSubtitleEnginesOnBoot()
        autoScrollNext = app.shortsDefaults.autoScrollNext
        cleanMode = app.shortsDefaults.cleanMode
        pool.autoLoop = !(autoScrollNext || lockedSeriesTitle != nil)
        pool.onPlayToEnd = {
            advanceToNextShort()
        }
        pool.onItemFailed = { failedEntryID, reason in
            handleActiveShortPlaybackFailure(entryID: failedEntryID ?? activeEntryID, reason: reason)
        }

        // In normal discovery mode, shuffle tail cards (keep tapped start card first!) so every visit feels fresh!
        let startEntry = feedEntries.first(where: { $0.item.id == startID }) ?? feedEntries.first
        if lockedSeriesTitle == nil, let startEntry, feedEntries.count > 2 {
            let rest = feedEntries.filter { $0.id != startEntry.id }.shuffled()
            feedEntries = [startEntry] + rest
            baseEntries = feedEntries
        }
        refreshSavedFractions(for: feedEntries)

        let targetID = startEntry?.id ?? ""
        let resumingLivePiP = (pool.activeItemID == startEntry?.item.id && pool.hasLoadedItem() && (pool.isPiPActive || pool.isPlaying()))
        activeEntryID = targetID
        recordPoolContext()
        pool.ensureAudioSessionActive(force: true)

        if resumingLivePiP {
            pool.configurePiPIfNeeded(autoStartFromInline: true)
            scheduleLookahead(around: targetID, immediate: true)
            if lockedSeriesTitle == nil && feedEntries.count < 12 {
                discoverMoreShorts()
            }
            return
        }
        attach(targetID, resume: true, immediateLookahead: true)
        if lockedSeriesTitle == nil && feedEntries.count < 12 {
            discoverMoreShorts()
        }
    }

    private func handleActiveShortPlaybackFailure(entryID: String?, reason: String) {
        guard let entryID,
              entryID == activeEntryID,
              let entry = feedEntries.first(where: { $0.id == entryID }) else { return }

        let hadCachedStream = (resolutionStore.stream(for: entryID) != nil)
        resolutionStore.invalidate(for: entryID)
        if let detail = entry.item.detailURL {
            Task { await EpisodeStreamPrewarmCache.shared.invalidate(detailURL: detail) }
        }

        let allMirrors = resolutionStore.resolvedMirrorsByEntry[entryID] ?? entry.item.mirrors
        let nextMirrorIdx = attemptedMirrorIndexByEntry[entryID] ?? 0
        if nextMirrorIdx < allMirrors.count {
            let rawMirror = allMirrors[nextMirrorIdx]
            attemptedMirrorIndexByEntry[entryID] = nextMirrorIdx + 1
            resolutionStatusByID[entryID] = .resolving
            resolveTask?.cancel()
            resolveGen &+= 1
            let myGen = resolveGen
            app.showHUD("Đang chuyển luồng dự phòng (\(nextMirrorIdx + 1)/\(allMirrors.count))…")
            resolveTask = Task { @MainActor in
                var mirrorURL: URL?
                var mirrorMime: String?
                var mirrorSubs: [VaxSubtitleTrack] = []
                if VaxUpstreamEngine.isVideoScheme(rawMirror) {
                    var didSniffMirror = false
                    let resolvedMirror: VaxResolvedVideoStream?
                    if let fast = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                        videoSchemeURL: rawMirror,
                        mirrors: [],
                        allowWebViewSniff: false
                    ) {
                        resolvedMirror = fast
                    } else {
                        didSniffMirror = true
                        resolvedMirror = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                            videoSchemeURL: rawMirror,
                            mirrors: [],
                            allowWebViewSniff: true
                        )
                    }
                    if let res = resolvedMirror, let parsed = MediaLocator.url(for: res.streamURL) {
                        if didSniffMirror {
                            pool.ensureAudioSessionActive(force: true)
                        }
                        if !res.headers.isEmpty {
                            if let hostName = parsed.host {
                                CloudHTTPAuthRegistry.shared.register(
                                    host: hostName,
                                    headers: res.headers,
                                    allowHTTP: parsed.scheme?.lowercased() == "http",
                                    sourceID: entry.sourceID.rawValue
                                )
                            }
                            CloudHTTPAuthRegistry.shared.register(
                                urlPrefix: res.streamURL,
                                headers: res.headers,
                                sourceID: entry.sourceID.rawValue
                            )
                        }
                        mirrorURL = parsed
                        mirrorMime = res.mimeType
                        mirrorSubs = res.subtitles
                    }
                } else if rawMirror.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(rawMirror) {
                    if let res = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: rawMirror),
                       let rawStream = res.streamURL,
                       let parsed = MediaLocator.url(for: rawStream) {
                        if !res.headers.isEmpty {
                            if let hostName = parsed.host {
                                CloudHTTPAuthRegistry.shared.register(
                                    host: hostName,
                                    headers: res.headers,
                                    allowHTTP: parsed.scheme?.lowercased() == "http",
                                    sourceID: entry.sourceID.rawValue
                                )
                            }
                            CloudHTTPAuthRegistry.shared.register(
                                urlPrefix: rawStream,
                                headers: res.headers,
                                sourceID: entry.sourceID.rawValue
                            )
                        }
                        mirrorURL = parsed
                    }
                } else {
                    mirrorURL = MediaLocator.url(for: rawMirror)
                }
                guard !Task.isCancelled, resolveGen == myGen, activeEntryID == entryID else { return }
                guard let validURL = mirrorURL, !ShortsPlayerPool.isBlockedUnresolvedScheme(validURL) else {
                    handleActiveShortPlaybackFailure(entryID: entryID, reason: reason)
                    return
                }
                let wrapped = ShortsResolutionStore.makeStream(
                    url: validURL,
                    upstream: validURL,
                    expiresAt: nil,
                    subtitles: mirrorSubs,
                    mimeType: mirrorMime
                )
                let anchorIdx = feedEntries.firstIndex(where: { $0.id == entryID })
                resolutionStore.setStream(wrapped, for: entryID, indexByID: feedIndexByID(), anchorIndex: anchorIdx)
                resolutionStatusByID.removeValue(forKey: entryID)
                activeCardRevision &+= 1
                if !mirrorSubs.isEmpty {
                    applySubtitlesForActiveEntry(entry, tracks: mirrorSubs)
                }
                let hdrs = Self.resolvedHeaders(for: entry.item, url: validURL)
                pool.attach(
                    url: validURL,
                    upstreamURL: validURL,
                    cacheKey: ShortsPreloader.cacheKey("\(entry.id)_m\(nextMirrorIdx)"),
                    entryID: entry.id,
                    mimeType: mirrorMime,
                    headers: hdrs.isEmpty ? nil : hdrs,
                    forceReload: true
                ) {
                    playbackClockState.isBuffering = false
                    pool.setRate(playbackRate)
                    pool.play()
                    if keepLiveSTTAcrossSwipes {
                        Task { @MainActor in await toggleLiveSTT(true) }
                    }
                }
            }
            return
        }

        let wasWarmResumed = (resolutionStore.lastInstantResumedEntryID == entryID)
        if wasWarmResumed { resolutionStore.lastInstantResumedEntryID = nil }
        if (hadCachedStream || wasWarmResumed) && isResolvableShort(entry.item) && !resolutionStore.didAutoRetryExpired.contains(entryID) {
            resolutionStore.didAutoRetryExpired.insert(entryID)
            let detailURL = entry.item.detailURL
            Task { @MainActor in
                if let detailURL {
                    await EpisodeStreamPrewarmCache.shared.invalidate(detailURL: detailURL)
                }
                guard activeEntryID == entryID else { return }
                attach(entryID, resume: true, forceReload: true)
            }
            return
        }
        resolutionStatusByID[entryID] = .failed(reason.isEmpty ? "Không thể phát luồng video ngắn này." : reason)
    }

    private func applyPlaybackStartPosition(for entry: ShortFeedEntry, resume: Bool) {
        if let pendingSeek = pendingSeekAfterEditionSwitch {
            pendingSeekAfterEditionSwitch = nil
            if pendingSeek > 1.0 {
                pool.seek(pendingSeek, force: true)
                playbackClockState.seconds = pendingSeek
                return
            }
        }
        if resume {
            applyResume(entry)
        } else {
            pool.seek(0, force: true)
            playbackClockState.seconds = 0
        }
    }

    private func scheduleVaultSeriesHydrationIfNeeded(for entry: ShortFeedEntry) {
        let item = entry.item
        guard UpstreamRunner.isEpisodeMediaScheme(item.detailURL),
              seriesEpisodes(for: entry).count <= 1 else { return }
        let key = seriesCacheKey(for: entry)
        vaultSeriesHydrationTask?.cancel()
        vaultSeriesHydrationTask = Task { @MainActor in
            let hydrated = await app.ensureSeriesEpisodesHydrated(for: item, sourceID: entry.sourceID)
            guard !Task.isCancelled, hydrated.count > 1 else { return }
            let eps = hydrated.map { ep -> CatalogItem in
                var copy = ep
                copy.kind = .shorts
                return copy
            }
            resolutionStore.hydratedSeriesByKey[key] = eps
            if let firstSID = eps.first?.seriesID, !firstSID.isEmpty {
                resolutionStore.hydratedSeriesByKey["\(entry.sourceID.rawValue)::\(firstSID)"] = eps
            }
            if activeEntryID == entry.id {
                activeCardRevision &+= 1
            }
        }
    }

    private func attach(_ entryID: String, resume: Bool, immediateLookahead: Bool = false, forceReload: Bool = false) {
        pausedIndicator = false
        resolveTask?.cancel()
        resolveTask = nil
        vaultSeriesHydrationTask?.cancel()
        vaultSeriesHydrationTask = nil
        resolutionStore.deferredLookaheadTask?.cancel()
        resolutionStore.deferredLookaheadTask = nil
        resolutionStore.lastInstantResumedEntryID = nil
        resolveGen &+= 1
        let myGen = resolveGen
        playbackClockState.duration = 0
        playbackClockState.isBuffering = false
        attemptedMirrorIndexByEntry[entryID] = 0

        guard let entryIdx = feedEntries.firstIndex(where: { $0.id == entryID }) else {
            if !pool.isPiPActive {
                pool.attach(url: nil)
            }
            return
        }
        let entry = feedEntries[entryIdx]
        scheduleVaultSeriesHydrationIfNeeded(for: entry)

        // 0) Check live ShortsPlayerPool (active or ready warm slot) BEFORE ShortsResolutionStore TTL
        // so swipe-back promotes/resumes instantaneously even if the resolved URL's TTL expired!
        if !forceReload, pool.canInstantResume(entryID: entry.id) {
            resolutionStatusByID.removeValue(forKey: entryID)
            let cached = resolutionStore.stream(for: entryID)
            let tracks = cached?.subtitles ?? subtitleTracksByEntry[entry.id] ?? []
            applySubtitlesForActiveEntry(entry, tracks: tracks)
            let resumed = pool.instantResume(entryID: entry.id) {
                playbackClockState.isBuffering = false
                applyPlaybackStartPosition(for: entry, resume: resume)
                pool.setRate(playbackRate)
                pool.play()
                if keepLiveSTTAcrossSwipes {
                    Task { @MainActor in await toggleLiveSTT(true) }
                }
            }
            if resumed {
                resolutionStore.lastInstantResumedEntryID = entry.id
                activeCardRevision &+= 1
                scheduleLookahead(around: entryIdx, immediate: immediateLookahead)
                return
            }
        }

        if let readyURL = resolvedPlayURL(for: entry),
           !ShortsPlayerPool.isBlockedUnresolvedScheme(readyURL) {
            resolutionStatusByID.removeValue(forKey: entryID)
            let cached = resolutionStore.stream(for: entryID)
            let upstream = cached?.upstream ?? readyURL
            let tracks = cached?.subtitles ?? []
            let hdrs = Self.resolvedHeaders(for: entry.item, url: upstream)
            applySubtitlesForActiveEntry(entry, tracks: tracks)
            pool.attach(
                url: readyURL,
                upstreamURL: upstream,
                cacheKey: ShortsPreloader.cacheKey(entry.id),
                entryID: entry.id,
                mimeType: cached?.mimeType,
                headers: hdrs.isEmpty ? nil : hdrs,
                forceReload: forceReload
            ) {
                playbackClockState.isBuffering = false
                applyPlaybackStartPosition(for: entry, resume: resume)
                pool.setRate(playbackRate)
                pool.play()
                if keepLiveSTTAcrossSwipes {
                    Task { @MainActor in await toggleLiveSTT(true) }
                }
            }
            // Start coalesced 3-5 ahead lookahead immediately without waiting for onReadyToPlay!
            scheduleLookahead(around: entryIdx, immediate: immediateLookahead)
            return
        }

        guard isResolvableShort(entry.item) else {
            if !pool.isPiPActive {
                pool.attach(url: nil)
            }
            scheduleLookahead(around: entryIdx, immediate: immediateLookahead)
            return
        }

        if !pool.isPiPActive {
            pool.pauseForPendingTransition(pendingEntryID: entry.id)
        }
        resolutionStatusByID[entryID] = .resolving
        // Defer lookahead so neighboring resolves/prefetches don't starve the active card
        // until it resolves & renders its first frame (with a 450ms fallback timer).
        scheduleDeferredLookahead(around: entry.id, generation: myGen, fallbackMs: 450)

        PlaybackBandwidthGate.setActive(true)
        resolveTask = Task { @MainActor in
            defer {
                PlaybackBandwidthGate.setActive(false)
                prefetchWindowCovers()
            }
            guard let resolved = await resolveOrJoinStream(for: entry, updateSeriesCache: true, allowWebViewSniff: true) else {
                guard !Task.isCancelled, resolveGen == myGen, activeEntryID == entryID else { return }
                resolutionStatusByID[entryID] = .failed("Không thể tải luồng video ngắn từ nguồn này.")
                return
            }
            guard !Task.isCancelled, resolveGen == myGen, activeEntryID == entryID else { return }
            resolutionStatusByID.removeValue(forKey: entryID)
            activeCardRevision &+= 1
            applySubtitlesForActiveEntry(entry, tracks: resolved.subtitles)
            let upstream = resolved.upstream ?? resolved.url
            let hdrs = Self.resolvedHeaders(for: entry.item, url: upstream)
            pool.attach(
                url: resolved.url,
                upstreamURL: upstream,
                cacheKey: ShortsPreloader.cacheKey(entry.id),
                entryID: entry.id,
                mimeType: resolved.mimeType,
                headers: hdrs.isEmpty ? nil : hdrs,
                forceReload: forceReload
            ) {
                playbackClockState.isBuffering = false
                applyPlaybackStartPosition(for: entry, resume: resume)
                pool.setRate(playbackRate)
                pool.play()
                if keepLiveSTTAcrossSwipes {
                    Task { @MainActor in await toggleLiveSTT(true) }
                }
            }
        }
    }

    /// Resolves `meine://` / `vax://` detail & video schemes (WITH embedded subtitle tracks!),
    /// or deferred cloud / Google Drive URLs. Routes HLS directly through zero-socket `MeineHLSResourceLoader` inside `ShortsPlayerPool`!
    private func resolveConcreteStream(
        for entry: ShortFeedEntry,
        updateSeriesCache: Bool,
        allowWebViewSniff: Bool = true,
        skipNonSniffPass: Bool = false
    ) async -> (playable: URL, upstream: URL?, expiresAt: Date?, subtitles: [VaxSubtitleTrack], mimeType: String?, mirrors: [String])? {
        if let offlineHLS = app.downloads.localHLSPlaylistURL(sourceID: entry.sourceID, itemID: entry.item.id),
           let loopback = await LocalMediaHeaderProxy.shared.offlineHLSURL(forLocalPlaylist: offlineHLS) {
            return (loopback, loopback, nil, [], "application/vnd.apple.mpegurl", [])
        }
        if let local = app.downloads.localMediaURL(sourceID: entry.sourceID, itemID: entry.item.id) {
            return (local, local, nil, [], nil, [])
        }
        if let cached = resolutionStore.stream(for: entry.id) {
            return (cached.url, cached.upstream ?? cached.url, cached.expiresAt, cached.subtitles, cached.mimeType, resolutionStore.resolvedMirrorsByEntry[entry.id] ?? entry.item.mirrors)
        }

        var workingItem = entry.item
        // 1) Hydrate series episodes if this Short card is a work-level `vax://detail|`, `meine://detail|`, `vbook://detail|`, or `hentaipark://detail|` item.
        // Check `resolutionStore.hydratedSeriesByKey` and `WorkDetailCache.shared` first to skip redundant detail network hops!
        if let detail = workingItem.detailURL,
           (VaxUpstreamEngine.isDetailScheme(detail) || detail.hasPrefix("vbook://detail|") || detail.hasPrefix("hentaipark://detail|")) {
            let key = seriesCacheKey(for: entry)
            var normalizedEpisodes: [CatalogItem]? = nil
            if let cachedSeries = resolutionStore.hydratedSeriesByKey[key], !cachedSeries.isEmpty {
                normalizedEpisodes = cachedSeries
            } else if let sid = workingItem.seriesID, !sid.isEmpty,
                      let cachedBySID = resolutionStore.hydratedSeriesByKey["\(entry.sourceID.rawValue)::\(sid)"],
                      !cachedBySID.isEmpty {
                normalizedEpisodes = cachedBySID
            }

            if normalizedEpisodes == nil {
                let tempWork = CatalogWorkGrouper.buildWork(from: [workingItem], sourceID: entry.sourceID)
                let detailKey = UpstreamRunner.workDetailCacheKey(sourceID: entry.sourceID, work: tempWork)
                let hydratedWork: CatalogWork?
                if let peeked = WorkDetailCache.shared.peekSync(detailKey),
                   !peeked.isStale,
                   !peeked.work.episodes.isEmpty {
                    hydratedWork = peeked.work
                } else if let src = app.source(byID: entry.sourceID) {
                    let fetched: CatalogWork?
                    if detail.hasPrefix("vbook://detail|") {
                        fetched = await VBookUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src)
                    } else if detail.hasPrefix("hentaipark://detail|") {
                        fetched = await HentaiParkUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src)
                    } else {
                        fetched = await VaxUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src)
                    }
                    if let fetched, !fetched.episodes.isEmpty {
                        await WorkDetailCache.shared.set(detailKey, work: fetched)
                    }
                    hydratedWork = fetched
                } else {
                    hydratedWork = nil
                }
                if let hydrated = hydratedWork, !hydrated.episodes.isEmpty {
                    let workURL = hydrated.detailURL
                    let eps = hydrated.episodes.map { ep -> CatalogItem in
                        var copy = ep
                        copy.kind = .shorts
                        if (copy.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
                           let workURL, !UpstreamRunner.isEpisodeMediaScheme(workURL) {
                            copy.workDetailURL = workURL
                        }
                        return copy
                    }
                    if updateSeriesCache {
                        resolutionStore.hydratedSeriesByKey[key] = eps
                        if let firstSID = eps.first?.seriesID, !firstSID.isEmpty {
                            resolutionStore.hydratedSeriesByKey["\(entry.sourceID.rawValue)::\(firstSID)"] = eps
                        }
                        app.registerHydratedEpisodes(
                            eps,
                            sourceID: entry.sourceID,
                            workID: hydrated.id,
                            workDetailURL: workURL,
                            aliasWorkID: entry.item.id
                        )
                        if entry.id == activeEntryID {
                            activeCardRevision &+= 1
                        }
                    }
                    normalizedEpisodes = eps
                }
            }

            if let normalizedEpisodes, !normalizedEpisodes.isEmpty {
                let editionPool: [CatalogItem] = {
                    if let pref = preferredEditionBySeries[key], !pref.isEmpty {
                        let matched = normalizedEpisodes.filter {
                            $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == pref
                        }
                        if !matched.isEmpty { return matched }
                    }
                    return normalizedEpisodes
                }()
                var resumeEp = editionPool[0]
                var latestDate: Date = .distantPast
                for ep in editionPool {
                    if let snap = app.progress(for: app.mediaRef(sourceID: entry.sourceID, item: ep)), snap.updatedAt > latestDate {
                        latestDate = snap.updatedAt
                        resumeEp = ep
                    }
                }
                workingItem = resumeEp
                activeResolvedItemByEntryID[entry.id] = resumeEp
                if entry.id == activeEntryID {
                    activeCardRevision &+= 1
                }
            } else {
                return nil
            }
        }

        // 2) Resolve `hentaipark://video|`, `vax://video|`, `meine://video|`, or `vbook://chap|` WITH embedded subtitles!
        if let detail = workingItem.detailURL, detail.hasPrefix("hentaipark://video|") {
            let resolvedHP: (streamURL: String, mirrors: [String], headers: [String: String])?
            if let pre = await EpisodeStreamPrewarmCache.shared.joinOrCachedHentaiPark(detailURL: detail), !pre.streamURL.isEmpty {
                resolvedHP = (pre.streamURL, pre.mirrors, pre.headers)
            } else {
                resolvedHP = await HentaiParkUpstreamEngine.resolveVideoStream(videoSchemeURL: detail)
            }
            guard let resolvedHP,
                  let upstreamURL = MediaLocator.url(for: resolvedHP.streamURL),
                  !ShortsPlayerPool.isBlockedUnresolvedScheme(upstreamURL) else {
                return nil
            }
            if !resolvedHP.headers.isEmpty {
                if let hostName = upstreamURL.host {
                    CloudHTTPAuthRegistry.shared.register(
                        host: hostName,
                        headers: resolvedHP.headers,
                        allowHTTP: upstreamURL.scheme?.lowercased() == "http",
                        sourceID: entry.sourceID.rawValue
                    )
                }
                CloudHTTPAuthRegistry.shared.register(
                    urlPrefix: resolvedHP.streamURL,
                    headers: resolvedHP.headers,
                    sourceID: entry.sourceID.rawValue
                )
            }
            let mergedMirrors = workingItem.mirrors + resolvedHP.mirrors.filter { $0 != resolvedHP.streamURL && !workingItem.mirrors.contains($0) }
            return (upstreamURL, upstreamURL, nil, [], nil, mergedMirrors)
        }

        if let detail = workingItem.detailURL, detail.hasPrefix("vbook://chap|") {
            let preVBook = await EpisodeStreamPrewarmCache.shared.joinOrCachedVBook(detailURL: detail)
            let resolvedVBook: VBookUpstreamEngine.VBookResolvedTrack?
            if let preVBook, let raw = preVBook.streamURL, !raw.isEmpty {
                resolvedVBook = preVBook
            } else {
                resolvedVBook = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: detail)
            }
            guard let resolvedVBook,
                  let rawStream = resolvedVBook.streamURL,
                  let upstreamURL = MediaLocator.url(for: rawStream),
                  !ShortsPlayerPool.isBlockedUnresolvedScheme(upstreamURL) else {
                return nil
            }
            if !resolvedVBook.headers.isEmpty {
                if let hostName = upstreamURL.host {
                    CloudHTTPAuthRegistry.shared.register(
                        host: hostName,
                        headers: resolvedVBook.headers,
                        allowHTTP: upstreamURL.scheme?.lowercased() == "http",
                        sourceID: entry.sourceID.rawValue
                    )
                }
                CloudHTTPAuthRegistry.shared.register(
                    urlPrefix: rawStream,
                    headers: resolvedVBook.headers,
                    sourceID: entry.sourceID.rawValue
                )
            }
            for (mURLStr, mHdrs) in resolvedVBook.mirrorHeaders where !mHdrs.isEmpty {
                if let mURL = MediaLocator.url(for: mURLStr), let mHost = mURL.host {
                    CloudHTTPAuthRegistry.shared.register(
                        host: mHost,
                        headers: mHdrs,
                        allowHTTP: mURL.scheme?.lowercased() == "http",
                        sourceID: entry.sourceID.rawValue
                    )
                }
                CloudHTTPAuthRegistry.shared.register(
                    urlPrefix: mURLStr,
                    headers: mHdrs,
                    sourceID: entry.sourceID.rawValue
                )
            }
            let subs = resolvedVBook.subtitles.map { track -> VaxSubtitleTrack in
                let probe = "\(track.label) \(track.url)".lowercased()
                let inferredLang: String
                if probe.contains("việt") || probe.contains("viet") || probe.contains(".vi.") || probe.contains("_vi.") || probe.contains("lang=vi") {
                    inferredLang = "vi"
                } else if probe.contains("english") || probe.contains("tiếng anh") || probe.contains("engsub") || probe.contains(".en.") || probe.contains("_en.") || probe.contains("lang=en") {
                    inferredLang = "en"
                } else if probe.contains("zh") || probe.contains("trung") || probe.contains("chinese") {
                    inferredLang = "zh"
                } else if probe.contains("ja") || probe.contains("nhật") || probe.contains("japanese") {
                    inferredLang = "ja"
                } else if probe.contains("ko") || probe.contains("hàn") || probe.contains("korean") {
                    inferredLang = "ko"
                } else {
                    inferredLang = "und"
                }
                return VaxSubtitleTrack(url: track.url, lang: inferredLang, label: track.label, inlineContent: nil)
            }
            let mergedMirrors = workingItem.mirrors + resolvedVBook.mirrors.filter { $0 != rawStream && !workingItem.mirrors.contains($0) }
            return (upstreamURL, upstreamURL, nil, subs, nil, mergedMirrors)
        }

        if let detail = workingItem.detailURL, VaxUpstreamEngine.isVideoScheme(detail) {
            let preVax = await EpisodeStreamPrewarmCache.shared.joinOrCachedVax(detailURL: detail)
            let resolvedVax: VaxResolvedVideoStream?
            var didRunWebViewSniffer = false
            if let preVax, !preVax.streamURL.isEmpty {
                resolvedVax = preVax
            } else if allowWebViewSniff && !skipNonSniffPass {
                if let fast = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                    videoSchemeURL: detail,
                    mirrors: workingItem.mirrors,
                    allowWebViewSniff: false
                ) {
                    resolvedVax = fast
                } else {
                    didRunWebViewSniffer = true
                    resolvedVax = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                        videoSchemeURL: detail,
                        mirrors: workingItem.mirrors,
                        allowWebViewSniff: true
                    )
                }
            } else {
                didRunWebViewSniffer = allowWebViewSniff
                resolvedVax = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                    videoSchemeURL: detail,
                    mirrors: workingItem.mirrors,
                    allowWebViewSniff: allowWebViewSniff
                )
            }
            guard let resolvedVax,
                  let upstreamURL = MediaLocator.url(for: resolvedVax.streamURL),
                  !ShortsPlayerPool.isBlockedUnresolvedScheme(upstreamURL) else {
                return nil
            }
            if didRunWebViewSniffer {
                pool.ensureAudioSessionActive(force: true)
            }
            if !resolvedVax.headers.isEmpty {
                if let hostName = upstreamURL.host {
                    CloudHTTPAuthRegistry.shared.register(
                        host: hostName,
                        headers: resolvedVax.headers,
                        allowHTTP: upstreamURL.scheme?.lowercased() == "http",
                        sourceID: entry.sourceID.rawValue
                    )
                }
                CloudHTTPAuthRegistry.shared.register(
                    urlPrefix: resolvedVax.streamURL,
                    headers: resolvedVax.headers,
                    sourceID: entry.sourceID.rawValue
                )
            }
            // Pass upstreamURL directly — `ShortsPlayerPool` automatically uses zero-socket in-process `MeineHLSResourceLoader` for HLS!
            return (upstreamURL, upstreamURL, nil, resolvedVax.subtitles, resolvedVax.mimeType, workingItem.mirrors)
        }

        // 3) Direct, `.linkedOnly`, or deferred cloud / Google Drive URL
        let initialCandidate: URL? = app.downloads.linkedPlaybackDeferredURL(sourceID: entry.sourceID, itemID: workingItem.id)
            ?? workingItem.streamURL.flatMap(MediaLocator.url)
        guard var candidate = initialCandidate else {
            return nil
        }
        var expiresAt: Date? = nil
        if CloudDriveResolver.isDeferredCloudURL(candidate) {
            let deferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(candidate, sourceIDKey: entry.sourceID.rawValue)
            guard deferred.errorMessage == nil else { return nil }
            candidate = deferred.url
        }
        if DrivePublicResolver.isGoogleDriveDownloadURL(candidate) {
            if let fid = DrivePublicResolver.extractFileID(from: candidate), !fid.isEmpty {
                let rk = URLComponents(url: candidate, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name.caseInsensitiveCompare("resourcekey") == .orderedSame })?.value
                if let fast = await DrivePlaybackResolver.shared.resolveFastVideoStreams(fileID: fid, resourceKey: rk),
                   let opt = fast.bestProgressive {
                    return (opt.url, opt.url, fast.expiresAt, [], opt.mimeType, workingItem.mirrors)
                }
            }
            let drive = await DrivePublicResolver.resolveDirectPlayableURL(
                for: candidate,
                filenameHint: workingItem.title,
                badgeHint: workingItem.badge,
                playIntent: true,
                profile: .video
            )
            guard drive.errorMessage == nil else { return nil }
            candidate = drive.url
            expiresAt = Date().addingTimeInterval(20 * 60)
        }
        return (candidate, candidate, expiresAt, [], nil, workingItem.mirrors)
    }

    private func applyResume(_ entry: ShortFeedEntry) {
        let preserved = pool.lastAttachPreservedPosition ? pool.currentTime() : 0
        let ref = app.mediaRef(sourceID: entry.sourceID, item: entry.item)
        guard let snapshot = app.progress(for: ref) else {
            if preserved > 0.2 {
                playbackClockState.seconds = preserved
                return
            }
            pool.seek(0)
            playbackClockState.seconds = 0
            return
        }
        let playing = (entry.item.duration ?? 0) > 0 ? CompatDuration.seconds(entry.item.duration ?? 0) : nil
        let decision = ResumePolicy.decide(snapshot: snapshot, nowPlayingDuration: playing)
        switch decision.action {
        case .resume(let from, _):
            let mark = Double(from.components.seconds) + Double(from.components.attoseconds) / 1e18
            if preserved > 0.2 && preserved >= mark - 1.0 {
                playbackClockState.seconds = preserved
                return
            }
            pool.seek(mark)
            playbackClockState.seconds = mark
        default:
            if preserved > 0.2 {
                playbackClockState.seconds = preserved
                return
            }
            pool.seek(0)
            playbackClockState.seconds = 0
        }
    }

    private static func isHLSStream(url: URL, upstream: URL?, mimeType: String?) -> Bool {
        if MeineHLSResourceLoader.isCustomHLSScheme(url) || HLSAdCleaner.isHLSURL(url) {
            return true
        }
        if let upstream, (MeineHLSResourceLoader.isCustomHLSScheme(upstream) || HLSAdCleaner.isHLSURL(upstream)) {
            return true
        }
        if let mime = mimeType?.lowercased(), (mime.contains("mpegurl") || mime.contains("m3u8")) {
            return true
        }
        return false
    }

    private static func resolvedHeaders(for item: CatalogItem, url: URL) -> [String: String] {
        (item.httpHeaders?.isEmpty == false ? item.httpHeaders : nil)
            ?? CloudHTTPAuthRegistry.shared.headers(for: url)
    }

    private func feedIndexByID() -> [String: Int] {
        var map: [String: Int] = [:]
        map.reserveCapacity(feedEntries.count)
        for (idx, entry) in feedEntries.enumerated() {
            map[entry.id] = idx
        }
        return map
    }

    private func resolveOrJoinStream(
        for entry: ShortFeedEntry,
        updateSeriesCache: Bool,
        allowWebViewSniff: Bool
    ) async -> ResolvedShortStream? {
        if let cached = resolutionStore.stream(for: entry.id) {
            return cached
        }
        let handle = resolutionStore.startOrJoinResolution(
            entryID: entry.id,
            allowWebViewSniff: allowWebViewSniff
        ) {
            guard let resolved = await resolveConcreteStream(
                for: entry,
                updateSeriesCache: updateSeriesCache,
                allowWebViewSniff: allowWebViewSniff
            ) else {
                return nil
            }
            let wrapped = ShortsResolutionStore.makeStream(
                url: resolved.playable,
                upstream: resolved.upstream,
                expiresAt: resolved.expiresAt,
                subtitles: resolved.subtitles,
                mimeType: resolved.mimeType
            )
            let anchorIdx = activeEntryID.flatMap { id in feedEntries.firstIndex(where: { $0.id == id }) }
            resolutionStore.setStream(wrapped, for: entry.id, indexByID: feedIndexByID(), anchorIndex: anchorIdx)
            if !resolved.mirrors.isEmpty {
                resolutionStore.resolvedMirrorsByEntry[entry.id] = resolved.mirrors
            }
            return wrapped
        }
        if let hit = await handle.task.value {
            return hit
        }
        guard allowWebViewSniff, !handle.includesWebViewSniff, !Task.isCancelled else {
            return nil
        }
        let sniffHandle = resolutionStore.startOrJoinResolution(
            entryID: entry.id,
            allowWebViewSniff: true
        ) {
            guard let resolved = await resolveConcreteStream(
                for: entry,
                updateSeriesCache: updateSeriesCache,
                allowWebViewSniff: true,
                skipNonSniffPass: true
            ) else {
                return nil
            }
            let wrapped = ShortsResolutionStore.makeStream(
                url: resolved.playable,
                upstream: resolved.upstream,
                expiresAt: resolved.expiresAt,
                subtitles: resolved.subtitles,
                mimeType: resolved.mimeType
            )
            let anchorIdx = activeEntryID.flatMap { id in feedEntries.firstIndex(where: { $0.id == id }) }
            resolutionStore.setStream(wrapped, for: entry.id, indexByID: feedIndexByID(), anchorIndex: anchorIdx)
            if !resolved.mirrors.isEmpty {
                resolutionStore.resolvedMirrorsByEntry[entry.id] = resolved.mirrors
            }
            return wrapped
        }
        return await sniffHandle.task.value
    }

    private func prefetchWindowCovers(around explicitIndex: Int? = nil) {
        let baseIdx: Int
        if let explicitIndex, feedEntries.indices.contains(explicitIndex) {
            baseIdx = explicitIndex
        } else if let activeEntryID, let found = feedEntries.firstIndex(where: { $0.id == activeEntryID }) {
            baseIdx = found
        } else {
            return
        }
        let offsets = [0, 1, 2, -1, 3, 4, 5]
        let urls = offsets.compactMap { off -> String? in
            let idx = baseIdx + off
            guard feedEntries.indices.contains(idx) else { return nil }
            let raw = feedEntries[idx].item.coverURL
            return (raw?.isEmpty == false) ? raw : nil
        }
        if !urls.isEmpty {
            CoverImagePipeline.prefetch(urls: urls, maxPixelSize: 720)
        }
    }

    private func enqueueMediaPrefetch(
        for entry: ShortFeedEntry,
        playable: URL,
        upstream: URL?,
        mimeType: String?,
        priority: Int,
        warmPriority: Int?,
        maxConcurrentBytePrefetches: Int
    ) {
        guard !ShortsPlayerPool.isBlockedUnresolvedScheme(playable) else { return }
        let effUpstream = upstream ?? playable
        let key = ShortsPreloader.cacheKey(entry.id)
        let hdrs = Self.resolvedHeaders(for: entry.item, url: effUpstream)

        if playable.isFileURL || app.downloads.isDownloaded(sourceID: entry.sourceID, itemID: entry.item.id) {
            if let warmPriority {
                pool.prewarmSlot(
                    entryID: entry.id,
                    url: playable,
                    upstreamURL: effUpstream,
                    cacheKey: key,
                    mimeType: mimeType,
                    headers: hdrs,
                    priority: warmPriority
                )
            }
            return
        }

        guard maxConcurrentBytePrefetches > 0 else { return }
        let isHLS = Self.isHLSStream(url: playable, upstream: effUpstream, mimeType: mimeType)

        resolutionStore.enqueuePrefetch(entryID: entry.id, priority: priority) {
            if isHLS {
                let target = (playable.scheme?.lowercased() == "meine-hls-inline") ? playable : effUpstream
                await MeineHLSResourceLoader.shared.prewarmHLSStream(
                    url: target,
                    headers: hdrs,
                    leadingSegmentCount: 3,
                    allowInLowPowerMode: true,
                    cacheSegmentsToDisk: true
                )
            } else {
                await ShortsPreloader.preload(
                    url: playable,
                    key: key,
                    headers: hdrs,
                    maxBytes: ShortsPreloader.targetHeadBytes
                )
            }
            guard !Task.isCancelled else { return }
            if let warmPriority {
                pool.prewarmSlot(
                    entryID: entry.id,
                    url: playable,
                    upstreamURL: effUpstream,
                    cacheKey: key,
                    mimeType: mimeType,
                    headers: hdrs,
                    priority: warmPriority
                )
            }
        }
    }

    private func scheduleDeferredLookahead(around entryID: String, generation myGen: UInt64, fallbackMs: Int = 450) {
        resolutionStore.deferredLookaheadTask?.cancel()
        resolutionStore.deferredLookaheadTask = nil
        resolutionStore.lookaheadDebounceTask?.cancel()
        resolutionStore.lookaheadDebounceTask = nil
        resolutionStore.lookaheadCoordinatorTask?.cancel()
        resolutionStore.lookaheadCoordinatorTask = nil

        let deadline = Date().addingTimeInterval(Double(max(50, fallbackMs)) / 1000.0)
        resolutionStore.deferredLookaheadTask = Task { @MainActor in
            while !Task.isCancelled && resolveGen == myGen && activeEntryID == entryID {
                let status = resolutionStatusByID[entryID]
                let isFailed: Bool
                if case .failed = status { isFailed = true } else { isFailed = false }
                let isResolved = (status != .resolving)
                if isFailed || (isResolved && pool.isActiveFrameReady) || Date() >= deadline {
                    break
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            guard !Task.isCancelled, resolveGen == myGen, activeEntryID == entryID else { return }
            if let idx = feedEntries.firstIndex(where: { $0.id == entryID }) {
                scheduleLookahead(around: idx, immediate: false)
            }
        }
    }

    private func scheduleLookahead(around entryID: String, immediate: Bool = false) {
        guard let index = feedEntries.firstIndex(where: { $0.id == entryID }) else { return }
        scheduleLookahead(around: index, immediate: immediate)
    }

    private func scheduleLookahead(around index: Int, immediate: Bool = false) {
        guard feedEntries.indices.contains(index) else { return }
        resolutionStore.deferredLookaheadTask?.cancel()
        resolutionStore.deferredLookaheadTask = nil
        resolutionStore.lookaheadDebounceTask?.cancel()
        resolutionStore.lookaheadDebounceTask = nil
        resolutionStore.lookaheadCoordinatorTask?.cancel()
        resolutionStore.lookaheadCoordinatorTask = nil

        let anchorID = feedEntries[index].id
        let isFlinging = (resolutionStore.scrollPhase == .interacting || resolutionStore.scrollPhase == .decelerating)
        if !immediate && isFlinging {
            resolutionStore.lookaheadDebounceTask = Task { @MainActor in
                try? await Task.compatSleep(milliseconds: 90)
                guard !Task.isCancelled, activeEntryID == anchorID else { return }
                if let currentIdx = feedEntries.firstIndex(where: { $0.id == anchorID }) {
                    runLookahead(around: currentIdx, anchorEntryID: anchorID)
                }
            }
            return
        }
        runLookahead(around: index, anchorEntryID: anchorID)
    }

    private func runLookahead(around index: Int, anchorEntryID: String) {
        guard feedEntries.indices.contains(index) else { return }
        let policy = ShortsPrefetchPolicy.current()
        let isFlinging = (resolutionStore.scrollPhase == .interacting || resolutionStore.scrollPhase == .decelerating)
        let priorityOffsets = [1, 2, -1, 3, 4, 5]
        let fullOffsets = priorityOffsets.filter { off in
            off > 0 ? off <= policy.aheadCount : abs(off) <= policy.behindCount
        }
        // Pause low-priority i+4 / i+5 resolves while actively flinging; resume once scroll settles.
        let dispatchOffsets = isFlinging ? fullOffsets.filter { $0 <= 3 } : fullOffsets

        let fullWindowEntries: [ShortFeedEntry] = fullOffsets.compactMap { off in
            let idx = index + off
            return feedEntries.indices.contains(idx) ? feedEntries[idx] : nil
        }
        let dispatchEntries: [ShortFeedEntry] = dispatchOffsets.compactMap { off in
            let idx = index + off
            return feedEntries.indices.contains(idx) ? feedEntries[idx] : nil
        }

        var keepWindowIDs = Set(fullWindowEntries.map(\.id))
        keepWindowIDs.insert(anchorEntryID)
        if let activeEntryID {
            keepWindowIDs.insert(activeEntryID)
        }

        // Coalesce overlapping in-window tasks; cancel only tasks outside the new window.
        resolutionStore.setPrefetchConcurrency(policy.maxConcurrentBytePrefetches)
        resolutionStore.reconcileTasks(keepIDs: keepWindowIDs, activeID: activeEntryID)
        ShortsPreloader.cancelPrefetch(exceptKeys: Set(keepWindowIDs.map { ShortsPreloader.cacheKey($0) }))

        // Reconcile warm AVPlayer standby slots prioritizing i+1 then i-1 over i+2
        // so standbySlots == 2 ALWAYS retains [+1, -1] (never dropping i-1 on swipe!).
        let warmOffsets = [1, -1, 2].filter { off in
            let inPolicy = off > 0 ? off <= policy.aheadCount : abs(off) <= policy.behindCount
            return inPolicy && feedEntries.indices.contains(index + off)
        }
        var warmPriorityByID: [String: Int] = [:]
        for (rank, off) in warmOffsets.prefix(policy.standbySlots).enumerated() {
            warmPriorityByID[feedEntries[index + off].id] = rank
        }
        pool.reconcileWarmSlots(keepEntryIDs: Set(warmPriorityByID.keys), protectedEntryID: activeEntryID)

        prefetchWindowCovers(around: index)

        var resolveQueue: [(priority: Int, entry: ShortFeedEntry)] = []
        for (rank, entry) in dispatchEntries.enumerated() {
            if let ready = resolvedPlayURL(for: entry) {
                let cached = resolutionStore.stream(for: entry.id)
                enqueueMediaPrefetch(
                    for: entry,
                    playable: ready,
                    upstream: cached?.upstream ?? ready,
                    mimeType: cached?.mimeType,
                    priority: rank,
                    warmPriority: warmPriorityByID[entry.id],
                    maxConcurrentBytePrefetches: policy.maxConcurrentBytePrefetches
                )
            } else if isResolvableShort(entry.item) {
                resolveQueue.append((rank, entry))
            }
        }

        guard !resolveQueue.isEmpty else { return }
        let maxResolves = max(1, policy.maxConcurrentResolves)
        let maxBytePrefetches = policy.maxConcurrentBytePrefetches
        let queueSnapshot = resolveQueue
        let warmSnapshot = warmPriorityByID
        let keepSnapshot = keepWindowIDs

        resolutionStore.lookaheadCoordinatorTask = Task { @MainActor in
            await withTaskGroup(of: Void.self) { group in
                var cursor = 0
                let initial = min(maxResolves, queueSnapshot.count)
                while cursor < initial && !Task.isCancelled {
                    let job = queueSnapshot[cursor]
                    cursor += 1
                    group.addTask { @MainActor in
                        guard let resolved = await resolveOrJoinStream(
                            for: job.entry,
                            updateSeriesCache: true,
                            allowWebViewSniff: false
                        ) else { return }
                        guard !Task.isCancelled, keepSnapshot.contains(job.entry.id) else { return }
                        enqueueMediaPrefetch(
                            for: job.entry,
                            playable: resolved.url,
                            upstream: resolved.upstream ?? resolved.url,
                            mimeType: resolved.mimeType,
                            priority: job.priority,
                            warmPriority: warmSnapshot[job.entry.id],
                            maxConcurrentBytePrefetches: maxBytePrefetches
                        )
                    }
                }
                while await group.next() != nil {
                    guard !Task.isCancelled, cursor < queueSnapshot.count else { continue }
                    let job = queueSnapshot[cursor]
                    cursor += 1
                    group.addTask { @MainActor in
                        guard let resolved = await resolveOrJoinStream(
                            for: job.entry,
                            updateSeriesCache: true,
                            allowWebViewSniff: false
                        ) else { return }
                        guard !Task.isCancelled, keepSnapshot.contains(job.entry.id) else { return }
                        enqueueMediaPrefetch(
                            for: job.entry,
                            playable: resolved.url,
                            upstream: resolved.upstream ?? resolved.url,
                            mimeType: resolved.mimeType,
                            priority: job.priority,
                            warmPriority: warmSnapshot[job.entry.id],
                            maxConcurrentBytePrefetches: maxBytePrefetches
                        )
                    }
                }
            }
        }
    }

    private func playbackClock() async {
        while !Task.isCancelled {
            var isActivelyPlaying = false
            var isBufferingActive = false
            if let currentID = activeEntryID, !currentID.isEmpty {
                let nowSec = pool.seconds
                if !playbackClockState.isScrubbing {
                    if abs(playbackClockState.seconds - nowSec) >= 0.04 {
                        playbackClockState.seconds = nowSec
                    }
                }
                let knownDur = pool.knownDuration()
                if knownDur > 0 && abs(playbackClockState.duration - knownDur) >= 0.25 {
                    playbackClockState.duration = knownDur
                }
                let playingNow = pool.isPlaying()
                isActivelyPlaying = playingNow && !pausedIndicator
                if playingNow {
                    resolutionStore.didAutoRetryExpired.remove(currentID)
                }
                let nextBuf = pool.isBuffering() && !pausedIndicator
                isBufferingActive = nextBuf
                if playbackClockState.isBuffering != nextBuf {
                    playbackClockState.isBuffering = nextBuf
                }

                // Drive Subtitle TTS Dubbing from either timed cues, Hardsub OCR, or Live STT (including Local AI TTS!)
                if subtitleTTS.isEnabled {
                    let voiceOverride = app.cinemaDefaults.subtitleDubbingAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                    let aiCfg: AIGatewayConfig? = (subtitleTTS.useAI && !app.ttsCapableAIProviders.isEmpty)
                        ? app.activeTTSGatewayConfig(voiceOverride: voiceOverride.isEmpty ? nil : voiceOverride)
                        : nil
                    if !cues.isEmpty {
                        subtitleTTS.update(
                            currentTime: nowSec + cueTimeOffsetSeconds,
                            cues: cues,
                            translatedMap: subtitleTranslator.translatedByCueID,
                            displayMode: subtitleDisplayMode,
                            isPlaying: playingNow,
                            aiConfig: aiCfg
                        )
                    } else if hardsubOCR.isLiveRunning, let cap = hardsubOCR.displayCaption {
                        subtitleTTS.speakLiveCaption(
                            key: "ocr:\(hardsubOCR.liveCaptionKey):\(cap.primary)",
                            text: cap.primary,
                            estimatedDuration: 2.8,
                            isPlaying: playingNow,
                            aiConfig: aiCfg
                        )
                    } else if liveSTT.isRunning, let speakable = liveSTT.currentSpeakableCaption {
                        subtitleTTS.speakLiveCaption(
                            key: "stt-\(speakable.id)",
                            text: speakable.text,
                            estimatedDuration: 2.8,
                            isPlaying: playingNow,
                            aiConfig: aiCfg
                        )
                    }
                }

                if Date().timeIntervalSince(playbackClockState.lastSaved) >= ResumePolicy.autosaveInterval {
                    persist(currentID)
                }
            }
            let sleepNs: UInt64 = {
                if !isActivelyPlaying && !isBufferingActive && !playbackClockState.isScrubbing {
                    return 750_000_000
                }
                if cleanMode && !subtitleTTS.isEnabled && !playbackClockState.isScrubbing {
                    return 500_000_000
                }
                return ThermalGovernor.currentTier >= .throttled ? 350_000_000 : 200_000_000
            }()
            try? await Task.sleep(nanoseconds: sleepNs)
        }
    }

    private func persist(_ entryID: String, explicitSeconds: Double? = nil) {
        guard let entry = feedEntries.first(where: { $0.id == entryID }) else { return }
        guard !app.isHistoryExcluded(sourceID: entry.sourceID, itemID: ItemID(rawValue: entry.item.id), item: entry.item) else { return }
        let total = max(playbackClockState.duration > 0 ? playbackClockState.duration : (entry.item.duration ?? lengthFallback), 0.01)
        let now = explicitSeconds ?? (entry.id == activeEntryID ? playbackClockState.seconds : savedSeconds(entry))
        let completed = ResumePolicy.markCompleted(current: now, duration: total)
        resolutionStore.savedFractionByEntryID[entry.id] = min(1, max(0, now / total))
        app.saveProgress(
            ProgressSnapshot(
                ref: app.mediaRef(sourceID: entry.sourceID, item: entry.item),
                updatedAt: Date(),
                payload: .cinema(current: .seconds(now), duration: .seconds(total), completed: completed)
            )
        )
        playbackClockState.lastSaved = Date()
    }

    private func refreshSavedFractions(for entries: [ShortFeedEntry]) {
        for entry in entries {
            resolutionStore.savedFractionByEntryID[entry.id] = savedFraction(entry)
        }
    }

    private var lengthFallback: Double {
        let v = pool.knownDuration()
        return v.isFinite && v > 0 ? v : 1
    }

    private func savedFraction(_ entry: ShortFeedEntry) -> Double {
        min(1, savedSeconds(entry) / max(entry.item.duration ?? 1, 0.01))
    }

    private func savedSeconds(_ entry: ShortFeedEntry) -> Double {
        guard let snap = app.progress(for: app.mediaRef(sourceID: entry.sourceID, item: entry.item)),
              case .cinema(let current, _, _) = snap.payload else { return 0 }
        return Double(current.components.seconds) + Double(current.components.attoseconds) / 1e18
    }
}

// MARK: - Isolated Leaf ShortCardView (Zero Clock / AppModel Dict Re-Renders, Lightweight Scrim)

private enum ShortResolutionStatus: Equatable {
    case resolving
    case failed(String)
}

private struct ShortCardSnapshot {
    var entry: ShortFeedEntry
    var isCurrent: Bool
    var isLandscape: Bool
    var size: CGSize
    var insets: EdgeInsets
    var cleanMode: Bool
    var playableNow: Bool
    var isResolvable: Bool
    var resState: ShortResolutionStatus?
    var pausedIndicator: Bool
    var isLiked: Bool
    var likeCount: Int
    var commentCount: Int
    var isSaved: Bool
    var downloadStatus: DownloadItemStatus
    var episodesCount: Int
    var seriesTitle: String
    var epNumber: Int
    var totalEps: Int
    var availableEditions: [String]
    var activeEdition: String?
    var showBottomPlaylistBar: Bool
    var isResolvingDetail: Bool
    var savedFraction: Double
    var accentHex: String
    var sourceBadge: String?
    var hasActiveSubtitles: Bool
}

private struct ShortCardView: View {
    var snapshot: ShortCardSnapshot
    var pool: ShortsPlayerPool
    var clock: ShortsPlaybackClock
    var cues: [SubtitleCue]
    var subtitleTranslator: MovieSubtitleTranslator
    var subtitleDisplayMode: SubtitleDisplayMode
    var cueFontSize: Double
    var cueVerticalOffsetPercent: Double
    var cueTimeOffsetSeconds: Double
    var liveSTT: LiveAudioSubtitleEngine
    var hardsubOCR: CinemaHardsubOCREngine
    var heartBursts: [ShortsHeartBurst]
    var reduceMotion: Bool

    var onTapVideo: (CGPoint) -> Void
    var onCenterLongPress: () -> Void
    var onHold2xChanged: (Bool) -> Void
    var onSetCleanMode: (Bool) -> Void
    var onOpenActionMenu: () -> Void
    var onCachedPreviewFrame: (Double) -> UIImage?
    var onRequestPreviewFrame: (Double) async -> UIImage?
    var onRetryResolve: () -> Void
    var onToggleLike: () -> Void
    var onOpenComments: () -> Void
    var onOpenSeriesPlaylist: () -> Void
    var onSelectEdition: (String) -> Void
    var onOpenSubtitleSettings: () -> Void
    var onToggleLiveSTTQuick: () -> Void
    var onToggleVault: () -> Void
    var onDownload: () -> Void
    var onShare: () -> Void
    var onCommitSeek: (Double) -> Void

    private var item: CatalogItem { snapshot.entry.item }

    var body: some View {
        let leadPad = max(snapshot.insets.leading, snapshot.isLandscape ? 28 : 16)
        let trailPad = max(snapshot.insets.trailing, snapshot.isLandscape ? 28 : 12)
        let accent = Color(hex: snapshot.accentHex)

        ZStack {
            staticPoster

            if snapshot.isCurrent && snapshot.playableNow {
                ShortsActiveVideoHost(
                    pool: pool,
                    videoGravity: snapshot.isLandscape ? .resizeAspect : .resizeAspectFill
                )
                .id(snapshot.entry.id)
            } else if !snapshot.isCurrent {
                ShortsWarmPreviewHost(
                    pool: pool,
                    entryID: snapshot.entry.id,
                    videoGravity: snapshot.isLandscape ? .resizeAspect : .resizeAspectFill
                )
            }

            // Crisp cinema vignette (zero GPU backdrop blur cost!)
            LinearGradient(
                colors: [
                    .black.opacity(snapshot.cleanMode ? 0.0 : 0.34),
                    .clear,
                    .clear,
                    .black.opacity(snapshot.cleanMode ? 0.0 : 0.78)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            // Native UIKit gesture layer strictly underneath buttons/rails (zero scroll interference!):
            //   - Single tap: Play / Pause
            //   - Double tap: Heart burst
            //   - 2-finger pinch-out: Enter Clear Mode (hide all menus) / pinch-in: Restore UI
            //   - Long press outer <22% / >78%: Hold-to-2x speed
            //   - Long press center 22%...78%: TikTok Action Menu (Subtitles, AI Translate, OCR, TTS, Speed, PiP...)
            if snapshot.isCurrent {
                ShortsLongPressOverlay(
                    cleanMode: snapshot.cleanMode,
                    onTap: onTapVideo,
                    onCenterLongPress: onCenterLongPress,
                    onHold2xChanged: onHold2xChanged,
                    onSetCleanMode: onSetCleanMode
                )
            }

            if snapshot.isCurrent {
                ForEach(heartBursts) { burst in
                    ShortsHeartBurstView(burst: burst, reduceMotion: reduceMotion)
                }
                .allowsHitTesting(false)
            }

            // Center Resolving / Retry / Pause / Buffering State
            if snapshot.isCurrent, case .resolving = snapshot.resState {
                ShortsResolvingBadge(entryID: snapshot.entry.id)
            } else if snapshot.isCurrent, case .failed(let msg) = snapshot.resState, !snapshot.playableNow {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(.orange)
                    Text(msg)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    Button {
                        HapticTap.light()
                        VaxJSRuntime.shared.clearScriptCache()
                        VaxUpstreamEngine.clearDeadHosts()
                        onRetryResolve()
                    } label: {
                        Label("Thử lại", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .frame(maxWidth: 260)
                .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
            } else if snapshot.isCurrent && snapshot.pausedIndicator {
                Image(systemName: "play.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .offset(x: 2)
                    .padding(22)
                    .background(Color.black.opacity(0.45), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.5))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.84).combined(with: .opacity))
                    .allowsHitTesting(false)
            } else if snapshot.isCurrent && snapshot.playableNow {
                ShortsBufferingBadge(clock: clock, activeID: snapshot.entry.id)
            }

            // Isolated Live Subtitle / AI Translate / Hardsub OCR / Live STT Banner Overlay
            if snapshot.isCurrent {
                ShortsSubtitleOverlayView(
                    clock: clock,
                    cues: cues,
                    translator: subtitleTranslator,
                    displayMode: subtitleDisplayMode,
                    fontSize: cueFontSize,
                    verticalOffsetPercent: cueVerticalOffsetPercent,
                    timeOffsetSeconds: cueTimeOffsetSeconds,
                    liveSTT: liveSTT,
                    hardsubOCR: hardsubOCR,
                    screenHeight: snapshot.size.height,
                    bottomReserved: snapshot.cleanMode ? max(snapshot.insets.bottom + 24, 40) : (snapshot.showBottomPlaylistBar ? 196 : 148)
                )
                .allowsHitTesting(false)
            }

            // Bottom Metadata + Right Action Rail + Scrub Bar + Episode Playlist Bar
            if !snapshot.cleanMode {
                VStack(spacing: 0) {
                    Spacer()

                    ShortsScrubDimContainer(clock: clock, reduceMotion: reduceMotion) {
                        HStack(alignment: .bottom, spacing: 14) {
                            bottomInfoBlock(accent: accent)
                            rightActionRail(accent: accent)
                        }
                        .padding(.leading, leadPad)
                        .padding(.trailing, trailPad)
                        .padding(.bottom, snapshot.isLandscape ? 4 : 6)
                    }

                    ShortsBottomScrubBar(
                        clock: clock,
                        isCurrent: snapshot.isCurrent,
                        itemDuration: item.duration ?? 0,
                        savedFraction: snapshot.savedFraction,
                        width: snapshot.size.width,
                        safeBottom: snapshot.showBottomPlaylistBar ? 0 : snapshot.insets.bottom,
                        isLandscape: snapshot.isLandscape,
                        fallbackPosterURL: item.coverURL,
                        reduceMotion: reduceMotion,
                        onCachedPreviewFrame: onCachedPreviewFrame,
                        onRequestPreviewFrame: onRequestPreviewFrame,
                        onCommitSeek: onCommitSeek
                    )

                    if snapshot.showBottomPlaylistBar {
                        bottomEpisodePlaylistBar(accent: accent, leadPad: leadPad, trailPad: trailPad)
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(width: snapshot.size.width, height: snapshot.size.height)
        .clipped()
    }

    private var staticPoster: some View {
        ZStack {
            LinearGradient(
                colors: ArtworkColorExtractor.deterministicPalette(for: item.title),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if item.coverURL != nil {
                if snapshot.isLandscape {
                    CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                        .aspectRatio(9.0 / 16.0, contentMode: .fit)
                } else {
                    CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                }
            }
            if !snapshot.playableNow && !snapshot.isResolvable && snapshot.resState == nil {
                VStack(spacing: 10) {
                    Image(systemName: "play.slash")
                        .font(.system(size: 40, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(0.84))
                    Text("Chưa có luồng phát cho video này")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.50), in: Capsule())
                }
            }
        }
    }

    private func bottomInfoBlock(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if snapshot.availableEditions.count > 1 {
                Menu {
                    ForEach(snapshot.availableEditions, id: \.self) { ed in
                        Button {
                            HapticTap.selection()
                            onSelectEdition(ed)
                        } label: {
                            if ed == snapshot.activeEdition {
                                Label(ed, systemImage: "checkmark")
                            } else {
                                Text(ed)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "captions.bubble.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accent)
                        Text(snapshot.activeEdition ?? snapshot.availableEditions[0])
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.46), in: Capsule())
                    .overlay(Capsule().strokeBorder(accent.opacity(0.55), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }

            if !snapshot.showBottomPlaylistBar && snapshot.episodesCount > 1 {
                Button {
                    HapticTap.light()
                    onOpenSeriesPlaylist()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.stack.badge.play")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(accent)
                        Text("Trọn bộ: \(snapshot.seriesTitle)")
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                        Text("· Tập \(snapshot.epNumber)/\(snapshot.totalEps)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white.opacity(0.82))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.38), in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }

            if let creator = item.artist, !creator.isEmpty {
                HStack(spacing: 6) {
                    Text(creator)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                        .lineLimit(1)
                    if let badge = snapshot.sourceBadge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.38), in: Capsule())
                    }
                }
            }

            Text(item.title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white.opacity(0.96))
                .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                .lineLimit(2)

            if !item.subtitle.isEmpty && !snapshot.isLandscape {
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.80))
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: snapshot.isLandscape ? 360 : .infinity, alignment: .leading)
    }

    // Decluttered 5-Action Rail: Like, Subtitles, Clear Mode (1-Tap), Share, More (opens Action Menu with Comments/Save/Download/Speed/Playlist)
    private func rightActionRail(accent: Color) -> some View {
        VStack(spacing: snapshot.isLandscape ? 10 : 14) {
            ShortsRailButton(
                symbol: snapshot.isLiked ? "heart.fill" : "heart",
                tint: snapshot.isLiked ? Color(hex: "#FF3B6B") : .white,
                tooltip: "Thích",
                badge: snapshot.likeCount > 0 ? "\(snapshot.likeCount)" : nil,
                compact: snapshot.isLandscape,
                action: onToggleLike
            )

            ShortsRailButton(
                symbol: "captions.bubble",
                tint: snapshot.hasActiveSubtitles ? accent : .white,
                tooltip: "Phụ đề & Dịch thuật",
                badge: snapshot.hasActiveSubtitles ? "ON" : nil,
                compact: snapshot.isLandscape,
                action: onOpenSubtitleSettings
            )

            ShortsRailButton(
                symbol: "ear.and.waveform",
                tint: liveSTT.isRunning ? accent : .white,
                tooltip: liveSTT.isRunning ? "Tắt AI nghe thoại" : "AI nghe thoại thành phụ đề",
                badge: liveSTT.isRunning ? "AI" : nil,
                compact: snapshot.isLandscape,
                action: onToggleLiveSTTQuick
            )

            ShortsRailButton(
                symbol: "eye.slash",
                tint: .white,
                tooltip: "Ẩn menu (Chế độ sạch)",
                badge: nil,
                compact: snapshot.isLandscape,
                action: { onSetCleanMode(true) }
            )

            if !snapshot.isLandscape {
                ShortsRailButton(
                    symbol: "arrowshape.turn.up.right.fill",
                    tint: .white,
                    tooltip: "Chia sẻ",
                    badge: nil,
                    compact: false,
                    action: onShare
                )
            }

            ShortsRailButton(
                symbol: "ellipsis",
                tint: .white,
                tooltip: "Thêm tuỳ chọn",
                badge: nil,
                compact: snapshot.isLandscape,
                action: onOpenActionMenu
            )
        }
    }

    private func bottomEpisodePlaylistBar(accent: Color, leadPad: CGFloat, trailPad: CGFloat) -> some View {
        ShortsScrubDimContainer(clock: clock, reduceMotion: reduceMotion, dimmedOpacity: 0.0) {
            Button {
                HapticTap.light()
                onOpenSeriesPlaylist()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.stack.badge.play.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(accent)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Danh sách tập · \(snapshot.seriesTitle)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if snapshot.isResolvingDetail {
                            Text("Đang tải danh sách tập…")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.72))
                        } else if snapshot.totalEps > 1 {
                            Text("Tập \(snapshot.epNumber)/\(snapshot.totalEps)\(snapshot.activeEdition.map { " · \($0)" } ?? "")")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(1)
                        } else if snapshot.availableEditions.count > 1, let ed = snapshot.activeEdition {
                            Text("Bản \(ed) · \(snapshot.availableEditions.count) bản phát")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(1)
                        } else {
                            Text("Playlist")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.74))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    if snapshot.totalEps > 1 {
                        Text("\(snapshot.epNumber)/\(snapshot.totalEps)")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(accent, in: Capsule())
                    }

                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.84))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(minHeight: 44)
                .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.20), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .padding(.leading, leadPad)
            .padding(.trailing, trailPad)
            .padding(.top, 2)
            .padding(.bottom, max(snapshot.insets.bottom, 10))
        }
    }
}

// MARK: - Native UIKit Long-Press, Tap & 2-Finger Pinch Clear-Mode Overlay (Zero Scroll Interference)

private struct ShortsLongPressOverlay: UIViewRepresentable {
    var cleanMode: Bool
    var onTap: (CGPoint) -> Void
    var onCenterLongPress: () -> Void
    var onHold2xChanged: (Bool) -> Void
    var onSetCleanMode: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            cleanMode: cleanMode,
            onTap: onTap,
            onCenterLongPress: onCenterLongPress,
            onHold2xChanged: onHold2xChanged,
            onSetCleanMode: onSetCleanMode
        )
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)

        let lp = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        lp.minimumPressDuration = 0.34
        lp.allowableMovement = 12
        lp.cancelsTouchesInView = false
        lp.delegate = context.coordinator
        view.addGestureRecognizer(lp)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.cancelsTouchesInView = false
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.cleanMode = cleanMode
        context.coordinator.onTap = onTap
        context.coordinator.onCenterLongPress = onCenterLongPress
        context.coordinator.onHold2xChanged = onHold2xChanged
        context.coordinator.onSetCleanMode = onSetCleanMode
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var cleanMode: Bool
        var onTap: (CGPoint) -> Void
        var onCenterLongPress: () -> Void
        var onHold2xChanged: (Bool) -> Void
        var onSetCleanMode: (Bool) -> Void
        private var activeHold2x = false
        private var isPinching = false
        private var pinchTriggered = false
        private var lastPinchEndedAt: Date = .distantPast

        init(
            cleanMode: Bool,
            onTap: @escaping (CGPoint) -> Void,
            onCenterLongPress: @escaping () -> Void,
            onHold2xChanged: @escaping (Bool) -> Void,
            onSetCleanMode: @escaping (Bool) -> Void
        ) {
            self.cleanMode = cleanMode
            self.onTap = onTap
            self.onCenterLongPress = onCenterLongPress
            self.onHold2xChanged = onHold2xChanged
            self.onSetCleanMode = onSetCleanMode
        }

        @objc func handlePinch(_ gr: UIPinchGestureRecognizer) {
            switch gr.state {
            case .began:
                isPinching = true
                pinchTriggered = false
                if activeHold2x {
                    activeHold2x = false
                    onHold2xChanged(false)
                }
            case .changed:
                guard !pinchTriggered else { return }
                if !cleanMode && gr.scale >= 1.15 {
                    pinchTriggered = true
                    onSetCleanMode(true)
                } else if cleanMode && gr.scale <= 0.86 {
                    pinchTriggered = true
                    onSetCleanMode(false)
                }
            case .ended, .cancelled, .failed:
                isPinching = false
                pinchTriggered = false
                lastPinchEndedAt = Date()
            default:
                break
            }
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, let v = gr.view else { return }
            if isPinching || Date().timeIntervalSince(lastPinchEndedAt) < 0.28 { return }
            onTap(gr.location(in: v))
        }

        @objc func handleLongPress(_ gr: UILongPressGestureRecognizer) {
            guard let v = gr.view else { return }
            if isPinching || Date().timeIntervalSince(lastPinchEndedAt) < 0.28 {
                if activeHold2x {
                    activeHold2x = false
                    onHold2xChanged(false)
                }
                return
            }
            switch gr.state {
            case .began:
                let loc = gr.location(in: v)
                let width = max(v.bounds.width, 1)
                let ratio = loc.x / width
                if ratio < 0.22 || ratio > 0.78 {
                    activeHold2x = true
                    onHold2xChanged(true)
                } else {
                    activeHold2x = false
                    onCenterLongPress()
                }
            case .ended, .cancelled, .failed:
                if activeHold2x {
                    activeHold2x = false
                    onHold2xChanged(false)
                }
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // 2-finger pinch takes clean priority over paging pan, tap, and hold-2x!
            if gestureRecognizer is UIPinchGestureRecognizer || otherGestureRecognizer is UIPinchGestureRecognizer {
                return false
            }
            // Allow SwiftUI ScrollView vertical pan to win immediately when dragging vertically!
            return otherGestureRecognizer is UIPanGestureRecognizer
        }
    }
}

// MARK: - TikTok Long-Press Action Menu Sheet

private struct ShortsActionMenuSheet: View {
    @EnvironmentObject private var app: AppModel
    var entry: ShortFeedEntry?
    var sourceName: String
    var playbackRate: Float
    var autoScrollNext: Bool
    var cleanMode: Bool
    var isPiPActive: Bool
    var isSaved: Bool
    var hasActiveSubtitles: Bool
    var isDiscovering: Bool
    var canRandomize: Bool
    var availableEditions: [String]
    var activeEdition: String?
    var accentHex: String

    var onAudioBoostChanged: (Double, Double) -> Void
    var onSelectRate: (Float) -> Void
    var onSelectEdition: (String) -> Void
    var onOpenSubtitles: () -> Void
    var onTogglePiP: () -> Void
    var onOpenPlaylist: () -> Void
    var onToggleAutoScroll: () -> Void
    var onToggleCleanMode: () -> Void
    var onOpenComments: () -> Void
    var onToggleVault: () -> Void
    var onDownload: () -> Void
    var onRandomizeFeed: () -> Void
    var onDismiss: () -> Void

    private let rates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    var body: some View {
        let accent = Color(hex: accentHex)
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let entry {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.item.title)
                                .font(.headline)
                                .foregroundStyle(.white)
                                .lineLimit(2)
                            Text(sourceName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                        }
                    }

                    if availableEditions.count > 1 {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Bản phát (Thuyết minh / Vietsub)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.75))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(availableEditions, id: \.self) { ed in
                                        let selected = ed == activeEdition
                                        Button {
                                            HapticTap.selection()
                                            onSelectEdition(ed)
                                        } label: {
                                            HStack(spacing: 5) {
                                                if selected {
                                                    Image(systemName: "checkmark")
                                                        .font(.caption2.weight(.bold))
                                                }
                                                Text(ed)
                                                    .font(.caption.weight(.bold))
                                            }
                                            .foregroundStyle(selected ? .black : .white)
                                            .padding(.horizontal, 14)
                                            .frame(minHeight: 36)
                                            .background(selected ? accent : Color.white.opacity(0.10), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    // Primary Cinema-Parity Subtitle, Translation & Dubbing Entry
                    Button {
                        HapticTap.selection()
                        onOpenSubtitles()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "captions.bubble.fill")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.black)
                                .frame(width: 40, height: 40)
                                .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Phụ đề, Dịch thuật & Thuyết minh")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                            if hasActiveSubtitles {
                                Text("ĐANG BẬT")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(accent, in: Capsule())
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    // Audio Amplifier (Preamp & Volume Boost up to 300%)
                    MeineAudioAmplifierCard(
                        preampDB: Binding(
                            get: { app.shortsPreampDB },
                            set: { app.shortsPreampDB = min(max($0, -12.0), 12.0) }
                        ),
                        volumeBoost: Binding(
                            get: { app.shortsVolumeBoost },
                            set: { app.shortsVolumeBoost = min(max($0, 1.0), 3.0) }
                        ),
                        accent: accent,
                        darkGlassStyle: true,
                        onChanged: {
                            onAudioBoostChanged(app.shortsVolumeBoost, app.shortsPreampDB)
                        },
                        onCommit: {
                            app.persistSoon()
                        }
                    )

                    // Playback Speed Selector
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tốc độ phát")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        HStack(spacing: 8) {
                            ForEach(rates, id: \.self) { rate in
                                let selected = abs(playbackRate - rate) < 0.02
                                Button {
                                    onSelectRate(rate)
                                } label: {
                                    Text(rate == 1.0 ? "1x" : String(format: "%gx", rate))
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(selected ? .black : .white)
                                        .frame(maxWidth: .infinity, minHeight: 36)
                                        .background(selected ? accent : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Action Grid
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        if AVPictureInPictureController.isPictureInPictureSupported() {
                            actionTile(
                                icon: isPiPActive ? "pip.exit" : "pip.enter",
                                title: isPiPActive ? "Tắt cửa sổ PiP" : "Xem nổi (PiP)",
                                active: isPiPActive,
                                accent: accent,
                                action: onTogglePiP
                            )
                        }
                        actionTile(
                            icon: "rectangle.stack.badge.play.fill",
                            title: "Danh sách tập",
                            active: false,
                            accent: accent,
                            action: onOpenPlaylist
                        )
                        actionTile(
                            icon: autoScrollNext ? "arrow.down.to.line.circle.fill" : "arrow.down.to.line.circle",
                            title: autoScrollNext ? "Tự lướt: Bật" : "Tự lướt: Tắt",
                            active: autoScrollNext,
                            accent: accent,
                            action: onToggleAutoScroll
                        )
                        actionTile(
                            icon: cleanMode ? "eye.fill" : "eye.slash",
                            title: cleanMode ? "Hiện giao diện" : "Chế độ sạch",
                            active: cleanMode,
                            accent: accent,
                            action: onToggleCleanMode
                        )
                        actionTile(
                            icon: "bubble.right.fill",
                            title: "Bình luận",
                            active: false,
                            accent: accent,
                            action: onOpenComments
                        )
                        actionTile(
                            icon: isSaved ? "bookmark.fill" : "bookmark",
                            title: isSaved ? "Đã lưu Thư viện" : "Lưu vào Thư viện",
                            active: isSaved,
                            accent: accent,
                            action: onToggleVault
                        )
                        actionTile(
                            icon: "arrow.down.circle",
                            title: "Tải offline",
                            active: false,
                            accent: accent,
                            action: onDownload
                        )
                    }

                    if canRandomize {
                        Button {
                            HapticTap.medium()
                            onRandomizeFeed()
                        } label: {
                            HStack(spacing: 8) {
                                if isDiscovering {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "shuffle")
                                }
                                Text("Phát ngẫu nhiên")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .background(Color(hex: "#0D1117").ignoresSafeArea())
            .navigationTitle("Tuỳ chọn video ngắn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng", action: onDismiss)
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    private func actionTile(icon: String, title: String, active: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.light()
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(active ? accent : .white)
                    .frame(width: 22)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(active ? accent.opacity(0.18) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(active ? accent.opacity(0.55) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Movie-Parity Shorts Subtitle, AI Translation, Live STT, Hardsub OCR & TTS Sheet

private struct ShortsSubtitleSettingsSheet: View {
    var entry: ShortFeedEntry?
    @Binding var cues: [SubtitleCue]
    var availableTracks: [VaxSubtitleTrack]
    @Binding var selectedTrackURL: String?
    @Binding var displayMode: SubtitleDisplayMode
    @Binding var fontSize: Double
    @Binding var verticalOffsetPercent: Double
    @Binding var timeOffsetSeconds: Double
    var translator: MovieSubtitleTranslator
    var liveSTT: LiveAudioSubtitleEngine
    var hardsubOCR: CinemaHardsubOCREngine
    var subtitleTTS: SubtitleTTSDriver
    var isLoadedHLS: Bool

    var onSelectSubtitleTrack: (VaxSubtitleTrack) -> Void
    var onStartAITranslate: () -> Void
    var onToggleLiveSTT: (Bool) -> Void
    var onToggleHardsubOCR: (Bool) -> Void
    var onToggleTTS: (Bool) -> Void
    var onSyncTranslator: () -> Void
    var onDismiss: () -> Void

    @EnvironmentObject private var app: AppModel
    @State private var pasteSRTText = ""
    @State private var showPasteBox = false

    var body: some View {
        let accent = Color(hex: app.theme.darkFilledAccentHex)
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    trackAndAISection(accent: accent)
                    hardsubOCRSection(accent: accent)
                    liveSTTSection(accent: accent)
                    ttsDubbingSection(accent: accent)
                    appearanceSection(accent: accent)
                }
                .padding(20)
            }
            .background(Color(hex: "#0D1117").ignoresSafeArea())
            .navigationTitle("Phụ đề & Dịch thuật")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong", action: onDismiss)
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    private func trackAndAISection(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Phụ đề & Dịch AI", systemImage: "captions.bubble.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)

            if !availableTracks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(availableTracks, id: \.url) { track in
                            let sel = selectedTrackURL == track.url
                            Button {
                                HapticTap.selection()
                                onSelectSubtitleTrack(track)
                            } label: {
                                Text(track.label.isEmpty ? track.lang.uppercased() : track.label)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(sel ? .black : .white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(sel ? accent : Color.white.opacity(0.10), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    HapticTap.medium()
                    if translator.isTranslating {
                        translator.pause()
                    } else {
                        onStartAITranslate()
                    }
                } label: {
                    Label(
                        translator.isTranslating
                            ? "Dừng dịch (\(translator.translatedCount)/\(max(1, translator.totalCueCount)))"
                            : (translator.translatedCount > 0 ? "Dịch tiếp AI (\(translator.translatedCount)/\(cues.count))" : "Dịch phụ đề bằng AI"),
                        systemImage: translator.isTranslating ? "stop.circle.fill" : "sparkles"
                    )
                }
                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                .disabled(cues.isEmpty)

                Button {
                    showPasteBox.toggle()
                } label: {
                    Label("Dán SRT", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true, fill: Color.white.opacity(0.10), ink: .white))
            }

            if let msg = translator.statusMessage ?? translator.lastError {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(translator.lastError != nil ? .orange : .white.opacity(0.75))
            }

            if showPasteBox {
                VStack(spacing: 8) {
                    TextEditor(text: $pasteSRTText)
                        .frame(height: 88)
                        .compatScrollContentBackground(.hidden)
                        .padding(8)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(.white)
                    Button("Nạp phụ đề vừa dán") {
                        let parsed = SubtitleParser.parse(pasteSRTText)
                        if !parsed.isEmpty {
                            cues = parsed
                            onSyncTranslator()
                            showPasteBox = false
                            pasteSRTText = ""
                            app.showHUD("Đã nạp \(parsed.count) câu phụ đề")
                        }
                    }
                    .buttonStyle(MeineButtonStyle(.primary, compact: true))
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func hardsubOCRSection(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { hardsubOCR.isLiveRunning },
                set: { onToggleHardsubOCR($0) }
            )) {
                Label("Dịch Hardsub bằng OCR", systemImage: "text.viewfinder")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
            }
            .tint(accent)

            HStack(spacing: 8) {
                Picker("Vùng quét", selection: Binding(
                    get: { hardsubOCR.cropZone },
                    set: { hardsubOCR.cropZone = $0 }
                )) {
                    ForEach(HardsubCropZone.allCases) { zone in
                        Text(zone.title).tag(zone)
                    }
                }
                .pickerStyle(.menu)

                Picker("Ngôn ngữ", selection: Binding(
                    get: { hardsubOCR.sourceLanguage },
                    set: { hardsubOCR.sourceLanguage = $0 }
                )) {
                    ForEach(HardsubSourceLanguage.allCases) { lang in
                        Text(lang.title).tag(lang)
                    }
                }
                .pickerStyle(.menu)
            }
            .font(.caption)

            Toggle("Tự động dịch sang Tiếng Việt", isOn: Binding(
                get: { hardsubOCR.liveAITranslate },
                set: { hardsubOCR.liveAITranslate = $0 }
            ))
            .font(.caption)
            .tint(accent)

            if let msg = hardsubOCR.statusMessage {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func liveSTTSection(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { liveSTT.isRunning },
                set: { onToggleLiveSTT($0) }
            )) {
                Label("Phụ đề trực tiếp từ Âm thanh (AI)", systemImage: "ear.and.waveform")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
            }
            .tint(accent)

            HStack(spacing: 8) {
                Picker("Nhận diện", selection: Binding(
                    get: { liveSTT.recognitionEngine },
                    set: {
                        liveSTT.recognitionEngine = $0
                        if liveSTT.isRunning { onToggleLiveSTT(true) }
                    }
                )) {
                    ForEach(LiveSTTRecognitionEngine.allCases) { eng in
                        Text(eng.title).tag(eng)
                    }
                }
                .pickerStyle(.menu)
                .font(.caption)

                Picker("Giọng gốc", selection: Binding(
                    get: { liveSTT.language },
                    set: {
                        liveSTT.language = $0
                        app.cinemaDefaults.liveSTTLanguageRaw = $0.rawValue
                        app.persistSoon()
                        if liveSTT.isRunning { onToggleLiveSTT(true) }
                    }
                )) {
                    ForEach(LiveSTTLanguage.allCases) { lang in
                        Text(lang.title).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .font(.caption)

                Spacer()
                if isLoadedHLS {
                    Text("HLS · Tách luồng AI")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                }
            }

            Toggle("Tự dịch sang Tiếng Việt", isOn: Binding(
                get: { liveSTT.autoTranslateToVietnamese },
                set: {
                    liveSTT.autoTranslateToVietnamese = $0
                    app.cinemaDefaults.liveSTTAutoTranslate = $0
                    app.persistSoon()
                }
            ))
            .font(.caption)
            .tint(accent)

            if let msg = liveSTT.statusMessage {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
            }

            // On-device SenseVoice STT & Silero VAD quick status / 1-tap download badges
            let sttMgr = LocalAIModelManager.shared
            let hasSense = sttMgr.installedPackIDs.contains("sensevoice-stt-int8")
            let hasVAD = sttMgr.installedPackIDs.contains("silero-vad-onnx")
            HStack(spacing: 8) {
                if hasSense {
                    Label("SenseVoice AI", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.green.opacity(0.14), in: Capsule())
                } else if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "sensevoice-stt-int8" }) {
                    Button {
                        sttMgr.downloadPack(pack)
                    } label: {
                        Label(
                            sttMgr.activeDownloads[pack.id] != nil ? "Đang tải SenseVoice…" : "Tải SenseVoice Offline",
                            systemImage: "arrow.down.circle"
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(accent.opacity(0.28), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if hasVAD {
                    Label("Silero VAD", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.green.opacity(0.14), in: Capsule())
                } else if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "silero-vad-onnx" }) {
                    Button {
                        sttMgr.downloadPack(pack)
                    } label: {
                        Label(
                            sttMgr.activeDownloads[pack.id] != nil ? "Đang tải VAD…" : "Tải Silero VAD (2.2 MB)",
                            systemImage: "waveform.badge.magnifyingglass"
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func installedLocalAIVoicePresets(for activeTTS: AIProviderInstance) -> [AIVoicePreset] {
        let localMgr = LocalAIModelManager.shared
        var meineInstalled: [AIVoicePreset] = []
        for pack in localMgr.allAvailableVoicePacks {
            if localMgr.installedVoicePackIDs.contains(pack.id) || LocalAIModelManager.isVoicePackInstalledOnDisk(pack.id) {
                let token = LocalAIModelCatalog.meineVoiceToken(for: pack.id)
                meineInstalled.append(AIVoicePreset(id: token, name: "\(pack.displayName) (Giọng Meine)", subtitle: "Giọng Meine · Offline"))
            }
        }
        var ttsvnInstalled: [AIVoicePreset] = []
        for v in LocalAIModelCatalog.ttsvnVoices {
            if localMgr.installedTTSVNVoiceIDs.contains(v.id) || LocalAIModelManager.isTTSVNVoiceInstalledOnDisk(v.id) {
                ttsvnInstalled.append(AIVoicePreset(id: v.id, name: v.displayName, subtitle: "TTSVN · Offline"))
            }
        }
        var vieNeuInstalled: [AIVoicePreset] = []
        if localMgr.installedPackIDs.contains("vieneu-tts-v3-nano") {
            for name in LocalAIModelCatalog.vieNeuNanoVoices {
                vieNeuInstalled.append(AIVoicePreset(id: name, name: "\(name) (VieNeu v3)", subtitle: "VieNeu v3 Nano · Offline"))
            }
        }
        var studio5Installed: [AIVoicePreset] = []
        if localMgr.installedPackIDs.contains("piper-vi-studio-5") {
            for v in LocalAIModelCatalog.studio5Voices {
                let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                studio5Installed.append(AIVoicePreset(id: "studio:\(v.id)", name: "\(shortName) (Studio 5)", subtitle: "Studio 5 · 257h Offline"))
            }
        }
        var korvaInstalled: [AIVoicePreset] = []
        if localMgr.installedPackIDs.contains("korva-tts-onnx") {
            for v in LocalAIModelCatalog.korvaVoices where localMgr.installedKorvaVoiceIDs.contains(v.id) || LocalAIModelManager.isKorvaVoiceInstalledOnDisk(v.id) {
                let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                korvaInstalled.append(AIVoicePreset(id: "korva:\(v.id)", name: "\(shortName) (KorvaTTS)", subtitle: "KorvaTTS 44.1kHz · Offline"))
            }
        }
        let lowerModel = activeTTS.selectedSpeechModel.lowercased()
        if activeTTS.id == AppModel.builtInLocalMeineVoicesProviderID || lowerModel.contains("meine") {
            return meineInstalled + studio5Installed + korvaInstalled + vieNeuInstalled + ttsvnInstalled
        }
        if activeTTS.id == AppModel.builtInLocalStudio5ProviderID || lowerModel.contains("studio5") {
            return studio5Installed + meineInstalled + korvaInstalled + vieNeuInstalled + ttsvnInstalled
        }
        if activeTTS.id == AppModel.builtInLocalKorvaProviderID || lowerModel.contains("korva") {
            return korvaInstalled + meineInstalled + studio5Installed + vieNeuInstalled + ttsvnInstalled
        }
        if activeTTS.id == AppModel.builtInLocalVieNeuProviderID || lowerModel.contains("vieneu") {
            return vieNeuInstalled + meineInstalled + studio5Installed + korvaInstalled + ttsvnInstalled
        }
        return ttsvnInstalled + meineInstalled + studio5Installed + korvaInstalled + vieNeuInstalled
    }

    private func sanitizeLocalAIVoiceOverrideIfNeeded(for instance: AIProviderInstance) {
        guard instance.vendor == .localOnDevice else { return }
        let installed = installedLocalAIVoicePresets(for: instance)
        let cur = app.cinemaDefaults.subtitleDubbingAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if installed.isEmpty {
            let userPacks = LocalAIModelManager.shared.userImportedVoicePacks
            let isKnownLocal = LocalAIModelCatalog.canonicalMeineVoicePackID(for: cur, extraPacks: userPacks) != nil
                || LocalAIModelCatalog.canonicalStudio5Voice(for: cur) != nil
                || LocalAIModelCatalog.canonicalKorvaVoiceID(for: cur) != nil
                || LocalAIModelCatalog.canonicalTTSVNVoiceID(for: cur) != nil
                || LocalAIModelCatalog.canonicalVieNeuVoiceName(for: cur) != nil
            if !cur.isEmpty && !isKnownLocal {
                app.cinemaDefaults.subtitleDubbingAIVoiceOverride = ""
                app.persistSoon()
            }
            return
        }
        if cur.isEmpty || !installed.contains(where: { $0.id.caseInsensitiveCompare(cur) == .orderedSame }) {
            let validID = installed[0].id
            app.cinemaDefaults.subtitleDubbingAIVoiceOverride = validID
            LocalAIModelManager.shared.preferredLocalTTSVoice = validID
            app.persistSoon()
        }
    }

    private func ttsDubbingSection(accent: Color) -> some View {
        let localMgr = LocalAIModelManager.shared
        return VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { subtitleTTS.isEnabled },
                set: { onToggleTTS($0) }
            )) {
                Label("Thuyết minh phụ đề (TTS)", systemImage: "person.wave.2.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
            }
            .tint(accent)

            if subtitleTTS.isEnabled {
                Toggle("Dùng giọng AI", isOn: Binding(
                    get: { subtitleTTS.useAI },
                    set: {
                        subtitleTTS.useAI = $0
                        app.cinemaDefaults.subtitleDubbingUseAI = $0
                        UserDefaults.standard.set(!$0, forKey: "meine.tts.userForcedSystem")
                        if $0, let activeTTS = app.activeTTSProviderInstance, activeTTS.vendor == .localOnDevice {
                            sanitizeLocalAIVoiceOverrideIfNeeded(for: activeTTS)
                        }
                        app.persistSoon()
                    }
                ))
                .font(.caption)
                .tint(accent)

                if subtitleTTS.useAI {
                    ttsDubbingAIProviderAndVoicePicker(accent: accent)
                }

                HStack {
                    Text("Tốc độ đọc: \(String(format: "%.1fx", subtitleTTS.baseRate))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                    Slider(value: Binding(
                        get: { subtitleTTS.baseRate },
                        set: { subtitleTTS.baseRate = $0 }
                    ), in: 0.7...1.8, step: 0.1)
                    .tint(accent)
                }

                HStack {
                    Text("Giảm âm gốc: \(Int(subtitleTTS.duckingGain * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                    Slider(value: Binding(
                        get: { Double(subtitleTTS.duckingGain) },
                        set: { subtitleTTS.duckingGain = Float($0) }
                    ), in: 0.0...1.0, step: 0.05)
                    .tint(accent)
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear {
            if let activeTTS = app.activeTTSProviderInstance, activeTTS.vendor == .localOnDevice {
                localMgr.refreshInstalledState()
                sanitizeLocalAIVoiceOverrideIfNeeded(for: activeTTS)
            }
        }
    }

    @ViewBuilder
    private func ttsDubbingAIProviderAndVoicePicker(accent: Color) -> some View {
        let localMgr = LocalAIModelManager.shared
        let ttsProviders = app.ttsCapableAIProviders
        if !ttsProviders.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ttsProviders) { prov in
                        let on = app.activeTTSProviderInstance?.id == prov.id
                        MeineChoiceChip(
                            title: prov.label,
                            systemImage: prov.vendor.symbol,
                            isSelected: on
                        ) {
                            app.selectActiveTTSProvider(prov.id)
                            if prov.vendor == .localOnDevice {
                                localMgr.refreshInstalledState()
                                sanitizeLocalAIVoiceOverrideIfNeeded(for: prov)
                            }
                            subtitleTTS.handleSeek()
                        }
                    }
                }
            }
            if let activeTTS = app.activeTTSProviderInstance {
                if activeTTS.vendor == .localOnDevice {
                    ttsDubbingLocalVoiceSection(activeTTS: activeTTS, ttsProviders: ttsProviders, accent: accent)
                } else {
                    ttsDubbingCloudVoiceSection(activeTTS: activeTTS)
                }
            }
        }
    }

    @ViewBuilder
    private func ttsDubbingLocalVoiceSection(
        activeTTS: AIProviderInstance,
        ttsProviders: [AIProviderInstance],
        accent: Color
    ) -> some View {
        let localMgr = LocalAIModelManager.shared
        let installedPresets = installedLocalAIVoicePresets(for: activeTTS)
        if !installedPresets.isEmpty {
            let curOverride = app.cinemaDefaults.subtitleDubbingAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveVoice: String = {
                if !curOverride.isEmpty,
                   installedPresets.contains(where: { $0.id.caseInsensitiveCompare(curOverride) == .orderedSame }) {
                    return curOverride
                }
                return installedPresets[0].id
            }()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(installedPresets) { p in
                        let sel = effectiveVoice.caseInsensitiveCompare(p.id) == .orderedSame
                        MeineChoiceChip(title: p.name, isSelected: sel) {
                            app.cinemaDefaults.subtitleDubbingAIVoiceOverride = p.id
                            localMgr.preferredLocalTTSVoice = p.id
                            let targetProvID = LocalAIRuntimeEngine.providerID(
                                forLocalVoiceID: p.id,
                                extraPacks: localMgr.userImportedVoicePacks
                            )
                            if activeTTS.id != targetProvID,
                               ttsProviders.contains(where: { $0.id == targetProvID }) {
                                app.selectActiveTTSProvider(targetProvID)
                            }
                            subtitleTTS.handleSeek()
                            app.persistSoon()
                        }
                    }
                }
            }
        } else {
            let dlProgress = localMgr.activeVoiceDownloads["viet_thao"]
            VStack(alignment: .leading, spacing: 6) {
                if let prog = dlProgress {
                    let clamped = min(max(prog, 0.0), 1.0)
                    HStack(spacing: 8) {
                        ProgressView(value: clamped)
                            .tint(accent)
                        Text("\(Int((clamped * 100).rounded()))%")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                    }
                } else {
                    Button {
                        HapticTap.medium()
                        localMgr.preferredLocalTTSVoice = "viet_thao"
                        app.cinemaDefaults.subtitleDubbingAIVoiceOverride = "viet_thao"
                        localMgr.downloadTTSVNVoice(id: "viet_thao")
                        app.persistSoon()
                    } label: {
                        Label("Tải giọng Việt AI Cục bộ (~64 MB)", systemImage: "arrow.down.circle.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(MeineButtonStyle(.primary, compact: true))
                }
                if let err = localMgr.lastErrorByVoice["viet_thao"], !err.isEmpty {
                    Text(err)
                        .font(.caption2)
                        .foregroundStyle(.red.opacity(0.9))
                }
            }
        }
    }

    @ViewBuilder
    private func ttsDubbingCloudVoiceSection(activeTTS: AIProviderInstance) -> some View {
        let presets = AIVoicePreset.presets(forInstance: activeTTS)
        let curOverride = app.cinemaDefaults.subtitleDubbingAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveVoice = curOverride.isEmpty ? activeTTS.ttsVoiceID : curOverride
        if !presets.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(presets) { p in
                        let sel = effectiveVoice.caseInsensitiveCompare(p.id) == .orderedSame
                        MeineChoiceChip(title: p.name, isSelected: sel) {
                            app.cinemaDefaults.subtitleDubbingAIVoiceOverride = p.id
                            subtitleTTS.handleSeek()
                            app.persistSoon()
                        }
                    }
                }
            }
        }
    }

    private func appearanceSection(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Hiển thị & Vị trí phụ đề", systemImage: "textformat.size")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)

            Picker("Chế độ hiển thị", selection: $displayMode) {
                ForEach(SubtitleDisplayMode.allCases) { m in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Cỡ chữ: \(Int(fontSize))pt")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
                Slider(value: $fontSize, in: 13...26, step: 1)
                    .tint(accent)
            }

            HStack {
                Text("Độ cao phụ đề: +\(Int(verticalOffsetPercent))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
                Slider(value: $verticalOffsetPercent, in: 0...35, step: 1)
                    .tint(accent)
            }

            HStack {
                Text("Độ trễ: \(String(format: "%+.1fs", timeOffsetSeconds))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Stepper("", value: $timeOffsetSeconds, in: -5.0...5.0, step: 0.25)
                    .labelsHidden()
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Isolated Live Subtitle Overlay View (Reads Clock Locally)

private struct ShortsSubtitleOverlayView: View {
    var clock: ShortsPlaybackClock
    var cues: [SubtitleCue]
    var translator: MovieSubtitleTranslator
    var displayMode: SubtitleDisplayMode
    var fontSize: Double
    var verticalOffsetPercent: Double
    var timeOffsetSeconds: Double
    var liveSTT: LiveAudioSubtitleEngine
    var hardsubOCR: CinemaHardsubOCREngine
    var screenHeight: CGFloat
    var bottomReserved: CGFloat

    private var activeCaption: (primary: String, secondary: String?)? {
        if !cues.isEmpty {
            let t = clock.seconds + timeOffsetSeconds
            if let cue = binarySearchCue(at: t) {
                return translator.displayLines(for: cue, mode: displayMode)
            }
        }
        if hardsubOCR.isLiveRunning, let cap = hardsubOCR.displayCaption {
            return cap
        }
        if liveSTT.isRunning, let cap = liveSTT.displayCaption {
            return cap
        }
        return nil
    }

    private func binarySearchCue(at t: Double) -> SubtitleCue? {
        var lo = 0
        var hi = cues.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let c = cues[mid]
            if t < c.start {
                hi = mid - 1
            } else if t > c.end {
                lo = mid + 1
            } else {
                return c
            }
        }
        return nil
    }

    var body: some View {
        if let cap = activeCaption {
            VStack {
                Spacer()
                VStack(spacing: 3) {
                    Text(cap.primary)
                        .font(.system(size: fontSize, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    if let sec = cap.secondary, !sec.isEmpty {
                        Text(sec)
                            .font(.system(size: max(11, fontSize - 3), weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 24)
                .padding(.bottom, bottomReserved + screenHeight * CGFloat(verticalOffsetPercent / 100.0))
            }
        } else if liveSTT.isRunning {
            VStack {
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "ear.and.waveform")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.cyan)
                    Text(liveSTT.statusMessage ?? "AI đang nghe thoại…")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.56), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6))
                .padding(.horizontal, 24)
                .padding(.bottom, bottomReserved + screenHeight * CGFloat(verticalOffsetPercent / 100.0))
            }
        }
    }
}

// MARK: - Isolated 120Hz Shorts Playback & Scrub Leaf State

@MainActor
private final class ShortsPlaybackClock: ObservableObject {
    @Published var seconds: Double = 0
    @Published var duration: Double = 0
    @Published var isBuffering: Bool = false
    @Published var isScrubbing: Bool = false
    @Published var scrubPreviewSeconds: Double? = nil
    var lastSaved: Date = .distantPast

    func clearScrub() {
        scrubPreviewSeconds = nil
        if isScrubbing {
            isScrubbing = false
        }
    }
}

private struct ShortsBufferingBadge: View {
    var clock: ShortsPlaybackClock
    var activeID: String
    @State private var showSpinner = false

    var body: some View {
        Group {
            if showSpinner && clock.isBuffering {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.15)
                    .padding(16)
                    .background(Color.black.opacity(0.45), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                    .allowsHitTesting(false)
            }
        }
        .task(id: "\(activeID)|\(clock.isBuffering)") {
            showSpinner = false
            guard clock.isBuffering else { return }
            try? await Task.compatSleep(milliseconds: 280)
            guard !Task.isCancelled, clock.isBuffering else { return }
            showSpinner = true
        }
    }
}

private struct ShortsResolvingBadge: View {
    var entryID: String
    @State private var showSpinner = false

    var body: some View {
        Group {
            if showSpinner {
                VStack(spacing: 10) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .scaleEffect(1.15)
                    Text("Đang tải luồng phim ngắn…")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(Color.black.opacity(0.56), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                .allowsHitTesting(false)
            }
        }
        .task(id: entryID) {
            showSpinner = false
            try? await Task.compatSleep(milliseconds: 280)
            guard !Task.isCancelled else { return }
            showSpinner = true
        }
    }
}

private struct ShortsScrubDimContainer<Content: View>: View {
    var clock: ShortsPlaybackClock
    var reduceMotion: Bool
    var dimmedOpacity: Double = 0.22
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .opacity(clock.isScrubbing ? dimmedOpacity : 1.0)
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: clock.isScrubbing)
    }
}

private struct ShortsBottomScrubBar: View {
    var clock: ShortsPlaybackClock
    var isCurrent: Bool
    var itemDuration: Double
    var savedFraction: Double
    var width: CGFloat
    var safeBottom: CGFloat
    var isLandscape: Bool = false
    var fallbackPosterURL: String? = nil
    var reduceMotion: Bool
    var onCachedPreviewFrame: ((Double) -> UIImage?)? = nil
    var onRequestPreviewFrame: ((Double) async -> UIImage?)? = nil
    var onCommitSeek: (Double) -> Void

    @GestureState private var scrubGestureActive = false
    @State private var previewFrame: UIImage? = nil
    @State private var pendingPreviewSeconds: Double? = nil
    @State private var lastFrameBucket: Int = -1
    @State private var framePumpTask: Task<Void, Never>? = nil

    private var activeScrub: Bool {
        isCurrent && scrubGestureActive && clock.scrubPreviewSeconds != nil
    }

    private func schedulePreviewFrame(for seconds: Double) {
        if let warm = onCachedPreviewFrame?(seconds) {
            previewFrame = warm
        }
        guard let onRequestPreviewFrame else { return }
        let bucket = max(0, Int((seconds / 1.5).rounded()))
        if bucket == lastFrameBucket && previewFrame != nil && framePumpTask == nil { return }
        pendingPreviewSeconds = seconds
        guard framePumpTask == nil else { return }
        framePumpTask = Task { @MainActor in
            defer { framePumpTask = nil }
            var emptyRetries = 0
            while !Task.isCancelled, let target = pendingPreviewSeconds {
                pendingPreviewSeconds = nil
                let targetBucket = max(0, Int((target / 1.5).rounded()))
                if targetBucket == lastFrameBucket && previewFrame != nil { continue }
                if let img = await onRequestPreviewFrame(target), !Task.isCancelled {
                    lastFrameBucket = targetBucket
                    previewFrame = img
                    emptyRetries = 0
                } else if !Task.isCancelled && activeScrub && pendingPreviewSeconds == nil && emptyRetries < 3 {
                    emptyRetries += 1
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    if !Task.isCancelled && activeScrub && pendingPreviewSeconds == nil {
                        pendingPreviewSeconds = target
                    }
                    continue
                }
                if pendingPreviewSeconds != nil {
                    try? await Task.sleep(nanoseconds: 16_000_000)
                }
            }
        }
    }

    var body: some View {
        let total: Double = isCurrent
            ? max(clock.duration > 0 ? clock.duration : (itemDuration > 0 ? itemDuration : 1), 0.01)
            : max(itemDuration > 0 ? itemDuration : 1, 0.01)
        let displayedSec: Double = isCurrent
            ? (activeScrub ? (clock.scrubPreviewSeconds ?? clock.seconds) : clock.seconds)
            : 0
        let fraction = isCurrent
            ? min(1, max(0, displayedSec / total))
            : savedFraction
        let barHeight: CGFloat = activeScrub ? 7 : 3
        let previewW: CGFloat = isLandscape ? 142 : 84
        let previewH: CGFloat = isLandscape ? 80 : 126
        let thumbX: CGFloat = width * CGFloat(fraction)
        let edgeMargin: CGFloat = previewW * 0.5 + 12
        let clampedX: CGFloat = min(max(thumbX, edgeMargin), max(edgeMargin, width - edgeMargin))

        VStack(spacing: 6) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.28))
                    .frame(height: barHeight)
                Capsule()
                    .fill(.white)
                    .frame(width: max(barHeight, thumbX), height: barHeight)
                if activeScrub {
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.45), radius: 4)
                        .offset(x: min(max(0, thumbX - 7), max(0, width - 14)))
                }
            }
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: activeScrub)
            .frame(height: 44, alignment: .bottom)
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) {
                if activeScrub {
                    VStack(spacing: 5) {
                        ZStack {
                            Color.black.opacity(0.86)
                            if let img = previewFrame {
                                Image(uiImage: img)
                                    .resizable()
                                    .interpolation(.medium)
                                    .scaledToFill()
                            } else if let poster = fallbackPosterURL, !poster.isEmpty {
                                CachedCoverImage(urlString: poster, fallbackSymbol: "film")
                                    .opacity(0.80)
                            } else {
                                Image(systemName: "film")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                        }
                        .frame(width: previewW, height: previewH)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                        )
                        .compositingGroup()
                        .shadow(color: .black.opacity(0.55), radius: 10, y: 4)

                        HStack(spacing: 4) {
                            Text(TimeCodes.format(displayedSec))
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(.white)
                            Text("/ \(TimeCodes.format(total))")
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(.white.opacity(0.74))
                        }
                        .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                    }
                    .fixedSize()
                    .offset(x: clampedX - previewW * 0.5, y: -(previewH + 22))
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
                    .allowsHitTesting(false)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 6)
                    .updating($scrubGestureActive) { value, state, _ in
                        if abs(value.translation.width) >= abs(value.translation.height) {
                            state = true
                        }
                    }
                    .onChanged { value in
                        guard isCurrent,
                              abs(value.translation.width) >= abs(value.translation.height) else { return }
                        let ratio = min(max(Double(value.location.x / max(width, 1)), 0), 1)
                        let sec = ratio * total
                        clock.scrubPreviewSeconds = sec
                        schedulePreviewFrame(for: sec)
                        if !clock.isScrubbing {
                            clock.isScrubbing = true
                        }
                    }
                    .onEnded { value in
                        pendingPreviewSeconds = nil
                        framePumpTask?.cancel()
                        framePumpTask = nil
                        guard isCurrent, clock.scrubPreviewSeconds != nil else {
                            clock.clearScrub()
                            return
                        }
                        let ratio = min(max(Double(value.location.x / max(width, 1)), 0), 1)
                        let target = ratio * total
                        clock.seconds = target
                        clock.clearScrub()
                        onCommitSeek(target)
                    }
            )
            Color.clear.frame(height: max(safeBottom, 6))
        }
        .compatOnChange(of: isCurrent) { _, nowCurrent in
            if !nowCurrent {
                pendingPreviewSeconds = nil
                framePumpTask?.cancel()
                framePumpTask = nil
                previewFrame = nil
                lastFrameBucket = -1
            }
        }
        .compatOnChange(of: scrubGestureActive) { _, active in
            if !active && isCurrent {
                pendingPreviewSeconds = nil
                framePumpTask?.cancel()
                framePumpTask = nil
                clock.clearScrub()
            }
        }
        .onDisappear {
            pendingPreviewSeconds = nil
            framePumpTask?.cancel()
            framePumpTask = nil
        }
        .accessibilityLabel("Thanh tiến trình video ngắn")
    }
}

// MARK: - Double-Tap Heart Burst Particle

private struct ShortsHeartBurst: Identifiable {
    let id = UUID()
    let location: CGPoint
    let angle: Double
}

private struct ShortsHeartBurstView: View {
    var burst: ShortsHeartBurst
    var reduceMotion: Bool
    @State private var popped = false
    @State private var faded = false

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 76, weight: .bold))
            .foregroundStyle(
                LinearGradient(
                    colors: [Color(hex: "#FF5C8D"), Color(hex: "#FF2D55")],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .rotationEffect(.degrees(burst.angle))
            .opacity(faded ? 0.0 : (popped ? 0.96 : 0.0))
            .position(burst.location)
            .onAppear {
                popped = true
                Task {
                    try? await Task.sleep(nanoseconds: 340_000_000)
                    faded = true
                }
            }
    }
}

// MARK: - Spinning Mini Audio Disc

private struct ShortsSpinningDisc: View {
    var coverURL: String?
    var spinning: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [Color(hex: "#1A1D24"), Color(hex: "#3A3F4B"), Color(hex: "#15181E"), Color(hex: "#3A3F4B"), Color(hex: "#1A1D24")],
                        center: .center
                    )
                )
                .frame(width: 42, height: 42)
            ZStack {
                Circle()
                    .fill(Color(hex: "#FF3B6B").opacity(0.85))
                Image(systemName: "music.note")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                if coverURL != nil {
                    CachedCoverImage(urlString: coverURL, fallbackSymbol: "")
                }
            }
            .frame(width: 24, height: 24)
            .clipShape(Circle())
            Circle()
                .fill(.black)
                .frame(width: 6, height: 6)
        }
        .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 5, y: 2)
    }
}

private struct ShortsRailButton: View {
    var symbol: String
    var tint: Color
    var tooltip: String
    var badge: String?
    var compact: Bool = false
    var action: () -> Void

    var body: some View {
        Button {
            HapticTap.light()
            action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font((compact ? Font.title3 : Font.title2).weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: compact ? 42 : 46, height: compact ? 42 : 46)
                    .background(Color.black.opacity(0.32), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                if let badge {
                    Text(badge)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.55), radius: 3)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tooltip)
    }
}

private struct ShortsActiveVideoHost: View {
    var pool: ShortsPlayerPool
    var videoGravity: AVLayerVideoGravity

    var body: some View {
        ShortsVideoSurface(pool: pool, videoGravity: videoGravity)
            .opacity(pool.isActiveFrameReady ? 1 : 0)
    }
}

private struct ShortsWarmPreviewHost: View {
    var pool: ShortsPlayerPool
    var entryID: String
    var videoGravity: AVLayerVideoGravity

    var body: some View {
        let _ = pool.warmPreviewRevision
        if let warmPlayer = pool.warmPreviewPlayer(for: entryID) {
            WarmShortPreviewSurface(player: warmPlayer, videoGravity: videoGravity)
                .allowsHitTesting(false)
        }
    }
}

private struct ShortsVideoSurface: UIViewRepresentable {
    var pool: ShortsPlayerPool
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill

    func makeUIView(context: Context) -> ShortsPlayerCanvas {
        let canvas = ShortsPlayerCanvas()
        pool.bind(canvas, videoGravity: videoGravity)
        return canvas
    }

    func updateUIView(_ view: ShortsPlayerCanvas, context: Context) {
        pool.bind(view, videoGravity: videoGravity)
    }
}
