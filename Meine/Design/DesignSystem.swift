import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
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

    /// Calibrated CABackdropLayer blur fraction for crisp optical Liquid Glass on iOS 18–25
    /// (avoids the 30pt milky fog of stock UIBlurEffect while preserving vivid underlying color).
    var opticalBlurFraction: CGFloat {
        switch self {
        case .clear: return 0.14
        case .ultraThin: return 0.34
        case .thin: return 0.48
        case .regular: return 0.66
        case .thick: return 0.84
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

// MARK: - Iconic Multi-Aesthetic Geometry Primitives (Concrete InsettableShape + HUD Brackets)

/// 45° tactical chamfered octagon for Cyberpunk HUD cards, buttons & chrome.
struct ChamferedRectangle: InsettableShape, Sendable, Hashable {
    var cut: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> ChamferedRectangle {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 0, r.height > 0 else { return Path() }
        // Preserve 45° bevel geometry when inset: c' = max(0, cut - inset * (sqrt(2) - 1))
        let c = min(max(0, cut - insetAmount * 0.4142), min(r.width, r.height) * 0.45)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + c))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.closeSubpath()
        return p
    }
}

/// Iconic 2-step Gatsby recessed-notch rectangle for Art Deco surfaces.
struct SteppedDecoRectangle: InsettableShape, Sendable, Hashable {
    var step: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> SteppedDecoRectangle {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 0, r.height > 0 else { return Path() }
        let s = min(max(2, step - insetAmount * 0.25), min(r.width, r.height) * 0.24)
        let s2 = s * 0.52
        var p = Path()
        p.move(to: CGPoint(x: r.minX + s, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - s, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - s, y: r.minY + s2))
        p.addLine(to: CGPoint(x: r.maxX - s2, y: r.minY + s2))
        p.addLine(to: CGPoint(x: r.maxX - s2, y: r.minY + s))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + s))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - s))
        p.addLine(to: CGPoint(x: r.maxX - s2, y: r.maxY - s))
        p.addLine(to: CGPoint(x: r.maxX - s2, y: r.maxY - s2))
        p.addLine(to: CGPoint(x: r.maxX - s, y: r.maxY - s2))
        p.addLine(to: CGPoint(x: r.maxX - s, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + s, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + s, y: r.maxY - s2))
        p.addLine(to: CGPoint(x: r.minX + s2, y: r.maxY - s2))
        p.addLine(to: CGPoint(x: r.minX + s2, y: r.maxY - s))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - s))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + s))
        p.addLine(to: CGPoint(x: r.minX + s2, y: r.minY + s))
        p.addLine(to: CGPoint(x: r.minX + s2, y: r.minY + s2))
        p.addLine(to: CGPoint(x: r.minX + s, y: r.minY + s2))
        p.closeSubpath()
        return p
    }
}

/// Concrete InsettableShape driven by the active `AppUIStyleTemplate` (works natively with `.fill`, `.strokeBorder`, `.clipShape`, `.background(in:)`).
struct MeineThemeShape: InsettableShape, Sendable, Hashable {
    enum Kind: Sendable, Hashable {
        case continuous(CGFloat)
        case chamfered(CGFloat)
        case steppedDeco(CGFloat)
        case capsule
    }

    var kind: Kind
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> MeineThemeShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        switch kind {
        case .continuous(let radius):
            let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
            guard r.width > 0, r.height > 0 else { return Path() }
            return RoundedRectangle(cornerRadius: max(0, radius - insetAmount), style: .continuous).path(in: r)
        case .chamfered(let cut):
            return ChamferedRectangle(cut: cut, insetAmount: insetAmount).path(in: rect)
        case .steppedDeco(let step):
            return SteppedDecoRectangle(step: step, insetAmount: insetAmount).path(in: rect)
        case .capsule:
            let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
            guard r.width > 0, r.height > 0 else { return Path() }
            return Capsule(style: .continuous).path(in: r)
        }
    }
}

/// Crisp cold-cyan HUD corner brackets drawn in a single lightweight Canvas pass for Cyberpunk surfaces.
struct CyberCornerBrackets: View {
    var color: Color = Color(hex: "#00F0FF")
    var cut: CGFloat = 10
    var legLength: CGFloat = 8
    var lineWidth: CGFloat = 1.4

    var body: some View {
        Canvas { ctx, size in
            guard size.width > cut * 2, size.height > cut * 2 else { return }
            let c = min(cut, min(size.width, size.height) * 0.35)
            let leg = min(legLength, min(size.width, size.height) * 0.22)
            let w = size.width
            let h = size.height
            let inset: CGFloat = 1.0

            var path = Path()
            // Top-left chamfer bracket
            path.move(to: CGPoint(x: inset, y: c + leg))
            path.addLine(to: CGPoint(x: inset, y: c))
            path.addLine(to: CGPoint(x: c, y: inset))
            path.addLine(to: CGPoint(x: c + leg, y: inset))

            // Top-right chamfer bracket
            path.move(to: CGPoint(x: w - c - leg, y: inset))
            path.addLine(to: CGPoint(x: w - c, y: inset))
            path.addLine(to: CGPoint(x: w - inset, y: c))
            path.addLine(to: CGPoint(x: w - inset, y: c + leg))

            // Bottom-right chamfer bracket
            path.move(to: CGPoint(x: w - inset, y: h - c - leg))
            path.addLine(to: CGPoint(x: w - inset, y: h - c))
            path.addLine(to: CGPoint(x: w - c, y: h - inset))
            path.addLine(to: CGPoint(x: w - c - leg, y: h - inset))

            // Bottom-left chamfer bracket
            path.move(to: CGPoint(x: c + leg, y: h - inset))
            path.addLine(to: CGPoint(x: c, y: h - inset))
            path.addLine(to: CGPoint(x: inset, y: h - c))
            path.addLine(to: CGPoint(x: inset, y: h - c - leg))

            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .square, lineJoin: .miter))
        }
        .allowsHitTesting(false)
    }
}

/// Gilded double-hairline Art Deco corner accents rendered in one lightweight Canvas pass.
struct DecoCornerOrnaments: View {
    var color: Color = Color(hex: "#D4AF37")
    var step: CGFloat = 10

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 36, size.height > 28 else { return }
            let inset: CGFloat = 4.5
            let s = min(step, min(size.width, size.height) * 0.20)
            let w = size.width
            let h = size.height
            var path = Path()
            // Inner gold corner ticks
            path.move(to: CGPoint(x: inset, y: inset + s))
            path.addLine(to: CGPoint(x: inset, y: inset))
            path.addLine(to: CGPoint(x: inset + s, y: inset))
            path.move(to: CGPoint(x: w - inset - s, y: inset))
            path.addLine(to: CGPoint(x: w - inset, y: inset))
            path.addLine(to: CGPoint(x: w - inset, y: inset + s))
            path.move(to: CGPoint(x: w - inset, y: h - inset - s))
            path.addLine(to: CGPoint(x: w - inset, y: h - inset))
            path.addLine(to: CGPoint(x: w - inset - s, y: h - inset))
            path.move(to: CGPoint(x: inset + s, y: h - inset))
            path.addLine(to: CGPoint(x: inset, y: h - inset))
            path.addLine(to: CGPoint(x: inset, y: h - inset - s))
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 0.9, lineCap: .square))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Unified App-Wide Iconic UI Style Templates (10 Radically Distinct Design Worlds)

enum AppUIStyleTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case liquidGlass
    case cyberpunk
    case y3kChrome
    case frutigerAero
    case neoBrutal
    case artDeco
    case retroCRT
    case cinemaOLED
    case minimalInk
    case hiFiStudio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liquidGlass: return "Kính lỏng"
        case .cyberpunk: return "Cyberpunk"
        case .y3kChrome: return "Y3K Chrome"
        case .frutigerAero: return "Frutiger Aero"
        case .neoBrutal: return "Neo-Brutal"
        case .artDeco: return "Art Deco"
        case .retroCRT: return "Amber CRT"
        case .cinemaOLED: return "Rạp OLED"
        case .minimalInk: return "Giấy Tối giản"
        case .hiFiStudio: return "Studio Hi-Fi"
        }
    }

    var tagline: String {
        switch self {
        case .liquidGlass: return "Trong suốt · Phản xạ kính"
        case .cyberpunk: return "Gai góc · Lạnh lùng"
        case .y3kChrome: return "Kim loại · Ánh kim"
        case .frutigerAero: return "Bong bóng · Kính xanh 2007"
        case .neoBrutal: return "Viền đen · Bóng cứng"
        case .artDeco: return "Hình học · Hoàng kim"
        case .retroCRT: return "Phosphor · Màn hình ống"
        case .cinemaOLED: return "Đen thuần · Viền vàng"
        case .minimalInk: return "Sắc nét · Tối giản"
        case .hiFiStudio: return "Nhôm phay · Đèn LED"
        }
    }

    var symbol: String {
        switch self {
        case .liquidGlass: return "sparkles.rectangle.stack"
        case .cyberpunk: return "hexagon.fill"
        case .y3kChrome: return "drop.halffull"
        case .frutigerAero: return "bubbles.and.sparkles.fill"
        case .neoBrutal: return "square.grid.2x2.fill"
        case .artDeco: return "diamond.inset.filled"
        case .retroCRT: return "terminal.fill"
        case .cinemaOLED: return "tv.inset.filled"
        case .minimalInk: return "doc.plaintext"
        case .hiFiStudio: return "slider.horizontal.3"
        }
    }

    var cardCornerRadius: CGFloat {
        switch self {
        case .liquidGlass: return 20
        case .cyberpunk: return 12
        case .y3kChrome: return 26
        case .frutigerAero: return 24
        case .neoBrutal: return 3
        case .artDeco: return 10
        case .retroCRT: return 4
        case .cinemaOLED: return 16
        case .minimalInk: return 6
        case .hiFiStudio: return 10
        }
    }

    var controlCornerRadius: CGFloat {
        switch self {
        case .liquidGlass: return 14
        case .cyberpunk: return 7
        case .y3kChrome: return 22
        case .frutigerAero: return 20
        case .neoBrutal: return 2
        case .artDeco: return 7
        case .retroCRT: return 3
        case .cinemaOLED: return 10
        case .minimalInk: return 4
        case .hiFiStudio: return 6
        }
    }

    var displayFontDesign: Font.Design {
        switch self {
        case .liquidGlass, .hiFiStudio, .neoBrutal: return .default
        case .cyberpunk, .retroCRT: return .monospaced
        case .y3kChrome, .frutigerAero: return .rounded
        case .cinemaOLED, .minimalInk, .artDeco: return .serif
        }
    }

    var labelFontDesign: Font.Design {
        switch self {
        case .cyberpunk, .retroCRT, .neoBrutal: return .monospaced
        case .y3kChrome, .frutigerAero: return .rounded
        case .liquidGlass, .cinemaOLED, .minimalInk, .hiFiStudio, .artDeco: return .default
        }
    }

    var forcesDarkCanvas: Bool {
        switch self {
        case .cyberpunk, .y3kChrome, .artDeco, .retroCRT, .cinemaOLED, .hiFiStudio: return true
        case .liquidGlass, .frutigerAero, .neoBrutal, .minimalInk: return false
        }
    }

    var usesGlassMaterial: Bool {
        switch self {
        case .liquidGlass, .cyberpunk, .y3kChrome, .frutigerAero: return true
        case .neoBrutal, .artDeco, .retroCRT, .cinemaOLED, .minimalInk, .hiFiStudio: return false
        }
    }

    var usesChamferedGeometry: Bool {
        self == .cyberpunk
    }

    var borderWidth: CGFloat {
        switch self {
        case .liquidGlass: return 0.75
        case .cyberpunk: return 1.0
        case .y3kChrome: return 1.35
        case .frutigerAero: return 1.1
        case .neoBrutal: return 2.0
        case .artDeco: return 1.05
        case .retroCRT: return 1.05
        case .cinemaOLED: return 0.7
        case .minimalInk: return 1.0
        case .hiFiStudio: return 1.15
        }
    }

    func cardShape(cornerRadiusOverride: CGFloat? = nil) -> MeineThemeShape {
        switch self {
        case .cyberpunk:
            let cut = cornerRadiusOverride.map { min(max($0 * 0.55, 7), 14) } ?? 12
            return MeineThemeShape(kind: .chamfered(cut))
        case .artDeco:
            let step = cornerRadiusOverride.map { min(max($0 * 0.45, 6), 12) } ?? 10
            return MeineThemeShape(kind: .steppedDeco(step))
        case .y3kChrome:
            return MeineThemeShape(kind: .continuous(cornerRadiusOverride ?? 26))
        case .frutigerAero:
            return MeineThemeShape(kind: .continuous(cornerRadiusOverride ?? 24))
        case .neoBrutal:
            return MeineThemeShape(kind: .continuous(min(cornerRadiusOverride ?? 3, 4)))
        case .retroCRT:
            return MeineThemeShape(kind: .continuous(min(cornerRadiusOverride ?? 4, 6)))
        case .liquidGlass:
            return MeineThemeShape(kind: .continuous(cornerRadiusOverride ?? 20))
        case .cinemaOLED:
            return MeineThemeShape(kind: .continuous(min(cornerRadiusOverride ?? 16, 18)))
        case .minimalInk:
            return MeineThemeShape(kind: .continuous(min(cornerRadiusOverride ?? 6, 8)))
        case .hiFiStudio:
            return MeineThemeShape(kind: .continuous(min(cornerRadiusOverride ?? 10, 12)))
        }
    }

    func controlShape() -> MeineThemeShape {
        switch self {
        case .cyberpunk: return MeineThemeShape(kind: .chamfered(7))
        case .artDeco: return MeineThemeShape(kind: .steppedDeco(6))
        case .y3kChrome, .frutigerAero: return MeineThemeShape(kind: .capsule)
        case .neoBrutal: return MeineThemeShape(kind: .continuous(2))
        case .retroCRT: return MeineThemeShape(kind: .continuous(3))
        case .liquidGlass: return MeineThemeShape(kind: .continuous(14))
        case .cinemaOLED: return MeineThemeShape(kind: .continuous(10))
        case .minimalInk: return MeineThemeShape(kind: .continuous(4))
        case .hiFiStudio: return MeineThemeShape(kind: .continuous(6))
        }
    }

    func pillShape() -> MeineThemeShape {
        switch self {
        case .cyberpunk: return MeineThemeShape(kind: .chamfered(8))
        case .artDeco: return MeineThemeShape(kind: .steppedDeco(6))
        case .neoBrutal: return MeineThemeShape(kind: .continuous(2))
        case .retroCRT: return MeineThemeShape(kind: .continuous(3))
        case .minimalInk: return MeineThemeShape(kind: .continuous(4))
        case .hiFiStudio: return MeineThemeShape(kind: .continuous(6))
        case .liquidGlass, .y3kChrome, .frutigerAero, .cinemaOLED: return MeineThemeShape(kind: .capsule)
        }
    }

    func playOrbShape() -> MeineThemeShape {
        switch self {
        case .cyberpunk: return MeineThemeShape(kind: .chamfered(15))
        case .artDeco: return MeineThemeShape(kind: .steppedDeco(12))
        case .neoBrutal: return MeineThemeShape(kind: .continuous(4))
        case .retroCRT: return MeineThemeShape(kind: .continuous(6))
        case .minimalInk: return MeineThemeShape(kind: .continuous(10))
        case .hiFiStudio: return MeineThemeShape(kind: .continuous(14))
        case .liquidGlass, .y3kChrome, .frutigerAero, .cinemaOLED: return MeineThemeShape(kind: .capsule)
        }
    }

    var previewSwatches: [String] {
        switch self {
        case .liquidGlass: return ["#EEF2F8", "#D7E4F2", "#177A94"]
        case .cyberpunk: return ["#04070E", "#0C1829", "#00F0FF"]
        case .y3kChrome: return ["#0E111A", "#2C3548", "#E2E8F0"]
        case .frutigerAero: return ["#DDF4FF", "#7AD8FF", "#0077B6"]
        case .neoBrutal: return ["#FFF8E7", "#141518", "#E63946"]
        case .artDeco: return ["#061412", "#122B27", "#D4AF37"]
        case .retroCRT: return ["#0B0804", "#241907", "#FFB000"]
        case .cinemaOLED: return ["#000000", "#11131A", "#E5C478"]
        case .minimalInk: return ["#F7F5F0", "#EAE6DE", "#141518"]
        case .hiFiStudio: return ["#12141B", "#232836", "#FF6B2B"]
        }
    }

    var preferredAccentLightHex: String {
        switch self {
        case .liquidGlass: return "177A94"
        case .cyberpunk: return "006D7E"
        case .y3kChrome: return "3B465E"
        case .frutigerAero: return "0077B6"
        case .neoBrutal: return "D62828"
        case .artDeco: return "8F6B14"
        case .retroCRT: return "A15C00"
        case .cinemaOLED: return "8A5C08"
        case .minimalInk: return "141518"
        case .hiFiStudio: return "B03F12"
        }
    }

    var preferredAccentDarkHex: String {
        switch self {
        case .liquidGlass: return "7DD3FC"
        case .cyberpunk: return "00F0FF"
        case .y3kChrome: return "E2E8F0"
        case .frutigerAero: return "38BDF8"
        case .neoBrutal: return "FF595E"
        case .artDeco: return "E9C46A"
        case .retroCRT: return "FFB000"
        case .cinemaOLED: return "E5C478"
        case .minimalInk: return "F2F2F5"
        case .hiFiStudio: return "FF7A45"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        switch raw {
        case "softNordic":
            self = .minimalInk
        default:
            self = AppUIStyleTemplate(rawValue: raw) ?? .liquidGlass
        }
    }
}

// MARK: - 120Hz Scroll Motion Gate (Observed ONLY by MetallicCanvasBackground to pause GPU shaders during scroll flings)

private final class ScrollFlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func set(_ value: Bool) {
        lock.lock()
        flag = value
        lock.unlock()
    }

    func get() -> Bool {
        lock.lock()
        let v = flag
        lock.unlock()
        return v
    }
}

@MainActor
final class ScrollMotionGate {
    static let shared = ScrollMotionGate()
    private nonisolated static let atomicFlag = ScrollFlagBox()

    nonisolated static var isCurrentlyScrolling: Bool {
        atomicFlag.get()
    }

    var isScrolling: Bool = false {
        didSet {
            Self.atomicFlag.set(isScrolling)
        }
    }
}

/// Lightweight observable epoch bumped ONLY when security-scoped local folder bookmarks finish restoring.
/// Read exclusively by `CachedCoverImage` instances displaying unresolved local `file://` covers (zero overhead on remote cards!).
@MainActor
@Observable
final class LocalBookmarkSignal {
    static let shared = LocalBookmarkSignal()
    private(set) var epoch: Int = 0

    func bump() {
        epoch &+= 1
    }
}

// MARK: - Theme Store

@MainActor
@Observable
final class ThemeStore {
    var uiTemplate: AppUIStyleTemplate { didSet { if uiTemplate != oldValue { rebuildCachedColors() } } }
    var background: HSBColor { didSet { if background != oldValue { rebuildCachedColors() } } }
    var metallicFinish: MetallicFinish { didSet { if metallicFinish != oldValue { rebuildCachedColors() } } }
    var homeBackdropMode: HomeBackdropMode { didSet { if homeBackdropMode != oldValue { rebuildCachedColors() } } }
    var homeEffectPalette: AudioEffectPalette { didSet { if homeEffectPalette != oldValue { rebuildCachedColors() } } }
    var homeWallpaperImage: UIImage? {
        didSet {
            if homeWallpaperImage !== oldValue {
                schedulePreblurredWallpaper()
            }
        }
    }
    var homeWallpaperBlurredImage: UIImage?
    var homeWallpaperBlur: Double {
        didSet {
            if abs(homeWallpaperBlur - oldValue) > 0.25 {
                schedulePreblurredWallpaper()
            }
        }
    }
    var glassOpacity: Double { didSet { if abs(glassOpacity - oldValue) > 0.005 { rebuildCachedColors() } } }
    var glassFrost: GlassFrostLevel
    var glassTintHex: String? { didSet { if glassTintHex != oldValue { rebuildCachedColors() } } }
    var fontScale: Double
    var customFontName: String
    var lyricFontName: String

    @ObservationIgnored private var wallpaperBlurTask: Task<Void, Never>?
    private nonisolated static let blurCIContext = CIContext(options: [.useSoftwareRenderer: false])

