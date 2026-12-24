import Foundation
import SwiftUI

// MARK: - Expanded Lyrics Video Studio Enums (v5.60)

enum LyricsVideoClipTransition: String, CaseIterable, Identifiable, Codable, Sendable {
    case dissolve
    case hardCut
    case whiteFlash
    case lightLeak
    case zoomBurst
    case whipPan
    case starWipe

    var id: String { rawValue }
    var title: String {
        switch self {
        case .dissolve: return "Hoà tan"
        case .hardCut: return "Cắt gắt"
        case .whiteFlash: return "Chớp trắng"
        case .lightLeak: return "Loé sáng"
        case .zoomBurst: return "Zoom giật"
        case .whipPan: return "Lia nhanh"
        case .starWipe: return "Xoáy sao"
        }
    }
}

enum LyricsVideoColorGrade: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case bw
    case burgundyDuotone
    case tealOrange
    case darkCyanNoir
    case duskViolet
    case roseTint
    case vhsFaded

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Gốc"
        case .bw: return "Đen trắng"
        case .burgundyDuotone: return "Đỏ rượu"
        case .tealOrange: return "Teal-Cam"
        case .darkCyanNoir: return "Cyan tối"
        case .duskViolet: return "Tím hoàng hôn"
        case .roseTint: return "Hồng phim"
        case .vhsFaded: return "VHS cổ"
        }
    }
    var swatchHex: String {
        switch self {
        case .none: return "#64748B"
        case .bw: return "#D4D4D8"
        case .burgundyDuotone: return "#6B122A"
        case .tealOrange: return "#0E7490"
        case .darkCyanNoir: return "#0B3B49"
        case .duskViolet: return "#6D28D9"
        case .roseTint: return "#BE185D"
        case .vhsFaded: return "#4C1D95"
        }
    }
}

enum LyricsVideoFrameMask: String, CaseIterable, Identifiable, Codable, Sendable {
    case full
    case inset16x9Blur
    case circle
    case waterReflection
    case crtBezel
    case goldBorder
    case mirrorTile3x3

    var id: String { rawValue }
    var title: String {
        switch self {
        case .full: return "Toàn màn"
        case .inset16x9Blur: return "Khung 16:9"
        case .circle: return "Vòng tròn"
        case .waterReflection: return "Mặt nước"
        case .crtBezel: return "TV CRT"
        case .goldBorder: return "Viền vàng"
        case .mirrorTile3x3: return "Gương 3×3"
        }
    }
}

enum LyricsVideoBicolorStrobe: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case perPhrase
    case perBeat

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Tắt"
        case .perPhrase: return "Theo câu"
        case .perBeat: return "Theo nhịp"
        }
    }
}

enum LyricsVideoTextFillMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case solid
    case hollowOutline
    case hollowToSolidKaraoke
    case invertedHighlightBlock
    case videoInText
    case slicedBand
    case echoCopy
    case linearGradient
    case verticalGradient
    case metallicGold
    case chromeSilver
    case rainbowGradient
    case neonTube
    case extrude3D
    case doubleOutline
    case glitchRGB
    case retroShadow
    case stickerCutout
    case halftone

    var id: String { rawValue }
    var title: String {
        switch self {
        case .solid: return "Đặc"
        case .hollowOutline: return "Rỗng viền"
        case .hollowToSolidKaraoke: return "Viền→Đặc"
        case .invertedHighlightBlock: return "Ô đảo màu"
        case .videoInText: return "Ảnh trong chữ"
        case .slicedBand: return "Cắt dải màu"
        case .echoCopy: return "Nhân đôi bóng"
        case .linearGradient: return "Gradient chéo"
        case .verticalGradient: return "Gradient dọc"
        case .metallicGold: return "Vàng kim"
        case .chromeSilver: return "Bạc chrome"
        case .rainbowGradient: return "Cầu vồng"
        case .neonTube: return "Ống neon"
        case .extrude3D: return "Khối 3D"
        case .doubleOutline: return "Viền kép"
        case .glitchRGB: return "Glitch RGB"
        case .retroShadow: return "Bóng cứng"
        case .stickerCutout: return "Sticker viền"
        case .halftone: return "Chấm bi"
        }
    }
}

enum LyricsVideoTrackCardStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case vinyl
    case cdDisc
    case coverSquare
    case polaroid
    case iphoneNowPlaying
    case cassette
    case ipodClassic
    case compactCorner
    case spotifyCard
    case blurredUIBackdrop
    case ccPill

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Ẩn"
        case .vinyl: return "Đĩa than"
        case .cdDisc: return "Đĩa CD"
        case .coverSquare: return "Hình bìa"
        case .polaroid: return "Polaroid"
        case .iphoneNowPlaying: return "iPhone UI"
        case .cassette: return "Cassette"
        case .ipodClassic: return "iPod"
        case .compactCorner: return "Góc gọn"
        case .spotifyCard: return "Spotify"
        case .blurredUIBackdrop: return "UI mờ nền"
        case .ccPill: return "Nhãn CC"
        }
    }
    var symbol: String {
        switch self {
        case .none: return "eye.slash"
        case .vinyl: return "opticaldisc.fill"
        case .cdDisc: return "opticaldisc"
        case .coverSquare: return "photo.fill"
        case .polaroid: return "photo.artframe"
        case .iphoneNowPlaying: return "iphone"
        case .cassette: return "recordingtape"
        case .ipodClassic: return "ipod"
        case .compactCorner: return "rectangle.leadinghalf.inset.filled"
        case .spotifyCard: return "music.note.list"
        case .blurredUIBackdrop: return "rectangle.on.rectangle.angled"
        case .ccPill: return "captions.bubble.fill"
        }
    }
}

enum LyricsVideoVisualizerStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case bars
    case mirroredBars
    case flatLine
    case sineWave
    case circleRadial
    case circleRing
    case dots
    case capsuleSpectrum
    case dualEdge
    case paperCut

    var id: String { rawValue }
    var title: String {
        switch self {
        case .bars: return "Cột thẳng"
        case .mirroredBars: return "Đối xứng"
        case .flatLine: return "Đường thẳng"
        case .sineWave: return "Sóng lượn"
        case .circleRadial: return "Tròn tia"
        case .circleRing: return "Vòng tròn"
        case .dots: return "Hạt chấm"
        case .capsuleSpectrum: return "Viên thuốc"
        case .dualEdge: return "2 viền"
        case .paperCut: return "Giấy cắt"
        }
    }
    var symbol: String {
        switch self {
        case .bars: return "chart.bar.fill"
        case .mirroredBars: return "waveform"
        case .flatLine: return "waveform.path.ecg"
        case .sineWave: return "water.waves"
        case .circleRadial: return "sun.max"
        case .circleRing: return "circle.dashed"
        case .dots: return "ellipsis"
        case .capsuleSpectrum: return "align.vertical.bottom.fill"
        case .dualEdge: return "arrow.left.and.right"
        case .paperCut: return "square.stack.3d.up.fill"
        }
    }
}

enum LyricsVideoCanvasTarget: String, CaseIterable, Identifiable, Sendable {
    case lyrics
    case playerWidget
    case visualizer
    case overlay

    var id: String { rawValue }
    var title: String {
        switch self {
        case .lyrics: return "Lời"
        case .playerWidget: return "Hình phát"
        case .visualizer: return "Sóng nhạc"
        case .overlay: return "Nhãn"
        }
    }
    var symbol: String {
        switch self {
        case .lyrics: return "textformat"
        case .playerWidget: return "opticaldisc"
        case .visualizer: return "waveform"
        case .overlay: return "tag.fill"
        }
    }
}

// MARK: - Text Labels, Floating Overlays, Exit Styles, Codec & 18 Text Effect Presets (v5.62)

enum LyricsVideoTextLabelShape: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case roundedPill
    case roundedBox
    case sharpCinema
    case speechBubble
    case tapeStrip
    case underlineBar
    case frostedGlass
    case neonFrame
    case brutalistOffset
    case highlighter
    case bracketFrame

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Không"
        case .roundedPill: return "Viên thuốc"
        case .roundedBox: return "Hộp bo"
        case .sharpCinema: return "Hộp vuông"
        case .speechBubble: return "Thoại"
        case .tapeStrip: return "Băng dính"
        case .underlineBar: return "Gạch chân"
        case .frostedGlass: return "Kính mờ"
        case .neonFrame: return "Khung neon"
        case .brutalistOffset: return "Bóng khối"
        case .highlighter: return "Dạ quang"
        case .bracketFrame: return "Khung ngoặc"
        }
    }
}

struct LyricsVideoTextLabelStyle: Codable, Hashable, Equatable, Sendable {
    var shape: LyricsVideoTextLabelShape = .none
    var fillColor: LyricsVideoRGBA = LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 1)
    var opacity: Double = 0.72
    var borderColor: LyricsVideoRGBA = LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.45)
    var borderWidth: Double = 0
    var cornerRadius: Double = 14
    var paddingX: Double = 18
    var paddingY: Double = 10
    var perWord: Bool = false
    var shadowEnabled: Bool = true
}

