import CryptoKit
import Foundation

/// Zero-dependency, strict binary-safe BitTorrent `.torrent` Bencode parser (BEP-3 / BEP-9 / BEP-52 aware).
/// Computes the exact v1 `btih` SHA-1 hash from the verbatim raw byte slice `data[infoRange]` (never re-encoding!)
/// and keeps binary strings (`pieces`, `pieces root`, `ed25519`) as raw `Data` rather than lossy UTF-8 `String`.
struct ParsedTorrentMetadata: Sendable, Equatable {
    let infoHashV1Hex: String
    let displayName: String
    let trackers: [String]
    let totalSizeBytes: Int64
    let fileCount: Int
    let magnetURI: String
}

enum TorrentBencodeError: LocalizedError, Sendable, Equatable {
    case fileTooLarge
    case truncated
    case invalidSyntax(String)
    case nestingTooDeep
    case missingInfoDictionary
    case unsupportedV2OnlyTorrent

    var errorDescription: String? {
        switch self {
        case .fileTooLarge:
            return "Tệp .torrent vượt quá giới hạn 20 MB."
        case .truncated:
            return "Tệp .torrent bị hỏng hoặc tải chưa đầy đủ."
        case .invalidSyntax(let detail):
            return "Định dạng .torrent không hợp lệ (\(detail))."
        case .nestingTooDeep:
            return "Cấu trúc tệp .torrent lồng nhau quá sâu."
        case .missingInfoDictionary:
            return "Tệp .torrent thiếu trường `info`."
        case .unsupportedV2OnlyTorrent:
            return "Tệp .torrent chuẩn BitTorrent v2-only hiện chưa được PikPak hỗ trợ. Hãy dùng tệp v1 hoặc hybrid."
        }
    }
}

enum TorrentBencodeParser {
    static let maxTorrentBytes = 20 * 1024 * 1024
    static let maxNestingDepth = 32

    private enum BValue {
        case integer(Int64)
        case bytes(Data)
        case list([BValue])
        case dict([(key: Data, value: BValue, valueRange: Range<Int>)])

        func stringValue() -> String? {
            if case .bytes(let d) = self {
                return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1)
            }
            return nil
        }

        func intValue() -> Int64? {
            if case .integer(let v) = self { return v }
            return nil
        }

        func listValue() -> [BValue]? {
            if case .list(let l) = self { return l }
            return nil
        }

        func dictValue() -> [(key: Data, value: BValue, valueRange: Range<Int>)]? {
            if case .dict(let pairs) = self { return pairs }
            return nil
        }

