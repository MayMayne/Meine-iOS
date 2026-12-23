import Accelerate
import AVFoundation
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import Photos
import QuartzCore
import SwiftUI
import UIKit
import VideoToolbox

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
        LyricsVideoRenderCache.cgColor(from: self)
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
    case classic4x3
    case photo3x2
    case wide16x9

    var id: String { rawValue }

    var title: String {
        switch self {
        case .story9x16: return "9:16"
        case .post4x5: return "4:5"
        case .feed1x1: return "1:1"
        case .classic4x3: return "4:3"
        case .photo3x2: return "3:2"
        case .wide16x9: return "16:9"
        }
    }

    var subtitle: String {
        switch self {
        case .story9x16: return "TikTok"
        case .post4x5: return "Dọc IG"
        case .feed1x1: return "Vuông"
        case .classic4x3: return "Retro"
        case .photo3x2: return "Phim ảnh"
        case .wide16x9: return "YouTube"
        }
    }

    var ratio: CGFloat {
        switch self {
        case .story9x16: return 9.0 / 16.0
        case .post4x5: return 4.0 / 5.0
        case .feed1x1: return 1.0
        case .classic4x3: return 4.0 / 3.0
        case .photo3x2: return 3.0 / 2.0
        case .wide16x9: return 16.0 / 9.0
        }
    }

    var isLandscape: Bool { ratio > 1.05 }

    /// Always returns even dimensions for H.264 encoder compatibility.
    func pixelSize(for resolution: LyricsVideoResolution) -> CGSize {
        let s = resolution.shortSide
        let w: Int
        let h: Int
        switch self {
        case .story9x16: w = s; h = (s * 16) / 9
        case .post4x5: w = s; h = (s * 5) / 4
        case .feed1x1: w = s; h = s
        case .classic4x3: w = (s * 4) / 3; h = s
        case .photo3x2: w = (s * 3) / 2; h = s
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
    case leftStackedColumn
    case oneWordPerBeat
    case stackedLockup
    case diegeticUI

    var id: String { rawValue }
    var title: String {
        switch self {
        case .centerSpotlight: return "Tâm điểm"
        case .scrollingThreeLine: return "Cuộn 3 dòng"
        case .karaokeDualLine: return "Karaoke 2 dòng"
        case .cinemaBottom: return "Phụ đề dưới"
        case .minimalTop: return "Tối giản trên"
        case .bilingualFocus: return "Song ngữ"
        case .leftStackedColumn: return "Cột xếp trái"
        case .oneWordPerBeat: return "1 từ / nhịp"
        case .stackedLockup: return "Poster chồng"
        case .diegeticUI: return "Thẻ nổi"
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
        case .leftStackedColumn: return "text.alignleft"
        case .oneWordPerBeat: return "bolt.fill"
        case .stackedLockup: return "square.stack.3d.up"
        case .diegeticUI: return "macwindow"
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
    case wordBuild
    case blurSmear
    case letterStagger
    case oneWordBeat
    case squashStretch
    case springDrop
    case zAxisSnap
    case typewriterBlock
    case typewriterPipe
    case popBounce
    case slideUp
    case slideLeft
    case zoomIn
    case flipX
    case swingIn
    case glitchIn
    case elasticPop
    case riseFade
    case revealMask
    case karaokePill

    var id: String { rawValue }
    var title: String {
        switch self {
        case .appleGlow: return "Apple Glow"
        case .karaokeSweep: return "Karaoke Quét"
        case .spotifyFlow: return "Spotify"
        case .cinemaFade: return "Điện ảnh"
        case .typewriter: return "Đánh máy"
        case .waveBounce: return "Nảy nhịp"
        case .editorialSerif: return "Tạp chí"
        case .wordBuild: return "Xếp từng từ"
        case .blurSmear: return "Mờ→Nét"
        case .letterStagger: return "Rơi từng chữ"
        case .oneWordBeat: return "1 từ bùng"
        case .squashStretch: return "Kéo giãn"
        case .springDrop: return "Rơi lò xo"
        case .zAxisSnap: return "Bay trục Z"
        case .typewriterBlock: return "Đánh máy ▌"
        case .typewriterPipe: return "Đánh máy |"
        case .popBounce: return "Bật nảy"
        case .slideUp: return "Trượt lên"
        case .slideLeft: return "Trượt ngang"
        case .zoomIn: return "Phóng vào"
        case .flipX: return "Lật ngang"
        case .swingIn: return "Lắc vào"
        case .glitchIn: return "Glitch vào"
        case .elasticPop: return "Đàn hồi"
        case .riseFade: return "Nổi dần"
        case .revealMask: return "Hé mở"
        case .karaokePill: return "Nền từng từ"
        }
    }
    var symbol: String {
        switch self {
        case .appleGlow: return "wand.and.rays"
        case .karaokeSweep: return "sparkles.tv"
        case .spotifyFlow: return "waveform"
        case .cinemaFade: return "film"
        case .typewriter, .typewriterPipe: return "character.cursor.ibeam"
        case .typewriterBlock: return "rectangle.fill"
        case .waveBounce, .popBounce: return "waveform.path"
        case .editorialSerif: return "text.book.closed"
        case .wordBuild: return "text.badge.plus"
        case .blurSmear: return "aqi.medium"
        case .letterStagger: return "textformat.abc.dottedunderline"
        case .oneWordBeat: return "bolt.fill"
        case .squashStretch: return "arrow.left.and.right"
        case .springDrop: return "arrow.down.to.line"
        case .zAxisSnap: return "cube.transparent"
        case .slideUp: return "arrow.up"
        case .slideLeft: return "arrow.left"
        case .zoomIn: return "plus.magnifyingglass"
        case .flipX: return "arrow.up.and.down.righttriangle.up.righttriangle.down"
        case .swingIn: return "arrow.trianglehead.counterclockwise"
        case .glitchIn: return "bolt.horizontal.fill"
        case .elasticPop: return "circle.circle"
        case .riseFade: return "sun.horizon"
        case .revealMask: return "rectangle.lefthalf.inset.filled"
        case .karaokePill: return "capsule.fill"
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
    var offsetX: Double? = nil
    var offsetY: Double? = nil
    var rotationDeg: Double? = nil
    var fillMode: LyricsVideoTextFillMode? = nil
    var motionStyle: LyricsVideoMotionStyle? = nil
    var isEmphasis: Bool = false
    var keywordWordIndices: Set<Int> = []
    var textLabel: LyricsVideoTextLabelStyle? = nil

    var isEmpty: Bool {
        fontChoice == nil && fontSize == nil && weight == nil && isItalic == nil
            && isUppercase == nil && tracking == nil && strokeWidth == nil
            && activeColor == nil && accentColor == nil
            && offsetX == nil && offsetY == nil && rotationDeg == nil
            && fillMode == nil && motionStyle == nil
            && !isEmphasis && keywordWordIndices.isEmpty
            && textLabel == nil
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
        .init(id: "burgundy", name: "Đỏ Rượu", active: .init(hex: "#FFFFFF"), inactive: .init(hex: "#FECDD3", alpha: 0.55), accent: .init(hex: "#F8C574"), stroke: .init(hex: "#2A0510"), shadow: .init(hex: "#1F030B", alpha: 0.72), tint: .init(hex: "#5C1226", alpha: 0.24), bgTop: .init(hex: "#5C1226"), bgBottom: .init(hex: "#26050F")),
        .init(id: "goldcrt", name: "Vàng CRT", active: .init(hex: "#F3D27A"), inactive: .init(hex: "#FDE68A", alpha: 0.45), accent: .init(hex: "#FFCC55"), stroke: .init(hex: "#1A1205"), shadow: .init(hex: "#000000", alpha: 0.85), tint: .init(hex: "#000000", alpha: 0.16), bgTop: .init(hex: "#1A1205"), bgBottom: .init(hex: "#030201")),
        .init(id: "cyan", name: "Cyan Noir", active: .init(hex: "#FFFFFF"), inactive: .init(hex: "#BAE6FD", alpha: 0.42), accent: .init(hex: "#C4122E"), stroke: .init(hex: "#021014"), shadow: .init(hex: "#000000", alpha: 0.82), tint: .init(hex: "#072630", alpha: 0.22), bgTop: .init(hex: "#08242E"), bgBottom: .init(hex: "#020A0D")),
        .init(id: "sunset", name: "Hoàng Hôn", active: .init(hex: "#FFF7ED"), inactive: .init(hex: "#FDE68A", alpha: 0.42), accent: .init(hex: "#F59E0B"), stroke: .init(hex: "#2B1105"), shadow: .init(hex: "#1C0A00", alpha: 0.72), tint: .init(hex: "#7C2D12", alpha: 0.20), bgTop: .init(hex: "#451A03"), bgBottom: .init(hex: "#0F0704")),
        .init(id: "rose", name: "Hồng Đào", active: .init(hex: "#FFF1F2"), inactive: .init(hex: "#FECDD3", alpha: 0.44), accent: .init(hex: "#FF66B3"), stroke: .init(hex: "#4C0519"), shadow: .init(hex: "#1F030B", alpha: 0.70), tint: .init(hex: "#881337", alpha: 0.18), bgTop: .init(hex: "#4A1228"), bgBottom: .init(hex: "#12060B")),
        .init(id: "neon", name: "Tím Neon", active: .init(hex: "#FAF5FF"), inactive: .init(hex: "#DDD6FE", alpha: 0.42), accent: .init(hex: "#C084FC"), stroke: .init(hex: "#2E1065"), shadow: .init(hex: "#120529", alpha: 0.78), tint: .init(hex: "#4C1D95", alpha: 0.22), bgTop: .init(hex: "#2E1065"), bgBottom: .init(hex: "#0A0416")),
        .init(id: "paper", name: "Giấy Ấm", active: .init(hex: "#1C1917"), inactive: .init(hex: "#44403C", alpha: 0.48), accent: .init(hex: "#B45309"), stroke: .init(hex: "#FAFAF9"), shadow: .init(hex: "#000000", alpha: 0.14), tint: .init(hex: "#F5F0E6", alpha: 0.12), bgTop: .init(hex: "#F5EFE6"), bgBottom: .init(hex: "#E6DAC8")),
        .init(id: "cinema", name: "Điện Ảnh", active: .init(hex: "#FDE047"), inactive: .init(hex: "#FFFFFF", alpha: 0.50), accent: .init(hex: "#FACC15"), stroke: .init(hex: "#000000"), shadow: .init(hex: "#000000", alpha: 0.85), tint: .init(hex: "#000000", alpha: 0.10), bgTop: .init(hex: "#18181B"), bgBottom: .init(hex: "#050507"))
    ]
}

struct LyricsVideoProject: Equatable, Sendable {
    var aspect: LyricsVideoAspect = .story9x16
    var resolution: LyricsVideoResolution = .fhd1080
    var fps: Int32 = 30
    var codec: LyricsVideoCodec = .h264
    var activeTemplateID: String = ""

    // Background & Grade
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
    var colorGrade: LyricsVideoColorGrade = .none
    var frameMask: LyricsVideoFrameMask = .full
    var clipTransition: LyricsVideoClipTransition = .dissolve
    var cutOnLineChange: Bool = false
    var cutOnBeat: Bool = false
    var bpm: Double = 112
    var contrastVeil: LyricsVideoContrastVeil = .none
    var bicolorStrobe: LyricsVideoBicolorStrobe = .off
    var strobePrimaryBG: LyricsVideoRGBA = .init(hex: "#0A0A0A")
    var strobeSecondaryBG: LyricsVideoRGBA = .init(hex: "#F4F4F5")

    // Layout & 3D Tilt
    var layoutPreset: LyricsVideoLayoutPreset = .scrollingThreeLine
    var alignment: LyricsVideoAlignment = .center
    /// Normalized anchor position offset (0, 0 = preset default center).
    var offsetX: Double = 0.0               // -0.35 ... 0.35
    var offsetY: Double = 0.0               // -0.35 ... 0.35
    var rotationZDeg: Double = 0.0          // -20 ... 20
    var perspectiveSkewY: Double = 0.0      // -0.35 ... 0.35
    var lyricsScale: Double = 1.0           // 0.45 ... 2.2
    var showTrackInfo: Bool = true
    var trackCardStyle: LyricsVideoTrackCardStyle = .compactCorner
    var trackCardScale: Double = 1.0        // 0.40 ... 2.2
    var trackCardOffsetX: Double = 0.0      // -0.45 ... 0.45
    var trackCardOffsetY: Double = 0.0      // -0.45 ... 0.45
    var showVisualizer: Bool = true
    var visualizerStyle: LyricsVideoVisualizerStyle = .bars
    var visualizerScale: Double = 1.0       // 0.40 ... 2.4
    var visualizerOffsetX: Double = 0.0     // -0.45 ... 0.45
    var visualizerOffsetY: Double = 0.0     // -0.45 ... 0.45
    var visualizerThickness: Double = 1.0   // 0.50 ... 2.2
    var visualizerColor: LyricsVideoRGBA? = nil
    var showTranslation: Bool = true
    var batchSync: LyricsVideoBatchSyncOptions = LyricsVideoBatchSyncOptions()

    // Typography (Global + Translation + Title + Keyword + Auto-Rotate + Per-Line Overrides)
    var baseFont: LyricsVideoFontStyle = LyricsVideoFontStyle()
    var titleFontChoice: String = "BeVietnamPro-Bold"
    var translationFontChoice: String = "BeVietnamPro-Bold"
    var textFillMode: LyricsVideoTextFillMode = .solid
    var glowRadius: Double = 0              // 0...28
    var glowColor: LyricsVideoRGBA = .init(hex: "#FFFFFF", alpha: 0.0)
    var textLabel: LyricsVideoTextLabelStyle = LyricsVideoTextLabelStyle()
    var overlays: [LyricsVideoOverlayItem] = []
    var exitStyle: LyricsVideoExitStyle = .none
    var gradientTextStart: LyricsVideoRGBA = LyricsVideoRGBA(r: 1.0, g: 0.45, b: 0.78, a: 1.0)
    var gradientTextEnd: LyricsVideoRGBA = LyricsVideoRGBA(r: 0.35, g: 0.85, b: 1.0, a: 1.0)
    var gradientAngleDeg: Double = 90.0
    var shadowOffsetX: Double = 0.0
    var shadowOffsetY: Double = 3.0
    var outerStrokeWidth: Double = 0.0
    var outerStrokeColor: LyricsVideoRGBA = LyricsVideoRGBA(r: 0.0, g: 0.0, b: 0.0, a: 0.92)
    var extrudeDepth: Double = 6.0
    var extrudeColor: LyricsVideoRGBA = LyricsVideoRGBA(r: 0.12, g: 0.12, b: 0.18, a: 0.95)
    var glowIntensity: Double = 1.0
    var keywordMode: LyricsVideoKeywordMode = .off
    var keywordFontChoice: String = ""
    var keywordColor: LyricsVideoRGBA = .init(hex: "#FF6FAE")
    var keywordGlowColor: LyricsVideoRGBA = .init(hex: "#FF6FAE", alpha: 0.0)
    var keywordCustomWords: String = ""
    var keywordItalic: Bool = false
    var keywordUppercase: Bool = false
    var keywordScale: Double = 1.25
    var autoRotateStylePerLine: Bool = false
    var autoRotateFonts: [String] = LyricsVideoAutoRotator.defaultFonts
    var autoRotateMotions: [LyricsVideoMotionStyle] = LyricsVideoAutoRotator.defaultMotions
    var lineOverrides: [Int: LyricsVideoLineOverride] = [:]

    // Colors
    var activeColor: LyricsVideoRGBA = .init(hex: "#FFFFFF")
    var inactiveColor: LyricsVideoRGBA = .init(hex: "#FFFFFF", alpha: 0.45)
    var accentColor: LyricsVideoRGBA = .init(hex: "#8ECAE6")
    var strokeColor: LyricsVideoRGBA = .init(hex: "#000000")
    var shadowColor: LyricsVideoRGBA = .init(hex: "#000000", alpha: 0.65)

    // Motion, FX, Bookends & Watermark
    var motionStyle: LyricsVideoMotionStyle = .appleGlow
    var stanzaExitEnabled: Bool = false
    var particleStyle: LyricsVideoParticleStyle = .none
    var particleIntensity: Double = 0.5     // 0...1
    var filmGrain: Double = 0               // 0...1
    var lightLeakIntensity: Double = 0      // 0...1
    var chromaticAberration: Double = 0     // 0...1
    var beatZoomBurst: Double = 0           // 0...1
    var beatShake: Double = 0               // 0...1
    var introFlashEnabled: Bool = false
    var introFlashWords: String = ""
    var introFlashDuration: Double = 3.0
    var outroEnabled: Bool = false
    var outroText: String = "MADE BY MEINE"
    var watermarkPosition: LyricsVideoWatermarkPosition = .off
    var watermarkText: String = ""
    var stickerEmoji: String = ""

    // Audio
    var vocalRemovalEnabled: Bool = false
    var vocalRemovalStrength: Float = 0.85
    var vocalRemovalPreserveBass: Bool = true
    var audioMuffleEnabled: Bool = false
    var audioMuffleStartFraction: Double = 0.65
    var audioMuffleCutoffHz: Double = 950
    var lyricTimeOffset: Double = 0

    // Optional trim (nil end = full track)
    var useTrim: Bool = false
    var trimStart: Double = 0
    var trimEnd: Double? = nil

    mutating func applyTemplate(_ template: LyricsVideoTemplate) {
        let keptMedia = mediaClips
        let keptBgMode = backgroundMode
        let keptOffset = lyricTimeOffset
        let keptVocal = vocalRemovalEnabled
        let keptStrength = vocalRemovalStrength
        let keptBass = vocalRemovalPreserveBass
        let keptTrim = (useTrim, trimStart, trimEnd)
        template.configure(&self)
        activeTemplateID = template.id
        mediaClips = keptMedia
        if !keptMedia.isEmpty && template.id != "r32_retro_karaoke" {
            backgroundMode = .userMedia
        } else if keptMedia.isEmpty && backgroundMode == .userMedia {
            backgroundMode = (keptBgMode == .userMedia) ? .artworkBlur : keptBgMode
        }
        lyricTimeOffset = keptOffset
        vocalRemovalEnabled = keptVocal
        vocalRemovalStrength = keptStrength
        vocalRemovalPreserveBass = keptBass
        useTrim = keptTrim.0; trimStart = keptTrim.1; trimEnd = keptTrim.2
    }

    mutating func applyBatchSync(fromLineID sourceID: Int?, options: LyricsVideoBatchSyncOptions? = nil) {
        let opt = options ?? batchSync
        let src = sourceID.flatMap { lineOverrides[$0] }
        if opt.syncFontSize, let sz = src?.fontSize { baseFont.fontSize = sz }
        if opt.syncFontFamily, let src {
            if let v = src.fontChoice { baseFont.fontChoice = v }
            if let v = src.weight { baseFont.weight = v }
            if let v = src.isItalic { baseFont.isItalic = v }
            if let v = src.isUppercase { baseFont.isUppercase = v }
            if let v = src.tracking { baseFont.tracking = v }
            if let v = src.strokeWidth { baseFont.strokeWidth = v }
        }
        if opt.syncPosition, let src {
            if let v = src.offsetX { offsetX = min(max(offsetX + v, -0.35), 0.35) }
            if let v = src.offsetY { offsetY = min(max(offsetY + v, -0.35), 0.35) }
            if let v = src.rotationDeg { rotationZDeg = min(max(rotationZDeg + v, -20), 20) }
        }
        if opt.syncColors, let src {
            if let v = src.activeColor { activeColor = v }
            if let v = src.accentColor { accentColor = v }
            if let v = src.textLabel { textLabel = v }
        }
        if opt.syncMotionAndFill, let src {
            if let v = src.motionStyle { motionStyle = v }
            if let v = src.fillMode { textFillMode = v }
            if let v = src.textLabel { textLabel = v }
        }
        for key in Array(lineOverrides.keys) {
            guard var ov = lineOverrides[key] else { continue }
            if opt.syncFontSize { ov.fontSize = nil }
            if opt.syncFontFamily {
                ov.fontChoice = nil; ov.weight = nil; ov.isItalic = nil
                ov.isUppercase = nil; ov.tracking = nil; ov.strokeWidth = nil
            }
            if opt.syncPosition { ov.offsetX = nil; ov.offsetY = nil; ov.rotationDeg = nil }
            if opt.syncColors { ov.activeColor = nil; ov.accentColor = nil; ov.textLabel = nil }
            if opt.syncMotionAndFill { ov.motionStyle = nil; ov.fillMode = nil; ov.textLabel = nil }
            lineOverrides[key] = ov.isEmpty ? nil : ov
        }
    }

    mutating func clearAllLineOverrides() {
        lineOverrides.removeAll()
    }

    func effectiveFontStyle(forLineID id: Int) -> LyricsVideoFontStyle {
        guard let ov = lineOverrides[id], !ov.isEmpty else { return baseFont }
        var s = baseFont
        if let v = ov.fontChoice { s.fontChoice = v }
        if let v = ov.fontSize { s.fontSize = v }
        if ov.isEmphasis && ov.fontSize == nil { s.fontSize = min(140, s.fontSize * 1.55) }
        if ov.isEmphasis && ov.weight == nil { s.weight = max(s.weight, 800) }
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

    func resolvedKeywordIndices(forLineID id: Int, words: [String], activeWordIndex: Int) -> Set<Int> {
        var set = lineOverrides[id]?.keywordWordIndices ?? []
        guard !words.isEmpty else { return set }
        switch keywordMode {
        case .off:
            break
        case .lastWord:
            set.insert(words.count - 1)
        case .newestWord:
            if activeWordIndex >= 0 && activeWordIndex < words.count { set.insert(activeWordIndex) }
        case .longestWord:
            if let best = words.indices.max(by: { words[$0].count < words[$1].count }), words[best].count >= 3 {
                set.insert(best)
            }
        case .customList:
            let targets = Set(
                keywordCustomWords
                    .lowercased()
                    .split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "|" || $0 == "\n" })
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            )
            if !targets.isEmpty {
                for (i, w) in words.enumerated() {
                    let clean = w.lowercased().trimmingCharacters(in: .punctuationCharacters)
                    if targets.contains(clean) || targets.contains(w.lowercased()) {
                        set.insert(i)
                    }
                }
            }
        }
        return set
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

    func clipIndexAndLocalTime(at elapsed: Double, lineIndex: Int? = nil) -> (index: Int, nextIndex: Int?, localTime: Double, crossfade: Double)? {
        guard !mediaClips.isEmpty else { return nil }
        if cutOnLineChange, let li = lineIndex, mediaClips.count > 1 {
            let idx = abs(li) % mediaClips.count
            return (idx, (idx + 1) % mediaClips.count, max(0, elapsed), 0)
        }
        if cutOnBeat, mediaClips.count > 1 {
            let beatDur = 60.0 / max(60, min(200, bpm))
            let slotDur = beatDur * 2.0
            let slot = max(0, Int(floor(elapsed / slotDur)))
            let local = elapsed - Double(slot) * slotDur
            let idx = slot % mediaClips.count
            let next = (idx + 1) % mediaClips.count
            let transDur = (clipTransition == .hardCut) ? 0 : min(0.22, slotDur * 0.25)
            let rem = slotDur - local
            let cf = (transDur > 0 && rem < transDur) ? min(1, max(0, 1.0 - rem / transDur)) : 0
            return (idx, next, local, cf)
        }
        let durations = mediaClips.map { max(0.8, $0.duration) }
        let total = durations.reduce(0, +)
        guard total > 0 else { return nil }
        let wrapped = elapsed.truncatingRemainder(dividingBy: total)
        let t = wrapped < 0 ? wrapped + total : wrapped
        var acc: Double = 0
        let fadeDur: Double = (mediaClips.count > 1 && clipTransition != .hardCut) ? (clipTransition == .dissolve ? 0.45 : 0.26) : 0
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
                return (i, mediaClips.count > 1 ? (i + 1) % mediaClips.count : nil, local, 0)
            }
            acc += d
        }
        return (0, nil, 0, 0)
    }
}

// MARK: - Shared WYSIWYG CoreGraphics + CoreText Frame Renderer

enum LyricsVideoFrameRenderer {
    private static var ciContext: CIContext { LyricsVideoRenderCache.sharedCIContext }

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

    /// Pre-bakes a fully static background (base + image + frame mask + grade + dim + tint + vignette + veil + static mask overlay)
    /// into a flat BGRA byte buffer and CGImage once before the parallel export loop.
    static func bakeStaticBackground(
        size: CGSize,
        project: LyricsVideoProject,
        primaryBackground: CGImage?,
        into cache: LyricsVideoRenderCache
    ) {
        let w = Int(size.width.rounded())
        let h = Int(size.height.rounded())
        guard w > 0, h > 0, let ctx = LyricsVideoRenderCache.makeBitmapContext(width: w, height: h) else { return }
        let rect = CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h))
        let scale = min(rect.width, rect.height) / 720.0
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .medium

        let hasOpaqueFullBG = (project.backgroundMode == .userMedia || project.backgroundMode == .artworkBlur)
            && primaryBackground != nil
            && project.backgroundFit == .fill
            && (project.frameMask == .full || project.frameMask == .crtBezel || project.frameMask == .goldBorder || project.frameMask == .waterReflection)
        if !hasOpaqueFullBG {
            drawBaseGradient(into: ctx, rect: rect, project: project)
        }
        if project.backgroundMode == .userMedia || project.backgroundMode == .artworkBlur {
            LyricsVideoEffectsRenderer.drawFrameMaskBackground(
                primaryBackground, into: ctx, rect: rect, mask: project.frameMask, scale: scale, beatPhase: 0
            ) { cg, target in
                drawBackgroundImage(cg, into: ctx, rect: target, fit: project.backgroundFit, motion: .none, time: 0, duration: 1, energy: 0, alpha: 1.0)
            }
        }
        LyricsVideoEffectsRenderer.drawColorGrade(into: ctx, rect: rect, grade: project.colorGrade)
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
        LyricsVideoEffectsRenderer.drawContrastVeil(into: ctx, rect: rect, veil: project.contrastVeil)
        ctx.restoreGState()

        if let raw = ctx.data {
            let bpr = ctx.bytesPerRow
            cache.bakedStaticBackgroundBGRA = Data(bytes: raw, count: bpr * h)
            cache.bakedStaticBackgroundBytesPerRow = bpr
        }
        cache.bakedStaticBackground = ctx.makeImage()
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
        audioEnergy: Double,
        elapsed: Double? = nil,
        exportDuration: Double? = nil,
        cache: LyricsVideoRenderCache? = nil
    ) -> UIImage? {
        let w = max(64, Int(size.width))
        let h = max(64, Int(size.height))
        guard let ctx = LyricsVideoRenderCache.makeBitmapContext(width: w, height: h) else { return nil }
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
            audioEnergy: audioEnergy,
            elapsed: elapsed,
            exportDuration: exportDuration,
            skipBackgroundIfBaked: false,
            cache: cache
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
        audioEnergy: Double,
        elapsed: Double? = nil,
        exportDuration: Double? = nil,
        skipBackgroundIfBaked: Bool = false,
        cache: LyricsVideoRenderCache? = nil
    ) {
        let shortSide = min(size.width, size.height)
        let scale = shortSide / 720.0
        let rect = CGRect(origin: .zero, size: size)
        let lyricTime = time + project.lyricTimeOffset
        let range = project.effectiveClipRange(trackDuration: duration)
        let localElapsed = elapsed ?? max(0, time - range.start)
        let totalExportDur = exportDuration ?? max(1.0, range.end - range.start)
        let activeIdx = activeLineIndex(at: lyricTime, in: lines, syncMode: syncMode)
        let beatDur = 60.0 / max(60.0, min(200.0, project.bpm))
        let beatIndex = max(0, Int(floor(time / beatDur)))
        let beatPhase = (time / beatDur) - floor(time / beatDur) // 0..1 within beat
        let beatHit = pow(max(0, 1.0 - beatPhase * 4.5), 2.0)

        let strobeInverted: Bool = {
            switch project.bicolorStrobe {
            case .off: return false
            case .perPhrase: return max(0, activeIdx) % 2 == 1
            case .perBeat: return (beatIndex / 2) % 2 == 1
            }
        }()

        ctx.saveGState()
        // Flip into top-left UIKit coordinates
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .medium

        // Optional beat zoom burst & micro-shake on the whole camera
        let camZoom = 1.0 + CGFloat(project.beatZoomBurst * beatHit * 0.08)
        let transZoom: CGFloat = (project.clipTransition == .zoomBurst && crossfade > 0.005)
            ? (1.0 + CGFloat(sin(crossfade * .pi)) * 0.14)
            : 1.0
        let shakeAmp = CGFloat(project.beatShake * beatHit * 9.0) * scale
        let shakeX = shakeAmp > 0.1 ? CGFloat(sin(time * 91.0)) * shakeAmp : 0
        let shakeY = shakeAmp > 0.1 ? CGFloat(cos(time * 73.0)) * shakeAmp : 0
        if abs(camZoom * transZoom - 1.0) > 0.001 || shakeAmp > 0.1 {
            ctx.translateBy(x: rect.midX + shakeX, y: rect.midY + shakeY)
            ctx.scaleBy(x: camZoom * transZoom, y: camZoom * transZoom)
            ctx.translateBy(x: -rect.midX, y: -rect.midY)
        }

        let usedBakedBG: Bool
        if skipBackgroundIfBaked && cache?.bakedStaticBackground != nil {
            usedBakedBG = true
        } else if let baked = cache?.bakedStaticBackground {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: rect.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(baked, in: rect)
            ctx.restoreGState()
            usedBakedBG = true
        } else {
            usedBakedBG = false
        }

        let bakedOverlay = cache?.bakedStaticOverlay

        if !usedBakedBG {
            let coversFullOpaque = project.bicolorStrobe == .off
                && (project.backgroundMode == .userMedia || project.backgroundMode == .artworkBlur)
                && primaryBackground != nil
                && project.backgroundFit == .fill
                && !(project.clipTransition == .whipPan && crossfade > 0.005 && nextBackground != nil)
                && (project.frameMask == .full || project.frameMask == .crtBezel || project.frameMask == .goldBorder || project.frameMask == .waterReflection)

            // 1) Base background fill / gradient (or bicolor strobe card base)
            if project.bicolorStrobe != .off && (project.backgroundMode == .gradient || project.backgroundMode == .solidOLED) {
                let bg = strobeInverted ? project.strobeSecondaryBG : project.strobePrimaryBG
                ctx.setFillColor(bg.cgColor)
                ctx.fill(rect)
            } else if !coversFullOpaque {
                drawBaseGradient(into: ctx, rect: rect, project: project)
            }

            // 2) Photo / video / blurred artwork background with frame mask & transition
            if project.backgroundMode == .userMedia || project.backgroundMode == .artworkBlur {
                if project.clipTransition == .whipPan && crossfade > 0.005, let bg = primaryBackground, let nextBG = nextBackground {
                    let eased = 1.0 - pow(1.0 - crossfade, 3.0)
                    let shift = rect.width * CGFloat(eased)
                    drawBackgroundImage(bg, into: ctx, rect: rect.offsetBy(dx: -shift, dy: 0), fit: project.backgroundFit, motion: project.backgroundMotion, time: time, duration: duration, energy: audioEnergy, alpha: 1.0)
                    drawBackgroundImage(nextBG, into: ctx, rect: rect.offsetBy(dx: rect.width - shift, dy: 0), fit: project.backgroundFit, motion: project.backgroundMotion, time: time, duration: duration, energy: audioEnergy, alpha: 1.0)
                } else {
                    LyricsVideoEffectsRenderer.drawFrameMaskBackground(
                        primaryBackground,
                        into: ctx,
                        rect: rect,
                        mask: project.frameMask,
                        scale: scale,
                        beatPhase: beatPhase
                    ) { cg, target in
                        drawBackgroundImage(cg, into: ctx, rect: target, fit: project.backgroundFit, motion: project.backgroundMotion, time: time, duration: duration, energy: audioEnergy, alpha: 1.0)
                    }
                    if let nextBG = nextBackground, crossfade > 0.005, project.clipTransition == .dissolve {
                        LyricsVideoEffectsRenderer.drawFrameMaskBackground(
                            nextBG,
                            into: ctx,
                            rect: rect,
                            mask: project.frameMask,
                            scale: scale,
                            beatPhase: beatPhase
                        ) { cg, target in
                            drawBackgroundImage(cg, into: ctx, rect: target, fit: project.backgroundFit, motion: project.backgroundMotion, time: time, duration: duration, energy: audioEnergy, alpha: crossfade)
                        }
                    }
                }
            }

            // 3) Color grade + dim scrim + tint + vignette + contrast veil + strobe wash
            LyricsVideoEffectsRenderer.drawColorGrade(into: ctx, rect: rect, grade: project.colorGrade)
            if project.bicolorStrobe != .off && (project.backgroundMode == .userMedia || project.backgroundMode == .artworkBlur) {
                let wash = strobeInverted ? project.strobeSecondaryBG.withAlpha(0.84) : project.strobePrimaryBG.withAlpha(0.68)
                ctx.setFillColor(wash.cgColor)
                ctx.fill(rect)
            } else if project.backgroundDim > 0.005 {
                ctx.setFillColor(LyricsVideoRGBA(r: 0, g: 0, b: 0, a: project.backgroundDim).cgColor)
                ctx.fill(rect)
            }
            if project.tintColor.a > 0.005 {
                ctx.setFillColor(project.tintColor.cgColor)
                ctx.fill(rect)
            }
            if bakedOverlay == nil && project.vignetteStrength > 0.01 {
                drawVignette(into: ctx, rect: rect, strength: project.vignetteStrength)
            }
            LyricsVideoEffectsRenderer.drawContrastVeil(into: ctx, rect: rect, veil: project.contrastVeil)
        }

        // Optional blurred Spotify UI backdrop (R33)
        if project.showTrackInfo && project.trackCardStyle == .blurredUIBackdrop {
            LyricsVideoEffectsRenderer.drawSpotifyCard(
                into: ctx, size: size, scale: scale, title: title, artist: artist,
                artwork: artwork, time: time, duration: duration, isBlurredBackdrop: true,
                titleFontChoice: project.titleFontChoice
            )
        }

        // 4) Optional intro flash title (R30) before lyrics begin
        let showingIntroFlash: Bool = {
            guard project.introFlashEnabled else { return false }
            if activeIdx >= 0 && localElapsed >= project.introFlashDuration { return false }
            return LyricsVideoEffectsRenderer.drawIntroFlashTitle(
                into: ctx, size: size, scale: scale,
                wordsCSV: project.introFlashWords, elapsed: localElapsed,
                introDuration: project.introFlashDuration
            )
        }()

        // 4b) Circular waves sit behind the spinning vinyl/CD; player widget sits behind lyrics so text stays readable
        let isCircleWave = (project.visualizerStyle == .circleRadial || project.visualizerStyle == .circleRing)
        if project.showVisualizer && isCircleWave {
            LyricsVideoWidgetsRenderer.drawVisualizer(into: ctx, size: size, scale: scale, project: project, time: time, energy: audioEnergy, cache: cache)
        }
        if !showingIntroFlash && project.showTrackInfo && project.trackCardStyle != .none && project.trackCardStyle != .blurredUIBackdrop {
            LyricsVideoWidgetsRenderer.drawPlayerWidget(
                into: ctx, size: size, scale: scale, project: project,
                title: title, artist: artist, artwork: artwork, time: time, duration: duration, cache: cache
            )
        }

        // 5) Synced lyrics block
        if !showingIntroFlash {
            let fillTexture = nextBackground ?? primaryBackground ?? artwork
            let lyricScale = scale * CGFloat(min(max(project.lyricsScale, 0.45), 2.2))
            drawLyrics(
                into: ctx,
                size: size,
                scale: lyricScale,
                time: time,
                lyricTime: lyricTime,
                duration: duration,
                project: project,
                lines: lines,
                syncMode: syncMode,
                translations: translations,
                strobeInverted: strobeInverted,
                beatPhase: beatPhase,
                fillTexture: fillTexture,
                cache: cache
            )
        }

        // 6) Water reflection & chromatic aberration (share a single snapshot when both active)
        let needsWater = (project.frameMask == .waterReflection)
        let needsChromatic = (project.chromaticAberration > 0.04)
        let sharedSnap: CGImage? = (needsWater && needsChromatic) ? ctx.makeImage() : nil
        if needsWater {
            LyricsVideoEffectsRenderer.applyWaterReflection(into: ctx, size: size, time: time, scale: scale, existingSnapshot: sharedSnap)
        }

        // 7) Atmospheric particles, light leaks, clip transitions, grain & chromatic aberration
        LyricsVideoEffectsRenderer.drawParticles(
            into: ctx, rect: rect, style: project.particleStyle,
            intensity: project.particleIntensity, time: time, scale: scale, accentColor: project.accentColor
        )
        if project.lightLeakIntensity > 0.02 {
            let leakAmt = project.lightLeakIntensity * (0.28 + 0.72 * beatHit)
            LyricsVideoEffectsRenderer.drawLightLeakBurst(into: ctx, rect: rect, intensity: leakAmt, time: time)
        }
        if crossfade > 0.005 {
            LyricsVideoEffectsRenderer.drawTransitionOverlay(into: ctx, rect: rect, transition: project.clipTransition, progress: crossfade, scale: scale)
        }
        LyricsVideoEffectsRenderer.drawFilmGrain(into: ctx, rect: rect, intensity: project.filmGrain, time: time, scale: scale, cache: cache)
        if needsChromatic {
            LyricsVideoEffectsRenderer.applyChromaticAberration(into: ctx, size: size, strength: project.chromaticAberration, scale: scale, existingSnapshot: sharedSnap)
        }
        if !usedBakedBG, let bakedOverlay {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: rect.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(bakedOverlay, in: rect)
            ctx.restoreGState()
        } else {
            LyricsVideoEffectsRenderer.drawFrameMaskOverlay(into: ctx, rect: rect, mask: project.frameMask, scale: scale, cache: cache)
        }

        // 8) Linear / edge music waves, sticker, floating overlays & watermark
        if project.showVisualizer && !isCircleWave {
            LyricsVideoWidgetsRenderer.drawVisualizer(into: ctx, size: size, scale: scale, project: project, time: time, energy: audioEnergy, cache: cache)
        }
        LyricsVideoEffectsRenderer.drawSticker(into: ctx, size: size, scale: scale, emoji: project.stickerEmoji, time: time)
        LyricsVideoOverlaysRenderer.drawOverlays(
            into: ctx, size: size, scale: scale, overlays: project.overlays,
            time: time, audioEnergy: audioEnergy, bpm: project.bpm, cache: cache
        )
        let wmFG = strobeInverted ? project.strobePrimaryBG : project.activeColor
        LyricsVideoEffectsRenderer.drawWatermark(into: ctx, size: size, scale: scale, position: project.watermarkPosition, text: project.watermarkText, fgColor: wmFG)

        // 9) Optional outro "MADE BY" end card & star wipe bookend (R32)
        if project.outroEnabled {
            _ = LyricsVideoEffectsRenderer.drawOutroEndCard(
                into: ctx, size: size, scale: scale, text: project.outroText,
                bg: project.strobePrimaryBG, elapsed: localElapsed, exportDuration: totalExportDur
            )
        }
        if project.clipTransition == .starWipe {
            LyricsVideoEffectsRenderer.drawStarWipeBookend(into: ctx, rect: rect, elapsed: localElapsed, exportDuration: totalExportDur, scale: scale)
        }

        ctx.restoreGState()
    }

    private static func drawBaseGradient(into ctx: CGContext, rect: CGRect, project: LyricsVideoProject) {
        if project.backgroundMode == .solidOLED {
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(rect)
            return
        }
        let colors = [project.gradientTop.cgColor, project.gradientBottom.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: colors, locations: [0, 1]) {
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
        switch motion {
        case .none:
            break
        case .kenBurns:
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
        _ = duration
    }

    private static func drawVignette(into ctx: CGContext, rect: CGRect, strength: Double) {
        let colors = [
            LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0).cgColor,
            LyricsVideoRGBA(r: 0, g: 0, b: 0, a: strength * 0.72).cgColor
        ] as CFArray
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let inner = min(rect.width, rect.height) * 0.28
        let outer = hypot(rect.width, rect.height) * 0.56
        if let grad = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: colors, locations: [0, 1]) {
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: inner, endCenter: center, endRadius: outer, options: [.drawsAfterEndLocation])
        }
    }

    private static func drawLyrics(
        into ctx: CGContext,
        size: CGSize,
        scale: CGFloat,
        time: Double,
        lyricTime: Double,
        duration: Double,
        project: LyricsVideoProject,
        lines: [LyricLine],
        syncMode: LyricSyncMode,
        translations: [Int: String],
        strobeInverted: Bool,
        beatPhase: Double,
        fillTexture: CGImage?,
        cache: LyricsVideoRenderCache?
    ) {
        guard !lines.isEmpty else {
            let font = CustomFontManager.resolvedStudioUIFont(choice: project.baseFont.fontChoice, size: 28 * scale, weight: 600)
            let attr = NSAttributedString(string: "Chưa có lời bài hát", attributes: [.font: font, .foregroundColor: project.inactiveColor.uiColor])
            let l = CTLineCreateWithAttributedString(attr)
            let bounds = CTLineGetBoundsWithOptions(l, [])
            drawCTLine(l, at: CGPoint(x: size.width * 0.5 - bounds.width * 0.5, y: size.height * 0.5), into: ctx, shadow: nil, shadowRadius: 0)
            return
        }

        let activeIdx = activeLineIndex(at: lyricTime, in: lines, syncMode: syncMode)
        let currentIdx = max(0, min(lines.count - 1, activeIdx < 0 ? 0 : activeIdx))
        let activeLine = lines[currentIdx]
        let nextStart = (currentIdx + 1 < lines.count) ? lines[currentIdx + 1].time : max(activeLine.time + 2.5, duration)
        let lineEnd = activeLine.endTime.map { max(activeLine.time + 0.15, $0) } ?? max(activeLine.time + 0.25, nextStart)
        let lineDur = max(0.20, lineEnd - activeLine.time)
        let elapsed = activeIdx >= 0 ? max(0, lyricTime - activeLine.time) : 0
        let remaining = max(0, lineEnd - lyricTime)
        let lineProgress = min(1.0, max(0.0, elapsed / lineDur))

        let rotStep: LyricsVideoAutoRotateStep? = project.autoRotateStylePerLine
            ? LyricsVideoAutoRotator.step(forLineIndex: currentIdx, fonts: project.autoRotateFonts, motions: project.autoRotateMotions, baseFill: project.textFillMode)
            : nil
        let ov = project.lineOverrides[activeLine.id]
        let effectiveMotion = ov?.motionStyle ?? rotStep?.motion ?? project.motionStyle
        let effectiveFill = ov?.fillMode ?? rotStep?.fillMode ?? project.textFillMode
        let effectiveLabel = ov?.textLabel ?? project.textLabel

        let isLeftCol = (project.layoutPreset == .leftStackedColumn)
        let maxTextW = size.width * (isLeftCol ? (project.aspect.isLandscape ? 0.52 : 0.78) : (project.aspect.isLandscape ? 0.78 : 0.86))
        let baseAnchorX: CGFloat = isLeftCol ? (size.width * 0.06 + maxTextW * 0.5) : (size.width * 0.5)
        let baseAnchorY: CGFloat = {
            switch project.layoutPreset {
            case .centerSpotlight, .scrollingThreeLine, .bilingualFocus, .oneWordPerBeat, .stackedLockup, .diegeticUI:
                return size.height * (project.frameMask == .waterReflection ? 0.54 : 0.50)
            case .leftStackedColumn: return size.height * 0.44
            case .karaokeDualLine: return size.height * 0.68
            case .cinemaBottom: return size.height * 0.78
            case .minimalTop: return size.height * 0.28
            }
        }()
        let extraOX = ov?.offsetX ?? (rotStep?.offsetX ?? 0)
        let extraOY = ov?.offsetY ?? (rotStep?.offsetY ?? 0)
        let centerX = baseAnchorX + CGFloat(project.offsetX + extraOX) * size.width
        let anchorY = baseAnchorY + CGFloat(project.offsetY + extraOY) * size.height
        let boxLeft = isLeftCol ? (size.width * 0.06 + CGFloat(project.offsetX + extraOX) * size.width) : (centerX - maxTextW * 0.5)

        let activeBaseCol: LyricsVideoRGBA = strobeInverted ? project.strobePrimaryBG : project.effectiveActiveColor(forLineID: activeLine.id)
        let strokeBaseCol: LyricsVideoRGBA = strobeInverted ? project.strobePrimaryBG : project.strokeColor
        let accentBaseCol: LyricsVideoRGBA = strobeInverted ? project.strobePrimaryBG.withAlpha(0.72) : project.effectiveAccentColor(forLineID: activeLine.id)

        var actStyle = project.effectiveFontStyle(forLineID: activeLine.id)
        if let rotStep, ov?.fontChoice == nil {
            actStyle.fontChoice = rotStep.fontChoice
            actStyle.weight = rotStep.weight
            actStyle.isItalic = rotStep.isItalic
            actStyle.isUppercase = rotStep.isUppercase
            if ov?.fontSize == nil { actStyle.fontSize = min(140, actStyle.fontSize * rotStep.sizeMultiplier) }
        }
        if effectiveMotion == .editorialSerif && ov?.fontChoice == nil && rotStep == nil {
            actStyle.fontChoice = "PlayfairDisplay-Regular"
        }

        let exitWindow = min(0.28, lineDur * 0.24)
        let exitOffsetX: CGFloat = (project.stanzaExitEnabled && project.exitStyle == .none && activeIdx >= 0 && remaining < exitWindow && exitWindow > 0.05)
            ? -size.width * 0.55 * CGFloat(pow(1.0 - remaining / exitWindow, 2.6))
            : 0
        let styleExitProgress: Double = (project.exitStyle != .none && activeIdx >= 0 && remaining < 0.35 && lineDur > 0.45)
            ? min(1.0, max(0.0, 1.0 - remaining / 0.35))
            : 0
        let totalRotDeg = project.rotationZDeg + (ov?.rotationDeg ?? rotStep?.rotationDeg ?? 0)
        let skewY = project.perspectiveSkewY
        let customShadowOffset = CGSize(width: CGFloat(project.shadowOffsetX) * scale, height: CGFloat(project.shadowOffsetY) * scale)

        let needsTokenized: Bool = {
            if project.layoutPreset == .leftStackedColumn || project.layoutPreset == .oneWordPerBeat || project.layoutPreset == .stackedLockup || project.layoutPreset == .diegeticUI { return true }
            if effectiveFill != .solid { return true }
            if effectiveLabel.shape != .none && effectiveLabel.perWord { return true }
            if project.outerStrokeWidth > 0.1 { return true }
            if project.keywordMode != .off || !(ov?.keywordWordIndices.isEmpty ?? true) { return true }
            switch effectiveMotion {
            case .wordBuild, .blurSmear, .letterStagger, .oneWordBeat, .squashStretch, .springDrop, .zAxisSnap, .popBounce,
                 .flipX, .swingIn, .glitchIn, .elasticPop, .revealMask, .karaokePill:
                return true
            case .appleGlow, .karaokeSweep, .spotifyFlow, .cinemaFade, .typewriter, .waveBounce, .editorialSerif,
                 .typewriterBlock, .typewriterPipe, .slideUp, .slideLeft, .zoomIn, .riseFade:
                return false
            }
        }()

        if needsTokenized {
            ctx.saveGState()
            if styleExitProgress > 0.001 {
                let exitAlpha = LyricsVideoTextEffects.applyExitTransform(into: ctx, style: project.exitStyle, progress: styleExitProgress, size: size, scale: scale)
                ctx.setAlpha(exitAlpha)
            }
            applyBlockTransform(ctx: ctx, pivot: CGPoint(x: isLeftCol ? boxLeft : centerX, y: anchorY), rotationDeg: totalRotDeg, skewY: skewY, tx: exitOffsetX, ty: 0)
            drawTokenizedActiveLine(
                into: ctx,
                line: activeLine,
                lineIndex: currentIdx,
                isActive: activeIdx >= 0,
                syncMode: syncMode,
                time: time,
                lyricTime: lyricTime,
                elapsed: elapsed,
                lineDur: lineDur,
                lineProgress: lineProgress,
                style: actStyle,
                motion: effectiveMotion,
                fillMode: effectiveFill,
                labelStyle: effectiveLabel,
                project: project,
                scale: scale,
                boxLeft: boxLeft,
                centerX: centerX,
                anchorY: anchorY,
                maxWidth: maxTextW,
                activeColor: activeBaseCol,
                strokeColor: strokeBaseCol,
                accentColor: accentBaseCol,
                shadowOffset: customShadowOffset,
                fillTexture: fillTexture,
                translation: translations[activeLine.id] ?? activeLine.translation,
                cache: cache
            )
            ctx.restoreGState()
            return
        }

        // Standard smooth line / sweep / typewriter path
        let indicesToDraw: [(idx: Int, role: Int)]
        switch project.layoutPreset {
        case .centerSpotlight, .cinemaBottom, .minimalTop, .bilingualFocus, .leftStackedColumn, .oneWordPerBeat, .stackedLockup, .diegeticUI:
            indicesToDraw = [(currentIdx, 0)]
        case .karaokeDualLine:
            indicesToDraw = currentIdx + 1 < lines.count ? [(currentIdx, 0), (currentIdx + 1, 1)] : [(currentIdx, 0)]
        case .scrollingThreeLine:
            var list: [(Int, Int)] = []
            if currentIdx - 1 >= 0 && activeIdx >= 0 { list.append((currentIdx - 1, -1)) }
            list.append((currentIdx, 0))
            if currentIdx + 1 < lines.count { list.append((currentIdx + 1, 1)) }
            if currentIdx + 2 < lines.count { list.append((currentIdx + 2, 2)) }
            indicesToDraw = list
        }

        struct MeasuredRow {
            let idx: Int
            let role: Int
            let text: String
            let font: UIFont
            let ctLines: [CTLine]
            let lineHeight: CGFloat
            let totalHeight: CGFloat
            let style: LyricsVideoFontStyle
            let translationCTLines: [CTLine]
            let translationHeight: CGFloat
        }

        let rows: [MeasuredRow] = indicesToDraw.map { entry in
            let l = lines[entry.idx]
            let isAct = (entry.role == 0 && activeIdx >= 0)
            let style = isAct ? actStyle : project.effectiveFontStyle(forLineID: l.id)
            let sizeFactor: CGFloat = isAct ? 1.0 : (abs(entry.role) == 1 ? 0.72 : 0.62)
            let pt = CGFloat(style.fontSize) * scale * sizeFactor
            let font = CustomFontManager.resolvedStudioUIFont(
                choice: style.fontChoice,
                size: pt,
                weight: isAct ? style.weight : max(300, style.weight - 150),
                italic: style.isItalic
            )
            let rawText = style.isUppercase ? l.text.uppercased() : l.text
            let ctLines = layoutCTLines(
                text: rawText, font: font, tracking: CGFloat(style.tracking) * scale,
                maxWidth: maxTextW, alignment: project.alignment.ctAlignment,
                color: isAct ? activeBaseCol : project.inactiveColor.withAlpha(1.0),
                strokeColor: (isAct && style.strokeWidth > 0.05) ? strokeBaseCol : nil,
                strokeWidth: isAct ? CGFloat(style.strokeWidth) : 0,
                cache: cache
            )
            let lh = (font.ascender - font.descender + font.leading) + CGFloat(style.lineSpacing) * scale * sizeFactor
            let totalH = max(lh, CGFloat(ctLines.count) * lh)

            var transLines: [CTLine] = []
            var transH: CGFloat = 0
            if isAct && project.showTranslation,
               let tr = (translations[l.id] ?? l.translation)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !tr.isEmpty {
                let tFont = CustomFontManager.resolvedStudioUIFont(choice: project.translationFontChoice, size: pt * 0.52, weight: 500, italic: true)
                transLines = layoutCTLines(text: tr, font: tFont, tracking: 0, maxWidth: maxTextW, alignment: project.alignment.ctAlignment, color: activeBaseCol.withAlpha(0.78), cache: cache)
                let tlh = tFont.ascender - tFont.descender + 4 * scale
                transH = CGFloat(transLines.count) * tlh + 10 * scale
            }
            return MeasuredRow(idx: entry.idx, role: entry.role, text: rawText, font: font, ctLines: ctLines, lineHeight: lh, totalHeight: totalH, style: style, translationCTLines: transLines, translationHeight: transH)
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

        let entryT = min(1.0, elapsed / 0.34)
        let entryEase = 1.0 - pow(1.0 - entryT, 3.0)
        let glowAlpha = min(1.0, max(0.55, project.glowColor.a) * project.glowIntensity)
        let effectiveShadow = project.glowRadius > 0.5 ? project.glowColor.withAlpha(glowAlpha) : project.shadowColor

        for (i, row) in rows.enumerated() {
            let lineObj = lines[row.idx]
            let isAct = (row.role == 0 && activeIdx >= 0)
            let topY = rowTops[i]

            ctx.saveGState()
            if !isAct {
                let alpha = row.role == -1 ? 0.34 : (row.role == 1 ? 0.52 : 0.30)
                ctx.setAlpha(CGFloat(alpha))
                drawWrappedCTLines(
                    precomputed: row.ctLines,
                    text: row.text, font: row.font, style: row.style, scale: scale,
                    boxLeft: boxLeft, maxWidth: maxTextW, topY: topY, lineHeight: row.lineHeight,
                    alignment: project.alignment, color: project.inactiveColor.withAlpha(1.0),
                    strokeColor: nil, shadowColor: project.shadowColor.withAlpha(0.35),
                    shadowOffset: customShadowOffset, cache: cache, into: ctx
                )
            } else {
                var dx: CGFloat = 0
                var dy: CGFloat = 0
                var sc: CGFloat = 1.0
                var fade: Double = 1.0
                switch effectiveMotion {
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
                case .slideUp:
                    dy = CGFloat(36.0 * (1.0 - entryEase)) * scale
                    fade = entryEase
                case .slideLeft:
                    dx = CGFloat(48.0 * (1.0 - entryEase)) * scale
                    fade = entryEase
                case .zoomIn:
                    sc = CGFloat(0.72 + 0.28 * entryEase)
                    fade = entryEase
                case .riseFade:
                    dy = CGFloat(24.0 * (1.0 - entryEase)) * scale
                    sc = CGFloat(0.96 + 0.04 * entryEase)
                    fade = entryEase
                case .karaokeSweep, .typewriter, .typewriterBlock, .typewriterPipe,
                     .wordBuild, .blurSmear, .letterStagger, .oneWordBeat, .squashStretch,
                     .springDrop, .zAxisSnap, .popBounce, .flipX, .swingIn, .glitchIn,
                     .elasticPop, .revealMask, .karaokePill:
                    break
                }
                if styleExitProgress > 0.001 {
                    let exitAlpha = LyricsVideoTextEffects.applyExitTransform(into: ctx, style: project.exitStyle, progress: styleExitProgress, size: size, scale: scale)
                    fade *= Double(exitAlpha)
                }
                applyBlockTransform(ctx: ctx, pivot: CGPoint(x: centerX, y: topY + row.totalHeight * 0.5), rotationDeg: totalRotDeg, skewY: skewY, tx: exitOffsetX + dx, ty: dy, scaleX: sc, scaleY: sc)
                ctx.setAlpha(CGFloat(fade))

                if effectiveLabel.shape != .none && !effectiveLabel.perWord {
                    let widths = row.ctLines.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }
                    let maxW = widths.max() ?? maxTextW * 0.4
                    let lx = alignedX(lineWidth: maxW, boxLeft: boxLeft, maxWidth: maxTextW, alignment: project.alignment)
                    let blockRect = CGRect(x: lx, y: topY, width: maxW, height: row.totalHeight + row.translationHeight * (row.translationCTLines.isEmpty ? 0 : 0.9))
                    LyricsVideoTextEffects.drawTextLabel(into: ctx, rect: blockRect, style: effectiveLabel, scale: scale, isLit: true)
                }

                if effectiveMotion == .editorialSerif {
                    let barX = (project.alignment == .trailing) ? (boxLeft + maxTextW + 10 * scale) : (boxLeft - 14 * scale)
                    let barRect = CGRect(x: barX, y: topY + 6 * scale, width: 4 * scale, height: max(12, row.totalHeight - 12 * scale))
                    ctx.setFillColor(accentBaseCol.cgColor)
                    ctx.addPath(LyricsVideoRenderCache.roundedRectPath(barRect, radius: 2 * scale))
                    ctx.fillPath()
                }

                let isTypewriter = (effectiveMotion == .typewriter || effectiveMotion == .typewriterBlock || effectiveMotion == .typewriterPipe)
                let usesSweep = (effectiveMotion == .karaokeSweep || effectiveMotion == .appleGlow || effectiveMotion == .waveBounce)
                if isTypewriter {
                    let totalChars = max(1, row.text.count)
                    let visibleChars = min(totalChars, max(1, Int(Double(totalChars) * min(1.0, 0.06 + 1.18 * lineProgress))))
                    let sub = String(row.text.prefix(visibleChars))
                    let blinkOn = Int(floor(lyricTime * 3.6)) % 2 == 0
                    let cursorGlyph = effectiveMotion == .typewriterBlock ? "▌" : "|"
                    let drawnText = sub + (blinkOn ? cursorGlyph : "")
                    var st = row.style
                    if project.glowRadius > 0.5 { st.shadowRadius = project.glowRadius }
                    drawWrappedCTLines(
                        precomputed: nil,
                        text: drawnText, font: row.font, style: st, scale: scale,
                        boxLeft: boxLeft, maxWidth: maxTextW, topY: topY, lineHeight: row.lineHeight,
                        alignment: project.alignment, color: activeBaseCol,
                        strokeColor: st.strokeWidth > 0.05 ? strokeBaseCol : nil,
                        shadowColor: effectiveShadow, shadowOffset: customShadowOffset, cache: cache, into: ctx
                    )
                } else if usesSweep {
                    let litCharFrac = sequentialCharUTF16Progress(text: row.text, line: lineObj, syncMode: syncMode, lyricTime: lyricTime, lineProgress: lineProgress)
                    drawSequentialSweepCTLines(
                        text: row.text, font: row.font, style: row.style, scale: scale,
                        boxLeft: boxLeft, maxWidth: maxTextW, topY: topY, lineHeight: row.lineHeight,
                        alignment: project.alignment, litUTF16Position: litCharFrac,
                        unlitColor: project.inactiveColor,
                        litColor: effectiveMotion == .karaokeSweep ? accentBaseCol : activeBaseCol,
                        strokeColor: row.style.strokeWidth > 0.05 ? strokeBaseCol : nil,
                        shadowColor: effectiveShadow, shadowOffset: customShadowOffset, cache: cache, into: ctx
                    )
                } else {
                    var st = row.style
                    if project.glowRadius > 0.5 { st.shadowRadius = project.glowRadius }
                    drawWrappedCTLines(
                        precomputed: row.ctLines,
                        text: row.text, font: row.font, style: st, scale: scale,
                        boxLeft: boxLeft, maxWidth: maxTextW, topY: topY, lineHeight: row.lineHeight,
                        alignment: project.alignment, color: activeBaseCol,
                        strokeColor: st.strokeWidth > 0.05 ? strokeBaseCol : nil,
                        shadowColor: effectiveShadow, shadowOffset: customShadowOffset, cache: cache, into: ctx
                    )
                }

                if !row.translationCTLines.isEmpty {
                    let tTop = topY + row.totalHeight + 8 * scale
                    let tFont = CustomFontManager.resolvedStudioUIFont(choice: project.translationFontChoice, size: row.font.pointSize * 0.52, weight: 500, italic: true)
                    let tlh = tFont.ascender - tFont.descender + 4 * scale
                    let trShadow = project.shadowColor.withAlpha(0.45)
                    for (ti, tl) in row.translationCTLines.enumerated() {
                        let w = CGFloat(CTLineGetTypographicBounds(tl, nil, nil, nil))
                        let x = alignedX(lineWidth: w, boxLeft: boxLeft, maxWidth: maxTextW, alignment: project.alignment)
                        let by = tTop + CGFloat(ti) * tlh + tFont.ascender
                        let tKey = "tr|\(lineObj.id)|\(ti)|\(Int((tFont.pointSize * 2).rounded()))|\(LyricsVideoRenderCache.colorKey(activeBaseCol))"
                        drawCTLine(tl, at: CGPoint(x: x, y: by), into: ctx, shadow: trShadow, shadowRadius: 4 * scale, cacheKey: tKey, cache: cache)
                    }
                }
            }
            ctx.restoreGState()
        }
        _ = beatPhase
    }

    private struct TimedWordToken {
        let index: Int
        let text: String
        let startTime: Double
        let endTime: Double
    }

    private static func splitWordsWithTiming(line: LyricLine, lineEnd: Double, syncMode: LyricSyncMode) -> [TimedWordToken] {
        if syncMode == .wordSynced && !line.words.isEmpty {
            var out: [TimedWordToken] = []
            for (i, w) in line.words.enumerated() {
                let clean = w.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                let nxt = (i + 1 < line.words.count) ? line.words[i + 1].time : lineEnd
                out.append(TimedWordToken(index: out.count, text: clean, startTime: w.time, endTime: max(w.time + 0.06, w.endTime ?? nxt)))
            }
            if !out.isEmpty { return out }
        }
        let parts = line.text.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
        guard !parts.isEmpty else { return [] }
        let dur = max(0.2, lineEnd - line.time)
        let step = dur / Double(parts.count)
        return parts.enumerated().map { i, s in
            TimedWordToken(index: i, text: s, startTime: line.time + Double(i) * step, endTime: line.time + Double(i + 1) * step)
        }
    }

    private static func applyBlockTransform(
        ctx: CGContext,
        pivot: CGPoint,
        rotationDeg: Double,
        skewY: Double,
        tx: CGFloat = 0,
        ty: CGFloat = 0,
        scaleX: CGFloat = 1,
        scaleY: CGFloat = 1
    ) {
        guard abs(rotationDeg) > 0.05 || abs(skewY) > 0.002 || abs(tx) > 0.1 || abs(ty) > 0.1 || abs(scaleX - 1) > 0.001 || abs(scaleY - 1) > 0.001 else { return }
        ctx.translateBy(x: pivot.x + tx, y: pivot.y + ty)
        if abs(skewY) > 0.002 {
            ctx.concatenate(CGAffineTransform(a: 1.0, b: CGFloat(skewY), c: 0, d: 1.0, tx: 0, ty: 0))
        }
        if abs(rotationDeg) > 0.05 {
            ctx.rotate(by: CGFloat(rotationDeg * .pi / 180.0))
        }
        if abs(scaleX - 1) > 0.001 || abs(scaleY - 1) > 0.001 {
            ctx.scaleBy(x: scaleX, y: scaleY)
        }
        ctx.translateBy(x: -pivot.x, y: -pivot.y)
    }

    private static func drawTokenizedActiveLine(
        into ctx: CGContext,
        line: LyricLine,
        lineIndex: Int,
        isActive: Bool,
        syncMode: LyricSyncMode,
        time: Double,
        lyricTime: Double,
        elapsed: Double,
        lineDur: Double,
        lineProgress: Double,
        style: LyricsVideoFontStyle,
        motion: LyricsVideoMotionStyle,
        fillMode: LyricsVideoTextFillMode,
        labelStyle: LyricsVideoTextLabelStyle,
        project: LyricsVideoProject,
        scale: CGFloat,
        boxLeft: CGFloat,
        centerX: CGFloat,
        anchorY: CGFloat,
        maxWidth: CGFloat,
        activeColor: LyricsVideoRGBA,
        strokeColor: LyricsVideoRGBA,
        accentColor: LyricsVideoRGBA,
        shadowOffset: CGSize,
        fillTexture: CGImage?,
        translation: String?,
        cache: LyricsVideoRenderCache?
    ) {
        let tokens = splitWordsWithTiming(line: line, lineEnd: line.time + lineDur, syncMode: syncMode)
        guard !tokens.isEmpty else { return }
        var currentWordIdx = -1
        if isActive {
            for t in tokens where lyricTime >= t.startTime - 0.02 { currentWordIdx = t.index }
            if currentWordIdx < 0 { currentWordIdx = 0 }
        }
        let keywords = project.resolvedKeywordIndices(forLineID: line.id, words: tokens.map(\.text), activeWordIndex: currentWordIdx)
        let isOneWordMode = (project.layoutPreset == .oneWordPerBeat || motion == .oneWordBeat)

        // Optional mock track-list / article frame (R35)
        if project.layoutPreset == .diegeticUI {
            let boxW = min(maxWidth + 44 * scale, maxWidth * 1.12)
            let boxH = 180 * scale
            let r = CGRect(x: centerX - boxW * 0.5, y: anchorY - boxH * 0.5, width: boxW, height: boxH)
            ctx.saveGState()
            ctx.addPath(LyricsVideoRenderCache.roundedRectPath(r, radius: 16 * scale))
            ctx.setFillColor(UIColor(white: 0.96, alpha: 0.92).cgColor)
            ctx.fillPath()
            let dotColors: [UIColor] = [.systemRed, .systemYellow, .systemGreen]
            for (di, dc) in dotColors.enumerated() {
                ctx.setFillColor(dc.cgColor)
                ctx.fillEllipse(in: CGRect(x: r.minX + 16 * scale + CGFloat(di) * 16 * scale, y: r.minY + 14 * scale, width: 9 * scale, height: 9 * scale))
            }
            ctx.restoreGState()
        }

        let measureWordWidth: (String, UIFont, CGFloat) -> CGFloat = { str, fnt, kern in
            if let cache {
                let k = "mw|\(fnt.fontName)|\(Int((fnt.pointSize * 4).rounded()))|\(Int((kern * 4).rounded()))|\(str.utf8.count):\(str)"
                return cache.ctLine(forKey: k) {
                    CTLineCreateWithAttributedString(NSAttributedString(string: str, attributes: [.font: fnt, .kern: kern]))
                }.width
            }
            let ct = CTLineCreateWithAttributedString(NSAttributedString(string: str, attributes: [.font: fnt, .kern: kern]))
            return CGFloat(CTLineGetTypographicBounds(ct, nil, nil, nil))
        }

        // Single-word-per-beat mode (R05 / R07 / R31)
        if isOneWordMode {
            let tok = tokens[max(0, min(tokens.count - 1, currentWordIdx))]
            let wElapsed = max(0, lyricTime - tok.startTime)
            let isKW = keywords.contains(tok.index)
            var wordStr = (isKW && project.keywordUppercase) || style.isUppercase ? tok.text.uppercased() : tok.text
            if isKW && !project.keywordFontChoice.isEmpty && (project.keywordFontChoice.contains("Dancing") || project.keywordFontChoice.contains("Pacifico")) && !project.keywordUppercase {
                wordStr = tok.text.lowercased()
            }
            let basePt = CGFloat(style.fontSize) * scale * (isKW ? CGFloat(project.keywordScale) : 1.0)
            let fontChoice = (isKW && !project.keywordFontChoice.isEmpty) ? project.keywordFontChoice : style.fontChoice
            var font = CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: basePt, weight: style.weight, italic: isKW ? (project.keywordItalic || style.isItalic) : style.isItalic)
            let kern = CGFloat(style.tracking) * scale
            let measuredW = measureWordWidth(wordStr, font, kern)
            if measuredW > maxWidth && measuredW > 1 {
                let shrink = max(0.35, maxWidth / measuredW)
                font = CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: basePt * shrink, weight: style.weight, italic: isKW ? (project.keywordItalic || style.isItalic) : style.isItalic)
            }
            let col = isKW ? project.keywordColor : activeColor
            let glowAlpha = min(1.0, max(0.55, project.glowColor.a) * project.glowIntensity)
            let glow = isKW && project.keywordGlowColor.a > 0.05 ? project.keywordGlowColor : (project.glowRadius > 0.5 ? project.glowColor.withAlpha(glowAlpha) : project.shadowColor)
            let motionTF = wordMotionTransform(motion: motion, wordElapsed: wElapsed, wordIndex: tok.index, scale: scale)
            let jumpX: CGFloat = (project.bicolorStrobe == .perBeat && tokens.count > 2) ? CGFloat([-0.08, 0.0, 0.08][tok.index % 3]) * maxWidth : 0
            let w = measureWordWidth(wordStr, font, kern)
            ctx.saveGState()
            ctx.setAlpha(CGFloat(motionTF.alpha))
            let piv = CGPoint(x: centerX + jumpX, y: anchorY)
            ctx.translateBy(x: piv.x + motionTF.dx, y: piv.y + motionTF.dy)
            if abs(motionTF.rot) > 0.0005 { ctx.rotate(by: motionTF.rot) }
            ctx.scaleBy(x: motionTF.sx, y: motionTF.sy)
            if labelStyle.shape != .none {
                let lr = CGRect(x: -w * 0.5, y: font.capHeight * 0.5 - font.ascender, width: w, height: font.ascender - font.descender)
                LyricsVideoTextEffects.drawTextLabel(into: ctx, rect: lr, style: labelStyle, scale: scale, isLit: true)
            }
            ctx.translateBy(x: -w * 0.5, y: font.capHeight * 0.5)
            drawStyledWord(
                text: wordStr, font: font, tracking: kern,
                fillMode: fillMode, isSung: true, isKeyword: isKW,
                fillColor: col, strokeColor: strokeColor, strokeWidth: max(style.strokeWidth, fillMode == .hollowOutline ? 3.0 : 0),
                accentColor: accentColor, glowColor: glow, glowRadius: max(project.glowRadius, style.shadowRadius) * Double(scale),
                shadowOffset: shadowOffset, project: project, time: time,
                fillTexture: fillTexture, cache: cache, into: ctx, scale: scale
            )
            ctx.restoreGState()
            return
        }

        // Multi-word stacked/wrapped flow layout
        let forceOnePerLine = (project.layoutPreset == .leftStackedColumn)
        let forceTightStack = (project.layoutPreset == .stackedLockup)
        let wrapW = forceTightStack ? (maxWidth * 0.56) : maxWidth
        let spaceW = CGFloat(style.fontSize) * scale * 0.28
        let kern = CGFloat(style.tracking) * scale

        struct PlacedWord {
            let tok: TimedWordToken
            let text: String
            let font: UIFont
            let width: CGFloat
            let height: CGFloat
            let isKW: Bool
        }

        var items: [PlacedWord] = []
        items.reserveCapacity(tokens.count)
        for tok in tokens {
            let isKW = keywords.contains(tok.index)
            let isType = (motion == .typewriter || motion == .typewriterBlock || motion == .typewriterPipe)
            var s = ((isKW && project.keywordUppercase) || style.isUppercase) ? tok.text.uppercased() : tok.text
            if isKW && !project.keywordFontChoice.isEmpty && (project.keywordFontChoice.contains("Dancing") || project.keywordFontChoice.contains("Pacifico")) && !project.keywordUppercase {
                s = tok.text.lowercased()
            }
            if isType && isActive {
                let total = max(1, s.count)
                let wp = min(1, max(0, (lyricTime - tok.startTime) / max(0.05, tok.endTime - tok.startTime)))
                if lyricTime < tok.startTime { continue }
                if wp < 1.0 { s = String(s.prefix(max(1, Int(Double(total) * wp)))) }
            }
            if motion == .letterStagger && isActive {
                if lyricTime < tok.startTime { continue }
                let vis = max(1, Int(floor((lyricTime - tok.startTime) / 0.045)) + 1)
                if vis < s.count { s = String(s.prefix(vis)) }
            }
            let fontChoice = (isKW && !project.keywordFontChoice.isEmpty) ? project.keywordFontChoice : style.fontChoice
            let pt = CGFloat(style.fontSize) * scale * (isKW ? CGFloat(project.keywordScale) : 1.0)
            let font = CustomFontManager.resolvedStudioUIFont(
                choice: fontChoice, size: pt,
                weight: isKW ? max(style.weight, 700) : style.weight,
                italic: isKW ? (project.keywordItalic || style.isItalic) : style.isItalic
            )
            let w = measureWordWidth(s, font, kern)
            let h = (font.ascender - font.descender) + CGFloat(style.lineSpacing) * scale
            items.append(PlacedWord(tok: tok, text: s, font: font, width: w, height: h, isKW: isKW))
        }

        // Group into visual rows
        var visualRows: [[PlacedWord]] = []
        var cur: [PlacedWord] = []
        var curW: CGFloat = 0
        for item in items {
            let needsBreak = !cur.isEmpty && (forceOnePerLine || (curW + spaceW + item.width > wrapW))
            if needsBreak {
                visualRows.append(cur)
                cur = [item]
                curW = item.width
            } else {
                curW += (cur.isEmpty ? 0 : spaceW) + item.width
                cur.append(item)
            }
        }
        if !cur.isEmpty { visualRows.append(cur) }

        let rowHeights = visualRows.map { r in r.map(\.height).max() ?? (CGFloat(style.fontSize) * scale) }
        let totalBlockH = rowHeights.reduce(0, +)
        let blockTopY = anchorY - totalBlockH * 0.5
        var yCursor = blockTopY
        let effectiveAlign: LyricsVideoAlignment = forceOnePerLine ? .leading : project.alignment
        let hidesUpcoming = (motion == .wordBuild || motion == .blurSmear || motion == .letterStagger || motion == .springDrop) && fillMode != .hollowToSolidKaraoke

        if labelStyle.shape != .none && !labelStyle.perWord && !visualRows.isEmpty {
            let maxRowW = visualRows.map { r in
                r.reduce(CGFloat(0)) { $0 + $1.width } + spaceW * CGFloat(max(0, r.count - 1))
            }.max() ?? maxWidth * 0.4
            let lx = alignedX(lineWidth: maxRowW, boxLeft: boxLeft, maxWidth: maxWidth, alignment: effectiveAlign)
            LyricsVideoTextEffects.drawTextLabel(into: ctx, rect: CGRect(x: lx, y: blockTopY, width: maxRowW, height: totalBlockH), style: labelStyle, scale: scale, isLit: true)
        }

        let glowAlpha = min(1.0, max(0.55, project.glowColor.a) * project.glowIntensity)
        for (ri, rItems) in visualRows.enumerated() {
            let rh = rowHeights[ri]
            let rowW = rItems.reduce(CGFloat(0)) { $0 + $1.width } + spaceW * CGFloat(max(0, rItems.count - 1))
            var xCursor = alignedX(lineWidth: rowW, boxLeft: boxLeft, maxWidth: maxWidth, alignment: effectiveAlign)
            let rowDepthScale: CGFloat = (forceOnePerLine && abs(project.perspectiveSkewY) > 0.02) ? max(0.76, 1.0 - CGFloat(ri) * 0.045) : 1.0

            for item in rItems {
                let isSung = !isActive || (item.tok.index <= currentWordIdx)
                let isCurrent = isActive && (item.tok.index == currentWordIdx)
                if hidesUpcoming && !isSung {
                    xCursor += item.width + spaceW
                    continue
                }
                let wElapsed = isActive ? max(0, lyricTime - item.tok.startTime) : 1.0
                let mTF: (dx: CGFloat, dy: CGFloat, sx: CGFloat, sy: CGFloat, rot: CGFloat, alpha: Double) = isSung
                    ? wordMotionTransform(motion: (motion == .wordBuild ? .popBounce : motion), wordElapsed: wElapsed, wordIndex: item.tok.index, scale: scale)
                    : (dx: 0, dy: 0, sx: 1, sy: 1, rot: 0, alpha: (fillMode == .hollowToSolidKaraoke || motion == .karaokePill) ? 0.92 : 0.45)

                let col: LyricsVideoRGBA = {
                    if item.isKW { return project.keywordColor }
                    if fillMode == .hollowToSolidKaraoke && !isSung { return strokeColor }
                    if forceOnePerLine && isActive && !isCurrent && fillMode == .solid { return activeColor.withAlpha(0.55) }
                    return activeColor
                }()
                let glowCol: LyricsVideoRGBA = {
                    if item.isKW && project.keywordGlowColor.a > 0.05 { return project.keywordGlowColor }
                    if project.glowRadius > 0.5 && project.glowColor.a > 0.05 { return project.glowColor.withAlpha(glowAlpha) }
                    return project.shadowColor
                }()
                let glowRad = (item.isKW && project.keywordGlowColor.a > 0.05) ? max(16.0, project.glowRadius) : max(project.glowRadius, style.shadowRadius)
                let effectiveWordFill: LyricsVideoTextFillMode = {
                    if fillMode == .invertedHighlightBlock && !item.isKW && !isCurrent { return .solid }
                    if forceOnePerLine && fillMode == .hollowToSolidKaraoke {
                        if project.activeTemplateID == "r28_3d_outline" { return isCurrent ? .solid : .hollowOutline }
                        return isSung ? .solid : .hollowOutline
                    }
                    return fillMode
                }()

                ctx.saveGState()
                ctx.setAlpha(CGFloat(mTF.alpha))
                let baselineY = yCursor + rh * 0.5 + item.font.capHeight * 0.5
                let pivX = xCursor + item.width * 0.5
                let pivY = yCursor + rh * 0.5
                ctx.translateBy(x: pivX + mTF.dx, y: pivY + mTF.dy)
                if abs(mTF.rot) > 0.0005 { ctx.rotate(by: mTF.rot) }
                ctx.scaleBy(x: mTF.sx * rowDepthScale, y: mTF.sy * rowDepthScale)
                let wordBox = CGRect(x: -item.width * 0.5, y: (baselineY - pivY) - item.font.ascender, width: item.width, height: item.font.ascender - item.font.descender)
                if labelStyle.shape != .none && labelStyle.perWord {
                    LyricsVideoTextEffects.drawTextLabel(into: ctx, rect: wordBox, style: labelStyle, scale: scale, isLit: isCurrent || !isActive)
                } else if motion == .karaokePill && isCurrent {
                    let pill = wordBox.insetBy(dx: -10 * scale, dy: -4 * scale)
                    ctx.addPath(LyricsVideoRenderCache.roundedRectPath(pill, radius: pill.height * 0.5))
                    ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: accentColor.withAlpha(0.88)))
                    ctx.fillPath()
                }
                ctx.translateBy(x: -item.width * 0.5, y: baselineY - pivY)
                drawStyledWord(
                    text: item.text, font: item.font, tracking: kern,
                    fillMode: effectiveWordFill, isSung: isSung, isKeyword: item.isKW,
                    fillColor: col, strokeColor: strokeColor,
                    strokeWidth: max(style.strokeWidth, (effectiveWordFill == .hollowOutline || effectiveWordFill == .hollowToSolidKaraoke) ? 3.2 : 0),
                    accentColor: accentColor, glowColor: glowCol, glowRadius: glowRad * Double(scale),
                    shadowOffset: shadowOffset, project: project, time: time,
                    fillTexture: fillTexture, cache: cache, into: ctx, scale: scale
                )
                ctx.restoreGState()
                xCursor += item.width + spaceW
            }
            yCursor += rh
        }

        // Optional translation line beneath tokenized block
        if project.showTranslation, let tr = translation?.trimmingCharacters(in: .whitespacesAndNewlines), !tr.isEmpty {
            let tFont = CustomFontManager.resolvedStudioUIFont(choice: project.translationFontChoice, size: max(14, CGFloat(style.fontSize) * scale * 0.50), weight: 500, italic: true)
            let tLines = layoutCTLines(text: tr, font: tFont, tracking: 0, maxWidth: maxWidth, alignment: effectiveAlign.ctAlignment, color: activeColor.withAlpha(0.80), cache: cache)
            let tlh = tFont.ascender - tFont.descender + 4 * scale
            let trShadow = project.shadowColor.withAlpha(0.45)
            for (ti, tl) in tLines.enumerated() {
                let w = CGFloat(CTLineGetTypographicBounds(tl, nil, nil, nil))
                let x = alignedX(lineWidth: w, boxLeft: boxLeft, maxWidth: maxWidth, alignment: effectiveAlign)
                let tKey = "ttr|\(line.id)|\(ti)|\(Int((tFont.pointSize * 2).rounded()))|\(LyricsVideoRenderCache.colorKey(activeColor))"
                drawCTLine(tl, at: CGPoint(x: x, y: yCursor + 12 * scale + CGFloat(ti) * tlh + tFont.ascender), into: ctx, shadow: trShadow, shadowRadius: 4 * scale, cacheKey: tKey, cache: cache)
            }
        }
        _ = (lineIndex, elapsed, lineProgress)
    }

    private static func wordMotionTransform(
        motion: LyricsVideoMotionStyle,
        wordElapsed: Double,
        wordIndex: Int,
        scale: CGFloat
    ) -> (dx: CGFloat, dy: CGFloat, sx: CGFloat, sy: CGFloat, rot: CGFloat, alpha: Double) {
        switch motion {
        case .popBounce, .wordBuild:
            let t = min(1.0, wordElapsed / 0.16)
            let over = t < 0.65 ? (0.80 + 0.34 * (t / 0.65)) : (1.14 - 0.14 * ((t - 0.65) / 0.35))
            return (0, CGFloat(8.0 * (1.0 - t)) * scale, CGFloat(over), CGFloat(over), 0, min(1.0, t * 2.2))
        case .squashStretch:
            let t = min(1.0, wordElapsed / 0.18)
            let ease = 1.0 - pow(1.0 - t, 3.0)
            let sx = 2.15 - 1.15 * ease
            let sy = 0.45 + 0.55 * ease
            return (0, 0, CGFloat(sx), CGFloat(sy), 0, 1.0)
        case .springDrop:
            let t = min(1.0, wordElapsed / 0.22)
            let spring = 1.0 - exp(-t * 9.0) * cos(t * 14.0)
            let dy = -48.0 * (1.0 - spring)
            return (0, CGFloat(dy) * scale, 1.0, 1.0, 0, min(1.0, t * 3.0))
        case .zAxisSnap:
            let t = min(1.0, wordElapsed / 0.14)
            let snap = 1.0 - pow(2.0, -10.0 * t)
            let sc = 2.35 - 1.35 * snap
            return (0, 0, CGFloat(sc), CGFloat(sc), 0, min(1.0, t * 4.0))
        case .blurSmear:
            let t = min(1.0, wordElapsed / 0.26)
            let ease = 1.0 - pow(1.0 - t, 2.5)
            return (CGFloat(-22.0 * (1.0 - ease)) * scale, 0, CGFloat(1.0 + 0.12 * (1.0 - ease)), 1.0, 0, ease)
        case .oneWordBeat:
            let t = min(1.0, wordElapsed / 0.10)
            let sc = 1.08 - 0.08 * t
            return (0, 0, CGFloat(sc), CGFloat(sc), 0, 1.0)
        case .cinemaFade:
            let t = min(1.0, wordElapsed / 0.35)
            return (0, CGFloat(10.0 * (1.0 - t)) * scale, 1.0, 1.0, 0, t)
        case .slideUp, .slideLeft, .zoomIn, .flipX, .swingIn, .glitchIn, .elasticPop, .riseFade, .revealMask, .karaokePill:
            if let extra = LyricsVideoTextEffects.applyExtraWordMotion(style: motion, age: wordElapsed, wordIndex: wordIndex, scale: scale) {
                return (extra.tx, extra.ty, extra.sx, extra.sy, extra.rot, Double(extra.alpha))
            }
            return (0, 0, 1.0, 1.0, 0, 1.0)
        case .appleGlow, .karaokeSweep, .spotifyFlow, .typewriter, .waveBounce, .editorialSerif,
             .letterStagger, .typewriterBlock, .typewriterPipe:
            return (0, 0, 1.0, 1.0, 0, 1.0)
        }
    }

    private static func drawStyledWord(
        text: String,
        font: UIFont,
        tracking: CGFloat,
        fillMode: LyricsVideoTextFillMode,
        isSung: Bool,
        isKeyword: Bool,
        fillColor: LyricsVideoRGBA,
        strokeColor: LyricsVideoRGBA,
        strokeWidth: Double,
        accentColor: LyricsVideoRGBA,
        glowColor: LyricsVideoRGBA,
        glowRadius: Double,
        shadowOffset: CGSize,
        project: LyricsVideoProject,
        time: Double,
        fillTexture: CGImage?,
        cache: LyricsVideoRenderCache?,
        into ctx: CGContext,
        scale: CGFloat
    ) {
        let fKey = "\(font.fontName)|\(Int((font.pointSize * 4).rounded()))|\(Int((tracking * 4).rounded()))|\(text.utf8.count):\(text)"
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fillColor.uiColor,
            .kern: tracking
        ]
        let baseLine: CTLine
        if let cache {
            baseLine = cache.ctLine(forKey: "bl|\(fKey)|\(LyricsVideoRenderCache.colorKey(fillColor))") {
                CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: baseAttrs))
            }.line
        } else {
            baseLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: baseAttrs))
        }
        var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(baseLine, &asc, &desc, &lead))
        let h = max(4, asc + desc)

        switch fillMode {
        case .solid:
            if project.outerStrokeWidth > 0.1 {
                let outerW = CGFloat(max(strokeWidth, 0) + project.outerStrokeWidth * 2.0)
                let oKey = "os|\(fKey)|\(Int((outerW * 10).rounded()))|\(LyricsVideoRenderCache.colorKey(project.outerStrokeColor))"
                let oLine: CTLine = cache?.ctLine(forKey: oKey) {
                    CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                        .font: font, .strokeColor: project.outerStrokeColor.uiColor, .foregroundColor: UIColor.clear, .strokeWidth: outerW, .kern: tracking
                    ]))
                }.line ?? CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                    .font: font, .strokeColor: project.outerStrokeColor.uiColor, .foregroundColor: UIColor.clear, .strokeWidth: outerW, .kern: tracking
                ]))
                drawCTLine(oLine, at: .zero, into: ctx, shadow: nil, shadowRadius: 0)
            }
            let line: CTLine
            if strokeWidth > 0.05 {
                var attrs = baseAttrs
                attrs[.strokeColor] = strokeColor.uiColor
                attrs[.strokeWidth] = -CGFloat(strokeWidth)
                let sKey = "sl|\(fKey)|\(LyricsVideoRenderCache.colorKey(fillColor))|\(LyricsVideoRenderCache.colorKey(strokeColor))|\(Int((strokeWidth * 10).rounded()))"
                line = cache?.ctLine(forKey: sKey) { CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs)) }.line
                    ?? CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            } else {
                line = baseLine
            }
            let spKey = "wsp|\(fKey)|\(LyricsVideoRenderCache.colorKey(fillColor))|\(LyricsVideoRenderCache.colorKey(strokeColor))|\(Int((strokeWidth * 10).rounded()))|\(LyricsVideoRenderCache.colorKey(glowColor))|\(Int(glowRadius.rounded()))"
            drawCTLine(line, at: .zero, into: ctx, shadow: glowColor, shadowRadius: CGFloat(glowRadius), shadowOffset: shadowOffset, cacheKey: spKey, cache: cache)

        case .hollowOutline:
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .strokeColor: strokeColor.uiColor,
                .foregroundColor: UIColor.clear,
                .strokeWidth: CGFloat(max(2.0, strokeWidth)),
                .kern: tracking
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            drawCTLine(line, at: .zero, into: ctx, shadow: glowColor.withAlpha(0.35), shadowRadius: CGFloat(glowRadius * 0.4), shadowOffset: shadowOffset)

        case .hollowToSolidKaraoke:
            if isSung {
                var attrs = baseAttrs
                attrs[.strokeColor] = fillColor.uiColor
                attrs[.strokeWidth] = -CGFloat(max(0.8, strokeWidth * 0.35))
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
                drawCTLine(line, at: .zero, into: ctx, shadow: glowColor, shadowRadius: CGFloat(glowRadius), shadowOffset: shadowOffset)
            } else {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .strokeColor: strokeColor.uiColor,
                    .foregroundColor: UIColor.clear,
                    .strokeWidth: CGFloat(max(2.2, strokeWidth)),
                    .kern: tracking
                ]
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
                drawCTLine(line, at: .zero, into: ctx, shadow: nil, shadowRadius: 0)
            }

        case .invertedHighlightBlock:
            let padX = 10 * scale
            let padY = 5 * scale
            let pill = CGRect(x: -padX, y: -asc - padY, width: w + padX * 2, height: h + padY * 2)
            ctx.saveGState()
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(pill)
            ctx.restoreGState()
            let invLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: UIColor.white, .kern: tracking
            ]))
            drawCTLine(invLine, at: .zero, into: ctx, shadow: nil, shadowRadius: 0)

        case .videoInText:
            let maskLine: CTLine = cache?.ctLine(forKey: "wl|\(fKey)") {
                CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                    .font: font, .foregroundColor: UIColor.white, .kern: tracking
                ]))
            }.line ?? CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: UIColor.white, .kern: tracking
            ]))
            if let maskCG = LyricsVideoTextEffects.glyphMask(for: maskLine, width: w, ascent: asc, descent: desc, cacheKey: fKey, cache: cache) {
                let pad: CGFloat = 8
                let targetR = CGRect(x: -pad, y: -asc - pad, width: CGFloat(maskCG.width), height: CGFloat(maskCG.height))
                ctx.saveGState()
                ctx.translateBy(x: 0, y: targetR.minY + targetR.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.clip(to: targetR, mask: maskCG)
                if let tex = fillTexture {
                    let tw = CGFloat(max(1, tex.width))
                    let th = CGFloat(max(1, tex.height))
                    let sc = max(targetR.width / tw, targetR.height / th)
                    let dr = CGRect(x: targetR.midX - tw * sc * 0.5, y: targetR.midY - th * sc * 0.5, width: tw * sc, height: th * sc)
                    ctx.draw(tex, in: dr)
                } else {
                    let cols = [accentColor.cgColor, LyricsVideoRGBA(hex: "#F472B6").cgColor, LyricsVideoRGBA(hex: "#38BDF8").cgColor] as CFArray
                    if let g = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: cols, locations: [0, 0.5, 1]) {
                        ctx.drawLinearGradient(g, start: CGPoint(x: targetR.minX, y: targetR.minY), end: CGPoint(x: targetR.maxX, y: targetR.maxY), options: [])
                    }
                }
                ctx.restoreGState()
            }
            if strokeWidth > 0.05 {
                let sLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                    .font: font, .strokeColor: strokeColor.uiColor, .foregroundColor: UIColor.clear, .strokeWidth: CGFloat(strokeWidth), .kern: tracking
                ]))
                drawCTLine(sLine, at: .zero, into: ctx, shadow: glowColor, shadowRadius: CGFloat(glowRadius), shadowOffset: shadowOffset)
            }

        case .slicedBand:
            drawCTLine(baseLine, at: .zero, into: ctx, shadow: glowColor, shadowRadius: CGFloat(glowRadius), shadowOffset: shadowOffset)
            let lowerR = CGRect(x: -12, y: -asc * 0.35, width: w + 24, height: asc * 0.35 + desc + 12)
            ctx.saveGState()
            ctx.clip(to: lowerR)
            let bandLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: accentColor.uiColor, .kern: tracking
            ]))
            drawCTLine(bandLine, at: .zero, into: ctx, shadow: nil, shadowRadius: 0)
            ctx.restoreGState()

        case .echoCopy:
            let echoLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: accentColor.withAlpha(isKeyword ? 0.90 : 0.72).uiColor, .kern: tracking
            ]))
            drawCTLine(echoLine, at: CGPoint(x: 4 * scale, y: 11 * scale), into: ctx, shadow: accentColor.withAlpha(0.5), shadowRadius: 6 * scale)
            drawCTLine(baseLine, at: .zero, into: ctx, shadow: glowColor, shadowRadius: CGFloat(glowRadius), shadowOffset: shadowOffset)

        case .linearGradient, .verticalGradient, .metallicGold, .chromeSilver, .rainbowGradient,
             .neonTube, .extrude3D, .doubleOutline, .glitchRGB, .retroShadow, .stickerCutout, .halftone:
            LyricsVideoTextEffects.drawStyledGlyphWord(
                text: text, font: font, tracking: tracking, fillMode: fillMode,
                width: w, ascent: asc, descent: desc,
                fillColor: fillColor, strokeColor: strokeColor, strokeWidth: strokeWidth,
                accentColor: accentColor, glowColor: glowColor, glowRadius: glowRadius,
                project: project, scale: scale, time: time, cache: cache, into: ctx
            )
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
        color: LyricsVideoRGBA,
        strokeColor: LyricsVideoRGBA? = nil,
        strokeWidth: CGFloat = 0,
        cache: LyricsVideoRenderCache? = nil
    ) -> [CTLine] {
        let build: () -> [CTLine] = {
            var align = alignment
            let pSettings = [
                CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: &align)
            ]
            let pStyle = CTParagraphStyleCreate(pSettings, pSettings.count)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color.uiColor,
                .kern: tracking,
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): pStyle
            ]
            if let strokeColor, strokeWidth > 0.05 {
                attrs[.strokeColor] = strokeColor.uiColor
                // Negative strokeWidth draws both stroke and fill in CoreText
                attrs[.strokeWidth] = -strokeWidth
            }
            let attrStr = NSAttributedString(string: text, attributes: attrs)
            let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
            let path = CGPath(rect: CGRect(x: 0, y: 0, width: max(40, maxWidth), height: 4000), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0), path, nil)
            return (CTFrameGetLines(frame) as? [CTLine]) ?? []
        }
        guard let cache else { return build() }
        let scKey = strokeColor.map(LyricsVideoRenderCache.colorKey) ?? 0
        let key = "wrap|\(font.fontName)|\(Int((font.pointSize * 4).rounded()))|\(Int((tracking * 4).rounded()))|\(Int(maxWidth.rounded()))|\(alignment.rawValue)|\(LyricsVideoRenderCache.colorKey(color))|\(scKey)|\(Int((strokeWidth * 10).rounded()))|\(text.utf8.count):\(text)"
        return cache.wrappedLines(forKey: key, build: build)
    }

    private static func drawWrappedCTLines(
        precomputed: [CTLine]?,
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
        shadowOffset: CGSize?,
        cache: LyricsVideoRenderCache?,
        into ctx: CGContext
    ) {
        let ctLines = precomputed ?? layoutCTLines(
            text: text,
            font: font,
            tracking: CGFloat(style.tracking) * scale,
            maxWidth: maxWidth,
            alignment: alignment.ctAlignment,
            color: color,
            strokeColor: strokeColor,
            strokeWidth: CGFloat(style.strokeWidth),
            cache: cache
        )
        let sr = CGFloat(style.shadowRadius) * scale
        let baseKey: String? = (cache != nil && sr > 0.5)
            ? "ln|\(font.fontName)|\(Int((font.pointSize * 4).rounded()))|\(Int((CGFloat(style.tracking) * scale * 4).rounded()))|\(Int(maxWidth.rounded()))|\(LyricsVideoRenderCache.colorKey(color))|\(strokeColor.map(LyricsVideoRenderCache.colorKey) ?? 0)|\(Int((style.strokeWidth * 10).rounded()))|\(shadowColor.map(LyricsVideoRenderCache.colorKey) ?? 0)|\(Int(sr.rounded()))|\(text.utf8.count):\(text)"
            : nil
        for (i, line) in ctLines.enumerated() {
            let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            let x = alignedX(lineWidth: w, boxLeft: boxLeft, maxWidth: maxWidth, alignment: alignment)
            let baselineY = topY + CGFloat(i) * lineHeight + font.ascender
            drawCTLine(line, at: CGPoint(x: x, y: baselineY), into: ctx, shadow: shadowColor, shadowRadius: sr, shadowOffset: shadowOffset, cacheKey: baseKey.map { "\($0)#\(i)" }, cache: cache)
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
        shadowOffset: CGSize?,
        cache: LyricsVideoRenderCache?,
        into ctx: CGContext
    ) {
        let baseStroke = strokeColor?.withAlpha(0.55)
        let baseLines = layoutCTLines(
            text: text,
            font: font,
            tracking: CGFloat(style.tracking) * scale,
            maxWidth: maxWidth,
            alignment: alignment.ctAlignment,
            color: unlitColor,
            strokeColor: baseStroke,
            strokeWidth: CGFloat(style.strokeWidth),
            cache: cache
        )
        let litLines = layoutCTLines(
            text: text,
            font: font,
            tracking: CGFloat(style.tracking) * scale,
            maxWidth: maxWidth,
            alignment: alignment.ctAlignment,
            color: litColor,
            strokeColor: strokeColor,
            strokeWidth: CGFloat(style.strokeWidth),
            cache: cache
        )
        let sr = CGFloat(style.shadowRadius) * scale
        let unlitShadow = shadowColor?.withAlpha(0.35)
        let trkKey = Int((CGFloat(style.tracking) * scale * 4).rounded())
        let swKey = Int((style.strokeWidth * 10).rounded())
        let scKey = strokeColor.map(LyricsVideoRenderCache.colorKey) ?? 0
        let basePrefix = "swu|\(font.fontName)|\(Int((font.pointSize * 4).rounded()))|\(trkKey)|\(Int(maxWidth.rounded()))|\(LyricsVideoRenderCache.colorKey(unlitColor))|\(scKey)|\(swKey)|\(Int(sr.rounded()))|\(text.utf8.count):\(text)"
        let litPrefix = "swl|\(font.fontName)|\(Int((font.pointSize * 4).rounded()))|\(trkKey)|\(Int(maxWidth.rounded()))|\(LyricsVideoRenderCache.colorKey(litColor))|\(scKey)|\(swKey)|\(shadowColor.map(LyricsVideoRenderCache.colorKey) ?? 0)|\(Int(sr.rounded()))|\(text.utf8.count):\(text)"

        for i in baseLines.indices {
            let base = baseLines[i]
            let lit = i < litLines.count ? litLines[i] : base
            let w = CGFloat(CTLineGetTypographicBounds(base, nil, nil, nil))
            let x = alignedX(lineWidth: w, boxLeft: boxLeft, maxWidth: maxWidth, alignment: alignment)
            let baselineY = topY + CGFloat(i) * lineHeight + font.ascender

            drawCTLine(base, at: CGPoint(x: x, y: baselineY), into: ctx, shadow: unlitShadow, shadowRadius: sr * 0.7, shadowOffset: shadowOffset, cacheKey: cache != nil ? "\(basePrefix)#\(i)" : nil, cache: cache)

            let range = CTLineGetStringRange(base)
            let rStart = Double(range.location)
            let rEnd = Double(range.location + range.length)
            if litUTF16Position <= rStart + 0.001 { continue }
            if litUTF16Position >= rEnd - 0.001 {
                drawCTLine(lit, at: CGPoint(x: x, y: baselineY), into: ctx, shadow: shadowColor, shadowRadius: sr, shadowOffset: shadowOffset, cacheKey: cache != nil ? "\(litPrefix)#\(i)" : nil, cache: cache)
            } else {
                let floorIdx = Int(floor(litUTF16Position))
                let frac = CGFloat(litUTF16Position - Double(floorIdx))
                let x0 = CTLineGetOffsetForStringIndex(base, floorIdx, nil)
                let x1 = CTLineGetOffsetForStringIndex(base, min(range.location + range.length, floorIdx + 1), nil)
                let clipW = max(0, x0 + (x1 - x0) * frac)
                ctx.saveGState()
                let clipRect = CGRect(x: x - 20, y: topY + CGFloat(i) * lineHeight - font.ascender * 0.6, width: clipW + 20, height: lineHeight * 1.9)
                ctx.clip(to: clipRect)
                drawCTLine(lit, at: CGPoint(x: x, y: baselineY), into: ctx, shadow: shadowColor, shadowRadius: sr, shadowOffset: shadowOffset, cacheKey: cache != nil ? "\(litPrefix)#\(i)" : nil, cache: cache)
                ctx.restoreGState()
            }
        }
    }

    private static func drawCTLine(
        _ line: CTLine,
        at origin: CGPoint,
        into ctx: CGContext,
        shadow: LyricsVideoRGBA?,
        shadowRadius: CGFloat,
        shadowOffset: CGSize? = nil,
        cacheKey: String? = nil,
        cache: LyricsVideoRenderCache? = nil
    ) {
        let hasShadow = (shadow != nil && shadowRadius > 0.2 && (shadow?.a ?? 0) > 0.01)
        let off = shadowOffset ?? CGSize(width: 0, height: max(1, shadowRadius * 0.25))

        if hasShadow, let shadow, let cache, let cacheKey, shadowRadius > 0.5 {
            var asc: CGFloat = 0, desc: CGFloat = 0
            let w = CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, nil))
            let pad = ceil(shadowRadius * 2.5 + max(abs(off.width), abs(off.height)) + 4.0)
            let pw = Int(ceil(w + pad * 2))
            let ph = Int(ceil(asc + desc + pad * 2))
            if pw > 0, ph > 0, pw <= 4096, ph <= 1024 {
                let offKey = "\(cacheKey)|\(Int((off.width * 2).rounded()))|\(Int((off.height * 2).rounded()))"
                if let box = cache.sprite(forKey: offKey, originOffset: CGPoint(x: -pad, y: -asc - pad), logicalSize: CGSize(width: CGFloat(pw), height: CGFloat(ph)), build: {
                    guard let offCtx = LyricsVideoRenderCache.makeBitmapContext(width: pw, height: ph) else { return nil }
                    offCtx.setShadow(offset: off, blur: shadowRadius, color: shadow.cgColor)
                    offCtx.textMatrix = .identity
                    offCtx.textPosition = CGPoint(x: pad, y: desc + pad)
                    CTLineDraw(line, offCtx)
                    return offCtx.makeImage()
                }) {
                    let r = CGRect(x: origin.x + box.originOffset.x, y: origin.y + box.originOffset.y, width: box.logicalSize.width, height: box.logicalSize.height)
                    ctx.saveGState()
                    ctx.translateBy(x: 0, y: r.minY + r.maxY)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(box.image, in: r)
                    ctx.restoreGState()
                    return
                }
            }
        }

        ctx.saveGState()
        if hasShadow, let shadow {
            ctx.setShadow(offset: off, blur: shadowRadius, color: shadow.cgColor)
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
    case unsupportedAudioFormat(String)
    case audioUnreadable(String)
    case downloadFailed(String)
    case writerSetupFailed(String)
    case cancelled
    case photoLibraryDenied

    var errorDescription: String? {
        switch self {
        case .noAudioSource:
            return "Không tìm thấy nguồn âm thanh của bài hát này để xuất video."
        case .hlsAudioUnsupported:
            return "Chưa hỗ trợ xuất trực tiếp luồng HLS (.m3u8). Đổi sang MP3/M4A hoặc tải về trước."
        case .unsupportedAudioFormat(let ext):
            return "Định dạng âm thanh .\(ext.uppercased()) chưa hỗ trợ xuất trực tiếp. Hãy đổi sang nguồn MP3/M4A/FLAC hoặc tải chất lượng 320k."
        case .audioUnreadable(let detail):
            return "Không đọc được tệp âm thanh: \(detail)"
        case .downloadFailed(let msg):
            return "Không tải được tệp nhạc để xuất video: \(msg)"
        case .writerSetupFailed(let msg):
            return "Lỗi xuất video: \(msg)"
        case .cancelled:
            return "Đã huỷ xuất video."
        case .photoLibraryDenied:
            return "Chưa có quyền Ảnh. Bật trong Cài đặt."
        }
    }
}

