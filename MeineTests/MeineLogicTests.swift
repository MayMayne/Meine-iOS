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
        XCTAssertEqual(decoded.design?.fontStyle, "editorialSerif")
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
        XCTAssertEqual(SpatialAudioMode.allCases.count, 3)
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
}
