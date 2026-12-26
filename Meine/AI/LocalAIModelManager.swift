import AVFoundation
import Foundation
import Combine
import SwiftUI
import UniformTypeIdentifiers

// MARK: - On-Device Local AI Model Pack Catalog (VieNeu-TTS v3, TTSVN, KorvaTTS, HT-Demucs, SenseVoice STT, Silero VAD, Voice Gender, PP-OCRv6, ComicTextDetector)

struct LocalAIModelFile: Identifiable, Hashable, Sendable {
    var id: String { relativePath }
    let relativePath: String
    let downloadURL: String
    let expectedBytes: Int64
}

enum LocalAIModelCategory: String, CaseIterable, Identifiable, Sendable {
    case tts = "TTS Giọng nói"
    case stt = "STT Phụ đề"
    case audioSeparation = "Tách nhạc & Karaoke AI"
    case vadAudio = "VAD & Phân loại"
    case ocr = "OCR Truyện/Phim"
    case samples = "Mẫu giọng"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .tts: return "waveform.and.mic"
        case .stt: return "captions.bubble.fill"
        case .audioSeparation: return "music.mic"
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

    /// Clear Vietnamese summary of the exact screens where this downloaded model activates inside Meine.
    var usageLocation: String {
        switch id {
        case "korva-tts-onnx", "vieneu-tts-v3-nano", "ttsvn-vi-starter", "piper-vi-studio-5":
            return "Đọc Truyện chữ · Thuyết minh Phim & Phim ngắn"
        case "sensevoice-stt-int8":
            return "AI nghe thoại tạo phụ đề trực tiếp (Phim & Phim ngắn)"
        case "htdemucs-ft-vocals-onnx":
            return "Karaoke tách giọng hát (Nhạc) · Lọc giọng mẫu (Giọng Meine)"
        case "silero-vad-onnx":
            return "Lọc khoảng lặng STT (Phim) · Cắt khoảng lặng tự động (Âm thanh)"
        case "voice-gender-q8":
            return "Tự khớp giọng Nam/Nữ thuyết minh Phim · Phân loại Giọng Meine"
        case "pp-ocrv6-onnx":
            return "Dịch Truyện tranh OCR · Dịch phụ đề cứng trong Phim"
        case "comic-text-detector-onnx":
            return "Nhận diện bong bóng thoại Truyện tranh"
        case "vax-voice-samples":
            return "Nghe thử & nạp mẫu vào Giọng Meine"
        default:
            return "AI Cục bộ trong Meine"
        }
    }
}

/// Strictly on-demand downloadable or user-imported cloned voice reference pack.
/// Stored outside the app bundle under `Application Support/MeineLocalAI/custom-voice-packs/<id>/`.
struct LocalAIVoicePack: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let displayName: String
    let subtitle: String
    let language: String
    let gender: String
    let refText: String
    let refAudioURL: String
    let previewAudioURL: String
    let metadataURL: String
    var vieneuVoiceURL: String? = nil
    var onnxModelURL: String? = nil
    var onnxConfigURL: String? = nil
    let totalKB: Int
    let isUserImported: Bool

    var isStandaloneNeuralModel: Bool {
        !(onnxModelURL ?? "").isEmpty && !(onnxConfigURL ?? "").isEmpty
    }

    var formattedSize: String {
        if totalKB >= 1024 {
            return String(format: "%.1f MB", Double(totalKB) / 1024.0)
        }
        return "\(max(1, totalKB)) KB"
    }
}

enum LocalAIModelCatalog {
    static let vieNeuNanoVoices: [String] = [
        "Adam", "Ái Hân", "Mỹ Duyên", "Đức Trí", "Hữu Quân",
        "Xuân Tiên", "Mai Anh", "Trúc Ly", "Anh Khôi", "Minh Quân", "Mạnh Dũng"
    ]

    static let ttsvnBaseURL = "https://huggingface.co/dinhphuongvn/ttsvn/resolve/main"
    static let maiLinhBaseURL = "https://huggingface.co/beyoru/MaiLinh-TTS-CoreML/resolve/main/Mai%20Linh"

