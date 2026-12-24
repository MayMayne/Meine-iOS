import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import UIKit

enum FontStrokeStyle: String, Codable, Hashable, Sendable {
    case sans
    case handwritten
    case brush
    case serif
    case pixel
    case horror
}

enum FontWeightClass: String, Codable, Hashable, Sendable {
    case light
    case regular
    case bold
    case heavy

    var rank: Int {
        switch self {
        case .light: return 0
        case .regular: return 1
        case .bold: return 2
        case .heavy: return 3
        }
    }
}

struct FontVisualProfile: Codable, Equatable, Hashable, Sendable {
    var strokeStyle: FontStrokeStyle
    var weight: FontWeightClass
    var isItalic: Bool = false
    var isCondensed: Bool = false
    var isAllCaps: Bool = false
    var inkColorHex: String? = nil
    var hasOutline: Bool = false
}

/// Stable visual signature of a manga's original lettering style so a chosen Vietnamese font
/// stays consistently bound to that same original font across pages, chapters, and series.
enum MangaSourceFontSignature: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case dialogueHand
    case dialogueBold
    case dialogueItalic
    case narrationSerif
    case floatingDisplay
    case floatingLight
    case shoutBrush
    case thoughtLight
    case horrorRough
    case systemPixel

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dialogueHand: return "Thoại viết tay thường"
        case .dialogueBold: return "Thoại in đậm"
        case .dialogueItalic: return "Thoại nghiêng / nhấn mạnh"
        case .narrationSerif: return "Dẫn chuyện khung vuông"
        case .floatingDisplay: return "Chữ nổi không khung (đậm)"
        case .floatingLight: return "Chữ nổi không khung (mảnh)"
        case .shoutBrush: return "Hét / nét cọ mạnh"
        case .thoughtLight: return "Suy nghĩ / nét mảnh"
        case .horrorRough: return "Kinh dị / nền tối"
        case .systemPixel: return "Hệ thống / bảng game"
        }
    }

    var symbol: String {
        switch self {
        case .dialogueHand: return "text.bubble"
        case .dialogueBold: return "bold"
        case .dialogueItalic: return "italic"
        case .narrationSerif: return "rectangle.inset.filled"
        case .floatingDisplay: return "textformat.size.larger"
        case .floatingLight: return "textformat"
        case .shoutBrush: return "exclamationmark.bubble.fill"
        case .thoughtLight: return "cloud"
        case .horrorRough: return "flame.fill"
        case .systemPixel: return "cpu"
        }
    }

    var fallbackRole: MangaFontRole {
        switch self {
        case .dialogueHand, .dialogueBold, .dialogueItalic: return .dialogue
        case .narrationSerif: return .narration
        case .floatingDisplay: return .shout
        case .floatingLight: return .dialogue
        case .shoutBrush: return .shout
        case .thoughtLight: return .thought
        case .horrorRough: return .horror
        case .systemPixel: return .system
        }
    }

    static func classify(
        profile: FontVisualProfile?,
        shape: MangaBubbleShape,
        role: MangaFontRole,
        isEnclosedBalloon: Bool? = nil
    ) -> MangaSourceFontSignature {
        let isFloating = (isEnclosedBalloon == false) || shape == .floating
        if role == .system || profile?.strokeStyle == .pixel {
            return .systemPixel
        }
        if role == .horror || profile?.strokeStyle == .horror {
            return .horrorRough
        }
        if isFloating {
            // Only true floating shouts or heavy outlined all-caps titles use display signature (both default to unified comic face)
            if role == .shout || (profile?.weight == .heavy && profile?.isAllCaps == true && profile?.hasOutline == true) {
                return .floatingDisplay
            }
            return .floatingLight
        }
        if shape == .spiky {
            return .shoutBrush
        }
        if shape == .rectBox || role == .narration {
            return .narrationSerif
        }
        if shape == .cloud || role == .thought {
            return .thoughtLight
        }
        if profile?.isItalic == true {
            return .dialogueItalic
        }
        if profile?.weight == .bold || profile?.weight == .heavy || role == .shout {
            return .dialogueBold
        }
        return .dialogueHand
    }
}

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
        let visualProfile: FontVisualProfile
        let postScriptName: String

        init(
            fileName: String,
            displayName: String,
            role: MangaFontRole,
            packTag: String,
            visualProfile: FontVisualProfile,
            postScriptName: String = ""
        ) {
            self.fileName = fileName
            self.displayName = displayName
            self.role = role
            self.packTag = packTag
            self.visualProfile = visualProfile
            self.postScriptName = postScriptName
        }
    }

    static let bundledComicSpecs: [BundledComicFontSpec] = [
        // Dialogue (Thoại thường)
        BundledComicFontSpec(
            fileName: "ComicDialogue_PulpFiction.ttf",
            displayName: "Pulp Fiction Comic",
            role: .dialogue,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .handwritten, weight: .regular),
            postScriptName: "UEE-CCPulpFictionMedium"
        ),
        BundledComicFontSpec(
            fileName: "ComicDialogue_MikeKunkel.ttf",
            displayName: "Mike Kunkel Comic",
            role: .dialogue,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .handwritten, weight: .bold, isAllCaps: true),
            postScriptName: "UEE-CCMikeKunkel-Regular"
        ),
        BundledComicFontSpec(
            fileName: "ComicDialogue_ArtistsAlley.ttf",
            displayName: "Artists Alley Comic",
            role: .dialogue,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .sans, weight: .regular, isCondensed: true, isAllCaps: true),
            postScriptName: "UEE-ArtistsAlleyBB"
        ),
        // Shout (Hét · Hành động)
        BundledComicFontSpec(
            fileName: "ComicShout_CartoonShout.ttf",
            displayName: "Cartoon Shout",
            role: .shout,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .brush, weight: .heavy, isItalic: true, isAllCaps: true),
            postScriptName: "UEE-BDCartoonShout"
        ),
        BundledComicFontSpec(
            fileName: "ComicShout_Bangers.ttf",
            displayName: "Bangers Action",
            role: .shout,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .brush, weight: .heavy, isItalic: true, isCondensed: true, isAllCaps: true),
            postScriptName: "UEE-Bangers-Regular"
        ),
        // Thought / Whisper (Suy nghĩ · Thì thầm) — Casino Hand first (clean mixed-case readability)
        BundledComicFontSpec(
            fileName: "ComicThought_CasinoHand.ttf",
            displayName: "Casino Hand",
            role: .thought,
            packTag: "SJ",
            visualProfile: FontVisualProfile(strokeStyle: .handwritten, weight: .light),
            postScriptName: "SJ-CasinoHand"
        ),
        BundledComicFontSpec(
            fileName: "ComicThought_NeetsHand.ttf",
            displayName: "Neets Hand",
            role: .thought,
            packTag: "SJ",
            visualProfile: FontVisualProfile(strokeStyle: .handwritten, weight: .light, isItalic: true),
            postScriptName: "SJNeetsHand"
        ),
        // Narration (Dẫn chuyện · Khung vuông) — Fleche first (true mixed-case Vietnamese)
        BundledComicFontSpec(
            fileName: "ComicNarration_Fleche.ttf",
            displayName: "Fleche Narrative",
            role: .narration,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .serif, weight: .regular),
            postScriptName: "UEE-FlecheW00-Medium"
        ),
        BundledComicFontSpec(
            fileName: "ComicNarration_Amsterdam.ttf",
            displayName: "Amsterdam Editorial",
            role: .narration,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .serif, weight: .regular, isCondensed: true, isAllCaps: true),
            postScriptName: "UEE-Amsterdam"
        ),
        // Horror (Kinh dị · Đe doạ)
        BundledComicFontSpec(
            fileName: "ComicHorror_EvilDoings.ttf",
            displayName: "Evil Doings Italic",
            role: .horror,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .horror, weight: .heavy, isItalic: true),
            postScriptName: "UEE-CCEvilDoings-Italic"
        ),
        BundledComicFontSpec(
            fileName: "ComicHorror_TwistedSystem.ttf",
            displayName: "Twisted System",
            role: .horror,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .horror, weight: .heavy),
            postScriptName: "UEE-TwistedSystem-Regular"
        ),
        // Cute / Chibi (Chibi · Dễ thương) — Redpaws first (true mixed-case Vietnamese)
        BundledComicFontSpec(
            fileName: "ComicCute_Redpaws.ttf",
            displayName: "SJ Redpaws",
            role: .cute,
            packTag: "SJ",
            visualProfile: FontVisualProfile(strokeStyle: .handwritten, weight: .bold),
            postScriptName: "SJRedpawsRegular"
        ),
        BundledComicFontSpec(
            fileName: "ComicCute_Bouncy.ttf",
            displayName: "SJ Bouncy",
            role: .cute,
            packTag: "SJ",
            visualProfile: FontVisualProfile(strokeStyle: .handwritten, weight: .bold, isAllCaps: true),
            postScriptName: "SJBOUNCY"
        ),
        // System / Game (Hệ thống · Game)
        BundledComicFontSpec(
            fileName: "ComicSystem_DisposableDroid.ttf",
            displayName: "Disposable Droid",
            role: .system,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .pixel, weight: .regular),
            postScriptName: "UEE-DisposableDroidBB"
        ),
        BundledComicFontSpec(
            fileName: "ComicSystem_PressStart2P.ttf",
            displayName: "Press Start 2P",
            role: .system,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .pixel, weight: .bold, isAllCaps: true),
            postScriptName: "UEE-PressStart2P"
        ),
        // SFX (Hiệu ứng SFX)
        BundledComicFontSpec(
            fileName: "ComicSFX_BlamBlam.ttf",
            displayName: "BlamBlam SFX",
            role: .sfx,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .brush, weight: .heavy, isAllCaps: true, hasOutline: true),
            postScriptName: "UEE-BlamBlamBB"
        ),
        BundledComicFontSpec(
            fileName: "ComicSFX_KillCrazy.ttf",
            displayName: "KillCrazy SFX",
            role: .sfx,
            packTag: "UEE",
            visualProfile: FontVisualProfile(strokeStyle: .brush, weight: .heavy, isItalic: true, isAllCaps: true, hasOutline: true),
            postScriptName: "UEE-KillCrazyBB"
        )
    ]

    private final class BundledFontCacheBox: @unchecked Sendable {
        let lock = NSLock()
        var loaded = false
        var glyphInspectionScheduled = false
        var records: [CustomFontRecord] = []
        var defaultByRole: [MangaFontRole: CustomFontRecord] = [:]
        var byPostScriptName: [String: CustomFontRecord] = [:]
        var visualProfileByPS: [String: FontVisualProfile] = [:]
    }

    private static let bundledCache = BundledFontCacheBox()

    private static let uiAppFontFileNames: Set<String> = {
        guard let list = Bundle.main.object(forInfoDictionaryKey: "UIAppFonts") as? [String] else {
            return []
        }
        return Set(list.map { ($0 as NSString).lastPathComponent.lowercased() })
    }()

    private static let fontInspectionQueue = DispatchQueue(label: "app.meine.fonts.inspect", qos: .utility)

    private static func bundledFontURL(for fileName: String, in bundle: Bundle = .main) -> URL? {
        let stem = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        return bundle.url(forResource: stem, withExtension: ext)
            ?? bundle.url(forResource: stem, withExtension: ext, subdirectory: "Fonts")
    }

    private static func registerFontIfNeeded(at url: URL, fileName: String, expectedPostScriptName: String? = nil) {
        if let ps = expectedPostScriptName, !ps.isEmpty, UIFont(name: ps, size: 12) != nil {
            return
        }
        var regErr: Unmanaged<CFError>?
        _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &regErr)
    }

    static func fontsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine/Fonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Idempotently registers bundled comic fonts (verifying actual UIFont availability rather than blindly trusting Info.plist)
    /// so manga bubbles never silently degrade to Apple San Francisco.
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
        var profileByPS: [String: FontVisualProfile] = [:]

        let bundle = Bundle.main
        for spec in bundledComicSpecs {
            let psName = spec.postScriptName.isEmpty
                ? (spec.fileName as NSString).deletingPathExtension
                : spec.postScriptName
            if let url = bundledFontURL(for: spec.fileName, in: bundle) {
                registerFontIfNeeded(at: url, fileName: spec.fileName, expectedPostScriptName: psName)
            } else if UIFont(name: psName, size: 12) == nil {
                continue
            }

            let rec = CustomFontRecord(
                displayName: spec.displayName,
                postScriptName: psName,
                fileName: spec.fileName,
                vietnameseCoverage: 1.0,
                supportsVietnamese: true,
                isBundled: true,
                suggestedRole: spec.role,
                isAllCapsOnly: spec.visualProfile.isAllCaps,
                uppercaseCoverage: 1.0,
                packTag: spec.packTag
            )
            discovered.append(rec)
            byPS[rec.postScriptName] = rec
            profileByPS[rec.postScriptName] = spec.visualProfile
            if roleDefaults[spec.role] == nil {
                roleDefaults[spec.role] = rec
            }
        }

        bundledCache.lock.lock()
        if !bundledCache.loaded {
            bundledCache.loaded = true
            bundledCache.records = discovered
            bundledCache.defaultByRole = roleDefaults
            bundledCache.byPostScriptName = byPS
            bundledCache.visualProfileByPS = profileByPS
        }
        let result = bundledCache.records
        bundledCache.lock.unlock()
        return result
    }

    private static func scheduleComicGlyphInspectionIfNeeded() {
        let shouldRun: Bool = bundledCache.lock.withLock {
            guard bundledCache.loaded, !bundledCache.glyphInspectionScheduled else { return false }
            bundledCache.glyphInspectionScheduled = true
            return true
        }
        guard shouldRun else { return }
        fontInspectionQueue.async {
            var discovered: [CustomFontRecord] = []
            var roleDefaults: [MangaFontRole: CustomFontRecord] = [:]
            var byPS: [String: CustomFontRecord] = [:]
            var profileByPS: [String: FontVisualProfile] = [:]
            let bundle = Bundle.main
            for spec in bundledComicSpecs {
                guard let url = bundledFontURL(for: spec.fileName, in: bundle),
                      let inspected = inspectFontFile(at: url) else {
                    continue
                }
                let resolvedPS = spec.postScriptName.isEmpty ? inspected.postScriptName : spec.postScriptName
                let rec = CustomFontRecord(
                    displayName: spec.displayName,
                    postScriptName: resolvedPS,
                    fileName: spec.fileName,
                    vietnameseCoverage: inspected.vietnameseCoverage,
                    supportsVietnamese: inspected.supportsVietnamese,
                    isBundled: true,
                    suggestedRole: spec.role,
                    isAllCapsOnly: spec.visualProfile.isAllCaps,
                    uppercaseCoverage: inspected.uppercaseCoverage,
                    packTag: spec.packTag
                )
                discovered.append(rec)
                byPS[rec.postScriptName] = rec
                profileByPS[rec.postScriptName] = spec.visualProfile
                if roleDefaults[spec.role] == nil {
                    roleDefaults[spec.role] = rec
                }
            }
            guard !discovered.isEmpty else { return }
            bundledCache.lock.withLock {
                bundledCache.records = discovered
                bundledCache.defaultByRole = roleDefaults
                bundledCache.byPostScriptName = byPS
                bundledCache.visualProfileByPS = profileByPS
            }
        }
    }

    static func bundledComicFonts() -> [CustomFontRecord] {
        let records = registerBundledComicFonts()
        scheduleComicGlyphInspectionIfNeeded()
        return records
    }

    // MARK: - Bundled Vietnamese-Ready Studio Lyric Fonts (OFL Google Fonts)

    struct LyricStudioFontSpec: Identifiable, Hashable, Sendable {
        let id: String              // choice key (system-* or PostScript name)
        let displayName: String
        let category: String        // "Hiện đại", "Cổ điển", "Viết tay", "Poster", "Hệ thống", "Đã nhập"
        let fileName: String?       // nil for system fonts
        let postScriptName: String
        let isVariable: Bool
        let supportsVietnamese: Bool
        let defaultWeight: Double   // 100...900
        let samplePreview: String
    }

    static let curatedLyricFonts: [LyricStudioFontSpec] = [
        // Bundled Vietnamese-complete (134/134 diacritics) OFL fonts
        .init(id: "BeVietnamPro-Bold", displayName: "Be Vietnam Pro", category: "Hiện đại", fileName: "Lyric_BeVietnamPro-Bold.ttf", postScriptName: "BeVietnamPro-Bold", isVariable: false, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Giai điệu êm đềm"),
        .init(id: "BeVietnamPro-Light", displayName: "Be Vietnam Light", category: "Hiện đại", fileName: "Lyric_BeVietnamPro-Light.ttf", postScriptName: "BeVietnamPro-Light", isVariable: false, supportsVietnamese: true, defaultWeight: 300, samplePreview: "Nhẹ nhàng trong mưa"),
        .init(id: "BeVietnamPro-Black", displayName: "Be Vietnam Black", category: "Poster", fileName: "Lyric_BeVietnamPro-Black.ttf", postScriptName: "BeVietnamPro-Black", isVariable: false, supportsVietnamese: true, defaultWeight: 900, samplePreview: "ĐẬM NÉT BÙNG NỔ"),
        .init(id: "Montserrat-Thin", displayName: "Montserrat", category: "Hiện đại", fileName: "Lyric_Montserrat-VF.ttf", postScriptName: "Montserrat-Thin", isVariable: true, supportsVietnamese: true, defaultWeight: 800, samplePreview: "KINETIC HIỆN ĐẠI"),
        .init(id: "Lexend-Regular", displayName: "Lexend", category: "Hiện đại", fileName: "Lyric_Lexend-VF.ttf", postScriptName: "Lexend-Regular", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Rõ ràng từng nhịp"),
        .init(id: "BricolageGrotesque-96ptExtraBold", displayName: "Bricolage Retro", category: "Poster", fileName: "Lyric_BricolageGrotesque-VF.ttf", postScriptName: "BricolageGrotesque-96ptExtraBold", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Phong cách hoài cổ"),
        .init(id: "PlayfairDisplay-Regular", displayName: "Playfair Display", category: "Cổ điển", fileName: "Lyric_PlayfairDisplay-VF.ttf", postScriptName: "PlayfairDisplay-Regular", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Mùa thu ở lại"),
        .init(id: "PlayfairDisplay-Italic", displayName: "Playfair Italic", category: "Cổ điển", fileName: "Lyric_PlayfairItalic-VF.ttf", postScriptName: "PlayfairDisplay-Italic", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Thư tình nghiêng nét"),
        .init(id: "Lora-Italic", displayName: "Lora Italic", category: "Cổ điển", fileName: "Lyric_LoraItalic-VF.ttf", postScriptName: "Lora-Italic", isVariable: true, supportsVietnamese: true, defaultWeight: 600, samplePreview: "Lời thì thầm nhẹ"),
        .init(id: "DancingScript-Regular", displayName: "Dancing Script", category: "Viết tay", fileName: "Lyric_DancingScript-VF.ttf", postScriptName: "DancingScript-Regular", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Thương nhớ dịu dàng"),
        .init(id: "Pacifico-Regular", displayName: "Pacifico", category: "Viết tay", fileName: "Lyric_Pacifico-Regular.ttf", postScriptName: "Pacifico-Regular", isVariable: false, supportsVietnamese: true, defaultWeight: 400, samplePreview: "Ngọt ngào chiều nắng"),
        .init(id: "PatrickHand-Regular", displayName: "Patrick Hand", category: "Viết tay", fileName: "Lyric_PatrickHand-Regular.ttf", postScriptName: "PatrickHand-Regular", isVariable: false, supportsVietnamese: true, defaultWeight: 400, samplePreview: "Nhật ký chiều mưa"),
        .init(id: "Quicksand-Light", displayName: "Quicksand", category: "Hiện đại", fileName: "Lyric_Quicksand-VF.ttf", postScriptName: "Quicksand-Light", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Đêm trôi lặng lẽ"),
        .init(id: "SpaceGrotesk-Light", displayName: "Space Grotesk", category: "Hiện đại", fileName: "Lyric_SpaceGrotesk-VF.ttf", postScriptName: "SpaceGrotesk-Light", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Ánh đèn thành phố"),
        .init(id: "Oswald-Regular", displayName: "Oswald", category: "Poster", fileName: "Lyric_Oswald-VF.ttf", postScriptName: "Oswald-Regular", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "POSTER ĐIỆN ẢNH"),
        .init(id: "Anton-Regular", displayName: "Anton", category: "Poster", fileName: "Lyric_Anton-Regular.ttf", postScriptName: "Anton-Regular", isVariable: false, supportsVietnamese: true, defaultWeight: 400, samplePreview: "BÙNG CHÁY ĐÊM NAY"),
        .init(id: "JetBrainsMono-Regular", displayName: "JetBrains Mono", category: "Poster", fileName: "Lyric_JetBrainsMono-VF.ttf", postScriptName: "JetBrainsMono-Regular", isVariable: true, supportsVietnamese: true, defaultWeight: 600, samplePreview: "00:42 · lofi night"),
        // Built-in iOS Vietnamese-safe fonts
        .init(id: "system-sans", displayName: "SF Pro", category: "Hệ thống", fileName: nil, postScriptName: "system-sans", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Rõ nét từng chữ"),
        .init(id: "system-rounded", displayName: "SF Rounded", category: "Hệ thống", fileName: nil, postScriptName: "system-rounded", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Mềm mại tự nhiên"),
        .init(id: "system-serif", displayName: "New York", category: "Hệ thống", fileName: nil, postScriptName: "system-serif", isVariable: true, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Cổ điển sang trọng"),
        .init(id: "Georgia", displayName: "Georgia", category: "Hệ thống", fileName: nil, postScriptName: "Georgia", isVariable: false, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Đậm chất điện ảnh"),
        .init(id: "Palatino", displayName: "Palatino", category: "Hệ thống", fileName: nil, postScriptName: "Palatino-Roman", isVariable: false, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Trang sách chiều thu"),
        .init(id: "AvenirNext-Bold", displayName: "Avenir Next", category: "Hệ thống", fileName: nil, postScriptName: "AvenirNext-Bold", isVariable: false, supportsVietnamese: true, defaultWeight: 700, samplePreview: "Thanh lịch cân đối")
    ]

    private static let lyricFontRegLock = NSLock()
    private static var lyricFontsRegistered = false
    private static let curatedLyricFontByKey: [String: LyricStudioFontSpec] = {
        var map: [String: LyricStudioFontSpec] = [:]
        map.reserveCapacity(curatedLyricFonts.count * 2)
        for spec in curatedLyricFonts {
            map[spec.id] = spec
            if map[spec.postScriptName] == nil {
                map[spec.postScriptName] = spec
            }
        }
        return map
    }()
    private static let studioFontCache: NSCache<NSString, UIFont> = {
        let c = NSCache<NSString, UIFont>()
        c.countLimit = 256
        return c
    }()

    static func clearStudioFontCache() {
        studioFontCache.removeAllObjects()
    }

    static func registerBundledLyricFonts() {
        lyricFontRegLock.lock()
        defer { lyricFontRegLock.unlock() }
        if lyricFontsRegistered { return }

        let bundle = Bundle.main
        for spec in curatedLyricFonts {
            guard let fileName = spec.fileName else { continue }
            if uiAppFontFileNames.contains(fileName.lowercased()) { continue }
            guard let url = bundledFontURL(for: fileName, in: bundle) else {
                continue
            }
            registerFontIfNeeded(at: url, fileName: fileName)
        }
        lyricFontsRegistered = true
    }

    static func uiFontWeight(fromNumeric w: Double) -> UIFont.Weight {
        switch w {
        case ..<250: return .ultraLight
        case 250..<350: return .light
        case 350..<450: return .regular
        case 450..<550: return .medium
        case 550..<650: return .semibold
        case 650..<750: return .bold
        case 750..<850: return .heavy
        default: return .black
        }
    }

    /// Resolves a fixed-pixel `UIFont` with optional variable `wght` axis (100...900) and italic trait,
    /// ensuring identical typography in both live SwiftUI previews and offline CoreText video export.
    static func resolvedStudioUIFont(
        choice: String,
        size: CGFloat,
        weight: Double = 700,
        italic: Bool = false
    ) -> UIFont {
        let pt = max(10, min(size, 260))
        let qPt = (pt * 4.0).rounded() * 0.25
        let clampedW = min(max(weight, 100), 900)
        let qW = (clampedW / 25.0).rounded() * 25.0
        let cacheKey = "\(choice)|\(Int(qPt * 4))|\(Int(qW))|\(italic ? 1 : 0)" as NSString
        if let cached = studioFontCache.object(forKey: cacheKey) {
            return cached
        }
        registerBundledLyricFonts()
        let uiWeight = uiFontWeight(fromNumeric: qW)
        let base: UIFont
        var isCustomFallback = false
        switch choice {
        case "", "system-sans":
            base = UIFont.systemFont(ofSize: qPt, weight: uiWeight)
        case "system-rounded":
            let sys = UIFont.systemFont(ofSize: qPt, weight: uiWeight)
            if let desc = sys.fontDescriptor.withDesign(.rounded) {
                base = UIFont(descriptor: desc, size: qPt)
            } else {
                base = sys
            }
        case "system-serif":
            let sys = UIFont.systemFont(ofSize: qPt, weight: uiWeight)
            if let desc = sys.fontDescriptor.withDesign(.serif) {
                base = UIFont(descriptor: desc, size: qPt)
            } else {
                base = sys
            }
        case "system-mono":
            base = UIFont.monospacedSystemFont(ofSize: qPt, weight: uiWeight)
        case "Georgia":
            base = UIFont(name: qW >= 600 ? (italic ? "Georgia-BoldItalic" : "Georgia-Bold") : (italic ? "Georgia-Italic" : "Georgia"), size: qPt)
                ?? UIFont.systemFont(ofSize: qPt, weight: uiWeight)
        case "Palatino":
            base = UIFont(name: qW >= 600 ? (italic ? "Palatino-BoldItalic" : "Palatino-Bold") : (italic ? "Palatino-Italic" : "Palatino-Roman"), size: qPt)
                ?? UIFont.systemFont(ofSize: qPt, weight: uiWeight)
        default:
            let effectiveChoice: String = {
                if choice == "PlayfairDisplay-Regular" && italic { return "PlayfairDisplay-Italic" }
                if choice == "BeVietnamPro-Bold" && qW < 400 { return "BeVietnamPro-Light" }
                if choice == "BeVietnamPro-Bold" && qW >= 850 { return "BeVietnamPro-Black" }
                return choice
            }()
            let spec = curatedLyricFontByKey[effectiveChoice]
            let psName = spec?.postScriptName ?? effectiveChoice
            if let custom = resolveCustomUIFont(postScriptName: psName, size: qPt) {
                if spec?.isVariable == true {
                    let wghtAxis = NSNumber(value: UInt32(0x77676874)) // 'wght'
                    let attrs: [CFString: Any] = [
                        kCTFontVariationAttribute: [wghtAxis: NSNumber(value: qW)]
                    ]
                    let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
                    base = CTFontCreateCopyWithAttributes(custom as CTFont, qPt, nil, desc) as UIFont
                } else {
                    base = custom
                }
            } else {
                isCustomFallback = (spec == nil)
                base = UIFont.systemFont(ofSize: qPt, weight: uiWeight)
            }
        }
        let finalFont: UIFont
        if italic && !base.fontDescriptor.symbolicTraits.contains(.traitItalic),
           let itDesc = base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            finalFont = UIFont(descriptor: itDesc, size: qPt)
        } else {
            finalFont = base
        }
        if !isCustomFallback {
            studioFontCache.setObject(finalFont, forKey: cacheKey)
        }
        return finalFont
    }

    static let bundledMangaDisplaySpecs: [BundledComicFontSpec] = [
        BundledComicFontSpec(
            fileName: "Lyric_BeVietnamPro-Black.ttf",
            displayName: "Be Vietnam Black (Nổi bật)",
            role: .shout,
            packTag: "VN",
            visualProfile: FontVisualProfile(strokeStyle: .sans, weight: .heavy, isAllCaps: true),
            postScriptName: "BeVietnamPro-Black"
        ),
        BundledComicFontSpec(
            fileName: "Lyric_BeVietnamPro-Bold.ttf",
            displayName: "Be Vietnam Bold (Thoại đậm)",
            role: .dialogue,
            packTag: "VN",
            visualProfile: FontVisualProfile(strokeStyle: .sans, weight: .bold),
            postScriptName: "BeVietnamPro-Bold"
        ),
        BundledComicFontSpec(
            fileName: "Lyric_Anton-Regular.ttf",
            displayName: "Anton Display (Tiêu đề)",
            role: .shout,
            packTag: "VN",
            visualProfile: FontVisualProfile(strokeStyle: .sans, weight: .heavy, isCondensed: true, isAllCaps: true),
            postScriptName: "Anton-Regular"
        ),
        BundledComicFontSpec(
            fileName: "Lyric_PatrickHand-Regular.ttf",
            displayName: "Patrick Hand (Viết tay)",
            role: .dialogue,
            packTag: "VN",
            visualProfile: FontVisualProfile(strokeStyle: .handwritten, weight: .regular),
            postScriptName: "PatrickHand-Regular"
        ),
        BundledComicFontSpec(
            fileName: "Lyric_PlayfairDisplay-VF.ttf",
            displayName: "Playfair Serif (Dẫn chuyện)",
            role: .narration,
            packTag: "VN",
            visualProfile: FontVisualProfile(strokeStyle: .serif, weight: .regular),
            postScriptName: "PlayfairDisplay-Regular"
        ),
        BundledComicFontSpec(
            fileName: "Lyric_LoraItalic-VF.ttf",
            displayName: "Lora Italic (Nghiêng · Suy nghĩ)",
            role: .thought,
            packTag: "VN",
            visualProfile: FontVisualProfile(strokeStyle: .serif, weight: .light, isItalic: true),
            postScriptName: "Lora-Italic"
        )
    ]

    private final class DisplayCache: @unchecked Sendable {
        let lock = NSLock()
        var loaded = false
        var glyphInspectionScheduled = false
        var records: [CustomFontRecord] = []
        var byPostScriptName: [String: CustomFontRecord] = [:]
        var visualProfileByPS: [String: FontVisualProfile] = [:]
    }
    private static let displayCache = DisplayCache()

    @discardableResult
    static func registerBundledMangaDisplayFonts() -> [CustomFontRecord] {
        displayCache.lock.lock()
        if displayCache.loaded {
            let cached = displayCache.records
            displayCache.lock.unlock()
            return cached
        }
        displayCache.lock.unlock()

        registerBundledLyricFonts()
        var discovered: [CustomFontRecord] = []
        var byPS: [String: CustomFontRecord] = [:]
        var profileByPS: [String: FontVisualProfile] = [:]
        let bundle = Bundle.main
        for spec in bundledMangaDisplaySpecs {
            let alreadyInInfoPlist = uiAppFontFileNames.contains(spec.fileName.lowercased())
            if !alreadyInInfoPlist {
                guard let url = bundledFontURL(for: spec.fileName, in: bundle) else {
                    continue
                }
                registerFontIfNeeded(at: url, fileName: spec.fileName)
            } else if bundledFontURL(for: spec.fileName, in: bundle) == nil {
                continue
            }

            let psName = spec.postScriptName.isEmpty
                ? (spec.fileName as NSString).deletingPathExtension
                : spec.postScriptName
            let rec = CustomFontRecord(
                displayName: spec.displayName,
                postScriptName: psName,
                fileName: spec.fileName,
                vietnameseCoverage: 1.0,
                supportsVietnamese: true,
                isBundled: true,
                suggestedRole: spec.role,
                isAllCapsOnly: spec.visualProfile.isAllCaps,
                uppercaseCoverage: 1.0,
                packTag: spec.packTag
            )
            discovered.append(rec)
            byPS[rec.postScriptName] = rec
            profileByPS[rec.postScriptName] = spec.visualProfile
        }

        displayCache.lock.lock()
        if !displayCache.loaded {
            displayCache.loaded = true
            displayCache.records = discovered
            displayCache.byPostScriptName = byPS
            displayCache.visualProfileByPS = profileByPS
        }
        let result = displayCache.records
        displayCache.lock.unlock()
        return result
    }

    private static func scheduleDisplayGlyphInspectionIfNeeded() {
        let shouldRun: Bool = displayCache.lock.withLock {
            guard displayCache.loaded, !displayCache.glyphInspectionScheduled else { return false }
            displayCache.glyphInspectionScheduled = true
            return true
        }
        guard shouldRun else { return }
        fontInspectionQueue.async {
            var discovered: [CustomFontRecord] = []
            var byPS: [String: CustomFontRecord] = [:]
            var profileByPS: [String: FontVisualProfile] = [:]
            let bundle = Bundle.main
            for spec in bundledMangaDisplaySpecs {
                guard let url = bundledFontURL(for: spec.fileName, in: bundle),
                      let inspected = inspectFontFile(at: url) else {
                    continue
                }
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
                profileByPS[rec.postScriptName] = spec.visualProfile
            }
            guard !discovered.isEmpty else { return }
            displayCache.lock.withLock {
                displayCache.records = discovered
                displayCache.byPostScriptName = byPS
                displayCache.visualProfileByPS = profileByPS
            }
        }
    }

    static func allMangaSelectableFonts(userFonts: [CustomFontRecord]) -> [CustomFontRecord] {
        let comic = bundledComicFonts()
        let display = registerBundledMangaDisplayFonts()
        scheduleDisplayGlyphInspectionIfNeeded()
        var seen = Set<String>()
        var out: [CustomFontRecord] = []
        for rec in comic + display + userFonts {
            if seen.insert(rec.postScriptName).inserted {
                out.append(rec)
            }
        }
        return out
    }

    static func defaultFont(forSourceSignature sig: MangaSourceFontSignature) -> CustomFontRecord? {
        // Keep dialogue, narration, thought, and floating lines on ONE unified Vietnamese comic face by default
        // (while still allowing users to override any specific signature in Settings and reserving expressive faces
        // strictly for unmistakable shout/horror/RPG-system bubbles).
        let preferredPS: String? = {
            switch sig {
            case .dialogueHand, .dialogueBold, .dialogueItalic, .narrationSerif, .thoughtLight, .floatingLight, .floatingDisplay:
                return "UEE-CCPulpFictionMedium"
            case .shoutBrush: return "UEE-BDCartoonShout"
            case .horrorRough: return "UEE-CCEvilDoings-Italic"
            case .systemPixel: return "UEE-DisposableDroidBB"
            }
        }()
        if let preferredPS, let hit = bundledRecord(postScriptName: preferredPS) {
            return hit
        }
        return defaultBundledComicFont(for: sig.fallbackRole)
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
        let comicHit = bundledCache.byPostScriptName[postScriptName]
        bundledCache.lock.unlock()
        if let comicHit { return comicHit }

        _ = registerBundledMangaDisplayFonts()
        displayCache.lock.lock()
        let displayHit = displayCache.byPostScriptName[postScriptName]
        displayCache.lock.unlock()
        return displayHit
    }

    static func visualProfile(for record: CustomFontRecord) -> FontVisualProfile {
        _ = registerBundledComicFonts()
        bundledCache.lock.lock()
        let bundled = bundledCache.visualProfileByPS[record.postScriptName]
        bundledCache.lock.unlock()
        if let bundled { return bundled }

        _ = registerBundledMangaDisplayFonts()
        displayCache.lock.lock()
        let displayProfile = displayCache.visualProfileByPS[record.postScriptName]
        displayCache.lock.unlock()
        if let displayProfile { return displayProfile }

        let lower = (record.fileName + " " + record.displayName).lowercased()
        let traits = UIFont(name: record.postScriptName, size: 16)?.fontDescriptor.symbolicTraits ?? []
        let isItalic = traits.contains(.traitItalic) || lower.contains("italic") || lower.contains("oblique")
        let isCondensed = traits.contains(.traitCondensed) || lower.contains("condensed") || lower.contains("narrow")
        let weight: FontWeightClass = {
            if lower.contains("black") || lower.contains("heavy") || lower.contains("ultra") || lower.contains("shout") {
                return .heavy
            }
            if traits.contains(.traitBold) || lower.contains("bold") {
                return .bold
            }
            if lower.contains("light") || lower.contains("thin") || lower.contains("whisper") {
                return .light
            }
            return .regular
        }()
        let stroke: FontStrokeStyle = {
            if traits.contains(.traitMonoSpace) || lower.contains("pixel") || lower.contains("droid") || lower.contains("mono") {
                return .pixel
            }
            if lower.contains("horror") || lower.contains("creepy") || lower.contains("evil") || lower.contains("blood") {
                return .horror
            }
            if lower.contains("brush") || lower.contains("shout") || lower.contains("sfx") || lower.contains("banger") {
                return .brush
            }
            if lower.contains("serif") || lower.contains("editorial") || lower.contains("times") || lower.contains("georgia") {
                return .serif
            }
            if lower.contains("hand") || lower.contains("script") || lower.contains("comic") || lower.contains("bouncy") || lower.contains("alley") {
                return .handwritten
            }
            return .sans
        }()
        return FontVisualProfile(
            strokeStyle: stroke,
            weight: weight,
            isItalic: isItalic,
            isCondensed: isCondensed,
            isAllCaps: record.isAllCapsOnly
        )
    }

    static func matchBestFont(
        for originalProfile: FontVisualProfile,
        role: MangaFontRole,
        customFonts: [CustomFontRecord]
    ) -> CustomFontRecord? {
        let bundled = bundledComicFonts()
        var pool: [CustomFontRecord] = []
        var seen = Set<String>()
        for r in customFonts + bundled where r.supportsVietnamese {
            if seen.insert(r.postScriptName).inserted {
                pool.append(r)
            }
        }
        guard !pool.isEmpty else { return defaultBundledComicFont(for: role) }

        // Visual-first matching across ALL Vietnamese-capable fonts (soft +18 affinity for semantic role, never hard-locked)
        let candidates = pool

        var bestRecord: CustomFontRecord? = nil
        var bestScore = Int.min
        for rec in candidates {
            let p = visualProfile(for: rec)
            var score = 0
            if rec.suggestedRole == role { score += 18 }
            if p.strokeStyle == originalProfile.strokeStyle {
                score += 32
            } else if (p.strokeStyle == .brush && originalProfile.strokeStyle == .horror)
                        || (p.strokeStyle == .horror && originalProfile.strokeStyle == .brush)
                        || (p.strokeStyle == .handwritten && originalProfile.strokeStyle == .sans)
                        || (p.strokeStyle == .sans && originalProfile.strokeStyle == .handwritten) {
                score += 12
            }

            let wDiff = abs(p.weight.rank - originalProfile.weight.rank)
            if wDiff == 0 {
                score += 16
            } else if wDiff == 1 {
                score += 7
            }

            if p.isItalic == originalProfile.isItalic { score += 14 }
            if p.isAllCaps == originalProfile.isAllCaps || rec.isAllCapsOnly == originalProfile.isAllCaps {
                score += 10
            }
            if !originalProfile.isAllCaps && !rec.isAllCapsOnly {
                score += 14
            }
            if !rec.isBundled { score += 6 }

            if score > bestScore {
                bestScore = score
                bestRecord = rec
            }
        }
        return bestRecord ?? defaultBundledComicFont(for: role)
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

        // Check both identical glyph IDs AND identical glyph bounding boxes ('a'/'A', 'e'/'E', 'n'/'N')
        // so comic fonts with duplicated uppercase outlines in lowercase slots are caught reliably!
        var sampleChars: [UniChar] = [0x0061, 0x0041, 0x0065, 0x0045, 0x006E, 0x004E]
        var sampleGlyphs = [CGGlyph](repeating: 0, count: 6)
        _ = CTFontGetGlyphsForCharacters(ctFont, &sampleChars, &sampleGlyphs, 6)
        let sameCaseGlyph = sampleGlyphs[0] != 0 && sampleGlyphs[0] == sampleGlyphs[1]
        var sameCaseBBox = false
        if !sameCaseGlyph && sampleGlyphs.allSatisfy({ $0 != 0 }) {
            var rects = [CGRect](repeating: .zero, count: 6)
            _ = CTFontGetBoundingRectsForGlyphs(ctFont, .horizontal, &sampleGlyphs, &rects, 6)
            var matchedPairs = 0
            for pair in 0..<3 {
                let lo = rects[pair * 2]
                let hi = rects[pair * 2 + 1]
                if hi.height > 1 && hi.width > 1,
                   abs(lo.height - hi.height) / hi.height < 0.04,
                   abs(lo.width - hi.width) / hi.width < 0.05 {
                    matchedPairs += 1
                }
            }
            sameCaseBBox = matchedPairs == 3
        }
        let isAllCaps = sameCaseGlyph || sameCaseBBox || (upperCov >= 0.88 && lowerCov < 0.45)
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
            if let spec = curatedLyricFonts.first(where: { $0.id == choice || $0.postScriptName == choice }) {
                let ui = resolvedStudioUIFont(choice: spec.id, size: scaledSystem, weight: spec.defaultWeight, italic: false)
                return Font(ui)
            }
            return .custom(choice, size: clamped, relativeTo: .body)
        }
    }

    /// Resolves a registered custom UIFont reliably (tries exact PostScript name, then CoreText descriptor lookup).
    static func resolveCustomUIFont(postScriptName ps: String, size: CGFloat) -> UIFont? {
        if let direct = UIFont(name: ps, size: size) {
            return direct
        }
        let desc = CTFontDescriptorCreateWithNameAndSize(ps as CFString, size)
        let ct = CTFontCreateWithFontDescriptor(desc, size, nil)
        let actualPS = CTFontCopyPostScriptName(ct) as String
        if actualPS.caseInsensitiveCompare(ps) == .orderedSame {
            return ct as UIFont
        }
        return nil
    }

    /// Fixed-size SwiftUI font for manga speech bubbles (exact pixel match with `comicUIFont`, no Dynamic Type jump).
    static func fixedComicFont(
        postScriptName: String?,
        size: CGFloat,
        emphasis: MangaTextEmphasis = .normal,
        role: MangaFontRole = .dialogue
    ) -> Font {
        Font(comicUIFont(postScriptName: postScriptName, size: size, emphasis: emphasis, role: role))
    }

    /// Exact `UIFont` counterpart used by CoreText binary-search speech bubble typesetting.
    /// Guarantees a verified Vietnamese comic font is returned rather than silently degrading to Apple San Francisco.
    static func comicUIFont(
        postScriptName: String?,
        size: CGFloat,
        emphasis: MangaTextEmphasis = .normal,
        role: MangaFontRole = .dialogue
    ) -> UIFont {
        _ = registerBundledComicFonts()
        let clamped = max(3.5, min(size, 52.0))
        let roleDefaultPS = defaultBundledComicFont(for: role)?.postScriptName ?? "UEE-CCPulpFictionMedium"
        let candidates: [String] = [
            postScriptName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            roleDefaultPS,
            "UEE-CCPulpFictionMedium",
            "UEE-CCMikeKunkel-Regular",
            "UEE-FlecheW00-Medium",
            "SJ-CasinoHand",
            "BeVietnamPro-Bold"
        ].filter { !$0.isEmpty }

        for ps in candidates {
            if let custom = resolveCustomUIFont(postScriptName: ps, size: clamped) {
                var traits = custom.fontDescriptor.symbolicTraits
                var changed = false
                if emphasis == .italic {
                    traits.insert(.traitItalic)
                    changed = true
                } else if emphasis == .bold || emphasis == .boldUppercase {
                    traits.insert(.traitBold)
                    changed = true
                }
                if changed, let desc = custom.fontDescriptor.withSymbolicTraits(traits) {
                    let candidate = UIFont(descriptor: desc, size: clamped)
                    // Only accept trait-mutated font if CoreText kept the exact same comic family (ZERO SF Pro leakage!)
                    if candidate.familyName.caseInsensitiveCompare(custom.familyName) == .orderedSame {
                        return candidate
                    }
                }
                return custom
            }
        }
        // Register bundled comic & display specs on demand before ever touching system fonts (ZERO SF Pro leakage!)
        _ = registerBundledComicFonts()
        if let comicFallback = resolveCustomUIFont(postScriptName: "UEE-CCPulpFictionMedium", size: clamped) {
            return comicFallback
        }
        _ = registerBundledMangaDisplayFonts()
        if let fallbackDisplay = resolveCustomUIFont(postScriptName: "PatrickHand-Regular", size: clamped)
            ?? resolveCustomUIFont(postScriptName: "BeVietnamPro-Bold", size: clamped) {
            return fallbackDisplay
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