enum LyricsVideoBadgePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case pill
    case liveDot
    case tagSticker
    case nowPlaying
    case verified
    case vietsubStamp
    case dateStamp
    case ribbon
    case neonTag
    case glassChip
    case outlineBox
    case tape

    var id: String { rawValue }
    var title: String {
        switch self {
        case .pill: return "Viên thuốc"
        case .liveDot: return "Chấm REC"
        case .tagSticker: return "Thẻ giá"
        case .nowPlaying: return "Đang phát"
        case .verified: return "Tích xanh"
        case .vietsubStamp: return "Con dấu"
        case .dateStamp: return "Ngày VHS"
        case .ribbon: return "Ruy băng"
        case .neonTag: return "Thẻ neon"
        case .glassChip: return "Kính mờ"
        case .outlineBox: return "Viền mảnh"
        case .tape: return "Băng dính"
        }
    }
}

enum LyricsVideoOverlayAnimation: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case float
    case pulse
    case wobble
    case spin
    case beatPop

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Tĩnh"
        case .float: return "Lơ lửng"
        case .pulse: return "Nhịp thở"
        case .wobble: return "Lắc nhẹ"
        case .spin: return "Xoay tròn"
        case .beatPop: return "Nảy nhịp"
        }
    }
}

enum LyricsVideoStickerCategory: String, CaseIterable, Identifiable, Sendable {
    case popular
    case music
    case camera
    case aesthetic
    case doodle
    case tags

    var id: String { rawValue }
    var title: String {
        switch self {
        case .popular: return "Nổi bật"
        case .music: return "Âm nhạc"
        case .camera: return "Máy quay"
        case .aesthetic: return "Nhật ký"
        case .doodle: return "Trang trí"
        case .tags: return "Vietsub"
        }
    }
}

enum LyricsVideoStickerArt: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    // Music (6)
    case vinylDecal
    case cassetteMini
    case spotifyCode
    case miniPlayerBar
    case headphoneBadge
    case musicNotes
    // Camera / VHS / Film (6)
    case recTimecode
    case camcorderFrame
    case batteryHD
    case vhsDateStamp
    case filmStrip
    case barcodeLabel
    // Y2K / Scrapbook / Aesthetic (8)
    case washiTapeCream
    case washiTapeGrid
    case postageStamp
    case memoPaper
    case loadingBar
    case parentalAdvisory
    case heartEnvelope
    case polaroidTag
    // Doodle / Decorative (10)
    case sparkleCluster
    case shootingStar
    case doodleHeart
    case pixelHeart
    case butterfly
    case crescentMoon
    case fluffyCloud
    case ribbonBow
    case daisyFlower
    case handCrown
    // Vietsub / Mood Graphic Stamps (6)
    case vietsubOfficial
    case slowedReverb
    case spedUp
    case repeatOne
    case soundOn
    case moodHeart

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vinylDecal: return "Đĩa than"
        case .cassetteMini: return "Cassette"
        case .spotifyCode: return "Mã nhạc"
        case .miniPlayerBar: return "Thanh phát"
        case .headphoneBadge: return "Tai nghe"
        case .musicNotes: return "Nốt nhạc"
        case .recTimecode: return "REC"
        case .camcorderFrame: return "Khung quay"
        case .batteryHD: return "Pin HD"
        case .vhsDateStamp: return "Ngày film"
        case .filmStrip: return "Dải phim"
        case .barcodeLabel: return "Mã vạch"
        case .washiTapeCream: return "Băng keo kem"
        case .washiTapeGrid: return "Băng caro"
        case .postageStamp: return "Tem thư"
        case .memoPaper: return "Giấy note"
        case .loadingBar: return "Loading"
        case .parentalAdvisory: return "Advisory"
        case .heartEnvelope: return "Thư tim"
        case .polaroidTag: return "Kẹp ảnh"
        case .sparkleCluster: return "Lấp lánh"
        case .shootingStar: return "Sao băng"
        case .doodleHeart: return "Tim vẽ tay"
        case .pixelHeart: return "Tim pixel"
        case .butterfly: return "Bươm bướm"
        case .crescentMoon: return "Trăng sao"
        case .fluffyCloud: return "Đám mây"
        case .ribbonBow: return "Nơ ruy băng"
        case .daisyFlower: return "Hoa cúc"
        case .handCrown: return "Vương miện"
        case .vietsubOfficial: return "Vietsub"
        case .slowedReverb: return "Slowed"
        case .spedUp: return "Sped Up"
        case .repeatOne: return "Repeat"
        case .soundOn: return "Đeo tai nghe"
        case .moodHeart: return "100% Mood"
        }
    }

    var category: LyricsVideoStickerCategory {
        switch self {
        case .vinylDecal, .cassetteMini, .spotifyCode, .miniPlayerBar, .headphoneBadge, .musicNotes:
            return .music
        case .recTimecode, .camcorderFrame, .batteryHD, .vhsDateStamp, .filmStrip, .barcodeLabel:
            return .camera
        case .washiTapeCream, .washiTapeGrid, .postageStamp, .memoPaper, .loadingBar, .parentalAdvisory, .heartEnvelope, .polaroidTag:
            return .aesthetic
        case .sparkleCluster, .shootingStar, .doodleHeart, .pixelHeart, .butterfly, .crescentMoon, .fluffyCloud, .ribbonBow, .daisyFlower, .handCrown:
            return .doodle
        case .vietsubOfficial, .slowedReverb, .spedUp, .repeatOne, .soundOn, .moodHeart:
            return .tags
        }
    }

    var isPopular: Bool {
        switch self {
        case .sparkleCluster, .ribbonBow, .daisyFlower, .recTimecode, .vinylDecal,
             .vietsubOfficial, .washiTapeCream, .doodleHeart, .butterfly, .parentalAdvisory,
             .cassetteMini, .crescentMoon:
            return true
        default:
            return false
        }
    }

    var isDynamic: Bool {
        self == .recTimecode
    }

    var defaultAnimation: LyricsVideoOverlayAnimation {
        switch self {
        case .vinylDecal: return .spin
        case .sparkleCluster, .crescentMoon, .fluffyCloud, .butterfly: return .float
        case .doodleHeart, .pixelHeart, .musicNotes: return .beatPop
        default: return .none
        }
    }

    var logicalSize: CGSize {
        switch self {
        case .recTimecode: return CGSize(width: 170, height: 42)
        case .spotifyCode, .miniPlayerBar, .loadingBar, .washiTapeCream, .washiTapeGrid: return CGSize(width: 178, height: 54)
        case .filmStrip: return CGSize(width: 186, height: 64)
        case .barcodeLabel, .batteryHD, .vhsDateStamp: return CGSize(width: 146, height: 52)
        case .parentalAdvisory: return CGSize(width: 148, height: 90)
        case .cassetteMini: return CGSize(width: 142, height: 92)
        case .vietsubOfficial, .slowedReverb, .spedUp, .repeatOne, .soundOn, .moodHeart: return CGSize(width: 158, height: 54)
        case .camcorderFrame: return CGSize(width: 164, height: 112)
        case .postageStamp, .memoPaper, .polaroidTag, .heartEnvelope: return CGSize(width: 118, height: 102)
        default: return CGSize(width: 108, height: 108)
        }
    }
}

struct LyricsVideoStickerPack: Identifiable, Sendable {
    let id: String
    let name: String
    let icon: LyricsVideoStickerArt
    let items: [(art: LyricsVideoStickerArt, x: Double, y: Double, scale: Double, rot: Double)]

    static let all: [LyricsVideoStickerPack] = [
        LyricsVideoStickerPack(id: "cam90s", name: "Máy quay", icon: .recTimecode, items: [
            (.recTimecode, -0.27, -0.39, 0.85, 0),
            (.batteryHD, 0.30, -0.39, 0.78, 0),
            (.vhsDateStamp, 0.27, 0.39, 0.84, 0)
        ]),
        LyricsVideoStickerPack(id: "scrapbook", name: "Nhật ký", icon: .ribbonBow, items: [
            (.washiTapeCream, -0.26, -0.38, 0.88, -14),
            (.ribbonBow, 0.31, -0.35, 0.88, 12),
            (.daisyFlower, -0.30, 0.34, 0.90, -8)
        ]),
        LyricsVideoStickerPack(id: "y2k", name: "Y2K", icon: .sparkleCluster, items: [
            (.sparkleCluster, -0.31, -0.33, 0.95, 0),
            (.butterfly, 0.32, -0.30, 0.85, 16),
            (.pixelHeart, 0.30, 0.34, 0.82, -10)
        ]),
        LyricsVideoStickerPack(id: "vietsub", name: "Vietsub MV", icon: .vietsubOfficial, items: [
            (.vietsubOfficial, -0.25, -0.38, 0.86, -4),
            (.soundOn, 0.24, 0.38, 0.82, 0),
            (.sparkleCluster, 0.33, -0.34, 0.72, 0)
        ]),
        LyricsVideoStickerPack(id: "chill", name: "Chill", icon: .vinylDecal, items: [
            (.vinylDecal, -0.32, -0.34, 0.88, 0),
            (.repeatOne, 0.26, -0.38, 0.82, 0),
            (.crescentMoon, 0.31, 0.33, 0.84, -12)
        ])
    ]
}

