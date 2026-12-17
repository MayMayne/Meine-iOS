import Accelerate
import AVFoundation
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import Photos
import SwiftUI
import UIKit

// MARK: - Sendable Color Helper (Hex <-> CGColor / SwiftUI Color)

struct LyricsVideoRGBA: Codable, Hashable, Equatable, Sendable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1.0

    init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = min(max(r, 0), 1)
        self.g = min(max(g, 0), 1)
        self.b = min(max(b, 0), 1)
        self.a = min(max(a, 0), 1)
    }

    init(hex: String, alpha: Double = 1.0) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        var val: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&val)
        if cleaned.count == 8 {
            self.r = Double((val >> 24) & 0xFF) / 255.0
            self.g = Double((val >> 16) & 0xFF) / 255.0
            self.b = Double((val >> 8) & 0xFF) / 255.0
            self.a = Double(val & 0xFF) / 255.0
        } else {
            self.r = Double((val >> 16) & 0xFF) / 255.0
            self.g = Double((val >> 8) & 0xFF) / 255.0
            self.b = Double(val & 0xFF) / 255.0
            self.a = alpha
        }
    }

    init(color: Color) {
        let ui = UIColor(color)
        var rr: CGFloat = 1, gg: CGFloat = 1, bb: CGFloat = 1, aa: CGFloat = 1
        if ui.getRed(&rr, green: &gg, blue: &bb, alpha: &aa) {
            self.r = Double(rr); self.g = Double(gg); self.b = Double(bb); self.a = Double(aa)
        } else {
            self.r = 1; self.g = 1; self.b = 1; self.a = 1
        }
    }

    func withAlpha(_ alpha: Double) -> LyricsVideoRGBA {
        LyricsVideoRGBA(r: r, g: g, b: b, a: min(max(alpha, 0), 1))
    }

    var cgColor: CGColor {
        CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [CGFloat(r), CGFloat(g), CGFloat(b), CGFloat(a)])
            ?? UIColor.white.cgColor
    }

    var uiColor: UIColor {
        UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    var hexString: String {
        String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }
}

// MARK: - Lyrics Video Studio Project Models

enum LyricsVideoResolution: String, CaseIterable, Identifiable, Codable, Sendable {
    case hd720
    case fhd1080

    var id: String { rawValue }
    var title: String { self == .hd720 ? "720p HD" : "1080p Full HD" }
    var shortSide: Int { self == .hd720 ? 720 : 1080 }
    var videoBitrate: Int { self == .hd720 ? 6_000_000 : 11_000_000 }
}

enum LyricsVideoAspect: String, CaseIterable, Identifiable, Codable, Sendable {
    case story9x16
    case post4x5
    case feed1x1
    case wide16x9

    var id: String { rawValue }

    var title: String {
        switch self {
        case .story9x16: return "9:16"
        case .post4x5: return "4:5"
        case .feed1x1: return "1:1"
        case .wide16x9: return "16:9"
        }
    }

    var subtitle: String {
        switch self {
        case .story9x16: return "Reels · TikTok"
        case .post4x5: return "Bài đăng dọc"
        case .feed1x1: return "Vuông"
        case .wide16x9: return "YouTube"
        }
    }

    var ratio: CGFloat {
        switch self {
        case .story9x16: return 9.0 / 16.0
        case .post4x5: return 4.0 / 5.0
        case .feed1x1: return 1.0
        case .wide16x9: return 16.0 / 9.0
        }
    }

    /// Always returns even dimensions for H.264 encoder compatibility.
    func pixelSize(for resolution: LyricsVideoResolution) -> CGSize {
        let s = resolution.shortSide
        let w: Int
        let h: Int
        switch self {
        case .story9x16: w = s; h = (s * 16) / 9
        case .post4x5: w = s; h = (s * 5) / 4
        case .feed1x1: w = s; h = s
        case .wide16x9: w = (s * 16) / 9; h = s
        }
        return CGSize(width: w & ~1, height: h & ~1)
    }
}

enum LyricsVideoBackgroundMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case userMedia
    case artworkBlur
    case gradient
    case solidOLED

    var id: String { rawValue }
    var title: String {
        switch self {
        case .userMedia: return "Ảnh / Video"
        case .artworkBlur: return "Ảnh bìa mờ"
        case .gradient: return "Gradient"
        case .solidOLED: return "Đen OLED"
        }
    }
    var symbol: String {
        switch self {
        case .userMedia: return "photo.on.rectangle.angled"
        case .artworkBlur: return "music.note"
        case .gradient: return "circle.lefthalf.filled"
        case .solidOLED: return "moon.fill"
        }
    }
}

enum LyricsVideoBackgroundMotion: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case kenBurns
    case gentleDrift
    case beatPulse

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Tĩnh"
        case .kenBurns: return "Thu phóng chậm"
        case .gentleDrift: return "Trôi nhẹ"
        case .beatPulse: return "Nhịp bass"
        }
    }
}

enum LyricsVideoBackgroundFit: String, CaseIterable, Identifiable, Codable, Sendable {
    case fill
    case fit

    var id: String { rawValue }
    var title: String { self == .fill ? "Lấp đầy" : "Vừa khung" }
}

enum LyricsVideoLayoutPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case centerSpotlight
    case scrollingThreeLine
    case karaokeDualLine
    case cinemaBottom
    case minimalTop
    case bilingualFocus

    var id: String { rawValue }
    var title: String {
        switch self {
        case .centerSpotlight: return "Tâm điểm"
        case .scrollingThreeLine: return "Cuộn 3 dòng"
        case .karaokeDualLine: return "Karaoke 2 dòng"
        case .cinemaBottom: return "Phụ đề dưới"
        case .minimalTop: return "Tối giản trên"
        case .bilingualFocus: return "Song ngữ"
        }
    }
    var symbol: String {
        switch self {
        case .centerSpotlight: return "text.aligncenter"
        case .scrollingThreeLine: return "list.bullet"
        case .karaokeDualLine: return "rectangle.split.1x2"
        case .cinemaBottom: return "captions.bubble"
        case .minimalTop: return "align.vertical.top"
        case .bilingualFocus: return "character.book.closed"
        }
    }
}

enum LyricsVideoMotionStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case appleGlow
    case karaokeSweep
    case spotifyFlow
    case cinemaFade
    case typewriter
    case waveBounce
    case editorialSerif

    var id: String { rawValue }
    var title: String {
        switch self {
        case .appleGlow: return "Apple Glow"
        case .karaokeSweep: return "Karaoke Quét"
        case .spotifyFlow: return "Spotify Mượt"
        case .cinemaFade: return "Điện ảnh"
        case .typewriter: return "Đánh máy"
        case .waveBounce: return "Nảy nhịp"
        case .editorialSerif: return "Tạp chí"
        }
    }
    var symbol: String {
        switch self {
        case .appleGlow: return "wand.and.rays"
        case .karaokeSweep: return "sparkles.tv"
        case .spotifyFlow: return "waveform"
        case .cinemaFade: return "film"
        case .typewriter: return "character.cursor.ibeam"
        case .waveBounce: return "waveform.path"
        case .editorialSerif: return "text.book.closed"
        }
    }
}

enum LyricsVideoAlignment: String, CaseIterable, Identifiable, Codable, Sendable {
    case leading
    case center
    case trailing

    var id: String { rawValue }
    var title: String {
        switch self {
        case .leading: return "Trái"
        case .center: return "Giữa"
        case .trailing: return "Phải"
        }
    }
    var symbol: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .trailing: return "text.alignright"
        }
    }
    var ctAlignment: CTTextAlignment {
        switch self {
        case .leading: return .left
        case .center: return .center
        case .trailing: return .right
        }
    }
}

struct LyricsVideoMediaClip: Identifiable, Hashable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case image
        case video
    }
    var id: UUID = UUID()
    var kind: Kind
    var fileURL: URL
    var duration: Double = 4.5
    var naturalDuration: Double = 4.5
}

struct LyricsVideoFontStyle: Codable, Hashable, Equatable, Sendable {
    var fontChoice: String = "BeVietnamPro-Bold"
    /// Point size normalized against a 720px reference short side.
    var fontSize: Double = 44
    var weight: Double = 700
    var isItalic: Bool = false
    var isUppercase: Bool = false
    var tracking: Double = -0.4
    var lineSpacing: Double = 10
    var strokeWidth: Double = 0
    var shadowRadius: Double = 8
}

struct LyricsVideoLineOverride: Codable, Hashable, Equatable, Sendable {
    var fontChoice: String?
    var fontSize: Double?
    var weight: Double?
    var isItalic: Bool?
    var isUppercase: Bool?
    var tracking: Double?
    var strokeWidth: Double?
    var activeColor: LyricsVideoRGBA?
    var accentColor: LyricsVideoRGBA?

    var isEmpty: Bool {
        fontChoice == nil && fontSize == nil && weight == nil && isItalic == nil
            && isUppercase == nil && tracking == nil && strokeWidth == nil
            && activeColor == nil && accentColor == nil
    }
}

