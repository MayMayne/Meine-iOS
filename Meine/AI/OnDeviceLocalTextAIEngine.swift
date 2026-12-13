import Foundation
import NaturalLanguage
import Observation
import SwiftUI
import UIKit
#if canImport(Translation)
import Translation
#endif

// MARK: - Persistent Warm Apple TranslationSession Bridge (iOS 18.0+ Neural Engine, Zero API Key)

struct LocalTranslationJob: Sendable {
    let id: UUID
    let sourceCode: String
    let targetCode: String
    let segments: [String]
    let allowInteractiveDownload: Bool
    let continuation: CheckedContinuation<Result<[String], Error>, Never>
}

enum LocalOnDeviceTextAIError: LocalizedError, Sendable {
    case hostNotMounted
    case languagePairUnsupported(String, String)
    case languagePackNotInstalled(String, String)
    case sessionTimedOut

    var errorDescription: String? {
        switch self {
        case .hostNotMounted:
            return "Cầu nối Dịch thuật cục bộ iOS chưa sẵn sàng."
        case .languagePairUnsupported(let src, let dst):
            return "Hệ điều hành iOS chưa hỗ trợ dịch trực tiếp cặp ngôn ngữ \(src) → \(dst) offline."
        case .languagePackNotInstalled(let src, let dst):
            return "Chưa tải gói ngôn ngữ Offline iOS (\(src) → \(dst)). Vào Cài đặt iOS › Ứng dụng › Dịch thuật › Ngôn ngữ đã tải về để dùng khi mất mạng."
        case .sessionTimedOut:
            return "Quá thời gian chờ phiên dịch cục bộ trên thiết bị."
        }
    }
}

@MainActor
@Observable
final class AppleTranslationSessionBridge {
    static let shared = AppleTranslationSessionBridge()

    #if canImport(Translation)
    var configuration: TranslationSession.Configuration?
    #endif
    private(set) var isHostMounted: Bool = false

    private var activePairKey: String?
    private var streamContinuation: AsyncStream<LocalTranslationJob>.Continuation?
    private var pendingJobsForNextStream: [LocalTranslationJob] = []

    private init() {}

    func markHostMounted(_ mounted: Bool) {
        isHostMounted = mounted
        if !mounted {
            failAllPending(with: LocalOnDeviceTextAIError.hostNotMounted)
        }
    }

    func enqueue(_ job: LocalTranslationJob) {
        #if canImport(Translation)
        guard isHostMounted else {
            job.continuation.resume(returning: .failure(LocalOnDeviceTextAIError.hostNotMounted))
            return
        }
        let pairKey = "\(job.sourceCode)->\(job.targetCode)"
        if activePairKey == pairKey, let cont = streamContinuation {
            cont.yield(job)
            return
        }

        // Switch language pair cleanly: finish previous stream and open a warm session for the new pair
        streamContinuation?.finish()
        streamContinuation = nil
        activePairKey = pairKey
        pendingJobsForNextStream.append(job)

        let srcLang = Locale.Language(identifier: job.sourceCode)
        let dstLang = Locale.Language(identifier: job.targetCode)
        if var existing = configuration,
           existing.source == srcLang,
           existing.target == dstLang {
            existing.invalidate()
            configuration = existing
        } else {
            configuration = TranslationSession.Configuration(source: srcLang, target: dstLang)
        }
        #else
        job.continuation.resume(returning: .failure(LocalOnDeviceTextAIError.hostNotMounted))
        #endif
    }

