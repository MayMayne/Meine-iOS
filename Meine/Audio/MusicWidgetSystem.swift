import AVKit
import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - Fault-Tolerant Customizable Music Widget Models

enum MusicWidgetFamily: String, Codable, CaseIterable, Identifiable, Sendable {
    case musicCard
    case timeSyncedLyrics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .musicCard: return "Thẻ nhạc"
        case .timeSyncedLyrics: return "Lời đồng bộ"
        }
    }

    var symbol: String {
        switch self {
        case .musicCard: return "opticaldisc.fill"
        case .timeSyncedLyrics: return "text.quote"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MusicWidgetFamily(rawValue: raw) ?? .musicCard
    }
}

enum MusicWidgetStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    // Family 1 — Thẻ nhạc (Music Cards & Physical Objects)
    case cdCrystal
    case vinylDisc
    case cassette
    case infoCard
    case retroDAP
    case compactBar

    // Family 2 — Lời bài hát đồng bộ thời gian thực (Time-Synced Lyrics)
    case lyricKaraoke
    case lyricThreeLine
    case lyricSpotlight
    case lyricBilingual
    case lyricArtSplit

    var id: String { rawValue }

    var family: MusicWidgetFamily {
        switch self {
        case .cdCrystal, .vinylDisc, .cassette, .infoCard, .retroDAP, .compactBar:
            return .musicCard
        case .lyricKaraoke, .lyricThreeLine, .lyricSpotlight, .lyricBilingual, .lyricArtSplit:
            return .timeSyncedLyrics
        }
    }

    static func styles(for family: MusicWidgetFamily) -> [MusicWidgetStyle] {
        allCases.filter { $0.family == family }
    }

    var title: String {
        switch self {
        case .cdCrystal: return "Đĩa CD"
        case .vinylDisc: return "Đĩa than"
        case .cassette: return "Cassette"
        case .infoCard: return "Thẻ nhạc"
        case .retroDAP: return "Máy DAP"
        case .compactBar: return "Sóng âm"
        case .lyricKaraoke: return "Karaoke"
        case .lyricThreeLine: return "3 dòng"
        case .lyricSpotlight: return "Tiêu điểm"
        case .lyricBilingual: return "Song ngữ"
        case .lyricArtSplit: return "Bìa & Lời"
        }
    }

    var subtitle: String {
        switch self {
        case .cdCrystal: return "Đĩa CD pha lê xoay ánh cầu vồng"
        case .vinylDisc: return "Đĩa than cổ điển cùng cần kim đọc"
        case .cassette: return "Băng Cassette 2 cuộn quay theo tiến độ"
        case .infoCard: return "Thẻ thông tin bìa album & nút điều khiển"
        case .retroDAP: return "Máy nghe nhạc kim loại có vòng xoay"
        case .compactBar: return "Thẻ gọn kèm cột sóng âm chuyển động"
        case .lyricKaraoke: return "Quét sáng từng chữ theo nhạc (TTML/KRC/QRC)"
        case .lyricThreeLine: return "3 dòng lời đồng bộ: trước · hiện tại · sau"
        case .lyricSpotlight: return "1 dòng tiêu điểm cỡ lớn cực rõ nét"
        case .lyricBilingual: return "Lời gốc đồng bộ kèm dòng dịch phía dưới"
        case .lyricArtSplit: return "Ảnh bìa nhỏ bên trái, lời chạy bên phải"
        }
    }

    var symbol: String {
        switch self {
        case .cdCrystal: return "opticaldisc"
        case .vinylDisc: return "opticaldisc.fill"
        case .cassette: return "recordingtape"
        case .infoCard: return "rectangle.inset.filled.and.person.filled"
        case .retroDAP: return "ipod"
        case .compactBar: return "waveform"
        case .lyricKaraoke: return "sparkles.rectangle.stack"
        case .lyricThreeLine: return "text.alignleft"
        case .lyricSpotlight: return "text.quote"
        case .lyricBilingual: return "character.book.closed"
        case .lyricArtSplit: return "rectangle.split.2x1"
        }
    }

    /// Adaptive supported sizes so landscape physical decks & split layouts never crush touch targets on 375pt iPhones.
    var supportedSizes: [MusicWidgetSize] {
        switch self {
        case .cassette, .retroDAP, .compactBar, .lyricArtSplit:
            return [.medium, .large]
        case .cdCrystal, .vinylDisc, .infoCard, .lyricKaraoke, .lyricThreeLine, .lyricSpotlight, .lyricBilingual:
            return [.small, .medium, .large]
        }
    }

    var defaultSize: MusicWidgetSize {
        switch self {
        case .cassette, .retroDAP, .compactBar, .lyricArtSplit:
            return .medium
        case .cdCrystal, .vinylDisc, .infoCard, .lyricKaraoke, .lyricThreeLine, .lyricSpotlight, .lyricBilingual:
            return .small
        }
    }

    var supportsSpinAnimation: Bool {
        switch self {
        case .cdCrystal, .vinylDisc, .cassette: return true
        default: return false
        }
    }

    var requiresArtwork: Bool {
        self == .lyricArtSplit
    }

    var requiresTranslation: Bool {
        self == .lyricBilingual
    }

    /// Ideal PiP canvas pixel dimensions matching the widget's geometry.
    var pipRenderSize: CGSize {
        switch self {
        case .cdCrystal, .vinylDisc:
            return CGSize(width: 480, height: 480)
        case .cassette, .retroDAP, .infoCard, .lyricArtSplit:
            return CGSize(width: 640, height: 360)
        case .compactBar, .lyricSpotlight:
            return CGSize(width: 640, height: 290)
        case .lyricKaraoke, .lyricThreeLine, .lyricBilingual:
            return CGSize(width: 640, height: 300)
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MusicWidgetStyle(rawValue: raw) ?? .cdCrystal
    }
}

enum MusicWidgetSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Nhỏ"
        case .medium: return "Vừa"
        case .large: return "Lớn"
        }
    }

    var cardHeight: CGFloat {
        switch self {
        case .small: return 168
        case .medium: return 164
        case .large: return 248
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MusicWidgetSize(rawValue: raw) ?? .small
    }
}

enum MusicWidgetSurface: String, Codable, CaseIterable, Identifiable, Sendable {
    case followApp
    case liquidGlass
    case washiPaper
    case smokedAcrylic
    case oledDark
    case albumTinted
    case customColor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .followApp: return "Theo app"
        case .liquidGlass: return "Kính lỏng"
        case .washiPaper: return "Giấy Washi"
        case .smokedAcrylic: return "Acrylic khói"
        case .oledDark: return "Đen OLED"
        case .albumTinted: return "Theo bìa"
        case .customColor: return "Tự chọn"
        }
    }

    var previewHex: String {
        switch self {
        case .followApp: return "#4F46E5"
        case .liquidGlass: return "#7DD3FC"
        case .washiPaper: return "#F5F0E4"
        case .smokedAcrylic: return "#1E2532"
        case .oledDark: return "#080A0F"
        case .albumTinted: return "#C084FC"
        case .customColor: return "#F59E0B"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MusicWidgetSurface(rawValue: raw) ?? .followApp
    }
}

enum MusicWidgetAccentMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case albumAuto
    case appAccent
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .albumAuto: return "Theo bìa"
        case .appAccent: return "Theo app"
        case .custom: return "Tự chọn"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MusicWidgetAccentMode(rawValue: raw) ?? .albumAuto
    }
}

enum MusicWidgetFontStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case followApp
    case system
    case rounded
    case serif
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .followApp: return "Theo app"
        case .system: return "Hệ thống"
        case .rounded: return "Tròn"
        case .serif: return "Có chân"
        case .mono: return "Đơn cách"
        }
    }

    func resolvedDesign(appDesign: Font.Design) -> Font.Design {
        switch self {
        case .followApp: return appDesign
        case .system: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }

    func uiFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        let design: UIFontDescriptor.SystemDesign? = {
            switch self {
            case .followApp, .system: return nil
            case .rounded: return .rounded
            case .serif: return .serif
            case .mono: return .monospaced
            }
        }()
        if let design, let desc = base.fontDescriptor.withDesign(design) {
            return UIFont(descriptor: desc, size: size)
        }
        return base
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MusicWidgetFontStyle(rawValue: raw) ?? .followApp
    }
}