        func dictEntry(for key: String) -> (value: BValue, range: Range<Int>)? {
            guard case .dict(let pairs) = self else { return nil }
            let target = Data(key.utf8)
            for p in pairs where p.key == target {
                return (p.value, p.valueRange)
            }
            return nil
        }
    }

    static func parse(data: Data) throws -> ParsedTorrentMetadata {
        guard !data.isEmpty else { throw TorrentBencodeError.truncated }
        guard data.count <= maxTorrentBytes else { throw TorrentBencodeError.fileTooLarge }

        let bytes = [UInt8](data)
        var cursor = 0
        let root = try parseValue(bytes: bytes, cursor: &cursor, depth: 0)
        guard case .dict = root else {
            throw TorrentBencodeError.invalidSyntax("root is not a dictionary")
        }
        guard let infoEntry = root.dictEntry(for: "info"),
              case .dict = infoEntry.value else {
            throw TorrentBencodeError.missingInfoDictionary
        }

        // Detect BitTorrent v2-only torrents (`meta version == 2` and no v1 `pieces`)
        let metaVersion = infoEntry.value.dictEntry(for: "meta version")?.value.intValue()
        let hasV1Pieces = infoEntry.value.dictEntry(for: "pieces") != nil
        if metaVersion == 2 && !hasV1Pieces {
            throw TorrentBencodeError.unsupportedV2OnlyTorrent
        }

        // Compute exact BEP-3 v1 infohash over the verbatim raw bytes of the `info` dictionary!
        let infoSlice = data[infoEntry.range]
        let digest = Insecure.SHA1.hash(data: infoSlice)
        let infoHashHex = digest.map { String(format: "%02x", $0) }.joined()

        let displayName = (infoEntry.value.dictEntry(for: "name.utf-8")?.value.stringValue()
            ?? infoEntry.value.dictEntry(for: "name")?.value.stringValue()
            ?? "Torrent \(infoHashHex.prefix(8))")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Extract trackers (`announce` + `announce-list`, deduplicated, capped at 12 for compact magnet URI)
        var trackers: [String] = []
        var seenTrackers = Set<String>()
        func addTracker(_ raw: String?) {
            guard let t = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !t.isEmpty,
                  (t.hasPrefix("http://") || t.hasPrefix("https://") || t.hasPrefix("udp://") || t.hasPrefix("wss://")),
                  seenTrackers.insert(t).inserted else { return }
            trackers.append(t)
        }
        addTracker(root.dictEntry(for: "announce")?.value.stringValue())
        if let tiers = root.dictEntry(for: "announce-list")?.value.listValue() {
            for tier in tiers {
                if let urls = tier.listValue() {
                    for u in urls { addTracker(u.stringValue()) }
                } else {
                    addTracker(tier.stringValue())
                }
            }
        }

        // Compute total file size & file count (supports single-file and multi-file v1 torrents)
        var totalSize: Int64 = 0
        var fileCount = 0
        if let filesList = infoEntry.value.dictEntry(for: "files")?.value.listValue() {
            for entry in filesList {
                if let len = entry.dictEntry(for: "length")?.value.intValue(), len >= 0 {
                    totalSize += len
                    fileCount += 1
                }
            }
        } else if let singleLen = infoEntry.value.dictEntry(for: "length")?.value.intValue(), singleLen >= 0 {
            totalSize = singleLen
            fileCount = 1
        }

        let magnet = buildMagnetURI(
            infoHashHex: infoHashHex,
            displayName: displayName,
            trackers: Array(trackers.prefix(12))
        )
        return ParsedTorrentMetadata(
            infoHashV1Hex: infoHashHex,
            displayName: displayName,
            trackers: trackers,
            totalSizeBytes: totalSize,
            fileCount: max(1, fileCount),
            magnetURI: magnet
        )
    }

    static func buildMagnetURI(infoHashHex: String, displayName: String?, trackers: [String]) -> String {
        var uri = "magnet:?xt=urn:btih:\(infoHashHex.lowercased())"
        if let dn = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !dn.isEmpty,
           let encodedDN = dn.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowedForMagnet) {
            uri += "&dn=\(encodedDN)"
        }
        for tr in trackers {
            if let encodedTR = tr.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowedForMagnet) {
                uri += "&tr=\(encodedTR)"
            }
        }
        return uri
    }

    static func isValidMagnetURI(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("magnet:?") else { return false }
        return extractInfoHashHex(fromMagnet: trimmed) != nil
    }

    /// Extracts canonical 40-char hex `btih` infohash from a `magnet:?` URI (supports both 40-char hex and 32-char Base32!).
    static func extractInfoHashHex(fromMagnet raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              let items = comps.queryItems else { return nil }
        for item in items where item.name.lowercased() == "xt" {
            guard let val = item.value else { continue }
            let low = val.lowercased()
            if low.hasPrefix("urn:btih:") {
                let hash = String(low.dropFirst("urn:btih:".count))
                if hash.count == 40 && hash.allSatisfy({ $0.isHexDigit }) {
                    return hash
                }
                if hash.count == 32, let decoded = decodeBase32(hash.uppercased()), decoded.count == 20 {
                    return decoded.map { String(format: "%02x", $0) }.joined()
                }
            }
        }
        return nil
    }

    private static func decodeBase32(_ input: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var lookup = [Character: UInt8]()
        for (idx, ch) in alphabet.enumerated() { lookup[ch] = UInt8(idx) }
        var buffer: UInt32 = 0
        var bitsLeft = 0
        var out = Data()
        out.reserveCapacity(20)
        for ch in input {
            guard let v = lookup[ch] else { return nil }
            buffer = (buffer << 5) | UInt32(v)
            bitsLeft += 5
            if bitsLeft >= 8 {
                bitsLeft -= 8
                out.append(UInt8((buffer >> bitsLeft) & 0xFF))
            }
        }
        return out
    }

    private static func parseValue(bytes: [UInt8], cursor: inout Int, depth: Int) throws -> BValue {
        guard depth <= maxNestingDepth else { throw TorrentBencodeError.nestingTooDeep }
        guard cursor < bytes.count else { throw TorrentBencodeError.truncated }
        let b = bytes[cursor]

        switch b {
        case UInt8(ascii: "i"):
            cursor += 1
            let start = cursor
            while cursor < bytes.count && bytes[cursor] != UInt8(ascii: "e") {
                cursor += 1
            }
            guard cursor < bytes.count else { throw TorrentBencodeError.truncated }
            let slice = bytes[start..<cursor]
            cursor += 1 // consume 'e'
            guard let text = String(bytes: slice, encoding: .ascii),
                  let val = Int64(text) else {
                throw TorrentBencodeError.invalidSyntax("malformed integer")
            }
            return .integer(val)

        case UInt8(ascii: "l"):
            cursor += 1
            var list: [BValue] = []
            while cursor < bytes.count && bytes[cursor] != UInt8(ascii: "e") {
                let item = try parseValue(bytes: bytes, cursor: &cursor, depth: depth + 1)
                list.append(item)
            }
            guard cursor < bytes.count else { throw TorrentBencodeError.truncated }
            cursor += 1 // consume 'e'
            return .list(list)

        case UInt8(ascii: "d"):
            cursor += 1
            var pairs: [(key: Data, value: BValue, valueRange: Range<Int>)] = []
            while cursor < bytes.count && bytes[cursor] != UInt8(ascii: "e") {
                let keyVal = try parseByteString(bytes: bytes, cursor: &cursor)
                let valStart = cursor
                let val = try parseValue(bytes: bytes, cursor: &cursor, depth: depth + 1)
                let valEnd = cursor
                pairs.append((key: keyVal, value: val, valueRange: valStart..<valEnd))
            }
            guard cursor < bytes.count else { throw TorrentBencodeError.truncated }
            cursor += 1 // consume 'e'
            return .dict(pairs)

        case UInt8(ascii: "0")...UInt8(ascii: "9"):
            let data = try parseByteString(bytes: bytes, cursor: &cursor)
            return .bytes(data)

        default:
            throw TorrentBencodeError.invalidSyntax("unexpected byte 0x\(String(b, radix: 16))")
        }
    }

    private static func parseByteString(bytes: [UInt8], cursor: inout Int) throws -> Data {
        let lenStart = cursor
        while cursor < bytes.count && bytes[cursor] != UInt8(ascii: ":") {
            let c = bytes[cursor]
            guard c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9") else {
                throw TorrentBencodeError.invalidSyntax("invalid string length")
            }
            cursor += 1
        }
        guard cursor < bytes.count else { throw TorrentBencodeError.truncated }
        let lenSlice = bytes[lenStart..<cursor]
        cursor += 1 // consume ':'
        guard let lenStr = String(bytes: lenSlice, encoding: .ascii),
              let length = Int(lenStr),
              length >= 0,
              cursor + length <= bytes.count else {
            throw TorrentBencodeError.truncated
        }
        let result = Data(bytes[cursor..<(cursor + length)])
        cursor += length
        return result
    }
}

private extension CharacterSet {
    static let urlQueryValueAllowedForMagnet: CharacterSet = {
        var cs = CharacterSet.alphanumerics
        cs.insert(charactersIn: "-._~")
        return cs
    }()
}