enum LyricsVideoOverlayKind: Codable, Hashable, Equatable, Sendable {
    case emoji(String)
    case textBadge(text: String, subtitle: String?, style: LyricsVideoBadgePreset)
    case symbol(String)
    case sticker(LyricsVideoStickerArt)
    case customImage(path: String)
}

struct LyricsVideoOverlayItem: Identifiable, Codable, Hashable, Equatable, Sendable {
    var id: UUID = UUID()
    var kind: LyricsVideoOverlayKind
    var x: Double = 0.0
    var y: Double = -0.32
    var scale: Double = 1.0
    var rotationDeg: Double = 0.0
    var opacity: Double = 1.0
    var zIndex: Int = 0
    var bgColor: LyricsVideoRGBA = LyricsVideoRGBA(r: 0.08, g: 0.08, b: 0.12, a: 0.86)
    var fgColor: LyricsVideoRGBA = LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 1)
    var borderColor: LyricsVideoRGBA = LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.28)
    var fontChoice: String = "BeVietnamPro-Bold"
    var animation: LyricsVideoOverlayAnimation = .none
    var startTime: Double? = nil
    var endTime: Double? = nil
}

enum LyricsVideoExitStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case fadeOut
    case slideLeft
    case slideDown
    case zoomOut
    case blurFade
    case scaleShrink

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Tắt"
        case .fadeOut: return "Mờ dần"
        case .slideLeft: return "Trượt trái"
        case .slideDown: return "Trượt xuống"
        case .zoomOut: return "Phóng tan"
        case .blurFade: return "Nhòe tan"
        case .scaleShrink: return "Thu nhỏ"
        }
    }
}

enum LyricsVideoCodec: String, CaseIterable, Identifiable, Codable, Sendable {
    case h264
    case hevc

    var id: String { rawValue }
    var title: String { self == .h264 ? "H.264" : "HEVC" }
}

struct LyricsVideoTextEffectPreset: Identifiable, Sendable {
    let id: String
    let name: String
    let previewBG: LyricsVideoRGBA
    let previewFG: LyricsVideoRGBA
    let previewAccent: LyricsVideoRGBA
    private let configure: @Sendable (inout LyricsVideoProject) -> Void

    init(
        id: String,
        name: String,
        previewBG: LyricsVideoRGBA,
        previewFG: LyricsVideoRGBA,
        previewAccent: LyricsVideoRGBA,
        configure: @escaping @Sendable (inout LyricsVideoProject) -> Void
    ) {
        self.id = id
        self.name = name
        self.previewBG = previewBG
        self.previewFG = previewFG
        self.previewAccent = previewAccent
        self.configure = configure
    }

    func apply(to project: inout LyricsVideoProject) {
        project.textFillMode = .solid
        project.glowRadius = 0
        project.glowColor = LyricsVideoRGBA(hex: "#FFFFFF", alpha: 0.0)
        project.glowIntensity = 1.0
        project.baseFont.strokeWidth = 0
        project.baseFont.shadowRadius = 6
        project.strokeColor = LyricsVideoRGBA(hex: "#000000")
        project.shadowColor = LyricsVideoRGBA(hex: "#000000", alpha: 0.65)
        project.shadowOffsetX = 0
        project.shadowOffsetY = 3
        project.outerStrokeWidth = 0
        project.outerStrokeColor = LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.92)
        project.extrudeDepth = 6
        project.extrudeColor = LyricsVideoRGBA(r: 0.12, g: 0.12, b: 0.18, a: 0.95)
        project.gradientTextStart = LyricsVideoRGBA(r: 1.0, g: 0.45, b: 0.78, a: 1.0)
        project.gradientTextEnd = LyricsVideoRGBA(r: 0.35, g: 0.85, b: 1.0, a: 1.0)
        project.gradientAngleDeg = 90
        project.textLabel = LyricsVideoTextLabelStyle()
        configure(&project)
    }

    static let all: [LyricsVideoTextEffectPreset] = [
        .init(id: "clean", name: "Gọn nhẹ", previewBG: .init(hex: "#18181B"), previewFG: .init(hex: "#FFFFFF"), previewAccent: .init(hex: "#94A3B8")) { p in
            p.activeColor = .init(hex: "#FFFFFF")
            p.baseFont.shadowRadius = 6
        },
        .init(id: "capcut_pop", name: "CapCut Pop", previewBG: .init(hex: "#1F2937"), previewFG: .init(hex: "#FDE047"), previewAccent: .init(hex: "#000000")) { p in
            p.activeColor = .init(hex: "#FDE047")
            p.textFillMode = .doubleOutline
            p.baseFont.strokeWidth = 2.8
            p.strokeColor = .init(hex: "#000000")
            p.outerStrokeWidth = 3.2
            p.outerStrokeColor = .init(hex: "#FFFFFF")
        },
        .init(id: "neon_cyber", name: "Neon Cyber", previewBG: .init(hex: "#090B1A"), previewFG: .init(hex: "#FFFFFF"), previewAccent: .init(hex: "#22D3EE")) { p in
            p.textFillMode = .neonTube
            p.activeColor = .init(hex: "#FFFFFF")
            p.glowColor = .init(hex: "#22D3EE", alpha: 0.95)
            p.glowRadius = 18
            p.glowIntensity = 1.4
            p.textLabel = LyricsVideoTextLabelStyle(shape: .neonFrame, fillColor: .init(hex: "#020617"), opacity: 0.55, borderColor: .init(hex: "#22D3EE"), borderWidth: 2.0)
        },
        .init(id: "gold_metal", name: "Vàng Kim", previewBG: .init(hex: "#1C1406"), previewFG: .init(hex: "#FDE68A"), previewAccent: .init(hex: "#D97706")) { p in
            p.textFillMode = .metallicGold
            p.baseFont.strokeWidth = 1.4
            p.baseFont.shadowRadius = 8
        },
        .init(id: "chrome", name: "Bạc Chrome", previewBG: .init(hex: "#111827"), previewFG: .init(hex: "#E2E8F0"), previewAccent: .init(hex: "#64748B")) { p in
            p.textFillMode = .chromeSilver
            p.baseFont.strokeWidth = 1.2
            p.baseFont.shadowRadius = 8
        },
        .init(id: "vhs_glitch", name: "VHS Glitch", previewBG: .init(hex: "#0F0A1E"), previewFG: .init(hex: "#FFFFFF"), previewAccent: .init(hex: "#EC4899")) { p in
            p.textFillMode = .glitchRGB
            p.activeColor = .init(hex: "#FFFFFF")
            p.baseFont.shadowRadius = 0
        },
        .init(id: "cinema_sub", name: "Phụ đề Phim", previewBG: .init(hex: "#000000"), previewFG: .init(hex: "#FEF08A"), previewAccent: .init(hex: "#52525B")) { p in
            p.activeColor = .init(hex: "#FEF08A")
            p.baseFont.strokeWidth = 1.5
            p.strokeColor = .init(hex: "#000000")
            p.textLabel = LyricsVideoTextLabelStyle(shape: .sharpCinema, fillColor: .init(hex: "#000000"), opacity: 0.68, cornerRadius: 0, paddingX: 20, paddingY: 8)
        },
        .init(id: "retro_3d", name: "3D Retro", previewBG: .init(hex: "#2B102F"), previewFG: .init(hex: "#FF7EB6"), previewAccent: .init(hex: "#311042")) { p in
            p.textFillMode = .extrude3D
            p.activeColor = .init(hex: "#FF7EB6")
            p.extrudeDepth = 8
            p.extrudeColor = .init(hex: "#311042")
            p.baseFont.strokeWidth = 1.6
            p.strokeColor = .init(hex: "#FFFFFF")
        },
        .init(id: "frosted", name: "Kính Mờ", previewBG: .init(hex: "#1E293B"), previewFG: .init(hex: "#FFFFFF"), previewAccent: .init(hex: "#CBD5E1")) { p in
            p.activeColor = .init(hex: "#FFFFFF")
            p.textLabel = LyricsVideoTextLabelStyle(shape: .frostedGlass, fillColor: .init(hex: "#FFFFFF"), opacity: 0.32, borderColor: .init(hex: "#FFFFFF", alpha: 0.45), borderWidth: 1.4, cornerRadius: 18)
        },
        .init(id: "sticker_cut", name: "Sticker Viền", previewBG: .init(hex: "#1F122B"), previewFG: .init(hex: "#FB7185"), previewAccent: .init(hex: "#FFFFFF")) { p in
            p.textFillMode = .stickerCutout
            p.activeColor = .init(hex: "#FB7185")
            p.outerStrokeWidth = 4.5
            p.outerStrokeColor = .init(hex: "#FFFFFF")
        },
        .init(id: "highlighter", name: "Bút Dạ Quang", previewBG: .init(hex: "#18181B"), previewFG: .init(hex: "#111827"), previewAccent: .init(hex: "#FDE047")) { p in
            p.activeColor = .init(hex: "#FFFFFF")
            p.textLabel = LyricsVideoTextLabelStyle(shape: .highlighter, fillColor: .init(hex: "#FACC15"), opacity: 0.85, paddingX: 14, paddingY: 8)
        },
        .init(id: "double_shadow", name: "Bóng Đôi", previewBG: .init(hex: "#0F172A"), previewFG: .init(hex: "#FFFFFF"), previewAccent: .init(hex: "#38BDF8")) { p in
            p.textFillMode = .retroShadow
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#38BDF8")
            p.extrudeColor = .init(hex: "#0C4A6E")
            p.shadowOffsetX = 6
            p.shadowOffsetY = 6
        },
        .init(id: "rainbow", name: "Cầu Vồng", previewBG: .init(hex: "#141422"), previewFG: .init(hex: "#F472B6"), previewAccent: .init(hex: "#34D399")) { p in
            p.textFillMode = .rainbowGradient
            p.baseFont.strokeWidth = 1.6
            p.strokeColor = .init(hex: "#000000")
        },
        .init(id: "magazine", name: "Tạp Chí", previewBG: .init(hex: "#F5F5F4"), previewFG: .init(hex: "#18181B"), previewAccent: .init(hex: "#E11D48")) { p in
            p.activeColor = .init(hex: "#18181B")
            p.baseFont.shadowRadius = 0
            p.textLabel = LyricsVideoTextLabelStyle(shape: .roundedBox, fillColor: .init(hex: "#FFFFFF"), opacity: 0.94, cornerRadius: 4, paddingX: 20, paddingY: 10)
        },
        .init(id: "tape", name: "Băng Dính", previewBG: .init(hex: "#292524"), previewFG: .init(hex: "#1C1917"), previewAccent: .init(hex: "#FDE68A")) { p in
            p.activeColor = .init(hex: "#1C1917")
            p.baseFont.shadowRadius = 0
            p.textLabel = LyricsVideoTextLabelStyle(shape: .tapeStrip, fillColor: .init(hex: "#FDE68A"), opacity: 0.92, paddingX: 22, paddingY: 10)
        },
        .init(id: "brackets", name: "Khung Ngoặc", previewBG: .init(hex: "#090D16"), previewFG: .init(hex: "#FFFFFF"), previewAccent: .init(hex: "#38BDF8")) { p in
            p.activeColor = .init(hex: "#FFFFFF")
            p.textLabel = LyricsVideoTextLabelStyle(shape: .bracketFrame, fillColor: .init(hex: "#000000"), opacity: 0.35, borderColor: .init(hex: "#38BDF8"), borderWidth: 2.6, paddingX: 22, paddingY: 12)
        },
        .init(id: "double_outline", name: "Viền Kép", previewBG: .init(hex: "#1E1B4B"), previewFG: .init(hex: "#FFFFFF"), previewAccent: .init(hex: "#A855F7")) { p in
            p.textFillMode = .doubleOutline
            p.activeColor = .init(hex: "#FFFFFF")
            p.baseFont.strokeWidth = 2.4
            p.strokeColor = .init(hex: "#A855F7")
            p.outerStrokeWidth = 3.0
            p.outerStrokeColor = .init(hex: "#0F172A")
        },
        .init(id: "brutalist", name: "Đổ Bóng Cứng", previewBG: .init(hex: "#111111"), previewFG: .init(hex: "#111111"), previewAccent: .init(hex: "#FB923C")) { p in
            p.activeColor = .init(hex: "#111111")
            p.baseFont.shadowRadius = 0
            p.textLabel = LyricsVideoTextLabelStyle(shape: .brutalistOffset, fillColor: .init(hex: "#FB923C"), opacity: 1.0, borderColor: .init(hex: "#FFFFFF"), borderWidth: 2.4, paddingX: 18, paddingY: 10, shadowEnabled: false)
        }
    ]
}