struct MusicWidgetConfig: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var family: MusicWidgetFamily
    var style: MusicWidgetStyle
    var size: MusicWidgetSize
    var surface: MusicWidgetSurface
    var customTintHex: String
    var accentMode: MusicWidgetAccentMode
    var customAccentHex: String
    var cornerRadius: Double
    var fontStyle: MusicWidgetFontStyle
    var showArtwork: Bool
    var showControls: Bool
    var showProgress: Bool
    var showQualityBadge: Bool
    var showTranslation: Bool
    var animateSpin: Bool
    var lyricFontScale: Double

    init(
        id: String = UUID().uuidString,
        family: MusicWidgetFamily = .musicCard,
        style: MusicWidgetStyle = .cdCrystal,
        size: MusicWidgetSize? = nil,
        surface: MusicWidgetSurface = .followApp,
        customTintHex: String = "#1D2436",
        accentMode: MusicWidgetAccentMode = .albumAuto,
        customAccentHex: String = "#38BDF8",
        cornerRadius: Double = 22,
        fontStyle: MusicWidgetFontStyle = .followApp,
        showArtwork: Bool = true,
        showControls: Bool = true,
        showProgress: Bool = true,
        showQualityBadge: Bool = true,
        showTranslation: Bool = true,
        animateSpin: Bool = true,
        lyricFontScale: Double = 1.0
    ) {
        self.id = id
        self.family = style.family
        self.style = style
        let requestedSize = size ?? style.defaultSize
        self.size = style.supportedSizes.contains(requestedSize) ? requestedSize : style.defaultSize
        self.surface = surface
        self.customTintHex = customTintHex
        self.accentMode = accentMode
        self.customAccentHex = customAccentHex
        self.cornerRadius = min(max(cornerRadius, 12), 32)
        self.fontStyle = fontStyle
        self.showArtwork = style.requiresArtwork ? true : showArtwork
        self.showControls = showControls
        self.showProgress = showProgress
        self.showQualityBadge = showQualityBadge
        self.showTranslation = style.requiresTranslation ? true : showTranslation
        self.animateSpin = animateSpin
        self.lyricFontScale = min(max(lyricFontScale, 0.85), 1.35)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        let style = try c.decodeIfPresent(MusicWidgetStyle.self, forKey: .style) ?? .cdCrystal
        let family = try c.decodeIfPresent(MusicWidgetFamily.self, forKey: .family) ?? style.family
        let size = try c.decodeIfPresent(MusicWidgetSize.self, forKey: .size) ?? style.defaultSize
        let surface = try c.decodeIfPresent(MusicWidgetSurface.self, forKey: .surface) ?? .followApp
        let customTintHex = try c.decodeIfPresent(String.self, forKey: .customTintHex) ?? "#1D2436"
        let accentMode = try c.decodeIfPresent(MusicWidgetAccentMode.self, forKey: .accentMode) ?? .albumAuto
        let customAccentHex = try c.decodeIfPresent(String.self, forKey: .customAccentHex) ?? "#38BDF8"
        let cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 22
        let fontStyle = try c.decodeIfPresent(MusicWidgetFontStyle.self, forKey: .fontStyle) ?? .followApp
        let showArtwork = try c.decodeIfPresent(Bool.self, forKey: .showArtwork) ?? true
        let showControls = try c.decodeIfPresent(Bool.self, forKey: .showControls) ?? true
        let showProgress = try c.decodeIfPresent(Bool.self, forKey: .showProgress) ?? true
        let showQualityBadge = try c.decodeIfPresent(Bool.self, forKey: .showQualityBadge) ?? true
        let showTranslation = try c.decodeIfPresent(Bool.self, forKey: .showTranslation) ?? true
        let animateSpin = try c.decodeIfPresent(Bool.self, forKey: .animateSpin) ?? true
        let lyricFontScale = try c.decodeIfPresent(Double.self, forKey: .lyricFontScale) ?? 1.0
        self.init(
            id: id,
            family: family,
            style: style,
            size: size,
            surface: surface,
            customTintHex: customTintHex,
            accentMode: accentMode,
            customAccentHex: customAccentHex,
            cornerRadius: cornerRadius,
            fontStyle: fontStyle,
            showArtwork: showArtwork,
            showControls: showControls,
            showProgress: showProgress,
            showQualityBadge: showQualityBadge,
            showTranslation: showTranslation,
            animateSpin: animateSpin,
            lyricFontScale: lyricFontScale
        )
    }

    static let defaultPair: [MusicWidgetConfig] = [
        MusicWidgetConfig(
            id: "meine.widget.default.cd",
            family: .musicCard,
            style: .cdCrystal,
            size: .small,
            surface: .albumTinted,
            accentMode: .albumAuto
        ),
        MusicWidgetConfig(
            id: "meine.widget.default.lyrics",
            family: .timeSyncedLyrics,
            style: .lyricKaraoke,
            size: .small,
            surface: .smokedAcrylic,
            accentMode: .albumAuto
        )
    ]

    static let defaultPiPLyrics = MusicWidgetConfig(
        id: "meine.widget.pip.lyrics",
        family: .timeSyncedLyrics,
        style: .lyricKaraoke,
        size: .medium,
        surface: .albumTinted,
        accentMode: .albumAuto
    )
}

// MARK: - Hoisted Persistent Active Lyrics & Track Metadata Session (Survives AudioPlayerView Dismiss!)

@MainActor
@Observable
final class ActiveLyricsSession {
    var trackID: String? = nil
    var title: String = ""
    var artist: String = ""
    var lines: [LyricLine] = []
    var syncMode: LyricSyncMode = .unsynced
    var format: LyricFormat = .lrc
    var aiTranslations: [Int: String] = [:]
    var showAITranslation: Bool = true
    var timeOffset: Double = 0
    var resolvedQuality: MeineMusicQuality? = nil
    var resolvedProvider: String? = nil
    var resolvedIsPreview: Bool = false
    var artworkPalette: [Color] = ArtworkColorExtractor.deterministicPalette(for: "meine")
    var artworkLuminance: Double = 0.22
    var isLoadingLyrics: Bool = false

    @ObservationIgnored private var backgroundHydrateTask: Task<Void, Never>?

    var isSynced: Bool {
        syncMode != .unsynced && !lines.isEmpty
    }

    func update(
        trackID: String,
        title: String,
        artist: String,
        lines: [LyricLine],
        syncMode: LyricSyncMode,
        format: LyricFormat,
        aiTranslations: [Int: String],
        showAITranslation: Bool,
        timeOffset: Double
    ) {
        self.trackID = trackID
        self.title = title
        self.artist = artist
        self.lines = lines
        self.syncMode = syncMode
        self.format = format
        self.aiTranslations = aiTranslations
        self.showAITranslation = showAITranslation
        self.timeOffset = timeOffset
        self.isLoadingLyrics = false
    }

    func updateVisuals(
        trackID: String,
        palette: [Color],
        luminance: Double
    ) {
        if self.trackID == nil || self.trackID == trackID {
            self.artworkPalette = palette.isEmpty ? ArtworkColorExtractor.deterministicPalette(for: trackID) : palette
            self.artworkLuminance = luminance
        }
    }

    func updateStreamMetadata(
        trackID: String,
        quality: MeineMusicQuality?,
        provider: String?,
        isPreview: Bool
    ) {
        if self.trackID == nil || self.trackID == trackID {
            self.resolvedQuality = quality
            self.resolvedProvider = provider
            self.resolvedIsPreview = isPreview
        }
    }

    func clearForNewTrack(_ track: CatalogItem) {
        backgroundHydrateTask?.cancel()
        trackID = track.id
        title = track.title
        artist = track.artist ?? track.subtitle
        lines = []
        syncMode = .unsynced
        format = .lrc
        aiTranslations = [:]
        resolvedQuality = nil
        resolvedProvider = nil
        resolvedIsPreview = false
        artworkPalette = ArtworkColorExtractor.deterministicPalette(for: track.title + (track.artist ?? ""))
        artworkLuminance = 0.22
        isLoadingLyrics = true
    }

    func reset() {
        backgroundHydrateTask?.cancel()
        trackID = nil
        title = ""
        artist = ""
        lines = []
        syncMode = .unsynced
        format = .lrc
        aiTranslations = [:]
        resolvedQuality = nil
        resolvedProvider = nil
        resolvedIsPreview = false
        isLoadingLyrics = false
    }

    func activeLineIndex(at playbackSeconds: Double) -> Int {
        guard isSynced else { return -1 }
        return LyricParser.activeLineIndex(in: lines, at: playbackSeconds + timeOffset)
    }

    func line(at index: Int) -> LyricLine? {
        guard index >= 0 && index < lines.count else { return nil }
        return lines[index]
    }

    func translation(for line: LyricLine) -> String? {
        guard showAITranslation else { return nil }
        if let ai = aiTranslations[line.id], !ai.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ai
        }
        if let embedded = line.translation, !embedded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return embedded
        }
        return nil
    }

    /// Lightweight background lyric + artwork hydration when a track starts or advances while `AudioPlayerView` is closed.
    func hydrateInBackground(
        track: CatalogItem,
        sourceID: SourceID,
        downloads: OfflineDownloadManager,
        installedMusicUpstreams: [UpstreamDescriptor],
        onArtworkLoaded: @escaping @MainActor (UIImage, [Color], Double) -> Void,
        onLyricsLoaded: (@MainActor () -> Void)? = nil
    ) {
        backgroundHydrateTask?.cancel()
        let expectedID = track.id
        clearForNewTrack(track)

        let offlineLyric = downloads.localLyricURL(sourceID: sourceID, itemID: expectedID)
        let offlineCover = downloads.localCoverURL(sourceID: sourceID, itemID: expectedID)?.absoluteString
        let coverRaw = offlineCover ?? track.coverURL
        let inlineLyrics = track.lyrics
        let inlineOption = track.lyricOptions.first(where: { !($0.inlineText?.isEmpty ?? true) })
        let titleText = track.title
        let artistText = track.artist
        let albumText = track.album ?? (track.subtitle.isEmpty ? nil : track.subtitle)
        let durVal = track.duration
        let trackURL = track.streamURL ?? track.detailURL

        backgroundHydrateTask = Task { [weak self] in
            // 1. Hydrate artwork + palette concurrently
            async let artworkWork: (UIImage, [Color], Double)? = Task.detached(priority: .utility) { () -> (UIImage, [Color], Double)? in
                if let customData = PlayerCustomArtStore.loadCoverData(for: expectedID),
                   let img = CoverImagePipeline.downsample(data: customData, maxPixelSize: 512) {
                    return (
                        img,
                        ArtworkColorExtractor.palette(from: img, fallbackSeed: titleText),
                        ArtworkColorExtractor.averageLuminance(of: img)
                    )
                }
                guard let coverRaw, let url = MediaLocator.url(for: coverRaw) else { return nil }
                let data: Data?
                if url.isFileURL {
                    data = try? Data(contentsOf: url)
                } else {
                    let cacheKey = "cover_\(StableHash.sha256Hex(of: coverRaw))"
                    if let cached = await LRUDiskCache.shared.get(key: cacheKey) {
                        data = cached
                    } else {
                        var req = URLRequest(url: url)
                        req.timeoutInterval = 10
                        CloudHTTPAuthRegistry.shared.apply(to: &req)
                        if let (d, resp) = try? await MeineNetwork.imageSession.data(for: req),
                           (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0), !d.isEmpty {
                            try? await LRUDiskCache.shared.put(key: cacheKey, data: d)
                            data = d
                        } else {
                            data = nil
                        }
                    }
                }
                guard let data, let img = CoverImagePipeline.downsample(data: data, maxPixelSize: 512) else { return nil }
                return (
                    img,
                    ArtworkColorExtractor.palette(from: img, fallbackSeed: titleText),
                    ArtworkColorExtractor.averageLuminance(of: img)
                )
            }.value

            // 2. Hydrate lyrics (offline file -> inline -> MeineMusicUpstreamEngine 2-stage word-synced waterfall)
            async let lyricWork: (lines: [LyricLine], mode: LyricSyncMode, format: LyricFormat)? = Task.detached(priority: .utility) {
                if let offlineLyric, let data = try? Data(contentsOf: offlineLyric.url), !data.isEmpty {
                    let ext = offlineLyric.ext.isEmpty ? offlineLyric.url.pathExtension.lowercased() : offlineLyric.ext.lowercased()
                    let parsed = LyricParser.parseData(data, filenameHint: "offline.\(ext)", formatHint: LyricFormat(rawValue: ext))
                    if !parsed.lines.isEmpty {
                        return (parsed.lines, parsed.syncMode, parsed.format)
                    }
                }
                if let inlineText = inlineOption?.inlineText ?? inlineLyrics,
                   !inlineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let hint = inlineOption.flatMap { LyricFormat(rawValue: $0.formatRaw) }
                    let parsed = LyricParser.parseWithMode(inlineText, formatHint: hint)
                    if parsed.syncMode == .wordSynced {
                        return (parsed.lines, parsed.syncMode, parsed.format)
                    }
                }
                let candidates = await MeineMusicUpstreamEngine.resolveTrackLyrics(
                    title: titleText,
                    artist: artistText,
                    album: albumText,
                    duration: durVal,
                    trackURL: trackURL,
                    installedUpstreams: installedMusicUpstreams
                )
                for cand in candidates {
                    let parsed = LyricParser.parseWithMode(cand.text, formatHint: LyricFormat(rawValue: cand.formatRaw))
                    if !parsed.lines.isEmpty {
                        return (parsed.lines, parsed.syncMode, parsed.format)
                    }
                }
                if let inlineText = inlineOption?.inlineText ?? inlineLyrics,
                   !inlineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let parsed = LyricParser.parseWithMode(inlineText)
                    if !parsed.lines.isEmpty {
                        return (parsed.lines, parsed.syncMode, parsed.format)
                    }
                }
                return nil
            }.value

            if let (art, pal, lum) = await artworkWork, !Task.isCancelled, self?.trackID == expectedID {
                self?.updateVisuals(trackID: expectedID, palette: pal, luminance: lum)
                onArtworkLoaded(art, pal, lum)
            }
            let lyricRes = await lyricWork
            guard !Task.isCancelled, let self, self.trackID == expectedID else { return }
            if let lyricRes, self.lines.isEmpty {
                self.lines = lyricRes.lines
                self.syncMode = lyricRes.mode
                self.format = lyricRes.format
            }
            self.isLoadingLyrics = false
            onLyricsLoaded?()
        }
    }
}

