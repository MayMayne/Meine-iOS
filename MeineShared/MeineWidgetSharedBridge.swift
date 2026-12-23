#if canImport(AppIntents)
import AppIntents
#endif
import CoreFoundation
import Foundation
import WidgetKit

// MARK: - Shared Widget Playback & Synced Lyrics Snapshot (Compiled in Both `Meine` and `MeineWidgets`)

struct MeineWidgetLyricCue: Codable, Hashable, Sendable {
    var time: Double
    var text: String
    var translation: String?
}

struct MeineWidgetPlaybackSnapshot: Codable, Equatable, Sendable {
    var trackID: String
    var title: String
    var artist: String
    var album: String
    var sourceName: String
    var isPlaying: Bool
    var elapsedSeconds: Double
    var durationSeconds: Double
    var snapshotDate: Date
    var accentHex: String
    var secondaryHex: String
    var hasArtworkFile: Bool
    var artworkRevision: Int
    var lyricCues: [MeineWidgetLyricCue]
    var currentLyricLine: String
    var nextLyricLine: String
    var currentLyricTranslation: String
    var activeCardStyleRaw: String

    static let placeholder = MeineWidgetPlaybackSnapshot(
        trackID: "",
        title: "Chưa phát bài hát nào",
        artist: "Mở Meine",
        album: "Meine Music",
        sourceName: "Meine",
        isPlaying: false,
        elapsedSeconds: 0,
        durationSeconds: 0,
        snapshotDate: Date(),
        accentHex: "#6366F1",
        secondaryHex: "#EC4899",
        hasArtworkFile: false,
        artworkRevision: 0,
        lyricCues: [],
        currentLyricLine: "Chưa phát nhạc",
        nextLyricLine: "Lời bài hát đồng bộ thời gian thực",
        currentLyricTranslation: "",
        activeCardStyleRaw: "cd"
    )

    func estimatedElapsed(at date: Date) -> Double {
        let base = max(0, elapsedSeconds)
        guard isPlaying else {
            return durationSeconds > 0 ? min(durationSeconds, base) : base
        }
        let delta = max(0, date.timeIntervalSince(snapshotDate))
        let total = base + delta
        return durationSeconds > 0 ? min(durationSeconds, total) : total
    }

    func progressFraction(at date: Date) -> Double {
        guard durationSeconds > 0.5 else { return 0 }
        return min(1.0, max(0.0, estimatedElapsed(at: date) / durationSeconds))
    }

    func lyricPair(at date: Date) -> (current: String, translation: String, next: String) {
        guard !lyricCues.isEmpty else {
            return (currentLyricLine, currentLyricTranslation, nextLyricLine)
        }
        let t = estimatedElapsed(at: date)
        var activeIdx = 0
        for (idx, cue) in lyricCues.enumerated() {
            if cue.time <= t + 0.15 {
                activeIdx = idx
            } else {
                break
            }
        }
        let active = lyricCues[activeIdx]
        let next = (activeIdx + 1 < lyricCues.count) ? lyricCues[activeIdx + 1].text : ""
        return (active.text, active.translation ?? "", next)
    }

    /// Builds a bounded, WidgetKit-budget-friendly schedule (<= 35 entries, spaced >= 1.5s)
    /// for time-synced lyric timeline rendering on the iOS Home Screen.
    static func buildScheduledLyricDates(
        for snapshot: MeineWidgetPlaybackSnapshot,
        from now: Date = Date(),
        maxEntries: Int = 35,
        minSpacingSeconds: Double = 1.5
    ) -> [Date] {
        var dates: [Date] = [now]
        guard snapshot.isPlaying, !snapshot.lyricCues.isEmpty, maxEntries > 1 else {
            return dates
        }
        let currentElapsed = snapshot.estimatedElapsed(at: now)
        var lastScheduled = now
        for cue in snapshot.lyricCues {
            guard dates.count < maxEntries else { break }
            let delta = cue.time - currentElapsed
            guard delta >= minSpacingSeconds else { continue }
            let candidate = now.addingTimeInterval(delta)
            if candidate.timeIntervalSince(lastScheduled) >= minSpacingSeconds {
                dates.append(candidate)
                lastScheduled = candidate
            }
        }
        return dates
    }
}

