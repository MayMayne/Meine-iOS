import Compression
import Foundation

// MARK: - Extended Formats Errors

enum ExtendedFormatError: Error, Equatable, LocalizedError, Sendable {
    case unreadableArchive(String)
    case invalidHeader(String)
    case encryptedArchive(String)
    case drmProtected(String)
    case unsupportedCompression(String)
    case unsupportedFormat(String)
    case zipSlipDetected(String)
    case corruptedData(String)
    case emptyArchive
    case splitVolumeIncomplete(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableArchive(let detail):
            return "Không thể đọc tệp lưu trữ: \(detail)"
        case .invalidHeader(let detail):
            return "Cấu trúc tệp không hợp lệ: \(detail)"
        case .encryptedArchive(let detail):
            return detail
        case .drmProtected(let detail):
            return detail
        case .unsupportedCompression(let detail):
            return detail
        case .unsupportedFormat(let detail):
            return "Định dạng chưa được hỗ trợ: \(detail)"
        case .zipSlipDetected(let path):
            return "Phát hiện đường dẫn không an toàn trong kho nén: \(path)"
        case .corruptedData(let detail):
            return "Dữ liệu tệp bị hỏng hoặc không đầy đủ: \(detail)"
        case .emptyArchive:
            return "Kho nén trống hoặc không chứa nội dung hợp lệ."
        case .splitVolumeIncomplete(let detail):
            return "Thiếu phần chia nhỏ của kho nén: \(detail)"
        case .writeFailed(let detail):
            return "Không thể ghi tệp vào bộ nhớ ứng dụng: \(detail)"
        }
    }
}

// MARK: - 1. Pure-Swift Offline MOBI / AZW3 (KF8) Parser

struct MOBIBookMetadata: Hashable, Sendable {
    var title: String
    var author: String?
    var publisher: String?
    var description: String?
    var language: String?
    var isKF8: Bool
    var isComboKF8: Bool
    var compressionType: UInt16
    var textEncoding: UInt32
}

struct MOBIBookResult: Sendable {
    var metadata: MOBIBookMetadata
    var chapters: [TextChapter]
}

/// Pure-Swift, 100% offline parser for PalmDOC, Mobipocket (`.mobi`), and Kindle Format 8 (`.azw3`/KF8, including dual MOBI+KF8 combo files).
enum MOBIAndKF8Parser {
    private static let maxRecordOutputBytes = 256 * 1024
    private static let maxTotalTextBytes = 64 * 1024 * 1024

    static func isMOBIOrAZW3(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "mobi" || ext == "azw3" || ext == "azw" || ext == "prc" || ext == "kf8"
    }

    static func extractChapters(from url: URL) throws -> [TextChapter] {
        try parse(at: url).chapters
    }

    static func extractChapters(from data: Data) throws -> [TextChapter] {
        try parse(data: data).chapters
    }

    static func parse(at url: URL) throws -> MOBIBookResult {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ExtendedFormatError.unreadableArchive(url.lastPathComponent)
        }
        let fallback = url.deletingPathExtension().lastPathComponent
        return try parse(data: data, fallbackTitle: fallback)
    }

    static func parse(data: Data, fallbackTitle: String? = nil) throws -> MOBIBookResult {
        let pdb = try parsePalmDB(data)
        guard !pdb.records.isEmpty else {
            throw ExtendedFormatError.invalidHeader("Không tìm thấy bản ghi PalmDB trong tệp MOBI/AZW3.")
        }

        let primaryHeader = try parseSectionHeader(recordIndex: 0, records: pdb.records, dbName: pdb.databaseName)
        var effectiveHeader = primaryHeader
        var isComboKF8 = false

        // Detect dual MOBI6 + KF8 combo files via EXTH tag 121 (KF8 boundary record)
        if let boundary = primaryHeader.kf8BoundaryRecord,
           boundary != 0xFFFF_FFFF,
           Int(boundary) < pdb.records.count {
            let candidateIdx: Int?
            let boundaryData = pdb.records[Int(boundary)]
            if boundaryData.count >= 8,
               String(data: boundaryData.prefix(8), encoding: .ascii) == "BOUNDARY" {
                let next = Int(boundary) + 1
                candidateIdx = next < pdb.records.count ? next : nil
            } else if boundaryData.count >= 20,
                      String(data: slice(boundaryData, offset: 16, length: 4), encoding: .ascii) == "MOBI" {
                candidateIdx = Int(boundary)
            } else {
                candidateIdx = nil
            }

            if let kf8Idx = candidateIdx,
               let kf8Header = try? parseSectionHeader(recordIndex: kf8Idx, records: pdb.records, dbName: pdb.databaseName),
               kf8Header.encryptionType == 0 {
                effectiveHeader = kf8Header
                isComboKF8 = true
            }
        }

        if effectiveHeader.encryptionType != 0 {
            throw ExtendedFormatError.drmProtected(
                "Tệp MOBI/AZW3 này có khóa bảo vệ DRM (loại \(effectiveHeader.encryptionType)). Hiện chỉ hỗ trợ sách không DRM."
            )
        }

        // Decompress chosen section (KF8 when combo succeeded, else primary MOBI6/PalmDOC).
        // If KF8 combo yields empty text, gracefully fall back to MOBI6 section.
        var decodedHTML = try decodeSectionText(header: effectiveHeader, records: pdb.records)
        if decodedHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           isComboKF8,
           primaryHeader.encryptionType == 0 {
            if let mobi6Text = try? decodeSectionText(header: primaryHeader, records: pdb.records),
               !mobi6Text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                decodedHTML = mobi6Text
                effectiveHeader = primaryHeader
            }
        }

        let resolvedTitle = [
            effectiveHeader.exthTitle,
            primaryHeader.exthTitle,
            effectiveHeader.fullName,
            primaryHeader.fullName,
            fallbackTitle,
            pdb.databaseName
        ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? "Sách MOBI"

        let resolvedAuthor = effectiveHeader.exthAuthors.isEmpty
            ? (primaryHeader.exthAuthors.isEmpty ? nil : primaryHeader.exthAuthors.joined(separator: ", "))
            : effectiveHeader.exthAuthors.joined(separator: ", ")

        let metadata = MOBIBookMetadata(
            title: resolvedTitle,
            author: resolvedAuthor,
            publisher: effectiveHeader.exthPublisher ?? primaryHeader.exthPublisher,
            description: effectiveHeader.exthDescription ?? primaryHeader.exthDescription,
            language: effectiveHeader.exthLanguage ?? primaryHeader.exthLanguage,
            isKF8: effectiveHeader.mobiVersion >= 8 || isComboKF8,
            isComboKF8: isComboKF8,
            compressionType: effectiveHeader.compression,
            textEncoding: effectiveHeader.textEncoding
        )

        let chapters = splitMarkupIntoChapters(decodedHTML, defaultTitle: resolvedTitle)
        return MOBIBookResult(metadata: metadata, chapters: chapters)
    }

    // MARK: PalmDB + MOBI + EXTH Binary Parsing

    private struct PalmDB {
        let databaseName: String
        let records: [Data]
    }

    private struct SectionHeader {
        let headerRecordIndex: Int
        let compression: UInt16
        let textLength: UInt32
        let textRecordCount: UInt16
        let textRecordSize: UInt16
        let encryptionType: UInt16
        let mobiVersion: UInt32
        let textEncoding: UInt32
        let fullName: String?
        let huffRecordOffset: UInt32
        let huffRecordCount: UInt32
        let extraRecordDataFlags: UInt32
        let exthTitle: String?
        let exthAuthors: [String]
        let exthPublisher: String?
        let exthDescription: String?
        let exthLanguage: String?
        let kf8BoundaryRecord: UInt32?
    }

    private static func parsePalmDB(_ data: Data) throws -> PalmDB {
        guard data.count >= 78 else {
            throw ExtendedFormatError.invalidHeader("Tệp nhỏ hơn phần đầu PalmDB 78 byte.")
        }
        let nameRaw = slice(data, offset: 0, length: 32)
        let dbName = decodeNullTerminated(nameRaw)
        let recordCount = Int(BinaryIO.readBEUInt16(data, at: 76))
        guard recordCount > 0 else {
            throw ExtendedFormatError.invalidHeader("PalmDB không có bản ghi dữ liệu nào.")
        }
        let tableEnd = 78 + recordCount * 8
        guard tableEnd <= data.count else {
            throw ExtendedFormatError.invalidHeader("Bảng chỉ mục bản ghi PalmDB bị cắt cụt.")
        }

        var offsets: [Int] = []
        offsets.reserveCapacity(recordCount)
        for i in 0..<recordCount {
            let off = Int(BinaryIO.readBEUInt32(data, at: 78 + i * 8))
            offsets.append(off)
        }

        var records: [Data] = []
        records.reserveCapacity(recordCount)
        for i in 0..<recordCount {
            let start = offsets[i]
            let end = (i + 1 < recordCount) ? offsets[i + 1] : data.count
            guard start >= 0, start <= data.count else {
                records.append(Data())
                continue
            }
            let clampedEnd = max(start, min(end, data.count))
            records.append(slice(data, offset: start, length: clampedEnd - start))
        }
        return PalmDB(databaseName: dbName, records: records)
    }

    private static func parseSectionHeader(
        recordIndex: Int,
        records: [Data],
        dbName: String
    ) throws -> SectionHeader {
        guard records.indices.contains(recordIndex) else {
            throw ExtendedFormatError.invalidHeader("Không tìm thấy bản ghi tiêu đề MOBI tại chỉ số \(recordIndex).")
        }
        let rec = records[recordIndex]
        guard rec.count >= 16 else {
            throw ExtendedFormatError.invalidHeader("Phần đầu PalmDOC bị cắt cụt.")
        }

        let compression = BinaryIO.readBEUInt16(rec, at: 0)
        let textLength = BinaryIO.readBEUInt32(rec, at: 4)
        let textRecordCount = BinaryIO.readBEUInt16(rec, at: 8)
        let textRecordSize = BinaryIO.readBEUInt16(rec, at: 10)
        let encryptionType = BinaryIO.readBEUInt16(rec, at: 12)

        var mobiVersion: UInt32 = 0
        var textEncoding: UInt32 = 1252
        var fullName: String?
        var huffRecordOffset: UInt32 = 0
        var huffRecordCount: UInt32 = 0
        var extraRecordDataFlags: UInt32 = 0
        var exthTitle: String?
        var exthAuthors: [String] = []
        var exthPublisher: String?
        var exthDescription: String?
        var exthLanguage: String?
        var kf8BoundaryRecord: UInt32?

        if rec.count >= 24,
           String(data: slice(rec, offset: 16, length: 4), encoding: .ascii) == "MOBI" {
            let mobiHeaderLen = Int(BinaryIO.readBEUInt32(rec, at: 20))
            if rec.count >= 32 {
                textEncoding = BinaryIO.readBEUInt32(rec, at: 28)
            }
            if rec.count >= 40 {
                mobiVersion = BinaryIO.readBEUInt32(rec, at: 36)
            }
            if rec.count >= 92 {
                let nameOff = Int(BinaryIO.readBEUInt32(rec, at: 84))
                let nameLen = Int(BinaryIO.readBEUInt32(rec, at: 88))
                if nameOff >= 0, nameLen > 0, nameOff + nameLen <= rec.count {
                    fullName = decodeTextBytes(slice(rec, offset: nameOff, length: nameLen), encodingCode: textEncoding)
                }
            }
            if rec.count >= 120 {
                huffRecordOffset = BinaryIO.readBEUInt32(rec, at: 112)
                huffRecordCount = BinaryIO.readBEUInt32(rec, at: 116)
            }
            if mobiHeaderLen >= 228, rec.count >= 244 {
                extraRecordDataFlags = BinaryIO.readBEUInt32(rec, at: 240)
            }

            let exthFlags: UInt32 = rec.count >= 132 ? BinaryIO.readBEUInt32(rec, at: 128) : 0
            let exthOffset = 16 + mobiHeaderLen
            if (exthFlags & 0x40) != 0,
               exthOffset >= 24,
               exthOffset + 12 <= rec.count,
               String(data: slice(rec, offset: exthOffset, length: 4), encoding: .ascii) == "EXTH" {
                let exthCount = Int(BinaryIO.readBEUInt32(rec, at: exthOffset + 8))
                var cursor = exthOffset + 12
                let maxRecords = min(exthCount, 1024)
                for _ in 0..<maxRecords {
                    guard cursor + 8 <= rec.count else { break }
                    let tag = BinaryIO.readBEUInt32(rec, at: cursor)
                    let length = Int(BinaryIO.readBEUInt32(rec, at: cursor + 4))
                    guard length >= 8, cursor + length <= rec.count else { break }
                    let valData = slice(rec, offset: cursor + 8, length: length - 8)
                    cursor += length

                    switch tag {
                    case 100:
                        if let author = decodeTextBytes(valData, encodingCode: textEncoding)?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !author.isEmpty {
                            exthAuthors.append(author)
                        }
                    case 101:
                        exthPublisher = decodeTextBytes(valData, encodingCode: textEncoding)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    case 103:
                        exthDescription = decodeTextBytes(valData, encodingCode: textEncoding)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    case 121:
                        if valData.count >= 4 {
                            kf8BoundaryRecord = BinaryIO.readBEUInt32(valData, at: 0)
                        }
                    case 503:
                        if let title = decodeTextBytes(valData, encodingCode: textEncoding)?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !title.isEmpty {
                            exthTitle = title
                        }
                    case 524:
                        exthLanguage = decodeTextBytes(valData, encodingCode: textEncoding)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    default:
                        break
                    }
                }
            }
        } else if fullName == nil, !dbName.isEmpty {
            fullName = dbName
        }

        return SectionHeader(
            headerRecordIndex: recordIndex,
            compression: compression,
            textLength: textLength,
            textRecordCount: textRecordCount,
            textRecordSize: textRecordSize == 0 ? 4096 : textRecordSize,
            encryptionType: encryptionType,
            mobiVersion: mobiVersion,
            textEncoding: textEncoding,
            fullName: fullName,
            huffRecordOffset: huffRecordOffset,
            huffRecordCount: huffRecordCount,
            extraRecordDataFlags: extraRecordDataFlags,
            exthTitle: exthTitle,
            exthAuthors: exthAuthors,
            exthPublisher: exthPublisher,
            exthDescription: exthDescription,
            exthLanguage: exthLanguage,
            kf8BoundaryRecord: kf8BoundaryRecord
        )
    }

    // MARK: Text Record Decompression (None / PalmDOC LZ77 / HUFF-CDIC)

    private static func decodeSectionText(header: SectionHeader, records: [Data]) throws -> String {
        let firstTextIdx = header.headerRecordIndex + 1
        let availableRecords = max(0, records.count - firstTextIdx)
        let count = min(Int(header.textRecordCount), availableRecords)
        guard count > 0 else { return "" }

        var huffDecoder: HuffCDICDecoder?
        if header.compression == 17480 {
            huffDecoder = try buildHuffDecoder(header: header, records: records)
        } else if header.compression != 1 && header.compression != 2 {
            throw ExtendedFormatError.unsupportedCompression(
                "Thuật toán nén MOBI (mã \(header.compression)) chưa được hỗ trợ."
            )
        }

        let estimated = min(Int(header.textLength), maxTotalTextBytes)
        var combined = Data()
        combined.reserveCapacity(max(estimated, 4096))

        for i in 0..<count {
            let recIdx = firstTextIdx + i
            guard records.indices.contains(recIdx) else { break }
            let trimmed = stripTrailingData(records[recIdx], flags: header.extraRecordDataFlags)
            let chunk: Data
            switch header.compression {
            case 1:
                chunk = trimmed
            case 2:
                chunk = decompressPalmDOC(trimmed)
            case 17480:
                if let decoder = huffDecoder {
                    chunk = decoder.decompress(trimmed)
                } else {
                    chunk = Data()
                }
            default:
                chunk = Data()
            }
            if combined.count + chunk.count > maxTotalTextBytes {
                let remaining = max(0, maxTotalTextBytes - combined.count)
                if remaining > 0 {
                    combined.append(chunk.prefix(remaining))
                }
                break
            }
            combined.append(chunk)
        }

        return decodeTextBytes(combined, encodingCode: header.textEncoding) ?? ""
    }

    private static func stripTrailingData(_ record: Data, flags: UInt32) -> Data {
        guard flags != 0, !record.isEmpty else { return record }
        let bytes = [UInt8](record)
        var end = bytes.count

        // Bits 1..15: strip variable-length trailing entries from right to left
        var extraFlags = flags >> 1
        while extraFlags != 0 && end > 0 {
            if (extraFlags & 1) != 0 {
                let trailingSize = readBackwardVWI(bytes, end: end)
                guard trailingSize > 0, trailingSize <= end else { break }
                end -= trailingSize
            }
            extraFlags >>= 1
        }

        // Bit 0: multibyte overlap indicator (final byte encodes (b & 3) + 1 trailing bytes)
        if (flags & 1) != 0 && end > 0 {
            let overlapSize = Int(bytes[end - 1] & 0x03) + 1
            if overlapSize <= end {
                end -= overlapSize
            }
        }

        return end == bytes.count ? record : Data(bytes.prefix(end))
    }

    private static func readBackwardVWI(_ bytes: [UInt8], end: Int) -> Int {
        var pos = end
        var result = 0
        var shift = 0
        while pos > 0 && shift < 28 {
            pos -= 1
            let b = bytes[pos]
            result |= Int(b & 0x7F) << shift
            shift += 7
            if (b & 0x80) != 0 {
                break
            }
        }
        return result
    }

    private static func decompressPalmDOC(_ input: Data) -> Data {
        guard !input.isEmpty else { return Data() }
        let src = [UInt8](input)
        var out: [UInt8] = []
        out.reserveCapacity(min(src.count * 3, maxRecordOutputBytes))
        var i = 0
        let n = src.count

        while i < n && out.count < maxRecordOutputBytes {
            let b = src[i]
            i += 1
            if b == 0x00 || (b >= 0x09 && b <= 0x7F) {
                out.append(b)
            } else if b <= 0x08 {
                let literalCount = min(Int(b), n - i)
                for _ in 0..<literalCount {
                    if out.count >= maxRecordOutputBytes { break }
                    out.append(src[i])
                    i += 1
                }
            } else if b <= 0xBF {
                guard i < n else { break }
                let b2 = src[i]
                i += 1
                let pair = (UInt16(b) << 8) | UInt16(b2)
                let distance = Int((pair >> 3) & 0x07FF)
                let length = Int(pair & 0x0007) + 3
                guard distance > 0, distance <= out.count else { continue }
                for _ in 0..<length {
                    if out.count >= maxRecordOutputBytes { break }
                    let idx = out.count - distance
                    out.append(out[idx])
                }
            } else {
                out.append(0x20)
                if out.count < maxRecordOutputBytes {
                    out.append(b ^ 0x80)
                }
            }
        }
        return Data(out)
    }

    // MARK: HUFF/CDIC Safe Huffman Table Decoder

    private final class HuffCDICDecoder {
        private struct Dict1Entry {
            let codelen: Int
            let term: Bool
            let maxcode: UInt64
        }

        private struct DictPhrase {
            var bytes: [UInt8]
            var isLeaf: Bool
        }

        private let dict1: [Dict1Entry]
        private let mincode: [UInt64] // indices 0...32
        private let maxcode: [UInt64] // indices 0...32
        private var dictionary: [DictPhrase]

        init(huffRecord: Data, cdicRecords: [Data]) throws {
            guard huffRecord.count >= 24,
                  String(data: MOBIAndKF8Parser.slice(huffRecord, offset: 0, length: 4), encoding: .ascii) == "HUFF" else {
                throw ExtendedFormatError.invalidHeader("Bản ghi bảng nén HUFF không hợp lệ.")
            }

            let offset1 = Int(BinaryIO.readBEUInt32(huffRecord, at: 8))
            let offset2 = Int(BinaryIO.readBEUInt32(huffRecord, at: 12))
            guard offset1 >= 0, offset1 + 1024 <= huffRecord.count,
                  offset2 >= 0, offset2 + 256 <= huffRecord.count else {
                throw ExtendedFormatError.invalidHeader("Bảng tra HUFF bị cắt cụt.")
            }

            var d1: [Dict1Entry] = []
            d1.reserveCapacity(256)
            for i in 0..<256 {
                let v = BinaryIO.readBEUInt32(huffRecord, at: offset1 + i * 4)
                let codelen = Int(v & 0x1F)
                let term = (v & 0x80) != 0
                let rawMax = UInt64(v >> 8)
                let shiftedMax: UInt64
                if codelen >= 1 && codelen <= 32 {
                    shiftedMax = ((rawMax &+ 1) << (32 - codelen)) &- 1
                } else {
                    shiftedMax = 0
                }
                d1.append(Dict1Entry(codelen: codelen, term: term, maxcode: shiftedMax))
            }
            self.dict1 = d1

            var mins = [UInt64](repeating: 0, count: 33)
            var maxs = [UInt64](repeating: 0, count: 33)
            for codelen in 1...32 {
                let rawMin = UInt64(BinaryIO.readBEUInt32(huffRecord, at: offset2 + (codelen - 1) * 8))
                let rawMax = UInt64(BinaryIO.readBEUInt32(huffRecord, at: offset2 + (codelen - 1) * 8 + 4))
                let shift = 32 - codelen
                mins[codelen] = rawMin << shift
                maxs[codelen] = ((rawMax &+ 1) << shift) &- 1
            }
            self.mincode = mins
            self.maxcode = maxs

            var phrases: [DictPhrase] = []
            for cdic in cdicRecords {
                guard cdic.count >= 16,
                      String(data: MOBIAndKF8Parser.slice(cdic, offset: 0, length: 4), encoding: .ascii) == "CDIC" else {
                    continue
                }
                let headerLen = Int(BinaryIO.readBEUInt32(cdic, at: 4))
                let totalPhrases = Int(BinaryIO.readBEUInt32(cdic, at: 8))
                let bits = Int(BinaryIO.readBEUInt32(cdic, at: 12))
                guard headerLen >= 16, headerLen <= cdic.count, bits >= 0, bits <= 20 else { continue }
                let remaining = max(0, totalPhrases - phrases.count)
                let countInRec = min(1 << bits, remaining)
                for j in 0..<countInRec {
                    let offPos = headerLen + j * 2
                    guard offPos + 2 <= cdic.count else { break }
                    let relOff = Int(BinaryIO.readBEUInt16(cdic, at: offPos))
                    let phrasePos = headerLen + relOff
                    guard phrasePos + 2 <= cdic.count else {
                        phrases.append(DictPhrase(bytes: [], isLeaf: true))
                        continue
                    }
                    let blen = BinaryIO.readBEUInt16(cdic, at: phrasePos)
                    let sliceLen = Int(blen & 0x7FFF)
                    let isLeaf = (blen & 0x8000) != 0
                    let dataStart = phrasePos + 2
                    let dataEnd = min(dataStart + sliceLen, cdic.count)
                    let rawSlice = dataStart <= dataEnd
                        ? [UInt8](MOBIAndKF8Parser.slice(cdic, offset: dataStart, length: dataEnd - dataStart))
                        : []
                    phrases.append(DictPhrase(bytes: rawSlice, isLeaf: isLeaf))
                }
            }
            self.dictionary = phrases
        }

        func decompress(_ data: Data) -> Data {
            var output: [UInt8] = []
            output.reserveCapacity(min(data.count * 4, MOBIAndKF8Parser.maxRecordOutputBytes))
            decodeSlice([UInt8](data), into: &output, depth: 0)
            return Data(output)
        }

        private func decodeSlice(_ input: [UInt8], into output: inout [UInt8], depth: Int) {
            guard !input.isEmpty, depth < 64, output.count < MOBIAndKF8Parser.maxRecordOutputBytes else { return }
            var padded = input
            padded.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0])

            var bitsLeft = input.count * 8
            var pos = 0
            var x = readBE64(padded, at: 0)
            var n = 32

            while bitsLeft > 0 && output.count < MOBIAndKF8Parser.maxRecordOutputBytes {
                if n <= 0 {
                    pos += 4
                    guard pos + 8 <= padded.count else { break }
                    x = readBE64(padded, at: pos)
                    n += 32
                }

                let code = (x >> n) & 0xFFFF_FFFF
                let topByte = Int((code >> 24) & 0xFF)
                let entry = dict1[topByte]
                var codelen = entry.codelen
                var maxc = entry.maxcode

                if !entry.term {
                    guard codelen >= 1 && codelen <= 32 else { break }
                    while codelen < 32 && code < mincode[codelen] {
                        codelen += 1
                    }
                    maxc = maxcode[codelen]
                }

                guard codelen >= 1 && codelen <= 32 else { break }
                bitsLeft -= codelen
                if bitsLeft < 0 { break }
                n -= codelen

                guard maxc >= code else { break }
                let dictIndex = Int((maxc - code) >> (32 - codelen))
                guard dictionary.indices.contains(dictIndex) else { break }

                let phrase = dictionary[dictIndex]
                if phrase.isLeaf {
                    let allowed = min(phrase.bytes.count, MOBIAndKF8Parser.maxRecordOutputBytes - output.count)
                    if allowed > 0 {
                        output.append(contentsOf: phrase.bytes.prefix(allowed))
                    }
                } else {
                    var expanded: [UInt8] = []
                    decodeSlice(phrase.bytes, into: &expanded, depth: depth + 1)
                    // Memoize expanded phrase safely when reasonably sized
                    if expanded.count <= 4096 {
                        dictionary[dictIndex] = DictPhrase(bytes: expanded, isLeaf: true)
                    }
                    let allowed = min(expanded.count, MOBIAndKF8Parser.maxRecordOutputBytes - output.count)
                    if allowed > 0 {
                        output.append(contentsOf: expanded.prefix(allowed))
                    }
                }
            }
        }

        private func readBE64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
            guard offset >= 0, offset + 8 <= bytes.count else { return 0 }
            var v: UInt64 = 0
            for i in 0..<8 {
                v = (v << 8) | UInt64(bytes[offset + i])
            }
            return v
        }
    }

    private static func buildHuffDecoder(header: SectionHeader, records: [Data]) throws -> HuffCDICDecoder {
        let count = Int(header.huffRecordCount)
        guard count >= 2 else {
            throw ExtendedFormatError.invalidHeader("Tệp MOBI thiếu bảng HUFF/CDIC.")
        }

        let relativeStart = header.headerRecordIndex + Int(header.huffRecordOffset)
        let absoluteStart = Int(header.huffRecordOffset)
        let startIdx: Int
        if records.indices.contains(relativeStart),
           records[relativeStart].count >= 4,
           String(data: slice(records[relativeStart], offset: 0, length: 4), encoding: .ascii) == "HUFF" {
            startIdx = relativeStart
        } else if records.indices.contains(absoluteStart),
                  records[absoluteStart].count >= 4,
                  String(data: slice(records[absoluteStart], offset: 0, length: 4), encoding: .ascii) == "HUFF" {
            startIdx = absoluteStart
        } else {
            throw ExtendedFormatError.invalidHeader("Không tìm thấy bản ghi HUFF hợp lệ.")
        }

        let huffRec = records[startIdx]
        var cdics: [Data] = []
        cdics.reserveCapacity(count - 1)
        for i in 1..<count {
            let idx = startIdx + i
            guard records.indices.contains(idx) else { break }
            cdics.append(records[idx])
        }
        return try HuffCDICDecoder(huffRecord: huffRec, cdicRecords: cdics)
    }

    // MARK: HTML/XHTML Markup Splitting & Cleaning

    private static let pagebreakRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<mbp:pagebreak\b[^>]*/?>"#,
        options: [.caseInsensitive]
    )
    private static let headingRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<h([1-4])\b[^>]*>([\s\S]*?)</h\1>"#,
        options: [.caseInsensitive]
    )
    private static let stripNoiseBlocksRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<(script|style|head|noscript)\b[^>]*>[\s\S]*?</\1>|<!--[\s\S]*?-->"#,
        options: [.caseInsensitive]
    )

    private static func splitMarkupIntoChapters(_ rawMarkup: String, defaultTitle: String) -> [TextChapter] {
        guard !rawMarkup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }

        let cleanedHTML = replaceRegex(stripNoiseBlocksRegex, in: rawMarkup, with: "")

        // Strategy 1: Split by <mbp:pagebreak/> markers when present
        if let pbRegex = pagebreakRegex {
            let ns = cleanedHTML as NSString
            let matches = pbRegex.matches(in: cleanedHTML, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                var sections: [String] = []
                var cursor = 0
                for m in matches {
                    if m.range.location > cursor {
                        sections.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
                    }
                    cursor = m.range.location + m.range.length
                }
                if cursor < ns.length {
                    sections.append(ns.substring(from: cursor))
                }

                var chapters: [TextChapter] = []
                for secHTML in sections {
                    let extracted = extractTitleAndBody(from: secHTML, index: chapters.count)
                    if !extracted.body.isEmpty {
                        chapters.append(TextChapter(
                            id: makeSlug(extracted.title, prefix: "mobi", index: chapters.count),
                            title: extracted.title,
                            body: extracted.body
                        ))
                    }
                }
                if chapters.count >= 2 {
                    return chapters
                }
            }
        }

        // Strategy 2: Split by <h1>..<h4> headings when multiple headings organize the book
        if let hRegex = headingRegex {
            let ns = cleanedHTML as NSString
            let matches = hRegex.matches(in: cleanedHTML, range: NSRange(location: 0, length: ns.length))
            if matches.count >= 2 {
                var chapters: [TextChapter] = []
                // Optional prologue before first heading
                if let first = matches.first, first.range.location > 0 {
                    let introHTML = ns.substring(with: NSRange(location: 0, length: first.range.location))
                    let introText = MarkupCleaner.htmlToPlainText(introHTML)
                    if introText.count >= 40 {
                        chapters.append(TextChapter(
                            id: makeSlug("mo-dau", prefix: "mobi", index: 0),
                            title: "Mở đầu",
                            body: introText
                        ))
                    }
                }
                for (i, match) in matches.enumerated() {
                    let headingRaw = ns.substring(with: match.range(at: 2))
                    let heading = MarkupCleaner.htmlToPlainText(headingRaw)
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let bodyStart = match.range.location + match.range.length
                    let bodyEnd = (i + 1 < matches.count) ? matches[i + 1].range.location : ns.length
                    let bodyHTML = bodyEnd > bodyStart
                        ? ns.substring(with: NSRange(location: bodyStart, length: bodyEnd - bodyStart))
                        : ""
                    let bodyText = MarkupCleaner.htmlToPlainText(bodyHTML)
                    if !bodyText.isEmpty {
                        let safeTitle = heading.isEmpty ? "Chương \(chapters.count + 1)" : String(heading.prefix(120))
                        chapters.append(TextChapter(
                            id: makeSlug(safeTitle, prefix: "mobi", index: chapters.count),
                            title: safeTitle,
                            body: bodyText
                        ))
                    }
                }
                if chapters.count >= 2 {
                    return chapters
                }
            }
        }

        // Strategy 3: Plain-text conversion + HeuristicChapterSplitter fallback
        let plainText = MarkupCleaner.htmlToPlainText(cleanedHTML)
        guard !plainText.isEmpty else { return [] }
        let heuristic = HeuristicChapterSplitter.split(plainText)
        if heuristic.count == 1 && heuristic[0].title == "Toàn văn" && !defaultTitle.isEmpty {
            return [TextChapter(id: "mobi-0", title: defaultTitle, body: heuristic[0].body)]
        }
        return heuristic
    }

    private static func extractTitleAndBody(from sectionHTML: String, index: Int) -> (title: String, body: String) {
        if let hRegex = headingRegex {
            let ns = sectionHTML as NSString
            if let match = hRegex.firstMatch(in: sectionHTML, range: NSRange(location: 0, length: ns.length)) {
                let heading = MarkupCleaner.htmlToPlainText(ns.substring(with: match.range(at: 2)))
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let before = match.range.location > 0 ? ns.substring(with: NSRange(location: 0, length: match.range.location)) : ""
                let afterStart = match.range.location + match.range.length
                let after = afterStart < ns.length ? ns.substring(from: afterStart) : ""
                let body = MarkupCleaner.htmlToPlainText(before + "\n" + after)
                if !heading.isEmpty {
                    let finalBody = body.isEmpty ? heading : body
                    return (String(heading.prefix(120)), finalBody)
                }
            }
        }

        let plain = MarkupCleaner.htmlToPlainText(sectionHTML)
        guard !plain.isEmpty else { return ("Chương \(index + 1)", "") }

        let lines = plain.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        if let firstNonEmpty = lines.first(where: { !$0.isEmpty }),
           firstNonEmpty.count <= 90,
           lines.filter({ !$0.isEmpty }).count >= 2 {
            let remaining = lines.drop(while: { $0.isEmpty }).dropFirst().joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !remaining.isEmpty {
                return (firstNonEmpty, remaining)
            }
        }
        return ("Chương \(index + 1)", plain)
    }

    private static func decodeTextBytes(_ data: Data, encodingCode: UInt32) -> String? {
        guard !data.isEmpty else { return "" }
        if encodingCode == 65001 {
            if let utf8 = String(data: data, encoding: .utf8) {
                return utf8.precomposedStringWithCanonicalMapping
            }
            // Lossy UTF-8 recovery if a rare MOBI record cuts mid-codepoint
            return String(decoding: data, as: UTF8.self).precomposedStringWithCanonicalMapping
        }
        if encodingCode == 1252 {
            if let cp1252 = String(data: data, encoding: .windowsCP1252) {
                return cp1252.precomposedStringWithCanonicalMapping
            }
        }
        return TextEncodingDecoder.decode(data)
    }

    private static func decodeNullTerminated(_ data: Data) -> String {
        let trimmed = data.prefix(while: { $0 != 0 })
        return String(data: Data(trimmed), encoding: .utf8)
            ?? String(data: Data(trimmed), encoding: .windowsCP1252)
            ?? String(decoding: trimmed, as: UTF8.self)
    }

    private static func slice(_ data: Data, offset: Int, length: Int) -> Data {
        guard offset >= 0, length > 0, offset + length <= data.count else { return Data() }
        let start = data.startIndex + offset
        return data.subdata(in: start..<(start + length))
    }

    private static func replaceRegex(_ regex: NSRegularExpression?, in text: String, with template: String) -> String {
        guard let regex else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    private static func makeSlug(_ title: String, prefix: String, index: Int) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
        let mapped = folded.lowercased().map { ch -> Character in
            (ch.isLetter || ch.isNumber) ? ch : "-"
        }
        var slug = String(mapped)
        while slug.contains("--") {
            slug = slug.replacingOccurrences(of: "--", with: "-")
        }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if slug.isEmpty { slug = "chuong" }
        return "\(prefix)-\(index)-\(String(slug.prefix(40)))"
    }
}

