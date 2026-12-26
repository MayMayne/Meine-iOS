import Accelerate
import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation
import UIKit
import WebKit

// MARK: - Errors

enum LocalAIRuntimeError: LocalizedError, Sendable {
    case bundleMissing
    case modelNotInstalled(String)
    case emptyInput
    case bridgeExecutionFailed(String)

    var errorDescription: String? {
        switch self {
        case .bundleMissing:
            return "Không tìm thấy gói OnnxWebRuntime.bundle trong ứng dụng."
        case .modelNotInstalled(let detail):
            return "Chưa cài đặt mô hình AI cục bộ (\(detail)). Vào Cài đặt › AI Cục bộ để tải."
        case .emptyInput:
            return "Nội dung văn bản trống."
        case .bridgeExecutionFailed(let msg):
            return "Lỗi chạy mô hình AI cục bộ: \(msg)"
        }
    }
}

struct LocalTTSPCMClauseChunk: Sendable {
    let pcmSamples: [Float]
    let sampleRate: Int
    let clauseIndex: Int
    let totalClauses: Int
}

struct LocalPPOCRDetectedBlock: Sendable, Equatable {
    let normalizedRect: CGRect
    let text: String
    let confidence: Float
}

// MARK: - Bundle Lookup & Vietnamese Text -> Espeak IPA Phonemizer

final class VietnameseIPAEngine: @unchecked Sendable {
    static let shared = VietnameseIPAEngine()

    private let initials: [(grapheme: String, ipa: String)]
    private let rhymes: [String: String]
    private let special: [String: String]
    let nanoVocab: [String: Int]
    let nanoBosID: Int
    let nanoEosID: Int
    let nanoPadID: Int
    let runtimeBundleURL: URL?