struct LyricsVideoColorPalette: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let active: LyricsVideoRGBA
    let inactive: LyricsVideoRGBA
    let accent: LyricsVideoRGBA
    let stroke: LyricsVideoRGBA
    let shadow: LyricsVideoRGBA
    let tint: LyricsVideoRGBA
    let bgTop: LyricsVideoRGBA
    let bgBottom: LyricsVideoRGBA

    static let presets: [LyricsVideoColorPalette] = [
        .init(id: "snow", name: "Bạch Tuyết", active: .init(hex: "#FFFFFF"), inactive: .init(hex: "#FFFFFF", alpha: 0.45), accent: .init(hex: "#8ECAE6"), stroke: .init(hex: "#000000"), shadow: .init(hex: "#000000", alpha: 0.65), tint: .init(hex: "#000000", alpha: 0.0), bgTop: .init(hex: "#16222E"), bgBottom: .init(hex: "#090E14")),
        .init(id: "sunset", name: "Hoàng Hôn", active: .init(hex: "#FFF7ED"), inactive: .init(hex: "#FDE68A", alpha: 0.42), accent: .init(hex: "#F59E0B"), stroke: .init(hex: "#2B1105"), shadow: .init(hex: "#1C0A00", alpha: 0.72), tint: .init(hex: "#7C2D12", alpha: 0.20), bgTop: .init(hex: "#451A03"), bgBottom: .init(hex: "#0F0704")),
        .init(id: "ice", name: "Xanh Băng", active: .init(hex: "#F0F9FF"), inactive: .init(hex: "#BAE6FD", alpha: 0.42), accent: .init(hex: "#38BDF8"), stroke: .init(hex: "#082F49"), shadow: .init(hex: "#020617", alpha: 0.72), tint: .init(hex: "#0C4A6E", alpha: 0.18), bgTop: .init(hex: "#0C2D48"), bgBottom: .init(hex: "#040D16")),
        .init(id: "rose", name: "Hồng Đào", active: .init(hex: "#FFF1F2"), inactive: .init(hex: "#FECDD3", alpha: 0.44), accent: .init(hex: "#FB7185"), stroke: .init(hex: "#4C0519"), shadow: .init(hex: "#1F030B", alpha: 0.70), tint: .init(hex: "#881337", alpha: 0.18), bgTop: .init(hex: "#4A1228"), bgBottom: .init(hex: "#12060B")),
        .init(id: "emerald", name: "Cẩm Thạch", active: .init(hex: "#ECFDF5"), inactive: .init(hex: "#A7F3D0", alpha: 0.42), accent: .init(hex: "#34D399"), stroke: .init(hex: "#022C22"), shadow: .init(hex: "#011611", alpha: 0.70), tint: .init(hex: "#064E3B", alpha: 0.18), bgTop: .init(hex: "#0A362A"), bgBottom: .init(hex: "#030F0C")),
        .init(id: "neon", name: "Tím Neon", active: .init(hex: "#FAF5FF"), inactive: .init(hex: "#DDD6FE", alpha: 0.42), accent: .init(hex: "#C084FC"), stroke: .init(hex: "#2E1065"), shadow: .init(hex: "#120529", alpha: 0.78), tint: .init(hex: "#4C1D95", alpha: 0.22), bgTop: .init(hex: "#2E1065"), bgBottom: .init(hex: "#0A0416")),
        .init(id: "paper", name: "Giấy Ấm", active: .init(hex: "#1C1917"), inactive: .init(hex: "#44403C", alpha: 0.48), accent: .init(hex: "#B45309"), stroke: .init(hex: "#FAFAF9"), shadow: .init(hex: "#000000", alpha: 0.14), tint: .init(hex: "#F5F0E6", alpha: 0.12), bgTop: .init(hex: "#F5EFE6"), bgBottom: .init(hex: "#E6DAC8")),
        .init(id: "cinema", name: "Điện Ảnh", active: .init(hex: "#FDE047"), inactive: .init(hex: "#FFFFFF", alpha: 0.50), accent: .init(hex: "#FACC15"), stroke: .init(hex: "#000000"), shadow: .init(hex: "#000000", alpha: 0.85), tint: .init(hex: "#000000", alpha: 0.10), bgTop: .init(hex: "#18181B"), bgBottom: .init(hex: "#050507"))
    ]
}

struct LyricsVideoProject: Equatable, Sendable {
    var aspect: LyricsVideoAspect = .story9x16
    var resolution: LyricsVideoResolution = .fhd1080
    var fps: Int32 = 30

    // Background
    var backgroundMode: LyricsVideoBackgroundMode = .artworkBlur
    var mediaClips: [LyricsVideoMediaClip] = []
    var backgroundMotion: LyricsVideoBackgroundMotion = .kenBurns
    var backgroundFit: LyricsVideoBackgroundFit = .fill
    var backgroundBlur: Double = 14         // 0...32
    var backgroundDim: Double = 0.42        // 0...0.85
    var vignetteStrength: Double = 0.45     // 0...1.0
    var tintColor: LyricsVideoRGBA = .init(hex: "#000000", alpha: 0.0)
    var gradientTop: LyricsVideoRGBA = .init(hex: "#16222E")
    var gradientBottom: LyricsVideoRGBA = .init(hex: "#090E14")

    // Layout
    var layoutPreset: LyricsVideoLayoutPreset = .scrollingThreeLine
    var alignment: LyricsVideoAlignment = .center
    /// Normalized anchor position (0.5, 0.5 = exact center).
    var offsetX: Double = 0.0               // -0.30 ... 0.30
    var offsetY: Double = 0.0               // -0.35 ... 0.35
    var showTrackInfo: Bool = true
    var showVisualizer: Bool = true
    var showTranslation: Bool = true

    // Typography (Global + Translation + Title + Per-Line Overrides)
    var baseFont: LyricsVideoFontStyle = LyricsVideoFontStyle()
    var titleFontChoice: String = "BeVietnamPro-Bold"
    var translationFontChoice: String = "BeVietnamPro-Bold"
    var lineOverrides: [Int: LyricsVideoLineOverride] = [:]

    // Colors
    var activeColor: LyricsVideoRGBA = .init(hex: "#FFFFFF")
    var inactiveColor: LyricsVideoRGBA = .init(hex: "#FFFFFF", alpha: 0.45)
    var accentColor: LyricsVideoRGBA = .init(hex: "#8ECAE6")
    var strokeColor: LyricsVideoRGBA = .init(hex: "#000000")
    var shadowColor: LyricsVideoRGBA = .init(hex: "#000000", alpha: 0.65)

    // Motion & Audio
    var motionStyle: LyricsVideoMotionStyle = .appleGlow
    var vocalRemovalEnabled: Bool = false
    var vocalRemovalStrength: Float = 0.85
    var vocalRemovalPreserveBass: Bool = true
    var lyricTimeOffset: Double = 0

    // Optional trim (nil end = full track)
    var useTrim: Bool = false
    var trimStart: Double = 0
    var trimEnd: Double? = nil

    func effectiveFontStyle(forLineID id: Int) -> LyricsVideoFontStyle {
        guard let ov = lineOverrides[id], !ov.isEmpty else { return baseFont }
        var s = baseFont
        if let v = ov.fontChoice { s.fontChoice = v }
        if let v = ov.fontSize { s.fontSize = v }
        if let v = ov.weight { s.weight = v }
        if let v = ov.isItalic { s.isItalic = v }
        if let v = ov.isUppercase { s.isUppercase = v }
        if let v = ov.tracking { s.tracking = v }
        if let v = ov.strokeWidth { s.strokeWidth = v }
        return s
    }

    func effectiveActiveColor(forLineID id: Int) -> LyricsVideoRGBA {
        lineOverrides[id]?.activeColor ?? activeColor
    }

    func effectiveAccentColor(forLineID id: Int) -> LyricsVideoRGBA {
        lineOverrides[id]?.accentColor ?? accentColor
    }

    mutating func applyPalette(_ p: LyricsVideoColorPalette) {
        activeColor = p.active
        inactiveColor = p.inactive
        accentColor = p.accent
        strokeColor = p.stroke
        shadowColor = p.shadow
        tintColor = p.tint
        gradientTop = p.bgTop
        gradientBottom = p.bgBottom
        if p.id == "paper" {
            backgroundDim = min(backgroundDim, 0.08)
            vignetteStrength = min(vignetteStrength, 0.12)
        }
    }

    func effectiveClipRange(trackDuration: Double) -> (start: Double, end: Double) {
        let dur = max(1.0, trackDuration)
        guard useTrim else { return (0, dur) }
        let s = min(max(0, trimStart), max(0, dur - 1.0))
        let rawE = trimEnd ?? dur
        let e = min(dur, max(s + 1.0, rawE))
        return (s, e)
    }

    func clipIndexAndLocalTime(at elapsed: Double) -> (index: Int, nextIndex: Int?, localTime: Double, crossfade: Double)? {
        guard !mediaClips.isEmpty else { return nil }
        let durations = mediaClips.map { max(1.0, $0.duration) }
        let total = durations.reduce(0, +)
        guard total > 0 else { return nil }
        let wrapped = elapsed.truncatingRemainder(dividingBy: total)
        let t = wrapped < 0 ? wrapped + total : wrapped
        var acc: Double = 0
        let fadeDur: Double = mediaClips.count > 1 ? 0.45 : 0
        for i in mediaClips.indices {
            let d = durations[i]
            if t < acc + d || i == mediaClips.count - 1 {
                let local = max(0, t - acc)
                let remaining = (acc + d) - t
                if fadeDur > 0 && remaining < fadeDur {
                    let next = (i + 1) % mediaClips.count
                    let cf = min(1, max(0, 1.0 - remaining / fadeDur))
                    return (i, next, local, cf)
                }
                return (i, nil, local, 0)
            }
            acc += d
        }
        return (0, nil, 0, 0)
    }
}

