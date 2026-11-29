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
        XCTAssertEqual(ttmlLines.count, 4)
        XCTAssertGreaterThanOrEqual(ttmlLines[0].words.count, 4)
        XCTAssertEqual(ttmlLines[0].words[0].text, "Mưa")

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

    func testShortsPoolCountIsOne() {
        XCTAssertEqual(ShortsPlayerPool.shared.count, 1)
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
}