// MARK: - Deterministic WCAG >= 4.5:1 Surface Palette Resolver (App + Opaque PiP Safe)

struct MusicWidgetResolvedPalette: Sendable {
    var bgStart: UIColor
    var bgEnd: UIColor
    var primaryInk: UIColor
    var secondaryInk: UIColor
    var accent: UIColor
    var accentInk: UIColor
    var border: UIColor
    var isDarkSurface: Bool
    var textureKind: MaterialTextureKind?
    var textureAlpha: Double
    var useSystemScrollCard: Bool
    var useGlassPlate: Bool

    var bgStartColor: Color { Color(uiColor: bgStart) }
    var bgEndColor: Color { Color(uiColor: bgEnd) }
    var primaryInkColor: Color { Color(uiColor: primaryInk) }
    var secondaryInkColor: Color { Color(uiColor: secondaryInk) }
    var accentColor: Color { Color(uiColor: accent) }
    var accentInkColor: Color { Color(uiColor: accentInk) }
    var borderColor: Color { Color(uiColor: border) }

    @MainActor
    static func resolve(
        config: MusicWidgetConfig,
        theme: ThemeStore,
        colorScheme: ColorScheme,
        artworkPalette: [Color],
        artworkLuminance: Double,
        isPiPRender: Bool = false,
        reduceTransparency: Bool = false
    ) -> MusicWidgetResolvedPalette {
        let isDarkApp = (colorScheme == .dark)
        let traits = UITraitCollection(userInterfaceStyle: isDarkApp ? .dark : .light)
        let appAccentUI = UIColor(theme.filledAccentColor)
        let artC0 = artworkPalette.first.map { UIColor($0) } ?? UIColor(Color(hex: "#2B5876"))
        let artC1 = artworkPalette.dropFirst().first.map { UIColor($0) } ?? UIColor(Color(hex: "#4E4376"))

        let rawAccentUI: UIColor = {
            switch config.accentMode {
            case .albumAuto: return artC0
            case .appAccent: return appAccentUI
            case .custom: return UIColor(Color(hex: config.customAccentHex))
            }
        }()

        func rgbaOf(_ c: UIColor) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
            let resolved = c.resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
            if resolved.getRed(&r, green: &g, blue: &b, alpha: &a) {
                return (r, g, b, a)
            }
            var w: CGFloat = 0.5
            resolved.getWhite(&w, alpha: &a)
            return (w, w, w, a)
        }

        func uiHex(_ c: UIColor) -> String {
            let rgba = rgbaOf(c)
            return String(format: "#%02X%02X%02X", Int(min(1, max(0, rgba.r)) * 255), Int(min(1, max(0, rgba.g)) * 255), Int(min(1, max(0, rgba.b)) * 255))
        }

        func darken(_ c: UIColor, factor: CGFloat) -> UIColor {
            let rgba = rgbaOf(c)
            return UIColor(red: rgba.r * factor, green: rgba.g * factor, blue: rgba.b * factor, alpha: 1.0)
        }

        func brighten(_ c: UIColor, minLuma: Double) -> UIColor {
            let rgba = rgbaOf(c)
            let lum = RelativeLuminance.value(r: Double(rgba.r), g: Double(rgba.g), b: Double(rgba.b))
            if lum >= minLuma { return c }
            let boost = CGFloat(min(0.65, (minLuma - lum) * 1.15))
            return UIColor(
                red: min(1, rgba.r + (1 - rgba.r) * boost),
                green: min(1, rgba.g + (1 - rgba.g) * boost),
                blue: min(1, rgba.b + (1 - rgba.b) * boost),
                alpha: 1
            )
        }

        func clampForLightInk(_ c: UIColor) -> UIColor {
            let rgba = rgbaOf(c)
            let lum = RelativeLuminance.value(r: Double(rgba.r), g: Double(rgba.g), b: Double(rgba.b))
            if lum <= 0.19 { return c }
            let scale = CGFloat(max(0.28, sqrt(0.16 / max(lum, 0.01))))
            return UIColor(red: rgba.r * scale, green: rgba.g * scale, blue: rgba.b * scale, alpha: 1)
        }

        var bgStart: UIColor
        var bgEnd: UIColor
        var primaryInk: UIColor
        var isDarkSurface: Bool
        var textureKind: MaterialTextureKind? = nil
        var textureAlpha: Double = 0
        var useSystemScrollCard = false
        var useGlassPlate = false

        switch config.surface {
        case .followApp:
            if isPiPRender || reduceTransparency {
                isDarkSurface = isDarkApp
                bgStart = isDarkApp ? UIColor(Color(hex: "#151923")) : UIColor(Color(hex: "#F4F6FA"))
                bgEnd = isDarkApp ? UIColor(Color(hex: "#0D1017")) : UIColor(Color(hex: "#E6ECF5"))
                primaryInk = isDarkApp ? UIColor(Color(hex: "#F6F8FC")) : UIColor(Color(hex: "#12151C"))
                let canvasTex = theme.effectiveCanvasTexture
                textureKind = (canvasTex == .none) ? nil : canvasTex
                textureAlpha = textureKind == nil ? 0 : 0.06
            } else {
                isDarkSurface = isDarkApp
                bgStart = isDarkApp ? UIColor(Color(hex: "#191E29")) : UIColor(Color(hex: "#FFFFFF"))
                bgEnd = isDarkApp ? UIColor(Color(hex: "#11151E")) : UIColor(Color(hex: "#F4F6FA"))
                primaryInk = isDarkApp ? UIColor(Color(hex: "#F8FAFC")) : UIColor(Color(hex: "#11141B"))
                useSystemScrollCard = true
            }

        case .liquidGlass:
            isDarkSurface = isPiPRender ? true : isDarkApp
            if isPiPRender || reduceTransparency {
                bgStart = UIColor(Color(hex: "#182438"))
                bgEnd = UIColor(Color(hex: "#0E1626"))
                primaryInk = UIColor(Color(hex: "#F8FBFF"))
                textureKind = .microFrost
                textureAlpha = 0.08
            } else {
                bgStart = isDarkApp ? UIColor(Color(hex: "#1B2638")).withAlphaComponent(0.76) : UIColor(Color(hex: "#EFF6FF")).withAlphaComponent(0.84)
                bgEnd = isDarkApp ? UIColor(Color(hex: "#0F172A")).withAlphaComponent(0.82) : UIColor(Color(hex: "#DBEAFE")).withAlphaComponent(0.78)
                primaryInk = isDarkApp ? UIColor(Color(hex: "#F8FAFC")) : UIColor(Color(hex: "#0F172A"))
                textureKind = .microFrost
                textureAlpha = 0.07
                useGlassPlate = true
            }

        case .washiPaper:
            isDarkSurface = isDarkApp && !isPiPRender
            if isDarkSurface {
                bgStart = UIColor(Color(hex: "#1F1D19"))
                bgEnd = UIColor(Color(hex: "#171512"))
                primaryInk = UIColor(Color(hex: "#F3EFE6"))
            } else {
                bgStart = UIColor(Color(hex: "#F7F3EA"))
                bgEnd = UIColor(Color(hex: "#EDE6D8"))
                primaryInk = UIColor(Color(hex: "#191613"))
            }
            textureKind = .paperTooth
            textureAlpha = 0.14

        case .smokedAcrylic:
            isDarkSurface = true
            bgStart = UIColor(Color(hex: "#1E2430"))
            bgEnd = UIColor(Color(hex: "#11151D"))
            primaryInk = UIColor(Color(hex: "#F5F7FB"))
            textureKind = .microFrost
            textureAlpha = 0.07

        case .oledDark:
            isDarkSurface = true
            bgStart = UIColor(Color(hex: "#0B0D12"))
            bgEnd = UIColor(Color(hex: "#040507"))
            primaryInk = UIColor(Color(hex: "#F9FAFB"))
            textureKind = .matteCarbon
            textureAlpha = 0.06

        case .albumTinted:
            // Clamp bright artwork backgrounds down cleanly so light typography always maintains >= 4.5:1 WCAG contrast
            isDarkSurface = true
            bgStart = clampForLightInk(artC0)
            bgEnd = darken(clampForLightInk(artC1), factor: 0.72)
            primaryInk = UIColor(Color(hex: "#FAFBFD"))
            textureKind = .microFrost
            textureAlpha = 0.05

        case .customColor:
            let rgb = HexColor.parse(config.customTintHex)
            let lum = RelativeLuminance.value(r: rgb.r, g: rgb.g, b: rgb.b)
            isDarkSurface = lum <= 0.42
            let base = UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
            bgStart = base
            bgEnd = isDarkSurface ? darken(base, factor: 0.74) : darken(base, factor: 0.92)
            primaryInk = UIColor(Color.contrastingInk(forHex: config.customTintHex))
            textureKind = .microFrost
            textureAlpha = 0.05
        }

