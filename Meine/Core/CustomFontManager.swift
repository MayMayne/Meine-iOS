import CoreGraphics
import CoreText
import Foundation
import SwiftUI

/// Manages user-imported custom fonts (.ttf / .otf) via CoreText,
/// verifying Vietnamese diacritics glyph coverage automatically.
enum CustomFontManager {
    /// Core Vietnamese diacritic sample characters spanning all vowel/tone combinations.
    static let vietnameseProbe = "ăâđêôơưĂÂĐÊÔƠƯáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ"

    static func fontsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine/Fonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func importFont(from sourceURL: URL) throws -> CustomFontRecord {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: sourceURL)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgFont = CGFont(provider) else {
            throw MeineError.invalidSource
        }

        let psName = (cgFont.postScriptName as String?) ?? sourceURL.deletingPathExtension().lastPathComponent
        let displayName = (cgFont.fullName as String?) ?? psName
        let fileName = sourceURL.lastPathComponent
        let dest = fontsDirectory().appendingPathComponent(fileName)
        try data.write(to: dest, options: .atomic)

        var errorRef: Unmanaged<CFError>?
        CTFontManagerRegisterGraphicsFont(cgFont, &errorRef)

        let coverage = vietnameseCoverage(for: cgFont)
        return CustomFontRecord(
            displayName: displayName,
            postScriptName: psName,
            fileName: fileName,
            vietnameseCoverage: coverage,
            supportsVietnamese: coverage >= 0.92
        )
    }

    static func registerAllSaved(_ records: [CustomFontRecord]) {
        let dir = fontsDirectory()
        for record in records {
            let url = dir.appendingPathComponent(record.fileName)
            guard let data = try? Data(contentsOf: url),
                  let provider = CGDataProvider(data: data as CFData),
                  let cgFont = CGFont(provider) else { continue }
            var err: Unmanaged<CFError>?
            CTFontManagerRegisterGraphicsFont(cgFont, &err)
        }
    }

    static func vietnameseCoverage(for cgFont: CGFont) -> Double {
        let ctFont = CTFontCreateWithGraphicsFont(cgFont, 18, nil, nil)
        let utf16 = Array(vietnameseProbe.utf16)
        guard !utf16.isEmpty else { return 1.0 }
        var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
        _ = CTFontGetGlyphsForCharacters(ctFont, utf16, &glyphs, utf16.count)
        let supported = glyphs.filter { $0 != 0 }.count
        return Double(supported) / Double(utf16.count)
    }

    static func resolvedFont(choice: String, size: Double, fallbackDesign: Font.Design = .serif) -> Font {
        switch choice {
        case "", "system-serif":
            return .system(size: size, weight: .regular, design: .serif)
        case "system-sans":
            return .system(size: size, weight: .regular, design: .default)
        case "system-rounded":
            return .system(size: size, weight: .regular, design: .rounded)
        case "Georgia":
            return .custom("Georgia", size: size)
        case "Palatino":
            return .custom("Palatino", size: size)
        case "IowanOldStyle-Roman":
            return .custom("IowanOldStyle-Roman", size: size)
        default:
            return .custom(choice, size: size)
        }
    }
}
