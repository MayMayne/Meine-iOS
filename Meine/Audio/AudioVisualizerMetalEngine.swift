import Metal
import MetalKit
import SwiftUI
import UIKit

// MARK: - Shared 256-Byte Aligned Metal Uniform Contract (Matches AudioVisualizerShaders.metal 1:1)

struct VisualizerMetalUniforms {
    var viewportAndTime: SIMD4<Float>   // xy = resolution px, z = phase/time, w = aspect
    var audioEnergy: SIMD4<Float>       // x = bass, y = mid, z = treble, w = overall
    var fxParams: SIMD4<Float>          // x = beatFlash, y = bloomStrength, z = presetIndex (0..23), w = isPlaying
    var touchAndVU: SIMD4<Float>        // xy = touchUV (0..1), z = touchStrength, w = vuLeft
    var extraState: SIMD4<Float>        // x = vuRight, y = vuLeftPeak, z = vuRightPeak, w = dpiScale
    var stop0: SIMD4<Float>
    var stop1: SIMD4<Float>
    var stop2: SIMD4<Float>
    var stop3: SIMD4<Float>
    var stop4: SIMD4<Float>
    var highlight: SIMD4<Float>
    var bgTop: SIMD4<Float>
    var bgMid: SIMD4<Float>
    var bgBot: SIMD4<Float>
    var glowA: SIMD4<Float>
    var glowB: SIMD4<Float>
}

struct VisualizerBloomPassParams {
    var texelAndThreshold: SIMD4<Float> // xy = 1 / srcSize, z = threshold, w = scatterOffset
}

// MARK: - Preset Index Mapping & Cross-Architecture IEEE-754 Half-Float Helper

extension AudioVisualizerPreset {
    /// Deterministic 0...24 shader dispatch index matching `visualizerSceneFragment` in AudioVisualizerShaders.metal.
    var metalShaderIndex: Int {
        switch self {
        case .audioTunnel: return 0
        case .prismBars: return 1
        case .mirrorHorizon: return 2
        case .neonSkyline: return 3
        case .liquidEQ: return 4
        case .floatingCapsules: return 5
        case .solarHalo: return 6
        case .laserOscilloscope: return 7
        case .lissajousCurve: return 8
        case .dnaHelix: return 9
        case .auroraRibbon: return 10
        case .pulseRings: return 11
        case .nebulaParticles: return 12
        case .matrixLED: return 13
        case .vinylSpectrum: return 14
        case .duneWaves: return 15
        case .crystalShards: return 16
        case .bassFireworks: return 17
        case .sonarRadar: return 18
        case .cyberColumns: return 19
        case .harmonicSilk: return 20
        case .blackHole: return 21
        case .orbitRings: return 22
        case .classicVU: return 23
        case .paperCut: return 24
        }
    }
}