struct LyricsVideoBatchSyncOptions: Equatable, Codable, Hashable, Sendable {
    var autoSyncEnabled: Bool = false
    var syncPosition: Bool = true
    var syncFontSize: Bool = true
    var syncFontFamily: Bool = true
    var syncColors: Bool = false
    var syncMotionAndFill: Bool = false
}

enum LyricsVideoParticleStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case dustSparks
    case flyingLetters
    case rain
    case snow
    case stars
    case bokeh

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Tắt"
        case .dustSparks: return "Bụi & tia"
        case .flyingLetters: return "Chữ bay"
        case .rain: return "Mưa"
        case .snow: return "Tuyết"
        case .stars: return "Sao lấp lánh"
        case .bokeh: return "Bokeh"
        }
    }
}

enum LyricsVideoKeywordMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case lastWord
    case newestWord
    case longestWord
    case customList

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Tắt"
        case .lastWord: return "Từ cuối"
        case .newestWord: return "Từ mới nhất"
        case .longestWord: return "Từ dài nhất"
        case .customList: return "Tự chọn"
        }
    }
}

enum LyricsVideoWatermarkPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case topLeft
    case bottomCenter
    case bottomRight

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Ẩn"
        case .topLeft: return "Trên trái"
        case .bottomCenter: return "Dưới giữa"
        case .bottomRight: return "Dưới phải"
        }
    }
}

enum LyricsVideoContrastVeil: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case leftThird
    case bottomThird

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Tắt"
        case .leftThird: return "Dải tối trái"
        case .bottomThird: return "Dải tối dưới"
        }
    }
}

// MARK: - Auto-Rotate Per-Line Engine ("Anh Chỉ" Dec 11 Reference)

struct LyricsVideoAutoRotateStep: Hashable, Sendable {
    let fontChoice: String
    let weight: Double
    let isItalic: Bool
    let isUppercase: Bool
    let sizeMultiplier: Double
    let motion: LyricsVideoMotionStyle
    let offsetX: Double
    let offsetY: Double
    let rotationDeg: Double
    let fillMode: LyricsVideoTextFillMode
}

enum LyricsVideoAutoRotator {
    static let defaultFonts: [String] = [
        "Oswald-Regular",
        "DancingScript-Regular",
        "PlayfairDisplay-Italic",
        "Montserrat-Thin",
        "BeVietnamPro-Black",
        "Pacifico-Regular"
    ]

    static let defaultMotions: [LyricsVideoMotionStyle] = [
        .popBounce,
        .zAxisSnap,
        .springDrop,
        .wordBuild,
        .squashStretch,
        .oneWordBeat
    ]

    static func step(
        forLineIndex index: Int,
        fonts: [String],
        motions: [LyricsVideoMotionStyle],
        baseFill: LyricsVideoTextFillMode
    ) -> LyricsVideoAutoRotateStep {
        let fPool = fonts.isEmpty ? defaultFonts : fonts
        let mPool = motions.isEmpty ? defaultMotions : motions
        // Deterministic coprime stride so font + motion + position never repeat awkwardly
        let font = fPool[index % fPool.count]
        let motionIdx = mPool.count <= 2 ? (index % max(1, mPool.count)) : ((index + index / mPool.count) % mPool.count)
        let motion = mPool[motionIdx]
        let isScript = font.contains("Dancing") || font.contains("Pacifico") || font.contains("Patrick")
        let isItalicFont = font.contains("Italic")
        let isCondensed = font.contains("Oswald") || font.contains("Anton")
        let isLight = font.contains("Thin") || font.contains("Light") || font.contains("ExtraLight")
        let isHeavy = !isLight && (font.contains("Black") || font.contains("ExtraBold") || font.contains("Montserrat-Bold") || isCondensed)

        let sizes: [Double] = [1.14, 0.96, 1.24, 1.04, 0.92, 1.18]
        let oxList: [Double] = [0.0, -0.055, 0.055, -0.03, 0.035, 0.0]
        let oyList: [Double] = [0.0, -0.08, 0.075, -0.03, 0.055, -0.05]
        let rotList: [Double] = [0.0, -3.6, 3.0, -1.8, 4.0, 0.0]
        let fill: LyricsVideoTextFillMode = {
            if baseFill != .solid { return baseFill }
            switch index % 6 {
            case 2: return isHeavy ? .slicedBand : .solid
            case 4: return isHeavy ? .hollowToSolidKaraoke : .echoCopy
            default: return .solid
            }
        }()
        return LyricsVideoAutoRotateStep(
            fontChoice: font,
            weight: isHeavy ? 900 : (isLight ? 300 : 700),
            isItalic: isItalicFont || (index % 4 == 2 && !isCondensed && !isScript),
            isUppercase: isCondensed || (isHeavy && index % 2 == 0),
            sizeMultiplier: isScript ? sizes[index % sizes.count] * 1.10 : sizes[index % sizes.count],
            motion: motion,
            offsetX: oxList[index % oxList.count],
            offsetY: oyList[(index + 1) % oyList.count],
            rotationDeg: isScript ? rotList[(index + 2) % rotList.count] : (index % 3 == 1 ? rotList[index % rotList.count] * 0.55 : 0),
            fillMode: fill
        )
    }
}

// MARK: - 18 Curated MV Templates (Full MV & Short, from STYLE_LIBRARY.md)

enum LyricsVideoTemplateFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case fullMV
    case shortMV

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "Tất cả"
        case .fullMV: return "Full MV"
        case .shortMV: return "Short"
        }
    }
}

struct LyricsVideoTemplate: Identifiable, Sendable {
    let id: String
    let code: String
    let name: String
    let subtitle: String
    let isShort: Bool
    let aspectLabel: String
    let previewBGHex: String
    let previewAccentHex: String
    let previewTextHex: String
    let previewFontChoice: String
    let configure: @Sendable (inout LyricsVideoProject) -> Void

