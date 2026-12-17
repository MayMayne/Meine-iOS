import CoreGraphics
import CoreImage
import CoreText
import Foundation

// MARK: - High-Speed Rendering Cache for Lyrics Video Studio (v5.62)
// Thread-safe shared cache for concurrent frame rendering (export workers & live preview).
// Static pre-baked fields are populated once before the parallel export loop and read-only during rendering.

final class LyricsVideoRenderCache: @unchecked Sendable {

    // MARK: - Nested Cache Boxes

    final class CGImageBox: @unchecked Sendable {
        let image: CGImage
        let originOffset: CGPoint
        let logicalSize: CGSize

        init(image: CGImage, originOffset: CGPoint = .zero, logicalSize: CGSize? = nil) {
            self.image = image
            self.originOffset = originOffset
            self.logicalSize = logicalSize ?? CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
        }
    }

    final class CTLineBox: @unchecked Sendable {
        let line: CTLine
        let width: CGFloat

        init(line: CTLine) {
            self.line = line
            self.width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
    }

    final class WrappedLinesBox: @unchecked Sendable {
        let lines: [CTLine]

        init(lines: [CTLine]) {
            self.lines = lines
        }
    }

    // MARK: - Shared Immutable Graphics Resources

    static let sharedColorSpace: CGColorSpace = CGColorSpaceCreateDeviceRGB()
    static let sharedGrayColorSpace: CGColorSpace = CGColorSpaceCreateDeviceGray()
    static let sharedCIContext: CIContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false,
        .priorityRequestLow: false
    ])

    private static let fallbackWhiteColor: CGColor = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

    static func cgColor(from rgba: LyricsVideoRGBA) -> CGColor {
        CGColor(
            colorSpace: sharedColorSpace,
            components: [CGFloat(rgba.r), CGFloat(rgba.g), CGFloat(rgba.b), CGFloat(rgba.a)]
        ) ?? fallbackWhiteColor
    }

    static func colorKey(_ rgba: LyricsVideoRGBA) -> UInt32 {
        let r = UInt32(min(255, max(0, Int((rgba.r * 255.0).rounded()))))
        let g = UInt32(min(255, max(0, Int((rgba.g * 255.0).rounded()))))
        let b = UInt32(min(255, max(0, Int((rgba.b * 255.0).rounded()))))
        let a = UInt32(min(255, max(0, Int((rgba.a * 255.0).rounded()))))
        return (r << 24) | (g << 16) | (b << 8) | a
    }

    static func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
        guard rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0 else {
            return CGPath(rect: .zero, transform: nil)
        }
        let maxR = min(rect.width, rect.height) * 0.5
        let r = radius.isFinite ? max(0, min(radius, maxR)) : 0
        if r <= 0.001 {
            return CGPath(rect: rect, transform: nil)
        }
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    static func makeBitmapContext(width: Int, height: Int, alphaOnly: Bool = false) -> CGContext? {
        guard width > 0, height > 0, width <= 16384, height <= 16384 else { return nil }
        if alphaOnly {
            return CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: sharedGrayColorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        }
        return CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: sharedColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
    }

    // MARK: - Pre-Composited Static Storage (Set Once Before Export Loop)

    var bakedStaticBackground: CGImage?
    var bakedStaticBackgroundBGRA: Data?
    var bakedStaticBackgroundBytesPerRow: Int = 0
    var pregradedClipImages: [Int: CGImage] = [:]
    var bakedStaticOverlay: CGImage?

    // MARK: - Thread-Safe Caches

    private let grainLock = NSLock()
    private var grainTiles: [CGImage?] = Array(repeating: nil, count: 4)

    private let spriteCache: NSCache<NSString, CGImageBox> = {
        let c = NSCache<NSString, CGImageBox>()
        c.countLimit = 96
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private let ctLineCache: NSCache<NSString, CTLineBox> = {
        let c = NSCache<NSString, CTLineBox>()
        c.countLimit = 192
        return c
    }()

    private let wrappedLinesCache: NSCache<NSString, WrappedLinesBox> = {
        let c = NSCache<NSString, WrappedLinesBox>()
        c.countLimit = 96
        return c
    }()

    init() {}

    // MARK: - Tileable Film Grain Sprites

    func grainTile(variant: Int) -> CGImage {
        let idx = variant & 3
        grainLock.lock()
        if let existing = grainTiles[idx] {
            grainLock.unlock()
            return existing
        }
        grainLock.unlock()

        let generated = Self.buildGrainTile(variant: idx)

        grainLock.lock()
        if let raced = grainTiles[idx] {
            grainLock.unlock()
            return raced
        }
        grainTiles[idx] = generated
        grainLock.unlock()
        return generated
    }

    private static func buildGrainTile(variant: Int) -> CGImage {
        let side = 256
        guard let ctx = makeBitmapContext(width: side, height: side),
              let raw = ctx.data else {
            preconditionFailure("LyricsVideoRenderCache: failed to allocate 256x256 grain tile")
        }
        let bpr = ctx.bytesPerRow
        let ptr = raw.bindMemory(to: UInt8.self, capacity: bpr * side)
        var seed = UInt64(variant + 1) &* 0x9E37_79B9_7F4A_7C15 &+ 0xBF58_476D_1CE4_E5B9
        for y in 0..<side {
            let rowOffset = y * bpr
            for x in 0..<side {
                seed &+= 0x9E37_79B9_7F4A_7C15
                var z = seed
                z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                z = z ^ (z >> 31)
                let b0 = Int(z & 0xFF)
                let b1 = Int((z >> 8) & 0xFF)
                // Triangular noise centered at 0; independent per pixel for seamless tiling.
                let dev = b0 + b1 - 255
                let mag = dev < 0 ? -dev : dev
                let px = rowOffset + x * 4
                if mag > 72 {
                    let norm = Double(mag - 72) / 183.0
                    let alpha = UInt8(min(255, Int(norm * 72.0)))
                    let lum: UInt8 = dev > 0 ? alpha : 0 // premultiplied BGRA monochrome
                    ptr[px] = lum
                    ptr[px + 1] = lum
                    ptr[px + 2] = lum
                    ptr[px + 3] = alpha
                } else {
                    ptr[px] = 0
                    ptr[px + 1] = 0
                    ptr[px + 2] = 0
                    ptr[px + 3] = 0
                }
            }
        }
        guard let image = ctx.makeImage() else {
            preconditionFailure("LyricsVideoRenderCache: failed to create 256x256 grain tile CGImage")
        }
        return image
    }

    // MARK: - Bounded LRU Sprite Cache

    func cachedSprite(forKey key: String) -> CGImageBox? {
        spriteCache.object(forKey: key as NSString)
    }

    func storeSprite(
        _ image: CGImage,
        originOffset: CGPoint = .zero,
        logicalSize: CGSize? = nil,
        forKey key: String
    ) {
        let box = CGImageBox(image: image, originOffset: originOffset, logicalSize: logicalSize)
        let cost = max(1, image.width * image.height * 4)
        spriteCache.setObject(box, forKey: key as NSString, cost: cost)
    }

    func sprite(
        forKey key: String,
        originOffset: CGPoint = .zero,
        logicalSize: CGSize? = nil,
        build: () -> CGImage?
    ) -> CGImageBox? {
        let nsKey = key as NSString
        if let existing = spriteCache.object(forKey: nsKey) {
            return existing
        }
        guard let image = build() else { return nil }
        if let raced = spriteCache.object(forKey: nsKey) {
            return raced
        }
        let box = CGImageBox(image: image, originOffset: originOffset, logicalSize: logicalSize)
        let cost = max(1, image.width * image.height * 4)
        spriteCache.setObject(box, forKey: nsKey, cost: cost)
        return box
    }

    // MARK: - Bounded CTLine & Wrapped-Lines Caches

    func ctLine(forKey key: String, build: () -> CTLine) -> CTLineBox {
        let nsKey = key as NSString
        if let existing = ctLineCache.object(forKey: nsKey) {
            return existing
        }
        let built = CTLineBox(line: build())
        if let raced = ctLineCache.object(forKey: nsKey) {
            return raced
        }
        ctLineCache.setObject(built, forKey: nsKey)
        return built
    }

    func wrappedLines(forKey key: String, build: () -> [CTLine]) -> [CTLine] {
        let nsKey = key as NSString
        if let existing = wrappedLinesCache.object(forKey: nsKey) {
            return existing.lines
        }
        let built = WrappedLinesBox(lines: build())
        if let raced = wrappedLinesCache.object(forKey: nsKey) {
            return raced.lines
        }
        wrappedLinesCache.setObject(built, forKey: nsKey)
        return built.lines
    }

    // MARK: - Cleanup

    func clear() {
        spriteCache.removeAllObjects()
        ctLineCache.removeAllObjects()
        wrappedLinesCache.removeAllObjects()
        grainLock.lock()
        grainTiles = Array(repeating: nil, count: 4)
        grainLock.unlock()
        bakedStaticBackground = nil
        bakedStaticBackgroundBGRA = nil
        bakedStaticBackgroundBytesPerRow = 0
        pregradedClipImages.removeAll()
        bakedStaticOverlay = nil
    }
}