enum VisualizerMetalMath {
    /// Converts SwiftUI `Color` into linear-friendly RGBA `SIMD4<Float>` clamped cleanly to `[0, 1]`.
    static func colorToFloat4(_ color: Color) -> SIMD4<Float> {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        let ui = UIColor(color)
        if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return SIMD4<Float>(
                Float(min(max(r, 0), 1)),
                Float(min(max(g, 0), 1)),
                Float(min(max(b, 0), 1)),
                Float(min(max(a, 0), 1))
            )
        }
        if let comps = ui.cgColor.components, comps.count >= 3 {
            return SIMD4<Float>(Float(comps[0]), Float(comps[1]), Float(comps[2]), 1)
        }
        return SIMD4<Float>(0.05, 0.06, 0.10, 1)
    }

    /// Pure Swift IEEE-754 binary32 -> binary16 conversion (works identically on arm64 & x86_64 Simulator).
    static func floatToHalfBits(_ value: Float) -> UInt16 {
        let bits = value.bitPattern
        let sign = UInt16((bits >> 16) & 0x8000)
        let exp = Int((bits >> 23) & 0xFF) - 127 + 15
        var frac = (bits >> 13) & 0x03FF
        if exp <= 0 {
            if exp < -10 { return sign }
            let mant = (bits & 0x007FFFFF) | 0x00800000
            let shift = 14 - exp
            return sign | UInt16(mant >> shift)
        } else if exp >= 31 {
            return sign | 0x7BFF // clamp finite max half (~65504)
        }
        // Round-to-nearest-even nudge
        if ((bits >> 12) & 1) != 0 {
            frac += 1
            if frac == 0x0400 {
                return sign | UInt16((exp + 1) << 10)
            }
        }
        return sign | UInt16(exp << 10) | UInt16(frac)
    }

    /// Packs live smoothed FFT, peak-hold, and stereo PCM waveform into 128×4 IEEE-754 half-floats (1024 bytes).
    static func packAudioTexels(state: AudioVisualizerRuntimeState, into buffer: inout [UInt16]) {
        let width = 128
        if buffer.count != width * 4 {
            buffer = [UInt16](repeating: 0, count: width * 4)
        }
        let binCount = state.bins.count
        let peakCount = state.peaks.count
        let waveCount = state.waveform.count
        let waveRCount = state.waveformRight.count
        guard binCount > 1, waveCount > 1 else { return }

        for i in 0..<width {
            let u = Float(i) / Float(width - 1)
            let bPos = u * Float(binCount - 1)
            let b0 = min(Int(bPos), binCount - 1)
            let b1 = min(b0 + 1, binCount - 1)
            let bf = bPos - Float(b0)
            let fftVal = state.bins[b0] * (1.0 - bf) + state.bins[b1] * bf

            let p0 = min(b0, max(0, peakCount - 1))
            let p1 = min(b1, max(0, peakCount - 1))
            let peakVal = peakCount > 0 ? (state.peaks[p0] * (1.0 - bf) + state.peaks[p1] * bf) : fftVal

            let wIdx = min(i, waveCount - 1)
            let wL = state.waveform[wIdx]
            let wR = wIdx < waveRCount ? state.waveformRight[wIdx] : wL

            let base = i * 4
            buffer[base]     = floatToHalfBits(fftVal)
            buffer[base + 1] = floatToHalfBits(peakVal)
            buffer[base + 2] = floatToHalfBits(wL)
            buffer[base + 3] = floatToHalfBits(wR)
        }
    }

    static func makeUniforms(
        viewportPixels: CGSize,
        dpiScale: Float,
        preset: AudioVisualizerPreset,
        colors: ResolvedVisualizerColors,
        state: AudioVisualizerRuntimeState,
        isPlaying: Bool,
        touchUV: CGPoint
    ) -> VisualizerMetalUniforms {
        let w = max(Float(viewportPixels.width), 2.0)
        let h = max(Float(viewportPixels.height), 2.0)
        return VisualizerMetalUniforms(
            viewportAndTime: SIMD4<Float>(w, h, Float(state.phase), w / h),
            audioEnergy: SIMD4<Float>(
                Float(state.bassEnergy),
                Float(state.midEnergy),
                Float(state.trebleEnergy),
                Float(state.overallEnergy)
            ),
            fxParams: SIMD4<Float>(
                Float(state.beatFlash),
                preset.gpuBloomStrength,
                Float(preset.metalShaderIndex),
                isPlaying ? 1.0 : 0.0
            ),
            touchAndVU: SIMD4<Float>(
                Float(min(max(touchUV.x, 0), 1)),
                Float(min(max(touchUV.y, 0), 1)),
                Float(state.touchStrength),
                Float(state.vuLeft)
            ),
            extraState: SIMD4<Float>(
                Float(state.vuRight),
                Float(state.vuLeftPeak),
                Float(state.vuRightPeak),
                max(dpiScale, 1.0)
            ),
            stop0: colorToFloat4(colors.stop0),
            stop1: colorToFloat4(colors.stop1),
            stop2: colorToFloat4(colors.stop2),
            stop3: colorToFloat4(colors.stop3),
            stop4: colorToFloat4(colors.stop4),
            highlight: colorToFloat4(colors.highlight),
            bgTop: colorToFloat4(colors.bgTop),
            bgMid: colorToFloat4(colors.bgMid),
            bgBot: colorToFloat4(colors.bgBot),
            glowA: colorToFloat4(colors.glowA),
            glowB: colorToFloat4(colors.glowB)
        )
    }
}