    static let ttsvnVoices: [(id: String, displayName: String)] = [
        ("mai_linh", "Mai Linh (Nữ Phát thanh viên)"),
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

    nonisolated static func ttsvnDownloadURLs(for voiceID: String) -> (onnxURL: String, jsonURL: String, expectedBytes: Int64) {
        if voiceID == "mai_linh" {
            return (
                "\(maiLinhBaseURL)/mailinh250626.onnx",
                "\(maiLinhBaseURL)/mailinh250626.onnx.json",
                63_516_050
            )
        }
        return (
            "\(ttsvnBaseURL)/\(voiceID).onnx",
            "\(ttsvnBaseURL)/\(voiceID).onnx.json",
            63_516_050
        )
    }

    static let studio5BaseURL = "https://huggingface.co/CakeByVPBank/piper-pgl-v4-vi_VN-version39_epoch39/resolve/main"

    static let studio5Voices: [(id: String, speakerID: Int, displayName: String, gender: String)] = [
        ("ngoc_lan", 0, "Ngọc Lan (Nữ Studio · 257h)", "female"),
        ("minh_anh", 1, "Minh Anh (Nữ Studio · 257h)", "female"),
        ("quang_huy", 2, "Quang Huy (Nam Studio · 257h)", "male"),
        ("thu_ha", 3, "Thu Hà (Nữ Studio · 257h)", "female"),
        ("yen_nhi", 4, "Yến Nhi (Nữ Studio · 257h)", "female")
    ]

    static let korvaBaseURL = "https://huggingface.co/dogenthq/KorvaTTS/resolve/main"

    static let korvaVoices: [(id: String, displayName: String)] = [
        ("ngoc_huyen", "Ngọc Huyền (Nữ · KorvaTTS)"),
        ("bao_kim", "Bảo Kim (Nữ · KorvaTTS)"),
        ("khanh_vy", "Khánh Vy (Nữ · KorvaTTS)"),
        ("phuong_linh", "Phương Linh (Nữ · KorvaTTS)"),
        ("quynh_nhu", "Quỳnh Như (Nữ · KorvaTTS)"),
        ("gia_bao", "Gia Bảo (Nam · KorvaTTS)"),
        ("hoang_nam", "Hoàng Nam (Nam · KorvaTTS)"),
        ("huu_dat", "Hữu Đạt (Nam · KorvaTTS)"),
        ("quang_huy", "Quang Huy (Nam · KorvaTTS)"),
        ("thanh_phong", "Thanh Phong (Nam · KorvaTTS)")
    ]

    static let voicePacksCDNBaseURL = "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/ai-voices"
    static let voicePacksRawFallbackBaseURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/ai-voices"
    static let voicePacksReleaseBaseURL = "https://github.com/MayMayne/Meine-iOS/releases/download/meine-tts-voices-v7"

    /// Strictly on-demand downloadable Studio v8 24kHz Flow-Matching voices (Giọng Meine: Nắng · Mưa · Cầu Vồng).
    /// Shares ONE crystal-clear 24kHz VieNeu-TTS v3 Nano neural core on disk so each voice pack is < 1 MB and 100% free of Piper mud/buzz!
    static let downloadableVoicePacks: [LocalAIVoicePack] = [
        LocalAIVoicePack(
            id: "voice-tiktok-vi",
            displayName: "Nắng",
            subtitle: "Studio v8 · 24kHz · Nữ trong trẻo truyền cảm",
            language: "vi",
            gender: "female",
            refText: "Mỗi ngày một vấn đề nghị luận. Hôm nay nói về nỗ lực.",
            refAudioURL: "\(voicePacksCDNBaseURL)/voice-tiktok-vi/ref.wav",
            previewAudioURL: "\(voicePacksCDNBaseURL)/voice-tiktok-vi/preview.wav",
            metadataURL: "\(voicePacksCDNBaseURL)/voice-tiktok-vi/voice.json",
            vieneuVoiceURL: "\(voicePacksCDNBaseURL)/voice-tiktok-vi/vieneu_voice.json",
            onnxModelURL: nil,
            onnxConfigURL: nil,
            totalKB: 820,
            isUserImported: false
        ),
        LocalAIVoicePack(
            id: "voice-nomadland-vi",
            displayName: "Mưa",
            subtitle: "Studio v8 · 24kHz · Nữ trầm ấm sâu lắng",
            language: "vi",
            gender: "female",
            refText: "Có ai đó đã từng nói rằng cuộc đời của con người là những cuộc hành trình.",
            refAudioURL: "\(voicePacksCDNBaseURL)/voice-nomadland-vi/ref.wav",
            previewAudioURL: "\(voicePacksCDNBaseURL)/voice-nomadland-vi/preview.wav",
            metadataURL: "\(voicePacksCDNBaseURL)/voice-nomadland-vi/voice.json",
            vieneuVoiceURL: "\(voicePacksCDNBaseURL)/voice-nomadland-vi/vieneu_voice.json",
            onnxModelURL: nil,
            onnxConfigURL: nil,
            totalKB: 820,
            isUserImported: false
        ),
        LocalAIVoicePack(
            id: "voice-ducisreal-vi",
            displayName: "Cầu Vồng",
            subtitle: "Studio v8 · 24kHz · Nam trầm ấm kể chuyện",
            language: "vi",
            gender: "male",
            refText: "Cậu lái chiếc xe hơi quen thuộc đến trường, trong sự háo hức, pha lẫn chút hồi hộp.",
            refAudioURL: "\(voicePacksCDNBaseURL)/voice-ducisreal-vi/ref.wav",
            previewAudioURL: "\(voicePacksCDNBaseURL)/voice-ducisreal-vi/preview.wav",
            metadataURL: "\(voicePacksCDNBaseURL)/voice-ducisreal-vi/voice.json",
            vieneuVoiceURL: "\(voicePacksCDNBaseURL)/voice-ducisreal-vi/vieneu_voice.json",
            onnxModelURL: nil,
            onnxConfigURL: nil,
            totalKB: 820,
            isUserImported: false
        )
    ]

    static let ppOCRDictionaryURL = "https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_rec_onnx/resolve/main/inference.yml"

    static let allPacks: [LocalAIModelPack] = {
        let vieNeuBase = "https://huggingface.co/pnnbao-ump/VieNeu-TTS-v3-Nano/resolve/main"
        // Only the 4 forward synthesis ONNX graphs + config.json are needed for all 11 preset voices
        // (speaker_emb + style embeddings are pre-bundled in OnnxWebRuntime.bundle/nano_voices.json).
        let vieNeuPack = LocalAIModelPack(
            id: "vieneu-tts-v3-nano",
            name: "VieNeu-TTS v3 Nano (ONNX)",
            subtitle: "11 giọng Việt · 24kHz · Offline",
            category: .tts,
            engineLabel: "ONNX · 24kHz",
            licenseOrSource: "pnnbao-ump/VieNeu-TTS-v3-Nano",
            totalMB: 281.7,
            voices: vieNeuNanoVoices,
            files: [
                LocalAIModelFile(relativePath: "vector_estimator.onnx", downloadURL: vieNeuBase + "/vector_estimator.onnx", expectedBytes: 155_132_418),
                LocalAIModelFile(relativePath: "codec_decoder.onnx", downloadURL: vieNeuBase + "/codec_decoder.onnx", expectedBytes: 99_319_941),
                LocalAIModelFile(relativePath: "text_encoder.onnx", downloadURL: vieNeuBase + "/text_encoder.onnx", expectedBytes: 26_519_943),
                LocalAIModelFile(relativePath: "duration_predictor.onnx", downloadURL: vieNeuBase + "/duration_predictor.onnx", expectedBytes: 727_809),
                LocalAIModelFile(relativePath: "config.json", downloadURL: vieNeuBase + "/config.json", expectedBytes: 2_927)
            ]
        )

        let korvaPack = LocalAIModelPack(
            id: "korva-tts-onnx",
            name: "KorvaTTS — Giọng Việt-Anh 44.1 kHz",
            subtitle: "Flow-matching 44.1 kHz · Code-switching Việt-Anh · Kèm giọng Ngọc Huyền (tải thêm 9 giọng rời)",
            category: .tts,
            engineLabel: "ONNX · 44.1 kHz",
            licenseOrSource: "Apache-2.0 · dogenthq/KorvaTTS",
            totalMB: 397.9,
            voices: korvaVoices.map(\.id),
            files: [
                LocalAIModelFile(relativePath: "onnx/duration_predictor.onnx", downloadURL: korvaBaseURL + "/onnx/duration_predictor.onnx", expectedBytes: 3_573_391),
                LocalAIModelFile(relativePath: "onnx/text_encoder.onnx", downloadURL: korvaBaseURL + "/onnx/text_encoder.onnx", expectedBytes: 35_678_255),
                LocalAIModelFile(relativePath: "onnx/vector_estimator.onnx", downloadURL: korvaBaseURL + "/onnx/vector_estimator.onnx", expectedBytes: 256_700_640),
                LocalAIModelFile(relativePath: "onnx/vocoder.onnx", downloadURL: korvaBaseURL + "/onnx/vocoder.onnx", expectedBytes: 101_426_104),
                LocalAIModelFile(relativePath: "onnx/tts.json", downloadURL: korvaBaseURL + "/onnx/tts.json", expectedBytes: 8_493),
                LocalAIModelFile(relativePath: "onnx/unicode_indexer.json", downloadURL: korvaBaseURL + "/onnx/unicode_indexer.json", expectedBytes: 277_676),
                LocalAIModelFile(relativePath: "voice_styles/ngoc_huyen.json", downloadURL: korvaBaseURL + "/voice_styles/ngoc_huyen.json", expectedBytes: 273_504)
            ]
        )

        let piperStudio5Pack = LocalAIModelPack(
            id: "piper-vi-studio-5",
            name: "Vietnamese Studio 5 Giọng (257h · BigVGAN)",
            subtitle: "5 giọng sạch phòng thu (Ngọc Lan · Minh Anh · Quang Huy · Thu Hà · Yến Nhi) chỉ 73.5 MB",
            category: .tts,
            engineLabel: "BigVGAN-Snake · 22kHz",
            licenseOrSource: "MIT · CakeByVPBank/piper-pgl-v4-vi_VN",
            totalMB: 73.5,
            voices: studio5Voices.map(\.id),
            files: [
                LocalAIModelFile(relativePath: "vi_VN-csa-voice-piper-v3-medium.onnx", downloadURL: studio5BaseURL + "/vi_VN-csa-voice-piper-v3-medium.onnx", expectedBytes: 77_100_991),
                LocalAIModelFile(relativePath: "vi_VN-csa-voice-piper-v3-medium.onnx.json", downloadURL: studio5BaseURL + "/vi_VN-csa-voice-piper-v3-medium.onnx.json", expectedBytes: 5_200)
            ]
        )

        let ttsvnStarterPack = LocalAIModelPack(
            id: "ttsvn-vi-starter",
            name: "TTSVN Giọng Việt Chọn Lọc (ONNX)",
            subtitle: "Việt Thảo & Ngọc Huyền",
            category: .tts,
            engineLabel: "Piper/VITS ONNX · 22kHz",
            licenseOrSource: "dinhphuongvn/ttsvn",
            totalMB: 127,
            voices: ["viet_thao", "ngoc_huyen_new"],
            files: [
                LocalAIModelFile(relativePath: "viet_thao.onnx", downloadURL: ttsvnBaseURL + "/viet_thao.onnx", expectedBytes: 63_516_050),
                LocalAIModelFile(relativePath: "viet_thao.onnx.json", downloadURL: ttsvnBaseURL + "/viet_thao.onnx.json", expectedBytes: 4_800),
                LocalAIModelFile(relativePath: "ngoc_huyen_new.onnx", downloadURL: ttsvnBaseURL + "/ngoc_huyen_new.onnx", expectedBytes: 63_516_050),
                LocalAIModelFile(relativePath: "ngoc_huyen_new.onnx.json", downloadURL: ttsvnBaseURL + "/ngoc_huyen_new.onnx.json", expectedBytes: 4_800)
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
                LocalAIModelFile(relativePath: "model.int8.onnx", downloadURL: senseBase + "/model.int8.onnx", expectedBytes: 239_233_841),
                LocalAIModelFile(relativePath: "tokens.txt", downloadURL: senseBase + "/tokens.txt", expectedBytes: 315_894)
            ]
        )

        let htdemucsPack = LocalAIModelPack(
            id: "htdemucs-ft-vocals-onnx",
            name: "HT-Demucs FT — Tách giọng hát AI (Karaoke)",
            subtitle: "Tách giọng hát & nhạc nền sạch 44.1 kHz Stereo cho Karaoke và Voice Clone",
            category: .audioSeparation,
            engineLabel: "ONNX FP16 · 165.6 MB",
            licenseOrSource: "MIT · StemSplitio/htdemucs-ft-vocals-onnx",
            totalMB: 165.6,
            voices: [],
            files: [
                LocalAIModelFile(
                    relativePath: "htdemucs_ft_vocals_fp16weights.onnx",
                    downloadURL: "https://huggingface.co/StemSplitio/htdemucs-ft-vocals-onnx/resolve/main/htdemucs_ft_vocals_fp16weights.onnx",
                    expectedBytes: 165_612_636
                )
            ]
        )

        let sileroPack = LocalAIModelPack(
            id: "silero-vad-onnx",
            name: "Silero VAD (Lọc khoảng lặng)",
            subtitle: "Lọc giọng nói trước STT",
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
            subtitle: "Phân biệt giọng Nam/Nữ",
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

        let comicTextDetectorPack = LocalAIModelPack(
            id: "comic-text-detector-onnx",
            name: "Comic Text Detector — Nhận diện khung thoại Manga",
            subtitle: "Phát hiện bong bóng thoại truyện tranh 1024px bổ trợ Apple Vision & PP-OCRv6",
            category: .ocr,
            engineLabel: "CTD ONNX · 93.8 MB",
            licenseOrSource: "GPL-3.0 upstream · ameraino11/vibe-manga-models",
            totalMB: 93.8,
            voices: [],
            files: [
                LocalAIModelFile(
                    relativePath: "comictextdetector.onnx",
                    downloadURL: "https://huggingface.co/ameraino11/vibe-manga-models/resolve/main/mokuro/ctd/comictextdetector.onnx",
                    expectedBytes: 93_758_169
                )
            ]
        )

        let samplesPack = LocalAIModelPack(
            id: "vax-voice-samples",
            name: "Bộ 200 Mẫu Giọng Nghe Thử (MP3)",
            subtitle: "Mẫu MP3 nghe thử",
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

        return [
            sileroPack,
            genderPack,
            piperStudio5Pack,
            ttsvnStarterPack,
            vieNeuPack,
            korvaPack,
            senseVoicePack,
            htdemucsPack,
            ocrPack,
            comicTextDetectorPack,
            samplesPack
        ]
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

    /// Maps a Vietnamese Studio 5 (`piper-vi-studio-5`) voice token (`"studio:ngoc_lan"`, `"ngoc_lan"`, `"Ngọc Lan"`) to its canonical entry.
    nonisolated static func canonicalStudio5Voice(for raw: String) -> (id: String, speakerID: Int, displayName: String, gender: String)? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let explicitPrefix = trimmed.lowercased().hasPrefix("studio:")
        if explicitPrefix {
            trimmed = String(trimmed.dropFirst("studio:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !trimmed.isEmpty else { return nil }
        for v in studio5Voices {
            if explicitPrefix && v.id.caseInsensitiveCompare(trimmed) == .orderedSame {
                return v
            }
            if v.displayName.caseInsensitiveCompare(trimmed) == .orderedSame {
                return v
            }
            // Keep "quang_huy" unambiguous against KorvaTTS unless explicitly prefixed with "studio:"
            if !explicitPrefix && v.id == "quang_huy" { continue }
            if v.id.caseInsensitiveCompare(trimmed) == .orderedSame {
                return v
            }
            let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
            if shortName.caseInsensitiveCompare(trimmed) == .orderedSame {
                return v
            }
        }
        return nil
    }

    nonisolated static func canonicalVieNeuVoiceName(for raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return vieNeuNanoVoices.first { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    /// Maps a KorvaTTS voice ID (`"ngoc_huyen"`, `"korva:ngoc_huyen"`) or display name to its canonical KorvaTTS voice ID.
    nonisolated static func canonicalKorvaVoiceID(for raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let explicitKorvaPrefix = trimmed.lowercased().hasPrefix("korva:")
        if explicitKorvaPrefix {
            trimmed = String(trimmed.dropFirst("korva:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for v in korvaVoices {
            if v.id.caseInsensitiveCompare(trimmed) == .orderedSame
                || v.displayName.caseInsensitiveCompare(trimmed) == .orderedSame {
                return v.id
            }
            // Match bare Vietnamese short names except "Ngọc Huyền" unless prefixed with "korva:" (to keep TTSVN "Ngọc Huyền" legacy mapping unambiguous)
            let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
            if (explicitKorvaPrefix || v.id != "ngoc_huyen")
                && shortName.caseInsensitiveCompare(trimmed) == .orderedSame {
                return v.id
            }
        }
        return nil
    }

    nonisolated static func meineVoiceToken(for packID: String) -> String {
        let trimmed = packID.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("meine:") {
            return trimmed
        }
        return "meine:\(trimmed)"
    }

    /// Clean user-facing voice code for Giọng Meine packs (`Meine 1`, `Meine 2`, `Meine 3`, `Meine 4+`),
    /// hiding raw internal slugs like `meine:voice-tiktok-vi` in UI fields while passing non-Meine voice IDs through untouched.
    nonisolated static func displayVoiceCode(
        for raw: String,
        extraPacks: [LocalAIVoicePack] = []
    ) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard let packID = canonicalMeineVoicePackID(for: trimmed, extraPacks: extraPacks) else {
            return trimmed
        }
        if packID == "voice-tiktok-vi" { return "Meine 1" }
        if packID == "voice-nomadland-vi" { return "Meine 2" }
        if packID == "voice-ducisreal-vi" { return "Meine 3" }
        let ordered = downloadableVoicePacks + extraPacks.filter { ex in
            !downloadableVoicePacks.contains(where: { $0.id == ex.id })
        }
        if let idx = ordered.firstIndex(where: { $0.id == packID }) {
            return "Meine \(idx + 1)"
        }
        return "Meine"
    }

    /// Converts a user-typed display code (`"Meine 1"`, `"Meine 2"`, `"Meine 3"`, ...) back into the canonical storage token
    /// (`"meine:voice-tiktok-vi"` etc.) while keeping arbitrary cloud/custom voice IDs untouched.
    nonisolated static func normalizeVoiceInputToStorageToken(
        _ input: String,
        extraPacks: [LocalAIVoicePack] = []
    ) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let packID = canonicalMeineVoicePackID(for: trimmed, extraPacks: extraPacks) {
            return meineVoiceToken(for: packID)
        }
        return input
    }

    /// Maps a Giọng Meine voice ID (`"Meine 1"`, `"Meine 2"`, `"Meine 3"`, `"meine:voice-tiktok-vi"`, `"voice-tiktok-vi"`, `"Nắng"`, `"Mưa"`, `"Cầu Vồng"`, or any imported pack) to its canonical pack ID.
    nonisolated static func canonicalMeineVoicePackID(
        for raw: String,
        extraPacks: [LocalAIVoicePack] = []
    ) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("meine:") {
            trimmed = String(trimmed.dropFirst("meine:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !trimmed.isEmpty else { return nil }
        let folded = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        let compact = folded
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        if compact == "meine1" || compact == "1" {
            return "voice-tiktok-vi"
        }
        if compact == "meine2" || compact == "2" {
            return "voice-nomadland-vi"
        }
        if compact == "meine3" || compact == "3" {
            return "voice-ducisreal-vi"
        }
        if compact.hasPrefix("meine"),
           let num = Int(compact.dropFirst("meine".count)),
           num >= 1 {
            let ordered = downloadableVoicePacks + extraPacks.filter { ex in
                !downloadableVoicePacks.contains(where: { $0.id == ex.id })
            }
            if num <= ordered.count {
                return ordered[num - 1].id
            }
        }
        if folded == "nang" || folded == "giong nang" || folded == "voice-tiktok-vi" {
            return "voice-tiktok-vi"
        }
        if folded == "mua" || folded == "giong mua" || folded == "voice-nomadland-vi" {
            return "voice-nomadland-vi"
        }
        if folded == "cau vong" || folded == "cauvong" || folded == "giong cau vong"
            || folded == "ducisreal" || folded == "duc" || folded == "ductherealest"
            || folded == "giong ducisreal" || folded == "voice-ducisreal-vi" {
            return "voice-ducisreal-vi"
        }
        let candidates = downloadableVoicePacks + extraPacks
        for pack in candidates {
            if pack.id.caseInsensitiveCompare(trimmed) == .orderedSame
                || pack.displayName.caseInsensitiveCompare(trimmed) == .orderedSame {
                return pack.id
            }
            let packFolded = pack.displayName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            if packFolded == folded {
                return pack.id
            }
        }
        return nil
    }

    /// Thread-safe snapshot of built-in Giọng Meine packs (`Nắng`, `Mưa`) plus any user-imported voice packs on disk.
    nonisolated static func allVoicePacksIncludingDisk() -> [LocalAIVoicePack] {
        var result = downloadableVoicePacks
        let builtInIDs = Set(downloadableVoicePacks.map(\.id))
        let fm = FileManager.default
        if let subdirs = try? fm.contentsOfDirectory(
            at: LocalAIModelManager.customVoicePacksRootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            var imported: [LocalAIVoicePack] = []
            for dirURL in subdirs {
                let vid = dirURL.lastPathComponent
                guard !builtInIDs.contains(vid), LocalAIModelManager.isVoicePackInstalledOnDisk(vid) else { continue }
                let metaURL = dirURL.appendingPathComponent("voice.json")
                if let data = try? Data(contentsOf: metaURL),
                   let decoded = try? JSONDecoder().decode(LocalAIVoicePack.self, from: data) {
                    imported.append(decoded)
                } else if let audioURL = LocalAIModelManager.voicePackAudioURL(for: vid, preferPreview: false) {
                    let sz = (try? fm.attributesOfItem(atPath: audioURL.path)[.size] as? NSNumber)?.int64Value ?? 1024
                    imported.append(
                        LocalAIVoicePack(
                            id: vid,
                            displayName: vid,
                            subtitle: "Giọng tùy chỉnh · Giọng Meine",
                            language: "vi",
                            gender: "custom",
                            refText: "",
                            refAudioURL: audioURL.absoluteString,
                            previewAudioURL: audioURL.absoluteString,
                            metadataURL: metaURL.absoluteString,
                            totalKB: max(1, Int(sz / 1024)),
                            isUserImported: true
                        )
                    )
                }
            }
            imported.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
            result.append(contentsOf: imported)
        }
        return result
    }
}

// MARK: - Resumable Local AI Model Manager

private final class LocalAIVoicePreviewDelegate: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    let onFinish: @Sendable () -> Void

    init(onFinish: @escaping @Sendable () -> Void) {
        self.onFinish = onFinish
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish()
    }
}

private final class FastProgressDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var lastReported: Double = 0

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let p = min(0.99, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        lock.lock()
        let shouldEmit = (p - lastReported >= 0.015) || p >= 0.985
        if shouldEmit { lastReported = p }
        lock.unlock()
        if shouldEmit {
            onProgress(p)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {}
}

@MainActor
final class LocalAIModelManager: ObservableObject {
    static let shared = LocalAIModelManager()

    @Published var installedPackIDs: Set<String> = []
    @Published var installedTTSVNVoiceIDs: Set<String> = []
    @Published var installedKorvaVoiceIDs: Set<String> = []
    @Published var installedVoicePackIDs: Set<String> = []
    @Published var userImportedVoicePacks: [LocalAIVoicePack] = []

    @Published var activeDownloads: [String: Double] = [:]
    @Published var activeStatusText: [String: String] = [:]
    @Published var lastErrorByPack: [String: String] = [:]

    @Published var activeVoiceDownloads: [String: Double] = [:]
    @Published var lastErrorByVoice: [String: String] = [:]

    @Published var activeKorvaVoiceDownloads: [String: Double] = [:]
    @Published var lastErrorByKorvaVoice: [String: String] = [:]

    @Published var activeVoicePackDownloads: [String: Double] = [:]
    @Published var lastErrorByVoicePack: [String: String] = [:]
    @Published var activePreviewVoicePackID: String? = nil

    @Published var preferredLocalTTSVoice: String = {
        let saved = UserDefaults.standard.string(forKey: "meine.localai.ttsVoice") ?? "viet_thao"
        if saved.lowercased().hasPrefix("meine:")
            || saved.lowercased().hasPrefix("korva:")
            || saved.lowercased().hasPrefix("studio:") {
            return saved
        }
        if let canonical = LocalAIModelCatalog.canonicalTTSVNVoiceID(for: saved) {
            return canonical
        }
        return saved
    }() {
        didSet {
            UserDefaults.standard.set(preferredLocalTTSVoice, forKey: "meine.localai.ttsVoice")
        }
    }

    @Published var selectedCustomVoicePackID: String? = UserDefaults.standard.string(forKey: "meine.localai.selectedCustomVoicePackID") {
        didSet {
            if let id = selectedCustomVoicePackID, !id.isEmpty {
                UserDefaults.standard.set(id, forKey: "meine.localai.selectedCustomVoicePackID")
            } else {
                UserDefaults.standard.removeObject(forKey: "meine.localai.selectedCustomVoicePackID")
            }
        }
    }

    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private var voiceDownloadTasks: [String: Task<Void, Never>] = [:]
    private var korvaVoiceDownloadTasks: [String: Task<Void, Never>] = [:]
    private var voicePackDownloadTasks: [String: Task<Void, Never>] = [:]
    private var voicePackPreviewPlayer: AVAudioPlayer?
    private var voicePackPreviewDelegate: LocalAIVoicePreviewDelegate?

    private init() {
        refreshInstalledState()
    }

    static let didActivateLocalTTSNotification = Notification.Name("meine.localai.didActivateLocalTTS")

    var hasAnyInstalledTTSVNVoice: Bool {
        !installedTTSVNVoiceIDs.isEmpty
    }

    var hasAnyInstalledKorvaVoice: Bool {
        !installedKorvaVoiceIDs.isEmpty
    }

    var hasAnyInstalledVoicePack: Bool {
        !installedVoicePackIDs.isEmpty
    }

    /// True when at least one standalone trained Giọng Meine ONNX model (e.g. Nắng / Mưa) is installed on disk.
    var hasAnyInstalledStandaloneVoicePack: Bool {
        installedVoicePackIDs.contains { Self.isVoicePackStandaloneONNXInstalledOnDisk($0) }
    }

    /// True when at least one authentic on-device neural TTS synthesis model (Giọng Meine ONNX, Studio 5, TTSVN, VieNeu-TTS v3, or KorvaTTS) is downloaded.
    var hasAnyNeuralTTSBackbone: Bool {
        hasAnyInstalledStandaloneVoicePack
            || installedPackIDs.contains("piper-vi-studio-5")
            || hasAnyInstalledTTSVNVoice
            || installedPackIDs.contains("vieneu-tts-v3-nano")
            || installedPackIDs.contains("korva-tts-onnx")
    }

    var hasAnyInstalledLocalTTSModel: Bool {
        hasAnyNeuralTTSBackbone || hasAnyInstalledVoicePack
    }

    func notifyLocalTTSActivated(providerID: String, voiceID: String) {
        NotificationCenter.default.post(
            name: Self.didActivateLocalTTSNotification,
            object: nil,
            userInfo: [
                "providerID": providerID,
                "voiceID": voiceID
            ]
        )
    }

    var allAvailableVoicePacks: [LocalAIVoicePack] {
        LocalAIModelCatalog.downloadableVoicePacks + userImportedVoicePacks
    }

    nonisolated static var storageRootURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MeineLocalAI", isDirectory: true)
    }

    nonisolated static func packDirectory(for packID: String) -> URL {
        storageRootURL.appendingPathComponent(packID, isDirectory: true)
    }

    nonisolated static var customVoicePacksRootURL: URL {
        storageRootURL.appendingPathComponent("custom-voice-packs", isDirectory: true)
    }

    nonisolated static func voicePackDirectory(for voiceID: String) -> URL {
        customVoicePacksRootURL.appendingPathComponent(voiceID, isDirectory: true)
    }

    nonisolated static let standaloneVoiceModelVersion = "v8-studio-24k"
    nonisolated static let vieneuVoiceEmbeddingVersion = "v8-studio-24k-v89"

    nonisolated static func voicePackStandaloneONNXPaths(for voiceID: String) -> (onnx: URL, json: URL) {
        let dir = voicePackDirectory(for: voiceID)
        return (
            dir.appendingPathComponent("model.onnx"),
            dir.appendingPathComponent("model.onnx.json")
        )
    }

    nonisolated static func voicePackModelVersionURL(for voiceID: String) -> URL {
        voicePackDirectory(for: voiceID).appendingPathComponent("model.version")
    }

    nonisolated static func isVoicePackStandaloneONNXInstalledOnDisk(_ voiceID: String) -> Bool {
        let fm = FileManager.default
        let paths = voicePackStandaloneONNXPaths(for: voiceID)
        guard let onnxSize = (try? fm.attributesOfItem(atPath: paths.onnx.path)[.size] as? NSNumber)?.int64Value,
              let jsonSize = (try? fm.attributesOfItem(atPath: paths.json.path)[.size] as? NSNumber)?.int64Value,
              onnxSize > 10_000_000, jsonSize > 256 else {
            return false
        }
        let isBuiltInStandalone = LocalAIModelCatalog.downloadableVoicePacks.contains(where: { $0.id == voiceID && $0.isStandaloneNeuralModel })
        if isBuiltInStandalone {
            if let marker = try? String(contentsOf: voicePackModelVersionURL(for: voiceID), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
               marker == standaloneVoiceModelVersion {
                return true
            }
            if let cfgText = try? String(contentsOf: paths.json, encoding: .utf8),
               cfgText.contains(standaloneVoiceModelVersion) {
                return true
            }
            return false
        }
        return true
    }

    /// Thread-safe on-disk completeness check for any catalog ONNX model pack (e.g. `vieneu-tts-v3-nano`).
    nonisolated static func isPackInstalledOnDisk(_ packID: String) -> Bool {
        guard let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == packID }) else {
            return false
        }
        let fm = FileManager.default
        let dir = packDirectory(for: pack.id)
        return pack.files.allSatisfy { file in
            if pack.id == "pp-ocrv6-onnx" && file.relativePath == "inference.yml" {
                return true
            }
            let fURL = dir.appendingPathComponent(file.relativePath)
            guard let attrs = try? fm.attributesOfItem(atPath: fURL.path),
                  let sz = (attrs[.size] as? NSNumber)?.int64Value else { return false }
            return sz >= minimumValidBytes(for: fURL)
        }
    }

    /// Returns on-disk standalone Piper VITS ONNX model paths (`model.onnx` + `model.onnx.json`) for a Giọng Meine pack,
    /// transparently fetching or upgrading legacy v1 checkpoints to Studio v2 when needed.
    nonisolated static func ensureStandaloneONNXIfAvailable(for pack: LocalAIVoicePack) async -> (onnx: URL, json: URL)? {
        if isVoicePackStandaloneONNXInstalledOnDisk(pack.id) {
            return voicePackStandaloneONNXPaths(for: pack.id)
        }
        let catalogPack = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == pack.id })
        let modelURL = catalogPack?.onnxModelURL ?? pack.onnxModelURL
        let configURL = catalogPack?.onnxConfigURL ?? pack.onnxConfigURL
        guard let modelURL, !modelURL.isEmpty, let configURL, !configURL.isEmpty else {
            return nil
        }
        do {
            let dir = voicePackDirectory(for: pack.id)
            let fm = FileManager.default
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let destPaths = voicePackStandaloneONNXPaths(for: pack.id)

            let cfgTmp = try await downloadFileWithFallback(primaryURLString: configURL, timeout: 90)
            if fm.fileExists(atPath: destPaths.json.path) { try? fm.removeItem(at: destPaths.json) }
            try fm.moveItem(at: cfgTmp, to: destPaths.json)

            let onnxTmp = try await downloadFileWithFallback(primaryURLString: modelURL, timeout: 300)
            if fm.fileExists(atPath: destPaths.onnx.path) { try? fm.removeItem(at: destPaths.onnx) }
            try fm.moveItem(at: onnxTmp, to: destPaths.onnx)

            try? standaloneVoiceModelVersion.write(to: voicePackModelVersionURL(for: pack.id), atomically: true, encoding: .utf8)
            LocalAIRuntimeEngine.shared.invalidateVoiceConfigCache(cacheKey: "meine:\(pack.id)")

            return isVoicePackStandaloneONNXInstalledOnDisk(pack.id) ? destPaths : nil
        } catch {
            return nil
        }
    }

    nonisolated static func voicePackVieNeuEmbeddingURL(for voiceID: String) -> URL? {
        let candidate = voicePackDirectory(for: voiceID).appendingPathComponent("vieneu_voice.json")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: candidate.path),
              let sz = attrs[.size] as? NSNumber,
              sz.int64Value > 1024 else {
            return nil
        }
        return candidate
    }

    /// Ensures the real neural `vieneu_voice.json` (`speaker_emb` [192] + `style` [50, 256]) exists on disk for a Giọng Meine pack,
    /// transparently upgrading missing or legacy embeddings to Studio v8 24kHz embeddings.
    nonisolated static func ensureVieNeuEmbeddingIfAvailable(for pack: LocalAIVoicePack) async -> URL? {
        let isBuiltIn = LocalAIModelCatalog.downloadableVoicePacks.contains(where: { $0.id == pack.id })
        if let existing = voicePackVieNeuEmbeddingURL(for: pack.id) {
            if !isBuiltIn {
                return existing
            }
            if let text = try? String(contentsOf: existing, encoding: .utf8),
               text.contains(vieneuVoiceEmbeddingVersion) {
                return existing
            }
        }
        let remoteURL = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == pack.id })?.vieneuVoiceURL
            ?? pack.vieneuVoiceURL
        guard let remoteURL, !remoteURL.isEmpty else {
            return voicePackVieNeuEmbeddingURL(for: pack.id)
        }
        do {
            let dir = voicePackDirectory(for: pack.id)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent("vieneu_voice.json")
            let tmpURL = try await downloadFileWithFallback(primaryURLString: remoteURL, timeout: 45, preferFreshRaw: true)
            if FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: tmpURL, to: dest)
            await LocalONNXRuntimeBridge.shared.invalidateVieNeuVoiceCache(voicePackID: pack.id)
            return voicePackVieNeuEmbeddingURL(for: pack.id)
        } catch {
            return voicePackVieNeuEmbeddingURL(for: pack.id)
        }
    }

    nonisolated static func ttsvnVoicePaths(for voiceID: String) -> (onnx: URL, json: URL) {
        let dir = packDirectory(for: "ttsvn-vi-starter")
        return (
            dir.appendingPathComponent("\(voiceID).onnx"),
            dir.appendingPathComponent("\(voiceID).onnx.json")
        )
    }

    nonisolated static func korvaVoiceStyleURL(for voiceID: String) -> URL {
        packDirectory(for: "korva-tts-onnx")
            .appendingPathComponent("voice_styles", isDirectory: true)
            .appendingPathComponent("\(voiceID).json")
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

    nonisolated static func isKorvaVoiceInstalledOnDisk(_ voiceID: String) -> Bool {
        let fm = FileManager.default
        let styleURL = korvaVoiceStyleURL(for: voiceID)
        guard let sz = (try? fm.attributesOfItem(atPath: styleURL.path)[.size] as? NSNumber)?.int64Value else {
            return false
        }
        return sz >= 16
    }

    nonisolated static func voicePackAudioURL(for voiceID: String, preferPreview: Bool = false) -> URL? {
        let fm = FileManager.default
        let dir = voicePackDirectory(for: voiceID)
        let candidates: [String] = preferPreview
            ? ["preview.wav", "preview.m4a", "preview.mp3", "ref.wav", "ref.m4a", "ref.mp3"]
            : ["ref.wav", "ref.m4a", "ref.mp3", "preview.wav", "preview.m4a", "preview.mp3"]
        for name in candidates {
            let u = dir.appendingPathComponent(name)
            if let sz = (try? fm.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.int64Value, sz > 512 {
                return u
            }
        }
        return nil
    }

    nonisolated static func isVoicePackInstalledOnDisk(_ voiceID: String) -> Bool {
        let fm = FileManager.default
        let metaURL = voicePackDirectory(for: voiceID).appendingPathComponent("voice.json")
        guard let metaSize = (try? fm.attributesOfItem(atPath: metaURL.path)[.size] as? NSNumber)?.int64Value,
              metaSize >= 16 else {
            return false
        }
        if let builtIn = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == voiceID }) {
            if builtIn.isStandaloneNeuralModel {
                return isVoicePackStandaloneONNXInstalledOnDisk(voiceID)
            }
            if !(builtIn.vieneuVoiceURL ?? "").isEmpty {
                // Studio v8 24kHz Flow-Matching voices require a v8-studio-24k embedding AND the shared VieNeu-TTS v3 Nano core.
                // Older v8 revisions remain recognized so users keep their selection while `ensureVieNeuEmbeddingIfAvailable`
                // transparently upgrades the tiny ~180 KB JSON in-place to `v8-studio-24k-v88`.
                guard let embURL = voicePackVieNeuEmbeddingURL(for: voiceID),
                      let embText = try? String(contentsOf: embURL, encoding: .utf8),
                      embText.contains("v8-studio-24k") else {
                    return false
                }
                return isPackInstalledOnDisk("vieneu-tts-v3-nano")
            }
        }
        return voicePackAudioURL(for: voiceID, preferPreview: false) != nil
    }

    private nonisolated static func minimumValidBytes(for fileURL: URL) -> Int64 {
        let ext = fileURL.pathExtension.lowercased()
        return (ext == "json" || ext == "txt") ? 16 : 513
    }

    func refreshInstalledState() {
        var found: Set<String> = []
        let fm = FileManager.default

        var korvaVoices: Set<String> = []
        for v in LocalAIModelCatalog.korvaVoices where Self.isKorvaVoiceInstalledOnDisk(v.id) {
            korvaVoices.insert(v.id)
        }
        installedKorvaVoiceIDs = korvaVoices

        for pack in LocalAIModelCatalog.allPacks {
            let dir = Self.packDirectory(for: pack.id)
            let allPresent = pack.files.allSatisfy { file in
                // Allow v5.38 pp-ocrv6-onnx installs (before inference.yml was added) to stay recognized;
                // ensurePPOCRDictionaryIfNeeded() auto-fetches the 55 KB dictionary transparently.
                if pack.id == "pp-ocrv6-onnx" && file.relativePath == "inference.yml" {
                    return true
                }
                // Keep KorvaTTS recognized if the user replaced the default starter style with another Korva voice style.
                if pack.id == "korva-tts-onnx" && file.relativePath == "voice_styles/ngoc_huyen.json" && !korvaVoices.isEmpty {
                    return true
                }
                let fURL = dir.appendingPathComponent(file.relativePath)
                guard let attrs = try? fm.attributesOfItem(atPath: fURL.path),
                      let sz = (attrs[.size] as? NSNumber)?.int64Value else { return false }
                return sz >= Self.minimumValidBytes(for: fURL)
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

        var installedVP: Set<String> = []
        let builtInVoicePackIDs = Set(LocalAIModelCatalog.downloadableVoicePacks.map(\.id))
        for vp in LocalAIModelCatalog.downloadableVoicePacks where Self.isVoicePackInstalledOnDisk(vp.id) {
            installedVP.insert(vp.id)
        }

        var imported: [LocalAIVoicePack] = []
        if let subdirs = try? fm.contentsOfDirectory(
            at: Self.customVoicePacksRootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for dirURL in subdirs {
                let vid = dirURL.lastPathComponent
                guard !builtInVoicePackIDs.contains(vid) else { continue }
                guard Self.isVoicePackInstalledOnDisk(vid) else { continue }
                let metaURL = dirURL.appendingPathComponent("voice.json")
                if let data = try? Data(contentsOf: metaURL),
                   let decoded = try? JSONDecoder().decode(LocalAIVoicePack.self, from: data) {
                    imported.append(decoded)
                    installedVP.insert(decoded.id)
                } else if let audioURL = Self.voicePackAudioURL(for: vid, preferPreview: false) {
                    let sz = (try? fm.attributesOfItem(atPath: audioURL.path)[.size] as? NSNumber)?.int64Value ?? 1024
                    let fallbackPack = LocalAIVoicePack(
                        id: vid,
                        displayName: vid,
                        subtitle: "Giọng tùy chỉnh đã nhập từ thiết bị",
                        language: "vi",
                        gender: "custom",
                        refText: "",
                        refAudioURL: audioURL.absoluteString,
                        previewAudioURL: audioURL.absoluteString,
                        metadataURL: metaURL.absoluteString,
                        totalKB: max(1, Int(sz / 1024)),
                        isUserImported: true
                    )
                    imported.append(fallbackPack)
                    installedVP.insert(vid)
                }
            }
        }
        userImportedVoicePacks = imported.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        installedVoicePackIDs = installedVP

        if let sel = selectedCustomVoicePackID, !installedVP.contains(sel) {
            selectedCustomVoicePackID = nil
        }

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
                    let minValid = Self.minimumValidBytes(for: dest)
                    if let attrs = try? fm.attributesOfItem(atPath: dest.path),
                       let existingSize = (attrs[.size] as? NSNumber)?.int64Value,
                       existingSize >= minValid,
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
                    req.timeoutInterval = 240
                    req.setValue("MeineiOS/5.39", forHTTPHeaderField: "User-Agent")

                    let (tmpURL, response) = try await URLSession.shared.download(for: req)
                    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                        try? fm.removeItem(at: tmpURL)
                        throw URLError(.badServerResponse)
                    }
                    try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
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
                if pack.id == "korva-tts-onnx" {
                    let v = installedKorvaVoiceIDs.contains("ngoc_huyen") ? "ngoc_huyen" : (installedKorvaVoiceIDs.sorted().first ?? "ngoc_huyen")
                    let token = "korva:\(v)"
                    preferredLocalTTSVoice = token
                    notifyLocalTTSActivated(providerID: "localai.korva", voiceID: token)
                } else if pack.id == "piper-vi-studio-5" {
                    let token = "studio:\(LocalAIModelCatalog.studio5Voices[0].id)"
                    preferredLocalTTSVoice = token
                    notifyLocalTTSActivated(providerID: "localai.studio5", voiceID: token)
                } else if pack.id == "vieneu-tts-v3-nano" {
                    let v = LocalAIModelCatalog.vieNeuNanoVoices.first ?? "Đức Trí"
                    preferredLocalTTSVoice = v
                    notifyLocalTTSActivated(providerID: "localai.vieneu", voiceID: v)
                } else if pack.id == "ttsvn-vi-starter" {
                    let v = installedTTSVNVoiceIDs.contains("viet_thao") ? "viet_thao" : (installedTTSVNVoiceIDs.sorted().first ?? "viet_thao")
                    preferredLocalTTSVoice = v
                    notifyLocalTTSActivated(providerID: "localai.ttsvn", voiceID: v)
                }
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
            let urls = LocalAIModelCatalog.ttsvnDownloadURLs(for: voiceID)
            let files: [(rel: String, url: String, expected: Int64)] = [
                ("\(voiceID).onnx.json", urls.jsonURL, 4_800),
                ("\(voiceID).onnx", urls.onnxURL, urls.expectedBytes)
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
                    try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: dest.path) {
                        try? fm.removeItem(at: dest)
                    }
                    try fm.moveItem(at: tmpURL, to: dest)
                    activeVoiceDownloads[voiceID] = idx == 0 ? 0.12 : 0.99
                }
                activeVoiceDownloads[voiceID] = nil
                preferredLocalTTSVoice = voiceID
                refreshInstalledState()
                notifyLocalTTSActivated(providerID: "localai.ttsvn", voiceID: voiceID)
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

    // MARK: KorvaTTS Individual Voice Styles (~271 KB JSON on-demand)

    func downloadKorvaVoice(id voiceID: String) {
        guard korvaVoiceDownloadTasks[voiceID] == nil else { return }
        lastErrorByKorvaVoice[voiceID] = nil
        activeKorvaVoiceDownloads[voiceID] = 0.05

        let task = Task {
            defer { korvaVoiceDownloadTasks[voiceID] = nil }
            let fm = FileManager.default
            let dest = Self.korvaVoiceStyleURL(for: voiceID)
            do {
                guard let remoteURL = URL(string: "\(LocalAIModelCatalog.korvaBaseURL)/voice_styles/\(voiceID).json") else {
                    throw URLError(.badURL)
                }
                var req = URLRequest(url: remoteURL)
                req.timeoutInterval = 90
                req.setValue("MeineiOS/5.39", forHTTPHeaderField: "User-Agent")
                activeKorvaVoiceDownloads[voiceID] = 0.35
                let (tmpURL, response) = try await URLSession.shared.download(for: req)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    try? fm.removeItem(at: tmpURL)
                    throw URLError(.badServerResponse)
                }
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: dest.path) {
                    try? fm.removeItem(at: dest)
                }
                try fm.moveItem(at: tmpURL, to: dest)
                activeKorvaVoiceDownloads[voiceID] = nil
                refreshInstalledState()
                if installedPackIDs.contains("korva-tts-onnx") {
                    let token = "korva:\(voiceID)"
                    preferredLocalTTSVoice = token
                    notifyLocalTTSActivated(providerID: "localai.korva", voiceID: token)
                }
                HapticTap.success()
            } catch {
                activeKorvaVoiceDownloads[voiceID] = nil
                if !Task.isCancelled {
                    lastErrorByKorvaVoice[voiceID] = "Lỗi tải: \(error.localizedDescription)"
                }
            }
        }
        korvaVoiceDownloadTasks[voiceID] = task
    }

    func cancelKorvaVoiceDownload(id voiceID: String) {
        korvaVoiceDownloadTasks[voiceID]?.cancel()
        korvaVoiceDownloadTasks[voiceID] = nil
        activeKorvaVoiceDownloads[voiceID] = nil
    }

    func removeKorvaVoice(id voiceID: String) {
        cancelKorvaVoiceDownload(id: voiceID)
        try? FileManager.default.removeItem(at: Self.korvaVoiceStyleURL(for: voiceID))
        refreshInstalledState()
        HapticTap.light()
    }

    // MARK: On-Demand Cloned Voice Packs & Custom Local Audio Import

    private nonisolated static func rawFallbackURL(for urlString: String) -> String? {
        let cdnPrefix = "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/"
        guard urlString.hasPrefix(cdnPrefix) else { return nil }
        return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/" + String(urlString.dropFirst(cdnPrefix.count))
    }

    private nonisolated static func downloadFileWithFallback(
        primaryURLString: String,
        timeout: TimeInterval = 90,
        preferFreshRaw: Bool = false
    ) async throws -> URL {
        var candidates: [String] = []
        if preferFreshRaw, let raw = rawFallbackURL(for: primaryURLString) {
            candidates.append(raw)
            candidates.append(primaryURLString)
        } else {
            candidates.append(primaryURLString)
            if let fallback = rawFallbackURL(for: primaryURLString) {
                candidates.append(fallback)
            }
        }
        var lastErr: Error = URLError(.badServerResponse)
        for urlStr in candidates {
            guard let remoteURL = URL(string: urlStr) else {
                lastErr = URLError(.badURL)
                continue
            }
            var req = URLRequest(url: remoteURL)
            req.timeoutInterval = timeout
            if preferFreshRaw {
                req.cachePolicy = .reloadIgnoringLocalCacheData
            }
            req.setValue("MeineiOS/6.9.4", forHTTPHeaderField: "User-Agent")
            do {
                let (tmpURL, response) = try await URLSession.shared.download(for: req)
                if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                    return tmpURL
                }
                try? FileManager.default.removeItem(at: tmpURL)
                lastErr = URLError(.badServerResponse)
            } catch {
                if Task.isCancelled { throw error }
                lastErr = error
            }
        }
        throw lastErr
    }