// MARK: - Shared WYSIWYG CoreGraphics + CoreText Frame Renderer

enum LyricsVideoFrameRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static func activeLineIndex(at time: Double, in lines: [LyricLine], syncMode: LyricSyncMode) -> Int {
        guard !lines.isEmpty else { return -1 }
        if syncMode == .unsynced { return 0 }
        var lo = 0
        var hi = lines.count - 1
        var best = -1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if lines[mid].time <= time + 0.04 {
                best = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return best
    }

    static func makeBlurredImage(_ image: CGImage, radius: Double, targetSize: CGSize) -> CGImage? {
        guard radius > 0.5 else { return image }
        let ci = CIImage(cgImage: image)
        let scale = max(targetSize.width / max(1, ci.extent.width), targetSize.height / max(1, ci.extent.height), 0.25)
        let down = ci.transformed(by: CGAffineTransform(scaleX: min(1.0, scale), y: min(1.0, scale)))
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return image }
        filter.setValue(down.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(radius * Double(min(1.0, scale)) * 1.4, forKey: kCIInputRadiusKey)
        guard let out = filter.outputImage?.cropped(to: down.extent) else { return image }
        return ciContext.createCGImage(out, from: down.extent)
    }

    static func downsampleImage(at url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixel)
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    static func renderPreviewImage(
        size: CGSize,
        time: Double,
        duration: Double,
        project: LyricsVideoProject,
        lines: [LyricLine],
        syncMode: LyricSyncMode,
        translations: [Int: String],
        title: String,
        artist: String,
        primaryBackground: CGImage?,
        nextBackground: CGImage?,
        crossfade: Double,
        artwork: CGImage?,
        audioEnergy: Double
    ) -> UIImage? {
        let w = max(64, Int(size.width))
        let h = max(64, Int(size.height))
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        renderFrame(
            into: ctx,
            size: CGSize(width: w, height: h),
            time: time,
            duration: duration,
            project: project,
            lines: lines,
            syncMode: syncMode,
            translations: translations,
            title: title,
            artist: artist,
            primaryBackground: primaryBackground,
            nextBackground: nextBackground,
            crossfade: crossfade,
            artwork: artwork,
            audioEnergy: audioEnergy
        )
        guard let cg = ctx.makeImage() else { return nil }
        return UIImage(cgImage: cg)
    }

    static func renderFrame(
        into ctx: CGContext,
        size: CGSize,
        time: Double,
        duration: Double,
        project: LyricsVideoProject,
        lines: [LyricLine],
        syncMode: LyricSyncMode,
        translations: [Int: String],
        title: String,
        artist: String,
        primaryBackground: CGImage?,
        nextBackground: CGImage?,
        crossfade: Double,
        artwork: CGImage?,
        audioEnergy: Double
    ) {
        let shortSide = min(size.width, size.height)
        let scale = shortSide / 720.0
        let rect = CGRect(origin: .zero, size: size)
        let lyricTime = time + project.lyricTimeOffset

        ctx.saveGState()
        // Flip into top-left UIKit coordinates
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high

        // 1) Base background fill / gradient
        drawBaseGradient(into: ctx, rect: rect, project: project)

        // 2) Photo / video / blurred artwork background with subtle motion
        if project.backgroundMode == .userMedia || project.backgroundMode == .artworkBlur {
            if let bg = primaryBackground {
                drawBackgroundImage(bg, into: ctx, rect: rect, fit: project.backgroundFit, motion: project.backgroundMotion, time: time, duration: duration, energy: audioEnergy, alpha: 1.0)
            }
            if let nextBG = nextBackground, crossfade > 0.005 {
                drawBackgroundImage(nextBG, into: ctx, rect: rect, fit: project.backgroundFit, motion: project.backgroundMotion, time: time, duration: duration, energy: audioEnergy, alpha: crossfade)
            }
        }

        // 3) Dim scrim + color tint + vignette
        if project.backgroundDim > 0.005 {
            ctx.setFillColor(LyricsVideoRGBA(r: 0, g: 0, b: 0, a: project.backgroundDim).cgColor)
            ctx.fill(rect)
        }
        if project.tintColor.a > 0.005 {
            ctx.setFillColor(project.tintColor.cgColor)
            ctx.fill(rect)
        }
        if project.vignetteStrength > 0.01 {
            drawVignette(into: ctx, rect: rect, strength: project.vignetteStrength)
        }

        // 4) Optional track header (artwork + title + artist)
        if project.showTrackInfo {
            drawTrackInfo(into: ctx, size: size, scale: scale, project: project, title: title, artist: artist, artwork: artwork)
        }

        // 5) Optional minimalist audio visualizer bars
        if project.showVisualizer {
            drawVisualizer(into: ctx, size: size, scale: scale, project: project, time: time, energy: audioEnergy)
        }

        // 6) Synced lyrics block (sequential per-line / per-word sweep — never vertical rectangle cut!)
        drawLyrics(
            into: ctx,
            size: size,
            scale: scale,
            lyricTime: lyricTime,
            duration: duration,
            project: project,
            lines: lines,
            syncMode: syncMode,
            translations: translations
        )

        ctx.restoreGState()
    }