enum LyricsVideoExporter {
    private static let extendedAudioExts: Set<String> = [
        "ogg", "oga", "opus", "webm", "wma", "mka", "ape", "dsf", "dff", "wv", "mpc", "tta", "ac3", "eac3", "dts"
    ]

    /// Inspects leading bytes to detect the true audio container (prevents AVError -11828 when an MP3/FLAC/HTML/M3U8 is saved as `.m4a`).
    static func sniffAudioExtension(dataPrefix data: Data) -> String? {
        guard data.count >= 4 else { return nil }
        let b = [UInt8](data.prefix(256))
        // Strip optional UTF-8 BOM before checking text payloads (HTML error pages, JSON API errors, XML, HLS playlists)
        let textSlice: ArraySlice<UInt8> = (b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF)
            ? b.dropFirst(3)
            : b[...]
        if let headStr = String(bytes: textSlice.prefix(128), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) {
            let low = headStr.lowercased()
            if low.hasPrefix("#extm3u") { return "m3u8" }
            if low.hasPrefix("<!doctype") || low.hasPrefix("<html") || low.hasPrefix("<?xml")
                || low.hasPrefix("<error") || low.hasPrefix("{") || low.hasPrefix("[") || low.hasPrefix("error") {
                return "invalid"
            }
        }
        // ID3 tag (MP3, or occasionally FLAC/AAC/AIFF with ID3v2 prefix)
        if b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33 { return "mp3" }
        // ISO BMFF (MP4 / M4A / M4B)
        if b.count >= 8 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 { return "m4a" }
        // FLAC
        if b[0] == 0x66 && b[1] == 0x4C && b[2] == 0x61 && b[3] == 0x43 { return "flac" }
        // RIFF WAVE
        if b.count >= 12 && b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46
            && b[8] == 0x57 && b[9] == 0x41 && b[10] == 0x56 && b[11] == 0x45 { return "wav" }
        // AIFF / AIFC
        if b.count >= 12 && b[0] == 0x46 && b[1] == 0x4F && b[2] == 0x52 && b[3] == 0x4D
            && b[8] == 0x41 && b[9] == 0x49 && b[10] == 0x46 { return "aiff" }
        // Core Audio Format
        if b[0] == 0x63 && b[1] == 0x61 && b[2] == 0x66 && b[3] == 0x66 { return "caf" }
        // Ogg (Vorbis / Opus)
        if b[0] == 0x4F && b[1] == 0x67 && b[2] == 0x67 && b[3] == 0x53 { return "ogg" }
        // EBML (WebM / Matroska)
        if b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF && b[3] == 0xA3 { return "webm" }
        // Skip leading zero padding before checking raw ADTS AAC or MPEG Layer III frame sync
        if let syncIdx = b.firstIndex(where: { $0 != 0 }), syncIdx + 2 <= b.count {
            let s0 = b[syncIdx]
            let s1 = b[syncIdx + 1]
            // ADTS AAC frame sync (0xFFF0 / 0xFFF1 / 0xFFF8 / 0xFFF9)
            if s0 == 0xFF && (s1 & 0xF6) == 0xF0 { return "aac" }
            // Raw MPEG-1/2 Layer III sync (0xFF 0xFB / 0xF3 / 0xF2 / 0xFA)
            if s0 == 0xFF && (s1 & 0xE0) == 0xE0 && (s1 & 0x06) != 0x00 { return "mp3" }
        }
        return nil
    }

