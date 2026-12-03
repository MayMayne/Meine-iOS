import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import UIKit

/// Manages both bundled Vietnamese comic lettering fonts (`Meine/Fonts/`) and user-imported fonts
/// (`.ttf`, `.otf`, `.ttc`, `.zip` packs) via modern `CTFontManagerRegisterFontsForURL`,
/// measuring lowercase + uppercase Vietnamese diacritic coverage and all-caps behavior automatically.
enum CustomFontManager {
    static let vietnameseLowerProbe = "ăâđêôơưáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ"
    static let vietnameseUpperProbe = "ĂÂĐÊÔƠƯÁÀẢÃẠẤẦẨẪẬẮẰẲẴẶÉÈẺẼẸẾỀỂỄỆÍÌỈĨỊÓÒỎÕỌỐỒỔỖỘỚỜỞỠỢÚÙỦŨỤỨỪỬỮỰÝỲỶỸỴ"
    static let vietnameseProbe = vietnameseLowerProbe + vietnameseUpperProbe

    struct BundledComicFontSpec: Sendable {
        let fileName: String
        let displayName: String
        let role: MangaFontRole
        let packTag: String
    }

    static let bundledComicSpecs: [BundledComicFontSpec] = [
        // Dialogue (Thoại thường)
        BundledComicFontSpec(fileName: "ComicDialogue_PulpFiction.ttf", displayName: "Pulp Fiction Comic", role: .dialogue, packTag: "UEE"),
        BundledComicFontSpec(fileName: "ComicDialogue_MikeKunkel.ttf", displayName: "Mike Kunkel Comic", role: .dialogue, packTag: "UEE"),
        BundledComicFontSpec(fileName: "ComicDialogue_ArtistsAlley.ttf", displayName: "Artists Alley Comic", role: .dialogue, packTag: "UEE"),
        // Shout (Hét · Hành động)
        BundledComicFontSpec(fileName: "ComicShout_CartoonShout.ttf", displayName: "Cartoon Shout", role: .shout, packTag: "UEE"),
        BundledComicFontSpec(fileName: "ComicShout_Bangers.ttf", displayName: "Bangers Action", role: .shout, packTag: "UEE"),
        // Thought / Whisper (Suy nghĩ · Thì thầm)
        BundledComicFontSpec(fileName: "ComicThought_NeetsHand.ttf", displayName: "Neets Hand", role: .thought, packTag: "SJ"),
        BundledComicFontSpec(fileName: "ComicThought_CasinoHand.ttf", displayName: "Casino Hand", role: .thought, packTag: "SJ"),
        // Narration (Dẫn chuyện · Khung vuông)
        BundledComicFontSpec(fileName: "ComicNarration_Amsterdam.ttf", displayName: "Amsterdam Editorial", role: .narration, packTag: "UEE"),
        BundledComicFontSpec(fileName: "ComicNarration_Fleche.ttf", displayName: "Fleche Narrative", role: .narration, packTag: "UEE"),
        // Horror (Kinh dị · Đe doạ)
        BundledComicFontSpec(fileName: "ComicHorror_EvilDoings.ttf", displayName: "Evil Doings Italic", role: .horror, packTag: "UEE"),
        BundledComicFontSpec(fileName: "ComicHorror_TwistedSystem.ttf", displayName: "Twisted System", role: .horror, packTag: "UEE"),
        // Cute / Chibi (Chibi · Dễ thương)
        BundledComicFontSpec(fileName: "ComicCute_Bouncy.ttf", displayName: "SJ Bouncy", role: .cute, packTag: "SJ"),
        BundledComicFontSpec(fileName: "ComicCute_Redpaws.ttf", displayName: "SJ Redpaws", role: .cute, packTag: "SJ"),
        // System / Game (Hệ thống · Game)
        BundledComicFontSpec(fileName: "ComicSystem_DisposableDroid.ttf", displayName: "Disposable Droid", role: .system, packTag: "UEE"),
        BundledComicFontSpec(fileName: "ComicSystem_PressStart2P.ttf", displayName: "Press Start 2P", role: .system, packTag: "UEE"),
        // SFX (Hiệu ứng SFX)
        BundledComicFontSpec(fileName: "ComicSFX_BlamBlam.ttf", displayName: "BlamBlam SFX", role: .sfx, packTag: "UEE"),
        BundledComicFontSpec(fileName: "ComicSFX_KillCrazy.ttf", displayName: "KillCrazy SFX", role: .sfx, packTag: "UEE")
    ]

