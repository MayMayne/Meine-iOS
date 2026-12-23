#if canImport(AppIntents)
import AppIntents
#endif
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Widget Configuration Enums & Intents (iOS 15+ Enums, iOS 16/17+ AppIntents)

enum MeineDiscStyleOption: String {
    case cd = "cd"
    case vinyl = "vinyl"
    case fullBleed = "fullBleed"
}

enum MeineRetroStyleOption: String {
    case cassette = "cassette"
    case dap = "dap"
}

enum MeineCardStyleOption: String {
    case liquid = "liquid"
    case editorial = "editorial"
    case minimalBar = "minimalBar"
}

enum MeineLyricsThemeOption: String {
    case artwork = "artwork"
    case midnight = "midnight"
    case warmPaper = "warmPaper"
    case glass = "glass"
}

#if canImport(AppIntents)
@available(iOS 16.0, *)
extension MeineDiscStyleOption: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kiểu đĩa nhạc"
    static let caseDisplayRepresentations: [MeineDiscStyleOption: DisplayRepresentation] = [
        .cd: "Đĩa CD Ánh Kim",
        .vinyl: "Đĩa Than Vinyl",
        .fullBleed: "Bìa Album Tràn Viền"
    ]
}

@available(iOS 17.0, *)
struct MeineDiscWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tùy chỉnh Thẻ Đĩa Nhạc"
    static let description = IntentDescription("Kiểu đĩa CD, Vinyl hoặc bìa.")

    @Parameter(title: "Kiểu dáng", default: .cd)
    var style: MeineDiscStyleOption
}

@available(iOS 16.0, *)
extension MeineRetroStyleOption: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kiểu máy phát Retro"
    static let caseDisplayRepresentations: [MeineRetroStyleOption: DisplayRepresentation] = [
        .cassette: "Băng Cassette Cổ Điển",
        .dap: "Máy Nghe Nhạc DAP Hi-Fi"
    ]
}

@available(iOS 17.0, *)
struct MeineRetroWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tùy chỉnh Máy Phát Retro"
    static let description = IntentDescription("Chọn kiểu băng Cassette hoặc máy nghe nhạc DAP Hi-Fi.")

    @Parameter(title: "Kiểu dáng", default: .cassette)
    var style: MeineRetroStyleOption
}

@available(iOS 16.0, *)
extension MeineCardStyleOption: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kiểu thẻ thông tin"
    static let caseDisplayRepresentations: [MeineCardStyleOption: DisplayRepresentation] = [
        .liquid: "Thẻ Kính Đang Phát",
        .editorial: "Bìa Tạp Chí Editorial",
        .minimalBar: "Thanh Nhạc Tối Giản"
    ]
}

@available(iOS 17.0, *)
struct MeineCardWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tùy chỉnh Thẻ Thông Tin Nhạc"
    static let description = IntentDescription("Chọn phong cách hiển thị thẻ thông tin bài hát.")

    @Parameter(title: "Phong cách", default: .liquid)
    var style: MeineCardStyleOption
}

@available(iOS 16.0, *)
extension MeineLyricsThemeOption: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Màu nền lời bài hát"
    static let caseDisplayRepresentations: [MeineLyricsThemeOption: DisplayRepresentation] = [
        .artwork: "Tự động theo Bìa",
        .midnight: "Đêm Sâu",
        .warmPaper: "Giấy Kem Ấm",
        .glass: "Kính Đậm Sắc Nét"
    ]
}

@available(iOS 17.0, *)
struct MeineLyricsWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tùy chỉnh Lời Bài Hát Đồng Bộ"
    static let description = IntentDescription("Chọn màu nền và bố cục cho lời bài hát thời gian thực.")

    @Parameter(title: "Giao diện", default: .artwork)
    var theme: MeineLyricsThemeOption

    @Parameter(title: "Hiện bản dịch", default: true)
    var showTranslation: Bool
}
#endif

// MARK: - Lightweight Memory-Safe Timeline Entry (ZERO UIImage Stored Inside Entry!)

struct MeineMusicWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: MeineWidgetPlaybackSnapshot
    let discStyle: MeineDiscStyleOption
    let retroStyle: MeineRetroStyleOption
    let cardStyle: MeineCardStyleOption
    let lyricsTheme: MeineLyricsThemeOption
    let showTranslation: Bool
}

// MARK: - Timeline Providers