    private static func formatFourCC(_ code: Int) -> String? {
        guard code != 0, code >= Int(Int32.min), code <= Int(UInt32.max) else { return nil }
        let u = UInt32(bitPattern: Int32(truncatingIfNeeded: code))
        let bytes: [UInt8] = [
            UInt8((u >> 24) & 0xFF),
            UInt8((u >> 16) & 0xFF),
            UInt8((u >> 8) & 0xFF),
            UInt8(u & 0xFF)
        ]
        guard bytes.allSatisfy({ $0 >= 0x20 && $0 <= 0x7E }),
              bytes.contains(where: { ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A) }),
              let ascii = String(bytes: bytes, encoding: .ascii) else {
            return nil
        }
        return "'\(ascii)'"
    }

    private static func formatOSStatus(_ status: OSStatus) -> String {
        if let fcc = formatFourCC(Int(status)) {
            return "\(status) \(fcc)"
        }
        return "\(status)"
    }

    private static func formatAVError(_ error: Error, stage: String, extHint: String? = nil) -> String {
        let ns = error as NSError
        let extTag = (extHint?.isEmpty == false) ? ".\(extHint!.lowercased()) · " : ""
        let codeTag = formatFourCC(ns.code).map { "\(ns.code) \($0)" } ?? "\(ns.code)"
        var underlyingTag = ""
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            let uCode = formatFourCC(underlying.code).map { "\(underlying.code) \($0)" } ?? "\(underlying.code)"
            underlyingTag = " · \(underlying.domain) \(uCode)"
        }
        if ns.domain == AVFoundationErrorDomain && ns.code == AVError.fileFormatNotRecognized.rawValue {
            return "\(stage) (\(extTag)định dạng không tương thích · mã \(codeTag)\(underlyingTag))."
        }
        return "\(stage) (\(extTag)\(ns.localizedDescription) · \(ns.domain) \(codeTag)\(underlyingTag))."
    }

    private static func unwrapProxyURL(_ url: URL) -> URL {
        var current = url
        for _ in 0..<3 {
            if let upstream = LocalHLSProxyServer.decodeUpstreamURL(from: current) {
                current = upstream
            } else if let upstream = LocalMediaHeaderProxy.decodeUpstreamURL(from: current) {
                current = upstream
            } else {
                break
            }
        }
        return current
    }

    /// Validates a local audio file via magic bytes and `AVURLAsset` track probe, copying/re-extensioning when misnamed.
    static func prepareOpenableAudioFile(
        from url: URL,
        isTemporary: Bool,
        contentType: String? = nil,
        contentDisposition: String? = nil,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        upstreamURL: URL? = nil
    ) async -> Result<(url: URL, isTemporary: Bool), LyricsVideoExportError> {
        let resolvedURL = LocalFileAccessBroker.relocateSandboxPathIfNeeded(url)
        let scoped = resolvedURL.startAccessingSecurityScopedResource()
        defer { if scoped { resolvedURL.stopAccessingSecurityScopedResource() } }

        let ready = await LocalFileAccessHelper.ensureLocalReady(resolvedURL, timeoutSeconds: 15)
        let fm = FileManager.default
        guard ready, fm.fileExists(atPath: resolvedURL.path) else {
            return .failure(.audioUnreadable("Tệp nhạc không còn tồn tại hoặc chưa tải xong."))
        }
        let fileSize = ((try? fm.attributesOfItem(atPath: resolvedURL.path))?[.size] as? Int64) ?? 0
        if fileSize < 44 {
            return .failure(.audioUnreadable("Tệp nhạc bị trống hoặc chưa tải xong."))
        }

        var head = Data()
        if let fh = try? FileHandle(forReadingFrom: resolvedURL) {
            head = (try? fh.read(upToCount: 384)) ?? Data()
            try? fh.close()
        }
        let magicExt = sniffAudioExtension(dataPrefix: head)
        if magicExt == "m3u8" {
            return .failure(.hlsAudioUnsupported)
        }
        if magicExt == "invalid" {
            return .failure(.downloadFailed("Máy chủ trả về dữ liệu lỗi thay vì tệp âm thanh."))
        }
        if let ct = contentType?.lowercased() {
            if ct.contains("mpegurl") || ct.contains("x-mpegurl") {
                return .failure(.hlsAudioUnsupported)
            }
            if ct.contains("text/html") || ct.contains("text/plain") || ct.contains("application/json")
                || ct.contains("application/xml") || ct.contains("text/xml") {
                return .failure(.downloadFailed("Máy chủ trả về trang lỗi (\(ct))."))
            }
        }

        // Prefer CloudMediaTypeSniffer before naive ID3->mp3 / ftyp->m4a so ID3-tagged FLAC/AAC and MP4 brands stay accurate
        let cloudExt = CloudMediaTypeSniffer.infer(
            dataPrefix: head,
            serverContentType: contentType,
            contentDisposition: contentDisposition,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            upstreamURL: upstreamURL
        )?.fileExtension.lowercased()
        if cloudExt == "m3u8" {
            return .failure(.hlsAudioUnsupported)
        }
        let currentExt = resolvedURL.pathExtension.lowercased()
        let sniffedExt = cloudExt ?? magicExt
        let validCurrentExt = LocalFolderScanner.audioExts.contains(currentExt) || currentExt == "mp4" || currentExt == "mov"
        let effectiveExt = sniffedExt ?? (validCurrentExt ? currentExt : "m4a")

        var workingURL = resolvedURL
        var workingTemp = isTemporary

        let needsRelink = (effectiveExt != currentExt) || !validCurrentExt || scoped
        if needsRelink {
            let dest = fm.temporaryDirectory.appendingPathComponent("meine_lvs_audio_\(UUID().uuidString).\(effectiveExt)")
            try? fm.removeItem(at: dest)
            let linkedOrCopied: Bool = {
                if !scoped, (try? fm.linkItem(at: resolvedURL, to: dest)) != nil { return true }
                return (try? fm.copyItem(at: resolvedURL, to: dest)) != nil
            }()
            if linkedOrCopied {
                if isTemporary { try? fm.removeItem(at: resolvedURL) }
                workingURL = dest
                workingTemp = true
            } else {
                try? fm.removeItem(at: dest)
                if isTemporary { try? fm.removeItem(at: resolvedURL) }
                return .failure(.audioUnreadable("Không sao chép được tệp nhạc sang định dạng .\(effectiveExt)."))
            }
        }

        let probeOpts: [String: Any] = [AVURLAssetPreferPreciseDurationAndTimingKey: true]
        let probe = AVURLAsset(url: workingURL, options: probeOpts)
        do {
            _ = try await probe.load(.duration)
            let tracks = try await probe.loadTracks(withMediaType: .audio)
            if let firstTrack = tracks.first {
                let isDecodable = (try? await firstTrack.load(.isDecodable)) ?? true
                if !isDecodable {
                    if workingTemp { try? fm.removeItem(at: workingURL) }
                    if extendedAudioExts.contains(effectiveExt) {
                        return .failure(.unsupportedAudioFormat(effectiveExt))
                    }
                    return .failure(.audioUnreadable("Rãnh âm thanh (.\(effectiveExt)) không thể giải mã trên thiết bị."))
                }
                return .success((workingURL, workingTemp))
            }
            if workingTemp { try? fm.removeItem(at: workingURL) }
            return .failure(.audioUnreadable("Tệp không chứa luồng âm thanh (.\(effectiveExt))."))
        } catch {
            if workingTemp { try? fm.removeItem(at: workingURL) }
            if extendedAudioExts.contains(effectiveExt) {
                return .failure(.unsupportedAudioFormat(effectiveExt))
            }
            return .failure(.audioUnreadable(formatAVError(error, stage: "Không mở được tệp nhạc", extHint: effectiveExt)))
        }
    }

    private static func downloadRemoteAudioCandidate(
        _ rawURL: URL,
        extraHeaders: [String: String],
        sourceIDKey: String?,
        track: CatalogItem,
        mimeHint: String? = nil
    ) async -> Result<(url: URL, isTemporary: Bool), LyricsVideoExportError> {
        var candidate = unwrapProxyURL(rawURL)
        if CloudDriveResolver.isDeferredCloudURL(candidate) {
            let deferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(candidate, sourceIDKey: sourceIDKey)
            if let err = deferred.errorMessage {
                return .failure(.downloadFailed(err))
            }
            candidate = deferred.url
        }
        if DrivePublicResolver.isGoogleDriveDownloadURL(candidate) {
            let driveRes = await DrivePublicResolver.resolveDirectPlayableURL(
                for: candidate,
                filenameHint: track.title,
                badgeHint: track.badge
            )
            if let err = driveRes.errorMessage {
                return .failure(.downloadFailed(err))
            }
            candidate = driveRes.url
        }
        if HLSAdCleaner.isHLSURL(candidate) {
            return .failure(.hlsAudioUnsupported)
        }
        guard let sch = candidate.scheme?.lowercased(), (sch == "http" || sch == "https") else {
            return .failure(.noAudioSource)
        }

        let fm = FileManager.default
        // Fast path: reuse complete NVMe chunk-buffer copy if already buffered during playback
        let nvmeExt = CloudMediaChunkBuffer.shared.cachedSnapshot(for: candidate)?.detectedType?.fileExtension
            ?? AudioFormatSupport.preferredFileExtension(forBadge: track.badge, url: candidate)
        let nvmeDest = fm.temporaryDirectory.appendingPathComponent("meine_lvs_nvme_\(UUID().uuidString).\(nvmeExt)")
        if await CloudMediaChunkBuffer.shared.exportCompleteLocalCopy(for: candidate, to: nvmeDest) {
            let res = await prepareOpenableAudioFile(
                from: nvmeDest, isTemporary: true, contentType: mimeHint,
                filenameHint: track.title, badgeHint: track.badge, upstreamURL: candidate
            )
            if case .success = res { return res }
            try? fm.removeItem(at: nvmeDest)
        }

        let useSignedInDrive = await DrivePublicResolver.shouldUseSignedInSession(for: candidate)
        let session = useSignedInDrive ? GoogleDriveAuthSession.shared.dataSession : URLSession.shared
        var req = URLRequest(url: candidate)
        req.timeoutInterval = 45
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        for (k, v) in extraHeaders where !v.isEmpty {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        }

        do {
            let (tmp, resp) = try await session.download(for: req)
            let http = resp as? HTTPURLResponse
            if let http, !(200..<300).contains(http.statusCode) {
                try? fm.removeItem(at: tmp)
                return .failure(.downloadFailed("HTTP \(http.statusCode)"))
            }
            let expectedLen = http?.expectedContentLength ?? resp.expectedContentLength
            let actualSize = ((try? fm.attributesOfItem(atPath: tmp.path))?[.size] as? Int64) ?? 0
            let contentEncoding = http?.value(forHTTPHeaderField: "Content-Encoding")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let isIdentityEncoding = (contentEncoding == nil || contentEncoding?.isEmpty == true || contentEncoding == "identity")
            if actualSize == 0 || (expectedLen > 0 && isIdentityEncoding && actualSize < expectedLen) {
                try? fm.removeItem(at: tmp)
                return .failure(.downloadFailed("Tệp nhạc tải chưa đủ dung lượng (\(actualSize)/\(expectedLen) byte)."))
            }
            let staging = fm.temporaryDirectory.appendingPathComponent("meine_lvs_dl_\(UUID().uuidString).tmp")
            try? fm.removeItem(at: staging)
            try fm.moveItem(at: tmp, to: staging)
            let ct = http?.value(forHTTPHeaderField: "Content-Type") ?? mimeHint
            let cd = http?.value(forHTTPHeaderField: "Content-Disposition")
            let res = await prepareOpenableAudioFile(
                from: staging, isTemporary: true, contentType: ct, contentDisposition: cd,
                filenameHint: track.title, badgeHint: track.badge, upstreamURL: candidate
            )
            if case .failure = res { try? fm.removeItem(at: staging) }
            return res
        } catch {
            return .failure(.downloadFailed(error.localizedDescription))
        }
    }

    @MainActor
    static func resolveLocalAudioURL(
        track: CatalogItem,
        sourceID: SourceID,
        downloads: OfflineDownloadManager,
        engine: AudioPlaybackEngine,
        preferredQuality: MeineMusicQuality,
        installedUpstreams: [UpstreamDescriptor] = [],
        onStatus: (@Sendable (String) -> Void)? = nil
    ) async throws -> (url: URL, isTemporary: Bool) {
        let hit = try await resolveNextAudioCandidate(
            track: track,
            sourceID: sourceID,
            downloads: downloads,
            engine: engine,
            preferredQuality: preferredQuality,
            installedUpstreams: installedUpstreams,
            excludingKeys: [],
            onStatus: onStatus
        )
        return (hit.url, hit.isTemporary)
    }

    @MainActor
    static func resolveNextAudioCandidate(
        track: CatalogItem,
        sourceID: SourceID,
        downloads: OfflineDownloadManager,
        engine: AudioPlaybackEngine,
        preferredQuality: MeineMusicQuality,
        installedUpstreams: [UpstreamDescriptor] = [],
        excludingKeys: Set<String>,
        onStatus: (@Sendable (String) -> Void)? = nil
    ) async throws -> (url: URL, isTemporary: Bool, candidateKey: String) {
        var lastError: LyricsVideoExportError = .noAudioSource
        let isSameLoadedTrack = (engine.loadedItemID == track.id)
        let baseHeaders = track.httpHeaders ?? [:]

        // 1) Local verified candidates (offline download -> active DSP engine file -> disk cache)
        var localCandidates: [URL] = []
        if let localDL = downloads.localMediaURL(sourceID: sourceID, itemID: track.id) {
            localCandidates.append(localDL)
        }
        if isSameLoadedTrack, let localEng = engine.resolvedLocalEngineURL {
            localCandidates.append(localEng)
        }
        if let cached = await AudioStreamCache.shared.cachedURL(for: track, qualityTag: preferredQuality.rawValue) {
            localCandidates.append(cached)
        }
        if isSameLoadedTrack, let activeFile = engine.activeURLAsset?.url, activeFile.isFileURL {
            localCandidates.append(activeFile)
        }
        if let trackFile = track.streamURL.flatMap(MediaLocator.url), trackFile.isFileURL {
            localCandidates.append(trackFile)
        }

        var seenPaths = Set<String>()
        for candidate in localCandidates {
            let relocated = LocalFileAccessBroker.relocateSandboxPathIfNeeded(candidate)
            guard seenPaths.insert(relocated.path).inserted else { continue }
            let key = "local:\(relocated.path)"
            guard !excludingKeys.contains(key) else { continue }
            let res = await prepareOpenableAudioFile(
                from: relocated, isTemporary: false,
                filenameHint: track.title, badgeHint: track.badge, upstreamURL: relocated
            )
            switch res {
            case .success(let ok): return (ok.url, ok.isTemporary, key)
            case .failure(let err): lastError = err
            }
        }

        // 2) Active direct http(s) URLs (unwrap loopback proxies; skip virtual custom schemes)
        var remoteCandidates: [(url: URL, key: String)] = []
        var seenRemotes = Set<String>()
        let rawRemotes: [URL?] = [
            isSameLoadedTrack ? engine.resolvedActiveStreamURL : nil,
            isSameLoadedTrack ? engine.resolvedOriginalStreamURL : nil,
            isSameLoadedTrack ? engine.activeURLAsset?.url : nil,
            track.streamURL.flatMap(MediaLocator.url)
        ]
        for raw in rawRemotes {
            guard let u = raw else { continue }
            let unwrapped = unwrapProxyURL(u)
            guard let sch = unwrapped.scheme?.lowercased(), (sch == "http" || sch == "https") else { continue }
            let absStr = unwrapped.absoluteString
            guard seenRemotes.insert(absStr).inserted else { continue }
            let key = "remote:\(absStr)"
            guard !excludingKeys.contains(key) else { continue }
            remoteCandidates.append((unwrapped, key))
        }
        if !remoteCandidates.isEmpty {
            onStatus?("Đang tải tệp nhạc…")
        }
        for remote in remoteCandidates {
            let res = await downloadRemoteAudioCandidate(
                remote.url, extraHeaders: baseHeaders, sourceIDKey: sourceID.rawValue, track: track
            )
            switch res {
            case .success(let ok): return (ok.url, ok.isTemporary, remote.key)
            case .failure(let err): lastError = err
            }
        }

        // 3) Fresh stream re-resolve for virtual track schemes (meine-music://, hentaipark://)
        let virtualRaw: String? = {
            if MeineMusicUpstreamEngine.isTrackScheme(track.streamURL) { return track.streamURL }
            if MeineMusicUpstreamEngine.isTrackScheme(track.detailURL) { return track.detailURL }
            return nil
        }()
        if let virtualRaw {
            var qualities: [MeineMusicQuality] = [preferredQuality]
            for q: MeineMusicQuality in [.high320, .standard128] where !qualities.contains(q) {
                qualities.append(q)
            }
            let remainingQualities = qualities.filter { !excludingKeys.contains("mm:\($0.rawValue)") }
            if !remainingQualities.isEmpty {
                onStatus?("Đang lấy lại link nhạc…")
            }
            for q in remainingQualities {
                let key = "mm:\(q.rawValue)"
                guard let resolved = await MeineMusicUpstreamEngine.resolveTrackStream(
                    trackURL: virtualRaw,
                    preferredQuality: q,
                    installedUpstreams: installedUpstreams,
                    forceRefresh: true
                ), let u = MediaLocator.url(for: resolved.streamURL) else { continue }
                var mergedHeaders = baseHeaders
                for (hk, hv) in resolved.headers where !hv.isEmpty {
                    mergedHeaders[hk] = hv
                }
                let res = await downloadRemoteAudioCandidate(
                    u, extraHeaders: mergedHeaders, sourceIDKey: sourceID.rawValue,
                    track: track, mimeHint: resolved.mimeHint
                )
                switch res {
                case .success(let ok): return (ok.url, ok.isTemporary, key)
                case .failure(let err): lastError = err
                }
            }
        }

        let hpRaw = [track.streamURL, track.detailURL].compactMap { $0 }.first { $0.hasPrefix("hentaipark://") }
        if let hpRaw,
           !excludingKeys.contains("hp:\(hpRaw)"),
           let resolvedHP = await HentaiParkUpstreamEngine.resolveAudioStream(audioSchemeURL: hpRaw),
           let u = MediaLocator.url(for: resolvedHP.streamURL) {
            onStatus?("Đang tải tệp âm thanh…")
            var mergedHeaders = baseHeaders
            for (hk, hv) in resolvedHP.headers where !hv.isEmpty {
                mergedHeaders[hk] = hv
            }
            let res = await downloadRemoteAudioCandidate(
                u, extraHeaders: mergedHeaders, sourceIDKey: sourceID.rawValue, track: track
            )
            switch res {
            case .success(let ok): return (ok.url, ok.isTemporary, "hp:\(hpRaw)")
            case .failure(let err): lastError = err
            }
        }

        throw lastError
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
        let scoped = audioURL.startAccessingSecurityScopedResource()
        defer { if scoped { audioURL.stopAccessingSecurityScopedResource() } }

        let throttle = ExportProgressThrottle()
        let extHint = audioURL.pathExtension
        let asset = AVURLAsset(url: audioURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let rawAssetDur: Double = (try? await asset.load(.duration).seconds) ?? 0

        throttle.report(progress: 0.02, status: "Đang chuẩn bị âm thanh…", force: true, handler: onProgress)

        let audioTracks: [AVAssetTrack]
        do {
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw LyricsVideoExportError.audioUnreadable(formatAVError(error, stage: "Không mở được rãnh âm thanh", extHint: extHint))
        }
        guard let audioTrack = audioTracks.first else {
            throw LyricsVideoExportError.noAudioSource
        }

        let trackTimeRange = (try? await audioTrack.load(.timeRange)) ?? CMTimeRange(start: .zero, duration: .invalid)
        let rawTrackDur = trackTimeRange.duration.isNumeric ? trackTimeRange.duration.seconds : 0
        var realDur: Double = 0
        if rawAssetDur.isFinite && rawAssetDur > 0.5 && rawTrackDur.isFinite && rawTrackDur > 0.5 {
            realDur = min(rawAssetDur, rawTrackDur)
        } else if rawTrackDur.isFinite && rawTrackDur > 0.5 {
            realDur = rawTrackDur
        } else if rawAssetDur.isFinite && rawAssetDur > 0.5 {
            realDur = rawAssetDur
        } else if let af = try? AVAudioFile(forReading: audioURL), af.processingFormat.sampleRate > 0, af.length > 0 {
            let afDur = Double(af.length) / af.processingFormat.sampleRate
            if afDur.isFinite && afDur > 0.5 { realDur = afDur }
        }

        let trackDuration = realDur > 0.5 ? realDur : max(10.0, (lines.last?.time ?? 0) + 6.0)
        let rawRange = project.effectiveClipRange(trackDuration: trackDuration)
        let clampedEnd = realDur > 0.5 ? min(realDur, rawRange.end) : rawRange.end
        let clampedStart = min(max(0, rawRange.start), max(0, clampedEnd - 0.5))
        let range = (start: clampedStart, end: max(clampedStart + 0.5, clampedEnd))
        let exportDuration = max(0.5, range.end - range.start)
        let fps = max(24, min(60, project.fps))
        let totalFrames = max(1, Int(ceil(exportDuration * Double(fps))))
        let size = project.aspect.pixelSize(for: project.resolution)
        let width = Int(size.width)
        let height = Int(size.height)

        let srcFormatDescs = (try? await audioTrack.load(.formatDescriptions)) ?? []
        let srcFormatDesc = srcFormatDescs.first
        let srcSampleRate: Double = srcFormatDesc
            .flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mSampleRate } ?? 0
        let roundedSrcRate = Int(srcSampleRate.rounded())
        let outputSampleRate: Double = (roundedSrcRate == 48_000 || roundedSrcRate == 96_000 || roundedSrcRate == 192_000)
            ? 48_000
            : 44_100
        let audioTimescale = CMTimeScale(outputSampleRate)

        let isSourceAAC: Bool = {
            guard let fmt = srcFormatDesc else { return false }
            return CMFormatDescriptionGetMediaSubType(fmt) == kAudioFormatMPEG4AAC
        }()
        let isRawADTS = extHint.lowercased() == "aac"
        let trackSegments = (try? await audioTrack.load(.segments)) ?? []
        let hasNonUnityRateSegment = trackSegments.contains { segment in
            !segment.isEmpty && segment.timeMapping.source.duration != segment.timeMapping.target.duration
        }
        let hasLeadingTrackOffset = trackTimeRange.start.isNumeric && trackTimeRange.start.seconds > 0.01
        let needsAudioProcessing = project.vocalRemovalEnabled
            || project.audioMuffleEnabled
            || project.useTrim
            || !isSourceAAC
            || isRawADTS
            || hasNonUnityRateSegment
            || hasLeadingTrackOffset
        let needsEnergy = project.showVisualizer
            || project.backgroundMotion == .beatPulse
            || project.beatZoomBurst > 0.01
            || project.beatShake > 0.01

        let processedAudioURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_lvs_pcm_\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: processedAudioURL) }

        var energyEnvelopeStorage: [Double] = []
        var audioSourceAsset: AVURLAsset = asset
        var audioSourceTrack: AVAssetTrack = audioTrack
        var isDirectPassthrough = !needsAudioProcessing

        func runProcessedAudioPipeline() async throws {
            let statusLabel = project.vocalRemovalEnabled ? "Đang tách giọng ca sĩ…" : "Đang xử lý âm thanh…"
            energyEnvelopeStorage = try await renderProcessedAudioAndEnergy(
                asset: asset,
                audioTrack: audioTrack,
                trackStart: trackTimeRange.start,
                start: range.start,
                duration: exportDuration,
                outputSampleRate: outputSampleRate,
                totalFrames: totalFrames,
                needsEnergy: needsEnergy,
                project: project,
                outputURL: processedAudioURL,
                onProgress: { p in
                    throttle.report(progress: 0.02 + p * 0.20, status: statusLabel, force: p >= 1.0, handler: onProgress)
                }
            )
            let procAsset = AVURLAsset(url: processedAudioURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            audioSourceAsset = procAsset
            do {
                guard let procTrack = try await procAsset.loadTracks(withMediaType: .audio).first else {
                    throw LyricsVideoExportError.audioUnreadable("Không tìm thấy rãnh âm thanh trong tệp tạm đã xử lý.")
                }
                audioSourceTrack = procTrack
            } catch let err as LyricsVideoExportError {
                throw err
            } catch {
                throw LyricsVideoExportError.audioUnreadable(formatAVError(error, stage: "Không mở được âm thanh đã xử lý", extHint: "m4a"))
            }
            isDirectPassthrough = false
        }

        if needsAudioProcessing {
            try await runProcessedAudioPipeline()
        } else {
            if needsEnergy {
                energyEnvelopeStorage = scanAudioEnergyOnly(
                    asset: asset,
                    audioTrack: audioTrack,
                    trackStart: trackTimeRange.start,
                    start: 0,
                    duration: exportDuration,
                    sampleRate: outputSampleRate,
                    totalFrames: totalFrames
                )
            }
        }

        if Task.isCancelled { throw LyricsVideoExportError.cancelled }
        let videoProgressBase: Double = needsAudioProcessing ? 0.24 : 0.08
        throttle.report(progress: videoProgressBase, status: "Đang tải hình nền…", force: true, handler: onProgress)

        // Register bundled fonts once before launching concurrent render workers
        CustomFontManager.registerBundledLyricFonts()

        // Step 2: Pre-load & downsample image clips, construct AVAssetReader samplers for videos
        let maxPx = max(width, height)
        let blurredFallback: CGImage? = {
            guard let fb = fallbackBackdropCG ?? artworkCG else { return nil }
            return project.backgroundBlur > 0.5
                ? LyricsVideoFrameRenderer.makeBlurredImage(fb, radius: project.backgroundBlur, targetSize: size)
                : fb
        }()
        var clipImages: [Int: CGImage] = [:]
        var videoSamplers: [Int: ClipVideoFrameSampler] = [:]
        var hasVideoClip = false
        if project.backgroundMode == .userMedia {
            for (i, clip) in project.mediaClips.enumerated() {
                if clip.kind == .image {
                    if let raw = LyricsVideoFrameRenderer.downsampleImage(at: clip.fileURL, maxPixel: maxPx) {
                        clipImages[i] = project.backgroundBlur > 0.5
                            ? LyricsVideoFrameRenderer.makeBlurredImage(raw, radius: project.backgroundBlur, targetSize: size)
                            : raw
                    }
                } else {
                    hasVideoClip = true
                    videoSamplers[i] = await ClipVideoFrameSampler.make(
                        url: clip.fileURL,
                        naturalDuration: clip.naturalDuration,
                        blurRadius: project.backgroundBlur,
                        targetSize: size,
                        fps: fps
                    )
                }
            }
        }

        // Pre-bake static background or static overlay once before the parallel export loop
        let renderCache = LyricsVideoRenderCache()
        let singleStaticMedia = (project.backgroundMode == .userMedia) ? (!hasVideoClip && project.mediaClips.count <= 1) : true
        let hasAnimatedBackground = hasVideoClip
            || !singleStaticMedia
            || project.backgroundMotion != .none
            || project.bicolorStrobe != .off
            || project.beatZoomBurst > 0.001
            || project.beatShake > 0.001
            || project.frameMask == .mirrorTile3x3

        if !hasAnimatedBackground {
            let staticBG: CGImage? = (project.backgroundMode == .userMedia) ? (clipImages[0] ?? blurredFallback) : blurredFallback
            LyricsVideoFrameRenderer.bakeStaticBackground(size: size, project: project, primaryBackground: staticBG, into: renderCache)
        } else {
            let scale = min(size.width, size.height) / 720.0
            renderCache.bakedStaticOverlay = LyricsVideoEffectsRenderer.bakeStaticOverlay(
                size: size,
                scale: scale,
                vignetteStrength: project.vignetteStrength,
                contrastVeil: .none,
                frameMask: project.frameMask
            )
        }

        // Step 3: Set up AVAssetWriter (H.264 / HEVC hardware video + AAC passthrough audio)
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Meine-LyricsVideo-\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: outURL)

        let workerCount = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount - 1))
        let maxInFlight = workerCount + 2

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]

        #if targetEnvironment(simulator)
        let preferredHEVC = false
        #else
        let preferredHEVC = (project.codec == .hevc)
        #endif
        let codecAttempts: [Bool] = preferredHEVC ? [true, false] : [false]

        struct PassthroughAudioFallbackNeeded: Error {}

        func buildWriter(
            useHEVC: Bool,
            audioFormatHint: CMFormatDescription?,
            allowPassthroughFallback: Bool,
            audioExt: String
        ) throws -> (AVAssetWriter, AVAssetWriterInput, AVAssetWriterInputPixelBufferAdaptor, AVAssetWriterInput) {
            try? FileManager.default.removeItem(at: outURL)
            let w: AVAssetWriter
            do {
                w = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
                w.shouldOptimizeForNetworkUse = false
            } catch {
                throw LyricsVideoExportError.writerSetupFailed(formatAVError(error, stage: "Không tạo được tệp MP4"))
            }
            var compression: [String: Any] = [
                AVVideoAverageBitRateKey: useHEVC ? Int(Double(project.resolution.videoBitrate) * 0.72) : project.resolution.videoBitrate,
                AVVideoMaxKeyFrameIntervalKey: Int(fps) * 2,
                AVVideoExpectedSourceFrameRateKey: Int(fps),
                AVVideoAllowFrameReorderingKey: false,
                kVTCompressionPropertyKey_RealTime as String: false
            ]
            compression[AVVideoProfileLevelKey] = useHEVC
                ? (kVTProfileLevel_HEVC_Main_AutoLevel as String)
                : AVVideoProfileLevelH264HighAutoLevel
            let videoSettings: [String: Any] = [
                AVVideoCodecKey: useHEVC ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
                ],
                AVVideoCompressionPropertiesKey: compression
            ]
            let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            vIn.expectsMediaDataInRealTime = false
            let adp = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: pixelAttrs)
            guard w.canAdd(vIn) else {
                throw LyricsVideoExportError.writerSetupFailed("Không thêm được luồng video (\(useHEVC ? "HEVC" : "H.264")).")
            }
            w.add(vIn)
            let candidateIn = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: audioFormatHint)
            candidateIn.expectsMediaDataInRealTime = false
            guard w.canAdd(candidateIn) else {
                if allowPassthroughFallback {
                    throw PassthroughAudioFallbackNeeded()
                }
                throw LyricsVideoExportError.audioUnreadable("Trình xuất MP4 không chấp nhận luồng âm thanh (.\(audioExt.lowercased())).")
            }
            w.add(candidateIn)
            guard w.startWriting() else {
                let msg = w.error.map { formatAVError($0, stage: "Không khởi chạy bộ mã hoá \(useHEVC ? "HEVC" : "H.264")") }
                    ?? "Không khởi chạy bộ mã hoá."
                throw LyricsVideoExportError.writerSetupFailed(msg)
            }
            return (w, vIn, adp, candidateIn)
        }

        // Start audio reader BEFORE attaching audioInput so writer never waits on an unstarted input.
        // If direct passthrough cannot start or be added to the MP4 writer, transcode once via renderProcessedAudioAndEnergy.
        var setupReader: AVAssetReader? = nil
        var setupOutput: AVAssetReaderTrackOutput? = nil
        var builtWriter: (AVAssetWriter, AVAssetWriterInput, AVAssetWriterInputPixelBufferAdaptor, AVAssetWriterInput)? = nil
        var lastWriterError: Error? = nil
        var didHandoffReader = false
        defer { if !didHandoffReader { setupReader?.cancelReading() } }

        for fallbackPass in 0..<2 {
            let canFallback = isDirectPassthrough && fallbackPass == 0
            let srcExt = audioSourceAsset.url.pathExtension
            let audioFormatHint = try? await audioSourceTrack.load(.formatDescriptions).first

            let readerCandidate: AVAssetReader
            do {
                readerCandidate = try AVAssetReader(asset: audioSourceAsset)
            } catch {
                if canFallback {
                    try await runProcessedAudioPipeline()
                    continue
                }
                throw LyricsVideoExportError.audioUnreadable(formatAVError(error, stage: "Không mở được đầu đọc âm thanh", extHint: srcExt))
            }
            if isDirectPassthrough {
                readerCandidate.timeRange = CMTimeRange(
                    start: .zero,
                    duration: CMTime(seconds: exportDuration, preferredTimescale: audioTimescale)
                )
            }
            let outputCandidate = AVAssetReaderTrackOutput(track: audioSourceTrack, outputSettings: nil)
            outputCandidate.alwaysCopiesSampleData = false
            guard readerCandidate.canAdd(outputCandidate) else {
                readerCandidate.cancelReading()
                if canFallback {
                    try await runProcessedAudioPipeline()
                    continue
                }
                throw LyricsVideoExportError.audioUnreadable("Không gắn được rãnh âm thanh vào đầu đọc (.\(srcExt.lowercased())).")
            }
            readerCandidate.add(outputCandidate)
            guard readerCandidate.startReading() else {
                let rErr = readerCandidate.error
                readerCandidate.cancelReading()
                if canFallback {
                    try await runProcessedAudioPipeline()
                    continue
                }
                let msg = rErr.map { formatAVError($0, stage: "Không khởi chạy được đầu đọc âm thanh", extHint: srcExt) }
                    ?? "Không khởi chạy được đầu đọc âm thanh."
                throw LyricsVideoExportError.audioUnreadable(msg)
            }

            setupReader = readerCandidate
            setupOutput = outputCandidate
            builtWriter = nil
            lastWriterError = nil
            var needsPassthroughFallback = false

            for attemptHEVC in codecAttempts {
                do {
                    builtWriter = try buildWriter(
                        useHEVC: attemptHEVC,
                        audioFormatHint: audioFormatHint,
                        allowPassthroughFallback: canFallback,
                        audioExt: srcExt
                    )
                    break
                } catch is PassthroughAudioFallbackNeeded {
                    needsPassthroughFallback = true
                    break
                } catch {
                    lastWriterError = error
                }
            }

            if needsPassthroughFallback {
                readerCandidate.cancelReading()
                setupReader = nil
                setupOutput = nil
                try? FileManager.default.removeItem(at: outURL)
                try await runProcessedAudioPipeline()
                continue
            }
            if builtWriter != nil {
                break
            }
            readerCandidate.cancelReading()
            setupReader = nil
            setupOutput = nil
            break
        }

        guard let (writer, videoInput, adaptor, requiredAudioInput) = builtWriter,
              let resolvedAudioReader = setupReader,
              let resolvedAudioOutput = setupOutput else {
            throw lastWriterError ?? LyricsVideoExportError.writerSetupFailed("Không khởi tạo được trình xuất video.")
        }
        didHandoffReader = true
        let audioReader: AVAssetReader? = resolvedAudioReader
        let audioOutput: AVAssetReaderTrackOutput? = resolvedAudioOutput
        let audioInput: AVAssetWriterInput? = requiredAudioInput
        let energyEnvelope = energyEnvelopeStorage
        writer.startSession(atSourceTime: .zero)

        let poolAttrs: [String: Any] = [
            kCVPixelBufferPoolMinimumBufferCountKey as String: maxInFlight + 2
        ]
        var customPool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, poolAttrs as CFDictionary, pixelAttrs as CFDictionary, &customPool)
        guard let pixelPool = customPool ?? adaptor.pixelBufferPool else {
            audioReader?.cancelReading()
            writer.cancelWriting()
            throw LyricsVideoExportError.writerSetupFailed("Không tạo được bộ đệm khung hình.")
        }

        // Conservative duplicate-frame reuse eligibility (only when strictly deterministic & idle)
        let hasDynamicOverlay = project.overlays.contains { item in
            if item.animation != .none { return true }
            switch item.kind {
            case .sticker(let art): return art.isDynamic
            case .textBadge(_, _, let preset): return preset == .liveDot || preset == .nowPlaying
            default: return false
            }
        }
        let canReuseStaticFrames = !hasAnimatedBackground
            && !project.showVisualizer
            && project.particleStyle == .none
            && !hasDynamicOverlay
            && project.bicolorStrobe == .off
            && project.beatZoomBurst <= 0.001
            && project.beatShake <= 0.001
            && project.lightLeakIntensity <= 0.02
            && project.filmGrain <= 0.02
            && project.stickerEmoji.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && project.frameMask != .waterReflection
            && project.trackCardStyle != .vinyl
            && project.trackCardStyle != .cdDisc
            && project.trackCardStyle != .cassette
            && project.trackCardStyle != .polaroid
            && project.trackCardStyle != .iphoneNowPlaying
            && project.trackCardStyle != .spotifyCard
            && project.trackCardStyle != .ipodClassic
            && project.trackCardStyle != .blurredUIBackdrop
            && !project.introFlashEnabled
            && !project.outroEnabled
            && project.clipTransition != .starWipe
            && project.exitStyle == .none
            && !project.stanzaExitEnabled
            && project.textFillMode != .rainbowGradient
            && project.textFillMode != .glitchRGB
            && project.textFillMode != .hollowToSolidKaraoke
            && project.textFillMode != .invertedHighlightBlock

        let state = ExportPipelineState(totalFrames: totalFrames, maxInFlight: maxInFlight)
        let muxGroup = DispatchGroup()
        let workGroup = DispatchGroup()
        let producerQueue = DispatchQueue(label: "meine.lvs.producer", qos: .userInitiated)
        let renderQueue = DispatchQueue(label: "meine.lvs.render", qos: .userInitiated, attributes: .concurrent)
        let renderSlots = DispatchSemaphore(value: workerCount)
        let writerQueue = DispatchQueue(label: "meine.lvs.writer", qos: .userInitiated)
        let audioQueue = DispatchQueue(label: "meine.lvs.audio", qos: .userInitiated)

        let writerBox = UncheckedSendableBox(writer)
        let videoInBox = UncheckedSendableBox(videoInput)
        let adaptorBox = UncheckedSendableBox(adaptor)
        let poolBox = UncheckedSendableBox(pixelPool)
        let audioInBox = UncheckedSendableBox(audioInput)
        let audioOutBox = UncheckedSendableBox(audioOutput)
        let audioReaderBox = UncheckedSendableBox(audioReader)
        let samplersBox = UncheckedSendableBox(videoSamplers)
        let clipImagesBox = UncheckedSendableBox(clipImages)
        let fallbackBox = UncheckedSendableBox(blurredFallback)
        let artBox = UncheckedSendableBox(artworkCG)
        let muxFlags = MuxChannelState()
        let renderStartTime = CACurrentMediaTime()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        let finishVideoOnWriterQueue: @Sendable () -> Void = {
            guard !muxFlags.videoFinished else { return }
            muxFlags.videoFinished = true
            muxFlags.lastAppendedBuffer = nil
            if writerBox.value.status == .writing {
                videoInBox.value.markAsFinished()
            }
            muxGroup.leave()
        }

        let hasAudioPump = (audioInput != nil && audioOutput != nil)
        let finishAudioOnAudioQueue: @Sendable () -> Void = {
            guard hasAudioPump, !muxFlags.audioFinished else { return }
            muxFlags.audioFinished = true
            if writerBox.value.status == .writing {
                audioInBox.value?.markAsFinished()
            }
            muxGroup.leave()
        }

        state.setOnStop {
            writerQueue.async { finishVideoOnWriterQueue() }
            audioQueue.async { finishAudioOnAudioQueue() }
        }

        // Video writer pump (strict monotonic PTS order, zero sleep polling)
        muxGroup.enter()
        videoInput.requestMediaDataWhenReady(on: writerQueue) {
            if muxFlags.videoFinished { return }
            while videoInBox.value.isReadyForMoreMediaData {
                switch state.waitForNextFrameOrStop() {
                case .done, .stopped:
                    finishVideoOnWriterQueue()
                    return
                case .frame(let idx, let ready):
                    let pts = CMTime(value: CMTimeValue(idx), timescale: fps)
                    let pb: CVPixelBuffer?
                    switch ready {
                    case .buffer(let b):
                        if canReuseStaticFrames { muxFlags.lastAppendedBuffer = b }
                        pb = b
                    case .reusePrevious:
                        pb = muxFlags.lastAppendedBuffer
                    }
                    guard let pb, adaptorBox.value.append(pb, withPresentationTime: pts) else {
                        let msg = writerBox.value.error?.localizedDescription ?? "Không ghi được khung hình."
                        state.abort(LyricsVideoExportError.writerSetupFailed(msg))
                        finishVideoOnWriterQueue()
                        return
                    }
                    let done = idx + 1
                    let pct = Double(done) / Double(totalFrames)
                    let prog = videoProgressBase + pct * (0.98 - videoProgressBase)
                    let dt = max(0.05, CACurrentMediaTime() - renderStartTime)
                    let curFPS = Double(done) / dt
                    let status: String
                    if curFPS > 0.5 && done >= 3 {
                        let eta = max(1, Int(ceil(Double(totalFrames - done) / curFPS)))
                        status = "Đang xuất · \(Int(curFPS.rounded())) fps · còn ~\(eta)s"
                    } else {
                        status = "Đang xuất · \(done)/\(totalFrames)"
                    }
                    throttle.report(progress: prog, status: status, force: done == totalFrames, handler: onProgress)
                }
            }
        }

        // Concurrent audio passthrough pump
        let audioSourceExt = audioSourceAsset.url.pathExtension
        if let aIn = audioInput, hasAudioPump {
            muxGroup.enter()
            aIn.requestMediaDataWhenReady(on: audioQueue) {
                if muxFlags.audioFinished { return }
                guard let aOut = audioOutBox.value else {
                    finishAudioOnAudioQueue()
                    return
                }
                while aIn.isReadyForMoreMediaData {
                    if state.isStopped {
                        finishAudioOnAudioQueue()
                        return
                    }
                    guard let sample = aOut.copyNextSampleBuffer() else {
                        if let r = audioReaderBox.value, r.status == .failed {
                            let msg = r.error.map { formatAVError($0, stage: "Lỗi đọc luồng âm thanh", extHint: audioSourceExt) }
                                ?? "Đầu đọc âm thanh gặp lỗi khi ghép MP4."
                            state.abort(LyricsVideoExportError.audioUnreadable(msg))
                        }
                        finishAudioOnAudioQueue()
                        return
                    }
                    let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                    if pts.isValid && !pts.isIndefinite && CMTimeCompare(pts, .zero) < 0 {
                        continue
                    }
                    if !aIn.append(sample) {
                        let msg = writerBox.value.error.map { formatAVError($0, stage: "Không ghi được luồng âm thanh vào MP4") }
                            ?? "Không ghi được mẫu âm thanh vào tệp MP4."
                        state.abort(LyricsVideoExportError.writerSetupFailed(msg))
                        finishAudioOnAudioQueue()
                        return
                    }
                }
            }
        }

        // Single serial producer feeding concurrent render workers
        let bakedBGData = renderCache.bakedStaticBackgroundBGRA
        let bakedBGBPR = renderCache.bakedStaticBackgroundBytesPerRow
        workGroup.enter()
        producerQueue.async {
            defer { workGroup.leave() }
            var prevReuseKey: String? = nil

            for frameIdx in 0..<totalFrames {
                if state.isStopped { break }

                let elapsed = Double(frameIdx) / Double(fps)
                let songTime = range.start + elapsed
                let energy = frameIdx < energyEnvelope.count ? energyEnvelope[frameIdx] : 0.25
                let lyricTime = songTime + project.lyricTimeOffset
                let curLineIdx = LyricsVideoFrameRenderer.activeLineIndex(at: lyricTime, in: lines, syncMode: syncMode)

                var primaryBG: CGImage? = fallbackBox.value
                var nextBG: CGImage? = nil
                var cf: Double = 0
                let curLineFill: LyricsVideoTextFillMode = (curLineIdx >= 0 && curLineIdx < lines.count)
                    ? (project.lineOverrides[lines[curLineIdx].id]?.fillMode ?? project.textFillMode)
                    : project.textFillMode
                if project.backgroundMode == .userMedia,
                   let info = project.clipIndexAndLocalTime(at: elapsed, lineIndex: curLineIdx >= 0 ? curLineIdx : 0) {
                    primaryBG = clipImagesBox.value[info.index] ?? samplersBox.value[info.index]?.frame(at: info.localTime) ?? fallbackBox.value
                    let needsNext = (info.crossfade > 0.005) || (project.textFillMode == .videoInText) || (curLineFill == .videoInText)
                    if let ni = info.nextIndex, needsNext {
                        nextBG = clipImagesBox.value[ni] ?? samplersBox.value[ni]?.frame(at: 0) ?? fallbackBox.value
                        cf = info.crossfade
                    }
                }

                // Check conservative duplicate-frame reuse
                if canReuseStaticFrames && frameIdx > 0 && cf <= 0.005 {
                    let activeKey: String? = {
                        guard curLineFill != .rainbowGradient && curLineFill != .glitchRGB && curLineFill != .hollowToSolidKaraoke && curLineFill != .invertedHighlightBlock else { return nil }
                        let lineID: Int
                        let lineElapsed: Double
                        let lineMotion: LyricsVideoMotionStyle
                        if curLineIdx >= 0 && curLineIdx < lines.count {
                            let l = lines[curLineIdx]
                            lineID = l.id
                            lineElapsed = lyricTime - l.time
                            lineMotion = project.lineOverrides[l.id]?.motionStyle ?? project.motionStyle
                        } else {
                            lineID = -1
                            lineElapsed = 999
                            lineMotion = project.motionStyle
                        }
                        guard lineElapsed > 0.65 else { return nil }
                        switch lineMotion {
                        case .cinemaFade, .spotifyFlow, .editorialSerif, .slideUp, .slideLeft, .zoomIn, .riseFade:
                            let ovMask = project.overlays.map { item -> Character in
                                let okS = item.startTime.map { songTime >= $0 } ?? true
                                let okE = item.endTime.map { songTime <= $0 } ?? true
                                return (okS && okE) ? "1" : "0"
                            }
                            return "\(lineID)|\(String(ovMask))"
                        default:
                            return nil
                        }
                    }()
                    if let activeKey, activeKey == prevReuseKey {
                        state.submitReuse(for: frameIdx)
                        continue
                    }
                    prevReuseKey = activeKey
                } else {
                    prevReuseKey = nil
                }

                guard state.acquireSlot() else { break }

                var pbOpt: CVPixelBuffer?
                let rc = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, poolBox.value, &pbOpt)
                guard rc == kCVReturnSuccess, let pb = pbOpt else {
                    state.abort(LyricsVideoExportError.writerSetupFailed("Không cấp phát được bộ đệm khung hình (\(rc))."))
                    break
                }

                let pbBox = UncheckedSendableBox(pb)
                let pBGBox = UncheckedSendableBox(primaryBG)
                let nBGBox = UncheckedSendableBox(nextBG)
                renderSlots.wait()
                workGroup.enter()
                renderQueue.async {
                    defer {
                        renderSlots.signal()
                        workGroup.leave()
                    }
                    autoreleasepool {
                        let buf = pbBox.value
                        CVPixelBufferLockBaseAddress(buf, [])
                        var didCopyBG = false
                        if let base = CVPixelBufferGetBaseAddress(buf) {
                            let dstBPR = CVPixelBufferGetBytesPerRow(buf)
                            if let bgData = bakedBGData, bakedBGBPR > 0 {
                                let copyBytes = min(dstBPR, bakedBGBPR)
                                bgData.withUnsafeBytes { rawSrc in
                                    guard let srcBase = rawSrc.baseAddress else { return }
                                    if dstBPR == bakedBGBPR {
                                        memcpy(base, srcBase, copyBytes * height)
                                    } else {
                                        for row in 0..<height {
                                            memcpy(base.advanced(by: row * dstBPR), srcBase.advanced(by: row * bakedBGBPR), copyBytes)
                                        }
                                    }
                                }
                                didCopyBG = true
                            }
                            if let ctx = CGContext(
                                data: base,
                                width: width,
                                height: height,
                                bitsPerComponent: 8,
                                bytesPerRow: dstBPR,
                                space: LyricsVideoRenderCache.sharedColorSpace,
                                bitmapInfo: bitmapInfo
                            ) {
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
                                    primaryBackground: pBGBox.value,
                                    nextBackground: nBGBox.value,
                                    crossfade: cf,
                                    artwork: artBox.value,
                                    audioEnergy: energy,
                                    elapsed: elapsed,
                                    exportDuration: exportDuration,
                                    skipBackgroundIfBaked: didCopyBG,
                                    cache: renderCache
                                )
                            }
                        }
                        // Unlock CVPixelBuffer BEFORE submitting to writer
                        CVPixelBufferUnlockBaseAddress(buf, [])
                        state.submitBuffer(buf, for: frameIdx)
                    }
                }
            }
        }

        await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                muxGroup.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    cont.resume()
                }
            }
        } onCancel: {
            state.cancel()
        }

        // Ensure all producer & worker blocks have exited before touching shared resources
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            workGroup.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                cont.resume()
            }
        }
        for sampler in samplersBox.value.values { sampler.invalidate() }
        renderCache.clear()

        if let err = state.stopError {
            audioReaderBox.value?.cancelReading()
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: outURL)
            throw err
        }

        throttle.report(progress: 0.99, status: "Đang hoàn tất…", force: true, handler: onProgress)
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writer.finishWriting { cont.resume() }
        }
        if writer.status != .completed {
            try? FileManager.default.removeItem(at: outURL)
            let msg = writer.error.map { formatAVError($0, stage: "Kết xuất MP4 không hoàn tất") }
                ?? "Kết xuất không hoàn tất (trạng thái \(writer.status.rawValue))."
            throw LyricsVideoExportError.writerSetupFailed(msg)
        }
        throttle.report(progress: 1.0, status: "Hoàn tất!", force: true, handler: onProgress)
        return outURL
    }

    private static func makeStereoChannelLayoutData() -> Data {
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo
        return withUnsafeBytes(of: &layout) { Data($0) }
    }

    private static func makeStereoPCMReadSettings(sampleRate: Double) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVChannelLayoutKey: makeStereoChannelLayoutData(),
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
    }

    private static func accumulateEnergy(
        samples: UnsafePointer<Float>,
        stride: vDSP_Stride = 1,
        count: Int,
        startSample: Int64,
        samplesPerFrame: Double,
        sum: inout [Double],
        cnt: inout [Int]
    ) {
        let totalFrames = sum.count
        guard totalFrames > 0, count > 0, samplesPerFrame > 0, stride > 0 else { return }
        let step = Int(stride)
        var offset = 0
        while offset < count {
            let globalPos = startSample + Int64(offset)
            let fIdx = min(totalFrames - 1, max(0, Int(Double(globalPos) / samplesPerFrame)))
            let nextFrameStart = Int64(ceil(Double(fIdx + 1) * samplesPerFrame))
            let chunk = min(count - offset, max(1, Int(nextFrameStart - globalPos)))
            var sq: Float = 0
            vDSP_svesq(samples.advanced(by: offset * step), stride, &sq, vDSP_Length(chunk))
            sum[fIdx] += Double(sq)
            cnt[fIdx] += chunk
            offset += chunk
        }
    }

    private static func scanAudioEnergyOnly(
        asset: AVURLAsset,
        audioTrack: AVAssetTrack,
        trackStart: CMTime,
        start: Double,
        duration: Double,
        sampleRate: Double,
        totalFrames: Int
    ) -> [Double] {
        guard totalFrames > 0, duration > 0, sampleRate > 0 else { return [] }
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            return []
        }
        defer {
            if reader.status == .reading {
                reader.cancelReading()
            }
        }
        let timescale = CMTimeScale(sampleRate)
        let baseStart = (trackStart.isNumeric && CMTimeCompare(trackStart, .zero) > 0) ? trackStart : .zero
        reader.timeRange = CMTimeRange(
            start: CMTimeAdd(baseStart, CMTime(seconds: start, preferredTimescale: timescale)),
            duration: CMTime(seconds: duration, preferredTimescale: timescale)
        )
        let rOut = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: makeStereoPCMReadSettings(sampleRate: sampleRate))
        rOut.alwaysCopiesSampleData = false
        guard reader.canAdd(rOut) else { return [] }
        reader.add(rOut)
        guard reader.startReading() else { return [] }

        let totalSamples = max(1, Int64(round(duration * sampleRate)))
        let samplesPerFrame = Double(totalSamples) / Double(max(1, totalFrames))
        var energySum = [Double](repeating: 0, count: totalFrames)
        var energyCnt = [Int](repeating: 0, count: totalFrames)
        var readSamples: Int64 = 0

        var ablCapacity = MemoryLayout<AudioBufferList>.size + MemoryLayout<AudioBuffer>.size * 2
        var rawABL = UnsafeMutableRawPointer.allocate(byteCount: ablCapacity, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawABL.deallocate() }

        while let sb = rOut.copyNextSampleBuffer() {
            if Task.isCancelled { return [] }
            let n = CMSampleBufferGetNumSamples(sb)
            guard n > 0 else { continue }
            var isNonInterleaved = false
            var channels = 2
            var isFloat = true
            if let fmt = CMSampleBufferGetFormatDescription(sb),
               let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fmt) {
                let inASBD = asbdPtr.pointee
                isFloat = (inASBD.mFormatFlags & kAudioFormatFlagIsFloat) != 0
                isNonInterleaved = (inASBD.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
                channels = max(1, Int(inASBD.mChannelsPerFrame))
            }
            guard isFloat else { continue }

            var ablNeeded = 0
            let probeSt = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
                sb,
                bufferListSizeNeededOut: &ablNeeded,
                bufferListOut: nil,
                bufferListSize: 0,
                blockBufferAllocator: nil,
                blockBufferMemoryAllocator: nil,
                flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
                blockBufferOut: nil
            )
            if probeSt != noErr && ablNeeded == 0 { continue }
            if ablNeeded > ablCapacity {
                rawABL.deallocate()
                ablCapacity = ablNeeded
                rawABL = UnsafeMutableRawPointer.allocate(byteCount: ablCapacity, alignment: MemoryLayout<AudioBufferList>.alignment)
            }
            var blockBuf: CMBlockBuffer?
            let ablPtr = rawABL.bindMemory(to: AudioBufferList.self, capacity: 1)
            let st = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
                sb,
                bufferListSizeNeededOut: nil,
                bufferListOut: ablPtr,
                bufferListSize: ablCapacity,
                blockBufferAllocator: nil,
                blockBufferMemoryAllocator: nil,
                flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
                blockBufferOut: &blockBuf
            )
            guard st == noErr else { continue }
            withExtendedLifetime(blockBuf) {
                let abl = UnsafeMutableAudioBufferListPointer(ablPtr)
                if isNonInterleaved {
                    guard abl.count >= 1, let lPtr = abl[0].mData?.assumingMemoryBound(to: Float.self) else { return }
                    let validN = min(n, Int(abl[0].mDataByteSize) / MemoryLayout<Float>.size)
                    guard validN > 0 else { return }
                    accumulateEnergy(samples: lPtr, count: validN, startSample: readSamples, samplesPerFrame: samplesPerFrame, sum: &energySum, cnt: &energyCnt)
                    if abl.count >= 2, let rPtr = abl[1].mData?.assumingMemoryBound(to: Float.self) {
                        let validR = min(validN, Int(abl[1].mDataByteSize) / MemoryLayout<Float>.size)
                        if validR > 0 {
                            accumulateEnergy(samples: rPtr, count: validR, startSample: readSamples, samplesPerFrame: samplesPerFrame, sum: &energySum, cnt: &energyCnt)
                        }
                    }
                    readSamples += Int64(validN)
                } else {
                    guard abl.count >= 1, let base = abl[0].mData?.assumingMemoryBound(to: Float.self) else { return }
                    let ch = max(1, Int(abl[0].mNumberChannels) > 0 ? Int(abl[0].mNumberChannels) : channels)
                    let validN = min(n, Int(abl[0].mDataByteSize) / (ch * MemoryLayout<Float>.size))
                    guard validN > 0 else { return }
                    let stride = vDSP_Stride(ch)
                    accumulateEnergy(samples: base, stride: stride, count: validN, startSample: readSamples, samplesPerFrame: samplesPerFrame, sum: &energySum, cnt: &energyCnt)
                    if ch >= 2 {
                        accumulateEnergy(samples: base.advanced(by: 1), stride: stride, count: validN, startSample: readSamples, samplesPerFrame: samplesPerFrame, sum: &energySum, cnt: &energyCnt)
                    }
                    readSamples += Int64(validN)
                }
            }
        }
        guard readSamples > 0 else { return [] }

        return (0..<totalFrames).map { i in
            guard energyCnt[i] > 0 else { return 0.2 }
            return min(1.0, sqrt(energySum[i] / Double(energyCnt[i])) * 3.2)
        }
    }

    private enum SampleBufferStageResult {
        case staged(count: Int, isMono: Bool)
        case empty
        case statusError(OSStatus)
        case sampleRateMismatch(Double)
        case unsupportedPCMFormat(AudioStreamBasicDescription)
    }

    private final class ProcessedAudioSink {
        private let sampleRate: Double
        private let timescale: CMTimeScale
        private let writer: AVAssetWriter
        private let audioInput: AVAssetWriterInput
        private let formatDesc: CMAudioFormatDescription
        private let outputURL: URL
        private let project: LyricsVideoProject
        private let remover: SpectralVocalRemover?
        private let totalSamples: Int64
        private let fadeSamples: Int64
        private let muffleAlpha: Float
        private let muffleStartSample: Int64
        private let needsEnergy: Bool
        private let totalFrames: Int
        private let samplesPerFrame: Double
        private let skipFrames: Int64
        private let maxOutputFrames: Int64

        private var energySum: [Double]
        private var energyCnt: [Int]
        private var lpStateL: Float = 0
        private var lpStateR: Float = 0
        private var leftBuf: [Float] = []
        private var rightBuf: [Float] = []
        private var interleavedBuf: [Float] = []
        private var seenFrames: Int64 = 0
        private(set) var writtenSamples: Int64 = 0
        private var isFinished = false

        var isDone: Bool {
            maxOutputFrames > 0 && writtenSamples >= maxOutputFrames
        }

        init(
            sampleRate: Double,
            duration: Double,
            totalFrames: Int,
            needsEnergy: Bool,
            project: LyricsVideoProject,
            outputURL: URL,
            skipFrames: Int64,
            maxOutputFrames: Int64
        ) throws {
            self.sampleRate = sampleRate
            self.timescale = CMTimeScale(sampleRate)
            self.outputURL = outputURL
            self.project = project
            self.needsEnergy = needsEnergy
            self.totalFrames = totalFrames
            self.skipFrames = max(0, skipFrames)
            self.maxOutputFrames = max(0, maxOutputFrames)

            try? FileManager.default.removeItem(at: outputURL)
            do {
                self.writer = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)
            } catch {
                throw LyricsVideoExportError.writerSetupFailed(
                    LyricsVideoExporter.formatAVError(error, stage: "Không tạo được tệp âm thanh tạm", extHint: "m4a")
                )
            }

            var layout = AudioChannelLayout()
            layout.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo
            let layoutData = withUnsafeBytes(of: &layout) { Data($0) }
            var asbd = AudioStreamBasicDescription(
                mSampleRate: sampleRate,
                mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                mBytesPerPacket: 8,
                mFramesPerPacket: 1,
                mBytesPerFrame: 8,
                mChannelsPerFrame: 2,
                mBitsPerChannel: 32,
                mReserved: 0
            )
            var formatDescOpt: CMAudioFormatDescription?
            let fdStatus = CMAudioFormatDescriptionCreate(
                allocator: nil,
                asbd: &asbd,
                layoutSize: MemoryLayout<AudioChannelLayout>.size,
                layout: &layout,
                magicCookieSize: 0,
                magicCookie: nil,
                extensions: nil,
                formatDescriptionOut: &formatDescOpt
            )
            guard fdStatus == noErr, let formatDesc = formatDescOpt else {
                throw LyricsVideoExportError.writerSetupFailed(
                    "Lỗi định dạng PCM tạm (mã \(LyricsVideoExporter.formatOSStatus(fdStatus)))."
                )
            }
            self.formatDesc = formatDesc

            let writeSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 2,
                AVChannelLayoutKey: layoutData,
                AVEncoderBitRateKey: 192_000
            ]
            let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: writeSettings, sourceFormatHint: formatDesc)
            aIn.expectsMediaDataInRealTime = false
            guard self.writer.canAdd(aIn) else {
                throw LyricsVideoExportError.writerSetupFailed("Không gắn được đầu vào mã hoá AAC cho tệp âm thanh tạm.")
            }
            self.writer.add(aIn)
            guard self.writer.startWriting() else {
                let msg = self.writer.error.map {
                    LyricsVideoExporter.formatAVError($0, stage: "Không khởi chạy bộ mã hoá AAC tạm", extHint: "m4a")
                } ?? "Không khởi chạy được tệp âm thanh tạm."
                throw LyricsVideoExportError.writerSetupFailed(msg)
            }
            self.writer.startSession(atSourceTime: .zero)
            self.audioInput = aIn

            self.remover = project.vocalRemovalEnabled ? SpectralVocalRemover() : nil
            let totalSamples = max(1, Int64(round(duration * sampleRate)))
            self.totalSamples = totalSamples
            self.fadeSamples = project.useTrim ? min(totalSamples / 4, Int64(0.30 * sampleRate)) : 0
            let muffleCutoff = max(250.0, min(6000.0, project.audioMuffleCutoffHz))
            self.muffleAlpha = Float(1.0 - exp(-2.0 * .pi * muffleCutoff / sampleRate))
            self.muffleStartSample = Int64(Double(totalSamples) * min(0.95, max(0.0, project.audioMuffleStartFraction)))
            self.energySum = needsEnergy ? [Double](repeating: 0, count: totalFrames) : []
            self.energyCnt = needsEnergy ? [Int](repeating: 0, count: totalFrames) : []
            self.samplesPerFrame = Double(totalSamples) / Double(max(1, totalFrames))
        }

        private func sliceRange(count: Int) -> (offset: Int, take: Int) {
            guard count > 0, !isDone else { return (0, 0) }
            var srcOffset = 0
            var take = count
            if seenFrames < skipFrames {
                let toSkip = Int(min(Int64(take), skipFrames - seenFrames))
                seenFrames += Int64(toSkip)
                srcOffset += toSkip
                take -= toSkip
            }
            guard take > 0 else { return (0, 0) }
            seenFrames += Int64(take)
            if maxOutputFrames > 0 {
                let remaining = maxOutputFrames - writtenSamples
                if remaining <= 0 { return (0, 0) }
                take = Int(min(Int64(take), remaining))
            }
            return (srcOffset, take)
        }

        private func ensureBufferCapacity(_ n: Int) {
            if leftBuf.count < n {
                leftBuf = [Float](repeating: 0, count: n)
                rightBuf = [Float](repeating: 0, count: n)
            }
            if interleavedBuf.count < n * 2 {
                interleavedBuf = [Float](repeating: 0, count: n * 2)
            }
        }

        func stagePlanar(left: UnsafePointer<Float>, right: UnsafePointer<Float>, count: Int) -> Int {
            let (offset, take) = sliceRange(count: count)
            guard take > 0 else { return 0 }
            ensureBufferCapacity(take)
            let byteCount = take * MemoryLayout<Float>.size
            leftBuf.withUnsafeMutableBytes { lb in
                guard let dst = lb.baseAddress else { return }
                memcpy(dst, left.advanced(by: offset), byteCount)
            }
            rightBuf.withUnsafeMutableBytes { rb in
                guard let dst = rb.baseAddress else { return }
                memcpy(dst, right.advanced(by: offset), byteCount)
            }
            return take
        }

        func stageInterleaved(samples: UnsafePointer<Float>, count: Int, channels: Int) -> Int {
            let (offset, take) = sliceRange(count: count)
            guard take > 0 else { return 0 }
            ensureBufferCapacity(take)
            if channels <= 1 {
                for i in 0..<take {
                    let v = samples[offset + i]
                    leftBuf[i] = v
                    rightBuf[i] = v
                }
            } else {
                for i in 0..<take {
                    let base = (offset + i) * channels
                    leftBuf[i] = samples[base]
                    rightBuf[i] = samples[base + 1]
                }
            }
            return take
        }

        func flushStaged(count: Int, isMono: Bool, onProgress: @Sendable (Double) -> Void) async throws {
            guard count > 0 else { return }
            if needsEnergy {
                leftBuf.withUnsafeBufferPointer { lb in
                    rightBuf.withUnsafeBufferPointer { rb in
                        guard let lPtr = lb.baseAddress, let rPtr = rb.baseAddress else { return }
                        LyricsVideoExporter.accumulateEnergy(
                            samples: lPtr, count: count, startSample: writtenSamples,
                            samplesPerFrame: samplesPerFrame, sum: &energySum, cnt: &energyCnt
                        )
                        LyricsVideoExporter.accumulateEnergy(
                            samples: rPtr, count: count, startSample: writtenSamples,
                            samplesPerFrame: samplesPerFrame, sum: &energySum, cnt: &energyCnt
                        )
                    }
                }
            }

            if let remover {
                leftBuf.withUnsafeMutableBufferPointer { lb in
                    rightBuf.withUnsafeMutableBufferPointer { rb in
                        guard let lPtr = lb.baseAddress, let rPtr = rb.baseAddress else { return }
                        remover.processInPlace(
                            left: lPtr,
                            right: rPtr,
                            frameCount: count,
                            sampleRate: sampleRate,
                            strength: project.vocalRemovalStrength,
                            preserveBass: project.vocalRemovalPreserveBass,
                            isMonoInput: isMono
                        )
                    }
                }
            }

            if project.audioMuffleEnabled && writtenSamples + Int64(count) > muffleStartSample {
                let ramp = max(1.0, Float(0.6 * sampleRate))
                for i in 0..<count {
                    let pos = writtenSamples + Int64(i)
                    lpStateL += muffleAlpha * (leftBuf[i] - lpStateL)
                    lpStateR += muffleAlpha * (rightBuf[i] - lpStateR)
                    if pos >= muffleStartSample {
                        let mix = min(1.0, Float(pos - muffleStartSample) / ramp)
                        leftBuf[i] = leftBuf[i] * (1 - mix) + lpStateL * mix
                        rightBuf[i] = rightBuf[i] * (1 - mix) + lpStateR * mix
                    }
                }
            }

            if fadeSamples > 0 {
                for i in 0..<count {
                    let pos = writtenSamples + Int64(i)
                    var g: Float = 1.0
                    if pos < fadeSamples { g = min(g, Float(pos) / Float(fadeSamples)) }
                    let rem = totalSamples - pos
                    if rem < fadeSamples { g = min(g, max(0, Float(rem) / Float(fadeSamples))) }
                    if g < 0.999 { leftBuf[i] *= g; rightBuf[i] *= g }
                }
            }

            for i in 0..<count {
                interleavedBuf[i * 2] = leftBuf[i]
                interleavedBuf[i * 2 + 1] = rightBuf[i]
            }

            let maxChunk = 16_384
            var offset = 0
            while offset < count {
                let chunk = min(maxChunk, count - offset)
                let (pcmBufOpt, bufStatus) = LyricsVideoExporter.makeInterleavedStereoSampleBuffer(
                    interleaved: interleavedBuf,
                    frameOffset: offset,
                    count: chunk,
                    pts: CMTime(value: writtenSamples, timescale: timescale),
                    format: formatDesc
                )
                guard bufStatus == noErr, let pcmBuf = pcmBufOpt else {
                    throw LyricsVideoExportError.writerSetupFailed(
                        "Không tạo được bộ đệm PCM tạm (mã \(LyricsVideoExporter.formatOSStatus(bufStatus)))."
                    )
                }
                while !audioInput.isReadyForMoreMediaData {
                    if Task.isCancelled {
                        throw LyricsVideoExportError.cancelled
                    }
                    if writer.status == .failed || writer.status == .cancelled {
                        let msg = writer.error.map {
                            LyricsVideoExporter.formatAVError($0, stage: "Lỗi ghi tệp âm thanh tạm", extHint: "m4a")
                        } ?? "Bộ mã hoá AAC tạm dừng đột ngột."
                        throw LyricsVideoExportError.writerSetupFailed(msg)
                    }
                    try await Task.sleep(nanoseconds: 2_000_000)
                }
                guard audioInput.append(pcmBuf) else {
                    let msg = writer.error.map {
                        LyricsVideoExporter.formatAVError($0, stage: "Không ghi được mẫu PCM tạm", extHint: "m4a")
                    } ?? "AVAssetWriterInput.append thất bại cho tệp âm thanh tạm (trạng thái \(writer.status.rawValue))."
                    throw LyricsVideoExportError.writerSetupFailed(msg)
                }
                writtenSamples += Int64(chunk)
                offset += chunk
            }
            onProgress(min(1.0, Double(writtenSamples) / Double(totalSamples)))
        }

        func finish() async throws -> [Double] {
            guard !isFinished else { return [] }
            isFinished = true
            if writer.status == .writing {
                audioInput.markAsFinished()
                let writerRef = writer
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    writerRef.finishWriting { cont.resume() }
                }
            }
            guard writer.status == .completed else {
                let msg = writer.error.map {
                    LyricsVideoExporter.formatAVError($0, stage: "Lỗi mã hoá AAC tạm", extHint: "m4a")
                } ?? "Lỗi mã hoá AAC (trạng thái \(writer.status.rawValue))."
                throw LyricsVideoExportError.writerSetupFailed(msg)
            }
            guard needsEnergy else { return [] }
            return (0..<totalFrames).map { i in
                guard energyCnt[i] > 0 else { return 0.2 }
                return min(1.0, sqrt(energySum[i] / Double(energyCnt[i])) * 3.2)
            }
        }

        func cancel() {
            guard !isFinished else { return }
            isFinished = true
            if writer.status == .writing {
                writer.cancelWriting()
            }
            try? FileManager.default.removeItem(at: outputURL)
        }
    }

    private static func stageSampleBuffer(
        _ sb: CMSampleBuffer,
        expectedSampleRate: Double,
        rawABL: inout UnsafeMutableRawPointer,
        ablCapacity: inout Int,
        sink: ProcessedAudioSink
    ) -> SampleBufferStageResult {
        let n = CMSampleBufferGetNumSamples(sb)
        guard n > 0 else { return .empty }

        var isNonInterleaved = false
        var channels = 2
        if let fmt = CMSampleBufferGetFormatDescription(sb),
           let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fmt) {
            let inASBD = asbdPtr.pointee
            if inASBD.mSampleRate > 0, abs(inASBD.mSampleRate - expectedSampleRate) > 1.0 {
                return .sampleRateMismatch(inASBD.mSampleRate)
            }
            let isFloat = (inASBD.mFormatFlags & kAudioFormatFlagIsFloat) != 0
            guard isFloat, inASBD.mBitsPerChannel == 32 || inASBD.mBitsPerChannel == 0 else {
                return .unsupportedPCMFormat(inASBD)
            }
            isNonInterleaved = (inASBD.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
            channels = max(1, Int(inASBD.mChannelsPerFrame))
        }

        var ablSizeNeeded = 0
        let probeStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb,
            bufferListSizeNeededOut: &ablSizeNeeded,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: nil
        )
        if probeStatus != noErr && ablSizeNeeded == 0 {
            return .statusError(probeStatus)
        }
        if ablSizeNeeded > ablCapacity {
            rawABL.deallocate()
            ablCapacity = ablSizeNeeded
            rawABL = UnsafeMutableRawPointer.allocate(byteCount: ablCapacity, alignment: MemoryLayout<AudioBufferList>.alignment)
        }
        var blockBuf: CMBlockBuffer?
        let ablPtr = rawABL.bindMemory(to: AudioBufferList.self, capacity: 1)
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: ablCapacity,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuf
        )
        guard status == noErr else { return .statusError(status) }

        return withExtendedLifetime(blockBuf) {
            let abl = UnsafeMutableAudioBufferListPointer(ablPtr)
            if isNonInterleaved {
                guard abl.count >= 1, let lSrc = abl[0].mData?.assumingMemoryBound(to: Float.self) else {
                    return .empty
                }
                let rSrc = (abl.count >= 2 ? abl[1].mData?.assumingMemoryBound(to: Float.self) : nil) ?? lSrc
                let validL = Int(abl[0].mDataByteSize) / MemoryLayout<Float>.size
                let validR = (abl.count >= 2) ? (Int(abl[1].mDataByteSize) / MemoryLayout<Float>.size) : validL
                let validN = min(n, min(validL, validR))
                guard validN > 0 else { return .empty }
                let taken = sink.stagePlanar(left: lSrc, right: rSrc, count: validN)
                return .staged(count: taken, isMono: channels == 1 || abl.count == 1)
            } else {
                guard abl.count >= 1, let base = abl[0].mData?.assumingMemoryBound(to: Float.self) else {
                    return .empty
                }
                let ch = max(1, Int(abl[0].mNumberChannels) > 0 ? Int(abl[0].mNumberChannels) : channels)
                let validN = min(n, Int(abl[0].mDataByteSize) / (ch * MemoryLayout<Float>.size))
                guard validN > 0 else { return .empty }
                let taken = sink.stageInterleaved(samples: base, count: validN, channels: ch)
                return .staged(count: taken, isMono: ch == 1)
            }
        }
    }

    private static func drainAssetReader(
        reader: AVAssetReader,
        output: AVAssetReaderOutput,
        expectedSampleRate: Double,
        sink: ProcessedAudioSink,
        onProgress: @Sendable (Double) -> Void
    ) async throws -> (lastStatus: OSStatus, readerError: Error?) {
        defer {
            if reader.status == .reading {
                reader.cancelReading()
            }
        }
        var ablCapacity = MemoryLayout<AudioBufferList>.size + MemoryLayout<AudioBuffer>.size * 2
        var rawABL = UnsafeMutableRawPointer.allocate(byteCount: ablCapacity, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawABL.deallocate() }
        var lastCMSampleStatus: OSStatus = noErr

        while !sink.isDone, let sb = output.copyNextSampleBuffer() {
            if Task.isCancelled { throw LyricsVideoExportError.cancelled }
            let staged = stageSampleBuffer(
                sb,
                expectedSampleRate: expectedSampleRate,
                rawABL: &rawABL,
                ablCapacity: &ablCapacity,
                sink: sink
            )
            switch staged {
            case .staged(let count, let isMono):
                if count > 0 {
                    try await sink.flushStaged(count: count, isMono: isMono, onProgress: onProgress)
                }
            case .empty:
                break
            case .statusError(let st):
                lastCMSampleStatus = st
            case .sampleRateMismatch(let actualRate):
                throw LyricsVideoExportError.audioUnreadable(
                    "Tần số mẫu giải mã không khớp (\(Int(actualRate))Hz ≠ \(Int(expectedSampleRate))Hz)."
                )
            case .unsupportedPCMFormat(let asbd):
                throw LyricsVideoExportError.audioUnreadable(
                    "Định dạng PCM giải mã không hỗ trợ (\(asbd.mBitsPerChannel)-bit, flags=\(asbd.mFormatFlags))."
                )
            }
        }
        let readerErr: Error? = (reader.status == .failed)
            ? (reader.error ?? NSError(domain: AVFoundationErrorDomain, code: AVError.unknown.rawValue, userInfo: [NSLocalizedDescriptionKey: "AVAssetReader failed"]))
            : nil
        return (lastCMSampleStatus, readerErr)
    }

    private static func decodeWithAVAudioFile(
        url: URL,
        outputSampleRate: Double,
        sink: ProcessedAudioSink,
        onProgress: @Sendable (Double) -> Void
    ) async throws {
        let audioFile = try AVAudioFile(forReading: url)
        let inFormat = audioFile.processingFormat
        let inRate = inFormat.sampleRate
        let inChannels = Int(inFormat.channelCount)
        guard inRate > 0, inChannels > 0 else {
            throw LyricsVideoExportError.audioUnreadable("AVAudioFile không có định dạng PCM hợp lệ.")
        }

        let chunkCap: AVAudioFrameCount = 8192
        let needsResample = abs(inRate - outputSampleRate) >= 1.0
        if !needsResample && !inFormat.isInterleaved && inFormat.commonFormat == .pcmFormatFloat32 {
            guard let inBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: chunkCap) else {
                throw LyricsVideoExportError.audioUnreadable("Không cấp phát được bộ đệm AVAudioPCMBuffer.")
            }
            while !sink.isDone {
                if Task.isCancelled { throw LyricsVideoExportError.cancelled }
                inBuf.frameLength = 0
                do {
                    try audioFile.read(into: inBuf, frameCount: chunkCap)
                } catch {
                    if sink.writtenSamples > 0 { break }
                    throw error
                }
                let n = Int(inBuf.frameLength)
                guard n > 0, let ch = inBuf.floatChannelData else { break }
                let lPtr = ch[0]
                let rPtr = inChannels >= 2 ? ch[1] : lPtr
                let take = withExtendedLifetime(inBuf) {
                    sink.stagePlanar(left: lPtr, right: rPtr, count: n)
                }
                if take > 0 {
                    try await sink.flushStaged(count: take, isMono: inChannels == 1, onProgress: onProgress)
                }
            }
            return
        }

        guard let outFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: outputSampleRate,
            channels: 2,
            interleaved: true
        ), let converter = AVAudioConverter(from: inFormat, to: outFormat) else {
            throw LyricsVideoExportError.audioUnreadable(
                "Không khởi tạo được AVAudioConverter (\(Int(inRate))Hz → \(Int(outputSampleRate))Hz)."
            )
        }
        if inChannels == 1 {
            converter.channelMap = [NSNumber(value: 0), NSNumber(value: 0)]
        } else if inChannels > 2 && inFormat.channelLayout == nil {
            converter.channelMap = [NSNumber(value: 0), NSNumber(value: 1)]
        }

        guard let inBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: chunkCap),
              let outBuf = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: chunkCap) else {
            throw LyricsVideoExportError.audioUnreadable("Không cấp phát được bộ đệm chuyển đổi AVAudioConverter.")
        }

        var reachedEOF = false
        var readError: Error? = nil
        var consecutiveEmpty = 0

        while !sink.isDone {
            if Task.isCancelled { throw LyricsVideoExportError.cancelled }
            outBuf.frameLength = chunkCap
            var convError: NSError? = nil
            let status = converter.convert(to: outBuf, error: &convError) { inNumPackets, outStatus in
                if reachedEOF {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                let toRead = min(chunkCap, max(AVAudioFrameCount(1), inNumPackets))
                inBuf.frameLength = 0
                do {
                    try audioFile.read(into: inBuf, frameCount: toRead)
                } catch {
                    readError = error
                    reachedEOF = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
                if inBuf.frameLength == 0 {
                    reachedEOF = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
                outStatus.pointee = .haveData
                return inBuf
            }

            let outFrames = (status != .error) ? Int(outBuf.frameLength) : 0
            if outFrames > 0, let ch = outBuf.floatChannelData {
                consecutiveEmpty = 0
                let take = withExtendedLifetime(outBuf) {
                    sink.stageInterleaved(samples: ch[0], count: outFrames, channels: 2)
                }
                if take > 0 {
                    try await sink.flushStaged(count: take, isMono: inChannels == 1, onProgress: onProgress)
                }
            } else {
                consecutiveEmpty += 1
            }

            if status == .error {
                if sink.writtenSamples > 0 { break }
                if let convError { throw convError }
                if let readError { throw readError }
                throw LyricsVideoExportError.audioUnreadable("AVAudioConverter trả về lỗi không xác định.")
            }
            if status == .endOfStream {
                if sink.writtenSamples == 0, let readError { throw readError }
                break
            }
            if reachedEOF && outFrames == 0 {
                if sink.writtenSamples == 0, let readError { throw readError }
                break
            }
            if consecutiveEmpty >= 4 {
                break
            }
        }
    }

    private static func renderProcessedAudioAndEnergy(
        asset: AVURLAsset,
        audioTrack: AVAssetTrack,
        trackStart: CMTime,
        start: Double,
        duration: Double,
        outputSampleRate: Double,
        totalFrames: Int,
        needsEnergy: Bool,
        project: LyricsVideoProject,
        outputURL: URL,
        onProgress: @Sendable (Double) -> Void
    ) async throws -> [Double] {
        let readSettings = makeStereoPCMReadSettings(sampleRate: outputSampleRate)
        let timescale = CMTimeScale(outputSampleRate)
        var tierErrors: [String] = []

        func runReaderTier(
            label: String,
            targetAsset: AVURLAsset,
            targetTrack: AVAssetTrack,
            targetTrackStart: CMTime,
            tierStart: Double,
            tierDuration: Double,
            useAudioMix: Bool
        ) async throws -> [Double]? {
            let base = (targetTrackStart.isNumeric && CMTimeCompare(targetTrackStart, .zero) > 0) ? targetTrackStart : .zero
            let hasOffset = tierStart > 0.001 || CMTimeCompare(base, .zero) > 0
            let useTimeRangeAttempts: [Bool] = (hasOffset || project.useTrim) ? [true, false] : [false]

            for useTimeRange in useTimeRangeAttempts {
                if Task.isCancelled { throw LyricsVideoExportError.cancelled }
                let skipFrames = useTimeRange ? Int64(0) : max(0, Int64(round(tierStart * outputSampleRate)))
                let capFrames = max(1, Int64(ceil(tierDuration * outputSampleRate)))
                let sink = try ProcessedAudioSink(
                    sampleRate: outputSampleRate,
                    duration: tierDuration,
                    totalFrames: totalFrames,
                    needsEnergy: needsEnergy,
                    project: project,
                    outputURL: outputURL,
                    skipFrames: skipFrames,
                    maxOutputFrames: capFrames
                )
                var succeeded = false
                defer { if !succeeded { sink.cancel() } }

                let reader: AVAssetReader
                do {
                    reader = try AVAssetReader(asset: targetAsset)
                } catch {
                    tierErrors.append("\(label): \(formatAVError(error, stage: "mở reader", extHint: targetAsset.url.pathExtension))")
                    return nil
                }
                if useTimeRange {
                    let rangeStart = CMTimeAdd(base, CMTime(seconds: tierStart, preferredTimescale: timescale))
                    let rangeDur = CMTime(seconds: tierDuration, preferredTimescale: timescale)
                    reader.timeRange = CMTimeRange(start: rangeStart, duration: rangeDur)
                }
                let output: AVAssetReaderOutput = useAudioMix
                    ? AVAssetReaderAudioMixOutput(audioTracks: [targetTrack], audioSettings: readSettings)
                    : AVAssetReaderTrackOutput(track: targetTrack, outputSettings: readSettings)
                output.alwaysCopiesSampleData = false
                guard reader.canAdd(output) else {
                    reader.cancelReading()
                    tierErrors.append("\(label): không gắn được đầu ra PCM.")
                    return nil
                }
                reader.add(output)
                let attemptTag = useTimeRange ? label : "\(label)-full"
                guard reader.startReading() else {
                    let rErr = reader.error
                    reader.cancelReading()
                    let msg = rErr.map { formatAVError($0, stage: "startReading", extHint: targetAsset.url.pathExtension) }
                        ?? "startReading thất bại"
                    tierErrors.append("\(attemptTag): \(msg)")
                    continue
                }

                do {
                    let result = try await drainAssetReader(
                        reader: reader,
                        output: output,
                        expectedSampleRate: outputSampleRate,
                        sink: sink,
                        onProgress: onProgress
                    )
                    if sink.writtenSamples > 0, (result.readerError == nil || sink.isDone) {
                        let envelope = try await sink.finish()
                        succeeded = true
                        return envelope
                    }
                    if let rErr = result.readerError {
                        tierErrors.append("\(attemptTag): \(formatAVError(rErr, stage: "đọc", extHint: targetAsset.url.pathExtension))")
                    } else if result.lastStatus != noErr {
                        tierErrors.append("\(attemptTag): CMSampleBuffer mã \(formatOSStatus(result.lastStatus))")
                    } else {
                        tierErrors.append("\(attemptTag): 0 mẫu PCM")
                    }
                } catch let err as LyricsVideoExportError {
                    if case .cancelled = err { throw err }
                    if case .writerSetupFailed = err { throw err }
                    tierErrors.append("\(attemptTag): \(err.localizedDescription)")
                    if !useTimeRange || !hasOffset { return nil }
                }
            }
            return nil
        }

        func runAVAudioFileTier(
            label: String,
            fileURL: URL,
            tierStart: Double,
            tierDuration: Double
        ) async throws -> [Double]? {
            if Task.isCancelled { throw LyricsVideoExportError.cancelled }
            let skipFrames = max(0, Int64(round(tierStart * outputSampleRate)))
            let capFrames = max(1, Int64(ceil(tierDuration * outputSampleRate)))
            let sink = try ProcessedAudioSink(
                sampleRate: outputSampleRate,
                duration: tierDuration,
                totalFrames: totalFrames,
                needsEnergy: needsEnergy,
                project: project,
                outputURL: outputURL,
                skipFrames: skipFrames,
                maxOutputFrames: capFrames
            )
            var succeeded = false
            defer { if !succeeded { sink.cancel() } }

            do {
                try await decodeWithAVAudioFile(
                    url: fileURL,
                    outputSampleRate: outputSampleRate,
                    sink: sink,
                    onProgress: onProgress
                )
                guard sink.writtenSamples > 0 else {
                    tierErrors.append("\(label): 0 mẫu PCM")
                    return nil
                }
                let envelope = try await sink.finish()
                succeeded = true
                return envelope
            } catch let err as LyricsVideoExportError {
                if case .cancelled = err { throw err }
                if case .writerSetupFailed = err { throw err }
                tierErrors.append("\(label): \(err.localizedDescription)")
                return nil
            } catch {
                tierErrors.append("\(label): \(formatAVError(error, stage: "AVAudioFile", extHint: fileURL.pathExtension))")
                return nil
            }
        }

        // Tier 1: AVAssetReaderTrackOutput (interleaved stereo Float32 + stereo layout + trackStart offset)
        if let env = try await runReaderTier(
            label: "T1",
            targetAsset: asset,
            targetTrack: audioTrack,
            targetTrackStart: trackStart,
            tierStart: start,
            tierDuration: duration,
            useAudioMix: false
        ) {
            return env
        }

        // Tier 2: AVAssetReaderAudioMixOutput (same interleaved stereo Float32 settings)
        if let env = try await runReaderTier(
            label: "T2",
            targetAsset: asset,
            targetTrack: audioTrack,
            targetTrackStart: trackStart,
            tierStart: start,
            tierDuration: duration,
            useAudioMix: true
        ) {
            return env
        }

        // Tier 3: AVAudioFile + AVAudioConverter (handles VBR MP3, FLAC, ALAC, WAV, AIFF, CAF cleanly)
        if let env = try await runAVAudioFileTier(
            label: "T3",
            fileURL: asset.url,
            tierStart: start,
            tierDuration: duration
        ) {
            return env
        }

        // Tier 4: AVAssetExportSession AppleM4A transcode -> decode via Tier 1 / Tier 3
        let transcodeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_lvs_t4_\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: transcodeURL) }
        let trimAttempts: [Bool] = (project.useTrim || start > 0.001) ? [true, false] : [false]
        let baseStart = (trackStart.isNumeric && CMTimeCompare(trackStart, .zero) > 0) ? trackStart : .zero

        for applyTrim in trimAttempts {
            if Task.isCancelled { throw LyricsVideoExportError.cancelled }
            try? FileManager.default.removeItem(at: transcodeURL)
            guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                tierErrors.append("T4: không tạo được AVAssetExportSession AppleM4A")
                break
            }
            if applyTrim {
                exporter.timeRange = CMTimeRange(
                    start: CMTimeAdd(baseStart, CMTime(seconds: start, preferredTimescale: timescale)),
                    duration: CMTime(seconds: duration, preferredTimescale: timescale)
                )
            }
            do {
                try await exporter.compatExport(to: transcodeURL, as: .m4a)
            } catch {
                if Task.isCancelled { throw LyricsVideoExportError.cancelled }
                tierErrors.append("T4\(applyTrim ? "-trim" : ""): \(formatAVError(error, stage: "AppleM4A", extHint: asset.url.pathExtension))")
                continue
            }
            let t4Asset = AVURLAsset(url: transcodeURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let t4Start = applyTrim ? 0.0 : start
            if let t4Track = (try? await t4Asset.loadTracks(withMediaType: .audio))?.first {
                let t4TrackStart = (try? await t4Track.load(.timeRange).start) ?? .zero
                if let env = try await runReaderTier(
                    label: "T4-T1",
                    targetAsset: t4Asset,
                    targetTrack: t4Track,
                    targetTrackStart: t4TrackStart,
                    tierStart: t4Start,
                    tierDuration: duration,
                    useAudioMix: false
                ) {
                    return env
                }
            }
            if let env = try await runAVAudioFileTier(
                label: "T4-T3",
                fileURL: transcodeURL,
                tierStart: t4Start,
                tierDuration: duration
            ) {
                return env
            }
        }

        try? FileManager.default.removeItem(at: outputURL)
        let detail = tierErrors.isEmpty
            ? "Không giải mã được mẫu âm thanh nào từ tệp nhạc."
            : tierErrors.suffix(4).joined(separator: " | ")
        throw LyricsVideoExportError.audioUnreadable(detail)
    }

    private static func makeInterleavedStereoSampleBuffer(
        interleaved: [Float],
        frameOffset: Int,
        count: Int,
        pts: CMTime,
        format: CMAudioFormatDescription
    ) -> (buffer: CMSampleBuffer?, status: OSStatus) {
        guard count > 0, frameOffset >= 0, (frameOffset + count) * 2 <= interleaved.count else {
            return (nil, -50)
        }
        let totalBytes = count * 2 * MemoryLayout<Float>.size
        var blockOpt: CMBlockBuffer?
        let allocStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: nil,
            memoryBlock: nil,
            blockLength: totalBytes,
            blockAllocator: nil,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: totalBytes,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockOpt
        )
        guard allocStatus == kCMBlockBufferNoErr, let block = blockOpt else {
            return (nil, allocStatus)
        }
        let byteOffset = frameOffset * 2 * MemoryLayout<Float>.size
        let copyStatus = interleaved.withUnsafeBytes { buf -> OSStatus in
            guard let base = buf.baseAddress else { return -50 }
            return CMBlockBufferReplaceDataBytes(
                with: base.advanced(by: byteOffset),
                blockBuffer: block,
                offsetIntoDestination: 0,
                dataLength: totalBytes
            )
        }
        guard copyStatus == kCMBlockBufferNoErr else {
            return (nil, copyStatus)
        }
        var sampleOpt: CMSampleBuffer?
        let sampleStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil,
            dataBuffer: block,
            formatDescription: format,
            sampleCount: count,
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sampleOpt
        )
        return (sampleStatus == noErr ? sampleOpt : nil, sampleStatus)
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

    static func saveThumbnailToPhotos(_ image: UIImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw LyricsVideoExportError.photoLibraryDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }
}