    private final class BundledFontCacheBox: @unchecked Sendable {
        let lock = NSLock()
        var loaded = false
        var records: [CustomFontRecord] = []
        var defaultByRole: [MangaFontRole: CustomFontRecord] = [:]
        var byPostScriptName: [String: CustomFontRecord] = [:]
    }

    private static let bundledCache = BundledFontCacheBox()

    static func fontsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine/Fonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Registers all bundled comic fonts (`Meine/Fonts/*.ttf`) via `CTFontManagerRegisterFontsForURL`
    /// and caches their real runtime PostScript names + Vietnamese glyph metrics.
    @discardableResult
    static func registerBundledComicFonts() -> [CustomFontRecord] {
        bundledCache.lock.lock()
        if bundledCache.loaded {
            let cached = bundledCache.records
            bundledCache.lock.unlock()
            return cached
        }
        bundledCache.lock.unlock()

        var discovered: [CustomFontRecord] = []
        var roleDefaults: [MangaFontRole: CustomFontRecord] = [:]
        var byPS: [String: CustomFontRecord] = [:]

        let bundle = Bundle.main
        for spec in bundledComicSpecs {
            let stem = (spec.fileName as NSString).deletingPathExtension
            let ext = (spec.fileName as NSString).pathExtension
            guard let url = bundle.url(forResource: stem, withExtension: ext)
                    ?? bundle.url(forResource: stem, withExtension: ext, subdirectory: "Fonts") else {
                continue
            }
            var regErr: Unmanaged<CFError>?
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &regErr)

            guard let inspected = inspectFontFile(at: url) else { continue }
            let rec = CustomFontRecord(
                displayName: spec.displayName,
                postScriptName: inspected.postScriptName,
                fileName: spec.fileName,
                vietnameseCoverage: inspected.vietnameseCoverage,
                supportsVietnamese: inspected.supportsVietnamese,
                isBundled: true,
                suggestedRole: spec.role,
                isAllCapsOnly: inspected.isAllCapsOnly,
                uppercaseCoverage: inspected.uppercaseCoverage,
                packTag: spec.packTag
            )
            discovered.append(rec)
            byPS[rec.postScriptName] = rec
            if roleDefaults[spec.role] == nil {
                roleDefaults[spec.role] = rec
            }
        }

