import Foundation

// MARK: - Shared Share-Extension Handoff Bridge (Compiled in Both `Meine` and `MeineShareExtension`)

enum MeineShareDestinationKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case localLibrary = "local_library"
    case linkedServer = "linked_server"
    case downloads = "downloads"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .localLibrary: return "Thư viện Meine"
        case .linkedServer: return "Đẩy lên Máy chủ từ xa"
        case .downloads: return "Thư mục Tải về"
        }
    }

    var symbol: String {
        switch self {
        case .localLibrary: return "books.vertical.fill"
        case .linkedServer: return "icloud.and.arrow.up.fill"
        case .downloads: return "arrow.down.circle.fill"
        }
    }
}

struct MeineShareServerOption: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var kindLabel: String
    var remoteFolder: String
}

struct MeineShareHandoffItem: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var stagedRelativePath: String?
    var originalFileName: String
    var originalSourceURLString: String?
    var sharedURLString: String?
    var sharedText: String?
    var destinationKind: MeineShareDestinationKind
    var targetProfileID: String?
    var targetRemoteFolder: String?
    var askDeleteLocalAfterUpload: Bool
    var sizeBytes: Int64
    var createdAt: Date
}

enum MeineShareHandoffBridge {
    static let queueFilename = "meine_share_queue_v1.json"
    static let targetsFilename = "meine_share_targets_v1.json"
    static let inboxDirName = "ShareInbox"

    private static let cachedContainerDirectory: URL = computeShareContainerDirectory()

    static func discoverShareContainerDirectory() -> URL {
        cachedContainerDirectory
    }