// MARK: - Runtime App Group Discovery (Works Across Official Dev Certs, SideStore, AltStore, LiveContainer & TrollStore)

enum MeineWidgetCommand: String, Codable, Sendable {
    case togglePlayPause
    case nextTrack
    case previousTrack
}

struct MeineWidgetCommandEnvelope: Codable, Sendable {
    var id: String
    var command: MeineWidgetCommand
    var issuedAt: Date
}

enum MeineWidgetAppGroup {
    static let snapshotFilename = "meine_widget_snapshot_v1.json"
    static let artworkFilename = "meine_widget_artwork_v1.jpg"
    static let commandFilename = "meine_widget_command_v1.json"
    static let darwinCommandNotification = "app.meine.ios.widget.command.notify"

    static let allWidgetKinds: [String] = [
        "MeineDiscPlayerWidget",
        "MeineRetroDeckWidget",
        "MeineNowPlayingCardWidget",
        "MeineSyncedLyricsWidget",
        "MeineLockScreenMusicWidget"
    ]

    private static let cachedAccessibleGroupIDs: [String] = discoverAllAccessibleAppGroupIDs()
    private static let cachedGroupID: String? = cachedAccessibleGroupIDs.first

    static var activeAppGroupID: String? { cachedGroupID }
    static var accessibleAppGroupIDs: [String] { cachedAccessibleGroupIDs }

    /// Reloads all Meine Home Screen & Lock Screen widgets immediately (both global + explicit per-kind).
    static func reloadAllMeineWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
        for kind in allWidgetKinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    /// Extracts canonical host bundle ID cleanly across Xcode, AltStore (`app.meine.ios.TEAM.widgets`),
    /// SideStore/Sideloadly (`app.meine.ios.widgets.TEAM`), and custom ESign/Feather bundle IDs.
    static func deriveHostBundleIDCandidates(from bundleID: String, isExtension: Bool) -> [String] {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var out: [String] = []
        func push(_ v: String) {
            let clean = v.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            if !clean.isEmpty && !out.contains(clean) { out.append(clean) }
        }
        if isExtension {
            for extToken in [".widgets", ".share", ".meineshare", ".meinewidgets"] {
                if let range = trimmed.range(of: "\(extToken).", options: .caseInsensitive) {
                    let withoutExt = trimmed[..<range.lowerBound] + "." + trimmed[range.upperBound...]
                    push(String(withoutExt))
                    push(String(trimmed[..<range.lowerBound]))
                }
                if let range = trimmed.range(of: extToken, options: .caseInsensitive) {
                    push(String(trimmed[..<range.lowerBound]))
                }
            }
            if let dotIdx = trimmed.lastIndex(of: ".") {
                let prefix = String(trimmed[..<dotIdx])
                if !prefix.hasSuffix(".widgets") && !prefix.hasSuffix(".share") {
                    push(prefix)
                }
            }
        }
        push(trimmed)
        return out
    }

    /// Reads the running binary's own Mach-O `CS_MAGIC_EMBEDDED_ENTITLEMENTS` (`0xFADE7171`) XML plist
    /// to recover the EXACT `com.apple.security.application-groups` stamped by ANY iOS sideloader
    /// (AltStore, SideStore, Sideloadly, ESign, KSign, Feather, Scarlet, Kravasign, TrollStore, Xcode).
    static func parseEmbeddedBinaryAppGroupIDs(from executableURL: URL? = Bundle.main.executableURL) -> [String] {
        guard let url = executableURL,
              let fh = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? fh.close() }

        let fileSize = (try? fh.seekToEnd()) ?? 0
        guard fileSize > 64 else { return [] }

