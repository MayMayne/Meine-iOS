import Accelerate
import AVFoundation
import AVKit
import CoreGraphics
import CoreMedia
import CoreText
import CoreVideo
import Foundation
import Observation
import os
import SwiftUI
import UIKit

// MARK: - Lock-Protected Sendable Snapshots (Safe for Synchronous nonisolated PiP Delegate Callbacks)

struct MusicPiPPlaybackSnapshot: Sendable, Equatable {
    var isPlaying: Bool = false
    var anchorSeconds: Double = 0
    var anchorHostTime: Double = 0
    var duration: Double = 0
    var rate: Double = 1.0

    func currentTrackSeconds(atHostTime hostNow: Double) -> Double {
        let base = anchorSeconds.isFinite ? max(0, anchorSeconds) : 0
        guard isPlaying, rate > 0 else {
            return duration > 0 ? min(base, duration) : base
        }
        let elapsedSinceAnchor = max(0, hostNow - anchorHostTime)
        let projected = base + elapsedSinceAnchor * rate
        if duration > 0 && duration.isFinite {
            return min(max(0, projected), duration)
        }
        return max(0, projected)
    }

    /// Host-clock anchored playback time range required by `AVPictureInPictureSampleBufferPlaybackDelegate`.
    func playbackTimeRange(atHostTime hostNow: Double) -> CMTimeRange {
        let elapsed = currentTrackSeconds(atHostTime: hostNow)
        let safeDuration = max(duration.isFinite ? duration : 0, max(elapsed + 1.0, 1.0))
        let startHost = hostNow - elapsed
        return CMTimeRange(
            start: CMTime(seconds: startHost, preferredTimescale: 600),
            duration: CMTime(seconds: safeDuration, preferredTimescale: 600)
        )
    }
}

struct MusicPiPColorRGBA: Sendable, Equatable {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat
    var a: CGFloat

    init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(uiColor: UIColor) {
        var rr: CGFloat = 0
        var gg: CGFloat = 0
        var bb: CGFloat = 0
        var aa: CGFloat = 1
        let resolved = uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        if resolved.getRed(&rr, green: &gg, blue: &bb, alpha: &aa) {
            self.r = rr; self.g = gg; self.b = bb; self.a = aa
        } else {
            var white: CGFloat = 0.5
            resolved.getWhite(&white, alpha: &aa)
            self.r = white; self.g = white; self.b = white; self.a = aa
        }
    }

    init(color: Color, traitStyle: UIUserInterfaceStyle) {
        var rr: CGFloat = 0
        var gg: CGFloat = 0
        var bb: CGFloat = 0
        var aa: CGFloat = 1
        let ui = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: traitStyle))
        if ui.getRed(&rr, green: &gg, blue: &bb, alpha: &aa) {
            self.r = rr; self.g = gg; self.b = bb; self.a = aa
        } else {
            var white: CGFloat = 0.5
            ui.getWhite(&white, alpha: &aa)
            self.r = white; self.g = white; self.b = white; self.a = aa
        }
    }

    var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    func withAlpha(_ alpha: CGFloat) -> MusicPiPColorRGBA {
        MusicPiPColorRGBA(r, g, b, alpha)
    }
}

struct MusicPiPVisualSnapshot: Sendable {
    var widget: MusicWidgetConfig = .defaultPiPLyrics
    var title: String = "Chưa phát bài hát"
    var artist: String = "Meine"
    var qualityBadge: String? = nil
    var artwork: CGImage? = nil
    var bgTop: MusicPiPColorRGBA = MusicPiPColorRGBA(0.09, 0.11, 0.16, 1)
    var bgBottom: MusicPiPColorRGBA = MusicPiPColorRGBA(0.05, 0.06, 0.10, 1)
    var primaryInk: MusicPiPColorRGBA = MusicPiPColorRGBA(0.97, 0.98, 1.0, 1)
    var secondaryInk: MusicPiPColorRGBA = MusicPiPColorRGBA(0.75, 0.80, 0.88, 1)
    var accent: MusicPiPColorRGBA = MusicPiPColorRGBA(0.22, 0.74, 0.97, 1)
    var accentInk: MusicPiPColorRGBA = MusicPiPColorRGBA(0.05, 0.07, 0.10, 1)
    var rim: MusicPiPColorRGBA = MusicPiPColorRGBA(1, 1, 1, 0.18)
    var isDarkSurface: Bool = true
    var lines: [LyricLine] = []
    var syncMode: LyricSyncMode = .unsynced
    var aiTranslations: [Int: String] = [:]
    var showAITranslation: Bool = true
    var timeOffset: Double = 0
    var visualRevision: UInt64 = 0
}

private final class MusicPiPStateBox: Sendable {
    struct State: Sendable {
        var playback = MusicPiPPlaybackSnapshot()
        var visual = MusicPiPVisualSnapshot()
        var onSetPlaying: (@Sendable (Bool) -> Void)?
        var onSkipInterval: (@Sendable (Double) -> Void)?
        var onRestoreUI: (@Sendable () -> Void)?
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())

    func readPlayback() -> MusicPiPPlaybackSnapshot {
        lock.withLock { $0.playback }
    }

    func readBoth() -> (playback: MusicPiPPlaybackSnapshot, visual: MusicPiPVisualSnapshot) {
        lock.withLock { ($0.playback, $0.visual) }
    }

    func writePlayback(_ playback: MusicPiPPlaybackSnapshot) {
        lock.withLock { $0.playback = playback }
    }

    func writeVisual(_ visual: MusicPiPVisualSnapshot) {
        lock.withLock { $0.visual = visual }
    }

    func setCallbacks(
        onSetPlaying: @escaping @Sendable (Bool) -> Void,
        onSkipInterval: @escaping @Sendable (Double) -> Void,
        onRestoreUI: @escaping @Sendable () -> Void
    ) {
        lock.withLock {
            $0.onSetPlaying = onSetPlaying
            $0.onSkipInterval = onSkipInterval
            $0.onRestoreUI = onRestoreUI
        }
    }

    func triggerSetPlaying(_ playing: Bool) {
        let cb = lock.withLock { $0.onSetPlaying }
        cb?(playing)
    }

    func triggerSkip(_ interval: Double) {
        let cb = lock.withLock { $0.onSkipInterval }
        cb?(interval)
    }

    func triggerRestoreUI() {
        let cb = lock.withLock { $0.onRestoreUI }
        cb?()
    }
}

// MARK: - Synchronous nonisolated PiP Delegate Proxy

private final class MusicPiPDelegateProxy: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    let stateBox: MusicPiPStateBox
    weak var controller: MusicPiPController?

    init(stateBox: MusicPiPStateBox, controller: MusicPiPController) {
        self.stateBox = stateBox
        self.controller = controller
    }

    // MARK: AVPictureInPictureSampleBufferPlaybackDelegate (nonisolated synchronous!)

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        stateBox.triggerSetPlaying(playing)
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        let snap = stateBox.readPlayback()
        let hostNow = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        return snap.playbackTimeRange(atHostTime: hostNow)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        !stateBox.readPlayback().isPlaying
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        // Aspect ratio is already fixed by pixel buffer dimensions; no GPU reallocation needed.
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        let delta = skipInterval.seconds
        if delta.isFinite && abs(delta) > 0.01 {
            stateBox.triggerSkip(delta)
        }
        completionHandler()
    }

    func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        false
    }

    // MARK: AVPictureInPictureControllerDelegate

    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.controller?.handlePiPWillStart()
        }
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.controller?.handlePiPDidStart()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.controller?.handlePiPDidStop()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            self?.controller?.handlePiPFailedToStart()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        stateBox.triggerRestoreUI()
        // Complete smoothly after giving SwiftUI one presentation tick (guarded by watchdog).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            completionHandler(true)
        }
    }
}

// MARK: - Pure-CPU CoreGraphics / CoreText / vImage Renderer (Zero GPU/Metal — 100% Background PiP Safe!)

private final class MusicPiPCoreGraphicsRenderer: @unchecked Sendable {
    private var pool: CVPixelBufferPool?
    private var poolWidth: Int = 0
    private var poolHeight: Int = 0
    private var formatDesc: CMVideoFormatDescription?

    // Static background plate cache keyed by visualRevision + dimensions
    private var cachedPlateKey: String = ""
    private var cachedPlateImage: CGImage? = nil
    private var cachedBlurRevision: UInt64 = .max
    private var cachedBlurredArtwork: CGImage? = nil

    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    func ensurePool(width: Int, height: Int) -> Bool {
        if pool != nil && poolWidth == width && poolHeight == height && formatDesc != nil {
            return true
        }
        pool = nil
        formatDesc = nil
        poolWidth = 0
        poolHeight = 0

        let poolAttrs: [CFString: Any] = [
            kCVPixelBufferPoolMinimumBufferCountKey: 4
        ]
        let pbAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [CFString: Any]
        ]
        var createdPool: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(kCFAllocatorDefault, poolAttrs as CFDictionary, pbAttrs as CFDictionary, &createdPool)
        guard status == kCVReturnSuccess, let createdPool else { return false }

