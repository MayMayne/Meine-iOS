import AppIntents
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
        artist: "Mở Meine để bắt đầu nghe nhạc",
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
        currentLyricLine: "Chạm để mở trình phát nhạc Meine",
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

    private static let cachedGroupID: String? = discoverAppGroupID()

    /// Discovers the best available App Group identifier in priority order:
    /// 1) All non-wildcard `com.apple.security.application-groups` entries in `embedded.mobileprovision`
    /// 2) `"group.\(hostBundleID)"` (stripping any extension suffix when running inside `.appex`)
    /// 3) `"group.app.meine.ios"`
    static func discoverAppGroupID() -> String? {
        // 1. Parse embedded.mobileprovision if present (handles sideload re-signers that rewrite App Group IDs!)
        for provisioned in parseProvisionedAppGroupIDs() {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: provisioned) != nil {
                return provisioned
            }
        }

        // 2. Derive host bundle ID (strip last component when running inside any .appex extension)
        if let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty {
            var candidates: [String] = ["group.\(bundleID)"]
            let isExtension = Bundle.main.bundlePath.hasSuffix(".appex") || bundleID.hasSuffix(".widgets")
            if isExtension, let dotIdx = bundleID.lastIndex(of: ".") {
                let hostBundleID = String(bundleID[..<dotIdx])
                if !hostBundleID.isEmpty {
                    candidates.insert("group.\(hostBundleID)", at: 0)
                }
            }
            for derived in candidates {
                if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: derived) != nil {
                    return derived
                }
            }
        }

        // 3. Default canonical group ID
        let fallback = "group.app.meine.ios"
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: fallback) != nil {
            return fallback
        }
        return nil
    }

    static func parseProvisionedAppGroupIDs(from data: Data? = nil) -> [String] {
        let rawData: Data
        if let data {
            rawData = data
        } else if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
                  let loaded = try? Data(contentsOf: url) {
            rawData = loaded
        } else {
            return []
        }

        // Extract embedded XML plist between `<plist` and `</plist>` inside the CMS envelope
        guard let startRange = rawData.range(of: Data("<plist".utf8)),
              let endRange = rawData.range(of: Data("</plist>".utf8), options: .backwards, in: startRange.lowerBound..<rawData.endIndex) else {
            return []
        }
        let plistData = rawData.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let obj = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = obj["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }
        return groups
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains("*") }
    }

    static func parseProvisionedAppGroupID(from data: Data? = nil) -> String? {
        parseProvisionedAppGroupIDs(from: data).first
    }

    static func sharedContainerDirectory() -> URL {
        if let gid = cachedGroupID,
           let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gid) {
            return url
        }
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let fallback = base.appendingPathComponent("MeineWidgetSharedFallback", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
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

    static func saveSnapshot(_ snapshot: MeineWidgetPlaybackSnapshot, artworkJPEG: Data? = nil, removeArtwork: Bool = false) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: snapshotURL(), options: .atomic)
            if let gid = cachedGroupID, let defaults = UserDefaults(suiteName: gid) {
                defaults.set(data, forKey: snapshotFilename)
            }
        }
        if removeArtwork {
            try? FileManager.default.removeItem(at: artworkURL())
        } else if let artworkJPEG, !artworkJPEG.isEmpty {
            try? artworkJPEG.write(to: artworkURL(), options: .atomic)
        }
    }

    static func loadSnapshot() -> MeineWidgetPlaybackSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: snapshotURL()),
           let decoded = try? decoder.decode(MeineWidgetPlaybackSnapshot.self, from: data) {
            return decoded
        }
        if let gid = cachedGroupID,
           let defaults = UserDefaults(suiteName: gid),
           let data = defaults.data(forKey: snapshotFilename),
           let decoded = try? decoder.decode(MeineWidgetPlaybackSnapshot.self, from: data) {
            return decoded
        }
        return nil
    }

    static func loadArtworkData() -> Data? {
        try? Data(contentsOf: artworkURL())
    }

    static func writePendingCommand(_ command: MeineWidgetCommand) {
        let env = MeineWidgetCommandEnvelope(id: UUID().uuidString, command: command, issuedAt: Date())
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(env) {
            try? data.write(to: commandURL(), options: .atomic)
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
        let url = commandURL()
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let env = try? decoder.decode(MeineWidgetCommandEnvelope.self, from: data) else { return nil }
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

struct MeineTogglePlayPauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Phát hoặc tạm dừng nhạc Meine"
    static let description = IntentDescription("Bật hoặc tạm dừng bài hát đang phát trong Meine.")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MeineWidgetCommandRouter.shared.dispatch(.togglePlayPause)
        }
        try? await Task.sleep(for: .milliseconds(220))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct MeineNextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Chuyển bài hát tiếp theo"
    static let description = IntentDescription("Phát bài hát kế tiếp trong hàng đợi Meine.")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MeineWidgetCommandRouter.shared.dispatch(.nextTrack)
        }
        try? await Task.sleep(for: .milliseconds(250))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct MeinePreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Quay lại bài hát trước"
    static let description = IntentDescription("Phát lại bài hát trước đó trong hàng đợi Meine.")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MeineWidgetCommandRouter.shared.dispatch(.previousTrack)
        }
        try? await Task.sleep(for: .milliseconds(250))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Dead-Code-Strip Retention Anchor (Called in MeineApp.init)

enum MeineWidgetIntentRegistry {
    private nonisolated(unsafe) static var retained: [Any.Type] = []

    @inline(never)
    @discardableResult
    static func registerAll() -> [Any.Type] {
        let types: [Any.Type] = [
            MeineTogglePlayPauseIntent.self,
            MeineNextTrackIntent.self,
            MeinePreviousTrackIntent.self
        ]
        retained = types
        return types
    }
}
