import AudioToolbox
import AVFoundation
import CommonCrypto
import Foundation
import Observation
import Speech
import Synchronization
import UIKit

// MARK: - Live Audio-to-Subtitle Engine (Zero-Mic Stream Lookahead + Internal Tap + Cloud/Local AI + Speech VAD)

enum LiveSTTLanguage: String, CaseIterable, Identifiable, Sendable {
    case japanese = "ja-JP"
    case english = "en-US"
    case korean = "ko-KR"
    case chinese = "zh-CN"
    case vietnamese = "vi-VN"
    case french = "fr-FR"
    case spanish = "es-ES"
    case thai = "th-TH"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .japanese: return "Nhật"
        case .english: return "Anh"
        case .korean: return "Hàn"
        case .chinese: return "Trung"
        case .vietnamese: return "Việt"
        case .french: return "Pháp"
        case .spanish: return "Tây Ban Nha"
        case .thai: return "Thái"
        }
    }
}

enum LiveSTTMode: String, Sendable {
    case internalAudioTap
    case streamLookahead
    case whisperLocalFile

    var badge: String {
        switch self {
        case .internalAudioTap: return "Âm thanh nội bộ"
        case .streamLookahead: return "Tách luồng sớm AI"
        case .whisperLocalFile: return "Whisper AI"
        }
    }
}

enum LiveSTTRecognitionEngine: String, CaseIterable, Identifiable, Sendable {
    case autoBest
    case cloudAI
    case localAI
    case appleSpeech

    var id: String { rawValue }

    var title: String {
        switch self {
        case .autoBest: return "Tự động (AI)"
        case .cloudAI: return "AI Đám mây"
        case .localAI: return "AI Cục bộ"
        case .appleSpeech: return "Apple Speech"
        }
    }

    var symbol: String {
        switch self {
        case .autoBest: return "sparkles"
        case .cloudAI: return "cloud.fill"
        case .localAI: return "cpu.fill"
        case .appleSpeech: return "waveform"
        }
    }
}

enum LiveSTTTranslationEngine: String, CaseIterable, Identifiable, Sendable {
    case aiHybrid
    case ai
    case googleFast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiHybrid: return "AI + Nhanh"
        case .ai: return "AI Ngữ cảnh"
        case .googleFast: return "Google Nhanh"
        }
    }

    var symbol: String {
        switch self {
        case .aiHybrid: return "sparkles"
        case .ai: return "brain.head.profile"
        case .googleFast: return "bolt.fill"
        }
    }
}

struct LiveSTTTranslationContext: Sendable {
    var movieTitle: String = ""
    var aiConfig: AIGatewayConfig = .empty
    var storyContext: StoryAIContext? = nil

    var hasConfiguredAI: Bool {
        let base = aiConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = aiConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = aiConfig.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLocal = aiConfig.provider.isLocal
            || base.lowercased().contains("localhost")
            || base.lowercased().contains("127.0.0.1")
            || base.lowercased().contains(".local")
        return !base.isEmpty && !model.isEmpty && (!key.isEmpty || isLocal || aiConfig.provider == .antigravity)
    }
}

/// Lock-guarded recent 1.8s 16kHz mono speech snapshot shared with `SubtitleTTSDriver` for on-device `voice-gender-q8` speaker matching.
final class SharedRecentVoiceBuffer: @unchecked Sendable {
    static let shared = SharedRecentVoiceBuffer()
    private let lock = NSLock()
    private var samples: [Float] = []
    private var updatedAt: Date = .distantPast
    private let maxSamples = 28_800 // 1.8s @ 16kHz

    func record(slice: ArraySlice<Float>) {
        guard !slice.isEmpty else { return }
        lock.lock()
        samples.append(contentsOf: slice)
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }
        updatedAt = Date()
        lock.unlock()
    }

    func recentSnapshot(maxAgeSeconds: TimeInterval = 4.5) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        guard Date().timeIntervalSince(updatedAt) <= maxAgeSeconds, samples.count >= 6_400 else {
            return []
        }
        return samples
    }
}

// MARK: - Speech-Band Formant Energy Gate (300–3400 Hz)

enum SpeechBandEnergyAnalyzer {
    /// Computes human speech-band (`300–3400 Hz`) RMS on `16 kHz` mono PCM using a 2nd-order bandpass biquad
    /// centered at `1100 Hz` (`Q = 0.65`), rejecting low-frequency explosion rumble and high-frequency hiss.
    nonisolated static func speechBandRMS(samples16k: [Float]) -> Float {
        guard samples16k.count >= 320 else { return 0 }
        // RBJ bandpass (constant 0 dB peak gain) @ fs = 16000 Hz, f0 = 1100 Hz, Q = 0.65
        let w0 = 2.0 * Double.pi * 1100.0 / 16_000.0
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / (2.0 * 0.65)
        let a0 = 1.0 + alpha
        let b0 = Float(alpha / a0)
        let b2 = Float(-alpha / a0)
        let a1 = Float((-2.0 * cosW0) / a0)
        let a2 = Float((1.0 - alpha) / a0)

        var x1: Float = 0
        var x2: Float = 0
        var y1: Float = 0
        var y2: Float = 0
        var sumSq: Float = 0
        var peakWindowSq: Float = 0
        var winSq: Float = 0
        var winCount = 0
        let shortWin = 3_200 // 200ms active syllable energy check

        for x0 in samples16k {
            let s = x0.isFinite ? x0 : 0
            let y0 = b0 * s + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = s
            y2 = y1
            y1 = y0
            let sq = y0 * y0
            sumSq += sq
            winSq += sq
            winCount += 1
            if winCount >= shortWin {
                let meanSq = winSq / Float(winCount)
                if meanSq > peakWindowSq { peakWindowSq = meanSq }
                winSq = 0
                winCount = 0
            }
        }
        if winCount >= 800 {
            let meanSq = winSq / Float(winCount)
            if meanSq > peakWindowSq { peakWindowSq = meanSq }
        }
        let globalRMS = sqrt(sumSq / Float(samples16k.count))
        let syllableRMS = sqrt(peakWindowSq)
        return max(globalRMS, syllableRMS * 0.72)
    }

    nonisolated static func containsLikelySpeech(samples16k: [Float]) -> Bool {
        speechBandRMS(samples16k: samples16k) >= 0.0038
    }
}

// MARK: - Ahead-of-Playhead Stream Audio Extractor (HLS Post-Ad-Strip TS/fMP4/AAC + Local MP4)