// MARK: - 1B. Enhanced FictionBook 2 Parser (.fb2 & .fb2.zip)

struct FB2BookMetadata: Hashable, Sendable {
    var title: String
    var author: String?
    var authors: [String]
    var annotation: String?
    var language: String?
    var genres: [String]
}

struct FB2BookResult: Sendable {
    var metadata: FB2BookMetadata
    var chapters: [TextChapter]
}

/// Enhanced FictionBook 2 parser supporting raw `.fb2` and zipped `.fb2.zip`, XML encodings (UTF-8, Windows-1251/Cyrillic, KOI8-R, UTF-16),
/// `<book-title>` / `<author>` metadata extraction, and stack-based nested `<section>` volume/chapter hierarchies.
enum FB2EnhancedParser {
    private static let windows1251Encoding: String.Encoding = {
        let cfEnc = CFStringEncoding(CFStringEncodings.windowsCyrillic.rawValue)
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEnc))
    }()

    private static let koi8REncoding: String.Encoding = {
        let cfEnc = CFStringEncoding(CFStringEncodings.KOI8_R.rawValue)
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEnc))
    }()

    static func isFB2File(_ url: URL) -> Bool {
        let lower = url.lastPathComponent.lowercased()
        return lower.hasSuffix(".fb2") || lower.hasSuffix(".fb2.zip")
    }

    static func extractChapters(from url: URL) throws -> [TextChapter] {
        try parse(at: url).chapters
    }

    static func extractChapters(from data: Data) throws -> [TextChapter] {
        try parse(data: data).chapters
    }

    static func parse(at url: URL) throws -> FB2BookResult {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ExtendedFormatError.unreadableArchive(url.lastPathComponent)
        }
        let name = url.lastPathComponent
        let fallback = name.lowercased().hasSuffix(".fb2.zip")
            ? String(name.dropLast(".fb2.zip".count))
            : url.deletingPathExtension().lastPathComponent
        return try parse(data: data, fallbackTitle: fallback)
    }

    static func parse(data: Data, fallbackTitle: String? = nil) throws -> FB2BookResult {
        let xmlData = try unwrapFB2ZipIfNeeded(data)
        guard let rawXML = decodeXMLData(xmlData), !rawXML.isEmpty else {
            throw ExtendedFormatError.corruptedData("Không thể giải mã nội dung XML của tệp FB2.")
        }

        // Remove base64 <binary> cover/image attachments immediately so downstream XML scans stay fast
        let cleanXML = stripBinaryBlocks(rawXML)
        let metadata = parseMetadata(from: cleanXML, fallbackTitle: fallbackTitle)
        let chapters = parseBodiesAndSections(from: cleanXML, defaultTitle: metadata.title)
        return FB2BookResult(metadata: metadata, chapters: chapters)
    }

    private static func unwrapFB2ZipIfNeeded(_ data: Data) throws -> Data {
        guard data.count >= 4 else { return data }
        let b0 = data[data.startIndex]
        let b1 = data[data.startIndex + 1]
        let b2 = data[data.startIndex + 2]
        let b3 = data[data.startIndex + 3]
        // Detect ZIP local header signature PK\x03\x04
        guard b0 == 0x50, b1 == 0x4B, b2 == 0x03, b3 == 0x04 else {
            return data
        }
        let entries = try ZIPStreamArchive.indexEntries(in: data)
        let target = entries.first(where: { !$0.isDirectory && !$0.isSystemJunk && $0.name.lowercased().hasSuffix(".fb2") })
            ?? entries.first(where: { !$0.isDirectory && !$0.isSystemJunk && $0.name.lowercased().hasSuffix(".xml") })
            ?? entries.first(where: { !$0.isDirectory && !$0.isSystemJunk })
        guard let entry = target else {
            throw ExtendedFormatError.emptyArchive
        }
        return try ZIPStreamArchive.readEntry(entry, from: data)
    }

    private static func decodeXMLData(_ data: Data) -> String? {
        // Inspect ASCII prefix for <?xml ... encoding="..."?>
        let headerSample = String(data: data.prefix(256), encoding: .isoLatin1)?.lowercased() ?? ""
        if let regex = try? NSRegularExpression(pattern: #"encoding\s*=\s*["']([^"']+)["']"#),
           let m = regex.firstMatch(in: headerSample, range: NSRange(location: 0, length: (headerSample as NSString).length)) {
            let encName = (headerSample as NSString).substring(with: m.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            switch encName {
            case "utf-8", "utf8":
                if let s = String(data: data, encoding: .utf8) { return s.precomposedStringWithCanonicalMapping }
            case "windows-1251", "cp1251":
                if let s = String(data: data, encoding: windows1251Encoding) { return s.precomposedStringWithCanonicalMapping }
            case "koi8-r", "koi8r":
                if let s = String(data: data, encoding: koi8REncoding) { return s.precomposedStringWithCanonicalMapping }
            case "windows-1252", "cp1252":
                if let s = String(data: data, encoding: .windowsCP1252) { return s.precomposedStringWithCanonicalMapping }
            case "iso-8859-1", "latin1":
                if let s = String(data: data, encoding: .isoLatin1) { return s.precomposedStringWithCanonicalMapping }
            case "utf-16", "utf-16le":
                if let s = String(data: data, encoding: .utf16LittleEndian) { return s.precomposedStringWithCanonicalMapping }
            case "utf-16be":
                if let s = String(data: data, encoding: .utf16BigEndian) { return s.precomposedStringWithCanonicalMapping }
            default:
                break
            }
        }
        return TextEncodingDecoder.decode(data)
    }

    private static func stripBinaryBlocks(_ xml: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<binary\b[^>]*>[\s\S]*?</binary>"#, options: .caseInsensitive) else {
            return xml
        }
        let ns = xml as NSString
        return regex.stringByReplacingMatches(in: xml, range: NSRange(location: 0, length: ns.length), withTemplate: "")
    }

    private static func parseMetadata(from xml: String, fallbackTitle: String?) -> FB2BookMetadata {
        let titleInfo = firstTagContent("title-info", in: xml) ?? xml
        let bookTitle = firstTagContent("book-title", in: titleInfo)
            .map { MarkupCleaner.htmlToPlainText($0).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
        let resolvedTitle = (bookTitle?.isEmpty == false ? bookTitle : nil)
            ?? (fallbackTitle?.isEmpty == false ? fallbackTitle : nil)
            ?? "Sách FictionBook"

        var authors: [String] = []
        for authorBlock in allTagContents("author", in: titleInfo) {
            let parts = [
                firstTagContent("first-name", in: authorBlock),
                firstTagContent("middle-name", in: authorBlock),
                firstTagContent("last-name", in: authorBlock)
            ]
                .compactMap { $0.map { MarkupCleaner.htmlToPlainText($0).trimmingCharacters(in: .whitespacesAndNewlines) } }
                .filter { !$0.isEmpty }
            let joined = parts.joined(separator: " ")
            if !joined.isEmpty {
                authors.append(joined)
            } else if let nick = firstTagContent("nickname", in: authorBlock) {
                let clean = MarkupCleaner.htmlToPlainText(nick).trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { authors.append(clean) }
            }
        }

        let annotation = firstTagContent("annotation", in: titleInfo)
            .map { MarkupCleaner.htmlToPlainText($0) }
            .flatMap { $0.isEmpty ? nil : $0 }

        let lang = firstTagContent("lang", in: titleInfo)
            .map { MarkupCleaner.htmlToPlainText($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }

        let genres = allTagContents("genre", in: titleInfo)
            .map { MarkupCleaner.htmlToPlainText($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return FB2BookMetadata(
            title: resolvedTitle,
            author: authors.isEmpty ? nil : authors.joined(separator: ", "),
            authors: authors,
            annotation: annotation,
            language: lang,
            genres: genres
        )
    }

    private static let bodyTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<body\b([^>]*)>([\s\S]*?)</body>"#,
        options: .caseInsensitive
    )
    private static let sectionTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(<section\b[^>]*>|</section>)"#,
        options: .caseInsensitive
    )
    private static let titleTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<title\b[^>]*>([\s\S]*?)</title>"#,
        options: .caseInsensitive
    )

    private static func parseBodiesAndSections(from xml: String, defaultTitle: String) -> [TextChapter] {
        var bodies: [(name: String?, inner: String)] = []
        if let regex = bodyTagRegex {
            let ns = xml as NSString
            let matches = regex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let attrs = ns.substring(with: m.range(at: 1))
                let inner = ns.substring(with: m.range(at: 2))
                let bodyName = extractXMLAttr("name", in: attrs)
                bodies.append((bodyName, inner))
            }
        }
        if bodies.isEmpty {
            bodies.append((nil, xml))
        }

        var allChapters: [TextChapter] = []
        for (bodyIdx, body) in bodies.enumerated() {
            let bodyVolumePrefix: String? = {
                guard let name = body.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                    return nil
                }
                if name.lowercased() == "notes" { return "Chú thích" }
                return bodyIdx > 0 ? name : nil
            }()

            let parsed = parseNestedSections(in: body.inner, inheritedVolume: bodyVolumePrefix, startingIndex: allChapters.count)
            allChapters.append(contentsOf: parsed)
        }

        if !allChapters.isEmpty {
            return allChapters
        }

        let fallbackPlain = MarkupCleaner.htmlToPlainText(bodies.map(\.inner).joined(separator: "\n\n"))
        guard !fallbackPlain.isEmpty else { return [] }
        let heuristic = HeuristicChapterSplitter.split(fallbackPlain)
        if heuristic.count == 1 && heuristic[0].title == "Toàn văn" && !defaultTitle.isEmpty {
            return [TextChapter(id: "fb2-0", title: defaultTitle, body: heuristic[0].body)]
        }
        return heuristic
    }

    /// Stack-based nested `<section>` parser so outer `<section><title>Part I</title>...` propagates cleanly as `volumeTitle`
    /// to nested child chapters while preserving introductory prose inside container sections.
    private static func parseNestedSections(
        in bodyXML: String,
        inheritedVolume: String?,
        startingIndex: Int
    ) -> [TextChapter] {
        guard let regex = sectionTokenRegex else { return [] }
        let ns = bodyXML as NSString
        let matches = regex.matches(in: bodyXML, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [] }

        struct Frame {
            var directChunks: [String] = []
            var resolvedTitle: String?
            var hasChildSections: Bool = false
        }

        var stack: [Frame] = []
        var chapters: [TextChapter] = []
        var cursor = 0

        func flushDirectTitleIfNeeded(_ frame: inout Frame) {
            guard frame.resolvedTitle == nil, !frame.directChunks.isEmpty else { return }
            let joined = frame.directChunks.joined()
            if let tRegex = titleTagRegex {
                let tns = joined as NSString
                if let tm = tRegex.firstMatch(in: joined, range: NSRange(location: 0, length: tns.length)) {
                    let raw = tns.substring(with: tm.range(at: 1))
                    let clean = MarkupCleaner.htmlToPlainText(raw)
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        frame.resolvedTitle = String(clean.prefix(140))
                    }
                    let withoutTitle = tRegex.stringByReplacingMatches(
                        in: joined,
                        range: NSRange(location: 0, length: tns.length),
                        withTemplate: ""
                    )
                    frame.directChunks = [withoutTitle]
                }
            }
        }

        for match in matches {
            let segment = match.range.location > cursor
                ? ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                : ""
            if !segment.isEmpty, !stack.isEmpty {
                stack[stack.count - 1].directChunks.append(segment)
            }

            let token = ns.substring(with: match.range).lowercased()
            if token.hasPrefix("<section") {
                if !stack.isEmpty {
                    stack[stack.count - 1].hasChildSections = true
                    flushDirectTitleIfNeeded(&stack[stack.count - 1])
                }
                stack.append(Frame())
            } else if token.hasPrefix("</section") {
                guard var finished = stack.popLast() else {
                    cursor = match.range.location + match.range.length
                    continue
                }
                flushDirectTitleIfNeeded(&finished)

                let ancestorVolume = stack.compactMap(\.resolvedTitle).first ?? inheritedVolume
                let bodyText = MarkupCleaner.htmlToPlainText(finished.directChunks.joined())
                let idx = startingIndex + chapters.count

                if !bodyText.isEmpty {
                    let chapterTitle = finished.resolvedTitle ?? "Chương \(idx + 1)"
                    let vol = finished.hasChildSections ? (finished.resolvedTitle ?? ancestorVolume) : ancestorVolume
                    chapters.append(TextChapter(
                        id: "fb2-\(idx + 1)",
                        title: chapterTitle,
                        body: bodyText,
                        volumeTitle: vol
                    ))
                }
            }

            cursor = match.range.location + match.range.length
        }

        return chapters
    }

    private static func firstTagContent(_ tag: String, in xml: String) -> String? {
        let pattern = "<\(NSRegularExpression.escapedPattern(for: tag))\\b[^>]*>([\\s\\S]*?)</\(NSRegularExpression.escapedPattern(for: tag))>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = xml as NSString
        guard let m = regex.firstMatch(in: xml, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func allTagContents(_ tag: String, in xml: String) -> [String] {
        let pattern = "<\(NSRegularExpression.escapedPattern(for: tag))\\b[^>]*>([\\s\\S]*?)</\(NSRegularExpression.escapedPattern(for: tag))>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let ns = xml as NSString
        return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }

    private static func extractXMLAttr(_ name: String, in attrs: String) -> String? {
        let pattern = "\(NSRegularExpression.escapedPattern(for: name))\\s*=\\s*[\"']([^\"']+)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = attrs as NSString
        guard let m = regex.firstMatch(in: attrs, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}

// MARK: - 2. Extended Comic & General Archive Engine (.cbz/.zip, .cbt/.tar, .cb7/.7z, .cbr/.rar)

struct ExtendedArchiveEntry: Identifiable, Hashable, Sendable {
    var id: String { "\(name)#\(offset)" }
    var name: String
    var size: UInt64
    var isDirectory: Bool
    var compressionMethod: String
    var offset: UInt64
    var compressedSize: UInt64
    var isEncrypted: Bool = false

    var isSystemJunk: Bool {
        let components = name.split(separator: "/")
        for comp in components {
            if comp == "__MACOSX" || comp == ".DS_Store" || comp == "Thumbs.db" || comp.hasPrefix("._") {
                return true
            }
        }
        return false
    }

    var isImage: Bool {
        guard !isDirectory && !isSystemJunk else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        return LocalFolderScanner.imageExts.contains(ext)
    }
}

/// Unified pure-Swift comic & general archive reader/extractor supporting `.cbz`/`.zip`, `.cbt`/`.tar`, `.cb7`/`.7z`, and `.cbr`/`.rar`.
enum ExtendedComicArchiveEngine {
    static let supportedExtensions: Set<String> = ["cbz", "zip", "cbt", "tar", "cb7", "7z", "cbr", "rar"]

    private static let maxCachedComicFolders = 12
    private static let maxExtractedBytesPerArchive: UInt64 = 4 * 1024 * 1024 * 1024
    private static let maxEntryCount = 50_000

    static func isSupportedComicArchive(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Returns sorted image URLs for comic reading.
    /// - `.cbz`/`.zip` uses zero-extract `ZIPStreamArchive` via `LazyZIPArchiveEngine` virtual URLs.
    /// - `.cbt`/`.tar`, `.cb7`/`.7z`, `.cbr`/`.rar` (including misnamed ZIP `.cbr`) extracts & caches sorted images under `Caches/MeineComicExtract/<hash>/`.
    static func extractComicImages(from url: URL) async throws -> [URL] {
        try await Task.detached(priority: .userInitiated) {
            let resolvedURL = LocalFileAccessBroker.relocateSandboxPathIfNeeded(url)
            let accessed = resolvedURL.startAccessingSecurityScopedResource()
            defer { if accessed { resolvedURL.stopAccessingSecurityScopedResource() } }

            let ext = resolvedURL.pathExtension.lowercased()
            let detected = detectArchiveKind(at: resolvedURL)

            // Keep native .cbz/.zip zero-extraction via ZIPStreamArchive
            if (ext == "cbz" || ext == "zip"), detected == .zip {
                let sorted = try ZIPStreamArchive.sortedImageEntries(at: resolvedURL)
                return sorted.compactMap { entry in
                    URL(string: LazyZIPArchiveEngine.buildURL(archivePath: resolvedURL.path, entryName: entry.name))
                }
            }

            let cacheDir = comicExtractCacheDirectory(for: resolvedURL)
            let markerURL = cacheDir.appendingPathComponent(".meine_extract_ok")
            let fm = FileManager.default

            if fm.fileExists(atPath: markerURL.path) {
                let cachedImages = collectSortedImages(in: cacheDir)
                if !cachedImages.isEmpty {
                    // Touch directory mtime for LRU freshness
                    try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: cacheDir.path)
                    return cachedImages
                }
            }

            // Prepare clean cache folder
            if fm.fileExists(atPath: cacheDir.path) {
                try? fm.removeItem(at: cacheDir)
            }
            try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)

            do {
                let extracted = try extractArchiveSync(
                    at: resolvedURL,
                    to: cacheDir,
                    imagesOnly: true,
                    onProgress: nil
                )
                let images = extracted
                    .filter { LocalFolderScanner.imageExts.contains($0.pathExtension.lowercased()) }
                    .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                guard !images.isEmpty else {
                    try? fm.removeItem(at: cacheDir)
                    throw ExtendedFormatError.emptyArchive
                }
                try Data("ok".utf8).write(to: markerURL, options: .atomic)
                pruneOldCacheDirectories(under: comicExtractCacheRoot(), keepNewest: maxCachedComicFolders)
                return images
            } catch {
                try? fm.removeItem(at: cacheDir)
                throw error
            }
        }.value
    }

    /// Lists entries across `.zip`/`.cbz`, `.tar`/`.cbt`, `.7z`/`.cb7`, and `.rar`/`.cbr` (magic-byte aware).
    static func listArchiveEntries(at url: URL) throws -> [ExtendedArchiveEntry] {
        let resolvedURL = LocalFileAccessBroker.relocateSandboxPathIfNeeded(url)
        let accessed = resolvedURL.startAccessingSecurityScopedResource()
        defer { if accessed { resolvedURL.stopAccessingSecurityScopedResource() } }

        switch detectArchiveKind(at: resolvedURL) {
        case .zip:
            let zipEntries = try ZIPStreamArchive.indexEntries(at: resolvedURL)
            return zipEntries.map { e in
                let methodName: String
                switch e.compressionMethod {
                case 0: methodName = "Store"
                case 8: methodName = "Deflate"
                default: methodName = "ZIP(\(e.compressionMethod))"
                }
                return ExtendedArchiveEntry(
                    name: e.name,
                    size: e.uncompressedSize,
                    isDirectory: e.isDirectory,
                    compressionMethod: methodName,
                    offset: e.localHeaderOffset,
                    compressedSize: e.compressedSize,
                    isEncrypted: e.isEncrypted
                )
            }
        case .tar:
            return try TARArchiveEngine.listEntries(at: resolvedURL)
        case .sevenZip:
            return try SevenZipArchiveEngine.listEntries(at: resolvedURL)
        case .rar4, .rar5:
            return try RARArchiveEngine.listEntries(at: resolvedURL)
        case .unknown:
            throw ExtendedFormatError.unsupportedFormat(resolvedURL.lastPathComponent)
        }
    }

    /// Extracts all files from `.zip`/`.cbz`, `.tar`/`.cbt`, `.7z`/`.cb7`, or `.rar`/`.cbr` (including misnamed ZIP `.cbr`) safely into `destination`.
    static func extractArchive(
        at url: URL,
        to destination: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [URL] {
        try await Task.detached(priority: .userInitiated) {
            let resolvedURL = LocalFileAccessBroker.relocateSandboxPathIfNeeded(url)
            let accessed = resolvedURL.startAccessingSecurityScopedResource()
            defer { if accessed { resolvedURL.stopAccessingSecurityScopedResource() } }
            return try extractArchiveSync(at: resolvedURL, to: destination, imagesOnly: false, onProgress: onProgress)
        }.value
    }

    /// Direct low-RAM byte-range read for a single entry inside a `.cbt`/`.tar` archive without full extraction.
    static func readTAREntry(_ entry: ExtendedArchiveEntry, from url: URL) throws -> Data {
        let resolvedURL = LocalFileAccessBroker.relocateSandboxPathIfNeeded(url)
        let accessed = resolvedURL.startAccessingSecurityScopedResource()
        defer { if accessed { resolvedURL.stopAccessingSecurityScopedResource() } }
        return try TARArchiveEngine.readEntry(entry, from: resolvedURL)
    }

    /// Clears temporary comic extraction caches under `Caches/MeineComicExtract` and `Caches/MeineExtendedArchives`.
    static func clearCaches() {
        let fm = FileManager.default
        try? fm.removeItem(at: comicExtractCacheRoot())
        try? fm.removeItem(at: extendedTempCacheRoot())
    }

    // MARK: Format Detection & Dispatch

    private enum DetectedArchiveKind {
        case zip, tar, sevenZip, rar4, rar5, unknown
    }

    private static func detectArchiveKind(at url: URL) -> DetectedArchiveKind {
        if let fh = try? FileHandle(forReadingFrom: url) {
            defer { try? fh.close() }
            if let head = try? fh.read(upToCount: 512), !head.isEmpty {
                let bytes = [UInt8](head)
                if bytes.count >= 4, bytes[0] == 0x50, bytes[1] == 0x4B,
                   (bytes[2] == 0x03 && bytes[3] == 0x04) || (bytes[2] == 0x05 && bytes[3] == 0x06) || (bytes[2] == 0x07 && bytes[3] == 0x08) {
                    return .zip
                }
                if bytes.count >= 6,
                   bytes[0] == 0x37, bytes[1] == 0x7A, bytes[2] == 0xBC, bytes[3] == 0xAF, bytes[4] == 0x27, bytes[5] == 0x1C {
                    return .sevenZip
                }
                if bytes.count >= 8,
                   bytes[0] == 0x52, bytes[1] == 0x61, bytes[2] == 0x72, bytes[3] == 0x21,
                   bytes[4] == 0x1A, bytes[5] == 0x07, bytes[6] == 0x01, bytes[7] == 0x00 {
                    return .rar5
                }
                if bytes.count >= 7,
                   bytes[0] == 0x52, bytes[1] == 0x61, bytes[2] == 0x72, bytes[3] == 0x21,
                   bytes[4] == 0x1A, bytes[5] == 0x07, bytes[6] == 0x00 {
                    return .rar4
                }
                if bytes.count >= 512, TARArchiveEngine.looksLikeTARHeader(head) {
                    return .tar
                }
            }
        }

        // Extension fallback + ZIP Central Directory probe (handles self-extracting / prepended-stub ZIPs)
        if (try? ZIPStreamArchive.indexEntries(at: url)) != nil {
            return .zip
        }
        switch url.pathExtension.lowercased() {
        case "cbz", "zip": return .zip
        case "cbt", "tar": return .tar
        case "cb7", "7z": return .sevenZip
        case "cbr", "rar": return .rar4
        default: return .unknown
        }
    }

    private static func extractArchiveSync(
        at url: URL,
        to destination: URL,
        imagesOnly: Bool,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> [URL] {
        switch detectArchiveKind(at: url) {
        case .zip:
            _ = try ZIPStreamArchive.extractArchive(at: url, to: destination) { progress in
                onProgress?(progress.fraction)
            }
            onProgress?(1.0)
            let files = collectAllFiles(in: destination)
            return imagesOnly
                ? files.filter { LocalFolderScanner.imageExts.contains($0.pathExtension.lowercased()) }
                : files

        case .tar:
            return try TARArchiveEngine.extract(
                at: url,
                to: destination,
                imagesOnly: imagesOnly,
                onProgress: onProgress
            )

        case .sevenZip:
            return try SevenZipArchiveEngine.extract(
                at: url,
                to: destination,
                imagesOnly: imagesOnly,
                onProgress: onProgress
            )

        case .rar4, .rar5:
            return try RARArchiveEngine.extract(
                at: url,
                to: destination,
                imagesOnly: imagesOnly,
                onProgress: onProgress
            )

        case .unknown:
            throw ExtendedFormatError.unsupportedFormat(url.lastPathComponent)
        }
    }

    // MARK: Bounded Cache Directory Helpers

    static func extendedTempCacheRoot() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineExtendedArchives", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func comicExtractCacheRoot() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineComicExtract", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func comicExtractCacheDirectory(for archiveURL: URL) -> URL {
        let vals = try? archiveURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let sig = "\(archiveURL.standardizedFileURL.path)|\(vals?.fileSize ?? 0)|\(Int64(vals?.contentModificationDate?.timeIntervalSince1970 ?? 0))"
        let hash = String(StableHash.sha256Hex(of: sig).prefix(20))
        return comicExtractCacheRoot().appendingPathComponent(hash, isDirectory: true)
    }

    private static func collectSortedImages(in dir: URL) -> [URL] {
        collectAllFiles(in: dir)
            .filter { LocalFolderScanner.imageExts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func collectAllFiles(in dir: URL) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var result: [URL] = []
        for case let fileURL as URL in enumerator {
            if (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                result.append(fileURL)
            }
        }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func pruneOldCacheDirectories(under root: URL, keepNewest: Int) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ), entries.count > keepNewest else { return }

        let sorted = entries.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lDate > rDate
        }
        for stale in sorted.dropFirst(keepNewest) {
            try? fm.removeItem(at: stale)
        }
    }

    // MARK: Shared Zip Slip Sanitization

    fileprivate static func sanitizeRelativePath(_ raw: String) throws -> String {
        let normalized = raw
            .replacingOccurrences(of: "\\", with: "/")
            .precomposedStringWithCanonicalMapping
        if normalized.contains("\0") || normalized.hasPrefix("/") {
            throw ExtendedFormatError.zipSlipDetected(raw)
        }
        let components = normalized.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.isEmpty else {
            throw ExtendedFormatError.zipSlipDetected(raw)
        }
        var safe: [String] = []
        safe.reserveCapacity(components.count)
        for comp in components {
            let s = String(comp)
            if s == ".." {
                throw ExtendedFormatError.zipSlipDetected(raw)
            }
            if s == "." { continue }
            safe.append(s)
        }
        guard !safe.isEmpty else {
            throw ExtendedFormatError.zipSlipDetected(raw)
        }
        return safe.joined(separator: "/")
    }

    fileprivate static func safeDestinationURL(for entryName: String, inside canonicalDest: URL) throws -> URL {
        let rel = try sanitizeRelativePath(entryName)
        let canonicalPrefix = canonicalDest.path.hasSuffix("/") ? canonicalDest.path : canonicalDest.path + "/"
        let target = canonicalDest.appendingPathComponent(rel, isDirectory: false).standardizedFileURL
        guard target.path.hasPrefix(canonicalPrefix) else {
            throw ExtendedFormatError.zipSlipDetected(entryName)
        }
        return target
    }
}

// MARK: - 2A. Pure-Swift POSIX USTAR / GNU / PAX TAR Reader (.cbt / .tar)

private enum TARArchiveEngine {
    private static let blockSize: UInt64 = 512
    private static let chunkSize = 256 * 1024

    static func looksLikeTARHeader(_ block: Data) -> Bool {
        guard block.count >= 512 else { return false }
        let bytes = [UInt8](block.prefix(512))
        if bytes.allSatisfy({ $0 == 0 }) { return false }

        // Check USTAR/GNU magic at offset 257
        let magic = String(bytes: bytes[257..<262], encoding: .ascii)
        if magic == "ustar" {
            return verifyChecksum(bytes)
        }
        // Old V7 TAR fallback: valid octal checksum & plausible name/size
        return verifyChecksum(bytes) && bytes[0] != 0
    }

    static func listEntries(at url: URL) throws -> [ExtendedArchiveEntry] {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        let fileSize = try fh.seekToEnd()
        try fh.seek(toOffset: 0)

        var entries: [ExtendedArchiveEntry] = []
        var offset: UInt64 = 0
        var zeroBlocks = 0

        var pendingLongName: String?
        var pendingPAXPath: String?
        var pendingPAXSize: UInt64?
        var globalPAXPath: String?

        while offset + blockSize <= fileSize && entries.count < 50_000 {
            try fh.seek(toOffset: offset)
            guard let headerData = try fh.read(upToCount: 512), headerData.count == 512 else { break }
            let header = [UInt8](headerData)
            if header.allSatisfy({ $0 == 0 }) {
                zeroBlocks += 1
                offset += blockSize
                if zeroBlocks >= 2 { break }
                continue
            }
            zeroBlocks = 0

            guard verifyChecksum(header) else {
                if entries.isEmpty {
                    throw ExtendedFormatError.invalidHeader("Checksum phần đầu TAR không hợp lệ.")
                }
                break
            }

            let rawName = readCString(header, offset: 0, length: 100)
            let rawPrefix = readCString(header, offset: 345, length: 155)
            let headerSize = parseTARSize(header, offset: 124, length: 12)
            let typeflag = header[156]
            let dataOffset = offset + blockSize
            let effectiveSize = pendingPAXSize ?? headerSize
            let paddedBlocks = (effectiveSize + blockSize - 1) / blockSize
            let (nextOffset, overflow) = dataOffset.addingReportingOverflow(paddedBlocks * blockSize)
            guard !overflow, nextOffset <= fileSize + blockSize else { break }

            // Handle GNU LongLink ('L') and PAX extended headers ('x' / 'g')
            if typeflag == 0x4C { // 'L' GNU LongName
                if effectiveSize > 0 && effectiveSize <= 1024 * 1024 {
                    try fh.seek(toOffset: dataOffset)
                    if let payload = try fh.read(upToCount: Int(effectiveSize)) {
                        let trimmed = payload.prefix(while: { $0 != 0 })
                        pendingLongName = String(data: Data(trimmed), encoding: .utf8)
                            ?? String(data: Data(trimmed), encoding: .isoLatin1)
                    }
                }
                offset = nextOffset
                continue
            }

            if typeflag == 0x78 || typeflag == 0x67 { // 'x' PAX next / 'g' PAX global
                if effectiveSize > 0 && effectiveSize <= 1024 * 1024 {
                    try fh.seek(toOffset: dataOffset)
                    if let payload = try fh.read(upToCount: Int(effectiveSize)) {
                        let attrs = parsePAXAttributes(payload)
                        if typeflag == 0x78 {
                            if let p = attrs["path"] { pendingPAXPath = p }
                            if let sStr = attrs["size"], let s = UInt64(sStr) { pendingPAXSize = s }
                        } else {
                            if let p = attrs["path"] { globalPAXPath = p }
                        }
                    }
                }
                offset = nextOffset
                continue
            }

            // Skip symlinks/hardlinks/devices/special metadata headers safely
            let isRegularFile = (typeflag == 0x00 || typeflag == 0x30) // NUL or '0'
            let isDir = (typeflag == 0x35) // '5'

            let resolvedName: String
            if let pax = pendingPAXPath, !pax.isEmpty {
                resolvedName = pax
            } else if let gnu = pendingLongName, !gnu.isEmpty {
                resolvedName = gnu
            } else if !rawPrefix.isEmpty {
                resolvedName = "\(rawPrefix)/\(rawName)"
            } else if let global = globalPAXPath, !global.isEmpty, rawName.isEmpty {
                resolvedName = global
            } else {
                resolvedName = rawName
            }

            pendingLongName = nil
            pendingPAXPath = nil
            pendingPAXSize = nil

            let normalized = resolvedName
                .replacingOccurrences(of: "\\", with: "/")
                .precomposedStringWithCanonicalMapping

            if (isRegularFile || isDir) && !normalized.isEmpty {
                entries.append(ExtendedArchiveEntry(
                    name: normalized,
                    size: isDir ? 0 : effectiveSize,
                    isDirectory: isDir || normalized.hasSuffix("/"),
                    compressionMethod: "TAR",
                    offset: dataOffset,
                    compressedSize: isDir ? 0 : effectiveSize
                ))
            }

            offset = nextOffset
        }

        return entries
    }

    static func readEntry(_ entry: ExtendedArchiveEntry, from url: URL) throws -> Data {
        guard !entry.isDirectory, entry.size <= 256 * 1024 * 1024 else { return Data() }
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        try fh.seek(toOffset: entry.offset)
        return try fh.read(upToCount: Int(entry.size)) ?? Data()
    }

    static func extract(
        at url: URL,
        to destination: URL,
        imagesOnly: Bool,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> [URL] {
        let entries = try listEntries(at: url)
        let targetEntries = entries.filter { entry in
            guard !entry.isDirectory && !entry.isSystemJunk else { return false }
            return imagesOnly ? entry.isImage : true
        }
        guard !targetEntries.isEmpty else {
            throw ExtendedFormatError.emptyArchive
        }

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let canonicalDest = destination.standardizedFileURL.resolvingSymlinksInPath()

        let inHandle = try FileHandle(forReadingFrom: url)
        defer { try? inHandle.close() }

        let totalBytes = targetEntries.reduce(UInt64(0)) { acc, item in acc &+ item.size }
        var writtenTotal: UInt64 = 0
        var writtenURLs: [URL] = []
        writtenURLs.reserveCapacity(targetEntries.count)

        for (index, entry) in targetEntries.enumerated() {
            let destURL = try ExtendedComicArchiveEngine.safeDestinationURL(for: entry.name, inside: canonicalDest)
            try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destURL.path) {
                try? fm.removeItem(at: destURL)
            }
            guard fm.createFile(atPath: destURL.path, contents: nil) else {
                throw ExtendedFormatError.writeFailed(destURL.lastPathComponent)
            }
            let outHandle = try FileHandle(forWritingTo: destURL)
            defer { try? outHandle.close() }

            try inHandle.seek(toOffset: entry.offset)
            var remaining = entry.size
            while remaining > 0 {
                let toRead = Int(min(UInt64(chunkSize), remaining))
                guard let chunk = try inHandle.read(upToCount: toRead), !chunk.isEmpty else { break }
                try outHandle.write(contentsOf: chunk)
                remaining -= UInt64(chunk.count)
                writtenTotal += UInt64(chunk.count)
            }

            writtenURLs.append(destURL)
            if let onProgress {
                let frac = totalBytes > 0
                    ? min(1.0, Double(writtenTotal) / Double(totalBytes))
                    : Double(index + 1) / Double(targetEntries.count)
                onProgress(frac)
            }
        }

        onProgress?(1.0)
        return writtenURLs.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func verifyChecksum(_ header: [UInt8]) -> Bool {
        guard header.count >= 512 else { return false }
        let storedStr = readCString(header, offset: 148, length: 8)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        guard let stored = Int(storedStr, radix: 8) else { return false }

        var unsignedSum = 0
        var signedSum = 0
        for i in 0..<512 {
            let b: UInt8 = (i >= 148 && i < 156) ? 0x20 : header[i]
            unsignedSum += Int(b)
            signedSum += Int(Int8(bitPattern: b))
        }
        return stored == unsignedSum || stored == signedSum
    }

    private static func parseTARSize(_ header: [UInt8], offset: Int, length: Int) -> UInt64 {
        guard offset + length <= header.count else { return 0 }
        // GNU base-256 binary extension when MSB is set
        if (header[offset] & 0x80) != 0 {
            var val: UInt64 = UInt64(header[offset] & 0x7F)
            for i in 1..<length {
                val = (val << 8) | UInt64(header[offset + i])
            }
            return val
        }
        let s = readCString(header, offset: offset, length: length)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        return UInt64(s, radix: 8) ?? 0
    }

    /// Parses UTF-8 byte-length-prefixed PAX extended records (`<len> <key>=<value>\n`).
    private static func parsePAXAttributes(_ data: Data) -> [String: String] {
        var result: [String: String] = [:]
        let bytes = [UInt8](data)
        var pos = 0
        let count = bytes.count

        while pos < count {
            var spacePos = pos
            while spacePos < count && bytes[spacePos] != 0x20 && bytes[spacePos] != 0x0A {
                spacePos += 1
            }
            guard spacePos < count, bytes[spacePos] == 0x20 else { break }
            let lenStr = String(bytes: bytes[pos..<spacePos], encoding: .ascii) ?? ""
            guard let recordLen = Int(lenStr), recordLen > (spacePos - pos + 1), pos + recordLen <= count else {
                break
            }
            let bodyStart = spacePos + 1
            var bodyEnd = pos + recordLen
            if bodyEnd > bodyStart && bytes[bodyEnd - 1] == 0x0A {
                bodyEnd -= 1
            }
            if let eqIdx = bytes[bodyStart..<bodyEnd].firstIndex(of: 0x3D) { // '='
                let key = String(bytes: bytes[bodyStart..<eqIdx], encoding: .utf8) ?? ""
                let val = String(bytes: bytes[(eqIdx + 1)..<bodyEnd], encoding: .utf8) ?? ""
                if !key.isEmpty {
                    result[key] = val
                }
            }
            pos += recordLen
        }
        return result
    }

    private static func readCString(_ bytes: [UInt8], offset: Int, length: Int) -> String {
        guard offset >= 0, offset + length <= bytes.count else { return "" }
        let sub = bytes[offset..<(offset + length)].prefix(while: { $0 != 0 })
        return String(bytes: sub, encoding: .utf8)
            ?? String(bytes: sub, encoding: .isoLatin1)
            ?? ""
    }
}

// MARK: - 2B. Pure-Swift 7-Zip (.cb7 / .7z) Parser & Decompressor (Copy / LZMA / LZMA2 / Deflate / Delta)

private enum SevenZipArchiveEngine {
    private static let signature: [UInt8] = [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]
    private static let maxFolderUnpackBytes: UInt64 = 512 * 1024 * 1024

    // 7z Property IDs
    private enum NID {
        static let end: UInt8 = 0x00
        static let header: UInt8 = 0x01
        static let archiveProperties: UInt8 = 0x02
        static let additionalStreamsInfo: UInt8 = 0x03
        static let mainStreamsInfo: UInt8 = 0x04
        static let filesInfo: UInt8 = 0x05
        static let packInfo: UInt8 = 0x06
        static let unpackInfo: UInt8 = 0x07
        static let subStreamsInfo: UInt8 = 0x08
        static let size: UInt8 = 0x09
        static let crc: UInt8 = 0x0A
        static let folder: UInt8 = 0x0B
        static let codersUnpackSize: UInt8 = 0x0C
        static let numUnpackStream: UInt8 = 0x0D
        static let emptyStream: UInt8 = 0x0E
        static let emptyFile: UInt8 = 0x0F
        static let anti: UInt8 = 0x10
        static let name: UInt8 = 0x11
        static let winAttributes: UInt8 = 0x15
        static let encodedHeader: UInt8 = 0x17
    }

    private struct Coder {
        let codecID: [UInt8]
        let numInStreams: Int
        let numOutStreams: Int
        let properties: [UInt8]

        var displayName: String {
            switch codecID {
            case [0x00]: return "Copy"
            case [0x03]: return "Delta"
            case [0x21]: return "LZMA2"
            case [0x03, 0x01, 0x01]: return "LZMA"
            case [0x04, 0x01, 0x08]: return "Deflate"
            case [0x04, 0x02, 0x02]: return "BZip2"
            case [0x03, 0x04, 0x01]: return "PPMd"
            case [0x06, 0xF1, 0x07, 0x01]: return "7zAES"
            case [0x03, 0x03, 0x01, 0x03]: return "BCJ-x86"
            case [0x03, 0x03, 0x01, 0x1B]: return "BCJ2"
            default:
                return "7z(\(codecID.map { String(format: "%02X", $0) }.joined()))"
            }
        }

        var isEncryption: Bool {
            codecID == [0x06, 0xF1, 0x07, 0x01]
        }
    }

    private struct Folder {
        var coders: [Coder] = []
        var bindPairs: [(inIndex: Int, outIndex: Int)] = []
        var packedStreamIndices: [Int] = []
        var unpackSizes: [UInt64] = []
        var hasCRC: Bool = false

        var totalInStreams: Int { coders.reduce(0) { $0 + $1.numInStreams } }
        var totalOutStreams: Int { coders.reduce(0) { $0 + $1.numOutStreams } }

        var finalUnpackSize: UInt64 {
            let boundOuts = Set(bindPairs.map(\.outIndex))
            for idx in 0..<unpackSizes.count where !boundOuts.contains(idx) {
                return unpackSizes[idx]
            }
            return unpackSizes.last ?? 0
        }

        var compressionLabel: String {
            coders.map(\.displayName).joined(separator: "+")
        }

        var isEncrypted: Bool {
            coders.contains(where: \.isEncryption)
        }
    }

    private struct StreamsInfo {
        var packPos: UInt64 = 0
        var packSizes: [UInt64] = []
        var folders: [Folder] = []
        var subStreamCounts: [Int] = []
        var subStreamSizes: [UInt64] = []
    }

    private struct ParsedFileRecord {
        var name: String
        var size: UInt64
        var isDirectory: Bool
        var isEmptyStream: Bool
        var isAnti: Bool
        var folderIndex: Int?
        var subStreamOffsetInFolder: UInt64
        var compressionLabel: String
        var isEncrypted: Bool
        var packOffset: UInt64
        var packSize: UInt64
    }

    private struct ParsedArchive {
        var streams: StreamsInfo
        var files: [ParsedFileRecord]
    }

    static func listEntries(at url: URL) throws -> [ExtendedArchiveEntry] {
        let parsed = try parseArchive(at: url)
        return parsed.files.filter { !$0.isAnti }.map { f in
            ExtendedArchiveEntry(
                name: f.name,
                size: f.size,
                isDirectory: f.isDirectory,
                compressionMethod: f.compressionLabel,
                offset: f.packOffset,
                compressedSize: f.packSize,
                isEncrypted: f.isEncrypted
            )
        }
    }

    static func extract(
        at url: URL,
        to destination: URL,
        imagesOnly: Bool,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> [URL] {
        let parsed = try parseArchive(at: url)
        let targets = parsed.files.filter { file in
            guard !file.isAnti && !file.isDirectory else { return false }
            let entry = ExtendedArchiveEntry(
                name: file.name,
                size: file.size,
                isDirectory: false,
                compressionMethod: file.compressionLabel,
                offset: file.packOffset,
                compressedSize: file.packSize,
                isEncrypted: file.isEncrypted
            )
            if entry.isSystemJunk { return false }
            return imagesOnly ? entry.isImage : true
        }
        guard !targets.isEmpty else {
            throw ExtendedFormatError.emptyArchive
        }

        if targets.contains(where: \.isEncrypted) {
            throw ExtendedFormatError.encryptedArchive(
                "Tệp 7-Zip/CB7 có đặt mật khẩu (7zAES). Hiện chưa hỗ trợ giải nén tệp mã hóa."
            )
        }

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let canonicalDest = destination.standardizedFileURL.resolvingSymlinksInPath()

        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }

        // Group target files by folderIndex so each solid folder is decoded only once
        var filesByFolder: [Int: [ParsedFileRecord]] = [:]
        var emptyFiles: [ParsedFileRecord] = []
        for file in targets {
            if let fIdx = file.folderIndex {
                filesByFolder[fIdx, default: []].append(file)
            } else {
                emptyFiles.append(file)
            }
        }

        // Precompute packed stream absolute offsets for each folder
        var folderPackOffsets: [Int: (offset: UInt64, size: UInt64)] = [:]
        var packCursor: UInt64 = 32 + parsed.streams.packPos
        var packStreamIdx = 0
        for (fIdx, folder) in parsed.streams.folders.enumerated() {
            let numPacked = max(1, folder.totalInStreams - folder.bindPairs.count)
            let startOff = packCursor
            var sumSize: UInt64 = 0
            for _ in 0..<numPacked {
                if packStreamIdx < parsed.streams.packSizes.count {
                    sumSize += parsed.streams.packSizes[packStreamIdx]
                    packCursor += parsed.streams.packSizes[packStreamIdx]
                }
                packStreamIdx += 1
            }
            folderPackOffsets[fIdx] = (startOff, sumSize)
        }

        let totalExpectedFiles = targets.count
        var completedFiles = 0
        var extractedURLs: [URL] = []
        extractedURLs.reserveCapacity(totalExpectedFiles)

        // Write 0-byte empty files
        for empty in emptyFiles {
            let destURL = try ExtendedComicArchiveEngine.safeDestinationURL(for: empty.name, inside: canonicalDest)
            try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: destURL, options: .atomic)
            extractedURLs.append(destURL)
            completedFiles += 1
            onProgress?(Double(completedFiles) / Double(totalExpectedFiles))
        }

        // Decode needed folders in order
        for fIdx in filesByFolder.keys.sorted() {
            guard parsed.streams.folders.indices.contains(fIdx),
                  let packInfo = folderPackOffsets[fIdx],
                  let folderFiles = filesByFolder[fIdx] else { continue }
            let folder = parsed.streams.folders[fIdx]
            let unpacked = try decodeFolder(folder, packOffset: packInfo.offset, packSize: packInfo.size, fileHandle: fh)

            for file in folderFiles {
                let destURL = try ExtendedComicArchiveEngine.safeDestinationURL(for: file.name, inside: canonicalDest)
                try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)

                let start = Int(file.subStreamOffsetInFolder)
                let len = Int(file.size)
                guard start >= 0, len >= 0, start + len <= unpacked.count else {
                    throw ExtendedFormatError.corruptedData("Phạm vi tệp '\(file.name)' vượt quá kích thước khối giải nén 7z.")
                }
                let slice = unpacked.subdata(in: (unpacked.startIndex + start)..<(unpacked.startIndex + start + len))
                try slice.write(to: destURL, options: .atomic)
                extractedURLs.append(destURL)
                completedFiles += 1
                onProgress?(Double(completedFiles) / Double(totalExpectedFiles))
            }
        }

        onProgress?(1.0)
        return extractedURLs.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    // MARK: Header Parsing

    private static func parseArchive(at url: URL) throws -> ParsedArchive {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        let fileSize = try fh.seekToEnd()
        guard fileSize >= 32 else {
            throw ExtendedFormatError.invalidHeader("Tệp 7-Zip nhỏ hơn phần đầu 32 byte.")
        }

        try fh.seek(toOffset: 0)
        guard let startHeader = try fh.read(upToCount: 32), startHeader.count == 32 else {
            throw ExtendedFormatError.unreadableArchive(url.lastPathComponent)
        }
        let sigBytes = [UInt8](startHeader.prefix(6))
        guard sigBytes == signature else {
            throw ExtendedFormatError.invalidHeader("Chữ ký tệp 7-Zip không khớp.")
        }

        let nextHeaderOffset = BinaryIO.readLEUInt64(startHeader, at: 12)
        let nextHeaderSize = BinaryIO.readLEUInt64(startHeader, at: 20)
        let (absHeaderOffset, offOverflow) = UInt64(32).addingReportingOverflow(nextHeaderOffset)
        let (absHeaderEnd, endOverflow) = absHeaderOffset.addingReportingOverflow(nextHeaderSize)
        guard !offOverflow, !endOverflow,
              absHeaderEnd <= fileSize,
              nextHeaderSize <= 128 * 1024 * 1024 else {
            throw ExtendedFormatError.invalidHeader("NextHeader của tệp 7-Zip bị hỏng hoặc nằm ngoài phạm vi tệp.")
        }

        try fh.seek(toOffset: absHeaderOffset)
        guard let rawNextHeader = try fh.read(upToCount: Int(nextHeaderSize)),
              rawNextHeader.count == Int(nextHeaderSize) else {
            throw ExtendedFormatError.corruptedData("Không thể đọc NextHeader 7-Zip.")
        }

        var reader = ByteReader(rawNextHeader)
        let topID = try reader.readByte()

        if topID == NID.encodedHeader {
            let encodedStreams = try parseStreamsInfo(&reader)
            guard let headerFolder = encodedStreams.folders.first else {
                throw ExtendedFormatError.invalidHeader("EncodedHeader 7-Zip không chứa khối giải nén.")
            }
            if headerFolder.isEncrypted {
                throw ExtendedFormatError.encryptedArchive(
                    "Tiêu đề tệp 7-Zip/CB7 được mã hóa bằng mật khẩu (7zAES). Hiện chưa hỗ trợ kho nén mã hóa."
                )
            }
            let packOffset = 32 + encodedStreams.packPos
            let packSize = encodedStreams.packSizes.first ?? 0
            let decodedHeaderData = try decodeFolder(headerFolder, packOffset: packOffset, packSize: packSize, fileHandle: fh)
            var decodedReader = ByteReader(decodedHeaderData)
            let decodedTop = try decodedReader.readByte()
            guard decodedTop == NID.header else {
                throw ExtendedFormatError.invalidHeader("Header 7-Zip sau giải mã không hợp lệ (ID \(decodedTop)).")
            }
            return try parseHeaderBody(&decodedReader)
        } else if topID == NID.header {
            return try parseHeaderBody(&reader)
        } else {
            throw ExtendedFormatError.invalidHeader("Mã đầu mục 7-Zip không xác định (\(topID)).")
        }
    }

    private static func parseHeaderBody(_ reader: inout ByteReader) throws -> ParsedArchive {
        var streams = StreamsInfo()
        var files: [ParsedFileRecord] = []

        while reader.hasMore {
            let nid = try reader.readByte()
            if nid == NID.end { break }
            switch nid {
            case NID.archiveProperties:
                while reader.hasMore {
                    let propID = try reader.readByte()
                    if propID == NID.end { break }
                    let propSize = try reader.read7zInt(max: 64 * 1024 * 1024)
                    try reader.skip(propSize)
                }
            case NID.additionalStreamsInfo:
                _ = try parseStreamsInfo(&reader)
            case NID.mainStreamsInfo:
                streams = try parseStreamsInfo(&reader)
            case NID.filesInfo:
                files = try parseFilesInfo(&reader, streams: streams)
            default:
                throw ExtendedFormatError.invalidHeader("Trường Header 7-Zip không xác định (\(nid)).")
            }
        }
        return ParsedArchive(streams: streams, files: files)
    }

    private static func parseStreamsInfo(_ reader: inout ByteReader) throws -> StreamsInfo {
        var info = StreamsInfo()
        while reader.hasMore {
            let nid = try reader.readByte()
            if nid == NID.end { break }
            switch nid {
            case NID.packInfo:
                info.packPos = try reader.read7zUInt64()
                let numPack = try reader.read7zInt(max: 100_000)
                while reader.hasMore {
                    let pid = try reader.readByte()
                    if pid == NID.end { break }
                    switch pid {
                    case NID.size:
                        info.packSizes = []
                        info.packSizes.reserveCapacity(numPack)
                        for _ in 0..<numPack {
                            info.packSizes.append(try reader.read7zUInt64())
                        }
                    case NID.crc:
                        try skipDigests(&reader, count: numPack)
                    default:
                        throw ExtendedFormatError.invalidHeader("Thuộc tính PackInfo 7z không hỗ trợ (\(pid)).")
                    }
                }

            case NID.unpackInfo:
                while reader.hasMore {
                    let uid = try reader.readByte()
                    if uid == NID.end { break }
                    switch uid {
                    case NID.folder:
                        let numFolders = try reader.read7zInt(max: 100_000)
                        let external = try reader.readByte()
                        guard external == 0 else {
                            throw ExtendedFormatError.unsupportedFormat("7z External Folder Stream chưa được hỗ trợ.")
                        }
                        var parsedFolders: [Folder] = []
                        parsedFolders.reserveCapacity(numFolders)
                        for _ in 0..<numFolders {
                            parsedFolders.append(try parseFolder(&reader))
                        }
                        info.folders = parsedFolders

                    case NID.codersUnpackSize:
                        for fIdx in 0..<info.folders.count {
                            let totalOut = info.folders[fIdx].totalOutStreams
                            var sizes: [UInt64] = []
                            sizes.reserveCapacity(totalOut)
                            for _ in 0..<totalOut {
                                sizes.append(try reader.read7zUInt64())
                            }
                            info.folders[fIdx].unpackSizes = sizes
                        }

                    case NID.crc:
                        let definedFlags = try readDefinedBits(&reader, count: info.folders.count)
                        for (idx, has) in definedFlags.enumerated() where has {
                            if idx < info.folders.count {
                                info.folders[idx].hasCRC = true
                            }
                            try reader.skip(4)
                        }

                    default:
                        throw ExtendedFormatError.invalidHeader("Thuộc tính UnPackInfo 7z không xác định (\(uid)).")
                    }
                }

            case NID.subStreamsInfo:
                var counts = [Int](repeating: 1, count: info.folders.count)
                var sizes: [UInt64] = []
                var hasExplicitSizes = false

                while reader.hasMore {
                    let sid = try reader.readByte()
                    if sid == NID.end { break }
                    switch sid {
                    case NID.numUnpackStream:
                        counts = []
                        counts.reserveCapacity(info.folders.count)
                        for _ in 0..<info.folders.count {
                            counts.append(try reader.read7zInt(max: 100_000))
                        }
                    case NID.size:
                        hasExplicitSizes = true
                        sizes = []
                        for (fIdx, count) in counts.enumerated() {
                            guard count > 0 else { continue }
                            var sum: UInt64 = 0
                            for _ in 0..<(count - 1) {
                                let sz = try reader.read7zUInt64()
                                sizes.append(sz)
                                sum = sum &+ sz
                            }
                            let folderTotal = info.folders[fIdx].finalUnpackSize
                            let lastSize = folderTotal >= sum ? (folderTotal - sum) : 0
                            sizes.append(lastSize)
                        }
                    case NID.crc:
                        var numDigests = 0
                        for (fIdx, count) in counts.enumerated() {
                            let alreadyHasFolderCRC = (count == 1 && info.folders[fIdx].hasCRC)
                            if !alreadyHasFolderCRC {
                                numDigests += count
                            }
                        }
                        try skipDigests(&reader, count: numDigests)
                    default:
                        throw ExtendedFormatError.invalidHeader("Thuộc tính SubStreamsInfo 7z không xác định (\(sid)).")
                    }
                }

                info.subStreamCounts = counts
                if hasExplicitSizes {
                    info.subStreamSizes = sizes
                } else {
                    info.subStreamSizes = info.folders.enumerated().flatMap { fIdx, folder -> [UInt64] in
                        let c = fIdx < counts.count ? counts[fIdx] : 1
                        return c == 1 ? [folder.finalUnpackSize] : [UInt64](repeating: 0, count: c)
                    }
                }

            default:
                throw ExtendedFormatError.invalidHeader("Trường StreamsInfo 7z không xác định (\(nid)).")
            }
        }

        // Default substreams if SubStreamsInfo was omitted
        if info.subStreamCounts.isEmpty && !info.folders.isEmpty {
            info.subStreamCounts = [Int](repeating: 1, count: info.folders.count)
            info.subStreamSizes = info.folders.map(\.finalUnpackSize)
        }
        return info
    }

    private static func parseFolder(_ reader: inout ByteReader) throws -> Folder {
        let numCoders = try reader.read7zInt(max: 32)
        guard numCoders > 0 else {
            throw ExtendedFormatError.invalidHeader("Số lượng coder trong Folder 7z không hợp lệ (\(numCoders)).")
        }
        var folder = Folder()
        for _ in 0..<numCoders {
            let flags = try reader.readByte()
            let idSize = Int(flags & 0x0F)
            let isComplex = (flags & 0x10) != 0
            let hasAttributes = (flags & 0x20) != 0
            let codecID = try reader.readBytes(idSize)
            let numIn = isComplex ? try reader.read7zInt(max: 64) : 1
            let numOut = isComplex ? try reader.read7zInt(max: 64) : 1
            var props: [UInt8] = []
            if hasAttributes {
                let propSize = try reader.read7zInt(max: 1024 * 1024)
                props = try reader.readBytes(propSize)
            }
            folder.coders.append(Coder(
                codecID: codecID,
                numInStreams: numIn,
                numOutStreams: numOut,
                properties: props
            ))
        }

        let numBindPairs = max(0, folder.totalOutStreams - 1)
        for _ in 0..<numBindPairs {
            let inIdx = try reader.read7zInt(max: 256)
            let outIdx = try reader.read7zInt(max: 256)
            folder.bindPairs.append((inIdx, outIdx))
        }

        let numPackedStreams = max(0, folder.totalInStreams - numBindPairs)
        if numPackedStreams == 1 {
            let boundIns = Set(folder.bindPairs.map(\.inIndex))
            let unbound = (0..<folder.totalInStreams).first(where: { !boundIns.contains($0) }) ?? 0
            folder.packedStreamIndices = [unbound]
        } else if numPackedStreams > 1 {
            for _ in 0..<numPackedStreams {
                folder.packedStreamIndices.append(try reader.read7zInt(max: 256))
            }
        }
        return folder
    }

    private static func parseFilesInfo(_ reader: inout ByteReader, streams: StreamsInfo) throws -> [ParsedFileRecord] {
        let numFiles = try reader.read7zInt(max: 50_000)

        var names = [String](repeating: "", count: numFiles)
        var emptyStreams = [Bool](repeating: false, count: numFiles)
        var emptyFiles: [Bool] = []
        var antiFiles: [Bool] = []
        var winAttrs = [UInt32](repeating: 0, count: numFiles)

        while reader.hasMore {
            let propType = try reader.readByte()
            if propType == NID.end { break }
            let propSize = try reader.read7zInt(max: 64 * 1024 * 1024)
            let propEnd = reader.cursor + propSize
            guard propEnd <= reader.count else {
                throw ExtendedFormatError.corruptedData("Thuộc tính FilesInfo 7z vượt quá kích thước header.")
            }

            switch propType {
            case NID.emptyStream:
                emptyStreams = try reader.readBitVector(count: numFiles)
            case NID.emptyFile:
                let emptyCount = emptyStreams.filter { $0 }.count
                emptyFiles = try reader.readBitVector(count: emptyCount)
            case NID.anti:
                let emptyCount = emptyStreams.filter { $0 }.count
                antiFiles = try reader.readBitVector(count: emptyCount)
            case NID.name:
                let external = try reader.readByte()
                if external == 0 {
                    for i in 0..<numFiles {
                        var units: [UInt16] = []
                        while reader.cursor + 2 <= propEnd {
                            let lo = UInt16(try reader.readByte())
                            let hi = UInt16(try reader.readByte())
                            let u = lo | (hi << 8)
                            if u == 0 { break }
                            units.append(u)
                        }
                        names[i] = String(decoding: units, as: UTF16.self)
                            .replacingOccurrences(of: "\\", with: "/")
                            .precomposedStringWithCanonicalMapping
                    }
                }
            case NID.winAttributes:
                let defined = try readDefinedBits(&reader, count: numFiles)
                let external = try reader.readByte()
                if external == 0 {
                    for i in 0..<numFiles where defined[i] {
                        guard reader.cursor + 4 <= propEnd else { break }
                        let b = try reader.readBytes(4)
                        winAttrs[i] = UInt32(b[0]) | (UInt32(b[1]) << 8) | (UInt32(b[2]) << 16) | (UInt32(b[3]) << 24)
                    }
                }
            default:
                break
            }
            reader.cursor = propEnd
        }

        // Map non-empty-stream files sequentially to folder substreams
        struct SubStreamLocator {
            let folderIndex: Int
            let offsetInFolder: UInt64
            let size: UInt64
            let compressionLabel: String
            let isEncrypted: Bool
            let packOffset: UInt64
            let packSize: UInt64
        }

        var locators: [SubStreamLocator] = []
        var subIdx = 0
        var packCursor = 32 + streams.packPos
        var packStreamIdx = 0

        for (fIdx, folder) in streams.folders.enumerated() {
            let numPacked = max(1, folder.totalInStreams - folder.bindPairs.count)
            let folderPackStart = packCursor
            var folderPackSize: UInt64 = 0
            for _ in 0..<numPacked {
                if packStreamIdx < streams.packSizes.count {
                    folderPackSize += streams.packSizes[packStreamIdx]
                    packCursor += streams.packSizes[packStreamIdx]
                }
                packStreamIdx += 1
            }

            let count = fIdx < streams.subStreamCounts.count ? streams.subStreamCounts[fIdx] : 1
            var inFolderOffset: UInt64 = 0
            for _ in 0..<count {
                let sz = subIdx < streams.subStreamSizes.count ? streams.subStreamSizes[subIdx] : 0
                locators.append(SubStreamLocator(
                    folderIndex: fIdx,
                    offsetInFolder: inFolderOffset,
                    size: sz,
                    compressionLabel: folder.compressionLabel,
                    isEncrypted: folder.isEncrypted,
                    packOffset: folderPackStart,
                    packSize: folderPackSize
                ))
                inFolderOffset += sz
                subIdx += 1
            }
        }

        var records: [ParsedFileRecord] = []
        records.reserveCapacity(numFiles)
        var emptyCursor = 0
        var streamCursor = 0

        for i in 0..<numFiles {
            let isEmpty = emptyStreams[i]
            let isEmptyFile = isEmpty && emptyCursor < emptyFiles.count ? emptyFiles[emptyCursor] : false
            let isAnti = isEmpty && emptyCursor < antiFiles.count ? antiFiles[emptyCursor] : false
            if isEmpty { emptyCursor += 1 }

            let isDir = (isEmpty && !isEmptyFile) || ((winAttrs[i] & 0x10) != 0) || names[i].hasSuffix("/")
            if isEmpty {
                records.append(ParsedFileRecord(
                    name: names[i],
                    size: 0,
                    isDirectory: isDir,
                    isEmptyStream: true,
                    isAnti: isAnti,
                    folderIndex: nil,
                    subStreamOffsetInFolder: 0,
                    compressionLabel: "Copy",
                    isEncrypted: false,
                    packOffset: 0,
                    packSize: 0
                ))
            } else if streamCursor < locators.count {
                let loc = locators[streamCursor]
                streamCursor += 1
                records.append(ParsedFileRecord(
                    name: names[i],
                    size: loc.size,
                    isDirectory: isDir,
                    isEmptyStream: false,
                    isAnti: false,
                    folderIndex: loc.folderIndex,
                    subStreamOffsetInFolder: loc.offsetInFolder,
                    compressionLabel: loc.compressionLabel,
                    isEncrypted: loc.isEncrypted,
                    packOffset: loc.packOffset,
                    packSize: loc.packSize
                ))
            }
        }
        return records
    }

    // MARK: Folder Decoding Pipeline

    private static func decodeFolder(
        _ folder: Folder,
        packOffset: UInt64,
        packSize: UInt64,
        fileHandle: FileHandle
    ) throws -> Data {
        if folder.isEncrypted {
            throw ExtendedFormatError.encryptedArchive(
                "Khối dữ liệu 7-Zip/CB7 được mã hóa (7zAES). Hiện chưa hỗ trợ giải nén tệp mã hóa."
            )
        }
        guard folder.packedStreamIndices.count <= 1 else {
            throw ExtendedFormatError.unsupportedCompression(
                "Bộ lọc đa luồng 7-Zip (\(folder.compressionLabel)) chưa được hỗ trợ."
            )
        }
        guard folder.finalUnpackSize <= maxFolderUnpackBytes,
              packSize <= maxFolderUnpackBytes else {
            throw ExtendedFormatError.corruptedData("Khối dữ liệu 7-Zip vượt quá giới hạn bộ nhớ giải nén an toàn (512 MB).")
        }

        try fileHandle.seek(toOffset: packOffset)
        let packedData = packSize > 0 ? (try fileHandle.read(upToCount: Int(packSize)) ?? Data()) : Data()

        // Order coders from input stream to final unbound output stream using bindPairs
        var orderedCoderIndices: [Int] = []
        if folder.coders.count == 1 {
            orderedCoderIndices = [0]
        } else {
            // Walk chain from the single packed input stream index
            var currentIn = folder.packedStreamIndices.first ?? 0
            var visited = Set<Int>()
            while orderedCoderIndices.count < folder.coders.count {
                guard let coderIdx = coderIndex(forInStream: currentIn, in: folder),
                      visited.insert(coderIdx).inserted else { break }
                orderedCoderIndices.append(coderIdx)
                let outIdx = outStreamIndex(forCoder: coderIdx, in: folder)
                if let nextPair = folder.bindPairs.first(where: { $0.outIndex == outIdx }) {
                    currentIn = nextPair.inIndex
                } else {
                    break
                }
            }
            if orderedCoderIndices.count != folder.coders.count {
                throw ExtendedFormatError.unsupportedCompression(
                    "Chuỗi giải nén 7-Zip (\(folder.compressionLabel)) có cấu trúc phức hợp chưa hỗ trợ."
                )
            }
        }

        var currentData = packedData
        for coderIdx in orderedCoderIndices {
            let coder = folder.coders[coderIdx]
            let outIdx = outStreamIndex(forCoder: coderIdx, in: folder)
            let expectedSize = outIdx < folder.unpackSizes.count ? Int(folder.unpackSizes[outIdx]) : Int(folder.finalUnpackSize)
            currentData = try applyCoder(coder, input: currentData, expectedUnpackSize: expectedSize)
        }
        return currentData
    }

    private static func coderIndex(forInStream streamIdx: Int, in folder: Folder) -> Int? {
        var cursor = 0
        for (i, c) in folder.coders.enumerated() {
            if streamIdx >= cursor && streamIdx < cursor + c.numInStreams {
                return i
            }
            cursor += c.numInStreams
        }
        return nil
    }

    private static func outStreamIndex(forCoder coderIdx: Int, in folder: Folder) -> Int {
        var cursor = 0
        for i in 0..<coderIdx {
            cursor += folder.coders[i].numOutStreams
        }
        return cursor
    }

    private static func applyCoder(_ coder: Coder, input: Data, expectedUnpackSize: Int) throws -> Data {
        switch coder.codecID {
        case [0x00]: // Copy
            return input

        case [0x04, 0x01, 0x08]: // Raw Deflate via Apple Compression
            if input.isEmpty { return Data() }
            return try ZIPStreamArchive.inflateRawDeflate(input, expectedSize: max(expectedUnpackSize, input.count * 2))

        case [0x03, 0x01, 0x01]: // LZMA (LZMA1)
            return try PureSwiftLZMADecoder.decodeLZMA1(
                input: input,
                properties: coder.properties,
                unpackedSize: expectedUnpackSize
            )

        case [0x21]: // LZMA2
            return try PureSwiftLZMADecoder.decodeLZMA2(
                input: input,
                properties: coder.properties,
                unpackedSize: expectedUnpackSize
            )

        case [0x03]: // Delta filter
            let delta = Int(coder.properties.first ?? 0) + 1
            var out = [UInt8](input)
            if delta > 0 && out.count > delta {
                for i in delta..<out.count {
                    out[i] = out[i] &+ out[i - delta]
                }
            }
            return Data(out)

        case [0x06, 0xF1, 0x07, 0x01]:
            throw ExtendedFormatError.encryptedArchive(
                "Tệp 7-Zip/CB7 được mã hóa bằng mật khẩu (7zAES). Hiện chưa hỗ trợ kho nén mã hóa."
            )

        default:
            throw ExtendedFormatError.unsupportedCompression(
                "Bộ nén/lọc 7-Zip '\(coder.displayName)' chưa được hỗ trợ giải nén ngoại tuyến. Hãy nén lại bằng LZMA/LZMA2/Deflate/Store."
            )
        }
    }

    private static func readDefinedBits(_ reader: inout ByteReader, count: Int) throws -> [Bool] {
        let allAreDefined = try reader.readByte()
        if allAreDefined != 0 {
            return [Bool](repeating: true, count: count)
        }
        return try reader.readBitVector(count: count)
    }

    private static func skipDigests(_ reader: inout ByteReader, count: Int) throws {
        let defined = try readDefinedBits(&reader, count: count)
        let definedCount = defined.filter { $0 }.count
        try reader.skip(definedCount * 4)
    }

    private struct ByteReader {
        private let bytes: [UInt8]
        var cursor: Int = 0
        var count: Int { bytes.count }
        var hasMore: Bool { cursor < bytes.count }

        init(_ data: Data) {
            self.bytes = [UInt8](data)
        }

        mutating func readByte() throws -> UInt8 {
            guard cursor < bytes.count else {
                throw ExtendedFormatError.corruptedData("Đọc vượt quá cuối vùng dữ liệu 7-Zip.")
            }
            let b = bytes[cursor]
            cursor += 1
            return b
        }

        mutating func readBytes(_ n: Int) throws -> [UInt8] {
            guard n >= 0, cursor + n <= bytes.count else {
                throw ExtendedFormatError.corruptedData("Đọc khối \(n) byte vượt quá vùng dữ liệu 7-Zip.")
            }
            let slice = Array(bytes[cursor..<(cursor + n)])
            cursor += n
            return slice
        }

        mutating func skip(_ n: Int) throws {
            guard n >= 0, cursor + n <= bytes.count else {
                throw ExtendedFormatError.corruptedData("Nhảy qua \(n) byte vượt quá vùng dữ liệu 7-Zip.")
            }
            cursor += n
        }

        mutating func read7zUInt64() throws -> UInt64 {
            let first = try readByte()
            var mask: UInt8 = 0x80
            var value: UInt64 = 0
            for i in 0..<8 {
                if (first & mask) == 0 {
                    let high = UInt64(first & (mask &- 1))
                    value |= high << (8 * i)
                    return value
                }
                let next = try readByte()
                value |= UInt64(next) << (8 * i)
                mask >>= 1
            }
            return value
        }

        mutating func read7zInt(max limit: Int) throws -> Int {
            let raw = try read7zUInt64()
            guard raw <= UInt64(limit) else {
                throw ExtendedFormatError.invalidHeader("Giá trị độ dài trong 7-Zip vượt ngưỡng an toàn.")
            }
            return Int(raw)
        }

        mutating func readBitVector(count: Int) throws -> [Bool] {
            var bits: [Bool] = []
            bits.reserveCapacity(count)
            var currentByte: UInt8 = 0
            var mask: UInt8 = 0
            for _ in 0..<count {
                if mask == 0 {
                    currentByte = try readByte()
                    mask = 0x80
                }
                bits.append((currentByte & mask) != 0)
                mask >>= 1
            }
            return bits
        }
    }
}

// MARK: - Pure-Swift LZMA1 & LZMA2 Range Decoder (for 7-Zip / .cb7)

private enum PureSwiftLZMADecoder {
    private static let numStates = 12
    private static let numPosStatesMax = 16
    private static let numLenToPosStates = 4
    private static let startPosModelIndex = 4
    private static let endPosModelIndex = 14
    private static let numFullDistances = 1 << 7 // 128
    private static let probInit: UInt16 = 1024
    private static let maxDictAllocation = 64 * 1024 * 1024

    static func decodeLZMA1(input: Data, properties: [UInt8], unpackedSize: Int) throws -> Data {
        guard properties.count >= 5 else {
            throw ExtendedFormatError.invalidHeader("Thuộc tính LZMA (5 byte) không hợp lệ.")
        }
        guard unpackedSize >= 0 else {
            throw ExtendedFormatError.corruptedData("Kích thước giải nén LZMA âm.")
        }
        if unpackedSize == 0 { return Data() }

        let propByte = properties[0]
        let rawDict = UInt32(properties[1])
            | (UInt32(properties[2]) << 8)
            | (UInt32(properties[3]) << 16)
            | (UInt32(properties[4]) << 24)
        let dictSize = min(max(Int(rawDict), 4096), min(max(unpackedSize, 4096), maxDictAllocation))

        let core = try LZMA1Core(propByte: propByte, dictSize: dictSize)
        var out: [UInt8] = []
        out.reserveCapacity(min(unpackedSize, 32 * 1024 * 1024))
        try core.decodeChunk(input: [UInt8](input), targetBytes: unpackedSize, output: &out)
        return Data(out)
    }

    static func decodeLZMA2(input: Data, properties: [UInt8], unpackedSize: Int) throws -> Data {
        guard let prop = properties.first, prop <= 40 else {
            throw ExtendedFormatError.invalidHeader("Thuộc tính LZMA2 không hợp lệ.")
        }
        if unpackedSize == 0 { return Data() }

        let rawDict: Int
        if prop == 40 {
            rawDict = maxDictAllocation
        } else {
            let base = 2 | Int(prop & 1)
            let shift = Int(prop / 2) + 11
            rawDict = shift < 30 ? (base << shift) : maxDictAllocation
        }
        let dictSize = min(max(rawDict, 4096), maxDictAllocation)

        let src = [UInt8](input)
        var pos = 0
        var out: [UInt8] = []
        out.reserveCapacity(min(max(unpackedSize, 4096), 32 * 1024 * 1024))

        var core: LZMA1Core?
        var dict = RingDictionary(size: dictSize)

        while pos < src.count {
            let ctrl = src[pos]
            pos += 1

            if ctrl == 0x00 {
                break // End of LZMA2 stream
            } else if ctrl == 0x01 || ctrl == 0x02 {
                // Uncompressed chunk
                if ctrl == 0x01 {
                    dict.reset()
                }
                guard pos + 2 <= src.count else {
                    throw ExtendedFormatError.corruptedData("Khối dữ liệu thô LZMA2 bị cắt cụt.")
                }
                let uLen = ((Int(src[pos]) << 8) | Int(src[pos + 1])) + 1
                pos += 2
                guard pos + uLen <= src.count else {
                    throw ExtendedFormatError.corruptedData("Nội dung khối thô LZMA2 bị thiếu byte.")
                }
                for i in 0..<uLen {
                    let b = src[pos + i]
                    dict.put(b)
                    out.append(b)
                }
                pos += uLen
            } else if ctrl >= 0x80 {
                // LZMA compressed chunk
                let resetMode = (ctrl >> 5) & 0x03
                guard pos + 4 <= src.count else {
                    throw ExtendedFormatError.corruptedData("Tiêu đề khối nén LZMA2 bị cắt cụt.")
                }
                let uLen = ((Int(ctrl & 0x1F) << 16) | (Int(src[pos]) << 8) | Int(src[pos + 1])) + 1
                let cLen = ((Int(src[pos + 2]) << 8) | Int(src[pos + 3])) + 1
                pos += 4

                if resetMode == 3 {
                    dict.reset()
                }

                if resetMode >= 2 {
                    guard pos < src.count else {
                        throw ExtendedFormatError.corruptedData("Thiếu byte thuộc tính LZMA2.")
                    }
                    let newProp = src[pos]
                    pos += 1
                    core = try LZMA1Core(propByte: newProp, sharedDictionary: dict)
                } else if resetMode == 1 {
                    core?.resetState()
                }

                guard let activeCore = core else {
                    throw ExtendedFormatError.corruptedData("Khối LZMA2 thiếu khởi tạo trạng thái LZMA.")
                }
                guard pos + cLen <= src.count else {
                    throw ExtendedFormatError.corruptedData("Dữ liệu nén khối LZMA2 bị cắt cụt.")
                }
                let chunkBytes = Array(src[pos..<(pos + cLen)])
                pos += cLen
                try activeCore.decodeChunk(input: chunkBytes, targetBytes: uLen, output: &out)
            } else {
                throw ExtendedFormatError.corruptedData("Mã điều khiển khối LZMA2 không hợp lệ (\(ctrl)).")
            }

            if unpackedSize > 0 && out.count >= unpackedSize {
                break
            }
        }

        if unpackedSize > 0 && out.count > unpackedSize {
            out = Array(out.prefix(unpackedSize))
        }
        return Data(out)
    }

    private final class RingDictionary {
        private var buffer: [UInt8]
        let size: Int
        var writePos: Int = 0
        var totalWritten: Int = 0

        init(size: Int) {
            self.size = max(size, 4096)
            self.buffer = [UInt8](repeating: 0, count: self.size)
        }

        func reset() {
            writePos = 0
            totalWritten = 0
        }

        func put(_ byte: UInt8) {
            buffer[writePos] = byte
            writePos += 1
            if writePos == size { writePos = 0 }
            totalWritten += 1
        }

        func get(distance: Int) -> UInt8 {
            guard totalWritten > 0 else { return 0 }
            var idx = writePos - distance - 1
            if idx < 0 { idx += size }
            guard idx >= 0 && idx < size else { return 0 }
            return buffer[idx]
        }
    }

    private final class LenDecoder {
        var choice: UInt16 = probInit
        var choice2: UInt16 = probInit
        var lowCoder: [UInt16] = [UInt16](repeating: probInit, count: numPosStatesMax * 8)
        var midCoder: [UInt16] = [UInt16](repeating: probInit, count: numPosStatesMax * 8)
        var highCoder: [UInt16] = [UInt16](repeating: probInit, count: 256)

        func reset() {
            choice = probInit
            choice2 = probInit
            for i in 0..<lowCoder.count { lowCoder[i] = probInit }
            for i in 0..<midCoder.count { midCoder[i] = probInit }
            for i in 0..<highCoder.count { highCoder[i] = probInit }
        }

        func decode(rc: RangeDecoder, posState: Int) -> Int {
            if rc.decodeBit(&choice) == 0 {
                return rc.decodeBitTree(&lowCoder, offset: posState * 8, numBits: 3)
            }
            if rc.decodeBit(&choice2) == 0 {
                return 8 + rc.decodeBitTree(&midCoder, offset: posState * 8, numBits: 3)
            }
            return 16 + rc.decodeBitTree(&highCoder, offset: 0, numBits: 8)
        }
    }

    private final class RangeDecoder {
        private let bytes: [UInt8]
        private var pos: Int = 0
        private var range: UInt32 = 0xFFFF_FFFF
        private var code: UInt32 = 0

        init(bytes: [UInt8]) throws {
            guard bytes.count >= 5 else {
                throw ExtendedFormatError.corruptedData("Luồng RangeDecoder LZMA nhỏ hơn 5 byte.")
            }
            self.bytes = bytes
            // Byte 0 is ignored/must be 0; bytes 1..4 initialize code
            self.pos = 1
            var c: UInt32 = 0
            for _ in 0..<4 {
                c = (c << 8) | UInt32(readByte())
            }
            self.code = c
        }

        private func readByte() -> UInt8 {
            guard pos < bytes.count else { return 0 }
            let b = bytes[pos]
            pos += 1
            return b
        }

        @inline(__always)
        private func normalize() {
            if range < 0x0100_0000 {
                range <<= 8
                code = (code << 8) | UInt32(readByte())
            }
        }

        @inline(__always)
        func decodeBit(_ prob: inout UInt16) -> Int {
            let bound = (range >> 11) &* UInt32(prob)
            if code < bound {
                range = bound
                prob = prob &+ ((2048 &- prob) >> 5)
                normalize()
                return 0
            } else {
                range &-= bound
                code &-= bound
                prob = prob &- (prob >> 5)
                normalize()
                return 1
            }
        }

        func decodeDirectBits(_ count: Int) -> UInt32 {
            var res: UInt32 = 0
            for _ in 0..<count {
                range >>= 1
                res <<= 1
                if code >= range {
                    code &-= range
                    res |= 1
                }
                normalize()
            }
            return res
        }

        func decodeBitTree(_ probs: inout [UInt16], offset: Int, numBits: Int) -> Int {
            var m = 1
            for _ in 0..<numBits {
                m = (m << 1) | decodeBit(&probs[offset + m])
            }
            return m - (1 << numBits)
        }

        func decodeReverseBitTree(_ probs: inout [UInt16], offset: Int, numBits: Int) -> Int {
            var m = 1
            var symbol = 0
            for i in 0..<numBits {
                let bit = decodeBit(&probs[offset + m])
                m = (m << 1) | bit
                symbol |= (bit << i)
            }
            return symbol
        }
    }

    private final class LZMA1Core {
        private let lc: Int
        private let lpMask: Int
        private let pbMask: Int
        private let dict: RingDictionary

        private var state: Int = 0
        private var rep0: Int = 0
        private var rep1: Int = 0
        private var rep2: Int = 0
        private var rep3: Int = 0

        private var isMatch: [UInt16]
        private var isRep: [UInt16]
        private var isRepG0: [UInt16]
        private var isRepG1: [UInt16]
        private var isRepG2: [UInt16]
        private var isRep0Long: [UInt16]
        private var posSlotDecoder: [UInt16]
        private var posDecoders: [UInt16]
        private var alignDecoder: [UInt16]
        private var literalProbs: [UInt16]
        private let lenDecoder = LenDecoder()
        private let repLenDecoder = LenDecoder()

        convenience init(propByte: UInt8, dictSize: Int) throws {
            try self.init(propByte: propByte, sharedDictionary: RingDictionary(size: dictSize))
        }

        init(propByte: UInt8, sharedDictionary: RingDictionary) throws {
            guard propByte < 9 * 5 * 5 else {
                throw ExtendedFormatError.invalidHeader("Byte thuộc tính LZMA ngoài phạm vi (\(propByte)).")
            }
            let d = Int(propByte)
            let lcVal = d % 9
            let rem = d / 9
            let lpVal = rem % 5
            let pbVal = rem / 5
            guard lcVal + lpVal <= 12 else {
                throw ExtendedFormatError.invalidHeader("Tham số lc+lp của LZMA vượt ngưỡng bộ nhớ.")
            }

            self.lc = lcVal
            self.lpMask = (1 << lpVal) - 1
            self.pbMask = (1 << pbVal) - 1
            self.dict = sharedDictionary

            self.isMatch = [UInt16](repeating: probInit, count: numStates * numPosStatesMax)
            self.isRep = [UInt16](repeating: probInit, count: numStates)
            self.isRepG0 = [UInt16](repeating: probInit, count: numStates)
            self.isRepG1 = [UInt16](repeating: probInit, count: numStates)
            self.isRepG2 = [UInt16](repeating: probInit, count: numStates)
            self.isRep0Long = [UInt16](repeating: probInit, count: numStates * numPosStatesMax)
            self.posSlotDecoder = [UInt16](repeating: probInit, count: numLenToPosStates * 64)
            self.posDecoders = [UInt16](repeating: probInit, count: 1 + numFullDistances - endPosModelIndex)
            self.alignDecoder = [UInt16](repeating: probInit, count: 16)
            self.literalProbs = [UInt16](repeating: probInit, count: (1 << (lcVal + lpVal)) * 0x300)
        }

        func resetState() {
            state = 0
            rep0 = 0
            rep1 = 0
            rep2 = 0
            rep3 = 0
            for i in 0..<isMatch.count { isMatch[i] = probInit }
            for i in 0..<isRep.count { isRep[i] = probInit }
            for i in 0..<isRepG0.count { isRepG0[i] = probInit }
            for i in 0..<isRepG1.count { isRepG1[i] = probInit }
            for i in 0..<isRepG2.count { isRepG2[i] = probInit }
            for i in 0..<isRep0Long.count { isRep0Long[i] = probInit }
            for i in 0..<posSlotDecoder.count { posSlotDecoder[i] = probInit }
            for i in 0..<posDecoders.count { posDecoders[i] = probInit }
            for i in 0..<alignDecoder.count { alignDecoder[i] = probInit }
            for i in 0..<literalProbs.count { literalProbs[i] = probInit }
            lenDecoder.reset()
            repLenDecoder.reset()
        }

        func decodeChunk(input: [UInt8], targetBytes: Int, output: inout [UInt8]) throws {
            let rc = try RangeDecoder(bytes: input)
            var produced = 0

            while produced < targetBytes {
                let posState = dict.totalWritten & pbMask
                let matchIdx = (state << 4) + posState

                if rc.decodeBit(&isMatch[matchIdx]) == 0 {
                    // Literal byte
                    let prevByte = dict.totalWritten > 0 ? dict.get(distance: 0) : 0
                    let litState = ((dict.totalWritten & lpMask) << lc) + (Int(prevByte) >> (8 - lc))
                    let base = litState * 0x300

                    var symbol = 1
                    if state < 7 {
                        while symbol < 0x100 {
                            symbol = (symbol << 1) | rc.decodeBit(&literalProbs[base + symbol])
                        }
                    } else {
                        var matchByte = Int(dict.get(distance: rep0))
                        repeat {
                            let matchBit = (matchByte >> 7) & 1
                            matchByte <<= 1
                            let bit = rc.decodeBit(&literalProbs[base + ((1 + matchBit) << 8) + symbol])
                            symbol = (symbol << 1) | bit
                            if matchBit != bit {
                                while symbol < 0x100 {
                                    symbol = (symbol << 1) | rc.decodeBit(&literalProbs[base + symbol])
                                }
                                break
                            }
                        } while symbol < 0x100
                    }

                    let byte = UInt8(symbol & 0xFF)
                    dict.put(byte)
                    output.append(byte)
                    produced += 1
                    state = state < 4 ? 0 : (state < 10 ? state - 3 : state - 6)
                } else {
                    var length: Int
                    if rc.decodeBit(&isRep[state]) == 1 {
                        // Repeated distance match
                        if rc.decodeBit(&isRepG0[state]) == 0 {
                            if rc.decodeBit(&isRep0Long[matchIdx]) == 0 {
                                // Short rep (1 byte)
                                state = state < 7 ? 9 : 11
                                let byte = dict.get(distance: rep0)
                                dict.put(byte)
                                output.append(byte)
                                produced += 1
                                continue
                            }
                        } else {
                            let dist: Int
                            if rc.decodeBit(&isRepG1[state]) == 0 {
                                dist = rep1
                            } else {
                                if rc.decodeBit(&isRepG2[state]) == 0 {
                                    dist = rep2
                                } else {
                                    dist = rep3
                                    rep3 = rep2
                                }
                                rep2 = rep1
                            }
                            rep1 = rep0
                            rep0 = dist
                        }
                        length = repLenDecoder.decode(rc: rc, posState: posState) + 2
                        state = state < 7 ? 8 : 11
                    } else {
                        // New distance match
                        rep3 = rep2
                        rep2 = rep1
                        rep1 = rep0
                        let rawLen = lenDecoder.decode(rc: rc, posState: posState)
                        length = rawLen + 2
                        state = state < 7 ? 7 : 10

                        let lenToPosState = min(rawLen, numLenToPosStates - 1)
                        let posSlot = rc.decodeBitTree(&posSlotDecoder, offset: lenToPosState * 64, numBits: 6)
                        if posSlot < startPosModelIndex {
                            rep0 = posSlot
                        } else {
                            let numDirectBits = (posSlot >> 1) - 1
                            var dist = (2 | (posSlot & 1)) << numDirectBits
                            if posSlot < endPosModelIndex {
                                dist += rc.decodeReverseBitTree(&posDecoders, offset: dist - posSlot, numBits: numDirectBits)
                            } else {
                                let highBits = rc.decodeDirectBits(numDirectBits - 4)
                                let lowBits = rc.decodeReverseBitTree(&alignDecoder, offset: 0, numBits: 4)
                                let combinedDist = UInt64(dist) + (UInt64(highBits) << 4) + UInt64(lowBits)
                                if combinedDist == 0xFFFF_FFFF {
                                    break // LZMA explicit EOS marker
                                }
                                guard combinedDist < UInt64(dict.size) else {
                                    throw ExtendedFormatError.corruptedData("Khoảng cách từ điển LZMA không hợp lệ.")
                                }
                                dist = Int(combinedDist)
                            }
                            rep0 = dist
                        }
                    }

                    guard rep0 >= 0 && rep0 < dict.size else {
                        throw ExtendedFormatError.corruptedData("Chỉ mục lặp LZMA vượt quá kích thước từ điển.")
                    }
                    let copyCount = min(length, targetBytes - produced)
                    for _ in 0..<copyCount {
                        let b = dict.get(distance: rep0)
                        dict.put(b)
                        output.append(b)
                        produced += 1
                    }
                }
            }
        }
    }
}

// MARK: - 2C. Pure-Swift RAR4 & RAR5 Inspector & Store Extractor (.cbr / .rar)

private enum RARArchiveEngine {
    private static let rar4Magic: [UInt8] = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00]
    private static let rar5Magic: [UInt8] = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]
    private static let chunkSize = 256 * 1024

    private struct RARParsedEntry {
        var entry: ExtendedArchiveEntry
        var isStoreMethod: Bool
        var isSplitContinued: Bool
        var isSolid: Bool
    }

    static func listEntries(at url: URL) throws -> [ExtendedArchiveEntry] {
        try inspectEntries(at: url).entries.map(\.entry)
    }

    static func extract(
        at url: URL,
        to destination: URL,
        imagesOnly: Bool,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> [URL] {
        let inspected = try inspectEntries(at: url)
        if inspected.hasEncryptedHeaders {
            throw ExtendedFormatError.encryptedArchive(
                "Kho nén RAR/CBR này có đặt mật khẩu bảo vệ tiêu đề. Hiện chưa hỗ trợ mở RAR mã hóa."
            )
        }

        let candidates = inspected.entries.filter { item in
            guard !item.entry.isDirectory && !item.entry.isSystemJunk else { return false }
            return imagesOnly ? item.entry.isImage : true
        }
        guard !candidates.isEmpty else {
            throw ExtendedFormatError.emptyArchive
        }

        let extractable = candidates.filter { $0.isStoreMethod && !$0.entry.isEncrypted && !$0.isSplitContinued }
        if extractable.isEmpty {
            if candidates.contains(where: { $0.entry.isEncrypted }) {
                throw ExtendedFormatError.encryptedArchive(
                    "Kho nén RAR/CBR có đặt mật khẩu bảo vệ tệp bên trong."
                )
            }
            let methods = Set(candidates.map(\.entry.compressionMethod)).sorted().joined(separator: ", ")
            throw ExtendedFormatError.unsupportedCompression(
                "Tệp RAR/CBR này dùng khối nén độc quyền (\(methods)) — tìm thấy \(candidates.count) mục nhưng không thể giải nén trực tiếp. Hãy chuyển sang CBZ/ZIP, CB7 hoặc CBT (hoặc RAR chế độ Store không nén)."
            )
        }

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let canonicalDest = destination.standardizedFileURL.resolvingSymlinksInPath()

        let inHandle = try FileHandle(forReadingFrom: url)
        defer { try? inHandle.close() }

        let totalBytes = extractable.reduce(UInt64(0)) { $0 &+ $1.entry.size }
        var writtenBytes: UInt64 = 0
        var writtenURLs: [URL] = []
        writtenURLs.reserveCapacity(extractable.count)

        for (idx, item) in extractable.enumerated() {
            let destURL = try ExtendedComicArchiveEngine.safeDestinationURL(for: item.entry.name, inside: canonicalDest)
            try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destURL.path) {
                try? fm.removeItem(at: destURL)
            }
            guard fm.createFile(atPath: destURL.path, contents: nil) else {
                throw ExtendedFormatError.writeFailed(destURL.lastPathComponent)
            }
            let outHandle = try FileHandle(forWritingTo: destURL)
            defer { try? outHandle.close() }

            try inHandle.seek(toOffset: item.entry.offset)
            var remaining = item.entry.compressedSize
            while remaining > 0 {
                let toRead = Int(min(UInt64(chunkSize), remaining))
                guard let chunk = try inHandle.read(upToCount: toRead), !chunk.isEmpty else { break }
                try outHandle.write(contentsOf: chunk)
                remaining -= UInt64(chunk.count)
                writtenBytes += UInt64(chunk.count)
            }

            writtenURLs.append(destURL)
            if let onProgress {
                let frac = totalBytes > 0
                    ? min(1.0, Double(writtenBytes) / Double(totalBytes))
                    : Double(idx + 1) / Double(extractable.count)
                onProgress(frac)
            }
        }

        onProgress?(1.0)
        return writtenURLs.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func inspectEntries(at url: URL) throws -> (entries: [RARParsedEntry], hasEncryptedHeaders: Bool) {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        let fileSize = try fh.seekToEnd()
        guard fileSize >= 14 else {
            throw ExtendedFormatError.invalidHeader("Tệp RAR/CBR quá nhỏ.")
        }

        try fh.seek(toOffset: 0)
        guard let sig = try fh.read(upToCount: 8), sig.count >= 7 else {
            throw ExtendedFormatError.unreadableArchive(url.lastPathComponent)
        }
        let sigBytes = [UInt8](sig)

        if sigBytes.count >= 8 && Array(sigBytes.prefix(8)) == rar5Magic {
            return try parseRAR5(fileHandle: fh, fileSize: fileSize)
        } else if Array(sigBytes.prefix(7)) == rar4Magic {
            return try parseRAR4(fileHandle: fh, fileSize: fileSize)
        } else {
            throw ExtendedFormatError.invalidHeader("Không nhận diện được chữ ký RAR4 hoặc RAR5.")
        }
    }

    // MARK: RAR4 Block Parser

    private static func parseRAR4(
        fileHandle fh: FileHandle,
        fileSize: UInt64
    ) throws -> (entries: [RARParsedEntry], hasEncryptedHeaders: Bool) {
        var offset: UInt64 = 7
        var entries: [RARParsedEntry] = []
        var hasEncryptedHeaders = false

        while offset + 7 <= fileSize && entries.count < 50_000 {
            try fh.seek(toOffset: offset)
            guard let baseHead = try fh.read(upToCount: 7), baseHead.count == 7 else { break }
            let headType = baseHead[baseHead.startIndex + 2]
            let headFlags = BinaryIO.readLEUInt16(baseHead, at: 3)
            let headSize = UInt64(BinaryIO.readLEUInt16(baseHead, at: 5))
            guard headSize >= 7, offset + headSize <= fileSize else { break }

            if headType == 0x7B { // ENDARC_HEAD
                break
            }

            if headType == 0x73 { // MAIN_HEAD
                if (headFlags & 0x0080) != 0 {
                    hasEncryptedHeaders = true
                    break
                }
                offset += headSize
                continue
            }

            if headType == 0x74 { // FILE_HEAD
                guard headSize >= 32, headSize <= 65_535 else {
                    offset += headSize
                    continue
                }
                try fh.seek(toOffset: offset)
                guard let fullHead = try fh.read(upToCount: Int(headSize)), fullHead.count == Int(headSize) else { break }

                var packSize = UInt64(BinaryIO.readLEUInt32(fullHead, at: 7))
                var unpSize = UInt64(BinaryIO.readLEUInt32(fullHead, at: 11))
                let method = fullHead[fullHead.startIndex + 25]
                let nameSize = Int(BinaryIO.readLEUInt16(fullHead, at: 26))

                let isLarge = (headFlags & 0x0100) != 0
                let nameOffset: Int
                if isLarge, fullHead.count >= 40 {
                    let hiPack = UInt64(BinaryIO.readLEUInt32(fullHead, at: 32))
                    let hiUnp = UInt64(BinaryIO.readLEUInt32(fullHead, at: 36))
                    packSize |= (hiPack << 32)
                    unpSize |= (hiUnp << 32)
                    nameOffset = 40
                } else {
                    nameOffset = 32
                }

                let clampedNameLen = max(0, min(nameSize, fullHead.count - nameOffset))
                let rawNameData = fullHead.subdata(in: (fullHead.startIndex + nameOffset)..<(fullHead.startIndex + nameOffset + clampedNameLen))
                let decodedName = decodeRAR4FileName(rawNameData, hasUnicodeFlag: (headFlags & 0x0200) != 0)
                    .replacingOccurrences(of: "\\", with: "/")
                    .precomposedStringWithCanonicalMapping

                let isDirectory = (headFlags & 0x00E0) == 0x00E0
                let isEncrypted = (headFlags & 0x0004) != 0
                let isSolid = (headFlags & 0x0010) != 0
                let isSplit = (headFlags & 0x0003) != 0
                let isStore = (method == 0x30)
                let methodLabel = isStore ? "RAR4 Store" : "RAR4 Compressed (m\(max(0, Int(method) - 0x30)))"
                let payloadOffset = offset + headSize

                if !decodedName.isEmpty {
                    entries.append(RARParsedEntry(
                        entry: ExtendedArchiveEntry(
                            name: decodedName,
                            size: unpSize,
                            isDirectory: isDirectory || decodedName.hasSuffix("/"),
                            compressionMethod: methodLabel,
                            offset: payloadOffset,
                            compressedSize: packSize,
                            isEncrypted: isEncrypted
                        ),
                        isStoreMethod: isStore,
                        isSplitContinued: isSplit,
                        isSolid: isSolid
                    ))
                }

                let (nextOff, overflow) = payloadOffset.addingReportingOverflow(packSize)
                if overflow || nextOff <= offset { break }
                offset = nextOff
                continue
            }

            // Other block types: check LONG_BLOCK flag (0x8000) for 4-byte ADD_SIZE
            var addSize: UInt64 = 0
            if (headFlags & 0x8000) != 0, offset + 11 <= fileSize {
                try fh.seek(toOffset: offset + 7)
                if let addData = try fh.read(upToCount: 4), addData.count == 4 {
                    addSize = UInt64(BinaryIO.readLEUInt32(addData, at: 0))
                }
            }
            let (nextOff, overflow) = (offset + headSize).addingReportingOverflow(addSize)
            if overflow || nextOff <= offset { break }
            offset = nextOff
        }

        return (entries, hasEncryptedHeaders)
    }

    private static func decodeRAR4FileName(_ data: Data, hasUnicodeFlag: Bool) -> String {
        let bytes = [UInt8](data)
        guard hasUnicodeFlag, let nulIdx = bytes.firstIndex(of: 0) else {
            return String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .windowsCP1252)
                ?? String(decoding: data, as: UTF8.self)
        }
        let stdBytes = Array(bytes[..<nulIdx])
        let encBytes = Array(bytes[(nulIdx + 1)...])
        if encBytes.isEmpty {
            return String(bytes: stdBytes, encoding: .utf8)
                ?? String(bytes: stdBytes, encoding: .windowsCP1252)
                ?? ""
        }

        // Standard RAR4 Unicode filename delta decoder
        var encPos = 0
        var stdPos = 0
        let highByte = UInt16(encBytes[encPos])
        encPos += 1
        var flagBits = 0
        var flags: UInt8 = 0
        var utf16: [UInt16] = []

        while encPos < encBytes.count && utf16.count < 4096 {
            if flagBits == 0 {
                flags = encBytes[encPos]
                encPos += 1
                flagBits = 8
            }
            let op = (flags >> 6) & 0x03
            flags <<= 2
            flagBits -= 2

            switch op {
            case 0:
                guard encPos < encBytes.count else { break }
                utf16.append(UInt16(encBytes[encPos]))
                encPos += 1
            case 1:
                guard encPos < encBytes.count else { break }
                utf16.append((highByte << 8) | UInt16(encBytes[encPos]))
                encPos += 1
            case 2:
                guard encPos + 1 < encBytes.count else { break }
                utf16.append(UInt16(encBytes[encPos]) | (UInt16(encBytes[encPos + 1]) << 8))
                encPos += 2
            default:
                guard encPos < encBytes.count else { break }
                var length = Int(encBytes[encPos])
                encPos += 1
                if (length & 0x80) != 0 {
                    guard encPos < encBytes.count else { break }
                    let correction = encBytes[encPos]
                    encPos += 1
                    length = (length & 0x7F) + 2
                    for _ in 0..<length {
                        let ch = stdPos < stdBytes.count ? stdBytes[stdPos] : 0
                        stdPos += 1
                        let lo = ch &+ correction
                        utf16.append((highByte << 8) | UInt16(lo))
                    }
                } else {
                    length += 2
                    for _ in 0..<length {
                        let ch = stdPos < stdBytes.count ? stdBytes[stdPos] : 0
                        stdPos += 1
                        utf16.append(UInt16(ch))
                    }
                }
            }
        }

        let decoded = String(decoding: utf16, as: UTF16.self)
        if !decoded.isEmpty { return decoded }
        return String(bytes: stdBytes, encoding: .utf8) ?? String(bytes: stdBytes, encoding: .windowsCP1252) ?? ""
    }

    // MARK: RAR5 Block Parser

    private static func parseRAR5(
        fileHandle fh: FileHandle,
        fileSize: UInt64
    ) throws -> (entries: [RARParsedEntry], hasEncryptedHeaders: Bool) {
        var offset: UInt64 = 8
        var entries: [RARParsedEntry] = []
        var hasEncryptedHeaders = false

        while offset + 6 <= fileSize && entries.count < 50_000 {
            try fh.seek(toOffset: offset)
            let probeCount = Int(min(UInt64(64), fileSize - offset))
            guard let probe = try fh.read(upToCount: probeCount), probe.count >= 6 else { break }
            let probeBytes = [UInt8](probe)

            // Bytes 0..<4 are HEAD_CRC32; HEAD_SIZE vint starts at index 4
            var cursor = 4
            guard let headSize = readVInt(probeBytes, cursor: &cursor),
                  headSize > 0, headSize <= 2 * 1024 * 1024 else { break }

            let headerStart = offset + UInt64(cursor)
            let headerEnd = headerStart + headSize
            guard headerEnd <= fileSize else { break }

            try fh.seek(toOffset: headerStart)
            guard let headerData = try fh.read(upToCount: Int(headSize)), headerData.count == Int(headSize) else { break }
            let hBytes = [UInt8](headerData)
            var hCur = 0

            guard let headType = readVInt(hBytes, cursor: &hCur),
                  let headFlags = readVInt(hBytes, cursor: &hCur) else { break }

            var extraAreaSize: UInt64 = 0
            if (headFlags & 0x0001) != 0 {
                extraAreaSize = readVInt(hBytes, cursor: &hCur) ?? 0
            }
            var dataSize: UInt64 = 0
            if (headFlags & 0x0002) != 0 {
                dataSize = readVInt(hBytes, cursor: &hCur) ?? 0
            }

            if headType == 4 { // Archive encryption header
                hasEncryptedHeaders = true
                break
            }
            if headType == 5 { // End of archive
                break
            }

            if headType == 2 { // File header
                let fileFlags = readVInt(hBytes, cursor: &hCur) ?? 0
                let unpackedSize = readVInt(hBytes, cursor: &hCur) ?? 0
                _ = readVInt(hBytes, cursor: &hCur) // attributes
                if (fileFlags & 0x0002) != 0 { hCur += 4 } // mtime
                if (fileFlags & 0x0004) != 0 { hCur += 4 } // CRC32
                let compInfo = readVInt(hBytes, cursor: &hCur) ?? 0
                _ = readVInt(hBytes, cursor: &hCur) // host OS
                let nameLen = Int(readVInt(hBytes, cursor: &hCur) ?? 0)

                var name = ""
                if nameLen > 0 && hCur + nameLen <= hBytes.count {
                    name = String(bytes: hBytes[hCur..<(hCur + nameLen)], encoding: .utf8)
                        ?? String(decoding: hBytes[hCur..<(hCur + nameLen)], as: UTF8.self)
                    hCur += nameLen
                }

                // Scan extra area for File Encryption record (type == 1)
                var isEncrypted = false
                if extraAreaSize > 0 {
                    let extraEnd = min(hBytes.count, hCur + Int(extraAreaSize))
                    var exCur = hCur
                    while exCur < extraEnd {
                        guard let recSize = readVInt(hBytes, cursor: &exCur), recSize > 0 else { break }
                        let recEnd = min(extraEnd, exCur + Int(recSize))
                        if let recType = readVInt(hBytes, cursor: &exCur), recType == 1 {
                            isEncrypted = true
                        }
                        exCur = recEnd
                    }
                }

                let methodCode = Int((compInfo >> 7) & 0x07)
                let isSolid = (compInfo & 0x40) != 0
                let isDirectory = (fileFlags & 0x0001) != 0
                let isSplit = (headFlags & 0x0018) != 0
                let isStore = (methodCode == 0)
                let methodLabel = isStore ? "RAR5 Store" : "RAR5 Compressed (m\(methodCode))"

                let normalizedName = name
                    .replacingOccurrences(of: "\\", with: "/")
                    .precomposedStringWithCanonicalMapping

                if !normalizedName.isEmpty {
                    entries.append(RARParsedEntry(
                        entry: ExtendedArchiveEntry(
                            name: normalizedName,
                            size: unpackedSize,
                            isDirectory: isDirectory || normalizedName.hasSuffix("/"),
                            compressionMethod: methodLabel,
                            offset: headerEnd,
                            compressedSize: dataSize,
                            isEncrypted: isEncrypted
                        ),
                        isStoreMethod: isStore,
                        isSplitContinued: isSplit,
                        isSolid: isSolid
                    ))
                }
            }

            let (nextOff, overflow) = headerEnd.addingReportingOverflow(dataSize)
            if overflow || nextOff <= offset { break }
            offset = nextOff
        }

        return (entries, hasEncryptedHeaders)
    }

    private static func readVInt(_ bytes: [UInt8], cursor: inout Int) -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        for _ in 0..<10 {
            guard cursor < bytes.count else { return nil }
            let b = bytes[cursor]
            cursor += 1
            result |= UInt64(b & 0x7F) << shift
            if (b & 0x80) == 0 {
                return result
            }
            shift += 7
        }
        return result
    }
}