    private init() {
        let resolvedBundle: URL? = {
            if let res = Bundle.main.resourceURL,
               FileManager.default.fileExists(atPath: res.appendingPathComponent("vi_ipa_table.json").path) {
                return res
            }
            if let u = Bundle.main.url(forResource: "OnnxWebRuntime", withExtension: "bundle") {
                return u
            }
            for b in Bundle.allBundles {
                if let res = b.resourceURL,
                   FileManager.default.fileExists(atPath: res.appendingPathComponent("vi_ipa_table.json").path) {
                    return res
                }
                if let u = b.url(forResource: "OnnxWebRuntime", withExtension: "bundle") {
                    return u
                }
            }
            let repoRoot = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            let devFallback = repoRoot.appendingPathComponent("MeineResources/OnnxRuntime")
            if FileManager.default.fileExists(atPath: devFallback.path) {
                return devFallback
            }
            return nil
        }()
        self.runtimeBundleURL = resolvedBundle

        var loadedInitials: [String: String] = [:]
        var loadedRhymes: [String: String] = [:]
        var loadedSpecial: [String: String] = [:]
        if let bundle = resolvedBundle,
           let data = try? Data(contentsOf: bundle.appendingPathComponent("vi_ipa_table.json")),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let stripLangTag: (String) -> String = { raw in
                guard raw.contains("(") else { return raw }
                return raw.replacingOccurrences(of: #"\([a-z]{2,3}\)"#, with: "", options: .regularExpression)
            }
            loadedInitials = (root["initials"] as? [String: String]) ?? [:]
            loadedRhymes = ((root["rhymes"] as? [String: String]) ?? [:]).mapValues(stripLangTag)
            loadedSpecial = ((root["special"] as? [String: String]) ?? [:]).mapValues(stripLangTag)
        }
        self.initials = loadedInitials
            .map { (grapheme: $0.key, ipa: $0.value) }
            .sorted { $0.grapheme.count > $1.grapheme.count }
        self.rhymes = loadedRhymes
        self.special = loadedSpecial

        var vocab: [String: Int] = [:]
        var bos = 1
        var eos = 2
        var pad = 0
        if let bundle = resolvedBundle,
           let data = try? Data(contentsOf: bundle.appendingPathComponent("nano_meta.json")),
           let meta = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            vocab = (meta["vocab"] as? [String: Int]) ?? [:]
            bos = (meta["bos_id"] as? Int) ?? 1
            eos = (meta["eos_id"] as? Int) ?? 2
            pad = (meta["pad_id"] as? Int) ?? 0
        }
        self.nanoVocab = vocab
        self.nanoBosID = bos
        self.nanoEosID = eos
        self.nanoPadID = pad
    }

    // MARK: Vietnamese Number & Text Normalization

    private static let digitWords = ["không", "một", "hai", "ba", "bốn", "năm", "sáu", "bảy", "tám", "chín"]

    static func spellVietnameseNumber(_ n: Int) -> String {
        if n < 0 { return "âm " + spellVietnameseNumber(-n) }
        if n < 10 { return digitWords[n] }
        if n < 100 {
            let tens = n / 10
            let ones = n % 10
            let head = tens == 1 ? "mười" : "\(digitWords[tens]) mươi"
            if ones == 0 { return head }
            if ones == 1 && tens > 1 { return "\(head) mốt" }
            if ones == 4 && tens > 1 { return "\(head) tư" }
            if ones == 5 { return "\(head) lăm" }
            return "\(head) \(digitWords[ones])"
        }
        if n < 1_000 {
            let hundreds = n / 100
            let rem = n % 100
            let head = "\(digitWords[hundreds]) trăm"
            if rem == 0 { return head }
            if rem < 10 { return "\(head) linh \(digitWords[rem])" }
            return "\(head) \(spellVietnameseNumber(rem))"
        }
        if n < 1_000_000 {
            let thousands = n / 1_000
            let rem = n % 1_000
            let head = "\(spellVietnameseNumber(thousands)) nghìn"
            if rem == 0 { return head }
            if rem < 10 { return "\(head) không trăm linh \(digitWords[rem])" }
            if rem < 100 { return "\(head) không trăm \(spellVietnameseNumber(rem))" }
            return "\(head) \(spellVietnameseNumber(rem))"
        }
        let millions = min(n / 1_000_000, 999)
        let rem = n % 1_000_000
        let head = "\(spellVietnameseNumber(millions)) triệu"
        if rem == 0 { return head }
        if rem < 1_000 {
            return "\(head) không nghìn \(spellVietnameseNumber(rem))"
        }
        return "\(head) \(spellVietnameseNumber(rem))"
    }

    private static let knownUppercaseAcronyms: [String: String] = [
        "SS": "ét ét",
        "SSS": "ét ét ét",
        "SSSS": "ét ét ét ét",
        "SSR": "ét ét rờ",
        "SR": "ét rờ",
        "UR": "u rờ",
        "VIP": "vê i pê",
        "SVIP": "ét vê i pê",
        "VVIP": "vê vê i pê",
        "HP": "hát pê",
        "MP": "em pê",
        "SP": "ét pê",
        "AP": "a pê",
        "LV": "lê vờ",
        "LVL": "lê vờ",
        "PK": "pê ca",
        "PVP": "pê vê pê",
        "PVE": "pê vê e",
        "AI": "ây ai",
        "UI": "u i",
        "API": "ây pi ai",
        "NPC": "en pê xê",
        "EXP": "ích pê",
        "XP": "ích pê",
        "MVP": "em vê pê",
        "CEO": "xi i ô",
        "KO": "ca ô",
        "OK": "ô kê",
        "ID": "ai đi",
        "IP": "ai pi",
        "IQ": "ai quy",
        "EQ": "i quy",
        "AOE": "a ô e",
        "DPS": "đê pê ét",
        "CD": "xê đê",
        "GM": "gi em",
        "MC": "em xi",
        "TV": "ti vi",
        "PC": "pi xi",
        "USB": "u ét bê",
        "FPS": "ép pê ét",
        "RPG": "a pê gi",
        "MMO": "em em ô"
    ]

    private static let vietnameseLetterNames: [Character: String] = [
        "A": "a", "B": "bê", "C": "xê", "D": "đê", "E": "e", "F": "ép",
        "G": "giê", "H": "hát", "I": "i", "J": "gi", "K": "ca", "L": "lờ",
        "M": "em", "N": "en", "O": "ô", "P": "pê", "Q": "quy", "R": "rờ",
        "S": "ét", "T": "tê", "U": "u", "V": "vê", "W": "vê kép", "X": "ích",
        "Y": "i", "Z": "dét"
    ]

    static func expandVietnameseAcronyms(_ raw: String) -> String {
        guard let rx = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{M}])([A-Z]{2,5})(?![\p{L}\p{M}])"#) else {
            return raw
        }
        let hasLowercase = raw.contains(where: { $0.isLowercase })
        let hasNonASCIILetter = raw.contains(where: { $0.isLetter && !$0.isASCII })
        let isAllCapsVietnameseHeading = !hasLowercase && hasNonASCIILetter

        var s = raw
        let matches = rx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
        for m in matches {
            guard let r0 = Range(m.range(at: 1), in: s) else { continue }
            let tok = String(s[r0])
            if tok == "AI" && isAllCapsVietnameseHeading {
                continue
            }
            if let direct = knownUppercaseAcronyms[tok] {
                s.replaceSubrange(r0, with: direct)
                continue
            }
            // General 2–4 uppercase ASCII consonant clusters (vowelless acronyms like "SS", "VN", "TP", "BC")
            if (2...4).contains(tok.count) && tok.allSatisfy({ !"AEIOUY".contains($0) }) {
                if tok.allSatisfy({ "VXLCDM".contains($0) }) {
                    let prefixEnd = r0.lowerBound
                    let prefixStart = s.index(prefixEnd, offsetBy: -12, limitedBy: s.startIndex) ?? s.startIndex
                    let preceding = s[prefixStart..<prefixEnd].lowercased()
                    if preceding.hasSuffix("chương ") || preceding.hasSuffix("quyển ")
                        || preceding.hasSuffix("tập ") || preceding.hasSuffix("phần ")
                        || preceding.hasSuffix("hồi ") || preceding.hasSuffix("thế kỷ ") {
                        continue
                    }
                }
                let spelled = tok.compactMap { vietnameseLetterNames[$0] }.joined(separator: " ")
                if !spelled.isEmpty {
                    s.replaceSubrange(r0, with: spelled)
                }
            }
        }
        return s
    }

    private static let romanMap: [String: Int] = [
        "I": 1, "II": 2, "III": 3, "IV": 4, "V": 5, "VI": 6, "VII": 7, "VIII": 8, "IX": 9, "X": 10,
        "XI": 11, "XII": 12, "XIII": 13, "XIV": 14, "XV": 15, "XVI": 16, "XVII": 17, "XVIII": 18, "XIX": 19, "XX": 20
    ]

    /// True unstressed Vietnamese particles that `espeak-ng -v vi` genuinely marks with secondary stress (`ˌ`).
    /// Content/adverb words (`quá`, `rất`, `trong`, `lại`, `rồi`, `một`, `này`, `đó`, ...) MUST retain primary stress (`ˈ`)
    /// so neural duration predictors never compress or swallow them!
    static let functionWords: Set<String> = [
        "là", "không", "đã", "nhưng", "chưa", "như"
    ]

    /// Exact `sea-g2p` unstressed Vietnamese particles/prepositions/auxiliaries marked with secondary stress (`ˌ`)
    /// during VieNeu-TTS v3 Nano training, preserving natural Vietnamese cadence and rhythm.
    private static let vieNeuFunctionWords: Set<String> = [
        "bị", "bởi", "cho", "chưa", "con", "các", "cái", "còn", "của",
        "hoặc", "khi", "không", "là", "mà", "mọi", "mỗi", "như", "nhưng",
        "những", "nên", "nếu", "phải", "sẽ", "thì", "từ", "và", "vì",
        "vẫn", "với", "đang", "đã", "được", "đến", "để"
    ]

    /// Expressive broadcaster prosody contour derived from punctuation (`!`, `?`, `...`, `.`, `,`), quoted dialogue, chapter headings, and soft/whisper cues.
    /// Vietnamese is a 6-tone language where F0 contour encodes lexical meaning: automatic `pitchCentsDelta` MUST stay `0`
    /// so phase-vocoder pitch shifting never distorts tones (`ngang/huyền/sắc/hỏi/ngã/nặng`) or introduces metallic warble ("rè").
    struct ExpressiveClauseProsody: Sendable, Equatable {
        var speedMultiplier: Double   // applied to speed (or inverse lengthScale)
        var noiseScaleDelta: Double   // restrained vocal variation (never pushes VITS into buzz)
        var noiseWDelta: Double       // gentle rhythmic cadence variation
        var pitchCentsDelta: Float    // always 0 for automatic prosody (zero phase-vocoder distortion)
        var gainMultiplier: Float     // natural broadcaster dynamic volume nuance
    }

    struct SynthesisClauseItem: Sendable, Equatable {
        var clause: String
        var pauseMs: Int
        var isDialogue: Bool
        var isHeading: Bool
    }

    private static let softToneKeywords: [String] = [
        "thì thầm", "khẽ nói", "khẽ bảo", "khẽ thở dài", "nhỏ giọng", "lặng lẽ", "êm đềm", "yên tĩnh", "dịu dàng"
    ]

    static func isChapterOrSectionHeading(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 68 else { return false }
        let lower = t.lowercased()
        let prefixes = ["chương ", "hồi ", "phần ", "quyển ", "tập ", "mở đầu", "lời mở đầu", "ngoại truyện", "kết thúc", "chapter ", "prologue", "epilogue"]
        if prefixes.contains(where: { lower.hasPrefix($0) }) {
            return true
        }
        return false
    }

    static func expressiveProsody(
        for clause: String,
        isDialogue: Bool = false,
        isHeading: Bool = false
    ) -> ExpressiveClauseProsody {
        let t = clause.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = t.lowercased()
        let isSoft = softToneKeywords.contains(where: { lower.contains($0) })

        if isHeading {
            return ExpressiveClauseProsody(
                speedMultiplier: 0.94,
                noiseScaleDelta: -0.02,
                noiseWDelta: 0.01,
                pitchCentsDelta: 0,
                gainMultiplier: 1.03
            )
        }
        if t.hasSuffix("...") || t.hasSuffix("…") {
            return ExpressiveClauseProsody(
                speedMultiplier: isSoft ? 0.90 : 0.92,
                noiseScaleDelta: -0.02,
                noiseWDelta: 0.02,
                pitchCentsDelta: 0,
                gainMultiplier: 0.94
            )
        }
        if t.hasSuffix("!") {
            return ExpressiveClauseProsody(
                speedMultiplier: 1.04,
                noiseScaleDelta: 0.02,
                noiseWDelta: 0.03,
                pitchCentsDelta: 0,
                gainMultiplier: 1.05
            )
        }
        if t.hasSuffix("?") {
            return ExpressiveClauseProsody(
                speedMultiplier: 1.00,
                noiseScaleDelta: 0.01,
                noiseWDelta: 0.03,
                pitchCentsDelta: 0,
                gainMultiplier: 1.02
            )
        }
        if isDialogue {
            return ExpressiveClauseProsody(
                speedMultiplier: isSoft ? 0.93 : 0.97,
                noiseScaleDelta: 0.01,
                noiseWDelta: 0.02,
                pitchCentsDelta: 0,
                gainMultiplier: isSoft ? 0.95 : 1.02
            )
        }
        if isSoft {
            return ExpressiveClauseProsody(
                speedMultiplier: 0.95,
                noiseScaleDelta: -0.01,
                noiseWDelta: 0.01,
                pitchCentsDelta: 0,
                gainMultiplier: 0.95
            )
        }
        return ExpressiveClauseProsody(
            speedMultiplier: 1.0,
            noiseScaleDelta: 0.0,
            noiseWDelta: 0.0,
            pitchCentsDelta: 0,
            gainMultiplier: 1.0
        )
    }

    /// Returns true if the text contains at least one speakable letter or digit (filters out lone punctuation / `"---"` / `"***"`).
    static func hasSpeakableContent(_ text: String) -> Bool {
        text.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }

    private static let dottedVietnameseAbbreviations: [(pattern: String, replacement: String)] = [
        (#"(?<![\p{L}\p{M}])TP\.(?=\s*[\p{L}])"#, "thành phố "),
        (#"(?<![\p{L}\p{M}])PGS\.(?=\s*[\p{L}])"#, "phó giáo sư "),
        (#"(?<![\p{L}\p{M}])GS\.(?=\s*[\p{L}])"#, "giáo sư "),
        (#"(?<![\p{L}\p{M}])ThS\.(?=\s*[\p{L}])"#, "thạc sĩ "),
        (#"(?<![\p{L}\p{M}])TS\.(?=\s*[\p{L}])"#, "tiến sĩ "),
        (#"(?<![\p{L}\p{M}])BS\.(?=\s*[\p{L}])"#, "bác sĩ "),
        (#"(?<![\p{L}\p{M}])KS\.(?=\s*[\p{L}])"#, "kỹ sư ")
    ]

    func normalizeVietnameseText(_ raw: String, preserveNewlines: Bool = false) -> String {
        var preAcronym = raw.precomposedStringWithCanonicalMapping
        for entry in Self.dottedVietnameseAbbreviations {
            preAcronym = preAcronym.replacingOccurrences(of: entry.pattern, with: entry.replacement, options: .regularExpression)
        }
        var s = Self.expandVietnameseAcronyms(preAcronym)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "……", with: "...")
            .replacingOccurrences(of: "…", with: "...")
            // Normalize fullwidth / CJK punctuation so Vietnamese TTS pauses naturally without dropping or fusing words
            .replacingOccurrences(of: "，", with: ", ")
            .replacingOccurrences(of: "。", with: ". ")
            .replacingOccurrences(of: "！", with: "! ")
            .replacingOccurrences(of: "？", with: "? ")
            .replacingOccurrences(of: "；", with: "; ")
            .replacingOccurrences(of: "：", with: ": ")
            .replacingOccurrences(of: "、", with: ", ")
            .replacingOccurrences(of: "—", with: preserveNewlines ? " — " : ", ")
            .replacingOccurrences(of: " – ", with: ", ")
            .replacingOccurrences(of: " - ", with: ", ")
            .replacingOccurrences(of: "–", with: " - ")
            .replacingOccurrences(of: "°C", with: " độ xê ")
            .replacingOccurrences(of: "°c", with: " độ xê ")
            .replacingOccurrences(of: "km/h", with: " ki lô mét trên giờ ")
            .replacingOccurrences(of: " & ", with: " và ")
            .replacingOccurrences(of: "[cười]", with: " ① ", options: .caseInsensitive)
            .replacingOccurrences(of: "[chuckle]", with: " ① ", options: .caseInsensitive)
            .replacingOccurrences(of: "[thở dài]", with: " ② ", options: .caseInsensitive)
            .replacingOccurrences(of: "[sigh]", with: " ② ", options: .caseInsensitive)
            .replacingOccurrences(of: "[hắng giọng]", with: " ③ ", options: .caseInsensitive)
            .replacingOccurrences(of: "[clear throat]", with: " ③ ", options: .caseInsensitive)

        // Roman numerals after chapter/volume nouns: "Chương IV" -> "Chương bốn"
        if let romRx = try? NSRegularExpression(pattern: #"(?i)\b(chương|tập|phần|quyển|hồi|mục)\s+([IVX]{1,5})\b"#) {
            let matches = romRx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                if let r0 = Range(m.range, in: s),
                   let rPrefix = Range(m.range(at: 1), in: s),
                   let rRom = Range(m.range(at: 2), in: s),
                   let val = Self.romanMap[String(s[rRom]).uppercased()] {
                    s.replaceSubrange(r0, with: "\(s[rPrefix]) \(Self.spellVietnameseNumber(val))")
                }
            }
        }

        // Clock times: 14:30 -> "mười bốn giờ ba mươi"
        if let timeRx = try? NSRegularExpression(pattern: #"\b(\d{1,2}):(\d{2})\b"#) {
            let matches = timeRx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                if let r0 = Range(m.range, in: s),
                   let rH = Range(m.range(at: 1), in: s),
                   let rM = Range(m.range(at: 2), in: s),
                   let hh = Int(s[rH]), let mm = Int(s[rM]),
                   (0...23).contains(hh), (0...59).contains(mm) {
                    let rep = mm == 0
                        ? "\(Self.spellVietnameseNumber(hh)) giờ"
                        : "\(Self.spellVietnameseNumber(hh)) giờ \(Self.spellVietnameseNumber(mm))"
                    s.replaceSubrange(r0, with: rep)
                }
            }
        }

        // Dates: DD/MM/YYYY
        if let dateRx = try? NSRegularExpression(pattern: #"\b(\d{1,2})/(\d{1,2})/(\d{4})\b"#) {
            let matches = dateRx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                if let r0 = Range(m.range, in: s),
                   let rD = Range(m.range(at: 1), in: s),
                   let rM = Range(m.range(at: 2), in: s),
                   let rY = Range(m.range(at: 3), in: s),
                   let d = Int(s[rD]), let mo = Int(s[rM]), let y = Int(s[rY]),
                   (1...31).contains(d), (1...12).contains(mo) {
                    let rep = "ngày \(Self.spellVietnameseNumber(d)) tháng \(Self.spellVietnameseNumber(mo)) năm \(Self.spellVietnameseNumber(y))"
                    s.replaceSubrange(r0, with: rep)
                }
            }
        }

        // Percentages: 85%
        if let pctRx = try? NSRegularExpression(pattern: #"\b(\d{1,6})%"#) {
            let matches = pctRx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                if let r0 = Range(m.range, in: s),
                   let rN = Range(m.range(at: 1), in: s),
                   let val = Int(s[rN]) {
                    s.replaceSubrange(r0, with: "\(Self.spellVietnameseNumber(val)) phần trăm")
                }
            }
        }

        // Vietnamese thousands separators BEFORE decimal regex: 10.000, 1.000.000 -> integer spelling
        if let thouRx = try? NSRegularExpression(pattern: #"\b(\d{1,3}(?:\.\d{3})+)\b"#) {
            let matches = thouRx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                if let r0 = Range(m.range, in: s) {
                    let digitsOnly = String(s[r0]).replacingOccurrences(of: ".", with: "")
                    if let val = Int(digitsOnly), val <= 999_999_999 {
                        s.replaceSubrange(r0, with: Self.spellVietnameseNumber(val))
                    }
                }
            }
        }

        // Decimals: 3,5 or 3.5
        if let decRx = try? NSRegularExpression(pattern: #"\b(\d{1,6})[,.](\d{1,3})\b"#) {
            let matches = decRx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                if let r0 = Range(m.range, in: s),
                   let rA = Range(m.range(at: 1), in: s),
                   let rB = Range(m.range(at: 2), in: s),
                   let a = Int(s[rA]), let b = Int(s[rB]) {
                    s.replaceSubrange(r0, with: "\(Self.spellVietnameseNumber(a)) phẩy \(Self.spellVietnameseNumber(b))")
                }
            }
        }

        // Integers up to 9 digits
        if let intRx = try? NSRegularExpression(pattern: #"\b(\d{1,9})\b"#) {
            let matches = intRx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                if let r0 = Range(m.range, in: s),
                   let val = Int(s[r0]) {
                    s.replaceSubrange(r0, with: Self.spellVietnameseNumber(val))
                }
            }
        }

        // Convert inline multi-word parentheticals `(một kẻ điên)` into natural comma-bounded asides instead of fusing words together
        if let parenRx = try? NSRegularExpression(pattern: #"\(\s*([^\(\)\n]{4,140}?\s+[^\(\)\n]{1,140}?)\s*\)"#) {
            let matches = parenRx.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                if let r0 = Range(m.range, in: s),
                   let rInner = Range(m.range(at: 1), in: s) {
                    let inner = String(s[rInner]).trimmingCharacters(in: CharacterSet(charactersIn: ",;: ").union(.whitespacesAndNewlines))
                    if !inner.isEmpty {
                        s.replaceSubrange(r0, with: ", \(inner), ")
                    }
                }
            }
        }

        // Collapse multi-punctuation clusters (`?!`, `!?`, `!!`, `??`, `..`) and stray double/spaced commas
        s = s.replacingOccurrences(of: #"[!?]{2,}"#, with: "!", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<!\.)\.\.(?!\.)"#, with: ".", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+,"#, with: ",", options: .regularExpression)
        s = s.replacingOccurrences(of: #",\s*,"#, with: ",", options: .regularExpression)
        s = s.replacingOccurrences(of: #",\s*([.!?])"#, with: "$1", options: .regularExpression)

        if preserveNewlines {
            s = s.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
            s = s.replacingOccurrences(of: #" *\n *"#, with: "\n", options: .regularExpression)
            s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Ensures every clause ends with clear punctuation so neural duration predictors cleanly articulate
    /// the final Vietnamese syllable instead of cutting off or swallowing it (matching official VieNeu `punc_norm`).
    private static func ensureClauseTerminalPunctuation(_ text: String, fallback: Character) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return trimmed }
        if ",.!?;:…".contains(last) {
            return trimmed
        }
        return trimmed + String(fallback)
    }

    /// Returns true if the clause body (excluding trailing terminal punctuation) contains internal punctuation
    /// that justifies a mid-clause breath pause. When `false`, VieNeu freestyle mid-clause silences can be tamed tightly.
    static func hasInternalPunctuation(in clause: String) -> Bool {
        let trimmed = clause.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:…—- ").union(.whitespacesAndNewlines))
        return trimmed.contains { ",;:.!?—".contains($0) }
    }

    private static func speakableWordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).reduce(0) { acc, tok in
            acc + (tok.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) } ? 1 : 0)
        }
    }

    private static let abbreviationTokens: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "st", "no", "tp", "ths", "ts", "pgs", "gs", "bs", "ks", "vs"
    ]

    private static func endsWithAbbreviation(_ textBeforeDot: String) -> Bool {
        let trimmed = textBeforeDot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lastTok = trimmed.split(whereSeparator: { $0.isWhitespace }).last else { return false }
        let letters = lastTok.lowercased().trimmingCharacters(in: CharacterSet.letters.inverted)
        guard !letters.isEmpty else { return false }
        return letters.count == 1 || abbreviationTokens.contains(letters)
    }

    private static let naturalWrapConjunctions: Set<String> = [
        "nhưng", "mà", "rồi", "nên", "thì", "khi", "vì", "để", "tuy", "hoặc", "hay", "còn", "bởi", "sau", "trước"
    ]

    private static let dialogueQuoteRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"([“"«「][^”"»」\n]+[”"»」])"#
    )
    private static let quoteEdgeTrimSet = CharacterSet(charactersIn: "“”\"«»「」—- ").union(.whitespacesAndNewlines)

    /// Deterministic Vietnamese broadcaster clause splitter:
    /// - ALWAYS honors real sentence-ending punctuation (`.`, `!`, `?`, `...`, `\n`, `\n\n`) with consistent millisecond pauses so VieNeu `soft_attn` never skips stops.
    /// - Splits long / multi-comma sentences cleanly at `,` / `;` / `:` ONLY when both sides have `>= 3` words and `>= 12` chars (preventing neural stutter on tiny fragments).
    /// - NEVER chops unpunctuated sentences mid-phrase below `activeLimit` (`180`/`220` chars) and NEVER splits unpunctuated inline quotes with fake periods.
    func splitIntoRichSynthesisClauses(
        _ raw: String,
        maxChars: Int = 220,
        firstClauseMaxChars: Int = 180,
        dialogueModulation: Bool = true,
        trailingParagraphPauseMs: Int = 0
    ) -> [SynthesisClauseItem] {
        let cleaned = normalizeVietnameseText(raw, preserveNewlines: true)
        guard !cleaned.isEmpty, Self.hasSpeakableContent(cleaned) else { return [] }

        let safeMax = max(48, maxChars)
        let safeFirstMax = max(40, min(safeMax, firstClauseMaxChars))
        var results: [SynthesisClauseItem] = []

        func appendSpan(_ spanText: String, isDialogue: Bool, isHeading: Bool, endPauseMs: Int) {
            let trimmedSpan = spanText
                .replacingOccurrences(of: "—", with: ", ")
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "“”\"«»「」 ").union(.whitespacesAndNewlines))
            guard !trimmedSpan.isEmpty, Self.hasSpeakableContent(trimmedSpan) else { return }

            var buffer = ""

            func flushBuffer(pauseMs: Int, terminalFallback: Character = ".") {
                let t = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                buffer = ""
                guard !t.isEmpty, Self.hasSpeakableContent(t) else { return }
                let activeLimit = results.isEmpty ? safeFirstMax : safeMax
                let needsTerminalPunct = t.last.map { !".,!?".contains($0) } ?? false
                if t.count + (needsTerminalPunct ? 1 : 0) <= activeLimit {
                    results.append(SynthesisClauseItem(
                        clause: Self.ensureClauseTerminalPunctuation(t, fallback: terminalFallback),
                        pauseMs: pauseMs,
                        isDialogue: isDialogue,
                        isHeading: isHeading
                    ))
                    return
                }
                // Extreme unpunctuated wall (> activeLimit): split near a natural Vietnamese conjunction with 0 ms extra pause!
                let words = t.split(separator: " ").map(String.init)
                var startIdx = 0
                while startIdx < words.count {
                    let currentLimit = results.isEmpty ? safeFirstMax : safeMax
                    var endIdx = startIdx
                    var len = 0
                    while endIdx < words.count {
                        let wLen = words[endIdx].count + (endIdx > startIdx ? 1 : 0)
                        if endIdx > startIdx && len + wLen + 1 > currentLimit {
                            break
                        }
                        len += wLen
                        endIdx += 1
                    }
                    let isFinalPiece = (endIdx >= words.count)
                    if !isFinalPiece {
                        // Look backward in the second half of this piece for a natural conjunction boundary
                        let minCut = startIdx + max(3, (endIdx - startIdx) / 2)
                        var bestCut = endIdx
                        var probe = endIdx - 1
                        while probe >= minCut {
                            let low = words[probe].lowercased().trimmingCharacters(in: CharacterSet.letters.inverted)
                            if Self.naturalWrapConjunctions.contains(low) && (words.count - probe) >= 3 {
                                bestCut = probe
                                break
                            }
                            probe -= 1
                        }
                        endIdx = bestCut
                    }
                    let piece = words[startIdx..<endIdx].joined(separator: " ")
                    if Self.hasSpeakableContent(piece) {
                        let pieceFallback: Character = isFinalPiece ? terminalFallback : ","
                        let piecePause = isFinalPiece ? pauseMs : 0
                        results.append(SynthesisClauseItem(
                            clause: Self.ensureClauseTerminalPunctuation(piece, fallback: pieceFallback),
                            pauseMs: piecePause,
                            isDialogue: isDialogue,
                            isHeading: isHeading
                        ))
                    }
                    startIdx = endIdx
                }
            }

            let chars = Array(trimmedSpan)
            var i = 0
            var sentenceCommaCount = 0
            while i < chars.count {
                let ch = chars[i]

                // Ellipsis "...": ALWAYS honor as a distinct reflective hesitation (270ms) unless buffer is tiny (< 2 words)
                if ch == "." && i + 2 < chars.count && chars[i + 1] == "." && chars[i + 2] == "." {
                    i += 3
                    while i < chars.count && chars[i] == "." { i += 1 }
                    while i < chars.count && chars[i] == " " { i += 1 }
                    let isTail = i >= chars.count
                    if isTail {
                        buffer.append("...")
                        flushBuffer(pauseMs: max(270, endPauseMs))
                        sentenceCommaCount = 0
                    } else if Self.speakableWordCount(buffer) >= 2 {
                        buffer.append("...")
                        flushBuffer(pauseMs: 270)
                        sentenceCommaCount = 0
                    } else {
                        buffer.append(", ")
                    }
                    continue
                }

                buffer.append(ch)

                if ch == "!" || ch == "?" || ch == "." {
                    // Do not split at abbreviations like `Mr. Nam` or `Dr. Bình`
                    if ch == "." && i + 1 < chars.count && Self.endsWithAbbreviation(String(buffer.dropLast())) {
                        i += 1
                        continue
                    }
                    // Consume contiguous trailing punctuation (`!?`, `!!`, `..`) so lone marks never flush separately
                    while i + 1 < chars.count && (chars[i + 1] == "!" || chars[i + 1] == "?" || chars[i + 1] == ".") {
                        i += 1
                    }
                    let isTail = (i + 1 >= chars.count)
                    let stopPause = (ch == "!" || ch == "?") ? 225 : 205
                    if isTail {
                        flushBuffer(pauseMs: endPauseMs > 0 ? endPauseMs : stopPause)
                        sentenceCommaCount = 0
                    } else if Self.speakableWordCount(buffer) >= 1 {
                        // Look ahead: avoid leaving an orphaned 1-word fragment if it's purely non-alphanumeric
                        let restPreview = String(chars[(i + 1)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if Self.hasSpeakableContent(restPreview) {
                            flushBuffer(pauseMs: stopPause)
                            sentenceCommaCount = 0
                        }
                    }
                } else if ch == ";" || ch == ":" {
                    // Deterministic pause (150ms) on semicolon/colon whenever both sides have >= 3 words & >= 12 chars
                    var nextBoundary = i + 1
                    while nextBoundary < chars.count && !".!?;:,".contains(chars[nextBoundary]) {
                        nextBoundary += 1
                    }
                    let nextSeg = String(chars[(i + 1)..<nextBoundary]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let bufTrim = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !isHeading,
                       bufTrim.count >= 12, Self.speakableWordCount(bufTrim) >= 3,
                       nextSeg.count >= 12, Self.speakableWordCount(nextSeg) >= 3 {
                        flushBuffer(pauseMs: 150, terminalFallback: ",")
                        sentenceCommaCount += 1
                    }
                } else if ch == "," {
                    // Measure the full enclosing sentence (including already-flushed commas in this sentence) so VieNeu soft_attn never skips commas:
                    // Short 1-comma sentences (< 60 chars) stay 1 fluid arc; multi-comma (>= 2) or long (>= 60 chars)
                    // sentences split deterministically at `,` (115ms) whenever both sides have >= 3 words & >= 12 chars.
                    var k = i + 1
                    var remainingCommas = 0
                    while k < chars.count {
                        let c = chars[k]
                        if c == "." || c == "!" || c == "?" { break }
                        if c == "," || c == ";" || c == ":" { remainingCommas += 1 }
                        k += 1
                    }
                    let distToStop = k - (i + 1)
                    let commasBefore = buffer.dropLast().filter { $0 == "," || $0 == ";" || $0 == ":" }.count
                    let totalSentenceCommas = sentenceCommaCount + commasBefore + 1 + remainingCommas
                    let totalSentenceLen = buffer.count + distToStop

                    var nextBoundary = i + 1
                    while nextBoundary < chars.count && !".!?;:,".contains(chars[nextBoundary]) {
                        nextBoundary += 1
                    }
                    let nextSeg = String(chars[(i + 1)..<nextBoundary]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let bufTrim = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    let shouldDeterministicCommaSplit = (totalSentenceCommas >= 2) || (totalSentenceLen >= 60)
                    if !isHeading,
                       shouldDeterministicCommaSplit,
                       bufTrim.count >= 12, Self.speakableWordCount(bufTrim) >= 3,
                       nextSeg.count >= 12, Self.speakableWordCount(nextSeg) >= 3 {
                        flushBuffer(pauseMs: 115, terminalFallback: ",")
                        sentenceCommaCount += 1
                    }
                }
                i += 1
            }
            flushBuffer(pauseMs: endPauseMs, terminalFallback: ".")
        }

        // Split input into logical lines while tracking crisp Vietnamese podcast breaks (`\n` -> 145ms, `\n\n` -> 190ms, heading -> 260ms)
        let nsCleaned = cleaned as NSString
        var lineSegments: [(text: String, breakAfterMs: Int)] = []
        var lineStart = 0
        var scanIdx = 0
        while scanIdx < nsCleaned.length {
            if nsCleaned.character(at: scanIdx) == 10 { // '\n'
                let lineText = nsCleaned.substring(with: NSRange(location: lineStart, length: scanIdx - lineStart))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                var nlCount = 0
                while scanIdx < nsCleaned.length && nsCleaned.character(at: scanIdx) == 10 {
                    nlCount += 1
                    scanIdx += 1
                }
                if !lineText.isEmpty && Self.hasSpeakableContent(lineText) {
                    let isHeading = Self.isChapterOrSectionHeading(lineText)
                    let breakMs = isHeading ? 260 : (nlCount >= 2 ? 190 : 145)
                    lineSegments.append((lineText, breakMs))
                }
                lineStart = scanIdx
            } else {
                scanIdx += 1
            }
        }
        if lineStart < nsCleaned.length {
            let tail = nsCleaned.substring(from: lineStart).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty && Self.hasSpeakableContent(tail) {
                lineSegments.append((tail, trailingParagraphPauseMs))
            }
        } else if !lineSegments.isEmpty {
            lineSegments[lineSegments.count - 1].breakAfterMs = trailingParagraphPauseMs
        }

        for (lineIdx, lineSeg) in lineSegments.enumerated() {
            let isLastLine = (lineIdx == lineSegments.count - 1)
            let linePause = isLastLine ? trailingParagraphPauseMs : lineSeg.breakAfterMs
            let text = lineSeg.text
            let isHeading = Self.isChapterOrSectionHeading(text)
            let startsWithDialogueDash = text.hasPrefix("—") || text.hasPrefix("- ") || text.hasPrefix("– ")

            if dialogueModulation && !isHeading,
               let rx = Self.dialogueQuoteRegex {
                let nsLine = text as NSString
                let allMatches = rx.matches(in: text, range: NSRange(location: 0, length: nsLine.length))
                // Only split genuine spoken dialogue (>= 24 chars AND cleanly bounded by real punctuation or line start!)
                // NEVER chop unpunctuated inline quotes like `Cậu nghĩ thầm "hôm nay trời đẹp quá..." rồi bước đi` with a fake period!
                let substantiveMatches = allMatches.filter { m in
                    let inner = nsLine.substring(with: m.range).trimmingCharacters(in: Self.quoteEdgeTrimSet)
                    guard inner.count >= 24 && Self.hasSpeakableContent(inner) else { return false }
                    let beforeText = nsLine.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
                    let startsAtLine = beforeText.isEmpty
                    let precededByPunct = beforeText.last.map { ":,.;!?—-".contains($0) } ?? false
                    let innerEndsWithStop = inner.last.map { ".!?…".contains($0) } ?? false
                    return startsAtLine || precededByPunct || innerEndsWithStop
                }
                if !substantiveMatches.isEmpty {
                    var cursor = 0
                    for (mIdx, match) in substantiveMatches.enumerated() {
                        let isLastPart = (mIdx == substantiveMatches.count - 1) && (match.range.location + match.range.length >= nsLine.length)
                        if match.range.location > cursor {
                            let narr = nsLine.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            if !narr.isEmpty && Self.hasSpeakableContent(narr) {
                                let narrPause = (narr.last.map { ".!?".contains($0) } ?? false) ? 205 : 135
                                appendSpan(narr, isDialogue: false, isHeading: false, endPauseMs: narrPause)
                            }
                        }
                        let quoted = nsLine.substring(with: match.range)
                            .trimmingCharacters(in: Self.quoteEdgeTrimSet)
                        if !quoted.isEmpty && Self.hasSpeakableContent(quoted) {
                            let quoteEndPause: Int = isLastPart ? linePause : ((quoted.last.map { ".!?…".contains($0) } ?? false) ? 205 : 135)
                            appendSpan(quoted, isDialogue: true, isHeading: false, endPauseMs: quoteEndPause)
                        }
                        cursor = match.range.location + match.range.length
                    }
                    if cursor < nsLine.length {
                        let rest = nsLine.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !rest.isEmpty && Self.hasSpeakableContent(rest) {
                            appendSpan(rest, isDialogue: false, isHeading: false, endPauseMs: linePause)
                        }
                    }
                    continue
                }
            }

            let strippedLine = (startsWithDialogueDash
                ? text.trimmingCharacters(in: CharacterSet(charactersIn: "—–- "))
                : text)
                .replacingOccurrences(of: "\"", with: "")
                .replacingOccurrences(of: "“", with: "")
                .replacingOccurrences(of: "”", with: "")
                .replacingOccurrences(of: "«", with: "")
                .replacingOccurrences(of: "»", with: "")
                .replacingOccurrences(of: "「", with: "")
                .replacingOccurrences(of: "」", with: "")
            appendSpan(
                strippedLine,
                isDialogue: dialogueModulation && startsWithDialogueDash,
                isHeading: isHeading,
                endPauseMs: linePause
            )
        }

        // Guarantee final clause carries exact requested trailingParagraphPauseMs (0 when standalone/end of chapter)
        if !results.isEmpty && trailingParagraphPauseMs == 0 && lineSegments.count == 1 {
            let lastPause = results[results.count - 1].pauseMs
            if lastPause == 205 || lastPause == 225 || lastPause == 270 || lastPause == 115 || lastPause == 165 || lastPause == 140 {
                let lastClause = results[results.count - 1].clause
                if !lastClause.hasSuffix("!") && !lastClause.hasSuffix("?") && !lastClause.hasSuffix("...") {
                    results[results.count - 1].pauseMs = 0
                }
            }
        }
        return results
    }

    func splitIntoSynthesisClauses(
        _ raw: String,
        maxChars: Int = 220,
        firstClauseMaxChars: Int = 120
    ) -> [(clause: String, pauseMs: Int)] {
        splitIntoRichSynthesisClauses(
            raw,
            maxChars: maxChars,
            firstClauseMaxChars: firstClauseMaxChars,
            dialogueModulation: false,
            trailingParagraphPauseMs: 0
        ).map { ($0.clause, $0.pauseMs) }
    }

    // MARK: Syllable -> Espeak Vietnamese IPA

    func phonemize(_ rawText: String) -> String {
        let normalized = normalizeVietnameseText(rawText).lowercased()
        guard !normalized.isEmpty else { return "" }

        var tokens: [String] = []
        var currentWord = ""

        func flushWord() {
            guard !currentWord.isEmpty else { return }
            let ipa = phonemizeWord(currentWord)
            if !ipa.isEmpty {
                tokens.append(ipa)
            }
            currentWord = ""
        }

        for ch in normalized {
            if ch == "①" || ch == "②" || ch == "③" {
                flushWord()
                tokens.append(String(ch))
            } else if ch.isLetter {
                currentWord.append(ch)
            } else if ",.!?;:-…".contains(ch) {
                flushWord()
                let mappedPunct: String = (ch == ";" || ch == ":") ? "," : (ch == "…" ? "." : String(ch))
                if tokens.last != mappedPunct {
                    tokens.append(mappedPunct)
                }
            } else {
                // Any whitespace, bracket (`()`, `[]`, `【】`), slash (`/`), or symbol cleanly separates words (zero word fusion!)
                flushWord()
            }
        }
        flushWord()

        // Authentic Vietnamese `espeak-ng -v vi` clause-final ngang tone-7 cadence:
        // Before `,`, `.`, `!`, `?` (and at utterance end), the final stressed level-tone (`1`) syllable
        // resolves to broadcaster cadence tone `7` (except diphthong `ə1w` like `đâu/sâu/lâu/câu`),
        // skipping trailing unstressed function words (e.g. "... ngoài sân không?" -> `sˈə7n xˌo1ŋ?`).
        func applyClauseBoundaryTone7(before endExclusive: Int) {
            var idx = endExclusive - 1
            while idx >= 0 {
                let tok = tokens[idx]
                if tok.count == 1 && ",.!?-".contains(tok) {
                    return
                }
                if tok.contains("ˌ") {
                    idx -= 1
                    continue
                }
                if tok.contains("ˈ") && tok.contains("1") && !tok.contains("ə1w"),
                   let range = tok.range(of: "1") {
                    tokens[idx] = tok.replacingCharacters(in: range, with: "7")
                }
                return
            }
        }

        for i in tokens.indices {
            if tokens[i].count == 1 && ",.!?".contains(tokens[i]) {
                applyClauseBoundaryTone7(before: i)
            }
        }
        applyClauseBoundaryTone7(before: tokens.count)

        var out = ""
        for tok in tokens {
            if tok.count == 1 && ",.!?-".contains(tok) {
                out += tok
            } else {
                if !out.isEmpty && !out.hasSuffix(" ") && !out.hasSuffix("-") {
                    out += " "
                }
                out += tok
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Exact `sea-g2p` Vietnamese IPA phonemizer for VieNeu-TTS v3 Nano (24 kHz Flow-Matching):
    /// maps initial `r -> ɹ` and omits ngang level-tone digits (`1` / `7`) while preserving all 5 marked tones (`2`, `ɜ`, `4`, `5`, `6`) and stress marks.
    func phonemizeForVieNeu(_ rawText: String) -> String {
        let normalized = normalizeVietnameseText(rawText).lowercased()
        guard !normalized.isEmpty else { return "" }

        var tokens: [String] = []
        var currentWord = ""

        func flushWord() {
            guard !currentWord.isEmpty else { return }
            let ipa = phonemizeWord(currentWord, vieNeuMode: true)
            if !ipa.isEmpty {
                tokens.append(ipa)
            }
            currentWord = ""
        }

        for ch in normalized {
            if ch == "①" || ch == "②" || ch == "③" {
                flushWord()
                tokens.append(String(ch))
            } else if ch.isLetter {
                currentWord.append(ch)
            } else if ",.!?;:-…".contains(ch) {
                flushWord()
                let mappedPunct: String = (ch == ";" || ch == ":") ? "," : (ch == "…" ? "." : String(ch))
                if tokens.last != mappedPunct {
                    tokens.append(mappedPunct)
                }
            } else {
                // Any whitespace, bracket (`()`, `[]`, `【】`), slash (`/`), or symbol cleanly separates words (zero word fusion!)
                flushWord()
            }
        }
        flushWord()

        var out = ""
        for tok in tokens {
            if tok.count == 1 && ",.!?-".contains(tok) {
                out += tok
            } else {
                if !out.isEmpty && !out.hasSuffix(" ") && !out.hasSuffix("-") {
                    out += " "
                }
                out += tok
            }
        }
        var result = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if let last = result.last, !",.!?".contains(last) {
            result.append(".")
        }
        return result
    }

    private func phonemizeWord(_ word: String, vieNeuMode: Bool = false) -> String {
        let w = word.precomposedStringWithCanonicalMapping
        var rawIPA: String
        if let sp = special[w] {
            rawIPA = sp
        } else if let rh = rhymes[w] {
            rawIPA = rh
        } else {
            var matched: String? = nil
            for initPair in initials {
                if w.hasPrefix(initPair.grapheme) && w.count > initPair.grapheme.count {
                    let rem = String(w.dropFirst(initPair.grapheme.count))
                    if let rh = rhymes[rem] {
                        let effectiveInit = (vieNeuMode && initPair.grapheme == "r") ? "ɹ" : initPair.ipa
                        matched = effectiveInit + rh
                        break
                    }
                }
            }
            rawIPA = matched ?? fallbackPhonemizeLoanword(w)
        }
        if vieNeuMode {
            // sea-g2p uses ɹ for initial r (even on special-table words) and omits ngang tone markers 1 / 7,
            // EXCEPT diphthongs `ə1w` ("đâu/sâu/lâu/câu") and `e1w` ("kêu/nêu/bêu") where sea-g2p preserves `1`.
            if w.hasPrefix("r") && rawIPA.hasPrefix("z") {
                rawIPA = "ɹ" + String(rawIPA.dropFirst())
            }
            if rawIPA.contains("1") || rawIPA.contains("7") {
                let keepDiphthongTone1 = rawIPA.contains("ə1w") || rawIPA.contains("e1w")
                if keepDiphthongTone1 {
                    rawIPA = rawIPA.replacingOccurrences(of: "7", with: "")
                } else {
                    rawIPA = rawIPA.replacingOccurrences(of: "1", with: "").replacingOccurrences(of: "7", with: "")
                }
            }
            if Self.vieNeuFunctionWords.contains(w) && rawIPA.contains("ˈ") {
                return rawIPA.replacingOccurrences(of: "ˈ", with: "ˌ")
            }
            return rawIPA
        }
        if Self.functionWords.contains(w) && rawIPA.contains("ˈ") {
            return rawIPA.replacingOccurrences(of: "ˈ", with: "ˌ")
        }
        return rawIPA
    }

    private static let toneDecomposition: [Character: (base: Character, tone: String)] = [
        "à": ("a", "2"), "ả": ("a", "4"), "ã": ("a", "5"), "á": ("a", "ɜ"), "ạ": ("a", "6"),
        "ằ": ("ă", "2"), "ẳ": ("ă", "4"), "ẵ": ("ă", "5"), "ắ": ("ă", "ɜ"), "ặ": ("ă", "6"),
        "ầ": ("â", "2"), "ẩ": ("â", "4"), "ẫ": ("â", "5"), "ấ": ("â", "ɜ"), "ậ": ("â", "6"),
        "è": ("e", "2"), "ẻ": ("e", "4"), "ẽ": ("e", "5"), "é": ("e", "ɜ"), "ẹ": ("e", "6"),
        "ề": ("ê", "2"), "ể": ("ê", "4"), "ễ": ("ê", "5"), "ế": ("ê", "ɜ"), "ệ": ("ê", "6"),
        "ì": ("i", "2"), "ỉ": ("i", "4"), "ĩ": ("i", "5"), "í": ("i", "ɜ"), "ị": ("i", "6"),
        "ò": ("o", "2"), "ỏ": ("o", "4"), "õ": ("o", "5"), "ó": ("o", "ɜ"), "ọ": ("o", "6"),
        "ồ": ("ô", "2"), "ổ": ("ô", "4"), "ỗ": ("ô", "5"), "ố": ("ô", "ɜ"), "ộ": ("ô", "6"),
        "ờ": ("ơ", "2"), "ở": ("ơ", "4"), "ỡ": ("ơ", "5"), "ớ": ("ơ", "ɜ"), "ợ": ("ơ", "6"),
        "ù": ("u", "2"), "ủ": ("u", "4"), "ũ": ("u", "5"), "ú": ("u", "ɜ"), "ụ": ("u", "6"),
        "ừ": ("ư", "2"), "ử": ("ư", "4"), "ữ": ("ư", "5"), "ứ": ("ư", "ɜ"), "ự": ("ư", "6"),
        "ỳ": ("y", "2"), "ỷ": ("y", "4"), "ỹ": ("y", "5"), "ý": ("y", "ɜ"), "ỵ": ("y", "6")
    ]

    private func fallbackPhonemizeLoanword(_ word: String) -> String {
        var prefixIPA = ""
        var rest = word
        for initPair in initials {
            if rest.hasPrefix(initPair.grapheme) && rest.count > initPair.grapheme.count {
                prefixIPA = initPair.ipa
                rest.removeFirst(initPair.grapheme.count)
                break
            }
        }
        var detectedTone = "1"
        var plainChars: [Character] = []
        for ch in rest {
            if let dec = Self.toneDecomposition[ch] {
                plainChars.append(dec.base)
                detectedTone = dec.tone
            } else {
                plainChars.append(ch)
            }
        }
        let plain = String(plainChars)
        if let rh = rhymes[plain] {
            return prefixIPA + rh
        }

        var body = ""
        var stressedPlaced = false
        func stressMark() -> String {
            if !stressedPlaced {
                stressedPlaced = true
                return "ˈ"
            }
            return ""
        }
        var i = plainChars.startIndex
        while i < plainChars.endIndex {
            let remStr = String(plainChars[i...])
            if remStr.hasPrefix("ng") {
                body += "ŋ"
                i = plainChars.index(i, offsetBy: 2)
                continue
            } else if remStr.hasPrefix("nh") {
                body += "ɲ"
                i = plainChars.index(i, offsetBy: 2)
                continue
            } else if remStr.hasPrefix("ch") {
                body += "c"
                i = plainChars.index(i, offsetBy: 2)
                continue
            }
            let c = plainChars[i]
            switch c {
            case "a": body += "\(stressMark())aː"
            case "ă": body += "\(stressMark())a"
            case "â": body += "\(stressMark())ə"
            case "e": body += "\(stressMark())ɛ"
            case "ê": body += "\(stressMark())e"
            case "i", "y": body += "\(stressMark())i"
            case "o": body += "\(stressMark())ɔ"
            case "ô": body += "\(stressMark())o"
            case "ơ": body += "\(stressMark())əː"
            case "u": body += "\(stressMark())u"
            case "ư": body += "\(stressMark())ɨ"
            case "đ": body += "ɗ"
            case "c", "k", "q": body += "k"
            case "t": body += "t̪"
            case "d", "z": body += "z"
            case "r": body += "r"
            case "x", "s": body += "s"
            case "g": body += "ɣ"
            default:
                if "bmnlvhpfwj".contains(c) {
                    body.append(c)
                }
            }
            i = plainChars.index(after: i)
        }
        guard !body.isEmpty || !prefixIPA.isEmpty else { return "" }
        return prefixIPA + body + detectedTone
    }

    // MARK: Token Encoders (VieNeu v3 Nano & Piper/TTSVN VITS)

    func encodeForVieNeu(ipa: String) -> [Int] {
        guard !nanoVocab.isEmpty else { return [] }
        var ids: [Int] = [nanoBosID]
        for scalar in ipa.unicodeScalars {
            let key = String(scalar)
            if let id = nanoVocab[key] {
                ids.append(id)
            }
        }
        ids.append(nanoEosID)
        return ids
    }

    func encodeForTTSVN(ipa: String, phonemeIDMap: [String: [Int]]) -> [Int] {
        let pad = phonemeIDMap["_"] ?? [0]
        let bos = phonemeIDMap["^"] ?? [1]
        let eos = phonemeIDMap["$"] ?? [2]
        var ids: [Int] = []
        ids.append(contentsOf: bos)
        ids.append(contentsOf: pad)
        for scalar in ipa.unicodeScalars {
            let key = String(scalar)
            if let mapped = phonemeIDMap[key] {
                ids.append(contentsOf: mapped)
                ids.append(contentsOf: pad)
            } else if key == "ɜ", let alt = phonemeIDMap["3"] {
                ids.append(contentsOf: alt)
                ids.append(contentsOf: pad)
            }
        }
        ids.append(contentsOf: eos)
        return ids
    }
}

// MARK: - Thread-Safe Custom URL Scheme Handler (`meine-localai://`)

final class LocalONNXSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    static let scheme = "meine-localai"

    private let lock = NSLock()
    private var activeTaskIDs: Set<ObjectIdentifier> = []
    private let ioQueue = DispatchQueue(label: "app.meine.localai.scheme", qos: .userInitiated, attributes: .concurrent)

    private static let allowHeavyCoResidency: Bool = ProcessInfo.processInfo.physicalMemory >= 7_500_000_000

    static let runnerHTML: Data = Data("""
    <!doctype html>
    <html>
    <head><meta charset="utf-8"></head>
    <body>
    <script src="meine-localai://bundle/ort.wasm.min.js"></script>
    <script>
    (function() {
      const ALLOW_HEAVY_CORESIDENCY = \(allowHeavyCoResidency ? "true" : "false");
      window.__meineAllowHeavyCoResidency = ALLOW_HEAVY_CORESIDENCY;

      if (typeof ort !== 'undefined') {
        ort.env.wasm.wasmPaths = 'meine-localai://bundle/';
        ort.env.wasm.numThreads = 1;
        ort.env.wasm.simd = true;
        ort.env.logLevel = 'error';
      }

      const state = {
        activeHeavyKind: null,
        ttsvnVoiceID: null,
        ttsvnSession: null,
        vieneu: null,
        korva: null,
        sileroSession: null,
        senseVoiceSession: null,
        genderSession: null,
        ppocrSession: null,
        ppocrDetSession: null,
        demucsSession: null,
        comicDetSession: null
      };

      const sessOpts = {
        executionProviders: ['wasm'],
        graphOptimizationLevel: 'all',
        enableCpuMemArena: false,
        enableMemPattern: false
      };

      // VieNeu-TTS v3 Nano runs 16 flow-matching ODE steps (32 vector_estimator passes) per clause:
      // reusing its compact CPU arena + memory pattern avoids hundreds of WASM heap alloc/free stalls per sentence.
      const vieNeuSessOpts = {
        executionProviders: ['wasm'],
        graphOptimizationLevel: 'all',
        enableCpuMemArena: true,
        enableMemPattern: true
      };

      async function releaseSession(s) {
        if (s && typeof s.release === 'function') {
          try { await s.release(); } catch (_) {}
        }
      }

      async function releaseVieNeu() {
        if (!state.vieneu) return;
        await releaseSession(state.vieneu.sText);
        await releaseSession(state.vieneu.sDur);
        await releaseSession(state.vieneu.sVe);
        await releaseSession(state.vieneu.sDec);
        state.vieneu = null;
      }

      async function releaseKorva() {
        if (!state.korva) return;
        await releaseSession(state.korva.sDur);
        await releaseSession(state.korva.sText);
        await releaseSession(state.korva.sVe);
        await releaseSession(state.korva.sVoc);
        state.korva = null;
      }

      async function releaseDemucs() {
        if (!state.demucsSession) return;
        await releaseSession(state.demucsSession);
        state.demucsSession = null;
      }

      async function releaseComicDet() {
        if (!state.comicDetSession) return;
        await releaseSession(state.comicDetSession);
        state.comicDetSession = null;
      }

      async function switchHeavyKind(nextKind) {
        if (nextKind === 'ttsvn') {
          // TTSVN (~63MB) always stays co-resident with SenseVoice (~239MB) on all devices; release heavier TTS/Demucs engines
          await releaseVieNeu();
          await releaseKorva();
          if (!ALLOW_HEAVY_CORESIDENCY) {
            await releaseDemucs();
            await releaseComicDet();
          }
          state.activeHeavyKind = 'ttsvn';
          return;
        }
        if (nextKind === 'vieneu') {
          if (state.ttsvnSession) {
            await releaseSession(state.ttsvnSession);
            state.ttsvnSession = null;
            state.ttsvnVoiceID = null;
          }
          await releaseKorva();
          // On >= 7.5 GB RAM devices, sensevoice + vieneu stay co-resident; on < 7.5 GB, evict heavy peers to prevent Jetsam
          if (!ALLOW_HEAVY_CORESIDENCY) {
            if (state.senseVoiceSession) {
              await releaseSession(state.senseVoiceSession);
              state.senseVoiceSession = null;
            }
            await releaseDemucs();
            await releaseComicDet();
          }
          state.activeHeavyKind = 'vieneu';
          return;
        }
        if (nextKind === 'korva') {
          if (state.ttsvnSession) {
            await releaseSession(state.ttsvnSession);
            state.ttsvnSession = null;
            state.ttsvnVoiceID = null;
          }
          await releaseVieNeu();
          if (!ALLOW_HEAVY_CORESIDENCY) {
            if (state.senseVoiceSession) {
              await releaseSession(state.senseVoiceSession);
              state.senseVoiceSession = null;
            }
            await releaseDemucs();
            await releaseComicDet();
          }
          state.activeHeavyKind = 'korva';
          return;
        }
        if (nextKind === 'sensevoice') {
          if (!ALLOW_HEAVY_CORESIDENCY) {
            await releaseVieNeu();
            await releaseKorva();
            await releaseDemucs();
            await releaseComicDet();
          }
          state.activeHeavyKind = 'sensevoice';
          return;
        }
        if (nextKind === 'demucs') {
          if (!ALLOW_HEAVY_CORESIDENCY) {
            if (state.ttsvnSession) {
              await releaseSession(state.ttsvnSession);
              state.ttsvnSession = null;
              state.ttsvnVoiceID = null;
            }
            await releaseVieNeu();
            await releaseKorva();
            if (state.senseVoiceSession) {
              await releaseSession(state.senseVoiceSession);
              state.senseVoiceSession = null;
            }
            await releaseComicDet();
          }
          state.activeHeavyKind = 'demucs';
          return;
        }
        if (nextKind === 'comicdet') {
          if (!ALLOW_HEAVY_CORESIDENCY) {
            await releaseVieNeu();
            await releaseKorva();
            if (state.senseVoiceSession) {
              await releaseSession(state.senseVoiceSession);
              state.senseVoiceSession = null;
            }
            await releaseDemucs();
          }
          state.activeHeavyKind = 'comicdet';
          return;
        }
        state.activeHeavyKind = nextKind;
      }

      function floatToPCM16Base64(floatArr, fadeSamples, sampleRate) {
        const sr = sampleRate || 22050;
        const n = floatArr.length;
        if (n <= 0) return '';

        // 1. 1st-order DC-blocking high-pass filter (R = 0.995) removing DC bias clicks + measure true peak
        const buf = new Float32Array(n);
        let prevIn = 0.0;
        let prevOut = 0.0;
        let maxPeak = 0.0;
        for (let i = 0; i < n; i++) {
          let x = floatArr[i];
          if (!Number.isFinite(x)) x = 0.0;
          const y = x - prevIn + 0.995 * prevOut;
          prevIn = x;
          prevOut = y;
          buf[i] = y;
          const ay = y < 0 ? -y : y;
          if (ay > maxPeak) maxPeak = ay;
        }

        // 2. Pure linear true-peak headroom guard (0.000% THD — NEVER boosts RMS or waveshapes with tanh here;
        //    Swift performs the single clean broadcast loudness leveling pass without double saturation!)
        const scale = maxPeak > 0.94 ? (0.94 / maxPeak) : 1.0;

        // 3. Smooth raised-cosine (Hann) edge fades preventing buffer boundary clicks
        const pcm = new Int16Array(n);
        const fadeIn = Math.min(Math.max(fadeSamples || Math.floor(sr * 0.008), 48), Math.floor(n / 6));
        const fadeOut = Math.min(Math.max(Math.floor(sr * 0.014), fadeIn), Math.floor(n / 6));

        for (let i = 0; i < n; i++) {
          let v = buf[i] * scale;
          if (fadeIn > 0 && i < fadeIn) {
            v *= 0.5 * (1.0 - Math.cos(Math.PI * (i / fadeIn)));
          } else if (fadeOut > 0 && i >= n - fadeOut) {
            v *= 0.5 * (1.0 - Math.cos(Math.PI * ((n - 1 - i) / fadeOut)));
          }
          if (v > 0.995) v = 0.995;
          else if (v < -0.995) v = -0.995;
          pcm[i] = v < 0 ? Math.round(v * 32768) : Math.round(v * 32767);
        }
        const bytes = new Uint8Array(pcm.buffer);
        const chunk = 0x8000;
        const parts = [];
        for (let i = 0; i < bytes.length; i += chunk) {
          parts.push(String.fromCharCode.apply(null, bytes.subarray(i, i + chunk)));
        }
        return btoa(parts.join(''));
      }

      // Exact port of upstream KorvaTTS `audio_post.clean_tail`: removes detached trailing vocoder crackle bursts
      function cleanKorvaTail(wav, sr) {
        const frame = Math.max(64, Math.floor(0.01 * sr));
        const searchStart = Math.max(0, wav.length - Math.floor(0.75 * sr));
        const minGapSamples = Math.floor(0.12 * sr);
        let gapStart = -1;
        let run = 0;
        let best = -1;
        for (let i = searchStart; i + frame < wav.length; i += frame) {
          let sq = 0.0;
          for (let j = 0; j < frame; j++) {
            const v = wav[i + j];
            sq += v * v;
          }
          const rms = Math.sqrt(sq / frame);
          if (rms < 0.008) {
            if (run === 0) gapStart = i;
            run += frame;
          } else {
            if (run >= minGapSamples) best = gapStart;
            run = 0;
          }
        }
        if (run >= minGapSamples) best = gapStart;
        if (best >= 0) {
          const afterStart = best + minGapSamples;
          let peak = 0.0;
          for (let i = afterStart; i < wav.length; i++) {
            const a = wav[i] < 0 ? -wav[i] : wav[i];
            if (a > peak) peak = a;
          }
          const afterLen = wav.length - afterStart;
          if (peak < 0.05 || (afterLen <= Math.floor(0.35 * sr) && peak >= 0.40)) {
            const keepEnd = Math.min(wav.length, best + Math.floor(0.05 * sr));
            return wav.subarray(0, keepEnd);
          }
        }
        return wav;
      }

      function float32ToBase64(floatArr) {
        const bytes = new Uint8Array(floatArr.buffer, floatArr.byteOffset, floatArr.byteLength);
        const chunk = 0x8000;
        const parts = [];
        for (let i = 0; i < bytes.length; i += chunk) {
          parts.push(String.fromCharCode.apply(null, bytes.subarray(i, i + chunk)));
        }
        return btoa(parts.join(''));
      }

      function base64ToFloat32(b64) {
        const bin = atob(b64);
        const bytes = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
        return new Float32Array(bytes.buffer);
      }

      function flattenNestedFloats(node, out) {
        if (!Array.isArray(node)) {
          out.push(Number(node) || 0);
          return out;
        }
        for (let i = 0; i < node.length; i++) {
          const item = node[i];
          if (Array.isArray(item)) flattenNestedFloats(item, out);
          else out.push(Number(item) || 0);
        }
        return out;
      }

      function makeIntTensor(session, inputName, values, dims) {
        const meta = session.inputMetadata && session.inputMetadata[inputName];
        const dtype = meta && meta.type ? meta.type : 'int64';
        if (dtype === 'int32') {
          return new ort.Tensor('int32', Int32Array.from(values), dims);
        }
        const big = new BigInt64Array(values.length);
        for (let i = 0; i < values.length; i++) big[i] = BigInt(values[i]);
        return new ort.Tensor('int64', big, dims);
      }

      async function ensureVieNeu() {
        await switchHeavyKind('vieneu');
        if (state.vieneu) return state.vieneu;
        const [metaResp, voicesResp] = await Promise.all([
          fetch('meine-localai://bundle/nano_meta.json'),
          fetch('meine-localai://bundle/nano_voices.json')
        ]);
        const meta = await metaResp.json();
        const rawVoices = await voicesResp.json();
        const voices = rawVoices.presets ? rawVoices.presets : rawVoices;

        const base = 'meine-localai://models/vieneu-tts-v3-nano/';
        const sText = await ort.InferenceSession.create(base + 'text_encoder.onnx', vieNeuSessOpts);
        const sDur = await ort.InferenceSession.create(base + 'duration_predictor.onnx', vieNeuSessOpts);
        const sVe = await ort.InferenceSession.create(base + 'vector_estimator.onnx', vieNeuSessOpts);
        const sDec = await ort.InferenceSession.create(base + 'codec_decoder.onnx', vieNeuSessOpts);

        const nullSpk = Float32Array.from(meta.null_spk);
        const flatNullStyle = new Float32Array(50 * 256);
        for (let r = 0; r < 50; r++) {
          flatNullStyle.set(meta.null_style[r], r * 256);
        }
        const nullSpkTensor = new ort.Tensor('float32', nullSpk, [1, 192]);
        const nullStyleTensor = new ort.Tensor('float32', flatNullStyle, [1, 50, 256]);
        const nullIds = new BigInt64Array([BigInt(meta.bos_id || 1), BigInt(meta.eos_id || 2)]);
        const nullIdsTensor = new ort.Tensor('int64', nullIds, [1, 2]);
        const nullMaskTensor = new ort.Tensor('bool', new Uint8Array([1, 1]), [1, 2]);
        const nullTextOut = await sText.run({ ids: nullIdsTensor, style: nullStyleTensor });
        const nullCtxTensor = nullTextOut[sText.outputNames[0]];

        state.vieneu = {
          meta, voices, customVoices: {}, sText, sDur, sVe, sDec,
          nullSpkTensor, nullStyleTensor, nullMaskTensor, nullCtxTensor
        };
        return state.vieneu;
      }

      async function loadCustomVieNeuVoice(eng, voicePackID) {
        const safeID = String(voicePackID || '').replace(/[^a-zA-Z0-9_-]/g, '');
        if (!safeID) return null;
        if (eng.customVoices && eng.customVoices[safeID]) return eng.customVoices[safeID];
        const url = 'meine-localai://voices/' + encodeURIComponent(safeID) + '/vieneu_voice.json';
        const resp = await fetch(url);
        if (!resp.ok) return null;
        const parsed = await resp.json();
        if (!parsed || !Array.isArray(parsed.speaker_emb) || !Array.isArray(parsed.style)) return null;
        eng.customVoices[safeID] = parsed;
        return parsed;
      }

      async function ensureKorva() {
        await switchHeavyKind('korva');
        if (state.korva) return state.korva;
        const base = 'meine-localai://models/korva-tts-onnx/';
        const [cfgResp, idxResp] = await Promise.all([
          fetch(base + 'onnx/tts.json'),
          fetch(base + 'onnx/unicode_indexer.json')
        ]);
        if (!cfgResp.ok) throw new Error('Không đọc được korva-tts-onnx/onnx/tts.json');
        if (!idxResp.ok) throw new Error('Không đọc được korva-tts-onnx/onnx/unicode_indexer.json');
        const cfg = await cfgResp.json();
        const indexer = await idxResp.json();

        const sDur = await ort.InferenceSession.create(base + 'onnx/duration_predictor.onnx', sessOpts);
        const sText = await ort.InferenceSession.create(base + 'onnx/text_encoder.onnx', sessOpts);
        const sVe = await ort.InferenceSession.create(base + 'onnx/vector_estimator.onnx', sessOpts);
        const sVoc = await ort.InferenceSession.create(base + 'onnx/vocoder.onnx', sessOpts);

        state.korva = { cfg, indexer, sDur, sText, sVe, sVoc, styles: {} };
        return state.korva;
      }

      async function loadKorvaStyle(eng, voiceID) {
        const safeVoice = String(voiceID || 'ngoc_huyen').replace(/[^a-zA-Z0-9_-]/g, '') || 'ngoc_huyen';
        if (eng.styles[safeVoice]) return eng.styles[safeVoice];
        const url = 'meine-localai://models/korva-tts-onnx/voice_styles/' + encodeURIComponent(safeVoice) + '.json';
        const resp = await fetch(url);
        if (!resp.ok) throw new Error('Chưa tải giọng KorvaTTS: ' + safeVoice);
        const raw = await resp.json();
        const ttlNode = raw.style_ttl || raw.ttl;
        const dpNode = raw.style_dp || raw.dp;
        if (!ttlNode || !dpNode) throw new Error('Định dạng tệp giọng KorvaTTS không hợp lệ.');
        const ttlFlat = Float32Array.from(flattenNestedFloats(ttlNode.data || ttlNode, []));
        const dpFlat = Float32Array.from(flattenNestedFloats(dpNode.data || dpNode, []));
        const ttlDims = ttlNode.dims || [1, 50, 256];
        const dpDims = dpNode.dims || [1, 8, 16];
        const entry = {
          ttlTensor: new ort.Tensor('float32', ttlFlat, ttlDims),
          dpTensor: new ort.Tensor('float32', dpFlat, dpDims)
        };
        eng.styles[safeVoice] = entry;
        return entry;
      }

      window.MeineLocalAI = {
        runTTSVN: async function(payload) {
          await switchHeavyKind('ttsvn');
          const voiceID = payload.voiceID || '';
          const customURL = payload.modelURL || null;
          const cacheKey = customURL ? ('url:' + customURL) : ('ttsvn:' + voiceID);
          if (!state.ttsvnSession || state.ttsvnVoiceID !== cacheKey) {
            if (state.ttsvnSession) await releaseSession(state.ttsvnSession);
            const url = customURL || ('meine-localai://models/ttsvn-vi-starter/' + encodeURIComponent(voiceID) + '.onnx');
            state.ttsvnSession = await ort.InferenceSession.create(url, sessOpts);
            state.ttsvnVoiceID = cacheKey;
          }
          const sess = state.ttsvnSession;
          const ids = payload.ids;
          const L = ids.length;
          const bigIds = new BigInt64Array(L);
          for (let i = 0; i < L; i++) bigIds[i] = BigInt(ids[i]);

          const feeds = {
            input: new ort.Tensor('int64', bigIds, [1, L]),
            input_lengths: new ort.Tensor('int64', new BigInt64Array([BigInt(L)]), [1]),
            scales: new ort.Tensor('float32', new Float32Array([
              payload.noiseScale || 0.667,
              payload.lengthScale || 1.0,
              payload.noiseW || 0.8
            ]), [3])
          };
          if (sess.inputNames.indexOf('sid') !== -1) {
            const sidVal = Number.isFinite(payload.speakerID) ? Math.max(0, Math.round(payload.speakerID)) : 0;
            feeds.sid = new ort.Tensor('int64', new BigInt64Array([BigInt(sidVal)]), [1]);
          }
          const out = await sess.run(feeds);
          const wav = out[sess.outputNames[0]].data;
          const sr = payload.sampleRate || 22050;
          return { pcm16Base64: floatToPCM16Base64(wav, Math.floor(sr * 0.010), sr) };
        },

        runVieNeu: async function(payload) {
          const eng = await ensureVieNeu();
          let preset = null;
          if (payload.voicePackID) {
            preset = await loadCustomVieNeuVoice(eng, payload.voicePackID);
          }
          if (!preset) {
            const voiceKeys = Object.keys(eng.voices);
            preset = eng.voices[payload.voice];
            if (!preset) {
              const lower = (payload.voice || '').toLowerCase();
              for (let k of voiceKeys) {
                if (k.toLowerCase() === lower) { preset = eng.voices[k]; break; }
              }
            }
            if (!preset) preset = eng.voices[voiceKeys[0]];
          }

          if (!preset._spkTensor || !preset._styleTensor) {
            const spkArr = Float32Array.from(preset.speaker_emb);
            const styleArr = new Float32Array(50 * 256);
            if (Array.isArray(preset.style) && preset.style.length > 0) {
              if (Array.isArray(preset.style[0])) {
                const rows = Math.min(50, preset.style.length);
                for (let r = 0; r < rows; r++) {
                  const row = preset.style[r];
                  if (Array.isArray(row)) {
                    const cols = Math.min(256, row.length);
                    for (let c = 0; c < cols; c++) {
                      styleArr[r * 256 + c] = Number(row[c]) || 0.0;
                    }
                  }
                }
              } else {
                const nFlat = Math.min(50 * 256, preset.style.length);
                for (let k = 0; k < nFlat; k++) {
                  styleArr[k] = Number(preset.style[k]) || 0.0;
                }
              }
            }
            preset._spkTensor = new ort.Tensor('float32', spkArr, [1, 192]);
            preset._styleTensor = new ort.Tensor('float32', styleArr, [1, 50, 256]);
          }
          const spkTensor = preset._spkTensor;
          const styleTensor = preset._styleTensor;

          const ids = payload.ids;
          const L = ids.length;
          const bigIds = new BigInt64Array(L);
          const maskBytes = new Uint8Array(L);
          const padId = eng.meta.pad_id || 0;
          for (let i = 0; i < L; i++) {
            bigIds[i] = BigInt(ids[i]);
            maskBytes[i] = ids[i] !== padId ? 1 : 0;
          }
          const idsTensor = new ort.Tensor('int64', bigIds, [1, L]);
          const maskTensor = new ort.Tensor('bool', maskBytes, [1, L]);

          const textOut = await eng.sText.run({ ids: idsTensor, style: styleTensor });
          const ctxTensor = textOut[eng.sText.outputNames[0]];

          const durOut = await eng.sDur.run({ ctx: ctxTensor, ctx_mask: maskTensor, spk: spkTensor });
          const logSec = durOut[eng.sDur.outputNames[0]].data[0];
          const speed = Math.max(0.25, payload.speed || 1.0);
          const secs = Math.min(Math.exp(logSec) / speed, 15.0);
          const fps = eng.meta.flow_fps || 15.625;
          const T = Math.max(4, Math.round(secs * fps));

          const xLen = 144 * T;
          const x = new Float32Array(xLen);
          let seed = (1337 + L * 31 + (payload.seedOffset || 0)) >>> 0;
          function randUniform() {
            seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
            return (seed + 0.5) / 4294967296.0;
          }
          for (let i = 0; i < xLen; i += 2) {
            const u1 = Math.max(1e-7, randUniform());
            const u2 = randUniform();
            const mag = Math.sqrt(-2.0 * Math.log(u1));
            x[i] = mag * Math.cos(2.0 * Math.PI * u2);
            if (i + 1 < xLen) x[i + 1] = mag * Math.sin(2.0 * Math.PI * u2);
          }

          // Exact official VieNeu-TTS v3 Nano flow schedule with FULL CFG on all steps
          // (preserving final-step consonant articulation, vowel clarity, expressiveness & speaker lock!)
          const steps = payload.steps || (typeof preset.steps === 'number' ? preset.steps : 12);
          const cfg = (typeof preset.recommendedCfg === 'number' && !payload.forceCfg)
            ? preset.recommendedCfg
            : (payload.cfg !== undefined ? payload.cfg : 2.5);
          const sway = payload.sway !== undefined ? payload.sway : 0.0;
          const ts = new Float32Array(steps + 1);
          for (let k = 0; k <= steps; k++) {
            const u = k / steps;
            ts[k] = u + sway * (Math.cos(0.5 * Math.PI * u) - 1.0 + u);
          }
          const tBuf = new Float32Array(1);
          for (let step = 0; step < steps; step++) {
            const t0 = ts[step];
            const dt = ts[step + 1] - t0;
            tBuf[0] = t0;
            const xTensor = new ort.Tensor('float32', x, [1, 144, T]);
            const tTensor = new ort.Tensor('float32', tBuf, [1]);
            const vOut = await eng.sVe.run({
              x: xTensor, t: tTensor, ctx: ctxTensor, ctx_mask: maskTensor, spk: spkTensor, style: styleTensor
            });
            const v = vOut[eng.sVe.outputNames[0]].data;
            if (cfg > 0) {
              const vuOut = await eng.sVe.run({
                x: xTensor, t: tTensor,
                ctx: eng.nullCtxTensor, ctx_mask: eng.nullMaskTensor,
                spk: eng.nullSpkTensor, style: eng.nullStyleTensor
              });
              const vu = vuOut[eng.sVe.outputNames[0]].data;
              for (let j = 0; j < xLen; j++) {
                x[j] += dt * (vu[j] + cfg * (v[j] - vu[j]));
              }
            } else {
              for (let j = 0; j < xLen; j++) {
                x[j] += dt * v[j];
              }
            }
          }

          const decOut = await eng.sDec.run({ x: new ort.Tensor('float32', x, [1, 144, T]) });
          const wav = decOut[eng.sDec.outputNames[0]].data;
          return { pcm16Base64: floatToPCM16Base64(wav, 48, 24000) };
        },

        invalidateVieNeuVoiceCache: async function(payload) {
          if (state.vieneu && state.vieneu.customVoices) {
            const rawID = payload && payload.voicePackID ? String(payload.voicePackID).replace(/[^a-zA-Z0-9_-]/g, '') : '';
            if (rawID) {
              delete state.vieneu.customVoices[rawID];
            } else {
              state.vieneu.customVoices = {};
            }
          }
          return { ok: true };
        },

        runSileroVAD: async function(payload) {
          if (!state.sileroSession) {
            state.sileroSession = await ort.InferenceSession.create(
              'meine-localai://models/silero-vad-onnx/silero_vad.onnx', sessOpts
            );
          }
          const sess = state.sileroSession;
          const samples = base64ToFloat32(payload.pcmFloatBase64);
          let vadState = new Float32Array(2 * 1 * 128);
          let context = new Float32Array(64);
          const srMeta = sess.inputMetadata && sess.inputMetadata.sr;
          const srDims = (srMeta && srMeta.dimensions && srMeta.dimensions.length > 0) ? [1] : [];
          const srTensor = new ort.Tensor('int64', new BigInt64Array([16000n]), srDims);

          let maxProb = 0;
          let speechWindows = 0;
          let totalWindows = 0;
          const hop = 512;
          for (let off = 0; off + hop <= samples.length; off += hop) {
            const slice = samples.subarray(off, off + hop);
            const window576 = new Float32Array(64 + 512);
            window576.set(context, 0);
            window576.set(slice, 64);
            context.set(slice.subarray(512 - 64, 512));

            let out;
            try {
              out = await sess.run({
                input: new ort.Tensor('float32', window576, [1, 576]),
                state: new ort.Tensor('float32', vadState, [2, 1, 128]),
                sr: srTensor
              });
            } catch (_) {
              out = await sess.run({
                input: new ort.Tensor('float32', slice, [1, 512]),
                state: new ort.Tensor('float32', vadState, [2, 1, 128]),
                sr: srTensor
              });
            }
            const p = out[sess.outputNames[0]].data[0];
            vadState = Float32Array.from(out[sess.outputNames[1]].data);
            if (p > maxProb) maxProb = p;
            if (p >= 0.42) speechWindows++;
            totalWindows++;
          }
          const ratio = totalWindows > 0 ? (speechWindows / totalWindows) : 0;
          return {
            hasSpeech: maxProb >= 0.45 && speechWindows >= 1,
            speechRatio: ratio,
            maxProbability: maxProb
          };
        },

        runSenseVoice: async function(payload) {
          await switchHeavyKind('sensevoice');
          if (!state.senseVoiceSession) {
            state.senseVoiceSession = await ort.InferenceSession.create(
              'meine-localai://models/sensevoice-stt-int8/model.int8.onnx', sessOpts
            );
          }
          const sess = state.senseVoiceSession;
          const feats = base64ToFloat32(payload.lfrFloatBase64);
          const T = payload.numFrames;
          const names = sess.inputNames;
          const feeds = {};
          feeds[names[0]] = new ort.Tensor('float32', feats, [1, T, 560]);
          if (names.length > 1) feeds[names[1]] = makeIntTensor(sess, names[1], [T], [1]);
          if (names.length > 2) feeds[names[2]] = makeIntTensor(sess, names[2], [payload.langID || 0], [1]);
          if (names.length > 3) feeds[names[3]] = makeIntTensor(sess, names[3], [14], [1]);

          const out = await sess.run(feeds);
          const logitsTensor = out[sess.outputNames[0]];
          const logits = logitsTensor.data;
          const dims = logitsTensor.dims;
          const timeSteps = dims[1];
          const vocabSize = dims[2];

          const tokenIDs = [];
          let prev = -1;
          for (let t = 0; t < timeSteps; t++) {
            const base = t * vocabSize;
            let bestIdx = 0;
            let bestVal = logits[base];
            for (let v = 1; v < vocabSize; v++) {
              const val = logits[base + v];
              if (val > bestVal) { bestVal = val; bestIdx = v; }
            }
            if (bestIdx !== 0 && bestIdx !== prev) {
              tokenIDs.push(bestIdx);
            }
            prev = bestIdx;
          }
          return { tokenIDs: tokenIDs };
        },

        runVoiceGender: async function(payload) {
          if (!state.genderSession) {
            state.genderSession = await ort.InferenceSession.create(
              'meine-localai://models/voice-gender-q8/model_quantized.onnx', sessOpts
            );
          }
          const sess = state.genderSession;
          const samples = base64ToFloat32(payload.pcmFloatBase64);
          const feeds = {};
          feeds[sess.inputNames[0]] = new ort.Tensor('float32', samples, [1, samples.length]);
          const out = await sess.run(feeds);
          const logits = out[sess.outputNames[0]].data;
          const m = logits[0] || 0;
          const f = logits[1] || 0;
          const maxL = Math.max(m, f);
          const em = Math.exp(m - maxL);
          const ef = Math.exp(f - maxL);
          const pFemale = ef / (em + ef);
          return {
            isFemale: pFemale >= 0.5,
            confidence: pFemale >= 0.5 ? pFemale : (1.0 - pFemale)
          };
        },

        runPPOCRDet: async function(payload) {
          if (!state.ppocrDetSession) {
            state.ppocrDetSession = await ort.InferenceSession.create(
              'meine-localai://models/pp-ocrv6-onnx/small_det.onnx', sessOpts
            );
          }
          const sess = state.ppocrDetSession;
          const pixels = base64ToFloat32(payload.chwFloatBase64);
          const H = payload.height;
          const W = payload.width;
          const feeds = {};
          feeds[sess.inputNames[0]] = new ort.Tensor('float32', pixels, [1, 3, H, W]);
          const out = await sess.run(feeds);
          const mapTensor = out[sess.outputNames[0]];
          const prob = mapTensor.data;
          const thresh = payload.thresh || 0.30;
          const boxThresh = payload.boxThresh || 0.50;
          const unclipRatio = payload.unclipRatio || 1.50;

          const visited = new Uint8Array(H * W);
          const qx = new Int32Array(H * W);
          const qy = new Int32Array(H * W);
          const boxes = [];

          for (let y = 0; y < H; y++) {
            const rowOff = y * W;
            for (let x = 0; x < W; x++) {
              const idx = rowOff + x;
              if (visited[idx] || prob[idx] < thresh) continue;
              let head = 0, tail = 0;
              visited[idx] = 1;
              qx[tail] = x;
              qy[tail] = y;
              tail++;

              let minX = x, maxX = x, minY = y, maxY = y;
              let scoreSum = 0;
              while (head < tail) {
                const cx = qx[head];
                const cy = qy[head];
                head++;
                const pVal = prob[cy * W + cx];
                scoreSum += pVal;
                if (cx < minX) minX = cx;
                if (cx > maxX) maxX = cx;
                if (cy < minY) minY = cy;
                if (cy > maxY) maxY = cy;

                if (cx > 0) {
                  const ni = cy * W + (cx - 1);
                  if (!visited[ni] && prob[ni] >= thresh) { visited[ni] = 1; qx[tail] = cx - 1; qy[tail] = cy; tail++; }
                }
                if (cx + 1 < W) {
                  const ni = cy * W + (cx + 1);
                  if (!visited[ni] && prob[ni] >= thresh) { visited[ni] = 1; qx[tail] = cx + 1; qy[tail] = cy; tail++; }
                }
                if (cy > 0) {
                  const ni = (cy - 1) * W + cx;
                  if (!visited[ni] && prob[ni] >= thresh) { visited[ni] = 1; qx[tail] = cx; qy[tail] = cy - 1; tail++; }
                }
                if (cy + 1 < H) {
                  const ni = (cy + 1) * W + cx;
                  if (!visited[ni] && prob[ni] >= thresh) { visited[ni] = 1; qx[tail] = cx; qy[tail] = cy + 1; tail++; }
                }
              }

              const area = tail;
              if (area < 12) continue;
              const meanScore = scoreSum / area;
              if (meanScore < boxThresh) continue;

              const bw = (maxX - minX + 1);
              const bh = (maxY - minY + 1);
              if (bw < 4 || bh < 4) continue;
              const perim = 2.0 * (bw + bh);
              const dist = (area * unclipRatio) / Math.max(1.0, perim);
              const ux0 = Math.max(0, minX - dist);
              const uy0 = Math.max(0, minY - dist);
              const ux1 = Math.min(W, maxX + 1 + dist);
              const uy1 = Math.min(H, maxY + 1 + dist);
              boxes.push({ x0: ux0, y0: uy0, x1: ux1, y1: uy1, score: meanScore });
            }
          }
          boxes.sort(function(a, b) { return (a.y0 - b.y0) || (a.x0 - b.x0); });
          return { boxes: boxes.slice(0, 64) };
        },

        runPPOCRRec: async function(payload) {
          if (!state.ppocrSession) {
            state.ppocrSession = await ort.InferenceSession.create(
              'meine-localai://models/pp-ocrv6-onnx/tiny_rec.onnx', sessOpts
            );
          }
          const sess = state.ppocrSession;
          const pixels = base64ToFloat32(payload.chwFloatBase64);
          const W = payload.width;
          const feeds = {};
          feeds[sess.inputNames[0]] = new ort.Tensor('float32', pixels, [1, 3, 48, W]);
          const out = await sess.run(feeds);
          const predTensor = out[sess.outputNames[0]];
          const data = predTensor.data;
          const dims = predTensor.dims;
          const T = dims[1];
          const V = dims[2];

          const indices = [];
          let probSum = 0;
          let prev = -1;
          for (let t = 0; t < T; t++) {
            const base = t * V;
            let bestIdx = 0;
            let bestVal = data[base];
            for (let v = 1; v < V; v++) {
              const val = data[base + v];
              if (val > bestVal) { bestVal = val; bestIdx = v; }
            }
            if (bestIdx > 0 && bestIdx !== prev) {
              indices.push(bestIdx);
              probSum += Math.min(1.0, Math.max(0.0, bestVal));
            }
            prev = bestIdx;
          }
          return {
            indices: indices,
            confidence: indices.length > 0 ? (probSum / indices.length) : 0
          };
        },

        runKorvaTTS: async function(payload) {
          const eng = await ensureKorva();
          const style = await loadKorvaStyle(eng, payload.voice || 'ngoc_huyen');

          let rawText = String(payload.text || '').trim();
          if (!rawText) throw new Error('Nội dung văn bản trống.');
          // Exact port of upstream KorvaTTS `text_processor.normalize_text`
          rawText = rawText
            .normalize('NFKD')
            .replace(/[–‑—]/g, '-')
            .replace(/[“”]/g, '"')
            .replace(/[‘’´`]/g, "'")
            .replace(/[_\\[\\]|\\/#→←]/g, ' ')
            .replace(/[♥☆♡©\\\\]/g, '')
            .replace(/ ([,.!?;:'])/g, '$1')
            .replace(/\\s+/g, ' ')
            .trim();
          const lastCh = rawText.charAt(rawText.length - 1);
          if ('.!?;:,'.indexOf(lastCh) === -1) rawText += '.';
          const lang = String(payload.lang || 'vi').toLowerCase() === 'en' ? 'en' : 'vi';
          const tagged = '<' + lang + '>' + rawText + '</' + lang + '>';

          const tokenIds = [];
          const indexer = eng.indexer;
          const isArr = Array.isArray(indexer);
          for (const ch of tagged) {
            const cp = ch.codePointAt(0);
            let mapped = -1;
            if (isArr) {
              if (cp >= 0 && cp < indexer.length) mapped = indexer[cp];
            } else if (indexer) {
              if (indexer[cp] !== undefined) mapped = indexer[cp];
              else if (indexer[ch] !== undefined) mapped = indexer[ch];
            }
            if (typeof mapped === 'number' && mapped >= 0) {
              tokenIds.push(mapped);
            }
          }
          if (tokenIds.length === 0) {
            throw new Error('KorvaTTS không ánh xạ được ký tự đầu vào.');
          }

          const L = tokenIds.length;
          const textMaskArr = new Float32Array(L);
          textMaskArr.fill(1.0);
          const textMaskTensor = new ort.Tensor('float32', textMaskArr, [1, 1, L]);

          const dpOut = await eng.sDur.run({
            text_ids: makeIntTensor(eng.sDur, 'text_ids', tokenIds, [1, L]),
            style_dp: style.dpTensor,
            text_mask: textMaskTensor
          });
          const rawDur = dpOut[eng.sDur.outputNames[0]].data[0];
          const speed = Math.max(0.5, Math.min(2.0, payload.speed || 1.05));
          const dur = Math.max(0.15, Math.min(25.0, (Number.isFinite(rawDur) && rawDur > 0 ? rawDur : 1.0) / speed));

          const teOut = await eng.sText.run({
            text_ids: makeIntTensor(eng.sText, 'text_ids', tokenIds, [1, L]),
            style_ttl: style.ttlTensor,
            text_mask: textMaskTensor
          });
          const textEmbTensor = teOut[eng.sText.outputNames[0]];

          const ae = eng.cfg.ae || {};
          const ttl = eng.cfg.ttl || {};
          const sampleRate = ae.sample_rate || 44100;
          const baseChunkSize = ae.base_chunk_size || 512;
          const chunkCompress = ttl.chunk_compress_factor || 6;
          const rawLatentDim = ttl.latent_dim || 24;
          const chunkSize = baseChunkSize * chunkCompress;
          const latentDim = rawLatentDim * chunkCompress;
          const wavLen = Math.max(1, Math.floor(dur * sampleRate));
          const latentLen = Math.max(1, Math.ceil(wavLen / chunkSize));

          const latentMaskArr = new Float32Array(latentLen);
          latentMaskArr.fill(1.0);
          const latentMaskTensor = new ort.Tensor('float32', latentMaskArr, [1, 1, latentLen]);

          const xLen = latentDim * latentLen;
          let xt = new Float32Array(xLen);
          let seed = (202607 + L * 97) >>> 0;
          function randU() {
            seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
            return (seed + 0.5) / 4294967296.0;
          }
          for (let i = 0; i < xLen; i += 2) {
            const u1 = Math.max(1e-7, randU());
            const u2 = randU();
            const mag = Math.sqrt(-2.0 * Math.log(u1));
            xt[i] = mag * Math.cos(2.0 * Math.PI * u2);
            if (i + 1 < xLen) xt[i + 1] = mag * Math.sin(2.0 * Math.PI * u2);
          }
          for (let d = 0; d < latentDim; d++) {
            const rowOff = d * latentLen;
            for (let t = 0; t < latentLen; t++) {
              xt[rowOff + t] *= latentMaskArr[t];
            }
          }

          const totalSteps = Math.max(1, Math.min(32, Math.round(payload.totalSteps || 24)));
          const totalStepTensor = new ort.Tensor('float32', new Float32Array([totalSteps]), [1]);
          for (let step = 0; step < totalSteps; step++) {
            const curStepTensor = new ort.Tensor('float32', new Float32Array([step]), [1]);
            const veOut = await eng.sVe.run({
              noisy_latent: new ort.Tensor('float32', xt, [1, latentDim, latentLen]),
              text_emb: textEmbTensor,
              style_ttl: style.ttlTensor,
              text_mask: textMaskTensor,
              latent_mask: latentMaskTensor,
              current_step: curStepTensor,
              total_step: totalStepTensor
            });
            xt = Float32Array.from(veOut[eng.sVe.outputNames[0]].data);
          }

          const vocFeeds = {};
          vocFeeds[eng.sVoc.inputNames[0] || 'latent'] = new ort.Tensor('float32', xt, [1, latentDim, latentLen]);
          const vocOut = await eng.sVoc.run(vocFeeds);
          const fullWav = vocOut[eng.sVoc.outputNames[0]].data;
          const trimmedLen = Math.min(fullWav.length, Math.max(1, wavLen));
          const cleanedWav = cleanKorvaTail(fullWav.subarray(0, trimmedLen), sampleRate);
          return {
            pcm16Base64: floatToPCM16Base64(cleanedWav, Math.floor(sampleRate * 0.012), sampleRate),
            sampleRate: sampleRate
          };
        },

        runDemucsChunk: async function(payload) {
          await switchHeavyKind('demucs');
          if (!state.demucsSession) {
            state.demucsSession = await ort.InferenceSession.create(
              'meine-localai://models/htdemucs-ft-vocals-onnx/htdemucs_ft_vocals_fp16weights.onnx',
              sessOpts
            );
          }
          const sess = state.demucsSession;
          const segLen = payload.segmentLength || 343980;
          const expectedLen = 2 * segLen;
          const rawMix = base64ToFloat32(payload.mixFloatBase64);
          let mixBuf;
          if (rawMix.length === expectedLen) {
            mixBuf = rawMix;
          } else {
            mixBuf = new Float32Array(expectedLen);
            mixBuf.set(rawMix.subarray(0, Math.min(rawMix.length, expectedLen)), 0);
          }

          const feeds = {};
          feeds[sess.inputNames[0] || 'mix'] = new ort.Tensor('float32', mixBuf, [1, 2, segLen]);
          const out = await sess.run(feeds);
          const stemsTensor = out.stems || out[sess.outputNames[0]];
          const stemsData = stemsTensor.data;
          const dims = stemsTensor.dims || [];
          const vocalOffset = (dims.length === 4 && dims[1] >= 4) ? (3 * expectedLen) : 0;

          const vocals = new Float32Array(expectedLen);
          const instrumental = new Float32Array(expectedLen);
          for (let i = 0; i < expectedLen; i++) {
            let v = stemsData[vocalOffset + i];
            if (!Number.isFinite(v)) v = 0;
            vocals[i] = v;
            instrumental[i] = mixBuf[i] - v;
          }
          return {
            vocalsFloatBase64: float32ToBase64(vocals),
            instrumentalFloatBase64: float32ToBase64(instrumental)
          };
        },

        runComicTextDet: async function(payload) {
          await switchHeavyKind('comicdet');
          if (!state.comicDetSession) {
            state.comicDetSession = await ort.InferenceSession.create(
              'meine-localai://models/comic-text-detector-onnx/comictextdetector.onnx',
              sessOpts
            );
          }
          const sess = state.comicDetSession;
          const pixels = base64ToFloat32(payload.chwFloatBase64);
          const inputSize = payload.inputSize || 1024;
          const scaledW = payload.scaledWidth || inputSize;
          const scaledH = payload.scaledHeight || inputSize;
          const confThresh = payload.confThresh || 0.40;
          const iouThresh = payload.iouThresh || 0.35;

          const feeds = {};
          feeds[sess.inputNames[0]] = new ort.Tensor('float32', pixels, [1, 3, inputSize, inputSize]);
          const out = await sess.run(feeds);

          let blkTensor = out.blk || null;
          if (!blkTensor) {
            for (let k = 0; k < sess.outputNames.length; k++) {
              const cand = out[sess.outputNames[k]];
              if (cand && cand.dims && cand.dims.length === 3) {
                blkTensor = cand;
                break;
              }
            }
          }
          if (!blkTensor) blkTensor = out[sess.outputNames[0]];
          const data = blkTensor.data;
          const dims = blkTensor.dims || [];
          if (dims.length < 2) return { boxes: [] };

          let numAnchors = 0;
          let stride = 0;
          let transposed = false;
          if (dims.length === 3) {
            if (dims[2] >= 5 && dims[2] <= 64 && (dims[1] >= dims[2] || dims[1] < 5)) {
              numAnchors = dims[1];
              stride = dims[2];
            } else if (dims[1] >= 5 && dims[1] <= 64 && dims[2] > dims[1]) {
              numAnchors = dims[2];
              stride = dims[1];
              transposed = true;
            } else if (dims[2] >= 5) {
              numAnchors = dims[1];
              stride = dims[2];
            }
          } else if (dims.length === 2 && dims[1] >= 5) {
            numAnchors = dims[0];
            stride = dims[1];
          }
          if (numAnchors === 0 || stride < 5) return { boxes: [] };

          const cands = [];
          for (let i = 0; i < numAnchors; i++) {
            const objConf = transposed ? data[4 * numAnchors + i] : data[i * stride + 4];
            if (objConf < confThresh) continue;
            let score = objConf;
            if (stride > 5) {
              let maxCls = 0;
              for (let c = 5; c < stride; c++) {
                const cv = transposed ? data[c * numAnchors + i] : data[i * stride + c];
                if (cv > maxCls) maxCls = cv;
              }
              score = objConf * maxCls;
            }
            if (score < confThresh) continue;

            let cx = transposed ? data[0 * numAnchors + i] : data[i * stride + 0];
            let cy = transposed ? data[1 * numAnchors + i] : data[i * stride + 1];
            let bw = transposed ? data[2 * numAnchors + i] : data[i * stride + 2];
            let bh = transposed ? data[3 * numAnchors + i] : data[i * stride + 3];
            if (cx <= 1.5 && cy <= 1.5 && bw <= 1.5 && bh <= 1.5) {
              cx *= inputSize;
              cy *= inputSize;
              bw *= inputSize;
              bh *= inputSize;
            }
            const x0 = Math.max(0, Math.min(scaledW, cx - bw * 0.5));
            const y0 = Math.max(0, Math.min(scaledH, cy - bh * 0.5));
            const x1 = Math.max(0, Math.min(scaledW, cx + bw * 0.5));
            const y1 = Math.max(0, Math.min(scaledH, cy + bh * 0.5));
            if ((x1 - x0) < 6 || (y1 - y0) < 6) continue;
            cands.push({ x0, y0, x1, y1, score });
          }

          cands.sort(function(a, b) { return b.score - a.score; });
          const topCands = cands.slice(0, 500);
          const kept = [];
          for (let i = 0; i < topCands.length; i++) {
            const a = topCands[i];
            const areaA = (a.x1 - a.x0) * (a.y1 - a.y0);
            let suppressed = false;
            for (let j = 0; j < kept.length; j++) {
              const b = kept[j];
              const ix0 = Math.max(a.x0, b.x0);
              const iy0 = Math.max(a.y0, b.y0);
              const ix1 = Math.min(a.x1, b.x1);
              const iy1 = Math.min(a.y1, b.y1);
              if (ix1 > ix0 && iy1 > iy0) {
                const inter = (ix1 - ix0) * (iy1 - iy0);
                const areaB = (b.x1 - b.x0) * (b.y1 - b.y0);
                const iou = inter / Math.max(1e-6, areaA + areaB - inter);
                if (iou > iouThresh) {
                  suppressed = true;
                  break;
                }
              }
            }
            if (!suppressed) {
              kept.push(a);
              if (kept.length >= 80) break;
            }
          }

          const normBoxes = kept.map(function(b) {
            return {
              x: b.x0 / scaledW,
              y: b.y0 / scaledH,
              w: (b.x1 - b.x0) / scaledW,
              h: (b.y1 - b.y0) / scaledH,
              score: b.score
            };
          });
          return { boxes: normBoxes };
        }
      };
      window.__meineOrtReady = (typeof ort !== 'undefined');
    })();
    </script>
    </body>
    </html>
    """.utf8)

    private func registerTask(_ task: WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        lock.lock()
        activeTaskIDs.insert(id)
        lock.unlock()
    }

    private func unregisterTask(_ task: WKURLSchemeTask) -> Bool {
        let id = ObjectIdentifier(task)
        lock.lock()
        let existed = activeTaskIDs.remove(id) != nil
        lock.unlock()
        return existed
    }

    private func isTaskActive(_ task: WKURLSchemeTask) -> Bool {
        let id = ObjectIdentifier(task)
        lock.lock()
        let active = activeTaskIDs.contains(id)
        lock.unlock()
        return active
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        registerTask(urlSchemeTask)
        let host = (url.host ?? "").lowercased()
        let relPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if host == "app" {
            guard isTaskActive(urlSchemeTask) else { return }
            if let resp = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "text/html; charset=utf-8",
                    "Content-Length": "\(Self.runnerHTML.count)",
                    "Access-Control-Allow-Origin": "*"
                ]
            ) {
                urlSchemeTask.didReceive(resp)
            }
            urlSchemeTask.didReceive(Self.runnerHTML)
            if unregisterTask(urlSchemeTask) {
                urlSchemeTask.didFinish()
            }
            return
        }

        ioQueue.async { [weak self] in
            guard let self, self.isTaskActive(urlSchemeTask) else { return }
            let targetFileURL: URL?
            if host == "bundle" {
                if let bundleRoot = VietnameseIPAEngine.shared.runtimeBundleURL {
                    let direct = bundleRoot.appendingPathComponent(relPath)
                    if FileManager.default.fileExists(atPath: direct.path) {
                        targetFileURL = direct
                    } else if relPath.lowercased().hasPrefix("ort-wasm") && relPath.lowercased().hasSuffix(".wasm") {
                        targetFileURL = bundleRoot.appendingPathComponent("ort-wasm-simd.wasm")
                    } else {
                        targetFileURL = direct
                    }
                } else {
                    targetFileURL = nil
                }
            } else if host == "models" {
                let safeParts = relPath.split(separator: "/").map(String.init).filter { $0 != ".." && $0 != "." }
                if safeParts.count >= 2 {
                    var u = LocalAIModelManager.packDirectory(for: safeParts[0])
                    for p in safeParts.dropFirst() {
                        u.appendPathComponent(p)
                    }
                    targetFileURL = u
                } else {
                    targetFileURL = nil
                }
            } else if host == "voices" {
                let safeParts = relPath.split(separator: "/").map(String.init).filter { $0 != ".." && $0 != "." }
                if safeParts.count >= 2 {
                    var u = LocalAIModelManager.voicePackDirectory(for: safeParts[0])
                    for p in safeParts.dropFirst() {
                        u.appendPathComponent(p)
                    }
                    targetFileURL = u
                } else {
                    targetFileURL = nil
                }
            } else {
                targetFileURL = nil
            }

            guard let fileURL = targetFileURL,
                  let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
                  let fileSize = (attrs[.size] as? NSNumber)?.int64Value,
                  let handle = try? FileHandle(forReadingFrom: fileURL) else {
                if self.unregisterTask(urlSchemeTask) {
                    urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                }
                return
            }
            defer { try? handle.close() }

            let ext = fileURL.pathExtension.lowercased()
            let mime: String = {
                switch ext {
                case "wasm": return "application/wasm"
                case "js": return "application/javascript"
                case "json": return "application/json"
                default: return "application/octet-stream"
                }
            }()

            guard self.isTaskActive(urlSchemeTask) else { return }
            if let resp = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": mime,
                    "Content-Length": "\(fileSize)",
                    "Access-Control-Allow-Origin": "*"
                ]
            ) {
                urlSchemeTask.didReceive(resp)
            }

            let chunkSize = 2 * 1024 * 1024
            while self.isTaskActive(urlSchemeTask) {
                guard let chunk = try? handle.read(upToCount: chunkSize), !chunk.isEmpty else {
                    break
                }
                guard self.isTaskActive(urlSchemeTask) else { return }
                urlSchemeTask.didReceive(chunk)
            }

            if self.unregisterTask(urlSchemeTask) {
                urlSchemeTask.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        _ = unregisterTask(urlSchemeTask)
    }
}

// MARK: - Hidden WKWebView ONNX Runtime SIMD Bridge

@MainActor
private final class LocalONNXNavigationWaiter: NSObject, WKNavigationDelegate {
    private struct LoadWaiter {
        let id: UUID
        let cont: CheckedContinuation<Void, Error>
    }

    private var waiters: [LoadWaiter] = []
    private(set) var isLoaded = false
    var onResetRequired: (() -> Void)?

    func waitForLoad() async throws {
        if isLoaded { return }
        try Task.checkCancellation()
        let waiterID = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    cont.resume(throwing: CancellationError())
                    return
                }
                if isLoaded {
                    cont.resume()
                    return
                }
                waiters.append(LoadWaiter(id: waiterID, cont: cont))
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaiter(id: waiterID)
            }
        }
    }

    private func cancelWaiter(id: UUID) {
        guard let idx = waiters.firstIndex(where: { $0.id == id }) else { return }
        let removed = waiters.remove(at: idx)
        removed.cont.resume(throwing: CancellationError())
    }

    func reset() {
        isLoaded = false
        let pending = waiters
        waiters.removeAll()
        for w in pending {
            w.cont.resume(throwing: LocalAIRuntimeError.bridgeExecutionFailed("Bridge đã khởi động lại."))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        let pending = waiters
        waiters.removeAll()
        for w in pending { w.cont.resume() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoaded = false
        let pending = waiters
        waiters.removeAll()
        for w in pending { w.cont.resume(throwing: error) }
        onResetRequired?()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoaded = false
        let pending = waiters
        waiters.removeAll()
        for w in pending { w.cont.resume(throwing: error) }
        onResetRequired?()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        reset()
        onResetRequired?()
    }
}

private final class LocalAIRuntimeLeaseRegistry: @unchecked Sendable {
    static let shared = LocalAIRuntimeLeaseRegistry()
    private let lock = NSLock()
    private var owners: Set<String> = []

    func acquire(_ owner: String) {
        let key = owner.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        lock.lock()
        owners.insert(key)
        lock.unlock()
    }

    func release(_ owner: String) -> Bool {
        let key = owner.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        if !key.isEmpty {
            owners.remove(key)
        }
        let isEmpty = owners.isEmpty
        lock.unlock()
        return isEmpty
    }

    var hasActiveLeases: Bool {
        lock.lock()
        let active = !owners.isEmpty
        lock.unlock()
        return active
    }
}

@MainActor
private final class OneShotPingGate {
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func resolve(_ value: Bool) {
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(returning: value)
    }
}

@MainActor
final class LocalONNXRuntimeBridge {
    static let shared = LocalONNXRuntimeBridge()

    private struct QueuedBridgeJob {
        let id: UUID
        let priority: Int
        let cont: CheckedContinuation<Void, Error>
    }

    private var webView: WKWebView?
    private let schemeHandler = LocalONNXSchemeHandler()
    private let navWaiter = LocalONNXNavigationWaiter()
    private var idleTeardownTask: Task<Void, Never>?
    private var isExecutingJob = false
    /// 3-tier priority queue: `2` = foreground Clause 0 / active live STT, `1` = foreground remaining clauses, `0` = background lookahead prefetch
    private var waitingJobs: [QueuedBridgeJob] = []
    private nonisolated(unsafe) var memoryObserver: NSObjectProtocol?

    private init() {
        navWaiter.onResetRequired = { [weak self] in
            self?.discardWebViewForReset()
        }
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.isExecutingJob == false && !LocalAIRuntimeLeaseRegistry.shared.hasActiveLeases {
                    self?.teardownWebView()
                }
            }
        }
    }

    private func discardWebViewForReset() {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
    }

    func cancelIdleTeardown() {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
    }

    func armIdleTeardownIfIdle() {
        guard !isExecutingJob, !LocalAIRuntimeLeaseRegistry.shared.hasActiveLeases else { return }
        armIdleTeardown()
    }

    func teardownWebView() {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
        navWaiter.reset()
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
    }

    private func armIdleTeardown() {
        idleTeardownTask?.cancel()
        guard !LocalAIRuntimeLeaseRegistry.shared.hasActiveLeases else {
            idleTeardownTask = nil
            return
        }
        idleTeardownTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled,
                  let self,
                  !self.isExecutingJob,
                  !LocalAIRuntimeLeaseRegistry.shared.hasActiveLeases else { return }
            self.teardownWebView()
        }
    }

    private func ensureWebViewReady() async throws -> WKWebView {
        guard VietnameseIPAEngine.shared.runtimeBundleURL != nil else {
            throw LocalAIRuntimeError.bundleMissing
        }
        if let wv = webView, navWaiter.isLoaded {
            return wv
        }
        if webView == nil {
            guard let indexURL = URL(string: "\(LocalONNXSchemeHandler.scheme)://app/index.html") else {
                throw LocalAIRuntimeError.bridgeExecutionFailed("URL khởi chạy ONNX runtime không hợp lệ.")
            }
            let cfg = WKWebViewConfiguration()
            cfg.websiteDataStore = .nonPersistent()
            cfg.suppressesIncrementalRendering = true
            cfg.setURLSchemeHandler(schemeHandler, forURLScheme: LocalONNXSchemeHandler.scheme)
            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: cfg)
            wv.navigationDelegate = navWaiter
            navWaiter.reset()
            wv.load(URLRequest(url: indexURL))
            webView = wv
        }
        try await navWaiter.waitForLoad()
        guard let ready = webView else {
            throw LocalAIRuntimeError.bridgeExecutionFailed("Không khởi tạo được ONNX WebAssembly runtime.")
        }
        return ready
    }

    private func acquireExecutionSlot(priority: Int) async throws {
        let clampedPriority = max(0, min(2, priority))
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
        try Task.checkCancellation()
        if !isExecutingJob {
            isExecutingJob = true
            return
        }
        let jobID = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    cont.resume(throwing: CancellationError())
                    return
                }
                if !isExecutingJob {
                    isExecutingJob = true
                    cont.resume()
                    return
                }
                let job = QueuedBridgeJob(id: jobID, priority: clampedPriority, cont: cont)
                if let insertIdx = waitingJobs.firstIndex(where: { $0.priority < clampedPriority }) {
                    waitingJobs.insert(job, at: insertIdx)
                } else {
                    waitingJobs.append(job)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaitingJob(id: jobID)
            }
        }
    }

    private func cancelWaitingJob(id: UUID) {
        guard let idx = waitingJobs.firstIndex(where: { $0.id == id }) else { return }
        let removed = waitingJobs.remove(at: idx)
        removed.cont.resume(throwing: CancellationError())
    }

    private func releaseExecutionSlot() {
        if !waitingJobs.isEmpty {
            let next = waitingJobs.removeFirst()
            next.cont.resume()
        } else {
            isExecutingJob = false
            armIdleTeardown()
        }
    }

    /// Fast non-queued JS thread liveness probe (`window.__meineOrtReady === true`) bounded by `timeoutMs`.
    /// Never blocks behind `waitingJobs` and never deadlocks if iOS suspends WebContent in `.background`.
    func pingResponsive(timeoutMs: Int = 280) async -> Bool {
        guard VietnameseIPAEngine.shared.runtimeBundleURL != nil else { return false }
        let clampedMs = max(50, timeoutMs)
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let gate = OneShotPingGate(cont)
            let timeoutTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(clampedMs) * 1_000_000)
                gate.resolve(false)
            }
            Task { @MainActor [weak self] in
                guard let self else {
                    timeoutTask.cancel()
                    gate.resolve(false)
                    return
                }
                let wv: WKWebView
                if let existing = self.webView, self.navWaiter.isLoaded {
                    wv = existing
                } else {
                    guard let booted = try? await self.ensureWebViewReady() else {
                        timeoutTask.cancel()
                        gate.resolve(false)
                        return
                    }
                    wv = booted
                }
                wv.evaluateJavaScript("window.__meineOrtReady === true") { value, error in
                    timeoutTask.cancel()
                    let ok = (error == nil) && ((value as? Bool) == true || (value as? NSNumber)?.boolValue == true)
                    gate.resolve(ok)
                }
            }
        }
    }

    func executeMethod(_ method: String, payload: [String: Any], highPriority: Bool) async throws -> [String: Any] {
        try await executeMethod(method, payload: payload, priority: highPriority ? 2 : 0)
    }

    func executeMethod(_ method: String, payload: [String: Any], priority: Int) async throws -> [String: Any] {
        try await acquireExecutionSlot(priority: priority)
        defer {
            releaseExecutionSlot()
        }

        try Task.checkCancellation()
        let wv = try await ensureWebViewReady()
        let script = "return await window.MeineLocalAI[\(Self.jsQuoted(method))](payload);"
        do {
            let rawResult = try await wv.callAsyncJavaScript(
                script,
                arguments: ["payload": payload],
                in: nil,
                contentWorld: .page
            )
            guard let dict = rawResult as? [String: Any] else {
                throw LocalAIRuntimeError.bridgeExecutionFailed("Phản hồi ONNX không hợp lệ.")
            }
            return dict
        } catch {
            if !navWaiter.isLoaded || webView == nil {
                teardownWebView()
            }
            throw LocalAIRuntimeError.bridgeExecutionFailed(error.localizedDescription)
        }
    }

    @MainActor
    func invalidateVieNeuVoiceCache(voicePackID: String? = nil) async {
        guard let wv = webView, navWaiter.isLoaded else { return }
        let payload: [String: Any] = voicePackID.map { ["voicePackID": $0] } ?? [:]
        _ = try? await wv.callAsyncJavaScript(
            "return await window.MeineLocalAI.invalidateVieNeuVoiceCache(payload);",
            arguments: ["payload": payload],
            in: nil,
            contentWorld: .page
        )
    }

    private static func jsQuoted(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}