actor StreamLookaheadAudioExtractor {
    private let session: URLSession
    private var aesKeyCache: [String: Data] = [:]
    private var initMapCache: [String: Data] = [:]
    private var cachedVariantTable: ResolvedHLSSegmentTable? = nil
    private var cachedVariantMasterKey: String = ""
    private var lastPlaylistRefreshAt: Date = .distantPast

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 25
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpMaximumConnectionsPerHost = 2
        cfg.networkServiceType = .responsiveData
        self.session = URLSession(configuration: cfg)
    }

    func reset() {
        cachedVariantTable = nil
        cachedVariantMasterKey = ""
        lastPlaylistRefreshAt = .distantPast
        if aesKeyCache.count > 16 { aesKeyCache.removeAll() }
        if initMapCache.count > 8 { initMapCache.removeAll() }
    }

    /// Resolves the active post-ad-strip HLS segment table for `streamURL`, preferring a dedicated audio-only
    /// or lowest-bandwidth variant from the Master Playlist so lookahead uses minimal bandwidth (<64-192 kbps).
    func resolveHLSTable(for streamURL: URL) async -> ResolvedHLSSegmentTable? {
        let masterKey = streamURL.absoluteString
        if let choice = MeineHLSResourceLoader.shared.preferredLookaheadChoice(forStreamURL: streamURL) {
            if let existing = MeineHLSResourceLoader.shared.segmentTable(forStreamURL: choice.url) {
                let needsLiveRefresh = !existing.isVOD && Date().timeIntervalSince(existing.updatedAt) >= 4.0
                if !needsLiveRefresh { return existing }
            }
            if let cached = cachedVariantTable, cachedVariantMasterKey == masterKey {
                let needsLiveRefresh = !cached.isVOD && Date().timeIntervalSince(lastPlaylistRefreshAt) >= 4.0
                if !needsLiveRefresh { return cached }
            }
            if let fetched = await fetchAndBuildTable(
                playlistURL: choice.url,
                inheritedFrom: streamURL,
                isAudioOnly: choice.isAudioOnly,
                isSingleHighBitrateMuxed: choice.isSingleHighBitrateMuxed
            ) {
                cachedVariantTable = fetched
                cachedVariantMasterKey = masterKey
                lastPlaylistRefreshAt = Date()
                MeineHLSResourceLoader.shared.recordSegmentTable(fetched, aliasKeys: [choice.url.absoluteString])
                return fetched
            }
        }

        if let direct = MeineHLSResourceLoader.shared.segmentTable(forStreamURL: streamURL) {
            let needsLiveRefresh = !direct.isVOD && Date().timeIntervalSince(direct.updatedAt) >= 4.0
            if !needsLiveRefresh { return direct }
        }

        let realURL = MeineHLSResourceLoader.decodeOriginalURL(from: streamURL) ?? streamURL
        guard let scheme = realURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return MeineHLSResourceLoader.shared.segmentTable(forStreamURL: streamURL)
        }
        return await fetchAndBuildTable(
            playlistURL: realURL,
            inheritedFrom: streamURL,
            isAudioOnly: false,
            isSingleHighBitrateMuxed: false
        )
    }

    private func fetchAndBuildTable(
        playlistURL: URL,
        inheritedFrom rootURL: URL,
        isAudioOnly: Bool,
        isSingleHighBitrateMuxed: Bool
    ) async -> ResolvedHLSSegmentTable? {
        let headers = mergedHeaders(for: playlistURL, fallbackURL: rootURL)
        guard let (data, resp) = try? await fetchBytes(url: playlistURL, headers: headers, byteRange: nil),
              let rawText = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        let effectiveBase = (resp as? HTTPURLResponse)?.url ?? playlistURL
        if HLSAdCleaner.isMasterPlaylist(rawText) {
            guard let choice = HLSPlaylistSegmentTableParser.pickLookaheadVariant(fromMaster: rawText, baseURL: effectiveBase) else {
                return nil
            }
            MeineHLSResourceLoader.shared.recordMasterLookaheadChoice(
                masterURL: rootURL,
                choice: choice,
                aliasKeys: [playlistURL.absoluteString, effectiveBase.absoluteString]
            )
            return await fetchAndBuildTable(
                playlistURL: choice.url,
                inheritedFrom: effectiveBase,
                isAudioOnly: choice.isAudioOnly,
                isSingleHighBitrateMuxed: choice.isSingleHighBitrateMuxed
            )
        }
        let cleaned = HLSAdCleaner.cleanMediaPlaylist(rawText, baseURL: effectiveBase)
        return HLSPlaylistSegmentTableParser.buildTable(
            cleanedPlaylist: cleaned.cleanedPlaylist,
            rawPreCleanPlaylist: rawText,
            playlistURL: effectiveBase,
            baseURL: effectiveBase,
            headers: headers,
            isAudioOnly: isAudioOnly,
            isSingleHighBitrateMuxed: isSingleHighBitrateMuxed
        )
    }

    /// Fetches, decrypts (`AES-128`), and decodes a single HLS segment into `16 kHz` mono `Float32` PCM.
    func extractHLSSegmentPCM16k(
        segment: ResolvedHLSSegment,
        tableHeaders: [String: String]
    ) async -> [Float]? {
        if let method = segment.keyMethod?.uppercased(), method != "NONE" && method != "AES-128" {
            // Unsupported DRM / SAMPLE-AES FairPlay
            return nil
        }
        let segHeaders = MeineHLSResourceLoader.segmentSafeHeaders(
            from: mergedHeaders(for: segment.url, explicit: tableHeaders),
            for: segment.url
        )
        let rangeTuple: (offset: Int64, length: Int64)? = {
            if let off = segment.byteRangeOffset, let len = segment.byteRangeLength, len > 0 {
                return (off, len)
            }
            return nil
        }()
        guard let (rawData, _) = try? await fetchBytes(url: segment.url, headers: segHeaders, byteRange: rangeTuple),
              !rawData.isEmpty else {
            return nil
        }

        let payloadData: Data
        if segment.keyMethod?.uppercased() == "AES-128", let keyURL = segment.keyURL {
            guard let keyBytes = await fetchAESKey(url: keyURL, tableHeaders: tableHeaders),
                  keyBytes.count == kCCKeySizeAES128 else {
                return nil
            }
            let iv = segment.explicitIV ?? Self.implicitHLSIV(for: segment.rawMediaSequence)
            guard let decrypted = Self.decryptAES128CBC(cipher: rawData, key: keyBytes, iv: iv),
                  !decrypted.isEmpty else {
                return nil
            }
            payloadData = decrypted
        } else {
            payloadData = rawData
        }

        // 1) Fragmented MP4 / CMAF (`.m4s` with `#EXT-X-MAP`)
        if let mapURL = segment.initMapURL {
            let mapRange: (offset: Int64, length: Int64)? = {
                if let off = segment.initMapByteRangeOffset, let len = segment.initMapByteRangeLength, len > 0 {
                    return (off, len)
                }
                return nil
            }()
            if let initData = await fetchInitMap(url: mapURL, byteRange: mapRange, tableHeaders: tableHeaders) {
                var combined = Data(capacity: initData.count + payloadData.count)
                combined.append(initData)
                combined.append(payloadData)
                if let fmp4Samples = await Self.decodeFMP4SegmentTo16kMono(combinedMP4Data: combined) {
                    return fmp4Samples
                }
            }
        }

        // 2) MPEG-TS (`188B` / `192B` packets, including PNG/JPG/HTML-disguised segments)
        let tsCandidate: Data
        if let tsOff = LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: payloadData) {
            tsCandidate = tsOff > 0 ? payloadData.subdata(in: tsOff..<payloadData.count) : payloadData
        } else if payloadData.first == 0x47 {
            tsCandidate = payloadData
        } else {
            tsCandidate = Data()
        }
        if !tsCandidate.isEmpty,
           let demuxed = Self.demuxMPEGTSAudioElementaryStream(tsData: tsCandidate),
           let pcm = Self.decodeElementaryAudioTo16kMono(data: demuxed.data, fileExtension: demuxed.fileExtension) {
            return pcm
        }

        // 3) Packed Audio HLS (`.aac` / `.mp3` / `.ac3` with optional leading `ID3` timestamp tag)
        let strippedPacked = Self.stripLeadingID3Tag(from: payloadData)
        let extHint = Self.inferPackedAudioExtension(data: strippedPacked, url: segment.url)
        if let pcm = Self.decodeElementaryAudioTo16kMono(data: strippedPacked, fileExtension: extHint) {
            return pcm
        }

        // 4) Standalone MP4 segment fallback (self-initializing `ftyp` + `moov`/`moof`)
        return await Self.decodeFMP4SegmentTo16kMono(combinedMP4Data: payloadData)
    }

    /// Slices `[startSeconds .. startSeconds + durationSeconds]` directly from a local media file at `16 kHz` mono.
    nonisolated static func extractLocalFileWindowPCM16k(
        fileURL: URL,
        startSeconds: Double,
        durationSeconds: Double
    ) async -> [Float]? {
        guard fileURL.isFileURL, durationSeconds > 0.1 else { return nil }
        let asset = AVURLAsset(url: fileURL)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else {
            return nil
        }
        let safeStart = max(0, startSeconds)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: safeStart, preferredTimescale: 600),
            duration: CMTime(seconds: durationSeconds, preferredTimescale: 600)
        )
        return readMonoFloatSamples(reader: reader, track: track, sampleRate: 16_000, maxSeconds: durationSeconds + 0.5)
    }

    // MARK: - Private Networking & Caching

    private func mergedHeaders(for url: URL, fallbackURL: URL? = nil, explicit: [String: String] = [:]) -> [String: String] {
        var out = CloudHTTPAuthRegistry.shared.headers(for: url)
        if out.isEmpty, let fallbackURL {
            out = CloudHTTPAuthRegistry.shared.headers(for: fallbackURL)
        }
        for (k, v) in explicit where !v.isEmpty {
            out[k] = v
        }
        return out
    }

    private func fetchBytes(
        url: URL,
        headers: [String: String],
        byteRange: (offset: Int64, length: Int64)?
    ) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        for (k, v) in headers where !v.isEmpty {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
        }
        if let byteRange, byteRange.length > 0 {
            let endInclusive = byteRange.offset + byteRange.length - 1
            req.setValue("bytes=\(byteRange.offset)-\(endInclusive)", forHTTPHeaderField: "Range")
        }
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw URLError(.badServerResponse)
        }
        return (data, resp)
    }

    private func fetchAESKey(url: URL, tableHeaders: [String: String]) async -> Data? {
        let realURL = MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
        let cacheKey = realURL.absoluteString
        if let hit = aesKeyCache[cacheKey] { return hit }
        let headers = mergedHeaders(for: realURL, explicit: tableHeaders)
        guard let (data, _) = try? await fetchBytes(url: realURL, headers: headers, byteRange: nil),
              data.count == kCCKeySizeAES128 else {
            return nil
        }
        aesKeyCache[cacheKey] = data
        return data
    }

    private func fetchInitMap(
        url: URL,
        byteRange: (offset: Int64, length: Int64)?,
        tableHeaders: [String: String]
    ) async -> Data? {
        let realURL = MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
        let rangeKey = byteRange.map { "@\($0.offset)+\($0.length)" } ?? ""
        let cacheKey = realURL.absoluteString + rangeKey
        if let hit = initMapCache[cacheKey] { return hit }
        let headers = MeineHLSResourceLoader.segmentSafeHeaders(
            from: mergedHeaders(for: realURL, explicit: tableHeaders),
            for: realURL
        )
        guard let (data, _) = try? await fetchBytes(url: realURL, headers: headers, byteRange: byteRange),
              !data.isEmpty else {
            return nil
        }
        initMapCache[cacheKey] = data
        return data
    }

    // MARK: - AES-128 CBC, MPEG-TS 188B Demuxer & CoreAudio / fMP4 Decoders

    nonisolated static func implicitHLSIV(for mediaSequence: UInt64) -> Data {
        var iv = Data(repeating: 0, count: 16)
        var be = mediaSequence.bigEndian
        withUnsafeBytes(of: &be) { src in
            iv.replaceSubrange(8..<16, with: src)
        }
        return iv
    }

    nonisolated static func decryptAES128CBC(cipher: Data, key: Data, iv: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128, !cipher.isEmpty else {
            return nil
        }
        let outCap = cipher.count + kCCBlockSizeAES128
        var out = Data(count: outCap)
        var moved: Int = 0
        let status = out.withUnsafeMutableBytes { outBuf in
            cipher.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    iv.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress, kCCKeySizeAES128,
                            ivBuf.baseAddress,
                            inBuf.baseAddress, cipher.count,
                            outBuf.baseAddress, outCap,
                            &moved
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess, moved > 0, moved <= out.count else { return nil }
        out.count = moved
        return out
    }

    /// Two-pass MPEG-TS (`188B` / `192B`) PAT -> PMT -> PES audio elementary stream demuxer.
    nonisolated static func demuxMPEGTSAudioElementaryStream(
        tsData: Data
    ) -> (data: Data, fileExtension: String)? {
        let count = tsData.count
        guard count >= 188 else { return nil }
        return tsData.withUnsafeBytes { rawBuf -> (Data, String)? in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }

            // Detect 188-byte TS vs 192-byte M2TS stride
            var stride = 188
            var startOffset = 0
            if count >= 576 && base[4] == 0x47 && base[196] == 0x47 && base[388] == 0x47 {
                stride = 192
                startOffset = 4
            } else {
                var sync = -1
                let scanLimit = min(count - 376, 752)
                if scanLimit >= 0 {
                    for i in 0...scanLimit where base[i] == 0x47 && base[i + 188] == 0x47 {
                        sync = i
                        break
                    }
                }
                guard sync >= 0 else { return nil }
                startOffset = sync
            }

            // Pass 1: Locate PAT (PID 0x0000) -> PMT PID -> first audio elementary PID + codec extension
            var pmtPID: UInt16? = nil
            var audioPID: UInt16? = nil
            var audioExt: String = "aac"
            var pmtAccum: [UInt8] = []
            var pmtExpectedLen: Int = 0

            func parsePMTSection(_ sec: [UInt8]) {
                guard sec.count >= 12, sec[0] == 0x02 else { return }
                let sectionLen = (Int(sec[1] & 0x0F) << 8) | Int(sec[2])
                let progInfoLen = (Int(sec[10] & 0x0F) << 8) | Int(sec[11])
                let endPos = min(sec.count, 3 + sectionLen - 4)
                var pos = 12 + progInfoLen
                while pos + 5 <= endPos {
                    let st = sec[pos]
                    let pid = (UInt16(sec[pos + 1] & 0x1F) << 8) | UInt16(sec[pos + 2])
                    let esInfoLen = (Int(sec[pos + 3] & 0x0F) << 8) | Int(sec[pos + 4])
                    switch st {
                    case 0x0F: // ADTS AAC
                        audioPID = pid
                        audioExt = "aac"
                        return
                    case 0x03, 0x04: // MPEG-1 / MPEG-2 Audio (MP3)
                        audioPID = pid
                        audioExt = "mp3"
                        return
                    case 0x81, 0x06: // AC-3 / Private PES audio
                        if audioPID == nil {
                            audioPID = pid
                            audioExt = "ac3"
                        }
                    default:
                        break
                    }
                    pos += 5 + esInfoLen
                }
            }

            var pktStart = startOffset
            while pktStart + 188 <= count && audioPID == nil {
                let pkt = base.advanced(by: pktStart)
                if pkt[0] != 0x47 {
                    pktStart += 1
                    continue
                }
                let b1 = pkt[1]
                let b2 = pkt[2]
                let b3 = pkt[3]
                if (b1 & 0x80) == 0 {
                    let pusi = (b1 & 0x40) != 0
                    let pid = (UInt16(b1 & 0x1F) << 8) | UInt16(b2)
                    let afc = (b3 >> 4) & 0x03
                    if (afc & 0x01) != 0 {
                        var payOff = 4
                        if (afc & 0x02) != 0 && payOff < 188 {
                            payOff += 1 + Int(pkt[payOff])
                        }
                        if payOff < 188 {
                            if pid == 0x0000 && pmtPID == nil {
                                var secOff = payOff
                                if pusi {
                                    secOff += 1 + Int(pkt[secOff])
                                }
                                if secOff + 8 <= 188 && pkt[secOff] == 0x00 {
                                    let secLen = (Int(pkt[secOff + 1] & 0x0F) << 8) | Int(pkt[secOff + 2])
                                    let entriesEnd = min(188, secOff + 3 + secLen - 4)
                                    var pos = secOff + 8
                                    while pos + 4 <= entriesEnd {
                                        let progNum = (UInt16(pkt[pos]) << 8) | UInt16(pkt[pos + 1])
                                        let entryPID = (UInt16(pkt[pos + 2] & 0x1F) << 8) | UInt16(pkt[pos + 3])
                                        if progNum != 0 {
                                            pmtPID = entryPID
                                            break
                                        }
                                        pos += 4
                                    }
                                }
                            } else if let targetPMT = pmtPID, pid == targetPMT {
                                if pusi {
                                    let secOff = payOff + 1 + Int(pkt[payOff])
                                    if secOff + 3 <= 188 && pkt[secOff] == 0x02 {
                                        let secLen = (Int(pkt[secOff + 1] & 0x0F) << 8) | Int(pkt[secOff + 2])
                                        pmtExpectedLen = 3 + secLen
                                        pmtAccum = Array(UnsafeBufferPointer(start: pkt.advanced(by: secOff), count: 188 - secOff))
                                    }
                                } else if !pmtAccum.isEmpty {
                                    pmtAccum.append(contentsOf: UnsafeBufferPointer(start: pkt.advanced(by: payOff), count: 188 - payOff))
                                }
                                if pmtExpectedLen > 0 && pmtAccum.count >= pmtExpectedLen {
                                    parsePMTSection(pmtAccum)
                                    pmtAccum.removeAll()
                                }
                            }
                        }
                    }
                }
                pktStart += stride
            }

            // Fallback: if segment omitted PAT/PMT, scan for audio PES stream_id (0xC0..0xDF) + ADTS syncword (0xFF 0xF0)
            if audioPID == nil {
                var scan = startOffset
                while scan + 188 <= count {
                    let pkt = base.advanced(by: scan)
                    if pkt[0] == 0x47 && (pkt[1] & 0x80) == 0 && (pkt[1] & 0x40) != 0 {
                        let pid = (UInt16(pkt[1] & 0x1F) << 8) | UInt16(pkt[2])
                        let afc = (pkt[3] >> 4) & 0x03
                        if pid > 0x001F && pid != 0x1FFF && (afc & 0x01) != 0 {
                            var payOff = 4
                            if (afc & 0x02) != 0 && payOff < 188 {
                                payOff += 1 + Int(pkt[payOff])
                            }
                            if payOff + 14 <= 188
                                && pkt[payOff] == 0x00 && pkt[payOff + 1] == 0x00 && pkt[payOff + 2] == 0x01
                                && pkt[payOff + 3] >= 0xC0 && pkt[payOff + 3] <= 0xDF {
                                let hdrLen = Int(pkt[payOff + 8])
                                let esOff = payOff + 9 + hdrLen
                                if esOff + 2 <= 188 {
                                    audioPID = pid
                                    audioExt = (pkt[esOff] == 0xFF && (pkt[esOff + 1] & 0xF0) == 0xF0) ? "aac" : "mp3"
                                    break
                                }
                            }
                        }
                    }
                    scan += stride
                }
            }

            guard let targetAudioPID = audioPID else { return nil }

            // Pass 2: Reassemble PES packets for `targetAudioPID` and strip 9+N byte PES headers
            var elementary = Data()
            elementary.reserveCapacity(count / 6)
            var currentPES: [UInt8] = []
            currentPES.reserveCapacity(8192)

            func flushCurrentPES() {
                guard !currentPES.isEmpty else { return }
                defer { currentPES.removeAll(keepingCapacity: true) }
                if currentPES.count >= 9
                    && currentPES[0] == 0x00
                    && currentPES[1] == 0x00
                    && currentPES[2] == 0x01 {
                    let sid = currentPES[3]
                    if sid == 0xBD || (sid >= 0xC0 && sid <= 0xDF) {
                        let hdrDataLen = Int(currentPES[8])
                        let esStart = 9 + hdrDataLen
                        if esStart < currentPES.count {
                            currentPES.withUnsafeBufferPointer { buf in
                                if let p = buf.baseAddress {
                                    elementary.append(p.advanced(by: esStart), count: currentPES.count - esStart)
                                }
                            }
                        }
                        return
                    }
                }
                currentPES.withUnsafeBufferPointer { buf in
                    if let p = buf.baseAddress {
                        elementary.append(p, count: currentPES.count)
                    }
                }
            }

            pktStart = startOffset
            while pktStart + 188 <= count {
                let pkt = base.advanced(by: pktStart)
                if pkt[0] != 0x47 {
                    pktStart += 1
                    continue
                }
                let b1 = pkt[1]
                let b2 = pkt[2]
                let b3 = pkt[3]
                if (b1 & 0x80) == 0 {
                    let pid = (UInt16(b1 & 0x1F) << 8) | UInt16(b2)
                    if pid == targetAudioPID {
                        let pusi = (b1 & 0x40) != 0
                        let afc = (b3 >> 4) & 0x03
                        if (afc & 0x01) != 0 {
                            var payOff = 4
                            if (afc & 0x02) != 0 && payOff < 188 {
                                payOff += 1 + Int(pkt[payOff])
                            }
                            if payOff < 188 {
                                if pusi {
                                    flushCurrentPES()
                                }
                                currentPES.append(contentsOf: UnsafeBufferPointer(start: pkt.advanced(by: payOff), count: 188 - payOff))
                            }
                        }
                    }
                }
                pktStart += stride
            }
            flushCurrentPES()
            guard elementary.count >= 64 else { return nil }
            return (elementary, audioExt)
        }
    }

    nonisolated static func stripLeadingID3Tag(from data: Data) -> Data {
        var cur = data
        while cur.count >= 10 {
            let isID3 = cur.withUnsafeBytes { raw -> Int? in
                guard let p = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
                guard p[0] == 0x49 && p[1] == 0x44 && p[2] == 0x33 else { return nil }
                let flags = p[5]
                let footer = (flags & 0x10) != 0 ? 10 : 0
                let sz = (Int(p[6] & 0x7F) << 21)
                    | (Int(p[7] & 0x7F) << 14)
                    | (Int(p[8] & 0x7F) << 7)
                    | Int(p[9] & 0x7F)
                let total = 10 + sz + footer
                return total < cur.count ? total : nil
            }
            if let skip = isID3, skip > 0 {
                cur = cur.subdata(in: skip..<cur.count)
            } else {
                break
            }
        }
        return cur
    }

    nonisolated static func inferPackedAudioExtension(data: Data, url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "mp3" || ext == "ac3" || ext == "ec3" || ext == "aac" || ext == "m4a" {
            return ext == "ec3" ? "ac3" : ext
        }
        if data.count >= 2 {
            let b0 = data[data.startIndex]
            let b1 = data[data.index(after: data.startIndex)]
            if b0 == 0x0B && b1 == 0x77 { return "ac3" }
            if b0 == 0xFF && (b1 & 0xF6) == 0xF0 { return "aac" }
            if b0 == 0xFF && (b1 & 0xE0) == 0xE0 { return "mp3" }
        }
        return "aac"
    }

    /// Decodes elementary ADTS `.aac`, `.mp3`, or `.ac3` bytes into `16 kHz` mono `Float32` via CoreAudio `ExtAudioFile`.
    nonisolated static func decodeElementaryAudioTo16kMono(
        data: Data,
        fileExtension: String
    ) -> [Float]? {
        guard data.count >= 64 else { return nil }
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-stt-es-\(UUID().uuidString).\(fileExtension)")
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        do {
            try data.write(to: tmpURL, options: .atomic)
        } catch {
            return nil
        }

        var extRef: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(tmpURL as CFURL, &extRef) == noErr,
              let extFile = extRef else {
            return nil
        }
        defer { ExtAudioFileDispose(extFile) }

        var clientFormat = AudioStreamBasicDescription(
            mSampleRate: 16_000,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        let propStatus = ExtAudioFileSetProperty(
            extFile,
            kExtAudioFileProperty_ClientDataFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
            &clientFormat
        )
        guard propStatus == noErr else { return nil }

        var samples: [Float] = []
        samples.reserveCapacity(16_000 * 6)
        let chunkFrames: UInt32 = 4096
        var chunk = [Float](repeating: 0, count: Int(chunkFrames))
        let maxSamples = 16_000 * 30

        while samples.count < maxSamples {
            var framesToRead = chunkFrames
            let readStatus: OSStatus = chunk.withUnsafeMutableBytes { rawBuf in
                let audioBuf = AudioBuffer(
                    mNumberChannels: 1,
                    mDataByteSize: framesToRead * 4,
                    mData: rawBuf.baseAddress
                )
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: audioBuf)
                return ExtAudioFileRead(extFile, &framesToRead, &list)
            }
            if readStatus != noErr || framesToRead == 0 {
                break
            }
            samples.append(contentsOf: chunk[0..<Int(framesToRead)])
        }
        return samples.isEmpty ? nil : samples
    }

    /// Decodes an fMP4 (`init.mp4 + segment.m4s`) buffer to `16 kHz` mono `Float32`.
    /// CRITICAL: Leave `reader.timeRange` open because fMP4 `tfdt` base media decode time starts at `T > 0`!
    nonisolated static func decodeFMP4SegmentTo16kMono(combinedMP4Data: Data) async -> [Float]? {
        guard combinedMP4Data.count >= 128 else { return nil }
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-stt-fmp4-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        do {
            try combinedMP4Data.write(to: tmpURL, options: .atomic)
        } catch {
            return nil
        }
        let asset = AVURLAsset(url: tmpURL)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else {
            return nil
        }
        return readMonoFloatSamples(reader: reader, track: track, sampleRate: 16_000, maxSeconds: 30.0)
    }

    nonisolated fileprivate static func readMonoFloatSamples(
        reader: AVAssetReader,
        track: AVAssetTrack,
        sampleRate: Double,
        maxSeconds: Double
    ) -> [Float]? {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        let maxCount = max(1, Int(sampleRate * maxSeconds))
        var samples: [Float] = []
        samples.reserveCapacity(min(maxCount, Int(sampleRate * 12)))

        while let sb = output.copyNextSampleBuffer() {
            if let block = CMSampleBufferGetDataBuffer(sb) {
                var length = 0
                var dataPtr: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(
                    block,
                    atOffset: 0,
                    lengthAtOffsetOut: nil,
                    totalLengthOut: &length,
                    dataPointerOut: &dataPtr
                )
                if let dataPtr, length >= 4 {
                    let floatCount = length / MemoryLayout<Float>.size
                    dataPtr.withMemoryRebound(to: Float.self, capacity: floatCount) { fPtr in
                        let remain = maxCount - samples.count
                        if remain > 0 {
                            let take = min(remain, floatCount)
                            samples.append(contentsOf: UnsafeBufferPointer(start: fPtr, count: take))
                        }
                    }
                }
            }
            CMSampleBufferInvalidate(sb)
            if samples.count >= maxCount { break }
        }
        reader.cancelReading()
        return samples.isEmpty ? nil : samples
    }
}

