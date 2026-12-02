import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import LocalAuthentication
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Liquid Metallic Ánh Kim Finishes (Pearl Opal, Liquid Silver, Champagne Gold, Rose Gold)

enum MetallicFinish: String, Codable, CaseIterable, Identifiable, Sendable {
    case pearlOpal
    case liquidSilver
    case champagneGold
    case roseGold
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pearlOpal: return "Ngọc Trai"
        case .liquidSilver: return "Bạc Thủy Ngân"
        case .champagneGold: return "Vàng Sâm-panh"
        case .roseGold: return "Vàng Hồng"
        case .none: return "Phẳng HSB"
        }
    }

    var subtitle: String {
        switch self {
        case .pearlOpal: return "Ánh ngọc trai ngũ sắc tinh khiết"
        case .liquidSilver: return "Bạc satin lấp lánh ánh kim"
        case .champagneGold: return "Lụa vàng champagne sang trọng"
        case .roseGold: return "Hồng ánh kim satin mềm mại"
        case .none: return "Màu nền phẳng theo ma trận HSB"
        }
    }

    var symbol: String {
        switch self {
        case .pearlOpal: return "sparkles"
        case .liquidSilver: return "moon.stars.fill"
        case .champagneGold: return "sun.max.fill"
        case .roseGold: return "heart.circle.fill"
        case .none: return "square.fill"
        }
    }

    var accentHex: String {
        switch self {
        case .pearlOpal: return "5A67D8"
        case .liquidSilver: return "4A5568"
        case .champagneGold: return "8A6524"
        case .roseGold: return "A15056"
        case .none: return "177A94"
        }
    }

    /// High-contrast luminous metallic accent achieving >= 9:1 WCAG AAA contrast on dark metallic canvases.
    var darkAccentHex: String {
        switch self {
        case .pearlOpal: return "AEB9FF"
        case .liquidSilver: return "CBD5E1"
        case .champagneGold: return "F3D289"
        case .roseGold: return "F5B4B8"
        case .none: return "64D2FF"
        }
    }

    var lightStops: (base: String, mid: String, shadow: String, specular: String, iridescence: Float, shimmer: Float) {
        switch self {
        case .pearlOpal:     return ("FAF8FE", "EBE6F8", "D3CBEB", "FFFFFF", 0.88, 0.20)
        case .liquidSilver:  return ("ECEFF4", "C7CEDB", "9AA4B6", "FFFFFF", 0.16, 0.92)
        case .champagneGold: return ("F8EED8", "DEC394", "B6925C", "FFFDF5", 0.14, 0.28)
        case .roseGold:      return ("F9E8E4", "DFB9B4", "B99296", "FFF7EC", 0.38, 0.30)
        case .none:          return ("FFFFFF", "F5F5F7", "E8E8EC", "FFFFFF", 0.0, 0.0)
        }
    }

    var darkStops: (base: String, mid: String, shadow: String, specular: String, iridescence: Float, shimmer: Float) {
        switch self {
        case .pearlOpal:     return ("2B2F48", "1E2034", "11121F", "AEB8F4", 0.92, 0.28)
        case .liquidSilver:  return ("343B48", "222732", "12151C", "D0D8E6", 0.18, 0.95)
        case .champagneGold: return ("403421", "292115", "16110A", "E5C585", 0.18, 0.34)
        case .roseGold:      return ("422B30", "2B1C20", "160E11", "E9B7AE", 0.42, 0.34)
        case .none:          return ("181A20", "14161B", "0E1014", "404552", 0.0, 0.0)
        }
    }

    var previewGradientColors: [Color] {
        let s = lightStops
        return [Color(hex: s.specular), Color(hex: s.base), Color(hex: s.mid), Color(hex: s.shadow)]
    }
}

// MARK: - Home Screen Backdrop Modes & Customizable Frosted Glass (Opacity + Frost)

enum HomeBackdropMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case metallicSilk
    case matrixRain
    case hollowGradient
    case auroraHalo
    case personalPhoto
    case solidHSB

    var id: String { rawValue }

    var title: String {
        switch self {
        case .metallicSilk: return "Ánh Kim"
        case .matrixRain: return "Matrix"
        case .hollowGradient: return "Hollow"
        case .auroraHalo: return "Cực Quang"
        case .personalPhoto: return "Ảnh nền"
        case .solidHSB: return "Màu HSB"
        }
    }

    var symbol: String {
        switch self {
        case .metallicSilk: return "sparkles"
        case .matrixRain: return "chevron.left.forwardslash.chevron.right"
        case .hollowGradient: return "circle.dashed"
        case .auroraHalo: return "moon.stars.fill"
        case .personalPhoto: return "photo.on.rectangle"
        case .solidHSB: return "paintpalette"
        }
    }

    var forcesDarkCanvas: Bool {
        switch self {
        case .matrixRain, .hollowGradient, .auroraHalo, .personalPhoto: return true
        case .metallicSilk, .solidHSB: return false
        }
    }
}

enum GlassFrostLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case clear
    case ultraThin
    case thin
    case regular
    case thick

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clear: return "Trong"
        case .ultraThin: return "Nhẹ"
        case .thin: return "Vừa"
        case .regular: return "Mịn"
        case .thick: return "Dày"
        }
    }

    var material: Material? {
        switch self {
        case .clear: return nil
        case .ultraThin: return .ultraThinMaterial
        case .thin: return .thinMaterial
        case .regular: return .regularMaterial
        case .thick: return .thickMaterial
        }
    }
}

enum GlassTintPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case frostedWhite
    case obsidian
    case iceBlue
    case cyberViolet
    case champagneGold
    case emeraldMist
    case roseQuartz

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Tự động"
        case .frostedWhite: return "Trắng Sương"
        case .obsidian: return "Obsidian"
        case .iceBlue: return "Xanh Băng"
        case .cyberViolet: return "Tím Hollow"
        case .champagneGold: return "Ánh Kim"
        case .emeraldMist: return "Ngọc Lục"
        case .roseQuartz: return "Hồng Khói"
        }
    }

    var hex: String? {
        switch self {
        case .auto: return nil
        case .frostedWhite: return "#FFFFFF"
        case .obsidian: return "#0F131C"
        case .iceBlue: return "#38BDF8"
        case .cyberViolet: return "#8B5CF6"
        case .champagneGold: return "#E5B96B"
        case .emeraldMist: return "#10B981"
        case .roseQuartz: return "#F472B6"
        }
    }

    var swatchHex: String {
        hex ?? "#8ECAE6"
    }
}

enum HomeWallpaperStore {
    private static func folderURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine/CustomHomeArt", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func wallpaperURL() -> URL {
        folderURL().appendingPathComponent("home_wallpaper.jpg")
    }

    static func saveWallpaperData(_ data: Data) {
        try? data.write(to: wallpaperURL(), options: .atomic)
    }

    static func loadWallpaperData() -> Data? {
        try? Data(contentsOf: wallpaperURL())
    }

    static func clearWallpaper() {
        try? FileManager.default.removeItem(at: wallpaperURL())
    }
}

// MARK: - Unified App-Wide UI Style Templates (Cohesive Design Systems)

