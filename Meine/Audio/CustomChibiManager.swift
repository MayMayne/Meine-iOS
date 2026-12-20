import CoreGraphics
import Foundation
import Observation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - User-Imported Transparent PNG Chibi Sprite Profile & Manager

struct CustomChibiProfile: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var frameFileNames: [String]
    var scale: Double
    var bounceHeight: Double
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        name: String,
        frameFileNames: [String],
        scale: Double = 1.0,
        bounceHeight: Double = 1.0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.frameFileNames = frameFileNames
        self.scale = min(max(scale, 0.7), 1.65)
        self.bounceHeight = min(max(bounceHeight, 0.35), 1.65)
        self.createdAt = createdAt
    }
}

@MainActor
@Observable
final class CustomChibiManager {
    static let shared = CustomChibiManager()

    private static let maxCachedPacks = 8

    private(set) var profiles: [CustomChibiProfile] = []
    private(set) var cacheRevision: UInt64 = 0
    @ObservationIgnored private var frameImageCache: [String: [UIImage]] = [:]
    @ObservationIgnored private var cacheOrder: [String] = []
    @ObservationIgnored private var warmingProfileIDs: Set<String> = []

    private init() {
        loadManifest()
        ThermalGovernor.registerReliefHandler { [weak self] tier, didEnterBackground in
            if didEnterBackground || tier >= .critical {
                Task { @MainActor [weak self] in
                    self?.purgeFrameCache()
                }
            }
        }
    }

