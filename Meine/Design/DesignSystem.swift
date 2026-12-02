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
        case .liquidGlass: return 24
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
            return MeineThemeShape(kind: .continuous(cornerRadiusOverride ?? 24))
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
    var homeWallpaperBlur: Double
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
    }

    /// Applies one of the 10 iconic full-app design paradigms — transforming geometry, materials, ambient backdrop, typography & controls cohesively.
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
            homeBackdropMode = .solidHSB
            background = HSBColor(baseHex: "#000000", saturation: 0.0, brightness: 0.0)
            glassOpacity = 0.86
            glassFrost = .clear
        case .minimalInk:
            metallicFinish = .none
            homeBackdropMode = .solidHSB
            background = HSBColor(baseHex: "#F7F5F0", saturation: 0.03, brightness: 0.97)
            glassOpacity = 0.96
            glassFrost = .clear
        case .hiFiStudio:
            metallicFinish = .none
            homeBackdropMode = .solidHSB
            background = HSBColor(baseHex: "#101218", saturation: 0.20, brightness: 0.09)
            glassOpacity = 0.90
            glassFrost = .clear
        }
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
    var filledAccentInkColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0x07 / 255.0, green: 0x0B / 255.0, blue: 0x12 / 255.0, alpha: 1.0)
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
        case .cyberpunk:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x09 / 255.0, green: 0x12 / 255.0, blue: 0x1F / 255.0, alpha: 0.94)
                    : UIColor(red: 0xEA / 255.0, green: 0xF3 / 255.0, blue: 0xF8 / 255.0, alpha: 1.0)
            })
        case .y3kChrome:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x19 / 255.0, green: 0x1F / 255.0, blue: 0x2C / 255.0, alpha: 0.92)
                    : UIColor(red: 0xEC / 255.0, green: 0xF0 / 255.0, blue: 0xF6 / 255.0, alpha: 1.0)
            })
        case .frutigerAero:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x0E / 255.0, green: 0x2D / 255.0, blue: 0x44 / 255.0, alpha: 0.88)
                    : UIColor(red: 0xF0 / 255.0, green: 0xFA / 255.0, blue: 0xFF / 255.0, alpha: 0.86)
            })
        case .neoBrutal:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x1C / 255.0, green: 0x1B / 255.0, blue: 0x18 / 255.0, alpha: 1.0)
                    : UIColor(red: 0xFF / 255.0, green: 0xFF / 255.0, blue: 0xFF / 255.0, alpha: 1.0)
            })
        case .artDeco:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x0D / 255.0, green: 0x24 / 255.0, blue: 0x20 / 255.0, alpha: 0.96)
                    : UIColor(red: 0xF7 / 255.0, green: 0xF2 / 255.0, blue: 0xE5 / 255.0, alpha: 1.0)
            })
        case .retroCRT:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x18 / 255.0, green: 0x11 / 255.0, blue: 0x05 / 255.0, alpha: 0.96)
                    : UIColor(red: 0xFB / 255.0, green: 0xF3 / 255.0, blue: 0xE2 / 255.0, alpha: 1.0)
            })
        case .cinemaOLED:
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x0D / 255.0, green: 0x0E / 255.0, blue: 0x13 / 255.0, alpha: 1.0)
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
            case .cyberpunk:
                return dark
                    ? UIColor(red: 0.05, green: 0.10, blue: 0.17, alpha: 0.90)
                    : UIColor(red: 0.89, green: 0.95, blue: 0.98, alpha: 1.0)
            case .y3kChrome:
                return dark
                    ? UIColor(red: 0.14, green: 0.17, blue: 0.24, alpha: 0.88)
                    : UIColor(red: 0.90, green: 0.92, blue: 0.96, alpha: 1.0)
            case .frutigerAero:
                return dark
                    ? UIColor(red: 0.08, green: 0.22, blue: 0.34, alpha: 0.86)
                    : UIColor(red: 0.88, green: 0.97, blue: 1.0, alpha: 0.88)
            case .neoBrutal:
                return dark
                    ? UIColor(red: 0.14, green: 0.14, blue: 0.13, alpha: 1.0)
                    : UIColor(red: 1.0, green: 0.99, blue: 0.95, alpha: 1.0)
            case .artDeco:
                return dark
                    ? UIColor(red: 0.07, green: 0.16, blue: 0.14, alpha: 1.0)
                    : UIColor(red: 0.96, green: 0.93, blue: 0.85, alpha: 1.0)
            case .retroCRT:
                return dark
                    ? UIColor(red: 0.12, green: 0.085, blue: 0.025, alpha: 1.0)
                    : UIColor(red: 0.97, green: 0.93, blue: 0.84, alpha: 1.0)
            case .cinemaOLED:
                return dark
                    ? UIColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1.0)
                    : UIColor(white: 0.0, alpha: 0.06)
            case .hiFiStudio:
                return dark
                    ? UIColor(red: 0.14, green: 0.155, blue: 0.20, alpha: 1.0)
                    : UIColor(red: 0.92, green: 0.93, blue: 0.95, alpha: 1.0)
            case .minimalInk:
                return dark
                    ? UIColor(white: 1.0, alpha: 0.08)
                    : UIColor(white: 0.0, alpha: 0.045)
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
            case .cyberpunk:
                return dark
                    ? UIColor(red: 0.0, green: 0.94, blue: 1.0, alpha: 0.34)
                    : UIColor(red: 0.0, green: 0.43, blue: 0.50, alpha: 0.26)
            case .y3kChrome:
                return dark
                    ? UIColor(red: 0.82, green: 0.88, blue: 0.98, alpha: 0.32)
                    : UIColor(red: 0.30, green: 0.36, blue: 0.48, alpha: 0.20)
            case .frutigerAero:
                return dark
                    ? UIColor(red: 0.40, green: 0.85, blue: 1.0, alpha: 0.38)
                    : UIColor(red: 0.0, green: 0.52, blue: 0.78, alpha: 0.30)
            case .neoBrutal:
                return dark
                    ? UIColor(red: 0.98, green: 0.95, blue: 0.88, alpha: 0.85)
                    : UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 0.92)
            case .artDeco:
                return dark
                    ? UIColor(red: 0.86, green: 0.72, blue: 0.34, alpha: 0.45)
                    : UIColor(red: 0.56, green: 0.42, blue: 0.08, alpha: 0.30)
            case .retroCRT:
                return dark
                    ? UIColor(red: 1.0, green: 0.69, blue: 0.0, alpha: 0.42)
                    : UIColor(red: 0.63, green: 0.36, blue: 0.0, alpha: 0.30)
            case .minimalInk, .hiFiStudio:
                return dark ? UIColor(white: 1.0, alpha: 0.18) : UIColor(white: 0.0, alpha: 0.14)
            case .cinemaOLED:
                return dark
                    ? UIColor(red: 0.90, green: 0.77, blue: 0.47, alpha: 0.24)
                    : UIColor(white: 0.0, alpha: 0.08)
            case .liquidGlass:
                return dark ? UIColor(white: 1.0, alpha: 0.11) : UIColor(white: 0.0, alpha: 0.07)
            }
        })
    }

    var surfaceCardFill: Color {
        let tpl = uiTemplate
        return Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch tpl {
            case .cyberpunk:
                return dark
                    ? UIColor(red: 0.04, green: 0.075, blue: 0.13, alpha: 0.90)
                    : UIColor(red: 0.93, green: 0.97, blue: 0.99, alpha: 1.0)
            case .y3kChrome:
                return dark
                    ? UIColor(red: 0.10, green: 0.13, blue: 0.19, alpha: 0.88)
                    : UIColor(red: 0.94, green: 0.955, blue: 0.98, alpha: 1.0)
            case .frutigerAero:
                return dark
                    ? UIColor(red: 0.06, green: 0.17, blue: 0.27, alpha: 0.84)
                    : UIColor(red: 0.95, green: 0.99, blue: 1.0, alpha: 0.88)
            case .neoBrutal:
                return dark
                    ? UIColor(red: 0.11, green: 0.11, blue: 0.10, alpha: 1.0)
                    : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
            case .artDeco:
                return dark
                    ? UIColor(red: 0.05, green: 0.13, blue: 0.115, alpha: 0.95)
                    : UIColor(red: 0.98, green: 0.96, blue: 0.90, alpha: 1.0)
            case .retroCRT:
                return dark
                    ? UIColor(red: 0.085, green: 0.06, blue: 0.02, alpha: 0.95)
                    : UIColor(red: 0.99, green: 0.96, blue: 0.90, alpha: 1.0)
            case .cinemaOLED:
                return dark
                    ? UIColor(red: 0.06, green: 0.065, blue: 0.09, alpha: 1.0)
                    : UIColor(white: 0.0, alpha: 0.045)
            case .hiFiStudio:
                return dark
                    ? UIColor(red: 0.11, green: 0.125, blue: 0.16, alpha: 1.0)
                    : UIColor(red: 0.95, green: 0.955, blue: 0.965, alpha: 1.0)
            case .minimalInk:
                return dark
                    ? UIColor(white: 1.0, alpha: 0.055)
                    : UIColor(white: 1.0, alpha: 1.0)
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
    @Environment(\.scenePhase) private var scenePhase
    @State private var startDate = Date()

    var body: some View {
        let stops = dark ? finish.darkStops : finish.lightStops
        let baseCol = Color(hex: stops.base)
        let midCol = Color(hex: stops.mid)
        let shadowCol = Color(hex: stops.shadow)
        let specCol = Color(hex: stops.specular)
        let shouldRun = animated && !reduceMotion && scenePhase == .active

        if reduceMotion || !animated {
            LinearGradient(
                colors: [specCol.opacity(0.96), baseCol, midCol, shadowCol],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldRun)) { ctx in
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

/// Full-bleed adaptive Home & App Canvas: renders each paradigm's signature world (Cyberpunk Grid, Y3K Liquid Mercury,
/// Liquid Metallic Silk, Cinema OLED Obsidian, Anodized Hi-Fi Aluminum, Swiss Archival Paper) plus Matrix, Hollow, Aurora,
/// Personal Wallpaper (with live blur + overscan) & HSB — auto-paused when offscreen or inside a full-screen player.
struct MetallicCanvasBackground: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var animated: Bool = true
    @State private var startDate = Date()

    private var paletteTri: (Color, Color, Color) {
        let p = app.theme.homeEffectPalette
        return (Color(hex: p.primaryHex), Color(hex: p.secondaryHex), Color(hex: p.tertiaryHex))
    }

    private var shouldRunShader: Bool {
        animated && !reduceMotion && scenePhase == .active && !app.isInMediaPlayer && !app.presentMiniPlayer && !app.isSearchingSource
    }

    @ViewBuilder
    private var templateSignatureStaticBackdrop: some View {
        switch app.theme.uiTemplate {
        case .cinemaOLED:
            ZStack {
                Color.black
                RadialGradient(
                    colors: [Color(hex: "#E5C478").opacity(0.06), Color.clear],
                    center: .top,
                    startRadius: 20,
                    endRadius: 360
                )
            }
            .ignoresSafeArea()
        case .hiFiStudio:
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "#191C24"), Color(hex: "#101218"), Color(hex: "#0B0D12")],
                    startPoint: .top,
                    endPoint: .bottom
                )
                LinearGradient(
                    colors: [Color.white.opacity(0.045), Color.clear, Color.white.opacity(0.02), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .ignoresSafeArea()
        case .cyberpunk:
            LinearGradient(
                colors: [Color(hex: "#040812"), Color(hex: "#02050B")],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        case .y3kChrome:
            LinearGradient(
                colors: [Color(hex: "#1A202E"), Color(hex: "#0E121B"), Color(hex: "#1E2638")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        case .frutigerAero:
            LinearGradient(
                colors: app.theme.isDarkCanvas
                    ? [Color(hex: "#061B2B"), Color(hex: "#0A2E47"), Color(hex: "#07262E")]
                    : [Color(hex: "#E4F7FF"), Color(hex: "#BEEBFF"), Color(hex: "#C8F5E0")],
                startPoint: .top,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        case .neoBrutal:
            (app.theme.isDarkCanvas ? Color(hex: "#141413") : Color(hex: "#FFF8E7"))
                .ignoresSafeArea()
        case .artDeco:
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "#091F1C"), Color(hex: "#05110F")],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [Color(hex: "#D4AF37").opacity(0.12), Color.clear],
                    center: UnitPoint(x: 0.5, y: 0.16),
                    startRadius: 10,
                    endRadius: 340
                )
            }
            .ignoresSafeArea()
        case .retroCRT:
            ZStack {
                Color(hex: "#0B0804")
                RadialGradient(
                    colors: [Color(hex: "#FFB000").opacity(0.09), Color.clear],
                    center: .center,
                    startRadius: 20,
                    endRadius: 380
                )
            }
            .ignoresSafeArea()
        case .minimalInk, .liquidGlass:
            app.theme.backgroundColor
                .ignoresSafeArea()
        }
    }

    var body: some View {
        let shouldAnimate = shouldRunShader
        Group {
            switch app.theme.homeBackdropMode {
            case .solidHSB:
                ((app.theme.uiTemplate.forcesDarkCanvas && !app.theme.isDarkHSBCanvas)
                    ? Color(hex: "#07080C")
                    : app.theme.backgroundColor)
                    .ignoresSafeArea()

            case .metallicSilk:
                switch app.theme.uiTemplate {
                case .cyberpunk:
                    if reduceMotion || !animated {
                        templateSignatureStaticBackdrop
                    } else {
                        GeometryReader { geo in
                            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { ctx in
                                let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                                Rectangle()
                                    .fill(Color(hex: "#03060C"))
                                    .colorEffect(
                                        ShaderLibrary.meineCyberGrid(
                                            .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                            .float(elapsed),
                                            .color(Color(hex: "#00F0FF")),
                                            .color(Color(hex: "#38BDF8"))
                                        )
                                    )
                            }
                        }
                        .ignoresSafeArea()
                    }
                case .y3kChrome:
                    if reduceMotion || !animated {
                        templateSignatureStaticBackdrop
                    } else {
                        GeometryReader { geo in
                            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { ctx in
                                let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                                Rectangle()
                                    .fill(Color(hex: "#0E111A"))
                                    .colorEffect(
                                        ShaderLibrary.meineY3KMercury(
                                            .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                            .float(elapsed),
                                            .color(Color(hex: "#0B0E16")),
                                            .color(Color(hex: "#45526B")),
                                            .color(Color(hex: "#F1F5F9"))
                                        )
                                    )
                            }
                        }
                        .ignoresSafeArea()
                    }
                case .frutigerAero:
                    if reduceMotion || !animated {
                        templateSignatureStaticBackdrop
                    } else {
                        let darkCanvas = app.theme.isDarkCanvas
                        GeometryReader { geo in
                            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { ctx in
                                let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                                Rectangle()
                                    .fill(darkCanvas ? Color(hex: "#061B2B") : Color(hex: "#E4F7FF"))
                                    .colorEffect(
                                        ShaderLibrary.meineAeroCaustics(
                                            .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                            .float(elapsed),
                                            .color(darkCanvas ? Color(hex: "#061B2B") : Color(hex: "#E6F8FF")),
                                            .color(darkCanvas ? Color(hex: "#0C3D5E") : Color(hex: "#B5EAFF")),
                                            .color(darkCanvas ? Color(hex: "#0D4A42") : Color(hex: "#A8F5CA"))
                                        )
                                    )
                            }
                        }
                        .ignoresSafeArea()
                    }
                case .neoBrutal:
                    if reduceMotion || !animated {
                        templateSignatureStaticBackdrop
                    } else {
                        let darkCanvas = app.theme.isDarkCanvas
                        GeometryReader { geo in
                            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !shouldAnimate)) { ctx in
                                let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                                Rectangle()
                                    .fill(darkCanvas ? Color(hex: "#141413") : Color(hex: "#FFF8E7"))
                                    .colorEffect(
                                        ShaderLibrary.meineBrutalHalftone(
                                            .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                            .float(elapsed),
                                            .color(darkCanvas ? Color(hex: "#141413") : Color(hex: "#FFF8E7")),
                                            .color(darkCanvas ? Color(hex: "#FFF8E7") : Color(hex: "#141518")),
                                            .color(darkCanvas ? Color(hex: "#FF595E") : Color(hex: "#E63946"))
                                        )
                                    )
                            }
                        }
                        .ignoresSafeArea()
                    }
                case .artDeco:
                    if reduceMotion || !animated {
                        templateSignatureStaticBackdrop
                    } else {
                        GeometryReader { geo in
                            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !shouldAnimate)) { ctx in
                                let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                                Rectangle()
                                    .fill(Color(hex: "#061412"))
                                    .colorEffect(
                                        ShaderLibrary.meineDecoSunburst(
                                            .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                            .float(elapsed),
                                            .color(Color(hex: "#061412")),
                                            .color(Color(hex: "#D4AF37")),
                                            .color(Color(hex: "#F5D67B"))
                                        )
                                    )
                            }
                        }
                        .ignoresSafeArea()
                    }
                case .retroCRT:
                    if reduceMotion || !animated {
                        templateSignatureStaticBackdrop
                    } else {
                        GeometryReader { geo in
                            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { ctx in
                                let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                                Rectangle()
                                    .fill(Color(hex: "#0B0804"))
                                    .colorEffect(
                                        ShaderLibrary.meineAmberCRT(
                                            .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                            .float(elapsed),
                                            .color(Color(hex: "#0B0804")),
                                            .color(Color(hex: "#FFB000")),
                                            .color(Color(hex: "#FFD966"))
                                        )
                                    )
                            }
                        }
                        .ignoresSafeArea()
                    }
                case .cinemaOLED, .hiFiStudio:
                    templateSignatureStaticBackdrop
                case .minimalInk, .liquidGlass:
                    if app.theme.metallicFinish == .none {
                        app.theme.backgroundColor
                            .ignoresSafeArea()
                    } else {
                        ZStack {
                            MetallicSilkBackdropView(
                                finish: app.theme.metallicFinish,
                                dark: app.theme.isDarkCanvas,
                                animated: shouldAnimate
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
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { ctx in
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
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { ctx in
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
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { ctx in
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
                let blurRadius = CGFloat(app.theme.clampedHomeWallpaperBlur)
                let overscan: CGFloat = blurRadius > 0.5 ? (1.0 + min(blurRadius * 0.008, 0.22)) : 1.0
                ZStack {
                    if let wallpaper = app.theme.homeWallpaperImage {
                        Color.clear
                            .overlay {
                                Image(uiImage: wallpaper)
                                    .resizable()
                                    .scaledToFill()
                                    .scaleEffect(overscan)
                                    .blur(radius: blurRadius, opaque: false)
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
                            HapticTap.selection()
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
                } else if role != .primary {
                    shape.strokeBorder(neutralBorder, lineWidth: borderWidth)
                }
            }
            .shadow(
                color: tpl == .neoBrutal
                    ? (dark ? Color(hex: "#FFF8E7").opacity(0.85) : Color(hex: "#141518"))
                    : ((tpl == .cyberpunk && role == .primary && dark) ? Color(hex: "#00F0FF").opacity(0.24)
                        : ((tpl == .retroCRT && role == .primary && dark) ? Color(hex: "#FFB000").opacity(0.28) : .clear)),
                radius: tpl == .neoBrutal ? 0 : 8,
                x: tpl == .neoBrutal ? (brutalPress ? 0 : 3) : 0,
                y: tpl == .neoBrutal ? (brutalPress ? 0 : 3) : 2
            )
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .offset(
                x: brutalPress ? 2.5 : 0,
                y: brutalPress ? 2.5 : ((tpl == .hiFiStudio && configuration.isPressed && !reduceMotion) ? 1.0 : 0)
            )
            .scaleEffect(tpl == .neoBrutal ? 1.0 : (configuration.isPressed && !reduceMotion ? 0.975 : 1.0))
            .opacity(isEnabled ? (configuration.isPressed && tpl != .neoBrutal ? 0.84 : 1.0) : 0.45)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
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
                            : (tpl == .frutigerAero || tpl == .neoBrutal ? .white : stageInverseInk)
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
                        case .hiFiStudio, .liquidGlass, .minimalInk:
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
                        case .liquidGlass, .minimalInk:
                            shape.strokeBorder(stageInk.opacity(0.15), lineWidth: 0.8)
                        }
                    }
                    .shadow(
                        color: primaryPlayShadowColor(for: tpl),
                        radius: (tpl == .minimalInk || tpl == .neoBrutal) ? 0 : 12,
                        x: tpl == .neoBrutal ? 3 : 0,
                        y: tpl == .minimalInk ? 0 : (tpl == .neoBrutal ? 3 : 4)
                    )
            } else {
                configuration.label
                    .foregroundStyle(stageInk)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(stageInk.opacity(0.10), in: shape)
                    .overlay(shape.strokeBorder(stageInk.opacity(0.16), lineWidth: 0.75))
            }
        }
        .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1.0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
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
        let brutalStroke = colorScheme == .dark ? Color(hex: "#FFF8E7") : Color(hex: "#141518")
        Button {
            HapticTap.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                if tpl == .hiFiStudio && isSelected {
                    Circle()
                        .fill(Color(hex: "#0D1117"))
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
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .background(
                isSelected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                in: shape
            )
            .overlay(
                shape.strokeBorder(
                    isSelected
                        ? (tpl == .y3kChrome ? Color.white.opacity(0.55) : (tpl == .neoBrutal ? brutalStroke : Color.clear))
                        : (tpl == .neoBrutal ? brutalStroke : app.theme.chipBorderColor),
                    lineWidth: tpl.borderWidth
                )
            )
            .shadow(
                color: tpl == .neoBrutal ? brutalStroke.opacity(colorScheme == .dark ? 0.85 : 1.0) : .clear,
                radius: 0,
                x: tpl == .neoBrutal ? 2 : 0,
                y: tpl == .neoBrutal ? 2 : 0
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

enum MeineSurfaceRole: Sendable {
    case card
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

    func body(content: Content) -> some View {
        let tpl = app?.theme.uiTemplate ?? .liquidGlass
        let opacity = max(app?.theme.clampedGlassOpacity ?? 0.58, minBackdropOpacity)
        let frost = app?.theme.glassFrost ?? .ultraThin
        let dark = colorScheme == .dark
        let customHex = app?.theme.glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomTint = customHex?.isEmpty == false
        let baseTint: Color = app?.theme.resolvedGlassTintColor(isDark: dark)
            ?? (dark ? Color(hex: "#0D121B") : Color.white)

        let shape: MeineThemeShape = {
            switch role {
            case .capsule:
                return tpl.pillShape()
            case .floatingChrome:
                switch tpl {
                case .cyberpunk: return MeineThemeShape(kind: .chamfered(10))
                case .artDeco: return MeineThemeShape(kind: .steppedDeco(8))
                case .neoBrutal: return MeineThemeShape(kind: .continuous(4))
                case .retroCRT: return MeineThemeShape(kind: .continuous(4))
                case .minimalInk: return MeineThemeShape(kind: .continuous(6))
                case .hiFiStudio: return MeineThemeShape(kind: .continuous(10))
                case .liquidGlass, .y3kChrome, .frutigerAero, .cinemaOLED: return MeineThemeShape(kind: .capsule)
                }
            case .card:
                return tpl.cardShape(cornerRadiusOverride: cornerRadius == 22 ? nil : cornerRadius)
            }
        }()

        let fillAlpha: Double = {
            if minBackdropOpacity > 0 {
                return max(minBackdropOpacity, opacity * (dark ? 0.84 : 0.90))
            }
            if tpl != .liquidGlass && !hasCustomTint {
                switch tpl {
                case .cyberpunk: return dark ? (0.64 + opacity * 0.28) : (0.76 + opacity * 0.20)
                case .y3kChrome: return dark ? (0.58 + opacity * 0.30) : (0.74 + opacity * 0.20)
                case .frutigerAero: return dark ? (0.56 + opacity * 0.28) : (0.58 + opacity * 0.30)
                case .neoBrutal: return 1.0
                case .artDeco: return 0.82 + opacity * 0.16
                case .retroCRT: return 0.84 + opacity * 0.14
                case .cinemaOLED: return 0.78 + opacity * 0.20
                case .minimalInk: return 0.86 + opacity * 0.14
                case .hiFiStudio: return 0.76 + opacity * 0.22
                case .liquidGlass: break
                }
            }
            if opacity <= 0.01 { return 0.0 }
            if hasCustomTint {
                return opacity * (dark ? 0.68 : 0.62)
            }
            return dark ? (opacity * 0.78) : (opacity * 0.86)
        }()

        let materialAlpha: Double = {
            if minBackdropOpacity > 0 { return max(0.75, opacity) }
            guard tpl.usesGlassMaterial, frost.material != nil, opacity >= 0.08 else { return 0.0 }
            return min(1.0, opacity)
        }()

        content
            .background {
                ZStack {
                    if let mat = (minBackdropOpacity > 0 ? (frost.material ?? .ultraThinMaterial) : frost.material),
                       materialAlpha > 0.01 {
                        shape
                            .fill(mat)
                            .opacity(materialAlpha)
                    }
                    if tpl == .y3kChrome && !hasCustomTint && dark {
                        shape.fill(
                            LinearGradient(
                                colors: [Color(hex: "#283246").opacity(fillAlpha), Color(hex: "#121722").opacity(fillAlpha), Color(hex: "#1D2536").opacity(fillAlpha)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.16), Color.clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    } else if tpl == .frutigerAero && !hasCustomTint {
                        shape.fill(
                            LinearGradient(
                                colors: dark
                                    ? [Color(hex: "#113752").opacity(fillAlpha), Color(hex: "#082032").opacity(fillAlpha)]
                                    : [Color.white.opacity(fillAlpha), Color(hex: "#DFF4FF").opacity(fillAlpha)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        // Iconic 2007 glossy dome specular highlight
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(dark ? 0.18 : 0.68), Color.white.opacity(0.05), .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    } else if tpl == .artDeco && !hasCustomTint && dark {
                        shape.fill(
                            LinearGradient(
                                colors: [Color(hex: "#0F2A25").opacity(fillAlpha), Color(hex: "#071614").opacity(fillAlpha)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    } else if tpl == .hiFiStudio && !hasCustomTint && dark {
                        shape.fill(
                            LinearGradient(
                                colors: [Color(hex: "#202430").opacity(fillAlpha), Color(hex: "#14171F").opacity(fillAlpha)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    } else if fillAlpha > 0.005 {
                        shape.fill(baseTint.opacity(fillAlpha))
                    }
                }
            }
            .overlay {
                if tpl == .cyberpunk {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color(hex: "#00F0FF").opacity(dark ? 0.56 : 0.42), Color(hex: "#38BDF8").opacity(0.24), Color(hex: "#00F0FF").opacity(0.42)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
                    if role == .card || role == .floatingChrome {
                        CyberCornerBrackets(
                            color: Color(hex: "#00F0FF").opacity(dark ? 0.85 : 0.60),
                            cut: role == .floatingChrome ? 10 : 12,
                            legLength: role == .floatingChrome ? 7 : 9,
                            lineWidth: 1.25
                        )
                    }
                } else if tpl == .y3kChrome {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(dark ? 0.62 : 0.40),
                                Color(hex: "#67E8F9").opacity(dark ? 0.52 : 0.30),
                                Color(hex: "#E879F9").opacity(dark ? 0.42 : 0.24),
                                Color(hex: "#A5B4FC").opacity(dark ? 0.48 : 0.28),
                                Color.white.opacity(dark ? 0.52 : 0.34)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.25
                    )
                } else if tpl == .frutigerAero {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(dark ? 0.55 : 0.90), Color(hex: "#38BDF8").opacity(0.55), Color(hex: "#10B981").opacity(0.35)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.15
                    )
                } else if tpl == .neoBrutal {
                    shape.strokeBorder(
                        dark ? Color(hex: "#FFF8E7") : Color(hex: "#141518"),
                        lineWidth: 2.0
                    )
                } else if tpl == .artDeco {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color(hex: "#F5D67B").opacity(0.70), Color(hex: "#A68022").opacity(0.38), Color(hex: "#D4AF37").opacity(0.60)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.05
                    )
                    if role == .card || role == .floatingChrome {
                        DecoCornerOrnaments(color: Color(hex: "#F5D67B").opacity(0.65), step: role == .floatingChrome ? 6 : 9)
                    }
                } else if tpl == .retroCRT {
                    shape.strokeBorder(
                        Color(hex: "#FFB000").opacity(dark ? 0.48 : 0.35),
                        lineWidth: 1.05
                    )
                } else if tpl == .cinemaOLED {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color(hex: "#E5C478").opacity(dark ? 0.34 : 0.22), Color(hex: "#8F6F30").opacity(0.16), Color(hex: "#E5C478").opacity(dark ? 0.26 : 0.16)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                } else if tpl == .hiFiStudio {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(dark ? 0.22 : 0.30), Color.black.opacity(dark ? 0.52 : 0.14)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.1
                    )
                } else if tpl == .minimalInk {
                    shape.strokeBorder(
                        dark ? Color.white.opacity(0.16) : Color.black.opacity(0.14),
                        lineWidth: 1.0
                    )
                } else {
                    let edgeHighlight: Color = hasCustomTint
                        ? baseTint.opacity(0.22 + opacity * 0.42)
                        : (dark ? Color.white.opacity(0.16 + opacity * 0.14) : Color.white.opacity(0.65))
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [edgeHighlight, border.opacity(0.40 + opacity * 0.28), edgeHighlight.opacity(0.35)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: hasCustomTint ? 0.9 : tpl.borderWidth
                    )
                }
            }
            .shadow(
                color: surfaceShadowColor(for: tpl, dark: dark),
                radius: (tpl == .minimalInk || tpl == .cinemaOLED || tpl == .neoBrutal) ? 0 : 10,
                x: tpl == .neoBrutal ? 3.5 : 0,
                y: (tpl == .minimalInk || tpl == .cinemaOLED) ? 0 : (tpl == .neoBrutal ? 3.5 : 3)
            )
    }

    private func surfaceShadowColor(for tpl: AppUIStyleTemplate, dark: Bool) -> Color {
        switch tpl {
        case .neoBrutal:
            return dark ? Color(hex: "#FFF8E7").opacity(0.85) : Color(hex: "#141518")
        case .cyberpunk:
            return dark ? Color(hex: "#00F0FF").opacity(0.10) : .clear
        case .retroCRT:
            return dark ? Color(hex: "#FFB000").opacity(0.12) : .clear
        case .frutigerAero:
            return Color(hex: "#0077B6").opacity(dark ? 0.18 : 0.10)
        case .y3kChrome:
            return dark ? Color(hex: "#A5B4FC").opacity(0.12) : .clear
        case .liquidGlass:
            return Color.black.opacity(dark ? 0.22 : 0.05)
        default:
            return .clear
        }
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

    func meineSurface(
        _ role: MeineSurfaceRole = .card,
        cornerRadius: CGFloat = 22,
        border: Color = .primary.opacity(0.08),
        minBackdropOpacity: Double = 0.0
    ) -> some View {
        modifier(MeineSurfaceModifier(role: role, cornerRadius: cornerRadius, border: border, minBackdropOpacity: minBackdropOpacity))
    }

    func liquidGlassCard(cornerRadius: CGFloat = 22, border: Color = .primary.opacity(0.08)) -> some View {
        modifier(MeineSurfaceModifier(role: .card, cornerRadius: cornerRadius, border: border))
    }

    func liquidGlassCapsule(border: Color = .primary.opacity(0.08), minBackdropOpacity: Double = 0.0) -> some View {
        modifier(MeineSurfaceModifier(role: .capsule, cornerRadius: 22, border: border, minBackdropOpacity: minBackdropOpacity))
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
        .preferredColorScheme(app.theme.uiTemplate.forcesDarkCanvas ? .dark : nil)
    }
}

// MARK: - Cached Cover Artwork Pipeline (64MB Memory NSCache + Off-Main ImageIO Downsampling + Deterministic SHA-256 Disk Cache)

private actor CoverImageCoordinator {
    static let shared = CoverImageCoordinator()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private var activeSlots: Int = 0
    private let maxConcurrent: Int = 6
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private func acquireSlot() async {
        if activeSlots < maxConcurrent {
            activeSlots += 1
            return
        }
        await withCheckedContinuation { cont in
            waiters.append(cont)
        }
    }

    private func releaseSlot() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            activeSlots = max(0, activeSlots - 1)
        }
    }

    func fetch(memKey: String, url: URL, maxPixelSize: Int) async -> UIImage? {
        if let existing = inFlight[memKey] {
            return await existing.value
        }
        let task = Task<UIImage?, Never> { [weak self] in
            guard let self else { return nil }
            await self.acquireSlot()
            defer { Task { await self.releaseSlot() } }
            guard !Task.isCancelled else { return nil }

            if url.isFileURL {
                let loaded: UIImage? = await Task.detached(priority: .userInitiated) {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else { return nil }
                    return CoverImagePipeline.downsample(data: data, maxPixelSize: maxPixelSize)
                }.value
                if let loaded { CoverImagePipeline.storeMemory(loaded, for: memKey) }
                return loaded
            }

            let diskKey = "cover_\(StableHash.sha256Hex(of: url.absoluteString))"
            if let diskData = await LRUDiskCache.shared.get(key: diskKey) {
                let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                    CoverImagePipeline.downsample(data: diskData, maxPixelSize: maxPixelSize)
                }.value
                if let decoded {
                    CoverImagePipeline.storeMemory(decoded, for: memKey)
                    return decoded
                }
            }

            guard !Task.isCancelled else { return nil }
            guard let (data, resp) = try? await URLSession.shared.data(from: url),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else {
                return nil
            }
            let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                CoverImagePipeline.downsample(data: data, maxPixelSize: maxPixelSize)
            }.value
            if let decoded {
                try? await LRUDiskCache.shared.put(key: diskKey, data: data)
                CoverImagePipeline.storeMemory(decoded, for: memKey)
            }
            return decoded
        }
        inFlight[memKey] = task
        let result = await task.value
        inFlight.removeValue(forKey: memKey)
        return result
    }
}

enum CoverImagePipeline {
    private static let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        cache.countLimit = 400
        return cache
    }()

    static func memoryImage(for key: String) -> UIImage? {
        memoryCache.object(forKey: key as NSString)
    }

    static func storeMemory(_ image: UIImage, for key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        memoryCache.setObject(image, forKey: key as NSString, cost: max(1, cost))
    }

    static func downsample(data: Data, maxPixelSize: Int = 512) -> UIImage? {
        let cfData = data as CFData
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let src = CGImageSourceCreateWithData(cfData, sourceOpts as CFDictionary) {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize)
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                let ui = UIImage(cgImage: cg)
                return ui.preparingForDisplay() ?? ui
            }
        }
        guard let fallback = UIImage(data: data) else { return nil }
        return fallback.preparingForDisplay() ?? fallback
    }

    static func load(urlString: String, maxPixelSize: Int = 512) async -> UIImage? {
        let memKey = "\(maxPixelSize):\(urlString)"
        if let cached = memoryImage(for: memKey) {
            return cached
        }
        guard let url = MediaLocator.url(for: urlString) else { return nil }
        return await CoverImageCoordinator.shared.fetch(memKey: memKey, url: url, maxPixelSize: maxPixelSize)
    }
}

struct CachedCoverImage: View {
    var urlString: String?
    var fallbackSymbol: String = "photo"
    var maxPixelSize: Int = 512
    @State private var image: UIImage?

    var body: some View {
        let resolvedImage: UIImage? = image ?? urlString.flatMap { CoverImagePipeline.memoryImage(for: "\(maxPixelSize):\($0)") }
        Group {
            if let resolvedImage {
                Color.clear
                    .overlay {
                        Image(uiImage: resolvedImage)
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
        .animation(.easeOut(duration: 0.22), value: resolvedImage != nil)
        .task(id: urlString) {
            await load()
        }
    }

    private func load() async {
        guard let urlString, !urlString.isEmpty else {
            image = nil
            return
        }
        let memKey = "\(maxPixelSize):\(urlString)"
        if let cached = CoverImagePipeline.memoryImage(for: memKey) {
            image = cached
            return
        }
        let loaded = await CoverImagePipeline.load(urlString: urlString, maxPixelSize: maxPixelSize)
        if !Task.isCancelled {
            image = loaded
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

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onFinish: () -> Void
        init(onPick: @escaping (URL) -> Void, onFinish: @escaping () -> Void) {
            self.onPick = onPick
            self.onFinish = onFinish
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
            onFinish()
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish()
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

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        let onFinish: () -> Void
        init(onPick: @escaping ([URL]) -> Void, onFinish: @escaping () -> Void) {
            self.onPick = onPick
            self.onFinish = onFinish
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if !urls.isEmpty { onPick(urls) }
            onFinish()
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish()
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

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onFinish: () -> Void
        init(onPick: @escaping (URL) -> Void, onFinish: @escaping () -> Void) {
            self.onPick = onPick
            self.onFinish = onFinish
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
            onFinish()
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish()
        }
    }
}

/// Imperative UIKit folder picker presenter immune to iOS 18/26 SwiftUI `.fileImporter`-inside-`.sheet` and `.background` deadlocks.
/// Presents `UIDocumentPickerViewController(forOpeningContentTypes: [.folder])` directly on the topmost active `UIViewController`.
@MainActor
final class UIKitFolderPickerPresenter: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static let shared = UIKitFolderPickerPresenter()

    private var onPick: ((URL) -> Void)?
    private var onCancel: (() -> Void)?
    private var isPresenting = false

    func presentFolderPicker(
        onPick: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        guard !isPresenting else { return }
        guard let host = Self.topViewController() else {
            onCancel()
            return
        }
        isPresenting = true
        self.onPick = onPick
        self.onCancel = onCancel

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        picker.presentationController?.delegate = self
        host.present(picker, animated: true)
    }

    private func finishWithURL(_ url: URL?) {
        let pick = onPick
        let cancel = onCancel
        onPick = nil
        onCancel = nil
        isPresenting = false

        // Give UIKit / DOCRemoteViewController a brief settle tick before dismissing any underlying SwiftUI sheet
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 140_000_000)
            if let url {
                pick?(url)
            } else {
                cancel?()
            }
        }
    }

    nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let first = urls.first
        Task { @MainActor [weak self] in
            self?.finishWithURL(first)
        }
    }

    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor [weak self] in
            self?.finishWithURL(nil)
        }
    }

    nonisolated func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        Task { @MainActor [weak self] in
            self?.finishWithURL(nil)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .sorted { lhs, rhs in
                (lhs.activationState == .foregroundActive ? 0 : 1) < (rhs.activationState == .foregroundActive ? 0 : 1)
            }
        let keyWindow = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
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