        // Guarantee visible accent contrast against the resolved card surface
        let resolvedAccent: UIColor = isDarkSurface
            ? brighten(rawAccentUI, minLuma: 0.30)
            : darken(rawAccentUI, factor: 0.78)
        let accentInk = UIColor(Color.contrastingInk(forHex: uiHex(resolvedAccent)))

        // Secondary text is strictly tinted from primaryInk (never muddy gray on colored surfaces!)
        let secondaryInk = primaryInk.withAlphaComponent(0.72)
        let border = isDarkSurface
            ? UIColor.white.withAlphaComponent(0.16)
            : UIColor.black.withAlphaComponent(0.10)

        return MusicWidgetResolvedPalette(
            bgStart: bgStart,
            bgEnd: bgEnd,
            primaryInk: primaryInk,
            secondaryInk: secondaryInk,
            accent: resolvedAccent,
            accentInk: accentInk,
            border: border,
            isDarkSurface: isDarkSurface,
            textureKind: textureKind,
            textureAlpha: textureAlpha,
            useSystemScrollCard: useSystemScrollCard,
            useGlassPlate: useGlassPlate
        )
    }
}

// MARK: - Display Data Snapshot for Widgets (Active Track or Calm Idle Fallback)

struct MusicWidgetTrackSnapshot {
    var sourceID: SourceID?
    var item: CatalogItem?
    var title: String
    var artist: String
    var artwork: UIImage?
    var coverURL: String?
    var isPlaying: Bool
    var isLiveActive: Bool
    var qualityBadge: String?
    var providerLabel: String?
    var palette: [Color]
    var luminance: Double
}

// MARK: - Leaf-Isolated Spinning Discs & Live Time-Synced Lyrics Views (30fps / 15Hz Capped)

private struct MusicWidgetSpinningDisc: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var style: MusicWidgetStyle
    var artwork: UIImage?
    var coverURL: String?
    var palette: [Color]
    var accent: Color
    var size: CGFloat
    var shouldSpin: Bool
    var speedRate: Float
    @State private var clock = VinylRotationClock()

    var body: some View {
        let activeSpin = shouldSpin && !reduceMotion && scenePhase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !activeSpin)) { ctx in
            let angle = clock.degrees(at: ctx.date, isPlaying: activeSpin, speedRate: speedRate)
            ZStack {
                if style == .vinylDisc {
                    vinylBody
                        .rotationEffect(.degrees(angle))
                    // Subtle tonearm accent on upper-right edge
                    Capsule()
                        .fill(Color.white.opacity(0.72))
                        .frame(width: 2.5, height: size * 0.42)
                        .offset(x: size * 0.36, y: -size * 0.14)
                        .rotationEffect(.degrees(activeSpin ? 22 : 6), anchor: .topTrailing)
                        .animation(reduceMotion ? .none : .easeInOut(duration: 0.35), value: activeSpin)
                } else {
                    cdCrystalBody
                        .rotationEffect(.degrees(angle))
                }
            }
            .frame(width: size, height: size)
        }
    }

    private var vinylBody: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: "#262A34"), Color(hex: "#0D0F14"), Color(hex: "#1D212B"), Color(hex: "#0A0C10")],
                        center: .center,
                        startRadius: size * 0.16,
                        endRadius: size * 0.50
                    )
                )
            Circle()
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
            Circle()
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6)
                .padding(size * 0.11)
            Circle()
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.6)
                .padding(size * 0.21)

            discArtwork(diameter: size * 0.48)
            Circle()
                .fill(Color.black.opacity(0.75))
                .frame(width: size * 0.11, height: size * 0.11)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.7))
        }
    }

    private var cdCrystalBody: some View {
        ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            Color.white.opacity(0.36),
                            accent.opacity(0.34),
                            Color(hex: "#F472B6").opacity(0.28),
                            Color(hex: "#38BDF8").opacity(0.30),
                            Color.white.opacity(0.36)
                        ],
                        center: .center
                    )
                )
            discArtwork(diameter: size * 0.86)
            Circle()
                .strokeBorder(Color.white.opacity(0.35), lineWidth: 1.0)
            // Crystal polycarbonate center hub
            Circle()
                .fill(Color.white.opacity(0.26))
                .frame(width: size * 0.30, height: size * 0.30)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.50), lineWidth: 0.9))
            Circle()
                .fill(Color.black.opacity(0.55))
                .frame(width: size * 0.14, height: size * 0.14)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.7))
        }
    }

    @ViewBuilder
    private func discArtwork(diameter: CGFloat) -> some View {
        if let artwork {
            Image(uiImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
        } else if let coverURL, !coverURL.isEmpty {
            CachedCoverImage(urlString: coverURL, fallbackSymbol: "music.note", maxPixelSize: 220)
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
        } else {
            PlayerCoverArtView(
                artwork: nil,
                fallbackSymbol: "music.note",
                palette: palette,
                size: diameter,
                cornerRadius: diameter * 0.5
            )
            .clipShape(Circle())
        }
    }
}

private struct MusicWidgetCassetteReels: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var progress: Double
    var accent: Color
    var ink: Color
    var shouldSpin: Bool
    var speedRate: Float
    @State private var clock = VinylRotationClock()

    var body: some View {
        let activeSpin = shouldSpin && !reduceMotion && scenePhase == .active
        let clamped = min(max(progress, 0), 1)
        let leftSpool = CGFloat(38.0 - clamped * 14.0)
        let rightSpool = CGFloat(24.0 + clamped * 14.0)

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !activeSpin)) { ctx in
            let angle = clock.degrees(at: ctx.date, isPlaying: activeSpin, speedRate: speedRate) * 1.4
            HStack(spacing: 16) {
                reel(outer: leftSpool, angle: angle)
                // Tape bridge window
                VStack(spacing: 4) {
                    Capsule()
                        .fill(accent.opacity(0.75))
                        .frame(width: 34, height: 3)
                    Capsule()
                        .fill(ink.opacity(0.22))
                        .frame(width: 24, height: 2)
                }
                reel(outer: rightSpool, angle: angle)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(ink.opacity(0.16), lineWidth: 0.75)
            )
        }
    }

    private func reel(outer: CGFloat, angle: Double) -> some View {
        ZStack {
            Circle()
                .fill(Color(hex: "#261B16"))
                .frame(width: outer, height: outer)
            Circle()
                .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                .frame(width: 18, height: 18)
            ForEach(0..<3, id: \.self) { idx in
                Capsule()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2, height: 7)
                    .offset(y: -5)
                    .rotationEffect(.degrees(Double(idx) * 120 + angle))
            }
        }
        .frame(width: 40, height: 40)
    }
}

private struct MusicWidgetSpectrumBars: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var engine: AudioPlaybackEngine
    var isPlaying: Bool
    var accent: Color
    var barCount: Int = 10

    var body: some View {
        let liveTick = isPlaying && !reduceMotion && scenePhase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !liveTick)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let dspBars = engine.isLiveDSPActive ? engine.spectrumBars() : []
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<barCount, id: \.self) { i in
                    let hFrac: CGFloat = {
                        if !isPlaying { return 0.22 }
                        if !dspBars.isEmpty {
                            let idx = min(dspBars.count - 1, (i * dspBars.count) / max(1, barCount))
                            return CGFloat(min(1.0, max(0.18, Double(dspBars[idx]))))
                        }
                        if reduceMotion { return 0.48 }
                        let wave = 0.5 + 0.45 * sin(t * 4.4 + Double(i) * 0.75) * cos(t * 2.1 + Double(i) * 0.35)
                        return CGFloat(min(1.0, max(0.20, wave)))
                    }()
                    Capsule()
                        .fill(accent.opacity(isPlaying ? 0.92 : 0.42))
                        .frame(width: 3.5, height: max(5, 22 * hFrac))
                }
            }
            .frame(height: 24, alignment: .bottom)
        }
    }
}