// MARK: - Shared Compiled Metal Pipelines & Offscreen Thumbnail Renderer

final class AudioVisualizerMetalPipelineHub: @unchecked Sendable {
    static let shared: AudioVisualizerMetalPipelineHub? = AudioVisualizerMetalPipelineHub()

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let scenePipeline: MTLRenderPipelineState
    let bloomPrefilterPipeline: MTLRenderPipelineState
    let kawaseDownPipeline: MTLRenderPipelineState
    let kawaseUpPipeline: MTLRenderPipelineState
    let compositePipeline: MTLRenderPipelineState

    private let thumbnailCache = NSCache<NSString, UIImage>()
    private let thumbLock = NSLock()

    private init?() {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue(),
              let library = Self.resolveDefaultLibrary(device: dev),
              let vertFn = library.makeFunction(name: "visualizerFullscreenVertex"),
              let sceneFn = library.makeFunction(name: "visualizerSceneFragment"),
              let prefilterFn = library.makeFunction(name: "visualizerBloomPrefilter"),
              let downFn = library.makeFunction(name: "visualizerKawaseDown"),
              let upFn = library.makeFunction(name: "visualizerKawaseUp"),
              let compFn = library.makeFunction(name: "visualizerCompositeFragment") else {
            return nil
        }

        func makePipe(_ frag: MTLFunction, pixelFormat: MTLPixelFormat) -> MTLRenderPipelineState? {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertFn
            desc.fragmentFunction = frag
            desc.colorAttachments[0].pixelFormat = pixelFormat
            return try? dev.makeRenderPipelineState(descriptor: desc)
        }

        guard let sceneP = makePipe(sceneFn, pixelFormat: .rgba16Float),
              let preP = makePipe(prefilterFn, pixelFormat: .rgba16Float),
              let downP = makePipe(downFn, pixelFormat: .rgba16Float),
              let upP = makePipe(upFn, pixelFormat: .rgba16Float),
              let compP = makePipe(compFn, pixelFormat: .bgra8Unorm) else {
            return nil
        }

        self.device = dev
        self.commandQueue = queue
        self.scenePipeline = sceneP
        self.bloomPrefilterPipeline = preP
        self.kawaseDownPipeline = downP
        self.kawaseUpPipeline = upP
        self.compositePipeline = compP
        self.thumbnailCache.countLimit = 64
    }

    private static func resolveDefaultLibrary(device: MTLDevice) -> MTLLibrary? {
        if let lib = device.makeDefaultLibrary() {
            return lib
        }
        for bundle in Bundle.allBundles {
            if let lib = try? device.makeDefaultLibrary(bundle: bundle),
               lib.makeFunction(name: "visualizerSceneFragment") != nil {
                return lib
            }
        }
        return nil
    }