        // Code signature & embedded entitlements live near the tail of the Mach-O binary (typically last 64KB–512KB)
        let readLen = min(fileSize, 524_288)
        let startOffset = fileSize - readLen
        guard (try? fh.seek(toOffset: startOffset)) != nil,
              let tailData = try? fh.read(upToCount: Int(readLen)),
              !tailData.isEmpty else { return [] }

        let magic = Data([0xFA, 0xDE, 0x71, 0x71]) // CS_MAGIC_EMBEDDED_ENTITLEMENTS
        var searchStart = tailData.startIndex
        var foundGroups: [String] = []

        while searchStart < tailData.endIndex,
              let hit = tailData.range(of: magic, in: searchStart..<tailData.endIndex) {
            let lenStart = hit.upperBound
            guard lenStart + 4 <= tailData.endIndex else { break }
            let blobLen = (Int(tailData[lenStart]) << 24)
                | (Int(tailData[lenStart + 1]) << 16)
                | (Int(tailData[lenStart + 2]) << 8)
                | Int(tailData[lenStart + 3])
            let xmlStart = lenStart + 4
            let xmlLen = blobLen - 8
            if xmlLen > 16 && xmlLen <= 131_072 && xmlStart + xmlLen <= tailData.endIndex {
                let xmlData = tailData.subdata(in: xmlStart..<(xmlStart + xmlLen))
                if let plist = try? PropertyListSerialization.propertyList(from: xmlData, format: nil) as? [String: Any],
                   let groups = plist["com.apple.security.application-groups"] as? [String] {
                    for g in groups {
                        let clean = g.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty && !clean.contains("*") && !foundGroups.contains(clean) {
                            foundGroups.append(clean)
                        }
                    }
                }
            }
            searchStart = hit.upperBound
        }
        return foundGroups
    }

    /// Discovers ALL accessible App Group identifiers in deterministic host-first priority order so
    /// `Meine.app` and `MeineWidgets.appex` ALWAYS converge on the exact same shared container.
    static func discoverAllAccessibleAppGroupIDs() -> [String] {
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let isExtension = Bundle.main.bundlePath.hasSuffix(".appex")
            || bundleID.lowercased().contains(".widgets")
            || bundleID.lowercased().contains(".meinewidgets")
        let hostBundleCandidates = deriveHostBundleIDCandidates(from: bundleID, isExtension: isExtension)

        var orderedCandidates: [String] = []
        func enqueue(_ raw: String) {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, !clean.contains("*"), !orderedCandidates.contains(clean) else { return }
            orderedCandidates.append(clean)
        }

        // 1. Exact entitlements embedded in our own signed binary (highest authority!)
        let binaryGroups = parseEmbeddedBinaryAppGroupIDs()
        for g in binaryGroups where !g.lowercased().contains(".widgets") { enqueue(g) }

        // 2. Host-derived canonical group IDs
        for h in hostBundleCandidates { enqueue("group.\(h)") }
        enqueue("group.app.meine.ios")

        // 3. Provisioned App Groups from embedded.mobileprovision (concrete + expanded wildcards)
        let (concreteProvisioned, wildcardPrefixes) = parseProvisionedAppGroupEntries()
        // Prefer meine-matching non-.widgets groups first so multi-app dev certs stay deterministic
        let sortedConcrete = concreteProvisioned.sorted { lhs, rhs in
            let lScore = rankAppGroupCandidate(lhs, hostBundles: hostBundleCandidates)
            let rScore = rankAppGroupCandidate(rhs, hostBundles: hostBundleCandidates)
            if lScore != rScore { return lScore > rScore }
            return lhs < rhs
        }
        for g in sortedConcrete { enqueue(g) }

        for prefix in wildcardPrefixes {
            for h in hostBundleCandidates { enqueue(prefix + h) }
            enqueue(prefix + "app.meine.ios")
            enqueue(prefix + "meine")
            enqueue(prefix + "meine.ios")
        }

        // 4. Any remaining binary groups (even if named with .widgets)
        for g in binaryGroups { enqueue(g) }

        // Validate every candidate against FileManager.containerURL (returns non-nil ONLY if kernel grants sandbox access)
        var accessible: [String] = []
        for cand in orderedCandidates {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: cand) {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    accessible.append(cand)
                }
            }
        }
        return accessible
    }

    private static func rankAppGroupCandidate(_ gid: String, hostBundles: [String]) -> Int {
        let low = gid.lowercased()
        var score = 0
        if low == "group.app.meine.ios" { score += 500 }
        for h in hostBundles {
            if low == "group.\(h.lowercased())" { score += 450 }
        }
        if low.contains("meine") { score += 200 }
        if low.contains(".widgets") { score -= 300 }
        return score
    }

    static func discoverAppGroupID() -> String? {
        discoverAllAccessibleAppGroupIDs().first
    }

    static func parseProvisionedAppGroupEntries(from data: Data? = nil) -> (concrete: [String], wildcardPrefixes: [String]) {
        let rawData: Data
        if let data {
            rawData = data
        } else if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
                  let loaded = try? Data(contentsOf: url) {
            rawData = loaded
        } else {
            return ([], [])
        }

        // Extract embedded XML plist between `<plist` and `</plist>` inside the CMS envelope
        guard let startRange = rawData.range(of: Data("<plist".utf8)),
              let endRange = rawData.range(of: Data("</plist>".utf8), options: .backwards, in: startRange.lowerBound..<rawData.endIndex) else {
            return ([], [])
        }
        let plistData = rawData.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let obj = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = obj["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return ([], [])
        }
        var concrete: [String] = []
        var wildcards: [String] = []
        for raw in groups {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed.contains("*") {
                if trimmed.hasSuffix("*") {
                    let prefix = String(trimmed.dropLast())
                    if prefix.hasPrefix("group.") && !wildcards.contains(prefix) {
                        wildcards.append(prefix)
                    }
                }
            } else if !concrete.contains(trimmed) {
                concrete.append(trimmed)
            }
        }
        return (concrete, wildcards)
    }

    static func parseProvisionedAppGroupIDs(from data: Data? = nil) -> [String] {
        parseProvisionedAppGroupEntries(from: data).concrete
    }

    static func parseProvisionedAppGroupID(from data: Data? = nil) -> String? {
        parseProvisionedAppGroupIDs(from: data).first
    }

    static func sharedContainerDirectories() -> [URL] {
        var dirs: [URL] = []
        for gid in cachedAccessibleGroupIDs {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gid),
               !dirs.contains(url) {
                dirs.append(url)
            }
        }
        if dirs.isEmpty {
            let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let fallback = base.appendingPathComponent("MeineWidgetSharedFallback", isDirectory: true)
            try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
            dirs.append(fallback)
        }
        return dirs
    }

    static func sharedContainerDirectory() -> URL {
        sharedContainerDirectories()[0]
    }

    static func snapshotURL() -> URL {
        sharedContainerDirectory().appendingPathComponent(snapshotFilename)
    }

    static func artworkURL() -> URL {
        sharedContainerDirectory().appendingPathComponent(artworkFilename)
    }

    static func commandURL() -> URL {
        sharedContainerDirectory().appendingPathComponent(commandFilename)
    }

    /// Diagnostic description for Settings/Widget Studio so sideloading users can instantly see App Group sync health.
    static func diagnosticsSummary() -> String {
        if let primary = cachedGroupID {
            if cachedAccessibleGroupIDs.count > 1 {
                return "Đã kết nối App Group: \(primary) (+\(cachedAccessibleGroupIDs.count - 1) nhóm dự phòng)"
            }
            return "Đã kết nối App Group: \(primary)"
        }
        let binCount = parseEmbeddedBinaryAppGroupIDs().count
        let provCount = parseProvisionedAppGroupIDs().count
        return "Chưa có quyền App Group khả dụng (binary: \(binCount), profile: \(provCount)). Khi ký IPA bằng ESign/SideStore/AltStore cần bật App Group cho cả Meine và MeineWidgets."
    }

    static func saveSnapshot(_ snapshot: MeineWidgetPlaybackSnapshot, artworkJPEG: Data? = nil, removeArtwork: Bool = false) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let writeOpts: Data.WritingOptions = [.atomic, .noFileProtection]
        let dirs = sharedContainerDirectories()

        if let data = try? encoder.encode(snapshot) {
            for dir in dirs {
                try? data.write(to: dir.appendingPathComponent(snapshotFilename), options: writeOpts)
            }
            for gid in cachedAccessibleGroupIDs {
                if let defaults = UserDefaults(suiteName: gid) {
                    defaults.set(data, forKey: snapshotFilename)
                    if removeArtwork {
                        defaults.removeObject(forKey: artworkFilename)
                    } else if let artworkJPEG, !artworkJPEG.isEmpty, artworkJPEG.count <= 96_000 {
                        defaults.set(artworkJPEG, forKey: artworkFilename)
                    }
                    defaults.synchronize()
                }
            }
        }
        if removeArtwork {
            for dir in dirs {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(artworkFilename))
            }
        } else if let artworkJPEG, !artworkJPEG.isEmpty {
            for dir in dirs {
                try? artworkJPEG.write(to: dir.appendingPathComponent(artworkFilename), options: writeOpts)
            }
        }
    }

    static func clearSnapshot() {
        var dirs = sharedContainerDirectories()
        let fallbackBase = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let fallback = fallbackBase.appendingPathComponent("MeineWidgetSharedFallback", isDirectory: true)
        if !dirs.contains(fallback) {
            dirs.append(fallback)
        }
        for dir in dirs {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(snapshotFilename))
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(artworkFilename))
        }
        for gid in cachedAccessibleGroupIDs {
            if let defaults = UserDefaults(suiteName: gid) {
                defaults.removeObject(forKey: snapshotFilename)
                defaults.removeObject(forKey: artworkFilename)
                defaults.synchronize()
            }
        }
        reloadAllMeineWidgets()
    }

    static func loadSnapshot() -> MeineWidgetPlaybackSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var best: MeineWidgetPlaybackSnapshot? = nil

        func consider(_ data: Data?) {
            guard let data, let decoded = try? decoder.decode(MeineWidgetPlaybackSnapshot.self, from: data) else { return }
            if let existing = best {
                if decoded.snapshotDate > existing.snapshotDate {
                    best = decoded
                }
            } else {
                best = decoded
            }
        }

        for dir in sharedContainerDirectories() {
            consider(try? Data(contentsOf: dir.appendingPathComponent(snapshotFilename)))
        }
        for gid in cachedAccessibleGroupIDs {
            if let defaults = UserDefaults(suiteName: gid) {
                consider(defaults.data(forKey: snapshotFilename))
            }
        }
        return best
    }

    static func loadArtworkData() -> Data? {
        for dir in sharedContainerDirectories() {
            if let data = try? Data(contentsOf: dir.appendingPathComponent(artworkFilename)), !data.isEmpty {
                return data
            }
        }
        for gid in cachedAccessibleGroupIDs {
            if let data = UserDefaults(suiteName: gid)?.data(forKey: artworkFilename), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    static func writePendingCommand(_ command: MeineWidgetCommand) {
        let env = MeineWidgetCommandEnvelope(id: UUID().uuidString, command: command, issuedAt: Date())
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(env) {
            for dir in sharedContainerDirectories() {
                try? data.write(to: dir.appendingPathComponent(commandFilename), options: [.atomic, .noFileProtection])
            }
            for gid in cachedAccessibleGroupIDs {
                if let defaults = UserDefaults(suiteName: gid) {
                    defaults.set(data, forKey: commandFilename)
                    defaults.synchronize()
                }
            }
        }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(darwinCommandNotification as CFString),
            nil,
            nil,
            true
        )
    }

    static func consumePendingCommand() -> MeineWidgetCommand? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var rawData: Data? = nil
        for dir in sharedContainerDirectories() {
            let url = dir.appendingPathComponent(commandFilename)
            if let data = try? Data(contentsOf: url) {
                try? FileManager.default.removeItem(at: url)
                rawData = data
                break
            }
        }
        if rawData == nil {
            for gid in cachedAccessibleGroupIDs {
                if let defaults = UserDefaults(suiteName: gid), let data = defaults.data(forKey: commandFilename) {
                    defaults.removeObject(forKey: commandFilename)
                    defaults.synchronize()
                    rawData = data
                    break
                }
            }
        }
        guard let data = rawData,
              let env = try? decoder.decode(MeineWidgetCommandEnvelope.self, from: data) else { return nil }
        // Ignore stale commands older than 15 seconds
        guard abs(Date().timeIntervalSince(env.issuedAt)) <= 15 else { return nil }
        return env.command
    }
}