// MARK: - Off-RT Serial Audio Pump for Internal MTAudioProcessingTap (Remote MP4 / Cloud Direct Streams)

private final class SpeechRequestFeeder: @unchecked Sendable {
    private let lock = NSLock()
    private let drainQueue = DispatchQueue(label: "meine.live-stt.drain", qos: .userInitiated)
    private var drainTimer: DispatchSourceTimer?
    private weak var boundRing: SpeechAudioRingBuffer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var utteranceWindowCallback: (@Sendable ([Float], Double) -> Void)?
    private var utteranceBuffer: [Float] = []
    private var utteranceSilenceMs: Double = 0
    private var utteranceAccumSeconds: Double = 0

    private let targetSampleRate: Double = 16_000
    private let targetFormat: AVAudioFormat? = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )
    private var rawScratch: [Float] = [Float](repeating: 0, count: 8192)
    private var downsampledScratch: [Float] = [Float](repeating: 0, count: 4096)
    private var vadHangoverRemainingMs: Double = 0
    private let isPlaybackActiveFlag = Atomic<Bool>(true)
    private let lastVoiceTimestampNs = Atomic<UInt64>(0)
    private let isDrainingActive = Atomic<Bool>(false)

    func setRequest(_ req: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        request = req
        lock.unlock()
    }

    func setUtteranceCallback(_ cb: (@Sendable ([Float], Double) -> Void)?) {
        lock.lock()
        utteranceWindowCallback = cb
        utteranceBuffer.removeAll(keepingCapacity: true)
        utteranceSilenceMs = 0
        utteranceAccumSeconds = 0
        lock.unlock()
    }

    func setPlaybackActive(_ active: Bool) {
        isPlaybackActiveFlag.store(active, ordering: .relaxed)
    }

    var msSinceLastVoice: Double {
        let last = lastVoiceTimestampNs.load(ordering: .relaxed)
        guard last > 0 else { return 0 }
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= last else { return 0 }
        return Double(now - last) / 1_000_000.0
    }

    func startDraining(ring: SpeechAudioRingBuffer) {
        stopDraining()
        lock.lock()
        boundRing = ring
        utteranceBuffer.removeAll(keepingCapacity: true)
        utteranceSilenceMs = 0
        utteranceAccumSeconds = 0
        lock.unlock()
        isDrainingActive.store(true, ordering: .relaxed)
        vadHangoverRemainingMs = 1_200
        lastVoiceTimestampNs.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed)

        let timer = DispatchSource.makeTimerSource(queue: drainQueue)
        timer.schedule(deadline: .now() + .milliseconds(40), repeating: .milliseconds(40), leeway: .milliseconds(8))
        timer.setEventHandler { [weak self] in
            self?.drainOnce()
        }
        lock.lock()
        drainTimer = timer
        lock.unlock()
        timer.resume()
    }

    func stopDraining() {
        isDrainingActive.store(false, ordering: .relaxed)
        lock.lock()
        let oldTimer = drainTimer
        drainTimer = nil
        boundRing = nil
        utteranceWindowCallback = nil
        utteranceBuffer.removeAll(keepingCapacity: false)
        lock.unlock()
        oldTimer?.cancel()
    }

    private func feedUtteranceChunkerIfActive(samples: ArraySlice<Float>, rms: Float, chunkMs: Double) {
        lock.lock()
        let cb = utteranceWindowCallback
        lock.unlock()
        guard let cb else { return }

        var readyWindow: ([Float], Double)? = nil
        lock.lock()
        if rms > 0.0042 {
            utteranceBuffer.append(contentsOf: samples)
            utteranceSilenceMs = 0
            utteranceAccumSeconds = Double(utteranceBuffer.count) / targetSampleRate
            if utteranceBuffer.count >= 54_400 { // 3.4s max utterance chunk for low-latency Cloud/Local AI
                let dur = Double(utteranceBuffer.count) / targetSampleRate
                readyWindow = (utteranceBuffer, dur)
                utteranceBuffer = Array(utteranceBuffer.suffix(2_400))
                utteranceAccumSeconds = Double(utteranceBuffer.count) / targetSampleRate
            }
        } else if !utteranceBuffer.isEmpty {
            utteranceBuffer.append(contentsOf: samples)
            utteranceSilenceMs += chunkMs
            if utteranceSilenceMs >= 320 && utteranceBuffer.count >= 12_800 {
                let dur = Double(utteranceBuffer.count) / targetSampleRate
                readyWindow = (utteranceBuffer, dur)
                utteranceBuffer.removeAll(keepingCapacity: true)
                utteranceSilenceMs = 0
                utteranceAccumSeconds = 0
            } else if utteranceSilenceMs >= 900 {
                utteranceBuffer.removeAll(keepingCapacity: true)
                utteranceSilenceMs = 0
                utteranceAccumSeconds = 0
            }
        }
        lock.unlock()
        if let (win, dur) = readyWindow {
            cb(win, dur)
        }
    }

    private func drainOnce() {
        guard isDrainingActive.load(ordering: .relaxed) else { return }
        lock.lock()
        let ring = boundRing
        lock.unlock()
        guard let ring else { return }
        let (count, sr) = ring.read(into: &rawScratch, maxCount: 8192)
        guard count > 0, sr >= 8_000 else { return }
        guard isPlaybackActiveFlag.load(ordering: .relaxed) else { return }

        let outCount: Int
        if abs(sr - targetSampleRate) < 100 {
            outCount = min(count, downsampledScratch.count)
            for i in 0..<outCount {
                downsampledScratch[i] = rawScratch[i]
            }
        } else {
            let ratio = sr / targetSampleRate
            let projected = max(1, Int(Double(count) / ratio))
            outCount = min(projected, downsampledScratch.count)
            let maxIdx = count - 1
            for i in 0..<outCount {
                let srcPos = Double(i) * ratio
                let idx0 = min(maxIdx, Int(srcPos))
                let idx1 = min(maxIdx, idx0 + 1)
                let frac = Float(srcPos - Double(idx0))
                downsampledScratch[i] = rawScratch[idx0] * (1.0 - frac) + rawScratch[idx1] * frac
            }
        }
        guard outCount > 0 else { return }

        var sumSq: Float = 0
        for i in 0..<outCount {
            let s = downsampledScratch[i]
            sumSq += s * s
        }
        let rms = sqrt(sumSq / Float(outCount))
        let chunkMs = (Double(outCount) / targetSampleRate) * 1000.0
        let slice = downsampledScratch[0..<outCount]
        if rms > 0.0042 {
            SharedRecentVoiceBuffer.shared.record(slice: slice)
        }
        feedUtteranceChunkerIfActive(samples: slice, rms: rms, chunkMs: chunkMs)

        if rms > 0.0042 {
            vadHangoverRemainingMs = 1_200
            lastVoiceTimestampNs.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed)
        } else if vadHangoverRemainingMs > 0 {
            vadHangoverRemainingMs = max(0, vadHangoverRemainingMs - chunkMs)
        } else {
            return
        }

        lock.lock()
        let activeReq = request
        lock.unlock()
        guard let activeReq, let fmt = targetFormat,
              let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(outCount)) else {
            return
        }
        pcm.frameLength = AVAudioFrameCount(outCount)
        if let ch = pcm.floatChannelData?[0] {
            downsampledScratch.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    ch.update(from: base, count: outCount)
                }
            }
        }
        activeReq.append(pcm)
    }
}