    private static func drawBaseGradient(into ctx: CGContext, rect: CGRect, project: LyricsVideoProject) {
        if project.backgroundMode == .solidOLED {
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(rect)
            return
        }
        let colors = [project.gradientTop.cgColor, project.gradientBottom.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: rect.midX, y: 0), end: CGPoint(x: rect.midX, y: rect.height), options: [])
        } else {
            ctx.setFillColor(project.gradientBottom.cgColor)
            ctx.fill(rect)
        }
    }

    private static func drawBackgroundImage(
        _ cg: CGImage,
        into ctx: CGContext,
        rect: CGRect,
        fit: LyricsVideoBackgroundFit,
        motion: LyricsVideoBackgroundMotion,
        time: Double,
        duration: Double,
        energy: Double,
        alpha: Double
    ) {
        let iw = CGFloat(max(1, cg.width))
        let ih = CGFloat(max(1, cg.height))
        let baseScale: CGFloat = (fit == .fill)
            ? max(rect.width / iw, rect.height / ih)
            : min(rect.width / iw, rect.height / ih)
        var extraScale: CGFloat = 1.0
        var tx: CGFloat = 0
        var ty: CGFloat = 0
        let normT = duration > 0 ? min(1, max(0, time / duration)) : 0
        switch motion {
        case .none:
            break
        case .kenBurns:
            extraScale = 1.0 + CGFloat(0.10 * sin(normT * .pi * 2.0 * max(1, round(duration / 18.0)) * 0.5 + normT * 0.6))
            extraScale = max(1.02, min(1.14, 1.02 + CGFloat(0.10 * (0.5 - 0.5 * cos(time * 0.22)))))
            tx = CGFloat(sin(time * 0.14)) * rect.width * 0.018
            ty = CGFloat(cos(time * 0.11)) * rect.height * 0.014
        case .gentleDrift:
            extraScale = 1.08
            tx = CGFloat(sin(time * 0.28)) * rect.width * 0.025
            ty = CGFloat(cos(time * 0.19)) * rect.height * 0.018
        case .beatPulse:
            extraScale = 1.03 + CGFloat(min(1, max(0, energy))) * 0.045
        }
        let drawW = iw * baseScale * extraScale
        let drawH = ih * baseScale * extraScale
        let drawRect = CGRect(x: rect.midX - drawW * 0.5 + tx, y: rect.midY - drawH * 0.5 + ty, width: drawW, height: drawH)

        ctx.saveGState()
        ctx.setAlpha(CGFloat(alpha))
        ctx.clip(to: rect)
        // Flip locally so CGImage draws right-side up in our top-left flipped coordinate space
        ctx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: drawRect)
        ctx.restoreGState()
    }

    private static func drawVignette(into ctx: CGContext, rect: CGRect, strength: Double) {
        let colors = [
            LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0).cgColor,
            LyricsVideoRGBA(r: 0, g: 0, b: 0, a: strength * 0.72).cgColor
        ] as CFArray
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let inner = min(rect.width, rect.height) * 0.28
        let outer = hypot(rect.width, rect.height) * 0.56
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: inner, endCenter: center, endRadius: outer, options: [.drawsAfterEndLocation])
        }
    }

    private static func drawTrackInfo(
        into ctx: CGContext,
        size: CGSize,
        scale: CGFloat,
        project: LyricsVideoProject,
        title: String,
        artist: String,
        artwork: CGImage?
    ) {
        let placeBottom = (project.layoutPreset == .minimalTop)
        let padX = 36 * scale
        let artSize: CGFloat = (project.aspect == .wide16x9 ? 54 : 64) * scale
        let yTop = placeBottom ? (size.height - artSize - 44 * scale) : (48 * scale)
        let textX = artwork != nil ? (padX + artSize + 14 * scale) : padX
        let maxTextW = size.width - textX - padX

        if let art = artwork {
            let artRect = CGRect(x: padX, y: yTop, width: artSize, height: artSize)
            ctx.saveGState()
            let path = UIBezierPath(roundedRect: artRect, cornerRadius: 12 * scale).cgPath
            ctx.addPath(path)
            ctx.clip()
            ctx.translateBy(x: 0, y: artRect.minY + artRect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(art, in: artRect)
            ctx.restoreGState()

            ctx.saveGState()
            ctx.setStrokeColor(project.activeColor.withAlpha(0.22).cgColor)
            ctx.setLineWidth(max(1, 1.2 * scale))
            ctx.addPath(path)
            ctx.strokePath()
            ctx.restoreGState()
        }

        let titleFont = CustomFontManager.resolvedStudioUIFont(choice: project.titleFontChoice, size: 22 * scale, weight: 700)
        let artistFont = CustomFontManager.resolvedStudioUIFont(choice: project.titleFontChoice, size: 17 * scale, weight: 500)
        let titleAttr = NSAttributedString(string: title, attributes: [
            .font: titleFont,
            .foregroundColor: project.activeColor.uiColor
        ])
        let artistAttr = NSAttributedString(string: artist, attributes: [
            .font: artistFont,
            .foregroundColor: project.activeColor.withAlpha(0.72).uiColor
        ])
        let tLine = CTLineCreateWithAttributedString(titleAttr)
        let aLine = CTLineCreateWithAttributedString(artistAttr)
        let truncToken = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: titleFont, .foregroundColor: project.activeColor.uiColor]))
        let tDrawn = CTLineCreateTruncatedLine(tLine, Double(maxTextW), .end, truncToken) ?? tLine
        let aDrawn = CTLineCreateTruncatedLine(aLine, Double(maxTextW), .end, truncToken) ?? aLine

        drawCTLine(tDrawn, at: CGPoint(x: textX, y: yTop + artSize * 0.44), into: ctx, shadow: project.shadowColor.withAlpha(0.45), shadowRadius: 4 * scale)
        drawCTLine(aDrawn, at: CGPoint(x: textX, y: yTop + artSize * 0.80), into: ctx, shadow: project.shadowColor.withAlpha(0.35), shadowRadius: 3 * scale)
    }

    private static func drawVisualizer(
        into ctx: CGContext,
        size: CGSize,
        scale: CGFloat,
        project: LyricsVideoProject,
        time: Double,
        energy: Double
    ) {
        let bars = 22
        let barW = 4.2 * scale
        let gap = 5.5 * scale
        let totalW = CGFloat(bars) * barW + CGFloat(bars - 1) * gap
        let startX = (size.width - totalW) * 0.5
        let baseY = (project.layoutPreset == .cinemaBottom) ? (size.height - 32 * scale) : (size.height - 54 * scale)
        let maxH = 34 * scale
        let e = min(1.0, max(0.14, energy))

        ctx.saveGState()
        for i in 0..<bars {
            let norm = Double(i) / Double(bars - 1)
            let arch = sin(norm * .pi)
            let wave = 0.5 + 0.5 * sin(time * (5.2 + Double(i % 5) * 0.9) + Double(i) * 0.55)
            let h = max(4 * scale, maxH * CGFloat(arch * (0.28 + 0.72 * wave) * e))
            let x = startX + CGFloat(i) * (barW + gap)
            let r = CGRect(x: x, y: baseY - h * 0.5, width: barW, height: h)
            let alpha = 0.42 + 0.50 * arch
            ctx.setFillColor(project.accentColor.withAlpha(alpha).cgColor)
            let p = UIBezierPath(roundedRect: r, cornerRadius: barW * 0.5).cgPath
            ctx.addPath(p)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    private static func drawLyrics(
        into ctx: CGContext,
        size: CGSize,
        scale: CGFloat,
        lyricTime: Double,
        duration: Double,
        project: LyricsVideoProject,
        lines: [LyricLine],
        syncMode: LyricSyncMode,
        translations: [Int: String]
    ) {
        guard !lines.isEmpty else {
            // Subtle placeholder when track has no lyrics yet
            let font = CustomFontManager.resolvedStudioUIFont(choice: project.baseFont.fontChoice, size: 28 * scale, weight: 600)
            let attr = NSAttributedString(string: "Chưa có lời bài hát", attributes: [.font: font, .foregroundColor: project.inactiveColor.uiColor])
            let l = CTLineCreateWithAttributedString(attr)
            let bounds = CTLineGetBoundsWithOptions(l, [])
            drawCTLine(l, at: CGPoint(x: size.width * 0.5 - bounds.width * 0.5, y: size.height * 0.5), into: ctx, shadow: nil, shadowRadius: 0)
            return
        }

        let activeIdx = activeLineIndex(at: lyricTime, in: lines, syncMode: syncMode)
        let currentIdx = max(0, min(lines.count - 1, activeIdx < 0 ? 0 : activeIdx))
        let maxTextW = size.width * (project.aspect == .wide16x9 ? 0.78 : 0.84)
        let baseAnchorY: CGFloat = {
            switch project.layoutPreset {
            case .centerSpotlight, .scrollingThreeLine, .bilingualFocus: return size.height * 0.50
            case .karaokeDualLine: return size.height * 0.68
            case .cinemaBottom: return size.height * 0.78
            case .minimalTop: return size.height * 0.30
            }
        }()
        let centerX = size.width * 0.5 + CGFloat(project.offsetX) * size.width
        let anchorY = baseAnchorY + CGFloat(project.offsetY) * size.height
        let boxLeft = centerX - maxTextW * 0.5

        // Build active + neighbor indices depending on layout preset
        let indicesToDraw: [(idx: Int, role: Int)] // role: -1 past, 0 active, +1 next, +2 next2
        switch project.layoutPreset {
        case .centerSpotlight, .cinemaBottom, .minimalTop, .bilingualFocus:
            indicesToDraw = [(currentIdx, 0)]
        case .karaokeDualLine:
            if currentIdx + 1 < lines.count {
                indicesToDraw = [(currentIdx, 0), (currentIdx + 1, 1)]
            } else {
                indicesToDraw = [(currentIdx, 0)]
            }
        case .scrollingThreeLine:
            var list: [(Int, Int)] = []
            if currentIdx - 1 >= 0 && activeIdx >= 0 { list.append((currentIdx - 1, -1)) }
            list.append((currentIdx, 0))
            if currentIdx + 1 < lines.count { list.append((currentIdx + 1, 1)) }
            if currentIdx + 2 < lines.count { list.append((currentIdx + 2, 2)) }
            indicesToDraw = list
        }

        let activeLine = lines[currentIdx]
        let nextStart = (currentIdx + 1 < lines.count) ? lines[currentIdx + 1].time : max(activeLine.time + 2.5, duration)
        let lineEnd = activeLine.endTime.map { max(activeLine.time + 0.15, $0) } ?? max(activeLine.time + 0.25, nextStart)
        let lineDur = max(0.20, lineEnd - activeLine.time)
        let elapsed = activeIdx >= 0 ? max(0, lyricTime - activeLine.time) : 0
        let lineProgress = min(1.0, max(0.0, elapsed / lineDur))

        // Measure heights of rendered rows so active line stays anchored cleanly
        struct MeasuredRow {
            let idx: Int
            let role: Int
            let text: String
            let ctLines: [CTLine]
            let font: UIFont
            let lineHeight: CGFloat
            let totalHeight: CGFloat
            let style: LyricsVideoFontStyle
            let translationCTLines: [CTLine]
            let translationHeight: CGFloat
        }

        let rows: [MeasuredRow] = indicesToDraw.map { entry in
            let l = lines[entry.idx]
            let isAct = (entry.role == 0 && activeIdx >= 0)
            let style = project.effectiveFontStyle(forLineID: l.id)
            let sizeFactor: CGFloat = isAct ? 1.0 : (abs(entry.role) == 1 ? 0.72 : 0.62)
            let pt = CGFloat(style.fontSize) * scale * sizeFactor
            let font = CustomFontManager.resolvedStudioUIFont(
                choice: project.motionStyle == .editorialSerif && project.lineOverrides[l.id]?.fontChoice == nil
                    ? "PlayfairDisplay-Regular"
                    : style.fontChoice,
                size: pt,
                weight: isAct ? style.weight : max(400, style.weight - 150),
                italic: style.isItalic
            )
            let rawText = style.isUppercase ? l.text.uppercased() : l.text
            let ctLines = layoutCTLines(text: rawText, font: font, tracking: CGFloat(style.tracking) * scale, maxWidth: maxTextW, alignment: project.alignment.ctAlignment, color: project.activeColor.uiColor)
            let lh = (font.ascender - font.descender + font.leading) + CGFloat(style.lineSpacing) * scale * sizeFactor
            let totalH = max(lh, CGFloat(ctLines.count) * lh)

            var transLines: [CTLine] = []
            var transH: CGFloat = 0
            if isAct && project.showTranslation,
               let tr = (translations[l.id] ?? l.translation)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !tr.isEmpty {
                let tFont = CustomFontManager.resolvedStudioUIFont(choice: project.translationFontChoice, size: pt * 0.52, weight: 500, italic: true)
                transLines = layoutCTLines(text: tr, font: tFont, tracking: 0, maxWidth: maxTextW, alignment: project.alignment.ctAlignment, color: project.activeColor.withAlpha(0.78).uiColor)
                let tlh = tFont.ascender - tFont.descender + 4 * scale
                transH = CGFloat(transLines.count) * tlh + 10 * scale
            }
            return MeasuredRow(idx: entry.idx, role: entry.role, text: rawText, ctLines: ctLines, font: font, lineHeight: lh, totalHeight: totalH, style: style, translationCTLines: transLines, translationHeight: transH)
        }

        let rowGap: CGFloat = 24 * scale
        guard let activePos = rows.firstIndex(where: { $0.role == 0 }) else { return }
        let activeRow = rows[activePos]
        let activeBlockH = activeRow.totalHeight + activeRow.translationHeight
        var rowTops = [CGFloat](repeating: 0, count: rows.count)
        rowTops[activePos] = anchorY - activeBlockH * 0.5
        if activePos > 0 {
            var cursor = rowTops[activePos]
            for i in stride(from: activePos - 1, through: 0, by: -1) {
                cursor -= rowGap + rows[i].totalHeight + rows[i].translationHeight
                rowTops[i] = cursor
            }
        }
        if activePos + 1 < rows.count {
            var cursor = rowTops[activePos] + activeBlockH
            for i in (activePos + 1)..<rows.count {
                cursor += rowGap
                rowTops[i] = cursor
                cursor += rows[i].totalHeight + rows[i].translationHeight
            }
        }

        // Compute entry easing for smooth Spotify/Cinema arrivals
        let entryT = min(1.0, elapsed / 0.34)
        let entryEase = 1.0 - pow(1.0 - entryT, 3.0)

        for (i, row) in rows.enumerated() {
            let lineObj = lines[row.idx]
            let isAct = (row.role == 0 && activeIdx >= 0)
            let topY = rowTops[i]
            let activeCol = project.effectiveActiveColor(forLineID: lineObj.id)
            let accentCol = project.effectiveAccentColor(forLineID: lineObj.id)

            ctx.saveGState()
            if !isAct {
                let alpha = row.role == -1 ? 0.34 : (row.role == 1 ? 0.52 : 0.30)
                ctx.setAlpha(CGFloat(alpha))
                drawWrappedCTLines(
                    text: row.text,
                    font: row.font,
                    style: row.style,
                    scale: scale,
                    boxLeft: boxLeft,
                    maxWidth: maxTextW,
                    topY: topY,
                    lineHeight: row.lineHeight,
                    alignment: project.alignment,
                    color: project.inactiveColor.withAlpha(1.0),
                    strokeColor: nil,
                    shadowColor: project.shadowColor.withAlpha(0.35),
                    into: ctx
                )
            } else {
                // Active line motion transform
                var dy: CGFloat = 0
                var sc: CGFloat = 1.0
                var fade: Double = 1.0
                switch project.motionStyle {
                case .spotifyFlow, .cinemaFade, .editorialSerif:
                    dy = CGFloat(14.0 * (1.0 - entryEase)) * scale
                    sc = CGFloat(0.95 + 0.05 * entryEase)
                    fade = 0.25 + 0.75 * entryEase
                case .appleGlow:
                    dy = CGFloat(6.0 * (1.0 - entryEase)) * scale
                    sc = CGFloat(0.98 + 0.02 * entryEase)
                case .waveBounce:
                    let bounce = sin(min(1.0, elapsed / 0.42) * .pi)
                    dy = CGFloat(-6.0 * bounce) * scale
                    sc = CGFloat(1.0 + 0.03 * bounce)
                case .karaokeSweep, .typewriter:
                    break
                }
                if abs(sc - 1.0) > 0.001 || abs(dy) > 0.1 {
                    let pivX = centerX
                    let pivY = topY + row.totalHeight * 0.5
                    ctx.translateBy(x: pivX, y: pivY + dy)
                    ctx.scaleBy(x: sc, y: sc)
                    ctx.translateBy(x: -pivX, y: -pivY)
                }
                ctx.setAlpha(CGFloat(fade))

                if project.motionStyle == .editorialSerif {
                    let barX = (project.alignment == .trailing) ? (boxLeft + maxTextW + 10 * scale) : (boxLeft - 14 * scale)
                    let barRect = CGRect(x: barX, y: topY + 6 * scale, width: 4 * scale, height: max(12, row.totalHeight - 12 * scale))
                    ctx.setFillColor(accentCol.cgColor)
                    ctx.addPath(UIBezierPath(roundedRect: barRect, cornerRadius: 2 * scale).cgPath)
                    ctx.fillPath()
                }

                let usesSweep = (project.motionStyle == .karaokeSweep || project.motionStyle == .appleGlow || project.motionStyle == .waveBounce)
                if project.motionStyle == .typewriter {
                    let totalChars = max(1, row.text.count)
                    let visibleChars = min(totalChars, max(1, Int(Double(totalChars) * (0.08 + 0.92 * lineProgress))))
                    let sub = String(row.text.prefix(visibleChars))
                    drawWrappedCTLines(
                        text: sub + (lineProgress < 0.98 ? "|" : ""),
                        font: row.font,
                        style: row.style,
                        scale: scale,
                        boxLeft: boxLeft,
                        maxWidth: maxTextW,
                        topY: topY,
                        lineHeight: row.lineHeight,
                        alignment: project.alignment,
                        color: activeCol,
                        strokeColor: row.style.strokeWidth > 0.05 ? project.strokeColor : nil,
                        shadowColor: project.shadowColor,
                        into: ctx
                    )
                } else if usesSweep {
                    let litCharFrac = sequentialCharUTF16Progress(
                        text: row.text,
                        line: lineObj,
                        syncMode: syncMode,
                        lyricTime: lyricTime,
                        lineProgress: lineProgress
                    )
                    drawSequentialSweepCTLines(
                        text: row.text,
                        font: row.font,
                        style: row.style,
                        scale: scale,
                        boxLeft: boxLeft,
                        maxWidth: maxTextW,
                        topY: topY,
                        lineHeight: row.lineHeight,
                        alignment: project.alignment,
                        litUTF16Position: litCharFrac,
                        unlitColor: project.inactiveColor,
                        litColor: project.motionStyle == .karaokeSweep ? accentCol : activeCol,
                        strokeColor: row.style.strokeWidth > 0.05 ? project.strokeColor : nil,
                        shadowColor: project.shadowColor,
                        into: ctx
                    )
                } else {
                    drawWrappedCTLines(
                        text: row.text,
                        font: row.font,
                        style: row.style,
                        scale: scale,
                        boxLeft: boxLeft,
                        maxWidth: maxTextW,
                        topY: topY,
                        lineHeight: row.lineHeight,
                        alignment: project.alignment,
                        color: activeCol,
                        strokeColor: row.style.strokeWidth > 0.05 ? project.strokeColor : nil,
                        shadowColor: project.shadowColor,
                        into: ctx
                    )
                }

                // Translation subtitle directly beneath active line
                if !row.translationCTLines.isEmpty {
                    let tTop = topY + row.totalHeight + 8 * scale
                    let tFont = CustomFontManager.resolvedStudioUIFont(choice: project.translationFontChoice, size: row.font.pointSize * 0.52, weight: 500, italic: true)
                    let tlh = tFont.ascender - tFont.descender + 4 * scale
                    for (ti, tl) in row.translationCTLines.enumerated() {
                        let w = CGFloat(CTLineGetTypographicBounds(tl, nil, nil, nil))
                        let x = alignedX(lineWidth: w, boxLeft: boxLeft, maxWidth: maxTextW, alignment: project.alignment)
                        let by = tTop + CGFloat(ti) * tlh + tFont.ascender
                        drawCTLine(tl, at: CGPoint(x: x, y: by), into: ctx, shadow: project.shadowColor.withAlpha(0.45), shadowRadius: 4 * scale)
                    }
                }
            }
            ctx.restoreGState()
        }
    }

    /// Maps playback time into a continuous UTF-16 offset `[0 ... text.utf16.count]` using real word/syllable timestamps
    /// when available, or proportional sequential word timing for line-only lyrics.
    static func sequentialCharUTF16Progress(
        text: String,
        line: LyricLine,
        syncMode: LyricSyncMode,
        lyricTime: Double,
        lineProgress: Double
    ) -> Double {
        let totalUTF16 = Double(text.utf16.count)
        guard totalUTF16 > 0 else { return 0 }
        if syncMode == .wordSynced && !line.words.isEmpty {
            var utf16Cursor: Double = 0
            let fullLen = Double(line.words.reduce(0) { $0 + $1.displaySegment.utf16.count })
            let ratio = fullLen > 0 ? (totalUTF16 / fullLen) : 1.0
            for (idx, w) in line.words.enumerated() {
                let segLen = Double(w.displaySegment.utf16.count) * ratio
                let nextT = (idx + 1 < line.words.count) ? line.words[idx + 1].time : (w.endTime ?? (w.time + 0.30))
                let wEnd = max(w.time + 0.05, w.endTime ?? nextT)
                if lyricTime < w.time {
                    return utf16Cursor
                } else if lyricTime <= wEnd {
                    let wp = (lyricTime - w.time) / max(0.05, wEnd - w.time)
                    return utf16Cursor + segLen * min(1, max(0, wp))
                }
                utf16Cursor += segLen
            }
            return totalUTF16
        }
        return totalUTF16 * min(1, max(0, lineProgress))
    }

    private static func alignedX(lineWidth: CGFloat, boxLeft: CGFloat, maxWidth: CGFloat, alignment: LyricsVideoAlignment) -> CGFloat {
        switch alignment {
        case .leading: return boxLeft
        case .center: return boxLeft + (maxWidth - lineWidth) * 0.5
        case .trailing: return boxLeft + (maxWidth - lineWidth)
        }
    }

    private static func layoutCTLines(
        text: String,
        font: UIFont,
        tracking: CGFloat,
        maxWidth: CGFloat,
        alignment: CTTextAlignment,
        color: UIColor,
        strokeColor: UIColor? = nil,
        strokeWidth: CGFloat = 0
    ) -> [CTLine] {
        var align = alignment
        let pSettings = [
            CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: &align)
        ]
        let pStyle = CTParagraphStyleCreate(pSettings, pSettings.count)
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .kern: tracking,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): pStyle
        ]
        if let strokeColor, strokeWidth > 0.05 {
            attrs[.strokeColor] = strokeColor
            // Negative strokeWidth draws both stroke and fill in CoreText
            attrs[.strokeWidth] = -strokeWidth
        }
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: max(40, maxWidth), height: 4000), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0), path, nil)
        return (CTFrameGetLines(frame) as? [CTLine]) ?? []
    }

    private static func drawWrappedCTLines(
        text: String,
        font: UIFont,
        style: LyricsVideoFontStyle,
        scale: CGFloat,
        boxLeft: CGFloat,
        maxWidth: CGFloat,
        topY: CGFloat,
        lineHeight: CGFloat,
        alignment: LyricsVideoAlignment,
        color: LyricsVideoRGBA,
        strokeColor: LyricsVideoRGBA?,
        shadowColor: LyricsVideoRGBA?,
        into ctx: CGContext
    ) {
        let ctLines = layoutCTLines(
            text: text,
            font: font,
            tracking: CGFloat(style.tracking) * scale,
            maxWidth: maxWidth,
            alignment: alignment.ctAlignment,
            color: color.uiColor,
            strokeColor: strokeColor?.uiColor,
            strokeWidth: CGFloat(style.strokeWidth)
        )
        for (i, line) in ctLines.enumerated() {
            let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            let x = alignedX(lineWidth: w, boxLeft: boxLeft, maxWidth: maxWidth, alignment: alignment)
            let baselineY = topY + CGFloat(i) * lineHeight + font.ascender
            drawCTLine(line, at: CGPoint(x: x, y: baselineY), into: ctx, shadow: shadowColor, shadowRadius: CGFloat(style.shadowRadius) * scale)
        }
    }

    /// Clips each wrapped `CTLine` independently based on `litUTF16Position` so multi-line lyrics sweep strictly
    /// left-to-right on line 1, then line 2, then line 3 — never slicing vertically through all lines at once.
    private static func drawSequentialSweepCTLines(
        text: String,
        font: UIFont,
        style: LyricsVideoFontStyle,
        scale: CGFloat,
        boxLeft: CGFloat,
        maxWidth: CGFloat,
        topY: CGFloat,
        lineHeight: CGFloat,
        alignment: LyricsVideoAlignment,
        litUTF16Position: Double,
        unlitColor: LyricsVideoRGBA,
        litColor: LyricsVideoRGBA,
        strokeColor: LyricsVideoRGBA?,
        shadowColor: LyricsVideoRGBA?,
        into ctx: CGContext
    ) {
        let baseLines = layoutCTLines(
            text: text,
            font: font,
            tracking: CGFloat(style.tracking) * scale,
            maxWidth: maxWidth,
            alignment: alignment.ctAlignment,
            color: unlitColor.uiColor,
            strokeColor: strokeColor?.withAlpha(0.55).uiColor,
            strokeWidth: CGFloat(style.strokeWidth)
        )
        let litLines = layoutCTLines(
            text: text,
            font: font,
            tracking: CGFloat(style.tracking) * scale,
            maxWidth: maxWidth,
            alignment: alignment.ctAlignment,
            color: litColor.uiColor,
            strokeColor: strokeColor?.uiColor,
            strokeWidth: CGFloat(style.strokeWidth)
        )
        for i in baseLines.indices {
            let base = baseLines[i]
            let lit = i < litLines.count ? litLines[i] : base
            let w = CGFloat(CTLineGetTypographicBounds(base, nil, nil, nil))
            let x = alignedX(lineWidth: w, boxLeft: boxLeft, maxWidth: maxWidth, alignment: alignment)
            let baselineY = topY + CGFloat(i) * lineHeight + font.ascender

            // 1) Draw unlit base line
            drawCTLine(base, at: CGPoint(x: x, y: baselineY), into: ctx, shadow: shadowColor?.withAlpha(0.35), shadowRadius: CGFloat(style.shadowRadius) * scale * 0.7)

            // 2) Draw clipped lit portion for this specific visual line only
            let range = CTLineGetStringRange(base)
            let rStart = Double(range.location)
            let rEnd = Double(range.location + range.length)
            if litUTF16Position <= rStart + 0.001 { continue }
            if litUTF16Position >= rEnd - 0.001 {
                drawCTLine(lit, at: CGPoint(x: x, y: baselineY), into: ctx, shadow: shadowColor, shadowRadius: CGFloat(style.shadowRadius) * scale)
            } else {
                let floorIdx = Int(floor(litUTF16Position))
                let frac = CGFloat(litUTF16Position - Double(floorIdx))
                let x0 = CTLineGetOffsetForStringIndex(base, floorIdx, nil)
                let x1 = CTLineGetOffsetForStringIndex(base, min(range.location + range.length, floorIdx + 1), nil)
                let clipW = max(0, x0 + (x1 - x0) * frac)
                ctx.saveGState()
                let clipRect = CGRect(x: x - 20, y: topY + CGFloat(i) * lineHeight - font.ascender * 0.6, width: clipW + 20, height: lineHeight * 1.9)
                ctx.clip(to: clipRect)
                drawCTLine(lit, at: CGPoint(x: x, y: baselineY), into: ctx, shadow: shadowColor, shadowRadius: CGFloat(style.shadowRadius) * scale)
                ctx.restoreGState()
            }
        }
    }

    private static func drawCTLine(_ line: CTLine, at origin: CGPoint, into ctx: CGContext, shadow: LyricsVideoRGBA?, shadowRadius: CGFloat) {
        ctx.saveGState()
        if let shadow, shadowRadius > 0.2, shadow.a > 0.01 {
            ctx.setShadow(offset: CGSize(width: 0, height: max(1, shadowRadius * 0.25)), blur: shadowRadius, color: shadow.cgColor)
        }
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}