enum AppUIStyleTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case liquidGlass
    case minimalInk
    case cinemaOLED
    case softNordic
    case hiFiStudio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liquidGlass: return "Kính lỏng"
        case .minimalInk: return "Tối giản"
        case .cinemaOLED: return "Rạp OLED"
        case .softNordic: return "Mềm mại"
        case .hiFiStudio: return "Studio Hi-Fi"
        }
    }

    var symbol: String {
        switch self {
        case .liquidGlass: return "sparkles.rectangle.stack"
        case .minimalInk: return "doc.plaintext"
        case .cinemaOLED: return "tv.inset.filled"
        case .softNordic: return "cloud.fill"
        case .hiFiStudio: return "slider.horizontal.3"
        }
    }

    var cardCornerRadius: CGFloat {
        switch self {
        case .liquidGlass: return 22
        case .minimalInk: return 14
        case .cinemaOLED: return 18
        case .softNordic: return 26
        case .hiFiStudio: return 10
        }
    }

    var controlCornerRadius: CGFloat {
        switch self {
        case .liquidGlass: return 14
        case .minimalInk: return 10
        case .cinemaOLED: return 12
        case .softNordic: return 18
        case .hiFiStudio: return 8
        }
    }

    var displayFontDesign: Font.Design {
        switch self {
        case .liquidGlass: return .default
        case .minimalInk: return .serif
        case .cinemaOLED: return .default
        case .softNordic: return .rounded
        case .hiFiStudio: return .default
        }
    }

    var forcesDarkCanvas: Bool {
        self == .cinemaOLED
    }

    var usesGlassMaterial: Bool {
        self == .liquidGlass
    }

    var borderWidth: CGFloat {
        switch self {
        case .liquidGlass: return 0.75
        case .minimalInk: return 1.0
        case .cinemaOLED: return 0.85
        case .softNordic: return 0.6
        case .hiFiStudio: return 1.15
        }
    }

    var previewSwatches: [String] {
        switch self {
        case .liquidGlass: return ["#EEF2F8", "#D7E4F2", "#1F6E8C"]
        case .minimalInk: return ["#FAF9F6", "#EBE8E1", "#1B1C20"]
        case .cinemaOLED: return ["#07080C", "#161923", "#F5B942"]
        case .softNordic: return ["#F4F2EE", "#E6E2DA", "#4A6B82"]
        case .hiFiStudio: return ["#14161B", "#232732", "#E86A33"]
        }
    }

    var preferredAccentLightHex: String {
        switch self {
        case .liquidGlass: return "177A94"
        case .minimalInk: return "1B1C20"
        case .cinemaOLED: return "8A5C08"
        case .softNordic: return "3E6278"
        case .hiFiStudio: return "B03F12"
        }
    }

    var preferredAccentDarkHex: String {
        switch self {
        case .liquidGlass: return "7DD3FC"
        case .minimalInk: return "F2F2F5"
        case .cinemaOLED: return "F5C451"
        case .softNordic: return "93C5DF"
        case .hiFiStudio: return "FF7A45"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = AppUIStyleTemplate(rawValue: raw) ?? .liquidGlass
    }
}

// MARK: - Theme Store

@MainActor
@Observable
final class ThemeStore {
    var uiTemplate: AppUIStyleTemplate
    var background: HSBColor
    var metallicFinish: MetallicFinish
    var homeBackdropMode: HomeBackdropMode
    var homeEffectPalette: AudioEffectPalette
    var homeWallpaperImage: UIImage?
    var glassOpacity: Double
    var glassFrost: GlassFrostLevel
    var glassTintHex: String?
    var fontScale: Double
    var customFontName: String
    var lyricFontName: String

    init(
        uiTemplate: AppUIStyleTemplate = .liquidGlass,
        background: HSBColor = .snowWhite,
        metallicFinish: MetallicFinish = .pearlOpal,
        homeBackdropMode: HomeBackdropMode = .metallicSilk,
        homeEffectPalette: AudioEffectPalette = .matrixEmerald,
        glassOpacity: Double = 0.58,
        glassFrost: GlassFrostLevel = .ultraThin,
        glassTintHex: String? = nil,
        fontScale: Double = 18,
        customFontName: String = "system-serif",
        lyricFontName: String = "system-sans"
    ) {
        self.uiTemplate = uiTemplate
        self.background = background
        self.metallicFinish = metallicFinish
        self.homeBackdropMode = homeBackdropMode
        self.homeEffectPalette = homeEffectPalette
        self.glassOpacity = min(max(glassOpacity, 0.0), 1.0)
        self.glassFrost = glassFrost
        self.glassTintHex = glassTintHex
        self.fontScale = fontScale
        self.customFontName = customFontName
        self.lyricFontName = lyricFontName
    }

    /// Applies one of the 5 cohesive full-app UI templates so every screen, card, chip & sheet harmonizes instantly.
    func applyUITemplate(_ template: AppUIStyleTemplate) {
        uiTemplate = template
        glassTintHex = nil
        switch template {
        case .liquidGlass:
            metallicFinish = .liquidSilver
            homeBackdropMode = .metallicSilk
            background = .snowWhite
            glassOpacity = 0.58
            glassFrost = .ultraThin
        case .minimalInk:
            metallicFinish = .none
            homeBackdropMode = .solidHSB
            background = HSBColor(baseHex: "#FAF9F6", saturation: 0.02, brightness: 0.98)
            glassOpacity = 0.92
            glassFrost = .clear
        case .cinemaOLED:
            metallicFinish = .none
            homeBackdropMode = .solidHSB
            background = HSBColor(baseHex: "#07080C", saturation: 0.22, brightness: 0.05)
            glassOpacity = 0.78
            glassFrost = .thin
        case .softNordic:
            metallicFinish = .none
            homeBackdropMode = .solidHSB
            background = HSBColor(baseHex: "#F4F2EE", saturation: 0.04, brightness: 0.96)
            glassOpacity = 0.86
            glassFrost = .ultraThin
        case .hiFiStudio:
            metallicFinish = .none
            homeBackdropMode = .solidHSB
            background = HSBColor(baseHex: "#12141A", saturation: 0.16, brightness: 0.10)
            glassOpacity = 0.88
            glassFrost = .clear
        }
    }

    var clampedGlassOpacity: Double { min(max(glassOpacity, 0.0), 1.0) }

    func resolvedGlassTintColor(isDark: Bool) -> Color {
        if let hex = glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty {
            return Color(hex: hex)
        }
        switch uiTemplate {
        case .cinemaOLED:
            return isDark ? Color(hex: "#12151E") : Color(hex: "#FFFFFF")
        case .hiFiStudio:
            return isDark ? Color(hex: "#1A1D26") : Color(hex: "#F2F3F5")
        case .minimalInk:
            return isDark ? Color(hex: "#16171C") : Color(hex: "#FFFFFF")
        case .softNordic:
            return isDark ? Color(hex: "#1B1E26") : Color(hex: "#FBF9F5")
        case .liquidGlass:
            return isDark ? Color(hex: "#0D121B") : Color.white
        }
    }

    var ink: ContrastInk {
        if uiTemplate.forcesDarkCanvas || homeBackdropMode.forcesDarkCanvas { return .light }
        return RelativeLuminance.ink(for: background)
    }

    /// Ink polarity strictly computed from the user's HSB `background` color (used by Novel/Manga/SolidHSB readers).
    var hsbInk: ContrastInk {
        RelativeLuminance.ink(for: background)
    }

    var isDarkHSBCanvas: Bool { hsbInk == .light }

    var hsbInkColor: Color {
        hsbInk == .dark
            ? Color(red: 0x1A / 255.0, green: 0x1B / 255.0, blue: 0x22 / 255.0)
            : Color(red: 0xF5 / 255.0, green: 0xF5 / 255.0, blue: 0xF7 / 255.0)
    }

    var hsbSecondaryInkColor: Color {
        hsbInkColor.opacity(0.74)
    }

    var luminance: Double {
        if uiTemplate.forcesDarkCanvas || homeBackdropMode.forcesDarkCanvas { return 0.05 }
        return RelativeLuminance.luminance(for: background)
    }

    var isDarkCanvas: Bool { ink == .light }
    var cornerSmall: CGFloat { uiTemplate.controlCornerRadius }
    var cornerLarge: CGFloat { min(uiTemplate.cardCornerRadius + 6, 30) }
    var corner: CGFloat { uiTemplate.cardCornerRadius }
    var cardCornerRadius: CGFloat { uiTemplate.cardCornerRadius }
    var controlCornerRadius: CGFloat { uiTemplate.controlCornerRadius }
    var displayFontDesign: Font.Design { uiTemplate.displayFontDesign }
    var defaultPrimaryHex: String { "8ECAE6" }
    var defaultActiveHex: String { "219EBC" }

    /// Light-canvas high-contrast accent (>= 4.8:1 behind white pill labels), harmonized with active UI template.
    var lightFilledAccentHex: String {
        if uiTemplate != .liquidGlass {
            return uiTemplate.preferredAccentLightHex
        }
        return metallicFinish == .none ? "177A94" : metallicFinish.accentHex
    }