/// Leaf-isolated live time-synced lyrics renderer (5Hz line-sync / 15Hz word-sync; zero outer view invalidation!).
private struct MusicWidgetLiveLyricsBody: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var config: MusicWidgetConfig
    var palette: MusicWidgetResolvedPalette
    var session: ActiveLyricsSession
    var engine: AudioPlaybackEngine
    var snapshot: MusicWidgetTrackSnapshot
    var fontDesign: Font.Design
    var isModalPreview: Bool

    var body: some View {
        let isWord = session.syncMode == .wordSynced && config.style == .lyricKaraoke
        let shouldTick = snapshot.isPlaying && session.isSynced && scenePhase == .active && !reduceMotion
        let interval = isWord ? (1.0 / 15.0) : (1.0 / 5.0)

        TimelineView(.animation(minimumInterval: interval, paused: !shouldTick)) { ctx in
            let now = engine.currentLiveSeconds(at: ctx.date)
            content(at: now)
        }
    }

    @ViewBuilder
    private func content(at seconds: Double) -> some View {
        let scale = CGFloat(config.lyricFontScale)
        let primarySize: CGFloat = {
            switch (config.style, config.size) {
            case (.lyricSpotlight, .small): return max(14, 16 * scale)
            case (.lyricSpotlight, .medium): return max(16, 19 * scale)
            case (.lyricSpotlight, .large): return max(18, 22 * scale)
            case (_, .small): return max(13, 14.5 * scale)
            case (_, .medium): return max(14, 16 * scale)
            case (_, .large): return max(15, 18 * scale)
            }
        }()

        if !snapshot.isLiveActive && !isModalPreview {
            idleLyricsState
        } else if session.lines.isEmpty {
            emptyLyricsState
        } else if !session.isSynced {
            unsyncedLyricsState(primarySize: primarySize)
        } else {
            let idx = session.activeLineIndex(at: seconds)
            let resolvedIdx = idx >= 0 ? idx : 0
            let curLine = session.line(at: resolvedIdx)
            let prevLine = resolvedIdx > 0 ? session.line(at: resolvedIdx - 1) : nil
            let nextLine = session.line(at: resolvedIdx + 1)
            let liveTime = seconds + session.timeOffset

            switch config.style {
            case .lyricKaraoke:
                VStack(alignment: .leading, spacing: 6) {
                    if let curLine {
                        karaokeText(line: curLine, now: liveTime, size: primarySize)
                            .lineLimit(config.size == .small ? 3 : 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if config.showTranslation, let curLine, let trans = session.translation(for: curLine) {
                        Text(trans)
                            .font(.system(size: max(11, primarySize * 0.74), weight: .medium, design: fontDesign))
                            .foregroundStyle(palette.secondaryInkColor)
                            .lineLimit(config.size == .small ? 1 : 2)
                    } else if let nextLine {
                        Text(nextLine.text)
                            .font(.system(size: max(11, primarySize * 0.78), weight: .medium, design: fontDesign))
                            .foregroundStyle(palette.secondaryInkColor.opacity(0.82))
                            .lineLimit(config.size == .small ? 1 : 2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            case .lyricThreeLine:
                VStack(alignment: .leading, spacing: config.size == .large ? 8 : 5) {
                    if let prevLine {
                        Text(prevLine.text)
                            .font(.system(size: max(11, primarySize * 0.76), weight: .medium, design: fontDesign))
                            .foregroundStyle(palette.secondaryInkColor.opacity(0.62))
                            .lineLimit(1)
                    }
                    if let curLine {
                        Text(curLine.text)
                            .font(.system(size: primarySize, weight: .bold, design: fontDesign))
                            .foregroundStyle(palette.primaryInkColor)
                            .lineLimit(config.size == .small ? 2 : 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let nextLine {
                        Text(nextLine.text)
                            .font(.system(size: max(11, primarySize * 0.78), weight: .medium, design: fontDesign))
                            .foregroundStyle(palette.secondaryInkColor.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            case .lyricSpotlight:
                VStack(alignment: .center, spacing: 6) {
                    if let curLine {
                        Text(curLine.text)
                            .font(.system(size: primarySize, weight: .heavy, design: fontDesign))
                            .foregroundStyle(palette.primaryInkColor)
                            .multilineTextAlignment(.center)
                            .lineLimit(config.size == .small ? 3 : 2)
                    }
                    if config.showTranslation, let curLine, let trans = session.translation(for: curLine) {
                        Text(trans)
                            .font(.system(size: max(11, primarySize * 0.68), weight: .medium, design: fontDesign))
                            .foregroundStyle(palette.secondaryInkColor)
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            case .lyricBilingual:
                VStack(alignment: .leading, spacing: 6) {
                    if let curLine {
                        karaokeText(line: curLine, now: liveTime, size: primarySize)
                            .lineLimit(2)
                        if let trans = session.translation(for: curLine) {
                            Text(trans)
                                .font(.system(size: max(12, primarySize * 0.80), weight: .semibold, design: fontDesign))
                                .foregroundStyle(palette.accentColor)
                                .lineLimit(2)
                        } else if let nextLine {
                            Text(nextLine.text)
                                .font(.system(size: max(11, primarySize * 0.76), weight: .medium, design: fontDesign))
                                .foregroundStyle(palette.secondaryInkColor)
                                .lineLimit(2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            case .lyricArtSplit:
                HStack(spacing: 12) {
                    widgetCover(size: config.size == .large ? 92 : 74, cornerRadius: 14)
                    VStack(alignment: .leading, spacing: 5) {
                        if let curLine {
                            karaokeText(line: curLine, now: liveTime, size: primarySize)
                                .lineLimit(2)
                        }
                        if config.showTranslation, let curLine, let trans = session.translation(for: curLine) {
                            Text(trans)
                                .font(.system(size: max(11, primarySize * 0.74), weight: .medium, design: fontDesign))
                                .foregroundStyle(palette.accentColor)
                                .lineLimit(1)
                        } else if let nextLine {
                            Text(nextLine.text)
                                .font(.system(size: max(11, primarySize * 0.76), weight: .medium, design: fontDesign))
                                .foregroundStyle(palette.secondaryInkColor)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            default:
                EmptyView()
            }
        }
    }

    private func karaokeText(line: LyricLine, now: Double, size: CGFloat) -> Text {
        if !line.words.isEmpty && session.syncMode == .wordSynced {
            var combined = Text("")
            for (i, w) in line.words.enumerated() {
                let end = max(w.time + 0.06, w.endTime ?? (w.time + 0.30))
                let prog = min(max((now - w.time) / (end - w.time), 0), 1)
                let color: Color
                if prog >= 0.85 {
                    color = palette.primaryInkColor
                } else if prog > 0.02 {
                    color = palette.accentColor
                } else {
                    color = palette.primaryInkColor.opacity(0.40)
                }
                let sp = (i + 1 < line.words.count && w.trailingSpace) ? " " : ""
                let seg = Text(w.text + sp)
                    .font(.system(size: size, weight: prog > 0.02 ? .bold : .medium, design: fontDesign))
                    .foregroundColor(color)
                combined = combined + seg
            }
            return combined
        }
        return Text(line.text)
            .font(.system(size: size, weight: .bold, design: fontDesign))
            .foregroundColor(palette.primaryInkColor)
    }

    private var idleLyricsState: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(snapshot.title.isEmpty ? "Chưa phát nhạc" : snapshot.title)
                .font(.system(.subheadline, design: fontDesign).weight(.semibold))
                .foregroundStyle(palette.primaryInkColor)
                .lineLimit(1)
            Text("Chạm phát để hiện lời đồng bộ")
                .font(.system(.caption, design: fontDesign))
                .foregroundStyle(palette.secondaryInkColor)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var emptyLyricsState: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(snapshot.title)
                .font(.system(.subheadline, design: fontDesign).weight(.semibold))
                .foregroundStyle(palette.primaryInkColor)
                .lineLimit(1)
            Text(session.isLoadingLyrics ? "Đang tải lời bài hát…" : "Chưa có lời bài hát")
                .font(.system(.caption, design: fontDesign))
                .foregroundStyle(palette.secondaryInkColor)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func unsyncedLyricsState(primarySize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Lời tĩnh")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.accentColor)
            Text(session.lines.prefix(2).map(\.text).joined(separator: "\n"))
                .font(.system(size: max(12, primarySize * 0.82), weight: .medium, design: fontDesign))
                .foregroundStyle(palette.primaryInkColor)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func widgetCover(size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let art = snapshot.artwork {
            Image(uiImage: art)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else if let coverURL = snapshot.coverURL, !coverURL.isEmpty {
            CachedCoverImage(urlString: coverURL, fallbackSymbol: "music.note", maxPixelSize: 220)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            PlayerCoverArtView(
                artwork: nil,
                fallbackSymbol: "music.note",
                palette: snapshot.palette,
                size: size,
                cornerRadius: cornerRadius
            )
        }
    }
}

// MARK: - Unified Interactive Customizable Music Widget Card

struct MusicWidgetCardView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var config: MusicWidgetConfig
    var fallbackSourceID: SourceID? = nil
    var fallbackItem: CatalogItem? = nil
    var isPreviewMode: Bool = false
    var onEdit: (() -> Void)? = nil
    var onTogglePiP: (() -> Void)? = nil

    private var snapshot: MusicWidgetTrackSnapshot {
        if let active = app.activeAudioItem {
            let sid = app.activeAudioSourceID
            let offlineCover = sid.flatMap { app.downloads.localCoverURL(sourceID: $0, itemID: active.id)?.absoluteString }
            let quality: String? = app.activeLyrics.resolvedIsPreview
                ? "30s"
                : (app.activeLyrics.resolvedQuality?.badge ?? active.badge)
            return MusicWidgetTrackSnapshot(
                sourceID: sid,
                item: active,
                title: active.title,
                artist: active.artist ?? active.subtitle,
                artwork: app.activeAudioArtwork,
                coverURL: offlineCover ?? active.coverURL,
                isPlaying: app.audioEngine.playing,
                isLiveActive: true,
                qualityBadge: quality,
                providerLabel: app.activeLyrics.resolvedProvider,
                palette: app.activeLyrics.artworkPalette,
                luminance: app.activeLyrics.artworkLuminance
            )
        }
        if let fb = fallbackItem {
            let pal = ArtworkColorExtractor.deterministicPalette(for: fb.title + fb.id)
            return MusicWidgetTrackSnapshot(
                sourceID: fallbackSourceID,
                item: fb,
                title: fb.title,
                artist: fb.artist ?? fb.subtitle,
                artwork: nil,
                coverURL: fb.coverURL,
                isPlaying: false,
                isLiveActive: false,
                qualityBadge: fb.badge,
                providerLabel: nil,
                palette: pal,
                luminance: 0.24
            )
        }
        return MusicWidgetTrackSnapshot(
            sourceID: nil,
            item: nil,
            title: isPreviewMode ? "Blue Bird · Demo" : "Sẵn sàng phát nhạc",
            artist: isPreviewMode ? "Meine Hi-Fi Studio" : "Chọn một bài hát để bắt đầu",
            artwork: nil,
            coverURL: nil,
            isPlaying: false,
            isLiveActive: false,
            qualityBadge: isPreviewMode ? "320k" : nil,
            providerLabel: nil,
            palette: ArtworkColorExtractor.deterministicPalette(for: "meine-demo"),
            luminance: 0.22
        )
    }

    var body: some View {
        let snap = snapshot
        let palette = MusicWidgetResolvedPalette.resolve(
            config: config,
            theme: app.theme,
            colorScheme: colorScheme,
            artworkPalette: snap.palette,
            artworkLuminance: snap.luminance,
            isPiPRender: false,
            reduceTransparency: reduceTransparency
        )
        let fontDesign = config.fontStyle.resolvedDesign(appDesign: app.theme.effectiveDisplayFontDesign)
        let radius = CGFloat(config.cornerRadius)
        let isPiPForThis = app.musicPiP.isPiPActive && app.activeMusicPiPWidgetID == config.id
        let shouldSpin = config.animateSpin && snap.isPlaying && !app.presentMiniPlayer && !app.isInMediaPlayer

        ZStack {
            cardContent(snap: snap, palette: palette, fontDesign: fontDesign, shouldSpin: shouldSpin, isPiPForThis: isPiPForThis)
        }
        .padding(config.size == .small ? 12 : 14)
        .frame(maxWidth: .infinity)
        .frame(height: config.size.cardHeight)
        .background {
            if !palette.useSystemScrollCard {
                ZStack {
                    if palette.useGlassPlate {
                        Rectangle().fill(.ultraThinMaterial)
                    }
                    LinearGradient(
                        colors: [palette.bgStartColor, palette.bgEndColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    if let tex = palette.textureKind {
                        MaterialTextureOverlay(kind: tex, isDark: palette.isDarkSurface, opacity: palette.textureAlpha)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        }
        .modifier(ConditionalScrollCardModifier(
            enabled: palette.useSystemScrollCard,
            cornerRadius: radius,
            border: palette.borderColor
        ))
        .overlay {
            if !palette.useSystemScrollCard {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(isPiPForThis ? palette.accentColor.opacity(0.85) : palette.borderColor, lineWidth: isPiPForThis ? 1.5 : 0.85)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onTapGesture {
            guard !isPreviewMode else { return }
            HapticTap.light()
            handleCardTap(snap: snap)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func cardContent(
        snap: MusicWidgetTrackSnapshot,
        palette: MusicWidgetResolvedPalette,
        fontDesign: Font.Design,
        shouldSpin: Bool,
        isPiPForThis: Bool
    ) -> some View {
        switch config.family {
        case .musicCard:
            musicCardBody(snap: snap, palette: palette, fontDesign: fontDesign, shouldSpin: shouldSpin, isPiPForThis: isPiPForThis)
        case .timeSyncedLyrics:
            lyricsCardBody(snap: snap, palette: palette, fontDesign: fontDesign, isPiPForThis: isPiPForThis)
        }
    }

    @ViewBuilder
    private func musicCardBody(
        snap: MusicWidgetTrackSnapshot,
        palette: MusicWidgetResolvedPalette,
        fontDesign: Font.Design,
        shouldSpin: Bool,
        isPiPForThis: Bool
    ) -> some View {
        switch config.style {
        case .cdCrystal, .vinylDisc:
            if config.size == .small {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        MusicWidgetSpinningDisc(
                            style: config.style,
                            artwork: snap.artwork,
                            coverURL: snap.coverURL,
                            palette: snap.palette,
                            accent: palette.accentColor,
                            size: 86,
                            shouldSpin: shouldSpin,
                            speedRate: app.audioEngine.effectiveVarispeedRate
                        )
                        Spacer(minLength: 4)
                        if config.showControls {
                            playPauseCircle(snap: snap, palette: palette, size: 44)
                        }
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snap.title)
                            .font(.system(.subheadline, design: fontDesign).weight(.bold))
                            .foregroundStyle(palette.primaryInkColor)
                            .lineLimit(1)
                        Text(snap.artist)
                            .font(.system(.caption2, design: fontDesign))
                            .foregroundStyle(palette.secondaryInkColor)
                            .lineLimit(1)
                    }
                }
            } else {
                HStack(spacing: 14) {
                    MusicWidgetSpinningDisc(
                        style: config.style,
                        artwork: snap.artwork,
                        coverURL: snap.coverURL,
                        palette: snap.palette,
                        accent: palette.accentColor,
                        size: config.size == .large ? 132 : 114,
                        shouldSpin: shouldSpin,
                        speedRate: app.audioEngine.effectiveVarispeedRate
                    )
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            if config.showQualityBadge, let badge = snap.qualityBadge, !badge.isEmpty {
                                qualityPill(badge, palette: palette)
                            }
                            Spacer(minLength: 0)
                            if let onTogglePiP {
                                pipCornerButton(isPiPActive: isPiPForThis, palette: palette, action: onTogglePiP)
                            }
                        }
                        Text(snap.title)
                            .font(.system(.headline, design: fontDesign).weight(.bold))
                            .foregroundStyle(palette.primaryInkColor)
                            .lineLimit(config.size == .large ? 2 : 1)
                        Text(snap.artist)
                            .font(.system(.caption, design: fontDesign))
                            .foregroundStyle(palette.secondaryInkColor)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if config.showProgress && snap.isLiveActive {
                            widgetProgressBar(palette: palette)
                        }
                        if config.showControls {
                            fullTransportRow(snap: snap, palette: palette)
                        }
                    }
                }
            }

        case .cassette:
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    if config.showArtwork {
                        smallCover(snap: snap, size: 38, cornerRadius: 8)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snap.title)
                            .font(.system(.subheadline, design: fontDesign).weight(.bold))
                            .foregroundStyle(Color(hex: "#14161B"))
                            .lineLimit(1)
                        Text(snap.artist)
                            .font(.system(.caption2, design: fontDesign))
                            .foregroundStyle(Color(hex: "#475569"))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let onTogglePiP {
                        pipCornerButton(isPiPActive: isPiPForThis, palette: palette, action: onTogglePiP)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(hex: "#F6F1E6"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                HStack(spacing: 12) {
                    let progress = snap.isLiveActive
                        ? min(1, max(0, app.audioEngine.effectiveAudioSeconds / max(app.audioEngine.duration, 1)))
                        : 0.35
                    MusicWidgetCassetteReels(
                        progress: progress,
                        accent: palette.accentColor,
                        ink: palette.primaryInkColor,
                        shouldSpin: shouldSpin,
                        speedRate: app.audioEngine.effectiveVarispeedRate
                    )
                    Spacer(minLength: 0)
                    if config.showControls {
                        playPauseCircle(snap: snap, palette: palette, size: 44)
                    }
                }
                if config.size == .large && config.showControls {
                    Spacer(minLength: 0)
                    fullTransportRow(snap: snap, palette: palette)
                }
            }

        case .infoCard:
            if config.size == .small {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        if config.showArtwork {
                            smallCover(snap: snap, size: 58, cornerRadius: 12)
                        }
                        Spacer(minLength: 4)
                        if config.showControls {
                            playPauseCircle(snap: snap, palette: palette, size: 44)
                        }
                    }
                    Spacer(minLength: 0)
                    if config.showQualityBadge, let badge = snap.qualityBadge, !badge.isEmpty {
                        qualityPill(badge, palette: palette)
                    }
                    Text(snap.title)
                        .font(.system(.subheadline, design: fontDesign).weight(.bold))
                        .foregroundStyle(palette.primaryInkColor)
                        .lineLimit(1)
                    Text(snap.artist)
                        .font(.system(.caption2, design: fontDesign))
                        .foregroundStyle(palette.secondaryInkColor)
                        .lineLimit(1)
                }
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        if config.showArtwork {
                            smallCover(snap: snap, size: config.size == .large ? 86 : 68, cornerRadius: 14)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                if config.showQualityBadge, let badge = snap.qualityBadge, !badge.isEmpty {
                                    qualityPill(badge, palette: palette)
                                }
                                if let prov = snap.providerLabel, !prov.isEmpty {
                                    Text(prov)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(palette.secondaryInkColor)
                                        .lineLimit(1)
                                }
                            }
                            Text(snap.title)
                                .font(.system(.headline, design: fontDesign).weight(.bold))
                                .foregroundStyle(palette.primaryInkColor)
                                .lineLimit(1)
                            Text(snap.artist)
                                .font(.system(.caption, design: fontDesign))
                                .foregroundStyle(palette.secondaryInkColor)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let onTogglePiP {
                            pipCornerButton(isPiPActive: isPiPForThis, palette: palette, action: onTogglePiP)
                        }
                    }
                    if config.showProgress && snap.isLiveActive {
                        widgetProgressBar(palette: palette)
                    }
                    Spacer(minLength: 0)
                    if config.showControls {
                        fullTransportRow(snap: snap, palette: palette)
                    }
                }
            }

        case .retroDAP:
            HStack(spacing: 14) {
                // Brushed metallic LCD screen
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if config.showArtwork {
                            smallCover(snap: snap, size: 46, cornerRadius: 8)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snap.title)
                                .font(.system(.subheadline, design: fontDesign).weight(.bold))
                                .foregroundStyle(palette.primaryInkColor)
                                .lineLimit(1)
                            Text(snap.artist)
                                .font(.system(.caption2, design: fontDesign))
                                .foregroundStyle(palette.secondaryInkColor)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if config.showProgress && snap.isLiveActive {
                        widgetProgressBar(palette: palette)
                    }
                    HStack {
                        if config.showQualityBadge, let badge = snap.qualityBadge, !badge.isEmpty {
                            qualityPill(badge, palette: palette)
                        }
                        Spacer(minLength: 0)
                        if let onTogglePiP {
                            pipCornerButton(isPiPActive: isPiPForThis, palette: palette, action: onTogglePiP)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(palette.isDarkSurface ? 0.34 : 0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.borderColor, lineWidth: 0.75)
                )

                // Tactile Click-Wheel Play/Skip Ring
                if config.showControls {
                    ZStack {
                        Circle()
                            .fill(palette.primaryInkColor.opacity(0.10))
                            .frame(width: 98, height: 98)
                            .overlay(Circle().strokeBorder(palette.borderColor, lineWidth: 1))
                        Button {
                            guard !isPreviewMode else { return }
                            HapticTap.light()
                            handlePlayPause(snap: snap)
                        } label: {
                            Circle()
                                .fill(palette.accentColor)
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Image(systemName: snap.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(palette.accentInkColor)
                                        .offset(x: snap.isPlaying ? 0 : MeineOpticalIconOffset.x(for: "play.fill", size: 15))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(snap.isPlaying ? "Tạm dừng" : "Phát nhạc")

                        Button {
                            guard !isPreviewMode else { return }
                            HapticTap.light()
                            app.playPreviousAudioTrack()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(palette.primaryInkColor)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .offset(x: -36)
                        .accessibilityLabel("Bài trước")

                        Button {
                            guard !isPreviewMode else { return }
                            HapticTap.light()
                            app.playNextAudioTrack()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(palette.primaryInkColor)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .offset(x: 36)
                        .accessibilityLabel("Bài tiếp")
                    }
                    .frame(width: 102, height: 102)
                }
            }

        case .compactBar:
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    if config.showArtwork {
                        smallCover(snap: snap, size: 54, cornerRadius: 12)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(snap.title)
                            .font(.system(.subheadline, design: fontDesign).weight(.bold))
                            .foregroundStyle(palette.primaryInkColor)
                            .lineLimit(1)
                        Text(snap.artist)
                            .font(.system(.caption, design: fontDesign))
                            .foregroundStyle(palette.secondaryInkColor)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    MusicWidgetSpectrumBars(
                        engine: app.audioEngine,
                        isPlaying: snap.isPlaying,
                        accent: palette.accentColor,
                        barCount: 8
                    )
                }
                if config.showProgress && snap.isLiveActive {
                    widgetProgressBar(palette: palette)
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if config.showQualityBadge, let badge = snap.qualityBadge, !badge.isEmpty {
                        qualityPill(badge, palette: palette)
                    }
                    Spacer(minLength: 0)
                    if let onTogglePiP {
                        pipCornerButton(isPiPActive: isPiPForThis, palette: palette, action: onTogglePiP)
                    }
                    if config.showControls {
                        playPauseCircle(snap: snap, palette: palette, size: 44)
                    }
                }
            }

        default:
            EmptyView()
        }
    }

    private func lyricsCardBody(
        snap: MusicWidgetTrackSnapshot,
        palette: MusicWidgetResolvedPalette,
        fontDesign: Font.Design,
        isPiPForThis: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if config.showArtwork && config.style != .lyricArtSplit {
                    smallCover(snap: snap, size: 24, cornerRadius: 6)
                }
                Text(snap.title)
                    .font(.system(.caption, design: fontDesign).weight(.semibold))
                    .foregroundStyle(palette.secondaryInkColor)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if config.size != .small, let onTogglePiP {
                    pipCornerButton(isPiPActive: isPiPForThis, palette: palette, action: onTogglePiP)
                } else if config.size == .small && isPiPForThis {
                    Image(systemName: "pip.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(palette.accentColor)
                }
            }

            MusicWidgetLiveLyricsBody(
                config: config,
                palette: palette,
                session: app.activeLyrics,
                engine: app.audioEngine,
                snapshot: snap,
                fontDesign: fontDesign,
                isModalPreview: isPreviewMode
            )

            if config.showProgress && snap.isLiveActive && config.size != .small {
                widgetProgressBar(palette: palette)
            }
        }
    }

    @ViewBuilder
    private func smallCover(snap: MusicWidgetTrackSnapshot, size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let art = snap.artwork {
            Image(uiImage: art)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else if let coverURL = snap.coverURL, !coverURL.isEmpty {
            CachedCoverImage(urlString: coverURL, fallbackSymbol: "music.note", maxPixelSize: 220)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            PlayerCoverArtView(
                artwork: nil,
                fallbackSymbol: "music.note",
                palette: snap.palette,
                size: size,
                cornerRadius: cornerRadius
            )
        }
    }

    private func qualityPill(_ text: String, palette: MusicWidgetResolvedPalette) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(palette.accentInkColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(palette.accentColor, in: Capsule())
    }

    private func playPauseCircle(snap: MusicWidgetTrackSnapshot, palette: MusicWidgetResolvedPalette, size: CGFloat) -> some View {
        Button {
            guard !isPreviewMode else { return }
            HapticTap.light()
            handlePlayPause(snap: snap)
        } label: {
            ZStack {
                Circle()
                    .fill(palette.accentColor)
                    .frame(width: min(38, size), height: min(38, size))
                Image(systemName: snap.isPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(palette.accentInkColor)
                    .offset(x: snap.isPlaying ? 0 : MeineOpticalIconOffset.x(for: "play.fill", size: 15))
            }
            .frame(width: max(44, size), height: max(44, size))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(snap.isPlaying ? "Tạm dừng nhạc" : "Phát nhạc")
    }

    private func fullTransportRow(snap: MusicWidgetTrackSnapshot, palette: MusicWidgetResolvedPalette) -> some View {
        HStack(spacing: 4) {
            Button {
                guard !isPreviewMode else { return }
                HapticTap.light()
                app.playPreviousAudioTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInkColor)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bài trước")

            playPauseCircle(snap: snap, palette: palette, size: 44)

            Button {
                guard !isPreviewMode else { return }
                HapticTap.light()
                app.playNextAudioTrack()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInkColor)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bài tiếp theo")
        }
    }

    private func pipCornerButton(isPiPActive: Bool, palette: MusicWidgetResolvedPalette, action: @escaping () -> Void) -> some View {
        Button {
            guard !isPreviewMode else { return }
            HapticTap.selection()
            action()
        } label: {
            Image(systemName: isPiPActive ? "pip.exit" : "pip.enter")
                .font(.caption.weight(.bold))
                .foregroundStyle(isPiPActive ? palette.accentInkColor : palette.primaryInkColor)
                .frame(width: 32, height: 32)
                .background(
                    isPiPActive ? palette.accentColor : palette.primaryInkColor.opacity(0.12),
                    in: Circle()
                )
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPiPActive ? "Tắt PiP nổi" : "Bật PiP nổi cho widget này")
    }

    private func widgetProgressBar(palette: MusicWidgetResolvedPalette) -> some View {
        let dur = max(app.audioEngine.duration, 1.0)
        let frac = min(1.0, max(0.0, app.audioEngine.effectiveAudioSeconds / dur))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.primaryInkColor.opacity(0.16))
                Capsule()
                    .fill(palette.accentColor)
                    .frame(width: max(4, geo.size.width * frac))
            }
        }
        .frame(height: 3.5)
    }

    private func handlePlayPause(snap: MusicWidgetTrackSnapshot) {
        if snap.isLiveActive {
            app.audioEngine.toggle()
        } else if let sid = snap.sourceID, let item = snap.item {
            app.startMusicPlaybackFromWidget(sourceID: sid, item: item)
        } else {
            app.showHUD("Chọn một bài hát để phát")
        }
    }

    private func handleCardTap(snap: MusicWidgetTrackSnapshot) {
        if app.activeAudioItem != nil {
            app.presentMiniPlayer = true
        } else if let sid = snap.sourceID, let item = snap.item {
            app.startMusicPlaybackFromWidget(sourceID: sid, item: item, openPlayer: true)
        } else {
            onEdit?()
        }
    }
}

private struct ConditionalScrollCardModifier: ViewModifier {
    var enabled: Bool
    var cornerRadius: CGFloat
    var border: Color

    func body(content: Content) -> some View {
        if enabled {
            content.meineSurface(.scrollCard, cornerRadius: cornerRadius, border: border)
        } else {
            content
        }
    }
}

// MARK: - Music Home Flat Widget Shelf (Zero Nested Outer Cards!)

struct MusicWidgetHomeShelfView: View {
    @Environment(AppModel.self) private var app
    var fallbackSourceID: SourceID?
    var fallbackItem: CatalogItem?
    var accent: Color
    var onOpenStudio: (MusicWidgetConfig?) -> Void

    var body: some View {
        let widgets = app.musicWidgets
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Widget Âm Nhạc")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)

                Button {
                    HapticTap.selection()
                    app.toggleMusicPiP(widget: nil)
                } label: {
                    Label(
                        app.musicPiP.isPiPActive ? "Đang PiP" : "Bật PiP",
                        systemImage: app.musicPiP.isPiPActive ? "pip.exit" : "pip.enter"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.musicPiP.isPiPActive ? Color.contrastingInk(forHex: accent.toHexString()) : accent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        app.musicPiP.isPiPActive ? accent : accent.opacity(0.14),
                        in: Capsule()
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.musicPiP.isPiPActive ? "Tắt cửa sổ PiP nhạc" : "Bật cửa sổ PiP nhạc nổi")

                Button {
                    HapticTap.light()
                    onOpenStudio(nil)
                } label: {
                    Label("Tùy chỉnh", systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tùy chỉnh Widget Âm Nhạc")
            }

            if widgets.isEmpty {
                Button {
                    HapticTap.light()
                    onOpenStudio(nil)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(accent)
                        Text("Thêm Widget Âm Nhạc (Đĩa CD · Cassette · Lời đồng bộ)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .meineSurface(.scrollCard, cornerRadius: 16, border: app.theme.hairlineBorderColor)
                }
                .buttonStyle(.plain)
            } else {
                widgetRows(widgets)
            }
        }
    }

    @ViewBuilder
    private func widgetRows(_ widgets: [MusicWidgetConfig]) -> some View {
        let rows = packRows(widgets)
        VStack(spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if row.count == 2 {
                    HStack(spacing: 12) {
                        ForEach(row) { w in
                            widgetCell(w)
                        }
                    }
                } else if let only = row.first {
                    widgetCell(only)
                }
            }
        }
    }

    private func widgetCell(_ widget: MusicWidgetConfig) -> some View {
        MusicWidgetCardView(
            config: widget,
            fallbackSourceID: fallbackSourceID,
            fallbackItem: fallbackItem,
            onEdit: { onOpenStudio(widget) },
            onTogglePiP: { app.toggleMusicPiP(widget: widget) }
        )
        .contextMenu {
            Button {
                app.toggleMusicPiP(widget: widget)
            } label: {
                let isThis = app.musicPiP.isPiPActive && app.activeMusicPiPWidgetID == widget.id
                Label(isThis ? "Tắt PiP nổi" : "Bật PiP nổi bằng widget này", systemImage: isThis ? "pip.exit" : "pip.enter")
            }
            Button {
                onOpenStudio(widget)
            } label: {
                Label("Tùy chỉnh widget", systemImage: "paintbrush")
            }
            Button {
                var copy = widget
                copy.id = UUID().uuidString
                app.upsertMusicWidget(copy)
            } label: {
                Label("Nhân bản widget", systemImage: "plus.square.on.square")
            }
            Divider()
            Button(role: .destructive) {
                app.removeMusicWidget(id: widget.id)
            } label: {
                Label("Xóa widget", systemImage: "trash")
            }
        }
    }

    /// Packs consecutive `.small` widgets side-by-side in 2-column rows while `.medium`/`.large` take full width.
    private func packRows(_ widgets: [MusicWidgetConfig]) -> [[MusicWidgetConfig]] {
        var rows: [[MusicWidgetConfig]] = []
        var pendingSmall: MusicWidgetConfig? = nil
        for w in widgets {
            if w.size == .small {
                if let first = pendingSmall {
                    rows.append([first, w])
                    pendingSmall = nil
                } else {
                    pendingSmall = w
                }
            } else {
                if let first = pendingSmall {
                    rows.append([first])
                    pendingSmall = nil
                }
                rows.append([w])
            }
        }
        if let trailing = pendingSmall {
            rows.append([trailing])
        }
        return rows
    }
}

// MARK: - Native Inset-Grouped Music Widget Customizer Studio Sheet

struct MusicWidgetStudioSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var editingWidget: MusicWidgetConfig?

    @State private var draft: MusicWidgetConfig
    @State private var showAdvanced = false

    private let colorPresets: [String] = [
        "#1D2436", "#0F172A", "#2B193D", "#15322C",
        "#4A1D2B", "#F6EFE2", "#E2E8F0", "#312E81"
    ]
    private let accentPresets: [String] = [
        "#38BDF8", "#F43F5E", "#A855F7", "#10B981",
        "#F59E0B", "#EC4899", "#6366F1", "#14B8A6"
    ]

    init(editingWidget: MusicWidgetConfig? = nil) {
        self.editingWidget = editingWidget
        let initial = editingWidget ?? MusicWidgetConfig(
            family: .musicCard,
            style: .cdCrystal,
            size: .medium,
            surface: .albumTinted,
            accentMode: .albumAuto
        )
        _draft = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Pinned live interactive preview header
                VStack(spacing: 10) {
                    MusicWidgetCardView(
                        config: draft,
                        isPreviewMode: true
                    )
                    .frame(maxWidth: draft.size == .small ? 186 : .infinity)
                    .animation(MeineMotion.quickState, value: draft)

                    Button {
                        HapticTap.medium()
                        app.upsertMusicWidget(draft)
                        app.activeMusicPiPWidgetID = draft.id
                        app.persistSoon()
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 240_000_000)
                            app.startMusicPiP(widget: draft)
                        }
                    } label: {
                        Label("Lưu & Bật PiP nổi ngay", systemImage: "pip.enter")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(MeineButtonStyle(.primary, compact: true))
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .background(.ultraThinMaterial)

                Form {
                    // Section 1: Family (Thẻ nhạc vs Lời đồng bộ)
                    Section("Loại Widget") {
                        Picker("Loại Widget", selection: Binding(
                            get: { draft.family },
                            set: { nextFamily in
                                guard nextFamily != draft.family else { return }
                                HapticTap.selection()
                                let firstStyle = MusicWidgetStyle.styles(for: nextFamily).first ?? .cdCrystal
                                draft.family = nextFamily
                                draft.style = firstStyle
                                if !firstStyle.supportedSizes.contains(draft.size) {
                                    draft.size = firstStyle.defaultSize
                                }
                                if firstStyle.requiresArtwork { draft.showArtwork = true }
                                if firstStyle.requiresTranslation { draft.showTranslation = true }
                            }
                        )) {
                            ForEach(MusicWidgetFamily.allCases) { fam in
                                Text(fam.title).tag(fam)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    // Section 2: Style & Supported Size
                    Section("Mẫu & Kích cỡ") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(MusicWidgetStyle.styles(for: draft.family)) { style in
                                    let selected = draft.style == style
                                    Button {
                                        HapticTap.selection()
                                        draft.style = style
                                        draft.family = style.family
                                        if !style.supportedSizes.contains(draft.size) {
                                            draft.size = style.defaultSize
                                        }
                                        if style.requiresArtwork { draft.showArtwork = true }
                                        if style.requiresTranslation { draft.showTranslation = true }
                                    } label: {
                                        VStack(spacing: 6) {
                                            Image(systemName: style.symbol)
                                                .font(.title3.weight(.semibold))
                                                .foregroundStyle(selected ? Color.contrastingInk(forHex: app.theme.filledAccentColor.toHexString()) : app.theme.filledAccentColor)
                                                .frame(width: 46, height: 46)
                                                .background(
                                                    selected ? app.theme.filledAccentColor : app.theme.filledAccentColor.opacity(0.12),
                                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                )
                                            Text(style.title)
                                                .font(.caption.weight(selected ? .bold : .medium))
                                                .foregroundStyle(selected ? .primary : .secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(minWidth: 68)
                                        .padding(.vertical, 4)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        Text(draft.style.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Picker("Kích cỡ", selection: $draft.size) {
                            ForEach(draft.style.supportedSizes) { sz in
                                Text(sz.title).tag(sz)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    // Section 3: Material Surface
                    Section("Chất liệu bề mặt") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(MusicWidgetSurface.allCases) { surf in
                                    let selected = draft.surface == surf
                                    Button {
                                        HapticTap.selection()
                                        draft.surface = surf
                                    } label: {
                                        VStack(spacing: 5) {
                                            Circle()
                                                .fill(Color(hex: surf.previewHex))
                                                .frame(width: 34, height: 34)
                                                .overlay(
                                                    Circle().strokeBorder(selected ? app.theme.filledAccentColor : Color.primary.opacity(0.18), lineWidth: selected ? 2.5 : 1)
                                                )
                                            Text(surf.title)
                                                .font(.caption2.weight(selected ? .bold : .medium))
                                                .foregroundStyle(selected ? .primary : .secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(minWidth: 58, minHeight: 54)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        if draft.surface == .customColor {
                            HStack(spacing: 10) {
                                ForEach(colorPresets, id: \.self) { hex in
                                    Button {
                                        HapticTap.selection()
                                        draft.customTintHex = hex
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 28, height: 28)
                                            .overlay(
                                                Circle().strokeBorder(draft.customTintHex == hex ? app.theme.filledAccentColor : Color.primary.opacity(0.2), lineWidth: draft.customTintHex == hex ? 2.5 : 1)
                                            )
                                            .frame(width: 36, height: 36)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Section 4: Context-Aware Display Options
                    Section("Hiển thị") {
                        if !draft.style.requiresArtwork {
                            Toggle("Hiện ảnh bìa", isOn: $draft.showArtwork)
                        }
                        if draft.family == .musicCard {
                            Toggle("Nút điều khiển nhạc", isOn: $draft.showControls)
                            Toggle("Nhãn chất lượng (320k/FLAC)", isOn: $draft.showQualityBadge)
                        }
                        if draft.size != .small || draft.family == .musicCard {
                            Toggle("Thanh tiến độ bài hát", isOn: $draft.showProgress)
                        }
                        if draft.style.supportsSpinAnimation {
                            Toggle("Hiệu ứng xoay đĩa / cuộn băng", isOn: $draft.animateSpin)
                        }
                        if draft.family == .timeSyncedLyrics && !draft.style.requiresTranslation {
                            Toggle("Hiện bản dịch song ngữ", isOn: $draft.showTranslation)
                        }
                    }

                    // Progressive Disclosure: Advanced Customization
                    Section {
                        DisclosureGroup("Tùy biến nâng cao", isExpanded: $showAdvanced) {
                            Picker("Màu nhấn", selection: $draft.accentMode) {
                                ForEach(MusicWidgetAccentMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            if draft.accentMode == .custom {
                                HStack(spacing: 8) {
                                    ForEach(accentPresets, id: \.self) { hex in
                                        Button {
                                            HapticTap.selection()
                                            draft.customAccentHex = hex
                                        } label: {
                                            Circle()
                                                .fill(Color(hex: hex))
                                                .frame(width: 26, height: 26)
                                                .overlay(
                                                    Circle().strokeBorder(draft.customAccentHex == hex ? Color.primary : Color.clear, lineWidth: 2)
                                                )
                                                .frame(width: 34, height: 34)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            Picker("Phông chữ", selection: $draft.fontStyle) {
                                ForEach(MusicWidgetFontStyle.allCases) { f in
                                    Text(f.title).tag(f)
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Bo góc")
                                    Spacer()
                                    Text("\(Int(draft.cornerRadius)) pt")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: $draft.cornerRadius, in: 12...32, step: 2)
                            }

                            if draft.family == .timeSyncedLyrics {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("Cỡ chữ lời bài hát")
                                        Spacer()
                                        Text("\(Int((draft.lyricFontScale * 100).rounded()))%")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    Slider(value: $draft.lyricFontScale, in: 0.85...1.35, step: 0.05)
                                }
                            }
                        }
                    }

                    // Manage existing saved widgets right inside Studio
                    if !app.musicWidgets.isEmpty {
                        Section("Widget đang ghim (\(app.musicWidgets.count))") {
                            ForEach(app.musicWidgets) { item in
                                HStack(spacing: 10) {
                                    Image(systemName: item.style.symbol)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .frame(width: 26)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(item.style.title) · \(item.size.title)")
                                            .font(.subheadline.weight(.semibold))
                                        Text("\(item.family.title) · \(item.surface.title)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if app.activeMusicPiPWidgetID == item.id && app.musicPiP.isPiPActive {
                                        Text("PiP")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(app.theme.filledAccentColor, in: Capsule())
                                    }
                                    Button("Sửa") {
                                        HapticTap.selection()
                                        draft = item
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.borderless)
                                }
                            }
                            .onDelete { offsets in
                                for idx in offsets where app.musicWidgets.indices.contains(idx) {
                                    app.removeMusicWidget(id: app.musicWidgets[idx].id)
                                }
                            }
                            .onMove { from, to in
                                app.moveMusicWidgets(from: from, to: to)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            }
            .navigationTitle("Tùy chỉnh Widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        HapticTap.light()
                        app.upsertMusicWidget(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