    #if canImport(Translation)
    func handleSession(_ session: TranslationSession) async {
        let (stream, continuation) = AsyncStream<LocalTranslationJob>.makeStream()
        self.streamContinuation = continuation

        let queued = pendingJobsForNextStream
        pendingJobsForNextStream.removeAll()
        for job in queued {
            continuation.yield(job)
        }

        for await job in stream {
            do {
                if job.allowInteractiveDownload {
                    try? await session.prepareTranslation()
                }
                let requests: [TranslationSession.Request] = job.segments.enumerated().map { idx, text in
                    TranslationSession.Request(sourceText: text, clientIdentifier: "\(idx)")
                }
                let responses = try await session.translations(from: requests)
                var mapped = job.segments
                for (pos, resp) in responses.enumerated() {
                    if let cid = resp.clientIdentifier, let idx = Int(cid), mapped.indices.contains(idx) {
                        mapped[idx] = resp.targetText
                    } else if mapped.indices.contains(pos) {
                        mapped[pos] = resp.targetText
                    }
                }
                job.continuation.resume(returning: .success(mapped))
            } catch {
                job.continuation.resume(returning: .failure(error))
            }
        }
    }
    #endif

    private func failAllPending(with error: Error) {
        let queued = pendingJobsForNextStream
        pendingJobsForNextStream.removeAll()
        for job in queued {
            job.continuation.resume(returning: .failure(error))
        }
        streamContinuation?.finish()
        streamContinuation = nil
        activePairKey = nil
    }
}

/// Invisible `0×0` host view mounted once on `RootTabView` so programmatic on-device `TranslationSession`
/// stays warm across Cinema, Shorts, Manga, Novel, and Audio without recreating XPC sessions per cue.
struct AppleTranslationHostView: View {
    @State private var bridge = AppleTranslationSessionBridge.shared

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                bridge.markHostMounted(true)
            }
            #if canImport(Translation)
            .translationTask(bridge.configuration) { session in
                await bridge.handleSession(session)
            }
            #endif
    }
}

// MARK: - Actor-Serialized On-Device Text, Translation, Summary & Lyric Gloss Engine

