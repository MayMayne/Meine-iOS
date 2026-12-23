import Foundation
import SwiftUI
import UIKit

// MARK: - Ổ Dịch Thuật: Persistent Background Multi-Media Translation Engine

enum TranslationMediaKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case movie
    case manga
    case novel
    case lyrics

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .movie: return "Phim & Phụ đề"
        case .manga: return "Truyện tranh"
        case .novel: return "Truyện chữ"
        case .lyrics: return "Nhạc & Lời"
        }
    }

    var shortName: String {
        switch self {
        case .movie: return "Phim"
        case .manga: return "Manga"
        case .novel: return "Truyện"
        case .lyrics: return "Nhạc"
        }
    }

    var symbolName: String {
        switch self {
        case .movie: return "film.fill"
        case .manga: return "book.pages.fill"
        case .novel: return "text.book.closed.fill"
        case .lyrics: return "music.note"
        }
    }

    /// iOS 15-safe SF Symbol alternative for `book.pages.fill` (which is iOS 17+)
    var safeSymbolName: String {
        switch self {
        case .movie: return "film.fill"
        case .manga: return "rectangle.stack.fill"
        case .novel: return "book.closed.fill"
        case .lyrics: return "music.note"
        }
    }

    var unitLabel: String {
        switch self {
        case .movie: return "dòng"
        case .manga: return "trang"
        case .novel: return "chương"
        case .lyrics: return "câu"
        }
    }

    var accentColor: Color {
        switch self {
        case .movie: return Color(red: 0.92, green: 0.34, blue: 0.32)
        case .manga: return Color(red: 0.56, green: 0.36, blue: 0.90)
        case .novel: return Color(red: 0.16, green: 0.58, blue: 0.86)
        case .lyrics: return Color(red: 0.14, green: 0.72, blue: 0.52)
        }
    }
}

enum TranslationJobStatus: String, Codable, Sendable, Equatable {
    case queued
    case running
    case paused
    case completed
    case failed
    case cancelled

    var displayName: String {
        switch self {
        case .queued: return "Đang chờ"
        case .running: return "Đang dịch"
        case .paused: return "Tạm dừng"
        case .completed: return "Hoàn tất"
        case .failed: return "Lỗi"
        case .cancelled: return "Đã hủy"
        }
    }
}

enum TranslationHubEnginePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case activeAI
    case quickTransAI
    case quickTransPure
    case googleTranslate

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .activeAI: return "AI đang chọn"
        case .quickTransAI: return "QuickTrans + AI"
        case .quickTransPure: return "QuickTrans thuần"
        case .googleTranslate: return "Dịch nhanh (Google)"
        }
    }
}

struct TranslationHubJob: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var kind: TranslationMediaKind
    var title: String
    var subtitle: String
    var sourceID: SourceID?
    var itemID: String?
    var targetLanguage: String
    var status: TranslationJobStatus
    var completedUnits: Int
    var totalUnits: Int
    var createdAt: Date
    var updatedAt: Date
    var outputFileName: String?
    var previewSnippet: String?
    var errorMessage: String?

    var progress: Double {
        guard totalUnits > 0 else { return status == .completed ? 1.0 : 0.0 }
        return min(1.0, max(0.0, Double(completedUnits) / Double(totalUnits)))
    }

    var isActive: Bool {
        status == .queued || status == .running
    }
}

struct TranslationJobPayload: Codable, Sendable {
    var units: [String]
    var timestamps: [String]? // Preserved for .srt / .lrc lines
    var bilingual: Bool
    var engine: TranslationHubEnginePreference
}

@MainActor
final class TranslationHubManager: ObservableObject {
    static let shared = TranslationHubManager()

    private enum PrefKeys {
        static let targetLang = "meine.transhub.targetLang"
        static let enginePref = "meine.transhub.enginePref"
        static let bilingualSubtitles = "meine.transhub.bilingualSubtitles"
        static let autoApplyTranslatedSubs = "meine.transhub.autoApplySubs"
        static let novelBatchCount = "meine.transhub.novelBatchCount"
    }

