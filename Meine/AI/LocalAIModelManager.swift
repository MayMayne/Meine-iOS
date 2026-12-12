import AVFoundation
import Foundation
import Observation
import SwiftUI

// MARK: - On-Device Local AI Model Pack Catalog (VieNeu-TTS v3, TTSVN, SenseVoice STT, Silero VAD, Voice Gender, PP-OCRv6)

struct LocalAIModelFile: Identifiable, Hashable, Sendable {
    var id: String { relativePath }
    let relativePath: String
    let downloadURL: String
    let expectedBytes: Int64
}

enum LocalAIModelCategory: String, CaseIterable, Identifiable, Sendable {
    case tts = "TTS Giọng nói"
    case stt = "STT Phụ đề"
    case vadAudio = "VAD & Phân loại"
    case ocr = "OCR Truyện/Phim"
    case samples = "Mẫu giọng"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .tts: return "waveform.and.mic"
        case .stt: return "captions.bubble.fill"
        case .vadAudio: return "ear.and.waveform"
        case .ocr: return "text.viewfinder"
        case .samples: return "speaker.wave.2.circle.fill"
        }
    }
}

struct LocalAIModelPack: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let subtitle: String
    let category: LocalAIModelCategory
    let engineLabel: String
    let licenseOrSource: String
    let totalMB: Double
    let voices: [String]
    let files: [LocalAIModelFile]

    var formattedSize: String {
        if totalMB >= 1000 {
            return String(format: "%.2f GB", totalMB / 1024.0)
        }
        return totalMB >= 10 ? String(format: "%.0f MB", totalMB) : String(format: "%.1f MB", totalMB)
    }
}

enum LocalAIModelCatalog {
    static let vieNeuNanoVoices: [String] = [
        "Adam", "Ái Hân", "Mỹ Duyên", "Đức Trí", "Hữu Quân",
        "Xuân Tiên", "Mai Anh", "Trúc Ly", "Anh Khôi", "Minh Quân", "Mạnh Dũng"
    ]

    static let ttsvnBaseURL = "https://huggingface.co/dinhphuongvn/ttsvn/resolve/main"

    static let ttsvnVoices: [(id: String, displayName: String)] = [
        ("viet_thao", "Việt Thảo (Nam trầm)"),
        ("ngoc_huyen_new", "Ngọc Huyền (Nữ Bắc)"),
        ("ban_mai", "Ban Mai (Nữ chuẩn)"),
        ("minh_quang", "Minh Quang (Nam trẻ)"),
        ("my_tam", "Mỹ Tâm (Nữ dịu)"),
        ("tran_thanh", "Trấn Thành (Nam sôi nổi)"),
        ("ngoc_ngan", "Ngọc Ngạn (Nam kể chuyện)"),
        ("thanh_phuong", "Thanh Phương (Nữ ấm)"),
        ("mai_phuong", "Mai Phương (Nữ sáng)"),
        ("chieu_thanh", "Chiêu Thanh"),
        ("duy_oryx", "Duy Oryx"),
        ("lac_phi", "Lạc Phi"),
        ("manh_dung", "Mạnh Dũng"),
        ("minh_khang", "Minh Khang"),
        ("phuong_trang", "Phương Trang"),
        ("tai_an", "Tài An"),
        ("thien_tam", "Thiện Tâm")
    ]

    static let ppOCRDictionaryURL = "https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_rec_onnx/resolve/main/inference.yml"