// MARK: - 3. Archive Creator & Split-Volume Compressor / Joiner

/// Pure-Swift archive creator & split-volume processor supporting compressed `.zip` (DEFLATE + CRC32 + ZIP64),
/// POSIX/PAX `.tar`, split-volume `.zip.001/.002...` creation, and multi-volume joining + extraction.
enum ExtendedArchiveCreator {
    private static let streamChunkSize = 256 * 1024
    private static let inMemoryDeflateLimit: UInt64 = 16 * 1024 * 1024

    private struct SourceFileItem: Sendable {
        let fileURL: URL
        let archivePath: String
        let fileSize: UInt64
        let modificationDate: Date
    }

    // MARK: Create Compressed ZIP (DEFLATE + CRC32, Recursive Folders, ZIP64)

    @discardableResult
    static func createZIP(
        from urls: [URL],
        to destinationURL: URL,
        compress: Bool = true,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            try createZIPSync(from: urls, to: destinationURL, compress: compress, onProgress: onProgress)
        }.value
    }

    // MARK: Create POSIX USTAR / PAX TAR Archive (Recursive Folders)

    @discardableResult
    static func createTAR(
        from urls: [URL],
        to destinationURL: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            try createTARSync(from: urls, to: destinationURL, onProgress: onProgress)
        }.value
    }

    // MARK: Create Split-Volume ZIP (archive.zip.001, archive.zip.002, ...)

    static func createSplitZIP(
        from urls: [URL],
        to baseURL: URL,
        volumeSizeBytes: Int64,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [URL] {
        try await Task.detached(priority: .userInitiated) {
            let clampedVolSize = max(Int64(1024), volumeSizeBytes)
            let fm = FileManager.default
            let parentDir = baseURL.deletingLastPathComponent()
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)

            let tempZipURL = parentDir.appendingPathComponent(".meine-split-build-\(UUID().uuidString).zip")
            defer { try? fm.removeItem(at: tempZipURL) }

            _ = try createZIPSync(from: urls, to: tempZipURL, compress: true) { zipFraction in
                onProgress?(zipFraction * 0.75)
            }

            let totalSize = Int64((try? tempZipURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            guard totalSize > 0 else {
                throw ExtendedFormatError.emptyArchive
            }

            let partCount = Int((totalSize + clampedVolSize - 1) / clampedVolSize)
            let padDigits = max(3, String(partCount).count)

            let inHandle = try FileHandle(forReadingFrom: tempZipURL)
            defer { try? inHandle.close() }

            var volumeURLs: [URL] = []
            volumeURLs.reserveCapacity(partCount)
            var bytesSplit: Int64 = 0

            do {
                for partIndex in 1...partCount {
                    let suffix = String(format: "%0\(padDigits)d", partIndex)
                    let volURL = URL(fileURLWithPath: "\(baseURL.path).\(suffix)")
                    if fm.fileExists(atPath: volURL.path) {
                        try? fm.removeItem(at: volURL)
                    }
                    guard fm.createFile(atPath: volURL.path, contents: nil) else {
                        throw ExtendedFormatError.writeFailed(volURL.lastPathComponent)
                    }
                    let outHandle = try FileHandle(forWritingTo: volURL)
                    defer { try? outHandle.close() }

                    var remainingForPart = min(clampedVolSize, totalSize - bytesSplit)
                    while remainingForPart > 0 {
                        let toRead = Int(min(Int64(streamChunkSize), remainingForPart))
                        guard let chunk = try inHandle.read(upToCount: toRead), !chunk.isEmpty else { break }
                        try outHandle.write(contentsOf: chunk)
                        remainingForPart -= Int64(chunk.count)
                        bytesSplit += Int64(chunk.count)
                    }
                    volumeURLs.append(volURL)
                    let splitFrac = Double(bytesSplit) / Double(totalSize)
                    onProgress?(0.75 + splitFrac * 0.25)
                }
            } catch {
                for created in volumeURLs {
                    try? fm.removeItem(at: created)
                }
                throw error
            }

            onProgress?(1.0)
            return volumeURLs
        }.value
    }

    // MARK: Split-Volume Detection & Join + Extract

    static func isSplitVolumeArchive(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if name.range(of: #"\.\d{3,4}$"#, options: .regularExpression) != nil {
            return true
        }
        if name.range(of: #"\.part\d+\.rar$"#, options: .regularExpression) != nil {
            return true
        }
        if name.range(of: #"\.z\d{2,3}$"#, options: .regularExpression) != nil {
            return true
        }
        if name.range(of: #"\.r\d{2,3}$"#, options: .regularExpression) != nil {
            return true
        }
        return false
    }

    /// Detects and returns all sibling split-volume files in strict concatenation order.
    static func detectSplitVolumes(for url: URL) -> [URL] {
        let resolved = LocalFileAccessBroker.relocateSandboxPathIfNeeded(url)
        let dir = resolved.deletingLastPathComponent()
        let fileName = resolved.lastPathComponent
        let fm = FileManager.default
        guard let siblings = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return [resolved]
        }

        // Pattern 1: archive.zip.001 / archive.7z.001 / archive.tar.001
        if let regex = try? NSRegularExpression(pattern: #"^(.+)\.(\d{3,4})$"#),
           let m = regex.firstMatch(in: fileName, range: NSRange(location: 0, length: (fileName as NSString).length)) {
            let prefix = (fileName as NSString).substring(with: m.range(at: 1)).lowercased()
            let matched = siblings.compactMap { sib -> (Int, URL)? in
                let sName = sib.lastPathComponent
                guard let sm = regex.firstMatch(in: sName, range: NSRange(location: 0, length: (sName as NSString).length)) else {
                    return nil
                }
                let sPrefix = (sName as NSString).substring(with: sm.range(at: 1)).lowercased()
                guard sPrefix == prefix,
                      let num = Int((sName as NSString).substring(with: sm.range(at: 2))) else { return nil }
                return (num, sib)
            }
            return matched.sorted { $0.0 < $1.0 }.map(\.1)
        }

        // Pattern 2: archive.part1.rar / archive.part01.rar
        if let regex = try? NSRegularExpression(pattern: #"^(.+)\.part(\d+)\.rar$"#, options: .caseInsensitive),
           let m = regex.firstMatch(in: fileName, range: NSRange(location: 0, length: (fileName as NSString).length)) {
            let prefix = (fileName as NSString).substring(with: m.range(at: 1)).lowercased()
            let matched = siblings.compactMap { sib -> (Int, URL)? in
                let sName = sib.lastPathComponent
                guard let sm = regex.firstMatch(in: sName, range: NSRange(location: 0, length: (sName as NSString).length)) else {
                    return nil
                }
                let sPrefix = (sName as NSString).substring(with: sm.range(at: 1)).lowercased()
                guard sPrefix == prefix,
                      let num = Int((sName as NSString).substring(with: sm.range(at: 2))) else { return nil }
                return (num, sib)
            }
            return matched.sorted { $0.0 < $1.0 }.map(\.1)
        }

        // Pattern 3: archive.z01, archive.z02, ..., archive.zip (note: .zip comes LAST!)
        if let regex = try? NSRegularExpression(pattern: #"^(.+)\.z(\d{2,3})$"#, options: .caseInsensitive),
           let m = regex.firstMatch(in: fileName, range: NSRange(location: 0, length: (fileName as NSString).length)) {
            let prefix = (fileName as NSString).substring(with: m.range(at: 1)).lowercased()
            var zParts = siblings.compactMap { sib -> (Int, URL)? in
                let sName = sib.lastPathComponent
                guard let sm = regex.firstMatch(in: sName, range: NSRange(location: 0, length: (sName as NSString).length)) else {
                    return nil
                }
                let sPrefix = (sName as NSString).substring(with: sm.range(at: 1)).lowercased()
                guard sPrefix == prefix,
                      let num = Int((sName as NSString).substring(with: sm.range(at: 2))) else { return nil }
                return (num, sib)
            }.sorted { $0.0 < $1.0 }.map(\.1)

            if let finalZip = siblings.first(where: { $0.lastPathComponent.lowercased() == "\(prefix).zip" }) {
                zParts.append(finalZip)
            }
            return zParts
        }

        // Pattern 4: legacy RAR archive.rar + archive.r00, archive.r01, ...
        if let regex = try? NSRegularExpression(pattern: #"^(.+)\.(?:rar|r(\d{2,3}))$"#, options: .caseInsensitive),
           let m = regex.firstMatch(in: fileName, range: NSRange(location: 0, length: (fileName as NSString).length)) {
            let prefix = (fileName as NSString).substring(with: m.range(at: 1)).lowercased()
            var parts: [(Int, URL)] = []
            for sib in siblings {
                let sName = sib.lastPathComponent.lowercased()
                if sName == "\(prefix).rar" {
                    parts.append((-1, sib))
                } else if let sm = regex.firstMatch(in: sib.lastPathComponent, range: NSRange(location: 0, length: (sib.lastPathComponent as NSString).length)),
                          sm.range(at: 2).location != NSNotFound {
                    let sPrefix = (sib.lastPathComponent as NSString).substring(with: sm.range(at: 1)).lowercased()
                    if sPrefix == prefix,
                       let num = Int((sib.lastPathComponent as NSString).substring(with: sm.range(at: 2))) {
                        parts.append((num, sib))
                    }
                }
            }
            if !parts.isEmpty {
                return parts.sorted { $0.0 < $1.0 }.map(\.1)
            }
        }

        return [resolved]
    }

    static func joinAndExtractSplitVolumes(
        firstVolumeURL: URL,
        to destination: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [URL] {
        let resolvedFirst = LocalFileAccessBroker.relocateSandboxPathIfNeeded(firstVolumeURL)
        let dir = resolvedFirst.deletingLastPathComponent()
        let dirAccessed = dir.startAccessingSecurityScopedResource()
        let fileAccessed = resolvedFirst.startAccessingSecurityScopedResource()
        defer {
            if fileAccessed { resolvedFirst.stopAccessingSecurityScopedResource() }
            if dirAccessed { dir.stopAccessingSecurityScopedResource() }
        }

        let parts = detectSplitVolumes(for: resolvedFirst)
        guard !parts.isEmpty else {
            throw ExtendedFormatError.splitVolumeIncomplete("Không tìm thấy tệp thành phần nào.")
        }
        try validatePartContinuity(parts: parts)

        let fm = FileManager.default
        let workDir = ExtendedComicArchiveEngine.extendedTempCacheRoot()
            .appendingPathComponent("split-join-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        let inferredName = inferredJoinedFileName(from: parts[0])
        let joinedURL = workDir.appendingPathComponent(inferredName)
        guard fm.createFile(atPath: joinedURL.path, contents: nil) else {
            throw ExtendedFormatError.writeFailed(inferredName)
        }

        // Stream-concatenate all sibling parts safely in 256 KB chunks
        let totalInputBytes: UInt64 = parts.reduce(0) { acc, part in
            let sz = (try? part.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return acc &+ UInt64(max(0, sz))
        }

        try await Task.detached(priority: .userInitiated) {
            let outHandle = try FileHandle(forWritingTo: joinedURL)
            defer { try? outHandle.close() }
            var copied: UInt64 = 0

            for part in parts {
                let pAccessed = part.startAccessingSecurityScopedResource()
                defer { if pAccessed { part.stopAccessingSecurityScopedResource() } }
                let inHandle = try FileHandle(forReadingFrom: part)
                defer { try? inHandle.close() }

                while true {
                    guard let chunk = try inHandle.read(upToCount: streamChunkSize), !chunk.isEmpty else { break }
                    try outHandle.write(contentsOf: chunk)
                    copied += UInt64(chunk.count)
                    if let onProgress, totalInputBytes > 0 {
                        onProgress(min(0.45, (Double(copied) / Double(totalInputBytes)) * 0.45))
                    }
                }
            }
        }.value

        return try await ExtendedComicArchiveEngine.extractArchive(at: joinedURL, to: destination) { extractFrac in
            onProgress?(0.45 + extractFrac * 0.55)
        }
    }

    // MARK: Internal Archive Building Implementations

    private static func collectSourceFiles(from urls: [URL]) throws -> [SourceFileItem] {
        let fm = FileManager.default
        var results: [SourceFileItem] = []
        var seenPaths = Set<String>()

        for rawURL in urls {
            let url = LocalFileAccessBroker.relocateSandboxPathIfNeeded(rawURL)
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }

            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey])
            if vals?.isSymbolicLink == true { continue }

            if vals?.isDirectory == true {
                let rootName = url.lastPathComponent
                let stdRoot = url.standardizedFileURL.resolvingSymlinksInPath()
                let rootPrefix = stdRoot.path.hasSuffix("/") ? stdRoot.path : stdRoot.path + "/"

                guard let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey],
                    options: []
                ) else { continue }

                for case let itemURL as URL in enumerator {
                    let name = itemURL.lastPathComponent
                    if name == ".DS_Store" || name == "__MACOSX" || name == "Thumbs.db" || name.hasPrefix("._") {
                        enumerator.skipDescendants()
                        continue
                    }
                    let iv = try? itemURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey])
                    if iv?.isSymbolicLink == true || iv?.isRegularFile != true { continue }
                    let stdItem = itemURL.standardizedFileURL.resolvingSymlinksInPath()
                    guard stdItem.path.hasPrefix(rootPrefix) else { continue }
                    let relInside = String(stdItem.path.dropFirst(rootPrefix.count))
                    let archivePath = urls.count > 1 ? "\(rootName)/\(relInside)" : relInside
                    let cleanRel = try ExtendedComicArchiveEngine.sanitizeRelativePath(archivePath)
                    if seenPaths.insert(cleanRel).inserted {
                        results.append(SourceFileItem(
                            fileURL: itemURL,
                            archivePath: cleanRel,
                            fileSize: UInt64(max(0, iv?.fileSize ?? 0)),
                            modificationDate: iv?.contentModificationDate ?? Date()
                        ))
                    }
                }
            } else if vals?.isRegularFile == true {
                let cleanRel = try ExtendedComicArchiveEngine.sanitizeRelativePath(url.lastPathComponent)
                if seenPaths.insert(cleanRel).inserted {
                    results.append(SourceFileItem(
                        fileURL: url,
                        archivePath: cleanRel,
                        fileSize: UInt64(max(0, vals?.fileSize ?? 0)),
                        modificationDate: vals?.contentModificationDate ?? Date()
                    ))
                }
            }
        }

        return results.sorted { $0.archivePath.localizedStandardCompare($1.archivePath) == .orderedAscending }
    }

    private static func createZIPSync(
        from urls: [URL],
        to destinationURL: URL,
        compress: Bool,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> URL {
        let items = try collectSourceFiles(from: urls)
        guard !items.isEmpty else {
            throw ExtendedFormatError.emptyArchive
        }

        let fm = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let tempURL = parent.appendingPathComponent(".meine-create-zip-\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: tempURL.path, contents: nil) else {
            throw ExtendedFormatError.writeFailed(destinationURL.lastPathComponent)
        }

        struct CentralEntry {
            let nameData: Data
            let method: UInt16
            let dosTime: UInt16
            let dosDate: UInt16
            let crc32: UInt32
            let compressedSize: UInt64
            let uncompressedSize: UInt64
            let localHeaderOffset: UInt64
        }

        let totalBytes = items.reduce(UInt64(0)) { $0 &+ $1.fileSize }
        var processedBytes: UInt64 = 0
        var centralEntries: [CentralEntry] = []
        centralEntries.reserveCapacity(items.count)
        var currentOffset: UInt64 = 0

        let outHandle = try FileHandle(forWritingTo: tempURL)
        do {
            for (index, item) in items.enumerated() {
                let accessed = item.fileURL.startAccessingSecurityScopedResource()
                defer { if accessed { item.fileURL.stopAccessingSecurityScopedResource() } }

                let nameData = Data(item.archivePath.utf8)
                let (dosTime, dosDate) = encodeDOSTimeAndDate(item.modificationDate)
                let localOffset = currentOffset

                let method: UInt16
                let crc: UInt32
                let compSize: UInt64
                let uncompSize: UInt64

                if item.fileSize <= inMemoryDeflateLimit {
                    let rawData = try Data(contentsOf: item.fileURL)
                    uncompSize = UInt64(rawData.count)
                    crc = ZIPStoreWriter.crc32(rawData)

                    let payloadData: Data
                    if compress && !rawData.isEmpty,
                       let deflated = ZIPStreamArchive.deflateRaw(rawData),
                       deflated.count < rawData.count {
                        method = 8
                        payloadData = deflated
                    } else {
                        method = 0
                        payloadData = rawData
                    }
                    compSize = UInt64(payloadData.count)

                    let localHeader = buildZIPLocalHeader(
                        nameData: nameData,
                        method: method,
                        dosTime: dosTime,
                        dosDate: dosDate,
                        crc32: crc,
                        compressedSize: compSize,
                        uncompressedSize: uncompSize
                    )
                    try outHandle.write(contentsOf: localHeader)
                    try outHandle.write(contentsOf: payloadData)
                    currentOffset += UInt64(localHeader.count) + compSize
                } else {
                    // Stream large files (>16 MB) cleanly without loading full file into RAM
                    let streamed = try streamCompressFileToTemp(item.fileURL, compress: compress)
                    defer { try? fm.removeItem(at: streamed.tempPayloadURL) }

                    method = streamed.method
                    crc = streamed.crc32
                    compSize = streamed.compressedSize
                    uncompSize = streamed.uncompressedSize

                    let localHeader = buildZIPLocalHeader(
                        nameData: nameData,
                        method: method,
                        dosTime: dosTime,
                        dosDate: dosDate,
                        crc32: crc,
                        compressedSize: compSize,
                        uncompressedSize: uncompSize
                    )
                    try outHandle.write(contentsOf: localHeader)
                    let payloadReader = try FileHandle(forReadingFrom: streamed.tempPayloadURL)
                    defer { try? payloadReader.close() }
                    while true {
                        guard let chunk = try payloadReader.read(upToCount: streamChunkSize), !chunk.isEmpty else { break }
                        try outHandle.write(contentsOf: chunk)
                    }
                    currentOffset += UInt64(localHeader.count) + compSize
                }

                centralEntries.append(CentralEntry(
                    nameData: nameData,
                    method: method,
                    dosTime: dosTime,
                    dosDate: dosDate,
                    crc32: crc,
                    compressedSize: compSize,
                    uncompressedSize: uncompSize,
                    localHeaderOffset: localOffset
                ))

                processedBytes += item.fileSize
                if let onProgress {
                    let frac = totalBytes > 0
                        ? min(0.98, Double(processedBytes) / Double(totalBytes))
                        : Double(index + 1) / Double(items.count)
                    onProgress(frac)
                }
            }

            let cdStartOffset = currentOffset
            var cdTotalSize: UInt64 = 0

            for rec in centralEntries {
                let needsZ64 = rec.compressedSize >= 0xFFFF_FFFF
                    || rec.uncompressedSize >= 0xFFFF_FFFF
                    || rec.localHeaderOffset >= 0xFFFF_FFFF

                var extra = Data()
                if needsZ64 {
                    var fields = Data()
                    if rec.uncompressedSize >= 0xFFFF_FFFF { BinaryIO.appendLE(&fields, rec.uncompressedSize) }
                    if rec.compressedSize >= 0xFFFF_FFFF { BinaryIO.appendLE(&fields, rec.compressedSize) }
                    if rec.localHeaderOffset >= 0xFFFF_FFFF { BinaryIO.appendLE(&fields, rec.localHeaderOffset) }
                    BinaryIO.appendLE(&extra, UInt16(0x0001))
                    BinaryIO.appendLE(&extra, UInt16(fields.count))
                    extra.append(fields)
                }

                var cd = Data(capacity: 46 + rec.nameData.count + extra.count)
                BinaryIO.appendLE(&cd, UInt32(0x0201_4B50))
                BinaryIO.appendLE(&cd, UInt16(needsZ64 ? 45 : 20))
                BinaryIO.appendLE(&cd, UInt16(needsZ64 ? 45 : 20))
                BinaryIO.appendLE(&cd, UInt16(0x0800)) // UTF-8
                BinaryIO.appendLE(&cd, rec.method)
                BinaryIO.appendLE(&cd, rec.dosTime)
                BinaryIO.appendLE(&cd, rec.dosDate)
                BinaryIO.appendLE(&cd, rec.crc32)
                BinaryIO.appendLE(&cd, UInt32(min(rec.compressedSize, 0xFFFF_FFFF)))
                BinaryIO.appendLE(&cd, UInt32(min(rec.uncompressedSize, 0xFFFF_FFFF)))
                BinaryIO.appendLE(&cd, UInt16(rec.nameData.count))
                BinaryIO.appendLE(&cd, UInt16(extra.count))
                BinaryIO.appendLE(&cd, UInt16(0)) // comment len
                BinaryIO.appendLE(&cd, UInt16(0)) // disk start
                BinaryIO.appendLE(&cd, UInt16(0)) // internal attrs
                BinaryIO.appendLE(&cd, UInt32(0)) // external attrs
                BinaryIO.appendLE(&cd, UInt32(min(rec.localHeaderOffset, 0xFFFF_FFFF)))
                cd.append(rec.nameData)
                cd.append(extra)

                try outHandle.write(contentsOf: cd)
                cdTotalSize += UInt64(cd.count)
            }

            let needsZIP64EOCD = centralEntries.count >= 0xFFFF
                || cdTotalSize >= 0xFFFF_FFFF
                || cdStartOffset >= 0xFFFF_FFFF

            if needsZIP64EOCD {
                let zip64EOCDOffset = cdStartOffset + cdTotalSize
                var z64 = Data(capacity: 56)
                BinaryIO.appendLE(&z64, UInt32(0x0606_4B50))
                BinaryIO.appendLE(&z64, UInt64(44))
                BinaryIO.appendLE(&z64, UInt16(45))
                BinaryIO.appendLE(&z64, UInt16(45))
                BinaryIO.appendLE(&z64, UInt32(0))
                BinaryIO.appendLE(&z64, UInt32(0))
                BinaryIO.appendLE(&z64, UInt64(centralEntries.count))
                BinaryIO.appendLE(&z64, UInt64(centralEntries.count))
                BinaryIO.appendLE(&z64, cdTotalSize)
                BinaryIO.appendLE(&z64, cdStartOffset)
                try outHandle.write(contentsOf: z64)

                var loc = Data(capacity: 20)
                BinaryIO.appendLE(&loc, UInt32(0x0706_4B50))
                BinaryIO.appendLE(&loc, UInt32(0))
                BinaryIO.appendLE(&loc, zip64EOCDOffset)
                BinaryIO.appendLE(&loc, UInt32(1))
                try outHandle.write(contentsOf: loc)
            }

            var eocd = Data(capacity: 22)
            BinaryIO.appendLE(&eocd, UInt32(0x0605_4B50))
            BinaryIO.appendLE(&eocd, UInt16(0))
            BinaryIO.appendLE(&eocd, UInt16(0))
            BinaryIO.appendLE(&eocd, UInt16(min(centralEntries.count, 0xFFFF)))
            BinaryIO.appendLE(&eocd, UInt16(min(centralEntries.count, 0xFFFF)))
            BinaryIO.appendLE(&eocd, UInt32(min(cdTotalSize, 0xFFFF_FFFF)))
            BinaryIO.appendLE(&eocd, UInt32(min(cdStartOffset, 0xFFFF_FFFF)))
            BinaryIO.appendLE(&eocd, UInt16(0))
            try outHandle.write(contentsOf: eocd)

            try outHandle.close()
            if fm.fileExists(atPath: destinationURL.path) {
                try? fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: tempURL, to: destinationURL)
            onProgress?(1.0)
            return destinationURL
        } catch {
            try? outHandle.close()
            try? fm.removeItem(at: tempURL)
            throw error
        }
    }

    private static func buildZIPLocalHeader(
        nameData: Data,
        method: UInt16,
        dosTime: UInt16,
        dosDate: UInt16,
        crc32: UInt32,
        compressedSize: UInt64,
        uncompressedSize: UInt64
    ) -> Data {
        let needsZ64 = compressedSize >= 0xFFFF_FFFF || uncompressedSize >= 0xFFFF_FFFF
        var extra = Data()
        if needsZ64 {
            BinaryIO.appendLE(&extra, UInt16(0x0001))
            BinaryIO.appendLE(&extra, UInt16(16))
            BinaryIO.appendLE(&extra, uncompressedSize)
            BinaryIO.appendLE(&extra, compressedSize)
        }
        var header = Data(capacity: 30 + nameData.count + extra.count)
        BinaryIO.appendLE(&header, UInt32(0x0403_4B50))
        BinaryIO.appendLE(&header, UInt16(needsZ64 ? 45 : 20))
        BinaryIO.appendLE(&header, UInt16(0x0800))
        BinaryIO.appendLE(&header, method)
        BinaryIO.appendLE(&header, dosTime)
        BinaryIO.appendLE(&header, dosDate)
        BinaryIO.appendLE(&header, crc32)
        BinaryIO.appendLE(&header, UInt32(min(compressedSize, 0xFFFF_FFFF)))
        BinaryIO.appendLE(&header, UInt32(min(uncompressedSize, 0xFFFF_FFFF)))
        BinaryIO.appendLE(&header, UInt16(nameData.count))
        BinaryIO.appendLE(&header, UInt16(extra.count))
        header.append(nameData)
        header.append(extra)
        return header
    }

    private static func streamCompressFileToTemp(
        _ fileURL: URL,
        compress: Bool
    ) throws -> (tempPayloadURL: URL, method: UInt16, crc32: UInt32, compressedSize: UInt64, uncompressedSize: UInt64) {
        let fm = FileManager.default
        let tempURL = ExtendedComicArchiveEngine.extendedTempCacheRoot()
            .appendingPathComponent("zip-payload-\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: tempURL.path, contents: nil) else {
            throw ExtendedFormatError.writeFailed(tempURL.lastPathComponent)
        }

        let inHandle = try FileHandle(forReadingFrom: fileURL)
        defer { try? inHandle.close() }
        let outHandle = try FileHandle(forWritingTo: tempURL)
        defer { try? outHandle.close() }

        var crcState = StreamingCRC32()
        var uncompSize: UInt64 = 0
        var compSize: UInt64 = 0

        if !compress {
            while true {
                guard let chunk = try inHandle.read(upToCount: streamChunkSize), !chunk.isEmpty else { break }
                crcState.update(chunk)
                try outHandle.write(contentsOf: chunk)
                uncompSize += UInt64(chunk.count)
                compSize += UInt64(chunk.count)
            }
            return (tempURL, 0, crcState.finalize(), compSize, uncompSize)
        }

        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }
        UnsafeMutableRawPointer(streamPtr).initializeMemory(
            as: UInt8.self,
            repeating: 0,
            count: MemoryLayout<compression_stream>.size
        )
        guard compression_stream_init(streamPtr, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) != COMPRESSION_STATUS_ERROR else {
            throw ExtendedFormatError.writeFailed("Không thể khởi tạo bộ nén DEFLATE.")
        }
        defer { compression_stream_destroy(streamPtr) }

        let srcBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: streamChunkSize)
        let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: streamChunkSize)
        defer {
            srcBuf.deallocate()
            dstBuf.deallocate()
        }

        var reachedEOF = false
        var finished = false
        while !finished {
            if streamPtr.pointee.src_size == 0 && !reachedEOF {
                if let chunk = try inHandle.read(upToCount: streamChunkSize), !chunk.isEmpty {
                    crcState.update(chunk)
                    uncompSize += UInt64(chunk.count)
                    chunk.copyBytes(to: srcBuf, count: chunk.count)
                    streamPtr.pointee.src_ptr = UnsafePointer(srcBuf)
                    streamPtr.pointee.src_size = chunk.count
                } else {
                    reachedEOF = true
                }
            }
            streamPtr.pointee.dst_ptr = dstBuf
            streamPtr.pointee.dst_size = streamChunkSize
            let flags: Int32 = reachedEOF ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
            let status = compression_stream_process(streamPtr, flags)
            let produced = streamChunkSize - streamPtr.pointee.dst_size
            if produced > 0 {
                let view = Data(bytesNoCopy: UnsafeMutableRawPointer(dstBuf), count: produced, deallocator: .none)
                try outHandle.write(contentsOf: view)
                compSize += UInt64(produced)
            }
            if status == COMPRESSION_STATUS_END {
                finished = true
            } else if status == COMPRESSION_STATUS_ERROR {
                throw ExtendedFormatError.writeFailed("Nén DEFLATE thất bại cho \(fileURL.lastPathComponent).")
            }
        }
        return (tempURL, 8, crcState.finalize(), compSize, uncompSize)
    }

    private static func createTARSync(
        from urls: [URL],
        to destinationURL: URL,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> URL {
        let items = try collectSourceFiles(from: urls)
        guard !items.isEmpty else {
            throw ExtendedFormatError.emptyArchive
        }

        let fm = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let tempURL = parent.appendingPathComponent(".meine-create-tar-\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: tempURL.path, contents: nil) else {
            throw ExtendedFormatError.writeFailed(destinationURL.lastPathComponent)
        }

        let totalBytes = items.reduce(UInt64(0)) { $0 &+ $1.fileSize }
        var processedBytes: UInt64 = 0
        let outHandle = try FileHandle(forWritingTo: tempURL)

        do {
            for (index, item) in items.enumerated() {
                let accessed = item.fileURL.startAccessingSecurityScopedResource()
                defer { if accessed { item.fileURL.stopAccessingSecurityScopedResource() } }

                let nameUTF8 = Array(item.archivePath.utf8)
                let needsPAX = nameUTF8.count > 99
                    || nameUTF8.contains(where: { $0 >= 0x80 })
                    || item.fileSize >= 0o77777777777

                if needsPAX {
                    let paxPayload = buildPAXPayload(path: item.archivePath, size: item.fileSize)
                    let paxHeader = buildTARHeaderBlock(
                        name: "PaxHeaders/\(index)",
                        size: UInt64(paxPayload.count),
                        mtime: item.modificationDate,
                        typeflag: 0x78 // 'x'
                    )
                    try outHandle.write(contentsOf: paxHeader)
                    try outHandle.write(contentsOf: paxPayload)
                    let paxPad = (512 - (paxPayload.count % 512)) % 512
                    if paxPad > 0 {
                        try outHandle.write(contentsOf: Data(count: paxPad))
                    }
                }

                let headerName = String(decoding: nameUTF8.prefix(99), as: UTF8.self)
                let fileHeader = buildTARHeaderBlock(
                    name: headerName,
                    size: item.fileSize,
                    mtime: item.modificationDate,
                    typeflag: 0x30 // '0' regular file
                )
                try outHandle.write(contentsOf: fileHeader)

                let inHandle = try FileHandle(forReadingFrom: item.fileURL)
                defer { try? inHandle.close() }
                var writtenForFile: UInt64 = 0
                while writtenForFile < item.fileSize {
                    let toRead = Int(min(UInt64(streamChunkSize), item.fileSize - writtenForFile))
                    guard let chunk = try inHandle.read(upToCount: toRead), !chunk.isEmpty else { break }
                    try outHandle.write(contentsOf: chunk)
                    writtenForFile += UInt64(chunk.count)
                    processedBytes += UInt64(chunk.count)
                }

                let pad = Int((512 - (writtenForFile % 512)) % 512)
                if pad > 0 {
                    try outHandle.write(contentsOf: Data(count: pad))
                }

                if let onProgress {
                    let frac = totalBytes > 0
                        ? min(0.99, Double(processedBytes) / Double(totalBytes))
                        : Double(index + 1) / Double(items.count)
                    onProgress(frac)
                }
            }

            // Two 512-byte zero EOF blocks
            try outHandle.write(contentsOf: Data(count: 1024))
            try outHandle.close()

            if fm.fileExists(atPath: destinationURL.path) {
                try? fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: tempURL, to: destinationURL)
            onProgress?(1.0)
            return destinationURL
        } catch {
            try? outHandle.close()
            try? fm.removeItem(at: tempURL)
            throw error
        }
    }

    private static func buildPAXPayload(path: String, size: UInt64) -> Data {
        func paxRecord(key: String, value: String) -> Data {
            let tail = " \(key)=\(value)\n"
            let tailBytes = Array(tail.utf8)
            var totalLen = tailBytes.count + 1
            while true {
                let lenStr = "\(totalLen)"
                let candidate = lenStr.utf8.count + tailBytes.count
                if candidate == totalLen {
                    return Data("\(lenStr)\(tail)".utf8)
                }
                totalLen = candidate
            }
        }
        var data = paxRecord(key: "path", value: path)
        if size >= 0o77777777777 {
            data.append(paxRecord(key: "size", value: "\(size)"))
        }
        return data
    }

    private static func buildTARHeaderBlock(name: String, size: UInt64, mtime: Date, typeflag: UInt8) -> Data {
        var block = [UInt8](repeating: 0, count: 512)

        func writeASCII(_ string: String, at offset: Int, maxLen: Int) {
            let bytes = Array(string.utf8.prefix(maxLen))
            for (i, b) in bytes.enumerated() {
                block[offset + i] = b
            }
        }

        func writeOctal(_ value: UInt64, at offset: Int, width: Int) {
            let digits = width - 1
            let oct = String(value, radix: 8)
            let padded = String(repeating: "0", count: max(0, digits - oct.count)) + oct
            let chars = Array(padded.utf8.suffix(digits))
            for (i, b) in chars.enumerated() {
                block[offset + i] = b
            }
            block[offset + width - 1] = 0
        }

        writeASCII(name, at: 0, maxLen: 100)
        writeOctal(0o644, at: 100, width: 8)
        writeOctal(0, at: 108, width: 8)
        writeOctal(0, at: 116, width: 8)

        if size < 0o77777777777 {
            writeOctal(size, at: 124, width: 12)
        } else {
            // GNU base-256 size encoding
            block[124] = 0x80
            var v = size
            for i in stride(from: 135, through: 125, by: -1) {
                block[i] = UInt8(v & 0xFF)
                v >>= 8
            }
        }

        let unixTime = UInt64(max(0, Int64(mtime.timeIntervalSince1970)))
        writeOctal(unixTime, at: 136, width: 12)

        // Checksum field filled with spaces during computation
        for i in 148..<156 { block[i] = 0x20 }
        block[156] = typeflag
        writeASCII("ustar", at: 257, maxLen: 6)
        block[263] = 0x30 // '0'
        block[264] = 0x30 // '0'

        let sum = block.reduce(0) { $0 + Int($1) }
        writeOctal(UInt64(sum), at: 148, width: 7)
        block[155] = 0x20

        return Data(block)
    }

    private static func validatePartContinuity(parts: [URL]) throws {
        guard parts.count >= 2 else { return }
        if let regex = try? NSRegularExpression(pattern: #"\.(\d{3,4})$"#) {
            let nums = parts.compactMap { part -> Int? in
                let name = part.lastPathComponent
                guard let m = regex.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) else {
                    return nil
                }
                return Int((name as NSString).substring(with: m.range(at: 1)))
            }
            if nums.count == parts.count, let first = nums.first {
                for (offset, num) in nums.enumerated() {
                    let expected = first + offset
                    if num != expected {
                        throw ExtendedFormatError.splitVolumeIncomplete("Thiếu phần số .\(String(format: "%03d", expected))")
                    }
                }
            }
        }
    }

    private static func inferredJoinedFileName(from firstPart: URL) -> String {
        let name = firstPart.lastPathComponent
        if let regex = try? NSRegularExpression(pattern: #"^(.+)\.\d{3,4}$"#),
           let m = regex.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) {
            let base = (name as NSString).substring(with: m.range(at: 1))
            return base.isEmpty ? "joined.zip" : base
        }
        if let regex = try? NSRegularExpression(pattern: #"^(.+)\.part\d+\.rar$"#, options: .caseInsensitive),
           let m = regex.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) {
            return (name as NSString).substring(with: m.range(at: 1)) + ".rar"
        }
        if let regex = try? NSRegularExpression(pattern: #"^(.+)\.z\d{2,3}$"#, options: .caseInsensitive),
           let m = regex.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) {
            return (name as NSString).substring(with: m.range(at: 1)) + ".zip"
        }
        return name
    }

    private static func encodeDOSTimeAndDate(_ date: Date) -> (time: UInt16, date: UInt16) {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, c.year ?? 2026))
        let month = max(1, min(12, c.month ?? 1))
        let day = max(1, min(31, c.day ?? 1))
        let hour = max(0, min(23, c.hour ?? 0))
        let minute = max(0, min(59, c.minute ?? 0))
        let second = max(0, min(59, c.second ?? 0))
        let dosTime = UInt16((hour << 11) | (minute << 5) | (second >> 1))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