    static func resetStyleFields(_ p: inout LyricsVideoProject) {
        p.backgroundMotion = .kenBurns
        p.backgroundFit = .fill
        p.backgroundBlur = 0
        p.backgroundDim = 0.35
        p.vignetteStrength = 0.35
        p.tintColor = .init(hex: "#000000", alpha: 0.0)
        p.colorGrade = .none
        p.frameMask = .full
        p.clipTransition = .dissolve
        p.cutOnLineChange = false
        p.cutOnBeat = false
        p.contrastVeil = .none
        p.bicolorStrobe = .off
        p.strobePrimaryBG = .init(hex: "#0A0A0A")
        p.strobeSecondaryBG = .init(hex: "#F8F8F8")
        p.offsetX = 0
        p.offsetY = 0
        p.lyricsScale = 1.0
        p.alignment = .center
        p.rotationZDeg = 0
        p.perspectiveSkewY = 0
        p.textFillMode = .solid
        p.glowRadius = 0
        p.glowColor = .init(hex: "#FFFFFF", alpha: 0.0)
        p.baseFont = LyricsVideoFontStyle()
        p.activeColor = .init(hex: "#FFFFFF")
        p.inactiveColor = .init(hex: "#FFFFFF", alpha: 0.48)
        p.accentColor = .init(hex: "#8ECAE6")
        p.strokeColor = .init(hex: "#000000")
        p.shadowColor = .init(hex: "#000000", alpha: 0.65)
        p.keywordMode = .off
        p.keywordFontChoice = ""
        p.keywordColor = .init(hex: "#FF6FAE")
        p.keywordGlowColor = .init(hex: "#FF6FAE", alpha: 0.0)
        p.keywordItalic = false
        p.keywordUppercase = false
        p.keywordScale = 1.25
        p.autoRotateStylePerLine = false
        p.showTrackInfo = false
        p.trackCardStyle = .none
        p.trackCardScale = 1.0
        p.trackCardOffsetX = 0
        p.trackCardOffsetY = 0
        p.showVisualizer = false
        p.visualizerStyle = .bars
        p.visualizerScale = 1.0
        p.visualizerOffsetX = 0
        p.visualizerOffsetY = 0
        p.visualizerThickness = 1.0
        p.visualizerColor = nil
        p.showTranslation = true
        p.particleStyle = .none
        p.particleIntensity = 0.5
        p.filmGrain = 0
        p.lightLeakIntensity = 0
        p.chromaticAberration = 0
        p.beatZoomBurst = 0
        p.beatShake = 0
        p.introFlashEnabled = false
        p.outroEnabled = false
        p.watermarkPosition = .off
        p.stickerEmoji = ""
        p.audioMuffleEnabled = false
        p.stanzaExitEnabled = false
        p.textLabel = LyricsVideoTextLabelStyle()
        p.exitStyle = .none
        p.gradientTextStart = LyricsVideoRGBA(r: 1.0, g: 0.45, b: 0.78, a: 1.0)
        p.gradientTextEnd = LyricsVideoRGBA(r: 0.35, g: 0.85, b: 1.0, a: 1.0)
        p.gradientAngleDeg = 90.0
        p.shadowOffsetX = 0.0
        p.shadowOffsetY = 3.0
        p.outerStrokeWidth = 0.0
        p.outerStrokeColor = LyricsVideoRGBA(r: 0.0, g: 0.0, b: 0.0, a: 0.92)
        p.extrudeDepth = 6.0
        p.extrudeColor = LyricsVideoRGBA(r: 0.12, g: 0.12, b: 0.18, a: 0.95)
        p.glowIntensity = 1.0
    }