    // Static template-independent dynamic colors (zero closure allocations per body read)
    private static let sharedSuccessColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.29, green: 0.87, blue: 0.50, alpha: 1.0)
            : UIColor(red: 0.07, green: 0.50, blue: 0.26, alpha: 1.0)
    })
    private static let sharedWarningColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.98, green: 0.72, blue: 0.28, alpha: 1.0)
            : UIColor(red: 0.66, green: 0.34, blue: 0.02, alpha: 1.0)
    })
    private static let sharedWarningInkColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x0B / 255.0, green: 0x11 / 255.0, blue: 0x1A / 255.0, alpha: 1.0)
            : UIColor.white
    })
    private static let sharedDestructiveColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.98, green: 0.42, blue: 0.42, alpha: 1.0)
            : UIColor(red: 0.80, green: 0.18, blue: 0.20, alpha: 1.0)
    })
    private static let sharedFilledAccentInkColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x07 / 255.0, green: 0x0B / 255.0, blue: 0x12 / 255.0, alpha: 1.0)
            : .white
    })

    // Single tracked revision token keeps all cached Color getters 100% reactive with O(1) observation overhead.
    private var colorCacheRevision: UInt64 = 0
    @ObservationIgnored private var _cachedInkColor: Color = .primary
    @ObservationIgnored private var _cachedSecondaryInkColor: Color = .secondary
    @ObservationIgnored private var _cachedFilledAccentColor: Color = Color(hex: "#177A94")
    @ObservationIgnored private var _cachedHairlineBorderColor: Color = .primary.opacity(0.08)
    @ObservationIgnored private var _cachedElevatedSurfaceColor: Color = .white
    @ObservationIgnored private var _cachedChipUnselectedFill: Color = .primary.opacity(0.06)
    @ObservationIgnored private var _cachedChipBorderColor: Color = .primary.opacity(0.10)
    @ObservationIgnored private var _cachedSurfaceCardFill: Color = .white
    @ObservationIgnored private var _cachedBackgroundColor: Color = .white

    init(
        uiTemplate: AppUIStyleTemplate = .liquidGlass,
        background: HSBColor = .snowWhite,
        metallicFinish: MetallicFinish = .none,
        homeBackdropMode: HomeBackdropMode = .metallicSilk,
        homeEffectPalette: AudioEffectPalette = .matrixEmerald,
        homeWallpaperBlur: Double = 0.0,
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
        self.homeWallpaperBlur = min(max(homeWallpaperBlur, 0.0), 32.0)
        self.glassOpacity = min(max(glassOpacity, 0.0), 1.0)
        self.glassFrost = glassFrost
        self.glassTintHex = glassTintHex
        self.fontScale = fontScale
        self.customFontName = customFontName
        self.lyricFontName = lyricFontName
        rebuildCachedColors()
    }

    /// Applies one of the 10 iconic full-app design paradigms — transforming geometry, materials, ambient backdrop, typography & controls cohesively.
    func applyUITemplate(_ template: AppUIStyleTemplate) {
        uiTemplate = template
        glassTintHex = nil
        switch template {
        case .liquidGlass:
            metallicFinish = .none
            homeBackdropMode = .metallicSilk
            background = .snowWhite
            glassOpacity = 0.58
            glassFrost = .ultraThin
        case .cyberpunk:
            metallicFinish = .liquidSilver
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#04070E", saturation: 0.72, brightness: 0.06)
            glassOpacity = 0.80
            glassFrost = .ultraThin
        case .y3kChrome:
            metallicFinish = .liquidSilver
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#0E111A", saturation: 0.30, brightness: 0.10)
            glassOpacity = 0.74
            glassFrost = .thin
        case .frutigerAero:
            metallicFinish = .liquidSilver
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#E6F7FF", saturation: 0.14, brightness: 0.98)
            glassOpacity = 0.64
            glassFrost = .ultraThin
        case .neoBrutal:
            metallicFinish = .none
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#FFF8E7", saturation: 0.10, brightness: 0.99)
            glassOpacity = 1.0
            glassFrost = .clear
        case .artDeco:
            metallicFinish = .champagneGold
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#061412", saturation: 0.68, brightness: 0.08)
            glassOpacity = 0.92
            glassFrost = .clear
        case .retroCRT:
            metallicFinish = .none
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#0B0804", saturation: 0.65, brightness: 0.05)
            glassOpacity = 0.94
            glassFrost = .clear
        case .cinemaOLED:
            metallicFinish = .champagneGold
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#000000", saturation: 0.0, brightness: 0.0)
            glassOpacity = 0.86
            glassFrost = .clear
        case .minimalInk:
            metallicFinish = .none
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#F7F5F0", saturation: 0.03, brightness: 0.97)
            glassOpacity = 0.96
            glassFrost = .clear
        case .hiFiStudio:
            metallicFinish = .none
            homeBackdropMode = .metallicSilk
            background = HSBColor(baseHex: "#101218", saturation: 0.20, brightness: 0.09)
            glassOpacity = 0.90
            glassFrost = .clear
        }
        rebuildCachedColors()
    }

    var clampedGlassOpacity: Double { min(max(glassOpacity, 0.0), 1.0) }
    var clampedHomeWallpaperBlur: Double { min(max(homeWallpaperBlur, 0.0), 32.0) }

    func cardShape(cornerRadiusOverride: CGFloat? = nil) -> MeineThemeShape {
        uiTemplate.cardShape(cornerRadiusOverride: cornerRadiusOverride)
    }

    func controlShape() -> MeineThemeShape { uiTemplate.controlShape() }
    func pillShape() -> MeineThemeShape { uiTemplate.pillShape() }
    func playOrbShape() -> MeineThemeShape { uiTemplate.playOrbShape() }

    func resolvedGlassTintColor(isDark: Bool) -> Color {
        if let hex = glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty {
            return Color(hex: hex)
        }
        switch uiTemplate {
        case .cyberpunk:
            return isDark ? Color(hex: "#070D17") : Color(hex: "#EDF6FA")
        case .y3kChrome:
            return isDark ? Color(hex: "#151A26") : Color(hex: "#F1F5F9")
        case .frutigerAero:
            return isDark ? Color(hex: "#0A2538") : Color(hex: "#F2FBFF")
        case .neoBrutal:
            return isDark ? Color(hex: "#1A1917") : Color(hex: "#FFFFFF")
        case .artDeco:
            return isDark ? Color(hex: "#0B1E1B") : Color(hex: "#FAF6EB")
        case .retroCRT:
            return isDark ? Color(hex: "#130D04") : Color(hex: "#FFF8E8")
        case .cinemaOLED:
            return isDark ? Color(hex: "#0A0B0F") : Color(hex: "#FFFFFF")
        case .hiFiStudio:
            return isDark ? Color(hex: "#181B24") : Color(hex: "#F2F3F5")
        case .minimalInk:
            return isDark ? Color(hex: "#17181D") : Color(hex: "#FFFFFF")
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
    var filledAccentInkColor: Color { Self.sharedFilledAccentInkColor }
    var backgroundColor: Color { _ = colorCacheRevision; return _cachedBackgroundColor }
    var elevatedSurfaceColor: Color { _ = colorCacheRevision; return _cachedElevatedSurfaceColor }
    var chipUnselectedFill: Color { _ = colorCacheRevision; return _cachedChipUnselectedFill }
    var chipUnselectedInk: Color { _ = colorCacheRevision; return _cachedInkColor }
    var chipSelectedFill: Color { _ = colorCacheRevision; return _cachedFilledAccentColor }
    var chipSelectedInk: Color { Self.sharedFilledAccentInkColor }
    var chipBorderColor: Color { _ = colorCacheRevision; return _cachedChipBorderColor }
    var surfaceCardFill: Color { _ = colorCacheRevision; return _cachedSurfaceCardFill }
    var successColor: Color { Self.sharedSuccessColor }
    var warningColor: Color { Self.sharedWarningColor }
    var warningInkColor: Color { Self.sharedWarningInkColor }
    var destructiveColor: Color { Self.sharedDestructiveColor }
    var inkColor: Color { _ = colorCacheRevision; return _cachedInkColor }
    var secondaryInkColor: Color { _ = colorCacheRevision; return _cachedSecondaryInkColor }
    var hairlineBorderColor: Color { _ = colorCacheRevision; return _cachedHairlineBorderColor }
    var activeColor: Color { _ = colorCacheRevision; return _cachedFilledAccentColor }
    var filledAccentColor: Color { _ = colorCacheRevision; return _cachedFilledAccentColor }

    var primaryColor: Color {
        _ = colorCacheRevision
        if uiTemplate != .liquidGlass {
            return _cachedFilledAccentColor.opacity(0.24)
        }
        let rgb = HexColor.parse(metallicFinish == .none ? defaultPrimaryHex : metallicFinish.lightStops.mid)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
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

    private func rebuildCachedColors() {
        let tpl = uiTemplate
        let alpha = clampedGlassOpacity
        let bgRGB = background.resolvedRGB()
        _cachedBackgroundColor = Color(red: bgRGB.r, green: bgRGB.g, blue: bgRGB.b)

        // Template-tinted trait-aware primary & secondary ink (gives CRT amber, Art Deco champagne, Cyberpunk ice-white, Aero ocean ink!)
        let inkUI = UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch tpl {
            case .retroCRT:
                return dark
                    ? UIColor(red: 1.00, green: 0.88, blue: 0.60, alpha: 1.0)
                    : UIColor(red: 0x2A / 255.0, green: 0x1A / 255.0, blue: 0x05 / 255.0, alpha: 1.0)
            case .artDeco:
                return dark
                    ? UIColor(red: 0xFB / 255.0, green: 0xF3 / 255.0, blue: 0xDF / 255.0, alpha: 1.0)
                    : UIColor(red: 0x14 / 255.0, green: 0x1D / 255.0, blue: 0x1A / 255.0, alpha: 1.0)
            case .cyberpunk:
                return dark
                    ? UIColor(red: 0xE8 / 255.0, green: 0xFB / 255.0, blue: 0xFF / 255.0, alpha: 1.0)
                    : UIColor(red: 0x0A / 255.0, green: 0x1B / 255.0, blue: 0x26 / 255.0, alpha: 1.0)
            case .frutigerAero:
                return dark
                    ? UIColor(red: 0xEB / 255.0, green: 0xF9 / 255.0, blue: 0xFF / 255.0, alpha: 1.0)
                    : UIColor(red: 0x09 / 255.0, green: 0x2B / 255.0, blue: 0x40 / 255.0, alpha: 1.0)
            case .neoBrutal:
                return dark
                    ? UIColor(red: 0xFF / 255.0, green: 0xF8 / 255.0, blue: 0xE7 / 255.0, alpha: 1.0)
                    : UIColor(red: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x11 / 255.0, alpha: 1.0)
            default:
                return dark
                    ? UIColor(red: 0xF5 / 255.0, green: 0xF5 / 255.0, blue: 0xF7 / 255.0, alpha: 1.0)
                    : UIColor(red: 0x1A / 255.0, green: 0x1B / 255.0, blue: 0x22 / 255.0, alpha: 1.0)
            }
        }
        _cachedInkColor = Color(uiColor: inkUI)
        _cachedSecondaryInkColor = Color(uiColor: UIColor { traits in
            if tpl == .retroCRT && traits.userInterfaceStyle == .dark {
                return UIColor(red: 0xD4 / 255.0, green: 0x9A / 255.0, blue: 0x2A / 255.0, alpha: 0.92)
            }
            return inkUI.resolvedColor(with: traits).withAlphaComponent(0.74)
        })

        let lightRGB = HexColor.parse(lightFilledAccentHex)
        let darkRGB = HexColor.parse(darkFilledAccentHex)
        _cachedFilledAccentColor = Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? darkRGB : lightRGB
            return UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
        })

        _cachedHairlineBorderColor = Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1.0, alpha: 0.10 + alpha * 0.10)
                : UIColor(white: 0.0, alpha: 0.06 + alpha * 0.05)
        })

        let customHex = glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let customHex, !customHex.isEmpty {
            _cachedElevatedSurfaceColor = Color(hex: customHex).opacity(0.06 + alpha * 0.54)
        } else {
            let elevRGB = background.elevatedSurfaceRGB()
            let metallic = (metallicFinish != .none || homeBackdropMode == .metallicSilk)
            _cachedElevatedSurfaceColor = Color(uiColor: UIColor { traits in
                let dark = traits.userInterfaceStyle == .dark
                switch tpl {
                case .cyberpunk:
                    return dark ? UIColor(red: 0x09/255, green: 0x12/255, blue: 0x1F/255, alpha: 0.94) : UIColor(red: 0xEA/255, green: 0xF3/255, blue: 0xF8/255, alpha: 1.0)
                case .y3kChrome:
                    return dark ? UIColor(red: 0x19/255, green: 0x1F/255, blue: 0x2C/255, alpha: 0.92) : UIColor(red: 0xEC/255, green: 0xF0/255, blue: 0xF6/255, alpha: 1.0)
                case .frutigerAero:
                    return dark ? UIColor(red: 0x0E/255, green: 0x2D/255, blue: 0x44/255, alpha: 0.88) : UIColor(red: 0xF0/255, green: 0xFA/255, blue: 0xFF/255, alpha: 0.86)
                case .neoBrutal:
                    return dark ? UIColor(red: 0x1C/255, green: 0x1B/255, blue: 0x18/255, alpha: 1.0) : UIColor.white
                case .artDeco:
                    return dark ? UIColor(red: 0x0D/255, green: 0x24/255, blue: 0x20/255, alpha: 0.96) : UIColor(red: 0xF7/255, green: 0xF2/255, blue: 0xE5/255, alpha: 1.0)
                case .retroCRT:
                    return dark ? UIColor(red: 0x18/255, green: 0x11/255, blue: 0x05/255, alpha: 0.96) : UIColor(red: 0xFB/255, green: 0xF3/255, blue: 0xE2/255, alpha: 1.0)
                case .cinemaOLED:
                    return dark ? UIColor(red: 0x0D/255, green: 0x0E/255, blue: 0x13/255, alpha: 1.0) : UIColor(red: 0xF2/255, green: 0xF3/255, blue: 0xF6/255, alpha: 1.0)
                case .hiFiStudio:
                    return dark ? UIColor(red: 0x1B/255, green: 0x1F/255, blue: 0x29/255, alpha: 1.0) : UIColor(red: 0xEA/255, green: 0xEC/255, blue: 0xEF/255, alpha: 1.0)
                case .minimalInk:
                    return dark ? UIColor(red: 0x18/255, green: 0x19/255, blue: 0x1E/255, alpha: 1.0) : UIColor(red: 0xF2/255, green: 0xF0/255, blue: 0xEB/255, alpha: 1.0)
                case .liquidGlass:
                    if dark { return UIColor(white: 1.0, alpha: 0.08 + alpha * 0.20) }
                    if metallic { return UIColor(white: 1.0, alpha: 0.14 + alpha * 0.68) }
                    return UIColor(red: elevRGB.r, green: elevRGB.g, blue: elevRGB.b, alpha: 0.14 + alpha * 0.80)
                }
            })
        }

        _cachedChipUnselectedFill = Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch tpl {
            case .cyberpunk: return dark ? UIColor(red: 0.05, green: 0.10, blue: 0.17, alpha: 0.90) : UIColor(red: 0.89, green: 0.95, blue: 0.98, alpha: 1.0)
            case .y3kChrome: return dark ? UIColor(red: 0.14, green: 0.17, blue: 0.24, alpha: 0.88) : UIColor(red: 0.90, green: 0.92, blue: 0.96, alpha: 1.0)
            case .frutigerAero: return dark ? UIColor(red: 0.08, green: 0.22, blue: 0.34, alpha: 0.86) : UIColor(red: 0.88, green: 0.97, blue: 1.0, alpha: 0.88)
            case .neoBrutal: return dark ? UIColor(red: 0.14, green: 0.14, blue: 0.13, alpha: 1.0) : UIColor(red: 1.0, green: 0.99, blue: 0.95, alpha: 1.0)
            case .artDeco: return dark ? UIColor(red: 0.07, green: 0.16, blue: 0.14, alpha: 1.0) : UIColor(red: 0.96, green: 0.93, blue: 0.85, alpha: 1.0)
            case .retroCRT: return dark ? UIColor(red: 0.12, green: 0.085, blue: 0.025, alpha: 1.0) : UIColor(red: 0.97, green: 0.93, blue: 0.84, alpha: 1.0)
            case .cinemaOLED: return dark ? UIColor(red: 0.11, green: 0.12, blue: 0.16, alpha: 1.0) : UIColor(white: 0.0, alpha: 0.06)
            case .hiFiStudio: return dark ? UIColor(red: 0.14, green: 0.155, blue: 0.20, alpha: 1.0) : UIColor(red: 0.92, green: 0.93, blue: 0.95, alpha: 1.0)
            case .minimalInk: return dark ? UIColor(white: 1.0, alpha: 0.10) : UIColor(white: 0.0, alpha: 0.045)
            case .liquidGlass: return dark ? UIColor(white: 1.0, alpha: 0.12) : UIColor(white: 0.0, alpha: 0.06)
            }
        })

        _cachedChipBorderColor = Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch tpl {
            case .cyberpunk: return dark ? UIColor(red: 0.0, green: 0.94, blue: 1.0, alpha: 0.36) : UIColor(red: 0.0, green: 0.43, blue: 0.50, alpha: 0.26)
            case .y3kChrome: return dark ? UIColor(red: 0.82, green: 0.88, blue: 0.98, alpha: 0.34) : UIColor(red: 0.30, green: 0.36, blue: 0.48, alpha: 0.20)
            case .frutigerAero: return dark ? UIColor(red: 0.40, green: 0.85, blue: 1.0, alpha: 0.40) : UIColor(red: 0.0, green: 0.52, blue: 0.78, alpha: 0.30)
            case .neoBrutal: return dark ? UIColor(red: 0.98, green: 0.95, blue: 0.88, alpha: 0.88) : UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 0.94)
            case .artDeco: return dark ? UIColor(red: 0.86, green: 0.72, blue: 0.34, alpha: 0.46) : UIColor(red: 0.56, green: 0.42, blue: 0.08, alpha: 0.30)
            case .retroCRT: return dark ? UIColor(red: 1.0, green: 0.69, blue: 0.0, alpha: 0.44) : UIColor(red: 0.63, green: 0.36, blue: 0.0, alpha: 0.30)
            case .minimalInk, .hiFiStudio: return dark ? UIColor(white: 1.0, alpha: 0.20) : UIColor(white: 0.0, alpha: 0.14)
            case .cinemaOLED: return dark ? UIColor(red: 0.90, green: 0.77, blue: 0.47, alpha: 0.26) : UIColor(white: 0.0, alpha: 0.08)
            case .liquidGlass: return dark ? UIColor(white: 1.0, alpha: 0.16) : UIColor(white: 0.0, alpha: 0.08)
            }
        })

        _cachedSurfaceCardFill = Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch tpl {
            case .cyberpunk: return dark ? UIColor(red: 0.04, green: 0.075, blue: 0.13, alpha: 0.90) : UIColor(red: 0.93, green: 0.97, blue: 0.99, alpha: 1.0)
            case .y3kChrome: return dark ? UIColor(red: 0.10, green: 0.13, blue: 0.19, alpha: 0.88) : UIColor(red: 0.94, green: 0.955, blue: 0.98, alpha: 1.0)
            case .frutigerAero: return dark ? UIColor(red: 0.06, green: 0.17, blue: 0.27, alpha: 0.84) : UIColor(red: 0.95, green: 0.99, blue: 1.0, alpha: 0.88)
            case .neoBrutal: return dark ? UIColor(red: 0.11, green: 0.11, blue: 0.10, alpha: 1.0) : UIColor.white
            case .artDeco: return dark ? UIColor(red: 0.05, green: 0.13, blue: 0.115, alpha: 0.95) : UIColor(red: 0.98, green: 0.96, blue: 0.90, alpha: 1.0)
            case .retroCRT: return dark ? UIColor(red: 0.085, green: 0.06, blue: 0.02, alpha: 0.95) : UIColor(red: 0.99, green: 0.96, blue: 0.90, alpha: 1.0)
            case .cinemaOLED: return dark ? UIColor(red: 0.06, green: 0.065, blue: 0.09, alpha: 1.0) : UIColor(white: 0.0, alpha: 0.045)
            case .hiFiStudio: return dark ? UIColor(red: 0.11, green: 0.125, blue: 0.16, alpha: 1.0) : UIColor(red: 0.95, green: 0.955, blue: 0.965, alpha: 1.0)
            case .minimalInk: return dark ? UIColor(white: 1.0, alpha: 0.07) : UIColor.white
            case .liquidGlass: return dark ? UIColor(white: 1.0, alpha: 0.09) : UIColor(white: 0.0, alpha: 0.045)
            }
        })
        colorCacheRevision &+= 1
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
                  let raw = UIImage(data: data) else { return }
            let prepared = raw.preparingForDisplay() ?? raw
            await MainActor.run {
                self.homeWallpaperImage = prepared
            }
        }
    }

    /// Pre-blurs the personal wallpaper ONCE off-MainActor with CoreImage so scrolling never runs live Gaussian blur per frame.
    private func schedulePreblurredWallpaper() {
        wallpaperBlurTask?.cancel()
        guard let source = homeWallpaperImage else {
            homeWallpaperBlurredImage = nil
            return
        }
        let radius = clampedHomeWallpaperBlur
        guard radius > 0.5 else {
            homeWallpaperBlurredImage = source
            return
        }
        wallpaperBlurTask = Task.detached(priority: .userInitiated) { [weak self] in
            let blurred = Self.renderPreblurredImage(source, radius: radius)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                self?.homeWallpaperBlurredImage = blurred ?? source
            }
        }
    }

    private nonisolated static func renderPreblurredImage(_ image: UIImage, radius: Double) -> UIImage? {
        guard let ciInput = CIImage(image: image) else { return nil }
        let clamped = ciInput.clampedToExtent()
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = clamped
        filter.radius = Float(radius * 1.45)
        guard let output = filter.outputImage?.cropped(to: ciInput.extent),
              let cg = blurCIContext.createCGImage(output, from: ciInput.extent) else { return nil }
        let ui = UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation)
        return ui.preparingForDisplay() ?? ui
    }
}

// MARK: - Haptics

enum HapticTap {
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }

    static func forTemplate(_ template: AppUIStyleTemplate) {
        switch template {
        case .liquidGlass, .frutigerAero:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        case .neoBrutal, .hiFiStudio, .cyberpunk:
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        case .minimalInk, .cinemaOLED:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .artDeco, .retroCRT, .y3kChrome:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }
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
            HStack(alignment: .center, spacing: 10) {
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
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đóng thông báo lỗi")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(app.theme.warningColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
        } else if let hud = app.hudMessage {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(hud)
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - GPU-Friendly Motion Tokens (Elastic Liquid Springs & Reduced-Motion Safe)

enum MeineMotion {
    static let revealCurve = Animation.easeOut(duration: 0.20)
    static let quickState = Animation.easeOut(duration: 0.16)
    static let drawerSpring = Animation.spring(duration: 0.34, bounce: 0.14)
    static let pillSpring = Animation.spring(duration: 0.30, bounce: 0.22)
    static let cardPress = Animation.spring(duration: 0.24, bounce: 0.18)
    static let reducedFade = Animation.easeOut(duration: 0.12)

    static func staggerDelay(for index: Int) -> Double {
        0
    }
}

/// Tactile card press style with GPU-friendly scale & opacity feedback.
struct TactileCardButtonStyle: ButtonStyle {
    var pressScale: CGFloat = 0.97
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = reduceMotion ? 1.0 : (configuration.isPressed ? pressScale : 1.0)
        configuration.label
            .scaleEffect(scale)
            .opacity(configuration.isPressed ? 0.90 : 1.0)
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.cardPress, value: configuration.isPressed)
    }
}