    static let allPacks: [LocalAIModelPack] = {
        let vieNeuBase = "https://huggingface.co/pnnbao-ump/VieNeu-TTS-v3-Nano/resolve/main"
        // Only the 4 forward synthesis ONNX graphs + config.json are needed for all 11 preset voices
        // (speaker_emb + style embeddings are pre-bundled in OnnxWebRuntime.bundle/nano_voices.json).
        let vieNeuPack = LocalAIModelPack(
            id: "vieneu-tts-v3-nano",
            name: "VieNeu-TTS v3 Nano (ONNX)",
            subtitle: "11 giọng tiếng Việt tự nhiên · 24kHz Flow-Matching · Chạy offline hoàn toàn",
            category: .tts,
            engineLabel: "ONNX · 24kHz",
            licenseOrSource: "pnnbao-ump/VieNeu-TTS-v3-Nano",
            totalMB: 281.7,
            voices: vieNeuNanoVoices,
            files: [
                LocalAIModelFile(relativePath: "vector_estimator.onnx", downloadURL: "\(vieNeuBase)/vector_estimator.onnx", expectedBytes: 155_132_418),
                LocalAIModelFile(relativePath: "codec_decoder.onnx", downloadURL: "\(vieNeuBase)/codec_decoder.onnx", expectedBytes: 99_319_941),
                LocalAIModelFile(relativePath: "text_encoder.onnx", downloadURL: "\(vieNeuBase)/text_encoder.onnx", expectedBytes: 26_519_943),
                LocalAIModelFile(relativePath: "duration_predictor.onnx", downloadURL: "\(vieNeuBase)/duration_predictor.onnx", expectedBytes: 727_809),
                LocalAIModelFile(relativePath: "config.json", downloadURL: "\(vieNeuBase)/config.json", expectedBytes: 2_927)
            ]
        )

        let ttsvnStarterPack = LocalAIModelPack(
            id: "ttsvn-vi-starter",
            name: "TTSVN Giọng Việt Chọn Lọc (ONNX)",
            subtitle: "2 giọng thuyết minh kinh điển: Việt Thảo & Ngọc Huyền (có thể tải lẻ từng giọng bên dưới)",
            category: .tts,
            engineLabel: "Piper/VITS ONNX · 22kHz",
            licenseOrSource: "dinhphuongvn/ttsvn",
            totalMB: 127,
            voices: ["viet_thao", "ngoc_huyen_new"],
            files: [
                LocalAIModelFile(relativePath: "viet_thao.onnx", downloadURL: "\(ttsvnBaseURL)/viet_thao.onnx", expectedBytes: 63_516_050),
                LocalAIModelFile(relativePath: "viet_thao.onnx.json", downloadURL: "\(ttsvnBaseURL)/viet_thao.onnx.json", expectedBytes: 4_800),
                LocalAIModelFile(relativePath: "ngoc_huyen_new.onnx", downloadURL: "\(ttsvnBaseURL)/ngoc_huyen_new.onnx", expectedBytes: 63_516_050),
                LocalAIModelFile(relativePath: "ngoc_huyen_new.onnx.json", downloadURL: "\(ttsvnBaseURL)/ngoc_huyen_new.onnx.json", expectedBytes: 4_800)
            ]
        )

        let senseBase = "https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main"
        let senseVoicePack = LocalAIModelPack(
            id: "sensevoice-stt-int8",
            name: "SenseVoice STT int8 (5 Ngôn ngữ)",
            subtitle: "Nhận diện giọng nói tạo phụ đề offline: Trung · Anh · Nhật · Hàn · Quảng Đông",
            category: .stt,
            engineLabel: "Sherpa-ONNX int8",
            licenseOrSource: "csukuangfj/sherpa-onnx-sense-voice",
            totalMB: 239.5,
            voices: ["zh", "en", "ja", "ko", "yue"],
            files: [
                LocalAIModelFile(relativePath: "model.int8.onnx", downloadURL: "\(senseBase)/model.int8.onnx", expectedBytes: 239_233_841),
                LocalAIModelFile(relativePath: "tokens.txt", downloadURL: "\(senseBase)/tokens.txt", expectedBytes: 315_894)
            ]
        )

        let sileroPack = LocalAIModelPack(
            id: "silero-vad-onnx",
            name: "Silero VAD (Cắt khoảng lặng thông minh)",
            subtitle: "Phát hiện đoạn có tiếng người trước khi đẩy vào STT — giảm 60% tải CPU",
            category: .vadAudio,
            engineLabel: "ONNX · 2.2 MB",
            licenseOrSource: "snakers4/silero-vad",
            totalMB: 2.2,
            voices: [],
            files: [
                LocalAIModelFile(
                    relativePath: "silero_vad.onnx",
                    downloadURL: "https://cdn.jsdelivr.net/gh/snakers4/silero-vad@master/src/silero_vad/data/silero_vad.onnx",
                    expectedBytes: 2_250_000
                )
            ]
        )

        let genderPack = LocalAIModelPack(
            id: "voice-gender-q8",
            name: "Phân loại Giới tính Giọng nói (q8)",
            subtitle: "Tự động phân biệt giọng Nam/Nữ trong phim để gán giọng thuyết minh khớp nhân vật",
            category: .vadAudio,
            engineLabel: "ONNX q8 · 15.8 MB",
            licenseOrSource: "Alice-Sabrina-Ivy/voice-gender-classifier-onnx-q8",
            totalMB: 15.8,
            voices: ["Nam", "Nữ"],
            files: [
                LocalAIModelFile(
                    relativePath: "model_quantized.onnx",
                    downloadURL: "https://huggingface.co/Alice-Sabrina-Ivy/voice-gender-classifier-onnx-q8/resolve/main/onnx/model_quantized.onnx",
                    expectedBytes: 15_779_619
                )
            ]
        )

        let ocrPack = LocalAIModelPack(
            id: "pp-ocrv6-onnx",
            name: "PP-OCRv6 Compact (ONNX)",
            subtitle: "Nhận diện chữ Trung/Nhật/Hàn/Anh bổ trợ song song Apple Vision OCR",
            category: .ocr,
            engineLabel: "PaddleOCR v6 ONNX",
            licenseOrSource: "PaddlePaddle/PP-OCRv6",
            totalMB: 14.5,
            voices: [],
            files: [
                LocalAIModelFile(
                    relativePath: "small_det.onnx",
                    downloadURL: "https://huggingface.co/PaddlePaddle/PP-OCRv6_small_det_onnx/resolve/main/inference.onnx",
                    expectedBytes: 9_900_000
                ),
                LocalAIModelFile(
                    relativePath: "tiny_rec.onnx",
                    downloadURL: "https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_rec_onnx/resolve/main/inference.onnx",
                    expectedBytes: 4_500_000
                ),
                LocalAIModelFile(
                    relativePath: "inference.yml",
                    downloadURL: ppOCRDictionaryURL,
                    expectedBytes: 55_571
                )
            ]
        )

        let samplesPack = LocalAIModelPack(
            id: "vax-voice-samples",
            name: "Bộ 200 Mẫu Giọng Nghe Thử (MP3)",
            subtitle: "Nghe thử nhanh chất giọng thuyết minh trực tiếp trong ứng dụng",
            category: .samples,
            engineLabel: "Audio Pack · 9.6 MB",
            licenseOrSource: "youngbi/vaxapp",
            totalMB: 9.6,
            voices: [],
            files: [
                LocalAIModelFile(
                    relativePath: "audio.zip",
                    downloadURL: "https://github.com/youngbi/vaxapp/releases/download/NewUpdate/audio.zip",
                    expectedBytes: 9_600_000
                )
            ]
        )

        return [sileroPack, genderPack, ttsvnStarterPack, vieNeuPack, senseVoicePack, ocrPack, samplesPack]
    }()