    static let all: [LyricsVideoTemplate] = [
        // 1. Anh Chỉ Auto-Mix (User's Dec 11 #1 pick)
        .init(
            id: "anhchi_automix", code: "MIX", name: "Auto-Mix Xoay Font", subtitle: "Đổi font & hiệu ứng mỗi câu",
            isShort: true, aspectLabel: "9:16", previewBGHex: "#0B2C38", previewAccentHex: "#FB923C", previewTextHex: "#FFFFFF", previewFontChoice: "Oswald-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .story9x16
            p.colorGrade = .tealOrange
            p.clipTransition = .whipPan
            p.cutOnBeat = true
            p.bpm = 118
            p.layoutPreset = .centerSpotlight
            p.motionStyle = .zAxisSnap
            p.baseFont = .init(fontChoice: "Oswald-Regular", fontSize: 52, weight: 700, isUppercase: true, tracking: 1.5, shadowRadius: 10)
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#FB923C")
            p.keywordMode = .longestWord
            p.keywordFontChoice = "DancingScript-Regular"
            p.keywordColor = .init(hex: "#FDBA74")
            p.keywordScale = 1.32
            p.autoRotateStylePerLine = true
            p.autoRotateFonts = LyricsVideoAutoRotator.defaultFonts
            p.autoRotateMotions = LyricsVideoAutoRotator.defaultMotions
            p.particleStyle = .dustSparks
            p.particleIntensity = 0.65
            p.beatZoomBurst = 0.45
            p.beatShake = 0.25
            p.vignetteStrength = 0.50
            p.gradientTop = .init(hex: "#0E3A47")
            p.gradientBottom = .init(hex: "#2B1408")
        },

        // 2. R01 CapCut Photo Beat
        .init(
            id: "r01_capcut", code: "R01", name: "CapCut Photo Beat", subtitle: "Đánh máy · Zoom nhịp · Gương",
            isShort: true, aspectLabel: "4:5", previewBGHex: "#3A2B26", previewAccentHex: "#FF7EB6", previewTextHex: "#FFF5F8", previewFontChoice: "DancingScript-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .post4x5
            p.backgroundMotion = .beatPulse
            p.clipTransition = .zoomBurst
            p.cutOnBeat = true
            p.frameMask = .mirrorTile3x3
            p.layoutPreset = .bilingualFocus
            p.motionStyle = .typewriterBlock
            p.baseFont = .init(fontChoice: "DancingScript-Regular", fontSize: 42, weight: 700, shadowRadius: 6)
            p.translationFontChoice = "BeVietnamPro-Light"
            p.textFillMode = .echoCopy
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#FF7EB6")
            p.beatZoomBurst = 0.70
            p.beatShake = 0.20
            p.offsetY = 0.14
            p.gradientTop = .init(hex: "#4A342E")
            p.gradientBottom = .init(hex: "#1C1414")
        },

        // 3. R02 Mưa Đêm
        .init(
            id: "r02_rain_night", code: "R02", name: "Mưa Đêm Lofi", subtitle: "Chữ mảnh · Từ cuối xanh băng",
            isShort: false, aspectLabel: "3:2", previewBGHex: "#0C1520", previewAccentHex: "#9CC9FF", previewTextHex: "#F1F5F9", previewFontChoice: "BeVietnamPro-Light"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .photo3x2
            p.backgroundMotion = .kenBurns
            p.backgroundDim = 0.42
            p.clipTransition = .dissolve
            p.layoutPreset = .centerSpotlight
            p.motionStyle = .cinemaFade
            p.baseFont = .init(fontChoice: "BeVietnamPro-Light", fontSize: 34, weight: 300, tracking: 0.4, shadowRadius: 8)
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#9CC9FF")
            p.keywordMode = .lastWord
            p.keywordColor = .init(hex: "#9CC9FF")
            p.keywordScale = 1.04
            p.particleStyle = .rain
            p.particleIntensity = 0.40
            p.gradientTop = .init(hex: "#0F1E2E")
            p.gradientBottom = .init(hex: "#06090F")
        },

        // 4. R03 Hoàng Hôn Tím
        .init(
            id: "r03_dusk_purple", code: "R03", name: "Hoàng Hôn Tím", subtitle: "Xếp từng từ · Script nổi màu",
            isShort: false, aspectLabel: "4:3", previewBGHex: "#2D1645", previewAccentHex: "#FF6FAE", previewTextHex: "#FFFFFF", previewFontChoice: "DancingScript-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .classic4x3
            p.colorGrade = .duskViolet
            p.clipTransition = .hardCut
            p.cutOnLineChange = true
            p.layoutPreset = .centerSpotlight
            p.motionStyle = .wordBuild
            p.baseFont = .init(fontChoice: "BeVietnamPro-Light", fontSize: 36, weight: 300, shadowRadius: 6)
            p.keywordMode = .longestWord
            p.keywordFontChoice = "DancingScript-Regular"
            p.keywordColor = .init(hex: "#FF6FAE")
            p.keywordScale = 1.42
            p.stickerEmoji = "✨"
            p.gradientTop = .init(hex: "#4C1D95")
            p.gradientBottom = .init(hex: "#1A0B2E")
        },

        // 5. R04 Anime Poster Stack
        .init(
            id: "r04_anime_poster", code: "R04", name: "Anime Poster", subtitle: "Caps cao · Glow tím · Nhiễu phim",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#101630", previewAccentHex: "#F472B6", previewTextHex: "#E9D5FF", previewFontChoice: "Anton-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.colorGrade = .vhsFaded
            p.backgroundDim = 0.44
            p.vignetteStrength = 0.65
            p.layoutPreset = .stackedLockup
            p.motionStyle = .letterStagger
            p.baseFont = .init(fontChoice: "Anton-Regular", fontSize: 68, weight: 400, isUppercase: true, tracking: 2.0, lineSpacing: 2, shadowRadius: 4)
            p.activeColor = .init(hex: "#EFE9FF")
            p.glowRadius = 18
            p.glowColor = .init(hex: "#C8BEFF", alpha: 0.85)
            p.keywordMode = .longestWord
            p.keywordFontChoice = "DancingScript-Regular"
            p.keywordColor = .init(hex: "#FF7CC3")
            p.keywordGlowColor = .init(hex: "#FF7CC3", alpha: 0.75)
            p.keywordScale = 1.10
            p.filmGrain = 0.32
            p.particleStyle = .stars
            p.particleIntensity = 0.38
            p.gradientTop = .init(hex: "#1A1E45")
            p.gradientBottom = .init(hex: "#080A1A")
        },

        // 6. R05 Monochrome Beat
        .init(
            id: "r05_monochrome", code: "R05", name: "Đen Trắng Beat", subtitle: "Đảo nền Đen/Trắng · Kéo giãn chữ",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#111111", previewAccentHex: "#FFFFFF", previewTextHex: "#FFFFFF", previewFontChoice: "Montserrat-Thin"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.colorGrade = .bw
            p.clipTransition = .hardCut
            p.bicolorStrobe = .perBeat
            p.strobePrimaryBG = .init(hex: "#0A0A0A")
            p.strobeSecondaryBG = .init(hex: "#F4F4F5")
            p.layoutPreset = .oneWordPerBeat
            p.motionStyle = .squashStretch
            p.baseFont = .init(fontChoice: "Montserrat-Thin", fontSize: 74, weight: 900, isUppercase: true, tracking: -1.0, shadowRadius: 0)
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#111111")
            p.trackCardStyle = .spotifyCard
            p.showTrackInfo = true
            p.outroEnabled = true
            p.outroText = "MADE BY MEINE"
            p.watermarkPosition = .topLeft
            p.watermarkText = "@meine"
            p.gradientTop = .init(hex: "#18181B")
            p.gradientBottom = .init(hex: "#050505")
        },

        // 7. R06 Gold CRT & Light Leaks
        .init(
            id: "r06_gold_crt", code: "R06", name: "Vàng CRT Cổ Điển", subtitle: "Khung TV · Serif vàng · Chữ bay",
            isShort: false, aspectLabel: "4:3", previewBGHex: "#0B0804", previewAccentHex: "#F3D27A", previewTextHex: "#FDE68A", previewFontChoice: "PlayfairDisplay-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .classic4x3
            p.backgroundDim = 0.65
            p.frameMask = .crtBezel
            p.clipTransition = .lightLeak
            p.layoutPreset = .centerSpotlight
            p.motionStyle = .blurSmear
            p.baseFont = .init(fontChoice: "PlayfairDisplay-Regular", fontSize: 44, weight: 600, tracking: 0.8, shadowRadius: 4)
            p.activeColor = .init(hex: "#F3D27A")
            p.accentColor = .init(hex: "#FFCC55")
            p.glowRadius = 20
            p.glowColor = .init(hex: "#FFB83C", alpha: 0.82)
            p.lightLeakIntensity = 0.65
            p.particleStyle = .flyingLetters
            p.particleIntensity = 0.55
            p.filmGrain = 0.28
            p.vignetteStrength = 0.72
            p.watermarkPosition = .bottomCenter
            p.watermarkText = "@meine"
            p.gradientTop = .init(hex: "#1A1205")
            p.gradientBottom = .init(hex: "#030201")
        },

        // 8. R07/R36 Burgundy Strobe
        .init(
            id: "r07_burgundy", code: "R36", name: "Đỏ Rượu Strobe", subtitle: "Chớp #5C1226 ↔ Trắng · Script nhấn",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#5C1226", previewAccentHex: "#FFFFFF", previewTextHex: "#FFE4E6", previewFontChoice: "BeVietnamPro-Black"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.colorGrade = .burgundyDuotone
            p.clipTransition = .hardCut
            p.bicolorStrobe = .perBeat
            p.strobePrimaryBG = .init(hex: "#5C1226")
            p.strobeSecondaryBG = .init(hex: "#FAF5F7")
            p.layoutPreset = .oneWordPerBeat
            p.motionStyle = .popBounce
            p.baseFont = .init(fontChoice: "BeVietnamPro-Black", fontSize: 64, weight: 900, isUppercase: true, tracking: -0.5, shadowRadius: 2)
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#B8A3A8")
            p.keywordMode = .newestWord
            p.keywordFontChoice = "Pacifico-Regular"
            p.keywordColor = .init(hex: "#FDA4AF")
            p.keywordUppercase = false
            p.keywordScale = 1.18
            p.outroEnabled = true
            p.outroText = "MADE BY: @meine"
            p.gradientTop = .init(hex: "#5C1226")
            p.gradientBottom = .init(hex: "#2B0510")
        },

        // 9. R27 Rose Bilingual Short
        .init(
            id: "r27_rose_bilingual", code: "R27", name: "Song Ngữ Hồng Phim", subtitle: "EN + VI · Từ nhấn viết tay hồng",
            isShort: true, aspectLabel: "9:16", previewBGHex: "#3B1028", previewAccentHex: "#FF5CA8", previewTextHex: "#FFFFFF", previewFontChoice: "DancingScript-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .story9x16
            p.colorGrade = .roseTint
            p.backgroundDim = 0.36
            p.layoutPreset = .bilingualFocus
            p.motionStyle = .wordBuild
            p.baseFont = .init(fontChoice: "BeVietnamPro-Bold", fontSize: 38, weight: 700, shadowRadius: 8)
            p.titleFontChoice = "DancingScript-Regular"
            p.translationFontChoice = "BeVietnamPro-Light"
            p.showTranslation = true
            p.showTrackInfo = true
            p.trackCardStyle = .compactCorner
            p.keywordMode = .longestWord
            p.keywordFontChoice = "DancingScript-Regular"
            p.keywordColor = .init(hex: "#FF66B3")
            p.keywordGlowColor = .init(hex: "#FF3B9A", alpha: 0.72)
            p.keywordScale = 1.38
            p.gradientTop = .init(hex: "#58163A")
            p.gradientBottom = .init(hex: "#1A0511")
        },

        // 10. R28 Concert 3D Outline Stack
        .init(
            id: "r28_3d_outline", code: "R28", name: "Cột 3D Rỗng Viền", subtitle: "Nghiêng 3D · Từ đang hát tô đặc",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#2A150E", previewAccentHex: "#F59E0B", previewTextHex: "#FFFFFF", previewFontChoice: "Montserrat-Thin"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.backgroundDim = 0.24
            p.layoutPreset = .leftStackedColumn
            p.alignment = .leading
            p.motionStyle = .wordBuild
            p.textFillMode = .hollowToSolidKaraoke
            p.baseFont = .init(fontChoice: "Montserrat-Thin", fontSize: 56, weight: 900, isUppercase: true, tracking: -1.0, lineSpacing: -4, strokeWidth: 3.8, shadowRadius: 6)
            p.activeColor = .init(hex: "#FFFFFF")
            p.inactiveColor = .init(hex: "#FFFFFF", alpha: 0.85)
            p.strokeColor = .init(hex: "#FFFFFF")
            p.rotationZDeg = -5.5
            p.perspectiveSkewY = 0.16
            p.offsetX = -0.02
            p.offsetY = -0.04
            p.gradientTop = .init(hex: "#451A03")
            p.gradientBottom = .init(hex: "#140A05")
        },

        // 11. R29 Angel/Devil Glow
        .init(
            id: "r29_angel_devil", code: "R29", name: "Angel / Devil Glow", subtitle: "Cyan tối · Từ khoá đỏ nghiêng serif",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#071E26", previewAccentHex: "#C4122E", previewTextHex: "#E0F7FA", previewFontChoice: "PlayfairDisplay-Italic"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.colorGrade = .darkCyanNoir
            p.clipTransition = .hardCut
            p.cutOnLineChange = true
            p.layoutPreset = .stackedLockup
            p.alignment = .leading
            p.motionStyle = .wordBuild
            p.baseFont = .init(fontChoice: "BeVietnamPro-Black", fontSize: 48, weight: 900, isUppercase: false, tracking: -0.6, lineSpacing: 4, shadowRadius: 2)
            p.activeColor = .init(hex: "#FFFFFF")
            p.glowRadius = 16
            p.glowColor = .init(hex: "#B4F0FF", alpha: 0.85)
            p.keywordMode = .longestWord
            p.keywordFontChoice = "PlayfairDisplay-Italic"
            p.keywordColor = .init(hex: "#C4122E")
            p.keywordGlowColor = .init(hex: "#C4122E", alpha: 0.92)
            p.keywordItalic = true
            p.keywordUppercase = true
            p.keywordScale = 1.48
            p.watermarkPosition = .bottomCenter
            p.watermarkText = "@meine"
            p.gradientTop = .init(hex: "#08242E")
            p.gradientBottom = .init(hex: "#020A0D")
        },

        // 12. R30 Italic Typewriter Noir
        .init(
            id: "r30_noir_typewriter", code: "R30", name: "Noir Đánh Máy", subtitle: "Intro chớp chữ mờ · Serif nghiêng |",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#091B22", previewAccentHex: "#94A3B8", previewTextHex: "#FFFFFF", previewFontChoice: "PlayfairDisplay-Italic"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.colorGrade = .darkCyanNoir
            p.clipTransition = .hardCut
            p.layoutPreset = .centerSpotlight
            p.motionStyle = .typewriterPipe
            p.baseFont = .init(fontChoice: "PlayfairDisplay-Italic", fontSize: 38, weight: 500, isItalic: true, isUppercase: false, tracking: 0.3, shadowRadius: 4)
            p.activeColor = .init(hex: "#FFFFFF")
            p.introFlashEnabled = true
            p.introFlashWords = "THE,NIGHT,BEGINS,NOW"
            p.introFlashDuration = 3.2
            p.gradientTop = .init(hex: "#0B242E")
            p.gradientBottom = .init(hex: "#030A0D")
        },

        // 13. R31 Video-in-Text
        .init(
            id: "r31_video_in_text", code: "R31", name: "Ảnh Trong Chữ", subtitle: "Chữ khổng lồ lồng ảnh nền bên trong",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#18121E", previewAccentHex: "#F59E0B", previewTextHex: "#FFFFFF", previewFontChoice: "BeVietnamPro-Black"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.backgroundDim = 0.56
            p.clipTransition = .hardCut
            p.cutOnBeat = true
            p.layoutPreset = .oneWordPerBeat
            p.motionStyle = .oneWordBeat
            p.textFillMode = .videoInText
            p.baseFont = .init(fontChoice: "BeVietnamPro-Black", fontSize: 108, weight: 900, isUppercase: true, tracking: -2.0, strokeWidth: 2.0, shadowRadius: 12)
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#F59E0B")
            p.strokeColor = .init(hex: "#FFFFFF", alpha: 0.55)
            p.keywordMode = .longestWord
            p.keywordColor = .init(hex: "#38BDF8")
            p.keywordScale = 1.08
            p.gradientTop = .init(hex: "#1F1326")
            p.gradientBottom = .init(hex: "#09060D")
        },

        // 14. R32 Retro Swash Karaoke
        .init(
            id: "r32_retro_karaoke", code: "R32", name: "Retro Karaoke", subtitle: "Đổi nền Đỏ ↔ Đào · Xoáy sao",
            isShort: false, aspectLabel: "4:3", previewBGHex: "#61161F", previewAccentHex: "#F8C574", previewTextHex: "#F8C574", previewFontChoice: "BricolageGrotesque-96ptExtraBold"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .classic4x3
            p.backgroundMode = .gradient
            p.bicolorStrobe = .perPhrase
            p.strobePrimaryBG = .init(hex: "#61161F")
            p.strobeSecondaryBG = .init(hex: "#F8C574")
            p.clipTransition = .starWipe
            p.layoutPreset = .centerSpotlight
            p.motionStyle = .popBounce
            p.textFillMode = .hollowToSolidKaraoke
            p.baseFont = .init(fontChoice: "BricolageGrotesque-96ptExtraBold", fontSize: 52, weight: 800, isUppercase: false, tracking: -0.5, lineSpacing: 4, strokeWidth: 3.0, shadowRadius: 0)
            p.activeColor = .init(hex: "#F8C574")
            p.inactiveColor = .init(hex: "#F8C574", alpha: 0.9)
            p.accentColor = .init(hex: "#61161F")
            p.strokeColor = .init(hex: "#F8C574")
            p.gradientTop = .init(hex: "#61161F")
            p.gradientBottom = .init(hex: "#450D14")
        },

        // 15. R33 Water Reflection Blur UI
        .init(
            id: "r33_water_ui", code: "R33", name: "Phản Chiếu Mặt Nước", subtitle: "Nền Spotify mờ · Gợn sóng · RGB",
            isShort: true, aspectLabel: "4:5", previewBGHex: "#151326", previewAccentHex: "#7DD3FC", previewTextHex: "#FFFFFF", previewFontChoice: "PlayfairDisplay-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .post4x5
            p.backgroundBlur = 22
            p.backgroundDim = 0.45
            p.frameMask = .waterReflection
            p.trackCardStyle = .blurredUIBackdrop
            p.showTrackInfo = true
            p.layoutPreset = .centerSpotlight
            p.motionStyle = .wordBuild
            p.baseFont = .init(fontChoice: "PlayfairDisplay-Regular", fontSize: 42, weight: 900, shadowRadius: 8)
            p.offsetY = 0.04
            p.keywordMode = .lastWord
            p.keywordColor = .init(hex: "#7DD3FC")
            p.chromaticAberration = 0.48
            p.audioMuffleEnabled = true
            p.audioMuffleStartFraction = 0.65
            p.audioMuffleCutoffHz = 950
            p.gradientTop = .init(hex: "#1E1B3A")
            p.gradientBottom = .init(hex: "#080712")
        },

        // 16. R34 B&W Spring Drop Stack
        .init(
            id: "r34_spring_drop", code: "R34", name: "Rơi Lò Xo Trái", subtitle: "Đen trắng · Dải tối trái · Trượt khối",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#18181B", previewAccentHex: "#E4E4E7", previewTextHex: "#FFFFFF", previewFontChoice: "Anton-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.colorGrade = .bw
            p.backgroundDim = 0.18
            p.contrastVeil = .leftThird
            p.layoutPreset = .leftStackedColumn
            p.alignment = .leading
            p.motionStyle = .springDrop
            p.textFillMode = .hollowToSolidKaraoke
            p.stanzaExitEnabled = true
            p.baseFont = .init(fontChoice: "Anton-Regular", fontSize: 54, weight: 400, isUppercase: true, tracking: 1.0, lineSpacing: 0, strokeWidth: 3.0, shadowRadius: 4)
            p.activeColor = .init(hex: "#FFFFFF")
            p.strokeColor = .init(hex: "#FFFFFF")
            p.gradientTop = .init(hex: "#27272A")
            p.gradientBottom = .init(hex: "#09090B")
        },

        // 17. R35 Diegetic UI / Kinetic Snap
        .init(
            id: "r35_diegetic_snap", code: "R35", name: "UI Snap", subtitle: "Bay trục Z · Ô đảo màu · Nhãn CC",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#0F172A", previewAccentHex: "#38BDF8", previewTextHex: "#FFFFFF", previewFontChoice: "SpaceGrotesk-Light"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.clipTransition = .hardCut
            p.cutOnBeat = true
            p.layoutPreset = .diegeticUI
            p.motionStyle = .zAxisSnap
            p.textFillMode = .invertedHighlightBlock
            p.trackCardStyle = .ccPill
            p.showTrackInfo = true
            p.baseFont = .init(fontChoice: "SpaceGrotesk-Light", fontSize: 44, weight: 700, tracking: -0.6, shadowRadius: 4)
            p.activeColor = .init(hex: "#0A0A0A")
            p.accentColor = .init(hex: "#FFFFFF")
            p.chromaticAberration = 0.25
            p.filmGrain = 0.20
            p.gradientTop = .init(hex: "#1E293B")
            p.gradientBottom = .init(hex: "#020617")
        },

        // 18. Vietsub YouTube Full (from vietsub_youtube_patterns.md)
        .init(
            id: "vietsub_youtube", code: "YT", name: "Vietsub YouTube", subtitle: "16:9 · Rõ nét",
            isShort: false, aspectLabel: "16:9", previewBGHex: "#10202C", previewAccentHex: "#FDE047", previewTextHex: "#FFFFFF", previewFontChoice: "BeVietnamPro-Bold"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .wide16x9
            p.backgroundDim = 0.34
            p.contrastVeil = .bottomThird
            p.clipTransition = .dissolve
            p.layoutPreset = .cinemaBottom
            p.motionStyle = .spotifyFlow
            p.baseFont = .init(fontChoice: "BeVietnamPro-Bold", fontSize: 38, weight: 700, strokeWidth: 1.6, shadowRadius: 10)
            p.translationFontChoice = "BeVietnamPro-Light"
            p.showTranslation = true
            p.showTrackInfo = true
            p.trackCardStyle = .compactCorner
            p.showVisualizer = true
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#FDE047")
            p.strokeColor = .init(hex: "#000000", alpha: 0.78)
            p.watermarkPosition = .bottomRight
            p.watermarkText = "@meine"
            p.gradientTop = .init(hex: "#162A3A")
            p.gradientBottom = .init(hex: "#070D12")
        },

        // 19. Vinyl + Circle Radial Wave (Short)
        .init(
            id: "vinyl_circle", code: "VNL", name: "Đĩa Than Sóng Tròn", subtitle: "Vinyl xoay · Tia sóng tròn · 9:16",
            isShort: true, aspectLabel: "9:16", previewBGHex: "#14101C", previewAccentHex: "#F59E0B", previewTextHex: "#FFF7ED", previewFontChoice: "PlayfairDisplay-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .story9x16
            p.backgroundBlur = 18
            p.backgroundDim = 0.48
            p.showTrackInfo = true
            p.trackCardStyle = .vinyl
            p.trackCardScale = 1.12
            p.showVisualizer = true
            p.visualizerStyle = .circleRadial
            p.visualizerScale = 1.12
            p.layoutPreset = .scrollingThreeLine
            p.offsetY = 0.17
            p.motionStyle = .appleGlow
            p.baseFont = .init(fontChoice: "PlayfairDisplay-Regular", fontSize: 38, weight: 700, shadowRadius: 8)
            p.activeColor = .init(hex: "#FFF7ED")
            p.accentColor = .init(hex: "#F59E0B")
            p.particleStyle = .dustSparks
            p.particleIntensity = 0.35
            p.gradientTop = .init(hex: "#29180B")
            p.gradientBottom = .init(hex: "#0A0708")
        },

        // 20. Retro Cassette Tape (Short)
        .init(
            id: "cassette_retro", code: "CST", name: "Băng Cassette Cổ", subtitle: "2 cuộn băng xoay · Sóng đường thẳng",
            isShort: true, aspectLabel: "9:16", previewBGHex: "#1C1917", previewAccentHex: "#FB7185", previewTextHex: "#FEF3C7", previewFontChoice: "PatrickHand-Regular"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .story9x16
            p.colorGrade = .vhsFaded
            p.backgroundBlur = 10
            p.backgroundDim = 0.44
            p.showTrackInfo = true
            p.trackCardStyle = .cassette
            p.trackCardScale = 1.15
            p.showVisualizer = true
            p.visualizerStyle = .flatLine
            p.layoutPreset = .centerSpotlight
            p.offsetY = 0.16
            p.motionStyle = .typewriterPipe
            p.baseFont = .init(fontChoice: "PatrickHand-Regular", fontSize: 40, weight: 400, shadowRadius: 6)
            p.activeColor = .init(hex: "#FEF3C7")
            p.accentColor = .init(hex: "#FB7185")
            p.filmGrain = 0.25
            p.gradientTop = .init(hex: "#2E1C16")
            p.gradientBottom = .init(hex: "#0D0A09")
        },

        // 21. iPhone Now Playing Card (Short)
        .init(
            id: "iphone_lock", code: "iOS", name: "iPhone Now Playing", subtitle: "Thẻ phát nhạc kính mờ · Sóng đối xứng",
            isShort: true, aspectLabel: "9:16", previewBGHex: "#0F172A", previewAccentHex: "#38BDF8", previewTextHex: "#FFFFFF", previewFontChoice: "BeVietnamPro-Bold"
        ) { p in
            resetStyleFields(&p)
            p.aspect = .story9x16
            p.backgroundBlur = 20
            p.backgroundDim = 0.36
            p.showTrackInfo = true
            p.trackCardStyle = .iphoneNowPlaying
            p.trackCardScale = 1.0
            p.showVisualizer = true
            p.visualizerStyle = .mirroredBars
            p.layoutPreset = .scrollingThreeLine
            p.offsetY = 0.14
            p.motionStyle = .spotifyFlow
            p.baseFont = .init(fontChoice: "BeVietnamPro-Bold", fontSize: 38, weight: 700, shadowRadius: 8)
            p.activeColor = .init(hex: "#FFFFFF")
            p.accentColor = .init(hex: "#38BDF8")
            p.gradientTop = .init(hex: "#162A42")
            p.gradientBottom = .init(hex: "#060B12")
        }
    ]
}