// MARK: - Parallel Export Pipeline Synchronization Helpers

private struct UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

private final class MuxChannelState: @unchecked Sendable {
    var videoFinished = false
    var audioFinished = false
    var lastAppendedBuffer: CVPixelBuffer? = nil
}

private final class ExportProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var lastReport: CFTimeInterval = 0

    func report(progress: Double, status: String, force: Bool, handler: @Sendable (Double, String) -> Void) {
        let now = CACurrentMediaTime()
        lock.lock()
        let shouldSend = force || (now - lastReport >= 0.12)
        if shouldSend { lastReport = now }
        lock.unlock()
        if shouldSend { handler(progress, status) }
    }
}

private enum ReadyExportFrame {
    case buffer(CVPixelBuffer)
    case reusePrevious
}

private enum NextFrameAction {
    case frame(Int, ReadyExportFrame)
    case done
    case stopped
}

private final class ExportPipelineState: @unchecked Sendable {
    private let condition = NSCondition()
    private let totalFrames: Int
    private let maxInFlight: Int
    private var inFlightCount: Int = 0
    private var readyBuffers: [Int: ReadyExportFrame] = [:]
    private var nextWriteFrame: Int = 0
    private var failedError: Error? = nil
    private var cancelled: Bool = false
    private var onStop: (@Sendable () -> Void)? = nil