    /// Renders a crisp, cached offscreen Metal GPU thumbnail image for the 24-preset grid sheet.
    func renderThumbnail(
        preset: AudioVisualizerPreset,
        palette: AudioVisualizerPalette,
        accentColors: [Color],
        usePresetSignature: Bool,
        pixelSize: CGSize = CGSize(width: 240, height: 152)
    ) -> UIImage? {
        let accentTag: String = {
            guard let first = accentColors.first else { return "none" }
            let c = VisualizerMetalMath.colorToFloat4(first)
            return "\(Int(c.x * 31))_\(Int(c.y * 31))_\(Int(c.z * 31))"
        }()
        let key = "\(preset.rawValue)-\(palette.rawValue)-\(usePresetSignature)-\(accentTag)-\(Int(pixelSize.width))x\(Int(pixelSize.height))" as NSString
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }
        thumbLock.lock()
        defer { thumbLock.unlock() }
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }

        let w = max(32, Int(pixelSize.width))
        let h = max(32, Int(pixelSize.height))
        let outDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        outDesc.usage = [.renderTarget, .shaderRead]
        outDesc.storageMode = .shared
        guard let outTex = device.makeTexture(descriptor: outDesc) else { return nil }

        let targets = AudioVisualizerMetalTargets()
        targets.ensureSize(device: device, width: w, height: h)
        guard let audioTex = Self.makeAudioTexture(device: device) else { return nil }

        let state = AudioVisualizerRuntimeState()
        state.seedStaticPreview()
        var texels: [UInt16] = []
        VisualizerMetalMath.packAudioTexels(state: state, into: &texels)
        texels.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                audioTex.replace(region: MTLRegionMake1D(0, 128), mipmapLevel: 0, withBytes: base, bytesPerRow: 0)
            }
        }

        let colors = usePresetSignature
            ? preset.signatureWorld(accentColors: accentColors)
            : palette.resolve(accentColors: accentColors)
        var uniforms = VisualizerMetalMath.makeUniforms(
            viewportPixels: CGSize(width: w, height: h),
            dpiScale: 2.0,
            preset: preset,
            colors: colors,
            state: state,
            isPlaying: true,
            touchUV: .zero
        )

        guard let cmd = commandQueue.makeCommandBuffer() else { return nil }
        encodeFullPipeline(
            commandBuffer: cmd,
            targets: targets,
            audioTexture: audioTex,
            outputTexture: outTex,
            uniforms: &uniforms
        )
        cmd.commit()
        cmd.waitUntilCompleted()

        let bytesPerRow = w * 4
        var rawBytes = [UInt8](repeating: 0, count: bytesPerRow * h)
        outTex.getBytes(&rawBytes, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        guard let provider = CGDataProvider(data: Data(rawBytes) as CFData),
              let cgImage = CGImage(
                width: w,
                height: h,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            return nil
        }
        let image = UIImage(cgImage: cgImage, scale: 2.0, orientation: .up)
        thumbnailCache.setObject(image, forKey: key)
        return image
    }

    static func makeAudioTexture(device: MTLDevice) -> MTLTexture? {
        let desc = MTLTextureDescriptor()
        desc.textureType = .type1D
        desc.pixelFormat = .rgba16Float
        desc.width = 128
        desc.height = 1
        desc.depth = 1
        desc.mipmapLevelCount = 1
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        return device.makeTexture(descriptor: desc)
    }

    /// Encodes the complete 5-pass HDR cinema visualizer pipeline (Scene -> 4-Level Dual-Kawase Bloom -> ACES Filmic Composite).
    func encodeFullPipeline(
        commandBuffer: MTLCommandBuffer,
        targets: AudioVisualizerMetalTargets,
        audioTexture: MTLTexture,
        outputTexture: MTLTexture,
        uniforms: inout VisualizerMetalUniforms
    ) {
        guard let sceneTex = targets.sceneTex,
              targets.bloomDown.count == 4,
              targets.bloomUp.count == 3 else {
            return
        }

        // PASS 1: Full-Res FP16 HDR Analytic Scene Pass
        do {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = sceneTex
            rp.colorAttachments[0].loadAction = .dontCare
            rp.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: rp) {
                enc.setRenderPipelineState(scenePipeline)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<VisualizerMetalUniforms>.stride, index: 0)
                enc.setFragmentTexture(audioTexture, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
        }

        // PASS 2A: High-Threshold Bright-Pass Prefilter + Downsample 1/2 (Only true incandescent cores bloom!)
        do {
            let dst = targets.bloomDown[0]
            var bp = VisualizerBloomPassParams(
                texelAndThreshold: SIMD4<Float>(
                    1.0 / max(Float(sceneTex.width), 1.0),
                    1.0 / max(Float(sceneTex.height), 1.0),
                    0.88,
                    1.00
                )
            )
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = dst
            rp.colorAttachments[0].loadAction = .dontCare
            rp.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: rp) {
                enc.setRenderPipelineState(bloomPrefilterPipeline)
                enc.setFragmentBytes(&bp, length: MemoryLayout<VisualizerBloomPassParams>.stride, index: 0)
                enc.setFragmentTexture(sceneTex, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
        }

        // PASS 2B: Dual-Kawase Downsample Chain (1/2 -> 1/4 -> 1/8 -> 1/16)
        for level in 1..<4 {
            let src = targets.bloomDown[level - 1]
            let dst = targets.bloomDown[level]
            var bp = VisualizerBloomPassParams(
                texelAndThreshold: SIMD4<Float>(
                    1.0 / max(Float(src.width), 1.0),
                    1.0 / max(Float(src.height), 1.0),
                    0.0,
                    1.00
                )
            )
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = dst
            rp.colorAttachments[0].loadAction = .dontCare
            rp.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: rp) {
                enc.setRenderPipelineState(kawaseDownPipeline)
                enc.setFragmentBytes(&bp, length: MemoryLayout<VisualizerBloomPassParams>.stride, index: 0)
                enc.setFragmentTexture(src, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
        }

        // PASS 3: Dual-Kawase 8-Tap Tent Upsample Chain (1/16 -> 1/8 -> 1/4 -> 1/2)
        // bloomUp[2] (1/8) combines bloomDown[3] + bloomDown[2]
        // bloomUp[1] (1/4) combines bloomUp[2]   + bloomDown[1]
        // bloomUp[0] (1/2) combines bloomUp[1]   + bloomDown[0]
        for step in (0..<3).reversed() {
            let lowSrc = (step == 2) ? targets.bloomDown[3] : targets.bloomUp[step + 1]
            let highSrc = targets.bloomDown[step]
            let dst = targets.bloomUp[step]
            var bp = VisualizerBloomPassParams(
                texelAndThreshold: SIMD4<Float>(
                    1.0 / max(Float(lowSrc.width), 1.0),
                    1.0 / max(Float(lowSrc.height), 1.0),
                    0.0,
                    0.95
                )
            )
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = dst
            rp.colorAttachments[0].loadAction = .dontCare
            rp.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: rp) {
                enc.setRenderPipelineState(kawaseUpPipeline)
                enc.setFragmentBytes(&bp, length: MemoryLayout<VisualizerBloomPassParams>.stride, index: 0)
                enc.setFragmentTexture(lowSrc, index: 0)
                enc.setFragmentTexture(highSrc, index: 1)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
        }

        // PASS 4: Final ACES Filmic Composite + Touch Shockwave + Blue-Noise OLED Dither
        do {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = outputTexture
            rp.colorAttachments[0].loadAction = .dontCare
            rp.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: rp) {
                enc.setRenderPipelineState(compositePipeline)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<VisualizerMetalUniforms>.stride, index: 0)
                enc.setFragmentTexture(sceneTex, index: 0)
                enc.setFragmentTexture(targets.bloomUp[0], index: 1)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
        }
    }
}