    private static func computeShareContainerDirectory() -> URL {
        // Prefer the exact same App Group container discovery used by Meine & MeineWidgets
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        var candidates: [String] = []
        func push(_ raw: String) {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty && !clean.contains("*") && !candidates.contains(clean) {
                candidates.append(clean)
            }
        }
        // Parse embedded binary entitlements first for sideloaded bundles (AltStore/SideStore/ESign/Feather/TrollStore)
        if let execURL = Bundle.main.executableURL,
           let fh = try? FileHandle(forReadingFrom: execURL) {
            defer { try? fh.close() }
            if let fileSize = try? fh.seekToEnd(), fileSize > 64 {
                let readLen = min(fileSize, 524_288)
                if (try? fh.seek(toOffset: fileSize - readLen)) != nil,
                   let tail = try? fh.read(upToCount: Int(readLen)), !tail.isEmpty {
                    let magic = Data([0xFA, 0xDE, 0x71, 0x71])
                    var cursor = tail.startIndex
                    while cursor < tail.endIndex, let hit = tail.range(of: magic, in: cursor..<tail.endIndex) {
                        let lenStart = hit.upperBound
                        guard lenStart + 4 <= tail.endIndex else { break }
                        let blobLen = (Int(tail[lenStart]) << 24)
                            | (Int(tail[lenStart + 1]) << 16)
                            | (Int(tail[lenStart + 2]) << 8)
                            | Int(tail[lenStart + 3])
                        let xmlStart = lenStart + 4
                        let xmlLen = blobLen - 8
                        if xmlLen > 16 && xmlLen <= 131_072 && xmlStart + xmlLen <= tail.endIndex {
                            let xmlData = tail.subdata(in: xmlStart..<(xmlStart + xmlLen))
                            if let plist = try? PropertyListSerialization.propertyList(from: xmlData, format: nil) as? [String: Any],
                               let groups = plist["com.apple.security.application-groups"] as? [String] {
                                for g in groups where !g.lowercased().contains(".widgets") && !g.lowercased().contains(".share") {
                                    push(g)
                                }
                                for g in groups { push(g) }
                            }
                        }
                        cursor = hit.upperBound
                    }
                }
            }
        }
        if !bundleID.isEmpty {
            let base = bundleID
                .replacingOccurrences(of: ".share", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: ".widgets", with: "", options: .caseInsensitive)
            push("group.\(base)")
        }
        push("group.app.meine.ios")

        for gid in candidates {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gid) {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    return url
                }
            }
        }
        let fallback = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory()))
            .appendingPathComponent("MeineShareFallback", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    static func inboxDirectory() -> URL {
        let dir = discoverShareContainerDirectory().appendingPathComponent(inboxDirName, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func queueFileURL() -> URL {
        discoverShareContainerDirectory().appendingPathComponent(queueFilename)
    }

    static func targetsFileURL() -> URL {
        discoverShareContainerDirectory().appendingPathComponent(targetsFilename)
    }

    /// Host app calls this whenever linked storage profiles change so the Share Extension lists them immediately.
    static func saveServerOptions(_ options: [MeineShareServerOption]) {
        let url = targetsFileURL()
        if let data = try? JSONEncoder().encode(options) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func loadServerOptions() -> [MeineShareServerOption] {
        guard let data = try? Data(contentsOf: targetsFileURL()),
              let decoded = try? JSONDecoder().decode([MeineShareServerOption].self, from: data) else {
            return []
        }
        return decoded
    }

    static func loadPendingItems() -> [MeineShareHandoffItem] {
        guard let data = try? Data(contentsOf: queueFileURL()),
              let decoded = try? JSONDecoder().decode([MeineShareHandoffItem].self, from: data) else {
            return []
        }
        return decoded
    }

    static func savePendingItems(_ items: [MeineShareHandoffItem]) {
        let url = queueFileURL()
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func enqueueItems(_ newItems: [MeineShareHandoffItem]) {
        guard !newItems.isEmpty else { return }
        var existing = loadPendingItems()
        existing.append(contentsOf: newItems)
        savePendingItems(existing)
    }

    static func drainPendingItems() -> [MeineShareHandoffItem] {
        let items = loadPendingItems()
        if !items.isEmpty {
            savePendingItems([])
        }
        return items
    }

    static func stagedFileURL(for item: MeineShareHandoffItem) -> URL? {
        guard let rel = item.stagedRelativePath, !rel.isEmpty else { return nil }
        let safeRel = rel.replacingOccurrences(of: "..", with: "")
        return inboxDirectory().appendingPathComponent(safeRel)
    }

    static func stageFile(from sourceURL: URL, preferredName: String? = nil) throws -> (relativePath: String, fileName: String, sizeBytes: Int64) {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }

        let itemID = UUID().uuidString
        let rawName = preferredName.flatMap { $0.isEmpty ? nil : $0 } ?? sourceURL.lastPathComponent
        let safeName = rawName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let finalName = safeName.isEmpty ? "shared_\(itemID.prefix(8))" : safeName
        let folder = inboxDirectory().appendingPathComponent(itemID, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destURL = folder.appendingPathComponent(finalName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            try? FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destURL)
        let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return ("\(itemID)/\(finalName)", finalName, size)
    }

    static func stageData(_ data: Data, fileName: String) throws -> (relativePath: String, fileName: String, sizeBytes: Int64) {
        let itemID = UUID().uuidString
        let safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let finalName = safeName.isEmpty ? "shared_\(itemID.prefix(8)).bin" : safeName
        let folder = inboxDirectory().appendingPathComponent(itemID, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destURL = folder.appendingPathComponent(finalName)
        try data.write(to: destURL, options: .atomic)
        return ("\(itemID)/\(finalName)", finalName, Int64(data.count))
    }

    static func cleanupStagedItem(_ item: MeineShareHandoffItem) {
        guard let fileURL = stagedFileURL(for: item) else { return }
        let parentDir = fileURL.deletingLastPathComponent()
        if parentDir.deletingLastPathComponent().standardizedFileURL == inboxDirectory().standardizedFileURL {
            try? FileManager.default.removeItem(at: parentDir)
        } else {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
