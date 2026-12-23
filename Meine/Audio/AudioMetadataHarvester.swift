import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import UIKit

/// Lightweight harvested track metadata extracted via HTTP Byte-Range / local AVURLAsset
/// so source catalog covers, titles, artists, albums, and durations populate immediately without downloading full audio files.
struct HarvestedAudioMetadata: Sendable {
    var title: String?
    var artist: String?
    var album: String?
    var duration: Double?
    var coverURL: String?
    var hasEmbeddedLyrics: Bool
    var embeddedLyricsText: String?
}

actor AudioMetadataHarvester {
    static let shared = AudioMetadataHarvester()

    private let maxConcurrent = 3
    private var activeCount = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var inFlight: Set<String> = []
    private var completedKeys: Set<String> = []

    private func acquireSlot() async {
        if activeCount < maxConcurrent {
            activeCount += 1
            return
        }
        await withCheckedContinuation { cont in
            waiters.append(cont)
        }
    }

    private func releaseSlot() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            activeCount = max(0, activeCount - 1)
        }
    }

    /// Returns `false` if `urlString` points to a local cached artwork file that has been evicted or removed.
    nonisolated static func artworkFileExists(for urlString: String?) -> Bool {
        guard let urlString, !urlString.isEmpty else { return false }
        guard let url = MediaLocator.url(for: urlString) else { return false }
        if !url.isFileURL { return true }
        return FileManager.default.fileExists(atPath: url.path)
    }

    private var artworkDirectoryURL: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("meine-artwork-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func stableHash(for item: CatalogItem) -> String {
        let raw = "\(item.id)|\(item.streamURL ?? "")"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func cachedArtworkURL(for item: CatalogItem) -> URL? {
        let file = artworkDirectoryURL.appendingPathComponent("\(stableHash(for: item)).jpg")
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file
    }

    func usageBytes() -> Int {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: artworkDirectoryURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        return urls.reduce(0) { acc, u in
            acc + ((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    func clearAll() {
        let fm = FileManager.default
        if let urls = try? fm.contentsOfDirectory(at: artworkDirectoryURL, includingPropertiesForKeys: nil) {
            for u in urls { try? fm.removeItem(at: u) }
        }
        inFlight.removeAll()
        completedKeys.removeAll()
    }

    /// Reads MP4/ID3/FLAC metadata headers (cover art, title, artist, album, duration, embedded lyrics)
    /// using local file / cached track / HTTP Byte-Range AVURLAsset with strict concurrency throttling & bandwidth gating.
    func harvest(item: CatalogItem, force: Bool = false) async -> HarvestedAudioMetadata? {
        guard item.kind == .music else { return nil }
        // Never compete with active cinema/audio streaming or spam rate-limited Cloud/Drive APIs!
        if !force && PlaybackBandwidthGate.isActive { return nil }
        if let raw = item.streamURL {
            if raw.lowercased().hasPrefix("meine-cloud://") { return nil }
            if let u = MediaLocator.url(for: raw),
               !u.isFileURL,
               (DrivePublicResolver.isGoogleDriveDownloadURL(u) || CloudMediaTypeSniffer.isCloudHost(u)) {
                return nil
            }
        }
        let key = stableHash(for: item)
        let hasValidCover = Self.artworkFileExists(for: item.coverURL)
        if !force && hasValidCover && item.duration != nil {
            return nil
        }
        if !force && completedKeys.contains(key) {
            if let existingArt = cachedArtworkURL(for: item) {
                return HarvestedAudioMetadata(
                    title: nil,
                    artist: nil,
                    album: nil,
                    duration: nil,
                    coverURL: existingArt.absoluteString,
                    hasEmbeddedLyrics: false,
                    embeddedLyricsText: nil
                )
            }
            return nil
        }
        guard inFlight.insert(key).inserted else { return nil }
        defer { inFlight.remove(key) }

        await acquireSlot()
        defer { releaseSlot() }
        if Task.isCancelled || (!force && PlaybackBandwidthGate.isActive) { return nil }

        let assetURL: URL?
        if let cachedLocal = await AudioStreamCache.shared.cachedURL(for: item) {
            assetURL = cachedLocal
        } else if let raw = item.streamURL, let url = MediaLocator.url(for: raw) {
            assetURL = url
        } else {
            assetURL = nil
        }
        guard let assetURL else { return nil }

        let asset: AVURLAsset
        if assetURL.isFileURL {
            guard await LocalFileAccessHelper.ensureLocalReady(assetURL, timeoutSeconds: 6) else { return nil }
            asset = AVURLAsset(url: assetURL)
        } else {
            var baseOpts: [String: Any] = [
                "AVURLAssetHTTPUserAgentKey": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15"
            ]
            if let mime = AudioFormatSupport.mimeType(forBadge: item.badge, url: assetURL) {
                baseOpts["AVURLAssetOverrideMIMETypeKey"] = mime
            }
            let opts = CloudHTTPAuthRegistry.shared.avAssetOptions(for: assetURL, base: baseOpts)
            asset = AVURLAsset(url: assetURL, options: opts)
        }

        var title: String?
        var artist: String?
        var album: String?
        var artworkData: Data?
        var durationSec: Double?
        var embeddedLyrics: String?

        if let dur = try? await asset.load(.duration) {
            let secs = dur.seconds
            if secs.isFinite && secs > 1 && secs < 36_000 {
                durationSec = secs
            }
        }

        if let common = try? await asset.load(.commonMetadata) {
            for meta in common {
                guard let ck = meta.commonKey else { continue }
                switch ck {
                case .commonKeyTitle:
                    if title == nil { title = try? await meta.load(.stringValue) }
                case .commonKeyArtist:
                    if artist == nil { artist = try? await meta.load(.stringValue) }
                case .commonKeyAlbumName:
                    if album == nil { album = try? await meta.load(.stringValue) }
                case .commonKeyArtwork:
                    if artworkData == nil { artworkData = try? await meta.load(.dataValue) }
                default:
                    break
                }
            }
        }

        if let l = try? await asset.load(.lyrics),
           !l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            embeddedLyrics = l
        } else if let formats = try? await asset.load(.availableMetadataFormats) {
            outer: for format in formats {
                guard let items = try? await asset.loadMetadata(for: format) else { continue }
                for m in items {
                    let idRaw = (m.identifier?.rawValue ?? "").lowercased()
                    let keyRaw = (m.key as? String)?.lowercased() ?? ""
                    if idRaw.contains("lyr") || idRaw.contains("uslt") || idRaw.contains("sylt") || keyRaw.contains("lyr") || keyRaw.contains("uslt") {
                        if let txt = try? await m.load(.stringValue),
                           !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            embeddedLyrics = txt
                            break outer
                        }
                    }
                }
            }
        }

        var savedCoverURL: String? = cachedArtworkURL(for: item)?.absoluteString
        if let rawArt = artworkData, let resized = Self.compressedThumbnailJPEG(from: rawArt, maxDimension: 480) {
            let dest = artworkDirectoryURL.appendingPathComponent("\(key).jpg")
            do {
                try resized.write(to: dest, options: .atomic)
                savedCoverURL = dest.absoluteString
            } catch {
                // ignore write failure
            }
        }

        if let lyr = embeddedLyrics, !lyr.isEmpty {
            try? await LRUDiskCache.shared.put(key: "embedded-lyrics:\(item.id)", data: Data(lyr.utf8))
        }

        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAlbum = album?.trimmingCharacters(in: .whitespacesAndNewlines)

        let hasAny = !(cleanTitle?.isEmpty ?? true)
            || !(cleanArtist?.isEmpty ?? true)
            || !(cleanAlbum?.isEmpty ?? true)
            || durationSec != nil
            || savedCoverURL != nil
            || embeddedLyrics != nil
        guard hasAny else { return nil }

        // Only mark completed once at least one metadata field succeeded so transient network failures retry cleanly.
        completedKeys.insert(key)

        return HarvestedAudioMetadata(
            title: (cleanTitle?.isEmpty ?? true) ? nil : cleanTitle,
            artist: (cleanArtist?.isEmpty ?? true) ? nil : cleanArtist,
            album: (cleanAlbum?.isEmpty ?? true) ? nil : cleanAlbum,
            duration: durationSec,
            coverURL: savedCoverURL,
            hasEmbeddedLyrics: embeddedLyrics != nil,
            embeddedLyricsText: embeddedLyrics
        )
    }

    private static func compressedThumbnailJPEG(from data: Data, maxDimension: CGFloat) -> Data? {
        let cfData = data as CFData
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let src = CGImageSourceCreateWithData(cfData, sourceOpts as CFDictionary) {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(max(64, maxDimension.rounded()))
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                return UIImage(cgImage: cg).jpegData(compressionQuality: 0.84)
            }
        }
        guard let image = UIImage(data: data) else { return nil }
        return image.jpegData(compressionQuality: 0.84)
    }
}