private func resolveWidgetSnapshot() -> MeineWidgetPlaybackSnapshot {
    if let loaded = MeineWidgetAppGroup.loadSnapshot() {
        return loaded
    }
    if MeineWidgetAppGroup.activeAppGroupID == nil {
        var diag = MeineWidgetPlaybackSnapshot.placeholder
        diag.title = "Chưa đồng bộ App Group"
        diag.artist = "Bật App Group khi ký IPA (ESign / SideStore)"
        diag.currentLyricLine = "Mở Meine để đồng bộ"
        return diag
    }
    return .placeholder
}

private struct MeineStaticMusicProvider: TimelineProvider {
    var scheduleLyrics: Bool = false

    func placeholder(in context: Context) -> MeineMusicWidgetEntry {
        MeineMusicWidgetEntry(date: Date(), snapshot: .placeholder, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (MeineMusicWidgetEntry) -> Void) {
        let snap = resolveWidgetSnapshot()
        completion(MeineMusicWidgetEntry(date: Date(), snapshot: snap, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MeineMusicWidgetEntry>) -> Void) {
        let now = Date()
        let snap = resolveWidgetSnapshot()
        if scheduleLyrics {
            let dates = MeineWidgetPlaybackSnapshot.buildScheduledLyricDates(for: snap, from: now, maxEntries: 35, minSpacingSeconds: 1.5)
            let entries = dates.map { dt in
                MeineMusicWidgetEntry(date: dt, snapshot: snap, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
            }
            let nextRefresh = snap.isPlaying ? (dates.last?.addingTimeInterval(4) ?? now.addingTimeInterval(30)) : now.addingTimeInterval(20 * 60)
            completion(Timeline(entries: entries, policy: .after(nextRefresh)))
        } else {
            let entry = MeineMusicWidgetEntry(date: now, snapshot: snap, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
            let nextRefresh = snap.isPlaying ? now.addingTimeInterval(45) : now.addingTimeInterval(15 * 60)
            completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
        }
    }
}

#if canImport(AppIntents)
@available(iOS 17.0, *)
private struct MeineDiscProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MeineMusicWidgetEntry {
        MeineMusicWidgetEntry(date: Date(), snapshot: .placeholder, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
    }

    func snapshot(for configuration: MeineDiscWidgetConfigIntent, in context: Context) async -> MeineMusicWidgetEntry {
        let snap = resolveWidgetSnapshot()
        return MeineMusicWidgetEntry(date: Date(), snapshot: snap, discStyle: configuration.style, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
    }

    func timeline(for configuration: MeineDiscWidgetConfigIntent, in context: Context) async -> Timeline<MeineMusicWidgetEntry> {
        let now = Date()
        let snap = resolveWidgetSnapshot()
        let entry = MeineMusicWidgetEntry(date: now, snapshot: snap, discStyle: configuration.style, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
        let nextRefresh = snap.isPlaying ? now.addingTimeInterval(45) : now.addingTimeInterval(15 * 60)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

@available(iOS 17.0, *)
private struct MeineRetroProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MeineMusicWidgetEntry {
        MeineMusicWidgetEntry(date: Date(), snapshot: .placeholder, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
    }

    func snapshot(for configuration: MeineRetroWidgetConfigIntent, in context: Context) async -> MeineMusicWidgetEntry {
        let snap = resolveWidgetSnapshot()
        return MeineMusicWidgetEntry(date: Date(), snapshot: snap, discStyle: .cd, retroStyle: configuration.style, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
    }

    func timeline(for configuration: MeineRetroWidgetConfigIntent, in context: Context) async -> Timeline<MeineMusicWidgetEntry> {
        let now = Date()
        let snap = resolveWidgetSnapshot()
        let entry = MeineMusicWidgetEntry(date: now, snapshot: snap, discStyle: .cd, retroStyle: configuration.style, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
        let nextRefresh = snap.isPlaying ? now.addingTimeInterval(45) : now.addingTimeInterval(15 * 60)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

@available(iOS 17.0, *)
private struct MeineCardProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MeineMusicWidgetEntry {
        MeineMusicWidgetEntry(date: Date(), snapshot: .placeholder, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
    }

    func snapshot(for configuration: MeineCardWidgetConfigIntent, in context: Context) async -> MeineMusicWidgetEntry {
        let snap = resolveWidgetSnapshot()
        return MeineMusicWidgetEntry(date: Date(), snapshot: snap, discStyle: .cd, retroStyle: .cassette, cardStyle: configuration.style, lyricsTheme: .artwork, showTranslation: true)
    }

    func timeline(for configuration: MeineCardWidgetConfigIntent, in context: Context) async -> Timeline<MeineMusicWidgetEntry> {
        let now = Date()
        let snap = resolveWidgetSnapshot()
        let entry = MeineMusicWidgetEntry(date: now, snapshot: snap, discStyle: .cd, retroStyle: .cassette, cardStyle: configuration.style, lyricsTheme: .artwork, showTranslation: true)
        let nextRefresh = snap.isPlaying ? now.addingTimeInterval(45) : now.addingTimeInterval(15 * 60)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

@available(iOS 17.0, *)
private struct MeineLyricsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MeineMusicWidgetEntry {
        MeineMusicWidgetEntry(date: Date(), snapshot: .placeholder, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .artwork, showTranslation: true)
    }

    func snapshot(for configuration: MeineLyricsWidgetConfigIntent, in context: Context) async -> MeineMusicWidgetEntry {
        let snap = resolveWidgetSnapshot()
        return MeineMusicWidgetEntry(date: Date(), snapshot: snap, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: configuration.theme, showTranslation: configuration.showTranslation)
    }

    func timeline(for configuration: MeineLyricsWidgetConfigIntent, in context: Context) async -> Timeline<MeineMusicWidgetEntry> {
        let now = Date()
        let snap = resolveWidgetSnapshot()
        let dates = MeineWidgetPlaybackSnapshot.buildScheduledLyricDates(for: snap, from: now, maxEntries: 35, minSpacingSeconds: 1.5)
        let entries = dates.map { dt in
            MeineMusicWidgetEntry(
                date: dt,
                snapshot: snap,
                discStyle: .cd,
                retroStyle: .cassette,
                cardStyle: .liquid,
                lyricsTheme: configuration.theme,
                showTranslation: configuration.showTranslation
            )
        }
        let nextRefresh = snap.isPlaying
            ? (dates.last?.addingTimeInterval(4) ?? now.addingTimeInterval(30))
            : now.addingTimeInterval(20 * 60)
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }
}
#endif

private struct MeineLockScreenProvider: TimelineProvider {
    func placeholder(in context: Context) -> MeineMusicWidgetEntry {
        MeineMusicWidgetEntry(date: Date(), snapshot: .placeholder, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .midnight, showTranslation: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (MeineMusicWidgetEntry) -> Void) {
        let snap = resolveWidgetSnapshot()
        completion(MeineMusicWidgetEntry(date: Date(), snapshot: snap, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .midnight, showTranslation: false))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MeineMusicWidgetEntry>) -> Void) {
        let now = Date()
        let snap = resolveWidgetSnapshot()
        let dates = MeineWidgetPlaybackSnapshot.buildScheduledLyricDates(for: snap, from: now, maxEntries: 20, minSpacingSeconds: 2.5)
        let entries = dates.map { dt in
            MeineMusicWidgetEntry(date: dt, snapshot: snap, discStyle: .cd, retroStyle: .cassette, cardStyle: .liquid, lyricsTheme: .midnight, showTranslation: false)
        }
        let nextRefresh = snap.isPlaying ? (dates.last?.addingTimeInterval(5) ?? now.addingTimeInterval(30)) : now.addingTimeInterval(20 * 60)
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }
}

// MARK: - Shared Widget UI Building Blocks

private extension Color {
    init(widgetHex: String, fallback: Color = Color(red: 0.39, green: 0.40, blue: 0.95)) {
        let cleaned = widgetHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&int) else {
            self = fallback
            return
        }
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
            self = Color(red: r, green: g, blue: b)
        } else {
            self = fallback
        }
    }
}

private let widgetOpenPlayerURL = URL(string: "meine://widget/open-player")!

/// Lazily reads downsampled `<= 240px` JPEG artwork directly from the shared App Group disk file or UserDefaults fallback.
private struct MeineWidgetArtworkView: View {
    var hasArtworkFile: Bool
    var accent: Color
    var secondary: Color
    var symbol: String = "music.note"

    var body: some View {
        if hasArtworkFile, let data = MeineWidgetAppGroup.loadArtworkData(), let uiImage = UIImage(data: data) {
            if #available(iOS 18.0, *) {
                Image(uiImage: uiImage)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
            } else {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            }
        } else {
            LinearGradient(
                colors: [accent.opacity(0.9), secondary.opacity(0.75)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay {
                Image(systemName: symbol)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.88))
            }
        }
    }
}

private struct MeineWidgetActionButton<Label: View>: View {
    let command: MeineWidgetCommand
    @ViewBuilder let label: () -> Label

    var body: some View {
        #if canImport(AppIntents)
        if #available(iOS 17.0, *) {
            switch command {
            case .previousTrack:
                Button(intent: MeinePreviousTrackIntent()) { label() }.buttonStyle(.plain)
            case .togglePlayPause:
                Button(intent: MeineTogglePlayPauseIntent()) { label() }.buttonStyle(.plain)
            case .nextTrack:
                Button(intent: MeineNextTrackIntent()) { label() }.buttonStyle(.plain)
            }
        } else {
            label()
        }
        #else
        label()
        #endif
    }
}

private extension View {
    @ViewBuilder
    func compatWidgetBackground<BG: View>(@ViewBuilder _ background: @escaping () -> BG) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget, content: background)
        } else {
            self.background(background())
        }
    }
}

private struct MeineWidgetTransportRow: View {
    var isPlaying: Bool
    var compact: Bool = false
    var tint: Color = .white

    var body: some View {
        HStack(spacing: compact ? 10 : 14) {
            MeineWidgetActionButton(command: .previousTrack) {
                Image(systemName: "backward.fill")
                    .font(.system(size: compact ? 13 : 15, weight: .bold))
                    .foregroundStyle(tint.opacity(0.9))
                    .frame(width: compact ? 28 : 32, height: compact ? 28 : 32)
                    .background(tint.opacity(0.14), in: Circle())
            }

            MeineWidgetActionButton(command: .togglePlayPause) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: compact ? 15 : 17, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: compact ? 34 : 38, height: compact ? 34 : 38)
                    .background(.white, in: Circle())
            }

            MeineWidgetActionButton(command: .nextTrack) {
                Image(systemName: "forward.fill")
                    .font(.system(size: compact ? 13 : 15, weight: .bold))
                    .foregroundStyle(tint.opacity(0.9))
                    .frame(width: compact ? 28 : 32, height: compact ? 28 : 32)
                    .background(tint.opacity(0.14), in: Circle())
            }
        }
    }
}

private struct MeineWidgetProgressStrip: View {
    var snapshot: MeineWidgetPlaybackSnapshot
    var date: Date
    var accent: Color
    var trackTint: Color = .white.opacity(0.24)

    var body: some View {
        if #available(iOS 16.0, *), snapshot.isPlaying && snapshot.durationSeconds > 1 {
            let elapsed = snapshot.estimatedElapsed(at: date)
            let start = date.addingTimeInterval(-elapsed)
            let end = start.addingTimeInterval(snapshot.durationSeconds)
            if end > start {
                ProgressView(timerInterval: start...end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(accent)
                .frame(height: 4)
            }
        } else {
            GeometryReader { geo in
                let frac = snapshot.progressFraction(at: date)
                ZStack(alignment: .leading) {
                    Capsule().fill(trackTint)
                    Capsule().fill(accent).frame(width: max(4, geo.size.width * frac))
                }
            }
            .frame(height: 4)
        }
    }
}

// MARK: - 1. Disc Player Widget (CD / Vinyl / Full-Bleed)

private struct MeineDiscWidgetView: View {
    var entry: MeineMusicWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.snapshot
        let accent = Color(widgetHex: snap.accentHex)
        let secondary = Color(widgetHex: snap.secondaryHex)

        Group {
            switch entry.discStyle {
            case .fullBleed:
                fullBleedLayout(snap: snap, accent: accent, secondary: secondary)
            case .vinyl:
                discLayout(snap: snap, accent: accent, secondary: secondary, isVinyl: true)
            case .cd:
                discLayout(snap: snap, accent: accent, secondary: secondary, isVinyl: false)
            }
        }
        .widgetURL(widgetOpenPlayerURL)
        .compatWidgetBackground {
            LinearGradient(
                colors: [accent.opacity(0.75), Color(red: 0.08, green: 0.09, blue: 0.14)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @ViewBuilder
    private func discLayout(snap: MeineWidgetPlaybackSnapshot, accent: Color, secondary: Color, isVinyl: Bool) -> some View {
        if family == .systemSmall {
            VStack(spacing: 8) {
                discVisual(snap: snap, accent: accent, secondary: secondary, isVinyl: isVinyl, diameter: 78)
                VStack(spacing: 1) {
                    Text(snap.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(snap.artist)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1)
                }
                MeineWidgetActionButton(command: .togglePlayPause) {
                    Image(systemName: snap.isPlaying ? "pause.fill" : "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 28, height: 28)
                        .background(.white, in: Circle())
                }
            }
            .padding(10)
        } else {
            HStack(spacing: 14) {
                discVisual(snap: snap, accent: accent, secondary: secondary, isVinyl: isVinyl, diameter: 112)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: isVinyl ? "opticaldisc" : "opticaldisc.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accent)
                        Text(isVinyl ? "MEINE VINYL" : "MEINE CD")
                            .font(.system(size: 9.5, weight: .heavy))
                            .tracking(1.1)
                            .foregroundStyle(.white.opacity(0.74))
                    }
                    Text(snap.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(snap.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    MeineWidgetProgressStrip(snapshot: snap, date: entry.date, accent: .white)
                    MeineWidgetTransportRow(isPlaying: snap.isPlaying, compact: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
        }
    }

    private func discVisual(snap: MeineWidgetPlaybackSnapshot, accent: Color, secondary: Color, isVinyl: Bool, diameter: CGFloat) -> some View {
        ZStack {
            if isVinyl {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [Color(white: 0.08), Color(white: 0.22), Color(white: 0.06), Color(white: 0.20), Color(white: 0.08)],
                            center: .center
                        )
                    )
                Circle().strokeBorder(.white.opacity(0.10), lineWidth: 1).padding(6)
                Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1).padding(13)
                Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1).padding(20)
                MeineWidgetArtworkView(hasArtworkFile: snap.hasArtworkFile, accent: accent, secondary: secondary)
                    .frame(width: diameter * 0.46, height: diameter * 0.46)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            } else {
                MeineWidgetArtworkView(hasArtworkFile: snap.hasArtworkFile, accent: accent, secondary: secondary)
                    .clipShape(Circle())
                    .overlay(
                        AngularGradient(
                            colors: [.white.opacity(0.32), .clear, .cyan.opacity(0.22), .clear, .pink.opacity(0.22), .clear, .white.opacity(0.28)],
                            center: .center
                        )
                        .clipShape(Circle())
                    )
                    .overlay(Circle().strokeBorder(.white.opacity(0.42), lineWidth: 1.5))
            }
            Circle()
                .fill(Color.black.opacity(0.85))
                .frame(width: diameter * 0.16, height: diameter * 0.16)
                .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
    }

    private func fullBleedLayout(snap: MeineWidgetPlaybackSnapshot, accent: Color, secondary: Color) -> some View {
        ZStack(alignment: .bottomLeading) {
            MeineWidgetArtworkView(hasArtworkFile: snap.hasArtworkFile, accent: accent, secondary: secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(snap.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(snap.artist)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1)
                MeineWidgetTransportRow(isPlaying: snap.isPlaying, compact: true)
            }
            .padding(12)
        }
    }
}

// MARK: - 2. Retro Deck Widget (Cassette / Hi-Fi DAP)

private struct MeineRetroDeckWidgetView: View {
    var entry: MeineMusicWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.snapshot
        let accent = Color(widgetHex: snap.accentHex)
        let secondary = Color(widgetHex: snap.secondaryHex)

        Group {
            if entry.retroStyle == .cassette {
                cassetteView(snap: snap, accent: accent, secondary: secondary)
            } else {
                dapView(snap: snap, accent: accent, secondary: secondary)
            }
        }
        .widgetURL(widgetOpenPlayerURL)
        .compatWidgetBackground {
            if entry.retroStyle == .cassette {
                LinearGradient(
                    colors: [Color(red: 0.13, green: 0.12, blue: 0.14), Color(red: 0.07, green: 0.07, blue: 0.09)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [Color(red: 0.17, green: 0.18, blue: 0.21), Color(red: 0.10, green: 0.11, blue: 0.13)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private func cassetteView(snap: MeineWidgetPlaybackSnapshot, accent: Color, secondary: Color) -> some View {
        VStack(spacing: 8) {
            // Top Cassette Sticker Label
            HStack(spacing: 8) {
                Text("SIDE A · 90")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(.black.opacity(0.75))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(accent, in: Capsule())
                Text(snap.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 0.12, green: 0.11, blue: 0.10))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(red: 0.95, green: 0.92, blue: 0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Dual Cassette Spool Window
            HStack(spacing: family == .systemSmall ? 12 : 24) {
                cassetteReel(accent: accent)
                if family != .systemSmall {
                    VStack(spacing: 2) {
                        Text(snap.artist)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                        MeineWidgetProgressStrip(snapshot: snap, date: entry.date, accent: accent)
                    }
                    .frame(maxWidth: .infinity)
                }
                cassetteReel(accent: secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))

            MeineWidgetTransportRow(isPlaying: snap.isPlaying, compact: true)
        }
        .padding(12)
    }

    private func cassetteReel(accent: Color) -> some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 28, height: 28)
            Circle()
                .strokeBorder(accent.opacity(0.85), style: StrokeStyle(lineWidth: 2.5, dash: [4, 3]))
                .frame(width: 22, height: 22)
            Circle()
                .fill(.black)
                .frame(width: 9, height: 9)
        }
    }

    private func dapView(snap: MeineWidgetPlaybackSnapshot, accent: Color, secondary: Color) -> some View {
        HStack(spacing: 12) {
            // Mini OLED Display
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    MeineWidgetArtworkView(hasArtworkFile: snap.hasArtworkFile, accent: accent, secondary: secondary)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("HI-RES AUDIO")
                            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                            .foregroundStyle(accent)
                        Text(snap.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(snap.artist)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                }
                MeineWidgetProgressStrip(snapshot: snap, date: entry.date, accent: accent)
                if family != .systemSmall {
                    let line = snap.lyricPair(at: entry.date).current
                    if !line.isEmpty {
                        Text(line)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1))

            if family != .systemSmall {
                // Click-Wheel / Tactile DAP Deck Controls
                VStack(spacing: 8) {
                    MeineWidgetActionButton(command: .previousTrack) {
                        Image(systemName: "backward.end.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 28)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }

                    MeineWidgetActionButton(command: .togglePlayPause) {
                        Image(systemName: snap.isPlaying ? "pause.fill" : "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(width: 38, height: 38)
                            .background(accent, in: Circle())
                    }

                    MeineWidgetActionButton(command: .nextTrack) {
                        Image(systemName: "forward.end.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 28)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(12)
    }
}

// MARK: - 3. Now Playing Info Card Widget (Liquid / Editorial / Minimal Bar)

private struct MeineNowPlayingCardWidgetView: View {
    var entry: MeineMusicWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.snapshot
        let accent = Color(widgetHex: snap.accentHex)
        let secondary = Color(widgetHex: snap.secondaryHex)
        let lyric = snap.lyricPair(at: entry.date)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                MeineWidgetArtworkView(hasArtworkFile: snap.hasArtworkFile, accent: accent, secondary: secondary)
                    .frame(width: family == .systemSmall ? 52 : 66, height: family == .systemSmall ? 52 : 66)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.28), lineWidth: 1))

                VStack(alignment: .leading, spacing: 3) {
                    Text(snap.sourceName.isEmpty ? "MEINE MUSIC" : snap.sourceName.uppercased())
                        .font(.system(size: 9.5, weight: .heavy))
                        .tracking(0.9)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                    Text(snap.title)
                        .font(entry.cardStyle == .editorial ? Font.system(.headline, design: .serif).weight(.bold) : Font.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(family == .systemSmall ? 2 : 1)
                    Text(snap.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            if family == .systemLarge, !lyric.current.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lyric.current)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                    if !lyric.translation.isEmpty {
                        Text(lyric.translation)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(2)
                    }
                    if !lyric.next.isEmpty {
                        Text(lyric.next)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, 6)
            }

            Spacer(minLength: 0)

            MeineWidgetProgressStrip(snapshot: snap, date: entry.date, accent: .white)

            HStack {
                if family != .systemSmall {
                    Text(snap.isPlaying ? "Đang phát" : "Tạm dừng")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.72))
                    Spacer()
                }
                MeineWidgetTransportRow(isPlaying: snap.isPlaying, compact: family == .systemSmall)
                if family == .systemSmall { Spacer(minLength: 0) }
            }
        }
        .padding(14)
        .widgetURL(widgetOpenPlayerURL)
        .compatWidgetBackground {
            switch entry.cardStyle {
            case .liquid:
                LinearGradient(
                    colors: [accent.opacity(0.88), secondary.opacity(0.68), Color(red: 0.08, green: 0.09, blue: 0.14)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .editorial:
                LinearGradient(
                    colors: [Color(red: 0.13, green: 0.11, blue: 0.12), Color(red: 0.05, green: 0.05, blue: 0.06)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .minimalBar:
                Color(red: 0.09, green: 0.10, blue: 0.13)
            }
        }
    }
}

// MARK: - 4. Time-Synced Lyrics Widget (Pre-Scheduled Live Lines + Bilingual Translation)

private struct MeineSyncedLyricsWidgetView: View {
    var entry: MeineMusicWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.snapshot
        let accent = Color(widgetHex: snap.accentHex)
        let secondary = Color(widgetHex: snap.secondaryHex)
        let pair = snap.lyricPair(at: entry.date)
        let isWarmPaper = (entry.lyricsTheme == .warmPaper)
        let primaryInk: Color = isWarmPaper ? Color(red: 0.13, green: 0.11, blue: 0.09) : .white
        let secondaryInk: Color = isWarmPaper ? Color(red: 0.36, green: 0.31, blue: 0.26) : .white.opacity(0.62)

        VStack(alignment: .leading, spacing: 8) {
            // Header: Mini Artwork + Track Title + Interactive Play/Pause
            HStack(spacing: 8) {
                MeineWidgetArtworkView(hasArtworkFile: snap.hasArtworkFile, accent: accent, secondary: secondary)
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(snap.title)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    Text(snap.artist)
                        .font(.system(size: 10))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                MeineWidgetActionButton(command: .togglePlayPause) {
                    Image(systemName: snap.isPlaying ? "pause.fill" : "play.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(isWarmPaper ? .white : .black)
                        .frame(width: 26, height: 26)
                        .background(primaryInk, in: Circle())
                }
            }

            Spacer(minLength: 2)

            // Active Time-Synced Lyric Line + Bilingual Translation + Next Line Preview
            VStack(alignment: .leading, spacing: 4) {
                Text(pair.current.isEmpty ? "Chưa có lời đồng bộ cho bài hát này" : pair.current)
                    .font(family == .systemLarge ? .title2.weight(.bold) : (family == .systemMedium ? .headline.weight(.bold) : .subheadline.weight(.bold)))
                    .foregroundStyle(primaryInk)
                    .lineLimit(family == .systemLarge ? 4 : 3)
                    .minimumScaleFactor(0.84)

                if entry.showTranslation && !pair.translation.isEmpty {
                    Text(pair.translation)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isWarmPaper ? accent : .white.opacity(0.84))
                        .lineLimit(2)
                }

                if family != .systemSmall && !pair.next.isEmpty {
                    Text(pair.next)
                        .font(family == .systemLarge ? .subheadline.weight(.semibold) : .caption.weight(.medium))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: 2)

            if family != .systemSmall {
                HStack(spacing: 10) {
                    MeineWidgetProgressStrip(
                        snapshot: snap,
                        date: entry.date,
                        accent: isWarmPaper ? accent : .white,
                        trackTint: primaryInk.opacity(0.20)
                    )
                    MeineWidgetActionButton(command: .nextTrack) {
                        Image(systemName: "forward.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(primaryInk.opacity(0.85))
                    }
                }
            }
        }
        .padding(14)
        .widgetURL(widgetOpenPlayerURL)
        .compatWidgetBackground {
            switch entry.lyricsTheme {
            case .artwork:
                LinearGradient(
                    colors: [accent.opacity(0.92), secondary.opacity(0.74), Color(red: 0.08, green: 0.09, blue: 0.14)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .midnight:
                LinearGradient(
                    colors: [Color(red: 0.08, green: 0.10, blue: 0.17), Color(red: 0.03, green: 0.04, blue: 0.07)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .warmPaper:
                LinearGradient(
                    colors: [Color(red: 0.96, green: 0.93, blue: 0.87), Color(red: 0.91, green: 0.86, blue: 0.78)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .glass:
                LinearGradient(
                    colors: [Color(red: 0.14, green: 0.17, blue: 0.24), Color(red: 0.09, green: 0.11, blue: 0.16)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }
}

// MARK: - 5. Lock Screen Accessory Widget

private struct MeineLockScreenWidgetView: View {
    var entry: MeineMusicWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.snapshot
        let pair = snap.lyricPair(at: entry.date)

        Group {
            if #available(iOS 16.0, *), family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: snap.isPlaying ? "waveform" : "music.note")
                        .font(.title3.weight(.bold))
                }
            } else if #available(iOS 16.0, *), family == .accessoryInline {
                Label(pair.current.isEmpty ? snap.title : pair.current, systemImage: "music.note")
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: snap.isPlaying ? "waveform" : "music.note")
                            .font(.caption2.weight(.bold))
                        Text(snap.title)
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                    }
                    Text(pair.current.isEmpty ? snap.artist : pair.current)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .widgetURL(widgetOpenPlayerURL)
        .compatWidgetBackground { Color.clear }
    }
}

// MARK: - Widget Declarations & @main WidgetBundle (iOS 15+ Static + iOS 17+ Interactive AppIntent)

#if canImport(AppIntents)
@available(iOS 17.0, *)
struct MeineDiscPlayerWidget: Widget {
    let kind: String = "MeineDiscPlayerWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: MeineDiscWidgetConfigIntent.self, provider: MeineDiscProvider()) { entry in
            MeineDiscWidgetView(entry: entry)
        }
        .configurationDisplayName("Đĩa Nhạc CD & Vinyl")
        .description("Đĩa CD, Vinyl hoặc bìa album.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct MeineRetroDeckWidget: Widget {
    let kind: String = "MeineRetroDeckWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: MeineRetroWidgetConfigIntent.self, provider: MeineRetroProvider()) { entry in
            MeineRetroDeckWidgetView(entry: entry)
        }
        .configurationDisplayName("Cassette & Máy DAP Retro")
        .description("Cassette hoặc máy DAP.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct MeineNowPlayingCardWidget: Widget {
    let kind: String = "MeineNowPlayingCardWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: MeineCardWidgetConfigIntent.self, provider: MeineCardProvider()) { entry in
            MeineNowPlayingCardWidgetView(entry: entry)
        }
        .configurationDisplayName("Thẻ Thông Tin Đang Phát")
        .description("Bìa nhạc, tiến độ và điều khiển.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct MeineSyncedLyricsWidget: Widget {
    let kind: String = "MeineSyncedLyricsWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: MeineLyricsWidgetConfigIntent.self, provider: MeineLyricsProvider()) { entry in
            MeineSyncedLyricsWidgetView(entry: entry)
        }
        .configurationDisplayName("Lời Bài Hát Đồng Bộ (Lyrics)")
        .description("Lời bài hát đồng bộ.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
#endif

struct MeineDiscPlayerLegacyWidget: Widget {
    let kind: String = "MeineDiscPlayerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MeineStaticMusicProvider()) { entry in
            MeineDiscWidgetView(entry: entry)
        }
        .configurationDisplayName("Đĩa Nhạc CD & Vinyl")
        .description("Đĩa CD, Vinyl hoặc bìa album.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MeineRetroDeckLegacyWidget: Widget {
    let kind: String = "MeineRetroDeckWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MeineStaticMusicProvider()) { entry in
            MeineRetroDeckWidgetView(entry: entry)
        }
        .configurationDisplayName("Cassette & Máy DAP Retro")
        .description("Cassette hoặc máy DAP.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MeineNowPlayingCardLegacyWidget: Widget {
    let kind: String = "MeineNowPlayingCardWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MeineStaticMusicProvider()) { entry in
            MeineNowPlayingCardWidgetView(entry: entry)
        }
        .configurationDisplayName("Thẻ Thông Tin Đang Phát")
        .description("Bìa nhạc, tiến độ và điều khiển.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct MeineSyncedLyricsLegacyWidget: Widget {
    let kind: String = "MeineSyncedLyricsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MeineStaticMusicProvider(scheduleLyrics: true)) { entry in
            MeineSyncedLyricsWidgetView(entry: entry)
        }
        .configurationDisplayName("Lời Bài Hát Đồng Bộ (Lyrics)")
        .description("Lời bài hát đồng bộ.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct MeineLockScreenMusicWidget: Widget {
    let kind: String = "MeineLockScreenMusicWidget"

    private var families: [WidgetFamily] {
        if #available(iOS 16.0, *) {
            return [.accessoryRectangular, .accessoryCircular, .accessoryInline]
        }
        return [.systemSmall]
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MeineLockScreenProvider()) { entry in
            MeineLockScreenWidgetView(entry: entry)
        }
        .configurationDisplayName("Nhạc & Lời Màn Hình Khoá")
        .description("Xem nhanh tên bài hát và dòng lời đang phát ngay trên Màn hình khoá.")
        .supportedFamilies(families)
    }
}

@main
struct MeineWidgetBundleEntry {
    static func main() {
        #if canImport(AppIntents)
        if #available(iOS 17.0, *) {
            MeineWidgetBundle17.main()
            return
        }
        #endif
        MeineWidgetBundle15.main()
    }
}

#if canImport(AppIntents)
@available(iOS 17.0, *)
struct MeineWidgetBundle17: WidgetBundle {
    var body: some Widget {
        MeineDiscPlayerWidget()
        MeineRetroDeckWidget()
        MeineNowPlayingCardWidget()
        MeineSyncedLyricsWidget()
        MeineLockScreenMusicWidget()
    }
}
#endif

struct MeineWidgetBundle15: WidgetBundle {
    var body: some Widget {
        MeineDiscPlayerLegacyWidget()
        MeineRetroDeckLegacyWidget()
        MeineNowPlayingCardLegacyWidget()
        MeineSyncedLyricsLegacyWidget()
        MeineLockScreenMusicWidget()
    }
}
