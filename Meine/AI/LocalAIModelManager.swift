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

    static let allPacks: [LocalAIModelPack] = {
        let vieNeuBase = "https://huggingface.co/pnnbao-ump/VieNeu-TTS-v3-Nano/resolve/main"
        let vieNeuPack = LocalAIModelPack(
            id: "vieneu-tts-v3-nano",
            name: "VieNeu-TTS v3 Nano (ONNX)",
            subtitle: "11 giọng Nano + 25 giọng Turbo tiếng Việt · 24kHz · Offline hoàn toàn",
            category: .tts,
            engineLabel: "ONNX · 24kHz",
            licenseOrSource: "pnnbao-ump/VieNeu-TTS-v3-Nano",
            totalMB: 419,
            voices: vieNeuNanoVoices,
            files: [
                LocalAIModelFile(relativePath: "vector_estimator.onnx", downloadURL: "\(vieNeuBase)/vector_estimator.onnx", expectedBytes: 155_132_418),
                LocalAIModelFile(relativePath: "codec_decoder.onnx", downloadURL: "\(vieNeuBase)/codec_decoder.onnx", expectedBytes: 99_319_941),
                LocalAIModelFile(relativePath: "codec_encoder.onnx", downloadURL: "\(vieNeuBase)/codec_encoder.onnx", expectedBytes: 56_419_417),
                LocalAIModelFile(relativePath: "denoiser.onnx", downloadURL: "\(vieNeuBase)/denoiser.onnx", expectedBytes: 42_661_414),
                LocalAIModelFile(relativePath: "speaker_encoder.onnx", downloadURL: "\(vieNeuBase)/speaker_encoder.onnx", expectedBytes: 28_303_423),
                LocalAIModelFile(relativePath: "text_encoder.onnx", downloadURL: "\(vieNeuBase)/text_encoder.onnx", expectedBytes: 26_519_943),
                LocalAIModelFile(relativePath: "reference_encoder.onnx", downloadURL: "\(vieNeuBase)/reference_encoder.onnx", expectedBytes: 10_778_145),
                LocalAIModelFile(relativePath: "duration_predictor.onnx", downloadURL: "\(vieNeuBase)/duration_predictor.onnx", expectedBytes: 727_809),
                LocalAIModelFile(relativePath: "constants.npz", downloadURL: "\(vieNeuBase)/constants.npz", expectedBytes: 53_448),
                LocalAIModelFile(relativePath: "config.json", downloadURL: "\(vieNeuBase)/config.json", expectedBytes: 2_927)
            ]
        )

        let ttsvnBase = "https://huggingface.co/dinhphuongvn/ttsvn/resolve/main"
        let ttsvnStarterPack = LocalAIModelPack(
            id: "ttsvn-vi-starter",
            name: "TTSVN Giọng Việt Chọn Lọc (ONNX)",
            subtitle: "2 giọng thuyết minh kinh điển: Việt Thảo & Ngọc Huyền (mỗi giọng 63.5 MB)",
            category: .tts,
            engineLabel: "Piper/VITS ONNX",
            licenseOrSource: "dinhphuongvn/ttsvn",
            totalMB: 127,
            voices: ["Việt Thảo", "Ngọc Huyền"],
            files: [
                LocalAIModelFile(relativePath: "viet_thao.onnx", downloadURL: "\(ttsvnBase)/viet_thao.onnx", expectedBytes: 63_516_050),
                LocalAIModelFile(relativePath: "viet_thao.onnx.json", downloadURL: "\(ttsvnBase)/viet_thao.onnx.json", expectedBytes: 4_800),
                LocalAIModelFile(relativePath: "ngoc_huyen_new.onnx", downloadURL: "\(ttsvnBase)/ngoc_huyen_new.onnx", expectedBytes: 63_516_050),
                LocalAIModelFile(relativePath: "ngoc_huyen_new.onnx.json", downloadURL: "\(ttsvnBase)/ngoc_huyen_new.onnx.json", expectedBytes: 4_800)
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
            totalMB: 14.4,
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
}

// MARK: - Resumable Local AI Model Manager

@MainActor
@Observable
final class LocalAIModelManager {
    static let shared = LocalAIModelManager()

    var installedPackIDs: Set<String> = []
    var activeDownloads: [String: Double] = [:]
    var activeStatusText: [String: String] = [:]
    var lastErrorByPack: [String: String] = [:]
    var preferredLocalTTSVoice: String = UserDefaults.standard.string(forKey: "meine.localai.ttsVoice") ?? "Việt Thảo" {
        didSet { UserDefaults.standard.set(preferredLocalTTSVoice, forKey: "meine.localai.ttsVoice") }
    }

    private var downloadTasks: [String: Task<Void, Never>] = [:]

    private init() {
        refreshInstalledState()
    }

    nonisolated static var storageRootURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MeineLocalAI", isDirectory: true)
    }

    nonisolated static func packDirectory(for packID: String) -> URL {
        storageRootURL.appendingPathComponent(packID, isDirectory: true)
    }

    func refreshInstalledState() {
        var found: Set<String> = []
        let fm = FileManager.default
        for pack in LocalAIModelCatalog.allPacks {
            let dir = Self.packDirectory(for: pack.id)
            let allPresent = pack.files.allSatisfy { file in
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
                    req.setValue("MeineiOS/5.38", forHTTPHeaderField: "User-Agent")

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

    func cancelDownload(for packID: String) {
        downloadTasks[packID]?.cancel()
        downloadTasks[packID] = nil
        activeDownloads[packID] = nil
        activeStatusText[packID] = nil
    }

    func removePack(_ packID: String) {
        cancelDownload(for: packID)
        try? FileManager.default.removeItem(at: Self.packDirectory(for: packID))
        installedPackIDs.remove(packID)
        HapticTap.light()
    }
}

// MARK: - Local AI Models Hub View (Settings -> AI Cục bộ)

struct LocalAIModelsView: View {
    @Environment(AppModel.self) private var app
    @State private var selectedCategory: LocalAIModelCategory? = nil

    private var visiblePacks: [LocalAIModelPack] {
        guard let cat = selectedCategory else { return LocalAIModelCatalog.allPacks }
        return LocalAIModelCatalog.allPacks.filter { $0.category == cat }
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
                        Label("\(manager.installedPackIDs.count)/\(LocalAIModelCatalog.allPacks.count) gói đã tải", systemImage: "checkmark.seal.fill")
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

            Section("Giọng thuyết minh mặc định") {
                Picker("Giọng VieNeu / TTSVN", selection: $manager.preferredLocalTTSVoice) {
                    ForEach(LocalAIModelCatalog.vieNeuNanoVoices, id: \.self) { v in
                        Text("\(v) (VieNeu v3)").tag(v)
                    }
                    ForEach(LocalAIModelCatalog.ttsvnVoices, id: \.id) { v in
                        Text(v.displayName).tag(v.displayName)
                    }
                }
            }
            .meineGlassListRow()
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle("AI Cục bộ")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { manager.refreshInstalledState() }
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