// MARK: - Cached Offscreen FP16 HDR Render Targets (Zero Per-Frame Allocation)

final class AudioVisualizerMetalTargets {
    private(set) var width: Int = 0
    private(set) var height: Int = 0
    private(set) var sceneTex: MTLTexture?
    private(set) var bloomDown: [MTLTexture] = []
    private(set) var bloomUp: [MTLTexture] = []

    func ensureSize(device: MTLDevice, width w: Int, height h: Int) {
        let safeW = max(16, w)
        let safeH = max(16, h)
        if safeW == width && safeH == height && sceneTex != nil && bloomDown.count == 4 && bloomUp.count == 3 {
            return
        }
        width = safeW
        height = safeH

        func makeHDR(_ tw: Int, _ th: Int) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float,
                width: max(4, tw),
                height: max(4, th),
                mipmapped: false
            )
            desc.usage = [.renderTarget, .shaderRead]
            desc.storageMode = .private
            return device.makeTexture(descriptor: desc)
        }

        sceneTex = makeHDR(safeW, safeH)
        var downs: [MTLTexture] = []
        var ups: [MTLTexture] = []
        var cw = max(4, safeW / 2)
        var ch = max(4, safeH / 2)
        for level in 0..<4 {
            if let t = makeHDR(cw, ch) {
                downs.append(t)
            }
            if level < 3, let u = makeHDR(cw, ch) {
                ups.append(u)
            }
            cw = max(4, cw / 2)
            ch = max(4, ch / 2)
        }
        bloomDown = downs
        bloomUp = ups
    }
}