    @Published private(set) var jobs: [TranslationHubJob] = []

    @Published var defaultTargetLanguage: String {
        didSet { UserDefaults.standard.set(defaultTargetLanguage, forKey: PrefKeys.targetLang) }
    }

    @Published var enginePreference: TranslationHubEnginePreference {
        didSet { UserDefaults.standard.set(enginePreference.rawValue, forKey: PrefKeys.enginePref) }
    }

    @Published var bilingualSubtitles: Bool {
        didSet { UserDefaults.standard.set(bilingualSubtitles, forKey: PrefKeys.bilingualSubtitles) }
    }

    @Published var autoApplyTranslatedSubtitles: Bool {
        didSet { UserDefaults.standard.set(autoApplyTranslatedSubtitles, forKey: PrefKeys.autoApplyTranslatedSubs) }
    }

    @Published var defaultNovelBatchCount: Int {
        didSet { UserDefaults.standard.set(defaultNovelBatchCount, forKey: PrefKeys.novelBatchCount) }
    }

    private var workerTask: Task<Void, Never>?
    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private var activeProviderConfigProvider: (() -> AIGatewayConfig)?

    private init() {
        let ud = UserDefaults.standard
        self.defaultTargetLanguage = ud.string(forKey: PrefKeys.targetLang) ?? "Tiếng Việt"
        self.enginePreference = ud.string(forKey: PrefKeys.enginePref).flatMap(TranslationHubEnginePreference.init(rawValue:)) ?? .activeAI
        self.bilingualSubtitles = ud.object(forKey: PrefKeys.bilingualSubtitles) as? Bool ?? true
        self.autoApplyTranslatedSubtitles = ud.object(forKey: PrefKeys.autoApplyTranslatedSubs) as? Bool ?? true
        let batch = ud.integer(forKey: PrefKeys.novelBatchCount)
        self.defaultNovelBatchCount = [5, 10, 15].contains(batch) ? batch : 5
        loadPersistedJobs()
    }

    func registerGatewayConfigProvider(_ provider: @escaping () -> AIGatewayConfig) {
        activeProviderConfigProvider = provider
    }

    var activeJobs: [TranslationHubJob] {
        jobs.filter { $0.status == .running || $0.status == .queued || $0.status == .paused }
    }

    var completedJobs: [TranslationHubJob] {
        jobs.filter { $0.status == .completed }
    }

    var activeBadgeCount: Int {
        jobs.filter(\.isActive).count
    }

    var activeProgressFraction: Double {
        let running = jobs.filter { $0.status == .running || $0.status == .queued }
        guard !running.isEmpty else { return 0 }
        let sum = running.reduce(0.0) { $0 + $1.progress }
        return sum / Double(running.count)
    }