        var samplePB: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, createdPool, &samplePB) == kCVReturnSuccess,
              let pb = samplePB else {
            return false
        }
        var createdDesc: CMVideoFormatDescription?
        let descStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pb,
            formatDescriptionOut: &createdDesc
        )
        guard descStatus == noErr, let createdDesc else { return false }

        pool = createdPool
        poolWidth = width
        poolHeight = height
        formatDesc = createdDesc
        return true
    }

    func renderSampleBuffer(
        playback: MusicPiPPlaybackSnapshot,
        visual: MusicPiPVisualSnapshot,
        hostNow: Double
    ) -> CMSampleBuffer? {
        let targetSize = visual.widget.style.pipRenderSize
        let width = max(240, Int(targetSize.width.rounded()) & ~1)
        let height = max(200, Int(targetSize.height.rounded()) & ~1)
        guard ensurePool(width: width, height: height),
              let pool, let formatDesc else { return nil }

        var pixelBufferOut: CVPixelBuffer?
        let allocStatus = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOut)
        guard allocStatus == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        let canvasW = CGFloat(width)
        let canvasH = CGFloat(height)
        let fullRect = CGRect(x: 0, y: 0, width: canvasW, height: canvasH)
        let trackSec = playback.currentTrackSeconds(atHostTime: hostNow)
        let duration = max(playback.duration, 0)
        let progress = duration > 0.25 ? CGFloat(min(max(trackSec / duration, 0), 1)) : 0

        // Layer 1: Cached Static Background Plate (pure CPU, rebuilt ONLY on track/style/surface change)
        let plateKey = "\(visual.visualRevision)|\(width)x\(height)"
        let plate: CGImage?
        if cachedPlateKey == plateKey, let existing = cachedPlateImage {
            plate = existing
        } else {
            let built = buildStaticPlate(width: width, height: height, visual: visual)
            cachedPlateKey = plateKey
            cachedPlateImage = built
            plate = built
        }

        if let plate {
            ctx.draw(plate, in: fullRect)
        } else {
            ctx.setFillColor(visual.bgTop.cgColor)
            ctx.fill(fullRect)
        }

        // Layer 2: Dynamic Widget Content (Spinning Discs / Reels / Waveform / Time-Synced Lyrics)
        switch visual.widget.style {
        case .cdCrystal:
            drawCDCrystal(ctx: ctx, w: canvasW, h: canvasH, visual: visual, playback: playback, trackSec: trackSec, progress: progress)
        case .vinylDisc:
            drawVinylDisc(ctx: ctx, w: canvasW, h: canvasH, visual: visual, playback: playback, trackSec: trackSec, progress: progress)
        case .cassette:
            drawCassette(ctx: ctx, w: canvasW, h: canvasH, visual: visual, playback: playback, trackSec: trackSec, progress: progress)
        case .infoCard:
            drawInfoCard(ctx: ctx, w: canvasW, h: canvasH, visual: visual, playback: playback, trackSec: trackSec, progress: progress)
        case .retroDAP:
            drawRetroDAP(ctx: ctx, w: canvasW, h: canvasH, visual: visual, playback: playback, trackSec: trackSec, progress: progress)
        case .compactBar:
            drawCompactBar(ctx: ctx, w: canvasW, h: canvasH, visual: visual, playback: playback, trackSec: trackSec, progress: progress)
        case .lyricKaraoke:
            drawLyricKaraoke(ctx: ctx, w: canvasW, h: canvasH, visual: visual, trackSec: trackSec, progress: progress)
        case .lyricThreeLine:
            drawLyricThreeLine(ctx: ctx, w: canvasW, h: canvasH, visual: visual, trackSec: trackSec, progress: progress)
        case .lyricSpotlight:
            drawLyricSpotlight(ctx: ctx, w: canvasW, h: canvasH, visual: visual, trackSec: trackSec, progress: progress)
        case .lyricBilingual:
            drawLyricBilingual(ctx: ctx, w: canvasW, h: canvasH, visual: visual, trackSec: trackSec, progress: progress)
        case .lyricArtSplit:
            drawLyricArtSplit(ctx: ctx, w: canvasW, h: canvasH, visual: visual, trackSec: trackSec, progress: progress)
        }

        // Subtle crisp rim highlight
        let insetRect = fullRect.insetBy(dx: 1.5, dy: 1.5)
        ctx.saveGState()
        ctx.setStrokeColor(visual.rim.cgColor)
        ctx.setLineWidth(2.0)
        ctx.addPath(CGPath(roundedRect: insetRect, cornerWidth: 16, cornerHeight: 16, transform: nil))
        ctx.strokePath()
        ctx.restoreGState()

        var timing = CMSampleTimingInfo(
            duration: CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600),
            presentationTimeStamp: CMTime(seconds: hostNow, preferredTimescale: 600),
            decodeTimeStamp: .invalid
        )
        var sampleBufferOut: CMSampleBuffer?
        let sbStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDesc,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBufferOut
        )
        guard sbStatus == noErr, let sampleBuffer = sampleBufferOut else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) as? [NSMutableDictionary],
           let first = attachments.first {
            first[kCMSampleAttachmentKey_DisplayImmediately] = kCFBooleanTrue
        }
        return sampleBuffer
    }

    // MARK: - Static Plate Builder (Pure CPU + vImage Box Blur)

    private func buildStaticPlate(width: Int, height: Int, visual: MusicPiPVisualSnapshot) -> CGImage? {
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        let w = CGFloat(width)
        let h = CGFloat(height)
        let full = CGRect(x: 0, y: 0, width: w, height: h)

        // Base vertical gradient
        if let grad = CGGradient(
            colorsSpace: colorSpace,
            colors: [visual.bgTop.cgColor, visual.bgBottom.cgColor] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: w * 0.5, y: h), end: CGPoint(x: w * 0.5, y: 0), options: [])
        } else {
            ctx.setFillColor(visual.bgTop.cgColor)
            ctx.fill(full)
        }

        // Optional pure-CPU blurred artwork wash for albumTinted / liquidGlass / smokedAcrylic
        let wantsWash = (visual.widget.surface == .albumTinted || visual.widget.surface == .liquidGlass || visual.widget.surface == .smokedAcrylic)
        if wantsWash, let art = visual.artwork {
            let blurred: CGImage?
            if cachedBlurRevision == visual.visualRevision, let cached = cachedBlurredArtwork {
                blurred = cached
            } else {
                blurred = cpuBlurThumbnail(art)
                cachedBlurRevision = visual.visualRevision
                cachedBlurredArtwork = blurred
            }
            if let blurred {
                ctx.saveGState()
                ctx.setAlpha(visual.widget.surface == .albumTinted ? 0.34 : 0.22)
                ctx.draw(blurred, in: full)
                ctx.restoreGState()

                // Scrim for guaranteed >= 4.5:1 legibility
                let scrimAlpha: CGFloat = visual.isDarkSurface ? 0.42 : 0.55
                ctx.setFillColor(visual.bgBottom.withAlpha(scrimAlpha).cgColor)
                ctx.fill(full)
            }
        }

        // Accent radial glow in top-right corner
        if let radial = CGGradient(
            colorsSpace: colorSpace,
            colors: [visual.accent.withAlpha(visual.isDarkSurface ? 0.22 : 0.14).cgColor, visual.accent.withAlpha(0.0).cgColor] as CFArray,
            locations: [0.0, 1.0]
        ) {
            let center = CGPoint(x: w * 0.85, y: h * 0.82)
            ctx.drawRadialGradient(radial, startCenter: center, startRadius: 0, endCenter: center, endRadius: max(w, h) * 0.65, options: [])
        }

        // Subtle Washi paper fiber dots when surface == .washiPaper
        if visual.widget.surface == .washiPaper {
            ctx.saveGState()
            ctx.setFillColor(CGColor(srgbRed: 0.45, green: 0.38, blue: 0.28, alpha: 0.06))
            var seed: UInt64 = 0x9E3779B97F4A7C15
            for _ in 0..<90 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let px = CGFloat((seed >> 16) % UInt64(width))
                let py = CGFloat((seed >> 32) % UInt64(height))
                ctx.fill(CGRect(x: px, y: py, width: 3, height: 1.5))
            }
            ctx.restoreGState()
        }

        return ctx.makeImage()
    }

    /// 100% pure-CPU `Accelerate` vImage box blur on a tiny 48×48 cover thumbnail (ZERO Metal/GPU calls, CGContext-owned buffer!).
    private func cpuBlurThumbnail(_ source: CGImage) -> CGImage? {
        let side = 48
        let bpr = side * 4
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: bpr,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ), let ctxData = ctx.data else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))

        var dstBytes = [UInt8](repeating: 0, count: side * bpr)
        let ok = dstBytes.withUnsafeMutableBytes { dPtr -> Bool in
            guard let dBase = dPtr.baseAddress else { return false }
            var srcBuf = vImage_Buffer(data: ctxData, height: vImagePixelCount(side), width: vImagePixelCount(side), rowBytes: bpr)
            var dstBuf = vImage_Buffer(data: dBase, height: vImagePixelCount(side), width: vImagePixelCount(side), rowBytes: bpr)
            let err1 = vImageBoxConvolve_ARGB8888(&srcBuf, &dstBuf, nil, 0, 0, 9, 9, nil, vImage_Flags(kvImageEdgeExtend))
            guard err1 == kvImageNoError else { return false }
            let err2 = vImageBoxConvolve_ARGB8888(&dstBuf, &srcBuf, nil, 0, 0, 9, 9, nil, vImage_Flags(kvImageEdgeExtend))
            return err2 == kvImageNoError
        }
        guard ok else { return nil }
        return ctx.makeImage()
    }

    // MARK: - Top-Down Geometry & Upright CoreText Helpers

    @inline(__always)
    private func topRect(x: CGFloat, topY: CGFloat, w: CGFloat, h: CGFloat, canvasH: CGFloat) -> CGRect {
        CGRect(x: x, y: canvasH - topY - h, width: w, height: h)
    }

    private func drawRoundedImage(_ image: CGImage?, in rect: CGRect, radius: CGFloat, ctx: CGContext, fallbackAccent: MusicPiPColorRGBA) {
        ctx.saveGState()
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.clip()
        if let image {
            // Aspect-fill crop
            let iw = CGFloat(image.width)
            let ih = CGFloat(image.height)
            let scale = max(rect.width / max(iw, 1), rect.height / max(ih, 1))
            let drawW = iw * scale
            let drawH = ih * scale
            let drawRect = CGRect(
                x: rect.midX - drawW * 0.5,
                y: rect.midY - drawH * 0.5,
                width: drawW,
                height: drawH
            )
            ctx.interpolationQuality = .high
            ctx.draw(image, in: drawRect)
        } else {
            ctx.setFillColor(fallbackAccent.withAlpha(0.28).cgColor)
            ctx.fill(rect)
            // Simple musical note bars fallback
            ctx.setFillColor(fallbackAccent.cgColor)
            let barW = rect.width * 0.08
            for i in 0..<4 {
                let bx = rect.minX + rect.width * (0.26 + CGFloat(i) * 0.14)
                let bh = rect.height * (i % 2 == 0 ? 0.36 : 0.24)
                ctx.fill(CGRect(x: bx, y: rect.midY - bh * 0.5, width: barW, height: bh))
            }
        }
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22))
        ctx.setLineWidth(1.5)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawText(
        _ text: String,
        in rect: CGRect,
        font: UIFont,
        color: MusicPiPColorRGBA,
        alignment: NSTextAlignment = .left,
        maxLines: Int = 1,
        lineSpacing: CGFloat = 3,
        ctx: CGContext
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, rect.width > 4, rect.height > 4 else { return }

        let para = NSMutableParagraphStyle()
        para.alignment = alignment
        para.lineBreakMode = maxLines == 1 ? .byTruncatingTail : .byWordWrapping
        para.lineSpacing = lineSpacing

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor(cgColor: color.cgColor),
            .paragraphStyle: para
        ]
        let attrStr = NSAttributedString(string: trimmed, attributes: attrs)
        drawAttributedText(attrStr, in: rect, maxLines: maxLines, ctx: ctx)
    }

    private func drawAttributedText(
        _ attrStr: NSAttributedString,
        in rect: CGRect,
        maxLines: Int,
        ctx: CGContext
    ) {
        guard attrStr.length > 0, rect.width > 4, rect.height > 4 else { return }
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr as CFAttributedString)
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: rect.width, height: rect.height), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        let ctLines = CTFrameGetLines(frame) as? [CTLine] ?? []
        guard !ctLines.isEmpty else { return }

        let visibleCount = maxLines > 0 ? min(ctLines.count, maxLines) : ctLines.count
        var origins = [CGPoint](repeating: .zero, count: ctLines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: ctLines.count), &origins)

        // Vertically center the visible block inside `rect`!
        var topAscent: CGFloat = 0
        var bottomDescent: CGFloat = 0
        CTLineGetTypographicBounds(ctLines[0], &topAscent, nil, nil)
        CTLineGetTypographicBounds(ctLines[visibleCount - 1], nil, &bottomDescent, nil)
        let blockTop = origins[0].y + topAscent
        let blockBottom = origins[visibleCount - 1].y - bottomDescent
        let blockH = max(1, blockTop - blockBottom)
        let yShift = ((rect.height - blockH) * 0.5) - blockBottom

        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.textMatrix = .identity
        for idx in 0..<visibleCount {
            let line = ctLines[idx]
            let origin = origins[idx]
            ctx.textPosition = CGPoint(x: rect.minX + origin.x, y: rect.minY + origin.y + yShift)
            CTLineDraw(line, ctx)
        }
        ctx.restoreGState()
    }

    private func drawProgressBar(
        in rect: CGRect,
        progress: CGFloat,
        accent: MusicPiPColorRGBA,
        trackColor: MusicPiPColorRGBA,
        ctx: CGContext
    ) {
        let clamped = min(max(progress, 0), 1)
        let radius = rect.height * 0.5
        ctx.saveGState()
        ctx.setFillColor(trackColor.cgColor)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
        let fillW = max(rect.height, rect.width * clamped)
        if clamped > 0.002 {
            let fillRect = CGRect(x: rect.minX, y: rect.minY, width: min(rect.width, fillW), height: rect.height)
            ctx.setFillColor(accent.cgColor)
            ctx.addPath(CGPath(roundedRect: fillRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    private func formatClock(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let total = Int(sec.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: - Family 1: Music Card Renderers

    private func drawCDCrystal(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, playback: MusicPiPPlaybackSnapshot, trackSec: Double, progress: CGFloat) {
        let discSize = min(w, h) * 0.58
        let discRect = topRect(x: (w - discSize) * 0.5, topY: 28, w: discSize, h: discSize, canvasH: h)
        let angle = (playback.isPlaying && visual.widget.animateSpin) ? CGFloat(trackSec * 0.55) : 0

        // Spinning CD Disc
        ctx.saveGState()
        ctx.translateBy(x: discRect.midX, y: discRect.midY)
        ctx.rotate(by: -angle)
        let localRect = CGRect(x: -discSize * 0.5, y: -discSize * 0.5, width: discSize, height: discSize)
        ctx.addEllipse(in: localRect)
        ctx.clip()

        if let art = visual.artwork {
            ctx.interpolationQuality = .high
            ctx.draw(art, in: localRect)
        } else {
            ctx.setFillColor(visual.accent.withAlpha(0.35).cgColor)
            ctx.fill(localRect)
        }
        // Prismatic diagonal sheen
        if let sheen = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0),
                CGColor(srgbRed: 0.72, green: 0.92, blue: 1.0, alpha: 0.28),
                CGColor(srgbRed: 1.0, green: 0.80, blue: 0.96, alpha: 0.22),
                CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0)
            ] as CFArray,
            locations: [0.0, 0.42, 0.58, 1.0]
        ) {
            ctx.drawLinearGradient(sheen, start: CGPoint(x: -discSize * 0.5, y: discSize * 0.5), end: CGPoint(x: discSize * 0.5, y: -discSize * 0.5), options: [])
        }
        ctx.restoreGState()

        // Rim + Crystal Spindle Hub
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.42))
        ctx.setLineWidth(2.5)
        ctx.strokeEllipse(in: discRect)
        let hubOuter = discSize * 0.24
        let hubInner = discSize * 0.11
        ctx.setFillColor(CGColor(srgbRed: 0.92, green: 0.95, blue: 1.0, alpha: 0.34))
        ctx.fillEllipse(in: CGRect(x: discRect.midX - hubOuter * 0.5, y: discRect.midY - hubOuter * 0.5, width: hubOuter, height: hubOuter))
        ctx.setFillColor(visual.bgBottom.cgColor)
        ctx.fillEllipse(in: CGRect(x: discRect.midX - hubInner * 0.5, y: discRect.midY - hubInner * 0.5, width: hubInner, height: hubInner))
        ctx.restoreGState()

        // Title, Artist & Progress
        let titleFont = visual.widget.fontStyle.uiFont(size: 24, weight: .bold)
        let subFont = visual.widget.fontStyle.uiFont(size: 16, weight: .medium)
        drawText(visual.title, in: topRect(x: 28, topY: 324, w: w - 56, h: 34, canvasH: h), font: titleFont, color: visual.primaryInk, alignment: .center, maxLines: 1, ctx: ctx)
        drawText(visual.artist, in: topRect(x: 28, topY: 360, w: w - 56, h: 24, canvasH: h), font: subFont, color: visual.secondaryInk, alignment: .center, maxLines: 1, ctx: ctx)
        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 42, topY: 416, w: w - 84, h: 8, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
            let timeFont = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            drawText(formatClock(trackSec), in: topRect(x: 42, topY: 432, w: 90, h: 18, canvasH: h), font: timeFont, color: visual.secondaryInk, alignment: .left, maxLines: 1, ctx: ctx)
            drawText(formatClock(playback.duration), in: topRect(x: w - 132, topY: 432, w: 90, h: 18, canvasH: h), font: timeFont, color: visual.secondaryInk, alignment: .right, maxLines: 1, ctx: ctx)
        }
    }

    private func drawVinylDisc(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, playback: MusicPiPPlaybackSnapshot, trackSec: Double, progress: CGFloat) {
        let discSize = min(w, h) * 0.60
        let discRect = topRect(x: (w - discSize) * 0.5 - 10, topY: 26, w: discSize, h: discSize, canvasH: h)
        let angle = (playback.isPlaying && visual.widget.animateSpin) ? CGFloat(trackSec * 0.42) : 0

        // Black Vinyl Platter + Grooves
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.06, blue: 0.08, alpha: 1))
        ctx.fillEllipse(in: discRect)
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.09))
        ctx.setLineWidth(1.2)
        for ring in 1...6 {
            let inset = discSize * CGFloat(ring) * 0.048
            ctx.strokeEllipse(in: discRect.insetBy(dx: inset, dy: inset))
        }
        ctx.restoreGState()

        // Spinning Center Label
        let labelSize = discSize * 0.42
        let labelRect = CGRect(x: discRect.midX - labelSize * 0.5, y: discRect.midY - labelSize * 0.5, width: labelSize, height: labelSize)
        ctx.saveGState()
        ctx.translateBy(x: labelRect.midX, y: labelRect.midY)
        ctx.rotate(by: -angle)
        let localLabel = CGRect(x: -labelSize * 0.5, y: -labelSize * 0.5, width: labelSize, height: labelSize)
        ctx.addEllipse(in: localLabel)
        ctx.clip()
        if let art = visual.artwork {
            ctx.draw(art, in: localLabel)
        } else {
            ctx.setFillColor(visual.accent.cgColor)
            ctx.fill(localLabel)
        }
        ctx.restoreGState()
        // Spindle dot
        ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.07, blue: 0.09, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: discRect.midX - 6, y: discRect.midY - 6, width: 12, height: 12))

        // Metallic Tonearm
        let pivot = CGPoint(x: w - 58, y: h - 54)
        let armAngle: CGFloat = playback.isPlaying ? -0.34 : -0.58
        ctx.saveGState()
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: armAngle)
        ctx.setStrokeColor(CGColor(srgbRed: 0.86, green: 0.88, blue: 0.92, alpha: 0.92))
        ctx.setLineWidth(5)
        ctx.setLineCap(.round)
        ctx.move(to: .zero)
        ctx.addLine(to: CGPoint(x: 0, y: -discSize * 0.56))
        ctx.strokePath()
        ctx.setFillColor(visual.accent.cgColor)
        ctx.fill(CGRect(x: -7, y: -discSize * 0.62, width: 14, height: 22))
        ctx.restoreGState()
        ctx.setFillColor(CGColor(srgbRed: 0.78, green: 0.80, blue: 0.85, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: pivot.x - 13, y: pivot.y - 13, width: 26, height: 26))

        let titleFont = visual.widget.fontStyle.uiFont(size: 23, weight: .bold)
        let subFont = visual.widget.fontStyle.uiFont(size: 16, weight: .medium)
        drawText(visual.title, in: topRect(x: 28, topY: 326, w: w - 56, h: 32, canvasH: h), font: titleFont, color: visual.primaryInk, alignment: .center, maxLines: 1, ctx: ctx)
        drawText(visual.artist, in: topRect(x: 28, topY: 362, w: w - 56, h: 24, canvasH: h), font: subFont, color: visual.secondaryInk, alignment: .center, maxLines: 1, ctx: ctx)
        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 42, topY: 416, w: w - 84, h: 8, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
        }
    }

    private func drawCassette(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, playback: MusicPiPPlaybackSnapshot, trackSec: Double, progress: CGFloat) {
        let shellRect = topRect(x: 28, topY: 24, w: w - 56, h: h - 78, canvasH: h)
        ctx.saveGState()
        ctx.setFillColor(visual.isDarkSurface ? CGColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 0.94) : CGColor(srgbRed: 0.92, green: 0.90, blue: 0.85, alpha: 0.96))
        ctx.addPath(CGPath(roundedRect: shellRect, cornerWidth: 20, cornerHeight: 20, transform: nil))
        ctx.fillPath()
        ctx.setStrokeColor(visual.rim.cgColor)
        ctx.setLineWidth(2)
        ctx.addPath(CGPath(roundedRect: shellRect, cornerWidth: 20, cornerHeight: 20, transform: nil))
        ctx.strokePath()
        ctx.restoreGState()

        // Top Colored Label Strip
        let labelRect = topRect(x: 48, topY: 42, w: w - 96, h: 74, canvasH: h)
        ctx.saveGState()
        ctx.setFillColor(visual.accent.withAlpha(0.24).cgColor)
        ctx.addPath(CGPath(roundedRect: labelRect, cornerWidth: 12, cornerHeight: 12, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
        drawText(visual.title, in: topRect(x: 64, topY: 48, w: w - 128, h: 32, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 22, weight: .bold), color: visual.primaryInk, alignment: .left, maxLines: 1, ctx: ctx)
        drawText(visual.artist, in: topRect(x: 64, topY: 80, w: w - 128, h: 24, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 15, weight: .medium), color: visual.secondaryInk, alignment: .left, maxLines: 1, ctx: ctx)

        // Tape Window & Dual Spinning Spools
        let windowRect = topRect(x: 112, topY: 132, w: w - 224, h: 112, canvasH: h)
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.06, blue: 0.08, alpha: 0.92))
        ctx.addPath(CGPath(roundedRect: windowRect, cornerWidth: 18, cornerHeight: 18, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        let angle = (playback.isPlaying && visual.widget.animateSpin) ? CGFloat(trackSec * 1.4) : 0
        let leftCenter = CGPoint(x: windowRect.minX + windowRect.width * 0.27, y: windowRect.midY)
        let rightCenter = CGPoint(x: windowRect.maxX - windowRect.width * 0.27, y: windowRect.midY)
        drawTapeSpool(ctx: ctx, center: leftCenter, outerRadius: 42 - progress * 10, angle: -angle, accent: visual.accent)
        drawTapeSpool(ctx: ctx, center: rightCenter, outerRadius: 32 + progress * 10, angle: -angle * 1.15, accent: visual.accent)

        // Bottom Progress + Clock
        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 34, topY: h - 38, w: w - 150, h: 8, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
            let timeStr = "\(formatClock(trackSec)) / \(formatClock(playback.duration))"
            drawText(timeStr, in: topRect(x: w - 110, topY: h - 44, w: 86, h: 20, canvasH: h), font: UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), color: visual.secondaryInk, alignment: .right, maxLines: 1, ctx: ctx)
        }
    }

    private func drawTapeSpool(ctx: CGContext, center: CGPoint, outerRadius: CGFloat, angle: CGFloat, accent: MusicPiPColorRGBA) {
        let r = max(24, outerRadius)
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.12, blue: 0.10, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        ctx.setFillColor(CGColor(srgbRed: 0.90, green: 0.92, blue: 0.96, alpha: 0.94))
        ctx.fillEllipse(in: CGRect(x: -18, y: -18, width: 36, height: 36))
        ctx.setFillColor(accent.cgColor)
        for tooth in 0..<6 {
            let a = CGFloat(tooth) * (.pi / 3)
            ctx.fill(CGRect(x: cos(a) * 11 - 2.5, y: sin(a) * 11 - 2.5, width: 5, height: 5))
        }
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: -7, y: -7, width: 14, height: 14))
        ctx.restoreGState()
    }

    private func drawInfoCard(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, playback: MusicPiPPlaybackSnapshot, trackSec: Double, progress: CGFloat) {
        let artSize: CGFloat = visual.widget.showArtwork ? 210 : 0
        if visual.widget.showArtwork {
            drawRoundedImage(visual.artwork, in: topRect(x: 34, topY: (h - artSize) * 0.5 - 12, w: artSize, h: artSize, canvasH: h), radius: 22, ctx: ctx, fallbackAccent: visual.accent)
        }
        let textX: CGFloat = visual.widget.showArtwork ? (34 + artSize + 28) : 36
        let textW = w - textX - 32

        if visual.widget.showQualityBadge, let badge = visual.qualityBadge, !badge.isEmpty {
            let pill = topRect(x: textX, topY: 66, w: min(140, textW), h: 28, canvasH: h)
            ctx.saveGState()
            ctx.setFillColor(visual.accent.withAlpha(0.22).cgColor)
            ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 14, cornerHeight: 14, transform: nil))
            ctx.fillPath()
            ctx.restoreGState()
            drawText(badge, in: pill, font: UIFont.systemFont(ofSize: 13, weight: .bold), color: visual.accent, alignment: .center, maxLines: 1, ctx: ctx)
        }

        drawText(visual.title, in: topRect(x: textX, topY: 108, w: textW, h: 74, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 27, weight: .bold), color: visual.primaryInk, alignment: .left, maxLines: 2, ctx: ctx)
        drawText(visual.artist, in: topRect(x: textX, topY: 186, w: textW, h: 30, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 18, weight: .medium), color: visual.secondaryInk, alignment: .left, maxLines: 1, ctx: ctx)

        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 34, topY: h - 54, w: w - 68, h: 8, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
            let timeFont = UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
            drawText(formatClock(trackSec), in: topRect(x: 34, topY: h - 38, w: 96, h: 20, canvasH: h), font: timeFont, color: visual.secondaryInk, alignment: .left, maxLines: 1, ctx: ctx)
            drawText(formatClock(playback.duration), in: topRect(x: w - 130, topY: h - 38, w: 96, h: 20, canvasH: h), font: timeFont, color: visual.secondaryInk, alignment: .right, maxLines: 1, ctx: ctx)
        }
    }

    private func drawRetroDAP(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, playback: MusicPiPPlaybackSnapshot, trackSec: Double, progress: CGFloat) {
        // Left LCD Screen + Right Tactile Click Wheel
        let screenRect = topRect(x: 28, topY: 28, w: w * 0.56, h: h - 56, canvasH: h)
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.11, blue: 0.15, alpha: 0.96))
        ctx.addPath(CGPath(roundedRect: screenRect, cornerWidth: 16, cornerHeight: 16, transform: nil))
        ctx.fillPath()
        ctx.setStrokeColor(visual.accent.withAlpha(0.45).cgColor)
        ctx.setLineWidth(2)
        ctx.addPath(CGPath(roundedRect: screenRect, cornerWidth: 16, cornerHeight: 16, transform: nil))
        ctx.strokePath()
        ctx.restoreGState()

        drawRoundedImage(visual.artwork, in: topRect(x: 46, topY: 48, w: 120, h: 120, canvasH: h), radius: 12, ctx: ctx, fallbackAccent: visual.accent)
        drawText(visual.title, in: topRect(x: 178, topY: 56, w: screenRect.width - 166, h: 66, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 20, weight: .bold), color: MusicPiPColorRGBA(0.96, 0.98, 1.0, 1), alignment: .left, maxLines: 2, ctx: ctx)
        drawText(visual.artist, in: topRect(x: 178, topY: 126, w: screenRect.width - 166, h: 28, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 15, weight: .medium), color: MusicPiPColorRGBA(0.72, 0.80, 0.90, 1), alignment: .left, maxLines: 1, ctx: ctx)
        drawProgressBar(in: topRect(x: 46, topY: 224, w: screenRect.width - 36, h: 8, canvasH: h), progress: progress, accent: visual.accent, trackColor: MusicPiPColorRGBA(1, 1, 1, 0.18), ctx: ctx)
        drawText("\(formatClock(trackSec))  /  \(formatClock(playback.duration))", in: topRect(x: 46, topY: 244, w: screenRect.width - 36, h: 24, canvasH: h), font: UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold), color: visual.accent, alignment: .left, maxLines: 1, ctx: ctx)

        // Click Wheel on right
        let wheelSize: CGFloat = 196
        let wheelCenter = CGPoint(x: w * 0.56 + 28 + (w * 0.44 - 28) * 0.5, y: h * 0.5)
        let wheelRect = CGRect(x: wheelCenter.x - wheelSize * 0.5, y: wheelCenter.y - wheelSize * 0.5, width: wheelSize, height: wheelSize)
        ctx.saveGState()
        ctx.setFillColor(visual.primaryInk.withAlpha(0.12).cgColor)
        ctx.fillEllipse(in: wheelRect)
        ctx.setStrokeColor(visual.rim.cgColor)
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: wheelRect)
        let innerSize: CGFloat = 68
        ctx.setFillColor(visual.accent.withAlpha(0.88).cgColor)
        ctx.fillEllipse(in: CGRect(x: wheelCenter.x - innerSize * 0.5, y: wheelCenter.y - innerSize * 0.5, width: innerSize, height: innerSize))
        ctx.restoreGState()
        drawText("MENU", in: CGRect(x: wheelCenter.x - 40, y: wheelRect.maxY - 34, width: 80, height: 22), font: UIFont.systemFont(ofSize: 12, weight: .bold), color: visual.primaryInk.withAlpha(0.8), alignment: .center, maxLines: 1, ctx: ctx)
        drawText(playback.isPlaying ? "II" : "▶", in: CGRect(x: wheelCenter.x - 24, y: wheelCenter.y - 14, width: 48, height: 28), font: UIFont.systemFont(ofSize: 20, weight: .heavy), color: visual.accentInk, alignment: .center, maxLines: 1, ctx: ctx)
    }

    private func drawCompactBar(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, playback: MusicPiPPlaybackSnapshot, trackSec: Double, progress: CGFloat) {
        let artSize: CGFloat = 148
        drawRoundedImage(visual.artwork, in: topRect(x: 28, topY: 36, w: artSize, h: artSize, canvasH: h), radius: 18, ctx: ctx, fallbackAccent: visual.accent)

        let textX = 28 + artSize + 24
        let textW = w - textX - 28
        drawText(visual.title, in: topRect(x: textX, topY: 42, w: textW, h: 36, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 26, weight: .bold), color: visual.primaryInk, alignment: .left, maxLines: 1, ctx: ctx)
        drawText(visual.artist, in: topRect(x: textX, topY: 82, w: textW, h: 26, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 17, weight: .medium), color: visual.secondaryInk, alignment: .left, maxLines: 1, ctx: ctx)

        // 16 animated spectrum bars
        let barCount = 16
        let barSpace: CGFloat = 6
        let totalW = textW
        let barW = max(6, (totalW - CGFloat(barCount - 1) * barSpace) / CGFloat(barCount))
        let maxBarH: CGFloat = 56
        let baseY = h - 184
        for i in 0..<barCount {
            let phase = Double(i) * 0.72 + (playback.isPlaying ? trackSec * 5.2 : 0.4)
            let amp = playback.isPlaying
                ? (0.28 + 0.72 * abs(sin(phase) * cos(phase * 0.55)))
                : (0.22 + 0.16 * abs(sin(Double(i) * 0.8)))
            let bh = max(8, maxBarH * CGFloat(amp))
            let bx = textX + CGFloat(i) * (barW + barSpace)
            let barRect = CGRect(x: bx, y: baseY, width: barW, height: bh)
            ctx.saveGState()
            ctx.setFillColor((CGFloat(i) / CGFloat(barCount) <= progress ? visual.accent : visual.primaryInk.withAlpha(0.28)).cgColor)
            ctx.addPath(CGPath(roundedRect: barRect, cornerWidth: barW * 0.5, cornerHeight: barW * 0.5, transform: nil))
            ctx.fillPath()
            ctx.restoreGState()
        }

        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 28, topY: h - 42, w: w - 56, h: 8, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
        }
    }

    // MARK: - Family 2: Time-Synced Lyrics Renderers

    private func drawLyricsHeader(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot) {
        let thumb: CGFloat = 34
        if visual.widget.showArtwork {
            drawRoundedImage(visual.artwork, in: topRect(x: 26, topY: 18, w: thumb, h: thumb, canvasH: h), radius: 8, ctx: ctx, fallbackAccent: visual.accent)
        }
        let tx: CGFloat = visual.widget.showArtwork ? 70 : 26
        let label = visual.artist.isEmpty ? visual.title : "\(visual.title) · \(visual.artist)"
        drawText(label, in: topRect(x: tx, topY: 22, w: w - tx - 26, h: 26, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 15, weight: .semibold), color: visual.secondaryInk, alignment: .left, maxLines: 1, ctx: ctx)
    }

    private func resolveActiveLyricIndex(visual: MusicPiPVisualSnapshot, trackSec: Double) -> Int {
        guard visual.syncMode != .unsynced, !visual.lines.isEmpty else { return -1 }
        return LyricParser.activeLineIndex(in: visual.lines, at: trackSec + visual.timeOffset)
    }

    private func resolvedTranslation(for line: LyricLine, visual: MusicPiPVisualSnapshot) -> String? {
        guard visual.showAITranslation && visual.widget.showTranslation else { return nil }
        if let ai = visual.aiTranslations[line.id], !ai.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ai
        }
        if let emb = line.translation, !emb.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return emb
        }
        return nil
    }

    private func drawLyricKaraoke(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, trackSec: Double, progress: CGFloat) {
        drawLyricsHeader(ctx: ctx, w: w, h: h, visual: visual)
        let activeIdx = resolveActiveLyricIndex(visual: visual, trackSec: trackSec)
        let scale = CGFloat(visual.widget.lyricFontScale)

        if activeIdx >= 0, activeIdx < visual.lines.count {
            let line = visual.lines[activeIdx]
            let adjustedTime = trackSec + visual.timeOffset
            let font = visual.widget.fontStyle.uiFont(size: 31 * scale, weight: .bold)
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.lineBreakMode = .byWordWrapping
            para.lineSpacing = 4

            let attr = NSMutableAttributedString()
            if !line.words.isEmpty {
                for word in line.words {
                    let seg = word.displaySegment
                    let isSung = adjustedTime >= word.time
                    let wColor = isSung ? visual.accent : visual.primaryInk.withAlpha(0.44)
                    attr.append(NSAttributedString(string: seg, attributes: [
                        .font: font,
                        .foregroundColor: UIColor(cgColor: wColor.cgColor),
                        .paragraphStyle: para
                    ]))
                }
            } else {
                // Smooth line-level progressive sweep when only line timestamps exist
                let nextStart = (activeIdx + 1 < visual.lines.count) ? visual.lines[activeIdx + 1].time : (line.endTime ?? (line.time + 4.0))
                let span = max(0.6, nextStart - line.time)
                let frac = min(max((adjustedTime - line.time) / span, 0), 1)
                let chars = Array(line.text)
                let split = min(chars.count, max(1, Int((Double(chars.count) * frac).rounded())))
                let sung = String(chars.prefix(split))
                let rest = String(chars.dropFirst(split))
                attr.append(NSAttributedString(string: sung, attributes: [
                    .font: font,
                    .foregroundColor: UIColor(cgColor: visual.accent.cgColor),
                    .paragraphStyle: para
                ]))
                if !rest.isEmpty {
                    attr.append(NSAttributedString(string: rest, attributes: [
                        .font: font,
                        .foregroundColor: UIColor(cgColor: visual.primaryInk.withAlpha(0.45).cgColor),
                        .paragraphStyle: para
                    ]))
                }
            }
            drawAttributedText(attr, in: topRect(x: 28, topY: 74, w: w - 56, h: 124, canvasH: h), maxLines: 3, ctx: ctx)

            if let trans = resolvedTranslation(for: line, visual: visual) {
                drawText(trans, in: topRect(x: 32, topY: 206, w: w - 64, h: 48, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 18 * scale, weight: .medium), color: visual.secondaryInk, alignment: .center, maxLines: 2, ctx: ctx)
            } else if activeIdx + 1 < visual.lines.count {
                drawText(visual.lines[activeIdx + 1].text, in: topRect(x: 32, topY: 206, w: w - 64, h: 48, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 18 * scale, weight: .medium), color: visual.primaryInk.withAlpha(0.42), alignment: .center, maxLines: 2, ctx: ctx)
            }
        } else {
            drawNoLyricsFallback(ctx: ctx, w: w, h: h, visual: visual, topY: 84, boxH: 150)
        }

        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 28, topY: h - 24, w: w - 56, h: 6, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
        }
    }

    private func drawLyricThreeLine(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, trackSec: Double, progress: CGFloat) {
        drawLyricsHeader(ctx: ctx, w: w, h: h, visual: visual)
        let activeIdx = resolveActiveLyricIndex(visual: visual, trackSec: trackSec)
        let scale = CGFloat(visual.widget.lyricFontScale)

        if activeIdx >= 0, activeIdx < visual.lines.count {
            let prevText = activeIdx > 0 ? visual.lines[activeIdx - 1].text : ""
            let curText = visual.lines[activeIdx].text
            let nextText = (activeIdx + 1 < visual.lines.count) ? visual.lines[activeIdx + 1].text : ""

            drawText(prevText, in: topRect(x: 32, topY: 66, w: w - 64, h: 40, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 17 * scale, weight: .medium), color: visual.primaryInk.withAlpha(0.38), alignment: .center, maxLines: 1, ctx: ctx)
            drawText(curText, in: topRect(x: 26, topY: 112, w: w - 52, h: 86, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 28 * scale, weight: .bold), color: visual.primaryInk, alignment: .center, maxLines: 2, ctx: ctx)
            drawText(nextText, in: topRect(x: 32, topY: 204, w: w - 64, h: 40, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 17 * scale, weight: .medium), color: visual.primaryInk.withAlpha(0.46), alignment: .center, maxLines: 1, ctx: ctx)
        } else {
            drawNoLyricsFallback(ctx: ctx, w: w, h: h, visual: visual, topY: 84, boxH: 150)
        }

        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 28, topY: h - 24, w: w - 56, h: 6, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
        }
    }

    private func drawLyricSpotlight(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, trackSec: Double, progress: CGFloat) {
        drawLyricsHeader(ctx: ctx, w: w, h: h, visual: visual)
        let activeIdx = resolveActiveLyricIndex(visual: visual, trackSec: trackSec)
        let scale = CGFloat(visual.widget.lyricFontScale)

        if activeIdx >= 0, activeIdx < visual.lines.count {
            let text = visual.lines[activeIdx].text
            drawText(text, in: topRect(x: 28, topY: 68, w: w - 56, h: 176, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 35 * scale, weight: .heavy), color: visual.primaryInk, alignment: .center, maxLines: 3, ctx: ctx)
        } else {
            drawNoLyricsFallback(ctx: ctx, w: w, h: h, visual: visual, topY: 78, boxH: 150)
        }

        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 28, topY: h - 22, w: w - 56, h: 6, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
        }
    }

    private func drawLyricBilingual(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, trackSec: Double, progress: CGFloat) {
        drawLyricsHeader(ctx: ctx, w: w, h: h, visual: visual)
        let activeIdx = resolveActiveLyricIndex(visual: visual, trackSec: trackSec)
        let scale = CGFloat(visual.widget.lyricFontScale)

        if activeIdx >= 0, activeIdx < visual.lines.count {
            let line = visual.lines[activeIdx]
            drawText(line.text, in: topRect(x: 28, topY: 68, w: w - 56, h: 98, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 27 * scale, weight: .bold), color: visual.primaryInk, alignment: .center, maxLines: 2, ctx: ctx)
            let sub = resolvedTranslation(for: line, visual: visual)
                ?? (activeIdx + 1 < visual.lines.count ? visual.lines[activeIdx + 1].text : visual.artist)
            drawText(sub, in: topRect(x: 32, topY: 174, w: w - 64, h: 72, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 20 * scale, weight: .semibold), color: visual.accent, alignment: .center, maxLines: 2, ctx: ctx)
        } else {
            drawNoLyricsFallback(ctx: ctx, w: w, h: h, visual: visual, topY: 84, boxH: 150)
        }

        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 28, topY: h - 24, w: w - 56, h: 6, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
        }
    }

    private func drawLyricArtSplit(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, trackSec: Double, progress: CGFloat) {
        let artSize: CGFloat = 192
        drawRoundedImage(visual.artwork, in: topRect(x: 26, topY: 36, w: artSize, h: artSize, canvasH: h), radius: 20, ctx: ctx, fallbackAccent: visual.accent)
        drawText(visual.title, in: topRect(x: 26, topY: 242, w: artSize, h: 28, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 18, weight: .bold), color: visual.primaryInk, alignment: .left, maxLines: 1, ctx: ctx)
        drawText(visual.artist, in: topRect(x: 26, topY: 272, w: artSize, h: 22, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 14, weight: .medium), color: visual.secondaryInk, alignment: .left, maxLines: 1, ctx: ctx)

        let lx = 26 + artSize + 24
        let lw = w - lx - 24
        let activeIdx = resolveActiveLyricIndex(visual: visual, trackSec: trackSec)
        let scale = CGFloat(visual.widget.lyricFontScale)

        if activeIdx >= 0, activeIdx < visual.lines.count {
            let line = visual.lines[activeIdx]
            let prev = activeIdx > 0 ? visual.lines[activeIdx - 1].text : ""
            let next = (activeIdx + 1 < visual.lines.count) ? visual.lines[activeIdx + 1].text : ""
            drawText(prev, in: topRect(x: lx, topY: 44, w: lw, h: 42, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 16 * scale, weight: .medium), color: visual.primaryInk.withAlpha(0.36), alignment: .left, maxLines: 1, ctx: ctx)
            drawText(line.text, in: topRect(x: lx, topY: 96, w: lw, h: 120, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 27 * scale, weight: .bold), color: visual.primaryInk, alignment: .left, maxLines: 3, ctx: ctx)
            let bottomLine = resolvedTranslation(for: line, visual: visual) ?? next
            drawText(bottomLine, in: topRect(x: lx, topY: 226, w: lw, h: 58, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 17 * scale, weight: .medium), color: visual.accent, alignment: .left, maxLines: 2, ctx: ctx)
        } else {
            drawText(visual.title, in: topRect(x: lx, topY: 112, w: lw, h: 68, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 24, weight: .bold), color: visual.primaryInk, alignment: .left, maxLines: 2, ctx: ctx)
            drawText("Đang phát nhạc…", in: topRect(x: lx, topY: 186, w: lw, h: 28, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 16, weight: .medium), color: visual.secondaryInk, alignment: .left, maxLines: 1, ctx: ctx)
        }

        if visual.widget.showProgress {
            drawProgressBar(in: topRect(x: 26, topY: h - 26, w: w - 52, h: 6, canvasH: h), progress: progress, accent: visual.accent, trackColor: visual.primaryInk.withAlpha(0.18), ctx: ctx)
        }
    }

    private func drawNoLyricsFallback(ctx: CGContext, w: CGFloat, h: CGFloat, visual: MusicPiPVisualSnapshot, topY: CGFloat, boxH: CGFloat) {
        drawText(visual.title, in: topRect(x: 32, topY: topY + 12, w: w - 64, h: 64, canvasH: h), font: visual.widget.fontStyle.uiFont(size: 26, weight: .bold), color: visual.primaryInk, alignment: .center, maxLines: 2, ctx: ctx)
        let sub = visual.lines.first?.text ?? (visual.artist.isEmpty ? "Chưa có lời đồng bộ cho bài hát này" : visual.artist)
        drawText(sub, in: topRect(x: 32, topY: topY + 84, w: w - 64, h: max(36, boxH - 84), canvasH: h), font: visual.widget.fontStyle.uiFont(size: 17, weight: .medium), color: visual.secondaryInk, alignment: .center, maxLines: 2, ctx: ctx)
    }
}