// MARK: - Host App Command Router (Executes Widget Play/Pause/Next/Prev Intents)

@MainActor
final class MeineWidgetCommandRouter {
    static let shared = MeineWidgetCommandRouter()

    private var handler: (@MainActor (MeineWidgetCommand) -> Void)?
    private var darwinRegistered = false

    private init() {}

    func register(handler: @escaping @MainActor (MeineWidgetCommand) -> Void) {
        self.handler = handler
        registerDarwinObserverIfNeeded()
        if let pending = MeineWidgetAppGroup.consumePendingCommand() {
            handler(pending)
        }
    }

    func dispatch(_ command: MeineWidgetCommand) {
        if let handler {
            handler(command)
        } else {
            MeineWidgetAppGroup.writePendingCommand(command)
        }
    }

    private func registerDarwinObserverIfNeeded() {
        guard !darwinRegistered else { return }
        darwinRegistered = true
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            nil,
            { _, _, _, _, _ in
                Task { @MainActor in
                    if let cmd = MeineWidgetAppGroup.consumePendingCommand() {
                        MeineWidgetCommandRouter.shared.dispatch(cmd)
                    }
                }
            },
            MeineWidgetAppGroup.darwinCommandNotification as CFString,
            nil,
            .deliverImmediately
        )
    }
}