    /// Maps either a TTSVN voice ID (`"viet_thao"`), legacy display label (`"Việt Thảo"` / `"Việt Thảo (Nam trầm)"`),
    /// or VieNeu preset name (`"Adam"`) to its canonical TTSVN ID if it belongs to TTSVN.
    nonisolated static func canonicalTTSVNVoiceID(for raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for v in ttsvnVoices {
            if v.id.caseInsensitiveCompare(trimmed) == .orderedSame
                || v.displayName.caseInsensitiveCompare(trimmed) == .orderedSame {
                return v.id
            }
            let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
            if shortName.caseInsensitiveCompare(trimmed) == .orderedSame {
                return v.id
            }
        }
        return nil
    }

    nonisolated static func canonicalVieNeuVoiceName(for raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return vieNeuNanoVoices.first { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
    }
}

// MARK: - Resumable Local AI Model Manager

@MainActor
@Observable
final class LocalAIModelManager {
    static let shared = LocalAIModelManager()

    var installedPackIDs: Set<String> = []
    var installedTTSVNVoiceIDs: Set<String> = []
    var activeDownloads: [String: Double] = [:]
    var activeStatusText: [String: String] = [:]
    var lastErrorByPack: [String: String] = [:]
    var activeVoiceDownloads: [String: Double] = [:]
    var lastErrorByVoice: [String: String] = [:]

    var preferredLocalTTSVoice: String = {
        let saved = UserDefaults.standard.string(forKey: "meine.localai.ttsVoice") ?? "viet_thao"
        if let canonical = LocalAIModelCatalog.canonicalTTSVNVoiceID(for: saved) {
            return canonical
        }
        return saved
    }() {
        didSet {
            UserDefaults.standard.set(preferredLocalTTSVoice, forKey: "meine.localai.ttsVoice")
        }
    }

    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private var voiceDownloadTasks: [String: Task<Void, Never>] = [:]