// MARK: - Permanently Mounted Display Layer Anchor (Always in Window Hierarchy!)

final class MusicPiPDisplayHostUIView: UIView {
    let displayLayer = AVSampleBufferDisplayLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        alpha = 0.015
        displayLayer.videoGravity = .resizeAspect
        layer.addSublayer(displayLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = bounds
        CATransaction.commit()
    }
}

struct MusicPiPAnchorView: UIViewRepresentable {
    var controller: MusicPiPController

    func makeUIView(context: Context) -> MusicPiPDisplayHostUIView {
        controller.hostView
    }

    func updateUIView(_ uiView: MusicPiPDisplayHostUIView, context: Context) {
        // Lazy PiP controller creation: NEVER instantiate AVPictureInPictureController at app launch
        // (avoids competing with Cinema / Shorts Video PiP!). Only created when user invokes Music PiP.
    }
}

// MARK: - Main Music & Time-Synced Lyrics System PiP Controller

@MainActor
@Observable
final class MusicPiPController {
    var isPiPActive: Bool = false
    var isPiPPossible: Bool = false
    var pendingPiPStart: Bool = false

    @ObservationIgnored let hostView = MusicPiPDisplayHostUIView(frame: CGRect(x: 0, y: 0, width: 160, height: 90))
    @ObservationIgnored private let stateBox = MusicPiPStateBox()
    @ObservationIgnored private let renderer = MusicPiPCoreGraphicsRenderer()
    @ObservationIgnored private let renderQueue = DispatchQueue(label: "app.meine.music.pip.render", qos: .userInitiated)
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var delegateProxy: MusicPiPDelegateProxy?
    @ObservationIgnored private var possibleObs: NSKeyValueObservation?
    @ObservationIgnored private var activeObs: NSKeyValueObservation?
    @ObservationIgnored private nonisolated(unsafe) var flushObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var policyObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var renderTimer: DispatchSourceTimer?
    @ObservationIgnored private var pendingStartDeadline: Date?
    @ObservationIgnored private var visualRevision: UInt64 = 0
    @ObservationIgnored private var lastDirtyKey: String = ""
    @ObservationIgnored private var isRenderScheduled: Bool = false
    @ObservationIgnored private var pendingForcedRender: Bool = false