// MARK: - Offline Video Exporter (AVAssetWriter + Optional Karaoke SpectralVocalRemover)

enum LyricsVideoExportError: LocalizedError {
    case noAudioSource
    case hlsAudioUnsupported
    case downloadFailed(String)
    case writerSetupFailed(String)
    case cancelled
    case photoLibraryDenied

    var errorDescription: String? {
        switch self {
        case .noAudioSource:
            return "Không tìm thấy nguồn âm thanh của bài hát này để xuất video."
        case .hlsAudioUnsupported:
            return "Bài hát đang phát dạng HLS (.m3u8) nên chưa thể xuất trực tiếp. Hãy đổi nguồn/chất lượng MP3/M4A hoặc tải tệp nhạc về máy."
        case .downloadFailed(let msg):
            return "Không tải được tệp nhạc để xuất video: \(msg)"
        case .writerSetupFailed(let msg):
            return "Không khởi tạo được trình xuất video: \(msg)"
        case .cancelled:
            return "Đã huỷ xuất video."
        case .photoLibraryDenied:
            return "Chưa được cấp quyền lưu vào Ảnh. Hãy bật quyền Ảnh trong Cài đặt iPhone."
        }
    }
}

enum LyricsVideoExporter {
    @MainActor
    static func resolveLocalAudioURL(
        track: CatalogItem,
        sourceID: SourceID,
        downloads: OfflineDownloadManager,
        engine: AudioPlaybackEngine,
        preferredQuality: MeineMusicQuality
    ) async throws -> (url: URL, isTemporary: Bool) {
        if let localDL = downloads.localMediaURL(sourceID: sourceID, itemID: track.id),
           FileManager.default.fileExists(atPath: localDL.path) {
            return (localDL, false)
        }
        if let localEng = engine.resolvedLocalEngineURL,
           FileManager.default.fileExists(atPath: localEng.path) {
            return (localEng, false)
        }
        if let cached = await AudioStreamCache.shared.cachedURL(for: track, qualityTag: preferredQuality.rawValue),
           FileManager.default.fileExists(atPath: cached.path) {
            return (cached, false)
        }
        let remoteURL = engine.resolvedActiveStreamURL
            ?? engine.activeURLAsset?.url
            ?? track.streamURL.flatMap(MediaLocator.url)
        guard let remoteURL else { throw LyricsVideoExportError.noAudioSource }
        if remoteURL.isFileURL, FileManager.default.fileExists(atPath: remoteURL.path) {
            return (remoteURL, false)
        }
        if HLSAdCleaner.isHLSURL(remoteURL) {
            throw LyricsVideoExportError.hlsAudioUnsupported
        }
        if MeineMusicUpstreamEngine.isTrackScheme(remoteURL.absoluteString) {
            throw LyricsVideoExportError.noAudioSource
        }
        var req = URLRequest(url: remoteURL)
        req.timeoutInterval = 45
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        do {
            let (tmp, resp) = try await URLSession.shared.download(for: req)
            if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                try? FileManager.default.removeItem(at: tmp)
                throw LyricsVideoExportError.downloadFailed("HTTP \(http.statusCode)")
            }
            let ext = remoteURL.pathExtension.isEmpty ? "m4a" : remoteURL.pathExtension.lowercased()
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("meine_lvs_audio_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            return (dest, true)
        } catch let err as LyricsVideoExportError {
            throw err
        } catch {
            throw LyricsVideoExportError.downloadFailed(error.localizedDescription)
        }
    }