    private init() {
        refreshInstalledState()
    }

    var hasAnyInstalledTTSVNVoice: Bool {
        !installedTTSVNVoiceIDs.isEmpty
    }

    nonisolated static var storageRootURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MeineLocalAI", isDirectory: true)
    }

    nonisolated static func packDirectory(for packID: String) -> URL {
        storageRootURL.appendingPathComponent(packID, isDirectory: true)
    }

    nonisolated static func ttsvnVoicePaths(for voiceID: String) -> (onnx: URL, json: URL) {
        let dir = packDirectory(for: "ttsvn-vi-starter")
        return (
            dir.appendingPathComponent("\(voiceID).onnx"),
            dir.appendingPathComponent("\(voiceID).onnx.json")
        )
    }

    nonisolated static func isTTSVNVoiceInstalledOnDisk(_ voiceID: String) -> Bool {
        let fm = FileManager.default
        let paths = ttsvnVoicePaths(for: voiceID)
        guard let onnxSize = (try? fm.attributesOfItem(atPath: paths.onnx.path)[.size] as? NSNumber)?.int64Value,
              let jsonSize = (try? fm.attributesOfItem(atPath: paths.json.path)[.size] as? NSNumber)?.int64Value else {
            return false
        }
        return onnxSize > 1_000_000 && jsonSize > 256
    }

    func refreshInstalledState() {
        var found: Set<String> = []
        let fm = FileManager.default
        for pack in LocalAIModelCatalog.allPacks {
            let dir = Self.packDirectory(for: pack.id)
            let allPresent = pack.files.allSatisfy { file in
                // Allow v5.38 pp-ocrv6-onnx installs (before inference.yml was added) to stay recognized;
                // ensurePPOCRDictionaryIfNeeded() auto-fetches the 55 KB dictionary transparently.
                if pack.id == "pp-ocrv6-onnx" && file.relativePath == "inference.yml" {
                    return true
                }
                let fURL = dir.appendingPathComponent(file.relativePath)
                guard let attrs = try? fm.attributesOfItem(atPath: fURL.path),
                      let sz = (attrs[.size] as? NSNumber)?.int64Value else { return false }
                return sz > 512
            }
            if allPresent {
                found.insert(pack.id)
            }
        }
        installedPackIDs = found

        var voices: Set<String> = []
        for v in LocalAIModelCatalog.ttsvnVoices where Self.isTTSVNVoiceInstalledOnDisk(v.id) {
            voices.insert(v.id)
        }
        installedTTSVNVoiceIDs = voices

        if found.contains("pp-ocrv6-onnx") {
            let dictURL = Self.packDirectory(for: "pp-ocrv6-onnx").appendingPathComponent("inference.yml")
            if !fm.fileExists(atPath: dictURL.path) {
                Task { _ = await Self.ensurePPOCRDictionaryIfNeeded() }
            }
        }
    }

    nonisolated static func ensurePPOCRDictionaryIfNeeded() async -> URL? {
        let dir = packDirectory(for: "pp-ocrv6-onnx")
        let dest = dir.appendingPathComponent("inference.yml")
        let fm = FileManager.default
        if let sz = (try? fm.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value, sz > 10_000 {
            return dest
        }
        guard let url = URL(string: LocalAIModelCatalog.ppOCRDictionaryURL) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        req.setValue("MeineiOS/5.39", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              data.count > 10_000 else {
            return nil
        }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: dest, options: .atomic)
        return dest
    }

    var totalInstalledBytes: Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        guard let enumerator = fm.enumerator(at: Self.storageRootURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        for case let url as URL in enumerator {
            if let sz = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(sz)
            }
        }
        return total
    }