    /// Dark-canvas / dark-sheet luminous accent (>= 7:1 contrast on dark surfaces), harmonized with active UI template.
    var darkFilledAccentHex: String {
        if homeBackdropMode == .matrixRain {
            return homeEffectPalette == .albumAuto ? "4ADE80" : homeEffectPalette.tertiaryHex
        }
        if homeBackdropMode == .hollowGradient || homeBackdropMode == .auroraHalo {
            return homeEffectPalette == .albumAuto ? "7DD3FC" : homeEffectPalette.tertiaryHex
        }
        if uiTemplate != .liquidGlass {
            return uiTemplate.preferredAccentDarkHex
        }
        return metallicFinish.darkAccentHex
    }

    /// High-contrast adaptive accent hex matching current canvas polarity.
    var defaultFilledAccentHex: String {
        isDarkCanvas ? darkFilledAccentHex : lightFilledAccentHex
    }

    /// Optimal high-contrast text/icon color rendered ON TOP of `filledAccentColor` backgrounds.
    var filledAccentInkColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0x0D / 255.0, green: 0x11 / 255.0, blue: 0x17 / 255.0, alpha: 1.0)
                : .white
        })
    }

    var backgroundColor: Color {
        let rgb = background.resolvedRGB()
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    var elevatedSurfaceColor: Color {
        let alpha = clampedGlassOpacity
        if let hex = glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty {
            return Color(hex: hex).opacity(0.06 + alpha * 0.54)
        }
        switch uiTemplate {
        case .cinemaOLED:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x15 / 255.0, green: 0x18 / 255.0, blue: 0x22 / 255.0, alpha: 1.0)
                    : UIColor(red: 0xF2 / 255.0, green: 0xF3 / 255.0, blue: 0xF6 / 255.0, alpha: 1.0)
            })
        case .hiFiStudio:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x1B / 255.0, green: 0x1F / 255.0, blue: 0x29 / 255.0, alpha: 1.0)
                    : UIColor(red: 0xEA / 255.0, green: 0xEC / 255.0, blue: 0xEF / 255.0, alpha: 1.0)
            })
        case .minimalInk:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x18 / 255.0, green: 0x19 / 255.0, blue: 0x1E / 255.0, alpha: 1.0)
                    : UIColor(red: 0xF2 / 255.0, green: 0xF0 / 255.0, blue: 0xEB / 255.0, alpha: 1.0)
            })
        case .softNordic:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x1F / 255.0, green: 0x23 / 255.0, blue: 0x2D / 255.0, alpha: 1.0)
                    : UIColor(red: 0xEC / 255.0, green: 0xE9 / 255.0, blue: 0xE2 / 255.0, alpha: 1.0)
            })
        case .liquidGlass:
            let bgRGB = background.elevatedSurfaceRGB()
            let metallic = (metallicFinish != .none || homeBackdropMode == .metallicSilk)
            return Color(uiColor: UIColor { traits in
                if traits.userInterfaceStyle == .dark {
                    return UIColor(white: 1.0, alpha: 0.03 + alpha * 0.24)
                }
                if metallic {
                    return UIColor(white: 1.0, alpha: 0.08 + alpha * 0.72)
                }
                return UIColor(red: bgRGB.r, green: bgRGB.g, blue: bgRGB.b, alpha: 0.10 + alpha * 0.85)
            })
        }
    }

    // MARK: - Unified Semantic Tokens for Sheets, Chips, Buttons & Status (Zero Color Clash!)

    /// Unified neutral fill for EVERY unselected chip/tile/secondary button in sheets & canvases.
    var chipUnselectedFill: Color {
        let tpl = uiTemplate
        return Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch tpl {
            case .cinemaOLED:
                return dark
                    ? UIColor(red: 0.11, green: 0.125, blue: 0.165, alpha: 1.0)
                    : UIColor(white: 0.0, alpha: 0.06)
            case .hiFiStudio:
                return dark
                    ? UIColor(red: 0.14, green: 0.155, blue: 0.20, alpha: 1.0)
                    : UIColor(red: 0.92, green: 0.93, blue: 0.95, alpha: 1.0)
            case .minimalInk:
                return dark
                    ? UIColor(white: 1.0, alpha: 0.08)
                    : UIColor(white: 0.0, alpha: 0.05)
            case .softNordic:
                return dark
                    ? UIColor(red: 0.16, green: 0.18, blue: 0.22, alpha: 1.0)
                    : UIColor(red: 0.92, green: 0.91, blue: 0.88, alpha: 1.0)
            case .liquidGlass:
                return dark
                    ? UIColor(white: 1.0, alpha: 0.10)
                    : UIColor(white: 0.0, alpha: 0.06)
            }
        })
    }

    var chipUnselectedInk: Color {
        Color.primary
    }

    var chipSelectedFill: Color { filledAccentColor }
    var chipSelectedInk: Color { filledAccentInkColor }

    var chipBorderColor: Color {
        let tpl = uiTemplate
        return Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch tpl {
            case .minimalInk, .hiFiStudio:
                return dark ? UIColor(white: 1.0, alpha: 0.16) : UIColor(white: 0.0, alpha: 0.12)
            case .cinemaOLED:
                return dark ? UIColor(white: 1.0, alpha: 0.11) : UIColor(white: 0.0, alpha: 0.08)
            default:
                return dark ? UIColor(white: 1.0, alpha: 0.10) : UIColor(white: 0.0, alpha: 0.07)
            }
        })
    }

    var surfaceCardFill: Color {
        let tpl = uiTemplate
        return Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch tpl {
            case .cinemaOLED:
                return dark
                    ? UIColor(red: 0.085, green: 0.095, blue: 0.13, alpha: 1.0)
                    : UIColor(white: 0.0, alpha: 0.045)
            case .hiFiStudio:
                return dark
                    ? UIColor(red: 0.11, green: 0.125, blue: 0.16, alpha: 1.0)
                    : UIColor(red: 0.95, green: 0.955, blue: 0.965, alpha: 1.0)
            case .minimalInk:
                return dark
                    ? UIColor(white: 1.0, alpha: 0.055)
                    : UIColor(white: 0.0, alpha: 0.035)
            case .softNordic:
                return dark
                    ? UIColor(red: 0.13, green: 0.145, blue: 0.18, alpha: 1.0)
                    : UIColor(red: 0.955, green: 0.945, blue: 0.925, alpha: 1.0)
            case .liquidGlass:
                return dark
                    ? UIColor(white: 1.0, alpha: 0.075)
                    : UIColor(white: 0.0, alpha: 0.045)
            }
        })
    }

    var successColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.29, green: 0.87, blue: 0.50, alpha: 1.0)
                : UIColor(red: 0.07, green: 0.50, blue: 0.26, alpha: 1.0)
        })
    }

    var warningColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.98, green: 0.72, blue: 0.28, alpha: 1.0)
                : UIColor(red: 0.66, green: 0.34, blue: 0.02, alpha: 1.0)
        })
    }

    var warningInkColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0x0B / 255.0, green: 0x11 / 255.0, blue: 0x1A / 255.0, alpha: 1.0)
                : UIColor.white
        })
    }

    var destructiveColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.98, green: 0.42, blue: 0.42, alpha: 1.0)
                : UIColor(red: 0.80, green: 0.18, blue: 0.20, alpha: 1.0)
        })
    }

    /// Trait-aware primary ink: automatically adapts to dark player drawers and dark/light custom source overrides!
    var inkColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0xF5 / 255.0, green: 0xF5 / 255.0, blue: 0xF7 / 255.0, alpha: 1.0)
                : UIColor(red: 0x1A / 255.0, green: 0x1B / 255.0, blue: 0x22 / 255.0, alpha: 1.0)
        })
    }

    /// Secondary ink raised to 0.74 opacity so it remains legible even on rich metallic satin folds.
    var secondaryInkColor: Color {
        inkColor.opacity(0.74)
    }

    /// Refined subtle hairline border — adapts to local light/dark polarity.
    var hairlineBorderColor: Color {
        let alpha = clampedGlassOpacity
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1.0, alpha: 0.08 + alpha * 0.10)
                : UIColor(white: 0.0, alpha: 0.06 + alpha * 0.05)
        })
    }

    var primaryColor: Color {
        if uiTemplate != .liquidGlass {
            return filledAccentColor.opacity(0.24)
        }
        let rgb = HexColor.parse(metallicFinish == .none ? defaultPrimaryHex : metallicFinish.lightStops.mid)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    var activeColor: Color {
        filledAccentColor
    }

    /// Trait-aware dynamic accent: guarantees >= 4.8:1 on Light sheets/canvases AND >= 7:1 on Dark sheets/player drawers!
    var filledAccentColor: Color {
        let lightRGB = HexColor.parse(lightFilledAccentHex)
        let darkRGB = HexColor.parse(darkFilledAccentHex)
        return Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? darkRGB : lightRGB
            return UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
        })
    }

    var metallicSheenGradient: LinearGradient {
        let stops = isDarkCanvas ? metallicFinish.darkStops : metallicFinish.lightStops
        return LinearGradient(
            colors: [
                Color(hex: stops.specular).opacity(isDarkCanvas ? 0.34 : 0.72),
                Color(hex: stops.mid).opacity(isDarkCanvas ? 0.16 : 0.32),
                Color(hex: stops.specular).opacity(isDarkCanvas ? 0.24 : 0.56)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func selectPaletteHex(_ hex: String) {
        if let swatch = Palette12.swatch(for: hex) {
            background = HSBColor(
                baseHex: swatch.hex,
                saturation: swatch.defaultSaturation,
                brightness: swatch.defaultBrightness
            )
        } else {
            background.baseHex = hex
        }
    }

    func loadSavedHomeWallpaperAsync() {
        Task.detached(priority: .userInitiated) {
            guard let data = HomeWallpaperStore.loadWallpaperData(),
                  let img = UIImage(data: data) else { return }
            await MainActor.run {
                self.homeWallpaperImage = img
            }
        }
    }
}

// MARK: - Haptics

enum HapticTap {
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: - Native iOS Interactive Pop Gesture Enabler (Restores Left-Edge Swipe Back)

struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PopEnablerController {
        PopEnablerController()
    }
    func updateUIViewController(_ uiViewController: PopEnablerController, context: Context) {}
}

final class PopEnablerController: UIViewController, UIGestureRecognizerDelegate {
    private weak var previousDelegate: UIGestureRecognizerDelegate?
    private weak var attachedNavigationController: UINavigationController?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        enablePop()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        enablePop()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        restorePopDelegate()
    }

    private func enablePop() {
        guard let nav = navigationController, let pop = nav.interactivePopGestureRecognizer else { return }
        if pop.delegate !== self {
            previousDelegate = pop.delegate
            attachedNavigationController = nav
        }
        pop.isEnabled = true
        pop.delegate = self
    }

    private func restorePopDelegate() {
        guard let nav = attachedNavigationController ?? navigationController,
              let pop = nav.interactivePopGestureRecognizer,
              pop.delegate === self else { return }
        pop.delegate = previousDelegate
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        (navigationController?.viewControllers.count ?? 0) > 1
    }
}

extension View {
    /// Preserves iOS's native left-edge Interactive Pop Back gesture even when the system navigation bar is hidden.
    func enableInteractivePopBack() -> some View {
        background(InteractivePopEnabler().frame(width: 0, height: 0))
    }
}

/// Reusable inline feedback strip for standard SwiftUI `.sheet` modals so HUD & persistent error messages
/// are never obscured behind a presented sheet.
struct SheetFeedbackBanner: View {
    @Environment(AppModel.self) private var app

    var body: some View {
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
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(app.theme.warningColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
        } else if let hud = app.hudMessage {
            Text(hud)
                .font(.footnote.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .liquidGlassCapsule()
        }
    }
}

// MARK: - Fluid 120fps ProMotion Choreography & Tactile Interaction System

enum MeineMotion {
    static let revealCurve = Animation.spring(response: 0.48, dampingFraction: 0.84, blendDuration: 0.08)
    static let quickState = Animation.spring(response: 0.30, dampingFraction: 0.84)
    static let drawerSpring = Animation.spring(response: 0.36, dampingFraction: 0.84)
    static let pillSpring = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let cardPress = Animation.spring(response: 0.22, dampingFraction: 0.76)
    static let reducedFade = Animation.easeOut(duration: 0.16)

    static func staggerDelay(for index: Int) -> Double {
        min(Double(max(0, index)) * 0.045, 0.24)
    }
}

/// Tactile iOS card/row press button style with crisp spring scale feedback (feels alive at 120Hz).
struct TactileCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var pressScale: CGFloat = 0.975

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect((configuration.isPressed && !reduceMotion) ? pressScale : 1.0)
            .opacity(configuration.isPressed ? 0.90 : 1.0)
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.cardPress, value: configuration.isPressed)
    }
}

