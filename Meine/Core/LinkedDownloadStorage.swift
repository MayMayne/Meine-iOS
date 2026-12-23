import CryptoKit
import Foundation
import Security

// MARK: - Linked Download Storage Models

enum LinkedStorageTargetKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case googleDrive
    case oneDrive
    case dropbox
    case pikpak
    case yandexDisk
    case pcloud
    case webdav
    case nextcloud
    case alist
    case megaAlist
    case s3
    case sftp
    case ftp
    case nfs
    case localDocuments
    case localBookmark

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = Self(rawValue: raw) ?? .webdav
    }

    var title: String {
        switch self {
        case .googleDrive: return "Google Drive"
        case .oneDrive: return "OneDrive / SharePoint"
        case .dropbox: return "Dropbox"
        case .pikpak: return "PikPak Cloud (Torrent + Cloud)"
        case .yandexDisk: return "Yandex Disk"
        case .pcloud: return "pCloud"
        case .webdav: return "WebDAV / NAS"
        case .nextcloud: return "Nextcloud"
        case .alist: return "Alist / OpenList"
        case .megaAlist: return "MEGA / TeraBox (qua Alist)"
        case .s3: return "S3 / Cloudflare R2 / MinIO"
        case .sftp: return "SFTP / SSH (Cổng 22)"
        case .ftp: return "FTP / FTPS (Cổng 21/990)"
        case .nfs: return "NFSv3 / NAS (Cổng 2049)"
        case .localDocuments: return "Tệp iPhone · MeineDownloads"
        case .localBookmark: return "Thư mục ngoài (Files / iCloud / USB)"
        }
    }

    var shortTitle: String {
        switch self {
        case .googleDrive: return "Google Drive"
        case .oneDrive: return "OneDrive"
        case .dropbox: return "Dropbox"
        case .pikpak: return "PikPak"
        case .yandexDisk: return "Yandex Disk"
        case .pcloud: return "pCloud"
        case .webdav: return "WebDAV"
        case .nextcloud: return "Nextcloud"
        case .alist: return "Alist"
        case .megaAlist: return "MEGA / TeraBox"
        case .s3: return "S3 / R2"
        case .sftp: return "SFTP"
        case .ftp: return "FTP / FTPS"
        case .nfs: return "NFS"
        case .localDocuments: return "Tệp iPhone"
        case .localBookmark: return "Thư mục Files"
        }
    }

    var symbol: String {
        switch self {
        case .googleDrive: return "externaldrive.badge.icloud"
        case .oneDrive: return "cloud.fill"
        case .dropbox: return "shippingbox.fill"
        case .pikpak: return "bolt.shield.fill"
        case .yandexDisk: return "tray.full.fill"
        case .pcloud: return "icloud.and.arrow.up.fill"
        case .webdav: return "server.rack"
        case .nextcloud: return "cloud.circle.fill"
        case .alist: return "opticaldiscdrive.fill"
        case .megaAlist: return "externaldrive.fill.badge.wifi"
        case .s3: return "externaldrive.connected.to.line.below.fill"
        case .sftp: return "lock.shield.fill"
        case .ftp: return "network"
        case .nfs: return "externaldrive.connected.to.line.below.fill"
        case .localDocuments: return "folder.fill"
        case .localBookmark: return "externaldrive.badge.plus"
        }
    }

    var requiresEndpoint: Bool {
        switch self {
        case .localDocuments, .localBookmark, .googleDrive, .oneDrive, .dropbox, .pikpak:
            return false
        case .webdav, .nextcloud, .alist, .megaAlist, .s3, .sftp, .ftp, .nfs, .yandexDisk, .pcloud:
            return true
        }
    }

    var defaultEndpointURL: String {
        switch self {
        case .yandexDisk: return "https://webdav.yandex.com"
        case .pcloud: return "https://webdav.pcloud.com"
        default: return ""
        }
    }

    var supportsOAuthPKCE: Bool {
        switch self {
        case .googleDrive, .oneDrive, .dropbox: return true
        default: return false
        }
    }

    var supportsCloudBrowse: Bool { true }
}

enum LinkedStoragePolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case mirror
    case linkedOnly

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = Self(rawValue: raw) ?? .mirror
    }

    var title: String {
        switch self {
        case .mirror: return "Lưu kép (Máy + Kho liên kết)"
        case .linkedOnly: return "Chỉ lưu trên kho (Tiết kiệm máy)"
        }
    }

    var subtitle: String {
        switch self {
        case .mirror:
            return "Lưu cả trên máy và kho."
        case .linkedOnly:
            return "Xoá bản máy sau khi tải lên kho."
        }
    }
}

enum LinkedSyncState: String, Codable, Hashable, Sendable {
    case none
    case uploading
    case synced
    case failed
}