    private nonisolated static func downloadFileWithProgress(
        urlString: String,
        destination: URL,
        timeout: TimeInterval = 300,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard let remoteURL = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: remoteURL)
        req.timeoutInterval = timeout
        req.setValue("MeineiOS/6.6.9", forHTTPHeaderField: "User-Agent")

        let delegate = FastProgressDownloadDelegate(onProgress: onProgress)
        let (tmpURL, response) = try await URLSession.shared.download(for: req, delegate: delegate)
        let fm = FileManager.default
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? fm.removeItem(at: tmpURL)
            throw URLError(.badServerResponse)
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            try? fm.removeItem(at: destination)
        }
        try fm.moveItem(at: tmpURL, to: destination)
        onProgress(1.0)
    }

    func downloadVoicePack(_ pack: LocalAIVoicePack) {
        guard !pack.isUserImported, voicePackDownloadTasks[pack.id] == nil else { return }
        lastErrorByVoicePack[pack.id] = nil
        activeVoicePackDownloads[pack.id] = 0.02

        let task = Task {
            defer { voicePackDownloadTasks[pack.id] = nil }
            let fm = FileManager.default
            let dir = Self.voicePackDirectory(for: pack.id)
            var smallFiles: [(filename: String, url: String)] = [
                ("voice.json", pack.metadataURL),
                ("ref.wav", pack.refAudioURL),
                ("preview.wav", pack.previewAudioURL)
            ]
            if let cfgURL = pack.onnxConfigURL, !cfgURL.isEmpty {
                smallFiles.append(("model.onnx.json", cfgURL))
            }
            if let embURL = pack.vieneuVoiceURL, !embURL.isEmpty {
                smallFiles.append(("vieneu_voice.json", embURL))
            }
            let hasStandaloneONNX = !(pack.onnxModelURL ?? "").isEmpty
            let needsSharedVieNeuCore = !hasStandaloneONNX
                && !(pack.vieneuVoiceURL ?? "").isEmpty
                && !Self.isPackInstalledOnDisk("vieneu-tts-v3-nano")
            let smallShare = (hasStandaloneONNX || needsSharedVieNeuCore) ? 0.12 : 1.0

            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                for (idx, item) in smallFiles.enumerated() {
                    if Task.isCancelled { return }
                    let dest = dir.appendingPathComponent(item.filename)
                    let tmpURL = try await Self.downloadFileWithFallback(
                        primaryURLString: item.url,
                        preferFreshRaw: item.filename == "vieneu_voice.json"
                    )
                    try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: dest.path) {
                        try? fm.removeItem(at: dest)
                    }
                    try fm.moveItem(at: tmpURL, to: dest)
                    activeVoicePackDownloads[pack.id] = smallShare * (Double(idx + 1) / Double(smallFiles.count))
                }

                if let onnxURL = pack.onnxModelURL, !onnxURL.isEmpty {
                    let onnxDest = Self.voicePackStandaloneONNXPaths(for: pack.id).onnx
                    let packID = pack.id
                    try await Self.downloadFileWithProgress(
                        urlString: onnxURL,
                        destination: onnxDest,
                        timeout: 300
                    ) { frac in
                        Task { @MainActor in
                            self.activeVoicePackDownloads[packID] = smallShare + (1.0 - smallShare) * frac
                        }
                    }
                    try? Self.standaloneVoiceModelVersion.write(
                        to: Self.voicePackModelVersionURL(for: pack.id),
                        atomically: true,
                        encoding: .utf8
                    )
                    LocalAIRuntimeEngine.shared.invalidateVoiceConfigCache(cacheKey: "meine:\(pack.id)")
                } else if !(pack.vieneuVoiceURL ?? "").isEmpty {
                    // Studio v8 24kHz Flow-Matching: remove any legacy v1-v7 Piper checkpoint (~63.5 MB saved)
                    let legacyPaths = Self.voicePackStandaloneONNXPaths(for: pack.id)
                    try? fm.removeItem(at: legacyPaths.onnx)
                    try? fm.removeItem(at: legacyPaths.json)
                    try? fm.removeItem(at: Self.voicePackModelVersionURL(for: pack.id))

                    // Auto-install shared VieNeu-TTS v3 Nano 24kHz core once so 1-tap voice download works immediately offline
                    if needsSharedVieNeuCore,
                       let corePack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "vieneu-tts-v3-nano" }) {
                        let coreDir = Self.packDirectory(for: corePack.id)
                        try fm.createDirectory(at: coreDir, withIntermediateDirectories: true)
                        let totalExpected = max(Int64(1), corePack.files.reduce(Int64(0)) { $0 + max($1.expectedBytes, 1024) })
                        var completedBytes: Int64 = 0
                        let voiceID = pack.id

                        for file in corePack.files {
                            if Task.isCancelled { return }
                            let dest = coreDir.appendingPathComponent(file.relativePath)
                            let minValid = Self.minimumValidBytes(for: dest)
                            if let attrs = try? fm.attributesOfItem(atPath: dest.path),
                               let existingSize = (attrs[.size] as? NSNumber)?.int64Value,
                               existingSize >= minValid,
                               existingSize >= Int64(Double(file.expectedBytes) * 0.85) {
                                completedBytes += max(file.expectedBytes, existingSize)
                                activeVoicePackDownloads[voiceID] = min(
                                    0.99,
                                    smallShare + (1.0 - smallShare) * (Double(completedBytes) / Double(totalExpected))
                                )
                                continue
                            }
                            let baseBytes = completedBytes
                            let fileExpected = max(file.expectedBytes, 1024)
                            try await Self.downloadFileWithProgress(
                                urlString: file.downloadURL,
                                destination: dest,
                                timeout: 300
                            ) { fileFrac in
                                let approx = Double(baseBytes) + Double(fileExpected) * fileFrac
                                let overall = min(0.99, smallShare + (1.0 - smallShare) * (approx / Double(totalExpected)))
                                Task { @MainActor in
                                    self.activeVoicePackDownloads[voiceID] = overall
                                }
                            }
                            completedBytes += fileExpected
                            activeVoicePackDownloads[voiceID] = min(
                                0.99,
                                smallShare + (1.0 - smallShare) * (Double(completedBytes) / Double(totalExpected))
                            )
                        }
                    }
                    await LocalONNXRuntimeBridge.shared.invalidateVieNeuVoiceCache(voicePackID: pack.id)
                }

                activeVoicePackDownloads[pack.id] = nil
                selectedCustomVoicePackID = pack.id
                let token = LocalAIModelCatalog.meineVoiceToken(for: pack.id)
                refreshInstalledState()
                if hasAnyNeuralTTSBackbone {
                    preferredLocalTTSVoice = token
                    notifyLocalTTSActivated(providerID: "localai.meine-voices", voiceID: token)
                }
                HapticTap.success()
            } catch {
                activeVoicePackDownloads[pack.id] = nil
                if !Task.isCancelled {
                    lastErrorByVoicePack[pack.id] = "Lỗi tải giọng: \(error.localizedDescription)"
                }
            }
        }
        voicePackDownloadTasks[pack.id] = task
    }

    func cancelVoicePackDownload(id voiceID: String) {
        voicePackDownloadTasks[voiceID]?.cancel()
        voicePackDownloadTasks[voiceID] = nil
        activeVoicePackDownloads[voiceID] = nil
    }

    func removeVoicePack(id voiceID: String) {
        cancelVoicePackDownload(id: voiceID)
        if activePreviewVoicePackID == voiceID {
            stopVoicePackPreview()
        }
        try? FileManager.default.removeItem(at: Self.voicePackDirectory(for: voiceID))
        if selectedCustomVoicePackID == voiceID {
            selectedCustomVoicePackID = nil
        }
        refreshInstalledState()
        HapticTap.light()
    }

    private nonisolated static func transcodeAudioToMono24kWAV(
        sourceURL: URL,
        destinationURL: URL,
        maxSeconds: Double = 15.0
    ) throws {
        let inputFile = try AVAudioFile(forReading: sourceURL)
        let inFormat = inputFile.processingFormat
        guard let outFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 24_000,
            channels: 1,
            interleaved: true
        ), let converter = AVAudioConverter(from: inFormat, to: outFormat) else {
            throw NSError(domain: "MeineLocalAI", code: -10, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được bộ chuyển đổi WAV."])
        }

        let outFile = try AVAudioFile(
            forWriting: destinationURL,
            settings: outFormat.settings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )

        let maxOutFrames = AVAudioFramePosition(maxSeconds * 24_000.0)
        var writtenFrames: AVAudioFramePosition = 0
        let readCap: AVAudioFrameCount = 8_192
        let outCap: AVAudioFrameCount = 8_192
        guard let readBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: readCap),
              let outBuf = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: outCap) else {
            throw NSError(domain: "MeineLocalAI", code: -11, userInfo: [NSLocalizedDescriptionKey: "Không cấp phát được bộ đệm chuyển đổi âm thanh."])
        }

        var inputEOF = false
        while writtenFrames < maxOutFrames {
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
            if outBuf.frameLength > 0 {
                let remaining = maxOutFrames - writtenFrames
                if AVAudioFramePosition(outBuf.frameLength) > remaining {
                    outBuf.frameLength = AVAudioFrameCount(remaining)
                }
                try outFile.write(from: outBuf)
                writtenFrames += AVAudioFramePosition(outBuf.frameLength)
            }
            if status == .endOfStream || status == .error || (outBuf.frameLength == 0 && inputEOF) {
                break
            }
        }
        guard writtenFrames > 0 else {
            throw NSError(domain: "MeineLocalAI", code: -12, userInfo: [NSLocalizedDescriptionKey: "Tệp âm thanh trống hoặc không giải mã được."])
        }
    }

    @discardableResult
    func importCustomVoicePack(
        audioURL: URL,
        displayName: String,
        refText: String = "",
        genderOverride: String? = nil
    ) throws -> LocalAIVoicePack {
        let accessed = audioURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { audioURL.stopAccessingSecurityScopedResource() }
        }

        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: audioURL.path)
        let rawSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard rawSize > 512 else {
            throw NSError(domain: "MeineLocalAI", code: -1, userInfo: [NSLocalizedDescriptionKey: "Tệp âm thanh quá nhỏ hoặc không hợp lệ."])
        }

        let cleanName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty
            ? audioURL.deletingPathExtension().lastPathComponent
            : cleanName
        let voiceID = "custom-\(UUID().uuidString.prefix(8).lowercased())"
        let dir = Self.voicePackDirectory(for: voiceID)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let ext = audioURL.pathExtension.lowercased()
        let refWavURL = dir.appendingPathComponent("ref.wav")
        let previewWavURL = dir.appendingPathComponent("preview.wav")
        let storedRefURL: URL
        let storedPreviewURL: URL

        if ext == "wav" {
            try fm.copyItem(at: audioURL, to: refWavURL)
            try fm.copyItem(at: audioURL, to: previewWavURL)
            storedRefURL = refWavURL
            storedPreviewURL = previewWavURL
        } else {
            do {
                try Self.transcodeAudioToMono24kWAV(sourceURL: audioURL, destinationURL: refWavURL, maxSeconds: 15.0)
                try fm.copyItem(at: refWavURL, to: previewWavURL)
                storedRefURL = refWavURL
                storedPreviewURL = previewWavURL
            } catch {
                try? fm.removeItem(at: refWavURL)
                try? fm.removeItem(at: previewWavURL)
                let safeExt = ["m4a", "mp3", "aac", "flac", "ogg"].contains(ext) ? ext : "m4a"
                let fallbackRef = dir.appendingPathComponent("ref.\(safeExt)")
                let fallbackPreview = dir.appendingPathComponent("preview.\(safeExt)")
                try fm.copyItem(at: audioURL, to: fallbackRef)
                try fm.copyItem(at: audioURL, to: fallbackPreview)
                storedRefURL = fallbackRef
                storedPreviewURL = fallbackPreview
            }
        }

        let refBytes = (try? fm.attributesOfItem(atPath: storedRefURL.path)[.size] as? NSNumber)?.int64Value ?? rawSize
        let prevBytes = (try? fm.attributesOfItem(atPath: storedPreviewURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        let totalKB = max(1, Int((refBytes + prevBytes) / 1024))
        let metaURL = dir.appendingPathComponent("voice.json")
        let resolvedGender = (genderOverride?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? genderOverride!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "custom"
        let genderSubtitle = resolvedGender == "female" ? "Nữ" : (resolvedGender == "male" ? "Nam" : "Tùy chỉnh")

        let pack = LocalAIVoicePack(
            id: voiceID,
            displayName: finalName,
            subtitle: "Giọng \(genderSubtitle) · Giọng Meine · \(storedRefURL.pathExtension.uppercased())",
            language: "vi",
            gender: resolvedGender,
            refText: refText.trimmingCharacters(in: .whitespacesAndNewlines),
            refAudioURL: storedRefURL.absoluteString,
            previewAudioURL: storedPreviewURL.absoluteString,
            metadataURL: metaURL.absoluteString,
            totalKB: totalKB,
            isUserImported: true
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let metaData = try encoder.encode(pack)
        try metaData.write(to: metaURL, options: .atomic)

        selectedCustomVoicePackID = pack.id
        refreshInstalledState()
        if hasAnyNeuralTTSBackbone {
            let token = LocalAIModelCatalog.meineVoiceToken(for: pack.id)
            preferredLocalTTSVoice = token
            notifyLocalTTSActivated(providerID: "localai.meine-voices", voiceID: token)
        }
        HapticTap.success()
        return pack
    }

    /// Reads up to 4s of 16 kHz mono Float32 samples from an audio file for `voice-gender-q8` auto-classification.
    private nonisolated static func load16kMonoSamples(from url: URL, maxSeconds: Double = 4.0) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url),
              let dstFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: file.processingFormat, to: dstFmt) else {
            return nil
        }
        let maxFrames = Int(maxSeconds * 16_000)
        var out: [Float] = []
        out.reserveCapacity(maxFrames)
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096),
              let outBuf = AVAudioPCMBuffer(pcmFormat: dstFmt, frameCapacity: 4096) else { return nil }
        var eof = false
        while out.count < maxFrames {
            outBuf.frameLength = 0
            var err: NSError?
            let st = converter.convert(to: outBuf, error: &err) { _, status in
                if eof { status.pointee = .endOfStream; return nil }
                do {
                    inBuf.frameLength = 0
                    try file.read(into: inBuf, frameCount: 4096)
                    if inBuf.frameLength == 0 {
                        eof = true; status.pointee = .endOfStream; return nil
                    }
                    status.pointee = .haveData
                    return inBuf
                } catch {
                    eof = true; status.pointee = .endOfStream; return nil
                }
            }
            if let ch = outBuf.floatChannelData?[0], outBuf.frameLength > 0 {
                let take = min(Int(outBuf.frameLength), maxFrames - out.count)
                out.append(contentsOf: UnsafeBufferPointer(start: ch, count: take))
            }
            if st == .endOfStream || st == .error || (outBuf.frameLength == 0 && eof) { break }
        }
        return out.count >= 4000 ? out : nil
    }

    /// Imports a custom voice reference pack with optional on-device HT-Demucs vocal isolation and automatic Voice Gender classification.
    @discardableResult
    func importCustomVoicePackWithAI(
        audioURL: URL,
        displayName: String,
        refText: String = "",
        cleanVocalsWithDemucs: Bool
    ) async throws -> LocalAIVoicePack {
        let accessed = audioURL.startAccessingSecurityScopedResource()
        defer { if accessed { audioURL.stopAccessingSecurityScopedResource() } }

        let tmpCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-voice-in-\(UUID().uuidString).\(audioURL.pathExtension.isEmpty ? "m4a" : audioURL.pathExtension)")
        try? FileManager.default.removeItem(at: tmpCopy)
        try FileManager.default.copyItem(at: audioURL, to: tmpCopy)
        defer { try? FileManager.default.removeItem(at: tmpCopy) }

        var effectiveAudioURL = tmpCopy
        if cleanVocalsWithDemucs && installedPackIDs.contains("htdemucs-ft-vocals-onnx") {
            let stems = try await LocalAIRuntimeEngine.shared.separateVocalsDemucs(audioURL: tmpCopy)
            effectiveAudioURL = stems.vocalsURL
        }

        var detectedGender: String? = nil
        if installedPackIDs.contains("voice-gender-q8"),
           let samples16k = Self.load16kMonoSamples(from: effectiveAudioURL),
           let classified = await LocalAIRuntimeEngine.shared.classifyVoiceGender(samples16kMono: samples16k),
           classified.confidence >= 0.58 {
            detectedGender = classified.isFemale ? "female" : "male"
        }

        return try importCustomVoicePack(
            audioURL: effectiveAudioURL,
            displayName: displayName,
            refText: refText,
            genderOverride: detectedGender
        )
    }

    func playVoicePackPreview(id voiceID: String) {
        if activePreviewVoicePackID == voiceID, let existing = voicePackPreviewPlayer, existing.isPlaying {
            stopVoicePackPreview()
            return
        }
        stopVoicePackPreview()
        guard let audioURL = Self.voicePackAudioURL(for: voiceID, preferPreview: true) else {
            lastErrorByVoicePack[voiceID] = "Không tìm thấy tệp âm thanh nghe thử."
            return
        }
        AudioSessionCoordinator.shared.applySynchronously(.ttsDuckedMusic, owner: .system)
        do {
            let player = try AVAudioPlayer(contentsOf: audioURL)
            let delegate = LocalAIVoicePreviewDelegate { [weak self] in
                Task { @MainActor in
                    guard let self, self.activePreviewVoicePackID == voiceID else { return }
                    self.activePreviewVoicePackID = nil
                    self.voicePackPreviewPlayer = nil
                    self.voicePackPreviewDelegate = nil
                }
            }
            player.delegate = delegate
            player.prepareToPlay()
            player.play()
            voicePackPreviewPlayer = player
            voicePackPreviewDelegate = delegate
            activePreviewVoicePackID = voiceID
            lastErrorByVoicePack[voiceID] = nil
            HapticTap.selection()
        } catch {
            lastErrorByVoicePack[voiceID] = "Không phát được mẫu giọng: \(error.localizedDescription)"
        }
    }

    func stopVoicePackPreview() {
        voicePackPreviewPlayer?.stop()
        voicePackPreviewPlayer = nil
        voicePackPreviewDelegate = nil
        activePreviewVoicePackID = nil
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
        } else if packID == "korva-tts-onnx" {
            for v in LocalAIModelCatalog.korvaVoices {
                cancelKorvaVoiceDownload(id: v.id)
            }
        }
        try? FileManager.default.removeItem(at: Self.packDirectory(for: packID))
        refreshInstalledState()
        HapticTap.light()
    }
}

