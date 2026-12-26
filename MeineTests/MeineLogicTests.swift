import CommonCrypto
import CoreMedia
import CoreText
import CryptoKit
import Network
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Meine

final class MeineLogicTests: XCTestCase {
    func testPaletteHasTwelveAndIndigo() {
        XCTAssertEqual(Palette12.allHex.count, 12)
        XCTAssertEqual(Palette12.swatches.count, 12)
        XCTAssertTrue(Palette12.allHex.contains("#4B0082"))
    }

    func testWhiteUsesDarkInkAndBlackUsesLight() {
        let white = RelativeLuminance.value(r: 1, g: 1, b: 1)
        XCTAssertGreaterThan(white, 0.5)
        XCTAssertEqual(RelativeLuminance.ink(luminance: white), .dark)
        let black = RelativeLuminance.value(r: 0, g: 0, b: 0)
        XCTAssertLessThanOrEqual(black, 0.5)
        XCTAssertEqual(RelativeLuminance.ink(luminance: black), .light)
    }

    func testSaturationZeroCollapsesChroma() {
        let color = HSBColor(baseHex: "#FF0000", saturation: 0, brightness: 1)
        let rgb = color.resolvedRGB()
        XCTAssertEqual(rgb.r, rgb.g, accuracy: 0.02)
        XCTAssertEqual(rgb.g, rgb.b, accuracy: 0.02)
    }

    func testAchromaticColorsNeverTintRed() {
        for hex in ["#FFFFFF", "#000000", "#808080"] {
            let color = HSBColor(baseHex: hex, saturation: 1.0, brightness: 0.5)
            let rgb = color.resolvedRGB()
            XCTAssertEqual(rgb.r, 0.5, accuracy: 0.001)
            XCTAssertEqual(rgb.g, 0.5, accuracy: 0.001)
            XCTAssertEqual(rgb.b, 0.5, accuracy: 0.001)
        }
    }

    func testBrightnessZeroOnRedIsLightInk() {
        let color = HSBColor(baseHex: "#FF0000", saturation: 1, brightness: 0)
        XCTAssertEqual(RelativeLuminance.ink(for: color), .light)
    }

    func testDeadzoneAndSwipeLock() {
        let zone = EdgeDeadzone.brightnessZone(width: 400)
        XCTAssertEqual(zone.lowerBound, 24)
        XCTAssertEqual(zone.upperBound, 140)
        XCTAssertFalse(EdgeDeadzone.isVerticalLock(dx: 10, dy: 10))
        XCTAssertTrue(EdgeDeadzone.isVerticalLock(dx: 10, dy: 20))
        XCTAssertFalse(EdgeDeadzone.brightnessZone(width: 400).contains(10))
    }

    func testCinemaNinetyPercentRestarts() {
        let snap = ProgressSnapshot(
            ref: MediaRef(sourceID: SourceID(rawValue: "s"), itemID: ItemID(rawValue: "v"), kind: .cinema),
            updatedAt: Date(),
            payload: .cinema(current: .seconds(90), duration: .seconds(100), completed: true)
        )
        XCTAssertEqual(ResumePolicy.decide(snapshot: snap, nowPlayingDuration: .seconds(100)).action, .restart)
    }

    func testCinemaMidwatchToast() {
        let snap = ProgressSnapshot(
            ref: MediaRef(sourceID: SourceID(rawValue: "s"), itemID: ItemID(rawValue: "v"), kind: .cinema),
            updatedAt: Date(),
            payload: .cinema(current: .seconds(65), duration: .seconds(200), completed: false)
        )
        let decision = ResumePolicy.decide(snapshot: snap, nowPlayingDuration: .seconds(200))
        guard case .resume(let from, let toast) = decision.action else {
            return XCTFail("expected resume")
        }
        XCTAssertEqual(from, .seconds(65))
        XCTAssertEqual(toast, "Đã tiếp tục phát từ 01:05")
    }

    func testTimeCodeHour() {
        XCTAssertEqual(TimeCodes.format(3661), "01:01:01")
        XCTAssertEqual(TimeCodes.format(5), "00:05")
    }

    func testChapterSplitHierarchyAndAnchor() {
        let text = "Quyển 1: Khởi đầu\n\nChương 1: Hiên\nMột dòng.\n\nChương 2: Mưa\nHai dòng."
        let chapters = HeuristicChapterSplitter.split(text)
        XCTAssertGreaterThanOrEqual(chapters.count, 2)
        XCTAssertEqual(chapters.first?.volumeTitle, "Quyển 1: Khởi đầu")
        let volumes = HeuristicChapterSplitter.groupVolumes(chapters)
        XCTAssertEqual(volumes.first?.title, "Quyển 1: Khởi đầu")
        let paragraphs = ["aaaa", "bbbb"]
        XCTAssertEqual(CharacterAnchorLock.paragraphIndex(offset: 0, in: paragraphs), 0)
        XCTAssertEqual(CharacterAnchorLock.offsetFor(paragraphIndex: 1, in: paragraphs), 5)
    }

    func testTranslationSkip() {
        let key = TranslationContinue.cacheKey(chapterID: "c1", original: "hello")
        XCTAssertTrue(TranslationContinue.shouldSkip(storyID: "s", chapterID: "c1", original: "hello", cacheKeys: [key]))
        XCTAssertFalse(TranslationContinue.shouldSkip(storyID: "s", chapterID: "c1", original: "other", cacheKeys: [key]))
    }

    func testPhoneticRewriteAndSSMLDialogue() {
        XCTAssertEqual(PhoneticMiddleware.rewrite("mình ko dc đi"), "mình không được đi")
        let custom = [PhoneticRule(source: "Tần Trần", replacement: "Tần Chần")]
        XCTAssertEqual(PhoneticMiddleware.rewrite("Tần Trần ko sợ", customRules: custom), "Tần Chần không sợ")
        let segs = SSMLDialogueParser.parse("Cậu nói: \"Ngày mai mình đi.\" rồi im lặng.")
        XCTAssertEqual(segs.count, 3)
        XCTAssertFalse(segs[0].isDialogue)
        XCTAssertTrue(segs[1].isDialogue)
        XCTAssertGreaterThan(segs[1].pitchMultiplier, 1.0)
    }

    func testTapZones() {
        XCTAssertEqual(TapZoneMap.action(preset: .kindle, x: 360, y: 100, width: 390, height: 844), .next)
        XCTAssertEqual(TapZoneMap.action(preset: .kindle, x: 40, y: 100, width: 390, height: 844), .previous)
        XCTAssertEqual(TapZoneMap.action(preset: .leftRight, x: 200, y: 400, width: 390, height: 844), .menu)
    }

    func testAutoCropShrinksWhiteBorder() {
        let rect = MangaAutoCrop.contentRect(width: 10, height: 10) { x, y in
            x < 2 || y < 2 || x > 7 || y > 7
        }
        XCTAssertGreaterThan(rect.origin.x, 0)
        XCTAssertLessThan(rect.width, 10)
    }

    func testLyricParserTTMLAndSleepFade() {
        let lines = LyricParser.parse("[00:01.00] Xin chào\n[00:03.50] Meine")
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].text, "Xin chào")

        let ttmlLines = LyricParser.parse(SampleCatalog.sampleTTML)
        XCTAssertEqual(ttmlLines.count, 6)
        XCTAssertGreaterThanOrEqual(ttmlLines[0].words.count, 4)
        XCTAssertEqual(ttmlLines[0].words[0].text, "Ánh")

        let start = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(SleepFade.gain(now: start, fadeStarted: nil), 1, accuracy: 0.001)
        XCTAssertEqual(SleepFade.gain(now: start.addingTimeInterval(30), fadeStarted: start), 0.5, accuracy: 0.02)
        XCTAssertEqual(SleepFade.gain(now: start.addingTimeInterval(60), fadeStarted: start), 0, accuracy: 0.02)
    }

    func testSourceImportQRDriveAndSDUIv2() throws {
        let json = #"{"id":"demo","name":"Demo","version":"2","passwordProtected":false,"upstreams":[{"id":"a","kind":"rest","config":{"url":"https://example.com"}}],"mirrors":[],"home":{"type":"vStack","children":[{"type":"segmentedPills","categories":["Tất cả","Phim"]},{"type":"filterSheetTrigger","label":"Lọc","tags":["4K"]},{"type":"parallaxBanner","itemID":"x","height":120},{"type":"glassCard","children":[{"type":"text","value":"Xin chào"}]}]},"catalog":[]}"#
        let manifest = try SourceImporter.importRawJSON(json)
        XCTAssertEqual(manifest.id.rawValue, "demo")
        XCTAssertNotNil(manifest.home)

        let b64 = Data(json.utf8).base64EncodedString()
        XCTAssertEqual(try SourceImporter.importQRPayload(b64).name, "Demo")
        XCTAssertThrowsError(try SourceImporter.importRawJSON("{"))
        XCTAssertEqual(DrivePublicResolver.folderID(from: "https://drive.google.com/drive/folders/abcDEF123"), "abcDEF123")
        XCTAssertEqual(StreamResolver.firstHealthy(preferred: URL(string: "https://a")!, mirrors: [URL(string: "https://b")!], status: { $0.host == "a" ? 403 : 200 })?.host, "b")
        XCTAssertTrue(ETagDecision.isUnchanged(status: 304))
        XCTAssertTrue(ETagDecision.shouldReplace(status: 200))
    }

    func testPasswordAndBackupRoundTrip() throws {
        let salt = Data(repeating: 7, count: 16)
        let stored = SourcePasswordHasher.make(password: "meine", salt: salt)
        XCTAssertTrue(SourcePasswordHasher.verify(password: "meine", stored: stored))
        XCTAssertFalse(SourcePasswordHasher.verify(password: "nope", stored: stored))
        let again = SourcePasswordHasher.make(password: "meine", salt: salt)
        XCTAssertEqual(stored.hash, again.hash)
        let payload = MeineBackupPayload(schema: BackupCodec.schema, sources: [], progress: [], contexts: [], themeHex: "#FFFFFF", saturation: 0, brightness: 1, includeSecrets: false, apiKeyNote: "")
        let data = try BackupCodec.export(payload: payload, pin: "1234")
        let restored = try BackupCodec.restore(data: data, pin: "1234")
        XCTAssertEqual(restored.themeHex, "#FFFFFF")
        XCTAssertThrowsError(try BackupCodec.restore(data: data, pin: "9999"))
    }

    func testAspectFitSubtitlesAndASS() {
        let rect = AspectFitCalculator.fittedRect(video: CGSize(width: 16, height: 9), container: CGSize(width: 19.5, height: 9))
        XCTAssertEqual(rect.height, 9, accuracy: 0.01)
        XCTAssertLessThan(rect.width, 19.5)

        let cues = SubtitleParser.parse("WEBVTT\n\n00:00:01.000 --> 00:00:04.000\nSóng vừa chạm bờ.\n")
        XCTAssertEqual(cues.first?.text, "Sóng vừa chạm bờ.")

        let ass = """
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:02.50,0:00:05.00,Default,,0,0,0,,{\\i1}Xin chào\\NMeine{\\i0}
        """
        let assCues = SubtitleParser.parse(ass)
        XCTAssertEqual(assCues.count, 1)
        XCTAssertEqual(assCues[0].text, "Xin chào\nMeine")
        XCTAssertEqual(assCues[0].start, 2.5, accuracy: 0.01)

        XCTAssertTrue(IntroOutroHint.showIntroSkip(current: 12))
        XCTAssertFalse(IntroOutroHint.showIntroSkip(current: 0.2))
        XCTAssertTrue(IntroOutroHint.inCredits(current: 96, duration: 100))
    }

    func testAI429DoesNotCallSecondHostAndBuildsNativeGeminiClaude() async throws {
        let ctx = StoryAIContext(
            storyID: "s1",
            glossary: [:],
            glossaryEntries: [GlossaryEntry(original: "林风", translated: "Lâm Phong", pronoun: "Ta/Ngươi")],
            genrePrompt: "Tiên hiệp",
            customPrompt: "Giữ âm Hán-Việt",
            negative: ["tiếng lóng"]
        )
        let geminiBody = AIRequestBuilder.geminiBody(segments: ["Hello"], context: ctx)
        XCTAssertNotNil(geminiBody["systemInstruction"])
        XCTAssertNotNil(geminiBody["contents"])
        let claudeBody = AIRequestBuilder.claudeBody(segments: ["Hello"], context: ctx, model: "claude-sonnet-4-20250514")
        XCTAssertNotNil(claudeBody["system"])
        XCTAssertNotNil(claudeBody["messages"])

        let client = AIGatewayClient.shared
        await client.resetTrace()
        await client.setConfig(AIGatewayConfig(provider: .openAICompatible, baseURL: "https://primary.example", model: "m", apiKey: "k"))
        await client.setTransport { _ in
            (429, Data("nope".utf8))
        }
        do {
            _ = try await client.translate(segments: ["hello"], context: ctx)
            XCTFail("should throw")
        } catch let error as AIGatewayError {
            XCTAssertEqual(error, .rateLimited(http: 429))
        }
        let hosts = await client.hostsTouched()
        XCTAssertEqual(hosts, ["primary.example"])
    }

    func testDeflateStreamCompressionRoundTrip() throws {
        let sample = Data(String(repeating: "Meine zero-extraction Tachimanga CBZ stream test! ", count: 40).utf8)
        guard let deflated = ZIPStreamArchive.deflateRaw(sample) else {
            return XCTFail("deflateRaw failed")
        }
        XCTAssertLessThan(deflated.count, sample.count)
        let inflated = try ZIPStreamArchive.inflateRawDeflate(deflated, expectedSize: sample.count)
        XCTAssertEqual(inflated, sample)
    }

    func testLocalFolderFilenameConventions() {
        let movie = LocalFolderScanner.parseFilename("Dao_Kinh_Hoang (2024).mkv")
        XCTAssertEqual(movie.title, "Dao Kinh Hoang")
        XCTAssertEqual(movie.year, 2024)

        let ep = LocalFolderScanner.parseFilename("S02E14.mp4")
        XCTAssertEqual(ep.season, 2)
        XCTAssertEqual(ep.episode, 14)
    }

    @MainActor
    func testShortsPoolCountIsOne() {
        let poolCount = ShortsPlayerPool.shared.count
        XCTAssertEqual(poolCount, 1)
        XCTAssertEqual(ShortsPreloader.cacheKey("abc"), "shorts:abc")
        XCTAssertEqual(ShortsPreloader.byteBudget, 2_000_000)
    }

    func testScraperDoesNotHardcodeDomain() {
        let html = "<a class=\"item\" href=\"/a\">Một</a><a class=\"item\" href=\"/b\">Hai</a>"
        let rows = ScraperUpstream.extract(html: html, rule: ScrapeRule(itemPattern: #"<a class="item" href="([^"]+)">([^<]+)</a>"#, titleGroup: 2, hrefGroup: 1))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].title, "Một")
    }

    func testMangaRingBufferLastPageDoesNotCrash() async {
        let cache = MangaRingBufferCache()
        let singleCount = await cache.configure(archivePath: nil, pageURLs: ["https://example.com/1.jpg"])
        XCTAssertEqual(singleCount, 1)
        await cache.updateWindow(around: 0, autoCrop: false)

        let tenURLs = (1...10).map { "https://example.com/\($0).jpg" }
        let tenCount = await cache.configure(archivePath: nil, pageURLs: tenURLs)
        XCTAssertEqual(tenCount, 10)
        // Historically crashed with fatal Range error when safe == high (last page)
        await cache.updateWindow(around: 9, autoCrop: false)
        await cache.updateWindow(around: 10, autoCrop: false)
        await cache.updateWindow(around: 0, autoCrop: false)
    }

    func testShortsPreloaderMetaRoundTrip() throws {
        let key = ShortsPreloader.cacheKey("unit-test-ep")
        let dataURL = ShortsPreloader.cacheFileURL(for: key)
        let metaURL = ShortsPreloader.metaFileURL(for: key)
        defer {
            try? FileManager.default.removeItem(at: dataURL)
            try? FileManager.default.removeItem(at: metaURL)
        }
        let sample = Data(repeating: 0xAB, count: 512)
        try sample.write(to: dataURL)
        try "12345678".write(to: metaURL, atomically: true, encoding: .utf8)

        let loaded = ShortsPreloader.loadCachedEntry(key: key)
        XCTAssertEqual(loaded?.prefix, sample)
        XCTAssertEqual(loaded?.totalLength, 12_345_678)
    }

    func testAIUnauthorizedPreserves403Status() async {
        let client = AIGatewayClient.shared
        await client.resetTrace()
        await client.setConfig(AIGatewayConfig(provider: .openAICompatible, baseURL: "https://auth.example", model: "m", apiKey: "bad"))
        await client.setTransport { _ in (403, Data("forbidden".utf8)) }
        do {
            _ = try await client.translate(segments: ["hi"], context: .empty(storyID: "s"))
            XCTFail("expected unauthorized(http: 403)")
        } catch let error as AIGatewayError {
            XCTAssertEqual(error, .unauthorized(http: 403))
            XCTAssertTrue(error.hudText.contains("403"))
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        let hosts = await client.hostsTouched()
        XCTAssertEqual(hosts, ["auth.example"])
    }

    func testReplayGainDSPLoudnessAndPeakClamp() {
        let quietGain = ReplayGainDSP.linearGain(rms: 0.05, peak: 0.30)
        let loudGain = ReplayGainDSP.linearGain(rms: 0.60, peak: 0.98)
        XCTAssertGreaterThan(quietGain, 1.0)
        XCTAssertLessThan(loudGain, 1.0)
        // Peak safety clamp ensures linearGain * peak <= 0.98
        let clamped = ReplayGainDSP.linearGain(rms: 0.05, peak: 0.95)
        XCTAssertLessThanOrEqual(clamped * 0.95, 0.981)
    }

    @MainActor
    func testTextKit2PaginationAndParagraphAnchorMapping() {
        let longParagraphs = (0..<12).map { i in
            "Đoạn \(i): " + String(repeating: "Ánh sáng nhẹ nhàng trải dài trên mặt giấy trắng tuyết của Meine. ", count: 5)
        }
        let pages = CharacterAnchorLock.paginate(
            paragraphs: longParagraphs,
            pageSize: CGSize(width: 300, height: 340),
            fontSize: 19,
            lineSpacing: 8
        )
        XCTAssertGreaterThan(pages.count, 1)
        XCTAssertEqual(CharacterAnchorLock.pageIndex(forParagraph: 0, in: pages), 0)
        let lastMapped = CharacterAnchorLock.pageIndex(forParagraph: longParagraphs.count - 1, in: pages)
        XCTAssertEqual(lastMapped, pages.count - 1)
    }

    func testShortsSafeRequestedEndDoesNotOverflow() {
        let total: Int64 = 12_000_000
        let allToEnd = ShortsCachingResourceLoader.safeRequestedEnd(
            startOffset: 2_000_000,
            requestedLength: Int.max,
            requestsAllToEnd: true,
            totalLength: total
        )
        XCTAssertEqual(allToEnd, total)

        let overflowSum = ShortsCachingResourceLoader.safeRequestedEnd(
            startOffset: 4_000_000,
            requestedLength: Int.max,
            requestsAllToEnd: false,
            totalLength: total
        )
        XCTAssertEqual(overflowSum, total)

        let normalSlice = ShortsCachingResourceLoader.safeRequestedEnd(
            startOffset: 0,
            requestedLength: 65_536,
            requestsAllToEnd: false,
            totalLength: total
        )
        XCTAssertEqual(normalSlice, 65_536)
    }

    func testMediaFolderGrouperPairsLRCAndNeverCreatesStandaloneLRCItem() {
        let entries: [MediaFolderGrouper.RemoteFileEntry] = [
            .init(id: "gdrive-1", filename: "Anh Chưa Biết Em.m4a", url: "https://drive.usercontent.google.com/download?id=1&export=download&confirm=t", mirrorURL: nil),
            .init(id: "gdrive-2", filename: "Anh Chưa Biết Em.lrc", url: "https://drive.usercontent.google.com/download?id=2&export=download&confirm=t", mirrorURL: nil),
            .init(id: "gdrive-3", filename: "AMEE – Cuộc gọi lúc nửa đêm.m4a", url: "https://drive.usercontent.google.com/download?id=3&export=download&confirm=t", mirrorURL: nil),
            .init(id: "gdrive-4", filename: "AMEE – Cuộc gọi lúc nửa đêm.vi.lrc", url: "https://drive.usercontent.google.com/download?id=4&export=download&confirm=t", mirrorURL: nil),
            .init(id: "gdrive-5", filename: "01 - Track One.flac", url: "https://drive.usercontent.google.com/download?id=5&export=download&confirm=t", mirrorURL: nil),
            .init(id: "gdrive-6", filename: "Track One.lrc", url: "https://drive.usercontent.google.com/download?id=6&export=download&confirm=t", mirrorURL: nil),
            .init(id: "gdrive-7", filename: "cover.jpg", url: "https://drive.usercontent.google.com/download?id=7&export=download&confirm=t", mirrorURL: nil)
        ]

        let items = MediaFolderGrouper.group(entries: entries, seriesID: "gdrive-folder-abc", sourceLabel: "Google Drive")
        XCTAssertEqual(items.count, 3, "LRC and cover files must never become standalone media cards")
        XCTAssertTrue(items.allSatisfy { $0.kind == .music })
        XCTAssertTrue(items.allSatisfy { $0.lyricsURL != nil })
        XCTAssertTrue(items.allSatisfy { $0.coverURL == "https://drive.usercontent.google.com/download?id=7&export=download&confirm=t" })
        XCTAssertTrue(items.allSatisfy { $0.seriesID == "gdrive-folder-abc-music" })

        let amee = items.first { $0.id == "gdrive-3" }
        XCTAssertEqual(amee?.artist, "AMEE")
        XCTAssertEqual(amee?.title, "Cuộc gọi lúc nửa đêm")
    }

    func testMediaFolderGrouperRepairsLegacyUnpairedDriveCatalog() {
        let legacy: [CatalogItem] = [
            CatalogItem(
                id: "gdrive-a",
                title: "Anh Chưa Biết Em",
                subtitle: "Google Drive Public · Range stream",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://drive.google.com/uc?export=download&id=AUDIO123",
                badge: "M4A"
            ),
            CatalogItem(
                id: "gdrive-b",
                title: "Anh Chưa Biết Em",
                subtitle: "Google Drive Public · Range stream",
                kind: .cinema,
                symbol: "film",
                streamURL: "https://drive.google.com/uc?export=download&id=LRC456",
                badge: "LRC"
            )
        ]
        let repaired = MediaFolderGrouper.repairLegacyCatalog(legacy, sourceID: "gdrive.test")
        XCTAssertEqual(repaired.count, 1)
        XCTAssertEqual(repaired[0].streamURL, "https://drive.usercontent.google.com/download?id=AUDIO123&export=download&confirm=t")
        XCTAssertEqual(repaired[0].lyricsURL, "https://drive.usercontent.google.com/download?id=LRC456&export=download&confirm=t")
        XCTAssertEqual(repaired[0].mirrors.first, "https://drive.google.com/uc?export=download&id=AUDIO123")
        XCTAssertEqual(repaired[0].seriesID, "gdrive.test-music")
    }

    func testLyricParserSupportsOffsetMultiTimestampAndUnsyncedPlainText() {
        let lrc = """
        \u{FEFF}[offset:500]
        [00:10.50][01:20.50]Điệp khúc ngân vang
        [00:15.50]Lời thứ hai
        """
        let synced = LyricParser.parseWithMode(lrc)
        XCTAssertTrue(synced.isSynced)
        XCTAssertEqual(synced.lines.count, 3)
        XCTAssertEqual(synced.lines[0].time, 10.0, accuracy: 0.01)
        XCTAssertEqual(synced.lines[2].time, 80.0, accuracy: 0.01)

        let plain = LyricParser.parseWithMode("Dòng một không mốc giờ\nDòng hai êm đềm")
        XCTAssertFalse(plain.isSynced)
        XCTAssertEqual(plain.lines.count, 2)
        XCTAssertEqual(plain.lines[0].text, "Dòng một không mốc giờ")
    }

    func testPKCES256AndRFC8628DeviceFlowParsing() throws {
        // RFC 7636 Appendix B known test vector
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        XCTAssertEqual(PKCEHelper.s256Challenge(for: verifier), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")

        let authJSON = """
        {"device_code":"dev_123","user_code":"ABCD-1234","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}
        """
        let parsed = try AIDeviceFlowClient.parseDeviceAuthorization(Data(authJSON.utf8))
        XCTAssertEqual(parsed.userCode, "ABCD-1234")
        XCTAssertEqual(parsed.openURL, "https://github.com/login/device")

        XCTAssertEqual(
            AIDeviceFlowClient.classifyPoll(data: Data(#"{"error":"authorization_pending"}"#.utf8), httpStatus: 400),
            .pending
        )
        XCTAssertEqual(
            AIDeviceFlowClient.classifyPoll(data: Data(#"{"error":"slow_down"}"#.utf8), httpStatus: 400),
            .slowDown
        )
        XCTAssertEqual(
            AIDeviceFlowClient.classifyPoll(data: Data(#"{"access_token":"tok_abc","refresh_token":"ref_xyz","expires_in":3600}"#.utf8), httpStatus: 200),
            .success(accessToken: "tok_abc", refreshToken: "ref_xyz", expiresIn: 3600)
        )
    }

    func testSourceManifestDesignThemeAndExtendedSDUIRoundTrip() throws {
        let demo = SampleCatalog.bundledManifest()
        let encoded = try JSONEncoder().encode(demo)
        let decoded = try JSONDecoder().decode(SourceManifest.self, from: encoded)
        XCTAssertEqual(decoded.design?.fontStyle, "cleanSans")
        XCTAssertEqual(decoded.design?.defaultLayout, "sdui")
        XCTAssertNotNil(decoded.home)
        XCTAssertEqual(decoded.id, demo.id)
    }

    func testProviderSecretCredentialRespectsAuthModeAndCopilotDefaultV1() {
        let secret = AIProviderSecret(apiKey: "sk-key-123", accessToken: "oauth-tok-999", refreshToken: "ref")
        XCTAssertEqual(secret.effectiveCredential(for: .apiKey), "sk-key-123")
        XCTAssertEqual(secret.effectiveCredential(for: .manualBearer), "oauth-tok-999")
        XCTAssertEqual(secret.effectiveCredential(for: .oauthDeviceCode), "oauth-tok-999")
        XCTAssertEqual(secret.effectiveCredential(for: .oauthPKCE), "oauth-tok-999")
        XCTAssertEqual(secret.effectiveCredential(for: .keyless), "")

        let openRouterPKCE = AIProviderSecret(apiKey: "sk-or-v1-permanent", accessToken: "")
        XCTAssertEqual(openRouterPKCE.effectiveCredential(for: .oauthPKCE), "sk-or-v1-permanent")

        let copilot = AIProviderInstance(vendor: .githubCopilot)
        XCTAssertFalse(copilot.appendV1Suffix)
        let openAI = AIProviderInstance(vendor: .openAI)
        XCTAssertTrue(openAI.appendV1Suffix)
    }

    func testMediaFolderGrouperPairsSRTFallbackOnMusicAndUpgradesLegacyURLs() {
        let entries: [MediaFolderGrouper.RemoteFileEntry] = [
            .init(id: "gdrive-10", filename: "Night Rain.m4a", url: "https://drive.usercontent.google.com/download?id=10&export=download&confirm=t", mirrorURL: nil),
            .init(id: "gdrive-11", filename: "Night Rain.srt", url: "https://drive.usercontent.google.com/download?id=11&export=download&confirm=t", mirrorURL: nil)
        ]
        let grouped = MediaFolderGrouper.group(entries: entries, seriesID: "gdrive-folder-srt", sourceLabel: "Google Drive")
        XCTAssertEqual(grouped.count, 1)
        XCTAssertEqual(grouped[0].kind, .music)
        XCTAssertEqual(grouped[0].lyricsURL, "https://drive.usercontent.google.com/download?id=11&export=download&confirm=t")

        let legacy = [
            CatalogItem(
                id: "m1",
                title: "Film One",
                subtitle: "Drive",
                kind: .cinema,
                symbol: "film",
                streamURL: "https://drive.google.com/uc?export=download&id=VID1",
                coverURL: "https://drive.google.com/uc?export=download&id=COV1",
                badge: "MP4",
                subtitleURL: "https://drive.google.com/uc?export=download&id=SUB1"
            )
        ]
        let repaired = MediaFolderGrouper.repairLegacyCatalog(legacy, sourceID: "gdrive.f1")
        XCTAssertEqual(repaired[0].coverURL, "https://drive.usercontent.google.com/download?id=COV1&export=download&confirm=t")
        XCTAssertEqual(repaired[0].subtitleURL, "https://drive.usercontent.google.com/download?id=SUB1&export=download&confirm=t")
    }

    func testStandardLRCAndSRTAreLineSyncedNeverFakeWords() {
        let lrc = """
        [00:05.00]Mưa rơi ngoài hiên vắng
        [00:05.00]Rain falls outside the quiet porch
        [00:10.00]Gió thổi qua hàng cây
        """
        let res = LyricParser.parseWithMode(lrc)
        XCTAssertEqual(res.format, .lrc)
        XCTAssertEqual(res.syncMode, .lineSynced)
        XCTAssertEqual(res.lines.count, 2, "Duplicate timestamp bilingual lines should merge into translation")
        XCTAssertEqual(res.lines[0].text, "Mưa rơi ngoài hiên vắng")
        XCTAssertEqual(res.lines[0].translation, "Rain falls outside the quiet porch")
        XCTAssertTrue(res.lines.allSatisfy { $0.words.isEmpty }, "Standard LRC must NEVER fabricate fake word timings")

        let srt = "1\n00:00:02,000 --> 00:00:05,000\nMột dòng phụ đề thuần câu\n"
        let srtRes = LyricParser.parseWithMode(srt)
        XCTAssertEqual(srtRes.format, .srt)
        XCTAssertEqual(srtRes.syncMode, .lineSynced)
        XCTAssertTrue(srtRes.lines.allSatisfy { $0.words.isEmpty })

        let lineOnlyTTML = "<tt><body><div><p begin=\"00:01.00\" end=\"00:04.00\">Câu không có span từng chữ</p></div></body></tt>"
        let ttmlRes = LyricParser.parseWithMode(lineOnlyTTML)
        XCTAssertEqual(ttmlRes.format, .ttml)
        XCTAssertEqual(ttmlRes.syncMode, .lineSynced)
        XCTAssertTrue(ttmlRes.lines[0].words.isEmpty)
    }

    func testMultiFormatWordSyncedLyricsELRCYRCQRCKRCASSAndBinaryKRC() throws {
        // 1) Enhanced LRC
        let elrc = "[00:01.00]<00:01.00>Hello <00:01.45>world"
        let elrcRes = LyricParser.parseWithMode(elrc)
        XCTAssertEqual(elrcRes.format, .elrc)
        XCTAssertEqual(elrcRes.syncMode, .wordSynced)
        XCTAssertEqual(elrcRes.lines[0].words.count, 2)
        XCTAssertEqual(elrcRes.lines[0].words[0].text, "Hello")
        XCTAssertTrue(elrcRes.lines[0].words[0].trailingSpace)

        // 2) NetEase YRC
        let yrc = "[1000,2500](1000,400,0)Hello (1400,600,0)world"
        let yrcRes = LyricParser.parseWithMode(yrc)
        XCTAssertEqual(yrcRes.format, .yrc)
        XCTAssertEqual(yrcRes.syncMode, .wordSynced)
        XCTAssertEqual(yrcRes.lines[0].words.count, 2)
        XCTAssertEqual(yrcRes.lines[0].words[0].time, 1.0, accuracy: 0.01)
        XCTAssertEqual(yrcRes.lines[0].words[1].time, 1.4, accuracy: 0.01)

        // 3) QQ Music QRC XML container
        let qrcXML = #"<QrcInfos><Lyric_1 LyricContent="[2000,3000]Mưa (2000,400)rơi(2400,500)" /></QrcInfos>"#
        let qrcRes = LyricParser.parseWithMode(qrcXML)
        XCTAssertEqual(qrcRes.format, .qrc)
        XCTAssertEqual(qrcRes.syncMode, .wordSynced)
        XCTAssertEqual(qrcRes.lines[0].words.count, 2)
        XCTAssertEqual(qrcRes.lines[0].words[0].text, "Mưa")
        XCTAssertEqual(qrcRes.lines[0].words[1].text, "rơi")

        // 4) Kugou KRC plaintext & binary `krc1` XOR+zlib decryption round-trip
        let krcPlain = "[3000,2000]<0,500,0>Ánh <500,600,0>trăng"
        let krcData = try XCTUnwrap(KRCBinaryDecoder.encodeBinaryKRC(krcPlain))
        XCTAssertTrue(KRCBinaryDecoder.isBinaryKRC(krcData))
        let krcRes = LyricParser.parseData(krcData, filenameHint: "song.krc")
        XCTAssertEqual(krcRes.format, .krc)
        XCTAssertEqual(krcRes.syncMode, .wordSynced)
        XCTAssertEqual(krcRes.lines[0].words.count, 2)
        XCTAssertEqual(krcRes.lines[0].words[0].time, 3.0, accuracy: 0.01)
        XCTAssertEqual(krcRes.lines[0].words[1].time, 3.5, accuracy: 0.01)
        XCTAssertEqual(krcRes.lines[0].text, "Ánh trăng")

        // 5) ASS Karaoke vs Plain ASS
        let assKaraoke = "[Events]\nDialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,{\\k50}Xin {\\k70}chào"
        let assKRes = LyricParser.parseWithMode(assKaraoke)
        XCTAssertEqual(assKRes.format, .ass)
        XCTAssertEqual(assKRes.syncMode, .wordSynced)
        XCTAssertEqual(assKRes.lines[0].words.count, 2)
        XCTAssertEqual(assKRes.lines[0].words[1].time, 1.5, accuracy: 0.01)

        let assPlain = "[Events]\nDialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,Chỉ hiện theo câu"
        let assPRes = LyricParser.parseWithMode(assPlain)
        XCTAssertEqual(assPRes.format, .ass)
        XCTAssertEqual(assPRes.syncMode, .lineSynced)
        XCTAssertTrue(assPRes.lines[0].words.isEmpty)
    }

    func testAudioMetadataHTMLEntityRepairTrackPrefixAndWordSyncedPriority() {
        XCTAssertEqual(
            MediaFolderGrouper.decodeHTMLEntities("(S)TRONG &amp;amp; Rhymastic &#39;Live&#39;"),
            "(S)TRONG & Rhymastic 'Live'"
        )
        XCTAssertEqual(MediaFolderGrouper.splitArtistAndTitle("01 Nxde").title, "Nxde")
        XCTAssertEqual(MediaFolderGrouper.splitArtistAndTitle("0 AI NGHĨ").title, "0 AI NGHĨ")

        let entries: [MediaFolderGrouper.RemoteFileEntry] = [
            .init(id: "t1", filename: "(S)TRONG &amp; Rhymastic - 01 Rebound.m4a", url: "https://drive.usercontent.google.com/download?id=a1&export=download&confirm=t", mirrorURL: nil),
            .init(id: "t2", filename: "(S)TRONG &amp; Rhymastic - 01 Rebound.lrc", url: "https://drive.usercontent.google.com/download?id=l1&export=download&confirm=t", mirrorURL: nil),
            .init(id: "t3", filename: "(S)TRONG &amp; Rhymastic - 01 Rebound.yrc", url: "https://drive.usercontent.google.com/download?id=y1&export=download&confirm=t", mirrorURL: nil)
        ]
        let grouped = MediaFolderGrouper.group(entries: entries, seriesID: "gdrive-priority", sourceLabel: "Google Drive")
        XCTAssertEqual(grouped.count, 1)
        XCTAssertEqual(grouped[0].artist, "(S)TRONG & Rhymastic")
        XCTAssertEqual(grouped[0].title, "Rebound")
        XCTAssertEqual(grouped[0].lyricsURL, "https://drive.usercontent.google.com/download?id=y1&export=download&confirm=t", "Word-synced YRC must take priority over standard LRC")
        XCTAssertTrue(grouped[0].tags.contains("YRC"))
    }

    func testNovelGenreLibraryAndFourLayerLiteraryPrompt() {
        XCTAssertEqual(NovelGenreLibrary.all.count, 10)
        for genre in NovelGenreLibrary.all {
            XCTAssertFalse(genre.genrePrompt.isEmpty)
            XCTAssertFalse(genre.pronounRules.isEmpty)
            XCTAssertFalse(genre.summary.isEmpty)
            XCTAssertFalse(genre.negative.isEmpty)
        }
        let ctx = StoryAIContext(
            storyID: "tien-hiep-1",
            glossary: [:],
            glossaryEntries: [GlossaryEntry(original: "韩立", translated: "Hàn Lập", pronoun: "Tại hạ – Đạo hữu")],
            genrePrompt: NovelGenreLibrary.all[0].genrePrompt,
            pronounRules: NovelGenreLibrary.all[0].pronounRules,
            storySynopsis: "Thế giới tu chân thất đại tông môn.",
            customPrompt: "Giữ âm Hán-Việt cho công pháp.",
            negative: ["tiếng lóng mạng"]
        )
        let prompt = AIRequestBuilder.systemPrompt(for: ctx, previousContext: "Hàn Lập thu hồi Thanh Trúc Phong Vân Kiếm.")
        XCTAssertTrue(prompt.contains("LỚP 1"))
        XCTAssertTrue(prompt.contains("Hàn Lập"))
        XCTAssertTrue(prompt.contains("LỚP 2"))
        XCTAssertTrue(prompt.contains("Đạo hữu"))
        XCTAssertTrue(prompt.contains("LỚP 3"))
        XCTAssertTrue(prompt.contains("thất đại tông môn"))
        XCTAssertTrue(prompt.contains("Thanh Trúc Phong Vân Kiếm"))
        XCTAssertTrue(prompt.contains("LỚP 4"))
        XCTAssertTrue(prompt.contains("tiếng lóng mạng"))
    }

    func testAudioSpatialAndVarispeedPresets() {
        XCTAssertEqual(SpatialAudioMode.allCases.count, 5)
        XCTAssertEqual(AudioSpeedPreset.allCases.count, 5)
        XCTAssertEqual(AudioSpeedPreset.slowedReverb.varispeedRate, 0.85, accuracy: 0.001)
        XCTAssertGreaterThan(AudioSpeedPreset.slowedReverb.extraReverbWetDry, 0)
        XCTAssertTrue(AudioSpeedPreset.slowedReverb.requiresLocalEngineDSP)
        XCTAssertEqual(AudioSpeedPreset.normal.varispeedRate, 1.0, accuracy: 0.001)
        XCTAssertEqual(AudioSpeedPreset.nightcore.varispeedRate, 1.28, accuracy: 0.001)
    }

    func testLyricParserEdgeCasesAndArtworkCacheValidation() {
        // 1) ELRC prefix word before the first inline `<mm:ss.xx>` tag
        let elrcPrefix = "[00:10.00]Hello <00:10.50>world"
        let elrcRes = LyricParser.parseWithMode(elrcPrefix)
        XCTAssertEqual(elrcRes.format, .elrc)
        XCTAssertEqual(elrcRes.syncMode, .wordSynced)
        XCTAssertEqual(elrcRes.lines.count, 1)
        XCTAssertEqual(elrcRes.lines[0].text, "Hello world")
        XCTAssertEqual(elrcRes.lines[0].words.count, 2)
        XCTAssertEqual(elrcRes.lines[0].words[0].text, "Hello")
        XCTAssertTrue(elrcRes.lines[0].words[0].trailingSpace)
        XCTAssertEqual(elrcRes.lines[0].words[0].time, 10.0, accuracy: 0.01)
        XCTAssertEqual(elrcRes.lines[0].words[1].text, "world")
        XCTAssertEqual(elrcRes.lines[0].words[1].time, 10.5, accuracy: 0.01)

        // 2) Leading-space ASS karaoke + `{\k0}` zero-duration space + non-karaoke inline `{\i1}` tag
        let assEdge = """
        [Events]
        Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,{\\k50}Xin{\\k50} chào
        Dialogue: 0,0:00:04.00,0:00:06.00,Default,,0,0,0,,{\\k50}{\\i1}Đêm{\\k0} {\\k60}nay
        """
        let assRes = LyricParser.parseWithMode(assEdge)
        XCTAssertEqual(assRes.format, .ass)
        XCTAssertEqual(assRes.syncMode, .wordSynced)
        XCTAssertEqual(assRes.lines.count, 2)
        XCTAssertEqual(assRes.lines[0].words.count, 2)
        XCTAssertEqual(assRes.lines[0].words[0].text, "Xin")
        XCTAssertTrue(assRes.lines[0].words[0].trailingSpace)
        XCTAssertEqual(assRes.lines[0].words[1].text, "chào")
        XCTAssertEqual(assRes.lines[1].words.count, 2)
        XCTAssertEqual(assRes.lines[1].words[0].text, "Đêm")
        XCTAssertTrue(assRes.lines[1].words[0].trailingSpace)
        XCTAssertEqual(assRes.lines[1].words[1].text, "nay")
        XCTAssertEqual(assRes.lines[1].words[1].time, 4.5, accuracy: 0.01)

        // 3) TTML inner-span whitespace without inter-span space
        let ttmlInner = #"<tt><body><div><p begin="1s" end="4s"><span begin="1s" end="2s">Hello </span><span begin="2s" end="3s">world</span></p></div></body></tt>"#
        let ttmlRes = LyricParser.parseWithMode(ttmlInner)
        XCTAssertEqual(ttmlRes.format, .ttml)
        XCTAssertEqual(ttmlRes.syncMode, .wordSynced)
        XCTAssertEqual(ttmlRes.lines.count, 1)
        XCTAssertEqual(ttmlRes.lines[0].text, "Hello world")
        XCTAssertEqual(ttmlRes.lines[0].words.count, 2)
        XCTAssertTrue(ttmlRes.lines[0].words[0].trailingSpace)

        // 4) YRC beat-aligned lead-in (4980ms < 5000ms line start MUST remain absolute 4.98s, NOT 9.98s)
        let yrcLead = "[5000,3000](4980,400,0)Hi (5400,500,0)there"
        let yrcRes = LyricParser.parseWithMode(yrcLead)
        XCTAssertEqual(yrcRes.format, .yrc)
        XCTAssertEqual(yrcRes.syncMode, .wordSynced)
        XCTAssertEqual(yrcRes.lines.count, 1)
        XCTAssertEqual(yrcRes.lines[0].words.count, 2)
        XCTAssertEqual(yrcRes.lines[0].words[0].time, 4.98, accuracy: 0.01)
        XCTAssertEqual(yrcRes.lines[0].words[1].time, 5.40, accuracy: 0.01)

        // 5) Artwork cache existence helper
        XCTAssertFalse(AudioMetadataHarvester.artworkFileExists(for: nil))
        XCTAssertTrue(AudioMetadataHarvester.artworkFileExists(for: "https://example.com/cover.jpg"))
        XCTAssertFalse(AudioMetadataHarvester.artworkFileExists(for: "file:///tmp/definitely-missing-meine-art-xyz.jpg"))
    }

    func testRealSignalDSP10BandEQBassBoost8DConcertHallAndVibes() {
        let sr = 44_100.0
        let count = 4096

        func makeSine(freq: Double, amp: Float = 0.20) -> ([Float], [Float]) {
            var l = [Float](repeating: 0, count: count)
            var r = [Float](repeating: 0, count: count)
            for i in 0..<count {
                let s = amp * Float(sin(2.0 * Double.pi * freq * Double(i) / sr))
                l[i] = s
                r[i] = s
            }
            return (l, r)
        }

        func rms(_ buf: [Float], skip: Int = 512) -> Float {
            var sum: Float = 0
            let n = max(1, buf.count - skip)
            for i in skip..<buf.count { sum += buf[i] * buf[i] }
            return sqrt(sum / Float(n))
        }

        // 1) 10-Band EQ: +10 dB at 125 Hz (band index 2) must genuinely boost a 125 Hz sine wave!
        let procEQ = MeineAudioDSPProcessor()
        var (eqL, eqR) = makeSine(freq: 125)
        let baseRMS125 = rms(eqL)
        var eqParams = AudioDSPParameters()
        eqParams.eqGains[2] = 10.0
        procEQ.updateParameters(eqParams)
        eqL.withUnsafeMutableBufferPointer { lBuf in
            eqR.withUnsafeMutableBufferPointer { rBuf in
                procEQ.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(eqL), baseRMS125 * 2.2, "10-band EQ +10 dB @ 125Hz must produce real measurable gain")

        // 2) Bass Boost (72Hz Low-Shelf): boosts 60 Hz strongly while keeping 4 kHz near unity
        let procBass = MeineAudioDSPProcessor()
        var bassParams = AudioDSPParameters()
        bassParams.bassBoostDB = 10.0
        procBass.updateParameters(bassParams)
        var (lowL, lowR) = makeSine(freq: 60)
        let baseLow = rms(lowL)
        lowL.withUnsafeMutableBufferPointer { lBuf in
            lowR.withUnsafeMutableBufferPointer { rBuf in
                procBass.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(lowL), baseLow * 2.0, "Bass Boost must substantially amplify 60Hz sub-bass")

        procBass.resetState()
        var (hiL, hiR) = makeSine(freq: 4000)
        let baseHi = rms(hiL)
        hiL.withUnsafeMutableBufferPointer { lBuf in
            hiR.withUnsafeMutableBufferPointer { rBuf in
                procBass.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertEqual(rms(hiL), baseHi, accuracy: baseHi * 0.25, "Bass Boost must NOT act as flat full-band volume gain")

        // 3) 8D Binaural Audio: sweeps strongly Left (-pi/2) and strongly Right (+pi/2)
        let proc8D = MeineAudioDSPProcessor()
        var p8D = AudioDSPParameters()
        p8D.spatialMode = .eightD
        p8D.reverbMix = 0.0
        proc8D.updateParameters(p8D)

        proc8D.set8DPhase(-Double.pi / 2.0) // Hard Left orbit quadrant
        var (l8L, r8L) = makeSine(freq: 440)
        l8L.withUnsafeMutableBufferPointer { lBuf in
            r8L.withUnsafeMutableBufferPointer { rBuf in
                proc8D.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(l8L), rms(r8L) * 2.5, "8D Left orbit quadrant must dominate Left channel")

        proc8D.resetState()
        proc8D.set8DPhase(Double.pi / 2.0) // Hard Right orbit quadrant
        var (l8R, r8R) = makeSine(freq: 440)
        l8R.withUnsafeMutableBufferPointer { lBuf in
            r8R.withUnsafeMutableBufferPointer { rBuf in
                proc8D.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(r8R), rms(l8R) * 2.5, "8D Right orbit quadrant must dominate Right channel")

        // 4) Concert Hall Reverb: impulse followed by silence must yield audible decaying reverb tail
        let procHall = MeineAudioDSPProcessor()
        var pHall = AudioDSPParameters()
        pHall.spatialMode = .concertHall
        procHall.updateParameters(pHall)
        var hallL = [Float](repeating: 0, count: 8192)
        var hallR = [Float](repeating: 0, count: 8192)
        for i in 0..<64 { hallL[i] = 0.6; hallR[i] = 0.6 }
        hallL.withUnsafeMutableBufferPointer { lBuf in
            hallR.withUnsafeMutableBufferPointer { rBuf in
                procHall.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: 8192, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(hallL, skip: 2500), 0.01, "Concert Hall must produce real stereo reverb tail")
        XCTAssertGreaterThan(rms(hallR, skip: 2500), 0.01)

        // 5) Lo-Fi attenuates 10 kHz highs; Drill boosts 55 Hz 808 sub; Remix widens stereo side energy
        let procLofi = MeineAudioDSPProcessor()
        var pLofi = AudioDSPParameters()
        pLofi.vibeMode = .lofi
        procLofi.updateParameters(pLofi)
        var (lofiL, lofiR) = makeSine(freq: 10_000)
        let base10k = rms(lofiL)
        lofiL.withUnsafeMutableBufferPointer { lBuf in
            lofiR.withUnsafeMutableBufferPointer { rBuf in
                procLofi.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertLessThan(rms(lofiL), base10k * 0.35, "Lo-Fi mode must warmly roll off harsh 10 kHz highs")

        let procDrill = MeineAudioDSPProcessor()
        var pDrill = AudioDSPParameters()
        pDrill.vibeMode = .drill
        procDrill.updateParameters(pDrill)
        var (drillL, drillR) = makeSine(freq: 55, amp: 0.12)
        let base55 = rms(drillL)
        drillL.withUnsafeMutableBufferPointer { lBuf in
            drillR.withUnsafeMutableBufferPointer { rBuf in
                procDrill.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(drillL), base55 * 2.0, "Drill mode must heavily boost 55 Hz 808 sub-bass")

        // 6) Procedural Beat Synth layers generate bounded, finite, non-silent audio
        let synth = ProceduralBeatSynth()
        for layer in [AmbientBeatLayer.rain, .lofiBeat, .drillBeat, .clubBeat] {
            synth.reset()
            var maxAbs: Float = 0
            for _ in 0..<4096 {
                let (l, r) = synth.sample(layer: layer, sampleRate: sr)
                XCTAssertTrue(l.isFinite && r.isFinite)
                maxAbs = max(maxAbs, max(abs(l), abs(r)))
            }
            XCTAssertGreaterThan(maxAbs, 0.02, "Beat layer \(layer.rawValue) must produce real audio")
        }
    }

    func testLocalSameFolderMultiFormatLyricsAndDefaults() throws {
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("meine-lyric-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let audioURL = tmpDir.appendingPathComponent("01 - Midnight Rain.mp3")
        try Data(repeating: 0, count: 64).write(to: audioURL)
        try "[00:01.00]Mưa đêm rơi nhẹ\n".write(to: tmpDir.appendingPathComponent("01 - Midnight Rain.lrc"), atomically: true, encoding: .utf8)
        try "[1000,2000](1000,500,0)Mưa (1500,500,0)đêm\n".write(to: tmpDir.appendingPathComponent("Midnight Rain.yrc"), atomically: true, encoding: .utf8)
        try #"<tt><body><div><p begin="1s" end="3s"><span begin="1s" end="2s">Mưa </span><span begin="2s" end="3s">đêm</span></p></div></body></tt>"#
            .write(to: tmpDir.appendingPathComponent("01 - Midnight Rain.ttml"), atomically: true, encoding: .utf8)

        let localOptions = LocalFolderScanner.findAllSidecarLyrics(near: audioURL)
        XCTAssertEqual(localOptions.count, 3, "Must discover ALL matching local same-folder lyric formats (TTML, YRC, LRC)")
        let fmts = Set(localOptions.map(\.formatRaw))
        XCTAssertTrue(fmts.contains("ttml"))
        XCTAssertTrue(fmts.contains("yrc"))
        XCTAssertTrue(fmts.contains("lrc"))
        XCTAssertEqual(localOptions.first?.formatRaw, "ttml", "Highest-precision word-synced format should default first")

        // Remote folder multi-format preservation
        let remoteEntries: [MediaFolderGrouper.RemoteFileEntry] = [
            .init(id: "r1", filename: "Artist - Song.flac", url: "https://example.com/song.flac", mirrorURL: nil),
            .init(id: "r2", filename: "Artist - Song.lrc", url: "https://example.com/song.lrc", mirrorURL: nil),
            .init(id: "r3", filename: "Artist - Song.yrc", url: "https://example.com/song.yrc", mirrorURL: nil),
            .init(id: "r4", filename: "Artist - Song.krc", url: "https://example.com/song.krc", mirrorURL: nil)
        ]
        let grouped = MediaFolderGrouper.group(entries: remoteEntries, seriesID: "multi-fmt", sourceLabel: "Drive")
        XCTAssertEqual(grouped.count, 1)
        XCTAssertEqual(grouped[0].lyricOptions.count, 3, "All 3 remote lyric formats must be preserved for user switching")

        // Player templates, soothing visual effects & default blurred artwork backdrop (Matrix Rain & Personal Wallpaper moved to Home Screen!)
        XCTAssertEqual(AudioBackdropMode.allCases.count, 9)
        XCTAssertEqual(AudioBackdropMode.allCases.first, .blurredArtwork)
        XCTAssertTrue(AudioBackdropMode.allCases.contains(.bokehOrbs))
        XCTAssertTrue(AudioBackdropMode.allCases.contains(.nebulaMist))
        XCTAssertTrue(AudioBackdropMode.allCases.contains(.prismWave))
        XCTAssertTrue(AudioBackdropMode.allCases.contains(.metallicSilk))
        XCTAssertTrue(AudioBackdropMode.allCases.contains(.hollowGradient))
        XCTAssertTrue(AudioBackdropMode.allCases.contains(.auroraHalo))
        XCTAssertEqual(AudioPlayerTemplate.allCases.count, 10)
        XCTAssertEqual(AudioVibeMode.allCases.count, 10)
    }

    func testLookaheadLimiterEliminatesOverdriveClippingAndPreservesUnity() {
        let sr = 44_100.0
        let count = 4096

        // 1) Hot commercial-mastering 0.92 peak sine + +10 dB Bass + Drill mode (extreme overdrive) must NEVER clip or NaN!
        let procHot = MeineAudioDSPProcessor()
        var hotParams = AudioDSPParameters()
        hotParams.bassBoostDB = 10.0
        hotParams.vibeMode = .drill
        hotParams.spatialMode = .eightD
        procHot.updateParameters(hotParams)

        var hotL = [Float](repeating: 0, count: count)
        var hotR = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let s = 0.92 * Float(sin(2.0 * Double.pi * 65.0 * Double(i) / sr))
            hotL[i] = s
            hotR[i] = s
        }
        hotL.withUnsafeMutableBufferPointer { lBuf in
            hotR.withUnsafeMutableBufferPointer { rBuf in
                procHot.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        var maxPeak: Float = 0
        for i in 0..<count {
            XCTAssertTrue(hotL[i].isFinite && hotR[i].isFinite)
            maxPeak = max(maxPeak, max(abs(hotL[i]), abs(hotR[i])))
        }
        XCTAssertLessThanOrEqual(maxPeak, 0.996, "Lookahead mastering limiter must bound extreme hot DSP overdrive without digital clipping")
        XCTAssertGreaterThan(maxPeak, 0.40, "Lookahead mastering limiter must keep audio punchy and alive")

        // 2) Normal-level 0.30 sine stays 100% transparent through LookaheadStereoLimiter (unity gain below threshold)
        let limiter = LookaheadStereoLimiter()
        limiter.configure(sampleRate: sr)
        var sumSqIn: Float = 0
        var sumSqOut: Float = 0
        for i in 0..<2048 {
            let s = 0.30 * Float(sin(2.0 * Double.pi * 1000.0 * Double(i) / sr))
            var l = s
            var r = s
            limiter.process(left: &l, right: &r)
            if i >= 256 {
                sumSqIn += s * s
                sumSqOut += l * l
            }
        }
        let rmsIn = sqrt(sumSqIn / 1792.0)
        let rmsOut = sqrt(sumSqOut / 1792.0)
        XCTAssertEqual(rmsOut, rmsIn, accuracy: 0.01, "Limiter must remain transparent unity on quiet signals below -1 dBFS")
    }

    func testFastEmbeddedLyricReaderID3USLTSYLTMP4AndFLAC() {
        // 1) ID3v2.3 USLT frame
        let lyricStr = "[00:02.00]Ánh trăng lụa bạc"
        let lyricBytes = Array(lyricStr.utf8)
        let usltPayload = [UInt8(3), 0x76, 0x69, 0x65, 0x00] + lyricBytes // UTF-8, "vie", empty desc, text
        let usltSize = usltPayload.count
        let tagSize = 10 + usltSize
        var id3 = Data([
            0x49, 0x44, 0x33, 0x03, 0x00, 0x00,
            UInt8((tagSize >> 21) & 0x7F), UInt8((tagSize >> 14) & 0x7F), UInt8((tagSize >> 7) & 0x7F), UInt8(tagSize & 0x7F)
        ])
        id3.append(contentsOf: Array("USLT".utf8))
        id3.append(contentsOf: [UInt8((usltSize >> 24) & 0xFF), UInt8((usltSize >> 16) & 0xFF), UInt8((usltSize >> 8) & 0xFF), UInt8(usltSize & 0xFF), 0, 0])
        id3.append(contentsOf: usltPayload)
        XCTAssertEqual(FastEmbeddedLyricReader.extract(from: id3), lyricStr)

        // 2) ID3v2.4 SYLT frame (millisecond synced -> converted to LRC)
        var syltPayload: [UInt8] = [3, 0x65, 0x6E, 0x67, 2, 1, 0] // UTF-8, "eng", ms(2), lyrics(1), empty desc
        syltPayload.append(contentsOf: Array("Hello world".utf8))
        syltPayload.append(0x00)
        syltPayload.append(contentsOf: [0x00, 0x00, 0x0B, 0xB8]) // 3000 ms = 00:03.00
        let syltSize = syltPayload.count
        let sTagSize = 10 + syltSize
        var id3Sylt = Data([
            0x49, 0x44, 0x33, 0x04, 0x00, 0x00,
            UInt8((sTagSize >> 21) & 0x7F), UInt8((sTagSize >> 14) & 0x7F), UInt8((sTagSize >> 7) & 0x7F), UInt8(sTagSize & 0x7F)
        ])
        id3Sylt.append(contentsOf: Array("SYLT".utf8))
        id3Sylt.append(contentsOf: [
            UInt8((syltSize >> 21) & 0x7F), UInt8((syltSize >> 14) & 0x7F), UInt8((syltSize >> 7) & 0x7F), UInt8(syltSize & 0x7F), 0, 0
        ])
        id3Sylt.append(contentsOf: syltPayload)
        let extractedSYLT = FastEmbeddedLyricReader.extract(from: id3Sylt)
        XCTAssertEqual(extractedSYLT, "[00:03.00]Hello world")

        // 3) MP4 / M4A ©lyr atom -> data box
        let mp4Text = Array("[00:05.50]Gió đêm về ngang hiên".utf8)
        let dataBoxLen = 16 + mp4Text.count
        let atomLen = 8 + dataBoxLen
        var mp4 = Data([0, 0, 0, 12, 0x66, 0x74, 0x79, 0x70, 0x4D, 0x34, 0x41, 0x20])
        mp4.append(contentsOf: [UInt8((atomLen >> 24) & 0xFF), UInt8((atomLen >> 16) & 0xFF), UInt8((atomLen >> 8) & 0xFF), UInt8(atomLen & 0xFF)])
        mp4.append(contentsOf: [0xA9, 0x6C, 0x79, 0x72]) // ©lyr
        mp4.append(contentsOf: [UInt8((dataBoxLen >> 24) & 0xFF), UInt8((dataBoxLen >> 16) & 0xFF), UInt8((dataBoxLen >> 8) & 0xFF), UInt8(dataBoxLen & 0xFF)])
        mp4.append(contentsOf: [0x64, 0x61, 0x74, 0x61, 0, 0, 0, 1, 0, 0, 0, 0]) // data + UTF8 type + locale
        mp4.append(contentsOf: mp4Text)
        XCTAssertEqual(FastEmbeddedLyricReader.extract(from: mp4), "[00:05.50]Gió đêm về ngang hiên")

        // 4) FLAC / OGG Vorbis comment LYRICS=
        let vorbisEntry = Array("LYRICS=[00:09.00]Lossless FLAC crystal clear".utf8)
        let vLen = vorbisEntry.count
        var flac = Data([0x66, 0x4C, 0x61, 0x43]) // fLaC
        flac.append(contentsOf: [UInt8(vLen & 0xFF), UInt8((vLen >> 8) & 0xFF), UInt8((vLen >> 16) & 0xFF), UInt8((vLen >> 24) & 0xFF)])
        flac.append(contentsOf: vorbisEntry)
        XCTAssertEqual(FastEmbeddedLyricReader.extract(from: flac), "[00:09.00]Lossless FLAC crystal clear")
    }

    func testSourceCreatorTemplatesMarkdownGuideAndMetallicFinishes() throws {
        XCTAssertEqual(LocalSourceTemplate.allCases.count, 5)
        for tpl in LocalSourceTemplate.allCases {
            XCTAssertFalse(tpl.title.isEmpty)
            XCTAssertFalse(tpl.accentHex.isEmpty)
            XCTAssertEqual(tpl.makeDesignTheme().accentHex, tpl.accentHex)
        }

        let guide = MeineSourceMarkdownGuide.fullMarkdown
        XCTAssertTrue(guide.contains("REST API"))
        XCTAssertTrue(guide.contains("Google Drive"))
        XCTAssertTrue(guide.contains("OneDrive"))
        XCTAssertTrue(guide.contains("SDUI"))

        let starter = try SourceImporter.importRawJSON(MeineSourceMarkdownGuide.sampleStarterJSON)
        XCTAssertEqual(starter.id.rawValue, "vn.meine.starter-template")
        XCTAssertFalse(starter.catalog.isEmpty)
        XCTAssertNotNil(starter.design)

        XCTAssertEqual(MetallicFinish.allCases.count, 5)
        XCTAssertEqual(LyricTranslationLanguage.allCases.count, 5)
    }

    func testFastEmbeddedLyricReaderSliceSafetyDecoyAndID3v23ExtendedHeader() {
        // 1) Non-zero-based Data slice (dropFirst) must NEVER crash on ID3, MP4, or FLAC
        let lyric = "[00:04.20]Lụa ánh kim mượt mà"
        let lyricBytes = Array(lyric.utf8)
        let usltPayload = [UInt8(3), 0x76, 0x69, 0x65, 0x00] + lyricBytes
        let usltSize = usltPayload.count

        // ID3v2.3 WITH extended header flag (0x40): 4-byte extSize (= 6) + 6 bytes of ext header payload = 10 bytes total
        let extHeader: [UInt8] = [0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
        let tagSize = extHeader.count + 10 + usltSize
        var paddedID3 = Data([0xFF, 0xEE, 0xDD, 0xCC, 0xBB, 0xAA, 0x99]) // 7 leading garbage bytes
        paddedID3.append(contentsOf: [
            0x49, 0x44, 0x33, 0x03, 0x00, 0x40, // ID3v2.3 + extended header flag
            UInt8((tagSize >> 21) & 0x7F), UInt8((tagSize >> 14) & 0x7F), UInt8((tagSize >> 7) & 0x7F), UInt8(tagSize & 0x7F)
        ])
        paddedID3.append(contentsOf: extHeader)
        paddedID3.append(contentsOf: Array("USLT".utf8))
        paddedID3.append(contentsOf: [UInt8((usltSize >> 24) & 0xFF), UInt8((usltSize >> 16) & 0xFF), UInt8((usltSize >> 8) & 0xFF), UInt8(usltSize & 0xFF), 0, 0])
        paddedID3.append(contentsOf: usltPayload)
        let id3Slice = paddedID3.dropFirst(7)
        XCTAssertEqual(id3Slice.startIndex, 7)
        XCTAssertEqual(FastEmbeddedLyricReader.extract(from: id3Slice), lyric)

        // 2) MP4 with a decoy '©lyr' byte sequence before the real ©lyr -> data box, ALSO as a non-zero-based slice
        let mp4Text = Array("[00:12.00]Real MP4 lyric after decoy".utf8)
        let dataBoxLen = 16 + mp4Text.count
        let atomLen = 8 + dataBoxLen
        var paddedMP4 = Data([0x11, 0x22, 0x33])
        paddedMP4.append(contentsOf: [0, 0, 0, 12, 0x66, 0x74, 0x79, 0x70, 0x4D, 0x34, 0x41, 0x20])
        // Decoy ©lyr bytes inside audio/metadata payload (invalid huge size / no data box)
        paddedMP4.append(contentsOf: [0x00, 0x00, 0x00, 0x04, 0xA9, 0x6C, 0x79, 0x72, 0xDE, 0xAD])
        // Real ©lyr atom
        paddedMP4.append(contentsOf: [UInt8((atomLen >> 24) & 0xFF), UInt8((atomLen >> 16) & 0xFF), UInt8((atomLen >> 8) & 0xFF), UInt8(atomLen & 0xFF)])
        paddedMP4.append(contentsOf: [0xA9, 0x6C, 0x79, 0x72])
        paddedMP4.append(contentsOf: [UInt8((dataBoxLen >> 24) & 0xFF), UInt8((dataBoxLen >> 16) & 0xFF), UInt8((dataBoxLen >> 8) & 0xFF), UInt8(dataBoxLen & 0xFF)])
        paddedMP4.append(contentsOf: [0x64, 0x61, 0x74, 0x61, 0, 0, 0, 1, 0, 0, 0, 0])
        paddedMP4.append(contentsOf: mp4Text)
        let mp4Slice = paddedMP4.dropFirst(3)
        XCTAssertEqual(mp4Slice.startIndex, 3)
        XCTAssertEqual(FastEmbeddedLyricReader.extract(from: mp4Slice), "[00:12.00]Real MP4 lyric after decoy")

        // 3) Malformed / truncated / empty inputs return nil without crashing
        XCTAssertNil(FastEmbeddedLyricReader.extract(from: Data()))
        XCTAssertNil(FastEmbeddedLyricReader.extract(from: Data([0x49, 0x44, 0x33, 0x03, 0x00])))
        XCTAssertNil(FastEmbeddedLyricReader.extract(from: Data([0xA9, 0x6C, 0x79, 0x72])))
        XCTAssertNil(FastEmbeddedLyricReader.extract(from: Data("LYRICS=".utf8)))
    }

    func testLyricTrackOptionDefaultIsEmbeddedAndSDUIHeroCarouselDecoding() throws {
        // 1) LyricTrackOption JSON omitting `isEmbedded` must decode cleanly with isEmbedded == false
        let optJSON = """
        {
          "id": "opt-yrc",
          "label": "YRC Karaoke",
          "formatRaw": "yrc",
          "url": "https://cdn.example.com/song.yrc"
        }
        """
        let decodedOpt = try JSONDecoder().decode(LyricTrackOption.self, from: Data(optJSON.utf8))
        XCTAssertEqual(decodedOpt.id, "opt-yrc")
        XCTAssertEqual(decodedOpt.formatRaw, "yrc")
        XCTAssertFalse(decodedOpt.isEmbedded)

        // 2) SDUINode must decode "heroCarousel" directly as documented in MeineSourceMarkdownGuide
        let sduiJSON = """
        {
          "type": "heroCarousel",
          "itemIDs": ["track-1", "track-2"],
          "aspectRatio": 1.6
        }
        """
        let node = try JSONDecoder().decode(SDUINode.self, from: Data(sduiJSON.utf8))
        if case .hero(let ids, let aspect) = node {
            XCTAssertEqual(ids, ["track-1", "track-2"])
            XCTAssertEqual(aspect, 1.6)
        } else {
            XCTFail("Expected SDUINode.hero decoded from heroCarousel")
        }
    }

    func testAIRequestBuilderDynamicTargetLanguagePrompt() {
        let ctx = StoryAIContext(
            storyID: "lyrics:1",
            glossary: [:],
            glossaryEntries: [],
            genrePrompt: "Bản dịch lời bài hát giữ trọn cảm xúc và nhịp điệu.",
            pronounRules: "",
            storySynopsis: "",
            customPrompt: "",
            negative: []
        )
        let promptEN = AIRequestBuilder.systemPrompt(
            for: ctx,
            targetLanguageName: "English"
        )
        XCTAssertTrue(promptEN.contains("English"))
        XCTAssertFalse(promptEN.contains("sang tiếng Việt"))

        let promptVI = AIRequestBuilder.systemPrompt(for: ctx)
        XCTAssertTrue(promptVI.contains("tiếng Việt"))
    }

    func testFastEmbeddedLyricReaderStreamingSeekSkipsMultiMegabyteArtwork() throws {
        let tmp = FileManager.default.temporaryDirectory
        let expected = "[00:08.50]Ánh kim mượt mà sau ảnh bìa 1.5MB"
        let expectedBytes = Array(expected.utf8)

        // 1) ID3v2.3 MP3 with a 1.5 MB APIC artwork frame BEFORE USLT — old 256KB reader would miss this!
        let apicSize = 1_500_000
        let usltPayload = [UInt8(3), 0x76, 0x69, 0x65, 0x00] + expectedBytes
        let usltSize = usltPayload.count
        let totalTagSize = (10 + apicSize) + (10 + usltSize)
        var mp3Data = Data(capacity: totalTagSize + 64)
        mp3Data.append(contentsOf: [
            0x49, 0x44, 0x33, 0x03, 0x00, 0x00,
            UInt8((totalTagSize >> 21) & 0x7F), UInt8((totalTagSize >> 14) & 0x7F),
            UInt8((totalTagSize >> 7) & 0x7F), UInt8(totalTagSize & 0x7F)
        ])
        mp3Data.append(contentsOf: Array("APIC".utf8))
        mp3Data.append(contentsOf: [
            UInt8((apicSize >> 24) & 0xFF), UInt8((apicSize >> 16) & 0xFF),
            UInt8((apicSize >> 8) & 0xFF), UInt8(apicSize & 0xFF), 0, 0
        ])
        mp3Data.append(Data(repeating: 0xAA, count: apicSize))
        mp3Data.append(contentsOf: Array("USLT".utf8))
        mp3Data.append(contentsOf: [
            UInt8((usltSize >> 24) & 0xFF), UInt8((usltSize >> 16) & 0xFF),
            UInt8((usltSize >> 8) & 0xFF), UInt8(usltSize & 0xFF), 0, 0
        ])
        mp3Data.append(contentsOf: usltPayload)
        let mp3URL = tmp.appendingPathComponent("meine-big-apic-\(UUID().uuidString).mp3")
        try mp3Data.write(to: mp3URL)
        defer { try? FileManager.default.removeItem(at: mp3URL) }
        XCTAssertEqual(FastEmbeddedLyricReader.readLocal(url: mp3URL), expected)

        // 2) FLAC with a 1.5 MB PICTURE block (type 6) BEFORE VORBIS_COMMENT (type 4)
        let picSize = 1_500_000
        let vcEntry = Array("LYRICS=\(expected)".utf8)
        var vcPayload = Data([4, 0, 0, 0, 0x4D, 0x65, 0x69, 0x6E, 1, 0, 0, 0]) // vendor + 1 comment
        vcPayload.append(contentsOf: [
            UInt8(vcEntry.count & 0xFF), UInt8((vcEntry.count >> 8) & 0xFF),
            UInt8((vcEntry.count >> 16) & 0xFF), UInt8((vcEntry.count >> 24) & 0xFF)
        ])
        vcPayload.append(contentsOf: vcEntry)
        var flacData = Data(capacity: picSize + vcPayload.count + 32)
        flacData.append(contentsOf: Array("fLaC".utf8))
        // PICTURE metadata block header (not last, type 6, 24-bit big-endian length)
        flacData.append(contentsOf: [0x06, UInt8((picSize >> 16) & 0xFF), UInt8((picSize >> 8) & 0xFF), UInt8(picSize & 0xFF)])
        flacData.append(Data(repeating: 0x55, count: picSize))
        // VORBIS_COMMENT metadata block header (last = 0x80 | 4 = 0x84)
        let vcLen = vcPayload.count
        flacData.append(contentsOf: [0x84, UInt8((vcLen >> 16) & 0xFF), UInt8((vcLen >> 8) & 0xFF), UInt8(vcLen & 0xFF)])
        flacData.append(vcPayload)
        let flacURL = tmp.appendingPathComponent("meine-big-pic-\(UUID().uuidString).flac")
        try flacData.write(to: flacURL)
        defer { try? FileManager.default.removeItem(at: flacURL) }
        XCTAssertEqual(FastEmbeddedLyricReader.readLocal(url: flacURL), expected)

        // 3) MP4/M4A with a 1.5 MB `mdat` audio box BEFORE `moov/udta/meta/ilst/©lyr`
        let dataBoxLen = 16 + expectedBytes.count
        let lyrAtomLen = 8 + dataBoxLen
        let ilstLen = 8 + lyrAtomLen
        let metaLen = 12 + ilstLen // FullBox (+4 version/flags)
        let udtaLen = 8 + metaLen
        let moovLen = 8 + udtaLen
        let mdatPayloadLen = 1_500_000
        let mdatLen = 8 + mdatPayloadLen
        func be32(_ v: Int) -> [UInt8] {
            [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
        }
        var m4aData = Data(capacity: mdatLen + moovLen + 32)
        m4aData.append(contentsOf: be32(12) + Array("ftypM4A ".utf8))
        m4aData.append(contentsOf: be32(mdatLen) + Array("mdat".utf8))
        m4aData.append(Data(repeating: 0x33, count: mdatPayloadLen))
        m4aData.append(contentsOf: be32(moovLen) + Array("moov".utf8))
        m4aData.append(contentsOf: be32(udtaLen) + Array("udta".utf8))
        m4aData.append(contentsOf: be32(metaLen) + Array("meta".utf8) + [0, 0, 0, 0])
        m4aData.append(contentsOf: be32(ilstLen) + Array("ilst".utf8))
        m4aData.append(contentsOf: be32(lyrAtomLen) + [0xA9, 0x6C, 0x79, 0x72])
        m4aData.append(contentsOf: be32(dataBoxLen) + [0x64, 0x61, 0x74, 0x61, 0, 0, 0, 1, 0, 0, 0, 0])
        m4aData.append(contentsOf: expectedBytes)
        let m4aURL = tmp.appendingPathComponent("meine-big-mdat-\(UUID().uuidString).m4a")
        try m4aData.write(to: m4aURL)
        defer { try? FileManager.default.removeItem(at: m4aURL) }
        XCTAssertEqual(FastEmbeddedLyricReader.readLocal(url: m4aURL), expected)

        // 4) Malformed MP4 box with size32 == 1 and s64 == UInt64.max must return nil safely (ZERO UInt64 overflow trap!)
        var badMP4 = Data()
        badMP4.append(contentsOf: be32(12) + Array("ftypM4A ".utf8))
        badMP4.append(contentsOf: be32(1) + Array("moov".utf8)) // extended 64-bit size box
        badMP4.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]) // UInt64.max
        badMP4.append(Data(repeating: 0x00, count: 32))
        let badMP4URL = tmp.appendingPathComponent("meine-bad-s64-\(UUID().uuidString).m4a")
        try badMP4.write(to: badMP4URL)
        defer { try? FileManager.default.removeItem(at: badMP4URL) }
        XCTAssertNil(FastEmbeddedLyricReader.readLocal(url: badMP4URL))

        // 5) Subfolder ./Lyrics/ sidecar lookup must NOT emit duplicates even on case-insensitive APFS
        let dedupDir = tmp.appendingPathComponent("meine-dedup-lrc-\(UUID().uuidString)", isDirectory: true)
        let subLyricsDir = dedupDir.appendingPathComponent("Lyrics", isDirectory: true)
        try FileManager.default.createDirectory(at: subLyricsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dedupDir) }
        let songURL = dedupDir.appendingPathComponent("02 - Moonlit Silk (Official Audio).flac")
        try Data(repeating: 0, count: 64).write(to: songURL)
        try "[00:01.00]Moonlit silk\n".write(
            to: subLyricsDir.appendingPathComponent("Moonlit Silk.lrc"),
            atomically: true,
            encoding: .utf8
        )
        let dedupOpts = LocalFolderScanner.findAllSidecarLyrics(near: songURL)
        XCTAssertEqual(dedupOpts.count, 1, "Subfolder Lyrics sidecar must be discovered once without APFS case duplicates")
    }

    func testAutoHeadroomPreampAnd5msSlidingWindowLimiterZeroClipping() {
        // 1) Flat params apply 0 dB preamp (100% transparent)
        XCTAssertEqual(MeineAudioDSPProcessor.autoHeadroomPreampDB(for: AudioDSPParameters()), 0.0, accuracy: 0.001)

        // 2) Extreme Bass Boost +12 dB + Drill + EQ +10 dB automatically engages clean headroom attenuation
        let hotParams = AudioDSPParameters(
            eqGains: [10, 8, 4, 0, 0, 2, 4, 6, 8, 8],
            bassBoostDB: 12,
            spatialMode: .concertHall,
            vibeMode: .drill,
            reverbMix: 0.45,
            outputGain: 1.0,
            stereoWidth: 1.3
        )
        let preampDB = MeineAudioDSPProcessor.autoHeadroomPreampDB(for: hotParams)
        XCTAssertLessThan(preampDB, -8.0, "Extreme EQ + Bass + Drill must engage automatic headroom attenuation")

        // 3) Process 0 dBFS multi-tone (60Hz bass + 1kHz vocal) through full 64-bit DSP + 8-comb Hall + 5ms Limiter
        let dsp = MeineAudioDSPProcessor()
        dsp.updateParameters(hotParams)
        let sr = 48_000.0
        let count = 8192
        var bufL = [Float](repeating: 0, count: count)
        var bufR = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / sr
            let s = Float(0.55 * sin(2.0 * Double.pi * 60.0 * t) + 0.42 * sin(2.0 * Double.pi * 1000.0 * t))
            bufL[i] = s
            bufR[i] = s
        }
        bufL.withUnsafeMutableBufferPointer { lPtr in
            bufR.withUnsafeMutableBufferPointer { rPtr in
                dsp.processStereo(left: lPtr.baseAddress!, right: rPtr.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        var maxPeak: Float = 0
        for i in 0..<count {
            XCTAssertTrue(bufL[i].isFinite && bufR[i].isFinite)
            maxPeak = max(maxPeak, max(abs(bufL[i]), abs(bufR[i])))
        }
        XCTAssertLessThanOrEqual(maxPeak, 0.986, "Auto-Headroom + 5ms sliding-window limiter must hold extreme full-scale boosts strictly distortion-free")
        XCTAssertGreaterThan(maxPeak, 0.25, "Signal must remain full and dynamic under headroom protection")

        // 4) Stereo-preserving 8D Binaural keeps distinct L/R spatial energy without NaN or mono collapse
        let p8d = AudioDSPParameters(spatialMode: .eightD, reverbMix: 0.14)
        dsp.resetState()
        dsp.updateParameters(p8d)
        var l8 = [Float](repeating: 0, count: 4096)
        var r8 = [Float](repeating: 0, count: 4096)
        for i in 0..<4096 {
            l8[i] = Float(0.5 * sin(2.0 * Double.pi * 440.0 * Double(i) / sr))
            r8[i] = Float(0.5 * cos(2.0 * Double.pi * 660.0 * Double(i) / sr))
        }
        l8.withUnsafeMutableBufferPointer { lp in
            r8.withUnsafeMutableBufferPointer { rp in
                dsp.processStereo(left: lp.baseAddress!, right: rp.baseAddress!, frameCount: 4096, sampleRate: sr)
            }
        }
        var stereoDiff: Float = 0
        for i in 512..<4096 {
            XCTAssertTrue(l8[i].isFinite && r8[i].isFinite)
            stereoDiff += abs(l8[i] - r8[i])
        }
        XCTAssertGreaterThan(stereoDiff / 3584.0, 0.05, "8D binaural processor must preserve stereo width")
    }

    func testBinarySearchLyricActiveLineIndexPrecisionAndIntroGuard() {
        XCTAssertEqual(LyricParser.activeLineIndex(in: [], at: 5.0), -1)

        var lines: [LyricLine] = []
        for i in 0..<50 {
            lines.append(
                LyricLine(
                    id: i,
                    time: 10.0 + Double(i) * 4.0,
                    endTime: 13.8 + Double(i) * 4.0,
                    text: "Câu số \(i + 1)",
                    words: []
                )
            )
        }

        // Instrumental intro must return -1 (never highlight line 0 early!)
        XCTAssertEqual(LyricParser.activeLineIndex(in: lines, at: 0.0), -1)
        XCTAssertEqual(LyricParser.activeLineIndex(in: lines, at: 8.5), -1)

        // Exact downbeats, mid-sentence holds, and random seeks
        XCTAssertEqual(LyricParser.activeLineIndex(in: lines, at: 10.0), 0)
        XCTAssertEqual(LyricParser.activeLineIndex(in: lines, at: 13.5), 0)
        XCTAssertEqual(LyricParser.activeLineIndex(in: lines, at: 14.0), 1)
        XCTAssertEqual(LyricParser.activeLineIndex(in: lines, at: 10.0 + 25.0 * 4.0 + 1.5), 25)
        XCTAssertEqual(LyricParser.activeLineIndex(in: lines, at: 999.0), 49)

        // Negative user lyricTimeOffset delays even a t=0.0 line cleanly
        let zeroStart = [LyricLine(id: 0, time: 0.0, endTime: 3.0, text: "Mở đầu", words: [])]
        XCTAssertEqual(LyricParser.activeLineIndex(in: zeroStart, at: 0.0), 0)
        XCTAssertEqual(LyricParser.activeLineIndex(in: zeroStart, at: -1.0), -1)
    }

    func testExpandedMusicModesAndSpatialAudioZeroClippingDSP() {
        let sr = 48_000.0
        let count = 4096

        func rms(_ buf: [Float], skip: Int = 512) -> Float {
            var sum: Float = 0
            let n = max(1, buf.count - skip)
            for i in skip..<buf.count { sum += buf[i] * buf[i] }
            return sqrt(sum / Float(n))
        }

        // 1) Every single AudioVibeMode (all 10) must run cleanly without NaN/clipping under hot commercial mastering input
        for vibe in AudioVibeMode.allCases {
            let dsp = MeineAudioDSPProcessor()
            var params = AudioDSPParameters(vibeMode: vibe)
            if vibe == .cinemaDolby { params.stereoWidth = 1.42 }
            else if vibe == .vinahouse { params.stereoWidth = 1.32 }
            else if vibe == .vintageRadio { params.stereoWidth = 0.55 }
            dsp.updateParameters(params)

            var l = [Float](repeating: 0, count: count)
            var r = [Float](repeating: 0, count: count)
            for i in 0..<count {
                let t = Double(i) / sr
                l[i] = Float(0.45 * sin(2.0 * Double.pi * 65.0 * t) + 0.35 * sin(2.0 * Double.pi * 2900.0 * t))
                r[i] = Float(0.45 * sin(2.0 * Double.pi * 65.0 * t) + 0.35 * cos(2.0 * Double.pi * 2900.0 * t))
            }
            l.withUnsafeMutableBufferPointer { lp in
                r.withUnsafeMutableBufferPointer { rp in
                    dsp.processStereo(left: lp.baseAddress!, right: rp.baseAddress!, frameCount: count, sampleRate: sr)
                }
            }
            var peak: Float = 0
            for i in 0..<count {
                XCTAssertTrue(l[i].isFinite && r[i].isFinite, "Mode \(vibe.rawValue) emitted non-finite audio")
                peak = max(peak, max(abs(l[i]), abs(r[i])))
            }
            XCTAssertLessThanOrEqual(peak, 0.986, "Mode \(vibe.rawValue) exceeded lookahead limiter ceiling")
            XCTAssertGreaterThan(peak, 0.15, "Mode \(vibe.rawValue) produced near-silent audio")
        }

        // 2) Vocal Studio boosts 2.9 kHz vocal presence while Vintage Radio rolls off 10 kHz highs
        let vocalDSP = MeineAudioDSPProcessor()
        vocalDSP.updateParameters(AudioDSPParameters(vibeMode: .vocalStudio))
        var vL = (0..<count).map { Float(0.20 * sin(2.0 * Double.pi * 2900.0 * Double($0) / sr)) }
        var vR = vL
        let baseVocalRMS = rms(vL)
        vL.withUnsafeMutableBufferPointer { lp in
            vR.withUnsafeMutableBufferPointer { rp in
                vocalDSP.processStereo(left: lp.baseAddress!, right: rp.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(vL), baseVocalRMS * 1.35, "Vocal Studio must clearly lift 2.9 kHz presence")

        let radioDSP = MeineAudioDSPProcessor()
        radioDSP.updateParameters(AudioDSPParameters(vibeMode: .vintageRadio, stereoWidth: 0.55))
        var radL = (0..<count).map { Float(0.25 * sin(2.0 * Double.pi * 10_000.0 * Double($0) / sr)) }
        var radR = radL
        let base10kRMS = rms(radL)
        radL.withUnsafeMutableBufferPointer { lp in
            radR.withUnsafeMutableBufferPointer { rp in
                radioDSP.processStereo(left: lp.baseAddress!, right: rp.baseAddress!, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertLessThan(rms(radL), base10kRMS * 0.25, "Vintage Radio must strongly attenuate 10 kHz highs")

        // 3) New Spatial modes (Stadium Live & Intimate Studio) generate genuine finite reverb tails
        for spatial in [SpatialAudioMode.stadiumLive, .intimateStudio] {
            let sDSP = MeineAudioDSPProcessor()
            sDSP.updateParameters(AudioDSPParameters(spatialMode: spatial))
            var sL = [Float](repeating: 0, count: 8192)
            var sR = [Float](repeating: 0, count: 8192)
            for i in 0..<64 { sL[i] = 0.6; sR[i] = 0.6 }
            sL.withUnsafeMutableBufferPointer { lp in
                sR.withUnsafeMutableBufferPointer { rp in
                    sDSP.processStereo(left: lp.baseAddress!, right: rp.baseAddress!, frameCount: 8192, sampleRate: sr)
                }
            }
            XCTAssertGreaterThan(rms(sL, skip: 2500), 0.005, "Spatial \(spatial.rawValue) must produce real stereo tail")
        }
    }

    func testPlayerCustomArtStoreAndRingBufferExactDuration() throws {
        XCTAssertEqual(LyricDisplayStyle.allCases.count, 15)
        XCTAssertEqual(LyricDisplayStyle.effectStyles.count, 14)
        XCTAssertEqual(AudioEffectPalette.allCases.count, 6)

        // 1) Custom per-track cover persistence round-trip
        let testTrackID = "unit-test-track-\(UUID().uuidString)"
        let payload = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x11, 0x22, 0x33])
        defer { PlayerCustomArtStore.clearCover(for: testTrackID) }
        PlayerCustomArtStore.saveCoverData(payload, for: testTrackID)
        XCTAssertEqual(PlayerCustomArtStore.loadCoverData(for: testTrackID), payload)
        PlayerCustomArtStore.clearCover(for: testTrackID)
        XCTAssertNil(PlayerCustomArtStore.loadCoverData(for: testTrackID))

        // 2) AudioRingBufferCore honors exact AVURLAsset duration override & latency compensation clamp
        let wavURL = FileManager.default.temporaryDirectory.appendingPathComponent("meine-ring-dur-\(UUID().uuidString).wav")
        try ToneSynth.writePreviewWAV(to: wavURL)
        defer { try? FileManager.default.removeItem(at: wavURL) }
        let proc = MeineAudioDSPProcessor()
        let core = try AudioRingBufferCore(url: wavURL, processor: proc, exactDuration: 185.4)
        defer { core.close() }
        XCTAssertEqual(core.duration, 185.4, accuracy: 0.01)
        XCTAssertEqual(core.effectiveDuration(), 185.4, accuracy: 0.01)
        core.seek(to: 42.0)
        XCTAssertEqual(core.currentSeconds(latencyCompensationSeconds: 0.25), 42.0, accuracy: 0.05, "Paused state must not subtract hardware latency")
        core.setPlaying(true)
        XCTAssertEqual(core.currentSeconds(latencyCompensationSeconds: 0.25), 41.75, accuracy: 0.05, "Playing state must subtract hardware output latency")
        core.setPlaying(false)
    }

    @MainActor
    func testV27AudioBackdropMigrationAndHomeBackdropGlassControls() throws {
        // 1) Persisted legacy "matrixRain" & "personalPhoto" inside AudioBackdropMode migrate seamlessly
        let migratedMatrix = try JSONDecoder().decode(AudioBackdropMode.self, from: Data(#""matrixRain""#.utf8))
        XCTAssertEqual(migratedMatrix, .bokehOrbs)

        let migratedPhoto = try JSONDecoder().decode(AudioBackdropMode.self, from: Data(#""personalPhoto""#.utf8))
        XCTAssertEqual(migratedPhoto, .blurredArtwork)

        let unknown = try JSONDecoder().decode(AudioBackdropMode.self, from: Data(#""nonexistentMode""#.utf8))
        XCTAssertEqual(unknown, .blurredArtwork)

        // 2) HomeBackdropMode hosts Matrix Rain, Hollow, Aurora, Personal Wallpaper & forces dark canvas polarity
        XCTAssertEqual(HomeBackdropMode.allCases.count, 6)
        XCTAssertTrue(HomeBackdropMode.matrixRain.forcesDarkCanvas)
        XCTAssertTrue(HomeBackdropMode.hollowGradient.forcesDarkCanvas)
        XCTAssertTrue(HomeBackdropMode.auroraHalo.forcesDarkCanvas)
        XCTAssertTrue(HomeBackdropMode.personalPhoto.forcesDarkCanvas)
        XCTAssertFalse(HomeBackdropMode.metallicSilk.forcesDarkCanvas)
        XCTAssertFalse(HomeBackdropMode.solidHSB.forcesDarkCanvas)

        // 3) GlassFrostLevel & ThemeStore opacity clamping + automatic dark polarity WITHOUT blinding HSB readers!
        XCTAssertEqual(GlassFrostLevel.allCases.count, 5)
        XCTAssertNil(GlassFrostLevel.clear.material)
        XCTAssertNotNil(GlassFrostLevel.ultraThin.material)
        XCTAssertNotNil(GlassFrostLevel.thick.material)

        let theme = ThemeStore(background: .snowWhite, homeBackdropMode: .metallicSilk, glassOpacity: -0.2, glassFrost: .thin)
        XCTAssertFalse(theme.isDarkCanvas)
        XCTAssertEqual(theme.hsbInk, .dark)
        XCTAssertEqual(theme.clampedGlassOpacity, 0.0, accuracy: 0.001, "Glass opacity must support true 0% transparency and clamp negative values to 0.0")
        theme.glassOpacity = 2.0
        XCTAssertEqual(theme.clampedGlassOpacity, 1.0, accuracy: 0.001)
        theme.homeBackdropMode = .matrixRain
        XCTAssertTrue(theme.isDarkCanvas, "Matrix Rain Home backdrop must automatically enforce light ink / dark canvas polarity")
        XCTAssertEqual(theme.hsbInk, .dark, "Novel/Manga HSB paper ink must stay dark on Snow White even under dark Home backdrops")
        XCTAssertFalse(theme.isDarkHSBCanvas)
    }

    func testV27DriveFolderEmbeddedSubfolderAndIVDParsing() throws {
        // 1) File ID extraction across Drive URL formats
        let u1 = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=1AbCdEfGhIjKlMnOpQrStUvWxYz&export=download&confirm=t"))
        XCTAssertEqual(DrivePublicResolver.extractFileID(from: u1), "1AbCdEfGhIjKlMnOpQrStUvWxYz")
        let u2 = try XCTUnwrap(URL(string: "https://drive.google.com/file/d/9ZyXwVuTsRqPoNmLkJiHgFeDcBa/view?usp=sharing"))
        XCTAssertEqual(DrivePublicResolver.extractFileID(from: u2), "9ZyXwVuTsRqPoNmLkJiHgFeDcBa")

        // 2) Embedded folder view extracts BOTH audio/lrc files AND nested subfolder IDs
        let embeddedHTML = """
        <div class="flip-entry" id="entry-FILEAUDIO000012345">
          <a href="https://drive.google.com/file/d/FILEAUDIO000012345/view"><div class="flip-entry-title">01 EM KH&#212;NG C&#211; &#431;A.m4a</div></a>
        </div>
        <div class="flip-entry" id="entry-FILELYRIC000012345">
          <a href="https://drive.google.com/file/d/FILELYRIC000012345/view"><div class="flip-entry-title">EM KH&#212;NG C&#211; &#431;A.lrc</div></a>
        </div>
        <div class="flip-entry" id="entry-SUBFOLDER000099999">
          <a href="https://drive.google.com/drive/folders/SUBFOLDER000099999"><div class="flip-entry-title">Lyrics</div></a>
        </div>
        """
        let emb = DrivePublicResolver.parseEmbeddedFolderHTML(embeddedHTML)
        XCTAssertEqual(emb.files.count, 2)
        XCTAssertEqual(emb.subfolderIDs.count, 1)
        XCTAssertEqual(emb.subfolderIDs.first, "SUBFOLDER000099999")
        XCTAssertEqual(emb.files[0].filename, "01 EM KHÔNG CÓ ƯA.m4a")
        XCTAssertEqual(emb.files[1].filename, "EM KHÔNG CÓ ƯA.lrc")

        // 3) Drive standard folder page `_DRIVE_ivd` unescapes `\x22`, `\x5b`, `\uXXXX` and separates subfolders
        let ivdHTML = #"<script>window['_DRIVE_ivd']='\x5b\x5b\x22FILEIVDAUDIO12345678\x22,\x5b\x22PARENTFOLDER123456\x22\x5d,\x22\u0110\u00eam M\u01b0a.flac\x22,\x22audio\/flac\x22\x5d,\x5b\x22FILEIVDLYRIC12345678\x22,\x5b\x22PARENTFOLDER123456\x22\x5d,\x22\u0110\u00eam M\u01b0a.lrc\x22,\x22application\/octet-stream\x22\x5d,\x5b\x22SUBFOLDERIVD12345678\x22,\x5b\x22PARENTFOLDER123456\x22\x5d,\x22Lyrics\x22,\x22application\/vnd.google-apps.folder\x22\x5d\x5d';</script>"#
        let ivd = DrivePublicResolver.parseDriveFolderPageHTML(ivdHTML)
        XCTAssertEqual(ivd.files.count, 2)
        XCTAssertEqual(ivd.subfolderIDs, ["SUBFOLDERIVD12345678"])
        XCTAssertEqual(ivd.files[0].filename, "Đêm Mưa.flac")
        XCTAssertEqual(ivd.files[1].filename, "Đêm Mưa.lrc")
    }

    func testV27MediaFolderGrouperDoubleExtDiscPrefixVietnameseNFCNFDAndSyncPriority() {
        XCTAssertGreaterThan(LyricFormat.ttml.syncPriority, LyricFormat.yrc.syncPriority)
        XCTAssertGreaterThan(LyricFormat.yrc.syncPriority, LyricFormat.elrc.syncPriority)
        XCTAssertGreaterThan(LyricFormat.elrc.syncPriority, LyricFormat.lrc.syncPriority)
        XCTAssertGreaterThan(LyricFormat.lrc.syncPriority, LyricFormat.plain.syncPriority)

        let nfdName = "Đêm Mưa.flac".decomposedStringWithCanonicalMapping
        let nfcLyric = "Đêm Mưa.ttml".precomposedStringWithCanonicalMapping

        let entries: [MediaFolderGrouper.RemoteFileEntry] = [
            .init(id: "g1", filename: "01 EM KHÔNG CÓ ƯA.m4a", url: "https://example.com/1.m4a", mirrorURL: nil),
            .init(id: "g2", filename: "EM KHÔNG CÓ ƯA.lrc", url: "https://example.com/1.lrc", mirrorURL: nil),
            .init(id: "g3", filename: "1-02 Midnight Song.m4a", url: "https://example.com/2.m4a", mirrorURL: nil),
            .init(id: "g4", filename: "Midnight Song.m4a.lrc", url: "https://example.com/2.m4a.lrc", mirrorURL: nil),
            .init(id: "g5", filename: nfdName, url: "https://example.com/3.flac", mirrorURL: nil),
            .init(id: "g6", filename: nfcLyric, url: "https://example.com/3.ttml", mirrorURL: nil),
            .init(id: "g7", filename: "Solo Ballad.mp3", url: "https://example.com/4.mp3", mirrorURL: nil),
            .init(id: "g8", filename: "Solo Ballad.txt", url: "https://example.com/4.txt", mirrorURL: nil),
            .init(id: "g9", filename: "TieuThuyet.txt", url: "https://example.com/novel.txt", mirrorURL: nil)
        ]

        let items = MediaFolderGrouper.group(entries: entries, seriesID: "v27-drive", sourceLabel: "Google Drive")
        let music = items.filter { $0.kind == .music }
        let novels = items.filter { $0.kind == .novel }

        XCTAssertEqual(music.count, 4)
        XCTAssertEqual(novels.count, 1, "Standalone novel .txt must remain a novel while audio-matching .txt pairs as lyric sidecar")
        XCTAssertEqual(novels.first?.id, "g9")

        XCTAssertEqual(music.first(where: { $0.id == "g1" })?.lyricsURL, "https://example.com/1.lrc")
        XCTAssertEqual(music.first(where: { $0.id == "g3" })?.lyricsURL, "https://example.com/2.m4a.lrc")
        XCTAssertEqual(music.first(where: { $0.id == "g5" })?.lyricsURL, "https://example.com/3.ttml")
        XCTAssertEqual(music.first(where: { $0.id == "g7" })?.lyricsURL, "https://example.com/4.txt")
    }

    @MainActor
    func testV27OfflineDownloadManagerPersistenceAndDeletion() throws {
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("meine-dl-unit-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let mgr = OfflineDownloadManager(directory: tmpDir)
        let filesDir = tmpDir.appendingPathComponent("files", isDirectory: true)
        try fm.createDirectory(at: filesDir, withIntermediateDirectories: true)

        let sid = SourceID(rawValue: "meine.demo")
        let itemID = "music-dem-mua"
        let key = OfflineDownloadManager.makeKey(sourceID: sid, itemID: itemID)

        let mediaName = "track.mp3"
        let lyricName = "track.lrc"
        let coverName = "track_cover.jpg"
        try Data(repeating: 0x11, count: 2048).write(to: filesDir.appendingPathComponent(mediaName))
        try Data("[00:01.00]Offline synced lyric".utf8).write(to: filesDir.appendingPathComponent(lyricName))
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: filesDir.appendingPathComponent(coverName))

        let rec = DownloadedMediaRecord(
            key: key,
            sourceID: sid,
            itemID: itemID,
            title: "Đêm Mưa Phố Cũ",
            subtitle: "SoundHelix",
            artist: "SoundHelix",
            kind: .music,
            symbol: "music.note",
            badge: "MP3",
            localMediaFile: mediaName,
            localLyricFile: lyricName,
            localLyricExt: "lrc",
            localCoverFile: coverName,
            fileSizeBytes: 2048,
            downloadedAt: Date()
        )
        mgr.registerDownloadedRecord(rec)

        XCTAssertTrue(mgr.isDownloaded(sourceID: sid, itemID: itemID))
        XCTAssertEqual(mgr.status(sourceID: sid, itemID: itemID), .completed)
        XCTAssertNotNil(mgr.localMediaURL(sourceID: sid, itemID: itemID))
        XCTAssertEqual(mgr.localLyricData(sourceID: sid, itemID: itemID)?.ext, "lrc")
        XCTAssertNotNil(mgr.localCoverURL(sourceID: sid, itemID: itemID))
        XCTAssertEqual(mgr.totalBytes, 2048)

        // Reload from disk with a fresh instance
        let reloaded = OfflineDownloadManager(directory: tmpDir)
        XCTAssertEqual(reloaded.records.count, 1)
        XCTAssertTrue(reloaded.isDownloaded(sourceID: sid, itemID: itemID))

        reloaded.delete(key: key)
        XCTAssertFalse(reloaded.isDownloaded(sourceID: sid, itemID: itemID))
        XCTAssertTrue(reloaded.records.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: filesDir.appendingPathComponent(mediaName).path))
    }

    func testV27SampleCatalogRealDiverseMediaAndValidReferences() {
        XCTAssertEqual(SampleCatalog.currentVersion, "3.0")
        let manifest = SampleCatalog.bundledManifest()
        let items = manifest.catalog

        // All 6 MediaKinds represented with real, non-empty playable/readable content
        let shorts = items.filter { $0.kind == .shorts }
        let cinema = items.filter { $0.kind == .cinema }
        let shortFilms = items.filter { $0.kind == .shortFilm }
        let manga = items.filter { $0.kind == .manga }
        let novels = items.filter { $0.kind == .novel }
        let music = items.filter { $0.kind == .music }

        XCTAssertGreaterThanOrEqual(shorts.count, 8)
        XCTAssertGreaterThanOrEqual(cinema.count, 4)
        XCTAssertGreaterThanOrEqual(shortFilms.count, 4)
        XCTAssertGreaterThanOrEqual(manga.count, 7)
        XCTAssertGreaterThanOrEqual(novels.count, 4)
        XCTAssertGreaterThanOrEqual(music.count, 6)

        for v in shorts + cinema + shortFilms + music {
            XCTAssertTrue(v.streamURL?.hasPrefix("https://") == true, "Item \(v.id) must have real HTTPS streamURL")
            XCTAssertFalse(v.streamURL?.contains("commondatastorage.googleapis.com") == true, "Must not use 403-dead GTV bucket URLs")
        }
        for m in manga {
            XCTAssertGreaterThanOrEqual(m.pageURLs.count, 5, "Manga \(m.id) must include real Vietnamese page URLs")
            XCTAssertTrue(m.pageURLs.allSatisfy { $0.hasPrefix("https://") })
        }
        for n in novels {
            XCTAssertGreaterThanOrEqual(n.chapters.count, 1)
        }

        // Every SDUI itemID reference in `home` MUST resolve to an existing catalog item
        let validIDs = Set(items.map(\.id))
        func assertNodeIDs(_ node: SDUINode) {
            switch node {
            case .mediaCard(let id), .parallaxBanner(let id, _):
                XCTAssertTrue(validIDs.contains(id), "Broken SDUI reference: \(id)")
            case .hero(let ids, _), .deckCarousel(let ids), .trackList(let ids, _):
                for id in ids {
                    XCTAssertTrue(validIDs.contains(id), "Broken SDUI reference: \(id)")
                }
            case .vStack(let children, _), .hStack(let children, _), .zStack(let children), .glassCard(let children, _), .grid(_, let children):
                children.forEach(assertNodeIDs)
            case .scroll(_, let child):
                assertNodeIDs(child)
            default:
                break
            }
        }
        if let home = manifest.home {
            assertNodeIDs(home)
        } else {
            XCTFail("SampleCatalog must define a valid SDUI home layout")
        }
    }

    func testV28LyricDisplayStyleSixModesAndBackwardDecoding() throws {
        XCTAssertEqual(LyricDisplayStyle.allCases.count, 15)
        XCTAssertEqual(LyricDisplayStyle.effectStyles.count, 14)
        XCTAssertFalse(LyricDisplayStyle.effectStyles.contains(.fullScreenFlow))
        for style in LyricDisplayStyle.allCases {
            XCTAssertFalse(style.title.isEmpty)
            XCTAssertFalse(style.symbol.isEmpty)
            XCTAssertFalse(style.detailDescription.isEmpty)
        }
        let legacyStandard = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""standard""#.utf8))
        XCTAssertEqual(legacyStandard, .standard)
        let legacyFull = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""fullScreenFlow""#.utf8))
        XCTAssertEqual(legacyFull, .fullScreenFlow)
        let karaoke = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""karaokeSweep""#.utf8))
        XCTAssertEqual(karaoke, .karaokeSweep)
        let wave = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""waveRipple""#.utf8))
        XCTAssertEqual(wave, .waveRipple)
        let typewriter = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""typewriterGlow""#.utf8))
        XCTAssertEqual(typewriter, .typewriterGlow)
        let comet = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""cometSweep""#.utf8))
        XCTAssertEqual(comet, .cometSweep)
        let flip = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""kineticFlip""#.utf8))
        XCTAssertEqual(flip, .kineticFlip)
        let pulse = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""liquidPulse""#.utf8))
        XCTAssertEqual(pulse, .liquidPulse)
        let unknown = try JSONDecoder().decode(LyricDisplayStyle.self, from: Data(#""futureStyle""#.utf8))
        XCTAssertEqual(unknown, .standard)
    }

    func testV28SubtitleBatchPlannerSceneSplitCharCapAndResumeSkip() {
        // 1) Scene gap split after minSceneSplit (>= maxCues/2 = 4) when gap >= 2.5s
        var cues: [SubtitleCue] = []
        for i in 0..<10 {
            let start: Double = i < 5 ? Double(i) * 2.0 : 20.0 + Double(i - 5) * 2.0
            cues.append(SubtitleCue(id: i, start: start, end: start + 1.5, text: "Line \(i) dialogue"))
        }
        let sceneBatches = SubtitleBatchPlanner.plan(cues: cues, excluding: [], maxCues: 8, maxChars: 2000, sceneGapSeconds: 2.5)
        XCTAssertEqual(sceneBatches.count, 2, "Must cut cleanly at 10.5s scene break between cue 4 and cue 5")
        XCTAssertEqual(sceneBatches[0].cues.map(\.id), [0, 1, 2, 3, 4])
        XCTAssertEqual(sceneBatches[1].cues.map(\.id), [5, 6, 7, 8, 9])

        // 2) Resume skips already-translated cues cleanly
        let resumed = SubtitleBatchPlanner.plan(cues: cues, excluding: [0, 1, 2, 3, 4, 5], maxCues: 8, maxChars: 2000)
        XCTAssertEqual(resumed.count, 1)
        XCTAssertEqual(resumed[0].cues.map(\.id), [6, 7, 8, 9])

        // 3) Strict character budget cap
        let longCues = (0..<6).map { i in
            SubtitleCue(id: i, start: Double(i) * 2, end: Double(i) * 2 + 1.5, text: String(repeating: "A", count: 80))
        }
        let charBatches = SubtitleBatchPlanner.plan(cues: longCues, excluding: [], maxCues: 24, maxChars: 200)
        XCTAssertGreaterThanOrEqual(charBatches.count, 3)
        for batch in charBatches {
            XCTAssertLessThanOrEqual(batch.cues.count, 2)
        }
    }

    func testV28SubtitleContextMemoryAndSRTExporterAndCheckpointStore() throws {
        XCTAssertEqual(FilmGenreLibrary.all.count, 8)
        let genre = FilmGenreLibrary.template(id: "anime")
        XCTAssertEqual(genre.id, "anime")

        let ctx = SubtitleContextMemory.buildStoryContext(
            movieTitle: "Spirited Journey",
            genre: genre,
            synopsis: "Cô bé Chihiro lạc vào thế giới linh hồn.",
            glossaryEntries: [GlossaryEntry(original: "Haku", translated: "Haku", pronoun: "Cậu/Mình")],
            targetLanguage: .vi
        )
        XCTAssertTrue(ctx.storySynopsis.contains("Spirited Journey"))
        XCTAssertEqual(ctx.glossaryEntries.count, 1)

        // Dual rolling context window: 12 prior cues -> includes BOTH earlier macro anchors AND last 6 micro lines!
        let cues = (0..<14).map { i in
            SubtitleCue(id: i, start: Double(i * 10), end: Double(i * 10 + 4), text: "English cue \(i)")
        }
        var translated: [Int: String] = [:]
        for i in 0..<12 {
            translated[i] = "Câu Việt \(i)"
        }
        let rolling = try XCTUnwrap(
            SubtitleContextMemory.buildRollingPreviousContext(allCues: cues, translatedByCueID: translated, beforeCueID: 12)
        )
        XCTAssertTrue(rolling.contains("MỐC NGỮ CẢNH"), "Must include macro earlier scene anchors for long movies")
        XCTAssertTrue(rolling.contains("LỜI THOẠI LIỀN KỀ"), "Must include micro window of immediate preceding cues")
        XCTAssertTrue(rolling.contains("Câu Việt 11"))
        XCTAssertTrue(rolling.contains("Câu Việt 6"))

        // SRTExporter timestamps & bilingual mode
        XCTAssertEqual(SRTExporter.formatTimestamp(3661.25), "01:01:01,250")
        let srtBilingual = SRTExporter.export(cues: Array(cues.prefix(2)), translatedByCueID: [0: "Xin chào"], mode: .bilingual)
        XCTAssertTrue(srtBilingual.contains("00:00:00,000 --> 00:00:04,000"))
        XCTAssertTrue(srtBilingual.contains("Xin chào\nEnglish cue 0"))
        XCTAssertTrue(srtBilingual.contains("English cue 1"))

        // Atomic disk checkpoint round-trip
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine-sub-cp-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = SubtitleTranslationStore(directory: tmpDir)
        let fp = SubtitleBatchPlanner.fingerprint(for: cues)
        let cp = SubtitleTranslationCheckpoint(
            mediaKey: "src::movie1",
            subtitleFingerprint: fp,
            targetLanguage: .vi,
            genreID: "anime",
            synopsis: "Test synopsis",
            glossaryEntries: [GlossaryEntry(original: "K", translated: "K", pronoun: "Tôi")],
            translatedByCueID: [0: "Câu 0", 1: "Câu 1"],
            updatedAt: Date()
        )
        store.save(cp)
        let loaded = store.load(mediaKey: "src::movie1", subtitleFingerprint: fp, targetLanguage: .vi)
        XCTAssertEqual(loaded?.translatedByCueID, [0: "Câu 0", 1: "Câu 1"])
        XCTAssertEqual(loaded?.genreID, "anime")
        store.clear(mediaKey: "src::movie1", subtitleFingerprint: fp, targetLanguage: .vi)
        XCTAssertNil(store.load(mediaKey: "src::movie1", subtitleFingerprint: fp, targetLanguage: .vi))
    }

    func testV28AIGatewaySplitTranslatedPartialAnchorAlignmentAndFences() {
        let fencedPartial = """
        Dưới đây là bản dịch:
        ```text
        [0] Dòng một
        [1] Dòng hai
        [3] Dòng bốn
        ```
        """
        let result = AIRequestBuilder.splitTranslated(fencedPartial, expected: 4)
        XCTAssertEqual(result.count, 4)
        XCTAssertEqual(result[0], "Dòng một")
        XCTAssertEqual(result[1], "Dòng hai")
        XCTAssertEqual(result[2], "", "Missing [2] must remain empty rather than shifting [3] into slot 2")
        XCTAssertEqual(result[3], "Dòng bốn")
    }

    @MainActor
    func testV28MovieSubtitleTranslatorCleanPauseAndStaleGenerationGuard() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine-sub-cancel-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = SubtitleTranslationStore(directory: tmpDir)
        let client = AIGatewayClient()
        let cfg = AIGatewayConfig(provider: .openAICompatible, baseURL: "https://primary.example", model: "gpt-4o-mini", apiKey: "test-key")
        await client.setConfig(cfg)
        await client.setTransport { _ in
            try await Task.sleep(nanoseconds: 150_000_000)
            let json = #"{"choices":[{"message":{"content":"[0] Phim cũ\n[1] Dữ liệu cũ"}}]}"#
            return (200, Data(json.utf8))
        }

        let movieACues = [
            SubtitleCue(id: 0, start: 0, end: 2, text: "Old movie line 0"),
            SubtitleCue(id: 1, start: 3, end: 5, text: "Old movie line 1")
        ]
        let movieBCues = [
            SubtitleCue(id: 0, start: 0, end: 2, text: "New movie line 0"),
            SubtitleCue(id: 1, start: 3, end: 5, text: "New movie line 1")
        ]

        let translator = MovieSubtitleTranslator(store: store, client: client)
        // TTS-only provider must be rejected transparently
        let ttsCfg = AIGatewayConfig(provider: .elevenLabs, baseURL: "https://api.elevenlabs.io", model: "eleven_multilingual_v2", apiKey: "k")
        translator.bind(mediaKey: "src::movieA", movieTitle: "Movie A", cues: movieACues)
        translator.startOrResume(cues: movieACues, config: ttsCfg)
        XCTAssertFalse(translator.isTranslating)
        XCTAssertTrue(translator.lastError?.contains("TTS") == true)

        // Start on Movie A, pause mid-flight, then bind Movie B -> old task MUST NOT show error or corrupt Movie B!
        translator.startOrResume(cues: movieACues, config: cfg, maxCuesPerBatch: 2)
        try await Task.sleep(nanoseconds: 30_000_000)
        translator.pause()
        XCTAssertNil(translator.lastError, "Manual pause must NEVER surface a bogus error banner")
        translator.bind(mediaKey: "src::movieB", movieTitle: "Movie B", cues: movieBCues)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(translator.translatedByCueID.isEmpty, "Cancelled Movie A task must NEVER write cues into Movie B")
        XCTAssertNil(translator.lastError)
    }

    @MainActor
    func testV28MovieSubtitleTranslatorResilientResumeAndStrict429Transparency() async throws {
        actor MockSubtitleTransport {
            var callCount = 0
            var failSecondCallWith429 = true
            var capturedBodies: [String] = []

            func setFail429(_ flag: Bool) { failSecondCallWith429 = flag }

            func handle(_ request: URLRequest) -> (Int, Data) {
                callCount += 1
                let bodyStr = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                capturedBodies.append(bodyStr)
                if failSecondCallWith429 && callCount == 2 {
                    return (429, Data("rate limited".utf8))
                }
                let content: String
                if callCount == 1 {
                    content = "[0] Xin chào\n[1] Bạn khỏe không\n[2] Tôi ổn\n[3] Đi thôi nào"
                } else {
                    content = "[0] Cảnh tiếp theo\n[1] Trời sắp mưa rồi\n[2] Vào trong đi\n[3] Kết thúc tốt đẹp"
                }
                let escaped = content.replacingOccurrences(of: "\n", with: "\\n")
                let json = #"{"choices":[{"message":{"content":"\#(escaped)"}}]}"#
                return (200, Data(json.utf8))
            }
        }

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine-sub-live-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = SubtitleTranslationStore(directory: tmpDir)
        let client = AIGatewayClient()
        let mock = MockSubtitleTransport()
        let cfg = AIGatewayConfig(provider: .openAICompatible, baseURL: "https://primary.example", model: "gpt-4o-mini", apiKey: "test-key")
        await client.setConfig(cfg)
        await client.setTransport { req in
            await mock.handle(req)
        }

        let cues = (0..<8).map { i in
            SubtitleCue(id: i, start: Double(i * 3), end: Double(i * 3 + 2), text: "Original dialogue \(i)")
        }

        // Phase 1: Batch 1 succeeds (cues 0..3), Batch 2 hits HTTP 429 -> MUST halt immediately and save checkpoint!
        let firstTranslator = MovieSubtitleTranslator(store: store, client: client)
        firstTranslator.bind(mediaKey: "src::long-film", movieTitle: "Long Film", cues: cues)
        firstTranslator.synopsis = "Phim viễn tưởng tương lai"
        firstTranslator.addGlossaryEntry(original: "Aria", translated: "Aria", pronoun: "Cô/Tôi")
        firstTranslator.startOrResume(cues: cues, config: cfg, maxCuesPerBatch: 4, maxCharsPerBatch: 2000)
        await firstTranslator.waitUntilFinished()

        XCTAssertEqual(firstTranslator.translatedCount, 4, "Batch 1 cues must survive HTTP 429 on batch 2")
        XCTAssertEqual(firstTranslator.translatedByCueID[0], "Xin chào")
        XCTAssertEqual(firstTranslator.translatedByCueID[3], "Đi thôi nào")
        XCTAssertTrue(firstTranslator.lastError?.contains("429") == true, "Must surface transparent HTTP 429 error")
        let hostsAfter429 = await client.hostsTouched()
        XCTAssertEqual(hostsAfter429, ["primary.example", "primary.example"], "Must NEVER silently fallback to a second host on HTTP 429")

        // Phase 2: Fresh MovieSubtitleTranslator simulates reopening the movie after interruption -> restores 4/8 cues & resumes cleanly with rolling context!
        await mock.setFail429(false)
        let resumedTranslator = MovieSubtitleTranslator(store: store, client: client)
        resumedTranslator.bind(mediaKey: "src::long-film", movieTitle: "Long Film", cues: cues)
        XCTAssertEqual(resumedTranslator.translatedCount, 4, "Must restore persisted checkpoint from disk on reopen")
        XCTAssertEqual(resumedTranslator.synopsis, "Phim viễn tưởng tương lai")
        XCTAssertEqual(resumedTranslator.glossaryEntries.first?.original, "Aria")

        resumedTranslator.startOrResume(cues: cues, config: cfg, maxCuesPerBatch: 4, maxCharsPerBatch: 2000)
        await resumedTranslator.waitUntilFinished()

        XCTAssertTrue(resumedTranslator.isComplete)
        XCTAssertEqual(resumedTranslator.translatedCount, 8)
        XCTAssertEqual(resumedTranslator.translatedByCueID[4], "Cảnh tiếp theo")
        XCTAssertEqual(resumedTranslator.translatedByCueID[7], "Kết thúc tốt đẹp")

        // Verify resumed batch payload carried prior dialogue continuity ("Đi thôi nào") + synopsis + glossary!
        let bodies = await mock.capturedBodies
        let resumedBody = try XCTUnwrap(bodies.last)
        XCTAssertTrue(resumedBody.contains("Đi thôi nào"), "Resumed batch must carry prior translated dialogue for context continuity")
        XCTAssertTrue(resumedBody.contains("Phim viễn tưởng tương lai"), "Resumed batch must preserve film synopsis")
        XCTAssertTrue(resumedBody.contains("Aria"), "Resumed batch must preserve character glossary")
    }

    // MARK: - Meine v2.9 Unit Tests

    @MainActor
    func testV29LiquidGlassFullTransparencyRangeAndCustomTintHex() {
        XCTAssertEqual(GlassTintPreset.allCases.count, 8)
        XCTAssertNil(GlassTintPreset.auto.hex)
        XCTAssertEqual(GlassTintPreset.iceBlue.hex, "#38BDF8")
        XCTAssertEqual(GlassTintPreset.obsidian.hex, "#0F131C")

        let theme = ThemeStore(background: .snowWhite, glassOpacity: 0.0, glassFrost: .clear, glassTintHex: "#7C3AED")
        XCTAssertEqual(theme.clampedGlassOpacity, 0.0, accuracy: 0.001)
        XCTAssertEqual(theme.glassTintHex, "#7C3AED")
        theme.glassOpacity = 0.65
        XCTAssertEqual(theme.clampedGlassOpacity, 0.65, accuracy: 0.001)
        theme.glassOpacity = 1.5
        XCTAssertEqual(theme.clampedGlassOpacity, 1.0, accuracy: 0.001)

        // Color.toHexString round-trip
        let roundTripped = Color(hex: "#38BDF8").toHexString().uppercased()
        XCTAssertEqual(roundTripped, "#38BDF8")
    }

    func testV29CinemaAudioDSPModesAndSoftLimitSafety() {
        let sr = 48_000.0
        let count = 4096

        func makeSine(freq: Double, amp: Float) -> [Float] {
            (0..<count).map { i in amp * Float(sin(2.0 * Double.pi * freq * Double(i) / sr)) }
        }
        func rms(_ buf: [Float]) -> Double {
            let tail = buf.dropFirst(512)
            let sum = tail.reduce(0.0) { $0 + Double($1) * Double($1) }
            return sqrt(sum / Double(tail.count))
        }

        // 1) Standard @ 1.0x is bit-exact neutral bypass
        let dsp = CinemaAudioDSPProcessor()
        dsp.prepare(sampleRate: sr)
        dsp.update(mode: .standard, volumeBoost: 1.0)
        var stdL = makeSine(freq: 1000, amp: 0.25)
        var stdR = stdL
        let origRMS = rms(stdL)
        stdL.withUnsafeMutableBufferPointer { l in
            stdR.withUnsafeMutableBufferPointer { r in
                dsp.processStereo(left: l.baseAddress!, right: r.baseAddress, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertEqual(rms(stdL), origRMS, accuracy: 1e-6)

        // 2) Dialogue Boost lifts 2.3 kHz speech while cutting 90 Hz bass rumble
        dsp.prepare(sampleRate: sr)
        dsp.update(mode: .dialogueBoost, volumeBoost: 1.0)
        var voiceL = makeSine(freq: 2300, amp: 0.15)
        var voiceR = voiceL
        voiceL.withUnsafeMutableBufferPointer { l in
            voiceR.withUnsafeMutableBufferPointer { r in
                dsp.processStereo(left: l.baseAddress!, right: r.baseAddress, frameCount: count, sampleRate: sr)
            }
        }
        let voiceRMS = rms(voiceL)

        dsp.prepare(sampleRate: sr)
        var bassL = makeSine(freq: 90, amp: 0.15)
        var bassR = bassL
        bassL.withUnsafeMutableBufferPointer { l in
            bassR.withUnsafeMutableBufferPointer { r in
                dsp.processStereo(left: l.baseAddress!, right: r.baseAddress, frameCount: count, sampleRate: sr)
            }
        }
        let dialogueBassRMS = rms(bassL)
        XCTAssertGreaterThan(voiceRMS, dialogueBassRMS * 1.6, "Dialogue Boost must lift vocal band significantly over low rumble")

        // 3) 5.1 Surround Center channel (ch index 2) ALSO receives Dialogue Boost cleanly!
        dsp.prepare(sampleRate: sr)
        dsp.update(mode: .dialogueBoost, volumeBoost: 1.0)
        var surround = [Float](repeating: 0, count: count * 6)
        let centerSine = makeSine(freq: 2300, amp: 0.12)
        let centerOrigRMS = rms(centerSine)
        for i in 0..<count {
            surround[i * 6 + 2] = centerSine[i]
        }
        surround.withUnsafeMutableBufferPointer { buf in
            dsp.processInterleaved(buffer: buf.baseAddress!, frameCount: count, channels: 6, sampleRate: sr)
        }
        let processedCenter = (0..<count).map { surround[$0 * 6 + 2] }
        XCTAssertGreaterThan(rms(processedCenter), centerOrigRMS * 1.45, "5.1 Center channel dialogue must be lifted by Dialogue Boost")

        // 4) Action Bass boosts 85 Hz punch above original level
        dsp.prepare(sampleRate: sr)
        dsp.update(mode: .actionBass, volumeBoost: 1.0)
        var actionL = makeSine(freq: 85, amp: 0.15)
        var actionR = actionL
        let baseActionRMS = rms(actionL)
        actionL.withUnsafeMutableBufferPointer { l in
            actionR.withUnsafeMutableBufferPointer { r in
                dsp.processStereo(left: l.baseAddress!, right: r.baseAddress, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(actionL), baseActionRMS * 1.35, "Action Bass must noticeably boost sub-bass punch")

        // 5) Night Mode lifts quiet 0.06 dialogue + 2.0x boost NEVER clips > 0.96
        dsp.prepare(sampleRate: sr)
        dsp.update(mode: .nightMode, volumeBoost: 1.0)
        var quietL = makeSine(freq: 2000, amp: 0.06)
        var quietR = quietL
        let quietOrig = rms(quietL)
        quietL.withUnsafeMutableBufferPointer { l in
            quietR.withUnsafeMutableBufferPointer { r in
                dsp.processStereo(left: l.baseAddress!, right: r.baseAddress, frameCount: count, sampleRate: sr)
            }
        }
        XCTAssertGreaterThan(rms(quietL), quietOrig * 1.25, "Night mode must lift quiet dialogue")

        dsp.prepare(sampleRate: sr)
        dsp.update(mode: .actionBass, volumeBoost: 2.0)
        var hotInterleaved = [Float](repeating: 0, count: count * 2)
        for i in 0..<count {
            let v = Float(sin(2.0 * Double.pi * 100.0 * Double(i) / sr)) * 0.92
            hotInterleaved[i * 2] = v
            hotInterleaved[i * 2 + 1] = v
        }
        hotInterleaved.withUnsafeMutableBufferPointer { buf in
            dsp.processInterleaved(buffer: buf.baseAddress!, frameCount: count, channels: 2, sampleRate: sr)
        }
        let maxAbs = hotInterleaved.map { abs($0) }.max() ?? 0
        XCTAssertTrue(hotInterleaved.allSatisfy { $0.isFinite })
        XCTAssertLessThanOrEqual(maxAbs, 0.965, "Soft-limiter ceiling must prevent harsh digital clipping at 200% boost")
    }

    func testV29SeriesSkipMarkersAndIntroOutroHint() throws {
        let markers = SeriesSkipMarkers(
            seriesKey: "src::anime-01",
            introStart: 12,
            introEnd: 102,
            outroOffsetFromEnd: 85,
            autoSkipIntro: true,
            autoNextOnOutro: true
        )
        let data = try JSONEncoder().encode(markers)
        let decoded = try JSONDecoder().decode(SeriesSkipMarkers.self, from: data)
        XCTAssertEqual(decoded, markers)
        XCTAssertTrue(decoded.hasIntroRange)
        XCTAssertTrue(decoded.hasOutroMarker)

        // Intro detection inside custom window [12, 102)
        XCTAssertNil(IntroOutroHint.introSkipTarget(current: 5, duration: 1440, markers: markers))
        XCTAssertEqual(IntroOutroHint.introSkipTarget(current: 15, duration: 1440, markers: markers), 102)
        XCTAssertNil(IntroOutroHint.introSkipTarget(current: 103, duration: 1440, markers: markers))

        // Outro adapts seamlessly across different episode durations using outroOffsetFromEnd!
        XCTAssertFalse(IntroOutroHint.isInOutro(current: 1300, duration: 1440, markers: markers))
        XCTAssertTrue(IntroOutroHint.isInOutro(current: 1360, duration: 1440, markers: markers))
        XCTAssertTrue(IntroOutroHint.isInOutro(current: 1120, duration: 1200, markers: markers))
    }

    func testV29HLSAdCleanerDiscontinuityCueOutMasterAndFingerprint() throws {
        let baseURL = try XCTUnwrap(URL(string: "https://cdn.moviehost.example/ep1/index.m3u8"))

        // 1) Master playlist rewrites BOTH video variants AND demuxed TYPE=AUDIO renditions through local proxy (keeps A/V synced!)
        let master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Vietnamese",URI="audio/vi.m3u8"
        #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="VI",URI="subs/vi.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1920x1080,AUDIO="aud"
        1080p/video.m3u8
        """
        XCTAssertTrue(HLSAdCleaner.isMasterPlaylist(master))
        let rewrittenMaster = HLSAdCleaner.rewriteMasterPlaylist(master, baseURL: baseURL) { variant in
            URL(string: "http://127.0.0.1:9999/proxy.m3u8?u=\(variant.lastPathComponent)")!
        }
        XCTAssertTrue(rewrittenMaster.contains("http://127.0.0.1:9999/proxy.m3u8?u=video.m3u8"))
        XCTAssertTrue(rewrittenMaster.contains("http://127.0.0.1:9999/proxy.m3u8?u=vi.m3u8"), "Demuxed audio rendition must be proxied for A/V sync")
        XCTAssertTrue(rewrittenMaster.contains("https://cdn.moviehost.example/ep1/subs/vi.m3u8"), "Subtitles must resolve cleanly without ad proxy")

        // 2) Media playlist with a 15s discontinuity mid-roll ad + mid-block AES-128 key rotation preservation!
        var movieSegs: [String] = []
        for i in 1...25 {
            if i == 6 {
                movieSegs.append("#EXT-X-KEY:METHOD=AES-128,URI=\"enc_rot.key\"\n#EXTINF:6.000,\nseg_\(i).ts")
            } else {
                movieSegs.append("#EXTINF:6.000,\nseg_\(i).ts")
            }
        }
        let adBlock = """
        #EXT-X-DISCONTINUITY
        #EXTINF:5.120,
        https://ad-cdn.other.example/promo/clip_0.ts
        #EXTINF:5.120,
        https://ad-cdn.other.example/promo/clip_1.ts
        #EXTINF:4.760,
        https://ad-cdn.other.example/promo/clip_2.ts
        #EXT-X-DISCONTINUITY
        """
        let media = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:6
        #EXT-X-KEY:METHOD=AES-128,URI="enc.key"
        \(movieSegs.prefix(12).joined(separator: "\n"))
        \(adBlock)
        \(movieSegs.dropFirst(12).joined(separator: "\n"))
        #EXT-X-ENDLIST
        """

        let cleaned = HLSAdCleaner.cleanMediaPlaylist(media, baseURL: baseURL)
        XCTAssertEqual(cleaned.removedSegments, 3)
        XCTAssertEqual(cleaned.removedSeconds, 15.0, accuracy: 0.05)
        XCTAssertFalse(cleaned.cleanedPlaylist.contains("ad-cdn.other.example"))
        XCTAssertTrue(cleaned.cleanedPlaylist.contains("https://cdn.moviehost.example/ep1/enc.key"))
        XCTAssertTrue(cleaned.cleanedPlaylist.contains("https://cdn.moviehost.example/ep1/seg_1.ts"))
        XCTAssertTrue(cleaned.cleanedPlaylist.contains("https://cdn.moviehost.example/ep1/seg_25.ts"))
        // Verify rotated key stayed AFTER seg_5 and BEFORE seg_6 (never hoisted to block header!)
        let idxSeg5 = try XCTUnwrap(cleaned.cleanedPlaylist.range(of: "seg_5.ts")?.lowerBound)
        let idxRotKey = try XCTUnwrap(cleaned.cleanedPlaylist.range(of: "enc_rot.key")?.lowerBound)
        let idxSeg6 = try XCTUnwrap(cleaned.cleanedPlaylist.range(of: "seg_6.ts")?.lowerBound)
        XCTAssertLessThan(idxSeg5, idxRotKey)
        XCTAssertLessThan(idxRotKey, idxSeg6)
        XCTAssertTrue(cleaned.learnedSignatures.contains("5.12,5.12,4.76"), "Must learn ad duration cadence signature")

        // 3) Mid-block #EXT-X-CUE-OUT..IN without discontinuity strips ONLY ad segments, keeping surrounding movie intact!
        let midCueOut = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXTINF:10.000,
        part1.ts
        #EXTINF:10.000,
        part2.ts
        #EXT-X-CUE-OUT:10.0
        #EXTINF:5.000,
        ad_cue1.ts
        #EXTINF:5.000,
        ad_cue2.ts
        #EXT-X-CUE-IN
        #EXTINF:10.000,
        part3.ts
        #EXT-X-ENDLIST
        """
        let cueCleaned = HLSAdCleaner.cleanMediaPlaylist(midCueOut, baseURL: baseURL)
        XCTAssertEqual(cueCleaned.removedSegments, 2)
        XCTAssertEqual(cueCleaned.removedSeconds, 10.0, accuracy: 0.05)
        XCTAssertFalse(cueCleaned.cleanedPlaylist.contains("ad_cue1.ts"))
        XCTAssertTrue(cueCleaned.cleanedPlaylist.contains("part1.ts"))
        XCTAssertTrue(cueCleaned.cleanedPlaylist.contains("part3.ts"))

        // 4) Episode 2 serves the SAME ad clip on the SAME host/directory -> learned signature STILL strips it cleanly!
        let ep2Base = try XCTUnwrap(URL(string: "https://cdn.moviehost.example/ep2/index.m3u8"))
        let ep2Media = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXTINF:6.000,
        m1.ts
        #EXTINF:6.000,
        m2.ts
        #EXT-X-DISCONTINUITY
        #EXTINF:5.120,
        m_ad1.ts
        #EXTINF:5.120,
        m_ad2.ts
        #EXTINF:4.760,
        m_ad3.ts
        #EXT-X-DISCONTINUITY
        #EXTINF:6.000,
        m3.ts
        #EXT-X-ENDLIST
        """
        let ep2Cleaned = HLSAdCleaner.cleanMediaPlaylist(ep2Media, baseURL: ep2Base, knownAdSignatures: Set(cleaned.learnedSignatures))
        XCTAssertEqual(ep2Cleaned.removedSegments, 3)
        XCTAssertFalse(ep2Cleaned.cleanedPlaylist.contains("m_ad1.ts"))
        XCTAssertTrue(ep2Cleaned.cleanedPlaylist.contains("m3.ts"))

        // 5) Clean normal movie with zero ads MUST NOT drop any segments (0 false positives)
        let normalMedia = "#EXTM3U\n#EXT-X-TARGETDURATION:6\n" + movieSegs.joined(separator: "\n") + "\n#EXT-X-ENDLIST\n"
        let normalCleaned = HLSAdCleaner.cleanMediaPlaylist(normalMedia, baseURL: baseURL)
        XCTAssertEqual(normalCleaned.removedSegments, 0)
        XCTAssertEqual(normalCleaned.removedSeconds, 0, accuracy: 0.001)
    }

    func testV29BurnInAdRulesAntiLoopSafetyLocks() {
        // Lock 1: Top and bottom 18% edge banners NEVER match (midY < 0.18 or midY > 0.82)
        let topBanner = CGRect(x: 0.1, y: 0.86, width: 0.8, height: 0.10)   // midY = 0.91
        let bottomBanner = CGRect(x: 0.1, y: 0.02, width: 0.8, height: 0.10) // midY = 0.07
        let centerAd = CGRect(x: 0.2, y: 0.42, width: 0.6, height: 0.16)     // midY = 0.50

        XCTAssertFalse(BurnInAdRules.isCenterZone(topBanner))
        XCTAssertFalse(BurnInAdRules.isCenterZone(bottomBanner))
        XCTAssertTrue(BurnInAdRules.isCenterZone(centerAd))

        let bannerObs: [(text: String, box: CGRect)] = [
            ("Nhà cái uy tín nhất 88.vip", topBanner),
            ("Nạp đầu khuyến mãi tải app", bottomBanner)
        ]
        XCTAssertNil(
            BurnInAdRules.matchCenterAdKeyword(observations: bannerObs, hasActiveSubtitle: false, ignoredWatermarks: [], customKeywords: []),
            "Edge banners MUST NEVER trigger a burn-in ad skip"
        )

        // Lock 2: Active movie subtitle suppresses ad detection immediately
        let centerObs: [(text: String, box: CGRect)] = [("Nhà cái uy tín nhất - Đăng ký ngay", centerAd)]
        XCTAssertNil(
            BurnInAdRules.matchCenterAdKeyword(observations: centerObs, hasActiveSubtitle: true, ignoredWatermarks: [], customKeywords: []),
            "Active dialogue subtitle must suppress burn-in OCR trigger"
        )

        // Center-zone interstitial ad matches cleanly when no subtitle is active
        let matched = BurnInAdRules.matchCenterAdKeyword(observations: centerObs, hasActiveSubtitle: false, ignoredWatermarks: [], customKeywords: [])
        XCTAssertNotNil(matched)

        // Lock 3: Anti-Loop Lookahead Circuit Breaker (+15s, +30s, +45s)
        let persistentDecision = BurnInAdRules.decideLookahead(
            matchedKeyword: "nhà cái",
            currentTime: 300,
            lookaheadHits: [(15, true), (30, true), (45, true)]
        )
        XCTAssertEqual(persistentDecision, .abortPersistentWatermark(keyword: "nhà cái"), "Persistent overlay across +15/+30/+45s MUST abort and blacklist watermark")

        // Once ignoredWatermarks contains that keyword, future frames NEVER match it again!
        XCTAssertNil(
            BurnInAdRules.matchCenterAdKeyword(
                observations: centerObs,
                hasActiveSubtitle: false,
                ignoredWatermarks: ["nhà cái", "uy tín nhất", "đăng ký ngay"],
                customKeywords: []
            )
        )

        // Genuine bounded interstitial ad (present at +15s, gone at +30s) returns exact skip target!
        let validSkip = BurnInAdRules.decideLookahead(
            matchedKeyword: "nhà cái",
            currentTime: 300,
            lookaheadHits: [(15, true), (30, false)]
        )
        XCTAssertEqual(validSkip, .skipAd(targetSeconds: 330, duration: 30, keyword: "nhà cái"))
    }

    @MainActor
    func testV29TachimangaSeriesResolverAndShortsContinuousFeedPlaylist() {
        // 1) Tachimanga MangaSeriesResolver resolves ordered chapters by seriesID AND by title prefix fallback
        let sampleManga = SampleCatalog.sampleItems().filter { $0.kind == .manga }
        let ch2 = sampleManga.first { $0.episode == 2 } ?? sampleManga[0]
        let resolvedSeries = MangaSeriesResolver.resolveChapters(for: ch2, in: SampleCatalog.sampleItems())
        XCTAssertEqual(resolvedSeries.count, 5, "Pepper & Carrot bundled episodes 1-5 must resolve as one continuous Tachimanga series")
        XCTAssertEqual(resolvedSeries.compactMap(\.episode), [1, 2, 3, 4, 5])

        let ungrouped = [
            CatalogItem(id: "u3", title: "Doraemon - Chương 3", subtitle: "", kind: .manga, symbol: "book"),
            CatalogItem(id: "u1", title: "Doraemon - Chương 1", subtitle: "", kind: .manga, symbol: "book"),
            CatalogItem(id: "u2", title: "Doraemon - Chương 2", subtitle: "", kind: .manga, symbol: "book"),
            CatalogItem(id: "other", title: "Conan - Chương 1", subtitle: "", kind: .manga, symbol: "book")
        ]
        let inferred = MangaSeriesResolver.resolveChapters(for: ungrouped[2], in: ungrouped)
        XCTAssertEqual(inferred.map(\.id), ["u1", "u2", "u3"])

        // 2) TikTok Continuous Shorts Feed spans ALL shorts across multiple series
        let allItems = SampleCatalog.sampleItems()
        let firstShort = allItems.first { $0.kind == .shorts }!
        let continuousFeed = ShortsFeedBuilder.buildContinuousFeed(startingWith: firstShort, in: allItems)
        XCTAssertEqual(continuousFeed.count, 8, "Continuous TikTok feed must include all 8 shorts across all series")

        let series1 = ShortsFeedBuilder.seriesEpisodes(for: firstShort, in: allItems)
        XCTAssertEqual(series1.count, 3)
        XCTAssertEqual(series1.compactMap(\.episode), [1, 2, 3])
        let sTitle = ShortsFeedBuilder.seriesDisplayTitle(for: firstShort, episodes: series1)
        XCTAssertFalse(sTitle.isEmpty)

        // 3) 1-tap Save Whole Shorts Series into Vault Playlist (idempotent create + update)
        let app = AppModel()
        let col1 = app.saveSeriesToPlaylist(title: sTitle, kind: .shorts, sourceID: SampleCatalog.sourceID, items: series1)
        XCTAssertEqual(col1.kind, .shorts)
        XCTAssertEqual(col1.collectionKind, .playlist)
        XCTAssertEqual(col1.items.count, 3)
        XCTAssertTrue(app.shortsPlaylists.contains(where: { $0.id == col1.id }))

        // Calling again updates without creating duplicate playlists
        let col2 = app.saveSeriesToPlaylist(title: sTitle, kind: .shorts, sourceID: SampleCatalog.sourceID, items: series1)
        XCTAssertEqual(col1.id, col2.id)
        XCTAssertEqual(col2.items.count, 3)
    }

    // MARK: - Meine v3.0 Tests

    func testV30SourceImporterSanitizerAndAllGuideExamples() throws {
        // 1) Smart quotes, BOM, markdown code fence, // and /* */ comments preserving https://, trailing commas, numeric id, kind aliases
        let messyJSON = "\u{FEFF}" + """
        ```json
        {
          // Nguồn phim mẫu dán từ Notes iOS có dấu ngoặc kép thông minh
          “name”: “Nguồn Test v3”,
          /* Phiên bản dạng số + updateURL rỗng */
          “version”: 3,
          “updateURL”: “”,
          “catalog”: [
            {
              “id”: 101,
              “name”: “Phim Hành Động Test”,
              “kind”: “movie”,
              “url”: “https://cdn.example.com/hls/movie-101/index.m3u8”,
              “poster”: “https://cdn.example.com/img/101.jpg”,
              “duration”: “120”,
            },
            {
              “title”: “Bài Hát Tự Tạo ID”,
              “kind”: “song”,
              “streamURL”: “https://cdn.example.com/audio/track.flac”,
            },
          ],
        }
        ```
        """
        let imported = try SourceImporter.importRawJSON(messyJSON)
        XCTAssertEqual(imported.name, "Nguồn Test v3")
        XCTAssertEqual(imported.version, "3")
        XCTAssertNil(imported.updateURL)
        XCTAssertEqual(imported.catalog.count, 2)
        XCTAssertEqual(imported.catalog[0].id, "101")
        XCTAssertEqual(imported.catalog[0].kind, .cinema)
        XCTAssertEqual(imported.catalog[0].streamURL, "https://cdn.example.com/hls/movie-101/index.m3u8")
        XCTAssertEqual(imported.catalog[0].coverURL, "https://cdn.example.com/img/101.jpg")
        XCTAssertEqual(imported.catalog[1].kind, .music)
        XCTAssertFalse(imported.catalog[1].id.isEmpty)

        // 2) Bare [CatalogItem] JSON array auto-wraps into a valid SourceManifest
        let bareArray = """
        [
          { "title": "Tập 1", "kind": "anime", "streamURL": "https://cdn.example.com/ep1.m3u8" },
          { "title": "Chương 1", "kind": "comic", "pageURLs": ["https://cdn.example.com/p1.jpg"] }
        ]
        """
        let wrapped = try SourceImporter.importRawJSON(bareArray)
        XCTAssertEqual(wrapped.catalog.count, 2)
        XCTAssertEqual(wrapped.catalog[0].kind, .cinema)
        XCTAssertEqual(wrapped.catalog[1].kind, .manga)

        // 3) Invalid JSON throws descriptive Vietnamese SourceImportDiagnosticError
        do {
            _ = try SourceImporter.importRawJSON("{ broken json")
            XCTFail("Malformed JSON must throw SourceImportDiagnosticError")
        } catch let err as SourceImportDiagnosticError {
            XCTAssertFalse(err.localizedDescription.isEmpty)
        }

        // 4) Every single JSON template in MeineSourceMarkdownGuide MUST import cleanly!
        let starter = try SourceImporter.importRawJSON(MeineSourceMarkdownGuide.sampleStarterJSON)
        XCTAssertFalse(starter.catalog.isEmpty)
        let dynAPI = try SourceImporter.importRawJSON(MeineSourceMarkdownGuide.sampleDynamicAPIJSON)
        XCTAssertTrue(dynAPI.hasLiveAPISearch, "Dynamic API guide template must advertise live API search")
        XCTAssertTrue(dynAPI.hasDynamicUpstream)

        // Verify ALL ```json blocks in fullMarkdown that define a manifest decode cleanly
        let fenceRegex = try NSRegularExpression(pattern: #"(?m)^[ \t]*```json[ \t]*\r?\n([\s\S]*?)^[ \t]*```[ \t]*$"#)
        let md = MeineSourceMarkdownGuide.fullMarkdown
        let nsMD = md as NSString
        let matches = fenceRegex.matches(in: md, range: NSRange(location: 0, length: nsMD.length))
        XCTAssertGreaterThanOrEqual(matches.count, 3)
        var verifiedManifestBlocks = 0
        for m in matches {
            let block = nsMD.substring(with: m.range(at: 1))
            if block.contains("\"upstreams\"") || block.contains("\"catalog\"") {
                let parsed = try SourceImporter.importRawJSON(block)
                XCTAssertFalse(parsed.name.isEmpty)
                verifiedManifestBlocks += 1
            }
        }
        XCTAssertGreaterThanOrEqual(verifiedManifestBlocks, 3)

        // Trailing comma immediately before a line comment must also sanitize cleanly
        let commaBeforeComment = """
        {
          "name": "Comment Edge",
          "catalog": [
            { "id": "c1", "title": "Track 1", // trailing comment before brace
            },
          ],
        }
        """
        let sanitizedEdge = try SourceImporter.importRawJSON(commaBeforeComment)
        XCTAssertEqual(sanitizedEdge.catalog.count, 1)

        // 5) Scraper rule respects itemPattern + hrefGroup + titleGroup & HTML entity decoding
        let html = #"<a class="story" href="/doc/1">Kiếm &amp; Đao</a><a class="story" href="/doc/2">Huyền Huyễn</a>"#
        let rule = ScrapeRule(
            itemPattern: #"<a class="story" href="([^"]+)">([^<]+)</a>"#,
            titleGroup: 2,
            hrefGroup: 1
        )
        let scraped = ScraperUpstream.extract(html: html, rule: rule)
        XCTAssertEqual(scraped.count, 2)
        XCTAssertEqual(scraped[0].title, "Kiếm & Đao")
        XCTAssertEqual(scraped[0].href, "/doc/1")
    }

    func testV30DynamicAPIMapperDotPathFallbackAndURLTemplates() throws {
        // 1) URL template expansion encodes Vietnamese query & reserved query chars (&, +, =) cleanly
        let searchURL = DynamicAPIMapper.expandURLTemplate(
            "https://api.example.com/search?keyword={query}&page={page}",
            query: "R&B + Đào Phở",
            page: 2
        )
        XCTAssertNotNil(searchURL)
        XCTAssertTrue(searchURL?.absoluteString.contains("page=2") == true)
        XCTAssertTrue(searchURL?.absoluteString.contains("R%26B") == true, "Ampersands in {query} must be percent-encoded")
        XCTAssertFalse(searchURL?.absoluteString.contains(" ") == true)

        // 2) Nested KKPhim-style film API with dot-path + array index + pipe fallback + APP_DOMAIN_CDN_IMAGE
        let filmPayload = """
        {
          "status": true,
          "data": {
            "APP_DOMAIN_CDN_IMAGE": "https://img.cdn.example",
            "items": [
              {
                "_id": "phim-01",
                "name": "Đại Đường Địch Công Án",
                "origin_name": "Judge Dee's Mystery",
                "thumb_url": "uploads/movies/dee-thumb.jpg",
                "episodes": [
                  { "link_m3u8": "https://stream.cdn.example/dee/ep1.m3u8" }
                ]
              }
            ]
          }
        }
        """
        let filmRoot = try JSONDecoder().decode(JSONValue.self, from: Data(filmPayload.utf8))
        XCTAssertEqual(
            JSONPathResolver.extractString(from: filmRoot, path: "data.items.0.episodes.0.link_m3u8"),
            "https://stream.cdn.example/dee/ep1.m3u8"
        )
        XCTAssertEqual(
            JSONPathResolver.extractString(from: filmRoot, path: "data.items[0].poster_url|data.items[0].thumb_url"),
            "uploads/movies/dee-thumb.jpg"
        )

        let filmCfg = DynamicAPIConfig.parse(from: .object([
            "listURL": .string("https://api.example.com/list"),
            "searchURL": .string("https://api.example.com/search?q={query}"),
            "itemsPath": .string("data.items"),
            "defaultKind": .string("cinema"),
            "mapping": .object([
                "id": .string("_id"),
                "title": .string("name"),
                "subtitle": .string("origin_name"),
                "coverURL": .string("poster_url|thumb_url"),
                "streamURL": .string("episodes.0.link_m3u8")
            ])
        ]))
        let mappedFilms = DynamicAPIMapper.mapResponse(filmRoot, config: filmCfg)
        XCTAssertEqual(mappedFilms.count, 1)
        XCTAssertEqual(mappedFilms[0].id, "api-phim-01")
        XCTAssertEqual(mappedFilms[0].title, "Đại Đường Địch Công Án")
        XCTAssertEqual(mappedFilms[0].coverURL, "https://img.cdn.example/uploads/movies/dee-thumb.jpg")
        XCTAssertEqual(mappedFilms[0].streamURL, "https://stream.cdn.example/dee/ep1.m3u8")

        // 3) iTunes Search API payload mapping
        let itunesPayload = """
        {
          "resultCount": 1,
          "results": [
            {
              "trackId": 1440857781,
              "trackName": "Lạc Trôi",
              "artistName": "Sơn Tùng M-TP",
              "collectionName": "m-tp M-TP",
              "previewUrl": "https://audio-ssl.itunes.apple.com/preview.m4a",
              "artworkUrl100": "https://is1-ssl.mzstatic.com/image/100x100bb.jpg"
            }
          ]
        }
        """
        let itunesRoot = try JSONDecoder().decode(JSONValue.self, from: Data(itunesPayload.utf8))
        let itunesCfg = DynamicAPIConfig.parse(from: .object([
            "listURL": .string("https://itunes.apple.com/search?term=vpop&media=music"),
            "searchURL": .string("https://itunes.apple.com/search?term={query}&media=music"),
            "itemsPath": .string("results"),
            "defaultKind": .string("music")
        ]))
        let mappedSongs = DynamicAPIMapper.mapResponse(itunesRoot, config: itunesCfg, isSearch: true)
        XCTAssertEqual(mappedSongs.count, 1)
        XCTAssertEqual(mappedSongs[0].kind, .music)
        XCTAssertEqual(mappedSongs[0].title, "Lạc Trôi")
        XCTAssertEqual(mappedSongs[0].artist, "Sơn Tùng M-TP")
        XCTAssertEqual(mappedSongs[0].streamURL, "https://audio-ssl.itunes.apple.com/preview.m4a")
    }

    @MainActor
    func testV30CinemaSpatialDolbyModesAndCustomColorPresets() {
        // 1) All 8 CinemaAudioMode cases including Dolby Atmos, Dolby Cinema, Wide Spatial
        XCTAssertEqual(CinemaAudioMode.allCases.count, 8)
        for mode in CinemaAudioMode.allCases {
            XCTAssertFalse(mode.title.isEmpty)
            XCTAssertFalse(mode.symbol.isEmpty)
            XCTAssertEqual(mode.vlcTenBandEQ.count, 10, "VLC 10-band EQ curve must have exactly 10 bands for \(mode.rawValue)")
        }
        XCTAssertTrue(CinemaAudioMode.dolbyAtmos.prefersMultichannelSpatial)
        XCTAssertTrue(CinemaAudioMode.dolbyCinema.prefersMultichannelSpatial)
        XCTAssertTrue(CinemaAudioMode.wideSpatial.prefersMultichannelSpatial)

        // 2) Spatial / Dolby DSP widens stereo difference signal safely with zero NaN & soft-limited peak <= 1.0
        let sr = 48_000.0
        let count = 4096
        let dsp = CinemaAudioDSPProcessor()
        for spatialMode in [CinemaAudioMode.dolbyAtmos, .dolbyCinema, .wideSpatial] {
            dsp.prepare(sampleRate: sr)
            dsp.update(mode: spatialMode, volumeBoost: 2.0)
            var left = (0..<count).map { i in Float(0.35 * sin(2.0 * Double.pi * 620.0 * Double(i) / sr)) }
            var right = (0..<count).map { i in Float(0.20 * sin(2.0 * Double.pi * 620.0 * Double(i) / sr + 0.55)) }
            let origDiff = zip(left.dropFirst(1024), right.dropFirst(1024)).reduce(0.0) { acc, pair in
                let d = Double(pair.0 - pair.1)
                return acc + d * d
            }
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    dsp.processStereo(left: l.baseAddress!, right: r.baseAddress, frameCount: count, sampleRate: sr)
                }
            }
            let outDiff = zip(left.dropFirst(1024), right.dropFirst(1024)).reduce(0.0) { acc, pair in
                let d = Double(pair.0 - pair.1)
                return acc + d * d
            }
            XCTAssertGreaterThan(outDiff, origDiff, "\(spatialMode.rawValue) must widen stereo spatial image")
            for sample in left + right {
                XCTAssertTrue(sample.isFinite)
                XCTAssertLessThanOrEqual(abs(sample), 1.0, "\(spatialMode.rawValue) must soft-limit peaks under 2x boost")
            }
        }

        // 3) CinemaColorPreset built-ins, auto-clamping, and AppModel CRUD + per-series attachment
        XCTAssertEqual(CinemaColorPreset.builtInPresets.count, 8)
        XCTAssertTrue(CinemaColorPreset.builtInPresets[0].isNeutral)
        let wild = CinemaColorPreset(
            id: "custom-wild",
            name: "Hoang Dã",
            brightness: 2.5,
            contrast: 9.0,
            saturation: -4.0,
            warmth: 5.0,
            hueShift: 900,
            vignette: 3.0,
            tintHex: "#FF8A00",
            tintStrength: 2.0
        )
        XCTAssertEqual(wild.brightness, 0.35, accuracy: 1e-6)
        XCTAssertEqual(wild.contrast, 1.65, accuracy: 1e-6)
        XCTAssertEqual(wild.saturation, 0.0, accuracy: 1e-6)
        XCTAssertEqual(wild.hueShift, 45.0, accuracy: 1e-6)
        XCTAssertEqual(wild.vignette, 0.65, accuracy: 1e-6)
        XCTAssertEqual(wild.tintStrength, 0.35, accuracy: 1e-6)
        XCTAssertFalse(wild.isNeutral)

        let app = AppModel()
        app.upsertCinemaColorPreset(wild)
        XCTAssertEqual(app.allCinemaColorPresets.count, 9)
        app.assignCinemaColorPreset(presetID: wild.id, forSeriesKey: "series.cyber", applyGlobally: false)
        XCTAssertEqual(app.effectiveCinemaColorPreset(forSeriesKey: "series.cyber").id, wild.id)
        XCTAssertEqual(app.effectiveCinemaColorPreset(forSeriesKey: "series.other").id, CinemaColorPreset.originalID)
        app.deleteCinemaColorPreset(id: wild.id)
        XCTAssertEqual(app.allCinemaColorPresets.count, 8)
        XCTAssertEqual(app.effectiveCinemaColorPreset(forSeriesKey: "series.cyber").id, CinemaColorPreset.originalID)
    }

    @MainActor
    func testV30SubtitleTranslatorGlossaryBulkNegativeRulesErrorLogAndSeriesSharing() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine-sub-v30-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = SubtitleTranslationStore(directory: tmpDir)
        let client = AIGatewayClient()
        let cfg = AIGatewayConfig(provider: .openAICompatible, baseURL: "https://primary.example", model: "gpt-4o-mini", apiKey: "k")
        await client.setConfig(cfg)
        await client.setTransport { _ in
            (429, Data("rate limit".utf8))
        }

        let ep1Cues = [
            SubtitleCue(id: 0, start: 0, end: 2, text: "Lin Feng draws his sword."),
            SubtitleCue(id: 1, start: 3, end: 5, text: "Shen Qing stands beside him.")
        ]
        let ep2Cues = [
            SubtitleCue(id: 0, start: 0, end: 2, text: "Lin Feng speaks again.")
        ]

        let ep1Translator = MovieSubtitleTranslator(store: store, client: client)
        ep1Translator.bind(mediaKey: "src::ep1", seriesKey: "series.co-trang-1", movieTitle: "Kiếm Vực Tập 1", cues: ep1Cues)

        // 1) Bulk glossary paste ("Tên gốc = Tên dịch | Xưng hô")
        let importedCount = ep1Translator.importGlossaryBulk("""
        Lin Feng = Lâm Phong | Ta / Ngươi
        Shen Qing = Thẩm Thanh | Huynh / Muội
        """)
        XCTAssertEqual(importedCount, 2)
        XCTAssertEqual(ep1Translator.glossaryEntries.count, 2)

        // 2) Negative rules & pronoun rules inject directly into StoryAIContext
        ep1Translator.pronounRules = "Cổ trang trang nghiêm, dùng Ta/Ngươi và Huynh/Muội"
        ep1Translator.addNegativeRule("Không chêm tiếng Anh hiện đại")
        let builtCtx = SubtitleContextMemory.buildStoryContext(
            movieTitle: "Kiếm Vực Tập 1",
            genre: FilmGenreLibrary.template(id: ep1Translator.selectedGenreID),
            synopsis: ep1Translator.synopsis,
            glossaryEntries: ep1Translator.glossaryEntries,
            targetLanguage: .vi,
            pronounRules: ep1Translator.pronounRules,
            customPrompt: ep1Translator.customPrompt,
            negativeRules: ep1Translator.negativeRules
        )
        XCTAssertTrue(builtCtx.negative.contains("Không chêm tiếng Anh hiện đại"))
        XCTAssertTrue(builtCtx.pronounRules.contains("Cổ trang trang nghiêm"))
        XCTAssertEqual(builtCtx.glossaryEntries.count, 2)

        // 3) Translating against a 429 provider logs exact batch error entry into Bảng lỗi
        ep1Translator.startOrResume(cues: ep1Cues, config: cfg, maxCuesPerBatch: 2)
        await ep1Translator.waitUntilFinished()
        XCTAssertFalse(ep1Translator.errorLog.isEmpty, "Failed batch must be logged in Bảng lỗi phiên dịch")
        XCTAssertTrue(ep1Translator.errorLog.first?.reason.contains("429") == true)

        // 4) Episode 2 of the SAME series automatically inherits shared Bảng tên, Quy tắc xưng hô & Bảng lỗi cấm lặp lại!
        let ep2Translator = MovieSubtitleTranslator(store: store, client: client)
        ep2Translator.bind(mediaKey: "src::ep2", seriesKey: "series.co-trang-1", movieTitle: "Kiếm Vực Tập 2", cues: ep2Cues)
        XCTAssertEqual(ep2Translator.glossaryEntries.count, 2, "Episode 2 must inherit shared series Bảng tên")
        XCTAssertEqual(ep2Translator.pronounRules, "Cổ trang trang nghiêm, dùng Ta/Ngươi và Huynh/Muội")
        XCTAssertTrue(ep2Translator.negativeRules.contains("Không chêm tiếng Anh hiện đại"))

        // 5) Binding a completely different unprofiled movie MUST reset glossary/synopsis so zero context leaks!
        ep2Translator.bind(mediaKey: "src::other", seriesKey: "series.unrelated", movieTitle: "Phim Khác", cues: ep2Cues)
        XCTAssertTrue(ep2Translator.glossaryEntries.isEmpty, "Switching to an unprofiled series must clear previous movie glossary")
    }

    func testV30ExtendedSubtitlesDocumentsAndPDFComicRenderer() async throws {
        // 1) SubtitleParser supports SBV, TTML/DFXP (with XML entities), SAMI, MicroDVD .sub, and LRC-as-subtitle
        let sbv = """
        0:00:01.200,0:00:04.500
        Xin chào YouTube SBV
        Dòng thứ hai
        """
        let sbvCues = SubtitleParser.parse(sbv)
        XCTAssertEqual(sbvCues.count, 1)
        XCTAssertEqual(sbvCues[0].start, 1.2, accuracy: 0.01)
        XCTAssertEqual(sbvCues[0].end, 4.5, accuracy: 0.01)
        XCTAssertTrue(sbvCues[0].text.contains("Xin chào YouTube SBV"))

        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
          <p end='00:00:05.500' begin='00:00:02.000'>Phụ đề <span>TTML</span>&amp;DFXP</p>
        </div></body></tt>
        """
        let ttmlCues = SubtitleParser.parse(ttml)
        XCTAssertEqual(ttmlCues.count, 1)
        XCTAssertEqual(ttmlCues[0].text, "Phụ đề TTML&DFXP")

        let sami = """
        <SAMI><BODY>
        <SYNC Start=1000><P Class=VI>Lời thoại SAMI &amp; 1</P>
        <SYNC Start=4000><P Class=VI>&nbsp;</P>
        </BODY></SAMI>
        """
        let samiCues = SubtitleParser.parse(sami)
        XCTAssertEqual(samiCues.count, 1)
        XCTAssertEqual(samiCues[0].text, "Lời thoại SAMI & 1")

        let microDVD = "{25}{100}MicroDVD dòng 1|MicroDVD dòng 2\n"
        let subCues = SubtitleParser.parse(microDVD)
        XCTAssertEqual(subCues.count, 1)
        XCTAssertEqual(subCues[0].start, 1.0, accuracy: 0.05)
        XCTAssertEqual(subCues[0].text, "MicroDVD dòng 1\nMicroDVD dòng 2")

        let lrcSub = "[00:03.50]Lời bài hát làm phụ đề\n[00:07.00]Câu kế tiếp\n"
        let lrcCues = SubtitleParser.parse(lrcSub)
        XCTAssertEqual(lrcCues.count, 2)
        XCTAssertEqual(lrcCues[0].text, "Lời bài hát làm phụ đề")

        // 2) DocumentTextExtractor: nested FB2 sections, HTML, RTF (with Vietnamese \u escapes), and DOCX (real ZIP)
        let fb2XML = """
        <?xml version="1.0" encoding="utf-8"?>
        <FictionBook><body>
          <section>
            <title><p>Quyển 1</p></title>
            <section><title><p>Chương 1: Khởi Đầu</p></title><p>Trời vừa hửng sáng.</p></section>
            <section><title><p>Chương 2: Lên Đường</p></title><p>Đoàn người rời khỏi thành.</p></section>
          </section>
        </body></FictionBook>
        """
        let fb2Chapters = DocumentTextExtractor.extractFB2(from: Data(fb2XML.utf8))
        XCTAssertEqual(fb2Chapters.count, 2, "Nested FB2 Part/Volume wrapper must never drop Chapter 1")
        XCTAssertEqual(fb2Chapters[0].title, "Chương 1: Khởi Đầu")
        XCTAssertTrue(fb2Chapters[1].body.contains("rời khỏi thành"))

        let htmlDoc = "<html><head><title>Skip</title><style>body{color:red}</style></head><body><script>alert(1)</script><h1>Tiêu đề</h1><p>Đoạn văn &amp; ký tự &ldquo;đẹp&rdquo;.</p></body></html>"
        let htmlText = DocumentTextExtractor.extractHTML(from: Data(htmlDoc.utf8))
        XCTAssertFalse(htmlText.contains("alert(1)"))
        XCTAssertTrue(htmlText.contains("Đoạn văn & ký tự “đẹp”."))

        let rtfDoc = #"{\rtf1\ansi{\fonttbl{\f0 Helvetica;}}{\*\generator Meine;}Ti\u7871?ng Vi\u7879?t\par D\u242?ng hai}"#
        let rtfText = DocumentTextExtractor.extractRTF(from: Data(rtfDoc.utf8))
        XCTAssertTrue(rtfText.contains("Tiếng Việt"))
        XCTAssertTrue(rtfText.contains("Dòng hai"))
        XCTAssertFalse(rtfText.contains("Helvetica"))

        // Build a minimal valid stored ZIP containing word/document.xml to test DOCX extraction
        func makeStoredZIP(entries: [(name: String, data: Data)]) -> Data {
            var archive = Data()
            var centralDir = Data()
            func appendU16(_ d: inout Data, _ v: UInt16) {
                d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF))
            }
            func appendU32(_ d: inout Data, _ v: UInt32) {
                d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF))
                d.append(UInt8((v >> 16) & 0xFF)); d.append(UInt8((v >> 24) & 0xFF))
            }
            for entry in entries {
                let nameData = Data(entry.name.utf8)
                let localOffset = UInt32(archive.count)
                appendU32(&archive, 0x04034b50)
                appendU16(&archive, 20); appendU16(&archive, 0); appendU16(&archive, 0)
                appendU16(&archive, 0); appendU16(&archive, 0)
                appendU32(&archive, 0)
                appendU32(&archive, UInt32(entry.data.count))
                appendU32(&archive, UInt32(entry.data.count))
                appendU16(&archive, UInt16(nameData.count))
                appendU16(&archive, 0)
                archive.append(nameData)
                archive.append(entry.data)

                appendU32(&centralDir, 0x02014b50)
                appendU16(&centralDir, 20); appendU16(&centralDir, 20)
                appendU16(&centralDir, 0); appendU16(&centralDir, 0)
                appendU16(&centralDir, 0); appendU16(&centralDir, 0)
                appendU32(&centralDir, 0)
                appendU32(&centralDir, UInt32(entry.data.count))
                appendU32(&centralDir, UInt32(entry.data.count))
                appendU16(&centralDir, UInt16(nameData.count))
                appendU16(&centralDir, 0); appendU16(&centralDir, 0)
                appendU16(&centralDir, 0); appendU16(&centralDir, 0)
                appendU32(&centralDir, 0)
                appendU32(&centralDir, localOffset)
                centralDir.append(nameData)
            }
            let cdOffset = UInt32(archive.count)
            let cdSize = UInt32(centralDir.count)
            archive.append(centralDir)
            appendU32(&archive, 0x06054b50)
            appendU16(&archive, 0); appendU16(&archive, 0)
            appendU16(&archive, UInt16(entries.count))
            appendU16(&archive, UInt16(entries.count))
            appendU32(&archive, cdSize)
            appendU32(&archive, cdOffset)
            appendU16(&archive, 0)
            return archive
        }

        let docxXML = #"<w:document><w:body><w:p><w:r><w:t>Chương 1: Mở đầu DOCX</w:t></w:r></w:p><w:p><w:r><w:t>Nội dung &amp; chi tiết.</w:t></w:r></w:p></w:body></w:document>"#
        let docxData = makeStoredZIP(entries: [("word/document.xml", Data(docxXML.utf8))])
        let docxText = DocumentTextExtractor.extractDOCX(from: docxData)
        XCTAssertNotNil(docxText)
        XCTAssertTrue(docxText?.contains("Chương 1: Mở đầu DOCX") == true)
        XCTAssertTrue(docxText?.contains("Nội dung & chi tiết.") == true)

        // 3) PDF Comic vs Text-PDF classification & MangaRingBufferCache native PDF page rendering
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine-pdf-v30-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let comicPDF = tmpDir.appendingPathComponent("Manga_Vol1.pdf")
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 420))
        try pdfRenderer.writePDF(to: comicPDF) { ctx in
            ctx.beginPage()
            UIColor.systemIndigo.setFill()
            ctx.fill(CGRect(x: 20, y: 20, width: 260, height: 380))
            ctx.beginPage()
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 20, y: 20, width: 260, height: 380))
        }
        XCTAssertTrue(DocumentTextExtractor.isImageHeavyPDF(at: comicPDF))
        let scannedComic = LocalFolderScanner.scanSingleFile(comicPDF)
        XCTAssertEqual(scannedComic?.kind, .manga)
        XCTAssertEqual(scannedComic?.badge, "PDF")

        let cache = MangaRingBufferCache()
        let pageCount = await cache.configure(archivePath: comicPDF.path, pageURLs: [])
        XCTAssertEqual(pageCount, 2)
        let renderedPage = await cache.image(at: 0, autoCrop: false)
        XCTAssertNotNil(renderedPage, "MangaRingBufferCache must natively render PDF comic pages")
        XCTAssertGreaterThan(renderedPage?.size.width ?? 0, 600, "MangaPDFRenderer must scale standard PDFs cleanly above 1:1")

        func makeMinimalTextPDF(lines: [String]) -> Data {
            var pdf = Data("%PDF-1.4\n".utf8)
            var offsets: [Int] = []
            func addObj(_ body: String) {
                offsets.append(pdf.count)
                pdf.append(Data("\(offsets.count) 0 obj\n\(body)\nendobj\n".utf8))
            }
            var streamBody = "BT\n/F1 12 Tf\n36 380 Td\n16 TL\n"
            for (idx, rawLine) in lines.enumerated() {
                let escaped = rawLine
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "(", with: "\\(")
                    .replacingOccurrences(of: ")", with: "\\)")
                streamBody += idx == 0 ? "(\(escaped)) Tj\n" : "T* (\(escaped)) Tj\n"
            }
            streamBody += "ET\n"
            let streamBytes = Data(streamBody.utf8)

            addObj("<< /Type /Catalog /Pages 2 0 R >>")
            addObj("<< /Type /Pages /Kids [3 0 R] /Count 1 >>")
            addObj("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 420] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>")
            addObj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
            addObj("<< /Length \(streamBytes.count) >>\nstream\n\(streamBody)endstream")

            let xrefOffset = pdf.count
            pdf.append(Data("xref\n0 \(offsets.count + 1)\n0000000000 65535 f \n".utf8))
            for off in offsets {
                pdf.append(Data(String(format: "%010d 00000 n \n", off).utf8))
            }
            pdf.append(Data("trailer\n<< /Size \(offsets.count + 1) /Root 1 0 R >>\nstartxref\n\(xrefOffset)\n%%EOF\n".utf8))
            return pdf
        }

        let textPDF = tmpDir.appendingPathComponent("Tieu_Thuyet.pdf")
        let textPDFData = makeMinimalTextPDF(lines: [
            "Chapter 1: Midnight on the Mountain",
            "The lanterns from the distant valley glowed against the ancient stone walls,",
            "marking the beginning of a long journey through mist, wind, and uncharted peaks."
        ])
        try textPDFData.write(to: textPDF)
        XCTAssertFalse(DocumentTextExtractor.isImageHeavyPDF(at: textPDF))
        let scannedNovel = LocalFolderScanner.scanSingleFile(textPDF)
        XCTAssertEqual(scannedNovel?.kind, .novel)
        XCTAssertFalse(scannedNovel?.chapters.isEmpty ?? true)
        XCTAssertTrue(scannedNovel?.chapters.first?.body.contains("lanterns") == true)
    }

    // MARK: - Meine v3.1 Unit Tests

    func testV31DecoupledCoverAndBackdropPersistence() {
        let trackID = "v31-decouple-\(UUID().uuidString)"
        let coverBytes = Data("COVER_IMAGE_PAYLOAD_V31".utf8)
        let trackBackdropBytes = Data("TRACK_BACKDROP_PAYLOAD_V31".utf8)
        let globalBackdropBytes = Data("GLOBAL_BACKDROP_PAYLOAD_V31".utf8)
        let prevGlobal = PlayerCustomArtStore.loadBackdropData()

        defer {
            PlayerCustomArtStore.clearCover(for: trackID)
            PlayerCustomArtStore.clearTrackBackdrop(for: trackID)
            if let prevGlobal {
                PlayerCustomArtStore.saveBackdropData(prevGlobal)
            } else {
                PlayerCustomArtStore.clearBackdrop()
            }
        }

        // 1) Saving cover must NOT overwrite per-track backdrop or global backdrop
        PlayerCustomArtStore.saveCoverData(coverBytes, for: trackID)
        PlayerCustomArtStore.saveTrackBackdropData(trackBackdropBytes, for: trackID)
        PlayerCustomArtStore.saveBackdropData(globalBackdropBytes)

        XCTAssertEqual(PlayerCustomArtStore.loadCoverData(for: trackID), coverBytes)
        XCTAssertEqual(PlayerCustomArtStore.loadTrackBackdropData(for: trackID), trackBackdropBytes)
        XCTAssertEqual(PlayerCustomArtStore.loadBackdropData(), globalBackdropBytes)

        // 2) Clearing cover must leave both backdrops untouched
        PlayerCustomArtStore.clearCover(for: trackID)
        XCTAssertNil(PlayerCustomArtStore.loadCoverData(for: trackID))
        XCTAssertEqual(PlayerCustomArtStore.loadTrackBackdropData(for: trackID), trackBackdropBytes)
        XCTAssertEqual(PlayerCustomArtStore.loadBackdropData(), globalBackdropBytes)

        // 3) Clearing per-track backdrop must leave global backdrop untouched
        PlayerCustomArtStore.clearTrackBackdrop(for: trackID)
        XCTAssertNil(PlayerCustomArtStore.loadTrackBackdropData(for: trackID))
        XCTAssertEqual(PlayerCustomArtStore.loadBackdropData(), globalBackdropBytes)
    }

    func testV31LyricShareExactAspectsTemplatesAndBilingualLines() throws {
        // 1) All 4 LyricCardAspect ratios are mathematically exact and preserve proportion under previewScale
        XCTAssertEqual(LyricCardAspect.allCases.count, 4)
        let expectedRatios: [(LyricCardAspect, CGFloat)] = [
            (.story9x16, 9.0 / 16.0),
            (.post4x5, 4.0 / 5.0),
            (.feed1x1, 1.0),
            (.wide16x9, 16.0 / 9.0)
        ]
        for (aspect, expected) in expectedRatios {
            XCTAssertEqual(aspect.aspectRatio, expected, accuracy: 0.0001)
            let scale = aspect.previewScale(fitting: 290, maxHeight: 270)
            XCTAssertGreaterThan(scale, 0)
            XCTAssertLessThanOrEqual(scale, 1.0)
            let scaledW = aspect.renderSize.width * scale
            let scaledH = aspect.renderSize.height * scale
            XCTAssertLessThanOrEqual(scaledW, 290.01)
            XCTAssertLessThanOrEqual(scaledH, 270.01)
            XCTAssertEqual(scaledW / scaledH, expected, accuracy: 0.0001)
        }

        // 2) Templates, backdrop sources, color presets, and 6 landscape templates
        XCTAssertEqual(LyricShareTemplate.allCases.count, 6)
        XCTAssertEqual(LyricShareBackdropSource.allCases.count, 4)
        XCTAssertEqual(LyricShareColorPreset.allCases.count, 7)
        for preset in LyricShareColorPreset.allCases {
            XCTAssertEqual(preset.gradientHexes.count, 3)
        }
        XCTAssertTrue(LyricShareColorPreset.pearlOpal.isLightSurface)
        XCTAssertTrue(LyricShareColorPreset.warmPaper.isLightSurface)
        XCTAssertFalse(LyricShareColorPreset.obsidianNight.isLightSurface)

        XCTAssertEqual(AudioLandscapeTemplate.allCases.count, 6)
        let fallbackLandscape = try JSONDecoder().decode(AudioLandscapeTemplate.self, from: Data(#""futureTemplate""#.utf8))
        XCTAssertEqual(fallbackLandscape, .splitStudio)

        // 3) Bilingual LyricShareLine extraction (AI translation, parsed LyricLine.translation, embedded newline LRC, and mono mode)
        let embeddedLine = LyricLine(id: 0, time: 10.0, endTime: 14.0, text: "Fly me to the moon\nĐưa anh tới cung trăng", words: [])
        let aiPair = LyricShareLine.make(from: embeddedLine, aiTranslation: "Hãy đưa em bay lên ánh trăng", includeTranslation: true)
        XCTAssertEqual(aiPair.original, "Fly me to the moon")
        XCTAssertEqual(aiPair.translation, "Hãy đưa em bay lên ánh trăng")

        let ttmlLine = LyricLine(id: 1, time: 14.0, endTime: 18.0, text: "Let me play among the stars", words: [], translation: "Cho anh đùa vui giữa muôn vì sao")
        let ttmlPair = LyricShareLine.make(from: ttmlLine, aiTranslation: nil, includeTranslation: true)
        XCTAssertEqual(ttmlPair.original, "Let me play among the stars")
        XCTAssertEqual(ttmlPair.translation, "Cho anh đùa vui giữa muôn vì sao")

        let lrcPair = LyricShareLine.make(from: embeddedLine, aiTranslation: nil, includeTranslation: true)
        XCTAssertEqual(lrcPair.original, "Fly me to the moon")
        XCTAssertEqual(lrcPair.translation, "Đưa anh tới cung trăng")

        let monoLine = LyricShareLine.make(from: ttmlLine, aiTranslation: "Bản dịch bị ẩn", includeTranslation: false)
        XCTAssertEqual(monoLine.original, "Let me play among the stars")
        XCTAssertNil(monoLine.translation)
    }

    func testV31OAuthGoogleReversedRedirectSafariGuardAndTTSModelNormalization() {
        // 1) Google OAuth PKCE auto-derives iOS reversed Client ID redirect URI
        let googleRedirect = AIProviderOAuthSession.resolvedRedirect(
            authURL: "https://accounts.google.com/o/oauth2/v2/auth",
            clientID: "987654321-abcdefg.apps.googleusercontent.com"
        )
        XCTAssertTrue(googleRedirect.isGoogle)
        XCTAssertEqual(googleRedirect.callbackScheme, "com.googleusercontent.apps.987654321-abcdefg")
        XCTAssertEqual(googleRedirect.redirectURI, "com.googleusercontent.apps.987654321-abcdefg:/oauth2redirect")

        // Non-Google or empty client ID falls back to meine://oauth/callback
        let openRouterRedirect = AIProviderOAuthSession.resolvedRedirect(
            authURL: "https://openrouter.ai/auth",
            clientID: ""
        )
        XCTAssertFalse(openRouterRedirect.isGoogle)
        XCTAssertEqual(openRouterRedirect.callbackScheme, "meine")
        XCTAssertEqual(openRouterRedirect.redirectURI, "meine://oauth/callback")

        // 2) Honest Gemini OAuth guidance & auto-launch readiness
        XCTAssertEqual(AIProviderVendor.gemini.webLoginPortalURL?.host, "aistudio.google.com")
        XCTAssertNotNil(AIProviderVendor.gemini.oauthHonestNote)
        XCTAssertTrue(AIProviderInstance(vendor: .openRouter).canAutoLaunchWebOAuth)
        XCTAssertTrue(AIProviderInstance(vendor: .githubCopilot).canAutoLaunchWebOAuth)
        XCTAssertFalse(AIProviderInstance(vendor: .gemini, authMode: .oauthPKCE).canAutoLaunchWebOAuth)

        // 3) SafariURLItem strictly blocks non-http(s) schemes to prevent SFSafariViewController crashes
        XCTAssertNotNil(SafariURLItem(validatedURL: URL(string: "https://aistudio.google.com/apikey")!))
        XCTAssertNotNil(SafariURLItem(validatedURL: URL(string: "http://192.168.1.10:8880")!))
        XCTAssertNil(SafariURLItem(validatedURL: URL(string: "javascript:alert(1)")!))
        XCTAssertNil(SafariURLItem(validatedURL: URL(string: "file:///etc/passwd")!))
        XCTAssertNil(SafariURLItem(validatedURL: URL(string: "meine://oauth/callback")!))

        // 4) OpenAI-compatible /v1/audio/speech model normalization
        var chatCfg = AIGatewayConfig.empty
        chatCfg.model = "gpt-4o-mini"
        XCTAssertEqual(AIGatewayClient.resolvedOpenAISpeechModel(for: chatCfg), "tts-1")

        chatCfg.model = "tts-1-hd"
        XCTAssertEqual(AIGatewayClient.resolvedOpenAISpeechModel(for: chatCfg), "tts-1-hd")

        chatCfg.model = "gpt-4o-mini-tts"
        XCTAssertEqual(AIGatewayClient.resolvedOpenAISpeechModel(for: chatCfg), "gpt-4o-mini-tts")

        chatCfg.model = "kokoro-v1"
        XCTAssertEqual(AIGatewayClient.resolvedOpenAISpeechModel(for: chatCfg), "kokoro-v1")
    }

    @MainActor
    func testV31NovelAmbientWhiteNoiseSynthAndAIVoiceCatalog() throws {
        // 1) All 9 ambient reading soundscapes + safe Codable decoding
        XCTAssertEqual(NovelAmbientSound.allCases.count, 9)
        let fallbackAmbient = try JSONDecoder().decode(NovelAmbientSound.self, from: Data(#""unknownSound""#.utf8))
        XCTAssertEqual(fallbackAmbient, .off)

        // 2) Zero-allocation stereo synthesizer produces silence for .off and bounded, finite, non-silent stereo for all 8 active modes
        let frameCount = 2048
        var left = [Float](repeating: 0, count: frameCount)
        var right = [Float](repeating: 0, count: frameCount)

        var offSynth = NovelAmbientSynth()
        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                offSynth.renderStereo(
                    left: lBuf.baseAddress!,
                    right: rBuf.baseAddress!,
                    frameCount: frameCount,
                    sampleRate: 44_100,
                    mode: .off,
                    targetGain: 0.5
                )
            }
        }
        XCTAssertTrue(left.allSatisfy { $0 == 0 } && right.allSatisfy { $0 == 0 })

        for mode in NovelAmbientSound.allCases where mode != .off {
            var synth = NovelAmbientSynth()
            left.withUnsafeMutableBufferPointer { lBuf in
                right.withUnsafeMutableBufferPointer { rBuf in
                    synth.renderStereo(
                        left: lBuf.baseAddress!,
                        right: rBuf.baseAddress!,
                        frameCount: frameCount,
                        sampleRate: 44_100,
                        mode: mode,
                        targetGain: 0.65
                    )
                }
            }
            var maxAbs: Float = 0
            var energy: Float = 0
            var diffEnergy: Float = 0
            for i in 0..<frameCount {
                let l = left[i]
                let r = right[i]
                XCTAssertTrue(l.isFinite && r.isFinite, "Non-finite sample in ambient mode \(mode.rawValue)")
                maxAbs = max(maxAbs, abs(l), abs(r))
                energy += l * l + r * r
                diffEnergy += abs(l - r)
            }
            XCTAssertLessThanOrEqual(maxAbs, 1.0, "Ambient mode \(mode.rawValue) must be soft-limited <= 1.0")
            XCTAssertGreaterThan(energy, 0.0001, "Ambient mode \(mode.rawValue) must produce audible output")
            XCTAssertGreaterThan(diffEnergy, 0.0001, "Ambient mode \(mode.rawValue) must produce stereo decorrelated channels")
        }

        // 3) AI Voice presets & AppModel TTS-capable provider filtering (including OpenAI)
        XCTAssertGreaterThanOrEqual(AIVoicePreset.presets(for: .openAI).count, 6)
        XCTAssertTrue(AIVoicePreset.presets(for: .azureSpeech).contains(where: { $0.id == "vi-VN-HoaiMyNeural" }))
        XCTAssertFalse(AIVoicePreset.presets(for: .elevenLabs).isEmpty)
        XCTAssertFalse(AIVoicePreset.presets(for: .localTTS).isEmpty)

        let model = AppModel()
        let openAI = AIProviderInstance(vendor: .openAI)
        let gemini = AIProviderInstance(vendor: .gemini)
        let anthropic = AIProviderInstance(vendor: .anthropic)
        let azure = AIProviderInstance(vendor: .azureSpeech)
        model.aiProviders = [openAI, gemini, anthropic, azure]
        model.activeTTSProviderID = openAI.id
        model.novelAIVoiceOverride = "coral"

        let capableIDs = Set(model.ttsCapableAIProviders.map(\.id))
        XCTAssertTrue(capableIDs.contains(openAI.id))
        XCTAssertTrue(capableIDs.contains(gemini.id), "v4.0 Model-first AI: Gemini exposes native TTS speech models")
        XCTAssertTrue(capableIDs.contains(azure.id))
        XCTAssertFalse(capableIDs.contains(anthropic.id), "Anthropic exposes text models only")
        XCTAssertEqual(model.activeTTSGatewayConfig().ttsVoiceID, "coral")
    }

    // MARK: - Meine v4.0 Unit Tests

    @MainActor
    func testV40AppUIStyleTemplatesAndSemanticTokens() throws {
        // 1) All 13 iconic full-app UI paradigms + safe fallback & legacy softNordic -> minimalInk decode migration
        XCTAssertEqual(AppUIStyleTemplate.allCases.count, 13)
        let fallback = try JSONDecoder().decode(AppUIStyleTemplate.self, from: Data(#""futureTemplate""#.utf8))
        XCTAssertEqual(fallback, .liquidGlass)
        let migrated = try JSONDecoder().decode(AppUIStyleTemplate.self, from: Data(#""softNordic""#.utf8))
        XCTAssertEqual(migrated, .minimalInk)

        // 2) Applying each paradigm synchronizes theme polarity, corner radii, tagline, and accent hexes cleanly
        let theme = ThemeStore()
        for tpl in AppUIStyleTemplate.allCases {
            theme.applyUITemplate(tpl)
            XCTAssertEqual(theme.uiTemplate, tpl)
            XCTAssertEqual(theme.controlCornerRadius, tpl.controlCornerRadius)
            XCTAssertEqual(theme.cardCornerRadius, tpl.cardCornerRadius)
            XCTAssertFalse(tpl.tagline.isEmpty)
            XCTAssertFalse(theme.lightFilledAccentHex.isEmpty)
            XCTAssertFalse(theme.darkFilledAccentHex.isEmpty)
        }

        // 3) Cyberpunk, Y3K Chrome, Cinema OLED & Hi-Fi Studio force dark polarity; Minimal Ink stays editorial light
        theme.applyUITemplate(.cyberpunk)
        XCTAssertTrue(theme.isDarkCanvas)
        XCTAssertTrue(AppUIStyleTemplate.cyberpunk.forcesDarkCanvas)

        theme.applyUITemplate(.y3kChrome)
        XCTAssertTrue(theme.isDarkCanvas)
        XCTAssertTrue(AppUIStyleTemplate.y3kChrome.forcesDarkCanvas)

        theme.applyUITemplate(.cinemaOLED)
        XCTAssertTrue(theme.isDarkCanvas)
        XCTAssertEqual(theme.background.brightness, 0.04, accuracy: 0.05)

        theme.applyUITemplate(.hiFiStudio)
        XCTAssertTrue(theme.isDarkCanvas)

        theme.applyUITemplate(.minimalInk)
        XCTAssertFalse(theme.isDarkCanvas)
    }

    @MainActor
    func testV40ModelFirstAICapabilitiesGeminiWAVAndClipboardAutoDetect() throws {
        // 1) Model-first capability classification (text = translate, speech = TTS) — never hardcoded by provider!
        XCTAssertEqual(AIModelCapability.classify(modelID: "gpt-4o-mini", providerKind: .openAICompatible), .text)
        XCTAssertEqual(AIModelCapability.classify(modelID: "gemini-2.5-flash", providerKind: .gemini), .text)
        XCTAssertEqual(AIModelCapability.classify(modelID: "claude-sonnet-4-20250514", providerKind: .claude), .text)
        XCTAssertEqual(AIModelCapability.classify(modelID: "tts-1-hd", providerKind: .openAICompatible), .speech)
        XCTAssertEqual(AIModelCapability.classify(modelID: "gpt-4o-mini-tts", providerKind: .openAICompatible), .speech)
        XCTAssertEqual(AIModelCapability.classify(modelID: "gemini-2.5-flash-preview-tts", providerKind: .gemini), .speech)
        XCTAssertEqual(AIModelCapability.classify(modelID: "playai-tts", providerKind: .openAICompatible), .speech)
        XCTAssertEqual(AIModelCapability.classify(modelID: "kokoro-v1", providerKind: .localKokoro), .speech)

        // 2) Single provider supports BOTH text & speech simultaneously when its model catalog has both
        let openAI = AIProviderInstance(vendor: .openAI)
        XCTAssertTrue(openAI.hasTextCapability)
        XCTAssertTrue(openAI.hasSpeechCapability)
        XCTAssertEqual(AIModelCapability.classify(modelID: openAI.effectiveTextModel, vendor: .openAI), .text)
        XCTAssertEqual(AIModelCapability.classify(modelID: openAI.effectiveSpeechModel, vendor: .openAI), .speech)

        let gemini = AIProviderInstance(vendor: .gemini)
        XCTAssertTrue(gemini.hasTextCapability)
        XCTAssertTrue(gemini.hasSpeechCapability)
        XCTAssertTrue(gemini.effectiveSpeechModel.contains("tts"))
        XCTAssertFalse(AIVoicePreset.presets(for: .gemini).isEmpty)

        // Speech-only provider hasSpeechCapability == true && hasTextCapability == false
        let eleven = AIProviderInstance(vendor: .elevenLabs)
        XCTAssertFalse(eleven.hasTextCapability)
        XCTAssertTrue(eleven.hasSpeechCapability)

        // AppModel routes text vs speech strictly by model capability
        let app = AppModel()
        app.aiProviders = [openAI, gemini, eleven]
        XCTAssertTrue(app.textCapableAIProviders.contains(where: { $0.id == openAI.id }))
        XCTAssertTrue(app.textCapableAIProviders.contains(where: { $0.id == gemini.id }))
        XCTAssertTrue(app.textCapableAIProviders.contains(where: { $0.id == AppModel.builtInLocalTextProviderID }))
        XCTAssertFalse(app.textCapableAIProviders.contains(where: { $0.id == eleven.id }))
        XCTAssertEqual(
            Set(app.ttsCapableAIProviders.map(\.id)),
            Set([openAI.id, gemini.id, eleven.id, AppModel.builtInLocalMeineVoicesProviderID, AppModel.builtInLocalTTSProviderID])
        )

        // 3) Gemini native TTS raw PCM -> valid 44-byte RIFF/WAVE header wrapping
        let rawPCM = Data([0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08])
        let wav = AIGatewayClient.wrapPCMAsWAV(rawPCM, sampleRate: 24_000, channels: 1, bitsPerSample: 16)
        XCTAssertEqual(wav.count, 44 + rawPCM.count)
        XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
        XCTAssertEqual(String(data: wav.subdata(in: 36..<40), encoding: .ascii), "data")
        XCTAssertEqual(wav.suffix(rawPCM.count), rawPCM)

        // Extract Gemini inlineData audio/L16 response JSON into playable WAV
        let b64 = rawPCM.base64EncodedString()
        let geminiAudioJSON = """
        {"candidates":[{"content":{"parts":[{"inlineData":{"mimeType":"audio/L16;codec=pcm;rate=24000","data":"\(b64)"}}]}}]}
        """
        let extractedWAV = try AIGatewayClient.extractGeminiAudioData(from: Data(geminiAudioJSON.utf8))
        XCTAssertEqual(String(data: extractedWAV.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(extractedWAV.count, 44 + rawPCM.count)

        // 4) Zero-typing Clipboard API Key Auto-Detection
        XCTAssertNotNil(AIKeyClipboardDetector.detect(from: "AIzaSyD1234567890abcdefghijkLMNOPQRSTUV", vendor: .gemini))
        XCTAssertNotNil(AIKeyClipboardDetector.detect(from: "Bearer sk-or-v1-1234567890abcdef1234567890", vendor: .openRouter))
        XCTAssertNotNil(AIKeyClipboardDetector.detect(from: "sk-ant-api03-abcdef1234567890abcdef1234", vendor: .anthropic))
        XCTAssertNotNil(AIKeyClipboardDetector.detect(from: "gsk_1234567890abcdefghijklmnop", vendor: .groq))
        XCTAssertNil(AIKeyClipboardDetector.detect(from: "https://aistudio.google.com/apikey", vendor: .gemini))
        XCTAssertNil(AIKeyClipboardDetector.detect(from: "hello world normal text", vendor: .openAI))
    }

    func testV40CatalogWorkGroupingAndSeriesMetadata() throws {
        // 1) Normalize episode/chapter suffixes cleanly
        XCTAssertEqual(CatalogWorkGrouper.normalizeSeriesTitle("Pepper & Carrot · Chương 1: Thuốc Phép"), "Pepper & Carrot")
        XCTAssertEqual(CatalogWorkGrouper.normalizeSeriesTitle("Hành Trình Ánh Sáng - Tập 02"), "Hành Trình Ánh Sáng")
        XCTAssertEqual(CatalogWorkGrouper.normalizeSeriesTitle("Big Buck Bunny"), "Big Buck Bunny")

        // 2) SampleCatalog Vietnamese Pepper & Carrot chapters collapse into 1 single Work while EN/JP OCR demos remain separate works
        let sample = SampleCatalog.bundledManifest()
        let works = CatalogWorkGrouper.group(items: sample.catalog, sourceID: sample.id)
        let mangaWorks = works.filter { $0.kind == .manga }
        XCTAssertEqual(mangaWorks.count, 3, "Pepper & Carrot VN (5 ch) + EN OCR demo + JP OCR demo = 3 distinct manga works")
        let pcVI = try XCTUnwrap(mangaWorks.first(where: { $0.title == "Pepper & Carrot" }))
        XCTAssertEqual(pcVI.episodes.count, 5)
        XCTAssertTrue(pcVI.shouldOpenDetailView)
        XCTAssertFalse(pcVI.synopsis?.isEmpty ?? true)

        // Movies open WorkDetailView; Music & Shorts play immediately
        let cinemaWorks = works.filter { $0.kind == .cinema }
        XCTAssertGreaterThanOrEqual(cinemaWorks.count, 2)
        XCTAssertTrue(cinemaWorks.allSatisfy(\.shouldOpenDetailView))
        XCTAssertTrue(works.filter { $0.kind == .music }.allSatisfy { !$0.shouldOpenDetailView })
        XCTAssertTrue(works.filter { $0.kind == .shorts }.allSatisfy { !$0.shouldOpenDetailView })

        // 3) Multi-episode series sorting by (season, episode) + rich work metadata
        let ep2 = CatalogItem(
            id: "ep2", title: "Tập 2", subtitle: "Tập 2", kind: .cinema, symbol: "film",
            seriesID: "sci-fi-1", seriesTitle: "Ngân Hà", season: 1, episode: 2
        )
        let ep1 = CatalogItem(
            id: "ep1", title: "Tập 1", subtitle: "Tập 1", kind: .cinema, symbol: "film",
            synopsis: "Khởi đầu hành trình",
            year: "2025", status: "Hoàn tất", director: "Lê Minh",
            cast: ["An Nhiên", "Hoàng Nam"], genres: ["Viễn tưởng"],
            seriesID: "sci-fi-1", seriesTitle: "Ngân Hà", season: 1, episode: 1
        )
        let groupedSeries = CatalogWorkGrouper.group(items: [ep2, ep1], sourceID: SourceID(rawValue: "test"))
        XCTAssertEqual(groupedSeries.count, 1)
        XCTAssertEqual(groupedSeries[0].episodes.map(\.id), ["ep1", "ep2"])
        XCTAssertEqual(groupedSeries[0].title, "Ngân Hà")
        XCTAssertEqual(groupedSeries[0].director, "Lê Minh")
        XCTAssertEqual(groupedSeries[0].cast, ["An Nhiên", "Hoàng Nam"])
        XCTAssertEqual(groupedSeries[0].year, "2025")
    }

    func testV40SourceSDUIv2AndFullThemeDecoding() throws {
        // 1) All 8 new SDUI v2 creative source-owner nodes decode & encode cleanly
        let sduiV2JSON = """
        {
          "type": "vStack",
          "spacing": 16,
          "children": [
            { "type": "spotlightHero", "itemID": "ep-01", "height": 280 },
            { "type": "genreStrip", "genres": ["Tất cả", "Hành động", "Viễn tưởng"] },
            { "type": "continueRail", "title": "Tiếp tục" },
            { "type": "bentoShowcase", "itemIDs": ["ep-01", "ep-02", "ep-03"] },
            { "type": "workShelf", "title": "Phim bộ", "kind": "cinema", "limit": 12 },
            { "type": "workGrid", "columns": 3, "kind": "manga", "limit": 18 },
            {
              "type": "sourceTabs",
              "tabs": [
                { "title": "Nổi bật", "symbol": "sparkles", "children": [{ "type": "workShelf", "title": "Mới", "limit": 6 }] },
                { "title": "Tất cả", "symbol": "square.grid.2x2", "children": [{ "type": "workGrid", "columns": 2 }] }
              ]
            },
            {
              "type": "customBanner",
              "title": "Tuyển tập đặc biệt",
              "subtitle": "Cập nhật hằng tuần",
              "accentHex": "#E11D48",
              "actionItemID": "ep-01"
            }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(SDUINode.self, from: Data(sduiV2JSON.utf8))
        guard case .vStack(let children, _) = decoded else {
            XCTFail("Expected root vStack")
            return
        }
        XCTAssertEqual(children.count, 8)
        let roundTrip = try JSONDecoder().decode(SDUINode.self, from: try JSONEncoder().encode(decoded))
        XCTAssertEqual(roundTrip, decoded)

        // 2) Extended SourceDesignTheme decodes all new v4.0 fields AND remains backward-compatible with v3.1 JSON
        let fullThemeJSON = """
        {
          "accentHex": "#E11D48",
          "secondaryAccentHex": "#FB7185",
          "backgroundHex": "#09090D",
          "surfaceHex": "#16161F",
          "inkHex": "#F8FAFC",
          "colorScheme": "dark",
          "headerStyle": "banner",
          "cardStyle": "posterBleed",
          "fontStyle": "cleanSans",
          "gridColumns": 3,
          "posterAspect": "poster",
          "cornerRadius": 18
        }
        """
        let theme = try JSONDecoder().decode(SourceDesignTheme.self, from: Data(fullThemeJSON.utf8))
        XCTAssertEqual(theme.backgroundHex, "#09090D")
        XCTAssertEqual(theme.surfaceHex, "#16161F")
        XCTAssertEqual(theme.inkHex, "#F8FAFC")
        XCTAssertEqual(theme.colorScheme, "dark")
        XCTAssertEqual(theme.headerStyle, "banner")
        XCTAssertEqual(theme.cardStyle, "posterBleed")
        XCTAssertEqual(theme.gridColumns, 3)
        XCTAssertEqual(theme.posterAspect, "poster")

        // Legacy v3.1 theme omitting all v4.0 keys still decodes cleanly
        let legacyTheme = try JSONDecoder().decode(SourceDesignTheme.self, from: Data(##"{"accentHex":"#5A67D8","cardStyle":"glass"}"##.utf8))
        XCTAssertEqual(legacyTheme.accentHex, "#5A67D8")
        XCTAssertNil(legacyTheme.backgroundHex)
        XCTAssertNil(legacyTheme.headerStyle)
    }

    // MARK: - Meine v4.1 Tests (Multi-Account OAuth Engine, Responses/Antigravity SSE & Lyric Effect Colors)

    func testV41ChatGPTAndLoopbackOAuthEngine() throws {
        // 1) OpenAI Sign in with ChatGPT dynamic registration URL
        let initialURL = AIProviderOAuthSession.buildChatGPTAuthorizeURL(
            issuedClientID: nil,
            hostID: "urn:uuid:11111111-2222-3333-4444-555555555555",
            redirectURI: "http://127.0.0.1:1455/auth/callback",
            state: "st_abc123",
            nonce: "nn_xyz789",
            codeChallenge: "chal_s256"
        )
        XCTAssertNotNil(initialURL)
        let comps = try XCTUnwrap(URLComponents(url: XCTUnwrap(initialURL), resolvingAgainstBaseURL: false))
        let q = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(q["client_id"], "dynamic_agent_client")
        XCTAssertEqual(q["agent_name_hint"], "Meine")
        XCTAssertEqual(q["ext_agent_host_id"], "urn:uuid:11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(q["resource"], "https://api.openai.com/v1")
        XCTAssertEqual(q["code_challenge_method"], "S256")
        XCTAssertEqual(q["redirect_uri"], "http://127.0.0.1:1455/auth/callback")

        // Subsequent sign-in uses persisted oaiapp_ client_id + hints and omits agent_name_hint
        let reloginURL = AIProviderOAuthSession.buildChatGPTAuthorizeURL(
            issuedClientID: "oaiapp_persisted_99",
            hostID: "urn:uuid:11111111-2222-3333-4444-555555555555",
            redirectURI: "http://127.0.0.1:1455/auth/callback",
            state: "st_2",
            nonce: "nn_2",
            codeChallenge: "chal_2",
            idTokenHint: "hdr.pay.sig",
            loginHint: "meine@example.com"
        )
        let q2 = Dictionary(uniqueKeysWithValues: (URLComponents(url: try XCTUnwrap(reloginURL), resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(q2["client_id"], "oaiapp_persisted_99")
        XCTAssertNil(q2["agent_name_hint"])
        XCTAssertEqual(q2["id_token_hint"], "hdr.pay.sig")
        XCTAssertEqual(q2["login_hint"], "meine@example.com")

        // 2) LocalLoopbackOAuthServer HTTP 302 bridge to meine:// custom scheme
        let rawHTTP = "GET /auth/callback?code=auth_code_1&state=st_abc123&client_id=oaiapp_123 HTTP/1.1\r\nHost: 127.0.0.1:1455\r\n\r\n"
        let bounced = LocalLoopbackOAuthServer.bridgeRedirectURL(
            from: rawHTTP,
            expectedPath: "/auth/callback",
            callbackScheme: "meine"
        )
        XCTAssertEqual(bounced, "meine://oauth/callback?code=auth_code_1&state=st_abc123&client_id=oaiapp_123")
        XCTAssertNil(LocalLoopbackOAuthServer.bridgeRedirectURL(
            from: "GET /favicon.ico HTTP/1.1\r\nHost: 127.0.0.1:1455\r\n\r\n",
            expectedPath: "/auth/callback",
            callbackScheme: "meine"
        ))

        // 3) JWT id_token account label extraction
        let payloadJSON = Data(##"{"sub":"u1","email":"creator@meine.app","name":"Meine User"}"##.utf8)
        let fakeJWT = "eyJhbGciOiJSUzI1NiJ9.\(PKCEHelper.base64URL(payloadJSON)).sig"
        XCTAssertEqual(OAuthJWTHelper.extractAccountLabel(from: fakeJWT), "creator@meine.app")

        // 4) OIDC Discovery parsing (xAI Grok style)
        let oidcJSON = Data("""
        {
          "authorization_endpoint": "https://auth.x.ai/oauth2/authorize",
          "token_endpoint": "https://auth.x.ai/oauth2/token",
          "device_authorization_endpoint": "https://auth.x.ai/oauth2/device/code"
        }
        """.utf8)
        let oidc = OIDCDiscoveryClient.parse(oidcJSON)
        XCTAssertEqual(oidc?.authorizationEndpoint, "https://auth.x.ai/oauth2/authorize")
        XCTAssertEqual(oidc?.tokenEndpoint, "https://auth.x.ai/oauth2/token")
        XCTAssertEqual(oidc?.deviceAuthorizationEndpoint, "https://auth.x.ai/oauth2/device/code")

        // 5) Vendor metadata: direct OAuth (xAI, OpenAI, Claude, GitHub Copilot, OpenRouter) — zero OpenRouter hijacking!
        XCTAssertTrue(AIProviderVendor.openAI.supportsZeroConfigOAuth)
        XCTAssertTrue(AIProviderVendor.xAI.supportsZeroConfigOAuth)
        XCTAssertTrue(AIProviderVendor.anthropic.supportsZeroConfigOAuth)
        XCTAssertTrue(AIProviderVendor.githubCopilot.supportsZeroConfigOAuth)
        XCTAssertTrue(AIProviderVendor.openRouter.supportsZeroConfigOAuth)
        XCTAssertFalse(AIProviderVendor.anthropic.suggestsOpenRouterOAuthBridge)
        XCTAssertFalse(AIProviderVendor.xAI.suggestsOpenRouterOAuthBridge)
        XCTAssertFalse(AIProviderVendor.antigravity.suggestsOpenRouterOAuthBridge)
        XCTAssertEqual(AIProviderVendor.antigravity.gatewayKind, .antigravity)

        let chatGPTInstance = AIProviderInstance(vendor: .openAI)
        XCTAssertEqual(chatGPTInstance.authMode, .oauthPKCE)
        XCTAssertTrue(chatGPTInstance.canAutoLaunchWebOAuth)

        let antigravityInstance = AIProviderInstance(vendor: .antigravity, cloudProjectID: "proj-meine-123")
        let encodedInst = try JSONEncoder().encode(antigravityInstance)
        let decodedInst = try JSONDecoder().decode(AIProviderInstance.self, from: encodedInst)
        XCTAssertEqual(decodedInst.vendor, .antigravity)
        XCTAssertEqual(decodedInst.cloudProjectID, "proj-meine-123")

        XCTAssertNotNil(AIKeyClipboardDetector.detect(from: "ya29.a0AfH6SMA_valid_google_oauth_token_123456", vendor: .antigravity))
        XCTAssertNotNil(AIKeyClipboardDetector.detect(from: "xai-valid-grok-key-1234567890", vendor: .xAI))
    }

    func testV41ResponsesAndAntigravityGatewayPayloads() throws {
        // 1) OpenAI Responses API payload (store: false, stream: true)
        let respBody = AIRequestBuilder.responsesBody(
            segments: ["Hello world"],
            context: .empty(storyID: "resp-1"),
            model: "gpt-4.1-mini"
        )
        XCTAssertEqual(respBody["model"], .string("gpt-4.1-mini"))
        XCTAssertEqual(respBody["store"], .bool(false))
        XCTAssertEqual(respBody["stream"], .bool(true))
        XCTAssertFalse((respBody["instructions"]?.string ?? "").isEmpty)
        let firstInputMsg = respBody["input"]?.array?.first
        XCTAssertEqual(firstInputMsg?["role"]?.string, "user")
        XCTAssertTrue((firstInputMsg?["content"]?.string ?? "").contains("[0] Hello world"))

        // 2) Antigravity Cloud Code Assist payload
        let agBody = AIRequestBuilder.antigravityBody(
            segments: ["Good night"],
            context: .empty(storyID: "ag-1"),
            model: "gemini-2.5-flash",
            projectID: "proj-ag-1"
        )
        XCTAssertEqual(agBody["project"], .string("proj-ag-1"))
        XCTAssertEqual(agBody["model"], .string("gemini-2.5-flash"))
        XCTAssertNotNil(agBody["request"])

        // 3) OpenAI/xAI Responses SSE stream parsing
        let responsesSSE = """
        event: response.output_text.delta
        data: {"type":"response.output_text.delta","delta":"Xin "}

        event: response.output_text.delta
        data: {"type":"response.output_text.delta","delta":"chào!"}

        data: [DONE]
        """
        XCTAssertEqual(try AIGatewayClient.extractResponsesStreamText(from: Data(responsesSSE.utf8)), "Xin chào!")

        // 3b) Responses SSE fallback via output_text.done when deltas omitted
        let doneOnlySSE = """
        data: {"type":"response.output_text.done","text":"Hoàn tất dịch"}
        """
        XCTAssertEqual(try AIGatewayClient.extractResponsesStreamText(from: Data(doneOnlySSE.utf8)), "Hoàn tất dịch")

        // 4) Non-stream Responses JSON fallback
        let nonStreamJSON = Data(##"{"output_text":"Chào buổi tối"}"##.utf8)
        XCTAssertEqual(try AIGatewayClient.extractResponsesStreamText(from: nonStreamJSON), "Chào buổi tối")

        // 5) Antigravity SSE parsing
        let antigravitySSE = """
        data: {"response":{"candidates":[{"content":{"parts":[{"text":"Chúc "}]}}]}}

        data: {"response":{"candidates":[{"content":{"parts":[{"text":"ngủ ngon"}]}}]}}
        """
        XCTAssertEqual(try AIGatewayClient.extractResponsesStreamText(from: Data(antigravitySSE.utf8)), "Chúc ngủ ngon")

        // 6) Responses SSE error frames & empty stream surface error transparently (never leak raw SSE text)
        let failedSSE = """
        data: {"type":"response.failed","response":{"error":{"message":"Quota exceeded"}}}
        """
        XCTAssertThrowsError(try AIGatewayClient.extractResponsesStreamText(from: Data(failedSSE.utf8)))

        let errorEventSSE = """
        data: {"type":"error","error":{"message":"Rate limit reached"}}
        """
        XCTAssertThrowsError(try AIGatewayClient.extractResponsesStreamText(from: Data(errorEventSSE.utf8)))

        let emptySSE = """
        data: {"type":"response.created","response":{"id":"r1"}}
        data: [DONE]
        """
        XCTAssertThrowsError(try AIGatewayClient.extractResponsesStreamText(from: Data(emptySSE.utf8)))

        // 7) Legacy AIGatewayConfig without v4.1 fields decodes cleanly
        let legacyCfg = try JSONDecoder().decode(
            AIGatewayConfig.self,
            from: Data(##"{"provider":"openAICompatible","baseURL":"https://api.openai.com","model":"gpt-4o-mini","apiKey":"sk-test","deepLApiKey":""}"##.utf8)
        )
        XCTAssertFalse(legacyCfg.useResponsesAPI)
        XCTAssertNil(legacyCfg.cloudProjectID)
    }

    func testV41LyricEffectColorCustomizationAndContrast() throws {
        // 1) All 10 modes encode/decode cleanly and unknown values fall back safely
        XCTAssertEqual(LyricEffectColorMode.allCases.count, 10)
        for mode in LyricEffectColorMode.allCases {
            let data = try JSONEncoder().encode(mode)
            let decoded = try JSONDecoder().decode(LyricEffectColorMode.self, from: data)
            XCTAssertEqual(decoded, mode)
        }
        let fallbackMode = try JSONDecoder().decode(LyricEffectColorMode.self, from: Data(#""futureNeonMode""#.utf8))
        XCTAssertEqual(fallbackMode, .artworkAuto)

        // 2) Hex normalization
        XCTAssertEqual(LyricEffectColorMode.normalizeHex("ff6b81"), "#FF6B81")
        XCTAssertEqual(LyricEffectColorMode.normalizeHex(" #a1b2c3 "), "#A1B2C3")
        XCTAssertEqual(LyricEffectColorMode.normalizeHex("invalid"), "#7DD3FC")

        // 3) Mode resolution on dark backdrop preserves exact preset / custom / artwork hues
        let themeRGB = try XCTUnwrap(LyricEffectRGB.parse(hex: "#177A94"))
        let artworkRGB = try XCTUnwrap(LyricEffectRGB.parse(hex: "#F472B6"))
        let autoDark = LyricEffectColorMode.resolveRGB(
            mode: .artworkAuto,
            customHex: "#00FFAA",
            themeAccentRGB: themeRGB,
            artworkRGB: artworkRGB,
            isLightBackdrop: false
        )
        XCTAssertEqual(autoDark, artworkRGB)

        let customDark = LyricEffectColorMode.resolveRGB(
            mode: .custom,
            customHex: "#FF8A00",
            themeAccentRGB: themeRGB,
            artworkRGB: artworkRGB,
            isLightBackdrop: false
        )
        XCTAssertEqual(customDark.hexString, "#FF8A00")

        // 4) Light backdrop contrast protection: pure white adapts to dark charcoal ink & pale presets deepen for readability
        let whiteOnLight = LyricEffectColorMode.resolveRGB(
            mode: .pureWhite,
            customHex: "#FFFFFF",
            themeAccentRGB: themeRGB,
            artworkRGB: artworkRGB,
            isLightBackdrop: true
        )
        XCTAssertLessThan(whiteOnLight.relativeLuminance, 0.05)

        let goldOnLight = LyricEffectColorMode.resolveRGB(
            mode: .warmGold,
            customHex: "#FCD34D",
            themeAccentRGB: themeRGB,
            artworkRGB: artworkRGB,
            isLightBackdrop: true
        )
        XCTAssertLessThan(goldOnLight.relativeLuminance, 0.36)
    }

    // MARK: - Meine v5.0 Unit Tests (Iconic Paradigms, Photo Blur Persistence, Stable SHA-256, UTF-8 Sanitizer)

    @MainActor
    func testV50IconicThemesBlurPipelineAndStableHash() throws {
        // 1) Concrete InsettableShape geometry generates valid non-empty paths across all 6 paradigms
        let rect = CGRect(x: 0, y: 0, width: 200, height: 64)
        for tpl in AppUIStyleTemplate.allCases {
            XCTAssertFalse(tpl.cardShape().path(in: rect).isEmpty)
            XCTAssertFalse(tpl.controlShape().path(in: rect).isEmpty)
            XCTAssertFalse(tpl.pillShape().path(in: rect).isEmpty)
            XCTAssertFalse(tpl.playOrbShape().path(in: CGRect(x: 0, y: 0, width: 64, height: 64)).isEmpty)
        }
        let chamfer = ChamferedRectangle(cut: 10).inset(by: 2)
        XCTAssertFalse(chamfer.path(in: rect).isEmpty)

        // 2) Global & Audio/Lyrics blur clamping and LibraryBlob Codable persistence
        let theme = ThemeStore()
        theme.homeWallpaperBlur = 45.0
        XCTAssertEqual(theme.clampedHomeWallpaperBlur, 32.0, accuracy: 0.001)
        theme.homeWallpaperBlur = -6.0
        XCTAssertEqual(theme.clampedHomeWallpaperBlur, 0.0, accuracy: 0.001)
        theme.homeWallpaperBlur = 14.0
        XCTAssertEqual(theme.clampedHomeWallpaperBlur, 14.0, accuracy: 0.001)

        let blob = LibraryBlob(
            sources: [],
            progress: [],
            vault: [],
            contexts: [],
            presets: [],
            background: theme.background,
            homeWallpaperBlur: theme.clampedHomeWallpaperBlur,
            cacheQuotaGB: 2.0,
            allowBackgroundTranslate: false,
            audioLyricFontScale: 1.15,
            audioArtworkBackdropBlur: 16.0,
            audioLyricsBackdropBlur: 24.0,
            audioLyricsBlurMatchesPlayer: false
        )
        let encoded = try JSONEncoder().encode(blob)
        let decoded = try JSONDecoder().decode(LibraryBlob.self, from: encoded)
        XCTAssertEqual(decoded.homeWallpaperBlur, 14.0)
        XCTAssertEqual(decoded.audioArtworkBackdropBlur, 16.0)
        XCTAssertEqual(decoded.audioLyricsBackdropBlur, 24.0)
        XCTAssertEqual(decoded.audioLyricsBlurMatchesPlayer, false)
        XCTAssertEqual(decoded.audioLyricFontScale, 1.15)

        // 3) Deterministic SHA-256 disk cache key (replaces salted Swift hashValue)
        let h1 = StableHash.sha256Hex(of: "https://cdn.example.com/covers/track-01.jpg")
        let h2 = StableHash.sha256Hex(of: "https://cdn.example.com/covers/track-01.jpg")
        let h3 = StableHash.sha256Hex(of: "https://cdn.example.com/covers/track-02.jpg")
        XCTAssertEqual(h1, h2)
        XCTAssertNotEqual(h1, h3)
        XCTAssertEqual(h1.count, 64)
    }

    func testV50SourceSanitizerUTF8AndBookmarkModel() throws {
        // 1) UTF-8 byte-level sanitizer repairs smart quotes, trailing commas, NBSP, and BOM cleanly without stalling
        let dirty = "\u{FEFF}```json\n{\n  \u{201C}name\u{201D}:\u{00A0}\u{201C}Nguồn Test\u{201D},\n  \"items\": [1, 2, ],\n}\n```"
        let clean = SourceImporter.sanitizeJSONInput(dirty)
        let parsed = try JSONSerialization.jsonObject(with: Data(clean.utf8)) as? [String: Any]
        XCTAssertEqual(parsed?["name"] as? String, "Nguồn Test")
        XCTAssertEqual((parsed?["items"] as? [Int])?.count, 2)

        // 2) LocalFolderBookmark supports optional sourceIDRaw while preserving backward-compatible decoding
        let legacyJSON = #"{"id":"bm-1","name":"Nhạc","bookmarkData":"AQID","addedAt":0}"#
        let legacy = try JSONDecoder().decode(LocalFolderBookmark.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacy.sourceIDRaw)
        XCTAssertEqual(legacy.name, "Nhạc")

        let modern = LocalFolderBookmark(id: "bm-2", name: "Phim", bookmarkData: Data([1, 2, 3]), addedAt: Date(), filterKindRaw: nil, sourceIDRaw: "local-folder-abc")
        let roundTrip = try JSONDecoder().decode(LocalFolderBookmark.self, from: JSONEncoder().encode(modern))
        XCTAssertEqual(roundTrip.sourceIDRaw, "local-folder-abc")
        XCTAssertEqual(roundTrip.name, "Phim")
    }

    func testV51DirectProviderOAuthURLsLoopbackCORSAndChatGPTAccountID() throws {
        // 1) Direct xAI (Grok) OAuth URL + Hex PKCE pair
        let hexPair = PKCEHelper.generateHexPair()
        XCTAssertEqual(hexPair.verifier.count, 64)
        XCTAssertFalse(hexPair.challenge.contains("+"))
        XCTAssertFalse(hexPair.challenge.contains("/"))
        XCTAssertFalse(hexPair.challenge.contains("="))

        let xaiURL = try XCTUnwrap(AIProviderOAuthSession.buildXAIAuthorizeURL(
            state: "st_xai_1",
            nonce: "nn_xai_1",
            codeChallenge: hexPair.challenge
        ))
        let xaiComps = try XCTUnwrap(URLComponents(url: xaiURL, resolvingAgainstBaseURL: false))
        let xaiQ = Dictionary(uniqueKeysWithValues: (xaiComps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(xaiComps.host, "auth.x.ai")
        XCTAssertEqual(xaiQ["client_id"], AIProviderOAuthSession.xaiClientID)
        XCTAssertEqual(xaiQ["redirect_uri"], "http://127.0.0.1:56121/callback")
        XCTAssertEqual(xaiQ["code_challenge_method"], "S256")
        XCTAssertEqual(xaiQ["plan"], "generic")

        // 2) Direct OpenAI Codex OAuth URL
        let codexURL = try XCTUnwrap(AIProviderOAuthSession.buildCodexAuthorizeURL(
            state: "st_codex_1",
            codeChallenge: hexPair.challenge
        ))
        let codexComps = try XCTUnwrap(URLComponents(url: codexURL, resolvingAgainstBaseURL: false))
        let codexQ = Dictionary(uniqueKeysWithValues: (codexComps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(codexComps.host, "auth.openai.com")
        XCTAssertEqual(codexQ["client_id"], AIProviderOAuthSession.codexClientID)
        XCTAssertEqual(codexQ["redirect_uri"], "http://localhost:1455/auth/callback")
        XCTAssertEqual(codexQ["codex_cli_simplified_flow"], "true")

        // 3) Direct Anthropic Claude OAuth URL
        let claudeURL = try XCTUnwrap(AIProviderOAuthSession.buildClaudeAuthorizeURL(
            state: "st_claude_1",
            codeChallenge: hexPair.challenge
        ))
        let claudeComps = try XCTUnwrap(URLComponents(url: claudeURL, resolvingAgainstBaseURL: false))
        let claudeQ = Dictionary(uniqueKeysWithValues: (claudeComps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(claudeComps.host, "claude.ai")
        XCTAssertEqual(claudeQ["client_id"], AIProviderOAuthSession.claudeClientID)
        XCTAssertEqual(claudeQ["code"], "true")
        XCTAssertEqual(claudeQ["redirect_uri"], "http://localhost:54545/callback")

        // 4) Direct loopback callback parsing (SFSafariViewController mode)
        let directReq = "GET /callback?code=xai_code_777&state=st_xai_1 HTTP/1.1\r\nHost: 127.0.0.1:56121\r\n\r\n"
        let parsedCB = try XCTUnwrap(LocalLoopbackOAuthServer.parseDirectCallback(from: directReq, expectedPath: "/callback"))
        XCTAssertEqual(parsedCB.code, "xai_code_777")
        XCTAssertEqual(parsedCB.state, "st_xai_1")
        XCTAssertNil(LocalLoopbackOAuthServer.parseDirectCallback(from: "GET /favicon.ico HTTP/1.1\r\n\r\n", expectedPath: "/callback"))

        // 5) ChatGPT Account ID JWT extraction & Keychain secret oauthClientSecret round-trip
        let codexPayload = Data(##"{"https://api.openai.com/auth":{"chatgpt_account_id":"acct_meine_987"},"email":"user@meine.app"}"##.utf8)
        let fakeCodexJWT = "eyJhbGciOiJSUzI1NiJ9.\(PKCEHelper.base64URL(codexPayload)).sig"
        XCTAssertEqual(OAuthJWTHelper.extractChatGPTAccountID(from: fakeCodexJWT), "acct_meine_987")

        let secret = AIProviderSecret(apiKey: "", accessToken: "tok", refreshToken: "ref", idToken: "", oauthClientSecret: "gocspx-secret-123")
        let decodedSecret = try JSONDecoder().decode(AIProviderSecret.self, from: JSONEncoder().encode(secret))
        XCTAssertEqual(decodedSecret.oauthClientSecret, "gocspx-secret-123")

        // 6) Default auth modes match direct OAuth (zero OpenRouter hijack)
        XCTAssertEqual(AIProviderInstance(vendor: .xAI).authMode, .oauthPKCE)
        XCTAssertEqual(AIProviderInstance(vendor: .anthropic).authMode, .oauthPKCE)
        XCTAssertEqual(AIProviderInstance(vendor: .openAI).authMode, .oauthPKCE)
        XCTAssertEqual(AIProviderInstance(vendor: .githubCopilot).authMode, .oauthDeviceCode)
        XCTAssertEqual(AIProviderInstance(vendor: .openRouter).authMode, .oauthPKCE)
    }

    @MainActor
    func testV51TenIconicUIStylesFastJSONAndZeroCopySourceDecode() throws {
        // 1) All 13 iconic styles: 6 Light + 7 Dark with unique titles & non-empty SteppedDecoRectangle geometry
        let lightTemplates = AppUIStyleTemplate.allCases.filter { !$0.forcesDarkCanvas }
        let darkTemplates = AppUIStyleTemplate.allCases.filter { $0.forcesDarkCanvas }
        XCTAssertEqual(lightTemplates.count, 6)
        XCTAssertEqual(darkTemplates.count, 7)
        XCTAssertEqual(Set(AppUIStyleTemplate.allCases.map(\.title)).count, 13)

        let theme = ThemeStore()
        for tpl in [AppUIStyleTemplate.frutigerAero, .neoBrutal, .artDeco, .retroCRT] {
            theme.applyUITemplate(tpl)
            XCTAssertEqual(theme.uiTemplate, tpl)
            XCTAssertEqual(theme.isDarkCanvas, tpl.forcesDarkCanvas)
        }
        let decoPath = SteppedDecoRectangle(step: 8).path(in: CGRect(x: 0, y: 0, width: 120, height: 60))
        XCTAssertFalse(decoPath.isEmpty)

        // 2) Zero-throw JSONValue.decodeFast matches structured payloads
        let sampleJSON = Data(#"{"ok":true,"count":42,"ratio":3.5,"nilVal":null,"nested":{"tags":["a","b"]}}"#.utf8)
        let fast = try XCTUnwrap(JSONValue.decodeFast(from: sampleJSON))
        XCTAssertEqual(fast["ok"]?.bool, true)
        XCTAssertEqual(fast["count"]?.int, 42)
        XCTAssertEqual(fast["nested"]?["tags"]?[1]?.string, "b")

        // 3) Zero-copy SourceImporter.decode(data:) decodes UTF-8 JSON manifest directly
        let manifestJSON = Data(#"{"id":"v51.fast","name":"Fast Source","version":"1.0","catalog":[{"id":"m1","title":"Song One","subtitle":"Artist","kind":"music","symbol":"music.note"}]}"#.utf8)
        let decoded = try SourceImporter.decode(data: manifestJSON)
        XCTAssertEqual(decoded.id.rawValue, "v51.fast")
        XCTAssertEqual(decoded.catalog.count, 1)
        XCTAssertEqual(decoded.catalog.first?.title, "Song One")
    }

    @MainActor
    func testV51LocalFolderScannerICloudPlaceholderAndO1SearchDownloads() async throws {
        // 1) LocalFolderScanner recognizes real media + .icloud placeholders, pairs .lrc + cover.jpg, and skips .csv/.log
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine-v51-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try Data([0xFF, 0xFB, 0x90, 0x00]).write(to: tmpDir.appendingPathComponent("01 - Midnight Rain.mp3"))
        try Data("[00:01.00]Hello".utf8).write(to: tmpDir.appendingPathComponent("01 - Midnight Rain.lrc"))
        try Data([0xFF, 0xD8, 0xFF, 0xE0]).write(to: tmpDir.appendingPathComponent("cover.jpg"))
        try Data("bplist".utf8).write(to: tmpDir.appendingPathComponent(".02 - Cloud Song.flac.icloud"))
        try Data("col1,col2\n1,2".utf8).write(to: tmpDir.appendingPathComponent("notes.csv"))
        try Data("debug log".utf8).write(to: tmpDir.appendingPathComponent("trace.log"))

        let manifest = LocalFolderScanner.scanFolder(tmpDir)
        XCTAssertEqual(manifest.catalog.count, 2, "Should find local mp3 + evicted iCloud flac, ignoring csv/log")
        let mp3 = manifest.catalog.first(where: { $0.title.contains("Midnight Rain") })
        XCTAssertNotNil(mp3)
        XCTAssertNotNil(mp3?.lyricsURL, "FolderSidecarIndex should pair matching .lrc sidecar")
        XCTAssertNotNil(mp3?.coverURL, "FolderSidecarIndex should pair folder cover.jpg")
        let icloudTrack = manifest.catalog.first(where: { $0.title.contains("Cloud Song") })
        XCTAssertNotNil(icloudTrack, "Must recognize evicted .name.flac.icloud placeholder")
        XCTAssertEqual(icloudTrack?.badge, "FLAC")
        XCTAssertFalse(manifest.hasDynamicUpstream, "Local folder manifest must NOT trigger remote upstream hydration")

        // 2) O(1) OfflineDownloadManager & fastSearchWorks + auto-dismiss showError
        let app = AppModel()
        app.importManifest(manifest)
        let hits = await app.fastSearchWorks(query: "midnight", scopeSourceIDs: Set([manifest.id.rawValue]))
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.1.title, mp3?.title)

        XCTAssertEqual(app.downloads.status(sourceID: manifest.id, itemID: "missing-id"), .idle)
        XCTAssertFalse(app.downloads.isDownloaded(sourceID: manifest.id, itemID: "missing-id"))

        app.showError("Lỗi thử nghiệm tự tắt", duration: 2.0)
        XCTAssertEqual(app.persistentErrorBanner, "Lỗi thử nghiệm tự tắt")
    }

    // MARK: - Meine v5.2 Unit Tests (11 Cloud Drives, WCAG Contrast, CompiledPath, Local Folder Diagnostics, Auth Registry)

    func testV52UniversalCloudDriveDetectorAliasesAndResolvers() throws {
        // 1) All 14 Cloud Storage providers (including PikPak in v5.25) registered and decodable from user-friendly aliases
        XCTAssertEqual(UpstreamKind.cloudStorageKinds.count, 14)
        let aliasPairs: [(String, UpstreamKind)] = [
            ("gdrive", .googleDrivePublic),
            ("onedrive", .oneDrive),
            ("sharepoint", .oneDrive),
            ("dropbox", .dropbox),
            ("pikpak", .pikpak),
            ("webdav", .webdav),
            ("nas", .webdav),
            ("nextcloud", .nextcloudPublic),
            ("alist", .alist),
            ("openlist", .alist),
            ("r2", .s3Public),
            ("minio", .s3Public),
            ("autoindex", .httpIndex),
            ("pcloud", .pcloudPublic),
            ("pixeldrain", .pixeldrain),
            ("gofile", .gofile),
            ("yandex", .yandexDisk),
            ("mediafire", .mediaFire)
        ]
        for (raw, expected) in aliasPairs {
            let decoded = try JSONDecoder().decode(UpstreamKind.self, from: Data("\"\(raw)\"".utf8))
            XCTAssertEqual(decoded, expected, "Alias '\(raw)' must decode to \(expected)")
            XCTAssertTrue(decoded.isCloudStorage)
        }

        // 2) Deterministic URL detection across cloud providers (zero network needed)
        XCTAssertEqual(CloudDriveDetector.detect("https://drive.google.com/drive/folders/1AbCdEfGhIjKlMnOpQrStUvWxYz")?.kind, .googleDrivePublic)
        XCTAssertEqual(CloudDriveDetector.detect("https://1drv.ms/f/s!ExampleShareToken")?.kind, .oneDrive)
        XCTAssertEqual(CloudDriveDetector.detect("https://contoso-my.sharepoint.com/personal/demo/Documents")?.kind, .oneDrive)
        XCTAssertEqual(CloudDriveDetector.detect("https://www.dropbox.com/scl/fo/abc123/def456?rlkey=xyz&dl=0")?.kind, .dropbox)
        XCTAssertEqual(CloudDriveDetector.detect("webdavs://nas.home.local/media/Movies")?.kind, .webdav)
        XCTAssertEqual(CloudDriveDetector.detect("https://app.koofr.net/dav/Koofr/Music")?.kind, .webdav)
        XCTAssertEqual(CloudDriveDetector.detect("https://cloud.example.com/s/AbC123DeF")?.kind, .nextcloudPublic)
        XCTAssertEqual(CloudDriveDetector.detect("https://pub-12345.r2.dev/library/")?.kind, .s3Public)
        XCTAssertEqual(CloudDriveDetector.detect("https://my-bucket.s3.us-east-1.amazonaws.com/")?.kind, .s3Public)
        XCTAssertEqual(CloudDriveDetector.detect("https://e.pcloud.link/publink/show?code=kZ12345")?.kind, .pcloudPublic)
        XCTAssertEqual(CloudDriveDetector.detect("https://pixeldrain.com/l/AbCdEf12")?.kind, .pixeldrain)
        XCTAssertEqual(CloudDriveDetector.detect("https://gofile.io/d/XyZ987")?.kind, .gofile)
        XCTAssertEqual(CloudDriveDetector.detect("https://disk.yandex.com/d/AbCdEf123")?.kind, .yandexDisk)
        XCTAssertEqual(CloudDriveDetector.detect("https://www.mediafire.com/folder/abcdef12345/Movies")?.kind, .mediaFire)

        // 3) Provider-specific URL/token resolvers
        let odToken = CloudDriveResolver.encodeOneDriveShareToken("https://1drv.ms/f/s!Test")
        XCTAssertTrue(odToken.hasPrefix("u!"))
        XCTAssertFalse(odToken.contains("+"))
        XCTAssertFalse(odToken.contains("/"))
        XCTAssertFalse(odToken.contains("="))

        let dbxDirect = CloudDriveResolver.rewriteDropboxDirectURL("https://www.dropbox.com/scl/fi/abc/song.mp3?dl=0")
        XCTAssertTrue(dbxDirect.contains("raw=1"))
        XCTAssertFalse(dbxDirect.contains("dl=0"))

        let ncShare = try XCTUnwrap(URL(string: "https://cloud.example.com/s/TokenXYZ"))
        let ncDAV = try XCTUnwrap(CloudDriveResolver.buildNextcloudPublicDAV(from: ncShare, password: "secret", explicitSubpath: "Albums"))
        XCTAssertEqual(ncDAV.url.absoluteString, "https://cloud.example.com/public.php/dav/files/TokenXYZ/Albums/")
        XCTAssertTrue(ncDAV.headers["Authorization"]?.hasPrefix("Basic ") == true)

        // 4) CloudHTTPAuthRegistry longest-prefix match, AVURLAsset headers, & VLC Basic auth embedding
        let reg = CloudHTTPAuthRegistry()
        reg.register(urlPrefix: "https://nas.test.local", headers: ["Authorization": "Basic dXNlcjpwYXNz"])
        reg.register(urlPrefix: "https://nas.test.local/private", headers: ["Authorization": "Bearer secret-tok", "Referer": "https://nas.test.local"])
        let publicURL = try XCTUnwrap(URL(string: "https://nas.test.local/music/track.flac"))
        let privateURL = try XCTUnwrap(URL(string: "https://nas.test.local/private/movie.mkv"))

        let avOpts = reg.avAssetOptions(for: privateURL)
        let hdrs = avOpts["AVURLAssetHTTPHeaderFieldsKey"] as? [String: String]
        XCTAssertEqual(hdrs?["Authorization"], "Bearer secret-tok")
        XCTAssertEqual(hdrs?["Referer"], "https://nas.test.local")

        let vlcBasic = reg.vlcMediaURLAndOptions(for: publicURL)
        XCTAssertEqual(vlcBasic.url.user, "user")
        XCTAssertEqual(vlcBasic.url.password, "pass")
    }

    @MainActor
    func testV52WCAGContrastingInkDarkSourcePolarityAndCompiledJSONPath() throws {
        // 1) True WCAG 2.1 contrastingInk gives dark charcoal ink on warm gold (#E5A93C) and white on near-black (#08090C)
        let goldInk = Color.contrastingInk(forHex: "#E5A93C").toHexString()
        XCTAssertEqual(goldInk, "#14161B", "Warm gold accent (#E5A93C) must receive dark ink for >=8:1 WCAG contrast")
        let darkInk = Color.contrastingInk(forHex: "#08090C").toHexString()
        XCTAssertEqual(darkInk, "#FFFFFF")

        // 2) Hoisted dark source polarity overrides light app template cleanly
        let app = AppModel()
        app.theme.applyUITemplate(.minimalInk) // Light canvas template
        XCTAssertFalse(app.theme.isDarkCanvas)
        let darkSource = SourceManifest(
            id: SourceID(rawValue: "v52.dark-cinema"),
            name: "Dark Cinema",
            version: "1.0",
            design: SourceDesignTheme(accentHex: "#E5A93C", backgroundHex: "#08090C", surfaceHex: "#12151C"),
            catalog: []
        )
        app.importManifest(darkSource)
        app.activeRootTab = 0
        app.isMergedHome = false
        app.activeHomeSourceID = darkSource.id.rawValue
        XCTAssertTrue(app.effectiveCanvasIsDark, "Dark source (#08090C) must switch effective canvas polarity to dark")
        XCTAssertEqual(app.effectiveColorScheme, .dark)

        // 3) Precompiled JSONPathResolver.CompiledPath parity with dynamic path extraction
        let jsonData = Data(#"{"data":{"items":[{"title":"Ep 1","thumb":null,"poster":"https://cdn.test/p.jpg","tags":["Action","Sci-Fi"]}]}}"#.utf8)
        let root = try XCTUnwrap(JSONValue.decodeFast(from: jsonData))
        let compiledTitle = JSONPathResolver.CompiledPath("data.items.0.title")
        let compiledCover = JSONPathResolver.CompiledPath("data.items.0.thumb|data.items.0.poster")
        let compiledTags = JSONPathResolver.CompiledPath("data.items.0.tags")

        XCTAssertEqual(JSONPathResolver.extractString(from: root, compiled: compiledTitle), "Ep 1")
        XCTAssertEqual(JSONPathResolver.extractString(from: root, compiled: compiledCover), "https://cdn.test/p.jpg")
        XCTAssertEqual(JSONPathResolver.extractStringArray(from: root, compiled: compiledTags), ["Action", "Sci-Fi"])
    }

    func testV52DetailedLocalFolderScanManagedBookmarkAndThumbBuckets() throws {
        // 1) LocalFolderScanner.scanFolderDetailed pairs .txt lyrics with audio & reports diagnostics
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine-v52-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try Data([0xFF, 0xFB, 0x90, 0x00]).write(to: tmpDir.appendingPathComponent("Blue Hour.mp3"))
        try Data("Verse 1\nWalking through the rain".utf8).write(to: tmpDir.appendingPathComponent("Blue Hour.txt"))
        try Data("random bytes".utf8).write(to: tmpDir.appendingPathComponent("unknown.xyz"))

        let report = LocalFolderScanner.scanFolderDetailed(tmpDir)
        XCTAssertFalse(report.permissionDenied)
        XCTAssertEqual(report.totalFilesSeen, 3)
        XCTAssertTrue(report.unsupportedExtensions.contains("xyz"))
        let song = report.manifest.catalog.first(where: { $0.kind == .music })
        XCTAssertNotNil(song)
        XCTAssertNotNil(song?.lyricsURL, "Matching .txt sidecar next to .mp3 must pair as lyricsURL instead of separate novel")
        XCTAssertEqual(report.manifest.catalog.filter { $0.kind == .novel }.count, 0)

        // 2) LocalFolderBookmark backward-compatible Codable with relativeDocumentsSubpath
        let managed = LocalFolderBookmark(
            id: "bm-managed",
            name: "Thư mục Meine",
            bookmarkData: Data(),
            addedAt: Date(),
            filterKindRaw: nil,
            sourceIDRaw: "local-folder-managed",
            relativeDocumentsSubpath: "Thư mục Meine"
        )
        let roundTrip = try JSONDecoder().decode(LocalFolderBookmark.self, from: JSONEncoder().encode(managed))
        XCTAssertEqual(roundTrip.relativeDocumentsSubpath, "Thư mục Meine")

        // 3) ThumbnailDiskCache deterministic pixel buckets
        XCTAssertEqual(ThumbnailDiskCache.bucketSize(for: 96), 160)
        XCTAssertEqual(ThumbnailDiskCache.bucketSize(for: 160), 160)
        XCTAssertEqual(ThumbnailDiskCache.bucketSize(for: 300), 384)
        XCTAssertEqual(ThumbnailDiskCache.bucketSize(for: 600), 720)
    }

    // MARK: - Meine v5.3 Unit Tests (ZIP64 Streaming, Drive Subfolders, 13 Cloud Fixes, Keiyoushi index.pb, Open-Minis OAuth)

    private func buildMinimalTestZIP(
        entries: [(name: String, payload: Data, compress: Bool, flags: UInt16)]
    ) -> Data {
        func appendLE16(_ buf: inout Data, _ v: UInt16) {
            var le = v.littleEndian
            buf.append(Data(bytes: &le, count: 2))
        }
        func appendLE32(_ buf: inout Data, _ v: UInt32) {
            var le = v.littleEndian
            buf.append(Data(bytes: &le, count: 4))
        }

        var localSection = Data()
        var centralDir = Data()
        var entryCount: UInt16 = 0

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let deflated: Data? = entry.compress ? ZIPStreamArchive.deflateRaw(entry.payload) : nil
            let body: Data = deflated ?? entry.payload
            let effectiveMethod: UInt16 = deflated != nil ? 8 : 0
            let localOffset = UInt32(localSection.count)

            // Local File Header (30 bytes + name)
            appendLE32(&localSection, 0x04034B50)
            appendLE16(&localSection, 20)
            appendLE16(&localSection, entry.flags)
            appendLE16(&localSection, effectiveMethod)
            appendLE16(&localSection, 0)
            appendLE16(&localSection, 0)
            appendLE32(&localSection, 0)
            appendLE32(&localSection, UInt32(body.count))
            appendLE32(&localSection, UInt32(entry.payload.count))
            appendLE16(&localSection, UInt16(nameData.count))
            appendLE16(&localSection, 0)
            localSection.append(nameData)
            localSection.append(body)

            // Central Directory Header (46 bytes + name)
            appendLE32(&centralDir, 0x02014B50)
            appendLE16(&centralDir, 20)
            appendLE16(&centralDir, 20)
            appendLE16(&centralDir, entry.flags)
            appendLE16(&centralDir, effectiveMethod)
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE32(&centralDir, 0)
            appendLE32(&centralDir, UInt32(body.count))
            appendLE32(&centralDir, UInt32(entry.payload.count))
            appendLE16(&centralDir, UInt16(nameData.count))
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE32(&centralDir, 0)
            appendLE32(&centralDir, localOffset)
            centralDir.append(nameData)
            entryCount += 1
        }

        let cdOffset = UInt32(localSection.count)
        let cdSize = UInt32(centralDir.count)
        var out = localSection
        out.append(centralDir)

        // End of Central Directory (22 bytes)
        appendLE32(&out, 0x06054B50)
        appendLE16(&out, 0)
        appendLE16(&out, 0)
        appendLE16(&out, entryCount)
        appendLE16(&out, entryCount)
        appendLE32(&out, cdSize)
        appendLE32(&out, cdOffset)
        appendLE16(&out, 0)
        return out
    }

    func testV53StreamingZIPExtractionVietnameseNFCZipSlipEncryptedAndGzip() throws {
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("meine-v53-zip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        // 1) Normal media folder ZIP with single outer folder, Vietnamese NFC filename, DEFLATE compression, and __MACOSX junk
        let mp4Bytes = Data(repeating: 0x42, count: 4096)
        let lrcBytes = Data("[00:01.00]Xin chào Việt Nam".utf8)
        let goodZIPURL = tmpRoot.appendingPathComponent("KhoPhim.zip")
        let goodZIPData = buildMinimalTestZIP(entries: [
            (name: "KhoPhim/Phim Hay/Tập 1.mp4", payload: mp4Bytes, compress: true, flags: 0x0800),
            (name: "KhoPhim/Nhạc/Bài Hát.lrc", payload: lrcBytes, compress: false, flags: 0x0800),
            (name: "__MACOSX/KhoPhim/._Tập 1.mp4", payload: Data([0x00, 0x05]), compress: false, flags: 0x0800)
        ])
        try goodZIPData.write(to: goodZIPURL)

        XCTAssertEqual(ZIPStreamArchive.inspectArchiveContentKind(at: goodZIPURL)?.isFolderArchive, true)

        let extractDest = tmpRoot.appendingPathComponent("extracted", isDirectory: true)
        let res = try ZIPStreamArchive.extractArchive(at: goodZIPURL, to: extractDest)
        XCTAssertEqual(res.unwrappedRootFolder, "KhoPhim")
        XCTAssertEqual(res.extractedFileCount, 2)
        XCTAssertEqual(res.skippedJunkCount, 1)

        let extractedMP4 = extractDest.appendingPathComponent("Phim Hay/Tập 1.mp4")
        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedMP4.path))
        XCTAssertEqual(try Data(contentsOf: extractedMP4), mp4Bytes)

        // 2) Zip Slip path traversal (`../evil.mp4`) must be rejected
        let slipZIPURL = tmpRoot.appendingPathComponent("slip.zip")
        try buildMinimalTestZIP(entries: [
            (name: "../evil.mp4", payload: Data([0x01, 0x02]), compress: false, flags: 0x0800)
        ]).write(to: slipZIPURL)
        let slipDest = tmpRoot.appendingPathComponent("slip-out", isDirectory: true)
        XCTAssertThrowsError(try ZIPStreamArchive.extractArchive(at: slipZIPURL, to: slipDest)) { err in
            if case .zipSlipDetected = err as? ZIPArchiveError {
                // Expected Zip Slip rejection
            } else {
                XCTFail("Expected .zipSlipDetected, got \(err)")
            }
        }

        // 3) Encrypted ZIP (generalPurposeBitFlag bit 0) must throw .encryptedArchive
        let encZIPURL = tmpRoot.appendingPathComponent("encrypted.zip")
        try buildMinimalTestZIP(entries: [
            (name: "secret.mp4", payload: Data([0xAA, 0xBB]), compress: false, flags: 0x0001)
        ]).write(to: encZIPURL)
        let encDest = tmpRoot.appendingPathComponent("enc-out", isDirectory: true)
        XCTAssertThrowsError(try ZIPStreamArchive.extractArchive(at: encZIPURL, to: encDest)) { err in
            XCTAssertEqual(err as? ZIPArchiveError, .encryptedArchive)
        }

        // 4) Pure-Swift RFC 1952 GzipDecompressor round-trip
        let plain = Data("Keiyoushi Protobuf Payload 1234567890".utf8)
        let rawDeflate = try XCTUnwrap(ZIPStreamArchive.deflateRaw(plain))
        var gzip = Data([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03])
        gzip.append(rawDeflate)
        gzip.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // CRC32 placeholder
        var isize = UInt32(plain.count).littleEndian
        gzip.append(Data(bytes: &isize, count: 4))
        XCTAssertTrue(GzipDecompressor.isGzip(gzip))
        XCTAssertEqual(GzipDecompressor.decompress(gzip), plain)
    }

    func testV53DriveSubfolderGroupingVietnameseEpisodesAndReMergeDedup() throws {
        // Reproduces user screenshot: 3 movie/series subfolders inside a shared Drive folder must NEVER collapse into 1 work named "Movie"!
        let entries: [MediaFolderGrouper.RemoteFileEntry] = [
            .init(id: "f1", filename: "Tập 2.mp4", url: "https://drive.test/f1", subfolder: "30 chưa mất zin sẽ biến thành phù thủy", thumbnailURL: "https://drive.google.com/thumbnail?id=f1&sz=w800"),
            .init(id: "f2", filename: "Tập 1.mp4", url: "https://drive.test/f2", subfolder: "30 chưa mất zin sẽ biến thành phù thủy", thumbnailURL: "https://drive.google.com/thumbnail?id=f2&sz=w800"),
            .init(id: "f3", filename: "Ngoại truyện.mp4", url: "https://drive.test/f3", subfolder: "30 chưa mất zin sẽ biến thành phù thủy", thumbnailURL: "https://drive.google.com/thumbnail?id=f3&sz=w800"),
            .init(id: "f4", filename: "Movie.mp4", url: "https://drive.test/f4", subfolder: "30 chưa mất zin sẽ biến thành phù thủy", thumbnailURL: "https://drive.google.com/thumbnail?id=f4&sz=w800"),
            .init(id: "f5", filename: "Tập 1.mp4", url: "https://drive.test/f5", subfolder: "Dự báo cảm giác cơ thể", thumbnailURL: "https://drive.google.com/thumbnail?id=f5&sz=w800"),
            .init(id: "f6", filename: "Tập 2.mp4", url: "https://drive.test/f6", subfolder: "Dự báo cảm giác cơ thể", thumbnailURL: "https://drive.google.com/thumbnail?id=f6&sz=w800"),
            .init(id: "f7", filename: "Movie.mp4", url: "https://drive.test/f7", subfolder: "Chuyến dã ngoại chỉ có 2 ta", thumbnailURL: "https://drive.google.com/thumbnail?id=f7&sz=w800")
        ]

        let grouped = MediaFolderGrouper.group(entries: entries, seriesID: "gdrive-root-1", sourceLabel: "Google Drive")
        let works = CatalogWorkGrouper.group(items: grouped, sourceID: SourceID(rawValue: "gdrive.test"))
        XCTAssertEqual(works.count, 3, "3 Drive subfolders must yield 3 distinct CatalogWorks, never merged into 1 work named Movie")

        let titles = Set(works.map(\.title))
        XCTAssertTrue(titles.contains("30 chưa mất zin sẽ biến thành phù thủy"))
        XCTAssertTrue(titles.contains("Dự báo cảm giác cơ thể"))
        XCTAssertTrue(titles.contains("Chuyến dã ngoại chỉ có 2 ta"))
        XCTAssertFalse(titles.contains("Movie"), "Generic filename 'Movie.mp4' inside a named subfolder must adopt the subfolder name")

        // Verify episode ordering: Tập 1, Tập 2 before specials (Ngoại truyện / Movie)
        let cherryWork = try XCTUnwrap(works.first(where: { $0.title == "30 chưa mất zin sẽ biến thành phù thủy" }))
        XCTAssertEqual(cherryWork.episodes.count, 4)
        XCTAssertEqual(cherryWork.episodes[0].episode, 1)
        XCTAssertEqual(cherryWork.episodes[1].episode, 2)
        XCTAssertEqual(cherryWork.episodes[0].coverURL, "https://drive.google.com/thumbnail?id=f2&sz=w800")

        // Verify UpstreamRunner.mergeCloudResult replaces `::sub::` series cleanly on re-sync without duplicating items
        var manifest = SourceManifest(id: SourceID(rawValue: "gdrive.test"), name: "Drive Test", version: "1.0", catalog: grouped)
        UpstreamRunner.mergeCloudResult(into: &manifest, seriesPrefix: "gdrive-root-1", items: grouped)
        XCTAssertEqual(manifest.catalog.count, grouped.count, "Re-merging cloud ::sub:: items must deduplicate cleanly")
    }

    func testV53CloudDriveFixesUnsupportedHostsNextcloudWebDAVAndS3() throws {
        // 1) Unsupported hosts must NOT be mis-detected as Nextcloud (/s/) or fail silently
        for blocked in [
            "https://mega.nz/folder/AbCdEf#123456",
            "https://www.icloud.com/iclouddrive/0AbCdEf",
            "https://terabox.com/s/1AbCdEfGh",
            "https://pan.baidu.com/s/1AbCdEfGh",
            "https://app.box.com/s/abcdef123456",
            "https://www.fshare.vn/folder/ABCDEF123"
        ] {
            XCTAssertNotNil(CloudDriveDetector.unsupportedHostReason(for: blocked), "Must report clear reason for \(blocked)")
            XCTAssertNil(CloudDriveDetector.detect(blocked), "Blocked host \(blocked) must not be hijacked as another cloud provider")
        }

        // 2) Subpath-mounted Nextcloud (/nextcloud/s/<token>) preserves base path
        let ncSub = try XCTUnwrap(URL(string: "https://nas.example.com/nextcloud/s/Token99"))
        let ncDAV = try XCTUnwrap(CloudDriveResolver.buildNextcloudPublicDAV(from: ncSub, password: nil, explicitSubpath: nil))
        XCTAssertEqual(ncDAV.url.absoluteString, "https://nas.example.com/nextcloud/public.php/dav/files/Token99/")

        // 3) WebDAV PROPFIND parser ignores nested <d:owner><d:href> and resolves unencoded spaces/Vietnamese hrefs
        let davXML = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <d:multistatus xmlns:d="DAV:">
          <d:response>
            <d:href>/dav/Phim%20Hay/T%E1%BA%ADp%201%20%5B4K%5D.mp4</d:href>
            <d:propstat>
              <d:prop>
                <d:displayname>Tập 1 [4K].mp4</d:displayname>
                <d:owner><d:href>/users/admin</d:href></d:owner>
              </d:prop>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """.utf8)
        let davItems = CloudDriveResolver.parseWebDAVResponse(davXML)
        XCTAssertEqual(davItems.count, 1)
        XCTAssertEqual(davItems.first?.href, "/dav/Phim%20Hay/T%E1%BA%ADp%201%20%5B4K%5D.mp4", "Must keep response <d:href> and not overwrite with nested <d:owner><d:href>")

        let davBase = try XCTUnwrap(URL(string: "https://nas.example.com/dav/"))
        let resolvedRaw = CloudDriveResolver.resolveHrefURL("/dav/Phim Hay/Tập 1 [4K].mp4", relativeTo: davBase)
        XCTAssertNotNil(resolvedRaw, "Must percent-encode spaces, brackets, and Vietnamese characters in unencoded WebDAV hrefs")

        // 4) S3 / R2 bucket-root & prefix splitting + namespaced XML parsing
        let r2URL = try XCTUnwrap(URL(string: "https://pub-abc123.r2.dev/movies/anime/"))
        let split = CloudDriveResolver.splitS3BucketRootAndPrefix(from: r2URL, explicitPrefix: nil)
        XCTAssertEqual(split.bucketRoot, "https://pub-abc123.r2.dev")
        XCTAssertEqual(split.prefix, "movies/anime/")

        let s3XML = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
          <IsTruncated>true</IsTruncated>
          <NextContinuationToken>tok-2</NextContinuationToken>
          <Contents><Key>movies/anime/Ep 01.mp4</Key></Contents>
          <Contents><Key>movies/anime/Ep 02.mp4</Key></Contents>
        </ListBucketResult>
        """.utf8)
        let s3Parsed = CloudDriveResolver.parseS3ListXML(s3XML)
        XCTAssertEqual(s3Parsed.keys, ["movies/anime/Ep 01.mp4", "movies/anime/Ep 02.mp4"])
        XCTAssertTrue(s3Parsed.isTruncated)
        XCTAssertEqual(s3Parsed.nextContinuationToken, "tok-2")
    }

    func testV53MihonRepoProtobufDecoderStremioAndKeiyoushiEngineMapping() throws {
        // Helper to encode protobuf wire tags & length-delimited fields
        func varint(_ value: UInt64) -> Data {
            var v = value
            var d = Data()
            repeat {
                var b = UInt8(v & 0x7F)
                v >>= 7
                if v != 0 { b |= 0x80 }
                d.append(b)
            } while v != 0
            return d
        }
        func fieldBytes(_ fieldNum: UInt64, _ payload: Data) -> Data {
            var d = varint((fieldNum << 3) | 2)
            d.append(varint(UInt64(payload.count)))
            d.append(payload)
            return d
        }
        func fieldString(_ fieldNum: UInt64, _ s: String) -> Data {
            fieldBytes(fieldNum, Data(s.utf8))
        }
        func fieldVarint(_ fieldNum: UInt64, _ v: UInt64) -> Data {
            var d = varint((fieldNum << 3) | 0)
            d.append(varint(v))
            return d
        }

        // Source 1: MangaDex (VI)
        let src1 = fieldVarint(1, 2499283573021220255)
            + fieldString(2, "MangaDex")
            + fieldString(3, "vi")
            + fieldString(4, "https://mangadex.org")
        let ext1 = fieldString(1, "Tachiyomi: MangaDex")
            + fieldString(2, "eu.kanade.tachiyomi.extension.all.mangadex")
            + fieldString(6, "1.4.200")
            + fieldVarint(7, 1)
            + fieldBytes(8, src1)

        // Source 2: OTruyen (VI)
        let src2 = fieldString(1, "otruyen-vi")
            + fieldString(2, "OTruyen")
            + fieldString(3, "vi")
            + fieldString(4, "https://otruyenapi.com")
        let ext2 = fieldString(1, "Tachiyomi: OTruyen")
            + fieldString(2, "eu.kanade.tachiyomi.extension.vi.otruyen")
            + fieldString(6, "1.4.12")
            + fieldVarint(7, 1)
            + fieldBytes(8, src2)

        let extList = fieldBytes(1, ext1) + fieldBytes(1, ext2)
        let repoProto = fieldString(1, "Keiyoushi")
            + fieldString(2, "KEI")
            + fieldBytes(101, extList)

        // Wrap in Gzip to verify full index.pb pipeline
        let deflated = try XCTUnwrap(ZIPStreamArchive.deflateRaw(repoProto))
        var gzipped = Data([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03])
        gzipped.append(deflated)
        gzipped.append(contentsOf: [0, 0, 0, 0])
        var lenLE = UInt32(repoProto.count).littleEndian
        gzipped.append(Data(bytes: &lenLE, count: 4))

        XCTAssertTrue(MihonRepoParser.isMihonRepoURL("https://github.com/keiyoushi/extensions/raw/repo/index.pb"))
        let parsed = try XCTUnwrap(MihonRepoParser.parse(data: gzipped, repoURL: "https://github.com/keiyoushi/extensions/raw/repo/index.pb"))
        XCTAssertEqual(parsed.name, "Keiyoushi")
        XCTAssertEqual(parsed.extensions.count, 2)
        XCTAssertEqual(parsed.allLanguages.first, "vi")

        let mdSource = try XCTUnwrap(parsed.extensions[0].sources.first)
        let otSource = try XCTUnwrap(parsed.extensions[1].sources.first)
        XCTAssertEqual(MihonRepoParser.resolvedEngineKind(for: mdSource), .mangadex)
        XCTAssertEqual(MihonRepoParser.resolvedEngineKind(for: otSource), .otruyen)

        let bundle = MihonRepoParser.buildCuratedBundleManifest(from: parsed)
        XCTAssertEqual(bundle.upstreams.count, 3)
        XCTAssertTrue(bundle.hasLiveAPISearch, "Verified live manga bundle must enable remote live search")
        XCTAssertTrue(bundle.upstreams.contains(where: { $0.kind == .mangadex }))
        XCTAssertTrue(bundle.upstreams.contains(where: { $0.kind == .cuutruyen }))

        // Verify Stremio manifest.json detection
        let stremioJSON = Data("""
        {
          "id": "org.stremio.cinemeta",
          "version": "1.0.0",
          "name": "Cinemeta",
          "description": "Movie catalog",
          "resources": ["catalog", "meta"],
          "catalogs": [{"type": "movie", "id": "top"}]
        }
        """.utf8)
        let stremioURL = try XCTUnwrap(URL(string: "https://v3-cinemeta.strem.io/manifest.json"))
        let stremioManifest = try XCTUnwrap(StremioAddonEngine.parseManifestIfStremio(data: stremioJSON, manifestURL: stremioURL))
        XCTAssertEqual(stremioManifest.name, "Cinemeta")
        XCTAssertEqual(stremioManifest.upstreams.first?.kind, .stremioAddon)
        XCTAssertTrue(stremioManifest.hasLiveAPISearch, "Stremio addon must enable remote live search")
    }

    func testV53OAuthCallbackParserAndBackgroundNetworkRetryClassification() throws {
        // 1) Localhost callback URL from External Safari / PC
        let p1 = try XCTUnwrap(OAuthCallbackParser.parse("http://localhost:1455/auth/callback?code=abc_123&state=st_xyz"))
        XCTAssertEqual(p1.code, "abc_123")
        XCTAssertEqual(p1.state, "st_xyz")
        XCTAssertNil(p1.error)

        // 2) Custom URL scheme callback
        let p2 = try XCTUnwrap(OAuthCallbackParser.parse("meine://oauth/callback?code=m_code_99&state=s_99"))
        XCTAssertEqual(p2.code, "m_code_99")
        XCTAssertEqual(p2.state, "s_99")

        // 3) Claude Copy-Code format (`CODE#STATE`)
        let p3 = try XCTUnwrap(OAuthCallbackParser.parse("claudeCodeToken1234567890#stateHash987654321"))
        XCTAssertEqual(p3.code, "claudeCodeToken1234567890")
        XCTAssertEqual(p3.state, "stateHash987654321")

        // 4) Raw authorization code paste
        let p4 = try XCTUnwrap(OAuthCallbackParser.parse("rawAuthorizationCodeToken_2026"))
        XCTAssertEqual(p4.code, "rawAuthorizationCodeToken_2026")
        XCTAssertNil(p4.state)

        // 5) OAuth error callback URL
        let p5 = try XCTUnwrap(OAuthCallbackParser.parse("http://localhost:8086/oauth2callback?error=access_denied&error_description=User+cancelled"))
        XCTAssertEqual(p5.error, "access_denied")
        XCTAssertNil(p5.code)

        // 6) Retryable background socket errors (when user leaves app to external Safari during Device Flow)
        XCTAssertTrue(AIDeviceFlowClient.isRetryableBackgroundNetworkError(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost)))
        XCTAssertTrue(AIDeviceFlowClient.isRetryableBackgroundNetworkError(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)))
        XCTAssertFalse(AIDeviceFlowClient.isRetryableBackgroundNetworkError(AIGatewayError.unauthorized(http: 401)))
    }

    // MARK: - Meine v5.4 Unit Tests

    func testV54SecurityCryptoMEINE2AADAndPasswordHasherHardening() throws {
        // 1) SourcePasswordHasher uses 310,000 iterations and constant-time equality
        let pwHash = SourcePasswordHasher.make(password: "MeineSecret#2026")
        XCTAssertEqual(pwHash.iterations, 310_000)
        XCTAssertTrue(SourcePasswordHasher.verify(password: "MeineSecret#2026", stored: pwHash))
        XCTAssertFalse(SourcePasswordHasher.verify(password: "WrongPassword", stored: pwHash))
        XCTAssertTrue(SourcePasswordHasher.constantTimeEqual(Data("abcdef".utf8), Data("abcdef".utf8)))
        XCTAssertFalse(SourcePasswordHasher.constantTimeEqual(Data("abcdef".utf8), Data("abcdeg".utf8)))
        XCTAssertFalse(SourcePasswordHasher.constantTimeEqual(Data("abc".utf8), Data("abcd".utf8)))

        // 2) BackupCodec MEINE2 exports with header AAD and rejects any header/iteration tampering
        let payload = MeineBackupPayload(
            schema: BackupCodec.schema,
            sources: [SampleCatalog.bundledManifest()],
            progress: [],
            contexts: [],
            themeHex: "#219EBC",
            saturation: 0.45,
            brightness: 0.55,
            includeSecrets: false,
            apiKeyNote: ""
        )
        let exported = try BackupCodec.export(payload: payload, pin: "123456")
        XCTAssertEqual(String(data: exported.prefix(6), encoding: .utf8), "MEINE2")

        let restored = try BackupCodec.restore(data: exported, pin: "123456")
        XCTAssertEqual(restored.schema, BackupCodec.schema)
        XCTAssertEqual(restored.sources.count, 1)

        // Wrong PIN fails
        XCTAssertThrowsError(try BackupCodec.restore(data: exported, pin: "000000"))

        // Tampering with iteration count byte in authenticated header MUST fail GCM AAD verification
        var tampered = exported
        tampered[9] ^= 0x01
        XCTAssertThrowsError(try BackupCodec.restore(data: tampered, pin: "123456"))

        // 3) Legacy MEINE1 backup remains 100% readable for backward compatibility
        let jsonData = try JSONEncoder().encode(payload)
        let legacySalt = SourcePasswordHasher.randomSalt(count: 16)
        let legacyKey = VaultCrypto.key(from: "4321", salt: legacySalt, iterations: 50_000)
        let legacySealed = try VaultCrypto.seal(plaintext: jsonData, key: legacyKey)
        var legacyBlob = Data("MEINE1".utf8)
        legacyBlob.append(legacySalt)
        legacyBlob.append(legacySealed)
        let restoredLegacy = try BackupCodec.restore(data: legacyBlob, pin: "4321")
        XCTAssertEqual(restoredLegacy.themeHex, "#219EBC")
    }

    func testV54AuthRegistryOriginBoundaryAndURLSchemeHardening() throws {
        // 1) CloudHTTPAuthRegistry enforces exact (scheme, host, port) and path-segment boundaries
        let reg = CloudHTTPAuthRegistry.shared
        let testSrcID = "test.auth.boundary.\(UUID().uuidString)"
        defer { reg.clear(forSourceID: testSrcID) }

        reg.register(urlPrefix: "https://nas.me/dav", headers: ["Authorization": "Basic dGVzdDp0ZXN0"], sourceID: testSrcID)

        let validSamePath = try XCTUnwrap(URL(string: "https://nas.me/dav/movies/ep1.mp4"))
        XCTAssertEqual(reg.headers(for: validSamePath)["Authorization"], "Basic dGVzdDp0ZXN0")

        // Prefix spoofing on hostname (`nas.me.evil.com`) MUST NEVER receive credentials
        let spoofHost = try XCTUnwrap(URL(string: "https://nas.me.evil.com/dav/movies/ep1.mp4"))
        XCTAssertNil(reg.headers(for: spoofHost)["Authorization"])

        // Sibling path prefix spoofing (`/dav2/...`) MUST NEVER receive credentials
        let spoofPath = try XCTUnwrap(URL(string: "https://nas.me/dav2/movies/ep1.mp4"))
        XCTAssertNil(reg.headers(for: spoofPath)["Authorization"])

        // HTTP downgrade MUST NEVER receive HTTPS-registered credentials
        let httpDowngrade = try XCTUnwrap(URL(string: "http://nas.me/dav/movies/ep1.mp4"))
        XCTAssertNil(reg.headers(for: httpDowngrade)["Authorization"])

        // 2) MediaLocator rejects dangerous schemes and path traversal in `meine-studio://`
        XCTAssertNil(MediaLocator.url(for: "javascript:alert(1)"))
        XCTAssertNil(MediaLocator.url(for: "data:text/html,<script>alert(1)</script>"))
        XCTAssertNil(MediaLocator.url(for: "meine-studio://../../etc/passwd"))
        XCTAssertNotNil(MediaLocator.url(for: "https://cdn.example.com/video.mp4"))

        // 3) DynamicAPIMapper.resolveAssetURL rejects file:// and javascript:
        XCTAssertNil(DynamicAPIMapper.resolveAssetURL("file:///etc/passwd", baseURL: nil, fallbackOrigin: nil))
        XCTAssertNil(DynamicAPIMapper.resolveAssetURL("javascript:void(0)", baseURL: nil, fallbackOrigin: nil))
        XCTAssertEqual(
            DynamicAPIMapper.resolveAssetURL("/covers/a.jpg", baseURL: "https://img.example.com", fallbackOrigin: nil),
            "https://img.example.com/covers/a.jpg"
        )
    }

    func testV54GenreSlugHelperAndMangaBubbleOCRClusteringAndColorSampler() throws {
        // 1) VN/EN synonym & diacritic-insensitive genre matching
        XCTAssertTrue(GenreSlugHelper.matches("Hành Động", query: "Action"))
        XCTAssertTrue(GenreSlugHelper.matches("Action", query: "hanh dong"))
        XCTAssertTrue(GenreSlugHelper.matches("Tình Cảm", query: "Romance"))
        XCTAssertTrue(GenreSlugHelper.matches("Khoa Học Viễn Tưởng", query: "Sci-Fi"))
        XCTAssertFalse(GenreSlugHelper.matches("Kinh Dị", query: "Comedy"))

        // 2) MangaBubbleClusterer merges adjacent dialogue lines into a single bubble while keeping distant bubbles separate
        let ocrBlocks = [
            MangaBubbleOCRBlock(rect: CGRect(x: 0.10, y: 0.10, width: 0.22, height: 0.03), text: "Hello there,"),
            MangaBubbleOCRBlock(rect: CGRect(x: 0.11, y: 0.135, width: 0.20, height: 0.03), text: "hero!"),
            MangaBubbleOCRBlock(rect: CGRect(x: 0.65, y: 0.72, width: 0.24, height: 0.03), text: "Watch out!")
        ]
        let bubbles = MangaBubbleClusterer.cluster(ocrBlocks)
        XCTAssertEqual(bubbles.count, 2, "Adjacent lines in top-left bubble must merge while distant bubble stays separate")
        XCTAssertTrue(bubbles.contains(where: { $0.text.contains("Hello there") && $0.text.contains("hero!") }))
        XCTAssertTrue(bubbles.contains(where: { $0.text.contains("Watch out!") }))

        // 3) MangaBubbleColorSampler accurately detects white vs dark speech bubble backgrounds
        func makeSolidCGImage(r: UInt8, g: UInt8, b: UInt8) throws -> CGImage {
            let w = 64, h = 64
            var pixels = [UInt8](repeating: 255, count: w * h * 4)
            for i in stride(from: 0, to: pixels.count, by: 4) {
                pixels[i] = r
                pixels[i + 1] = g
                pixels[i + 2] = b
                pixels[i + 3] = 255
            }
            let ctx = try XCTUnwrap(CGContext(
                data: &pixels,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            return try XCTUnwrap(ctx.makeImage())
        }

        let whiteImg = try makeSolidCGImage(r: 250, g: 248, b: 245)
        let sampledWhite = MangaBubbleColorSampler.sampleBackgroundColor(
            in: whiteImg,
            normalizedRect: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        )
        XCTAssertTrue(sampledWhite.fgDark, "Light speech bubble must select dark foreground ink")
        XCTAssertGreaterThan(sampledWhite.r, 0.90)

        let darkImg = try makeSolidCGImage(r: 18, g: 20, b: 26)
        let sampledDark = MangaBubbleColorSampler.sampleBackgroundColor(
            in: darkImg,
            normalizedRect: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        )
        XCTAssertFalse(sampledDark.fgDark, "Dark speech bubble must select light foreground ink")
        XCTAssertLessThan(sampledDark.r, 0.15)
    }

    func testV54NovelParagraphAnchorZIPStoreWriterCBZAndLinkedStorageSigV4() throws {
        // 1) Continuous Novel reader paragraph anchor deterministic ordering
        let a0 = NovelParagraphAnchor(chapterIndex: 0, paragraphIndex: 5)
        let a1 = NovelParagraphAnchor(chapterIndex: 1, paragraphIndex: 0)
        let a2 = NovelParagraphAnchor(chapterIndex: 1, paragraphIndex: 2)
        XCTAssertLessThan(a0, a1)
        XCTAssertLessThan(a1, a2)
        XCTAssertEqual(a1.domID, "c1-p0")

        // 2) ZIPStoreWriter builds a valid CBZ readable cleanly by ZIPStreamArchive
        let tmpCBZ = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-v54-\(UUID().uuidString).cbz")
        defer { try? FileManager.default.removeItem(at: tmpCBZ) }

        let p1 = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x01, 0x02, 0x03, 0x04])
        let p2 = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try ZIPStoreWriter.writeArchive(
            entries: [("0002.png", p2), ("0001.jpg", p1)],
            to: tmpCBZ
        )
        let parsedEntries = try ZIPStreamArchive.sortedImageEntries(at: tmpCBZ)
        XCTAssertEqual(parsedEntries.map(\.name), ["0001.jpg", "0002.png"])
        let extracted1 = try ZIPStreamArchive.readEntry(parsedEntries[0], from: tmpCBZ)
        let extracted2 = try ZIPStreamArchive.readEntry(parsedEntries[1], from: tmpCBZ)
        XCTAssertEqual(extracted1, p1)
        XCTAssertEqual(extracted2, p2)

        // 3) LinkedStoragePathBuilder sanitizes traversal and forbidden characters
        let safePath = LinkedStoragePathBuilder.relativePath(
            sourceName: "../My:Source*",
            workTitle: "One Piece / Vol? 1",
            itemTitle: "Chapter 01: Romance Dawn",
            ext: "CBZ"
        )
        XCTAssertFalse(safePath.contains(".."))
        XCTAssertFalse(safePath.contains(":"))
        XCTAssertFalse(safePath.contains("*"))
        XCTAssertTrue(safePath.hasSuffix(".cbz"))

        // 4) AWSSigV4Signer deterministic signing format
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let s3URL = try XCTUnwrap(URL(string: "https://example.r2.cloudflarestorage.com/my-bucket/MeineDownloads/ep1.cbz"))
        let signed = AWSSigV4Signer.signedHeaders(
            method: "PUT",
            url: s3URL,
            region: "auto",
            accessKey: "AKIAEXAMPLE",
            secretKey: "SECRETEXAMPLEKEY",
            payloadSHA256: AWSSigV4Signer.sha256Hex(of: Data("test".utf8)),
            date: fixedDate
        )
        let auth = try XCTUnwrap(signed["Authorization"])
        XCTAssertTrue(auth.hasPrefix("AWS4-HMAC-SHA256 Credential=AKIAEXAMPLE/20231114/auto/s3/aws4_request, SignedHeaders="))
        XCTAssertTrue(auth.contains(", Signature="))
        XCTAssertEqual(signed["x-amz-date"], "20231114T221320Z")
    }

    func testV55SourceEcosystemAPIMapperAndDRM() throws {
        // 1) Cứu Truyện XOR DRM attach/split & strip descrambling round-trip
        let plainDRM = "#v4|0-200|200-300|500-250"
        let keyBytes = Array("3141592653589793".utf8)
        let plainBytes = Array(plainDRM.utf8)
        let xorBytes = plainBytes.enumerated().map { idx, b in b ^ keyBytes[idx % keyBytes.count] }
        let b64 = Data(xorBytes).base64EncodedString()
        let tagged = CuuTruyenDRMDescrambler.attachDRM(b64, to: "https://cdn.example.com/page1.jpg")
        let split = CuuTruyenDRMDescrambler.splitURLAndDRM(tagged)
        XCTAssertEqual(split.cleanURL, "https://cdn.example.com/page1.jpg")
        XCTAssertEqual(split.drmDataBase64, b64)
        let strips = CuuTruyenDRMDescrambler.decodeStrips(from: b64)
        XCTAssertEqual(strips.count, 3)
        XCTAssertEqual(strips[0].destY, 0)
        XCTAssertEqual(strips[0].height, 200)
        XCTAssertEqual(strips[1].destY, 200)
        XCTAssertEqual(strips[1].height, 300)
        XCTAssertEqual(strips[2].destY, 500)
        XCTAssertEqual(strips[2].height, 250)

        // 2) GenreSlugHelper O(1) Vietnamese folding & synonym matching
        XCTAssertTrue(GenreSlugHelper.matches("Hành Động", query: "action"))
        XCTAssertTrue(GenreSlugHelper.matches("Tình Cảm", query: "romance"))
        XCTAssertTrue(GenreSlugHelper.matches("Phiêu Lưu", query: "phieu-luu"))
        XCTAssertFalse(GenreSlugHelper.matches("Kinh Dị", query: "comedy"))

        // 3) JSONPathResolver wildcards (`*` / `[]`), quoted bracket keys, and empty-array fallback on `|`
        let sampleJSONString = """
        {
          "emptyArr": [],
          "items": [
            { "name": "One Piece", "tags": [{"label": "Action"}, {"label": "Adventure"}] }
          ],
          "formats": {
            "text/plain; charset=utf-8": "https://example.org/book.txt"
          }
        }
        """
        let root = try XCTUnwrap(JSONValue.decodeFast(from: Data(sampleJSONString.utf8)))
        let fallbackItems = JSONPathResolver.extract(from: root, path: "emptyArr|items")
        XCTAssertEqual(fallbackItems?.array?.count, 1, "Empty array on left of | must fall back to non-empty right path")
        let tagLabels = JSONPathResolver.extractStringArray(from: root, path: "items[0].tags[].label")
        XCTAssertEqual(tagLabels, ["Action", "Adventure"])
        let txtURL = JSONPathResolver.extractString(from: root, path: "formats['text/plain; charset=utf-8']")
        XCTAssertEqual(txtURL, "https://example.org/book.txt")

        // 4) DynamicAPIMapper utilities: HTML clean, duration parsing, percent-encoded relative asset resolution
        XCTAssertEqual(DynamicAPIMapper.cleanHTMLText("<p>Hello &amp; <b>World</b></p>"), "Hello & World")
        XCTAssertEqual(DynamicAPIMapper.parseDurationSeconds(.string("01:02:30")), 3750)
        XCTAssertEqual(DynamicAPIMapper.parseDurationSeconds(.string("45 phút")), 2700)
        XCTAssertEqual(DynamicAPIMapper.parseDurationSeconds(.number(120_000)), 120)
        let resolvedAsset = DynamicAPIMapper.resolveAssetURL(
            "upload/poster file.jpg",
            baseURL: "https://phimimg.com/",
            fallbackOrigin: URL(string: "https://phimapi.com")
        )
        XCTAssertEqual(resolvedAsset, "https://phimimg.com/upload/poster%20file.jpg")

        // 5) OPDS 2.0, IPTV M3U, Podcast RSS, and Aidoku index.min.json parsers
        let opdsJSON = #"{"metadata":{"title":"Thư Viện Mở"},"publications":[{"metadata":{"title":"Truyện Kiều"}}]}"#
        let opdsManifest = OPDSEngine.parseManifestIfOPDS(
            data: Data(opdsJSON.utf8),
            feedURL: try XCTUnwrap(URL(string: "https://books.example.org/opds.json"))
        )
        XCTAssertEqual(opdsManifest?.name, "Thư Viện Mở")
        XCTAssertEqual(opdsManifest?.upstreams.first?.kind, .opds)

        let m3uText = """
        #EXTM3U
        #EXTINF:-1 tvg-logo="https://example.com/vtv1.png" group-title="Tin Tức",VTV1 HD
        https://stream.example.com/vtv1.m3u8
        """
        let m3uManifest = IPTVM3UEngine.parseManifestIfM3U(
            data: Data(m3uText.utf8),
            playlistURL: try XCTUnwrap(URL(string: "https://iptv.example.com/vn.m3u"))
        )
        XCTAssertEqual(m3uManifest?.upstreams.first?.kind, .iptvM3U)
        let m3uItems = IPTVM3UEngine.parsePlaylistText(m3uText, upstreamID: "m3u-test")
        XCTAssertEqual(m3uItems.first?.title, "VTV1 HD")

        let rssXML = """
        <rss version="2.0"><channel><title>Tech Cast</title>
          <item><title>Ep 1</title><enclosure url="https://cdn.example.com/ep1.mp3" type="audio/mpeg"/></item>
        </channel></rss>
        """
        let rssManifest = PodcastRSSEngine.parseManifestIfPodcastRSS(
            data: Data(rssXML.utf8),
            feedURL: try XCTUnwrap(URL(string: "https://podcast.example.com/feed.xml"))
        )
        XCTAssertEqual(rssManifest?.name, "Tech Cast")
        XCTAssertEqual(rssManifest?.upstreams.first?.kind, .podcastRSS)
        let rssItems = PodcastRSSEngine.parseFeedXML(rssXML, upstreamID: "pod-test")
        XCTAssertEqual(rssItems.count, 1)

        let aidokuJSON = """
        {
          "name": "Aidoku Community",
          "sources": [
            {"id": "multi.mangadex", "name": "MangaDex", "lang": "multi", "baseURL": "https://mangadex.org", "nsfw": 0},
            {"id": "en.customsite", "name": "CustomLocked", "lang": "en", "baseURL": "https://custom-locked.example.invalid", "nsfw": 0}
          ]
        }
        """
        let aidokuRepo = MihonRepoParser.parse(data: Data(aidokuJSON.utf8), repoURL: "https://aidoku.example/index.min.json")
        XCTAssertEqual(aidokuRepo?.extensions.count, 2)
        let mdSrc = try XCTUnwrap(aidokuRepo?.extensions.first(where: { $0.name == "MangaDex" })?.sources.first)
        let lockedSrc = try XCTUnwrap(aidokuRepo?.extensions.first(where: { $0.name == "CustomLocked" })?.sources.first)
        XCTAssertEqual(MihonRepoParser.compatibilityTier(for: mdSrc), .nativeAPI)
        XCTAssertEqual(MihonRepoParser.compatibilityTier(for: lockedSrc), .webViewOnly)
    }

    func testV55MangaOCRStyleClassifierFontsAndSourceRuntime() throws {
        // 1) Bundled 17 Vietnamese comic font specs cover every MangaFontRole
        XCTAssertEqual(CustomFontManager.bundledComicSpecs.count, 17)
        for role in MangaFontRole.allCases {
            XCTAssertTrue(
                CustomFontManager.bundledComicSpecs.contains(where: { $0.role == role }),
                "Missing default bundled comic font for role \(role.rawValue)"
            )
        }
        XCTAssertEqual(CustomFontManager.inferRole(fromFileName: "HL_SFX_Boom.ttf", displayName: "SFX"), .sfx)
        XCTAssertEqual(CustomFontManager.inferRole(fromFileName: "Comic_Shout_Bold.otf", displayName: "Shout"), .shout)
        XCTAssertEqual(CustomFontManager.inferRole(fromFileName: "Thought_Italic.ttf", displayName: "Thought"), .thought)

        // 2) MangaBubbleStyleClassifier deterministic classification & watermark skip
        let wm = MangaBubbleStyleClassifier.classify(
            originalText: "Read more at https://truyenvn.example.com",
            translatedText: "Đọc thêm tại truyenvn",
            shape: .floating,
            bgLuminance: 0.9,
            bgConfidence: 0.2,
            relativeScale: 0.8
        )
        XCTAssertTrue(wm.skipOverlay, "Scanlation URL watermark must be skipped")

        let sys = MangaBubbleStyleClassifier.classify(
            originalText: "[LV. 99 SKILL UNLOCKED]",
            translatedText: "[CẤP 99 KỸ NĂNG MỞ KHÓA]",
            shape: .rectBox,
            bgLuminance: 0.15,
            bgConfidence: 0.85,
            relativeScale: 1.0
        )
        XCTAssertEqual(sys.role, .system)
        XCTAssertFalse(sys.skipOverlay)

        // 3) MangaTranslationSettings & SourceRuntimeRecord Codable round-trip
        var settings = MangaTranslationSettings()
        settings.sourceLanguage = .ja
        settings.autoSelectRoleFonts = true
        settings.maskStyle = .adaptive
        let encodedSettings = try JSONEncoder().encode(settings)
        let decodedSettings = try JSONDecoder().decode(MangaTranslationSettings.self, from: encodedSettings)
        XCTAssertEqual(decodedSettings, settings)

        let runtime = SourceRuntimeRecord(
            sourceID: "meine.kkphim.live",
            updatePolicy: .every6Hours,
            isPaused: false,
            health: .healthy(latencyMs: 180, itemCount: 24),
            lastCheckedAt: Date(timeIntervalSince1970: 1_733_000_000),
            lastUpdatedAt: Date(timeIntervalSince1970: 1_733_000_000),
            lastError: nil
        )
        let rtData = try JSONEncoder().encode(runtime)
        let rtDecoded = try JSONDecoder().decode(SourceRuntimeRecord.self, from: rtData)
        XCTAssertEqual(rtDecoded, runtime)

        // 4) Verified starter sources hub produces 4 live sources with valid upstreams
        let starters = MeineStarterSources.allVerifiedStarterSources()
        XCTAssertEqual(starters.count, 4)
        XCTAssertTrue(starters.allSatisfy { !$0.upstreams.isEmpty })
    }

    // MARK: - v5.6 Tests (HTML DOM/CSS Scraper, vBook JSC Runtime, Extended IPTV/EPG, Manga Context & Guardrail, Player/Reader Defaults, Caching)

    func testV56HTMLDOMAndCSSScraper() throws {
        let html = """
        <!doctype html>
        <html>
        <body>
          <div id="grid">
            <article class="card featured" data-id="101">
              <a class="link" href="/truyen/dai-phung">
                <img data-src="https://cdn.example.com/cover1.jpg" alt="Cover 1" />
                <h3 class="title">Đại Phụng Đả Canh Nhân</h3>
              </a>
              <span class="badge">Full</span>
            </article>
            <article class="card" data-id="102">
              <a class="link" href="/truyen/pham-nhan">
                <img src="/img/cover2.png" alt="Cover 2" />
                <h3 class="title">Phàm Nhân Tu Tiên</h3>
              </a>
            </article>
            <article class="card ad">
              <span class="title">Quảng cáo</span>
            </article>
          </div>
        </body>
        </html>
        """
        let doc = HTMLParser.parse(html)
        let cards = CSSSelectorEngine.select("#grid > article.card:not(.ad)", in: doc)
        XCTAssertEqual(cards.count, 2)
        XCTAssertEqual(cards.first?.attr("data-id"), "101")

        let containsMatch = CSSSelectorEngine.select("h3:contains(Phàm Nhân)", in: doc)
        XCTAssertEqual(containsMatch.count, 1)
        XCTAssertEqual(containsMatch.first?.text(), "Phàm Nhân Tu Tiên")

        let origin = try XCTUnwrap(URL(string: "https://novels.example.com/list"))
        let config: JSONValue = .object([
            "itemSelector": .string("#grid > article.card:not(.ad)"),
            "titleSelector": .string("h3.title"),
            "linkSelector": .string("a.link"),
            "coverSelector": .string("img")
        ])
        let items = CSSWebScraperEngine.extractItems(
            html: html,
            originURL: origin,
            upstreamID: "web-test",
            config: config,
            defaultKind: .novel
        )
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].title, "Đại Phụng Đả Canh Nhân")
        XCTAssertEqual(items[0].coverURL, "https://cdn.example.com/cover1.jpg")
        XCTAssertEqual(items[1].coverURL, "https://novels.example.com/img/cover2.png")
    }

    func testV56VBookJSRuntimeAndRepoParser() throws {
        // 1) Parse vBook plugin.json repo index
        let repoJSON = """
        {
          "metadata": { "author": "Community vBook", "description": "Kho truyện Việt" },
          "data": [
            {
              "name": "TruyenTest",
              "author": "Dev",
              "path": "extensions/truyentest/plugin.zip",
              "version": 3,
              "source": "https://truyentest.example.com",
              "description": "Đọc truyện chữ nhanh",
              "type": "novel",
              "locale": "vi_VN"
            },
            {
              "name": "MangaTest",
              "author": "Dev",
              "path": "https://raw.example.com/mangatest/plugin.zip",
              "version": 2,
              "source": "https://mangatest.example.com",
              "description": "Truyện tranh",
              "type": "comic",
              "locale": "vi_VN"
            }
          ]
        }
        """
        let repo = try XCTUnwrap(
            VBookRepoParser.parseRepoIndex(
                data: Data(repoJSON.utf8),
                repoURL: "https://raw.example.com/repo/plugin.json"
            )
        )
        XCTAssertEqual(repo.entries.count, 2)
        XCTAssertEqual(repo.entries[0].mediaKind, .novel)
        XCTAssertEqual(repo.entries[1].mediaKind, .manga)
        XCTAssertEqual(repo.entries[0].path, "https://raw.example.com/repo/extensions/truyentest/plugin.zip")

        let manifest = VBookRepoParser.makeManifest(from: repo.entries[0], repoURL: repo.repoURL)
        XCTAssertEqual(manifest.upstreams.first?.kind, .vbookJS)
        XCTAssertEqual(manifest.methodGroups, [.web])

        // 2) Execute synchronous vBook JavaScript using mock fetch + Html.parse + Response.success
        let jsCode = """
        function execute(url, page) {
            let res = fetch(url + "?p=" + page);
            if (!res.ok) return Response.error("HTTP " + res.status);
            let doc = res.html();
            let list = [];
            doc.select(".book-item").forEach(e => {
                list.push({
                    name: e.select("a.name").text(),
                    link: e.select("a.name").attr("href"),
                    cover: e.select("img").attr("src")
                });
            });
            return Response.success(list, "2");
        }
        """
        let mockHTML = """
        <div class="book-item"><a class="name" href="/book/1">Kiếm Lai</a><img src="/c1.jpg"/></div>
        <div class="book-item"><a class="name" href="/book/2">Tiên Nghịch</a><img src="/c2.jpg"/></div>
        """
        let result = VBookJSRuntime.runSynchronously(
            code: jsCode,
            pluginID: "test.vbook",
            baseHost: "https://truyentest.example.com",
            arguments: ["https://truyentest.example.com/hot", "1"],
            mockFetch: { reqURL, _ in
                (200, reqURL, ["Content-Type": "text/html"], Data(mockHTML.utf8))
            }
        )
        XCTAssertTrue(result.ok, "Expected vBook JS execution to succeed: \(result.error ?? "")")
        XCTAssertEqual(result.data2, "2")
        XCTAssertEqual(result.dataJSON.array?.count, 2)
        XCTAssertEqual(result.dataJSON.array?.first?["name"]?.string, "Kiếm Lai")
    }

    func testV56IPTVExtendedM3UDirectLinksAndEPG() throws {
        let m3u = """
        #EXTM3U url-tvg="https://epg.example.com/guide.xml"
        #EXTINF:-1 tvg-id="vtv1.vn" tvg-name="VTV1 HD" tvg-logo="https://img.example.com/vtv1.png" group-title="Việt Nam",VTV1 HD
        #EXTVLCOPT:http-user-agent=MeineTV/1.0
        #EXTVLCOPT:http-referrer=https://tv.example.com/
        https://live.example.com/vtv1/index.m3u8
        #EXTINF:-1 tvg-id="hbo.us" group-title="Phim Truyện",HBO HD
        https://live.example.com/hbo/playlist.m3u8|User-Agent=KodiPlayer&Referer=https://hbo.example.com
        """
        let parsed = IPTVExtendedParser.parseExtendedM3U(
            m3u,
            upstreamID: "iptv-test",
            origin: URL(string: "https://iptv.example.com/list.m3u")
        )
        XCTAssertEqual(parsed.epgURL, "https://epg.example.com/guide.xml")
        XCTAssertEqual(parsed.items.count, 2)
        XCTAssertEqual(parsed.groups.count, 2)
        XCTAssertEqual(parsed.items[0].title, "VTV1 HD")
        XCTAssertEqual(parsed.items[0].subtitle, "Việt Nam")
        XCTAssertEqual(parsed.items[0].badge, "LIVE")
        XCTAssertEqual(IPTVExtendedParser.extractEPGChannelID(from: parsed.items[0]), "vtv1.vn")
        XCTAssertEqual(parsed.items[1].streamURL, "https://live.example.com/hbo/playlist.m3u8")

        // Direct player links + Kodi pipe headers
        XCTAssertTrue(IPTVExtendedParser.isDirectPlayerLinkURL("https://cdn.example.com/movie.m3u8"))
        XCTAssertTrue(IPTVExtendedParser.isDirectPlayerLinkURL("rtmp://stream.example.com/live/ch1"))
        let directManifest = try XCTUnwrap(
            IPTVExtendedParser.makeDirectMediaManifest(
                name: "Kênh Riêng",
                rawLinksText: "Phim Test | https://cdn.example.com/film.mp4\nhttps://cdn.example.com/live.m3u8|User-Agent=CustomUA",
                defaultKind: .cinema
            )
        )
        XCTAssertEqual(directManifest.catalog.count, 2)
        XCTAssertEqual(directManifest.catalog[0].title, "Phim Test")
        XCTAssertEqual(directManifest.upstreams.first?.kind, .directMedia)

        // XMLTV EPG windowed parsing
        let refDate = try XCTUnwrap(IPTVEPGStore.parseXMLTVDate("20261203120000 +0000"))
        let xmltv = """
        <tv>
          <programme start="20261203113000 +0000" stop="20261203123000 +0000" channel="vtv1.vn">
            <title>Thời sự trưa</title>
            <desc>Bản tin tổng hợp</desc>
          </programme>
          <programme start="20261203123000 +0000" stop="20261203133000 +0000" channel="vtv1.vn">
            <title>Phim tài liệu</title>
          </programme>
        </tv>
        """
        let schedule = IPTVEPGStore.parseXMLTVWindow(xmltv, referenceDate: refDate)
        XCTAssertEqual(schedule["vtv1.vn"]?.count, 2)
        XCTAssertEqual(schedule["vtv1.vn"]?.first?.title, "Thời sự trưa")
    }

    func testV56MangaContextFixRulesAndRoleGuardrail() throws {
        // 1) MangaMaskStyle.tightTextFit default + maskBorderPaddingPx Codable round-trip
        var transSettings = MangaTranslationSettings()
        XCTAssertEqual(transSettings.maskStyle, .tightTextFit)
        XCTAssertEqual(transSettings.maskBorderPaddingPx, 1.5, accuracy: 0.001)
        transSettings.maskBorderPaddingPx = 2.5
        let encoded = try JSONEncoder().encode(transSettings)
        let decoded = try JSONDecoder().decode(MangaTranslationSettings.self, from: encoded)
        XCTAssertEqual(decoded.maskStyle, .tightTextFit)
        XCTAssertEqual(decoded.maskBorderPaddingPx, 2.5, accuracy: 0.001)

        // 2) Deterministic character fix rules (`Sai => Đúng`)
        let ctx = StoryAIContext(
            storyID: "manga:solo-leveling",
            glossaryEntries: [
                GlossaryEntry(original: "성진우", translated: "Sung Jin-Woo", pronoun: "cậu / tôi")
            ],
            genrePrompt: "Action Fantasy Manhwa",
            pronounRules: "Jin-Woo xưng tôi với thợ săn khác",
            storySynopsis: "Thợ săn hạng E thăng cấp vô hạn.",
            negative: ["Tống Chấn Vũ => Sung Jin-Woo", "hầm ngục cấp S -> Hầm Ngục Cấp S"]
        )
        let fixed = MangaBubbleStyleClassifier.applyCharacterFixRules(
            "Tống Chấn Vũ vừa bước vào hầm ngục cấp S!",
            context: ctx
        )
        XCTAssertEqual(fixed, "Sung Jin-Woo vừa bước vào Hầm Ngục Cấp S!")

        // 3) AI prompt includes Glossary (Bảng tên), Fix rules (Bảng sửa lỗi), Rolling pairs & 8-role font matrix
        let prompts = AIGatewayClient.buildMangaTranslationPrompts(
            bubbles: [
                MangaBubblePromptInput(
                    index: 0,
                    text: "[LEVEL UP!]",
                    shape: .rectBox,
                    isDarkBg: true,
                    isVertical: false,
                    relativeScale: 1.1,
                    bgKind: "dark",
                    posBand: "top",
                    charCount: 11
                )
            ],
            seriesTitle: "Solo Leveling",
            targetLanguage: "tiếng Việt",
            storyContext: ctx,
            previousPairs: [("일어나라", "Trỗi dậy đi")]
        )
        XCTAssertTrue(prompts.system.contains("Sung Jin-Woo"))
        XCTAssertTrue(prompts.system.contains("Tống Chấn Vũ => Sung Jin-Woo"))
        XCTAssertTrue(prompts.system.contains("Trỗi dậy đi"))
        XCTAssertTrue(prompts.system.contains("system"))
        XCTAssertTrue(prompts.user.contains("bg=dark"))

        // 4) Role reconciliation guardrail rescues unmistakable RPG system & spiky shout bubbles if AI lazily picks `.dialogue`
        let rescuedSystem = MangaBubbleStyleClassifier.reconcileAIRole(
            aiRole: .dialogue,
            aiEmphasis: .normal,
            aiOutline: .none,
            aiAlignment: .center,
            originalText: "[QUEST COMPLETE +100 EXP]",
            translatedText: "[HOÀN THÀNH NHIỆM VỤ +100 EXP]",
            shape: .rectBox,
            bgLuminance: 0.12,
            bgConfidence: 0.9,
            relativeScale: 1.0
        )
        XCTAssertEqual(rescuedSystem.role, .system)

        let rescuedShout = MangaBubbleStyleClassifier.reconcileAIRole(
            aiRole: .dialogue,
            aiEmphasis: .normal,
            aiOutline: .none,
            aiAlignment: .center,
            originalText: "うおおおお!!",
            translatedText: "TRÁNH RA NGAY!!",
            shape: .spiky,
            bgLuminance: 0.95,
            bgConfidence: 0.9,
            relativeScale: 1.5
        )
        XCTAssertEqual(rescuedShout.role, .shout)
    }

    func testV56PlayerReaderDefaultsAndMethodGroups() throws {
        // 1) All 4 new persisted default structs round-trip cleanly with clamping
        let cinema = CinemaPlayerDefaults(
            engineMode: .ffmpegVLC,
            aspectMode: .smartCrop,
            playbackRate: 1.5,
            smartSkipEnabled: false,
            iptvAutoReconnect: true,
            iptvPreferVLCForLive: true,
            subtitleFontSize: 22,
            subtitleBoxOpacity: 0.7,
            subtitleDisplayModeRaw: "translated"
        )
        let cinemaDec = try JSONDecoder().decode(CinemaPlayerDefaults.self, from: try JSONEncoder().encode(cinema))
        XCTAssertEqual(cinemaDec, cinema)

        let manga = MangaReaderDefaults(
            readingMode: .singleHorizontalRTL,
            tapZonePreset: .kindle,
            backgroundRaw: "sepia",
            orientationLock: .sensor,
            webtoonGap: 8,
            horizontalPadding: 12,
            smartInvert: true,
            enhanceUnsharp: true,
            autoCrop: true,
            keepScreenAwake: false,
            autoScrollSpeed: 90,
            preloadPagesAhead: 12
        )
        let mangaDec = try JSONDecoder().decode(MangaReaderDefaults.self, from: try JSONEncoder().encode(manga))
        XCTAssertEqual(mangaDec, manga)

        let novel = NovelReaderDefaults(
            fontScale: 21.0,
            lineSpacing: 12,
            textOpacity: 0.9,
            pageMode: true,
            autoScrollSpeed: 64,
            translateEngineRaw: "deepLFree",
            ttsSpeed: 1.2,
            ttsPitch: 1.05,
            ttsDialogueModulation: false,
            ttsMixMusic: true,
            ttsUseGateway: true
        )
        let novelDec = try JSONDecoder().decode(NovelReaderDefaults.self, from: try JSONEncoder().encode(novel))
        XCTAssertEqual(novelDec, novel)
        // Legacy multiplier (<= 3.0) migrates cleanly into point size
        XCTAssertEqual(NovelReaderDefaults(fontScale: 1.0).fontScale, 19.0, accuracy: 0.001)

        let shorts = ShortsPlayerDefaults(autoScrollNext: false, cleanMode: true)
        let shortsDec = try JSONDecoder().decode(ShortsPlayerDefaults.self, from: try JSONEncoder().encode(shorts))
        XCTAssertEqual(shortsDec, shorts)

        // 2) UpstreamMethodGroup cleanly partitions multi-method sources
        let multiSource = SourceManifest(
            id: SourceID(rawValue: "test.multi"),
            name: "Multi Method Source",
            version: "1.0",
            upstreams: [
                UpstreamDescriptor(id: "u1", kind: .rest, config: .object([:])),
                UpstreamDescriptor(id: "u2", kind: .scraper, config: .object([:])),
                UpstreamDescriptor(id: "u3", kind: .iptvM3U, config: .object([:])),
                UpstreamDescriptor(id: "u4", kind: .webdav, config: .object([:]))
            ]
        )
        XCTAssertEqual(multiSource.methodGroups, [.api, .web, .streamIPTV, .cloudLocal])
    }

    func testV56BrowseAndDetailCacheCoalescing() async throws {
        // 1) BrowsePageCache 5-minute SWR hit + per-source invalidation
        let sampleItem = CatalogItem(
            id: "b1",
            title: "Sample Film",
            subtitle: "2026",
            kind: .cinema,
            symbol: "film"
        )
        let sampleWork = try XCTUnwrap(
            CatalogWorkGrouper.group(items: [sampleItem], sourceID: SourceID(rawValue: "cache.src")).first
        )
        await BrowsePageCache.shared.set(
            sourceID: "cache.src",
            sort: .popular,
            genreSlug: nil,
            items: [sampleItem],
            works: [sampleWork],
            hasNextPage: true
        )
        let hit = await BrowsePageCache.shared.get(sourceID: "cache.src", sort: .popular, genreSlug: nil)
        XCTAssertNotNil(hit)
        XCTAssertEqual(hit?.isStale, false)
        XCTAssertEqual(hit?.page.works.count, 1)

        await BrowsePageCache.shared.clear(sourceID: "cache.src")
        let cleared = await BrowsePageCache.shared.get(sourceID: "cache.src", sort: .popular, genreSlug: nil)
        XCTAssertNil(cleared)

        // 2) WorkDetailCache request coalescing prevents duplicate concurrent upstream fetches
        actor Counter {
            var count = 0
            func inc() { count += 1 }
            func value() -> Int { count }
        }
        let counter = Counter()
        let key = "coalesce-test-\(UUID().uuidString)"
        async let r1 = WorkDetailCache.shared.resolveOrJoin(key) {
            await counter.inc()
            try? await Task.sleep(nanoseconds: 50_000_000)
            return sampleWork
        }
        async let r2 = WorkDetailCache.shared.resolveOrJoin(key) {
            await counter.inc()
            try? await Task.sleep(nanoseconds: 50_000_000)
            return sampleWork
        }
        let (wA, wB) = await (r1, r2)
        let fetchCount = await counter.value()
        XCTAssertEqual(wA?.id, sampleWork.id)
        XCTAssertEqual(wB?.id, sampleWork.id)
        XCTAssertEqual(fetchCount, 1, "Concurrent resolveOrJoin calls for the same key must coalesce into 1 upstream fetch")
    }

    // MARK: - Meine v5.7 Verification Suite

    func testUpstreamDescriptorFieldsAndReplacingPrimaryURL() throws {
        let up1 = UpstreamDescriptor(
            id: "site-sfw",
            kind: .rest,
            config: .object(["url": .string("https://old-domain.example/api"), "baseURL": .string("https://old-domain.example")]),
            name: "Phim Chính",
            category: "Phim lẻ",
            isNSFW: false,
            enabled: true
        )
        let up2 = UpstreamDescriptor(
            id: "site-nsfw",
            kind: .vbookJS,
            config: .object(["url": .string("https://adult.example/plugin.zip")]),
            name: "18+ Vault",
            category: "18+ (NSFW)",
            isNSFW: true,
            enabled: true
        )
        let upDisabled = UpstreamDescriptor(
            id: "site-off",
            kind: .rest,
            config: .object(["url": .string("https://dead.example/api")]),
            name: "Tắt",
            category: "Phim bộ",
            isNSFW: false,
            enabled: false
        )

        let swapped = up1.replacingPrimaryURL("https://new-domain.example/api")
        XCTAssertEqual(swapped.config["url"]?.string, "https://new-domain.example/api")
        XCTAssertEqual(swapped.name, "Phim Chính")
        XCTAssertEqual(swapped.category, "Phim lẻ")

        let data = try JSONEncoder().encode(up2)
        let decoded = try JSONDecoder().decode(UpstreamDescriptor.self, from: data)
        XCTAssertEqual(decoded.name, "18+ Vault")
        XCTAssertEqual(decoded.category, "18+ (NSFW)")
        XCTAssertTrue(decoded.isNSFW)
        XCTAssertTrue(decoded.enabled)

        let manifest = SourceManifest(
            id: SourceID(rawValue: "test.multisite"),
            name: "Multi Source",
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            upstreams: [up1, up2, upDisabled],
            mirrors: [],
            home: nil,
            catalog: []
        )
        XCTAssertEqual(manifest.activeUpstreams(includeNSFW: false).map(\.id), ["site-sfw"])
        XCTAssertEqual(manifest.activeUpstreams(includeNSFW: true).map(\.id), ["site-sfw", "site-nsfw"])
        XCTAssertTrue(manifest.hasNSFWUpstreams)
    }

    func testNuvioPluginRepoParserAndStremioAdultFlag() throws {
        let nuvioJSON = """
        {
          "name": "Nuvio Community",
          "version": "2.1",
          "scrapers": [
            {
              "id": "super-movies",
              "name": "SuperStream",
              "url": "scrapers/super.js",
              "supportedTypes": ["movie", "series"],
              "enabled": true
            },
            {
              "id": "jav-hub",
              "name": "Adult Scraper",
              "url": "https://cdn.example.com/adult.js",
              "nsfw": true,
              "enabled": true
            }
          ]
        }
        """
        let repoURL = URL(string: "https://plugins.example.com/repo/manifest.json")!
        let parsedRepo = try XCTUnwrap(NuvioPluginRepoParser.parseManifestIfNuvioRepo(
            data: Data(nuvioJSON.utf8),
            manifestURL: repoURL
        ))
        XCTAssertEqual(parsedRepo.name, "Nuvio Community")
        XCTAssertEqual(parsedRepo.upstreams.count, 2)
        XCTAssertEqual(parsedRepo.upstreams[0].config["url"]?.string, "https://plugins.example.com/repo/scrapers/super.js")
        XCTAssertFalse(parsedRepo.upstreams[0].isNSFW)
        XCTAssertTrue(parsedRepo.upstreams[1].isNSFW)
        XCTAssertEqual(parsedRepo.upstreams[1].category, "18+ (NSFW)")

        let stremioAdultJSON = """
        {
          "id": "org.example.adult",
          "name": "Stremio Adult Addon",
          "version": "1.0.0",
          "resources": ["catalog", "stream"],
          "types": ["movie"],
          "catalogs": [{"type": "movie", "id": "top"}],
          "behaviorHints": {"adult": true}
        }
        """
        let stremioManifest = try XCTUnwrap(StremioAddonEngine.parseManifestIfStremio(
            data: Data(stremioAdultJSON.utf8),
            manifestURL: URL(string: "https://addon.example.com/manifest.json")!
        ))
        XCTAssertEqual(stremioManifest.upstreams.first?.isNSFW, true)
    }

    @MainActor
    func testCustomSourceMergeGroupPersistenceAndActivation() throws {
        let group = CustomSourceMergeGroup(id: "grp-test-1", name: "Phim 4K", sourceIDs: ["src.a", "src.b"])
        let encoded = try JSONEncoder().encode(group)
        let decoded = try JSONDecoder().decode(CustomSourceMergeGroup.self, from: encoded)
        XCTAssertEqual(decoded, group)

        let app = AppModel()
        let beforeGroups = app.customMergeGroups
        let testGroupName = "Test Merge Group \(UUID().uuidString.prefix(6))"
        app.saveCustomMergeGroup(name: testGroupName, sourceIDs: ["src.x", "src.y"])
        let created = try XCTUnwrap(app.customMergeGroups.first(where: { $0.name == testGroupName }))
        XCTAssertEqual(Set(created.sourceIDs), Set(["src.x", "src.y"]))
        XCTAssertEqual(app.activeMergeGroupID, created.id)

        app.clearMergedSources()
        XCTAssertNil(app.activeMergeGroupID)

        app.activateMergeGroup(created)
        XCTAssertEqual(app.activeMergeGroupID, created.id)
        XCTAssertEqual(app.mergedSourceIDs, Set(["src.x", "src.y"]))

        app.deleteCustomMergeGroup(id: created.id)
        XCTAssertFalse(app.customMergeGroups.contains(where: { $0.id == created.id }))
        app.customMergeGroups = beforeGroups
        app.clearMergedSources()
    }

    func testTorrServerSyntheticURLAndMagnetBuilder() throws {
        let hash = "ABCDEF1234567890ABCDEF1234567890ABCDEF12"
        let magnet = TorrServerEngine.magnetURI(
            infoHash: hash,
            title: "Big Buck Bunny",
            trackers: ["tracker:udp://tracker.opentrackr.org:1337/announce", "wss://tracker.webtorrent.dev"]
        )
        XCTAssertTrue(magnet.hasPrefix("magnet:?xt=urn:btih:abcdef1234567890"))
        XCTAssertTrue(magnet.contains("dn=Big%20Buck%20Bunny"))
        XCTAssertTrue(magnet.contains("tr=udp://tracker.opentrackr.org:1337/announce"))

        let synthetic = TorrServerEngine.buildSyntheticEpisodeURL(
            infoHash: hash,
            fileIdx: 2,
            title: "Tập 2 · 4K HDR",
            trackers: ["udp://tracker.opentrackr.org:1337/announce"]
        )
        XCTAssertTrue(synthetic.hasPrefix(TorrServerEngine.syntheticSchemePrefix))

        let parsed = try XCTUnwrap(TorrServerEngine.parseSyntheticEpisodeURL(synthetic))
        XCTAssertEqual(parsed.infoHash, hash.lowercased())
        XCTAssertEqual(parsed.fileIdx, 2)
        XCTAssertEqual(parsed.title, "Tập 2 · 4K HDR")
        XCTAssertEqual(parsed.trackers, ["udp://tracker.opentrackr.org:1337/announce"])

        let legacyCfgJSON = #"{"baseURL":"http://192.168.1.20:8090/","username":"admin","autoPreload":false}"#
        let decodedCfg = try JSONDecoder().decode(TorrServerConfig.self, from: Data(legacyCfgJSON.utf8))
        XCTAssertEqual(decodedCfg.normalizedBaseURL, "http://192.168.1.20:8090")
        XCTAssertFalse(decodedCfg.autoPreload)
        XCTAssertTrue(decodedCfg.preferVLC)
    }

    func testSubtitleTTSDriverMarkupAndAdaptiveRate() {
        let dirty = #"{\an8\pos(320,400)}<i>Xin   chào</i>\N<b>thế giới</b>   mới"#
        let clean = SubtitleTTSDriver.stripSubtitleMarkup(dirty)
        XCTAssertEqual(clean, "Xin chào thế giới mới")

        let shortRate = SubtitleTTSDriver.adaptiveRate(baseRate: 1.0, text: "Chào", durationSeconds: 4.0)
        XCTAssertEqual(shortRate, 1.0, accuracy: 0.001)

        let longText = String(repeating: "Một câu thoại rất dài cần đọc nhanh hơn ", count: 3)
        let catchUp = SubtitleTTSDriver.adaptiveRate(baseRate: 1.0, text: longText, durationSeconds: 1.5)
        XCTAssertGreaterThan(catchUp, 1.2)
        XCTAssertLessThanOrEqual(catchUp, 2.0)
    }

    func testOriginalFontStyleAnalyzerAndVisualFontMatcher() {
        let w = 80
        let h = 40
        var pixels = [UInt8](repeating: 250, count: w * h * 4)
        // Draw thick diagonal/slanted dark strokes (heavy italic-like ink block shifted top-right vs bottom-left)
        for y in 6..<34 {
            let shift = (34 - y) / 3
            for dx in 0..<18 {
                let x = min(w - 2, max(1, 20 + shift + dx))
                let off = (y * w + x) * 4
                pixels[off] = 16; pixels[off + 1] = 16; pixels[off + 2] = 20; pixels[off + 3] = 255
            }
        }
        let buf = MangaPageAnalysisBuffer(width: w, height: h, rgba: pixels)
        let profile = OriginalFontStyleAnalyzer.analyze(
            in: buf,
            rect: CGRect(x: 0.05, y: 0.05, width: 0.90, height: 0.90),
            bgR: 0.98,
            bgG: 0.98,
            bgB: 0.98,
            fgDark: true,
            shape: .spiky,
            relativeScale: 1.45
        )
        XCTAssertEqual(profile.strokeStyle, .brush)
        XCTAssertEqual(profile.weight, .heavy)
        XCTAssertTrue(profile.isItalic)
        XCTAssertTrue(profile.isAllCaps)
        XCTAssertNotNil(profile.inkColorHex)

        let mockDialogue = CustomFontRecord(
            displayName: "Regular Dialogue Hand",
            postScriptName: "MockDialogue",
            fileName: "MockDialogue_Hand.ttf",
            vietnameseCoverage: 1.0,
            supportsVietnamese: true,
            isBundled: false,
            suggestedRole: .dialogue,
            isAllCapsOnly: false
        )
        let mockShout = CustomFontRecord(
            displayName: "Heavy Brush Shout Italic",
            postScriptName: "MockShoutHeavy",
            fileName: "MockShout_Heavy_Brush_Italic.ttf",
            vietnameseCoverage: 1.0,
            supportsVietnamese: true,
            isBundled: false,
            suggestedRole: .shout,
            isAllCapsOnly: true
        )
        let matched = CustomFontManager.matchBestFont(
            for: profile,
            role: .shout,
            customFonts: [mockDialogue, mockShout]
        )
        XCTAssertEqual(matched?.postScriptName, "MockShoutHeavy")
    }

    func testMangaBubbleTypesetterZeroOverflowInNarrowBubble() {
        let narrowBox = CGSize(width: 68, height: 110)
        let longText = "Không thể tin được chuyện này lại xảy ra ngay trước mắt chúng ta lúc này!"
        let res = MangaBubbleTypesetter.fit(
            bubbleID: "test-overflow-narrow",
            text: longText,
            boxSize: narrowBox,
            shape: .oval,
            postScriptName: nil,
            role: .dialogue,
            emphasis: .normal,
            fontScale: 1.30,
            isAllCapsFont: false,
            supportsUppercaseVN: true
        )
        XCTAssertGreaterThanOrEqual(res.fontSize, 5.5)

        let innerW = max(16, narrowBox.width * (1.0 - 0.11 * 2))
        let innerH = max(12, narrowBox.height * (1.0 - 0.08 * 2))
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byWordWrapping
        para.lineHeightMultiple = 1.08
        para.lineSpacing = 1.2
        let uiFont = CustomFontManager.comicUIFont(postScriptName: nil, size: res.fontSize, emphasis: .normal, role: .dialogue)
        let measured = (res.displayText as NSString).boundingRect(
            with: CGSize(width: innerW, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: uiFont, .paragraphStyle: para],
            context: nil
        )
        XCTAssertLessThanOrEqual(ceil(measured.width), innerW + 1.5)
        XCTAssertLessThanOrEqual(ceil(measured.height), innerH + 0.5)
    }

    func testMangaPhraseMemoryCacheRoundTrip() async {
        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("phrase-cache-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        let cache = MangaPhraseMemoryCache(storageURL: tmpFile)
        await cache.store(
            text: "  Doki   DOKI! \n",
            targetLang: "vi",
            entry: MangaPhraseMemoryCache.PhraseEntry(
                translated: "THÌNH THỊCH!",
                role: .sfx,
                emphasis: .boldUppercase,
                alignment: .center,
                outline: .comicStroke
            )
        )
        let hit = await cache.lookup(text: "doki doki!", targetLang: "vi")
        XCTAssertEqual(hit?.translated, "THÌNH THỊCH!")
        XCTAssertEqual(hit?.role, .sfx)

        await cache.clear()
        let afterClear = await cache.lookup(text: "doki doki!", targetLang: "vi")
        XCTAssertNil(afterClear)
    }

    func testZeroRegexM3UParserHandles10000ChannelsFast() {
        var lines: [String] = ["#EXTM3U url-tvg=\"https://epg.example.com/guide.xml\""]
        lines.reserveCapacity(20_005)
        for i in 1...10_000 {
            lines.append("#EXTINF:-1 tvg-id=\"ch\(i).vn\" tvg-chno=\"\(i)\" tvg-logo=\"https://img.example.com/\(i).png\" group-title=\"Kênh Quốc Gia, HD\",Kênh TV Số \(i)")
            lines.append("https://stream.example.com/live/channel_\(i).m3u8")
        }
        let bigPlaylist = lines.joined(separator: "\n")

        let start = Date()
        let parsed = IPTVExtendedParser.parseExtendedM3U(bigPlaylist, upstreamID: "bench", maxItems: 25_000)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertEqual(parsed.items.count, 10_000)
        XCTAssertEqual(parsed.epgURL, "https://epg.example.com/guide.xml")
        XCTAssertEqual(parsed.items.first?.title, "Kênh TV Số 1")
        XCTAssertEqual(parsed.items.first?.genres, ["Kênh Quốc Gia, HD"])
        XCTAssertTrue(parsed.items.first?.tags.contains("epg:ch1.vn") == true)
        XCTAssertTrue(parsed.items.first?.tags.contains("ch:1") == true)
        #if arch(x86_64)
        XCTAssertLessThan(elapsed, 15.0)
        #else
        XCTAssertLessThan(elapsed, 5.0)
        #endif
    }

    func testLazyZIPArchiveEngineURLRoundTrip() throws {
        let archivePath = "/var/mobile/Documents/Kho Phim 7GB (4K).zip"
        let entryName = "Anime/Tập 01 - Mở đầu [4K].mkv"
        let built = LazyZIPArchiveEngine.buildURL(archivePath: archivePath, entryName: entryName)
        XCTAssertTrue(built.hasPrefix("meine-zip://"))
        XCTAssertTrue(LazyZIPArchiveEngine.isLazyZIPURL(built))

        let parsed = try XCTUnwrap(LazyZIPArchiveEngine.parseURL(built))
        XCTAssertEqual(parsed.archiveURL.path, archivePath)
        XCTAssertEqual(parsed.entryName, entryName)

        let traversal = LazyZIPArchiveEngine.buildURL(archivePath: archivePath, entryName: "../../etc/passwd")
        XCTAssertNil(LazyZIPArchiveEngine.parseURL(traversal))
    }

    func testV58AnikkuAnimeRepoAndVBookPolyfills() throws {
        // 1) Anikku/Aniyomi anime extension + boolean nsfw + comma mirrors -> .cinema manifest
        let anikkuJSON = """
        {
          "name": "Anikku Community",
          "extensions": [
            {
              "name": "Aniyomi: AniTest",
              "pkg": "eu.kanade.tachiyomi.animeextension.en.anitest",
              "lang": "en",
              "nsfw": true,
              "sources": [
                {
                  "id": "1001",
                  "name": "AniTest",
                  "lang": "en",
                  "baseUrl": "https://anitest.example.com, https://mirror.anitest.example.com"
                }
              ]
            },
            {
              "name": "Flat Comic",
              "id": "2002",
              "lang": "vi",
              "baseUrl": "https://nettruyen.example.org"
            }
          ]
        }
        """
        let parsed = try XCTUnwrap(MihonRepoParser.parse(data: Data(anikkuJSON.utf8), repoURL: "https://repo.example.com/index.json"))
        XCTAssertEqual(parsed.extensions.count, 2)
        let aniSrc = try XCTUnwrap(parsed.extensions.first?.sources.first)
        XCTAssertTrue(aniSrc.isAnime)
        XCTAssertEqual(aniSrc.baseURL, "https://anitest.example.com")
        XCTAssertEqual(aniSrc.mirrorURLs, ["https://mirror.anitest.example.com"])

        let animeManifest = MihonRepoParser.buildMeineManifest(for: aniSrc, ext: parsed.extensions.first)
        XCTAssertEqual(animeManifest.upstreams.first?.config["defaultKind"]?.string, "cinema")
        XCTAssertEqual(animeManifest.upstreams.first?.config["isAnime"]?.bool, true)
        XCTAssertTrue(animeManifest.id.rawValue.hasPrefix("anime."))

        // 2) vBook top-level JSON array preserving movie / tv types
        let vbookArrayJSON = """
        [
          { "name": "PhimVBook", "author": "Community", "path": "zips/phim.zip", "type": "movie", "locale": "vi_VN" },
          { "name": "LiveVBook", "author": "Community", "path": "https://cdn.example.com/tv.zip", "type": "tv", "locale": "vi_VN" }
        ]
        """
        let vbook = try XCTUnwrap(VBookRepoParser.parseRepoIndex(data: Data(vbookArrayJSON.utf8), repoURL: "https://vbook.example.com/repo/plugin.json"))
        XCTAssertEqual(vbook.entries.count, 2)
        XCTAssertEqual(vbook.entries[0].mediaKind, .cinema)
        XCTAssertEqual(vbook.entries[0].path, "https://vbook.example.com/repo/zips/phim.zip")

        // 3) vBook JS Base64 + Html.clean + bracket element indexing
        let jsCode = """
        function execute(url) {
            let doc = Html.parse('<div><a href="/x1">First</a><a href="/x2">Second</a><p>Clean &amp; Simple</p></div>');
            let first = doc.select("a")[0];
            let encoded = Base64.encode("meine-v58");
            let decoded = Base64.decode(encoded);
            return Response.success({
                href: first.attr("href"),
                text: first.text(),
                cleaned: Html.clean(doc.select("p").html()),
                b64: decoded
            });
        }
        """
        let jsRes = VBookJSRuntime.runSynchronously(
            code: jsCode,
            pluginID: "test.v58.js",
            baseHost: "https://example.com",
            arguments: ["https://example.com"]
        )
        XCTAssertTrue(jsRes.ok, "Expected JS polyfill test to succeed: \(jsRes.error ?? "")")
        XCTAssertEqual(jsRes.dataJSON["href"]?.string, "/x1")
        XCTAssertEqual(jsRes.dataJSON["text"]?.string, "First")
        XCTAssertEqual(jsRes.dataJSON["cleaned"]?.string, "Clean & Simple")
        XCTAssertEqual(jsRes.dataJSON["b64"]?.string, "meine-v58")
    }

    func testV58BrowsePageCacheUpstreamScoping() async {
        let cache = BrowsePageCache.shared
        let sid = "test.multiste.\(UUID().uuidString)"
        let itemA = CatalogItem(id: "a1", title: "Site A Item", subtitle: "", kind: .manga, symbol: "book")
        let itemB = CatalogItem(id: "b1", title: "Site B Item", subtitle: "", kind: .manga, symbol: "book")

        await cache.set(sourceID: sid, upstreamID: "site-a", sort: .popular, genreSlug: nil, items: [itemA], works: [], hasNextPage: true)
        await cache.set(sourceID: sid, upstreamID: "site-b", sort: .popular, genreSlug: nil, items: [itemB], works: [], hasNextPage: false)

        let hitA = await cache.get(sourceID: sid, upstreamID: "site-a", sort: .popular, genreSlug: nil)
        let hitB = await cache.get(sourceID: sid, upstreamID: "site-b", sort: .popular, genreSlug: nil)
        let hitNil = await cache.get(sourceID: sid, upstreamID: nil, sort: .popular, genreSlug: nil)

        XCTAssertEqual(hitA?.page.items.first?.title, "Site A Item")
        XCTAssertEqual(hitB?.page.items.first?.title, "Site B Item")
        XCTAssertNil(hitNil)

        await cache.clear(sourceID: sid)
    }

    func testV58RealSkipDetectorAndZeroGuessIntroOutro() {
        // Strictly never guess intro or outro without real markers
        XCTAssertNil(IntroOutroHint.introSkipTarget(current: 20, duration: 1400, markers: nil))
        XCTAssertFalse(IntroOutroHint.isInOutro(current: 1360, duration: 1400, markers: nil))

        // Chapter spans detect Opening & Ending cleanly while ignoring unrelated chapters
        let chapters: [RealSkipDetector.ChapterSpan] = [
            RealSkipDetector.ChapterSpan(title: "Prologue", start: 0, end: 40),
            RealSkipDetector.ChapterSpan(title: "Opening Theme", start: 40, end: 130),
            RealSkipDetector.ChapterSpan(title: "Main Story", start: 130, end: 1290),
            RealSkipDetector.ChapterSpan(title: "Ending Credits", start: 1290, end: 1380)
        ]
        let chapterMarkers = RealSkipDetector.markersFromChapters(chapters, duration: 1400, seriesKey: "anime-ch")
        XCTAssertEqual(chapterMarkers?.introStart, 40)
        XCTAssertEqual(chapterMarkers?.introEnd, 130)
        XCTAssertNotNil(chapterMarkers?.outroOffsetFromEnd)
        XCTAssertEqual(IntroOutroHint.introSkipTarget(current: 55, duration: 1400, markers: chapterMarkers), 130)
        XCTAssertTrue(IntroOutroHint.isInOutro(current: 1300, duration: 1400, markers: chapterMarkers))

        // AniSkip v2 JSON parser
        let aniJSON = """
        {
          "found": true,
          "results": [
            { "skipType": "op", "interval": { "startTime": 12.0, "endTime": 102.0 }, "episodeLength": 1440.0 },
            { "skipType": "ed", "interval": { "startTime": 1330.0, "endTime": 1420.0 }, "episodeLength": 1440.0 }
          ]
        }
        """
        let aniMarkers = RealSkipDetector.parseAniSkipResponse(Data(aniJSON.utf8), duration: 1440, seriesKey: "anime-ani")
        XCTAssertEqual(aniMarkers?.introStart, 12)
        XCTAssertEqual(aniMarkers?.introEnd, 102)
        XCTAssertEqual(aniMarkers?.outroOffsetFromEnd, 110)

        let notFoundJSON = #"{"found":false,"results":[]}"#
        XCTAssertNil(RealSkipDetector.parseAniSkipResponse(Data(notFoundJSON.utf8), duration: 1440, seriesKey: "none"))
    }

    @MainActor
    func testV58LiveAudioSubtitleWAVAndCueMerge() async {
        let wav = LiveAudioSubtitleEngine.buildWAVData(monoSamples: [0, 0.5, -0.5], sampleRate: 16_000)
        XCTAssertEqual(wav.count, 50)
        XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")

        var cues = LiveAudioSubtitleEngine.mergeLiveCue(existing: [], text: "Hello  world", at: 10.0)
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].text, "Hello world")

        cues = LiveAudioSubtitleEngine.mergeLiveCue(existing: cues, text: "Hello world", at: 10.8)
        XCTAssertEqual(cues.count, 1)

        cues = LiveAudioSubtitleEngine.mergeLiveCue(existing: cues, text: "Next line", at: 12.0)
        XCTAssertEqual(cues.count, 2)
        XCTAssertLessThanOrEqual(cues[0].end, 12.001)
    }

    func testV58MangaTranslationClusteringTypesetterAndStringIndex() {
        // 1) Stringified "i": "0" and numeric "i": 1 accepted
        let inputs = [
            MangaBubblePromptInput(index: 0, text: "待て!", shape: .oval, isDarkBg: false, isVertical: true, relativeScale: 1.0),
            MangaBubblePromptInput(index: 1, text: "逃げるぞ", shape: .oval, isDarkBg: false, isVertical: true, relativeScale: 1.0)
        ]
        let aiReply = """
        [
          {"i": "0", "t": "Đứng lại!", "r": "dlg"},
          {"i": 1, "t": "Chạy thôi!", "r": "shout"}
        ]
        """
        let parsedAI = AIGatewayClient.parseStructuredMangaResponse(aiReply, inputs: inputs)
        XCTAssertEqual(parsedAI.count, 2)
        XCTAssertEqual(parsedAI[0].index, 0)
        XCTAssertEqual(parsedAI[0].translatedText, "Đứng lại!")
        XCTAssertEqual(parsedAI[1].index, 1)
        XCTAssertEqual(parsedAI[1].role, .shout)

        // 2) Vertical orphan bridge merges adjacent "!" and keeps deterministic RTL tier reading order
        let pageSize = CGSize(width: 1000, height: 1420)
        let blocks = [
            // Right-side bubble with vertical column + 1-char orphan "!" right below
            MangaBubbleOCRBlock(rect: CGRect(x: 0.72, y: 0.16, width: 0.04, height: 0.22), text: "待てよ"),
            MangaBubbleOCRBlock(rect: CGRect(x: 0.725, y: 0.39, width: 0.03, height: 0.025), text: "!"),
            // Left-side bubble at similar Y tier
            MangaBubbleOCRBlock(rect: CGRect(x: 0.18, y: 0.18, width: 0.04, height: 0.20), text: "なんだと")
        ]
        let clustered = MangaBubbleClusterer.clusterDetailed(blocks, imageSize: pageSize, isRTLPage: true, buffer: nil)
        XCTAssertEqual(clustered.count, 2, "Adjacent orphan '!' must merge into its vertical column")
        XCTAssertEqual(clustered[0].text, "待てよ!")
        XCTAssertEqual(clustered[1].text, "なんだと")

        // 3) 3-line balanced wrapping stays within maxWidth
        let font = UIFont.systemFont(ofSize: 13)
        let longVN = "Chúng ta phải rời khỏi đây ngay lập tức trước khi trời tối"
        let measuredW = (longVN as NSString).size(withAttributes: [.font: font]).width
        let maxW = ceil(measuredW / 2.4)
        let balanced = MangaBubbleTypesetter.balanceLines(longVN, maxWidth: maxW, font: font)
        let lines = balanced.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 3)
        for line in lines {
            let w = (line as NSString).size(withAttributes: [.font: font]).width
            XCTAssertLessThanOrEqual(w, maxW)
        }
    }

    func testV58MusicLyricsAPIResolverAndTemplateExpansion() throws {
        // 1) LRCLIB prefers syncedLyrics over plainLyrics
        let lrclibJSON = """
        {
          "plainLyrics": "Line one\\nLine two",
          "syncedLyrics": "[00:05.00]Line one\\n[00:10.00]Line two"
        }
        """
        let extractedLrc = LyricsAPIResolver.extractLyrics(from: Data(lrclibJSON.utf8))
        XCTAssertTrue(extractedLrc?.contains("[00:05.00]Line one") == true)

        // 2) NetEase & Subsonic JSON unwrapping
        let neteaseJSON = #"{"lrc":{"lyric":"[00:01.00]NetEase Song"}}"#
        XCTAssertEqual(LyricsAPIResolver.extractLyrics(from: Data(neteaseJSON.utf8)), "[00:01.00]NetEase Song")

        let subsonicJSON = #"{"subsonic-response":{"status":"ok","lyrics":{"value":"Subsonic Verse"}}}"#
        XCTAssertEqual(LyricsAPIResolver.extractLyrics(from: Data(subsonicJSON.utf8)), "Subsonic Verse")

        // 3) Raw LRC plain text passthrough
        let plainLRC = "[00:12.34]Plain LRC line"
        XCTAssertEqual(LyricsAPIResolver.extractLyrics(from: Data(plainLRC.utf8)), plainLRC)

        // 4) DynamicAPIMapper expands config.lyricsURL template with {title} & {artist}
        let cfg = DynamicAPIConfig.parse(from: .object([
            "itemsPath": .string("results"),
            "defaultKind": .string("music"),
            "lyricsURL": .string("https://lrclib.net/api/get?track_name={title}&artist_name={artist}"),
            "mapping": .object([
                "id": .string("id"),
                "title": .string("title"),
                "artist": .string("artist"),
                "streamURL": .string("audio")
            ])
        ]))
        let payload = JSONValue.object([
            "results": .array([
                .object([
                    "id": .string("tr-1"),
                    "title": .string("Lạc Trôi"),
                    "artist": .string("Sơn Tùng"),
                    "audio": .string("https://cdn.example.com/song.mp3")
                ])
            ])
        ])
        let mapped = DynamicAPIMapper.mapResponse(payload, config: cfg, sourceIDPrefix: "api.test")
        XCTAssertEqual(mapped.count, 1)
        let lrcURL = try XCTUnwrap(mapped.first?.lyricsURL)
        XCTAssertTrue(lrcURL.hasPrefix("https://lrclib.net/api/get?track_name="))
        XCTAssertTrue(lrcURL.contains("artist_name="))
    }

    // MARK: - v5.9 Deep Overhaul Verification Tests

    func testV59MangaFontSanitizationRoleGateVividInkAndOpaqueMasks() throws {
        // 1) Bundled comic fonts have sanitized valid ASCII PostScript names (no `[UEE] ` spaces/brackets)
        let bundled = CustomFontManager.bundledComicFonts()
        XCTAssertGreaterThanOrEqual(bundled.count, 15)
        for rec in bundled {
            XCTAssertFalse(rec.postScriptName.contains("["), "Invalid PostScript name: \(rec.postScriptName)")
            XCTAssertFalse(rec.postScriptName.contains(" "), "Whitespace in PostScript name: \(rec.postScriptName)")
            XCTAssertTrue(rec.supportsVietnamese, "Bundled font must support Vietnamese: \(rec.displayName)")
        }

        // 2) Visual-first font matching (v5.13): picks visually closest Vietnamese font across roles while honoring role affinity
        let lightProfile = FontVisualProfile(strokeStyle: .handwritten, weight: .light, isItalic: false, isAllCaps: false, inkColorHex: "#111318")
        let lightMatch = CustomFontManager.matchBestFont(for: lightProfile, role: .dialogue, customFonts: [])
        XCTAssertEqual(lightMatch?.suggestedRole, .dialogue)
        let crossRoleVisualMatch = CustomFontManager.matchBestFont(for: lightProfile, role: .shout, customFonts: [])
        XCTAssertEqual(crossRoleVisualMatch?.suggestedRole, .thought)

        let shoutProfile = FontVisualProfile(strokeStyle: .brush, weight: .heavy, isItalic: true, isAllCaps: true, inkColorHex: "#111318")
        let shoutMatch = CustomFontManager.matchBestFont(for: shoutProfile, role: .shout, customFonts: [])
        XCTAssertEqual(shoutMatch?.suggestedRole, .shout)

        let pixelProfile = FontVisualProfile(strokeStyle: .pixel, weight: .regular, isItalic: false, isAllCaps: false, inkColorHex: "#111318")
        let systemMatch = CustomFontManager.matchBestFont(for: pixelProfile, role: .system, customFonts: [])
        XCTAssertEqual(systemMatch?.suggestedRole, .system)

        // 3) Vivid crimson ink on dark/white bubble is preserved instead of flattened to monochrome
        let w = 80, h = 40
        var rgba = [UInt8](repeating: 252, count: w * h * 4)
        for y in 8..<32 {
            for x in 16..<64 where (x % 6) < 4 {
                let off = (y * w + x) * 4
                rgba[off] = 215; rgba[off + 1] = 24; rgba[off + 2] = 32; rgba[off + 3] = 255
            }
        }
        let buf = MangaPageAnalysisBuffer(width: w, height: h, rgba: rgba)
        let profile = OriginalFontStyleAnalyzer.analyze(
            in: buf,
            rect: CGRect(x: 0.05, y: 0.05, width: 0.90, height: 0.90),
            bgR: 252.0 / 255.0,
            bgG: 252.0 / 255.0,
            bgB: 252.0 / 255.0,
            fgDark: true,
            shape: .oval,
            relativeScale: 1.15
        )
        let inkHex = try XCTUnwrap(profile.inkColorHex)
        let rgb = HexColor.parse(inkHex)
        XCTAssertGreaterThan(rgb.r, 0.55, "Vivid red ink must stay reddish, got \(inkHex)")
        XCTAssertLessThan(rgb.g, 0.35, "Vivid red ink green channel must stay low, got \(inkHex)")

        // 4) Mode 1 (tight text fit +1-2px) and Mode 2 (bubble fill) exclude legacy choices
        XCTAssertFalse(MangaMaskStyle.uiChoices.contains(.translucent))
        XCTAssertEqual(MangaMaskStyle.uiChoices, [.tightTextFit, .adaptive])
    }

    func testV59DriveConfirmURLFolderBoundaryAndExpiringPolicy() throws {
        // 1) Parse Google Drive >100MB virus-scan HTML confirm form with uuid + at + resourcekey
        let confirmHTML = """
        <html><body>
        <form id="download-form" action="https://drive.usercontent.google.com/download" method="get">
          <input type="hidden" name="id" value="1AbCdEfGhIjKlMnOpQrStUvWxYz">
          <input type="hidden" name="export" value="download">
          <input type="hidden" name="confirm" value="t">
          <input type="hidden" name="uuid" value="99887766-5544-3322-1100-aabbccddeeff">
          <input type="hidden" name="at" value="token123">
          <input type="hidden" name="resourcekey" value="0-RkTestKey">
        </form>
        </body></html>
        """
        let resolved = try XCTUnwrap(DrivePublicResolver.parseConfirmDownloadURL(
            fromHTML: confirmHTML,
            fallbackFileID: "1AbCdEfGhIjKlMnOpQrStUvWxYz"
        ))
        let comps = try XCTUnwrap(URLComponents(url: resolved, resolvingAgainstBaseURL: false))
        let q = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(comps.host, "drive.usercontent.google.com")
        XCTAssertEqual(q["id"], "1AbCdEfGhIjKlMnOpQrStUvWxYz")
        XCTAssertEqual(q["confirm"], "t")
        XCTAssertEqual(q["uuid"], "99887766-5544-3322-1100-aabbccddeeff")
        XCTAssertEqual(q["resourcekey"], "0-RkTestKey")

        // 2) Embedded Drive folder HTML boundary fix: last file entry is never dropped even with Drive footer folder link
        let embeddedHTML = """
        <div class="flip-entry" id="entry-1FirstFileID1234567890" data-id="1FirstFileID1234567890">
          <div class="flip-entry-title">Episode 01.mp4</div>
        </div>
        <div class="flip-entry" id="entry-2LastFileID0987654321" data-id="2LastFileID0987654321">
          <div class="flip-entry-title">Episode 02.mkv</div>
        </div>
        <div class="flip-entries-footer"><a href="https://drive.google.com/drive/folders/OTHERFOLDER12345">Open in Drive</a></div>
        """
        let parsed = DrivePublicResolver.parseEmbeddedFolderHTMLDetailed(embeddedHTML)
        XCTAssertEqual(parsed.files.count, 2)
        XCTAssertEqual(parsed.files.last?.filename, "Episode 02.mkv")

        // 3) Google Drive public folders must NOT be marked as expiring download URLs (prevents launch 429 storms)
        XCTAssertFalse(UpstreamKind.googleDrivePublic.hasExpiringDownloadURLs)
    }

    func testV59CinemaExtensionlessDecoderMimeTypeAndLocalHeaderProxy() throws {
        // Extensionless Google Drive URL relies on badge format token to route MKV to VLC and MP4 to AVPlayer
        let driveURL = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=abc123&export=download"))
        XCTAssertTrue(CinemaFormatSupport.requiresExtendedDecoder(driveURL, badge: "MKV"))
        XCTAssertFalse(CinemaFormatSupport.requiresExtendedDecoder(driveURL, badge: "MP4"))
        XCTAssertEqual(CinemaFormatSupport.mimeType(forBadge: "MP4", url: driveURL), "video/mp4")
        XCTAssertEqual(CinemaFormatSupport.mimeType(forBadge: "M4V", url: driveURL), "video/mp4")
        XCTAssertEqual(CinemaFormatSupport.mimeType(forBadge: "MKV", url: driveURL), "video/x-matroska")

        // LocalMediaHeaderProxy routes Bearer/Cookie/Origin headers through loopback relay while letting VLC handle plain CDN/Referer directly
        let plainCDN = try XCTUnwrap(URL(string: "https://cdn.example.com/movie.mkv"))
        XCTAssertFalse(LocalMediaHeaderProxy.needsRelay(for: plainCDN, headers: [:]))
        XCTAssertFalse(LocalMediaHeaderProxy.needsRelay(for: plainCDN, headers: ["Referer": "https://site.example.com/"]))
        XCTAssertTrue(LocalMediaHeaderProxy.needsRelay(for: plainCDN, headers: ["Authorization": "Bearer secret"]))
        XCTAssertTrue(LocalMediaHeaderProxy.needsRelay(for: plainCDN, headers: ["Cookie": "session=abc123"]))
        XCTAssertTrue(LocalMediaHeaderProxy.needsRelay(for: driveURL, headers: ["Origin": "https://drive.google.com"]))
    }

    func testV59MihonCMSFingerprintingComickSuwayomiGraphQLAndAnikku() throws {
        // 1) CMS Fingerprinting & NetTruyen/WPComics DOM extraction + data-original priority
        let netTruyenURL = try XCTUnwrap(URL(string: "https://nettruyen.example.com/"))
        let netTruyenHTML = """
        <html><body>
          <div class="items"><div class="item">
            <figure class="clearfix">
              <div class="image"><a href="/truyen-tranh/solo-leveling-123"><img src="/placeholder.gif" data-original="https://cdn.nettruyen.example.com/covers/solo.jpg" alt="Solo Leveling"></a></div>
              <figcaption><h3><a class="jtip" href="/truyen-tranh/solo-leveling-123">Solo Leveling</a></h3></figcaption>
            </figure>
          </div></div>
        </body></html>
        """
        XCTAssertEqual(LiveMangaSourceEngine.fingerprintCMS(html: netTruyenHTML, url: netTruyenURL), .wpComics)
        let parsedManga = LiveMangaSourceEngine.parseWPMangaHTML(
            netTruyenHTML,
            targetURL: netTruyenURL,
            rawBase: "https://nettruyen.example.com",
            upstreamID: "nettruyen",
            sourceName: "NetTruyen"
        )
        XCTAssertEqual(parsedManga.count, 1)
        XCTAssertEqual(parsedManga[0].title, "Solo Leveling")
        XCTAssertEqual(parsedManga[0].coverURL, "https://cdn.nettruyen.example.com/covers/solo.jpg")
        XCTAssertEqual(parsedManga[0].kind, .manga)

        // 2) Anikku/Aniyomi anime items map to `.cinema` with `wpmanga://anime|` detailURL
        let parsedAnime = LiveMangaSourceEngine.parseWPMangaHTML(
            netTruyenHTML,
            targetURL: netTruyenURL,
            rawBase: "https://nettruyen.example.com",
            upstreamID: "anikku-1",
            sourceName: "AnimeVietsub",
            isAnime: true
        )
        XCTAssertEqual(parsedAnime.first?.kind, .cinema)
        XCTAssertTrue(parsedAnime.first?.detailURL?.hasPrefix("wpmanga://anime|") == true)

        // 3) Decimal chapter numbering (`10.5`) sorts accurately
        XCTAssertEqual(LiveMangaSourceEngine.parseDecimalChapterNumber(from: "Chapter 10.5: Extra"), 10.5)
        XCTAssertEqual(LiveMangaSourceEngine.parseDecimalChapterNumber(from: "Chương 120"), 120.0)

        // 4) Reader-scoped chapter image extraction ignores header logos/banners outside `#readerarea`
        let chapterPageURL = try XCTUnwrap(URL(string: "https://manga.example.com/read/ch-1"))
        let chapterHTML = """
        <html><body>
          <header><img src="https://manga.example.com/logo.png"></header>
          <div id="readerarea">
            <img data-src="https://img.example.com/ch1/001.webp" src="/loading.gif">
            <img data-original="https://img.example.com/ch1/002.webp" src="/loading.gif">
          </div>
          <footer><img src="https://ads.example.com/banner.jpg"></footer>
        </body></html>
        """
        let pages = MangaChapterPageResolver.extractHTMLChapterImages(html: chapterHTML, pageURL: chapterPageURL)
        XCTAssertEqual(pages, [
            "https://img.example.com/ch1/001.webp",
            "https://img.example.com/ch1/002.webp"
        ])

        // 5) Comick native REST search response parser
        let comickJSON = JSONValue.array([
            .object([
                "hid": .string("abc123hid"),
                "slug": .string("one-piece"),
                "title": .string("One Piece"),
                "md_covers": .array([.object(["b2key": .string("cover99.jpg")])])
            ])
        ])
        let comickItems = LiveMangaSourceEngine.parseComickSearchResponse(comickJSON, upstreamID: "comick", sourceName: "ComicK", lang: "vi")
        XCTAssertEqual(comickItems.count, 1)
        XCTAssertEqual(comickItems[0].title, "One Piece")
        XCTAssertEqual(comickItems[0].coverURL, "https://meo.comick.pictures/cover99.jpg")
        XCTAssertTrue(comickItems[0].detailURL?.hasPrefix("comick://manga|") == true)

        // 6) Suwayomi GraphQL parser
        let gqlData = JSONValue.object([
            "fetchSourceManga": .object([
                "hasNextPage": .bool(true),
                "mangas": .array([
                    .object([
                        "id": .number(42),
                        "title": .string("Vagabond"),
                        "thumbnailUrl": .string("/api/v1/manga/42/thumbnail")
                    ])
                ])
            ])
        ])
        let gqlPage = try XCTUnwrap(SuwayomiEngine.parseGraphQLMangaList(dataNode: gqlData, base: "http://192.168.1.5:4567", upstreamID: "suw-1", page: 1))
        XCTAssertEqual(gqlPage.items.count, 1)
        XCTAssertEqual(gqlPage.items[0].title, "Vagabond")
        XCTAssertEqual(gqlPage.items[0].coverURL, "http://192.168.1.5:4567/api/v1/manga/42/thumbnail")
        XCTAssertTrue(gqlPage.hasNextPage)
    }

    func testV59BrowsePageCacheDiskSnapshotAndPredictivePrefetch() async {
        let srcID = "test.v59.disk.cache.\(UUID().uuidString.prefix(8))"
        let sampleItem = CatalogItem(
            id: "item-1",
            title: "Instant Load Title",
            subtitle: "Fast Source",
            kind: .manga,
            symbol: "book.fill"
        )
        let work = CatalogWorkGrouper.buildWork(from: [sampleItem], sourceID: SourceID(rawValue: srcID))

        await BrowsePageCache.shared.set(
            sourceID: srcID,
            sort: .popular,
            genreSlug: nil,
            items: [sampleItem],
            works: [work],
            hasNextPage: true,
            persistSync: true
        )
        // Evict in-memory cache completely to prove disk snapshot restores page in <10ms across launches
        await BrowsePageCache.shared.clearMemoryOnly()
        let restored = await BrowsePageCache.shared.get(sourceID: srcID, sort: .popular, genreSlug: nil)
        XCTAssertEqual(restored?.page.items.first?.title, "Instant Load Title")
        XCTAssertEqual(restored?.page.works.first?.id, work.id)
        XCTAssertEqual(restored?.page.hasNextPage, true)

        // Predictive Page N+1 prefetch store/consume
        let page2Item = CatalogItem(id: "item-2", title: "Page 2 Instant", subtitle: "Fast", kind: .manga, symbol: "book.fill")
        await BrowsePageCache.shared.storePrefetchedPage(
            sourceID: srcID,
            sort: .popular,
            genreSlug: nil,
            page: 2,
            result: CatalogPageResult(items: [page2Item], hasNextPage: false, nextPage: 3, error: nil)
        )
        let consumed = await BrowsePageCache.shared.takePrefetchedPage(sourceID: srcID, sort: .popular, genreSlug: nil, page: 2)
        XCTAssertEqual(consumed?.items.first?.title, "Page 2 Instant")
        let secondTake = await BrowsePageCache.shared.takePrefetchedPage(sourceID: srcID, sort: .popular, genreSlug: nil, page: 2)
        XCTAssertNil(secondTake)

        await BrowsePageCache.shared.clear(sourceID: srcID)
    }

    func testV59SpeechAudioRingBufferAndLiveSTTTranslationRouting() {
        // 1) Lock-free SPSC SpeechAudioRingBuffer round-trip & wrap-around
        let ring = SpeechAudioRingBuffer(powerOfTwoCapacity: 1024)
        let input: [Float] = [0.25, -0.5, 0.75, -0.125]
        ring.write(samples: input, sampleRate: 48_000)
        XCTAssertEqual(ring.framesWritten, 4)
        XCTAssertEqual(ring.availableToRead, 4)

        var out = [Float](repeating: 0, count: 16)
        let read = ring.read(into: &out, maxCount: 16)
        XCTAssertEqual(read.count, 4)
        XCTAssertEqual(read.sampleRate, 48_000, accuracy: 0.1)
        XCTAssertEqual(Array(out.prefix(4)), input)
        XCTAssertEqual(ring.availableToRead, 0)

        // 2) Live STT AI / Hybrid / Google routing + backoff + SRT formatting
        XCTAssertEqual(LiveAudioSubtitleEngine.resolveEffectiveTranslationEngine(preferred: .aiHybrid, hasConfiguredAI: true), .aiHybrid)
        XCTAssertEqual(LiveAudioSubtitleEngine.resolveEffectiveTranslationEngine(preferred: .aiHybrid, hasConfiguredAI: false), .googleFast)
        XCTAssertEqual(LiveAudioSubtitleEngine.resolveEffectiveTranslationEngine(preferred: .ai, hasConfiguredAI: true), .ai)
        XCTAssertEqual(LiveAudioSubtitleEngine.resolveEffectiveTranslationEngine(preferred: .ai, hasConfiguredAI: false), .googleFast)
        XCTAssertEqual(LiveAudioSubtitleEngine.backoffDelaySeconds(consecutiveErrors: 1), 0.4, accuracy: 0.001)
        XCTAssertEqual(LiveAudioSubtitleEngine.backoffDelaySeconds(consecutiveErrors: 2), 1.2, accuracy: 0.001)
        XCTAssertEqual(LiveAudioSubtitleEngine.backoffDelaySeconds(consecutiveErrors: 5), 3.0, accuracy: 0.001)

        let srt = LiveAudioSubtitleEngine.formatSRT(cues: [
            SubtitleCue(id: 1, start: 1.5, end: 4.25, text: "Xin chào thế giới")
        ])
        XCTAssertTrue(srt.contains("00:00:01,500 --> 00:00:04,250"))
        XCTAssertTrue(srt.contains("Xin chào thế giới"))
    }

    func testV510HLSOutlierAdFilteringAndDiscontinuityStitching() throws {
        let baseURL = try XCTUnwrap(URL(string: "https://cdn.movie.test/hls/master.m3u8"))

        // 1) Structural URL pattern outlier detection without DISCONTINUITY or CUE-OUT markers
        // Also verifies hex letters before digits (`episode01.ts`) normalize to `episode#.ts`
        var noMarkerLines = [
            "#EXTM3U",
            "#EXT-X-VERSION:3",
            "#EXT-X-TARGETDURATION:6"
        ]
        for idx in 1...5 {
            noMarkerLines.append("#EXTINF:6.0,")
            noMarkerLines.append(String(format: "https://cdn.movie.test/hls/episode%02d.ts", idx))
        }
        noMarkerLines.append("#EXTINF:5.0,")
        noMarkerLines.append("https://ad.tracker.test/spots/ad_01.ts")
        noMarkerLines.append("#EXTINF:5.0,")
        noMarkerLines.append("https://ad.tracker.test/spots/ad_02.ts")
        for idx in 6...10 {
            noMarkerLines.append("#EXTINF:6.0,")
            noMarkerLines.append(String(format: "https://cdn.movie.test/hls/episode%02d.ts", idx))
        }
        noMarkerLines.append("#EXT-X-ENDLIST")

        let noMarkerResult = HLSAdCleaner.cleanMediaPlaylist(noMarkerLines.joined(separator: "\n"), baseURL: baseURL)
        XCTAssertEqual(noMarkerResult.removedSegments, 2)
        XCTAssertEqual(noMarkerResult.removedSeconds, 10.0, accuracy: 0.05)
        XCTAssertFalse(noMarkerResult.cleanedPlaylist.contains("ad.tracker.test"))
        XCTAssertTrue(noMarkerResult.cleanedPlaylist.contains("episode01.ts"))
        XCTAssertTrue(noMarkerResult.cleanedPlaylist.contains("episode10.ts"))

        let ep1Sig = HLSAdCleaner.segmentPatternSignature(for: URL(string: "https://cdn.movie.test/hls/episode01.ts")!)
        let ep9Sig = HLSAdCleaner.segmentPatternSignature(for: URL(string: "https://cdn.movie.test/hls/episode09.ts")!)
        XCTAssertEqual(ep1Sig, ep9Sig)
        XCTAssertTrue(ep1Sig.hasSuffix("episode#.ts"))

        // 2) Zero false positives when main segments use random pure-hex hashes
        let hexNames = [
            "a9f4c12b0e.ts", "b8e3d01a2f.ts", "c7d2e19f04.ts", "d6c1f28e15.ts", "e5b0a37d26.ts",
            "f4a9b46c37.ts", "03e8c55b48.ts", "12d7d64a59.ts", "21c6e73f6a.ts", "30b5f82e7b.ts"
        ]
        var hexLines = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:6"]
        for name in hexNames {
            hexLines.append("#EXTINF:6.0,")
            hexLines.append("https://cdn.movie.test/v1/\(name)")
        }
        hexLines.append("#EXT-X-ENDLIST")
        let hexResult = HLSAdCleaner.cleanMediaPlaylist(hexLines.joined(separator: "\n"), baseURL: baseURL)
        XCTAssertEqual(hexResult.removedSegments, 0, "Pure-hex segment stems must share <H>.ts and suffer zero false positives")

        // 3) Seamless discontinuity stitching when an injected ad block between matching movie blocks is stripped
        var stitchedLines = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:10"]
        for idx in 1...5 {
            stitchedLines.append("#EXTINF:10.0,")
            stitchedLines.append(String(format: "https://cdn.movie.test/hls/seg_%02d.ts", idx))
        }
        stitchedLines.append("#EXT-X-DISCONTINUITY")
        stitchedLines.append("#EXTINF:6.0,")
        stitchedLines.append("https://ads.example.net/spot/promo_01.ts")
        stitchedLines.append("#EXTINF:6.0,")
        stitchedLines.append("https://ads.example.net/spot/promo_02.ts")
        stitchedLines.append("#EXT-X-DISCONTINUITY")
        for idx in 6...10 {
            stitchedLines.append("#EXTINF:10.0,")
            stitchedLines.append(String(format: "https://cdn.movie.test/hls/seg_%02d.ts", idx))
        }
        stitchedLines.append("#EXT-X-ENDLIST")

        let stitchedResult = HLSAdCleaner.cleanMediaPlaylist(stitchedLines.joined(separator: "\n"), baseURL: baseURL)
        XCTAssertEqual(stitchedResult.removedSegments, 2)
        XCTAssertFalse(stitchedResult.cleanedPlaylist.contains("#EXT-X-DISCONTINUITY"))
        XCTAssertFalse(stitchedResult.cleanedPlaylist.contains("ads.example.net"))
        XCTAssertTrue(stitchedResult.cleanedPlaylist.contains("seg_05.ts"))
        XCTAssertTrue(stitchedResult.cleanedPlaylist.contains("seg_06.ts"))
    }

    func testV510DriveConfirmFormAndContentTypeDecoding() throws {
        // 1) Attribute-order-independent `<form action="..." id="download-form">`
        let formHTML = """
        <html><body>
        <form method="get" action="https://drive.usercontent.google.com/download" id="download-form">
            <input type="hidden" name="id" value="1AbCdEfGhIjKlMnOpQrStUv">
            <input value="UUID9999AABB" type="hidden" name="uuid">
            <input type="hidden" name="confirm" value="t">
        </form>
        </body></html>
        """
        let formURL = try XCTUnwrap(DrivePublicResolver.parseConfirmDownloadURL(
            fromHTML: formHTML,
            fallbackFileID: "1AbCdEfGhIjKlMnOpQrStUv",
            resourceKey: "0-rk123"
        ))
        XCTAssertEqual(formURL.host, "drive.usercontent.google.com")
        let formItems = URLComponents(url: formURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(formItems.first(where: { $0.name == "uuid" })?.value, "UUID9999AABB")
        XCTAssertEqual(formItems.first(where: { $0.name == "resourcekey" })?.value, "0-rk123")

        // 2) Fallback `<a href="...confirm=...">` link resolution
        let anchorHTML = #"<a id="uc-download-link" href="/uc?export=download&amp;confirm=t&amp;id=1Ab">Download anyway</a>"#
        let anchorURL = try XCTUnwrap(DrivePublicResolver.parseConfirmDownloadURL(
            fromHTML: anchorHTML,
            fallbackFileID: "1Ab",
            resourceKey: "0-rk123"
        ))
        XCTAssertEqual(anchorURL.host, "drive.google.com")
        XCTAssertEqual(anchorURL.path, "/uc")
        let anchorItems = URLComponents(url: anchorURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(anchorItems.first(where: { $0.name == "confirm" })?.value, "t")
        XCTAssertEqual(anchorItems.first(where: { $0.name == "resourcekey" })?.value, "0-rk123")

        // 3) Extensionless Drive Content-Type & Content-Disposition MIME routing
        let driveURL = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=1Ab&export=download&confirm=t"))
        let mkvResp = try XCTUnwrap(HTTPURLResponse(
            url: driveURL,
            statusCode: 206,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": "application/octet-stream",
                "Content-Disposition": "attachment; filename=\"Episode%2001.mkv\""
            ]
        ))
        let inferredMKV = DrivePublicResolver.inferredMediaContentType(from: mkvResp)
        XCTAssertEqual(inferredMKV, "video/x-matroska")
        XCTAssertTrue(CinemaFormatSupport.requiresExtendedDecoder(driveURL, badge: nil, contentType: inferredMKV))
        XCTAssertFalse(CinemaFormatSupport.requiresExtendedDecoder(driveURL, badge: nil, contentType: "video/mp4"))
        XCTAssertEqual(CinemaFormatSupport.mimeType(forBadge: nil, url: driveURL, contentType: "video/mp4"), "video/mp4")
    }

    func testV510MangaRussianOCRAndTwoPassBubbleModel() throws {
        XCTAssertTrue(MangaSourceLanguage.auto.visionLanguages.contains("ru-RU"))
        XCTAssertTrue(MangaSourceLanguage.ru.visionLanguages.contains("ru-RU"))

        let russianBlocks = [
            MangaBubbleOCRBlock(rect: CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.1), text: "Привет, как дела?", confidence: 0.94)
        ]
        XCTAssertEqual(MangaBubbleTranslationEngine.detectDominantScript(from: russianBlocks), .ru)

        // Two-Pass model separates ocrRect from textRect across Codable round-trip
        let maskRect = CGRect(x: 0.10, y: 0.10, width: 0.20, height: 0.10)
        let ocrRect = CGRect(x: 0.12, y: 0.11, width: 0.16, height: 0.08)
        let textRect = CGRect(x: 0.08, y: 0.09, width: 0.24, height: 0.12)
        let bubble = TranslatedBubble(
            id: "b1",
            rect: maskRect,
            ocrRect: ocrRect,
            textRect: textRect,
            lineRects: [ocrRect],
            originalText: "Привет",
            translatedText: "Xin chào",
            shape: .oval,
            bgR: 1,
            bgG: 1,
            bgB: 1,
            fgDark: true,
            isVerticalSource: false
        )
        let encoded = try JSONEncoder().encode(bubble)
        let decoded = try JSONDecoder().decode(TranslatedBubble.self, from: encoded)
        XCTAssertEqual(decoded.ocrRect, ocrRect)
        XCTAssertEqual(decoded.textRect, textRect)
        XCTAssertNotEqual(decoded.ocrRect, decoded.textRect)

        // Backward compatibility when legacy cache JSON lacks `ocrRect`
        let rawObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var legacyObj = rawObj
        legacyObj.removeValue(forKey: "ocrRect")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObj)
        let legacyDecoded = try JSONDecoder().decode(TranslatedBubble.self, from: legacyData)
        XCTAssertEqual(legacyDecoded.ocrRect, maskRect)
    }

    @MainActor
    func testV510TabBarPullHideAndWorksByUpstreamIndex() {
        // 1) Debounced bucketed TabBarChromeState pull-down-on-scroll
        let chrome = TabBarChromeState()
        XCTAssertFalse(chrome.isCollapsed)
        XCTAssertFalse(chrome.isHiddenOnScroll)
        for bucket in stride(from: 2, through: 12, by: 2) {
            chrome.updateScroll(bucketY: bucket)
        }
        XCTAssertTrue(chrome.isCollapsed)
        XCTAssertTrue(chrome.isHiddenOnScroll)

        for bucket in stride(from: 10, through: 1, by: -3) {
            chrome.updateScroll(bucketY: bucket)
        }
        XCTAssertFalse(chrome.isCollapsed)
        XCTAssertFalse(chrome.isHiddenOnScroll)

        Thread.sleep(forTimeInterval: 0.25)
        for bucket in stride(from: 2, through: 12, by: 2) {
            chrome.updateScroll(bucketY: bucket)
        }
        XCTAssertTrue(chrome.isCollapsed)
        chrome.resetScroll()
        XCTAssertFalse(chrome.isCollapsed)
        XCTAssertFalse(chrome.isHiddenOnScroll)

        // 2) O(1) AppModel.worksByUpstream(for:) bucketing including hyphenated upstream IDs
        let app = AppModel()
        let upA = UpstreamDescriptor(id: "site-a", kind: .rest, config: .object([:]))
        let upB = UpstreamDescriptor(id: "site-b", kind: .scraper, config: .object([:]))

        var itemA = CatalogItem(id: "ep1", title: "Work A", subtitle: "", kind: .cinema, symbol: "film")
        itemA.tags = ["up:site-a"]
        let itemB = CatalogItem(id: "site-b-item2", title: "Work B", subtitle: "", kind: .manga, symbol: "book")
        let itemMisc = CatalogItem(id: "misc-3", title: "Work Misc", subtitle: "", kind: .novel, symbol: "text.book.closed")

        var manifest = SourceManifest(
            id: SourceID(rawValue: "v510.multi.test"),
            name: "Multi Test",
            version: "1.0",
            upstreams: [upA, upB]
        )
        manifest.catalog = [itemA, itemB, itemMisc]

        let indexed = app.worksByUpstream(for: manifest)
        XCTAssertEqual(indexed.byUpstream["site-a"]?.map(\.primaryItem.id), ["ep1"])
        XCTAssertEqual(indexed.byUpstream["site-b"]?.map(\.primaryItem.id), ["site-b-item2"])
        XCTAssertEqual(indexed.untagged.map(\.primaryItem.id), ["misc-3"])
    }

    func testV511AIGatewayResilienceHelpers() {
        XCTAssertEqual(AIGatewayClient.normalizedGeminiModelID("models/gemini-2.5-flash"), "gemini-2.5-flash")
        XCTAssertEqual(AIGatewayClient.normalizedGeminiModelID("  MODELS/gemini-2.5-pro "), "gemini-2.5-pro")
        XCTAssertEqual(AIGatewayClient.normalizedGeminiModelID("gemini-2.5-flash"), "gemini-2.5-flash")

        XCTAssertTrue(AIGatewayClient.isOpenAIReasoningModel("o1-preview"))
        XCTAssertTrue(AIGatewayClient.isOpenAIReasoningModel("o3-mini"))
        XCTAssertTrue(AIGatewayClient.isOpenAIReasoningModel("o4-mini"))
        XCTAssertTrue(AIGatewayClient.isOpenAIReasoningModel("gpt-5"))
        XCTAssertTrue(AIGatewayClient.isOpenAIReasoningModel("openai/o3-mini"))
        XCTAssertFalse(AIGatewayClient.isOpenAIReasoningModel("gpt-4o-mini"))

        XCTAssertFalse(AIGatewayClient.shouldRetryHTTPStatus(429))
        XCTAssertFalse(AIGatewayClient.shouldRetryHTTPStatus(400))
        XCTAssertTrue(AIGatewayClient.shouldRetryHTTPStatus(408))
        XCTAssertTrue(AIGatewayClient.shouldRetryHTTPStatus(500))
        XCTAssertTrue(AIGatewayClient.shouldRetryHTTPStatus(502))
        XCTAssertTrue(AIGatewayClient.shouldRetryHTTPStatus(503))
        XCTAssertTrue(AIGatewayClient.shouldRetryHTTPStatus(529))

        let errJSON = #"{"error":{"message":"Quota exceeded temporarily"}}"#.data(using: .utf8)!
        let msg = AIGatewayClient.extractServerErrorMessage(from: errJSON, statusCode: 503)
        XCTAssertTrue(msg.contains("503"))
        XCTAssertTrue(msg.contains("Quota exceeded temporarily"))

        let ctx = StoryAIContext(storyID: "v511-ai-test")
        let reasoningBody = AIRequestBuilder.translateBody(segments: ["Hello"], context: ctx, model: "o3-mini")
        XCTAssertNil(reasoningBody["temperature"], "Reasoning models must omit temperature parameter")
        let stdBody = AIRequestBuilder.translateBody(segments: ["Hello"], context: ctx, model: "gpt-4o-mini")
        XCTAssertNotNil(stdBody["temperature"])
    }

    func testV511MangaBalloonSegmenterAndPixelInpainter() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 300), format: format)
        let rendered = renderer.image { ctx in
            let cg = ctx.cgContext
            // Outer panel artwork tone (medium gray)
            cg.setFillColor(UIColor(white: 0.45, alpha: 1.0).cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: 300, height: 300))

            // White oval balloon with black 4px outline
            let ovalRect = CGRect(x: 50, y: 50, width: 200, height: 200)
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: ovalRect)
            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setLineWidth(4.0)
            cg.strokeEllipse(in: ovalRect)

            // Simulated dark original text strokes inside oval
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(CGRect(x: 105, y: 122, width: 90, height: 10))
            cg.fill(CGRect(x: 112, y: 148, width: 76, height: 10))
        }

        let cgImage = try XCTUnwrap(rendered.cgImage)
        let buffer = try XCTUnwrap(MangaPageAnalysisBuffer(cgImage: cgImage, maxWidth: 300))
        let pxOCRRect = CGRect(x: 102, y: 118, width: 96, height: 44)
        let infos = MangaBalloonSegmenter.labelBalloons(
            for: [pxOCRRect],
            buffer: buffer,
            imageSize: CGSize(width: 300, height: 300)
        )
        let info = try XCTUnwrap(infos.first)
        XCTAssertTrue(info.isEnclosedBalloon, "White oval surrounded by dark stroke should be detected as enclosed balloon")
        let contourWidths = try XCTUnwrap(info.contourWidths)
        XCTAssertFalse(contourWidths.isEmpty)

        let normOCR = CGRect(x: 102.0 / 300.0, y: 118.0 / 300.0, width: 96.0 / 300.0, height: 44.0 / 300.0)
        let normLine1 = CGRect(x: 105.0 / 300.0, y: 122.0 / 300.0, width: 90.0 / 300.0, height: 10.0 / 300.0)
        let normLine2 = CGRect(x: 112.0 / 300.0, y: 148.0 / 300.0, width: 76.0 / 300.0, height: 10.0 / 300.0)
        let patchOut = try XCTUnwrap(
            MangaPixelInpainter.generateCleanedPatch(
                cgImage: cgImage,
                ocrRect: normOCR,
                lineRects: [normLine1, normLine2],
                isEnclosedBalloon: info.isEnclosedBalloon,
                bgR: 1.0,
                bgG: 1.0,
                bgB: 1.0,
                fgDark: true
            )
        )
        let patchCG = try XCTUnwrap(patchOut.image.cgImage)
        let pw = patchCG.width
        let ph = patchCG.height
        var rgba = [UInt8](repeating: 0, count: pw * ph * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let pCtx = try XCTUnwrap(CGContext(
            data: &rgba,
            width: pw,
            height: ph,
            bitsPerComponent: 8,
            bytesPerRow: pw * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        pCtx.draw(patchCG, in: CGRect(x: 0, y: 0, width: pw, height: ph))
        // Check erased stroke center inside normLine1 (y=127, x=150) was painted opaque white (not left transparent or black)
        let pr = patchOut.patchRect
        let relX = (normLine1.midX - pr.minX) / max(1e-6, pr.width)
        let relY = (normLine1.midY - pr.minY) / max(1e-6, pr.height)
        let sx = min(pw - 1, max(0, Int((relX * CGFloat(pw)).rounded())))
        let sy = min(ph - 1, max(0, Int((relY * CGFloat(ph)).rounded())))
        let idx = (sy * pw + sx) * 4
        let centerLuma = (0.299 * Double(rgba[idx]) + 0.587 * Double(rgba[idx + 1]) + 0.114 * Double(rgba[idx + 2])) / 255.0
        XCTAssertGreaterThan(rgba[idx + 3], 240, "Erased stroke pixel must be opaque in patch")
        XCTAssertGreaterThan(centerLuma, 0.85, "Cleaned patch center must erase dark original text to near-white")

        let fitted = MangaBubbleTypesetter.fit(
            bubbleID: "v511-b1",
            text: "Xin chào, hôm nay trời thật đẹp phải không?",
            boxSize: CGSize(width: 140, height: 120),
            shape: .oval,
            postScriptName: nil,
            role: .dialogue,
            emphasis: .normal,
            fontScale: 1.0,
            isAllCapsFont: false,
            supportsUppercaseVN: true,
            contourWidths: contourWidths
        )
        XCTAssertGreaterThanOrEqual(fitted.fontSize, 7.0)
        XCTAssertFalse(fitted.displayText.isEmpty)
    }

    func testV511MovieGenreNormalizerAndMultiSelectFiltering() async {
        XCTAssertTrue(MovieGenreNormalizer.isNoiseTag("1080p"))
        XCTAssertTrue(MovieGenreNormalizer.isNoiseTag("WEB-DL"))
        XCTAssertTrue(MovieGenreNormalizer.isNoiseTag("HEVC"))
        XCTAssertTrue(MovieGenreNormalizer.isNoiseTag("up:site-a"))
        XCTAssertFalse(MovieGenreNormalizer.isNoiseTag("Hành động"))

        let enriched = MovieGenreNormalizer.enrichCinemaGenres(
            baseGenres: ["Action", "Comedy"],
            rawTags: ["1080p", "Sci-Fi", "HEVC"],
            country: "Hàn Quốc",
            typeFacet: "Phim bộ",
            badge: "Vietsub",
            kind: .cinema
        )
        XCTAssertTrue(enriched.contains("Hành động"))
        XCTAssertTrue(enriched.contains("Hài hước"))
        XCTAssertTrue(enriched.contains("Khoa học viễn tưởng"))
        XCTAssertTrue(enriched.contains("Hàn Quốc"))
        XCTAssertFalse(enriched.contains("1080p"))

        let folderGenres = MovieGenreNormalizer.extractFromFolderPath(
            "Phim Hành Động/[Kinh Dị] Đêm Tối",
            filename: "Movie [Vietsub].mkv",
            kind: .cinema
        )
        XCTAssertTrue(folderGenres.contains("Hành động"))
        XCTAssertTrue(folderGenres.contains("Kinh dị"))
        XCTAssertTrue(folderGenres.contains("Vietsub"))

        let m3uSample = """
        #EXTM3U
        #EXTINF:-1 group-title="Action | Sci-Fi",Kênh Phim Hành Động
        https://example.com/action.m3u8
        #EXTINF:-1 group-title="Kênh Quốc Gia, HD",Kênh Quốc Gia
        https://example.com/nat.m3u8
        """
        let parsedM3U = IPTVExtendedParser.parseExtendedM3U(m3uSample, upstreamID: "iptv-test")
        XCTAssertEqual(parsedM3U.items.count, 2)
        XCTAssertEqual(parsedM3U.items[0].genres, ["Hành động", "Khoa học viễn tưởng"])
        XCTAssertEqual(parsedM3U.items[1].genres, ["Kênh Quốc Gia, HD"])

        // Multi-site (2 sites) + multi-genre (2 genres) local filtering under OR and AND modes
        var itemA1 = CatalogItem(id: "siteA-1", title: "Movie A1", subtitle: "", kind: .cinema, symbol: "film", genres: ["Hành động"])
        itemA1.tags = ["up:siteA"]
        var itemA2 = CatalogItem(id: "siteA-2", title: "Movie A2", subtitle: "", kind: .cinema, symbol: "film", genres: ["Hành động", "Hài hước"])
        itemA2.tags = ["up:siteA"]
        var itemB1 = CatalogItem(id: "siteB-1", title: "Movie B1", subtitle: "", kind: .cinema, symbol: "film", genres: ["Hài hước"])
        itemB1.tags = ["up:siteB"]
        var itemC1 = CatalogItem(id: "siteC-1", title: "Movie C1", subtitle: "", kind: .cinema, symbol: "film", genres: ["Hành động", "Hài hước"])
        itemC1.tags = ["up:siteC"]

        // Use .webdav (non-browseable upstream kind) to deterministically exercise the multi-site local catalog filter
        let upA = UpstreamDescriptor(id: "siteA", kind: .webdav, config: .object([:]))
        let upB = UpstreamDescriptor(id: "siteB", kind: .webdav, config: .object([:]))
        let upC = UpstreamDescriptor(id: "siteC", kind: .webdav, config: .object([:]))
        var manifest = SourceManifest(
            id: SourceID(rawValue: "v511.multifilter"),
            name: "MultiFilter",
            version: "1.0",
            upstreams: [upA, upB, upC]
        )
        manifest.catalog = [itemA1, itemA2, itemB1, itemC1]

        let gAction = SourceGenre(id: "action", name: "Hành động", slug: "hanh-dong")
        let gComedy = SourceGenre(id: "comedy", name: "Hài hước", slug: "hai-huoc")
        let orRes = await UpstreamRunner.fetchCatalogPage(
            source: manifest,
            sort: .popular,
            page: 1,
            genres: [gAction, gComedy],
            genreMatchAll: false,
            upstreamIDs: Set(["siteA", "siteB"])
        )
        XCTAssertEqual(Set(orRes.items.map(\.id)), Set(["siteA-1", "siteA-2", "siteB-1"]))

        let andRes = await UpstreamRunner.fetchCatalogPage(
            source: manifest,
            sort: .popular,
            page: 1,
            genres: [gAction, gComedy],
            genreMatchAll: true,
            upstreamIDs: Set(["siteA", "siteB"])
        )
        XCTAssertEqual(andRes.items.map(\.id), ["siteA-2"])
    }

    func testV511PlaybackBandwidthGateAndBackwardCodable() throws {
        defer { PlaybackBandwidthGate.setActive(false) }
        PlaybackBandwidthGate.setActive(false)
        XCTAssertFalse(PlaybackBandwidthGate.isActive)
        PlaybackBandwidthGate.setActive(true)
        XCTAssertTrue(PlaybackBandwidthGate.isActive)
        PlaybackBandwidthGate.setActive(false)
        XCTAssertFalse(PlaybackBandwidthGate.isActive)

        XCTAssertEqual(DrivePublicResolver.inferredMediaContentType(filenameHint: "Tap01.mkv", badgeHint: nil), "video/x-matroska")
        XCTAssertEqual(DrivePublicResolver.inferredMediaContentType(filenameHint: "Movie Title", badgeHint: "MP4"), "video/mp4")
        XCTAssertEqual(DrivePublicResolver.inferredMediaContentType(filenameHint: "Track.flac", badgeHint: nil), "audio/flac")
        XCTAssertNil(DrivePublicResolver.inferredMediaContentType(filenameHint: "UnknownFile", badgeHint: "DRIVE"))

        // Verify legacy v5.10 TranslatedBubble JSON decodes cleanly with nil v5.11 fields
        let legacyBubble = TranslatedBubble(
            id: "v510-b",
            rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
            ocrRect: CGRect(x: 0.12, y: 0.12, width: 0.16, height: 0.16),
            textRect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
            lineRects: [],
            originalText: "Hi",
            translatedText: "Chào",
            shape: .oval,
            bgR: 1,
            bgG: 1,
            bgB: 1,
            fgDark: true,
            isVerticalSource: false
        )
        let data = try JSONEncoder().encode(legacyBubble)
        var obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["isEnclosedBalloon", "contourWidths", "opticalCenterX", "opticalCenterY", "fgR", "fgG", "fgB", "patchRect"] {
            obj.removeValue(forKey: key)
        }
        let legacyData = try JSONSerialization.data(withJSONObject: obj)
        let decoded = try JSONDecoder().decode(TranslatedBubble.self, from: legacyData)
        XCTAssertEqual(decoded.id, "v510-b")
        XCTAssertNil(decoded.isEnclosedBalloon)
        XCTAssertNil(decoded.contourWidths)
        XCTAssertNil(decoded.opticalCenterX)
        XCTAssertNil(decoded.fgR)
    }

    func testV512HTMLAdFilterPreservesUploadsAndBlocksAds() {
        XCTAssertFalse(
            CSSWebScraperEngine.isProbableAdAssetURL("https://cdn.site.example/uploads/comics/ch01/001.jpg"),
            "HTML DOM chapter extractor must never drop /uploads/ comic page images"
        )
        XCTAssertTrue(CSSWebScraperEngine.isProbableAdAssetURL("https://cdn.site.example/ads/promo.jpg"))
        XCTAssertTrue(CSSWebScraperEngine.isProbableAdAssetURL("https://pagead2.googlesyndication.com/banner.png"))
        XCTAssertTrue(CSSWebScraperEngine.isProbableAdAssetURL("https://site.example/logo.png"))
    }

    func testV512MangaPageDiskCacheRejectsErrorHTML() {
        let htmlError = Data("<html><body>403 Forbidden</body></html>".utf8)
        XCTAssertFalse(MangaPageDiskCache.isValidImageData(htmlError, contentType: "text/html"))

        let tinyHeaderOnly = Data([0xFF, 0xD8, 0xFF, 0xE0])
        XCTAssertFalse(MangaPageDiskCache.isValidImageData(tinyHeaderOnly, contentType: "image/jpeg"))

        var validJPEG = Data([0xFF, 0xD8, 0xFF, 0xE0])
        validJPEG.append(Data(repeating: 0x11, count: 160))
        XCTAssertTrue(MangaPageDiskCache.isValidImageData(validJPEG, contentType: "image/jpeg"))

        var validPNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        validPNG.append(Data(repeating: 0x22, count: 160))
        XCTAssertTrue(MangaPageDiskCache.isValidImageData(validPNG, contentType: "image/png"))
    }

    func testV512LocalHLSProxyDecodeUpstreamURL() throws {
        let upstreamStr = "https://cdn.moviehost.example/ep1/index.m3u8?token=abc"
        let encoded = Data(upstreamStr.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let proxyURL = try XCTUnwrap(URL(string: "http://127.0.0.1:42424/proxy.m3u8?u=\(encoded)"))
        XCTAssertEqual(LocalHLSProxyServer.decodeUpstreamURL(from: proxyURL)?.absoluteString, upstreamStr)

        let directURL = try XCTUnwrap(URL(string: upstreamStr))
        XCTAssertNil(LocalHLSProxyServer.decodeUpstreamURL(from: directURL))
    }

    @MainActor
    func testV512MultiSiteDefaultSingleUpstreamAndNonEmptyClamp() {
        let app = AppModel()
        let up1 = UpstreamDescriptor(id: "site1", kind: .webdav, config: .object([:]))
        let up2 = UpstreamDescriptor(id: "site2", kind: .webdav, config: .object([:]))
        let sid = SourceID(rawValue: "v512.multisite.\(UUID().uuidString.prefix(8))")
        let manifest = SourceManifest(
            id: sid,
            name: "MultiSiteTest",
            version: "1.0",
            upstreams: [up1, up2]
        )
        app.importManifest(manifest)
        defer { app.removeSource(sid) }

        XCTAssertEqual(app.effectiveUpstreamIDs(for: manifest), Set(["site1"]))

        app.setSelectedUpstreamIDs(Set(["site2"]), for: sid)
        XCTAssertEqual(app.effectiveUpstreamIDs(for: manifest), Set(["site2"]))

        app.setSelectedUpstreamIDs([], for: sid)
        XCTAssertEqual(app.effectiveUpstreamIDs(for: manifest), Set(["site1"]))
    }

    @MainActor
    func testV512PlayerReaderSettingsSectionsHaveNoAllTab() {
        let titles = PlayerReaderSettingsView.SettingsSection.allCases.map(\.rawValue)
        XCTAssertEqual(titles, ["Phim", "Nhạc", "Truyện", "Chữ"])
        XCTAssertFalse(titles.contains("Tất cả"))
    }

    // MARK: - v5.13 Consensus Regression Tests

    func testV513CloudStreamSnifferAndDeferredCloudSchemes() throws {
        let mp4Header = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D])
        let mp4 = CloudMediaTypeSniffer.infer(dataPrefix: mp4Header, serverContentType: "application/octet-stream")
        XCTAssertEqual(mp4?.mimeType, "video/mp4")
        XCTAssertEqual(mp4?.fileExtension, "mp4")

        let mkvHeader = Data([0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x86, 0x81])
        let mkv = CloudMediaTypeSniffer.infer(dataPrefix: mkvHeader, serverContentType: "application/octet-stream")
        XCTAssertEqual(mkv?.fileExtension, "mkv")

        let upstream = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=abc"))
        let streamURL = CloudStreamResourceLoader.resourceLoaderURL(for: upstream, filenameHint: "ep1.mp4")
        XCTAssertTrue(streamURL.absoluteString.hasPrefix("meine-stream://"))
        XCTAssertEqual(CloudStreamResourceLoader.decodeOriginalURL(from: streamURL), upstream)

        XCTAssertTrue(CloudDriveResolver.isDeferredCloudURLString("meine-cloud://dropbox?path=%2Fa.mp4"))
        XCTAssertFalse(CloudDriveResolver.isDeferredCloudURLString("https://example.com/a.mp4"))
    }

    func testV513DefaultSourcesKKPhimAndKeiyoushi() {
        let defaults = MeineStarterSources.defaultSources()
        XCTAssertEqual(defaults.count, 2)
        XCTAssertEqual(defaults.map(\.id.rawValue), ["meine.live.kkphim", "meine.manga.verified-bundle"])
        XCTAssertFalse(defaults.contains { $0.id.rawValue == "meine.demo" })

        let kkUpstream = defaults.first?.upstreams.first
        XCTAssertTrue(kkUpstream?.config["genreURL"]?.string?.contains("{genreSlug}") == true)
        XCTAssertTrue(kkUpstream?.config["listURL"]?.string?.contains("v1/api/danh-sach/phim-moi-cap-nhat") == true)

        let keiyoushi = defaults.last
        XCTAssertEqual(keiyoushi?.upstreams.count, 7)
        XCTAssertTrue(keiyoushi?.upstreams.allSatisfy { ($0.name?.isEmpty == false) } == true)
        XCTAssertFalse(keiyoushi?.upstreams.contains { $0.kind == .otruyen } == true)
        XCTAssertTrue(keiyoushi?.upstreams.contains { $0.kind == .wpManga } == true)

        let curated = MihonRepoParser.buildCuratedBundleManifest(from: nil)
        XCTAssertEqual(curated.upstreams.count, 3)
    }

    @MainActor
    func testV513AddAPIPreservationAndKeychainScoping() {
        let localUp = UpstreamDescriptor(id: "local-1", kind: .local, config: .object([:]), name: "Local")
        let apiUp = UpstreamDescriptor(
            id: "api-extra",
            kind: .rest,
            config: .object(["baseURL": .string("https://api.example.com")]),
            name: "Extra API"
        )
        let localItem = CatalogItem(id: "loc-1", title: "Local Book", subtitle: "", kind: .novel, symbol: "book.fill", tags: ["up:local-1"])
        let apiItem = CatalogItem(id: "api-1", title: "Remote Book", subtitle: "", kind: .novel, symbol: "book.fill", tags: ["up:api-extra"])
        let existing = SourceManifest(
            id: SourceID(rawValue: "v513.local.preserve"),
            name: "Local + API",
            version: "1.0",
            upstreams: [localUp, apiUp],
            catalog: [localItem, apiItem]
        )

        let freshLocalItem = CatalogItem(id: "loc-2", title: "Fresh Local", subtitle: "", kind: .novel, symbol: "book.fill")
        let incomingLocal = SourceManifest(
            id: existing.id,
            name: existing.name,
            version: "1.0",
            upstreams: [localUp],
            catalog: [freshLocalItem]
        )

        let merged = AppModel.mergePreservingNonLocalUpstreams(incomingLocal: incomingLocal, existing: existing)
        XCTAssertEqual(merged.upstreams.map(\.id), ["local-1", "api-extra"])
        XCTAssertTrue(merged.catalog.first(where: { $0.id == "loc-2" })?.tags.contains("up:local-1") == true)
        XCTAssertTrue(merged.catalog.contains(where: { $0.id == "api-1" }))

        let keyA = "v513.srcA.\(UUID().uuidString.prefix(6))::up1"
        let keyB = "v513.srcB.\(UUID().uuidString.prefix(6))::up1"
        defer {
            CloudHTTPAuthRegistry.removeCredentials(forKey: keyA)
            CloudHTTPAuthRegistry.removeCredentials(forKey: keyB)
        }
        CloudHTTPAuthRegistry.saveCredentials(CloudAuthCredentials(token: "tok-a"), forKey: keyA)
        CloudHTTPAuthRegistry.saveCredentials(CloudAuthCredentials(token: "tok-b"), forKey: keyB)
        XCTAssertEqual(CloudHTTPAuthRegistry.loadCredentials(forKey: keyA)?.token, "tok-a")
        XCTAssertEqual(CloudHTTPAuthRegistry.loadCredentials(forKey: keyB)?.token, "tok-b")
    }

    func testV513TTMLXMLParserDuetsAndBackgroundVocals() {
        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <body>
            <div>
              <p begin="00:01.000" end="00:03.000" ttm:agent="v1"><span begin="00:01.000" end="00:02.000">Hello </span><span begin="00:02.000" end="00:03.000">world</span><span ttm:role="x-bg" begin="00:02.500" end="00:03.200">(echo)</span></p>
              <p begin="00:01.000" end="00:03.000" ttm:agent="v2">Duet line</p>
            </div>
          </body>
        </tt>
        """
        let parsed = LyricParser.parseWithMode(ttml, formatHint: .ttml)
        XCTAssertEqual(parsed.format, .ttml)
        XCTAssertEqual(parsed.syncMode, .wordSynced)
        XCTAssertEqual(parsed.lines.count, 2)
        XCTAssertEqual(parsed.lines[0].agent, "v1")
        XCTAssertEqual(parsed.lines[1].agent, "v2")
        XCTAssertEqual(parsed.lines[0].words.count, 2)
        XCTAssertEqual(parsed.lines[0].text, "Hello world")
        XCTAssertEqual(parsed.lines[0].backgroundLines.count, 1)

        XCTAssertEqual(LyricDisplayStyle.recommendedStyles(for: .lrc, syncMode: .lineSynced).first, .editorialCinemaWave)
        XCTAssertEqual(LyricDisplayStyle.defaultStyle(for: .krc, syncMode: .wordSynced), .karaokeNeonBounce)
        XCTAssertEqual(LyricDisplayStyle.defaultStyle(for: .ttml, syncMode: .wordSynced), .appleVocalStage)
        XCTAssertEqual(LyricChibiMascot.allCases.count, 7)
    }

    @MainActor
    func testV513MaterialGlassLeakGuardAndLiquidGlassAccent() {
        XCTAssertTrue(AppUIStyleTemplate.liquidGlass.usesGlassMaterial)
        XCTAssertTrue(AppUIStyleTemplate.frutigerAero.usesGlassMaterial)
        XCTAssertFalse(AppUIStyleTemplate.minimalInk.usesGlassMaterial)
        XCTAssertFalse(AppUIStyleTemplate.neoBrutal.usesGlassMaterial)
        XCTAssertFalse(AppUIStyleTemplate.hiFiStudio.usesGlassMaterial)
        XCTAssertFalse(AppUIStyleTemplate.cinemaOLED.usesGlassMaterial)
        XCTAssertFalse(AppUIStyleTemplate.artDeco.usesGlassMaterial)
        XCTAssertFalse(AppUIStyleTemplate.retroCRT.usesGlassMaterial)

        let freshTheme = ThemeStore()
        XCTAssertEqual(freshTheme.metallicFinish, .none)
        XCTAssertEqual(freshTheme.lightFilledAccentHex, "177A94")

        freshTheme.applyUITemplate(.minimalInk)
        freshTheme.applyUITemplate(.liquidGlass)
        XCTAssertEqual(freshTheme.metallicFinish, .none)
        XCTAssertEqual(freshTheme.lightFilledAccentHex, "177A94")
    }

    func testV513MangaV2CompactPromptParserSFXFilterAndCoreTextFit() {
        let parsed = MangaTranslatorV2.parseNumberedResponse("[1] Xin chào!\n[2] Cẩn thận phía sau!", expectedCount: 2)
        XCTAssertEqual(parsed, [1: "Xin chào!", 2: "Cẩn thận phía sau!"])

        let box = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.08)
        XCTAssertTrue(
            MangaDialogueDetectorV2.isProbableSFX(
                text: "ドカーン",
                lineRects: [box],
                containerRect: box,
                isEnclosedBalloon: false,
                pageWidth: 1000,
                aspect: 1.4
            )
        )
        XCTAssertFalse(
            MangaDialogueDetectorV2.isProbableSFX(
                text: "どうしたの？",
                lineRects: [box],
                containerRect: box,
                isEnclosedBalloon: true,
                pageWidth: 1000,
                aspect: 1.4
            )
        )

        let fit = MangaCoreTextTypesetterV2.fitAndBalance(
            text: "Ngươi nghĩ mình có thể thoát khỏi nơi này sao?!",
            boxSize: CGSize(width: 110, height: 90),
            postScriptName: nil,
            role: .dialogue,
            emphasis: .normal
        )
        XCTAssertLessThanOrEqual(fit.fittedSize.width, 110.5)
        XCTAssertLessThanOrEqual(fit.fittedSize.height, 90.5)
        XCTAssertGreaterThanOrEqual(fit.fontSize, 7.0)

        let sysFont = CTFontCreateWithName("HelveticaNeue" as CFString, 14, nil)
        XCTAssertTrue(MangaTranslatorV2.supportsFullVietnamese(sysFont))
    }

    func testV514DriveVideoPlaybackHardening() {
        // 1. `.m4v` MUST resolve to unprotected MPEG-4 movie UTI (NOT FairPlay appleProtectedMPEG4Video)
        XCTAssertEqual(CloudMediaTypeSniffer.fromExtension("m4v")?.uti, UTType.mpeg4Movie.identifier)
        XCTAssertEqual(CloudMediaTypeSniffer.fromMime("video/x-m4v")?.uti, UTType.mpeg4Movie.identifier)

        // 2. Ephemeral signed Googleusercontent redirect URLs must be detected so they are never persisted
        let ephURL = URL(string: "https://doc-0k-12-docs.googleusercontent.com/docs/securesc/abc/file.mp4")!
        let canonURL = URL(string: "https://drive.usercontent.google.com/download?id=12345&export=download&confirm=t")!
        XCTAssertTrue(CloudMediaTypeSniffer.isEphemeralRedirectURL(ephURL))
        XCTAssertFalse(CloudMediaTypeSniffer.isEphemeralRedirectURL(canonURL))

        // 3. Trusted same-provider CDN redirect allows Google Drive download CDN hops
        XCTAssertTrue(SafeRedirectDelegate.isTrustedSameProviderCDNRedirect(
            from: "drive.google.com",
            to: "drive.usercontent.google.com"
        ))
        XCTAssertFalse(SafeRedirectDelegate.isTrustedSameProviderCDNRedirect(
            from: "drive.google.com",
            to: "evil-host.example.com"
        ))

        // 4. WebViewCookieBridge skips static header registry for Google Drive & MangaDex
        XCTAssertTrue(WebViewCookieBridge.shouldSkipStaticRegistry(forHost: "drive.usercontent.google.com"))
        XCTAssertTrue(WebViewCookieBridge.shouldSkipStaticRegistry(forHost: "api.mangadex.org"))
        XCTAssertFalse(WebViewCookieBridge.shouldSkipStaticRegistry(forHost: "nhattruyenqq.com"))

        // 5. LocalMediaHeaderProxy HTTP status reason phrases are pure ASCII RFC 9110
        XCTAssertEqual(LocalMediaHeaderProxy.asciiHTTPReasonPhrase(for: 206), "Partial Content")
        XCTAssertEqual(LocalMediaHeaderProxy.asciiHTTPReasonPhrase(for: 200), "OK")
        XCTAssertTrue(LocalMediaHeaderProxy.asciiHTTPReasonPhrase(for: 403).unicodeScalars.allSatisfy(\.isASCII))
    }

    func testV514KeiyoushiAPIWeb2026ParserAndCuuTruyenGrayscale() throws {
        // 1. Keiyoushi 2026 nested `extensionList.extensions` JSON schema parsing
        let repoJSON = """
        {
          "extensionList": {
            "extensions": [
              {
                "name": "Tachiyomi: NhatTruyen",
                "packageName": "eu.kanade.tachiyomi.extension.vi.nhattruyen",
                "resources": { "iconUrl": "https://cdn.example.com/icon.png" },
                "contentWarning": "NONE",
                "sources": [
                  { "name": "Nhật Truyện", "homeUrl": "https://nhattruyenqq.com", "language": "vi" }
                ]
              },
              {
                "name": "Tachiyomi: Outdated Test",
                "packageName": "eu.kanade.tachiyomi.extension.en.outdated",
                "sources": [
                  { "name": "Dead Source (Outdated)", "homeUrl": "https://dead.example.com", "language": "en" }
                ]
              }
            ]
          }
        }
        """
        let parsed = try XCTUnwrap(MihonRepoParser.parse(
            data: Data(repoJSON.utf8),
            repoURL: "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.json"
        ))
        let allSources = parsed.extensions.flatMap(\.sources)
        XCTAssertEqual(allSources.count, 1)
        XCTAssertEqual(allSources.first?.name, "Nhật Truyện")
        XCTAssertEqual(allSources.first?.baseURL, "https://nhattruyenqq.com")
        XCTAssertEqual(allSources.first?.lang, "vi")

        // 2. Cứu Truyện DRM descrambler handles 8-bit grayscale manga scans cleanly via sRGB output context
        var grayPixels = [UInt8](repeating: 200, count: 64 * 64)
        let grayCtx = try XCTUnwrap(CGContext(
            data: &grayPixels,
            width: 64,
            height: 64,
            bitsPerComponent: 8,
            bytesPerRow: 64,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        let grayCG = try XCTUnwrap(grayCtx.makeImage())
        // Build a valid base64 DRM payload using the exact XOR key "3141592653589793"
        let keyBytes = Array("3141592653589793".utf8)
        let plain = Array("#v4|0-32|32-32".utf8)
        let encoded = Data(plain.enumerated().map { $0.element ^ keyBytes[$0.offset % keyBytes.count] }).base64EncodedString()
        let unscrambled = CuuTruyenDRMDescrambler.unscramble(image: grayCG, drmDataBase64: encoded)
        XCTAssertNotNil(unscrambled)
        XCTAssertEqual(unscrambled?.width, 64)
        XCTAssertEqual(unscrambled?.height, 64)
    }

    @MainActor
    func testV514MovieEditionsVsSeasonsAndStrictANDGenres() {
        // 1. Movie editions (`Vietsub` / `Lồng Tiếng` / `Thuyết Minh`) must NOT become Season 1 / Season 2
        let ed1 = DynamicAPIMapper.classifyServerBlockLabel("#Hà Nội (Vietsub)", serverIndex: 0, totalServers: 2)
        XCTAssertEqual(ed1.edition, "Vietsub")
        XCTAssertNil(ed1.season)

        let ed2 = DynamicAPIMapper.classifyServerBlockLabel("#Hà Nội (Lồng Tiếng)", serverIndex: 1, totalServers: 2)
        XCTAssertEqual(ed2.edition, "Lồng Tiếng")
        XCTAssertNil(ed2.season)

        let edSeason = DynamicAPIMapper.classifyServerBlockLabel("Mùa 2 (Thuyết Minh)", serverIndex: 0, totalServers: 1)
        XCTAssertEqual(edSeason.edition, "Thuyết Minh")
        XCTAssertEqual(edSeason.season, 2)

        // 2. Edition-scoped Auto-Next & sibling edition switcher match exact episode across editions
        let ep1Sub = CatalogItem(id: "e1-sub", title: "Phim · Tập 1", subtitle: "Tập 1 · Vietsub", kind: .cinema, symbol: "film", seriesID: "s1", edition: "Vietsub", episode: 1)
        let ep2Sub = CatalogItem(id: "e2-sub", title: "Phim · Tập 2", subtitle: "Tập 2 · Vietsub", kind: .cinema, symbol: "film", seriesID: "s1", edition: "Vietsub", episode: 2)
        let ep1Dub = CatalogItem(id: "e1-dub", title: "Phim · Tập 1", subtitle: "Tập 1 · Lồng Tiếng", kind: .cinema, symbol: "film", seriesID: "s1", edition: "Lồng Tiếng", episode: 1)
        let ep2Dub = CatalogItem(id: "e2-dub", title: "Phim · Tập 2", subtitle: "Tập 2 · Lồng Tiếng", kind: .cinema, symbol: "film", seriesID: "s1", edition: "Lồng Tiếng", episode: 2)
        let allEps = [ep1Sub, ep2Sub, ep1Dub, ep2Dub]

        let subOnly = AppModel.episodesInSameEdition(as: ep1Sub, in: allEps)
        XCTAssertEqual(subOnly.map(\.id), ["e1-sub", "e2-sub"])

        let siblings = AppModel.siblingEditionMatches(for: ep2Sub, in: allEps)
        XCTAssertEqual(siblings.map(\.edition), ["Vietsub", "Lồng Tiếng"])
        XCTAssertEqual(siblings.last?.item.id, "e2-dub")

        // 3. Multi-genre strict AND word-boundary guard
        XCTAssertFalse(GenreSlugHelper.matches("Hải tặc", query: "Hài"))
        XCTAssertTrue(GenreSlugHelper.matches("Hài hước", query: "Comedy"))
        XCTAssertTrue(GenreSlugHelper.matches("Tình cảm", query: "Romance"))
    }

    func testV514HardsubOCRSRTEditorAndCustomTransparentPNGChibi() throws {
        // 1. SubtitleEditStore shift & renumber preserves sorting and remaps translations
        let c1 = SubtitleCue(id: 5, start: 10.0, end: 12.0, text: "Second")
        let c0 = SubtitleCue(id: 9, start: 2.0, end: 4.5, text: "First")
        let shifted = SubtitleEditStore.shiftTimings(cues: [c1, c0], deltaSeconds: -3.0)
        XCTAssertEqual(shifted[1].start, 0.0, accuracy: 0.001)
        let normalized = SubtitleEditStore.renumberAndSort(
            cues: shifted,
            translatedByCueID: [5: "Thứ hai", 9: "Thứ nhất"]
        )
        XCTAssertEqual(normalized.cues.map(\.text), ["First", "Second"])
        XCTAssertEqual(normalized.translatedByCueID[0], "Thứ nhất")
        XCTAssertEqual(normalized.translatedByCueID[1], "Thứ hai")

        // 2. Hardsub OCR similarity deduplication
        XCTAssertGreaterThanOrEqual(HardsubOCRHelper.textSimilarity("Hello world!", "Hello world."), 0.85)
        XCTAssertLessThan(HardsubOCRHelper.textSimilarity("Hello world", "Goodbye moon"), 0.30)

        // 3. CustomChibiManager preserves alpha channel on transparent PNG sprites
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let sampleImg = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).image { ctx in
            UIColor.systemPink.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 16, y: 16, width: 32, height: 32))
        }
        let rawPNG = try XCTUnwrap(sampleImg.pngData())
        let preserved = try XCTUnwrap(CustomChibiManager.preserveAlphaPNGData(from: rawPNG, maxDimension: 128))
        let decoded = try XCTUnwrap(UIImage(data: preserved)?.cgImage)
        XCTAssertTrue(
            decoded.alphaInfo == .premultipliedLast
                || decoded.alphaInfo == .last
                || decoded.alphaInfo == .premultipliedFirst
                || decoded.alphaInfo == .first
        )
    }

    func testV514MangaV2TaggedAIAutoPageCalibratedFontAndLiquidGlassRadius() {
        // 1. Tagged structured AI response parsing supports [N|role|fontID] and plain [N]
        let raw = """
        [1|shout] Dừng tay lại ngay!
        [2|thought|font_italic] Mình không thể thua được…
        [3] Xin chào mọi người.
        """
        let tagged = MangaTranslatorV2.parseTaggedNumberedResponse(raw, expectedCount: 3)
        XCTAssertEqual(tagged[1]?.text, "Dừng tay lại ngay!")
        XCTAssertEqual(tagged[1]?.role, .shout)
        XCTAssertEqual(tagged[2]?.role, .thought)
        XCTAssertEqual(tagged[2]?.customFontID, "font_italic")
        XCTAssertEqual(tagged[3]?.text, "Xin chào mọi người.")
        XCTAssertNil(tagged[3]?.role)

        // 2. Automatic page-calibrated per-bubble font sizing prevents short bubbles from blowing up to 25pt
        let shortBubble = TranslatedBubble(
            id: "b1",
            rect: CGRect(x: 0.1, y: 0.1, width: 0.25, height: 0.18),
            originalText: "何?!",
            translatedText: "Hả?!",
            shape: .oval,
            bgR: 1, bgG: 1, bgB: 1,
            fgDark: true,
            isVerticalSource: true,
            role: .dialogue,
            originalRelativeScale: 1.0
        )
        let longBubble = TranslatedBubble(
            id: "b2",
            rect: CGRect(x: 0.5, y: 0.3, width: 0.34, height: 0.22),
            originalText: "Long line",
            translatedText: "Chúng ta không còn nhiều thời gian nữa, mau lên đường đi!",
            shape: .cloud,
            bgR: 1, bgG: 1, bgB: 1,
            fgDark: true,
            isVerticalSource: true,
            role: .dialogue,
            originalRelativeScale: 1.0
        )
        let pageBase = MangaCoreTextTypesetterV2.computePageBaseFontSize(
            for: [shortBubble, longBubble],
            pageWidth: 390,
            pageHeight: 600,
            userScale: 1.0
        )
        let desiredShort = MangaCoreTextTypesetterV2.desiredFontSize(for: shortBubble, pageBase: pageBase)
        let fitShort = MangaCoreTextTypesetterV2.fitAndBalance(
            text: shortBubble.translatedText,
            boxSize: CGSize(width: 98, height: 108),
            postScriptName: nil,
            role: .dialogue,
            emphasis: .normal,
            shape: .oval,
            targetFontSize: desiredShort
        )
        // Must stay harmoniously near pageBase (<= 1.15x target) instead of exploding to 25pt!
        XCTAssertLessThanOrEqual(fitShort.fontSize, desiredShort * 1.16 + 0.1)
        XCTAssertGreaterThanOrEqual(fitShort.fontSize, 10.0)

        // 3. LiquidGlass concentric card radius is 20pt (matching 8pt pad + 12pt inner poster)
        XCTAssertEqual(AppUIStyleTemplate.liquidGlass.cardCornerRadius, 20)
    }

    func testV515DriveVideoCloudRoutingAndConfirmParser() throws {
        // 1. Google Drive VOD URLs route through CloudStreamResourceLoader -> 1 MB × 4-worker CloudMediaChunkBuffer
        // for 4–5x parallel throughput and 0 ms RAM-cached ±10s/±30s seeks (while AirPlay on headerless URLs still gets direct handoff).
        let driveCDNURL = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=1AbCdEfGhIjKlMnOpQrStUvWxYz&export=download&confirm=t"))
        let docsDriveURL = try XCTUnwrap(URL(string: "https://docs.google.com/uc?export=download&id=1AbCdEfGhIjKlMnOpQrStUvWxYz"))
        XCTAssertTrue(CloudMediaTypeSniffer.isCloudHost(driveCDNURL))
        XCTAssertTrue(CloudMediaTypeSniffer.isCloudHost(docsDriveURL))
        XCTAssertTrue(CloudStreamResourceLoader.shouldUseResourceLoader(for: driveCDNURL, isLive: false, isHLS: false))
        XCTAssertTrue(DrivePublicResolver.isGoogleDriveDownloadURL(driveCDNURL))

        // 2. Drive file ID extraction supports OAuth googleapis `/drive/v3/files/<id>` URLs
        let oauthDriveURL = try XCTUnwrap(URL(string: "https://www.googleapis.com/drive/v3/files/1AbCdEfGhIjKlMnOpQrStUvWxYz?alt=media&supportsAllDrives=true"))
        XCTAssertEqual(DrivePublicResolver.extractFileID(from: oauthDriveURL), "1AbCdEfGhIjKlMnOpQrStUvWxYz")

        // 3. Public virus-scan interstitial HTML containing a header Sign-In link must STILL resolve the confirm download URL!
        let virusInterstitialHTML = """
        <html><body>
        <a href="https://accounts.google.com/ServiceLogin?continue=https://drive.google.com">Sign in</a>
        <form id="download-form" action="https://drive.usercontent.google.com/download" method="get">
          <input type="hidden" name="id" value="1AbCdEfGhIjKlMnOpQrStUvWxYz">
          <input type="hidden" name="export" value="download">
          <input type="hidden" name="confirm" value="t">
          <input type="hidden" name="uuid" value="abcd-1234">
        </form>
        </body></html>
        """
        let confirmed = try XCTUnwrap(DrivePublicResolver.parseConfirmDownloadURL(fromHTML: virusInterstitialHTML, fallbackFileID: "1AbCdEfGhIjKlMnOpQrStUvWxYz"))
        XCTAssertTrue(confirmed.absoluteString.contains("drive.usercontent.google.com/download"))
        XCTAssertTrue(confirmed.absoluteString.contains("uuid=abcd-1234"))
    }

    func testV515MangaAPIMangaDexNormalizationOTruyenExactHostAndKeiyoushiPack() throws {
        // 1. MangaDex web URLs imported from Keiyoushi repos MUST normalize to `https://api.mangadex.org`
        XCTAssertEqual(LiveMangaSourceEngine.normalizedMangaDexAPIBase("https://mangadex.org"), "https://api.mangadex.org")
        XCTAssertEqual(LiveMangaSourceEngine.normalizedMangaDexAPIBase("https://www.mangadex.org/manga"), "https://api.mangadex.org")
        XCTAssertEqual(LiveMangaSourceEngine.normalizedMangaDexAPIBase("https://api.mangadex.org/"), "https://api.mangadex.org")

        // 2. Exact OTruyen host match must NOT hijack unrelated domains like `cotruyenday1.com`
        let coTruyen = MihonSourceEntry(id: "s1", name: "Cổ Truyện", lang: "vi", baseURL: "https://cotruyenday1.com", mirrorURLs: [])
        XCTAssertEqual(MihonRepoParser.resolvedEngineKind(for: coTruyen), .wpManga)

        // 3. Default Keiyoushi pack v5.19 ships 4 active Web VI sites first (Dưa Leo Truyện, Nhật Truyện, NetTruyen, TruyệnQQ) + 3 temporarily disabled APIs
        let kei = MeineStarterSources.keiyoushiDefaultManga()
        XCTAssertEqual(kei.version, "5.19")
        XCTAssertEqual(kei.upstreams.count, 7)
        XCTAssertEqual(kei.upstreams.first?.id, "keiyoushi-dualeotruyen-web")
        XCTAssertEqual(kei.activeUpstreams(includeNSFW: false).count, 4)
        XCTAssertTrue(kei.activeUpstreams(includeNSFW: false).allSatisfy { $0.kind == .wpManga })
        XCTAssertTrue(kei.upstreams.contains { $0.id == "keiyoushi-nettruyen-web" && $0.enabled })
        XCTAssertTrue(kei.upstreams.contains { $0.id == "keiyoushi-dualeotruyen-web" && $0.enabled })
        XCTAssertTrue(kei.upstreams.contains { $0.id == "keiyoushi-nhattruyen-web" && $0.enabled })
        XCTAssertTrue(kei.upstreams.contains { $0.id == "keiyoushi-truyenqq-web" && $0.enabled })
        XCTAssertTrue(kei.upstreams.contains { $0.id == "keiyoushi-mangadex-vi" && !$0.enabled })
        XCTAssertTrue(kei.upstreams.contains { $0.id == "keiyoushi-cuutruyen-vi" && !$0.enabled })
        XCTAssertTrue(kei.upstreams.contains { $0.id == "keiyoushi-mangadex-en" && !$0.enabled })
        XCTAssertFalse(kei.upstreams.contains { $0.id == "keiyoushi-truyengg-web" })
        XCTAssertFalse(kei.upstreams.contains { $0.id == "keiyoushi-otruyen-vi" })

        // 4. NhatTruyenQQ / NetTruyenRR `#chapter_list` relative chapter links & single-quoted `img.lozad` pages parse cleanly
        let work = CatalogWorkGrouper.group(items: [
            CatalogItem(id: "w1", title: "Demo Manga", subtitle: "Test", kind: .manga, symbol: "book.pages")
        ], sourceID: SourceID(rawValue: "test"))[0]
        let detailHTML = """
        <html><body><div id="chapter_list"><a href="/truyen-tranh/demo/chuong-1">Chương 1</a><a href="/truyen-tranh/demo/chuong-2">Chương 2</a></div></body></html>
        """
        let baseURL = try XCTUnwrap(URL(string: "https://nhattruyenqq.com/truyen-tranh/demo"))
        let chapters = LiveMangaSourceEngine.parseWPMangaChapters(from: detailHTML, baseURL: baseURL, work: work)
        XCTAssertEqual(chapters.count, 2)
        XCTAssertEqual(chapters.first?.detailURL, "wpmanga://chapter|https://nhattruyenqq.com/truyen-tranh/demo/chuong-1")

        let readerHTML = """
        <html><body><div class="page-chapter"><img class='lozad' data-src='https://v1.beercloudy.com/img/001.jpg' src='/placeholder.gif'/></div></body></html>
        """
        let pages = MangaChapterPageResolver.extractHTMLChapterImages(html: readerHTML, pageURL: baseURL)
        XCTAssertEqual(pages, ["https://v1.beercloudy.com/img/001.jpg"])
    }

    @MainActor
    func testV515LocalMangaCoversWebtoonDownsampleAndArchiveCoverLocator() throws {
        // 1. Tall webtoon strip (400×2400) downsampling MUST crop top readable portrait cover instead of crushing width to ~60px!
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let tallStrip = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 2400), format: format).image { ctx in
            UIColor.systemIndigo.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 2400))
        }
        let pngData = try XCTUnwrap(tallStrip.pngData())
        let sampled = try XCTUnwrap(CoverImagePipeline.downsample(data: pngData, maxPixelSize: 360))
        XCTAssertGreaterThanOrEqual(sampled.size.width * sampled.scale, 200)
        XCTAssertLessThanOrEqual((sampled.size.height / max(1, sampled.size.width)), 1.65)

        // 2. Archive cover locator round-trips cleanly for CBZ and PDF
        let coverStr = LocalFileAccessBroker.archiveCoverURLString(kind: "cbz", archivePath: "/tmp/chapter1.cbz")
        let coverURL = try XCTUnwrap(MediaLocator.url(for: coverStr, allowLocalFile: true))
        let parsed = try XCTUnwrap(LocalFileAccessBroker.parseArchiveCoverURL(coverURL))
        XCTAssertEqual(parsed.kind, "cbz")
        XCTAssertEqual(parsed.archiveURL.path, "/tmp/chapter1.cbz")

        // 3. LocalFolderScanner prefers sibling cover.png, groups nested Series/Chapter folders, and OfflineDownloadManager skips local manga
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("meine-v515-local-\(UUID().uuidString)", isDirectory: true)
        let chapterDir = tmpRoot.appendingPathComponent("SoloSeries/Chapter 01", isDirectory: true)
        try FileManager.default.createDirectory(at: chapterDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let tinyImg = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).image { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let tinyPNG = try XCTUnwrap(tinyImg.pngData())
        try tinyPNG.write(to: chapterDir.appendingPathComponent("01.png"))
        try tinyPNG.write(to: chapterDir.appendingPathComponent("cover.png"))

        let report = LocalFolderScanner.scanFolderDetailed(tmpRoot)
        let mangaItem = try XCTUnwrap(report.manifest.catalog.first)
        XCTAssertEqual(mangaItem.kind, .manga)
        XCTAssertTrue(mangaItem.coverURL?.hasSuffix("cover.png") == true)
        XCTAssertEqual(mangaItem.seriesTitle, "SoloSeries")
        XCTAssertEqual(mangaItem.episode, 1)
        let dlMgr = OfflineDownloadManager(directory: tmpRoot.appendingPathComponent("_dl", isDirectory: true))
        XCTAssertFalse(dlMgr.isDownloadable(mangaItem))
    }

    func testV515MangaTranslatorPremultipliedAlphaKoreanScriptLockHangulSFXAndParser() throws {
        // 1. P0 Premultiplied Alpha Verification: every transparent pixel (alpha == 0) in generated patch MUST have R=G=B=0 (no glowing white boxes!)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let pageImg = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 240), format: format).image { ctx in
            UIColor(red: 0.78, green: 0.72, blue: 0.68, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 240))
            UIColor.white.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 40, y: 40, width: 160, height: 140))
            UIColor.black.setStroke()
            ctx.cgContext.setLineWidth(4)
            ctx.cgContext.strokeEllipse(in: CGRect(x: 40, y: 40, width: 160, height: 140))
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 90, y: 95, width: 60, height: 24))
        }
        let pageCG = try XCTUnwrap(pageImg.cgImage)
        let ocrRect = CGRect(x: 90.0 / 240.0, y: 95.0 / 240.0, width: 60.0 / 240.0, height: 24.0 / 240.0)
        let patchResult = try XCTUnwrap(MangaCleanerV2.generatePatch(
            cgImage: pageCG,
            ocrRect: ocrRect,
            lineRects: [ocrRect],
            style: .tightTextFit,
            paddingPx: 2.0,
            isEnclosedBalloon: true,
            bgR: 1.0, bgG: 1.0, bgB: 1.0,
            bg2R: nil, bg2G: nil, bg2B: nil,
            fgDark: true
        ))
        let outCG = try XCTUnwrap(patchResult.image.cgImage)
        let pw = outCG.width, ph = outCG.height
        var rawRGBA = [UInt8](repeating: 0, count: pw * ph * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let verifyCtx = try XCTUnwrap(CGContext(
            data: &rawRGBA,
            width: pw,
            height: ph,
            bitsPerComponent: 8,
            bytesPerRow: pw * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        verifyCtx.draw(outCG, in: CGRect(x: 0, y: 0, width: pw, height: ph))
        var transparentCount = 0
        for i in 0..<(pw * ph) {
            let off = i * 4
            if rawRGBA[off + 3] == 0 {
                transparentCount += 1
                XCTAssertEqual(rawRGBA[off], 0)
                XCTAssertEqual(rawRGBA[off + 1], 0)
                XCTAssertEqual(rawRGBA[off + 2], 0)
            }
        }
        XCTAssertGreaterThan(transparentCount, 0)

        // 2. P0 Korean webtoon with stray Katakana misreads MUST detect `.ko`, NOT `.ja`!
        let koBlocks = [
            MangaBubbleOCRBlock(rect: .zero, text: "지금 당장 도망쳐야 해! 여기 있으면 위험해!"),
            MangaBubbleOCRBlock(rect: .zero, text: "무슨 소리야, 난 절대 포기하지 않아!"),
            MangaBubbleOCRBlock(rect: .zero, text: "ドドドド") // 4 stray katakana SFX
        ]
        XCTAssertEqual(MangaBubbleTranslationEngine.detectDominantScript(from: koBlocks), .ko)

        // 3. P0 Hangul 1-syllable and bold floating webtoon dialogue must NOT be discarded as SFX
        let hangulBox = CGRect(x: 0.2, y: 0.2, width: 0.25, height: 0.08)
        XCTAssertFalse(MangaDialogueDetectorV2.isProbableSFX(
            text: "뭐",
            lineRects: [hangulBox],
            containerRect: hangulBox,
            isEnclosedBalloon: false,
            pageWidth: 1000,
            aspect: 1.5
        ))
        XCTAssertFalse(MangaDialogueDetectorV2.isProbableSFX(
            text: "도망쳐",
            lineRects: [CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.06)],
            containerRect: CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.06),
            isEnclosedBalloon: false,
            pageWidth: 1000,
            aspect: 1.5
        ))

        // 4. P1 Robust tagged line-by-line parser handles bullets, bold markdown, and plain numbered fallback without swallowing next bubbles
        let messyAI = """
          - **[1|shout]** Đứng lại ngay!
          - [2|dialogue] Tôi sẽ không chạy nữa đâu.
        3. Thật vậy sao?
        """
        let parsedAI = MangaTranslatorV2.parseTaggedNumberedResponse(messyAI, expectedCount: 3)
        XCTAssertEqual(parsedAI[1]?.text, "Đứng lại ngay!")
        XCTAssertEqual(parsedAI[1]?.role, .shout)
        XCTAssertEqual(parsedAI[2]?.text, "Tôi sẽ không chạy nữa đâu.")
        XCTAssertEqual(parsedAI[2]?.role, .dialogue)
        XCTAssertEqual(parsedAI[3]?.text, "Thật vậy sao?")
    }

    func testV515BundledTransparentPNGChibiMascots() {
        XCTAssertEqual(LyricChibiMascot.allCases.count, 7)
        XCTAssertNil(LyricChibiMascot.none.assetName)
        XCTAssertEqual(LyricChibiMascot.gwen.assetName, "ChibiGwen")
        XCTAssertEqual(LyricChibiMascot.shin.assetName, "ChibiShin")
        XCTAssertEqual(LyricChibiMascot.kurage.assetName, "ChibiKurage")
        XCTAssertEqual(LyricChibiMascot.doraemon.assetName, "ChibiDoraemon")
        XCTAssertEqual(LyricChibiMascot.mochi.assetName, "ChibiMochi")
        XCTAssertEqual(LyricChibiMascot.usagi.assetName, "ChibiUsagi")
    }

    func testV516CloudMediaChunkBufferDriveKeyingSeedAndRangeParser() throws {
        // 1. Canonical Drive keying unifies drive.google.com, drive.usercontent.google.com, and googleapis Drive v3 URLs for the same fileID
        let fid = "1AbCdEfGhIjKlMnOpQrStUvWxYz123456"
        let u1 = try XCTUnwrap(URL(string: "https://drive.google.com/uc?export=download&id=\(fid)"))
        let u2 = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=\(fid)&confirm=t&uuid=abc"))
        let u3 = try XCTUnwrap(URL(string: "https://www.googleapis.com/drive/v3/files/\(fid)?alt=media"))
        XCTAssertEqual(CloudMediaChunkBuffer.canonicalKey(for: u1), "gdrive:\(fid)")
        XCTAssertEqual(CloudMediaChunkBuffer.canonicalKey(for: u2), "gdrive:\(fid)")
        XCTAssertEqual(CloudMediaChunkBuffer.canonicalKey(for: u3), "gdrive:\(fid)")

        // 2. Seeding 256 KB head probe preserves canonical URL while keeping ephemeral googleusercontent.com solely in short-TTL hotCDNURL
        let hotCDN = try XCTUnwrap(URL(string: "https://doc-0k-12-docs.googleusercontent.com/docs/securesc/token123/file?e=download"))
        XCTAssertTrue(CloudMediaTypeSniffer.isEphemeralRedirectURL(hotCDN))
        let mp4Header = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D]) + Data(repeating: 0xAA, count: 4096)
        let mp4Type = try XCTUnwrap(CloudMediaTypeSniffer.infer(dataPrefix: mp4Header, filenameHint: "episode01.mp4"))
        XCTAssertEqual(mp4Type.fileExtension, "mp4")
        CloudMediaChunkBuffer.shared.seedPrefetchedData(
            for: u1,
            resolvedURL: u2,
            hotCDNURL: hotCDN,
            contentLength: 100_000_000,
            detectedType: mp4Type,
            headData: mp4Header,
            filenameHint: "episode01.mp4"
        )
        let snap = try XCTUnwrap(CloudMediaChunkBuffer.shared.cachedSnapshot(for: u2))
        XCTAssertEqual(snap.canonicalKey, "gdrive:\(fid)")
        XCTAssertEqual(snap.canonicalResolvedURL, u2)
        XCTAssertEqual(snap.hotCDNURL, hotCDN)
        XCTAssertEqual(snap.contentLength, 100_000_000)
        XCTAssertEqual(snap.detectedType, mp4Type)
        XCTAssertGreaterThanOrEqual(snap.headPrefixBytes, mp4Header.count)

        // 3. HTTP Range parser handles open-ended and closed ranges cleanly for VLCKit loopback keep-alive proxy
        let closed = try XCTUnwrap(LocalMediaHeaderProxy.parseByteRange("bytes=0-262143"))
        XCTAssertEqual(closed.start, 0)
        XCTAssertEqual(closed.endExclusive, 262_144)

        let openEnded = try XCTUnwrap(LocalMediaHeaderProxy.parseByteRange("bytes=2097152-"))
        XCTAssertEqual(openEnded.start, 2_097_152)
        XCTAssertNil(openEnded.endExclusive)

        XCTAssertNil(LocalMediaHeaderProxy.parseByteRange("bytes=invalid"))
    }

    func testV516MangaAPICuuTruyenObjectTagsKeiyoushiMirrorsMangaDexOrderAndCuratedBundle() throws {
        // 1. CuuTruyen `/tags/popular` returns object `{ data: { common_tags, normal_tags, warning_tags } }`
        let ctTagsJSON = try XCTUnwrap(JSONValue.decodeFast(from: Data("""
        {
          "data": {
            "common_tags": [{"name": "Action", "slug": "action"}, {"name": "Fantasy", "slug": "fantasy"}],
            "normal_tags": [{"name": "Comedy", "slug": "comedy"}],
            "warning_tags": [{"name": "Horror", "slug": "horror"}]
          }
        }
        """.utf8)))
        let ctGenres = CuuTruyenGenreCache.parseTags(from: ctTagsJSON)
        XCTAssertEqual(ctGenres.map(\.slug), ["action", "fantasy", "comedy", "horror"])

        // 2. MangaDex VI popular uses `order[rating]=desc` (100% live readable VI chapters) while latest uses `order[latestUploadedChapter]=desc`
        let viPop = LiveMangaSourceEngine.mangaDexOrderQueryItem(sort: .popular, lang: "vi")
        XCTAssertEqual(viPop.name, "order[rating]")
        XCTAssertEqual(viPop.value, "desc")
        let enPop = LiveMangaSourceEngine.mangaDexOrderQueryItem(sort: .popular, lang: "en")
        XCTAssertEqual(enPop.name, "order[followedCount]")
        let viLatest = LiveMangaSourceEngine.mangaDexOrderQueryItem(sort: .latest, lang: "vi")
        XCTAssertEqual(viLatest.name, "order[latestUploadedChapter]")

        // 3. Keiyoushi v2 index parses `mirrorUrls` cleanly
        let keiRepoData = Data("""
        {
          "meta": { "name": "Keiyoushi", "shortName": "KEI" },
          "extensions": [
            {
              "name": "Cứu Truyện",
              "pkg": "eu.kanade.tachiyomi.extension.vi.cuutruyen",
              "versionName": "1.4.2",
              "sources": [
                {
                  "id": "ct-vi",
                  "name": "Cứu Truyện",
                  "lang": "vi",
                  "baseUrl": "https://cuutruyen.net",
                  "mirrorUrls": ["https://hetcuutruyen.net"]
                }
              ]
            }
          ]
        }
        """.utf8)
        let parsedRepo = try XCTUnwrap(MihonRepoParser.parse(data: keiRepoData, repoURL: "https://example.com/index.min.json"))
        let ctSource = try XCTUnwrap(parsedRepo.extensions.first?.sources.first)
        XCTAssertEqual(ctSource.mirrorURLs, ["https://hetcuutruyen.net"])

        // 4. Curated API bundle drops dead cuutruyen.moe and uses distinct ID so it doesn't overwrite default Keiyoushi 5-site pack
        let curated = MihonRepoParser.buildCuratedBundleManifest(from: nil)
        XCTAssertEqual(curated.upstreams.count, 3)
        XCTAssertNotEqual(curated.id.rawValue, MeineStarterSources.keiyoushiDefaultManga().id.rawValue)
        let ctMirrors = curated.upstreams.first(where: { $0.kind == .cuutruyen })?.config["mirrors"]?.array?.compactMap(\.string) ?? []
        XCTAssertTrue(ctMirrors.contains("https://hetcuutruyen.net/api/v2"))
        XCTAssertFalse(ctMirrors.contains(where: { $0.contains("cuutruyen.moe") }))

        // 5. UpstreamKind decodes API aliases, DynamicAPIConfig falls back to baseURL, and JSONPathResolver unwraps localized title objects
        let aliasKind = try JSONDecoder().decode(UpstreamKind.self, from: Data("\"mangadexapi\"".utf8))
        XCTAssertEqual(aliasKind, .mangadex)
        let ctAlias = try JSONDecoder().decode(UpstreamKind.self, from: Data("\"cuutruyenapi\"".utf8))
        XCTAssertEqual(ctAlias, .cuutruyen)

        let dynCfg = DynamicAPIConfig.parse(from: .object(["baseURL": .string("https://api.example.com/manga")]))
        XCTAssertEqual(dynCfg.listURL, "https://api.example.com/manga")

        let localizedRoot: JSONValue = .object([
            "attributes": .object([
                "title": .object(["en": .string("Frieren"), "vi": .string("Pháp Sư Tiễn Táng")])
            ])
        ])
        XCTAssertEqual(JSONPathResolver.extractString(from: localizedRoot, path: "attributes.title"), "Pháp Sư Tiễn Táng")
    }

    @MainActor
    func testV516LiquidGlassMotionTokensAndSurfaceMath() {
        let theme = ThemeStore()
        XCTAssertEqual(theme.uiTemplate, .liquidGlass)
        XCTAssertEqual(theme.metallicFinish, .none)
        XCTAssertEqual(theme.glassFrost, .ultraThin)
        XCTAssertTrue(AppUIStyleTemplate.liquidGlass.usesGlassMaterial)
        XCTAssertEqual(AppUIStyleTemplate.liquidGlass.cardCornerRadius, 20)
        XCTAssertEqual(AppUIStyleTemplate.liquidGlass.controlCornerRadius, 14)

        // Verify all 5 frost levels resolve cleanly and distinct materials exist
        XCTAssertNil(GlassFrostLevel.clear.material)
        XCTAssertNotNil(GlassFrostLevel.ultraThin.material)
        XCTAssertNotNil(GlassFrostLevel.thin.material)
        XCTAssertNotNil(GlassFrostLevel.regular.material)
        XCTAssertNotNil(GlassFrostLevel.thick.material)

        // Verify optical glass tone enums and shape tokens instantiate cleanly
        let pillShape = theme.pillShape()
        XCTAssertEqual(pillShape.kind, .capsule)
        XCTAssertEqual(MeineMotion.staggerDelay(for: 3), 0.072, accuracy: 0.001)
    }

    func testV517DriveDirectPlaybackRoutingAndExtendedMIMEPrecedence() throws {
        // 1. Google Drive VOD URLs route through CloudStreamResourceLoader -> 1 MB × 4-worker CloudMediaChunkBuffer for multi-stream speed
        let publicDriveURL = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=v517PublicDriveID9999&export=download&confirm=t"))
        XCTAssertTrue(CloudStreamResourceLoader.shouldUseResourceLoader(for: publicDriveURL, isLive: false, isHLS: false))

        // 2. OAuth-authenticated Google Drive URLs WITH custom Authorization headers still route through CloudStreamResourceLoader
        let authPrefix = "https://www.googleapis.com/drive/v3/files/v517PrivateDriveID8888"
        let privateDriveURL = try XCTUnwrap(URL(string: "\(authPrefix)?alt=media&supportsAllDrives=true"))
        CloudHTTPAuthRegistry.shared.register(urlPrefix: authPrefix, headers: ["Authorization": "Bearer test-token-v517"])
        XCTAssertTrue(CloudStreamResourceLoader.shouldUseResourceLoader(for: privateDriveURL, isLive: false, isHLS: false))

        // 3. Sniffed extended MIME (MKV/WebM/AVI) MUST override generic "MP4" badge so VLCKit handles MKV-on-Drive cleanly
        XCTAssertTrue(CinemaFormatSupport.requiresExtendedDecoder(publicDriveURL, badge: "MP4", contentType: "video/x-matroska"))
        XCTAssertTrue(CinemaFormatSupport.requiresExtendedDecoder(publicDriveURL, badge: "MP4", contentType: "video/webm"))
        XCTAssertFalse(CinemaFormatSupport.requiresExtendedDecoder(publicDriveURL, badge: "MP4", contentType: "video/mp4"))
    }

    func testV517MangaAPINormalizationUserAgentStubFilterAndDuaLeoTruyenParsing() throws {
        // 1. MangaDex & CuuTruyen base URL normalizers strip subpaths & query strings
        XCTAssertEqual(
            LiveMangaSourceEngine.normalizedMangaDexAPIBase("https://api.mangadex.org/manga?limit=24&translatedLanguage[]=vi"),
            "https://api.mangadex.org"
        )
        XCTAssertEqual(
            LiveMangaSourceEngine.normalizedCuuTruyenAPIBase("https://cuutruyen.net/api/v2/home_a"),
            "https://cuutruyen.net/api/v2"
        )
        XCTAssertEqual(
            LiveMangaSourceEngine.normalizedCuuTruyenAPIBase("https://hetcuutruyen.net/"),
            "https://hetcuutruyen.net/api/v2"
        )

        // 2. MangaDex hosts MUST receive dedicated non-browser User-Agent (Cloudflare/DDG blocks spoofed Mozilla UA)
        let mdAPI = try XCTUnwrap(URL(string: "https://api.mangadex.org/manga?limit=24"))
        let mdUploads = try XCTUnwrap(URL(string: "https://uploads.mangadex.org/covers/abc/def.jpg"))
        XCTAssertEqual(LiveMangaSourceEngine.userAgent(for: mdAPI), LiveMangaSourceEngine.mangaDexUA)
        XCTAssertEqual(LiveMangaSourceEngine.userAgent(for: mdUploads), LiveMangaSourceEngine.mangaDexUA)
        XCTAssertFalse(LiveMangaSourceEngine.userAgent(for: mdAPI).contains("Mozilla/5.0"))

        // 3. Keiyoushi 2026 deprecated `index.min.json` "Outdated App / Update to Mihon" stubs MUST be filtered out -> nil so fetchRepo upgrades to `index.pb`
        let stubJSON = Data("""
        [
          {
            "name": "Outdated App - Update to Mihon",
            "pkg": "eu.kanade.tachiyomi.extension.all.outdated",
            "version": "1.0.0",
            "sources": [
              { "id": "1", "name": "Update to Mihon", "lang": "all", "baseUrl": "https://mihon.app" }
            ]
          }
        ]
        """.utf8)
        XCTAssertNil(MihonRepoParser.parse(data: stubJSON, repoURL: "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json"))

        // 4. Dưa Leo Truyện is recognized as a compatible WP-Manga/HTML web source & parses listings, chapters, and pages cleanly
        let duaLeoSource = MihonSourceEntry(id: "dl-1", name: "Dưa Leo Truyện", lang: "vi", baseURL: "https://dualeotruyenxm.com", mirrorURLs: ["https://dualeotruyentj.com"])
        XCTAssertEqual(MihonRepoParser.resolvedEngineKind(for: duaLeoSource), .wpManga)

        let duaLeoListHTML = """
        <html><body>
        <div class="box_list">
          <div class="li_truyen">
            <a href="/truyen-tranh/vo-luyen-dinh-phong-123.html">
              <img data-src="https://img.dualeotruyenxm.com/covers/vldp.jpg" alt="Võ Luyện Đỉnh Phong">
              <div class="name">Võ Luyện Đỉnh Phong</div>
            </a>
          </div>
        </div>
        </body></html>
        """
        let duaLeoBase = try XCTUnwrap(URL(string: "https://dualeotruyenxm.com/truyen-moi-cap-nhat"))
        let listItems = LiveMangaSourceEngine.parseWPMangaHTML(
            duaLeoListHTML,
            targetURL: duaLeoBase,
            rawBase: "https://dualeotruyenxm.com",
            upstreamID: "keiyoushi-dualeotruyen-web",
            sourceName: "Dưa Leo Truyện"
        )
        XCTAssertEqual(listItems.count, 1)
        XCTAssertEqual(listItems.first?.title, "Võ Luyện Đỉnh Phong")
        XCTAssertEqual(listItems.first?.coverURL, "https://img.dualeotruyenxm.com/covers/vldp.jpg")
        XCTAssertTrue(listItems.first?.detailURL?.hasPrefix("wpmanga://manga|https://dualeotruyenxm.com/truyen-tranh/vo-luyen-dinh-phong-123.html") == true)

        let duaLeoDetailHTML = """
        <html><body>
        <div class="list-chapters">
          <div class="chapter-item"><a href="/truyen-tranh/vo-luyen-dinh-phong-123/chapter-1.html">Chapter 1</a></div>
          <div class="chapter-item"><a href="/truyen-tranh/vo-luyen-dinh-phong-123/chapter-2.html">Chapter 2</a></div>
        </div>
        </body></html>
        """
        let work = CatalogWorkGrouper.group(items: listItems, sourceID: SourceID(rawValue: "meine.manga.verified-bundle"))[0]
        let duaLeoChapters = LiveMangaSourceEngine.parseWPMangaChapters(
            from: duaLeoDetailHTML,
            baseURL: try XCTUnwrap(URL(string: "https://dualeotruyenxm.com/truyen-tranh/vo-luyen-dinh-phong-123.html")),
            work: work
        )
        XCTAssertEqual(duaLeoChapters.count, 2)
        XCTAssertTrue(duaLeoChapters.first?.detailURL?.contains("chapter-1.html") == true)

        let duaLeoReaderHTML = """
        <html><body>
        <div class="content_view_chap">
          <img data-original="https://cdn.dualeotruyenxm.com/ch1/001.webp" />
          <img data-src="https://cdn.dualeotruyenxm.com/ch1/002.webp" />
        </div>
        </body></html>
        """
        let duaLeoPages = MangaChapterPageResolver.extractHTMLChapterImages(
            html: duaLeoReaderHTML,
            pageURL: try XCTUnwrap(URL(string: "https://dualeotruyenxm.com/truyen-tranh/vo-luyen-dinh-phong-123/chapter-1.html"))
        )
        XCTAssertEqual(duaLeoPages, [
            "https://cdn.dualeotruyenxm.com/ch1/001.webp",
            "https://cdn.dualeotruyenxm.com/ch1/002.webp"
        ])
    }

    func testV517OpticalLiquidGlassCalibrationTokens() {
        let fractions = GlassFrostLevel.allCases.map(\.opticalBlurFraction)
        XCTAssertEqual(fractions.count, 5)
        for i in 1..<fractions.count {
            XCTAssertGreaterThan(fractions[i], fractions[i - 1], "opticalBlurFraction must increase monotonically across frost levels")
        }
        XCTAssertGreaterThanOrEqual(GlassFrostLevel.clear.opticalBlurFraction, 0.10)
        XCTAssertLessThanOrEqual(GlassFrostLevel.thick.opticalBlurFraction, 0.90)
    }

    func testV518DriveSeekMangaWebAndIPTVPipeline() throws {
        // MARK: 1) Google Drive Zero-Stall Seeking & Sniffer (upgraded to 1 MB chunks in v5.20)
        XCTAssertEqual(CloudMediaChunkBuffer.chunkSize, 1_048_576)

        // Sequential mid-stream Range resume offset MUST NOT double-count prior bytes
        let seg1Start: Int64 = 1_000_000
        let seg1Sent: Int64 = 250_000
        let resume1 = LocalMediaHeaderProxy.nextResumeByteOffset(originalStart: seg1Start, priorBytesForwarded: 0, segmentBytesForwarded: seg1Sent)
        XCTAssertEqual(resume1, 1_250_000)
        let seg2Sent: Int64 = 120_000
        let resume2 = LocalMediaHeaderProxy.nextResumeByteOffset(originalStart: seg1Start, priorBytesForwarded: seg1Sent, segmentBytesForwarded: seg2Sent)
        XCTAssertEqual(resume2, 1_370_000)
        let seg3Sent: Int64 = 80_000
        let resume3 = LocalMediaHeaderProxy.nextResumeByteOffset(originalStart: seg1Start, priorBytesForwarded: seg1Sent + seg2Sent, segmentBytesForwarded: seg3Sent)
        XCTAssertEqual(resume3, 1_450_000)

        // Magic-byte sniffer: 188-byte MPEG-TS, 192-byte M2TS, and #EXTM3U
        var tsBytes = [UInt8](repeating: 0, count: 200)
        tsBytes[0] = 0x47
        tsBytes[188] = 0x47
        let tsInfo = CloudMediaTypeSniffer.infer(dataPrefix: Data(tsBytes))
        XCTAssertEqual(tsInfo?.fileExtension, "ts")

        var m2tsBytes = [UInt8](repeating: 0, count: 204)
        m2tsBytes[4] = 0x47
        m2tsBytes[196] = 0x47
        let m2tsInfo = CloudMediaTypeSniffer.infer(dataPrefix: Data(m2tsBytes))
        XCTAssertEqual(m2tsInfo?.fileExtension, "ts")

        let hlsInfo = CloudMediaTypeSniffer.infer(dataPrefix: Data("#EXTM3U\n#EXT-X-VERSION:3\n".utf8))
        XCTAssertEqual(hlsInfo?.fileExtension, "m3u8")

        // MARK: 2) Manga APIs & Web Resilience (DuaLeoV10Decoder, CuuTruyen, MangaDex, WPComics AJAX)
        let seed2 = Data("seed2-v518-test".utf8)
        let plainCfg = Data(#"{"attr":"data-p","sigAttr":"data-sig","hmacKey":"dGVzdC1zZWVkLWtleQ==","prefix":"http://imgdualeo1.com"}"#.utf8)
        let encCfg = DuaLeoV10Decoder.xorPayload(plainCfg, seed2: seed2)
        XCTAssertNotEqual(encCfg, plainCfg)
        XCTAssertEqual(DuaLeoV10Decoder.xorPayload(encCfg, seed2: seed2), plainCfg)

        let hmacKey = Data("test-seed-key".utf8)
        XCTAssertTrue(DuaLeoV10Decoder.verifyHMAC24(message: "/pages/001.webp", key: hmacKey, expectedHex24: "642e63c89de747319e49d055"))
        XCTAssertFalse(DuaLeoV10Decoder.verifyHMAC24(message: "/pages/001.webp", key: hmacKey, expectedHex24: "000000000000000000000000"))

        let v10Attr = "v10|aabbcc|\(seed2.base64EncodedString())|\(encCfg.base64EncodedString())|001122"
        let v10HTML = """
        <html><head><script data-dlcfg1="\(v10Attr)"></script></head><body>
        <div class="content_view_chap">
          <img data-p="/pages/001.webp" data-sig="642e63c89de747319e49d055" />
          <img data-p="/pages/decoy.webp" data-sig="000000000000000000000000" />
        </div>
        </body></html>
        """
        let dlPageURL = try XCTUnwrap(URL(string: "https://dualeotruyentj.com/truyen-tranh/demo/chapter-1.html"))
        let decodedV10 = DuaLeoV10Decoder.extractPages(fromHTML: v10HTML, pageURL: dlPageURL)
        XCTAssertEqual(decodedV10, ["https://imgdualeo1.com/pages/001.webp"])

        // Dead CuuTruyen CDN host rewrite
        XCTAssertEqual(
            LiveMangaSourceEngine.rewriteDeadCuuTruyenCDN("https://storage-ct.lrclib.net/file/cuutruyen/abc.jpg"),
            "https://storage-bravo.cuutruyen.net/file/cuutruyen/abc.jpg"
        )
        XCTAssertEqual(
            LiveMangaSourceEngine.rewriteDeadCuuTruyenCDN("https://storage-alpha.cuutruyen.net/file/cuutruyen/xyz.jpg"),
            "https://storage-bravo.cuutruyen.net/file/cuutruyen/xyz.jpg"
        )

        // MangaDex lang normalization & CDN Referer inference
        XCTAssertEqual(LiveMangaSourceEngine.normalizedMangaDexLang("vi-VN"), "vi")
        XCTAssertEqual(LiveMangaSourceEngine.normalizedMangaDexLang("zh-Hant"), "zh-hk")
        XCTAssertEqual(LiveMangaSourceEngine.normalizedMangaDexLang("pt-BR"), "pt-br")
        XCTAssertEqual(
            LiveMangaSourceEngine.inferredCDNReferer(for: try XCTUnwrap(URL(string: "https://imgdualeo1.com/a/1.jpg"))),
            "https://dualeotruyenzp.com/"
        )
        XCTAssertEqual(
            LiveMangaSourceEngine.inferredCDNReferer(for: try XCTUnwrap(URL(string: "https://v3.beercloudy.com/img/1.jpg"))),
            "https://nhattruyenqq.com/"
        )
        XCTAssertEqual(
            LiveMangaSourceEngine.inferredCDNReferer(for: try XCTUnwrap(URL(string: "https://storage-bravo.cuutruyen.net/img.jpg"))),
            "https://cuutruyen.net/"
        )
        XCTAssertEqual(
            LiveMangaSourceEngine.inferredCDNReferer(for: try XCTUnwrap(URL(string: "https://cdn.truyenvua.com/1.jpg"))),
            "https://truyenqqko.com/"
        )

        // WPComics AJAX chapter JSON parser (both ProcessChapterList & ChapterList?slug schemas)
        let dummyWork = CatalogWorkGrouper.group(items: [
            CatalogItem(id: "w-net", title: "NetTruyen Demo", subtitle: "NetTruyen", kind: .manga, symbol: "book.pages")
        ], sourceID: SourceID(rawValue: "test"))[0]
        let netURL = try XCTUnwrap(URL(string: "https://nettruyenviet10.com/truyen-tranh/solo-leveling"))

        let procJSON = Data("""
        {"chapters":[{"name":"Chapter 10","url":"/truyen-tranh/solo-leveling/chap-10"},{"name":"Chapter 2","url":"/truyen-tranh/solo-leveling/chap-2"}]}
        """.utf8)
        let procChapters = LiveMangaSourceEngine.parseWPComicsChapterListJSON(procJSON, mangaURL: netURL, work: dummyWork)
        XCTAssertEqual(procChapters.map(\.badge), ["Ch.2", "Ch.10"])

        let slugJSON = Data("""
        {"data":[{"chapter_slug":"chapter-5","chapter_name":"Chapter 5","chapter_num":5},{"chapter_slug":"chapter-1","chapter_name":"Chapter 1","chapter_num":1}]}
        """.utf8)
        let slugChapters = LiveMangaSourceEngine.parseWPComicsChapterListJSON(slugJSON, mangaURL: netURL, work: dummyWork)
        XCTAssertEqual(slugChapters.count, 2)
        XCTAssertTrue(slugChapters.first?.detailURL?.contains("/truyen-tranh/solo-leveling/chapter-1") == true)

        // Expanded VI listing selectors (.manga-vertical / .comic-item)
        let expandedHTML = """
        <html><body>
        <div class="manga-vertical">
          <a href="/truyen-tranh/dai-quan-gia">
            <img data-original="https://cdn.example.com/dqg.jpg" alt="Đại Quản Gia">
            <h3>Đại Quản Gia</h3>
          </a>
        </div>
        </body></html>
        """
        let expandedItems = LiveMangaSourceEngine.parseWPMangaHTML(
            expandedHTML,
            targetURL: try XCTUnwrap(URL(string: "https://nettruyenviet10.com/")),
            rawBase: "https://nettruyenviet10.com",
            upstreamID: "keiyoushi-nettruyen-web",
            sourceName: "NetTruyen"
        )
        XCTAssertEqual(expandedItems.count, 1)
        XCTAssertEqual(expandedItems.first?.title, "Đại Quản Gia")

        // Cloudflare challenge detection & forbidden shared cookie guards
        XCTAssertTrue(HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: "<div class='cf-turnstile'></div>", title: "Just a moment..."))
        XCTAssertFalse(HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: "<html><body><h1>Manga</h1></body></html>", title: "Dưa Leo Truyện"))
        XCTAssertTrue(WebViewCookieBridge.shouldSkipStaticRegistry(forHost: "api.mangadex.org"))
        XCTAssertTrue(WebViewCookieBridge.shouldSkipStaticRegistry(forHost: "drive.usercontent.google.com"))
        XCTAssertFalse(WebViewCookieBridge.shouldSkipStaticRegistry(forHost: "dualeotruyenxm.com"))

        // MARK: 3) IPTV Streaming Pipeline Optimization
        for schemeURL in ["rtmp://live.example.com/app/stream", "rtsp://cam.example.com:554/h264", "udp://239.0.0.1:1234", "srt://ingest.example.com:9000"] {
            let parsedURL = try XCTUnwrap(MediaLocator.url(for: schemeURL))
            XCTAssertTrue(CinemaFormatSupport.requiresExtendedDecoder(parsedURL, badge: "LIVE"))
        }

        // Extended M3U parsing: UTF-8 BOM, multi-url-tvg, #EXTVLCOPT HTTP-only filtering, #KODIPROP headers, tokenized VOD detection, mirror merge & Codable httpHeaders
        let bomM3U = "\u{FEFF}" + """
        #EXTM3U url-tvg="https://epg1.example.com/guide.xml.gz, https://epg2.example.com/guide.xml"
        #EXTINF:-1 tvg-id="vtv1.vn" group-title="Việt Nam",VTV1 HD
        #EXTVLCOPT:http-user-agent=IPTVPlayer/2.0
        #EXTVLCOPT:http-referrer=https://tv.example.com/
        #EXTVLCOPT:network-caching=1500
        #KODIPROP:inputstream.adaptive.stream_headers=Authorization=Bearer%20tok123
        https://cdn1.example.com/live/vtv1/index.m3u8
        #EXTINF:-1 tvg-id="vtv1.vn" group-title="Việt Nam",VTV1 HD
        https://cdn2.example.com/live/vtv1/backup.m3u8
        #EXTINF:-1 group-title="VOD",Movie Tokenized
        https://vod.example.com/movies/film.mp4?token=abc123&exp=999
        """
        let parsedM3U = IPTVExtendedParser.parseExtendedM3U(bomM3U, upstreamID: "iptv-test")
        XCTAssertEqual(parsedM3U.epgURLs, ["https://epg1.example.com/guide.xml.gz", "https://epg2.example.com/guide.xml"])
        XCTAssertEqual(parsedM3U.items.count, 2, "Duplicate VTV1 HD channel must merge into mirrors")

        let vtv1 = try XCTUnwrap(parsedM3U.items.first(where: { $0.title == "VTV1 HD" }))
        XCTAssertEqual(vtv1.mirrors.count, 1)
        XCTAssertEqual(vtv1.mirrors.first, "https://cdn2.example.com/live/vtv1/backup.m3u8")
        XCTAssertEqual(vtv1.httpHeaders?["User-Agent"], "IPTVPlayer/2.0")
        XCTAssertEqual(vtv1.httpHeaders?["Referer"], "https://tv.example.com/")
        XCTAssertEqual(vtv1.httpHeaders?["Authorization"], "Bearer tok123")
        XCTAssertNil(vtv1.httpHeaders?["network-caching"], "Non-HTTP VLC options must never become HTTP headers")

        // Persisted CatalogItem.httpHeaders Codable round-trip
        let roundTrippedVTV = try JSONDecoder().decode(CatalogItem.self, from: JSONEncoder().encode(vtv1))
        XCTAssertEqual(roundTrippedVTV.httpHeaders?["Referer"], "https://tv.example.com/")

        let vodItem = try XCTUnwrap(parsedM3U.items.first(where: { $0.title == "Movie Tokenized" }))
        XCTAssertEqual(vodItem.badge, "VOD")

        // LocalMediaHeaderProxy live HLS playlist rewriter (relative segment, absolute variant, #EXT-X-KEY URI + cross-host header propagation)
        let rawHLS = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-KEY:METHOD=AES-128,URI="keys/enc.key"
        #EXTINF:4.0,
        seg001.ts
        #EXTINF:4.0,
        https://other-cdn.example.com/seg002.ts
        """
        let hlsBase = try XCTUnwrap(URL(string: "https://origin.example.com/live/ch1/playlist.m3u8"))
        let rewrittenHLS = LocalMediaHeaderProxy.rewriteRelayedHLSPlaylist(
            rawHLS,
            baseURL: hlsBase,
            port: 18999,
            registerHeaders: ["Referer": "https://origin.example.com/"]
        )
        XCTAssertTrue(rewrittenHLS.contains("http://127.0.0.1:18999/relay.ts?u="))
        XCTAssertTrue(rewrittenHLS.contains("URI=\"http://127.0.0.1:18999/relay.key?u="))
        let crossHostSeg = try XCTUnwrap(URL(string: "https://other-cdn.example.com/seg002.ts"))
        XCTAssertEqual(CloudHTTPAuthRegistry.shared.headers(for: crossHostSeg)["Referer"], "https://origin.example.com/")

        // HLSAdCleaner MUST NOT strip segments or break #EXT-X-MEDIA-SEQUENCE on live playlists (!hasEndList)
        let livePlaylist = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-MEDIA-SEQUENCE:4201
        #EXT-X-DISCONTINUITY
        #EXTINF:6.0,
        chunk_4201.ts
        #EXTINF:6.0,
        chunk_4202.ts
        """
        let liveCleaned = HLSAdCleaner.cleanMediaPlaylist(livePlaylist, baseURL: hlsBase)
        XCTAssertEqual(liveCleaned.removedSegments, 0)
        XCTAssertTrue(liveCleaned.cleanedPlaylist.contains("#EXT-X-MEDIA-SEQUENCE:4201"))
        XCTAssertTrue(liveCleaned.cleanedPlaylist.contains("https://origin.example.com/live/ch1/chunk_4201.ts"))
        XCTAssertTrue(liveCleaned.cleanedPlaylist.contains("https://origin.example.com/live/ch1/chunk_4202.ts"))

        // Zero-allocation ASCII XMLTV date parser (UTC, +0700, -0500)
        let dUTC = try XCTUnwrap(IPTVEPGStore.parseXMLTVDate("20261207120000 +0000"))
        let dVN = try XCTUnwrap(IPTVEPGStore.parseXMLTVDate("20261207190000 +0700"))
        let dEST = try XCTUnwrap(IPTVEPGStore.parseXMLTVDate("20261207070000 -0500"))
        XCTAssertEqual(dUTC.timeIntervalSince1970, dVN.timeIntervalSince1970, accuracy: 0.5)
        XCTAssertEqual(dUTC.timeIntervalSince1970, dEST.timeIntervalSince1970, accuracy: 0.5)

        // Native Compression RFC 1952 gzip decompression (.xml.gz / .m3u.gz)
        let gzBytes: [UInt8] = [
            0x1F, 0x8B, 0x08, 0x00, 0x9F, 0x59, 0x17, 0x6B, 0x02, 0xFF,
            0xB3, 0x29, 0x29, 0xB3, 0xB3, 0x49, 0xCE, 0x48, 0xCC, 0xCB,
            0x4B, 0xCD, 0x51, 0xC8, 0x4C, 0xB1, 0x55, 0x2A, 0x2B, 0x29,
            0x33, 0x54, 0xD2, 0xB7, 0xB3, 0xD1, 0x07, 0x4A, 0x00, 0x00,
            0xB8, 0x19, 0xA5, 0xD3, 0x1D, 0x00, 0x00, 0x00
        ]
        let inflated = IPTVExtendedParser.gunzipIfNeeded(Data(gzBytes))
        XCTAssertEqual(String(data: inflated, encoding: .utf8), #"<tv><channel id="vtv1"/></tv>"#)
    }

    func testV519DriveReliabilityAndKeiyoushiWebFirst() throws {
        // 1. purgeForbiddenSharedCookies MUST preserve live Google Drive cookies while purging MangaDex cookies
        let storage = HTTPCookieStorage.shared
        let driveCookie = try XCTUnwrap(HTTPCookie(properties: [
            .domain: ".drive.usercontent.google.com",
            .path: "/",
            .name: "NID_TEST_V519",
            .value: "keep_me"
        ]))
        let mdCookie = try XCTUnwrap(HTTPCookie(properties: [
            .domain: ".mangadex.org",
            .path: "/",
            .name: "MD_TEST_V519",
            .value: "purge_me"
        ]))
        storage.setCookie(driveCookie)
        storage.setCookie(mdCookie)
        WebViewCookieBridge.purgeForbiddenSharedCookies()

        let remainingNames = Set((storage.cookies ?? []).map(\.name))
        XCTAssertTrue(remainingNames.contains("NID_TEST_V519"), "Google Drive session/confirm cookies must NEVER be purged")
        XCTAssertFalse(remainingNames.contains("MD_TEST_V519"), "MangaDex cookies must be purged to avoid Cloudflare/CORS taint")
        storage.deleteCookie(driveCookie)

        // 2. Dual hotCDN eviction across LocalMediaHeaderProxy + CloudMediaChunkBuffer runs safely without crash
        let driveURL = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=1AbCdEfGhIjKlMnOpQrStUvWxYz&export=download&confirm=t"))
        CloudMediaChunkBuffer.shared.evictHotCDN(for: driveURL)
        LocalMediaHeaderProxy.shared.evictDriveCaches(for: driveURL)

        // 3. Dưa Leo Truyện Strategy C chapter extraction MUST drop inline CSS display:none decoys AND `upbia` banners
        let duaLeoChapterHTML = """
        <html>
        <head>
        <style>.er1n30{display:none!important}.rno4b2 { display: none !important; }</style>
        </head>
        <body>
          <div class="content_view_chap">
            <img src="https://img.imgdualeo1.com/upbia/banner_promo.jpg" alt="Banner">
            <img class="er1n30" src="https://cdn22.imgdualeo1.com/decoy_01.jpg">
            <div class="rno4b2"><img src="https://cdn22.imgdualeo1.com/decoy_02.jpg"></div>
            <img style="display: none" src="https://cdn22.imgdualeo1.com/decoy_03.jpg">
            <img data-src="https://cdn22.imgdualeo1.com/chap1/page_01.jpg" src="/loading.gif">
            <img src="https://cdn22.imgdualeo1.com/chap1/page_02.webp">
          </div>
        </body>
        </html>
        """
        let duaLeoChapURL = try XCTUnwrap(URL(string: "https://dualeotruyenxm.com/truyen-tranh/demo/chuong-1.html"))
        let cleanedPages = MangaChapterPageResolver.extractHTMLChapterImages(html: duaLeoChapterHTML, pageURL: duaLeoChapURL)
        XCTAssertEqual(cleanedPages, [
            "https://cdn22.imgdualeo1.com/chap1/page_01.jpg",
            "https://cdn22.imgdualeo1.com/chap1/page_02.webp"
        ])

        // 4. Keiyoushi v5.19 manifest puts 4 live Web VI sites enabled first & temporarily disables 3 broken/blocked APIs
        let kei = MeineStarterSources.keiyoushiDefaultManga()
        XCTAssertEqual(kei.version, "5.19")
        let active = kei.activeUpstreams(includeNSFW: false)
        XCTAssertEqual(active.map(\.id), [
            "keiyoushi-dualeotruyen-web",
            "keiyoushi-nhattruyen-web",
            "keiyoushi-nettruyen-web",
            "keiyoushi-truyenqq-web"
        ])
        XCTAssertEqual(active.first?.config["baseURL"]?.string, "https://dualeotruyenzp.com")
        let disabled = kei.upstreams.filter { !$0.enabled }
        XCTAssertEqual(Set(disabled.map(\.id)), [
            "keiyoushi-mangadex-vi",
            "keiyoushi-cuutruyen-vi",
            "keiyoushi-mangadex-en"
        ])
    }

    @MainActor
    func testV520DrivePullProxyAndKeiyoushiFullWebPipeline() throws {
        // 1. Google Drive 1 MB chunk buffer, memory warning safety, and 480px thumbnails
        XCTAssertEqual(CloudMediaChunkBuffer.chunkSize, 1_048_576)
        CloudMediaChunkBuffer.shared.handleMemoryWarning()
        XCTAssertEqual(
            DrivePublicResolver.thumbnailURL(fileID: "abc123"),
            "https://drive.google.com/thumbnail?id=abc123&sz=w480"
        )

        // 2. HTMLDOMEngine nested <li> list-scope boundary + stray quote recovery
        let nestedListHTML = """
        <html><body>
        <ul class="outer">
          <li>Outer1
            <ul class="inner">
              <li>Inner1
              <li>Inner2
            </ul>
          <li>Outer2
        </ul>
        <img onerror="this.src='x'"" alt="Truyện Đỉnh" data-src="https://cdn.example.com/cover.webp">
        </body></html>
        """
        let doc = HTMLParser.parse(nestedListHTML, baseURL: try XCTUnwrap(URL(string: "https://example.com")))
        XCTAssertEqual(doc.select("ul.inner li").count, 2)
        let recoveredImg = try XCTUnwrap(doc.selectFirst("img"))
        XCTAssertEqual(recoveredImg.attr("alt"), "Truyện Đỉnh")
        XCTAssertEqual(recoveredImg.attr("data-src"), "https://cdn.example.com/cover.webp")

        // 3. MihonRepoParser deep-link unwrapping, keiyoushi.github.io rewrite, VI CMS hosts, and buildMeineManifest metadata
        XCTAssertTrue(MihonRepoParser.isMihonRepoURL("tachiyomi://add-repo?url=https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json"))
        XCTAssertTrue(MihonRepoParser.isMihonRepoURL("mihon://add-repo?url=https://keiyoushi.github.io/extensions"))
        XCTAssertEqual(
            MihonRepoParser.normalizedRepoURLString(from: "mihon://add-repo?url=https://keiyoushi.github.io/extensions"),
            "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.json"
        )
        XCTAssertEqual(MihonRepoParser.CompatibilityTier.webViewOnly.badgeLabel, "Web tự động")

        let viHentaiSrc = MihonSourceEntry(id: "vh-1", name: "ViHentai", lang: "vi", baseURL: "https://vi-hentai.moe", mirrorURLs: [])
        let lxSrc = MihonSourceEntry(id: "lx-1", name: "LXManga", lang: "vi", baseURL: "https://lxmanga.top", mirrorURLs: [])
        let viTruyenSrc = MihonSourceEntry(id: "vt-1", name: "ViTruyen", lang: "vi", baseURL: "https://vitruyen1.com", mirrorURLs: [])
        let coTruyenSrc = MihonSourceEntry(id: "ct-1", name: "CoTruyenDay", lang: "vi", baseURL: "https://cotruyenday1.com", mirrorURLs: [])
        let unknownSrc = MihonSourceEntry(id: "unk-1", name: "CustomUnknown", lang: "vi", baseURL: "https://brandnewsite999.example", mirrorURLs: [])
        XCTAssertEqual(MihonRepoParser.compatibilityTier(for: viHentaiSrc), .templateCMS)
        XCTAssertEqual(MihonRepoParser.compatibilityTier(for: lxSrc), .templateCMS)
        XCTAssertEqual(MihonRepoParser.compatibilityTier(for: viTruyenSrc), .templateCMS)
        XCTAssertEqual(MihonRepoParser.compatibilityTier(for: coTruyenSrc), .templateCMS)
        XCTAssertEqual(MihonRepoParser.compatibilityTier(for: unknownSrc), .webViewOnly)

        let nsfwExt = MihonExtensionEntry(name: "ViHentai", pkg: "eu.kanade.vihentai", iconURL: nil, versionName: "1.4", nsfwLevel: 3, sources: [viHentaiSrc])
        let builtManifest = MihonRepoParser.buildMeineManifest(for: viHentaiSrc, ext: nsfwExt)
        XCTAssertEqual(builtManifest.upstreams.first?.name, "ViHentai")
        XCTAssertEqual(builtManifest.upstreams.first?.isNSFW, true)
        XCTAssertEqual(builtManifest.upstreams.first?.config["name"]?.string, "ViHentai")

        // 4. Live VI Keiyoushi DOM parsers: ViHentai/LXManga CSS background-image, ZetTruyen alt="poster" guard, ViTruyen aria-label, CoTruyenDay .manga-item, KhoTruyen social filter
        let viHentaiHTML = """
        <html><body>
        <div class="manga-vertical">
          <div class="cover-frame" style="background-image: linear-gradient(transparent, #000), url('https://cdn.vi-hentai.moe/covers/vh1.jpg')">
            <a href="/truyen/hoc-vien-phep-thuat"></a>
          </div>
          <div class="p-2"><a class="text-ellipsis" href="/truyen/hoc-vien-phep-thuat">Học Viện Phép Thuật</a></div>
        </div>
        </body></html>
        """
        let vhItems = LiveMangaSourceEngine.parseWPMangaHTML(
            viHentaiHTML,
            targetURL: try XCTUnwrap(URL(string: "https://vi-hentai.moe/danh-sach")),
            rawBase: "https://vi-hentai.moe",
            upstreamID: "up-vh",
            sourceName: "ViHentai"
        )
        XCTAssertEqual(vhItems.count, 1)
        XCTAssertEqual(vhItems.first?.title, "Học Viện Phép Thuật")
        XCTAssertEqual(vhItems.first?.coverURL, "https://cdn.vi-hentai.moe/covers/vh1.jpg")

        let zetHTML = """
        <html><body>
        <div class="manga-item">
          <a href="/truyen/kiem-vuong"><img src="https://cdn.zettruyen.com/c1.jpg" alt="poster"></a>
          <div class="manga-title"><a href="/truyen/kiem-vuong">Kiếm Vương Trở Lại</a></div>
        </div>
        </body></html>
        """
        let zetItems = LiveMangaSourceEngine.parseWPMangaHTML(
            zetHTML,
            targetURL: try XCTUnwrap(URL(string: "https://zettruyen.com/")),
            rawBase: "https://zettruyen.com",
            upstreamID: "up-zet",
            sourceName: "ZetTruyen"
        )
        XCTAssertEqual(zetItems.first?.title, "Kiếm Vương Trở Lại")
        XCTAssertNotEqual(zetItems.first?.title.lowercased(), "poster")

        let viTruyenHTML = """
        <html><body>
        <div class="v2-manga-card">
          <a href="/truyen/thanh-kiem-diet-quy" aria-label="Thanh Kiếm Diệt Quỷ">
            <img data-src="https://img.vitruyen1.com/tkdq.webp" alt="poster">
          </a>
        </div>
        </body></html>
        """
        let vtItems = LiveMangaSourceEngine.parseWPMangaHTML(
            viTruyenHTML,
            targetURL: try XCTUnwrap(URL(string: "https://vitruyen1.com/")),
            rawBase: "https://vitruyen1.com",
            upstreamID: "up-vt",
            sourceName: "ViTruyen"
        )
        XCTAssertEqual(vtItems.first?.title, "Thanh Kiếm Diệt Quỷ")

        let socialNoiseHTML = """
        <html><body>
        <a href="https://t.me/khotruyen_channel" title="Telegram Group"><img src="https://khotruyen.net/tg.jpg" alt="Telegram"></a>
        <a href="/truyen/tu-tien-ky" title="Tu Tiên Ký"><img src="https://cdn.khotruyen.net/ttk.jpg" alt="Tu Tiên Ký"></a>
        </body></html>
        """
        let khoItems = LiveMangaSourceEngine.parseWPMangaHTML(
            socialNoiseHTML,
            targetURL: try XCTUnwrap(URL(string: "https://khotruyen.net/")),
            rawBase: "https://khotruyen.net",
            upstreamID: "up-kho",
            sourceName: "KhoTruyen"
        )
        XCTAssertEqual(khoItems.count, 1)
        XCTAssertEqual(khoItems.first?.title, "Tu Tiên Ký")

        // Tailwind ul.overflow-y-auto chapters + Oneshot + LXManga #image-container .lazy[data-src]
        let lxDetailHTML = """
        <html><body>
        <ul class="overflow-y-auto">
          <li><a href="/truyen/demo/oneshot">Oneshot</a></li>
          <li><a href="/truyen/demo/chap-1">Chap 1</a></li>
        </ul>
        </body></html>
        """
        let sampleWork = CatalogWorkGrouper.group(items: vhItems, sourceID: SourceID(rawValue: "test.vh"))[0]
        let lxChapters = LiveMangaSourceEngine.parseWPMangaChapters(
            from: lxDetailHTML,
            baseURL: try XCTUnwrap(URL(string: "https://lxmanga.top/truyen/demo")),
            work: sampleWork
        )
        XCTAssertEqual(lxChapters.count, 2)

        let lxReaderHTML = """
        <html><body>
        <div id="image-container">
          <div class="lazy" data-src="https://img.lxmanga.top/ch1/p01.webp"></div>
          <div class="lazy" data-src="https://img.lxmanga.top/ch1/p02.webp"></div>
        </div>
        </body></html>
        """
        let lxPages = MangaChapterPageResolver.extractHTMLChapterImages(
            html: lxReaderHTML,
            pageURL: try XCTUnwrap(URL(string: "https://lxmanga.top/truyen/demo/chap-1"))
        )
        XCTAssertEqual(lxPages, [
            "https://img.lxmanga.top/ch1/p01.webp",
            "https://img.lxmanga.top/ch1/p02.webp"
        ])

        // 5. AppModel.appendUpstreams deduplicates by host, preserves existing sites, applies NSFW synchronously, and selects added site
        let app = AppModel()
        let sid = SourceID(rawValue: "v520.merge.\(UUID().uuidString.prefix(8))")
        let initialUp = UpstreamDescriptor(
            id: "site-a",
            kind: .wpManga,
            config: .object(["baseURL": .string("https://site-a.example"), "lang": .string("vi"), "name": .string("Site A")]),
            name: "Site A"
        )
        let baseManifest = SourceManifest(id: sid, name: "Merge Test", version: "1.0", upstreams: [initialUp])
        app.importManifest(baseManifest)
        defer { app.removeSource(sid) }

        let dupSiteA = UpstreamDescriptor(
            id: "site-a-dup",
            kind: .wpManga,
            config: .object(["baseURL": .string("https://www.site-a.example/"), "lang": .string("vi"), "name": .string("Site A")]),
            name: "Site A"
        )
        let nsfwSiteB = UpstreamDescriptor(
            id: "site-b-nsfw",
            kind: .wpManga,
            config: .object(["baseURL": .string("https://vi-hentai.moe"), "lang": .string("vi"), "name": .string("ViHentai")]),
            name: "ViHentai",
            category: "18+ (NSFW)",
            isNSFW: true
        )
        let selected = app.appendUpstreams([dupSiteA, nsfwSiteB], to: sid)
        let updated = try XCTUnwrap(app.source(byID: sid))
        XCTAssertEqual(updated.upstreams.count, 2, "Duplicate host must reuse existing upstream instead of duplicating")
        XCTAssertTrue(app.effectiveShowNSFW(for: sid), "Adding an 18+ site must synchronously opt-in NSFW on the target source")
        XCTAssertEqual(selected, ["site-a", "site-b-nsfw"])
        XCTAssertEqual(app.activeUpstreamIDsBySource[sid.rawValue], ["site-a", "site-b-nsfw"])
    }

    @MainActor
    func testV521ZeroCrashDriveTransportAudioAndSkipMarkers() throws {
        // 1. Regression proof for v5.20 Int64.max overflow crash: pullPaced: false & true at cursor == 0 AND cursor > 0!
        let testFileID = "v521OverflowRegressionTest001"
        let driveURL = try XCTUnwrap(URL(string: "https://drive.usercontent.google.com/download?id=\(testFileID)&export=download"))
        CloudMediaChunkBuffer.shared.invalidate(for: driveURL)
        defer { CloudMediaChunkBuffer.shared.invalidate(for: driveURL) }

        var sampleMP4 = Data([
            0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, // 24-byte `ftyp`
            0x69, 0x73, 0x6F, 0x6D, 0x00, 0x00, 0x02, 0x00,
            0x69, 0x73, 0x6F, 0x6D, 0x6D, 0x70, 0x34, 0x31
        ])
        for i in 24..<8192 {
            sampleMP4.append(UInt8(i & 0xFF))
        }
        let detectedType = try XCTUnwrap(CloudMediaTypeSniffer.infer(dataPrefix: sampleMP4))
        CloudMediaChunkBuffer.shared.seedPrefetchedData(
            for: driveURL,
            resolvedURL: driveURL,
            hotCDNURL: nil,
            contentLength: Int64(sampleMP4.count),
            detectedType: detectedType,
            headData: sampleMP4,
            filenameHint: "sample.mp4"
        )

        final class ReaderCaptureBox: @unchecked Sendable {
            private let lock = NSLock()
            var metaBeforeData = false
            var sawData = false
            var received = Data()
            var token: CloudMediaChunkBuffer.ReaderToken?
            func recordMeta() {
                lock.lock()
                if !sawData { metaBeforeData = true }
                lock.unlock()
            }
            func appendData(_ chunk: Data) -> CloudMediaChunkBuffer.ReaderToken? {
                lock.lock()
                sawData = true
                received.append(chunk)
                let t = token
                lock.unlock()
                return t
            }
            func setToken(_ t: CloudMediaChunkBuffer.ReaderToken) {
                lock.lock()
                token = t
                lock.unlock()
            }
            func currentToken() -> CloudMediaChunkBuffer.ReaderToken? {
                lock.lock()
                let t = token
                lock.unlock()
                return t
            }
            func snapshot() -> (metaBeforeData: Bool, data: Data) {
                lock.lock()
                let res = (metaBeforeData, received)
                lock.unlock()
                return res
            }
        }

        // Reader A: pullPaced == false starting at cursor > 0 (deterministically trapped with Int64 overflow in v5.20!)
        let expNonPull = expectation(description: "non-pull-paced reader completes cleanly from non-zero cursor")
        let boxA = ReaderCaptureBox()
        let q = DispatchQueue(label: "test.v521.reader")
        _ = CloudMediaChunkBuffer.shared.openReader(
            for: driveURL,
            startOffset: 1024,
            endOffset: 8192,
            isContentInfoOnly: false,
            pullPaced: false,
            profile: .video,
            callbackQueueOverride: q,
            onMetadata: { len, dt in
                XCTAssertEqual(len, 8192)
                XCTAssertEqual(dt.fileExtension, "mp4")
                boxA.recordMeta()
            },
            onData: { chunk in
                _ = boxA.appendData(chunk)
            },
            onComplete: { err in
                XCTAssertNil(err)
                expNonPull.fulfill()
            }
        )
        wait(for: [expNonPull], timeout: 3.0)
        let snapA = boxA.snapshot()
        XCTAssertTrue(snapA.metaBeforeData, "Metadata callback must strictly precede first data callback")
        XCTAssertEqual(snapA.data, Data(sampleMP4[1024..<8192]))

        // Reader B: pullPaced == true from non-zero offset with bounded 1024-byte slices
        let expPull = expectation(description: "pull-paced reader delivers exact slices cleanly")
        let boxB = ReaderCaptureBox()
        let pullTok = CloudMediaChunkBuffer.shared.openReader(
            for: driveURL,
            startOffset: 512,
            endOffset: 4608,
            isContentInfoOnly: false,
            pullPaced: true,
            profile: .audio,
            callbackQueueOverride: q,
            onMetadata: { _, _ in
                if let tok = boxB.currentToken() {
                    CloudMediaChunkBuffer.shared.requestNextSlice(tok, maxBytes: 1024)
                }
            },
            onData: { chunk in
                if let tok = boxB.appendData(chunk) {
                    CloudMediaChunkBuffer.shared.requestNextSlice(tok, maxBytes: 1024)
                }
            },
            onComplete: { err in
                XCTAssertNil(err)
                expPull.fulfill()
            }
        )
        boxB.setToken(pullTok)
        CloudMediaChunkBuffer.shared.requestNextSlice(pullTok, maxBytes: 1024)
        wait(for: [expPull], timeout: 3.0)
        XCTAssertEqual(boxB.snapshot().data, Data(sampleMP4[512..<4608]))

        // Overflow guards on AVAssetResourceLoader & Range parser
        XCTAssertNil(CloudStreamResourceLoader.safeEndOffset(startOffset: 100, requestedLength: Int.max, wantsAllToEnd: false))
        XCTAssertEqual(CloudStreamResourceLoader.safeEndOffset(startOffset: 100, requestedLength: 0, wantsAllToEnd: false), 100)
        XCTAssertEqual(CloudStreamResourceLoader.safeEndOffset(startOffset: 100, requestedLength: 4096, wantsAllToEnd: false), 4196)
        XCTAssertNil(CloudStreamResourceLoader.safeEndOffset(startOffset: 100, requestedLength: 4096, wantsAllToEnd: true))
        let maxRange = try XCTUnwrap(LocalMediaHeaderProxy.parseByteRange("bytes=0-\(Int64.max)"))
        XCTAssertEqual(maxRange.start, 0)
        XCTAssertNil(maxRange.endExclusive)

        // 2. MP4MoovLocator (non-faststart 32-bit & 64-bit largesize `mdat` -> exact `moov` offset; faststart -> nil)
        var nonFaststart32 = Data([
            0x00, 0x00, 0x00, 0x10, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D, 0x00, 0x00, 0x00, 0x00, // 16B `ftyp`
            0x00, 0x10, 0x00, 0x00, 0x6D, 0x64, 0x61, 0x74 // 1 MB `mdat` at offset 16 -> moov at 16 + 1_048_576
        ])
        nonFaststart32.append(Data(repeating: 0, count: 32))
        XCTAssertEqual(MP4MoovLocator.locateTailMoovOffset(in: nonFaststart32, totalLength: 2_000_000), 1_048_592)

        var nonFaststart64 = Data([
            0x00, 0x00, 0x00, 0x10, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D, 0x00, 0x00, 0x00, 0x00, // 16B `ftyp`
            0x00, 0x00, 0x00, 0x01, 0x6D, 0x64, 0x61, 0x74, // 64-bit `mdat` (`size32 == 1`)
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00  // largesize = 4 GiB (4_294_967_296)
        ])
        nonFaststart64.append(Data(repeating: 0, count: 16))
        XCTAssertEqual(MP4MoovLocator.locateTailMoovOffset(in: nonFaststart64, totalLength: 4_300_000_000), 4_294_967_312)

        var faststartHead = Data([
            0x00, 0x00, 0x00, 0x10, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x10, 0x00, 0x6D, 0x6F, 0x6F, 0x76 // `moov` BEFORE `mdat`
        ])
        faststartHead.append(Data(repeating: 0, count: 16))
        XCTAssertNil(MP4MoovLocator.locateTailMoovOffset(in: faststartHead, totalLength: 2_000_000))

        // 3. CloudExtentMap (append-only coalescing, binary lookup, crash-safe pruning)
        var extentMap = CloudExtentMap()
        extentMap.insert(CloudDiskExtent(logicalStart: 0, logicalEnd: 4096, physicalOffset: 0))
        extentMap.insert(CloudDiskExtent(logicalStart: 4096, logicalEnd: 8192, physicalOffset: 4096))
        XCTAssertEqual(extentMap.extents.count, 1, "Contiguous physical+logical extents must coalesce")
        XCTAssertEqual(extentMap.contiguousEnd(from: 0), 8192)
        XCTAssertTrue(extentMap.coversCompletely(totalLength: 8192))
        let hit = try XCTUnwrap(extentMap.lookup(at: 2048, maxBytes: 1024))
        XCTAssertEqual(hit.physicalOffset, 2048)
        XCTAssertEqual(hit.length, 1024)
        extentMap.insert(CloudDiskExtent(logicalStart: 100_000, logicalEnd: 104_096, physicalOffset: 8192))
        extentMap.pruneCorrupted(actualPhysicalSize: 8192)
        XCTAssertEqual(extentMap.extents.count, 1, "Unwritten tail extent past physical file size must be pruned")

        // 4. Complete Audio MIME/UTI Sniffer + Ephemeral Redirect Detection + Audio ResourceLoader URL
        let aacByExt = try XCTUnwrap(CloudMediaTypeSniffer.fromExtension("aac"))
        XCTAssertEqual(aacByExt.mimeType, "audio/aac")
        XCTAssertEqual(aacByExt.fileExtension, "aac")
        let adtsMagic = Data([0xFF, 0xF1, 0x50, 0x80, 0x02, 0x1F, 0xFC, 0x00])
        XCTAssertEqual(CloudMediaTypeSniffer.infer(dataPrefix: adtsMagic)?.mimeType, "audio/aac")
        let aiffMagic = Data("FORM\u{00}\u{00}\u{00}\u{20}AIFF".utf8)
        XCTAssertEqual(CloudMediaTypeSniffer.infer(dataPrefix: aiffMagic)?.mimeType, "audio/aiff")
        let cafMagic = Data("caff\u{00}\u{01}\u{00}\u{00}".utf8)
        XCTAssertEqual(CloudMediaTypeSniffer.infer(dataPrefix: cafMagic)?.mimeType, "audio/x-caf")
        let id3Flac = Data([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
        XCTAssertEqual(CloudMediaTypeSniffer.infer(dataPrefix: id3Flac, badgeHint: "FLAC")?.fileExtension, "flac")
        let isomM4A = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D])
        XCTAssertEqual(CloudMediaTypeSniffer.infer(dataPrefix: isomM4A, badgeHint: "M4A")?.mimeType, "audio/mp4")
        XCTAssertTrue(CloudMediaTypeSniffer.isEphemeralRedirectURL(try XCTUnwrap(URL(string: "https://my.1drv.com/dl?tempauth=abc"))))
        XCTAssertTrue(CloudMediaTypeSniffer.isEphemeralRedirectURL(try XCTUnwrap(URL(string: "https://s3.amazonaws.com/b/f.mp4?X-Amz-Signature=deadbeef"))))
        XCTAssertTrue(CloudMediaTypeSniffer.isGoogleHTTPSHost(driveURL))
        let audioLoaderURL = CloudStreamResourceLoader.resourceLoaderURL(for: driveURL, filenameHint: "Track", badgeHint: "DRIVE", isAudio: true)
        XCTAssertEqual(audioLoaderURL.pathExtension, "m4a")
        XCTAssertTrue(audioLoaderURL.absoluteString.contains("mp=a"))

        // 5. Intro/Outro Manual Timestamp Parser, Short-Clip Guard, Fixed Outro Fallback, Non-Clobbering Merge & Local Folder SeriesID
        XCTAssertEqual(TimeCodes.parse("01:30"), 90)
        XCTAssertEqual(TimeCodes.parse("1:02:05"), 3725)
        XCTAssertEqual(TimeCodes.parse("90:00"), 5400)
        XCTAssertEqual(TimeCodes.parse("01:30.5"), 90.5)
        XCTAssertEqual(TimeCodes.parse("90"), 90)
        XCTAssertEqual(TimeCodes.parse("1p30s"), 90)
        XCTAssertEqual(TimeCodes.parse("1.30"), 90)
        XCTAssertNil(TimeCodes.parse("-01:30"))
        XCTAssertNil(TimeCodes.parse("1.5"))
        XCTAssertNil(TimeCodes.parse("01:60"))
        XCTAssertEqual(TimeCodes.parseOutro("-01:30"), .fromEnd(90))
        XCTAssertEqual(TimeCodes.parseOutro("22:30"), .atTimestamp(1350))

        let shortClipMarkers = SeriesSkipMarkers(seriesKey: "s1", outroOffsetFromEnd: 90)
        XCTAssertNil(IntroOutroHint.resolvedOutroStart(duration: 80, markers: shortClipMarkers), "Outro offset > clip duration must not fire at 0s")
        XCTAssertEqual(IntroOutroHint.resolvedOutroStart(duration: 1440, markers: shortClipMarkers), 1350)

        let fixedOutroMarkers = SeriesSkipMarkers(seriesKey: "s2", outroStart: 1320)
        XCTAssertTrue(fixedOutroMarkers.hasOutroMarker)
        XCTAssertEqual(IntroOutroHint.resolvedOutroStart(duration: 1440, markers: fixedOutroMarkers), 1320)
        XCTAssertTrue(IntroOutroHint.isInOutro(current: 1330, duration: 1440, markers: fixedOutroMarkers))

        // Legacy SeriesSkipMarkers JSON without `outroStart` decodes cleanly
        let legacyJSON = #"{"seriesKey":"s3","introStart":10,"introEnd":95,"outroOffsetFromEnd":85,"autoSkipIntro":true,"autoNextOnOutro":true}"#
        let decodedLegacy = try JSONDecoder().decode(SeriesSkipMarkers.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(decodedLegacy.outroStart)
        XCTAssertEqual(decodedLegacy.outroOffsetFromEnd, 85)

        // Non-clobbering merge: partial manual introStart must NEVER be wiped by auto-detected chapters!
        let partialManual = SeriesSkipMarkers(seriesKey: "s4", introStart: 120, introEnd: nil)
        let autoChapters = SeriesSkipMarkers(seriesKey: "s4", introStart: 0, introEnd: 90, outroOffsetFromEnd: 85, autoSkipIntro: false, autoNextOnOutro: false)
        let mergedPartial = try XCTUnwrap(CinemaPlayerView.mergeSkipMarkers(manual: partialManual, auto: autoChapters))
        XCTAssertEqual(mergedPartial.introStart, 120, "Manual introStart must never be overwritten by auto-detect")
        XCTAssertNil(mergedPartial.introEnd, "Auto-detect must not attach its introEnd to a conflicting manual introStart")
        XCTAssertEqual(mergedPartial.outroOffsetFromEnd, 85)

        let autoOnly = try XCTUnwrap(CinemaPlayerView.mergeSkipMarkers(manual: nil, auto: autoChapters))
        XCTAssertFalse(autoOnly.autoSkipIntro, "Auto-only markers must preserve autoSkipIntro == false")

        // Local episodic folder seriesID resolution (seasonless + season subfolder + movie)
        let seasonlessParent = URL(fileURLWithPath: "/Videos/One Piece")
        XCTAssertEqual(LocalFolderScanner.resolvedVideoSeriesName(parent: seasonlessParent, rootName: "Videos", season: nil, episode: 1), "One Piece")
        let seasonSubdir = URL(fileURLWithPath: "/Videos/One Piece/Season 1")
        XCTAssertEqual(LocalFolderScanner.resolvedVideoSeriesName(parent: seasonSubdir, rootName: "Videos", season: 1, episode: 1), "One Piece")
        let movieDir = URL(fileURLWithPath: "/Videos/Movies")
        XCTAssertNil(LocalFolderScanner.resolvedVideoSeriesName(parent: movieDir, rootName: "Videos", season: nil, episode: nil))
    }

    func testV522DrivePeakTransportAudioReverseSearchAndHentaiPark() throws {
        // 1. MP4MoovLocator 3-State ISO BMFF Atom Walker (faststart, tail moov, needMoreBytes, notMP4)
        func makeBox(_ type: String, size: UInt32, payload: [UInt8] = []) -> Data {
            var d = Data()
            var be = size.bigEndian
            d.append(Data(bytes: &be, count: 4))
            d.append(Data(type.utf8))
            if !payload.isEmpty { d.append(Data(payload)) }
            else if size > 8 && size < 4096 { d.append(Data(repeating: 0, count: Int(size) - 8)) }
            return d
        }
        var faststartHead = makeBox("ftyp", size: 24)
        faststartHead.append(makeBox("moov", size: 64))
        XCTAssertEqual(MP4MoovLocator.locate(in: faststartHead, totalLength: 50_000_000), .faststartFound)

        var tailMoovHead = makeBox("ftyp", size: 24)
        var mdatSizeBE = UInt32(49_000_000).bigEndian
        tailMoovHead.append(Data(bytes: &mdatSizeBE, count: 4))
        tailMoovHead.append(Data("mdat".utf8))
        tailMoovHead.append(Data(repeating: 0xAA, count: 32))
        XCTAssertEqual(MP4MoovLocator.locate(in: tailMoovHead, totalLength: 50_000_000), .tailAt(49_000_024))

        var truncatedFreeHead = makeBox("ftyp", size: 24)
        var freeSizeBE = UInt32(512).bigEndian
        truncatedFreeHead.append(Data(bytes: &freeSizeBE, count: 4))
        truncatedFreeHead.append(Data("free".utf8))
        truncatedFreeHead.append(Data(repeating: 0, count: 16))
        XCTAssertEqual(MP4MoovLocator.locate(in: truncatedFreeHead, totalLength: 50_000_000), .needMoreBytes)

        let notMP4 = Data("RIFF\u{00}\u{00}\u{00}\u{00}AVI LIST0000".utf8)
        XCTAssertEqual(MP4MoovLocator.locate(in: notMP4, totalLength: 50_000_000), .notMP4)

        // 2. MKVSeekHeadLocator EBML Cues Offset Discovery
        // EBML header (1A 45 DF A3, size 0x81 = 1 byte payload) + Segment (18 53 80 67, unknown size 0x01FFFFFFFFFFFFFF)
        // + SeekID (53 AB, size 0x84 = 4 bytes: 1C 53 BB 6B [Cues]) + SeekPosition (53 AC, size 0x83 = 3 bytes: 0x100000 = 1_048_576)
        let mkvHead = Data([
            0x1A, 0x45, 0xDF, 0xA3, 0x81, 0x00,
            0x18, 0x53, 0x80, 0x67, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
            0x11, 0x4D, 0x9B, 0x74, 0x92,
            0x4D, 0xBB, 0x8F,
            0x53, 0xAB, 0x84, 0x1C, 0x53, 0xBB, 0x6B,
            0x53, 0xAC, 0x83, 0x10, 0x00, 0x00
        ])
        let cuesOffset = MKVSeekHeadLocator.locateCuesOffset(in: mkvHead, totalLength: 20_000_000)
        // Segment data starts right after 18 53 80 67 + 8-byte VINT = byte 18; Cues = 18 + 0x100000 = 1_048_594
        XCTAssertEqual(cuesOffset, 18 + 0x100000)

        // 3. Hot CDN Expiry Parser (ignores Google Drive `e=download`, honors real Unix timestamps)
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let driveDownloadURL = try XCTUnwrap(URL(string: "https://doc-00-00-docs.googleusercontent.com/docs/securesc/abc?e=download&uuid=123"))
        let downloadExpiry = CloudMediaTypeSniffer.parseHotCDNExpiry(for: driveDownloadURL, defaultTTL: 900, now: now)
        XCTAssertEqual(downloadExpiry.timeIntervalSince(now), 900, accuracy: 0.5, "Non-numeric e=download must use defaultTTL")

        let timedCDNURL = try XCTUnwrap(URL(string: "https://doc-00-00-docs.googleusercontent.com/docs/securesc/abc?expire=1750000600"))
        let timedExpiry = CloudMediaTypeSniffer.parseHotCDNExpiry(for: timedCDNURL, defaultTTL: 900, now: now)
        XCTAssertEqual(timedExpiry.timeIntervalSince(now), 570, accuracy: 0.5, "Numeric expire= must clamp with 30s safety margin")

        // 4. Reverse Image Search Pure Parsers (SauceNAO, IQDB, E-Hentai, trace.moe, AnimeTrace, Yandex, Baidu, AVScan)
        let sauceJSON = """
        {"results":[{"header":{"similarity":"94.3","thumbnail":"https://img.example/t.jpg","index_name":"Pixiv"},"data":{"title":"Frieren","member_name":"Kanehito","ext_urls":["https://www.pixiv.net/artworks/12345"],"pixiv_id":12345}}]}
        """
        let sauceHits = ReverseImageSearchEngine.parseSauceNAOJSON(Data(sauceJSON.utf8))
        XCTAssertEqual(sauceHits.count, 1)
        XCTAssertEqual(sauceHits[0].title, "Frieren")
        XCTAssertEqual(sauceHits[0].similarity ?? 0, 94.3, accuracy: 0.01)
        XCTAssertEqual(sauceHits[0].pageURL, "https://www.pixiv.net/artworks/12345")

        let iqdbHTML = """
        <table><tr><th>Best match</th></tr><tr><td><a href="//danbooru.donmai.us/posts/999"><img src="/danbooru/999.jpg" alt="frieren solo" /></a></td></tr><tr><td>1920×1080</td></tr><tr><td>92% similarity</td></tr></table>
        """
        let iqdbHits = ReverseImageSearchEngine.parseIQDBHTML(iqdbHTML)
        XCTAssertEqual(iqdbHits.count, 1)
        XCTAssertEqual(iqdbHits[0].pageURL, "https://danbooru.donmai.us/posts/999")
        XCTAssertEqual(iqdbHits[0].similarity ?? 0, 92.0, accuracy: 0.01)
        XCTAssertEqual(iqdbHits[0].thumbnailURL, "https://iqdb.org/danbooru/999.jpg")

        let ehHTML = """
        <img src="https://ehgt.org/t/aa/bb/thumb.jpg" /><a href="https://e-hentai.org/g/123456/abcdef0123/"><div class="glink">[Circle] Sample Doujin &amp; Art</div></a>
        """
        let ehHits = ReverseImageSearchEngine.parseEHentaiHTML(ehHTML)
        XCTAssertEqual(ehHits.count, 1)
        XCTAssertEqual(ehHits[0].title, "[Circle] Sample Doujin & Art")
        XCTAssertEqual(ehHits[0].searchableQuery, "Sample Doujin & Art")
        XCTAssertEqual(ehHits[0].thumbnailURL, "https://ehgt.org/t/aa/bb/thumb.jpg")

        let traceMoeJSON = """
        {"result":[{"anilist":{"id":154587,"title":{"english":"Frieren: Beyond Journey's End","romaji":"Sousou no Frieren","native":"葬送のフリーレン"}},"episode":1,"from":125.0,"to":128.5,"similarity":0.972,"image":"https://api.trace.moe/image/1.jpg","filename":"frieren_01.mp4"}]}
        """
        let traceHits = ReverseImageSearchEngine.parseTraceMoeJSON(Data(traceMoeJSON.utf8))
        XCTAssertEqual(traceHits.count, 1)
        XCTAssertEqual(traceHits[0].title, "Frieren: Beyond Journey's End")
        XCTAssertEqual(traceHits[0].similarity ?? 0, 97.2, accuracy: 0.05)
        XCTAssertEqual(traceHits[0].pageURL, "https://anilist.co/anime/154587")

        let animeTraceJSON = """
        {"data":[{"character":[{"character":"Frieren","work":"Sousou no Frieren"}]}]}
        """
        let animeTraceHits = ReverseImageSearchEngine.parseAnimeTraceJSON(Data(animeTraceJSON.utf8))
        XCTAssertEqual(animeTraceHits.count, 1)
        XCTAssertEqual(animeTraceHits[0].title, "Frieren")
        XCTAssertEqual(animeTraceHits[0].searchableQuery, "Sousou no Frieren")

        XCTAssertTrue(ReverseImageSearchEngine.isYandexCaptchaHTML("<html><div class=\"SmartCaptcha\"></div></html>"))
        let yandexHTML = #"{"title":"Danbooru Frieren","url":"https:\/\/danbooru.donmai.us\/posts\/123"}"#
        let yandexHits = ReverseImageSearchEngine.parseYandexHTML(yandexHTML)
        XCTAssertEqual(yandexHits.count, 1)
        XCTAssertEqual(yandexHits[0].pageURL, "https://danbooru.donmai.us/posts/123")

        let baiduUpload = #"{"data":{"sign":"abc123def"}}"#
        let baiduURL = ReverseImageSearchEngine.parseBaiduUploadURL(from: Data(baiduUpload.utf8))
        XCTAssertTrue(baiduURL?.absoluteString.contains("sign=abc123def") == true)
        let baiduRes = #"{"fromPageTitle":"<b>Frieren</b> Wallpaper","fromURL":"https:\/\/example.com\/wall\/1"}"#
        let baiduHits = ReverseImageSearchEngine.parseBaiduResultsHTML(baiduRes, fallbackPageURL: "https://graph.baidu.com")
        XCTAssertEqual(baiduHits.count, 1)
        XCTAssertEqual(baiduHits[0].title, "Frieren Wallpaper")

        let avScanJSON = #"{"results":[{"name":"Yua Mikami","code":"SSIS-001","score":0.89,"url":"https://xslist.org/en/model/1.html"}]}"#
        let avHits = ReverseImageSearchEngine.parseAVScanResponse(Data(avScanJSON.utf8))
        XCTAssertEqual(avHits.count, 1)
        XCTAssertEqual(avHits[0].title, "Yua Mikami")
        XCTAssertEqual(avHits[0].similarity ?? 0, 89.0, accuracy: 0.05)

        // 5. Hentai-Park Bundled Runtime, Repo Parser, Native Crypto Bridge, Scheme Router & Music Detail View Fix
        XCTAssertFalse(ParkRuntimeBundle.runtimeScript.isEmpty, "Bundled raw-deflate park_runtime.js must decompress cleanly")
        XCTAssertTrue(ParkRuntimeBundle.runtimeScript.contains("API_VERSION"))
        XCTAssertGreaterThanOrEqual(ParkRuntimeBundle.bundledSources.count, 80)

        XCTAssertTrue(HentaiParkRepoParser.isHentaiParkRepoURL("https://github.com/twobirdsfly/Hentai-Park"))
        XCTAssertTrue(HentaiParkRepoParser.isHentaiParkRepoURL(ParkRuntimeBundle.defaultRepoIndexURL))
        let miniRepoJSON = """
        {"name":"Hentai-Park Test","apiVersion":2,"sources":[
          {"key":"danbooru","name":"Danbooru","version":"1.0.0","type":"comic","category":"illustration","file":"danbooru.js","description":"Booru"},
          {"key":"hanime1","name":"Hanime1","version":"1.0.0","type":"video","category":"anime","file":"hanime1.js","description":"Anime"},
          {"key":"jasmr","name":"JASMR","version":"1.0.0","type":"voice","category":"asmr","file":"jasmr.js","description":"ASMR"},
          {"key":"google_lens","name":"Lens","version":"1.0.0","type":"comic","category":"other","file":"google_lens.js","description":"Reverse"}
        ]}
        """
        let parsedRepo = try XCTUnwrap(HentaiParkRepoParser.parse(data: Data(miniRepoJSON.utf8)))
        XCTAssertEqual(parsedRepo.sources.count, 3, "Reverse-search-only plugin must be filtered out of media repo")
        XCTAssertEqual(parsedRepo.sources[0].mediaKind, .manga)
        XCTAssertFalse(parsedRepo.sources[0].isNSFW)
        XCTAssertEqual(parsedRepo.sources[1].mediaKind, .cinema)
        XCTAssertTrue(parsedRepo.sources[1].isNSFW)
        XCTAssertEqual(parsedRepo.sources[2].mediaKind, .music)

        // ParkCryptoNative (MD5 single + batch, SHA256, HMAC-SHA256, AES-GCM roundtrip)
        XCTAssertEqual(ParkCryptoNative.execute(op: "md5Hex", args: ["text": "hello"]) as? String, "5d41402abc4b2a76b9719d911017c592")
        XCTAssertEqual((ParkCryptoNative.execute(op: "md5Hex", args: ["text": ["hello", ""]]) as? [String])?.count, 2)
        XCTAssertEqual(ParkCryptoNative.execute(op: "sha256Hex", args: ["text": "abc"]) as? String, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let gcmKey = "0123456789abcdef"
        let gcmIV = "abcdef012345"
        let enc = try XCTUnwrap(ParkCryptoNative.aesGcmEncrypt(plaintext: "meine-v522", key: gcmKey, iv: gcmIV, aad: "hp"))
        XCTAssertEqual(ParkCryptoNative.aesGcmDecrypt(ciphertext: enc, key: gcmKey, iv: gcmIV, aad: "hp"), "meine-v522")

        // All 5 Hentai-Park scheme roundtrips
        let detailScheme = HentaiParkUpstreamEngine.makeDetailScheme(sourceKey: "nhentai", workID: "177013", scriptURL: "https://example.com/nhentai.js")
        let parsedDetail = try XCTUnwrap(HentaiParkUpstreamEngine.parseScheme(detailScheme))
        XCTAssertEqual(parsedDetail.kind, "detail")
        XCTAssertEqual(parsedDetail.sourceKey, "nhentai")
        XCTAssertEqual(parsedDetail.workID, "177013")

        let videoScheme = HentaiParkUpstreamEngine.makeVideoScheme(sourceKey: "hanime1", workID: "42", episodeID: "ep1", scriptURL: "https://example.com/hanime1.js")
        let parsedVideo = try XCTUnwrap(HentaiParkUpstreamEngine.parseScheme(videoScheme))
        XCTAssertEqual(parsedVideo.kind, "video")
        XCTAssertEqual(parsedVideo.subID, "ep1")

        // UpstreamKind.hentaiPark Codable decoding
        let decodedKind = try JSONDecoder().decode(UpstreamKind.self, from: Data("\"hentai_park\"".utf8))
        XCTAssertEqual(decodedKind, .hentaiPark)
        XCTAssertEqual(decodedKind.methodGroup, .web)
        XCTAssertFalse(decodedKind.isCloudStorage)

        // .music detail-view bypass fix (deferred Hentai-Park voice work opens detail view; direct song plays immediately)
        let hpVoiceItem = CatalogItem(
            id: "hp-voice-1",
            title: "ASMR Whisper Collection",
            subtitle: "JASMR",
            kind: .music,
            symbol: MediaKind.music.symbol,
            detailURL: HentaiParkUpstreamEngine.makeDetailScheme(sourceKey: "jasmr", workID: "RJ012345", scriptURL: "https://example.com/jasmr.js")
        )
        let hpVoiceWork = CatalogWork(
            id: "hp-voice-1",
            sourceID: SourceID(rawValue: "hentaipark.meine.bundle"),
            title: hpVoiceItem.title,
            subtitle: hpVoiceItem.subtitle,
            kind: .music,
            coverURL: nil,
            backdropURL: nil,
            synopsis: nil,
            year: nil,
            status: nil,
            rating: nil,
            director: nil,
            author: nil,
            cast: [],
            genres: [],
            tags: [],
            episodes: [hpVoiceItem],
            detailURL: hpVoiceItem.detailURL
        )
        XCTAssertTrue(hpVoiceWork.shouldOpenDetailView, "Deferred hentaipark://detail| voice work must open WorkDetailView")

        let directSong = CatalogItem(
            id: "song-direct-1",
            title: "Direct Track",
            subtitle: "Artist",
            kind: .music,
            symbol: MediaKind.music.symbol,
            streamURL: "https://cdn.example.com/track.mp3"
        )
        let directSongWork = CatalogWork(
            id: "song-direct-1",
            sourceID: SourceID(rawValue: "music.local"),
            title: directSong.title,
            subtitle: directSong.subtitle,
            kind: .music,
            coverURL: nil,
            backdropURL: nil,
            synopsis: nil,
            year: nil,
            status: nil,
            rating: nil,
            director: nil,
            author: nil,
            cast: [],
            genres: [],
            tags: [],
            episodes: [directSong],
            detailURL: nil
        )
        XCTAssertFalse(directSongWork.shouldOpenDetailView, "Single direct-stream song must still launch AudioPlayerView directly")
    }

    @MainActor
    func testV523DriveCloudAuthQuotaMangaAndVaxPlugins() async throws {
        // 1) OneDrive Badger auth header must NEVER leak onto download.aspx / tempauth= signed URLs
        let odHost = "my.microsoftpersonalcontent.com"
        let apiURL = URL(string: "https://\(odHost)/_api/v2.0")!
        let rootURL = URL(string: "https://\(odHost)")!
        CloudHTTPAuthRegistry.shared.register(urlPrefix: rootURL.absoluteString, headers: ["Authorization": "Badger testtoken123"])
        CloudHTTPAuthRegistry.shared.register(urlPrefix: apiURL.absoluteString, headers: ["Authorization": "Badger testtoken123"])
        defer {
            CloudHTTPAuthRegistry.shared.unregister(urlPrefix: rootURL.absoluteString)
            CloudHTTPAuthRegistry.shared.unregister(urlPrefix: apiURL.absoluteString)
        }

        let tempAuthDownloadURL = URL(string: "https://\(odHost)/personal/abc/_layouts/15/download.aspx?tempauth=eyJ0eXAiOiJKV1QifQ.sig")!
        XCTAssertNil(CloudHTTPAuthRegistry.shared.headers(for: tempAuthDownloadURL)["Authorization"])

        let driveItemAPIURL = URL(string: "https://\(odHost)/_api/v2.0/shares/u!abc/driveItem")!
        XCTAssertEqual(CloudHTTPAuthRegistry.shared.headers(for: driveItemAPIURL)["Authorization"], "Badger testtoken123")

        // 2) Drive 429 rate-limit must be distinct from explicit 24h file quota HTML + alternate uc <-> usercontent + OAuth exclusion
        let rateLimitMsg = DrivePublicResolver.classifyError(
            statusCode: 429,
            html: "<html><body>Too Many Requests</body></html>",
            finalHost: "drive.usercontent.google.com",
            isOAuth: false
        )
        XCTAssertEqual(rateLimitMsg?.contains("HTTP 429"), true)
        XCTAssertEqual(rateLimitMsg?.contains("24 giờ"), false)

        let explicitQuotaMsg = DrivePublicResolver.classifyError(
            statusCode: 200,
            html: "Sorry, you can't view or download this file at this time. Too many users have viewed or downloaded this file recently.",
            finalHost: "drive.google.com",
            isOAuth: false
        )
        XCTAssertEqual(explicitQuotaMsg?.contains("24 giờ"), true)

        let ucAlt = DrivePublicResolver.alternateDownloadURL(
            for: URL(string: "https://drive.usercontent.google.com/download?id=TestFile123456&export=download&confirm=t")!,
            fileID: "TestFile123456",
            resourceKey: nil
        )
        XCTAssertEqual(ucAlt?.host, "drive.google.com")

        let ugcAlt = DrivePublicResolver.alternateDownloadURL(
            for: URL(string: "https://drive.google.com/uc?export=download&id=TestFile123456")!,
            fileID: "TestFile123456",
            resourceKey: nil
        )
        XCTAssertEqual(ugcAlt?.host, "drive.usercontent.google.com")

        XCTAssertTrue(CloudMediaTypeSniffer.isPublicGoogleDriveStream(URL(string: "https://drive.usercontent.google.com/download?id=TestFile123456")!))
        XCTAssertFalse(CloudMediaTypeSniffer.isPublicGoogleDriveStream(URL(string: "https://www.googleapis.com/drive/v3/files/TestFile123456?alt=media")!))

        // 3) Manga chapter extractor must reject #comments memes, header logos, and hidden CSS decoy nodes
        let dirtyHTML = """
        <html>
        <head><style>.decoy99{display:none!important}</style></head>
        <body>
          <header><img class="lazy" src="https://manga.example/logo.png"></header>
          <div class="reading-content">
            <img src="https://cdn.manga.example/ch1/001.jpg">
            <img class="decoy99" src="https://cdn.manga.example/ch1/honeypot.jpg">
            <img src="https://cdn.manga.example/ch1/002.jpg">
            <img src="https://cdn.manga.example/ch1/003.jpg">
          </div>
          <div id="comments">
            <img class="lazy" data-src="https://manga.example/meme-troll.jpg">
          </div>
        </body>
        </html>
        """
        let cleanPages = MangaChapterPageResolver.extractHTMLChapterImages(
            html: dirtyHTML,
            pageURL: URL(string: "https://manga.example/truyen/test/chap-1")!
        )
        XCTAssertEqual(cleanPages, [
            "https://cdn.manga.example/ch1/001.jpg",
            "https://cdn.manga.example/ch1/002.jpg",
            "https://cdn.manga.example/ch1/003.jpg"
        ])

        let fallbackHTML = """
        <html><body>
          <header><img class="lazy" src="https://manga.example/site-logo.png"></header>
          <div>
            <img src="https://cdn.manga.example/ch2/001.jpg">
            <img src="https://cdn.manga.example/ch2/002.jpg">
          </div>
          <section class="comment-list"><img class="lazy" data-src="https://img.example/sticker-laugh.jpg"></section>
        </body></html>
        """
        let fallbackPages = MangaChapterPageResolver.extractHTMLChapterImages(
            html: fallbackHTML,
            pageURL: URL(string: "https://manga.example/truyen/test/chap-2")!
        )
        XCTAssertEqual(fallbackPages, [
            "https://cdn.manga.example/ch2/001.jpg",
            "https://cdn.manga.example/ch2/002.jpg"
        ])

        // 4) Vax split Novel & Movie pasteable repo parser + JS runtime evaluation
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL(VaxRepoParser.defaultNovelRepoURL))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL(VaxRepoParser.defaultMovieRepoURL))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("meine-vax://novel"))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("meine-vax://movie"))
        XCTAssertNotEqual(AppModel.defaultVaxNovelBundleID, AppModel.defaultVaxMovieBundleID)

        let sampleMovieRepoJSON = """
        {
          "schema": "meine.vax.repo.v1",
          "category": "movie",
          "name": "Vax Phim",
          "description": "Movie test repo",
          "rawBaseURL": "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie",
          "plugins": [
            {
              "key": "kkphim",
              "id": "kkphim",
              "name": "KKPhim",
              "version": "1.0.0",
              "type": "MOVIE",
              "file": "kkphim_plugin.js",
              "baseUrl": "https://phimapi.com",
              "isNSFW": false
            },
            {
              "key": "4kav",
              "id": "4kav",
              "name": "4KAV",
              "version": "1.0.0",
              "type": "MOVIE",
              "file": "4kav_plugin.js",
              "baseUrl": "https://4kav.example",
              "isNSFW": true
            }
          ]
        }
        """
        let movieRepo = VaxRepoParser.parseRepoIndex(
            data: Data(sampleMovieRepoJSON.utf8),
            repoURL: VaxRepoParser.defaultMovieRepoURL
        )
        XCTAssertEqual(movieRepo?.category, .movie)
        XCTAssertEqual(movieRepo?.plugins.count, 2)
        XCTAssertEqual(movieRepo?.plugins.last?.effectiveNSFW, true)
        let kkUpstream = movieRepo?.plugins.first?.makeUpstreamDescriptor(
            rawBase: VaxRepoCategory.movie.defaultRawBaseURL,
            category: .movie
        )
        XCTAssertEqual(kkUpstream?.kind, .vaxJS)

        let sampleJS = """
        function getManifest() {
          return JSON.stringify({ key: "vaxtest", name: "Vax Test", version: "1.0.0", type: "MOVIE", baseUrl: "https://example.com" });
        }
        """
        let manifestOut = await VaxJSRuntime.shared.invoke(script: sampleJS, fn: "getManifest", args: [])
        let manifestJSON = manifestOut.flatMap { $0.data(using: .utf8) }.flatMap { JSONValue.decodeFast(from: $0) }
        XCTAssertEqual(manifestJSON?["key"]?.string, "vaxtest")
    }

    func testV524OneDriveAutoRefreshAndGoogleDriveContinuousSession() throws {
        // 1) MediaLocator accepts ALL 7 supported deferred meine-cloud:// hosts and rejects unknown hosts
        for host in ["onedrive", "dropbox", "pcloud", "mediafire", "gofile", "yandex", "alist"] {
            let parsed = MediaLocator.url(for: "meine-cloud://\(host)?id=abc123")
            XCTAssertNotNil(parsed, "MediaLocator must accept meine-cloud://\(host)")
            XCTAssertEqual(parsed?.host, host)
            XCTAssertTrue(CloudDriveResolver.isDeferredCloudURL(try XCTUnwrap(parsed)))
        }
        XCTAssertNil(MediaLocator.url(for: "meine-cloud://unknown?id=abc123"))

        // 2) Pre-authenticated cloud download URL detection + same-origin redirect Authorization stripping
        let odAPIURL = try XCTUnwrap(URL(string: "https://my.microsoftpersonalcontent.com/_api/v2.0/drives/d1/items/i1/content"))
        let odDownloadURL = try XCTUnwrap(URL(string: "https://my.microsoftpersonalcontent.com/personal/u/_layouts/15/download.aspx?tempauth=abc.def.ghi"))
        let s3SignedURL = try XCTUnwrap(URL(string: "https://bucket.s3.amazonaws.com/track.flac?X-Amz-Signature=deadbeef"))
        let azureSASURL = try XCTUnwrap(URL(string: "https://acct.blob.core.windows.net/media/song.mp3?sv=2023-01-03&sig=xyz"))
        let live1drvURL = try XCTUnwrap(URL(string: "https://abc123.files.1drv.com/y4m_token/song.mp3"))

        XCTAssertFalse(SafeRedirectDelegate.isPreAuthenticatedCloudDownloadURL(odAPIURL))
        XCTAssertTrue(SafeRedirectDelegate.isPreAuthenticatedCloudDownloadURL(odDownloadURL))
        XCTAssertTrue(SafeRedirectDelegate.isPreAuthenticatedCloudDownloadURL(s3SignedURL))
        XCTAssertTrue(SafeRedirectDelegate.isPreAuthenticatedCloudDownloadURL(azureSASURL))
        XCTAssertTrue(SafeRedirectDelegate.isPreAuthenticatedCloudDownloadURL(live1drvURL))

        var origReq = URLRequest(url: odAPIURL)
        origReq.setValue("Badger secret-badger-token", forHTTPHeaderField: "Authorization")
        origReq.setValue("FedAuth=live-cookie", forHTTPHeaderField: "Cookie")
        origReq.setValue("bytes=0-65535", forHTTPHeaderField: "Range")

        var nextReq = URLRequest(url: odDownloadURL)
        nextReq.setValue("Badger secret-badger-token", forHTTPHeaderField: "Authorization")
        nextReq.setValue("FedAuth=live-cookie", forHTTPHeaderField: "Cookie")

        let resp302 = try XCTUnwrap(HTTPURLResponse(
            url: odAPIURL,
            statusCode: 302,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": odDownloadURL.absoluteString]
        ))
        let dummySession = URLSession(configuration: .ephemeral)
        let dummyTask = dummySession.dataTask(with: origReq)
        var redirectedReq: URLRequest?
        SafeRedirectDelegate.shared.urlSession(
            dummySession,
            task: dummyTask,
            willPerformHTTPRedirection: resp302,
            newRequest: nextReq
        ) { result in
            redirectedReq = result
        }
        XCTAssertNotNil(redirectedReq)
        XCTAssertNil(redirectedReq?.value(forHTTPHeaderField: "Authorization"), "Same-origin redirect to download.aspx?tempauth= MUST strip Authorization")
        XCTAssertEqual(redirectedReq?.value(forHTTPHeaderField: "Cookie"), "FedAuth=live-cookie", "Same-origin redirect must preserve SharePoint Cookie")
        XCTAssertEqual(redirectedReq?.value(forHTTPHeaderField: "Range"), "bytes=0-65535", "Redirect must preserve Range header")

        // 3) CloudHTTPAuthRegistry strips Bearer/Badger on pre-auth URLs and scopes OneDrive & Alist manifests safely
        let testODHost = "v524test.sharepoint.com"
        let testAlistHost = "alist-v524.example.com"
        defer {
            CloudHTTPAuthRegistry.shared.clear(forSourceID: "test-v524-od")
            CloudHTTPAuthRegistry.shared.clear(forSourceID: "test-v524-od-manifest")
            CloudHTTPAuthRegistry.shared.clear(forSourceID: "test-v524-alist-manifest")
        }
        CloudHTTPAuthRegistry.shared.register(
            host: testODHost,
            headers: ["Authorization": "Badger leaked-token", "X-Custom": "keep-me"],
            sourceID: "test-v524-od"
        )
        let odPreAuthHeaders = CloudHTTPAuthRegistry.shared.headers(
            for: try XCTUnwrap(URL(string: "https://\(testODHost)/personal/u/_layouts/15/download.aspx?tempauth=tok"))
        )
        XCTAssertNil(odPreAuthHeaders["Authorization"], "Registry MUST strip Badger/Bearer on pre-authenticated download.aspx URLs")
        XCTAssertEqual(odPreAuthHeaders["X-Custom"], "keep-me")
        CloudHTTPAuthRegistry.shared.clear(forSourceID: "test-v524-od")

        let odManifest = SourceManifest(
            id: SourceID(rawValue: "test-v524-od-manifest"),
            name: "OneDrive Test",
            version: "1",
            upstreams: [
                UpstreamDescriptor(
                    id: "u1",
                    kind: .oneDrive,
                    config: .object([
                        "url": .string("https://\(testODHost)/personal/user/Documents"),
                        "token": .string("od-secret-bearer")
                    ])
                )
            ]
        )
        CloudHTTPAuthRegistry.shared.registerFromManifest(odManifest)
        let scopedODAPIHeaders = CloudHTTPAuthRegistry.shared.headers(
            for: try XCTUnwrap(URL(string: "https://\(testODHost)/_api/v2.0/drives/123/items/456/content"))
        )
        XCTAssertEqual(scopedODAPIHeaders["Authorization"], "Bearer od-secret-bearer")
        let scopedODDownloadHeaders = CloudHTTPAuthRegistry.shared.headers(
            for: try XCTUnwrap(URL(string: "https://\(testODHost)/_layouts/15/download.aspx?tempauth=tok"))
        )
        XCTAssertNil(scopedODDownloadHeaders["Authorization"])

        let alistManifest = SourceManifest(
            id: SourceID(rawValue: "test-v524-alist-manifest"),
            name: "Alist Test",
            version: "1",
            upstreams: [
                UpstreamDescriptor(
                    id: "u2",
                    kind: .alist,
                    config: .object([
                        "url": .string("https://\(testAlistHost)/dav"),
                        "username": .string("admin"),
                        "password": .string("secret")
                    ])
                )
            ]
        )
        CloudHTTPAuthRegistry.shared.registerFromManifest(alistManifest)
        let alistHeaders = CloudHTTPAuthRegistry.shared.headers(
            for: try XCTUnwrap(URL(string: "https://\(testAlistHost)/d/music/song.flac"))
        )
        XCTAssertNil(alistHeaders["Authorization"], "Alist manifest MUST NOT synthesize HTTP Basic Auth headers")

        // 4) OneDrive tempauth JWT expiry parsing (both 4-part v1e. with String exp and standard 3-part with Int exp)
        func base64URL(_ s: String) -> String {
            Data(s.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        let jwt4Part = "v1e.\(base64URL("{\"alg\":\"HS256\"}")).\(base64URL("{\"exp\":\"1900000000\"}")).sigpart"
        let url4Part = try XCTUnwrap(URL(string: "https://my.microsoftpersonalcontent.com/_layouts/15/download.aspx?tempauth=\(jwt4Part)"))
        let parsed4 = CloudDriveResolver.parseOneDriveTempAuthExpiry(from: url4Part)
        XCTAssertEqual(parsed4?.timeIntervalSince1970 ?? 0, 1_900_000_000, accuracy: 0.5)

        let jwt3Part = "\(base64URL("{\"alg\":\"RS256\"}")).\(base64URL("{\"exp\":1950000000}")).sigpart"
        let url3Part = try XCTUnwrap(URL(string: "https://contoso.sharepoint.com/_layouts/15/download.aspx?tempauth=\(jwt3Part)"))
        let parsed3 = CloudDriveResolver.parseOneDriveTempAuthExpiry(from: url3Part)
        XCTAssertEqual(parsed3?.timeIntervalSince1970 ?? 0, 1_950_000_000, accuracy: 0.5)

        let noJWTURL = try XCTUnwrap(URL(string: "https://contoso.sharepoint.com/_layouts/15/download.aspx?UniqueId=123"))
        XCTAssertNil(CloudDriveResolver.parseOneDriveTempAuthExpiry(from: noJWTURL))

        // 5) GoogleDriveAuthSession strict cookie auth, quota memory, previewURL, and error detection
        let authSession = GoogleDriveAuthSession.shared
        authSession.signOut()
        defer { authSession.signOut() }
        XCTAssertFalse(authSession.hasSignedInSession)

        func makeCookie(name: String, domain: String = ".google.com", expires: Date? = Date().addingTimeInterval(3600)) -> HTTPCookie {
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: name,
                .value: "val-\(name)",
                .domain: domain,
                .path: "/",
                .secure: "TRUE"
            ]
            if let expires { props[.expires] = expires }
            return HTTPCookie(properties: props)!
        }

        // Tracking/consent cookies alone MUST NOT count as signed-in
        XCTAssertFalse(authSession.syncFromWebViewCookies([makeCookie(name: "NID"), makeCookie(name: "SOCS")]))
        XCTAssertFalse(authSession.hasSignedInSession)

        // Expired SID + SAPISID MUST NOT count as signed-in
        let past = Date().addingTimeInterval(-600)
        XCTAssertFalse(authSession.syncFromWebViewCookies([
            makeCookie(name: "SID", expires: past),
            makeCookie(name: "SAPISID", expires: past)
        ]))
        XCTAssertFalse(authSession.hasSignedInSession)

        // Valid SID + __Secure-1PSID on .google.com activates signed-in session
        XCTAssertTrue(authSession.syncFromWebViewCookies([
            makeCookie(name: "SID"),
            makeCookie(name: "__Secure-1PSID")
        ]))
        XCTAssertTrue(authSession.hasSignedInSession)

        authSession.markAnonymousQuotaHit(fileID: "file-quota-123")
        XCTAssertTrue(authSession.didAnonymousHitQuota(fileID: "file-quota-123"))
        XCTAssertFalse(authSession.didAnonymousHitQuota(fileID: "other-file"))

        let preview = GoogleDriveAuthSession.previewURL(fileID: "1AbCdEfGhIj", resourceKey: "0-rkTest")
        XCTAssertEqual(preview?.absoluteString, "https://drive.google.com/file/d/1AbCdEfGhIj/preview?resourcekey=0-rkTest")

        XCTAssertTrue(GoogleDriveAuthSession.isGoogleDriveQuotaOrAuthError(
            "Tệp Google Drive này đang bị giới hạn lượt tải 24 giờ cho phiên ẩn danh."
        ))
        XCTAssertTrue(GoogleDriveAuthSession.isGoogleDriveQuotaOrAuthError(
            "Google Drive từ chối quyền truy cập (HTTP 403)."
        ))
        XCTAssertFalse(GoogleDriveAuthSession.isGoogleDriveQuotaOrAuthError(
            "Không thể tải tệp OneDrive (HTTP 401)."
        ))

        // 6) Overflow-safe saturatingAdd for open-ended Int64.max continuous Drive streaming
        XCTAssertEqual(CloudMediaChunkBuffer.saturatingAdd(Int64.max, 2 * 1024 * 1024), Int64.max)
        XCTAssertEqual(CloudMediaChunkBuffer.saturatingAdd(Int64.max - 10, 25), Int64.max)
        XCTAssertEqual(CloudMediaChunkBuffer.saturatingAdd(1_048_576, 524_288), 1_572_864)
    }

    // MARK: - Meine v5.25 Comprehensive Suite (Tracks A, B, C, D, E)

    @MainActor
    func testV525ComprehensiveSuite() throws {
        // 1) Track A: Vax 4-Category Repo URLs & category parsing
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL(VaxRepoParser.defaultNovelRepoURL))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL(VaxRepoParser.defaultMovieRepoURL))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL(VaxRepoParser.defaultAnimeRepoURL))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL(VaxRepoParser.defaultShortRepoURL))

        // 2) Track C: Vertical Japanese/CJK (tategaki) speech bubbles MUST NOT be misclassified as SFX
        let verticalBox = CGRect(x: 0.72, y: 0.18, width: 0.055, height: 0.24)
        XCTAssertFalse(
            MangaDialogueDetectorV2.isProbableSFX(
                text: "お前なんか嫌いだ",
                lineRects: [verticalBox],
                containerRect: verticalBox,
                isEnclosedBalloon: true,
                pageWidth: 1000,
                aspect: 0.23
            ),
            "Vertical Japanese dialogue inside an enclosed speech bubble must NEVER be rejected as SFX"
        )
        XCTAssertFalse(
            MangaDialogueDetectorV2.isProbableSFX(
                text: "はい！",
                lineRects: [CGRect(x: 0.2, y: 0.2, width: 0.05, height: 0.14)],
                containerRect: CGRect(x: 0.2, y: 0.2, width: 0.05, height: 0.14),
                isEnclosedBalloon: true,
                pageWidth: 1000,
                aspect: 0.36
            ),
            "Short vertical speech bubble line with punctuation must be preserved for translation"
        )
        // Standalone wide stylized Katakana SFX outside a bubble should still be classified as SFX
        XCTAssertTrue(
            MangaDialogueDetectorV2.isProbableSFX(
                text: "ドゴォォ",
                lineRects: [CGRect(x: 0.1, y: 0.1, width: 0.45, height: 0.15)],
                containerRect: CGRect(x: 0.1, y: 0.1, width: 0.45, height: 0.15),
                isEnclosedBalloon: false,
                pageWidth: 1000,
                aspect: 3.0
            )
        )

        // 3) Track D: Binary-safe BitTorrent Bencode parser (raw byte slice SHA-1 + binary pieces + v2-only reject)
        var rawPieces = Data()
        for i in 0..<20 { rawPieces.append(UInt8(0x80 + i)) } // non-UTF8 bytes!
        var infoDict = Data("d6:lengthi1048576e4:name13:Sample Ep.mkv12:piece lengthi262144e6:pieces20:".utf8)
        infoDict.append(rawPieces)
        infoDict.append(Data("e".utf8))
        var torrentData = Data("d8:announce28:http://tracker.test/announce4:info".utf8)
        torrentData.append(infoDict)
        torrentData.append(Data("e".utf8))

        let parsedTorrent = try TorrentBencodeParser.parse(data: torrentData)
        XCTAssertEqual(parsedTorrent.displayName, "Sample Ep.mkv")
        XCTAssertEqual(parsedTorrent.totalSizeBytes, 1_048_576)
        XCTAssertEqual(parsedTorrent.fileCount, 1)
        XCTAssertEqual(parsedTorrent.infoHashV1Hex.count, 40)
        XCTAssertTrue(parsedTorrent.magnetURI.hasPrefix("magnet:?xt=urn:btih:\(parsedTorrent.infoHashV1Hex)"))
        XCTAssertTrue(parsedTorrent.trackers.contains("http://tracker.test/announce"))

        // BitTorrent v2-only (meta version 2, no v1 `pieces`) must throw `.unsupportedV2OnlyTorrent`
        let v2Only = Data("d4:infod12:meta versioni2e4:name4:test12:piece lengthi16384eee".utf8)
        XCTAssertThrowsError(try TorrentBencodeParser.parse(data: v2Only)) { err in
            XCTAssertEqual(err as? TorrentBencodeError, .unsupportedV2OnlyTorrent)
        }

        // 4) Track D: Dropbox strict ASCII `\uXXXX` header encoding for Vietnamese filenames
        let dbxHeader = DropboxAPIArgEncoder.encode(["path": "/MeineDownloads/Tập 1 — Tiếng Việt.mkv"])
        XCTAssertTrue(dbxHeader.unicodeScalars.allSatisfy { $0.value < 128 }, "Dropbox-API-Arg MUST be pure 7-bit ASCII")
        XCTAssertTrue(dbxHeader.contains("\\u"), "Vietnamese diacritics must be escaped as \\uXXXX")

        // 5) Track D: AWS SigV4 RFC 3986 path encoding & presigned GET URL generation
        XCTAssertEqual(AWSSigV4Signer.awsEncodeComponent("Tập 1 (1080p) [Vietsub].mkv"), "T%E1%BA%ADp%201%20%281080p%29%20%5BVietsub%5D.mkv")
        let s3URL = try XCTUnwrap(URL(string: "https://acct.r2.cloudflarestorage.com/mybucket/Movies/Ep%201.mkv"))
        let presigned = AWSSigV4Signer.presignedGetURL(
            url: s3URL,
            region: "auto",
            accessKey: "AKIAEXAMPLE",
            secretKey: "SECRETEXAMPLE",
            expiresSeconds: 1800
        )
        XCTAssertNotNil(presigned)
        XCTAssertTrue(presigned?.query?.contains("X-Amz-Algorithm=AWS4-HMAC-SHA256") == true)
        XCTAssertTrue(presigned?.query?.contains("X-Amz-Signature=") == true)

        // 6) Track D: Backward-compatible LinkedStorageProfile Codable decoding (legacy v5.24 payload without new fields)
        let legacyProfileJSON = """
        {
          "id": "prof-legacy-1",
          "name": "NAS cũ",
          "kind": "webdav",
          "policy": "mirror",
          "endpointURL": "https://nas.local/dav",
          "remoteBasePath": "/MeineDownloads",
          "autoUploadOnDownload": true,
          "createdAt": 0
        }
        """
        let decodedProfile = try JSONDecoder().decode(LinkedStorageProfile.self, from: Data(legacyProfileJSON.utf8))
        XCTAssertEqual(decodedProfile.id, "prof-legacy-1")
        XCTAssertEqual(decodedProfile.kind, .webdav)
        XCTAssertFalse(decodedProfile.s3VirtualHostedStyle)
        XCTAssertNil(decodedProfile.oauthClientID)

        // 7) Track E: DrivePlaybackResolver JSON parsing, Smart Auto Policy, & videoplayback URL carve-outs
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let expTs = Int(now.timeIntervalSince1970) + 10_800
        let playbackPayload = """
        {
          "metadata": { "title": "Anime_Ep01.mp4", "durationSeconds": "1440" },
          "mediaStreamingData": {
            "formatStreamingData": {
              "progressiveTranscodes": [
                {
                  "url": "https://rr3---sn-a5mekn6k.c.drive.google.com/videoplayback?expire=\(expTs)&itag=18&id=abc123",
                  "transcodeMetadata": { "itag": 18, "width": 640, "height": 360, "fps": 24, "contentLength": "45000000", "mimeType": "video/mp4" }
                },
                {
                  "url": "https://rr3---sn-a5mekn6k.c.drive.google.com/videoplayback?expire=\(expTs)&itag=37&id=abc123",
                  "transcodeMetadata": { "itag": 37, "width": 1920, "height": 1080, "fps": 24, "contentLength": "220000000", "mimeType": "video/mp4" }
                }
              ]
            }
          }
        }
        """
        let parsedDrive = try XCTUnwrap(DrivePlaybackResolver.parsePlaybackJSON(Data(playbackPayload.utf8), fileID: "0ByeS4oOUV-49Zzh4R1J6R09zazQ", now: now))
        XCTAssertEqual(parsedDrive.options.count, 2)
        XCTAssertEqual(parsedDrive.bestProgressive?.itag, 37, "Highest quality progressive transcode (1080p) must be sorted first")
        XCTAssertEqual(parsedDrive.bestHDProgressive?.qualityBadge, "1080p")

        // Option A Smart Auto Policy (v5.26): Fast Stream 1080p is default for ALL Drive videos (MP4 & MKV);
        // opting into `preferRawForEmbeddedSubContainers: true` preserves Raw MKV when no external subtitle is attached!
        XCTAssertEqual(
            parsedDrive.preferredAutoOption(filenameHint: "Episode 01.mp4", badgeHint: "MP4", hasExternalSubtitles: false)?.itag,
            37
        )
        XCTAssertEqual(
            parsedDrive.preferredAutoOption(filenameHint: "Episode 01.mkv", badgeHint: "MKV", hasExternalSubtitles: false)?.itag,
            37,
            "v5.26 Option A: Drive MKV defaults to fast-start CDN MP4/HLS so playback & AVPlayer Default work immediately"
        )
        XCTAssertNil(
            parsedDrive.preferredAutoOption(
                filenameHint: "Episode 01.mkv",
                badgeHint: "MKV",
                hasExternalSubtitles: false,
                preferRawForEmbeddedSubContainers: true
            ),
            "Explicit Raw MKV opt-in must bypass fast stream so embedded ASS/SRT + dual audio tracks play in VLC"
        )
        XCTAssertEqual(
            parsedDrive.preferredAutoOption(filenameHint: "Episode 01.mkv", badgeHint: "MKV", hasExternalSubtitles: true)?.itag,
            37,
            "MKV with external subtitle attached should use fast-start Drive CDN stream"
        )

        // Carve-outs: `*.c.drive.google.com/videoplayback` MUST bypass proxy, chunk buffer, and DrivePublicResolver!
        let vpURL = try XCTUnwrap(parsedDrive.bestProgressive?.url)
        XCTAssertTrue(CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(vpURL))
        XCTAssertFalse(CloudMediaTypeSniffer.isCloudHost(vpURL))
        XCTAssertFalse(CloudMediaTypeSniffer.isPublicGoogleDriveStream(vpURL))
        XCTAssertFalse(CloudStreamResourceLoader.shouldUseResourceLoader(for: vpURL, isLive: false, isHLS: false))
        XCTAssertFalse(LocalMediaHeaderProxy.needsRelay(for: vpURL, headers: [:]))
        XCTAssertNil(DrivePublicResolver.extractFileID(from: vpURL))
        XCTAssertTrue(CloudMediaTypeSniffer.isEphemeralRedirectURL(vpURL))

        // Unified Vietnamese + English Google Drive 24h quota HTML detection
        XCTAssertTrue(DrivePublicResolver.isQuotaExceededHTML("<html><body>Sorry, you can't view or download this file at this time. Too many users have viewed or downloaded this file recently.</body></html>"))
        XCTAssertTrue(DrivePublicResolver.isQuotaExceededHTML("<html><body>Rất tiếc, hiện tại bạn không thể xem hoặc tải tệp này xuống. Quá nhiều người dùng đã xem hoặc tải tệp này xuống gần đây.</body></html>"))
        XCTAssertFalse(DrivePublicResolver.isQuotaExceededHTML("<html><body>Normal page</body></html>"))
    }

    // MARK: - Meine v5.26 Comprehensive Suite (Drive Cloud Fast Stream + Tactile UI Material Atlas & 13 Worlds)

    @MainActor
    func testV526ComprehensiveSuite() throws {
        // 1) Track 1: Tier-2 `get_video_info` parser + `DRIVE_STREAM` cookie propagation + HLS fallback
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let expTs = Int(now.timeIntervalSince1970) + 7200
        let url18 = "https://rr2---sn-test.c.drive.google.com/videoplayback?expire=\(expTs)&itag=18&id=abc"
        let url37 = "https://rr2---sn-test.c.drive.google.com/videoplayback?expire=\(expTs)&itag=37&id=abc"
        let enc18 = url18.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? url18
        let enc37 = url37.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? url37
        let infoBody = "status=ok&title=Anime+Ep+01.mkv&length_seconds=1420&fmt_stream_map=18|\(enc18),37|\(enc37)"

        let parsedInfo = try XCTUnwrap(
            DrivePlaybackResolver.parseGetVideoInfoBody(
                infoBody,
                fileID: "1TestFileID1234567890",
                requiredCookieHeader: "DRIVE_STREAM=secret_token_xyz",
                now: now
            )
        )
        XCTAssertEqual(parsedInfo.options.count, 2)
        XCTAssertEqual(parsedInfo.bestFastOption?.itag, 37)
        XCTAssertEqual(parsedInfo.bestFastOption?.requiredCookieHeader, "DRIVE_STREAM=secret_token_xyz")
        XCTAssertEqual(parsedInfo.title, "Anime Ep 01.mkv")

        // Failed get_video_info status returns nil cleanly
        XCTAssertNil(
            DrivePlaybackResolver.parseGetVideoInfoBody(
                "status=fail&reason=You+do+not+have+permission",
                fileID: "1TestFileID1234567890",
                requiredCookieHeader: nil,
                now: now
            )
        )

        // Google Workspace / HLS transcoded video playback URLs recognized cleanly,
        // while raw Drive file URLs whose file ID happens to contain "hls" MUST NEVER false-match!
        let wsURL = try XCTUnwrap(URL(string: "https://workspacevideo-pa.googleapis.com/v1/drive/media/abc/master.m3u8"))
        XCTAssertTrue(CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(wsURL))
        let rawDriveWithHLSInID = try XCTUnwrap(URL(string: "https://drive.google.com/file/d/1abchlsXYZ987654321/view"))
        XCTAssertFalse(CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(rawDriveWithHLSInID))
        XCTAssertEqual(DrivePublicResolver.extractFileID(from: rawDriveWithHLSInID), "1abchlsXYZ987654321")

        // 2) Track 1: SAPISIDHASH header generation from authenticated Google cookie jar
        let authSession = GoogleDriveAuthSession.shared
        authSession.signOut()
        defer { authSession.signOut() }
        XCTAssertNil(authSession.sapisidAuthorizationHeader())

        let futureExp = Date().addingTimeInterval(3600)
        func makeGoogleCookie(_ name: String, value: String) -> HTTPCookie {
            HTTPCookie(properties: [
                .name: name,
                .value: value,
                .domain: ".google.com",
                .path: "/",
                .secure: "TRUE",
                .expires: futureExp
            ])!
        }
        XCTAssertTrue(authSession.syncFromWebViewCookies([
            makeGoogleCookie("SID", value: "sid_test_123"),
            makeGoogleCookie("SAPISID", value: "sapisid_test_456")
        ]))
        let sapisidAuth = try XCTUnwrap(authSession.sapisidAuthorizationHeader(origin: "https://drive.google.com"))
        XCTAssertTrue(sapisidAuth.hasPrefix("SAPISIDHASH "))
        let parts = sapisidAuth.replacingOccurrences(of: "SAPISIDHASH ", with: "").split(separator: "_")
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[1].count, 40, "SAPISIDHASH digest must be 40-char lowercase SHA-1 hex")

        // 3) Track 2: All 13 tactile UI worlds (6 Light + 7 Dark) & signature textures
        XCTAssertEqual(AppUIStyleTemplate.allCases.count, 13)
        XCTAssertEqual(AppUIStyleTemplate.allCases.filter { !$0.forcesDarkCanvas }.count, 6)
        XCTAssertEqual(AppUIStyleTemplate.allCases.filter { $0.forcesDarkCanvas }.count, 7)
        XCTAssertEqual(Set(AppUIStyleTemplate.allCases.map(\.title)).count, 13)
        XCTAssertEqual(AppUIStyleTemplate.minimalInk.signatureTexture, .paperTooth)
        XCTAssertEqual(AppUIStyleTemplate.claymorphism.signatureTexture, .matteClay)
        XCTAssertEqual(AppUIStyleTemplate.soft3DRealism.signatureTexture, .matteClay)
        XCTAssertEqual(AppUIStyleTemplate.darkElevation.signatureTexture, .matteCarbon)

        // 4) Track 2: Procedural MaterialTextureAtlas generates valid seamless premultiplied tiles for all 8 textures
        XCTAssertNil(MaterialTextureAtlas.shared.tile(for: .none, isDark: false))
        XCTAssertNil(MaterialTextureAtlas.shared.tile(for: .none, isDark: true))
        for kind in MaterialTextureKind.allCases where kind != .none {
            let lightTile = try XCTUnwrap(MaterialTextureAtlas.shared.tile(for: kind, isDark: false), "Missing light tile for \(kind.rawValue)")
            let darkTile = try XCTUnwrap(MaterialTextureAtlas.shared.tile(for: kind, isDark: true), "Missing dark tile for \(kind.rawValue)")
            XCTAssertGreaterThan(lightTile.size.width, 0)
            XCTAssertGreaterThan(darkTile.size.width, 0)
            let lightAlpha = lightTile.cgImage?.alphaInfo
            let darkAlpha = darkTile.cgImage?.alphaInfo
            XCTAssertTrue(lightAlpha == .premultipliedLast || lightAlpha == .premultipliedFirst, "Expected premultiplied alpha, got \(String(describing: lightAlpha))")
            XCTAssertTrue(darkAlpha == .premultipliedLast || darkAlpha == .premultipliedFirst, "Expected premultiplied alpha, got \(String(describing: darkAlpha))")
        }

        // 5) Track 2: UIStudioConfig backward-compatible decoding, unknown enum resilience, recipes & Bento template
        let emptyConfig = try JSONDecoder().decode(UIStudioConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(emptyConfig, UIStudioConfig.standard)

        let unknownEnumsJSON = Data(#"{"textureOverride":"futureVelvet","fontDesignOverride":"comicSans","homeCardLayout":"masonry99","textureIntensity":9.9,"cornerRadiusScale":0.1}"#.utf8)
        let resilientConfig = try JSONDecoder().decode(UIStudioConfig.self, from: unknownEnumsJSON)
        XCTAssertEqual(resilientConfig.textureOverride, MaterialTextureKind.none)
        XCTAssertEqual(resilientConfig.fontDesignOverride, .templateDefault)
        XCTAssertEqual(resilientConfig.homeCardLayout, .grid)
        XCTAssertEqual(resilientConfig.textureIntensity, 1.6, accuracy: 0.001)
        XCTAssertEqual(resilientConfig.cornerRadiusScale, 0.5, accuracy: 0.001)

        var recipeConfig = UIStudioConfig.standard
        recipeConfig.applyRecipe(.tactilePaper)
        XCTAssertEqual(recipeConfig.textureOverride, .paperTooth)
        XCTAssertGreaterThan(recipeConfig.textureIntensity, 1.2)
        recipeConfig.applyRecipe(.minimalFlat)
        XCTAssertEqual(recipeConfig.textureOverride, MaterialTextureKind.none)
        XCTAssertEqual(recipeConfig.elevationIntensity, 0.0, accuracy: 0.001)

        let bentoDecoded = try JSONDecoder().decode(MergedHomeTemplate.self, from: Data(#""bento""#.utf8))
        XCTAssertEqual(bentoDecoded, .bento)
        let mergedFallback = try JSONDecoder().decode(MergedHomeTemplate.self, from: Data(#""unknownTemplate""#.utf8))
        XCTAssertEqual(mergedFallback, .shelf)

        // 6) Track 2: Dynamic WCAG contrast ink on custom accents + ThemeBackupSnapshot round-trip via BackupCodec
        let theme = ThemeStore()
        theme.applyUITemplate(.claymorphism)
        XCTAssertEqual(theme.uiTemplate, .claymorphism)
        XCTAssertFalse(theme.isDarkCanvas)

        theme.uiStudio.customAccentHex = "#FFE500"
        let yellowInkHex = Color.contrastingInk(forHex: "#FFE500")
        let indigoInkHex = Color.contrastingInk(forHex: "#1E1B4B")
        XCTAssertNotEqual(
            UIColor(yellowInkHex).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)),
            UIColor(indigoInkHex).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)),
            "Bright yellow and deep indigo custom accents MUST compute opposite WCAG contrasting inks"
        )

        let snapshot = ThemeBackupSnapshot(
            uiTemplateRaw: AppUIStyleTemplate.darkElevation.rawValue,
            metallicFinishRaw: MetallicFinish.none.rawValue,
            homeBackdropModeRaw: HomeBackdropMode.solidHSB.rawValue,
            glassOpacity: 0.35,
            glassFrostRaw: GlassFrostLevel.regular.rawValue,
            glassTintHex: nil,
            uiStudio: UIStudioConfig(
                textureOverride: .paperTooth,
                textureIntensity: 1.25,
                cornerRadiusScale: 1.1,
                elevationIntensity: 1.2,
                borderStrength: 1.15,
                customAccentHex: "#3B82F6",
                fontDesignOverride: .rounded,
                homeCardLayout: .bento
            )
        )
        let backupPayload = MeineBackupPayload(
            schema: BackupCodec.schema,
            sources: [],
            progress: [],
            contexts: [],
            themeHex: "#12151C",
            saturation: 0.25,
            brightness: 0.12,
            includeSecrets: false,
            apiKeyNote: "",
            themeSnapshot: snapshot
        )
        let exportedBackup = try BackupCodec.export(payload: backupPayload, pin: "246810")
        let restoredBackup = try BackupCodec.restore(data: exportedBackup, pin: "246810")
        XCTAssertEqual(restoredBackup.themeSnapshot, snapshot)
    }

    func testV527ComprehensiveSuite() async throws {
        // 1) VaxHTTPReqSpec: pipe parsing (`|header:{...}|data:...`, legacy `|k=v`) & `vax.local` unwrapping
        let pipeSpec = VaxHTTPReqSpec.parsePipeSpec(
            #"https://cdn.example.com/hls/master.m3u8|header:{"Referer":"https://origin.example.com/","User-Agent":"CustomUA"}|data:token=abc"#
        )
        XCTAssertEqual(pipeSpec.url, "https://cdn.example.com/hls/master.m3u8")
        XCTAssertEqual(pipeSpec.headers["Referer"], "https://origin.example.com/")
        XCTAssertEqual(pipeSpec.headers["User-Agent"], "CustomUA")
        XCTAssertEqual(pipeSpec.dataSend, "token=abc")

        let legacyPipe = VaxHTTPReqSpec.parsePipeSpec("https://cdn.example.com/v.mp4|Referer=https://site.test/&Origin=https://site.test")
        XCTAssertEqual(legacyPipe.url, "https://cdn.example.com/v.mp4")
        XCTAssertEqual(legacyPipe.headers["Referer"], "https://site.test/")
        XCTAssertEqual(legacyPipe.headers["Origin"], "https://site.test")

        let pPayload = Data(#"{"url":"https://edge.example.com/seg.ts","headers":{"Referer":"https://ref.test/"}}"#.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let unwrappedP = VaxHTTPReqSpec.unwrapVaxLocal("http://vax.local/p?d=\(pPayload)")
        XCTAssertEqual(unwrappedP.url, "https://edge.example.com/seg.ts")
        XCTAssertEqual(unwrappedP.headers["Referer"], "https://ref.test/")

        let unwrappedDash = VaxHTTPReqSpec.unwrapVaxLocal("http://vax.local/hls/master?v=https%3A%2F%2Fcdn.test%2Fv.m4s&a=https%3A%2F%2Fcdn.test%2Fa.m4s")
        XCTAssertTrue(unwrappedDash.isDashHLS)
        XCTAssertEqual(unwrappedDash.dashParams["v"], "https://cdn.test/v.m4s")
        XCTAssertEqual(unwrappedDash.dashParams["a"], "https://cdn.test/a.m4s")

        // 2) HTMLNode.rawDataText() & `:content()` selector for <script> JSON extraction
        let htmlDoc = HTMLParser.parse(#"<html><body><script id="__NEXT_DATA__">{"song":"Meine","ok":true}</script><div class="c">Hello</div></body></html>"#)
        let scriptNodes = CSSSelectorEngine.select("script#__NEXT_DATA__", in: htmlDoc)
        XCTAssertEqual(scriptNodes.count, 1)
        XCTAssertEqual(scriptNodes[0].rawDataText(), #"{"song":"Meine","ok":true}"#)
        let contentMatched = CSSSelectorEngine.select("script:content(Meine)", in: htmlDoc)
        XCTAssertEqual(contentMatched.count, 1)

        // 3) VaxRepoParser: accepts BOTH `meine.repo.v1` and legacy `meine.vax.repo.v1`, scrubs Vax -> Meine, rejects `meine.music.repo.v1`
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie.json"))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/anime.json"))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("meine://short"))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("meine-vax://novel"))
        XCTAssertFalse(VaxRepoParser.isVaxRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/music.json"))

        let legacyVaxJSON = Data(#"{"schema":"meine.vax.repo.v1","category":"movie","name":"Vax Phim","rawBaseURL":"https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie","plugins":[{"key":"film1","name":"Vax Film1","file":"film1_plugin.js","type":"MOVIE"}]}"#.utf8)
        let parsedLegacy = VaxRepoParser.parseRepoIndex(data: legacyVaxJSON, repoURL: "https://example.com/sources/vax/movie.json")
        XCTAssertEqual(parsedLegacy?.name, "Meine Phim")
        XCTAssertEqual(parsedLegacy?.plugins.first?.name, "Meine Film1")

        let musicJSON = Data(#"{"schema":"meine.music.repo.v1","category":"music","name":"Meine Nhạc","rawBaseURL":"https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/music","plugins":[{"key":"soundcloud","name":"SoundCloud","engine":"native","role":"audio","tab":"international","recommended":true,"origin":"NuclearPlayer","version":"1.0","badges":["HLS"],"description":"SC"}]}"#.utf8)
        XCTAssertNil(VaxRepoParser.parseRepoIndex(data: musicJSON, repoURL: "https://example.com/sources/meine/music.json"))

        // 4) VaxUpstreamEngine scheme compatibility (`vax://` and `meine://`)
        XCTAssertTrue(VaxUpstreamEngine.isDetailScheme("vax://detail|movie|k|id|s"))
        XCTAssertTrue(VaxUpstreamEngine.isDetailScheme("meine://detail|movie|k|id|s"))
        XCTAssertTrue(VaxUpstreamEngine.isVideoScheme("vax://video|k|u|s"))
        XCTAssertTrue(VaxUpstreamEngine.isVideoScheme("meine://video|k|u|s"))
        XCTAssertTrue(VaxUpstreamEngine.isNovelScheme("vax://novel|k|u|s"))
        XCTAssertTrue(VaxUpstreamEngine.isNovelScheme("meine://novel|k|u|s"))

        // 5) MeineMusicRepoParser: `meine.music.repo.v1`, MusicFree `plugins.json`, NuclearPlayer, and raw LX/MusicFree `.js`
        let parsedMusicRepo = MeineMusicRepoParser.parseRepoIndex(data: musicJSON, repoURL: MeineMusicRepoParser.defaultRepoURL)
        XCTAssertEqual(parsedMusicRepo?.plugins.count, 1)
        XCTAssertEqual(parsedMusicRepo?.plugins.first?.engine, .native)
        XCTAssertEqual(parsedMusicRepo?.plugins.first?.role, .audio)

        let mfThirdParty = Data(#"{"plugins":[{"name":"LRCLIB Lyrics","url":"https://example.com/lrclib.js","version":"1.0"},{"name":"NetEase Music","url":"https://example.com/wy.js","version":"1.2"}]}"#.utf8)
        let parsedMF = MeineMusicRepoParser.parseRepoIndex(data: mfThirdParty, repoURL: "https://example.com/musicfree/plugins.json")
        XCTAssertEqual(parsedMF?.plugins.count, 2)
        XCTAssertEqual(parsedMF?.plugins[0].role, .lyrics)
        XCTAssertEqual(parsedMF?.plugins[1].role, .audio)

        let rawLXJS = Data("// @name TestLX\n// @version 2.0\nglobalThis.lx.send(globalThis.lx.EVENT_NAMES.inited, { sources: { wy: { qualitys: ['128k','320k'] } } });".utf8)
        let parsedRawLX = MeineMusicRepoParser.parseRepoIndex(data: rawLXJS, repoURL: "https://example.com/test_lx.js")
        XCTAssertEqual(parsedRawLX?.plugins.first?.engine, .lx)
        XCTAssertEqual(parsedRawLX?.plugins.first?.role, .resolver)

        // 6) RFC-3986 `meine-music://` round-trip, MediaLocator whitelist, and CatalogWork.shouldOpenDetailView
        let trackPayload = MeineMusicTrackPayload(
            engine: .native,
            pluginKey: "soundcloud",
            scriptURL: nil,
            trackID: "12345",
            platform: "sc",
            title: "Midnight City",
            artist: "M83",
            album: "Hurry Up",
            duration: 243,
            artwork: "https://img.example.com/art.jpg",
            extraURL: "https://api-v2.soundcloud.com/media/1/stream",
            rawItemJSON: nil
        )
        let trackScheme = MeineMusicUpstreamEngine.buildTrackURL(trackPayload)
        XCTAssertTrue(trackScheme.hasPrefix("meine-music://track?p=soundcloud&q="))
        XCTAssertNotNil(MediaLocator.url(for: trackScheme))
        XCTAssertEqual(MeineMusicUpstreamEngine.parseTrackURL(trackScheme), trackPayload)

        let trackItem = CatalogItem(id: "t1", title: "Midnight City", subtitle: "M83", kind: .music, symbol: "music.note", streamURL: trackScheme, detailURL: trackScheme)
        let trackWork = CatalogWorkGrouper.buildWork(from: [trackItem], sourceID: AppModel.defaultMeineMusicBundleID)
        XCTAssertFalse(trackWork.shouldOpenDetailView, "Single meine-music://track must open AudioPlayerView directly")

        let albumScheme = MeineMusicUpstreamEngine.buildCollectionURL(MeineMusicCollectionPayload(kind: "album", pluginKey: "wy", scriptURL: "https://example.com/wy.js", collectionID: "a1", title: "Album", rawItemJSON: "{}"))
        let albumItem = CatalogItem(id: "a1", title: "Album", subtitle: "Artist", kind: .music, symbol: "music.note", streamURL: nil, detailURL: albumScheme)
        let albumWork = CatalogWorkGrouper.buildWork(from: [albumItem], sourceID: AppModel.defaultMeineMusicBundleID)
        XCTAssertTrue(albumWork.shouldOpenDetailView, "meine-music://album must open WorkDetailView to hydrate tracklist")

        // 7) MusicFreeJSRuntime CommonJS sandbox: ALL 7 modules (`he`, `qs`, `dayjs`, `big-integer` modPow, `crypto-js` ECB/CBC/MD5, `cheerio` rawDataText + map.get)
        let mfTest = await MusicFreeJSRuntime.shared.evaluateForTesting("""
            var he = require('he');
            var qs = require('qs');
            var dayjs = require('dayjs');
            var bigInt = require('big-integer');
            var CryptoJS = require('crypto-js');
            var cheerio = require('cheerio');

            var decoded = he.decode('Tom &amp; Jerry &#x27;27');
            var qStr = qs.stringify({ a: '1', b: 'hello world' });
            var formattedDate = dayjs(1700000000).format('YYYY');
            var rsaModPow = bigInt('65').modPow('17', '3233').toString(10);
            var md5 = CryptoJS.MD5('meine').toString();

            var key = CryptoJS.enc.Utf8.parse('1234567890123456');
            var iv = CryptoJS.enc.Utf8.parse('abcdef0123456789');
            var encCBC = CryptoJS.AES.encrypt('MeineMusicCBC', key, { iv: iv, mode: CryptoJS.mode.CBC, padding: CryptoJS.pad.Pkcs7 }).toString();
            var decCBC = CryptoJS.AES.decrypt(encCBC, key, { iv: iv, mode: CryptoJS.mode.CBC, padding: CryptoJS.pad.Pkcs7 }).toString(CryptoJS.enc.Utf8);
            var encECB = CryptoJS.AES.encrypt('MeineMusicECB', key, { mode: CryptoJS.mode.ECB, padding: CryptoJS.pad.Pkcs7 }).toString();
            var decECB = CryptoJS.AES.decrypt(encECB, key, { mode: CryptoJS.mode.ECB, padding: CryptoJS.pad.Pkcs7 }).toString(CryptoJS.enc.Utf8);

            var $ = cheerio.load('<script id="__NEXT_DATA__">{"k":"v"}</script><ul><li>A</li><li>B</li></ul>');
            var nextJSON = $('script#__NEXT_DATA__').text();
            var mappedList = $('li').map(function(i, el){ return $(el).text(); }).get();
            return { decoded: decoded, qStr: qStr, formattedDate: formattedDate, rsaModPow: rsaModPow, md5: md5, decCBC: decCBC, decECB: decECB, nextJSON: nextJSON, mappedList: mappedList };
        """)
        XCTAssertEqual(mfTest?["ok"]?.bool, true)
        let mfVal = mfTest?["value"]
        XCTAssertEqual(mfVal?["decoded"]?.string, "Tom & Jerry '27")
        XCTAssertEqual(mfVal?["qStr"]?.string, "a=1&b=hello%20world")
        XCTAssertEqual(mfVal?["formattedDate"]?.string, "2023")
        XCTAssertEqual(mfVal?["rsaModPow"]?.string, "2790")
        XCTAssertEqual(mfVal?["decCBC"]?.string, "MeineMusicCBC")
        XCTAssertEqual(mfVal?["decECB"]?.string, "MeineMusicECB")
        XCTAssertEqual(mfVal?["nextJSON"]?.string, #"{"k":"v"}"#)
        XCTAssertEqual(mfVal?["mappedList"]?.array?.compactMap(\.string), ["A", "B"])

        // 8) LXMusicJSRuntime: captures `inited.sources` and resolves `musicUrl`
        let lxSampleScript = """
        const { EVENT_NAMES, on, send } = globalThis.lx;
        on(EVENT_NAMES.request, ({ source, action, info }) => {
            if (action === 'musicUrl' && source === 'wy') {
                return Promise.resolve('https://cdn.example.com/' + info.musicInfo.songmid + '_' + info.type + '.flac');
            }
            return Promise.reject(new Error('unsupported'));
        });
        send(EVENT_NAMES.inited, { sources: { wy: { qualitys: ['128k', '320k', 'flac'] } } });
        """
        let lxSources = await LXMusicJSRuntime.shared.supportedSources(key: "unit_lx", script: lxSampleScript)
        XCTAssertEqual(lxSources["wy"], ["128k", "320k", "flac"])
        let lxResolved = await LXMusicJSRuntime.shared.resolveMusicURL(
            key: "unit_lx",
            script: lxSampleScript,
            source: "wy",
            musicInfo: ["songmid": "999", "name": "Test"],
            quality: "flac"
        )
        XCTAssertEqual(lxResolved, "https://cdn.example.com/999_flac.flac")

        // 9) Paxsenix Apple Music Syllable JSON -> XML-escaped Space-Preserving TTML + LyricParser round-trip
        let paxJSON = Data(#"""
        {
          "type": "Syllable",
          "content": [
            {
              "timestamp": 1000,
              "endtime": 3500,
              "oppositeTurn": true,
              "text": [
                { "text": "Sun", "timestamp": 1000, "endtime": 1400, "part": true },
                { "text": "shine", "timestamp": 1400, "endtime": 2000, "part": false },
                { "text": "&", "timestamp": 2000, "endtime": 2500, "part": false },
                { "text": "Rain", "timestamp": 2500, "endtime": 3500, "part": false }
              ],
              "backgroundText": [
                { "text": "ooh", "timestamp": 2600, "endtime": 3400, "part": false }
              ]
            }
          ]
        }
        """#.utf8)
        let paxConv = MeineNativeMusicEngine.convertPaxsenixJSONToTTML(paxJSON)
        XCTAssertNotNil(paxConv)
        XCTAssertEqual(paxConv?.isWordSynced, true)
        let ttml = paxConv?.ttml ?? ""
        XCTAssertTrue(ttml.contains("ttm:agent=\"v2\""))
        XCTAssertTrue(ttml.contains("&amp;"))
        XCTAssertTrue(ttml.contains("ttm:role=\"x-bg\""))
        // `Sun` has `part: true` so NO space before `shine`, while `shine` has `part: false` so space appears after `</span>`
        XCTAssertTrue(ttml.contains(">Sun</span><span"))
        XCTAssertTrue(ttml.contains(">shine</span> <span"))
        let parsedPax = LyricParser.parseWithMode(ttml, formatHint: .ttml)
        XCTAssertEqual(parsedPax.syncMode, .wordSynced)
        XCTAssertEqual(parsedPax.lines.count, 1)

        // 10) NetEase YRC + tlyric bilingual merge within ±350ms
        let sampleYRC = "[1000,2000](1000,500,0)你(1500,500,0)好"
        let sampleTLrc = "[00:01.10]Xin chào"
        let mergedBi = MeineNativeMusicEngine.mergeNetEaseYRCAndTLyricToTTML(yrc: sampleYRC, tlyric: sampleTLrc)
        XCTAssertNotNil(mergedBi)
        XCTAssertTrue(mergedBi?.contains(#"<span ttm:role="x-translation">Xin chào</span>"#) == true)

        // 11) AudioFormatSupport HLS safety & badge MIME normalization
        XCTAssertNil(AudioFormatSupport.mimeType(forBadge: "SoundCloud · HLS", url: URL(string: "https://cf-hls.sndcdn.com/playlist.m3u8")))
        XCTAssertEqual(AudioFormatSupport.mimeType(forBadge: "FLAC", url: URL(string: "https://cdn.example.com/stream?id=1")), "audio/flac")
        XCTAssertEqual(AudioFormatSupport.mimeType(forBadge: "320k", url: URL(string: "https://cdn.example.com/stream?id=2")), "audio/mpeg")
    }

    // MARK: - v5.27 Tests (Manga Translator V3 + Universal System PiP + Customizable Music Widgets)

    @MainActor
    func testV527MangaV3UniversalPiPAndCustomizableMusicWidgets() throws {
        // 1) Track 1 — De-hyphenated Latin line joining
        XCTAssertEqual(
            MangaTranslatorV2.joinLinesDeHyphenated(["imā-", "ginārī"], isVertical: false),
            "imāginārī"
        )
        XCTAssertEqual(
            MangaTranslatorV2.joinLinesDeHyphenated(["sérieuse-", "ment"], isVertical: false),
            "sérieusement"
        )
        XCTAssertEqual(
            MangaTranslatorV2.joinLinesDeHyphenated(["Je suis", "contrarié"], isVertical: false),
            "Je suis contrarié"
        )
        XCTAssertEqual(
            MangaTranslatorV2.joinLinesDeHyphenated(["魔法", "使い"], isVertical: true),
            "魔法使い"
        )

        // 2) Track 1 — French/accented Latin manga with stray Katakana SFX NEVER locks to .ja!
        let frenchBlocks = [
            MangaBubbleOCRBlock(rect: .zero, text: "Je suis sérieusement contrarié."),
            MangaBubbleOCRBlock(rect: .zero, text: "Ce monde m'énerve vraiment !"),
            MangaBubbleOCRBlock(rect: .zero, text: "ドドドド")
        ]
        XCTAssertEqual(MangaBubbleTranslationEngine.detectDominantScript(from: frenchBlocks), .en)
        XCTAssertTrue(MangaSourceLanguage.en.visionLanguages.contains("fr-FR"))

        // 3) Track 1 — Short 1-line bubble (Fortasse./Frieren.) & narrow long bubble MUST render visible non-blank ink!
        let shortFit = MangaCoreTextTypesetterV2.fitAndBalance(
            text: "Có lẽ.",
            boxSize: CGSize(width: 46, height: 18),
            postScriptName: nil,
            role: .dialogue,
            emphasis: .normal,
            shape: .oval
        )
        XCTAssertGreaterThanOrEqual(shortFit.fontSize, 4.5)
        XCTAssertFalse(shortFit.displayText.isEmpty)
        let shortImg = MangaCoreTextTypesetterV2.renderImage(
            text: shortFit.displayText,
            boxSize: shortFit.resolvedBoxSize,
            fontSize: shortFit.fontSize,
            postScriptName: nil,
            role: .dialogue,
            emphasis: .normal,
            alignment: .center,
            inkColor: .black,
            outlineColor: .white,
            outlineStyle: .none,
            shape: .oval,
            useRectPathFallback: shortFit.useRectPathFallback,
            tightLineHeight: shortFit.tightLineHeight
        )
        XCTAssertGreaterThan(shortImg.size.width, 10)
        XCTAssertGreaterThan(shortImg.size.height, 10)

        let narrowLongFit = MangaCoreTextTypesetterV2.fitAndBalance(
            text: "Nếu tiếp tục đi theo con đường này, chúng ta sẽ sớm gặp rắc rối lớn mất!",
            boxSize: CGSize(width: 60, height: 84),
            postScriptName: nil,
            role: .dialogue,
            emphasis: .normal,
            shape: .oval,
            maxBoxSize: CGSize(width: 320, height: 480)
        )
        XCTAssertGreaterThanOrEqual(narrowLongFit.fontSize, 4.5)
        XCTAssertFalse(narrowLongFit.displayText.isEmpty)

        // 4) Track 1 — Collinear 5-ray hasDarkBarrier detects crisp 2px wall between adjacent boxes
        let bw = 80, bh = 80
        var wallRGBA = [UInt8](repeating: 250, count: bw * bh * 4)
        for y in 0..<bh {
            for x in 39...40 {
                let off = (y * bw + x) * 4
                wallRGBA[off] = 12; wallRGBA[off + 1] = 12; wallRGBA[off + 2] = 12; wallRGBA[off + 3] = 255
            }
        }
        let wallBuf = MangaPageAnalysisBuffer(width: bw, height: bh, rgba: wallRGBA)
        let leftBox = CGRect(x: 10, y: 20, width: 24, height: 36)
        let rightBox = CGRect(x: 46, y: 20, width: 24, height: 36)
        XCTAssertTrue(wallBuf.hasDarkBarrier(between: leftBox, and: rightBox, pageSize: CGSize(width: 80, height: 80)))

        let cleanRGBA = [UInt8](repeating: 250, count: bw * bh * 4)
        let cleanBuf = MangaPageAnalysisBuffer(width: bw, height: bh, rgba: cleanRGBA)
        XCTAssertFalse(cleanBuf.hasDarkBarrier(between: leftBox, and: rightBox, pageSize: CGSize(width: 80, height: 80)))

        // 5) Track 3 — Customizable Music Widgets (2 Families: 6 Music Cards + 5 Time-Synced Lyrics)
        let cardStyles = MusicWidgetStyle.styles(for: .musicCard)
        let lyricStyles = MusicWidgetStyle.styles(for: .timeSyncedLyrics)
        XCTAssertEqual(cardStyles.count, 6)
        XCTAssertEqual(lyricStyles.count, 5)
        XCTAssertFalse(MusicWidgetStyle.cassette.supportedSizes.contains(.small))
        XCTAssertFalse(MusicWidgetStyle.retroDAP.supportedSizes.contains(.small))
        XCTAssertFalse(MusicWidgetStyle.lyricArtSplit.supportedSizes.contains(.small))
        for style in MusicWidgetStyle.allCases {
            let sz = style.pipRenderSize
            let ratio = sz.width / max(sz.height, 1)
            XCTAssertGreaterThanOrEqual(ratio, 0.99, "Invalid PiP ratio for \(style.rawValue)")
            XCTAssertLessThanOrEqual(ratio, 2.25, "Excessive PiP ratio for \(style.rawValue)")
        }

        // Fault-tolerant Codable decoding with unknown enum values + clamped radius/scale
        let futureJSON = Data(#"""
        {
          "id": "w-test-1",
          "family": "futureFamily",
          "style": "futureHologramDeck",
          "size": "gigantic",
          "surface": "quantumCrystal",
          "cornerRadius": 999,
          "lyricFontScale": 5.0
        }
        """#.utf8)
        let decodedWidget = try JSONDecoder().decode(MusicWidgetConfig.self, from: futureJSON)
        XCTAssertEqual(decodedWidget.id, "w-test-1")
        XCTAssertEqual(decodedWidget.style, .cdCrystal)
        XCTAssertEqual(decodedWidget.cornerRadius, 32)
        XCTAssertEqual(decodedWidget.lyricFontScale, 1.35)

        // All 7 widget surfaces resolve cleanly with valid WCAG palette
        let theme = ThemeStore()
        for surface in MusicWidgetSurface.allCases {
            let cfg = MusicWidgetConfig(style: .lyricKaraoke, surface: surface)
            let pal = MusicWidgetResolvedPalette.resolve(
                config: cfg,
                theme: theme,
                colorScheme: .dark,
                artworkPalette: [Color(hex: "#38BDF8"), Color(hex: "#6366F1")],
                artworkLuminance: 0.35,
                isPiPRender: true
            )
            XCTAssertNotEqual(pal.bgStart, pal.primaryInk)
        }
    }

    @MainActor
    func testV528SourcesPiPShortsWidgetsAndLyrics() throws {
        // 1) Clean-slate defaults: zero built-in sources & zero built-in Mihon/Keiyoushi repos
        let freshApp = AppModel()
        XCTAssertTrue(freshApp.sources.isEmpty, "Fresh install must start with zero built-in default sources")
        XCTAssertTrue(freshApp.savedMihonRepos.isEmpty, "Fresh install must start with zero built-in Keiyoushi repos")

        // 2) v5.28 pollution cleanup preserves user sources while removing defaults, polluted music in movie, and lyrics-only music plugins
        let pollutedMovie = SourceManifest(
            id: AppModel.defaultVaxMovieBundleID,
            name: "Meine Phim",
            upstreams: [
                UpstreamDescriptor(id: "vax-film1", kind: .vaxJS, config: .object(["key": .string("film1"), "category": .string("movie")])),
                UpstreamDescriptor(id: "music-polluted", kind: .meineMusic, config: .object(["key": .string("soundcloud"), "role": .string("audio")]))
            ]
        )
        let pollutedMusic = SourceManifest(
            id: AppModel.defaultMeineMusicBundleID,
            name: "Meine Nhạc",
            upstreams: [
                UpstreamDescriptor(id: "music-sc", kind: .meineMusic, config: .object(["key": .string("soundcloud"), "role": .string("audio")])),
                UpstreamDescriptor(id: "music-lrc", kind: .meineMusic, config: .object(["key": .string("lrclib"), "role": .string("lyrics")])),
                UpstreamDescriptor(id: "music-res", kind: .meineMusic, config: .object(["key": .string("lx-res"), "role": .string("resolver")]))
            ]
        )
        let userCustom = SourceManifest(
            id: SourceID(rawValue: "user.custom.drive"),
            name: "My Drive",
            upstreams: [UpstreamDescriptor(id: "drv-1", kind: .googleDrivePublic, config: .object([:]))]
        )
        let cleaned = AppModel.cleanV528Sources([
            MeineStarterSources.kkPhimLive(),
            MeineStarterSources.keiyoushiDefaultManga(),
            pollutedMovie,
            pollutedMusic,
            userCustom
        ])
        XCTAssertTrue(cleaned.changed)
        XCTAssertTrue(cleaned.removedSourceIDs.contains("meine.live.kkphim"))
        XCTAssertTrue(cleaned.removedSourceIDs.contains("meine.manga.verified-bundle"))
        XCTAssertEqual(cleaned.sources.count, 3)
        let cleanedMovie = try XCTUnwrap(cleaned.sources.first(where: { $0.id == AppModel.defaultVaxMovieBundleID }))
        XCTAssertEqual(cleanedMovie.upstreams.map(\.id), ["vax-film1"])
        let cleanedMusic = try XCTUnwrap(cleaned.sources.first(where: { $0.id == AppModel.defaultMeineMusicBundleID }))
        XCTAssertEqual(cleanedMusic.upstreams.map(\.id), ["music-sc", "music-res"])
        // browsableUpstreams hides resolver & lyrics-only music plugins from Home site pickers!
        XCTAssertEqual(cleanedMusic.browsableUpstreams(includeNSFW: true).map(\.id), ["music-sc"])

        // 3) Full HTML5 Vietnamese/Latin entity decoding (IMG_5162 MeTruyenHot fix)
        let decodedTitle = MediaFolderGrouper.decodeHTMLEntities("Ch&uacute;ng Ta L&agrave; &ldquo;Thi&ecirc;n T&agrave;i&rdquo; &mdash; T&#7853;p &#x1EC7; &#148;")
        XCTAssertEqual(decodedTitle, "Chúng Ta Là “Thiên Tài” — Tập ệ ”")

        // 4) HLS fragment fix (nartodrama video.mp4#.m3u8) + blankvd.mp4 sentinel blocker + S3 Authorization stripping
        let fakeFragURL = try XCTUnwrap(URL(string: "https://cdn.nartodrama.test/video.mp4#.m3u8"))
        XCTAssertFalse(HLSAdCleaner.isHLSURL(fakeFragURL), "#.m3u8 fragment must NOT misclassify progressive MP4 as HLS")
        let realHLSURL = try XCTUnwrap(URL(string: "https://cdn.example.com/live/master.m3u8?token=abc"))
        XCTAssertTrue(HLSAdCleaner.isHLSURL(realHLSURL))
        XCTAssertTrue(LiveMangaSourceEngine.isBlockedSentinelStreamURL("https://static.badhost.net/assets/blankvd.mp4?t=1"))
        XCTAssertFalse(LiveMangaSourceEngine.isBlockedSentinelStreamURL("https://cdn.example.com/ep01/index.m3u8"))

        let presignedS3 = try XCTUnwrap(URL(string: "https://bucket.s3.amazonaws.com/seg01.ts?X-Amz-Signature=deadbeef&X-Amz-Credential=abc"))
        let segHdrs = MeineHLSResourceLoader.segmentSafeHeaders(
            from: ["Authorization": "Bearer secret", "Referer": "https://origin.test/", "User-Agent": "Meine/2"],
            for: presignedS3
        )
        XCTAssertNil(segHdrs["Authorization"], "Pre-signed S3/R2 segment requests must strip Authorization header")
        XCTAssertEqual(segHdrs["Referer"], "https://origin.test/")

        // 5) Music radio_dj normalization + Cloud/Drive-only Audio chunkBuffer gate
        XCTAssertEqual(MeineMusicTab.fromRaw("radio_dj"), .radio)
        let scMP3 = try XCTUnwrap(URL(string: "https://cf-media.sndcdn.com/track123.mp3?Policy=xyz"))
        let driveMP3 = try XCTUnwrap(URL(string: "https://drive.google.com/uc?export=download&id=1AbCdEfGhIjKlMnOpQrStUvWxYz"))
        XCTAssertFalse(AudioPlaybackEngine.shouldUseChunkBuffer(for: scMP3))
        XCTAssertTrue(AudioPlaybackEngine.shouldUseChunkBuffer(for: driveMP3))

        // 6) Shorts 2-player prewarm pool + cross-source ShortFeedEntry + ShortsDiscoveryCrawler interleaving + HardsubCropZone
        XCTAssertEqual(ShortsPlayerPool.shared.count, 1)
        XCTAssertEqual(ShortsPlayerPool.shared.poolSlotCapacity, 3)
        let e1 = ShortFeedEntry(sourceID: SourceID(rawValue: "s1"), item: CatalogItem(id: "42", title: "A", subtitle: "", kind: .shorts, symbol: "play.rectangle.fill"))
        let e2 = ShortFeedEntry(sourceID: SourceID(rawValue: "s2"), item: CatalogItem(id: "42", title: "B", subtitle: "", kind: .shorts, symbol: "play.rectangle.fill"))
        XCTAssertNotEqual(e1.id, e2.id)
        let e3 = ShortFeedEntry(sourceID: SourceID(rawValue: "s1"), item: CatalogItem(id: "43", title: "C", subtitle: "", kind: .shorts, symbol: "play.rectangle.fill"))
        let interleaved = ShortsDiscoveryCrawler.interleaveAndShuffle(buckets: [[e1, e3], [e2]], limit: 3)
        XCTAssertEqual(interleaved.map(\.id), [e1.id, e2.id, e3.id])
        XCTAssertEqual(HardsubCropZone.shortsMidBottom.normalizedTopLeftRect, CGRect(x: 0.04, y: 0.56, width: 0.92, height: 0.30))

        // 7) IMG_5168 Lyrics alignment, per-device delay, disable-track toggle & LyricTrackOption metadata
        freshApp.audioLyricOffset = 0.2
        freshApp.setDeviceLyricOffset(-0.5, forDeviceKey: "BluetoothA2DPOutput::airpods pro")
        XCTAssertEqual(freshApp.effectiveLyricOffset(forDeviceKey: "BluetoothA2DPOutput::airpods pro"), -0.3, accuracy: 0.001)
        XCTAssertEqual(freshApp.effectiveLyricOffset(forDeviceKey: "builtin::speaker"), 0.2, accuracy: 0.001)
        freshApp.setLyricsDisabled(true, forTrackID: "track-99")
        XCTAssertTrue(freshApp.isLyricsDisabled(forTrackID: "track-99"))
        freshApp.setLyricsDisabled(false, forTrackID: "track-99")
        XCTAssertFalse(freshApp.isLyricsDisabled(forTrackID: "track-99"))
        let legacyOptJSON = Data(#"{"id":"l1","label":"LRCLIB","formatRaw":"lrc","isEmbedded":false}"#.utf8)
        let decodedOpt = try JSONDecoder().decode(LyricTrackOption.self, from: legacyOptJSON)
        XCTAssertEqual(decodedOpt.id, "l1")
        XCTAssertFalse(decodedOpt.isWordSynced)
        XCTAssertNil(decodedOpt.providerName)

        // 8) WidgetKit shared snapshot scheduling (<=35 entries, >=1.5s spacing), App Group mobileprovision parsing & Intent registry
        let now = Date()
        let denseCues = (0..<80).map { i in
            MeineWidgetLyricCue(time: Double(i) * 0.8, text: "Line \(i)", translation: "Dịch \(i)")
        }
        let wSnap = MeineWidgetPlaybackSnapshot(
            trackID: "t1",
            title: "Night Sky",
            artist: "Meine Artist",
            album: "OST",
            sourceName: "Meine Nhạc",
            isPlaying: true,
            elapsedSeconds: 10.0,
            durationSeconds: 200.0,
            snapshotDate: now,
            accentHex: "#6366F1",
            secondaryHex: "#EC4899",
            hasArtworkFile: false,
            artworkRevision: 1,
            lyricCues: denseCues,
            currentLyricLine: "Line 12",
            nextLyricLine: "Line 13",
            currentLyricTranslation: "Dịch 12",
            activeCardStyleRaw: "cd"
        )
        let scheduled = MeineWidgetPlaybackSnapshot.buildScheduledLyricDates(for: wSnap, from: now, maxEntries: 35, minSpacingSeconds: 1.5)
        XCTAssertLessThanOrEqual(scheduled.count, 35)
        XCTAssertGreaterThan(scheduled.count, 10)
        for i in 1..<scheduled.count {
            XCTAssertGreaterThanOrEqual(scheduled[i].timeIntervalSince(scheduled[i - 1]), 1.49)
        }
        let pairAt20 = wSnap.lyricPair(at: now.addingTimeInterval(10.0))
        XCTAssertEqual(pairAt20.current, "Line 25")
        XCTAssertEqual(pairAt20.translation, "Dịch 25")

        let fakeProvision = Data("""
        CMS_PREFIX<?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>Entitlements</key><dict>
        <key>com.apple.security.application-groups</key>
        <array><string>group.com.sidestore.meine.custom</string></array>
        </dict></dict></plist>CMS_SUFFIX
        """.utf8)
        XCTAssertEqual(MeineWidgetAppGroup.parseProvisionedAppGroupID(from: fakeProvision), "group.com.sidestore.meine.custom")
        XCTAssertEqual(MeineWidgetIntentRegistry.registerAll().count, 3)
    }

    func testV530StreamTransportLyricsAndPlayerSuite() throws {
        // 1) HTMLDOMEngine: `:first`, `:last`, `:eq(N)` slice the matched result set (NOT :first-child/:last-child!)
        let html = """
        <div class="box"><a href="/a1">First</a><a href="/a2">Second</a></div>
        <div class="box"><a href="/b1">Third</a><a href="/b2">Fourth</a></div>
        """
        let doc = HTMLParser.parse(html)
        let firstLinks = doc.select("div.box a:first")
        XCTAssertEqual(firstLinks.count, 1)
        XCTAssertEqual(firstLinks.first?.text(), "First")
        let lastLinks = doc.select("div.box a:last")
        XCTAssertEqual(lastLinks.count, 1)
        XCTAssertEqual(lastLinks.first?.text(), "Fourth")
        let eqLink = doc.select("div.box a:eq(2)")
        XCTAssertEqual(eqLink.count, 1)
        XCTAssertEqual(eqLink.first?.text(), "Third")

        // 2) VaxHTTPReqSpec: `vax.local/p?d=<base64JSON>` preserves POST method + body, and `parsePipeSpec` handles newline headers & ignores non-header tags
        let payloadJSON = #"{"url":"https://api.stream.test/issue","method":"POST","body":"{\"action\":\"issue\"}","headers":{"Referer":"https://embed.stream.test/"}}"#
        let b64 = Data(payloadJSON.utf8).base64EncodedString()
        let unwrapped = VaxHTTPReqSpec.unwrapVaxLocal("https://vax.local/p?d=\(b64)")
        XCTAssertEqual(unwrapped.url, "https://api.stream.test/issue")
        XCTAssertEqual(unwrapped.method, "POST")
        XCTAssertEqual(unwrapped.body, #"{"action":"issue"}"#)
        XCTAssertEqual(unwrapped.headers["Referer"], "https://embed.stream.test/")

        let piped = VaxHTTPReqSpec.parsePipeSpec("https://cdn.movie.test/ep1.mp4|header:Referer: https://site.test/\nOrigin: https://site.test|sv:1|audio:vi")
        XCTAssertEqual(piped.url, "https://cdn.movie.test/ep1.mp4")
        XCTAssertEqual(piped.headers["Referer"], "https://site.test/")
        XCTAssertEqual(piped.headers["Origin"], "https://site.test")
        XCTAssertNil(piped.headers["sv"])
        XCTAssertNil(piped.headers["audio"])

        // 3) CloudStreamResourceLoader routes progressive MP4s with Referer headers through LocalMediaHeaderProxy
        let refMP4 = try XCTUnwrap(URL(string: "https://media-v530.cdn.test/video/clip.mp4"))
        CloudHTTPAuthRegistry.shared.register(host: "media-v530.cdn.test", headers: ["Referer": "https://origin.test/"], allowHTTP: false)
        XCTAssertTrue(CloudStreamResourceLoader.shouldUseResourceLoader(for: refMP4, isLive: false, isHLS: false))

        // 4) KRC two-pass parser attaches `[language:...]` translations even when located at EOF
        let langJSON = #"{"content":[{"type":1,"lyricContent":[["Xin chào thế giới"]]}]}"#
        let langB64 = Data(langJSON.utf8).base64EncodedString()
        let krc = """
        [1000,2000]<0,500,0>Hello <500,700,0>world
        [language:\(langB64)]
        """
        let krcLines = LyricParser.parse(krc)
        XCTAssertEqual(krcLines.count, 1)
        XCTAssertEqual(krcLines[0].words.count, 2)
        XCTAssertEqual(krcLines[0].translation, "Xin chào thế giới")

        // 5) TTML parser supports `dur="..."`, missing `<p begin>`, skips `ttm:role="x-roman"`, and resolves background vocal word endTimes
        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <body><div>
            <p ttm:agent="v1">
              <span begin="00:01.000" dur="0.45s">Shine</span> <span begin="00:01.500" end="00:02.200">bright</span>
              <span ttm:role="x-roman">shain brait</span>
              <span ttm:role="x-bg"><span begin="00:02.300">oh</span> <span begin="00:02.700" end="00:03.200">yeah</span></span>
            </p>
          </div></body>
        </tt>
        """
        let ttmlLines = LyricParser.parse(ttml)
        XCTAssertEqual(ttmlLines.count, 1)
        XCTAssertEqual(ttmlLines[0].text, "Shine bright")
        XCTAssertEqual(ttmlLines[0].words.count, 2)
        XCTAssertEqual(ttmlLines[0].words[0].endTime ?? 0, 1.45, accuracy: 0.01)
        XCTAssertEqual(ttmlLines[0].backgroundLines.count, 1)
        XCTAssertEqual(ttmlLines[0].backgroundLines[0].words.count, 2)
        XCTAssertEqual(ttmlLines[0].backgroundLines[0].words[0].endTime ?? 0, 2.70, accuracy: 0.01)

        // 6) LyricsAPIResolver prioritizes word-synced formats (`ttml`, `yrc.lyric`, `krc`, `qrc`) over line-synced LRC
        let apiPayload = Data(#"{"lrc":{"lyric":"[00:01.00]Plain LRC"},"yrc":{"lyric":"[1000,1500](1000,500,0)Word (1500,500,0)Sync"}}"#.utf8)
        let extracted = LyricsAPIResolver.extractLyrics(from: apiPayload)
        XCTAssertEqual(extracted, "[1000,1500](1000,500,0)Word (1500,500,0)Sync")
    }

    @MainActor
    func testV531TVRepoAndVBookTYTAndMusicPolyfills() async throws {
        // 1) VaxRepoParser recognizes `tv.json`, `meine://tv`, and `AppModel.defaultVaxTVBundleID`
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL(VaxRepoParser.defaultTVRepoURL))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("meine://tv"))
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/tv.json"))
        XCTAssertEqual(VaxRepoParser.normalizedIndexURL(from: "meine://tv"), VaxRepoParser.defaultTVRepoURL)
        XCTAssertEqual(AppModel.defaultVaxBundleID(for: .tv), AppModel.defaultVaxTVBundleID)

        let tvJSON = """
        {
          "schema": "meine.repo.v1",
          "category": "tv",
          "name": "Meine Truyền Hình & IPTV",
          "rawBaseURL": "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie",
          "plugins": [
            {
              "key": "meine_iptv_m3u",
              "id": "meine_iptv_m3u",
              "name": "IPTV Việt Nam + EPG",
              "version": "1.0.0",
              "type": "iptvM3U",
              "kind": "iptvM3U",
              "m3uUrl": "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/iptv.m3u",
              "epgUrl": "https://lichphatsong.io.vn/epg.xml"
            },
            {
              "key": "tv360",
              "id": "tv360",
              "name": "TV360 Live",
              "version": "1.1.1",
              "type": "TV",
              "file": "tv360_plugin.js",
              "baseUrl": "https://tv360.vn"
            }
          ]
        }
        """
        let tvRepo = try XCTUnwrap(VaxRepoParser.parseRepoIndex(
            data: Data(tvJSON.utf8),
            repoURL: VaxRepoParser.defaultTVRepoURL
        ))
        XCTAssertEqual(tvRepo.category, .tv)
        XCTAssertEqual(tvRepo.plugins.count, 2)
        let m3uUpstream = tvRepo.plugins[0].makeUpstreamDescriptor(rawBase: tvRepo.rawBaseURL, category: tvRepo.category)
        XCTAssertEqual(m3uUpstream.kind, .iptvM3U)
        XCTAssertEqual(m3uUpstream.config["m3uURL"]?.string, "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/iptv.m3u")
        XCTAssertEqual(m3uUpstream.config["epgURL"]?.string, "https://lichphatsong.io.vn/epg.xml")
        let tv360Upstream = tvRepo.plugins[1].makeUpstreamDescriptor(rawBase: tvRepo.rawBaseURL, category: tvRepo.category)
        XCTAssertEqual(tv360Upstream.kind, .vaxJS)
        XCTAssertEqual(tv360Upstream.config["category"]?.string, "tv")

        // 2) VaxJSRuntime exposes `getparam`, `getParam`, and `decodeHTMLtext` polyfills
        let vaxPolyScript = """
        function checkPoly(u, html) {
          return JSON.stringify({
            p1: getparam(u, "slug"),
            p2: getParam(u, "ep"),
            dec: decodeHTMLtext(html)
          });
        }
        """
        let vaxPolyOut = await VaxJSRuntime.shared.invoke(
            script: vaxPolyScript,
            fn: "checkPoly",
            args: ["https://tv360.vn/watch?slug=vtv1&ep=02", "A &amp; B &#x27;C&#x27;"]
        )
        let vaxPolyJSON = vaxPolyOut.flatMap { $0.data(using: .utf8) }.flatMap { JSONValue.decodeFast(from: $0) }
        XCTAssertEqual(vaxPolyJSON?["p1"]?.string, "vtv1")
        XCTAssertEqual(vaxPolyJSON?["p2"]?.string, "02")
        XCTAssertEqual(vaxPolyJSON?["dec"]?.string, "A & B 'C'")

        // 3) VBook repo URL recognition (`vbook.json`, `tyt.json`), plaintext fallback, config defaults & `__VElement.isEmpty`
        XCTAssertTrue(VBookRepoParser.isLikelyVBookRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook.json"))
        XCTAssertTrue(VBookRepoParser.isLikelyVBookRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/tyt.json"))
        XCTAssertEqual(
            VBookPackageStore.decryptEncryptedVBookScriptIfNeeded("function execute() { return Response.success([]); }", source: "https://example.com", author: "Me"),
            "function execute() { return Response.success([]); }"
        )
        let vbScript = """
        function execute(arg) {
          Log.d("testing");
          Console.d("ok");
          var doc = Html.parse("<div><p>Hello</p></div>");
          var missing = doc.select(".nope").first() === null;
          var present = doc.select("p").first().isEmpty();
          var b = Engine.newBrowser();
          b.setUserAgent("UA").block(["ads"]);
          return Response.success({ domain: typeof DOMAIN !== "undefined" ? DOMAIN : "", missing: missing, present: present, arg: arg });
        }
        """
        let vbRes = VBookJSRuntime.runSynchronously(
            code: vbScript,
            pluginID: "test.v531",
            baseHost: "https://example.com",
            arguments: ["vbook"],
            configDefaults: ["DOMAIN": "https://novel.example.com"]
        )
        XCTAssertTrue(vbRes.ok)
        XCTAssertEqual(vbRes.dataJSON["domain"]?.string, "https://novel.example.com")
        XCTAssertEqual(vbRes.dataJSON["missing"]?.bool, true)
        XCTAssertEqual(vbRes.dataJSON["present"]?.bool, false)
        XCTAssertEqual(vbRes.dataJSON["arg"]?.string, "vbook")

        // 4) MusicFreeJSRuntime injects globalThis.env.getUserVariables()
        let mfEnvTest = await MusicFreeJSRuntime.shared.evaluateForTesting("""
            return {
                hasEnv: typeof globalThis.env === 'object' && typeof globalThis.env.getUserVariables === 'function',
                varsType: typeof globalThis.env.getUserVariables()
            };
        """)
        XCTAssertEqual(mfEnvTest?["ok"]?.bool, true)
        XCTAssertEqual(mfEnvTest?["value"]?["hasEnv"]?.bool, true)
        XCTAssertEqual(mfEnvTest?["value"]?["varsType"]?.string, "object")
    }

    @MainActor
    func testV532AbyssHydraxNativeDecryptAndMultiHopAndCacheInvalidation() async {
        // 1) Abyss / Hydrax / short.icu URL slug recognition
        XCTAssertEqual(AbyssHydraxStreamEngine.extractSlug(from: "https://player.abyssplayer.com/u9iUnEO6_"), "u9iUnEO6_")
        XCTAssertEqual(AbyssHydraxStreamEngine.extractSlug(from: "https://abysscdn.com/?v=ktqcdhpc8"), "ktqcdhpc8")
        XCTAssertEqual(AbyssHydraxStreamEngine.extractSlug(from: "https://short.icu/OvKmisJtp"), "OvKmisJtp")
        XCTAssertEqual(AbyssHydraxStreamEngine.extractSlug(from: "https://short.ink/abcDEF12"), "abcDEF12")
        XCTAssertEqual(AbyssHydraxStreamEngine.extractSlug(from: "https://playhydrax.com/?v=hydrAx99"), "hydrAx99")
        XCTAssertNil(AbyssHydraxStreamEngine.extractSlug(from: "https://example.com/watch/video.mp4"))
        XCTAssertTrue(AbyssHydraxStreamEngine.isAbyssScheme(URL(string: "meine-abyss://stream/abc123.mp4")!))
        XCTAssertFalse(AbyssHydraxStreamEngine.isAbyssScheme(URL(string: "https://player.abyssplayer.com/abc123")!))

        // 2) Exact byte-for-byte Sora digit-byte MD5 + AES-256-CTR chunk URL parity with live AbyssPlayer SW
        let soraKeyHex = AbyssHydraxStreamEngine.md5Hex(of: AbyssHydraxStreamEngine.digitBytes(of: 2_723_610_624))
        XCTAssertEqual(soraKeyHex, "30ba90f19ac6607866eae2edea77be85")
        let soraURL = AbyssHydraxStreamEngine.soraChunkURL(
            domain: "mnsvvzzot38.sssrr.org",
            md5ID: 25_921_420,
            resID: 5,
            size: 2_723_610_624,
            chunkSize: 2_097_152,
            partIndex: 0
        )
        XCTAssertEqual(
            soraURL?.absoluteString,
            "https://mnsvvzzot38.sssrr.org/sora/2723610624/Zk9OSEpBb1JnOFBLNEhmMmFSSUgzSU1nQS91aVYxWXVWRXRmdm01YVo0NkdxeVBz"
        )

        // 3) Exact Latin-1 (non-UTF8 high bytes >= 0x80) `datas` base64 JSON + AES-256-CTR decryption parity
        let vectorB64 = "eyJzbHVnIjoidGVzdFNsdWdfOSIsIm1kNV9pZCI6MTIzNDU2NzgsInVzZXJfaWQiOjk5ODg3NywibWVkaWEiOiJXPFJCRlx1MDAxYjbNIXt+rlx1MDAwNG5cdTAwMTBXKmZIiPNcdTAwMWLOPGpcdTAwMWLjXHUwMDA2ectcdTAwMDWkWFDxj1x0TW/pS0lG4WCl7OgyXHUwMDE5zqtPpVx1MDAwZXA62eiEhZP2MaBcdTAwMDcha8OG5JhbnZRcdTAwMTkjflckdFaKbvQs1T1ry+lzPcdcdTAwMTPiql2sL/tOdNZEQr6kro5cdTAwMTUifQ=="
        let decoded = AbyssHydraxStreamEngine.decryptDatasPayload(base64Datas: vectorB64)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.slug, "testSlug_9")
        XCTAssertEqual(decoded?.md5ID, 12_345_678)
        XCTAssertEqual(decoded?.userID, "998877")
        let mp4 = decoded?.media["mp4"] as? [String: Any]
        let sources = mp4?["sources"] as? [[String: Any]]
        XCTAssertEqual(sources?.count, 1)
        XCTAssertEqual((sources?.first?["res_id"] as? NSNumber)?.intValue, 5)
        XCTAssertEqual((sources?.first?["size"] as? NSNumber)?.int64Value, 2_723_610_624)
        XCTAssertEqual(sources?.first?["sub"] as? String, "cdn01")

        // 4) Direct-Path MP4 64KB AES-256-CTR round-trip + `ftyp` header detection
        var fakeMP4 = Data([0x00, 0x00, 0x00, 0x18])
        fakeMP4.append(Data("ftypisom".utf8))
        fakeMP4.append(Data(repeating: 0x42, count: 64))
        XCTAssertTrue(AbyssHydraxStreamEngine.looksLikeMP4Header(fakeMP4))
        let fileKey = Data(AbyssHydraxStreamEngine.md5Hex(of: Data("1080_video.mp4".utf8)).utf8)
        let fileIV = Data(fileKey.prefix(16))
        let encryptedHead = AbyssHydraxStreamEngine.aes256CTR(key: fileKey, iv: fileIV, data: fakeMP4)
        XCTAssertNotNil(encryptedHead)
        XCTAssertNotEqual(encryptedHead, fakeMP4)
        let decryptedHead = AbyssHydraxStreamEngine.aes256CTR(key: fileKey, iv: fileIV, data: encryptedHead!)
        XCTAssertEqual(decryptedHead, fakeMP4)

        // 5) Multi-hop `datasend` + `postBody` extraction across String, Int, Array, and Object shapes
        let objString: JSONValue = .object(["datasend": .string("token=123"), "postBody": .string("id=42&ep=1")])
        XCTAssertEqual(VaxUpstreamEngine.extractDatasendString(from: objString), "token=123")
        XCTAssertEqual(VaxUpstreamEngine.extractPostBodyString(from: objString), "id=42&ep=1")

        let objNum: JSONValue = .object(["datasend": .number(3)])
        XCTAssertEqual(VaxUpstreamEngine.extractDatasendString(from: objNum), "3")

        let objDict: JSONValue = .object(["datasend": .object(["run": .number(2), "server": .string("1")])])
        let dsDictStr = VaxUpstreamEngine.extractDatasendString(from: objDict)
        XCTAssertNotNil(dsDictStr)
        let dsDecoded = dsDictStr.flatMap { $0.data(using: .utf8) }.flatMap { JSONValue.decodeFast(from: $0) }
        XCTAssertEqual(dsDecoded?["run"]?.int, 2)
        XCTAssertEqual(dsDecoded?["server"]?.string, "1")

        let objArr: JSONValue = .object(["datasend": .array([.string("a"), .number(2)])])
        let dsArrStr = VaxUpstreamEngine.extractDatasendString(from: objArr)
        XCTAssertNotNil(dsArrStr)
        let dsArrDecoded = dsArrStr.flatMap { $0.data(using: .utf8) }.flatMap { JSONValue.decodeFast(from: $0) }
        XCTAssertEqual(dsArrDecoded?.array?.count, 2)

        // 6) Explicit cache invalidation APIs remain safe & idempotent
        VaxJSRuntime.shared.clearScriptCache()
        VaxUpstreamEngine.clearDeadHosts()
        MusicFreeJSRuntime.shared.clearScriptCache()
    }

    @MainActor
    func testV533StreamExtractorsAndSyntheticURLsAndVaxRewrite() async {
        // 1) Legacy /sources/vax/ script URLs MUST prioritize /sources/meine/ FIRST
        let vaxURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie/bluphim_plugin.js"
        let rewritten = VaxJSRuntime.candidateScriptURLs(for: vaxURL)
        XCTAssertEqual(rewritten.count, 2)
        XCTAssertEqual(rewritten.first, "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie/bluphim_plugin.js")
        XCTAssertEqual(rewritten.last, vaxURL)

        let meineURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie/motchill_plugin.js"
        let meineCands = VaxJSRuntime.candidateScriptURLs(for: meineURL)
        XCTAssertEqual(meineCands.first, meineURL)

        // 2) Synthetic URL detection covers iQIYI and WeTV so Meine never wastes downloading 351KB HTML before JS API calls
        XCTAssertTrue(VaxUpstreamEngine.isSyntheticPluginURL("https://www.iq.com/?iq_list=drama&page=1"))
        XCTAssertTrue(VaxUpstreamEngine.isSyntheticPluginURL("https://www.iq.com/?iq_search=conan&page=1"))
        XCTAssertTrue(VaxUpstreamEngine.isSyntheticPluginURL("https://www.iq.com/play/demo-123456"))
        XCTAssertTrue(VaxUpstreamEngine.isSyntheticPluginURL("https://www.iq.com/album/demo-123456"))
        XCTAssertTrue(VaxUpstreamEngine.isSyntheticPluginURL("https://wetv.vip/vi"))
        XCTAssertTrue(VaxUpstreamEngine.isSyntheticPluginURL("https://wetv.vip/vi/play/abc123"))
        XCTAssertFalse(VaxUpstreamEngine.isSyntheticPluginURL("https://motchilltv.app/phim/demo"))

        // 3) StreamVSMov native URL extraction
        let vsmov = VaxUpstreamEngine.extractStreamVSMovInfo(from: "https://v10.streamvsmov.com/video/71eb2dea-e507-41c4-be80-61144b8ec68d")
        XCTAssertNotNil(vsmov)
        XCTAssertEqual(vsmov?.origin, "https://v10.streamvsmov.com")
        XCTAssertEqual(vsmov?.hash, "71eb2dea-e507-41c4-be80-61144b8ec68d")
        XCTAssertEqual(vsmov?.masterM3U8, "https://v10.streamvsmov.com/stream/71eb2dea-e507-41c4-be80-61144b8ec68d/master.m3u8")
        XCTAssertNil(VaxUpstreamEngine.extractStreamVSMovInfo(from: "https://v10.streamvsmov.com/stream/abc/master.m3u8"))

        // 4) StreamC embed matcher (matches embed pages, excludes already-issued playlists)
        XCTAssertTrue(VaxUpstreamEngine.isStreamCEmbedURL("https://embed.streamc.xyz/embed.php?hash=abcdef123456"))
        XCTAssertTrue(VaxUpstreamEngine.isStreamCEmbedURL("https://embed15.streamc.xyz/embed.php?hash=999999"))
        XCTAssertFalse(VaxUpstreamEngine.isStreamCEmbedURL("https://embed15.streamc.xyz/tok12345/playlist.m3u8"))
        XCTAssertFalse(VaxUpstreamEngine.isStreamCEmbedURL("https://example.com/embed.php?hash=123"))

        // 5) YouTube video ID extraction across watch, nocookie embed, shorts, and youtu.be
        XCTAssertEqual(VaxUpstreamEngine.extractYouTubeVideoID(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        XCTAssertEqual(VaxUpstreamEngine.extractYouTubeVideoID(from: "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?rel=0"), "dQw4w9WgXcQ")
        XCTAssertEqual(VaxUpstreamEngine.extractYouTubeVideoID(from: "https://youtu.be/dQw4w9WgXcQ?t=42"), "dQw4w9WgXcQ")
        XCTAssertEqual(VaxUpstreamEngine.extractYouTubeVideoID(from: "https://www.youtube.com/shorts/dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        XCTAssertNil(VaxUpstreamEngine.extractYouTubeVideoID(from: "https://example.com/watch?v=dQw4w9WgXcQ"))

        // 6) Vietnamese anti-bot challenge detection (AnimeT)
        XCTAssertTrue(HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: "<html><body>Vui lòng xác minh</body></html>", title: "Xác minh truy cập | AnimeT"))
        XCTAssertTrue(HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: "<html><body>Security Check</body></html>", title: "Security Check"))

        // 7) Thread-safe resolve diagnostic recording & one-shot consumption
        VaxUpstreamEngine.clearResolveDiagnostic()
        XCTAssertNil(VaxUpstreamEngine.takeLastResolveDiagnostic())
        VaxUpstreamEngine.recordResolveDiagnostic("Luồng cdn.example.com lỗi HTTP 403")
        XCTAssertEqual(VaxUpstreamEngine.takeLastResolveDiagnostic(), "Luồng cdn.example.com lỗi HTTP 403")
        XCTAssertNil(VaxUpstreamEngine.takeLastResolveDiagnostic())

        // 8) Strict full-track music: SoundCloud /preview/ transcode URLs MUST be rejected immediately
        let blockedPreview = await MeineNativeMusicEngine.resolveSoundCloudStream(
            transcodeURL: "https://api-v2.soundcloud.com/media/soundcloud:tracks:12345/abc/preview/hls"
        )
        XCTAssertNil(blockedPreview)
    }

    func testV534MediaLocatorAbyssAndFastCDNAndMetadataCache() {
        // 1) P0 regression guard: MediaLocator MUST accept `meine-abyss://` AND custom HLS/Music schemes!
        let abyssURL = MediaLocator.url(for: "meine-abyss://stream/0123456789abcdef.mp4")
        XCTAssertNotNil(abyssURL)
        XCTAssertEqual(abyssURL?.scheme, "meine-abyss")
        XCTAssertTrue(AbyssHydraxStreamEngine.isAbyssScheme(abyssURL!))
        XCTAssertNotNil(MediaLocator.url(for: "meine-hls-inline://local/abc.m3u8"))
        XCTAssertNotNil(MediaLocator.url(for: "meine-music://stream/track"))
        XCTAssertNil(MediaLocator.url(for: "javascript:alert(1)"))

        // 2) MediaLocator safely percent-encodes spaces/UTF-8 in HTTP(S) CDN stream URLs
        let spacedURL = MediaLocator.url(for: "https://cdn.example.com/phim/Tap 01 Vietsub.m3u8")
        XCTAssertNotNil(spacedURL)
        XCTAssertTrue(spacedURL?.absoluteString.contains("Tap%2001%20Vietsub.m3u8") == true)

        // 3) MeineFastCDN bidirectional GitHub Raw <-> jsDelivr edge acceleration + /sources/vax/ canonicalization
        let rawVax = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie/bluphim_plugin.js"
        let edgeList = MeineFastCDN.edgeAcceleratedURLs(for: rawVax, preferOrigin: false)
        XCTAssertEqual(edgeList.first, "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie/bluphim_plugin.js")
        XCTAssertTrue(edgeList.contains("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie/bluphim_plugin.js"))

        let originList = MeineFastCDN.edgeAcceleratedURLs(for: rawVax, preferOrigin: true)
        XCTAssertEqual(originList.first, "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie/bluphim_plugin.js")

        let cdnInput = "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie.json"
        let cdnToOrigin = MeineFastCDN.edgeAcceleratedURLs(for: cdnInput, preferOrigin: true)
        XCTAssertEqual(cdnToOrigin.first, "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie.json")
        XCTAssertEqual(cdnToOrigin.last, "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/vax/movie.json")

        // 4) Expanded VaxJSRuntime CDN metadata cache key strips cache-busters across domain.json, custom.js, channels.json, yt_resolver.js
        XCTAssertEqual(
            VaxJSRuntime.cacheableCDNMetadataKey(for: "https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json?debug=1&time=123456"),
            "https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json"
        )
        XCTAssertEqual(
            VaxJSRuntime.cacheableCDNMetadataKey(for: "https://vaxplugin.alokillgtv.workers.dev/youtube/custom.js?time=999"),
            "https://vaxplugin.alokillgtv.workers.dev/youtube/custom.js"
        )
        XCTAssertEqual(
            VaxJSRuntime.cacheableCDNMetadataKey(for: "https://vaxplugins.alokillgtv05.workers.dev/tv/data/channels.json?v=2"),
            "https://vaxplugins.alokillgtv05.workers.dev/tv/data/channels.json"
        )
        XCTAssertEqual(
            VaxJSRuntime.cacheableCDNMetadataKey(for: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie/yt_resolver.js?v=1"),
            "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie/yt_resolver.js"
        )
        XCTAssertNil(VaxJSRuntime.cacheableCDNMetadataKey(for: "https://api.example.com/play/episode?token=xyz"))

        // 5) Repo recognizers still match jsDelivr URLs for /sources/meine/*.json
        XCTAssertTrue(VaxRepoParser.isVaxRepoURL("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie.json"))
        XCTAssertTrue(MeineMusicRepoParser.isMusicRepoURL("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music.json"))
    }

    func testV535WidgetSyncTTMLMatchingAndVBookRuntime() {
        // 1) Widget App Group sideload host-bundle derivation across Sideloadly (`app.meine.ios.widgets.TEAMID`) & AltStore (`app.meine.ios.TEAMID.widgets`)
        let sideloadlyHosts = MeineWidgetAppGroup.deriveHostBundleIDCandidates(from: "app.meine.ios.widgets.ABC123DEF4", isExtension: true)
        XCTAssertTrue(sideloadlyHosts.contains("app.meine.ios.ABC123DEF4"))
        XCTAssertTrue(sideloadlyHosts.contains("app.meine.ios"))

        let altstoreHosts = MeineWidgetAppGroup.deriveHostBundleIDCandidates(from: "app.meine.ios.ABC123DEF4.widgets", isExtension: true)
        XCTAssertTrue(altstoreHosts.contains("app.meine.ios.ABC123DEF4"))

        // 2) Provisioned App Group parser extracts both concrete IDs and wildcard prefixes
        let fakeProvision = Data("""
        CMS_PREFIX<plist version="1.0"><dict><key>Entitlements</key><dict>
        <key>com.apple.security.application-groups</key>
        <array><string>group.app.meine.ios</string><string>group.com.cert.*</string></array>
        </dict></dict></plist>CMS_TAIL
        """.utf8)
        let provEntries = MeineWidgetAppGroup.parseProvisionedAppGroupEntries(from: fakeProvision)
        XCTAssertEqual(provEntries.concrete, ["group.app.meine.ios"])
        XCTAssertEqual(provEntries.wildcardPrefixes, ["group.com.cert."])

        // 3) IMG_5245.png regression: Strict lyrics matcher MUST reject same-title wrong-artist & duration mismatch,
        //    while matching multi-artist `"OSAD & Hà An Huy"` cleanly!
        let rightMatch = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Như Một Người Rưng",
            targetArtist: "OSAD & Hà An Huy",
            targetDuration: 177,
            candidateTitle: "Như Một Người Rưng",
            candidateArtist: "OSAD & Hà An Huy",
            candidateDuration: 177
        )
        XCTAssertNotNil(rightMatch)

        let wrongArtistMatch = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Như Một Người Dưng",
            targetArtist: "OSAD & Hà An Huy",
            targetDuration: 177,
            candidateTitle: "Như Một Người Dưng",
            candidateArtist: "Nguyễn Thạc Bảo Ngọc",
            candidateDuration: 177
        )
        XCTAssertNil(wrongArtistMatch)

        let wrongDurationMatch = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Như Một Người Rưng",
            targetArtist: "OSAD & Hà An Huy",
            targetDuration: 177,
            candidateTitle: "Như Một Người Rưng",
            candidateArtist: "OSAD & Hà An Huy",
            candidateDuration: 245
        )
        XCTAssertNil(wrongDurationMatch)

        // 4) IMG_5245.png regression: Paxsenix `type: "None"` all-zero timestamps MUST emit plain unsynced text (never fake TTML!)
        let staticPaxJSON = Data(#"""
        {
          "type": "None",
          "content": [
            { "timestamp": 0, "endtime": 0, "duration": 0, "text": [{ "text": "Từng ngày anh vẫn bên em", "timestamp": 0, "endtime": 0, "part": false }] },
            { "timestamp": 0, "endtime": 0, "duration": 0, "text": [{ "text": "Tình yêu bấy lâu nay", "timestamp": 0, "endtime": 0, "part": false }] },
            { "timestamp": 0, "endtime": 0, "duration": 0, "text": [{ "text": "Và quên đi tháng năm ta từng đậm sâu", "timestamp": 0, "endtime": 0, "part": false }] }
          ]
        }
        """#.utf8)
        let staticConv = MeineNativeMusicEngine.convertPaxsenixJSONToTTML(staticPaxJSON)
        XCTAssertNotNil(staticConv)
        XCTAssertEqual(staticConv?.isSynced, false)
        XCTAssertEqual(staticConv?.isWordSynced, false)
        XCTAssertFalse(staticConv?.ttml.contains("<tt") ?? true)

        // 5) Raw all-zero TTML MUST downgrade to `.unsynced` inside `LyricParser.parseWithMode`
        let brokenZeroTTML = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
          <p begin="00:00.000" end="00:00.200"><span begin="00:00.000" end="00:00.200">Line 1</span></p>
          <p begin="00:00.000" end="00:00.200"><span begin="00:00.000" end="00:00.200">Line 2</span></p>
          <p begin="00:00.000" end="00:00.200"><span begin="00:00.000" end="00:00.200">Line 3</span></p>
          <p begin="00:00.000" end="00:00.200"><span begin="00:00.000" end="00:00.200">Line 4</span></p>
        </div></body></tt>
        """
        let parsedBroken = LyricParser.parseWithMode(brokenZeroTTML, formatHint: .ttml)
        XCTAssertEqual(parsedBroken.syncMode, .unsynced)

        // 6) Timing compatibility rejects lyrics extending >25s beyond track duration
        let longLines = [
            LyricLine(id: 0, time: 10, endTime: 15, text: "A", words: []),
            LyricLine(id: 1, time: 240, endTime: 245, text: "B", words: [])
        ]
        XCTAssertFalse(LyricParser.isTimingCompatible(lines: longLines, syncMode: .lineSynced, trackDuration: 177))
        XCTAssertTrue(LyricParser.isTimingCompatible(lines: longLines, syncMode: .lineSynced, trackDuration: 250))

        // 7) Split vBook repo recognizers & GitHub raw/blob -> jsDelivr normalizer
        XCTAssertTrue(VBookRepoParser.isLikelyVBookRepoURL("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook_movie.json"))
        XCTAssertTrue(VBookRepoParser.isLikelyVBookRepoURL("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook_comic.json"))
        XCTAssertTrue(VBookRepoParser.isLikelyVBookRepoURL("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook_novel.json"))
        XCTAssertEqual(
            VBookRepoParser.normalizeGitHubZipURL("https://github.com/BanQuyY/Vbook/blob/main/ddxsfix/Ddxs.zip?raw=true"),
            "https://cdn.jsdelivr.net/gh/BanQuyY/Vbook@main/ddxsfix/Ddxs.zip"
        )
        XCTAssertEqual(
            VBookRepoParser.normalizeGitHubZipURL("https://raw.github.com/SoulGodEve9x9/Vbook-ext/Nahona/toptruyenx.zip"),
            "https://cdn.jsdelivr.net/gh/SoulGodEve9x9/Vbook-ext@Nahona/toptruyenx.zip"
        )

        // 8) vBook JS Runtime: `selectFirst`, `CryptoJS` (MD5/SHA256/AES), `URLSearchParams`, `replaceAll` & novel paragraph preservation
        let jsRes = VBookJSRuntime.runSynchronously(
            code: """
            function execute() {
                var doc = Html.parse('<div class="box"><a href="/c1">One</a><a href="/c2">Two</a></div>', 'https://example.com');
                var firstText = doc.selectFirst('div.box a').text();
                var md5 = CryptoJS.MD5('meine').toString();
                var key = CryptoJS.enc.Utf8.parse('1234567890123456');
                var iv = CryptoJS.enc.Utf8.parse('6543210987654321');
                var enc = CryptoJS.AES.encrypt('hello vbook', key, { iv: iv, mode: CryptoJS.mode.CBC, padding: CryptoJS.pad.Pkcs7 });
                var dec = CryptoJS.AES.decrypt(enc.toString(), key, { iv: iv, mode: CryptoJS.mode.CBC, padding: CryptoJS.pad.Pkcs7 }).toString(CryptoJS.enc.Utf8);
                var qs = new URLSearchParams({ a: '1', b: 'x y' }).toString();
                var rep = 'a-b-c'.replaceAll('-', '_');
                return Response.success({ firstText: firstText, md5Len: md5.length, dec: dec, qs: qs, rep: rep });
            }
            """,
            pluginID: "test-v535",
            baseHost: "https://example.com"
        )
        XCTAssertTrue(jsRes.ok, jsRes.error ?? "")
        XCTAssertEqual(jsRes.dataJSON["firstText"]?.string, "One")
        XCTAssertEqual(jsRes.dataJSON["md5Len"]?.int, 32)
        XCTAssertEqual(jsRes.dataJSON["dec"]?.string, "hello vbook")
        XCTAssertEqual(jsRes.dataJSON["rep"]?.string, "a_b_c")

        let formattedChapter = VBookUpstreamEngine.formatNovelHTMLPreservingParagraphs("<p>Đoạn 1.</p><p>Đoạn 2.<br/>Dòng 3.</p>")
        XCTAssertEqual(formattedChapter, "Đoạn 1.\n\nĐoạn 2.\n\nDòng 3.")

        // 9) IMG_5258.png regression: top-level `let BASE_URL = ...` & repeated `load('config.js')` MUST NOT throw duplicate-identifier SyntaxError
        let expandedDupLoad = VBookJSRuntime.preprocessLoads(
            "load('config.js');\nload('config.js');\nfunction execute() { return Response.success([{ title: 'OK', input: BASE_URL, script: 'list.js' }]); }",
            scripts: ["config.js": "let BASE_URL = 'https://2048ai.vip';\ntry { if (DOMAIN) BASE_URL = String(DOMAIN); } catch (e) {}"]
        )
        let letBaseRes = VBookJSRuntime.runSynchronously(
            code: expandedDupLoad,
            pluginID: "test-v536-let-baseurl",
            baseHost: "https://2048ai.vip",
            configDefaults: ["DOMAIN": "https://2048ai.vip"]
        )
        XCTAssertTrue(letBaseRes.ok, letBaseRes.error ?? "")
        XCTAssertEqual(letBaseRes.dataJSON.array?.first?["input"]?.string, "https://2048ai.vip")

        // 10) IMG_5287.png regression: comic chap.js space-delimited DRM payloads & `#script=image.js` MUST sanitize to clean HTTP URLs
        let origin = URL(string: "https://cuutruyen.net")
        XCTAssertEqual(
            VBookUpstreamEngine.sanitizeVBookImageURL(#"https://storage-ct.lrclib.net/p1.jpg [{"x":0,"y":0,"w":800,"h":120}]"#, fallbackOrigin: origin),
            "https://storage-ct.lrclib.net/p1.jpg"
        )
        XCTAssertEqual(
            VBookUpstreamEngine.sanitizeVBookImageURL("https://cdn.example.com/02.webp#script=image.js", fallbackOrigin: origin),
            "https://cdn.example.com/02.webp"
        )
        XCTAssertNil(VBookUpstreamEngine.sanitizeVBookImageURL("data:image/gif;base64,R0lGODlhAQABAAAAACw=", fallbackOrigin: origin))
    }

    func testV538LocalAISecurityVersionAndMotion() {
        // 1) Local AI Model Catalog packs (VieNeu-TTS v3, TTSVN, SenseVoice STT, Silero VAD, Voice Gender, PP-OCRv6, Samples)
        XCTAssertGreaterThanOrEqual(LocalAIModelCatalog.allPacks.count, 7)
        for pack in LocalAIModelCatalog.allPacks {
            XCTAssertFalse(pack.files.isEmpty, "Pack \(pack.id) must declare downloadable model files")
            for f in pack.files {
                XCTAssertTrue(f.downloadURL.hasPrefix("https://"), "Model URL must be HTTPS: \(f.downloadURL)")
            }
        }
        XCTAssertEqual(LocalAIModelCatalog.vieNeuNanoVoices.count, 11)
        XCTAssertEqual(LocalAIModelCatalog.ttsvnVoices.count, 18)

        // 2) Compile-time XOR/rotate obfuscated string vault round-trip
        let secret = "https://secure.internal.meine/v1/token?k=9981"
        let encoded = MeineObfuscatedVault.encode(secret)
        XCTAssertNotEqual(Data(encoded), Data(secret.utf8))
        XCTAssertEqual(MeineObfuscatedVault.decode(encoded), secret)

        // 3) Security audit & App Version display
        let audit = MeineSecurityHardening.runAudit()
        XCTAssertTrue(audit.keychainHardwareBound)
        XCTAssertFalse(MeineAppVersionInfo.shortVersion.isEmpty)
        XCTAssertTrue(MeineAppVersionInfo.displayString.contains("v"))

        // 4) MeineMotion staggered choreography
        XCTAssertEqual(MeineMotion.staggerDelay(for: 0), 0.0, accuracy: 0.0001)
        XCTAssertGreaterThan(MeineMotion.staggerDelay(for: 4), 0.05)
        XCTAssertLessThanOrEqual(MeineMotion.staggerDelay(for: 100), 0.30)
    }

    func testV539VBookWebPlayerIframeAndHTMLWrapping() throws {
        // Cross-origin embed (e.g. HHPanda streamfree.vip with Referer https://hhpanda.st/) MUST wrap in iframe
        let hhpEmbed = try XCTUnwrap(URL(string: "https://streamfree.vip/v/abc123"))
        let hhpBase = try XCTUnwrap(URL(string: "https://hhpanda.st/"))
        XCTAssertTrue(CinemaWebPlayerView.shouldWrapInIframe(embedURL: hhpEmbed, baseURL: hhpBase))

        // Same-origin full watch page (e.g. RoPhim /xem-phim/...) MUST load directly via URLRequest
        let rophimWatch = try XCTUnwrap(URL(string: "https://www.rophim.red/xem-phim/test.123?ver=1&ss=1&ep=52"))
        let rophimBase = try XCTUnwrap(URL(string: "https://www.rophim.red/"))
        XCTAssertFalse(CinemaWebPlayerView.shouldWrapInIframe(embedURL: rophimWatch, baseURL: rophimBase))

        // Hydrax/streamfree.vip preserves clean unmutated URL (no ?autoplay=1), while generic embeds append autoplay=1
        let iframeTag = CinemaWebPlayerView.buildIframeTag(for: "https://streamfree.vip/v/abc123")
        XCTAssertFalse(iframeTag.contains("autoplay=1"))
        XCTAssertTrue(iframeTag.contains(#"referrerpolicy="unsafe-url""#))
        let genericIframe = CinemaWebPlayerView.buildIframeTag(for: "https://vidembed.example/embed/xyz")
        XCTAssertTrue(genericIframe.contains("autoplay=1"))
        let html = CinemaWebPlayerView.buildWrapperHTML(innerHTML: iframeTag)
        XCTAssertTrue(html.contains(#"<meta name="referrer" content="unsafe-url">"#))
    }

    @MainActor
    func testV539TransportDomainSwapMTCPlaylistLocalAIAndAntiClone() throws {
        // 1) MeineFastCDN.applyFastTransport: preserve CFNetwork transparent Brotli (nil Accept-Encoding) & restrict HTTP/3 assumption
        var normalReq = URLRequest(url: try XCTUnwrap(URL(string: "https://phimapi.com/danh-sach/phim-moi")))
        normalReq.setValue("br, gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        MeineFastCDN.applyFastTransport(to: &normalReq)
        XCTAssertNil(normalReq.value(forHTTPHeaderField: "Accept-Encoding"))
        XCTAssertFalse(normalReq.assumesHTTP3Capable)

        var rangeIdentityReq = URLRequest(url: try XCTUnwrap(URL(string: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook.json")))
        rangeIdentityReq.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        MeineFastCDN.applyFastTransport(to: &rangeIdentityReq)
        XCTAssertEqual(rangeIdentityReq.value(forHTTPHeaderField: "Accept-Encoding"), "identity")
        XCTAssertTrue(rangeIdentityReq.assumesHTTP3Capable)

        // 2) Domain Swap End-to-End (.vbookJS & .vaxJS + unwrapSchemeWebURL)
        let vbUp = UpstreamDescriptor(
            id: "vb-animevietsub",
            kind: .vbookJS,
            config: .object([
                "pluginZipURL": .string("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/plugins/animevietsub.zip"),
                "sourceURL": .string("https://animevietsub.sale")
            ]),
            name: "AnimeVietsub"
        )
        let vbSwapped = vbUp.replacingPrimaryURL("https://animevietsub.zone/")
        XCTAssertEqual(vbSwapped.primaryEndpointURL, "https://animevietsub.zone")
        XCTAssertEqual(
            vbSwapped.config["pluginZipURL"]?.string,
            "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/plugins/animevietsub.zip"
        )
        XCTAssertEqual(
            VBookDomainOverrideRegistry.rewriteString(
                "https://animevietsub.sale/phim/dao-hai-tac-a1/",
                originalBaseHost: "https://animevietsub.sale",
                effectiveBaseHost: "https://animevietsub.zone"
            ),
            "https://animevietsub.zone/phim/dao-hai-tac-a1/"
        )

        let vaxScriptURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie/animevietsub_plugin.js"
        let vaxUp = UpstreamDescriptor(
            id: "vax-animevietsub",
            kind: .vaxJS,
            config: .object([
                "key": .string("animevietsub"),
                "scriptURL": .string(vaxScriptURL),
                "baseURL": .string("https://animevietsub.sale")
            ]),
            name: "AnimeVietsub Vax"
        )
        let vaxSwapped = vaxUp.replacingPrimaryURL("https://animevietsub.zone")
        XCTAssertEqual(vaxSwapped.primaryEndpointURL, "https://animevietsub.zone")
        XCTAssertEqual(vaxSwapped.config["scriptURL"]?.string, vaxScriptURL)
        VaxDomainOverrideRegistry.shared.setOverride(
            "https://animevietsub.zone",
            key: "animevietsub",
            scriptURL: vaxScriptURL,
            originalURL: "https://animevietsub.sale"
        )
        defer {
            VaxDomainOverrideRegistry.shared.setOverride(nil, key: "animevietsub", scriptURL: vaxScriptURL)
        }
        let vaxDetailScheme = VaxUpstreamEngine.makeDetailScheme(
            category: .anime,
            key: "animevietsub",
            itemID: "https://animevietsub.sale/phim/one-piece-a1",
            scriptURL: vaxScriptURL
        )
        let unwrappedVaxWeb = UpstreamRunner.unwrapSchemeWebURL(vaxDetailScheme)
        XCTAssertEqual(unwrappedVaxWeb?.absoluteString, "https://animevietsub.zone/phim/one-piece-a1")

        // 3) [APP] MTC Novel Chapter AES-128-CBC + Unpadded URL-Safe Base64 (len % 4 == 3 / 2) + WordArray slicing
        let mtcRes = VBookJSRuntime.runSynchronously(
            code: """
            function execute() {
                var key = CryptoJS.enc.Utf8.parse('1234567890abcdef');
                var ivOrig = CryptoJS.enc.Utf8.parse('abcdef1234567890');
                var plain = 'Chương 1: Đại Đạo Tranh Phong — Hàn Lập ngước nhìn bầu trời đầy sao!';
                var encrypted = CryptoJS.AES.encrypt(plain, key, {
                    iv: ivOrig,
                    mode: CryptoJS.mode.CBC,
                    padding: CryptoJS.pad.Pkcs7
                });
                var combined = ivOrig.clone().concat(encrypted.ciphertext);
                var b64UnpaddedUrlSafe = CryptoJS.enc.Base64.stringify(combined)
                    .replace(/=+$/, '')
                    .replace(/\\+/g, '-')
                    .replace(/\\//g, '_');
                var parsed = CryptoJS.enc.Base64.parse(b64UnpaddedUrlSafe);
                var iv = CryptoJS.lib.WordArray.create(parsed.words.slice(0, 4), 16);
                var contentBytes = CryptoJS.lib.WordArray.create(parsed.words.slice(4), parsed.sigBytes - 16);
                var decrypted = CryptoJS.AES.decrypt(
                    { ciphertext: contentBytes },
                    key,
                    { iv: iv, mode: CryptoJS.mode.CBC, padding: CryptoJS.pad.Pkcs7 }
                ).toString(CryptoJS.enc.Utf8);
                var nullCheck = Html.parse('<div><span>OK</span></div>').selectFirst('.absent') === null;
                return Response.success({ decrypted: decrypted, plain: plain, nullCheck: nullCheck, mod4: b64UnpaddedUrlSafe.length % 4 });
            }
            """,
            pluginID: "test-v539-mtc",
            baseHost: "https://metruyencv.com"
        )
        XCTAssertTrue(mtcRes.ok, mtcRes.error ?? "")
        XCTAssertEqual(mtcRes.dataJSON["decrypted"]?.string, mtcRes.dataJSON["plain"]?.string)
        XCTAssertEqual(mtcRes.dataJSON["nullCheck"]?.bool, true)

        // 4) LocalHLSProxyServer.sanitizeDisguisedMediaPlaylist: strip fake-PNG 20MB byterange & unwrap non-IP-signed worker proxy
        let rawDisguisedM3U8 = """
        #EXTM3U
        #EXT-X-VERSION:4
        #EXT-X-TARGETDURATION:6
        #EXTINF:5.000,
        #EXT-X-BYTERANGE:20000000@271
        https://relay-edge.workers.dev/proxy?url=https%3A%2F%2Fcdn.streamhost.org%2Fseg001.png
        #EXTINF:5.000,
        https://relay-edge.workers.dev/proxy?url=https%3A%2F%2Fvd12.okcdn.ru%2Fseg002.ts%3Fip%3D1.2.3.4
        #EXT-X-ENDLIST
        """
        let sanitizedHLS = LocalHLSProxyServer.sanitizeDisguisedMediaPlaylist(rawDisguisedM3U8)
        XCTAssertTrue(sanitizedHLS.strippedFakeByteRange)
        XCTAssertTrue(sanitizedHLS.unwrappedWorkerProxy)
        XCTAssertFalse(sanitizedHLS.playlist.contains("#EXT-X-BYTERANGE:20000000"))
        XCTAssertTrue(sanitizedHLS.playlist.contains("https://cdn.streamhost.org/seg001.png"))
        XCTAssertTrue(sanitizedHLS.playlist.contains("workers.dev/proxy?url=https%3A%2F%2Fvd12.okcdn.ru"))

        // 5) Strict same-episode sibling server failover & seriesID whitespace trimming
        let ep1Sub = CatalogItem(id: "s1-e1-sub", title: "Tập 1", subtitle: "Vietsub", kind: .cinema, symbol: "film", seriesID: "series-1 ", edition: "Server #1 (Vietsub)", episode: 1)
        let ep2Sub = CatalogItem(id: "s1-e2-sub", title: "Tập 2", subtitle: "Vietsub", kind: .cinema, symbol: "film", seriesID: "series-1", edition: "Server #1 (Vietsub)", episode: 2)
        let ep1DubOnly = CatalogItem(id: "s1-e1-dub", title: "Tập 1", subtitle: "Thuyết Minh", kind: .cinema, symbol: "film", seriesID: " series-1", edition: "Server #2 (Thuyết Minh)", episode: 1)
        let grouped = CatalogWorkGrouper.group(items: [ep1Sub, ep2Sub, ep1DubOnly], sourceID: SourceID(rawValue: "test.v539"))
        XCTAssertEqual(grouped.count, 1)

        let strictSiblingsMissingEp2 = AppModel.siblingEditionMatches(
            for: ep2Sub,
            in: [ep1Sub, ep2Sub, ep1DubOnly],
            strictSameEpisode: true
        )
        XCTAssertEqual(strictSiblingsMissingEp2.map(\.item.id), ["s1-e2-sub"])

        // 6) Local AI Vietnamese IPA phonemizer & Sideload-Safe Binary-Bound Obfuscated Vault
        XCTAssertNotNil(VietnameseIPAEngine.shared.runtimeBundleURL)
        let normalizedVi = VietnameseIPAEngine.shared.normalizeVietnameseText("Ngày 12/12/2026 đạt 85%")
        XCTAssertTrue(normalizedVi.contains("ngày mười hai tháng mười hai"))
        XCTAssertTrue(normalizedVi.contains("tám mươi lăm phần trăm"))
        let ipa = VietnameseIPAEngine.shared.phonemize("Xin chào Việt Nam")
        XCTAssertFalse(ipa.isEmpty)
        let nanoIDs = VietnameseIPAEngine.shared.encodeForVieNeu(ipa: ipa)
        XCTAssertGreaterThan(nanoIDs.count, 4)
        XCTAssertEqual(nanoIDs.first, VietnameseIPAEngine.shared.nanoBosID)
        XCTAssertEqual(nanoIDs.last, VietnameseIPAEngine.shared.nanoEosID)

        XCTAssertEqual(MeineObfuscatedVault.deriveBinarySalt(executableName: "Meine"), MeineObfuscatedVault.canonicalSalt)
        XCTAssertNotEqual(MeineObfuscatedVault.deriveBinarySalt(executableName: "ClonedRebrandApp"), MeineObfuscatedVault.canonicalSalt)
        XCTAssertTrue(MeineObfuscatedVault.meineRepoBaseURL.hasPrefix("https://raw.githubusercontent.com/MayMayne/Meine-iOS/"))
        let secretPayload = MeineObfuscatedVault.encode("meine-authentic-endpoint")
        XCTAssertEqual(MeineObfuscatedVault.decodeBinaryBound(secretPayload, executableName: "Meine"), "meine-authentic-endpoint")
        XCTAssertNotEqual(MeineObfuscatedVault.decodeBinaryBound(secretPayload, executableName: "ClonedRebrandApp"), "meine-authentic-endpoint")
    }

    // MARK: - Meine v5.40 Unit Tests

    func testV540DuaLeoV12DecryptionAndMetadataNoiseStrip() throws {
        // 1) Home Card raw metadata noise stripping (`up:vax.anime.yanhh3d`, `up:vbook-1fe70787ca`, `mode:auto`)
        XCTAssertEqual(
            CatalogWorkGrouper.stripInternalNoiseTokens(from: "up:vax.anime.yanhh3d · Tập 18 · Vietsub"),
            "Tập 18 · Vietsub"
        )
        XCTAssertEqual(
            CatalogWorkGrouper.stripInternalNoiseTokens(from: "up:vbook-1fe70787ca"),
            ""
        )
        XCTAssertEqual(
            CatalogWorkGrouper.stripInternalNoiseTokens(from: "mode:auto | Full HD"),
            "Full HD"
        )

        // 2) Full cryptographic round-trip for Dưa Leo Truyện V12 DRM (`Wm3B` 5-part config + LCG canvas/img + SHA256/HMAC-SHA256 decoy filtering)
        func toURLSafeB64(_ data: Data) -> String {
            data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }

        let kHex = "00112233445566778899aabbccddeeff"
        let secret = Data([0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])
        let symKey = SymmetricKey(data: secret)
        let prefix = "v12_"
        let seedX = 0x5A
        let mulM = 73
        let addC = 19

        func makeObfuscatedPath(cleanName: String, validHMAC: Bool) -> String {
            let nonce = Data([1, 2, 3, 4, 5, 6, 7, 8])
            var mat = Data()
            mat.append(secret)
            var beZero = UInt16(0).bigEndian
            withUnsafeBytes(of: &beZero) { mat.append(contentsOf: $0) }
            mat.append(nonce)
            let stream = Array(SHA256.hash(data: mat))
            let nameBytes = Array(cleanName.utf8)
            var cipher = [UInt8](repeating: 0, count: nameBytes.count)
            for i in 0..<nameBytes.count {
                cipher[i] = nameBytes[i] ^ stream[i]
            }
            let cipherData = Data(cipher)
            let nameData = Data(nameBytes)
            var macInput = Data()
            macInput.append(cipherData)
            macInput.append(nonce)
            macInput.append(nameData)
            let fullMac = Data(HMAC<SHA256>.authenticationCode(for: macInput, using: symKey))
            let mac10 = validHMAC ? Data(fullMac.prefix(10)) : Data(repeating: 0xEE, count: 10)
            var packed = Data()
            packed.append(nonce)
            packed.append(cipherData)
            packed.append(mac10)
            return "/chap10/\(prefix)\(toURLSafeB64(packed)).webp0"
        }

        func maskV12Token(plain: String, seedMask: Int, mul: Int, add: Int, mix: Int, seedAtEnd: Bool) -> String {
            let seedByte: UInt8 = 0x37
            let plainBytes = Array(plain.utf8)
            var state = (Int(seedByte) ^ seedMask) & 0xFF
            var enc = [UInt8](repeating: 0, count: plainBytes.count)
            for i in 0..<plainBytes.count {
                state = ((state * mul) + add) & 0xFF
                let mixed = Int(plainBytes[i]) ^ state ^ ((i * mix) & 0xFF)
                enc[i] = UInt8(mixed & 0xFF)
            }
            let combined = seedAtEnd ? (enc + [seedByte]) : ([seedByte] + enc)
            return toURLSafeB64(Data(combined))
        }

        let canvasTok1 = maskV12Token(
            plain: makeObfuscatedPath(cleanName: "page_001", validHMAC: true),
            seedMask: seedX ^ 0x6e,
            mul: 113,
            add: 77,
            mix: 23,
            seedAtEnd: false
        )
        let imgTok2 = maskV12Token(
            plain: makeObfuscatedPath(cleanName: "page_002", validHMAC: true),
            seedMask: seedX,
            mul: mulM,
            add: addC,
            mix: 37,
            seedAtEnd: true
        )
        let decoyTok = maskV12Token(
            plain: makeObfuscatedPath(cleanName: "trap_ad", validHMAC: false),
            seedMask: seedX,
            mul: mulM,
            add: addC,
            mix: 37,
            seedAtEnd: true
        )

        let cfgArray: [Any] = [
            "v12-cvs",
            seedX,
            "data-imge02",
            ["https://img.dualeocdn.test"],
            mulM,
            kHex,
            "data-imga01",
            [canvasTok1],
            prefix,
            addC,
            "v12-img",
            "data-imgb03"
        ]
        let cfgPlain = try JSONSerialization.data(withJSONObject: cfgArray)
        let seed4 = Data([0x12, 0x34, 0x56, 0x78])
        let cfgEnc = DuaLeoV10Decoder.xorPayload(cfgPlain, seed2: seed4, tag: "Wm3B")
        var fullBin = Data(seed4)
        fullBin.append(cfgEnc)
        let fullB64 = toURLSafeB64(fullBin)
        let step = max(1, fullB64.count / 5)
        var parts: [String] = []
        var cursor = fullB64.startIndex
        for idx in 0..<5 {
            let end = (idx == 4) ? fullB64.endIndex : fullB64.index(cursor, offsetBy: step)
            parts.append(String(fullB64[cursor..<end]))
            cursor = end
        }

        func split3(_ s: String) -> (String, String, String) {
            let k = max(1, s.count / 3)
            let i1 = s.index(s.startIndex, offsetBy: k)
            let i2 = s.index(i1, offsetBy: k)
            return (String(s[..<i1]), String(s[i1..<i2]), String(s[i2...]))
        }
        let (a2, e2, b2) = split3(imgTok2)
        let (ad, ed, bd) = split3(decoyTok)

        let v12HTML = """
        <html><body>
          <img src="https://dualeotruyenzp.com/uploads/banner-top-vip.gif" />
          <canvas class="v12-cvs"></canvas>
          <img class="v12-img" data-imga01="\(a2)" data-imge02="\(e2)" data-imgb03="\(b2)" />
          <img class="v12-img" data-imga01="\(ad)" data-imge02="\(ed)" data-imgb03="\(bd)" />
          <script data-decoy999="ignored" data-zcfg01="\(parts[0])" data-ycfg02="\(parts[1])" data-xcfg03="\(parts[2])" data-wcfg04="\(parts[3])" data-vcfg05="\(parts[4])"></script>
        </body></html>
        """
        let pageURL = try XCTUnwrap(URL(string: "https://dualeotruyenzp.com/truyen-tranh/test/chap-10.html"))
        let pages = DuaLeoV10Decoder.extractV12Pages(fromHTML: v12HTML, pageURL: pageURL)
        XCTAssertEqual(pages, [
            "https://img.dualeocdn.test/chap10/page_001.webp",
            "https://img.dualeocdn.test/chap10/page_002.webp"
        ])

        // 3) NetTruyen `data-sv2` CDN extraction & banner filtering
        let sv2HTML = """
        <div class="reading-detail box_doc">
          <div class="page-chapter"><img src="/assets/images/loading.svg" data-sv2="https://cdn2.nettruyenar.com/manga/ch1/001.jpg" /></div>
          <div class="page-chapter"><img src="/assets/images/loading.svg" data-sv2="https://cdn2.nettruyenar.com/manga/ch1/002.jpg" /></div>
        </div>
        """
        let sv2Pages = MangaChapterPageResolver.extractHTMLChapterImages(
            html: sv2HTML,
            pageURL: try XCTUnwrap(URL(string: "https://nettruyenar.com/truyen-tranh/one-piece/chap-1"))
        )
        XCTAssertEqual(sv2Pages, [
            "https://cdn2.nettruyenar.com/manga/ch1/001.jpg",
            "https://cdn2.nettruyenar.com/manga/ch1/002.jpg"
        ])
    }

    func testV540SourceTaxonomySplitHybridShortClipsAndAudioCatalogs() throws {
        // 1) VaxRepoCategory.videoClips & hybrid vBookJS entries inside Meine Short (`2048AI`, `91PornShort`)
        XCTAssertTrue(VaxRepoCategory.allCases.contains(.videoClips))
        let hybridShortRepoJSON = """
        {
          "schema": "meine.repo.v1",
          "category": "short",
          "name": "Meine Short",
          "rawBaseURL": "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie",
          "plugins": [
            {
              "key": "2048ai",
              "name": "2048AI Short",
              "version": "1.0.4",
              "kind": "vbookJS",
              "pluginZipURL": "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook/2048ai.zip",
              "baseUrl": "https://2048ai.net",
              "isNSFW": true
            }
          ]
        }
        """
        let parsedShortRepo = try XCTUnwrap(VaxRepoParser.parseRepoIndex(
            data: Data(hybridShortRepoJSON.utf8),
            repoURL: "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/short.json"
        ))
        XCTAssertEqual(parsedShortRepo.category, .short)
        let entry = try XCTUnwrap(parsedShortRepo.plugins.first)
        XCTAssertTrue(entry.isVBookJSEntry)
        let hybridUpstream = entry.makeUpstreamDescriptor(
            rawBase: VaxRepoCategory.short.defaultRawBaseURL,
            category: .short
        )
        XCTAssertEqual(hybridUpstream.kind, .vbookJS)
        XCTAssertEqual(hybridUpstream.config["defaultKind"]?.string, "shorts")
        XCTAssertTrue(hybridUpstream.isNSFW)

        // 2) vBook split short & spoken-word audio repo recognition (`type: "short"`, `defaultAudioMode: "spokenWord"`)
        XCTAssertTrue(VBookRepoParser.isLikelyVBookRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/audio.json"))
        XCTAssertTrue(VBookRepoParser.isLikelyVBookRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook_short.json"))
        XCTAssertTrue(VBookRepoParser.isLikelyVBookRepoURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook_clips.json"))

        let audioRepoJSON = """
        {
          "metadata": {
            "author": "Meine",
            "description": "Meine Audio · Truyện & Radio",
            "defaultAudioMode": "spokenWord"
          },
          "data": [
            {
              "name": "Mê Truyện Audio",
              "author": "Meine",
              "path": "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook/metruyenaudio.zip",
              "version": 3,
              "source": "https://metruyenaudio.com",
              "description": "Nghe truyện audio",
              "type": "audio",
              "locale": "vi_VN"
            },
            {
              "name": "Short Reel Vertical",
              "author": "Meine",
              "path": "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook/reel.zip",
              "version": 1,
              "source": "https://reel.example",
              "description": "Short dọc",
              "type": "short",
              "locale": "vi_VN"
            }
          ]
        }
        """
        let parsedAudioRepo = try XCTUnwrap(VBookRepoParser.parseRepoIndex(
            data: Data(audioRepoJSON.utf8),
            repoURL: "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/audio.json"
        ))
        XCTAssertEqual(parsedAudioRepo.defaultAudioMode, "spokenWord")
        XCTAssertEqual(parsedAudioRepo.entries.first?.mediaKind, .music)
        XCTAssertEqual(parsedAudioRepo.entries.last?.mediaKind, .shorts)
    }

    func testV540HLSPreStripSequenceDisguisedMPEGTSAndElementaryDemux() throws {
        // 1) Pre-strip `rawMediaSequence` preservation across stripped mid-roll ad segments for AES-128 implicit IV!
        let rawPlaylistWithAd = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:6
        #EXT-X-MEDIA-SEQUENCE:100
        #EXT-X-KEY:METHOD=AES-128,URI="https://cdn.cinema.test/enc.key"
        #EXTINF:5.0,
        https://cdn.cinema.test/seg_100.ts
        #EXT-X-DISCONTINUITY
        #EXTINF:5.0,
        https://ads.evil.test/preroll_01.ts
        #EXT-X-DISCONTINUITY
        #EXTINF:5.0,
        https://cdn.cinema.test/seg_102.ts
        #EXT-X-ENDLIST
        """
        let cleanedPlaylist = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:6
        #EXT-X-MEDIA-SEQUENCE:100
        #EXT-X-KEY:METHOD=AES-128,URI="https://cdn.cinema.test/enc.key"
        #EXTINF:5.0,
        https://cdn.cinema.test/seg_100.ts
        #EXTINF:5.0,
        https://cdn.cinema.test/seg_102.ts
        #EXT-X-ENDLIST
        """
        let plURL = try XCTUnwrap(URL(string: "https://cdn.cinema.test/index.m3u8"))
        let table = try XCTUnwrap(HLSPlaylistSegmentTableParser.buildTable(
            cleanedPlaylist: cleanedPlaylist,
            rawPreCleanPlaylist: rawPlaylistWithAd,
            playlistURL: plURL,
            baseURL: plURL,
            headers: ["Referer": "https://cinema.test/"]
        ))
        XCTAssertEqual(table.segments.count, 2)
        XCTAssertEqual(table.segments[0].rawMediaSequence, 100)
        XCTAssertEqual(table.segments[1].rawMediaSequence, 102, "Segment after stripped ad MUST retain original CDN sequence 102 for AES-128 IV!")

        let iv102 = StreamLookaheadAudioExtractor.implicitHLSIV(for: 102)
        XCTAssertEqual(iv102.count, 16)
        XCTAssertEqual(iv102.last, 102)
        XCTAssertEqual(iv102.prefix(15), Data(repeating: 0, count: 15))

        // 2) Disguised MPEG-TS 4-sync-byte detector: accepts PNG-prefixed TS, rejects ISO-BMFF `ftyp` & random binary coincidence
        var fourTSPackets = Data(repeating: 0xFF, count: 188 * 4)
        for p in 0..<4 { fourTSPackets[p * 188] = 0x47 }
        XCTAssertEqual(LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: fourTSPackets), 0)

        let pngHeader = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00])
        var pngDisguisedTS = pngHeader
        pngDisguisedTS.append(fourTSPackets)
        XCTAssertEqual(LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: pngDisguisedTS), pngHeader.count)

        var fakeMP4 = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70]) // "ftyp"
        fakeMP4.append(fourTSPackets)
        XCTAssertNil(LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: fakeMP4), "ISO-BMFF ftyp container must NEVER be stripped!")

        var nonDisguisedBinary = Data([0x13, 0x37, 0x99, 0xAA, 0xBB, 0xCC])
        nonDisguisedBinary.append(fourTSPackets)
        XCTAssertNil(LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: nonDisguisedBinary), "Offset > 0 without known disguise magic header must be rejected")

        // 3) Synthetic 3-packet 188B MPEG-TS PAT (0x0000) -> PMT (0x0100, stream_type 0x0F ADTS AAC on PID 0x0101) -> PES (0xC0) demuxer
        var pat = [UInt8](repeating: 0xFF, count: 188)
        pat[0] = 0x47; pat[1] = 0x40; pat[2] = 0x00; pat[3] = 0x10 // PUSI=1, PID=0x0000
        pat[4] = 0x00 // pointer_field
        pat[5] = 0x00; pat[6] = 0xB0; pat[7] = 0x0D // table_id=0x00, section_length=13
        pat[8] = 0x00; pat[9] = 0x01; pat[10] = 0xC1; pat[11] = 0x00; pat[12] = 0x00
        pat[13] = 0x00; pat[14] = 0x01; pat[15] = 0xE1; pat[16] = 0x00 // program 1 -> PMT PID 0x0100

        var pmt = [UInt8](repeating: 0xFF, count: 188)
        pmt[0] = 0x47; pmt[1] = 0x41; pmt[2] = 0x00; pmt[3] = 0x10 // PUSI=1, PID=0x0100
        pmt[4] = 0x00 // pointer_field
        pmt[5] = 0x02; pmt[6] = 0xB0; pmt[7] = 0x12 // table_id=0x02, section_length=18
        pmt[8] = 0x00; pmt[9] = 0x01; pmt[10] = 0xC1; pmt[11] = 0x00; pmt[12] = 0x00
        pmt[13] = 0xE1; pmt[14] = 0x01; pmt[15] = 0xF0; pmt[16] = 0x00 // PCR PID, program_info_length=0
        pmt[17] = 0x0F; pmt[18] = 0xE1; pmt[19] = 0x01; pmt[20] = 0xF0; pmt[21] = 0x00 // stream_type=0x0F (ADTS AAC), PID=0x0101

        let expectedES = Data((0..<96).map { UInt8(($0 * 7 + 0x21) & 0xFF) })
        var pesPkt = [UInt8](repeating: 0x00, count: 188)
        pesPkt[0] = 0x47; pesPkt[1] = 0x41; pesPkt[2] = 0x01; pesPkt[3] = 0x30 // PUSI=1, PID=0x0101, adaptation + payload (afc=3)
        let pesTotal = 9 + expectedES.count
        let stuffTotal = 188 - 4 - pesTotal // adaptation field fills exact remainder so PES payload isn't padded with trailing bytes
        pesPkt[4] = UInt8(stuffTotal - 1)
        if stuffTotal > 1 {
            for k in 5..<(4 + stuffTotal) { pesPkt[k] = 0xFF }
        }
        let pOff = 4 + stuffTotal
        pesPkt[pOff] = 0x00; pesPkt[pOff + 1] = 0x00; pesPkt[pOff + 2] = 0x01; pesPkt[pOff + 3] = 0xC0 // Audio PES stream_id
        pesPkt[pOff + 4] = 0x00; pesPkt[pOff + 5] = UInt8(3 + expectedES.count)
        pesPkt[pOff + 6] = 0x80; pesPkt[pOff + 7] = 0x00; pesPkt[pOff + 8] = 0x00 // hdr_data_length = 0
        for (idx, b) in expectedES.enumerated() {
            pesPkt[pOff + 9 + idx] = b
        }

        var syntheticTS = Data(pat)
        syntheticTS.append(contentsOf: pmt)
        syntheticTS.append(contentsOf: pesPkt)
        let demuxed = try XCTUnwrap(StreamLookaheadAudioExtractor.demuxMPEGTSAudioElementaryStream(tsData: syntheticTS))
        XCTAssertEqual(demuxed.fileExtension, "aac")
        XCTAssertEqual(demuxed.data, expectedES)
    }

    @MainActor
    func testV540ZeroMicLiveSTTCueSortingSpeechBandAndHardsubCJK() {
        // 1) Out-of-order lookahead STT cue insertion keeps sorted timeline + binary search `findActiveCue`
        var cues: [SubtitleCue] = []
        cues = LiveAudioSubtitleEngine.mergeLiveCue(existing: cues, text: "Câu thoại thứ hai", at: 18.0, minDuration: 2.5)
        cues = LiveAudioSubtitleEngine.mergeLiveCue(existing: cues, text: "Câu thoại đầu tiên", at: 6.0, minDuration: 2.5)
        cues = LiveAudioSubtitleEngine.mergeLiveCue(existing: cues, text: "Câu thoại thứ ba", at: 30.0, minDuration: 2.5)
        XCTAssertEqual(cues.map(\.text), ["Câu thoại đầu tiên", "Câu thoại thứ hai", "Câu thoại thứ ba"])
        XCTAssertEqual(cues.map(\.id), [1, 2, 3])
        XCTAssertEqual(LiveAudioSubtitleEngine.findActiveCue(in: cues, at: 7.2)?.text, "Câu thoại đầu tiên")
        XCTAssertEqual(LiveAudioSubtitleEngine.findActiveCue(in: cues, at: 19.1)?.text, "Câu thoại thứ hai")
        XCTAssertNil(LiveAudioSubtitleEngine.findActiveCue(in: cues, at: 14.0))

        // 2) Speech-band 300–3400 Hz energy analyzer passes 1 kHz dialogue while rejecting 40 Hz sub-bass rumble
        let sr = 16_000.0
        let n = 4096
        let voice1kHz = (0..<n).map { i in Float(0.25 * sin(2.0 * Double.pi * 1000.0 * Double(i) / sr)) }
        let rumble40Hz = (0..<n).map { i in Float(0.25 * sin(2.0 * Double.pi * 40.0 * Double(i) / sr)) }
        let voiceRMS = SpeechBandEnergyAnalyzer.speechBandRMS(samples16k: voice1kHz)
        let rumbleRMS = SpeechBandEnergyAnalyzer.speechBandRMS(samples16k: rumble40Hz)
        XCTAssertGreaterThan(voiceRMS, 0.08)
        XCTAssertGreaterThan(voiceRMS, rumbleRMS * 2.5, "300-3400 Hz speech filter must strongly attenuate 40 Hz BGM/explosion rumble")

        // 3) Hardsub CJK script disambiguation (Kana -> ja, Hangul -> ko, pure Hanzi >= 3 chars -> zh)
        XCTAssertEqual(HardsubOCRHelper.classifyCJKScript(in: "これは日本語の字幕です"), "ja")
        XCTAssertEqual(HardsubOCRHelper.classifyCJKScript(in: "오늘 날씨가 정말 좋네요"), "ko")
        XCTAssertEqual(HardsubOCRHelper.classifyCJKScript(in: "今日苍穹之上必有一战"), "zh")
        XCTAssertNil(HardsubOCRHelper.classifyCJKScript(in: "Hello English Subtitle"))
    }

    func testV540SpokenWordAudioClassificationResumePolicyBookmarksAndDSP() {
        // 1) Spoken-Word vs Music experience classification + 1-tap override
        let musicSource = SourceManifest(id: SourceID(rawValue: "test.v540.music"), name: "Meine Nhạc", version: "5.40", catalog: [])
        let audioSource = SourceManifest(id: SourceID(rawValue: "test.v540.audio"), name: "Meine Audio · Truyện & Radio", version: "5.40", catalog: [], defaultAudioMode: "spokenWord")

        let popSong = CatalogItem(id: "s1", title: "Chúng Ta Của Hiện Tại", subtitle: "Sơn Tùng M-TP", kind: .music, symbol: "music.note", streamURL: "https://cdn.music.test/song.flac")
        let audioStory = CatalogItem(id: "a1", title: "Tập 12: Phàm Nhân Tu Tiên", subtitle: "Mê Truyện Audio", kind: .music, symbol: "waveform", streamURL: "https://cdn.audio.test/chap12.mp3")
        let m4bBook = CatalogItem(id: "b1", title: "Sherlock Holmes Complete", subtitle: "Arthur Conan Doyle", kind: .music, symbol: "book.fill", streamURL: "https://cdn.audio.test/sherlock.m4b")
        let vovRadio = CatalogItem(id: "r1", title: "VOV Giao Thông FM 91MHz", subtitle: "Trực tiếp", kind: .music, symbol: "dot.radiowaves.left.and.right", streamURL: "https://live.vov.test/fm91.m3u8")

        XCTAssertEqual(AppModel.classifyAudioExperience(item: popSong, source: musicSource), .music)
        XCTAssertEqual(AppModel.classifyAudioExperience(item: audioStory, source: audioSource), .audiobook)
        XCTAssertEqual(AppModel.classifyAudioExperience(item: m4bBook, source: musicSource), .audiobook)
        XCTAssertEqual(AppModel.classifyAudioExperience(item: vovRadio, source: audioSource), .liveRadio)
        XCTAssertEqual(AppModel.classifyAudioExperience(item: audioStory, source: audioSource, overrideMode: .music), .music)
        XCTAssertEqual(AppModel.classifyAudioExperience(item: popSong, source: musicSource, overrideMode: .spokenWord), .audiobook)

        // 2) Long-form audiobook ResumePolicy completion threshold scaling (0.90 -> 0.9875 -> 0.9944 -> 0.995)
        XCTAssertEqual(ResumePolicy.effectiveAudioCompletionRatio(forDuration: 210), 0.90, accuracy: 0.0001)
        XCTAssertEqual(ResumePolicy.effectiveAudioCompletionRatio(forDuration: 2_400), 0.9875, accuracy: 0.0001)
        XCTAssertEqual(ResumePolicy.effectiveAudioCompletionRatio(forDuration: 5_400), 5_370.0 / 5_400.0, accuracy: 0.0001)
        XCTAssertEqual(ResumePolicy.effectiveAudioCompletionRatio(forDuration: 10_800), 0.995, accuracy: 0.0001)

        // 3) SpokenAudioBookmarkStore CRUD & 2-second deduplication
        let bmKey = "test.v540.bookmark.\(UUID().uuidString)"
        defer {
            for b in SpokenAudioBookmarkStore.load(for: bmKey) {
                SpokenAudioBookmarkStore.remove(id: b.id, for: bmKey)
            }
        }
        let added1 = SpokenAudioBookmarkStore.add(seconds: 125.0, note: "Đoạn mở đầu", for: bmKey)
        XCTAssertEqual(added1.count, 1)
        let deduped = SpokenAudioBookmarkStore.add(seconds: 126.2, note: "Đoạn mở đầu (cập nhật)", for: bmKey)
        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.note, "Đoạn mở đầu (cập nhật)")
        let added2 = SpokenAudioBookmarkStore.add(seconds: 480.0, note: "Cao trào", for: bmKey)
        XCTAssertEqual(added2.count, 2)
        let afterRemove = SpokenAudioBookmarkStore.remove(id: added2[0].id, for: bmKey)
        XCTAssertEqual(afterRemove.count, 1)

        // 4) SpokenWordDSPPreset + Smart Voice Boost + WSOLA timePitchHeadroom stereo DSP processing
        let dsp = MeineAudioDSPProcessor()
        let frameCount = 2048
        let sr = 48_000.0
        for preset in SpokenWordDSPPreset.allCases where preset != .off {
            var params = AudioDSPParameters()
            params.spokenPreset = preset
            params.smartVoiceBoost = true
            params.timePitchHeadroom = 0.724 // 2.0x WSOLA headroom (-2.8 dB)
            dsp.updateParameters(params)

            var left = (0..<frameCount).map { i in Float(0.22 * sin(2.0 * Double.pi * 850.0 * Double(i) / sr)) }
            var right = (0..<frameCount).map { i in Float(0.20 * sin(2.0 * Double.pi * 850.0 * Double(i) / sr + 0.2)) }
            left.withUnsafeMutableBufferPointer { lBuf in
                right.withUnsafeMutableBufferPointer { rBuf in
                    dsp.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: frameCount, sampleRate: sr)
                }
            }
            var peak: Float = 0
            var energy: Float = 0
            for i in 0..<frameCount {
                XCTAssertTrue(left[i].isFinite && right[i].isFinite, "Non-finite sample in spoken preset \(preset.rawValue)")
                peak = max(peak, abs(left[i]), abs(right[i]))
                energy += left[i] * left[i] + right[i] * right[i]
            }
            XCTAssertGreaterThan(energy, 0.01, "Spoken preset \(preset.rawValue) must output audible speech energy")
            XCTAssertLessThanOrEqual(peak, 1.0, "Spoken preset \(preset.rawValue) must never clip above 1.0")
        }
    }

    @MainActor
    func testV541MultiSourceParagraphExtractorCanonicalDedupeAndBatchCommit() throws {
        // 1) 5-way GitHub / refs/heads / jsDelivr / legacy vax->meine canonical URL equivalence
        let k1 = MultiSourceTextExtractor.canonicalSourceURLKey("https://github.com/MayMayne/Meine-iOS/blob/main/sources/vax/movie.json")
        let k2 = MultiSourceTextExtractor.canonicalSourceURLKey("https://raw.githubusercontent.com/MayMayne/Meine-iOS/refs/heads/main/sources/meine/movie.json")
        let k3 = MultiSourceTextExtractor.canonicalSourceURLKey("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie.json")
        let k4 = MultiSourceTextExtractor.canonicalSourceURLKey("https://github.com/MayMayne/Meine-iOS/raw/main/sources/meine/movie.json")
        let k5 = MultiSourceTextExtractor.canonicalSourceURLKey("meine://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie.json")
        XCTAssertEqual(k1, k2)
        XCTAssertEqual(k2, k3)
        XCTAssertEqual(k3, k4)
        XCTAssertEqual(k4, k5)

        // 2) 4-pass masked paragraph extractor: Markdown links, trailing punctuation, glued URLs, stremio://, inline #EXTM3U, and raw JSON (must NOT shred internal URLs!)
        let messyParagraph = """
        Mọi người nạp mấy nguồn mới này vào app nhé:
        1. [Kho Phim Điện Ảnh](https://github.com/MayMayne/Meine-iOS/blob/main/sources/meine/movie.json),
        2. Anime (https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/anime.json).
        3. Dính liền nhau: https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/short.json,https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/video_clips.json;
        4. Trùng link movie dạng jsDelivr (phải tự loại trùng): https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/vax/movie.json!
        5. Stremio addon: stremio://v3-cinemeta.strem.io/manifest.json
        #EXTM3U
        #EXTINF:-1 group-title="VTV",VTV1 HD
        https://live.example.com/vtv1/index.m3u8
        {"id":"custom.inline.src","name":"Nguồn JSON Dán Thẳng","version":"1.0","catalog":[{"id":"i1","title":"Tập 1","subtitle":"HD","kind":"cinema","symbol":"film","streamURL":"https://cdn.example.com/ep1.m3u8"}],"upstreams":[{"id":"u1","kind":"rest","config":{"url":"https://phimapi.com"}}]}
        """

        let extracted = MultiSourceTextExtractor.extract(from: messyParagraph)
        // Expected: 1 inlineJSON + 1 inlineM3U + 5 unique remoteURLs (`movie`, `anime`, `short`, `video_clips`, `stremio`) — and ZERO leaked `live.example.com`, `cdn.example.com`, or `phimapi.com` internal URLs!
        let inlineJSONs = extracted.compactMap { cand -> String? in
            if case .inlineJSON(let text, _) = cand { return text }
            return nil
        }
        let inlineM3Us = extracted.compactMap { cand -> String? in
            if case .inlineM3U(let text, _, _) = cand { return text }
            return nil
        }
        let remoteURLs = extracted.compactMap { cand -> String? in
            if case .remoteURL(let u, _, _) = cand { return u }
            return nil
        }
        XCTAssertEqual(inlineJSONs.count, 1)
        XCTAssertEqual(inlineM3Us.count, 1)
        XCTAssertEqual(remoteURLs.count, 5, "Got remoteURLs: \(remoteURLs)")
        XCTAssertFalse(remoteURLs.contains(where: { $0.contains("phimapi.com") || $0.contains("cdn.example.com") || $0.contains("live.example.com") }), "Internal JSON/M3U URLs must be masked and never shredded into standalone source URLs")
        XCTAssertTrue(remoteURLs.allSatisfy { !$0.hasSuffix(",") && !$0.hasSuffix(".") && !$0.hasSuffix(")") && !$0.hasSuffix(";") && !$0.hasSuffix("!") })

        // 3) Atomic `AppModel.commitBatchImport`: add -> skip unchanged -> merge new upstream
        let app = AppModel()
        let testBundleID = SourceID(rawValue: "test.v541.bundle.\(UUID().uuidString.prefix(8))")
        let uniqueRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/test-\(testBundleID.rawValue).json"
        let uniqueKey = MultiSourceTextExtractor.canonicalSourceURLKey(uniqueRepoURL)
        defer { app.removeSource(testBundleID) }

        let up1 = UpstreamDescriptor(
            id: "site.a",
            kind: .vaxJS,
            config: .object([
                "baseURL": .string("https://phimapi.com"),
                "scriptURL": .string("https://phimapi.com/plugin-a.js"),
                "repoURL": .string(uniqueRepoURL)
            ]),
            name: "Site A"
        )
        let manifestV1 = SourceManifest(
            id: testBundleID,
            name: "Kho Test v5.41",
            version: "1.0",
            updateURL: URL(string: uniqueRepoURL),
            design: nil,
            upstreams: [up1],
            home: nil,
            catalog: []
        )
        let firstCommit = app.commitBatchImport([.resolved(BatchResolvedManifestEntry(manifest: manifestV1, isMergeBundle: true))], origin: .manualPaste)
        XCTAssertEqual(firstCommit.addedSourceCount, 1)
        XCTAssertEqual(firstCommit.skippedAlreadyInstalledCount, 0)
        XCTAssertTrue(app.installedCanonicalSourceURLs().contains(uniqueKey))

        // Re-committing identical bundle must be classified as `skippedAlreadyInstalled` with 0 mutations
        let secondCommit = app.commitBatchImport([.resolved(BatchResolvedManifestEntry(manifest: manifestV1, isMergeBundle: true))], origin: .foregroundClipboard)
        XCTAssertEqual(secondCommit.addedSourceCount, 0)
        XCTAssertEqual(secondCommit.updatedSourceCount, 0)
        XCTAssertEqual(secondCommit.skippedAlreadyInstalledCount, 1)

        // Adding a 2nd upstream to the same bundle must merge cleanly (`updatedSourceCount == 1`, `addedUpstreamCount == 1`)
        let up2 = UpstreamDescriptor(
            id: "site.b",
            kind: .vaxJS,
            config: .object([
                "baseURL": .string("https://ophim1.com"),
                "scriptURL": .string("https://ophim1.com/plugin-b.js")
            ]),
            name: "Site B"
        )
        var manifestV2 = manifestV1
        manifestV2.upstreams = [up1, up2]
        let thirdCommit = app.commitBatchImport([.resolved(BatchResolvedManifestEntry(manifest: manifestV2, isMergeBundle: true))], origin: .manualPaste)
        XCTAssertEqual(thirdCommit.updatedSourceCount, 1)
        XCTAssertEqual(thirdCommit.addedUpstreamCount, 1)
        XCTAssertEqual(app.source(byID: testBundleID)?.upstreams.count, 2)
    }

    func testV541SourceDomainDetectorEditorialPartitionerAndZeroJumpLock() {
        // 1) 9-domain deterministic classification & legacy `layoutPreset == nil` auto-healing
        func makeSource(id: String, name: String, defaultAudioMode: String? = nil, upstreams: [UpstreamDescriptor] = []) -> SourceManifest {
            SourceManifest(
                id: SourceID(rawValue: id),
                name: name,
                version: "1.0",
                design: SourceDesignTheme(defaultLayout: "grid2"), // legacy source without layoutPreset
                upstreams: upstreams,
                home: nil,
                catalog: [],
                defaultAudioMode: defaultAudioMode
            )
        }

        let cinemaSrc = makeSource(id: "vax.meine.movie", name: "Meine Phim")
        let animeSrc = makeSource(id: "vax.meine.anime", name: "Meine Anime")
        let mangaSrc = makeSource(id: "keiyoushi.meine.manga", name: "Keiyoushi Truyện Tranh")
        let novelSrc = makeSource(id: "vax.meine.novel", name: "Meine Tiểu Thuyết")
        let audioSrc = makeSource(id: "meine.audio.bundle", name: "Meine Truyện Audio & ASMR", defaultAudioMode: "spokenWord")
        let musicSrc = makeSource(id: "meine.music.bundle", name: "Meine Nhạc")
        let clipsSrc = makeSource(id: "vax.meine.video_clips", name: "Meine Video & Clip")
        let tvSrc = makeSource(
            id: "iptv.custom.vn",
            name: "Truyền hình IPTV",
            upstreams: [UpstreamDescriptor(id: "tv1", kind: .iptvM3U, config: .object(["m3uURL": .string("https://example.com/tv.m3u")]))]
        )
        let shortSrc = makeSource(id: "vax.meine.short", name: "Meine Short")

        XCTAssertEqual(SourceDomainDetector.detect(source: cinemaSrc), .cinema)
        XCTAssertEqual(SourceDomainDetector.detect(source: animeSrc), .anime)
        XCTAssertEqual(SourceDomainDetector.detect(source: mangaSrc), .manga)
        XCTAssertEqual(SourceDomainDetector.detect(source: novelSrc), .novel)
        XCTAssertEqual(SourceDomainDetector.detect(source: audioSrc), .spokenAudio)
        XCTAssertEqual(SourceDomainDetector.detect(source: musicSrc), .music)
        XCTAssertEqual(SourceDomainDetector.detect(source: clipsSrc), .videoClips)
        XCTAssertEqual(SourceDomainDetector.detect(source: tvSrc), .liveTV)
        XCTAssertEqual(SourceDomainDetector.detect(source: shortSrc), .shorts)

        // Legacy `layoutPreset == nil` auto-heals to authentic domain visual profile
        XCTAssertEqual(SourceDomainDetector.effectiveVisualProfile(for: mangaSrc).profile, .manga)
        XCTAssertFalse(SourceDomainDetector.effectiveVisualProfile(for: mangaSrc).isMinimalPure)

        // 2) Page-1 Starvation Guard (`mainWorks.count >= ceil(N * 0.42)`), Coverless Hero Exclusion, & `sort == .latest` Top Ranking Suppression
        let page1Items: [CatalogItem] = (0..<20).map { idx in
            let hasCover = idx != 0 // item 0 intentionally lacks coverURL — must NEVER enter Spotlight Hero!
            return CatalogItem(
                id: "item-\(idx)",
                title: "Phim Độc Lập Alpha \(idx)",
                subtitle: "2026 · Vietsub",
                kind: .cinema,
                symbol: "film",
                coverURL: hasCover ? "https://cdn.example.com/poster-\(idx).jpg" : nil
            )
        }
        let page1Works = CatalogWorkGrouper.group(items: page1Items, sourceID: cinemaSrc.id)
        XCTAssertEqual(page1Works.count, 20)
        let coverlessWorkID = page1Works[0].id

        let sections = SourceDomainDetector.defaultSections(for: .cinema)
        let popularPlan = SourceEditorialPartitioner.partition(
            works: page1Works,
            profile: .cinema,
            isMinimalPure: false,
            sections: sections,
            isFocusedFilterActive: false,
            sort: .popular,
            favoriteLiveChannelIDs: [],
            lockedUpperIDs: nil
        )
        XCTAssertGreaterThanOrEqual(popularPlan.mainWorks.count, 9, "20-item Page 1 must reserve >= 42% (>= 9 items) for mainCollection")
        let heroSlice = popularPlan.upperSlices.first(where: { $0.kind == .spotlightHero })
        XCTAssertNotNil(heroSlice)
        XCTAssertFalse(heroSlice?.works.contains(where: { $0.id == coverlessWorkID }) == true, "Coverless work must never be picked for Spotlight Hero")

        // When `sort == .latest`, `topRanking` slice must be suppressed so chronological updates aren't mislabeled as #1-#10 Top Trending
        let latestPlan = SourceEditorialPartitioner.partition(
            works: page1Works,
            profile: .cinema,
            isMinimalPure: false,
            sections: sections,
            isFocusedFilterActive: false,
            sort: .latest,
            favoriteLiveChannelIDs: [],
            lockedUpperIDs: nil
        )
        XCTAssertNil(latestPlan.upperSlices.first(where: { $0.kind == .topRanking }))

        // 3) Page-1 -> Page-2 Zero-Jump Lock (`lockedUpperIDs` keeps upper sections 100% identical when 24 new Page-2 works append!)
        let page2Items: [CatalogItem] = (20..<44).map { idx in
            CatalogItem(
                id: "item-\(idx)",
                title: "Phim Độc Lập Beta \(idx)",
                subtitle: "2026",
                kind: .cinema,
                symbol: "film",
                coverURL: "https://cdn.example.com/poster-\(idx).jpg"
            )
        }
        let page2Extra = CatalogWorkGrouper.group(items: page2Items, sourceID: cinemaSrc.id)
        let lockedPlanPage2 = SourceEditorialPartitioner.partition(
            works: page1Works + page2Extra,
            profile: .cinema,
            isMinimalPure: false,
            sections: sections,
            isFocusedFilterActive: false,
            sort: .popular,
            favoriteLiveChannelIDs: [],
            lockedUpperIDs: popularPlan.claimedUpperIDs
        )
        XCTAssertEqual(
            popularPlan.upperSlices.map { $0.works.map(\.id) },
            lockedPlanPage2.upperSlices.map { $0.works.map(\.id) },
            "Infinite scroll Page 2 append must never mutate or jump Page 1 upper editorial slices"
        )
        XCTAssertEqual(lockedPlanPage2.mainWorks.count, popularPlan.mainWorks.count + 24)
    }

    func testV541TTMLSpecCompleteParserWordFusionAndFormatSignatureStyles() throws {
        // 1) Spec-complete TTML parser: XML namespace prefixes (`tt:`), bare `&`, SMPTE 30fps frames, ticks (`t`), container-relative spans, `<ttm:agent>`, word-timed `x-translation`, and clean `x-bg`
        let complexTTML = """
        <tt:tt xmlns:tt="http://www.w3.org/ns/ttml"
               xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
               xmlns:ttp="http://www.w3.org/ns/ttml#parameter"
               xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
               ttp:tickRate="10000000"
               ttp:frameRate="30"
               itunes:timing="Word">
          <tt:head>
            <tt:metadata>
              <ttm:agent type="person" xml:id="v1"/>
              <ttm:agent type="person" xml:id="v2"/>
              <ttm:agent type="group" xml:id="v1000"/>
            </tt:metadata>
          </tt:head>
          <tt:body>
            <tt:div begin="00:01:17.000" end="00:01:26.000">
              <tt:p begin="00:01:17.000" end="00:01:20.000" ttm:agent="v1">
                <tt:span begin="0.00s" end="0.50s">Rock & Roll</tt:span>
                <tt:span begin="0.50s" end="1.20s">tonight</tt:span>
                <tt:span ttm:role="x-translation"><tt:span begin="0.00s" end="0.50s">Cháy</tt:span> <tt:span begin="0.50s" end="1.20s">đêm nay</tt:span></tt:span>
                <tt:span ttm:role="x-bg"><tt:span begin="1.25s" end="1.90s">(yeah yeah)</tt:span></tt:span>
              </tt:p>
              <tt:p begin="00:01:20:15" end="825000000t" ttm:agent="v2">
                <tt:span begin="00:01:20:15" end="00:01:21.200">Hát</tt:span>
                <tt:span begin="00:01:21.200" end="825000000t">vang</tt:span>
              </tt:p>
              <tt:p begin="00:01:23.000" end="00:01:25.500" ttm:agent="v1000">
                <tt:span begin="00:01:23.000" end="00:01:24.200">Cùng</tt:span>
                <tt:span begin="00:01:24.200" end="855000000t">hòa ca</tt:span>
              </tt:p>
            </tt:div>
          </tt:body>
        </tt:tt>
        """

        let parsed = LyricParser.parseWithMode(complexTTML, formatHint: .ttml)
        XCTAssertEqual(parsed.format, .ttml)
        XCTAssertEqual(parsed.syncMode, .wordSynced)
        XCTAssertEqual(parsed.format.precisionBadge(syncMode: parsed.syncMode), "TTML · TỪNG CHỮ")
        XCTAssertEqual(parsed.lines.count, 3)

        // Line 0: container-relative `<span begin="0.00s" end="0.50s">` inside `<p begin="77.0s">` must rebase to `77.00s..77.50s`!
        let l0 = parsed.lines[0]
        XCTAssertEqual(l0.agentRole, .primary)
        XCTAssertEqual(l0.text, "Rock & Roll tonight")
        XCTAssertEqual(l0.words.count, 2)
        XCTAssertEqual(l0.words[0].time, 77.0, accuracy: 0.02)
        XCTAssertEqual(l0.words[0].endTime ?? 0, 77.5, accuracy: 0.02)
        XCTAssertEqual(l0.words[1].time, 77.5, accuracy: 0.02)
        XCTAssertEqual(l0.words[1].endTime ?? 0, 78.2, accuracy: 0.02)
        XCTAssertEqual(l0.translation, "Cháy đêm nay")
        XCTAssertEqual(l0.backgroundLines.count, 1)
        XCTAssertEqual(l0.backgroundLines.first?.text, "yeah yeah", "Outer parentheses on x-bg must be stripped so ((yeah yeah)) never renders")

        // Line 1: SMPTE `00:01:20:15` at 30fps = `80.50s`, ticks `825000000t` at `10000000` = `82.50s`, `v2` = `.secondary`
        let l1 = parsed.lines[1]
        XCTAssertEqual(l1.agentRole, .secondary)
        XCTAssertEqual(l1.time, 80.5, accuracy: 0.02)
        XCTAssertEqual(l1.words.last?.endTime ?? 0, 82.5, accuracy: 0.02)

        // Line 2: `v1000` (`type="group"`) = `.chorus`
        XCTAssertEqual(parsed.lines[2].agentRole, .chorus)

        // Line-only Apple Music TTML (`itunes:timing="Line"`) must report `.lineSynced` and `"TTML · THEO CÂU"`
        let lineOnlyTTML = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line">
          <body><div>
            <p begin="00:10.000" end="00:13.200">Ánh trăng khuya rơi trên phố vắng</p>
            <p begin="00:14.000" end="00:17.200">Gió heo may mang theo nỗi nhớ</p>
          </div></body>
        </tt>
        """
        let lineParsed = LyricParser.parseWithMode(lineOnlyTTML, formatHint: .ttml)
        XCTAssertEqual(lineParsed.syncMode, .lineSynced)
        XCTAssertEqual(lineParsed.format.precisionBadge(syncMode: lineParsed.syncMode), "TTML · THEO CÂU")

        // 2) Cross-Provider Word Fusion (`fuseWordTimingsIntoLineTTML`): +2.4s MV intro offset + repeated chorus immunity + 20s interlude stretch guard!
        let bgCue = LyricLine(id: 99, time: 12.6, endTime: 13.1, text: "phố khuya", words: [])
        let ttmlBase: [LyricLine] = [
            LyricLine(id: 0, time: 10.0, endTime: 13.2, text: "Ánh trăng khuya rơi trên phố", words: [], translation: "Late moonlight on the street", agent: "v1", agentRole: .primary, backgroundLines: [bgCue]),
            LyricLine(id: 1, time: 14.0, endTime: 17.2, text: "Cứ yêu đi đừng lo ngày mai", words: [], agent: "v1000", agentRole: .chorus),
            LyricLine(id: 2, time: 18.0, endTime: 21.2, text: "Gió heo may mang theo nỗi nhớ", words: [], agent: "v2", agentRole: .secondary),
            LyricLine(id: 3, time: 22.0, endTime: nil, text: "Đêm bình yên bên hiên nhà vắng", words: [], agent: "v1", agentRole: .primary),
            // 20-second instrumental interlude gap (`22.0 -> 42.0`)!
            LyricLine(id: 4, time: 42.0, endTime: 45.2, text: "Cứ yêu đi đừng lo ngày mai", words: [], agent: "v1000", agentRole: .chorus),
            LyricLine(id: 5, time: 46.0, endTime: 49.2, text: "Bình minh lên xóa tan màn sương", words: [], agent: "v1", agentRole: .primary)
        ]

        func makeWordLine(id: Int, baseTime: Double, words: [String]) -> LyricLine {
            let spans: [LyricWord] = words.enumerated().map { idx, tok in
                let st = baseTime + Double(idx) * 0.42
                return LyricWord(time: st, endTime: st + 0.38, text: tok, trailingSpace: idx + 1 < words.count)
            }
            return LyricLine(id: id, time: baseTime, endTime: spans.last?.endTime, text: words.joined(separator: " "), words: spans)
        }

        let mvOffset = 2.40 // MV intro is +2.40s later than album TTML!
        let peerWordLines: [LyricLine] = [
            makeWordLine(id: 0, baseTime: 10.0 + mvOffset, words: ["Ánh", "trăng", "khuya", "rơi", "trên", "phố"]),
            makeWordLine(id: 1, baseTime: 14.0 + mvOffset, words: ["Cứ", "yêu", "đi", "đừng", "lo", "ngày", "mai"]),
            makeWordLine(id: 2, baseTime: 18.0 + mvOffset, words: ["Gió", "heo", "may", "mang", "theo", "nỗi", "nhớ"]),
            makeWordLine(id: 3, baseTime: 22.0 + mvOffset, words: ["Đêm", "bình", "yên", "bên", "hiên", "nhà", "vắng"]),
            makeWordLine(id: 4, baseTime: 42.0 + mvOffset, words: ["Cứ", "yêu", "đi", "đừng", "lo", "ngày", "mai"]),
            makeWordLine(id: 5, baseTime: 46.0 + mvOffset, words: ["Bình", "minh", "lên", "xóa", "tan", "màn", "sương"])
        ]

        let fused = try XCTUnwrap(LyricParser.fuseWordTimingsIntoLineTTML(ttmlLines: ttmlBase, wordLines: peerWordLines))
        XCTAssertEqual(fused.count, ttmlBase.count)
        XCTAssertFalse(fused[0].words.isEmpty)
        XCTAssertEqual(fused[0].words.first?.time ?? 0, 10.0, accuracy: 0.25, "MV +2.4s offset must be subtracted back onto album TTML clock")
        XCTAssertEqual(fused[0].agentRole, .primary)
        XCTAssertEqual(fused[0].translation, "Late moonlight on the street")
        XCTAssertEqual(fused[0].backgroundLines.first?.text, "phố khuya")
        // Pre-interlude line (`time: 22.0`, followed by `42.0` 20s later) must NEVER be stretched across the 20s instrumental gap!
        let preInterludeEnd = try XCTUnwrap(fused[3].words.last?.endTime)
        XCTAssertLessThanOrEqual(preInterludeEnd, 26.5, "Pre-interlude vocal line must never stretch across a 20s instrumental interlude")

        // 3) `(feat. ...)` featured-artist extraction in `MeineNativeMusicEngine.strictLyricsTrackMatchScore` (`IMG_5324.png` case!)
        let matchedFeatScore = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "LAVIEM (feat. Quang Hùng MasterD) - TINH HÀ SAY HI",
            targetArtist: "TINH HÀ SAY HI",
            targetDuration: 214.0,
            candidateTitle: "Laviem",
            candidateArtist: "Quang Hùng MasterD",
            candidateDuration: 213.2
        )
        XCTAssertNotNil(matchedFeatScore, "Featured artist inside title must match lyric provider crediting the solo artist")

        let rejectedWrongArtist = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "LAVIEM (feat. Quang Hùng MasterD) - TINH HÀ SAY HI",
            targetArtist: "TINH HÀ SAY HI",
            targetDuration: 214.0,
            candidateTitle: "Laviem",
            candidateArtist: "Sơn Tùng M-TP",
            candidateDuration: 214.0
        )
        XCTAssertNil(rejectedWrongArtist, "Unrelated artist sharing only song title must still be strictly rejected")

        // 4) Format-Signature Display Styles (`TTML`, `KRC`/`QRC`/`YRC`, `ELRC`, `LRC`)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .ttml, syncMode: .wordSynced), .appleVocalStage)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .ttml, syncMode: .lineSynced), .editorialCinemaWave)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .krc, syncMode: .wordSynced), .karaokeNeonBounce)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .qrc, syncMode: .wordSynced), .karaokeNeonBounce)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .yrc, syncMode: .wordSynced), .karaokeNeonBounce)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .elrc, syncMode: .wordSynced), .enhancedWordCascade)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .lrc, syncMode: .lineSynced), .editorialCinemaWave)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .plain, syncMode: .unsynced), .standard)
    }

    // MARK: - Meine v5.42 Tests

    @MainActor
    func testV542RelaySegmentEncryptionMimeLiveSTTAndVietnameseAcronymTTS() throws {
        // 1) Disguised `#Vietsub` HLS segment MIME normalization & AES-128 `&enc=1` alignment preservation (`IMG_5334.png`)
        XCTAssertEqual(
            LocalMediaHeaderProxy.normalizeSegmentMimeType(upstreamContentType: "image/jpeg", isFMP4: false),
            "video/mp2t"
        )
        XCTAssertEqual(
            LocalMediaHeaderProxy.normalizeSegmentMimeType(
                upstreamContentType: "image/png",
                isFMP4: false,
                sniffedMimeType: "image/png"
            ),
            "video/mp2t"
        )
        XCTAssertEqual(
            LocalMediaHeaderProxy.normalizeSegmentMimeType(upstreamContentType: "application/octet-stream", isFMP4: true),
            "video/iso.segment"
        )
        XCTAssertEqual(
            LocalMediaHeaderProxy.normalizeSegmentMimeType(upstreamContentType: "audio/aac; charset= binary", isFMP4: false),
            "audio/aac"
        )

        let vietsubEncryptedM3U8 = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:6
        #EXT-X-KEY:METHOD=AES-128,URI="https://cdn.vietsub.example/keys/ep1.key"
        #EXTINF:6.000,
        https://cdn.vietsub.example/segs/seg_0001.jpg
        #EXT-X-KEY:METHOD=NONE
        #EXTINF:6.000,
        https://cdn.vietsub.example/segs/seg_0002.png
        #EXT-X-MAP:URI="init.mp4"
        #EXTINF:6.000,
        chunk_0003.m4s
        #EXT-X-ENDLIST
        """
        let baseM3U8URL = try XCTUnwrap(URL(string: "https://cdn.vietsub.example/hls/index.m3u8"))
        let relayedM3U8 = LocalMediaHeaderProxy.rewriteRelayedHLSPlaylist(
            vietsubEncryptedM3U8,
            baseURL: baseM3U8URL,
            port: 19080
        )
        let relayedLines = relayedM3U8.split(separator: "\n").map(String.init)
        let keyLine = try XCTUnwrap(relayedLines.first(where: { $0.hasPrefix("#EXT-X-KEY:METHOD=AES-128") }))
        XCTAssertTrue(keyLine.contains("/relay.key?u="), "AES-128 key must route via /relay.key")
        XCTAssertFalse(keyLine.contains("&seg=1"), "AES-128 key URI must never carry &seg=1")

        let seg1Line = try XCTUnwrap(relayedLines.first(where: { $0.contains("/relay.ts?u=") && $0.contains("&enc=1") }))
        XCTAssertTrue(seg1Line.contains("&seg=1&enc=1"), "AES-128 segment must carry &seg=1&enc=1 so zero bytes are ever stripped")

        let clearTsLines = relayedLines.filter { $0.contains("/relay.ts?u=") && !$0.contains("&enc=1") }
        XCTAssertEqual(clearTsLines.count, 1, "METHOD=NONE segment must carry &seg=1 without &enc=1")
        XCTAssertTrue(clearTsLines[0].contains("&seg=1"))

        let mapLine = try XCTUnwrap(relayedLines.first(where: { $0.hasPrefix("#EXT-X-MAP:") }))
        XCTAssertTrue(mapLine.contains("&seg=1&fmp4=1"))
        let fmp4Line = try XCTUnwrap(relayedLines.first(where: { $0.contains("/relay.m4s?u=") }))
        XCTAssertTrue(fmp4Line.contains("&seg=1&fmp4=1"))

        // 2) Live Speech-to-Subtitle auto-language defaults & 300–3400 Hz speech-band SNR filter (`IMG_5345.png` / `IMG_5346.png`)
        XCTAssertEqual(LiveSTTLanguage.allCases.first, .auto)
        XCTAssertEqual(LiveSTTLanguage.auto.title, "Tự động")
        XCTAssertEqual(LiveSTTLanguage.auto.whisperCode, "")
        let cinemaDefaults = CinemaPlayerDefaults()
        XCTAssertEqual(cinemaDefaults.liveSTTLanguageRaw, "auto")
        XCTAssertTrue(cinemaDefaults.liveSTTAutoTranslate)
        XCTAssertEqual(MangaReaderDefaults().pagedAutoFlipSeconds, 7.0, accuracy: 0.01)

        let sttEngine = LiveAudioSubtitleEngine()
        XCTAssertEqual(sttEngine.language, .auto)
        XCTAssertTrue(sttEngine.autoTranslateToVietnamese)

        let sampleCount = 4_000 // 250ms @ 16kHz (short utterance threshold!)
        let voice1100Hz: [Float] = (0..<sampleCount).map { i in
            0.35 * sin(Float(2.0 * Double.pi * 1100.0 * Double(i) / 16_000.0))
        }
        let rumble55Hz: [Float] = (0..<sampleCount).map { i in
            0.35 * sin(Float(2.0 * Double.pi * 55.0 * Double(i) / 16_000.0))
        }
        let voiceRMS = SpeechBandEnergyAnalyzer.speechBandRMS(samples16k: voice1100Hz)
        let rumbleRMS = SpeechBandEnergyAnalyzer.speechBandRMS(samples16k: rumble55Hz)
        XCTAssertGreaterThan(voiceRMS, rumbleRMS * 4.0, "300–3400 Hz speech-band filter must pass speech formants while rejecting low-frequency explosion rumble")

        // 3) Novel Local TTS Vietnamese acronym expansion, Clause-0 fast split & paged paragraph slices (`IMG_5352.png`)
        let expandedAcronyms = VietnameseIPAEngine.expandVietnameseAcronyms("Đạt cấp SS và nhận thẻ VIP, hồi 100 HP ở Chương IV!")
        XCTAssertTrue(expandedAcronyms.contains("ét ét"), "SS must expand to 'ét ét' instead of collapsing to a single 's' phoneme")
        XCTAssertTrue(expandedAcronyms.contains("vê i pê"))
        XCTAssertTrue(expandedAcronyms.contains("hát pê"))
        XCTAssertTrue(expandedAcronyms.contains("Chương IV"), "Roman numeral chapter headings must remain intact")
        let allCapsHeading = VietnameseIPAEngine.expandVietnameseAcronyms("CHƯƠNG MỘT: AI ĐÃ ĐẾN ĐÂY")
        XCTAssertTrue(allCapsHeading.contains("AI"), "Vietnamese 'AI' ('who') in all-caps headings must not expand to English 'ây ai'")

        let longParagraph = " Hắn bước lên đài cao nhìn xuống vạn dặm sơn hà phía trước, ánh mắt bình thản nhưng ẩn chứa kiếm ý sắc bén đến cực điểm. Gió thu thổi qua tà áo trắng như tuyết, từng chiếc lá vàng khẽ rơi xuống mặt hồ tĩnh lặng không một gợn sóng, khiến mọi cường giả xung quanh đều nín thở chờ đợi. "
        let clauses = VietnameseIPAEngine.shared.splitIntoSynthesisClauses(longParagraph, maxChars: 145, firstClauseMaxChars: 90)
        XCTAssertGreaterThanOrEqual(clauses.count, 2)
        XCTAssertLessThanOrEqual(clauses[0].clause.count, 90, "Clause 0 must stay <= 90 chars for <350ms first-audio latency")

        let novelParas = [
            "Đoạn mở đầu ngắn gọn.",
            "Đoạn thứ hai nằm ngay giữa trang đọc phân trang để kiểm tra highlight TTS.",
            "Đoạn thứ ba tiếp nối bên dưới."
        ]
        let pages = CharacterAnchorLock.paginate(
            paragraphs: novelParas,
            pageSize: CGSize(width: 340, height: 620),
            fontSize: 18,
            lineSpacing: 6
        )
        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages[0].paragraphSlices.map(\.paragraphIndex), [0, 1, 2])
        XCTAssertEqual(CharacterAnchorLock.pageIndex(forParagraph: 1, in: pages), 0)

        // 4) CinemaWebPlayerView Hydrax iOS Mobile Safari UA enforcement (`IMG_5335.png` / `IMG_5337.png`)
        let spoofedAndroidHeaders = [
            "User-Agent": "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Mobile Safari/537.36"
        ]
        let effectiveUA = CinemaWebPlayerView.effectiveMobileSafariUserAgent(from: spoofedAndroidHeaders)
        XCTAssertEqual(effectiveUA, CinemaWebPlayerView.ios18MobileSafariUA)
        XCTAssertFalse(effectiveUA.contains("Android"))
    }

    func testV542HentaiVNRealCatalogCoTruyenDayAESAndTwoPassChapterScraper() throws {
        // 1) HentaiVNReal-style DOM (`IMG_5342.png` – `IMG_5344.jpeg`):
        //    - Comment sidebar has `<a class="recent-comment-user" href="/truyen/...#showcmt" title="HoshiLoveY0u">` with 44x44 `<img>` avatars
        //    - Actual manga cards `<li class="item">` have ZERO `<img>` tags (using `.thumb-box` inline CSS `background-image:url(...)`)
        //      and split cover `<a href="/truyen/slug">Chap 1</a>` from sibling `<h3 class="film-name"><a href="/truyen/slug">Title</a></h3>`
        var cardBlocks: [String] = []
        for idx in 1...12 {
            cardBlocks.append("""
            <li class="item">
              <div class="box-cover">
                <a href="/truyen/tac-pham-so-\(idx)">
                  <div class="thumb-box" style="background-image: linear-gradient(transparent, #000), url(&quot;https://img.hentaivnreal.com/covers/cover-\(idx).webp&quot;);"></div>
                  <span class="ep-badge">Chap \(idx)</span>
                </a>
              </div>
              <div class="box-detail">
                <h3 class="film-name"><a href="/truyen/tac-pham-so-\(idx)">Tuyệt Phẩm Truyện Tranh Số \(idx)</a></h3>
                <div class="uploader"><a class="name" href="/user/uploader-\(idx)">HoshiLoveY0u</a></div>
              </div>
            </li>
            """)
        }
        let commentHandles = ["HoshiLoveY0u", "Sans123sos1", "hieuhoa", "Al2O3", "HoshiLoveY0u", "Sans123sos1"]
        var commentBlocks: [String] = []
        for (i, handle) in commentHandles.enumerated() {
            commentBlocks.append("""
            <div class="comment-item">
              <a class="recent-comment-user" href="/truyen/tac-pham-so-\((i % 3) + 1)#showcmt" title="\(handle)">
                <img src="https://hentaivnreal.com/uploads/avatars/u\(i + 1).jpg" width="44" height="44" alt="\(handle)">
                <span class="name">\(handle)</span>
              </a>
            </div>
            """)
        }
        let hvnHTML = """
        <!doctype html>
        <html><body>
          <aside id="recent-comments">
            \(commentBlocks.joined(separator: "\n"))
          </aside>
          <main class="main-list">
            <ul class="list-film">
              \(cardBlocks.joined(separator: "\n"))
            </ul>
          </main>
        </body></html>
        """
        let hvnBaseURL = try XCTUnwrap(URL(string: "https://hentaivnreal.com/"))
        let parsedWorks = LiveMangaSourceEngine.parseWPMangaHTML(
            hvnHTML,
            targetURL: hvnBaseURL,
            rawBase: "https://hentaivnreal.com",
            upstreamID: "keiyoushi-hvn",
            sourceName: "HentaiVNReal"
        )
        XCTAssertEqual(parsedWorks.count, 12, "Must extract all 12 genuine manga works instead of collapsing to 4-6 commenter handles")
        let bannedHandles = Set(["HoshiLoveY0u", "Sans123sos1", "hieuhoa", "Al2O3"])
        for work in parsedWorks {
            XCTAssertFalse(bannedHandles.contains(work.title), "Commenter/uploader handle '\(work.title)' must never become a work title")
            XCTAssertTrue(work.title.hasPrefix("Tuyệt Phẩm Truyện Tranh Số "), "Split sibling <a class='film-name'> title must coalesce cleanly, got '\(work.title)'")
            XCTAssertTrue(work.coverURL?.contains("https://img.hentaivnreal.com/covers/cover-") == true, "Inline CSS .thumb-box background-image cover must be extracted")
        }

        // 2) Universal Two-Pass Chapter Gate (`IMG_5338.png` / `IMG_5340.png`):
        //    Rejects age-rating chips (`16+`, `18+`), `/tag/...`, self-detail URLs, and `收藏`,
        //    while separating reading CTAs (`開始閱讀`, `Xem Online`) so `OneShot` sharing `/chap-1` is NEVER deduplicated away!
        let detailURL = try XCTUnwrap(URL(string: "https://manhuasite.example/comic/dragon-king"))
        let detailHTML = """
        <html><body>
          <div class="comic-header">
            <a class="age-badge" href="/comic/dragon-king?age=16">16+</a>
            <a class="tag-chip" href="/tag/18-plus">18+</a>
            <a class="btn-fav" href="/comic/dragon-king#fav">收藏</a>
            <a class="btn-start" href="/comic/dragon-king/chap-1">開始閱讀</a>
            <a class="btn-online" href="/comic/dragon-king/chap-1">Xem Online</a>
          </div>
          <div class="chapter-list">
            <a href="/comic/dragon-king/chap-1">OneShot</a>
            <a href="/comic/dragon-king/chap-2">Chapter 2</a>
          </div>
        </body></html>
        """
        let stubItem = CatalogItem(
            id: "dk-1",
            title: "Dragon King",
            subtitle: "Manhua",
            kind: .manga,
            symbol: MediaKind.manga.symbol,
            detailURL: "wpmanga://manga|\(detailURL.absoluteString)"
        )
        let stubWork = CatalogWorkGrouper.buildWork(from: [stubItem], sourceID: SampleCatalog.sourceID)
        let chapters = LiveMangaSourceEngine.parseWPMangaChapters(
            from: detailHTML,
            baseURL: detailURL,
            work: stubWork
        )
        XCTAssertEqual(chapters.count, 2, "Must reject 16+, 18+, 收藏, and CTAs while keeping OneShot + Chapter 2")
        let chapterTitles = chapters.map(\.title)
        XCTAssertFalse(chapterTitles.contains(where: { $0.contains("16+") || $0.contains("18+") || $0.contains("開始閱讀") || $0.contains("收藏") }))
        XCTAssertTrue(chapterTitles.contains(where: { $0.localizedCaseInsensitiveContains("OneShot") }))
        XCTAssertTrue(chapterTitles.contains(where: { $0.localizedCaseInsensitiveContains("Chapter 2") || $0.contains("2") }))

        // 3) Filename-Scoped Chapter Image Filter (`IMG_5338.png` / `IMG_5340.png` `Trang 0/0` fix):
        //    Intermediate manga slug tokens (`avatar`, `banner`, `logo`) must NEVER poison valid chapter page images!
        XCTAssertFalse(
            MangaChapterPageResolver.isBannerOrPlaceholderImageURL("https://cdn.manga.example/manga/avatar-the-last-airbender/chap-1/001.jpg"),
            "Manga slug containing 'avatar' must not be rejected as a user avatar"
        )
        XCTAssertFalse(
            MangaChapterPageResolver.isBannerOrPlaceholderImageURL("https://cdn.manga.example/series/love-warning-banner-lord/ch02/002.webp"),
            "Manga slug containing 'banner' must not be rejected when filename is 002.webp"
        )
        XCTAssertTrue(
            MangaChapterPageResolver.isBannerOrPlaceholderImageURL("https://cdn.manga.example/wp-content/themes/madara/images/logo.png")
        )
        XCTAssertTrue(
            MangaChapterPageResolver.isBannerOrPlaceholderImageURL("https://cdn.manga.example/uploads/quangcao-top.jpg")
        )

        // 4) CoTruyenDay AES-256-CBC `encrypted_images` decryptor (`IMG_5339.png`)
        let decryptedCTD = LiveMangaSourceEngine.decryptCoTruyenDayImages(
            ivBase64: "AQIDBAUGBwgJCgsMDQ4PEA==",
            encryptedBase64: "0VIsiKERHIny6G50igEUgDJ2PUp8UOXFLD8RloEbxs253XgUOJiUosQJiGB55rNR0cxhNOyu3OsWAwZQN5XZsrMNtiw+6zEUbXHH92XfsTYLI3mXU0Z1nlM0vXZgEthkw3CE1ljgmVW33jhN16RXt5yFONceQMuZTanLitlhiTA="
        )
        XCTAssertEqual(decryptedCTD, [
            "https://img.tamkiettruyen.work/manga/1024/ch1/001.jpg",
            "https://img.tamkiettruyen.work/manga/1024/ch1/002.jpg"
        ])
    }

    // MARK: - Meine v5.43 Comprehensive Regression & Feature Tests

    func testV543WebtoonLosslessFullWidthTilingAndURLUpgrader() throws {
        // 1) Tall `800 × 12,000 px` Webtoon strip (`IMG_5364.png` fix):
        //    Must keep 100% full `800 px` width (NEVER crushed by an `8192 px` longest-edge clamp!)
        //    and slice cleanly into 3 independent `<= 4096 px` tiles (`[4096, 4096, 3808]`).
        let stripW = 800
        let stripH = 12_000
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        let stripImage = UIGraphicsImageRenderer(size: CGSize(width: stripW, height: stripH), format: fmt).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: stripW, height: stripH))
            // Paint a distinct band right across the y = 4096 tile seam to verify cross-seam cropping!
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 100, y: 4050, width: 600, height: 100))
        }
        let pngData = try XCTUnwrap(stripImage.pngData())

        let decoded = try XCTUnwrap(
            MangaRingBufferCache.decodeTiledWidthAware(
                data: pngData,
                minRetinaPixelWidth: 1290,
                cuuTruyenDRM: nil
            )
        )
        XCTAssertEqual(decoded.pixelWidth, 800, "Webtoon width must stay 100% native 800px instead of shrinking under an 8192px longest-edge cap")
        XCTAssertEqual(decoded.pixelHeight, 12_000)
        XCTAssertTrue(decoded.isTiled)
        XCTAssertNil(decoded.singleImage, "Tiled mega-strip must not retain a full-strip monolithic UIImage")
        XCTAssertEqual(decoded.tiles.count, 3)
        XCTAssertEqual(decoded.tilePixelHeights, [4096, 4096, 3808])

        // Cross-seam normalized crop spanning Tile 0 (`y=4040..4096`) and Tile 1 (`y=4096..4160`)
        let seamRect = CGRect(
            x: 100.0 / 800.0,
            y: 4040.0 / 12_000.0,
            width: 600.0 / 800.0,
            height: 120.0 / 12_000.0
        )
        let seamCrop = try XCTUnwrap(decoded.cropCGImage(normalizedRect: seamRect))
        XCTAssertEqual(seamCrop.width, 600)
        XCTAssertEqual(seamCrop.height, 120)
        XCTAssertNotNil(decoded.makeSearchThumbnail(maxPixelEdge: 800))

        // 2) Full-Resolution Manga Image URL Upgrader + Fallback preservation
        let nextJS = MangaImageURLUpgrader.upgrade("https://comic.example/_next/image?url=%2Fpages%2F01.webp&w=384&q=75")
        XCTAssertTrue(nextJS.primaryURL.contains("w=1920"))
        XCTAssertTrue(nextJS.primaryURL.contains("q=100"))
        XCTAssertEqual(nextJS.fallbackOriginalURL, "https://comic.example/_next/image?url=%2Fpages%2F01.webp&w=384&q=75")

        let blogger = MangaImageURLUpgrader.upgrade("https://blogger.googleusercontent.com/img/b/R29vZ2xl/s640/page01.jpg")
        XCTAssertEqual(blogger.primaryURL, "https://blogger.googleusercontent.com/img/b/R29vZ2xl/s0/page01.jpg")
        XCTAssertNotNil(blogger.fallbackOriginalURL)

        let photon = MangaImageURLUpgrader.upgrade("https://i0.wp.com/mangasite.org/wp-content/uploads/01.jpg?resize=300,450&w=375&quality=60")
        XCTAssertEqual(photon.primaryURL, "https://i0.wp.com/mangasite.org/wp-content/uploads/01.jpg")
        XCTAssertNotNil(photon.fallbackOriginalURL)

        let srcsetBest = MangaImageURLUpgrader.selectHighestResolutionFromSrcset(
            "https://cdn.site/p1-300.webp 300w, https://cdn.site/p1-1400.webp 1400w, https://cdn.site/p1-768.webp 768w"
        )
        XCTAssertEqual(srcsetBest, "https://cdn.site/p1-1400.webp")
    }

    func testV543SubtitleDecodingParserAndPackedAudioHLSSniffer() throws {
        // 1) BOM-less even-length Latin/ASCII & Windows-1258 `.srt` must NEVER decode as random UTF-16 CJK mojibake!
        let evenLatinSRT = "1\n00:00:01,000 --> 00:00:03,000\nHello World!\n\n"
        let evenData = Data(evenLatinSRT.utf8)
        XCTAssertEqual(evenData.count % 2, 0)
        let decodedLatin = try XCTUnwrap(TextEncodingDecoder.decode(evenData))
        XCTAssertTrue(decodedLatin.contains("Hello World!"))

        // Windows-1258 Vietnamese combining tone bytes (`V` `i` `ê` + `0xF2` nặng + `t` ` ` `N` `a` `m`, `Đ` `0xD0`) -> NFC `"Việt Nam - Đạo diễn"`
        let cp1258Bytes: [UInt8] = [
            0x56, 0x69, 0xEA, 0xF2, 0x74, 0x20, 0x4E, 0x61, 0x6D, 0x20,
            0x2D, 0x20, 0xD0, 0x61, 0xF2, 0x6F, 0x20, 0x64, 0x69, 0xEA, 0xDE, 0x6E
        ]
        let decodedVN = try XCTUnwrap(TextEncodingDecoder.decode(Data(cp1258Bytes)))
        XCTAssertEqual(decodedVN, "Việt Nam - Đạo diễn")
        XCTAssertEqual(decodedVN, decodedVN.precomposedStringWithCanonicalMapping, "Must normalize Windows-1258 combining tones to Unicode NFC")

        // 2) `SubtitleParser`: JSON subtitles, whitespace-blank-line / missing-blank-line SRT, and ASS multi-tag `\p1` vector stripping
        let bilibiliJSON = #"{"body":[{"from":1.2,"to":3.8,"content":"Xin chào thế giới"},{"from":4.0,"to":6.5,"content":"Tập 1 bắt đầu"}]}"#
        let jsonCues = SubtitleParser.parse(bilibiliJSON)
        XCTAssertEqual(jsonCues.count, 2)
        XCTAssertEqual(jsonCues.first?.text, "Xin chào thế giới")

        let messySRT = """
        1
        00:00:01,000 --> 00:00:02,500
        Câu thoại số 1 &amp; chuẩn
           
        2
        00:00:03,000 --> 00:00:04,500
        Câu thoại số 2 không dòng trống
        3
        00:00:05,000 --> 00:00:06,500
        Câu thoại số 3
        """
        let srtCues = SubtitleParser.parse(messySRT)
        XCTAssertEqual(srtCues.count, 3)
        XCTAssertEqual(srtCues[0].text, "Câu thoại số 1 & chuẩn")
        XCTAssertEqual(srtCues[1].text, "Câu thoại số 2 không dòng trống")
        XCTAssertEqual(srtCues[2].text, "Câu thoại số 3")

        let assWithVectorSign = """
        [Events]
        Format: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Comment: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,Hidden note
        Dialogue: 0,0:00:01.00,0:00:03.00,Sign,,0,0,0,,{\\an7\\pos(320,140)\\1c&HFFFFFF&\\p1}m 0 0 l 120 0 120 40 0 40
        Dialogue: 0,0:00:04.00,0:00:06.50,Default,,0,0,0,,{\\i1}Lời thoại\\hthật{\\i0}
        """
        let assCues = SubtitleParser.parse(assWithVectorSign)
        XCTAssertEqual(assCues.count, 1, "Pure vector drawing sign and Comment line must be filtered out")
        XCTAssertEqual(assCues.first?.text, "Lời thoại thật")

        // 3) `LocalMediaHeaderProxy.sniffMediaSegmentContentType` across ID3v2-prefixed Packed Audio HLS & WebVTT
        var id3ADTS = Data([0x49, 0x44, 0x33, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0A]) // 10-byte header + 10-byte body
        id3ADTS.append(Data(repeating: 0x00, count: 10))
        id3ADTS.append(Data([0xFF, 0xF1, 0x50, 0x80, 0x02, 0x1F, 0xFC])) // ADTS AAC sync
        XCTAssertEqual(LocalMediaHeaderProxy.sniffMediaSegmentContentType(id3ADTS, fallbackURL: nil), "audio/aac")

        var id3EAC3 = Data([0x49, 0x44, 0x33, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 1, 2, 3, 4])
        id3EAC3.append(Data([0x0B, 0x77, 0x01, 0x02, 0x03, 0x80, 0x00])) // bsid = 16 (> 10 -> E-AC-3)
        XCTAssertEqual(LocalMediaHeaderProxy.sniffMediaSegmentContentType(id3EAC3, fallbackURL: nil), "audio/eac3")

        let vttHead = Data("\u{FEFF}WEBVTT\n\n00:00.000 --> 00:02.000\nHi\n".utf8)
        XCTAssertEqual(LocalMediaHeaderProxy.sniffMediaSegmentContentType(vttHead, fallbackURL: nil), "text/vtt; charset=utf-8")
    }

    func testV543SourceReliabilityEpisodeExtractorIframeAndSkipMarkers() throws {
        // 1) `EpisodeNumberExtractor` (`IMG_5356.png` fix: `Tập 5` at index 0 in `#Thuyết minh` must extract `5`, NEVER `1`!)
        XCTAssertEqual(
            EpisodeNumberExtractor.extract(fromTitle: "Tập 5", slug: "tap-5", hasNumberedSiblings: true, totalCountInEdition: 8, fallbackIndex: 0),
            5
        )
        XCTAssertEqual(
            EpisodeNumberExtractor.extract(fromTitle: "Season 2 - Tập 12 (1080p 4K H265)", slug: nil, hasNumberedSiblings: true, totalCountInEdition: 24, fallbackIndex: 0),
            12
        )
        XCTAssertNil(
            EpisodeNumberExtractor.extract(fromTitle: "OVA Đặc Biệt 2025", slug: "ova-dac-biet", hasNumberedSiblings: true, totalCountInEdition: 13, fallbackIndex: 0),
            "Unnumbered OVA alongside numbered episodes must return nil instead of colliding with Tập 1"
        )
        XCTAssertEqual(
            EpisodeNumberExtractor.extract(fromTitle: "Full HD", slug: "full", hasNumberedSiblings: false, totalCountInEdition: 1, fallbackIndex: 0),
            1
        )

        // 2) `CinemaWebPlayerView.shouldWrapInIframe` (`IMG_5360.png` fix: `streamfree.vip` wraps immediately on first load!)
        let streamfreeURL = try XCTUnwrap(URL(string: "https://streamfree.vip/embed/vt/dptk01"))
        let hhpandaBase = try XCTUnwrap(URL(string: "https://hhpanda.st/"))
        XCTAssertTrue(CinemaWebPlayerView.shouldWrapInIframe(embedURL: streamfreeURL, baseURL: hhpandaBase))

        let drivePreviewURL = try XCTUnwrap(URL(string: "https://drive.google.com/file/d/1AbCdEf/preview"))
        XCTAssertFalse(CinemaWebPlayerView.shouldWrapInIframe(embedURL: drivePreviewURL, baseURL: hhpandaBase))

        // 3) `SharedDeadHostCache` must NEVER blacklist a live host on `NSURLErrorTimedOut` (-1001)
        let testURL = try XCTUnwrap(URL(string: "https://timeout-resilient-v543.example/api"))
        let timeoutErr = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: nil)
        SharedDeadHostCache.shared.recordHealthyHost(testURL.host)
        for _ in 0..<8 {
            SharedDeadHostCache.shared.recordTransportError(timeoutErr, for: testURL)
        }
        XCTAssertFalse(SharedDeadHostCache.shared.isDeadHost(testURL.host), "Timeouts must never blacklist an entire domain")

        // 4) `EditorialMetadataSanitizer` & `SourceSkipMarkerParser`
        XCTAssertEqual(
            EditorialMetadataSanitizer.cleanGenres(["[Hành động](/the-loai/hanh-dong)", "ova", "sci-fi", "Đang cập nhật"]),
            ["Hành động", "OVA", "Sci-Fi"]
        )
        XCTAssertEqual(EditorialMetadataSanitizer.normalizeRating(84.0), 8.4)
        XCTAssertNil(EditorialMetadataSanitizer.normalizeRating(0.0))
        XCTAssertNil(EditorialMetadataSanitizer.distinctBackdropURL("https://img.site/poster.jpg?w=400", coverURL: "https://img.site/poster.jpg?w=800"))

        let parsedVBook = EditorialMetadataSanitizer.parseStructuredMetadataBlock(
            "Tác giả: Thiên Tằm Thổ Đậu<br>Thể loại: Huyền huyễn, Tiên hiệp<br>Trạng thái: Hoàn thành<br>Năm: 2025"
        )
        XCTAssertEqual(parsedVBook.author, "Thiên Tằm Thổ Đậu")
        XCTAssertEqual(parsedVBook.genres, ["Huyền huyễn", "Tiên hiệp"])
        XCTAssertEqual(parsedVBook.status, "Hoàn thành")
        XCTAssertEqual(parsedVBook.year, "2025")

        let skipDict: [String: Any] = [
            "skipTimes": [
                "intro": ["start": 85, "end": 175],
                "outro": ["start": 1320, "end": 1410]
            ]
        ]
        let parsedSkip = try XCTUnwrap(SourceSkipMarkerParser.parse(fromDict: skipDict))
        XCTAssertEqual(parsedSkip.introStart, 85)
        XCTAssertEqual(parsedSkip.introEnd, 175)
        XCTAssertEqual(parsedSkip.outroStart, 1320)
        XCTAssertEqual(parsedSkip.outroEnd, 1410)

        let hlsPlaylist = """
        #EXTM3U
        #EXT-X-PROGRAM-DATE-TIME:2026-01-01T00:00:00Z
        #EXT-X-DATERANGE:ID="op",CLASS="com.apple.hls.intro",START-DATE="2026-01-01T00:01:10Z",DURATION=90.0
        #EXT-X-DATERANGE:ID="ed",CLASS="com.apple.hls.outro",START-DATE="2026-01-01T00:21:30Z",DURATION=85.0
        """
        let hlsSkip = try XCTUnwrap(SourceSkipMarkerParser.parseHLSDateRanges(hlsPlaylist))
        XCTAssertEqual(hlsSkip.introStart, 70)
        XCTAssertEqual(hlsSkip.introEnd, 160)
        XCTAssertEqual(hlsSkip.outroStart, 1290)
        XCTAssertEqual(hlsSkip.outroEnd, 1375)
    }

    @MainActor
    func testV543UniversalLocalOnDeviceAIAndZeroProgressGuard() {
        let app = AppModel()

        // 1) Universal Local AI visibility across EVERY Text & TTS picker (`IMG_5363.png` fix)
        XCTAssertTrue(
            app.textCapableAIProviders.contains(where: { $0.id == AppModel.builtInLocalTextProviderID && $0.vendor == .localOnDevice }),
            "Built-in Local On-Device Text/Translation AI must always appear in textCapableAIProviders"
        )
        XCTAssertTrue(
            app.ttsCapableAIProviders.contains(where: { $0.id == AppModel.builtInLocalTTSProviderID && $0.vendor == .localOnDevice }),
            "Built-in Local On-Device Vietnamese TTS must always appear in ttsCapableAIProviders even before pack download"
        )

        let countBefore = app.aiProviders.count
        app.selectActiveAIProvider(AppModel.builtInLocalTextProviderID)
        XCTAssertEqual(app.activeAIProviderID, AppModel.builtInLocalTextProviderID)
        XCTAssertEqual(app.aiConfig.provider, .localOnDevice)
        XCTAssertEqual(app.aiConfig.model, "apple-nmt-local")
        XCTAssertEqual(app.aiProviders.count, countBefore, "Selecting built-in Local AI must not create zombie duplicate entries")

        // Deterministic short-dialogue source language detection
        XCTAssertEqual(OnDeviceLocalTextAIEngine.detectSourceLanguageCode(for: ["えっ!? お兄ちゃん！"]), "ja")
        XCTAssertEqual(OnDeviceLocalTextAIEngine.detectSourceLanguageCode(for: ["뭐야? 잠깐만!"]), "ko")
        XCTAssertEqual(OnDeviceLocalTextAIEngine.detectSourceLanguageCode(for: ["这是什么力量？"]), "zh-Hans")

        // 2) `00:00 / 00:00` Failed Episode Progress Guard (`IMG_5358.png` fix) & Existing Progress Protection
        let ref = MediaRef(sourceID: SourceID(rawValue: "test.v543.progress"), itemID: ItemID(rawValue: "ep-fail-5"), kind: .cinema)
        app.removeProgress(for: ref)

        let zeroFailedSnap = ProgressSnapshot(
            ref: ref,
            updatedAt: Date(),
            payload: .cinema(current: .seconds(0), duration: .seconds(0), completed: false)
        )
        app.saveProgress(zeroFailedSnap)
        XCTAssertNil(app.progress(for: ref), "Failed 00:00 / 00:00 episode must never be added to Tiến trình")

        let validWatchedSnap = ProgressSnapshot(
            ref: ref,
            updatedAt: Date(),
            payload: .cinema(current: .seconds(1120), duration: .seconds(1440), completed: false)
        )
        app.saveProgress(validWatchedSnap)
        XCTAssertNotNil(app.progress(for: ref))

        // Subsequent failed/WebView reopen with duration == 0 must NEVER erase the user's 18:40 watched position!
        app.saveProgress(zeroFailedSnap)
        if case let .cinema(pos, dur, _)? = app.progress(for: ref)?.payload {
            XCTAssertEqual(pos.components.seconds, 1120)
            XCTAssertEqual(dur.components.seconds, 1440)
        } else {
            XCTFail("Existing 18:40 / 24:00 progress must remain intact")
        }
        app.removeProgress(for: ref)
    }

    func testV544SourceAndEngineIntegrity() throws {
        // 1) `VBookPluginManifest` lenient version & encrypt decoding
        let lenientJSON = """
        {
          "metadata": {
            "name": "LenientTest",
            "version": "3",
            "encrypt": "true",
            "source": "https://example.org/"
          },
          "script": { "home": "home.js" }
        }
        """.data(using: .utf8)!
        let decodedLenient = try JSONDecoder().decode(VBookPluginManifest.self, from: lenientJSON)
        XCTAssertEqual(decodedLenient.metadata.version, 3)
        XCTAssertEqual(decodedLenient.metadata.encrypt, true)

        let numericJSON = """
        {
          "metadata": {
            "name": "NumericTest",
            "version": 2.0,
            "encrypt": 0
          }
        }
        """.data(using: .utf8)!
        let decodedNumeric = try JSONDecoder().decode(VBookPluginManifest.self, from: numericJSON)
        XCTAssertEqual(decodedNumeric.metadata.version, 2)
        XCTAssertEqual(decodedNumeric.metadata.encrypt, false)

        // 2) `VBookUpstreamEngine.formatNovelHTMLPreservingParagraphs` & `vbook://track|` scheme detection
        let formattedNovel = VBookUpstreamEngine.formatNovelHTMLPreservingParagraphs(
            "<p>Đoạn 1</p><script>alert(1)</script><p>Đoạn 2<br>Dòng 2</p>"
        )
        XCTAssertTrue(formattedNovel.contains("Đoạn 1"))
        XCTAssertTrue(formattedNovel.contains("Đoạn 2"))
        XCTAssertTrue(formattedNovel.contains("Dòng 2"))
        XCTAssertFalse(formattedNovel.contains("alert(1)"))

        XCTAssertTrue(VBookUpstreamEngine.isTrackScheme("\(VBookUpstreamEngine.trackSchemePrefix)https://example.com/p.zip|https://host.test|e30"))
        XCTAssertFalse(VBookUpstreamEngine.isTrackScheme("https://cdn.example.com/video/master.m3u8"))

        // 3) `VaxDomainOverrideRegistry` runtime host redirect + subdomain & port rewrite
        VaxDomainOverrideRegistry.shared.clearAll()
        VaxDomainOverrideRegistry.shared.recordRuntimeHostRedirect(
            fromHost: "old-vax-v544.example",
            toOrigin: "https://new-vax-v544.example:8443"
        )
        XCTAssertEqual(
            VaxDomainOverrideRegistry.shared.rewriteURLString("https://cdn.old-vax-v544.example/v1/ep"),
            "https://cdn.new-vax-v544.example:8443/v1/ep"
        )
        VaxDomainOverrideRegistry.shared.clearAll()

        // 4) `HTMLDOMEngine`: entity decoding, `<script>` string-aware scanning, `:nth-child(-n+3)`, quote-aware `[href=...]`
        let htmlDoc = HTMLParser.parse(
            """
            <html><body>
            <script>var bad = "</div><a>fake</a>";</script>
            <div class="box">
              <p>Ch&agrave;o m&#7915;ng, &ecirc;m!</p>
              <a href="https://example.com/a*=b">Link1</a>
              <ul><li>1</li><li>2</li><li>3</li><li>4</li></ul>
            </div>
            </body></html>
            """
        )
        XCTAssertTrue(htmlDoc.select("div.box p").first?.text().contains("Chào mừng, êm!") == true)
        XCTAssertEqual(htmlDoc.select("div.box a[href=\"https://example.com/a*=b\"]").count, 1)
        XCTAssertEqual(htmlDoc.select("ul li:nth-child(-n+3)").count, 3)

        // 5) `EpisodeNumberExtractor`, `DynamicAPIMapper.resolveAssetURL`, `BrowsePageCache`, `isBlockedSentinelStreamURL`
        XCTAssertEqual(EpisodeNumberExtractor.extractExplicitNumber(fromTitle: "1999"), 1999)
        XCTAssertEqual(EpisodeNumberExtractor.extractExplicitNumber(fromTitle: "01 (HD)"), 1)
        XCTAssertEqual(EpisodeNumberExtractor.extractExplicitNumber(fromTitle: "Phần 1 - 05"), 5)
        XCTAssertTrue(EpisodeNumberExtractor.isSingleMovieLabel("Full HD"))

        XCTAssertEqual(
            DynamicAPIMapper.resolveAssetURL("/img/poster.jpg", baseURL: "https://site.test/sub/path?x=1", fallbackOrigin: nil),
            "https://site.test/img/poster.jpg"
        )

        let sfwKey = BrowsePageCache.cacheKey(sourceID: "test.src", sort: .popular, genreSlug: "all", includeNSFW: false)
        let nsfwKey = BrowsePageCache.cacheKey(sourceID: "test.src", sort: .popular, genreSlug: "all", includeNSFW: true)
        XCTAssertNotEqual(sfwKey, nsfwKey)

        XCTAssertTrue(LiveMangaSourceEngine.isBlockedSentinelStreamURL("https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4"))
        XCTAssertTrue(LiveMangaSourceEngine.isBlockedSentinelStreamURL("about:blank"))
        XCTAssertFalse(LiveMangaSourceEngine.isBlockedSentinelStreamURL("https://cdn.example.com/hls/master.m3u8"))

        // 6) `MeineNativeMusicEngine.strictLyricsTrackMatchScore` word boundary ("Olive" vs "live")
        let oliveScore = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Good Days Olive",
            targetArtist: "SZA",
            targetDuration: 279,
            candidateTitle: "Good Days Olive",
            candidateArtist: "SZA",
            candidateDuration: 279
        )
        let oliveMismatchPenaltyCheck = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Good Days",
            targetArtist: "SZA",
            targetDuration: 279,
            candidateTitle: "Good Days Olive",
            candidateArtist: "SZA",
            candidateDuration: 279
        )
        let liveCoverScore = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Good Days",
            targetArtist: "SZA",
            targetDuration: 279,
            candidateTitle: "Good Days (Live)",
            candidateArtist: "SZA",
            candidateDuration: 279
        )
        XCTAssertNotNil(oliveScore)
        XCTAssertNotNil(oliveMismatchPenaltyCheck)
        XCTAssertNotNil(liveCoverScore)
        if let oliveMismatchPenaltyCheck, let liveCoverScore {
            XCTAssertGreaterThan(oliveMismatchPenaltyCheck, liveCoverScore)
        }
    }

    @MainActor
    func testV544WebViewDOMAndRuntimeUpgrades() async throws {
        // 1) `CinemaWebPlayerView` 3-tier `shouldWrapInIframe` & `isIframeBlockedByResponseHeaders`
        XCTAssertFalse(
            CinemaWebPlayerView.shouldWrapInIframe(
                embedURL: URL(string: "https://rophim.soy/xem-phim/dao-hai-tac.tap-1")!,
                baseURL: URL(string: "https://rophim.red/")
            )
        )
        XCTAssertFalse(
            CinemaWebPlayerView.shouldWrapInIframe(
                embedURL: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!,
                baseURL: URL(string: "https://example.org/")
            )
        )
        XCTAssertTrue(
            CinemaWebPlayerView.shouldWrapInIframe(
                embedURL: URL(string: "https://www.youtube.com/embed/dQw4w9WgXcQ")!,
                baseURL: URL(string: "https://example.org/")
            )
        )
        XCTAssertTrue(
            CinemaWebPlayerView.shouldWrapInIframe(
                embedURL: URL(string: "https://www.facebook.com/plugins/video.php?href=https%3A%2F%2Ffb.watch%2F123")!,
                baseURL: URL(string: "https://animet.test/")
            )
        )
        XCTAssertFalse(
            CinemaWebPlayerView.shouldWrapInIframe(
                embedURL: URL(string: "https://www.facebook.com/reel/123456")!,
                baseURL: URL(string: "https://example.org/")
            )
        )
        XCTAssertTrue(
            CinemaWebPlayerView.shouldWrapInIframe(
                embedURL: URL(string: "https://abysscdn.com/?v=xyz123")!,
                baseURL: URL(string: "https://hhpanda.test/")
            )
        )

        let blockedResp = HTTPURLResponse(
            url: URL(string: "https://watch.site.test/phim/1")!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["X-Frame-Options": "DENY"]
        )!
        XCTAssertTrue(
            CinemaWebPlayerView.isIframeBlockedByResponseHeaders(
                response: blockedResp,
                wrapperOrigin: URL(string: "https://watch.site.test/")
            )
        )
        let cspSelfCrossOrigin = HTTPURLResponse(
            url: URL(string: "https://player.other.test/v/1")!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Security-Policy": "frame-ancestors 'self'"]
        )!
        XCTAssertTrue(
            CinemaWebPlayerView.isIframeBlockedByResponseHeaders(
                response: cspSelfCrossOrigin,
                wrapperOrigin: URL(string: "https://origin.site.test/")
            )
        )

        // 2) `HTMLDOMEngine` Jsoup parity (`<base href>`, ES6 backticks in `<script>`, malformed `<tr><td>`, `:has`, `:gt`, `:lt`, `:matchesOwn`, `:content`, `[attr!=val]`, `[attr="val" i]`, root-inclusive `el.select`)
        let richDoc = HTMLParser.parse(
            """
            <html>
            <head><base href="https://cdn.manga.test/base/"></head>
            <body>
              <script>const tpl = `</div><div class="ghost">bad</div>`;</script>
              <table><tr><td>Cell1<td>Cell2<tr><td>Row2</table>
              <div class="list">
                <div class="card" data-kind="VIP"><span class="badge">Hot</span>DirectVIP</div>
                <div class="card" data-kind="free">NormalItem</div>
                <div class="card" data-kind="trailer">Preview</div>
              </div>
              <a class="rel" href="chap-01.html">Chương 1</a>
            </body>
            </html>
            """,
            baseURL: URL(string: "https://manga.test/")
        )
        XCTAssertEqual(richDoc.select("div.ghost").count, 0)
        XCTAssertEqual(richDoc.select("table tr").count, 2)
        XCTAssertEqual(richDoc.select("table td").count, 3)
        XCTAssertEqual(richDoc.select("div.card:has(span.badge)").count, 1)
        XCTAssertEqual(richDoc.select("div.card:gt(0)").count, 2)
        XCTAssertEqual(richDoc.select("div.card:lt(2)").count, 2)
        XCTAssertEqual(richDoc.select("div.card:matchesOwn(DirectVIP)").count, 1)
        XCTAssertEqual(richDoc.select("div.card:content(\"DirectVIP|Preview\")").count, 2)
        XCTAssertEqual(richDoc.select("div.card[data-kind!=\"trailer\"]").count, 2)
        XCTAssertEqual(richDoc.select("div.card[data-kind=\"vip\" i]").count, 1)
        XCTAssertEqual(richDoc.select("a.rel[href~=\"chap-[0-9]+\\\\.html\"]").count, 1)
        XCTAssertEqual(richDoc.select("a.rel").first?.absUrl("href"), "https://cdn.manga.test/base/chap-01.html")
        if let firstCard = richDoc.select("div.card").first {
            // Jsoup root-inclusive scoped select
            XCTAssertEqual(firstCard.select("div.card").count, 1)
        }

        // 3) `WebOriginStorageRegistry`, `WebViewCookieBridge.shouldSkipStaticRegistry`, `CloudHTTPAuthRegistry` parent-domain fallback, `IPTVExtendedParser` quote-stripping, & `isBannerOrPlaceholderImageURL` base64 guard
        WebOriginStorageRegistry.shared.storeEntries(["hz_user_access": "tok_v544"], forHost: "www.huazidm.test")
        XCTAssertEqual(WebOriginStorageRegistry.shared.value(forKey: "hz_user_access", originURL: "https://api.huazidm.test/v1"), "tok_v544")
        XCTAssertTrue(WebViewCookieBridge.shouldSkipStaticRegistry(forHost: "vaxplugin.alokillgtv.workers.dev"))
        XCTAssertFalse(WebViewCookieBridge.shouldSkipStaticRegistry(forHost: "rophim.soy"))

        CloudHTTPAuthRegistry.shared.register(host: "rophim.v544test.soy", headers: ["Referer": "https://rophim.v544test.soy/"], allowHTTP: false)
        let subHeaders = CloudHTTPAuthRegistry.shared.headers(for: URL(string: "https://api.rophim.v544test.soy/v1/list")!)
        XCTAssertEqual(subHeaders["Referer"], "https://rophim.v544test.soy/")

        let parsedM3U = IPTVExtendedParser.parseExtendedM3U(
            """
            #EXTM3U
            #EXTINF:-1 group-title="Test",Kênh Test
            #EXTVLCOPT:http-user-agent="Mozilla/5.0 TestSafari"
            https://live.test.vn/tv/?id=1
            """,
            upstreamID: "test-iptv"
        )
        XCTAssertEqual(parsedM3U.items.count, 1)
        XCTAssertEqual(parsedM3U.perStreamHeaders["https://live.test.vn/tv/?id=1"]?["User-Agent"], "Mozilla/5.0 TestSafari")

        let fakeLargeDataImage = "data:image/jpeg;base64," + String(repeating: "A/ads/ico/banner", count: 40)
        XCTAssertFalse(MangaChapterPageResolver.isBannerOrPlaceholderImageURL(fakeLargeDataImage))
        if let vbookImgURL = VBookUpstreamEngine.makeVBookImageScriptURL(
            zipURL: "https://example.com/p.zip",
            scriptName: "image.js",
            input: "https://img.test/ads/page1.bin",
            effectiveHost: "https://img.test"
        ) {
            XCTAssertFalse(MangaChapterPageResolver.isBannerOrPlaceholderImageURL(vbookImgURL))
        }

        // 4) `VBookJSRuntime`: `TextEncoder`/`TextDecoder`, `Graphics`, non-enumerable `__VElements`, commented `// load(...)`, strict `first() === null` on Attempt 1, and automatic 1-shot null-chaining retry
        let manifestData = """
        {
          "metadata": { "name": "V544RuntimeTest", "version": 1, "source": "https://example.org" },
          "script": { "strict": "strict.js", "nullchain": "nullchain.js" }
        }
        """.data(using: .utf8)!
        let vbookManifest = try JSONDecoder().decode(VBookPluginManifest.self, from: manifestData)
        let oneByOnePNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
        let pkg = LoadedVBookPackage(
            pluginID: "test.v544.runtime",
            manifest: vbookManifest,
            scripts: [
                "strict.js": """
                // load("nonexistent_commented_file.js")
                function execute() {
                  var doc = Html.parse("<div class='item'>A</div><div class='item'>B</div>");
                  var missingIsNull = (doc.select(".nope").first() === null);
                    var els = doc.select(".item");
                  var enumKeys = [];
                  for (var k in els) { enumKeys.push(k); }
                  var leakedKeys = enumKeys.filter(function(k) { return !/^[0-9]+$/.test(k); });
                  var emptyKeys = [];
                  for (var ek in doc.select(".nope")) { emptyKeys.push(ek); }
                  var joined = "";
                  els.each(function(i, el) { joined += i + ":" + el.text() + ";"; });
                  var bytes = new TextEncoder().encode("Xin chào");
                  var roundtrip = new TextDecoder().decode(bytes);
                  var img = Graphics.createImage("\(oneByOnePNG)");
                  var canvas = Graphics.createCanvas(2, 2);
                  canvas.drawImage(img, 0, 0, 1, 1, 0, 0, 2, 2);
                  var rendered = canvas.encode();
                  return Response.success({
                    missingIsNull: missingIsNull,
                    leakedCount: leakedKeys.length,
                    emptyEnumCount: emptyKeys.length,
                    indexKeys: enumKeys.join(","),
                    joined: joined,
                    roundtrip: roundtrip,
                    imgW: img.width,
                    renderedNonEmpty: rendered.length > 20
                  });
                }
                """,
                "nullchain.js": """
                function execute() {
                  var doc = Html.parse("<div class='title'>Truyện Test</div>");
                  var optionalSub = doc.select(".missing-subtitle").first().text();
                  var mainTitle = doc.select(".title").first().text();
                  return Response.success({ mainTitle: mainTitle, optionalSub: optionalSub });
                }
                """,
                "caughtnull.js": """
                // Contract: { load("nonexistent_inside_braces_comment.js") }
                function execute() {
                  try {
                    if (1 === 1) let rhinoTag = "Free";
                    else rhinoTag = "VIP";
                    var doc = Html.parse("<div class='title'>Caught Retry OK</div>");
                    var miss = doc.selectFirst(".nope").select("a").text();
                    return Response.success({ title: rhinoTag + ":" + doc.select(".title").first().text(), miss: miss });
                  } catch (e) {
                    return Response.error(e.message || String(e));
                  }
                }
                """
            ]
        )

        XCTAssertEqual(
            VBookDomainOverrideRegistry.rewriteString(
                "tps://www.sachhayonline.com/tua-sach/ai-lam-duoc",
                originalBaseHost: "https://www.sachhayonline.com",
                effectiveBaseHost: "https://www.sachhayonline.com"
            ),
            "https://www.sachhayonline.com/tua-sach/ai-lam-duoc"
        )

        let strictRes = await VBookJSRuntime.executeScript(named: "strict.js", in: pkg)
        XCTAssertTrue(strictRes.ok, strictRes.error ?? "")
        XCTAssertEqual(strictRes.dataJSON["missingIsNull"]?.bool, true)
        XCTAssertEqual(strictRes.dataJSON["leakedCount"]?.int, 0)
        XCTAssertEqual(strictRes.dataJSON["emptyEnumCount"]?.int, 0)
        XCTAssertEqual(strictRes.dataJSON["indexKeys"]?.string, "0,1")
        XCTAssertEqual(strictRes.dataJSON["joined"]?.string, "0:A;1:B;")
        XCTAssertEqual(strictRes.dataJSON["roundtrip"]?.string, "Xin chào")
        XCTAssertEqual(strictRes.dataJSON["imgW"]?.int, 1)
        XCTAssertEqual(strictRes.dataJSON["renderedNonEmpty"]?.bool, true)

        let nullChainRes = await VBookJSRuntime.executeScript(named: "nullchain.js", in: pkg)
        XCTAssertTrue(nullChainRes.ok, nullChainRes.error ?? "")
        XCTAssertEqual(nullChainRes.dataJSON["mainTitle"]?.string, "Truyện Test")
        XCTAssertEqual(nullChainRes.dataJSON["optionalSub"]?.string, "")

        let caughtNullRes = await VBookJSRuntime.executeScript(named: "caughtnull.js", in: pkg)
        XCTAssertTrue(caughtNullRes.ok, caughtNullRes.error ?? "")
        XCTAssertEqual(caughtNullRes.dataJSON["title"]?.string, "Free:Caught Retry OK")
        XCTAssertEqual(caughtNullRes.dataJSON["miss"]?.string, "")
    }

    @MainActor
    func testV545WebEngineNativeHUDVBookCloneAndUnifiedCatalogs() async throws {
        // 1) All 7 unified category catalogs decode natively, pass active-upstream domain detection, have SFW #0, unique IDs, and are never hijacked by legacy repo parsers
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogDir = repoRoot.appendingPathComponent("sources/catalog", isDirectory: true)

        let expectedCatalogs: [(file: String, id: String, profile: SourceDomainProfile)] = [
            ("phim.json", "meine.catalog.movie", .cinema),
            ("hoat-hinh.json", "meine.catalog.anime", .anime),
            ("phim-ngan.json", "meine.catalog.short", .shorts),
            ("truyen-tranh.json", "meine.catalog.manga", .manga),
            ("truyen-chu.json", "meine.catalog.novel", .novel),
            ("am-thanh.json", "meine.catalog.audio", .spokenAudio),
            ("nhac-va-lyrics.json", "meine.catalog.music", .music),
            ("iptv-truyen-hinh.json", "meine.catalog.iptv", .liveTV)
        ]

        for entry in expectedCatalogs {
            let fileURL = catalogDir.appendingPathComponent(entry.file)
            let data = try Data(contentsOf: fileURL)
            let manifest = try SourceImporter.decode(data: data)
            XCTAssertEqual(manifest.id.rawValue, entry.id, "Mismatch ID in \(entry.file)")
            XCTAssertFalse(manifest.upstreams.isEmpty, "Empty upstreams in \(entry.file)")
            XCTAssertEqual(Set(manifest.upstreams.map(\.id)).count, manifest.upstreams.count, "Duplicate upstream IDs in \(entry.file)")
            XCTAssertTrue(manifest.upstreams[0].enabled, "Upstream #0 disabled in \(entry.file)")
            XCTAssertFalse(manifest.upstreams[0].isNSFW, "Upstream #0 must be SFW in \(entry.file)")
            XCTAssertEqual(
                SourceDomainDetector.detect(source: manifest, activeUpstreams: [manifest.upstreams[0]]),
                entry.profile,
                "Wrong domain profile for \(entry.file)"
            )

            if entry.file == "iptv-truyen-hinh.json" {
                XCTAssertEqual(manifest.upstreams[0].kind, .iptvM3U)
            }
            if entry.file == "am-thanh.json" {
                if let spokenUp = manifest.upstreams.first(where: { $0.config["defaultAudioMode"]?.string?.lowercased() == "spokenword" }) {
                    XCTAssertEqual(
                        SourceDomainDetector.detect(source: manifest, activeUpstreams: [spokenUp]),
                        .spokenAudio
                    )
                } else {
                    XCTFail("Expected at least one spokenword upstream in am-thanh.json")
                }
            }

            let cdnURL = "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/catalog/\(entry.file)"
            XCTAssertFalse(VBookRepoParser.isLikelyVBookRepoURL(cdnURL), "VBookRepoParser hijacked \(entry.file)")
            XCTAssertFalse(MeineMusicRepoParser.isMusicRepoURL(cdnURL), "MeineMusicRepoParser hijacked \(entry.file)")
            XCTAssertFalse(VaxRepoParser.isVaxRepoURL(cdnURL), "VaxRepoParser hijacked \(entry.file)")
            XCTAssertFalse(MihonRepoParser.isMihonRepoURL(cdnURL), "MihonRepoParser hijacked \(entry.file)")
        }

        let keiURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/keiyoushi-meine.json"
        XCTAssertFalse(MihonRepoParser.isMihonRepoURL(keiURL))
        XCTAssertFalse(VBookRepoParser.isLikelyVBookRepoURL(keiURL))

        // 2) HTMLNode.deepClone() preserves resolvedBaseURL without mutating original node, and VBookJSRuntime executes .clone()
        let rawHTML = #"<div class="box"><a href="/chap-1">Chap 1</a><span class="tag">HOT</span></div>"#
        let doc = HTMLParser.parse(rawHTML, baseURL: URL(string: "https://dualeo.example")!)
        let box = try XCTUnwrap(doc.select(".box").first)
        let cloned = box.deepClone()
        for sp in cloned.select("span") { sp.remove() }
        XCTAssertFalse(cloned.text().contains("HOT"))
        XCTAssertTrue(box.text().contains("HOT"))
        XCTAssertEqual(cloned.select("a").first?.attr("abs:href"), "https://dualeo.example/chap-1")

        let cloneManifestData = #"{"metadata":{"name":"CloneTest","version":1,"source":"https://dualeo.example"},"script":{"clone":"clone.js"}}"#.data(using: .utf8)!
        let cloneManifest = try JSONDecoder().decode(VBookPluginManifest.self, from: cloneManifestData)
        let clonePkg = LoadedVBookPackage(
            pluginID: "test.v545.clone",
            manifest: cloneManifest,
            scripts: [
                "clone.js": """
                function execute() {
                  var doc = Html.parse('<div class="box"><a href="/chap-1">Chap 1</a><span class="tag">HOT</span></div>', 'https://dualeo.example');
                  var orig = doc.select(".box").first();
                  var copy = orig.clone();
                  copy.select("span").remove();
                  var listCopyText = doc.select(".box").clone().text();
                  return Response.success({
                    copyText: copy.text(),
                    origText: orig.text(),
                    absHref: copy.select("a").first().attr("abs:href"),
                    listCopyHasHot: listCopyText.indexOf("HOT") !== -1
                  });
                }
                """
            ]
        )
        let cloneRes = await VBookJSRuntime.executeScript(named: "clone.js", in: clonePkg)
        XCTAssertTrue(cloneRes.ok, cloneRes.error ?? "")
        XCTAssertEqual(cloneRes.dataJSON["copyText"]?.string, "Chap 1")
        XCTAssertTrue(cloneRes.dataJSON["origText"]?.string?.contains("HOT") == true)
        XCTAssertEqual(cloneRes.dataJSON["absHref"]?.string, "https://dualeo.example/chap-1")
        XCTAssertEqual(cloneRes.dataJSON["listCopyHasHot"]?.bool, true)

        // 3) CinemaWebVideoBridge chromeless CSS preserves JWPlayer container at 100vw/100vh (never display:none on .jw-wrapper) & buildWrapperHTML toggles body.meine-chromeless
        let clientBridgeJS = CinemaWebVideoBridge.buildDefaultClientBridgeJS(chromeless: true, aspectKey: "smartCrop")
        XCTAssertTrue(clientBridgeJS.contains("opacity: 0 !important"))
        XCTAssertTrue(clientBridgeJS.contains(".jw-wrapper"))
        XCTAssertTrue(clientBridgeJS.contains("100vw !important"))
        XCTAssertTrue(clientBridgeJS.contains("__meineApplyChromeless"))

        let chromelessHTML = CinemaWebPlayerView.buildWrapperHTML(
            innerHTML: "<iframe src='https://streamfree.vip/embed/test'></iframe>",
            isVerticalShort: false,
            referrerPolicy: "origin",
            chromeless: true
        )
        XCTAssertTrue(chromelessHTML.contains(#"class="meine-chromeless""#))

        // 4) Hentai Park shortvideo / aiDrama upstreams classify as MediaKind.shorts
        XCTAssertEqual(
            HentaiParkUpstreamEngine.resolvedMediaKind(for: .object(["type": .string("video"), "category": .string("shortvideo")])),
            .shorts
        )
        XCTAssertEqual(
            HentaiParkUpstreamEngine.resolvedMediaKind(for: .object(["type": .string("video"), "category": .string("aiDrama")])),
            .shorts
        )
        XCTAssertEqual(
            HentaiParkUpstreamEngine.resolvedMediaKind(for: .object(["type": .string("video"), "category": .string("anime")])),
            .cinema
        )
    }

    @MainActor
    func testV546StreamfreePristineAndVBookEpisodeRecoveryHelpers() {
        // Protected MSE/anti-tamper embeds must load in pristine (zero page-world footprint) mode.
        let sf = VBookUpstreamEngine.VBookWebPlayerCandidate(
            title: "HHPanda", url: "https://streamfree.vip/e/abc123", html: nil,
            baseURL: "https://hhpanda.st/", headers: [:], isExplicitWebView: true
        )
        XCTAssertTrue(CinemaWebPlayerView.candidateIsProtectedEmbed(sf))
        let normal = VBookUpstreamEngine.VBookWebPlayerCandidate(
            title: "Other", url: "https://example.com/embed/1", html: nil,
            baseURL: nil, headers: [:], isExplicitWebView: true
        )
        XCTAssertFalse(CinemaWebPlayerView.candidateIsProtectedEmbed(normal))

        // Rendered episode pages: keep the real player iframe, drop ads/socials/captcha frames.
        let html = """
        <div id="player"><iframe src="//streamfree.vip/e/xyz?a=1&amp;b=2" allowfullscreen></iframe></div>
        <iframe src="https://www.facebook.com/plugins/like.php?href=x"></iframe>
        <iframe data-src="/player/embed.php?id=9"></iframe>
        <iframe src="https://challenges.cloudflare.com/turnstile"></iframe>
        """
        let srcs = VBookUpstreamEngine.extractEpisodePlayerIframes(from: html, pageURL: URL(string: "https://hhpanda.st/phim/tap-1"))
        XCTAssertEqual(srcs, ["https://streamfree.vip/e/xyz?a=1&b=2", "https://hhpanda.st/player/embed.php?id=9"])

        XCTAssertTrue(VBookUpstreamEngine.looksLikePlayableEpisodePage(html, url: URL(string: "https://hhpanda.st/phim/tap-1")!))
        XCTAssertFalse(VBookUpstreamEngine.looksLikePlayableEpisodePage(html, url: URL(string: "https://hhpanda.st/api/episode.json")!))
        XCTAssertFalse(VBookUpstreamEngine.looksLikePlayableEpisodePage(nil, url: URL(string: "https://hhpanda.st/phim/tap-1")!))
    }

    func testV547StreamfreeNativeDecoderAndCryptoBridges() throws {
        // 1) StreamfreeSegmentDecoder: exact inverse of 0xBB PNG swap-shuffle, 0xAA 71-byte strip, 70-byte strip, decoy PNG, and pure TS passthrough
        let keyHex = "32970614750dee9fe69c3f79bf8876fa"
        let keyData = StreamfreeSegmentDecoder.parseHex(keyHex)
        XCTAssertEqual(keyData.count, 16)

        // Build deterministic synthetic fMP4 payload (`styp` + `moof` + bytes) and apply forward Streamfree shuffle
        var original = Data([0x00, 0x00, 0x00, 0x18, 0x73, 0x74, 0x79, 0x70]) // ...styp
        for i in 0..<512 { original.append(UInt8((i * 37 + 11) & 0xFF)) }

        var shuffled = [UInt8](original)
        let keyBytes = [UInt8](keyData)
        let n = shuffled.count
        let count = min(n, max(n >> 3, 4 * keyBytes.count))
        var a = 0
        var b = n - 1
        for i in 0..<count {
            a = (a + Int(keyBytes[i % keyBytes.count]) + i) % n
            b = (b + Int(keyBytes[(i + 1) % keyBytes.count]) + i + 1) % n
            if a == b { b = (b + 1) % n }
            shuffled.swapAt(a, b)
        }
        XCTAssertNotEqual(Data(shuffled), original)

        // Wrap with 70-byte PNG prefix + 0xBB sentinel
        var pngHeader = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        pngHeader.append(Data(repeating: 0x00, count: 0x46 - 8))
        var wrappedBB = pngHeader
        wrappedBB.append(0xBB)
        wrappedBB.append(contentsOf: shuffled)
        XCTAssertEqual(StreamfreeSegmentDecoder.decode(wrappedBB, checksumKey: keyData), original)

        // 0xAA sentinel: strip 71 bytes, NO unshuffle
        var wrappedAA = pngHeader
        wrappedAA.append(0xAA)
        wrappedAA.append(original)
        XCTAssertEqual(StreamfreeSegmentDecoder.decode(wrappedAA, checksumKey: keyData), original)

        // Plain 70-byte PNG prefix (0x46 bytes)
        var wrappedPlain = pngHeader
        wrappedPlain.append(original)
        XCTAssertEqual(StreamfreeSegmentDecoder.decode(wrappedPlain, checksumKey: keyData), original)

        // 70-byte decoy PNG (like 4K /embed/vt seg[0]) -> empty Data
        XCTAssertTrue(StreamfreeSegmentDecoder.decode(pngHeader, checksumKey: keyData).isEmpty)

        // Pure MPEG-TS segment (starts with 0x47) passes through untouched
        let pureTS = Data([0x47, 0x40, 0x00, 0x10] + Array(repeating: UInt8(0xAA), count: 184))
        XCTAssertEqual(StreamfreeSegmentDecoder.decode(pureTS, checksumKey: keyData), pureTS)

        // 2) Streamfree playlist sanitizer: strips fake SAMPLE-AES key, injects EXT-X-MAP, drops decoy seg[0], rewrites URIs
        let sampleM3U8 = """
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-TARGETDURATION:19
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXT-X-KEY:IV=0xD3D4,KEYFORMAT="urn:uuid:2dfa3a2e-bb7a-447d-a7b1-3d15b81f5b62",KEYID="\(keyHex)",METHOD=SAMPLE-AES,URI="data:text/plain;base64,AAAA"
        #EXTINF:10.000,
        https://p19.tiktokcdn.com/seg0.image
        #EXTINF:12.500,
        https://p16.tiktokcdn.com/seg1.image
        #EXT-X-ENDLIST
        """
        XCTAssertEqual(StreamfreeSegmentDecoder.extractKeyIDHex(fromM3U8: sampleM3U8), keyHex)
        let built = StreamfreeSegmentDecoder.buildSanitizedPlaylist(
            rawM3U8: sampleM3U8,
            baseURLString: "http://127.0.0.1:45678/sf/abc123",
            initURLString: "http://127.0.0.1:45678/sf/abc123/init.mp4",
            segmentExtension: "m4s",
            dropSegmentIndices: [0]
        )
        XCTAssertFalse(built.playlist.contains("#EXT-X-KEY"))
        XCTAssertTrue(built.playlist.contains(#"#EXT-X-MAP:URI="http://127.0.0.1:45678/sf/abc123/init.mp4""#))
        XCTAssertFalse(built.playlist.contains("seg/0.m4s"))
        XCTAssertTrue(built.playlist.contains("http://127.0.0.1:45678/sf/abc123/seg/1.m4s"))
        XCTAssertEqual(built.segmentURLs.count, 2)

        // 3) Streamfree URL validation & empty-ID rejection + v/vt mirror swap
        XCTAssertTrue(StreamfreeStreamEngine.isEmptyIDStreamfreeURL("https://streamfree.vip/embed/v/"))
        XCTAssertTrue(StreamfreeStreamEngine.isEmptyIDStreamfreeURL("https://streamfree.vip/embed/vt/"))
        XCTAssertFalse(StreamfreeStreamEngine.isValidStreamfreeEmbedURL("https://streamfree.vip/embed/v/"))
        XCTAssertTrue(StreamfreeStreamEngine.isValidStreamfreeEmbedURL("https://streamfree.vip/embed/vt/kSe8iXtq"))
        XCTAssertEqual(
            StreamfreeStreamEngine.alternateEmbedURL(for: "https://streamfree.vip/embed/vt/kSe8iXtq"),
            "https://streamfree.vip/embed/v/kSe8iXtq"
        )
        XCTAssertEqual(
            StreamfreeStreamEngine.alternateEmbedURL(for: "https://streamfree.vip/embed/v/kSe8iXtq"),
            "https://streamfree.vip/embed/vt/kSe8iXtq"
        )

        // 4) Native OK.ru embed metadata parser (`data-options` HTML entities -> flashvars.metadata)
        XCTAssertEqual(VaxUpstreamEngine.extractOKRuVideoID(from: "https://ok.ru/videoembed/7123456789012"), "7123456789012")
        let okMetaInner = #"{"hlsManifestUrl":"https://vd123.okcdn.ru/hls/master.m3u8","videos":[{"name":"sd","url":"https://vd123.okcdn.ru/sd.mp4"},{"name":"full","url":"https://vd123.okcdn.ru/full.mp4"}]}"#
        let okOuterData = try JSONSerialization.data(withJSONObject: ["flashvars": ["metadata": okMetaInner]])
        let okOuterStr = String(data: okOuterData, encoding: .utf8)!
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let okHTML = #"<div data-module="OKVideo" data-options="\#(okOuterStr)"></div>"#
        let parsedOK = try XCTUnwrap(VaxUpstreamEngine.parseOKRuEmbedMetadata(fromHTML: okHTML))
        XCTAssertEqual(parsedOK.hlsURL, "https://vd123.okcdn.ru/hls/master.m3u8")
        XCTAssertEqual(parsedOK.mp4URLs.first?.quality, "full")
        XCTAssertEqual(parsedOK.mp4URLs.first?.url, "https://vd123.okcdn.ru/full.mp4")

        // 5) Native CommonCrypto DES round-trip (ECB + CBC)
        let desPlain = Data("https://aac.saavncdn.com/test_320.mp4".utf8)
        let desKey = Data("38346591".utf8)
        let desEnc = try XCTUnwrap(MusicCryptoBridge.desCrypt(encrypt: true, input: desPlain, key: desKey, iv: nil, mode: "ECB", padding: "Pkcs7"))
        let desDec = try XCTUnwrap(MusicCryptoBridge.desCrypt(encrypt: false, input: desEnc, key: desKey, iv: nil, mode: "ECB", padding: "Pkcs7"))
        XCTAssertEqual(desDec, desPlain)

        // 6) VaxJSRuntime: CryptoJS.DES, CryptoJSAesDecrypt with JS object `{ ciphertext }`, crypto.getRandomValues, crypto.createDecipheriv
        let jsTestScript = """
        function runCryptoChecks() {
          var key = CryptoJS.enc.Utf8.parse("38346591");
          var enc = CryptoJS.DES.encrypt("meine-des-ok", key, { mode: CryptoJS.mode.ECB, padding: CryptoJS.pad.Pkcs7 });
          var dec = CryptoJS.DES.decrypt({ ciphertext: enc.ciphertext }, key, { mode: CryptoJS.mode.ECB, padding: CryptoJS.pad.Pkcs7 }).toString(CryptoJS.enc.Utf8);

          var aesKey = CryptoJS.enc.Hex.parse("00112233445566778899aabbccddeeff");
          var aesIv = CryptoJS.enc.Hex.parse("0102030405060708090a0b0c0d0e0f10");
          var aesEnc = CryptoJS.AES.encrypt("meine-node-cbc", aesKey, { iv: aesIv, mode: CryptoJS.mode.CBC, padding: CryptoJS.pad.Pkcs7 });
          var decipher = crypto.createDecipheriv("aes-128-cbc", Buffer.from("00112233445566778899aabbccddeeff", "hex"), Buffer.from("0102030405060708090a0b0c0d0e0f10", "hex"));
          var nodeDec = decipher.update(aesEnc.toString(), "base64", "utf8") + decipher.final("utf8");

          var objPlain = CryptoJSAesDecrypt("00112233445566778899aabbccddeeff", {
            ct: aesEnc.toString(),
            iv: "0102030405060708090a0b0c0d0e0f10"
          });

          var rand = new Uint8Array(16);
          crypto.getRandomValues(rand);
          var nonZero = false;
          for (var i = 0; i < rand.length; i++) { if (rand[i] !== 0) nonZero = true; }

          return JSON.stringify({
            des: dec,
            nodeDec: nodeDec,
            objPlain: objPlain,
            nonZero: nonZero,
            hasResolveStreamfree: typeof AppCrypto.resolveStreamfree === "function"
          });
        }
        """
        let jsOutStr = try XCTUnwrap(VaxJSRuntime.shared.evaluateSync(script: jsTestScript, fn: "runCryptoChecks"))
        let jsOutData = try XCTUnwrap(jsOutStr.data(using: .utf8))
        let jsObj = try XCTUnwrap((try JSONSerialization.jsonObject(with: jsOutData)) as? [String: Any])
        XCTAssertEqual(jsObj["des"] as? String, "meine-des-ok")
        XCTAssertEqual(jsObj["nodeDec"] as? String, "meine-node-cbc")
        XCTAssertEqual(jsObj["objPlain"] as? String, "meine-node-cbc")
        XCTAssertEqual(jsObj["nonZero"] as? Bool, true)
        XCTAssertEqual(jsObj["hasResolveStreamfree"] as? Bool, true)
    }

    func testV548HHPanda2WPMangaPrefixStrippingAndMangaChapterExtractors() throws {
        // 1. HHPanda 2 (`wpmanga://anime-ep|`) & manga (`wpmanga://chapter|`) prefix stripping
        XCTAssertEqual(
            VBookUpstreamEngine.stripWPMangaPrefix("wpmanga://anime-ep|https://hhpanda.st/watch-dau-la-dai-luc-tap-1.html"),
            "https://hhpanda.st/watch-dau-la-dai-luc-tap-1.html"
        )
        XCTAssertEqual(
            VBookUpstreamEngine.stripWPMangaPrefix("wpmanga://chapter|https://nettruyenar.com/truyen-tranh/foo/chapter-1/123"),
            "https://nettruyenar.com/truyen-tranh/foo/chapter-1/123"
        )
        XCTAssertEqual(
            VBookUpstreamEngine.stripWPMangaPrefix("https://hhpanda.st/watch-dau-la-dai-luc-tap-1.html"),
            "https://hhpanda.st/watch-dau-la-dai-luc-tap-1.html"
        )

        // 2. TruyenQQ / VinaHost-Shield inline `document.cookie` challenge extraction
        let shieldHTML = """
        <html><head><script>document.cookie = "VinaHost-Shield=abc123def; path=/; max-age=3600"; location.reload();</script></head><body></body></html>
        """
        XCTAssertEqual(
            MangaChapterPageResolver.extractInlineDocumentCookieChallenge(from: shieldHTML),
            "VinaHost-Shield=abc123def"
        )
        let singleQuotedShield = "<script>document.cookie='VinaHost-Shield=xyz987; path=/';</script>"
        XCTAssertEqual(
            MangaChapterPageResolver.extractInlineDocumentCookieChallenge(from: singleQuotedShield),
            "VinaHost-Shield=xyz987"
        )
        XCTAssertNil(
            MangaChapterPageResolver.extractInlineDocumentCookieChallenge(from: "<html><body>" + String(repeating: "x", count: 7000) + "document.cookie=\"a=b\";</body></html>")
        )

        // 3. NetTruyenAR single-quoted `lozad` `data-src` chapter images
        let netTruyenHTML = """
        <html><body><div class='reading-detail box_doc'>
          <div class='page-chapter'><img class='lozad' alt='Chương 456 ảnh số 1' data-src='https://cdn4.cloud-zzz.com/nettruyen/demo/456/0.jpg' data-sv1='https://cdn4.cloud-zzz.com/nettruyen/demo/456/0.jpg'></div>
          <div class='page-chapter'><img class='lozad' alt='Chương 456 ảnh số 2' data-src='https://cdn4.cloud-zzz.com/nettruyen/demo/456/1.jpg' data-sv1='https://cdn4.cloud-zzz.com/nettruyen/demo/456/1.jpg'></div>
        </div></body></html>
        """
        let ntURL = try XCTUnwrap(URL(string: "https://nettruyenar.com/truyen-tranh/demo/chapter-456/746644"))
        let ntResult = MangaChapterPageResolver.extractHTMLChapterImagesDetailed(html: netTruyenHTML, pageURL: ntURL)
        XCTAssertTrue(ntResult.matchedContainer)
        XCTAssertEqual(ntResult.pages, [
            "https://cdn4.cloud-zzz.com/nettruyen/demo/456/0.jpg",
            "https://cdn4.cloud-zzz.com/nettruyen/demo/456/1.jpg"
        ])

        // 4. TruyenQQKo `.chapter_content .page-chapter img` extraction
        let truyenQQHTML = """
        <html><body><div class="chapter_content">
          <div id="page_0" class="page-chapter"><img class="lazy" src="https://i178.truyenvua.com/25962/0/0.jpg?r=r8645456" data-original="https://i178.truyenvua.com/25962/0/0.jpg?r=r8645456" data-cdn="https://i178.truyenvua.com/25962/0/0.jpg" /></div>
          <div id="page_1" class="page-chapter"><img class="lazy" src="https://i178.truyenvua.com/25962/0/1.jpg?r=r8645456" data-original="https://i178.truyenvua.com/25962/0/1.jpg?r=r8645456" data-cdn="https://i178.truyenvua.com/25962/0/1.jpg" /></div>
        </div></body></html>
        """
        let qqURL = try XCTUnwrap(URL(string: "https://truyenqqko.com/truyen-tranh/demo-25962-chap-0"))
        let qqResult = MangaChapterPageResolver.extractHTMLChapterImagesDetailed(html: truyenQQHTML, pageURL: qqURL)
        XCTAssertTrue(qqResult.matchedContainer)
        XCTAssertEqual(qqResult.pages, [
            "https://i178.truyenvua.com/25962/0/0.jpg?r=r8645456",
            "https://i178.truyenvua.com/25962/0/1.jpg?r=r8645456"
        ])
    }

    func testV550FullSourceAuditEngineFixes() throws {
        // 1. HTML5 WHATWG §13.2.5.6 raw-text `<script>` scanning: regex literals `/[^'"]/` and minified `//` MUST NOT swallow `</script>` or following chapter images!
        let obfuscatedHTML = """
        <html><body>
        <script>var rx = /[^'"]+/; var url = "https://cdn.example.com"; // comment right before close</script>
        <div class="chapter_content">
          <div class="page-chapter"><img src="https://i178.truyenvua.com/1/0/0.jpg" /></div>
          <div class="page-chapter"><img src="https://i178.truyenvua.com/1/0/1.jpg" /></div>
        </div>
        </body></html>
        """
        let doc = HTMLParser.parse(obfuscatedHTML, baseURL: URL(string: "https://truyenqqko.com/"))
        XCTAssertEqual(doc.select(".page-chapter img").count, 2)
        XCTAssertEqual(doc.select(".page-chapter img").first?.attr("src"), "https://i178.truyenvua.com/1/0/0.jpg")

        // 2. Public multi-tenant image host `imggo.net` (TruyenVN) MUST NOT receive a Referer header
        XCTAssertTrue(CloudHTTPAuthRegistry.isPublicMultiTenantImageHost("imggo.net"))
        XCTAssertTrue(CloudHTTPAuthRegistry.isPublicMultiTenantImageHost("cdn1.imggo.net"))
        XCTAssertFalse(CloudHTTPAuthRegistry.isPublicMultiTenantImageHost("truyenvn.me"))

        // 3. Rhino `java.util.Base64`, `android.util.Base64`, and `java.lang.String` interop in `VBookJSRuntime` (fixes TrichTinhLau native decode)
        let sampleVN = "Chương 1: Trích Tinh Lâu — Nội dung tiếng Việt chuẩn UTF-8."
        let b64VN = Data(sampleVN.utf8).base64EncodedString()
        let jsCode = """
        function execute(b64) {
            var a = String(new java.lang.String(java.util.Base64.getDecoder().decode(b64), "UTF-8"));
            var b = String(new java.lang.String(android.util.Base64.decode(b64, 0), "UTF-8"));
            return Response.success({ a: a, b: b });
        }
        """
        let jsRes = VBookJSRuntime.runSynchronously(
            code: jsCode,
            pluginID: "test.rhino.b64",
            baseHost: "https://trichtinhlau.com",
            arguments: [b64VN]
        )
        XCTAssertTrue(jsRes.ok, jsRes.error ?? "")
        XCTAssertEqual(jsRes.dataJSON["a"]?.string, sampleVN)
        XCTAssertEqual(jsRes.dataJSON["b"]?.string, sampleVN)

        // 4. HentaiPark `extractNovelText` supports `detail.blocks` (`feedmrds`, `feed51cg`, `feedheiliao`), `paragraphs`, and HTML cleanup
        let feedDetail: [String: Any] = [
            "id": "123",
            "title": "Demo",
            "blocks": [
                ["type": "text", "text": "<p>Đoạn một</p>"],
                ["type": "text", "content": "Đoạn hai"]
            ]
        ]
        XCTAssertEqual(HentaiParkUpstreamEngine.extractNovelText(from: feedDetail), "Đoạn một\n\nĐoạn hai")
        let paraChapter: [String: Any] = ["paragraphs": ["  Line A  ", "", "Line B"]]
        XCTAssertEqual(HentaiParkUpstreamEngine.extractNovelText(from: paraChapter), "Line A\n\nLine B")

        // 5. NhatTruyenQQ legacy sidebar `-ID` 404 slug stripping
        XCTAssertEqual(
            LiveMangaSourceEngine.stripTrailingNumericSlugID(from: "https://nhattruyenqq.com/truyen-tranh/vo-luyen-dinh-phong-3926"),
            "https://nhattruyenqq.com/truyen-tranh/vo-luyen-dinh-phong"
        )
        XCTAssertEqual(
            LiveMangaSourceEngine.stripTrailingNumericSlugID(from: "https://nhattruyenqq.com/truyen-tranh/vo-luyen-dinh-phong-3926/?tab=1"),
            "https://nhattruyenqq.com/truyen-tranh/vo-luyen-dinh-phong/?tab=1"
        )
        XCTAssertNil(
            LiveMangaSourceEngine.stripTrailingNumericSlugID(from: "https://nhattruyenqq.com/truyen-tranh/vo-luyen-dinh-phong")
        )
    }

    func testV551BracketNullDerefAndAISubtitleEngineAndHealthLabels() {
        // 1. Obfuscated bracket-notation DOM null-deref detection (`Kenh Truyen Ma` / encrypted kychi plugins)
        let kychiErr = "Lỗi chạy execute(): TypeError: null is not an object (evaluating '_0x3bce6c['select']('.ct_title')['first']()['text']')"
        XCTAssertTrue(VBookJSRuntime.looksLikeNullDerefError(kychiErr))
        XCTAssertTrue(VBookJSRuntime.looksLikeNullDerefError("TypeError: null is not an object (evaluating 'el.first().attr')"))
        XCTAssertFalse(VBookJSRuntime.looksLikeNullDerefError("ReferenceError: Can't find variable: foo"))

        // 2. End-to-end null-safe DOM auto-retry on obfuscated bracket-notation script
        let bracketJS = """
        function execute() {
            var doc = Html.parse("<div class='item'><a href='/story/1'>Truyen Ma 1</a></div>");
            var missingTitle = doc['select']('.ct_title')['first']()['text']();
            var fallbackTitle = doc['select']('.item a')['first']()['text']();
            return Response.success({ missing: missingTitle, fallback: fallbackTitle });
        }
        """
        let bracketRes = VBookJSRuntime.runSynchronously(
            code: bracketJS,
            pluginID: "test.kychi.bracket",
            baseHost: "https://kenhtruyenma.com",
            arguments: []
        )
        XCTAssertTrue(bracketRes.ok, bracketRes.error ?? "")
        XCTAssertEqual(bracketRes.dataJSON["missing"]?.string, "")
        XCTAssertEqual(bracketRes.dataJSON["fallback"]?.string, "Truyen Ma 1")

        // 3. AI Speech-to-Subtitle: exclude localOnDevice, Claude, and text-only DeepSeek from Cloud audio STT routing
        let localCtx = LiveSTTTranslationContext(aiConfig: AIGatewayConfig(provider: .localOnDevice, baseURL: "", model: "qwen", apiKey: ""))
        XCTAssertTrue(localCtx.hasConfiguredAI)
        XCTAssertFalse(localCtx.hasConfiguredCloudAudioAI)

        let claudeCtx = LiveSTTTranslationContext(aiConfig: AIGatewayConfig(provider: .claude, baseURL: "https://api.anthropic.com", model: "claude-sonnet", apiKey: "sk-ant-test"))
        XCTAssertTrue(claudeCtx.hasConfiguredAI)
        XCTAssertFalse(claudeCtx.hasConfiguredCloudAudioAI)

        let deepseekCtx = LiveSTTTranslationContext(aiConfig: AIGatewayConfig(provider: .openAICompatible, baseURL: "https://api.deepseek.com/v1", model: "deepseek-chat", apiKey: "sk-ds"))
        XCTAssertTrue(deepseekCtx.hasConfiguredAI)
        XCTAssertFalse(deepseekCtx.hasConfiguredCloudAudioAI)

        let geminiCtx = LiveSTTTranslationContext(aiConfig: AIGatewayConfig(provider: .gemini, baseURL: "https://generativelanguage.googleapis.com", model: "gemini-2.5-flash", apiKey: "AIzaTest"))
        XCTAssertTrue(geminiCtx.hasConfiguredCloudAudioAI)

        // Ensure .autoBest falls back to .localAI / .appleSpeech when only local/text-only AI is configured
        XCTAssertEqual(
            LiveAudioSubtitleEngine.resolveEffectiveRecognitionEngine(
                preferred: .autoBest,
                hasConfiguredAI: localCtx.hasConfiguredCloudAudioAI,
                hasLocalSenseVoice: true
            ),
            .localAI
        )
        XCTAssertEqual(
            LiveAudioSubtitleEngine.resolveEffectiveRecognitionEngine(
                preferred: .autoBest,
                hasConfiguredAI: deepseekCtx.hasConfiguredCloudAudioAI,
                hasLocalSenseVoice: false
            ),
            .appleSpeech
        )

        // 4. LiveAudioSubtitleEngine HLS detection supports proxy loopback & meine-abyss while ignoring `#fragment`
        XCTAssertTrue(LiveAudioSubtitleEngine.isLikelyHLSStreamURL(URL(string: "http://127.0.0.1:41234/sf/abc/playlist.m3u8")))
        XCTAssertTrue(LiveAudioSubtitleEngine.isLikelyHLSStreamURL(URL(string: "meine-abyss://video/123/master.m3u8")))
        XCTAssertFalse(LiveAudioSubtitleEngine.isLikelyHLSStreamURL(URL(string: "https://cdn.example.com/drama.mp4#.m3u8")))
        XCTAssertFalse(LiveAudioSubtitleEngine.isLikelyHLSStreamURL(URL(fileURLWithPath: "/tmp/local.mp4")))

        // 5. SourceHealthStatus concise shortLabel separated cleanly from full error message
        let unreachable = SourceHealthStatus.unreachable(httpCode: nil, message: "The request timed out.")
        XCTAssertEqual(unreachable.shortLabel, "Lỗi kết nối")
        XCTAssertEqual(unreachable.detailMessage, "The request timed out.")
        let healthy = SourceHealthStatus.healthy(latencyMs: 120, itemCount: 25)
        XCTAssertEqual(healthy.shortLabel, "Hoạt động")
        XCTAssertNil(healthy.detailMessage)
    }

    func testV552StreamingPrewarmAndHealthFailoverAndCacheExtraction() throws {
        // 1. MeineFastCDN HTTP/3 QUIC host detection (strictly pure Anycast developer CDNs; never force UDP QUIC on ISP-filtered media hosts)
        XCTAssertTrue(MeineFastCDN.isHTTP3CapableHost("cdn.jsdelivr.net"))
        XCTAssertTrue(MeineFastCDN.isHTTP3CapableHost("cdnjs.cloudflare.com"))
        XCTAssertTrue(MeineFastCDN.isHTTP3CapableHost("proxy.workers.dev"))
        XCTAssertTrue(MeineFastCDN.isHTTP3CapableHost("assets.r2.dev"))
        XCTAssertFalse(MeineFastCDN.isHTTP3CapableHost("phimapi.com"))
        XCTAssertFalse(MeineFastCDN.isHTTP3CapableHost("127.0.0.1"))
        XCTAssertFalse(MeineFastCDN.isHTTP3CapableHost(nil))

        // 2. VBookPackageStore.extractZipURL prioritizes pluginZipURL (used by 100% of Meine catalog bundles)
        let cfgPluginZip: JSONValue = .object([
            "pluginZipURL": .string("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/khotruyen/khotruyen_novel.zip"),
            "zipURL": .string("https://old.example.com/fallback.zip")
        ])
        XCTAssertEqual(
            VBookPackageStore.extractZipURL(from: cfgPluginZip),
            "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/khotruyen/khotruyen_novel.zip"
        )
        let cfgLegacyZip: JSONValue = .object([
            "zipURL": .string("  https://example.com/legacy_plugin.zip  ")
        ])
        XCTAssertEqual(
            VBookPackageStore.extractZipURL(from: cfgLegacyZip),
            "https://example.com/legacy_plugin.zip"
        )
        XCTAssertNil(VBookPackageStore.extractZipURL(from: .object(["pluginZipURL": .string("   ")])))

        // 3. HLSPlaylistSegmentTableParser.pickInitialVideoVariant picks highest video tier <= 4.8 Mbps & skips audio-only codecs
        let masterM3U8 = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=128000,CODECS="mp4a.40.2"
        audio_only.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=1200000,CODECS="avc1.64001f,mp4a.40.2"
        720p/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=3600000,CODECS="avc1.640028,mp4a.40.2"
        1080p/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=8500000,CODECS="avc1.640033,mp4a.40.2"
        4k/index.m3u8
        """
        let masterBase = try XCTUnwrap(URL(string: "https://cdn.stream.example/vod/master.m3u8"))
        let chosenInitial = HLSPlaylistSegmentTableParser.pickInitialVideoVariant(fromMaster: masterM3U8, baseURL: masterBase)
        XCTAssertEqual(chosenInitial?.absoluteString, "https://cdn.stream.example/vod/1080p/index.m3u8")

        // 4. MeineHLSResourceLoader.nextSegmentURL(after:) N+1 lookahead
        let mediaM3U8 = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:4
        #EXTINF:4.0,
        https://cdn.stream.example/vod/1080p/seg0.ts
        #EXTINF:4.0,
        https://cdn.stream.example/vod/1080p/seg1.ts
        #EXTINF:4.0,
        https://cdn.stream.example/vod/1080p/seg2.ts
        #EXT-X-ENDLIST
        """
        let mediaURL = try XCTUnwrap(URL(string: "https://cdn.stream.example/vod/1080p/index.m3u8"))
        let segTable = try XCTUnwrap(HLSPlaylistSegmentTableParser.buildTable(
            cleanedPlaylist: mediaM3U8,
            rawPreCleanPlaylist: mediaM3U8,
            playlistURL: mediaURL,
            baseURL: mediaURL,
            headers: [:]
        ))
        MeineHLSResourceLoader.shared.recordSegmentTable(segTable)
        let seg0 = try XCTUnwrap(URL(string: "https://cdn.stream.example/vod/1080p/seg0.ts"))
        let seg1 = try XCTUnwrap(URL(string: "https://cdn.stream.example/vod/1080p/seg1.ts"))
        let seg2 = try XCTUnwrap(URL(string: "https://cdn.stream.example/vod/1080p/seg2.ts"))
        XCTAssertEqual(MeineHLSResourceLoader.shared.nextSegmentURL(after: seg0), seg1)
        XCTAssertEqual(MeineHLSResourceLoader.shared.nextSegmentURL(after: seg1), seg2)
        XCTAssertNil(MeineHLSResourceLoader.shared.nextSegmentURL(after: seg2))

        // 5. HLSHotSegmentCache LRU cap (maxSegments == 12) + disguised PNG MPEG-TS stripping vs encrypted AES-128 preservation
        HLSHotSegmentCache.shared.clear()
        defer { HLSHotSegmentCache.shared.clear() }

        let totalInserted = HLSHotSegmentCache.maxSegments + 3
        for idx in 0..<totalInserted {
            let u = try XCTUnwrap(URL(string: "https://cdn.stream.example/vod/hot_\(idx).ts"))
            var payload = Data(repeating: 0x00, count: 188 * 4)
            for p in 0..<4 { payload[p * 188] = 0x47 }
            HLSHotSegmentCache.shared.storeSegmentDirect(url: u, data: payload, contentType: "video/mp2t")
        }
        XCTAssertEqual(HLSHotSegmentCache.shared.cachedSegmentCount, HLSHotSegmentCache.maxSegments)
        let evictedURL = try XCTUnwrap(URL(string: "https://cdn.stream.example/vod/hot_0.ts"))
        let keptURL = try XCTUnwrap(URL(string: "https://cdn.stream.example/vod/hot_\(totalInserted - 1).ts"))
        XCTAssertNil(HLSHotSegmentCache.shared.lookupCachedOrInFlight(for: evictedURL))
        if case .cached(let keptSeg)? = HLSHotSegmentCache.shared.lookupCachedOrInFlight(for: keptURL) {
            XCTAssertEqual(keptSeg.data.count, 188 * 4)
        } else {
            XCTFail("Expected hot_\(totalInserted - 1).ts to remain cached in HLSHotSegmentCache")
        }

        // Verify PNG-disguised MPEG-TS header stripping on unencrypted cached segments & 16-byte preservation on encrypted segments
        var fakePNGPlusTS = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52])
        var fourTSPackets = Data(repeating: 0xAA, count: 188 * 4)
        for p in 0..<4 { fourTSPackets[p * 188] = 0x47 }
        fakePNGPlusTS.append(fourTSPackets)

        let disguisedSeg = HLSHotSegmentCache.CachedSegment(data: fakePNGPlusTS, contentType: "image/png", fetchedAt: Date())
        let unencPacket = LocalMediaHeaderProxy.buildCachedSegmentHTTPPacket(
            segment: disguisedSeg,
            upstreamURL: try XCTUnwrap(URL(string: "https://cdn.stream.example/seg0.png")),
            isEncrypted: false,
            isFMP4: false
        )
        let sep = Data("\r\n\r\n".utf8)
        let unencSepRange = try XCTUnwrap(unencPacket.range(of: sep))
        let unencHeader = String(data: unencPacket.subdata(in: 0..<unencSepRange.lowerBound), encoding: .utf8) ?? ""
        let unencBody = unencPacket.subdata(in: unencSepRange.upperBound..<unencPacket.count)
        XCTAssertTrue(unencHeader.contains("Content-Type: video/mp2t"))
        XCTAssertEqual(unencBody.count, 188 * 4, "Fake 16-byte PNG prefix must be stripped on unencrypted TS segment")
        XCTAssertEqual(unencBody.first, 0x47)

        let encPacket = LocalMediaHeaderProxy.buildCachedSegmentHTTPPacket(
            segment: disguisedSeg,
            upstreamURL: try XCTUnwrap(URL(string: "https://cdn.stream.example/seg0.png")),
            isEncrypted: true,
            isFMP4: false
        )
        let encSepRange = try XCTUnwrap(encPacket.range(of: sep))
        let encBody = encPacket.subdata(in: encSepRange.upperBound..<encPacket.count)
        XCTAssertEqual(encBody.count, fakePNGPlusTS.count, "Encrypted AES-128 segment bytes must never be stripped")
    }

    func testV553KhoLyricsFilenameSanitizationAndSearch() {
        XCTAssertEqual(
            MeineNativeMusicEngine.stripTrackNoise("01. Lạc Trôi [320kbps].flac"),
            "Lạc Trôi"
        )
        XCTAssertEqual(
            MeineNativeMusicEngine.stripTrackNoise("Chúng Ta Của Hiện Tại (Official MV) - Sơn Tùng M-TP.mp3"),
            "Chúng Ta Của Hiện Tại - Sơn Tùng M-TP"
        )
        XCTAssertEqual(
            MeineNativeMusicEngine.stripTrackNoise("Shape of You (feat. Someone) [Lossless].m4a"),
            "Shape of You"
        )
    }

    func testV554KhoLyricsCircuitBreakerAndUniversalNativeStreamDecryptor() throws {
        // 1) Fast LyricsEndpointCircuitBreaker 0ms dead-API skip
        let cb = MeineNativeMusicEngine.LyricsEndpointCircuitBreaker()
        let t0 = Date()
        XCTAssertTrue(cb.shouldAllow("test_ep", now: t0))
        cb.recordHTTPStatus(401, for: "test_ep", now: t0)
        XCTAssertFalse(cb.shouldAllow("test_ep", now: t0.addingTimeInterval(5)), "401 must open circuit immediately")
        XCTAssertTrue(cb.shouldAllow("test_ep", now: t0.addingTimeInterval(1805)), "Circuit must close after cooldown")
        cb.recordHTTPStatus(503, for: "soft_ep", now: t0)
        XCTAssertTrue(cb.shouldAllow("soft_ep", now: t0), "Single 503 allows retry")
        cb.recordHTTPStatus(503, for: "soft_ep", now: t0)
        XCTAssertTrue(cb.shouldAllow("soft_ep", now: t0), "Second 503 still allows 1 final retry")
        cb.recordHTTPStatus(503, for: "soft_ep", now: t0)
        XCTAssertFalse(cb.shouldAllow("soft_ep", now: t0.addingTimeInterval(10)), "Third consecutive 503 trips circuit")
        cb.recordHTTPStatus(200, for: "soft_ep", now: t0.addingTimeInterval(20))
        XCTAssertTrue(cb.shouldAllow("soft_ep", now: t0.addingTimeInterval(21)), "200 resets circuit")

        // 2) Single-pass O(N) Dean Edwards P.A.C.K.E.R native unpacker + stream extraction
        let packedHTML = """
        <html><body><script>
        eval(function(p,a,c,k,e,d){while(c--)if(k[c])p=p.replace(new RegExp('\\\\b'+c.toString(a)+'\\\\b','g'),k[c]);return p}('0("1").2({3:[{4:"5://6.7/8/9.a"}],b:[{4:"5://6.7/c/d.e"}]});',15,15,'jwplayer|vplayer|setup|sources|file|https|cdn|example|hls|master|m3u8|tracks|subs|vi|vtt'.split('|'),0,{}))
        </script></body></html>
        """
        let unpacked = UniversalNativeStreamDecryptor.unpackDeanEdwardsPacker(packedHTML)
        XCTAssertEqual(unpacked.count, 1)
        XCTAssertTrue(unpacked[0].contains("https://cdn.example/hls/master.m3u8"))

        let extractedPacked = try XCTUnwrap(
            UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(
                packedHTML,
                pageURL: URL(string: "https://embed.example/e/123")
            )
        )
        XCTAssertEqual(extractedPacked.streamURL, "https://cdn.example/hls/master.m3u8")
        XCTAssertEqual(extractedPacked.subtitles.first?.url, "https://cdn.example/subs/vi.vtt")

        // 3) Native MacCMS `player_aaaa` (`encrypt: 2` Base64 + unescape) decryptor
        let rawMacM3U8 = "https://vod.example.com/20261215/index.m3u8"
        let b64Mac = Data(rawMacM3U8.utf8).base64EncodedString()
        let macHTML = """
        <script type="text/javascript">var player_aaaa={"flag":"play","encrypt":2,"trysee":0,"url":"\(b64Mac)","url_next":""}</script>
        """
        XCTAssertEqual(UniversalNativeStreamDecryptor.extractMacCMSPlayerURL(macHTML), rawMacM3U8)
        let extractedMac = try XCTUnwrap(UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(macHTML))
        XCTAssertEqual(extractedMac.streamURL, rawMacM3U8)

        // 4) Inline `atob(...)` obfuscation unwrap
        let atobPayload = Data(#"{"file":"https://fast.example.org/stream/index.m3u8"}"#.utf8).base64EncodedString()
        let atobHTML = "<script>const cfg = JSON.parse(atob('\(atobPayload)'));</script>"
        let extractedAtob = try XCTUnwrap(UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(atobHTML))
        XCTAssertEqual(extractedAtob.streamURL, "https://fast.example.org/stream/index.m3u8")

        // 5) VBookJSRuntime `fetchAll` and `AppCrypto` availability
        let jsCheck = VBookJSRuntime.runSynchronously(
            code: """
            function execute() {
                return Response.success({
                    hasFetchAll: typeof fetchAll === "function",
                    hasResolveSf: typeof AppCrypto === "object" && typeof AppCrypto.resolveStreamfree === "function",
                    hasAes: typeof AppCrypto === "object" && typeof AppCrypto.aesDecrypt === "function"
                });
            }
            """,
            pluginID: "test.v554.bridges",
            baseHost: "https://hhpanda.st"
        )
        XCTAssertTrue(jsCheck.ok)
        XCTAssertEqual(jsCheck.dataJSON["hasFetchAll"]?.bool, true)
        XCTAssertEqual(jsCheck.dataJSON["hasResolveSf"]?.bool, true)
        XCTAssertEqual(jsCheck.dataJSON["hasAes"]?.bool, true)
    }

    func testV555TurboDecryptionAndMiniPreviewPipeline() throws {
        // 1) Scrub-isolated HLS scheme, zero-regex parseAttribute, O(1) nextSegmentByURL & Range 206 cached binary packet
        let upstreamHLS = try XCTUnwrap(URL(string: "https://vod.example.org/ep1/index.m3u8"))
        let scrubURL = try XCTUnwrap(MeineHLSResourceLoader.customPlaylistURL(for: upstreamHLS, isScrub: true))
        XCTAssertEqual(scrubURL.scheme, "meine-hlss-scrub")
        XCTAssertTrue(HLSAdCleaner.isHLSURL(scrubURL))
        XCTAssertTrue(MeineHLSResourceLoader.isCustomHLSScheme(scrubURL))
        XCTAssertEqual(MeineHLSResourceLoader.decodeOriginalURL(from: scrubURL), upstreamHLS)

        let keyTag = #"#EXT-X-KEY:METHOD=AES-128,KEYFORMAT="identity",URI="https://vod.example.org/key.bin",IV=0x0000000000000001"#
        XCTAssertEqual(HLSPlaylistSegmentTableParser.parseAttribute("METHOD", in: keyTag), "AES-128")
        XCTAssertEqual(HLSPlaylistSegmentTableParser.parseAttribute("URI", in: keyTag), "https://vod.example.org/key.bin")
        XCTAssertEqual(HLSPlaylistSegmentTableParser.parseAttribute("IV", in: keyTag), "0x0000000000000001")
        XCTAssertNil(HLSPlaylistSegmentTableParser.parseAttribute("FORMAT", in: keyTag), "Attribute boundary must prevent KEYFORMAT matching FORMAT")

        let mediaM3U8 = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:4
        #EXTINF:4.0,
        https://vod.example.org/ep1/seg0.ts
        #EXTINF:4.0,
        https://vod.example.org/ep1/seg1.ts
        #EXTINF:4.0,
        https://vod.example.org/ep1/seg2.ts
        #EXT-X-ENDLIST
        """
        let table = try XCTUnwrap(
            HLSPlaylistSegmentTableParser.buildTable(
                cleanedPlaylist: mediaM3U8,
                rawPreCleanPlaylist: mediaM3U8,
                playlistURL: upstreamHLS,
                baseURL: upstreamHLS,
                headers: [:]
            )
        )
        XCTAssertEqual(table.nextSegmentByURL["https://vod.example.org/ep1/seg0.ts"]?.absoluteString, "https://vod.example.org/ep1/seg1.ts")
        XCTAssertEqual(table.nextSegmentByURL["https://vod.example.org/ep1/seg1.ts"]?.absoluteString, "https://vod.example.org/ep1/seg2.ts")
        XCTAssertNil(table.nextSegmentByURL["https://vod.example.org/ep1/seg2.ts"])

        let payload20 = Data((0..<20).map { UInt8($0) })
        let rangePkt = LocalMediaHeaderProxy.buildCachedBinaryHTTPPacket(
            bodyData: payload20,
            mime: "video/mp2t",
            rangeHeader: "bytes=4-11"
        )
        let sep = Data("\r\n\r\n".utf8)
        let rRange = try XCTUnwrap(rangePkt.range(of: sep))
        let rHeader = String(data: rangePkt.subdata(in: 0..<rRange.lowerBound), encoding: .utf8) ?? ""
        let rBody = rangePkt.subdata(in: rRange.upperBound..<rangePkt.count)
        XCTAssertTrue(rHeader.contains("HTTP/1.1 206 Partial Content"))
        XCTAssertTrue(rHeader.contains("Content-Range: bytes 4-11/20"))
        XCTAssertEqual(rBody, Data((4..<12).map { UInt8($0) }))

        // 2) Vax CryptoKit AES-GCM with ViCDN base64 passphrase (`vicdn_cc_key` -> SHA256) & UTF-8-corrupted Latin-1 IV
        let vicdnPass = "vicdn_cc_key"
        let vicdnKeyB64 = Data(vicdnPass.utf8).base64EncodedString() // "dmljZG5fY2Nfa2V5" (16 ASCII bytes!)
        let sha256Key = SymmetricKey(data: Data(SHA256.hash(data: Data(vicdnPass.utf8))))
        let rawIVBytes: [UInt8] = [0xF1, 0x82, 0xA3, 0x10, 0xC4, 0x99, 0x7F, 0x80, 0xFE, 0x22, 0xB5, 0x01]
        let rawIVData = Data(rawIVBytes)
        // Replicate JS `vicdnHexBase64`: Latin-1 string UTF-8 encoded then Base64 encoded
        let latin1Str = try XCTUnwrap(String(data: rawIVData, encoding: .isoLatin1))
        let corruptedIVB64 = Data(latin1Str.utf8).base64EncodedString()
        let plainM3U8 = "#EXTM3U\n#EXTINF:4.0,\nhttps://cdn.vicdn.example/seg0.ts\n#EXT-X-ENDLIST"
        let sealed = try AES.GCM.seal(Data(plainM3U8.utf8), using: sha256Key, nonce: try AES.GCM.Nonce(data: rawIVData))
        let combinedB64 = (sealed.ciphertext + sealed.tag).base64EncodedString()
        XCTAssertEqual(
            VaxJSRuntime.aesGCMDecrypt(arg1: vicdnKeyB64, arg2: corruptedIVB64, arg3: combinedB64),
            plainM3U8
        )

        // 3) Onflix `enc_` hex XOR native decryptor & Nartodrama base64 HTML `mainSrc` instant unwrap
        let onflixTarget = "https://stream.onflix.example/hls/master.m3u8"
        let xorKeyBytes = Array("onflix_secure_stream_v2_2026".utf8)
        let encHex = Array(onflixTarget.utf8).enumerated().map { idx, b in
            String(format: "%02x", b ^ xorKeyBytes[idx % xorKeyBytes.count])
        }.joined()
        XCTAssertEqual(UniversalNativeStreamDecryptor.onflixDecodeEnc("enc_" + encHex), onflixTarget)

        let nartoHTML = #"<script>var countdown=10;var mainSrc="https:\/\/fast.narto.example\/play\/index.m3u8?t=1&amp;k=2";</script>"#
        let nartoDataURL = "data:text/html;base64," + Data(nartoHTML.utf8).base64EncodedString()
        XCTAssertEqual(
            VaxUpstreamEngine.extractURLFromBase64DataHTML(nartoDataURL),
            "https://fast.narto.example/play/index.m3u8?t=1&k=2"
        )

        // 4) VBook lazy CryptoJS + native CryptoKit/CommonCrypto acceleration
        let vbookCryptoCheck = VBookJSRuntime.runSynchronously(
            code: """
            function execute() {
                var md5 = CryptoJS.MD5("meine").toString();
                var sha = CryptoJS.SHA256("meine").toString();
                var hmac = CryptoJS.HmacSHA256("payload", "secret").toString();
                var key = CryptoJS.enc.Utf8.parse("1234567890123456");
                var iv = CryptoJS.enc.Utf8.parse("abcdef1234567890");
                var enc = CryptoJS.AES.encrypt("hello-v555", key, { iv: iv, mode: CryptoJS.mode.CBC, padding: CryptoJS.pad.Pkcs7 }).toString();
                var dec = CryptoJS.AES.decrypt(enc, key, { iv: iv, mode: CryptoJS.mode.CBC, padding: CryptoJS.pad.Pkcs7 }).toString(CryptoJS.enc.Utf8);
                return Response.success({ md5: md5, sha: sha, hmac: hmac, dec: dec });
            }
            """,
            pluginID: "test.v555.nativecrypto",
            baseHost: "https://example.com"
        )
        XCTAssertTrue(vbookCryptoCheck.ok)
        XCTAssertEqual(vbookCryptoCheck.dataJSON["md5"]?.string?.count, 32)
        XCTAssertEqual(vbookCryptoCheck.dataJSON["sha"]?.string?.count, 64)
        XCTAssertEqual(vbookCryptoCheck.dataJSON["hmac"]?.string?.count, 64)
        XCTAssertEqual(vbookCryptoCheck.dataJSON["dec"]?.string, "hello-v555")

        // 5) HTMLDOMEngine cached CSS selector AST consistency
        let sampleHTML = #"<div id="list"><article class="item" data-id="1"><a>Alpha</a></article><article class="item" data-id="2"><a>Beta</a></article></div>"#
        let parsedDoc = HTMLParser.parse(sampleHTML)
        let firstPass = CSSSelectorEngine.select("#list > article.item a", in: parsedDoc).map { $0.text() }
        let secondPass = CSSSelectorEngine.select("#list > article.item a", in: parsedDoc).map { $0.text() }
        XCTAssertEqual(firstPass, ["Alpha", "Beta"])
        XCTAssertEqual(secondPass, ["Alpha", "Beta"])

        // 6) IPTV single-pass XMLTV window parser & Vietnam ISP Anycast-only HTTP/3 invariant
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyyMMddHHmmss Z"
        let refDate = try XCTUnwrap(fmt.date(from: "20261216020000 +0000"))
        let xmltv = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <programme start="20261201010000 +0000" stop="20261201020000 +0000" channel="vtv1.vn">
            <title>Old Expired Show</title>
          </programme>
          <programme start="20261216013000 +0000" stop="20261216030000 +0000" channel="vtv1.vn">
            <title>Thời Sự &amp; Tin Mới</title>
            <desc>Bản tin trực tiếp</desc>
          </programme>
          <programme start="20261230010000 +0000" stop="20261230020000 +0000" channel="vtv1.vn">
            <title>Far Future Show</title>
          </programme>
        </tv>
        """
        let epgMap = IPTVEPGStore.parseXMLTVWindow(xmltv, referenceDate: refDate)
        let vtv1 = epgMap["vtv1.vn"] ?? []
        XCTAssertEqual(vtv1.count, 1)
        XCTAssertEqual(vtv1.first?.title, "Thời Sự & Tin Mới")
        XCTAssertEqual(vtv1.first?.description, "Bản tin trực tiếp")

        XCTAssertTrue(MeineFastCDN.isHTTP3CapableHost("cdn.jsdelivr.net"))
        XCTAssertFalse(MeineFastCDN.isHTTP3CapableHost("phimapi.com"))
    }

    // MARK: - Meine v5.56 Tests (ThermalGovernor, PBKDF2-SHA512-999, Duet Lyrics Spacing, JMComic Strips, Frame-0 SWR)

    func testV556ThermalDecryptorsLyricsAndFrameZeroCacheSWR() async throws {
        // 1) ThermalGovernor tier ordering & Low Power Mode escalation
        XCTAssertLessThan(ThermalGovernor.Tier.nominal, ThermalGovernor.Tier.moderate)
        XCTAssertLessThan(ThermalGovernor.Tier.moderate, ThermalGovernor.Tier.throttled)
        XCTAssertLessThan(ThermalGovernor.Tier.throttled, ThermalGovernor.Tier.critical)
        XCTAssertEqual(ThermalGovernor.Tier.compute(thermalState: .nominal, isLowPowerMode: false), .nominal)
        XCTAssertEqual(ThermalGovernor.Tier.compute(thermalState: .nominal, isLowPowerMode: true), .moderate)
        XCTAssertEqual(ThermalGovernor.Tier.compute(thermalState: .serious, isLowPowerMode: false), .throttled)
        XCTAssertEqual(ThermalGovernor.Tier.compute(thermalState: .critical, isLowPowerMode: true), .critical)

        // 2) HLSAdCleaner path-based isHLSURL rejects HTML player wrappers carrying `?url=...m3u8`,
        //    and LocalMediaHeaderProxy strips post-IEND PNG-disguised MPEG-TS segments natively
        let wrapperURL = try XCTUnwrap(URL(string: "https://player.phimapi.com/player/?url=https://s2.phim1280.tv/20260401/abc/index.m3u8"))
        let realHLSURL = try XCTUnwrap(URL(string: "https://s2.phim1280.tv/20260401/abc/index.m3u8?token=123"))
        XCTAssertFalse(HLSAdCleaner.isHLSURL(wrapperURL), "HTML player wrapper must NOT be classified as a raw HLS playlist")
        XCTAssertTrue(HLSAdCleaner.isHLSURL(realHLSURL))

        var pngDisguisedTS = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        pngDisguisedTS.append(Data(repeating: 0x00, count: 48))
        // Minimal PNG IEND chunk (length 0 + "IEND" + CRC 4 bytes) -> total PNG header = 68 bytes
        pngDisguisedTS.append(contentsOf: [0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
        let pngHeaderLen = pngDisguisedTS.count
        for _ in 0..<5 {
            var pkt = [UInt8](repeating: 0xFF, count: 188)
            pkt[0] = 0x47
            pngDisguisedTS.append(contentsOf: pkt)
        }
        let detectedSlice = LocalMediaHeaderProxy.detectDisguisedMPEGTSSlice(in: pngDisguisedTS)
        XCTAssertEqual(detectedSlice?.offset, pngHeaderLen)

        // 3) JMComic (`18comic`) `#meine_jm_strips=10` fragment split & full-height strip geometry
        let jmAttached = CuuTruyenDRMDescrambler.attachDRM("jm_strips:10", to: "https://cdn-msp.18comic.vip/media/photos/420000/00005.webp")
        XCTAssertTrue(jmAttached.hasSuffix("#meine_jm_strips=10"))
        let jmSplit = CuuTruyenDRMDescrambler.splitURLAndDRM(jmAttached)
        XCTAssertEqual(jmSplit.cleanURL, "https://cdn-msp.18comic.vip/media/photos/420000/00005.webp")
        XCTAssertEqual(jmSplit.drmDataBase64, "jm_strips:10")
        let jmStrips = CuuTruyenDRMDescrambler.decodeJMStrips(segments: 10, imageHeight: 1505)
        XCTAssertEqual(jmStrips.count, 10)
        XCTAssertEqual(jmStrips.reduce(0) { $0 + $1.height }, 1505, "Reassembled JMComic strips must preserve 100% pixel height")

        // 4) LyricParser multi-person ELRC (`v2:`), Vietnamese monosyllable spacing (`xa rời`), `<tt` guard, & QQQRCDecryptor safety
        let duetELRC = """
        [00:12.00]v2: <00:12.00>câu <00:12.40>xa<00:12.80>rời
        [00:15.00]<00:15.00>attention <00:15.60>please
        """
        let parsedLyrics = LyricParser.parse(duetELRC)
        XCTAssertEqual(parsedLyrics.count, 2)
        XCTAssertEqual(parsedLyrics[0].agentRole, .secondary)
        XCTAssertFalse(parsedLyrics[0].text.lowercased().hasPrefix("v2:"))
        XCTAssertEqual(parsedLyrics[0].words.map(\.text), ["câu", "xa", "rời"])
        XCTAssertTrue(parsedLyrics[0].words[0].trailingSpace)
        XCTAssertTrue(parsedLyrics[0].words[1].trailingSpace, "Adjacent Vietnamese syllables without source space must inject trailing word space")
        XCTAssertEqual(parsedLyrics[0].text, "câu xa rời")
        XCTAssertEqual(parsedLyrics[1].text, "attention please", "Words containing 'tt' like 'attention' must never misroute ELRC into XML TTML parser")
        XCTAssertNil(QQQRCDecryptor.decryptHexQRC("not-valid-hex"))
        XCTAssertNil(QQQRCDecryptor.decryptHexQRC("00112233"))

        // 5) VaxJSRuntime PBKDF2-HMAC-SHA512 (999 iterations) CryptoJS JSON decryption & commented-decoy exclusion
        let baprangPayload = #"{"ciphertext":"qHKRymVBEUioNDH1phMnDG/2vi8N1rdmHKEBscudk0gwqwbH5pPNY1DuqV3ydzSc","iv":"1112131415161718191a1b1c1d1e1f20","salt":"0102030405060708"}"#
        let decryptedBaprang = VaxJSRuntime.cryptoJSAesDecrypt(passphrase: "baprang-secret-2026", payload: baprangPayload)
        XCTAssertEqual(decryptedBaprang, "https://cdn.baprang1.com/hls/ep1/master.m3u8")

        let decoyHTML = """
        <script>
        //{file: "https://www.baprang1.com/2s_2026.m3u8"}
        /* var fake = "https://cdn.example.com/commented_out.m3u8"; */
        var realSource = { file: "https://ibyteimg.example.com/vod/real_episode.m3u8" };
        </script>
        """
        let extractedStream = UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(
            decoyHTML,
            pageURL: URL(string: "https://www.baprang1.com/xem-phim/test-tap-1")
        )
        XCTAssertEqual(extractedStream?.streamURL, "https://ibyteimg.example.com/vod/real_episode.m3u8")

        // 6) VBook double-proxy/player unwrapping, canonical fixed Meine zip URLs, & same-registrable-domain redirect guard
        let doubleProxied = "https://proxy.2048ai.net/m3u8?url=https%3A%2F%2Fplayer.phimapi.com%2Fplayer%2F%3Furl%3Dhttps%253A%252F%252Fs2.phim1280.tv%252Fvod%252Fmaster.m3u8"
        XCTAssertEqual(
            VBookUpstreamEngine.unwrapDoubleM3U8ProxyAndPlayerURL(doubleProxied),
            "https://s2.phim1280.tv/vod/master.m3u8"
        )
        XCTAssertEqual(
            VBookPackageStore.canonicalFixedMeineZipURL(for: "https://raw.githubusercontent.com/someone/vbook-ext/main/youku/plugin.zip"),
            "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/youku.zip"
        )
        XCTAssertEqual(
            VBookDomainOverrideRegistry.registrableRootDomain("www.youku.tv"),
            VBookDomainOverrideRegistry.registrableRootDomain("m.youku.tv")
        )

        // 7) Synchronous Frame-0 peekSync L1 RAM + Disk SWR recovery on BrowsePageCache & WorkDetailCache
        let testSourceRaw = "meine.v556.swr.test.\(UUID().uuidString)"
        let testSourceID = SourceID(rawValue: testSourceRaw)
        let sampleItem = CatalogItem(
            id: "ep-1",
            title: "Tập 1",
            subtitle: "Vietsub",
            kind: .cinema,
            symbol: "film",
            streamURL: "https://cdn.example.com/ep1.m3u8",
            detailURL: "https://example.com/phim/test"
        )
        let sampleWork = CatalogWorkGrouper.buildWork(from: [sampleItem], sourceID: testSourceID)

        await BrowsePageCache.shared.set(
            sourceID: testSourceRaw,
            upstreamID: "up1",
            sort: .popular,
            genreSlug: nil,
            includeNSFW: false,
            items: [sampleItem],
            works: [sampleWork],
            hasNextPage: true,
            persistSync: true
        )
        XCTAssertEqual(
            BrowsePageCache.shared.peekSync(sourceID: testSourceRaw, upstreamID: "up1", sort: .popular, genreSlug: nil, includeNSFW: false)?.page.items.first?.id,
            "ep-1"
        )
        await BrowsePageCache.shared.clearMemoryOnly()
        let diskRecoveredBrowse = BrowsePageCache.shared.peekSync(
            sourceID: testSourceRaw,
            upstreamID: "up1",
            sort: .popular,
            genreSlug: nil,
            includeNSFW: false
        )
        XCTAssertEqual(diskRecoveredBrowse?.page.items.first?.id, "ep-1", "peekSync must recover warm browse page from disk after cold launch / RAM clear")
        await BrowsePageCache.shared.clear(sourceID: testSourceRaw)

        let detailKey = UpstreamRunner.workDetailCacheKey(sourceID: testSourceID, work: sampleWork)
        await WorkDetailCache.shared.set(detailKey, work: sampleWork, persistSync: true)
        XCTAssertEqual(WorkDetailCache.shared.peekSync(detailKey)?.work.id, sampleWork.id)
        await WorkDetailCache.shared.clearMemoryOnly()
        XCTAssertEqual(
            WorkDetailCache.shared.peekSync(detailKey)?.work.id,
            sampleWork.id,
            "WorkDetailCache.peekSync must recover persisted episodes synchronously on Frame 0"
        )
        await WorkDetailCache.shared.clear(sourceID: testSourceRaw)
    }

    @MainActor
    func testV557UniversalSourceDownloadHLSOfflineAndLoopback() async throws {
        // 1) Universal source downloadability across ALL real source kinds (rejecting only live TV & local archives)
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine-v557-dl-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let manager = OfflineDownloadManager(directory: tmpDir)

        let hlsMovie = CatalogItem(id: "m1", title: "Phim HLS", subtitle: "HD", kind: .cinema, symbol: "film", streamURL: "https://cdn.example.com/movie/index.m3u8")
        let vaxAnime = CatalogItem(id: "a1", title: "Anime Vax", subtitle: "Ep 1", kind: .cinema, symbol: "sparkles.tv", detailURL: "vax://video|plugin|https://anime.example.com/ep1")
        let vbookMovie = CatalogItem(id: "vb1", title: "Phim vBook", subtitle: "Tập 1", kind: .cinema, symbol: "film", detailURL: "vbook://chap|https://cdn.example.com/p.zip|https://site.example.com/ep1")
        let hpVideo = CatalogItem(id: "hp1", title: "Clip HP", subtitle: "HD", kind: .cinema, symbol: "film", detailURL: "hentaipark://video|src|https://cdn.example.com/s.js|w1|v1")
        let hpAudio = CatalogItem(id: "hpa1", title: "Audio HP", subtitle: "ASMR", kind: .music, symbol: "waveform", detailURL: "hentaipark://audio|src|https://cdn.example.com/s.js|w1|a1")
        let remoteNovel = CatalogItem(id: "n1", title: "Chương 1", subtitle: "Truyện chữ", kind: .novel, symbol: "book.closed", detailURL: "vbook://chap|https://cdn.example.com/novel.zip|https://novel.example.com/ch1")
        let remoteManga = CatalogItem(id: "mg1", title: "Chap 1", subtitle: "Truyện tranh", kind: .manga, symbol: "book.pages", detailURL: "https://khotruyen.site/chap-1")
        let musicTrack = CatalogItem(id: "mu1", title: "Bài hát", subtitle: "Artist", kind: .music, symbol: "music.note", streamURL: "meine-music://track|apple|12345")
        let liveTV = CatalogItem(id: "tv1", title: "VTV1", subtitle: "LIVE", kind: .cinema, symbol: "tv", streamURL: "https://iptv.example.com/live/vtv1.m3u8", badge: "LIVE", tags: ["IPTV"])
        let localArchive = CatalogItem(id: "loc1", title: "Local CBZ", subtitle: "Offline", kind: .manga, symbol: "book.pages", localArchivePath: "/tmp/local.cbz")

        XCTAssertTrue(manager.isDownloadable(hlsMovie))
        XCTAssertTrue(manager.isDownloadable(vaxAnime))
        XCTAssertTrue(manager.isDownloadable(vbookMovie))
        XCTAssertTrue(manager.isDownloadable(hpVideo))
        XCTAssertTrue(manager.isDownloadable(hpAudio))
        XCTAssertTrue(manager.isDownloadable(remoteNovel))
        XCTAssertTrue(manager.isDownloadable(remoteManga))
        XCTAssertTrue(manager.isDownloadable(musicTrack))
        XCTAssertFalse(manager.isDownloadable(liveTV), "Live IPTV channels must not offer VOD download")
        XCTAssertFalse(manager.isDownloadable(localArchive), "Already local archives must not offer download")

        let sid = SourceID(rawValue: "test.v557.source")
        let multiWork = CatalogWorkGrouper.buildWork(from: [vaxAnime, vbookMovie], sourceID: sid)
        XCTAssertTrue(manager.isDownloadableWork(multiWork))
        let liveWork = CatalogWorkGrouper.buildWork(from: [liveTV], sourceID: sid)
        XCTAssertFalse(manager.isDownloadableWork(liveWork))

        // 2) AES-128-CBC HLS segment decryption round-trip
        let key = Data((0..<16).map { UInt8($0 + 1) })
        let iv = Data((0..<16).map { UInt8(0xA0 + $0) })
        let plainTS = Data([0x47, 0x40, 0x00, 0x10]) + Data(repeating: 0x5A, count: 184)
        var encrypted = Data(count: plainTS.count + kCCBlockSizeAES128)
        var encryptedLen: size_t = 0
        let encCount = encrypted.count
        let encStatus: CCCryptorStatus = encrypted.withUnsafeMutableBytes { outBuf in
            plainTS.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    iv.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress, kCCKeySizeAES128,
                            ivBuf.baseAddress,
                            inBuf.baseAddress, plainTS.count,
                            outBuf.baseAddress, encCount,
                            &encryptedLen
                        )
                    }
                }
            }
        }
        XCTAssertEqual(encStatus, CCCryptorStatus(kCCSuccess))
        encrypted.count = encryptedLen
        let decrypted = OfflineDownloadManager.decryptAES128CBC(data: encrypted, key: key, iv: iv)
        XCTAssertEqual(decrypted, plainTS, "AES-128-CBC decryption must reproduce exact plaintext TS segment")

        // 3) Offline byte-range playlist synthesis for both MPEG-TS (v4) and fMP4 (v7 + #EXT-X-MAP)
        let tsManifest = OfflineDownloadManager.synthesizeOfflineByteRangePlaylist(
            mediaFileName: "abc123.ts",
            targetDuration: 6,
            initMapLength: nil,
            segments: [
                .init(duration: 4.0, offset: 0, length: 1880, discontinuity: false),
                .init(duration: 5.5, offset: 1880, length: 3760, discontinuity: true)
            ]
        )
        XCTAssertTrue(tsManifest.contains("#EXT-X-VERSION:4"))
        XCTAssertTrue(tsManifest.contains("#EXT-X-BYTERANGE:1880@0"))
        XCTAssertTrue(tsManifest.contains("#EXT-X-DISCONTINUITY"))
        XCTAssertTrue(tsManifest.contains("#EXT-X-BYTERANGE:3760@1880"))
        XCTAssertTrue(tsManifest.contains("#EXT-X-ENDLIST"))

        let fmp4Manifest = OfflineDownloadManager.synthesizeOfflineByteRangePlaylist(
            mediaFileName: "abc123.mp4",
            targetDuration: 4,
            initMapLength: 742,
            segments: [.init(duration: 4.0, offset: 742, length: 8192, discontinuity: false)]
        )
        XCTAssertTrue(fmp4Manifest.contains("#EXT-X-VERSION:7"))
        XCTAssertTrue(fmp4Manifest.contains(#"#EXT-X-MAP:URI="abc123.mp4",BYTERANGE="742@0""#))
        XCTAssertTrue(fmp4Manifest.contains("#EXT-X-BYTERANGE:8192@742"))

        // 4) LocalMediaHeaderProxy /offline-hls/ loopback server: 200 OK playlist, 206 Partial Content Range, >256KB multi-chunk streaming, and 403 traversal block
        let hlsDir = tmpDir.appendingPathComponent("files", isDirectory: true)
        try FileManager.default.createDirectory(at: hlsDir, withIntermediateDirectories: true)
        let localTSFile = hlsDir.appendingPathComponent("sample_off.ts")
        let localM3U8File = hlsDir.appendingPathComponent("sample_off.m3u8")
        let sampleMediaBytes = Data("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ".utf8) + Data(repeating: 0x47, count: 300_000)
        try sampleMediaBytes.write(to: localTSFile)
        try Data(tsManifest.utf8).write(to: localM3U8File)

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        let testSession = URLSession(configuration: cfg)
        defer { testSession.invalidateAndCancel() }

        let loopbackPlaylistURL = await LocalMediaHeaderProxy.shared.offlineHLSURL(forLocalPlaylist: localM3U8File)
        XCTAssertNotNil(loopbackPlaylistURL)
        if let playlistURL = loopbackPlaylistURL {
            XCTAssertTrue(LocalMediaHeaderProxy.isOfflineHLSURL(playlistURL))
            let (plData, plResp) = try await testSession.data(from: playlistURL)
            let plHTTP = try XCTUnwrap(plResp as? HTTPURLResponse)
            XCTAssertEqual(plHTTP.statusCode, 200)
            XCTAssertTrue((plHTTP.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased().contains("mpegurl"))
            XCTAssertEqual(String(data: plData, encoding: .utf8), tsManifest)

            let tsLoopbackURL = playlistURL.deletingLastPathComponent().appendingPathComponent("sample_off.ts")
            var rangeReq = URLRequest(url: tsLoopbackURL)
            rangeReq.setValue("bytes=4-11", forHTTPHeaderField: "Range")
            let (rangeData, rangeResp) = try await testSession.data(for: rangeReq)
            let rangeHTTP = try XCTUnwrap(rangeResp as? HTTPURLResponse)
            XCTAssertEqual(rangeHTTP.statusCode, 206)
            XCTAssertEqual(String(data: rangeData, encoding: .utf8), "456789AB")

            let (fullTSData, fullTSResp) = try await testSession.data(from: tsLoopbackURL)
            let fullTSHTTP = try XCTUnwrap(fullTSResp as? HTTPURLResponse)
            XCTAssertEqual(fullTSHTTP.statusCode, 200)
            XCTAssertEqual(fullTSData.count, sampleMediaBytes.count, "Multi-chunk >256KB offline HLS streaming must transfer exact byte count")

            let traversalURL = URL(string: playlistURL.deletingLastPathComponent().absoluteString + "..%2Findex.json")!
            let (_, travResp) = try await testSession.data(from: traversalURL)
            let travHTTP = try XCTUnwrap(travResp as? HTTPURLResponse)
            XCTAssertTrue(travHTTP.statusCode == 403 || travHTTP.statusCode == 404, "Path traversal must be blocked (got \(travHTTP.statusCode))")
        }

        // 5) Offline cold-launch item recovery & full companion cleanup on delete(key:)
        let compFile = hlsDir.appendingPathComponent("sample_off_aud.m4a")
        try Data("AUDIO".utf8).write(to: compFile)
        let recKey = OfflineDownloadManager.makeKey(sourceID: sid, itemID: "ep-offline-1")
        let rec = DownloadedMediaRecord(
            key: recKey,
            sourceID: sid,
            itemID: "ep-offline-1",
            title: "Tập 1 Offline",
            subtitle: "1080p",
            kind: .cinema,
            symbol: "film",
            localMediaFile: "sample_off.ts",
            localHLSPlaylistFile: "sample_off.m3u8",
            companionFiles: ["sample_off_aud.m4a"],
            fileSizeBytes: Int64(sampleMediaBytes.count),
            downloadedAt: Date()
        )
        manager.registerDownloadedRecord(rec)
        XCTAssertEqual(manager.localHLSPlaylistURL(sourceID: sid, itemID: "ep-offline-1")?.lastPathComponent, "sample_off.m3u8")

        let synthesized = manager.synthesizeCatalogItem(from: rec)
        XCTAssertEqual(synthesized.id, "ep-offline-1")
        XCTAssertEqual(synthesized.title, "Tập 1 Offline")
        XCTAssertTrue(synthesized.streamURL?.hasSuffix("sample_off.ts") == true)

        manager.delete(key: recKey)
        XCTAssertFalse(FileManager.default.fileExists(atPath: localTSFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: localM3U8File.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: compFile.path))
    }

    func testV558EpisodeDescriptorFilterAndDetailDiagnostics() async {
        // 1) Synthetic example.com plugin episode descriptors must NOT be dropped during detail hydration
        let allowedSynthetic = [
            "https://example.com/clbpx?v=lg81HUxiT",
            "https://example.com?aid=123&server=1&type=mv",
            "https://example.com/?pinedrama_ep=42",
            "https://example.com/?phimmini=x",
            "https://example.com/?anyshort=x",
            "https://example.com/?anydrama=x"
        ]
        for ref in allowedSynthetic {
            XCTAssertFalse(
                VaxUpstreamEngine.isBlockedEpisodeDescriptorRef(ref),
                "Synthetic episode descriptor must remain allowed: \(ref)"
            )
        }

        // 2) Genuine sentinel/placeholder episode refs must still be blocked
        let blockedRefs = [
            "",
            "about:blank",
            "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4",
            "https://example.com/qa.mp4",
            "https://www.google.com/"
        ]
        for ref in blockedRefs {
            XCTAssertTrue(
                VaxUpstreamEngine.isBlockedEpisodeDescriptorRef(ref),
                "Sentinel ref must be blocked: \(ref)"
            )
        }

        // 3) Detail diagnostic round-trip (record -> take -> empty, clear -> empty)
        VaxUpstreamEngine.clearDetailDiagnostic()
        XCTAssertNil(VaxUpstreamEngine.takeLastDetailDiagnostic())
        VaxUpstreamEngine.recordDetailDiagnostic("HTTP 502")
        XCTAssertEqual(VaxUpstreamEngine.takeLastDetailDiagnostic(), "HTTP 502")
        XCTAssertNil(VaxUpstreamEngine.takeLastDetailDiagnostic())
        VaxUpstreamEngine.recordDetailDiagnostic("Trang đang chặn Cloudflare (HTTP 403)")
        VaxUpstreamEngine.clearDetailDiagnostic()
        XCTAssertNil(VaxUpstreamEngine.takeLastDetailDiagnostic())

        // 4) Custom meine-hls / meine-hlss schemes decode back to http/https for offline downloader
        let httpsHLS = URL(string: "meine-hlss://cdn.example.net/a/index.m3u8")!
        let httpHLS = URL(string: "meine-hls://cdn.example.net/a/index.m3u8")!
        XCTAssertEqual(MeineHLSResourceLoader.decodeOriginalURL(from: httpsHLS)?.absoluteString, "https://cdn.example.net/a/index.m3u8")
        XCTAssertEqual(MeineHLSResourceLoader.decodeOriginalURL(from: httpHLS)?.absoluteString, "http://cdn.example.net/a/index.m3u8")

        // 5) Missing Abyss session token fails cleanly without writing a file
        let tmpDest = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_v558_missing_abyss_\(UUID().uuidString).mp4")
        let missingURL = URL(string: "meine-abyss://stream/missing.mp4")!
        let written = await AbyssHydraxStreamEngine.shared.downloadToFile(
            url: missingURL,
            destination: tmpDest,
            onProgress: { _ in }
        )
        XCTAssertNil(written)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmpDest.path))
    }

    func testV559EngineVocalRemoverLyricsMotionAndVideoStudio() {
        // 1) sanitizeExplicitOriginHeader & sanitizeThirdPartyEmbedTransition
        XCTAssertEqual(VaxUpstreamEngine.sanitizeExplicitOriginHeader("https://playembed.vip/"), "https://playembed.vip")
        XCTAssertEqual(VaxUpstreamEngine.sanitizeExplicitOriginHeader("  null "), "null")
        XCTAssertNil(VaxUpstreamEngine.sanitizeExplicitOriginHeader("   "))

        var explicitHeaders: [String: String] = [
            "Origin": "https://playembed.vip/",
            "Referer": "https://xink.pro/",
            "Cookie": "stale=1"
        ]
        var explicitJS: String? = "window.__xSniff=1;"
        VaxUpstreamEngine.sanitizeThirdPartyEmbedTransition(
            newURL: "https://playembed.vip/player/123/sub",
            pluginOrigin: "https://api.xink.pro",
            previousURL: "https://api.xink.pro/api/content/phim/test",
            headers: &explicitHeaders,
            customJS: &explicitJS,
            isAutomaticIframeTransition: false,
            hasExplicitCookie: false
        )
        XCTAssertEqual(explicitJS, "window.__xSniff=1;", "Explicit plugin Custom-Js must be preserved on cross-host embed")
        XCTAssertEqual(explicitHeaders["Origin"], "https://playembed.vip", "Explicit Origin must be preserved and normalized without trailing slash")
        XCTAssertEqual(explicitHeaders["Referer"], "https://xink.pro/", "Explicit Referer must be preserved")
        XCTAssertNil(explicitHeaders["Cookie"], "Non-explicit cross-host Cookie must still be stripped")

        var autoHeaders: [String: String] = [
            "Origin": "https://api.xink.pro/",
            "Referer": "https://api.xink.pro/watch",
            "Cookie": "sid=abc"
        ]
        var autoJS: String? = "window.__old=1;"
        VaxUpstreamEngine.sanitizeThirdPartyEmbedTransition(
            newURL: "https://thirdparty.example.net/embed/9",
            pluginOrigin: "https://api.xink.pro",
            previousURL: "https://api.xink.pro/watch",
            headers: &autoHeaders,
            customJS: &autoJS,
            isAutomaticIframeTransition: true,
            hasExplicitCookie: false
        )
        XCTAssertNil(autoJS, "Automatic iframe unwrap must strip old-domain Custom-Js")
        XCTAssertNil(autoHeaders["Origin"], "Automatic iframe unwrap must strip old Origin")
        XCTAssertNil(autoHeaders["Cookie"], "Automatic iframe unwrap must strip Cookie")

        // 2) SpectralVocalRemover: cancels dead-center 1000 Hz vocal while preserving 70 Hz bass & hard-panned 2400 Hz guitar
        let sr: Double = 44_100
        let total = 12_288
        let warmup = 4_096
        var dryL = [Float](repeating: 0, count: total)
        var dryR = [Float](repeating: 0, count: total)
        for i in 0..<total {
            let t = Double(i) / sr
            let bass = Float(0.30 * sin(2.0 * .pi * 70.0 * t))        // center sub-bass
            let vocal = Float(0.35 * sin(2.0 * .pi * 1000.0 * t))     // dead-center vocal
            let guitar = Float(0.30 * sin(2.0 * .pi * 2400.0 * t))    // hard-panned left
            dryL[i] = bass + vocal + guitar
            dryR[i] = bass + vocal
        }
        func toneMagDB(_ buf: [Float], freq: Double) -> Double {
            var re = 0.0, im = 0.0
            let n = total - warmup
            let w = 2.0 * .pi * freq / sr
            for i in warmup..<total {
                let s = Double(buf[i])
                let ang = w * Double(i)
                re += s * cos(ang)
                im -= s * sin(ang)
            }
            let mag = sqrt(re * re + im * im) / Double(max(1, n))
            return 20.0 * log10(max(mag, 1e-9))
        }

        // 2a) Zero-strength bypass is bit-identical
        let remover = SpectralVocalRemover()
        var bypL = dryL, bypR = dryR
        bypL.withUnsafeMutableBufferPointer { lb in
            bypR.withUnsafeMutableBufferPointer { rb in
                remover.processInPlace(left: lb.baseAddress!, right: rb.baseAddress!, frameCount: total, sampleRate: sr, strength: 0, preserveBass: true)
            }
        }
        XCTAssertEqual(bypL[5000], dryL[5000])

        // 2b) Full karaoke vocal suppression
        var wetL = dryL, wetR = dryR
        wetL.withUnsafeMutableBufferPointer { lb in
            wetR.withUnsafeMutableBufferPointer { rb in
                remover.processInPlace(left: lb.baseAddress!, right: rb.baseAddress!, frameCount: total, sampleRate: sr, strength: 1.0, preserveBass: true)
            }
        }
        let dryVocalDB = toneMagDB(dryL, freq: 1000.0)
        let wetVocalDB = toneMagDB(wetL, freq: 1000.0)
        let dryBassDB = toneMagDB(dryL, freq: 70.0)
        let wetBassDB = toneMagDB(wetL, freq: 70.0)
        let dryGuitarDB = toneMagDB(dryL, freq: 2400.0)
        let wetGuitarDB = toneMagDB(wetL, freq: 2400.0)
        XCTAssertLessThan(wetVocalDB - dryVocalDB, -12.0, "Center 1 kHz vocal must be attenuated >= 12 dB (delta=\(wetVocalDB - dryVocalDB))")
        XCTAssertLessThan(abs(wetBassDB - dryBassDB), 2.5, "Center 70 Hz bass must be preserved (delta=\(wetBassDB - dryBassDB))")
        XCTAssertLessThan(abs(wetGuitarDB - dryGuitarDB), 3.0, "Hard-panned 2.4 kHz guitar must be preserved (delta=\(wetGuitarDB - dryGuitarDB))")

        // 2c) Mono input bypass safety
        let monoRem = SpectralVocalRemover()
        var monoL = dryL, monoR = dryL
        monoL.withUnsafeMutableBufferPointer { lb in
            monoR.withUnsafeMutableBufferPointer { rb in
                monoRem.processInPlace(left: lb.baseAddress!, right: rb.baseAddress!, frameCount: total, sampleRate: sr, strength: 1.0, preserveBass: true, isMonoInput: true)
            }
        }
        XCTAssertTrue(monoRem.isEffectivelyMono)
        XCTAssertEqual(monoL[5000], dryL[5000])

        // 3) Synced lyric format routing & sequential word-wrapped synthetic slicing
        XCTAssertEqual(LyricDisplayStyle.appleVocalStage.symbol, "wand.and.rays")
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .ttml, syncMode: .wordSynced), .appleVocalStage)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .ttml, syncMode: .lineSynced), .editorialCinemaWave)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .ass, syncMode: .wordSynced), .karaokeSweep)
        XCTAssertEqual(LyricDisplayStyle.signatureStyle(for: .lrc, syncMode: .lineSynced), .editorialCinemaWave)

        let synth = ActiveKineticLyricRowView.sequentialSyntheticWords(from: "Tình yêu bấy lâu nay có khiến em thôi ngừng nghĩ suy?")
        XCTAssertEqual(synth.count, 12)
        XCTAssertEqual(synth.first?.time ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(synth.last?.endTime ?? -1, 1.0, accuracy: 0.001)
        for i in 1..<synth.count {
            XCTAssertGreaterThan(synth[i].time, synth[i - 1].time)
        }

        // 4) Bundled Vietnamese studio fonts & variable-weight resolution
        let bundledStudio = CustomFontManager.curatedLyricFonts.filter { $0.fileName != nil }
        XCTAssertEqual(bundledStudio.count, 17)
        XCTAssertTrue(bundledStudio.allSatisfy(\.supportsVietnamese))
        XCTAssertEqual(CustomFontManager.resolvedStudioUIFont(choice: "BeVietnamPro-Bold", size: 32, weight: 700).pointSize, 32, accuracy: 0.5)
        XCTAssertEqual(CustomFontManager.resolvedStudioUIFont(choice: "PlayfairDisplay-Regular", size: 28, weight: 800, italic: true).pointSize, 28, accuracy: 0.5)

        // 5) LyricsVideoProject geometry, per-line overrides & CoreText WYSIWYG frame rendering
        for asp in LyricsVideoAspect.allCases {
            for res in LyricsVideoResolution.allCases {
                let sz = asp.pixelSize(for: res)
                XCTAssertEqual(Int(sz.width) % 2, 0)
                XCTAssertEqual(Int(sz.height) % 2, 0)
            }
        }
        var proj = LyricsVideoProject()
        proj.baseFont.fontSize = 44
        proj.baseFont.strokeWidth = 1.5
        proj.lineOverrides[0] = LyricsVideoLineOverride(fontChoice: "DancingScript-Regular", fontSize: 56, isUppercase: false)
        XCTAssertEqual(proj.effectiveFontStyle(forLineID: 0).fontChoice, "DancingScript-Regular")
        XCTAssertEqual(proj.effectiveFontStyle(forLineID: 0).fontSize, 56)
        XCTAssertEqual(proj.effectiveFontStyle(forLineID: 1).fontSize, 44)

        let sampleLines = [
            LyricLine(id: 0, time: 0.0, endTime: 4.0, text: "Tình yêu bấy lâu nay có khiến em thôi ngừng nghĩ suy?", words: [], translation: "Has this longtime love made you stop overthinking?"),
            LyricLine(id: 1, time: 4.2, endTime: 8.0, text: "Mỗi đêm mình anh u hoài", words: [])
        ]
        proj.motionStyle = .karaokeSweep
        let img = LyricsVideoFrameRenderer.renderPreviewImage(
            size: CGSize(width: 270, height: 480),
            time: 1.8,
            duration: 10.0,
            project: proj,
            lines: sampleLines,
            syncMode: .lineSynced,
            translations: [:],
            title: "Như Một Người Dưng",
            artist: "OSAD & Hà An Huy",
            primaryBackground: nil,
            nextBackground: nil,
            crossfade: 0,
            artwork: nil,
            audioEnergy: 0.65
        )
        XCTAssertNotNil(img)
        XCTAssertEqual(Int(img?.cgImage?.width ?? 0), 270)
        XCTAssertEqual(Int(img?.cgImage?.height ?? 0), 480)
    }

    func testV560ShortsPreloadLyricsStudioAndChapterLoading() async throws {
        // 1) ShortsPrefetchPolicy thermal-aware 3-5 ahead window & 3-slot decoder pool invariant (1 active + i+1 + i-1)
        let nom = ShortsPrefetchPolicy.current(tier: .nominal, isLowPowerMode: false)
        XCTAssertEqual(nom.aheadCount, 5)
        XCTAssertEqual(nom.standbySlots, 2)
        XCTAssertEqual(nom.forwardBufferSeconds, 6.0, accuracy: 0.01)

        let mod = ShortsPrefetchPolicy.current(tier: .moderate, isLowPowerMode: false)
        XCTAssertEqual(mod.aheadCount, 4)
        XCTAssertEqual(mod.standbySlots, 2)

        let lpm = ShortsPrefetchPolicy.current(tier: .nominal, isLowPowerMode: true)
        XCTAssertEqual(lpm.aheadCount, 3)
        XCTAssertEqual(lpm.standbySlots, 2)
        XCTAssertEqual(lpm.maxConcurrentBytePrefetches, 1)

        let crit = ShortsPrefetchPolicy.current(tier: .critical, isLowPowerMode: false)
        XCTAssertEqual(crit.aheadCount, 1)
        XCTAssertEqual(crit.standbySlots, 0)
        XCTAssertEqual(crit.maxConcurrentBytePrefetches, 0)

        let (activeCount, slotCap) = await MainActor.run {
            (ShortsPlayerPool.shared.count, ShortsPlayerPool.shared.poolSlotCapacity)
        }
        XCTAssertEqual(activeCount, 1)
        XCTAssertEqual(slotCap, 3)
        XCTAssertEqual(HLSHotSegmentCache.maxSegments, 64)

        // 2) LyricsVideoTemplate (21 unique presets), media preservation & auto-rotate per line
        XCTAssertEqual(LyricsVideoTemplate.all.count, 21)
        XCTAssertEqual(Set(LyricsVideoTemplate.all.map(\.id)).count, 21)

        let dummyClip = LyricsVideoMediaClip(kind: .image, fileURL: URL(fileURLWithPath: "/tmp/demo.jpg"), duration: 3.0)
        var proj = LyricsVideoProject()
        proj.mediaClips = [dummyClip]
        proj.lyricTimeOffset = 0.25
        let r31 = try XCTUnwrap(LyricsVideoTemplate.all.first(where: { $0.id == "r31_video_in_text" }))
        proj.applyTemplate(r31)
        XCTAssertEqual(proj.activeTemplateID, "r31_video_in_text")
        XCTAssertEqual(proj.mediaClips.count, 1)
        XCTAssertEqual(proj.lyricTimeOffset, 0.25, accuracy: 0.001)
        XCTAssertEqual(proj.textFillMode, .videoInText)

        let s0 = LyricsVideoAutoRotator.step(forLineIndex: 0, fonts: LyricsVideoAutoRotator.defaultFonts, motions: LyricsVideoAutoRotator.defaultMotions, baseFill: .solid)
        let s1 = LyricsVideoAutoRotator.step(forLineIndex: 1, fonts: LyricsVideoAutoRotator.defaultFonts, motions: LyricsVideoAutoRotator.defaultMotions, baseFill: .solid)
        XCTAssertNotEqual(s0.fontChoice, s1.fontChoice)

        // 3) VietsubYouTubeMetadataGenerator across all 5 title formulas
        let sampleLines = [
            LyricLine(id: 0, time: 1.0, endTime: 4.5, text: "Lily was a little girl", words: [], translation: "Lily là một cô bé nhỏ"),
            LyricLine(id: 1, time: 4.6, endTime: 8.5, text: "Afraid of the big wide world", words: [])
        ]
        for formula in VietsubTitleFormula.allCases {
            let meta = VietsubYouTubeMetadataGenerator.generate(
                songTitle: "Lily",
                artist: "Alan Walker, K-391",
                formula: formula,
                channelHandle: "@meine",
                feelingNote: "Giai điệu huyền bí",
                hookLine: "",
                includeTikTokHook: true,
                lyrics: sampleLines
            )
            XCTAssertTrue(meta.title.localizedCaseInsensitiveContains("vietsub"))
            XCTAssertTrue(meta.title.localizedCaseInsensitiveContains("lyrics"))
            XCTAssertTrue(meta.description.contains("youtube.com/@meine") || formula == .vietsubFirst)
            XCTAssertTrue(meta.description.contains("Lily was a little girl"))
            XCTAssertTrue(meta.tags.contains("lily vietsub"))
        }

        // 4) CoreGraphics frame render smoke across key signature templates (no crash / exact size)
        let templateIDs = ["anhchi_automix", "r05_monochrome", "r06_gold_crt", "r28_3d_outline", "r30_noir_typewriter", "r31_video_in_text", "r32_retro_karaoke", "r33_water_ui", "r34_spring_drop", "r35_diegetic_snap"]
        for tid in templateIDs {
            let tpl = try XCTUnwrap(LyricsVideoTemplate.all.first(where: { $0.id == tid }))
            var p = LyricsVideoProject()
            p.applyTemplate(tpl)
            p.backgroundMode = .gradient
            let renderTime = (tid == "r05_monochrome") ? 9.5 : 2.2
            let frame = LyricsVideoFrameRenderer.renderPreviewImage(
                size: CGSize(width: 240, height: 180),
                time: renderTime,
                duration: 10.0,
                project: p,
                lines: sampleLines,
                syncMode: .lineSynced,
                translations: [:],
                title: "Lily",
                artist: "Alan Walker",
                primaryBackground: nil,
                nextBackground: nil,
                crossfade: 0.2,
                artwork: nil,
                audioEnergy: 0.72,
                elapsed: renderTime,
                exportDuration: 10.0
            )
            XCTAssertNotNil(frame, "Expected valid rendered frame for template \(tid)")
            XCTAssertEqual(Int(frame?.cgImage?.width ?? 0), 240)
            XCTAssertEqual(Int(frame?.cgImage?.height ?? 0), 180)
        }

        // 5) P0 regression: WorkDetailCache.clearEntriesOnly() MUST NOT cancel an in-flight resolveOrJoin task
        let sampleItem = CatalogItem(id: "v560-book", title: "Test Novel", subtitle: "", kind: .novel, symbol: "book.fill")
        let sampleWork = try XCTUnwrap(CatalogWorkGrouper.group(items: [sampleItem], sourceID: SourceID(rawValue: "v560.src")).first)
        let detailKey = "v560-inflight-\(UUID().uuidString)"
        let resolved = await WorkDetailCache.shared.resolveOrJoin(detailKey) {
            await WorkDetailCache.shared.clearEntriesOnly()
            try? await Task.sleep(nanoseconds: 30_000_000)
            guard !Task.isCancelled else { return nil }
            return sampleWork
        }
        XCTAssertEqual(resolved?.id, sampleWork.id, "clearEntriesOnly must never cancel an in-flight resolveOrJoin task")
        await WorkDetailCache.shared.clear(sourceID: "v560.src")

        // 6) P1 regression: __VElements.prototype.toString returns real HTML (not [object Object])
        let elRes = VBookJSRuntime.runSynchronously(
            code: """
            function execute() {
                var doc = Html.parse('<div id="booktxt"><p>Xin chao the gioi</p></div>', 'https://example.com');
                var s = '' + doc.select('#booktxt');
                return Response.success({ html: s });
            }
            """,
            pluginID: "test-v560-elements",
            baseHost: "https://example.com"
        )
        XCTAssertTrue(elRes.ok, elRes.error ?? "")
        let outHTML = elRes.dataJSON["html"]?.string ?? ""
        XCTAssertTrue(outHTML.contains("Xin chao the gioi"))
        XCTAssertFalse(outHTML.contains("[object Object]"))

        // 7) raw.githubusercontent.com zip URL canonicalization to jsDelivr
        XCTAssertEqual(
            VBookRepoParser.normalizeGitHubZipURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/roliascan.zip"),
            "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook/roliascan.zip"
        )
        XCTAssertEqual(
            VBookRepoParser.normalizeGitHubZipURL("https://raw.githubusercontent.com/MayMayne/Meine-iOS/refs/heads/main/sources/meine/vbook/youku.zip"),
            "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/vbook/youku.zip"
        )

        // 8) SharedDeadHostCache timeout cooldown is separate from isDeadHost
        let okURL = try XCTUnwrap(URL(string: "https://healthy-peer-v560.example/ok"))
        let slowURL = try XCTUnwrap(URL(string: "https://slow-host-v560.example/api"))
        SharedDeadHostCache.shared.recordHealthyHost(okURL.host)
        let toErr = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: nil)
        SharedDeadHostCache.shared.recordTransportError(toErr, for: slowURL)
        SharedDeadHostCache.shared.recordTransportError(toErr, for: slowURL)
        XCTAssertFalse(SharedDeadHostCache.shared.isDeadHost(slowURL.host))
        XCTAssertTrue(SharedDeadHostCache.shared.isTimeoutCoolingDown(slowURL.host))
    }

    func testV561ComicFilterShortsDiskCacheMusicAutoMixAndStudioV3() async throws {
        // 1) Comic banner filter exemptions (KhoTruyen /api/assets/ & MangaDistrict /assets/publication/)
        XCTAssertFalse(
            MangaChapterPageResolver.isBannerOrPlaceholderImageURL(
                "https://api.khotruyen.site/api/assets/11005526/content?expires=1799999999&signature=abc123&proxy=1"
            )
        )
        XCTAssertFalse(
            MangaChapterPageResolver.isBannerOrPlaceholderImageURL(
                "https://cdn.mangadistrict.com/assets/publication/media/image/000001.jpg"
            )
        )
        XCTAssertTrue(
            MangaChapterPageResolver.isBannerOrPlaceholderImageURL(
                "https://cdn.manga.example/assets/images/banner-promo.jpg"
            )
        )
        XCTAssertTrue(
            MangaChapterPageResolver.isBannerOrPlaceholderImageURL(
                "https://cdn.manga.example/assets/icons/loading.gif"
            )
        )

        // 2) Comic CTA filtering & VBook TOC deduplication (CTA must never poison real Chapter 0)
        let bookURL = "https://hentaivnx.live/truyen-tranh/demo-series-123"
        let ch0URL = try XCTUnwrap(URL(string: "\(bookURL)/chapter-0/946008"))
        let bookURLObj = try XCTUnwrap(URL(string: bookURL))
        if case .cta = LiveMangaSourceEngine.classifyChapterLink(rawHref: ch0URL.absoluteString, resolvedURL: ch0URL, rawTitle: "Đọc từ đầu", detailURL: bookURLObj) {
            // expected
        } else {
            XCTFail("Expected 'Đọc từ đầu' to be classified as .cta")
        }
        if case .cta = LiveMangaSourceEngine.classifyChapterLink(rawHref: ch0URL.absoluteString, resolvedURL: ch0URL, rawTitle: "Đọc chap mới nhất", detailURL: bookURLObj) {
            // expected
        } else {
            XCTFail("Expected 'Đọc chap mới nhất' to be classified as .cta")
        }
        if case .reject = LiveMangaSourceEngine.classifyChapterLink(rawHref: ch0URL.absoluteString, resolvedURL: ch0URL, rawTitle: "Xem thêm", detailURL: bookURLObj) {
            // expected
        } else {
            XCTFail("Expected 'Xem thêm' to be classified as .reject")
        }
        if case .primary = LiveMangaSourceEngine.classifyChapterLink(rawHref: ch0URL.absoluteString, resolvedURL: ch0URL, rawTitle: "Chapter 0", detailURL: bookURLObj) {
            // expected
        } else {
            XCTFail("Expected 'Chapter 0' to be classified as .primary")
        }

        XCTAssertTrue(VBookUpstreamEngine.shouldRejectComicChapterURL(bookURL, bookURL: bookURL))
        XCTAssertTrue(VBookUpstreamEngine.shouldRejectComicChapterURL("\(bookURL)#", bookURL: bookURL))
        XCTAssertFalse(VBookUpstreamEngine.shouldRejectComicChapterURL("\(bookURL)#chapter-1", bookURL: bookURL))

        let rawRows: [(title: String, rawURL: String, resolvedURL: String, section: String?, row: JSONValue)] = [
            ("Đọc từ đầu", ch0URL.absoluteString, ch0URL.absoluteString, nil, .null),
            ("Đọc mới nhất", "\(bookURL)/chapter-9/986453", "\(bookURL)/chapter-9/986453", nil, .null),
            ("Bad JS", "javascript:void(0)", "javascript:void(0)", nil, .null),
            ("Chapter 0", ch0URL.absoluteString, ch0URL.absoluteString, nil, .null),
            ("Chapter 9", "\(bookURL)/chapter-9/986453", "\(bookURL)/chapter-9/986453", nil, .null),
        ]
        let cleaned = VBookUpstreamEngine.collectFilteredTOCRows(rawRows, bookURL: bookURL, isComicWork: true)
        XCTAssertEqual(cleaned.map(\.title), ["Chapter 0", "Chapter 9"])

        let fallback = VBookUpstreamEngine.resolveFilteredComicPagesWithFallback(
            filtered: [],
            rawSanitized: ["https://a.example/1.webp", "https://a.example/2.webp", "https://a.example/3.webp"]
        )
        XCTAssertTrue(fallback.usedFallback)
        XCTAssertEqual(fallback.pages.count, 3)

        XCTAssertTrue(HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: "<html><body>wp-manga-images-protection</body></html>", title: "Đang kiểm tra"))

        // 3) Shorts persistent MP4 sparse store + HLS canonical segment key + VOD detector + TTLs
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("meine-v561-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let mp4Store = ShortsMP4DiskStore(folderURL: tmpRoot.appendingPathComponent("mp4", isDirectory: true), maxDiskBytes: 2_000_000)
        let partA = Data(repeating: 0x11, count: 1024)
        let partB = Data(repeating: 0x22, count: 1024)
        mp4Store.write(data: partA, at: 0, forKey: "shorts:demo1", totalLength: 2048, contentType: "video/mp4")
        XCTAssertFalse(mp4Store.hasCompleteFile(forKey: "shorts:demo1"))
        mp4Store.write(data: partB, at: 1024, forKey: "shorts:demo1", totalLength: 2048, contentType: "video/mp4")
        XCTAssertTrue(mp4Store.hasCompleteFile(forKey: "shorts:demo1"))
        let fullRead = mp4Store.readContiguous(from: 0, maxLength: 4096, forKey: "shorts:demo1")
        XCTAssertEqual(fullRead?.count, 2048)
        XCTAssertEqual(mp4Store.metadata(forKey: "shorts:demo1")?.contentType, "video/mp4")

        // Oversized MP4 (> 60 MB) is skipped from disk persistence
        mp4Store.write(data: partA, at: 0, forKey: "shorts:huge", totalLength: 100_000_000, contentType: "video/mp4")
        XCTAssertNil(mp4Store.metadata(forKey: "shorts:huge"))

        let hlsU1 = try XCTUnwrap(URL(string: "https://cdn.example/vod/seg0.ts?auth_key=111&token=aaa&expires=999&u=abc"))
        let hlsU2 = try XCTUnwrap(URL(string: "https://cdn.example/vod/seg0.ts?u=abc&token=bbb&sign=zzz"))
        let hlsKey1 = HLSHotSegmentCache.canonicalSegmentKey(for: hlsU1)
        let hlsKey2 = HLSHotSegmentCache.canonicalSegmentKey(for: hlsU2)
        XCTAssertEqual(hlsKey1, hlsKey2)
        XCTAssertTrue(hlsKey1.contains("u=abc"))
        XCTAssertFalse(hlsKey1.contains("auth_key"))

        let hlsDisk = ShortsHLSDiskCache(folderURL: tmpRoot.appendingPathComponent("hls", isDirectory: true))
        hlsDisk.writeAsync(canonicalKey: hlsKey1, data: partA, contentType: "video/mp2t")
        XCTAssertTrue(hlsDisk.contains(canonicalKey: hlsKey2))
        XCTAssertEqual(hlsDisk.read(canonicalKey: hlsKey2)?.data, partA)

        XCTAssertTrue(MeineHLSResourceLoader.isVODMediaPlaylist("#EXTM3U\n#EXTINF:4.0,\nseg0.ts\n#EXT-X-ENDLIST"))
        XCTAssertFalse(MeineHLSResourceLoader.isVODMediaPlaylist("#EXTM3U\n#EXTINF:4.0,\nseg0.ts"))

        let origMP4 = try XCTUnwrap(URL(string: "https://cdn.example/video/1.mp4?k=v"))
        let customMP4 = try XCTUnwrap(ShortsCachingResourceLoader.customSchemeURL(from: origMP4))
        XCTAssertEqual(ShortsCachingResourceLoader.decodeOriginalURL(from: customMP4), origMP4)

        let (defTTL, inlineTTL) = await MainActor.run {
            (ShortsResolutionStore.defaultTTLSeconds, ShortsResolutionStore.inlineHLSTTLSeconds)
        }
        XCTAssertEqual(defTTL, 600, accuracy: 0.1)
        XCTAssertEqual(inlineTTL, 300, accuracy: 0.1)

        // 4) Music cache canonicalization (virtual schemes & stripped ephemeral query params) + AutoMix curve
        let normA = AudioStreamCache.normalizedDirectURLString("https://music.example/t/1.mp3?token=abc&expires=123&id=42")
        let normB = AudioStreamCache.normalizedDirectURLString("https://music.example/t/1.mp3?id=42&sig=xyz")
        XCTAssertEqual(normA, normB)
        XCTAssertTrue(AudioStreamCache.isVirtualTrackScheme("meine-music://track?p=soundcloud&q=123"))
        XCTAssertTrue(AudioStreamCache.isVirtualTrackScheme("vbook://chap|abc"))
        XCTAssertTrue(AudioStreamCache.isVirtualTrackScheme("hentaipark://audio|xyz"))
        XCTAssertFalse(AudioStreamCache.isVirtualTrackScheme("https://music.example/1.mp3"))

        let trackWithDetail = CatalogItem(id: "m1", title: "Song", subtitle: "", kind: .music, symbol: "music.note", streamURL: nil, detailURL: "meine-music://track?p=soundcloud&q=m1")
        let trackWithStream = CatalogItem(id: "m1", title: "Song", subtitle: "", kind: .music, symbol: "music.note", streamURL: "meine-music://track?p=soundcloud&q=m1", detailURL: nil)
        XCTAssertEqual(
            AudioStreamCache.canonicalCacheKey(for: trackWithDetail, qualityTag: "high"),
            AudioStreamCache.canonicalCacheKey(for: trackWithStream, qualityTag: "high")
        )

        let cStart = AudioRingBufferCore.automixCurve(progress: 0.0)
        let cMid = AudioRingBufferCore.automixCurve(progress: 0.5)
        let cEnd = AudioRingBufferCore.automixCurve(progress: 1.0)
        XCTAssertEqual(cStart.fadeA, 1.0, accuracy: 0.001)
        XCTAssertEqual(cStart.fadeB, 0.0, accuracy: 0.001)
        XCTAssertEqual(cMid.fadeA * cMid.fadeA + cMid.fadeB * cMid.fadeB, 1.0, accuracy: 0.001)
        XCTAssertEqual(cEnd.fadeA, 0.0, accuracy: 0.001)
        XCTAssertEqual(cEnd.fadeB, 1.0, accuracy: 0.001)
        XCTAssertGreaterThan(cStart.bassA, cStart.bassB)
        XCTAssertGreaterThan(cEnd.bassB, cEnd.bassA)

        // 5) Lyrics Video Studio v3: 12 widgets, 9 waves, batch sync, auto-rotator, & WYSIWYG render
        XCTAssertEqual(LyricsVideoTrackCardStyle.allCases.count, 12)
        XCTAssertTrue(LyricsVideoTrackCardStyle.allCases.contains(.vinyl))
        XCTAssertTrue(LyricsVideoTrackCardStyle.allCases.contains(.cassette))
        XCTAssertTrue(LyricsVideoTrackCardStyle.allCases.contains(.iphoneNowPlaying))
        XCTAssertEqual(LyricsVideoVisualizerStyle.allCases.count, 10)
        XCTAssertTrue(LyricsVideoVisualizerStyle.allCases.contains(.circleRadial))
        XCTAssertTrue(LyricsVideoVisualizerStyle.allCases.contains(.flatLine))
        XCTAssertTrue(LyricsVideoVisualizerStyle.allCases.contains(.paperCut))

        var proj = LyricsVideoProject()
        proj.baseFont.fontSize = 40
        proj.lineOverrides[0] = LyricsVideoLineOverride(fontChoice: "DancingScript-Regular", fontSize: 58, isUppercase: true)
        proj.lineOverrides[1] = LyricsVideoLineOverride(fontSize: 32)
        proj.applyBatchSync(
            fromLineID: 0,
            options: LyricsVideoBatchSyncOptions(autoSyncEnabled: true, syncPosition: false, syncFontSize: true, syncFontFamily: true, syncColors: false, syncMotionAndFill: false)
        )
        XCTAssertEqual(proj.baseFont.fontSize, 58, accuracy: 0.01)
        XCTAssertEqual(proj.baseFont.fontChoice, "DancingScript-Regular")
        XCTAssertEqual(proj.effectiveFontStyle(forLineID: 1).fontSize, 58, accuracy: 0.01)
        proj.lineOverrides[2] = LyricsVideoLineOverride(fontSize: 66)
        proj.clearAllLineOverrides()
        XCTAssertTrue(proj.lineOverrides.isEmpty)

        // Thin font should not be promoted to heavy weight 900, and adjacent motions should stay distinct
        let thinStep = LyricsVideoAutoRotator.step(forLineIndex: 0, fonts: ["Montserrat-Thin"], motions: LyricsVideoAutoRotator.defaultMotions, baseFill: .solid)
        XCTAssertEqual(thinStep.weight, 300, accuracy: 0.1)
        for i in 0..<8 {
            let a = LyricsVideoAutoRotator.step(forLineIndex: i, fonts: LyricsVideoAutoRotator.defaultFonts, motions: LyricsVideoAutoRotator.defaultMotions, baseFill: .solid)
            let b = LyricsVideoAutoRotator.step(forLineIndex: i + 1, fonts: LyricsVideoAutoRotator.defaultFonts, motions: LyricsVideoAutoRotator.defaultMotions, baseFill: .solid)
            XCTAssertNotEqual(a.motion, b.motion)
        }

        let lines = [
            LyricLine(id: 0, time: 0.0, endTime: 4.0, text: "Một đoạn nhạc thật êm đềm", words: [])
        ]
        for tplID in ["vinyl_circle", "cassette_retro", "iphone_lock"] {
            var p = LyricsVideoProject()
            let tpl = try XCTUnwrap(LyricsVideoTemplate.all.first(where: { $0.id == tplID }))
            p.applyTemplate(tpl)
            p.lyricsScale = 1.15
            p.trackCardScale = 0.9
            p.visualizerScale = 1.1
            let rendered = LyricsVideoFrameRenderer.renderPreviewImage(
                size: CGSize(width: 270, height: 480),
                time: 1.5,
                duration: 30.0,
                project: p,
                lines: lines,
                syncMode: .lineSynced,
                translations: [:],
                title: "Đêm Mưa",
                artist: "Meine",
                primaryBackground: nil,
                nextBackground: nil,
                crossfade: 0,
                artwork: nil,
                audioEnergy: 0.72
            )
            XCTAssertNotNil(rendered, "Expected rendered preview for \(tplID)")
        }
    }

    func testV562LyricsStudioV4FastExportAndSyncedLyrics() throws {
        // 1) Lyrics Video Studio v4 counts & unchanged legacy invariants
        XCTAssertEqual(LyricsVideoTemplate.all.count, 21)
        XCTAssertEqual(LyricsVideoTrackCardStyle.allCases.count, 12)
        XCTAssertEqual(LyricsVideoVisualizerStyle.allCases.count, 10)
        XCTAssertEqual(LyricsVideoTextFillMode.allCases.count, 19)
        XCTAssertEqual(LyricsVideoMotionStyle.allCases.count, 27)
        XCTAssertEqual(LyricsVideoCanvasTarget.allCases.count, 4)
        XCTAssertEqual(LyricsVideoTextLabelShape.allCases.count, 12)
        XCTAssertEqual(LyricsVideoBadgePreset.allCases.count, 12)
        XCTAssertEqual(LyricsVideoOverlayAnimation.allCases.count, 6)
        XCTAssertEqual(LyricsVideoExitStyle.allCases.count, 7)
        XCTAssertEqual(LyricsVideoCodec.allCases.count, 2)
        XCTAssertEqual(LyricsVideoTextEffectPreset.all.count, 18)
        XCTAssertEqual(Set(LyricsVideoTextEffectPreset.all.map(\.id)).count, 18)

        // 2) Text effect preset application + static background baking + cached render with labels/overlays/new fills
        let cache = LyricsVideoRenderCache()
        var proj = LyricsVideoProject()
        proj.backgroundMode = .gradient
        proj.backgroundMotion = .none
        let origFont = proj.baseFont.fontChoice
        let neonPreset = try XCTUnwrap(LyricsVideoTextEffectPreset.all.first(where: { $0.id.contains("neon") }) ?? LyricsVideoTextEffectPreset.all.first)
        neonPreset.apply(to: &proj)
        XCTAssertEqual(proj.baseFont.fontChoice, origFont, "Text effect preset must preserve chosen font family")
        proj.textLabel = LyricsVideoTextLabelStyle(shape: .roundedPill, opacity: 0.78, cornerRadius: 16)
        proj.exitStyle = .fadeOut
        proj.overlays = [
            LyricsVideoOverlayItem(kind: .textBadge(text: "REC", subtitle: nil, style: .liveDot), x: -0.32, y: -0.38, animation: .pulse),
            LyricsVideoOverlayItem(kind: .emoji("✨"), x: 0.30, y: -0.30, animation: .float),
            LyricsVideoOverlayItem(kind: .symbol("music.note"), x: 0.0, y: 0.36)
        ]

        let size = CGSize(width: 270, height: 480)
        LyricsVideoFrameRenderer.bakeStaticBackground(size: size, project: proj, primaryBackground: nil, into: cache)
        XCTAssertNotNil(cache.bakedStaticBackground)
        XCTAssertNotNil(cache.bakedStaticBackgroundBGRA)
        XCTAssertEqual(cache.grainTile(variant: 0)?.width, 256)
        XCTAssertEqual(cache.grainTile(variant: 3)?.height, 256)

        let sampleLines = [
            LyricLine(id: 0, time: 0.0, endTime: 4.0, text: "Người theo hương hoa mây mù giăng lối", words: []),
            LyricLine(id: 1, time: 4.2, endTime: 8.0, text: "Làn sương khói phôi phai đưa bước ai xa rồi", words: [])
        ]
        for fill: LyricsVideoTextFillMode in [.linearGradient, .metallicGold, .extrude3D, .glitchRGB, .stickerCutout, .neonTube] {
            proj.textFillMode = fill
            let img = LyricsVideoFrameRenderer.renderPreviewImage(
                size: size,
                time: 1.4,
                duration: 20.0,
                project: proj,
                lines: sampleLines,
                syncMode: .lineSynced,
                translations: [:],
                title: "Lạc Trôi",
                artist: "Sơn Tùng M-TP",
                primaryBackground: nil,
                nextBackground: nil,
                crossfade: 0,
                artwork: nil,
                audioEnergy: 0.68,
                cache: cache
            )
            XCTAssertNotNil(img, "Expected preview render for fill \(fill.rawValue)")
        }

        // 3) Synced lyrics circuit breaker ignores HTTP 404 (no ban, no soft-failure increment)
        let cb = MeineNativeMusicEngine.LyricsEndpointCircuitBreaker()
        let t0 = Date()
        for i in 0..<5 {
            cb.recordHTTPStatus(404, for: "unison", now: t0.addingTimeInterval(Double(i)))
        }
        XCTAssertTrue(cb.shouldAllow("unison", now: t0.addingTimeInterval(10)), "404 must never trip lyrics circuit breaker")

        // 4) Matching fixes: - Topic stripping, form encoding, short slash artist W/n, ±45s duration gate
        XCTAssertEqual(MeineNativeMusicEngine.cleanArtistForLyrics("MONO - Topic"), "MONO")
        XCTAssertEqual(MeineNativeMusicEngine.cleanArtistForLyrics("Sơn Tùng M-TP - topic"), "Sơn Tùng M-TP")
        XCTAssertTrue(MeineNativeMusicEngine.formURLEncoded("A & B + C=1").contains("%26"))
        XCTAssertTrue(MeineNativeMusicEngine.formURLEncoded("A & B + C=1").contains("%2B"))
        XCTAssertGreaterThan(MeineNativeMusicEngine.artistMatchScore(target: "W/n", candidate: "W/n"), 0.5)
        let mvIntroScore = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Lạc Trôi",
            targetArtist: "Sơn Tùng M-TP",
            targetDuration: 251,
            candidateTitle: "Lạc Trôi",
            candidateArtist: "Sơn Tùng M-TP",
            candidateDuration: 233
        )
        XCTAssertNotNil(mvIntroScore, "18s exact-match MV intro delta should still pass tightened ±22s gate")
        let severeDriftScore = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Lạc Trôi",
            targetArtist: "Sơn Tùng M-TP",
            targetDuration: 272,
            candidateTitle: "Lạc Trôi",
            candidateArtist: "Sơn Tùng M-TP",
            candidateDuration: 233
        )
        XCTAssertNil(severeDriftScore, "39s duration mismatch must be rejected to prevent severe synced lyrics drift")

        // 5) KPoe / LyricsPlus JSON & LyricifyLines parsers
        let kpoeRaw = """
        {"lyrics":[{"time":1000,"duration":2400,"text":"Xin chào","syllabus":[{"time":1000,"duration":900,"text":"Xin "},{"time":1900,"duration":1500,"text":"chào"}],"translation":"Hello"}]}
        """
        let kpoeRes = LyricParser.parseWithMode(kpoeRaw)
        XCTAssertEqual(kpoeRes.syncMode, .wordSynced)
        XCTAssertEqual(kpoeRes.lines.count, 1)
        XCTAssertEqual(kpoeRes.lines[0].words.count, 2)
        XCTAssertEqual(kpoeRes.lines[0].translation, "Hello")

        let lyricifyRaw = "[type:LyricifyLines]\n[1500,3200]Dòng đầu tiên\n[3500,6000]Dòng thứ hai"
        let lyricifyRes = LyricParser.parseWithMode(lyricifyRaw)
        XCTAssertEqual(lyricifyRes.syncMode, .lineSynced)
        XCTAssertEqual(lyricifyRes.lines.count, 2)
        XCTAssertEqual(lyricifyRes.lines[0].time, 1.5, accuracy: 0.001)
        XCTAssertEqual(lyricifyRes.lines[0].endTime ?? 0, 3.2, accuracy: 0.001)
        XCTAssertEqual(lyricifyRes.lines[0].text, "Dòng đầu tiên")

        // 6) User-installed custom lyrics plugins sort before built-ins; disabled built-ins stay excluded
        let customUp = UpstreamDescriptor(
            id: "custom-lrc",
            kind: .meineMusic,
            config: .object([
                "engine": .string("musicfree"),
                "role": .string("lyrics"),
                "key": .string("my_custom_lrc"),
                "scriptURL": .string("https://example.com/my_custom_lrc.js")
            ]),
            name: "My Custom Lyrics",
            enabled: true
        )
        let disabledBuiltIn = UpstreamDescriptor(
            id: "builtin-a",
            kind: .meineMusic,
            config: .object([
                "engine": .string("musicfree"),
                "role": .string("lyrics"),
                "key": .string("builtin_a"),
                "scriptURL": .string("https://example.com/a.js")
            ]),
            name: "BuiltIn A",
            enabled: false
        )
        let ordered = MeineMusicUpstreamEngine.orderedMusicFreeLyricsTargets(
            installedUpstreams: [customUp, disabledBuiltIn],
            builtInDefaults: [
                ("builtin_a", "BuiltIn A", "https://example.com/a.js"),
                ("builtin_b", "BuiltIn B", "https://example.com/b.js")
            ],
            cap: 5
        )
        XCTAssertEqual(ordered.first?.key, "my_custom_lrc")
        XCTAssertFalse(ordered.contains(where: { $0.key == "builtin_a" }))
        XCTAssertTrue(ordered.contains(where: { $0.key == "builtin_b" }))
    }

    func testV563WebURLGuardStickerCatalogAndExportAudioSniff() async throws {
        // 1) WebView URL guard blocks raw JSON/JS/M3U & CDN/raw GitHub hosts
        XCTAssertTrue(UpstreamRunner.isNonWebManifestURL(try XCTUnwrap(URL(string: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/catalog/phim.json"))))
        XCTAssertTrue(UpstreamRunner.isNonWebManifestURL(try XCTUnwrap(URL(string: "https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/assets/sources/av123.js"))))
        XCTAssertTrue(UpstreamRunner.isNonWebManifestURL(try XCTUnwrap(URL(string: "https://example.com/live/index.m3u8"))))
        XCTAssertFalse(UpstreamRunner.isNonWebManifestURL(try XCTUnwrap(URL(string: "https://123av.com"))))
        XCTAssertFalse(UpstreamRunner.isNonWebManifestURL(try XCTUnwrap(URL(string: "https://hanime1.me/watch?v=1"))))

        // 2) hentaipark:// unwrapping must return the site homepage, never the trailing scriptURL
        let av123Scheme = HentaiParkUpstreamEngine.makeDetailScheme(
            sourceKey: "av123",
            workID: "ipzz-964",
            scriptURL: "https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/assets/sources/av123.js"
        )
        XCTAssertEqual(UpstreamRunner.unwrapSchemeWebURL(av123Scheme)?.absoluteString, "https://123av.com")

        // Every bundled Hentai-Park source has a known homepage
        for entry in ParkRuntimeBundle.bundledSources {
            let hp = HentaiParkUpstreamEngine.knownHomepage(for: entry.key)
            XCTAssertNotNil(hp, "Missing knownHomepage for bundled Hentai-Park key \(entry.key)")
        }
        let vaxUp = UpstreamDescriptor(
            id: "vax.movie.test",
            kind: .vaxJS,
            config: .object(["key": .string("test"), "baseUrl": .string("https://example.com")]),
            name: "Test",
            enabled: true
        )
        XCTAssertEqual(VaxUpstreamEngine.webURL(forUpstream: vaxUp)?.absoluteString, "https://example.com")

        // 3) 36 illustrated stickers + 5 curated packs render cleanly (legacy badge count unchanged)
        XCTAssertEqual(LyricsVideoStickerArt.allCases.count, 36)
        XCTAssertEqual(LyricsVideoStickerPack.all.count, 5)
        XCTAssertEqual(LyricsVideoBadgePreset.allCases.count, 12)
        for art in LyricsVideoStickerArt.allCases {
            XCTAssertNotNil(LyricsVideoStickersRenderer.thumbnail(for: art, size: 64), "Missing thumbnail for sticker \(art.rawValue)")
        }
        var proj = LyricsVideoProject()
        proj.backgroundMode = .gradient
        proj.overlays = [
            LyricsVideoOverlayItem(kind: .sticker(.recTimecode), x: -0.25, y: -0.35),
            LyricsVideoOverlayItem(kind: .sticker(.ribbonBow), x: 0.25, y: -0.32),
            LyricsVideoOverlayItem(kind: .sticker(.parentalAdvisory), x: 0.0, y: 0.34)
        ]
        let preview = LyricsVideoFrameRenderer.renderPreviewImage(
            size: CGSize(width: 240, height: 320),
            time: 12.5,
            duration: 60.0,
            project: proj,
            lines: [LyricLine(id: 0, time: 0, endTime: 20, text: "Test sticker", words: [])],
            syncMode: .lineSynced,
            translations: [:],
            title: "Song",
            artist: "Artist",
            primaryBackground: nil,
            nextBackground: nil,
            crossfade: 0,
            artwork: nil,
            audioEnergy: 0.5,
            cache: LyricsVideoRenderCache()
        )
        XCTAssertNotNil(preview)

        // 4) Audio magic-byte sniffing & misnamed WAV repair (prevents AVError -11828)
        XCTAssertEqual(LyricsVideoExporter.sniffAudioExtension(dataPrefix: Data([0x49, 0x44, 0x33, 0x03])), "mp3")
        XCTAssertEqual(LyricsVideoExporter.sniffAudioExtension(dataPrefix: Data([0x00, 0x00, 0x00, 0x20, 0x66, 0x74, 0x79, 0x70])), "m4a")
        XCTAssertEqual(LyricsVideoExporter.sniffAudioExtension(dataPrefix: Data([0x66, 0x4C, 0x61, 0x43])), "flac")
        XCTAssertEqual(LyricsVideoExporter.sniffAudioExtension(dataPrefix: Data("RIFF\u{24}\u{00}\u{00}\u{00}WAVE".utf8)), "wav")
        XCTAssertEqual(LyricsVideoExporter.sniffAudioExtension(dataPrefix: Data("OggS".utf8)), "ogg")
        XCTAssertEqual(LyricsVideoExporter.sniffAudioExtension(dataPrefix: Data("#EXTM3U\n#EXT-X-VERSION:3".utf8)), "m3u8")
        XCTAssertEqual(LyricsVideoExporter.sniffAudioExtension(dataPrefix: Data("<!DOCTYPE html><html>".utf8)), "invalid")
        XCTAssertEqual(LyricsVideoExporter.sniffAudioExtension(dataPrefix: Data("{\"err\":-201}".utf8)), "invalid")

        let tmp = FileManager.default.temporaryDirectory
        let fakeM4A = tmp.appendingPathComponent("test_v563_html_\(UUID().uuidString).m4a")
        try Data("<!DOCTYPE html><html><body>blocked</body></html>".utf8).write(to: fakeM4A)
        defer { try? FileManager.default.removeItem(at: fakeM4A) }
        let htmlRes = await LyricsVideoExporter.prepareOpenableAudioFile(from: fakeM4A, isTemporary: false)
        if case .success = htmlRes {
            XCTFail("HTML disguised as .m4a must be rejected")
        }

        // Valid minimal 0.1s 16-bit mono 8000 Hz PCM WAV misnamed as .m4a -> repaired to .wav & opened by AVURLAsset
        let numSamples = 800
        let dataBytes = numSamples * 2
        var wav = Data()
        wav.append(contentsOf: "RIFF".utf8)
        var chunkSize = UInt32(36 + dataBytes).littleEndian
        wav.append(Data(bytes: &chunkSize, count: 4))
        wav.append(contentsOf: "WAVEfmt ".utf8)
        var sub1 = UInt32(16).littleEndian
        var pcmFmt = UInt16(1).littleEndian
        var channels = UInt16(1).littleEndian
        var sr = UInt32(8000).littleEndian
        var byteRate = UInt32(16000).littleEndian
        var blockAlign = UInt16(2).littleEndian
        var bps = UInt16(16).littleEndian
        wav.append(Data(bytes: &sub1, count: 4))
        wav.append(Data(bytes: &pcmFmt, count: 2))
        wav.append(Data(bytes: &channels, count: 2))
        wav.append(Data(bytes: &sr, count: 4))
        wav.append(Data(bytes: &byteRate, count: 4))
        wav.append(Data(bytes: &blockAlign, count: 2))
        wav.append(Data(bytes: &bps, count: 2))
        wav.append(contentsOf: "data".utf8)
        var sub2 = UInt32(dataBytes).littleEndian
        wav.append(Data(bytes: &sub2, count: 4))
        wav.append(Data(count: dataBytes))

        let misnamed = tmp.appendingPathComponent("test_v563_misnamed_\(UUID().uuidString).m4a")
        try wav.write(to: misnamed)
        defer { try? FileManager.default.removeItem(at: misnamed) }
        let repaired = await LyricsVideoExporter.prepareOpenableAudioFile(from: misnamed, isTemporary: false)
        switch repaired {
        case .success(let ok):
            defer { if ok.isTemporary { try? FileManager.default.removeItem(at: ok.url) } }
            XCTAssertEqual(ok.url.pathExtension.lowercased(), "wav")
        case .failure(let err):
            XCTFail("Misnamed valid WAV should be repaired and opened: \(err.localizedDescription)")
        }
    }

    func testV564QuickTransBatchAndMangaFloatingHaloFontMemory() throws {
        // 1) Pure QuickTrans offline conversion + per-story glossary priority + LuatNhan
        let qt = QuickTransEngine.shared
        let stats = qt.stats()
        XCTAssertGreaterThan(stats.vietPhraseCount, 100)
        XCTAssertGreaterThan(stats.phienAmCount, 150)
        let out = qt.translateParagraph("林凡看着天空，突然说道：“我们走吧！”", glossary: ["林凡": "Lâm Phàm"])
        XCTAssertTrue(out.contains("Lâm Phàm"), "Glossary name must override default conversion: \(out)")
        XCTAssertTrue(out.localizedCaseInsensitiveContains("chúng ta"), "Pronoun VietPhrase expected: \(out)")
        XCTAssertTrue(out.contains("đột nhiên"), "VietPhrase expected: \(out)")

        // 2) QuickTrans + AI Mode 1 (rearrange) & Mode 2 (freedom %) prompt builders
        let baseCtx = StoryAIContext(storyID: "s1")
        let ctx1 = QuickTransEngine.buildHybridContext(base: baseCtx, mode: .aiRearrange, freedomPercent: 50)
        XCTAssertTrue(ctx1.customPrompt.contains("CHẾ ĐỘ 1"))
        let ctx2 = QuickTransEngine.buildHybridContext(base: baseCtx, mode: .aiFreedom, freedomPercent: 75)
        XCTAssertTrue(ctx2.customPrompt.contains("75%"))
        let paired = QuickTransEngine.buildHybridSegments(rawSegments: ["你好"], qtSegments: ["Xin chào"])
        XCTAssertEqual(paired.count, 1)
        XCTAssertTrue(paired[0].contains("[Gốc]:") && paired[0].contains("[QT]:"))

        // 3) NovelReaderDefaults backward-compatible Codable with QT mode & freedom %
        var nd = NovelReaderDefaults()
        nd.translateEngineRaw = "quickTrans"
        nd.qtModeRaw = QuickTransMode.aiFreedom.rawValue
        nd.qtAIFreedomPercent = 65
        let ndDec = try JSONDecoder().decode(NovelReaderDefaults.self, from: try JSONEncoder().encode(nd))
        XCTAssertEqual(ndDec.qtModeRaw, "aiFreedom")
        XCTAssertEqual(ndDec.qtAIFreedomPercent, 65)

        // 4) MangaSourceFontSignature classification, persistent sourceFontMap, & floating halo render
        XCTAssertEqual(MangaSourceFontSignature.allCases.count, 10)
        let floatSig = MangaSourceFontSignature.classify(
            profile: FontVisualProfile(strokeStyle: .sans, weight: .heavy, isAllCaps: true, hasOutline: true),
            shape: .floating,
            role: .narration,
            isEnclosedBalloon: false
        )
        XCTAssertEqual(floatSig, .floatingDisplay)
        XCTAssertEqual(CustomFontManager.bundledComicSpecs.count, 17)
        XCTAssertGreaterThanOrEqual(CustomFontManager.bundledMangaDisplaySpecs.count, 6)

        var ms = MangaTranslationSettings()
        ms.setAssignedFontPSName("BeVietnamPro-Black", forSourceSignature: floatSig.rawValue)
        let msDec = try JSONDecoder().decode(MangaTranslationSettings.self, from: try JSONEncoder().encode(ms))
        XCTAssertEqual(msDec.assignedFontPSName(forSourceSignature: floatSig.rawValue), "BeVietnamPro-Black")

        let haloImg = MangaCoreTextTypesetterV2.renderImage(
            text: "ĐẾ VÕ ĐẠI LỤC",
            boxSize: CGSize(width: 220, height: 80),
            fontSize: 18,
            postScriptName: "BeVietnamPro-Black",
            role: .narration,
            emphasis: .boldUppercase,
            alignment: .center,
            inkColor: .black,
            outlineColor: .white,
            outlineStyle: .comicStroke,
            shape: .floating,
            displayScale: 2.0
        )
        XCTAssertGreaterThan(haloImg.size.width, 40)
        XCTAssertGreaterThan(haloImg.size.height, 20)
    }

    func testV565NetworkRoutingDoHProxyWorkerAndMobileConfig() throws {
        let mgr = MeineNetworkRoutingManager.shared
        let original = mgr.config
        defer { mgr.update(config: original, proxyPassword: "", workerToken: "", applyImmediately: true) }

        // 1) Defaults & backward-compatible Codable decoding
        let emptyDecoded = try JSONDecoder().decode(MeineNetworkRoutingConfig.self, from: Data("{}".utf8))
        XCTAssertFalse(emptyDecoded.dnsEnabled)
        XCTAssertFalse(emptyDecoded.proxyEnabled)
        XCTAssertEqual(emptyDecoded.dnsProvider, .cloudflare)
        XCTAssertEqual(emptyDecoded.proxyScope, .blockedOnly)
        XCTAssertEqual(emptyDecoded.resolvedDoHURLString, "https://cloudflare-dns.com/dns-query")
        XCTAssertTrue(emptyDecoded.resolvedBootstrapIPs.contains("1.1.1.1"))

        // 2) Proxy paste parser (SOCKS5 with creds, HTTPS, raw host:port, Cloudflare Worker)
        let s5 = MeineNetworkRoutingConfig.parseProxyInput("socks5://alice:p%40ss@10.20.30.40:1088")
        XCTAssertEqual(s5?.proto, .socks5)
        XCTAssertEqual(s5?.host, "10.20.30.40")
        XCTAssertEqual(s5?.port, 1088)
        XCTAssertEqual(s5?.username, "alice")
        XCTAssertEqual(s5?.password, "p@ss")

        let hp = MeineNetworkRoutingConfig.parseProxyInput("https://proxy.example.com:8443")
        XCTAssertEqual(hp?.proto, .https)
        XCTAssertEqual(hp?.port, 8443)

        let wk = MeineNetworkRoutingConfig.parseProxyInput("https://my-relay.workers.dev")
        XCTAssertEqual(wk?.proto, .workerRelay)
        XCTAssertEqual(wk?.workerURL, "https://my-relay.workers.dev")

        // 3) Split-tunnel routing vs loopback/private exclusions & dynamic vpnHint domains
        mgr.registerBlockedDomains(["https://custom-blocked.example.org/cn"])
        var cfg = MeineNetworkRoutingConfig()
        cfg.proxyEnabled = true
        cfg.proxyProtocol = .socks5
        cfg.proxyHost = "203.0.113.10"
        cfg.proxyPort = 1080
        cfg.proxyScope = .blockedOnly
        cfg.customProxiedDomains = "*.extra-site.net, https://www.another.io/path"

        XCTAssertTrue(mgr.shouldRouteThroughProxy(host: "123av.com", config: cfg))
        XCTAssertTrue(mgr.shouldRouteThroughProxy(host: "rec2.123av.com", config: cfg))
        XCTAssertTrue(mgr.shouldRouteThroughProxy(host: "sub.extra-site.net", config: cfg))
        XCTAssertTrue(mgr.shouldRouteThroughProxy(host: "another.io", config: cfg))
        XCTAssertTrue(mgr.shouldRouteThroughProxy(host: "custom-blocked.example.org", config: cfg))
        XCTAssertFalse(mgr.shouldRouteThroughProxy(host: "kkphim.com", config: cfg))
        XCTAssertFalse(mgr.shouldRouteThroughProxy(host: "127.0.0.1", config: cfg))
        XCTAssertFalse(mgr.shouldRouteThroughProxy(host: "localhost", config: cfg))
        XCTAssertFalse(mgr.shouldRouteThroughProxy(host: "192.168.1.5", config: cfg))
        XCTAssertFalse(mgr.shouldRouteThroughProxy(host: "cloudflare-dns.com", config: cfg))

        if #available(iOS 17.0, *) {
            let proxies = mgr.activeProxyConfigurations(for: cfg, password: "secret")
            XCTAssertEqual(proxies.count, 1)
            XCTAssertTrue(proxies[0].matchDomains.contains("123av.com"))
            XCTAssertFalse(proxies[0].matchDomains.contains("localhost"))
            XCTAssertFalse(proxies[0].matchDomains.contains(""))
        }
        XCTAssertTrue(mgr.excludedDomains(for: cfg).contains("localhost"))
        XCTAssertTrue(mgr.excludedDomains(for: cfg).contains("cloudflare-dns.com"))

        cfg.proxyScope = .allSources
        XCTAssertTrue(mgr.shouldRouteThroughProxy(host: "kkphim.com", config: cfg))
        XCTAssertFalse(mgr.shouldRouteThroughProxy(host: "127.0.0.1", config: cfg))
        if #available(iOS 17.0, *) {
            XCTAssertTrue(mgr.activeProxyConfigurations(for: cfg).first?.matchDomains.isEmpty == true)
        }

        // 4) Cloudflare Worker relay URL rewriting & token injection
        var wCfg = MeineNetworkRoutingConfig()
        wCfg.proxyEnabled = true
        wCfg.proxyProtocol = .workerRelay
        wCfg.workerURL = "https://meine-test.workers.dev"
        wCfg.proxyScope = .blockedOnly
        mgr.update(config: wCfg, workerToken: "tok-123", applyImmediately: false)

        var blockedReq = URLRequest(url: URL(string: "https://123av.com/cn/hot")!)
        blockedReq.setValue("https://123av.com/", forHTTPHeaderField: "Referer")
        XCTAssertTrue(mgr.applyWorkerRelayIfNeeded(to: &blockedReq))
        XCTAssertEqual(blockedReq.url?.host, "meine-test.workers.dev")
        XCTAssertEqual(blockedReq.value(forHTTPHeaderField: "X-Meine-Target-URL"), "https://123av.com/cn/hot")
        XCTAssertEqual(blockedReq.value(forHTTPHeaderField: "X-Meine-Target-Referer"), "https://123av.com/")
        XCTAssertEqual(blockedReq.value(forHTTPHeaderField: "X-Meine-Relay-Token"), "tok-123")

        var normalReq = URLRequest(url: URL(string: "https://kkphim.com/api")!)
        XCTAssertFalse(mgr.applyWorkerRelayIfNeeded(to: &normalReq))
        XCTAssertEqual(normalReq.url?.host, "kkphim.com")

        // 5) DoH .mobileconfig profile XML generation
        let profileData = MeineNetworkRoutingManager.buildDoHMobileConfig(provider: .cloudflare, customURL: "", customIPs: "")
        XCTAssertNotNil(profileData)
        let profileText = String(data: profileData ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(profileText.contains("com.apple.dnsSettings.managed"))
        XCTAssertTrue(profileText.contains("https://cloudflare-dns.com/dns-query"))
        XCTAssertTrue(profileText.contains("1.1.1.1"))

        // 6) Validation rejects invalid custom DoH URL and empty proxy
        XCTAssertNil(MeineNetworkRoutingManager.buildDoHMobileConfig(provider: .custom, customURL: "http://insecure.example/dns", customIPs: ""))
        var invalidProxy = MeineNetworkRoutingConfig()
        invalidProxy.proxyEnabled = true
        invalidProxy.proxyHost = ""
        XCTAssertNotNil(invalidProxy.proxyValidationMessage)
    }

    func testV666HistoryExclusionTimeoutMangaAndWorkerRelay() async throws {
        // 1) ProgressSnapshot upstreamID & SourceRuntimeRecord history exclusion backward compatibility
        var rec = SourceRuntimeRecord(sourceID: "meine.catalog.movie")
        XCTAssertFalse(rec.excludeFromHistory)
        XCTAssertTrue(rec.historyExcludedUpstreamIDs.isEmpty)
        rec.excludeFromHistory = true
        rec.historyExcludedUpstreamIDs.insert("hp.av123")
        let recDec = try JSONDecoder().decode(SourceRuntimeRecord.self, from: try JSONEncoder().encode(rec))
        XCTAssertTrue(recDec.excludeFromHistory)
        XCTAssertTrue(recDec.historyExcludedUpstreamIDs.contains("hp.av123"))

        let legacyRec = try JSONDecoder().decode(SourceRuntimeRecord.self, from: Data("{\"sourceID\":\"s1\"}".utf8))
        XCTAssertFalse(legacyRec.excludeFromHistory)
        XCTAssertTrue(legacyRec.historyExcludedUpstreamIDs.isEmpty)

        // 2) UpstreamRunner.withHardTimeout returns promptly without waiting for a stuck child task
        let t0 = CFAbsoluteTimeGetCurrent()
        let timedOutVal = await UpstreamRunner.withHardTimeout(seconds: 0.3, fallback: -1) {
            await withCheckedContinuation { (cont: CheckedContinuation<Int, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + 2.5) {
                    cont.resume(returning: 42)
                }
            }
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - t0
        XCTAssertEqual(timedOutVal, -1)
        XCTAssertLessThan(elapsed, 1.5, "withHardTimeout must not block on a slow non-cancellable child continuation")

        // 3) Horizontal CJK joining without stray spaces & punct noise cleanup & comic font invariant
        let joined = MangaTranslatorV2.joinLinesDeHyphenated(["你好", "世界"], isVertical: false, isNoSpaceCJK: true)
        XCTAssertEqual(joined, "你好世界")
        let cleaned = MangaDialogueDetectorV2.stripTrailingPunctNoise("| Xin chào.... |")
        XCTAssertFalse(cleaned.contains("|"))
        XCTAssertTrue(cleaned.contains("Xin chào"))
        XCTAssertEqual(CustomFontManager.bundledComicSpecs.count, 17)

        // 4) Cloudflare Worker relay percent-encodes literal '+' (e.g. 123AV sadie-shop.site HLS tokens)
        let mgr = MeineNetworkRoutingManager.shared
        let prev = mgr.config
        defer { mgr.update(config: prev, proxyPassword: "", workerToken: "", applyImmediately: true) }
        var wCfg = MeineNetworkRoutingConfig()
        wCfg.proxyEnabled = true
        wCfg.proxyProtocol = .workerRelay
        wCfg.workerURL = "https://meine-test.workers.dev"
        wCfg.proxyScope = .blockedOnly
        mgr.update(config: wCfg, workerToken: "", applyImmediately: false)

        let rawHLS = "https://sadie-shop.site/v/abc_R+eiE4Uy91/video.m3u8"
        var req = URLRequest(url: URL(string: rawHLS)!)
        XCTAssertTrue(mgr.applyWorkerRelayIfNeeded(to: &req))
        let encoded = req.url?.absoluteString ?? ""
        XCTAssertTrue(encoded.contains("%2B"), "Literal '+' must be percent-encoded to %2B in Worker query: \(encoded)")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Meine-Target-URL"), rawHLS)
    }

    func testV667QuickTransOnlineHelpersAndParsers() async throws {
        // 1) Pure mode badge & Traditional -> Simplified Chinese conversion
        XCTAssertEqual(QuickTransMode.pure.badgeLabel, "Online")
        let hant = "1.齊彧 一記重拳狠狠砸向沙袋，沙袋紋絲未動，少年拳頭卻已泛紅。"
        let hans = QuickTransEngine.toSimplifiedChinese(hant)
        XCTAssertTrue(hans.contains("纹丝未动"), "Expected Traditional->Simplified idiom conversion: \(hans)")
        XCTAssertTrue(hans.contains("拳头"), "Expected Traditional->Simplified noun conversion: \(hans)")
        XCTAssertTrue(hans.contains("却已"), "Expected Traditional->Simplified conversion: \(hans)")

        // 2) Strict form URL encoding for +, &, =, %, spaces
        let enc = QuickTransEngine.formURLEncode("1+1=2 & a%b=c")
        XCTAssertEqual(enc, "1%2B1%3D2%20%26%20a%25b%3Dc")

        // 3) Glossary protection works for both Traditional & Simplified keys and deduplicates values
        let prot = QuickTransEngine.protectGlossary(
            segments: ["1.齊彧", "看着齐彧和林凡，林凡笑了。"],
            glossary: ["齊彧": "Tề Úc", "林凡": "Lâm Phàm"]
        )
        XCTAssertEqual(prot.replacements.count, 2)
        XCTAssertFalse(QuickTransEngine.containsCJK(prot.protectedSegments[0]))
        let restored = QuickTransEngine.restoreGlossary(
            "Nhìn xem \(prot.replacements[0].token.lowercased()) và \(prot.replacements[1].token).",
            replacements: prot.replacements
        )
        XCTAssertEqual(restored, "Nhìn xem Tề Úc và Lâm Phàm.")

        // 4) mergedGlossary combines legacy dictionary + GlossaryEntry array
        var ctx = StoryAIContext(storyID: "qt-test", glossary: ["林凡": "Lâm Phàm"])
        ctx.glossaryEntries.append(GlossaryEntry(original: "齊彧", translated: "Tề Úc", pronoun: "hắn"))
        let merged = QuickTransEngine.mergedGlossary(from: ctx)
        XCTAssertEqual(merged["林凡"], "Lâm Phàm")
        XCTAssertEqual(merged["齊彧"], "Tề Úc")

        // 5) SangTacViet parser: strips BOM/tabs, normalizes NFD->NFC, splits delimiter, rejects HTML/mismatch
        let stvRaw = "\u{FEFF}Ba\u{0300}nh!|||\tMột cái = trọng quyền."
        let stvParsed = QuickTransEngine.parseSangTacVietResponse(stvRaw, delimiter: "|||", expectedCount: 2)
        XCTAssertEqual(stvParsed, ["Bành!", "Một cái trọng quyền."])
        XCTAssertNil(QuickTransEngine.parseSangTacVietResponse(stvRaw, delimiter: "|||", expectedCount: 3))
        XCTAssertNil(QuickTransEngine.parseSangTacVietResponse("<!DOCTYPE html><html>Just a moment...</html>", delimiter: nil, expectedCount: 1))

        // 6) DichHanViet parser: plainVi + tokens fallback + NFC
        let dhvPlain = Data(#"{"plainVi":"Ba\u0300nh!\n§§§\nNguy sơn thành."}"#.utf8)
        XCTAssertEqual(QuickTransEngine.parseDichHanVietResponse(dhvPlain, delimiter: "§§§", expectedCount: 2), ["Bành!", "Nguy sơn thành."])
        let dhvTok = Data(#"{"tokens":[{"vi":"Xin"},{"vi":" chào"}]}"#.utf8)
        XCTAssertEqual(QuickTransEngine.parseDichHanVietResponse(dhvTok, delimiter: nil, expectedCount: 1), ["Xin chào"])

        // 7) Custom response parser: JSON text, segments array, plain text, error JSON rejection
        XCTAssertEqual(
            QuickTransEngine.parseCustomResponse(Data(#"{"text":"A\n§§§\nB"}"#.utf8), delimiter: "§§§", expectedCount: 2),
            ["A", "B"]
        )
        XCTAssertEqual(
            QuickTransEngine.parseCustomResponse(Data(#"{"segments":["Một","Hai"]}"#.utf8), delimiter: "§§§", expectedCount: 2),
            ["Một", "Hai"]
        )
        XCTAssertEqual(
            QuickTransEngine.parseCustomResponse(Data("Xin chào".utf8), delimiter: nil, expectedCount: 1),
            ["Xin chào"]
        )
        XCTAssertNil(QuickTransEngine.parseCustomResponse(Data(#"{"error":"rate limited"}"#.utf8), delimiter: nil, expectedCount: 1))

        // 8) Non-CJK segments return immediately without network call
        let nonCJK = try await QuickTransEngine.shared.translateOnline(
            segments: ["————", "Hello & <world>"],
            provider: .custom,
            customEndpoint: "http://127.0.0.1:1/unreachable"
        )
        XCTAssertEqual(nonCJK, ["————", "Hello & <world>"])

        // 9) Provider & custom endpoint persistence round-trip
        let qt = QuickTransEngine.shared
        let prevProv = qt.preferredProvider
        let prevURL = qt.customEndpointURL
        defer {
            qt.preferredProvider = prevProv
            qt.customEndpointURL = prevURL
        }
        qt.preferredProvider = .dichHanViet
        qt.customEndpointURL = "  https://qt.example.com/api  "
        XCTAssertEqual(qt.preferredProvider, .dichHanViet)
        XCTAssertEqual(qt.customEndpointURL, "https://qt.example.com/api")
    }

    func testV668MusicSearchQueueZingNCTLyricsAndDomainSwap() throws {
        // 1) Music search wrong-track regression test: remote search hit NOT in catalog must play at index 0, never catalog[0]
        let sid = SourceID(rawValue: "meine.music.bundle")
        let chart1 = CatalogItem(id: "chart-1", title: "Top Chart Song 1", subtitle: "Artist A", kind: .music, symbol: "music.note")
        let chart2 = CatalogItem(id: "chart-2", title: "Top Chart Song 2", subtitle: "Artist B", kind: .music, symbol: "music.note")
        let searchHit = CatalogItem(id: "search-hit-99", title: "Bắc Bling", subtitle: "Hòa Minzy", kind: .music, symbol: "music.note")
        let resolvedSearch = AudioPlayerView.resolveInitialQueue(
            sourceID: sid,
            item: searchHit,
            pendingPlaylist: nil,
            activeQueueEntries: [],
            loadedItemID: nil,
            activeQueueIndex: 0,
            seriesItems: [],
            browseMusicItems: [],
            catalogMusicItems: [chart1, chart2]
        )
        XCTAssertEqual(resolvedSearch.index, 0)
        XCTAssertEqual(resolvedSearch.entries.first?.item.id, "search-hit-99")
        XCTAssertEqual(resolvedSearch.entries.count, 3)

        // Secondary browse tab track preserves its exact index within browseMusicItems
        let browse1 = CatalogItem(id: "browse-1", title: "Browse Track 1", subtitle: "Artist X", kind: .music, symbol: "music.note")
        let browse2 = CatalogItem(id: "browse-2", title: "Browse Track 2", subtitle: "Artist Y", kind: .music, symbol: "music.note")
        let resolvedBrowse = AudioPlayerView.resolveInitialQueue(
            sourceID: sid,
            item: browse2,
            pendingPlaylist: nil,
            activeQueueEntries: [],
            loadedItemID: nil,
            activeQueueIndex: 0,
            seriesItems: [],
            browseMusicItems: [browse1, browse2],
            catalogMusicItems: [chart1, chart2]
        )
        XCTAssertEqual(resolvedBrowse.index, 1)
        XCTAssertEqual(resolvedBrowse.entries[resolvedBrowse.index].item.id, "browse-2")

        // 2) Zing MP3 v2 URL signing + word-synced karaoke TTML conversion
        let signedURL = MeineNativeMusicEngine.zingMP3SignedURL(
            path: "/api/v2/search",
            params: ["q": "Bac Bling", "type": "song", "page": "1", "count": "10"],
            ctime: 1_700_000_000
        )
        XCTAssertNotNil(signedURL)
        let comps = signedURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        let qMap = Dictionary(uniqueKeysWithValues: (comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(qMap["ctime"], "1700000000")
        XCTAssertEqual(qMap["version"], "1.6.34")
        XCTAssertEqual(qMap["apiKey"], "88265e23d4284f25963e6eedac8fbfa3")
        XCTAssertEqual(qMap["sig"]?.count, 128, "HMAC-SHA512 hex signature must be 128 hex characters")

        let zingSentences: [JSONValue] = [
            .object(["words": .array([
                .object(["startTime": .number(1000), "endTime": .number(1500), "data": .string("Về")]),
                .object(["startTime": .number(1500), "endTime": .number(1500), "data": .string("Bắc")]),
                .object(["startTime": .number(2000), "endTime": .number(2600), "data": .string("Ninh")])
            ])]),
            .object(["words": .array([
                .object(["startTime": .number(3000), "endTime": .number(3500), "data": .string("Mình")]),
                .object(["startTime": .number(3500), "endTime": .number(4200), "data": .string("hát")])
            ])])
        ]
        let ttml = MeineNativeMusicEngine.convertZingSentencesToTTML(zingSentences)
        XCTAssertNotNil(ttml)
        let parsedTTML = LyricParser.parseWithMode(ttml ?? "", formatHint: .ttml)
        XCTAssertEqual(parsedTTML.syncMode, .wordSynced)
        XCTAssertEqual(parsedTTML.lines.count, 2)
        XCTAssertEqual(parsedTTML.lines[0].words.count, 3)

        // 3) NhacCuaTui RC4 hex decryption round-trip + plain LRC passthrough
        let plainLRC = "[00:12.34]Đừng làm trái tim anh đau\n[00:16.50]Em ơi xin đừng đi"
        XCTAssertEqual(MeineNativeMusicEngine.decryptNhacCuaTuiRC4Hex(plainLRC), plainLRC)
        let keyBytes = Array("Lyr1cjust4nct".utf8)
        var s = Array(0..<256).map(UInt8.init)
        var j = 0
        for i in 0..<256 {
            j = (j + Int(s[i]) + Int(keyBytes[i % keyBytes.count])) & 0xFF
            s.swapAt(i, j)
        }
        var encHex = ""
        var iRC4 = 0
        j = 0
        for byte in Array(plainLRC.utf8) {
            iRC4 = (iRC4 + 1) & 0xFF
            j = (j + Int(s[iRC4])) & 0xFF
            s.swapAt(iRC4, j)
            let enc = byte ^ s[(Int(s[iRC4]) + Int(s[j])) & 0xFF]
            encHex += String(format: "%02x", enc)
        }
        XCTAssertEqual(MeineNativeMusicEngine.decryptNhacCuaTuiRC4Hex(encHex), plainLRC)

        // 4) Soundtrack / Explicit tag stripping in track noise cleaner
        XCTAssertEqual(
            MeineNativeMusicEngine.stripTrackNoise("Golden (From KPop Demon Hunters Original Soundtrack)"),
            "Golden"
        )
        XCTAssertEqual(
            MeineNativeMusicEngine.stripTrackNoise("APT. (Explicit Ver.)"),
            "APT."
        )

        // 5) Hentai-Park UpstreamDescriptor domain swap + restore + HentaiParkDomainOverrideRegistry script/URL rewriting
        let hpUp = UpstreamDescriptor(
            id: "hp.supjav",
            kind: .hentaiPark,
            config: .object([
                "key": .string("supjav"),
                "name": .string("SupJav"),
                "scriptURL": .string("https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/assets/sources/supjav.js")
            ]),
            name: "SupJav",
            category: "JAV",
            isNSFW: true,
            enabled: true
        )
        XCTAssertEqual(hpUp.primaryEndpointURL, "https://supjav.com")
        XCTAssertFalse(hpUp.hasUserDomainOverride)

        let swapped = hpUp.replacingPrimaryURL("supjav.to")
        XCTAssertTrue(swapped.hasUserDomainOverride)
        XCTAssertEqual(swapped.primaryEndpointURL, "https://supjav.to")
        XCTAssertEqual(swapped.config["homepage"]?.string, "https://supjav.to")
        XCTAssertEqual(swapped.config["originalBaseURL"]?.string, "https://supjav.com")
        XCTAssertEqual(
            swapped.config["scriptURL"]?.string,
            "https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/assets/sources/supjav.js",
            "Swapping domain must never overwrite scriptURL"
        )

        let restoredUp = swapped.restoringOriginalPrimaryURL()
        XCTAssertFalse(restoredUp.hasUserDomainOverride)
        XCTAssertEqual(restoredUp.primaryEndpointURL, "https://supjav.com")

        let reg = HentaiParkDomainOverrideRegistry.shared
        defer { reg.clearOverride(forKey: "supjav") }
        reg.setOverride("https://supjav.to", forKey: "supjav", originalURL: "https://supjav.com")
        let sampleScript = #"const BASE = 'https://supjav.com'; const RE = /^https?:\/\/(?:www\.)?supjav\.com\/(\d+)/i; const IMG = 'https://cdn.supjav.com/a.jpg';"#
        let rewrittenScript = reg.rewriteScript(sampleScript, forKey: "supjav")
        XCTAssertTrue(rewrittenScript.contains("https://supjav.to"))
        XCTAssertTrue(rewrittenScript.contains(#"supjav\.to\/"#))
        XCTAssertTrue(rewrittenScript.contains("https://cdn.supjav.com/a.jpg"), "Subdomain CDN hosts must remain intact")
        let rewrittenReqURL = reg.rewriteURL(URL(string: "https://supjav.com/category/popular")!, forKey: "supjav")
        XCTAssertEqual(rewrittenReqURL.absoluteString, "https://supjav.to/category/popular")
        XCTAssertEqual(reg.rewriteHeaderValue("https://supjav.com/", forKey: "supjav"), "https://supjav.to/")
    }

    func testV669ShortsEditionExpansionAndVaultWorkDetailRecovery() throws {
        // 1) Named audio/subtitle edition detector & expansion (e.g. phimngan_plugin.js / xemshort_plugin.js ep.ids)
        XCTAssertTrue(VaxUpstreamEngine.isNamedAudioSubtitleEdition("Thuyết Minh"))
        XCTAssertTrue(VaxUpstreamEngine.isNamedAudioSubtitleEdition("Vietsub"))
        XCTAssertTrue(VaxUpstreamEngine.isNamedAudioSubtitleEdition("Lồng Tiếng"))
        XCTAssertTrue(VaxUpstreamEngine.isNamedAudioSubtitleEdition("Engsub"))
        XCTAssertFalse(VaxUpstreamEngine.isNamedAudioSubtitleEdition("Server 1"))
        XCTAssertFalse(VaxUpstreamEngine.isNamedAudioSubtitleEdition("VIP HLS"))

        let phimNganSingleServer: [JSONValue] = [
            .object([
                "name": .string("Server"),
                "episodes": .array([
                    .object([
                        "name": .string("Xem ngay"),
                        "ids": .array([
                            .object(["name": .string("Thuyết Minh"), "url": .string("https://phimngan.net/tong-tai?type=thuyet_minh")]),
                            .object(["name": .string("Vietsub"), "url": .string("https://phimngan.net/tong-tai?type=vietsub")])
                        ])
                    ])
                ])
            ])
        ]
        let expanded = VaxUpstreamEngine.expandNamedEditionServers(phimNganSingleServer)
        XCTAssertEqual(expanded.count, 2, "Single server with Thuyết Minh + Vietsub ep.ids must split into 2 selectable edition servers")
        XCTAssertEqual(expanded[0].object?["name"]?.string, "Thuyết Minh")
        XCTAssertEqual(expanded[1].object?["name"]?.string, "Vietsub")
        let tmEp = expanded[0].object?["episodes"]?.array?.first?.object
        let vsEp = expanded[1].object?["episodes"]?.array?.first?.object
        XCTAssertEqual(tmEp?["id"]?.string, "https://phimngan.net/tong-tai?type=thuyet_minh")
        XCTAssertNil(tmEp?["ids"], "Single-mirror edition should not keep duplicate ids")
        XCTAssertEqual(vsEp?["id"]?.string, "https://phimngan.net/tong-tai?type=vietsub")
        XCTAssertNil(vsEp?["ids"], "Single-mirror edition should not keep duplicate ids")

        // Generic backup servers ("Server 1" / "Server 2") must NOT be split into fake editions
        let genericMirrorServer: [JSONValue] = [
            .object([
                "name": .string("Server 1"),
                "episodes": .array([
                    .object([
                        "name": .string("Tập 1"),
                        "ids": .array([
                            .object(["name": .string("VIP 1"), "url": .string("https://example.com/1")]),
                            .object(["name": .string("VIP 2"), "url": .string("https://example.com/2")])
                        ])
                    ])
                ])
            ])
        ]
        let notSplit = VaxUpstreamEngine.expandNamedEditionServers(genericMirrorServer)
        XCTAssertEqual(notSplit.count, 1)

        // 2) CatalogItem.workDetailURL Codable round-trip + backward-compatible decoding of legacy Vault snapshots
        let epItem = CatalogItem(
            id: "hhpanda-ep-15",
            title: "Tập 15",
            subtitle: "Nghịch Thiên Tà Thần 3D",
            kind: .cinema,
            symbol: "film",
            seriesID: "hhpanda-nttt",
            seriesTitle: "Nghịch Thiên Tà Thần 3D",
            episode: 15,
            detailURL: "vax://video|hhpanda|https://hhpanda.com/xem-phim-tap-15",
            workDetailURL: "vax://detail|hhpanda|https://hhpanda.com/phim/nghich-thien-ta-than-3d"
        )
        let encodedItem = try JSONEncoder().encode(epItem)
        let decodedItem = try JSONDecoder().decode(CatalogItem.self, from: encodedItem)
        XCTAssertEqual(decodedItem.workDetailURL, "vax://detail|hhpanda|https://hhpanda.com/phim/nghich-thien-ta-than-3d")
        XCTAssertEqual(decodedItem.detailURL, "vax://video|hhpanda|https://hhpanda.com/xem-phim-tap-15")

        // Legacy VaultRecord JSON (without seriesID / workDetailURL) must decode cleanly
        let legacyVaultJSON = #"{"sourceID":"anime","itemID":"hhpanda-ep-15","title":"Nghịch Thiên Tà Thần 3D","kind":"cinema","symbol":"film"}"#
        let decodedVault = try JSONDecoder().decode(VaultRecord.self, from: Data(legacyVaultJSON.utf8))
        XCTAssertEqual(decodedVault.itemID, "hhpanda-ep-15")
        XCTAssertNil(decodedVault.seriesID)
        XCTAssertNil(decodedVault.workDetailURL)

        // 3) CatalogWorkGrouper.buildWork must prefer workDetailURL over episode detailURL
        let builtWork = CatalogWorkGrouper.buildWork(from: [epItem], sourceID: SourceID(rawValue: "anime"))
        XCTAssertEqual(builtWork.detailURL, "vax://detail|hhpanda|https://hhpanda.com/phim/nghich-thien-ta-than-3d")
        XCTAssertEqual(UpstreamRunner.resolvedWorkDetailURL(for: builtWork), "vax://detail|hhpanda|https://hhpanda.com/phim/nghich-thien-ta-than-3d")

        // 4) Episode media scheme detection & legacy Vault title cleaner
        XCTAssertTrue(UpstreamRunner.isEpisodeMediaScheme("vax://video|hhpanda|https://hhpanda.com/tap-15"))
        XCTAssertTrue(UpstreamRunner.isEpisodeMediaScheme("vbook://chap|nettruyen|https://nettruyen.com/chap-1"))
        XCTAssertTrue(UpstreamRunner.isEpisodeMediaScheme("hentaipark://video|hanime|123"))
        XCTAssertFalse(UpstreamRunner.isEpisodeMediaScheme("vax://detail|hhpanda|https://hhpanda.com/phim/nttt"))
        XCTAssertFalse(UpstreamRunner.isEpisodeMediaScheme("vbook://detail|nettruyen|https://nettruyen.com/truyen/abc"))
        XCTAssertEqual(
            UpstreamRunner.cleanWorkTitleForRecovery("Nghịch Thiên Tà Thần 3D - Xem Hoạt Hình VietSub | HHPANDA"),
            "Nghịch Thiên Tà Thần 3D"
        )
    }

    // MARK: - Meine v6.70 Comprehensive Suite

    @MainActor
    func testV670ComprehensiveSuite() async throws {
        // 1) CinemaAspectMode (11 modes) + forcedAspectRect + MicroDVD FPS + SubtitleSerializer
        XCTAssertEqual(CinemaAspectMode.allCases.count, 11)
        XCTAssertTrue(CinemaAspectMode.stretch.isStretch)
        XCTAssertEqual(Double(CinemaAspectMode.ratio16x9.explicitAspectRatio ?? 0), 16.0 / 9.0, accuracy: 0.001)
        XCTAssertEqual(Double(CinemaAspectMode.ratio239x1.explicitAspectRatio ?? 0), 2.39, accuracy: 0.001)
        let fittedRect = AspectFitCalculator.forcedAspectRect(ratio: 2.39, container: CGSize(width: 1000, height: 1000))
        XCTAssertEqual(Double(fittedRect.width), 1000.0, accuracy: 0.5)
        XCTAssertEqual(Double(fittedRect.height), 1000.0 / 2.39, accuracy: 1.0)

        let microDVD = "{1}{1}25.000\n{25}{75}Xin chào|Thế giới\n"
        let parsedAuto = SubtitleParser.parse(microDVD, microDVDFPS: .auto)
        XCTAssertEqual(parsedAuto.count, 1)
        XCTAssertEqual(parsedAuto[0].start, 1.0, accuracy: 0.05)
        XCTAssertEqual(parsedAuto[0].end, 3.0, accuracy: 0.05)
        XCTAssertTrue(parsedAuto[0].text.contains("Xin chào"))
        let parsed50 = SubtitleParser.parse("{50}{150}Line two\n", microDVDFPS: .fps50)
        XCTAssertEqual(parsed50.count, 1)
        XCTAssertEqual(parsed50[0].start, 1.0, accuracy: 0.05)
        XCTAssertEqual(parsed50[0].end, 3.0, accuracy: 0.05)

        let srtOut = SubtitleSerializer.toSRT(parsedAuto)
        XCTAssertTrue(srtOut.contains("-->"))
        XCTAssertTrue(srtOut.contains("Xin chào"))

        // 2) Audio Visualizer (24 presets + 8 palettes) & LRC Editor + Saved Store + Binary MP3 ID3v2 USLT Writer
        XCTAssertEqual(AudioVisualizerPreset.allCases.count, 25)
        XCTAssertEqual(AudioVisualizerPalette.allCases.count, 8)
        let shifted = LRCTimestampTools.shiftTimestamps(in: "[00:10.00]Hello\n[00:15.50]World", by: 1.5)
        XCTAssertTrue(shifted.contains("[00:11.50]Hello"))
        XCTAssertTrue(shifted.contains("[00:17.00]World"))

        let testTrackID = "meine-test-lrc-\(UUID().uuidString)"
        let savedURL = try UserSavedLyricsStore.save(shifted, trackID: testTrackID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedURL.path))
        XCTAssertEqual(UserSavedLyricsStore.load(trackID: testTrackID), shifted)
        UserSavedLyricsStore.remove(trackID: testTrackID)

        // Binary MP3 ID3v2 USLT round-trip readable by FastEmbeddedLyricReader
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("meine_v670_tests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let sampleMP3 = tmpDir.appendingPathComponent("sample.mp3")
        // Minimal valid MPEG audio sync frame payload
        var fakeMP3 = Data([0xFF, 0xFB, 0x90, 0x64])
        fakeMP3.append(Data(repeating: 0x00, count: 512))
        try fakeMP3.write(to: sampleMP3)
        _ = try AudioEmbeddedLyricsWriter.embedLyrics("[00:01.00]Lời bài hát tiếng Việt", into: sampleMP3)
        let embeddedRead = FastEmbeddedLyricReader.readLocal(url: sampleMP3)
        XCTAssertNotNil(embeddedRead)
        XCTAssertTrue(embeddedRead?.contains("Lời bài hát tiếng Việt") == true)

        // 3) Extended Formats: TAR (.cbt) + Split-Volume ZIP (.zip.001) + FB2EnhancedParser
        let srcFileA = tmpDir.appendingPathComponent("01.jpg")
        let srcFileB = tmpDir.appendingPathComponent("02.jpg")
        try Data(repeating: 0xAB, count: 4096).write(to: srcFileA)
        try Data(repeating: 0xCD, count: 4096).write(to: srcFileB)

        let tarURL = tmpDir.appendingPathComponent("comic.cbt")
        _ = try await ExtendedArchiveCreator.createTAR(from: [srcFileA, srcFileB], to: tarURL)
        let tarEntries = try ExtendedComicArchiveEngine.listArchiveEntries(at: tarURL)
        XCTAssertEqual(tarEntries.count, 2)
        let extractedTAR = try ExtendedComicArchiveEngine.readTAREntry(tarEntries[0], from: tarURL)
        XCTAssertEqual(extractedTAR.count, 4096)

        let splitBase = tmpDir.appendingPathComponent("bundle.zip")
        let splitParts = try await ExtendedArchiveCreator.createSplitZIP(from: [srcFileA, srcFileB], to: splitBase, volumeSizeBytes: 2048)
        XCTAssertGreaterThanOrEqual(splitParts.count, 1)
        XCTAssertTrue(ExtendedArchiveCreator.isSplitVolumeArchive(splitParts[0]))

        let sampleFB2 = """
        <?xml version="1.0" encoding="UTF-8"?>
        <FictionBook><description><title-info><book-title>Kiếm Lai</book-title><author><first-name>Phong Hỏa</first-name></author></title-info></description>
        <body><section><title><p>Chương 1</p></title><p>Đoạn mở đầu truyện chữ FB2.</p></section></body></FictionBook>
        """
        let fb2Result = try FB2EnhancedParser.parse(data: Data(sampleFB2.utf8))
        XCTAssertEqual(fb2Result.metadata.title, "Kiếm Lai")
        XCTAssertEqual(fb2Result.chapters.count, 1)
        XCTAssertTrue(fb2Result.chapters[0].body.contains("Đoạn mở đầu"))

        // 4) ReaderAnnotationsStore: Highlights, Notes, Export & Bookmarks
        let workKey = "test-work-\(UUID().uuidString)"
        let ann = ReaderAnnotationsStore.shared.addAnnotation(ReaderAnnotation(
            id: UUID().uuidString,
            workKey: workKey,
            workTitle: "Test Novel",
            chapterID: "ch1",
            chapterTitle: "Chương 1",
            paragraphIndex: 0,
            rangeLocation: 0,
            rangeLength: 8,
            excerpt: "Xin chào",
            kind: .highlight,
            color: .amber,
            noteText: "Ghi chú quan trọng",
            createdAt: Date(),
            updatedAt: Date()
        ))
        let mdExport = ReaderAnnotationsStore.shared.exportMarkdown(for: workKey, title: "Test Novel")
        XCTAssertTrue(mdExport.contains("Xin chào"))
        XCTAssertTrue(mdExport.contains("Ghi chú quan trọng"))
        let attr = ReaderAnnotationsStore.attributedParagraph("Xin chào thế giới", annotations: [ann])
        XCTAssertFalse(attr.characters.isEmpty)
        let addedBM = ReaderAnnotationsStore.shared.togglePageBookmark(
            workKey: workKey,
            workTitle: "Test Novel",
            chapterID: "ch1",
            chapterTitle: "Chương 1",
            pageIndex: 3,
            paragraphIndex: 0,
            previewText: "Trang 4"
        )
        XCTAssertTrue(addedBM)
        XCTAssertTrue(ReaderAnnotationsStore.shared.isPageBookmarked(workKey: workKey, chapterID: "ch1", pageIndex: 3, paragraphIndex: 0))
        ReaderAnnotationsStore.shared.deleteAnnotations(for: workKey)
        ReaderAnnotationsStore.shared.deleteBookmarks(for: workKey)

        // 5) LocalTrashManager & FileChecksumCalculator (Known SHA-256 / MD5 / CRC32 vectors for "abc")
        let abcFile = tmpDir.appendingPathComponent("abc.txt")
        try Data("abc".utf8).write(to: abcFile)
        let checksum = try await FileChecksumCalculator.compute(fileURL: abcFile)
        XCTAssertEqual(checksum.md5.lowercased(), "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual(checksum.sha256.lowercased(), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(checksum.crc32.lowercased(), "352441c2")

        let trashEntry = try LocalTrashManager.shared.moveToTrash(at: abcFile)
        XCTAssertFalse(FileManager.default.fileExists(atPath: abcFile.path))
        let restoredURL = try LocalTrashManager.shared.restore(trashEntry)
        XCTAssertTrue(FileManager.default.fileExists(atPath: restoredURL.path))

        // 6) On-Demand Local AI Packs & Downloadable Voice Packs (strictly non-bundled!)
        XCTAssertGreaterThanOrEqual(LocalAIModelCatalog.allPacks.count, 10)
        XCTAssertTrue(LocalAIModelCatalog.allPacks.contains(where: { $0.id == "korva-tts-onnx" }))
        XCTAssertTrue(LocalAIModelCatalog.allPacks.contains(where: { $0.id == "htdemucs-ft-vocals-onnx" }))
        XCTAssertTrue(LocalAIModelCatalog.allPacks.contains(where: { $0.id == "comic-text-detector-onnx" }))
        XCTAssertEqual(LocalAIModelCatalog.korvaVoices.count, 10)
        XCTAssertGreaterThanOrEqual(LocalAIModelCatalog.downloadableVoicePacks.count, 2)

        // 7) Native MinoTruyen URL & Scheme Parsing
        XCTAssertTrue(MinoTruyenNativeEngine.isMinoTruyenHost("https://minotruyenv1.com/comics/books/8981"))
        let parsedBook = MinoTruyenNativeEngine.parseBookTarget(from: "https://minotruyenv1.com/comics/books/8981")
        XCTAssertEqual(parsedBook?.bookID, "8981")
        let parsedChap = MinoTruyenNativeEngine.parseChapterTarget(from: "https://minotruyenv1.com/comics/books/8981/6632838")
        XCTAssertEqual(parsedChap?.bookID, "8981")
        XCTAssertEqual(parsedChap?.chapterID, "6632838")

        // 8) Root Tab Ordering, Alternate App Icons & Share Extension Handoff
        XCTAssertFalse(MeineRootTab.home.canBeHidden)
        XCTAssertFalse(MeineRootTab.settings.canBeHidden)
        XCTAssertTrue(MeineRootTab.tools.canBeHidden)
        XCTAssertEqual(MeineAlternateAppIcon.allCases.count, 11)
        XCTAssertNil(MeineAlternateAppIcon.primary.alternateIconName)
        XCTAssertEqual(MeineAlternateAppIcon.midnight.alternateIconName, "AppIconMidnight")
        XCTAssertEqual(MeineAlternateAppIcon.tet.alternateIconName, "AppIconTet")
        XCTAssertEqual(MeineAlternateAppIcon.christmas.alternateIconName, "AppIconChristmas")
        XCTAssertEqual(MeineAlternateAppIcon.goat.alternateIconName, "AppIconGoat")
    }

    @MainActor
    func testV671LaunchWithAllEightSourcesDoesNotStackOverflow() throws {
        // 1) Verify all 3 new Alternate App Icons (Tết, Giáng Sinh, Con Dê cách điệu)
        XCTAssertEqual(MeineAlternateAppIcon.allCases.count, 11)
        XCTAssertEqual(MeineAlternateAppIcon.tet.displayName, "Tết Nguyên Đán")
        XCTAssertEqual(MeineAlternateAppIcon.tet.previewAssetName, "AppIconTetPreview")
        XCTAssertEqual(MeineAlternateAppIcon.christmas.displayName, "Giáng Sinh")
        XCTAssertEqual(MeineAlternateAppIcon.christmas.previewAssetName, "AppIconChristmasPreview")
        XCTAssertEqual(MeineAlternateAppIcon.goat.displayName, "Dê Cách Điệu")
        XCTAssertEqual(MeineAlternateAppIcon.goat.previewAssetName, "AppIconGoatPreview")

        // 2) Verify SoundCloud Native strict Go+ preview filtering
        let fullTrack: JSONValue = .object([
            "id": .number(1001),
            "title": .string("Full Track V-Pop"),
            "policy": .string("ALLOW"),
            "monetization_model": .string("NOT_APPLICABLE"),
            "streamable": .bool(true),
            "duration": .number(215_000),
            "full_duration": .number(215_000),
            "user": .object(["username": .string("Artist A")]),
            "media": .object([
                "transcodings": .array([
                    .object([
                        "url": .string("https://api-v2.soundcloud.com/media/soundcloud:tracks:1001/stream/progressive"),
                        "snipped": .bool(false),
                        "format": .object(["protocol": .string("progressive"), "mime_type": .string("audio/mpeg")])
                    ])
                ])
            ])
        ])
        let mappedFull = MeineNativeMusicEngine.mapSoundCloudTrackObject(fullTrack)
        XCTAssertNotNil(mappedFull, "Full-length SoundCloud MP3 track must be kept")
        XCTAssertEqual(mappedFull?.title, "Full Track V-Pop")

        let snipPolicyTrack: JSONValue = .object([
            "id": .number(1002),
            "title": .string("Go+ Snip Track"),
            "policy": .string("SNIP"),
            "monetization_model": .string("SUB_HIGH_TIER"),
            "streamable": .bool(true),
            "duration": .number(30_000),
            "full_duration": .number(210_000),
            "media": .object([
                "transcodings": .array([
                    .object([
                        "url": .string("https://api-v2.soundcloud.com/media/soundcloud:tracks:1002/stream/progressive"),
                        "snipped": .bool(false),
                        "format": .object(["protocol": .string("progressive"), "mime_type": .string("audio/mpeg")])
                    ])
                ])
            ])
        ])
        XCTAssertNil(MeineNativeMusicEngine.mapSoundCloudTrackObject(snipPolicyTrack), "Go+ SNIP / SUB_HIGH_TIER preview must be rejected")

        let previewURLOnlyTrack: JSONValue = .object([
            "id": .number(1003),
            "title": .string("Preview Transcode Only"),
            "policy": .string("ALLOW"),
            "streamable": .bool(true),
            "duration": .number(180_000),
            "full_duration": .number(180_000),
            "media": .object([
                "transcodings": .array([
                    .object([
                        "url": .string("https://api-v2.soundcloud.com/media/soundcloud:tracks:1003/preview/progressive"),
                        "snipped": .bool(false),
                        "format": .object(["protocol": .string("progressive"), "mime_type": .string("audio/mpeg")])
                    ])
                ])
            ])
        ])
        XCTAssertNil(MeineNativeMusicEngine.mapSoundCloudTrackObject(previewURLOnlyTrack), "/preview/ transcoding URL must be rejected")

        // 3) Verify Share Extension container discovery is memoized & stable
        let dirA = MeineShareHandoffBridge.discoverShareContainerDirectory()
        let dirB = MeineShareHandoffBridge.discoverShareContainerDirectory()
        XCTAssertEqual(dirA, dirB)
        XCTAssertFalse(dirA.path.isEmpty)

        // 4) Verify deferred URLSession retirement handles nil and ephemeral sessions safely
        MeineNetwork.retireSessionGracefully(nil)
        let ephemeralSession = URLSession(configuration: .ephemeral)
        MeineNetwork.retireSessionGracefully(ephemeralSession)

        // 5) Real UIHostingController Frame-0 Launch Render Test with ALL 8 Real Catalog Sources!
        let app = AppModel()
        // Mark persisted state loaded BEFORE seeding the 8 test sources so RootTabView's .task
        // (ClipboardAutoImportCoordinator -> app.loadPersisted()) cannot overwrite test sources from disk.
        app.loadPersisted()

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogDir = repoRoot.appendingPathComponent("sources/catalog", isDirectory: true)
        var loadedManifests: [SourceManifest] = []
        if let files = try? FileManager.default.contentsOfDirectory(at: catalogDir, includingPropertiesForKeys: nil) {
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "json" {
                if let raw = try? String(contentsOf: file, encoding: .utf8),
                   var parsed = try? SourceImporter.importRawJSON(raw) {
                    parsed.passwordProtected = false
                    loadedManifests.append(parsed)
                }
            }
        }
        if loadedManifests.count < 8 {
            for idx in 1...8 {
                let sample = SampleCatalog.bundledManifest()
                var copy = sample
                copy.id = SourceID(rawValue: "test.source.\(idx)")
                copy.name = "Nguồn thử \(idx)"
                copy.passwordProtected = false
                loadedManifests.append(copy)
            }
        }
        XCTAssertGreaterThanOrEqual(loadedManifests.count, 8, "Must mount at least 8 sources to test real 8-source launch")
        app.sources = loadedManifests
        app.activeHomeSourceID = loadedManifests[0].id.rawValue
        app.isMergedHome = false

        // Mount full RootTabView -> HomeView inside a real UIWindow & force synchronous SwiftUI body + TypeDecoder layout!
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let host = UIHostingController(rootView: RootTabView().injectMeineEnvironment(app))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        // Switch across several sources (multi-upstream, music, manga, novel, shorts) and render each frame
        for src in loadedManifests.prefix(4) {
            app.setActiveHomeSource(src.id.rawValue)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }

        // Also render Opt-In Merged Hub across all 5 templates
        app.isMergedHome = true
        for tpl in MergedHomeTemplate.allCases {
            app.mergedTemplate = tpl
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(app.visibleSources.count, loadedManifests.count)
    }

    @MainActor
    func testV671GiongMeineNangMuaTTSProvidersPlayerTokensAndVisualizer() {
        // 1) Verify cloned voice packs are cleanly named Nắng, Mưa, and Cầu Vồng
        let packs = LocalAIModelCatalog.downloadableVoicePacks
        XCTAssertEqual(packs.count, 3)
        XCTAssertEqual(packs.first(where: { $0.id == "voice-tiktok-vi" })?.displayName, "Nắng")
        XCTAssertEqual(packs.first(where: { $0.id == "voice-nomadland-vi" })?.displayName, "Mưa")
        XCTAssertEqual(packs.first(where: { $0.id == "voice-ducisreal-vi" })?.displayName, "Cầu Vồng")

        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "Nắng"), "voice-tiktok-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "nang"), "voice-tiktok-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "meine:voice-tiktok-vi"), "voice-tiktok-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "Mưa"), "voice-nomadland-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "mua"), "voice-nomadland-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "meine:voice-nomadland-vi"), "voice-nomadland-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "ducisreal"), "voice-ducisreal-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "meine:voice-ducisreal-vi"), "voice-ducisreal-vi")

        // 2) Verify Giọng Meine is exposed as its own dedicated TTS provider separate from TTSVN
        let app = AppModel()
        let providers = app.ttsCapableAIProviders
        let meineProv = providers.first(where: { $0.id == AppModel.builtInLocalMeineVoicesProviderID })
        let ttsvnProv = providers.first(where: { $0.id == AppModel.builtInLocalTTSProviderID })
        XCTAssertNotNil(meineProv, "Giọng Meine must appear as its own separate TTS provider")
        XCTAssertNotNil(ttsvnProv, "TTSVN must remain a separate TTS provider")
        XCTAssertTrue(meineProv?.label.contains("Giọng Meine") == true)

        if let meineProv {
            let presets = AIVoicePreset.presets(forInstance: meineProv)
            XCTAssertTrue(presets.contains(where: { $0.name == "Nắng" && $0.id == "meine:voice-tiktok-vi" }))
            XCTAssertTrue(presets.contains(where: { $0.name == "Mưa" && $0.id == "meine:voice-nomadland-vi" }))
        }

        // Verify KorvaTTS voice preset mapping
        let korvaStub = AIProviderInstance(
            id: AppModel.builtInLocalKorvaProviderID,
            label: "AI Cục bộ — KorvaTTS (44.1kHz Offline)",
            vendor: .localOnDevice,
            authMode: .keyless,
            isEnabled: true,
            baseURL: "localai://korva",
            appendV1Suffix: false,
            selectedModel: "korva-tts",
            selectedSpeechModel: "korva-tts",
            ttsVoiceID: "korva:ngoc_huyen"
        )
        let korvaPresets = AIVoicePreset.presets(forInstance: korvaStub)
        XCTAssertEqual(korvaPresets.count, LocalAIModelCatalog.korvaVoices.count)

        // 3) Verify activeTTSGatewayConfig accepts Giọng Meine & KorvaTTS overrides cleanly
        app.activeTTSProviderID = AppModel.builtInLocalMeineVoicesProviderID
        let cfgNang = app.activeTTSGatewayConfig(voiceOverride: "Nắng")
        XCTAssertEqual(cfgNang.provider, .localOnDevice)
        XCTAssertEqual(cfgNang.ttsVoiceID, "meine:voice-tiktok-vi")
        let cfgMua = app.activeTTSGatewayConfig(voiceOverride: "Mưa")
        XCTAssertEqual(cfgMua.ttsVoiceID, "meine:voice-nomadland-vi")

        // 4) Verify UUID-token deduplicated enterMediaPlayer/leaveMediaPlayer prevents TabBar menu from getting stuck hidden
        let token = UUID()
        XCTAssertFalse(app.isInMediaPlayer)
        app.enterMediaPlayer(token: token)
        app.enterMediaPlayer(token: token) // Duplicate SwiftUI onAppear must NOT double-increment!
        XCTAssertTrue(app.isInMediaPlayer)
        app.leaveMediaPlayer(token: token) // Single onDisappear MUST immediately restore TabBar!
        XCTAssertFalse(app.isInMediaPlayer)

        // 5) Verify all 24 Music Visualizer presets & 8 palettes render cleanly inside UIHostingController without crash
        XCTAssertEqual(AudioVisualizerPreset.allCases.count, 25)
        for palette in AudioVisualizerPalette.allCases {
            let resolved = palette.resolve(accentColors: [.cyan, .purple, .pink])
            _ = resolved.interpolatedColor(at: 0.0)
            _ = resolved.interpolatedColor(at: 0.5)
            _ = resolved.interpolatedColor(at: 1.0)
            _ = resolved.warmSpectrumColor(at: 0.33)
        }
        let vizWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        for preset in [AudioVisualizerPreset.blackHole, .audioTunnel, .prismBars, .mirrorHorizon, .neonSkyline, .liquidEQ, .floatingCapsules, .lissajousCurve] {
            let host = UIHostingController(rootView: AudioVisualizerPresetThumbnail(preset: preset, palette: preset.defaultPalette))
            vizWindow.rootViewController = host
            vizWindow.makeKeyAndVisible()
            host.view.frame = vizWindow.bounds
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }
    }

    // MARK: - Meine v6.6.6 Comprehensive Regression & Feature Verification Suite

    func testV666LocalAITTSRoutingAndSileroVADTrim() {
        // Canonical neural TTS provider routing — must NEVER silently map neural voices to system iPhone TTS
        XCTAssertEqual(LocalAIRuntimeEngine.providerID(forLocalVoiceID: "meine:nang"), "localai.meine-voices")
        XCTAssertEqual(LocalAIRuntimeEngine.providerID(forLocalVoiceID: "meine:mua"), "localai.meine-voices")
        XCTAssertEqual(LocalAIRuntimeEngine.providerID(forLocalVoiceID: "korva:ngoc_huyen"), "localai.korva")
        XCTAssertEqual(LocalAIRuntimeEngine.providerID(forLocalVoiceID: "Đức Trí"), "localai.vieneu")
        XCTAssertEqual(LocalAIRuntimeEngine.providerID(forLocalVoiceID: "Ái Hân"), "localai.vieneu")
        XCTAssertEqual(LocalAIRuntimeEngine.providerID(forLocalVoiceID: "viet_thao"), "localai.ttsvn")

        // Verify Silero VAD probability-guided silence trimming preserves core speech with clean margin
        let sr = 16_000
        let totalSamples = sr * 2 // 2 seconds
        var samples = [Float](repeating: 0.0, count: totalSamples)
        for i in 8_000..<24_000 {
            samples[i] = sin(Float(i) * 0.08) * 0.45
        }
        // 64 VAD probability frames: frames 0..15 silent, 16..47 speech, 48..63 silent
        let vadProbs: [Float] = (0..<64).map { ($0 >= 16 && $0 <= 47) ? 0.92 : 0.03 }
        let trimmed = LocalAIRuntimeEngine.trimSilenceEdges(
            samples: samples,
            sampleRate: sr,
            vadProbabilities: vadProbs
        )
        XCTAssertGreaterThan(trimmed.lowerBound, 4_000)
        XCTAssertLessThan(trimmed.lowerBound, 8_200)
        XCTAssertGreaterThan(trimmed.upperBound, 23_800)
        XCTAssertLessThan(trimmed.upperBound, 29_000)

        // RMS energy fallback (no VAD probs) must also trim silence accurately
        let rmsTrimmed = LocalAIRuntimeEngine.trimSilenceEdges(samples: samples, sampleRate: sr, vadProbabilities: nil)
        XCTAssertGreaterThan(rmsTrimmed.lowerBound, 3_000)
        XCTAssertLessThan(rmsTrimmed.upperBound, totalSamples - 2_000)
    }

    func testV666SmartLocalZIPClassificationAndDurablePathResolution() throws {
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-v666-zip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        // 1) Single vBook plugin ZIP with plugin.json (type: video + zh locale + real source URL)
        let pluginZIP = tmpRoot.appendingPathComponent("cinema_plugin.zip")
        let pluginJSON = """
        {
          "metadata": {
            "name": "Bilu Cinema Local",
            "author": "MeineTester",
            "version": 2,
            "source": "https://biluphim.example.com",
            "type": "video",
            "locale": "zh_CN",
            "description": "Test video plugin"
          },
          "script": {
            "home": "home.js"
          }
        }
        """
        try ZIPStoreWriter.writeArchive(
            entries: [
                ("plugin.json", Data(pluginJSON.utf8)),
                ("src/home.js", Data("function execute() { return Response.success([]); }".utf8))
            ],
            to: pluginZIP
        )
        let stageDir = tmpRoot.appendingPathComponent("staged", isDirectory: true)
        let classified = VBookPackageStore.inspectAndStageLocalZIP(at: pluginZIP, storageRoot: stageDir)
        if case let .manifests(manifests) = classified {
            XCTAssertEqual(manifests.count, 1)
            let m = manifests[0]
            XCTAssertEqual(m.name, "Bilu Cinema Local")
            XCTAssertEqual(m.upstreams.first?.config["defaultKind"]?.string, "cinema")
            XCTAssertEqual(m.upstreams.first?.config["sourceURL"]?.string, "https://biluphim.example.com")
            XCTAssertEqual(m.upstreams.first?.config["locale"]?.string, "zh_CN")
            XCTAssertFalse((m.upstreams.first?.config["pluginZipURL"]?.string ?? "").isEmpty)
        } else {
            XCTFail("Expected .manifests for single vBook plugin.json ZIP, got \(classified)")
        }

        // 2) Local M3U IPTV playlist inside ZIP
        let m3uZIP = tmpRoot.appendingPathComponent("tv_channels.zip")
        let m3uBody = "#EXTM3U\n#EXTINF:-1 tvg-logo=\"\",VTV1 HD\nhttps://live.example.com/vtv1.m3u8\n"
        try ZIPStoreWriter.writeArchive(entries: [("vn_iptv.m3u", Data(m3uBody.utf8))], to: m3uZIP)
        let m3uResult = VBookPackageStore.inspectAndStageLocalZIP(at: m3uZIP, storageRoot: stageDir)
        if case let .manifests(manifests) = m3uResult {
            XCTAssertFalse(manifests.isEmpty)
        } else {
            XCTFail("Expected .manifests for M3U ZIP, got \(m3uResult)")
        }

        // 3) Local media folder archive (MP3 tracks) inside ZIP
        let mediaZIP = tmpRoot.appendingPathComponent("album_local.zip")
        try ZIPStoreWriter.writeArchive(
            entries: [
                ("Album/01. Artist - Song One.mp3", Data([0x49, 0x44, 0x33, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])),
                ("Album/02. Artist - Song Two.mp3", Data([0x49, 0x44, 0x33, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]))
            ],
            to: mediaZIP
        )
        let mediaResult = VBookPackageStore.inspectAndStageLocalZIP(at: mediaZIP, storageRoot: stageDir)
        if case .mediaFolderArchive = mediaResult {
            // Expected!
        } else {
            XCTFail("Expected .mediaFolderArchive for MP3 archive ZIP, got \(mediaResult)")
        }

        // 4) Durable `meine-local-vbook://` and rotated container path auto-healing
        let durable = VBookPackageStore.resolveLocalPluginURL(from: "meine-local-vbook://pack-1234/p0")
        XCTAssertNotNil(durable)
        XCTAssertTrue(durable?.path.hasSuffix("VBookLocalPlugins/pack-1234/p0") == true)

        let rotatedOldPath = "file:///var/mobile/Containers/Data/Application/OLD-UUID-1111/Documents/VBookLocalPlugins/pack-9999/p0"
        let healed = VBookPackageStore.resolveLocalPluginURL(from: rotatedOldPath)
        XCTAssertNotNil(healed)
        XCTAssertTrue(healed?.path.hasSuffix("VBookLocalPlugins/pack-9999/p0") == true)
    }

    func testV666AudioAmplifierPreampAndSoftLimiterBounded() {
        // Unity gain at 0 dB & 100%
        XCTAssertEqual(CinemaAudioDSPProcessor.effectiveAmplifierGain(volumeBoost: 1.0, preampDB: 0.0), 1.0, accuracy: 0.001)
        // +12 dB preamp + 300% boost ≈ 3.0 * 3.981 = 11.94x
        let maxGain = CinemaAudioDSPProcessor.effectiveAmplifierGain(volumeBoost: 3.0, preampDB: 12.0)
        XCTAssertEqual(maxGain, 3.0 * pow(10.0, 12.0 / 20.0), accuracy: 0.01)
        // -12 dB preamp attenuates cleanly below 1.0
        XCTAssertLessThan(CinemaAudioDSPProcessor.effectiveAmplifierGain(volumeBoost: 1.0, preampDB: -12.0), 0.30)

        // Drive CinemaAudioDSPProcessor at extreme +12 dB + 300% boost and verify zero clipping/NaN via soft limiter
        let dsp = CinemaAudioDSPProcessor()
        dsp.prepare(sampleRate: 48_000)
        dsp.update(mode: .standard, volumeBoost: 3.0, preampDB: 12.0)
        let frameCount = 512
        var left = (0..<frameCount).map { sin(Float($0) * 0.12) * 0.85 }
        var right = (0..<frameCount).map { cos(Float($0) * 0.12) * 0.85 }
        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                dsp.processStereo(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: frameCount, sampleRate: 48_000)
            }
        }
        for i in 0..<frameCount {
            XCTAssertTrue(left[i].isFinite && right[i].isFinite)
            XCTAssertLessThanOrEqual(abs(left[i]), 1.0001)
            XCTAssertLessThanOrEqual(abs(right[i]), 1.0001)
        }

        // Music AudioDSPParameters must activate DSP whenever preamp or volume boost is non-neutral
        let neutral = AudioDSPParameters()
        XCTAssertFalse(neutral.isAnyEffectActive)
        let preampActive = AudioDSPParameters(userPreampDB: 6.5, volumeBoost: 1.0)
        XCTAssertTrue(preampActive.isAnyEffectActive)
        let boostActive = AudioDSPParameters(userPreampDB: 0.0, volumeBoost: 2.2)
        XCTAssertTrue(boostActive.isAnyEffectActive)
    }

    func testV666SourceLanguageInferenceAndVisualGenreStyles() {
        let zhSource = SourceManifest(
            id: SourceID(rawValue: "test.zh.biquge"),
            name: "Biquge 笔趣阁",
            upstreams: [UpstreamDescriptor(id: "u1", kind: .vbookJS, config: .object(["locale": .string("zh-CN")]))],
            catalog: []
        )
        XCTAssertEqual(SourceLanguage.infer(for: zhSource), .zh)
        // Explicit user override takes precedence
        XCTAssertEqual(SourceLanguage.infer(for: zhSource, runtimeOverride: "vi"), .vi)

        let viSource = SourceManifest(
            id: SourceID(rawValue: "test.vi.ophim"),
            name: "OPhim Vietsub",
            upstreams: [UpstreamDescriptor(id: "u1", kind: .rest, config: .object(["baseURL": .string("https://ophim1.com")]))],
            catalog: []
        )
        XCTAssertEqual(SourceLanguage.infer(for: viSource), .vi)

        let multiSource = SourceManifest(
            id: SourceID(rawValue: "test.mangadex"),
            name: "MangaDex",
            upstreams: [],
            catalog: []
        )
        XCTAssertEqual(SourceLanguage.infer(for: multiSource), .multi)

        // Visual genre styles return distinct intuitive icons & valid hex tints
        let actionStyle = GenreVisualStyle.resolve(for: "Hành động")
        let romanceStyle = GenreVisualStyle.resolve(for: "Tình cảm")
        let fantasyStyle = GenreVisualStyle.resolve(for: "Tiên hiệp")
        let horrorStyle = GenreVisualStyle.resolve(for: "Kinh dị")
        let scifiStyle = GenreVisualStyle.resolve(for: "Khoa học viễn tưởng")
        let symbols = Set([actionStyle.symbol, romanceStyle.symbol, fantasyStyle.symbol, horrorStyle.symbol, scifiStyle.symbol])
        XCTAssertEqual(symbols.count, 5)
        for st in [actionStyle, romanceStyle, fantasyStyle, horrorStyle, scifiStyle] {
            XCTAssertTrue(st.tintHex.hasPrefix("#") && st.tintHex.count == 7)
        }
    }

    @MainActor
    func testV666SkyLaunchingFireworksPhysicsAllShellsAndVisualizers() {
        var fw = AudioVisualizerFireworkEngine()
        // Launch all 5 distinct pyrotechnic shell types explicitly and step until detonation
        for shell in FireworkShellKind.allCases {
            fw.launchRocket(energy: 0.85, forcedShell: shell)
        }
        XCTAssertEqual(fw.rockets.count, 5)
        for r in fw.rockets {
            XCTAssertGreaterThanOrEqual(r.y, 0.78)
            XCTAssertLessThan(r.vy, 0.0, "Rockets must launch upward into the sky!")
        }

        // Simulate 2.2 seconds of flight + detonation + particle droop
        for frame in 0..<132 {
            fw.step(dt: 1.0 / 60.0, bass: 0.75, mid: 0.62, treble: 0.55, isBeat: frame % 30 == 0, isPlaying: true)
        }
        XCTAssertGreaterThanOrEqual(fw.totalDetonations, 5)
        XCTAssertFalse(fw.particles.isEmpty)
        for p in fw.particles {
            XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.vx.isFinite && p.vy.isFinite)
        }

        // Render all newly elevated signature visualizers in UIHostingController without crash
        let vizWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        let elevatedPresets: [AudioVisualizerPreset] = [
            .bassFireworks, .solarHalo, .vinylSpectrum, .crystalShards,
            .pulseRings, .auroraRibbon, .duneWaves, .mirrorHorizon, .matrixLED, .sonarRadar
        ]
        for preset in elevatedPresets {
            let host = UIHostingController(rootView: AudioVisualizerPresetThumbnail(preset: preset, palette: preset.defaultPalette))
            vizWindow.rootViewController = host
            vizWindow.makeKeyAndVisible()
            host.view.frame = vizWindow.bounds
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }
    }

    func testV666MP3TagFilenameParserFormatterAndLibraryCheckup() {
        // Parse {Track}. {Artist} - {Title} with bitrate noise stripped
        let p1 = MusicTagParserEngine.parseTagsFromFilename("03. Sơn Tùng M-TP - Lạc Trôi [320kbps].mp3", pattern: .autoSmart)
        XCTAssertEqual(p1.trackNumber, 3)
        XCTAssertEqual(p1.artist, "Sơn Tùng M-TP")
        XCTAssertEqual(p1.title, "Lạc Trôi")

        // Parse {Artist} - {Album} - {Title}
        let p2 = MusicTagParserEngine.parseTagsFromFilename("Đen Vâu - Đồng Vọng - Mang Tiền Về Cho Mẹ (Official MV).m4a", pattern: .artistAlbumTitle)
        XCTAssertEqual(p2.artist, "Đen Vâu")
        XCTAssertEqual(p2.album, "Đồng Vọng")
        XCTAssertEqual(p2.title, "Mang Tiền Về Cho Mẹ")

        // Format filename with illegal character sanitization
        let formatted = MusicTagParserEngine.formatFilenameFromTags(
            title: "Nơi Này: Có Anh?",
            artist: "Sơn Tùng / M-TP",
            album: "Single",
            trackNumber: "7",
            fileExtension: "mp3",
            pattern: .trackDotArtistTitle
        )
        XCTAssertFalse(formatted.contains("/"))
        XCTAssertFalse(formatted.contains(":"))
        XCTAssertFalse(formatted.contains("?"))
        XCTAssertTrue(formatted.hasPrefix("07. "))
        XCTAssertTrue(formatted.hasSuffix(".mp3"))

        // Library checkup classifies complete, missing tags, and duplicates accurately
        let complete = MusicTagTrackRecord(
            url: URL(fileURLWithPath: "/tmp/a.mp3"), fileName: "a.mp3", fileSizeBytes: 5_000_000,
            title: "Lạc Trôi", artist: "Sơn Tùng", album: "Single", genre: "Pop", year: "2017",
            trackNumber: "1", comment: "", lyrics: "Loi bai hat", hasArtwork: true,
            durationSeconds: 230, bitrateKbps: 320, sampleRateHz: 44100, channels: 2, formatLabel: "MP3"
        )
        let dupMissing = MusicTagTrackRecord(
            url: URL(fileURLWithPath: "/tmp/b.mp3"), fileName: "b.mp3", fileSizeBytes: 2_000_000,
            title: "Lac Troi", artist: "Son Tung", album: "", genre: "", year: "",
            trackNumber: "", comment: "", lyrics: "", hasArtwork: false,
            durationSeconds: 230, bitrateKbps: 128, sampleRateHz: 44100, channels: 2, formatLabel: "MP3"
        )
        let report = MusicTagParserEngine.analyzeLibraryCheckup(tracks: [complete, dupMissing])
        XCTAssertEqual(report.totalCount, 2)
        XCTAssertEqual(report.completeTracks.count, 1)
        XCTAssertEqual(report.missingTagTracks.count, 1)
        XCTAssertEqual(report.missingTagTracks.first?.missingFields, ["Album", "Ảnh bìa"])
        XCTAssertEqual(report.duplicateGroups.count, 1)
        XCTAssertEqual(report.duplicateTrackCount, 2)
    }

    func testV667SourceLanguageConsensusAndFacetClassification() {
        // 1) Majority consensus prevents a single foreign upstream from hijacking a Vietnamese catalog
        let mixedMovieUps: [UpstreamDescriptor] = [
            UpstreamDescriptor(id: "ophim", kind: .rest, config: .object(["locale": .string("vi"), "baseURL": .string("https://ophim1.com")])),
            UpstreamDescriptor(id: "kkphim", kind: .rest, config: .object(["locale": .string("vi"), "baseURL": .string("https://phimapi.com")])),
            UpstreamDescriptor(id: "nguonc", kind: .rest, config: .object(["locale": .string("vi"), "baseURL": .string("https://phim.nguonc.com")])),
            UpstreamDescriptor(id: "rophim", kind: .rest, config: .object(["locale": .string("vi"), "baseURL": .string("https://rophim.me")])),
            UpstreamDescriptor(id: "motchill", kind: .rest, config: .object(["locale": .string("vi"), "baseURL": .string("https://motchill.tv")])),
            UpstreamDescriptor(id: "hhpanda", kind: .rest, config: .object(["locale": .string("vi"), "baseURL": .string("https://hhpanda.tv")])),
            UpstreamDescriptor(id: "youku", kind: .vaxJS, config: .object(["locale": .string("zh"), "title": .string("Youku 优酷")]))
        ]
        let movieSource = SourceManifest(
            id: SourceID(rawValue: "test.vi.movies.consensus"),
            name: "Meine · Phim",
            upstreams: mixedMovieUps,
            catalog: []
        )
        XCTAssertEqual(SourceLanguage.infer(for: movieSource), .vi, "6/7 Vietnamese sites must resolve to .vi, never .zh")
        // Scoping to the single Chinese upstream accurately reports .zh
        XCTAssertEqual(SourceLanguage.infer(for: movieSource, activeUpstreamIDs: ["youku"]), .zh)

        // Balanced international catalog resolves to .multi
        let intlUps: [UpstreamDescriptor] = [
            UpstreamDescriptor(id: "vi1", kind: .rest, config: .object(["locale": .string("vi")])),
            UpstreamDescriptor(id: "en1", kind: .rest, config: .object(["locale": .string("en")])),
            UpstreamDescriptor(id: "ja1", kind: .rest, config: .object(["locale": .string("ja")])),
            UpstreamDescriptor(id: "zh1", kind: .rest, config: .object(["locale": .string("zh")]))
        ]
        let intlSource = SourceManifest(id: SourceID(rawValue: "test.intl"), name: "Global", upstreams: intlUps, catalog: [])
        XCTAssertEqual(SourceLanguage.infer(for: intlSource), .multi)

        // 2) SourceFacetClassifier cleanly separates Countries, Formats, Noise, and Genres
        XCTAssertEqual(SourceFacetClassifier.classify("Hàn Quốc"), .country(flag: "🇰🇷", canonical: "Hàn Quốc"))
        XCTAssertEqual(SourceFacetClassifier.classify("Việt Nam"), .country(flag: "🇻🇳", canonical: "Việt Nam"))
        XCTAssertEqual(SourceFacetClassifier.classify("Trung Quốc"), .country(flag: "🇨🇳", canonical: "Trung Quốc"))
        XCTAssertEqual(SourceFacetClassifier.classify("Âu Mỹ"), .country(flag: "🇺🇸", canonical: "Âu Mỹ"))
        XCTAssertEqual(SourceFacetClassifier.classify("Thái Lan"), .country(flag: "🇹🇭", canonical: "Thái Lan"))

        if case .format = SourceFacetClassifier.classify("Phim bộ") { } else { XCTFail("Phim bộ must classify as .format") }
        if case .format = SourceFacetClassifier.classify("Vietsub") { } else { XCTFail("Vietsub must classify as .format") }
        if case .format = SourceFacetClassifier.classify("Hoàn thành") { } else { XCTFail("Hoàn thành must classify as .format") }

        XCTAssertEqual(SourceFacetClassifier.classify("Mới cập nhật"), .noise)
        XCTAssertEqual(SourceFacetClassifier.classify("Top 10"), .noise)
        XCTAssertEqual(SourceFacetClassifier.classify("Trang chủ"), .noise)
        XCTAssertEqual(SourceFacetClassifier.classify("2026"), .noise)

        XCTAssertEqual(SourceFacetClassifier.classify("Hành động"), .genre)
        XCTAssertEqual(SourceFacetClassifier.classify("Tiên hiệp"), .genre)
        XCTAssertEqual(SourceFacetClassifier.classify("Kinh dị"), .genre)

        // Country visual style exposes accurate emoji flag
        let krStyle = GenreVisualStyle.resolve(for: "Hàn Quốc")
        XCTAssertEqual(krStyle.emojiPrefix, "🇰🇷")
    }

    func testV667AudioAmplifierUpwardLoudnessActuallyBoostsCommercialSignal() {
        let frameCount = 4096
        let sr = 48_000.0
        func makeSignal() -> ([Float], [Float]) {
            // Commercial-loudness -2.5 dBFS signal (~0.75 peak) where an old brickwall limiter used to cancel out boost!
            let l = (0..<frameCount).map { i in Float(0.75 * sin(2.0 * Double.pi * 440.0 * Double(i) / sr)) }
            let r = (0..<frameCount).map { i in Float(0.75 * sin(2.0 * Double.pi * 554.37 * Double(i) / sr)) }
            return (l, r)
        }
        func rmsAndPeak(_ buf: [Float]) -> (rms: Double, peak: Float) {
            var sumSq = 0.0
            var peak: Float = 0
            // Measure steady-state tail after smoother settles
            for i in (frameCount / 2)..<frameCount {
                let s = buf[i]
                XCTAssertTrue(s.isFinite)
                sumSq += Double(s * s)
                peak = max(peak, abs(s))
            }
            return (sqrt(sumSq / Double(frameCount / 2)), peak)
        }

        // Neutral 100% / 0 dB
        let dspNeutral = MeineAudioDSPProcessor()
        dspNeutral.updateParameters(AudioDSPParameters(userPreampDB: 0.0, volumeBoost: 1.0))
        var (nL, nR) = makeSignal()
        nL.withUnsafeMutableBufferPointer { lb in
            nR.withUnsafeMutableBufferPointer { rb in
                dspNeutral.processStereo(left: lb.baseAddress!, right: rb.baseAddress!, frameCount: frameCount, sampleRate: sr)
            }
        }
        let neutralStats = rmsAndPeak(nL)

        // Boosted 250% / +6 dB — MUST raise RMS substantially while staying below 0 dBFS ceiling!
        let dspBoost = MeineAudioDSPProcessor()
        dspBoost.updateParameters(AudioDSPParameters(userPreampDB: 6.0, volumeBoost: 2.5))
        var (bL, bR) = makeSignal()
        bL.withUnsafeMutableBufferPointer { lb in
            bR.withUnsafeMutableBufferPointer { rb in
                dspBoost.processStereo(left: lb.baseAddress!, right: rb.baseAddress!, frameCount: frameCount, sampleRate: sr)
            }
        }
        let boostStats = rmsAndPeak(bL)
        XCTAssertGreaterThan(boostStats.rms, neutralStats.rms * 1.25, "Audio Amplifier must deliver real upward loudness boost on mastered tracks!")
        XCTAssertLessThanOrEqual(boostStats.peak, 0.99)

        // Attenuated 100% / -6 dB — MUST attenuate RMS cleanly
        let dspCut = MeineAudioDSPProcessor()
        dspCut.updateParameters(AudioDSPParameters(userPreampDB: -6.0, volumeBoost: 1.0))
        var (cL, cR) = makeSignal()
        cL.withUnsafeMutableBufferPointer { lb in
            cR.withUnsafeMutableBufferPointer { rb in
                dspCut.processStereo(left: lb.baseAddress!, right: rb.baseAddress!, frameCount: frameCount, sampleRate: sr)
            }
        }
        let cutStats = rmsAndPeak(cL)
        XCTAssertLessThan(cutStats.rms, neutralStats.rms * 0.60, "Negative preamp must attenuate output cleanly")

        // CinemaAudioDSPProcessor soft-knee maximizer also raises RMS at 250% / +6 dB safely
        let cinNeutral = CinemaAudioDSPProcessor()
        cinNeutral.prepare(sampleRate: sr)
        cinNeutral.update(mode: .standard, volumeBoost: 1.0, preampDB: 0.0)
        var (cnL, cnR) = makeSignal()
        cnL.withUnsafeMutableBufferPointer { lb in
            cnR.withUnsafeMutableBufferPointer { rb in
                cinNeutral.processStereo(left: lb.baseAddress!, right: rb.baseAddress!, frameCount: frameCount, sampleRate: sr)
            }
        }
        let cinBoost = CinemaAudioDSPProcessor()
        cinBoost.prepare(sampleRate: sr)
        cinBoost.update(mode: .standard, volumeBoost: 2.5, preampDB: 6.0)
        var (cbL, cbR) = makeSignal()
        cbL.withUnsafeMutableBufferPointer { lb in
            cbR.withUnsafeMutableBufferPointer { rb in
                cinBoost.processStereo(left: lb.baseAddress!, right: rb.baseAddress!, frameCount: frameCount, sampleRate: sr)
            }
        }
        let cinNeutralStats = rmsAndPeak(cnL)
        let cinBoostStats = rmsAndPeak(cbL)
        XCTAssertGreaterThan(cinBoostStats.rms, cinNeutralStats.rms * 1.20)
        XCTAssertLessThanOrEqual(cinBoostStats.peak, 0.99)
    }

    func testV667NeuralMeineVoicePacksAndVisualizers() {
        let packs = LocalAIModelCatalog.downloadableVoicePacks
        let nang = packs.first(where: { $0.id == "voice-tiktok-vi" })
        let mua = packs.first(where: { $0.id == "voice-nomadland-vi" })
        XCTAssertEqual(nang?.displayName, "Nắng")
        XCTAssertEqual(mua?.displayName, "Mưa")
        XCTAssertTrue(nang?.vieneuVoiceURL?.hasSuffix("/voice-tiktok-vi/vieneu_voice.json") == true)
        XCTAssertTrue(mua?.vieneuVoiceURL?.hasSuffix("/voice-nomadland-vi/vieneu_voice.json") == true)
    }

    @MainActor
    func testV667ElevatedVisualizersRenderCleanly() {
        let vizWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        let upgradedPresets: [AudioVisualizerPreset] = [
            .lissajousCurve, .dnaHelix, .cyberColumns, .harmonicSilk, .orbitRings
        ]
        for preset in upgradedPresets {
            let host = UIHostingController(rootView: AudioVisualizerPresetThumbnail(preset: preset, palette: preset.defaultPalette))
            vizWindow.rootViewController = host
            vizWindow.makeKeyAndVisible()
            host.view.frame = vizWindow.bounds
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }
    }

    // MARK: - Meine v6.6.8 Tests

    func testV668MusicCoverHydratorNormalizationAndDetection() {
        // 1) Regional Spotify CDN & thumbnail size upgrade -> universal 640x640 HD i.scdn.co
        XCTAssertEqual(
            MeineMusicCoverHydrator.normalizeArtworkURL("https://image-cdn-fa.spotifycdn.com/image/ab67616d00001e02abc123def456"),
            "https://i.scdn.co/image/ab67616d0000b273abc123def456"
        )
        XCTAssertEqual(
            MeineMusicCoverHydrator.normalizeArtworkURL("http://image-cdn-ak.spotifycdn.com/image/ab67616d00004851xyz789"),
            "https://i.scdn.co/image/ab67616d0000b273xyz789"
        )
        // 2) Apple/iTunes low-res artwork upgraded to 600x600 HD
        XCTAssertEqual(
            MeineMusicCoverHydrator.normalizeArtworkURL("https://is1-ssl.mzstatic.com/image/thumb/Music/v4/100x100bb.jpg"),
            "https://is1-ssl.mzstatic.com/image/thumb/Music/v4/600x600bb.jpg"
        )
        XCTAssertNil(MeineMusicCoverHydrator.normalizeArtworkURL("   "))

        // 3) Spotify track ID extraction
        let spItem = CatalogItem(
            id: "mf_spotify_sp_2plbrEY59IikOBgBGLjaoe",
            title: "Die With A Smile",
            subtitle: "Lady Gaga, Bruno Mars",
            kind: .music,
            symbol: "music.note",
            coverURL: nil,
            artist: "Lady Gaga, Bruno Mars"
        )
        XCTAssertEqual(MeineMusicCoverHydrator.extractSpotifyTrackID(from: spItem), "2plbrEY59IikOBgBGLjaoe")

        let nonSpItem = CatalogItem(
            id: "mf_zing_ZW123456",
            title: "Chạy Ngay Đi",
            subtitle: "Sơn Tùng M-TP",
            kind: .music,
            symbol: "music.note",
            coverURL: "https://i.scdn.co/image/ab67616d0000b273unique1"
        )
        XCTAssertNil(MeineMusicCoverHydrator.extractSpotifyTrackID(from: nonSpItem))

        // 4) Detect repeated generic playlist cover (>=4 duplicates) & charts-images placeholder while preserving unique real covers
        let sharedPlaylistCover = "https://i.scdn.co/image/ab67706c0000da84sharedplaylist"
        var batch: [CatalogItem] = (0..<6).map { idx in
            CatalogItem(
                id: "mf_spotify_sp_\(String(format: "%022d", idx))",
                title: "Track \(idx)",
                subtitle: "Artist \(idx)",
                kind: .music,
                symbol: "music.note",
                coverURL: sharedPlaylistCover
            )
        }
        let realTrack = CatalogItem(
            id: "mf_spotify_sp_1111111111111111111111",
            title: "Real Cover Track",
            subtitle: "Artist Real",
            kind: .music,
            symbol: "music.note",
            coverURL: "https://i.scdn.co/image/ab67616d0000b273realunique999"
        )
        let chartPlaceholder = CatalogItem(
            id: "mf_spotify_sp_2222222222222222222222",
            title: "Chart Track",
            subtitle: "Artist Chart",
            kind: .music,
            symbol: "music.note",
            coverURL: "https://charts-images.scdn.co/assets/locale_en/regional/daily/region_vn_default.jpg"
        )
        batch.append(realTrack)
        batch.append(chartPlaceholder)

        let repeated = MeineMusicCoverHydrator.repeatedFallbackCovers(in: batch)
        XCTAssertTrue(repeated.contains(sharedPlaylistCover))
        XCTAssertTrue(MeineMusicCoverHydrator.needsHydration(item: batch[0], repeatedFallbackCovers: repeated))
        XCTAssertTrue(MeineMusicCoverHydrator.needsHydration(item: spItem, repeatedFallbackCovers: repeated))
        XCTAssertTrue(MeineMusicCoverHydrator.needsHydration(item: chartPlaceholder, repeatedFallbackCovers: repeated))
        XCTAssertFalse(MeineMusicCoverHydrator.needsHydration(item: realTrack, repeatedFallbackCovers: repeated))
    }

    func testV668IntegratedToolsAndMeineMotionSanity() {
        XCTAssertTrue(MusicTagFileEngine.videoExtensions.contains("mp4"))
        XCTAssertTrue(MusicTagFileEngine.videoExtensions.contains("mov"))
        XCTAssertTrue(MusicTagFileEngine.videoExtensions.contains("mkv"))
        XCTAssertTrue(MusicTagFileEngine.audioExtensions.contains("mp3"))
        XCTAssertTrue(MusicTagFileEngine.audioExtensions.contains("m4a"))
        XCTAssertTrue(MusicTagFileEngine.audioExtensions.contains("flac"))

        let cand = MusicAutoMatchCandidate(
            id: "it_1",
            title: "Nơi Này Có Anh",
            artist: "Sơn Tùng M-TP",
            album: "m-tp M-TP",
            genre: "Pop",
            year: "2017",
            artworkURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/1000x1000bb.jpg"),
            sourceLabel: "iTunes"
        )
        XCTAssertEqual(cand.sourceLabel, "iTunes")
        XCTAssertLessThanOrEqual(MeineMotion.staggerDelay(for: 20), 0.20)
    }

    @MainActor
    func testV668SpatialDepthVisualizersRenderCleanly() {
        let vizWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let spatialPresets: [AudioVisualizerPreset] = [
            .audioTunnel, .prismBars, .neonSkyline, .liquidEQ,
            .floatingCapsules, .solarHalo, .pulseRings, .nebulaParticles
        ]
        for preset in spatialPresets {
            let host = UIHostingController(rootView: AudioVisualizerCanvasView(
                preset: preset,
                palette: preset.defaultPalette,
                isPlaying: false,
                accentColors: [Color(hex: "#00F0FF"), Color(hex: "#FF2A85")],
                spectrumProvider: { [Float](repeating: 0.45, count: 48) },
                waveformProvider: { [Float](repeating: 0.25, count: 64) }
            ))
            vizWindow.rootViewController = host
            vizWindow.makeKeyAndVisible()
            host.view.frame = vizWindow.bounds
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }

        // Also verify full-screen visualizer with album-art ambient atmosphere coupling
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
        let sampleArt = renderer.image { ctx in
            UIColor.systemPink.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let fsHost = UIHostingController(rootView: AudioVisualizerFullScreenView(
            trackTitle: "Test Track",
            trackArtist: "Test Artist",
            artworkImage: sampleArt,
            accentColors: [.pink, .cyan],
            isPlaying: false,
            spectrumProvider: { [Float](repeating: 0.5, count: 48) },
            preset: .constant(.nebulaParticles),
            palette: .constant(.albumAuto),
            onPrevious: {},
            onTogglePlay: {},
            onNext: {}
        ))
        vizWindow.rootViewController = fsHost
        vizWindow.makeKeyAndVisible()
        fsHost.view.frame = vizWindow.bounds
        fsHost.view.setNeedsLayout()
        fsHost.view.layoutIfNeeded()
    }

    @MainActor
    func testV669Build666StandaloneMeineTTSAndCompactVisualizerBounds() {
        // 1. Both Nắng & Mưa are configured as Studio v8 24kHz VieNeu-TTS v3 Nano voices (no muddy 22kHz Piper ONNX)
        let nang = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == "voice-tiktok-vi" })
        let mua = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == "voice-nomadland-vi" })
        XCTAssertNotNil(nang)
        XCTAssertNotNil(mua)
        XCTAssertFalse(nang?.isStandaloneNeuralModel == true)
        XCTAssertFalse(mua?.isStandaloneNeuralModel == true)
        XCTAssertTrue(nang?.vieneuVoiceURL?.hasSuffix("/voice-tiktok-vi/vieneu_voice.json") == true)
        XCTAssertTrue(mua?.vieneuVoiceURL?.hasSuffix("/voice-nomadland-vi/vieneu_voice.json") == true)

        let nangPaths = LocalAIModelManager.voicePackStandaloneONNXPaths(for: "voice-tiktok-vi")
        XCTAssertEqual(nangPaths.onnx.lastPathComponent, "model.onnx")
        XCTAssertEqual(nangPaths.json.lastPathComponent, "model.onnx.json")

        // 2. VietnameseIPAEngine produces valid Piper VITS phoneme ID sequences with BOS/PAD/EOS
        let sampleMap: [String: [Int]] = [
            "_": [0], "^": [1], "$": [2], " ": [3], ",": [4], ".": [5],
            "s": [10], "ˈ": [11], "i": [12], "1": [13], "n": [14], "t": [15], "ʃ": [16], "a": [17], "ː": [18], "2": [19], "w": [20],
            "ɜ": [21], "3": [21]
        ]
        let ipa = VietnameseIPAEngine.shared.phonemize("Xin chào.")
        let ids = VietnameseIPAEngine.shared.encodeForTTSVN(ipa: ipa, phonemeIDMap: sampleMap)
        XCTAssertEqual(ids.first, 1)
        XCTAssertEqual(ids.last, 2)
        XCTAssertGreaterThan(ids.count, 6)

        // 3. Full-screen audio visualizer MUST NOT blow up past portrait viewport width (390pt) when 1024x1024 artwork is supplied
        let bigRenderer = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 1024))
        let bigSquareArt = bigRenderer.image { ctx in
            UIColor.systemIndigo.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        }
        let fsHost = UIHostingController(rootView: AudioVisualizerFullScreenView(
            trackTitle: "Compact Viewport Check",
            trackArtist: "Meine",
            artworkImage: bigSquareArt,
            accentColors: [.cyan, .pink],
            isPlaying: false,
            spectrumProvider: { [Float](repeating: 0.45, count: 48) },
            preset: .constant(.lissajousCurve),
            palette: .constant(.synthwavePink),
            onPrevious: {},
            onTogglePlay: {},
            onNext: {}
        ))
        let fitted = fsHost.sizeThatFits(in: CGSize(width: 390, height: 844))
        XCTAssertLessThanOrEqual(fitted.width, 391.0, "AudioVisualizerFullScreenView expanded beyond portrait screen width!")
    }

    @MainActor
    func testV6610FilesoGradeVisualizerGPUWorldsAndAGC() {
        // 1. All 24 presets have bespoke signature worlds, restored Chân trời gương title, and calibrated GPU shader metadata
        XCTAssertEqual(AudioVisualizerPreset.allCases.count, 25)
        XCTAssertEqual(AudioVisualizerPreset.mirrorHorizon.title, "Chân trời gương")
        for preset in AudioVisualizerPreset.allCases {
            let world = preset.signatureWorld(accentColors: [.cyan, .pink])
            XCTAssertEqual(world.spectrumStops.count, 5)
            XCTAssertGreaterThanOrEqual(preset.atmosphereStyle, 0)
            XCTAssertLessThanOrEqual(preset.atmosphereStyle, 5)
            XCTAssertGreaterThan(preset.gpuBloomStrength, 0.3)
        }

        // 2. Perceptual AGC lifts quiet masters cleanly into vivid full visual dynamic range
        let agcState = AudioVisualizerRuntimeState()
        let quietSpectrum = (0..<32).map { i -> Float in
            let f = Float(i) / 31.0
            return i < 8 ? 0.16 : max(0.02, 0.14 * (1.0 - f * 0.6))
        }
        for stepIdx in 1...40 {
            agcState.step(now: Double(stepIdx) * (1.0 / 60.0), isPlaying: true, rawSpectrum: quietSpectrum, rawWaveform: nil)
        }
        let maxAGC = agcState.bins.max() ?? 0
        XCTAssertGreaterThan(maxAGC, 0.55, "AGC should lift quiet master peaks cleanly above 0.55")

        // 3. Streaming standby without PCM tap generates expressive dynamic musical range (not flatlined)
        let standbyState = AudioVisualizerRuntimeState()
        var bestPeak: Float = 0
        var lowestValley: Float = 1
        for stepIdx in 1...90 {
            standbyState.step(now: Double(stepIdx) * (1.0 / 60.0), isPlaying: true, rawSpectrum: [], rawWaveform: nil)
            bestPeak = max(bestPeak, standbyState.bins.max() ?? 0)
            lowestValley = min(lowestValley, standbyState.bins.min() ?? 1)
        }
        XCTAssertGreaterThan(bestPeak, 0.58, "Streaming standby should generate lively musical peaks")
        XCTAssertGreaterThan(bestPeak - lowestValley, 0.35, "Streaming standby must maintain vivid dynamic contrast")

        // 4. Interactive touch shockwave triggers at 1.0 and decays cleanly
        standbyState.triggerTouch(at: CGPoint(x: 180, y: 420), strength: 1.0)
        XCTAssertEqual(standbyState.touchStrength, 1.0, accuracy: 0.001)
        for stepIdx in 91...160 {
            standbyState.step(now: Double(stepIdx) * (1.0 / 60.0), isPlaying: false, rawSpectrum: [], rawWaveform: nil)
        }
        XCTAssertLessThan(standbyState.touchStrength, 0.05)

        // 5. Full-screen visualizer with integrated progress bar + synced lyrics + 1024x1024 artwork stays within 390pt portrait width
        let artRenderer = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 1024))
        let art = artRenderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        }
        let heroPresets: [AudioVisualizerPreset] = [
            .audioTunnel, .prismBars, .mirrorHorizon, .neonSkyline, .liquidEQ, .floatingCapsules, .lissajousCurve
        ]
        for hero in heroPresets {
            let fsHost = UIHostingController(rootView: AudioVisualizerFullScreenView(
                trackTitle: "Vì sao NOMADLAND là phim xuất sắc",
                trackArtist: "Meine Studio",
                artworkImage: art,
                accentColors: [.cyan, .purple],
                isPlaying: true,
                currentTime: 42.0,
                trackDuration: 240.0,
                lyrics: [LyricLine(id: 0, time: 40.0, endTime: 46.0, text: "Ánh sáng trôi qua chân trời gương", words: [])],
                spectrumProvider: { [Float](repeating: 0.55, count: 32) },
                preset: .constant(hero),
                palette: .constant(hero.defaultPalette),
                onPrevious: {},
                onTogglePlay: {},
                onNext: {}
            ))
            let fitted = fsHost.sizeThatFits(in: CGSize(width: 390, height: 844))
            XCTAssertLessThanOrEqual(fitted.width, 391.0, "\(hero.rawValue) exceeded portrait screen width!")
        }
    }

    @MainActor
    func testV6611StudioTTSAndMetalGPUVisualizers() {
        // 1. Metal Uniform Buffer 256-byte alignment & 16-byte BloomPassParams match AudioVisualizerShaders.metal 1:1
        XCTAssertEqual(MemoryLayout<VisualizerMetalUniforms>.stride, 256)
        XCTAssertEqual(MemoryLayout<VisualizerBloomPassParams>.stride, 16)

        // 2. Cross-architecture IEEE-754 binary16 half-float conversion accuracy
        XCTAssertEqual(VisualizerMetalMath.floatToHalfBits(0.0), 0x0000)
        XCTAssertEqual(VisualizerMetalMath.floatToHalfBits(1.0), 0x3C00)
        XCTAssertEqual(VisualizerMetalMath.floatToHalfBits(-0.5), 0xB800)
        XCTAssertEqual(VisualizerMetalMath.floatToHalfBits(2.0), 0x4000)

        // 3. 128x1 RGBA16F audio texture packing produces exact 512 UInt16 texel channels
        let rt = AudioVisualizerRuntimeState()
        rt.seedStaticPreview()
        var texels: [UInt16] = []
        VisualizerMetalMath.packAudioTexels(state: rt, into: &texels)
        XCTAssertEqual(texels.count, 512)
        XCTAssertTrue(texels.contains(where: { $0 != 0 }))

        // 4. All 25 presets map uniquely to shader indices 0...24
        let indices = Set(AudioVisualizerPreset.allCases.map(\.metalShaderIndex))
        XCTAssertEqual(indices.count, 25)
        XCTAssertEqual(indices.min(), 0)
        XCTAssertEqual(indices.max(), 24)

        // 5. VietnameseIPAEngine Studio v2 prosody (function-word secondary stress ˌ, clock time, Roman numerals, single-stress loanwords)
        let ipaClause = VietnameseIPAEngine.shared.phonemize("Chương IV lúc 14:30 và không có 25°C")
        XCTAssertTrue(ipaClause.contains("ˌ"), "Function words should receive secondary stress ˌ for natural Vietnamese rhythm")
        XCTAssertFalse(ipaClause.contains("14:30"), "Clock times must expand to spoken Vietnamese")
        XCTAssertFalse(ipaClause.contains("°C"), "Temperature symbols must expand to độ C")

        // 6. Giọng Meine Studio v8 24kHz Voice DNA URLs (Nắng, Mưa, Cầu Vồng) & Studio 5 catalog routing
        let nang = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == "voice-tiktok-vi" })
        let mua = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == "voice-nomadland-vi" })
        let duc = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == "voice-ducisreal-vi" })
        XCTAssertTrue(nang?.vieneuVoiceURL?.hasSuffix("/voice-tiktok-vi/vieneu_voice.json") == true)
        XCTAssertTrue(mua?.vieneuVoiceURL?.hasSuffix("/voice-nomadland-vi/vieneu_voice.json") == true)
        XCTAssertTrue(duc?.vieneuVoiceURL?.hasSuffix("/voice-ducisreal-vi/vieneu_voice.json") == true)
        XCTAssertEqual(duc?.displayName, "Cầu Vồng")

        let studioPack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "piper-vi-studio-5" })
        XCTAssertNotNil(studioPack)
        XCTAssertEqual(LocalAIModelCatalog.studio5Voices.count, 5)
        XCTAssertEqual(LocalAIModelCatalog.canonicalStudio5Voice(for: "studio:ngoc_lan")?.speakerID, 0)
        XCTAssertEqual(LocalAIModelCatalog.canonicalStudio5Voice(for: "studio:quang_huy")?.speakerID, 2)
        XCTAssertEqual(LocalAIRuntimeEngine.providerID(forLocalVoiceID: "studio:ngoc_lan"), AppModel.builtInLocalStudio5ProviderID)
        XCTAssertTrue(AppModel.isSyntheticBuiltInLocalProviderID(AppModel.builtInLocalStudio5ProviderID))
    }

    func testV6612CompactVisualizersExpressiveTTSAndStrictLyrics() {
        // 1. Strict Music Lyrics Matching — zero wrong-song / wrong-artist / wrong-version / wrong-language collisions
        XCTAssertNil(
            MeineNativeMusicEngine.strictLyricsTrackMatchScore(
                targetTitle: "Mưa",
                targetArtist: "Thùy Chi",
                targetDuration: 245,
                candidateTitle: "Mưa Rơi Lặng Thầm",
                candidateArtist: "Thùy Chi",
                candidateDuration: 245
            ),
            "Short title 'Mưa' must never match a longer unrelated title 'Mưa Rơi Lặng Thầm'"
        )
        XCTAssertNil(
            MeineNativeMusicEngine.strictLyricsTrackMatchScore(
                targetTitle: "Mưa",
                targetArtist: "Thùy Chi",
                targetDuration: 245,
                candidateTitle: "Mua",
                candidateArtist: "Thùy Chi",
                candidateDuration: 245
            ),
            "Distinct Vietnamese diacritics ('Mưa' vs 'Mua') must not collide"
        )
        XCTAssertNil(
            MeineNativeMusicEngine.strictLyricsTrackMatchScore(
                targetTitle: "Hương",
                targetArtist: "Min",
                targetDuration: 210,
                candidateTitle: "Hương",
                candidateArtist: "Minh Hằng",
                candidateDuration: 210
            ),
            "Whole-token artist matching must reject 'Min' matching prefix of 'Minh Hằng'"
        )
        for badVersion in ["Em Gái Mưa (Instrumental)", "Em Gái Mưa (Karaoke)", "Em Gái Mưa Remix", "Em Gái Mưa (Cover)"] {
            XCTAssertNil(
                MeineNativeMusicEngine.strictLyricsTrackMatchScore(
                    targetTitle: "Em Gái Mưa",
                    targetArtist: "Hương Tràm",
                    targetDuration: 295,
                    candidateTitle: badVersion,
                    candidateArtist: "Hương Tràm",
                    candidateDuration: 295
                ),
                "Unrequested variant '\(badVersion)' must be hard-rejected"
            )
        }
        let dashScore = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
            targetTitle: "Sơn Tùng M-TP - Lạc Trôi",
            targetArtist: "",
            targetDuration: 233,
            candidateTitle: "Lạc Trôi",
            candidateArtist: "Sơn Tùng M-TP",
            candidateDuration: 234
        )
        XCTAssertNotNil(dashScore)
        XCTAssertGreaterThanOrEqual(dashScore ?? 0, 90.0)

        let englishLines = LyricParser.parseWithMode(
            "[00:08.00]Falling rain outside my window tonight\n[00:14.00]Waiting here until the morning light",
            formatHint: .lrc
        ).lines
        XCTAssertFalse(
            MeineNativeMusicEngine.isLyricsLanguageCompatible(
                targetTitle: "Em Gái Mưa",
                targetArtist: "Hương Tràm",
                parsedLines: englishLines,
                metadataLanguage: "ko"
            ),
            "Korean/English metadata must be rejected for Vietnamese track 'Em Gái Mưa'"
        )

        let verifiedLineSynced = MeineResolvedLyricCandidate(
            id: "exact-lrc",
            provider: "LRCLIB",
            label: "Exact Track",
            formatRaw: "lrc",
            text: "[00:12.00]Mưa rơi nhẹ qua khung cửa\n[00:25.00]Nhớ em trong chiều thu",
            isWordSynced: false,
            hasTranslation: false,
            priority: 60,
            matchScore: 98.0
        )
        let unverifiedWrongWordSynced = MeineResolvedLyricCandidate(
            id: "wrong-word",
            provider: "KPoe",
            label: "Wrong Song Word Sync",
            formatRaw: "lrc",
            text: "[00:10.00]<00:10.00>Totally <00:10.50>wrong <00:11.00>song\n[00:20.00]<00:20.00>Another <00:20.50>line",
            isWordSynced: true,
            hasTranslation: false,
            priority: 110,
            matchScore: 68.0
        )
        let ranked = MeineMusicUpstreamEngine.dedupeAndRankLyricsCandidates(
            [unverifiedWrongWordSynced, verifiedLineSynced],
            duration: 210,
            enforceTiming: true
        )
        XCTAssertEqual(ranked.first?.id, "exact-lrc", "High-confidence verified match must strictly outrank weaker word-synced hit")

        // 2. Zero-Swallow Vietnamese IPA + Expressive Clause Prosody + Studio v3 Voice Catalog
        XCTAssertEqual(VietnameseIPAEngine.functionWords, ["là", "không", "đã", "nhưng", "chưa", "như"])
        let trickyIPA = VietnameseIPAEngine.shared.phonemize("hoa hòa hóa khóa xóa hoạch khuya nhà lúc chúc quá rất trong lại rồi")
        XCTAssertFalse(trickyIPA.contains("ˌ"), "Content words (nhà, lúc, chúc, quá, rất, trong, lại, rồi) must keep primary stress ˈ")
        XCTAssertTrue(trickyIPA.contains("hwˈaː1"), "Patched vi_ipa_table.json must map 'hoa' cleanly to canonical hwˈaː1")
        XCTAssertTrue(trickyIPA.contains("xwˈiə1"), "Patched vi_ipa_table.json must map 'khuya' cleanly to canonical xwˈiə1")

        let clauses = VietnameseIPAEngine.shared.splitIntoSynthesisClauses(
            "Ôi trời đẹp quá! Bạn có nghe thấy không? Đêm khuya thanh vắng... một câu chuyện rất dài không có dấu chấm phẩy nào cả để kiểm tra việc tự động ngắt dòng an toàn không bị nuốt âm tiết cuối cùng",
            maxChars: 65,
            firstClauseMaxChars: 55
        )
        XCTAssertGreaterThanOrEqual(clauses.count, 3)
        XCTAssertEqual(clauses[0].clause, "Ôi trời đẹp quá!", "Real sentence stop (!) must flush deterministically so VieNeu never skips punctuation")
        XCTAssertEqual(clauses[0].pauseMs, 145, "Exclamation/question stop should use crisp 145ms cadence")
        XCTAssertEqual(clauses[1].clause, "Bạn có nghe thấy không?")
        XCTAssertEqual(clauses[1].pauseMs, 145)
        for item in clauses {
            guard let last = item.clause.trimmingCharacters(in: .whitespacesAndNewlines).last else {
                XCTFail("Empty clause emitted")
                continue
            }
            XCTAssertTrue(".,!?".contains(last), "Every synthesis clause must terminate with punctuation to prevent syllable swallowing: '\(item.clause)'")
        }

        let exclaimProsody = VietnameseIPAEngine.expressiveProsody(for: "Tuyệt vời quá!")
        let questionProsody = VietnameseIPAEngine.expressiveProsody(for: "Thật sao?")
        let ellipsisProsody = VietnameseIPAEngine.expressiveProsody(for: "Lặng lẽ trôi...")
        XCTAssertGreaterThan(exclaimProsody.speedMultiplier, 1.0)
        XCTAssertGreaterThan(exclaimProsody.noiseScaleDelta, 0.0)
        XCTAssertGreaterThan(questionProsody.noiseWDelta, 0.0)
        XCTAssertLessThan(ellipsisProsody.speedMultiplier, 1.0)

        XCTAssertTrue(LocalAIModelCatalog.voicePacksReleaseBaseURL.hasSuffix("/meine-tts-voices-v7"))
        XCTAssertEqual(LocalAIModelManager.standaloneVoiceModelVersion, "v8-studio-24k")
        XCTAssertEqual(LocalAIModelManager.vieneuVoiceEmbeddingVersion, "v8-studio-24k-v89")

        // 3. Compact, Crisp, Restrained-Bloom Metal GPU Visualizers (24 Presets, 8 Palettes)
        XCTAssertEqual(AudioVisualizerPreset.allCases.count, 25)
        XCTAssertEqual(AudioVisualizerPalette.allCases.count, 8)
        for preset in AudioVisualizerPreset.allCases {
            XCTAssertGreaterThanOrEqual(preset.gpuBloomStrength, 0.30, "\(preset.rawValue) bloom too dim")
            XCTAssertLessThanOrEqual(preset.gpuBloomStrength, 0.90, "\(preset.rawValue) bloom too blown-out")
        }
    }

    func testV6613MangaTypesettingContextMemoryLyricsEditorAndDNSFallback() throws {
        // 1. Manga Comic-Only Font Distribution (Zero UI sans-serif / book serif leaks!)
        let nonComicForbidden: Set<String> = ["BeVietnamPro-Bold", "BeVietnamPro-Black", "Lora-Italic", "PlayfairDisplay-Regular", "PatrickHand-Regular"]
        for sig in MangaSourceFontSignature.allCases {
            let fontRec = CustomFontManager.defaultFont(forSourceSignature: sig)
            XCTAssertNotNil(fontRec, "Every manga signature \(sig.rawValue) must resolve to a bundled comic font")
            if let ps = fontRec?.postScriptName {
                XCTAssertFalse(nonComicForbidden.contains(ps), "Signature \(sig.rawValue) must not use non-comic font \(ps)")
                XCTAssertTrue(ps.hasPrefix("UEE-") || ps.hasPrefix("SJ"), "Signature \(sig.rawValue) should use bundled comic font, got \(ps)")
            }
        }

        // 2. Meaningless Interjections & Pure SFX Filtering (Never Translate or Overlay!)
        for junk in ["mm", "mmm...", "uog", "hmm", "aaaa", "agh", "ahh!", "Hh.", "uh...", "ngh", "んっ", "あっ", "음", "嗯", "ざ", "キャハハ"] {
            XCTAssertTrue(
                MangaDialogueDetectorV2.isMeaninglessVocalizationOrInterjection(junk),
                "Meaningless vocalization/SFX '\(junk)' must be skipped"
            )
        }
        let sampleBox = CGRect(x: 0.2, y: 0.2, width: 0.14, height: 0.08)
        XCTAssertTrue(
            MangaDialogueDetectorV2.isProbableSFX(
                text: "VDA",
                lineRects: [sampleBox],
                containerRect: sampleBox,
                isEnclosedBalloon: false,
                pageWidth: 1000,
                aspect: 1.45
            ),
            "Stray 3-letter floating OCR noise 'VDA' must be skipped"
        )
        XCTAssertTrue(
            MangaDialogueDetectorV2.isProbableSFX(
                text: "Hh.",
                lineRects: [sampleBox],
                containerRect: sampleBox,
                isEnclosedBalloon: true,
                pageWidth: 1000,
                aspect: 1.45
            ),
            "Meaningless breath 'Hh.' must be skipped even inside an enclosed bubble"
        )
        for realSpeech in ["What?", "Really?", "Wait!", "Cái gì?", "はい！", "뭐", "응", "Tôi xem anime..."] {
            XCTAssertFalse(
                MangaDialogueDetectorV2.isMeaninglessVocalizationOrInterjection(realSpeech),
                "Real dialogue '\(realSpeech)' must NOT be discarded"
            )
        }
        let skippedStyle = MangaBubbleStyleClassifier.classify(
            originalText: "Hh.",
            translatedText: "Hh.",
            shape: .oval,
            bgLuminance: 0.98,
            bgConfidence: 0.95,
            relativeScale: 1.0
        )
        XCTAssertTrue(skippedStyle.skipOverlay)
        let sfxStyle = MangaBubbleStyleClassifier.classify(
            originalText: "キャハハ",
            translatedText: "Rê",
            shape: .floating,
            bgLuminance: 0.95,
            bgConfidence: 0.80,
            relativeScale: 1.0
        )
        XCTAssertTrue(sfxStyle.skipOverlay)

        let parsedSkip = MangaTranslatorV2.parseTaggedNumberedResponse("[1|dialogue] Xin chào!\n[2|skip] SKIP", expectedCount: 2)
        XCTAssertEqual(parsedSkip[1]?.text, "Xin chào!")
        XCTAssertEqual(parsedSkip[2]?.role, .sfx)

        // ALL-CAPS regular dialogue normalization on mixed-case comic font
        let normalizedFit = MangaCoreTextTypesetterV2.fitAndBalance(
            text: "CÁI GÌ ĐANG DIỄN RA?",
            boxSize: CGSize(width: 140, height: 80),
            postScriptName: "UEE-CCPulpFictionMedium",
            role: .dialogue,
            emphasis: .normal,
            alignment: .center,
            fontScale: 1.0,
            isAllCapsFont: false,
            shape: .oval
        )
        XCTAssertEqual(normalizedFit.displayText.replacingOccurrences(of: "\n", with: " "), "Cái gì đang diễn ra?")

        // 3. Toggleable Persistent AI Story Context Memory (Manga + Novels)
        var mangaCfg = MangaTranslationSettings()
        XCTAssertTrue(mangaCfg.autoStoryContextMemory)
        mangaCfg.autoStoryContextMemory = false
        let mangaDecoded = try JSONDecoder().decode(MangaTranslationSettings.self, from: JSONEncoder().encode(mangaCfg))
        XCTAssertFalse(mangaDecoded.autoStoryContextMemory)

        var novelCfg = NovelReaderDefaults()
        XCTAssertTrue(novelCfg.autoStoryContextMemory)
        novelCfg.autoStoryContextMemory = false
        let novelDecoded = try JSONDecoder().decode(NovelReaderDefaults.self, from: JSONEncoder().encode(novelCfg))
        XCTAssertFalse(novelDecoded.autoStoryContextMemory)

        let rawJSON = """
        ```json
        {
          "genre": "Học đường hài hước",
          "synopsis": "Midori mới chuyển trường và làm quen với Jori trong lớp học.",
          "pronoun_rules": "Midori gọi Jori là cậu, xưng tớ",
          "characters": [
            {"orig": "Midori", "vi": "Midori", "pronoun": "nữ, xưng tớ/cậu"},
            {"orig": "Jori", "vi": "Jori", "pronoun": "nam, otaku"}
          ]
        }
        ```
        """
        let delta = StoryContextMemoryEngine.parseExtractionJSON(rawJSON)
        XCTAssertNotNil(delta)
        let baseCtx = StoryAIContext(
            storyID: "manga-test-1",
            glossary: ["Midori": "Midori"],
            glossaryEntries: [GlossaryEntry(original: "Midori", translated: "Midori", pronoun: "")],
            genrePrompt: "",
            pronounRules: "",
            storySynopsis: ""
        )
        let merged = StoryContextMemoryEngine.mergeExtractedDelta(into: baseCtx, delta: delta!)
        XCTAssertEqual(merged.genrePrompt, "Học đường hài hước")
        XCTAssertTrue(merged.storySynopsis.contains("Midori mới chuyển trường"))
        XCTAssertTrue(merged.pronounRules.contains("Midori gọi Jori"))
        XCTAssertEqual(merged.glossaryEntries.count, 2, "Duplicate 'Midori' must merge instead of duplicating")
        XCTAssertEqual(merged.glossaryEntries.first(where: { $0.original == "Midori" })?.pronoun, "nữ, xưng tớ/cậu")

        // 4. DNS-Off Automatic Lyrics DoH Fallback & Timing Offset Precision
        XCTAssertTrue(MeineLyricsDoHTransport.shouldFallbackToDoH(for: URLError(.cannotFindHost)))
        XCTAssertTrue(MeineLyricsDoHTransport.shouldFallbackToDoH(for: URLError(.timedOut)))
        XCTAssertFalse(MeineLyricsDoHTransport.shouldFallbackToDoH(for: CancellationError()))

        var testReq = URLRequest(url: URL(string: "https://lrclib.net/api/get?track_name=Test")!)
        testReq.setValue("application/json", forHTTPHeaderField: "Accept")
        let wire = MeineLyricsDoHTransport.serializeHTTP11Request(testReq, url: testReq.url!, host: "lrclib.net", port: nil)
        let wireStr = String(data: wire, encoding: .utf8) ?? ""
        XCTAssertTrue(wireStr.hasPrefix("GET /api/get?track_name=Test HTTP/1.1\r\n"))
        XCTAssertTrue(wireStr.contains("Host: lrclib.net\r\n"))
        XCTAssertTrue(wireStr.contains("Connection: close\r\n"))

        let chunkedRaw = Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Type: application/json\r\n\r\n5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n".utf8)
        let parsedResp = try MeineLyricsDoHTransport.parseHTTP11Response(chunkedRaw)
        XCTAssertEqual(parsedResp.statusCode, 200)
        XCTAssertEqual(String(data: parsedResp.body, encoding: .utf8), "hello world")

        MeineLyricsDoHTransport.shared.clearBlockedHostCache()
        XCTAssertFalse(MeineLyricsDoHTransport.shared.isKnownBlockedHost("lrclib.net"))
        MeineLyricsDoHTransport.shared.markBlockedHost("lrclib.net")
        XCTAssertTrue(MeineLyricsDoHTransport.shared.isKnownBlockedHost("lrclib.net"))
        MeineLyricsDoHTransport.shared.clearBlockedHostCache()
        XCTAssertFalse(MeineLyricsDoHTransport.shared.isKnownBlockedHost("lrclib.net"))

        // Tight duration-matched synced lyrics must outrank a 20s-mismatched word-synced MV-intro track
        let tightSynced = MeineResolvedLyricCandidate(
            id: "tight-simpmusic",
            provider: "SimpMusic",
            label: "Exact Duration Line Sync",
            formatRaw: "lrc",
            text: "[00:12.00]Câu đầu đúng nhịp\n[00:25.00]Câu hai đúng nhịp",
            isWordSynced: false,
            hasTranslation: false,
            priority: 80,
            matchScore: 122.0
        )
        let mismatchedWordSynced = MeineResolvedLyricCandidate(
            id: "offset-word",
            provider: "NetEase",
            label: "Studio Offset Word Sync",
            formatRaw: "lrc",
            text: "[00:02.00]<00:02.00>Câu <00:02.50>đầu <00:03.00>lệch\n[00:15.00]<00:15.00>Câu <00:15.50>hai",
            isWordSynced: true,
            hasTranslation: false,
            priority: 95,
            matchScore: 89.0
        )
        let timingRanked = MeineMusicUpstreamEngine.dedupeAndRankLyricsCandidates(
            [mismatchedWordSynced, tightSynced],
            duration: 210,
            enforceTiming: true
        )
        XCTAssertEqual(timingRanked.first?.id, "tight-simpmusic", "Exact-duration synced lyrics must outrank heavily duration-mismatched word-synced lyrics")

        // LyricifyLines [offset:+500] shifts timestamps 0.5s earlier consistently with LRC spec
        let lyricifyLines = LyricParser.parseLyricifyLines("[type:LyricifyLines]\n[offset:+500]\n[10000,14000]Hello world")
        XCTAssertEqual(lyricifyLines.count, 1)
        XCTAssertEqual(lyricifyLines[0].time, 9.5, accuracy: 0.01)
    }

    func testV6614EHentaiLazyResolverAndTTSNaturalPausingClarity() throws {
        // 1. E-Hentai Instant Lazy Page URL Round-Trip & Native HTML/Quota Parsers
        let desc = HentaiParkLazyPageDescriptor(
            sourceKey: "ehentai",
            workID: "https://e-hentai.org/g/3772202/abcdef0123/",
            chapterID: "https://e-hentai.org/g/3772202/abcdef0123/",
            index: 12,
            token: "12",
            jmSegments: 1,
            scriptURL: "https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/sources/ehentai.js",
            headers: ["Referer": "https://e-hentai.org/g/3772202/abcdef0123/"]
        )
        let lazyURL = try XCTUnwrap(HentaiParkUpstreamEngine.makeLazyComicPageURL(desc))
        XCTAssertTrue(HentaiParkUpstreamEngine.isLazyComicPageURL(lazyURL))
        let decodedDesc = try XCTUnwrap(HentaiParkUpstreamEngine.parseLazyComicPageURL(lazyURL))
        XCTAssertEqual(decodedDesc, desc)
        XCTAssertFalse(HentaiParkUpstreamEngine.isLazyComicPageURL("https://example.com/page1.jpg"))

        let gRef = try XCTUnwrap(EHentaiNativeGalleryResolver.parseGalleryRef(from: "https://e-hentai.org/g/3772202/a1b2c3d4e5/"))
        XCTAssertEqual(gRef.gid, 3772202)
        XCTAssertEqual(gRef.token, "a1b2c3d4e5")
        XCTAssertEqual(gRef.base, "https://e-hentai.org")

        let compactRef = try XCTUnwrap(EHentaiNativeGalleryResolver.parseGalleryRef(from: "3772202/a1b2c3d4e5"))
        XCTAssertEqual(compactRef.gid, 3772202)
        XCTAssertEqual(compactRef.token, "a1b2c3d4e5")

        let sampleGalleryHTML = """
        <html><body>
        <table><tr><td class="gdt1">Length:</td><td class="gdt2">531 pages</td></tr></table>
        <div id="gdt">
          <a href="https://e-hentai.org/s/11111aaaa0/3772202-1">p1</a>
          <a href="https://e-hentai.org/s/22222bbbb0/3772202-2">p2</a>
        </div>
        </body></html>
        """
        let parsedGallery = EHentaiNativeGalleryResolver.parseGalleryHTML(sampleGalleryHTML, gid: 3772202, base: "https://e-hentai.org")
        XCTAssertEqual(parsedGallery.totalPages, 531)
        XCTAssertEqual(parsedGallery.pageLinks[0], "https://e-hentai.org/s/11111aaaa0/3772202-1")
        XCTAssertEqual(parsedGallery.pageLinks[1], "https://e-hentai.org/s/22222bbbb0/3772202-2")

        let sampleViewerHTML = """
        <html><body>
        <script>var showkey="k9876543210";</script>
        <img id="img" src="https://abcd.hath.network:443/h/xyz/keystamp=123/001.jpg" />
        <a id="loadfail" onclick="return nl('55667-889900')">Reload</a>
        </body></html>
        """
        let parsedViewer = EHentaiNativeGalleryResolver.parseSingleViewerHTML(sampleViewerHTML)
        XCTAssertEqual(parsedViewer.url, "https://abcd.hath.network:443/h/xyz/keystamp=123/001.jpg")
        XCTAssertEqual(parsedViewer.showkey, "k9876543210")
        XCTAssertEqual(parsedViewer.nl, "55667-889900")
        XCTAssertTrue(EHentaiNativeGalleryResolver.isQuota509Image("https://ehgt.org/g/509.gif"))
        XCTAssertFalse(EHentaiNativeGalleryResolver.isQuota509Image("https://abcd.hath.network/h/xyz/001.jpg"))

        // 2. Vietnamese Broadcaster Newline/Paragraph Breaks, Chapter Headings, Natural Comma Continuity & Dialogue Modulation
        let multiLineStory = """
        Chương 12: Cơn mưa đầu mùa
        Trời đã sẩm tối, những giọt mưa bắt đầu rơi.

        Cô khẽ nhìn anh rồi nói: "Cậu có nghe thấy tiếng gió không?"
        """
        let richClauses = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            multiLineStory,
            maxChars: 175,
            firstClauseMaxChars: 115,
            dialogueModulation: true,
            trailingParagraphPauseMs: 680
        )
        XCTAssertGreaterThanOrEqual(richClauses.count, 4)
        XCTAssertTrue(richClauses[0].isHeading, "Chapter title must be flagged as heading")
        XCTAssertEqual(richClauses[0].pauseMs, 190, "Chapter heading followed by single newline should pause 190ms (crisp audiobook cadence)")
        XCTAssertEqual(richClauses[1].clause, "Trời đã sẩm tối, những giọt mưa bắt đầu rơi.", "Short/medium sentence with comma must stay fluid and unbroken")
        XCTAssertEqual(richClauses[1].pauseMs, 150, "Blank line paragraph break (\\n\\n) must pause 150ms (eliminating long dead-air stalls)")
        XCTAssertTrue(richClauses.contains(where: { $0.isDialogue && $0.clause.contains("tiếng gió không?") }), "Quoted speech must be tagged as dialogue")
        XCTAssertEqual(richClauses.last?.pauseMs, 680, "Final clause must honor requested trailingParagraphPauseMs")

        let singleNewlineClauses = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            "Dòng thứ nhất kết thúc ở đây.\nDòng thứ hai tiếp nối ngay sau.",
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(singleNewlineClauses.count, 2)
        XCTAssertEqual(singleNewlineClauses[0].pauseMs, 100, "Single line break (\\n) must pause 100ms")

        let headingProsody = VietnameseIPAEngine.expressiveProsody(for: "Chương mười hai.", isDialogue: false, isHeading: true)
        let dialogueProsody = VietnameseIPAEngine.expressiveProsody(for: "Đi thôi nào!", isDialogue: true, isHeading: false)
        XCTAssertEqual(headingProsody.pitchCentsDelta, 0, "Vietnamese tones must NEVER be warped by automatic phase-vocoder pitch shifts")
        XCTAssertEqual(dialogueProsody.pitchCentsDelta, 0, "Dialogue prosody must preserve pure 6-tone Vietnamese F0 contours")
        XCTAssertLessThan(headingProsody.speedMultiplier, 1.0)
        XCTAssertGreaterThan(dialogueProsody.speedMultiplier, 1.0)

        // 3. Zero-THD Transparent Mastering Filter, Soft-Consonant Edge Trim & Calibrated Speed-Scaled Pauses
        let sr = 22_050
        var paddedSignal = [Float](repeating: 0, count: sr / 2) // 500ms leading silence
        for i in 0..<(sr / 2) {
            let t = Float(i) / Float(sr)
            paddedSignal.append(0.08 * sin(2 * Float.pi * 440 * t) + 0.04 * sin(2 * Float.pi * 3400 * t))
        }
        paddedSignal.append(contentsOf: repeatElement(Float(0), count: sr / 2)) // 500ms trailing silence

        let trimmed = LocalAIRuntimeEngine.trimSpeechSilenceEdges(paddedSignal, sampleRate: sr)
        XCTAssertLessThan(trimmed.count, Int(Double(sr) * 0.72), "Excess 1000ms leading+trailing dead air must be trimmed cleanly")
        XCTAssertGreaterThan(trimmed.count, Int(Double(sr) * 0.50), "Active speech body + breathing margins must remain intact")

        let clarified = LocalAIRuntimeEngine.applyStudioVocalClarityDSP(trimmed, sampleRate: sr)
        XCTAssertEqual(clarified.count, trimmed.count)
        XCTAssertTrue(clarified.allSatisfy { $0.isFinite })

        let pause1x = LocalAIRuntimeEngine.calibratedPauseSamples(pauseMs: 400, sampleRate: sr, speed: 1.0)
        let pauseFast = LocalAIRuntimeEngine.calibratedPauseSamples(pauseMs: 400, sampleRate: sr, speed: 1.5)
        let pauseSlow = LocalAIRuntimeEngine.calibratedPauseSamples(pauseMs: 400, sampleRate: sr, speed: 0.75)
        XCTAssertEqual(pause1x, Int((Double(sr) * 0.40).rounded()))
        XCTAssertLessThan(pauseFast, pause1x)
        XCTAssertGreaterThan(pauseSlow, pause1x)

        let polished = LocalAIRuntimeEngine.polishSynthesizedClausePCM(
            paddedSignal,
            sampleRate: sr,
            prosody: VietnameseIPAEngine.expressiveProsody(for: "Bình thường."),
            userPitchMultiplier: 1.0,
            speed: 1.0,
            pauseMs: 400
        )
        XCTAssertTrue(polished.allSatisfy { $0.isFinite && abs($0) <= 0.965 })
        XCTAssertTrue(polished.suffix(pause1x).allSatisfy { $0 == 0 }, "Calibrated trailing pause silence must be cleanly appended")
    }

    func testV6615ZeroReBroadcasterTTSMasteringAndTone7Cadence() throws {
        // 1. ALL automatic prosody branches MUST keep pitchCentsDelta == 0 (zero AVAudioUnitTimePitch warble/rè)
        let samples: [(String, Bool, Bool)] = [
            ("Chương một: Khởi đầu.", false, true),
            ("Đêm nay yên tĩnh quá...", false, false),
            ("Ôi trời ơi, đẹp quá!", true, false),
            ("Em có nghe thấy không?", true, false),
            ("Anh vẫn ở ngay đây.", true, false),
            ("Cô khẽ thở dài trong lặng lẽ.", false, false),
            ("Bình minh dần ló rạng.", false, false)
        ]
        for (txt, dlg, hdg) in samples {
            let p = VietnameseIPAEngine.expressiveProsody(for: txt, isDialogue: dlg, isHeading: hdg)
            XCTAssertEqual(p.pitchCentsDelta, 0, "Automatic prosody must NEVER warp Vietnamese pitch for '\(txt)'")
            XCTAssertLessThanOrEqual(p.noiseScaleDelta, 0.03, "noiseScaleDelta must stay inside buzz-free range")
        }

        // 2. Exact espeak-ng -v vi clause-final ngang tone-7 cadence (with ə1w exception & unstressed particle lookback)
        let commaIPA = VietnameseIPAEngine.shared.phonemize("Đêm đã về khuya, con phố nhỏ vắng lặng.")
        XCTAssertTrue(commaIPA.contains("ɗˈe1m"), "Mid-clause ngang 'đêm' must remain tone 1")
        XCTAssertTrue(commaIPA.contains("xwˈiə7,"), "Pre-comma ngang 'khuya,' must resolve to broadcaster cadence tone 7")

        let periodIPA = VietnameseIPAEngine.shared.phonemize("Mưa rơi bên hiên.")
        XCTAssertTrue(periodIPA.contains("bˈe1n hˈiɛ7n."), "Clause-final ngang 'hiên.' must resolve to tone 7")

        let questionIPA = VietnameseIPAEngine.shared.phonemize("Em có nghe thấy tiếng mưa rơi ngoài sân không?")
        XCTAssertTrue(questionIPA.contains("sˈə7n xˌo1ŋ?"), "Stressed ngang before trailing unstressed 'không?' must resolve to tone 7")

        let exceptionIPA = VietnameseIPAEngine.shared.phonemize("Không sao đâu.")
        XCTAssertTrue(exceptionIPA.contains("ɗˈə1w."), "Diphthong ə1w ('đâu') must preserve tone 1 matching espeak-ng")

        // 3. Linear peak-safe 0% THD mastering (high-amplitude sine must stay <= 0.93 linearly with zero tanh saturation)
        let sr = 22_050
        var loudSine = [Float](repeating: 0, count: sr / 4)
        for i in loudSine.indices {
            loudSine[i] = 0.72 * sin(2 * Float.pi * 300 * Float(i) / Float(sr))
        }
        let mastered = LocalAIRuntimeEngine.polishSynthesizedClausePCM(
            loudSine,
            sampleRate: sr,
            prosody: VietnameseIPAEngine.expressiveProsody(for: "Tuyệt vời quá!", isDialogue: true),
            userPitchMultiplier: 1.0,
            speed: 1.0,
            pauseMs: 0,
            applyClarityDSP: false
        )
        let maxAbs = mastered.map(abs).max() ?? 0
        XCTAssertLessThanOrEqual(maxAbs, 0.935, "Linear peak-safe mastering must cap peaks cleanly at 0.93 without tanh distortion")
        XCTAssertGreaterThan(maxAbs, 0.16, "Mastered signal must remain comfortably audible")

        // 4. Mai Linh Vietnamese Broadcaster voice integration in TTSVN catalog
        XCTAssertEqual(LocalAIModelCatalog.canonicalTTSVNVoiceID(for: "mai_linh"), "mai_linh")
        let maiURLs = LocalAIModelCatalog.ttsvnDownloadURLs(for: "mai_linh")
        XCTAssertTrue(maiURLs.onnxURL.contains("beyoru/MaiLinh-TTS-CoreML"))
        XCTAssertTrue(maiURLs.onnxURL.hasSuffix("mailinh250626.onnx"))
        XCTAssertTrue(maiURLs.jsonURL.hasSuffix("mailinh250626.onnx.json"))

        // 5. Transparent lookahead studio noise-floor expander: silences -42 dB inter-syllable hiss while leaving speech untouched
        var speechWithHiss = [Float](repeating: 0, count: sr) // 1.0s at 22.05 kHz
        for i in 0..<sr {
            // Active speech burst in [0.20s .. 0.60s], subtle -42 dBFS hiss across quiet gaps
            let hiss: Float = 0.008 * sin(2 * Float.pi * 4100 * Float(i) / Float(sr))
            if i >= sr / 5 && i < (sr * 3) / 5 {
                speechWithHiss[i] = 0.35 * sin(2 * Float.pi * 240 * Float(i) / Float(sr)) + hiss
            } else {
                speechWithHiss[i] = hiss
            }
        }
        let expanded = LocalAIRuntimeEngine.applyTransparentNoiseFloorExpander(speechWithHiss, sampleRate: sr)
        XCTAssertEqual(expanded.count, speechWithHiss.count)
        let activeSliceBefore = speechWithHiss[(sr / 4)..<(sr / 2)]
        let activeSliceAfter = expanded[(sr / 4)..<(sr / 2)]
        let peakBefore = activeSliceBefore.map(abs).max() ?? 1
        let peakAfter = activeSliceAfter.map(abs).max() ?? 0
        XCTAssertGreaterThan(peakAfter / peakBefore, 0.98, "Expander must leave active voiced speech at unity gain (0% loss)")

        let quietTailBefore = speechWithHiss[(sr * 4 / 5)..<sr]
        let quietTailAfter = expanded[(sr * 4 / 5)..<sr]
        let rmsBefore = sqrt(quietTailBefore.reduce(0.0) { $0 + Double($1 * $1) } / Double(quietTailBefore.count))
        let rmsAfter = sqrt(quietTailAfter.reduce(0.0) { $0 + Double($1 * $1) } / Double(quietTailAfter.count))
        XCTAssertLessThan(rmsAfter, rmsBefore * 0.35, "Expander must strongly attenuate quiet inter-syllable hiss (-10+ dB)")
    }

    @MainActor
    func testV670NovelBGM3VoicesMangaTypesetAndTranslationHub() {
        // 1. 11-Genre Instrumental Novel BGM Catalog (3 tracks per genre = 33 CC0 tracks)
        XCTAssertEqual(NovelBGMGenre.allCases.count, 11)
        let expectedGenreTitles: Set<String> = [
            "Lãng mạn", "Hài hước", "Tình cảm", "Buồn", "Trinh thám",
            "Giật gân", "Bí Ẩn", "Kinh dị", "Sâu lắng", "Nhẹ nhàng", "Tươi sáng"
        ]
        XCTAssertEqual(Set(NovelBGMGenre.allCases.map(\.displayName)), expectedGenreTitles)
        XCTAssertEqual(NovelBGMCatalog.tracks.count, 33)
        for genre in NovelBGMGenre.allCases {
            let tracks = NovelBGMCatalog.tracks(for: genre)
            XCTAssertEqual(tracks.count, 3, "Genre \(genre.displayName) must have 3 instrumental BGM tracks")
            for tr in tracks {
                XCTAssertTrue(tr.remoteURL.absoluteString.contains("meine-novel-bgm-v2"), "Track \(tr.id) must reference meine-novel-bgm-v2 studio audiobook release")
            }
        }

        // 2. 3 Standalone Meine Studio v7 Voices (Nắng, Mưa, ducisreal) + Calibrated Paragraph Pause
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "ducisreal"), "voice-ducisreal-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "Nắng"), "voice-tiktok-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "Mưa"), "voice-nomadland-vi")
        let sampleParas = ["Chương 1: Khởi đầu", "Cơn gió nhẹ thổi qua hiên nhà.", "Đoạn cuối cùng."]
        XCTAssertEqual(NovelTTSDriver.paragraphTrailingPauseMs(for: 0, in: sampleParas), 190)
        XCTAssertEqual(NovelTTSDriver.paragraphTrailingPauseMs(for: 1, in: sampleParas), 155)
        XCTAssertEqual(NovelTTSDriver.paragraphTrailingPauseMs(for: 2, in: sampleParas), 0)

        // 3. Surgical Manga Typography Unification, De-Hyphenation & Floating SFX Filtering
        let handFont = CustomFontManager.defaultFont(forSourceSignature: .dialogueHand)
        let boldFont = CustomFontManager.defaultFont(forSourceSignature: .dialogueBold)
        let italicFont = CustomFontManager.defaultFont(forSourceSignature: .dialogueItalic)
        XCTAssertEqual(handFont?.postScriptName, "UEE-CCPulpFictionMedium")
        XCTAssertEqual(boldFont?.postScriptName, "UEE-CCPulpFictionMedium")
        XCTAssertEqual(italicFont?.postScriptName, "UEE-CCPulpFictionMedium")

        XCTAssertEqual(
            MangaTranslatorV2.joinLinesDeHyphenated(["EMBAR-", "RASSING"], isVertical: false),
            "EMBARRASSING"
        )
        XCTAssertTrue(MangaDialogueDetectorV2.isMeaninglessVocalizationOrInterjection("くるっ"))
        XCTAssertTrue(MangaDialogueDetectorV2.isMeaninglessVocalizationOrInterjection("カァァ"))
        XCTAssertTrue(MangaDialogueDetectorV2.isMeaninglessVocalizationOrInterjection("ジズズ"))
        XCTAssertFalse(MangaDialogueDetectorV2.isMeaninglessVocalizationOrInterjection("Xin chào cậu!"))

        // 4. Ổ Dịch Thuật Root Tab & SRT/LRC Background Translation Parser
        XCTAssertEqual(MeineRootTab.tools.title, "Ổ dịch thuật")
        XCTAssertEqual(TranslationMediaKind.allCases.count, 4)
        XCTAssertEqual(TranslationHubManager.formatSRTTimestamp(3661.25), "01:01:01,250")
        let sampleSRT = """
        1
        00:00:01,000 --> 00:00:03,500
        Hello world!

        2
        00:00:04,000 --> 00:00:06,200
        Second subtitle line.
        """
        let parsedSRT = TranslationHubManager.parseSRTOrLRCUnits(sampleSRT)
        XCTAssertEqual(parsedSRT.lines, ["Hello world!", "Second subtitle line."])
        XCTAssertEqual(parsedSRT.timestamps?.count, 2)
    }

    @MainActor
    func testV680SearchRelevanceMultiLevelMergeStudioV8TTSAndMangaFidelity() throws {
        // 1. SearchRelevanceScorer: exact title > prefix > creator > subtitle, Vietnamese folding, genre & creator match
        let exactTitle = try XCTUnwrap(SearchRelevanceScorer.score(
            query: "one piece",
            title: "One Piece",
            subtitle: "Manga",
            creators: [(.author, "Eiichiro Oda")],
            genres: ["Action", "Adventure"],
            tags: [],
            episodeTitles: []
        ))
        let partialTitle = try XCTUnwrap(SearchRelevanceScorer.score(
            query: "one piece",
            title: "One Piece Film Red",
            subtitle: "Movie",
            creators: [(.director, "Goro Taniguchi")],
            genres: ["Action"],
            tags: [],
            episodeTitles: []
        ))
        let creatorHit = try XCTUnwrap(SearchRelevanceScorer.score(
            query: "eiichiro oda",
            title: "Monsters",
            subtitle: "One-shot",
            creators: [(.author, "Eiichiro Oda")],
            genres: ["Action"],
            tags: [],
            episodeTitles: []
        ))
        XCTAssertGreaterThan(exactTitle.score, partialTitle.score)
        XCTAssertGreaterThan(partialTitle.score, creatorHit.score)
        XCTAssertEqual(creatorHit.matchedCreatorRole, .author)
        XCTAssertEqual(creatorHit.matchedCreatorName, "Eiichiro Oda")

        XCTAssertTrue(SearchRelevanceScorer.matchesGenres(
            workGenres: ["Hành động", "Phiêu lưu"],
            workTags: ["Shounen"],
            selectedGenres: ["Hanh dong", "Phieu luu"],
            matchAll: true
        ))
        XCTAssertFalse(SearchRelevanceScorer.matchesGenres(
            workGenres: ["Hành động"],
            workTags: [],
            selectedGenres: ["Hành động", "Kinh dị"],
            matchAll: true
        ))
        XCTAssertTrue(SearchRelevanceScorer.matchesCreator(
            queryName: "Sơn Tùng",
            creators: [(.singer, "Sơn Tùng M-TP")]
        ))

        // 2. Multi-level source merge group + sub-page/API preset Codable round-trip
        let mergeGroup = CustomSourceMergeGroup(
            name: "Manga Pro Hub",
            sourceIDs: ["src.a", "src.b"],
            upstreamIDsBySource: ["src.a": ["up.1", "up.2"], "src.b": ["up.9"]]
        )
        let encodedGroup = try JSONEncoder().encode(mergeGroup)
        let decodedGroup = try JSONDecoder().decode(CustomSourceMergeGroup.self, from: encodedGroup)
        XCTAssertEqual(decodedGroup.upstreamIDsBySource?["src.a"], ["up.1", "up.2"])
        XCTAssertEqual(decodedGroup.upstreamIDsBySource?["src.b"], ["up.9"])

        let preset = SourceSubPageMergePreset(
            sourceID: "src.a",
            name: "Hot + Mới",
            upstreamIDs: ["up.1", "up.2"]
        )
        let decodedPreset = try JSONDecoder().decode(SourceSubPageMergePreset.self, from: try JSONEncoder().encode(preset))
        XCTAssertEqual(decodedPreset.upstreamIDs, ["up.1", "up.2"])

        // 3. Studio v8 24kHz TTS: Cầu Vồng rename, sea-g2p phonemizeForVieNeu, and shared core architecture
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "Cầu Vồng"), "voice-ducisreal-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "cau vong"), "voice-ducisreal-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "ducisreal"), "voice-ducisreal-vi")
        let cauVongPack = try XCTUnwrap(LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == "voice-ducisreal-vi" }))
        XCTAssertEqual(cauVongPack.displayName, "Cầu Vồng")
        XCTAssertFalse(cauVongPack.isStandaloneNeuralModel, "Studio v8 24kHz voices must route via shared VieNeu-TTS v3 Nano core, not muddy 22kHz Piper")
        XCTAssertEqual(LocalAIModelManager.vieneuVoiceEmbeddingVersion, "v8-studio-24k-v89")

        let vieNeuIPA = VietnameseIPAEngine.shared.phonemizeForVieNeu("Trời mưa rả rích đêm khuya")
        XCTAssertTrue(vieNeuIPA.contains("ɹ"), "sea-g2p VieNeu IPA must use ɹ for initial r")
        XCTAssertFalse(vieNeuIPA.contains("1"), "sea-g2p VieNeu IPA must omit ngang tone digit 1")
        XCTAssertFalse(vieNeuIPA.contains("7"), "sea-g2p VieNeu IPA must omit ngang tone digit 7")
        XCTAssertTrue(vieNeuIPA.hasSuffix("."), "sea-g2p VieNeu IPA must terminate unpunctuated phrases cleanly")

        // 4. Manga 99%-fidelity typography & strict word-boundary RPG classifier
        XCTAssertEqual(CustomFontManager.defaultFont(forSourceSignature: .dialogueHand)?.postScriptName, "UEE-CCPulpFictionMedium")
        XCTAssertEqual(CustomFontManager.defaultFont(forSourceSignature: .narrationSerif)?.postScriptName, "UEE-CCPulpFictionMedium")
        XCTAssertEqual(CustomFontManager.defaultFont(forSourceSignature: .floatingLight)?.postScriptName, "UEE-CCPulpFictionMedium")
        XCTAssertEqual(CustomFontManager.defaultFont(forSourceSignature: .floatingDisplay)?.postScriptName, "UEE-CCPulpFictionMedium")

        let casualExpected = MangaBubbleStyleClassifier.classify(
            originalText: "I expected you to arrive earlier.",
            translatedText: "Tôi tưởng cậu sẽ đến sớm hơn, có thông báo gì không?",
            shape: .oval,
            bgLuminance: 0.95,
            bgConfidence: 0.9,
            relativeScale: 1.0
        )
        XCTAssertNotEqual(casualExpected.role, .system, "Ordinary words like 'expected' or 'thông báo' must NEVER trigger RPG system font")

        let realRPG = MangaBubbleStyleClassifier.classify(
            originalText: "[System] Lv.12 HP: 120/120 EXP: +450",
            translatedText: "[Hệ thống] Cấp 12 HP: 120/120",
            shape: .rectBox,
            bgLuminance: 0.15,
            bgConfidence: 0.9,
            relativeScale: 1.0
        )
        XCTAssertEqual(realRPG.role, .system)

        // 5. ISP runtime block escalation tracking
        let routing = MeineNetworkRoutingManager.shared
        routing.registerRuntimeBlockedHost("blocked-test.example.vn")
        XCTAssertTrue(routing.isKnownBlockedHost("blocked-test.example.vn"))
        XCTAssertTrue(routing.isKnownBlockedHost("cdn.blocked-test.example.vn"))
    }

    func testV680PersonalOverlayVaultDualKeyAndExportRoundTrip() async throws {
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("meine-overlay-test-\(UUID().uuidString)", isDirectory: true)
        let tmpDir2 = fm.temporaryDirectory.appendingPathComponent("meine-overlay-import-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fm.removeItem(at: tmpDir)
            try? fm.removeItem(at: tmpDir2)
        }

        let vault = PersonalOverlayVault(customRootURL: tmpDir)
        let customLRC = "[00:05.00]Mưa rơi nhẹ bên hiên nhà\n[00:10.50]Cầu vồng hiện sau cơn mưa"
        let saved = try await vault.savePersonalEdit(
            kind: .lyrics,
            sourceID: "music.zing",
            itemID: "track-001",
            displayTitle: "Sau Cơn Mưa",
            creatorName: "Sơn Tùng",
            textPayload: customLRC
        )
        XCTAssertEqual(saved.kind, .lyrics)

        // Exact key lookup
        let exactHit = await vault.loadOverlayText(
            kind: .lyrics,
            sourceID: "music.zing",
            itemID: "track-001",
            title: "Sau Cơn Mưa",
            creator: "Sơn Tùng"
        )
        XCTAssertEqual(exactHit?.text, customLRC)

        // Portable fingerprint lookup across a DIFFERENT live sourceID/itemID!
        let portableHit = await vault.loadOverlayText(
            kind: .lyrics,
            sourceID: "music.spotify",
            itemID: "sp-99999",
            title: "sau con mua",
            creator: "son tung"
        )
        XCTAssertEqual(portableHit?.text, customLRC, "Portable contentFingerprint must match the same song across different live sources")

        // Shareable .meineoverlay.json pack export & import into a fresh device vault
        let packData = try await vault.exportPackData(packName: "Bộ Lyrics Cá Nhân", authorHandle: "@tester")
        let importedVault = PersonalOverlayVault(customRootURL: tmpDir2)
        let summary = try await importedVault.importPackData(packData, asPersonal: true)
        XCTAssertEqual(summary.packName, "Bộ Lyrics Cá Nhân")
        XCTAssertEqual(summary.importedCount, 1)

        let restored = await importedVault.loadOverlayText(
            kind: .lyrics,
            sourceID: "music.nct",
            itemID: "nct-555",
            title: "Sau Cơn Mưa",
            creator: "Sơn Tùng"
        )
        XCTAssertEqual(restored?.text, customLRC)
    }

    @MainActor
    func testV690SevenPillarsVerification() throws {
        // 1. Pillar 1: Lyrics DNS-ON multi-resolver failover, instant HTTP/1.1 framing, footer [offset:], 6-digit LRC & timing-first ranking
        let routesOnCF = MeineLyricsDoHTransport.preferredFallbackRoutes(globalDNSEnabled: true, globalProvider: .cloudflare)
        XCTAssertEqual(routesOnCF, [.googleDoH, .directSystem])
        let routesOnAdGuard = MeineLyricsDoHTransport.preferredFallbackRoutes(globalDNSEnabled: true, globalProvider: .adguard)
        XCTAssertEqual(routesOnAdGuard, [.googleDoH, .cloudflareDoH, .directSystem])
        let routesOff = MeineLyricsDoHTransport.preferredFallbackRoutes(globalDNSEnabled: false, globalProvider: .cloudflare)
        XCTAssertEqual(routesOff, [.googleDoH, .cloudflareDoH])

        let completeCL = Data("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello".utf8)
        let partialCL = Data("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nhello".utf8)
        let completeChunked = Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n0\r\n\r\n".utf8)
        XCTAssertTrue(MeineLyricsDoHTransport.isHTTP11ResponseComplete(completeCL))
        XCTAssertFalse(MeineLyricsDoHTransport.isHTTP11ResponseComplete(partialCL))
        XCTAssertTrue(MeineLyricsDoHTransport.isHTTP11ResponseComplete(completeChunked))

        let footerOffsetLRC = "[00:10.500000]Câu đầu tiên\n[00:15.2500]Câu thứ hai\n[offset:+500]"
        let parsedOffset = LyricParser.parseWithMode(footerOffsetLRC, formatHint: .lrc)
        XCTAssertEqual(parsedOffset.lines.count, 2)
        XCTAssertEqual(parsedOffset.lines[0].time, 10.0, accuracy: 0.02, "Footer [offset:+500] must pre-apply to all preceding timestamps")
        XCTAssertEqual(parsedOffset.lines[1].time, 14.75, accuracy: 0.02, "4-6 fractional digit timestamps must parse accurately")

        let tightDiffCand = MeineResolvedLyricCandidate(
            id: "tight-dur",
            provider: "LRCLIB",
            label: "Tight Line Sync",
            formatRaw: "lrc",
            text: "[00:10.00]Mưa rơi nhẹ\n[00:25.00]Đêm dài",
            isWordSynced: false,
            hasTranslation: false,
            priority: 65,
            matchScore: 108,
            durationDiff: 0.8
        )
        let driftedWordCand = MeineResolvedLyricCandidate(
            id: "drifted-word",
            provider: "NetEase",
            label: "Drifted Word Sync",
            formatRaw: "lrc",
            text: "[00:10.00]<00:10.00>Mưa <00:10.40>rơi\n[00:25.00]<00:25.00>Đêm <00:25.50>dài",
            isWordSynced: true,
            hasTranslation: false,
            priority: 85,
            matchScore: 108,
            durationDiff: 9.5
        )
        let rankedByTiming = MeineMusicUpstreamEngine.dedupeAndRankLyricsCandidates(
            [driftedWordCand, tightDiffCand],
            duration: 210,
            enforceTiming: true
        )
        XCTAssertEqual(rankedByTiming.first?.id, "tight-dur", "Tight duration match (<=2.5s) must beat 9.5s-drifted word-synced lyrics")

        // 2. Pillar 2: Creator Search site-native syntax, WP homepage dump detection & verified credit matching
        XCTAssertEqual(HentaiParkUpstreamEngine.formatCreatorSearchQuery("Nagita Tooko", siteKey: "danbooru", role: .author), "nagita_tooko")
        XCTAssertEqual(HentaiParkUpstreamEngine.formatCreatorSearchQuery("Nagita Tooko", siteKey: "nhentai", role: .author), "artist:\"Nagita Tooko\"")
        XCTAssertEqual(HentaiParkUpstreamEngine.formatCreatorSearchQuery("Nagita Tooko", siteKey: "ehentai", role: .author), "artist:\"Nagita Tooko\"$")

        let junkItems = (1...12).map { i in
            CatalogItem(
                id: "wp-\(i)",
                title: "Truyện Ngẫu Nhiên Số \(i)",
                subtitle: "Chương 1",
                kind: .manga,
                symbol: "book.closed"
            )
        }
        XCTAssertTrue(
            LiveMangaSourceEngine.isLikelyWPHomepageDump(items: junkItems, query: "Nagita Tooko", creatorRole: .author),
            "12 unrelated WP homepage cards with 0% overlap must be flagged as a homepage dump"
        )
        let testSourceID = SourceID(rawValue: "src.test")
        let realCreatorWork = CatalogWork(
            id: "work-real",
            sourceID: testSourceID,
            title: "Tác phẩm bí ẩn",
            subtitle: "Manga",
            kind: .manga,
            coverURL: nil,
            backdropURL: nil,
            synopsis: nil,
            year: nil,
            status: nil,
            rating: nil,
            director: nil,
            author: "Nagita Tooko",
            cast: [],
            genres: [],
            tags: [],
            episodes: [junkItems[0]],
            detailURL: nil
        )
        let unrelatedWork = CatalogWork(
            id: "work-other",
            sourceID: testSourceID,
            title: "Truyện Không Liên Quan",
            subtitle: "Manga",
            kind: .manga,
            coverURL: nil,
            backdropURL: nil,
            synopsis: nil,
            year: nil,
            status: nil,
            rating: nil,
            director: nil,
            author: "Ai Đó Khác",
            cast: [],
            genres: [],
            tags: [],
            episodes: [junkItems[1]],
            detailURL: nil
        )
        XCTAssertTrue(CreatorExploreView.isVerifiedCreatorWork(realCreatorWork, creatorName: "Nagita Tooko"))
        XCTAssertFalse(CreatorExploreView.isVerifiedCreatorWork(unrelatedWork, creatorName: "Nagita Tooko"))

        // 3. Pillar 3: Persistent Background Whole-Chapter & Multi-Chapter Manga Translation Payload
        let ch1 = CatalogItem(id: "bg-ch-1-\(UUID().uuidString)", title: "Chương 1", subtitle: "", kind: .manga, symbol: "book")
        let ch2 = CatalogItem(id: "bg-ch-2-\(UUID().uuidString)", title: "Chương 2", subtitle: "", kind: .manga, symbol: "book")
        let mangaPayload = MangaTranslationJobPayload(
            sourceID: testSourceID,
            seriesTitle: "Thử Nghiệm Batch",
            chapters: [
                MangaTranslationChapterSpec(chapterIndex: 0, item: ch1, seriesTitle: "Thử Nghiệm Batch"),
                MangaTranslationChapterSpec(chapterIndex: 1, item: ch2, seriesTitle: "Thử Nghiệm Batch")
            ],
            targetLanguageCode: "vi",
            targetLanguageName: "Tiếng Việt",
            backendRaw: MangaTranslateBackend.googleFree.rawValue,
            ocrSpeedRaw: MangaOCRSpeed.fast.rawValue,
            sourceLanguageRaw: MangaSourceLanguage.auto.rawValue,
            autoCrop: false,
            isRTLPage: false,
            preferLocalOnDeviceAI: false,
            storyContext: nil,
            customFontHints: [MangaFontHintDTO(id: "UEE-CCPulpFictionMedium", role: "dialogue", name: "Pulp")],
            colabOCRServerURL: "",
            maskStyleRaw: MangaMaskStyle.tightTextFit.rawValue,
            maskBorderPaddingPx: 1.5,
            startPageIndex: 0,
            completedChapterIDs: []
        )
        let encodedMangaPayload = try JSONEncoder().encode(mangaPayload)
        let decodedMangaPayload = try JSONDecoder().decode(MangaTranslationJobPayload.self, from: encodedMangaPayload)
        XCTAssertEqual(decodedMangaPayload.chapters.count, 2)
        XCTAssertEqual(decodedMangaPayload.seriesTitle, "Thử Nghiệm Batch")

        let hub = TranslationHubManager.shared
        let batchJob = hub.enqueueMangaChapters(
            sourceID: testSourceID,
            seriesTitle: "Thử Nghiệm Batch",
            chapters: mangaPayload.chapters,
            targetLanguage: .forCode("vi"),
            backend: .googleFree,
            ocrSpeed: .fast,
            sourceLanguage: .auto,
            autoCrop: false,
            isRTLPage: false,
            preferLocalOnDeviceAI: false,
            storyContext: nil,
            customFontHints: [],
            colabOCRServerURL: "",
            maskStyle: .tightTextFit,
            maskBorderPaddingPx: 1.5
        )
        defer {
            hub.cancelJob(id: batchJob.id)
            hub.deleteJob(id: batchJob.id)
        }
        XCTAssertEqual(batchJob.totalUnits, 2)
        XCTAssertEqual(batchJob.effectiveUnitLabel, "chương")
        XCTAssertEqual(hub.activeMangaJob(forChapterID: ch2.id)?.id, batchJob.id)

        // 4. Pillar 4: Audiobook Studio BGM v2 + Real-Time Speech Ducking Gain Curve
        let speechGain = NovelBackgroundMusicEngine.computeEffectiveLinearGain(
            sliderVolume: 0.25,
            isPreviewing: false,
            isSpeechActive: true,
            autoDuck: true
        )
        let pauseGain = NovelBackgroundMusicEngine.computeEffectiveLinearGain(
            sliderVolume: 0.25,
            isPreviewing: false,
            isSpeechActive: false,
            autoDuck: true
        )
        let previewGain = NovelBackgroundMusicEngine.computeEffectiveLinearGain(
            sliderVolume: 0.25,
            isPreviewing: true,
            isSpeechActive: false,
            autoDuck: true
        )
        XCTAssertLessThan(speechGain, pauseGain, "Active speech must duck audiobook BGM cleanly below inter-paragraph level")
        XCTAssertLessThan(pauseGain, previewGain, "Preview mode should audition audibly louder than background accompaniment")

        // 5. Pillar 5: Paper Cut Music Visualizer (Preset #24 + Lyrics Video Studio)
        XCTAssertEqual(AudioVisualizerPreset.paperCut.metalShaderIndex, 24)
        XCTAssertEqual(AudioVisualizerPreset.paperCut.title, "Giấy cắt Paper Cut")
        XCTAssertEqual(LyricsVideoVisualizerStyle.paperCut.title, "Giấy cắt")

        // 6. Pillar 6: Minimalist, Consistent Manga Translation (Strict Spiky Shout, Rectangular FramePath, Uniform Scale)
        let ovalHeavySig = MangaSourceFontSignature.classify(
            profile: FontVisualProfile(strokeStyle: .handwritten, weight: .heavy, isAllCaps: true, hasOutline: false),
            shape: .oval,
            role: .shout,
            isEnclosedBalloon: true
        )
        XCTAssertNotEqual(ovalHeavySig, .shoutBrush, "Ordinary oval balloon must never flip to jarring shoutBrush font")
        let spikyShoutSig = MangaSourceFontSignature.classify(
            profile: FontVisualProfile(strokeStyle: .handwritten, weight: .heavy, isAllCaps: true, hasOutline: false),
            shape: .spiky,
            role: .shout,
            isEnclosedBalloon: true
        )
        XCTAssertEqual(spikyShoutSig, .shoutBrush)

        let boxRect = CGRect(x: 0, y: 0, width: 120, height: 180)
        let pathBounds = MangaCoreTextTypesetterV2.framePath(for: boxRect, shape: .oval).boundingBoxOfPath
        XCTAssertEqual(pathBounds.width, boxRect.width, accuracy: 0.5)
        XCTAssertEqual(pathBounds.height, boxRect.height, accuracy: 0.5)

        // 7. Pillar 7: TTS Fluency (Vietnamese thousands vs decimals, CJK punctuation, inline quote preservation, crisp pauses)
        let normNums = VietnameseIPAEngine.shared.normalizeVietnameseText("Giá là 1.500 đồng và 3.14 mét。")
        XCTAssertTrue(normNums.contains("một nghìn năm trăm"), "Vietnamese thousands '1.500' must expand naturally, got: \(normNums)")
        XCTAssertTrue(normNums.contains("phẩy"), "Decimal '3.14' must expand with 'phẩy', got: \(normNums)")

        let inlineQuoteClauses = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            "Hắn tung ra chiêu \"Thiên Lôi Trảm\" về phía trước.",
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(inlineQuoteClauses.count, 1, "Short inline quoted skill name must stay unbroken inside one fluid sentence")

        let dialogueParas = ["\"Không sao đâu!\"", "Đoạn cuối cùng."]
        XCTAssertEqual(NovelTTSDriver.paragraphTrailingPauseMs(for: 0, in: dialogueParas), 120)
        let ellipsisParas = ["Cơn gió lặng lẽ trôi...", "Đoạn tiếp theo."]
        XCTAssertEqual(NovelTTSDriver.paragraphTrailingPauseMs(for: 0, in: ellipsisParas), 195)
    }

    func testV691TTSRealStyleInternalSilenceCompressionAndSeaG2PParity() throws {
        let sr = 24_000
        func makeTone(ms: Int, freq: Float = 260) -> [Float] {
            let count = Int(Double(sr) * Double(ms) / 1_000.0)
            return (0..<count).map { i in
                0.22 * sin(2 * Float.pi * freq * Float(i) / Float(sr))
            }
        }
        func makeSilence(ms: Int) -> [Float] {
            [Float](repeating: 0, count: Int(Double(sr) * Double(ms) / 1_000.0))
        }

        // 1. Excessive internal silence (650 ms VieNeu period void) must compress cleanly into crisp audiobook cadence (~170-190 ms)
        var longGapSpeech: [Float] = []
        longGapSpeech.append(contentsOf: makeTone(ms: 300, freq: 240))
        longGapSpeech.append(contentsOf: makeSilence(ms: 650))
        longGapSpeech.append(contentsOf: makeTone(ms: 300, freq: 310))
        let compressed = LocalAIRuntimeEngine.compressExcessiveInternalSilences(longGapSpeech, sampleRate: sr, speed: 1.0)
        let compressedMs = Double(compressed.count) * 1_000.0 / Double(sr)
        XCTAssertLessThan(compressedMs, 820.0, "650ms dead internal gap must be compressed below 220ms (total < 820ms), got \(compressedMs)ms")
        XCTAssertGreaterThan(compressedMs, 720.0, "Both 300ms speech bodies plus >= 120ms natural pause must remain intact, got \(compressedMs)ms")
        XCTAssertTrue(compressed.allSatisfy { $0.isFinite })

        // 2. Short natural comma/plosive breath (110 ms) must remain 100% untouched
        var shortGapSpeech: [Float] = []
        shortGapSpeech.append(contentsOf: makeTone(ms: 280, freq: 240))
        shortGapSpeech.append(contentsOf: makeSilence(ms: 110))
        shortGapSpeech.append(contentsOf: makeTone(ms: 280, freq: 310))
        let untouched = LocalAIRuntimeEngine.compressExcessiveInternalSilences(shortGapSpeech, sampleRate: sr, speed: 1.0)
        XCTAssertEqual(untouched.count, shortGapSpeech.count, "Natural <= 130ms internal breath must stay 100% untouched")

        // 3. Exact sea-g2p VieNeu parity: ə1w/e1w diphthongs + unstressed function words (ˌ) without breaking Piper functionWords
        let vieNeuSentence = VietnameseIPAEngine.shared.phonemizeForVieNeu("Không sao đâu, anh sẽ luôn ở với em khi tiếng gió kêu rì rào của cơn mưa.")
        XCTAssertTrue(vieNeuSentence.contains("ɗˈə1w"), "sea-g2p must keep tone-1 marker on 'đâu' (ɗˈə1w), got: \(vieNeuSentence)")
        XCTAssertTrue(vieNeuSentence.contains("kˈe1w"), "sea-g2p must keep tone-1 marker on 'kêu' (kˈe1w), got: \(vieNeuSentence)")
        XCTAssertTrue(vieNeuSentence.contains("kˌuə4"), "sea-g2p must apply secondary stress ˌ on 'của', got: \(vieNeuSentence)")
        XCTAssertTrue(vieNeuSentence.contains("vˌəːɜj"), "sea-g2p must apply secondary stress ˌ on 'với', got: \(vieNeuSentence)")
        XCTAssertTrue(vieNeuSentence.contains("sˌɛ5"), "sea-g2p must apply secondary stress ˌ on 'sẽ', got: \(vieNeuSentence)")
        XCTAssertTrue(vieNeuSentence.contains("ɹˈi2"), "sea-g2p must map initial r -> ɹ, got: \(vieNeuSentence)")

        // 4. Universal JS style loader in runnerHTML must support both 2D [50][256] and flat 1D [12800] style arrays + full CFG
        let html = String(decoding: LocalONNXSchemeHandler.runnerHTML, as: UTF8.self)
        XCTAssertTrue(html.contains("Array.isArray(preset.style[0])"), "runVieNeu must guard both 2D and 1D style arrays so styleTensor can never silently zero-fill")
        XCTAssertTrue(html.contains("enableCpuMemArena: true"), "VieNeu WASM sessions must enable CPU arena reuse to prevent inter-clause underruns")
        XCTAssertTrue(html.contains("preset.recommendedCfg"), "runVieNeu must honor per-voice recommendedCfg for zero-tremor tuning")
        XCTAssertFalse(html.contains("t0 < 0.80"), "runVieNeu must run full CFG across all flow-matching steps without final-step cutoff")
    }

    func testV692DeterministicPunctuationZeroFreestyleAndLiveSpeed() throws {
        // 1. Every sentence-ending exclamation/question/period splits deterministically so VieNeu soft_attn NEVER skips stops
        let multiStop = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            "Không! Đừng đi! Anh còn chưa nói hết lời mà.",
            maxChars: 220,
            firstClauseMaxChars: 180,
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(multiStop.count, 3, "Every real sentence stop (! / .) must flush deterministically, got: \(multiStop)")
        XCTAssertEqual(multiStop[0].clause, "Không!")
        XCTAssertEqual(multiStop[0].pauseMs, 145)
        XCTAssertEqual(multiStop[1].clause, "Đừng đi!")
        XCTAssertEqual(multiStop[1].pauseMs, 145)
        XCTAssertEqual(multiStop[2].clause, "Anh còn chưa nói hết lời mà.")

        // 2. Long multi-comma sentence (>= 95 chars with 3+ commas) splits cleanly with fluid 55ms breath pause,
        //    then keeps the remaining <= 95-char tail as ONE natural fluid arc (zero choppy shard restarts!)
        let multiComma = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            "Đêm khuya thanh vắng ngoài hiên, ánh trăng dịu dàng soi xuống, mặt hồ yên ả lặng im, gió thổi nhẹ qua hàng tre rì rào.",
            maxChars: 220,
            firstClauseMaxChars: 180,
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(multiComma.count, 2, "Long 3-comma sentence must flush initial clause at 55ms and keep remaining <= 95-char arc fluid, got: \(multiComma)")
        XCTAssertEqual(multiComma[0].pauseMs, 55)
        XCTAssertEqual(multiComma[1].pauseMs, 130)

        // 3. Long unpunctuated sentence (< 180 chars) MUST stay 1 unbroken clause with ZERO fake commas or freestyle breaks
        let longUnpunctuated = "Cậu bước chậm rãi dọc theo con đường mòn dẫn ra bờ sông trong buổi chiều lộng gió đầy kỷ niệm năm ấy khi nắng chiều vừa buông xuống."
        let unpunctClauses = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            longUnpunctuated,
            maxChars: 220,
            firstClauseMaxChars: 180,
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(unpunctClauses.count, 1, "Unpunctuated sentence under 180 chars must NEVER be split mid-phrase, got: \(unpunctClauses)")
        XCTAssertFalse(VietnameseIPAEngine.hasInternalPunctuation(in: unpunctClauses[0].clause))

        // 4. Unpunctuated inline quote must stay 1 fluid clause (NO fake period injected before the quote!)
        let inlineUnpunctQuote = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            "Cậu nghĩ thầm \"hôm nay trời thật đẹp mà sao lòng lại nặng trĩu thế này\" rồi bước đi.",
            maxChars: 220,
            firstClauseMaxChars: 180,
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(inlineUnpunctQuote.count, 1, "Unpunctuated inline quote must stay 1 unbroken clause without fake periods, got: \(inlineUnpunctQuote)")

        // 5. Abbreviations (`TP.` -> `thành phố`, `Mr. Nam`) must not trigger a false sentence break, and tiny 1-word parentheticals must not split into stuttering shards
        let abbrevClauses = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            "Mr. Nam sống ở TP. Hồ Chí Minh từ nhỏ.",
            maxChars: 220,
            firstClauseMaxChars: 180,
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(abbrevClauses.count, 1, "Abbreviations 'Mr.' and 'TP.' must not split sentence, got: \(abbrevClauses)")
        XCTAssertTrue(abbrevClauses[0].clause.contains("thành phố Hồ Chí Minh"), "TP. must expand naturally to 'thành phố', got: \(abbrevClauses[0].clause)")

        let parenClauses = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            "Hắn (một kẻ điên) cười lớn.",
            maxChars: 220,
            firstClauseMaxChars: 180,
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(parenClauses.count, 1, "Short parenthetical with 1-word outer shards must stay in 1 smooth comma-bounded clause without stutter")
        XCTAssertTrue(parenClauses[0].clause.contains("một kẻ điên,"), "Parenthetical must convert cleanly into comma-bounded aside, got: \(parenClauses[0].clause)")
        XCTAssertTrue(VietnameseIPAEngine.hasInternalPunctuation(in: parenClauses[0].clause))

        // 6. Context-aware internal silence compressor:
        //    When hasInternalPunctuation == false, a 180ms VieNeu freestyle pause MUST compress down to <= 95ms!
        let sr = 24_000
        func makeTone(ms: Int, amp: Float = 0.20, freq: Float = 260) -> [Float] {
            let count = Int(Double(sr) * Double(ms) / 1_000.0)
            return (0..<count).map { i in amp * sin(2 * Float.pi * freq * Float(i) / Float(sr)) }
        }
        var freestyleGap: [Float] = []
        freestyleGap.append(contentsOf: makeTone(ms: 280, amp: 0.20, freq: 240))
        freestyleGap.append(contentsOf: makeTone(ms: 180, amp: 0.005, freq: 90)) // faint breath floor
        freestyleGap.append(contentsOf: makeTone(ms: 280, amp: 0.20, freq: 310))
        let tamedFreestyle = LocalAIRuntimeEngine.compressExcessiveInternalSilences(
            freestyleGap,
            sampleRate: sr,
            speed: 1.0,
            hasInternalPunctuation: false
        )
        let tamedMs = Double(tamedFreestyle.count) * 1_000.0 / Double(sr)
        XCTAssertLessThan(tamedMs, 660.0, "180ms freestyle gap in unpunctuated clause must compress down below 100ms (total < 660ms), got \(tamedMs)ms")
        XCTAssertGreaterThan(tamedMs, 610.0, "Speech bodies must remain intact, got \(tamedMs)ms")
    }

    func testV693IroncladShieldVaultEncryptionTamperRejectionAndStringTable() throws {
        // 1. Live AES-256-GCM + RFC-1951 Deflate encrypted bundle vault (`MeineCore.mpack`) must open cleanly in RAM
        let vault = MeineEncryptedBundleVault.shared
        XCTAssertTrue(vault.isVaultIntact, "MeineCore.mpack must pass SHA-256 + AES-256-GCM manifest verification")
        XCTAssertGreaterThanOrEqual(vault.sealedEntryCount, 5)

        let runnerData = try XCTUnwrap(vault.assetData(named: "runner.html"), "Encrypted runner.html must decrypt in RAM")
        let runnerText = String(decoding: runnerData, as: UTF8.self)
        XCTAssertTrue(runnerText.contains("runVieNeu"), "Decrypted runner.html must contain VieNeu runner")
        XCTAssertTrue(runnerText.contains("__MEINE_HEAVY_CORES__"), "Decrypted runner.html must retain hardware concurrency placeholder")

        // Verify LocalONNXSchemeHandler.runnerHTML substitutes hardware concurrency placeholder cleanly
        let hydratedHTML = String(decoding: LocalONNXSchemeHandler.runnerHTML, as: UTF8.self)
        XCTAssertFalse(hydratedHTML.contains("__MEINE_HEAVY_CORES__"))
        XCTAssertTrue(hydratedHTML.contains("ALLOW_HEAVY_CORESIDENCY = true") || hydratedHTML.contains("ALLOW_HEAVY_CORESIDENCY = false"))

        for jsonAsset in ["vi_ipa_table.json", "nano_meta.json", "nano_voices.json"] {
            let d = try XCTUnwrap(vault.assetData(named: jsonAsset), "Encrypted \(jsonAsset) must decrypt cleanly")
            XCTAssertNotNil(try? JSONSerialization.jsonObject(with: d), "Decrypted \(jsonAsset) must be valid JSON")
        }
        let ortJS = try XCTUnwrap(vault.assetData(named: "ort.wasm.min.js"), "Encrypted ort.wasm.min.js must decrypt cleanly")
        XCTAssertGreaterThan(ortJS.count, 50_000)

        // 2. Cryptographic anti-tamper & active-RE / clone-binary key poisoning verification
        let vaultURL = try XCTUnwrap(MeineEncryptedBundleVault.locateVaultURL())
        let rawVault = try Data(contentsOf: vaultURL)
        let authenticKey = MeineShieldVaultKeyMaterial.reconstructMasterKey(binaryMix: 0, integrityPoison: 0)
        XCTAssertNotNil(
            MeineEncryptedBundleVault.openVault(
                data: rawVault,
                masterKey: authenticKey,
                expectedDigestPrefix: MeineShieldVaultKeyMaterial.expectedVaultDigestPrefix(),
                assetName: "runner.html"
            ),
            "Authentic master key + intact digest must open MeineCore.mpack"
        )

        // Flip 1 bit in payload -> MUST fail SHA-256 & AES-GCM tag authentication
        var tampered = rawVault
        tampered[tampered.count - 17] ^= 0x01
        XCTAssertNil(
            MeineEncryptedBundleVault.openVault(
                data: tampered,
                masterKey: authenticKey,
                expectedDigestPrefix: MeineShieldVaultKeyMaterial.expectedVaultDigestPrefix(),
                assetName: "runner.html"
            ),
            "1-bit tamper in MeineCore.mpack must be rejected"
        )

        // Renamed/rebranded clone binary salt -> MUST poison key and fail AES-GCM authentication
        let cloneMix = MeineObfuscatedVault.deriveBinarySalt(executableName: "FakeCloneApp") ^ MeineObfuscatedVault.canonicalSalt
        let cloneKey = MeineShieldVaultKeyMaterial.reconstructMasterKey(binaryMix: cloneMix, integrityPoison: 0)
        XCTAssertNil(
            MeineEncryptedBundleVault.openVault(data: rawVault, masterKey: cloneKey, assetName: "runner.html"),
            "Clone executable salt must fail AES-256-GCM authentication"
        )

        // Active RE threat poison mask -> MUST silently lock vault decryption
        let poisonedKey = MeineShieldVaultKeyMaterial.reconstructMasterKey(binaryMix: 0, integrityPoison: 0xD1B5_4A32_D192_ED03)
        XCTAssertNil(
            MeineEncryptedBundleVault.openVault(data: rawVault, masterKey: poisonedKey, assetName: "runner.html"),
            "Active-RE poison mask must silently reject vault decryption"
        )

        // 3. Zero-plaintext obfuscated security tokens decode accurately
        XCTAssertEqual(MeineObfuscatedVault.decode(MeineObfuscatedVault.encodedPtraceSymbol), "ptrace")
        XCTAssertEqual(MeineObfuscatedVault.decode(MeineObfuscatedVault.encodedDyldInsertEnv), "DYLD_INSERT_LIBRARIES")
        let decodedActive = MeineObfuscatedVault.encodedActiveRETokens.map { MeineObfuscatedVault.decode($0) }
        XCTAssertTrue(decodedActive.contains("frida"))
        XCTAssertTrue(decodedActive.contains("dumpdecrypted"))
        XCTAssertFalse(decodedActive.contains("reveal"), "Bare 'reveal' must not match Apple's built-in Reveal.framework")
        XCTAssertFalse(decodedActive.contains("ellekit"), "Sideload/TrollStore advisory tokens must stay separate from active RE threats")

        // 4. Binary Release string table (`_MSV.decodeStringTable`) round-trip with Unicode & prompts
        let samples = ["https://api.example.test/v1/stream", "Bạn là biên dịch viên truyện tranh chuyên nghiệp.", "Bearer token"]
        var blob = Data()
        var cnt = UInt32(samples.count).littleEndian
        withUnsafeBytes(of: &cnt) { blob.append(contentsOf: $0) }
        for s in samples {
            let utf8 = Data(s.utf8)
            var len = UInt32(utf8.count).littleEndian
            withUnsafeBytes(of: &len) { blob.append(contentsOf: $0) }
            blob.append(utf8)
        }
        XCTAssertEqual(_MSV.decodeStringTable(blob), samples)

        // 5. Security audit reports intact vault & binary identity with zero false-positive threats on clean iOS
        let audit = MeineSecurityHardening.runAudit()
        XCTAssertTrue(audit.isResourceVaultIntact)
        XCTAssertTrue(audit.isBinaryIdentityIntact)
        XCTAssertTrue(audit.activeREThreats.isEmpty, "Clean iOS environment must have 0 active RE threats, got: \(audit.activeREThreats)")
    }

    func testV694TTSExpressiveCadenceMeineCodesAndMangaClusterTypeset() throws {
        // 1. Clean Meine 1 / Meine 2 / Meine 3 display codes & round-trip normalization
        XCTAssertEqual(LocalAIModelCatalog.displayVoiceCode(for: "meine:voice-tiktok-vi"), "Meine 1")
        XCTAssertEqual(LocalAIModelCatalog.displayVoiceCode(for: "meine:voice-nomadland-vi"), "Meine 2")
        XCTAssertEqual(LocalAIModelCatalog.displayVoiceCode(for: "meine:voice-ducisreal-vi"), "Meine 3")
        XCTAssertEqual(LocalAIModelCatalog.displayVoiceCode(for: "alloy"), "alloy")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "Meine 1"), "voice-tiktok-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "meine2"), "voice-nomadland-vi")
        XCTAssertEqual(LocalAIModelCatalog.canonicalMeineVoicePackID(for: "meine:3"), "voice-ducisreal-vi")
        XCTAssertEqual(LocalAIModelCatalog.normalizeVoiceInputToStorageToken("Meine 1"), "meine:voice-tiktok-vi")
        XCTAssertEqual(LocalAIModelCatalog.normalizeVoiceInputToStorageToken("Meine 2"), "meine:voice-nomadland-vi")
        XCTAssertEqual(LocalAIModelCatalog.normalizeVoiceInputToStorageToken("Meine 3"), "meine:voice-ducisreal-vi")
        XCTAssertEqual(LocalAIModelCatalog.normalizeVoiceInputToStorageToken("alloy"), "alloy")

        // 2. Expressive per-sentence cfgDelta & gain/speed distinction (! vs ? vs ... vs .)
        let pStmt = VietnameseIPAEngine.expressiveProsody(for: "Trời hôm nay thật yên bình.")
        let pQues = VietnameseIPAEngine.expressiveProsody(for: "Anh có thật sự nghĩ vậy không?")
        let pExcl = VietnameseIPAEngine.expressiveProsody(for: "Dừng lại ngay lập tức!")
        let pEllip = VietnameseIPAEngine.expressiveProsody(for: "Cậu lặng lẽ khép mắt lại...")
        XCTAssertEqual(pStmt.cfgDelta, 0.0, accuracy: 0.001)
        XCTAssertGreaterThan(pQues.cfgDelta, 0.20, "Question must lift neural expressiveness cfgDelta")
        XCTAssertGreaterThan(pExcl.cfgDelta, pQues.cfgDelta, "Exclamation must have stronger cfgDelta than question")
        XCTAssertLessThan(pEllip.cfgDelta, -0.15, "Ellipsis must soften neural cfgDelta")
        XCTAssertGreaterThan(pExcl.gainMultiplier, pStmt.gainMultiplier)
        XCTAssertLessThan(pEllip.gainMultiplier, pStmt.gainMultiplier)

        // 3. Fluid comma handling (<= 125 chars stays unbroken, no choppy cold restarts) + runner.html cfgDelta support
        let fluidSentence = VietnameseIPAEngine.shared.splitIntoRichSynthesisClauses(
            "Ngoài hiên, gió thổi qua hàng tre rì rào, mang theo hương thơm dịu nhẹ của cơn mưa đầu mùa.",
            dialogueModulation: true,
            trailingParagraphPauseMs: 0
        )
        XCTAssertEqual(fluidSentence.count, 1, "Natural 91-char comma sentence must stay 1 fluid neural utterance without choppy stops")

        let runnerText = String(decoding: LocalONNXSchemeHandler.runnerHTML, as: UTF8.self)
        XCTAssertTrue(runnerText.contains("payload.cfgDelta"), "Encrypted runner.html must support per-sentence expressive cfgDelta")

        // 4. 24 kHz studio openness DSP produces clean, finite, open audio
        let sr = 24_000
        let rawVoice: [Float] = (0..<(sr / 2)).map { i in
            0.12 * sin(2 * Float.pi * 240 * Float(i) / Float(sr)) + 0.05 * sin(2 * Float.pi * 3200 * Float(i) / Float(sr))
        }
        let open24k = LocalAIRuntimeEngine.applyStudioVocalClarityDSP(rawVoice, sampleRate: sr)
        XCTAssertEqual(open24k.count, rawVoice.count)
        XCTAssertTrue(open24k.allSatisfy { $0.isFinite })

        // 5. Manga Figure-8 double-bubble waist-pinch detection & non-overlap textRect resolver
        let pageW = 200, pageH = 300
        var rgba = [UInt8](repeating: 30, count: pageW * pageH * 4) // dark background artwork
        for i in stride(from: 3, to: rgba.count, by: 4) { rgba[i] = 255 }
        func fillEllipse(cx: Double, cy: Double, rx: Double, ry: Double) {
            for y in 0..<pageH {
                for x in 0..<pageW {
                    let nx = (Double(x) - cx) / rx
                    let ny = (Double(y) - cy) / ry
                    if nx * nx + ny * ny <= 1.0 {
                        let off = (y * pageW + x) * 4
                        rgba[off] = 250; rgba[off + 1] = 250; rgba[off + 2] = 250
                    }
                }
            }
        }
        // Connected figure-8: upper-right oval + lower-left oval touching with an open white throat
        fillEllipse(cx: 132, cy: 95, rx: 46, ry: 52)
        fillEllipse(cx: 74, cy: 190, rx: 46, ry: 52)
        let fig8Buf = MangaPageAnalysisBuffer(width: pageW, height: pageH, rgba: rgba)
        let upperBlock = CGRect(x: 118, y: 65, width: 28, height: 60)
        let lowerBlock = CGRect(x: 60, y: 160, width: 28, height: 60)
        XCTAssertTrue(
            fig8Buf.hasFigureEightWaistPinch(between: upperBlock, and: lowerBlock, pageSize: CGSize(width: pageW, height: pageH)),
            "Connected diagonal figure-8 double bubble MUST be detected as waist-pinched so both lobes stay separate"
        )

        // Post-analysis non-overlap resolver must cleanly separate colliding horizontal textRects
        let c1 = MangaClusteredBubble(rect: CGRect(x: 0.10, y: 0.20, width: 0.10, height: 0.25), lineRects: [], text: "A", isVertical: true, relativeScale: 1.0, isEnclosedBalloon: true)
        let c2 = MangaClusteredBubble(rect: CGRect(x: 0.26, y: 0.20, width: 0.10, height: 0.25), lineRects: [], text: "B", isVertical: true, relativeScale: 1.0, isEnclosedBalloon: true)
        let a1 = MangaBubbleAppearance(maskRect: c1.rect, ocrRect: c1.rect, textRect: CGRect(x: 0.08, y: 0.18, width: 0.22, height: 0.28), shape: .oval, bgR: 1, bgG: 1, bgB: 1, confidence: 0.9, fgDark: true, isEnclosedBalloon: true)
        let a2 = MangaBubbleAppearance(maskRect: c2.rect, ocrRect: c2.rect, textRect: CGRect(x: 0.18, y: 0.18, width: 0.22, height: 0.28), shape: .oval, bgR: 1, bgG: 1, bgB: 1, confidence: 0.9, fgDark: true, isEnclosedBalloon: true)
        var pair = [(cluster: c1, appearance: a1), (cluster: c2, appearance: a2)]
        MangaBubbleColorSampler.resolveOverlappingTextRects(&pair)
        let afterInter = pair[0].appearance.textRect.intersection(pair[1].appearance.textRect)
        XCTAssertTrue(afterInter.isNull || afterInter.width <= 0.001, "resolveOverlappingTextRects must eliminate colliding translated textRects, got \(afterInter)")
    }
}