// MARK: - MainActor Observable LiveAudioSubtitleEngine (100% Zero-Mic, PiP-Safe)

@MainActor
@Observable
final class LiveAudioSubtitleEngine {
    var isRunning = false
    var isExtractingWhisper = false
    var mode: LiveSTTMode = .internalAudioTap
    var language: LiveSTTLanguage = .japanese
    var recognitionEngine: LiveSTTRecognitionEngine = .autoBest
    var autoTranslateToVietnamese = false
    var translationEngine: LiveSTTTranslationEngine = .aiHybrid
    var isUsingAIForCurrentCaption = false
    var statusMessage: String? = nil
    var liveText: String = ""
    var translatedLiveText: String = ""
    var generatedCues: [SubtitleCue] = []

    var displayCaption: (primary: String, secondary: String?)? {
        let orig = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty else { return nil }
        if autoTranslateToVietnamese && language != .vietnamese {
            let vi = translatedLiveText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !vi.isEmpty {
                return (primary: vi, secondary: orig)
            }
        }
        return (primary: orig, secondary: nil)
    }

    @ObservationIgnored private let feeder = SpeechRequestFeeder()
    @ObservationIgnored private let lookaheadExtractor = StreamLookaheadAudioExtractor()
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var activeRequest: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var activeTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var rotationTask: Task<Void, Never>?
    @ObservationIgnored private var watchdogTask: Task<Void, Never>?
    @ObservationIgnored private var lookaheadTask: Task<Void, Never>?
    @ObservationIgnored private var playheadSyncTask: Task<Void, Never>?
    @ObservationIgnored private var captionTTLTask: Task<Void, Never>?
    @ObservationIgnored private var fastTranslateTask: Task<Void, Never>?
    @ObservationIgnored private var aiTranslateTask: Task<Void, Never>?
    @ObservationIgnored private var processedLookaheadKeys: Set<String> = []
    @ObservationIgnored private var lookaheadOriginalsByCueStart: [Int: String] = [:]
    @ObservationIgnored private var lastTranslatedSource: String = ""
    @ObservationIgnored private var sessionToken: UInt64 = 0
    @ObservationIgnored private var windowToken: UInt64 = 0
    @ObservationIgnored private var windowStartedAt: Date = .distantPast
    @ObservationIgnored private var consecutiveErrorCount: Int = 0
    @ObservationIgnored private var translationSeqID: UInt64 = 0
    @ObservationIgnored private var lastAppliedAISeqID: UInt64 = 0
    @ObservationIgnored private var recentTranslationHistory: [(source: String, translated: String)] = []
    @ObservationIgnored private var timeProvider: (@MainActor () -> Double)?
    @ObservationIgnored private var playingProvider: (@MainActor () -> Bool)?
    @ObservationIgnored private var bufferingProvider: (@MainActor () -> Bool)?
    @ObservationIgnored private var rateProvider: (@MainActor () -> Double)?
    @ObservationIgnored private var bufferedEndProvider: (@MainActor () -> Double)?
    @ObservationIgnored private var translationContextProvider: (@MainActor () -> LiveSTTTranslationContext)?
    @ObservationIgnored var allowMicrophoneFallback: Bool = false
    @ObservationIgnored var sessionOwner: AudioSessionOwner = .cinema
    @ObservationIgnored private weak var boundDSP: CinemaAudioDSPProcessor?
    @ObservationIgnored private var notificationObservers: [NSObjectProtocol] = []

    init() {}

    func setPlaybackActive(_ playing: Bool) {
        feeder.setPlaybackActive(playing)
    }

    func setTranslationContextProvider(_ provider: (@MainActor () -> LiveSTTTranslationContext)?) {
        translationContextProvider = provider
    }

    func resetForNewMedia(dsp: CinemaAudioDSPProcessor?) {
        stop(dsp: dsp)
        generatedCues = []
        recentTranslationHistory = []
        processedLookaheadKeys.removeAll()
        lookaheadOriginalsByCueStart.removeAll()
        statusMessage = nil
        Task { await lookaheadExtractor.reset() }
    }

    // MARK: - Pure Testable Helpers

    nonisolated static func resolveEffectiveTranslationEngine(
        preferred: LiveSTTTranslationEngine,
        hasConfiguredAI: Bool
    ) -> LiveSTTTranslationEngine {
        switch preferred {
        case .googleFast:
            return .googleFast
        case .ai:
            return hasConfiguredAI ? .ai : .googleFast
        case .aiHybrid:
            return hasConfiguredAI ? .aiHybrid : .googleFast
        }
    }