// MARK: - YouTube / TikTok Vietsub Metadata Generator (vietsub_youtube_patterns.md)

enum VietsubTitleFormula: String, CaseIterable, Identifiable, Sendable {
    case vietsubFirst
    case fallInLuv
    case bracketPrefix
    case hookLine
    case learnEnglish

    var id: String { rawValue }
    var title: String {
        switch self {
        case .vietsubFirst: return "Vietsub đầu"
        case .fallInLuv: return "Fall In Luv"
        case .bracketPrefix: return "Ngoặc [Sub]"
        case .hookLine: return "Câu hook"
        case .learnEnglish: return "Học tiếng Anh"
        }
    }
}

struct VietsubYouTubeMetadata: Equatable, Sendable {
    let title: String
    let description: String
    let tags: String
}

enum VietsubYouTubeMetadataGenerator {
    static func generate(
        songTitle: String,
        artist: String,
        formula: VietsubTitleFormula,
        channelHandle: String,
        feelingNote: String,
        hookLine: String,
        includeTikTokHook: Bool,
        lyrics: [LyricLine]
    ) -> VietsubYouTubeMetadata {
        let s = songTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let song = s.isEmpty ? "Tên Bài Hát" : s
        let art = a.isEmpty ? "Nghệ Sĩ" : a
        let rawHandle = channelHandle.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
        let handle = rawHandle.isEmpty ? "kenhcuaban" : rawHandle
        let hook = hookLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosenHook = hook.isEmpty ? (lyrics.first?.text ?? song) : hook

        let title: String
        switch formula {
        case .vietsubFirst:
            let mid = includeTikTokHook ? " | Nhạc Hot TikTok" : ""
            title = "Vietsub | \(song) - \(art)\(mid) | Lyrics Video"
        case .fallInLuv:
            title = "\(song) - \(art) (Lyrics & Vietsub)"
        case .bracketPrefix:
            title = "[Vietsub + Lyrics] \(song) - \(art)"
        case .hookLine:
            let shortHook = chosenHook.count > 44 ? String(chosenHook.prefix(42)) + "…" : chosenHook
            title = "\"\(shortHook)\" | \(song) - \(art) | Vietsub Lyrics"
        case .learnEnglish:
            title = "\(song) - \(art) (Lyrics + Vietsub) | Học Tiếng Anh Qua Bài Hát"
        }

        let songTag = hashtagSlug(song)
        let artTag = hashtagSlug(art)
        let note = feelingNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let lyricBlock = lyrics.prefix(80).map(\.text).joined(separator: "\n")
        let year = Calendar.current.component(.year, from: Date())

        var descLines: [String] = []
        if formula == .vietsubFirst {
            descLines.append("Vietsub | \(song) - \(art) | Lyrics:")
            if !note.isEmpty { descLines.append(note) }
            descLines.append("")
            descLines.append(lyricBlock.isEmpty ? "(Dán lời bài hát tại đây)" : lyricBlock)
        } else {
            descLines.append("\(song) - \(art) | Lyrics + Vietsub")
            if !note.isEmpty {
                descLines.append(note)
            }
            descLines.append("")
            descLines.append("🎤 Nghệ sĩ: \(art) | © \(year)")
            descLines.append("🔔 Đăng ký kênh: https://www.youtube.com/@\(handle)?sub_confirmation=1")
            descLines.append("📱 TikTok: @\(handle)")
            descLines.append("")
            descLines.append("🎶 Lyrics:")
            descLines.append(lyricBlock.isEmpty ? "(Dán lời bài hát tại đây)" : lyricBlock)
        }
        descLines.append("")
        descLines.append("⚠️ Bản quyền âm nhạc thuộc về \(art). Video chỉ nhằm chia sẻ âm nhạc và hỗ trợ học ngoại ngữ. Nếu có vấn đề bản quyền, vui lòng liên hệ kênh @\(handle) để được gỡ ngay.")
        descLines.append("")
        descLines.append("#vietsub #lyrics #lyricsvideo #\(songTag) #\(artTag)\(includeTikTokHook ? " #nhachottiktok #tiktok" : "")")

        let sLow = song.lowercased()
        let aLow = art.lowercased()
        let sAscii = foldASCII(sLow)
        let aAscii = foldASCII(aLow)
        var rawTags = [
            "vietsub \(sLow)",
            "\(sLow) vietsub",
            "\(sLow) lyrics",
            "\(sLow) lyrics vietsub",
            "vietsub \(aLow)",
            "\(aLow) \(sLow) vietsub lyrics",
            "vietsub lyrics \(sLow) \(aLow)",
            "lời dịch \(sLow)",
            "nhạc \(aLow)",
            "vietsub lyrics",
            "lyrics vietsub",
            "lyric video",
            "vietsub",
            handle
        ]
        if includeTikTokHook {
            rawTags.append(contentsOf: ["nhạc hot tiktok", "hot tiktok", "viral tiktok songs"])
        }
        if formula == .learnEnglish {
            rawTags.append(contentsOf: ["học tiếng anh qua bài hát", "english song", "nhạc âu mỹ"])
        }
        if sAscii != sLow { rawTags.append("\(sAscii) vietsub") }
        if aAscii != aLow { rawTags.append("\(aAscii) \(sAscii) lyrics") }

        var seen = Set<String>()
        let uniqueTags = rawTags.filter { t in
            let k = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !k.isEmpty, !seen.contains(k) else { return false }
            seen.insert(k)
            return true
        }

        return VietsubYouTubeMetadata(
            title: title,
            description: descLines.joined(separator: "\n"),
            tags: uniqueTags.joined(separator: ", ")
        )
    }

    private static func foldASCII(_ text: String) -> String {
        text.replacingOccurrences(of: "đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
    }

    private static func hashtagSlug(_ text: String) -> String {
        let folded = foldASCII(text).lowercased()
        let kept = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        let out = String(String.UnicodeScalarView(kept))
        return out.isEmpty ? "music" : out
    }
}