/// Crisp, GPU-friendly progressive entrance choreography (zero expensive offscreen blur passes).
struct ProgressiveRevealModifier: ViewModifier {
    var index: Int
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    func body(content: Content) -> some View {
        let shown = active && revealed
        content
            .opacity(shown ? 1 : 0)
            .offset(y: (shown || reduceMotion) ? 0 : 14)
            .scaleEffect((shown || reduceMotion) ? 1.0 : 0.97, anchor: .top)
            .task(id: active) {
                guard active else {
                    revealed = false
                    return
                }
                guard !revealed else { return }
                let delaySec = reduceMotion ? 0.01 : (0.02 + MeineMotion.staggerDelay(for: index))
                try? await Task.sleep(nanoseconds: UInt64(delaySec * 1_000_000_000))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.revealCurve) {
                    revealed = true
                }
            }
    }
}

/// Silky 120fps GPU-only scroll depth reveal (uses transform + opacity ONLY — zero per-frame Gaussian blur lag!).
struct ScrollRevealModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let reduced = reduceMotion
        content.scrollTransition(
            .interactive(timingCurve: .easeOut).threshold(.visible(0.18)),
            axis: .vertical
        ) { view, phase in
            if reduced || phase.isIdentity {
                return view
                    .opacity(1.0)
                    .scaleEffect(1.0, anchor: .center)
                    .offset(y: 0.0)
            } else if phase == .bottomTrailing {
                let p = min(max(phase.value, 0.0), 1.0)
                return view
                    .opacity(1.0 - p * 0.65)
                    .scaleEffect(CGFloat(1.0 - p * 0.045), anchor: .center)
                    .offset(y: CGFloat(p * 20.0))
            } else {
                let p = min(max(-phase.value, 0.0), 1.0)
                return view
                    .opacity(1.0 - p * 0.25)
                    .scaleEffect(CGFloat(1.0 - p * 0.02), anchor: .center)
                    .offset(y: CGFloat(-p * 6.0))
            }
        }
    }
}

// MARK: - GPU Home Canvas Backdrops (Ánh Kim, Matrix Rain, Hollow Gradient, Aurora, Personal Photo, HSB)

struct MetallicSilkBackdropView: View {
    var finish: MetallicFinish
    var dark: Bool = false
    var animated: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate = Date()

    var body: some View {
        let stops = dark ? finish.darkStops : finish.lightStops
        let baseCol = Color(hex: stops.base)
        let midCol = Color(hex: stops.mid)
        let shadowCol = Color(hex: stops.shadow)
        let specCol = Color(hex: stops.specular)

        if reduceMotion || !animated {
            LinearGradient(
                colors: [specCol.opacity(0.96), baseCol, midCol, shadowCol],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                GeometryReader { geo in
                    Rectangle()
                        .fill(baseCol)
                        .colorEffect(
                            ShaderLibrary.meineMetallicSilk(
                                .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                .float(elapsed),
                                .color(baseCol),
                                .color(midCol),
                                .color(shadowCol),
                                .color(specCol),
                                .float(stops.iridescence),
                                .float(stops.shimmer)
                            )
                        )
                }
            }
            .ignoresSafeArea()
        }
    }
}