// MARK: - Private Shared Binary, CRC32 & Markup Utilities

private struct StreamingCRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    private var state: UInt32 = 0xFFFF_FFFF

    mutating func update(_ data: Data) {
        data.withUnsafeBytes { raw in
            for byte in raw {
                let idx = Int((state ^ UInt32(byte)) & 0xFF)
                state = Self.table[idx] ^ (state >> 8)
            }
        }
    }

    func finalize() -> UInt32 {
        state ^ 0xFFFF_FFFF
    }
}

private enum BinaryIO {
    static func readBEUInt16(_ data: Data, at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        let s = data.startIndex + offset
        return (UInt16(data[s]) << 8) | UInt16(data[s + 1])
    }

    static func readBEUInt32(_ data: Data, at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        let s = data.startIndex + offset
        return (UInt32(data[s]) << 24)
            | (UInt32(data[s + 1]) << 16)
            | (UInt32(data[s + 2]) << 8)
            | UInt32(data[s + 3])
    }

    static func readLEUInt16(_ data: Data, at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        let s = data.startIndex + offset
        return UInt16(data[s]) | (UInt16(data[s + 1]) << 8)
    }

    static func readLEUInt32(_ data: Data, at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        let s = data.startIndex + offset
        return UInt32(data[s])
            | (UInt32(data[s + 1]) << 8)
            | (UInt32(data[s + 2]) << 16)
            | (UInt32(data[s + 3]) << 24)
    }