    func downloadPack(_ pack: LocalAIModelPack) {
        guard downloadTasks[pack.id] == nil else { return }
        lastErrorByPack[pack.id] = nil
        activeDownloads[pack.id] = 0.01
        activeStatusText[pack.id] = "Đang chuẩn bị tải \(pack.files.count) tệp..."

        let task = Task {
            defer {
                downloadTasks[pack.id] = nil
            }
            let fm = FileManager.default
            let dir = Self.packDirectory(for: pack.id)
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let totalExpected = max(Int64(1), pack.files.reduce(Int64(0)) { $0 + max($1.expectedBytes, 1024) })
                var completedBytes: Int64 = 0

                for (idx, file) in pack.files.enumerated() {
                    if Task.isCancelled { return }
                    let dest = dir.appendingPathComponent(file.relativePath)
                    if let attrs = try? fm.attributesOfItem(atPath: dest.path),
                       let existingSize = (attrs[.size] as? NSNumber)?.int64Value,
                       existingSize > 512,
                       existingSize >= Int64(Double(file.expectedBytes) * 0.85) {
                        completedBytes += max(file.expectedBytes, existingSize)
                        activeDownloads[pack.id] = min(0.99, Double(completedBytes) / Double(totalExpected))
                        continue
                    }

                    guard let remoteURL = URL(string: file.downloadURL) else {
                        throw URLError(.badURL)
                    }
                    activeStatusText[pack.id] = "Tải \(idx + 1)/\(pack.files.count): \(file.relativePath)"
                    var req = URLRequest(url: remoteURL)
                    req.timeoutInterval = 180
                    req.setValue("MeineiOS/5.39", forHTTPHeaderField: "User-Agent")

                    let (tmpURL, response) = try await URLSession.shared.download(for: req)
                    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                        try? fm.removeItem(at: tmpURL)
                        throw URLError(.badServerResponse)
                    }
                    if fm.fileExists(atPath: dest.path) {
                        try? fm.removeItem(at: dest)
                    }
                    try fm.moveItem(at: tmpURL, to: dest)
                    completedBytes += max(file.expectedBytes, 1024)
                    activeDownloads[pack.id] = min(0.99, Double(completedBytes) / Double(totalExpected))
                }

                activeDownloads[pack.id] = nil
                activeStatusText[pack.id] = nil
                refreshInstalledState()
                HapticTap.success()
            } catch {
                activeDownloads[pack.id] = nil
                activeStatusText[pack.id] = nil
                if !Task.isCancelled {
                    lastErrorByPack[pack.id] = "Lỗi tải: \(error.localizedDescription)"
                }
            }
        }
        downloadTasks[pack.id] = task
    }

    func downloadTTSVNVoice(id voiceID: String) {
        guard voiceDownloadTasks[voiceID] == nil else { return }
        lastErrorByVoice[voiceID] = nil
        activeVoiceDownloads[voiceID] = 0.02

        let task = Task {
            defer { voiceDownloadTasks[voiceID] = nil }
            let fm = FileManager.default
            let dir = Self.packDirectory(for: "ttsvn-vi-starter")
            let files: [(rel: String, url: String, expected: Int64)] = [
                ("\(voiceID).onnx.json", "\(LocalAIModelCatalog.ttsvnBaseURL)/\(voiceID).onnx.json", 4_800),
                ("\(voiceID).onnx", "\(LocalAIModelCatalog.ttsvnBaseURL)/\(voiceID).onnx", 63_516_050)
            ]
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                for (idx, item) in files.enumerated() {
                    if Task.isCancelled { return }
                    let dest = dir.appendingPathComponent(item.rel)
                    if let sz = (try? fm.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value,
                       sz >= Int64(Double(item.expected) * 0.85) {
                        activeVoiceDownloads[voiceID] = idx == 0 ? 0.08 : 0.99
                        continue
                    }
                    guard let remoteURL = URL(string: item.url) else { throw URLError(.badURL) }
                    var req = URLRequest(url: remoteURL)
                    req.timeoutInterval = 180
                    req.setValue("MeineiOS/5.39", forHTTPHeaderField: "User-Agent")
                    activeVoiceDownloads[voiceID] = idx == 0 ? 0.05 : 0.15
                    let (tmpURL, response) = try await URLSession.shared.download(for: req)
                    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                        try? fm.removeItem(at: tmpURL)
                        throw URLError(.badServerResponse)
                    }
                    if fm.fileExists(atPath: dest.path) {
                        try? fm.removeItem(at: dest)
                    }
                    try fm.moveItem(at: tmpURL, to: dest)
                    activeVoiceDownloads[voiceID] = idx == 0 ? 0.12 : 0.99
                }
                activeVoiceDownloads[voiceID] = nil
                preferredLocalTTSVoice = voiceID
                refreshInstalledState()
                HapticTap.success()
            } catch {
                activeVoiceDownloads[voiceID] = nil
                if !Task.isCancelled {
                    lastErrorByVoice[voiceID] = "Lỗi tải: \(error.localizedDescription)"
                }
            }
        }
        voiceDownloadTasks[voiceID] = task
    }

    func cancelVoiceDownload(id voiceID: String) {
        voiceDownloadTasks[voiceID]?.cancel()
        voiceDownloadTasks[voiceID] = nil
        activeVoiceDownloads[voiceID] = nil
    }

    func removeTTSVNVoice(id voiceID: String) {
        cancelVoiceDownload(id: voiceID)
        let paths = Self.ttsvnVoicePaths(for: voiceID)
        try? FileManager.default.removeItem(at: paths.onnx)
        try? FileManager.default.removeItem(at: paths.json)
        refreshInstalledState()
        HapticTap.light()
    }

    func cancelDownload(for packID: String) {
        downloadTasks[packID]?.cancel()
        downloadTasks[packID] = nil
        activeDownloads[packID] = nil
        activeStatusText[packID] = nil
    }

    func removePack(_ packID: String) {
        cancelDownload(for: packID)
        if packID == "ttsvn-vi-starter" {
            for v in LocalAIModelCatalog.ttsvnVoices {
                cancelVoiceDownload(id: v.id)
            }
        }
        try? FileManager.default.removeItem(at: Self.packDirectory(for: packID))
        refreshInstalledState()
        HapticTap.light()
    }
}