// MARK: - Real-Time SwiftUI MTKView Bridge

struct AudioVisualizerMetalView: UIViewRepresentable {
    var preset: AudioVisualizerPreset
    var palette: AudioVisualizerPalette
    var isPlaying: Bool
    var isActiveScene: Bool
    var accentColors: [Color]
    var usePresetSignature: Bool
    var touchPoint: CGPoint
    var touchTick: Int
    var spectrumProvider: () -> [Float]
    var waveformProvider: (() -> [Float])?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = AudioVisualizerMetalPipelineHub.shared?.device
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.clearColor = MTLClearColorMake(0.02, 0.02, 0.04, 1.0)
        view.isOpaque = true
        view.clipsToBounds = true
        view.backgroundColor = .black
        view.autoResizeDrawable = true
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = targetFPS()
        view.delegate = context.coordinator
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        context.coordinator.configure(view: view, from: self)
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        uiView.preferredFramesPerSecond = targetFPS()
        context.coordinator.configure(view: uiView, from: self)
    }

    @available(iOS 16.0, *)
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MTKView, context: Context) -> CGSize? {
        let w = proposal.width ?? 320
        let h = proposal.height ?? 240
        return CGSize(width: max(1, w), height: max(1, h))
    }

    @MainActor
    private func targetFPS() -> Int {
        switch ThermalGovernor.shared.tier {
        case .nominal: return 60
        case .moderate: return 30
        case .throttled: return 20
        case .critical: return 15
        }
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private let runtime = AudioVisualizerRuntimeState()
        private let targets = AudioVisualizerMetalTargets()
        private var audioTexture: MTLTexture?
        private var packedTexels: [UInt16] = [UInt16](repeating: 0, count: 128 * 4)

        private var preset: AudioVisualizerPreset = .audioTunnel
        private var palette: AudioVisualizerPalette = .neonCyber
        private var isPlaying: Bool = false
        private var isActiveScene: Bool = true
        private var accentColors: [Color] = []
        private var usePresetSignature: Bool = true
        private var lastTouchTick: Int = -1
        private var spectrumProvider: () -> [Float] = { [] }
        private var waveformProvider: (() -> [Float])? = nil
        private var needsOneStaticFrame: Bool = true

        override init() {
            super.init()
            runtime.seedStaticPreview()
            if let hub = AudioVisualizerMetalPipelineHub.shared {
                audioTexture = AudioVisualizerMetalPipelineHub.makeAudioTexture(device: hub.device)
            }
        }

        func configure(view: MTKView, from parent: AudioVisualizerMetalView) {
            let visualChanged = (preset != parent.preset)
                || (palette != parent.palette)
                || (usePresetSignature != parent.usePresetSignature)
                || (isPlaying != parent.isPlaying)

            preset = parent.preset
            palette = parent.palette
            isPlaying = parent.isPlaying
            isActiveScene = parent.isActiveScene
            accentColors = parent.accentColors
            usePresetSignature = parent.usePresetSignature
            spectrumProvider = parent.spectrumProvider
            waveformProvider = parent.waveformProvider

            if parent.touchTick != lastTouchTick && parent.touchTick > 0 {
                lastTouchTick = parent.touchTick
                runtime.triggerTouch(at: parent.touchPoint, strength: 1.0)
                needsOneStaticFrame = true
            }
            if visualChanged {
                needsOneStaticFrame = true
            }

            let shouldAnimate = isActiveScene && (isPlaying || runtime.touchStrength > 0.005)
            view.isPaused = !shouldAnimate
            if !shouldAnimate && needsOneStaticFrame && view.drawableSize.width >= 8 && view.drawableSize.height >= 8 {
                needsOneStaticFrame = false
                view.draw()
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            if view.isPaused && isActiveScene && size.width >= 8 && size.height >= 8 {
                needsOneStaticFrame = false
                view.draw()
            }
        }

        func draw(in view: MTKView) {
            guard let hub = AudioVisualizerMetalPipelineHub.shared,
                  let audioTex = audioTexture,
                  let drawable = view.currentDrawable else {
                return
            }

            let dSize = view.drawableSize
            guard dSize.width >= 8, dSize.height >= 8 else { return }

            // Cap internal render scale cleanly under thermal throttling to keep iPhone cool & 60fps silky
            let scaleCap: CGFloat = {
                switch ThermalGovernor.shared.tier {
                case .nominal: return 1.0
                case .moderate: return 0.85
                case .throttled, .critical: return 0.72
                }
            }()
            let renderW = max(16, Int(dSize.width * scaleCap))
            let renderH = max(16, Int(dSize.height * scaleCap))
            targets.ensureSize(device: hub.device, width: renderW, height: renderH)

            let now = Date.timeIntervalSinceReferenceDate
            if isPlaying || runtime.touchStrength > 0.004 {
                runtime.step(
                    now: now,
                    isPlaying: isPlaying,
                    rawSpectrum: isPlaying ? spectrumProvider() : [],
                    rawWaveform: isPlaying ? waveformProvider?() : nil
                )
                if !isPlaying && runtime.touchStrength <= 0.004 {
                    view.isPaused = true
                }
            } else if runtime.lastUpdateTime == 0 {
                runtime.seedStaticPreview()
                runtime.lastUpdateTime = now
            }

            VisualizerMetalMath.packAudioTexels(state: runtime, into: &packedTexels)
            packedTexels.withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    audioTex.replace(region: MTLRegionMake1D(0, 128), mipmapLevel: 0, withBytes: base, bytesPerRow: 0)
                }
            }

            let colors = usePresetSignature
                ? preset.signatureWorld(accentColors: accentColors)
                : palette.resolve(accentColors: accentColors)
            let boundsSize = view.bounds.size
            let touchUV = CGPoint(
                x: boundsSize.width > 1 ? runtime.touchPoint.x / boundsSize.width : 0.5,
                y: boundsSize.height > 1 ? runtime.touchPoint.y / boundsSize.height : 0.5
            )
            var uniforms = VisualizerMetalMath.makeUniforms(
                viewportPixels: CGSize(width: renderW, height: renderH),
                dpiScale: Float(max(view.contentScaleFactor * scaleCap, 1.0)),
                preset: preset,
                colors: colors,
                state: runtime,
                isPlaying: isPlaying,
                touchUV: touchUV
            )

            guard let cmd = hub.commandQueue.makeCommandBuffer() else { return }
            hub.encodeFullPipeline(
                commandBuffer: cmd,
                targets: targets,
                audioTexture: audioTex,
                outputTexture: drawable.texture,
                uniforms: &uniforms
            )
            cmd.present(drawable)
            cmd.commit()
        }
    }
}