/// Full-bleed adaptive Home & App Canvas: supports Liquid Metallic Silk, Matrix Rain, Hollow Gradient, Aurora, Personal Wallpaper & HSB!
struct MetallicCanvasBackground: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var animated: Bool = true
    @State private var startDate = Date()

    private var paletteTri: (Color, Color, Color) {
        let p = app.theme.homeEffectPalette
        return (Color(hex: p.primaryHex), Color(hex: p.secondaryHex), Color(hex: p.tertiaryHex))
    }

    var body: some View {
        Group {
            switch app.theme.homeBackdropMode {
            case .solidHSB:
                ((app.theme.uiTemplate.forcesDarkCanvas && !app.theme.isDarkHSBCanvas)
                    ? Color(hex: "#07080C")
                    : app.theme.backgroundColor)
                    .ignoresSafeArea()

            case .metallicSilk:
                if app.theme.metallicFinish == .none {
                    ((app.theme.uiTemplate.forcesDarkCanvas && !app.theme.isDarkHSBCanvas)
                        ? Color(hex: "#07080C")
                        : app.theme.backgroundColor)
                        .ignoresSafeArea()
                } else {
                    ZStack {
                        MetallicSilkBackdropView(
                            finish: app.theme.metallicFinish,
                            dark: app.theme.isDarkCanvas,
                            animated: animated
                        )
                        LinearGradient(
                            colors: app.theme.isDarkCanvas
                                ? [Color.black.opacity(0.14), Color.clear, Color.black.opacity(0.18)]
                                : [Color.white.opacity(0.10), Color.clear, Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()
                    }
                }

            case .matrixRain:
                let pal = app.theme.homeEffectPalette
                let headCol = pal == .albumAuto ? Color(hex: "#B7FFCF") : Color(hex: pal.tertiaryHex)
                let trailCol = pal == .albumAuto ? Color(hex: "#00E65A") : Color(hex: pal.primaryHex)
                if reduceMotion || !animated {
                    LinearGradient(
                        colors: [Color(hex: "#030B06"), trailCol.opacity(0.24), Color(hex: "#020604")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                } else {
                    GeometryReader { geo in
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                            let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                            Rectangle()
                                .fill(.black)
                                .colorEffect(
                                    ShaderLibrary.meineMatrixRain(
                                        .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                        .float(elapsed),
                                        .color(headCol),
                                        .color(trailCol)
                                    )
                                )
                        }
                    }
                    .ignoresSafeArea()
                }

            case .hollowGradient:
                let (c0, c1, c2) = paletteTri
                if reduceMotion || !animated {
                    ZStack {
                        Color(hex: "#05070E")
                        RadialGradient(
                            colors: [Color.clear, c0.opacity(0.35), c1.opacity(0.45)],
                            center: .center,
                            startRadius: 80,
                            endRadius: 340
                        )
                    }
                    .ignoresSafeArea()
                } else {
                    GeometryReader { geo in
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                            let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                            Rectangle()
                                .fill(.black)
                                .colorEffect(
                                    ShaderLibrary.meineHollowGradient(
                                        .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                        .float(elapsed),
                                        .color(c0),
                                        .color(c1),
                                        .color(c2)
                                    )
                                )
                        }
                    }
                    .ignoresSafeArea()
                }

            case .auroraHalo:
                let (c0, c1, c2) = paletteTri
                if reduceMotion || !animated {
                    LinearGradient(
                        colors: [Color(hex: "#060914"), c0.opacity(0.35), Color(hex: "#05070E")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                } else {
                    GeometryReader { geo in
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                            let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                            Rectangle()
                                .fill(.black)
                                .colorEffect(
                                    ShaderLibrary.meineAuroraHalo(
                                        .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                        .float(elapsed),
                                        .color(c0),
                                        .color(c1),
                                        .color(c2)
                                    )
                                )
                        }
                    }
                    .ignoresSafeArea()
                }

            case .personalPhoto:
                ZStack {
                    if let wallpaper = app.theme.homeWallpaperImage {
                        Color.clear
                            .overlay {
                                Image(uiImage: wallpaper)
                                    .resizable()
                                    .scaledToFill()
                            }
                            .clipped()
                        LinearGradient(
                            colors: [Color.black.opacity(0.32), Color.black.opacity(0.24), Color.black.opacity(0.46)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } else {
                        LinearGradient(
                            colors: [Color(hex: "#162030"), Color(hex: "#0A0F18")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(false)
    }
}

struct MetallicFinishPickerView: View {
    @Binding var selection: MetallicFinish
    var onChange: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chất liệu nền")
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(MetallicFinish.allCases) { finish in
                        let picked = selection == finish
                        let accent = Color(hex: colorScheme == .dark ? finish.darkAccentHex : finish.accentHex)
                        Button {
                            HapticTap.selection()
                            selection = finish
                            onChange?()
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: finish.previewGradientColors,
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 62, height: 48)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(
                                                    picked ? accent : Color.primary.opacity(0.14),
                                                    lineWidth: picked ? 2.2 : 0.75
                                                )
                                        )
                                        .shadow(color: accent.opacity(picked ? 0.24 : 0.06), radius: 6, y: 2)
                                    if finish == .pearlOpal {
                                        LinearGradient(
                                            colors: [Color(hex: "#E6C7FF").opacity(0.35), .clear, Color(hex: "#B5EEFF").opacity(0.35)],
                                            startPoint: .bottomLeading,
                                            endPoint: .topTrailing
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                        .frame(width: 62, height: 48)
                                    }
                                    if picked {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(accent)
                                            .background(Circle().fill(colorScheme == .dark ? Color(hex: "#0D1117") : .white).padding(2))
                                    }
                                }
                                Text(finish.title)
                                    .font(.caption2.weight(picked ? .bold : .medium))
                                    .foregroundStyle(picked ? accent : .primary)
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 68, minHeight: 68)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(finish.title)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

/// Visual 5-template App UI Style Picker — switches the entire app's surfaces, corner geometry, typography & accent cohesively.
struct AppUITemplatePickerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onSelect: ((AppUIStyleTemplate) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Phong cách giao diện")
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AppUIStyleTemplate.allCases) { tpl in
                        let picked = app.theme.uiTemplate == tpl
                        let c0 = Color(hex: tpl.previewSwatches[0])
                        let c1 = Color(hex: tpl.previewSwatches[1])
                        let c2 = Color(hex: tpl.previewSwatches[2])
                        Button {
                            HapticTap.selection()
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                app.theme.applyUITemplate(tpl)
                            }
                            app.persistSoon()
                            onSelect?(tpl)
                        } label: {
                            VStack(spacing: 7) {
                                ZStack(alignment: .bottomLeading) {
                                    RoundedRectangle(cornerRadius: min(tpl.cardCornerRadius, 18), style: .continuous)
                                        .fill(c0)
                                        .overlay(
                                            VStack(spacing: 5) {
                                                RoundedRectangle(cornerRadius: max(4, tpl.controlCornerRadius * 0.5), style: .continuous)
                                                    .fill(c1)
                                                    .frame(height: 22)
                                                HStack(spacing: 4) {
                                                    RoundedRectangle(cornerRadius: max(3, tpl.controlCornerRadius * 0.4), style: .continuous)
                                                        .fill(c2)
                                                        .frame(width: 26, height: 10)
                                                    RoundedRectangle(cornerRadius: max(3, tpl.controlCornerRadius * 0.4), style: .continuous)
                                                        .fill(c1)
                                                        .frame(height: 10)
                                                }
                                            }
                                            .padding(8)
                                        )
                                        .frame(width: 82, height: 54)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: min(tpl.cardCornerRadius, 18), style: .continuous)
                                                .strokeBorder(
                                                    picked ? app.theme.filledAccentColor : Color.primary.opacity(0.16),
                                                    lineWidth: picked ? 2.2 : 0.8
                                                )
                                        )
                                    if picked {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .background(Circle().fill(app.theme.filledAccentInkColor).padding(1))
                                            .padding(4)
                                    }
                                }
                                Text(tpl.title)
                                    .font(.caption2.weight(picked ? .bold : .medium))
                                    .foregroundStyle(picked ? app.theme.filledAccentColor : .primary)
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 82, minHeight: 74)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tpl.title)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

/// Unified button visual roles eliminating mismatched iOS 26 bordered capsules across all drawers and screens.
enum MeineButtonRole: Sendable, Equatable {
    case primary
    case secondary
    case subtle
    case destructive
}

/// Single cohesive ButtonStyle honoring the active `AppUIStyleTemplate` corner radius, neutral surfaces,
/// high-contrast ink, 44pt touch target floor, single-line scaling, and `accessibilityReduceMotion`.
struct MeineButtonStyle: ButtonStyle {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    var role: MeineButtonRole = .secondary
    var fullWidth: Bool = true
    var compact: Bool = false
    var customFill: Color? = nil
    var customInk: Color? = nil

    init(
        _ role: MeineButtonRole = .secondary,
        fullWidth: Bool = true,
        compact: Bool = false,
        fill: Color? = nil,
        ink: Color? = nil
    ) {
        self.role = role
        self.fullWidth = fullWidth
        self.compact = compact
        self.customFill = fill
        self.customInk = ink
    }

    func makeBody(configuration: Configuration) -> some View {
        let radius = app?.theme.controlCornerRadius ?? 12
        let borderWidth = app?.theme.uiTemplate.borderWidth ?? 0.65
        let primaryFill = app?.theme.filledAccentColor ?? Color(hex: "#177A94")
        let primaryInk = app?.theme.filledAccentInkColor ?? .white
        let neutralFill = app?.theme.chipUnselectedFill ?? Color.primary.opacity(0.06)
        let subtleFill = app?.theme.surfaceCardFill ?? Color.primary.opacity(0.045)
        let neutralBorder = app?.theme.chipBorderColor ?? Color.primary.opacity(0.09)
        let destructive = app?.theme.destructiveColor ?? Color.red

        let fill: Color = {
            if let customFill { return customFill }
            switch role {
            case .primary: return primaryFill
            case .secondary: return neutralFill
            case .subtle: return subtleFill
            case .destructive: return destructive.opacity(0.12)
            }
        }()

        let ink: Color = {
            if let customInk { return customInk }
            switch role {
            case .primary: return primaryInk
            case .secondary: return Color.primary
            case .subtle: return primaryFill
            case .destructive: return destructive
            }
        }()

        let stroke: Color = {
            switch role {
            case .primary: return Color.clear
            case .secondary: return neutralBorder
            case .subtle: return neutralBorder
            case .destructive: return destructive.opacity(0.28)
            }
        }()

        configuration.label
            .font((compact ? Font.caption : Font.subheadline).weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .foregroundStyle(ink)
            .padding(.horizontal, compact ? 12 : 14)
            .frame(minWidth: 44, maxWidth: fullWidth ? .infinity : nil, minHeight: compact ? 40 : 44)
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(stroke, lineWidth: role == .primary ? 0 : borderWidth)
            )
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.84 : 1.0) : 0.45)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Unified semantic choice chip honoring active `AppUIStyleTemplate` geometry & colors (zero color clash across drawers).
struct MeineChoiceChip: View {
    @Environment(AppModel.self) private var app
    var title: String
    var systemImage: String? = nil
    var isSelected: Bool
    var fullWidth: Bool = false
    var action: () -> Void

    var body: some View {
        let radius = app.theme.controlCornerRadius
        Button {
            HapticTap.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                if let systemImage, !systemImage.isEmpty {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.caption.weight(isSelected ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(isSelected ? app.theme.chipSelectedInk : app.theme.chipUnselectedInk)
            .padding(.horizontal, 13)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .background(
                isSelected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.clear : app.theme.chipBorderColor,
                        lineWidth: app.theme.uiTemplate.borderWidth
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Unified semantic action button (primary / secondary / destructive) backed by `MeineButtonStyle`.
struct MeineActionButton: View {
    var title: String
    var systemImage: String? = nil
    var prominent: Bool = false
    var destructive: Bool = false
    var fullWidth: Bool = true
    var action: () -> Void

    var body: some View {
        let role: MeineButtonRole = destructive ? .destructive : (prominent ? .primary : .secondary)
        Button {
            HapticTap.light()
            action()
        } label: {
            HStack(spacing: 6) {
                if let systemImage, !systemImage.isEmpty {
                    Image(systemName: systemImage)
                        .font(.subheadline.weight(.semibold))
                }
                Text(title)
            }
        }
        .buttonStyle(MeineButtonStyle(role, fullWidth: fullWidth))
    }
}

/// Subtle pill label (reserved strictly for source-authored badges).
struct XyrisEyebrowPill: View {
    var text: String
    var isLive: Bool = false
    var accent: Color = Color(hex: "#219EBC")

    var body: some View {
        HStack(spacing: 6) {
            if isLive {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(accent.opacity(0.20), lineWidth: 0.6))
    }
}

/// Clean minimalist section header.
struct XyrisSectionHeader: View {
    var indexLabel: String? = nil
    var title: String
    var subtitle: String? = nil
    var accent: Color = Color(hex: "#177A94")
    var ink: Color = .primary
    var secondaryInk: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(ink)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
            }
        }
    }
}

/// Dynamic card modifier honoring BOTH active `AppUIStyleTemplate` AND user-tuned Glass Opacity / Frost / Tint!
private struct LiquidGlassCardModifier: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat
    var border: Color

    func body(content: Content) -> some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let resolvedRadius: CGFloat = {
            if cornerRadius == 22 { return tpl.cardCornerRadius }
            if tpl == .hiFiStudio { return min(cornerRadius, 12) }
            if tpl == .minimalInk { return min(cornerRadius, 16) }
            return cornerRadius
        }()
        let opacity = app?.theme.clampedGlassOpacity ?? 0.58
        let frost = app?.theme.glassFrost ?? .ultraThin
        let dark = colorScheme == .dark
        let customHex = app?.theme.glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomTint = customHex?.isEmpty == false
        let baseTint: Color = app?.theme.resolvedGlassTintColor(isDark: dark)
            ?? (dark ? Color(hex: "#0D121B") : Color.white)

        let fillAlpha: Double = {
            if tpl != .liquidGlass && !hasCustomTint {
                return tpl == .cinemaOLED ? 0.94 : (tpl == .minimalInk ? 0.96 : 0.92)
            }
            if opacity <= 0.01 { return 0.0 }
            if hasCustomTint {
                return opacity * (dark ? 0.68 : 0.62)
            }
            return dark ? (opacity * 0.78) : (opacity * 0.86)
        }()
        let materialAlpha: Double = (tpl.usesGlassMaterial && frost.material != nil && opacity >= 0.08) ? min(1.0, opacity) : 0.0
        let edgeHighlight: Color = hasCustomTint
            ? baseTint.opacity(0.22 + opacity * 0.42)
            : (dark ? Color.white.opacity(0.10 + opacity * 0.14) : Color.black.opacity(tpl == .minimalInk || tpl == .hiFiStudio ? 0.10 : 0.05))
        let shape = RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)

        content
            .background {
                ZStack {
                    if let mat = frost.material, materialAlpha > 0.01 {
                        shape
                            .fill(mat)
                            .opacity(materialAlpha)
                    }
                    if fillAlpha > 0.005 {
                        shape.fill(baseTint.opacity(fillAlpha))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [edgeHighlight, border.opacity(0.45 + opacity * 0.30), edgeHighlight.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: hasCustomTint ? 0.9 : tpl.borderWidth
                )
            )
            .shadow(
                color: tpl == .softNordic ? Color.black.opacity(dark ? 0.24 : 0.06) : .clear,
                radius: tpl == .softNordic ? 12 : 0,
                y: tpl == .softNordic ? 4 : 0
            )
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.colorScheme) private var colorScheme
    var border: Color

    func body(content: Content) -> some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let opacity = app?.theme.clampedGlassOpacity ?? 0.58
        let frost = app?.theme.glassFrost ?? .ultraThin
        let dark = colorScheme == .dark
        let customHex = app?.theme.glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomTint = customHex?.isEmpty == false
        let baseTint: Color = app?.theme.resolvedGlassTintColor(isDark: dark)
            ?? (dark ? Color(hex: "#0D121B") : Color.white)

        let fillAlpha: Double = {
            if tpl != .liquidGlass && !hasCustomTint {
                return tpl == .cinemaOLED ? 0.92 : 0.94
            }
            if opacity <= 0.01 { return 0.0 }
            if hasCustomTint {
                return opacity * (dark ? 0.70 : 0.64)
            }
            return dark ? (opacity * 0.80) : (opacity * 0.88)
        }()
        let materialAlpha: Double = (tpl.usesGlassMaterial && frost.material != nil && opacity >= 0.08) ? min(1.0, opacity) : 0.0
        let edgeHighlight: Color = hasCustomTint
            ? baseTint.opacity(0.24 + opacity * 0.42)
            : (dark ? Color.white.opacity(0.12 + opacity * 0.14) : Color.black.opacity(tpl == .minimalInk || tpl == .hiFiStudio ? 0.11 : 0.06))

        content
            .background {
                ZStack {
                    if let mat = frost.material, materialAlpha > 0.01 {
                        Capsule()
                            .fill(mat)
                            .opacity(materialAlpha)
                    }
                    if fillAlpha > 0.005 {
                        Capsule().fill(baseTint.opacity(fillAlpha))
                    }
                }
            }
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [edgeHighlight, border.opacity(0.45 + opacity * 0.30), edgeHighlight.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: hasCustomTint ? 0.9 : tpl.borderWidth
                )
            )
    }
}

extension View {
    func progressiveReveal(index: Int = 0, active: Bool = true) -> some View {
        modifier(ProgressiveRevealModifier(index: index, active: active))
    }

    func scrollReveal() -> some View {
        modifier(ScrollRevealModifier())
    }

    /// Combines crisp entrance reveal with lightweight GPU scroll depth transition.
    @ViewBuilder
    func catalogReveal(index: Int, aboveFold: Int = 6) -> some View {
        if index < aboveFold {
            modifier(ProgressiveRevealModifier(index: index, active: true))
                .modifier(ScrollRevealModifier())
        } else {
            modifier(ScrollRevealModifier())
        }
    }

    func liquidGlassCard(cornerRadius: CGFloat = 22, border: Color = .primary.opacity(0.08)) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, border: border))
    }

    func liquidGlassCapsule(border: Color = .primary.opacity(0.08)) -> some View {
        modifier(LiquidGlassCapsuleModifier(border: border))
    }
}

// MARK: - Icon-First Button with Liquid Glass Tooltip (HIG 44x44pt, Theme-Cohesive Accent)

struct IconButton: View {
    var systemName: String
    var tooltip: String
    var isActive: Bool = false
    var hierarchical: Bool = true
    var activeColor: Color? = nil
    var action: () -> Void

    @State private var showTip = false
    @State private var suppressNextTap = false
    @State private var tipDismissTask: Task<Void, Never>?
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let resolvedActive = activeColor ?? app?.theme.filledAccentColor ?? Color(hex: "#219EBC")
        Button {
            if suppressNextTap {
                suppressNextTap = false
                return
            }
            HapticTap.light()
            action()
        } label: {
            Image(systemName: systemName)
                .symbolRenderingMode(isActive ? .palette : (hierarchical ? .hierarchical : .monochrome))
                .foregroundStyle(isActive ? AnyShapeStyle(resolvedActive) : AnyShapeStyle(.primary))
                .font(.title3.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileIconButtonStyle(reduceMotion: reduceMotion))
        .accessibilityLabel(tooltip)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                suppressNextTap = true
                HapticTap.selection()
                presentTooltip()
            }
        )
        .popover(isPresented: $showTip, arrowEdge: .bottom) {
            Text(tooltip)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(.ultraThinMaterial)
        }
    }

    private func presentTooltip() {
        tipDismissTask?.cancel()
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
            showTip = true
        }
        let reduced = reduceMotion
        tipDismissTask = Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(reduced ? MeineMotion.reducedFade : MeineMotion.quickState) { showTip = false }
            }
        }
    }
}

private struct TactileIconButtonStyle: ButtonStyle {
    var reduceMotion: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.90 : 1.0)
            .opacity(configuration.isPressed ? 0.72 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// MARK: - Contextual Drawer (Honors App UI Style Template & Clears Drag Indicator)

struct GlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.background(.ultraThinMaterial)
    }
}