// MARK: - Local AI Models Hub View (Settings -> AI Cục bộ)

struct LocalAIModelsView: View {
    @Environment(AppModel.self) private var app
    @State private var selectedCategory: LocalAIModelCategory? = nil
    @State private var showAllTTSVNVoices: Bool = false
    @State private var showVoiceSamplesBrowser: Bool = false
    @State private var sampleSearchText: String = ""
    @State private var sampleEntries: [ZIPEntry] = []
    @State private var activeSampleName: String? = nil
    @State private var samplePlayer: AVAudioPlayer? = nil
    @State private var isSynthesizingDemo: Bool = false
    @State private var demoStatusMessage: String? = nil

    private var visiblePacks: [LocalAIModelPack] {
        guard let cat = selectedCategory else { return LocalAIModelCatalog.allPacks }
        return LocalAIModelCatalog.allPacks.filter { $0.category == cat }
    }

    private var filteredSampleEntries: [ZIPEntry] {
        let q = sampleSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return sampleEntries }
        return sampleEntries.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        @Bindable var manager = LocalAIModelManager.shared
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        MeineIconBadge(systemName: "cpu.fill", tint: app.theme.filledAccentColor, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kho Mô hình AI Cục bộ (On-Device)")
                                .font(.headline)
                            Text("VieNeu-TTS v3 · TTSVN 17 giọng · SenseVoice STT · Silero VAD · PP-OCRv6")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 12) {
                        Label("\(manager.installedPackIDs.count)/\(LocalAIModelCatalog.allPacks.count) gói · \(manager.installedTTSVNVoiceIDs.count) giọng TTSVN", systemImage: "checkmark.seal.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: manager.totalInstalledBytes, countStyle: .file))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip(title: "Tất cả", isSelected: selectedCategory == nil) {
                            selectedCategory = nil
                        }
                        ForEach(LocalAIModelCategory.allCases) { cat in
                            filterChip(title: cat.rawValue, isSelected: selectedCategory == cat) {
                                selectedCategory = cat
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .meineGlassListRow()

            Section("Danh sách mô hình AI") {
                ForEach(visiblePacks) { pack in
                    let isInstalled = manager.installedPackIDs.contains(pack.id)
                    let progress = manager.activeDownloads[pack.id]
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: pack.category.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isInstalled ? app.theme.successColor : app.theme.filledAccentColor)
                                .frame(width: 28, height: 28)
                                .background((isInstalled ? app.theme.successColor : app.theme.filledAccentColor).opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(pack.name)
                                        .font(.subheadline.weight(.semibold))
                                    if isInstalled {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(app.theme.successColor)
                                    }
                                }
                                Text(pack.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    Text(pack.engineLabel)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(app.theme.filledAccentColor.opacity(0.12), in: Capsule())
                                    Text(pack.formattedSize)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 4)

                            if let progress {
                                Button {
                                    manager.cancelDownload(for: pack.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Huỷ tải \(pack.name)")
                                .overlay(alignment: .bottom) {
                                    Text("\(Int(progress * 100))%")
                                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                                        .offset(y: 16)
                                }
                            } else if isInstalled {
                                Button(role: .destructive) {
                                    manager.removePack(pack.id)
                                } label: {
                                    Text("Xoá")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            } else {
                                Button {
                                    HapticTap.light()
                                    manager.downloadPack(pack)
                                } label: {
                                    Label("Tải về", systemImage: "arrow.down.circle.fill")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }

                        if let progress {
                            VStack(alignment: .leading, spacing: 4) {
                                ProgressView(value: progress)
                                    .tint(app.theme.filledAccentColor)
                                if let status = manager.activeStatusText[pack.id] {
                                    Text(status)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        if let err = manager.lastErrorByPack[pack.id] {
                            Text(err)
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .meineGlassListRow()

            Section("Thư viện 17 Giọng TTSVN (Tải lẻ 63.5 MB / giọng)") {
                DisclosureGroup(
                    "Quản lý 17 giọng thuyết minh TTSVN (\(manager.installedTTSVNVoiceIDs.count)/17 đã cài)",
                    isExpanded: $showAllTTSVNVoices
                ) {
                    ForEach(LocalAIModelCatalog.ttsvnVoices, id: \.id) { voice in
                        let installed = manager.installedTTSVNVoiceIDs.contains(voice.id)
                        let vProg = manager.activeVoiceDownloads[voice.id]
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(voice.displayName)
                                    .font(.subheadline.weight(installed ? .semibold : .regular))
                                if let err = manager.lastErrorByVoice[voice.id] {
                                    Text(err).font(.caption2).foregroundStyle(.red)
                                } else {
                                    Text(installed ? "Đã tải · Sẵn sàng đọc truyện & thuyết minh phim" : "63.5 MB · Piper VITS 22kHz")
                                        .font(.caption2)
                                        .foregroundStyle(installed ? app.theme.successColor : .secondary)
                                }
                            }
                            Spacer()
                            if let vProg {
                                ProgressView(value: vProg)
                                    .frame(width: 56)
                                Button {
                                    manager.cancelVoiceDownload(id: voice.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            } else if installed {
                                Button {
                                    manager.preferredLocalTTSVoice = voice.id
                                    playLiveLocalTTSDemo(voiceOverride: voice.id)
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                                .buttonStyle(.plain)

                                Button(role: .destructive) {
                                    manager.removeTTSVNVoice(id: voice.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            } else {
                                Button {
                                    HapticTap.light()
                                    manager.downloadTTSVNVoice(id: voice.id)
                                } label: {
                                    Label("Tải", systemImage: "arrow.down.circle")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .meineGlassListRow()

            Section("Giọng thuyết minh mặc định & Nghe thử") {
                Picker("Giọng VieNeu / TTSVN", selection: $manager.preferredLocalTTSVoice) {
                    if manager.installedPackIDs.contains("vieneu-tts-v3-nano") || manager.installedTTSVNVoiceIDs.isEmpty {
                        Section("VieNeu-TTS v3 Nano (24kHz)") {
                            ForEach(LocalAIModelCatalog.vieNeuNanoVoices, id: \.self) { v in
                                Text("\(v) (VieNeu v3)").tag(v)
                            }
                        }
                    }
                    Section("TTSVN Piper VITS (22kHz)") {
                        ForEach(LocalAIModelCatalog.ttsvnVoices, id: \.id) { v in
                            let suffix = manager.installedTTSVNVoiceIDs.contains(v.id) ? " ✓" : ""
                            Text(v.displayName + suffix).tag(v.id)
                        }
                    }
                }

                let canRunLocalTTS = manager.hasAnyInstalledTTSVNVoice || manager.installedPackIDs.contains("vieneu-tts-v3-nano")
                Button {
                    playLiveLocalTTSDemo(voiceOverride: nil)
                } label: {
                    HStack(spacing: 8) {
                        if isSynthesizingDemo {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "waveform.badge.mic")
                        }
                        Text(isSynthesizingDemo ? "Đang tổng hợp giọng AI cục bộ…" : "Nghe thử giọng AI Cục bộ đang chọn")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .disabled(!canRunLocalTTS || isSynthesizingDemo)

                if let demoStatusMessage {
                    Text(demoStatusMessage)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .meineGlassListRow()

            if manager.installedPackIDs.contains("vax-voice-samples") {
                Section("Bộ 200 Mẫu Giọng Nghe Thử (MP3)") {
                    DisclosureGroup(
                        "Duyệt & nghe thử \(sampleEntries.isEmpty ? 200 : sampleEntries.count) mẫu giọng",
                        isExpanded: $showVoiceSamplesBrowser
                    ) {
                        TextField("Tìm tên giọng (VD: Linh, Nam, Bắc…)", text: $sampleSearchText)
                            .textFieldStyle(.roundedBorder)
                            .padding(.vertical, 4)

                        ForEach(filteredSampleEntries.prefix(80)) { entry in
                            let cleanTitle = ((entry.name as NSString).lastPathComponent as NSString).deletingPathExtension
                            let isPlayingThis = activeSampleName == entry.name && (samplePlayer?.isPlaying == true)
                            Button {
                                toggleSampleEntry(entry)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isPlayingThis ? "stop.circle.fill" : "play.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                    Text(cleanTitle)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(entry.uncompressedSize), countStyle: .file))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 2)
                        }
                    }
                    .onChange(of: showVoiceSamplesBrowser) { _, open in
                        if open && sampleEntries.isEmpty {
                            loadVoiceSampleEntries()
                        }
                    }
                }
                .meineGlassListRow()
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle("AI Cục bộ")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            manager.refreshInstalledState()
            if manager.installedPackIDs.contains("vax-voice-samples") && sampleEntries.isEmpty {
                loadVoiceSampleEntries()
            }
        }
        .onDisappear {
            samplePlayer?.stop()
            samplePlayer = nil
            activeSampleName = nil
        }
    }

    private func loadVoiceSampleEntries() {
        let zipURL = LocalAIModelManager.packDirectory(for: "vax-voice-samples").appendingPathComponent("audio.zip")
        guard let entries = try? ZIPStreamArchive.indexEntries(at: zipURL) else { return }
        sampleEntries = entries
            .filter { !$0.isDirectory && !$0.isSystemJunk && $0.name.lowercased().hasSuffix(".mp3") }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func toggleSampleEntry(_ entry: ZIPEntry) {
        if activeSampleName == entry.name, let player = samplePlayer, player.isPlaying {
            player.stop()
            activeSampleName = nil
            return
        }
        let zipURL = LocalAIModelManager.packDirectory(for: "vax-voice-samples").appendingPathComponent("audio.zip")
        guard let mp3Data = try? ZIPStreamArchive.readEntry(entry, from: zipURL), !mp3Data.isEmpty else {
            app.showHUD("Không đọc được mẫu âm thanh")
            return
        }
        AudioSessionCoordinator.shared.applySynchronously(.ttsDuckedMusic, owner: .system)
        do {
            let player = try AVAudioPlayer(data: mp3Data, fileTypeHint: AVFileType.mp3.rawValue)
            player.prepareToPlay()
            player.play()
            samplePlayer = player
            activeSampleName = entry.name
            HapticTap.selection()
        } catch {
            app.showHUD("Không phát được mẫu MP3: \(error.localizedDescription)")
        }
    }

    private func playLiveLocalTTSDemo(voiceOverride: String?) {
        let manager = LocalAIModelManager.shared
        let targetVoice = voiceOverride ?? manager.preferredLocalTTSVoice
        let preferVieNeu = LocalAIModelCatalog.canonicalVieNeuVoiceName(for: targetVoice) != nil
            && manager.installedPackIDs.contains("vieneu-tts-v3-nano")
        isSynthesizingDemo = true
        demoStatusMessage = nil
        Task {
            defer { isSynthesizingDemo = false }
            do {
                let wavData = try await LocalAIRuntimeEngine.shared.synthesizeTTS(
                    text: "Xin chào, đây là giọng đọc trí tuệ nhân tạo cục bộ chạy hoàn toàn trên thiết bị của bạn.",
                    voiceID: targetVoice,
                    preferVieNeu: preferVieNeu,
                    speed: 1.0
                )
                AudioSessionCoordinator.shared.applySynchronously(.ttsDuckedMusic, owner: .system)
                let player = try AVAudioPlayer(data: wavData, fileTypeHint: AVFileType.wav.rawValue)
                player.prepareToPlay()
                player.play()
                samplePlayer = player
                activeSampleName = "__live_demo__"
                demoStatusMessage = "Đã tổng hợp thành công (\(ByteCountFormatter.string(fromByteCount: Int64(wavData.count), countStyle: .file)) WAV)."
            } catch {
                demoStatusMessage = error.localizedDescription
            }
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            withAnimation(MeineMotion.pillSpring) { action() }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelected ? Color.white : .primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? app.theme.filledAccentColor : Color.secondary.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