    static func export(
        audioURL: URL,
        project: LyricsVideoProject,
        lines: [LyricLine],
        syncMode: LyricSyncMode,
        translations: [Int: String],
        title: String,
        artist: String,
        artworkCG: CGImage?,
        fallbackBackdropCG: CGImage?,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> URL {
        let asset = AVURLAsset(url: audioURL)
        let rawDur = try await asset.load(.duration).seconds
        let trackDuration = rawDur.isFinite && rawDur > 0.5 ? rawDur : max(10.0, (lines.last?.time ?? 0) + 6.0)
        let range = project.effectiveClipRange(trackDuration: trackDuration)
        let exportDuration = max(1.0, range.end - range.start)
        let fps = max(24, min(60, project.fps))
        let totalFrames = max(1, Int(ceil(exportDuration * Double(fps))))
        let size = project.aspect.pixelSize(for: project.resolution)
        let width = Int(size.width)
        let height = Int(size.height)

        onProgress(0.02, "Đang chuẩn bị âm thanh…")

        // Step 1: Decode audio segment (applying optional SpectralVocalRemover!) and extract per-frame RMS energy
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let audioTrack = audioTracks.first else {
            throw LyricsVideoExportError.noAudioSource
        }
        let processedAudioURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_lvs_pcm_\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: processedAudioURL) }

