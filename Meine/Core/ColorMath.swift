import Foundation

enum ContrastInk: Equatable, Sendable {
    case dark
    case light
    var hex: String { self == .dark ? "1E1E1E" : "F5F5F7" }
}

struct PaletteSwatch: Equatable, Hashable, Sendable, Identifiable {
    var id: String { hex }
    var hex: String
    var name: String
    var defaultSaturation: Double
    var defaultBrightness: Double
    var isAchromatic: Bool
}

enum Palette12 {
    static let allHex: [String] = [
        "#FF0000", "#FF8000", "#FFFF00", "#00FF00", "#0000FF", "#4B0082",
        "#800080", "#FFC0CB", "#8B4513", "#000000", "#FFFFFF", "#808080"
    ]

    static let swatches: [PaletteSwatch] = [
        PaletteSwatch(hex: "#FF0000", name: "Đỏ", defaultSaturation: 0.14, defaultBrightness: 0.98, isAchromatic: false),
        PaletteSwatch(hex: "#FF8000", name: "Cam", defaultSaturation: 0.16, defaultBrightness: 0.98, isAchromatic: false),
        PaletteSwatch(hex: "#FFFF00", name: "Vàng", defaultSaturation: 0.14, defaultBrightness: 0.98, isAchromatic: false),
        PaletteSwatch(hex: "#00FF00", name: "Xanh lá", defaultSaturation: 0.14, defaultBrightness: 0.97, isAchromatic: false),
        PaletteSwatch(hex: "#0000FF", name: "Xanh dương", defaultSaturation: 0.16, defaultBrightness: 0.98, isAchromatic: false),
        PaletteSwatch(hex: "#4B0082", name: "Chàm", defaultSaturation: 0.35, defaultBrightness: 0.22, isAchromatic: false),
        PaletteSwatch(hex: "#800080", name: "Tím", defaultSaturation: 0.18, defaultBrightness: 0.96, isAchromatic: false),
        PaletteSwatch(hex: "#FFC0CB", name: "Hồng", defaultSaturation: 0.16, defaultBrightness: 0.99, isAchromatic: false),
        PaletteSwatch(hex: "#8B4513", name: "Nâu", defaultSaturation: 0.22, defaultBrightness: 0.94, isAchromatic: false),
        PaletteSwatch(hex: "#000000", name: "Đen", defaultSaturation: 0.0, defaultBrightness: 0.0, isAchromatic: true),
        PaletteSwatch(hex: "#FFFFFF", name: "Trắng", defaultSaturation: 0.0, defaultBrightness: 1.0, isAchromatic: true),
        PaletteSwatch(hex: "#808080", name: "Xám", defaultSaturation: 0.0, defaultBrightness: 0.52, isAchromatic: true)
    ]

    static func swatch(for hex: String) -> PaletteSwatch? {
        let normalized = hex.uppercased()
        return swatches.first { $0.hex.uppercased() == normalized }
    }

    static func isAchromatic(_ hex: String) -> Bool {
        let rgb = HexColor.parse(hex)
        return abs(rgb.r - rgb.g) < 0.0005 && abs(rgb.g - rgb.b) < 0.0005
    }
}

struct HSBColor: Equatable, Codable, Sendable {
    var baseHex: String
    var saturation: Double
    var brightness: Double

    static let snowWhite = HSBColor(baseHex: "#FFFFFF", saturation: 0, brightness: 1)
    static let oledBlack = HSBColor(baseHex: "#000000", saturation: 0, brightness: 0)
    static let warmPaper = HSBColor(baseHex: "#8B4513", saturation: 0.09, brightness: 0.97)
    static let pastelSky = HSBColor(baseHex: "#0000FF", saturation: 0.10, brightness: 0.99)

    func resolvedRGB() -> (r: Double, g: Double, b: Double) {
        let bri = min(max(brightness, 0), 1)
        if Palette12.isAchromatic(baseHex) {
            return (bri, bri, bri)
        }
        let rgb = HexColor.parse(baseHex)
        let hsv = RGBHSB.rgbToHSV(r: rgb.r, g: rgb.g, b: rgb.b)
        let sat = min(max(saturation, 0), 1)
        return RGBHSB.hsvToRGB(h: hsv.h, s: sat, v: bri)
    }

    func elevatedSurfaceRGB() -> (r: Double, g: Double, b: Double) {
        let base = resolvedRGB()
        let lum = RelativeLuminance.value(r: base.r, g: base.g, b: base.b)
        if baseHex.uppercased() == "#FFFFFF" && brightness > 0.98 {
            // Default Ivory Pearl (#FAFCFE) paired with Snow White (#FFFFFF)
            return (0xFA / 255.0, 0xFC / 255.0, 0xFE / 255.0)
        }
        if lum > 0.5 {
            return (max(0, base.r - 0.03), max(0, base.g - 0.025), max(0, base.b - 0.015))
        } else {
            return (min(1, base.r + 0.07), min(1, base.g + 0.075), min(1, base.b + 0.085))
        }
    }
}

enum HexColor {
    static func parse(_ raw: String) -> (r: Double, g: Double, b: Double) {
        var hex = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count == 3 {
            hex = hex.map { "\($0)\($0)" }.joined()
        }
        guard hex.count == 6, let value = Int(hex, radix: 16) else {
            return (1, 1, 1)
        }
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        return (r, g, b)
    }

    static func format(r: Double, g: Double, b: Double) -> String {
        let ri = Int((min(max(r, 0), 1) * 255).rounded())
        let gi = Int((min(max(g, 0), 1) * 255).rounded())
        let bi = Int((min(max(b, 0), 1) * 255).rounded())
        return String(format: "%02X%02X%02X", ri, gi, bi)
    }
}

enum RGBHSB {
    static func rgbToHSV(r: Double, g: Double, b: Double) -> (h: Double, s: Double, v: Double) {
        let maxV = max(r, g, b)
        let minV = min(r, g, b)
        let delta = maxV - minV
        var h = 0.0
        if delta > 0.00001 {
            if maxV == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxV == g {
                h = ((b - r) / delta) + 2
            } else {
                h = ((r - g) / delta) + 4
            }
            h /= 6
            if h < 0 { h += 1 }
        }
        let s = maxV == 0 ? 0 : delta / maxV
        return (h, s, maxV)
    }

    static func hsvToRGB(h: Double, s: Double, v: Double) -> (r: Double, g: Double, b: Double) {
        let sat = min(max(s, 0), 1)
        let val = min(max(v, 0), 1)
        let hue = (h.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
        let i = Int(hue * 6)
        let f = hue * 6 - Double(i)
        let p = val * (1 - sat)
        let q = val * (1 - f * sat)
        let t = val * (1 - (1 - f) * sat)
        switch i % 6 {
        case 0: return (val, t, p)
        case 1: return (q, val, p)
        case 2: return (p, val, t)
        case 3: return (p, q, val)
        case 4: return (t, p, val)
        default: return (val, p, q)
        }
    }
}

enum RelativeLuminance {
    public static func value(r: Double, g: Double, b: Double) -> Double {
        func f(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }

    public static func ink(luminance L: Double) -> ContrastInk {
        L > 0.5 ? .dark : .light
    }

    static func ink(for color: HSBColor) -> ContrastInk {
        let rgb = color.resolvedRGB()
        return ink(luminance: value(r: rgb.r, g: rgb.g, b: rgb.b))
    }

    static func luminance(for color: HSBColor) -> Double {
        let rgb = color.resolvedRGB()
        return value(r: rgb.r, g: rgb.g, b: rgb.b)
    }
}