    init(totalFrames: Int, maxInFlight: Int) {
        self.totalFrames = totalFrames
        self.maxInFlight = max(1, maxInFlight)
    }

    func setOnStop(_ handler: @escaping @Sendable () -> Void) {
        condition.lock()
        let alreadyStopped = cancelled || failedError != nil
        if !alreadyStopped { onStop = handler }
        condition.unlock()
        if alreadyStopped { handler() }
    }

    var isStopped: Bool {
        condition.lock()
        let v = cancelled || failedError != nil
        condition.unlock()
        return v
    }

    var stopError: Error? {
        condition.lock()
        let e = failedError ?? (cancelled ? LyricsVideoExportError.cancelled : nil)
        condition.unlock()
        return e
    }

    func acquireSlot() -> Bool {
        condition.lock()
        defer { condition.unlock() }
        while inFlightCount >= maxInFlight && !cancelled && failedError == nil {
            condition.wait()
        }
        guard !cancelled && failedError == nil else { return false }
        inFlightCount += 1
        return true
    }

    func submitBuffer(_ pb: CVPixelBuffer, for index: Int) {
        condition.lock()
        if cancelled || failedError != nil {
            inFlightCount = max(0, inFlightCount - 1)
        } else {
            readyBuffers[index] = .buffer(pb)
        }
        condition.broadcast()
        condition.unlock()
    }