// MARK: - Local AI Models Hub View (Settings -> AI Cục bộ)

struct LocalAIModelsView: View {
    @EnvironmentObject private var app: AppModel
    @State private var selectedCategory: LocalAIModelCategory? = nil
    @State private var showAllTTSVNVoices: Bool = false
    @State private var showAllKorvaVoices: Bool = false
    @State private var showCustomVoicePacks: Bool = false
    @State private var showVoiceSamplesBrowser: Bool = false
    @State private var sampleSearchText: String = ""
    @State private var sampleEntries: [ZIPEntry] = []
    @State private var activeSampleName: String? = nil
    @State private var samplePlayer: AVAudioPlayer? = nil
    @State private var isSynthesizingDemo: Bool = false
    @State private var demoStatusMessage: String? = nil
    @State private var showImportVoicePicker: Bool = false
    @State private var pendingImportAudioURL: URL? = nil
    @State private var showImportVoiceSheet: Bool = false
    @State private var importVoiceName: String = ""
    @State private var importVoiceRefText: String = ""
    @State private var importVoiceError: String? = nil
    @State private var importUseDemucsClean: Bool = false
    @State private var isImportingCustomVoice: Bool = false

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
        @CompatBindable var manager = LocalAIModelManager.shared
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        MeineIconBadge(systemName: "cpu.fill", tint: app.theme.filledAccentColor, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kho Mô hình AI Cục bộ (On-Device)")
                                .font(.headline)
                            Text("KorvaTTS 44.1 kHz · VieNeu v3 · TTSVN · HT-Demucs · SenseVoice · PP-OCRv6 · CTD")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 12) {
                        Label(
                            "\(manager.installedPackIDs.count)/\(LocalAIModelCatalog.allPacks.count) gói · \(manager.installedTTSVNVoiceIDs.count) TTSVN · \(manager.installedKorvaVoiceIDs.count) Korva",
                            systemImage: "checkmark.seal.fill"
                        )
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
                                Label(pack.usageLocation, systemImage: "arrow.turn.down.right")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .lineLimit(2)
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

            korvaVoicesSection(manager)
            customVoicePacksSection(manager)

            Section("Thư viện \(LocalAIModelCatalog.ttsvnVoices.count) Giọng Phát Thanh & TTSVN (Tải lẻ ~63.5 MB)") {
                DisclosureGroup(
                    "Quản lý \(LocalAIModelCatalog.ttsvnVoices.count) giọng đọc (\(manager.installedTTSVNVoiceIDs.count)/\(LocalAIModelCatalog.ttsvnVoices.count) đã cài)",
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
                                    Text(installed ? "Đã tải" : "63.5 MB · Piper VITS 22kHz")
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
                Picker("Giọng AI Cục bộ", selection: $manager.preferredLocalTTSVoice) {
                    Section("Giọng Meine (Clone)") {
                        ForEach(manager.allAvailableVoicePacks) { vp in
                            let suffix = manager.installedVoicePackIDs.contains(vp.id) ? " ✓" : ""
                            let genderTag = vp.gender == "female" ? "Nữ" : (vp.gender == "male" ? "Nam" : "Clone")
                            Text("\(vp.displayName) (\(genderTag) · Giọng Meine)\(suffix)")
                                .tag(LocalAIModelCatalog.meineVoiceToken(for: vp.id))
                        }
                    }
                    if manager.installedPackIDs.contains("piper-vi-studio-5") {
                        Section("Vietnamese Studio 5 (257h · 22kHz)") {
                            ForEach(LocalAIModelCatalog.studio5Voices, id: \.id) { v in
                                Text("\(v.displayName) ✓").tag("studio:\(v.id)")
                            }
                        }
                    }
                    if manager.installedPackIDs.contains("korva-tts-onnx") || manager.hasAnyInstalledKorvaVoice {
                        Section("KorvaTTS Việt-Anh (44.1 kHz)") {
                            ForEach(LocalAIModelCatalog.korvaVoices, id: \.id) { v in
                                let suffix = manager.installedKorvaVoiceIDs.contains(v.id) ? " ✓" : ""
                                Text(v.displayName + suffix).tag("korva:\(v.id)")
                            }
                        }
                    }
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
                .compatOnChange(of: manager.preferredLocalTTSVoice) { _, nextVoice in
                    let provID = LocalAIRuntimeEngine.providerID(
                        forLocalVoiceID: nextVoice,
                        extraPacks: manager.userImportedVoicePacks
                    )
                    manager.notifyLocalTTSActivated(providerID: provID, voiceID: nextVoice)
                }

                let canRunLocalTTS = manager.hasAnyInstalledLocalTTSModel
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
                            HStack(spacing: 8) {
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

                                Button {
                                    promoteSampleEntryToMeineVoice(entry, title: cleanTitle)
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Thêm \(cleanTitle) vào Giọng Meine")
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .compatOnChange(of: showVoiceSamplesBrowser) { _, open in
                        if open && sampleEntries.isEmpty {
                            loadVoiceSampleEntries()
                        }
                    }
                }
                .meineGlassListRow()
            }
        }
        .listStyle(.insetGrouped)
        .compatScrollContentBackground(.hidden)
        .navigationTitle("AI Cục bộ")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showImportVoicePicker,
            allowedContentTypes: [
                .audio,
                .wav,
                .mp3,
                .mpeg4Audio
            ],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                pendingImportAudioURL = url
                importVoiceName = url.deletingPathExtension().lastPathComponent
                importVoiceRefText = ""
                importVoiceError = nil
                showImportVoiceSheet = true
            case .failure(let error):
                app.showHUD("Không mở được tệp âm thanh: \(error.localizedDescription)")
            }
        }
        .sheet(isPresented: $showImportVoiceSheet) {
            importVoicePackSheet
        }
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
            manager.stopVoicePackPreview()
        }
    }

    @ViewBuilder
    private func korvaVoicesSection(_ manager: LocalAIModelManager) -> some View {
        let baseInstalled = manager.installedPackIDs.contains("korva-tts-onnx")
        Section("10 Giọng KorvaTTS (Tải rời)") {
            DisclosureGroup(
                "Quản lý 10 giọng KorvaTTS 44.1 kHz (\(manager.installedKorvaVoiceIDs.count)/10 đã cài)",
                isExpanded: $showAllKorvaVoices
            ) {
                if !baseInstalled {
                    Text("Cần tải gói nền KorvaTTS (~398 MB) ở trên.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                }
                ForEach(LocalAIModelCatalog.korvaVoices, id: \.id) { voice in
                    let installed = manager.installedKorvaVoiceIDs.contains(voice.id)
                    let vProg = manager.activeKorvaVoiceDownloads[voice.id]
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(voice.displayName)
                                .font(.subheadline.weight(installed ? .semibold : .regular))
                            if let err = manager.lastErrorByKorvaVoice[voice.id] {
                                Text(err).font(.caption2).foregroundStyle(.red)
                            } else {
                                Text(installed ? "Đã tải · 271 KB" : "271 KB · 44.1 kHz Việt-Anh")
                                    .font(.caption2)
                                    .foregroundStyle(installed ? app.theme.successColor : .secondary)
                            }
                        }
                        Spacer()
                        if let vProg {
                            ProgressView(value: vProg)
                                .frame(width: 56)
                            Button {
                                manager.cancelKorvaVoiceDownload(id: voice.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        } else if installed {
                            if baseInstalled {
                                Button {
                                    manager.preferredLocalTTSVoice = "korva:\(voice.id)"
                                    playLiveLocalTTSDemo(voiceOverride: "korva:\(voice.id)")
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                                .buttonStyle(.plain)
                            }
                            Button(role: .destructive) {
                                manager.removeKorvaVoice(id: voice.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        } else {
                            Button {
                                HapticTap.light()
                                manager.downloadKorvaVoice(id: voice.id)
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
    }

    @ViewBuilder
    private func customVoicePacksSection(_ manager: LocalAIModelManager) -> some View {
        let allPacks = manager.allAvailableVoicePacks
        Section("Giọng Meine (Mô hình TTS độc lập · Tải rời)") {
            DisclosureGroup(
                "Quản lý Giọng Meine — Nắng, Mưa & giọng nhập (\(manager.installedVoicePackIDs.count)/\(allPacks.count) đã cài)",
                isExpanded: $showCustomVoicePacks
            ) {
                Label(
                    "Nắng & Mưa là mô hình TTS độc lập — tải xong dùng ngay, không cần cài thêm lõi khác.",
                    systemImage: "checkmark.seal.fill"
                )
                .font(.caption2)
                .foregroundStyle(app.theme.successColor)
                .padding(.vertical, 2)

                ForEach(allPacks) { vp in
                    let installed = manager.installedVoicePackIDs.contains(vp.id)
                    let token = LocalAIModelCatalog.meineVoiceToken(for: vp.id)
                    let isSelected = manager.selectedCustomVoicePackID == vp.id
                        || manager.preferredLocalTTSVoice.caseInsensitiveCompare(token) == .orderedSame
                    let vpProg = manager.activeVoicePackDownloads[vp.id]
                    let isPlayingPreview = manager.activePreviewVoicePackID == vp.id

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(vp.displayName)
                                        .font(.subheadline.weight(installed ? .semibold : .regular))
                                    Text(LocalAIModelCatalog.displayVoiceCode(for: vp.id, extraPacks: manager.userImportedVoicePacks))
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(app.theme.chipUnselectedFill, in: Capsule())
                                    if isSelected {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.caption)
                                            .foregroundStyle(app.theme.filledAccentColor)
                                    }
                                }
                                Text(vp.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                if let err = manager.lastErrorByVoicePack[vp.id] {
                                    Text(err).font(.caption2).foregroundStyle(.red)
                                } else {
                                    Text(installed ? "Đã cài · Sẵn sàng làm giọng TTS · \(vp.formattedSize)" : "\(vp.formattedSize) · Tải rời khi cần")
                                        .font(.caption2)
                                        .foregroundStyle(installed ? app.theme.successColor : .secondary)
                                }
                            }
                            Spacer(minLength: 4)

                            if let vpProg {
                                ProgressView(value: vpProg)
                                    .frame(width: 52)
                                Button {
                                    manager.cancelVoicePackDownload(id: vp.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            } else if installed {
                                Button {
                                    manager.playVoicePackPreview(id: vp.id)
                                } label: {
                                    Image(systemName: isPlayingPreview ? "stop.circle.fill" : "play.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    HapticTap.selection()
                                    manager.selectedCustomVoicePackID = vp.id
                                    manager.preferredLocalTTSVoice = token
                                    app.activeTTSProviderID = AppModel.builtInLocalMeineVoicesProviderID
                                    app.novelAIVoiceOverride = token
                                    app.cinemaDefaults.subtitleDubbingAIVoiceOverride = token
                                    app.novelReaderDefaults.ttsUseGateway = true
                                    app.cinemaDefaults.subtitleDubbingUseAI = true
                                    app.persistSoon()
                                    app.showHUD("Đã bật Giọng Meine — \(vp.displayName) cho Truyện & Phim")
                                } label: {
                                    Text(isSelected ? "Đang dùng" : "Dùng ngay")
                                        .font(.caption2.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                Button(role: .destructive) {
                                    manager.removeVoicePack(id: vp.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            } else {
                                Button {
                                    HapticTap.light()
                                    manager.downloadVoicePack(vp)
                                } label: {
                                    Label("Tải", systemImage: "arrow.down.circle")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }

                Button {
                    HapticTap.light()
                    showImportVoicePicker = true
                } label: {
                    Label("Nhập mẫu giọng riêng (.wav, .m4a, .mp3)", systemImage: "square.and.arrow.down.on.square")
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.top, 4)
            }
        }
        .meineGlassListRow()
    }

    private var importVoicePackSheet: some View {
        let mgr = LocalAIModelManager.shared
        let hasDemucs = mgr.installedPackIDs.contains("htdemucs-ft-vocals-onnx")
        let hasGenderAI = mgr.installedPackIDs.contains("voice-gender-q8")
        return CompatNavigationStack {
            Form {
                Section("Thông tin mẫu giọng") {
                    TextField("Tên hiển thị (VD: Giọng đọc của tôi)", text: $importVoiceName)
                    CompatMultilineTextField("Nội dung câu mẫu (tùy chọn)", text: $importVoiceRefText)
                        .compatLineLimit(2...4)
                }
                Section("Xử lý AI cục bộ khi nhập") {
                    if hasDemucs {
                        Toggle("Tách nhạc nền giữ giọng sạch (HT-Demucs AI)", isOn: $importUseDemucsClean)
                    } else {
                        Text("Tải HT-Demucs ở trên để tự tách nhạc nền khi nhập.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if hasGenderAI {
                        Label("Tự phân loại giọng Nam / Nữ (Voice Gender AI)", systemImage: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(app.theme.successColor)
                    }
                }
                if let url = pendingImportAudioURL {
                    Section("Tệp đã chọn") {
                        Text(url.lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let importVoiceError {
                    Section {
                        Text(importVoiceError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Nhập giọng tùy chỉnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") {
                        showImportVoiceSheet = false
                        pendingImportAudioURL = nil
                    }
                    .disabled(isImportingCustomVoice)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isImportingCustomVoice ? "Đang xử lý…" : "Lưu") {
                        guard let url = pendingImportAudioURL else { return }
                        isImportingCustomVoice = true
                        importVoiceError = nil
                        Task {
                            defer { isImportingCustomVoice = false }
                            do {
                                let pack = try await LocalAIModelManager.shared.importCustomVoicePackWithAI(
                                    audioURL: url,
                                    displayName: importVoiceName,
                                    refText: importVoiceRefText,
                                    cleanVocalsWithDemucs: importUseDemucsClean && hasDemucs
                                )
                                showImportVoiceSheet = false
                                pendingImportAudioURL = nil
                                app.showHUD("Đã nhập giọng \(pack.displayName)")
                            } catch {
                                importVoiceError = error.localizedDescription
                            }
                        }
                    }
                    .disabled(pendingImportAudioURL == nil || isImportingCustomVoice)
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
    }

    private func promoteSampleEntryToMeineVoice(_ entry: ZIPEntry, title: String) {
        let zipURL = LocalAIModelManager.packDirectory(for: "vax-voice-samples").appendingPathComponent("audio.zip")
        guard let mp3Data = try? ZIPStreamArchive.readEntry(entry, from: zipURL), !mp3Data.isEmpty else {
            app.showHUD("Không đọc được mẫu âm thanh")
            return
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("vax-sample-\(UUID().uuidString).mp3")
        do {
            try mp3Data.write(to: tmp, options: .atomic)
            Task {
                defer { try? FileManager.default.removeItem(at: tmp) }
                do {
                    let pack = try await LocalAIModelManager.shared.importCustomVoicePackWithAI(
                        audioURL: tmp,
                        displayName: title,
                        cleanVocalsWithDemucs: false
                    )
                    app.showHUD("Đã thêm \"\(pack.displayName)\" vào Giọng Meine")
                } catch {
                    app.showHUD("Không thể nhập mẫu giọng: \(error.localizedDescription)")
                }
            }
        } catch {
            app.showHUD("Không thể tách mẫu âm thanh")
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
        let preferMeineClone = LocalAIModelCatalog.canonicalMeineVoicePackID(
            for: targetVoice,
            extraPacks: manager.userImportedVoicePacks
        ) != nil
        let preferKorva = !preferMeineClone
            && LocalAIModelCatalog.canonicalKorvaVoiceID(for: targetVoice) != nil
            && manager.installedPackIDs.contains("korva-tts-onnx")
        let preferVieNeu = !preferMeineClone && !preferKorva
            && LocalAIModelCatalog.canonicalVieNeuVoiceName(for: targetVoice) != nil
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
                    speed: 1.0,
                    preferKorva: preferKorva,
                    preferMeineClone: preferMeineClone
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