        bundledCache.lock.lock()
        bundledCache.loaded = true
        bundledCache.records = discovered
        bundledCache.defaultByRole = roleDefaults
        bundledCache.byPostScriptName = byPS
        bundledCache.lock.unlock()
        return discovered
    }

    static func bundledComicFonts() -> [CustomFontRecord] {
        registerBundledComicFonts()
    }

    static func defaultBundledComicFont(for role: MangaFontRole) -> CustomFontRecord? {
        _ = registerBundledComicFonts()
        bundledCache.lock.lock()
        let hit = bundledCache.defaultByRole[role] ?? bundledCache.defaultByRole[.dialogue]
        bundledCache.lock.unlock()
        return hit
    }

    static func bundledRecord(postScriptName: String) -> CustomFontRecord? {
        _ = registerBundledComicFonts()
        bundledCache.lock.lock()
        let hit = bundledCache.byPostScriptName[postScriptName]
        bundledCache.lock.unlock()
        return hit
    }

    struct InspectedFontMeta: Sendable {
        var displayName: String
        var postScriptName: String
        var vietnameseCoverage: Double
        var uppercaseCoverage: Double
        var supportsVietnamese: Bool
        var isAllCapsOnly: Bool
    }

    static func inspectFontFile(at url: URL) -> InspectedFontMeta? {
        guard let descs = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let firstDesc = descs.first else {
            // Fallback via CGDataProvider/CGFont if descriptor extraction fails
            guard let data = try? Data(contentsOf: url),
                  let provider = CGDataProvider(data: data as CFData),
                  let cgFont = CGFont(provider) else { return nil }
            let psName = (cgFont.postScriptName as String?) ?? url.deletingPathExtension().lastPathComponent
            let display = (cgFont.fullName as String?) ?? psName
            let ctFont = CTFontCreateWithGraphicsFont(cgFont, 18, nil, nil)
            let m = probeVietnameseMetrics(for: ctFont)
            return InspectedFontMeta(
                displayName: display,
                postScriptName: psName,
                vietnameseCoverage: m.effectiveCoverage,
                uppercaseCoverage: m.upperCoverage,
                supportsVietnamese: m.effectiveCoverage >= 0.90,
                isAllCapsOnly: m.isAllCapsOnly
            )
        }

        let psName = (CTFontDescriptorCopyAttribute(firstDesc, kCTFontNameAttribute) as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let display = (CTFontDescriptorCopyAttribute(firstDesc, kCTFontDisplayNameAttribute) as? String)
            ?? psName
        let ctFont = CTFontCreateWithFontDescriptor(firstDesc, 18, nil)
        let m = probeVietnameseMetrics(for: ctFont)
        return InspectedFontMeta(
            displayName: display,
            postScriptName: psName,
            vietnameseCoverage: m.effectiveCoverage,
            uppercaseCoverage: m.upperCoverage,
            supportsVietnamese: m.effectiveCoverage >= 0.90,
            isAllCapsOnly: m.isAllCapsOnly
        )
    }

    static func importFont(from sourceURL: URL, hintedRole: MangaFontRole? = nil, packTag: String? = nil) throws -> CustomFontRecord {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: sourceURL)
        return try importFontData(data, originalFileName: sourceURL.lastPathComponent, hintedRole: hintedRole, packTag: packTag)
    }

    static func importFontData(
        _ data: Data,
        originalFileName: String,
        hintedRole: MangaFontRole? = nil,
        packTag: String? = nil
    ) throws -> CustomFontRecord {
        let ext = (originalFileName as NSString).pathExtension.lowercased()
        let safeExt = ["ttf", "otf", "ttc"].contains(ext) ? ext : "ttf"

        // Validate via temporary file + CTFontManagerCreateFontDescriptorsFromURL (zero deprecated CGFont API!)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-font-probe-\(UUID().uuidString).\(safeExt)")
        try data.write(to: tempURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let inspected = inspectFontFile(at: tempURL) else {
            throw MeineError.invalidSource
        }

        let hashPrefix = String(StableHash.sha256Hex(of: inspected.postScriptName).prefix(8))
        let stemRaw = ((originalFileName as NSString).deletingPathExtension)
            .replacingOccurrences(of: #"[^A-Za-z0-9._-]"#, with: "_", options: .regularExpression)
        let cleanStem = stemRaw.isEmpty ? "CustomFont" : String(stemRaw.prefix(48))
        let storedFileName = "\(hashPrefix)_\(cleanStem).\(safeExt)"
        let dest = fontsDirectory().appendingPathComponent(storedFileName)
        try data.write(to: dest, options: .atomic)

        var errorRef: Unmanaged<CFError>?
        _ = CTFontManagerRegisterFontsForURL(dest as CFURL, .process, &errorRef)

        let autoRole = hintedRole ?? inferRole(fromFileName: originalFileName, displayName: inspected.displayName)
        return CustomFontRecord(
            displayName: inspected.displayName,
            postScriptName: inspected.postScriptName,
            fileName: storedFileName,
            vietnameseCoverage: inspected.vietnameseCoverage,
            supportsVietnamese: inspected.supportsVietnamese,
            isBundled: false,
            suggestedRole: autoRole,
            isAllCapsOnly: inspected.isAllCapsOnly,
            uppercaseCoverage: inspected.uppercaseCoverage,
            packTag: packTag
        )
    }

    struct BatchFontImportResult: Sendable {
        var imported: [CustomFontRecord]
        var skippedCount: Int
    }

    /// Batch imports individual `.ttf`/`.otf`/`.ttc` files AND nested `.zip` comic font packs
    /// (using Meine's zip-slip-safe `ZIPStreamArchive`), tagging semantic comic roles automatically.
    static func importFonts(from urls: [URL]) -> BatchFontImportResult {
        var out: [CustomFontRecord] = []
        var seenPS = Set<String>()
        var skipped = 0

        for url in urls {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            let ext = url.pathExtension.lowercased()
            let isZip = ext == "zip" || isZIPMagic(at: url)
            if isZip {
                let packName = url.deletingPathExtension().lastPathComponent
                guard let entries = try? ZIPStreamArchive.indexEntries(at: url) else {
                    skipped += 1
                    continue
                }
                for entry in entries where !entry.isDirectory && !entry.isSystemJunk && !entry.isSymlink && !entry.isEncrypted {
                    let eExt = (entry.name as NSString).pathExtension.lowercased()
                    guard ["ttf", "otf", "ttc"].contains(eExt) else { continue }
                    guard let fontData = try? ZIPStreamArchive.readEntry(entry, from: url) else {
                        skipped += 1
                        continue
                    }
                    let role = inferRole(fromPath: entry.name)
                    if let rec = try? importFontData(
                        fontData,
                        originalFileName: (entry.name as NSString).lastPathComponent,
                        hintedRole: role,
                        packTag: packName
                    ) {
                        if seenPS.insert(rec.postScriptName).inserted {
                            out.append(rec)
                        }
                    } else {
                        skipped += 1
                    }
                }
            } else if ["ttf", "otf", "ttc"].contains(ext) {
                if let rec = try? importFont(from: url) {
                    if seenPS.insert(rec.postScriptName).inserted {
                        out.append(rec)
                    }
                } else {
                    skipped += 1
                }
            } else {
                skipped += 1
            }
        }
        return BatchFontImportResult(imported: out, skippedCount: skipped)
    }

    static func deleteCustomFont(_ record: CustomFontRecord) {
        guard !record.isBundled else { return }
        let url = fontsDirectory().appendingPathComponent(record.fileName)
        var err: Unmanaged<CFError>?
        _ = CTFontManagerUnregisterFontsForURL(url as CFURL, .process, &err)
        try? FileManager.default.removeItem(at: url)
    }

    static func registerAllSaved(_ records: [CustomFontRecord]) {
        _ = registerBundledComicFonts()
        let dir = fontsDirectory()
        for record in records where !record.isBundled {
            let url = dir.appendingPathComponent(record.fileName)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            var err: Unmanaged<CFError>?
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &err)
        }
    }

    static func vietnameseCoverage(for cgFont: CGFont) -> Double {
        let ctFont = CTFontCreateWithGraphicsFont(cgFont, 18, nil, nil)
        return probeVietnameseMetrics(for: ctFont).effectiveCoverage
    }

    static func inferRole(fromPath path: String) -> MangaFontRole? {
        inferRole(fromFileName: path, displayName: path)
    }

    static func inferRole(fromFileName fileName: String, displayName: String) -> MangaFontRole? {
        let lower = (fileName + " " + displayName).lowercased()
        if lower.contains("sfx") || lower.contains("blam") || lower.contains("boom") || lower.contains("crash") || lower.contains("killcrazy") {
            return .sfx
        }
        if lower.contains("shout") || lower.contains("banger") || lower.contains("scream") || lower.contains("impact") || lower.contains("action") {
            return .shout
        }
        if lower.contains("horror") || lower.contains("evil") || lower.contains("creepy") || lower.contains("twisted") || lower.contains("blood") || lower.contains("scary") {
            return .horror
        }
        if lower.contains("droid") || lower.contains("pixel") || lower.contains("start2p") || lower.contains("tech") || lower.contains("cyber") || lower.contains("mono") || lower.contains("system") {
            return .system
        }
        if lower.contains("bouncy") || lower.contains("cute") || lower.contains("chibi") || lower.contains("bubble") || lower.contains("candy") || lower.contains("cookie") || lower.contains("redpaws") || lower.contains("mango") {
            return .cute
        }
        if lower.contains("hand") || lower.contains("script") || lower.contains("whisper") || lower.contains("thought") || lower.contains("writes") || lower.contains("rên") {
            return .thought
        }
        if lower.contains("narrat") || lower.contains("amsterdam") || lower.contains("fleche") || lower.contains("editorial") || lower.contains("serif") {
            return .narration
        }
        if lower.contains("pulp") || lower.contains("comic") || lower.contains("anime") || lower.contains("kunkel") || lower.contains("alley") || lower.contains("dialogue") {
            return .dialogue
        }
        return nil
    }

    private static func isZIPMagic(at url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        let head = (try? fh.read(upToCount: 4)) ?? Data()
        return head.count == 4 && head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04
    }

    private struct VietnameseProbeMetrics {
        let lowerCoverage: Double
        let upperCoverage: Double
        let effectiveCoverage: Double
        let isAllCapsOnly: Bool
    }

    private static func probeVietnameseMetrics(for ctFont: CTFont) -> VietnameseProbeMetrics {
        func measure(_ s: String) -> Double {
            let utf16 = Array(s.utf16)
            guard !utf16.isEmpty else { return 1.0 }
            var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
            _ = CTFontGetGlyphsForCharacters(ctFont, utf16, &glyphs, utf16.count)
            let supported = glyphs.filter { $0 != 0 }.count
            return Double(supported) / Double(utf16.count)
        }
        let lowerCov = measure(vietnameseLowerProbe)
        let upperCov = measure(vietnameseUpperProbe)

        // Check if 'a' and 'A' map to the same glyph ID (classic all-caps comic lettering font)
        var pairChars: [UniChar] = [0x0061, 0x0041]
        var pairGlyphs: [CGGlyph] = [0, 0]
        _ = CTFontGetGlyphsForCharacters(ctFont, &pairChars, &pairGlyphs, 2)
        let sameCaseGlyph = pairGlyphs[0] != 0 && pairGlyphs[0] == pairGlyphs[1]
        let isAllCaps = sameCaseGlyph || (upperCov >= 0.88 && lowerCov < 0.45)
        let effective = isAllCaps ? upperCov : max(lowerCov, (lowerCov + upperCov) * 0.5)
        return VietnameseProbeMetrics(
            lowerCoverage: lowerCov,
            upperCoverage: upperCov,
            effectiveCoverage: effective,
            isAllCapsOnly: isAllCaps
        )
    }

    /// Resolves font scaled dynamically with user Dynamic Type preference (`UIFontMetrics` / `relativeTo: .body`).
    static func resolvedFont(choice: String, size: Double, fallbackDesign: Font.Design = .serif) -> Font {
        let clamped = max(11, size)
        let scaledSystem = UIFontMetrics(forTextStyle: .body).scaledValue(for: clamped)
        switch choice {
        case "":
            return .system(size: scaledSystem, weight: .regular, design: fallbackDesign)
        case "system-serif":
            return .system(size: scaledSystem, weight: .regular, design: .serif)
        case "system-sans":
            return .system(size: scaledSystem, weight: .regular, design: .default)
        case "system-rounded":
            return .system(size: scaledSystem, weight: .regular, design: .rounded)
        case "Georgia":
            return .custom("Georgia", size: clamped, relativeTo: .body)
        case "Palatino":
            return .custom("Palatino", size: clamped, relativeTo: .body)
        case "IowanOldStyle-Roman":
            return .custom("IowanOldStyle-Roman", size: clamped, relativeTo: .body)
        default:
            return .custom(choice, size: clamped, relativeTo: .body)
        }
    }

    /// Fixed-size SwiftUI font for manga speech bubbles (exact pixel match with `comicUIFont`, no Dynamic Type jump).
    static func fixedComicFont(
        postScriptName: String?,
        size: CGFloat,
        emphasis: MangaTextEmphasis = .normal,
        role: MangaFontRole = .dialogue
    ) -> Font {
        let clamped = max(7.5, min(size, 52.0))
        if let ps = postScriptName, !ps.isEmpty, UIFont(name: ps, size: clamped) != nil {
            var f = Font.custom(ps, fixedSize: clamped)
            if emphasis == .italic { f = f.italic() }
            if emphasis == .bold || emphasis == .boldUppercase { f = f.weight(.bold) }
            return f
        }
        let design: Font.Design = {
            switch role {
            case .system: return .monospaced
            case .narration, .horror: return .serif
            case .cute, .dialogue, .thought: return .rounded
            case .shout, .sfx: return .default
            }
        }()
        let weight: Font.Weight = (emphasis == .bold || emphasis == .boldUppercase || role == .shout || role == .sfx) ? .heavy : .semibold
        let base = Font.system(size: clamped, weight: weight, design: design)
        return emphasis == .italic ? base.italic() : base
    }

    /// Exact `UIFont` counterpart used by CoreText binary-search speech bubble typesetting.
    static func comicUIFont(
        postScriptName: String?,
        size: CGFloat,
        emphasis: MangaTextEmphasis = .normal,
        role: MangaFontRole = .dialogue
    ) -> UIFont {
        let clamped = max(7.5, min(size, 52.0))
        if let ps = postScriptName, !ps.isEmpty, let custom = UIFont(name: ps, size: clamped) {
            if emphasis == .italic, let desc = custom.fontDescriptor.withSymbolicTraits(custom.fontDescriptor.symbolicTraits.union(.traitItalic)) {
                return UIFont(descriptor: desc, size: clamped)
            }
            return custom
        }
        let weight: UIFont.Weight = (emphasis == .bold || emphasis == .boldUppercase || role == .shout || role == .sfx) ? .heavy : .semibold
        var base = UIFont.systemFont(ofSize: clamped, weight: weight)
        let design: UIFontDescriptor.SystemDesign = {
            switch role {
            case .system: return .monospaced
            case .narration, .horror: return .serif
            case .cute, .dialogue, .thought: return .rounded
            case .shout, .sfx: return .default
            }
        }()
        if let d = base.fontDescriptor.withDesign(design) {
            base = UIFont(descriptor: d, size: clamped)
        }
        if emphasis == .italic, let d = base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            base = UIFont(descriptor: d, size: clamped)
        }
        return base
    }
}