        let energyEnvelope = try await renderProcessedAudioAndEnergy(
            asset: asset,
            audioTrack: audioTrack,
            start: range.start,
            duration: exportDuration,
            totalFrames: totalFrames,
            project: project,
            outputURL: processedAudioURL,
            onProgress: { p in onProgress(0.02 + p * 0.20, project.vocalRemovalEnabled ? "Đang tách giọng ca sĩ (Karaoke)…" : "Đang xử lý âm thanh…") }
        )

        if Task.isCancelled { throw LyricsVideoExportError.cancelled }
        onProgress(0.24, "Đang tải hình nền…")

        // Step 2: Pre-load & downsample image clips (and blurred artwork fallback)
        let maxPx = max(width, height)
        let blurredFallback: CGImage? = {
            guard let fb = fallbackBackdropCG ?? artworkCG else { return nil }
            return project.backgroundBlur > 0.5
                ? LyricsVideoFrameRenderer.makeBlurredImage(fb, radius: project.backgroundBlur, targetSize: size)
                : fb
        }()
        var clipImages: [Int: CGImage] = [:]
        var videoSamplers: [Int: ClipVideoFrameSampler] = [:]
        if project.backgroundMode == .userMedia {
            for (i, clip) in project.mediaClips.enumerated() {
                if clip.kind == .image {
                    if let raw = LyricsVideoFrameRenderer.downsampleImage(at: clip.fileURL, maxPixel: maxPx) {
                        clipImages[i] = project.backgroundBlur > 0.5
                            ? LyricsVideoFrameRenderer.makeBlurredImage(raw, radius: project.backgroundBlur, targetSize: size)
                            : raw
                    }
                } else {
                    videoSamplers[i] = ClipVideoFrameSampler(url: clip.fileURL, naturalDuration: clip.naturalDuration, blurRadius: project.backgroundBlur, targetSize: size)
                }
            }
        }