    func submitReuse(for index: Int) {
        condition.lock()
        if !cancelled && failedError == nil {
            readyBuffers[index] = .reusePrevious
        }
        condition.broadcast()
        condition.unlock()
    }

    func waitForNextFrameOrStop() -> NextFrameAction {
        condition.lock()
        defer { condition.unlock() }
        while !cancelled && failedError == nil && nextWriteFrame < totalFrames && readyBuffers[nextWriteFrame] == nil {
            condition.wait()
        }
        if cancelled || failedError != nil { return .stopped }
        if nextWriteFrame >= totalFrames { return .done }
        guard let item = readyBuffers.removeValue(forKey: nextWriteFrame) else { return .stopped }
        let idx = nextWriteFrame
        nextWriteFrame += 1
        if case .buffer = item {
            inFlightCount = max(0, inFlightCount - 1)
        }
        condition.broadcast()
        return .frame(idx, item)
    }

    func abort(_ error: Error) {
        condition.lock()
        if failedError == nil { failedError = error }
        readyBuffers.removeAll()
        inFlightCount = 0
        let cb = onStop
        onStop = nil
        condition.broadcast()
        condition.unlock()
        cb?()
    }

    func cancel() {
        condition.lock()
        cancelled = true
        readyBuffers.removeAll()
        inFlightCount = 0
        let cb = onStop
        onStop = nil
        condition.broadcast()
        condition.unlock()
        cb?()
    }
}