// MARK: - Unified On-Device Local AI Runtime Engine (TTS, VAD, STT, Gender, OCR)

final class LocalAIRuntimeEngine: @unchecked Sendable {
    static let shared = LocalAIRuntimeEngine()

    private let cacheLock = NSLock()
    private var ttsvnConfigCache: [String: TTSVNVoiceConfig] = [:]
    private var referenceVoiceSignatureCache: [String: ReferenceVoiceSignature] = [:]
    private var senseVoiceTokensCache: [Int: String]?
    private var senseVoiceCMVNCache: (negMean: [Float], invStddev: [Float])?
    private var ppocrCharDictCache: [String]?
    private var lastSenseVoiceUptime: TimeInterval = 0
    private let kaldiMelMatrix257x80: [Float]

    private struct TTSVNVoiceConfig: Sendable {
        let sampleRate: Int
        let noiseScale: Double
        let lengthScale: Double
        let noiseW: Double
        let phonemeIDMap: [String: [Int]]
    }

    private struct ReferenceVoiceSignature: Sendable {
        let medianF0Hz: Double
        let lowEnergyRatio: Double
        let highEnergyRatio: Double
    }

    private enum ResolvedLocalTTSEngine: Sendable {
        case vieNeu(voiceName: String)
        case ttsvn(voiceID: String, config: TTSVNVoiceConfig)
        case piperStudio(voiceID: String, speakerID: Int, config: TTSVNVoiceConfig)
        case korva(voice: String)
        case meineClone(pack: LocalAIVoicePack)
    }