    init() {
        PiPCoordinator.shared.register(owner: .music) { [weak self] in
            self?.stopPiPIfActive()
        }

        flushObserver = NotificationCenter.default.addObserver(
            forName: AVSampleBufferVideoRenderer.requiresFlushToResumeDecodingDidChangeNotification,
            object: hostView.displayLayer.sampleBufferRenderer,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let sr = self.hostView.displayLayer.sampleBufferRenderer
                if sr.requiresFlushToResumeDecoding || sr.status == .failed {
                    sr.flush()
                    if self.isPiPActive {
                        self.enqueueFrameNow(force: true)
                    }
                }
            }
        }

        policyObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("meine.audio.policy"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let owner = note.userInfo?["owner"] as? String
            let token = note.userInfo?["policy"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                if token == "videoExclusive" && owner != "music" {
                    self.stopPiPIfActive()
                }
            }
        }
    }

    deinit {
        if let obs = flushObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = policyObserver { NotificationCenter.default.removeObserver(obs) }
        renderTimer?.cancel()
    }

    func configureCallbacks(
        onSetPlaying: @escaping @Sendable (Bool) -> Void,
        onSkipInterval: @escaping @Sendable (Double) -> Void,
        onRestoreUI: @escaping @Sendable () -> Void
    ) {
        stateBox.setCallbacks(
            onSetPlaying: onSetPlaying,
            onSkipInterval: onSkipInterval,
            onRestoreUI: onRestoreUI
        )
    }

    private func tearDownController() {
        possibleObs?.invalidate()
        possibleObs = nil
        activeObs?.invalidate()
        activeObs = nil
        pipController?.delegate = nil
        pipController = nil
        delegateProxy = nil
        isPiPPossible = false
        PiPCoordinator.shared.release(.music)
    }

    func ensureControllerBoundIfReady() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }
        guard pipController == nil else { return }
        guard hostView.window != nil, hostView.displayLayer.superlayer != nil else { return }

        let proxy = MusicPiPDelegateProxy(stateBox: stateBox, controller: self)
        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: hostView.displayLayer,
            playbackDelegate: proxy
        )
        let pip = AVPictureInPictureController(contentSource: contentSource)
        pip.canStartPictureInPictureAutomaticallyFromInline = false
        pip.delegate = proxy
        delegateProxy = proxy
        pipController = pip
        isPiPPossible = pip.isPictureInPicturePossible
        isPiPActive = pip.isPictureInPictureActive

        possibleObs = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] _, change in
            let possible = change.newValue ?? false
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPiPPossible = possible
                if possible && self.pendingPiPStart {
                    if let deadline = self.pendingStartDeadline, Date() <= deadline {
                        self.startPreparedPiP()
                    } else {
                        self.pendingPiPStart = false
                        self.pendingStartDeadline = nil
                    }
                }
            }
        }
        activeObs = pip.observe(\.isPictureInPictureActive, options: [.initial, .new]) { [weak self] _, change in
            let active = change.newValue ?? false
            Task { @MainActor [weak self] in
                self?.isPiPActive = active
            }
        }
    }

    func updatePlaybackState(isPlaying: Bool, seconds: Double, duration: Double, rate: Double = 1.0) {
        let hostNow = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        let prev = stateBox.readPlayback()
        let next = MusicPiPPlaybackSnapshot(
            isPlaying: isPlaying,
            anchorSeconds: seconds.isFinite ? max(0, seconds) : 0,
            anchorHostTime: hostNow,
            duration: duration.isFinite ? max(0, duration) : 0,
            rate: rate > 0 ? rate : 1.0
        )
        stateBox.writePlayback(next)

        let playChanged = prev.isPlaying != next.isPlaying
        let durChanged = abs(prev.duration - next.duration) > 0.5
        let projectedPrev = prev.currentTrackSeconds(atHostTime: hostNow)
        let jumped = abs(projectedPrev - next.anchorSeconds) > 0.9
        if playChanged || durChanged || jumped {
            pipController?.invalidatePlaybackState()
            if isPiPActive {
                enqueueFrameNow(force: true)
                reconfigureTimer()
            }
        }
    }

    func updateVisualState(
        widget: MusicWidgetConfig,
        title: String,
        artist: String,
        qualityBadge: String?,
        artwork: UIImage?,
        palette: MusicWidgetResolvedPalette,
        lines: [LyricLine],
        syncMode: LyricSyncMode,
        aiTranslations: [Int: String],
        showAITranslation: Bool,
        timeOffset: Double
    ) {
        visualRevision &+= 1
        let traitStyle: UIUserInterfaceStyle = palette.isDarkSurface ? .dark : .light
        let snap = MusicPiPVisualSnapshot(
            widget: widget,
            title: title.isEmpty ? "Chưa phát bài hát" : title,
            artist: artist.isEmpty ? "Meine" : artist,
            qualityBadge: qualityBadge,
            artwork: artwork?.cgImage,
            bgTop: MusicPiPColorRGBA(color: palette.bgStartColor, traitStyle: traitStyle),
            bgBottom: MusicPiPColorRGBA(color: palette.bgEndColor, traitStyle: traitStyle),
            primaryInk: MusicPiPColorRGBA(color: palette.primaryInkColor, traitStyle: traitStyle),
            secondaryInk: MusicPiPColorRGBA(color: palette.secondaryInkColor, traitStyle: traitStyle),
            accent: MusicPiPColorRGBA(color: palette.accentColor, traitStyle: traitStyle),
            accentInk: MusicPiPColorRGBA(color: palette.accentInkColor, traitStyle: traitStyle),
            rim: MusicPiPColorRGBA(color: palette.borderColor, traitStyle: traitStyle),
            isDarkSurface: palette.isDarkSurface,
            lines: lines,
            syncMode: syncMode,
            aiTranslations: aiTranslations,
            showAITranslation: showAITranslation,
            timeOffset: timeOffset,
            visualRevision: visualRevision
        )
        stateBox.writeVisual(snap)
        if isPiPActive {
            enqueueFrameNow(force: true)
            reconfigureTimer()
        }
    }

    /// Starts or stops Music & Time-Synced Lyrics System PiP. Returns `true` if started or queued to start.
    @discardableResult
    func startOrTogglePiP(forceStart: Bool = false) -> Bool {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return false }
        PiPCoordinator.shared.claim(.music)
        AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
        ensureControllerBoundIfReady()

        if let pip = pipController, pip.isPictureInPictureActive {
            if forceStart {
                enqueueFrameNow(force: true)
                reconfigureTimer()
                return true
            }
            pip.stopPictureInPicture()
            return false
        }

        // Pre-enqueue 2 clean frames BEFORE invoking startPictureInPicture() so AVKit knows aspect ratio & never shows black!
        prewarmFramesThenStart()
        return true
    }

    func stopPiPIfActive() {
        pendingPiPStart = false
        pendingStartDeadline = nil
        stopTimer()
        if let pip = pipController, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        isPiPActive = false
        tearDownController()
    }

    private func prewarmFramesThenStart() {
        pendingPiPStart = true
        pendingStartDeadline = Date().addingTimeInterval(4.0)
        let sr = hostView.displayLayer.sampleBufferRenderer
        if sr.status == .failed || sr.requiresFlushToResumeDecoding {
            sr.flush()
        }
        let pair = stateBox.readBoth()
        let renderer = self.renderer
        renderQueue.async { [weak self] in
            let now = CMClockGetTime(CMClockGetHostTimeClock()).seconds
            let sb1 = renderer.renderSampleBuffer(playback: pair.playback, visual: pair.visual, hostNow: now)
            let sb2 = renderer.renderSampleBuffer(playback: pair.playback, visual: pair.visual, hostNow: now + 0.033)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let r = self.hostView.displayLayer.sampleBufferRenderer
                    if r.status == .failed || r.requiresFlushToResumeDecoding {
                        r.flush()
                    }
                    if let sb1, r.isReadyForMoreMediaData { r.enqueue(sb1) }
                    if let sb2, r.isReadyForMoreMediaData { r.enqueue(sb2) }
                    self.ensureControllerBoundIfReady()
                    self.pipController?.invalidatePlaybackState()
                    if self.pipController?.isPictureInPicturePossible == true {
                        self.startPreparedPiP()
                    } else {
                        // Retry slightly later while AVPictureInPictureController settles after initial frame enqueue
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                            MainActor.assumeIsolated {
                                guard let self, self.pendingPiPStart else { return }
                                if self.pipController?.isPictureInPicturePossible == true {
                                    self.startPreparedPiP()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func startPreparedPiP() {
        guard pendingPiPStart, let pip = pipController else { return }
        pendingPiPStart = false
        pendingStartDeadline = nil
        pip.invalidatePlaybackState()
        if !pip.isPictureInPictureActive && pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
        }
    }

    // MARK: - Delegate Lifecycle Hooks

    fileprivate func handlePiPWillStart() {
        isPiPActive = true
        pendingPiPStart = false
        pendingStartDeadline = nil
        enqueueFrameNow(force: true)
    }

    fileprivate func handlePiPDidStart() {
        isPiPActive = true
        reconfigureTimer()
    }

    fileprivate func handlePiPDidStop() {
        isPiPActive = false
        pendingPiPStart = false
        pendingStartDeadline = nil
        pendingForcedRender = false
        stopTimer()
        tearDownController()
    }

    fileprivate func handlePiPFailedToStart() {
        isPiPActive = false
        pendingPiPStart = false
        pendingStartDeadline = nil
        pendingForcedRender = false
        stopTimer()
        tearDownController()
    }

    // MARK: - Adaptive Background-Safe Frame Pump (0 Hz Paused / 2 Hz Line / 6–10 Hz Spin & Karaoke)

    private func desiredFrameIntervalMs() -> Int? {
        let pair = stateBox.readBoth()
        guard pair.playback.isPlaying else { return nil }
        let style = pair.visual.widget.style
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let highMotion: Bool = {
            switch style {
            case .cdCrystal, .vinylDisc, .cassette:
                return pair.visual.widget.animateSpin
            case .compactBar:
                return true
            case .lyricKaraoke:
                return pair.visual.syncMode == .wordSynced || pair.visual.syncMode == .lineSynced
            default:
                return false
            }
        }()
        if highMotion {
            return lowPower ? 166 : 110 // ~6 Hz in Low Power, ~9 Hz normal
        }
        return lowPower ? 500 : 350 // ~2–3 Hz with dirty-check skipping idle renders
    }

    private func reconfigureTimer() {
        stopTimer()
        guard isPiPActive, let intervalMs = desiredFrameIntervalMs() else {
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: renderQueue)
        timer.schedule(deadline: .now() + .milliseconds(intervalMs), repeating: .milliseconds(intervalMs), leeway: .milliseconds(25))
        timer.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.enqueueFrameNow(force: false)
            }
        }
        renderTimer = timer
        timer.resume()
    }

    private func stopTimer() {
        renderTimer?.cancel()
        renderTimer = nil
    }

    private func enqueueFrameNow(force: Bool) {
        if isRenderScheduled {
            if force {
                pendingForcedRender = true
            }
            return
        }
        let pair = stateBox.readBoth()
        let hostNow = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        let trackSec = pair.playback.currentTrackSeconds(atHostTime: hostNow)

        // Dirty-check non-high-motion widgets to keep CPU ~0% in background between lyric line transitions
        let style = pair.visual.widget.style
        let continuousMotion = pair.playback.isPlaying && (
            ((style == .cdCrystal || style == .vinylDisc || style == .cassette) && pair.visual.widget.animateSpin)
                || style == .compactBar
                || style == .lyricKaraoke
        )
        if !force && !continuousMotion {
            let lineIdx = (pair.visual.syncMode != .unsynced && !pair.visual.lines.isEmpty)
                ? LyricParser.activeLineIndex(in: pair.visual.lines, at: trackSec + pair.visual.timeOffset)
                : -1
            let secBucket = Int(trackSec.rounded(.down))
            let key = "\(pair.visual.visualRevision)|\(pair.playback.isPlaying ? 1 : 0)|\(lineIdx)|\(secBucket)"
            if key == lastDirtyKey { return }
            lastDirtyKey = key
        } else {
            lastDirtyKey = ""
        }

        isRenderScheduled = true
        pendingForcedRender = false
        let renderer = self.renderer
        renderQueue.async { [weak self] in
            let sb = renderer.renderSampleBuffer(playback: pair.playback, visual: pair.visual, hostNow: hostNow)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isRenderScheduled = false
                    if let sb {
                        let sr = self.hostView.displayLayer.sampleBufferRenderer
                        if sr.status == .failed || sr.requiresFlushToResumeDecoding {
                            sr.flush()
                        }
                        if sr.isReadyForMoreMediaData {
                            sr.enqueue(sb)
                        }
                    }
                    if self.pendingForcedRender && self.isPiPActive {
                        self.pendingForcedRender = false
                        self.enqueueFrameNow(force: true)
                    }
                }
            }
        }
    }
}