    nonisolated static var rootDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MeineTranslationHub", isDirectory: true)
    }

    private nonisolated static var indexFileURL: URL {
        rootDirectoryURL.appendingPathComponent("jobs_v1.json")
    }

    private nonisolated static func payloadFileURL(for jobID: String) -> URL {
        rootDirectoryURL.appendingPathComponent("payload_\(jobID).json")
    }

    nonisolated static func outputFileURL(for fileName: String) -> URL {
        rootDirectoryURL.appendingPathComponent("outputs", isDirectory: true).appendingPathComponent(fileName)
    }

    nonisolated static func formatSRTTimestamp(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let totalMillis = Int((clamped * 1000.0).rounded())
        let ms = totalMillis % 1000
        let totalSec = totalMillis / 1000
        let s = totalSec % 60
        let m = (totalSec / 60) % 60
        let h = totalSec / 3600
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
    }

    // MARK: - Enqueue APIs (Callable from Cinema, Manga, Novel, Audio, or Ổ Dịch Thuật)

    @discardableResult
    func enqueueJob(
        kind: TranslationMediaKind,
        title: String,
        subtitle: String,
        units: [String],
        timestamps: [String]? = nil,
        sourceID: SourceID? = nil,
        itemID: String? = nil,
        targetLanguage: String? = nil,
        bilingual: Bool? = nil,
        engine: TranslationHubEnginePreference? = nil
    ) -> TranslationHubJob {
        let cleanUnits = units.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let effectiveUnits = cleanUnits.isEmpty ? [title] : cleanUnits
        let jobID = UUID().uuidString
        let now = Date()
        let job = TranslationHubJob(
            id: jobID,
            kind: kind,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.displayName : title,
            subtitle: subtitle,
            sourceID: sourceID,
            itemID: itemID,
            targetLanguage: targetLanguage ?? defaultTargetLanguage,
            status: .queued,
            completedUnits: 0,
            totalUnits: effectiveUnits.count,
            createdAt: now,
            updatedAt: now,
            outputFileName: nil,
            previewSnippet: nil,
            errorMessage: nil
        )
        let payload = TranslationJobPayload(
            units: effectiveUnits,
            timestamps: timestamps,
            bilingual: bilingual ?? bilingualSubtitles,
            engine: engine ?? enginePreference
        )
        savePayload(payload, for: jobID)
        jobs.insert(job, at: 0)
        persistJobs()
        kickWorkerIfNeeded()
        return job
    }

    @discardableResult
    func enqueueRawSubtitleFile(
        title: String,
        subtitle: String = "Phụ đề phim",
        rawContent: String,
        sourceID: SourceID? = nil,
        itemID: String? = nil
    ) -> TranslationHubJob {
        let parsed = Self.parseSRTOrLRCUnits(rawContent)
        return enqueueJob(
            kind: .movie,
            title: title,
            subtitle: subtitle,
            units: parsed.lines,
            timestamps: parsed.timestamps,
            sourceID: sourceID,
            itemID: itemID,
            bilingual: bilingualSubtitles
        )
    }

    @discardableResult
    func enqueueLyrics(
        title: String,
        artist: String,
        rawLyrics: String,
        itemID: String? = nil
    ) -> TranslationHubJob {
        let parsed = Self.parseSRTOrLRCUnits(rawLyrics)
        return enqueueJob(
            kind: .lyrics,
            title: title,
            subtitle: artist.isEmpty ? "Lời bài hát" : artist,
            units: parsed.lines,
            timestamps: parsed.timestamps,
            itemID: itemID,
            bilingual: true
        )
    }

    // MARK: - Controls (Pause, Resume, Retry, Cancel, Delete)

    func pauseJob(id: String) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        if jobs[idx].status == .running || jobs[idx].status == .queued {
            jobs[idx].status = .paused
            jobs[idx].updatedAt = Date()
            persistJobs()
        }
    }

    func resumeJob(id: String) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        if jobs[idx].status == .paused || jobs[idx].status == .failed || jobs[idx].status == .cancelled {
            jobs[idx].status = .queued
            jobs[idx].errorMessage = nil
            jobs[idx].updatedAt = Date()
            persistJobs()
            kickWorkerIfNeeded()
        }
    }

    func cancelJob(id: String) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[idx].status = .cancelled
        jobs[idx].updatedAt = Date()
        persistJobs()
    }

    func deleteJob(id: String) {
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            let job = jobs.remove(at: idx)
            try? FileManager.default.removeItem(at: Self.payloadFileURL(for: job.id))
            if let out = job.outputFileName {
                try? FileManager.default.removeItem(at: Self.outputFileURL(for: out))
            }
            persistJobs()
        }
    }

    func clearCompletedJobs() {
        let doneIDs = jobs.filter { $0.status == .completed || $0.status == .cancelled || $0.status == .failed }.map(\.id)
        for id in doneIDs {
            deleteJob(id: id)
        }
    }

    func loadTranslatedContent(for job: TranslationHubJob) -> String? {
        guard let fileName = job.outputFileName else { return nil }
        let url = Self.outputFileURL(for: fileName)
        return try? String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - Background Worker Queue

    private func kickWorkerIfNeeded() {
        guard workerTask == nil else { return }
        guard jobs.contains(where: { $0.status == .queued }) else { return }

        beginBackgroundAssertion()
        workerTask = Task { @MainActor [weak self] in
            defer {
                self?.workerTask = nil
                self?.endBackgroundAssertion()
            }
            while let self, !Task.isCancelled {
                guard let nextIdx = self.jobs.lastIndex(where: { $0.status == .queued }) else {
                    break
                }
                await self.processJob(id: self.jobs[nextIdx].id)
            }
        }
    }

    private func processJob(id: String) async {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        guard let payload = loadPayload(for: id) else {
            jobs[idx].status = .failed
            jobs[idx].errorMessage = "Không tìm thấy dữ liệu nguồn của tác vụ."
            jobs[idx].updatedAt = Date()
            persistJobs()
            return
        }

        jobs[idx].status = .running
        jobs[idx].totalUnits = max(1, payload.units.count)
        jobs[idx].updatedAt = Date()
        persistJobs()

        let targetLang = jobs[idx].targetLanguage
        let kind = jobs[idx].kind
        let gatewayCfg = activeProviderConfigProvider?() ?? .empty

        var translatedUnits: [String] = []
        translatedUnits.reserveCapacity(payload.units.count)

        let chunkSize: Int = (kind == .movie || kind == .lyrics) ? 12 : 1
        var cursor = 0
        while cursor < payload.units.count {
            guard let liveIdx = jobs.firstIndex(where: { $0.id == id }),
                  jobs[liveIdx].status == .running else {
                return
            }
            let end = min(payload.units.count, cursor + chunkSize)
            let batch = Array(payload.units[cursor..<end])

            do {
                let batchOut = try await translateBatch(
                    units: batch,
                    kind: kind,
                    targetLanguage: targetLang,
                    engine: payload.engine,
                    gatewayConfig: gatewayCfg
                )
                translatedUnits.append(contentsOf: batchOut)
            } catch {
                if let failIdx = jobs.firstIndex(where: { $0.id == id }) {
                    jobs[failIdx].status = .failed
                    jobs[failIdx].errorMessage = error.localizedDescription
                    jobs[failIdx].updatedAt = Date()
                    persistJobs()
                }
                return
            }

            cursor = end
            if let progIdx = jobs.firstIndex(where: { $0.id == id }) {
                jobs[progIdx].completedUnits = min(jobs[progIdx].totalUnits, translatedUnits.count)
                jobs[progIdx].updatedAt = Date()
                if cursor % max(1, chunkSize * 2) == 0 || cursor == payload.units.count {
                    persistJobs()
                }
            }
            await Task.yield()
        }

        let formatted = Self.formatOutput(
            kind: kind,
            originals: payload.units,
            translated: translatedUnits,
            timestamps: payload.timestamps,
            bilingual: payload.bilingual
        )
        let ext: String = {
            switch kind {
            case .movie: return "srt"
            case .lyrics: return "lrc"
            case .novel, .manga: return "txt"
            }
        }()
        let outName = "translated_\(id).\(ext)"
        let outURL = Self.outputFileURL(for: outName)
        do {
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try formatted.write(to: outURL, atomically: true, encoding: .utf8)
        } catch {
            if let failIdx = jobs.firstIndex(where: { $0.id == id }) {
                jobs[failIdx].status = .failed
                jobs[failIdx].errorMessage = "Không lưu được kết quả: \(error.localizedDescription)"
                jobs[failIdx].updatedAt = Date()
                persistJobs()
            }
            return
        }

        if let doneIdx = jobs.firstIndex(where: { $0.id == id }) {
            jobs[doneIdx].status = .completed
            jobs[doneIdx].completedUnits = jobs[doneIdx].totalUnits
            jobs[doneIdx].outputFileName = outName
            jobs[doneIdx].previewSnippet = String(translatedUnits.first?.prefix(140) ?? "")
            jobs[doneIdx].errorMessage = nil
            jobs[doneIdx].updatedAt = Date()
            persistJobs()
        }
    }

    private func translateBatch(
        units: [String],
        kind: TranslationMediaKind,
        targetLanguage: String,
        engine: TranslationHubEnginePreference,
        gatewayConfig: AIGatewayConfig
    ) async throws -> [String] {
        guard !units.isEmpty else { return [] }

        // 1. QuickTrans Pure mode for Chinese novels
        if engine == .quickTransPure {
            return units.map { QuickTransEngine.shared.translateParagraph($0) }
        }

        // 2. Active AI Gateway (or QuickTrans + AI) when configured
        let hasValidAI = gatewayConfig.provider != .localOnDevice
            && !gatewayConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!gatewayConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || gatewayConfig.provider == .localKokoro)
        if (engine == .activeAI || engine == .quickTransAI) && hasValidAI {
            let numbered = units.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
            let systemPrompt: String
            if engine == .quickTransAI {
                let qtDraft = units.enumerated().map { "[\($0.offset + 1)] \(QuickTransEngine.shared.translateParagraph($0.element))" }.joined(separator: "\n")
                systemPrompt = "Biên tập bản dịch QuickTrans sang \(targetLanguage) tự nhiên, giữ nguyên cấu trúc đánh số [1], [2]... Không thêm giải thích.\nBản nháp QuickTrans:\n\(qtDraft)"
            } else {
                systemPrompt = "Dịch chính xác, tự nhiên các đoạn \(kind.displayName) sau sang \(targetLanguage). Giữ nguyên định dạng đánh số [1], [2]... Chỉ trả về bản dịch."
            }
            if let raw = try? await AIGatewayClient.shared.completePrompt(
                system: systemPrompt,
                user: numbered,
                using: gatewayConfig,
                jsonMode: false,
                timeoutSeconds: 60
            ) {
                let parsed = MangaTranslatorV2.parseNumberedResponse(raw, expectedCount: units.count)
                if !parsed.isEmpty {
                    return units.indices.map { i in parsed[i + 1] ?? units[i] }
                }
                let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                if lines.count == units.count {
                    return lines
                }
                if units.count == 1 && !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return [raw.trimmingCharacters(in: .whitespacesAndNewlines)]
                }
            }
        }

        // 3. Fast fallback via Google Translate GTX free endpoint (always available without API key)
        var results: [String] = []
        results.reserveCapacity(units.count)
        let targetCode = Self.isoLanguageCode(for: targetLanguage)
        for text in units {
            if let fast = await Self.googleTranslateQuick(text: text, targetCode: targetCode) {
                results.append(fast)
            } else {
                results.append(text)
            }
        }
        return results
    }

    // MARK: - Subtitle / LRC Parsing & Formatting

    nonisolated static func parseSRTOrLRCUnits(_ raw: String) -> (lines: [String], timestamps: [String]?) {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")

        // Detect LRC timestamps `[mm:ss.xx]`
        let lrcMatches = rawLines.filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("[") && $0.contains("]") }
        if lrcMatches.count >= 2 {
            var lines: [String] = []
            var ts: [String] = []
            for line in rawLines {
                let t = line.trimmingCharacters(in: .whitespaces)
                guard !t.isEmpty else { continue }
                if t.hasPrefix("["), let close = t.firstIndex(of: "]") {
                    let tag = String(t[...close])
                    let body = String(t[t.index(after: close)...]).trimmingCharacters(in: .whitespaces)
                    if !body.isEmpty {
                        ts.append(tag)
                        lines.append(body)
                    }
                } else {
                    ts.append("")
                    lines.append(t)
                }
            }
            return (lines, ts)
        }

        // Detect SRT / VTT blocks with `-->`
        if normalized.contains("-->") {
            let blocks = normalized.components(separatedBy: "\n\n")
            var lines: [String] = []
            var ts: [String] = []
            for block in blocks {
                let parts = block.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                guard let arrowIdx = parts.firstIndex(where: { $0.contains("-->") }) else { continue }
                let timeLine = parts[arrowIdx]
                let textBody = parts[(arrowIdx + 1)...].joined(separator: " ")
                if !textBody.isEmpty {
                    ts.append(timeLine)
                    lines.append(textBody)
                }
            }
            if !lines.isEmpty {
                return (lines, ts)
            }
        }

        let plainLines = rawLines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (plainLines, nil)
    }

    nonisolated static func formatOutput(
        kind: TranslationMediaKind,
        originals: [String],
        translated: [String],
        timestamps: [String]?,
        bilingual: Bool
    ) -> String {
        switch kind {
        case .movie:
            if let ts = timestamps, ts.count == translated.count, ts.contains(where: { $0.contains("-->") }) {
                var blocks: [String] = []
                for i in 0..<translated.count {
                    let body = bilingual ? "\(translated[i])\n\(originals[i])" : translated[i]
                    blocks.append("\(i + 1)\n\(ts[i])\n\(body)")
                }
                return blocks.joined(separator: "\n\n")
            }
            return translated.joined(separator: "\n")
        case .lyrics:
            if let ts = timestamps, ts.count == translated.count {
                return (0..<translated.count).map { i in
                    if bilingual {
                        return "\(ts[i])\(originals[i])\n\(ts[i])\(translated[i])"
                    }
                    return "\(ts[i])\(translated[i])"
                }.joined(separator: "\n")
            }
            return translated.joined(separator: "\n")
        case .novel, .manga:
            return translated.joined(separator: "\n\n")
        }
    }

    nonisolated static func isoLanguageCode(for displayName: String) -> String {
        let lower = displayName.lowercased()
        if lower.contains("việt") || lower == "vi" { return "vi" }
        if lower.contains("eng") || lower.contains("anh") || lower == "en" { return "en" }
        if lower.contains("nhật") || lower.contains("ja") { return "ja" }
        if lower.contains("trung") || lower.contains("zh") { return "zh-CN" }
        if lower.contains("hàn") || lower.contains("ko") { return "ko" }
        return "vi"
    }

    private nonisolated static func googleTranslateQuick(text: String, targetCode: String) async -> String? {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=\(targetCode)&dt=t&q=\(encoded)") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            return nil
        }
        var combined = ""
        for seg in segments {
            if let arr = seg as? [Any], let part = arr.first as? String {
                combined += part
            }
        }
        let trimmed = combined.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Persistence & Background Task Assertion

    private func loadPersistedJobs() {
        guard let data = try? Data(contentsOf: Self.indexFileURL),
              var decoded = try? JSONDecoder().decode([TranslationHubJob].self, from: data) else {
            return
        }
        for i in decoded.indices where decoded[i].status == .running {
            decoded[i].status = .paused
        }
        jobs = decoded
    }

    private func persistJobs() {
        try? FileManager.default.createDirectory(at: Self.rootDirectoryURL, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(jobs) {
            try? data.write(to: Self.indexFileURL, options: .atomic)
        }
    }

    private func savePayload(_ payload: TranslationJobPayload, for jobID: String) {
        try? FileManager.default.createDirectory(at: Self.rootDirectoryURL, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: Self.payloadFileURL(for: jobID), options: .atomic)
        }
    }

    private func loadPayload(for jobID: String) -> TranslationJobPayload? {
        guard let data = try? Data(contentsOf: Self.payloadFileURL(for: jobID)) else { return nil }
        return try? JSONDecoder().decode(TranslationJobPayload.self, from: data)
    }

    private func beginBackgroundAssertion() {
        guard bgTaskID == .invalid else { return }
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "meine.translation.hub") { [weak self] in
            Task { @MainActor [weak self] in
                self?.endBackgroundAssertion()
            }
        }
    }

    private func endBackgroundAssertion() {
        if bgTaskID != .invalid {
            let id = bgTaskID
            bgTaskID = .invalid
            UIApplication.shared.endBackgroundTask(id)
        }
    }
}