actor OnDeviceLocalTextAIEngine {
    static let shared = OnDeviceLocalTextAIEngine()

    private init() {}

    // MARK: 1. Deterministic Source & Target Language Identification

    nonisolated static func canonicalTargetLanguageCode(from targetLanguageName: String) -> String {
        let low = targetLanguageName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if low.isEmpty || low.contains("việt") || low.contains("viet") || low == "vi" || low.hasPrefix("vi-") {
            return "vi"
        }
        if low.contains("english") || low.contains("tiếng anh") || low == "en" || low.hasPrefix("en-") {
            return "en"
        }
        if low.contains("nhật") || low.contains("japan") || low == "ja" {
            return "ja"
        }
        if low.contains("hàn") || low.contains("korea") || low == "ko" {
            return "ko"
        }
        if low.contains("trung") || low.contains("chinese") || low == "zh" || low.hasPrefix("zh-") {
            return "zh-Hans"
        }
        if low.contains("pháp") || low.contains("french") || low == "fr" {
            return "fr"
        }
        if low.contains("tây ban nha") || low.contains("spanish") || low == "es" {
            return "es"
        }
        if low.contains("đức") || low.contains("german") || low == "de" {
            return "de"
        }
        if low.contains("thái") || low.contains("thai") || low == "th" {
            return "th"
        }
        if low.contains("nga") || low.contains("russian") || low == "ru" {
            return "ru"
        }
        return "vi"
    }

    /// Identifies the concrete BCP-47 source language code without ever returning `nil` (prevents `unableToIdentifyLanguage` on short anime/manga interjections).
    nonisolated static func detectSourceLanguageCode(for segments: [String], excluding targetCode: String = "vi") -> String {
        let sample = segments.prefix(24).joined(separator: "\n")
        var kanaCount = 0
        var hangulCount = 0
        var hanCount = 0
        var thaiCount = 0
        var cyrillicCount = 0
        var arabicCount = 0
        var vietDiacriticCount = 0
        var latinCount = 0

        let vietSpecificScalars: Set<UInt32> = [
            0x0110, 0x0111, 0x01A0, 0x01A1, 0x01AF, 0x01B0,
            0x0102, 0x0103
        ]

        for scalar in sample.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) || (0x31F0...0x31FF).contains(v) || (0xFF66...0xFF9F).contains(v) {
                kanaCount += 1
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) {
                hangulCount += 1
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                hanCount += 1
            } else if (0x0E00...0x0E7F).contains(v) {
                thaiCount += 1
            } else if (0x0400...0x04FF).contains(v) {
                cyrillicCount += 1
            } else if (0x0600...0x06FF).contains(v) {
                arabicCount += 1
            } else if (0x1EA0...0x1EF9).contains(v) || vietSpecificScalars.contains(v) {
                vietDiacriticCount += 1
                latinCount += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) || (0x00C0...0x024F).contains(v) {
                latinCount += 1
            }
        }

        if kanaCount >= 1 { return "ja" }
        if hangulCount >= 1 { return "ko" }
        if hanCount >= 1 && hanCount >= latinCount / 3 { return "zh-Hans" }
        if thaiCount >= 2 { return "th" }
        if cyrillicCount >= 2 { return "ru" }
        if arabicCount >= 2 { return "ar" }
        if vietDiacriticCount >= 2 { return "vi" }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(sample.prefix(1_200)))
        if let dominant = recognizer.dominantLanguage {
            switch dominant {
            case .japanese: return "ja"
            case .korean: return "ko"
            case .simplifiedChinese: return "zh-Hans"
            case .traditionalChinese: return "zh-Hant"
            case .english: return "en"
            case .french: return "fr"
            case .spanish: return "es"
            case .german: return "de"
            case .italian: return "it"
            case .portuguese: return "pt"
            case .indonesian: return "id"
            case .russian: return "ru"
            case .thai: return "th"
            case .arabic: return "ar"
            case .vietnamese: return "vi"
            default: break
            }
        }
        return targetCode == "en" ? "ja" : "en"
    }

    // MARK: 2. Batch Translation With Glossary & Tiered Resilience

    func translateBatch(
        segments: [String],
        targetLanguageName: String = "tiếng Việt",
        sourceLanguageHint: String? = nil,
        context: StoryAIContext? = nil
    ) async throws -> [String] {
        guard !segments.isEmpty else { return [] }

        let targetCode = Self.canonicalTargetLanguageCode(from: targetLanguageName)
        let nonEmptyIndices = segments.indices.filter {
            !segments[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !nonEmptyIndices.isEmpty else { return segments }

        // Pre-apply user/story glossary substitutions on names & terms
        let glossaryEntries = (context?.allGlossaryEntries ?? [])
            .filter { !$0.original.isEmpty && !$0.translated.isEmpty }
            .sorted { $0.original.count > $1.original.count }

        let workingSegments: [String] = nonEmptyIndices.map { idx in
            var s = segments[idx]
            for entry in glossaryEntries where entry.original.count >= 2 {
                if s.contains(entry.original) {
                    s = s.replacingOccurrences(of: entry.original, with: entry.translated)
                }
            }
            return s
        }

        let resolvedSource: String = {
            if let hint = sourceLanguageHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !hint.isEmpty, hint != "auto" {
                if hint.hasPrefix("ja") || hint.contains("nhật") { return "ja" }
                if hint.hasPrefix("ko") || hint.contains("hàn") { return "ko" }
                if hint.hasPrefix("zh") || hint.contains("trung") { return "zh-Hans" }
                if hint.hasPrefix("en") || hint.contains("anh") { return "en" }
                if hint.hasPrefix("vi") || hint.contains("việt") { return "vi" }
            }
            return Self.detectSourceLanguageCode(for: workingSegments, excluding: targetCode)
        }()

        // Already in target language -> instant 0ms return
        if resolvedSource == targetCode || (resolvedSource.hasPrefix("vi") && targetCode == "vi") {
            var out = segments
            for (pos, origIdx) in nonEmptyIndices.enumerated() {
                out[origIdx] = workingSegments[pos]
            }
            return out
        }

        // Tier 1: Programmatic On-Device Apple Neural Engine `TranslationSession` (iOS 18.0+)
        if let appleTranslated = await tryAppleOnDeviceTranslation(
            segments: workingSegments,
            sourceCode: resolvedSource,
            targetCode: targetCode
        ) {
            var out = segments
            for (pos, origIdx) in nonEmptyIndices.enumerated() where appleTranslated.indices.contains(pos) {
                let candidate = Self.postPolishGlossary(appleTranslated[pos], entries: glossaryEntries)
                out[origIdx] = candidate.isEmpty ? workingSegments[pos] : candidate
            }
            return out
        }

        // Tier 2: Keyless Web NMT fallback when device is online & iOS offline language pack hasn't been installed yet (or on Simulator)
        if let webFallback = try? await NonAITranslator.translateGoogleWeb(workingSegments, targetLang: targetCode),
           webFallback.count == workingSegments.count {
            var out = segments
            for (pos, origIdx) in nonEmptyIndices.enumerated() {
                let candidate = Self.postPolishGlossary(webFallback[pos], entries: glossaryEntries)
                out[origIdx] = candidate.isEmpty ? workingSegments[pos] : candidate
            }
            return out
        }

        // Tier 3: Strictly offline without iOS language pack downloaded -> apply built-in offline phrasebook if matched, else transparent error
        if let phraseTranslated = Self.tryBuiltInOfflinePhraseFallback(workingSegments, targetCode: targetCode) {
            var out = segments
            for (pos, origIdx) in nonEmptyIndices.enumerated() {
                out[origIdx] = phraseTranslated[pos]
            }
            return out
        }

        throw LocalOnDeviceTextAIError.languagePackNotInstalled(resolvedSource, targetCode)
    }

    private func tryAppleOnDeviceTranslation(
        segments: [String],
        sourceCode: String,
        targetCode: String
    ) async -> [String]? {
        #if canImport(Translation)
        let isMountedAndForeground = await MainActor.run {
            AppleTranslationSessionBridge.shared.isHostMounted
                && UIApplication.shared.applicationState != .background
        }
        guard isMountedAndForeground else { return nil }

        let availability = LanguageAvailability()
        let srcLang = Locale.Language(identifier: sourceCode)
        let dstLang = Locale.Language(identifier: targetCode)
        let status = await availability.status(for: srcLang, to: dstLang)

        let allowInteractive: Bool
        switch status {
        case .installed:
            allowInteractive = false
        case .supported:
            // Only attempt system pack preparation when no modal sheet is blocking presentation
            let hasPresentedModal = await MainActor.run {
                guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                      let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController else {
                    return true
                }
                return root.presentedViewController != nil
            }
            if hasPresentedModal {
                return nil
            }
            allowInteractive = true
        case .unsupported:
            return nil
        @unknown default:
            return nil
        }

        let jobResult: Result<[String], Error> = await withCheckedContinuation { continuation in
            let lock = NSLock()
            var didResume = false

            let safeContTask = Task {
                try? await Task.sleep(nanoseconds: 6_500_000_000)
                lock.lock()
                let shouldTimeout = !didResume
                if shouldTimeout { didResume = true }
                lock.unlock()
                if shouldTimeout {
                    continuation.resume(returning: .failure(LocalOnDeviceTextAIError.sessionTimedOut))
                }
            }

            Task { @MainActor in
                let wrapped: CheckedContinuation<Result<[String], Error>, Never>
                _ = safeContTask
                // Bridge through intermediate continuation guarded against timeout double-resume
                let res: Result<[String], Error> = await withCheckedContinuation { inner in
                    let job = LocalTranslationJob(
                        id: UUID(),
                        sourceCode: sourceCode,
                        targetCode: targetCode,
                        segments: segments,
                        allowInteractiveDownload: allowInteractive,
                        continuation: inner
                    )
                    AppleTranslationSessionBridge.shared.enqueue(job)
                }
                safeContTask.cancel()
                lock.lock()
                let canResume = !didResume
                if canResume { didResume = true }
                lock.unlock()
                if canResume {
                    continuation.resume(returning: res)
                }
                _ = Optional<CheckedContinuation<Result<[String], Error>, Never>>.none as Any
                _ = wrappedTypeAnchor
            }
        }

        if case .success(let translated) = jobResult, translated.count == segments.count {
            return translated
        }
        return nil
        #else
        _ = segments
        _ = sourceCode
        _ = targetCode
        return nil
        #endif
    }

    private nonisolated static let wrappedTypeAnchor: Int = 0

    private nonisolated static func postPolishGlossary(_ text: String, entries: [GlossaryEntry]) -> String {
        var out = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !out.isEmpty else { return out }
        for entry in entries where !entry.original.isEmpty && !entry.translated.isEmpty {
            if out.contains(entry.original) {
                out = out.replacingOccurrences(of: entry.original, with: entry.translated)
            }
        }
        return out
    }

    private nonisolated static let commonOfflineExpressions: [String: String] = [
        "hello": "Xin chào",
        "hi": "Chào",
        "thank you": "Cảm ơn bạn",
        "thanks": "Cảm ơn",
        "sorry": "Xin lỗi",
        "i'm sorry": "Tôi xin lỗi",
        "good morning": "Chào buổi sáng",
        "good night": "Chúc ngủ ngon",
        "goodbye": "Tạm biệt",
        "wait": "Chờ đã",
        "stop": "Dừng lại",
        "help": "Cứu với",
        "what": "Cái gì",
        "why": "Tại sao",
        "yes": "Vâng",
        "no": "Không",
        "ありがとう": "Cảm ơn",
        "ありがとうございます": "Cảm ơn rất nhiều",
        "すみません": "Xin lỗi",
        "ごめんなさい": "Xin lỗi",
        "おはよう": "Chào buổi sáng",
        "こんにちは": "Xin chào",
        "さようなら": "Tạm biệt",
        "待って": "Chờ đã",
        "なに": "Cái gì",
        "何": "Cái gì",
        "えっ": "Hả",
        "本当": "Thật sao",
        "大好き": "Thích lắm",
        "고마워": "Cảm ơn",
        "감사합니다": "Cảm ơn",
        "미안해": "Xin lỗi",
        "안녕": "Xin chào",
        "뭐야": "Cái gì vậy",
        "잠깐만": "Chờ một chút",
        "谢谢": "Cảm ơn",
        "对不起": "Xin lỗi",
        "你好": "Xin chào",
        "什么": "Cái gì",
        "等等": "Chờ đã"
    ]

    private nonisolated static func tryBuiltInOfflinePhraseFallback(_ segments: [String], targetCode: String) -> [String]? {
        guard targetCode == "vi" else { return nil }
        var matchedAny = false
        var out: [String] = []
        out.reserveCapacity(segments.count)
        for seg in segments {
            let punctTrimmed = seg.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines)).lowercased()
            if let mapped = commonOfflineExpressions[punctTrimmed] {
                let trailingPunct = seg.reversed().prefix(while: { "!?….~".contains($0) }).reversed()
                out.append(mapped + String(trailingPunct))
                matchedAny = true
            } else {
                out.append(seg)
            }
        }
        return matchedAny ? out : nil
    }

    // MARK: 3. On-Device Extractive Chapter Summary (`NaturalLanguage` TF-IDF + Entity Tagging)

    func summarizeChapter(
        text: String,
        chapterTitle: String? = nil,
        targetLanguageName: String = "tiếng Việt",
        maxPoints: Int = 5,
        context: StoryAIContext? = nil
    ) async throws -> String {
        let cleaned = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "Chương này chưa có nội dung văn bản." }

        let sentenceTokenizer = NLTokenizer(unit: .sentence)
        sentenceTokenizer.string = cleaned
        var sentences: [String] = []
        sentenceTokenizer.enumerateTokens(in: cleaned.startIndex..<cleaned.endIndex) { range, _ in
            let s = cleaned[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if s.count >= 24 && s.count <= 420 {
                sentences.append(s)
            }
            return sentences.count < 260
        }

        if sentences.isEmpty {
            let fallbackLines = cleaned.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 16 }
            sentences = Array(fallbackLines.prefix(maxPoints))
        }
        guard !sentences.isEmpty else {
            return String(cleaned.prefix(360))
        }

        // Compute term frequency across chapter for TextRank/TF-IDF centrality
        var wordFreq: [String: Int] = [:]
        let wordTokenizer = NLTokenizer(unit: .word)
        wordTokenizer.string = cleaned
        wordTokenizer.enumerateTokens(in: cleaned.startIndex..<cleaned.endIndex) { range, _ in
            let w = cleaned[range].lowercased()
            if w.count >= 2 {
                wordFreq[w, default: 0] += 1
            }
            return true
        }

        // Named entities (characters & locations)
        let tagger = NLTagger(tagSchemes: [.nameType])
        let cappedSample = String(cleaned.prefix(8_000))
        tagger.string = cappedSample
        var namedEntities: [String] = []
        var seenEntities: Set<String> = []
        tagger.enumerateTags(
            in: cappedSample.startIndex..<cappedSample.endIndex,
            unit: .word,
            scheme: .nameType,
            options: [.omitPunctuation, .omitWhitespace, .joinNames]
        ) { tag, range in
            if tag == .personalName || tag == .placeName {
                let name = String(cappedSample[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if name.count >= 2, seenEntities.insert(name.lowercased()).inserted {
                    namedEntities.append(name)
                }
            }
            return namedEntities.count < 8
        }

        struct ScoredSentence {
            let index: Int
            let text: String
            let score: Double
        }

        let total = max(1, sentences.count)
        let scored: [ScoredSentence] = sentences.enumerated().map { idx, sent in
            let tok = NLTokenizer(unit: .word)
            tok.string = sent
            var sumTF = 0.0
            var tokenCount = 0
            tok.enumerateTokens(in: sent.startIndex..<sent.endIndex) { r, _ in
                let w = sent[r].lowercased()
                if w.count >= 2 {
                    let f = Double(wordFreq[w] ?? 1)
                    // Reward mid-frequency content words, dampen ultra-common stop words
                    if f <= Double(total) * 0.65 {
                        sumTF += log(1.0 + f)
                    }
                    tokenCount += 1
                }
                return true
            }
            let posRatio = Double(idx) / Double(total)
            let narrativeBonus: Double = (posRatio < 0.12 || posRatio > 0.85) ? 1.18 : 1.0
            let entityBonus: Double = namedEntities.contains(where: { sent.contains($0) }) ? 1.20 : 1.0
            let avgScore = (sumTF / Double(max(4, tokenCount))) * narrativeBonus * entityBonus
            return ScoredSentence(index: idx, text: sent, score: avgScore)
        }

        let chosenIndices = scored
            .sorted { $0.score > $1.score }
            .prefix(max(2, min(maxPoints, sentences.count)))
            .map(\.index)
            .sorted()

        let keySentences = chosenIndices.map { sentences[$0] }
        let translatedPoints = (try? await translateBatch(
            segments: keySentences,
            targetLanguageName: targetLanguageName,
            context: context
        )) ?? keySentences

        var outLines: [String] = []
        if let title = chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            outLines.append("Tóm tắt nhanh — \(title):")
        }
        for pt in translatedPoints {
            let cleanPt = pt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanPt.isEmpty {
                outLines.append("• \(cleanPt)")
            }
        }
        if !namedEntities.isEmpty {
            outLines.append("\nNhân vật / Địa danh nổi bật: \(namedEntities.prefix(6).joined(separator: ", ")).")
        }
        return outLines.joined(separator: "\n")
    }

    // MARK: 4. On-Device Lyric Line & Vocabulary Explanation (`NaturalLanguage` Lexical Gloss)

    func explainLyricLine(
        line: String,
        songTitle: String? = nil,
        artist: String? = nil,
        targetLanguageName: String = "tiếng Việt"
    ) async throws -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = trimmed
        var keyTerms: [String] = []
        var seenTerms: Set<String> = []
        tagger.enumerateTags(
            in: trimmed.startIndex..<trimmed.endIndex,
            unit: .word,
            scheme: .lexicalClass,
            options: [.omitPunctuation, .omitWhitespace]
        ) { tag, range in
            let word = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard word.count >= 2 else { return true }
            let isContentWord: Bool = {
                guard let tag else { return word.count >= 2 }
                return tag == .noun || tag == .verb || tag == .adjective || tag == .adverb || tag == .otherWord
            }()
            if isContentWord, seenTerms.insert(word.lowercased()).inserted {
                keyTerms.append(word)
            }
            return keyTerms.count < 5
        }

        let batchInput = [trimmed] + keyTerms
        let translated = try await translateBatch(
            segments: batchInput,
            targetLanguageName: targetLanguageName
        )

        let mainMeaning = translated.first ?? trimmed
        var lines: [String] = [
            "Nghĩa câu hát: \(mainMeaning)"
        ]
        if keyTerms.count >= 1 && translated.count == batchInput.count {
            var vocabRows: [String] = []
            for (idx, term) in keyTerms.enumerated() {
                let gloss = translated[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !gloss.isEmpty && gloss.caseInsensitiveCompare(term) != .orderedSame {
                    vocabRows.append("• \(term): \(gloss)")
                }
            }
            if !vocabRows.isEmpty {
                lines.append("\nTừ vựng trọng tâm:\n" + vocabRows.joined(separator: "\n"))
            }
        }
        _ = songTitle
        _ = artist
        return lines.joined(separator: "\n")
    }

    // MARK: 5. Semantic Prompt Router for Legacy `completePrompt` Callers

    func completeSemanticPrompt(
        system: String,
        user: String,
        jsonMode: Bool = false
    ) async throws -> String {
        let sysLow = system.lowercased()
        let usrTrimmed = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !usrTrimmed.isEmpty else { return "" }

        // Case A: Chapter / article summarization prompt
        if sysLow.contains("tóm tắt") || sysLow.contains("summarize") || sysLow.contains("summary") {
            return try await summarizeChapter(text: usrTrimmed)
        }

        // Case B: Lyric gloss / vocabulary explanation prompt
        if sysLow.contains("giải thích") || sysLow.contains("từ vựng") || sysLow.contains("câu hát") || sysLow.contains("explain") || sysLow.contains("gloss") {
            let targetLine: String = {
                for line in usrTrimmed.components(separatedBy: .newlines).reversed() {
                    let clean = line.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”' ").union(.whitespaces))
                    if !clean.isEmpty && !clean.lowercased().hasPrefix("bài hát:") && !clean.lowercased().hasPrefix("ca sĩ:") {
                        return clean
                    }
                }
                return usrTrimmed
            }()
            return try await explainLyricLine(line: targetLine)
        }

        // Case C: Numbered `[0] ... \n [1] ...` translation payload
        if let numberedRx = try? NSRegularExpression(pattern: #"(?m)^\s*\[(\d+)\]\s*(.+)$"#) {
            let ns = usrTrimmed as NSString
            let matches = numberedRx.matches(in: usrTrimmed, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                var indices: [String] = []
                var cleanLines: [String] = []
                for m in matches where m.numberOfRanges >= 3 {
                    indices.append(ns.substring(with: m.range(at: 1)))
                    var body = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                    // Strip optional metadata prefix like `(oval, light_bg, max 18ch): `
                    if body.hasPrefix("("), let closeRange = body.range(of: "):") {
                        body = String(body[closeRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    }
                    cleanLines.append(body)
                }
                let translated = try await translateBatch(segments: cleanLines)
                if jsonMode {
                    let items: [[String: Any]] = indices.enumerated().map { pos, idStr in
                        [
                            "i": Int(idStr) ?? pos,
                            "t": translated.indices.contains(pos) ? translated[pos] : cleanLines[pos]
                        ]
                    }
                    if let data = try? JSONSerialization.data(withJSONObject: ["b": items]),
                       let str = String(data: data, encoding: .utf8) {
                        return str
                    }
                }
                return indices.enumerated().map { pos, idStr in
                    let t = translated.indices.contains(pos) ? translated[pos] : cleanLines[pos]
                    return "[\(idStr)] \(t)"
                }.joined(separator: "\n")
            }
        }

        // Case D: Direct single/multi-paragraph translation
        let paragraphs = usrTrimmed.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let translated = try await translateBatch(segments: paragraphs)
        return translated.joined(separator: "\n\n")
    }
}