    static func readLEUInt64(_ data: Data, at offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        let lo = UInt64(readLEUInt32(data, at: offset))
        let hi = UInt64(readLEUInt32(data, at: offset + 4))
        return lo | (hi << 32)
    }

    static func appendLE<T: FixedWidthInteger>(_ data: inout Data, _ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}

private enum MarkupCleaner {
    private static let emptyLineRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<empty-line\b[^>]*/?>"#,
        options: .caseInsensitive
    )
    private static let brRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<br\b[^>]*/?>"#,
        options: .caseInsensitive
    )
    private static let verseCloseRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"</v>"#,
        options: .caseInsensitive
    )
    private static let blockCloseRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"</(?:p|div|section|article|h[1-6]|li|tr|blockquote|title|subtitle|epigraph|cite|stanza)>"#,
        options: .caseInsensitive
    )
    private static let tagStripRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<[^>]+>"#,
        options: []
    )
    private static let numericEntityRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"&#(x?[0-9A-Fa-f]+);"#,
        options: []
    )
    private static let trailingSpacesRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"[ \t]+\n"#,
        options: []
    )
    private static let excessNewlinesRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\n{3,}"#,
        options: []
    )

    private static let namedEntities: [(String, String)] = [
        ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"),
        ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"),
        ("&mdash;", "—"), ("&ndash;", "–"), ("&hellip;", "…"),
        ("&ldquo;", "“"), ("&rdquo;", "”"), ("&lsquo;", "‘"), ("&rsquo;", "’"),
        ("&laquo;", "«"), ("&raquo;", "»")
    ]

    static func htmlToPlainText(_ raw: String) -> String {
        var s = raw
        if s.contains("<") {
            s = replace(emptyLineRegex, in: s, with: "\n\n")
            s = replace(brRegex, in: s, with: "\n")
            s = replace(verseCloseRegex, in: s, with: "\n")
            s = replace(blockCloseRegex, in: s, with: "\n\n")
            s = replace(tagStripRegex, in: s, with: "")
        }
        if s.contains("&") {
            for (entity, replacement) in namedEntities {
                s = s.replacingOccurrences(of: entity, with: replacement)
            }
            if let numRx = numericEntityRegex {
                let mutable = NSMutableString(string: s)
                let matches = numRx.matches(in: s, range: NSRange(location: 0, length: mutable.length))
                for m in matches.reversed() {
                    let token = mutable.substring(with: m.range(at: 1))
                    let code: UInt32? = token.lowercased().hasPrefix("x")
                        ? UInt32(token.dropFirst(), radix: 16)
                        : UInt32(token, radix: 10)
                    if let code, let scalar = UnicodeScalar(code) {
                        mutable.replaceCharacters(in: m.range, with: String(scalar))
                    }
                }
                s = mutable as String
            }
            s = s.replacingOccurrences(of: "&amp;", with: "&")
        }
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        s = replace(trailingSpacesRegex, in: s, with: "\n")
        s = replace(excessNewlinesRegex, in: s, with: "\n\n")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replace(_ regex: NSRegularExpression?, in text: String, with template: String) -> String {
        guard let regex else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }
}