    private init() {
        self.kaldiMelMatrix257x80 = Self.buildKaldiMelFilterbank(
            sampleRate: 16_000,
            fftSize: 512,
            numBins: 80,
            lowFreq: 20.0,
            highFreq: 8_000.0
        )
    }

    // MARK: 0. Session Leases & Background JS Liveness Probe

    func acquireRuntimeLease(owner: String) {
        LocalAIRuntimeLeaseRegistry.shared.acquire(owner)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                LocalONNXRuntimeBridge.shared.cancelIdleTeardown()
            }
        } else {
            Task { @MainActor in
                LocalONNXRuntimeBridge.shared.cancelIdleTeardown()
            }
        }
    }

    func releaseRuntimeLease(owner: String) {
        let isEmpty = LocalAIRuntimeLeaseRegistry.shared.release(owner)
        guard isEmpty else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                LocalONNXRuntimeBridge.shared.armIdleTeardownIfIdle()
            }
        } else {
            Task { @MainActor in
                LocalONNXRuntimeBridge.shared.armIdleTeardownIfIdle()
            }
        }
    }

    func isRuntimeResponsive(timeoutMs: Int = 280) async -> Bool {
        await LocalONNXRuntimeBridge.shared.pingResponsive(timeoutMs: timeoutMs)
    }

    // MARK: 1. On-Device Vietnamese TTS (`Giọng Meine`, `TTSVN` VITS 22.05kHz, `VieNeu-TTS v3 Nano` 24kHz & `KorvaTTS` 44.1kHz)

    func synthesizeTTS(
        text: String,
        modelID: String,
        voicePresetID: String?,
        speed: Double = 1.0,
        highPriority: Bool = true,
        dialogueModulation: Bool = true,
        trailingParagraphPauseMs: Int = 0
    ) async throws -> Data {
        let lowerModel = modelID.lowercased()
        let preferMeineClone = lowerModel.contains("meine-clone") || lowerModel.contains("meine-voices")
        let preferVieNeu = lowerModel.contains("vieneu")
        let preferKorva = lowerModel.contains("korva")
        let preferStudio = lowerModel.contains("studio5") || lowerModel.contains("piper-studio")
        return try await synthesizeTTS(
            text: text,
            voiceID: voicePresetID,
            preferVieNeu: preferVieNeu,
            speed: speed,
            pitch: 1.0,
            highPriority: highPriority,
            preferKorva: preferKorva,
            preferMeineClone: preferMeineClone,
            preferStudio: preferStudio,
            dialogueModulation: dialogueModulation,
            trailingParagraphPauseMs: trailingParagraphPauseMs
        )
    }

    func synthesizeTTS(
        text: String,
        voiceID: String?,
        preferVieNeu: Bool,
        speed: Double = 1.0,
        pitch: Double = 1.0,
        highPriority: Bool = true,
        preferKorva: Bool = false,
        preferMeineClone: Bool = false,
        preferStudio: Bool = false,
        dialogueModulation: Bool = true,
        trailingParagraphPauseMs: Int = 0
    ) async throws -> Data {
        guard VietnameseIPAEngine.hasSpeakableContent(text) else {
            throw LocalAIRuntimeError.emptyInput
        }

        let target = try await resolveLocalTTSEngine(
            voiceID: voiceID,
            preferVieNeu: preferVieNeu,
            preferKorva: preferKorva,
            preferMeineClone: preferMeineClone,
            preferStudio: preferStudio
        )
        let usesVieNeuLimits: Bool = {
            switch target {
            case .vieNeu, .meineClone: return true
            default: return false
            }
        }()
        let clauses = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            text,
            maxChars: usesVieNeuLimits ? 220 : 175,
            firstClauseMaxChars: usesVieNeuLimits ? 180 : 115,
            dialogueModulation: dialogueModulation,
            trailingParagraphPauseMs: trailingParagraphPauseMs
        )
        guard !clauses.isEmpty else {
            throw LocalAIRuntimeError.emptyInput
        }
        let clampedSpeed = max(0.5, min(2.0, speed))
        let safeTrailingPause = max(0, trailingParagraphPauseMs)

        func effectivePauseMs(for item: VietnameseIPAEngine.SynthesisClauseItem, index: Int, total: Int) -> Int {
            if index < total - 1 {
                return max(0, item.pauseMs)
            }
            return safeTrailingPause > 0 ? max(item.pauseMs, safeTrailingPause) : 0
        }

        switch target {
        case .vieNeu(let voiceName):
            var combinedPCM = Data()
            let sampleRate = 24_000
            let total = clauses.count
            for (idx, item) in clauses.enumerated() {
                try Task.checkCancellation()
                let ipa = VietnameseIPAEngine.shared.phonemizeForVieNeu(item.clause)
                let ids = VietnameseIPAEngine.shared.encodeForVieNeu(ipa: ipa)
                guard ids.count > 2 else { continue }
                let prosody = VietnameseIPAEngine.expressiveProsody(
                    for: item.clause,
                    isDialogue: item.isDialogue,
                    isHeading: item.isHeading
                )
                // Always keep VieNeu neural duration near native 1.0x so soft_attn never drops Vietnamese syllables;
                // user speed scaling is applied cleanly via AVAudioUnitTimePitch.
                let neuralSpeed = max(0.92, min(1.06, prosody.speedMultiplier))
                let jobPriority = highPriority ? 2 : 0
                let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                    "runVieNeu",
                    payload: [
                        "voice": voiceName,
                        "ids": ids,
                        "speed": neuralSpeed,
                        "steps": 12,
                        "cfg": 2.5,
                        "sway": 0.0,
                        "seedOffset": idx * 97
                    ],
                    priority: jobPriority
                )
                if let b64 = resp["pcm16Base64"] as? String,
                   let pcmChunk = Data(base64Encoded: b64),
                   pcmChunk.count >= 2 {
                    let rawFloat = Self.pcm16DataToFloatSamples(pcmChunk)
                    let polished = Self.polishSynthesizedClausePCM(
                        rawFloat,
                        sampleRate: sampleRate,
                        prosody: prosody,
                        userPitchMultiplier: pitch,
                        speed: clampedSpeed,
                        pauseMs: effectivePauseMs(for: item, index: idx, total: total),
                        hasInternalPunctuation: VietnameseIPAEngine.hasInternalPunctuation(in: item.clause),
                        offlineTimeStretchSpeed: clampedSpeed
                    )
                    combinedPCM.append(Self.floatSamplesToPCM16Data(polished))
                }
            }
            guard !combinedPCM.isEmpty else {
                throw LocalAIRuntimeError.bridgeExecutionFailed("VieNeu-TTS không tạo ra dữ liệu âm thanh.")
            }
            return Self.wrapPCM16MonoInWAV(pcmData: combinedPCM, sampleRate: sampleRate)

        case .ttsvn(let resolvedTTSVNID, let voiceCfg):
            var combinedPCM = Data()
            let total = clauses.count
            for (idx, item) in clauses.enumerated() {
                try Task.checkCancellation()
                let ipa = VietnameseIPAEngine.shared.phonemize(item.clause)
                let ids = VietnameseIPAEngine.shared.encodeForTTSVN(ipa: ipa, phonemeIDMap: voiceCfg.phonemeIDMap)
                guard ids.count > 3 else { continue }
                let prosody = VietnameseIPAEngine.expressiveProsody(
                    for: item.clause,
                    isDialogue: item.isDialogue,
                    isHeading: item.isHeading
                )
                let clauseLengthScale = voiceCfg.lengthScale / max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                let clauseNoiseScale = max(0.44, min(0.66, voiceCfg.noiseScale + prosody.noiseScaleDelta))
                let clauseNoiseW = max(0.66, min(0.84, voiceCfg.noiseW + prosody.noiseWDelta))
                let jobPriority = highPriority ? (idx == 0 ? 2 : 1) : 0
                let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                    "runTTSVN",
                    payload: [
                        "voiceID": resolvedTTSVNID,
                        "ids": ids,
                        "sampleRate": voiceCfg.sampleRate,
                        "noiseScale": clauseNoiseScale,
                        "lengthScale": clauseLengthScale,
                        "noiseW": clauseNoiseW
                    ],
                    priority: jobPriority
                )
                if let b64 = resp["pcm16Base64"] as? String,
                   let pcmChunk = Data(base64Encoded: b64),
                   pcmChunk.count >= 2 {
                    let rawFloat = Self.pcm16DataToFloatSamples(pcmChunk)
                    let polished = Self.polishSynthesizedClausePCM(
                        rawFloat,
                        sampleRate: voiceCfg.sampleRate,
                        prosody: prosody,
                        userPitchMultiplier: pitch,
                        speed: clampedSpeed,
                        pauseMs: effectivePauseMs(for: item, index: idx, total: total)
                    )
                    combinedPCM.append(Self.floatSamplesToPCM16Data(polished))
                }
            }
            guard !combinedPCM.isEmpty else {
                throw LocalAIRuntimeError.bridgeExecutionFailed("TTSVN không tạo ra dữ liệu âm thanh.")
            }
            return Self.wrapPCM16MonoInWAV(pcmData: combinedPCM, sampleRate: voiceCfg.sampleRate)

        case .piperStudio(let voiceID, let speakerID, let voiceCfg):
            var combinedPCM = Data()
            let modelURL = "\(LocalONNXSchemeHandler.scheme)://models/piper-vi-studio-5/vi_VN-csa-voice-piper-v3-medium.onnx"
            let total = clauses.count
            for (idx, item) in clauses.enumerated() {
                try Task.checkCancellation()
                let ipa = VietnameseIPAEngine.shared.phonemize(item.clause)
                let ids = VietnameseIPAEngine.shared.encodeForTTSVN(ipa: ipa, phonemeIDMap: voiceCfg.phonemeIDMap)
                guard ids.count > 3 else { continue }
                let prosody = VietnameseIPAEngine.expressiveProsody(
                    for: item.clause,
                    isDialogue: item.isDialogue,
                    isHeading: item.isHeading
                )
                let clauseLengthScale = voiceCfg.lengthScale / max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                let clauseNoiseScale = max(0.44, min(0.66, voiceCfg.noiseScale + prosody.noiseScaleDelta))
                let clauseNoiseW = max(0.66, min(0.84, voiceCfg.noiseW + prosody.noiseWDelta))
                let jobPriority = highPriority ? (idx == 0 ? 2 : 1) : 0
                let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                    "runTTSVN",
                    payload: [
                        "voiceID": "studio5:\(voiceID)",
                        "modelURL": modelURL,
                        "speakerID": speakerID,
                        "sampleRate": voiceCfg.sampleRate,
                        "ids": ids,
                        "noiseScale": clauseNoiseScale,
                        "lengthScale": clauseLengthScale,
                        "noiseW": clauseNoiseW
                    ],
                    priority: jobPriority
                )
                if let b64 = resp["pcm16Base64"] as? String,
                   let pcmChunk = Data(base64Encoded: b64),
                   pcmChunk.count >= 2 {
                    let rawFloat = Self.pcm16DataToFloatSamples(pcmChunk)
                    let polished = Self.polishSynthesizedClausePCM(
                        rawFloat,
                        sampleRate: voiceCfg.sampleRate,
                        prosody: prosody,
                        userPitchMultiplier: pitch,
                        speed: clampedSpeed,
                        pauseMs: effectivePauseMs(for: item, index: idx, total: total)
                    )
                    combinedPCM.append(Self.floatSamplesToPCM16Data(polished))
                }
            }
            guard !combinedPCM.isEmpty else {
                throw LocalAIRuntimeError.bridgeExecutionFailed("Giọng Studio 5 không tạo ra dữ liệu âm thanh.")
            }
            return Self.wrapPCM16MonoInWAV(pcmData: combinedPCM, sampleRate: voiceCfg.sampleRate)

        case .korva(let voiceName):
            var combinedPCM = Data()
            var sampleRate = 44_100
            let total = clauses.count
            for (idx, item) in clauses.enumerated() {
                try Task.checkCancellation()
                let prosody = VietnameseIPAEngine.expressiveProsody(
                    for: item.clause,
                    isDialogue: item.isDialogue,
                    isHeading: item.isHeading
                )
                let clauseSpeed = max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                let jobPriority = highPriority ? (idx == 0 ? 2 : 1) : 0
                let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                    "runKorvaTTS",
                    payload: [
                        "text": item.clause,
                        "voice": voiceName,
                        "lang": "vi",
                        "speed": clauseSpeed,
                        "totalSteps": 24
                    ],
                    priority: jobPriority
                )
                if let sr = (resp["sampleRate"] as? NSNumber)?.intValue, sr > 8_000 {
                    sampleRate = sr
                }
                if let b64 = resp["pcm16Base64"] as? String,
                   let pcmChunk = Data(base64Encoded: b64),
                   pcmChunk.count >= 2 {
                    let rawFloat = Self.pcm16DataToFloatSamples(pcmChunk)
                    let polished = Self.polishSynthesizedClausePCM(
                        rawFloat,
                        sampleRate: sampleRate,
                        prosody: prosody,
                        userPitchMultiplier: pitch,
                        speed: clampedSpeed,
                        pauseMs: effectivePauseMs(for: item, index: idx, total: total)
                    )
                    combinedPCM.append(Self.floatSamplesToPCM16Data(polished))
                }
            }
            guard !combinedPCM.isEmpty else {
                throw LocalAIRuntimeError.bridgeExecutionFailed("KorvaTTS không tạo ra dữ liệu âm thanh.")
            }
            return Self.wrapPCM16MonoInWAV(pcmData: combinedPCM, sampleRate: sampleRate)

        case .meineClone(let pack):
            // PRIMARY STUDIO PATH: When VieNeu-TTS v3 Nano (24kHz Flow-Matching) is installed and exact Kaldi
            // `vieneu_voice.json` exists, prefer it FIRST — delivers 24kHz authentic voice signature, rich natural emotion, and zero buzz.
            let vieNeuReady = await MainActor.run {
                LocalAIModelManager.shared.installedPackIDs.contains("vieneu-tts-v3-nano")
            }
            if vieNeuReady, await LocalAIModelManager.ensureVieNeuEmbeddingIfAvailable(for: pack) != nil {
                var combinedPCM = Data()
                let sampleRate = 24_000
                let total = clauses.count
                for (idx, item) in clauses.enumerated() {
                    try Task.checkCancellation()
                    let ipa = VietnameseIPAEngine.shared.phonemizeForVieNeu(item.clause)
                    let ids = VietnameseIPAEngine.shared.encodeForVieNeu(ipa: ipa)
                    guard ids.count > 2 else { continue }
                    let prosody = VietnameseIPAEngine.expressiveProsody(
                        for: item.clause,
                        isDialogue: item.isDialogue,
                        isHeading: item.isHeading
                    )
                    let neuralSpeed = max(0.92, min(1.06, prosody.speedMultiplier))
                    let jobPriority = highPriority ? 2 : 0
                    let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                        "runVieNeu",
                        payload: [
                            "voicePackID": pack.id,
                            "voice": pack.displayName,
                            "ids": ids,
                            "speed": neuralSpeed,
                            "steps": 12,
                            "cfg": 2.5,
                            "sway": 0.0,
                            "seedOffset": idx * 97
                        ],
                        priority: jobPriority
                    )
                    if let b64 = resp["pcm16Base64"] as? String,
                       let pcmChunk = Data(base64Encoded: b64),
                       pcmChunk.count >= 2 {
                        let rawFloat = Self.pcm16DataToFloatSamples(pcmChunk)
                        let polished = Self.polishSynthesizedClausePCM(
                            rawFloat,
                            sampleRate: sampleRate,
                            prosody: prosody,
                            userPitchMultiplier: pitch,
                            speed: clampedSpeed,
                            pauseMs: effectivePauseMs(for: item, index: idx, total: total),
                            hasInternalPunctuation: VietnameseIPAEngine.hasInternalPunctuation(in: item.clause),
                            offlineTimeStretchSpeed: clampedSpeed
                        )
                        combinedPCM.append(Self.floatSamplesToPCM16Data(polished))
                    }
                }
                if !combinedPCM.isEmpty {
                    return Self.wrapPCM16MonoInWAV(pcmData: combinedPCM, sampleRate: sampleRate)
                }
            }

            // STANDALONE STUDIO v5 PATH: Dedicated on-device VITS ONNX model (`meine_nang.onnx` / `meine_mua.onnx`)
            if let standalonePaths = await LocalAIModelManager.ensureStandaloneONNXIfAvailable(for: pack),
               let voiceCfg = try? loadPiperVoiceConfig(jsonURL: standalonePaths.json, cacheKey: "meine:\(pack.id)") {
                var combinedPCM = Data()
                let safePackID = pack.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pack.id
                let modelURL = "\(LocalONNXSchemeHandler.scheme)://voices/\(safePackID)/model.onnx"
                let total = clauses.count
                for (idx, item) in clauses.enumerated() {
                    try Task.checkCancellation()
                    let ipa = VietnameseIPAEngine.shared.phonemize(item.clause)
                    let ids = VietnameseIPAEngine.shared.encodeForTTSVN(ipa: ipa, phonemeIDMap: voiceCfg.phonemeIDMap)
                    guard ids.count > 3 else { continue }
                    let prosody = VietnameseIPAEngine.expressiveProsody(
                        for: item.clause,
                        isDialogue: item.isDialogue,
                        isHeading: item.isHeading
                    )
                    let clauseLengthScale = voiceCfg.lengthScale / max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                    let clauseNoiseScale = max(0.44, min(0.66, voiceCfg.noiseScale + prosody.noiseScaleDelta))
                    let clauseNoiseW = max(0.66, min(0.84, voiceCfg.noiseW + prosody.noiseWDelta))
                    let jobPriority = highPriority ? (idx == 0 ? 2 : 1) : 0
                    let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                        "runTTSVN",
                        payload: [
                            "voiceID": pack.id,
                            "modelURL": modelURL,
                            "sampleRate": voiceCfg.sampleRate,
                            "ids": ids,
                            "noiseScale": clauseNoiseScale,
                            "lengthScale": clauseLengthScale,
                            "noiseW": clauseNoiseW
                        ],
                        priority: jobPriority
                    )
                    if let b64 = resp["pcm16Base64"] as? String,
                       let pcmChunk = Data(base64Encoded: b64),
                       pcmChunk.count >= 2 {
                        let rawFloat = Self.pcm16DataToFloatSamples(pcmChunk)
                        let polished = Self.polishSynthesizedClausePCM(
                            rawFloat,
                            sampleRate: voiceCfg.sampleRate,
                            prosody: prosody,
                            userPitchMultiplier: pitch,
                            speed: clampedSpeed,
                            pauseMs: effectivePauseMs(for: item, index: idx, total: total)
                        )
                        combinedPCM.append(Self.floatSamplesToPCM16Data(polished))
                    }
                }
                guard !combinedPCM.isEmpty else {
                    throw LocalAIRuntimeError.bridgeExecutionFailed("Giọng Meine (\(pack.displayName)) không tạo ra dữ liệu âm thanh.")
                }
                return Self.wrapPCM16MonoInWAV(pcmData: combinedPCM, sampleRate: voiceCfg.sampleRate)
            }

            let signature = referenceVoiceSignature(for: pack)
            var combinedPCM = Data()
            var outputSampleRate = 24_000
            let total = clauses.count
            for (idx, item) in clauses.enumerated() {
                try Task.checkCancellation()
                let prosody = VietnameseIPAEngine.expressiveProsody(
                    for: item.clause,
                    isDialogue: item.isDialogue,
                    isHeading: item.isHeading
                )
                let clauseSpeed = max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                let base = try await synthesizeBaseClauseForMeineClone(
                    clause: item.clause,
                    pack: pack,
                    speed: clauseSpeed,
                    highPriority: highPriority && idx == 0
                )
                outputSampleRate = base.sampleRate
                let styled = Self.applyMeineCloneTimbre(
                    samples: base.samples,
                    sampleRate: base.sampleRate,
                    pack: pack,
                    signature: signature,
                    pitchMultiplier: pitch
                )
                let polished = Self.polishSynthesizedClausePCM(
                    styled,
                    sampleRate: base.sampleRate,
                    prosody: prosody,
                    userPitchMultiplier: 1.0,
                    speed: clampedSpeed,
                    pauseMs: effectivePauseMs(for: item, index: idx, total: total),
                    applyClarityDSP: false
                )
                combinedPCM.append(Self.floatSamplesToPCM16Data(polished))
            }
            guard !combinedPCM.isEmpty else {
                throw LocalAIRuntimeError.bridgeExecutionFailed("Giọng Meine (\(pack.displayName)) không tạo ra dữ liệu âm thanh.")
            }
            return Self.wrapPCM16MonoInWAV(pcmData: combinedPCM, sampleRate: outputSampleRate)
        }
    }

    /// Streams Clause 0 (`<= 90` chars) immediately in `~0.45–0.75s` at Priority 2 while Clauses `1..K` (`<= 145` chars) synthesize behind it.
    func synthesizeTTSClauseStream(
        text: String,
        modelID: String,
        voicePresetID: String?,
        speed: Double = 1.0,
        highPriority: Bool = true,
        dialogueModulation: Bool = true,
        trailingParagraphPauseMs: Int = 0
    ) -> AsyncThrowingStream<LocalTTSPCMClauseChunk, Error> {
        let lowerModel = modelID.lowercased()
        let preferMeineClone = lowerModel.contains("meine-clone") || lowerModel.contains("meine-voices")
        let preferVieNeu = lowerModel.contains("vieneu")
        let preferKorva = lowerModel.contains("korva")
        let preferStudio = lowerModel.contains("studio5") || lowerModel.contains("piper-studio")
        return synthesizeTTSClauseStream(
            text: text,
            voiceID: voicePresetID,
            preferVieNeu: preferVieNeu,
            speed: speed,
            pitch: 1.0,
            highPriority: highPriority,
            preferKorva: preferKorva,
            preferMeineClone: preferMeineClone,
            preferStudio: preferStudio,
            dialogueModulation: dialogueModulation,
            trailingParagraphPauseMs: trailingParagraphPauseMs
        )
    }

    func synthesizeTTSClauseStream(
        text: String,
        voiceID: String?,
        preferVieNeu: Bool,
        speed: Double = 1.0,
        pitch: Double = 1.0,
        highPriority: Bool = true,
        preferKorva: Bool = false,
        preferMeineClone: Bool = false,
        preferStudio: Bool = false,
        dialogueModulation: Bool = true,
        trailingParagraphPauseMs: Int = 0,
        priorityProvider: (@Sendable () -> Int)? = nil
    ) -> AsyncThrowingStream<LocalTTSPCMClauseChunk, Error> {
        return AsyncThrowingStream { continuation in
            let worker = Task {
                do {
                    guard VietnameseIPAEngine.hasSpeakableContent(text) else {
                        throw LocalAIRuntimeError.emptyInput
                    }

                    let target = try await self.resolveLocalTTSEngine(
                        voiceID: voiceID,
                        preferVieNeu: preferVieNeu,
                        preferKorva: preferKorva,
                        preferMeineClone: preferMeineClone,
                        preferStudio: preferStudio
                    )
                    let usesVieNeuLimits: Bool = {
                        switch target {
                        case .vieNeu, .meineClone: return true
                        default: return false
                        }
                    }()
                    let rawClauses = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
                        text,
                        maxChars: usesVieNeuLimits ? 220 : 175,
                        firstClauseMaxChars: usesVieNeuLimits ? 180 : 115,
                        dialogueModulation: dialogueModulation,
                        trailingParagraphPauseMs: trailingParagraphPauseMs
                    )
                    guard !rawClauses.isEmpty else {
                        throw LocalAIRuntimeError.emptyInput
                    }
                    let clampedSpeed = max(0.5, min(2.0, speed))
                    let safeTrailingPause = max(0, trailingParagraphPauseMs)

                    func effectivePauseMs(pauseMs: Int, index: Int, total: Int) -> Int {
                        if index < total - 1 {
                            return max(0, pauseMs)
                        }
                        return safeTrailingPause > 0 ? max(pauseMs, safeTrailingPause) : 0
                    }

                    func currentJobPriority() -> Int {
                        priorityProvider?() ?? (highPriority ? 2 : 0)
                    }

                    switch target {
                    case .vieNeu(let voiceName):
                        let sampleRate = 24_000
                        var prepared: [(ids: [Int], item: VietnameseIPAEngine.SynthesisClauseItem)] = []
                        prepared.reserveCapacity(rawClauses.count)
                        for item in rawClauses {
                            let ipa = VietnameseIPAEngine.shared.phonemizeForVieNeu(item.clause)
                            let ids = VietnameseIPAEngine.shared.encodeForVieNeu(ipa: ipa)
                            if ids.count > 2 {
                                prepared.append((ids, item))
                            }
                        }
                        guard !prepared.isEmpty else {
                            throw LocalAIRuntimeError.emptyInput
                        }
                        let total = prepared.count
                        for (idx, entry) in prepared.enumerated() {
                            try Task.checkCancellation()
                            let prosody = VietnameseIPAEngine.expressiveProsody(
                                for: entry.item.clause,
                                isDialogue: entry.item.isDialogue,
                                isHeading: entry.item.isHeading
                            )
                            // Keep VieNeu at clean native 1.0x prosody (live user playback speed is applied in hardware by LocalClauseStreamPlayer.AVAudioUnitTimePitch)
                            let neuralSpeed = max(0.92, min(1.06, prosody.speedMultiplier))
                            let jobPriority = currentJobPriority()
                            let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                                "runVieNeu",
                                payload: [
                                    "voice": voiceName,
                                    "ids": entry.ids,
                                    "speed": neuralSpeed,
                                    "steps": 12,
                                    "cfg": 2.5,
                                    "sway": 0.0,
                                    "seedOffset": idx * 97
                                ],
                                priority: jobPriority
                            )
                            try Task.checkCancellation()
                            guard let b64 = resp["pcm16Base64"] as? String,
                                  let pcmData = Data(base64Encoded: b64),
                                  pcmData.count >= 2 else {
                                throw LocalAIRuntimeError.bridgeExecutionFailed("VieNeu-TTS không tạo ra dữ liệu âm thanh.")
                            }
                            let rawFloat = Self.pcm16DataToFloatSamples(pcmData)
                            let polished = Self.polishSynthesizedClausePCM(
                                rawFloat,
                                sampleRate: sampleRate,
                                prosody: prosody,
                                userPitchMultiplier: pitch,
                                speed: clampedSpeed,
                                pauseMs: effectivePauseMs(pauseMs: entry.item.pauseMs, index: idx, total: total),
                                hasInternalPunctuation: VietnameseIPAEngine.hasInternalPunctuation(in: entry.item.clause)
                            )
                            continuation.yield(LocalTTSPCMClauseChunk(
                                pcmSamples: polished,
                                sampleRate: sampleRate,
                                clauseIndex: idx,
                                totalClauses: total
                            ))
                        }
                        continuation.finish()

                    case .ttsvn(let resolvedTTSVNID, let voiceCfg):
                        let sampleRate = voiceCfg.sampleRate
                        var prepared: [(ids: [Int], item: VietnameseIPAEngine.SynthesisClauseItem)] = []
                        prepared.reserveCapacity(rawClauses.count)
                        for item in rawClauses {
                            let ipa = VietnameseIPAEngine.shared.phonemize(item.clause)
                            let ids = VietnameseIPAEngine.shared.encodeForTTSVN(
                                ipa: ipa,
                                phonemeIDMap: voiceCfg.phonemeIDMap
                            )
                            if ids.count > 3 {
                                prepared.append((ids, item))
                            }
                        }
                        guard !prepared.isEmpty else {
                            throw LocalAIRuntimeError.emptyInput
                        }
                        let total = prepared.count
                        for (idx, entry) in prepared.enumerated() {
                            try Task.checkCancellation()
                            let prosody = VietnameseIPAEngine.expressiveProsody(
                                for: entry.item.clause,
                                isDialogue: entry.item.isDialogue,
                                isHeading: entry.item.isHeading
                            )
                            let clauseLengthScale = voiceCfg.lengthScale / max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                            let clauseNoiseScale = max(0.44, min(0.66, voiceCfg.noiseScale + prosody.noiseScaleDelta))
                            let clauseNoiseW = max(0.66, min(0.84, voiceCfg.noiseW + prosody.noiseWDelta))
                            let jobPriority = currentJobPriority()
                            let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                                "runTTSVN",
                                payload: [
                                    "voiceID": resolvedTTSVNID,
                                    "ids": entry.ids,
                                    "sampleRate": voiceCfg.sampleRate,
                                    "noiseScale": clauseNoiseScale,
                                    "lengthScale": clauseLengthScale,
                                    "noiseW": clauseNoiseW
                                ],
                                priority: jobPriority
                            )
                            try Task.checkCancellation()
                            guard let b64 = resp["pcm16Base64"] as? String,
                                  let pcmData = Data(base64Encoded: b64),
                                  pcmData.count >= 2 else {
                                throw LocalAIRuntimeError.bridgeExecutionFailed("TTSVN không tạo ra dữ liệu âm thanh.")
                            }
                            let rawFloat = Self.pcm16DataToFloatSamples(pcmData)
                            let polished = Self.polishSynthesizedClausePCM(
                                rawFloat,
                                sampleRate: sampleRate,
                                prosody: prosody,
                                userPitchMultiplier: pitch,
                                speed: clampedSpeed,
                                pauseMs: effectivePauseMs(pauseMs: entry.item.pauseMs, index: idx, total: total)
                            )
                            continuation.yield(LocalTTSPCMClauseChunk(
                                pcmSamples: polished,
                                sampleRate: sampleRate,
                                clauseIndex: idx,
                                totalClauses: total
                            ))
                        }
                        continuation.finish()

                    case .piperStudio(let voiceID, let speakerID, let voiceCfg):
                        let sampleRate = voiceCfg.sampleRate
                        let modelURL = "\(LocalONNXSchemeHandler.scheme)://models/piper-vi-studio-5/vi_VN-csa-voice-piper-v3-medium.onnx"
                        var prepared: [(ids: [Int], item: VietnameseIPAEngine.SynthesisClauseItem)] = []
                        prepared.reserveCapacity(rawClauses.count)
                        for item in rawClauses {
                            let ipa = VietnameseIPAEngine.shared.phonemize(item.clause)
                            let ids = VietnameseIPAEngine.shared.encodeForTTSVN(
                                ipa: ipa,
                                phonemeIDMap: voiceCfg.phonemeIDMap
                            )
                            if ids.count > 3 {
                                prepared.append((ids, item))
                            }
                        }
                        guard !prepared.isEmpty else {
                            throw LocalAIRuntimeError.emptyInput
                        }
                        let total = prepared.count
                        for (idx, entry) in prepared.enumerated() {
                            try Task.checkCancellation()
                            let prosody = VietnameseIPAEngine.expressiveProsody(
                                for: entry.item.clause,
                                isDialogue: entry.item.isDialogue,
                                isHeading: entry.item.isHeading
                            )
                            let clauseLengthScale = voiceCfg.lengthScale / max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                            let clauseNoiseScale = max(0.44, min(0.66, voiceCfg.noiseScale + prosody.noiseScaleDelta))
                            let clauseNoiseW = max(0.66, min(0.84, voiceCfg.noiseW + prosody.noiseWDelta))
                            let jobPriority = currentJobPriority()
                            let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                                "runTTSVN",
                                payload: [
                                    "voiceID": "studio5:\(voiceID)",
                                    "modelURL": modelURL,
                                    "speakerID": speakerID,
                                    "sampleRate": voiceCfg.sampleRate,
                                    "ids": entry.ids,
                                    "noiseScale": clauseNoiseScale,
                                    "lengthScale": clauseLengthScale,
                                    "noiseW": clauseNoiseW
                                ],
                                priority: jobPriority
                            )
                            try Task.checkCancellation()
                            guard let b64 = resp["pcm16Base64"] as? String,
                                  let pcmData = Data(base64Encoded: b64),
                                  pcmData.count >= 2 else {
                                throw LocalAIRuntimeError.bridgeExecutionFailed("Giọng Studio 5 không tạo ra dữ liệu âm thanh.")
                            }
                            let rawFloat = Self.pcm16DataToFloatSamples(pcmData)
                            let polished = Self.polishSynthesizedClausePCM(
                                rawFloat,
                                sampleRate: sampleRate,
                                prosody: prosody,
                                userPitchMultiplier: pitch,
                                speed: clampedSpeed,
                                pauseMs: effectivePauseMs(pauseMs: entry.item.pauseMs, index: idx, total: total)
                            )
                            continuation.yield(LocalTTSPCMClauseChunk(
                                pcmSamples: polished,
                                sampleRate: sampleRate,
                                clauseIndex: idx,
                                totalClauses: total
                            ))
                        }
                        continuation.finish()

                    case .korva(let voiceName):
                        let total = rawClauses.count
                        for (idx, item) in rawClauses.enumerated() {
                            try Task.checkCancellation()
                            let prosody = VietnameseIPAEngine.expressiveProsody(
                                for: item.clause,
                                isDialogue: item.isDialogue,
                                isHeading: item.isHeading
                            )
                            let clauseSpeed = max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                            let jobPriority = currentJobPriority()
                            let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                                "runKorvaTTS",
                                payload: [
                                    "text": item.clause,
                                    "voice": voiceName,
                                    "lang": "vi",
                                    "speed": clauseSpeed,
                                    "totalSteps": 24
                                ],
                                priority: jobPriority
                            )
                            try Task.checkCancellation()
                            guard let b64 = resp["pcm16Base64"] as? String,
                                  let pcmData = Data(base64Encoded: b64),
                                  pcmData.count >= 2 else {
                                throw LocalAIRuntimeError.bridgeExecutionFailed("KorvaTTS không tạo ra dữ liệu âm thanh.")
                            }
                            let sampleRate = ((resp["sampleRate"] as? NSNumber)?.intValue).flatMap { $0 > 8_000 ? $0 : nil } ?? 44_100
                            let rawFloat = Self.pcm16DataToFloatSamples(pcmData)
                            let polished = Self.polishSynthesizedClausePCM(
                                rawFloat,
                                sampleRate: sampleRate,
                                prosody: prosody,
                                userPitchMultiplier: pitch,
                                speed: clampedSpeed,
                                pauseMs: effectivePauseMs(pauseMs: item.pauseMs, index: idx, total: total)
                            )
                            continuation.yield(LocalTTSPCMClauseChunk(
                                pcmSamples: polished,
                                sampleRate: sampleRate,
                                clauseIndex: idx,
                                totalClauses: total
                            ))
                        }
                        continuation.finish()

                    case .meineClone(let pack):
                        // PRIMARY STUDIO PATH: Prefer VieNeu-TTS v3 Nano (24kHz Flow-Matching) whenever installed!
                        let vieNeuReady = await MainActor.run {
                            LocalAIModelManager.shared.installedPackIDs.contains("vieneu-tts-v3-nano")
                        }
                        if vieNeuReady, await LocalAIModelManager.ensureVieNeuEmbeddingIfAvailable(for: pack) != nil {
                            let sampleRate = 24_000
                            let prepared: [(ids: [Int], item: VietnameseIPAEngine.SynthesisClauseItem)] = rawClauses.compactMap { item in
                                let ipa = VietnameseIPAEngine.shared.phonemizeForVieNeu(item.clause)
                                let ids = VietnameseIPAEngine.shared.encodeForVieNeu(ipa: ipa)
                                return ids.count > 2 ? (ids: ids, item: item) : nil
                            }
                            if !prepared.isEmpty {
                                let total = prepared.count
                                for (idx, entry) in prepared.enumerated() {
                                    try Task.checkCancellation()
                                    let prosody = VietnameseIPAEngine.expressiveProsody(
                                        for: entry.item.clause,
                                        isDialogue: entry.item.isDialogue,
                                        isHeading: entry.item.isHeading
                                    )
                                    let neuralSpeed = max(0.92, min(1.06, prosody.speedMultiplier))
                                    let jobPriority = currentJobPriority()
                                    let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                                        "runVieNeu",
                                        payload: [
                                            "voicePackID": pack.id,
                                            "voice": pack.displayName,
                                            "ids": entry.ids,
                                            "speed": neuralSpeed,
                                            "steps": 12,
                                            "cfg": 2.5,
                                            "sway": 0.0,
                                            "seedOffset": idx * 97
                                        ],
                                        priority: jobPriority
                                    )
                                    try Task.checkCancellation()
                                    guard let b64 = resp["pcm16Base64"] as? String,
                                          let pcmData = Data(base64Encoded: b64),
                                          pcmData.count >= 2 else {
                                        throw LocalAIRuntimeError.bridgeExecutionFailed("Giọng Meine (\(pack.displayName)) không tạo ra dữ liệu âm thanh.")
                                    }
                                    let rawFloat = Self.pcm16DataToFloatSamples(pcmData)
                                    let polished = Self.polishSynthesizedClausePCM(
                                        rawFloat,
                                        sampleRate: sampleRate,
                                        prosody: prosody,
                                        userPitchMultiplier: pitch,
                                        speed: clampedSpeed,
                                        pauseMs: effectivePauseMs(pauseMs: entry.item.pauseMs, index: idx, total: total),
                                        hasInternalPunctuation: VietnameseIPAEngine.hasInternalPunctuation(in: entry.item.clause)
                                    )
                                    continuation.yield(LocalTTSPCMClauseChunk(
                                        pcmSamples: polished,
                                        sampleRate: sampleRate,
                                        clauseIndex: idx,
                                        totalClauses: total
                                    ))
                                }
                                continuation.finish()
                                return
                            }
                        }

                        // STANDALONE STUDIO v5 PATH: Dedicated on-device VITS ONNX model (`meine_nang.onnx` / `meine_mua.onnx`)
                        if let standalonePaths = await LocalAIModelManager.ensureStandaloneONNXIfAvailable(for: pack),
                           let voiceCfg = try? self.loadPiperVoiceConfig(jsonURL: standalonePaths.json, cacheKey: "meine:\(pack.id)") {
                            let sampleRate = voiceCfg.sampleRate
                            let safePackID = pack.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pack.id
                            let modelURL = "\(LocalONNXSchemeHandler.scheme)://voices/\(safePackID)/model.onnx"
                            var prepared: [(ids: [Int], item: VietnameseIPAEngine.SynthesisClauseItem)] = []
                            prepared.reserveCapacity(rawClauses.count)
                            for item in rawClauses {
                                let ipa = VietnameseIPAEngine.shared.phonemize(item.clause)
                                let ids = VietnameseIPAEngine.shared.encodeForTTSVN(
                                    ipa: ipa,
                                    phonemeIDMap: voiceCfg.phonemeIDMap
                                )
                                if ids.count > 3 {
                                    prepared.append((ids, item))
                                }
                            }
                            if !prepared.isEmpty {
                                let total = prepared.count
                                for (idx, entry) in prepared.enumerated() {
                                    try Task.checkCancellation()
                                    let prosody = VietnameseIPAEngine.expressiveProsody(
                                        for: entry.item.clause,
                                        isDialogue: entry.item.isDialogue,
                                        isHeading: entry.item.isHeading
                                    )
                                    let clauseLengthScale = voiceCfg.lengthScale / max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                                    let clauseNoiseScale = max(0.44, min(0.66, voiceCfg.noiseScale + prosody.noiseScaleDelta))
                                    let clauseNoiseW = max(0.66, min(0.84, voiceCfg.noiseW + prosody.noiseWDelta))
                                    let jobPriority = currentJobPriority()
                                    let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                                        "runTTSVN",
                                        payload: [
                                            "voiceID": pack.id,
                                            "modelURL": modelURL,
                                            "sampleRate": voiceCfg.sampleRate,
                                            "ids": entry.ids,
                                            "noiseScale": clauseNoiseScale,
                                            "lengthScale": clauseLengthScale,
                                            "noiseW": clauseNoiseW
                                        ],
                                        priority: jobPriority
                                    )
                                    try Task.checkCancellation()
                                    guard let b64 = resp["pcm16Base64"] as? String,
                                          let pcmData = Data(base64Encoded: b64),
                                          pcmData.count >= 2 else {
                                        throw LocalAIRuntimeError.bridgeExecutionFailed("Giọng Meine (\(pack.displayName)) không tạo ra dữ liệu âm thanh.")
                                    }
                                    let rawFloat = Self.pcm16DataToFloatSamples(pcmData)
                                    let polished = Self.polishSynthesizedClausePCM(
                                        rawFloat,
                                        sampleRate: sampleRate,
                                        prosody: prosody,
                                        userPitchMultiplier: pitch,
                                        speed: clampedSpeed,
                                        pauseMs: effectivePauseMs(pauseMs: entry.item.pauseMs, index: idx, total: total)
                                    )
                                    continuation.yield(LocalTTSPCMClauseChunk(
                                        pcmSamples: polished,
                                        sampleRate: sampleRate,
                                        clauseIndex: idx,
                                        totalClauses: total
                                    ))
                                }
                                continuation.finish()
                                return
                            }
                        }

                        let signature = self.referenceVoiceSignature(for: pack)
                        let total = rawClauses.count
                        for (idx, item) in rawClauses.enumerated() {
                            try Task.checkCancellation()
                            let prosody = VietnameseIPAEngine.expressiveProsody(
                                for: item.clause,
                                isDialogue: item.isDialogue,
                                isHeading: item.isHeading
                            )
                            let clauseSpeed = max(0.55, min(2.0, clampedSpeed * prosody.speedMultiplier))
                            let base = try await self.synthesizeBaseClauseForMeineClone(
                                clause: item.clause,
                                pack: pack,
                                speed: clauseSpeed,
                                highPriority: highPriority && idx == 0
                            )
                            try Task.checkCancellation()
                            let styled = Self.applyMeineCloneTimbre(
                                samples: base.samples,
                                sampleRate: base.sampleRate,
                                pack: pack,
                                signature: signature,
                                pitchMultiplier: pitch
                            )
                            let polished = Self.polishSynthesizedClausePCM(
                                styled,
                                sampleRate: base.sampleRate,
                                prosody: prosody,
                                userPitchMultiplier: 1.0,
                                speed: clampedSpeed,
                                pauseMs: effectivePauseMs(pauseMs: item.pauseMs, index: idx, total: total),
                                applyClarityDSP: false
                            )
                            continuation.yield(LocalTTSPCMClauseChunk(
                                pcmSamples: polished,
                                sampleRate: base.sampleRate,
                                clauseIndex: idx,
                                totalClauses: total
                            ))
                        }
                        continuation.finish()
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in
                worker.cancel()
            }
        }
    }

    private func resolveLocalTTSEngine(
        voiceID: String?,
        preferVieNeu: Bool,
        preferKorva: Bool = false,
        preferMeineClone: Bool = false,
        preferStudio: Bool = false
    ) async throws -> ResolvedLocalTTSEngine {
        let snapshot = await MainActor.run {
            let mgr = LocalAIModelManager.shared
            return (
                vieNeuInstalled: mgr.installedPackIDs.contains("vieneu-tts-v3-nano"),
                korvaInstalled: mgr.installedPackIDs.contains("korva-tts-onnx"),
                studio5Installed: mgr.installedPackIDs.contains("piper-vi-studio-5"),
                installedKorvaVoices: mgr.installedKorvaVoiceIDs,
                installedTTSVN: mgr.installedTTSVNVoiceIDs,
                installedVoicePacks: mgr.installedVoicePackIDs,
                selectedVoicePackID: mgr.selectedCustomVoicePackID,
                allVoicePacks: mgr.allAvailableVoicePacks,
                defaultVoice: mgr.preferredLocalTTSVoice
            )
        }
        let vieNeuInstalled = snapshot.vieNeuInstalled
        let korvaInstalled = snapshot.korvaInstalled
        let studio5Installed = snapshot.studio5Installed
        let installedKorvaVoices = snapshot.installedKorvaVoices
        let installedTTSVN = snapshot.installedTTSVN
        let installedVoicePacks = snapshot.installedVoicePacks
        let allVoicePacks = snapshot.allVoicePacks
        let defaultVoice = snapshot.defaultVoice

        let requestedRaw: String = {
            if let trimmed = voiceID?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
            return defaultVoice
        }()

        // 1. Giọng Meine (Nắng, Mưa, or user-imported cloned voice packs)
        let requestedMeineID = LocalAIModelCatalog.canonicalMeineVoicePackID(
            for: requestedRaw,
            extraPacks: allVoicePacks
        )
        let resolvedMeinePack: LocalAIVoicePack? = {
            if let reqID = requestedMeineID,
               installedVoicePacks.contains(reqID) || LocalAIModelManager.isVoicePackInstalledOnDisk(reqID),
               let pack = allVoicePacks.first(where: { $0.id == reqID }) {
                return pack
            }
            if preferMeineClone {
                if let selID = snapshot.selectedVoicePackID,
                   installedVoicePacks.contains(selID) || LocalAIModelManager.isVoicePackInstalledOnDisk(selID),
                   let pack = allVoicePacks.first(where: { $0.id == selID }) {
                    return pack
                }
                if let firstInstalled = allVoicePacks.first(where: {
                    installedVoicePacks.contains($0.id) || LocalAIModelManager.isVoicePackInstalledOnDisk($0.id)
                }) {
                    return firstInstalled
                }
            }
            return nil
        }()
        if let pack = resolvedMeinePack, (preferMeineClone || requestedMeineID != nil) {
            return .meineClone(pack: pack)
        }

        // 2. Vietnamese Studio 5 (257h BigVGAN-Snake multi-speaker Piper pack)
        let requestedStudio = LocalAIModelCatalog.canonicalStudio5Voice(for: requestedRaw)
        if studio5Installed, (preferStudio || requestedStudio != nil) {
            let chosen = requestedStudio
                ?? LocalAIModelCatalog.canonicalStudio5Voice(for: defaultVoice)
                ?? LocalAIModelCatalog.studio5Voices[0]
            let cfg = try loadPiperStudio5Config()
            return .piperStudio(voiceID: chosen.id, speakerID: chosen.speakerID, config: cfg)
        }

        let senseVoiceRecentlyActive: Bool = {
            cacheLock.lock()
            let last = lastSenseVoiceUptime
            cacheLock.unlock()
            guard last > 0 else { return false }
            return (ProcessInfo.processInfo.systemUptime - last) < 18.0
        }()
        let avoidVieNeuThrashing = ProcessInfo.processInfo.physicalMemory < 7_500_000_000
            && senseVoiceRecentlyActive
            && (!installedTTSVN.isEmpty || studio5Installed)

        let requestedKorvaID = LocalAIModelCatalog.canonicalKorvaVoiceID(for: requestedRaw)
        let useKorva: Bool = {
            guard korvaInstalled else { return false }
            if preferKorva || requestedKorvaID != nil { return true }
            if avoidVieNeuThrashing { return false }
            if installedTTSVN.isEmpty && !vieNeuInstalled && !studio5Installed { return true }
            return false
        }()

        if useKorva {
            let resolvedKorvaVoice: String = {
                if let req = requestedKorvaID, installedKorvaVoices.contains(req) {
                    return req
                }
                if let def = LocalAIModelCatalog.canonicalKorvaVoiceID(for: defaultVoice),
                   installedKorvaVoices.contains(def) {
                    return def
                }
                if installedKorvaVoices.contains("ngoc_huyen") {
                    return "ngoc_huyen"
                }
                return installedKorvaVoices.sorted().first ?? "ngoc_huyen"
            }()
            return .korva(voice: resolvedKorvaVoice)
        }

        let useVieNeu: Bool = {
            if avoidVieNeuThrashing { return false }
            if preferVieNeu && vieNeuInstalled { return true }
            if LocalAIModelCatalog.canonicalVieNeuVoiceName(for: requestedRaw) != nil && vieNeuInstalled {
                return true
            }
            if installedTTSVN.isEmpty && !studio5Installed && vieNeuInstalled { return true }
            return false
        }()

        if useVieNeu {
            let voiceName = LocalAIModelCatalog.canonicalVieNeuVoiceName(for: requestedRaw)
                ?? LocalAIModelCatalog.vieNeuNanoVoices[0]
            return .vieNeu(voiceName: voiceName)
        }

        let resolvedTTSVNID: String = {
            if let canonical = LocalAIModelCatalog.canonicalTTSVNVoiceID(for: requestedRaw),
               installedTTSVN.contains(canonical) {
                return canonical
            }
            if let canonical = LocalAIModelCatalog.canonicalTTSVNVoiceID(for: defaultVoice),
               installedTTSVN.contains(canonical) {
                return canonical
            }
            if installedTTSVN.contains("viet_thao") { return "viet_thao" }
            return installedTTSVN.sorted().first ?? ""
        }()

        if !resolvedTTSVNID.isEmpty {
            let cfg = try loadTTSVNConfig(voiceID: resolvedTTSVNID)
            return .ttsvn(voiceID: resolvedTTSVNID, config: cfg)
        }

        if studio5Installed {
            let chosen = LocalAIModelCatalog.canonicalStudio5Voice(for: defaultVoice)
                ?? LocalAIModelCatalog.studio5Voices[0]
            let cfg = try loadPiperStudio5Config()
            return .piperStudio(voiceID: chosen.id, speakerID: chosen.speakerID, config: cfg)
        }

        // Last resort: if user installed ANY Giọng Meine pack (Nắng / Mưa / custom), use it immediately!
        if let fallbackPack = allVoicePacks.first(where: {
            installedVoicePacks.contains($0.id) || LocalAIModelManager.isVoicePackInstalledOnDisk($0.id)
        }) {
            return .meineClone(pack: fallbackPack)
        }

        throw LocalAIRuntimeError.modelNotInstalled("Giọng Meine (Nắng/Mưa), Studio 5, KorvaTTS, TTSVN hoặc VieNeu-TTS v3")
    }

    // MARK: - Giọng Meine Reference Signature & Offline Timbre-Matched Synthesis

    private func referenceVoiceSignature(for pack: LocalAIVoicePack) -> ReferenceVoiceSignature {
        cacheLock.lock()
        if let cached = referenceVoiceSignatureCache[pack.id] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let defaultSig: ReferenceVoiceSignature = {
            switch pack.gender.lowercased() {
            case "female":
                return ReferenceVoiceSignature(medianF0Hz: 228.0, lowEnergyRatio: 0.24, highEnergyRatio: 0.34)
            case "male":
                return ReferenceVoiceSignature(medianF0Hz: 122.0, lowEnergyRatio: 0.44, highEnergyRatio: 0.16)
            default:
                return ReferenceVoiceSignature(medianF0Hz: 175.0, lowEnergyRatio: 0.32, highEnergyRatio: 0.24)
            }
        }()

        guard let refURL = LocalAIModelManager.voicePackAudioURL(for: pack.id, preferPreview: false),
              let audioFile = try? AVAudioFile(forReading: refURL) else {
            return defaultSig
        }
        let sampleRate = Int(audioFile.processingFormat.sampleRate)
        let frameCap = min(AVAudioFrameCount(audioFile.length), AVAudioFrameCount(max(sampleRate * 6, 16_000)))
        guard frameCap > 1024,
              let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCap) else {
            return defaultSig
        }
        do {
            try audioFile.read(into: buf, frameCount: frameCap)
        } catch {
            return defaultSig
        }
        let count = Int(buf.frameLength)
        guard count > 1024, let ch = buf.floatChannelData?[0] else {
            return defaultSig
        }
        let samples = Array(UnsafeBufferPointer(start: ch, count: count))
        let f0 = Self.estimateVoicedF0(samples: samples, sampleRate: sampleRate) ?? defaultSig.medianF0Hz
        let tilt = Self.estimateSpectralTilt(samples: samples, sampleRate: sampleRate)
        let sig = ReferenceVoiceSignature(
            medianF0Hz: max(85.0, min(310.0, f0)),
            lowEnergyRatio: tilt.lowRatio,
            highEnergyRatio: tilt.highRatio
        )
        cacheLock.lock()
        referenceVoiceSignatureCache[pack.id] = sig
        cacheLock.unlock()
        return sig
    }

    /// Maps any Local AI voice ID (`meine:...`, `studio:...`, `korva:...`, VieNeu name, or TTSVN ID) to its canonical `AppModel` synthetic provider ID.
    nonisolated static func providerID(
        forLocalVoiceID raw: String,
        extraPacks: [LocalAIVoicePack] = []
    ) -> String {
        if LocalAIModelCatalog.canonicalMeineVoicePackID(for: raw, extraPacks: extraPacks) != nil {
            return "localai.meine-voices"
        }
        if LocalAIModelCatalog.canonicalStudio5Voice(for: raw) != nil {
            return "localai.studio5"
        }
        if LocalAIModelCatalog.canonicalKorvaVoiceID(for: raw) != nil {
            return "localai.korva"
        }
        if LocalAIModelCatalog.canonicalVieNeuVoiceName(for: raw) != nil {
            return "localai.vieneu"
        }
        return "localai.ttsvn"
    }

    /// Computes speech-bearing sample bounds `[start..<end)` using optional Silero VAD frame probabilities (512-sample windows at 16 kHz)
    /// or RMS energy fallback, preserving clean 120ms leading/trailing breathing margins.
    nonisolated static func trimSilenceEdges(
        samples: [Float],
        sampleRate: Int,
        vadProbabilities: [Float]? = nil,
        energyThreshold: Float = 0.015,
        vadThreshold: Float = 0.35
    ) -> Range<Int> {
        guard !samples.isEmpty, sampleRate > 0 else { return 0..<0 }
        let marginSamples = max(0, Int(Double(sampleRate) * 0.12))
        if let probs = vadProbabilities, !probs.isEmpty {
            let firstFrame = probs.firstIndex(where: { $0 >= vadThreshold })
            let lastFrame = probs.lastIndex(where: { $0 >= vadThreshold })
            if let f = firstFrame, let l = lastFrame, l >= f {
                let samplesPerFrame = max(1, samples.count / probs.count)
                let start = max(0, f * samplesPerFrame - marginSamples)
                let end = min(samples.count, (l + 1) * samplesPerFrame + marginSamples)
                if end > start { return start..<end }
            }
        }
        let window = max(64, sampleRate / 50) // 20 ms
        let frameCount = max(1, samples.count / window)
        var firstSpeech: Int?
        var lastSpeech: Int?
        for f in 0..<frameCount {
            let s0 = f * window
            let s1 = min(samples.count, s0 + window)
            var sumSq: Float = 0
            for i in s0..<s1 {
                let v = samples[i]
                sumSq += v * v
            }
            let rms = sqrt(sumSq / Float(max(1, s1 - s0)))
            if rms >= energyThreshold {
                if firstSpeech == nil { firstSpeech = s0 }
                lastSpeech = s1
            }
        }
        guard let start0 = firstSpeech, let end0 = lastSpeech, end0 > start0 else {
            return 0..<samples.count
        }
        return max(0, start0 - marginSamples)..<min(samples.count, end0 + marginSamples)
    }

    private func synthesizeBaseClauseForMeineClone(
        clause: String,
        pack: LocalAIVoicePack,
        speed: Double,
        highPriority: Bool
    ) async throws -> (samples: [Float], sampleRate: Int) {
        let isMale = pack.gender.lowercased() == "male"
        let snapshot = await MainActor.run {
            let mgr = LocalAIModelManager.shared
            return (
                korvaInstalled: mgr.installedPackIDs.contains("korva-tts-onnx"),
                korvaVoices: mgr.installedKorvaVoiceIDs,
                vieNeuInstalled: mgr.installedPackIDs.contains("vieneu-tts-v3-nano"),
                studio5Installed: mgr.installedPackIDs.contains("piper-vi-studio-5"),
                ttsvnVoices: mgr.installedTTSVNVoiceIDs
            )
        }
        let priority = highPriority ? 2 : 1
        var lastNeuralError: Error?

        // 1. Prefer KorvaTTS 44.1kHz neural backbone when installed
        if snapshot.korvaInstalled {
            let preferredCandidates = isMale
                ? ["hoang_nam", "thanh_phong", "gia_bao", "quang_huy", "huu_dat"]
                : ["ngoc_huyen", "khanh_vy", "bao_kim", "phuong_linh", "quynh_nhu"]
            let voice = preferredCandidates.first(where: { snapshot.korvaVoices.contains($0) })
                ?? snapshot.korvaVoices.sorted().first
                ?? (isMale ? "hoang_nam" : "ngoc_huyen")
            do {
                let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                    "runKorvaTTS",
                    payload: [
                        "text": clause,
                        "voice": voice,
                        "lang": "vi",
                        "speed": speed,
                        "totalSteps": 20
                    ],
                    priority: priority
                )
                if let b64 = resp["pcm16Base64"] as? String,
                   let pcmData = Data(base64Encoded: b64),
                   pcmData.count >= 2 {
                    let sr = ((resp["sampleRate"] as? NSNumber)?.intValue).flatMap { $0 > 8_000 ? $0 : nil } ?? 44_100
                    return (Self.pcm16DataToFloatSamples(pcmData), sr)
                }
            } catch {
                if error is CancellationError { throw error }
                lastNeuralError = error
            }
        }

        // 2. Next prefer VieNeu-TTS v3 Nano 24kHz neural backbone when installed
        if snapshot.vieNeuInstalled {
            let voiceName = isMale ? "Đức Trí" : "Mỹ Duyên"
            let ipa = VietnameseIPAEngine.shared.phonemizeForVieNeu(clause)
            let ids = VietnameseIPAEngine.shared.encodeForVieNeu(ipa: ipa)
            if ids.count > 2 {
                do {
                    let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                        "runVieNeu",
                        payload: [
                            "voice": voiceName,
                            "ids": ids,
                            "speed": max(0.92, min(1.06, speed)),
                            "steps": 12,
                            "cfg": 2.5,
                            "sway": 0.0
                        ],
                        priority: priority
                    )
                    if let b64 = resp["pcm16Base64"] as? String,
                       let pcmData = Data(base64Encoded: b64),
                       pcmData.count >= 2 {
                        return (Self.pcm16DataToFloatSamples(pcmData), 24_000)
                    }
                } catch {
                    if error is CancellationError { throw error }
                    lastNeuralError = error
                }
            }
        }

        // 3. Next prefer Vietnamese Studio 5 (257h BigVGAN-Snake) if installed
        if snapshot.studio5Installed {
            let studioVoice = isMale
                ? LocalAIModelCatalog.studio5Voices[2] // Quang Huy
                : LocalAIModelCatalog.studio5Voices[0] // Ngọc Lan
            do {
                let voiceCfg = try loadPiperStudio5Config()
                let ipa = VietnameseIPAEngine.shared.phonemize(clause)
                let ids = VietnameseIPAEngine.shared.encodeForTTSVN(ipa: ipa, phonemeIDMap: voiceCfg.phonemeIDMap)
                if ids.count > 3 {
                    let modelURL = "\(LocalONNXSchemeHandler.scheme)://models/piper-vi-studio-5/vi_VN-csa-voice-piper-v3-medium.onnx"
                    let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                        "runTTSVN",
                        payload: [
                            "voiceID": "studio5:\(studioVoice.id)",
                            "modelURL": modelURL,
                            "speakerID": studioVoice.speakerID,
                            "sampleRate": voiceCfg.sampleRate,
                            "ids": ids,
                            "noiseScale": voiceCfg.noiseScale,
                            "lengthScale": voiceCfg.lengthScale / speed,
                            "noiseW": voiceCfg.noiseW
                        ],
                        priority: priority
                    )
                    if let b64 = resp["pcm16Base64"] as? String,
                       let pcmData = Data(base64Encoded: b64),
                       pcmData.count >= 2 {
                        return (Self.pcm16DataToFloatSamples(pcmData), voiceCfg.sampleRate)
                    }
                }
            } catch {
                if error is CancellationError { throw error }
                lastNeuralError = error
            }
        }

        // 4. Next prefer installed TTSVN VITS 22.05kHz voice matching gender
        if !snapshot.ttsvnVoices.isEmpty {
            let malePreferred = ["viet_thao", "ngoc_ngan", "minh_quang", "manh_dung", "minh_khang", "tran_thanh", "duy_oryx", "lac_phi", "tai_an", "thien_tam"]
            let femalePreferred = ["mai_linh", "ngoc_huyen_new", "ban_mai", "mai_phuong", "my_tam", "thanh_phuong", "phuong_trang", "chieu_thanh"]
            let chosenID = (isMale ? malePreferred : femalePreferred).first(where: { snapshot.ttsvnVoices.contains($0) })
                ?? snapshot.ttsvnVoices.sorted().first
            if let chosenID {
                do {
                    let voiceCfg = try loadTTSVNConfig(voiceID: chosenID)
                    let ipa = VietnameseIPAEngine.shared.phonemize(clause)
                    let ids = VietnameseIPAEngine.shared.encodeForTTSVN(ipa: ipa, phonemeIDMap: voiceCfg.phonemeIDMap)
                    if ids.count > 3 {
                        let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                            "runTTSVN",
                            payload: [
                                "voiceID": chosenID,
                                "sampleRate": voiceCfg.sampleRate,
                                "ids": ids,
                                "noiseScale": voiceCfg.noiseScale,
                                "lengthScale": voiceCfg.lengthScale / speed,
                                "noiseW": voiceCfg.noiseW
                            ],
                            priority: priority
                        )
                        if let b64 = resp["pcm16Base64"] as? String,
                           let pcmData = Data(base64Encoded: b64),
                           pcmData.count >= 2 {
                            return (Self.pcm16DataToFloatSamples(pcmData), voiceCfg.sampleRate)
                        }
                    }
                } catch {
                    if error is CancellationError { throw error }
                    lastNeuralError = error
                }
            }
        }

        // 5. NEVER silently fall back to robotic iPhone default AVSpeechSynthesizer!
        // Surface either the exact ONNX runtime error or guide the user to download a neural TTS backbone.
        if let lastNeuralError {
            throw LocalAIRuntimeError.bridgeExecutionFailed("Lõi AI tổng hợp cho Giọng Meine (\(pack.displayName)) gặp lỗi: \(lastNeuralError.localizedDescription)")
        }
        throw LocalAIRuntimeError.modelNotInstalled("Giọng Meine (\(pack.displayName)) cần ít nhất 1 lõi AI đọc đã tải (Studio 5 ~73.5 MB, TTSVN ~63.5 MB, VieNeu-TTS v3 hoặc KorvaTTS) thay vì giọng mặc định iPhone")
    }

    private final class OfflineSpeechBufferCapture: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        let synthesizer = AVSpeechSynthesizer()
        private let lock = NSLock()
        private var samples: [Float] = []
        private var sampleRate: Int = 22_050
        private var resumed = false
        private var continuation: CheckedContinuation<([Float], Int), Error>?
        private var selfRetain: OfflineSpeechBufferCapture?

        func start(
            utterance: AVSpeechUtterance,
            continuation: CheckedContinuation<([Float], Int), Error>
        ) {
            self.continuation = continuation
            self.selfRetain = self
            synthesizer.delegate = self
            synthesizer.write(utterance) { [weak self] buffer in
                guard let self else { return }
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                let count = Int(pcm.frameLength)
                if count == 0 {
                    self.finishIfNeeded()
                    return
                }
                let sr = Int(pcm.format.sampleRate)
                var chunk = [Float](repeating: 0, count: count)
                if let f32 = pcm.floatChannelData?[0] {
                    for i in 0..<count { chunk[i] = f32[i] }
                } else if let i16 = pcm.int16ChannelData?[0] {
                    let scale: Float = 1.0 / 32768.0
                    for i in 0..<count { chunk[i] = Float(i16[i]) * scale }
                }
                self.lock.lock()
                if sr > 8_000 { self.sampleRate = sr }
                self.samples.append(contentsOf: chunk)
                self.lock.unlock()
            }
        }

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            finishIfNeeded()
        }

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
            finishIfNeeded()
        }

        private func finishIfNeeded() {
            lock.lock()
            guard !resumed else {
                lock.unlock()
                return
            }
            resumed = true
            let outSamples = samples
            let outSR = sampleRate
            let cont = continuation
            continuation = nil
            let retained = selfRetain
            selfRetain = nil
            lock.unlock()
            _ = retained

            if outSamples.isEmpty {
                cont?.resume(throwing: LocalAIRuntimeError.bridgeExecutionFailed("Thiết bị chưa có giọng đọc nền Tiếng Việt. Hãy tải thêm KorvaTTS, VieNeu-TTS hoặc TTSVN trong AI Cục bộ."))
            } else {
                cont?.resume(returning: (outSamples, outSR))
            }
        }
    }

    private static func synthesizeOfflineSystemVietnamesePCM(
        text: String,
        preferMale: Bool,
        speed: Double
    ) async throws -> (samples: [Float], sampleRate: Int) {
        let utterance = AVSpeechUtterance(string: text)
        let viVoices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("vi") }
        let chosenVoice: AVSpeechSynthesisVoice? = {
            let ranked = viVoices.sorted { a, b in
                let aGenderMatch = preferMale ? (a.gender == .male) : (a.gender == .female)
                let bGenderMatch = preferMale ? (b.gender == .male) : (b.gender == .female)
                if aGenderMatch != bGenderMatch { return aGenderMatch }
                return a.quality.rawValue > b.quality.rawValue
            }
            return ranked.first ?? AVSpeechSynthesisVoice(language: "vi-VN")
        }()
        utterance.voice = chosenVoice
        let baseRate = Float(AVSpeechUtteranceDefaultSpeechRate)
        utterance.rate = max(
            AVSpeechUtteranceMinimumSpeechRate,
            min(AVSpeechUtteranceMaximumSpeechRate, baseRate * Float(max(0.65, min(1.55, speed))))
        )
        utterance.pitchMultiplier = preferMale ? 0.88 : 1.06

        let capture = OfflineSpeechBufferCapture()
        return try await withCheckedThrowingContinuation { cont in
            capture.start(utterance: utterance, continuation: cont)
        }
    }

    private static func estimateVoicedF0(samples: [Float], sampleRate: Int) -> Double? {
        guard sampleRate >= 8_000, samples.count >= sampleRate / 10 else { return nil }
        let frameSize = max(512, Int(Double(sampleRate) * 0.032))
        let hopSize = max(256, frameSize / 2)
        let minLag = max(20, sampleRate / 340)
        let maxLag = min(frameSize / 2, sampleRate / 78)
        guard maxLag > minLag else { return nil }

        var estimates: [Double] = []
        estimates.reserveCapacity(64)
        var offset = 0
        let maxScan = min(samples.count - frameSize, sampleRate * 4)
        while offset < maxScan {
            var energy: Float = 0
            for i in 0..<frameSize {
                let s = samples[offset + i]
                energy += s * s
            }
            let rms = sqrt(energy / Float(frameSize))
            if rms > 0.025 {
                var bestLag = 0
                var bestCorr: Float = 0
                var lag = minLag
                while lag <= maxLag {
                    var sum: Float = 0
                    var normA: Float = 0
                    var normB: Float = 0
                    let limit = frameSize - lag
                    var k = 0
                    while k < limit {
                        let a = samples[offset + k]
                        let b = samples[offset + k + lag]
                        sum += a * b
                        normA += a * a
                        normB += b * b
                        k += 2
                    }
                    let denom = sqrt(normA * normB) + 1e-6
                    let corr = sum / denom
                    if corr > bestCorr {
                        bestCorr = corr
                        bestLag = lag
                    }
                    lag += 1
                }
                if bestLag > 0 && bestCorr > 0.42 {
                    estimates.append(Double(sampleRate) / Double(bestLag))
                }
            }
            offset += hopSize
        }
        guard !estimates.isEmpty else { return nil }
        estimates.sort()
        return estimates[estimates.count / 2]
    }

    private static func estimateSpectralTilt(samples: [Float], sampleRate: Int) -> (lowRatio: Double, highRatio: Double) {
        guard samples.count > 512, sampleRate >= 8_000 else { return (0.30, 0.24) }
        // Fast one-pole low-pass (<350Hz) and high-pass (>2200Hz) energy ratio estimate
        let dt = 1.0 / Double(sampleRate)
        let lowRC = 1.0 / (2.0 * .pi * 350.0)
        let lowAlpha = Float(dt / (lowRC + dt))
        let highRC = 1.0 / (2.0 * .pi * 2200.0)
        let highAlpha = Float(highRC / (highRC + dt))

        var lp: Float = 0
        var hp: Float = 0
        var prevX: Float = 0
        var totalE: Double = 1e-9
        var lowE: Double = 0
        var highE: Double = 0

        let limit = min(samples.count, sampleRate * 4)
        for i in 0..<limit {
            let x = samples[i]
            lp = lp + lowAlpha * (x - lp)
            hp = highAlpha * (hp + x - prevX)
            prevX = x
            totalE += Double(x * x)
            lowE += Double(lp * lp)
            highE += Double(hp * hp)
        }
        return (min(0.85, max(0.05, lowE / totalE)), min(0.85, max(0.05, highE / totalE)))
    }

    private static func applyMeineCloneTimbre(
        samples: [Float],
        sampleRate: Int,
        pack: LocalAIVoicePack,
        signature: ReferenceVoiceSignature,
        pitchMultiplier: Double
    ) -> [Float] {
        guard samples.count > 256,
              let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1),
              let inputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let dst = inputBuffer.floatChannelData?[0] else {
            return samples
        }
        inputBuffer.frameLength = AVAudioFrameCount(samples.count)
        for i in 0..<samples.count {
            dst[i] = samples[i]
        }

        // Only engage AVAudioUnitTimePitch if the user explicitly moved the manual pitch slider (>= 5% away from 1.0);
        // automatic phase-vocoder pitch shifting distorts Vietnamese 6 tones and creates metallic warble ("rè").
        let needsManualPitch = abs(pitchMultiplier - 1.0) >= 0.05
        let userPitchCents = needsManualPitch
            ? Float(max(-400.0, min(400.0, 1200.0 * log2(max(0.65, min(1.5, pitchMultiplier))))))
            : 0.0

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let eq = AVAudioUnitEQ(numberOfBands: 2)

        // Subtle, zero-distortion tonal balance (+-1.0 dB max, never boosts harsh treble!)
        let lowBand = eq.bands[0]
        lowBand.filterType = .lowShelf
        lowBand.frequency = 190
        lowBand.bypass = false

        let highBand = eq.bands[1]
        highBand.filterType = .highShelf
        highBand.frequency = 4200
        highBand.bypass = false

        if pack.id == "voice-tiktok-vi" {
            lowBand.gain = -0.6
            highBand.gain = 0.0
        } else if pack.id == "voice-nomadland-vi" {
            lowBand.gain = 1.0
            highBand.gain = -0.8
        } else {
            lowBand.gain = Float(max(-1.0, min(1.0, (signature.lowEnergyRatio - 0.30) * 3.0)))
            highBand.gain = Float(max(-1.0, min(0.0, (signature.highEnergyRatio - 0.24) * 3.0)))
        }

        engine.attach(player)
        engine.attach(eq)
        if needsManualPitch {
            let timePitch = AVAudioUnitTimePitch()
            timePitch.pitch = userPitchCents
            timePitch.rate = 1.0
            timePitch.overlap = 8.0
            engine.attach(timePitch)
            engine.connect(player, to: timePitch, format: format)
            engine.connect(timePitch, to: eq, format: format)
        } else {
            engine.connect(player, to: eq, format: format)
        }
        engine.connect(eq, to: engine.mainMixerNode, format: format)

        let maxBlock: AVAudioFrameCount = 4096
        do {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maxBlock)
            try engine.start()
        } catch {
            return samples
        }

        player.scheduleBuffer(inputBuffer, at: nil, options: [], completionHandler: nil)
        player.play()

        let tailFrames = Int(Double(sampleRate) * 0.04)
        let targetTotal = samples.count + tailFrames
        var output: [Float] = []
        output.reserveCapacity(targetTotal)

        guard let renderBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maxBlock) else {
            engine.stop()
            return samples
        }

        while output.count < targetTotal {
            let remaining = targetTotal - output.count
            let toRender = AVAudioFrameCount(min(Int(maxBlock), remaining))
            do {
                let status = try engine.renderOffline(toRender, to: renderBuffer)
                if status == .success, let ptr = renderBuffer.floatChannelData?[0] {
                    let n = Int(renderBuffer.frameLength)
                    if n == 0 { break }
                    for i in 0..<n { output.append(ptr[i]) }
                } else {
                    break
                }
            } catch {
                break
            }
        }
        player.stop()
        engine.stop()

        guard !output.isEmpty else { return samples }
        var peak: Float = 0.001
        for s in output {
            let a = abs(s)
            if a > peak { peak = a }
        }
        if peak > 0.90 {
            let scale = 0.90 / peak
            for i in output.indices { output[i] *= scale }
        }
        return output
    }

    private static func floatSamplesToPCM16Data(_ samples: [Float]) -> Data {
        var data = Data(count: samples.count * 2)
        data.withUnsafeMutableBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in 0..<samples.count {
                let clamped = max(-1.0, min(1.0, samples[i]))
                let val = Int16(clamped * 32767.0)
                let u = UInt16(bitPattern: val)
                ptr[i * 2] = UInt8(u & 0xFF)
                ptr[i * 2 + 1] = UInt8((u >> 8) & 0xFF)
            }
        }
        return data
    }

    private static func pcm16DataToFloatSamples(
        _ pcmData: Data,
        trailingSilenceSamples: Int = 0
    ) -> [Float] {
        let sampleCount = pcmData.count / 2
        let safeSilence = max(0, trailingSilenceSamples)
        var out = [Float](repeating: 0, count: sampleCount + safeSilence)
        guard sampleCount > 0 else { return out }
        pcmData.withUnsafeBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            let scale: Float = 1.0 / 32768.0
            for i in 0..<sampleCount {
                let lo = UInt16(ptr[i * 2])
                let hi = UInt16(ptr[i * 2 + 1])
                let sample = Int16(bitPattern: lo | (hi << 8))
                out[i] = min(1.0, max(-1.0, Float(sample) * scale))
            }
        }
        return out
    }

    // MARK: - Studio Vocal Clarity DSP, Exact Silence Edge Trimming & Expressive Pitch/Pause Polish

    private struct StudioBiquadFilter {
        let b0: Double
        let b1: Double
        let b2: Double
        let a1: Double
        let a2: Double
        var z1: Double = 0.0
        var z2: Double = 0.0

        init(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
            let invA0 = abs(a0) > 1e-12 ? (1.0 / a0) : 1.0
            self.b0 = b0 * invA0
            self.b1 = b1 * invA0
            self.b2 = b2 * invA0
            self.a1 = a1 * invA0
            self.a2 = a2 * invA0
        }

        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }

        static func highPass(fs: Double, fc: Double, q: Double = 0.70710678) -> StudioBiquadFilter {
            let safeFc = max(20.0, min(fs * 0.45, fc))
            let w0 = 2.0 * Double.pi * safeFc / fs
            let cosw = cos(w0)
            let alpha = sin(w0) / (2.0 * max(0.1, q))
            return StudioBiquadFilter(
                b0: (1.0 + cosw) * 0.5,
                b1: -(1.0 + cosw),
                b2: (1.0 + cosw) * 0.5,
                a0: 1.0 + alpha,
                a1: -2.0 * cosw,
                a2: 1.0 - alpha
            )
        }

        static func lowPass(fs: Double, fc: Double, q: Double = 0.70710678) -> StudioBiquadFilter {
            let safeFc = max(20.0, min(fs * 0.45, fc))
            let w0 = 2.0 * Double.pi * safeFc / fs
            let cosw = cos(w0)
            let alpha = sin(w0) / (2.0 * max(0.1, q))
            return StudioBiquadFilter(
                b0: (1.0 - cosw) * 0.5,
                b1: 1.0 - cosw,
                b2: (1.0 - cosw) * 0.5,
                a0: 1.0 + alpha,
                a1: -2.0 * cosw,
                a2: 1.0 - alpha
            )
        }

        static func peaking(fs: Double, fc: Double, gainDB: Double, q: Double) -> StudioBiquadFilter {
            let safeFc = max(20.0, min(fs * 0.45, fc))
            let A = pow(10.0, gainDB / 40.0)
            let w0 = 2.0 * Double.pi * safeFc / fs
            let cosw = cos(w0)
            let alpha = sin(w0) / (2.0 * max(0.1, q))
            return StudioBiquadFilter(
                b0: 1.0 + alpha * A,
                b1: -2.0 * cosw,
                b2: 1.0 - alpha * A,
                a0: 1.0 + alpha / A,
                a1: -2.0 * cosw,
                a2: 1.0 - alpha / A
            )
        }

        static func highShelf(fs: Double, fc: Double, gainDB: Double, slope: Double = 0.8) -> StudioBiquadFilter {
            let safeFc = max(20.0, min(fs * 0.45, fc))
            let A = pow(10.0, gainDB / 40.0)
            let w0 = 2.0 * Double.pi * safeFc / fs
            let cosw = cos(w0)
            let sinw = sin(w0)
            let safeSlope = max(0.1, min(1.0, slope))
            let alpha = (sinw * 0.5) * sqrt(max(0.0, (A + 1.0 / A) * (1.0 / safeSlope - 1.0) + 2.0))
            let twoSqrtAAlpha = 2.0 * sqrt(A) * alpha
            return StudioBiquadFilter(
                b0: A * ((A + 1.0) + (A - 1.0) * cosw + twoSqrtAAlpha),
                b1: -2.0 * A * ((A - 1.0) + (A + 1.0) * cosw),
                b2: A * ((A + 1.0) + (A - 1.0) * cosw - twoSqrtAAlpha),
                a0: (A + 1.0) - (A - 1.0) * cosw + twoSqrtAAlpha,
                a1: 2.0 * ((A - 1.0) - (A + 1.0) * cosw),
                a2: (A + 1.0) - (A - 1.0) * cosw - twoSqrtAAlpha
            )
        }
    }

    /// Trims variable leading/trailing dead air from neural TTS clauses so pause timings (`.`, `,`, `\n`, `\n\n`) are deterministic,
    /// while preserving soft initial Vietnamese breaths (`h`, `kh`, `ph`, `th`, `s`, `x`), final stops, and smooth raised-cosine edge fades.
    nonisolated static func trimSpeechSilenceEdges(_ samples: [Float], sampleRate: Int) -> [Float] {
        guard !samples.isEmpty, sampleRate > 0 else { return samples }
        let frameSize = max(64, sampleRate / 100) // 10 ms frames
        let frameCount = samples.count / frameSize
        guard frameCount >= 6 else { return samples }

        var frameRMS = [Float](repeating: 0, count: frameCount)
        var firstActive: Int?
        var lastActive: Int?
        let primaryThreshold: Float = 0.0040 // ~ -48 dBFS (tight onset without clipping soft Vietnamese initials)
        let softConsonantThreshold: Float = 0.0016

        for f in 0..<frameCount {
            let s0 = f * frameSize
            let s1 = s0 + frameSize
            var sumSq: Float = 0
            for i in s0..<s1 {
                let v = samples[i].isFinite ? samples[i] : 0
                sumSq += v * v
            }
            let rms = sqrt(sumSq / Float(frameSize))
            frameRMS[f] = rms
            if rms >= primaryThreshold {
                if firstActive == nil { firstActive = f }
                lastActive = f
            }
        }

        guard var startFrame = firstActive, var endFrame = lastActive, endFrame >= startFrame else {
            return samples
        }

        // Preserve leading breathy initial consonants up to 30ms ahead of vowel onset
        var lookback = 0
        while startFrame > 0 && lookback < 3 && frameRMS[startFrame - 1] >= softConsonantThreshold {
            startFrame -= 1
            lookback += 1
        }
        // Preserve soft final release tails up to 20ms after last active frame
        var lookahead = 0
        while endFrame + 1 < frameCount && lookahead < 2 && frameRMS[endFrame + 1] >= softConsonantThreshold {
            endFrame += 1
            lookahead += 1
        }

        let leadIn = Int(Double(sampleRate) * 0.014)
        let tailOut = Int(Double(sampleRate) * 0.020)
        let startIdx = max(0, startFrame * frameSize - leadIn)
        let endIdx = min(samples.count, (endFrame + 1) * frameSize + tailOut)
        guard endIdx > startIdx + 32 else { return samples }

        var trimmed = Array(samples[startIdx..<endIdx])
        let n = trimmed.count
        let fadeIn = min(max(32, Int(Double(sampleRate) * 0.006)), n / 6)
        let fadeOut = min(max(48, Int(Double(sampleRate) * 0.010)), n / 6)
        if fadeIn > 1 {
            let inv = Float.pi / Float(fadeIn)
            for i in 0..<fadeIn {
                trimmed[i] *= 0.5 * (1.0 - cos(Float(i) * inv))
            }
        }
        if fadeOut > 1 {
            let inv = Float.pi / Float(fadeOut)
            for i in 0..<fadeOut {
                let idx = n - 1 - i
                trimmed[idx] *= 0.5 * (1.0 - cos(Float(i) * inv))
            }
        }
        return trimmed
    }

    /// Soft-knee zero-click internal silence compressor:
    /// - Uses an adaptive breath-floor threshold + 1-frame micro-blip bridging so faint breath pauses (`0.005–0.008` RMS) don't slip through.
    /// - When `hasInternalPunctuation == true`, tames overly long dead-air gaps (`400–700 ms`) down to crisp audiobook cadence (`165–230 ms`) while leaving natural `<= 165 ms` breaths untouched.
    /// - When `hasInternalPunctuation == false`, tightly tames VieNeu freestyle mid-clause silences (`> 80 ms`) down to `<= 95 ms` so unpunctuated sentences flow continuously!
    nonisolated static func compressExcessiveInternalSilences(
        _ samples: [Float],
        sampleRate: Int,
        speed: Double = 1.0,
        kneeMs: Double = 165.0,
        maxPauseMs: Double = 230.0,
        hasInternalPunctuation: Bool = true
    ) -> [Float] {
        guard !samples.isEmpty, sampleRate >= 8_000 else { return samples }
        let frameSize = max(64, sampleRate / 100) // 10 ms frames
        let frameCount = samples.count / frameSize
        guard frameCount >= 20 else { return samples }

        let safeSpeed = max(0.5, min(2.0, speed))
        let speedScale = max(0.55, min(1.45, 1.0 / pow(safeSpeed, 0.72)))
        let effKneeMs = hasInternalPunctuation ? kneeMs : min(kneeMs, 80.0)
        let effMaxMs = hasInternalPunctuation ? maxPauseMs : min(maxPauseMs, 95.0)
        let kneeSamples = max(frameSize * 6, Int((Double(sampleRate) * (effKneeMs * speedScale) / 1_000.0).rounded()))
        let maxCapSamples = max(kneeSamples + frameSize, Int((Double(sampleRate) * (effMaxMs * speedScale) / 1_000.0).rounded()))
        let xfadeBase = max(32, Int((Double(sampleRate) * 0.012).rounded())) // 12 ms raised-cosine splice

        var frameRMS = [Float](repeating: 0, count: frameCount)
        var activeRMSValues: [Float] = []
        activeRMSValues.reserveCapacity(frameCount)
        for f in 0..<frameCount {
            let s0 = f * frameSize
            let s1 = s0 + frameSize
            var sumSq: Float = 0
            for i in s0..<s1 {
                let v = samples[i].isFinite ? samples[i] : 0
                sumSq += v * v
            }
            let rms = sqrt(sumSq / Float(frameSize))
            frameRMS[f] = rms
            if rms > 0.012 {
                activeRMSValues.append(rms)
            }
        }

        let medianActiveRMS: Float = {
            guard activeRMSValues.count >= 6 else { return 0.08 }
            activeRMSValues.sort()
            return activeRMSValues[activeRMSValues.count / 2]
        }()
        // Adaptive silence floor catches faint VieNeu breath pauses (~0.005-0.008 RMS) while staying safely below Vietnamese fricatives/initials
        let silenceThresh: Float = max(0.0048, min(0.0085, medianActiveRMS * 0.075))

        var isSilent = [Bool](repeating: false, count: frameCount)
        for f in 0..<frameCount {
            if frameRMS[f] < silenceThresh {
                isSilent[f] = true
            }
        }
        // Bridge isolated 10 ms faint-breath blips inside a silence span so long breathy pauses are still detected cleanly
        if frameCount >= 3 {
            for f in 1..<(frameCount - 1) {
                if !isSilent[f] && isSilent[f - 1] && isSilent[f + 1] && frameRMS[f] < silenceThresh * 1.65 {
                    isSilent[f] = true
                }
            }
        }

        var firstActive: Int?
        var lastActive: Int?
        for f in 0..<frameCount where !isSilent[f] {
            if firstActive == nil { firstActive = f }
            lastActive = f
        }

        guard let startSpeech = firstActive, let endSpeech = lastActive, endSpeech > startSpeech + 12 else {
            return samples
        }

        var silentSpans: [(start: Int, end: Int, target: Int)] = []
        var f = startSpeech + 1
        while f < endSpeech {
            if isSilent[f] {
                let runStartFrame = f
                while f < endSpeech && isSilent[f] { f += 1 }
                let runStart = runStartFrame * frameSize
                let runEnd = f * frameSize
                let runSamples = runEnd - runStart
                if runSamples > kneeSamples {
                    let excess = Double(runSamples - kneeSamples)
                    let slope = hasInternalPunctuation ? 0.22 : 0.15
                    let target = min(maxCapSamples, kneeSamples + Int((excess * slope).rounded()))
                    let xfade = min(xfadeBase, target / 4)
                    if runSamples > target + xfade && target > xfade * 2 {
                        silentSpans.append((runStart, runEnd, target))
                    }
                }
            } else {
                f += 1
            }
        }

        guard !silentSpans.isEmpty else { return samples }

        var out: [Float] = []
        out.reserveCapacity(samples.count)
        var cursor = 0

        for span in silentSpans {
            if span.start > cursor {
                out.append(contentsOf: samples[cursor..<span.start])
            }
            let xfade = min(xfadeBase, span.target / 4)
            let leftTotal = Int((Double(span.target) * 0.55).rounded()) + (xfade / 2)
            let rightTotal = span.target - leftTotal + xfade
            let leftPure = max(0, leftTotal - xfade)
            let rightPure = max(0, rightTotal - xfade)

            if leftPure > 0 {
                out.append(contentsOf: samples[span.start..<(span.start + leftPure)])
            }
            if xfade > 1 {
                let leftXStart = span.start + leftPure
                let rightXStart = span.end - rightTotal
                let invDenom = Float.pi / Float(xfade - 1)
                for k in 0..<xfade {
                    let fadeOut = 0.5 * (1.0 + cos(Float(k) * invDenom))
                    let fadeIn = 1.0 - fadeOut
                    let a = samples[leftXStart + k]
                    let b = samples[rightXStart + k]
                    out.append(a * fadeOut + b * fadeIn)
                }
            }
            if rightPure > 0 {
                out.append(contentsOf: samples[(span.end - rightPure)..<span.end])
            }
            cursor = span.end
        }
        if cursor < samples.count {
            out.append(contentsOf: samples[cursor..<samples.count])
        }
        return out
    }

    /// Transparent ZERO-DSP passthrough for 24 kHz+ neural TTS (VieNeu-TTS v3 Nano):
    /// Preserves 100% natural vocal clarity, smoothness, and air with ZERO EQ boost,
    /// shelf overdrive, spectral gating, or low-pass dulling.
    /// Lower sample rates still receive subsonic HPF 60 Hz + anti-alias guard above 9.2 kHz.
    nonisolated static func applyStudioVocalClarityDSP(_ samples: [Float], sampleRate: Int) -> [Float] {
        guard samples.count >= 64, sampleRate >= 8_000 else { return samples }
        let fs = Double(sampleRate)
        if fs >= 23_500.0 {
            return samples
        }

        var hp60 = StudioBiquadFilter.highPass(fs: fs, fc: 60.0, q: 0.70710678)
        var antiAliasLP = (fs >= 20_000.0 && fs <= 22_500.0)
            ? StudioBiquadFilter.lowPass(fs: fs, fc: 9_200.0, q: 0.70710678)
            : nil

        var out = [Float](repeating: 0, count: samples.count)
        for i in 0..<samples.count {
            let raw = samples[i]
            var y = raw.isFinite ? Double(raw) : 0.0
            y = hp60.process(y)
            if antiAliasLP != nil { y = antiAliasLP!.process(y) }
            out[i] = y.isFinite ? Float(y) : 0.0
        }
        return out
    }

    /// Phase-clean offline pitch modulation via `AVAudioUnitTimePitch` (invoked ONLY when the user explicitly drags the manual pitch slider).
    nonisolated static func applyExpressivePitchCents(_ samples: [Float], sampleRate: Int, cents: Float) -> [Float] {
        applyExpressiveTimePitch(samples, sampleRate: sampleRate, rate: 1.0, cents: cents)
    }

    /// Phase-clean offline rate & pitch modulation via Apple's hardware-quality `AVAudioUnitTimePitch`
    /// (preserves every Vietnamese syllable cleanly at 0.5x–2.0x without VieNeu soft_attn word dropping!).
    nonisolated static func applyExpressiveTimePitch(_ samples: [Float], sampleRate: Int, rate: Float = 1.0, cents: Float = 0.0) -> [Float] {
        let clampedRate = max(0.5, min(2.0, rate))
        let clampedCents = max(-600.0, min(600.0, cents))
        let needsRate = abs(clampedRate - 1.0) >= 0.025
        let needsPitch = abs(clampedCents) >= 10.0
        guard (needsRate || needsPitch),
              samples.count >= 256,
              sampleRate >= 8_000,
              let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1),
              let inputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let dst = inputBuffer.floatChannelData?[0] else {
            return samples
        }
        inputBuffer.frameLength = AVAudioFrameCount(samples.count)
        for i in 0..<samples.count {
            dst[i] = samples[i].isFinite ? samples[i] : 0
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let timePitch = AVAudioUnitTimePitch()
        timePitch.pitch = needsPitch ? clampedCents : 0.0
        timePitch.rate = needsRate ? clampedRate : 1.0
        timePitch.overlap = 8.0

        engine.attach(player)
        engine.attach(timePitch)
        engine.connect(player, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)

        let maxBlock: AVAudioFrameCount = 4096
        do {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maxBlock)
            try engine.start()
        } catch {
            return samples
        }

        player.scheduleBuffer(inputBuffer, at: nil, options: [], completionHandler: nil)
        player.play()

        let tailFrames = Int(Double(sampleRate) * 0.045)
        let scaledFrames = Int((Double(samples.count) / Double(clampedRate)).rounded())
        let targetTotal = max(64, scaledFrames + tailFrames)
        var output: [Float] = []
        output.reserveCapacity(targetTotal)

        guard let renderBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maxBlock) else {
            engine.stop()
            return samples
        }

        while output.count < targetTotal {
            let remaining = targetTotal - output.count
            let toRender = AVAudioFrameCount(min(Int(maxBlock), remaining))
            do {
                let status = try engine.renderOffline(toRender, to: renderBuffer)
                if status == .success, let ptr = renderBuffer.floatChannelData?[0] {
                    let n = Int(renderBuffer.frameLength)
                    if n == 0 { break }
                    for i in 0..<n { output.append(ptr[i]) }
                } else {
                    break
                }
            } catch {
                break
            }
        }
        player.stop()
        engine.stop()

        return output.isEmpty ? samples : output
    }

    /// Speed-scaled inter-clause / inter-paragraph silence length (gently adapts pauses to user playback speed).
    nonisolated static func calibratedPauseSamples(pauseMs: Int, sampleRate: Int, speed: Double) -> Int {
        guard pauseMs > 0, sampleRate > 0 else { return 0 }
        let safeSpeed = max(0.5, min(2.0, speed))
        let speedScale = max(0.55, min(1.45, 1.0 / pow(safeSpeed, 0.72)))
        let effectiveMs = Double(pauseMs) * speedScale
        return max(0, Int((Double(sampleRate) * effectiveMs / 1_000.0).rounded()))
    }

    /// Zero-distortion lookahead adaptive downward expander: silences HiFi-GAN inter-syllable background hiss ("nhiễu nền")
    /// down to pitch-black studio silence (-68 dBFS+) while leaving 100% of voiced speech & soft initial consonants untouched (`gain = 1.0`).
    nonisolated static func applyTransparentNoiseFloorExpander(_ samples: [Float], sampleRate: Int) -> [Float] {
        let n = samples.count
        guard n >= 128, sampleRate >= 8_000 else { return samples }

        var activeSqSum: Double = 0.0
        var activeCount = 0
        for s in samples {
            let v = s.isFinite ? Double(s) : 0.0
            if abs(v) > 0.008 {
                activeSqSum += v * v
                activeCount += 1
            }
        }
        guard activeCount >= 64 else { return samples }

        let speechRMS = sqrt(activeSqSum / Double(activeCount))
        guard speechRMS > 0.008 else { return samples }
        let speechRMSdB = 20.0 * log10(speechRMS)
        let threshDB = speechRMSdB - 22.0 // everything within 22 dB of active speech passes at unity gain (1.0)
        let ratio = 3.0
        let maxAttenDB = -26.0
        let minGain = pow(10.0, maxAttenDB / 20.0)

        let win = max(32, Int(Double(sampleRate) * 0.006)) // 6 ms RMS window
        let halfWin = win / 2
        let lookahead = max(16, Int(Double(sampleRate) * 0.003)) // 3 ms lookahead preserves fast Vietnamese initials

        var prefixSq = [Double](repeating: 0.0, count: n + 1)
        for i in 0..<n {
            let v = samples[i].isFinite ? Double(samples[i]) : 0.0
            prefixSq[i + 1] = prefixSq[i] + v * v
        }

        let att = exp(-1.0 / (Double(sampleRate) * 0.004)) // 4 ms fast attack
        let rel = exp(-1.0 / (Double(sampleRate) * 0.048)) // 48 ms smooth natural tail release
        var gCur = 1.0
        var out = [Float](repeating: 0, count: n)

        for i in 0..<n {
            let center = min(n - 1, i + lookahead)
            let lo = max(0, center - halfWin)
            let hi = min(n, lo + win)
            let count = max(1, hi - lo)
            let rms = sqrt(max(0.0, (prefixSq[hi] - prefixSq[lo]) / Double(count)))
            let db = 20.0 * log10(rms + 1e-8)

            let targetGain: Double
            if db >= threshDB {
                targetGain = 1.0
            } else {
                let below = threshDB - db
                let attenDB = -min(-maxAttenDB, below * (ratio - 1.0))
                targetGain = max(minGain, pow(10.0, attenDB / 20.0))
            }

            if targetGain > gCur {
                gCur = att * gCur + (1.0 - att) * targetGain
            } else {
                gCur = rel * gCur + (1.0 - rel) * targetGain
            }
            let raw = samples[i].isFinite ? Double(samples[i]) : 0.0
            out[i] = Float(raw * gCur)
        }
        return out
    }

    /// Unified 0% THD transparent post-synthesis mastering for ALL local neural TTS voices:
    /// Subsonic HPF guard -> manual-only pitch/offline-speed -> gentle edge trim + cosine fades
    /// -> context-aware internal silence compression -> pure linear peak-safe broadcast loudness leveling (-19.5 dBFS, peak ceiling 0.88, ZERO tanh clipping!) -> calibrated pause silence.
    nonisolated static func polishSynthesizedClausePCM(
        _ rawSamples: [Float],
        sampleRate: Int,
        prosody: VietnameseIPAEngine.ExpressiveClauseProsody = VietnameseIPAEngine.ExpressiveClauseProsody(
            speedMultiplier: 1.0,
            noiseScaleDelta: 0.0,
            noiseWDelta: 0.0,
            pitchCentsDelta: 0.0,
            gainMultiplier: 1.0
        ),
        userPitchMultiplier: Double = 1.0,
        speed: Double = 1.0,
        pauseMs: Int = 0,
        applyClarityDSP: Bool = true,
        hasInternalPunctuation: Bool = true,
        offlineTimeStretchSpeed: Double = 1.0
    ) -> [Float] {
        guard !rawSamples.isEmpty, sampleRate > 0 else { return rawSamples }

        var work = applyClarityDSP ? applyStudioVocalClarityDSP(rawSamples, sampleRate: sampleRate) : rawSamples

        work = trimSpeechSilenceEdges(work, sampleRate: sampleRate)
        work = compressExcessiveInternalSilences(
            work,
            sampleRate: sampleRate,
            speed: speed,
            hasInternalPunctuation: hasInternalPunctuation
        )

        // Apply offline AVAudioUnitTimePitch ONLY when explicitly requested (manual pitch != 1.0 or one-shot WAV export speed != 1.0).
        // Live streaming playback applies user speed in real-time hardware via LocalClauseStreamPlayer.AVAudioUnitTimePitch (0 ms latency, 0% THD bypass at 1.0x!).
        let safeUserPitch = max(0.65, min(1.5, userPitchMultiplier))
        let safeOfflineRate = max(0.5, min(2.0, offlineTimeStretchSpeed))
        let wantsPitch = abs(safeUserPitch - 1.0) >= 0.05
        let wantsOfflineRate = abs(safeOfflineRate - 1.0) >= 0.025
        if wantsPitch || wantsOfflineRate {
            let userCents: Float = wantsPitch ? Float(max(-600.0, min(600.0, 1200.0 * log2(safeUserPitch)))) : 0.0
            work = applyExpressiveTimePitch(work, sampleRate: sampleRate, rate: Float(safeOfflineRate), cents: userCents)
        }

        if applyClarityDSP && sampleRate < 24_000 {
            work = applyTransparentNoiseFloorExpander(work, sampleRate: sampleRate)
        }

        // Pure linear peak-safe broadcast loudness normalization (0.000% THD — ZERO nonlinear tanh waveshaping!)
        var activeSqSum: Double = 0.0
        var activeCount = 0
        var maxPeak: Float = 0.0
        for s in work {
            let v = s.isFinite ? s : 0.0
            let av = abs(v)
            if av > maxPeak { maxPeak = av }
            if av > 0.006 {
                activeSqSum += Double(v * v)
                activeCount += 1
            }
        }
        var gain: Float = 1.0
        if activeCount > 64 {
            let activeRMS = Float(sqrt(activeSqSum / Double(activeCount)))
            let targetRMS: Float = 0.105 * max(0.85, min(1.12, prosody.gainMultiplier))
            if activeRMS > 0.004 {
                gain = max(0.60, min(1.65, targetRMS / activeRMS))
            }
        }
        let peakCeiling: Float = 0.88
        if maxPeak > 1e-6 && maxPeak * gain > peakCeiling {
            gain = peakCeiling / maxPeak
        }

        for i in work.indices {
            let v = (work[i].isFinite ? work[i] : 0.0) * gain
            work[i] = max(-0.95, min(0.95, v))
        }

        // Symmetric 10ms RMS head+tail trim after loudness leveling (immune to single-sample noise spikes!)
        // Keeps crisp 14ms head + 20ms tail so clause/paragraph silence never stacks unpredictably.
        let rmsWin = max(64, sampleRate / 100)
        let rmsFrames = work.count / rmsWin
        if rmsFrames >= 6 {
            let rmsThresh: Float = 0.0052
            var firstF: Int?
            var lastF: Int?
            for f in 0..<rmsFrames {
                let s0 = f * rmsWin
                var sq: Float = 0
                for j in s0..<(s0 + rmsWin) {
                    let v = work[j]
                    sq += v * v
                }
                if sqrt(sq / Float(rmsWin)) >= rmsThresh {
                    if firstF == nil { firstF = f }
                    lastF = f
                }
            }
            if let f0 = firstF, let f1 = lastF, f1 >= f0 {
                let keepHead = max(64, Int(Double(sampleRate) * 0.014))
                let keepTail = max(64, Int(Double(sampleRate) * 0.020))
                let lo = max(0, f0 * rmsWin - keepHead)
                let hi = min(work.count, (f1 + 1) * rmsWin + keepTail)
                if hi > lo + 256 && (lo > 0 || hi < work.count) {
                    work = Array(work[lo..<hi])
                    let fadeInN = min(Int(Double(sampleRate) * 0.006), work.count / 6)
                    if fadeInN > 1 {
                        for k in 0..<fadeInN {
                            let t = Float(k) / Float(fadeInN - 1)
                            work[k] *= 0.5 * (1.0 - cos(Float.pi * t))
                        }
                    }
                    let fadeOutN = min(Int(Double(sampleRate) * 0.010), work.count / 4)
                    if fadeOutN > 1 {
                        let startFade = work.count - fadeOutN
                        for k in 0..<fadeOutN {
                            let t = Float(k) / Float(fadeOutN - 1)
                            work[startFade + k] *= 0.5 * (1.0 + cos(Float.pi * t))
                        }
                    }
                }
            }
        }

        let silenceCount = calibratedPauseSamples(pauseMs: pauseMs, sampleRate: sampleRate, speed: speed)
        if silenceCount > 0 {
            work.append(contentsOf: repeatElement(Float(0), count: silenceCount))
        }
        return work
    }

    func invalidateVoiceConfigCache(cacheKey: String) {
        cacheLock.lock()
        ttsvnConfigCache.removeValue(forKey: cacheKey)
        cacheLock.unlock()
    }

    private func loadTTSVNConfig(voiceID: String) throws -> TTSVNVoiceConfig {
        let paths = LocalAIModelManager.ttsvnVoicePaths(for: voiceID)
        return try loadPiperVoiceConfig(jsonURL: paths.json, cacheKey: "ttsvn:\(voiceID)")
    }

    private func loadPiperStudio5Config() throws -> TTSVNVoiceConfig {
        let jsonURL = LocalAIModelManager.packDirectory(for: "piper-vi-studio-5")
            .appendingPathComponent("vi_VN-csa-voice-piper-v3-medium.onnx.json")
        return try loadPiperVoiceConfig(jsonURL: jsonURL, cacheKey: "studio5:v3")
    }

    private func loadPiperVoiceConfig(jsonURL: URL, cacheKey: String) throws -> TTSVNVoiceConfig {
        cacheLock.lock()
        if let cached = ttsvnConfigCache[cacheKey] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        guard let data = try? Data(contentsOf: jsonURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawMap = root["phoneme_id_map"] as? [String: Any] else {
            throw LocalAIRuntimeError.modelNotInstalled(cacheKey)
        }
        let audioDict = root["audio"] as? [String: Any]
        let inferDict = root["inference"] as? [String: Any]
        let sr = (audioDict?["sample_rate"] as? Int) ?? 22_050
        // Keep Piper/VITS inference scales inside the verified crystal-clear zero-hoarseness sweet spot (0.46..0.66).
        let rawNoiseScale = (inferDict?["noise_scale"] as? Double) ?? 0.52
        let noiseScale = max(0.46, min(0.66, rawNoiseScale))
        let lengthScale = max(0.75, min(1.35, (inferDict?["length_scale"] as? Double) ?? 1.0))
        let rawNoiseW = (inferDict?["noise_w"] as? Double) ?? 0.72
        let noiseW = max(0.65, min(0.84, rawNoiseW))

        var idMap: [String: [Int]] = [:]
        idMap.reserveCapacity(rawMap.count)
        for (k, val) in rawMap {
            if let arr = val as? [Int] {
                idMap[k] = arr
            } else if let nsArr = val as? [NSNumber] {
                idMap[k] = nsArr.map(\.intValue)
            }
        }
        let cfg = TTSVNVoiceConfig(
            sampleRate: sr,
            noiseScale: noiseScale,
            lengthScale: lengthScale,
            noiseW: noiseW,
            phonemeIDMap: idMap
        )
        cacheLock.lock()
        ttsvnConfigCache[cacheKey] = cfg
        cacheLock.unlock()
        return cfg
    }

    static func wrapPCM16MonoInWAV(pcmData: Data, sampleRate: Int) -> Data {
        var header = Data(capacity: 44 + pcmData.count)
        let byteRate = UInt32(sampleRate * 2)
        let dataSize = UInt32(pcmData.count)
        let riffSize = UInt32(36) &+ dataSize

        func appendASCII(_ s: String) { header.append(contentsOf: s.utf8) }
        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { header.append(contentsOf: $0) }
        }
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { header.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendU32(riffSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendU32(16)
        appendU16(1) // PCM
        appendU16(1) // Mono
        appendU32(UInt32(sampleRate))
        appendU32(byteRate)
        appendU16(2) // Block align
        appendU16(16) // Bits per sample
        appendASCII("data")
        appendU32(dataSize)
        header.append(pcmData)
        return header
    }

    // MARK: 2. Silero VAD (`silero-vad-onnx`)

    func detectVoiceActivitySilero(
        samples16kMono: [Float],
        highPriority: Bool = false
    ) async -> (hasSpeech: Bool, speechRatio: Float, maxProbability: Float)? {
        guard samples16kMono.count >= 512 else { return nil }
        let isInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("silero-vad-onnx")
        }
        guard isInstalled else { return nil }
        let b64 = Self.floatArrayToBase64(samples16kMono)
        guard let resp = try? await LocalONNXRuntimeBridge.shared.executeMethod(
            "runSileroVAD",
            payload: ["pcmFloatBase64": b64],
            priority: highPriority ? 1 : 0
        ) else {
            return nil
        }
        let hasSpeech = (resp["hasSpeech"] as? Bool) ?? false
        let ratio = Float((resp["speechRatio"] as? Double) ?? 0)
        let maxProb = Float((resp["maxProbability"] as? Double) ?? 0)
        return (hasSpeech, ratio, maxProb)
    }

    // MARK: 3. SenseVoice STT (`sensevoice-stt-int8` — zh / en / ja / ko / yue)

    func transcribeSenseVoice(
        samples16kMono: [Float],
        languageCode: String = "auto",
        alreadyVADChecked: Bool = false,
        highPriority: Bool = true
    ) async -> String? {
        guard samples16kMono.count >= 3_200 else { return nil }
        let isInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("sensevoice-stt-int8")
        }
        guard isInstalled else { return nil }
        cacheLock.lock()
        lastSenseVoiceUptime = ProcessInfo.processInfo.systemUptime
        cacheLock.unlock()

        // Run Silero VAD at most once per window (skipped when caller's VAD Slicer already checked!)
        if !alreadyVADChecked {
            if let vad = await detectVoiceActivitySilero(samples16kMono: samples16kMono, highPriority: highPriority),
               !vad.hasSpeech {
                return nil
            }
        }

        guard let tokens = loadSenseVoiceTokens(),
              let (lfrFeatures, numLFRFrames) = computeSenseVoiceLFRFeatures(samples16kMono: samples16kMono),
              numLFRFrames > 0 else {
            return nil
        }

        let langID: Int = {
            let low = languageCode.lowercased()
            if low == "auto" || low.isEmpty { return 0 }
            if low.hasPrefix("zh") { return 3 }
            if low.hasPrefix("en") { return 4 }
            if low.hasPrefix("yue") { return 7 }
            if low.hasPrefix("ja") { return 11 }
            if low.hasPrefix("ko") { return 12 }
            return 0
        }()

        let b64 = Self.floatArrayToBase64(lfrFeatures)
        guard let resp = try? await LocalONNXRuntimeBridge.shared.executeMethod(
            "runSenseVoice",
            payload: [
                "lfrFloatBase64": b64,
                "numFrames": numLFRFrames,
                "langID": langID
            ],
            priority: highPriority ? 2 : 1
        ),
              let rawIDs = resp["tokenIDs"] as? [NSNumber] else {
            return nil
        }

        var pieces = ""
        for num in rawIDs {
            let tid = num.intValue
            guard let piece = tokens[tid] else { continue }
            if piece.hasPrefix("<|") && piece.hasSuffix("|>") { continue }
            if piece == "<unk>" || piece == "<s>" || piece == "</s>" { continue }
            pieces += piece.replacingOccurrences(of: "▁", with: " ")
        }
        let cleaned = pieces
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    private func loadSenseVoiceTokens() -> [Int: String]? {
        cacheLock.lock()
        if let cached = senseVoiceTokensCache {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let url = LocalAIModelManager.packDirectory(for: "sensevoice-stt-int8").appendingPathComponent("tokens.txt")
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var map: [Int: String] = [:]
        map.reserveCapacity(25_100)
        for line in content.split(whereSeparator: \.isNewline) {
            guard let spaceIdx = line.lastIndex(of: " ") else { continue }
            let tok = String(line[..<spaceIdx])
            let idStr = line[line.index(after: spaceIdx)...].trimmingCharacters(in: .whitespaces)
            if let id = Int(idStr) {
                map[id] = tok
            }
        }
        guard !map.isEmpty else { return nil }
        cacheLock.lock()
        senseVoiceTokensCache = map
        cacheLock.unlock()
        return map
    }

    private func loadSenseVoiceCMVN() -> (negMean: [Float], invStddev: [Float])? {
        cacheLock.lock()
        if let cached = senseVoiceCMVNCache {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let url = LocalAIModelManager.packDirectory(for: "sensevoice-stt-int8").appendingPathComponent("model.int8.onnx")
        guard let handle = try? FileHandle(forReadingFrom: url),
              let endPos = try? handle.seekToEnd(),
              endPos > 32_768 else {
            return nil
        }
        defer { try? handle.close() }
        try? handle.seek(toOffset: endPos - 32_768)
        guard let tail = try? handle.read(upToCount: 32_768) else { return nil }
        let ascii = String(decoding: tail, as: UTF8.self)

        func extractFloats(after marker: String) -> [Float]? {
            guard let range = ascii.range(of: marker) else { return nil }
            let sub = ascii[range.upperBound...]
            guard let match = sub.range(of: #"[-+]?\d+\.\d+(?:,[-+]?\d+(?:\.\d+)?){559}"#, options: .regularExpression) else {
                return nil
            }
            let vals = sub[match].split(separator: ",").compactMap { Float($0) }
            return vals.count == 560 ? vals : nil
        }

        guard let negMean = extractFloats(after: "neg_mean"),
              let invStd = extractFloats(after: "inv_stddev") else {
            return nil
        }
        let pair = (negMean, invStd)
        cacheLock.lock()
        senseVoiceCMVNCache = pair
        cacheLock.unlock()
        return pair
    }

    private func computeSenseVoiceLFRFeatures(samples16kMono: [Float]) -> ([Float], Int)? {
        let frameLen = 400 // 25ms @ 16kHz
        let frameShift = 160 // 10ms @ 16kHz
        guard samples16kMono.count >= frameLen else { return nil }
        let numFrames = 1 + (samples16kMono.count - frameLen) / frameShift
        guard numFrames >= 7 else { return nil }

        // Kaldi Povey window & 16-bit integer scaling (SenseVoice `normalize_samples=0`)
        var window = [Float](repeating: 0, count: frameLen)
        for n in 0..<frameLen {
            let hamming = 0.54 - 0.46 * cos(2.0 * Float.pi * Float(n) / Float(frameLen - 1))
            window[n] = pow(hamming, 0.85)
        }

        var powerSpec = [Float](repeating: 0, count: numFrames * 257)
        var fftRe = [Float](repeating: 0, count: 512)
        var fftIm = [Float](repeating: 0, count: 512)

        for t in 0..<numFrames {
            let start = t * frameShift
            var mean: Float = 0
            for i in 0..<frameLen {
                mean += samples16kMono[start + i] * 32768.0
            }
            mean /= Float(frameLen)

            fftRe.withUnsafeMutableBufferPointer { buf in
                buf.initialize(repeating: 0)
            }
            fftIm.withUnsafeMutableBufferPointer { buf in
                buf.initialize(repeating: 0)
            }
            var prev = (samples16kMono[start] * 32768.0) - mean
            fftRe[0] = (prev - 0.97 * prev) * window[0]
            for i in 1..<frameLen {
                let cur = (samples16kMono[start + i] * 32768.0) - mean
                let preemph = cur - 0.97 * prev
                prev = cur
                fftRe[i] = preemph * window[i]
            }

            Self.inPlaceRadix2FFT512(re: &fftRe, im: &fftIm)
            let rowBase = t * 257
            for k in 0...256 {
                powerSpec[rowBase + k] = fftRe[k] * fftRe[k] + fftIm[k] * fftIm[k]
            }
        }

        // Matrix multiply: [numFrames × 257] * [257 × 80] -> [numFrames × 80]
        var melEnergies = [Float](repeating: 0, count: numFrames * 80)
        vDSP_mmul(
            powerSpec, 1,
            kaldiMelMatrix257x80, 1,
            &melEnergies, 1,
            vDSP_Length(numFrames),
            vDSP_Length(80),
            vDSP_Length(257)
        )
        for i in 0..<melEnergies.count {
            melEnergies[i] = log(max(melEnergies[i], 1.1920929e-7))
        }

        // LFR(m=7, n=6) + CMVN
        let lfrM = 7
        let lfrN = 6
        let numLFR = (numFrames - lfrM) / lfrN + 1
        guard numLFR > 0 else { return nil }
        let cmvn = loadSenseVoiceCMVN()
        var lfrOut = [Float](repeating: 0, count: numLFR * 560)
        for t in 0..<numLFR {
            let baseFrame = t * lfrN
            let outOffset = t * 560
            for m in 0..<lfrM {
                let srcOffset = (baseFrame + m) * 80
                let dstOffset = outOffset + m * 80
                for b in 0..<80 {
                    var val = melEnergies[srcOffset + b]
                    if let cmvn {
                        let idx = m * 80 + b
                        val = (val + cmvn.negMean[idx]) * cmvn.invStddev[idx]
                    }
                    lfrOut[dstOffset + b] = val
                }
            }
        }
        return (lfrOut, numLFR)
    }

    private static func inPlaceRadix2FFT512(re: inout [Float], im: inout [Float]) {
        let n = 512
        var j = 0
        for i in 1..<n {
            var bit = n >> 1
            while (j & bit) != 0 {
                j ^= bit
                bit >>= 1
            }
            j ^= bit
            if i < j {
                re.swapAt(i, j)
                im.swapAt(i, j)
            }
        }
        var len = 2
        while len <= n {
            let half = len >> 1
            let angle = -2.0 * Float.pi / Float(len)
            let wLenRe = cos(angle)
            let wLenIm = sin(angle)
            var start = 0
            while start < n {
                var wRe: Float = 1.0
                var wIm: Float = 0.0
                for k in 0..<half {
                    let uRe = re[start + k]
                    let uIm = im[start + k]
                    let vRe = re[start + k + half] * wRe - im[start + k + half] * wIm
                    let vIm = re[start + k + half] * wIm + im[start + k + half] * wRe
                    re[start + k] = uRe + vRe
                    im[start + k] = uIm + vIm
                    re[start + k + half] = uRe - vRe
                    im[start + k + half] = uIm - vIm
                    let nextWRe = wRe * wLenRe - wIm * wLenIm
                    wIm = wRe * wLenIm + wIm * wLenRe
                    wRe = nextWRe
                }
                start += len
            }
            len <<= 1
        }
    }

    private static func buildKaldiMelFilterbank(
        sampleRate: Float,
        fftSize: Int,
        numBins: Int,
        lowFreq: Float,
        highFreq: Float
    ) -> [Float] {
        func mel(_ f: Float) -> Float { 1127.0 * log(1.0 + f / 700.0) }
        let numFFTBins = fftSize / 2 + 1
        let melLow = mel(lowFreq)
        let melHigh = mel(highFreq)
        let melDelta = (melHigh - melLow) / Float(numBins + 1)
        let fftBinWidth = sampleRate / Float(fftSize)

        var matrix = [Float](repeating: 0, count: numFFTBins * numBins)
        for bin in 0..<numBins {
            let leftMel = melLow + Float(bin) * melDelta
            let centerMel = melLow + Float(bin + 1) * melDelta
            let rightMel = melLow + Float(bin + 2) * melDelta
            for k in 0..<numFFTBins {
                let freq = Float(k) * fftBinWidth
                let m = mel(freq)
                if m > leftMel && m < rightMel {
                    let weight: Float = (m <= centerMel)
                        ? (m - leftMel) / (centerMel - leftMel)
                        : (rightMel - m) / (rightMel - centerMel)
                    matrix[k * numBins + bin] = max(0, weight)
                }
            }
        }
        return matrix
    }

    // MARK: 4. Voice Gender Classifier (`voice-gender-q8`)

    func classifyVoiceGender(samples16kMono: [Float]) async -> (isFemale: Bool, confidence: Float)? {
        guard samples16kMono.count >= 4_000 else { return nil }
        let isInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("voice-gender-q8")
        }
        guard isInstalled else { return nil }
        let clipped = samples16kMono.count > 36_000 ? Array(samples16kMono.prefix(36_000)) : samples16kMono
        let b64 = Self.floatArrayToBase64(clipped)
        guard let resp = try? await LocalONNXRuntimeBridge.shared.executeMethod(
            "runVoiceGender",
            payload: ["pcmFloatBase64": b64],
            highPriority: false
        ) else {
            return nil
        }
        let isFemale = (resp["isFemale"] as? Bool) ?? false
        let conf = Float((resp["confidence"] as? Double) ?? 0.5)
        return (isFemale, conf)
    }

    // MARK: 5. PP-OCRv6 Compact Text Recognition (`pp-ocrv6-onnx`)

    func recognizeTextPPOCR(cgImage: CGImage) async -> (text: String, confidence: Float)? {
        guard cgImage.width >= 8, cgImage.height >= 8 else { return nil }
        let isInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("pp-ocrv6-onnx")
        }
        guard isInstalled else { return nil }
        guard let charDict = await loadPPOCRCharacterDict() else { return nil }

        let targetH = 48
        let aspect = Double(cgImage.width) / Double(max(1, cgImage.height))
        let targetW = min(640, max(64, Int((Double(targetH) * aspect).rounded())))

        var rgba = [UInt8](repeating: 0, count: targetW * targetH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let rendered: Bool = rgba.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: targetW,
                      height: targetH,
                      bitsPerComponent: 8,
                      bytesPerRow: targetW * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            return true
        }
        guard rendered else { return nil }

        // Convert RGBA -> CHW BGR normalized `(px / 255.0 - 0.5) / 0.5`
        let plane = targetH * targetW
        var chw = [Float](repeating: 0, count: 3 * plane)
        for i in 0..<plane {
            let r = (Float(rgba[i * 4]) / 255.0 - 0.5) / 0.5
            let g = (Float(rgba[i * 4 + 1]) / 255.0 - 0.5) / 0.5
            let b = (Float(rgba[i * 4 + 2]) / 255.0 - 0.5) / 0.5
            chw[i] = b
            chw[plane + i] = g
            chw[2 * plane + i] = r
        }

        let b64 = Self.floatArrayToBase64(chw)
        guard let resp = try? await LocalONNXRuntimeBridge.shared.executeMethod(
            "runPPOCRRec",
            payload: ["chwFloatBase64": b64, "width": targetW],
            highPriority: false
        ),
              let rawIndices = resp["indices"] as? [NSNumber] else {
            return nil
        }

        let conf = Float((resp["confidence"] as? Double) ?? 0)
        var text = ""
        for num in rawIndices {
            let idx = num.intValue - 1 // CTC blank = 0 -> character_dict is 0-indexed at idx - 1
            if idx >= 0 && idx < charDict.count {
                text += charDict[idx]
            } else if idx == charDict.count {
                text += " "
            }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : (trimmed, conf)
    }

    /// Full 2-stage `PP-OCRv6` pipeline (`small_det.onnx` DBNet + `tiny_rec.onnx` CTC):
    /// - Resizes/pads input to multiples of `32` (`<= maxSide`, e.g. `736 × 736`) required by FPN concat layers
    /// - Applies ImageNet BGR normalization `mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225]` for `small_det.onnx`
    /// - Rotates vertical Manga/Manhua boxes (`h > w * 1.5`) 90° before `tiny_rec.onnx` recognition
    func detectAndRecognizePPOCRBlocks(
        cgImage: CGImage,
        maxSide: Int = 736
    ) async -> [LocalPPOCRDetectedBlock] {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW >= 16, srcH >= 16 else { return [] }
        let isInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("pp-ocrv6-onnx")
        }
        guard isInstalled else { return [] }

        let safeMax = max(128, min(maxSide, 960))
        let scale = min(1.0, Double(safeMax) / Double(max(srcW, srcH)))
        let scaledW = max(32, Int((Double(srcW) * scale).rounded()))
        let scaledH = max(32, Int((Double(srcH) * scale).rounded()))
        // Pad up to strict multiple of 32 for DBNet FPN
        let detW = ((scaledW + 31) / 32) * 32
        let detH = ((scaledH + 31) / 32) * 32

        var rgba = [UInt8](repeating: 0, count: detW * detH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let rendered: Bool = rgba.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: detW,
                      height: detH,
                      bitsPerComponent: 8,
                      bytesPerRow: detW * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            // CGContext origin is bottom-left: draw into top-left region `(0, detH - scaledH, scaledW, scaledH)` so JS y=0 matches image top!
            ctx.draw(cgImage, in: CGRect(x: 0, y: detH - scaledH, width: scaledW, height: scaledH))
            return true
        }
        guard rendered else { return [] }

        // ImageNet BGR normalization for PaddleOCR DBNet `small_det.onnx`
        let plane = detW * detH
        var chw = [Float](repeating: 0, count: 3 * plane)
        let inv255: Float = 1.0 / 255.0
        for i in 0..<plane {
            let r = (Float(rgba[i * 4]) * inv255 - 0.485) / 0.229
            let g = (Float(rgba[i * 4 + 1]) * inv255 - 0.456) / 0.224
            let b = (Float(rgba[i * 4 + 2]) * inv255 - 0.406) / 0.225
            chw[i] = b
            chw[plane + i] = g
            chw[2 * plane + i] = r
        }

        let b64 = Self.floatArrayToBase64(chw)
        guard let detResp = try? await LocalONNXRuntimeBridge.shared.executeMethod(
            "runPPOCRDet",
            payload: [
                "chwFloatBase64": b64,
                "width": detW,
                "height": detH,
                "thresh": 0.30,
                "boxThresh": 0.50,
                "unclipRatio": 1.50
            ],
            highPriority: false
        ),
              let rawBoxes = detResp["boxes"] as? [[String: Any]],
              !rawBoxes.isEmpty else {
            return []
        }

        var results: [LocalPPOCRDetectedBlock] = []
        results.reserveCapacity(rawBoxes.count)

        for box in rawBoxes {
            guard let x0 = (box["x0"] as? NSNumber)?.doubleValue,
                  let y0 = (box["y0"] as? NSNumber)?.doubleValue,
                  let x1 = (box["x1"] as? NSNumber)?.doubleValue,
                  let y1 = (box["y1"] as? NSNumber)?.doubleValue else {
                continue
            }
            let nx0 = max(0.0, min(1.0, x0 / Double(scaledW)))
            let ny0 = max(0.0, min(1.0, y0 / Double(scaledH)))
            let nx1 = max(0.0, min(1.0, x1 / Double(scaledW)))
            let ny1 = max(0.0, min(1.0, y1 / Double(scaledH)))
            let nw = nx1 - nx0
            let nh = ny1 - ny0
            guard nw >= 0.008, nh >= 0.008 else { continue }

            let pxRect = CGRect(
                x: floor(nx0 * Double(srcW)),
                y: floor(ny0 * Double(srcH)),
                width: ceil(nw * Double(srcW)),
                height: ceil(nh * Double(srcH))
            ).intersection(CGRect(x: 0, y: 0, width: srcW, height: srcH))
            guard pxRect.width >= 8, pxRect.height >= 8,
                  let cropped = cgImage.cropping(to: pxRect) else {
                continue
            }

            let recInput: CGImage
            if cropped.height > Int(Double(cropped.width) * 1.5),
               let rotated = Self.rotateCGImage90CounterClockwise(cropped) {
                recInput = rotated
            } else {
                recInput = cropped
            }

            if let rec = await recognizeTextPPOCR(cgImage: recInput),
               !rec.text.isEmpty {
                let detScore = Float((box["score"] as? NSNumber)?.doubleValue ?? 0.6)
                let combinedConf = max(0.1, min(1.0, (detScore + rec.confidence) * 0.5))
                results.append(
                    LocalPPOCRDetectedBlock(
                        normalizedRect: CGRect(x: nx0, y: ny0, width: nw, height: nh),
                        text: rec.text,
                        confidence: combinedConf
                    )
                )
            }
        }
        return results
    }

    private static func rotateCGImage90CounterClockwise(_ src: CGImage) -> CGImage? {
        let outW = src.height
        let outH = src.width
        guard outW >= 8, outH >= 8 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.translateBy(x: 0, y: CGFloat(outH))
        ctx.rotate(by: -.pi / 2.0)
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: src.width, height: src.height))
        return ctx.makeImage()
    }

    private func loadPPOCRCharacterDict() async -> [String]? {
        cacheLock.lock()
        if let cached = ppocrCharDictCache {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        guard let ymlURL = await LocalAIModelManager.ensurePPOCRDictionaryIfNeeded(),
              let raw = try? String(contentsOf: ymlURL, encoding: .utf8) else {
            return nil
        }

        var chars: [String] = []
        chars.reserveCapacity(6_900)
        var insideDict = false
        for line in raw.components(separatedBy: .newlines) {
            if !insideDict {
                if line.contains("character_dict:") {
                    insideDict = true
                }
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("- ") || trimmed == "-" else {
                if !trimmed.isEmpty && !line.hasPrefix("  ") {
                    break
                }
                continue
            }
            var item = trimmed == "-" ? " " : String(trimmed.dropFirst(2))
            if item.count >= 2 && item.hasPrefix("'") && item.hasSuffix("'") {
                item = String(item.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
            } else if item.count >= 2 && item.hasPrefix("\"") && item.hasSuffix("\"") {
                item = String(item.dropFirst().dropLast())
            }
            chars.append(item)
        }
        guard chars.count > 100 else { return nil }
        cacheLock.lock()
        ppocrCharDictCache = chars
        cacheLock.unlock()
        return chars
    }

    // MARK: 6. HT-Demucs FT Vocals Separation (`htdemucs-ft-vocals-onnx` — 7.8s 25% Overlap-Add)

    /// Separates vocals and instrumental stems at 44.1 kHz stereo using `htdemucs_ft_vocals_fp16weights.onnx`
    /// in 7.8s (`343,980` sample) chunks with 25% overlap-add windowing, caching results in `Caches/VocalStems/`.
    func separateVocalsDemucs(
        audioURL: URL,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> (instrumentalURL: URL, vocalsURL: URL) {
        let isInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("htdemucs-ft-vocals-onnx")
        }
        guard isInstalled else {
            throw LocalAIRuntimeError.modelNotInstalled("HT-Demucs FT Vocals ONNX")
        }

        let fm = FileManager.default
        let cachesRoot = fm.urls(for: .cachesDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let stemsDir = cachesRoot.appendingPathComponent("VocalStems", isDirectory: true)
        try fm.createDirectory(at: stemsDir, withIntermediateDirectories: true)

        let attrs = try? fm.attributesOfItem(atPath: audioURL.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let modTime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let keyInput = "\(audioURL.standardizedFileURL.path)|\(fileSize)|\(Int64(modTime))"
        let digest = SHA256.hash(data: Data(keyInput.utf8))
        let cacheKey = digest.map { String(format: "%02x", $0) }.joined().prefix(24)

        let instrumentalURL = stemsDir.appendingPathComponent("\(cacheKey)_instrumental.wav")
        let vocalsURL = stemsDir.appendingPathComponent("\(cacheKey)_vocals.wav")
        if let instSize = (try? fm.attributesOfItem(atPath: instrumentalURL.path)[.size] as? NSNumber)?.int64Value,
           let vocSize = (try? fm.attributesOfItem(atPath: vocalsURL.path)[.size] as? NSNumber)?.int64Value,
           instSize > 44, vocSize > 44 {
            progress?(1.0)
            return (instrumentalURL: instrumentalURL, vocalsURL: vocalsURL)
        }

        try Task.checkCancellation()
        progress?(0.02)
        let (srcL, srcR) = try Self.decodeStereo44100Float(audioURL: audioURL)
        let totalFrames = min(srcL.count, srcR.count)
        guard totalFrames > 0 else {
            throw LocalAIRuntimeError.emptyInput
        }

        let segLen = 343_980
        let overlap = segLen / 4 // 25% overlap (85,995 samples)
        let hop = segLen - overlap // 257,985 samples

        var chunkStarts: [Int] = [0]
        if totalFrames > segLen {
            var pos = hop
            while pos + segLen < totalFrames {
                chunkStarts.append(pos)
                pos += hop
            }
            let lastStart = max(0, totalFrames - segLen)
            if chunkStarts.last != lastStart {
                chunkStarts.append(lastStart)
            }
        }

        // Canonical symmetric triangular overlap-add weight window for click-free stem reconstruction
        var window = [Float](repeating: 1.0, count: segLen)
        let half = segLen / 2
        let denom = Float(max(1, half))
        for i in 0..<segLen {
            let ramp = i < half ? Float(i + 1) : Float(segLen - i)
            window[i] = max(1e-4, ramp / denom)
        }

        var vocL = [Float](repeating: 0, count: totalFrames)
        var vocR = [Float](repeating: 0, count: totalFrames)
        var instL = [Float](repeating: 0, count: totalFrames)
        var instR = [Float](repeating: 0, count: totalFrames)
        var weightSum = [Float](repeating: 0, count: totalFrames)

        var mixPlanar = [Float](repeating: 0, count: 2 * segLen)
        let totalChunks = max(1, chunkStarts.count)

        for (chunkIdx, start) in chunkStarts.enumerated() {
            try Task.checkCancellation()
            let validLen = min(segLen, totalFrames - start)
            mixPlanar.withUnsafeMutableBufferPointer { buf in
                buf.initialize(repeating: 0)
            }
            for i in 0..<validLen {
                mixPlanar[i] = srcL[start + i]
                mixPlanar[segLen + i] = srcR[start + i]
            }

            let mixB64 = Self.floatArrayToBase64(mixPlanar)
            let resp = try await LocalONNXRuntimeBridge.shared.executeMethod(
                "runDemucsChunk",
                payload: [
                    "mixFloatBase64": mixB64,
                    "segmentLength": segLen
                ],
                priority: 1
            )
            try Task.checkCancellation()

            guard let vocB64 = resp["vocalsFloatBase64"] as? String,
                  let instB64 = resp["instrumentalFloatBase64"] as? String,
                  let vocChunk = Self.base64ToFloatArray(vocB64),
                  let instChunk = Self.base64ToFloatArray(instB64),
                  vocChunk.count >= 2 * segLen,
                  instChunk.count >= 2 * segLen else {
                throw LocalAIRuntimeError.bridgeExecutionFailed("HT-Demucs trả về dữ liệu tách giọng không hợp lệ.")
            }

            for i in 0..<validLen {
                let w = window[i]
                let dst = start + i
                vocL[dst] += vocChunk[i] * w
                vocR[dst] += vocChunk[segLen + i] * w
                instL[dst] += instChunk[i] * w
                instR[dst] += instChunk[segLen + i] * w
                weightSum[dst] += w
            }
            progress?(min(0.95, 0.05 + 0.90 * (Double(chunkIdx + 1) / Double(totalChunks))))
        }

        for i in 0..<totalFrames {
            let w = weightSum[i]
            if w > 1e-6 {
                let inv = 1.0 / w
                vocL[i] *= inv
                vocR[i] *= inv
                instL[i] *= inv
                instR[i] *= inv
            }
        }

        try Self.writeStereoPCM16WAV(left: instL, right: instR, sampleRate: 44_100, to: instrumentalURL)
        try Self.writeStereoPCM16WAV(left: vocL, right: vocR, sampleRate: 44_100, to: vocalsURL)
        progress?(1.0)
        return (instrumentalURL: instrumentalURL, vocalsURL: vocalsURL)
    }

    private static func decodeStereo44100Float(audioURL: URL) throws -> (left: [Float], right: [Float]) {
        let inputFile = try AVAudioFile(forReading: audioURL)
        let inFormat = inputFile.processingFormat
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 2,
            interleaved: false
        ), let converter = AVAudioConverter(from: inFormat, to: targetFormat) else {
            throw LocalAIRuntimeError.bridgeExecutionFailed("Không khởi tạo được bộ giải mã stereo 44.1 kHz.")
        }

        let estimatedOutFrames = Int(Double(inputFile.length) * (44_100.0 / max(1.0, inFormat.sampleRate))) + 4_096
        var left: [Float] = []
        var right: [Float] = []
        left.reserveCapacity(max(0, estimatedOutFrames))
        right.reserveCapacity(max(0, estimatedOutFrames))

        let readCap: AVAudioFrameCount = 16_384
        let outCap: AVAudioFrameCount = 16_384
        guard let readBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: readCap),
              let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCap) else {
            throw LocalAIRuntimeError.bridgeExecutionFailed("Không cấp phát được bộ đệm giải mã âm thanh.")
        }

        var inputEOF = false
        while true {
            outBuf.frameLength = 0
            var convError: NSError?
            let status = converter.convert(to: outBuf, error: &convError) { _, outStatus in
                if inputEOF {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    readBuf.frameLength = 0
                    try inputFile.read(into: readBuf, frameCount: readCap)
                    if readBuf.frameLength == 0 {
                        inputEOF = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return readBuf
                } catch {
                    inputEOF = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
            }
            if let convError { throw convError }
            let count = Int(outBuf.frameLength)
            if count > 0, let channels = outBuf.floatChannelData {
                let lPtr = channels[0]
                let rPtr = targetFormat.channelCount > 1 ? channels[1] : channels[0]
                left.append(contentsOf: UnsafeBufferPointer(start: lPtr, count: count))
                right.append(contentsOf: UnsafeBufferPointer(start: rPtr, count: count))
            }
            if status == .endOfStream || status == .error || (count == 0 && inputEOF) {
                break
            }
        }
        return (left: left, right: right)
    }

    private static func writeStereoPCM16WAV(
        left: [Float],
        right: [Float],
        sampleRate: Int,
        to destinationURL: URL
    ) throws {
        let frameCount = min(left.count, right.count)
        let pcmByteCount = frameCount * 4
        var wav = Data(capacity: 44 + pcmByteCount)
        let byteRate = UInt32(sampleRate * 4)
        let dataSize = UInt32(truncatingIfNeeded: pcmByteCount)
        let riffSize = UInt32(36) &+ dataSize

        func appendASCII(_ s: String) { wav.append(contentsOf: s.utf8) }
        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendU32(riffSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendU32(16)
        appendU16(1) // PCM
        appendU16(2) // Stereo
        appendU32(UInt32(sampleRate))
        appendU32(byteRate)
        appendU16(4) // Block align
        appendU16(16) // Bits per sample
        appendASCII("data")
        appendU32(dataSize)

        var pcmBytes = [UInt8](repeating: 0, count: pcmByteCount)
        for i in 0..<frameCount {
            let lv = left[i].isFinite ? min(1.0, max(-1.0, left[i])) : 0
            let rv = right[i].isFinite ? min(1.0, max(-1.0, right[i])) : 0
            let l16 = Int16(max(-32_768, min(32_767, Int((lv * 32_767.0).rounded()))))
            let r16 = Int16(max(-32_768, min(32_767, Int((rv * 32_767.0).rounded()))))
            let lu = UInt16(bitPattern: l16)
            let ru = UInt16(bitPattern: r16)
            let off = i * 4
            pcmBytes[off] = UInt8(lu & 0xFF)
            pcmBytes[off + 1] = UInt8((lu >> 8) & 0xFF)
            pcmBytes[off + 2] = UInt8(ru & 0xFF)
            pcmBytes[off + 3] = UInt8((ru >> 8) & 0xFF)
        }
        wav.append(contentsOf: pcmBytes)
        try wav.write(to: destinationURL, options: .atomic)
    }

    // MARK: 7. Comic Text Detector (`comic-text-detector-onnx` — 1024×1024 Speech Bubble Detection)

    /// Detects normalized (`0...1`, top-left origin) speech bubble / text block rects using `comictextdetector.onnx`
    /// when the optional pack is installed; returns `[]` cleanly when uninstalled or on failure.
    func detectComicTextBubbles(cgImage: CGImage) async -> [CGRect] {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW >= 16, srcH >= 16 else { return [] }
        let isInstalled = await MainActor.run {
            LocalAIModelManager.shared.installedPackIDs.contains("comic-text-detector-onnx")
        }
        guard isInstalled else { return [] }

        let inputSize = 1024
        let scale = min(Double(inputSize) / Double(srcW), Double(inputSize) / Double(srcH))
        let scaledW = max(1, min(inputSize, Int((Double(srcW) * scale).rounded())))
        let scaledH = max(1, min(inputSize, Int((Double(srcH) * scale).rounded())))

        var rgba = [UInt8](repeating: 0, count: inputSize * inputSize * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let rendered: Bool = rgba.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: inputSize,
                      height: inputSize,
                      bitsPerComponent: 8,
                      bytesPerRow: inputSize * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            // CGContext origin is bottom-left: place scaled image at top-left so memory y=0 matches image top.
            ctx.draw(cgImage, in: CGRect(x: 0, y: inputSize - scaledH, width: scaledW, height: scaledH))
            return true
        }
        guard rendered else { return [] }

        let plane = inputSize * inputSize
        var chw = [Float](repeating: 0, count: 3 * plane)
        let inv255: Float = 1.0 / 255.0
        for i in 0..<plane {
            let off = i * 4
            chw[i] = Float(rgba[off]) * inv255
            chw[plane + i] = Float(rgba[off + 1]) * inv255
            chw[2 * plane + i] = Float(rgba[off + 2]) * inv255
        }

        let b64 = Self.floatArrayToBase64(chw)
        guard let resp = try? await LocalONNXRuntimeBridge.shared.executeMethod(
            "runComicTextDet",
            payload: [
                "chwFloatBase64": b64,
                "inputSize": inputSize,
                "scaledWidth": scaledW,
                "scaledHeight": scaledH,
                "confThresh": 0.40,
                "iouThresh": 0.35
            ],
            priority: 1
        ),
              let rawBoxes = resp["boxes"] as? [[String: Any]],
              !rawBoxes.isEmpty else {
            return []
        }

        var rects: [CGRect] = []
        rects.reserveCapacity(rawBoxes.count)
        for box in rawBoxes {
            guard let x = (box["x"] as? NSNumber)?.doubleValue,
                  let y = (box["y"] as? NSNumber)?.doubleValue,
                  let w = (box["w"] as? NSNumber)?.doubleValue,
                  let h = (box["h"] as? NSNumber)?.doubleValue else {
                continue
            }
            let nx = max(0.0, min(1.0, x))
            let ny = max(0.0, min(1.0, y))
            let nw = max(0.0, min(1.0 - nx, w))
            let nh = max(0.0, min(1.0 - ny, h))
            guard nw >= 0.008, nh >= 0.008 else { continue }
            rects.append(CGRect(x: nx, y: ny, width: nw, height: nh))
        }
        return rects.sorted { a, b in
            if abs(a.minY - b.minY) > 0.03 { return a.minY < b.minY }
            return a.minX < b.minX
        }
    }

    private static func floatArrayToBase64(_ array: [Float]) -> String {
        array.withUnsafeBufferPointer { buf in
            Data(buffer: buf).base64EncodedString()
        }
    }

    private static func base64ToFloatArray(_ b64: String) -> [Float]? {
        guard let data = Data(base64Encoded: b64), data.count >= 4, data.count % 4 == 0 else {
            return nil
        }
        let count = data.count / 4
        var out = [Float](repeating: 0, count: count)
        out.withUnsafeMutableBytes { dst in
            _ = data.copyBytes(to: dst)
        }
        return out
    }
}