extension View {
    func contextualDrawer<C: View>(
        isPresented: Binding<Bool>,
        detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder content: @escaping () -> C
    ) -> some View {
        sheet(isPresented: isPresented) {
            DrawerChrome(content: content)
                .presentationDetents(detents)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(.ultraThinMaterial)
        }
    }
}

struct DrawerChrome<C: View>: View {
    @Environment(AppModel.self) private var app
    @ViewBuilder var content: () -> C

    var body: some View {
        VStack(spacing: 0) {
            // Permanent drag-indicator clearance so scrolled content never touches the top handle
            Color.clear.frame(height: 14)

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
                    .accessibilityLabel("Đóng")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(app.theme.warningColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            } else if let hud = app.hudMessage {
                Text(hud)
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                    .padding(.bottom, 6)
            }

            ScrollView {
                content()
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .preferredColorScheme(app.theme.uiTemplate == .cinemaOLED ? .dark : nil)
    }
}

// MARK: - Cached Cover Artwork Loader (Backed by LRUDiskCache)

struct CachedCoverImage: View {
    var urlString: String?
    var fallbackSymbol: String = "photo"
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .transition(.opacity)
            } else if !fallbackSymbol.isEmpty {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.white.opacity(0.90))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
        .animation(.easeOut(duration: 0.28), value: image != nil)
        .task(id: urlString) {
            await load()
        }
    }