        // Step 3: Set up AVAssetWriter (H.264 video + AAC audio passthrough from processedAudioURL)
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Meine-LyricsVideo-\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: outURL)

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
        } catch {
            throw LyricsVideoExportError.writerSetupFailed(error.localizedDescription)
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: project.resolution.videoBitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: Int(fps) * 2
            ]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: pixelAttrs)
        guard writer.canAdd(videoInput) else {
            throw LyricsVideoExportError.writerSetupFailed("Không thêm được luồng video.")
        }
        writer.add(videoInput)

        let processedAsset = AVURLAsset(url: processedAudioURL)
        let procAudioTrack = try await processedAsset.loadTracks(withMediaType: .audio).first
        var audioInput: AVAssetWriterInput? = nil
        var audioReader: AVAssetReader? = nil
        var audioOutput: AVAssetReaderTrackOutput? = nil
        if let procAudioTrack {
            let fmt = try await procAudioTrack.load(.formatDescriptions).first
            let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: fmt)
            aIn.expectsMediaDataInRealTime = false
            if writer.canAdd(aIn) {
                writer.add(aIn)
                audioInput = aIn
                let r = try AVAssetReader(asset: processedAsset)
                let o = AVAssetReaderTrackOutput(track: procAudioTrack, outputSettings: nil)
                r.add(o)
                if r.startReading() {
                    audioReader = r
                    audioOutput = o
                }
            }
        }

        guard writer.startWriting() else {
            throw LyricsVideoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "Unknown")
        }
        writer.startSession(atSourceTime: .zero)

        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        for frameIdx in 0..<totalFrames {
            if Task.isCancelled {
                audioReader?.cancelReading()
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: outURL)
                throw LyricsVideoExportError.cancelled
            }
            while !videoInput.isReadyForMoreMediaData {
                if Task.isCancelled {
                    audioReader?.cancelReading()
                    writer.cancelWriting()
                    try? FileManager.default.removeItem(at: outURL)
                    throw LyricsVideoExportError.cancelled
                }
                try await Task.sleep(nanoseconds: 2_000_000)
            }

            let elapsed = Double(frameIdx) / Double(fps)
            let songTime = range.start + elapsed
            let energy = frameIdx < energyEnvelope.count ? energyEnvelope[frameIdx] : 0.25

            var primaryBG: CGImage? = blurredFallback
            var nextBG: CGImage? = nil
            var cf: Double = 0
            if project.backgroundMode == .userMedia,
               let info = project.clipIndexAndLocalTime(at: elapsed) {
                primaryBG = clipImages[info.index] ?? videoSamplers[info.index]?.frame(at: info.localTime) ?? blurredFallback
                if let ni = info.nextIndex, info.crossfade > 0.005 {
                    nextBG = clipImages[ni] ?? videoSamplers[ni]?.frame(at: 0) ?? blurredFallback
                    cf = info.crossfade
                }
            }

            autoreleasepool {
                guard let pool = adaptor.pixelBufferPool else { return }
                var pbOpt: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOpt) == kCVReturnSuccess,
                      let pb = pbOpt else { return }
                CVPixelBufferLockBaseAddress(pb, [])
                defer { CVPixelBufferUnlockBaseAddress(pb, []) }
                if let base = CVPixelBufferGetBaseAddress(pb) {
                    let bpr = CVPixelBufferGetBytesPerRow(pb)
                    if let ctx = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bpr, space: cs, bitmapInfo: bitmapInfo) {
                        LyricsVideoFrameRenderer.renderFrame(
                            into: ctx,
                            size: size,
                            time: songTime,
                            duration: trackDuration,
                            project: project,
                            lines: lines,
                            syncMode: syncMode,
                            translations: translations,
                            title: title,
                            artist: artist,
                            primaryBackground: primaryBG,
                            nextBackground: nextBG,
                            crossfade: cf,
                            artwork: artworkCG,
                            audioEnergy: energy
                        )
                    }
                }
                let pts = CMTime(value: CMTimeValue(frameIdx), timescale: fps)
                adaptor.append(pb, withPresentationTime: pts)
            }

            if frameIdx % 6 == 0 || frameIdx == totalFrames - 1 {
                let pct = Double(frameIdx + 1) / Double(totalFrames)
                onProgress(0.25 + pct * 0.68, "Đang kết xuất khung hình \(frameIdx + 1)/\(totalFrames)…")
            }
        }
        videoInput.markAsFinished()

        // Step 4: Mux encoded AAC audio samples
        if let aIn = audioInput, let aOut = audioOutput {
            onProgress(0.94, "Đang ghép âm thanh…")
            while let sample = aOut.copyNextSampleBuffer() {
                if Task.isCancelled {
                    audioReader?.cancelReading()
                    writer.cancelWriting()
                    try? FileManager.default.removeItem(at: outURL)
                    throw LyricsVideoExportError.cancelled
                }
                while !aIn.isReadyForMoreMediaData {
                    try await Task.sleep(nanoseconds: 2_000_000)
                }
                aIn.append(sample)
            }
            aIn.markAsFinished()
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writer.finishWriting { cont.resume() }
        }
        if writer.status != .completed {
            try? FileManager.default.removeItem(at: outURL)
            throw LyricsVideoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "Kết xuất không hoàn tất")
        }
        onProgress(1.0, "Hoàn tất!")
        return outURL
    }

    private static func renderProcessedAudioAndEnergy(
        asset: AVURLAsset,
        audioTrack: AVAssetTrack,
        start: Double,
        duration: Double,
        totalFrames: Int,
        project: LyricsVideoProject,
        outputURL: URL,
        onProgress: @Sendable (Double) -> Void
    ) async throws -> [Double] {
        let sampleRate: Double = 44_100
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 44_100),
            duration: CMTime(seconds: duration, preferredTimescale: 44_100)
        )
        let readSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: true
        ]
        let rOut = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: readSettings)
        rOut.alwaysCopiesSampleData = false
        reader.add(rOut)
        guard reader.startReading() else {
            throw LyricsVideoExportError.writerSetupFailed(reader.error?.localizedDescription ?? "Không đọc được âm thanh")
        }

        try? FileManager.default.removeItem(at: outputURL)
        let aWriter = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)
        let writeSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000
        ]
        let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: writeSettings)
        aIn.expectsMediaDataInRealTime = false
        aWriter.add(aIn)
        guard aWriter.startWriting() else {
            throw LyricsVideoExportError.writerSetupFailed("Không tạo được tệp âm thanh tạm")
        }
        aWriter.startSession(atSourceTime: .zero)

        let remover = project.vocalRemovalEnabled ? SpectralVocalRemover() : nil
        let totalSamples = max(1, Int64(duration * sampleRate))
        let fadeSamples = project.useTrim ? Int64(0.30 * sampleRate) : 0
        var writtenSamples: Int64 = 0
        var energySum = [Double](repeating: 0, count: totalFrames)
        var energyCnt = [Int](repeating: 0, count: totalFrames)
        let samplesPerFrame = Double(totalSamples) / Double(max(1, totalFrames))

        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var formatDescOpt: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &formatDescOpt)
        guard let formatDesc = formatDescOpt else {
            throw LyricsVideoExportError.writerSetupFailed("Lỗi định dạng PCM")
        }

        while let sb = rOut.copyNextSampleBuffer() {
            let n = CMSampleBufferGetNumSamples(sb)
            guard n > 0 else { continue }
            var blockBuf: CMBlockBuffer?
            var ablSizeNeeded = 0
            CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sb, bufferListSizeNeededOut: &ablSizeNeeded, bufferListOut: nil, bufferListSize: 0, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil)
            let rawABL = UnsafeMutableRawPointer.allocate(byteCount: max(ablSizeNeeded, MemoryLayout<AudioBufferList>.size), alignment: MemoryLayout<AudioBufferList>.alignment)
            defer { rawABL.deallocate() }
            let ablPtr = rawABL.bindMemory(to: AudioBufferList.self, capacity: 1)
            let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sb, bufferListSizeNeededOut: nil, bufferListOut: ablPtr, bufferListSize: ablSizeNeeded, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &blockBuf)
            guard status == noErr else { continue }

            let abl = UnsafeMutableAudioBufferListPointer(ablPtr)
            guard abl.count >= 2, let lSrc = abl[0].mData?.assumingMemoryBound(to: Float.self), let rSrc = abl[1].mData?.assumingMemoryBound(to: Float.self) else { continue }

            var left = Array(UnsafeBufferPointer(start: lSrc, count: n))
            var right = Array(UnsafeBufferPointer(start: rSrc, count: n))

            // Measure RMS energy on original stereo mix so visualizer tracks real beat
            for i in stride(from: 0, to: n, by: 4) {
                let fIdx = min(totalFrames - 1, max(0, Int(Double(writtenSamples + Int64(i)) / max(1, samplesPerFrame))))
                let m = 0.5 * (Double(left[i]) + Double(right[i]))
                energySum[fIdx] += m * m
                energyCnt[fIdx] += 1
            }

            if let remover {
                left.withUnsafeMutableBufferPointer { lb in
                    right.withUnsafeMutableBufferPointer { rb in
                        remover.processInPlace(
                            left: lb.baseAddress!,
                            right: rb.baseAddress!,
                            frameCount: n,
                            sampleRate: sampleRate,
                            strength: project.vocalRemovalStrength,
                            preserveBass: project.vocalRemovalPreserveBass
                        )
                    }
                }
            }

            if fadeSamples > 0 {
                for i in 0..<n {
                    let pos = writtenSamples + Int64(i)
                    var g: Float = 1.0
                    if pos < fadeSamples { g = min(g, Float(pos) / Float(fadeSamples)) }
                    let rem = totalSamples - pos
                    if rem < fadeSamples { g = min(g, max(0, Float(rem) / Float(fadeSamples))) }
                    if g < 0.999 { left[i] *= g; right[i] *= g }
                }
            }

            if let pcmBuf = makeNonInterleavedStereoSampleBuffer(left: left, right: right, pts: CMTime(value: writtenSamples, timescale: 44_100), format: formatDesc) {
                while !aIn.isReadyForMoreMediaData {
                    if Task.isCancelled {
                        reader.cancelReading()
                        aWriter.cancelWriting()
                        throw LyricsVideoExportError.cancelled
                    }
                    try await Task.sleep(nanoseconds: 2_000_000)
                }
                aIn.append(pcmBuf)
            }
            writtenSamples += Int64(n)
            onProgress(min(1.0, Double(writtenSamples) / Double(totalSamples)))
        }

        aIn.markAsFinished()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            aWriter.finishWriting { cont.resume() }
        }
        guard aWriter.status == .completed else {
            throw LyricsVideoExportError.writerSetupFailed(aWriter.error?.localizedDescription ?? "Lỗi mã hoá AAC")
        }

        return (0..<totalFrames).map { i in
            guard energyCnt[i] > 0 else { return 0.2 }
            return min(1.0, sqrt(energySum[i] / Double(energyCnt[i])) * 3.2)
        }
    }

    private static func makeNonInterleavedStereoSampleBuffer(
        left: [Float],
        right: [Float],
        pts: CMTime,
        format: CMAudioFormatDescription
    ) -> CMSampleBuffer? {
        let count = left.count
        guard count > 0 else { return nil }
        let planeBytes = count * MemoryLayout<Float>.size
        let totalBytes = planeBytes * 2
        var blockOpt: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: totalBytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: totalBytes, flags: 0, blockBufferOut: &blockOpt) == kCMBlockBufferNoErr,
              let block = blockOpt else { return nil }
        _ = left.withUnsafeBytes { lb in
            CMBlockBufferReplaceDataBytes(with: lb.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: planeBytes)
        }
        _ = right.withUnsafeBytes { rb in
            CMBlockBufferReplaceDataBytes(with: rb.baseAddress!, blockBuffer: block, offsetIntoDestination: planeBytes, dataLength: planeBytes)
        }
        var sampleOpt: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil,
            dataBuffer: block,
            formatDescription: format,
            sampleCount: count,
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sampleOpt
        )
        return status == noErr ? sampleOpt : nil
    }

    static func saveVideoToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw LyricsVideoExportError.photoLibraryDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}

// MARK: - Sequential Looping Video Background Frame Sampler

private final class ClipVideoFrameSampler {
    private let asset: AVURLAsset
    private let generator: AVAssetImageGenerator
    private let naturalDuration: Double
    private let blurRadius: Double
    private let targetSize: CGSize
    private var lastKey: Int = -1
    private var lastImage: CGImage?

    init(url: URL, naturalDuration: Double, blurRadius: Double, targetSize: CGSize) {
        self.asset = AVURLAsset(url: url)
        self.generator = AVAssetImageGenerator(asset: asset)
        self.generator.appliesPreferredTrackTransform = true
        self.generator.maximumSize = targetSize
        self.generator.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
        self.generator.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)
        self.naturalDuration = max(0.5, naturalDuration)
        self.blurRadius = blurRadius
        self.targetSize = targetSize
    }

    func frame(at localTime: Double) -> CGImage? {
        let wrapped = localTime.truncatingRemainder(dividingBy: naturalDuration)
        let t = wrapped < 0 ? wrapped + naturalDuration : wrapped
        let key = Int(round(t * 30.0))
        if key == lastKey, let lastImage { return lastImage }
        let cm = CMTime(seconds: t, preferredTimescale: 600)
        guard let raw = try? generator.copyCGImage(at: cm, actualTime: nil) else {
            return lastImage
        }
        let processed = blurRadius > 0.5
            ? LyricsVideoFrameRenderer.makeBlurredImage(raw, radius: blurRadius, targetSize: targetSize) ?? raw
            : raw
        lastKey = key
        lastImage = processed
        return processed
    }
}