// MARK: - Interactive Home Screen Widget Playback Intents (AudioPlaybackIntent — Non-Launching!)

#if canImport(AppIntents)
@available(iOS 17.0, *)
struct MeineTogglePlayPauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Phát hoặc tạm dừng nhạc Meine"
    static let description = IntentDescription("Bật hoặc tạm dừng bài hát đang phát trong Meine.")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MeineWidgetCommandRouter.shared.dispatch(.togglePlayPause)
        }
        try? await Task.sleep(nanoseconds: 220_000_000)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct MeineNextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Chuyển bài hát tiếp theo"
    static let description = IntentDescription("Phát bài hát kế tiếp trong hàng đợi Meine.")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MeineWidgetCommandRouter.shared.dispatch(.nextTrack)
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct MeinePreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Quay lại bài hát trước"
    static let description = IntentDescription("Phát lại bài hát trước đó trong hàng đợi Meine.")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MeineWidgetCommandRouter.shared.dispatch(.previousTrack)
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
#endif

// MARK: - Dead-Code-Strip Retention Anchor (Called in MeineApp.init)

enum MeineWidgetIntentRegistry {
    private nonisolated(unsafe) static var retained: [Any.Type] = []

    @inline(never)
    @discardableResult
    static func registerAll() -> [Any.Type] {
        #if canImport(AppIntents)
        if #available(iOS 17.0, *) {
            let types: [Any.Type] = [
                MeineTogglePlayPauseIntent.self,
                MeineNextTrackIntent.self,
                MeinePreviousTrackIntent.self
            ]
            retained = types
            return types
        }
        #endif
        return []
    }
}