    private func load() async {
        guard let urlString, let url = MediaLocator.url(for: urlString) else {
            image = nil
            return
        }
        if url.isFileURL {
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { return nil }
                return UIImage(data: data)
            }.value
            if !Task.isCancelled, let loaded {
                image = loaded
            }
            return
        }
        let key = "cover:\(url.absoluteString.hashValue)"
        if let cached = await LRUDiskCache.shared.get(key: key), let img = UIImage(data: cached) {
            image = img
            return
        }
        if let (data, resp) = try? await URLSession.shared.data(from: url),
           (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
           let img = UIImage(data: data) {
            try? await LRUDiskCache.shared.put(key: key, data: data)
            image = img
        }
    }
}

// MARK: - In-Context 12-Color HSB Matrix Picker

struct HSBColorMatrixView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @Binding var color: HSBColor
    var onChange: (() -> Void)? = nil

    var body: some View {
        let achromatic = Palette12.isAchromatic(color.baseHex)
        let accent = app?.theme.filledAccentColor ?? Color(hex: "#177A94")

        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(Palette12.swatches) { swatch in
                    let selected = color.baseHex.uppercased() == swatch.hex.uppercased()
                    let swatchLum = RelativeLuminance.value(
                        r: HexColor.parse(swatch.hex).r,
                        g: HexColor.parse(swatch.hex).g,
                        b: HexColor.parse(swatch.hex).b
                    )
                    Button {
                        HapticTap.selection()
                        color = HSBColor(
                            baseHex: swatch.hex,
                            saturation: swatch.defaultSaturation,
                            brightness: swatch.defaultBrightness
                        )
                        onChange?()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(hex: swatch.hex))
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            selected ? accent : Color.primary.opacity(0.20),
                                            lineWidth: selected ? 2.5 : 0.8
                                        )
                                )
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(swatchLum > 0.5 ? Color(hex: "#1E1E1E") : Color(hex: "#F5F5F7"))
                            }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(swatch.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "drop.halffull").font(.caption.weight(.semibold))
                    Text("Bão hòa").font(.caption.weight(.medium))
                    Spacer()
                    Text("\(Int((achromatic ? 0 : color.saturation) * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { achromatic ? 0 : color.saturation },
                        set: { color.saturation = $0; onChange?() }
                    ),
                    in: 0...1
                )
                .disabled(achromatic)
                .tint(accent)
                .accessibilityLabel("Độ bão hòa")

                HStack {
                    Image(systemName: "sun.max").font(.caption.weight(.semibold))
                    Text("Độ sáng").font(.caption.weight(.medium))
                    Spacer()
                    Text("\(Int(color.brightness * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { color.brightness },
                        set: { color.brightness = $0; onChange?() }
                    ),
                    in: 0...1
                )
                .tint(accent)
                .accessibilityLabel("Độ sáng")
            }
        }
    }
}

// MARK: - Biometric Authentication (Face ID / Touch ID)