/// Instant, zero-stutter entrance modifier.
struct ProgressiveRevealModifier: ViewModifier {
    var index: Int
    var active: Bool

    func body(content: Content) -> some View {
        content
            .opacity(active ? 1 : 0)
    }
}

/// Zero-overhead passthrough (scrollTransition disabled for maximum 120Hz scroll smoothness).
struct ScrollRevealModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
    }
}

// MARK: - Zero-Clock Static Metal & Optical Home Canvas Backdrops (0% Idle CPU)

struct MetallicSilkBackdropView: View {
    var finish: MetallicFinish
    var dark: Bool = false
    var animated: Bool = false
    var paused: Bool = true

    var body: some View {
        let stops = dark ? finish.darkStops : finish.lightStops
        let baseCol = Color(hex: stops.base)
        let midCol = Color(hex: stops.mid)
        let shadowCol = Color(hex: stops.shadow)
        let specCol = Color(hex: stops.specular)

        Group {
            if !ProcessInfo.processInfo.isLowPowerModeEnabled && finish != .none {
                Rectangle()
                    .fill(baseCol)
                    .visualEffect { content, proxy in
                        content.colorEffect(
                            ShaderLibrary.meineMetallicSilk(
                                .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                .float(1.85),
                                .color(baseCol),
                                .color(midCol),
                                .color(shadowCol),
                                .color(specCol),
                                .float(stops.iridescence),
                                .float(stops.shimmer)
                            )
                        )
                    }
            } else {
                LinearGradient(
                    colors: [specCol.opacity(0.96), baseCol, midCol, shadowCol],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .ignoresSafeArea()
    }
}

/// Full-bleed adaptive Home & App Canvas rendered with zero-clock static Metal shaders & optical light fields (0% idle CPU).
/// Delegates heavy shader layers to an `Equatable` `StaticCanvasBackdropLayer` with `.drawingGroup(opaque: true)` so
/// scrolling or unrelated AppModel updates never re-evaluate or re-rasterize full-screen Metal backdrops.
struct MetallicCanvasBackground: View {
    @Environment(AppModel.self) private var app
    var animated: Bool = false

    private var activeSourceBgHex: String? {
        let hex = app.activeCanvasSourceDesign?.backgroundHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (hex?.isEmpty == false) ? hex : nil
    }

    var body: some View {
        let dark = app.effectiveCanvasIsDark
        let wallpaper = app.theme.homeWallpaperBlurredImage ?? app.theme.homeWallpaperImage
        StaticCanvasBackdropLayer(
            backdropMode: app.theme.homeBackdropMode,
            uiTemplate: app.theme.uiTemplate,
            metallicFinish: app.theme.metallicFinish,
            effectPalette: app.theme.homeEffectPalette,
            dark: dark,
            activeSourceBgHex: activeSourceBgHex,
            solidHSBHex: app.theme.background.baseHex,
            solidHSBSat: Int((app.theme.background.saturation * 1000).rounded()),
            solidHSBBright: Int((app.theme.background.brightness * 1000).rounded()),
            solidBackgroundColor: app.theme.backgroundColor,
            isDarkHSBCanvas: app.theme.isDarkHSBCanvas,
            wallpaperID: wallpaper.map { ObjectIdentifier($0) },
            wallpaper: wallpaper,
            allowShader: !ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        .equatable()
        .allowsHitTesting(false)
    }
}

private struct StaticCanvasBackdropLayer: View, Equatable {
    let backdropMode: HomeBackdropMode
    let uiTemplate: AppUIStyleTemplate
    let metallicFinish: MetallicFinish
    let effectPalette: AudioEffectPalette
    let dark: Bool
    let activeSourceBgHex: String?
    let solidHSBHex: String
    let solidHSBSat: Int
    let solidHSBBright: Int
    let solidBackgroundColor: Color
    let isDarkHSBCanvas: Bool
    let wallpaperID: ObjectIdentifier?
    let wallpaper: UIImage?
    let allowShader: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.backdropMode == rhs.backdropMode
            && lhs.uiTemplate == rhs.uiTemplate
            && lhs.metallicFinish == rhs.metallicFinish
            && lhs.effectPalette == rhs.effectPalette
            && lhs.dark == rhs.dark
            && lhs.activeSourceBgHex == rhs.activeSourceBgHex
            && lhs.solidHSBHex == rhs.solidHSBHex
            && lhs.solidHSBSat == rhs.solidHSBSat
            && lhs.solidHSBBright == rhs.solidHSBBright
            && lhs.isDarkHSBCanvas == rhs.isDarkHSBCanvas
            && lhs.wallpaperID == rhs.wallpaperID
            && lhs.allowShader == rhs.allowShader
    }

    private var paletteTri: (Color, Color, Color) {
        (Color(hex: effectPalette.primaryHex), Color(hex: effectPalette.secondaryHex), Color(hex: effectPalette.tertiaryHex))
    }

    @ViewBuilder
    private var templateSignatureStaticBackdrop: some View {
        let srcColor = activeSourceBgHex.map(Color.init(hex:))
        switch uiTemplate {
        case .cinemaOLED:
            ZStack {
                (dark ? (srcColor ?? Color.black) : (srcColor ?? Color(hex: "#F6F5F1")))
                RadialGradient(
                    colors: [Color(hex: "#E5C478").opacity(dark ? 0.08 : 0.10), Color.clear],
                    center: .top,
                    startRadius: 20,
                    endRadius: 360
                )
            }
            .ignoresSafeArea()
        case .hiFiStudio:
            let baseCol = dark ? (srcColor ?? Color(hex: "#161A23")) : (srcColor ?? Color(hex: "#E5E8EE"))
            let sheenCol = dark ? Color.white.opacity(0.28) : Color.white.opacity(0.68)
            Group {
                if allowShader {
                    Rectangle()
                        .fill(baseCol)
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meineBrushedAluminum(
                                    .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                    .color(baseCol),
                                    .color(sheenCol)
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    LinearGradient(
                        colors: dark
                            ? [srcColor ?? Color(hex: "#161A23"), Color(hex: "#0F1219"), Color(hex: "#191E28")]
                            : [srcColor ?? Color(hex: "#ECEEF2"), Color(hex: "#DFE3EA"), Color(hex: "#ECEEF2")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .ignoresSafeArea()
        case .minimalInk:
            let paperCol = dark ? (srcColor ?? Color(hex: "#121317")) : (srcColor ?? Color(hex: "#F7F5F0"))
            let fiberCol = dark ? Color.white.opacity(0.45) : Color(hex: "#6B5E4C")
            Group {
                if allowShader {
                    Rectangle()
                        .fill(paperCol)
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meinePaperGrain(
                                    .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                    .color(paperCol),
                                    .color(fiberCol)
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    paperCol
                }
            }
            .ignoresSafeArea()
        case .cyberpunk:
            Group {
                if allowShader && dark {
                    Rectangle()
                        .fill(srcColor ?? Color(hex: "#040812"))
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meineCyberGrid(
                                    .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                    .float(1.6),
                                    .color(Color(hex: "#00F0FF")),
                                    .color(Color(hex: "#38BDF8"))
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    LinearGradient(
                        colors: dark
                            ? [srcColor ?? Color(hex: "#040812"), Color(hex: "#02050B")]
                            : [srcColor ?? Color(hex: "#EBF5FA"), Color(hex: "#DCEEF5")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .ignoresSafeArea()
        case .y3kChrome:
            Group {
                if allowShader && dark {
                    Rectangle()
                        .fill(srcColor ?? Color(hex: "#0E121B"))
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meineY3KMercury(
                                    .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                    .float(2.1),
                                    .color(Color(hex: "#0B0E17")),
                                    .color(Color(hex: "#2B354C")),
                                    .color(Color(hex: "#E6EEF8"))
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    LinearGradient(
                        colors: dark
                            ? [srcColor ?? Color(hex: "#1A202E"), Color(hex: "#0E121B"), Color(hex: "#1E2638")]
                            : [srcColor ?? Color(hex: "#EDF1F8"), Color(hex: "#DCE3F0"), Color(hex: "#F4F7FC")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .ignoresSafeArea()
        case .frutigerAero:
            Group {
                if allowShader {
                    let skyTop = dark ? Color(hex: "#061B2B") : Color(hex: "#DCF4FF")
                    let aquaMid = dark ? Color(hex: "#0B3552") : Color(hex: "#9ADFFF")
                    let emeraldGlow = dark ? Color(hex: "#0B463F") : Color(hex: "#9BF0CE")
                    Rectangle()
                        .fill(skyTop)
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meineAeroCaustics(
                                    .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                    .float(1.9),
                                    .color(skyTop),
                                    .color(aquaMid),
                                    .color(emeraldGlow)
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    LinearGradient(
                        colors: dark
                            ? [srcColor ?? Color(hex: "#061B2B"), Color(hex: "#0A2E47"), Color(hex: "#07262E")]
                            : [srcColor ?? Color(hex: "#E4F7FF"), Color(hex: "#BEEBFF"), Color(hex: "#C8F5E0")],
                        startPoint: .top,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .ignoresSafeArea()
        case .neoBrutal:
            let paper = dark ? (srcColor ?? Color(hex: "#141413")) : (srcColor ?? Color(hex: "#FFF8E7"))
            let dot = dark ? Color(hex: "#FFF8E7") : Color(hex: "#141518")
            Group {
                if allowShader {
                    Rectangle()
                        .fill(paper)
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meineBrutalHalftone(
                                    .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                    .float(1.4),
                                    .color(paper),
                                    .color(dot),
                                    .color(Color(hex: "#E63946"))
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    paper
                }
            }
            .ignoresSafeArea()
        case .artDeco:
            Group {
                if allowShader && dark {
                    Rectangle()
                        .fill(srcColor ?? Color(hex: "#061412"))
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meineDecoSunburst(
                                    .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                    .float(1.5),
                                    .color(Color(hex: "#071B18")),
                                    .color(Color(hex: "#D4AF37")),
                                    .color(Color(hex: "#F5D67B"))
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    ZStack {
                        LinearGradient(
                            colors: dark
                                ? [srcColor ?? Color(hex: "#091F1C"), Color(hex: "#05110F")]
                                : [srcColor ?? Color(hex: "#F9F4E6"), Color(hex: "#EFE6CE")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        RadialGradient(
                            colors: [Color(hex: "#D4AF37").opacity(dark ? 0.14 : 0.12), Color.clear],
                            center: UnitPoint(x: 0.5, y: 0.16),
                            startRadius: 10,
                            endRadius: 340
                        )
                    }
                }
            }
            .ignoresSafeArea()
        case .retroCRT:
            Group {
                if allowShader && dark {
                    Rectangle()
                        .fill(srcColor ?? Color(hex: "#0B0804"))
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meineAmberCRT(
                                    .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                    .float(2.2),
                                    .color(Color(hex: "#0B0804")),
                                    .color(Color(hex: "#D98A00")),
                                    .color(Color(hex: "#FFCC4D"))
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    ZStack {
                        (dark ? (srcColor ?? Color(hex: "#0B0804")) : (srcColor ?? Color(hex: "#FBF3E0")))
                        RadialGradient(
                            colors: [Color(hex: "#FFB000").opacity(dark ? 0.10 : 0.08), Color.clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 380
                        )
                    }
                }
            }
            .ignoresSafeArea()
        case .liquidGlass:
            // Sculpted zero-clock optical caustic light field on an opaque RGB base cached via `.drawingGroup(opaque: true)`!
            ZStack {
                if let srcColor {
                    srcColor
                    RadialGradient(
                        colors: dark
                            ? [Color(hex: "#38BDF8").opacity(0.16), Color(hex: "#6366F1").opacity(0.08), Color.clear]
                            : [Color.white.opacity(0.45), Color(hex: "#BAE6FD").opacity(0.22), Color.clear],
                        center: UnitPoint(x: 0.15, y: 0.08),
                        startRadius: 20,
                        endRadius: 420
                    )
                } else if allowShader {
                    Rectangle()
                        .fill(dark ? Color(hex: "#070D1B") : Color(hex: "#ECF3FC"))
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.meineLiquidGlassCanvas(
                                    .float2(Float(max(proxy.size.width, 2)), Float(max(proxy.size.height, 2))),
                                    .float(dark ? 1.0 : 0.0)
                                )
                            )
                        }
                        .drawingGroup(opaque: true)
                } else {
                    if dark {
                        LinearGradient(
                            colors: [Color(hex: "#081020"), Color(hex: "#060A14"), Color(hex: "#0B1124")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    } else {
                        LinearGradient(
                            colors: [Color(hex: "#E9F2FC"), Color(hex: "#F3F5FB"), Color(hex: "#EEEFF9")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    RadialGradient(
                        colors: dark
                            ? [Color(hex: "#2563EB").opacity(0.24), Color(hex: "#0EA5E9").opacity(0.12), Color.clear]
                            : [Color(hex: "#93C5FD").opacity(0.36), Color(hex: "#BAE6FD").opacity(0.18), Color.clear],
                        center: UnitPoint(x: 0.14, y: 0.08),
                        startRadius: 20,
                        endRadius: 440
                    )
                    RadialGradient(
                        colors: dark
                            ? [Color(hex: "#6366F1").opacity(0.20), Color.clear]
                            : [Color(hex: "#C4B5FD").opacity(0.28), Color.clear],
                        center: UnitPoint(x: 0.88, y: 0.44),
                        startRadius: 20,
                        endRadius: 400
                    )
                    RadialGradient(
                        colors: dark
                            ? [Color(hex: "#0EA5E9").opacity(0.14), Color.clear]
                            : [Color(hex: "#F5D0FE").opacity(0.22), Color.clear],
                        center: UnitPoint(x: 0.22, y: 0.88),
                        startRadius: 20,
                        endRadius: 380
                    )
                }
            }
            .ignoresSafeArea()
        }
    }

    var body: some View {
        let srcColor = activeSourceBgHex.map(Color.init(hex:))
        Group {
            switch backdropMode {
            case .solidHSB:
                if let srcColor {
                    srcColor.ignoresSafeArea()
                } else {
                    ((dark && !isDarkHSBCanvas)
                        ? Color(hex: "#07080C")
                        : solidBackgroundColor)
                        .ignoresSafeArea()
                }

            case .metallicSilk:
                if uiTemplate == .liquidGlass && metallicFinish != .none {
                    ZStack {
                        MetallicSilkBackdropView(
                            finish: metallicFinish,
                            dark: dark,
                            animated: false,
                            paused: true
                        )
                        if let srcColor {
                            srcColor.opacity(dark ? 0.56 : 0.42).ignoresSafeArea()
                        } else {
                            LinearGradient(
                                colors: dark
                                    ? [Color.black.opacity(0.14), Color.clear, Color.black.opacity(0.18)]
                                    : [Color.white.opacity(0.10), Color.clear, Color.white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .ignoresSafeArea()
                        }
                    }
                    .drawingGroup(opaque: true)
                } else {
                    templateSignatureStaticBackdrop
                }

            case .matrixRain:
                let headCol = effectPalette == .albumAuto ? Color(hex: "#B7FFD0") : Color(hex: effectPalette.tertiaryHex)
                let trailCol = effectPalette == .albumAuto ? Color(hex: "#00E65A") : Color(hex: effectPalette.primaryHex)
                Group {
                    if allowShader {
                        Rectangle()
                            .fill(Color(hex: "#020604"))
                            .visualEffect { content, proxy in
                                content.colorEffect(
                                    ShaderLibrary.meineMatrixRain(
                                        .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                        .float(2.4),
                                        .color(headCol),
                                        .color(trailCol)
                                    )
                                )
                            }
                            .drawingGroup(opaque: true)
                    } else {
                        LinearGradient(
                            colors: [Color(hex: "#030B06"), trailCol.opacity(0.24), Color(hex: "#020604")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
                .ignoresSafeArea()

            case .hollowGradient:
                let (c0, c1, c2) = paletteTri
                Group {
                    if allowShader {
                        Rectangle()
                            .fill(Color(hex: "#05070E"))
                            .visualEffect { content, proxy in
                                content.colorEffect(
                                    ShaderLibrary.meineHollowGradient(
                                        .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                        .float(2.2),
                                        .color(c0),
                                        .color(c1),
                                        .color(c2)
                                    )
                                )
                            }
                            .drawingGroup(opaque: true)
                    } else {
                        ZStack {
                            Color(hex: "#05070E")
                            RadialGradient(
                                colors: [Color.clear, c0.opacity(0.35), c1.opacity(0.45)],
                                center: .center,
                                startRadius: 80,
                                endRadius: 340
                            )
                        }
                    }
                }
                .ignoresSafeArea()

            case .auroraHalo:
                let (c0, c1, c2) = paletteTri
                Group {
                    if allowShader {
                        Rectangle()
                            .fill(Color(hex: "#05070E"))
                            .visualEffect { content, proxy in
                                content.colorEffect(
                                    ShaderLibrary.meineAuroraHalo(
                                        .float2(Float(max(proxy.size.width, 1)), Float(max(proxy.size.height, 1))),
                                        .float(2.6),
                                        .color(c0),
                                        .color(c1),
                                        .color(c2)
                                    )
                                )
                            }
                            .drawingGroup(opaque: true)
                    } else {
                        LinearGradient(
                            colors: [Color(hex: "#060914"), c0.opacity(0.35), Color(hex: "#05070E")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .ignoresSafeArea()

            case .personalPhoto:
                ZStack {
                    if let wallpaper {
                        Color.clear
                            .overlay {
                                Image(uiImage: wallpaper)
                                    .resizable()
                                    .scaledToFill()
                            }
                            .clipped()
                        LinearGradient(
                            colors: [Color.black.opacity(0.34), Color.black.opacity(0.26), Color.black.opacity(0.48)],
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

/// Rich live-geometry 10-paradigm UI Style Picker — each card previews the real silhouette, material, border & tagline of its design world.
struct AppUITemplatePickerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var showHeader: Bool = true
    var onSelect: ((AppUIStyleTemplate) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showHeader {
                Text("Phong cách giao diện")
                    .font(.subheadline.weight(.semibold))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(AppUIStyleTemplate.allCases) { tpl in
                        let picked = app.theme.uiTemplate == tpl
                        Button {
                            HapticTap.forTemplate(tpl)
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                app.theme.applyUITemplate(tpl)
                            }
                            app.persistSoon()
                            onSelect?(tpl)
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                templateMiniatureStage(for: tpl, picked: picked)
                                    .frame(width: 146, height: 84)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 4) {
                                        Text(tpl.title)
                                            .font(.system(.caption, design: tpl.displayFontDesign).weight(picked ? .bold : .semibold))
                                            .foregroundStyle(picked ? app.theme.filledAccentColor : .primary)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        if picked {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(app.theme.filledAccentColor)
                                        }
                                    }
                                    Text(tpl.tagline)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 2)
                            }
                            .frame(width: 146)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(tpl.title) — \(tpl.tagline)")
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                .padding(.vertical, 3)
            }
        }
    }

    @ViewBuilder
    private func templateMiniatureStage(for tpl: AppUIStyleTemplate, picked: Bool) -> some View {
        let shape = tpl.cardShape(cornerRadiusOverride: tpl == .cyberpunk ? 10 : (tpl == .artDeco ? 8 : min(tpl.cardCornerRadius, 18)))
        let accent = Color(hex: tpl.forcesDarkCanvas ? tpl.preferredAccentDarkHex : tpl.preferredAccentLightHex)
        let cardFill: Color = {
            switch tpl {
            case .cyberpunk: return Color(hex: "#0A1526").opacity(0.92)
            case .y3kChrome: return Color(hex: "#263042").opacity(0.92)
            case .frutigerAero: return Color.white.opacity(0.82)
            case .neoBrutal: return Color.white
            case .artDeco: return Color(hex: "#0D2420")
            case .retroCRT: return Color(hex: "#181105")
            case .cinemaOLED: return Color(hex: "#101218")
            case .hiFiStudio: return Color(hex: "#202430")
            case .minimalInk: return Color.white
            case .liquidGlass: return Color.white.opacity(0.76)
            }
        }()

        ZStack {
            // 1. Paradigm signature miniature backdrop
            switch tpl {
            case .cyberpunk:
                ZStack {
                    LinearGradient(colors: [Color(hex: "#030710"), Color(hex: "#081424")], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Canvas { ctx, size in
                        var grid = Path()
                        for x in stride(from: CGFloat(14), to: size.width, by: 16) {
                            grid.move(to: CGPoint(x: x, y: 0))
                            grid.addLine(to: CGPoint(x: x, y: size.height))
                        }
                        for y in stride(from: CGFloat(14), to: size.height, by: 16) {
                            grid.move(to: CGPoint(x: 0, y: y))
                            grid.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        ctx.stroke(grid, with: .color(Color(hex: "#00F0FF").opacity(0.14)), lineWidth: 0.6)
                    }
                }
            case .y3kChrome:
                LinearGradient(
                    colors: [Color(hex: "#0E121C"), Color(hex: "#4A5872"), Color(hex: "#E2E8F0").opacity(0.42), Color(hex: "#141925")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .frutigerAero:
                ZStack {
                    LinearGradient(colors: [Color(hex: "#DDF5FF"), Color(hex: "#7BD8FF"), Color(hex: "#A8F5CA")], startPoint: .top, endPoint: .bottomTrailing)
                    Circle()
                        .strokeBorder(Color.white.opacity(0.75), lineWidth: 1.2)
                        .background(Circle().fill(Color.white.opacity(0.22)))
                        .frame(width: 26, height: 26)
                        .offset(x: 42, y: -22)
                }
            case .neoBrutal:
                Color(hex: "#FFF8E7")
            case .artDeco:
                ZStack {
                    LinearGradient(colors: [Color(hex: "#0A221E"), Color(hex: "#05110F")], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [Color(hex: "#D4AF37").opacity(0.28), .clear], center: .top, startRadius: 2, endRadius: 72)
                }
            case .retroCRT:
                ZStack {
                    Color(hex: "#0B0804")
                    RadialGradient(colors: [Color(hex: "#FFB000").opacity(0.22), .clear], center: .center, startRadius: 4, endRadius: 70)
                }
            case .cinemaOLED:
                ZStack {
                    Color.black
                    RadialGradient(colors: [Color(hex: "#E5C478").opacity(0.20), .clear], center: .top, startRadius: 2, endRadius: 72)
                }
            case .hiFiStudio:
                LinearGradient(colors: [Color(hex: "#20242E"), Color(hex: "#12141B"), Color(hex: "#0B0D12")], startPoint: .top, endPoint: .bottom)
            case .minimalInk:
                Color(hex: "#F7F5F0")
            case .liquidGlass:
                LinearGradient(colors: [Color(hex: "#E8F0FA"), Color(hex: "#D2E2F4"), Color(hex: "#EEF3FA")], startPoint: .topLeading, endPoint: .bottomTrailing)
            }

            // 2. Miniature UI anatomy (Card + CTA + TabBar sliver in paradigm's true geometry)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: tpl == .minimalInk || tpl == .neoBrutal ? 2 : (tpl == .cyberpunk || tpl == .retroCRT ? 2 : 5), style: .continuous)
                        .fill(accent.opacity(tpl == .y3kChrome ? 0.90 : 0.92))
                        .frame(width: 22, height: 22)
                        .overlay(
                            Image(systemName: tpl.symbol)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(tpl.forcesDarkCanvas ? Color(hex: "#070B12") : .white)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Capsule()
                            .fill((tpl == .retroCRT ? Color(hex: "#FFB000") : (tpl.forcesDarkCanvas ? Color.white : Color(hex: "#141518"))).opacity(0.84))
                            .frame(width: 58, height: 4)
                        Capsule()
                            .fill((tpl == .retroCRT ? Color(hex: "#FFB000") : (tpl.forcesDarkCanvas ? Color.white : Color(hex: "#141518"))).opacity(0.34))
                            .frame(width: 38, height: 3)
                    }
                    Spacer(minLength: 0)
                    if tpl == .hiFiStudio {
                        Circle()
                            .fill(Color(hex: "#FF6B2B"))
                            .frame(width: 5, height: 5)
                            .shadow(color: Color(hex: "#FF6B2B").opacity(0.8), radius: 2)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(cardFill, in: tpl.cardShape(cornerRadiusOverride: tpl == .cyberpunk ? 6 : (tpl == .neoBrutal ? 2 : 8)))
                .overlay(
                    tpl.cardShape(cornerRadiusOverride: tpl == .cyberpunk ? 6 : (tpl == .neoBrutal ? 2 : 8))
                        .strokeBorder(
                            miniatureCardBorder(for: tpl),
                            lineWidth: tpl == .neoBrutal ? 1.5 : 0.75
                        )
                )
                .shadow(
                    color: tpl == .neoBrutal ? Color(hex: "#141518") : .clear,
                    radius: 0,
                    x: tpl == .neoBrutal ? 2.5 : 0,
                    y: tpl == .neoBrutal ? 2.5 : 0
                )

                // Mini CTA + floating bar sliver
                HStack(spacing: 6) {
                    tpl.controlShape()
                        .fill(
                            tpl == .y3kChrome
                                ? AnyShapeStyle(LinearGradient(colors: [.white, Color(hex: "#CBD5E1")], startPoint: .top, endPoint: .bottom))
                                : (tpl == .frutigerAero
                                    ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#38BDF8"), Color(hex: "#0077B6")], startPoint: .top, endPoint: .bottom))
                                    : AnyShapeStyle(accent))
                        )
                        .frame(width: 44, height: 12)
                        .overlay(
                            tpl.controlShape().strokeBorder(tpl == .neoBrutal ? Color(hex: "#141518") : .clear, lineWidth: 1.2)
                        )
                    tpl.pillShape()
                        .fill(cardFill)
                        .frame(height: 12)
                        .overlay(
                            tpl.pillShape()
                                .strokeBorder(tpl == .neoBrutal ? Color(hex: "#141518") : accent.opacity(0.40), lineWidth: tpl == .neoBrutal ? 1.2 : 0.65)
                        )
                }
            }
            .padding(10)
        }
        .clipShape(shape)
        .overlay {
            if tpl == .cyberpunk {
                shape.strokeBorder(Color(hex: "#00F0FF").opacity(picked ? 0.95 : 0.45), lineWidth: picked ? 1.8 : 0.9)
                CyberCornerBrackets(color: Color(hex: "#00F0FF"), cut: 10, legLength: 7, lineWidth: picked ? 1.7 : 1.1)
            } else if tpl == .artDeco {
                shape.strokeBorder(Color(hex: "#D4AF37").opacity(picked ? 0.95 : 0.55), lineWidth: picked ? 1.8 : 1.0)
                DecoCornerOrnaments(color: Color(hex: "#F5D67B").opacity(0.75), step: 7)
            } else if tpl == .y3kChrome {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white, Color(hex: "#67E8F9"), Color(hex: "#E879F9"), Color(hex: "#A5B4FC"), .white],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: picked ? 2.1 : 1.2
                )
            } else if tpl == .neoBrutal {
                shape.strokeBorder(Color(hex: "#141518"), lineWidth: picked ? 2.4 : 1.6)
            } else if tpl == .retroCRT {
                shape.strokeBorder(Color(hex: "#FFB000").opacity(picked ? 0.95 : 0.50), lineWidth: picked ? 1.9 : 1.0)
            } else {
                shape.strokeBorder(
                    picked ? app.theme.filledAccentColor : (tpl == .cinemaOLED ? Color(hex: "#E5C478").opacity(0.40) : Color.primary.opacity(0.16)),
                    lineWidth: picked ? 2.1 : 0.85
                )
            }
        }
    }

    private func miniatureCardBorder(for tpl: AppUIStyleTemplate) -> Color {
        switch tpl {
        case .cyberpunk: return Color(hex: "#00F0FF").opacity(0.50)
        case .y3kChrome: return Color.white.opacity(0.45)
        case .neoBrutal: return Color(hex: "#141518")
        case .artDeco: return Color(hex: "#D4AF37").opacity(0.65)
        case .retroCRT: return Color(hex: "#FFB000").opacity(0.60)
        case .frutigerAero: return Color(hex: "#0077B6").opacity(0.35)
        case .cinemaOLED: return Color(hex: "#E5C478").opacity(0.40)
        case .minimalInk: return Color.black.opacity(0.16)
        case .hiFiStudio, .liquidGlass: return Color.white.opacity(0.22)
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

/// Single cohesive ButtonStyle that structurally morphs across all 10 `AppUIStyleTemplate` paradigms
/// with guaranteed 44pt touch targets, single-line scaling, and `accessibilityReduceMotion`.
struct MeineButtonStyle: ButtonStyle {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.colorScheme) private var colorScheme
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
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let dark = colorScheme == .dark
        let shape = tpl.controlShape()
        let borderWidth = tpl.borderWidth
        let primaryFill = app?.theme.filledAccentColor ?? Color(hex: "#177A94")
        let primaryInk = app?.theme.filledAccentInkColor ?? .white
        let neutralFill = app?.theme.chipUnselectedFill ?? Color.primary.opacity(0.06)
        let subtleFill = app?.theme.surfaceCardFill ?? Color.primary.opacity(0.045)
        let neutralBorder = app?.theme.chipBorderColor ?? Color.primary.opacity(0.09)
        let destructive = app?.theme.destructiveColor ?? Color.red

        let ink: Color = {
            if let customInk { return customInk }
            switch role {
            case .primary:
                if tpl == .frutigerAero { return .white }
                if tpl == .artDeco || ((tpl == .y3kChrome || tpl == .retroCRT) && dark) { return Color(hex: "#090D16") }
                return primaryInk
            case .secondary:
                if tpl == .retroCRT && dark { return Color(hex: "#FFD966") }
                return Color.primary
            case .subtle: return primaryFill
            case .destructive: return destructive
            }
        }()

        let backgroundStyle: AnyShapeStyle = {
            if let customFill { return AnyShapeStyle(customFill) }
            switch role {
            case .primary:
                if tpl == .y3kChrome {
                    return AnyShapeStyle(
                        LinearGradient(
                            colors: dark
                                ? [Color.white, Color(hex: "#DCE4F0"), Color(hex: "#A8B6CA")]
                                : [Color(hex: "#4B5874"), Color(hex: "#2E384E")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                if tpl == .cyberpunk {
                    return AnyShapeStyle(
                        LinearGradient(
                            colors: dark
                                ? [Color(hex: "#3AF8FF"), Color(hex: "#00D6EB")]
                                : [Color(hex: "#007C8F"), Color(hex: "#005E6E")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
                if tpl == .frutigerAero {
                    return AnyShapeStyle(
                        LinearGradient(
                            colors: [Color(hex: "#0077B6"), Color(hex: "#005B94"), Color(hex: "#004473")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                if tpl == .artDeco {
                    return AnyShapeStyle(
                        LinearGradient(
                            colors: [Color(hex: "#F5D67B"), Color(hex: "#D4AF37"), Color(hex: "#A68022")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
                return AnyShapeStyle(primaryFill)
            case .secondary:
                if tpl == .y3kChrome && dark {
                    return AnyShapeStyle(
                        LinearGradient(
                            colors: [Color(hex: "#263044"), Color(hex: "#151B27")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                if tpl == .hiFiStudio && dark {
                    return AnyShapeStyle(
                        LinearGradient(
                            colors: [Color(hex: "#242834"), Color(hex: "#181B24")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                return AnyShapeStyle(neutralFill)
            case .subtle:
                return AnyShapeStyle(subtleFill)
            case .destructive:
                return AnyShapeStyle(destructive.opacity(0.13))
            }
        }()

        let brutalPress = tpl == .neoBrutal && configuration.isPressed && !reduceMotion

        configuration.label
            .font(.system(compact ? .caption : .subheadline, design: tpl.labelFontDesign).weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .foregroundStyle(ink)
            .padding(.horizontal, compact ? 12 : 14)
            .frame(minWidth: 44, maxWidth: fullWidth ? .infinity : nil, minHeight: compact ? 40 : 44)
            .background {
                ZStack {
                    shape.fill(backgroundStyle)
                    if tpl == .frutigerAero && (role == .primary || role == .secondary) {
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(role == .primary ? 0.22 : 0.45), .clear],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.34)
                            )
                        )
                    } else if tpl == .liquidGlass && (role == .primary || role == .secondary) {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(role == .primary ? 0.24 : (dark ? 0.14 : 0.55)),
                                    Color.white.opacity(0.02),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                if role == .destructive {
                    shape.strokeBorder(destructive.opacity(0.32), lineWidth: borderWidth)
                } else if tpl == .neoBrutal {
                    shape.strokeBorder(dark ? Color(hex: "#FFF8E7") : Color(hex: "#141518"), lineWidth: 1.8)
                } else if tpl == .y3kChrome {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: role == .primary
                                ? [.white, Color(hex: "#67E8F9"), Color(hex: "#E879F9"), .white]
                                : [Color.white.opacity(dark ? 0.34 : 0.18), Color(hex: "#67E8F9").opacity(0.24), Color.white.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: role == .primary ? 1.25 : 1.0
                    )
                } else if tpl == .artDeco {
                    shape.strokeBorder(Color(hex: "#F5D67B").opacity(role == .primary ? 0.70 : 0.45), lineWidth: 1.05)
                } else if tpl == .retroCRT {
                    shape.strokeBorder(Color(hex: "#FFB000").opacity(role == .primary ? 0.85 : 0.46), lineWidth: 1.05)
                } else if tpl == .cyberpunk {
                    shape.strokeBorder(
                        role == .primary ? Color.white.opacity(0.45) : neutralBorder,
                        lineWidth: 1.0
                    )
                } else if tpl == .hiFiStudio && role != .primary {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(dark ? 0.22 : 0.35), Color.black.opacity(dark ? 0.50 : 0.16)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.05
                    )
                } else if tpl == .liquidGlass {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: role == .primary
                                ? [Color.white.opacity(0.50), Color.white.opacity(0.12), Color.white.opacity(0.25)]
                                : [Color.white.opacity(dark ? 0.30 : 0.82), neutralBorder, Color.white.opacity(dark ? 0.12 : 0.40)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                } else if role != .primary {
                    shape.strokeBorder(neutralBorder, lineWidth: borderWidth)
                }
            }
            .meineOptionalShadow(
                color: tpl == .neoBrutal
                    ? (dark ? Color(hex: "#FFF8E7").opacity(0.85) : Color(hex: "#141518"))
                    : ((tpl == .cyberpunk && role == .primary && dark) ? Color(hex: "#00F0FF").opacity(0.24)
                        : ((tpl == .retroCRT && role == .primary && dark) ? Color(hex: "#FFB000").opacity(0.28) : nil)),
                radius: tpl == .neoBrutal ? 0 : 8,
                x: tpl == .neoBrutal ? (brutalPress ? 0 : 3) : 0,
                y: tpl == .neoBrutal ? (brutalPress ? 0 : 3) : 2
            )
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? 0.97 : 1.0))
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.45)
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.cardPress, value: configuration.isPressed)
    }
}

/// Unified theme-aware transport & play/pause control style for player stages & mini-bars.
enum MeinePlayerControlRole: Sendable {
    case primaryPlay
    case secondaryTransport
}

struct MeinePlayerControlStyle: ButtonStyle {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var role: MeinePlayerControlRole = .primaryPlay
    var stageInk: Color = .white
    var stageInverseInk: Color = Color(hex: "#0B0E14")
    var accent: Color = Color(hex: "#7DD3FC")
    var size: CGFloat = 68

    private func primaryPlayShadowColor(for tpl: AppUIStyleTemplate) -> Color {
        switch tpl {
        case .cyberpunk: return Color(hex: "#00F0FF").opacity(0.32)
        case .retroCRT: return Color(hex: "#FFB000").opacity(0.35)
        case .neoBrutal: return Color(hex: "#141518")
        case .y3kChrome: return Color.white.opacity(0.24)
        default: return Color.black.opacity(0.22)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let shape = role == .primaryPlay ? tpl.playOrbShape() : tpl.pillShape()

        Group {
            if role == .primaryPlay {
                configuration.label
                    .foregroundStyle(
                        (tpl == .cyberpunk || tpl == .y3kChrome || tpl == .cinemaOLED || tpl == .artDeco || tpl == .retroCRT)
                            ? Color(hex: "#070B12")
                            : (tpl == .liquidGlass ? stageInk : (tpl == .frutigerAero || tpl == .neoBrutal ? .white : stageInverseInk))
                    )
                    .frame(width: size, height: size)
                    .background {
                        switch tpl {
                        case .cyberpunk:
                            shape.fill(LinearGradient(colors: [Color(hex: "#3AF8FF"), Color(hex: "#00D6EB")], startPoint: .topLeading, endPoint: .bottomTrailing))
                        case .y3kChrome:
                            shape.fill(LinearGradient(colors: [.white, Color(hex: "#CBD5E1"), Color(hex: "#94A3B8")], startPoint: .top, endPoint: .bottom))
                        case .frutigerAero:
                            shape.fill(LinearGradient(colors: [Color(hex: "#0077B6"), Color(hex: "#004E89")], startPoint: .top, endPoint: .bottom))
                        case .neoBrutal:
                            shape.fill(Color(hex: "#E63946"))
                        case .artDeco:
                            shape.fill(LinearGradient(colors: [Color(hex: "#F5D67B"), Color(hex: "#D4AF37")], startPoint: .topLeading, endPoint: .bottomTrailing))
                        case .retroCRT:
                            shape.fill(Color(hex: "#FFB000"))
                        case .cinemaOLED:
                            shape.fill(Color(hex: "#E5C478"))
                        case .liquidGlass:
                            ZStack {
                                shape.fill(stageInk.opacity(0.22))
                                shape.fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.46), Color.white.opacity(0.08), Color.clear],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            }
                        case .hiFiStudio, .minimalInk:
                            shape.fill(stageInk)
                        }
                    }
                    .overlay {
                        switch tpl {
                        case .cyberpunk:
                            shape.strokeBorder(Color.white.opacity(0.65), lineWidth: 1.2)
                        case .y3kChrome:
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [.white, Color(hex: "#67E8F9"), Color(hex: "#E879F9"), .white],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.6
                            )
                        case .frutigerAero:
                            shape.strokeBorder(Color.white.opacity(0.65), lineWidth: 1.4)
                        case .neoBrutal:
                            shape.strokeBorder(Color(hex: "#141518"), lineWidth: 2.0)
                        case .artDeco:
                            shape.strokeBorder(Color(hex: "#FFF3C4").opacity(0.65), lineWidth: 1.2)
                        case .retroCRT:
                            shape.strokeBorder(Color(hex: "#FFE599").opacity(0.80), lineWidth: 1.2)
                        case .hiFiStudio:
                            shape.strokeBorder(Color(hex: "#FF6B2B").opacity(0.75), lineWidth: 1.5)
                        case .cinemaOLED:
                            shape.strokeBorder(Color.white.opacity(0.32), lineWidth: 0.9)
                        case .liquidGlass:
                            MeineCrystalBevelOverlay(shape: shape, isDark: true, chromatic: true, pressGlow: configuration.isPressed ? 0.40 : 0.14)
                        case .minimalInk:
                            shape.strokeBorder(stageInk.opacity(0.15), lineWidth: 0.8)
                        }
                    }
                    .meineOptionalShadow(
                        color: tpl == .minimalInk ? nil : primaryPlayShadowColor(for: tpl),
                        radius: tpl == .neoBrutal ? 0 : 12,
                        x: tpl == .neoBrutal ? 3 : 0,
                        y: tpl == .neoBrutal ? 3 : 4
                    )
            } else {
                configuration.label
                    .foregroundStyle(stageInk)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(stageInk.opacity(tpl == .liquidGlass ? 0.14 : 0.10), in: shape)
                    .overlay {
                        if tpl == .liquidGlass {
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.55), Color.white.opacity(0.10), Color.white.opacity(0.28)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.95
                            )
                        } else {
                            shape.strokeBorder(stageInk.opacity(0.16), lineWidth: 0.75)
                        }
                    }
            }
        }
        .opacity(configuration.isPressed ? 0.82 : 1.0)
    }
}

/// Unified semantic choice chip honoring active `AppUIStyleTemplate` geometry, borders & Hi-Fi LED status pip.
struct MeineChoiceChip: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    var title: String
    var systemImage: String? = nil
    var isSelected: Bool
    var fullWidth: Bool = false
    var action: () -> Void

    var body: some View {
        let tpl = app.theme.uiTemplate
        let shape = tpl.pillShape()
        let dark = colorScheme == .dark
        let brutalStroke = dark ? Color(hex: "#FFF8E7") : Color(hex: "#141518")
        Button {
            HapticTap.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                if tpl == .hiFiStudio && isSelected {
                    Circle()
                        .fill(app.theme.chipSelectedInk)
                        .frame(width: 5, height: 5)
                }
                if let systemImage, !systemImage.isEmpty {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.system(.caption, design: tpl.labelFontDesign).weight(isSelected ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(isSelected ? app.theme.chipSelectedInk : app.theme.chipUnselectedInk)
            .padding(.horizontal, 13)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 34)
            .background {
                if tpl == .liquidGlass {
                    if isSelected {
                        ZStack {
                            shape.fill(app.theme.chipSelectedFill)
                            shape.fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.32), Color.white.opacity(0.05), Color.clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        }
                    } else {
                        shape.fill(
                            LinearGradient(
                                colors: dark
                                    ? [Color.white.opacity(0.13), Color.white.opacity(0.05)]
                                    : [Color.white.opacity(0.62), Color.white.opacity(0.36)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                } else {
                    shape.fill(isSelected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill)
                }
            }
            .overlay {
                if tpl == .liquidGlass {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: isSelected
                                ? [Color.white.opacity(0.68), Color.white.opacity(0.12), Color.white.opacity(0.34)]
                                : (dark
                                    ? [Color.white.opacity(0.34), Color.white.opacity(0.06), Color.white.opacity(0.18)]
                                    : [Color.white.opacity(0.96), Color.black.opacity(0.06), Color.white.opacity(0.62)]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isSelected ? 1.0 : 0.85
                    )
                } else {
                    shape.strokeBorder(
                        isSelected
                            ? (tpl == .y3kChrome ? Color.white.opacity(0.55) : (tpl == .neoBrutal ? brutalStroke : Color.clear))
                            : (tpl == .neoBrutal ? brutalStroke : app.theme.chipBorderColor),
                        lineWidth: tpl.borderWidth
                    )
                }
            }
            .meineOptionalShadow(
                color: tpl == .neoBrutal
                    ? brutalStroke.opacity(dark ? 0.85 : 1.0)
                    : (tpl == .liquidGlass && isSelected ? app.theme.filledAccentColor.opacity(dark ? 0.28 : 0.20) : nil),
                radius: tpl == .neoBrutal ? 0 : 6,
                x: tpl == .neoBrutal ? 2 : 0,
                y: tpl == .neoBrutal ? 2 : 2
            )
            .frame(minHeight: 44)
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
    @Environment(AppModel.self) private var app: AppModel?
    var text: String
    var isLive: Bool = false
    var accent: Color = Color(hex: "#219EBC")

    var body: some View {
        let shape = (app?.theme.uiTemplate ?? .liquidGlass).pillShape()
        HStack(spacing: 6) {
            if isLive {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(.caption2, design: (app?.theme.uiTemplate ?? .liquidGlass).labelFontDesign).weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: shape)
        .overlay(shape.strokeBorder(accent.opacity(0.24), lineWidth: 0.65))
    }
}

/// Clean minimalist section header.
struct XyrisSectionHeader: View {
    @Environment(AppModel.self) private var app: AppModel?
    var indexLabel: String? = nil
    var title: String
    var subtitle: String? = nil
    var accent: Color = Color(hex: "#177A94")
    var ink: Color = .primary
    var secondaryInk: Color = .secondary

    var body: some View {
        let design = app?.theme.displayFontDesign ?? .default
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(.title3, design: design).weight(.bold))
                .foregroundStyle(ink)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
            }
        }
    }
}

/// Iconic 2007 Frutiger Aero curved top-half glossy glass meniscus dome.
private struct AeroGlossMeniscusShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard rect.width > 4, rect.height > 4 else { return p }
        let midY = rect.height * 0.46
        let dipY = rect.height * 0.56
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: midY))
        p.addQuadCurve(
            to: CGPoint(x: 0, y: midY),
            control: CGPoint(x: rect.midX, y: dipY)
        )
        p.closeSubpath()
        return p
    }
}

/// Single-pass static horizontal scanline / micro-texture overlay (0fps GPU cost) for Retro CRT & Cyberpunk HUD cards.
private struct TactileScanlineOverlay: View {
    var color: Color
    var spacing: CGFloat = 3.0

    var body: some View {
        Canvas { ctx, size in
            guard size.height > 8 else { return }
            var path = Path()
            var y: CGFloat = 1
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += spacing
            }
            ctx.stroke(path, with: .color(color), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }
}

/// Single-pass gilded double-pinstripe & top-keystone frame for Art Deco cards & chrome.
private struct DecoDoubleFrameOverlay: View {
    var color: Color
    var step: CGFloat = 8

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 40, size.height > 28 else { return }
            let inset: CGFloat = 4.0
            let innerPath = SteppedDecoRectangle(step: max(4, step - 2), insetAmount: inset)
                .path(in: CGRect(origin: .zero, size: size))
            ctx.stroke(innerPath, with: .color(color.opacity(0.55)), lineWidth: 0.7)

            // Top center Art Deco diamond keystone
            let cx = size.width * 0.5
            let d: CGFloat = 3.2
            var diamond = Path()
            diamond.move(to: CGPoint(x: cx, y: inset - d))
            diamond.addLine(to: CGPoint(x: cx + d * 1.4, y: inset))
            diamond.addLine(to: CGPoint(x: cx, y: inset + d))
            diamond.addLine(to: CGPoint(x: cx - d * 1.4, y: inset))
            diamond.closeSubpath()
            ctx.fill(diamond, with: .color(color.opacity(0.9)))
        }
        .allowsHitTesting(false)
    }
}

/// Precision corner micro-rivets for anodized Hi-Fi Studio machined aluminum hardware panels.
private struct HiFiCornerRivetsOverlay: View {
    var color: Color

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 48, size.height > 36 else { return }
            let m: CGFloat = 6.5
            let r: CGFloat = 1.6
            let pts = [
                CGPoint(x: m, y: m),
                CGPoint(x: size.width - m, y: m),
                CGPoint(x: m, y: size.height - m),
                CGPoint(x: size.width - m, y: size.height - m)
            ]
            for pt in pts {
                let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Optical Liquid Glass Primitives (iOS 26 Native `.glassEffect` + Crisp Optical CABackdropLayer & Metal SDF Optics on iOS 18–25)

/// Static native `UIBlurEffect` backdrop for iOS 18–25 (zero `UIViewPropertyAnimator`s, zero `NotificationCenter` observers).
/// Maps `blurFraction` directly to Apple's hardware-cached material tiers (returning `nil` below 0.20 for ultra-clear crystal lenses).
struct MeineOpticalBackdropView: UIViewRepresentable {
    var blurFraction: CGFloat = 0.34
    var isDark: Bool = false

    func makeUIView(context: Context) -> MeineOpticalBlurUIView {
        MeineOpticalBlurUIView(blurFraction: blurFraction, isDark: isDark)
    }

    func updateUIView(_ uiView: MeineOpticalBlurUIView, context: Context) {
        uiView.configure(blurFraction: blurFraction, isDark: isDark)
    }

    static func dismantleUIView(_ uiView: MeineOpticalBlurUIView, coordinator: ()) {
        uiView.teardownOpticalBlur()
    }
}

final class MeineOpticalBlurUIView: UIVisualEffectView {
    private var appliedStyle: UIBlurEffect.Style?
    private var appliedHasEffect: Bool = false

    init(blurFraction: CGFloat, isDark: Bool) {
        super.init(effect: nil)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true
        configure(blurFraction: blurFraction, isDark: isDark)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func resolvedStyle(blurFraction: CGFloat, isDark: Bool) -> UIBlurEffect.Style? {
        if UIAccessibility.isReduceTransparencyEnabled {
            return isDark ? .systemMaterialDark : .systemMaterialLight
        }
        if blurFraction < 0.20 {
            return nil
        } else if blurFraction < 0.36 {
            return isDark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight
        } else if blurFraction < 0.56 {
            return isDark ? .systemThinMaterialDark : .systemThinMaterialLight
        } else if blurFraction < 0.78 {
            return isDark ? .systemMaterialDark : .systemMaterialLight
        } else {
            return isDark ? .systemThickMaterialDark : .systemThickMaterialLight
        }
    }

    func configure(blurFraction: CGFloat, isDark: Bool) {
        let nextStyle = Self.resolvedStyle(blurFraction: blurFraction, isDark: isDark)
        let nextHasEffect = (nextStyle != nil)
        if appliedHasEffect == nextHasEffect && appliedStyle == nextStyle {
            return
        }
        appliedStyle = nextStyle
        appliedHasEffect = nextHasEffect
        effect = nextStyle.map { UIBlurEffect(style: $0) }
    }

    func teardownOpticalBlur() {
        appliedStyle = nil
        appliedHasEffect = false
        effect = nil
    }
}

/// Clears opaque `UINavigationController` / `UIHostingController` background wrappers inside SwiftUI `NavigationStack`
/// so the root optical `MetallicCanvasBackground()` shines visibly through floating Liquid Glass surfaces.
struct TransparentNavigationHost: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TransparentNavigationController {
        TransparentNavigationController()
    }

    func updateUIViewController(_ uiViewController: TransparentNavigationController, context: Context) {
        uiViewController.clearOpaqueContainers()
    }
}

final class TransparentNavigationController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.isUserInteractionEnabled = false
        if view.backgroundColor != .clear { view.backgroundColor = .clear }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        clearOpaqueContainers()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        clearOpaqueContainers()
    }

    func clearOpaqueContainers() {
        if view.backgroundColor != .clear { view.backgroundColor = .clear }
        if let parentView = parent?.view, parentView.backgroundColor != .clear {
            parentView.backgroundColor = .clear
        }
        if let navView = navigationController?.view, navView.backgroundColor != .clear {
            navView.backgroundColor = .clear
        }
        var ancestor = view.superview
        var depth = 0
        while let current = ancestor, depth < 3 {
            if !(current is UIScrollView) && !(current is UINavigationBar) && !(current is UITabBar) {
                if current.backgroundColor != .clear {
                    current.backgroundColor = .clear
                }
            }
            ancestor = current.superview
            depth += 1
        }
    }
}

/// Groups adjacent floating glass chrome elements into a single shared optical glass sampling pass on iOS 26+
/// while passing through with zero overhead on iOS 18–25.
struct MeineGlassContainer<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

/// 120Hz 2-Stroke 3D Crystal Bevel Rim (outer chromatic Fresnel catchlight + inset inner TIR depth crease).
/// Renders crisp optical Liquid Glass edges with ZERO per-pixel Metal SDF shader passes and ZERO blur overhead.
struct MeineCrystalBevelOverlay<S: InsettableShape>: View {
    let shape: S
    let isDark: Bool
    var chromatic: Bool = true
    var pressGlow: Double = 0.0

    var body: some View {
        ZStack {
            shape.inset(by: 1.25).strokeBorder(
                LinearGradient(
                    colors: isDark
                        ? [Color.black.opacity(0.14), Color.black.opacity(0.36)]
                        : [Color(hex: "#1E3A5F").opacity(0.05), Color(hex: "#1E3A5F").opacity(0.13)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.75
            )
            shape.strokeBorder(
                LinearGradient(
                    stops: chromatic
                        ? (isDark
                            ? [
                                .init(color: Color.white.opacity(min(0.95, 0.56 + pressGlow * 0.35)), location: 0.0),
                                .init(color: Color(hex: "#7DD3FC").opacity(0.28 + pressGlow * 0.16), location: 0.24),
                                .init(color: Color.white.opacity(0.08), location: 0.50),
                                .init(color: Color(hex: "#C4B5FD").opacity(0.22 + pressGlow * 0.12), location: 0.80),
                                .init(color: Color.white.opacity(0.30 + pressGlow * 0.18), location: 1.0)
                            ]
                            : [
                                .init(color: Color.white.opacity(0.98), location: 0.0),
                                .init(color: Color(hex: "#BAE6FD").opacity(0.55), location: 0.26),
                                .init(color: Color.white.opacity(0.18), location: 0.50),
                                .init(color: Color(hex: "#DDD6FE").opacity(0.42), location: 0.80),
                                .init(color: Color.white.opacity(0.76), location: 1.0)
                            ])
                        : [
                            .init(color: Color.white.opacity(isDark ? 0.44 : 0.96), location: 0.0),
                            .init(color: Color.white.opacity(isDark ? 0.07 : 0.16), location: 0.46),
                            .init(color: Color.white.opacity(isDark ? 0.24 : 0.68), location: 1.0)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.0
            )
        }
        .allowsHitTesting(false)
    }
}

/// Zero-clock analytical SDF Fresnel/chromatic rim + TIR depth crease overlay backed by `meineLiquidGlassRim` Metal shader
/// (gracefully degrades to crisp dual-stroke crystal hairline in Low Power Mode).
struct MeineLiquidGlassRimOverlay: View {
    var cornerRadius: CGFloat
    var isDark: Bool
    var intensity: Float = 1.0
    var pressGlow: Float = 0.0

    var body: some View {
        if !ProcessInfo.processInfo.isLowPowerModeEnabled {
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .visualEffect { content, proxy in
                    content.colorEffect(
                        ShaderLibrary.meineLiquidGlassRim(
                            .float2(Float(max(proxy.size.width, 2)), Float(max(proxy.size.height, 2))),
                            .float(Float(cornerRadius)),
                            .float(isDark ? 1.0 : 0.0),
                            .float(intensity),
                            .float(pressGlow)
                        )
                    )
                }
                .allowsHitTesting(false)
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.42 : 0.92),
                            Color.white.opacity(isDark ? 0.06 : 0.14),
                            Color.white.opacity(isDark ? 0.22 : 0.52)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.95
                )
                .allowsHitTesting(false)
        }
    }
}

/// Bounded optical bezel refraction modifier (`layerEffect`) inspired by liquidglass.onemorethink.dev.
/// Use strictly on small static preview/hero cards (never on scrolling feed cells).
struct MeineLiquidGlassLensModifier: ViewModifier {
    var cornerRadius: CGFloat
    var bendStrength: Float = 10.5
    var chromaSplit: Float = 0.18
    var isDark: Bool

    func body(content: Content) -> some View {
        if !ProcessInfo.processInfo.isLowPowerModeEnabled && bendStrength > 0.2 {
            content.visualEffect { inner, proxy in
                inner.layerEffect(
                    ShaderLibrary.meineLiquidGlassLens(
                        .float2(Float(max(proxy.size.width, 2)), Float(max(proxy.size.height, 2))),
                        .float(Float(cornerRadius)),
                        .float(bendStrength),
                        .float(chromaSplit),
                        .float(isDark ? 1.0 : 0.0)
                    ),
                    maxSampleOffset: CGSize(width: 22, height: 22)
                )
            }
        } else {
            content
        }
    }
}

enum MeinePlayerGlassTone: Sendable {
    case hud        // Floating player transport dock / header cluster
    case orb        // Circular Play/Pause, Skip, Close glass buttons
    case pill       // Speed, Audio, Chapter, Quality capsules
    case clearLens  // Ultra-clear optical lens over artwork
}

/// Unified optical Liquid Glass modifier shared across Cinema, Audio, Manga, Novel, and Shorts HUDs.
struct MeinePlayerGlassModifier<S: Shape>: ViewModifier {
    var shape: S
    var cornerRadius: CGFloat
    var tone: MeinePlayerGlassTone
    var interactive: Bool
    var tintColor: Color?

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private func resolvedNativeGlass() -> Glass {
        var g: Glass = (tone == .clearLens) ? .clear : .regular
        let tintAlpha: Double = {
            switch tone {
            case .hud: return 0.14
            case .orb: return 0.08
            case .pill: return 0.12
            case .clearLens: return 0.03
            }
        }()
        if let tintColor {
            g = g.tint(tintColor.opacity(tintAlpha))
        } else if tintAlpha > 0.04 {
            g = g.tint(Color(hex: "#0A101E").opacity(tintAlpha))
        }
        if interactive {
            g = g.interactive()
        }
        return g
    }
    #endif

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(resolvedNativeGlass(), in: shape)
        } else {
            fallbackGlass(content)
        }
        #else
        fallbackGlass(content)
        #endif
    }

    @ViewBuilder
    private func fallbackGlass(_ content: Content) -> some View {
        let isLightTint = (tintColor == .white)
        let usesStaticBackdrop = (tone == .hud)
        let fillAlpha: Double = {
            switch tone {
            case .hud: return isLightTint ? 0.20 : 0.24
            case .orb: return isLightTint ? 0.26 : 0.34
            case .pill: return isLightTint ? 0.24 : 0.32
            case .clearLens: return 0.14
            }
        }()
        let tint = tintColor ?? Color(hex: "#09101E")
        let rimStops: [Gradient.Stop] = isLightTint
            ? [
                .init(color: Color.white.opacity(0.95), location: 0.0),
                .init(color: Color(hex: "#BAE6FD").opacity(0.45), location: 0.28),
                .init(color: Color.white.opacity(0.16), location: 0.52),
                .init(color: Color.white.opacity(0.62), location: 1.0)
            ]
            : [
                .init(color: Color.white.opacity(tone == .orb ? 0.56 : 0.46), location: 0.0),
                .init(color: Color(hex: "#7DD3FC").opacity(0.24), location: 0.26),
                .init(color: Color.white.opacity(0.07), location: 0.52),
                .init(color: Color(hex: "#C4B5FD").opacity(0.18), location: 0.80),
                .init(color: Color.white.opacity(0.26), location: 1.0)
            ]
        content
            .background {
                ZStack {
                    if usesStaticBackdrop {
                        MeineOpticalBackdropView(blurFraction: 0.42, isDark: !isLightTint)
                    }
                    shape.fill(tint.opacity(fillAlpha))
                    shape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(isLightTint ? 0.42 : 0.18), location: 0.0),
                                .init(color: Color.white.opacity(isLightTint ? 0.10 : 0.03), location: 0.40),
                                .init(color: Color.clear, location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
                .clipShape(shape)
            }
            .overlay {
                ZStack {
                    shape.stroke(
                        Color.black.opacity(isLightTint ? 0.08 : 0.30),
                        lineWidth: 1.6
                    )
                    .padding(1.0)
                    shape.stroke(
                        LinearGradient(stops: rimStops, startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1.0
                    )
                }
                .clipShape(shape)
                .allowsHitTesting(false)
            }
            .meineOptionalShadow(
                color: (tone == .hud || tone == .orb)
                    ? Color.black.opacity(isLightTint ? 0.10 : 0.26)
                    : nil,
                radius: tone == .hud ? 10 : 6,
                x: 0,
                y: tone == .hud ? 5 : 3
            )
    }
}

enum MeineSurfaceRole: Sendable {
    case card
    /// 120Hz scrolling card role: renders full paradigm tactile fills, crystal gloss meniscus, dual-stroke bevels & borders
    /// WITHOUT per-cell live `CABackdropLayer` blur or unpathed `.shadow(radius: 10)` offscreen passes.
    case scrollCard
    case capsule
    case floatingChrome
}

/// Unified paradigm-morphing surface modifier backing `.meineSurface`, `.liquidGlassCard`, and `.liquidGlassCapsule`.
private struct MeineSurfaceModifier: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.colorScheme) private var colorScheme
    var role: MeineSurfaceRole
    var cornerRadius: CGFloat
    var border: Color
    var minBackdropOpacity: Double = 0.0

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private func resolvedNativeSurfaceGlass(
        frost: GlassFrostLevel,
        opacity: Double,
        baseTint: Color,
        hasCustomTint: Bool,
        dark: Bool,
        interactive: Bool
    ) -> Glass {
        var g: Glass = (frost == .clear) ? .clear : .regular
        if hasCustomTint {
            g = g.tint(baseTint.opacity(min(0.30, 0.08 + opacity * 0.22)))
        } else if minBackdropOpacity > 0.35 {
            // Only apply ultra-light legibility tint when caller explicitly asks for scrim over bright artwork
            g = g.tint(baseTint.opacity(dark ? 0.10 : 0.08))
        }
        // Otherwise stay PURE untinted native iOS 26 Liquid Glass so hardware optical refraction shines!
        if interactive {
            g = g.interactive()
        }
        return g
    }
    #endif

    func body(content: Content) -> some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let userOpacity = app?.theme.clampedGlassOpacity ?? 0.58
        let opacity = max(userOpacity, minBackdropOpacity)
        let frost = app?.theme.glassFrost ?? .ultraThin
        let dark = colorScheme == .dark
        let customHex = app?.theme.glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomTint = customHex?.isEmpty == false
        let baseTint: Color = app?.theme.resolvedGlassTintColor(isDark: dark)
            ?? (dark ? Color(hex: "#0D1526") : Color.white)
        let isScrollFast = (role == .scrollCard)
        let effectiveCut: CGFloat = {
            if role == .floatingChrome { return 10 }
            return cornerRadius == 22 ? 12 : min(max(cornerRadius * 0.55, 7), 14)
        }()

        let shape: MeineThemeShape = {
            switch role {
            case .capsule:
                return tpl.pillShape()
            case .floatingChrome:
                switch tpl {
                case .cyberpunk: return MeineThemeShape(kind: .chamfered(10))
                case .artDeco: return MeineThemeShape(kind: .steppedDeco(8))
                case .neoBrutal: return MeineThemeShape(kind: .continuous(3))
                case .retroCRT: return MeineThemeShape(kind: .continuous(4))
                case .minimalInk: return MeineThemeShape(kind: .continuous(5))
                case .hiFiStudio: return MeineThemeShape(kind: .continuous(10))
                case .liquidGlass, .y3kChrome, .frutigerAero, .cinemaOLED: return MeineThemeShape(kind: .capsule)
                }
            case .card, .scrollCard:
                return tpl.cardShape(cornerRadiusOverride: cornerRadius == 22 ? nil : cornerRadius)
            }
        }()

        let sdfCornerRadius: CGFloat = {
            switch shape.kind {
            case .capsule: return 999
            case .continuous(let r): return r
            case .chamfered(let c): return c
            case .steppedDeco(let s): return s
            }
        }()

        // True iOS 26 Liquid Glass fast-path for floating & interactive Liquid Glass chrome (no double-glass stacking!)
        let useNativeIOS26Glass = (tpl == .liquidGlass) && !isScrollFast && (frost != .clear || minBackdropOpacity > 0 || userOpacity >= 0.08)

        #if compiler(>=6.2)
        if #available(iOS 26.0, *), useNativeIOS26Glass {
            content
                .glassEffect(
                    resolvedNativeSurfaceGlass(
                        frost: frost,
                        opacity: userOpacity,
                        baseTint: baseTint,
                        hasCustomTint: hasCustomTint,
                        dark: dark,
                        interactive: role == .floatingChrome || role == .capsule
                    ),
                    in: shape
                )
        } else {
            legacyOpticalBody(
                content: content,
                tpl: tpl,
                userOpacity: userOpacity,
                opacity: opacity,
                frost: frost,
                dark: dark,
                hasCustomTint: hasCustomTint,
                baseTint: baseTint,
                isScrollFast: isScrollFast,
                effectiveCut: effectiveCut,
                shape: shape,
                sdfCornerRadius: sdfCornerRadius
            )
        }
        #else
        legacyOpticalBody(
            content: content,
            tpl: tpl,
            userOpacity: userOpacity,
            opacity: opacity,
            frost: frost,
            dark: dark,
            hasCustomTint: hasCustomTint,
            baseTint: baseTint,
            isScrollFast: isScrollFast,
            effectiveCut: effectiveCut,
            shape: shape,
            sdfCornerRadius: sdfCornerRadius
        )
        #endif
    }

    @ViewBuilder
    private func legacyOpticalBody(
        content: Content,
        tpl: AppUIStyleTemplate,
        userOpacity: Double,
        opacity: Double,
        frost: GlassFrostLevel,
        dark: Bool,
        hasCustomTint: Bool,
        baseTint: Color,
        isScrollFast: Bool,
        effectiveCut: CGFloat,
        shape: MeineThemeShape,
        sdfCornerRadius: CGFloat
    ) -> some View {
        // On iOS 18-25, reserve live `CABackdropLayer` blur strictly for `.floatingChrome` & `.capsule`;
        // `.card` and `.scrollCard` use our luminous 120Hz Crystal Bevel + Top Meniscus Glaze!
        let usesBackdropBlurRole = (role == .floatingChrome || role == .capsule)
        let usesCrystalCardPath = (tpl == .liquidGlass && !usesBackdropBlurRole)

        let fillAlpha: Double = {
            if tpl == .liquidGlass {
                if usesCrystalCardPath {
                    if hasCustomTint { return min(0.46, 0.16 + opacity * 0.28) }
                    return dark
                        ? min(0.50, 0.24 + opacity * 0.24)
                        : min(0.68, 0.36 + opacity * 0.30)
                }
                if userOpacity <= 0.01 && minBackdropOpacity <= 0.01 { return 0.0 }
                if hasCustomTint { return min(0.28, 0.08 + userOpacity * 0.22) }
                let baseGlassTint = dark ? (0.06 + userOpacity * 0.10) : (0.08 + userOpacity * 0.10)
                return min(dark ? 0.16 : 0.18, max(minBackdropOpacity > 0 ? 0.10 : 0.04, baseGlassTint))
            }
            if minBackdropOpacity > 0 {
                return max(minBackdropOpacity, opacity * (dark ? 0.86 : 0.92))
            }
            if !hasCustomTint {
                switch tpl {
                case .cyberpunk: return dark ? (0.76 + opacity * 0.20) : (0.86 + opacity * 0.12)
                case .y3kChrome: return dark ? (0.74 + opacity * 0.22) : (0.82 + opacity * 0.14)
                case .frutigerAero: return dark ? (0.72 + opacity * 0.20) : (0.74 + opacity * 0.20)
                case .neoBrutal: return 1.0
                case .artDeco: return 0.88 + opacity * 0.10
                case .retroCRT: return 0.90 + opacity * 0.08
                case .cinemaOLED: return 0.84 + opacity * 0.14
                case .minimalInk: return 0.94 + opacity * 0.06
                case .hiFiStudio: return 0.88 + opacity * 0.10
                case .liquidGlass: break
                }
            }
            if opacity <= 0.01 { return 0.0 }
            return opacity * (dark ? 0.62 : 0.60)
        }()

        let materialAlpha: Double = {
            if isScrollFast || !usesBackdropBlurRole { return 0.0 }
            guard tpl.usesGlassMaterial else { return 0.0 }
            if minBackdropOpacity > 0 { return max(0.88, opacity) }
            guard frost.material != nil || tpl == .liquidGlass, userOpacity >= 0.06 else { return 0.0 }
            return min(1.0, max(0.76, userOpacity))
        }()

        let resolvedPrimaryShadowColor: Color? = {
            if isScrollFast { return nil }
            if tpl == .neoBrutal {
                return dark ? Color(hex: "#FFF8E7").opacity(0.88) : Color(hex: "#141518")
            }
            if tpl == .minimalInk || tpl == .cinemaOLED { return nil }
            if tpl == .liquidGlass {
                return usesBackdropBlurRole
                    ? Color.black.opacity(dark ? 0.30 : 0.10)
                    : Color.black.opacity(dark ? 0.18 : 0.06)
            }
            return surfaceShadowColor(for: tpl, dark: dark)
        }()
        let shadowRadius: CGFloat = (tpl == .neoBrutal) ? 0 : (tpl == .liquidGlass ? (usesBackdropBlurRole ? 14 : 8) : 10)
        let contactShadowCol: Color? = (usesBackdropBlurRole && tpl == .liquidGlass)
            ? Color.black.opacity(dark ? 0.20 : 0.05)
            : nil

        content
            .background {
                ZStack {
                    if tpl == .liquidGlass && usesBackdropBlurRole && materialAlpha > 0.01 {
                        MeineOpticalBackdropView(
                            blurFraction: minBackdropOpacity > 0 ? max(frost.opticalBlurFraction, 0.38) : frost.opticalBlurFraction,
                            isDark: dark
                        )
                        .opacity(materialAlpha)
                        .clipShape(shape)
                    } else if tpl.usesGlassMaterial && usesBackdropBlurRole,
                              let mat = (minBackdropOpacity > 0 ? (frost.material ?? .ultraThinMaterial) : frost.material),
                              materialAlpha > 0.01 {
                        shape
                            .fill(mat)
                            .opacity(materialAlpha)
                    }
                    // Paradigm-distinct tactile base material construction
                    if tpl == .y3kChrome && !hasCustomTint {
                        shape.fill(
                            LinearGradient(
                                stops: dark
                                    ? [
                                        .init(color: Color(hex: "#3A4760").opacity(fillAlpha), location: 0.0),
                                        .init(color: Color(hex: "#19202F").opacity(fillAlpha), location: 0.36),
                                        .init(color: Color(hex: "#0D111A").opacity(fillAlpha), location: 0.52),
                                        .init(color: Color(hex: "#273146").opacity(fillAlpha), location: 0.78),
                                        .init(color: Color(hex: "#161C29").opacity(fillAlpha), location: 1.0)
                                    ]
                                    : [
                                        .init(color: Color.white.opacity(fillAlpha), location: 0.0),
                                        .init(color: Color(hex: "#D5DEE9").opacity(fillAlpha), location: 0.44),
                                        .init(color: Color(hex: "#C2CEDE").opacity(fillAlpha), location: 0.52),
                                        .init(color: Color(hex: "#EEF3F9").opacity(fillAlpha), location: 0.85),
                                        .init(color: Color(hex: "#DDE6F2").opacity(fillAlpha), location: 1.0)
                                    ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(dark ? 0.26 : 0.72), Color.clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    } else if tpl == .frutigerAero && !hasCustomTint {
                        shape.fill(
                            LinearGradient(
                                colors: dark
                                    ? [Color(hex: "#144363").opacity(fillAlpha), Color(hex: "#082236").opacity(fillAlpha), Color(hex: "#0A363D").opacity(fillAlpha)]
                                    : [Color.white.opacity(fillAlpha), Color(hex: "#DCF4FF").opacity(fillAlpha), Color(hex: "#C5F5E6").opacity(fillAlpha * 0.92)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        AeroGlossMeniscusShape()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(dark ? 0.28 : 0.82), Color.white.opacity(dark ? 0.08 : 0.24)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .clipShape(shape)
                    } else if tpl == .artDeco && !hasCustomTint {
                        shape.fill(
                            LinearGradient(
                                colors: dark
                                    ? [Color(hex: "#102E28").opacity(fillAlpha), Color(hex: "#071815").opacity(fillAlpha)]
                                    : [Color(hex: "#FDF9EE").opacity(fillAlpha), Color(hex: "#F2E9D2").opacity(fillAlpha)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    } else if tpl == .hiFiStudio && !hasCustomTint {
                        shape.fill(
                            LinearGradient(
                                stops: dark
                                    ? [
                                        .init(color: Color(hex: "#262B38").opacity(fillAlpha), location: 0.0),
                                        .init(color: Color(hex: "#191C26").opacity(fillAlpha), location: 0.45),
                                        .init(color: Color(hex: "#11141C").opacity(fillAlpha), location: 1.0)
                                    ]
                                    : [
                                        .init(color: Color(hex: "#F4F5F7").opacity(fillAlpha), location: 0.0),
                                        .init(color: Color(hex: "#E5E8EE").opacity(fillAlpha), location: 0.55),
                                        .init(color: Color(hex: "#DCE0E8").opacity(fillAlpha), location: 1.0)
                                    ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    } else if tpl == .retroCRT && !hasCustomTint {
                        shape.fill(baseTint.opacity(fillAlpha))
                        if !isScrollFast {
                            TactileScanlineOverlay(color: Color(hex: "#FFB000").opacity(dark ? 0.075 : 0.045), spacing: 3.0)
                                .clipShape(shape)
                        }
                    } else if tpl == .cyberpunk && !hasCustomTint {
                        shape.fill(baseTint.opacity(fillAlpha))
                        if !isScrollFast {
                            TactileScanlineOverlay(color: Color(hex: "#00F0FF").opacity(dark ? 0.055 : 0.03), spacing: 4.0)
                                .clipShape(shape)
                        }
                    } else if usesCrystalCardPath && !hasCustomTint {
                        // 120Hz Luminous Crystal Glass Card: translucent caustic-friendly body + top meniscus glaze!
                        shape.fill(
                            LinearGradient(
                                colors: dark
                                    ? [
                                        Color(hex: "#152138").opacity(fillAlpha * 1.05),
                                        Color(hex: "#0D1526").opacity(fillAlpha * 0.85)
                                    ]
                                    : [
                                        Color.white.opacity(min(0.74, fillAlpha * 1.12)),
                                        Color(hex: "#F0F6FE").opacity(max(0.28, fillAlpha * 0.72))
                                    ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        shape.fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(dark ? 0.14 : 0.48), location: 0.0),
                                    .init(color: Color.white.opacity(dark ? 0.03 : 0.10), location: 0.34),
                                    .init(color: Color.clear, location: 1.0)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    } else if fillAlpha > 0.005 {
                        shape.fill(baseTint.opacity(fillAlpha))
                        if tpl == .liquidGlass && !hasCustomTint {
                            shape.fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: Color.white.opacity(dark ? 0.18 : 0.42), location: 0.0),
                                        .init(color: Color.white.opacity(dark ? 0.03 : 0.08), location: 0.34),
                                        .init(color: Color.clear, location: 1.0)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        }
                    }
                }
            }
            .overlay {
                if tpl == .cyberpunk {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color(hex: "#00F0FF").opacity(dark ? 0.62 : 0.45), Color(hex: "#38BDF8").opacity(0.24), Color(hex: "#00F0FF").opacity(0.46)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.05
                    )
                    if !isScrollFast && (role == .card || role == .floatingChrome) {
                        CyberCornerBrackets(
                            color: Color(hex: "#00F0FF").opacity(dark ? 0.88 : 0.65),
                            cut: effectiveCut,
                            legLength: role == .floatingChrome ? 7 : 9,
                            lineWidth: 1.3
                        )
                    }
                } else if tpl == .y3kChrome {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(dark ? 0.72 : 0.85),
                                Color(hex: "#67E8F9").opacity(dark ? 0.56 : 0.34),
                                Color(hex: "#E879F9").opacity(dark ? 0.44 : 0.26),
                                Color(hex: "#A5B4FC").opacity(dark ? 0.52 : 0.30),
                                Color.white.opacity(dark ? 0.58 : 0.72)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.35
                    )
                } else if tpl == .frutigerAero {
                    ZStack {
                        shape.inset(by: 1.2)
                            .strokeBorder(Color.white.opacity(dark ? 0.24 : 0.72), lineWidth: 0.85)
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(dark ? 0.65 : 0.95), Color(hex: "#38BDF8").opacity(0.62), Color(hex: "#10B981").opacity(0.42)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.25
                        )
                    }
                } else if tpl == .neoBrutal {
                    shape.strokeBorder(
                        dark ? Color(hex: "#FFF8E7") : Color(hex: "#141518"),
                        lineWidth: 2.2
                    )
                } else if tpl == .artDeco {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color(hex: "#F5D67B").opacity(0.82), Color(hex: "#A68022").opacity(0.45), Color(hex: "#D4AF37").opacity(0.72)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
                    if role == .card || role == .floatingChrome {
                        DecoDoubleFrameOverlay(color: Color(hex: "#F5D67B").opacity(dark ? 0.72 : 0.58), step: role == .floatingChrome ? 6 : 8)
                    }
                } else if tpl == .retroCRT {
                    shape.strokeBorder(
                        Color(hex: "#FFB000").opacity(dark ? 0.56 : 0.42),
                        lineWidth: 1.15
                    )
                } else if tpl == .cinemaOLED {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color(hex: "#E5C478").opacity(dark ? 0.42 : 0.24), Color.clear, Color(hex: "#E5C478").opacity(dark ? 0.16 : 0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.85
                    )
                } else if tpl == .hiFiStudio {
                    ZStack {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(dark ? 0.28 : 0.85), Color.black.opacity(dark ? 0.62 : 0.22)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.25
                        )
                        if role == .card || role == .floatingChrome {
                            HiFiCornerRivetsOverlay(color: dark ? Color.white.opacity(0.24) : Color.black.opacity(0.20))
                        }
                    }
                } else if tpl == .minimalInk {
                    shape.strokeBorder(
                        dark ? Color.white.opacity(0.20) : Color.black.opacity(0.16),
                        lineWidth: 1.0
                    )
                } else if tpl == .liquidGlass && !hasCustomTint {
                    // 120Hz 2-Stroke 3D Crystal Bevel Rim (chromatic Fresnel outer edge + inset TIR depth crease; 0 SDF shaders!)
                    MeineCrystalBevelOverlay(
                        shape: shape,
                        isDark: dark,
                        chromatic: !isScrollFast
                    )
                } else {
                    // Custom tinted glass border
                    let topEdge: Color = hasCustomTint
                        ? baseTint.opacity(0.34 + userOpacity * 0.36)
                        : (dark ? Color.white.opacity(0.30) : Color.white.opacity(0.92))
                    let midEdge: Color = hasCustomTint
                        ? border.opacity(0.36)
                        : (dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                    let botEdge: Color = hasCustomTint
                        ? baseTint.opacity(0.22)
                        : (dark ? Color.white.opacity(0.16) : Color.white.opacity(0.56))
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [topEdge, midEdge, botEdge],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: hasCustomTint ? 1.0 : 0.85
                    )
                }
            }
            .meineOptionalShadow(color: contactShadowCol, radius: 2, x: 0, y: 1)
            .meineOptionalShadow(
                color: resolvedPrimaryShadowColor,
                radius: shadowRadius,
                x: tpl == .neoBrutal ? 4.0 : 0,
                y: tpl == .neoBrutal ? 4.0 : (shadowRadius > 0 ? 5 : 0)
            )
    }

    private func surfaceShadowColor(for tpl: AppUIStyleTemplate, dark: Bool) -> Color? {
        switch tpl {
        case .neoBrutal:
            return dark ? Color(hex: "#FFF8E7").opacity(0.88) : Color(hex: "#141518")
        case .cyberpunk:
            return dark ? Color(hex: "#00F0FF").opacity(0.12) : nil
        case .retroCRT:
            return dark ? Color(hex: "#FFB000").opacity(0.14) : nil
        case .frutigerAero:
            return Color(hex: "#0077B6").opacity(dark ? 0.18 : 0.12)
        case .y3kChrome:
            return dark ? Color(hex: "#A5B4FC").opacity(0.14) : nil
        case .liquidGlass:
            return Color.black.opacity(dark ? 0.30 : 0.10)
        default:
            return nil
        }
    }
}

/// Translucent Liquid Glass list-row background helper so grouped Settings/Picker rows harmonize
/// with the optical canvas instead of rendering opaque UIKit white/gray boxes.
private struct MeineGlassListRowModifier: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let dark = colorScheme == .dark
        let userOpacity = app?.theme.clampedGlassOpacity ?? 0.58
        if tpl == .liquidGlass {
            content
                .listRowBackground(
                    Rectangle()
                        .fill(
                            dark
                                ? Color(hex: "#121C30").opacity(min(0.54, 0.28 + userOpacity * 0.24))
                                : Color.white.opacity(min(0.68, 0.38 + userOpacity * 0.28))
                        )
                        .overlay(alignment: .top) {
                            Rectangle()
                                .fill(Color.white.opacity(dark ? 0.08 : 0.42))
                                .frame(height: 0.5)
                        }
                )
        } else {
            content
        }
    }
}

/// Lightweight 120Hz media-frame modifier for Hero banners, Poster cards, Bento tiles, and Shorts clips
/// so full-bleed artwork adopts the active paradigm's physical silhouette & tactile frame (never uniform stock RoundedRectangle).
private struct MeineMediaFrameModifier: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat? = nil

    func body(content: Content) -> some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let dark = colorScheme == .dark
        let shape = tpl.cardShape(cornerRadiusOverride: cornerRadius)
        let brutalStroke = dark ? Color(hex: "#FFF8E7") : Color(hex: "#141518")

        content
            .clipShape(shape)
            .overlay {
                switch tpl {
                case .cyberpunk:
                    shape.strokeBorder(Color(hex: "#00F0FF").opacity(dark ? 0.56 : 0.42), lineWidth: 1.0)
                case .y3kChrome:
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.65), Color(hex: "#67E8F9").opacity(0.45), Color(hex: "#E879F9").opacity(0.35), .white.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
                case .frutigerAero:
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.85), Color(hex: "#38BDF8").opacity(0.50)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.15
                    )
                case .neoBrutal:
                    shape.strokeBorder(brutalStroke, lineWidth: 2.2)
                case .artDeco:
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color(hex: "#F5D67B").opacity(0.75), Color(hex: "#A68022").opacity(0.42)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.15
                    )
                case .retroCRT:
                    shape.strokeBorder(Color(hex: "#FFB000").opacity(0.52), lineWidth: 1.1)
                case .hiFiStudio:
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(dark ? 0.25 : 0.72), .black.opacity(dark ? 0.55 : 0.20)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.1
                    )
                case .cinemaOLED:
                    shape.strokeBorder(Color(hex: "#E5C478").opacity(dark ? 0.24 : 0.14), lineWidth: 0.75)
                case .minimalInk:
                    shape.strokeBorder(dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14), lineWidth: 0.9)
                case .liquidGlass:
                    shape.strokeBorder(
                        LinearGradient(
                            colors: dark
                                ? [Color.white.opacity(0.32), Color.white.opacity(0.06), Color.white.opacity(0.16)]
                                : [Color.white.opacity(0.86), Color.black.opacity(0.05), Color.white.opacity(0.52)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                }
            }
            .meineOptionalShadow(
                color: tpl == .neoBrutal ? brutalStroke.opacity(dark ? 0.85 : 1.0) : nil,
                radius: 0,
                x: 3.5,
                y: 3.5
            )
    }
}

extension View {
    /// Attaches a drop shadow ONLY when `color` is non-nil (eliminating hidden offscreen shadow passes for `.clear` shadows!).
    @ViewBuilder
    func meineOptionalShadow(color: Color?, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View {
        if let color {
            self.shadow(color: color, radius: radius, x: x, y: y)
        } else {
            self
        }
    }

    func progressiveReveal(index: Int = 0, active: Bool = true) -> some View {
        modifier(ProgressiveRevealModifier(index: index, active: active))
    }

    func scrollReveal() -> some View {
        modifier(ScrollRevealModifier())
    }

    /// 120Hz-safe catalog cell presentation: zero offscreen scroll-transition opacity compositing stalls.
    @ViewBuilder
    func catalogReveal(index: Int, aboveFold: Int = 6) -> some View {
        self
    }

    func meineSurface(
        _ role: MeineSurfaceRole = .card,
        cornerRadius: CGFloat = 22,
        border: Color = .primary.opacity(0.08),
        minBackdropOpacity: Double = 0.0
    ) -> some View {
        modifier(MeineSurfaceModifier(role: role, cornerRadius: cornerRadius, border: border, minBackdropOpacity: minBackdropOpacity))
    }

    func meineMediaFrame(cornerRadius: CGFloat? = nil) -> some View {
        modifier(MeineMediaFrameModifier(cornerRadius: cornerRadius))
    }

    func meineGlassListRow() -> some View {
        modifier(MeineGlassListRowModifier())
    }

    func meineTransparentNavigation() -> some View {
        background(TransparentNavigationHost().allowsHitTesting(false))
    }

    func liquidGlassCard(cornerRadius: CGFloat = 22, border: Color = .primary.opacity(0.08)) -> some View {
        modifier(MeineSurfaceModifier(role: .scrollCard, cornerRadius: cornerRadius, border: border))
    }

    func liquidGlassCapsule(border: Color = .primary.opacity(0.08), minBackdropOpacity: Double = 0.0) -> some View {
        modifier(MeineSurfaceModifier(role: .capsule, cornerRadius: 22, border: border, minBackdropOpacity: minBackdropOpacity))
    }

    func meinePlayerGlass<S: Shape>(
        in shape: S,
        cornerRadius: CGFloat = 999,
        tone: MeinePlayerGlassTone = .hud,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(MeinePlayerGlassModifier(shape: shape, cornerRadius: cornerRadius, tone: tone, interactive: interactive, tintColor: tint))
    }

    func meinePlayerGlassCapsule(
        tone: MeinePlayerGlassTone = .pill,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(MeinePlayerGlassModifier(shape: Capsule(style: .continuous), cornerRadius: 999, tone: tone, interactive: interactive, tintColor: tint))
    }

    func meinePlayerGlassCircle(
        tone: MeinePlayerGlassTone = .orb,
        interactive: Bool = true,
        tint: Color? = nil
    ) -> some View {
        modifier(MeinePlayerGlassModifier(shape: Circle(), cornerRadius: 999, tone: tone, interactive: interactive, tintColor: tint))
    }

    func meineLiquidGlassLens(
        cornerRadius: CGFloat = 20,
        bendStrength: Float = 10.5,
        chromaSplit: Float = 0.18,
        isDark: Bool = false
    ) -> some View {
        modifier(MeineLiquidGlassLensModifier(cornerRadius: cornerRadius, bendStrength: bendStrength, chromaSplit: chromaSplit, isDark: isDark))
    }

    @ViewBuilder
    func meineGlassEffectID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

// MARK: - Hardware Safe Area Resolver (Dynamic Island & Home Indicator Protection)

@MainActor
enum MeineSafeArea {
    private static var cachedPortraitTopInset: CGFloat = 0
    private static var cachedLandscapeSideInset: CGFloat = 0

    static func windowInsets() -> EdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let win = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.first?.windows.first
        let ui = win?.safeAreaInsets ?? .zero
        let bounds = win?.bounds ?? win?.windowScene?.screen.bounds ?? scenes.first?.screen.bounds ?? CGRect(x: 0, y: 0, width: 393, height: 852)
        let isPortrait = bounds.height >= bounds.width
        if isPortrait && ui.top > 0 {
            cachedPortraitTopInset = max(cachedPortraitTopInset, ui.top)
        }
        let side = max(ui.left, ui.right)
        if !isPortrait && side > 0 {
            cachedLandscapeSideInset = max(cachedLandscapeSideInset, side)
        }
        return EdgeInsets(top: ui.top, leading: ui.left, bottom: ui.bottom, trailing: ui.right)
    }

    static func resolved(_ geoInsets: EdgeInsets, size: CGSize? = nil) -> EdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let winRef = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.first?.windows.first
        let win = windowInsets()
        let refSize = size ?? winRef?.bounds.size ?? winRef?.windowScene?.screen.bounds.size ?? scenes.first?.screen.bounds.size ?? CGSize(width: 393, height: 852)
        let isPortrait = refSize.height >= refSize.width
        let isPhone = UIDevice.current.userInterfaceIdiom == .phone

        var top = max(geoInsets.top, win.top)
        var leading = max(geoInsets.leading, win.leading)
        let bottom = max(geoInsets.bottom, win.bottom)
        var trailing = max(geoInsets.trailing, win.trailing)

        if isPhone {
            if isPortrait {
                if top < 1 && (bottom > 0 || cachedPortraitTopInset > 0) {
                    top = cachedPortraitTopInset > 0 ? cachedPortraitTopInset : 54
                }
            } else {
                if leading < 1 && trailing < 1 && (bottom > 0 || cachedLandscapeSideInset > 0 || cachedPortraitTopInset > 0) {
                    let fallbackSide = cachedLandscapeSideInset > 0
                        ? cachedLandscapeSideInset
                        : (cachedPortraitTopInset > 0 ? cachedPortraitTopInset : 54)
                    leading = fallbackSide
                    trailing = fallbackSide
                }
            }
        } else if isPortrait && top < 1 && cachedPortraitTopInset > 0 {
            top = cachedPortraitTopInset
        }

        return EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing)
    }
}

// MARK: - Optical Icon Alignment & Shared Badges (HIG 44x44pt, Theme-Cohesive Accent)

enum MeineOpticalIconOffset {
    static func x(for symbol: String, size: CGFloat = 18) -> CGFloat {
        switch symbol {
        case "play.fill", "play", "play.circle":
            return max(1.0, min(2.5, size * 0.09))
        case "forward.fill":
            return 0.5
        case "backward.fill":
            return -0.5
        default:
            return 0
        }
    }
}

struct MeineIconBadge: View {
    var systemName: String
    var tint: Color
    var size: CGFloat = 34
    var cornerRadius: CGFloat = 10

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: round(size * 0.46), weight: .semibold))
            .foregroundStyle(tint)
            .offset(x: MeineOpticalIconOffset.x(for: systemName, size: size * 0.46))
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(tint.opacity(0.20), lineWidth: 0.75)
            )
    }
}

struct MeineToolbarIconLabel: View {
    var systemName: String
    var tint: Color = .primary
    var isActive: Bool = false
    var hierarchical: Bool = true
    var fontSize: CGFloat = 18

    var body: some View {
        Image(systemName: systemName)
            .symbolRenderingMode(isActive ? .palette : (hierarchical ? .hierarchical : .monochrome))
            .foregroundStyle(tint)
            .font(.system(size: fontSize, weight: .semibold))
            .offset(x: MeineOpticalIconOffset.x(for: systemName, size: fontSize))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

struct IconButton: View {
    var systemName: String
    var tooltip: String
    var isActive: Bool = false
    var hierarchical: Bool = true
    var activeColor: Color? = nil
    var foregroundColor: Color? = nil
    var opticalOffset: CGFloat? = nil
    var onLongPress: (() -> Void)? = nil
    var action: () -> Void

    @State private var showTip = false
    @State private var suppressNextTap = false
    @State private var tipDismissTask: Task<Void, Never>?
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let resolvedActive = activeColor ?? app?.theme.filledAccentColor ?? Color(hex: "#219EBC")
        let resolvedIdle = foregroundColor ?? app?.theme.inkColor ?? .primary
        let weight: Font.Weight = (tpl == .neoBrutal || tpl == .cyberpunk) ? .bold : (tpl == .minimalInk ? .regular : .semibold)
        let resolvedOffset = opticalOffset ?? MeineOpticalIconOffset.x(for: systemName, size: 18)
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
                .foregroundStyle(isActive ? AnyShapeStyle(resolvedActive) : AnyShapeStyle(resolvedIdle))
                .font(.system(.title3, design: tpl.labelFontDesign).weight(weight))
                .contentTransition(.symbolEffect(.replace))
                .offset(x: resolvedOffset)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileIconButtonStyle(reduceMotion: reduceMotion))
        .accessibilityLabel(tooltip)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.38).onEnded { _ in
                suppressNextTap = true
                if let onLongPress {
                    HapticTap.medium()
                    onLongPress()
                } else {
                    HapticTap.selection()
                    presentTooltip()
                }
            }
        )
        .popover(isPresented: $showTip, arrowEdge: .bottom) {
            Text(tooltip)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .presentationCompactAdaptation(.popover)
                .meineSheetPresentation()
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
            .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? 0.94 : 1.0))
            .opacity(configuration.isPressed ? 0.72 : 1.0)
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: configuration.isPressed)
    }
}

// MARK: - Contextual Drawer (Honors App UI Style Template & Effective Canvas Polarity)

struct GlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.background(.ultraThinMaterial)
    }
}

private struct MeineSheetPresentationModifier: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    var cornerRadius: CGFloat?

    func body(content: Content) -> some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let resolvedCorner: CGFloat = cornerRadius ?? (tpl == .neoBrutal ? 6 : 28)
        if tpl.usesGlassMaterial {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                // Preserve native iOS 26 Liquid Glass sheet optics without downgrading to legacy frost.
                content
            } else {
                content
                    .presentationCornerRadius(resolvedCorner)
                    .presentationBackground(.ultraThinMaterial)
            }
            #else
            content
                .presentationCornerRadius(resolvedCorner)
                .presentationBackground(.ultraThinMaterial)
            #endif
        } else {
            content
                .presentationCornerRadius(resolvedCorner)
                .presentationBackground(app?.theme.elevatedSurfaceColor ?? Color(hex: "#F7F5F0"))
        }
    }
}

extension View {
    func meineSheetPresentation(cornerRadius: CGFloat? = nil) -> some View {
        modifier(MeineSheetPresentationModifier(cornerRadius: cornerRadius))
    }

    @ViewBuilder
    func meineSheetPresentation(for theme: ThemeStore, cornerRadius: CGFloat? = nil) -> some View {
        let tpl = theme.uiTemplate
        let resolvedCorner: CGFloat = cornerRadius ?? (tpl == .neoBrutal ? 6 : 28)
        if tpl.usesGlassMaterial {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                self
            } else {
                self
                    .presentationCornerRadius(resolvedCorner)
                    .presentationBackground(.ultraThinMaterial)
            }
            #else
            self
                .presentationCornerRadius(resolvedCorner)
                .presentationBackground(.ultraThinMaterial)
            #endif
        } else {
            self
                .presentationCornerRadius(resolvedCorner)
                .presentationBackground(theme.elevatedSurfaceColor)
        }
    }

    func contextualDrawer<C: View>(
        isPresented: Binding<Bool>,
        detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder content: @escaping () -> C
    ) -> some View {
        sheet(isPresented: isPresented) {
            DrawerChrome(content: content)
                .presentationDetents(detents)
                .presentationDragIndicator(.visible)
                .meineSheetPresentation()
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
                HStack(alignment: .center, spacing: 10) {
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
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đóng")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(app.theme.warningColor.opacity(0.14), in: app.theme.controlShape())
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            } else if let hud = app.hudMessage {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Text(hud)
                        .font(.footnote.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }

            ScrollView {
                content()
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(app.effectiveColorScheme)
    }
}

// MARK: - Cached Cover Artwork Pipeline (96MB Memory NSCache + Actor-Free ThumbnailDiskCache + LIFO Cancellable Coordinator)

private actor CoverImageCoordinator {
    static let shared = CoverImageCoordinator()

    private struct InFlightEntry {
        var task: Task<UIImage?, Never>
        var callers: Set<UUID>
        var isPrefetch: Bool
    }

    private var inFlight: [String: InFlightEntry] = [:]
    private var negativeCache: [String: Date] = [:]
    private var visibleActiveSlots: Int = 0
    private let baseMaxVisibleConcurrent: Int = 10
    private var visibleWaiters: [(id: UUID, isDrive: Bool, cont: CheckedContinuation<Bool, Never>)] = []

    private var driveActiveSlots: Int = 0
    private let maxDriveConcurrent: Int = 3

    private var prefetchActiveSlots: Int = 0
    private let maxPrefetchConcurrent: Int = 4
    private var prefetchWaiters: [(id: UUID, isDrive: Bool, cont: CheckedContinuation<Bool, Never>)] = []

    private var cancelledWaiters: Set<UUID> = []

    private var effectiveMaxVisibleConcurrent: Int {
        PlaybackBandwidthGate.isActive ? 2 : baseMaxVisibleConcurrent
    }

    private static func isDriveThumbnailURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        return host == "drive.google.com" || host.hasSuffix(".googleusercontent.com")
    }

    private func isNegativelyCached(_ urlString: String) -> Bool {
        guard let expiry = negativeCache[urlString] else { return false }
        if Date() < expiry { return true }
        negativeCache.removeValue(forKey: urlString)
        return false
    }

    private func recordNegativeFailure(urlString: String, statusCode: Int) {
        let ttl: TimeInterval
        switch statusCode {
        case 404, 410: ttl = 600 // 10 min for permanently missing thumbnails
        case 401, 403: ttl = 180 // 3 min for auth/forbidden
        case 429, 503: ttl = 20  // Short 20s backoff for transient rate limits (never blank posters for 10 min!)
        default: return
        }
        negativeCache[urlString] = Date().addingTimeInterval(ttl)
        if negativeCache.count > 512 {
            let now = Date()
            negativeCache = negativeCache.filter { $0.value > now }
        }
    }

    private func canAcquire(isPrefetch: Bool, isDrive: Bool) -> Bool {
        if isDrive && driveActiveSlots >= maxDriveConcurrent { return false }
        if isPrefetch {
            if ScrollMotionGate.isCurrentlyScrolling || PlaybackBandwidthGate.isActive { return false }
            return prefetchActiveSlots < maxPrefetchConcurrent
        }
        return visibleActiveSlots < effectiveMaxVisibleConcurrent
    }

    private func acquireSlot(isPrefetch: Bool, isDrive: Bool) async -> Bool {
        if Task.isCancelled { return false }
        if canAcquire(isPrefetch: isPrefetch, isDrive: isDrive) {
            if isPrefetch { prefetchActiveSlots += 1 } else { visibleActiveSlots += 1 }
            if isDrive { driveActiveSlots += 1 }
            return true
        }
        if isPrefetch && (ScrollMotionGate.isCurrentlyScrolling || PlaybackBandwidthGate.isActive) {
            return false
        }

        let waiterID = UUID()
        let acquired = await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                if self.cancelledWaiters.remove(waiterID) != nil || Task.isCancelled {
                    cont.resume(returning: false)
                    return
                }
                if isPrefetch && (ScrollMotionGate.isCurrentlyScrolling || PlaybackBandwidthGate.isActive) {
                    cont.resume(returning: false)
                    return
                }
                if self.canAcquire(isPrefetch: isPrefetch, isDrive: isDrive) {
                    if isPrefetch { self.prefetchActiveSlots += 1 } else { self.visibleActiveSlots += 1 }
                    if isDrive { self.driveActiveSlots += 1 }
                    cont.resume(returning: true)
                    return
                }
                if isPrefetch {
                    self.prefetchWaiters.append((waiterID, isDrive, cont))
                } else {
                    self.visibleWaiters.append((waiterID, isDrive, cont))
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
        cancelledWaiters.remove(waiterID)
        return acquired
    }

    private func cancelWaiter(id: UUID) {
        if let idx = visibleWaiters.firstIndex(where: { $0.id == id }) {
            let entry = visibleWaiters.remove(at: idx)
            entry.cont.resume(returning: false)
        } else if let idx = prefetchWaiters.firstIndex(where: { $0.id == id }) {
            let entry = prefetchWaiters.remove(at: idx)
            entry.cont.resume(returning: false)
        } else {
            cancelledWaiters.insert(id)
        }
    }

    private func releaseSlot(isPrefetch: Bool, isDrive: Bool) {
        if isPrefetch {
            prefetchActiveSlots = max(0, prefetchActiveSlots - 1)
        } else {
            visibleActiveSlots = max(0, visibleActiveSlots - 1)
        }
        if isDrive {
            driveActiveSlots = max(0, driveActiveSlots - 1)
        }
        drainWaiters()
    }

    private func drainWaiters() {
        var idx = visibleWaiters.count - 1
        while idx >= 0 {
            let entry = visibleWaiters[idx]
            if canAcquire(isPrefetch: false, isDrive: entry.isDrive) {
                visibleWaiters.remove(at: idx)
                visibleActiveSlots += 1
                if entry.isDrive { driveActiveSlots += 1 }
                entry.cont.resume(returning: true)
            }
            idx -= 1
        }
        var pIdx = prefetchWaiters.count - 1
        while pIdx >= 0 {
            let entry = prefetchWaiters[pIdx]
            if ScrollMotionGate.isCurrentlyScrolling || PlaybackBandwidthGate.isActive {
                prefetchWaiters.remove(at: pIdx)
                entry.cont.resume(returning: false)
            } else if canAcquire(isPrefetch: true, isDrive: entry.isDrive) {
                prefetchWaiters.remove(at: pIdx)
                prefetchActiveSlots += 1
                if entry.isDrive { driveActiveSlots += 1 }
                entry.cont.resume(returning: true)
            }
            pIdx -= 1
        }
    }

    private func isCurrentlyPrefetchOnly(memKey: String) -> Bool {
        inFlight[memKey]?.isPrefetch ?? false
    }

    private func retainTask(memKey: String, callerID: UUID, url: URL, bucket: Int, isPrefetch: Bool) -> Task<UIImage?, Never> {
        if var existing = inFlight[memKey] {
            existing.callers.insert(callerID)
            if !isPrefetch { existing.isPrefetch = false }
            inFlight[memKey] = existing
            return existing.task
        }
        let taskPriority: TaskPriority = isPrefetch ? .utility : .userInitiated
        let isDrive = Self.isDriveThumbnailURL(url)
        let task = Task<UIImage?, Never>(priority: taskPriority) { [weak self] in
            guard let self else { return nil }
            let urlString = url.absoluteString
            if !url.isFileURL, url.scheme?.lowercased() != "meine-cover", await self.isNegativelyCached(urlString) {
                return nil
            }
            let acquired = await self.acquireSlot(isPrefetch: isPrefetch, isDrive: isDrive)
            guard acquired else { return nil }
            defer { Task { await self.releaseSlot(isPrefetch: isPrefetch, isDrive: isDrive) } }
            guard !Task.isCancelled else { return nil }
            if await self.isCurrentlyPrefetchOnly(memKey: memKey), (ScrollMotionGate.isCurrentlyScrolling || PlaybackBandwidthGate.isActive) { return nil }

            // Fast concurrent, actor-free pre-downsampled thumbnail disk hit (applies to BOTH local files/archives & HTTP URLs so Frame 1 renders immediately!)
            let diskHit: UIImage? = await Task.detached(priority: taskPriority) {
                if let thumbData = ThumbnailDiskCache.read(urlString: urlString, bucket: bucket) {
                    if let fast = UIImage(data: thumbData) {
                        return fast.preparingForDisplay() ?? fast
                    }
                    return CoverImagePipeline.downsample(data: thumbData, maxPixelSize: bucket)
                }
                for larger in [384, 720] where larger > bucket {
                    if let largerData = ThumbnailDiskCache.read(urlString: urlString, bucket: larger),
                       let down = CoverImagePipeline.downsample(data: largerData, maxPixelSize: bucket) {
                        return down
                    }
                }
                return nil
            }.value
            if let diskHit {
                CoverImagePipeline.storeMemory(diskHit, for: memKey)
                return diskHit
            }

            guard !Task.isCancelled else { return nil }

            if url.scheme?.lowercased() == "meine-cover",
               let parsedCover = LocalFileAccessBroker.parseArchiveCoverURL(url) {
                let archiveURL = parsedCover.archiveURL
                let ready = await LocalFileAccessHelper.ensureLocalReady(archiveURL, timeoutSeconds: 8)
                guard ready, !Task.isCancelled else { return nil }
                let loaded: UIImage? = await Task.detached(priority: taskPriority) {
                    if parsedCover.kind == "pdf" {
                        return MangaPDFRenderer.renderPage(at: archiveURL, pageIndex: 0, maxPixelWidth: CGFloat(max(240, bucket)))
                    } else {
                        return LocalFileAccessBroker.shared.withCoordinatedRead(at: archiveURL) { coordURL in
                            guard let first = try ZIPStreamArchive.sortedImageEntries(at: coordURL).first else { return nil }
                            let data = try ZIPStreamArchive.readEntry(first, from: coordURL)
                            return CoverImagePipeline.downsample(data: data, maxPixelSize: bucket)
                        } ?? nil
                    }
                }.value
                if let loaded {
                    CoverImagePipeline.storeMemory(loaded, for: memKey)
                    Task.detached(priority: .utility) {
                        if let jpg = loaded.jpegData(compressionQuality: 0.84) {
                            ThumbnailDiskCache.write(jpg, urlString: urlString, bucket: bucket)
                        }
                    }
                }
                return loaded
            }

            if url.isFileURL {
                let resolvedURL = LocalFileAccessBroker.relocateSandboxPathIfNeeded(url)
                let ready = await LocalFileAccessHelper.ensureLocalReady(resolvedURL, timeoutSeconds: 8)
                guard ready, !Task.isCancelled else { return nil }
                let loaded: UIImage? = await Task.detached(priority: taskPriority) {
                    guard let data = LocalFileAccessBroker.shared.readDataCoordinated(at: resolvedURL), !data.isEmpty else { return nil }
                    return CoverImagePipeline.downsample(data: data, maxPixelSize: bucket)
                }.value
                if let loaded {
                    CoverImagePipeline.storeMemory(loaded, for: memKey)
                    Task.detached(priority: .utility) {
                        if let jpg = loaded.jpegData(compressionQuality: 0.84) {
                            ThumbnailDiskCache.write(jpg, urlString: urlString, bucket: bucket)
                        }
                    }
                }
                return loaded
            }

            if await self.isCurrentlyPrefetchOnly(memKey: memKey) && (ScrollMotionGate.isCurrentlyScrolling || PlaybackBandwidthGate.isActive) { return nil }
            let isDeferredCloud = url.scheme?.lowercased() == "meine-cloud"
            var effectiveURL = isDeferredCloud
                ? (await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(url)).url
                : url
            guard effectiveURL.scheme?.lowercased() == "http" || effectiveURL.scheme?.lowercased() == "https" else {
                return nil
            }
            func makeCoverRequest(for target: URL) -> URLRequest {
                var req = URLRequest(url: target, timeoutInterval: 14)
                req.cachePolicy = .returnCacheDataElseLoad
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                if req.value(forHTTPHeaderField: "User-Agent") == nil {
                    req.setValue(LiveMangaSourceEngine.userAgent(for: target), forHTTPHeaderField: "User-Agent")
                }
                if req.value(forHTTPHeaderField: "Referer") == nil,
                   let inferredRef = LiveMangaSourceEngine.inferredCDNReferer(for: target) {
                    req.setValue(inferredRef, forHTTPHeaderField: "Referer")
                }
                return req
            }

            var req = makeCoverRequest(for: effectiveURL)
            guard var (data, resp) = try? await MeineNetwork.imageSession.data(for: req),
                  var httpResp = resp as? HTTPURLResponse else {
                return nil
            }
            if isDeferredCloud && (httpResp.statusCode == 401 || httpResp.statusCode == 403 || httpResp.statusCode == 410),
               !Task.isCancelled {
                let refreshed = (await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(url, forceRefresh: true)).url
                if refreshed.scheme?.lowercased() == "http" || refreshed.scheme?.lowercased() == "https" {
                    effectiveURL = refreshed
                    req = makeCoverRequest(for: effectiveURL)
                    if let (retryData, retryResp) = try? await MeineNetwork.imageSession.data(for: req),
                       let retryHTTP = retryResp as? HTTPURLResponse {
                        data = retryData
                        httpResp = retryHTTP
                    }
                }
            }
            guard (200..<300).contains(httpResp.statusCode),
                  !data.isEmpty,
                  !Task.isCancelled else {
                if !Task.isCancelled && httpResp.statusCode >= 400 {
                    await self.recordNegativeFailure(urlString: urlString, statusCode: httpResp.statusCode)
                }
                return nil
            }

            let decoded: UIImage? = await Task.detached(priority: taskPriority) {
                CoverImagePipeline.downsample(data: data, maxPixelSize: bucket)
            }.value
            if let decoded {
                CoverImagePipeline.storeMemory(decoded, for: memKey)
                Task.detached(priority: .utility) {
                    if let jpg = decoded.jpegData(compressionQuality: 0.84) {
                        ThumbnailDiskCache.write(jpg, urlString: urlString, bucket: bucket)
                    }
                }
            }
            return decoded
        }
        inFlight[memKey] = InFlightEntry(task: task, callers: [callerID], isPrefetch: isPrefetch)
        return task
    }

    private func releaseTask(memKey: String, callerID: UUID, cancelled: Bool) {
        guard var entry = inFlight[memKey], entry.callers.remove(callerID) != nil else { return }
        if entry.callers.isEmpty {
            if cancelled {
                entry.task.cancel()
            }
            inFlight.removeValue(forKey: memKey)
        } else {
            inFlight[memKey] = entry
        }
    }

    func fetch(memKey: String, url: URL, bucket: Int, isPrefetch: Bool = false) async -> UIImage? {
        let callerID = UUID()
        let task = retainTask(memKey: memKey, callerID: callerID, url: url, bucket: bucket, isPrefetch: isPrefetch)
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            Task { await self.releaseTask(memKey: memKey, callerID: callerID, cancelled: true) }
        }
        releaseTask(memKey: memKey, callerID: callerID, cancelled: false)
        return result
    }
}

private final class SendableImageCache: @unchecked Sendable {
    let raw = NSCache<NSString, UIImage>()
    init(totalCostLimit: Int, countLimit: Int) {
        raw.totalCostLimit = totalCostLimit
        raw.countLimit = countLimit
    }
    func object(forKey key: NSString) -> UIImage? { raw.object(forKey: key) }
    func setObject(_ obj: UIImage, forKey key: NSString, cost: Int) { raw.setObject(obj, forKey: key, cost: cost) }
    func removeAllObjects() { raw.removeAllObjects() }
}

/// Global concurrency gate pausing background cover prefetch requests while a video/audio stream is actively streaming.
enum PlaybackBandwidthGate {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var active = false
    }
    private static let state = State()

    static var isActive: Bool {
        state.lock.lock()
        let val = state.active
        state.lock.unlock()
        return val
    }

    static func setActive(_ active: Bool) {
        state.lock.lock()
        state.active = active
        state.lock.unlock()
    }
}

enum CoverImagePipeline {
    private static let memoryCache: SendableImageCache = {
        let cache = SendableImageCache(totalCostLimit: 96 * 1024 * 1024, countLimit: 600)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { _ in
            cache.removeAllObjects()
        }
        return cache
    }()

    private static let fallbackBuckets: [Int] = [360, 512, 240, 720, 180]

    static func clearMemory() {
        memoryCache.removeAllObjects()
    }

    static func cacheKey(urlString: String, maxPixelSize: Int) -> (key: String, bucket: Int) {
        let bucket = ThumbnailDiskCache.bucketSize(for: CGFloat(maxPixelSize))
        return ("\(bucket):\(urlString)", bucket)
    }

    static func memoryImage(for key: String) -> UIImage? {
        memoryCache.object(forKey: key as NSString)
    }

    /// Returns an already-resident cover image from another resolution bucket so pushing a detail hero
    /// renders crisp artwork on frame 0 with zero flash while the full-resolution bucket decodes.
    static func residentFallbackImage(urlString: String, excludingBucket: Int) -> UIImage? {
        for bucket in fallbackBuckets where bucket != excludingBucket {
            if let hit = memoryCache.object(forKey: "\(bucket):\(urlString)" as NSString) {
                return hit
            }
        }
        return nil
    }

    static func storeMemory(_ image: UIImage, for key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        memoryCache.setObject(image, forKey: key as NSString, cost: max(1, cost))
    }

    static func downsample(data: Data, maxPixelSize: Int = 512) -> UIImage? {
        let cfData = data as CFData
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        let clampedMax = max(64, maxPixelSize)
        if let src = CGImageSourceCreateWithData(cfData, sourceOpts as CFDictionary) {
            // Webtoon-strip aware cover sampling: tall strips (e.g. 800×15000px) would be crushed to 20px wide
            // if passed directly to `kCGImageSourceThumbnailMaxPixelSize`! Scale by width and crop top 3:2 portrait window.
            if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let pw = props[kCGImagePropertyPixelWidth] as? CGFloat,
               let ph = props[kCGImagePropertyPixelHeight] as? CGFloat,
               pw > 16, ph > 16 {
                let orientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1
                let rotated = (orientation >= 5 && orientation <= 8)
                let effW = rotated ? ph : pw
                let effH = rotated ? pw : ph
                if effH / effW > 2.2 {
                    let targetW = min(effW, CGFloat(max(240, clampedMax)))
                    let scale = targetW / effW
                    let scaledH = min(effH * scale, 4096)
                    let stripMaxDim = max(clampedMax, Int(ceil(max(targetW, scaledH))))
                    let stripOpts: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceShouldCacheImmediately: false,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: stripMaxDim
                    ]
                    if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, stripOpts as CFDictionary) {
                        let cropH = min(cg.height, max(1, Int(round(CGFloat(cg.width) * 1.5))))
                        let topCG = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: cropH)) ?? cg
                        let ui = UIImage(cgImage: topCG)
                        return ui.preparingForDisplay() ?? ui
                    }
                }
            }
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: false,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: clampedMax
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                let ui = UIImage(cgImage: cg)
                return ui.preparingForDisplay() ?? ui
            }
        }
        guard let fallback = UIImage(data: data) else { return nil }
        return fallback.preparingForDisplay() ?? fallback
    }

    static func load(urlString: String, maxPixelSize: Int = 512, isPrefetch: Bool = false) async -> UIImage? {
        let (memKey, bucket) = cacheKey(urlString: urlString, maxPixelSize: maxPixelSize)
        if let cached = memoryImage(for: memKey) {
            return cached
        }
        guard let url = MediaLocator.url(for: urlString) else { return nil }
        return await CoverImageCoordinator.shared.fetch(memKey: memKey, url: url, bucket: bucket, isPrefetch: isPrefetch)
    }

    /// Warms up upcoming cover artwork into memory and `ThumbnailDiskCache` concurrently (automatically paused during scroll flings or active playback).
    static func prefetch(urls: [String], maxPixelSize: Int = 360) {
        guard !ScrollMotionGate.isCurrentlyScrolling, !PlaybackBandwidthGate.isActive else { return }
        var seen = Set<String>()
        var targets: [String] = []
        targets.reserveCapacity(min(urls.count, 12))
        for raw in urls where !raw.isEmpty {
            let (memKey, _) = cacheKey(urlString: raw, maxPixelSize: maxPixelSize)
            if memoryImage(for: memKey) == nil, seen.insert(memKey).inserted {
                targets.append(raw)
                if targets.count >= 12 { break }
            }
        }
        guard !targets.isEmpty else { return }
        let snapshot = targets
        Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for raw in snapshot {
                    group.addTask {
                        if ScrollMotionGate.isCurrentlyScrolling || PlaybackBandwidthGate.isActive { return }
                        _ = await CoverImagePipeline.load(urlString: raw, maxPixelSize: maxPixelSize, isPrefetch: true)
                    }
                }
            }
        }
    }
}

struct CachedCoverImage: View {
    var urlString: String?
    var fallbackSymbol: String = "photo"
    var maxPixelSize: Int = 512
    @State private var image: UIImage?
    @State private var loadedKey: String?

    private var isLocalCoverURL: Bool {
        guard let raw = urlString?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return false }
        return raw.hasPrefix("file://") || raw.hasPrefix("/") || raw.hasPrefix("meine-cover://")
    }

    var body: some View {
        let keyPair: (key: String, bucket: Int)? = urlString.flatMap { raw in
            raw.isEmpty ? nil : CoverImagePipeline.cacheKey(urlString: raw, maxPixelSize: maxPixelSize)
        }
        let memKey = keyPair?.key
        let memoryHit: UIImage? = memKey.flatMap { CoverImagePipeline.memoryImage(for: $0) }
        let residentPlaceholder: UIImage? = {
            if memoryHit != nil || loadedKey == memKey { return nil }
            guard let raw = urlString, !raw.isEmpty, let bucket = keyPair?.bucket else { return nil }
            return CoverImagePipeline.residentFallbackImage(urlString: raw, excludingBucket: bucket)
        }()
        let resolvedImage: UIImage? = memoryHit ?? (loadedKey == memKey ? image : residentPlaceholder)
        // Observe LocalBookmarkSignal ONLY for unresolved local covers (zero publisher/observation cost on remote cards!).
        let localRetryEpoch: Int = (isLocalCoverURL && resolvedImage == nil) ? LocalBookmarkSignal.shared.epoch : 0

        Group {
            if let resolvedImage {
                Color.clear
                    .overlay {
                        Image(uiImage: resolvedImage)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
            } else if !fallbackSymbol.isEmpty {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.white.opacity(0.90))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
        .task(id: "\(memKey ?? "")|\(localRetryEpoch)") {
            await load(expectedKey: memKey)
        }
    }

    private func load(expectedKey: String?) async {
        guard let urlString, !urlString.isEmpty, let expectedKey else {
            if image != nil || loadedKey != nil {
                image = nil
                loadedKey = nil
            }
            return
        }
        // Instant memory hit: skip redundant @State mutation so 120Hz scrolling stays zero-re-render.
        if CoverImagePipeline.memoryImage(for: expectedKey) != nil {
            return
        }
        let loaded = await CoverImagePipeline.load(urlString: urlString, maxPixelSize: maxPixelSize)
        if !Task.isCancelled {
            if let loaded {
                loadedKey = expectedKey
                image = loaded
            } else if !isLocalCoverURL {
                loadedKey = expectedKey
                image = nil
            }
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
    private static let cachedCapability: (available: Bool, symbol: String) = {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return (false, "lock.shield")
        }
        return (true, ctx.biometryType == .faceID ? "faceid" : "touchid")
    }()

    static var symbolName: String { cachedCapability.symbol }
    static var biometryName: String { cachedCapability.symbol == "faceid" ? "Face ID" : "Touch ID" }
    static var isAvailable: Bool { cachedCapability.available }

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
    private static let sharedContext = CIContext(options: [.useSoftwareRenderer: false])

    static func image(from string: String, scale: CGFloat = 8) -> UIImage? {
        guard let data = string.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = sharedContext.createCGImage(transformed, from: transformed.extent) else { return nil }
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

    static func averageLuminance(of image: UIImage?) -> Double {
        guard let cgImage = image?.cgImage else { return 0.2 }
        let width = 8
        let height = 8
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
        ) else { return 0.2 }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        var total = 0.0
        let count = width * height
        for idx in 0..<count {
            let off = idx * 4
            let r = Double(pixels[off]) / 255.0
            let g = Double(pixels[off + 1]) / 255.0
            let b = Double(pixels[off + 2]) / 255.0
            total += RelativeLuminance.value(r: r, g: g, b: b)
        }
        return total / Double(count)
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
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onFinish: { dismiss() }) }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: @MainActor (URL) -> Void
        let onFinish: @MainActor () -> Void
        init(onPick: @escaping @MainActor (URL) -> Void, onFinish: @escaping @MainActor () -> Void) {
            self.onPick = onPick
            self.onFinish = onFinish
        }
        nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let first = urls.first
            Task { @MainActor [weak self] in
                if let url = first { self?.onPick(url) }
                self?.onFinish()
            }
        }
        nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            Task { @MainActor [weak self] in
                self?.onFinish()
            }
        }
    }
}

struct MultiDocumentPicker: UIViewControllerRepresentable {
    var contentTypes: [UTType] = [.plainText, .data, .item]
    var asCopy: Bool = true
    var onPick: ([URL]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onFinish: { dismiss() }) }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: @MainActor ([URL]) -> Void
        let onFinish: @MainActor () -> Void
        init(onPick: @escaping @MainActor ([URL]) -> Void, onFinish: @escaping @MainActor () -> Void) {
            self.onPick = onPick
            self.onFinish = onFinish
        }
        nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            Task { @MainActor [weak self] in
                if !urls.isEmpty { self?.onPick(urls) }
                self?.onFinish()
            }
        }
        nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            Task { @MainActor [weak self] in
                self?.onFinish()
            }
        }
    }
}

struct FolderPicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onFinish: { dismiss() }) }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: @MainActor (URL) -> Void
        let onFinish: @MainActor () -> Void
        init(onPick: @escaping @MainActor (URL) -> Void, onFinish: @escaping @MainActor () -> Void) {
            self.onPick = onPick
            self.onFinish = onFinish
        }
        nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let first = urls.first
            Task { @MainActor [weak self] in
                if let url = first { self?.onPick(url) }
                self?.onFinish()
            }
        }
        nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            Task { @MainActor [weak self] in
                self?.onFinish()
            }
        }
    }
}

struct PickedFolderResult: Sendable {
    let url: URL
    let accessed: Bool
    let bookmarkData: Data?
}

/// Imperative UIKit folder picker presenter immune to iOS 18/26 SwiftUI `.fileImporter`-inside-`.sheet` deadlocks
/// and FileProviderD security-scoped token revocation.
/// Acquires `startAccessingSecurityScopedResource()` AND `bookmarkData` synchronously inside `didPickDocumentsAt`
/// BEFORE returning control to UIKit.
@MainActor
final class UIKitFolderPickerPresenter: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static let shared = UIKitFolderPickerPresenter()

    private enum PickerMode {
        case folder
        case zip
    }

    private var mode: PickerMode = .folder
    private var onPickFolder: ((PickedFolderResult) -> Void)?
    private var onPickZIP: ((URL) -> Void)?
    private var onCancel: (() -> Void)?
    private var isPresenting = false
    private var didDeliverResult = false
    private weak var activePicker: UIDocumentPickerViewController?

    func presentFolderPicker(
        onPick: @escaping (PickedFolderResult) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        guard beginPresentation() else { return }
        mode = .folder
        onPickFolder = onPick
        onPickZIP = nil
        self.onCancel = onCancel

        // Ensure `Files › Trên iPhone của tôi › Meine` exists in Files app,
        // but NEVER set `picker.directoryURL` (iOS 18/26 DOCRemoteViewController bug leaves the
        // top-right "Mở / Open" button permanently disabled when directoryURL points into app sandbox).
        _ = LocalFolderManager.ensureMeineDocumentsRoot()

        Task { @MainActor [weak self] in
            guard let self else { return }
            let host = await Self.waitForStableHostViewController()
            guard let host else {
                self.finishCancel()
                return
            }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.allowsMultipleSelection = false
            picker.delegate = self
            // Use .automatic on iPhone (never .fullScreen over SwiftUI .pageSheet, which breaks DOCRemoteViewController's "Mở" button on iOS 18/26)
            picker.modalPresentationStyle = UIDevice.current.userInterfaceIdiom == .pad ? .formSheet : .automatic
            picker.presentationController?.delegate = self
            self.activePicker = picker

            host.present(picker, animated: true) { [weak self, weak picker] in
                guard let self else { return }
                if picker?.presentingViewController == nil && !self.didDeliverResult {
                    self.finishCancel()
                }
            }
        }
    }

    /// Presents a system document picker specifically for `.zip` folder archives using `asCopy: true`
    /// (instant APFS clonefile on-device, works across every FileProvider including iCloud/Downloads/USB
    /// without folder-picker restrictions or security-scoped token revocation).
    func presentZIPPicker(
        onPick: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        guard beginPresentation() else { return }
        mode = .zip
        onPickFolder = nil
        onPickZIP = onPick
        self.onCancel = onCancel

        Task { @MainActor [weak self] in
            guard let self else { return }
            let host = await Self.waitForStableHostViewController()
            guard let host else {
                self.finishCancel()
                return
            }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip], asCopy: true)
            picker.allowsMultipleSelection = false
            picker.delegate = self
            picker.modalPresentationStyle = UIDevice.current.userInterfaceIdiom == .pad ? .formSheet : .automatic
            picker.presentationController?.delegate = self
            self.activePicker = picker

            host.present(picker, animated: true) { [weak self, weak picker] in
                guard let self else { return }
                if picker?.presentingViewController == nil && !self.didDeliverResult {
                    self.finishCancel()
                }
            }
        }
    }

    private func beginPresentation() -> Bool {
        if isPresenting {
            if let existing = activePicker, existing.presentingViewController != nil, !existing.isBeingDismissed {
                return false
            }
            isPresenting = false
            activePicker = nil
            onPickFolder = nil
            onPickZIP = nil
            onCancel = nil
        }
        isPresenting = true
        didDeliverResult = false
        return true
    }

    private func finishFolder(result: PickedFolderResult?) {
        guard !didDeliverResult else { return }
        didDeliverResult = true
        let pick = onPickFolder
        let cancel = onCancel
        clearCallbacks()
        if let result {
            pick?(result)
        } else {
            cancel?()
        }
    }

    private func finishZIP(url: URL?) {
        guard !didDeliverResult else { return }
        didDeliverResult = true
        let pick = onPickZIP
        let cancel = onCancel
        clearCallbacks()
        if let url {
            pick?(url)
        } else {
            cancel?()
        }
    }

    private func finishCancel() {
        guard !didDeliverResult else { return }
        didDeliverResult = true
        let cancel = onCancel
        clearCallbacks()
        cancel?()
    }

    private func clearCallbacks() {
        onPickFolder = nil
        onPickZIP = nil
        onCancel = nil
        activePicker = nil
        isPresenting = false
    }

    nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else {
            Task { @MainActor [weak self] in
                self?.finishCancel()
            }
            return
        }
        // Snapshot security-scoped access & full bookmark synchronously BEFORE returning control to UIKit.
        // Only fall back to `.minimalBookmark` when the folder lives inside our own `Documents/` sandbox
        // (external folders require full security-scoped bookmark options: []).
        let accessed = url.startAccessingSecurityScopedResource()
        let isInsideSandbox = LocalFolderManager.relativeSubpathIfInsideDocuments(url) != nil
        var bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        if bookmark == nil && isInsideSandbox {
            bookmark = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        let result = PickedFolderResult(url: url, accessed: accessed, bookmarkData: bookmark)

        Task { @MainActor [weak self] in
            guard let self else { return }
            switch self.mode {
            case .folder:
                self.finishFolder(result: result)
            case .zip:
                if accessed { url.stopAccessingSecurityScopedResource() }
                self.finishZIP(url: url)
            }
        }
    }

    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor [weak self] in
            self?.finishCancel()
        }
    }

    nonisolated func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        Task { @MainActor [weak self] in
            self?.finishCancel()
        }
    }

    private static func waitForStableHostViewController() async -> UIViewController? {
        for _ in 0..<12 {
            if let host = topViewController(), !host.isBeingDismissed, !host.isBeingPresented {
                if let presented = host.presentedViewController, presented.isBeingDismissed {
                    try? await Task.sleep(nanoseconds: 35_000_000)
                    continue
                }
                return host
            }
            try? await Task.sleep(nanoseconds: 35_000_000)
        }
        return topViewController()
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .sorted { lhs, rhs in
                (lhs.activationState == .foregroundActive ? 0 : 1) < (rhs.activationState == .foregroundActive ? 0 : 1)
            }
        let normalWindows = scenes
            .flatMap(\.windows)
            .filter { $0.windowLevel == .normal && !$0.isHidden }
        let keyWindow = normalWindows.first(where: \.isKeyWindow)
            ?? normalWindows.first
            ?? scenes.first?.windows.first
        guard var top = keyWindow?.rootViewController else { return nil }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

// MARK: - Media Locator & Color Hex Extension

enum MediaLocator {
    static func url(for string: String) -> URL? {
        url(for: string, allowLocalFile: true)
    }

    static func url(for string: String, allowLocalFile: Bool) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("meine-studio://") {
            guard allowLocalFile else { return nil }
            let rawName = String(trimmed.dropFirst("meine-studio://".count))
            let safeName = URL(fileURLWithPath: rawName).lastPathComponent
            guard !safeName.isEmpty,
                  safeName != ".",
                  safeName != "..",
                  !rawName.contains(".."),
                  !rawName.contains("/"),
                  !rawName.contains("\\") else { return nil }
            let exportsDir = AudioStudioEngine.studioExportsDirectory().standardizedFileURL.resolvingSymlinksInPath()
            let candidate = exportsDir.appendingPathComponent(safeName).standardizedFileURL.resolvingSymlinksInPath()
            let prefix = exportsDir.path.hasSuffix("/") ? exportsDir.path : exportsDir.path + "/"
            guard candidate.path.hasPrefix(prefix) else { return nil }
            return candidate
        }
        if lower.hasPrefix("meine-cover://") {
            guard allowLocalFile else { return nil }
            return URL(string: trimmed)
        }
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        // Standard IPTV / live streaming protocols (routed to VLCKit extended decoder)
        if lower.hasPrefix("rtmp://") || lower.hasPrefix("rtmps://")
            || lower.hasPrefix("rtsp://") || lower.hasPrefix("rtsps://")
            || lower.hasPrefix("udp://") || lower.hasPrefix("rtp://")
            || lower.hasPrefix("mms://") || lower.hasPrefix("mmsh://")
            || lower.hasPrefix("srt://") {
            return URL(string: trimmed)
        }
        if lower.hasPrefix("file://") {
            guard allowLocalFile else { return nil }
            guard let parsed = URL(string: trimmed) else { return nil }
            return LocalFileAccessBroker.relocateSandboxPathIfNeeded(parsed)
        }
        if trimmed.hasPrefix("/") {
            guard allowLocalFile else { return nil }
            return LocalFileAccessBroker.relocateSandboxPathIfNeeded(URL(fileURLWithPath: trimmed))
        }
        if lower.hasPrefix("meine-cloud://") {
            let host = URL(string: trimmed)?.host?.lowercased() ?? ""
            if CloudDriveResolver.supportedDeferredHosts.contains(host) {
                return URL(string: trimmed)
            }
            return nil
        }
        // Reject dangerous or non-media schemes (javascript:, data:, tel:, mailto:, etc.)
        if let colonIdx = trimmed.firstIndex(of: ":") {
            let scheme = String(trimmed[..<colonIdx]).lowercased()
            if scheme != "http" && scheme != "https" {
                return nil
            }
        }
        if allowLocalFile, let bundled = Bundle.main.url(forResource: trimmed, withExtension: nil) {
            return bundled
        }
        return nil
    }
}

extension Color {
    init(hex: String) {
        let rgb = HexColor.parse(hex)
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    /// True WCAG 2.1 contrast ratio picker comparing dark charcoal (`#14161B`) vs pure white (`#FFFFFF`).
    /// Fixes mid-luminance accents like gold (`#E5A93C`, L≈0.453) that previously received unreadable white ink.
    static func contrastingInk(forHex hex: String?) -> Color {
        guard let hex, !hex.isEmpty else { return .white }
        let rgb = HexColor.parse(hex)
        let lum = RelativeLuminance.value(r: rgb.r, g: rgb.g, b: rgb.b)
        let contrastWithDark = (lum + 0.05) / 0.0585
        let contrastWithWhite = 1.05 / (lum + 0.05)
        return contrastWithDark >= contrastWithWhite
            ? Color(red: 0x14 / 255.0, green: 0x16 / 255.0, blue: 0x1B / 255.0)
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