// MARK: - Sequential Looping Video Background Frame Sampler (AVAssetReader)

private final class ClipVideoFrameSampler {
    private let asset: AVURLAsset
    private let videoTrack: AVAssetTrack?
    private let orientation: CGImagePropertyOrientation
    private let naturalDuration: Double
    private let blurRadius: Double
    private let targetSize: CGSize
    private let fps: Double
    private let frameStep: Double

    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    private var readerFailed = false
    private var lastPTS: Double = -1
    private var lastKey: Int = -1
    private var lastImage: CGImage?
    private lazy var fallbackGenerator: AVAssetImageGenerator = {
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = targetSize
        g.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
        g.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)
        return g
    }()

    static func make(
        url: URL,
        naturalDuration: Double,
        blurRadius: Double,
        targetSize: CGSize,
        fps: Int32
    ) async -> ClipVideoFrameSampler {
        let asset = AVURLAsset(url: url)
        let track = (try? await asset.loadTracks(withMediaType: .video))?.first
        let transform = (try? await track?.load(.preferredTransform)) ?? .identity
        return ClipVideoFrameSampler(
            asset: asset,
            videoTrack: track,
            orientation: orientation(for: transform),
            naturalDuration: naturalDuration,
            blurRadius: blurRadius,
            targetSize: targetSize,
            fps: fps
        )
    }

    private init(
        asset: AVURLAsset,
        videoTrack: AVAssetTrack?,
        orientation: CGImagePropertyOrientation,
        naturalDuration: Double,
        blurRadius: Double,
        targetSize: CGSize,
        fps: Int32
    ) {
        self.asset = asset
        self.videoTrack = videoTrack
        self.orientation = orientation
        self.naturalDuration = max(0.5, naturalDuration)
        self.blurRadius = blurRadius
        self.targetSize = targetSize
        let safeFPS = Double(max(1, fps))
        self.fps = safeFPS
        self.frameStep = 1.0 / safeFPS
    }

    func invalidate() {
        reader?.cancelReading()
        reader = nil
        output = nil
        lastImage = nil
    }

    func frame(at localTime: Double) -> CGImage? {
        let wrapped = localTime.truncatingRemainder(dividingBy: naturalDuration)
        let t = wrapped < 0 ? wrapped + naturalDuration : wrapped
        let key = Int(round(t * fps))
        if key == lastKey, let lastImage { return lastImage }

        if !readerFailed, videoTrack != nil {
            if reader == nil || t < lastPTS - 0.001 {
                resetReader(from: t)
            }
            if !readerFailed, let out = output {
                var picked: CGImage? = nil
                while let sb = out.copyNextSampleBuffer() {
                    let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                    if pts.isFinite {
                        lastPTS = pts
                        if pts + frameStep * 0.5 < t { continue }
                    }
                    picked = autoreleasepool { renderSampleBuffer(sb) }
                    break
                }
                if let picked {
                    lastKey = key
                    lastImage = picked
                    return picked
                }
                if let lastImage, reader?.status == .completed {
                    lastKey = key
                    return lastImage
                }
            }
        }

        // Graceful fallback if AVAssetReader could not decode this asset
        let cm = CMTime(seconds: t, preferredTimescale: 600)
        guard let raw = try? fallbackGenerator.copyCGImage(at: cm, actualTime: nil) else {
            return lastImage
        }
        let processed = blurRadius > 0.5
            ? LyricsVideoFrameRenderer.makeBlurredImage(raw, radius: blurRadius, targetSize: targetSize) ?? raw
            : raw
        lastKey = key
        lastImage = processed
        return processed
    }

    private func resetReader(from startSeconds: Double) {
        reader?.cancelReading()
        reader = nil
        output = nil
        guard let track = videoTrack else {
            readerFailed = true
            return
        }
        do {
            let r = try AVAssetReader(asset: asset)
            let startCM = CMTime(seconds: max(0, startSeconds), preferredTimescale: 600)
            r.timeRange = CMTimeRange(start: startCM, duration: .positiveInfinity)
            let settings: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            let o = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            o.alwaysCopiesSampleData = false
            guard r.canAdd(o) else {
                readerFailed = true
                return
            }
            r.add(o)
            guard r.startReading() else {
                readerFailed = true
                return
            }
            reader = r
            output = o
            lastPTS = startSeconds - frameStep
        } catch {
            readerFailed = true
        }
    }

    private func renderSampleBuffer(_ sb: CMSampleBuffer) -> CGImage? {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return nil }
        var ci = CIImage(cvPixelBuffer: pb)
        if orientation != .up {
            ci = ci.oriented(orientation)
        }
        let ext = ci.extent
        guard ext.width > 0, ext.height > 0 else { return nil }
        let fitScale = min(1.0, max(targetSize.width / ext.width, targetSize.height / ext.height))
        if blurRadius > 0.5 {
            let s = max(0.125, fitScale * 0.5)
            let down = ci.transformed(by: CGAffineTransform(scaleX: s, y: s))
            if let filter = CIFilter(name: "CIGaussianBlur") {
                filter.setValue(down.clampedToExtent(), forKey: kCIInputImageKey)
                filter.setValue(blurRadius * Double(s) * 1.4, forKey: kCIInputRadiusKey)
                if let out = filter.outputImage?.cropped(to: down.extent) {
                    return LyricsVideoRenderCache.sharedCIContext.createCGImage(out, from: down.extent)
                }
            }
            return LyricsVideoRenderCache.sharedCIContext.createCGImage(down, from: down.extent)
        }
        if fitScale < 0.99 {
            let down = ci.transformed(by: CGAffineTransform(scaleX: fitScale, y: fitScale))
            return LyricsVideoRenderCache.sharedCIContext.createCGImage(down, from: down.extent)
        }
        return LyricsVideoRenderCache.sharedCIContext.createCGImage(ci, from: ext)
    }

    private static func orientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        if abs(t.a) < 0.1 && t.b > 0.5 && t.c < -0.5 && abs(t.d) < 0.1 { return .right }
        if abs(t.a) < 0.1 && t.b < -0.5 && t.c > 0.5 && abs(t.d) < 0.1 { return .left }
        if t.a < -0.5 && abs(t.b) < 0.1 && abs(t.c) < 0.1 && t.d < -0.5 { return .down }
        if t.a > 0.5 && abs(t.b) < 0.1 && abs(t.c) < 0.1 && t.d < -0.5 { return .downMirrored }
        if t.a < -0.5 && abs(t.b) < 0.1 && abs(t.c) < 0.1 && t.d > 0.5 { return .upMirrored }
        return .up
    }
}