struct LinkedStorageProfile: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var name: String
    var kind: LinkedStorageTargetKind
    var policy: LinkedStoragePolicy
    var endpointURL: String?
    var remoteBasePath: String
    var bucket: String?
    var region: String?
    var relativeDocumentsSubpath: String?
    var bookmarkBase64: String?
    var autoUploadOnDownload: Bool
    var createdAt: Date
    var s3VirtualHostedStyle: Bool
    var oauthClientID: String?
    var accountEmail: String?
    var providerRegion: String?
    var port: Int?
    var tlsMode: String?
    var shareName: String?

    init(
        id: String = UUID().uuidString,
        name: String,
        kind: LinkedStorageTargetKind,
        policy: LinkedStoragePolicy = .mirror,
        endpointURL: String? = nil,
        remoteBasePath: String = "/MeineDownloads",
        bucket: String? = nil,
        region: String? = "auto",
        relativeDocumentsSubpath: String? = nil,
        bookmarkBase64: String? = nil,
        autoUploadOnDownload: Bool = true,
        createdAt: Date = Date(),
        s3VirtualHostedStyle: Bool = false,
        oauthClientID: String? = nil,
        accountEmail: String? = nil,
        providerRegion: String? = nil,
        port: Int? = nil,
        tlsMode: String? = nil,
        shareName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.policy = policy
        self.endpointURL = endpointURL
        self.remoteBasePath = remoteBasePath
        self.bucket = bucket
        self.region = region
        self.relativeDocumentsSubpath = relativeDocumentsSubpath
        self.bookmarkBase64 = bookmarkBase64
        self.autoUploadOnDownload = autoUploadOnDownload
        self.createdAt = createdAt
        self.s3VirtualHostedStyle = s3VirtualHostedStyle
        self.oauthClientID = oauthClientID
        self.accountEmail = accountEmail
        self.providerRegion = providerRegion
        self.port = port
        self.tlsMode = tlsMode
        self.shareName = shareName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Kho lưu trữ"
        kind = try c.decodeIfPresent(LinkedStorageTargetKind.self, forKey: .kind) ?? .webdav
        policy = try c.decodeIfPresent(LinkedStoragePolicy.self, forKey: .policy) ?? .mirror
        endpointURL = try c.decodeIfPresent(String.self, forKey: .endpointURL)
        remoteBasePath = try c.decodeIfPresent(String.self, forKey: .remoteBasePath) ?? "/MeineDownloads"
        bucket = try c.decodeIfPresent(String.self, forKey: .bucket)
        region = try c.decodeIfPresent(String.self, forKey: .region)
        relativeDocumentsSubpath = try c.decodeIfPresent(String.self, forKey: .relativeDocumentsSubpath)
        bookmarkBase64 = try c.decodeIfPresent(String.self, forKey: .bookmarkBase64)
        autoUploadOnDownload = try c.decodeIfPresent(Bool.self, forKey: .autoUploadOnDownload) ?? true
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        s3VirtualHostedStyle = try c.decodeIfPresent(Bool.self, forKey: .s3VirtualHostedStyle) ?? false
        oauthClientID = try c.decodeIfPresent(String.self, forKey: .oauthClientID)
        accountEmail = try c.decodeIfPresent(String.self, forKey: .accountEmail)
        providerRegion = try c.decodeIfPresent(String.self, forKey: .providerRegion)
        port = try c.decodeIfPresent(Int.self, forKey: .port)
        tlsMode = try c.decodeIfPresent(String.self, forKey: .tlsMode)
        shareName = try c.decodeIfPresent(String.self, forKey: .shareName)
    }

    private static func extractHostLabel(from raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let host = URL(string: trimmed)?.host, !host.isEmpty {
            return host
        }
        if !trimmed.contains("://"), let host = URL(string: "sftp://\(trimmed)")?.host, !host.isEmpty {
            return host
        }
        return trimmed
    }

    var summarySubtitle: String {
        let base = remoteBasePath.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .localDocuments:
            let sub = (relativeDocumentsSubpath ?? "MeineDownloads").trimmingCharacters(in: .whitespacesAndNewlines)
            return "Documents/\(sub.isEmpty ? "MeineDownloads" : sub)"
        case .localBookmark:
            return "Thư mục đã chọn trong Tệp"
        case .googleDrive:
            let acct = (accountEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return acct.isEmpty ? "Google Drive · \(base)" : "\(acct) · \(base)"
        case .oneDrive:
            let acct = (accountEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return acct.isEmpty ? "OneDrive · \(base)" : "\(acct) · \(base)"
        case .dropbox:
            let acct = (accountEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return acct.isEmpty ? "Dropbox · \(base)" : "\(acct) · \(base)"
        case .pikpak:
            let acct = (accountEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return acct.isEmpty ? "PikPak Cloud · Magnet / Torrent" : "\(acct) · PikPak"
        case .yandexDisk:
            let host = endpointURL.flatMap { URL(string: $0)?.host } ?? "webdav.yandex.com"
            return "\(host)\(base.hasPrefix("/") ? base : "/\(base)")"
        case .pcloud:
            let regionLabel = (providerRegion?.lowercased() == "eu") ? "EU" : "US"
            return "pCloud (\(regionLabel)) · \(base)"
        case .webdav, .nextcloud, .alist, .megaAlist:
            let host = endpointURL.flatMap { URL(string: $0)?.host } ?? (endpointURL ?? "")
            return host.isEmpty ? base : "\(host)\(base.hasPrefix("/") ? base : "/\(base)")"
        case .s3:
            let b = (bucket ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let host = endpointURL.flatMap { URL(string: $0)?.host } ?? "S3"
            return b.isEmpty ? host : "\(host)/\(b)"
        case .sftp:
            let host = Self.extractHostLabel(from: endpointURL)
            let portSuffix = port.map { ":\($0)" } ?? ""
            let suffix = base.isEmpty ? "/" : (base.hasPrefix("/") ? base : "/\(base)")
            return host.isEmpty ? "SFTP · \(suffix)" : "SFTP · \(host)\(portSuffix)\(suffix)"
        case .ftp:
            let host = Self.extractHostLabel(from: endpointURL)
            let portSuffix = port.map { ":\($0)" } ?? ""
            let isTLS = (tlsMode?.lowercased().contains("tls") == true)
                || (endpointURL?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("ftps") == true)
                || (endpointURL?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("ftpes") == true)
            let proto = isTLS ? "FTPS" : "FTP"
            let suffix = base.isEmpty ? "/" : (base.hasPrefix("/") ? base : "/\(base)")
            return host.isEmpty ? "\(proto) · \(suffix)" : "\(proto) · \(host)\(portSuffix)\(suffix)"
        case .nfs:
            let host = Self.extractHostLabel(from: endpointURL)
            let cleanShare = (shareName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let exportLabel = !cleanShare.isEmpty ? cleanShare : (base.isEmpty ? "/" : base)
            return host.isEmpty ? "NFSv3 · \(exportLabel)" : "NFSv3 · \(host):\(exportLabel)"
        }
    }
}

struct LinkedStorageSecret: Codable, Equatable, Sendable {
    var username: String?
    var password: String?
    var token: String?
    var accessKeyID: String?
    var secretAccessKey: String?
    var refreshToken: String?
    var tokenExpiresAt: Date?
    var oauthClientID: String?
    var privateKeyPEM: String?
    var keyPassphrase: String?

    init(
        username: String? = nil,
        password: String? = nil,
        token: String? = nil,
        accessKeyID: String? = nil,
        secretAccessKey: String? = nil,
        refreshToken: String? = nil,
        tokenExpiresAt: Date? = nil,
        oauthClientID: String? = nil,
        privateKeyPEM: String? = nil,
        keyPassphrase: String? = nil
    ) {
        self.username = username
        self.password = password
        self.token = token
        self.accessKeyID = accessKeyID
        self.secretAccessKey = secretAccessKey
        self.refreshToken = refreshToken
        self.tokenExpiresAt = tokenExpiresAt
        self.oauthClientID = oauthClientID
        self.privateKeyPEM = privateKeyPEM
        self.keyPassphrase = keyPassphrase
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = try c.decodeIfPresent(String.self, forKey: .username)
        password = try c.decodeIfPresent(String.self, forKey: .password)
        token = try c.decodeIfPresent(String.self, forKey: .token)
        accessKeyID = try c.decodeIfPresent(String.self, forKey: .accessKeyID)
        secretAccessKey = try c.decodeIfPresent(String.self, forKey: .secretAccessKey)
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken)
        tokenExpiresAt = try c.decodeIfPresent(Date.self, forKey: .tokenExpiresAt)
        oauthClientID = try c.decodeIfPresent(String.self, forKey: .oauthClientID)
        privateKeyPEM = try c.decodeIfPresent(String.self, forKey: .privateKeyPEM)
        keyPassphrase = try c.decodeIfPresent(String.self, forKey: .keyPassphrase)
    }

    var isEmpty: Bool {
        [username, password, token, accessKeyID, secretAccessKey, refreshToken, privateKeyPEM, keyPassphrase]
            .allSatisfy { ($0 ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

// MARK: - Keychain Vault for Linked Storage Credentials

enum LinkedStorageVault {
    private static func account(for profileID: String) -> String {
        "linked.storage.\(profileID)"
    }

    @discardableResult
    static func save(_ secret: LinkedStorageSecret, for profileID: String) -> Bool {
        guard let data = try? JSONEncoder().encode(secret) else { return false }
        let status = KeychainStore.set(
            data,
            account: account(for: profileID),
            accessibility: .afterFirstUnlockThisDeviceOnly
        )
        return status == errSecSuccess
    }

    static func load(for profileID: String) -> LinkedStorageSecret? {
        guard let data = KeychainStore.get(account: account(for: profileID)) else { return nil }
        return try? JSONDecoder().decode(LinkedStorageSecret.self, from: data)
    }

    static func remove(for profileID: String) {
        KeychainStore.remove(account: account(for: profileID))
    }

    static func exportSecrets(for profileIDs: [String]) -> [String: LinkedStorageSecret] {
        var result: [String: LinkedStorageSecret] = [:]
        for id in profileIDs {
            if let secret = load(for: id), !secret.isEmpty {
                result[id] = secret
            }
        }
        return result
    }
}

// MARK: - Safe Path Sanitizer

enum LinkedStoragePathBuilder {
    static func sanitizeSegment(_ raw: String, fallback: String = "Item", maxLength: Int = 72) -> String {
        let disallowed = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t\0")
        let cleaned = raw
            .unicodeScalars
            .map { scalar -> String in
                if disallowed.contains(scalar) || CharacterSet.controlCharacters.contains(scalar) {
                    return " "
                }
                return String(scalar)
            }
            .joined()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))

        guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else {
            return fallback
        }
        if cleaned.count <= maxLength { return cleaned }
        return String(cleaned.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func relativePath(sourceName: String, workTitle: String?, itemTitle: String, ext: String) -> String {
        let cleanExt = sanitizeSegment(ext, fallback: "bin", maxLength: 10)
            .replacingOccurrences(of: " ", with: "")
            .lowercased()
        let src = sanitizeSegment(sourceName, fallback: "Meine")
        let item = sanitizeSegment(itemTitle, fallback: "Media")
        if let workTitle, !workTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let work = sanitizeSegment(workTitle, fallback: "Library")
            if work.caseInsensitiveCompare(item) != .orderedSame {
                return "\(src)/\(work)/\(item).\(cleanExt)"
            }
        }
        return "\(src)/\(item).\(cleanExt)"
    }

    static func normalizeBasePath(_ raw: String) -> String {
        let segments = raw
            .split(separator: "/")
            .map(String.init)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        return segments.isEmpty ? "" : "/" + segments.joined(separator: "/")
    }
}

// MARK: - Pure-Swift Zero-OOM Store ZIP / CBZ Writer (IEEE CRC32)

enum ZIPStoreWriter {
    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { raw in
            for byte in raw {
                let idx = Int((crc ^ UInt32(byte)) & 0xFF)
                crc = crcTable[idx] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    /// Writes a standard uncompressed ZIP/CBZ archive directly to disk without holding the final archive in RAM.
    static func writeArchive(entries: [(name: String, data: Data)], to destinationURL: URL) throws {
        guard !entries.isEmpty else {
            throw MeineError.invalidSource
        }
        let parent = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        let tempURL = parent.appendingPathComponent(".meine-zip-\(UUID().uuidString).tmp")
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        guard let fh = try? FileHandle(forWritingTo: tempURL) else {
            throw MeineError.transport("Không thể tạo tệp lưu trữ CBZ")
        }

        struct CentralRecord {
            var nameData: Data
            var crc: UInt32
            var size: UInt32
            var localHeaderOffset: UInt32
        }

        var centralRecords: [CentralRecord] = []
        centralRecords.reserveCapacity(entries.count)
        var currentOffset: UInt64 = 0

        do {
            for entry in entries {
                let cleanName = entry.name
                    .replacingOccurrences(of: "\\", with: "/")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let nameData = Data((cleanName.isEmpty ? "page.jpg" : cleanName).utf8)
                guard entry.data.count <= Int(UInt32.max),
                      currentOffset <= UInt64(UInt32.max),
                      nameData.count <= Int(UInt16.max) else {
                    throw MeineError.transport("Tệp vượt quá giới hạn ZIP 32-bit")
                }
                let crc = crc32(entry.data)
                let size = UInt32(entry.data.count)
                let offset32 = UInt32(currentOffset)

                var localHeader = Data(capacity: 30 + nameData.count)
                localHeader.appendLE(UInt32(0x0403_4B50)) // Local file header signature
                localHeader.appendLE(UInt16(20))          // Version needed (2.0)
                localHeader.appendLE(UInt16(0x0800))      // UTF-8 filename flag
                localHeader.appendLE(UInt16(0))           // Compression method 0 (Store)
                localHeader.appendLE(UInt16(0))           // Mod time
                localHeader.appendLE(UInt16(0))           // Mod date
                localHeader.appendLE(crc)                 // CRC-32
                localHeader.appendLE(size)                // Compressed size
                localHeader.appendLE(size)                // Uncompressed size
                localHeader.appendLE(UInt16(nameData.count))
                localHeader.appendLE(UInt16(0))           // Extra field length
                localHeader.append(nameData)

                try fh.write(contentsOf: localHeader)
                try fh.write(contentsOf: entry.data)

                centralRecords.append(
                    CentralRecord(
                        nameData: nameData,
                        crc: crc,
                        size: size,
                        localHeaderOffset: offset32
                    )
                )
                currentOffset += UInt64(localHeader.count) + UInt64(entry.data.count)
            }

            guard currentOffset <= UInt64(UInt32.max),
                  centralRecords.count <= Int(UInt16.max) else {
                throw MeineError.transport("Kho CBZ vượt quá giới hạn kích thước hoặc số trang ZIP")
            }
            let cdOffset = UInt32(currentOffset)
            var cdSize: UInt64 = 0

            for rec in centralRecords {
                var cdHeader = Data(capacity: 46 + rec.nameData.count)
                cdHeader.appendLE(UInt32(0x0201_4B50)) // Central directory signature
                cdHeader.appendLE(UInt16(20))          // Version made by
                cdHeader.appendLE(UInt16(20))          // Version needed
                cdHeader.appendLE(UInt16(0x0800))      // UTF-8 flag
                cdHeader.appendLE(UInt16(0))           // Method 0 (Store)
                cdHeader.appendLE(UInt16(0))           // Mod time
                cdHeader.appendLE(UInt16(0))           // Mod date
                cdHeader.appendLE(rec.crc)
                cdHeader.appendLE(rec.size)
                cdHeader.appendLE(rec.size)
                cdHeader.appendLE(UInt16(rec.nameData.count))
                cdHeader.appendLE(UInt16(0))           // Extra length
                cdHeader.appendLE(UInt16(0))           // Comment length
                cdHeader.appendLE(UInt16(0))           // Disk number start
                cdHeader.appendLE(UInt16(0))           // Internal file attrs
                cdHeader.appendLE(UInt32(0))           // External file attrs
                cdHeader.appendLE(rec.localHeaderOffset)
                cdHeader.append(rec.nameData)

                try fh.write(contentsOf: cdHeader)
                cdSize += UInt64(cdHeader.count)
            }

            var eocd = Data(capacity: 22)
            eocd.appendLE(UInt32(0x0605_4B50))                 // EOCD signature
            eocd.appendLE(UInt16(0))                           // Disk number
            eocd.appendLE(UInt16(0))                           // CD start disk
            eocd.appendLE(UInt16(centralRecords.count))        // Entries on disk
            eocd.appendLE(UInt16(centralRecords.count))        // Total entries
            eocd.appendLE(UInt32(cdSize))                      // CD size
            eocd.appendLE(cdOffset)                            // CD offset
            eocd.appendLE(UInt16(0))                           // Comment length
            try fh.write(contentsOf: eocd)

            try fh.close()
            try? FileManager.default.removeItem(at: destinationURL)
            try FileManager.default.moveItem(at: tempURL, to: destinationURL)
        } catch {
            try? fh.close()
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}

// MARK: - Pure CryptoKit AWS Signature V4 Signer (S3 / Cloudflare R2 / MinIO)

enum AWSSigV4Signer {
    /// 100% thread-safe UTC ISO-8601 formatter using value-type Calendar (zero shared mutable DateFormatter).
    private static func utcDateStrings(for date: Date) -> (amzDate: String, dateStamp: String) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        let h = comps.hour ?? 0
        let min = comps.minute ?? 0
        let s = comps.second ?? 0
        let dateStamp = String(format: "%04d%02d%02d", y, m, d)
        let amzDate = String(format: "%04d%02d%02dT%02d%02d%02dZ", y, m, d, h, min, s)
        return (amzDate, dateStamp)
    }

    static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(fileURL: URL) throws -> String {
        let fh = try FileHandle(forReadingFrom: fileURL)
        defer { try? fh.close() }
        var hasher = SHA256()
        while true {
            let chunk = try fh.read(upToCount: 256 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func signedHeaders(
        method: String,
        url: URL,
        region: String,
        service: String = "s3",
        accessKey: String,
        secretKey: String,
        payloadSHA256: String,
        date: Date = Date(),
        extraHeaders: [String: String] = [:]
    ) -> [String: String] {
        let (amzDate, dateStamp) = utcDateStrings(for: date)
        let cleanRegion = region.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "auto" : region

        var hostHeader = url.host ?? ""
        if let port = url.port {
            let isDefault = (url.scheme == "https" && port == 443) || (url.scheme == "http" && port == 80)
            if !isDefault { hostHeader += ":\(port)" }
        }

        var lowerHeaders: [String: String] = [
            "host": hostHeader,
            "x-amz-content-sha256": payloadSHA256,
            "x-amz-date": amzDate
        ]
        for (k, v) in extraHeaders {
            lowerHeaders[k.lowercased()] = v.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let sortedKeys = lowerHeaders.keys.sorted()
        let canonicalHeaders = sortedKeys.map { "\($0):\(lowerHeaders[$0] ?? "")\n" }.joined()
        let signedHeadersStr = sortedKeys.joined(separator: ";")

        let canonicalURI = canonicalPath(from: url)
        let canonicalQuery = canonicalQueryString(from: url)

        let canonicalRequest = [
            method.uppercased(),
            canonicalURI,
            canonicalQuery,
            canonicalHeaders,
            signedHeadersStr,
            payloadSHA256
        ].joined(separator: "\n")

        let credentialScope = "\(dateStamp)/\(cleanRegion)/\(service)/aws4_request"
        let stringToSign = [
            "AWS4-HMAC-SHA256",
            amzDate,
            credentialScope,
            sha256Hex(of: Data(canonicalRequest.utf8))
        ].joined(separator: "\n")

        let kDate = hmacSHA256(key: Data("AWS4\(secretKey)".utf8), message: Data(dateStamp.utf8))
        let kRegion = hmacSHA256(key: kDate, message: Data(cleanRegion.utf8))
        let kService = hmacSHA256(key: kRegion, message: Data(service.utf8))
        let kSigning = hmacSHA256(key: kService, message: Data("aws4_request".utf8))
        let signature = hmacSHA256(key: kSigning, message: Data(stringToSign.utf8))
            .map { String(format: "%02x", $0) }
            .joined()

        let authorization = "AWS4-HMAC-SHA256 Credential=\(accessKey)/\(credentialScope), SignedHeaders=\(signedHeadersStr), Signature=\(signature)"

        var out = extraHeaders
        out["Host"] = hostHeader
        out["x-amz-date"] = amzDate
        out["x-amz-content-sha256"] = payloadSHA256
        out["Authorization"] = authorization
        return out
    }

    private static func hmacSHA256(key: Data, message: Data) -> Data {
        let symKey = SymmetricKey(data: key)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: symKey)
        return Data(mac)
    }

    static func awsEncodeComponent(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    static func awsEncodePath(_ path: String) -> String {
        if path.isEmpty || path == "/" { return "/" }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.map { awsEncodeComponent(String($0)) }.joined(separator: "/")
    }

    private static func canonicalPath(from url: URL) -> String {
        let compsPath = URLComponents(url: url, resolvingAgainstBaseURL: false)?.path
        var raw = (compsPath?.isEmpty == false ? compsPath : nil) ?? (url.path.isEmpty ? "/" : url.path)
        if url.hasDirectoryPath && !raw.hasSuffix("/") {
            raw += "/"
        }
        return awsEncodePath(raw)
    }

    /// Builds an S3/R2/MinIO object URL using exact RFC 3986 segment encoding matching SigV4 canonical URI signing.
    static func buildS3ObjectURL(
        endpoint: URL,
        bucket: String,
        basePath: String,
        relativePath: String,
        virtualHostedStyle: Bool = false,
        isFolder: Bool = false
    ) -> (url: URL, canonicalKey: String) {
        let cleanBucket = bucket.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let baseSegs = LinkedStoragePathBuilder.normalizeBasePath(basePath)
            .split(separator: "/")
            .map(String.init)
        let relSegs = relativePath
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        let keySegments = baseSegs + relSegs
        var canonicalKey = keySegments.joined(separator: "/")
        if isFolder && !canonicalKey.isEmpty && !canonicalKey.hasSuffix("/") {
            canonicalKey += "/"
        }

        var comps = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) ?? URLComponents()
        var pathSegments: [String] = []
        if virtualHostedStyle, !cleanBucket.isEmpty, let host = comps.host, !host.lowercased().hasPrefix("\(cleanBucket.lowercased()).") {
            comps.host = "\(cleanBucket).\(host)"
        } else if !cleanBucket.isEmpty {
            pathSegments.append(cleanBucket)
        }
        pathSegments.append(contentsOf: keySegments)
        var encodedPath = "/" + pathSegments.map { awsEncodeComponent($0) }.joined(separator: "/")
        if isFolder && !encodedPath.hasSuffix("/") {
            encodedPath += "/"
        }
        comps.percentEncodedPath = encodedPath
        return (comps.url ?? endpoint, canonicalKey)
    }

    /// Generates an AWS SigV4 query-string presigned GET URL so AVPlayer & VLCKit can stream directly without custom headers.
    static func presignedGetURL(
        url: URL,
        region: String,
        service: String = "s3",
        accessKey: String,
        secretKey: String,
        expiresSeconds: Int = 7200,
        date: Date = Date()
    ) -> URL? {
        let (amzDate, dateStamp) = utcDateStrings(for: date)
        let cleanRegion = region.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "auto" : region
        let ttl = max(60, min(expiresSeconds, 604_800))

        var hostHeader = url.host ?? ""
        if let port = url.port {
            let isDefault = (url.scheme == "https" && port == 443) || (url.scheme == "http" && port == 80)
            if !isDefault { hostHeader += ":\(port)" }
        }
        let credentialScope = "\(dateStamp)/\(cleanRegion)/\(service)/aws4_request"
        let credential = "\(accessKey)/\(credentialScope)"

        var pairs: [(String, String)] = [
            ("X-Amz-Algorithm", "AWS4-HMAC-SHA256"),
            ("X-Amz-Credential", credential),
            ("X-Amz-Date", amzDate),
            ("X-Amz-Expires", "\(ttl)"),
            ("X-Amz-SignedHeaders", "host")
        ]
        if let existing = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
            for item in existing where !item.name.hasPrefix("X-Amz-") {
                pairs.append((item.name, item.value ?? ""))
            }
        }
        var encodedPairs: [(String, String)] = []
        encodedPairs.reserveCapacity(pairs.count)
        for pair in pairs {
            encodedPairs.append((awsEncodeComponent(pair.0), awsEncodeComponent(pair.1)))
        }
        encodedPairs.sort { lhs, rhs in
            if lhs.0 == rhs.0 {
                return lhs.1 < rhs.1
            }
            return lhs.0 < rhs.0
        }
        var queryParts: [String] = []
        queryParts.reserveCapacity(encodedPairs.count)
        for pair in encodedPairs {
            queryParts.append("\(pair.0)=\(pair.1)")
        }
        let canonicalQuery = queryParts.joined(separator: "&")

        let canonicalURI = canonicalPath(from: url)
        let canonicalHeaders = "host:\(hostHeader)\n"
        let canonicalRequest = [
            "GET",
            canonicalURI,
            canonicalQuery,
            canonicalHeaders,
            "host",
            "UNSIGNED-PAYLOAD"
        ].joined(separator: "\n")

        let stringToSign = [
            "AWS4-HMAC-SHA256",
            amzDate,
            credentialScope,
            sha256Hex(of: Data(canonicalRequest.utf8))
        ].joined(separator: "\n")

        let kDate = hmacSHA256(key: Data("AWS4\(secretKey)".utf8), message: Data(dateStamp.utf8))
        let kRegion = hmacSHA256(key: kDate, message: Data(cleanRegion.utf8))
        let kService = hmacSHA256(key: kRegion, message: Data(service.utf8))
        let kSigning = hmacSHA256(key: kService, message: Data("aws4_request".utf8))
        let signature = hmacSHA256(key: kSigning, message: Data(stringToSign.utf8))
            .map { String(format: "%02x", $0) }
            .joined()

        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        comps.percentEncodedQuery = "\(canonicalQuery)&X-Amz-Signature=\(signature)"
        return comps.url
    }

    private static func canonicalQueryString(from url: URL) -> String {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems, !items.isEmpty else {
            return ""
        }
        var pairs: [(String, String)] = []
        pairs.reserveCapacity(items.count)
        for item in items {
            let encodedName = awsEncodeComponent(item.name)
            let encodedValue = awsEncodeComponent(item.value ?? "")
            pairs.append((encodedName, encodedValue))
        }
        pairs.sort { lhs, rhs in
            if lhs.0 == rhs.0 {
                return lhs.1 < rhs.1
            }
            return lhs.0 < rhs.0
        }
        var parts: [String] = []
        parts.reserveCapacity(pairs.count)
        for pair in pairs {
            parts.append("\(pair.0)=\(pair.1)")
        }
        return parts.joined(separator: "&")
    }
}

// MARK: - Dropbox ASCII Header Encoder (`Dropbox-API-Arg` requires strict 7-bit ASCII JSON)

enum DropboxAPIArgEncoder {
    /// Serializes a JSON object into strict 7-bit ASCII by escaping every non-ASCII code unit as `\uXXXX` (including UTF-16 surrogate pairs).
    static func encode(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let raw = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return escapeToASCII(raw)
    }

    static func escapeToASCII(_ json: String) -> String {
        var out = String()
        out.reserveCapacity(json.count + 32)
        for scalar in json.unicodeScalars {
            if scalar.value >= 0x20 && scalar.value <= 0x7E {
                out.unicodeScalars.append(scalar)
            } else {
                for unit in String(scalar).utf16 {
                    out += String(format: "\\u%04x", unit)
                }
            }
        }
        return out
    }
}

// MARK: - Nextcloud Auto-DAV Endpoint Discovery

enum NextcloudDAVDiscovery {
    /// Resolves a bare Nextcloud base URL (`https://cloud.example.com`) into its full DAV files root (`/remote.php/dav/files/<user>/`).
    static func resolveWebDAVRoot(endpoint: URL, secret: LinkedStorageSecret?) async -> URL {
        let lowerPath = endpoint.path.lowercased()
        if lowerPath.contains("/remote.php/dav/files/") || lowerPath.contains("/remote.php/webdav") {
            return endpoint
        }
        var originComps = URLComponents()
        originComps.scheme = endpoint.scheme
        originComps.host = endpoint.host
        originComps.port = endpoint.port
        guard let origin = originComps.url else { return endpoint }

        // Probe Nextcloud OCS user endpoint to get the canonical DAV user ID (often different from email login!)
        if let ocsURL = URL(string: "\(origin.absoluteString)/ocs/v2.php/cloud/user?format=json") {
            var req = URLRequest(url: ocsURL)
            req.timeoutInterval = 12
            req.setValue("true", forHTTPHeaderField: "OCS-APIRequest")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let token = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            } else if let user = secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines), !user.isEmpty {
                let encoded = Data("\(user):\(secret?.password ?? "")".utf8).base64EncodedString()
                req.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
            }
            if let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let json = JSONValue.decodeFast(from: data),
               let davUser = json["ocs"]?["data"]?["id"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !davUser.isEmpty {
                var davURL = origin
                davURL.appendPathComponent("remote.php")
                davURL.appendPathComponent("dav")
                davURL.appendPathComponent("files")
                davURL.appendPathComponent(davUser)
                return davURL
            }
        }
        if let user = secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines), !user.isEmpty {
            var davURL = origin
            davURL.appendPathComponent("remote.php")
            davURL.appendPathComponent("dav")
            davURL.appendPathComponent("files")
            davURL.appendPathComponent(user)
            return davURL
        }
        return endpoint
    }
}

// MARK: - Shared Alist / OpenList JWT Token Cache

actor AlistTokenStore {
    static let shared = AlistTokenStore()

    private struct CachedJWT {
        let token: String
        let fetchedAt: Date
    }

    private var cache: [String: CachedJWT] = [:]
    private let ttl: TimeInterval = 20 * 3600

    func resolveToken(origin: String, secret: LinkedStorageSecret?, forceRefresh: Bool = false) async throws -> String {
        if let tok = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !tok.isEmpty {
            return tok
        }
        let user = secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pass = secret?.password ?? ""
        guard !user.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Cần Token hoặc Tài khoản/Mật khẩu Alist")
        }
        let key = "\(origin.lowercased())|\(user)"
        if !forceRefresh, let hit = cache[key], Date().timeIntervalSince(hit.fetchedAt) < ttl {
            return hit.token
        }
        guard let jwt = await CloudDriveResolver.fetchAlistJWT(origin: origin, username: user, password: pass), !jwt.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Đăng nhập Alist thất bại")
        }
        cache[key] = CachedJWT(token: jwt, fetchedAt: Date())
        return jwt
    }

    func invalidate(origin: String, username: String?) {
        let key = "\(origin.lowercased())|\((username ?? "").trimmingCharacters(in: .whitespacesAndNewlines))"
        cache.removeValue(forKey: key)
    }
}

// MARK: - Streaming Upload Byte-Progress Delegate

final class StreamingUploadProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var onProgress: (@Sendable (Double) -> Void)?
    private var lastReported: Double = -1
    private let range: ClosedRange<Double>

    init(range: ClosedRange<Double> = 0.05...0.98, onProgress: (@Sendable (Double) -> Void)?) {
        self.range = range
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        let raw = min(max(Double(totalBytesSent) / Double(totalBytesExpectedToSend), 0), 1)
        let scaled = range.lowerBound + raw * (range.upperBound - range.lowerBound)
        lock.lock()
        let shouldSend = abs(scaled - lastReported) >= 0.02 || raw >= 0.99
        if shouldSend { lastReported = scaled }
        let cb = onProgress
        lock.unlock()
        if shouldSend { cb?(scaled) }
    }
}

// MARK: - Streaming Linked Storage Exporter Actor

actor LinkedStorageExporter {
    static let shared = LinkedStorageExporter()

    enum ExportError: LocalizedError {
        case invalidEndpoint(String)
        case insecureRemoteEndpoint
        case missingCredentials(String)
        case invalidBookmark
        case remoteRejected(Int, String)
        case localWriteFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidEndpoint(let msg): return "Địa chỉ kho không hợp lệ: \(msg)"
            case .insecureRemoteEndpoint: return "Kho lưu trữ công khai yêu cầu HTTPS để bảo vệ dữ liệu và mật khẩu."
            case .missingCredentials(let msg): return "Thiếu thông tin xác thực: \(msg)"
            case .invalidBookmark: return "Không thể truy cập thư mục đã chọn. Hãy chọn lại thư mục trong Cài đặt."
            case .remoteRejected(let code, let detail): return "Kho lưu trữ từ chối (HTTP \(code)): \(detail)"
            case .localWriteFailed(let msg): return "Không ghi được tệp ra kho cục bộ: \(msg)"
            }
        }
    }

    /// Streams a local file to the user's linked storage destination and returns the persisted destination path/URI.
    func upload(
        localFileURL: URL,
        relativePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> String {
        switch profile.kind {
        case .localDocuments:
            onProgress?(0.2)
            let dest = try writeToLocalDocuments(localFileURL: localFileURL, relativePath: relativePath, profile: profile)
            onProgress?(1.0)
            return dest

        case .localBookmark:
            onProgress?(0.2)
            let dest = try writeToLocalBookmark(localFileURL: localFileURL, relativePath: relativePath, profile: profile)
            onProgress?(1.0)
            return dest

        case .webdav, .nextcloud:
            return try await uploadWebDAV(
                localFileURL: localFileURL,
                relativePath: relativePath,
                profile: profile,
                secret: secret,
                onProgress: onProgress
            )

        case .alist, .megaAlist:
            return try await uploadAlist(
                localFileURL: localFileURL,
                relativePath: relativePath,
                profile: profile,
                secret: secret,
                onProgress: onProgress
            )

        case .s3:
            return try await uploadS3(
                localFileURL: localFileURL,
                relativePath: relativePath,
                profile: profile,
                secret: secret,
                onProgress: onProgress
            )

        case .sftp:
            let cfg = try Self.makeSFTPConfig(profile: profile, secret: secret)
            let remotePath = Self.remoteProtocolUploadPath(basePath: cfg.basePath, relativePath: relativePath)
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.upload(localURL: localFileURL, to: remotePath, onProgress: onProgress)
            return remotePath

        case .ftp:
            let cfg = try Self.makeFTPConfig(profile: profile, secret: secret)
            let remotePath = Self.remoteProtocolUploadPath(basePath: cfg.basePath, relativePath: relativePath)
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.upload(localURL: localFileURL, to: remotePath, onProgress: onProgress)
            return remotePath

        case .nfs:
            let cfg = try Self.makeNFSConfig(profile: profile, secret: secret)
            let cleanBase = LinkedStoragePathBuilder.normalizeBasePath(profile.remoteBasePath)
            let nfsBase = (cleanBase.isEmpty || cleanBase == cfg.exportPath) ? "/" : cleanBase
            let remotePath = Self.remoteProtocolUploadPath(basePath: nfsBase, relativePath: relativePath)
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.upload(localURL: localFileURL, to: remotePath, onProgress: onProgress)
            return remotePath

        case .googleDrive, .oneDrive, .dropbox, .pikpak, .yandexDisk, .pcloud:
            return try await CloudStorageRouter.shared.upload(
                localFileURL: localFileURL,
                relativePath: relativePath,
                profile: profile,
                secret: secret,
                onProgress: onProgress
            )
        }
    }

    /// Performs a real connectivity + write/delete probe (or native protocol probe for PikPak/SFTP/FTP/NFS) to verify permissions before saving.
    func testConnection(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> String {
        switch profile.kind {
        case .pikpak:
            let quota = try await PikPakEngine.shared.fetchQuota()
            let used = OfflineDownloadManager.formatBytes(quota.usageBytes)
            let limit = OfflineDownloadManager.formatBytes(quota.limitBytes)
            return "Kết nối PikPak thành công (\(used) / \(limit))"
        case .sftp:
            let cfg = try Self.makeSFTPConfig(profile: profile, secret: secret)
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.testConnection()
        case .ftp:
            let cfg = try Self.makeFTPConfig(profile: profile, secret: secret)
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.testConnection()
        case .nfs:
            let cfg = try Self.makeNFSConfig(profile: profile, secret: secret)
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.testConnection()
        default:
            break
        }
        let probeData = Data("Meine Linked Storage Probe · \(Date().timeIntervalSince1970)\n".utf8)
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-probe-\(UUID().uuidString).txt")
        try probeData.write(to: tmp, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let probeRel = ".meine_probe_\(Int(Date().timeIntervalSince1970)).txt"
        let writtenPath = try await upload(
            localFileURL: tmp,
            relativePath: probeRel,
            profile: profile,
            secret: secret
        )
        await cleanupProbe(relativePath: probeRel, writtenPath: writtenPath, profile: profile, secret: secret)
        return "Kết nối ghi & xoá thành công (\(writtenPath))"
    }

    // MARK: - SFTP / FTP / NFS Config Builders (Bypassing HTTP-Only Validation)

    nonisolated static func parseRemoteProtocolEndpoint(
        _ raw: String?,
        defaultScheme: String
    ) throws -> (url: URL, host: String) {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ExportError.invalidEndpoint("Thiếu địa chỉ máy chủ (\(defaultScheme.uppercased()))")
        }
        let candidate = trimmed.contains("://") ? trimmed : "\(defaultScheme)://\(trimmed)"
        guard let url = URL(string: candidate),
              let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty else {
            throw ExportError.invalidEndpoint("Địa chỉ \(defaultScheme.uppercased()) không hợp lệ: \(trimmed)")
        }
        return (url, host)
    }

    nonisolated static func makeSFTPConfig(
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?
    ) throws -> SFTPConnectionConfig {
        let (url, host) = try parseRemoteProtocolEndpoint(profile.endpointURL, defaultScheme: "sftp")
        let explicitPort = profile.port.flatMap { UInt16(exactly: $0) }
        let urlPort = url.port.flatMap { UInt16(exactly: $0) }
        let resolvedPort = explicitPort ?? urlPort ?? 22
        let rawUser = (secret?.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let user = !rawUser.isEmpty ? rawUser : (url.user ?? "root")
        let keyCandidate = [secret?.privateKeyPEM, secret?.token]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
        let basePath = !profile.remoteBasePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? profile.remoteBasePath
            : (url.path.isEmpty ? "/" : url.path)
        return SFTPConnectionConfig(
            host: host,
            port: resolvedPort,
            username: user,
            password: secret?.password ?? url.password,
            privateKeyPEMOrSeed: keyCandidate,
            basePath: basePath
        )
    }

    nonisolated static func makeFTPConfig(
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?
    ) throws -> FTPConnectionConfig {
        let (url, host) = try parseRemoteProtocolEndpoint(profile.endpointURL, defaultScheme: "ftp")
        let scheme = (url.scheme ?? "ftp").lowercased()
        let explicitMode = profile.tlsMode?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mode: FTPSecurityMode
        switch explicitMode {
        case "implicittls", "implicit", "tls_implicit":
            mode = .implicitTLS
        case "explicittls", "explicit", "tls", "ftps", "ftpes", "auth_tls":
            mode = .explicitTLS
        case "plain", "none", "ftp":
            mode = .plain
        default:
            if scheme == "ftps" {
                mode = (profile.port == 990 || url.port == 990) ? .implicitTLS : .explicitTLS
            } else if scheme == "ftpes" {
                mode = .explicitTLS
            } else {
                mode = .plain
            }
        }
        let explicitPort = profile.port.flatMap { UInt16(exactly: $0) }
        let urlPort = url.port.flatMap { UInt16(exactly: $0) }
        let resolvedPort = explicitPort ?? urlPort ?? mode.defaultPort
        let rawUser = (secret?.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let user = !rawUser.isEmpty ? rawUser : (url.user ?? "anonymous")
        let pass = secret?.password ?? url.password ?? "meine@ios"
        let basePath = !profile.remoteBasePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? profile.remoteBasePath
            : (url.path.isEmpty ? "/" : url.path)
        return FTPConnectionConfig(
            host: host,
            port: resolvedPort,
            username: user,
            password: pass,
            securityMode: mode,
            allowUntrustedCertificates: true,
            basePath: basePath
        )
    }

    nonisolated static func makeNFSConfig(
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?
    ) throws -> NFSConnectionConfig {
        let (url, host) = try parseRemoteProtocolEndpoint(profile.endpointURL, defaultScheme: "nfs")
        let explicitPort = profile.port.flatMap { UInt16(exactly: $0) }
        let urlPort = url.port.flatMap { UInt16(exactly: $0) }
        let resolvedPort = explicitPort ?? urlPort ?? 2049
        let cleanShare = (profile.shareName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let exportPath: String
        if !cleanShare.isEmpty {
            exportPath = cleanShare
        } else if !url.path.isEmpty && url.path != "/" {
            exportPath = url.path
        } else if !profile.remoteBasePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            exportPath = profile.remoteBasePath
        } else {
            exportPath = "/"
        }
        let uid = UInt32(secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        let gid = UInt32(secret?.password?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        return NFSConnectionConfig(
            host: host,
            port: resolvedPort,
            mountPort: nil,
            exportPath: exportPath,
            uid: uid,
            gid: gid
        )
    }

    nonisolated static func remoteProtocolUploadPath(basePath: String, relativePath: String) -> String {
        let cleanBase = LinkedStoragePathBuilder.normalizeBasePath(basePath)
        let cleanRel = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if cleanRel.isEmpty {
            return cleanBase.isEmpty ? "/" : cleanBase
        }
        if cleanBase.isEmpty || cleanBase == "/" {
            return "/\(cleanRel)"
        }
        let relWithSlash = "/\(cleanRel)"
        if relWithSlash == cleanBase || relWithSlash.hasPrefix(cleanBase + "/") {
            return relWithSlash
        }
        return "\(cleanBase)/\(cleanRel)"
    }

    // MARK: - Endpoint Validation

    func validatedRemoteURL(from raw: String?) throws -> URL {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else {
            throw ExportError.invalidEndpoint("URL trống hoặc sai định dạng")
        }
        guard scheme == "https" || scheme == "http" else {
            throw ExportError.invalidEndpoint("Chỉ hỗ trợ http/https")
        }
        if scheme == "http" && !Self.isPrivateLANOrLoopback(host: host) {
            throw ExportError.insecureRemoteEndpoint
        }
        return url
    }

    static func isPrivateLANOrLoopback(host: String) -> Bool {
        if host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local") || host.hasSuffix(".lan") {
            return true
        }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        if parts[0] == 127 { return true }
        return false
    }

    // MARK: - 1. Local Documents/MeineDownloads

    private func safeLocalTargetURL(baseDir: URL, relativePath: String) throws -> (url: URL, cleanRel: String) {
        let segments = relativePath
            .split(separator: "/")
            .map(String.init)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") && !$0.contains("\0") }
        guard !segments.isEmpty else {
            throw ExportError.localWriteFailed("Đường dẫn tệp không hợp lệ")
        }
        var target = baseDir
        for seg in segments {
            target.appendPathComponent(seg)
        }
        let baseStd = baseDir.standardizedFileURL.path
        let targetStd = target.standardizedFileURL.path
        guard targetStd.hasPrefix(baseStd + "/") else {
            throw ExportError.localWriteFailed("Đường dẫn vượt phạm vi thư mục kho")
        }
        return (target, segments.joined(separator: "/"))
    }

    private func writeToLocalDocuments(localFileURL: URL, relativePath: String, profile: LinkedStorageProfile) throws -> String {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw ExportError.localWriteFailed("Không tìm thấy thư mục Tài liệu")
        }
        let sub = LinkedStoragePathBuilder.normalizeBasePath(profile.relativeDocumentsSubpath ?? "MeineDownloads")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let baseDir = docs.appendingPathComponent(sub.isEmpty ? "MeineDownloads" : sub, isDirectory: true)
        let (target, cleanRel) = try safeLocalTargetURL(baseDir: baseDir, relativePath: relativePath)
        try coordinatedCopy(from: localFileURL, to: target)
        return "Documents/\(sub.isEmpty ? "MeineDownloads" : sub)/\(cleanRel)"
    }

    // MARK: - 2. Local Security-Scoped Bookmark (Files / iCloud Drive / External USB)

    private func writeToLocalBookmark(localFileURL: URL, relativePath: String, profile: LinkedStorageProfile) throws -> String {
        guard let b64 = profile.bookmarkBase64, let data = Data(base64Encoded: b64) else {
            throw ExportError.invalidBookmark
        }
        var stale = false
        guard let rootURL = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else {
            throw ExportError.invalidBookmark
        }
        let accessed = rootURL.startAccessingSecurityScopedResource()
        defer { if accessed { rootURL.stopAccessingSecurityScopedResource() } }
        let (target, cleanRel) = try safeLocalTargetURL(baseDir: rootURL, relativePath: relativePath)
        try coordinatedCopy(from: localFileURL, to: target)
        return "\(rootURL.lastPathComponent)/\(cleanRel)"
    }

    private func coordinatedCopy(from sourceURL: URL, to destURL: URL) throws {
        let parent = destURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        var coordError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: destURL, options: .forReplacing, error: &coordError) { coordDest in
            do {
                if FileManager.default.fileExists(atPath: coordDest.path) {
                    try FileManager.default.removeItem(at: coordDest)
                }
                try FileManager.default.copyItem(at: sourceURL, to: coordDest)
            } catch {
                writeError = error
            }
        }
        if let err = coordError ?? writeError {
            throw ExportError.localWriteFailed(err.localizedDescription)
        }
    }

    // MARK: - 3. WebDAV / Nextcloud (Auto-DAV + Recursive MKCOL + Streaming PUT)

    func buildWebDAVURL(endpoint: URL, basePath: String, relativePath: String) -> URL {
        var url = endpoint
        let baseSegments = LinkedStoragePathBuilder.normalizeBasePath(basePath)
            .split(separator: "/")
            .map(String.init)
        for seg in baseSegments {
            url.appendPathComponent(seg)
        }
        for seg in relativePath.split(separator: "/").map(String.init) where !seg.isEmpty && seg != "." && seg != ".." {
            url.appendPathComponent(seg)
        }
        return url
    }

    func applyWebDAVAuth(to request: inout URLRequest, secret: LinkedStorageSecret?) {
        if let token = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            return
        }
        let user = secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pass = secret?.password ?? ""
        if !user.isEmpty || !pass.isEmpty {
            let encoded = Data("\(user):\(pass)".utf8).base64EncodedString()
            request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
        }
    }

    func resolvedWebDAVEndpoint(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> URL {
        let rawEndpoint = try validatedRemoteURL(from: profile.endpointURL)
        if profile.kind == .nextcloud {
            return await NextcloudDAVDiscovery.resolveWebDAVRoot(endpoint: rawEndpoint, secret: secret)
        }
        return rawEndpoint
    }

    private func ensureWebDAVDirectories(endpoint: URL, basePath: String, relativePath: String, secret: LinkedStorageSecret?) async {
        let baseSegs = LinkedStoragePathBuilder.normalizeBasePath(basePath).split(separator: "/").map(String.init)
        let relSegs = relativePath.split(separator: "/").map(String.init)
        guard relSegs.count >= 1 else { return }
        let dirSegs = baseSegs + relSegs.dropLast()
        var cursor = endpoint
        for seg in dirSegs where !seg.isEmpty && seg != "." && seg != ".." {
            cursor.appendPathComponent(seg)
            var mkcol = URLRequest(url: cursor)
            mkcol.httpMethod = "MKCOL"
            mkcol.timeoutInterval = 15
            applyWebDAVAuth(to: &mkcol, secret: secret)
            _ = try? await MeineNetwork.ephemeralSession.data(for: mkcol)
        }
    }

    func uploadWebDAV(
        localFileURL: URL,
        relativePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        let endpoint = try await resolvedWebDAVEndpoint(profile: profile, secret: secret)
        onProgress?(0.08)
        await ensureWebDAVDirectories(endpoint: endpoint, basePath: profile.remoteBasePath, relativePath: relativePath, secret: secret)

        let targetURL = buildWebDAVURL(endpoint: endpoint, basePath: profile.remoteBasePath, relativePath: relativePath)
        var req = URLRequest(url: targetURL)
        req.httpMethod = "PUT"
        req.timeoutInterval = 600
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        applyWebDAVAuth(to: &req, secret: secret)

        let delegate = StreamingUploadProgressDelegate(range: 0.12...0.98, onProgress: onProgress)
        let (respData, resp) = try await MeineNetwork.ephemeralSession.upload(for: req, fromFile: localFileURL, delegate: delegate)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let snippet = String(data: respData.prefix(160), encoding: .utf8) ?? ""
            throw ExportError.remoteRejected(code, snippet)
        }
        onProgress?(1.0)
        let cleanBase = LinkedStoragePathBuilder.normalizeBasePath(profile.remoteBasePath)
        let cleanRel = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return (cleanBase.isEmpty ? "" : cleanBase) + "/" + cleanRel
    }

    // MARK: - 4. Alist / OpenList (Shared JWT Cache + mkdir + Streaming PUT)

    func alistOrigin(from endpoint: URL) -> String {
        var out = "\(endpoint.scheme ?? "https")://\(endpoint.host ?? "")"
        if let port = endpoint.port { out += ":\(port)" }
        return out
    }

    private func uploadAlist(
        localFileURL: URL,
        relativePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        let endpoint = try validatedRemoteURL(from: profile.endpointURL)
        let origin = alistOrigin(from: endpoint)
        var token = try await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret)
        onProgress?(0.10)

        let basePath = LinkedStoragePathBuilder.normalizeBasePath(profile.remoteBasePath)
        let fullRemotePath = (basePath.isEmpty ? "" : basePath) + "/" + relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let parts = fullRemotePath.split(separator: "/").map(String.init)
        if parts.count > 1, let mkdirURL = URL(string: "\(origin)/api/fs/mkdir") {
            var current = ""
            for dirPart in parts.dropLast() {
                current += "/\(dirPart)"
                var mkReq = URLRequest(url: mkdirURL)
                mkReq.httpMethod = "POST"
                mkReq.timeoutInterval = 15
                mkReq.setValue(token, forHTTPHeaderField: "Authorization")
                mkReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                mkReq.httpBody = try? JSONSerialization.data(withJSONObject: ["path": current])
                _ = try? await MeineNetwork.ephemeralSession.data(for: mkReq)
            }
        }

        guard let putURL = URL(string: "\(origin)/api/fs/put") else {
            throw ExportError.invalidEndpoint(origin)
        }
        let encodedFilePath = fullRemotePath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? fullRemotePath
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: localFileURL.path)[.size] as? Int64) ?? 0

        for attempt in 0..<2 {
            var req = URLRequest(url: putURL)
            req.httpMethod = "PUT"
            req.timeoutInterval = 600
            req.setValue(token, forHTTPHeaderField: "Authorization")
            req.setValue(encodedFilePath, forHTTPHeaderField: "File-Path")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            if fileSize > 0 {
                req.setValue("\(fileSize)", forHTTPHeaderField: "Content-Length")
            }

            let delegate = StreamingUploadProgressDelegate(range: 0.15...0.98, onProgress: onProgress)
            let (respData, resp) = try await MeineNetwork.ephemeralSession.upload(for: req, fromFile: localFileURL, delegate: delegate)
            let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let apiCode = JSONValue.decodeFast(from: respData)?["code"]?.int
            if attempt == 0 && (httpCode == 401 || apiCode == 401) {
                await AlistTokenStore.shared.invalidate(origin: origin, username: secret?.username)
                token = try await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret, forceRefresh: true)
                continue
            }
            guard (200..<300).contains(httpCode) else {
                let msg = String(data: respData.prefix(160), encoding: .utf8) ?? ""
                throw ExportError.remoteRejected(httpCode, msg)
            }
            if let apiCode, apiCode != 200 {
                let msg = JSONValue.decodeFast(from: respData)?["message"]?.string ?? "Alist error"
                throw ExportError.remoteRejected(apiCode, msg)
            }
            onProgress?(1.0)
            return fullRemotePath
        }
        throw ExportError.remoteRejected(401, "Alist JWT expired")
    }

    // MARK: - 5. S3 / Cloudflare R2 / MinIO (RFC 3986 SigV4 Streaming PUT + >50MB Multipart)

    private func uploadS3(
        localFileURL: URL,
        relativePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        let endpoint = try validatedRemoteURL(from: profile.endpointURL)
        let bucket = (profile.bucket ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bucket.isEmpty else {
            throw ExportError.invalidEndpoint("Thiếu tên Bucket S3/R2")
        }
        guard let accessKey = secret?.accessKeyID?.trimmingCharacters(in: .whitespacesAndNewlines), !accessKey.isEmpty,
              let secretKey = secret?.secretAccessKey?.trimmingCharacters(in: .whitespacesAndNewlines), !secretKey.isEmpty else {
            throw ExportError.missingCredentials("Cần Access Key ID và Secret Access Key")
        }
        let region = (profile.region ?? "auto").trimmingCharacters(in: .whitespacesAndNewlines)
        let built = AWSSigV4Signer.buildS3ObjectURL(
            endpoint: endpoint,
            bucket: bucket,
            basePath: profile.remoteBasePath,
            relativePath: relativePath,
            virtualHostedStyle: profile.s3VirtualHostedStyle
        )
        let objectURL = built.url
        let canonicalKey = built.canonicalKey
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: localFileURL.path)[.size] as? Int64) ?? 0
        let isHTTPS = endpoint.scheme?.lowercased() == "https"

        if fileSize > 50 * 1024 * 1024 {
            return try await uploadS3Multipart(
                localFileURL: localFileURL,
                fileSize: fileSize,
                objectURL: objectURL,
                canonicalKey: canonicalKey,
                region: region,
                accessKey: accessKey,
                secretKey: secretKey,
                useUnsignedPayload: isHTTPS,
                onProgress: onProgress
            )
        }

        onProgress?(0.08)
        let payloadHash = isHTTPS ? "UNSIGNED-PAYLOAD" : (try AWSSigV4Signer.sha256Hex(fileURL: localFileURL))
        let headers = AWSSigV4Signer.signedHeaders(
            method: "PUT",
            url: objectURL,
            region: region,
            accessKey: accessKey,
            secretKey: secretKey,
            payloadSHA256: payloadHash,
            extraHeaders: ["content-type": "application/octet-stream"]
        )
        var req = URLRequest(url: objectURL)
        req.httpMethod = "PUT"
        req.timeoutInterval = 600
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        let delegate = StreamingUploadProgressDelegate(range: 0.12...0.98, onProgress: onProgress)
        let (respData, resp) = try await MeineNetwork.ephemeralSession.upload(for: req, fromFile: localFileURL, delegate: delegate)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = String(data: respData.prefix(180), encoding: .utf8) ?? ""
            throw ExportError.remoteRejected(code, msg)
        }
        onProgress?(1.0)
        return canonicalKey
    }

    private func uploadS3Multipart(
        localFileURL: URL,
        fileSize: Int64,
        objectURL: URL,
        canonicalKey: String,
        region: String,
        accessKey: String,
        secretKey: String,
        useUnsignedPayload: Bool,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        guard var initComps = URLComponents(url: objectURL, resolvingAgainstBaseURL: false) else {
            throw ExportError.invalidEndpoint(objectURL.absoluteString)
        }
        initComps.queryItems = [URLQueryItem(name: "uploads", value: "")]
        guard let initURL = initComps.url else { throw ExportError.invalidEndpoint(objectURL.absoluteString) }

        let emptyHash = AWSSigV4Signer.sha256Hex(of: Data())
        var initReq = URLRequest(url: initURL)
        initReq.httpMethod = "POST"
        initReq.timeoutInterval = 30
        for (k, v) in AWSSigV4Signer.signedHeaders(
            method: "POST",
            url: initURL,
            region: region,
            accessKey: accessKey,
            secretKey: secretKey,
            payloadSHA256: emptyHash
        ) {
            initReq.setValue(v, forHTTPHeaderField: k)
        }

        let (initData, initResp) = try await MeineNetwork.ephemeralSession.data(for: initReq)
        let initCode = (initResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(initCode),
              let initXML = String(data: initData, encoding: .utf8),
              let uploadID = extractXMLTag("UploadId", from: initXML), !uploadID.isEmpty else {
            throw ExportError.remoteRejected(initCode, "Không khởi tạo được Multipart S3")
        }

        let partSize = 10 * 1024 * 1024
        let fh = try FileHandle(forReadingFrom: localFileURL)
        defer { try? fh.close() }

        var completedParts: [(partNumber: Int, etag: String)] = []
        var partNumber = 1
        var uploadedBytes: Int64 = 0

        do {
            while true {
                let chunk = try fh.read(upToCount: partSize) ?? Data()
                if chunk.isEmpty { break }

                guard var partComps = URLComponents(url: objectURL, resolvingAgainstBaseURL: false) else {
                    throw ExportError.invalidEndpoint(objectURL.absoluteString)
                }
                partComps.queryItems = [
                    URLQueryItem(name: "partNumber", value: "\(partNumber)"),
                    URLQueryItem(name: "uploadId", value: uploadID)
                ]
                guard let partURL = partComps.url else {
                    throw ExportError.invalidEndpoint(objectURL.absoluteString)
                }

                let chunkHash = useUnsignedPayload ? "UNSIGNED-PAYLOAD" : AWSSigV4Signer.sha256Hex(of: chunk)
                var partReq = URLRequest(url: partURL)
                partReq.httpMethod = "PUT"
                partReq.timeoutInterval = 180
                for (k, v) in AWSSigV4Signer.signedHeaders(
                    method: "PUT",
                    url: partURL,
                    region: region,
                    accessKey: accessKey,
                    secretKey: secretKey,
                    payloadSHA256: chunkHash
                ) {
                    partReq.setValue(v, forHTTPHeaderField: k)
                }

                let (partData, partResp) = try await MeineNetwork.ephemeralSession.upload(for: partReq, from: chunk)
                let http = partResp as? HTTPURLResponse
                let partCode = http?.statusCode ?? 0
                guard (200..<300).contains(partCode) else {
                    let msg = String(data: partData.prefix(160), encoding: .utf8) ?? ""
                    throw ExportError.remoteRejected(partCode, msg)
                }
                let etag = http?.value(forHTTPHeaderField: "ETag") ?? "\"\(AWSSigV4Signer.sha256Hex(of: chunk))\""
                completedParts.append((partNumber, etag))
                uploadedBytes += Int64(chunk.count)
                onProgress?(min(0.95, Double(uploadedBytes) / Double(max(1, fileSize))))
                partNumber += 1
            }

            var completeXML = "<CompleteMultipartUpload>"
            for p in completedParts {
                completeXML += "<Part><PartNumber>\(p.partNumber)</PartNumber><ETag>\(p.etag)</ETag></Part>"
            }
            completeXML += "</CompleteMultipartUpload>"
            let xmlData = Data(completeXML.utf8)

            guard var compComps = URLComponents(url: objectURL, resolvingAgainstBaseURL: false) else {
                throw ExportError.invalidEndpoint(objectURL.absoluteString)
            }
            compComps.queryItems = [URLQueryItem(name: "uploadId", value: uploadID)]
            guard let compURL = compComps.url else {
                throw ExportError.invalidEndpoint(objectURL.absoluteString)
            }

            var compReq = URLRequest(url: compURL)
            compReq.httpMethod = "POST"
            compReq.timeoutInterval = 60
            for (k, v) in AWSSigV4Signer.signedHeaders(
                method: "POST",
                url: compURL,
                region: region,
                accessKey: accessKey,
                secretKey: secretKey,
                payloadSHA256: AWSSigV4Signer.sha256Hex(of: xmlData),
                extraHeaders: ["content-type": "application/xml"]
            ) {
                compReq.setValue(v, forHTTPHeaderField: k)
            }

            let (compData, compResp) = try await MeineNetwork.ephemeralSession.upload(for: compReq, from: xmlData)
            let compCode = (compResp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(compCode) else {
                let msg = String(data: compData.prefix(160), encoding: .utf8) ?? ""
                throw ExportError.remoteRejected(compCode, msg)
            }
            onProgress?(1.0)
            return canonicalKey
        } catch {
            var abortComps = URLComponents(url: objectURL, resolvingAgainstBaseURL: false)
            abortComps?.queryItems = [URLQueryItem(name: "uploadId", value: uploadID)]
            if let abortURL = abortComps?.url {
                var abortReq = URLRequest(url: abortURL)
                abortReq.httpMethod = "DELETE"
                abortReq.timeoutInterval = 20
                for (k, v) in AWSSigV4Signer.signedHeaders(
                    method: "DELETE",
                    url: abortURL,
                    region: region,
                    accessKey: accessKey,
                    secretKey: secretKey,
                    payloadSHA256: emptyHash
                ) {
                    abortReq.setValue(v, forHTTPHeaderField: k)
                }
                _ = try? await MeineNetwork.ephemeralSession.data(for: abortReq)
            }
            throw error
        }
    }

    private func extractXMLTag(_ tag: String, from xml: String) -> String? {
        guard let start = xml.range(of: "<\(tag)>"),
              let end = xml.range(of: "</\(tag)>", range: start.upperBound..<xml.endIndex) else {
            return nil
        }
        return String(xml[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Probe Cleanup

    private func cleanupProbe(relativePath: String, writtenPath: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async {
        switch profile.kind {
        case .localDocuments:
            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let sub = LinkedStoragePathBuilder.normalizeBasePath(profile.relativeDocumentsSubpath ?? "MeineDownloads")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let url = docs.appendingPathComponent(sub.isEmpty ? "MeineDownloads" : sub, isDirectory: true)
                    .appendingPathComponent(relativePath)
                try? FileManager.default.removeItem(at: url)
            }
        case .localBookmark:
            if let b64 = profile.bookmarkBase64, let data = Data(base64Encoded: b64) {
                var stale = false
                if let root = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) {
                    let accessed = root.startAccessingSecurityScopedResource()
                    defer { if accessed { root.stopAccessingSecurityScopedResource() } }
                    try? FileManager.default.removeItem(at: root.appendingPathComponent(relativePath))
                }
            }
        case .webdav, .nextcloud:
            if let endpoint = try? await resolvedWebDAVEndpoint(profile: profile, secret: secret) {
                let target = buildWebDAVURL(endpoint: endpoint, basePath: profile.remoteBasePath, relativePath: relativePath)
                var del = URLRequest(url: target)
                del.httpMethod = "DELETE"
                del.timeoutInterval = 15
                applyWebDAVAuth(to: &del, secret: secret)
                _ = try? await MeineNetwork.ephemeralSession.data(for: del)
            }
        case .alist, .megaAlist:
            if let endpoint = try? validatedRemoteURL(from: profile.endpointURL) {
                let origin = alistOrigin(from: endpoint)
                if let token = try? await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret),
                   let rmURL = URL(string: "\(origin)/api/fs/remove") {
                    let dir = LinkedStoragePathBuilder.normalizeBasePath(profile.remoteBasePath)
                    var req = URLRequest(url: rmURL)
                    req.httpMethod = "POST"
                    req.timeoutInterval = 15
                    req.setValue(token, forHTTPHeaderField: "Authorization")
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.httpBody = try? JSONSerialization.data(withJSONObject: [
                        "dir": dir.isEmpty ? "/" : dir,
                        "names": [relativePath]
                    ])
                    _ = try? await MeineNetwork.ephemeralSession.data(for: req)
                }
            }
        case .s3:
            if let endpoint = try? validatedRemoteURL(from: profile.endpointURL),
               let bucket = profile.bucket, !bucket.isEmpty,
               let ak = secret?.accessKeyID, !ak.isEmpty,
               let sk = secret?.secretAccessKey, !sk.isEmpty {
                let built = AWSSigV4Signer.buildS3ObjectURL(
                    endpoint: endpoint,
                    bucket: bucket,
                    basePath: profile.remoteBasePath,
                    relativePath: relativePath,
                    virtualHostedStyle: profile.s3VirtualHostedStyle
                )
                var del = URLRequest(url: built.url)
                del.httpMethod = "DELETE"
                del.timeoutInterval = 15
                let emptyHash = AWSSigV4Signer.sha256Hex(of: Data())
                for (k, v) in AWSSigV4Signer.signedHeaders(
                    method: "DELETE",
                    url: built.url,
                    region: profile.region ?? "auto",
                    accessKey: ak,
                    secretKey: sk,
                    payloadSHA256: emptyHash
                ) {
                    del.setValue(v, forHTTPHeaderField: k)
                }
                _ = try? await MeineNetwork.ephemeralSession.data(for: del)
            }
        case .sftp:
            if let cfg = try? Self.makeSFTPConfig(profile: profile, secret: secret) {
                let client = SFTPClient(config: cfg)
                defer { Task { await client.disconnect() } }
                try? await client.delete(path: writtenPath, isDirectory: false)
            }
        case .ftp:
            if let cfg = try? Self.makeFTPConfig(profile: profile, secret: secret) {
                let client = FTPClient(config: cfg)
                defer { Task { await client.disconnect() } }
                try? await client.delete(path: writtenPath, isDirectory: false)
            }
        case .nfs:
            if let cfg = try? Self.makeNFSConfig(profile: profile, secret: secret) {
                let client = NFSClient(config: cfg)
                defer { Task { await client.disconnect() } }
                try? await client.delete(path: writtenPath, isDirectory: false)
            }
        case .googleDrive, .oneDrive, .dropbox, .pikpak, .yandexDisk, .pcloud:
            try? await CloudStorageRouter.shared.deleteRemotePath(writtenPath, profile: profile, secret: secret)
        }
    }
}
