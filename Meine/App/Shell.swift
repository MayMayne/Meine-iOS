import Combine
import AVKit
import BackgroundTasks
import ImageIO
import PhotosUI
import SwiftUI
import UIKit

private final class BGTaskCompletionOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false
    private let task: BGProcessingTask

    init(_ task: BGProcessingTask) {
        self.task = task
    }

    func complete(success: Bool) {
        lock.lock()
        let shouldFinish = !completed
        completed = true
        lock.unlock()
        if shouldFinish {
            task.setTaskCompleted(success: success)
        }
    }
}

@main
struct MeineApp: App {
    @StateObject private var app: AppModel
    @AppStorage("meine.security.privacyShield") private var privacyShieldEnabled: Bool = true

    init() {
        MeineSecurityHardening.activateReleaseProtections()
        MeineSecurityHardening.hardenDirectoryProtection(LocalAIModelManager.storageRootURL)
        MeineNetworkRoutingManager.shared.apply(clearDeadHosts: false)
        _app = StateObject(wrappedValue: AppModel())
        _ = MeineWidgetIntentRegistry.registerAll()
        BackgroundTranslateScheduler.registerIfNeeded { task in
            let once = BGTaskCompletionOnce(task)
            let work = Task {
                let handler = await MainActor.run { BackgroundTranslateScheduler.resumeHandler }
                let ok = await (handler?() ?? true)
                once.complete(success: ok)
            }
            task.expirationHandler = {
                work.cancel()
                once.complete(success: false)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .background { AppleTranslationHostView() }
                .injectMeineEnvironment(app)
                .preferredColorScheme(app.effectiveColorScheme)
                .tint(app.theme.filledAccentColor)
                .modifier(MeinePrivacyShieldModifier(enabled: privacyShieldEnabled))
                .onAppear { app.loadPersisted() }
                .onOpenURL { url in
                    app.handleIncomingExternalURL(url)
                }
        }
    }
}

// MARK: - Flexible TabBar Chrome Controller (Leaf-Isolated, Auto-Hide on Push & Compact on Scroll)

@MainActor
final class TabBarChromeState: ObservableObject {
    @Published private(set) var hiddenTokens: Set<UUID> = []
    @Published var isCollapsed: Bool = false

    private var lastBucketY: Int = 0
    private var accumulatedDelta: CGFloat = 0
    private var lastFlipTime: CFTimeInterval = 0

    var isHidden: Bool { !hiddenTokens.isEmpty }
    var isHiddenOnScroll: Bool { isCollapsed }

    func pushHidden(_ token: UUID) {
        hiddenTokens.insert(token)
    }

    func popHidden(_ token: UUID) {
        hiddenTokens.remove(token)
    }

    func updateScroll(bucketY: Int) {
        let offsetY = max(0, CGFloat(bucketY * 12))
        let lastOffset = CGFloat(lastBucketY * 12)
        lastBucketY = max(0, bucketY)

        if offsetY <= 16 {
            accumulatedDelta = 0
            if isCollapsed {
                isCollapsed = false
                lastFlipTime = CFAbsoluteTimeGetCurrent()
            }
            return
        }

        let step = offsetY - lastOffset
        guard step != 0 else { return }

        if (step > 0 && accumulatedDelta < 0) || (step < 0 && accumulatedDelta > 0) {
            accumulatedDelta = step
        } else {
            accumulatedDelta += step
        }

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastFlipTime >= 0.18 else { return }

        if accumulatedDelta >= 48 && offsetY > 56 && !isCollapsed {
            isCollapsed = true
            accumulatedDelta = 0
            lastFlipTime = now
        } else if accumulatedDelta <= -48 && isCollapsed {
            isCollapsed = false
            accumulatedDelta = 0
            lastFlipTime = now
        }
    }

    func resetScroll() {
        lastBucketY = 0
        accumulatedDelta = 0
        if isCollapsed { isCollapsed = false }
    }
}

private struct HideMeineTabBarModifier: ViewModifier {
    @Environment(\.optionalTabBarChrome) private var tabBarChrome
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                tabBarChrome?.pushHidden(token)
            }
            .onDisappear {
                tabBarChrome?.popHidden(token)
            }
    }
}

private struct TrackMeineTabBarScrollModifier: ViewModifier {
    @Environment(\.optionalTabBarChrome) private var tabBarChrome

    func body(content: Content) -> some View {
        content
            .compatOnScrollOffsetBucket(divisor: 12.0, includeTopInset: true) { bucket in
                tabBarChrome?.updateScroll(bucketY: bucket)
            }
    }
}

extension View {
    func hidesMeineTabBar() -> some View {
        modifier(HideMeineTabBarModifier())
    }

    func trackTabBarScroll() -> some View {
        modifier(TrackMeineTabBarScrollModifier())
    }
}

// MARK: - Shared Tools Hub Builder & Lazy Shorts PiP Gate

private struct ToolsLyricsEditorDestination: View {
    @EnvironmentObject private var app: AppModel
    @State private var pickedLocalURL: URL? = nil
    @State private var pickedTitle: String? = nil
    @State private var pickedArtist: String? = nil
    @State private var pickedInitialLyrics: String? = nil
    @State private var showAudioPicker = false

    var body: some View {
        let active = app.activeAudioItem
        let effectiveURL = pickedLocalURL ?? app.audioEngine.resolvedLocalEngineURL
        let effectiveTitle = pickedTitle ?? active?.title ?? "Biên tập Lyrics"
        let effectiveArtist = pickedArtist ?? active?.artist ?? active?.subtitle
        let initialLyrics: String = {
            if let pickedInitialLyrics { return pickedInitialLyrics }
            guard let active,
                  app.activeLyrics.trackID == active.id,
                  !app.activeLyrics.lines.isEmpty else {
                return ""
            }
            return app.activeLyrics.lines.map { line in
                if app.activeLyrics.isSynced {
                    return "\(LRCTimestampTools.formatTimestamp(line.time))\(line.text)"
                }
                return line.text
            }.joined(separator: "\n")
        }()

        VStack(spacing: 0) {
            if effectiveURL == nil {
                HStack(spacing: 10) {
                    Text("Chưa gắn tệp nhạc")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        HapticTap.light()
                        showAudioPicker = true
                    } label: {
                        Label("Chọn từ Kho Meine", systemImage: "music.note.list")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            LyricsEditorSheet(
                trackTitle: effectiveTitle,
                trackArtist: effectiveArtist,
                trackID: pickedLocalURL?.lastPathComponent ?? active?.id ?? "standalone",
                localAudioURL: effectiveURL,
                initialText: initialLyrics,
                embeddedInNavigationStack: true,
                currentTimeProvider: {
                    app.audioEngine.effectiveAudioSeconds
                },
                onApplyLyrics: { _, parsed in
                    if let active, pickedLocalURL == nil {
                        app.activeLyrics.update(
                            trackID: active.id,
                            title: active.title,
                            artist: active.artist ?? active.subtitle,
                            lines: parsed.lines,
                            syncMode: parsed.syncMode,
                            format: parsed.format,
                            aiTranslations: [:],
                            showAITranslation: app.activeLyrics.showAITranslation,
                            timeOffset: app.activeLyrics.timeOffset
                        )
                    }
                    app.showHUD("Đã áp dụng lời bài hát")
                }
            )
            .id(pickedLocalURL?.path ?? active?.id ?? "standalone")
        }
        .hidesMeineTabBar()
        .sheet(isPresented: $showAudioPicker) {
            MeineMediaFilePickerSheet(kind: .audio, allowsMultiple: false, initiallySelected: []) { urls in
                guard let url = urls.first else { return }
                Task {
                    let (rec, _) = await MusicTagFileEngine.loadRecord(for: url)
                    await MainActor.run {
                        pickedLocalURL = url
                        pickedTitle = rec.title.isEmpty ? url.deletingPathExtension().lastPathComponent : rec.title
                        pickedArtist = rec.artist.isEmpty ? nil : rec.artist
                        pickedInitialLyrics = rec.lyrics
                    }
                }
            }
        }
    }
}

@MainActor
enum MeineToolsHubBuilder {
    static func makeView(embedInNavigationStack: Bool) -> ToolsHubView {
        ToolsHubView(
            embedInNavigationStack: embedInNavigationStack,
            videoToolsDestination: { AnyView(OfflineVideoToolsView()) },
            mediaConverterDestination: { AnyView(OfflineMediaConverterView()) },
            fileManagerDestination: { AnyView(LocalFileManagerView()) },
            trashDestination: { AnyView(TrashBinView()) },
            wifiServerDestination: { AnyView(WiFiWebDAVServerView()) },
            lyricsEditorDestination: { AnyView(ToolsLyricsEditorDestination()) }
        )
    }
}

@MainActor
private final class ShortsSessionGate: ObservableObject {
    static let shared = ShortsSessionGate()
    @Published var hasActivatedShorts: Bool = false
}

private struct ShortsPiPRestoreHost: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        @CompatBindable var shortsPool = ShortsPlayerPool.shared
        let shouldMountAnchor = shortsPool.isPiPActive
            || shortsPool.isFullscreenRestorePresented
            || shortsPool.pendingPiPStart
            || shortsPool.activeItemID != nil
            || !shortsPool.activeFeedItems.isEmpty

        ZStack {
            if shouldMountAnchor {
                ShortsPiPAnchorView(pool: shortsPool)
                    .frame(width: 90, height: 160)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .compatOnChange(of: app.pendingCrossSourceSearch) { _, pending in
            guard let pending = pending?.trimmingCharacters(in: .whitespacesAndNewlines), !pending.isEmpty else { return }
            if shortsPool.isFullscreenRestorePresented {
                shortsPool.isFullscreenRestorePresented = false
            }
        }
        .fullScreenCover(isPresented: $shortsPool.isFullscreenRestorePresented) {
            if let sid = shortsPool.activeSourceID,
               let first = shortsPool.activeFeedItems.first {
                CompatNavigationStack {
                    ShortsFeedView(
                        sourceID: sid,
                        items: shortsPool.activeFeedItems,
                        startID: shortsPool.activeItemID ?? first.id,
                        initialLockedSeriesTitle: shortsPool.activeLockedSeriesTitle,
                        isFullScreenCover: true
                    )
                }
            }
        }
    }
}

// MARK: - Root 5-Tab Native iOS Shell (Single Hoisted Canvas + Leaf-Isolated Transient Overlays)

struct RootTabView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @StateObject private var tabBarChrome = TabBarChromeState()
    @ObservedObject private var shortsGate = ShortsSessionGate.shared

    var body: some View {
        @CompatBindable var app = app
        @CompatBindable var cinemaSession = app.cinemaSession
        @CompatBindable var pikpakVerifier = PikPakVerificationCoordinator.shared
        ZStack {
            MetallicCanvasBackground()

            TabView(selection: $tab) {
                HomeView()
                    .tag(MeineRootTab.home.legacyTag)
                VaultView()
                    .tag(MeineRootTab.vault.legacyTag)
                RecentsView()
                    .tag(MeineRootTab.recents.legacyTag)
                TranslationHubView()
                    .tag(MeineRootTab.tools.legacyTag)
                SettingsRootView()
                    .tag(MeineRootTab.settings.legacyTag)
            }
            .background(Color.clear)
        }
        .overlay(alignment: .bottom) {
            BottomChromeOverlay(selection: $tab)
        }
        .overlay {
            VideoMiniPlayerOverlay()
        }
        .overlay(alignment: .top) {
            TopBannersOverlay()
        }
        .injectTabBarChrome(tabBarChrome)
        .background {
            BackgroundAudioTickerHost()
            // Permanent non-interactive full-opacity window docks tucked cleanly behind MetallicCanvasBackground
            // so AVPictureInPictureController always has valid hardware-composited frames when leaving the app!
            CinemaPiPAnchorView(session: app.cinemaSession)
                .frame(width: 160, height: 90)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if shortsGate.hasActivatedShorts {
                ShortsPiPRestoreHost()
            }
        }
        .onAppear {
            let target = app.activeRootTab
            let targetTab = MeineRootTab.fromLegacyTag(target)
            if app.orderedVisibleRootTabs.contains(targetTab) {
                if tab != target {
                    tab = target
                }
            } else if let fallback = app.orderedVisibleRootTabs.first?.legacyTag {
                if tab != fallback { tab = fallback }
                if app.activeRootTab != fallback { app.activeRootTab = fallback }
            }
        }
        .task {
            ClipboardAutoImportCoordinator.shared.checkAndAutoImportOnForeground(app: app)
            app.drainShareExtensionInbox()
        }
        .compatOnChange(of: tab) { _, next in
            if app.activeRootTab != next {
                app.activeRootTab = next
            }
            tabBarChrome.resetScroll()
        }
        .compatOnChange(of: app.activeRootTab) { _, targetTab in
            if tab != targetTab {
                tab = targetTab
            }
        }
        .compatOnChange(of: app.hiddenRootTabs) { _, _ in
            let currentTab = MeineRootTab.fromLegacyTag(tab)
            if !app.orderedVisibleRootTabs.contains(currentTab),
               let fallback = app.orderedVisibleRootTabs.first?.legacyTag {
                tab = fallback
                app.activeRootTab = fallback
            }
        }
        .compatOnChange(of: app.pendingCrossSourceSearch) { _, pending in
            guard let pending = pending?.trimmingCharacters(in: .whitespacesAndNewlines), !pending.isEmpty else { return }
            if app.cinemaSession.isFullscreenPresented {
                app.cinemaSession.isFullscreenPresented = false
            }
            if app.presentMiniPlayer {
                app.presentMiniPlayer = false
            }
            if tab != MeineRootTab.home.legacyTag {
                tab = MeineRootTab.home.legacyTag
                app.activeRootTab = MeineRootTab.home.legacyTag
            }
        }
        .compatOnChange(of: scenePhase) { _, phase in
            app.cinemaSession.handleScenePhase(phase)
            if phase == .active {
                app.drainShareExtensionInbox()
                ClipboardAutoImportCoordinator.shared.checkAndAutoImportOnForeground(app: app)
                Task(priority: .utility) {
                    await app.syncDocumentsLibrarySources(force: false)
                }
            }
            if phase == .background {
                app.syncHomeScreenWidgets(forceImmediate: true)
                app.persistSoon(immediate: true)
            } else if phase == .inactive {
                app.syncHomeScreenWidgets(forceImmediate: true)
                app.persistSoon()
            }
        }
        .alert(
            "Xóa bản gốc cục bộ?",
            isPresented: Binding(
                get: { app.pendingShareUploadDeletePrompt != nil },
                set: { presented in
                    if !presented {
                        app.pendingShareUploadDeletePrompt = nil
                    }
                }
            ),
            presenting: app.pendingShareUploadDeletePrompt
        ) { prompt in
            Button("Xóa vào Thùng rác", role: .destructive) {
                var movedCount = 0
                for path in prompt.localPathsToDelete {
                    let url = URL(fileURLWithPath: path)
                    if FileManager.default.fileExists(atPath: url.path) {
                        if (try? LocalTrashManager.shared.moveToTrash(at: url)) != nil {
                            movedCount += 1
                        }
                    }
                }
                app.pendingShareUploadDeletePrompt = nil
                if movedCount > 0 {
                    app.showHUD("Đã chuyển \(movedCount) tệp vào Thùng rác (30 ngày)")
                }
            }
            Button("Giữ lại", role: .cancel) {
                app.pendingShareUploadDeletePrompt = nil
            }
        } message: { prompt in
            Text("Đã tải '\(prompt.fileName)' lên \(prompt.serverName). Bạn có muốn xóa bản gốc cục bộ không?")
        }
        .fullScreenCover(isPresented: $app.presentMiniPlayer) {
            if let sid = app.activeAudioSourceID, let track = app.activeAudioItem {
                CompatNavigationStack {
                    AudioPlayerView(sourceID: sid, item: track)
                }
            }
        }
        .fullScreenCover(isPresented: $cinemaSession.isFullscreenPresented) {
            if let sid = app.cinemaSession.activeSourceID, let item = app.cinemaSession.activeItem {
                CompatNavigationStack {
                    CinemaPlayerView(sourceID: sid, item: item, isFullScreenCover: true)
                }
            }
        }
        .sheet(item: $pikpakVerifier.activeChallenge, onDismiss: {
            pikpakVerifier.finish(succeeded: false)
        }) { challenge in
            PikPakWebAuthSheet(
                title: "Xác minh PikPak",
                subtitle: challenge.reason,
                startURL: challenge.verificationURL ?? URL(string: "https://mypikpak.com/drive/all")!
            ) { ok in
                pikpakVerifier.finish(succeeded: ok)
            }
        }
        .sheet(item: $app.activeDownloadPickerTarget) { target in
            WorkDownloadPickerSheet(target: target)
        }
    }
}

private struct BottomChromeOverlay: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var tabBarChrome: TabBarChromeState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selection: Int

    var body: some View {
        let shouldHide = app.isInMediaPlayer || app.presentMiniPlayer || app.cinemaSession.isFullscreenPresented || tabBarChrome.isHidden
        let collapsed = tabBarChrome.isCollapsed
        MeineGlassContainer(spacing: 10) {
            VStack(spacing: 6) {
                if !shouldHide {
                    NowPlayingMiniBarSlot()
                        .offset(y: collapsed ? 58 : 0)
                    MeineFloatingTabBar(selection: $selection)
                        .offset(y: collapsed ? 124 : 0)
                        .opacity(collapsed ? 0 : 1)
                        .allowsHitTesting(!collapsed)
                        .accessibilityHidden(collapsed)
                }
            }
        }
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring, value: collapsed)
    }
}

private struct BackgroundAudioTickerHost: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        let shouldRun = (app.audioEngine.playing || app.audioEngine.shouldAdvance) && !app.isAudioPlayerVisible
        Color.clear
            .frame(width: 0, height: 0)
            .task(id: shouldRun) {
                guard shouldRun else { return }
                while !Task.isCancelled && (app.audioEngine.playing || app.audioEngine.shouldAdvance) && !app.isAudioPlayerVisible {
                    app.tickBackgroundAudio(now: Date())
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
            }
    }
}

private struct TopBannersOverlay: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let slide: AnyTransition = reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
        MeineGlassContainer(spacing: 8) {
            VStack(spacing: 8) {
                if let errorText = app.persistentErrorBanner {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(app.theme.warningColor)
                        Text(errorText)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Button {
                            app.persistentErrorBanner = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Đóng thông báo lỗi")
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 6)
                    .padding(.vertical, 8)
                    .meineSurface(.card, cornerRadius: 20, border: app.theme.warningColor.opacity(0.55), minBackdropOpacity: 0.16)
                    .padding(.horizontal, 16)
                    .transition(slide)
                }

                if let status = app.activeBackgroundStatus,
                   !app.isInMediaPlayer,
                   !app.cinemaSession.isFullscreenPresented {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini)
                        Text(status)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .meineSurface(.capsule, cornerRadius: 22, border: app.theme.hairlineBorderColor, minBackdropOpacity: 0.14)
                    .allowsHitTesting(false)
                    .transition(slide)
                }

                if let message = app.hudMessage {
                    Text(message)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .meineSurface(.card, cornerRadius: 20, border: app.theme.hairlineBorderColor, minBackdropOpacity: 0.16)
                        .padding(.horizontal, 28)
                        .allowsHitTesting(false)
                        .transition(slide)
                }
            }
        }
        .padding(.top, 8)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: app.hudMessage)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: app.persistentErrorBanner)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: app.activeBackgroundStatus)
    }
}

// MARK: - Paradigm-Morphing Floating TabBar (10 Distinct Iconic Styles, Scroll-Adaptive Compact Mode)

private struct MeineFloatingTabBar: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var tabBarChrome: TabBarChromeState
    @ObservedObject private var translationHub = TranslationHubManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selection: Int
    @Namespace private var tabNS

    private var items: [(tag: Int, title: String, symbol: String, activeSymbol: String)] {
        app.orderedVisibleRootTabs.map { tab in
            (tag: tab.legacyTag, title: tab.title, symbol: tab.symbol, activeSymbol: tab.activeSymbol)
        }
    }

    var body: some View {
        let visibleItems = items
        let isDense = visibleItems.count >= 5
        let tpl = app.theme.uiTemplate
        let dark = colorScheme == .dark
        let accent = app.theme.filledAccentColor
        let activeShape = app.theme.pillShape()
        let inactiveInk: Color = dark ? Color.white.opacity(0.66) : Color(hex: "#1C1E26").opacity(0.62)
        let brutalStroke: Color = dark ? Color(hex: "#FFF8E7") : Color(hex: "#141414")
        let crtAmber: Color = dark ? Color(hex: "#FFB000") : Color(hex: "#995A00")

        MeineGlassContainer(spacing: 8) {
            HStack(spacing: isDense ? 2 : 4) {
                ForEach(visibleItems, id: \.tag) { item in
                    let isSelected = selection == item.tag
                    let showTranslationBadge = (item.tag == MeineRootTab.tools.legacyTag && translationHub.activeBadgeCount > 0)
                    Button {
                        HapticTap.forTemplate(tpl)
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
                            tabBarChrome.resetScroll()
                            selection = item.tag
                        }
                    } label: {
                        VStack(spacing: 3) {
                            let activeInk: Color = {
                                switch tpl {
                                case .y3kChrome: return dark ? Color(hex: "#090D16") : .white
                                case .frutigerAero: return .white
                                case .neoBrutal: return Color(hex: "#141414")
                                case .retroCRT: return crtAmber
                                case .cyberpunk: return dark ? Color(hex: "#00F0FF") : Color(hex: "#00738A")
                                case .minimalInk: return dark ? .white : Color(hex: "#121317")
                                default: return accent
                                }
                            }()
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: isSelected ? item.activeSymbol : item.symbol)
                                    .font(.callout.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? activeInk : inactiveInk)
                                    .frame(width: 24, height: 22)
                                if showTranslationBadge {
                                    Text("\(min(translationHub.activeBadgeCount, 9))")
                                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 4)
                                        .frame(minWidth: 14, minHeight: 14)
                                        .background(Color.orange, in: Capsule())
                                        .offset(x: 7, y: -4)
                                }
                            }
                            Text(item.title)
                                .font(.system(.caption2, design: app.theme.effectiveLabelFontDesign).weight(isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? activeInk : inactiveInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            if tpl == .hiFiStudio || tpl == .darkElevation {
                                Circle()
                                    .fill(isSelected ? accent : Color.clear)
                                    .frame(width: 4, height: 4)
                                    .shadow(color: (isSelected && tpl == .hiFiStudio) ? accent.opacity(0.85) : .clear, radius: 3)
                            } else if tpl == .cyberpunk || tpl == .minimalInk || tpl == .retroCRT {
                                Rectangle()
                                    .fill(isSelected ? activeInk : Color.clear)
                                    .frame(width: 18, height: 2)
                            } else if tpl == .artDeco {
                                Rectangle()
                                    .fill(isSelected ? Color(hex: "#D4AF37") : Color.clear)
                                    .frame(width: 5, height: 5)
                                    .rotationEffect(.degrees(45))
                            }
                        }
                        .padding(.horizontal, isDense ? 2 : 4)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background {
                            if isSelected {
                                let pillBG = Group {
                                    switch tpl {
                                    case .y3kChrome:
                                        if dark {
                                            activeShape.fill(
                                                LinearGradient(
                                                    colors: [.white, Color(hex: "#CBD5E1")],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                        } else {
                                            activeShape.fill(
                                                LinearGradient(
                                                    colors: [Color(hex: "#253147"), Color(hex: "#121927")],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                            .overlay(activeShape.strokeBorder(Color.white.opacity(0.42), lineWidth: 0.8))
                                        }
                                    case .cyberpunk:
                                        activeShape.fill(Color(hex: "#00F0FF").opacity(dark ? 0.16 : 0.14))
                                            .overlay(activeShape.strokeBorder(Color(hex: "#00F0FF").opacity(dark ? 0.55 : 0.65), lineWidth: 1.0))
                                    case .liquidGlass:
                                        liquidGlassActiveTabPill(activeShape: activeShape, accent: accent, dark: dark)
                                    case .claymorphism:
                                        activeShape.fill(
                                            LinearGradient(
                                                colors: [
                                                    accent.opacity(dark ? 0.30 : 0.22),
                                                    accent.opacity(dark ? 0.18 : 0.12)
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .overlay(
                                            activeShape.strokeBorder(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(dark ? 0.24 : 0.82), accent.opacity(0.22)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 1.2
                                            )
                                        )
                                        .shadow(color: accent.opacity(dark ? 0.26 : 0.18), radius: 6, y: 3)
                                    case .soft3DRealism:
                                        activeShape.fill(
                                            LinearGradient(
                                                colors: dark
                                                    ? [Color.white.opacity(0.18), Color.white.opacity(0.08)]
                                                    : [Color.white, Color(hex: "#E8ECF6")],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .overlay(
                                            activeShape.strokeBorder(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(dark ? 0.32 : 0.92), Color.black.opacity(dark ? 0.32 : 0.08)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 1.0
                                            )
                                        )
                                        .shadow(color: Color.black.opacity(dark ? 0.35 : 0.10), radius: 6, y: 3)
                                    case .darkElevation:
                                        activeShape.fill(dark ? Color(hex: "#252B3B") : Color(hex: "#E6EBF5"))
                                            .overlay(
                                                activeShape.strokeBorder(
                                                    dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                                                    lineWidth: 0.75
                                                )
                                            )
                                    case .cinemaOLED:
                                        activeShape.fill(Color(hex: "#E5C478").opacity(dark ? 0.16 : 0.14))
                                    case .hiFiStudio:
                                        activeShape.fill(dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
                                            .overlay(activeShape.strokeBorder(dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14), lineWidth: 0.75))
                                    case .frutigerAero:
                                        activeShape.fill(
                                            LinearGradient(
                                                colors: [Color(hex: "#0096C7"), Color(hex: "#004E89")],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .overlay(
                                            activeShape.strokeBorder(Color.white.opacity(0.65), lineWidth: 1.0)
                                        )
                                    case .neoBrutal:
                                        ZStack {
                                            activeShape
                                                .fill(brutalStroke)
                                                .offset(x: 2, y: 2)
                                            activeShape
                                                .fill(Color(hex: "#FFE500"))
                                                .overlay(activeShape.strokeBorder(brutalStroke, lineWidth: 2))
                                        }
                                    case .artDeco:
                                        activeShape.fill(Color(hex: "#D4AF37").opacity(dark ? 0.18 : 0.14))
                                            .overlay(activeShape.strokeBorder(Color(hex: "#D4AF37").opacity(0.70), lineWidth: 1.0))
                                    case .retroCRT:
                                        activeShape.fill(crtAmber.opacity(dark ? 0.18 : 0.12))
                                            .overlay(activeShape.strokeBorder(crtAmber.opacity(0.65), lineWidth: 1.0))
                                    case .minimalInk:
                                        activeShape.fill(dark ? Color.white.opacity(0.12) : Color.black.opacity(0.07))
                                    }
                                }
                                if reduceMotion {
                                    pillBG
                                } else {
                                    pillBG
                                        .matchedGeometryEffect(id: "activeTabPill", in: tabNS)
                                        .meineGlassEffectID("activeTabPill", in: tabNS)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, isDense ? 6 : 8)
            .padding(.vertical, 6)
            .meineSurface(.floatingChrome, cornerRadius: 26, border: app.theme.hairlineBorderColor, minBackdropOpacity: 0.14)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private func liquidGlassActiveTabPill(activeShape: MeineThemeShape, accent: Color, dark: Bool) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Color.clear
                .glassEffect(
                    .regular.tint(accent.opacity(dark ? 0.24 : 0.16)).interactive(),
                    in: activeShape
                )
        } else {
            legacyLiquidGlassActiveTabPill(activeShape: activeShape, accent: accent, dark: dark)
        }
        #else
        legacyLiquidGlassActiveTabPill(activeShape: activeShape, accent: accent, dark: dark)
        #endif
    }

    private func legacyLiquidGlassActiveTabPill(activeShape: MeineThemeShape, accent: Color, dark: Bool) -> some View {
        activeShape.fill(
            LinearGradient(
                colors: dark
                    ? [Color.white.opacity(0.22), accent.opacity(0.24), Color.white.opacity(0.06)]
                    : [Color.white.opacity(0.76), accent.opacity(0.16), Color.white.opacity(0.38)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .overlay(
            MeineLiquidGlassRimOverlay(
                cornerRadius: 999,
                isDark: dark,
                intensity: 1.15,
                pressGlow: 0.28
            )
            .clipShape(activeShape)
        )
        .shadow(color: Color.black.opacity(dark ? 0.22 : 0.08), radius: 6, y: 2)
    }
}

// MARK: - Safe-Area Inset Now Playing Mini-Bar (Isolated Progress Hairline -> Zero Tree Redraws)

private struct MiniBarProgressLine: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        let progress = min(1.0, max(0.0, app.audioEngine.effectiveAudioSeconds / max(app.audioEngine.duration, 1.0)))
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.primary.opacity(0.12))
                Rectangle()
                    .fill(app.theme.filledAccentColor)
                    .frame(width: max(0, g.size.width * progress))
            }
        }
        .frame(height: 2.5)
    }
}

private struct MiniBarLiveLyricSubtitle: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.scenePhase) private var scenePhase
    var fallbackText: String
    var experience: AudioExperienceKind = .music

    var body: some View {
        let isTimelinePaused = !app.audioEngine.playing || scenePhase != .active
        if experience.isSpokenWord {
            TimelineView(.animation(minimumInterval: 1.0, paused: isTimelinePaused)) { _ in
                let subtitleText: String = {
                    if app.audioEngine.isBuffering { return "Đang tải…" }
                    if experience == .liveRadio || app.audioEngine.duration <= 0 {
                        return experience == .liveRadio ? "\(fallbackText) · TRỰC TIẾP" : fallbackText
                    }
                    let rate = Double(max(0.5, app.audioEngine.effectiveVarispeedRate))
                    let rem = max(0, (app.audioEngine.duration - app.audioEngine.effectiveAudioSeconds) / rate)
                    let mins = Int((rem / 60.0).rounded(.up))
                    let speedTag = abs(rate - 1.0) > 0.02 ? String(format: " · %.2gx", rate) : ""
                    return "Còn \(max(1, mins)) phút\(speedTag) · \(fallbackText)"
                }()
                Text(subtitleText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else if app.audioEngine.playing && app.activeLyrics.isSynced {
            TimelineView(.animation(minimumInterval: 0.45, paused: isTimelinePaused)) { _ in
                let idx = app.activeLyrics.activeLineIndex(at: app.audioEngine.effectiveAudioSeconds)
                let liveLine = app.activeLyrics.line(at: idx)?.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasLiveLine = liveLine.map { !$0.isEmpty } ?? false
                let displayed = hasLiveLine ? (liveLine ?? fallbackText) : fallbackText
                Text(displayed)
                    .font(.caption2.weight(hasLiveLine ? .medium : .regular))
                    .foregroundStyle(hasLiveLine ? app.theme.filledAccentColor : Color.secondary)
                    .lineLimit(1)
            }
        } else {
            Text(fallbackText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct NowPlayingMiniBarSlot: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func stopMusicPlayback() {
        app.saveBackgroundAudioProgressIfNeeded(force: true)
        app.audioEngine.stop()
        app.activeLyrics.reset()
        app.activeAudioItem = nil
        app.activeAudioArtwork = nil
        app.syncHomeScreenWidgets(forceImmediate: true)
    }

    var body: some View {
        if !app.isInMediaPlayer, !app.presentMiniPlayer, !app.cinemaSession.isMiniPlayerActive,
           let track = app.activeAudioItem,
           (app.audioEngine.playing || app.audioEngine.hasActiveSession) {
            let sid = app.activeAudioSourceID
            let experience = app.resolvedAudioExperience(for: track, in: sid)
            let isSpoken = experience.isSpokenWord
            let offlineCover = sid.flatMap { app.downloads.localCoverURL(sourceID: $0, itemID: track.id)?.absoluteString }
            let coverURL = offlineCover ?? track.coverURL
            let palette = ArtworkColorExtractor.deterministicPalette(for: track.title + track.id)
            let coverShape = app.theme.controlShape()
            let cleanAuthor = CatalogWorkGrouper.stripInternalNoiseTokens(from: track.artist ?? track.subtitle)
            let fallbackSub = app.audioEngine.isBuffering ? "Đang tải…" : (cleanAuthor.isEmpty ? experience.badgeTitle : cleanAuthor)

            VStack(spacing: 0) {
                HStack(spacing: 11) {
                    Button {
                        HapticTap.light()
                        app.presentMiniPlayer = true
                    } label: {
                        HStack(spacing: 10) {
                            ZStack {
                                coverShape
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                palette.first ?? app.theme.filledAccentColor,
                                                (palette.dropFirst().first ?? app.theme.primaryColor).opacity(0.85)
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                if let art = app.activeAudioArtwork {
                                    Image(uiImage: art)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 42, height: 42)
                                        .clipShape(coverShape)
                                } else if coverURL != nil {
                                    CachedCoverImage(urlString: coverURL, fallbackSymbol: isSpoken ? "headphones" : "music.note", maxPixelSize: 144)
                                        .frame(width: 42, height: 42)
                                        .clipShape(coverShape)
                                } else {
                                    Image(systemName: isSpoken ? "headphones" : (app.audioEngine.playing ? "waveform" : "music.note"))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                }

                                if app.audioEngine.isBuffering {
                                    coverShape
                                        .fill(.black.opacity(0.40))
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(.white)
                                }
                            }
                            .frame(width: 42, height: 42)
                            .overlay(
                                coverShape
                                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.6)
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.system(.footnote, design: app.theme.uiTemplate.labelFontDesign).weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                MiniBarLiveLyricSubtitle(fallbackText: fallbackSub, experience: experience)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                    .accessibilityLabel("Mở trình phát \(track.title)")

                    if isSpoken && experience != .liveRadio {
                        IconButton(
                            systemName: "gobackward.15",
                            tooltip: "Lùi 15 giây"
                        ) {
                            HapticTap.light()
                            let target = max(0, app.audioEngine.effectiveAudioSeconds - 15.0)
                            app.audioEngine.seek(to: target)
                            app.saveBackgroundAudioProgressIfNeeded(force: true)
                            app.publishBackgroundNowPlaying()
                        }
                    }

                    IconButton(
                        systemName: app.audioEngine.playing ? "pause.fill" : "play.fill",
                        tooltip: app.audioEngine.playing ? "Tạm dừng" : "Tiếp tục"
                    ) {
                        if !app.audioEngine.playing {
                            AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
                        } else {
                            app.saveBackgroundAudioProgressIfNeeded(force: true)
                        }
                        app.audioEngine.toggle()
                        app.publishBackgroundNowPlaying()
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, 4)
                .padding(.top, 6)
                .padding(.bottom, 5)

                if experience != .liveRadio {
                    MiniBarProgressLine()
                        .padding(.horizontal, 14)
                        .padding(.bottom, 3)
                }
            }
            .meineSurface(.floatingChrome, cornerRadius: 24, border: app.theme.hairlineBorderColor, minBackdropOpacity: 0.14)
            .padding(.horizontal, 14)
            .contextMenu {
                if isSpoken && experience != .liveRadio {
                    Button {
                        let target = max(0, app.audioEngine.effectiveAudioSeconds - 15.0)
                        app.audioEngine.seek(to: target)
                        app.saveBackgroundAudioProgressIfNeeded(force: true)
                    } label: {
                        Label("Lùi 15 giây", systemImage: "gobackward.15")
                    }
                    Button {
                        let dur = app.audioEngine.duration
                        let raw = app.audioEngine.effectiveAudioSeconds + 30.0
                        app.audioEngine.seek(to: dur > 0 ? min(dur, raw) : raw)
                        app.saveBackgroundAudioProgressIfNeeded(force: true)
                    } label: {
                        Label("Tiến 30 giây", systemImage: "goforward.30")
                    }
                }
                Button {
                    app.playNextAudioTrack()
                } label: {
                    Label(isSpoken ? "Tập tiếp theo" : "Bài tiếp theo", systemImage: "forward.end.fill")
                }
                Button(role: .destructive) {
                    stopMusicPlayback()
                } label: {
                    Label(isSpoken ? "Đóng trình nghe" : "Tắt nhạc", systemImage: "xmark.circle")
                }
            }
            .gesture(
                DragGesture(minimumDistance: 36, coordinateSpace: .local)
                    .onEnded { value in
                        if value.translation.width < -90 && abs(value.translation.height) < 42 {
                            HapticTap.light()
                            stopMusicPlayback()
                        }
                    }
            )
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - Home Surface (Isolated Per-Source Free Design + Optional Fixed-Template Merged Hub)

private enum HomeSheet: Identifiable {
    case addSource
    case designStudio(SourceManifest)
    case manageSource(SourceID)
    case mergedConfig
    case createPlaylist
    case addToPlaylist(SourceID, CatalogItem)
    case theme
    case sitePicker(SourceID)
    case genrePicker(SourceID)
    case webView(URL, String, SourceID)
    case keiyoushiBrowser(MihonRepoIndex, SourceID?)
    case liveTVHub
    case reverseImageSearch
    case personalSourceEditor(SourceID)
    case musicWidgetStudio(MusicWidgetConfig?)
    case toolsHub

    var id: String {
        switch self {
        case .addSource: return "addSource"
        case .designStudio(let s): return "design-\(s.id.rawValue)"
        case .manageSource(let sid): return "manage-\(sid.rawValue)"
        case .mergedConfig: return "mergedConfig"
        case .createPlaylist: return "createPlaylist"
        case .addToPlaylist(let sid, let item): return "pl-\(sid.rawValue)-\(item.id)"
        case .theme: return "theme"
        case .sitePicker(let sid): return "sitePicker-\(sid.rawValue)"
        case .genrePicker(let sid): return "genrePicker-\(sid.rawValue)"
        case .webView(let url, _, let sid): return "web-\(sid.rawValue)-\(url.absoluteString)"
        case .keiyoushiBrowser(let repo, let target): return "kei-\(repo.repoURL)-\(target?.rawValue ?? "new")"
        case .liveTVHub: return "liveTVHub"
        case .reverseImageSearch: return "reverseImageSearch"
        case .personalSourceEditor(let sid): return "personalEdit-\(sid.rawValue)"
        case .musicWidgetStudio(let cfg): return "musicWidgetStudio-\(cfg?.id ?? "new")"
        case .toolsHub: return "toolsHub"
        }
    }
}

enum HomeSearchScopeMode: String, Equatable {
    case currentSite
    case allSources
}

private struct HomeSourceActions {
    let applySiteSelection: (SourceManifest, Set<String>) -> Void
    let removeSelectedUpstream: (String, SourceManifest, [UpstreamDescriptor]) -> Void
    let clearGenreFilters: (SourceManifest, Set<String>, Bool) -> Void
    let removeSelectedGenre: (String, SourceManifest, Set<String>, Bool) -> Void
    let toggleDirectGenre: (SourceGenre, SourceManifest, Set<String>, Bool) -> Void
    let toggleGenreMatchMode: (SourceManifest, Set<String>, Bool) -> Void
    let presentDomainSwap: (SourceID, UpstreamDescriptor) -> Void
    let playEditorialMusicQueue: (SourceManifest, [CatalogItem], Int, Bool) -> Void
    let openRoute: (Route) -> Void
    let openSheet: (HomeSheet) -> Void
    let filteredWorks: ([CatalogWork]) -> [CatalogWork]
}

struct HomeView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var searchExpanded = false
    @State private var searchScopeMode: HomeSearchScopeMode = .currentSite
    @State private var selectedUpstreamIDs: Set<String> = []
    @State private var activeSheet: HomeSheet?
    @State private var loadingKeiyoushiRepo = false
    @State private var selectedCategory = "Tất cả"
    @State private var activeFilterTags: Set<String> = []
    @State private var genreMatchAll = true
    @State private var visibleSiteLimit = 8
    @State private var mergedKindFilter: MediaKind? = nil
    @State private var refreshingSourceID: SourceID?
    @State private var homePath: [Route] = []
    @State private var viewportWidth: CGFloat = {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.screen.bounds.width ?? 390
    }()
    @State private var swapSourceID: SourceID?
    @State private var swapUpstream: UpstreamDescriptor?
    @State private var swapURLDraft = ""
    @State private var showLinkSwapAlert = false

    private func presentDomainSwap(sourceID: SourceID, upstream: UpstreamDescriptor) {
        swapSourceID = sourceID
        swapUpstream = upstream
        swapURLDraft = upstream.primaryEndpointURL ?? ""
        showLinkSwapAlert = true
    }

    private var navTitleText: String {
        if app.isMergedHome {
            return "Gộp nguồn"
        }
        return app.selectedHomeSource?.name ?? "Meine"
    }

    static func adaptiveColumns(for width: CGFloat, base: Int = 2) -> Int {
        if width >= 740 { return max(base, 4) }
        if width >= 500 { return max(base, 3) }
        return max(2, base)
    }

    private func openKeiyoushiRepoBrowser(
        for targetSourceID: SourceID? = nil,
        repoURL: String = SavedMihonRepo.officialKeiyoushi.repoURL
    ) {
        guard !loadingKeiyoushiRepo else { return }
        loadingKeiyoushiRepo = true
        app.showHUD("Đang tải kho Keiyoushi…")
        let resolvedTarget = targetSourceID ?? app.defaultKeiyoushiMergeTargetID()
        Task { @MainActor in
            defer { loadingKeiyoushiRepo = false }
            do {
                let repo = try await MihonRepoParser.fetchAndParse(from: repoURL)
                app.saveMihonRepo(name: repo.name, repoURL: repoURL, shortName: repo.shortName)
                activeSheet = .keiyoushiBrowser(repo, resolvedTarget)
            } catch {
                app.showHUD("Không tải được kho Keiyoushi: \(error.localizedDescription)")
            }
        }
    }

    private func playEditorialMusicQueue(for source: SourceManifest, queue: [CatalogItem], startIndex: Int, shuffle: Bool) {
        guard !queue.isEmpty else { return }
        let safeIdx = min(max(0, startIndex), queue.count - 1)
        let target = queue[safeIdx]
        let entries = queue.map { AudioQueueEntry(sourceID: source.id, item: $0) }
        app.activeAudioShuffle = shuffle
        app.pendingPlaylistEntries = entries
        app.activeAudioQueueEntries = entries
        app.activeAudioSourceID = source.id
        app.activeAudioItem = target
        app.activeAudioQueue = queue
        app.activeAudioQueueIndex = safeIdx
        app.forceResumeOnPlayerOpen = true
        app.presentMiniPlayer = true
    }

    private func currentSelectedGenres(for source: SourceManifest, activeUpstreamIDs: Set<String>) -> [SourceGenre] {
        let includeNSFW = app.effectiveShowNSFW(for: source.id)
        let supportsBrowse = UpstreamRunner.supportsBrowseTabs(for: source, includeNSFW: includeNSFW, upstreamIDs: activeUpstreamIDs)
        if supportsBrowse {
            let st = app.browseState(for: source.id, upstreamIDs: activeUpstreamIDs)
            if !st.selectedGenres.isEmpty { return st.selectedGenres }
        }
        return activeFilterTags.sorted().map { name in
            let slug = GenreSlugHelper.slugify(name)
            return SourceGenre(id: slug, name: name, slug: slug)
        }
    }

    private func applySiteSelection(for source: SourceManifest, upstreamIDs: Set<String>) {
        let includeNSFW = app.effectiveShowNSFW(for: source.id)
        let activeUps = source.browsableUpstreams(includeNSFW: includeNSFW)
        let validSet = Set(activeUps.map(\.id))
        var clamped = upstreamIDs.intersection(validSet)
        if clamped.isEmpty, let first = activeUps.first { clamped = Set([first.id]) }
        let supportsBrowse = UpstreamRunner.supportsBrowseTabs(for: source, includeNSFW: includeNSFW, upstreamIDs: clamped)

        // Avoid double concurrent fetch storm: when live browse handles this site, let loadBrowseTab be the single fetch!
        app.setSelectedUpstreamIDs(upstreamIDs, for: source.id, autoHydrate: !supportsBrowse)
        let cleanIDs = app.effectiveUpstreamIDs(for: source)
        selectedUpstreamIDs = cleanIDs
        visibleSiteLimit = 8

        app.sourceHydrationErrors.removeValue(forKey: source.id.rawValue)

        if supportsBrowse {
            app.loadGenresIfNeeded(sourceID: source.id, upstreamIDs: cleanIDs)
            let genres = currentSelectedGenres(for: source, activeUpstreamIDs: cleanIDs)
            app.loadBrowseTab(
                sourceID: source.id,
                upstreamIDs: cleanIDs,
                genres: genres,
                genreMatchAll: genreMatchAll,
                clearGenres: genres.isEmpty,
                reset: true
            )
        }
    }

    private func applyGenreSelection(
        for source: SourceManifest,
        activeUpstreamIDs: Set<String>,
        genres: [SourceGenre],
        matchAll: Bool
    ) {
        genreMatchAll = matchAll
        activeFilterTags = Set(genres.map(\.name))

        let includeNSFW = app.effectiveShowNSFW(for: source.id)
        let supportsBrowse = UpstreamRunner.supportsBrowseTabs(for: source, includeNSFW: includeNSFW, upstreamIDs: activeUpstreamIDs)
        guard supportsBrowse else { return }
        app.loadGenresIfNeeded(sourceID: source.id, upstreamIDs: activeUpstreamIDs)

        let existingState = app.browseState(for: source.id, upstreamIDs: activeUpstreamIDs)
        let byUp = app.worksByUpstream(for: source).byUpstream
        let scopedWorksEmpty: Bool = activeUpstreamIDs.isEmpty
            ? source.catalog.isEmpty
            : activeUpstreamIDs.allSatisfy { (byUp[$0]?.isEmpty ?? true) }
        if !genres.isEmpty || !existingState.items.isEmpty || !existingState.selectedGenres.isEmpty || scopedWorksEmpty {
            app.loadBrowseTab(
                sourceID: source.id,
                upstreamIDs: activeUpstreamIDs,
                genres: genres,
                genreMatchAll: matchAll,
                clearGenres: genres.isEmpty,
                reset: true
            )
        }
    }

    private func clearGenreFilters(
        for source: SourceManifest,
        activeUpstreamIDs: Set<String>,
        supportsBrowse: Bool
    ) {
        activeFilterTags.removeAll()
        selectedCategory = "Tất cả"
        genreMatchAll = true
        if supportsBrowse {
            let st = app.browseState(for: source.id, upstreamIDs: activeUpstreamIDs)
            if !st.items.isEmpty || !st.selectedGenres.isEmpty {
                app.loadBrowseTab(sourceID: source.id, upstreamIDs: activeUpstreamIDs, clearGenres: true, reset: true)
            }
        }
    }

    private func removeSelectedUpstream(
        _ uid: String,
        for source: SourceManifest,
        activeUpstreams: [UpstreamDescriptor]
    ) {
        let valid = Set(activeUpstreams.map(\.id))
        var nextIDs = selectedUpstreamIDs.intersection(valid)
        if nextIDs.isEmpty {
            nextIDs = app.effectiveUpstreamIDs(for: source)
        }
        guard nextIDs.count > 1 else {
            app.showHUD("Cần giữ lại ít nhất 1 trang đang chọn")
            return
        }
        nextIDs.remove(uid)
        applySiteSelection(for: source, upstreamIDs: nextIDs)
    }

    private func removeSelectedGenre(
        _ name: String,
        for source: SourceManifest,
        activeUpstreamIDs: Set<String>,
        supportsBrowse: Bool
    ) {
        activeFilterTags.remove(name)
        if supportsBrowse {
            let st = app.browseState(for: source.id, upstreamIDs: activeUpstreamIDs)
            if !st.selectedGenres.isEmpty || !st.items.isEmpty {
                let remaining = st.selectedGenres.filter { !GenreSlugHelper.matches($0.name, query: name) }
                app.loadBrowseTab(
                    sourceID: source.id,
                    upstreamIDs: activeUpstreamIDs,
                    genres: remaining,
                    genreMatchAll: genreMatchAll,
                    clearGenres: remaining.isEmpty,
                    reset: true
                )
            }
        }
    }

    private func toggleGenreMatchMode(
        for source: SourceManifest,
        activeUpstreamIDs: Set<String>,
        supportsBrowse: Bool
    ) {
        genreMatchAll.toggle()
        if supportsBrowse {
            let st = app.browseState(for: source.id, upstreamIDs: activeUpstreamIDs)
            if !st.selectedGenres.isEmpty {
                app.loadBrowseTab(
                    sourceID: source.id,
                    upstreamIDs: activeUpstreamIDs,
                    genres: st.selectedGenres,
                    genreMatchAll: genreMatchAll,
                    reset: true
                )
            }
        }
    }

    private func filteredWorks(from works: [CatalogWork]) -> [CatalogWork] {
        if selectedCategory == "Tất cả" && activeFilterTags.isEmpty {
            return works
        }
        return works.filter { work in
            let item = work.primaryItem
            let catMatch = selectedCategory == "Tất cả" || work.kind.accessibilityName == selectedCategory
            let tagMatch: Bool
            if activeFilterTags.isEmpty {
                tagMatch = true
            } else {
                let candidates = work.genres + item.tags
                if genreMatchAll {
                    tagMatch = activeFilterTags.allSatisfy { filterTag in
                        candidates.contains { GenreSlugHelper.matches($0, query: filterTag) }
                    }
                } else {
                    tagMatch = activeFilterTags.contains { filterTag in
                        candidates.contains { GenreSlugHelper.matches($0, query: filterTag) }
                    }
                }
            }
            return catMatch && tagMatch
        }
    }

    private func toggleDirectGenre(
        _ genre: SourceGenre,
        for source: SourceManifest,
        activeUpstreamIDs: Set<String>,
        supportsBrowse: Bool
    ) {
        var current = currentSelectedGenres(for: source, activeUpstreamIDs: activeUpstreamIDs)
        let targetKey = GenreSlugHelper.canonicalKey(genre.name)
        if let existingIdx = current.firstIndex(where: { GenreSlugHelper.canonicalKey($0.name) == targetKey }) {
            current.remove(at: existingIdx)
        } else {
            current.append(genre)
        }
        if current.isEmpty {
            clearGenreFilters(for: source, activeUpstreamIDs: activeUpstreamIDs, supportsBrowse: supportsBrowse)
        } else {
            applyGenreSelection(
                for: source,
                activeUpstreamIDs: activeUpstreamIDs,
                genres: current,
                matchAll: genreMatchAll
            )
        }
    }

    private var sourceActions: HomeSourceActions {
        HomeSourceActions(
            applySiteSelection: { src, ids in applySiteSelection(for: src, upstreamIDs: ids) },
            removeSelectedUpstream: { uid, src, ups in removeSelectedUpstream(uid, for: src, activeUpstreams: ups) },
            clearGenreFilters: { src, ids, browse in clearGenreFilters(for: src, activeUpstreamIDs: ids, supportsBrowse: browse) },
            removeSelectedGenre: { name, src, ids, browse in removeSelectedGenre(name, for: src, activeUpstreamIDs: ids, supportsBrowse: browse) },
            toggleDirectGenre: { genre, src, ids, browse in toggleDirectGenre(genre, for: src, activeUpstreamIDs: ids, supportsBrowse: browse) },
            toggleGenreMatchMode: { src, ids, browse in toggleGenreMatchMode(for: src, activeUpstreamIDs: ids, supportsBrowse: browse) },
            presentDomainSwap: { sid, up in presentDomainSwap(sourceID: sid, upstream: up) },
            playEditorialMusicQueue: { src, q, idx, shuf in playEditorialMusicQueue(for: src, queue: q, startIndex: idx, shuffle: shuf) },
            openRoute: { route in homePath.append(route) },
            openSheet: { sheet in activeSheet = sheet },
            filteredWorks: { works in filteredWorks(from: works) }
        )
    }

    var body: some View {
        let resolvedScheme = app.effectiveColorScheme
        let activeSource = app.selectedHomeSource
        let homeReloadKey: String = {
            guard let src = activeSource else { return "none" }
            let incNSFW = app.effectiveShowNSFW(for: src.id)
            let activeUpSig = src.browsableUpstreams(includeNSFW: incNSFW)
                .map { "\($0.id)::\($0.primaryEndpointURL ?? "")" }
                .joined(separator: ",")
            return "\(src.id.rawValue)|\(incNSFW ? 1 : 0)|\(activeUpSig)"
        }()
        let effectiveHomeUpstreamIDs: Set<String> = {
            guard !app.isMergedHome, let src = activeSource else { return [] }
            let activeUps = src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: src.id))
            guard activeUps.count > 1 else { return [] }
            let valid = Set(activeUps.map(\.id))
            let inter = selectedUpstreamIDs.intersection(valid)
            return inter.isEmpty ? app.effectiveUpstreamIDs(for: src) : inter
        }()
        let activeSiteName: String? = {
            guard !app.isMergedHome, let src = activeSource, !effectiveHomeUpstreamIDs.isEmpty else { return nil }
            let activeUps = src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: src.id))
            let valid = activeUps.filter { effectiveHomeUpstreamIDs.contains($0.id) }
            if valid.count == 1 { return valid[0].displayTitle }
            if valid.count > 1 { return "\(valid.count) trang đã chọn" }
            return nil
        }()
        CompatNavigationPathStack(path: $homePath) {
            HomeScrollContentView(
                activeSource: activeSource,
                effectiveHomeUpstreamIDs: effectiveHomeUpstreamIDs,
                activeSiteName: activeSiteName,
                viewportWidth: $viewportWidth,
                searchExpanded: $searchExpanded,
                searchScopeMode: $searchScopeMode,
                selectedUpstreamIDs: $selectedUpstreamIDs,
                selectedCategory: $selectedCategory,
                activeFilterTags: $activeFilterTags,
                genreMatchAll: $genreMatchAll,
                visibleSiteLimit: $visibleSiteLimit,
                mergedKindFilter: $mergedKindFilter,
                activeSheet: $activeSheet,
                actions: sourceActions
            )
            .background(Color.clear)
            .meineTransparentNavigation()
            .environment(\.colorScheme, resolvedScheme)
            .compatToolbarColorScheme(resolvedScheme)
            .navigationTitle(navTitleText)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    IconButton(
                        systemName: searchExpanded ? "xmark" : "magnifyingglass",
                        tooltip: searchExpanded ? "Đóng tìm kiếm" : "Tìm kiếm",
                        isActive: searchExpanded,
                        onLongPress: {
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                                searchScopeMode = .allSources
                                searchExpanded = true
                            }
                            app.showHUD("Tìm toàn bộ nguồn")
                        }
                    ) {
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                            if searchExpanded {
                                searchExpanded = false
                            } else {
                                searchScopeMode = app.isMergedHome ? .allSources : .currentSite
                                searchExpanded = true
                            }
                        }
                    }
                    IconButton(systemName: "plus", tooltip: "Thêm nguồn") {
                        activeSheet = .addSource
                    }
                    HomeOptionsMenuView(
                        source: app.isMergedHome ? nil : activeSource,
                        selectedUpstreamIDs: selectedUpstreamIDs,
                        refreshingSourceID: $refreshingSourceID,
                        activeSheet: $activeSheet
                    )
                }
            }
            .sheet(item: $activeSheet) { sheet in
                HomeSheetRouterView(
                    sheet: sheet,
                    activeSheet: $activeSheet,
                    homePath: $homePath,
                    selectedUpstreamIDs: selectedUpstreamIDs,
                    genreMatchAll: genreMatchAll,
                    currentSelectedGenres: { src, ids in currentSelectedGenres(for: src, activeUpstreamIDs: ids) },
                    onApplySiteSelection: { src, ids in applySiteSelection(for: src, upstreamIDs: ids) },
                    onApplyGenreSelection: { src, ids, genres, matchAll in
                        applyGenreSelection(for: src, activeUpstreamIDs: ids, genres: genres, matchAll: matchAll)
                    }
                )
            }
            .alert("Đổi link trang web", isPresented: $showLinkSwapAlert) {
                TextField("https://tenmienmoi.com", text: $swapURLDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Lưu & Tải lại") {
                    if let sid = swapSourceID, let up = swapUpstream {
                        app.updateUpstreamURL(sourceID: sid, upstreamID: up.id, newURL: swapURLDraft)
                    }
                }
                if swapUpstream?.hasUserDomainOverride == true {
                    Button("Khôi phục link gốc") {
                        if let sid = swapSourceID, let up = swapUpstream {
                            app.resetUpstreamURL(sourceID: sid, upstreamID: up.id)
                        }
                    }
                }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text("Nhập tên miền hoặc URL mới cho \(swapUpstream?.displayTitle ?? "nguồn này").")
            }
            .modifier(
                HomeLifecycleModifier(
                    homeReloadKey: homeReloadKey,
                    selectedUpstreamIDs: $selectedUpstreamIDs,
                    activeFilterTags: $activeFilterTags,
                    genreMatchAll: $genreMatchAll,
                    visibleSiteLimit: $visibleSiteLimit,
                    activeSheet: $activeSheet,
                    homePath: $homePath,
                    searchScopeMode: $searchScopeMode,
                    searchExpanded: $searchExpanded,
                    onOpenKeiyoushiRepo: { url in
                        openKeiyoushiRepoBrowser(for: app.defaultKeiyoushiMergeTargetID(), repoURL: url)
                    }
                )
            )
        } destination: { route in
            HomeRouteDestinationView(
                route: route,
                homePath: $homePath,
                selectedUpstreamIDs: selectedUpstreamIDs
            )
        }
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
    }
}

private struct HomeLifecycleModifier: ViewModifier {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let homeReloadKey: String
    @Binding var selectedUpstreamIDs: Set<String>
    @Binding var activeFilterTags: Set<String>
    @Binding var genreMatchAll: Bool
    @Binding var visibleSiteLimit: Int
    @Binding var activeSheet: HomeSheet?
    @Binding var homePath: [Route]
    @Binding var searchScopeMode: HomeSearchScopeMode
    @Binding var searchExpanded: Bool
    let onOpenKeiyoushiRepo: (String) -> Void

    func body(content: Content) -> some View {
        content
            .task { await app.refreshSourceETags() }
            .task(id: homeReloadKey) {
                activeFilterTags.removeAll()
                genreMatchAll = true
                visibleSiteLimit = 8
                if let active = app.selectedHomeSource {
                    let initialUps = app.effectiveUpstreamIDs(for: active)
                    selectedUpstreamIDs = initialUps
                    app.prefetchLeadingCovers(for: active, limit: 12)
                    let includeNSFW = app.effectiveShowNSFW(for: active.id)
                    let supportsBrowse = UpstreamRunner.supportsBrowseTabs(for: active, includeNSFW: includeNSFW, upstreamIDs: initialUps)
                    let hasJSBrowsePlugin = active.upstreams.contains { up in
                        (initialUps.isEmpty || initialUps.contains(up.id)) && (up.kind == .vbookJS || up.kind == .vaxJS)
                    }
                    if supportsBrowse && !hasJSBrowsePlugin {
                        app.loadGenresIfNeeded(sourceID: active.id, upstreamIDs: initialUps)
                    }
                    let byUp = app.worksByUpstream(for: active).byUpstream
                    let anySelectedEmpty = initialUps.isEmpty
                        ? active.catalog.isEmpty
                        : initialUps.contains { (byUp[$0]?.isEmpty ?? true) }
                    if anySelectedEmpty,
                       active.hasDynamicUpstream,
                       !app.loadingSplitCatalogIDs.contains(active.id.rawValue) {
                        if supportsBrowse {
                            let existingBrowse = app.browseState(for: active.id, upstreamIDs: initialUps)
                            let hasLiveTask = app.hasActiveBrowseTask(forSource: active.id, upstreamIDs: initialUps)
                            if existingBrowse.items.isEmpty && (!existingBrowse.isLoading || !hasLiveTask) {
                                await app.loadBrowseTabAndWait(sourceID: active.id, upstreamIDs: initialUps, reset: true)
                            }
                        } else {
                            await app.rehydrateSource(active.id, force: false, upstreamIDs: initialUps)
                        }
                    } else if active.catalog.contains(where: { $0.kind == .music }) {
                        app.harvestMetadataForSource(active.id)
                    }
                    if supportsBrowse && hasJSBrowsePlugin && !Task.isCancelled {
                        app.loadGenresIfNeeded(sourceID: active.id, upstreamIDs: initialUps)
                    }
                } else {
                    selectedUpstreamIDs.removeAll()
                }
            }
            .compatOnChange(of: app.autoFailoverGeneration) { _, _ in
                if let active = app.selectedHomeSource,
                   (app.activeUpstreamIDsBySource[active.id.rawValue] ?? []).isEmpty {
                    let nextUps = app.effectiveUpstreamIDs(for: active)
                    if !nextUps.isEmpty && nextUps != selectedUpstreamIDs {
                        selectedUpstreamIDs = nextUps
                    }
                }
            }
            .compatOnChange(of: app.pendingCrossSourceSearch, initial: true) { _, pendingQuery in
                guard let pendingQuery = pendingQuery?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !pendingQuery.isEmpty else { return }
                activeSheet = nil
                if !homePath.isEmpty {
                    homePath.removeAll()
                }
                searchScopeMode = .allSources
                if !searchExpanded {
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                        searchExpanded = true
                    }
                }
            }
            .compatOnChange(of: app.pendingMihonRepoURL) { _, pendingURL in
                guard let pendingURL, !pendingURL.isEmpty else { return }
                app.pendingMihonRepoURL = nil
                onOpenKeiyoushiRepo(pendingURL)
            }
            .compatOnChange(of: app.activeUpstreamIDsBySource[app.selectedHomeSource?.id.rawValue ?? ""]) { _, newIDs in
                guard let active = app.selectedHomeSource, let newIDs, !newIDs.isEmpty else { return }
                let nextSet = Set(newIDs)
                if nextSet != selectedUpstreamIDs {
                    selectedUpstreamIDs = nextSet
                    app.loadGenresIfNeeded(sourceID: active.id, upstreamIDs: nextSet)
                }
            }
    }
}

private struct HomeScrollContentView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let activeSource: SourceManifest?
    let effectiveHomeUpstreamIDs: Set<String>
    let activeSiteName: String?
    @Binding var viewportWidth: CGFloat
    @Binding var searchExpanded: Bool
    @Binding var searchScopeMode: HomeSearchScopeMode
    @Binding var selectedUpstreamIDs: Set<String>
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>
    @Binding var genreMatchAll: Bool
    @Binding var visibleSiteLimit: Int
    @Binding var mergedKindFilter: MediaKind?
    @Binding var activeSheet: HomeSheet?
    let actions: HomeSourceActions

    @StateObject private var searchSession = HomeSearchSessionState()

    var body: some View {
        let hPad: CGFloat = viewportWidth >= 700 ? 24 : 18
        ScrollViewReader { scrollProxy in
            ScrollView {
                // Single-level vertical virtualization: keep outer container non-lazy so inner LazyVGrid/LazyVStack containers never lose _ScrollLayoutVisibleRect!
                VStack(alignment: .leading, spacing: 0) {
                    if app.visibleSources.count > 1 || app.isMergedHome || !app.allLiveTVChannels.isEmpty {
                        HomeSourceSwitcherStripView(
                            selectedCategory: $selectedCategory,
                            selectedUpstreamIDs: $selectedUpstreamIDs,
                            activeFilterTags: $activeFilterTags,
                            genreMatchAll: $genreMatchAll,
                            visibleSiteLimit: $visibleSiteLimit,
                            activeSheet: $activeSheet
                        )
                        .padding(.bottom, 18)
                    }

                    if searchExpanded {
                        SourceSearchOverlayView(
                            session: searchSession,
                            scopeMode: $searchScopeMode,
                            activeSource: activeSource,
                            currentSourceID: activeSource?.id,
                            currentSourceName: activeSource?.name,
                            mergedSourceIDs: app.isMergedHome ? Set(app.effectiveMergedSources.map(\.id.rawValue)) : nil,
                            currentUpstreamIDs: app.isMergedHome ? [] : effectiveHomeUpstreamIDs,
                            currentUpstreamName: activeSiteName,
                            initialActiveGenres: activeFilterTags,
                            initialGenreMatchAll: genreMatchAll,
                            isMergedHome: app.isMergedHome,
                            onRestoreScroll: { targetID in
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                                    scrollProxy.scrollTo(targetID, anchor: .center)
                                }
                            },
                            onOpenReverseImageSearch: {
                                activeSheet = .reverseImageSearch
                            },
                            onClose: {
                                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                                    searchExpanded = false
                                }
                            }
                        )
                        .padding(.bottom, 18)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    } else if app.isMergedHome {
                        HomeMergedHubView(
                            viewportWidth: viewportWidth,
                            mergedKindFilter: $mergedKindFilter,
                            activeSheet: $activeSheet
                        )
                    } else if let activeSource {
                        HomeIsolatedSourceView(
                            source: activeSource,
                            viewportWidth: viewportWidth,
                            selectedUpstreamIDs: $selectedUpstreamIDs,
                            selectedCategory: $selectedCategory,
                            activeFilterTags: $activeFilterTags,
                            genreMatchAll: genreMatchAll,
                            visibleSiteLimit: $visibleSiteLimit,
                            actions: actions
                        )
                    } else {
                        HomeEmptyStateView(activeSheet: $activeSheet)
                            .padding(.bottom, 18)
                    }
                }
                .padding(.horizontal, hPad)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
        }
        .compatOnWidthChange { newWidth in
            if newWidth > 0 && abs(newWidth - viewportWidth) > 1 {
                viewportWidth = newWidth
            }
        }
        .compatContentMargins(.bottom, app.activeAudioItem != nil ? 156 : 96)
        .trackTabBarScroll()
        .refreshable {
            await app.syncDocumentsLibrarySources(force: false)
            if let active = app.selectedHomeSource {
                let activeUps = active.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: active.id))
                let validUps = Set(activeUps.map(\.id))
                let scoped = selectedUpstreamIDs.intersection(validUps)
                let effectiveUps = scoped.isEmpty ? app.effectiveUpstreamIDs(for: active) : scoped
                if UpstreamRunner.supportsBrowseTabs(for: active, includeNSFW: app.effectiveShowNSFW(for: active.id), upstreamIDs: effectiveUps) {
                    await BrowsePageCache.shared.clear(sourceID: active.id.rawValue)
                    await SourceGenreCache.shared.clear(sourceID: active.id.rawValue)
                    await app.loadBrowseTabAndWait(sourceID: active.id, upstreamIDs: effectiveUps, reset: true, forceNetworkRefresh: true)
                } else if active.hasDynamicUpstream {
                    await BrowsePageCache.shared.clear(sourceID: active.id.rawValue)
                    await app.rehydrateSource(active.id, force: true, upstreamIDs: effectiveUps)
                } else if app.localBookmarks.contains(where: { $0.sourceIDRaw == active.id.rawValue }) {
                    _ = await app.rescanLocalSource(active.id)
                }
            }
        }
        .compatTrackScrollMotionGate()
        .onDisappear {
            ScrollMotionGate.shared.isScrolling = false
        }
    }
}

// MARK: - Independent Source Switcher vs User-Opted Merged Mode

private struct HomeSourceSwitcherStripView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var homePillNS
    @Binding var selectedCategory: String
    @Binding var selectedUpstreamIDs: Set<String>
    @Binding var activeFilterTags: Set<String>
    @Binding var genreMatchAll: Bool
    @Binding var visibleSiteLimit: Int
    @Binding var activeSheet: HomeSheet?
    @State private var languageFilter: SourceLanguage? = nil

    var body: some View {
        let pillShape = app.theme.pillShape()
        let dark = app.effectiveCanvasIsDark
        let unselectedFill: Color = dark ? Color.white.opacity(0.11) : Color.black.opacity(0.065)
        let unselectedBorder: Color = dark ? Color.white.opacity(0.20) : Color.black.opacity(0.12)
        let unselectedInk: Color = dark ? Color.white.opacity(0.90) : Color(hex: "#1C1E26")
        let availableLanguages: [SourceLanguage] = {
            let langs = Set(app.visibleSources.map { app.sourceLanguage(for: $0) })
            return SourceLanguage.allCases.filter { langs.contains($0) }
        }()
        let filteredSources: [SourceManifest] = {
            guard let lang = languageFilter else { return app.visibleSources }
            let matched = app.visibleSources.filter { app.sourceLanguage(for: $0) == lang }
            return matched.isEmpty ? app.visibleSources : matched
        }()

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filteredSources, id: \.id) { src in
                    HomeSourceSwitcherPillButton(
                        src: src,
                        pillShape: pillShape,
                        unselectedFill: unselectedFill,
                        unselectedBorder: unselectedBorder,
                        unselectedInk: unselectedInk,
                        homePillNS: homePillNS,
                        onSelect: {
                            HapticTap.selection()
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
                                app.isMergedHome = false
                                app.setActiveHomeSource(src.id.rawValue)
                                selectedCategory = "Tất cả"
                                selectedUpstreamIDs = app.effectiveUpstreamIDs(for: src)
                                activeFilterTags.removeAll()
                                genreMatchAll = true
                                visibleSiteLimit = 8
                            }
                        },
                        onOpenSheet: { activeSheet = $0 }
                    )
                }

                ForEach(app.customMergeGroups) { group in
                    HomeMergeGroupSwitcherPillButton(
                        group: group,
                        pillShape: pillShape,
                        unselectedFill: unselectedFill,
                        unselectedBorder: unselectedBorder,
                        unselectedInk: unselectedInk,
                        homePillNS: homePillNS,
                        onSelect: {
                            HapticTap.selection()
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
                                app.activateMergeGroup(group)
                                app.isMergedHome = true
                                selectedCategory = "Tất cả"
                                selectedUpstreamIDs.removeAll()
                                activeFilterTags.removeAll()
                                genreMatchAll = true
                                visibleSiteLimit = 8
                            }
                            app.persistSoon()
                        }
                    )
                }

                if app.visibleSources.count >= 2 || app.isMergedHome {
                    HomeMergeTogglePillButton(
                        pillShape: pillShape,
                        unselectedFill: unselectedFill,
                        unselectedBorder: unselectedBorder,
                        homePillNS: homePillNS,
                        onOpenMergedConfig: { activeSheet = .mergedConfig }
                    )
                }

                if !app.allLiveTVChannels.isEmpty {
                    Button {
                        HapticTap.light()
                        activeSheet = .liveTVHub
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "tv")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                            Text("Truyền hình")
                                .font(.system(.caption, design: app.theme.uiTemplate.labelFontDesign).weight(.semibold))
                        }
                        .foregroundStyle(unselectedInk)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(minHeight: 44)
                        .background {
                            pillShape
                                .fill(unselectedFill)
                                .overlay(pillShape.strokeBorder(unselectedBorder, lineWidth: 0.75))
                        }
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                    .accessibilityLabel("Mở Truyền hình Trực tuyến")
                }

                if availableLanguages.count >= 2 {
                    Menu {
                        Button {
                            HapticTap.selection()
                            languageFilter = nil
                        } label: {
                            Label(
                                "Tất cả ngôn ngữ (\(app.visibleSources.count))",
                                systemImage: languageFilter == nil ? "checkmark" : "globe"
                            )
                        }
                        Divider()
                        ForEach(availableLanguages) { lang in
                            let count = app.visibleSources.filter { app.sourceLanguage(for: $0) == lang }.count
                            Button {
                                HapticTap.selection()
                                languageFilter = lang
                                if let firstMatch = app.visibleSources.first(where: { app.sourceLanguage(for: $0) == lang }),
                                   app.selectedHomeSource?.id != firstMatch.id {
                                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
                                        app.isMergedHome = false
                                        app.setActiveHomeSource(firstMatch.id.rawValue)
                                        selectedCategory = "Tất cả"
                                        selectedUpstreamIDs = app.effectiveUpstreamIDs(for: firstMatch)
                                        activeFilterTags.removeAll()
                                        genreMatchAll = true
                                        visibleSiteLimit = 8
                                    }
                                }
                            } label: {
                                Label(
                                    "\(lang.flag) \(lang.title) (\(count))",
                                    systemImage: languageFilter == lang ? "checkmark" : "circle"
                                )
                            }
                        }
                    } label: {
                        let isFiltering = languageFilter != nil
                        let tint = languageFilter.map { Color(hex: $0.tintHex) } ?? app.theme.filledAccentColor
                        HStack(spacing: 5) {
                            Text(languageFilter?.flag ?? "🌐")
                                .font(.caption)
                            Text(languageFilter?.shortCode ?? "Lọc ngữ")
                                .font(.system(.caption, design: app.theme.uiTemplate.labelFontDesign).weight(.semibold))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(isFiltering ? tint : unselectedInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .frame(minHeight: 44)
                        .background {
                            pillShape
                                .fill(isFiltering ? tint.opacity(0.16) : unselectedFill)
                                .overlay(pillShape.strokeBorder(isFiltering ? tint.opacity(0.55) : unselectedBorder, lineWidth: 0.75))
                        }
                    }
                    .accessibilityLabel("Lọc nguồn theo ngôn ngữ")
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct HomeSourceSwitcherPillButton: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let src: SourceManifest
    let pillShape: MeineThemeShape
    let unselectedFill: Color
    let unselectedBorder: Color
    let unselectedInk: Color
    let homePillNS: Namespace.ID
    let onSelect: () -> Void
    let onOpenSheet: (HomeSheet) -> Void

    var body: some View {
        let isSelected = !app.isMergedHome && app.selectedHomeSource?.id == src.id
        let accent = src.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
        let selectedInk = src.design?.accentHex.map { Color.contrastingInk(forHex: $0) } ?? app.theme.filledAccentInkColor
        let sym = src.design?.iconSymbol ?? (src.catalog.first?.symbol ?? "antenna.radiowaves.left.and.right")
        let activeSiteIDs = isSelected ? app.effectiveUpstreamIDs(for: src) : []
        let lang = app.sourceLanguage(for: src, activeUpstreamIDs: activeSiteIDs)
        let langTint = Color(hex: lang.tintHex)
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Image(systemName: sym)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSelected ? selectedInk : accent)
                Text(src.name)
                    .font(.system(.caption, design: app.theme.uiTemplate.labelFontDesign).weight(isSelected ? .bold : .medium))
                    .lineLimit(1)
                Text(lang == .multi ? "🌐" : "\(lang.flag) \(lang.shortCode)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? selectedInk.opacity(0.92) : langTint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        (isSelected ? selectedInk.opacity(0.18) : langTint.opacity(0.14)),
                        in: Capsule()
                    )
            }
            .foregroundStyle(isSelected ? selectedInk : unselectedInk)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .background {
                if isSelected {
                    if reduceMotion {
                        pillShape.fill(accent)
                    } else {
                        pillShape.fill(accent)
                            .matchedGeometryEffect(id: "homeActivePill", in: homePillNS)
                    }
                } else {
                    pillShape
                        .fill(unselectedFill)
                        .overlay(pillShape.strokeBorder(unselectedBorder, lineWidth: 0.75))
                }
            }
        }
        .buttonStyle(TactileCardButtonStyle())
        .contextMenu {
            Menu {
                Button {
                    HapticTap.selection()
                    app.setSourceLanguage(nil, for: src.id)
                } label: {
                    Label("Tự nhận diện", systemImage: app.sourceRuntimeByID[src.id.rawValue]?.preferredLanguage == nil ? "checkmark" : "sparkles")
                }
                Divider()
                ForEach(SourceLanguage.allCases) { item in
                    Button {
                        HapticTap.selection()
                        app.setSourceLanguage(item, for: src.id)
                    } label: {
                        Label("\(item.flag) \(item.title)", systemImage: lang == item ? "checkmark" : "globe")
                    }
                }
            } label: {
                Label("Ngôn ngữ nguồn (\(lang.title))", systemImage: "globe")
            }
            Button {
                HapticTap.light()
                onOpenSheet(.designStudio(src))
            } label: {
                Label("Bố cục & Sắp xếp UI", systemImage: "rectangle.3.group")
            }
            Button {
                HapticTap.light()
                onOpenSheet(.manageSource(src.id))
            } label: {
                Label("Quản lý & cập nhật nguồn", systemImage: "slider.horizontal.3")
            }
        }
        .accessibilityLabel("Nguồn \(src.name), ngôn ngữ \(lang.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct HomeMergeGroupSwitcherPillButton: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let group: CustomSourceMergeGroup
    let pillShape: MeineThemeShape
    let unselectedFill: Color
    let unselectedBorder: Color
    let unselectedInk: Color
    let homePillNS: Namespace.ID
    let onSelect: () -> Void

    var body: some View {
        let isGroupSelected = app.isMergedHome && app.activeMergeGroupID == group.id
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up")
                    .font(.caption.weight(.semibold))
                Text(group.name)
                    .font(.system(.caption, design: app.theme.uiTemplate.labelFontDesign).weight(isGroupSelected ? .bold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isGroupSelected ? app.theme.filledAccentInkColor : unselectedInk)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .background {
                if isGroupSelected {
                    if reduceMotion {
                        pillShape.fill(app.theme.filledAccentColor)
                    } else {
                        pillShape.fill(app.theme.filledAccentColor)
                            .matchedGeometryEffect(id: "homeActivePill", in: homePillNS)
                    }
                } else {
                    pillShape
                        .fill(unselectedFill)
                        .overlay(pillShape.strokeBorder(unselectedBorder, lineWidth: 0.75))
                }
            }
        }
        .buttonStyle(TactileCardButtonStyle())
        .accessibilityLabel("Nhóm gộp \(group.name)")
        .accessibilityAddTraits(isGroupSelected ? .isSelected : [])
    }
}

private struct HomeMergeTogglePillButton: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let pillShape: MeineThemeShape
    let unselectedFill: Color
    let unselectedBorder: Color
    let homePillNS: Namespace.ID
    let onOpenMergedConfig: () -> Void

    var body: some View {
        let hasActiveGroup = app.activeMergeGroupID != nil && app.customMergeGroups.contains(where: { $0.id == app.activeMergeGroupID })
        let on = app.isMergedHome && !hasActiveGroup
        Button {
            let hasExplicitConfig = !app.mergedSourceIDs.isEmpty || !app.customMergeGroups.isEmpty
            if on || (!hasExplicitConfig && !app.isMergedHome) {
                HapticTap.light()
                onOpenMergedConfig()
            } else {
                HapticTap.selection()
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
                    app.activeMergeGroupID = nil
                    app.isMergedHome = true
                }
                app.persistSoon()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.caption.weight(.semibold))
                Text("Gộp")
                    .font(.system(.caption, design: app.theme.uiTemplate.labelFontDesign).weight(on ? .bold : .medium))
            }
            .foregroundStyle(on ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .background {
                if on {
                    if reduceMotion {
                        pillShape.fill(app.theme.filledAccentColor)
                    } else {
                        pillShape.fill(app.theme.filledAccentColor)
                            .matchedGeometryEffect(id: "homeActivePill", in: homePillNS)
                    }
                } else {
                    pillShape
                        .fill(unselectedFill)
                        .overlay(pillShape.strokeBorder(unselectedBorder, lineWidth: 0.75))
                }
            }
        }
        .buttonStyle(TactileCardButtonStyle())
        .contextMenu {
            Button {
                HapticTap.light()
                onOpenMergedConfig()
            } label: {
                Label("Tuỳ chọn nhóm gộp", systemImage: "slider.horizontal.3")
            }
        }
        .accessibilityLabel("Gộp nhiều nguồn")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct HomeSheetRouterView: View {
    @EnvironmentObject private var app: AppModel
    let sheet: HomeSheet
    @Binding var activeSheet: HomeSheet?
    @Binding var homePath: [Route]
    let selectedUpstreamIDs: Set<String>
    let genreMatchAll: Bool
    let currentSelectedGenres: (SourceManifest, Set<String>) -> [SourceGenre]
    let onApplySiteSelection: (SourceManifest, Set<String>) -> Void
    let onApplyGenreSelection: (SourceManifest, Set<String>, [SourceGenre], Bool) -> Void

    var body: some View {
        switch sheet {
        case .addSource:
            SourceImportSheet()
        case .designStudio(let src):
            SourceDesignStudioSheet(source: app.source(byID: src.id) ?? src)
        case .manageSource(let sid):
            CompatNavigationStack {
                SourceDetailManagementView(sourceID: sid, isPresentedInSheet: true)
            }
        case .mergedConfig:
            MergedHubConfigSheet()
        case .createPlaylist:
            CreateCollectionSheet()
        case .addToPlaylist(let sid, let item):
            AddToPlaylistSheet(sourceID: sid, item: item)
        case .theme:
            DrawerChrome { MeineAppearanceStudioView(showTitleHeader: true) }
                .compatPresentationDetents([.medium, .large])
                .compatPresentationBackgroundInteractionMedium()
                .compatPresentationDragIndicator(.visible)
                .meineSheetPresentation()
        case .sitePicker(let sid):
            let currentUps = app.source(byID: sid).map { src in
                let valid = Set(src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: sid)).map(\.id))
                let inter = selectedUpstreamIDs.intersection(valid)
                return inter.isEmpty ? app.effectiveUpstreamIDs(for: src) : inter
            } ?? selectedUpstreamIDs
            SourceSitePickerSheet(
                sourceID: sid,
                initialUpstreamIDs: currentUps,
                onOpenWebView: { webURL, title in
                    activeSheet = nil
                    Task { @MainActor in
                        try? await Task.compatSleep(milliseconds: 220)
                        activeSheet = .webView(webURL, title, sid)
                    }
                }
            ) { committedIDs in
                if let src = app.source(byID: sid) {
                    onApplySiteSelection(src, committedIDs)
                }
            }
            .compatPresentationDetents([.medium, .large])
            .compatPresentationDragIndicator(.visible)
            .meineSheetPresentation()
        case .genrePicker(let sid):
            if let src = app.source(byID: sid) {
                let valid = Set(src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: sid)).map(\.id))
                let activeIDs = {
                    let inter = selectedUpstreamIDs.intersection(valid)
                    return inter.isEmpty ? app.effectiveUpstreamIDs(for: src) : inter
                }()
                let liveGenres = currentSelectedGenres(src, activeIDs)
                SourceGenrePickerSheet(
                    sourceID: sid,
                    activeUpstreamIDs: activeIDs,
                    initialSelectedGenres: liveGenres,
                    initialMatchAll: genreMatchAll
                ) { committedGenres, matchAll in
                    onApplyGenreSelection(src, activeIDs, committedGenres, matchAll)
                }
                .compatPresentationDetents([.medium, .large])
                .compatPresentationDragIndicator(.visible)
                .meineSheetPresentation()
            }
        case .webView(let url, let title, let sid):
            SourceWebViewSheet(url: url, title: title) {
                Task {
                    SharedDeadHostCache.shared.clearAll()
                    ParkJSRuntimeHost.shared.clearTransientResponseCache()
                    await BrowsePageCache.shared.clear(sourceID: sid.rawValue)
                    await SourceGenreCache.shared.clear(sourceID: sid.rawValue)
                    let effectiveUps: Set<String> = {
                        guard let src = app.source(byID: sid) else { return selectedUpstreamIDs }
                        let valid = Set(src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: sid)).map(\.id))
                        let scoped = selectedUpstreamIDs.intersection(valid)
                        return scoped.isEmpty ? app.effectiveUpstreamIDs(for: src) : scoped
                    }()
                    if let src = app.source(byID: sid),
                       UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: app.effectiveShowNSFW(for: src.id), upstreamIDs: effectiveUps) {
                        await app.loadBrowseTabAndWait(sourceID: sid, upstreamIDs: effectiveUps, reset: true, forceNetworkRefresh: true)
                    } else {
                        await app.rehydrateSource(sid, force: true, upstreamIDs: effectiveUps)
                    }
                }
            }
        case .keiyoushiBrowser(let repo, let targetSourceID):
            KeiyoushiRepoBrowserSheet(
                repo: repo,
                targetMergeSourceID: targetSourceID ?? app.defaultKeiyoushiMergeTargetID()
            ) { shouldCloseAll in
                if shouldCloseAll {
                    activeSheet = nil
                }
            }
        case .liveTVHub:
            LiveTVHubView { sid, channel in
                activeSheet = nil
                Task { @MainActor in
                    await Task.yield()
                    homePath.append(Route.item(sid.rawValue, channel.id, nil))
                }
            }
        case .reverseImageSearch:
            ReverseImageSearchView()
        case .personalSourceEditor(let sid):
            PersonalSourceBuilderSheet(existingSourceID: sid)
        case .musicWidgetStudio(let editing):
            MusicWidgetStudioSheet(editingWidget: editing)
        case .toolsHub:
            CompatNavigationStack {
                MeineToolsHubBuilder.makeView(embedInNavigationStack: false)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Đóng") { activeSheet = nil }
                        }
                    }
            }
            .compatPresentationDragIndicator(.visible)
        }
    }
}

private struct HomeOptionsMenuView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let source: SourceManifest?
    let selectedUpstreamIDs: Set<String>
    @Binding var refreshingSourceID: SourceID?
    @Binding var activeSheet: HomeSheet?

    var body: some View {
        Menu {
            if let source {
                let includeNSFW = app.effectiveShowNSFW(for: source.id)
                let siteName: String = {
                    if selectedUpstreamIDs.count == 1, let uid = selectedUpstreamIDs.first {
                        return source.browsableUpstreams(includeNSFW: includeNSFW).first(where: { $0.id == uid })?.displayTitle ?? source.name
                    }
                    return source.name
                }()
                let isLocalBookmarked = app.localBookmarks.contains(where: { $0.sourceIDRaw == source.id.rawValue })

                if source.hasDynamicUpstream {
                    Button {
                        HapticTap.light()
                        refreshingSourceID = source.id
                        let activeUps = source.browsableUpstreams(includeNSFW: includeNSFW)
                        let validUps = Set(activeUps.map(\.id))
                        let scoped = selectedUpstreamIDs.intersection(validUps)
                        let effectiveUps = scoped.isEmpty ? app.effectiveUpstreamIDs(for: source) : scoped
                        Task {
                            await BrowsePageCache.shared.clear(sourceID: source.id.rawValue)
                            await SourceGenreCache.shared.clear(sourceID: source.id.rawValue)
                            if UpstreamRunner.supportsBrowseTabs(for: source, includeNSFW: includeNSFW, upstreamIDs: effectiveUps) {
                                await app.loadBrowseTabAndWait(sourceID: source.id, upstreamIDs: effectiveUps, reset: true, forceNetworkRefresh: true)
                            } else {
                                await app.rehydrateSource(source.id, force: true, upstreamIDs: effectiveUps)
                            }
                            refreshingSourceID = nil
                            app.showHUD("Đã làm mới \(source.name)")
                        }
                    } label: {
                        Label("Làm mới nguồn", systemImage: "arrow.clockwise")
                    }
                } else if isLocalBookmarked {
                    Button {
                        HapticTap.light()
                        refreshingSourceID = source.id
                        Task {
                            _ = await app.rescanLocalSource(source.id)
                            refreshingSourceID = nil
                        }
                    } label: {
                        Label("Quét lại thư mục", systemImage: "folder.badge.gearshape")
                    }
                }
                if selectedUpstreamIDs.count <= 1, let webURL = UpstreamRunner.webURL(forSource: source, upstreamID: selectedUpstreamIDs.first) {
                    Button {
                        HapticTap.light()
                        activeSheet = .webView(webURL, siteName, source.id)
                    } label: {
                        Label("Mở trang nguồn (WebView)", systemImage: "globe")
                    }
                }
                Button {
                    HapticTap.light()
                    activeSheet = .designStudio(source)
                } label: {
                    Label("Bố cục & Sắp xếp UI nguồn", systemImage: "rectangle.3.group")
                }
                Button {
                    HapticTap.light()
                    activeSheet = .manageSource(source.id)
                } label: {
                    Label("Quản lý & cập nhật nguồn", systemImage: "slider.horizontal.3")
                }
                Divider()
            } else if app.isMergedHome {
                Button {
                    HapticTap.light()
                    activeSheet = .mergedConfig
                } label: {
                    Label("Tuỳ chọn nhóm gộp", systemImage: "slider.horizontal.3")
                }
            }

            Button {
                HapticTap.light()
                Task {
                    await ClipboardAutoImportCoordinator.shared.pasteAndImportManually(app: app)
                }
            } label: {
                Label("Dán nguồn từ bộ nhớ tạm", systemImage: "doc.on.clipboard.fill")
            }

            Button {
                HapticTap.light()
                activeSheet = .reverseImageSearch
            } label: {
                Label("Tìm kiếm bằng hình ảnh", systemImage: "camera.viewfinder")
            }

            Button {
                HapticTap.light()
                if !app.hiddenRootTabs.contains(.tools) {
                    app.activeRootTab = MeineRootTab.tools.legacyTag
                } else {
                    activeSheet = .toolsHub
                }
            } label: {
                Label("Hộp Công cụ Offline", systemImage: "wrench.and.screwdriver")
            }

            Menu {
                ForEach(HomeCardLayoutMode.allCases) { mode in
                    Button {
                        HapticTap.selection()
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                            app.theme.uiStudio.homeCardLayout = mode
                        }
                        app.persistSoon()
                    } label: {
                        if app.theme.uiStudio.homeCardLayout == mode {
                            Label(mode.title, systemImage: "checkmark")
                        } else {
                            Label(mode.title, systemImage: mode.symbol)
                        }
                    }
                }
            } label: {
                Label("Bố cục trang chủ", systemImage: app.theme.uiStudio.homeCardLayout.symbol)
            }

            Button {
                HapticTap.light()
                activeSheet = .theme
            } label: {
                Label("Giao diện", systemImage: "paintpalette")
            }
        } label: {
            Group {
                if let source, refreshingSourceID == source.id {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 44, height: 44)
                } else {
                    MeineToolbarIconLabel(systemName: "ellipsis.circle")
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(source.map { "Tùy chọn nguồn \($0.name)" } ?? "Tùy chọn giao diện & nguồn")
    }
}

private struct HomeRouteDestinationView: View {
    @EnvironmentObject private var app: AppModel
    let route: Route
    @Binding var homePath: [Route]
    let selectedUpstreamIDs: Set<String>

    var body: some View {
        switch route {
        case .item(let source, let item, let chapterIdx):
            let sid = SourceID(rawValue: source)
            if (app.source(byID: sid) != nil || sid == AppModel.cloudTransientSourceID || app.downloads.isDownloaded(sourceID: sid, itemID: item)),
               let found = app.item(sourceID: sid, itemID: item) {
                PlayerHost(sourceID: sid, item: found, initialChapterIndex: chapterIdx)
            } else {
                MissingView()
            }
        case .work(let source, let workID):
            if let sid = app.sources.first(where: { $0.id.rawValue == source })?.id {
                WorkDetailView(sourceID: sid, workID: workID) { s, it, chIdx in
                    homePath.append(Route.item(s.rawValue, it.id, chIdx))
                }
            } else {
                MissingView()
            }
        case .collection(let collectionID):
            if let col = app.visibleCollections.first(where: { $0.id == collectionID }) {
                CollectionDetailView(collection: col)
            } else {
                MissingView()
            }
        case .genre(let name, let kind, let sourceIDRaw):
            let sid = sourceIDRaw.map(SourceID.init(rawValue:))
            let scopedUps: Set<String> = {
                guard let sid, sid == app.selectedHomeSource?.id else { return [] }
                return selectedUpstreamIDs
            }()
            GenreExploreView(
                genreName: name,
                initialKind: kind,
                initialSourceID: sid,
                initialUpstreamIDs: scopedUps
            )
        case .creator(let name, let role, let kind, let sourceIDRaw, let upstreamID):
            CreatorExploreView(
                creatorName: name,
                role: role,
                initialKind: kind,
                initialSourceID: sourceIDRaw.map(SourceID.init(rawValue:)),
                initialUpstreamID: upstreamID
            )
        }
    }
}

private struct HomeEmptyStateView: View {
    @EnvironmentObject private var app: AppModel
    @Binding var activeSheet: HomeSheet?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 42, weight: .ultraLight))
                .foregroundStyle(app.theme.secondaryInkColor)
            Text("Chưa có nguồn nào")
                .font(.headline)
                .foregroundStyle(app.theme.inkColor)
            HStack(spacing: 10) {
                MeineActionButton(title: "Thêm nguồn", systemImage: "plus", prominent: true) {
                    activeSheet = .addSource
                }
                MeineActionButton(title: "Dán từ bộ nhớ tạm", systemImage: "doc.on.clipboard", prominent: false) {
                    Task {
                        await ClipboardAutoImportCoordinator.shared.pasteAndImportManually(app: app)
                    }
                }
            }
            .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

private struct HomeTrackContextMenuView: View {
    @EnvironmentObject private var app: AppModel
    let sourceID: SourceID
    let item: CatalogItem
    var work: CatalogWork? = nil
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        SourceDownloadContextMenuItems(sourceID: sourceID, item: item, work: work)
        if item.kind == .music {
            Button {
                onAddToPlaylist(sourceID, item)
            } label: {
                Label("Thêm vào Playlist", systemImage: "text.badge.plus")
            }
        }
        Button {
            app.toggleVault(sourceID: sourceID, item: item)
        } label: {
            Label(
                app.inVault(sourceID: sourceID, item: item) ? "Bỏ lưu" : "Lưu",
                systemImage: app.inVault(sourceID: sourceID, item: item) ? "bookmark.slash" : "bookmark"
            )
        }
    }
}

// MARK: - Isolated Per-Source Space (100% Creative Source-Owner Layouts, Zero Duplication)

private struct HomeIsolatedSourceView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let viewportWidth: CGFloat
    @Binding var selectedUpstreamIDs: Set<String>
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>
    let genreMatchAll: Bool
    @Binding var visibleSiteLimit: Int
    let actions: HomeSourceActions

    var body: some View {
        let includeNSFW = app.effectiveShowNSFW(for: source.id)
        let activeUps = source.browsableUpstreams(includeNSFW: includeNSFW)
        let validUpIDs = Set(activeUps.map(\.id))
        let activeUpstreamIDs: Set<String> = {
            guard activeUps.count > 1 else { return [] }
            let inter = selectedUpstreamIDs.intersection(validUpIDs)
            return inter.isEmpty ? app.effectiveUpstreamIDs(for: source) : inter
        }()
        let singleSelectedUpstreamID: String? = (activeUpstreamIDs.count == 1) ? activeUpstreamIDs.first : nil
        let activeSiteName: String? = {
            if activeUpstreamIDs.count == 1, let uid = singleSelectedUpstreamID {
                return activeUps.first(where: { $0.id == uid })?.displayTitle
            }
            if activeUpstreamIDs.count > 1 {
                return "\(activeUpstreamIDs.count) trang đã chọn"
            }
            return nil
        }()
        let accent = source.design?.usableAccentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
        let preferredLayout = source.design?.defaultLayout ?? "auto"
        let headerStyle = source.design?.headerStyle ?? "floating"

        let upstreamIndex = app.worksByUpstream(for: source)
        let scopedAllWorks: [CatalogWork] = {
            if activeUpstreamIDs.isEmpty {
                return app.groupedWorks(for: source)
            }
            if let uid = singleSelectedUpstreamID {
                return upstreamIndex.byUpstream[uid] ?? []
            }
            var out: [CatalogWork] = []
            var seen = Set<String>()
            for up in activeUps where activeUpstreamIDs.contains(up.id) {
                for w in (upstreamIndex.byUpstream[up.id] ?? []) where seen.insert(w.id).inserted {
                    out.append(w)
                }
            }
            return out
        }()
        let scopedCatalogCount: Int = activeUpstreamIDs.isEmpty ? source.catalog.count : scopedAllWorks.count

        let metrics = app.homeMetrics(for: source)
        let musicItems: [CatalogItem] = {
            guard !activeUpstreamIDs.isEmpty else { return metrics.musicItems }
            return metrics.musicItems.filter { item in
                activeUpstreamIDs.contains { uid in AppModel.itemMatchesUpstream(item, upstreamID: uid) }
            }
        }()
        let isMusicFocused = !musicItems.isEmpty && Double(musicItems.count) / Double(max(scopedCatalogCount, 1)) >= 0.6
        let isDefaultSingleSite = activeUps.count <= 1 || (activeUps.first.map { activeUpstreamIDs == Set([$0.id]) } ?? false)
        let usesSDUI = isDefaultSingleSite && source.home != nil && (preferredLayout == "auto" || preferredLayout == "sdui")
        let hasHeroBanner = (source.design?.heroBannerURL?.isEmpty == false) && headerStyle == "heroBanner"
        let showExternalHeroBanner = hasHeroBanner && !(usesSDUI && metrics.sduiHasHero) && isDefaultSingleSite
        let showExternalContinue = !(usesSDUI && metrics.sduiHasContinueRail)
        let heroBannerURL = showExternalHeroBanner ? source.design?.heroBannerURL : nil
        let workByItemID = app.workByItemID(for: source)
        let foldedFilterTags = Set(activeFilterTags.map { GenreSlugHelper.canonicalKey($0) }.filter { !$0.isEmpty })
        let shortsItems: [CatalogItem] = metrics.shortsItems.filter { item in
            if !activeUpstreamIDs.isEmpty, !activeUpstreamIDs.contains(where: { uid in AppModel.itemMatchesUpstream(item, upstreamID: uid) }) {
                return false
            }
            if let w = workByItemID[item.id], metrics.featuredWorkIDs.contains(w.id) { return false }
            if let heroBannerURL, !heroBannerURL.isEmpty, item.coverURL == heroBannerURL { return false }
            if !foldedFilterTags.isEmpty {
                let itemKeys = Set((item.tags + item.genres).map { GenreSlugHelper.canonicalKey($0) })
                if genreMatchAll {
                    if !foldedFilterTags.isSubset(of: itemKeys) { return false }
                } else if foldedFilterTags.isDisjoint(with: itemKeys) {
                    return false
                }
            }
            return true
        }
        let showExternalShorts = !shortsItems.isEmpty && !(usesSDUI && metrics.sduiHasShorts) && (selectedCategory == "Tất cả" || selectedCategory == "Shorts")

        let supportsBrowse = UpstreamRunner.supportsBrowseTabs(for: source, includeNSFW: includeNSFW, upstreamIDs: activeUpstreamIDs)
        let browseState = supportsBrowse ? app.browseState(for: source.id, upstreamIDs: activeUpstreamIDs) : SourceBrowseState()
        let firstSelectedUpstreamID = singleSelectedUpstreamID ?? activeUps.first(where: { activeUpstreamIDs.contains($0.id) })?.id
        let siteWebURL = UpstreamRunner.webURL(forSource: source, upstreamID: firstSelectedUpstreamID)
        let localGenres = isMusicFocused ? [] : app.availableGenres(sourceID: source.id, upstreamIDs: activeUpstreamIDs)
        let isMangaSourceBar: Bool = source.id.rawValue == "meine.manga.verified-bundle"
            || source.id.rawValue == "keiyoushi.meine.manga"
            || source.upstreams.contains(where: {
                ($0.kind == .wpManga || $0.kind == .mangadex || $0.kind == .cuutruyen || $0.kind == .otruyen)
                    && ($0.config["isAnime"]?.bool != true && $0.config["defaultKind"]?.string != "cinema")
            })
        let showUnifiedBar = activeUps.count > 1 || supportsBrowse || isMangaSourceBar || localGenres.count >= 2 || !activeFilterTags.isEmpty || !activeUpstreamIDs.isEmpty

        let combinedKinds: Set<MediaKind> = {
            var set = Set(scopedAllWorks.map(\.kind))
            for w in browseState.works { set.insert(w.kind) }
            return set
        }()
        let scopedActiveUpstreams: [UpstreamDescriptor] = source.activeUpstreams(includeNSFW: includeNSFW).filter { up in
            activeUpstreamIDs.isEmpty || activeUpstreamIDs.contains(up.id)
        }
        let detectedDomain = SourceDomainDetector.detect(
            source: source,
            activeUpstreams: scopedActiveUpstreams.isEmpty ? nil : scopedActiveUpstreams
        )
        let isSpokenAudioSource = detectedDomain == .spokenAudio
            || source.defaultAudioMode?.lowercased() == "spokenword"
        let isMusicSourceShelf = !isSpokenAudioSource && (
            detectedDomain == .music
                || isMusicFocused
                || scopedActiveUpstreams.contains(where: { $0.kind == .meineMusic })
                || selectedCategory == "Nhạc"
        )
        let quickShortLaunchItem: CatalogItem? = shortsItems.first
            ?? browseState.items.first(where: { $0.kind == .shorts })
            ?? scopedAllWorks.first(where: { $0.kind == .shorts })?.primaryItem

        let usingLiveBrowse = supportsBrowse && (
            !browseState.items.isEmpty
                || browseState.isLoading
                || browseState.errorMessage != nil
                || !browseState.selectedGenres.isEmpty
        )
        let rawBrowseWorks = browseState.works
        let browseWorks: [CatalogWork] = {
            guard selectedCategory != "Tất cả" else { return rawBrowseWorks }
            switch selectedCategory {
            case "Phim":
                return rawBrowseWorks.filter { $0.kind == .cinema || $0.kind == .shortFilm }
            case "Shorts":
                return rawBrowseWorks.filter { $0.kind == .shorts }
            case "Truyện tranh":
                return rawBrowseWorks.filter { $0.kind == .manga }
            case "Tiểu thuyết":
                return rawBrowseWorks.filter { $0.kind == .novel }
            case "Nhạc":
                return rawBrowseWorks.filter { $0.kind == .music }
            default:
                return rawBrowseWorks
            }
        }()
        let isFocusedLiveFilter = selectedCategory != "Tất cả"
            || !browseState.selectedGenres.isEmpty
            || !activeFilterTags.isEmpty
        let hasFilter = (selectedCategory != "Tất cả") || !activeFilterTags.isEmpty
        let isMultiSiteStaticOverview = activeUps.count > 1 && (activeUpstreamIDs.isEmpty || activeUpstreamIDs.count >= 2)
        let excludeInlineShorts = showExternalShorts && selectedCategory == "Tất cả" && isMultiSiteStaticOverview
        let baseStaticWorks = excludeInlineShorts
            ? scopedAllWorks.filter { $0.kind != .shorts }
            : scopedAllWorks
        let groupedWorks = hasFilter ? actions.filteredWorks(baseStaticWorks) : baseStaticWorks
        let usesCustomHomeSDUI = (source.home != nil) && usesSDUI && activeFilterTags.isEmpty && selectedCategory == "Tất cả"
        let editorialHandlesLive = usingLiveBrowse && !(browseState.errorMessage != nil && browseState.items.isEmpty) && !browseWorks.isEmpty
        let editorialHandlesStatic = !usingLiveBrowse && !usesCustomHomeSDUI && !scopedAllWorks.isEmpty && !groupedWorks.isEmpty && !isMultiSiteStaticOverview && preferredLayout != "editorial"
        let editorialHandlesContinue = editorialHandlesLive || editorialHandlesStatic
        let upstreamSig = activeUpstreamIDs.sorted().joined(separator: ",")

        VStack(alignment: .leading, spacing: 0) {
            if showUnifiedBar {
                HomeUnifiedSourceControlBarView(
                    source: source,
                    upstreams: activeUps,
                    activeUpstreamIDs: activeUpstreamIDs,
                    browseState: browseState,
                    supportsBrowse: supportsBrowse,
                    siteName: activeSiteName,
                    webURL: siteWebURL,
                    accent: accent,
                    activeFilterTags: $activeFilterTags,
                    genreMatchAll: genreMatchAll,
                    actions: actions
                )
                .padding(.bottom, 14)
            }

            if source.isPersonal || combinedKinds.count >= 2 {
                HomePersonalCategoryBarView(
                    source: source,
                    combinedKinds: combinedKinds,
                    accent: accent,
                    selectedCategory: $selectedCategory,
                    onEditPersonalSource: { actions.openSheet(.personalSourceEditor(source.id)) }
                )
                .padding(.bottom, 14)
            }

            if isMusicSourceShelf {
                let fallbackTrack = musicItems.first
                    ?? browseState.items.first(where: { $0.kind == .music })
                    ?? scopedAllWorks.first(where: { $0.kind == .music })?.primaryItem
                MusicWidgetHomeShelfView(
                    fallbackSourceID: source.id,
                    fallbackItem: fallbackTrack,
                    accent: accent,
                    onOpenStudio: { editing in
                        actions.openSheet(.musicWidgetStudio(editing))
                    }
                )
                .padding(.bottom, 16)
            }

            if let firstShort = quickShortLaunchItem,
               (selectedCategory == "Tất cả" || selectedCategory == "Shorts") {
                HomeQuickShortsLaunchButtonView(accent: accent) {
                    actions.openRoute(Route.item(source.id.rawValue, firstShort.id, nil))
                }
                .padding(.bottom, 16)
            }

            if showExternalHeroBanner, let bannerURL = source.design?.heroBannerURL {
                HomeSourceHeroBannerView(source: source, urlString: bannerURL, workCount: scopedAllWorks.count, accent: accent)
                    .padding(.bottom, 18)
            }

            if showExternalContinue && !editorialHandlesContinue {
                ContinueRibbonSection(allowedIDs: [source.id], accent: accent)
                    .padding(.bottom, 18)
            }

            if showExternalShorts && !(editorialHandlesContinue && detectedDomain == .shorts) {
                HomeShortsPosterStripView(
                    source: source,
                    items: shortsItems,
                    accent: accent,
                    onAddToPlaylist: { sid, it in actions.openSheet(.addToPlaylist(sid, it)) }
                )
                .padding(.bottom, 18)
            }

            if !usingLiveBrowse {
                SourceHydratingBanner(
                    sourceID: source.id.rawValue,
                    isCatalogEmpty: scopedCatalogCount == 0 && browseState.items.isEmpty,
                    isBrowseLoading: browseState.isLoading,
                    activeUpstreamIDs: activeUpstreamIDs,
                    accent: accent,
                    onOpenWebView: siteWebURL.map { url in
                        { actions.openSheet(.webView(url, activeSiteName ?? source.name, source.id)) }
                    }
                )
                .padding(.bottom, 18)
            }

            if usingLiveBrowse {
                HomeLiveBrowseSectionView(
                    source: source,
                    activeUpstreamIDs: activeUpstreamIDs,
                    activeSiteName: activeSiteName,
                    siteWebURL: siteWebURL,
                    browseState: browseState,
                    browseWorks: browseWorks,
                    viewportWidth: viewportWidth,
                    accent: accent,
                    isFocusedLiveFilter: isFocusedLiveFilter,
                    upstreamSig: upstreamSig,
                    showExternalContinue: showExternalContinue,
                    actions: actions
                )
            } else if let home = source.home, usesSDUI && activeFilterTags.isEmpty && selectedCategory == "Tất cả" {
                if !source.catalog.isEmpty {
                    SDUIView(
                        node: home,
                        source: source,
                        containerWidth: viewportWidth,
                        selectedCategory: $selectedCategory,
                        activeFilterTags: $activeFilterTags,
                        onOpenFilter: { _ in
                            app.loadGenresIfNeeded(sourceID: source.id, upstreamIDs: activeUpstreamIDs)
                            actions.openSheet(.genrePicker(source.id))
                        },
                        onAddToPlaylist: { sid, item in
                            actions.openSheet(.addToPlaylist(sid, item))
                        }
                    )
                    .padding(.bottom, 18)
                }
            } else if !scopedAllWorks.isEmpty {
                HomeStaticSourceSectionView(
                    source: source,
                    activeUps: activeUps,
                    activeUpstreamIDs: activeUpstreamIDs,
                    upstreamIndex: upstreamIndex,
                    scopedAllWorks: scopedAllWorks,
                    groupedWorks: groupedWorks,
                    metrics: metrics,
                    musicItems: musicItems,
                    isMusicFocused: isMusicFocused,
                    isDefaultSingleSite: isDefaultSingleSite,
                    showExternalHeroBanner: showExternalHeroBanner,
                    showExternalShorts: showExternalShorts,
                    showExternalContinue: showExternalContinue,
                    editorialHandlesStatic: editorialHandlesStatic,
                    isMultiSiteStaticOverview: isMultiSiteStaticOverview,
                    excludeInlineShorts: excludeInlineShorts,
                    hasFilter: hasFilter,
                    preferredLayout: preferredLayout,
                    headerStyle: headerStyle,
                    upstreamSig: upstreamSig,
                    viewportWidth: viewportWidth,
                    accent: accent,
                    visibleSiteLimit: $visibleSiteLimit,
                    actions: actions
                )
            }
        }
    }
}

private struct HomePersonalCategoryBarView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let source: SourceManifest
    let combinedKinds: Set<MediaKind>
    let accent: Color
    @Binding var selectedCategory: String
    let onEditPersonalSource: () -> Void

    var body: some View {
        let catPairs: [(label: String, symbol: String)] = {
            var out: [(String, String)] = [("Tất cả", "square.grid.2x2.fill")]
            if combinedKinds.contains(.cinema) || combinedKinds.contains(.shortFilm) { out.append(("Phim", "film.fill")) }
            if combinedKinds.contains(.shorts) { out.append(("Shorts", "play.rectangle.on.rectangle.fill")) }
            if combinedKinds.contains(.manga) { out.append(("Truyện tranh", "book.pages.fill")) }
            if combinedKinds.contains(.novel) { out.append(("Tiểu thuyết", "text.book.closed.fill")) }
            if combinedKinds.contains(.music) { out.append(("Nhạc", "music.note")) }
            return out
        }()
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if source.isPersonal {
                    Button {
                        HapticTap.light()
                        onEditPersonalSource()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus.circle.fill")
                                .font(.caption.weight(.bold))
                            Text("Thêm nguồn")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(accent, in: app.theme.pillShape())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                ForEach(catPairs, id: \.label) { entry in
                    let picked = selectedCategory == entry.label
                    Button {
                        HapticTap.selection()
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                            selectedCategory = entry.label
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: entry.symbol)
                                .font(.caption2.weight(.semibold))
                            Text(entry.label)
                                .font(.caption.weight(picked ? .bold : .medium))
                        }
                        .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(
                            picked ? AnyShapeStyle(accent) : AnyShapeStyle(app.theme.chipUnselectedFill),
                            in: app.theme.pillShape()
                        )
                        .overlay(
                            app.theme.pillShape()
                                .strokeBorder(picked ? Color.clear : app.theme.chipBorderColor, lineWidth: 0.7)
                        )
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct HomeQuickShortsLaunchButtonView: View {
    @EnvironmentObject private var app: AppModel
    let accent: Color
    let onLaunch: () -> Void

    var body: some View {
        Button {
            HapticTap.medium()
            onLaunch()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(accent.opacity(0.18))
                        .frame(width: 36, height: 36)
                    Image(systemName: "play.rectangle.on.rectangle.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lướt Shorts ngay")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius + 4, border: accent.opacity(0.35))
        }
        .buttonStyle(TactileCardButtonStyle(pressScale: 0.98))
    }
}

private struct HomeLiveBrowseSectionView: View {
    let source: SourceManifest
    let activeUpstreamIDs: Set<String>
    let activeSiteName: String?
    let siteWebURL: URL?
    let browseState: SourceBrowseState
    let browseWorks: [CatalogWork]
    let viewportWidth: CGFloat
    let accent: Color
    let isFocusedLiveFilter: Bool
    let upstreamSig: String
    let showExternalContinue: Bool
    let actions: HomeSourceActions

    var body: some View {
        if let err = browseState.errorMessage, browseState.items.isEmpty {
            HomeLiveBrowseErrorCardView(
                source: source,
                errorMessage: err,
                activeUpstreamIDs: activeUpstreamIDs,
                activeSiteName: activeSiteName,
                siteWebURL: siteWebURL,
                accent: accent,
                actions: actions
            )
            .padding(.bottom, 18)
        } else {
            HomeLiveBrowseResultsView(
                source: source,
                activeUpstreamIDs: activeUpstreamIDs,
                activeSiteName: activeSiteName,
                siteWebURL: siteWebURL,
                browseState: browseState,
                browseWorks: browseWorks,
                viewportWidth: viewportWidth,
                accent: accent,
                isFocusedLiveFilter: isFocusedLiveFilter,
                upstreamSig: upstreamSig,
                showExternalContinue: showExternalContinue,
                actions: actions
            )
        }
    }
}

private struct HomeLiveBrowseErrorCardView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let errorMessage: String
    let activeUpstreamIDs: Set<String>
    let activeSiteName: String?
    let siteWebURL: URL?
    let accent: Color
    let actions: HomeSourceActions

    var body: some View {
        let activeUpsAll = source.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: source.id))
        let siblingSites = activeUpsAll.filter { !activeUpstreamIDs.contains($0.id) }
        let selectedErrorUps = activeUpsAll.filter { activeUpstreamIDs.contains($0.id) }
        let primaryErrorUpstream: UpstreamDescriptor? = {
            if selectedErrorUps.count == 1, let u = selectedErrorUps.first, u.kind != .local { return u }
            if activeUpsAll.count == 1, let u = activeUpsAll.first, u.kind != .local { return u }
            return nil
        }()
        VStack(spacing: 14) {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    MeineActionButton(title: "Thử lại", systemImage: "arrow.clockwise", prominent: true) {
                        Task {
                            SharedDeadHostCache.shared.clearAll()
                            ParkJSRuntimeHost.shared.clearTransientResponseCache()
                            VaxJSRuntime.shared.clearScriptCache()
                            VaxUpstreamEngine.clearDeadHosts()
                            MusicFreeJSRuntime.shared.clearScriptCache()
                            await BrowsePageCache.shared.clear(sourceID: source.id.rawValue)
                            await SourceGenreCache.shared.clear(sourceID: source.id.rawValue)
                            await app.loadBrowseTabAndWait(sourceID: source.id, upstreamIDs: activeUpstreamIDs, reset: true, forceNetworkRefresh: true)
                        }
                    }
                    if let siteWebURL {
                        MeineActionButton(title: "Mở Web", systemImage: "globe", prominent: false) {
                            actions.openSheet(.webView(siteWebURL, activeSiteName ?? source.name, source.id))
                        }
                    }
                    if let targetUp = primaryErrorUpstream {
                        MeineActionButton(title: "Đổi link", systemImage: "link", prominent: false) {
                            actions.presentDomainSwap(source.id, targetUp)
                        }
                    }
                }
            }

            if !siblingSites.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(siblingSites, id: \.id) { site in
                        let siteURL = UpstreamRunner.webURL(forSource: source, upstreamID: site.id)
                        HStack(spacing: 10) {
                            Button {
                                HapticTap.selection()
                                actions.applySiteSelection(source, Set([site.id]))
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: site.kind == .wpManga ? "globe.asia.australia.fill" : "bolt.horizontal.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(accent)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(site.displayTitle)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(site.kind.displayName)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("Mở nguồn")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(accent)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if let siteURL {
                                Button {
                                    HapticTap.light()
                                    actions.openSheet(.webView(siteURL, site.displayTitle, source.id))
                                } label: {
                                    Image(systemName: "safari")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .frame(width: 36, height: 36)
                                        .background(app.theme.chipUnselectedFill, in: Circle())
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Mở web \(site.displayTitle)")
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.hairlineBorderColor)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .meineSurface(.card, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }
}

private struct HomeLiveBrowseResultsView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let activeUpstreamIDs: Set<String>
    let activeSiteName: String?
    let siteWebURL: URL?
    let browseState: SourceBrowseState
    let browseWorks: [CatalogWork]
    let viewportWidth: CGFloat
    let accent: Color
    let isFocusedLiveFilter: Bool
    let upstreamSig: String
    let showExternalContinue: Bool
    let actions: HomeSourceActions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let err = browseState.errorMessage {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        Task {
                            SharedDeadHostCache.shared.clearAll()
                            ParkJSRuntimeHost.shared.clearTransientResponseCache()
                            VaxJSRuntime.shared.clearScriptCache()
                            VaxUpstreamEngine.clearDeadHosts()
                            await BrowsePageCache.shared.clear(sourceID: source.id.rawValue)
                            await app.loadBrowseTabAndWait(sourceID: source.id, upstreamIDs: activeUpstreamIDs, reset: true, forceNetworkRefresh: true)
                        }
                    } label: {
                        Label("Thử lại", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(accent.opacity(0.14), in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if let siteWebURL {
                        Button {
                            actions.openSheet(.webView(siteWebURL, activeSiteName ?? source.name, source.id))
                        } label: {
                            Image(systemName: "globe")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                                .frame(width: 32, height: 32)
                                .background(app.theme.chipUnselectedFill, in: Circle())
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Mở trang gốc trong WebView")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .meineSurface(.card, cornerRadius: app.theme.controlCornerRadius, border: Color.orange.opacity(0.35))
                .padding(.bottom, 12)
            }

            if !browseWorks.isEmpty {
                SourceEditorialComposerView(
                    source: source,
                    works: browseWorks,
                    viewportWidth: viewportWidth,
                    accent: accent,
                    isFocusedFilterActive: isFocusedLiveFilter,
                    sort: browseState.sort,
                    currentPage: max(1, browseState.currentPage),
                    isLoading: browseState.isLoading,
                    isStreamingPartial: browseState.isStreamingPartial,
                    hasNextPage: browseState.hasNextPage,
                    upstreamSignature: upstreamSig,
                    showContinueRail: showExternalContinue,
                    onRenderContinueRail: {
                        AnyView(ContinueRibbonSection(allowedIDs: [source.id], accent: accent))
                    },
                    onOpenRoute: { route in
                        actions.openRoute(route)
                    },
                    onPlayMusicQueue: { queue, startIdx, shuffle in
                        actions.playEditorialMusicQueue(source, queue, startIdx, shuffle)
                    },
                    onAddToPlaylist: { sid, item in
                        actions.openSheet(.addToPlaylist(sid, item))
                    },
                    onPrefetchIndex: browseState.hasNextPage ? { idx, total in
                        app.prefetchNextBrowsePageIfNeeded(
                            sourceID: source.id,
                            upstreamIDs: activeUpstreamIDs,
                            currentIndex: idx,
                            totalCount: total
                        )
                    } : nil,
                    onNearEnd: browseState.hasNextPage ? {
                        app.loadNextBrowsePage(sourceID: source.id, upstreamIDs: activeUpstreamIDs)
                    } : nil
                )
                .padding(.bottom, 18)
            }

            if browseState.isLoading {
                HStack(spacing: 8) {
                    ProgressView().tint(accent)
                    Text("Đang tải trang \(browseState.items.isEmpty ? 1 : browseState.currentPage + 1)…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else if browseState.hasNextPage {
                Button {
                    app.loadNextBrowsePage(sourceID: source.id, upstreamIDs: activeUpstreamIDs)
                } label: {
                    Label("Tải thêm trang \(browseState.currentPage + 1)", systemImage: "arrow.down.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(accent.opacity(0.12), in: app.theme.pillShape())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
        }
    }
}

private struct HomeStaticSourceSectionView: View {
    let source: SourceManifest
    let activeUps: [UpstreamDescriptor]
    let activeUpstreamIDs: Set<String>
    let upstreamIndex: (byUpstream: [String: [CatalogWork]], untagged: [CatalogWork])
    let scopedAllWorks: [CatalogWork]
    let groupedWorks: [CatalogWork]
    let metrics: AppModel.SourceHomeMetrics
    let musicItems: [CatalogItem]
    let isMusicFocused: Bool
    let isDefaultSingleSite: Bool
    let showExternalHeroBanner: Bool
    let showExternalShorts: Bool
    let showExternalContinue: Bool
    let editorialHandlesStatic: Bool
    let isMultiSiteStaticOverview: Bool
    let excludeInlineShorts: Bool
    let hasFilter: Bool
    let preferredLayout: String
    let headerStyle: String
    let upstreamSig: String
    let viewportWidth: CGFloat
    let accent: Color
    @Binding var visibleSiteLimit: Int
    let actions: HomeSourceActions

    var body: some View {
        let customCols = source.design?.gridColumns
        VStack(alignment: .leading, spacing: 0) {
            if !editorialHandlesStatic {
                if isDefaultSingleSite && !showExternalHeroBanner && headerStyle != "minimal" {
                    HomeIsolatedSourceHeaderView(
                        source: source,
                        metrics: metrics,
                        accent: accent,
                        groupedCount: scopedAllWorks.count,
                        headerStyle: headerStyle,
                        onOpenRoute: actions.openRoute
                    )
                    .padding(.bottom, 18)
                } else if let firstSong = musicItems.first {
                    HomeMusicPlaybackActionRowView(
                        source: source,
                        musicItems: musicItems,
                        firstSong: firstSong,
                        accent: accent,
                        onOpenRoute: actions.openRoute
                    )
                    .padding(.bottom, 18)
                }
            }

            if groupedWorks.isEmpty && !showExternalShorts {
                VStack(spacing: 10) {
                    Image(systemName: "tray")
                        .font(.system(size: 34, weight: .ultraLight))
                        .foregroundStyle(.secondary)
                    Text("Không có mục phù hợp")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            } else if !groupedWorks.isEmpty {
                if isMultiSiteStaticOverview {
                    HomeMultiSiteStaticOverviewView(
                        source: source,
                        activeUps: activeUps,
                        activeUpstreamIDs: activeUpstreamIDs,
                        upstreamIndex: upstreamIndex,
                        excludeInlineShorts: excludeInlineShorts,
                        hasFilter: hasFilter,
                        preferredLayout: preferredLayout,
                        isMusicFocused: isMusicFocused,
                        customCols: customCols,
                        viewportWidth: viewportWidth,
                        accent: accent,
                        visibleSiteLimit: $visibleSiteLimit,
                        actions: actions
                    )
                } else if preferredLayout == "editorial" {
                    HomeEditorialDeckStaticView(
                        source: source,
                        groupedWorks: groupedWorks,
                        customCols: customCols,
                        viewportWidth: viewportWidth,
                        accent: accent,
                        onAddToPlaylist: { sid, it in actions.openSheet(.addToPlaylist(sid, it)) }
                    )
                    .padding(.bottom, 18)
                } else {
                    SourceEditorialComposerView(
                        source: source,
                        works: groupedWorks,
                        viewportWidth: viewportWidth,
                        accent: accent,
                        isFocusedFilterActive: hasFilter,
                        sort: .popular,
                        currentPage: 1,
                        isLoading: false,
                        hasNextPage: false,
                        upstreamSignature: upstreamSig,
                        showContinueRail: showExternalContinue,
                        onRenderContinueRail: {
                            AnyView(ContinueRibbonSection(allowedIDs: [source.id], accent: accent))
                        },
                        onOpenRoute: { route in
                            actions.openRoute(route)
                        },
                        onPlayMusicQueue: { queue, startIdx, shuffle in
                            actions.playEditorialMusicQueue(source, queue, startIdx, shuffle)
                        },
                        onAddToPlaylist: { sid, item in
                            actions.openSheet(.addToPlaylist(sid, item))
                        }
                    )
                    .padding(.bottom, 18)
                }
            }
        }
    }
}

private struct HomeMultiSiteStaticOverviewView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let activeUps: [UpstreamDescriptor]
    let activeUpstreamIDs: Set<String>
    let upstreamIndex: (byUpstream: [String: [CatalogWork]], untagged: [CatalogWork])
    let excludeInlineShorts: Bool
    let hasFilter: Bool
    let preferredLayout: String
    let isMusicFocused: Bool
    let customCols: Int?
    let viewportWidth: CGFloat
    let accent: Color
    @Binding var visibleSiteLimit: Int
    let actions: HomeSourceActions

    var body: some View {
        let targetUps = activeUpstreamIDs.isEmpty
            ? activeUps
            : activeUps.filter { activeUpstreamIDs.contains($0.id) }
        let displayedUps = activeUpstreamIDs.isEmpty
            ? Array(targetUps.prefix(visibleSiteLimit))
            : targetUps

        VStack(alignment: .leading, spacing: 0) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(displayedUps, id: \.id) { up in
                    let rawSiteWorks = upstreamIndex.byUpstream[up.id] ?? []
                    let noShortsSite = excludeInlineShorts ? rawSiteWorks.filter { $0.kind != .shorts } : rawSiteWorks
                    let siteWorks = hasFilter ? actions.filteredWorks(noShortsSite) : noShortsSite
                    if !siteWorks.isEmpty {
                        HomeMultiSiteSectionRowView(
                            source: source,
                            upstream: up,
                            siteWorks: siteWorks,
                            preferredLayout: preferredLayout,
                            isMusicFocused: isMusicFocused,
                            accent: accent,
                            onSelectSite: { actions.applySiteSelection(source, [up.id]) },
                            onAddToPlaylist: { sid, it in actions.openSheet(.addToPlaylist(sid, it)) }
                        )
                        .padding(.bottom, 16)
                    }
                }
            }

            if activeUpstreamIDs.isEmpty && targetUps.count > visibleSiteLimit {
                Button {
                    HapticTap.selection()
                    visibleSiteLimit += 8
                } label: {
                    Label(
                        "Hiển thị thêm trang (còn \(targetUps.count - visibleSiteLimit))",
                        systemImage: "chevron.down.circle.fill"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(accent.opacity(0.12), in: app.theme.pillShape())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .padding(.bottom, 12)
            }

            if activeUpstreamIDs.isEmpty {
                let baseUntagged = excludeInlineShorts ? upstreamIndex.untagged.filter { $0.kind != .shorts } : upstreamIndex.untagged
                let untaggedWorks = hasFilter ? actions.filteredWorks(baseUntagged) : baseUntagged
                if !untaggedWorks.isEmpty {
                    let baseCols = customCols ?? (preferredLayout == "grid3" ? 3 : 2)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Mục khác")
                            .font(.headline.weight(.bold))
                        HomeSourceWorkGridView(
                            source: source,
                            works: untaggedWorks,
                            columns: HomeView.adaptiveColumns(for: viewportWidth, base: baseCols),
                            onAddToPlaylist: { sid, it in actions.openSheet(.addToPlaylist(sid, it)) }
                        )
                    }
                    .padding(.bottom, 18)
                }
            }
        }
    }
}

private struct HomeMultiSiteSectionRowView: View {
    let source: SourceManifest
    let upstream: UpstreamDescriptor
    let siteWorks: [CatalogWork]
    let preferredLayout: String
    let isMusicFocused: Bool
    let accent: Color
    let onSelectSite: () -> Void
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(upstream.displayTitle)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if upstream.isNSFW {
                    Text("18+")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.red.opacity(0.14), in: Capsule())
                }
                Text("\(siteWorks.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    HapticTap.selection()
                    onSelectSite()
                } label: {
                    HStack(spacing: 3) {
                        Text("Xem riêng")
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if preferredLayout == "trackList" || (preferredLayout == "auto" && isMusicFocused) {
                VStack(spacing: 9) {
                    ForEach(Array(siteWorks.prefix(6).enumerated()), id: \.element.id) { tIdx, work in
                        CompatNavigationLink(value: Route.entry(for: work)) {
                            TrackRowView(
                                index: tIdx + 1,
                                sourceID: source.id,
                                item: work.primaryItem,
                                accent: accent,
                                sourceNameBadge: nil,
                                workOverride: work
                            )
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.985) {
                            if work.shouldOpenDetailView {
                                WorkDetailPrefetchCoordinator.shared.preflightOnTouchDown(source: source, work: work)
                            }
                        })
                        .contextMenu {
                            HomeTrackContextMenuView(sourceID: source.id, item: work.primaryItem, work: work, onAddToPlaylist: onAddToPlaylist)
                        }
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(siteWorks.prefix(10))) { work in
                            CompatNavigationLink(value: Route.entry(for: work)) {
                                MediaCard(
                                    sourceID: source.id,
                                    item: work.primaryItem,
                                    design: source.design,
                                    sourceNameBadge: nil,
                                    workOverride: work
                                )
                                .frame(width: 146)
                            }
                            .buttonStyle(TactileCardButtonStyle {
                                if work.shouldOpenDetailView {
                                    WorkDetailPrefetchCoordinator.shared.preflightOnTouchDown(source: source, work: work)
                                }
                            })
                            .contextMenu {
                                HomeTrackContextMenuView(sourceID: source.id, item: work.primaryItem, work: work, onAddToPlaylist: onAddToPlaylist)
                            }
                        }
                    }
                    .padding(.vertical, 5)
                }
            }
        }
    }
}

private struct HomeEditorialDeckStaticView: View {
    let source: SourceManifest
    let groupedWorks: [CatalogWork]
    let customCols: Int?
    let viewportWidth: CGFloat
    let accent: Color
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        let featured = Array(groupedWorks.prefix(6))
        let remainder = Array(groupedWorks.dropFirst(6))
        VStack(alignment: .leading, spacing: 18) {
            XyrisCardDeck(
                entries: featured.map { (source, $0.primaryItem) },
                showSourceBadge: false
            )
            if !remainder.isEmpty {
                XyrisSectionHeader(
                    title: "Danh mục khác",
                    subtitle: nil,
                    accent: accent,
                    ink: .primary,
                    secondaryInk: .secondary
                )
                HomeSourceWorkGridView(
                    source: source,
                    works: remainder,
                    columns: HomeView.adaptiveColumns(for: viewportWidth, base: customCols ?? 2),
                    onAddToPlaylist: onAddToPlaylist
                )
            }
        }
    }
}

// MARK: - Unified Multi-Site & Multi-Genre Control Bar

private struct HomeGenreOption: Identifiable, Hashable {
    var id: String
    var genre: SourceGenre
    var count: Int?
    var bucket: SourceFacetBucket = .genre
}

private struct HomeSegmentedFacets {
    var genres: [HomeGenreOption]
    var countries: [HomeGenreOption]
    var formats: [HomeGenreOption]
    var all: [HomeGenreOption] { genres + formats + countries }
}

@MainActor
private enum HomeGenreMerger {
    static func segmentedOptions(
        app: AppModel,
        source: SourceManifest,
        activeUpstreamIDs: Set<String>,
        includeNSFW: Bool,
        extraSelectedGenres: [SourceGenre] = []
    ) -> HomeSegmentedFacets {
        let supportsBrowse = UpstreamRunner.supportsBrowseTabs(for: source, includeNSFW: includeNSFW, upstreamIDs: activeUpstreamIDs)
        let liveGenres = supportsBrowse ? app.browseState(for: source.id, upstreamIDs: activeUpstreamIDs).genres : []
        let localGenres = app.availableGenres(sourceID: source.id, upstreamIDs: activeUpstreamIDs)
        let countByKey: [String: Int] = Dictionary(
            localGenres.map { (GenreSlugHelper.canonicalKey($0.name), $0.count) },
            uniquingKeysWith: { max($0, $1) }
        )

        var byKey: [String: HomeGenreOption] = [:]
        var orderedKeys: [String] = []
        let isCinemaSource = source.catalog.first?.kind == .cinema || source.catalog.first?.kind == .shortFilm

        func insertGenre(_ g: SourceGenre, count: Int?) {
            let trimmed = g.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !MovieGenreNormalizer.isNoiseTag(trimmed) else { return }
            let bucket = SourceFacetClassifier.classify(trimmed)
            if bucket == .noise { return }
            let display: String = {
                if case .country(_, let canonical) = bucket {
                    return canonical
                }
                return isCinemaSource ? (MovieGenreNormalizer.normalize(trimmed, kind: .cinema) ?? trimmed) : trimmed
            }()
            let key = GenreSlugHelper.canonicalKey(display)
            guard !key.isEmpty else { return }
            if let existing = byKey[key] {
                if existing.count == nil, let count {
                    byKey[key] = HomeGenreOption(id: key, genre: existing.genre, count: count, bucket: existing.bucket)
                }
            } else {
                let normalizedGenre = SourceGenre(id: g.id, name: display, slug: g.slug.isEmpty ? GenreSlugHelper.slugify(display) : g.slug)
                byKey[key] = HomeGenreOption(id: key, genre: normalizedGenre, count: count ?? countByKey[key], bucket: bucket)
                orderedKeys.append(key)
            }
        }

        // CRITICAL: Insert remote browseState.genres FIRST so canonical API slugs/UUIDs (MangaDex, vBook, Stremio)
        // are NEVER clobbered by fallback synthetic slugs!
        for g in liveGenres {
            insertGenre(g, count: countByKey[GenreSlugHelper.canonicalKey(g.name)])
        }
        for g in extraSelectedGenres {
            insertGenre(g, count: countByKey[GenreSlugHelper.canonicalKey(g.name)])
        }
        for entry in localGenres {
            let slug = GenreSlugHelper.slugify(entry.name)
            insertGenre(SourceGenre(id: slug, name: entry.name, slug: slug), count: entry.count)
        }

        let ordered = orderedKeys.compactMap { byKey[$0] }
        let countries = ordered.filter {
            if case .country = $0.bucket { return true }
            return false
        }
        let formats = ordered.filter {
            if case .format = $0.bucket { return true }
            return false
        }
        let pureGenres = ordered.filter { $0.bucket == .genre }
        return HomeSegmentedFacets(genres: pureGenres, countries: countries, formats: formats)
    }

    static func mergedOptions(
        app: AppModel,
        source: SourceManifest,
        activeUpstreamIDs: Set<String>,
        includeNSFW: Bool,
        extraSelectedGenres: [SourceGenre] = []
    ) -> [HomeGenreOption] {
        segmentedOptions(
            app: app,
            source: source,
            activeUpstreamIDs: activeUpstreamIDs,
            includeNSFW: includeNSFW,
            extraSelectedGenres: extraSelectedGenres
        ).all
    }
}

private struct HomeDirectGenreRailView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let activeUpstreamIDs: Set<String>
    let selectedGenreNames: [String]
    let browseState: SourceBrowseState
    let supportsBrowse: Bool
    let accent: Color
    let selectedInk: Color
    let pillShape: MeineThemeShape
    let actions: HomeSourceActions

    var body: some View {
        let includeNSFW = app.effectiveShowNSFW(for: source.id)
        let segmented = HomeGenreMerger.segmentedOptions(
            app: app,
            source: source,
            activeUpstreamIDs: activeUpstreamIDs,
            includeNSFW: includeNSFW
        )
        let selectedKeys = Set(selectedGenreNames.map { GenreSlugHelper.canonicalKey($0) })
        let primaryGenrePool = segmented.genres + segmented.formats
        let orderedGenres: [HomeGenreOption] = {
            let picked = primaryGenrePool.filter { selectedKeys.contains($0.id) }
            let rest = primaryGenrePool
                .filter { !selectedKeys.contains($0.id) }
                .sorted { ($0.count ?? 0) > ($1.count ?? 0) }
            return Array((picked + rest).prefix(16))
        }()
        let orderedCountries: [HomeGenreOption] = {
            let picked = segmented.countries.filter { selectedKeys.contains($0.id) }
            let rest = segmented.countries
                .filter { !selectedKeys.contains($0.id) }
                .sorted { ($0.count ?? 0) > ($1.count ?? 0) }
            return Array((picked + rest).prefix(12))
        }()
        let totalFacetCount = segmented.all.count
        let reloadKey = "\(source.id.rawValue)::\(activeUpstreamIDs.sorted().joined(separator: ","))::\(browseState.isLoading ? 1 : 0)"

        VStack(alignment: .leading, spacing: 4) {
            if !orderedGenres.isEmpty || browseState.isLoadingGenres {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        let isAllActive = selectedKeys.isEmpty
                        Button {
                            HapticTap.selection()
                            if !isAllActive {
                                actions.clearGenreFilters(source, activeUpstreamIDs, supportsBrowse)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "square.grid.2x2.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Tất cả")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isAllActive ? selectedInk : .primary)
                            .padding(.horizontal, 11)
                            .frame(minHeight: 36)
                            .background(isAllActive ? accent : app.theme.chipUnselectedFill, in: pillShape)
                            .overlay(pillShape.strokeBorder(isAllActive ? accent.opacity(0.65) : app.theme.chipBorderColor, lineWidth: 0.7))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if browseState.isLoadingGenres && orderedGenres.isEmpty {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini).tint(accent)
                                Text("Đang tải thể loại…")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 36)
                        } else {
                            ForEach(orderedGenres) { opt in
                                directFacetChip(opt: opt, isPicked: selectedKeys.contains(opt.id))
                            }

                            if totalFacetCount > orderedGenres.count {
                                Button {
                                    HapticTap.selection()
                                    actions.openSheet(.genrePicker(source.id))
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "plus.circle.fill")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(accent)
                                        Text("Xem hết (\(totalFacetCount))")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                    }
                                    .padding(.horizontal, 11)
                                    .frame(minHeight: 36)
                                    .background(app.theme.chipUnselectedFill, in: pillShape)
                                    .overlay(pillShape.strokeBorder(accent.opacity(0.42), lineWidth: 0.75))
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if !orderedCountries.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "globe.asia.australia.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Quốc gia")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 2)

                        ForEach(orderedCountries) { opt in
                            directFacetChip(opt: opt, isPicked: selectedKeys.contains(opt.id))
                        }
                    }
                }
            }
        }
        .task(id: reloadKey) {
            // Wait until primary browse load finishes so genre fetch NEVER competes with source/stream speed!
            guard !browseState.isLoading, !PlaybackBandwidthGate.isActive else { return }
            try? await Task.compatSleep(milliseconds: 450)
            guard !Task.isCancelled, !PlaybackBandwidthGate.isActive else { return }
            app.loadGenresIfNeeded(sourceID: source.id, upstreamIDs: activeUpstreamIDs)
        }
    }

    @ViewBuilder
    private func directFacetChip(opt: HomeGenreOption, isPicked: Bool) -> some View {
        let style = GenreVisualStyle.resolve(for: opt.genre.name)
        let genreTint = Color(hex: style.tintHex)
        Button {
            HapticTap.selection()
            actions.toggleDirectGenre(opt.genre, source, activeUpstreamIDs, supportsBrowse)
        } label: {
            HStack(spacing: 6) {
                if let flag = style.emojiPrefix {
                    Text(flag)
                        .font(.caption)
                } else {
                    ZStack {
                        Circle()
                            .fill(isPicked ? Color.white.opacity(0.24) : genreTint.opacity(0.18))
                            .frame(width: 20, height: 20)
                        Image(systemName: style.symbol)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(isPicked ? Color.white : genreTint)
                    }
                }
                Text(opt.genre.name)
                    .font(.caption.weight(isPicked ? .bold : .semibold))
                    .foregroundStyle(isPicked ? Color.white : .primary)
                    .lineLimit(1)
                if let c = opt.count, c > 0 {
                    Text("\(c)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isPicked ? Color.white.opacity(0.85) : .secondary)
                }
            }
            .padding(.leading, style.emojiPrefix != nil ? 10 : 7)
            .padding(.trailing, 11)
            .frame(minHeight: 36)
            .background(
                isPicked
                    ? AnyShapeStyle(genreTint.compatGradient)
                    : AnyShapeStyle(app.theme.chipUnselectedFill),
                in: pillShape
            )
            .overlay(
                pillShape.strokeBorder(
                    isPicked ? genreTint.opacity(0.85) : genreTint.opacity(0.28),
                    lineWidth: isPicked ? 1.0 : 0.75
                )
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(style.emojiPrefix != nil ? "Quốc gia" : "Thể loại") \(opt.genre.name)")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

private struct HomeUnifiedSourceControlBarView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let upstreams: [UpstreamDescriptor]
    let activeUpstreamIDs: Set<String>
    let browseState: SourceBrowseState
    let supportsBrowse: Bool
    let siteName: String?
    let webURL: URL?
    let accent: Color
    @Binding var activeFilterTags: Set<String>
    let genreMatchAll: Bool
    let actions: HomeSourceActions

    var body: some View {
        let pillShape = app.theme.pillShape()
        let selectedInk = source.design?.usableAccentHex.map { Color.contrastingInk(forHex: $0) } ?? app.theme.filledAccentInkColor
        let selectedUpstreamsList = upstreams.filter { activeUpstreamIDs.contains($0.id) }
        let selectedGenreNames: [String] = {
            if supportsBrowse && !browseState.selectedGenres.isEmpty {
                return browseState.selectedGenres.map(\.name)
            }
            if !activeFilterTags.isEmpty {
                return Array(activeFilterTags).sorted()
            }
            return []
        }()
        let isMangaSource: Bool = source.id.rawValue == "meine.manga.verified-bundle"
            || source.id.rawValue == "keiyoushi.meine.manga"
            || source.upstreams.contains(where: {
                ($0.kind == .wpManga || $0.kind == .mangadex || $0.kind == .cuutruyen || $0.kind == .otruyen)
                    && ($0.config["isAnime"]?.bool != true && $0.config["defaultKind"]?.string != "cinema")
            })

        VStack(alignment: .leading, spacing: 6) {
            if isMangaSource && upstreams.count > 1 {
                HomeMangaQuickSitesStripView(
                    source: source,
                    upstreams: upstreams,
                    activeUpstreamIDs: activeUpstreamIDs,
                    accent: accent,
                    selectedInk: selectedInk,
                    pillShape: pillShape,
                    onSelectSite: { uid in actions.applySiteSelection(source, Set([uid])) },
                    onOpenSitePicker: { actions.openSheet(.sitePicker(source.id)) }
                )
            }

            HomeSourceControlActionsRowView(
                source: source,
                upstreams: upstreams,
                activeUpstreamIDs: activeUpstreamIDs,
                selectedUpstreamsList: selectedUpstreamsList,
                selectedGenreNames: selectedGenreNames,
                browseState: browseState,
                supportsBrowse: supportsBrowse,
                siteName: siteName,
                webURL: webURL,
                accent: accent,
                selectedInk: selectedInk,
                pillShape: pillShape,
                activeFilterTags: $activeFilterTags,
                actions: actions
            )

            HomeDirectGenreRailView(
                source: source,
                activeUpstreamIDs: activeUpstreamIDs,
                selectedGenreNames: selectedGenreNames,
                browseState: browseState,
                supportsBrowse: supportsBrowse,
                accent: accent,
                selectedInk: selectedInk,
                pillShape: pillShape,
                actions: actions
            )

            if selectedUpstreamsList.count > 1 || selectedGenreNames.count >= 2 {
                HomeActiveFilterChipsRowView(
                    source: source,
                    upstreams: upstreams,
                    activeUpstreamIDs: activeUpstreamIDs,
                    selectedUpstreamsList: selectedUpstreamsList,
                    selectedGenreNames: selectedGenreNames,
                    supportsBrowse: supportsBrowse,
                    accent: accent,
                    selectedInk: selectedInk,
                    pillShape: pillShape,
                    genreMatchAll: genreMatchAll,
                    actions: actions
                )
            }
        }
    }
}

private struct HomeMangaQuickSitesStripView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let upstreams: [UpstreamDescriptor]
    let activeUpstreamIDs: Set<String>
    let accent: Color
    let selectedInk: Color
    let pillShape: MeineThemeShape
    let onSelectSite: (String) -> Void
    let onOpenSitePicker: () -> Void

    var body: some View {
        let quickSites: [UpstreamDescriptor] = {
            let selectedFirst = upstreams.filter { activeUpstreamIDs.contains($0.id) }
            let unselected = upstreams.filter { !activeUpstreamIDs.contains($0.id) }
            return Array((selectedFirst + unselected).prefix(8))
        }()
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(quickSites, id: \.id) { up in
                    let picked = activeUpstreamIDs.contains(up.id)
                    Button {
                        HapticTap.selection()
                        onSelectSite(up.id)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: up.kind == .wpManga ? "globe" : "bolt.horizontal.circle.fill")
                                .font(.caption2.weight(.semibold))
                            Text(up.displayTitle)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(picked ? selectedInk : .primary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(picked ? accent : app.theme.chipUnselectedFill, in: pillShape)
                        .overlay(pillShape.strokeBorder(picked ? accent.opacity(0.65) : app.theme.chipBorderColor, lineWidth: 0.7))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if upstreams.count > 2 {
                    Button {
                        HapticTap.selection()
                        onOpenSitePicker()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Tất cả (\(upstreams.count))")
                                .font(.caption.weight(.semibold))
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 38)
                        .background(app.theme.chipUnselectedFill, in: pillShape)
                        .overlay(pillShape.strokeBorder(app.theme.chipBorderColor, lineWidth: 0.7))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct HomeSourceControlActionsRowView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let upstreams: [UpstreamDescriptor]
    let activeUpstreamIDs: Set<String>
    let selectedUpstreamsList: [UpstreamDescriptor]
    let selectedGenreNames: [String]
    let browseState: SourceBrowseState
    let supportsBrowse: Bool
    let siteName: String?
    let webURL: URL?
    let accent: Color
    let selectedInk: Color
    let pillShape: MeineThemeShape
    @Binding var activeFilterTags: Set<String>
    let actions: HomeSourceActions

    var body: some View {
        let hasLiveBrowse = !browseState.items.isEmpty || browseState.isLoading || !browseState.selectedGenres.isEmpty
        let hasGenresSelected = !selectedGenreNames.isEmpty
        let activeLanguage = app.sourceLanguage(for: source, activeUpstreamIDs: activeUpstreamIDs)
        let langTint = Color(hex: activeLanguage.tintHex)
        let singleEditableUpstream: UpstreamDescriptor? = {
            if selectedUpstreamsList.count == 1, let u = selectedUpstreamsList.first, u.kind != .local {
                return u
            }
            if upstreams.count == 1, let u = upstreams.first, u.kind != .local {
                return u
            }
            return nil
        }()

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if upstreams.count > 1 {
                    let multiSites = selectedUpstreamsList.count > 1
                    let sitePillLabel: String = {
                        if selectedUpstreamsList.count > 1 {
                            return "\(selectedUpstreamsList.count) trang"
                        }
                        return selectedUpstreamsList.first?.displayTitle ?? "Chọn trang"
                    }()
                    Button {
                        HapticTap.selection()
                        actions.openSheet(.sitePicker(source.id))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(multiSites ? selectedInk : accent)
                            Text(sitePillLabel)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(multiSites ? selectedInk : .primary)
                        .padding(.horizontal, 13)
                        .frame(minHeight: 44)
                        .background(multiSites ? accent : app.theme.chipUnselectedFill, in: pillShape)
                        .overlay(pillShape.strokeBorder(multiSites ? accent.opacity(0.65) : accent.opacity(0.45), lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chọn trang web hoặc API đang hiển thị")
                }

                // Direct Source Language selector pill
                Menu {
                    let isAuto = app.sourceRuntimeByID[source.id.rawValue]?.preferredLanguage == nil
                    Button {
                        HapticTap.selection()
                        app.setSourceLanguage(nil, for: source.id)
                        app.showHUD("Ngôn ngữ nguồn: Tự nhận diện")
                    } label: {
                        Label("Tự nhận diện", systemImage: isAuto ? "checkmark" : "sparkles")
                    }
                    Divider()
                    ForEach(SourceLanguage.allCases) { item in
                        Button {
                            HapticTap.selection()
                            app.setSourceLanguage(item, for: source.id)
                            app.showHUD("Ngôn ngữ nguồn: \(item.flag) \(item.title)")
                        } label: {
                            Label("\(item.flag) \(item.title)", systemImage: (!isAuto && activeLanguage == item) ? "checkmark" : "globe")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(activeLanguage.flag)
                            .font(.caption)
                        Text(activeLanguage.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(langTint.opacity(0.14), in: pillShape)
                    .overlay(pillShape.strokeBorder(langTint.opacity(0.42), lineWidth: 0.75))
                }
                .accessibilityLabel("Ngôn ngữ nguồn \(activeLanguage.title)")

                Button {
                    HapticTap.selection()
                    app.loadGenresIfNeeded(sourceID: source.id, upstreamIDs: activeUpstreamIDs)
                    actions.openSheet(.genrePicker(source.id))
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: hasGenresSelected ? "line.3.horizontal.decrease.circle.fill" : "square.grid.2x2")
                            .font(.caption.weight(.semibold))
                        Text(hasGenresSelected ? "Thể loại (\(selectedGenreNames.count))" : "Tất cả thể loại")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(hasGenresSelected ? selectedInk : .primary)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 44)
                    .background(hasGenresSelected ? accent : app.theme.chipUnselectedFill, in: pillShape)
                    .overlay(pillShape.strokeBorder(hasGenresSelected ? accent.opacity(0.65) : app.theme.chipBorderColor, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lọc theo thể loại")

                if supportsBrowse {
                    HomeBrowsePillButton(
                        title: "Phổ biến",
                        symbol: "flame.fill",
                        isSelected: hasLiveBrowse && browseState.sort == .popular && browseState.selectedGenres.isEmpty,
                        accent: accent,
                        selectedInk: selectedInk,
                        shape: pillShape
                    ) {
                        HapticTap.selection()
                        activeFilterTags.removeAll()
                        if !(browseState.isLoading && browseState.sort == .popular && browseState.selectedGenres.isEmpty) {
                            app.loadBrowseTab(sourceID: source.id, upstreamIDs: activeUpstreamIDs, sort: .popular, clearGenres: true, reset: true)
                        }
                    }

                    HomeBrowsePillButton(
                        title: "Mới nhất",
                        symbol: "clock.fill",
                        isSelected: hasLiveBrowse && browseState.sort == .latest && browseState.selectedGenres.isEmpty,
                        accent: accent,
                        selectedInk: selectedInk,
                        shape: pillShape
                    ) {
                        HapticTap.selection()
                        activeFilterTags.removeAll()
                        if !(browseState.isLoading && browseState.sort == .latest && browseState.selectedGenres.isEmpty) {
                            app.loadBrowseTab(sourceID: source.id, upstreamIDs: activeUpstreamIDs, sort: .latest, clearGenres: true, reset: true)
                        }
                    }
                }

                if let webURL {
                    Button {
                        HapticTap.light()
                        actions.openSheet(.webView(webURL, siteName ?? source.name, source.id))
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "safari")
                                .font(.caption.weight(.semibold))
                            Text("WebView")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Color.primary.opacity(0.08), in: pillShape)
                        .overlay(pillShape.strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mở trang nguồn trong WebView")
                }

                if let editableUp = singleEditableUpstream {
                    let isOverridden = editableUp.hasUserDomainOverride
                    Button {
                        HapticTap.light()
                        actions.presentDomainSwap(source.id, editableUp)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "link")
                                .font(.caption.weight(.semibold))
                            Text(isOverridden ? "Đã đổi link" : "Đổi link")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(isOverridden ? accent : .primary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(isOverridden ? accent.opacity(0.14) : Color.primary.opacity(0.08), in: pillShape)
                        .overlay(pillShape.strokeBorder(isOverridden ? accent.opacity(0.45) : app.theme.hairlineBorderColor, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đổi tên miền hoặc URL của \(editableUp.displayTitle)")
                }

                Button {
                    HapticTap.light()
                    actions.openSheet(.designStudio(source))
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "rectangle.3.group")
                            .font(.caption.weight(.semibold))
                        Text("Bố cục")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(app.theme.chipUnselectedFill, in: pillShape)
                    .overlay(pillShape.strokeBorder(app.theme.chipBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sắp xếp bố cục & thiết kế nguồn \(source.name)")
            }
        }
    }
}

private struct HomeActiveFilterChipsRowView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let upstreams: [UpstreamDescriptor]
    let activeUpstreamIDs: Set<String>
    let selectedUpstreamsList: [UpstreamDescriptor]
    let selectedGenreNames: [String]
    let supportsBrowse: Bool
    let accent: Color
    let selectedInk: Color
    let pillShape: MeineThemeShape
    let genreMatchAll: Bool
    let actions: HomeSourceActions

    var body: some View {
        let uniqueSelectedGenres: [String] = {
            var seen = Set<String>()
            return selectedGenreNames.filter { seen.insert($0).inserted }
        }()
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                if !selectedGenreNames.isEmpty {
                    Button {
                        HapticTap.selection()
                        actions.clearGenreFilters(source, activeUpstreamIDs, supportsBrowse)
                    } label: {
                        Label("Xoá thể loại", systemImage: "xmark.circle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 36)
                            .background(app.theme.chipUnselectedFill, in: pillShape)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if selectedUpstreamsList.count > 1 {
                    ForEach(selectedUpstreamsList, id: \.id) { up in
                        Button {
                            HapticTap.selection()
                            actions.removeSelectedUpstream(up.id, source, upstreams)
                        } label: {
                            HStack(spacing: 4) {
                                Text(up.displayTitle)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                                    .imageScale(.small)
                            }
                            .foregroundStyle(selectedInk)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 36)
                            .background(accent, in: pillShape)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if selectedGenreNames.count >= 2 {
                    Button {
                        HapticTap.selection()
                        actions.toggleGenreMatchMode(source, activeUpstreamIDs, supportsBrowse)
                    } label: {
                        Text(genreMatchAll ? "VÀ (tất cả)" : "HOẶC (1+)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 36)
                            .background(accent.opacity(0.14), in: pillShape)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                ForEach(uniqueSelectedGenres, id: \.self) { gName in
                    Button {
                        HapticTap.selection()
                        actions.removeSelectedGenre(gName, source, activeUpstreamIDs, supportsBrowse)
                    } label: {
                        HStack(spacing: 4) {
                            Text(gName)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .imageScale(.small)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 36)
                        .background(app.theme.chipUnselectedFill, in: pillShape)
                        .overlay(pillShape.strokeBorder(accent.opacity(0.5), lineWidth: 0.7))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct HomeBrowsePillButton: View {
    @EnvironmentObject private var app: AppModel
    let title: String
    let symbol: String
    let isSelected: Bool
    let accent: Color
    let selectedInk: Color
    let shape: MeineThemeShape
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? selectedInk : .primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(isSelected ? accent : app.theme.chipUnselectedFill, in: shape)
            .overlay(shape.strokeBorder(isSelected ? accent.opacity(0.6) : app.theme.chipBorderColor, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }
}

private struct HomeSourceHeroBannerView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let urlString: String
    let workCount: Int
    let accent: Color

    var body: some View {
        let corner = CGFloat(source.design?.cornerRadius ?? Double(app.theme.cardCornerRadius))
        ZStack(alignment: .bottomLeading) {
            CachedCoverImage(urlString: urlString, fallbackSymbol: source.design?.iconSymbol ?? "sparkles", maxPixelSize: 720)
                .frame(height: 184)
                .frame(maxWidth: .infinity)
            LinearGradient(
                colors: [.clear, .black.opacity(0.76)],
                startPoint: .top,
                endPoint: .bottom
            )
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    if let tagline = source.design?.tagline, !tagline.isEmpty {
                        Text(tagline)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                    }
                    Text("\(workCount) tác phẩm")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.82))
                }
                Spacer()
            }
            .padding(16)
        }
        .frame(height: 184)
        .meineMediaFrame(cornerRadius: corner)
    }
}

private struct HomeShortsPosterStripView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let items: [CatalogItem]
    let accent: Color
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        let shape = app.theme.cardShape()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                    Text("Video ngắn")
                        .font(.system(.title3, design: app.theme.displayFontDesign).weight(.bold))
                        .foregroundStyle(.primary)
                }
                Spacer()
                if let first = items.first {
                    CompatNavigationLink(value: Route.item(source.id.rawValue, first.id)) {
                        Text("Xem ngay")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accent)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { clip in
                        CompatNavigationLink(value: Route.item(source.id.rawValue, clip.id)) {
                            ZStack(alignment: .bottomLeading) {
                                shape
                                    .fill(
                                        LinearGradient(
                                            colors: ArtworkColorExtractor.deterministicPalette(for: clip.title),
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                CachedCoverImage(urlString: clip.coverURL, fallbackSymbol: "play.rectangle.fill", maxPixelSize: 360)
                                LinearGradient(
                                    colors: [.clear, .clear, .black.opacity(0.75)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(clip.title)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                    if let creator = clip.artist {
                                        Text(creator)
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.78))
                                            .lineLimit(1)
                                    }
                                }
                                .padding(10)
                            }
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "play.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .offset(x: 1)
                                    .frame(width: 24, height: 24)
                                    .background(.black.opacity(0.45), in: app.theme.pillShape())
                                    .padding(8)
                            }
                            .frame(width: 112, height: 196)
                            .meineMediaFrame(cornerRadius: app.theme.cardCornerRadius)
                        }
                        .buttonStyle(TactileCardButtonStyle())
                        .contextMenu {
                            HomeTrackContextMenuView(sourceID: source.id, item: clip, onAddToPlaylist: onAddToPlaylist)
                        }
                    }
                }
                .padding(.vertical, 5)
            }
        }
    }
}

private struct HomeMusicPlaybackActionRowView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let musicItems: [CatalogItem]
    let firstSong: CatalogItem
    let accent: Color
    let onOpenRoute: (Route) -> Void

    var body: some View {
        let accentInk = source.design?.accentHex.map { Color.contrastingInk(forHex: $0) } ?? app.theme.filledAccentInkColor
        let pillShape = app.theme.pillShape()
        HStack(spacing: 8) {
            Button {
                HapticTap.light()
                app.activeAudioShuffle = false
                onOpenRoute(Route.item(source.id.rawValue, firstSong.id))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .offset(x: MeineOpticalIconOffset.x(for: "play.fill", size: 15))
                    Text("Phát")
                        .compatFontWeight(.semibold)
                }
                .font(.footnote)
                .foregroundStyle(accentInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(accent, in: pillShape)
            }
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

            Button {
                HapticTap.light()
                app.activeAudioShuffle = true
                if let pick = musicItems.randomElement() {
                    onOpenRoute(Route.item(source.id.rawValue, pick.id))
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "shuffle")
                    Text("Trộn")
                        .compatFontWeight(.semibold)
                }
                .font(.footnote)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(app.theme.surfaceCardFill, in: pillShape)
                .overlay(pillShape.strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
            }
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

            Button {
                HapticTap.medium()
                app.audioAutomixEnabled = true
                app.activeAudioShuffle = false
                app.persistSoon()
                onOpenRoute(Route.item(source.id.rawValue, firstSong.id))
            } label: {
                Image(systemName: "infinity")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(app.audioAutomixEnabled ? accentInk : accent)
                    .frame(width: 44, height: 44)
                    .background(
                        app.audioAutomixEnabled ? accent : accent.opacity(0.14),
                        in: pillShape
                    )
            }
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
            .accessibilityLabel("Phát với Automix")
        }
    }
}

private struct HomeIsolatedSourceHeaderView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let metrics: AppModel.SourceHomeMetrics
    let accent: Color
    let groupedCount: Int
    var headerStyle: String = "floating"
    let onOpenRoute: (Route) -> Void

    var body: some View {
        let musicItems = metrics.musicItems
        let lrcCount = metrics.lyricMusicCount
        let harvestedCovers = metrics.mosaicCovers
        let corner = CGFloat(source.design?.cornerRadius ?? Double(app.theme.cardCornerRadius))
        let tagline = source.design?.tagline?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let summary = musicItems.isEmpty
            ? "\(groupedCount) tác phẩm"
            : "\(musicItems.count) bài\(lrcCount > 0 ? " · \(lrcCount) có lời" : "")"

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                if headerStyle != "compact" {
                    HomeSourceCoverMosaicView(
                        covers: harvestedCovers,
                        accent: accent,
                        fallbackSymbol: source.design?.iconSymbol ?? (musicItems.isEmpty ? "square.stack.3d.up" : "music.note")
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    if !tagline.isEmpty {
                        Text(tagline)
                            .font(headerStyle == "magazine" ? .system(.subheadline, design: .serif).weight(.semibold) : .subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(summary)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                }

                Spacer(minLength: 4)
            }

            if let firstSong = musicItems.first {
                HomeMusicPlaybackActionRowView(
                    source: source,
                    musicItems: musicItems,
                    firstSong: firstSong,
                    accent: accent,
                    onOpenRoute: onOpenRoute
                )
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: corner, border: accent.opacity(0.24))
    }
}

private struct HomeSourceCoverMosaicView: View {
    @EnvironmentObject private var app: AppModel
    let covers: [String]
    let accent: Color
    let fallbackSymbol: String

    var body: some View {
        ZStack {
            app.theme.controlShape()
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(0.85), accent.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if covers.count >= 4 {
                VStack(spacing: 1.5) {
                    HStack(spacing: 1.5) {
                        CachedCoverImage(urlString: covers[0], fallbackSymbol: fallbackSymbol, maxPixelSize: 120)
                            .frame(width: 28, height: 28).clipped()
                        CachedCoverImage(urlString: covers[1], fallbackSymbol: fallbackSymbol, maxPixelSize: 120)
                            .frame(width: 28, height: 28).clipped()
                    }
                    HStack(spacing: 1.5) {
                        CachedCoverImage(urlString: covers[2], fallbackSymbol: fallbackSymbol, maxPixelSize: 120)
                            .frame(width: 28, height: 28).clipped()
                        CachedCoverImage(urlString: covers[3], fallbackSymbol: fallbackSymbol, maxPixelSize: 120)
                            .frame(width: 28, height: 28).clipped()
                    }
                }
            } else if let first = covers.first {
                CachedCoverImage(urlString: first, fallbackSymbol: fallbackSymbol, maxPixelSize: 160)
                    .frame(width: 58, height: 58)
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.title3.weight(.light))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .frame(width: 58, height: 58)
        .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)
    }
}

private struct HomeWorkBentoChunk: Identifiable {
    let id: String
    let startIndex: Int
    let works: [CatalogWork]

    static func chunk(_ works: [CatalogWork]) -> [HomeWorkBentoChunk] {
        var out: [HomeWorkBentoChunk] = []
        out.reserveCapacity((works.count + 4) / 5)
        var i = 0
        while i < works.count {
            let end = min(works.count, i + 5)
            let slice = Array(works[i..<end])
            if let first = slice.first {
                out.append(HomeWorkBentoChunk(id: first.id, startIndex: i, works: slice))
            }
            i = end
        }
        return out
    }
}

private struct HomeBentoCardTileView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let work: CatalogWork
    let height: CGFloat
    let isHero: Bool
    var sourceBadge: String? = nil
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        let item = work.primaryItem
        let accent = source.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
        let cover = work.coverURL ?? item.coverURL
        let badge = work.countBadge ?? item.badge
        let radius = app.theme.cardCornerRadius
        let pillShape = app.theme.pillShape()

        CompatNavigationLink(value: Route.entry(for: work)) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .overlay {
                        if let cover, !cover.isEmpty {
                            CachedCoverImage(urlString: cover, fallbackSymbol: item.symbol, maxPixelSize: isHero ? 520 : 340)
                        } else {
                            LinearGradient(
                                colors: [accent.opacity(0.65), Color(hex: "#141824")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .overlay {
                                Image(systemName: item.symbol)
                                    .font(.system(size: isHero ? 32 : 22, weight: .light))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                    }
                    .clipped()

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.25),
                        .init(color: Color.black.opacity(0.45), location: 0.62),
                        .init(color: Color.black.opacity(0.88), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: isHero ? 5 : 3) {
                    if let sourceBadge, !sourceBadge.isEmpty {
                        Text(sourceBadge)
                            .font(.system(.caption2, design: app.theme.effectiveLabelFontDesign).weight(.semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.45), in: pillShape)
                    }
                    Text(work.title)
                        .font(.system(isHero ? .subheadline : .caption, design: app.theme.effectiveDisplayFontDesign).weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if isHero, !work.subtitle.isEmpty {
                        Text(work.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.80))
                            .lineLimit(1)
                    }
                }
                .padding(isHero ? 12 : 9)
            }
            .overlay(alignment: .topLeading) {
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(.caption2, design: app.theme.effectiveLabelFontDesign).weight(.bold))
                        .foregroundStyle(source.design?.accentHex.map { Color.contrastingInk(forHex: $0) } ?? app.theme.filledAccentInkColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(accent.opacity(0.92), in: pillShape)
                        .padding(isHero ? 10 : 7)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .meineMediaFrame(cornerRadius: radius)
        }
        .buttonStyle(TactileCardButtonStyle())
        .contextMenu {
            HomeTrackContextMenuView(sourceID: source.id, item: item, work: work, onAddToPlaylist: onAddToPlaylist)
        }
    }
}

private struct HomeSourceWorkGridView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let works: [CatalogWork]
    let columns: Int
    var onPrefetchIndex: ((Int, Int) -> Void)? = nil
    var onNearEnd: (() -> Void)? = nil
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        switch app.theme.uiStudio.homeCardLayout {
        case .bento:
            HomeBentoWorkGridView(
                source: source,
                works: works,
                onPrefetchIndex: onPrefetchIndex,
                onNearEnd: onNearEnd,
                onAddToPlaylist: onAddToPlaylist
            )
        case .compact:
            HomeCompactWorkListView(
                source: source,
                works: works,
                onPrefetchIndex: onPrefetchIndex,
                onNearEnd: onNearEnd,
                onAddToPlaylist: onAddToPlaylist
            )
        case .grid:
            HomeRegularWorkGridView(
                source: source,
                works: works,
                columns: columns,
                onPrefetchIndex: onPrefetchIndex,
                onNearEnd: onNearEnd,
                onAddToPlaylist: onAddToPlaylist
            )
        }
    }
}

private struct HomeBentoWorkGridView: View {
    let source: SourceManifest
    let works: [CatalogWork]
    var onPrefetchIndex: ((Int, Int) -> Void)? = nil
    var onNearEnd: (() -> Void)? = nil
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        let chunks = HomeWorkBentoChunk.chunk(works)
        LazyVStack(spacing: 12) {
            ForEach(Array(chunks.enumerated()), id: \.element.id) { cIdx, chunk in
                let lastIdx = chunk.startIndex + chunk.works.count - 1
                HomeBentoChunkRowView(
                    source: source,
                    items: chunk.works,
                    flipHero: cIdx % 2 == 1,
                    onAddToPlaylist: onAddToPlaylist
                )
                .onAppear {
                    let prefetchStart = lastIdx + 1
                    let prefetchEnd = min(works.count, prefetchStart + 10)
                    if prefetchStart < prefetchEnd {
                        var heroCovers: [String] = []
                        var regularCovers: [String] = []
                        for idx in prefetchStart..<prefetchEnd {
                            guard let cover = works[idx].coverURL ?? works[idx].primaryItem.coverURL, !cover.isEmpty else { continue }
                            let chunkStart = (idx / 5) * 5
                            let chunkLen = min(5, works.count - chunkStart)
                            let posInChunk = idx - chunkStart
                            let isHeroTile = (posInChunk == 0 && (chunkLen == 1 || chunkLen >= 3)) || (posInChunk == 3 && chunkLen == 4)
                            if isHeroTile {
                                heroCovers.append(cover)
                            } else {
                                regularCovers.append(cover)
                            }
                        }
                        if !heroCovers.isEmpty {
                            CoverImagePipeline.prefetch(urls: heroCovers, maxPixelSize: 520)
                        }
                        if !regularCovers.isEmpty {
                            CoverImagePipeline.prefetch(urls: regularCovers, maxPixelSize: 340)
                        }
                    }
                    if let onPrefetchIndex {
                        onPrefetchIndex(lastIdx, works.count)
                    }
                    if let onNearEnd, works.count >= 4, lastIdx >= max(0, works.count - 8) {
                        onNearEnd()
                    }
                }
            }
        }
    }
}

private struct HomeBentoChunkRowView: View {
    let source: SourceManifest
    let items: [CatalogWork]
    let flipHero: Bool
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        if items.count >= 3 {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    if !flipHero {
                        HomeBentoCardTileView(source: source, work: items[0], height: 248, isHero: true, onAddToPlaylist: onAddToPlaylist)
                            .frame(maxWidth: .infinity)
                    }
                    VStack(spacing: 12) {
                        HomeBentoCardTileView(source: source, work: items[1], height: 118, isHero: false, onAddToPlaylist: onAddToPlaylist)
                        HomeBentoCardTileView(source: source, work: items[2], height: 118, isHero: false, onAddToPlaylist: onAddToPlaylist)
                    }
                    .frame(maxWidth: .infinity)
                    if flipHero {
                        HomeBentoCardTileView(source: source, work: items[0], height: 248, isHero: true, onAddToPlaylist: onAddToPlaylist)
                            .frame(maxWidth: .infinity)
                    }
                }
                if items.count == 5 {
                    HStack(spacing: 12) {
                        HomeBentoCardTileView(source: source, work: items[3], height: 168, isHero: false, onAddToPlaylist: onAddToPlaylist)
                            .frame(maxWidth: .infinity)
                        HomeBentoCardTileView(source: source, work: items[4], height: 168, isHero: false, onAddToPlaylist: onAddToPlaylist)
                            .frame(maxWidth: .infinity)
                    }
                } else if items.count == 4 {
                    HomeBentoCardTileView(source: source, work: items[3], height: 164, isHero: true, onAddToPlaylist: onAddToPlaylist)
                }
            }
        } else if items.count == 2 {
            HStack(spacing: 12) {
                HomeBentoCardTileView(source: source, work: items[0], height: 176, isHero: false, onAddToPlaylist: onAddToPlaylist)
                    .frame(maxWidth: .infinity)
                HomeBentoCardTileView(source: source, work: items[1], height: 176, isHero: false, onAddToPlaylist: onAddToPlaylist)
                    .frame(maxWidth: .infinity)
            }
        } else if let only = items.first {
            HomeBentoCardTileView(source: source, work: only, height: 184, isHero: true, onAddToPlaylist: onAddToPlaylist)
        }
    }
}

private struct HomeCompactWorkListView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let works: [CatalogWork]
    var onPrefetchIndex: ((Int, Int) -> Void)? = nil
    var onNearEnd: (() -> Void)? = nil
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        let accent = source.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
        LazyVStack(spacing: 9) {
            ForEach(Array(works.enumerated()), id: \.element.id) { idx, work in
                CompatNavigationLink(value: Route.entry(for: work)) {
                    TrackRowView(
                        index: idx + 1,
                        sourceID: source.id,
                        item: work.primaryItem,
                        accent: accent,
                        sourceNameBadge: nil,
                        workOverride: work
                    )
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                .contextMenu {
                    HomeTrackContextMenuView(sourceID: source.id, item: work.primaryItem, work: work, onAddToPlaylist: onAddToPlaylist)
                }
                .onAppear {
                    if let onPrefetchIndex {
                        onPrefetchIndex(idx, works.count)
                    }
                    if let onNearEnd, works.count >= 4, idx >= max(0, works.count - 8) {
                        onNearEnd()
                    }
                }
            }
        }
    }
}

private struct HomeRegularWorkGridView: View {
    let source: SourceManifest
    let works: [CatalogWork]
    let columns: Int
    var onPrefetchIndex: ((Int, Int) -> Void)? = nil
    var onNearEnd: (() -> Void)? = nil
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns), spacing: 14) {
            ForEach(Array(works.enumerated()), id: \.element.id) { idx, work in
                CompatNavigationLink(value: Route.entry(for: work)) {
                    MediaCard(sourceID: source.id, item: work.primaryItem, design: source.design, sourceNameBadge: nil, workOverride: work)
                }
                .buttonStyle(TactileCardButtonStyle())
                .contextMenu {
                    HomeTrackContextMenuView(sourceID: source.id, item: work.primaryItem, work: work, onAddToPlaylist: onAddToPlaylist)
                }
                .onAppear {
                    if idx % 8 == 0 {
                        let end = min(works.count, idx + 14)
                        if idx + 1 < end {
                            let nextCovers = works[(idx + 1)..<end].compactMap { $0.coverURL ?? $0.primaryItem.coverURL }
                            CoverImagePipeline.prefetch(urls: nextCovers, maxPixelSize: 360)
                        }
                    }
                    if let onPrefetchIndex {
                        onPrefetchIndex(idx, works.count)
                    }
                    if let onNearEnd, works.count >= 4, idx >= max(0, works.count - 8) {
                        onNearEnd()
                    }
                }
            }
        }
    }
}

// MARK: - Opt-In Merged Hub with 4 Fixed Templates (O(1) Cached Works)

private struct HomeMergedEntry: Identifiable {
    var id: String { key }
    let key: String
    let idx: Int
    let source: SourceManifest
    let work: CatalogWork
}

private struct HomeMergedBentoChunk: Identifiable {
    let id: String
    let items: [HomeMergedEntry]

    static func chunk(_ entries: [HomeMergedEntry]) -> [HomeMergedBentoChunk] {
        var out: [HomeMergedBentoChunk] = []
        out.reserveCapacity((entries.count + 4) / 5)
        var i = 0
        while i < entries.count {
            let end = min(entries.count, i + 5)
            let slice = Array(entries[i..<end])
            if let first = slice.first {
                out.append(HomeMergedBentoChunk(id: first.key, items: slice))
            }
            i = end
        }
        return out
    }
}

private struct HomeMergedHubView: View {
    @EnvironmentObject private var app: AppModel
    let viewportWidth: CGFloat
    @Binding var mergedKindFilter: MediaKind?
    @Binding var activeSheet: HomeSheet?

    var body: some View {
        let sources = app.effectiveMergedSources
        let perSourceWorks: [(SourceManifest, [CatalogWork])] = sources.map { src in
            let effUps = app.effectiveMergedUpstreams(for: src)
            let validUps = Set(src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: src.id)).map(\.id))
            let isSubPageFiltered = !effUps.isEmpty && effUps.count < validUps.count
            let catalogWorks: [CatalogWork] = {
                if isSubPageFiltered {
                    let byUp = app.worksByUpstream(for: src).byUpstream
                    var picked: [CatalogWork] = []
                    var seenIDs = Set<String>()
                    for uid in effUps.sorted() {
                        for w in (byUp[uid] ?? []) where seenIDs.insert(w.id).inserted {
                            picked.append(w)
                        }
                    }
                    return picked.isEmpty ? app.groupedWorks(for: src) : picked
                }
                return app.groupedWorks(for: src)
            }()
            let browseWorks = app.browseState(for: src.id, upstreamIDs: effUps).works
            var combined = catalogWorks
            if !browseWorks.isEmpty {
                var seen = Set(catalogWorks.map(\.id))
                for bw in browseWorks where seen.insert(bw.id).inserted {
                    combined.append(bw)
                }
            }
            let works = combined.filter { mergedKindFilter == nil || $0.kind == mergedKindFilter }
            return (src, works)
        }
        // Round-robin interleave across merged sources/sub-pages with canonical title+kind deduplication
        let mergedWorks: [(SourceManifest, CatalogWork)] = {
            var out: [(SourceManifest, CatalogWork)] = []
            var seenCanonical = Set<String>()
            let maxCount = perSourceWorks.map { $0.1.count }.max() ?? 0
            for idx in 0..<maxCount {
                for (src, works) in perSourceWorks where idx < works.count {
                    let w = works[idx]
                    let canon = "\(w.kind.rawValue)::\(SearchRelevanceScorer.fold(w.title))"
                    if seenCanonical.insert(canon).inserted {
                        out.append((src, w))
                    }
                }
            }
            return out
        }()
        let mergedEntries: [HomeMergedEntry] = mergedWorks.enumerated().map { idx, pair in
            HomeMergedEntry(key: "\(pair.0.id.rawValue)::\(pair.1.id)", idx: idx, source: pair.0, work: pair.1)
        }
        let cols = HomeView.adaptiveColumns(for: viewportWidth, base: 2)
        let onAddToPlaylist: (SourceID, CatalogItem) -> Void = { sid, item in
            activeSheet = .addToPlaylist(sid, item)
        }

        VStack(alignment: .leading, spacing: 0) {
            HomeMergedHubHeaderView(
                sourceCount: sources.count,
                workCount: mergedWorks.count,
                mergedKindFilter: $mergedKindFilter,
                onOpenConfig: { activeSheet = .mergedConfig }
            )
            .padding(.bottom, 16)

            switch app.mergedTemplate {
            case .shelf:
                HomeMergedShelfView(perSourceWorks: perSourceWorks, onAddToPlaylist: onAddToPlaylist)
            case .catalog:
                HomeMergedCatalogView(entries: mergedEntries, onAddToPlaylist: onAddToPlaylist)
            case .gallery:
                HomeMergedGalleryView(entries: mergedEntries, cols: cols, kindFilterKey: mergedKindFilter?.rawValue ?? "all", onAddToPlaylist: onAddToPlaylist)
            case .editorial:
                HomeMergedEditorialView(entries: mergedEntries, cols: cols, kindFilterKey: mergedKindFilter?.rawValue ?? "all", onAddToPlaylist: onAddToPlaylist)
            case .bento:
                HomeMergedBentoView(entries: mergedEntries, kindFilterKey: mergedKindFilter?.rawValue ?? "all", onAddToPlaylist: onAddToPlaylist)
            }
        }
    }
}

private struct HomeMergedHubHeaderView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sourceCount: Int
    let workCount: Int
    @Binding var mergedKindFilter: MediaKind?
    let onOpenConfig: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(sourceCount) nguồn · \(workCount) mục")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.theme.secondaryInkColor)
                Spacer()
                Button {
                    HapticTap.light()
                    onOpenConfig()
                } label: {
                    Label("Chọn nguồn", systemImage: "checklist")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .liquidGlassCapsule(border: app.theme.hairlineBorderColor)
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MergedHomeTemplate.allCases) { tpl in
                        let picked = app.mergedTemplate == tpl
                        Button {
                            HapticTap.selection()
                            app.mergedTemplate = tpl
                            app.persistSoon()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tpl.symbol)
                                    .font(.caption.weight(.semibold))
                                Text(tpl.title)
                                    .font(.caption.weight(picked ? .semibold : .medium))
                            }
                            .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.chipUnselectedInk)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background {
                                if picked {
                                    Capsule()
                                        .fill(app.theme.filledAccentColor)
                                } else {
                                    Capsule()
                                        .fill(app.theme.chipUnselectedFill)
                                        .overlay(Capsule().strokeBorder(app.theme.chipBorderColor, lineWidth: 0.65))
                                }
                            }
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    MeineChoiceChip(title: "Tất cả", isSelected: mergedKindFilter == nil) {
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { mergedKindFilter = nil }
                    }
                    ForEach(MediaKind.allCases) { k in
                        MeineChoiceChip(title: k.accessibilityName, isSelected: mergedKindFilter == k) {
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { mergedKindFilter = k }
                        }
                    }
                }
            }
        }
    }
}

private struct HomeMergedShelfView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let perSourceWorks: [(SourceManifest, [CatalogWork])]
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(perSourceWorks.enumerated()), id: \.element.0.id) { idx, entry in
                let src = entry.0
                let works = entry.1
                if !works.isEmpty {
                    let accent = src.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center) {
                            XyrisSectionHeader(
                                title: src.name,
                                subtitle: nil,
                                accent: accent,
                                ink: app.theme.inkColor,
                                secondaryInk: app.theme.secondaryInkColor
                            )
                            Spacer()
                            Button("Mở riêng") {
                                HapticTap.selection()
                                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                    app.activeHomeSourceID = src.id.rawValue
                                    app.isMergedHome = false
                                }
                                app.persistSoon()
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accent)
                            .frame(minHeight: 44)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(works.prefix(20)) { work in
                                    CompatNavigationLink(value: Route.entry(for: work)) {
                                        MediaCard(sourceID: src.id, item: work.primaryItem, design: nil, sourceNameBadge: nil, workOverride: work)
                                            .frame(width: 162)
                                    }
                                    .buttonStyle(TactileCardButtonStyle())
                                    .contextMenu {
                                        HomeTrackContextMenuView(sourceID: src.id, item: work.primaryItem, work: work, onAddToPlaylist: onAddToPlaylist)
                                    }
                                }
                            }
                        }
                    }
                    .catalogReveal(index: idx, aboveFold: 4)
                    .padding(.bottom, 16)
                }
            }
        }
    }
}

private struct HomeMergedCatalogView: View {
    @EnvironmentObject private var app: AppModel
    let entries: [HomeMergedEntry]
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(entries) { entry in
                CompatNavigationLink(value: Route.entry(for: entry.work)) {
                    TrackRowView(
                        index: entry.idx + 1,
                        sourceID: entry.source.id,
                        item: entry.work.primaryItem,
                        accent: entry.source.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor,
                        sourceNameBadge: entry.source.name,
                        workOverride: entry.work
                    )
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                .contextMenu {
                    HomeTrackContextMenuView(sourceID: entry.source.id, item: entry.work.primaryItem, work: entry.work, onAddToPlaylist: onAddToPlaylist)
                }
                .catalogReveal(index: entry.idx, aboveFold: 6)
                .padding(.bottom, 9)
            }
        }
    }
}

private struct HomeMergedGalleryView: View {
    let entries: [HomeMergedEntry]
    let cols: Int
    let kindFilterKey: String
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: cols), spacing: 14) {
            ForEach(entries) { entry in
                CompatNavigationLink(value: Route.entry(for: entry.work)) {
                    MediaCard(sourceID: entry.source.id, item: entry.work.primaryItem, design: nil, sourceNameBadge: entry.source.name, workOverride: entry.work)
                }
                .buttonStyle(TactileCardButtonStyle())
                .contextMenu {
                    HomeTrackContextMenuView(sourceID: entry.source.id, item: entry.work.primaryItem, work: entry.work, onAddToPlaylist: onAddToPlaylist)
                }
                .catalogReveal(index: entry.idx, aboveFold: 6)
            }
        }
        .id("gallery-\(kindFilterKey)")
        .padding(.bottom, 16)
    }
}

private struct HomeMergedEditorialView: View {
    @EnvironmentObject private var app: AppModel
    let entries: [HomeMergedEntry]
    let cols: Int
    let kindFilterKey: String
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        let featured = Array(entries.prefix(8))
        let featuredKeys = Set(featured.map(\.key))
        let remainder = entries.filter { !featuredKeys.contains($0.key) }
        VStack(alignment: .leading, spacing: 18) {
            if !featured.isEmpty {
                XyrisCardDeck(entries: featured.map { ($0.source, $0.work.primaryItem) }, showSourceBadge: true)
                    .progressiveReveal(index: 1)
            }
            ForEach(Array(MediaKind.allCases.enumerated()), id: \.element.id) { idx, kind in
                let rows = remainder.filter { $0.work.kind == kind }
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        XyrisSectionHeader(
                            title: kind.accessibilityName,
                            subtitle: nil,
                            accent: app.theme.filledAccentColor,
                            ink: app.theme.inkColor,
                            secondaryInk: app.theme.secondaryInkColor
                        )
                        if kind == .music {
                            VStack(spacing: 8) {
                                ForEach(Array(rows.prefix(12).enumerated()), id: \.element.key) { rIdx, entry in
                                    CompatNavigationLink(value: Route.entry(for: entry.work)) {
                                        TrackRowView(
                                            index: rIdx + 1,
                                            sourceID: entry.source.id,
                                            item: entry.work.primaryItem,
                                            accent: app.theme.filledAccentColor,
                                            sourceNameBadge: entry.source.name,
                                            workOverride: entry.work
                                        )
                                    }
                                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                                    .contextMenu {
                                        HomeTrackContextMenuView(sourceID: entry.source.id, item: entry.work.primaryItem, work: entry.work, onAddToPlaylist: onAddToPlaylist)
                                    }
                                }
                            }
                        } else {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: cols), spacing: 14) {
                                ForEach(Array(rows.prefix(8))) { entry in
                                    CompatNavigationLink(value: Route.entry(for: entry.work)) {
                                        MediaCard(sourceID: entry.source.id, item: entry.work.primaryItem, design: nil, sourceNameBadge: entry.source.name, workOverride: entry.work)
                                    }
                                    .buttonStyle(TactileCardButtonStyle())
                                    .contextMenu {
                                        HomeTrackContextMenuView(sourceID: entry.source.id, item: entry.work.primaryItem, work: entry.work, onAddToPlaylist: onAddToPlaylist)
                                    }
                                }
                            }
                        }
                    }
                    .catalogReveal(index: idx + 1, aboveFold: 3)
                }
            }
        }
        .id("editorial-\(kindFilterKey)")
        .padding(.bottom, 16)
    }
}

private struct HomeMergedBentoView: View {
    let entries: [HomeMergedEntry]
    let kindFilterKey: String
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        let chunks = HomeMergedBentoChunk.chunk(entries)
        LazyVStack(spacing: 12) {
            ForEach(Array(chunks.enumerated()), id: \.element.id) { cIdx, chunk in
                HomeMergedBentoChunkRowView(
                    items: chunk.items,
                    flipHero: cIdx % 2 == 1,
                    onAddToPlaylist: onAddToPlaylist
                )
            }
        }
        .id("bento-\(kindFilterKey)")
        .padding(.bottom, 16)
    }
}

private struct HomeMergedBentoChunkRowView: View {
    let items: [HomeMergedEntry]
    let flipHero: Bool
    let onAddToPlaylist: (SourceID, CatalogItem) -> Void

    var body: some View {
        if items.count >= 3 {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    if !flipHero {
                        HomeBentoCardTileView(source: items[0].source, work: items[0].work, height: 248, isHero: true, sourceBadge: items[0].source.name, onAddToPlaylist: onAddToPlaylist)
                            .frame(maxWidth: .infinity)
                    }
                    VStack(spacing: 12) {
                        HomeBentoCardTileView(source: items[1].source, work: items[1].work, height: 118, isHero: false, sourceBadge: items[1].source.name, onAddToPlaylist: onAddToPlaylist)
                        HomeBentoCardTileView(source: items[2].source, work: items[2].work, height: 118, isHero: false, sourceBadge: items[2].source.name, onAddToPlaylist: onAddToPlaylist)
                    }
                    .frame(maxWidth: .infinity)
                    if flipHero {
                        HomeBentoCardTileView(source: items[0].source, work: items[0].work, height: 248, isHero: true, sourceBadge: items[0].source.name, onAddToPlaylist: onAddToPlaylist)
                            .frame(maxWidth: .infinity)
                    }
                }
                if items.count == 5 {
                    HStack(spacing: 12) {
                        HomeBentoCardTileView(source: items[3].source, work: items[3].work, height: 168, isHero: false, sourceBadge: items[3].source.name, onAddToPlaylist: onAddToPlaylist)
                            .frame(maxWidth: .infinity)
                        HomeBentoCardTileView(source: items[4].source, work: items[4].work, height: 168, isHero: false, sourceBadge: items[4].source.name, onAddToPlaylist: onAddToPlaylist)
                            .frame(maxWidth: .infinity)
                    }
                } else if items.count == 4 {
                    HomeBentoCardTileView(source: items[3].source, work: items[3].work, height: 164, isHero: true, sourceBadge: items[3].source.name, onAddToPlaylist: onAddToPlaylist)
                }
            }
        } else if items.count == 2 {
            HStack(spacing: 12) {
                HomeBentoCardTileView(source: items[0].source, work: items[0].work, height: 176, isHero: false, sourceBadge: items[0].source.name, onAddToPlaylist: onAddToPlaylist)
                    .frame(maxWidth: .infinity)
                HomeBentoCardTileView(source: items[1].source, work: items[1].work, height: 176, isHero: false, sourceBadge: items[1].source.name, onAddToPlaylist: onAddToPlaylist)
                    .frame(maxWidth: .infinity)
            }
        } else if let only = items.first {
            HomeBentoCardTileView(source: only.source, work: only.work, height: 184, isHero: true, sourceBadge: only.source.name, onAddToPlaylist: onAddToPlaylist)
        }
    }
}

enum Route: Hashable {
    case item(String, String, Int? = nil)
    case work(String, String)
    case collection(String)
    case genre(String, MediaKind?, String?)
    case creator(String, CreatorRole, MediaKind?, String?, String? = nil)

    static func entry(for work: CatalogWork) -> Route {
        work.shouldOpenDetailView
            ? .work(work.sourceID.rawValue, work.id)
            : .item(work.sourceID.rawValue, work.primaryItem.id)
    }

    private static func shouldMusicOpenDetail(_ item: CatalogItem) -> Bool {
        if MeineMusicUpstreamEngine.isTrackScheme(item.streamURL) || MeineMusicUpstreamEngine.isTrackScheme(item.detailURL) {
            return false
        }
        if MeineMusicUpstreamEngine.isCollectionScheme(item.detailURL) {
            return true
        }
        if let d = item.detailURL, (d.hasPrefix("hentaipark://detail|") || d.hasPrefix("vbook://detail|") || VaxUpstreamEngine.isDetailScheme(d)) {
            return true
        }
        return (item.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            && (item.detailURL?.isEmpty == false)
    }

    static func entry(sourceID: SourceID, item: CatalogItem, in catalog: [CatalogItem]) -> Route {
        if item.kind == .shorts || (item.kind == .music && !shouldMusicOpenDetail(item)) {
            return .item(sourceID.rawValue, item.id)
        }
        if let work = CatalogWorkGrouper.work(forWorkID: item.id, in: catalog, sourceID: sourceID) {
            return .work(sourceID.rawValue, work.id)
        }
        let cleanSeriesID = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return .work(sourceID.rawValue, cleanSeriesID.isEmpty ? item.id : cleanSeriesID)
    }

    @MainActor
    static func entry(source: SourceManifest, item: CatalogItem, app: AppModel) -> Route {
        app.registerTransientSearchItem(sourceID: source.id, item: item)
        if item.kind == .shorts || (item.kind == .music && !shouldMusicOpenDetail(item)) {
            return .item(source.id.rawValue, item.id)
        }
        if let work = app.work(forWorkID: item.id, in: source) {
            return .work(source.id.rawValue, work.id)
        }
        let cleanSeriesID = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return .work(source.id.rawValue, cleanSeriesID.isEmpty ? item.id : cleanSeriesID)
    }
}

// MARK: - 1-Tap Creator / Person Discovery View (Author · Director · Cast · Singer · Studio)

struct CreatorExploreView: View {
    let creatorName: String
    let role: CreatorRole
    let initialKind: MediaKind?
    let initialSourceID: SourceID?
    let initialUpstreamID: String?

    @EnvironmentObject private var app: AppModel
    @State private var selectedKind: MediaKind?
    @State private var scopeSameKindSources: Bool
    @State private var liveResults: [(sourceID: SourceID, work: CatalogWork)] = []
    @State private var loadingLive = false
    @State private var zoomedCover: (title: String, coverURL: String?, symbol: String, subtitle: String)? = nil

    init(
        creatorName: String,
        role: CreatorRole,
        initialKind: MediaKind?,
        initialSourceID: SourceID?,
        initialUpstreamID: String? = nil
    ) {
        self.creatorName = creatorName
        self.role = role
        self.initialKind = initialKind
        self.initialSourceID = initialSourceID
        self.initialUpstreamID = initialUpstreamID
        self._selectedKind = State(initialValue: initialKind)
        self._scopeSameKindSources = State(initialValue: initialSourceID == nil)
    }

    private let filterKinds: [(title: String, kind: MediaKind?)] = [
        ("Tất cả", nil),
        ("Phim", .cinema),
        ("Truyện tranh", .manga),
        ("Truyện chữ", .novel),
        ("Nhạc", .music)
    ]

    /// Verifies that a remote work actually belongs to `creatorName`, rejecting unverified bulk scraper dumps
    /// (e.g. WPCOMICS sites that ignore `?s=` and return 48 unrelated homepage/sidebar comics).
    static func isVerifiedCreatorWork(_ work: CatalogWork, creatorName: String) -> Bool {
        let needle = SearchRelevanceScorer.fold(creatorName)
        guard !needle.isEmpty else { return false }
        let creators = work.allCreators
        if !creators.isEmpty {
            return SearchRelevanceScorer.matchesCreator(queryName: creatorName, creators: creators)
                || SearchRelevanceScorer.fold(work.subtitle).contains(needle)
        }
        // Items from creator-scoped native endpoints (Danbooru/Yande.re/nHentai/E-Hentai/MangaDex/MusicFree artist)
        // carry the `meine:creator-hit` marker even when the card payload omits a separate author string.
        if work.tags.contains("meine:creator-hit") || work.primaryItem.tags.contains("meine:creator-hit") {
            return true
        }
        let tokens = needle.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { $0.count >= 2 }
        let hay = SearchRelevanceScorer.fold("\(work.title) \(work.subtitle) \(work.tags.joined(separator: " "))")
        if hay.contains(needle) { return true }
        return tokens.count >= 2 && tokens.allSatisfy { hay.contains($0) }
    }

    private var effectiveScopeSourceIDs: Set<String>? {
        if !scopeSameKindSources, let sid = initialSourceID {
            return [sid.rawValue]
        }
        if let sid = initialSourceID, let src = app.source(byID: sid) {
            return app.sameKindSourceIDs(for: src).sourceIDs
        }
        if let kind = initialKind {
            let matching = app.visibleSources.filter { app.primarySearchKind(for: $0) == kind }
            if !matching.isEmpty { return Set(matching.map(\.id.rawValue)) }
        }
        return nil
    }

    private var combinedWorks: [(id: String, sourceID: SourceID, work: CatalogWork)] {
        let local = app.localWorksForCreator(
            name: creatorName,
            role: role,
            kind: selectedKind,
            scopeSourceIDs: effectiveScopeSourceIDs
        )
        var seen = Set<String>()
        var out: [(id: String, sourceID: SourceID, work: CatalogWork)] = []
        for (sid, w) in local {
            let key = "\(sid.rawValue)::\(w.id)"
            if seen.insert(key).inserted {
                out.append((key, sid, w))
            }
        }
        for (sid, w) in liveResults {
            if let selectedKind, w.kind != selectedKind { continue }
            let key = "\(sid.rawValue)::\(w.id)"
            if seen.insert(key).inserted {
                out.append((key, sid, w))
            }
        }
        return out
    }

    var body: some View {
        let accent = app.theme.filledAccentColor
        let sourceNameByID = Dictionary(app.sources.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let works = combinedWorks

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Circle()
                        .fill(accent.opacity(0.18))
                        .frame(width: 52, height: 52)
                        .overlay(
                            Image(systemName: role.symbol)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(accent)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(creatorName)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(app.theme.inkColor)
                        HStack(spacing: 6) {
                            Text(role.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(accent.opacity(0.14), in: Capsule())
                            Text("\(works.count) tác phẩm")
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                            if loadingLive {
                                ProgressView().controlSize(.mini)
                            }
                        }
                    }
                    Spacer()
                }
                .padding(14)
                .background(app.theme.surfaceCardFill, in: app.theme.cardShape())
                .overlay(app.theme.cardShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: app.theme.uiTemplate.borderWidth))

                if initialSourceID != nil {
                    HStack(spacing: 8) {
                        MeineChoiceChip(title: "Nguồn hiện tại", isSelected: !scopeSameKindSources) {
                            scopeSameKindSources = false
                        }
                        MeineChoiceChip(title: "Các nguồn cùng loại", isSelected: scopeSameKindSources) {
                            scopeSameKindSources = true
                        }
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(filterKinds, id: \.title) { entry in
                            MeineChoiceChip(title: entry.title, isSelected: selectedKind == entry.kind) {
                                selectedKind = entry.kind
                            }
                        }
                    }
                }

                if works.isEmpty && !loadingLive {
                    VStack(spacing: 10) {
                        Image(systemName: role.symbol)
                            .font(.system(size: 32, weight: .ultraLight))
                            .foregroundStyle(app.theme.secondaryInkColor)
                        Text("Chưa tìm thấy tác phẩm khác của \(creatorName)")
                            .font(.subheadline)
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(works, id: \.id) { entry in
                            CompatNavigationLink(value: Route.entry(for: entry.work)) {
                                SearchResultRowView(
                                    sourceID: entry.sourceID,
                                    item: entry.work.primaryItem,
                                    work: entry.work,
                                    sourceNameBadge: sourceNameByID[entry.sourceID],
                                    onZoomCover: { title, coverURL, sym, sub in
                                        zoomedCover = (title, coverURL, sym, sub)
                                    }
                                )
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(creatorName)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(creatorName)|\(scopeSameKindSources)") {
            liveResults = []
            loadingLive = true
            defer { loadingLive = false }

            var seenKeys = Set<String>()
            var accumulated: [(sourceID: SourceID, work: CatalogWork)] = []

            @MainActor
            func ingestBatch(_ batch: [(SourceID, CatalogItem)]) {
                var addedAny = false
                for (sid, item) in batch {
                    let work = CatalogWorkGrouper.buildWork(from: [item], sourceID: sid)
                    guard Self.isVerifiedCreatorWork(work, creatorName: creatorName) else { continue }
                    let key = "\(sid.rawValue)::\(work.id)"
                    if seenKeys.insert(key).inserted {
                        accumulated.append((sid, work))
                        addedAny = true
                    }
                }
                if addedAny {
                    liveResults = accumulated
                }
            }

            let scopeIDs = effectiveScopeSourceIDs
            // Fast Phase 1: when viewing "Nguồn hiện tại" and origin upstream is known, query it first (~1s!)
            if !scopeSameKindSources,
               let sid = initialSourceID,
               let originUp = initialUpstreamID, !originUp.isEmpty {
                let firstRes = await app.liveSearchAPI(
                    creatorName,
                    scopeSourceIDs: [sid.rawValue],
                    scopeUpstreamID: originUp,
                    creatorRole: role,
                    onPartialBatch: { batch in
                        ingestBatch(batch)
                    }
                )
                guard !Task.isCancelled else { return }
                ingestBatch(firstRes.hits)

                // Follow up with remaining upstreams in the same source only if the source has multiple upstreams
                if let src = app.source(byID: sid) {
                    let otherUpIDs = Set(
                        src.activeUpstreams(includeNSFW: app.effectiveShowNSFW(for: sid))
                            .map(\.id)
                            .filter { $0 != originUp }
                    )
                    if !otherUpIDs.isEmpty {
                        let restRes = await app.liveSearchAPI(
                            creatorName,
                            scopeSourceIDs: [sid.rawValue],
                            scopeUpstreamIDs: otherUpIDs,
                            creatorRole: role,
                            onPartialBatch: { batch in
                                ingestBatch(batch)
                            }
                        )
                        guard !Task.isCancelled else { return }
                        ingestBatch(restRes.hits)
                    }
                }
            } else {
                let result = await app.liveSearchAPI(
                    creatorName,
                    scopeSourceIDs: scopeIDs,
                    creatorRole: role,
                    onPartialBatch: { batch in
                        ingestBatch(batch)
                    }
                )
                guard !Task.isCancelled else { return }
                ingestBatch(result.hits)
            }
        }
        .overlay {
            if let zoom = zoomedCover {
                CoverZoomOverlayModal(
                    title: zoom.title,
                    subtitle: zoom.subtitle,
                    coverURL: zoom.coverURL,
                    fallbackSymbol: zoom.symbol
                ) {
                    zoomedCover = nil
                }
            }
        }
    }
}

// MARK: - 1-Tap Genre Discovery View (Phim · Truyện tranh · Truyện chữ across Local & Online Sources)

struct GenreExploreView: View {
    let genreName: String
    let initialKind: MediaKind?
    let initialSourceID: SourceID?
    let initialUpstreamIDs: Set<String>
    let initialGenre: SourceGenre?

    @EnvironmentObject private var app: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedKind: MediaKind?
    @State private var scopeAllSources: Bool
    @State private var liveResults: [(sourceID: SourceID, work: CatalogWork)] = []
    @State private var currentPage = 1
    @State private var hasNextPage = false
    @State private var loadingLive = false
    @State private var loadingMore = false

    init(
        genreName: String,
        initialKind: MediaKind?,
        initialSourceID: SourceID?,
        initialUpstreamIDs: Set<String> = [],
        initialGenre: SourceGenre? = nil
    ) {
        self.genreName = genreName
        self.initialKind = initialKind
        self.initialSourceID = initialSourceID
        self.initialUpstreamIDs = initialUpstreamIDs
        self.initialGenre = initialGenre
        self._selectedKind = State(initialValue: initialKind)
        self._scopeAllSources = State(initialValue: initialSourceID == nil)
    }

    private let filterKinds: [(title: String, kind: MediaKind?)] = [
        ("Tất cả", nil),
        ("Phim", .cinema),
        ("Truyện tranh", .manga),
        ("Truyện chữ", .novel)
    ]

    private struct GenreHitRow: Identifiable {
        let id: String
        let sourceID: SourceID
        let work: CatalogWork
    }

    private var scopedUpstreamIDsForSource: Set<String> {
        guard !scopeAllSources, let sid = initialSourceID, let src = app.source(byID: sid) else { return [] }
        let incNSFW = app.effectiveShowNSFW(for: src.id)
        let activeUps = src.browsableUpstreams(includeNSFW: incNSFW)
        let valid = Set(activeUps.map(\.id))
        let inter = initialUpstreamIDs.intersection(valid)
        return inter.isEmpty ? app.effectiveUpstreamIDs(for: src) : inter
    }

    private func resolveTargetGenre() -> SourceGenre {
        if let initialGenre, !initialGenre.id.isEmpty {
            return initialGenre
        }
        if !scopeAllSources, let sid = initialSourceID, app.source(byID: sid) != nil {
            let ups = scopedUpstreamIDsForSource
            let st = app.browseState(for: sid, upstreamIDs: ups)
            if let matched = st.genres.first(where: {
                GenreSlugHelper.matches($0.name, query: genreName) || GenreSlugHelper.matches($0.slug, query: genreName)
            }) {
                return matched
            }
        }
        let slug = GenreSlugHelper.slugify(genreName)
        return SourceGenre(id: slug, name: genreName, slug: slug)
    }

    private func loadGenrePage(reset: Bool) async {
        let targetPage = reset ? 1 : (currentPage + 1)
        if reset {
            loadingLive = true
            liveResults = []
            currentPage = 1
            hasNextPage = false
        } else {
            guard !loadingMore, !loadingLive, hasNextPage else { return }
            loadingMore = true
        }
        defer {
            if reset { loadingLive = false } else { loadingMore = false }
        }

        let sid = scopeAllSources ? nil : initialSourceID
        let ups = scopeAllSources ? Set<String>() : scopedUpstreamIDsForSource
        let targetGenre = resolveTargetGenre()
        let res = await app.liveBrowseGenrePage(
            [targetGenre],
            matchAll: false,
            page: targetPage,
            kind: selectedKind,
            sourceID: sid,
            upstreamIDs: ups
        )
        guard !Task.isCancelled else { return }
        currentPage = targetPage
        hasNextPage = res.hasNextPage
        if reset {
            liveResults = res.works
        } else {
            var seen = Set(liveResults.map { "\($0.sourceID.rawValue)::\($0.work.id)" })
            for hit in res.works {
                let key = "\(hit.sourceID.rawValue)::\(hit.work.id)"
                if seen.insert(key).inserted {
                    liveResults.append(hit)
                }
            }
        }
    }

    var body: some View {
        let activeSourceScope = scopeAllSources ? nil : initialSourceID
        let scopedUps = scopedUpstreamIDsForSource
        let rawLocalHits = app.worksMatchingGenre(genreName, kind: selectedKind, sourceID: activeSourceScope)
        let filteredLocalByUpstream: [(sourceID: SourceID, work: CatalogWork)] = {
            guard !scopeAllSources, !scopedUps.isEmpty, let sid = initialSourceID,
                  let src = app.source(byID: sid),
                  src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: src.id)).count > 1 else {
                return rawLocalHits
            }
            return rawLocalHits.filter { hit in
                hit.work.episodes.contains { ep in
                    scopedUps.contains { uid in AppModel.itemMatchesUpstream(ep, upstreamID: uid) }
                }
            }
        }()
        var seenLocal = Set<String>()
        let localHits: [GenreHitRow] = filteredLocalByUpstream.compactMap { hit in
            let key = "\(hit.sourceID.rawValue)::\(hit.work.id)"
            guard seenLocal.insert(key).inserted else { return nil }
            return GenreHitRow(id: key, sourceID: hit.sourceID, work: hit.work)
        }
        var seenOnline = seenLocal
        let onlineOnly: [GenreHitRow] = liveResults.compactMap { hit in
            guard selectedKind == nil || hit.work.kind == selectedKind else { return nil }
            let key = "\(hit.sourceID.rawValue)::\(hit.work.id)"
            guard seenOnline.insert(key).inserted else { return nil }
            return GenreHitRow(id: key, sourceID: hit.sourceID, work: hit.work)
        }
        let sourceByID = Dictionary(app.sources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let cols = sizeClass == .regular ? 4 : 2

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filterKinds, id: \.title) { entry in
                            MeineChoiceChip(title: entry.title, isSelected: selectedKind == entry.kind) {
                                selectedKind = entry.kind
                            }
                        }
                        if initialSourceID != nil {
                            MeineChoiceChip(
                                title: scopeAllSources ? "Mọi nguồn" : "Chỉ nguồn này",
                                isSelected: !scopeAllSources
                            ) {
                                scopeAllSources.toggle()
                            }
                        }
                    }
                }

                if !onlineOnly.isEmpty {
                    Text("Từ nguồn (\(onlineOnly.count)\(hasNextPage ? "+" : ""))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: cols), spacing: 14) {
                        ForEach(Array(onlineOnly.enumerated()), id: \.element.id) { idx, hit in
                            let src = sourceByID[hit.sourceID]
                            CompatNavigationLink(value: Route.entry(for: hit.work)) {
                                MediaCard(
                                    sourceID: hit.sourceID,
                                    item: hit.work.primaryItem,
                                    design: src?.design,
                                    sourceNameBadge: scopeAllSources ? src?.name : nil,
                                    workOverride: hit.work
                                )
                            }
                            .buttonStyle(TactileCardButtonStyle())
                            .contextMenu {
                                SourceDownloadContextMenuItems(sourceID: hit.sourceID, work: hit.work)
                                Button {
                                    app.toggleVault(sourceID: hit.sourceID, item: hit.work.primaryItem)
                                } label: {
                                    Label(
                                        app.inVault(sourceID: hit.sourceID, item: hit.work.primaryItem) ? "Bỏ lưu" : "Lưu vào Thư viện",
                                        systemImage: app.inVault(sourceID: hit.sourceID, item: hit.work.primaryItem) ? "bookmark.slash" : "bookmark"
                                    )
                                }
                            }
                            .onAppear {
                                if hasNextPage, !loadingMore, idx >= onlineOnly.count - 3 {
                                    Task { await loadGenrePage(reset: false) }
                                }
                            }
                        }
                    }
                }

                if !localHits.isEmpty {
                    Text(onlineOnly.isEmpty ? "Trong thư viện (\(localHits.count))" : "Thêm từ thư viện (\(localHits.count))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, onlineOnly.isEmpty ? 0 : 4)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: cols), spacing: 14) {
                        ForEach(localHits) { hit in
                            let src = sourceByID[hit.sourceID]
                            CompatNavigationLink(value: Route.entry(for: hit.work)) {
                                MediaCard(
                                    sourceID: hit.sourceID,
                                    item: hit.work.primaryItem,
                                    design: src?.design,
                                    sourceNameBadge: scopeAllSources ? src?.name : nil,
                                    workOverride: hit.work
                                )
                            }
                            .buttonStyle(TactileCardButtonStyle())
                            .contextMenu {
                                SourceDownloadContextMenuItems(sourceID: hit.sourceID, work: hit.work)
                                Button {
                                    app.toggleVault(sourceID: hit.sourceID, item: hit.work.primaryItem)
                                } label: {
                                    Label(
                                        app.inVault(sourceID: hit.sourceID, item: hit.work.primaryItem) ? "Bỏ lưu" : "Lưu vào Thư viện",
                                        systemImage: app.inVault(sourceID: hit.sourceID, item: hit.work.primaryItem) ? "bookmark.slash" : "bookmark"
                                    )
                                }
                            }
                        }
                    }
                }

                if loadingLive || loadingMore {
                    HStack(spacing: 8) {
                        ProgressView().tint(app.theme.filledAccentColor)
                        Text(loadingMore ? "Đang tải thêm trang \(currentPage + 1)…" : "Đang tải toàn bộ tác phẩm thể loại \"\(genreName)\"…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                } else if hasNextPage {
                    Button {
                        HapticTap.selection()
                        Task { await loadGenrePage(reset: false) }
                    } label: {
                        Label("Tải thêm trang \(currentPage + 1)", systemImage: "arrow.down.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(app.theme.filledAccentColor.opacity(0.12), in: app.theme.pillShape())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                if localHits.isEmpty && onlineOnly.isEmpty && !loadingLive {
                    VStack(spacing: 10) {
                        Image(systemName: "tag.slash")
                            .font(.system(size: 36, weight: .ultraLight))
                            .foregroundStyle(.secondary)
                        Text("Chưa có thêm tác phẩm thuộc thể loại \"\(genreName)\"")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .compatTrackScrollMotionGate()
        .onDisappear {
            ScrollMotionGate.shared.isScrolling = false
        }
        .background(Color.clear)
        .navigationTitle(genreName)
        .navigationBarTitleDisplayMode(.large)
        .hidesMeineTabBar()
        .task(id: "\(genreName)|\(selectedKind?.rawValue ?? "all")|\(scopeAllSources)") {
            await loadGenrePage(reset: true)
        }
    }
}

// MARK: - Isolated Leaf Views (Prevent progress/download/hydration mutations from invalidating HomeView & Cards)

private struct ContinueRibbonSection: View {
    @EnvironmentObject private var app: AppModel
    let allowedIDs: [SourceID]
    let accent: Color

    var body: some View {
        let items = deduplicatedRecentWorks()
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tiếp tục")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(items, id: \.snap.ref) { entry in
                            CompatNavigationLink(value: Route.item(entry.sourceID.rawValue, entry.item.id)) {
                                HStack(spacing: 10) {
                                    ZStack {
                                        app.theme.controlShape()
                                            .fill(accent.opacity(0.18))
                                        if entry.item.coverURL != nil {
                                            CachedCoverImage(urlString: entry.item.coverURL, fallbackSymbol: entry.item.symbol, maxPixelSize: 144)
                                        } else {
                                            Image(systemName: entry.item.symbol)
                                                .font(.callout.weight(.semibold))
                                                .foregroundStyle(accent)
                                        }
                                    }
                                    .frame(width: 40, height: 40)
                                    .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.displayTitle)
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if let frac = entry.snap.completionFraction {
                                            ProgressView(value: frac)
                                                .tint(accent)
                                                .frame(width: 88)
                                        } else {
                                            Text(entry.item.artist ?? entry.item.kind.accessibilityName)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))
                            .contextMenu {
                                SourceDownloadContextMenuItems(sourceID: entry.sourceID, item: entry.item)
                                Button {
                                    app.toggleVault(sourceID: entry.sourceID, item: entry.item)
                                } label: {
                                    Label(
                                        app.inVault(sourceID: entry.sourceID, item: entry.item) ? "Bỏ lưu" : "Lưu vào Thư viện",
                                        systemImage: app.inVault(sourceID: entry.sourceID, item: entry.item) ? "bookmark.slash" : "bookmark"
                                    )
                                }
                                Divider()
                                Button(role: .destructive) {
                                    HapticTap.light()
                                    app.removeProgressCompletely(for: entry.snap.ref, includeSiblingEpisodes: true)
                                } label: {
                                    Label("Xoá khỏi lịch sử", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func deduplicatedRecentWorks() -> [(sourceID: SourceID, item: CatalogItem, displayTitle: String, snap: ProgressSnapshot)] {
        let allowed = Set(allowedIDs)
        let sorted = app.sortedRecentSnapshots
            .filter { allowed.contains($0.ref.sourceID) }
        var seenWorkKeys = Set<String>()
        var out: [(SourceID, CatalogItem, String, ProgressSnapshot)] = []
        out.reserveCapacity(6)
        for snap in sorted {
            guard let item = app.item(sourceID: snap.ref.sourceID, itemID: snap.ref.itemID.rawValue) else { continue }
            let work = app.source(byID: snap.ref.sourceID).flatMap { app.work(forWorkID: item.id, in: $0) }
            let dedupKey = "\(snap.ref.sourceID.rawValue)|\(work?.id ?? item.seriesID ?? item.id)"
            guard seenWorkKeys.insert(dedupKey).inserted else { continue }
            out.append((snap.ref.sourceID, item, work?.title ?? item.title, snap))
            if out.count >= 6 { break }
        }
        return out
    }
}

private struct SourceHydratingBanner: View {
    @EnvironmentObject private var app: AppModel
    let sourceID: String
    let isCatalogEmpty: Bool
    var isBrowseLoading: Bool = false
    var activeUpstreamIDs: Set<String> = []
    let accent: Color
    var onOpenWebView: (() -> Void)? = nil

    var body: some View {
        let isHydrating = isBrowseLoading
            || app.hydratingSourceIDs.contains(sourceID)
            || app.updatingSourceIDs.contains(sourceID)
            || app.loadingSplitCatalogIDs.contains(sourceID)
        let sid = SourceID(rawValue: sourceID)
        let sourceObj = app.source(byID: sid)
        let hydrationError = app.sourceHydrationErrors[sourceID]

        if isHydrating && isCatalogEmpty {
            HStack(spacing: 12) {
                ProgressView()
                    .tint(accent)
                Text("Đang tải…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(16)
            .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
        } else if isCatalogEmpty {
            let isLocalBookmarked = app.localBookmarks.contains(where: { $0.sourceIDRaw == sourceID })
            let isDynamic = sourceObj?.hasDynamicUpstream == true
            VStack(spacing: 10) {
                Image(systemName: isLocalBookmarked ? "folder.badge.plus" : (hydrationError != nil ? "exclamationmark.icloud" : "tray"))
                    .font(.system(size: 32, weight: .ultraLight))
                    .foregroundStyle(hydrationError != nil ? Color.orange : .secondary)
                Text(isLocalBookmarked ? "Thư mục trống" : (hydrationError != nil ? "Không tải được dữ liệu" : "Chưa có dữ liệu"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                if let hydrationError, !hydrationError.isEmpty {
                    Text(hydrationError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if isLocalBookmarked {
                    Text("Thêm tệp vào thư mục Tệp › Meine rồi Quét lại.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if isDynamic {
                    Text("Kiểm tra link/quyền truy cập rồi Thử tải lại.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                if isLocalBookmarked {
                    MeineActionButton(title: "Quét lại thư mục", systemImage: "arrow.clockwise", prominent: true) {
                        Task { _ = await app.rescanLocalSource(sid) }
                    }
                    .frame(maxWidth: 220)
                } else if isDynamic {
                    HStack(spacing: 10) {
                        MeineActionButton(title: "Thử tải lại", systemImage: "arrow.clockwise", prominent: true) {
                            Task {
                                VaxJSRuntime.shared.clearScriptCache()
                                VaxUpstreamEngine.clearDeadHosts()
                                MusicFreeJSRuntime.shared.clearScriptCache()
                                app.sourceHydrationErrors.removeValue(forKey: sourceID)
                                await BrowsePageCache.shared.clear(sourceID: sourceID)
                                await SourceGenreCache.shared.clear(sourceID: sourceID)
                                if let src = app.source(byID: sid) {
                                    let includeNSFW = app.effectiveShowNSFW(for: sid)
                                    let effectiveUps = activeUpstreamIDs.isEmpty ? app.effectiveUpstreamIDs(for: src) : activeUpstreamIDs
                                    if UpstreamRunner.supportsBrowseTabs(for: src, includeNSFW: includeNSFW, upstreamIDs: effectiveUps) {
                                        await app.loadBrowseTabAndWait(sourceID: sid, upstreamIDs: effectiveUps, reset: true, forceNetworkRefresh: true)
                                    } else {
                                        await app.rehydrateSource(sid, force: true, upstreamIDs: effectiveUps)
                                    }
                                } else {
                                    await app.rehydrateSource(sid, force: true)
                                }
                            }
                        }
                        if let onOpenWebView {
                            MeineActionButton(title: "Mở WebView", systemImage: "globe", prominent: false) {
                                onOpenWebView()
                            }
                        }
                    }
                    .frame(maxWidth: 320)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
        }
    }
}

private struct CardProgressBar: View {
    @EnvironmentObject private var app: AppModel
    let sourceID: SourceID
    let item: CatalogItem
    let accent: Color

    var body: some View {
        if let progress = app.progress(for: app.mediaRef(sourceID: sourceID, item: item))?.completionFraction, progress > 0.01 {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.28))
                    Capsule().fill(accent).frame(width: max(4, g.size.width * min(1, progress)))
                }
            }
            .frame(height: 3)
            .padding(9)
        }
    }
}

private struct CardTopRightBadge: View {
    @EnvironmentObject private var app: AppModel
    let sourceID: SourceID
    let itemID: String
    let displayRating: Double?

    var body: some View {
        if app.downloads.isDownloaded(sourceID: sourceID, itemID: itemID) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.caption)
                .foregroundStyle(app.theme.successColor)
                .padding(4)
                .background(.black.opacity(0.46), in: app.theme.pillShape())
                .overlay(app.theme.pillShape().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.65))
        } else if let rating = displayRating, rating > 0, rating <= 10 {
            HStack(spacing: 2) {
                Image(systemName: "star.fill").font(.caption2)
                Text(String(format: "%.1f", rating)).font(.caption2.weight(.bold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(.black.opacity(0.48), in: app.theme.pillShape())
            .overlay(app.theme.pillShape().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.65))
        }
    }
}

// MARK: - Persistent Search Session & Cover Zoom Modal

@MainActor
private final class HomeSearchSessionState: ObservableObject {
    @Published var query: String = ""
    @Published var selectedKind: MediaKind? = nil
    @Published var activeGenres: Set<String> = []
    @Published var genreMatchAll: Bool = false
    @Published var localResults: [(SourceID, CatalogWork)] = []
    @Published var remoteResults: [(id: String, sourceID: SourceID, item: CatalogItem, work: CatalogWork)] = []
    @Published var localSearching = false
    @Published var apiSearching = false
    @Published var apiErrors: [String] = []
    @Published var lastTappedResultID: String? = nil
    @Published var didSeedInitialGenres = false
    var searchGen: Int = 0
    var localTask: Task<Void, Never>?
    var apiTask: Task<Void, Never>?

    func cancelAndReset() {
        localTask?.cancel()
        apiTask?.cancel()
        searchGen &+= 1
        localResults = []
        remoteResults = []
        apiErrors = []
        localSearching = false
        apiSearching = false
        lastTappedResultID = nil
    }
}

private struct CoverZoomOverlayModal: View {
    let title: String
    let subtitle: String
    let coverURL: String?
    let fallbackSymbol: String
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.76)
                .ignoresSafeArea()
                .onTapGesture {
                    HapticTap.light()
                    onDismiss()
                }
            VStack(spacing: 14) {
                Group {
                    if let coverURL, !coverURL.isEmpty {
                        CachedCoverImage(urlString: coverURL, fallbackSymbol: fallbackSymbol, maxPixelSize: 1200)
                            .aspectRatio(contentMode: .fit)
                    } else {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white.opacity(0.12))
                            .frame(width: 240, height: 320)
                            .overlay(
                                Image(systemName: fallbackSymbol)
                                    .font(.system(size: 54, weight: .light))
                                    .foregroundStyle(.white.opacity(0.8))
                            )
                    }
                }
                .frame(maxWidth: 320, maxHeight: 460)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.45), radius: 24, y: 10)

                VStack(spacing: 4) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24)

                Button {
                    HapticTap.light()
                    onDismiss()
                } label: {
                    Label("Đóng", systemImage: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
        .zIndex(900)
    }
}

// MARK: - Isolated Zero-Lag Search Overlay (Relevance-Ranked · In-Genre · Same-Kind Scope · Scroll Preserving)

private struct SourceSearchOverlayView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var session: HomeSearchSessionState
    @Binding var scopeMode: HomeSearchScopeMode
    let activeSource: SourceManifest?
    let currentSourceID: SourceID?
    let currentSourceName: String?
    let mergedSourceIDs: Set<String>?
    let currentUpstreamIDs: Set<String>
    let currentUpstreamName: String?
    let initialActiveGenres: Set<String>
    let initialGenreMatchAll: Bool
    let isMergedHome: Bool
    var onRestoreScroll: (String) -> Void
    var onOpenReverseImageSearch: () -> Void
    var onClose: () -> Void

    @FocusState private var fieldFocused: Bool
    @State private var zoomedCover: (title: String, coverURL: String?, symbol: String, subtitle: String)? = nil

    private let searchKinds: [(title: String, kind: MediaKind?)] = [
        ("Tất cả", nil),
        ("Phim", .cinema),
        ("Truyện tranh", .manga),
        ("Truyện chữ", .novel),
        ("Nhạc", .music)
    ]

    private var sameKindInfo: (kind: MediaKind?, sourceIDs: Set<String>) {
        if isMergedHome {
            return (nil, Set(app.visibleSources.map(\.id.rawValue)))
        }
        return app.sameKindSourceIDs(for: activeSource)
    }

    /// "Toàn nguồn" scopes strictly to ALL sources of the active source's kind (e.g. Manga -> all Manga sources only!),
    /// unless the user explicitly taps a different MediaKind chip.
    private var effectiveScopeSourceIDs: Set<String>? {
        switch scopeMode {
        case .allSources:
            if let explicitKind = session.selectedKind {
                let matching = app.visibleSources.filter { app.primarySearchKind(for: $0) == explicitKind }
                if !matching.isEmpty { return Set(matching.map(\.id.rawValue)) }
                return nil
            }
            let same = sameKindInfo.sourceIDs
            return same.isEmpty ? nil : same
        case .currentSite:
            if isMergedHome {
                return mergedSourceIDs
            }
            return currentSourceID.map { Set([$0.rawValue]) }
        }
    }

    private var effectiveScopeUpstreamIDs: Set<String> {
        guard scopeMode == .currentSite, !isMergedHome else { return [] }
        return currentUpstreamIDs
    }

    private var hasLiveAPISearchInScope: Bool {
        !app.liveSearchableSources(scopeSourceIDs: effectiveScopeSourceIDs).isEmpty
    }

    private var currentScopeTitle: String {
        if let currentUpstreamName, !currentUpstreamName.isEmpty, !isMergedHome {
            return "Trang: \(currentUpstreamName)"
        }
        if isMergedHome {
            return "Nhóm nguồn này"
        }
        if let currentSourceName, !currentSourceName.isEmpty {
            return "Nguồn: \(currentSourceName)"
        }
        return "Trang này"
    }

    private var allScopeTitle: String {
        let info = sameKindInfo
        if let explicitKind = session.selectedKind {
            let count = app.visibleSources.filter { app.primarySearchKind(for: $0) == explicitKind }.count
            return "Toàn nguồn \(explicitKind.vietnameseShortTitle) (\(max(count, 1)))"
        }
        if let k = info.kind, !isMergedHome {
            return "Toàn nguồn \(k.vietnameseShortTitle) (\(info.sourceIDs.count))"
        }
        return "Toàn nguồn (\(app.visibleSources.count))"
    }

    private struct UnifiedSearchRow: Identifiable {
        let id: String
        let sourceID: SourceID
        let item: CatalogItem
        let work: CatalogWork
        let score: Int
        let creatorBadge: String?
        let isRemoteOnly: Bool
    }

    var body: some View {
        let trimmed = session.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceNameByID = Dictionary(app.sources.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let activeKindFilter: MediaKind? = {
            if let explicit = session.selectedKind { return explicit }
            if scopeMode == .allSources && !isMergedHome, let k = sameKindInfo.kind { return k }
            return nil
        }()

        // Merge local + remote into ONE relevance-ranked list sorted strictly by keyword accuracy (NOT grouped by source!)
        let activeGenresSnapshot = session.activeGenres
        let genreMatchAllSnapshot = session.genreMatchAll
        let unifiedRows: [UnifiedSearchRow] = {
            guard !trimmed.isEmpty else { return [] }
            var byCanonical: [String: UnifiedSearchRow] = [:]

            func consider(sourceID: SourceID, item: CatalogItem, work: CatalogWork, isRemoteOnly: Bool) {
                if let kf = activeKindFilter {
                    let kindMatches = (work.kind == kf)
                        || (kf == .cinema && work.kind == .shortFilm)
                    if !kindMatches { return }
                }
                if !activeGenresSnapshot.isEmpty {
                    let hasGenres = !work.genres.isEmpty || !work.tags.isEmpty
                    if hasGenres && !SearchRelevanceScorer.matchesGenres(
                        workGenres: work.genres,
                        workTags: work.tags,
                        selectedGenres: activeGenresSnapshot,
                        matchAll: genreMatchAllSnapshot
                    ) {
                        return
                    }
                }
                let epTitles = work.episodes.count > 1 ? Array(work.episodes.prefix(16).map(\.title)) : []
                let ann = SearchRelevanceScorer.score(
                    query: trimmed,
                    title: work.title,
                    subtitle: work.subtitle,
                    creators: work.allCreators,
                    genres: work.genres,
                    tags: work.tags,
                    episodeTitles: epTitles
                )
                // Remote API results that didn't include matched text in local fields still stay valid (ranked below direct matches)
                let score = ann?.score ?? (isRemoteOnly ? 110 : 0)
                guard score > 0 else { return }
                let badge: String? = {
                    guard let r = ann?.matchedCreatorRole, let n = ann?.matchedCreatorName else { return nil }
                    return "\(r.title): \(n)"
                }()
                let rowID = "\(sourceID.rawValue)::\(work.id)"
                let row = UnifiedSearchRow(
                    id: rowID,
                    sourceID: sourceID,
                    item: item,
                    work: work,
                    score: score,
                    creatorBadge: badge,
                    isRemoteOnly: isRemoteOnly
                )
                if let existing = byCanonical[rowID] {
                    if row.score > existing.score || (existing.isRemoteOnly && !row.isRemoteOnly) {
                        byCanonical[rowID] = row
                    }
                } else {
                    byCanonical[rowID] = row
                }
            }

            // Guard against broken remote scrapers that ignore `?s=` and dump >=14 unrelated homepage comics:
            // if a remote source returned >=14 items and ZERO of them match the query in any field, discard that dump!
            var remoteCountBySource: [SourceID: Int] = [:]
            var remoteMatchedBySource: [SourceID: Int] = [:]
            for entry in session.remoteResults {
                remoteCountBySource[entry.sourceID, default: 0] += 1
                let epTitles = entry.work.episodes.count > 1 ? Array(entry.work.episodes.prefix(8).map(\.title)) : []
                if SearchRelevanceScorer.score(
                    query: trimmed,
                    title: entry.work.title,
                    subtitle: entry.work.subtitle,
                    creators: entry.work.allCreators,
                    genres: entry.work.genres,
                    tags: entry.work.tags,
                    episodeTitles: epTitles
                ) != nil {
                    remoteMatchedBySource[entry.sourceID, default: 0] += 1
                }
            }
            let suspectDumpSources: Set<SourceID> = Set(
                remoteCountBySource.compactMap { (sid, count) in
                    (count >= 14 && (remoteMatchedBySource[sid] ?? 0) == 0) ? sid : nil
                }
            )

            for pair in session.localResults {
                consider(sourceID: pair.0, item: pair.1.primaryItem, work: pair.1, isRemoteOnly: false)
            }
            for entry in session.remoteResults where !suspectDumpSources.contains(entry.sourceID) {
                consider(sourceID: entry.sourceID, item: entry.item, work: entry.work, isRemoteOnly: true)
            }
            return byCanonical.values.sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                if lhs.work.title.count != rhs.work.title.count { return lhs.work.title.count < rhs.work.title.count }
                return lhs.work.title.localizedStandardCompare(rhs.work.title) == .orderedAscending
            }
        }()

        let scopedSourceID: SourceID? = (scopeMode == .currentSite && !isMergedHome)
            ? currentSourceID
            : nil
        let quickGenres = Array(
            app.availableGenres(for: activeKindFilter, sourceID: scopedSourceID, upstreamIDs: effectiveScopeUpstreamIDs).prefix(18)
        )

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if session.apiSearching || session.localSearching {
                    ProgressView()
                        .controlSize(.small)
                        .tint(app.theme.filledAccentColor)
                } else {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                TextField(
                    session.activeGenres.isEmpty
                        ? "Tìm tên, tác giả, đạo diễn, diễn viên, ca sĩ…"
                        : "Tìm trong thể loại đang chọn…",
                    text: $session.query
                )
                    .focused($fieldFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .foregroundStyle(app.theme.inkColor)
                    .onSubmit {
                        triggerSearch(immediate: true)
                    }
                    .compatOnChange(of: session.query) { _, _ in
                        triggerSearch(immediate: false)
                    }
                if !session.query.isEmpty {
                    Button {
                        session.query = ""
                        session.cancelAndReset()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .frame(width: 40, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Xóa từ khóa")
                }
                Button {
                    HapticTap.light()
                    fieldFocused = false
                    onOpenReverseImageSearch()
                } label: {
                    Image(systemName: "camera.viewfinder")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tìm kiếm bằng hình ảnh")
            }
            .frame(minHeight: 44)
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .meineSurface(.floatingChrome, cornerRadius: 24, border: app.theme.hairlineBorderColor)

            // 2-Button Search Scope Toggle: Trang/Nguồn này vs Toàn nguồn CÙNG LOẠI
            HStack(spacing: 8) {
                Button {
                    HapticTap.selection()
                    scopeMode = .currentSite
                } label: {
                    Label(currentScopeTitle, systemImage: "doc.text.magnifyingglass")
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .foregroundStyle(scopeMode == .currentSite ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(scopeMode == .currentSite ? app.theme.filledAccentColor : app.theme.chipUnselectedFill, in: app.theme.pillShape())
                        .overlay(app.theme.pillShape().strokeBorder(scopeMode == .currentSite ? Color.clear : app.theme.chipBorderColor, lineWidth: 0.7))
                }
                .buttonStyle(.plain)

                Button {
                    HapticTap.selection()
                    scopeMode = .allSources
                } label: {
                    Label(allScopeTitle, systemImage: "rectangle.stack.badge.magnifyingglass")
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .foregroundStyle(scopeMode == .allSources ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(scopeMode == .allSources ? app.theme.filledAccentColor : app.theme.chipUnselectedFill, in: app.theme.pillShape())
                        .overlay(app.theme.pillShape().strokeBorder(scopeMode == .allSources ? Color.clear : app.theme.chipBorderColor, lineWidth: 0.7))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }

            // Active In-Genre Search Filter Chips (tap x to clear, or tap genres below to scope search strictly within a genre!)
            if !session.activeGenres.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                                .font(.caption2)
                            Text("Trong thể loại:")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(app.theme.filledAccentColor)

                        ForEach(session.activeGenres.sorted(), id: \.self) { g in
                            Button {
                                HapticTap.light()
                                session.activeGenres.remove(g)
                                if !trimmed.isEmpty { triggerSearch(immediate: true) }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(g)
                                        .font(.caption2.weight(.semibold))
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(app.theme.filledAccentColor, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if session.activeGenres.count > 1 {
                            Button {
                                HapticTap.selection()
                                session.genreMatchAll.toggle()
                                if !trimmed.isEmpty { triggerSearch(immediate: true) }
                            } label: {
                                Text(session.genreMatchAll ? "Khớp tất cả" : "Khớp bất kỳ")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(app.theme.inkColor)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(app.theme.chipUnselectedFill, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if isMergedHome || sameKindInfo.kind == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(searchKinds, id: \.title) { entry in
                            MeineChoiceChip(title: entry.title, isSelected: session.selectedKind == entry.kind) {
                                session.selectedKind = entry.kind
                                if !trimmed.isEmpty { triggerSearch(immediate: true) }
                            }
                        }
                    }
                }
            }

            if hasLiveAPISearchInScope && !session.apiErrors.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(app.theme.warningColor)
                    Text(session.apiErrors.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(app.theme.warningColor)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        session.apiErrors = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đóng thông báo lỗi")
                }
                .padding(.leading, 12)
                .padding(.trailing, 2)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(app.theme.warningColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if trimmed.isEmpty {
                if !quickGenres.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Lọc & tìm trong thể loại")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(app.theme.secondaryInkColor)
                            Spacer()
                            if let firstPicked = session.activeGenres.first {
                                CompatNavigationLink(value: Route.genre(firstPicked, activeKindFilter, scopedSourceID?.rawValue)) {
                                    Text("Xem toàn bộ \"\(firstPicked)\"")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 4)

                        let pillShape = app.theme.pillShape()
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(quickGenres, id: \.name) { entry in
                                    let picked = session.activeGenres.contains(entry.name)
                                    Button {
                                        HapticTap.selection()
                                        if picked {
                                            session.activeGenres.remove(entry.name)
                                        } else {
                                            session.activeGenres.insert(entry.name)
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: picked ? "checkmark.circle.fill" : "tag.fill")
                                                .font(.caption2)
                                                .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                            Text(entry.name)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                            Text("\(entry.count)")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(picked ? app.theme.filledAccentInkColor.opacity(0.85) : app.theme.secondaryInkColor)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(picked ? app.theme.filledAccentColor : app.theme.chipUnselectedFill, in: pillShape)
                                        .overlay(pillShape.strokeBorder(picked ? Color.clear : app.theme.chipBorderColor, lineWidth: 0.7))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                } else {
                    Text("Nhập tên tác phẩm, tác giả, đạo diễn, diễn viên hoặc ca sĩ…")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .padding(.horizontal, 4)
                }
            } else if unifiedRows.isEmpty && !session.localSearching && !session.apiSearching {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 34, weight: .ultraLight))
                        .foregroundStyle(app.theme.secondaryInkColor)
                    Text(session.activeGenres.isEmpty ? "Không thấy kết quả" : "Không thấy kết quả trong thể loại đã chọn")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.secondaryInkColor)
                    if !session.activeGenres.isEmpty {
                        Button {
                            HapticTap.light()
                            session.activeGenres.removeAll()
                            triggerSearch(immediate: true)
                        } label: {
                            Label("Bỏ lọc thể loại và tìm lại", systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: app.theme.pillShape())
                        }
                        .buttonStyle(.plain)
                    } else {
                        CompatNavigationLink(value: Route.genre(trimmed, activeKindFilter, scopedSourceID?.rawValue)) {
                            Label("Tìm theo thể loại \"\(trimmed)\"", systemImage: "tag.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: app.theme.pillShape())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            } else {
                HStack(spacing: 6) {
                    Text("\(unifiedRows.count) kết quả · Xếp theo độ khớp từ khoá")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(app.theme.secondaryInkColor)
                    if session.apiSearching {
                        ProgressView().controlSize(.mini)
                    }
                    Spacer()
                }
                .padding(.horizontal, 4)

                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(unifiedRows) { entry in
                        let cover = app.downloads.localCoverURL(sourceID: entry.sourceID, itemID: entry.item.id)?.absoluteString ?? entry.work.coverURL ?? entry.item.coverURL
                        CompatNavigationLink(value: Route.entry(for: entry.work)) {
                            SearchResultRowView(
                                sourceID: entry.sourceID,
                                item: entry.item,
                                work: entry.work,
                                sourceNameBadge: (isMergedHome || scopeMode == .allSources) ? sourceNameByID[entry.sourceID] : nil,
                                creatorMatchBadge: entry.creatorBadge,
                                onZoomCover: { title, cURL, sym, sub in
                                    zoomedCover = (title, cURL, sym, sub)
                                }
                            )
                        }
                        .id(entry.id)
                        .simultaneousGesture(TapGesture().onEnded {
                            session.lastTappedResultID = entry.id
                            fieldFocused = false
                        })
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                        .contextMenu {
                            if cover != nil {
                                Button {
                                    HapticTap.light()
                                    zoomedCover = (entry.work.title, cover, entry.item.symbol, entry.work.subtitle)
                                } label: {
                                    Label("Phóng to ảnh bìa", systemImage: "arrow.up.left.and.arrow.down.right")
                                }
                            }
                            SourceDownloadContextMenuItems(sourceID: entry.sourceID, work: entry.work)
                            Button {
                                app.toggleVault(sourceID: entry.sourceID, item: entry.item)
                            } label: {
                                Label(
                                    app.inVault(sourceID: entry.sourceID, item: entry.item) ? "Bỏ lưu" : "Lưu vào Thư viện",
                                    systemImage: app.inVault(sourceID: entry.sourceID, item: entry.item) ? "bookmark.slash" : "bookmark"
                                )
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if let zoom = zoomedCover {
                CoverZoomOverlayModal(
                    title: zoom.title,
                    subtitle: zoom.subtitle,
                    coverURL: zoom.coverURL,
                    fallbackSymbol: zoom.symbol
                ) {
                    zoomedCover = nil
                }
            }
        }
        .onAppear {
            app.isSearchingSource = true
            if !session.didSeedInitialGenres && !initialActiveGenres.isEmpty {
                session.activeGenres = initialActiveGenres
                session.genreMatchAll = initialGenreMatchAll
                session.didSeedInitialGenres = true
            }
            if let pending = app.pendingCrossSourceSearch?.trimmingCharacters(in: .whitespacesAndNewlines), !pending.isEmpty {
                app.pendingCrossSourceSearch = nil
                scopeMode = .allSources
                session.query = pending
                triggerSearch(immediate: true)
            } else if let anchorID = session.lastTappedResultID, !session.query.isEmpty {
                // Returning from a tapped search result: preserve exact scroll position and DO NOT pop keyboard!
                onRestoreScroll(anchorID)
            } else if session.query.isEmpty {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    fieldFocused = true
                }
            }
        }
        .compatOnChange(of: app.pendingCrossSourceSearch) { _, pending in
            guard let pending = pending?.trimmingCharacters(in: .whitespacesAndNewlines), !pending.isEmpty else { return }
            app.pendingCrossSourceSearch = nil
            scopeMode = .allSources
            session.query = pending
            triggerSearch(immediate: true)
        }
        .onDisappear {
            app.isSearchingSource = false
            // Keep finished results & scroll anchor intact when pushing WorkDetailView!
        }
        .compatOnChange(of: scopeMode) { _, _ in
            if !session.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                triggerSearch(immediate: true)
            }
        }
        .compatOnChange(of: currentSourceID) { _, _ in
            session.didSeedInitialGenres = false
            if !session.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                triggerSearch(immediate: true)
            }
        }
        .compatOnChange(of: currentUpstreamIDs) { _, _ in
            if !session.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                triggerSearch(immediate: true)
            }
        }
        .task(id: session.apiErrors) {
            guard !session.apiErrors.isEmpty else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            session.apiErrors = []
        }
    }

    private nonisolated static func buildRemoteEntries(
        _ rawHits: [(SourceID, CatalogItem)]
    ) -> [(id: String, sourceID: SourceID, item: CatalogItem, work: CatalogWork)] {
        var seen = Set<String>()
        var out: [(id: String, sourceID: SourceID, item: CatalogItem, work: CatalogWork)] = []
        out.reserveCapacity(rawHits.count)
        for pair in rawHits {
            let key = "r::\(pair.0.rawValue)::\(pair.1.id)"
            guard seen.insert(key).inserted else { continue }
            let work = CatalogWorkGrouper.buildWork(from: [pair.1], sourceID: pair.0)
            out.append((key, pair.0, pair.1, work))
        }
        return out
    }

    private func triggerSearch(immediate: Bool) {
        session.localTask?.cancel()
        session.apiTask?.cancel()
        session.searchGen &+= 1
        let gen = session.searchGen
        let trimmed = session.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            session.cancelAndReset()
            return
        }
        let scope = effectiveScopeSourceIDs
        let upScope = effectiveScopeUpstreamIDs
        let activeGenres = session.activeGenres
        let matchAll = session.genreMatchAll
        let kindFilter: MediaKind? = session.selectedKind ?? ((scopeMode == .allSources && !isMergedHome) ? sameKindInfo.kind : nil)

        session.localTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            guard !Task.isCancelled, gen == session.searchGen else { return }
            session.localSearching = true
            let hits = await app.fastSearchWorks(
                query: trimmed,
                scopeSourceIDs: scope,
                scopeUpstreamIDs: upScope,
                genres: activeGenres,
                genreMatchAll: matchAll,
                kindFilter: kindFilter,
                limit: 120
            )
            guard !Task.isCancelled, gen == session.searchGen else { return }
            session.localResults = hits
            session.localSearching = false
        }

        guard hasLiveAPISearchInScope else {
            session.remoteResults = []
            session.apiErrors = []
            session.apiSearching = false
            return
        }

        session.apiTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 240_000_000)
            }
            guard !Task.isCancelled, gen == session.searchGen else { return }
            session.apiSearching = true
            session.apiErrors = []
            session.remoteResults = []
            let result = await app.liveSearchAPI(
                trimmed,
                scopeSourceIDs: scope,
                scopeUpstreamIDs: upScope,
                genres: activeGenres,
                genreMatchAll: matchAll
            ) { batch in
                guard gen == session.searchGen else { return }
                let builtBatch = Self.buildRemoteEntries(batch)
                var seen = Set(session.remoteResults.map(\.id))
                for entry in builtBatch where seen.insert(entry.id).inserted {
                    session.remoteResults.append(entry)
                }
            }
            guard !Task.isCancelled, gen == session.searchGen else { return }
            let builtFinal = await Task.detached(priority: .userInitiated) {
                Self.buildRemoteEntries(result.hits)
            }.value
            guard !Task.isCancelled, gen == session.searchGen else { return }
            session.remoteResults = builtFinal
            session.apiErrors = result.errors
            session.apiSearching = false
        }
    }
}

private struct SearchResultRowView: View {
    @EnvironmentObject private var app: AppModel
    let sourceID: SourceID
    let item: CatalogItem
    let work: CatalogWork
    let sourceNameBadge: String?
    var creatorMatchBadge: String? = nil
    var onZoomCover: ((_ title: String, _ coverURL: String?, _ symbol: String, _ subtitle: String) -> Void)? = nil

    var body: some View {
        let cover = app.downloads.localCoverURL(sourceID: sourceID, itemID: item.id)?.absoluteString ?? work.coverURL ?? item.coverURL
        let accent = app.theme.filledAccentColor
        let badge = work.countBadge ?? item.badge

        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accent.opacity(0.16))
                if cover != nil {
                    CachedCoverImage(urlString: cover, fallbackSymbol: item.symbol, maxPixelSize: 160)
                        .frame(width: 46, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Image(systemName: item.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                }
            }
            .frame(width: 46, height: 60)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onLongPressGesture(minimumDuration: 0.35) {
                guard let onZoomCover else { return }
                HapticTap.medium()
                onZoomCover(work.title, cover, item.symbol, work.subtitle)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(work.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                    .lineLimit(2)
                if let creatorMatchBadge, !creatorMatchBadge.isEmpty {
                    Text(creatorMatchBadge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    if let sourceNameBadge, !sourceNameBadge.isEmpty {
                        Text(sourceNameBadge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                    }
                    Text(work.subtitle)
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let badge, !badge.isEmpty {
                Text(badge)
                    .font(.system(.caption2, design: .monospaced).weight(.medium))
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(app.theme.chipUnselectedFill, in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(app.theme.surfaceCardFill, in: app.theme.cardShape())
        .overlay(app.theme.cardShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: app.theme.uiTemplate.borderWidth))
        .accessibilityElement(children: .combine)
    }
}

private extension MediaKind {
    var vietnameseShortTitle: String {
        switch self {
        case .cinema, .shortFilm: return "Phim"
        case .manga: return "Truyện tranh"
        case .novel: return "Truyện chữ"
        case .music: return "Nhạc"
        case .shorts: return "Phim ngắn"
        }
    }
}

// MARK: - Compact Track / Catalog Row (Clean Apple Music / Xyris Index Style)

struct TrackRowView: View {
    @EnvironmentObject private var app: AppModel
    var index: Int = 0
    var sourceID: SourceID
    var item: CatalogItem
    var accent: Color
    var sourceNameBadge: String?
    var workOverride: CatalogWork? = nil

    private var lyricBadge: String? {
        let known: [String] = ["TTML", "YRC", "KRC", "QRC", "ELRC", "LRC", "ASS", "SRT", "LYRIC"]
        if let found = item.tags.first(where: { known.contains($0.uppercased()) }) {
            return found.uppercased()
        }
        if let rawURL = item.lyricsURL, let fmt = LyricParser.formatFromFilename(rawURL) {
            return fmt.badge
        }
        if item.lyrics != nil || item.lyricsURL != nil {
            return "LRC"
        }
        return nil
    }

    private var subtitleLine: String {
        let raw: String = {
            if let workOverride, !workOverride.subtitle.isEmpty { return workOverride.subtitle }
            if let a = item.artist, !a.isEmpty { return a }
            if let al = item.album, !al.isEmpty { return al }
            return item.subtitle
        }()
        return CatalogWorkGrouper.stripInternalNoiseTokens(from: raw)
    }

    var body: some View {
        let isNowPlaying = app.activeAudioSourceID == sourceID && app.activeAudioItem?.id == item.id
        let isOffline = app.downloads.isDownloaded(sourceID: sourceID, itemID: item.id)
        let displayTitle = workOverride?.title ?? item.title
        let displayBadge = workOverride?.countBadge ?? item.badge
        let palette = ArtworkColorExtractor.deterministicPalette(for: displayTitle + item.id)
        let cover = app.downloads.localCoverURL(sourceID: sourceID, itemID: item.id)?.absoluteString ?? workOverride?.coverURL ?? item.coverURL
        let coverShape = app.theme.controlShape()

        HStack(spacing: 12) {
            if index > 0 {
                Text("\(index)")
                    .font(.system(.subheadline, design: .rounded).monospacedDigit().weight(index <= 3 ? .black : .bold))
                    .foregroundStyle(index <= 3 ? accent : .secondary)
                    .frame(minWidth: 22, alignment: .center)
            }

            ZStack {
                coverShape
                    .fill(
                        LinearGradient(
                            colors: [palette.first ?? accent, (palette.dropFirst().first ?? accent).opacity(0.75)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                if cover != nil {
                    CachedCoverImage(urlString: cover, fallbackSymbol: item.symbol, maxPixelSize: 144)
                        .frame(width: 48, height: 48)
                    if isNowPlaying {
                        coverShape
                            .fill(.black.opacity(0.36))
                        Image(systemName: "waveform")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                    }
                } else {
                    Image(systemName: isNowPlaying ? "waveform" : item.symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 48, height: 48)
            .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)

            VStack(alignment: .leading, spacing: 3) {
                Text(displayTitle)
                    .font(.subheadline.weight(isNowPlaying ? .bold : .semibold))
                    .foregroundStyle(isNowPlaying ? accent : .primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if let sourceNameBadge, !sourceNameBadge.isEmpty {
                        Text(sourceNameBadge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                    }
                    Text(subtitleLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 5) {
                    if isOffline {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(app.theme.successColor)
                    }
                    if let lTag = lyricBadge {
                        Text(lTag)
                            .font(.system(.caption2, design: .monospaced).weight(.semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.14), in: app.theme.pillShape())
                    } else if let badge = displayBadge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(.caption2, design: .monospaced).weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                if let dur = item.duration, dur > 1 {
                    Text(TimeCodes.format(dur))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: isNowPlaying ? accent.opacity(0.45) : app.theme.hairlineBorderColor)
        .accessibilityElement(children: .combine)
        .task(id: item.id) {
            if item.kind == .music && (item.coverURL == nil || item.coverURL?.contains("meine-artwork-cache") == true || item.duration == nil) {
                await app.harvestMetadataForItem(sourceID: sourceID, itemID: item.id)
            }
        }
    }
}

// MARK: - Xyris-Inspired 3D Fanned Card Deck Carousel

struct XyrisCardDeck: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var entries: [(SourceManifest, CatalogItem)]
    var showSourceBadge: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 14) {
                ForEach(Array(entries.enumerated()), id: \.element.1.id) { idx, pair in
                    let src = pair.0
                    let item = pair.1
                    let work = app.work(forWorkID: item.id, in: src)
                    let displayTitle = work?.title ?? item.title
                    let accent = src.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
                    let palette = ArtworkColorExtractor.deterministicPalette(for: displayTitle + item.id)
                    let isAccentSurface = idx % 3 == 1
                    let cardRoute = work.map { Route.entry(for: $0) } ?? Route.entry(source: src, item: item, app: app)

                    CompatNavigationLink(value: cardRoute) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                Text(showSourceBadge ? src.name : item.kind.accessibilityName)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                Spacer()
                                if let r = work?.rating ?? item.rating, r > 0, r <= 10 {
                                    Text(String(format: "★ %.1f", r))
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                } else if let b = work?.countBadge ?? item.badge {
                                    Text(b)
                                        .font(.caption2.weight(.semibold))
                                }
                            }
                            .foregroundStyle(isAccentSurface ? Color.white.opacity(0.85) : app.theme.secondaryInkColor)

                            Spacer(minLength: 4)

                            Text(displayTitle)
                                .font(.system(.title3, design: .serif).weight(.medium))
                                .foregroundStyle(isAccentSurface ? .white : app.theme.inkColor)
                                .lineLimit(2)

                            Text(CatalogWorkGrouper.stripInternalNoiseTokens(from: work?.subtitle ?? item.artist ?? item.subtitle))
                                .font(.caption)
                                .foregroundStyle(isAccentSurface ? Color.white.opacity(0.82) : app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                        .padding(16)
                        .frame(width: 218, height: 196, alignment: .leading)
                        .background {
                            if isAccentSurface {
                                let radius = app.theme.cardCornerRadius
                                ZStack {
                                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [palette.first ?? accent, accent.opacity(0.92)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [.black.opacity(0.22), .black.opacity(0.56)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                }
                            }
                        }
                        .modifier(ConditionalGlassCard(enabled: !isAccentSurface, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor))
                    }
                    .buttonStyle(TactileCardButtonStyle())
                    .contextMenu {
                        SourceDownloadContextMenuItems(sourceID: src.id, item: item, work: work)
                        Button {
                            app.toggleVault(sourceID: src.id, item: item)
                        } label: {
                            Label(
                                app.inVault(sourceID: src.id, item: item) ? "Bỏ lưu" : "Lưu vào Thư viện",
                                systemImage: app.inVault(sourceID: src.id, item: item) ? "bookmark.slash" : "bookmark"
                            )
                        }
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
        }
    }
}

private struct ConditionalGlassCard: ViewModifier {
    var enabled: Bool
    var cornerRadius: CGFloat
    var border: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.liquidGlassCard(cornerRadius: cornerRadius, border: border)
        } else {
            content
        }
    }
}

// MARK: - MediaCard (Full Per-Source Theme + Work-First Grouping + Clean Typography)

struct MediaCard: View {
    @EnvironmentObject private var app: AppModel
    var sourceID: SourceID
    var item: CatalogItem
    var design: SourceDesignTheme? = nil
    var sourceNameBadge: String? = nil
    var workOverride: CatalogWork? = nil

    private var lyricBadge: String? {
        guard item.kind == .music else { return nil }
        let known: [String] = ["TTML", "YRC", "KRC", "QRC", "ELRC", "LRC", "ASS", "SRT", "LYRIC"]
        if let found = item.tags.first(where: { known.contains($0.uppercased()) }) {
            return found.uppercased()
        }
        if let rawURL = item.lyricsURL, let fmt = LyricParser.formatFromFilename(rawURL) {
            return fmt.badge
        }
        if item.lyrics != nil || item.lyricsURL != nil {
            return "LRC"
        }
        return nil
    }

    var body: some View {
        let displayTitle = workOverride?.title ?? item.title
        let rawSubtitle = workOverride?.subtitle ?? (item.artist ?? item.subtitle)
        let displaySubtitle = CatalogWorkGrouper.stripInternalNoiseTokens(from: rawSubtitle)
        let displayBadge = workOverride?.countBadge ?? item.badge
        let displayRating = workOverride?.rating ?? item.rating
        let coverURL = workOverride?.coverURL ?? item.coverURL
        let palette = ArtworkColorExtractor.deterministicPalette(for: displayTitle + item.id)
        let accent = design?.usableAccentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
        let radius = CGFloat(design?.cornerRadius ?? Double(app.theme.cardCornerRadius))
        let cardStyle = design?.cardStyle ?? "glass"
        let isMinimal = cardStyle == "minimal"
        let isPosterBleed = cardStyle == "posterBleed"
        let isOutlined = cardStyle == "outlined"
        let isEditorial = cardStyle == "editorial"
        let customSurfaceHex = design?.surfaceHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        let customSurface = (customSurfaceHex?.isEmpty == false) ? customSurfaceHex.map(Color.init(hex:)) : nil
        let resolvedInk: Color = {
            if let hex = design?.inkHex, !hex.isEmpty { return Color(hex: hex) }
            if let surfHex = customSurfaceHex, !surfHex.isEmpty { return Color.contrastingInk(forHex: surfHex) }
            return .primary
        }()
        let resolvedSubInk: Color = {
            if let surfHex = customSurfaceHex, !surfHex.isEmpty {
                return Color.contrastingInk(forHex: surfHex).opacity(0.68)
            }
            return .secondary
        }()
        let cardShape = app.theme.cardShape(cornerRadiusOverride: radius)

        let coverHeight: CGFloat = {
            switch design?.posterAspect {
            case "poster": return 204
            case "square": return 154
            case "wide": return 108
            case "landscape": return 128
            default:
                if isPosterBleed { return 212 }
                switch item.kind {
                case .music: return 154
                case .novel: return 192
                case .cinema, .shortFilm, .shorts, .manga: return 204
                }
            }
        }()

        let titleFont: Font = {
            switch design?.fontStyle {
            case "editorialSerif": return .system(.subheadline, design: .serif).weight(.semibold)
            case "rounded": return .system(.subheadline, design: .rounded).weight(.semibold)
            case "monoTech": return .system(.footnote, design: .monospaced).weight(.semibold)
            default: return .system(.subheadline, design: app.theme.displayFontDesign).weight(.semibold)
            }
        }()

        let cardPad: CGFloat = isMinimal ? 4 : 8
        let innerRadius: CGFloat = max(6, radius - cardPad)

        Group {
            if isPosterBleed {
                ZStack(alignment: .bottomLeading) {
                    posterArtView(coverURL: coverURL, palette: palette, accent: accent, corner: radius, displayBadge: displayBadge, displayRating: displayRating)
                    LinearGradient(
                        colors: [.clear, .clear, .black.opacity(0.84)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayTitle)
                            .font(titleFont)
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(displaySubtitle)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                    .padding(11)
                }
                .frame(height: coverHeight)
                .meineMediaFrame(cornerRadius: radius)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    posterArtView(coverURL: coverURL, palette: palette, accent: accent, corner: innerRadius, displayBadge: displayBadge, displayRating: displayRating)
                        .frame(height: coverHeight)

                    VStack(alignment: .leading, spacing: 3) {
                        if let sourceNameBadge, !sourceNameBadge.isEmpty {
                            Text(sourceNameBadge)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(accent)
                                .lineLimit(1)
                        }
                        Text(displayTitle)
                            .font(titleFont)
                            .foregroundStyle(resolvedInk)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if !displaySubtitle.isEmpty {
                            Text(displaySubtitle)
                                .font(.caption)
                                .foregroundStyle(resolvedSubInk)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.bottom, 2)
                }
                .padding(cardPad)
                .background {
                    if let customSurface {
                        ZStack {
                            if app.theme.uiTemplate == .neoBrutal {
                                cardShape
                                    .fill(app.theme.chipBorderColor)
                                    .offset(x: 4, y: 4)
                            }
                            cardShape.fill(customSurface)
                        }
                    } else if isOutlined || isEditorial {
                        cardShape.fill(app.theme.surfaceCardFill)
                    }
                }
                .overlay {
                    if isOutlined {
                        cardShape.strokeBorder(accent.opacity(0.45), lineWidth: 1.0)
                    } else if isEditorial {
                        cardShape.strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                    } else if customSurface != nil && !isMinimal {
                        cardShape.strokeBorder(app.theme.chipBorderColor, lineWidth: app.theme.effectiveBorderWidth)
                    }
                }
                .modifier(ConditionalGlassCard(enabled: !isMinimal && !isOutlined && !isEditorial && customSurface == nil, cornerRadius: radius, border: app.theme.hairlineBorderColor))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(displayTitle), \(item.kind.accessibilityName)")
        .task(id: item.id) {
            if item.kind == .music && (item.coverURL == nil || item.coverURL?.contains("meine-artwork-cache") == true || item.duration == nil) {
                await app.harvestMetadataForItem(sourceID: sourceID, itemID: item.id)
            }
        }
    }

    private func posterArtView(
        coverURL: String?,
        palette: [Color],
        accent: Color,
        corner: CGFloat,
        displayBadge: String?,
        displayRating: Double?
    ) -> some View {
        let shape = app.theme.cardShape(cornerRadiusOverride: corner)
        let pillShape = app.theme.pillShape()
        return ZStack(alignment: .topLeading) {
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            palette.first ?? app.theme.primaryColor,
                            (palette.dropFirst().first ?? accent).opacity(0.86)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            CachedCoverImage(urlString: coverURL, fallbackSymbol: item.symbol, maxPixelSize: 360)

            HStack(spacing: 4) {
                if let lTag = lyricBadge {
                    Text(lTag)
                        .font(.system(.caption2, design: .monospaced).weight(.bold))
                        .foregroundStyle(design?.accentHex.map { Color.contrastingInk(forHex: $0) } ?? app.theme.filledAccentInkColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(accent.opacity(0.90), in: pillShape)
                } else if let badge = displayBadge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(.caption2, design: .monospaced).weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(.black.opacity(0.48), in: pillShape)
                        .overlay(pillShape.strokeBorder(Color.white.opacity(0.28), lineWidth: 0.65))
                }
                Spacer()
                CardTopRightBadge(sourceID: sourceID, itemID: item.id, displayRating: displayRating)
            }
            .padding(8)

            VStack {
                Spacer()
                CardProgressBar(sourceID: sourceID, item: item, accent: accent)
            }
        }
        .meineMediaFrame(cornerRadius: corner)
    }
}

// MARK: - Complete SDUI v2 Renderer (Full Creative Freedom + Work-First Grouping)

struct SDUIView: View {
    @EnvironmentObject private var app: AppModel
    var node: SDUINode
    var source: SourceManifest
    var containerWidth: CGFloat = 390
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>
    var onOpenFilter: ([String]) -> Void
    var onAddToPlaylist: ((SourceID, CatalogItem) -> Void)? = nil

    var body: some View {
        SDUIBlock(
            node: node,
            source: source,
            containerWidth: containerWidth,
            selectedCategory: $selectedCategory,
            activeFilterTags: $activeFilterTags,
            onOpenFilter: onOpenFilter,
            onAddToPlaylist: onAddToPlaylist
        )
    }
}

private struct SDUISourceTabsView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var tabs: [SDUITabPage]
    var source: SourceManifest
    var containerWidth: CGFloat
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>
    var onOpenFilter: ([String]) -> Void
    var onAddToPlaylist: ((SourceID, CatalogItem) -> Void)?

    @State private var activeTabIndex = 0
    @Namespace private var sduiTabNS

    var body: some View {
        let accent = source.design?.usableAccentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
        let safeIdx = tabs.indices.contains(activeTabIndex) ? activeTabIndex : 0

        VStack(alignment: .leading, spacing: 14) {
            // Visually distinct underlined editorial tab rail (never looks like a duplicate pill row above genreStrip)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { idx, tab in
                        let on = idx == safeIdx
                        Button {
                            HapticTap.selection()
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
                                activeTabIndex = idx
                            }
                        } label: {
                            VStack(spacing: 6) {
                                HStack(spacing: 6) {
                                    if let sym = tab.symbol, !sym.isEmpty {
                                        Image(systemName: sym).font(.caption.weight(.semibold))
                                    }
                                    Text(tab.title)
                                        .font(.system(.subheadline, design: app.theme.uiTemplate.labelFontDesign).weight(on ? .bold : .medium))
                                }
                                .foregroundStyle(on ? accent : .secondary)

                                ZStack {
                                    Rectangle()
                                        .fill(Color.clear)
                                        .frame(height: 2.5)
                                    if on {
                                        if reduceMotion {
                                            Rectangle()
                                                .fill(accent)
                                                .frame(height: 2.5)
                                        } else {
                                            Rectangle()
                                                .fill(accent)
                                                .frame(height: 2.5)
                                                .matchedGeometryEffect(id: "sduiActiveTab", in: sduiTabNS)
                                        }
                                    }
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 2)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.primary.opacity(0.10))
                    .frame(height: 0.75)
            }

            if tabs.indices.contains(safeIdx) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(tabs[safeIdx].children.enumerated()), id: \.offset) { _, child in
                        SDUIBlock(
                            node: child,
                            source: source,
                            containerWidth: containerWidth,
                            selectedCategory: $selectedCategory,
                            activeFilterTags: $activeFilterTags,
                            onOpenFilter: onOpenFilter,
                            onAddToPlaylist: onAddToPlaylist
                        )
                    }
                }
            }
        }
    }
}

private struct SDUIFilterContext {
    let source: SourceManifest
    let selectedCategory: String
    let activeFilterTags: Set<String>

    func matchesActiveFilter(_ item: CatalogItem) -> Bool {
        let catMatch = selectedCategory == "Tất cả" || item.kind.accessibilityName == selectedCategory
        if activeFilterTags.isEmpty { return catMatch }
        let candidates = item.tags + item.genres
        let allMatched = activeFilterTags.allSatisfy { filterTag in
            candidates.contains { GenreSlugHelper.matches($0, query: filterTag) }
        }
        return catMatch && allMatched
    }

    func workMatches(_ work: CatalogWork, targetKind: MediaKind?, tag: String?) -> Bool {
        let item = work.primaryItem
        guard matchesActiveFilter(item) else { return false }
        if let targetKind, work.kind != targetKind { return false }
        if let tag, !tag.isEmpty {
            let allTags = item.tags + item.genres
            if !allTags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                return false
            }
        }
        return true
    }

    @MainActor
    func resolveWorks(app: AppModel, kind: String?, tag: String?, limit: Int?, excludeFeatured: Bool = false) -> [CatalogWork] {
        let targetKind = kind.flatMap(MediaKind.parseFlexible)
        let allWorks = app.groupedWorks(for: source)
        let maxCount = (limit ?? 0) > 0 ? limit! : Int.max
        let shouldDeduplicate = excludeFeatured && activeFilterTags.isEmpty && selectedCategory == "Tất cả" && (tag == nil || tag?.isEmpty == true)
        let featuredIDs = shouldDeduplicate ? app.homeMetrics(for: source).featuredWorkIDs : []

        var result: [CatalogWork] = []
        var fallback: [CatalogWork] = []
        result.reserveCapacity(min(allWorks.count, maxCount == Int.max ? allWorks.count : maxCount))
        for work in allWorks {
            guard workMatches(work, targetKind: targetKind, tag: tag) else { continue }
            if !featuredIDs.isEmpty && featuredIDs.contains(work.id) {
                fallback.append(work)
                continue
            }
            result.append(work)
            if result.count >= maxCount { break }
        }
        if result.isEmpty && !fallback.isEmpty {
            return Array(fallback.prefix(maxCount))
        }
        return result
    }

    @MainActor
    func hasAnyMatchingWork(app: AppModel, kind: String?, tag: String?) -> Bool {
        let targetKind = kind.flatMap(MediaKind.parseFlexible)
        for work in app.groupedWorks(for: source) {
            if workMatches(work, targetKind: targetKind, tag: tag) {
                return true
            }
        }
        return false
    }

    @MainActor
    func shouldRenderChild(app: AppModel, at idx: Int, in siblings: [SDUINode]) -> Bool {
        let child = siblings[idx]
        if case .sectionHeader = child, idx + 1 < siblings.count {
            return nodeHasVisibleContent(app: app, siblings[idx + 1])
        }
        return nodeHasVisibleContent(app: app, child)
    }

    @MainActor
    func nodeHasVisibleContent(app: AppModel, _ n: SDUINode) -> Bool {
        let itemsMap = app.itemByID(for: source)
        switch n {
        case .grid(_, let children):
            return children.contains { child in
                if case .mediaCard(let id) = child, let item = itemsMap[id] {
                    return matchesActiveFilter(item)
                }
                return true
            }
        case .workShelf(_, let kind, let tag, _), .workGrid(_, let kind, let tag, _):
            return hasAnyMatchingWork(app: app, kind: kind, tag: tag)
        case .trackList(let ids, _), .bentoShowcase(let ids):
            return ids.contains { id in itemsMap[id].map(matchesActiveFilter) == true }
        case .hero(let ids, _), .deckCarousel(let ids):
            return ids.contains { id in itemsMap[id].map(matchesActiveFilter) == true }
        case .mediaCard(let id), .parallaxBanner(let id, _):
            return itemsMap[id].map(matchesActiveFilter) == true
        case .spotlightHero(let id, _):
            if let id { return itemsMap[id].map(matchesActiveFilter) == true }
            return source.catalog.contains(where: { matchesActiveFilter($0) })
        default:
            return true
        }
    }
}

private struct SDUIContextMenuView: View {
    @EnvironmentObject private var app: AppModel
    let sourceID: SourceID
    let item: CatalogItem
    var work: CatalogWork? = nil
    var onAddToPlaylist: ((SourceID, CatalogItem) -> Void)? = nil

    var body: some View {
        SourceDownloadContextMenuItems(sourceID: sourceID, item: item, work: work)
        if item.kind == .music, let onAddToPlaylist {
            Button {
                onAddToPlaylist(sourceID, item)
            } label: {
                Label("Thêm vào Playlist", systemImage: "text.badge.plus")
            }
        }
        Button {
            app.toggleVault(sourceID: sourceID, item: item)
        } label: {
            Label(
                app.inVault(sourceID: sourceID, item: item) ? "Bỏ lưu" : "Lưu",
                systemImage: app.inVault(sourceID: sourceID, item: item) ? "bookmark.slash" : "bookmark"
            )
        }
    }
}

private struct SDUIBlock: View {
    @EnvironmentObject private var app: AppModel
    var node: SDUINode
    var source: SourceManifest
    var containerWidth: CGFloat = 390
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>
    var onOpenFilter: ([String]) -> Void
    var onAddToPlaylist: ((SourceID, CatalogItem) -> Void)? = nil

    private var sourceAccent: Color {
        source.design?.usableAccentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
    }

    private var filterCtx: SDUIFilterContext {
        SDUIFilterContext(source: source, selectedCategory: selectedCategory, activeFilterTags: activeFilterTags)
    }

    var body: some View {
        switch node {
        case .vStack(let children, let spacing):
            VStack(alignment: .leading, spacing: spacing ?? 14) {
                ForEach(Array(children.enumerated()), id: \.offset) { idx, child in
                    if filterCtx.shouldRenderChild(app: app, at: idx, in: children) {
                        SDUIBlock(node: child, source: source, containerWidth: containerWidth, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter, onAddToPlaylist: onAddToPlaylist)
                    }
                }
            }
        case .hStack(let children, let spacing):
            HStack(spacing: spacing ?? 10) {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, containerWidth: containerWidth, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter, onAddToPlaylist: onAddToPlaylist)
                }
            }
        case .zStack(let children):
            ZStack {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, containerWidth: containerWidth, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter, onAddToPlaylist: onAddToPlaylist)
                }
            }
        case .scroll(let axis, let child):
            ScrollView(axis == "vertical" ? .vertical : .horizontal, showsIndicators: false) {
                SDUIBlock(node: child, source: source, containerWidth: containerWidth, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter, onAddToPlaylist: onAddToPlaylist)
            }
        case .glassCard(let children, let cornerRadius):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, containerWidth: containerWidth, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter, onAddToPlaylist: onAddToPlaylist)
                }
            }
            .padding(16)
            .liquidGlassCard(cornerRadius: CGFloat(cornerRadius ?? 24), border: app.theme.hairlineBorderColor)
        case .text(let value):
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(app.theme.inkColor)
        case .styledText(let value, let style, let colorHex):
            SDUIStyledTextBlockView(value: value, style: style, colorHex: colorHex)
        case .symbol(let name):
            Image(systemName: name)
                .font(.title2)
                .foregroundStyle(sourceAccent)
                .accessibilityLabel(name)
        case .mediaCard(let itemID):
            SDUIMediaCardBlockView(itemID: itemID, source: source, filterCtx: filterCtx, onAddToPlaylist: onAddToPlaylist)
        case .hero(let itemIDs, let aspectRatio):
            SDUIHeroCarouselBlockView(itemIDs: itemIDs, aspectRatio: aspectRatio, source: source, filterCtx: filterCtx, onAddToPlaylist: onAddToPlaylist)
        case .deckCarousel(let itemIDs):
            SDUIDeckCarouselBlockView(itemIDs: itemIDs, source: source, filterCtx: filterCtx)
        case .editorialHeader(let eyebrow, let title, let subtitle, let align):
            SDUIEditorialHeaderBlockView(eyebrow: eyebrow, title: title, subtitle: subtitle, align: align, sourceAccent: sourceAccent)
        case .sectionHeader(let indexLabel, let title, let subtitle):
            XyrisSectionHeader(indexLabel: indexLabel, title: title, subtitle: subtitle, accent: sourceAccent, ink: app.theme.inkColor, secondaryInk: app.theme.secondaryInkColor)
        case .trackList(let itemIDs, _):
            SDUITrackListBlockView(itemIDs: itemIDs, source: source, sourceAccent: sourceAccent, filterCtx: filterCtx, onAddToPlaylist: onAddToPlaylist)
        case .statBar(let items):
            SDUIStatBarBlockView(items: items)
        case .bannerCard(let title, let subtitle, let imageURL, let badge, let itemID):
            SDUIBannerCardBlockView(title: title, subtitle: subtitle, imageURL: imageURL, badge: badge, accentHex: nil, itemID: itemID, source: source, sourceAccent: sourceAccent)
        case .customBanner(let title, let subtitle, let imageURL, let accentHex, let actionItemID):
            SDUIBannerCardBlockView(title: title, subtitle: subtitle, imageURL: imageURL, badge: nil, accentHex: accentHex, itemID: actionItemID, source: source, sourceAccent: sourceAccent)
        case .parallaxBanner(let itemID, let height):
            SDUIParallaxBannerBlockView(itemID: itemID, height: height, source: source, filterCtx: filterCtx, onAddToPlaylist: onAddToPlaylist)
        case .segmentedPills(let categories):
            SDUISegmentedPillsBlockView(categories: categories, source: source, sourceAccent: sourceAccent, selectedCategory: $selectedCategory)
        case .filterSheetTrigger(let label, let tags):
            SDUIFilterTriggerBlockView(label: label, tags: tags, sourceAccent: sourceAccent, isActive: !activeFilterTags.isEmpty, onOpenFilter: onOpenFilter)
        case .grid(let columns, let children):
            SDUIGridBlockView(columns: columns, children: children, source: source, containerWidth: containerWidth, filterCtx: filterCtx, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter, onAddToPlaylist: onAddToPlaylist)
        case .workShelf(let title, let kind, let tag, let limit):
            SDUIWorkShelfBlockView(title: title, kind: kind, tag: tag, limit: limit, source: source, sourceAccent: sourceAccent, filterCtx: filterCtx, onAddToPlaylist: onAddToPlaylist)
        case .workGrid(let columns, let kind, let tag, let limit):
            SDUIWorkGridBlockView(columns: columns, kind: kind, tag: tag, limit: limit, source: source, containerWidth: containerWidth, filterCtx: filterCtx, onAddToPlaylist: onAddToPlaylist)
        case .bentoShowcase(let itemIDs):
            SDUIBentoShowcaseBlockView(itemIDs: itemIDs, source: source, filterCtx: filterCtx)
        case .spotlightHero(let itemID, let height):
            SDUISpotlightHeroBlockView(itemID: itemID, height: height, source: source, sourceAccent: sourceAccent, filterCtx: filterCtx)
        case .sourceTabs(let tabs):
            if !tabs.isEmpty {
                SDUISourceTabsView(tabs: tabs, source: source, containerWidth: containerWidth, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter, onAddToPlaylist: onAddToPlaylist)
            }
        case .continueRail(let title):
            SDUIContinueRailBlockView(title: title, source: source, sourceAccent: sourceAccent)
        case .genreStrip(let genres):
            SDUIGenreStripBlockView(genres: genres, source: source, sourceAccent: sourceAccent, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags)
        case .divider:
            Divider().overlay(app.theme.hairlineBorderColor)
        case .spacer:
            Spacer(minLength: 8)
        case .unknown:
            EmptyView()
        }
    }
}

private struct SDUIStyledTextBlockView: View {
    @EnvironmentObject private var app: AppModel
    let value: String
    let style: String?
    let colorHex: String?

    var body: some View {
        let font: Font = {
            switch style {
            case "displaySerif": return .system(.title, design: .serif).weight(.medium)
            case "eyebrowMono": return .system(.caption2, design: .monospaced).weight(.semibold)
            case "headline": return .headline
            case "caption": return .caption
            default: return .body
            }
        }()
        Text(value)
            .font(font)
            .foregroundStyle(colorHex.map(Color.init(hex:)) ?? app.theme.inkColor)
    }
}

private struct SDUIMediaCardBlockView: View {
    @EnvironmentObject private var app: AppModel
    let itemID: String
    let source: SourceManifest
    let filterCtx: SDUIFilterContext
    let onAddToPlaylist: ((SourceID, CatalogItem) -> Void)?

    var body: some View {
        if let item = app.itemByID(for: source)[itemID], filterCtx.matchesActiveFilter(item) {
            let work = app.work(forWorkID: item.id, in: source)
            let route = work.map { Route.entry(for: $0) } ?? Route.entry(source: source, item: item, app: app)
            CompatNavigationLink(value: route) {
                MediaCard(sourceID: source.id, item: item, design: source.design, workOverride: work)
            }
            .buttonStyle(TactileCardButtonStyle())
            .contextMenu { SDUIContextMenuView(sourceID: source.id, item: item, work: work, onAddToPlaylist: onAddToPlaylist) }
        }
    }
}

private struct SDUIHeroCarouselBlockView: View {
    @EnvironmentObject private var app: AppModel
    let itemIDs: [String]
    let aspectRatio: Double?
    let source: SourceManifest
    let filterCtx: SDUIFilterContext
    let onAddToPlaylist: ((SourceID, CatalogItem) -> Void)?

    var body: some View {
        let ratio = max(1.1, min(2.4, aspectRatio ?? 1.72))
        let itemsMap = app.itemByID(for: source)
        let matched = itemIDs.compactMap { id -> CatalogItem? in
            guard let it = itemsMap[id], filterCtx.matchesActiveFilter(it) else { return nil }
            return it
        }
        if !matched.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(matched, id: \.id) { item in
                        let work = app.work(forWorkID: item.id, in: source)
                        let route = work.map { Route.entry(for: $0) } ?? Route.entry(source: source, item: item, app: app)
                        CompatNavigationLink(value: route) {
                            SDUIHero(item: item, aspectRatio: ratio, workOverride: work)
                        }
                        .buttonStyle(TactileCardButtonStyle())
                        .contextMenu { SDUIContextMenuView(sourceID: source.id, item: item, work: work, onAddToPlaylist: onAddToPlaylist) }
                    }
                }
            }
        }
    }
}

private struct SDUIDeckCarouselBlockView: View {
    @EnvironmentObject private var app: AppModel
    let itemIDs: [String]
    let source: SourceManifest
    let filterCtx: SDUIFilterContext

    var body: some View {
        let itemsMap = app.itemByID(for: source)
        let resolved: [(SourceManifest, CatalogItem)] = itemIDs.compactMap { id in
            guard let it = itemsMap[id], filterCtx.matchesActiveFilter(it) else { return nil }
            return (source, it)
        }
        if !resolved.isEmpty {
            XyrisCardDeck(entries: resolved, showSourceBadge: false)
        }
    }
}

private struct SDUIEditorialHeaderBlockView: View {
    @EnvironmentObject private var app: AppModel
    let eyebrow: String?
    let title: String
    let subtitle: String?
    let align: String?
    let sourceAccent: Color

    var body: some View {
        let centered = align == "center"
        VStack(alignment: centered ? .center : .leading, spacing: 6) {
            if let eyebrow, !eyebrow.isEmpty {
                Text(eyebrow)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(sourceAccent)
            }
            Text(title)
                .font(.system(.title, design: .serif).weight(.medium))
                .foregroundStyle(app.theme.inkColor)
                .multilineTextAlignment(centered ? .center : .leading)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .multilineTextAlignment(centered ? .center : .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .padding(.vertical, 4)
    }
}

private struct SDUITrackListBlockView: View {
    @EnvironmentObject private var app: AppModel
    let itemIDs: [String]
    let source: SourceManifest
    let sourceAccent: Color
    let filterCtx: SDUIFilterContext
    let onAddToPlaylist: ((SourceID, CatalogItem) -> Void)?

    var body: some View {
        let itemsMap = app.itemByID(for: source)
        let resolved = itemIDs.compactMap { id -> CatalogItem? in
            guard let it = itemsMap[id], filterCtx.matchesActiveFilter(it) else { return nil }
            return it
        }
        if !resolved.isEmpty {
            LazyVStack(spacing: 9) {
                ForEach(Array(resolved.enumerated()), id: \.element.id) { idx, item in
                    CompatNavigationLink(value: Route.entry(source: source, item: item, app: app)) {
                        TrackRowView(index: idx + 1, sourceID: source.id, item: item, accent: sourceAccent, sourceNameBadge: nil)
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                    .contextMenu { SDUIContextMenuView(sourceID: source.id, item: item, onAddToPlaylist: onAddToPlaylist) }
                }
            }
        }
    }
}

private struct SDUIStatBarBlockView: View {
    @EnvironmentObject private var app: AppModel
    let items: [SDUIStatItem]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, stat in
                VStack(alignment: .leading, spacing: 3) {
                    Text(stat.label)
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(1)
                    Text(stat.value)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .liquidGlassCard(cornerRadius: 16, border: app.theme.hairlineBorderColor)
            }
        }
    }
}

private struct SDUIBannerCardBlockView: View {
    @EnvironmentObject private var app: AppModel
    let title: String
    let subtitle: String?
    let imageURL: String?
    let badge: String?
    let accentHex: String?
    let itemID: String?
    let source: SourceManifest
    let sourceAccent: Color

    var body: some View {
        let bannerAccent = accentHex.map(Color.init(hex:)) ?? sourceAccent
        let corner = CGFloat(source.design?.cornerRadius ?? Double(app.theme.cardCornerRadius))
        let cardContent = ZStack(alignment: .bottomLeading) {
            app.theme.cardShape(cornerRadiusOverride: corner)
                .fill(
                    LinearGradient(
                        colors: [bannerAccent.opacity(0.90), Color(hex: "#0D131A")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if let imageURL, !imageURL.isEmpty {
                CachedCoverImage(urlString: imageURL, fallbackSymbol: "sparkles", maxPixelSize: 720)
                LinearGradient(colors: [.clear, .black.opacity(0.76)], startPoint: .center, endPoint: .bottom)
            } else {
                LinearGradient(colors: [.clear, .black.opacity(0.46)], startPoint: .top, endPoint: .bottom)
            }
            VStack(alignment: .leading, spacing: 5) {
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.22), in: app.theme.pillShape())
                }
                Text(title)
                    .font(.system(.title3, design: app.theme.displayFontDesign).weight(.semibold))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .opacity(0.88)
                        .lineLimit(2)
                }
            }
            .foregroundStyle(.white)
            .padding(18)
        }
        .frame(height: 148)
        .meineMediaFrame(cornerRadius: corner)

        if let itemID, let target = app.itemByID(for: source)[itemID] {
            CompatNavigationLink(value: Route.entry(source: source, item: target, app: app)) {
                cardContent
            }
            .buttonStyle(TactileCardButtonStyle())
        } else {
            cardContent
        }
    }
}

private struct SDUIParallaxBannerBlockView: View {
    @EnvironmentObject private var app: AppModel
    let itemID: String
    let height: Double?
    let source: SourceManifest
    let filterCtx: SDUIFilterContext
    let onAddToPlaylist: ((SourceID, CatalogItem) -> Void)?

    var body: some View {
        if let item = app.itemByID(for: source)[itemID], filterCtx.matchesActiveFilter(item) {
            let work = app.work(forWorkID: item.id, in: source)
            CompatNavigationLink(value: Route.entry(source: source, item: item, app: app)) {
                SDUIParallaxBanner(item: item, height: CGFloat(height ?? 126))
            }
            .buttonStyle(TactileCardButtonStyle())
            .contextMenu { SDUIContextMenuView(sourceID: source.id, item: item, work: work, onAddToPlaylist: onAddToPlaylist) }
        }
    }
}

private struct SDUISegmentedPillsBlockView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let categories: [String]
    let source: SourceManifest
    let sourceAccent: Color
    @Binding var selectedCategory: String

    var body: some View {
        let pillShape = app.theme.pillShape()
        let dark = app.effectiveCanvasIsDark
        let unselectedFill: Color = dark ? Color.white.opacity(0.11) : Color.black.opacity(0.065)
        let unselectedBorder: Color = dark ? Color.white.opacity(0.20) : Color.black.opacity(0.12)
        let unselectedInk: Color = dark ? Color.white.opacity(0.88) : Color(hex: "#1C1E26")
        let uniqueCategories: [String] = {
            var seen = Set<String>()
            return categories.filter { seen.insert($0).inserted }
        }()
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(uniqueCategories, id: \.self) { cat in
                    let selected = selectedCategory == cat
                    Button {
                        HapticTap.selection()
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) { selectedCategory = cat }
                    } label: {
                        Text(cat)
                            .font(.system(.caption, design: app.theme.uiTemplate.labelFontDesign).weight(selected ? .bold : .medium))
                            .foregroundStyle(selected ? (source.design?.usableAccentHex.map { Color.contrastingInk(forHex: $0) } ?? app.theme.filledAccentInkColor) : unselectedInk)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(selected ? sourceAccent : unselectedFill, in: pillShape)
                            .overlay(pillShape.strokeBorder(unselectedBorder, lineWidth: selected ? 0 : 0.7))
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

private struct SDUIFilterTriggerBlockView: View {
    @EnvironmentObject private var app: AppModel
    let label: String
    let tags: [String]
    let sourceAccent: Color
    let isActive: Bool
    let onOpenFilter: ([String]) -> Void

    var body: some View {
        Button {
            HapticTap.light()
            onOpenFilter(tags)
        } label: {
            Image(systemName: isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .font(.title3)
                .foregroundStyle(isActive ? sourceAccent : .primary)
                .frame(width: 44, height: 44)
                .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.hairlineBorderColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct SDUIGridBlockView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    let columns: Int
    let children: [SDUINode]
    let source: SourceManifest
    let containerWidth: CGFloat
    let filterCtx: SDUIFilterContext
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>
    let onOpenFilter: ([String]) -> Void
    let onAddToPlaylist: ((SourceID, CatalogItem) -> Void)?

    var body: some View {
        let adaptiveCols: Int = {
            if containerWidth >= 740 || sizeClass == .regular { return min(6, max(columns, 4)) }
            if containerWidth >= 500 { return min(6, max(columns, 3)) }
            return min(6, max(1, columns))
        }()
        let itemsMap = app.itemByID(for: source)
        let visibleChildren = children.filter { child in
            if case .mediaCard(let itemID) = child, let item = itemsMap[itemID] {
                return filterCtx.matchesActiveFilter(item)
            }
            return true
        }
        if !visibleChildren.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: adaptiveCols), spacing: 14) {
                ForEach(Array(visibleChildren.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, containerWidth: containerWidth, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter, onAddToPlaylist: onAddToPlaylist)
                }
            }
        }
    }
}

private struct SDUIWorkShelfBlockView: View {
    @EnvironmentObject private var app: AppModel
    let title: String?
    let kind: String?
    let tag: String?
    let limit: Int?
    let source: SourceManifest
    let sourceAccent: Color
    let filterCtx: SDUIFilterContext
    let onAddToPlaylist: ((SourceID, CatalogItem) -> Void)?

    var body: some View {
        let works = filterCtx.resolveWorks(app: app, kind: kind, tag: tag, limit: limit, excludeFeatured: true)
        if !works.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if let title, !title.isEmpty {
                    XyrisSectionHeader(title: title, subtitle: nil, accent: sourceAccent, ink: .primary, secondaryInk: .secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(works) { work in
                            CompatNavigationLink(value: Route.entry(for: work)) {
                                MediaCard(sourceID: source.id, item: work.primaryItem, design: source.design, workOverride: work)
                                    .frame(width: 158)
                            }
                            .buttonStyle(TactileCardButtonStyle())
                            .contextMenu { SDUIContextMenuView(sourceID: source.id, item: work.primaryItem, work: work, onAddToPlaylist: onAddToPlaylist) }
                        }
                    }
                }
            }
        }
    }
}

private struct SDUIWorkGridBlockView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    let columns: Int
    let kind: String?
    let tag: String?
    let limit: Int?
    let source: SourceManifest
    let containerWidth: CGFloat
    let filterCtx: SDUIFilterContext
    let onAddToPlaylist: ((SourceID, CatalogItem) -> Void)?

    var body: some View {
        let works = filterCtx.resolveWorks(app: app, kind: kind, tag: tag, limit: limit, excludeFeatured: true)
        let adaptiveCols: Int = {
            if containerWidth >= 740 || sizeClass == .regular { return min(4, max(columns, 3)) }
            if containerWidth >= 500 { return min(4, max(columns, 3)) }
            return min(4, max(1, columns))
        }()
        if !works.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: adaptiveCols), spacing: 14) {
                ForEach(Array(works.enumerated()), id: \.element.id) { idx, work in
                    CompatNavigationLink(value: Route.entry(for: work)) {
                        MediaCard(sourceID: source.id, item: work.primaryItem, design: source.design, workOverride: work)
                    }
                    .buttonStyle(TactileCardButtonStyle())
                    .contextMenu { SDUIContextMenuView(sourceID: source.id, item: work.primaryItem, work: work, onAddToPlaylist: onAddToPlaylist) }
                    .onAppear {
                        if idx % 8 == 0 {
                            let end = min(works.count, idx + 14)
                            if idx + 1 < end {
                                let nextCovers = works[(idx + 1)..<end].compactMap { $0.coverURL ?? $0.primaryItem.coverURL }
                                CoverImagePipeline.prefetch(urls: nextCovers, maxPixelSize: 360)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct SDUIBentoShowcaseBlockView: View {
    @EnvironmentObject private var app: AppModel
    let itemIDs: [String]
    let source: SourceManifest
    let filterCtx: SDUIFilterContext

    var body: some View {
        let works: [CatalogWork] = {
            var seen: Set<String> = []
            var out: [CatalogWork] = []
            for id in itemIDs {
                if let work = app.work(forWorkID: id, in: source),
                   filterCtx.matchesActiveFilter(work.primaryItem),
                   seen.insert(work.id).inserted {
                    out.append(work)
                    if out.count >= 3 { break }
                }
            }
            return out
        }()
        if !works.isEmpty {
            let first = works[0]
            let rest = Array(works.dropFirst().prefix(2))
            HStack(alignment: .top, spacing: 12) {
                CompatNavigationLink(value: Route.entry(for: first)) {
                    SDUIBentoTileView(source: source, work: first, height: rest.isEmpty ? 200 : 244)
                }
                .buttonStyle(TactileCardButtonStyle())

                if !rest.isEmpty {
                    VStack(spacing: 12) {
                        ForEach(rest) { w in
                            CompatNavigationLink(value: Route.entry(for: w)) {
                                SDUIBentoTileView(source: source, work: w, height: rest.count == 1 ? 244 : 116)
                            }
                            .buttonStyle(TactileCardButtonStyle())
                        }
                    }
                }
            }
        }
    }
}

private struct SDUIBentoTileView: View {
    @EnvironmentObject private var app: AppModel
    let source: SourceManifest
    let work: CatalogWork
    let height: CGFloat

    var body: some View {
        let corner = CGFloat(source.design?.cornerRadius ?? Double(app.theme.cardCornerRadius))
        ZStack(alignment: .bottomLeading) {
            CachedCoverImage(urlString: work.coverURL ?? work.backdropURL, fallbackSymbol: work.kind.symbol, maxPixelSize: 512)
                .frame(maxWidth: .infinity)
                .frame(height: height)
            LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(work.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let badge = work.countBadge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.82))
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .meineMediaFrame(cornerRadius: corner)
    }
}

private struct SDUISpotlightHeroBlockView: View {
    @EnvironmentObject private var app: AppModel
    let itemID: String?
    let height: Double?
    let source: SourceManifest
    let sourceAccent: Color
    let filterCtx: SDUIFilterContext

    var body: some View {
        let itemsMap = app.itemByID(for: source)
        let resolvedItem: CatalogItem? = {
            if let itemID, let found = itemsMap[itemID], filterCtx.matchesActiveFilter(found) {
                return found
            }
            return source.catalog.first(where: { filterCtx.matchesActiveFilter($0) })
        }()
        if let item = resolvedItem {
            let work = app.work(forWorkID: item.id, in: source)
            let route = work.map { Route.entry(for: $0) } ?? Route.entry(source: source, item: item, app: app)
            let h = CGFloat(max(180, min(380, height ?? 240)))
            let corner = CGFloat(source.design?.cornerRadius ?? Double(app.theme.cardCornerRadius))
            CompatNavigationLink(value: route) {
                ZStack(alignment: .bottomLeading) {
                    CachedCoverImage(urlString: work?.backdropURL ?? item.coverURL, fallbackSymbol: item.symbol, maxPixelSize: 720)
                        .frame(height: h)
                        .frame(maxWidth: .infinity)
                    LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 6) {
                        if let badge = work?.countBadge ?? item.badge {
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(source.design?.accentHex.map { Color.contrastingInk(forHex: $0) } ?? app.theme.filledAccentInkColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(sourceAccent.opacity(0.94), in: app.theme.pillShape())
                        }
                        Text(work?.title ?? item.title)
                            .font(.system(.title2, design: app.theme.displayFontDesign).weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if let syn = work?.synopsis ?? item.synopsis, !syn.isEmpty {
                            Text(syn)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.86))
                                .lineLimit(2)
                        }
                    }
                    .padding(18)
                }
                .frame(height: h)
                .meineMediaFrame(cornerRadius: corner)
            }
            .buttonStyle(TactileCardButtonStyle())
        }
    }
}

private struct SDUIContinueRailBlockView: View {
    @EnvironmentObject private var app: AppModel
    let title: String?
    let source: SourceManifest
    let sourceAccent: Color

    var body: some View {
        let itemsMap = app.itemByID(for: source)
        let snaps = app.sortedRecentSnapshots.filter { $0.ref.sourceID == source.id }
        let pairs: [(item: CatalogItem, displayTitle: String, snap: ProgressSnapshot)] = {
            var seenWorks = Set<String>()
            var out: [(CatalogItem, String, ProgressSnapshot)] = []
            for snap in snaps {
                guard let it = itemsMap[snap.ref.itemID.rawValue] else { continue }
                let work = app.work(forWorkID: it.id, in: source)
                let key = work?.id ?? it.seriesID ?? it.id
                guard seenWorks.insert(key).inserted else { continue }
                out.append((it, work?.title ?? it.title, snap))
                if out.count >= 8 { break }
            }
            return out
        }()
        if !pairs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title ?? "Tiếp tục")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(pairs, id: \.snap.ref) { entry in
                            CompatNavigationLink(value: Route.item(source.id.rawValue, entry.item.id)) {
                                HStack(spacing: 10) {
                                    CachedCoverImage(urlString: entry.item.coverURL, fallbackSymbol: entry.item.symbol, maxPixelSize: 144)
                                        .frame(width: 42, height: 42)
                                        .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.displayTitle)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if let f = entry.snap.completionFraction {
                                            ProgressView(value: f).tint(sourceAccent).frame(width: 80)
                                        }
                                    }
                                }
                                .padding(8)
                                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))
                        }
                    }
                }
            }
        }
    }
}

private struct SDUIGenreStripBlockView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let genres: [String]
    let source: SourceManifest
    let sourceAccent: Color
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>

    var body: some View {
        if !genres.isEmpty {
            let pillShape = app.theme.pillShape()
            let dark = app.effectiveCanvasIsDark
            let unselectedFill: Color = dark ? Color.white.opacity(0.09) : Color.black.opacity(0.055)
            let unselectedBorder: Color = dark ? Color.white.opacity(0.18) : Color.black.opacity(0.11)
            let unselectedInk: Color = dark ? Color.white.opacity(0.84) : Color(hex: "#1C1E26").opacity(0.84)
            let selectedInk = source.design?.accentHex.map { Color.contrastingInk(forHex: $0) } ?? app.theme.filledAccentInkColor
            let uniqueGenres: [String] = {
                var seen = Set<String>()
                return genres.filter { seen.insert($0).inserted }
            }()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(uniqueGenres, id: \.self) { g in
                        let isAllTag = g.caseInsensitiveCompare("Tất cả") == .orderedSame
                            || g.caseInsensitiveCompare("All") == .orderedSame
                        if isAllTag {
                            let on = activeFilterTags.isEmpty && selectedCategory == "Tất cả"
                            Button {
                                HapticTap.selection()
                                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                    activeFilterTags.removeAll()
                                    selectedCategory = "Tất cả"
                                }
                            } label: {
                                Text(g)
                                    .font(.system(.caption2, design: app.theme.uiTemplate.labelFontDesign).weight(on ? .bold : .medium))
                                    .lineLimit(1)
                                    .foregroundStyle(on ? selectedInk : unselectedInk)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(on ? sourceAccent : unselectedFill, in: pillShape)
                                    .overlay(pillShape.strokeBorder(on ? Color.clear : unselectedBorder, lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        } else {
                            CompatNavigationLink(value: Route.genre(g, nil, source.id.rawValue)) {
                                HStack(spacing: 4) {
                                    Text(g)
                                        .font(.system(.caption2, design: app.theme.uiTemplate.labelFontDesign).weight(.medium))
                                        .lineLimit(1)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.bold))
                                        .imageScale(.small)
                                        .opacity(0.75)
                                }
                                .foregroundStyle(unselectedInk)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(unselectedFill, in: pillShape)
                                .overlay(pillShape.strokeBorder(unselectedBorder, lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Khám phá thể loại \(g)")
                        }
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }
}

private struct SDUIHero: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    var item: CatalogItem
    var aspectRatio: Double
    var workOverride: CatalogWork? = nil

    var body: some View {
        let width: CGFloat = sizeClass == .regular ? 380 : 292
        let height = width / CGFloat(aspectRatio)
        let displayTitle = workOverride?.title ?? item.title
        let displayBadge = workOverride?.countBadge ?? item.badge
        let palette = ArtworkColorExtractor.deterministicPalette(for: displayTitle)
        let corner = app.theme.cardCornerRadius + 4

        ZStack(alignment: .bottomLeading) {
            app.theme.cardShape(cornerRadiusOverride: corner)
                .fill(
                    LinearGradient(
                        colors: [
                            palette.first ?? app.theme.primaryColor,
                            app.theme.filledAccentColor.opacity(0.95)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if let cover = workOverride?.backdropURL ?? item.coverURL {
                CachedCoverImage(urlString: cover, fallbackSymbol: item.symbol, maxPixelSize: 720)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)

            VStack(alignment: .leading, spacing: 5) {
                if let badge = displayBadge {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.48), in: app.theme.pillShape())
                }
                Text(displayTitle)
                    .font(.system(.title3, design: app.theme.displayFontDesign).weight(.semibold))
                    .lineLimit(1)
                Text(workOverride?.subtitle ?? item.subtitle)
                    .font(.caption)
                    .opacity(0.90)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(18)
        }
        .frame(width: width, height: height)
        .meineMediaFrame(cornerRadius: corner)
        .shadow(color: app.theme.filledAccentColor.opacity(0.16), radius: 14, y: 8)
    }
}

private struct SDUIParallaxBanner: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var item: CatalogItem
    var height: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                .fill(app.theme.surfaceCardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [app.theme.filledAccentColor.opacity(0.14), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                )

            HStack(spacing: 16) {
                Image(systemName: item.symbol)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 60, height: 60)
                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(.headline, design: app.theme.displayFontDesign).weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }
            .padding(18)
        }
        .frame(height: height)
    }
}

// MARK: - Player Router (Always Hides TabBar on All 5 Native Players)

struct PlayerHost: View {
    var sourceID: SourceID
    var item: CatalogItem
    var initialChapterIndex: Int? = nil
    @EnvironmentObject private var app: AppModel
    @Environment(\.optionalTabBarChrome) private var tabBarChrome
    @State private var mediaPlayerToken = UUID()

    var body: some View {
        Group {
            switch item.kind {
            case .novel:
                NovelReaderView(sourceID: sourceID, item: item, initialChapterIndex: initialChapterIndex)
            case .manga:
                MangaReaderView(sourceID: sourceID, item: item)
            case .music:
                AudioPlayerView(sourceID: sourceID, item: item)
            case .cinema, .shortFilm:
                CinemaPlayerView(sourceID: sourceID, item: item)
            case .shorts:
                ShortsFeedView(sourceID: sourceID, items: shorts, startID: item.id)
                    .onAppear { ShortsSessionGate.shared.hasActivatedShorts = true }
            }
        }
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
        .onAppear { app.enterMediaPlayer(token: mediaPlayerToken) }
        .onDisappear {
            app.leaveMediaPlayer(token: mediaPlayerToken)
            tabBarChrome?.resetScroll()
        }
    }

    private var shorts: [CatalogItem] {
        app.allShortsForContinuousFeed(sourceID: sourceID, startingWith: item)
    }
}

struct MissingView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "questionmark.circle")
                .font(.largeTitle)
            Text("Không tìm thấy nội dung")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Personal Vault Library (Public JSON/QR & Private AES-GCM-256 Collections)

private enum VaultSheet: Identifiable {
    case createCollection
    case shareCollection(VaultCollection)
    case qrScanner
    case importPlaylist

    var id: String {
        switch self {
        case .createCollection: return "createCollection"
        case .shareCollection(let c): return "share-\(c.id)"
        case .qrScanner: return "qrScanner"
        case .importPlaylist: return "importPlaylist"
        }
    }
}

private enum VaultTab: String, CaseIterable, Identifiable {
    case playlists
    case downloads
    case cloud
    case saved

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playlists: return "Playlist"
        case .downloads: return "Tải về"
        case .cloud: return "Kho Cloud"
        case .saved: return "Đã lưu"
        }
    }

    var symbol: String {
        switch self {
        case .playlists: return "music.note.list"
        case .downloads: return "arrow.down.circle"
        case .cloud: return "externaldrive.badge.icloud"
        case .saved: return "bookmark"
        }
    }
}

private struct VaultDownloadBadgeText: View {
    @EnvironmentObject private var app: AppModel
    let selected: Bool

    var body: some View {
        let count = app.downloads.records.count + app.downloads.activeCount
        if count > 0 {
            Text("\(count)")
                .font(.caption2.monospacedDigit().weight(.bold))
                .lineLimit(1)
                .opacity(selected ? 0.85 : 0.65)
        }
    }
}

struct VaultView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var vaultTabNS
    @State private var vaultPath: [Route] = []
    @State private var activeTab: VaultTab = .playlists
    @State private var filterKind: MediaKind? = nil
    @State private var activeVaultSheet: VaultSheet?
    @State private var showPINAlert = false
    @State private var showSetPINAlert = false
    @State private var pinInput = ""
    @State private var newPINInput = ""

    var body: some View {
        CompatNavigationPathStack(path: $vaultPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    vaultTabBar

                    if activeTab != .cloud {
                        kindFilterBar
                    }

                    switch activeTab {
                    case .playlists:
                        let showMusicShelf = (filterKind == nil || filterKind == .music) && !app.musicPlaylists.isEmpty
                        if showMusicShelf {
                            MusicPlaylistShelfView(showCreateButton: false) {
                                activeVaultSheet = .createCollection
                            }
                        }
                        collectionsSection(excludingMusicPlaylists: showMusicShelf)

                    case .downloads:
                        DownloadsManagerSectionView(filterKind: filterKind)

                    case .cloud:
                        CloudVaultBrowserView()

                    case .saved:
                        savedItemsSection
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: sizeClass == .regular ? 820 : .infinity)
                .frame(maxWidth: .infinity)
            }
            .compatContentMargins(.bottom, app.activeAudioItem != nil ? 156 : 96)
            .trackTabBarScroll()
            .compatTrackScrollMotionGate()
            .onDisappear {
                ScrollMotionGate.shared.isScrolling = false
            }
            .compatOnChange(of: app.pendingVaultTabRequest, initial: true) { _, req in
                guard let req else { return }
                if req == "cloud" {
                    activeTab = .cloud
                } else if req == "downloads" {
                    activeTab = .downloads
                }
                app.pendingVaultTabRequest = nil
            }
            .compatOnChange(of: app.pendingVaultTransientRoute) { _, route in
                guard let route else { return }
                app.pendingVaultTransientRoute = nil
                vaultPath.append(route)
            }
            .background(Color.clear)
            .meineTransparentNavigation()
            .navigationTitle("Thư viện")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    IconButton(
                        systemName: app.privateVaultUnlocked ? "lock.open.fill" : BiometricAuth.symbolName,
                        tooltip: app.privateVaultUnlocked ? "Khóa kho riêng tư" : "Mở kho riêng tư",
                        isActive: app.privateVaultUnlocked
                    ) {
                        handlePrivateVaultToggle()
                    }
                    IconButton(systemName: "folder.badge.plus", tooltip: "Tạo danh sách") {
                        activeVaultSheet = .createCollection
                    }
                    Menu {
                        Button {
                            newPINInput = ""
                            showSetPINAlert = true
                        } label: {
                            Label("Đặt / Đổi mã PIN", systemImage: "key")
                        }
                        Button {
                            activeVaultSheet = .qrScanner
                        } label: {
                            Label("Quét mã QR danh sách", systemImage: "qrcode.viewfinder")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Tùy chọn thư viện")
                }
            }
            .sheet(item: $activeVaultSheet) { sheet in
                switch sheet {
                case .createCollection:
                    CreateCollectionSheet()
                case .shareCollection(let col):
                    PublicPlaylistShareSheet(collection: col)
                case .qrScanner:
                    QRScannerSheet { code in
                        if !app.importPublicPlaylistPayload(code) {
                            app.showHUD("Mã QR không hợp lệ")
                        }
                    }
                case .importPlaylist:
                    DocumentPicker(contentTypes: [.item, .json, .plainText, .data]) { url in
                        if let text = try? String(contentsOf: url, encoding: .utf8),
                           app.importPublicPlaylistPayload(text) {
                            return
                        }
                        app.showHUD("Tệp JSON không hợp lệ")
                    }
                }
            }
            .alert("Mở kho riêng tư", isPresented: $showPINAlert) {
                SecureField("Nhập mã PIN", text: $pinInput)
                Button("Mở khóa") {
                    Task {
                        let ok = await app.unlockPrivateVault(pin: pinInput)
                        pinInput = ""
                        if !ok { app.showError("Mã PIN không đúng.") }
                    }
                }
                Button("Hủy", role: .cancel) { pinInput = "" }
            }
            .alert("Đặt mã PIN", isPresented: $showSetPINAlert) {
                SecureField("Tối thiểu 4 ký tự", text: $newPINInput)
                Button("Lưu") {
                    let clean = newPINInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    newPINInput = ""
                    if clean.count >= 4 {
                        app.setPrivateVaultPIN(clean)
                    } else {
                        app.showError("Mã PIN cần tối thiểu 4 ký tự.")
                    }
                }
                Button("Hủy", role: .cancel) { newPINInput = "" }
            }
        } destination: { route in
            switch route {
            case .item(let source, let id, let chapterIdx):
                let sid = SourceID(rawValue: source)
                if (app.source(byID: sid) != nil || sid == AppModel.cloudTransientSourceID || app.downloads.isDownloaded(sourceID: sid, itemID: id)),
                   let item = app.item(sourceID: sid, itemID: id) {
                    PlayerHost(sourceID: sid, item: item, initialChapterIndex: chapterIdx)
                } else {
                    MissingView()
                }
            case .work(let source, let workID):
                let sid = SourceID(rawValue: source)
                if app.source(byID: sid) != nil {
                    WorkDetailView(sourceID: sid, workID: workID) { s, it, chIdx in
                        vaultPath.append(Route.item(s.rawValue, it.id, chIdx))
                    }
                } else {
                    MissingView()
                }
            case .collection(let cid):
                if let col = app.visibleCollections.first(where: { $0.id == cid }) {
                    CollectionDetailView(collection: col)
                } else {
                    MissingView()
                }
            case .genre(let name, let kind, let sourceIDRaw):
                GenreExploreView(
                    genreName: name,
                    initialKind: kind,
                    initialSourceID: sourceIDRaw.map(SourceID.init(rawValue:))
                )
            case .creator(let name, let role, let kind, let sourceIDRaw, let upstreamID):
                CreatorExploreView(
                    creatorName: name,
                    role: role,
                    initialKind: kind,
                    initialSourceID: sourceIDRaw.map(SourceID.init(rawValue:)),
                    initialUpstreamID: upstreamID
                )
            }
        }
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
    }

    private var vaultTabBar: some View {
        HStack(spacing: 6) {
            ForEach(VaultTab.allCases) { tab in
                let selected = activeTab == tab
                Button {
                    HapticTap.selection()
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
                        activeTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbol)
                            .font(.caption.weight(.semibold))
                        Text(tab.title)
                            .font(.system(.caption, design: app.theme.uiTemplate.labelFontDesign).weight(selected ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        switch tab {
                        case .downloads:
                            VaultDownloadBadgeText(selected: selected)
                        case .cloud:
                            let count = app.linkedStorageProfiles.count
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .lineLimit(1)
                                    .opacity(selected ? 0.85 : 0.65)
                            }
                        case .playlists:
                            let count = app.visibleCollections.count
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .lineLimit(1)
                                    .opacity(selected ? 0.85 : 0.65)
                            }
                        case .saved:
                            let count = app.vault.count
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .lineLimit(1)
                                    .opacity(selected ? 0.85 : 0.65)
                            }
                        }
                    }
                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : .primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if selected {
                            if reduceMotion {
                                app.theme.pillShape()
                                    .fill(app.theme.filledAccentColor)
                            } else {
                                app.theme.pillShape()
                                    .fill(app.theme.filledAccentColor)
                                    .matchedGeometryEffect(id: "vaultActiveTab", in: vaultTabNS)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .meineSurface(.capsule, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private func handlePrivateVaultToggle() {
        if app.privateVaultUnlocked {
            app.lockPrivateVault()
            app.showHUD("Đã khóa kho riêng tư")
        } else {
            Task {
                if BiometricAuth.isAvailable {
                    let ok = await app.unlockPrivateVault(pin: nil)
                    if !ok {
                        if app.privateVaultPINHash != nil {
                            showPINAlert = true
                        } else {
                            app.showHUD("Xác thực thất bại.")
                        }
                    }
                } else if app.privateVaultPINHash != nil {
                    showPINAlert = true
                } else {
                    newPINInput = ""
                    showSetPINAlert = true
                }
            }
        }
    }

    private var kindFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                kindPill(nil, "Tất cả")
                ForEach(MediaKind.allCases) { kind in
                    kindPill(kind, kind.accessibilityName)
                }
            }
        }
    }

    private func kindPill(_ kind: MediaKind?, _ title: String) -> some View {
        let on = filterKind == kind
        let pillShape = app.theme.pillShape()
        return Button {
            HapticTap.selection()
            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { filterKind = kind }
        } label: {
            Text(title)
                .font(.system(.caption, design: app.theme.effectiveLabelFontDesign).weight(on ? .bold : .medium))
                .foregroundStyle(on ? app.theme.filledAccentInkColor : .primary)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(minHeight: 44)
                .background(on ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill, in: pillShape)
                .overlay(pillShape.strokeBorder(app.theme.hairlineBorderColor, lineWidth: on ? 0 : 0.65))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func collectionsSection(excludingMusicPlaylists: Bool) -> some View {
        let cols = app.visibleCollections.filter { col in
            if let fk = filterKind, col.kind != fk { return false }
            if excludingMusicPlaylists && col.kind == .music && col.collectionKind == .playlist {
                return false
            }
            return true
        }
        if !cols.isEmpty || !excludingMusicPlaylists {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(excludingMusicPlaylists ? "Bộ sưu tập khác" : "Danh sách & Album")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Button {
                        activeVaultSheet = .importPlaylist
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Nhập tệp Playlist")
                }

                if cols.isEmpty {
                    Button {
                        HapticTap.light()
                        activeVaultSheet = .createCollection
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "rectangle.stack.badge.plus")
                                .font(.title3)
                                .foregroundStyle(app.theme.filledAccentColor)
                            Text("Tạo danh sách hoặc album mới")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(cols) { col in
                            HStack(spacing: 8) {
                                CompatNavigationLink(value: Route.collection(col.id)) {
                                    HStack(spacing: 12) {
                                        Image(systemName: col.collectionKind.symbol)
                                            .font(.title3)
                                            .foregroundStyle(col.isPrivate ? app.theme.warningColor : app.theme.filledAccentColor)
                                            .frame(width: 44, height: 44)
                                            .background(app.theme.chipUnselectedFill, in: app.theme.controlShape())
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 5) {
                                                Text(col.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                if col.isPrivate {
                                                    Image(systemName: "lock.fill")
                                                        .font(.caption2)
                                                        .foregroundStyle(app.theme.warningColor)
                                                }
                                            }
                                            Text(collectionSummary(col))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))

                                if col.kind == .music && !col.items.isEmpty {
                                    IconButton(systemName: "play.fill", tooltip: "Phát") {
                                        app.playPlaylist(col, startIndex: 0, automix: false)
                                    }
                                }

                                Menu {
                                    if col.kind == .music && !col.items.isEmpty {
                                        Button {
                                            let entries = app.playlistItems(for: col)
                                            app.downloads.downloadPlaylist(entries: entries) { app.showHUD($0) }
                                        } label: {
                                            Label("Tải offline", systemImage: "arrow.down.circle")
                                        }
                                    }
                                    if !col.isPrivate {
                                        Button {
                                            activeVaultSheet = .shareCollection(col)
                                        } label: {
                                            Label("Chia sẻ QR / JSON", systemImage: "qrcode")
                                        }
                                    }
                                    Button(role: .destructive) {
                                        app.deleteCollection(col)
                                    } label: {
                                        Label("Xóa danh sách", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Tùy chọn \(col.title)")
                            }
                            .padding(12)
                            .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                        }
                    }
                }
            }
        }
    }

    private func collectionSummary(_ col: VaultCollection) -> String {
        if col.childCollectionIDs.isEmpty {
            return "\(col.collectionKind.title) · \(col.items.count) mục"
        }
        return "\(col.collectionKind.title) · \(col.items.count) mục · \(col.childCollectionIDs.count) nhóm"
    }

    private var savedItemsSection: some View {
        let filtered = app.vault.filter { filterKind == nil || $0.kind == filterKind }
        return LazyVStack(alignment: .leading, spacing: 10) {
            if filtered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "bookmark")
                        .font(.system(size: 38, weight: .ultraLight))
                        .foregroundStyle(.secondary)
                    Text("Chưa có mục đã lưu")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            } else {
                ForEach(filtered) { record in
                    let resolvedSource = app.source(byID: record.sourceID)
                    let resolvedItem: CatalogItem? = {
                        guard var item = app.item(sourceID: record.sourceID, itemID: record.itemID) else { return nil }
                        if let recURL = record.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !recURL.isEmpty,
                           !UpstreamRunner.isEpisodeMediaScheme(recURL),
                           (item.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                            item.workDetailURL = recURL
                        }
                        if let recSID = record.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !recSID.isEmpty,
                           (item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                            item.seriesID = recSID
                        }
                        return item
                    }()
                    let coverURL = app.downloads.localCoverURL(sourceID: record.sourceID, itemID: record.itemID)?.absoluteString
                        ?? resolvedItem?.coverURL
                    let isOffline = app.downloads.isDownloaded(sourceID: record.sourceID, itemID: record.itemID)
                    let destination: Route = {
                        if let resolvedItem, let resolvedSource {
                            return Route.entry(source: resolvedSource, item: resolvedItem, app: app)
                        }
                        return Route.item(record.sourceID.rawValue, record.itemID)
                    }()

                    CompatNavigationLink(value: destination) {
                        HStack(spacing: 12) {
                            ZStack {
                                app.theme.controlShape()
                                    .fill(app.theme.chipUnselectedFill)
                                if coverURL != nil {
                                    CachedCoverImage(urlString: coverURL, fallbackSymbol: record.symbol, maxPixelSize: 144)
                                } else {
                                    Image(systemName: record.symbol)
                                        .font(.title3)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(resolvedItem?.artist ?? record.kind.accessibilityName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isOffline {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(app.theme.successColor)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(11)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                    .contextMenu {
                        if let resolvedItem {
                            let resolvedWork = resolvedSource.flatMap { app.work(forWorkID: resolvedItem.id, in: $0) }
                            SourceDownloadContextMenuItems(sourceID: record.sourceID, item: resolvedItem, work: resolvedWork)
                        }
                        Button(role: .destructive) {
                            app.removeVaultRecord(record)
                        } label: {
                            Label("Bỏ lưu khỏi Thư viện", systemImage: "bookmark.slash")
                        }
                    }
                }
            }
        }
    }
}

struct CollectionDetailView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.optionalTabBarChrome) private var tabBarChrome
    var collection: VaultCollection
    @State private var showShare = false
    @State private var presentShortsPlaylist = false
    @State private var shortsPlayerToken = UUID()

    private var liveCollection: VaultCollection {
        app.visibleCollections.first(where: { $0.id == collection.id }) ?? collection
    }

    var body: some View {
        let col = liveCollection
        let nested = col.childCollectionIDs.compactMap { cid in
            app.visibleCollections.first(where: { $0.id == cid })
        }
        let musicResolved = col.kind == .music ? app.playlistItems(for: col) : []
        let shortsResolved = col.kind == .shorts ? app.playlistItems(for: col) : []
        let allDownloaded = !musicResolved.isEmpty && musicResolved.allSatisfy {
            app.downloads.isDownloaded(sourceID: $0.sourceID, itemID: $0.item.id)
        }
        let allShortsDownloaded = !shortsResolved.isEmpty && shortsResolved.allSatisfy {
            app.downloads.isDownloaded(sourceID: $0.sourceID, itemID: $0.item.id)
        }

        List {
            if col.kind == .shorts, !shortsResolved.isEmpty {
                Section {
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.medium()
                            presentShortsPlaylist = true
                        } label: {
                            Label("Xem trọn bộ (\(shortsResolved.count) tập)", systemImage: "play.rectangle.on.rectangle.fill")
                        }
                        .buttonStyle(MeineButtonStyle(.primary))

                        Button {
                            HapticTap.light()
                            app.downloads.downloadPlaylist(entries: shortsResolved) { app.showHUD($0) }
                        } label: {
                            Image(systemName: allShortsDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                                .font(.title3.weight(.semibold))
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, ink: allShortsDownloaded ? app.theme.successColor : app.theme.filledAccentColor))
                        .accessibilityLabel(allShortsDownloaded ? "Đã tải trọn bộ Shorts" : "Tải trọn bộ Shorts offline")
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }

            if col.kind == .music && !musicResolved.isEmpty {
                Section {
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.medium()
                            app.playPlaylist(col, startIndex: 0, automix: false)
                        } label: {
                            Label("Phát", systemImage: "play.fill")
                        }
                        .buttonStyle(MeineButtonStyle(.primary))

                        Button {
                            HapticTap.medium()
                            app.playPlaylist(col, startIndex: 0, automix: true)
                        } label: {
                            Label("Automix", systemImage: "infinity")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary))

                        Button {
                            HapticTap.light()
                            app.downloads.downloadPlaylist(entries: musicResolved) { app.showHUD($0) }
                        } label: {
                            Image(systemName: allDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                                .font(.title3.weight(.semibold))
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, ink: allDownloaded ? app.theme.successColor : app.theme.filledAccentColor))
                        .accessibilityLabel(allDownloaded ? "Đã tải toàn bộ Playlist" : "Tải toàn bộ Playlist offline")
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }

            if !nested.isEmpty {
                Section("Danh sách con (\(nested.count))") {
                    ForEach(nested) { sub in
                        CompatNavigationLink(value: Route.collection(sub.id)) {
                            Label("\(sub.title) (\(sub.items.count))", systemImage: sub.collectionKind.symbol)
                        }
                    }
                }
            }

            Section("Nội dung (\(col.items.count))") {
                if col.items.isEmpty {
                    Text("Danh sách trống").foregroundStyle(.secondary)
                } else {
                    let indexedRefs: [(offset: Int, ref: MediaRef, uniqueID: String)] = {
                        var counts: [MediaRef: Int] = [:]
                        return col.items.enumerated().map { idx, ref in
                            let occ = counts[ref, default: 0]
                            counts[ref] = occ + 1
                            return (idx, ref, "\(ref.sourceID.rawValue)::\(ref.itemID.rawValue)#\(occ)")
                        }
                    }()
                    ForEach(indexedRefs, id: \.uniqueID) { entry in
                        let idx = entry.offset
                        let ref = entry.ref
                        if let item = app.item(sourceID: ref.sourceID, itemID: ref.itemID.rawValue) {
                            if col.kind == .music {
                                let dlStatus = app.downloads.status(sourceID: ref.sourceID, itemID: item.id)
                                HStack(spacing: 10) {
                                    Button {
                                        HapticTap.light()
                                        if let startIdx = musicResolved.firstIndex(where: { $0.item.id == item.id && $0.sourceID == ref.sourceID }) {
                                            app.playPlaylist(col, startIndex: startIdx, automix: app.audioAutomixEnabled)
                                        } else {
                                            app.playPlaylist(col, startIndex: min(idx, max(0, musicResolved.count - 1)), automix: app.audioAutomixEnabled)
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol, maxPixelSize: 144)
                                                .frame(width: 40, height: 40)
                                                .background(app.theme.chipUnselectedFill)
                                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(app.theme.inkColor)
                                                    .lineLimit(1)
                                                Text(item.artist ?? item.subtitle)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                        }
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        HapticTap.light()
                                        switch dlStatus {
                                        case .completed:
                                            app.showHUD("Đã lưu offline")
                                        case .downloading:
                                            app.downloads.cancel(key: OfflineDownloadManager.makeKey(sourceID: ref.sourceID, itemID: item.id))
                                        case .idle, .failed:
                                            app.downloads.download(sourceID: ref.sourceID, item: item, source: app.source(byID: ref.sourceID)) { app.showHUD($0) }
                                        }
                                    } label: {
                                        Group {
                                            switch dlStatus {
                                            case .downloading(let p):
                                                DownloadProgressRing(progress: p, tint: app.theme.filledAccentColor, size: 20, lineWidth: 2.2)
                                            case .completed:
                                                Image(systemName: "arrow.down.circle.fill")
                                                    .foregroundStyle(app.theme.successColor)
                                            case .idle, .failed:
                                                Image(systemName: "arrow.down.circle")
                                                    .foregroundStyle(app.theme.secondaryInkColor)
                                            }
                                        }
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(dlStatus == .completed ? "Đã tải offline" : "Tải \(item.title) offline")
                                }
                                .contextMenu {
                                    SourceDownloadContextMenuItems(sourceID: ref.sourceID, item: item)
                                }
                            } else {
                                CompatNavigationLink(value: Route.item(ref.sourceID.rawValue, item.id)) {
                                    HStack(spacing: 12) {
                                        Image(systemName: item.symbol)
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .frame(width: 32)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title).font(.subheadline.weight(.semibold))
                                            Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                                .contextMenu {
                                    let resolvedWork = app.source(byID: ref.sourceID).flatMap { app.work(forWorkID: item.id, in: $0) }
                                    SourceDownloadContextMenuItems(sourceID: ref.sourceID, item: item, work: resolvedWork)
                                }
                            }
                        } else {
                            HStack(spacing: 10) {
                                Image(systemName: "questionmark.folder").foregroundStyle(.secondary)
                                Text("\(ref.itemID.rawValue)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets where col.items.indices.contains(idx) {
                            app.removeItem(col.items[idx], fromCollectionID: col.id)
                        }
                    }
                    .onMove { from, to in
                        app.moveItem(inCollectionID: col.id, fromOffsets: from, toOffset: to)
                    }
                }
            }
        }
        .compatScrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
        .hidesMeineTabBar()
        .navigationTitle(col.title)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if !col.items.isEmpty {
                    EditButton()
                }
                if !col.isPrivate {
                    IconButton(systemName: "qrcode", tooltip: "Chia sẻ") {
                        showShare = true
                    }
                }
            }
        }
        .sheet(isPresented: $showShare) {
            PublicPlaylistShareSheet(collection: col)
        }
        .compatNavigationDestination(isPresented: $presentShortsPlaylist) {
            if let firstShort = shortsResolved.first {
                ShortsFeedView(
                    sourceID: firstShort.sourceID,
                    items: shortsResolved.map(\.item),
                    startID: firstShort.item.id,
                    initialLockedSeriesTitle: col.title
                )
                .onAppear {
                    ShortsSessionGate.shared.hasActivatedShorts = true
                    app.enterMediaPlayer(token: shortsPlayerToken)
                }
                .onDisappear {
                    app.leaveMediaPlayer(token: shortsPlayerToken)
                    tabBarChrome?.resetScroll()
                }
            }
        }
    }
}

private struct CreateCollectionSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var collectionKind: VaultCollectionKind = .playlist
    @State private var mediaKind: MediaKind = .music
    @State private var isPrivate = false
    @State private var selectedRefs: Set<MediaRef> = []
    @State private var selectedChildIDs: Set<String> = []
    @State private var cachedCandidates: [(sourceID: SourceID, item: CatalogItem)] = []

    private func rebuildCandidates(for kind: MediaKind) -> [(sourceID: SourceID, item: CatalogItem)] {
        var seen = Set<MediaRef>()
        var result: [(SourceID, CatalogItem)] = []
        for src in app.visibleSources {
            for item in src.catalog where item.kind == kind {
                let ref = app.mediaRef(sourceID: src.id, item: item)
                if seen.insert(ref).inserted {
                    result.append((src.id, item))
                }
            }
        }
        return result
    }

    var body: some View {
        let candidateChildren = app.visibleCollections.filter { $0.isPrivate == isPrivate && $0.collectionKind != .album }
        let itemsToPick = cachedCandidates

        CompatNavigationStack {
            Form {
                Section("Thông tin") {
                    TextField("Tên danh sách", text: $title)
                    Picker("Loại", selection: $collectionKind) {
                        ForEach(VaultCollectionKind.allCases) { ck in
                            Text(ck.title).tag(ck)
                        }
                    }
                    Picker("Nội dung", selection: $mediaKind) {
                        ForEach(MediaKind.allCases) { mk in
                            Text(mk.accessibilityName).tag(mk)
                        }
                    }
                    Toggle("Kho riêng tư (Face ID)", isOn: $isPrivate)
                        .tint(app.theme.filledAccentColor)
                }

                if collectionKind == .album && !candidateChildren.isEmpty {
                    Section("Danh sách con") {
                        ForEach(candidateChildren) { sub in
                            let picked = selectedChildIDs.contains(sub.id)
                            Button {
                                if picked { selectedChildIDs.remove(sub.id) } else { selectedChildIDs.insert(sub.id) }
                            } label: {
                                HStack {
                                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(picked ? app.theme.filledAccentColor : .secondary)
                                    Text(sub.title)
                                    Spacer()
                                    Text("\(sub.items.count) mục").font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("Thêm mục (\(itemsToPick.count))") {
                    if itemsToPick.isEmpty {
                        Text("Chưa có mục \(mediaKind.accessibilityName)").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(itemsToPick.prefix(80).enumerated()), id: \.offset) { _, pair in
                            let ref = app.mediaRef(sourceID: pair.sourceID, item: pair.item)
                            let picked = selectedRefs.contains(ref)
                            Button {
                                HapticTap.selection()
                                if picked { selectedRefs.remove(ref) } else { selectedRefs.insert(ref) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(picked ? app.theme.filledAccentColor : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(pair.item.title)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if let artist = pair.item.artist, !artist.isEmpty {
                                            Text(artist)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Tạo danh sách")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tạo") {
                        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        app.createCollection(
                            title: clean,
                            kind: mediaKind,
                            collectionKind: collectionKind,
                            items: Array(selectedRefs),
                            childCollectionIDs: collectionKind == .album ? Array(selectedChildIDs) : [],
                            isPrivate: isPrivate
                        )
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .task(id: mediaKind) {
                cachedCandidates = rebuildCandidates(for: mediaKind)
            }
        }
    }
}

private struct PublicPlaylistShareSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var collection: VaultCollection
    @State private var showShareFile = false
    @State private var exportFileURL: URL?
    @State private var cachedJSON: String = "{}"
    @State private var cachedQR: UIImage?

    var body: some View {
        CompatNavigationStack {
            VStack(spacing: 18) {
                SheetFeedbackBanner()
                if let qr = cachedQR {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 220, height: 220)
                        .padding(14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
                } else {
                    ProgressView()
                        .frame(width: 220, height: 220)
                }
                Text(collection.title)
                    .font(.headline)
                Text("Quét mã QR hoặc nạp tệp .json để chia sẻ danh sách.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 12) {
                    Button {
                        ClipboardAutoImportCoordinator.copyToPasteboard(cachedJSON)
                        app.showHUD("Đã sao chép JSON")
                    } label: {
                        Label("Chép JSON", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary))

                    Button {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(collection.title).json")
                        try? cachedJSON.write(to: url, atomically: true, encoding: .utf8)
                        exportFileURL = url
                        showShareFile = true
                    } label: {
                        Label("Xuất .json", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
                }
                Spacer()
            }
            .padding(24)
            .navigationTitle("Chia sẻ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .sheet(isPresented: $showShareFile) {
                if let exportFileURL { ShareSheet(items: [exportFileURL]) }
            }
            .task(id: collection.id) {
                let json = app.exportPublicPlaylistJSON(collection) ?? "{}"
                cachedJSON = json
                let b64 = Data(json.utf8).base64EncodedString()
                cachedQR = await Task.detached(priority: .userInitiated) {
                    QRCodeRenderer.image(from: b64)
                }.value
            }
        }
        .compatPresentationDetents([.medium, .large])
    }
}

// MARK: - Recents & Universal Progress Timeline

struct RecentsView: View {
    private struct ResolvedRecentEntry: Identifiable {
        let key: String
        let snapshot: ProgressSnapshot
        let item: CatalogItem
        var id: String { key }
    }

    @EnvironmentObject private var app: AppModel
    @State private var recentsPath: [Route] = []
    @State private var isSelecting = false
    @State private var selectedKeys: Set<String> = []
    @State private var confirmClearAll = false

    var body: some View {
        let recentList = resolvedRecent
        let hasAnyHistory = !recentList.isEmpty || !app.progressByKey.isEmpty
        CompatNavigationPathStack(path: $recentsPath) {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(recentList) { entry in
                        recentRow(entry)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, app.activeAudioItem != nil ? 156 : 96)
            }
            .compatScrollContentBackground(.hidden)
            .background(Color.clear)
            .meineTransparentNavigation()
            .trackTabBarScroll()
            .compatTrackScrollMotionGate()
            .onDisappear {
                ScrollMotionGate.shared.isScrolling = false
            }
            .navigationTitle(isSelecting ? "Đã chọn \(selectedKeys.count)" : "Tiến trình")
            .toolbar {
                recentsToolbar(for: recentList, hasAnyHistory: hasAnyHistory)
            }
            .confirmationDialog(
                "Xoá sạch toàn bộ tiến trình xem/đọc?",
                isPresented: $confirmClearAll,
                titleVisibility: .visible
            ) {
                Button("Xoá tất cả", role: .destructive) {
                    selectedKeys.removeAll()
                    isSelecting = false
                    app.clearAllProgressCompletely()
                    DispatchQueue.main.async {
                        app.showHUD("Đã xoá sạch lịch sử")
                    }
                }
                Button("Huỷ", role: .cancel) {}
            }
            .overlay {
                if recentList.isEmpty {
                    recentsEmptyOverlay
                }
            }
        } destination: { route in
            recentsDestination(for: route)
        }
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
    }

    private var resolvedRecent: [ResolvedRecentEntry] {
        app.sortedRecentSnapshots.compactMap { snap in
            guard let item = app.item(sourceID: snap.ref.sourceID, itemID: snap.ref.itemID.rawValue) else { return nil }
            return ResolvedRecentEntry(key: app.progressKey(snap.ref), snapshot: snap, item: item)
        }
    }

    @ViewBuilder
    private func recentRow(_ entry: ResolvedRecentEntry) -> some View {
        let isSelected = selectedKeys.contains(entry.key)
        HStack(spacing: 4) {
            Button {
                if isSelecting {
                    HapticTap.selection()
                    toggleSelection(entry.key)
                } else {
                    HapticTap.light()
                    recentsPath.append(Route.item(entry.snapshot.ref.sourceID.rawValue, entry.item.id))
                }
            } label: {
                recentRowCardContent(entry, isSelected: isSelected)
            }
            .buttonStyle(.plain)

            if !isSelecting {
                Button {
                    HapticTap.light()
                    selectedKeys.remove(entry.key)
                    app.removeProgressCompletely(for: entry.snapshot.ref, includeSiblingEpisodes: false)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Xoá khỏi lịch sử")

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 4)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .meineSurface(
            .scrollCard,
            cornerRadius: app.theme.cardCornerRadius,
            border: isSelected ? app.theme.filledAccentColor.opacity(0.65) : app.theme.hairlineBorderColor
        )
        .contextMenu {
            SourceDownloadContextMenuItems(sourceID: entry.snapshot.ref.sourceID, item: entry.item)
            Button(role: .destructive) {
                HapticTap.light()
                selectedKeys.remove(entry.key)
                app.removeProgressCompletely(for: entry.snapshot.ref, includeSiblingEpisodes: false)
            } label: {
                Label("Xoá khỏi lịch sử", systemImage: "trash")
            }
            Button(role: .destructive) {
                HapticTap.light()
                selectedKeys.remove(entry.key)
                app.removeProgressCompletely(for: entry.snapshot.ref, includeSiblingEpisodes: true)
            } label: {
                Label("Xoá cả bộ truyện/phim", systemImage: "trash.fill")
            }
        }
    }

    private func recentRowCardContent(_ entry: ResolvedRecentEntry, isSelected: Bool) -> some View {
        let cover = app.downloads.localCoverURL(sourceID: entry.snapshot.ref.sourceID, itemID: entry.item.id)?.absoluteString ?? entry.item.coverURL
        let shape = app.theme.controlShape()
        return HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? app.theme.filledAccentColor : .secondary)
            }
            ZStack {
                shape
                    .fill(app.theme.chipUnselectedFill)
                if cover != nil {
                    CachedCoverImage(urlString: cover, fallbackSymbol: entry.item.symbol, maxPixelSize: 144)
                } else {
                    Image(systemName: entry.item.symbol)
                        .font(.title3)
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            }
            .frame(width: 44, height: 44)
            .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("\(progressSummary(entry.snapshot)) · \(relative(entry.snapshot.updatedAt))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let frac = entry.snapshot.completionFraction {
                    ProgressView(value: frac)
                        .tint(app.theme.filledAccentColor)
                }
            }
            Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
    }

    private var recentsEmptyOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: "play.circle")
                .font(.system(size: 44, weight: .ultraLight))
                .foregroundStyle(.secondary)
            Text("Chưa có lịch sử phát")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(32)
    }

    @ToolbarContentBuilder
    private func recentsToolbar(for recentList: [ResolvedRecentEntry], hasAnyHistory: Bool) -> some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            if isSelecting {
                let allSelected = !recentList.isEmpty && selectedKeys.count >= recentList.count
                Button(allSelected ? "Bỏ chọn" : "Chọn hết") {
                    HapticTap.selection()
                    if allSelected {
                        selectedKeys.removeAll()
                    } else {
                        selectedKeys = Set(recentList.map(\.key))
                    }
                }
            }
        }
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            if isSelecting {
                Button(role: .destructive) {
                    deleteSelected(from: recentList)
                } label: {
                    Text("Xoá (\(selectedKeys.count))")
                        .foregroundStyle(selectedKeys.isEmpty ? Color.secondary : Color.red)
                }
                .disabled(selectedKeys.isEmpty)

                Button("Xong") {
                    HapticTap.selection()
                    isSelecting = false
                    selectedKeys.removeAll()
                }
                .compatFontWeight(.semibold)
            } else {
                if !recentList.isEmpty {
                    Button("Chọn") {
                        HapticTap.selection()
                        selectedKeys.removeAll()
                        isSelecting = true
                    }
                }
                if hasAnyHistory {
                    Menu {
                        Button(role: .destructive) {
                            HapticTap.light()
                            confirmClearAll = true
                        } label: {
                            Label("Xoá tất cả lịch sử", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("Tuỳ chọn lịch sử")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func recentsDestination(for route: Route) -> some View {
        switch route {
        case .item(let source, let id, let chapterIdx):
            let sid = SourceID(rawValue: source)
            if (app.source(byID: sid) != nil || sid == AppModel.cloudTransientSourceID || app.downloads.isDownloaded(sourceID: sid, itemID: id)),
               let item = app.item(sourceID: sid, itemID: id) {
                PlayerHost(sourceID: sid, item: item, initialChapterIndex: chapterIdx)
            } else {
                MissingView()
            }
        case .work(let source, let workID):
            let sid = SourceID(rawValue: source)
            if app.source(byID: sid) != nil {
                WorkDetailView(sourceID: sid, workID: workID) { s, it, chIdx in
                    recentsPath.append(Route.item(s.rawValue, it.id, chIdx))
                }
            } else {
                MissingView()
            }
        case .collection(let cid):
            if let col = app.visibleCollections.first(where: { $0.id == cid }) {
                CollectionDetailView(collection: col)
            } else {
                MissingView()
            }
        case .genre(let name, let kind, let sourceIDRaw):
            GenreExploreView(
                genreName: name,
                initialKind: kind,
                initialSourceID: sourceIDRaw.map(SourceID.init(rawValue:))
            )
        case .creator(let name, let role, let kind, let sourceIDRaw, let upstreamID):
            CreatorExploreView(
                creatorName: name,
                role: role,
                initialKind: kind,
                initialSourceID: sourceIDRaw.map(SourceID.init(rawValue:)),
                initialUpstreamID: upstreamID
            )
        }
    }

    private func toggleSelection(_ key: String) {
        if selectedKeys.contains(key) {
            selectedKeys.remove(key)
        } else {
            selectedKeys.insert(key)
        }
    }

    private func deleteSelected(from recentList: [ResolvedRecentEntry]) {
        let refs = recentList.filter { selectedKeys.contains($0.key) }.map(\.snapshot.ref)
        guard !refs.isEmpty else { return }
        HapticTap.light()
        let count = refs.count
        selectedKeys.removeAll()
        isSelecting = false
        app.removeProgressBatch(refs: refs, includeSiblingEpisodes: false)
        DispatchQueue.main.async {
            app.showHUD("Đã xoá \(count) mục khỏi lịch sử")
        }
    }

    private func progressSummary(_ snap: ProgressSnapshot) -> String {
        switch snap.payload {
        case .cinema(let current, let duration, let completed):
            return completed ? "Đã xem xong" : "\(TimeCodes.format(current)) / \(TimeCodes.format(duration))"
        case .music(let seconds, _, _, _, let duration):
            if let duration, duration > 0 {
                return "Đang nghe · \(TimeCodes.format(seconds)) / \(TimeCodes.format(duration))"
            }
            return "Đang nghe · \(TimeCodes.format(seconds))"
        case .mangaPaged(let page, let total):
            return "Trang \(page + 1)/\(total)"
        case .mangaWebtoon:
            return "Đang đọc"
        case .novel(_, _, let pct):
            return "Đã đọc \(Int((pct * 100).rounded()))%"
        }
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "vi")
        return formatter
    }()

    private func relative(_ date: Date) -> String {
        Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Unified Searchable Multi-Select Site & Genre Filter Sheet

private struct SourceSitePickerSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    let sourceID: SourceID
    let initialUpstreamIDs: Set<String>
    let onOpenWebView: ((URL, String) -> Void)?
    let onBrowseKeiyoushi: (() -> Void)?
    let onApply: (_ upstreamIDs: Set<String>) -> Void

    @State private var searchQuery = ""
    @State private var languageFilter: SourceLanguage? = nil
    @State private var draftUpstreamIDs: Set<String>
    @State private var swapUpstream: UpstreamDescriptor?
    @State private var swapURLDraft = ""
    @State private var showLinkSwapAlert = false
    @State private var newPresetName = ""
    @State private var showSavePresetAlert = false
    @State private var customSubPageTitle = ""
    @State private var customSubPageURL = ""
    @State private var showAddSubPageAlert = false

    init(
        sourceID: SourceID,
        initialUpstreamIDs: Set<String>,
        onOpenWebView: ((URL, String) -> Void)? = nil,
        onBrowseKeiyoushi: (() -> Void)? = nil,
        onApply: @escaping (_ upstreamIDs: Set<String>) -> Void
    ) {
        self.sourceID = sourceID
        self.initialUpstreamIDs = initialUpstreamIDs
        self.onOpenWebView = onOpenWebView
        self.onBrowseKeiyoushi = onBrowseKeiyoushi
        self.onApply = onApply
        _draftUpstreamIDs = State(initialValue: initialUpstreamIDs)
    }

    private var source: SourceManifest? {
        app.source(byID: sourceID)
    }

    private static func languageSortRank(_ lang: SourceLanguage) -> Int {
        switch lang {
        case .vi: return 0
        case .multi: return 1
        case .en: return 2
        case .ja: return 3
        case .ko: return 4
        case .zh: return 5
        }
    }

    var body: some View {
        CompatNavigationStack {
            Group {
                if let source {
                    let includeNSFW = app.effectiveShowNSFW(for: source.id)
                    let activeUps = source.browsableUpstreams(includeNSFW: includeNSFW)
                    let validIDs = Set(activeUps.map(\.id))
                    let effectiveDraft: Set<String> = {
                        let intersected = draftUpstreamIDs.intersection(validIDs)
                        if !intersected.isEmpty { return intersected }
                        if let first = activeUps.first?.id { return [first] }
                        return []
                    }()
                    let countsByUp = app.worksByUpstream(for: source).byUpstream
                    let accent = source.design?.usableAccentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
                    let foldedQ = GenreSlugHelper.fold(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))
                    let langByUpID: [String: SourceLanguage] = Dictionary(
                        uniqueKeysWithValues: activeUps.map { ($0.id, SourceLanguage.infer(forUpstream: $0)) }
                    )
                    let availableLangs: [SourceLanguage] = {
                        let present = Set(langByUpID.values)
                        return SourceLanguage.allCases.filter { present.contains($0) }
                    }()

                    let filteredUpstreams: [UpstreamDescriptor] = activeUps
                        .enumerated()
                        .filter { _, up in
                            if let lf = languageFilter, langByUpID[up.id] != lf {
                                return false
                            }
                            guard !foldedQ.isEmpty else { return true }
                            let lang = langByUpID[up.id] ?? .multi
                            return GenreSlugHelper.fold(up.displayTitle).contains(foldedQ)
                                || GenreSlugHelper.fold(up.kind.displayName).contains(foldedQ)
                                || GenreSlugHelper.fold(up.resolvedCategory).contains(foldedQ)
                                || GenreSlugHelper.fold(up.primaryEndpointURL ?? "").contains(foldedQ)
                                || GenreSlugHelper.fold(lang.title).contains(foldedQ)
                                || lang.shortCode.lowercased().contains(foldedQ)
                        }
                        .sorted { a, b in
                            let aPicked = effectiveDraft.contains(a.element.id)
                            let bPicked = effectiveDraft.contains(b.element.id)
                            if aPicked != bPicked { return aPicked }
                            let aLang = Self.languageSortRank(langByUpID[a.element.id] ?? .multi)
                            let bLang = Self.languageSortRank(langByUpID[b.element.id] ?? .multi)
                            if aLang != bLang { return aLang < bLang }
                            return a.offset < b.offset
                        }
                        .map(\.element)
                    let allWithNSFWCount = source.browsableUpstreams(includeNSFW: true).count
                    let hiddenNSFWCount = includeNSFW ? 0 : max(0, allWithNSFWCount - activeUps.count)

                    List {
                        if availableLangs.count >= 2 {
                            Section {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        let allPicked = languageFilter == nil
                                        Button {
                                            HapticTap.selection()
                                            languageFilter = nil
                                        } label: {
                                            Text("Tất cả (\(activeUps.count))")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(allPicked ? Color.white : .primary)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 7)
                                                .background(allPicked ? accent : Color.primary.opacity(0.08), in: Capsule())
                                        }
                                        .buttonStyle(.plain)

                                        ForEach(availableLangs) { lang in
                                            let count = activeUps.filter { langByUpID[$0.id] == lang }.count
                                            let picked = languageFilter == lang
                                            let tint = Color(hex: lang.tintHex)
                                            Button {
                                                HapticTap.selection()
                                                languageFilter = picked ? nil : lang
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Text(lang.flag).font(.caption)
                                                    Text("\(lang.shortCode) (\(count))")
                                                        .font(.caption.weight(.semibold))
                                                }
                                                .foregroundStyle(picked ? Color.white : .primary)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 7)
                                                .background(picked ? tint : tint.opacity(0.13), in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowBackground(Color.clear)
                        }

                        if hiddenNSFWCount > 0 {
                            Section {
                                Button {
                                    HapticTap.selection()
                                    app.setSourceShowNSFW(source.id, show: true)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "eye.slash.fill")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.orange)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Đang ẩn +\(hiddenNSFWCount) nguồn 18+")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                        }
                                        Spacer()
                                        Text("Bật")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.orange, in: Capsule())
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Section {
                            ForEach(filteredUpstreams, id: \.id) { up in
                                let isPicked = effectiveDraft.contains(up.id)
                                let isLastPicked = isPicked && effectiveDraft.count == 1
                                let siteCount = countsByUp[up.id]?.count ?? 0
                                let siteLang = langByUpID[up.id] ?? .multi
                                let siteLangTint = Color(hex: siteLang.tintHex)
                                let siteWebURL = UpstreamRunner.webURL(forSource: source, upstreamID: up.id)
                                let hostHint: String? = {
                                    if let raw = up.primaryEndpointURL, let h = URL(string: raw)?.host, !h.isEmpty {
                                        return h
                                    }
                                    return siteWebURL?.host
                                }()
                                HStack(spacing: 8) {
                                    Button {
                                        if isLastPicked {
                                            HapticTap.light()
                                            app.showHUD("Cần giữ lại ít nhất 1 trang đang chọn")
                                            return
                                        }
                                        HapticTap.selection()
                                        var updated = effectiveDraft
                                        if isPicked {
                                            updated.remove(up.id)
                                        } else {
                                            updated.insert(up.id)
                                        }
                                        draftUpstreamIDs = updated
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .foregroundStyle(isPicked ? accent : Color.secondary.opacity(0.6))
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 6) {
                                                    Text(up.displayTitle)
                                                        .font(.subheadline.weight(isPicked ? .semibold : .regular))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                    Text("\(siteLang.flag) \(siteLang.shortCode)")
                                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                                        .foregroundStyle(siteLangTint)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(siteLangTint.opacity(0.14), in: Capsule())
                                                    if up.isNSFW {
                                                        Text("18+")
                                                            .font(.caption2.weight(.bold))
                                                            .foregroundStyle(.red)
                                                            .padding(.horizontal, 5)
                                                            .padding(.vertical, 1)
                                                            .background(Color.red.opacity(0.14), in: Capsule())
                                                    }
                                                    if up.hasUserDomainOverride {
                                                        Text("Đã đổi link")
                                                            .font(.caption2.weight(.semibold))
                                                            .foregroundStyle(accent)
                                                            .padding(.horizontal, 5)
                                                            .padding(.vertical, 1)
                                                            .background(accent.opacity(0.14), in: Capsule())
                                                    }
                                                }
                                                Text(hostHint.map { "\(up.kind.displayName) · \($0)" } ?? up.kind.displayName)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            if siteCount > 0 {
                                                Text("\(siteCount)")
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if up.kind != .local {
                                        Button {
                                            HapticTap.light()
                                            swapUpstream = up
                                            swapURLDraft = up.primaryEndpointURL ?? siteWebURL?.absoluteString ?? ""
                                            showLinkSwapAlert = true
                                        } label: {
                                            Image(systemName: "link")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(up.hasUserDomainOverride ? accent : .secondary)
                                                .frame(width: 34, height: 34)
                                                .background(up.hasUserDomainOverride ? accent.opacity(0.14) : Color.primary.opacity(0.07), in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Đổi link \(up.displayTitle)")
                                    }

                                    if let siteWebURL, let onOpenWebView {
                                        Button {
                                            HapticTap.light()
                                            onOpenWebView(siteWebURL, up.displayTitle)
                                        } label: {
                                            Image(systemName: "safari")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(accent)
                                                .frame(width: 34, height: 34)
                                                .background(accent.opacity(0.12), in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Mở web \(up.displayTitle)")
                                    }
                                }
                            }
                        } header: {
                            Text("Trang web & API (\(filteredUpstreams.count))")
                        }

                        Section {
                            let savedPresets = app.subPageMergePresets(for: source.id)
                            ForEach(savedPresets) { preset in
                                HStack(spacing: 10) {
                                    Button {
                                        HapticTap.selection()
                                        let validPicked = Set(preset.upstreamIDs).intersection(validIDs)
                                        if !validPicked.isEmpty {
                                            draftUpstreamIDs = validPicked
                                            app.showHUD("Đã chọn nhóm \"\(preset.name)\"")
                                        }
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: "square.stack.3d.up.fill")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(accent)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(preset.name)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(.primary)
                                                Text("\(preset.upstreamIDs.count) trang/API")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Button(role: .destructive) {
                                        HapticTap.light()
                                        app.deleteSubPageMergePreset(id: preset.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                            .frame(width: 32, height: 32)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Button {
                                HapticTap.light()
                                newPresetName = ""
                                showSavePresetAlert = true
                            } label: {
                                Label("Lưu \(effectiveDraft.count) trang/API đang chọn thành nhóm gộp", systemImage: "folder.badge.plus")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(accent)
                            }
                            .disabled(effectiveDraft.isEmpty)

                            Button {
                                HapticTap.light()
                                customSubPageTitle = ""
                                customSubPageURL = ""
                                showAddSubPageAlert = true
                            } label: {
                                Label("Thêm trang web / API tuỳ chỉnh để gộp", systemImage: "plus.circle")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                            }
                        } header: {
                            Text("Gộp trang & API trong nguồn")
                        }
                    }
                    .listStyle(.insetGrouped)
                    .compatScrollContentBackground(.hidden)
                    .searchable(text: $searchQuery, placement: .navigationBarDrawer(displayMode: .always), prompt: "Tìm trang web, API...")
                    .safeAreaInset(edge: .bottom) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Trang đang chọn")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("\(effectiveDraft.count)/\(activeUps.count) trang")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                HapticTap.light()
                                onApply(effectiveDraft)
                                dismiss()
                            } label: {
                                Text("Áp dụng")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.contrastingInk(forHex: source.design?.usableAccentHex ?? "#4F46E5"))
                                    .padding(.horizontal, 22)
                                    .frame(minHeight: 44)
                                    .background(accent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .meineSurface(.floatingChrome, cornerRadius: 24, border: app.theme.hairlineBorderColor)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                    }
                } else {
                    Text("Không tìm thấy nguồn")
                        .foregroundStyle(.secondary)
                }
            }
            .alert("Đổi link trang web", isPresented: $showLinkSwapAlert) {
                TextField("https://tenmienmoi.com", text: $swapURLDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Lưu & Tải lại") {
                    if let up = swapUpstream {
                        app.updateUpstreamURL(sourceID: sourceID, upstreamID: up.id, newURL: swapURLDraft)
                    }
                }
                if swapUpstream?.hasUserDomainOverride == true {
                    Button("Khôi phục link gốc") {
                        if let up = swapUpstream {
                            app.resetUpstreamURL(sourceID: sourceID, upstreamID: up.id)
                        }
                    }
                }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text("Nhập tên miền hoặc URL mới cho \(swapUpstream?.displayTitle ?? "trang này").")
            }
            .alert("Lưu nhóm gộp trang/API", isPresented: $showSavePresetAlert) {
                TextField("Tên nhóm (vd: Manga Việt nhanh)", text: $newPresetName)
                Button("Lưu") {
                    if let src = source {
                        let validIDs = Set(src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: src.id)).map(\.id))
                        let picked = draftUpstreamIDs.intersection(validIDs)
                        if !picked.isEmpty {
                            app.saveSubPageMergePreset(sourceID: src.id, name: newPresetName, upstreamIDs: picked)
                        }
                    }
                }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text("Tạo nhóm gộp các trang/API đã chọn để bật nhanh trong nguồn này.")
            }
            .alert("Thêm trang web / API vào nguồn", isPresented: $showAddSubPageAlert) {
                TextField("Tên hiển thị (tuỳ chọn)", text: $customSubPageTitle)
                TextField("https://example.com hoặc API JSON", text: $customSubPageURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Thêm & Chọn gộp") {
                    if let newID = app.appendCustomSubPageUpstream(to: sourceID, title: customSubPageTitle, rawURL: customSubPageURL) {
                        draftUpstreamIDs.insert(newID)
                    }
                }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text("Nhập URL trang web hoặc API REST/OPDS/M3U để gộp trực tiếp vào nguồn này.")
            }
            .navigationTitle("Chọn trang & API")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if let source = app.source(byID: sourceID) {
                        let activeUps = source.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: source.id))
                        let foldedQ = GenreSlugHelper.fold(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))
                        let visibleUps: [UpstreamDescriptor] = foldedQ.isEmpty
                            ? activeUps
                            : activeUps.filter {
                                GenreSlugHelper.fold($0.displayTitle).contains(foldedQ)
                                    || GenreSlugHelper.fold($0.kind.displayName).contains(foldedQ)
                                    || GenreSlugHelper.fold($0.resolvedCategory).contains(foldedQ)
                            }
                        let visibleIDs = Set(visibleUps.map(\.id))
                        let allVisibleSelected = !visibleIDs.isEmpty && visibleIDs.isSubset(of: draftUpstreamIDs)
                        Button(allVisibleSelected ? "Bỏ chọn" : "Chọn tất cả") {
                            HapticTap.selection()
                            if allVisibleSelected {
                                let remaining = draftUpstreamIDs.subtracting(visibleIDs)
                                if let first = activeUps.first?.id, remaining.isEmpty {
                                    draftUpstreamIDs = Set([first])
                                } else {
                                    draftUpstreamIDs = remaining
                                }
                            } else {
                                draftUpstreamIDs.formUnion(visibleIDs)
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .disabled(visibleIDs.isEmpty)
                    }
                }
            }
        }
    }
}

private struct SourceGenrePickerSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    let sourceID: SourceID
    let activeUpstreamIDs: Set<String>
    let initialSelectedGenres: [SourceGenre]
    let initialMatchAll: Bool
    let onApply: (_ genres: [SourceGenre], _ matchAll: Bool) -> Void

    @State private var searchQuery = ""
    @State private var draftGenreKeys: Set<String>
    @State private var draftMatchAll: Bool

    init(
        sourceID: SourceID,
        activeUpstreamIDs: Set<String>,
        initialSelectedGenres: [SourceGenre],
        initialMatchAll: Bool,
        onApply: @escaping (_ genres: [SourceGenre], _ matchAll: Bool) -> Void
    ) {
        self.sourceID = sourceID
        self.activeUpstreamIDs = activeUpstreamIDs
        self.initialSelectedGenres = initialSelectedGenres
        self.initialMatchAll = initialMatchAll
        self.onApply = onApply
        _draftGenreKeys = State(initialValue: Set(initialSelectedGenres.map { GenreSlugHelper.canonicalKey($0.name) }.filter { !$0.isEmpty }))
        _draftMatchAll = State(initialValue: initialMatchAll)
    }

    private var source: SourceManifest? {
        app.source(byID: sourceID)
    }

    private let gridColumns: [GridItem] = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        CompatNavigationStack {
            Group {
                if let source {
                    let includeNSFW = app.effectiveShowNSFW(for: source.id)
                    let supportsBrowse = UpstreamRunner.supportsBrowseTabs(for: source, includeNSFW: includeNSFW, upstreamIDs: activeUpstreamIDs)
                    let browseState = supportsBrowse ? app.browseState(for: source.id, upstreamIDs: activeUpstreamIDs) : SourceBrowseState()
                    let accent = source.design?.usableAccentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
                    let activeLang = app.sourceLanguage(for: source, activeUpstreamIDs: activeUpstreamIDs)
                    let langTint = Color(hex: activeLang.tintHex)
                    let foldedQ = GenreSlugHelper.fold(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))

                    let segmented = HomeGenreMerger.segmentedOptions(
                        app: app,
                        source: source,
                        activeUpstreamIDs: activeUpstreamIDs,
                        includeNSFW: includeNSFW,
                        extraSelectedGenres: initialSelectedGenres
                    )
                    let allGenres = segmented.all
                    let matchesQuery: (HomeGenreOption) -> Bool = { opt in
                        guard !foldedQ.isEmpty else { return true }
                        return GenreSlugHelper.fold(opt.genre.name).contains(foldedQ)
                            || GenreSlugHelper.fold(opt.genre.slug).contains(foldedQ)
                    }
                    let filteredCountries = segmented.countries
                        .filter(matchesQuery)
                        .sorted { ($0.count ?? 0) > ($1.count ?? 0) }
                    let filteredFormats = segmented.formats
                        .filter(matchesQuery)
                        .sorted { ($0.count ?? 0) > ($1.count ?? 0) }
                    let filteredPureGenres = segmented.genres
                        .filter(matchesQuery)
                        .sorted { ($0.count ?? 0) > ($1.count ?? 0) }
                    let totalVisible = filteredCountries.count + filteredFormats.count + filteredPureGenres.count

                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // Source & language context strip
                            HStack(spacing: 10) {
                                Text(activeLang.flag)
                                    .font(.title3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(source.name)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text("Ngôn ngữ: \(activeLang.title) · \(filteredPureGenres.count) thể loại\(filteredCountries.isEmpty ? "" : " · \(filteredCountries.count) quốc gia")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Menu {
                                    let isAuto = app.sourceRuntimeByID[source.id.rawValue]?.preferredLanguage == nil
                                    Button {
                                        HapticTap.selection()
                                        app.setSourceLanguage(nil, for: source.id)
                                    } label: {
                                        Label("Tự nhận diện", systemImage: isAuto ? "checkmark" : "sparkles")
                                    }
                                    Divider()
                                    ForEach(SourceLanguage.allCases) { item in
                                        Button {
                                            HapticTap.selection()
                                            app.setSourceLanguage(item, for: source.id)
                                        } label: {
                                            Label("\(item.flag) \(item.title)", systemImage: (!isAuto && activeLang == item) ? "checkmark" : "globe")
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(activeLang.shortCode)
                                            .font(.caption.weight(.bold))
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                    .foregroundStyle(langTint)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(langTint.opacity(0.14), in: Capsule())
                                }
                            }
                            .padding(12)
                            .meineSurface(.card, cornerRadius: 16, border: app.theme.hairlineBorderColor)

                            if draftGenreKeys.count >= 2 {
                                Picker("Chế độ khớp bộ lọc", selection: $draftMatchAll) {
                                    Text("Đủ tất cả (VÀ)").tag(true)
                                    Text("Ít nhất 1 (HOẶC)").tag(false)
                                }
                                .pickerStyle(.segmented)
                            }

                            if browseState.isLoadingGenres && allGenres.isEmpty {
                                HStack(spacing: 10) {
                                    ProgressView().tint(accent)
                                    Text("Đang tải danh sách thể loại & quốc gia…")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 80)
                            } else if totalVisible == 0 {
                                Text(foldedQ.isEmpty ? "Chưa có thể loại cho lựa chọn hiện tại" : "Không tìm thấy kết quả khớp \"\(searchQuery)\"")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 80)
                            } else {
                                if !filteredCountries.isEmpty {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Label("Quốc gia / Khu vực", systemImage: "globe.asia.australia.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.secondary)
                                        LazyVGrid(columns: gridColumns, spacing: 10) {
                                            ForEach(filteredCountries) { opt in
                                                genreCardButton(opt: opt)
                                            }
                                        }
                                    }
                                }

                                if !filteredFormats.isEmpty {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Label("Định dạng & Trạng thái", systemImage: "sparkles.rectangle.stack")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.secondary)
                                        LazyVGrid(columns: gridColumns, spacing: 10) {
                                            ForEach(filteredFormats) { opt in
                                                genreCardButton(opt: opt)
                                            }
                                        }
                                    }
                                }

                                if !filteredPureGenres.isEmpty {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Label("Thể loại", systemImage: "square.grid.2x2.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.secondary)
                                        LazyVGrid(columns: gridColumns, spacing: 10) {
                                            ForEach(filteredPureGenres) { opt in
                                                genreCardButton(opt: opt)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 96)
                    }
                    .searchable(text: $searchQuery, placement: .navigationBarDrawer(displayMode: .always), prompt: "Tìm thể loại...")
                    .onAppear {
                        app.loadGenresIfNeeded(sourceID: source.id, upstreamIDs: activeUpstreamIDs)
                    }
                    .safeAreaInset(edge: .bottom) {
                        let chosenGenres = allGenres.filter { draftGenreKeys.contains($0.id) }.map(\.genre)
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Thể loại đang chọn")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(chosenGenres.isEmpty ? "Không lọc thể loại" : "\(chosenGenres.count) thể loại")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                HapticTap.light()
                                onApply(chosenGenres, draftMatchAll)
                                dismiss()
                            } label: {
                                Text("Áp dụng")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.contrastingInk(forHex: source.design?.usableAccentHex ?? "#4F46E5"))
                                    .padding(.horizontal, 22)
                                    .frame(minHeight: 44)
                                    .background(accent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .meineSurface(.floatingChrome, cornerRadius: 26, border: app.theme.hairlineBorderColor, minBackdropOpacity: 0.14)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                    }
                } else {
                    Text("Không tìm thấy nguồn")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Thể loại & Quốc gia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !draftGenreKeys.isEmpty {
                        Button("Xoá bộ lọc") {
                            HapticTap.selection()
                            draftGenreKeys.removeAll()
                            draftMatchAll = true
                        }
                    }
                }
            }
        }
        .meineSheetPresentation()
    }

    @ViewBuilder
    private func genreCardButton(opt: HomeGenreOption) -> some View {
        let picked = draftGenreKeys.contains(opt.id)
        let style = GenreVisualStyle.resolve(for: opt.genre.name)
        let cardTint = Color(hex: style.tintHex)
        Button {
            HapticTap.selection()
            if picked {
                draftGenreKeys.remove(opt.id)
            } else {
                draftGenreKeys.insert(opt.id)
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(picked ? Color.white.opacity(0.24) : cardTint.opacity(0.16))
                        .frame(width: 34, height: 34)
                    if let flag = style.emojiPrefix {
                        Text(flag)
                            .font(.system(size: 18))
                    } else {
                        Image(systemName: style.symbol)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(picked ? Color.white : cardTint)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(opt.genre.name)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(picked ? Color.white : .primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let c = opt.count, c > 0 {
                        Text("\(c) mục")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(picked ? Color.white.opacity(0.82) : .secondary)
                    }
                }
                Spacer(minLength: 0)
                if picked {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.white)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(
                picked
                    ? AnyShapeStyle(cardTint.compatGradient)
                    : AnyShapeStyle(cardTint.opacity(0.08)),
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        picked ? cardTint.opacity(0.92) : cardTint.opacity(0.24),
                        lineWidth: picked ? 1.2 : 0.8
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(style.emojiPrefix != nil ? "Quốc gia" : "Thể loại") \(opt.genre.name)")
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}