    nonisolated static func resolveEffectiveRecognitionEngine(
        preferred: LiveSTTRecognitionEngine,
        hasConfiguredAI: Bool,
        hasLocalSenseVoice: Bool
    ) -> LiveSTTRecognitionEngine {
        switch preferred {
        case .autoBest:
            if hasConfiguredAI { return .cloudAI }
            if hasLocalSenseVoice { return .localAI }
            return .appleSpeech
        case .cloudAI:
            if hasConfiguredAI { return .cloudAI }
            return hasLocalSenseVoice ? .localAI : .appleSpeech
        case .localAI:
            if hasLocalSenseVoice { return .localAI }
            return hasConfiguredAI ? .cloudAI : .appleSpeech
        case .appleSpeech:
            return .appleSpeech
        }
    }

    nonisolated static func backoffDelaySeconds(consecutiveErrors: Int) -> Double {
        switch consecutiveErrors {
        case ...1: return 0.4
        case 2: return 1.2
        default: return 3.0
        }
    }

    nonisolated static func buildWAVData(monoSamples: [Float], sampleRate: Int = 16_000) -> Data {
        let safeRate = max(8_000, sampleRate)
        let pcmByteCount = monoSamples.count * 2
        let totalSize = 44 + pcmByteCount
        var wav = Data(count: totalSize)
        wav.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            func writeASCII(_ s: StaticString, at offset: Int) {
                s.withUTF8Buffer { bytes in
                    base.advanced(by: offset).copyMemory(from: bytes.baseAddress!, byteCount: bytes.count)
                }
            }
            func writeLE32(_ value: UInt32, at offset: Int) {
                var le = value.littleEndian
                withUnsafeBytes(of: &le) { src in
                    base.advanced(by: offset).copyMemory(from: src.baseAddress!, byteCount: 4)
                }
            }
            func writeLE16(_ value: UInt16, at offset: Int) {
                var le = value.littleEndian
                withUnsafeBytes(of: &le) { src in
                    base.advanced(by: offset).copyMemory(from: src.baseAddress!, byteCount: 2)
                }
            }

            writeASCII("RIFF", at: 0)
            writeLE32(UInt32(36 + pcmByteCount), at: 4)
            writeASCII("WAVE", at: 8)
            writeASCII("fmt ", at: 12)
            writeLE32(16, at: 16)
            writeLE16(1, at: 20)
            writeLE16(1, at: 22)
            writeLE32(UInt32(safeRate), at: 24)
            writeLE32(UInt32(safeRate * 2), at: 28)
            writeLE16(2, at: 32)
            writeLE16(16, at: 34)
            writeASCII("data", at: 36)
            writeLE32(UInt32(pcmByteCount), at: 40)

            let pcmPtr = base.advanced(by: 44).assumingMemoryBound(to: Int16.self)
            for i in 0..<monoSamples.count {
                let s = monoSamples[i]
                let clamped = max(-1.0, min(1.0, s.isFinite ? s : 0))
                pcmPtr[i] = Int16((clamped * Float(Int16.max)).rounded()).littleEndian
            }
        }
        return wav
    }

    static func mergeLiveCue(
        existing: [SubtitleCue],
        text: String,
        at time: Double,
        minDuration: Double = 2.6
    ) -> [SubtitleCue] {
        let clean = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return existing }

        var out = existing
        let safeTime = max(0, time)
        let dur = max(0.8, minDuration)

        if let lastIdx = out.indices.last, out[lastIdx].start <= safeTime {
            if out[lastIdx].text == clean && abs(safeTime - out[lastIdx].start) < dur {
                out[lastIdx].end = max(out[lastIdx].end, safeTime + dur)
                return out
            }
            if out[lastIdx].end > safeTime && safeTime > out[lastIdx].start {
                out[lastIdx].end = max(out[lastIdx].start + 0.35, safeTime)
            }
            let nextID = (out.last?.id ?? 0) + 1
            out.append(SubtitleCue(id: nextID, start: safeTime, end: safeTime + dur, text: clean))
            return out
        }

        // Out-of-order / seek lookahead insertion: maintain sorted `start` invariant for O(log N) lookup
        let end = safeTime + dur
        var low = 0
        var high = out.count
        while low < high {
            let mid = (low + high) >> 1
            if out[mid].start < safeTime {
                low = mid + 1
            } else {
                high = mid
            }
        }
        if low > 0 && out[low - 1].text == clean && abs(safeTime - out[low - 1].start) < dur {
            out[low - 1].end = max(out[low - 1].end, end)
            return out
        }
        if low < out.count && out[low].text == clean && abs(out[low].start - safeTime) < 0.8 {
            out[low].end = max(out[low].end, end)
            return out
        }
        if low > 0 && out[low - 1].end > safeTime {
            out[low - 1].end = max(out[low - 1].start + 0.35, safeTime)
        }
        let clampedEnd = (low < out.count && out[low].start > safeTime) ? min(end, out[low].start) : end
        out.insert(SubtitleCue(id: out.count + 1, start: safeTime, end: max(safeTime + 0.45, clampedEnd), text: clean), at: low)
        for idx in out.indices {
            out[idx] = SubtitleCue(id: idx + 1, start: out[idx].start, end: out[idx].end, text: out[idx].text)
        }
        return out
    }

    /// O(log N) binary search for the active cue at `currentTime`.
    nonisolated static func findActiveCue(in sortedCues: [SubtitleCue], at currentTime: Double) -> SubtitleCue? {
        guard !sortedCues.isEmpty else { return nil }
        var low = 0
        var high = sortedCues.count - 1
        var candidateIdx = -1
        while low <= high {
            let mid = (low + high) >> 1
            if sortedCues[mid].start <= currentTime + 0.08 {
                candidateIdx = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard candidateIdx >= 0 else { return nil }
        let cue = sortedCues[candidateIdx]
        if currentTime <= cue.end + 0.22 {
            return cue
        }
        return nil
    }

    nonisolated static func formatSRT(cues: [SubtitleCue]) -> String {
        func stamp(_ seconds: Double) -> String {
            let safe = max(0, seconds)
            let totalMs = Int((safe * 1000.0).rounded())
            let hrs = totalMs / 3_600_000
            let mins = (totalMs % 3_600_000) / 60_000
            let secs = (totalMs % 60_000) / 1000
            let ms = totalMs % 1000
            return String(format: "%02d:%02d:%02d,%03d", hrs, mins, secs, ms)
        }
        return cues.enumerated().map { idx, cue in
            "\(idx + 1)\n\(stamp(cue.start)) --> \(stamp(cue.end))\n\(cue.text)"
        }.joined(separator: "\n\n")
    }

    func exportGeneratedSRT() -> String {
        Self.formatSRT(cues: generatedCues)
    }

    private var canUseSenseVoiceForCurrentLanguage: Bool {
        guard LocalAIModelManager.shared.installedPackIDs.contains("sensevoice-stt-int8") else {
            return false
        }
        switch language {
        case .japanese, .english, .korean, .chinese:
            return true
        default:
            return false
        }
    }

    // MARK: - Unified Zero-Mic Entrypoint (HLS Lookahead + Local MP4 Lookahead + Direct MP4 Internal Tap)

    func startLiveSubtitles(
        streamURL: URL?,
        isUsingVLC: Bool = false,
        dsp: CinemaAudioDSPProcessor?,
        isPlaying: (@MainActor () -> Bool)? = nil,
        isBuffering: (@MainActor () -> Bool)? = nil,
        playbackRate: (@MainActor () -> Double)? = nil,
        bufferedEnd: (@MainActor () -> Double)? = nil,
        getCurrentTime: @escaping @MainActor () -> Double
    ) async {
        stop(dsp: dsp)
        boundDSP = dsp
        timeProvider = getCurrentTime
        playingProvider = isPlaying
        bufferingProvider = isBuffering
        rateProvider = playbackRate
        bufferedEndProvider = bufferedEnd

        let isHLS = streamURL.map { HLSAdCleaner.isHLSURL($0) } ?? false
        let isLocalFile = streamURL?.isFileURL ?? false

        // VLC on raw MKV/AVI non-HLS streams: NEVER activate iOS Microphone (.playAndRecord), keeping full movie volume!
        if isUsingVLC && !isHLS && !isLocalFile {
            isRunning = false
            statusMessage = "Luồng VLC (MKV/AVI) không dùng Micro để giữ 100% âm lượng phim — hãy dùng Dịch Hardsub OCR hoặc nạp .SRT"
            return
        }

        // HLS (both AVPlayer & VLC!) or Local File: run Ahead-of-Playhead Stream Audio Extractor (`[t .. t + 14s * rate]`)
        if let streamURL, (isHLS || isLocalFile) {
            await startStreamLookahead(streamURL: streamURL, isHLS: isHLS)
            return
        }

        // Remote Cloud / Direct MP4 in AVPlayer: use zero-Range real-time internal `MTAudioProcessingTap`
        if let dsp {
            await startInternalAudioTap(
                dsp: dsp,
                streamURL: streamURL,
                isPlaying: isPlaying,
                getCurrentTime: getCurrentTime
            )
        } else {
            statusMessage = "Luồng hiện tại không hỗ trợ tách âm nội bộ"
        }
    }

    // MARK: - Ahead-of-Playhead Stream Audio Extractor Mode (`HLS` & `Local MP4`)

    private func startStreamLookahead(streamURL: URL, isHLS: Bool) async {
        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effRec = Self.resolveEffectiveRecognitionEngine(
            preferred: recognitionEngine,
            hasConfiguredAI: ctx.hasConfiguredAI,
            hasLocalSenseVoice: canUseSenseVoiceForCurrentLanguage
        )

        if effRec == .appleSpeech {
            guard await ensureSpeechAuthorization() else {
                statusMessage = "Chưa cấp quyền Nhận dạng giọng nói trong Cài đặt iOS"
                return
            }
            let loc = Locale(identifier: language.rawValue)
            guard let rec = SFSpeechRecognizer(locale: loc), rec.isAvailable else {
                statusMessage = "Nhận dạng giọng nói \(language.title) tạm không khả dụng"
                return
            }
            rec.defaultTaskHint = .dictation
            recognizer = rec
        }

        mode = .streamLookahead
        isRunning = true
        consecutiveErrorCount = 0
        sessionToken &+= 1
        let token = sessionToken

        let engineLabel: String = {
            switch effRec {
            case .cloudAI: return "AI Đám mây"
            case .localAI: return "SenseVoice AI Cục bộ"
            case .appleSpeech, .autoBest: return "Apple Speech"
            }
        }()
        statusMessage = "Đang tách âm thanh luồng sớm · \(engineLabel) (\(language.title))…"

        startPlayheadSyncLoop(token: token)
        lookaheadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runLookaheadExtractionLoop(token: token, streamURL: streamURL, isHLS: isHLS)
        }
    }

    private func startPlayheadSyncLoop(token: UInt64) {
        playheadSyncTask?.cancel()
        playheadSyncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.sessionToken == token, self.isRunning else { break }
                let now = self.timeProvider?() ?? 0
                self.syncPlayhead(at: now)
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    /// Synchronizes `liveText` / `translatedLiveText` strictly to the video playhead (`O(log N)`).
    func syncPlayhead(at currentTime: Double) {
        guard mode == .streamLookahead, isRunning else { return }
        if let active = Self.findActiveCue(in: generatedCues, at: currentTime) {
            let bucketKey = Int((active.start * 10.0).rounded())
            if autoTranslateToVietnamese && language != .vietnamese,
               let orig = lookaheadOriginalsByCueStart[bucketKey], !orig.isEmpty, orig != active.text {
                liveText = orig
                translatedLiveText = active.text
            } else {
                liveText = active.text
                translatedLiveText = ""
            }
        } else if !liveText.isEmpty {
            liveText = ""
            translatedLiveText = ""
        }
    }

    private func runLookaheadExtractionLoop(token: UInt64, streamURL: URL, isHLS: Bool) async {
        var lastObservedTime: Double = -999
        while !Task.isCancelled && sessionToken == token && isRunning {
            let now = max(0, timeProvider?() ?? 0)
            if abs(now - lastObservedTime) > 18.0 {
                // User scrubbed to a new region: allow immediate re-focus around the new playhead
                lastObservedTime = now
            } else {
                lastObservedTime = now
            }
            let rate = max(0.75, min(2.5, rateProvider?() ?? 1.0))
            let horizonSeconds = 14.0 * rate

            if isHLS {
                guard let table = await lookaheadExtractor.resolveHLSTable(for: streamURL) else {
                    try? await Task.sleep(for: .milliseconds(450))
                    continue
                }
                let isBuffering = bufferingProvider?() ?? false
                let bufferedEnd = bufferedEndProvider?() ?? (now + 12.0)
                let effectiveHorizon: Double
                if table.isSingleHighBitrateMuxed {
                    // Protect single high-bitrate muxed streams from bandwidth contention during startup/buffering
                    if isBuffering || (bufferedEnd - now < 5.0 && processedLookaheadKeys.contains("hls:\(Int(now / 4))")) {
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    effectiveHorizon = min(6.5, horizonSeconds)
                } else {
                    effectiveHorizon = horizonSeconds
                }

                // Pick next unprocessed segment(s) in `[now - 0.5 .. now + effectiveHorizon]`
                let candidates = table.segments.filter { seg in
                    seg.cleanEnd >= now - 0.2 && seg.cleanStart <= now + effectiveHorizon
                }
                var batch: [ResolvedHLSSegment] = []
                var batchDur: Double = 0
                for seg in candidates {
                    let key = "seg:\(seg.index):\(Int(seg.cleanStart * 10))"
                    if processedLookaheadKeys.contains(key) {
                        if !batch.isEmpty { break }
                        continue
                    }
                    batch.append(seg)
                    batchDur += seg.duration
                    // Batch up to ~6.5s of contiguous segments (or 1 segment on high-bitrate muxed) for rich AI sentence context
                    if table.isSingleHighBitrateMuxed || batchDur >= 6.0 || batch.count >= 3 {
                        break
                    }
                }

                guard let firstSeg = batch.first, let lastSeg = batch.last else {
                    try? await Task.sleep(for: .milliseconds(320))
                    continue
                }

                for seg in batch {
                    processedLookaheadKeys.insert("seg:\(seg.index):\(Int(seg.cleanStart * 10))")
                }

                var combinedPCM: [Float] = []
                combinedPCM.reserveCapacity(Int(16_000 * max(4.0, batchDur + 0.5)))
                var actualWindowStart: Double? = nil
                var actualWindowEnd: Double = firstSeg.cleanStart

                for seg in batch {
                    if Task.isCancelled || sessionToken != token || !isRunning { return }
                    if let segPCM = await lookaheadExtractor.extractHLSSegmentPCM16k(segment: seg, tableHeaders: table.headers),
                       !segPCM.isEmpty {
                        if actualWindowStart == nil {
                            actualWindowStart = seg.cleanStart
                        }
                        combinedPCM.append(contentsOf: segPCM)
                        actualWindowEnd = seg.cleanEnd
                    } else if actualWindowStart != nil {
                        // Stop contiguous batch at failed segment so relative PCM offsets stay 100% phase-accurate
                        break
                    }
                }

                if let winStart = actualWindowStart, !combinedPCM.isEmpty {
                    await transcribeAndInsertLookaheadWindow(
                        token: token,
                        samples16k: combinedPCM,
                        windowStart: winStart,
                        windowEnd: max(winStart + 0.8, min(lastSeg.cleanEnd, actualWindowEnd))
                    )
                }
            } else {
                // Local MP4 / MOV file: slice 6.0s windows ahead of playhead up to `now + horizonSeconds`
                let step: Double = 6.0
                let baseSlot = Int(floor(now / step))
                let maxSlot = Int(floor((now + horizonSeconds) / step))
                var nextSlot: Int? = nil
                for slot in baseSlot...maxSlot {
                    let key = "file:\(slot)"
                    if !processedLookaheadKeys.contains(key) {
                        nextSlot = slot
                        break
                    }
                }
                guard let slot = nextSlot else {
                    try? await Task.sleep(for: .milliseconds(320))
                    continue
                }
                processedLookaheadKeys.insert("file:\(slot)")
                let winStart = Double(slot) * step
                if let pcm = await StreamLookaheadAudioExtractor.extractLocalFileWindowPCM16k(
                    fileURL: streamURL,
                    startSeconds: winStart,
                    durationSeconds: step
                ), !pcm.isEmpty {
                    await transcribeAndInsertLookaheadWindow(
                        token: token,
                        samples16k: pcm,
                        windowStart: winStart,
                        windowEnd: winStart + Double(pcm.count) / 16_000.0
                    )
                } else {
                    try? await Task.sleep(for: .milliseconds(350))
                }
            }
        }
    }

    private func transcribeAndInsertLookaheadWindow(
        token: UInt64,
        samples16k: [Float],
        windowStart: Double,
        windowEnd: Double
    ) async {
        guard sessionToken == token, isRunning, samples16k.count >= 2_400 else { return }

        // Gate 1: Fast speech-band formant energy check (300–3400 Hz)
        guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: samples16k) else {
            return
        }
        SharedRecentVoiceBuffer.shared.record(slice: samples16k.suffix(min(28_800, samples16k.count)))

        // Gate 2: On-device Silero VAD when installed (prevents uploading instrumental BGM to Cloud AI!)
        if let vad = await LocalAIRuntimeEngine.shared.detectVoiceActivitySilero(samples16kMono: samples16k),
           !vad.hasSpeech && vad.maxProbability < 0.32 {
            return
        }

        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effRec = Self.resolveEffectiveRecognitionEngine(
            preferred: recognitionEngine,
            hasConfiguredAI: ctx.hasConfiguredAI,
            hasLocalSenseVoice: canUseSenseVoiceForCurrentLanguage
        )
        let shouldTranslateVi = autoTranslateToVietnamese && language != .vietnamese

        // 1) Cloud AI Multimodal / Whisper (`transcribeAudioClipSegments`)
        if effRec == .cloudAI && ctx.hasConfiguredAI {
            let wav = await Task.detached(priority: .userInitiated) {
                Self.buildWAVData(monoSamples: samples16k, sampleRate: 16_000)
            }.value
            if let segs = try? await AIGatewayClient.shared.transcribeAudioClipSegments(
                wavData: wav,
                language: language.rawValue,
                translateToVietnamese: shouldTranslateVi,
                movieTitle: ctx.movieTitle,
                context: ctx.storyContext,
                using: ctx.aiConfig
            ) {
                guard sessionToken == token, isRunning else { return }
                isUsingAIForCurrentCaption = true
                for seg in segs {
                    let clean = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty, !AIGatewayClient.isLikelyHallucinatedTranscript(clean) else { continue }
                    let absStart = max(windowStart, windowStart + max(0, seg.start))
                    let dur = max(1.1, min(windowEnd - absStart + 0.6, seg.end - seg.start))
                    generatedCues = Self.mergeLiveCue(existing: generatedCues, text: clean, at: absStart, minDuration: dur)
                }
                syncPlayhead(at: timeProvider?() ?? windowStart)
                return
            }
        }

        // 2) Local SenseVoice ONNX
        if effRec == .localAI || canUseSenseVoiceForCurrentLanguage {
            let subChunk = 4 * 16_000
            var offset = 0
            while offset < samples16k.count && sessionToken == token && isRunning {
                let end = min(samples16k.count, offset + subChunk)
                let slice = Array(samples16k[offset..<end])
                offset = end
                guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: slice) else { continue }
                let absStart = windowStart + Double(end - slice.count) / 16_000.0
                let dur = max(1.2, Double(slice.count) / 16_000.0)
                if let rawText = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(
                    samples16kMono: slice,
                    languageCode: language.rawValue
                )?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawText.isEmpty,
                   !AIGatewayClient.isLikelyHallucinatedTranscript(rawText) {
                    let finalCueText = await translateLookaheadPhraseIfNeeded(rawText, ctx: ctx)
                    guard sessionToken == token, isRunning else { return }
                    let bucketKey = Int((absStart * 10.0).rounded())
                    lookaheadOriginalsByCueStart[bucketKey] = rawText
                    generatedCues = Self.mergeLiveCue(existing: generatedCues, text: finalCueText, at: absStart, minDuration: dur)
                    syncPlayhead(at: timeProvider?() ?? windowStart)
                }
            }
            return
        }

        // 3) Apple On-Device Speech Framework (`SFSpeechAudioBufferRecognitionRequest` on extracted PCM)
        if let rec = recognizer ?? SFSpeechRecognizer(locale: Locale(identifier: language.rawValue)), rec.isAvailable {
            let recognized = await Self.recognizePCMWindowWithAppleSpeech(recognizer: rec, samples16k: samples16k)
            guard sessionToken == token, isRunning else { return }
            for item in recognized {
                let clean = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                let finalCueText = await translateLookaheadPhraseIfNeeded(clean, ctx: ctx)
                guard sessionToken == token, isRunning else { return }
                let absStart = windowStart + max(0, item.start)
                let dur = max(1.2, item.duration)
                let bucketKey = Int((absStart * 10.0).rounded())
                lookaheadOriginalsByCueStart[bucketKey] = clean
                generatedCues = Self.mergeLiveCue(existing: generatedCues, text: finalCueText, at: absStart, minDuration: dur)
            }
            syncPlayhead(at: timeProvider?() ?? windowStart)
        }
    }

    private func translateLookaheadPhraseIfNeeded(_ phrase: String, ctx: LiveSTTTranslationContext) async -> String {
        guard autoTranslateToVietnamese && language != .vietnamese else { return phrase }
        let effTrans = Self.resolveEffectiveTranslationEngine(
            preferred: translationEngine,
            hasConfiguredAI: ctx.hasConfiguredAI
        )
        if (effTrans == .ai || effTrans == .aiHybrid) && ctx.hasConfiguredAI {
            if let aiVi = try? await AIGatewayClient.shared.translateLiveSubtitle(
                phrase: phrase,
                sourceLanguage: language.title,
                movieTitle: ctx.movieTitle,
                context: ctx.storyContext,
                recentHistory: recentTranslationHistory,
                using: ctx.aiConfig
            ) {
                let clean = aiVi.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    isUsingAIForCurrentCaption = true
                    recordTranslationHistory(source: phrase, translated: clean)
                    return clean
                }
            }
        }
        if let hits = try? await NonAITranslator.translateGoogleWeb([phrase], targetLang: "vi"),
           let first = hits.first?.trimmingCharacters(in: .whitespacesAndNewlines),
           !first.isEmpty {
            isUsingAIForCurrentCaption = false
            recordTranslationHistory(source: phrase, translated: first)
            return first
        }
        return phrase
    }

    private nonisolated static func recognizePCMWindowWithAppleSpeech(
        recognizer: SFSpeechRecognizer,
        samples16k: [Float]
    ) async -> [(start: Double, duration: Double, text: String)] {
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples16k.count)) else {
            return []
        }
        pcm.frameLength = AVAudioFrameCount(samples16k.count)
        if let ch = pcm.floatChannelData?[0] {
            samples16k.withUnsafeBufferPointer { buf in
                if let base = buf.baseAddress {
                    ch.update(from: base, count: samples16k.count)
                }
            }
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = false
        req.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        if #available(iOS 16.0, *) {
            req.addsPunctuation = true
        }
        req.append(pcm)
        req.endAudio()

        return await withCheckedContinuation { cont in
            let resumed = Atomic<Bool>(false)
            let task = recognizer.recognitionTask(with: req) { result, error in
                if let result, result.isFinal {
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    let segs = result.bestTranscription.segments
                    let firstStart = segs.first?.timestamp ?? 0
                    let lastEnd = segs.last.map { $0.timestamp + max(0.4, $0.duration) } ?? (Double(samples16k.count) / 16_000.0)
                    if resumed.compareExchange(expected: false, desired: true, ordering: .acquiringAndReleasing).exchanged {
                        cont.resume(returning: text.isEmpty ? [] : [(firstStart, max(1.2, lastEnd - firstStart), text)])
                    }
                } else if error != nil {
                    if resumed.compareExchange(expected: false, desired: true, ordering: .acquiringAndReleasing).exchanged {
                        cont.resume(returning: [])
                    }
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(6))
                if resumed.compareExchange(expected: false, desired: true, ordering: .acquiringAndReleasing).exchanged {
                    task.cancel()
                    cont.resume(returning: [])
                }
            }
        }
    }

    // MARK: - Live AVPlayer Internal PCM Tap STT (Zero Microphone — Direct/Cloud MP4 Streams)

    func startInternalAudioTap(
        dsp: CinemaAudioDSPProcessor,
        streamURL: URL? = nil,
        isPlaying: (@MainActor () -> Bool)? = nil,
        getCurrentTime: @escaping @MainActor () -> Double
    ) async {
        // Automatically promote HLS or Local MP4 to Ahead-of-Playhead Stream Extractor!
        if let streamURL, (HLSAdCleaner.isHLSURL(streamURL) || streamURL.isFileURL) {
            await startLiveSubtitles(
                streamURL: streamURL,
                isUsingVLC: false,
                dsp: dsp,
                isPlaying: isPlaying,
                getCurrentTime: getCurrentTime
            )
            return
        }

        stop(dsp: dsp)
        mode = .internalAudioTap
        boundDSP = dsp
        timeProvider = getCurrentTime
        playingProvider = isPlaying
        feeder.setPlaybackActive(isPlaying?() ?? true)

        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effRec = Self.resolveEffectiveRecognitionEngine(
            preferred: recognitionEngine,
            hasConfiguredAI: ctx.hasConfiguredAI,
            hasLocalSenseVoice: canUseSenseVoiceForCurrentLanguage
        )

        if effRec == .cloudAI && ctx.hasConfiguredAI {
            isRunning = true
            consecutiveErrorCount = 0
            statusMessage = "AI Đám mây · Âm thanh nội bộ (\(language.title))…"
            sessionToken &+= 1
            let token = sessionToken
            dsp.setSpeechCaptureEnabled(true)
            attachCloudAIInternalTapStream(token: token)
            feeder.startDraining(ring: dsp.speechRing)
            installAudioSessionObservers()
            startTapHealthWatchdog(token: token, dsp: dsp, fallbackStreamURL: streamURL)
            return
        }

        if effRec == .localAI || canUseSenseVoiceForCurrentLanguage {
            isRunning = true
            consecutiveErrorCount = 0
            let vadTag = LocalAIModelManager.shared.installedPackIDs.contains("silero-vad-onnx") ? " + Silero VAD" : ""
            statusMessage = "SenseVoice AI Cục bộ\(vadTag) (\(language.title))…"
            sessionToken &+= 1
            let token = sessionToken
            dsp.setSpeechCaptureEnabled(true)
            attachSenseVoiceLiveStream(token: token)
            feeder.startDraining(ring: dsp.speechRing)
            installAudioSessionObservers()
            startTapHealthWatchdog(token: token, dsp: dsp, fallbackStreamURL: streamURL)
            return
        }

        guard await ensureSpeechAuthorization() else {
            statusMessage = "Chưa cấp quyền Nhận dạng giọng nói trong Cài đặt iOS"
            return
        }
        let loc = Locale(identifier: language.rawValue)
        guard let rec = SFSpeechRecognizer(locale: loc), rec.isAvailable else {
            statusMessage = "Nhận dạng giọng nói \(language.title) tạm không khả dụng"
            return
        }
        rec.defaultTaskHint = .dictation
        recognizer = rec
        isRunning = true
        consecutiveErrorCount = 0
        let onDeviceTag = rec.supportsOnDeviceRecognition ? " · On-Device" : ""
        statusMessage = "Đang nghe âm thanh gốc (\(language.title)\(onDeviceTag))…"
        sessionToken &+= 1
        let token = sessionToken

        dsp.setSpeechCaptureEnabled(true)
        feeder.startDraining(ring: dsp.speechRing)
        installAudioSessionObservers()

        beginRecognitionWindow(token: token, gracefulClosePrevious: false)
        startSessionRotationLoop(token: token)
        startTapHealthWatchdog(token: token, dsp: dsp, fallbackStreamURL: streamURL)
    }

    private func attachSenseVoiceLiveStream(token: UInt64) {
        let langCode = language.rawValue
        feeder.setUtteranceCallback { [weak self] window, _ in
            guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: window) else { return }
            Task {
                guard let text = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(
                    samples16kMono: window,
                    languageCode: langCode
                ), !text.isEmpty, !AIGatewayClient.isLikelyHallucinatedTranscript(text) else {
                    return
                }
                await MainActor.run { [weak self] in
                    guard let self, self.sessionToken == token, self.isRunning else { return }
                    self.handleTranscriptUpdate(text, isFinal: true)
                }
            }
        }
    }

    private func attachCloudAIInternalTapStream(token: UInt64) {
        let langCode = language.rawValue
        feeder.setUtteranceCallback { [weak self] window, utteranceDur in
            guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: window) else { return }
            Task {
                if let vad = await LocalAIRuntimeEngine.shared.detectVoiceActivitySilero(samples16kMono: window),
                   !vad.hasSpeech && vad.maxProbability < 0.32 {
                    return
                }
                let (ctx, shouldTrans, nowTime): (LiveSTTTranslationContext, Bool, Double) = await MainActor.run { [weak self] in
                    guard let self else { return (LiveSTTTranslationContext(), false, 0) }
                    let c = self.translationContextProvider?() ?? LiveSTTTranslationContext()
                    let tr = self.autoTranslateToVietnamese && self.language != .vietnamese
                    let t = max(0, (self.timeProvider?() ?? 0) - utteranceDur * 0.7)
                    return (c, tr, t)
                }
                guard ctx.hasConfiguredAI else { return }
                let wav = Self.buildWAVData(monoSamples: window, sampleRate: 16_000)
                guard let segs = try? await AIGatewayClient.shared.transcribeAudioClipSegments(
                    wavData: wav,
                    language: langCode,
                    translateToVietnamese: shouldTrans,
                    movieTitle: ctx.movieTitle,
                    context: ctx.storyContext,
                    using: ctx.aiConfig
                ), !segs.isEmpty else {
                    return
                }
                let joined = segs
                    .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && !AIGatewayClient.isLikelyHallucinatedTranscript($0) }
                    .joined(separator: " ")
                guard !joined.isEmpty else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.sessionToken == token, self.isRunning else { return }
                    self.isUsingAIForCurrentCaption = true
                    self.liveText = joined
                    self.translatedLiveText = ""
                    self.scheduleCaptionTTL(token: token)
                    self.generatedCues = Self.mergeLiveCue(
                        existing: self.generatedCues,
                        text: joined,
                        at: nowTime,
                        minDuration: max(1.8, utteranceDur)
                    )
                }
            }
        }
    }

    // MARK: - Local File Whisper / AI / SenseVoice Offline SRT Extraction

    func transcribeLocalFileWithWhisper(url: URL, config: AIGatewayConfig) async -> [SubtitleCue] {
        guard url.isFileURL else {
            statusMessage = "Trích xuất phụ đề offline hỗ trợ tệp đã tải về"
            return []
        }
        isExtractingWhisper = true
        defer { isExtractingWhisper = false }
        let hasCloudKey = !config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || config.provider == .antigravity
        let useSenseVoice = canUseSenseVoiceForCurrentLanguage && (!hasCloudKey || config.provider.isLocal)
        statusMessage = useSenseVoice ? "Đang tạo phụ đề bằng SenseVoice AI Cục bộ…" : "Đang tạo phụ đề bằng AI…"

        guard let samples = await Self.extractPCMMonoSamples(from: url, targetSampleRate: 16_000, maxSeconds: 180),
              !samples.isEmpty else {
            statusMessage = "Không đọc được track âm thanh từ tệp"
            return []
        }

        if useSenseVoice {
            var cues: [SubtitleCue] = []
            let chunkSamples = 4 * 16_000
            var offset = 0
            let langCode = language.rawValue
            while offset < samples.count && !Task.isCancelled {
                let end = min(samples.count, offset + chunkSamples)
                let slice = Array(samples[offset..<end])
                let startSec = Double(offset) / 16_000.0
                let durSec = Double(end - offset) / 16_000.0
                offset = end
                guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: slice) else { continue }
                if let text = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(samples16kMono: slice, languageCode: langCode),
                   !text.isEmpty, !AIGatewayClient.isLikelyHallucinatedTranscript(text) {
                    cues.append(SubtitleCue(id: cues.count + 1, start: startSec, end: startSec + max(1.0, durSec), text: text))
                }
            }
            if cues.isEmpty {
                statusMessage = "SenseVoice không phát hiện lời thoại trong đoạn đầu"
            } else {
                generatedCues = cues
                statusMessage = "SenseVoice AI đã tạo \(cues.count) câu phụ đề offline"
            }
            return cues
        }

        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext(aiConfig: config)
        let shouldTranslate = autoTranslateToVietnamese && language != .vietnamese
        let wav = await Task.detached(priority: .userInitiated) {
            Self.buildWAVData(monoSamples: samples, sampleRate: 16_000)
        }.value
        do {
            let segs = try await AIGatewayClient.shared.transcribeAudioClipSegments(
                wavData: wav,
                language: language.rawValue,
                translateToVietnamese: shouldTranslate,
                movieTitle: ctx.movieTitle,
                context: ctx.storyContext,
                using: config
            )
            let cues = segs.enumerated().map { idx, seg in
                SubtitleCue(
                    id: idx + 1,
                    start: max(0, seg.start),
                    end: max(seg.start + 1.0, seg.end),
                    text: seg.text
                )
            }
            if !cues.isEmpty {
                generatedCues = cues
                statusMessage = "AI đã tạo \(cues.count) câu phụ đề"
                return cues
            }
            let srt = try await AIGatewayClient.shared.transcribeAudio(wavData: wav, language: language.rawValue, using: config)
            let parsed = SubtitleParser.parse(srt)
            if parsed.isEmpty {
                statusMessage = "AI không nhận được lời thoại"
            } else {
                generatedCues = parsed
                statusMessage = "AI đã tạo \(parsed.count) câu phụ đề"
            }
            return parsed
        } catch {
            statusMessage = "Lỗi AI: \(error.localizedDescription)"
            return []
        }
    }

    func stop(dsp: CinemaAudioDSPProcessor?) {
        sessionToken &+= 1
        windowToken &+= 1
        dsp?.setSpeechCaptureEnabled(false)
        boundDSP?.setSpeechCaptureEnabled(false)
        feeder.stopDraining()
        lookaheadTask?.cancel()
        lookaheadTask = nil
        playheadSyncTask?.cancel()
        playheadSyncTask = nil
        rotationTask?.cancel()
        rotationTask = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        captionTTLTask?.cancel()
        captionTTLTask = nil
        fastTranslateTask?.cancel()
        fastTranslateTask = nil
        aiTranslateTask?.cancel()
        aiTranslateTask = nil
        removeAudioSessionObservers()

        feeder.setRequest(nil)
        activeRequest?.endAudio()
        activeRequest = nil
        activeTask?.cancel()
        activeTask = nil
        recognizer = nil
        isRunning = false
        isUsingAIForCurrentCaption = false
        consecutiveErrorCount = 0
        liveText = ""
        translatedLiveText = ""
        lastTranslatedSource = ""
    }

    // MARK: - Tap-Health Watchdog (Zero-Mic Automatic Promotion to Stream Lookahead if Tap Delivers 0 Frames)

    private func startTapHealthWatchdog(token: UInt64, dsp: CinemaAudioDSPProcessor, fallbackStreamURL: URL?) {
        watchdogTask?.cancel()
        let startFrames = dsp.speechFramesCaptured
        watchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2400))
            guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning, self.mode == .internalAudioTap else { return }
            let playing = self.playingProvider?() ?? true
            guard playing else { return }
            if dsp.speechFramesCaptured == startFrames {
                if let url = fallbackStreamURL, (HLSAdCleaner.isHLSURL(url) || url.isFileURL || MeineHLSResourceLoader.shared.segmentTable(forStreamURL: url) != nil) {
                    let tp = self.timeProvider ?? { 0 }
                    let pp = self.playingProvider
                    self.stop(dsp: dsp)
                    self.timeProvider = tp
                    self.playingProvider = pp
                    await self.startStreamLookahead(streamURL: url, isHLS: !url.isFileURL)
                } else {
                    self.statusMessage = "Luồng này mã hóa âm thanh cứng (không dùng Micro để giữ âm lượng gốc) — gợi ý bật Dịch Hardsub OCR"
                }
            }
        }
    }

    // MARK: - Audio Session Interruption Observer (Never Switches Away From `.playback`!)

    private func installAudioSessionObservers() {
        removeAudioSessionObservers()
        let nc = NotificationCenter.default
        let intrObs = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            let typeRaw = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
            let optRaw = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, let typeRaw,
                      let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                if type == .began {
                    self.feeder.setPlaybackActive(false)
                } else if type == .ended {
                    let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume)
                    self.feeder.setPlaybackActive(shouldResume || (self.playingProvider?() ?? true))
                    if self.mode == .internalAudioTap, self.recognizer != nil {
                        self.beginRecognitionWindow(token: self.sessionToken, gracefulClosePrevious: true)
                    }
                }
            }
        }
        notificationObservers = [intrObs]
    }

    private func removeAudioSessionObservers() {
        let nc = NotificationCenter.default
        for obs in notificationObservers {
            nc.removeObserver(obs)
        }
        notificationObservers.removeAll()
    }

    // MARK: - Internal Tap Apple Speech Window Rotation

    private func beginRecognitionWindow(token: UInt64, gracefulClosePrevious: Bool) {
        guard token == sessionToken, isRunning, let recognizer else { return }

        windowToken &+= 1
        let wToken = windowToken
        windowStartedAt = Date()

        let previousRequest = activeRequest
        let previousTask = activeTask
        activeRequest = nil
        activeTask = nil

        if gracefulClosePrevious {
            previousRequest?.endAudio()
            previousTask?.finish()
        } else {
            previousRequest?.endAudio()
            previousTask?.cancel()
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        if #available(iOS 16.0, *) {
            req.addsPunctuation = true
        }
        activeRequest = req
        feeder.setRequest(req)

        activeTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            let transcript = result?.bestTranscription.formattedString ?? ""
            let isFinal = result?.isFinal ?? false
            let hasError = error != nil
            Task { @MainActor [weak self] in
                guard let self,
                      self.sessionToken == token,
                      self.windowToken == wToken,
                      self.isRunning else { return }

                if !transcript.isEmpty {
                    self.consecutiveErrorCount = 0
                    self.handleTranscriptUpdate(transcript, isFinal: isFinal)
                }

                if isFinal {
                    self.consecutiveErrorCount = 0
                    try? await Task.sleep(for: .milliseconds(120))
                    guard self.sessionToken == token,
                          self.windowToken == wToken,
                          self.isRunning else { return }
                    self.beginRecognitionWindow(token: token, gracefulClosePrevious: false)
                } else if hasError {
                    self.consecutiveErrorCount += 1
                    let delaySec = Self.backoffDelaySeconds(consecutiveErrors: self.consecutiveErrorCount)
                    try? await Task.sleep(for: .milliseconds(Int(delaySec * 1000)))
                    guard self.sessionToken == token,
                          self.windowToken == wToken,
                          self.isRunning else { return }
                    self.beginRecognitionWindow(token: token, gracefulClosePrevious: false)
                }
            }
        }
    }

    private func startSessionRotationLoop(token: UInt64) {
        rotationTask?.cancel()
        rotationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning else { break }
                if let playing = self.playingProvider?() {
                    self.feeder.setPlaybackActive(playing)
                }
                let age = Date().timeIntervalSince(self.windowStartedAt)
                let naturalPause = age >= 32 && self.feeder.msSinceLastVoice >= 650
                if naturalPause || age >= 48 {
                    self.beginRecognitionWindow(token: token, gracefulClosePrevious: true)
                }
            }
        }
    }

    private func scheduleCaptionTTL(token: UInt64) {
        captionTTLTask?.cancel()
        captionTTLTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(4500))
            guard let self, !Task.isCancelled, self.sessionToken == token else { return }
            self.liveText = ""
            self.translatedLiveText = ""
        }
    }

    private func handleTranscriptUpdate(_ transcript: String, isFinal: Bool) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let displaySlice: String = {
            if trimmed.count <= 96 { return trimmed }
            let tail = trimmed.suffix(96)
            if let spaceIdx = tail.firstIndex(where: { $0 == " " || $0 == "、" || $0 == "。" || $0 == "," || $0 == "." }) {
                let after = tail[tail.index(after: spaceIdx)...].trimmingCharacters(in: .whitespaces)
                if !after.isEmpty { return after }
            }
            return String(tail)
        }()

        liveText = displaySlice
        scheduleCaptionTTL(token: sessionToken)

        if isFinal {
            let nowTime = timeProvider?() ?? 0
            let cueText = (autoTranslateToVietnamese && language != .vietnamese && !translatedLiveText.isEmpty)
                ? translatedLiveText
                : displaySlice
            generatedCues = Self.mergeLiveCue(existing: generatedCues, text: cueText, at: nowTime)
        }

        guard autoTranslateToVietnamese && language != .vietnamese else {
            translatedLiveText = ""
            isUsingAIForCurrentCaption = false
            return
        }
        guard displaySlice != lastTranslatedSource || isFinal else { return }
        lastTranslatedSource = displaySlice
        scheduleLiveTranslation(for: displaySlice, isFinal: isFinal)
    }

    private func scheduleLiveTranslation(for phrase: String, isFinal: Bool) {
        translationSeqID &+= 1
        let seqID = translationSeqID
        let token = sessionToken
        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effectiveEngine = Self.resolveEffectiveTranslationEngine(
            preferred: translationEngine,
            hasConfiguredAI: ctx.hasConfiguredAI
        )
        let sourceLangTitle = language.title
        let historySnap = recentTranslationHistory

        fastTranslateTask?.cancel()
        if effectiveEngine == .googleFast || effectiveEngine == .aiHybrid {
            let debounceMs: Int = isFinal ? 30 : 140
            fastTranslateTask = Task { @MainActor [weak self] in
                if debounceMs > 0 {
                    try? await Task.sleep(for: .milliseconds(debounceMs))
                }
                guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning else { return }
                if let hits = try? await NonAITranslator.translateGoogleWeb([phrase], targetLang: "vi"),
                   let first = hits.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !first.isEmpty {
                    guard !Task.isCancelled, self.sessionToken == token, seqID >= self.lastAppliedAISeqID else { return }
                    self.translatedLiveText = first
                    self.isUsingAIForCurrentCaption = false
                    if effectiveEngine == .googleFast && isFinal {
                        self.recordTranslationHistory(source: phrase, translated: first)
                    }
                }
            }
        }

        aiTranslateTask?.cancel()
        if effectiveEngine == .ai || effectiveEngine == .aiHybrid {
            let looksCompleteClause = isFinal
                || phrase.hasSuffix(".") || phrase.hasSuffix("?") || phrase.hasSuffix("!")
                || phrase.hasSuffix("。") || phrase.hasSuffix("？") || phrase.hasSuffix("！")
                || phrase.count >= 28
            let aiDebounceMs: Int = isFinal ? 40 : (looksCompleteClause ? 280 : 520)

            aiTranslateTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(aiDebounceMs))
                guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning else { return }
                do {
                    let translated = try await AIGatewayClient.shared.translateLiveSubtitle(
                        phrase: phrase,
                        sourceLanguage: sourceLangTitle,
                        movieTitle: ctx.movieTitle,
                        context: ctx.storyContext,
                        recentHistory: historySnap,
                        using: ctx.aiConfig
                    )
                    let clean = translated.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !Task.isCancelled,
                          self.sessionToken == token,
                          !clean.isEmpty,
                          seqID >= self.lastAppliedAISeqID else { return }
                    self.lastAppliedAISeqID = seqID
                    self.translatedLiveText = clean
                    self.isUsingAIForCurrentCaption = true
                    if isFinal || looksCompleteClause {
                        self.recordTranslationHistory(source: phrase, translated: clean)
                    }
                    if isFinal {
                        let nowTime = self.timeProvider?() ?? 0
                        self.generatedCues = Self.mergeLiveCue(existing: self.generatedCues, text: clean, at: nowTime)
                    }
                } catch {
                    if effectiveEngine == .ai,
                       let hits = try? await NonAITranslator.translateGoogleWeb([phrase], targetLang: "vi"),
                       let first = hits.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !first.isEmpty,
                       !Task.isCancelled, self.sessionToken == token, seqID >= self.lastAppliedAISeqID {
                        self.translatedLiveText = first
                        self.isUsingAIForCurrentCaption = false
                    }
                }
            }
        }
    }

    private func recordTranslationHistory(source: String, translated: String) {
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !t.isEmpty else { return }
        if recentTranslationHistory.last?.source == s {
            recentTranslationHistory[recentTranslationHistory.count - 1] = (s, t)
        } else {
            recentTranslationHistory.append((s, t))
            if recentTranslationHistory.count > 6 {
                recentTranslationHistory.removeFirst(recentTranslationHistory.count - 6)
            }
        }
    }

    private func ensureSpeechAuthorization() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized { return true }
        if current == .denied || current == .restricted { return false }
        return await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    private nonisolated static func extractPCMMonoSamples(
        from url: URL,
        targetSampleRate: Double,
        maxSeconds: Double
    ) async -> [Float]? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        guard let reader = try? AVAssetReader(asset: asset) else { return nil }
        if maxSeconds > 0 {
            reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: maxSeconds, preferredTimescale: 600))
        }
        return StreamLookaheadAudioExtractor.readMonoFloatSamples(
            reader: reader,
            track: track,
            sampleRate: targetSampleRate,
            maxSeconds: maxSeconds
        )
    }
}