    static func storageRoot() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Meine/Chibis", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func manifestURL() -> URL {
        storageRoot().appendingPathComponent("manifest.json")
    }

    func profile(for id: String?) -> CustomChibiProfile? {
        guard let id, !id.isEmpty else { return nil }
        return profiles.first(where: { $0.id == id })
    }

    func purgeFrameCache() {
        frameImageCache.removeAll(keepingCapacity: false)
        cacheOrder.removeAll(keepingCapacity: false)
        warmingProfileIDs.removeAll(keepingCapacity: false)
    }

    private func touchCacheOrder(_ id: String) {
        cacheOrder.removeAll { $0 == id }
        cacheOrder.append(id)
    }

    private func storeCachedFrames(_ images: [UIImage], for id: String) {
        frameImageCache[id] = images
        touchCacheOrder(id)
        while cacheOrder.count > Self.maxCachedPacks {
            let evictedID = cacheOrder.removeFirst()
            frameImageCache.removeValue(forKey: evictedID)
        }
    }

    /// Returns cached transparent `UIImage` sprite frames immediately without blocking `@MainActor`.
    /// On a cache miss, schedules a single off-main `Task.detached` decode and bumps `cacheRevision` when ready.
    func frames(for id: String?) -> [UIImage] {
        _ = cacheRevision
        guard let id, !id.isEmpty else { return [] }
        if let hit = frameImageCache[id], !hit.isEmpty {
            touchCacheOrder(id)
            return hit
        }
        guard let prof = profile(for: id), !prof.frameFileNames.isEmpty else { return [] }
        if warmingProfileIDs.insert(id).inserted {
            let fileNames = prof.frameFileNames
            let dir = Self.storageRoot().appendingPathComponent(prof.id, isDirectory: true)
            Task.detached(priority: .userInitiated) {
                let loaded: [UIImage] = fileNames.compactMap { fname in
                    let url = dir.appendingPathComponent(fname)
                    guard let data = try? Data(contentsOf: url),
                          let img = UIImage(data: data) else { return nil }
                    return img.preparingForDisplay() ?? img
                }
                await MainActor.run {
                    let mgr = CustomChibiManager.shared
                    mgr.warmingProfileIDs.remove(id)
                    guard mgr.profiles.contains(where: { $0.id == id }) else { return }
                    if !loaded.isEmpty {
                        mgr.storeCachedFrames(loaded, for: id)
                        mgr.cacheRevision &+= 1
                    }
                }
            }
        }
        return []
    }

    /// Imports a user-supplied transparent PNG/WebP sprite, trims empty transparent border padding,
    /// preserves 100% alpha transparency (NEVER flattens to opaque JPEG), and saves it persistently.
    @discardableResult
    func importTransparentPNG(data: Data, name: String) throws -> CustomChibiProfile {
        guard let pngData = Self.preserveAlphaPNGData(from: data, maxDimension: 256) else {
            throw NSError(
                domain: "app.meine.chibi",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Không đọc được ảnh PNG tách nền. Hãy chọn tệp ảnh PNG hoặc WebP hợp lệ."]
            )
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? "Chibi #\(profiles.count + 1)" : String(cleanName.prefix(24))
        let id = UUID().uuidString
        let dir = Self.storageRoot().appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileName = "frame_0.png"
        try pngData.write(to: dir.appendingPathComponent(fileName), options: .atomic)

        let profile = CustomChibiProfile(
            id: id,
            name: finalName,
            frameFileNames: [fileName],
            scale: 1.0,
            bounceHeight: 1.0
        )
        profiles.insert(profile, at: 0)
        if let img = UIImage(data: pngData) {
            storeCachedFrames([img], for: id)
            cacheRevision &+= 1
        }
        saveManifest()
        return profile
    }

    /// Appends an extra animation frame (e.g. walk/hop frame 2) to an existing custom Chibi profile.
    func appendFrame(data: Data, to profileID: String) throws {
        guard let idx = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        guard let pngData = Self.preserveAlphaPNGData(from: data, maxDimension: 256) else {
            throw NSError(
                domain: "app.meine.chibi",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Ảnh khung hình không hợp lệ."]
            )
        }
        let dir = Self.storageRoot().appendingPathComponent(profileID, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let nextIdx = profiles[idx].frameFileNames.count
        let fileName = "frame_\(nextIdx).png"
        try pngData.write(to: dir.appendingPathComponent(fileName), options: .atomic)
        profiles[idx].frameFileNames.append(fileName)
        frameImageCache.removeValue(forKey: profileID)
        cacheOrder.removeAll { $0 == profileID }
        warmingProfileIDs.remove(profileID)
        cacheRevision &+= 1
        saveManifest()
    }

    func update(id: String, name: String? = nil, scale: Double? = nil, bounceHeight: Double? = nil) {
        guard let idx = profiles.firstIndex(where: { $0.id == id }) else { return }
        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { profiles[idx].name = String(trimmed.prefix(24)) }
        }
        if let scale { profiles[idx].scale = min(max(scale, 0.7), 1.65) }
        if let bounceHeight { profiles[idx].bounceHeight = min(max(bounceHeight, 0.35), 1.65) }
        saveManifest()
    }

    func delete(id: String) {
        profiles.removeAll { $0.id == id }
        frameImageCache.removeValue(forKey: id)
        cacheOrder.removeAll { $0 == id }
        warmingProfileIDs.remove(id)
        cacheRevision &+= 1
        let dir = Self.storageRoot().appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        saveManifest()
    }

    /// Decodes image data, auto-trims fully transparent outer padding so feet rest flush on lyric baseline,
    /// scales proportionally to `maxDimension` with `opaque = false`, and encodes clean RGBA PNG data.
    nonisolated static func preserveAlphaPNGData(from data: Data, maxDimension: CGFloat = 256) -> Data? {
        guard let rawImage = UIImage(data: data) else { return nil }
        let normalized = normalizeOrientationPreservingAlpha(rawImage)
        let trimmed = trimTransparentMargins(normalized) ?? normalized

        let maxSide = max(trimmed.size.width, trimmed.size.height)
        guard maxSide > 0 else { return nil }
        let scale = min(1.0, maxDimension / maxSide)
        let outSize = CGSize(
            width: max(16, (trimmed.size.width * scale).rounded()),
            height: max(16, (trimmed.size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let finalImg = UIGraphicsImageRenderer(size: outSize, format: format).image { _ in
            trimmed.draw(in: CGRect(origin: .zero, size: outSize))
        }
        return finalImg.pngData()
    }

    nonisolated private static func normalizeOrientationPreservingAlpha(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up, image.cgImage != nil { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    /// Trims fully transparent (`alpha < 8`) margins around a transparent PNG sprite so it aligns tightly on lyric text.
    nonisolated private static func trimTransparentMargins(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let w = cg.width
        let h = cg.height
        guard w >= 4, h >= 4, w * h <= 4_000_000 else { return image }

        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let rowOff = y * w * 4
            for x in 0..<w {
                if pixels[rowOff + x * 4 + 3] >= 8 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return image }
        let pad = 2
        let rx0 = max(0, minX - pad)
        let ry0 = max(0, minY - pad)
        let rx1 = min(w - 1, maxX + pad)
        let ry1 = min(h - 1, maxY + pad)
        let cropRect = CGRect(x: rx0, y: ry0, width: rx1 - rx0 + 1, height: ry1 - ry0 + 1)
        guard let cropped = cg.cropping(to: cropRect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: .up)
    }

    private func loadManifest() {
        guard let data = try? Data(contentsOf: Self.manifestURL()),
              let decoded = try? JSONDecoder().decode([CustomChibiProfile].self, from: data) else {
            return
        }
        profiles = decoded
    }

    private func saveManifest() {
        if let encoded = try? JSONEncoder().encode(profiles) {
            try? encoded.write(to: Self.manifestURL(), options: .atomic)
        }
    }
}

/// Subtle transparency checkerboard preview backdrop so users immediately see that their imported PNG has a clean alpha channel.
struct TransparentCheckerboardBackdrop: View {
    var tileSize: CGFloat = 6

    var body: some View {
        Canvas { ctx, size in
            let cols = Int(ceil(size.width / tileSize))
            let rows = Int(ceil(size.height / tileSize))
            for r in 0..<rows {
                for c in 0..<cols {
                    let isLight = (r + c).isMultiple(of: 2)
                    let rect = CGRect(x: CGFloat(c) * tileSize, y: CGFloat(r) * tileSize, width: tileSize, height: tileSize)
                    ctx.fill(Path(rect), with: .color(isLight ? Color.white.opacity(0.18) : Color.black.opacity(0.16)))
                }
            }
        }
    }
}