enum BiometricAuth {
    static var symbolName: String {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return "lock.shield"
        }
        return ctx.biometryType == .faceID ? "faceid" : "touchid"
    }

    static var isAvailable: Bool {
        let ctx = LAContext()
        var error: NSError?
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    static func authenticate(reason: String) async -> Bool {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        return await withCheckedContinuation { continuation in
            ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

// MARK: - QR Code Generator & Real AVCaptureSession Scanner

enum QRCodeRenderer {
    static func image(from string: String, scale: CGFloat = 8) -> UIImage? {
        guard let data = string.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    static func detectQRCode(in image: UIImage) -> String? {
        guard let ciImage = CIImage(image: image) else { return nil }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: ciImage) as? [CIQRCodeFeature]
        return features?.first?.messageString
    }
}

struct QRScannerSheet: View {
    var onCode: (String) -> Void
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.dismiss) private var dismiss
    @State private var manualText = ""
    @State private var cameraAvailable = AVCaptureDevice.default(for: .video) != nil

    var body: some View {
        let accent = app?.theme.filledAccentColor ?? Color(hex: "#177A94")
        let accentInk = app?.theme.filledAccentInkColor ?? .white
        NavigationStack {
            ZStack {
                if cameraAvailable {
                    LiveQRCameraView { code in
                        HapticTap.success()
                        onCode(code)
                        dismiss()
                    }
                    .ignoresSafeArea()

                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(accent, lineWidth: 2.5)
                            .frame(width: 240, height: 240)
                            .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        Spacer()
                        Text("Đưa mã QR vào khung")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 32)
                    }
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 52, weight: .light))
                            .foregroundStyle(accent)
                        Text("Camera không khả dụng")
                            .font(.headline)
                        TextField("Dán mã QR / URL", text: $manualText)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            guard !manualText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                            onCode(manualText)
                            dismiss()
                        } label: {
                            Text("Áp dụng")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(accentInk)
                                .padding(.horizontal, 24)
                                .frame(minHeight: 44)
                                .background(accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(24)
                }
            }
            .navigationTitle("Quét mã QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

private struct LiveQRCameraView: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    func makeUIViewController(context: Context) -> QRCameraController {
        let controller = QRCameraController()
        controller.onCode = onCode
        return controller
    }
    func updateUIViewController(_ uiViewController: QRCameraController, context: Context) {}
}

final class QRCameraController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmit = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        didEmit = false
        let captureSession = session
        DispatchQueue.global(qos: .userInitiated).async {
            if !captureSession.isRunning { captureSession.startRunning() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let captureSession = session
        DispatchQueue.global(qos: .userInitiated).async {
            if captureSession.isRunning { captureSession.stopRunning() }
        }
    }

    private func configureSession() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) {
            output.metadataObjectTypes = [.qr]
        }

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue, !value.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self, !self.didEmit else { return }
            self.didEmit = true
            let captureSession = self.session
            DispatchQueue.global(qos: .userInitiated).async {
                captureSession.stopRunning()
            }
            self.onCode?(value)
        }
    }
}

// MARK: - Artwork Color Extractor (for Fluid Mesh Shader)

enum ArtworkColorExtractor {
    static func palette(from image: UIImage?, fallbackSeed: String) -> [Color] {
        if let cgImage = image?.cgImage, let colors = sample4Colors(cgImage: cgImage) {
            return colors
        }
        return deterministicPalette(for: fallbackSeed)
    }

    private static func sample4Colors(cgImage: CGImage) -> [Color]? {
        let width = 16
        let height = 16
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let quadrants: [(Int, Int)] = [(3, 3), (12, 3), (3, 12), (12, 12)]
        return quadrants.map { x, y in
            let offset = (y * width + x) * 4
            let r = Double(pixels[offset]) / 255.0
            let g = Double(pixels[offset + 1]) / 255.0
            let b = Double(pixels[offset + 2]) / 255.0
            return Color(red: max(0.06, r * 0.72), green: max(0.08, g * 0.72), blue: max(0.12, b * 0.78))
        }
    }

    static func deterministicPalette(for seed: String) -> [Color] {
        var h: UInt64 = 5381
        for byte in seed.utf8 { h = ((h << 5) &+ h) &+ UInt64(byte) }
        let baseHue = Double(h % 360) / 360.0
        let hues = [
            baseHue,
            (baseHue + 0.08).truncatingRemainder(dividingBy: 1.0),
            (baseHue + 0.52).truncatingRemainder(dividingBy: 1.0),
            (baseHue + 0.16).truncatingRemainder(dividingBy: 1.0)
        ]
        let sats = [0.62, 0.54, 0.48, 0.70]
        let bris = [0.28, 0.42, 0.22, 0.34]
        return (0..<4).map { idx in
            let rgb = RGBHSB.hsvToRGB(h: hues[idx], s: sats[idx], v: bris[idx])
            return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
        }
    }
}

// MARK: - System Pickers & Share Sheet

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct DocumentPicker: UIViewControllerRepresentable {
    var contentTypes: [UTType] = [.json, .data, .item]
    var asCopy: Bool = true
    var onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}

struct MultiDocumentPicker: UIViewControllerRepresentable {
    var contentTypes: [UTType] = [.plainText, .data, .item]
    var asCopy: Bool = true
    var onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if !urls.isEmpty { onPick(urls) }
        }
    }
}

struct FolderPicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}

// MARK: - Media Locator & Color Hex Extension

enum MediaLocator {
    static func url(for string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if trimmed.hasPrefix("meine-studio://") {
            let filename = String(trimmed.dropFirst("meine-studio://".count))
            guard !filename.isEmpty else { return nil }
            return AudioStudioEngine.studioExportsDirectory().appendingPathComponent(filename)
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("file://") {
            return URL(string: trimmed)
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed)
        }
        if let bundled = Bundle.main.url(forResource: trimmed, withExtension: nil) {
            return bundled
        }
        return URL(string: trimmed)
    }
}

extension Color {
    init(hex: String) {
        let rgb = HexColor.parse(hex)
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    static func contrastingInk(forHex hex: String?) -> Color {
        guard let hex, !hex.isEmpty else { return .white }
        let rgb = HexColor.parse(hex)
        let lum = RelativeLuminance.value(r: rgb.r, g: rgb.g, b: rgb.b)
        return RelativeLuminance.ink(luminance: lum) == .dark
            ? Color(red: 0x1E / 255.0, green: 0x1E / 255.0, blue: 0x1E / 255.0)
            : .white
    }

    func toHexString() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return String(
                format: "#%02X%02X%02X",
                Int((min(max(r, 0), 1) * 255).rounded()),
                Int((min(max(g, 0), 1) * 255).rounded()),
                Int((min(max(b, 0), 1) * 255).rounded())
            )
        }
        return "#8ECAE6"
    }
}

// MARK: - Ambient Offline Preview Audio Synth

enum ToneSynth {
    static func writePreviewWAV(to url: URL) throws {
        let sampleRate = 22_050
        let seconds = 12
        let count = sampleRate * seconds
        var samples = [Int16](repeating: 0, count: count)
        for index in 0..<count {
            let t = Double(index) / Double(sampleRate)
            let envelope = min(1, t * 4) * (t > 11.0 ? max(0, (12.0 - t) / 1.0) : 1)
            let chordShift = t > 6.0 ? 1.12246 : 1.0
            let f1 = 220.0 * chordShift
            let f2 = 277.18 * chordShift
            let f3 = 329.63 * chordShift
            let pulse = 0.85 + 0.15 * sin(2 * .pi * 0.5 * t)
            let tone = (sin(2 * .pi * f1 * t) * 0.28 + sin(2 * .pi * f2 * t) * 0.16 + sin(2 * .pi * f3 * t) * 0.12) * pulse
            samples[index] = Int16(max(-1, min(1, tone * envelope)) * 28000)
        }
        let data = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        try writeWAV(samples: data, sampleRate: sampleRate, to: url)
    }

    private static func writeWAV(samples: Data, sampleRate: Int, to url: URL) throws {
        let byteRate = sampleRate * 2
        var header = Data()
        func ascii(_ value: String) { header.append(contentsOf: value.utf8) }
        func le32(_ value: UInt32) { var v = value.littleEndian; header.append(Data(bytes: &v, count: 4)) }
        func le16(_ value: UInt16) { var v = value.littleEndian; header.append(Data(bytes: &v, count: 2)) }
        ascii("RIFF")
        le32(UInt32(36 + samples.count))
        ascii("WAVE")
        ascii("fmt ")
        le32(16)
        le16(1)
        le16(1)
        le32(UInt32(sampleRate))
        le32(UInt32(byteRate))
        le16(2)
        le16(16)
        ascii("data")
        le32(UInt32(samples.count))
        header.append(samples)
        try header.write(to: url, options: .atomic)
    }
}
