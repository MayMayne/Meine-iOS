import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import LocalAuthentication
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Liquid Metallic Ánh Kim Finishes (Pearl Opal, Liquid Silver, Champagne Gold, Rose Gold)

enum MetallicFinish: String, Codable, CaseIterable, Identifiable, Sendable {
    case pearlOpal
    case liquidSilver
    case champagneGold
    case roseGold
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pearlOpal: return "Ngọc Trai"
        case .liquidSilver: return "Bạc Thủy Ngân"
        case .champagneGold: return "Vàng Sâm-panh"
        case .roseGold: return "Vàng Hồng"
        case .none: return "Phẳng HSB"
        }
    }

    var subtitle: String {
        switch self {
        case .pearlOpal: return "Ánh ngọc trai ngũ sắc tinh khiết"
        case .liquidSilver: return "Bạc satin lấp lánh ánh kim"
        case .champagneGold: return "Lụa vàng champagne sang trọng"
        case .roseGold: return "Hồng ánh kim satin mềm mại"
        case .none: return "Màu nền phẳng theo ma trận HSB"
        }
    }

    var symbol: String {
        switch self {
        case .pearlOpal: return "sparkles"
        case .liquidSilver: return "moon.stars.fill"
        case .champagneGold: return "sun.max.fill"
        case .roseGold: return "heart.circle.fill"
        case .none: return "square.fill"
        }
    }

    var accentHex: String {
        switch self {
        case .pearlOpal: return "5A67D8"
        case .liquidSilver: return "4A5568"
        case .champagneGold: return "9B7634"
        case .roseGold: return "B5656A"
        case .none: return "177A94"
        }
    }

    /// High-contrast luminous metallic accent achieving >= 9:1 WCAG AAA contrast on dark metallic canvases.
    var darkAccentHex: String {
        switch self {
        case .pearlOpal: return "AEB9FF"
        case .liquidSilver: return "CBD5E1"
        case .champagneGold: return "F3D289"
        case .roseGold: return "F5B4B8"
        case .none: return "64D2FF"
        }
    }

    var lightStops: (base: String, mid: String, shadow: String, specular: String, iridescence: Float, shimmer: Float) {
        switch self {
        case .pearlOpal:     return ("FAF8FE", "EBE6F8", "D3CBEB", "FFFFFF", 0.88, 0.20)
        case .liquidSilver:  return ("ECEFF4", "C7CEDB", "9AA4B6", "FFFFFF", 0.16, 0.92)
        case .champagneGold: return ("F8EED8", "DEC394", "B6925C", "FFFDF5", 0.14, 0.28)
        case .roseGold:      return ("F9E8E4", "DFB9B4", "B99296", "FFF7EC", 0.38, 0.30)
        case .none:          return ("FFFFFF", "F5F5F7", "E8E8EC", "FFFFFF", 0.0, 0.0)
        }
    }

    var darkStops: (base: String, mid: String, shadow: String, specular: String, iridescence: Float, shimmer: Float) {
        switch self {
        case .pearlOpal:     return ("2B2F48", "1E2034", "11121F", "AEB8F4", 0.92, 0.28)
        case .liquidSilver:  return ("343B48", "222732", "12151C", "D0D8E6", 0.18, 0.95)
        case .champagneGold: return ("403421", "292115", "16110A", "E5C585", 0.18, 0.34)
        case .roseGold:      return ("422B30", "2B1C20", "160E11", "E9B7AE", 0.42, 0.34)
        case .none:          return ("181A20", "14161B", "0E1014", "404552", 0.0, 0.0)
        }
    }

    var previewGradientColors: [Color] {
        let s = lightStops
        return [Color(hex: s.specular), Color(hex: s.base), Color(hex: s.mid), Color(hex: s.shadow)]
    }
}

// MARK: - Home Screen Backdrop Modes & Customizable Frosted Glass (Opacity + Frost)

enum HomeBackdropMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case metallicSilk
    case matrixRain
    case hollowGradient
    case auroraHalo
    case personalPhoto
    case solidHSB

    var id: String { rawValue }

    var title: String {
        switch self {
        case .metallicSilk: return "Ánh Kim"
        case .matrixRain: return "Matrix"
        case .hollowGradient: return "Hollow"
        case .auroraHalo: return "Cực Quang"
        case .personalPhoto: return "Ảnh nền"
        case .solidHSB: return "Màu HSB"
        }
    }

    var symbol: String {
        switch self {
        case .metallicSilk: return "sparkles"
        case .matrixRain: return "chevron.left.forwardslash.chevron.right"
        case .hollowGradient: return "circle.dashed"
        case .auroraHalo: return "moon.stars.fill"
        case .personalPhoto: return "photo.on.rectangle"
        case .solidHSB: return "paintpalette"
        }
    }

    var forcesDarkCanvas: Bool {
        switch self {
        case .matrixRain, .hollowGradient, .auroraHalo, .personalPhoto: return true
        case .metallicSilk, .solidHSB: return false
        }
    }
}

enum GlassFrostLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case clear
    case ultraThin
    case thin
    case regular
    case thick

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clear: return "Trong"
        case .ultraThin: return "Nhẹ"
        case .thin: return "Vừa"
        case .regular: return "Mịn"
        case .thick: return "Dày"
        }
    }

    var material: Material? {
        switch self {
        case .clear: return nil
        case .ultraThin: return .ultraThinMaterial
        case .thin: return .thinMaterial
        case .regular: return .regularMaterial
        case .thick: return .thickMaterial
        }
    }
}

enum GlassTintPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case frostedWhite
    case obsidian
    case iceBlue
    case cyberViolet
    case champagneGold
    case emeraldMist
    case roseQuartz

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Tự động"
        case .frostedWhite: return "Trắng Sương"
        case .obsidian: return "Obsidian"
        case .iceBlue: return "Xanh Băng"
        case .cyberViolet: return "Tím Hollow"
        case .champagneGold: return "Ánh Kim"
        case .emeraldMist: return "Ngọc Lục"
        case .roseQuartz: return "Hồng Khói"
        }
    }

    var hex: String? {
        switch self {
        case .auto: return nil
        case .frostedWhite: return "#FFFFFF"
        case .obsidian: return "#0F131C"
        case .iceBlue: return "#38BDF8"
        case .cyberViolet: return "#8B5CF6"
        case .champagneGold: return "#E5B96B"
        case .emeraldMist: return "#10B981"
        case .roseQuartz: return "#F472B6"
        }
    }

    var swatchHex: String {
        hex ?? "#8ECAE6"
    }
}

enum HomeWallpaperStore {
    private static func folderURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine/CustomHomeArt", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func wallpaperURL() -> URL {
        folderURL().appendingPathComponent("home_wallpaper.jpg")
    }

    static func saveWallpaperData(_ data: Data) {
        try? data.write(to: wallpaperURL(), options: .atomic)
    }

    static func loadWallpaperData() -> Data? {
        try? Data(contentsOf: wallpaperURL())
    }

    static func clearWallpaper() {
        try? FileManager.default.removeItem(at: wallpaperURL())
    }
}

// MARK: - Theme Store

@MainActor
@Observable
final class ThemeStore {
    var background: HSBColor
    var metallicFinish: MetallicFinish
    var homeBackdropMode: HomeBackdropMode
    var homeEffectPalette: AudioEffectPalette
    var homeWallpaperImage: UIImage?
    var glassOpacity: Double
    var glassFrost: GlassFrostLevel
    var glassTintHex: String?
    var fontScale: Double
    var customFontName: String
    var lyricFontName: String

    init(
        background: HSBColor = .snowWhite,
        metallicFinish: MetallicFinish = .pearlOpal,
        homeBackdropMode: HomeBackdropMode = .metallicSilk,
        homeEffectPalette: AudioEffectPalette = .matrixEmerald,
        glassOpacity: Double = 0.58,
        glassFrost: GlassFrostLevel = .ultraThin,
        glassTintHex: String? = nil,
        fontScale: Double = 18,
        customFontName: String = "system-serif",
        lyricFontName: String = "system-sans"
    ) {
        self.background = background
        self.metallicFinish = metallicFinish
        self.homeBackdropMode = homeBackdropMode
        self.homeEffectPalette = homeEffectPalette
        self.glassOpacity = min(max(glassOpacity, 0.0), 1.0)
        self.glassFrost = glassFrost
        self.glassTintHex = glassTintHex
        self.fontScale = fontScale
        self.customFontName = customFontName
        self.lyricFontName = lyricFontName
    }

    var clampedGlassOpacity: Double { min(max(glassOpacity, 0.0), 1.0) }

    func resolvedGlassTintColor(isDark: Bool) -> Color {
        if let hex = glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty {
            return Color(hex: hex)
        }
        return isDark ? Color(hex: "#0D121B") : Color.white
    }

    var ink: ContrastInk {
        if homeBackdropMode.forcesDarkCanvas { return .light }
        return RelativeLuminance.ink(for: background)
    }

    /// Ink polarity strictly computed from the user's HSB `background` color (used by Novel/Manga/SolidHSB readers).
    var hsbInk: ContrastInk {
        RelativeLuminance.ink(for: background)
    }

    var isDarkHSBCanvas: Bool { hsbInk == .light }

    var hsbInkColor: Color {
        hsbInk == .dark
            ? Color(red: 0x1A / 255.0, green: 0x1B / 255.0, blue: 0x22 / 255.0)
            : Color(red: 0xF5 / 255.0, green: 0xF5 / 255.0, blue: 0xF7 / 255.0)
    }

    var hsbSecondaryInkColor: Color {
        hsbInkColor.opacity(0.74)
    }

    var luminance: Double {
        if homeBackdropMode.forcesDarkCanvas { return 0.06 }
        return RelativeLuminance.luminance(for: background)
    }

    var isDarkCanvas: Bool { ink == .light }
    var cornerSmall: CGFloat { 18 }
    var cornerLarge: CGFloat { 28 }
    var corner: CGFloat { 22 }
    var defaultPrimaryHex: String { "8ECAE6" }
    var defaultActiveHex: String { "219EBC" }

    /// Light-canvas high-contrast metallic accent (>= 4.8:1 behind white pill labels).
    var lightFilledAccentHex: String {
        metallicFinish == .none ? "177A94" : metallicFinish.accentHex
    }

    /// Dark-canvas / dark-sheet luminous metallic accent (>= 9:1 WCAG AAA contrast on dark surfaces).
    var darkFilledAccentHex: String {
        if homeBackdropMode == .matrixRain {
            return homeEffectPalette == .albumAuto ? "4ADE80" : homeEffectPalette.tertiaryHex
        }
        if homeBackdropMode == .hollowGradient || homeBackdropMode == .auroraHalo {
            return homeEffectPalette == .albumAuto ? "7DD3FC" : homeEffectPalette.tertiaryHex
        }
        return metallicFinish.darkAccentHex
    }

    /// High-contrast adaptive accent hex matching current canvas polarity.
    var defaultFilledAccentHex: String {
        isDarkCanvas ? darkFilledAccentHex : lightFilledAccentHex
    }

    /// Optimal high-contrast text/icon color rendered ON TOP of `filledAccentColor` backgrounds.
    /// Automatically adapts inside dark sheets presented from AudioPlayerView (even when canvas is light!).
    var filledAccentInkColor: Color {
        let darkCanvas = isDarkCanvas
        return Color(uiColor: UIColor { traits in
            let useDarkSurface = darkCanvas || traits.userInterfaceStyle == .dark
            return useDarkSurface
                ? UIColor(red: 0x0D / 255.0, green: 0x13 / 255.0, blue: 0x1A / 255.0, alpha: 1.0)
                : .white
        })
    }

    var backgroundColor: Color {
        let rgb = background.resolvedRGB()
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    var elevatedSurfaceColor: Color {
        let alpha = clampedGlassOpacity
        if let hex = glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty {
            return Color(hex: hex).opacity(0.06 + alpha * 0.54)
        }
        if isDarkCanvas {
            return Color.white.opacity(0.03 + alpha * 0.24)
        }
        if metallicFinish != .none || homeBackdropMode == .metallicSilk {
            return Color.white.opacity(0.08 + alpha * 0.72)
        }
        let rgb = background.elevatedSurfaceRGB()
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b).opacity(0.10 + alpha * 0.85)
    }

    var inkColor: Color {
        ink == .dark
            ? Color(red: 0x1A / 255.0, green: 0x1B / 255.0, blue: 0x22 / 255.0)
            : Color(red: 0xF5 / 255.0, green: 0xF5 / 255.0, blue: 0xF7 / 255.0)
    }

    /// Secondary ink raised to 0.74 opacity so it remains legible even on rich metallic satin folds.
    var secondaryInkColor: Color {
        inkColor.opacity(0.74)
    }

    /// Refined subtle hairline border — avoids harsh glaring white outlines on dark/translucent glass cards.
    var hairlineBorderColor: Color {
        let alpha = clampedGlassOpacity
        if isDarkCanvas {
            return Color.white.opacity(0.08 + alpha * 0.10)
        }
        return Color.black.opacity(0.05 + alpha * 0.05)
    }

    var primaryColor: Color {
        let rgb = HexColor.parse(metallicFinish == .none ? defaultPrimaryHex : metallicFinish.lightStops.mid)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    var activeColor: Color {
        filledAccentColor
    }

    /// Trait-aware dynamic metallic accent: guarantees >= 4.8:1 on Light sheets/canvases AND >= 9:1 on Dark sheets/player drawers!
    var filledAccentColor: Color {
        let lightRGB = HexColor.parse(lightFilledAccentHex)
        let darkRGB = HexColor.parse(darkFilledAccentHex)
        let darkCanvas = isDarkCanvas
        return Color(uiColor: UIColor { traits in
            let useDark = darkCanvas || traits.userInterfaceStyle == .dark
            let rgb = useDark ? darkRGB : lightRGB
            return UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
        })
    }

    var metallicSheenGradient: LinearGradient {
        let stops = isDarkCanvas ? metallicFinish.darkStops : metallicFinish.lightStops
        return LinearGradient(
            colors: [
                Color(hex: stops.specular).opacity(isDarkCanvas ? 0.34 : 0.72),
                Color(hex: stops.mid).opacity(isDarkCanvas ? 0.16 : 0.32),
                Color(hex: stops.specular).opacity(isDarkCanvas ? 0.24 : 0.56)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func selectPaletteHex(_ hex: String) {
        if let swatch = Palette12.swatch(for: hex) {
            background = HSBColor(
                baseHex: swatch.hex,
                saturation: swatch.defaultSaturation,
                brightness: swatch.defaultBrightness
            )
        } else {
            background.baseHex = hex
        }
    }

    func loadSavedHomeWallpaperAsync() {
        Task.detached(priority: .userInitiated) {
            guard let data = HomeWallpaperStore.loadWallpaperData(),
                  let img = UIImage(data: data) else { return }
            await MainActor.run {
                self.homeWallpaperImage = img
            }
        }
    }
}

// MARK: - Haptics

enum HapticTap {
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: - Native iOS Interactive Pop Gesture Enabler (Restores Left-Edge Swipe Back)

struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PopEnablerController {
        PopEnablerController()
    }
    func updateUIViewController(_ uiViewController: PopEnablerController, context: Context) {}
}

final class PopEnablerController: UIViewController, UIGestureRecognizerDelegate {
    private weak var previousDelegate: UIGestureRecognizerDelegate?
    private weak var attachedNavigationController: UINavigationController?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        enablePop()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        enablePop()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        restorePopDelegate()
    }

    private func enablePop() {
        guard let nav = navigationController, let pop = nav.interactivePopGestureRecognizer else { return }
        if pop.delegate !== self {
            previousDelegate = pop.delegate
            attachedNavigationController = nav
        }
        pop.isEnabled = true
        pop.delegate = self
    }

    private func restorePopDelegate() {
        guard let nav = attachedNavigationController ?? navigationController,
              let pop = nav.interactivePopGestureRecognizer,
              pop.delegate === self else { return }
        pop.delegate = previousDelegate
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        (navigationController?.viewControllers.count ?? 0) > 1
    }
}

extension View {
    /// Preserves iOS's native left-edge Interactive Pop Back gesture even when the system navigation bar is hidden.
    func enableInteractivePopBack() -> some View {
        background(InteractivePopEnabler().frame(width: 0, height: 0))
    }
}

/// Reusable inline feedback strip for standard SwiftUI `.sheet` modals so HUD & persistent error messages
/// are never obscured behind a presented sheet.
struct SheetFeedbackBanner: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let errorText = app.persistentErrorBanner {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(errorText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Button {
                    app.persistentErrorBanner = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đóng thông báo lỗi")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else if let hud = app.hudMessage {
            Text(hud)
                .font(.footnote.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .liquidGlassCapsule()
        }
    }
}

// MARK: - Fluid 120fps ProMotion Choreography & Tactile Interaction System

enum MeineMotion {
    static let revealCurve = Animation.spring(response: 0.48, dampingFraction: 0.84, blendDuration: 0.08)
    static let quickState = Animation.spring(response: 0.30, dampingFraction: 0.84)
    static let drawerSpring = Animation.spring(response: 0.36, dampingFraction: 0.84)
    static let pillSpring = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let cardPress = Animation.spring(response: 0.22, dampingFraction: 0.76)
    static let reducedFade = Animation.easeOut(duration: 0.16)

    static func staggerDelay(for index: Int) -> Double {
        min(Double(max(0, index)) * 0.045, 0.24)
    }
}

/// Tactile iOS card/row press button style with crisp spring scale feedback (feels alive at 120Hz).
struct TactileCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var pressScale: CGFloat = 0.975

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect((configuration.isPressed && !reduceMotion) ? pressScale : 1.0)
            .opacity(configuration.isPressed ? 0.90 : 1.0)
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.cardPress, value: configuration.isPressed)
    }
}

/// Crisp, GPU-friendly progressive entrance choreography (zero expensive offscreen blur passes).
struct ProgressiveRevealModifier: ViewModifier {
    var index: Int
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    func body(content: Content) -> some View {
        let shown = active && revealed
        content
            .opacity(shown ? 1 : 0)
            .offset(y: (shown || reduceMotion) ? 0 : 14)
            .scaleEffect((shown || reduceMotion) ? 1.0 : 0.97, anchor: .top)
            .task(id: active) {
                guard active else {
                    revealed = false
                    return
                }
                guard !revealed else { return }
                let delaySec = reduceMotion ? 0.01 : (0.02 + MeineMotion.staggerDelay(for: index))
                try? await Task.sleep(nanoseconds: UInt64(delaySec * 1_000_000_000))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.revealCurve) {
                    revealed = true
                }
            }
    }
}

/// Silky 120fps GPU-only scroll depth reveal (uses transform + opacity ONLY — zero per-frame Gaussian blur lag!).
struct ScrollRevealModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let reduced = reduceMotion
        content.scrollTransition(
            .interactive(timingCurve: .easeOut).threshold(.visible(0.18)),
            axis: .vertical
        ) { view, phase in
            if reduced || phase.isIdentity {
                return view
                    .opacity(1.0)
                    .scaleEffect(1.0, anchor: .center)
                    .offset(y: 0.0)
            } else if phase == .bottomTrailing {
                let p = min(max(phase.value, 0.0), 1.0)
                return view
                    .opacity(1.0 - p * 0.65)
                    .scaleEffect(CGFloat(1.0 - p * 0.045), anchor: .center)
                    .offset(y: CGFloat(p * 20.0))
            } else {
                let p = min(max(-phase.value, 0.0), 1.0)
                return view
                    .opacity(1.0 - p * 0.25)
                    .scaleEffect(CGFloat(1.0 - p * 0.02), anchor: .center)
                    .offset(y: CGFloat(-p * 6.0))
            }
        }
    }
}

// MARK: - GPU Home Canvas Backdrops (Ánh Kim, Matrix Rain, Hollow Gradient, Aurora, Personal Photo, HSB)

struct MetallicSilkBackdropView: View {
    var finish: MetallicFinish
    var dark: Bool = false
    var animated: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate = Date()

    var body: some View {
        let stops = dark ? finish.darkStops : finish.lightStops
        let baseCol = Color(hex: stops.base)
        let midCol = Color(hex: stops.mid)
        let shadowCol = Color(hex: stops.shadow)
        let specCol = Color(hex: stops.specular)

        if reduceMotion || !animated {
            LinearGradient(
                colors: [specCol.opacity(0.96), baseCol, midCol, shadowCol],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                GeometryReader { geo in
                    Rectangle()
                        .fill(baseCol)
                        .colorEffect(
                            ShaderLibrary.meineMetallicSilk(
                                .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                .float(elapsed),
                                .color(baseCol),
                                .color(midCol),
                                .color(shadowCol),
                                .color(specCol),
                                .float(stops.iridescence),
                                .float(stops.shimmer)
                            )
                        )
                }
            }
            .ignoresSafeArea()
        }
    }
}

/// Full-bleed adaptive Home & App Canvas: supports Liquid Metallic Silk, Matrix Rain, Hollow Gradient, Aurora, Personal Wallpaper & HSB!
struct MetallicCanvasBackground: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var animated: Bool = true
    @State private var startDate = Date()

    private var paletteTri: (Color, Color, Color) {
        let p = app.theme.homeEffectPalette
        return (Color(hex: p.primaryHex), Color(hex: p.secondaryHex), Color(hex: p.tertiaryHex))
    }

    var body: some View {
        Group {
            switch app.theme.homeBackdropMode {
            case .solidHSB:
                app.theme.backgroundColor.ignoresSafeArea()

            case .metallicSilk:
                if app.theme.metallicFinish == .none {
                    app.theme.backgroundColor.ignoresSafeArea()
                } else {
                    ZStack {
                        MetallicSilkBackdropView(
                            finish: app.theme.metallicFinish,
                            dark: app.theme.isDarkCanvas,
                            animated: animated
                        )
                        LinearGradient(
                            colors: app.theme.isDarkCanvas
                                ? [Color.black.opacity(0.14), Color.clear, Color.black.opacity(0.18)]
                                : [Color.white.opacity(0.10), Color.clear, Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()
                    }
                }

            case .matrixRain:
                let pal = app.theme.homeEffectPalette
                let headCol = pal == .albumAuto ? Color(hex: "#B7FFCF") : Color(hex: pal.tertiaryHex)
                let trailCol = pal == .albumAuto ? Color(hex: "#00E65A") : Color(hex: pal.primaryHex)
                if reduceMotion || !animated {
                    LinearGradient(
                        colors: [Color(hex: "#030B06"), trailCol.opacity(0.24), Color(hex: "#020604")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                } else {
                    GeometryReader { geo in
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                            let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                            Rectangle()
                                .fill(.black)
                                .colorEffect(
                                    ShaderLibrary.meineMatrixRain(
                                        .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                        .float(elapsed),
                                        .color(headCol),
                                        .color(trailCol)
                                    )
                                )
                        }
                    }
                    .ignoresSafeArea()
                }

            case .hollowGradient:
                let (c0, c1, c2) = paletteTri
                if reduceMotion || !animated {
                    ZStack {
                        Color(hex: "#05070E")
                        RadialGradient(
                            colors: [Color.clear, c0.opacity(0.35), c1.opacity(0.45)],
                            center: .center,
                            startRadius: 80,
                            endRadius: 340
                        )
                    }
                    .ignoresSafeArea()
                } else {
                    GeometryReader { geo in
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                            let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                            Rectangle()
                                .fill(.black)
                                .colorEffect(
                                    ShaderLibrary.meineHollowGradient(
                                        .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                        .float(elapsed),
                                        .color(c0),
                                        .color(c1),
                                        .color(c2)
                                    )
                                )
                        }
                    }
                    .ignoresSafeArea()
                }

            case .auroraHalo:
                let (c0, c1, c2) = paletteTri
                if reduceMotion || !animated {
                    LinearGradient(
                        colors: [Color(hex: "#060914"), c0.opacity(0.35), Color(hex: "#05070E")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                } else {
                    GeometryReader { geo in
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                            let elapsed = Float(ctx.date.timeIntervalSince(startDate))
                            Rectangle()
                                .fill(.black)
                                .colorEffect(
                                    ShaderLibrary.meineAuroraHalo(
                                        .float2(Float(max(geo.size.width, 1)), Float(max(geo.size.height, 1))),
                                        .float(elapsed),
                                        .color(c0),
                                        .color(c1),
                                        .color(c2)
                                    )
                                )
                        }
                    }
                    .ignoresSafeArea()
                }

            case .personalPhoto:
                ZStack {
                    if let wallpaper = app.theme.homeWallpaperImage {
                        Color.clear
                            .overlay {
                                Image(uiImage: wallpaper)
                                    .resizable()
                                    .scaledToFill()
                            }
                            .clipped()
                        LinearGradient(
                            colors: [Color.black.opacity(0.32), Color.black.opacity(0.24), Color.black.opacity(0.46)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } else {
                        LinearGradient(
                            colors: [Color(hex: "#162030"), Color(hex: "#0A0F18")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(false)
    }
}

struct MetallicFinishPickerView: View {
    @Binding var selection: MetallicFinish
    var onChange: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chất liệu Ánh Kim")
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(MetallicFinish.allCases) { finish in
                        let picked = selection == finish
                        Button {
                            HapticTap.selection()
                            selection = finish
                            onChange?()
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: finish.previewGradientColors,
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 62, height: 48)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(
                                                    picked ? Color(hex: finish.accentHex) : Color.primary.opacity(0.14),
                                                    lineWidth: picked ? 2.5 : 0.75
                                                )
                                        )
                                        .shadow(color: Color(hex: finish.accentHex).opacity(picked ? 0.28 : 0.08), radius: 8, y: 3)
                                    if finish == .pearlOpal {
                                        LinearGradient(
                                            colors: [Color(hex: "#E6C7FF").opacity(0.35), .clear, Color(hex: "#B5EEFF").opacity(0.35)],
                                            startPoint: .bottomLeading,
                                            endPoint: .topTrailing
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                        .frame(width: 62, height: 48)
                                    }
                                    if picked {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(Color(hex: finish.accentHex))
                                            .background(Circle().fill(.white).padding(2))
                                    }
                                }
                                Text(finish.title)
                                    .font(.caption2.weight(picked ? .bold : .medium))
                                    .foregroundStyle(picked ? Color(hex: finish.accentHex) : .primary)
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 68, minHeight: 68)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(finish.title) — \(finish.subtitle)")
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

/// Subtle pill label (reserved for compact live indicators).
struct XyrisEyebrowPill: View {
    var text: String
    var isLive: Bool = true
    var accent: Color = Color(hex: "#219EBC")

    var body: some View {
        HStack(spacing: 6) {
            if isLive {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(accent.opacity(0.20), lineWidth: 0.6))
    }
}

/// Clean minimalist section header (refined hierarchy, zero decorative index clutter).
struct XyrisSectionHeader: View {
    var indexLabel: String? = nil
    var title: String
    var subtitle: String? = nil
    var accent: Color = Color(hex: "#177A94")
    var ink: Color = .primary
    var secondaryInk: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(ink)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
            }
        }
    }
}

/// Dynamic Liquid Glass card & capsule modifier honoring user-tuned Glass Opacity (0..100%), Frost Level, and Custom Glass Tint Color!
private struct LiquidGlassCardModifier: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat
    var border: Color

    func body(content: Content) -> some View {
        let opacity = app?.theme.clampedGlassOpacity ?? 0.58
        let frost = app?.theme.glassFrost ?? .ultraThin
        let dark = colorScheme == .dark
        let customHex = app?.theme.glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomTint = customHex?.isEmpty == false
        let baseTint: Color = app?.theme.resolvedGlassTintColor(isDark: dark)
            ?? (dark ? Color(hex: "#0D121B") : Color.white)

        // Wide, unmistakable 0.0 -> 0.88 visual sweep so dragging Opacity from 0% to 100% changes cards dramatically
        let fillAlpha: Double = {
            if opacity <= 0.01 { return 0.0 }
            if hasCustomTint {
                return opacity * (dark ? 0.68 : 0.62)
            }
            return dark ? (opacity * 0.78) : (opacity * 0.86)
        }()
        let materialAlpha: Double = (frost.material != nil && opacity >= 0.08) ? min(1.0, opacity) : 0.0
        let edgeHighlight: Color = hasCustomTint
            ? baseTint.opacity(0.22 + opacity * 0.42)
            : (dark ? Color.white.opacity(0.10 + opacity * 0.18) : Color.white.opacity(0.28 + opacity * 0.45))
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background {
                ZStack {
                    if let mat = frost.material, materialAlpha > 0.01 {
                        shape
                            .fill(mat)
                            .opacity(materialAlpha)
                    }
                    if fillAlpha > 0.005 {
                        shape.fill(baseTint.opacity(fillAlpha))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [edgeHighlight, border.opacity(0.45 + opacity * 0.35), edgeHighlight.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: hasCustomTint ? 0.9 : 0.7
                )
            )
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.colorScheme) private var colorScheme
    var border: Color

    func body(content: Content) -> some View {
        let opacity = app?.theme.clampedGlassOpacity ?? 0.58
        let frost = app?.theme.glassFrost ?? .ultraThin
        let dark = colorScheme == .dark
        let customHex = app?.theme.glassTintHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomTint = customHex?.isEmpty == false
        let baseTint: Color = app?.theme.resolvedGlassTintColor(isDark: dark)
            ?? (dark ? Color(hex: "#0D121B") : Color.white)

        let fillAlpha: Double = {
            if opacity <= 0.01 { return 0.0 }
            if hasCustomTint {
                return opacity * (dark ? 0.70 : 0.64)
            }
            return dark ? (opacity * 0.80) : (opacity * 0.88)
        }()
        let materialAlpha: Double = (frost.material != nil && opacity >= 0.08) ? min(1.0, opacity) : 0.0
        let edgeHighlight: Color = hasCustomTint
            ? baseTint.opacity(0.24 + opacity * 0.42)
            : (dark ? Color.white.opacity(0.12 + opacity * 0.18) : Color.white.opacity(0.30 + opacity * 0.45))

        content
            .background {
                ZStack {
                    if let mat = frost.material, materialAlpha > 0.01 {
                        Capsule()
                            .fill(mat)
                            .opacity(materialAlpha)
                    }
                    if fillAlpha > 0.005 {
                        Capsule().fill(baseTint.opacity(fillAlpha))
                    }
                }
            }
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [edgeHighlight, border.opacity(0.45 + opacity * 0.35), edgeHighlight.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: hasCustomTint ? 0.9 : 0.7
                )
            )
    }
}

extension View {
    func progressiveReveal(index: Int = 0, active: Bool = true) -> some View {
        modifier(ProgressiveRevealModifier(index: index, active: active))
    }

    func scrollReveal() -> some View {
        modifier(ScrollRevealModifier())
    }

    /// Combines crisp entrance reveal with lightweight GPU scroll depth transition.
    @ViewBuilder
    func catalogReveal(index: Int, aboveFold: Int = 6) -> some View {
        if index < aboveFold {
            modifier(ProgressiveRevealModifier(index: index, active: true))
                .modifier(ScrollRevealModifier())
        } else {
            modifier(ScrollRevealModifier())
        }
    }

    func liquidGlassCard(cornerRadius: CGFloat = 22, border: Color = .primary.opacity(0.08)) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, border: border))
    }

    func liquidGlassCapsule(border: Color = .primary.opacity(0.08)) -> some View {
        modifier(LiquidGlassCapsuleModifier(border: border))
    }
}

// MARK: - Icon-First Button with Liquid Glass Tooltip (HIG 44x44pt, No Tap-After-LongPress Leak)

struct IconButton: View {
    var systemName: String
    var tooltip: String
    var isActive: Bool = false
    var hierarchical: Bool = true
    var activeColor: Color? = nil
    var action: () -> Void

    @State private var showTip = false
    @State private var suppressNextTap = false
    @State private var tipDismissTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            if suppressNextTap {
                suppressNextTap = false
                return
            }
            HapticTap.light()
            action()
        } label: {
            Image(systemName: systemName)
                .symbolRenderingMode(isActive ? .palette : (hierarchical ? .hierarchical : .monochrome))
                .foregroundStyle(isActive ? AnyShapeStyle(activeColor ?? Color(hex: "#219EBC")) : AnyShapeStyle(.primary))
                .font(.title3.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileIconButtonStyle())
        .accessibilityLabel(tooltip)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                suppressNextTap = true
                HapticTap.selection()
                presentTooltip()
            }
        )
        .popover(isPresented: $showTip, arrowEdge: .bottom) {
            Text(tooltip)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(.ultraThinMaterial)
        }
    }

    private func presentTooltip() {
        tipDismissTask?.cancel()
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
            showTip = true
        }
        tipDismissTask = Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(MeineMotion.quickState) { showTip = false }
            }
        }
    }
}

private struct TactileIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.90 : 1.0)
            .opacity(configuration.isPressed ? 0.72 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// MARK: - Contextual Liquid Glass Drawer (Mirrors HUD & Persistent Error Banners Inside Sheet)

struct GlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.background(.ultraThinMaterial)
    }
}

extension View {
    func contextualDrawer<C: View>(
        isPresented: Binding<Bool>,
        detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder content: @escaping () -> C
    ) -> some View {
        sheet(isPresented: isPresented) {
            DrawerChrome(content: content)
                .presentationDetents(detents)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(.ultraThinMaterial)
        }
    }
}

struct DrawerChrome<C: View>: View {
    @Environment(AppModel.self) private var app
    @ViewBuilder var content: () -> C

    var body: some View {
        VStack(spacing: 0) {
            if let errorText = app.persistentErrorBanner {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(errorText)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Button {
                        app.persistentErrorBanner = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đóng thông báo lỗi")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 14)
            } else if let hud = app.hudMessage {
                Text(hud)
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                    .padding(.top, 12)
            }

            ScrollView {
                content()
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Cached Cover Artwork Loader (Backed by LRUDiskCache)

struct CachedCoverImage: View {
    var urlString: String?
    var fallbackSymbol: String = "photo"
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .transition(.opacity)
            } else if !fallbackSymbol.isEmpty {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.white.opacity(0.90))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
        .animation(.easeOut(duration: 0.28), value: image != nil)
        .task(id: urlString) {
            await load()
        }
    }

    private func load() async {
        guard let urlString, let url = MediaLocator.url(for: urlString) else {
            image = nil
            return
        }
        if url.isFileURL {
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { return nil }
                return UIImage(data: data)
            }.value
            if !Task.isCancelled, let loaded {
                image = loaded
            }
            return
        }
        let key = "cover:\(url.absoluteString.hashValue)"
        if let cached = await LRUDiskCache.shared.get(key: key), let img = UIImage(data: cached) {
            image = img
            return
        }
        if let (data, resp) = try? await URLSession.shared.data(from: url),
           (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
           let img = UIImage(data: data) {
            try? await LRUDiskCache.shared.put(key: key, data: data)
            image = img
        }
    }
}

// MARK: - In-Context 12-Color HSB Matrix Picker

struct HSBColorMatrixView: View {
    @Binding var color: HSBColor
    var onChange: (() -> Void)? = nil

    var body: some View {
        let currentInk = RelativeLuminance.ink(for: color)
        let lum = RelativeLuminance.luminance(for: color)
        let achromatic = Palette12.isAchromatic(color.baseHex)

        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(Palette12.swatches) { swatch in
                    let selected = color.baseHex.uppercased() == swatch.hex.uppercased()
                    let swatchLum = RelativeLuminance.value(
                        r: HexColor.parse(swatch.hex).r,
                        g: HexColor.parse(swatch.hex).g,
                        b: HexColor.parse(swatch.hex).b
                    )
                    Button {
                        HapticTap.selection()
                        color = HSBColor(
                            baseHex: swatch.hex,
                            saturation: swatch.defaultSaturation,
                            brightness: swatch.defaultBrightness
                        )
                        onChange?()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(hex: swatch.hex))
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            selected ? Color(hex: "#177A94") : Color.primary.opacity(0.20),
                                            lineWidth: selected ? 2.5 : 0.8
                                        )
                                )
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(swatchLum > 0.5 ? Color(hex: "#1E1E1E") : Color(hex: "#F5F5F7"))
                            }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(swatch.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "drop.halffull").font(.caption.weight(.semibold))
                    Text("Bão hòa").font(.caption.weight(.medium))
                    Spacer()
                    Text("\(Int((achromatic ? 0 : color.saturation) * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { achromatic ? 0 : color.saturation },
                        set: { color.saturation = $0; onChange?() }
                    ),
                    in: 0...1
                )
                .disabled(achromatic)
                .tint(Color(hex: "#177A94"))
                .accessibilityLabel("Độ bão hòa")

                HStack {
                    Image(systemName: "sun.max").font(.caption.weight(.semibold))
                    Text("Độ sáng").font(.caption.weight(.medium))
                    Spacer()
                    Text("\(Int(color.brightness * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { color.brightness },
                        set: { color.brightness = $0; onChange?() }
                    ),
                    in: 0...1
                )
                .tint(Color(hex: "#177A94"))
                .accessibilityLabel("Độ sáng")
            }

            HStack(spacing: 8) {
                Circle()
                    .fill(Color(red: color.resolvedRGB().r, green: color.resolvedRGB().g, blue: color.resolvedRGB().b))
                    .frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.20), lineWidth: 0.8))
                Text(currentInk == .dark ? "Tương phản sáng · Chữ #1E1E1E" : "Tương phản tối · Chữ #F5F5F7")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "L=%.2f", lum))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Biometric Authentication (Face ID / Touch ID)

enum BiometricAuth {
    static var symbolName: String {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return "lock.shield"
        }
        return ctx.biometryType == .faceID ? "faceid" : "touchid"
    }

    static var isAvailable: Bool {
        let ctx = LAContext()
        var error: NSError?
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    static func authenticate(reason: String) async -> Bool {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        return await withCheckedContinuation { continuation in
            ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

// MARK: - QR Code Generator & Real AVCaptureSession Scanner

enum QRCodeRenderer {
    static func image(from string: String, scale: CGFloat = 8) -> UIImage? {
        guard let data = string.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    static func detectQRCode(in image: UIImage) -> String? {
        guard let ciImage = CIImage(image: image) else { return nil }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: ciImage) as? [CIQRCodeFeature]
        return features?.first?.messageString
    }
}

struct QRScannerSheet: View {
    var onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var manualText = ""
    @State private var cameraAvailable = AVCaptureDevice.default(for: .video) != nil

    var body: some View {
        NavigationStack {
            ZStack {
                if cameraAvailable {
                    LiveQRCameraView { code in
                        HapticTap.success()
                        onCode(code)
                        dismiss()
                    }
                    .ignoresSafeArea()

                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color(hex: "#8ECAE6"), lineWidth: 2.5)
                            .frame(width: 240, height: 240)
                            .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        Spacer()
                        Text("Đưa mã QR nguồn hoặc playlist vào khung")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 32)
                    }
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 52, weight: .light))
                            .foregroundStyle(Color(hex: "#177A94"))
                        Text("Camera không khả dụng")
                            .font(.headline)
                        TextField("Dán chuỗi QR / Base64 / URL", text: $manualText)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Áp dụng") {
                            guard !manualText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                            onCode(manualText)
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: "#177A94"))
                    }
                    .padding(24)
                }
            }
            .navigationTitle("Quét mã QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

private struct LiveQRCameraView: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    func makeUIViewController(context: Context) -> QRCameraController {
        let controller = QRCameraController()
        controller.onCode = onCode
        return controller
    }
    func updateUIViewController(_ uiViewController: QRCameraController, context: Context) {}
}

final class QRCameraController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmit = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        didEmit = false
        let captureSession = session
        DispatchQueue.global(qos: .userInitiated).async {
            if !captureSession.isRunning { captureSession.startRunning() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let captureSession = session
        DispatchQueue.global(qos: .userInitiated).async {
            if captureSession.isRunning { captureSession.stopRunning() }
        }
    }

    private func configureSession() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) {
            output.metadataObjectTypes = [.qr]
        }

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue, !value.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self, !self.didEmit else { return }
            self.didEmit = true
            let captureSession = self.session
            DispatchQueue.global(qos: .userInitiated).async {
                captureSession.stopRunning()
            }
            self.onCode?(value)
        }
    }
}

// MARK: - Artwork Color Extractor (for Fluid Mesh Shader)

enum ArtworkColorExtractor {
    static func palette(from image: UIImage?, fallbackSeed: String) -> [Color] {
        if let cgImage = image?.cgImage, let colors = sample4Colors(cgImage: cgImage) {
            return colors
        }
        return deterministicPalette(for: fallbackSeed)
    }

    private static func sample4Colors(cgImage: CGImage) -> [Color]? {
        let width = 16
        let height = 16
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let quadrants: [(Int, Int)] = [(3, 3), (12, 3), (3, 12), (12, 12)]
        return quadrants.map { x, y in
            let offset = (y * width + x) * 4
            let r = Double(pixels[offset]) / 255.0
            let g = Double(pixels[offset + 1]) / 255.0
            let b = Double(pixels[offset + 2]) / 255.0
            return Color(red: max(0.06, r * 0.72), green: max(0.08, g * 0.72), blue: max(0.12, b * 0.78))
        }
    }

    static func deterministicPalette(for seed: String) -> [Color] {
        var h: UInt64 = 5381
        for byte in seed.utf8 { h = ((h << 5) &+ h) &+ UInt64(byte) }
        let baseHue = Double(h % 360) / 360.0
        let hues = [
            baseHue,
            (baseHue + 0.08).truncatingRemainder(dividingBy: 1.0),
            (baseHue + 0.52).truncatingRemainder(dividingBy: 1.0),
            (baseHue + 0.16).truncatingRemainder(dividingBy: 1.0)
        ]
        let sats = [0.62, 0.54, 0.48, 0.70]
        let bris = [0.28, 0.42, 0.22, 0.34]
        return (0..<4).map { idx in
            let rgb = RGBHSB.hsvToRGB(h: hues[idx], s: sats[idx], v: bris[idx])
            return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
        }
    }
}

// MARK: - System Pickers & Share Sheet

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct DocumentPicker: UIViewControllerRepresentable {
    var contentTypes: [UTType] = [.json, .data, .item]
    var asCopy: Bool = true
    var onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}

struct MultiDocumentPicker: UIViewControllerRepresentable {
    var contentTypes: [UTType] = [.plainText, .data, .item]
    var asCopy: Bool = true
    var onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if !urls.isEmpty { onPick(urls) }
        }
    }
}

struct FolderPicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}

// MARK: - Media Locator & Color Hex Extension

enum MediaLocator {
    static func url(for string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if trimmed.hasPrefix("meine-studio://") {
            let filename = String(trimmed.dropFirst("meine-studio://".count))
            guard !filename.isEmpty else { return nil }
            return AudioStudioEngine.studioExportsDirectory().appendingPathComponent(filename)
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("file://") {
            return URL(string: trimmed)
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed)
        }
        if let bundled = Bundle.main.url(forResource: trimmed, withExtension: nil) {
            return bundled
        }
        return URL(string: trimmed)
    }
}

extension Color {
    init(hex: String) {
        let rgb = HexColor.parse(hex)
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    static func contrastingInk(forHex hex: String?) -> Color {
        guard let hex, !hex.isEmpty else { return .white }
        let rgb = HexColor.parse(hex)
        let lum = RelativeLuminance.value(r: rgb.r, g: rgb.g, b: rgb.b)
        return RelativeLuminance.ink(luminance: lum) == .dark
            ? Color(red: 0x1E / 255.0, green: 0x1E / 255.0, blue: 0x1E / 255.0)
            : .white
    }

    func toHexString() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return String(
                format: "#%02X%02X%02X",
                Int((min(max(r, 0), 1) * 255).rounded()),
                Int((min(max(g, 0), 1) * 255).rounded()),
                Int((min(max(b, 0), 1) * 255).rounded())
            )
        }
        return "#8ECAE6"
    }
}

// MARK: - Ambient Offline Preview Audio Synth

enum ToneSynth {
    static func writePreviewWAV(to url: URL) throws {
        let sampleRate = 22_050
        let seconds = 12
        let count = sampleRate * seconds
        var samples = [Int16](repeating: 0, count: count)
        for index in 0..<count {
            let t = Double(index) / Double(sampleRate)
            let envelope = min(1, t * 4) * (t > 11.0 ? max(0, (12.0 - t) / 1.0) : 1)
            let chordShift = t > 6.0 ? 1.12246 : 1.0
            let f1 = 220.0 * chordShift
            let f2 = 277.18 * chordShift
            let f3 = 329.63 * chordShift
            let pulse = 0.85 + 0.15 * sin(2 * .pi * 0.5 * t)
            let tone = (sin(2 * .pi * f1 * t) * 0.28 + sin(2 * .pi * f2 * t) * 0.16 + sin(2 * .pi * f3 * t) * 0.12) * pulse
            samples[index] = Int16(max(-1, min(1, tone * envelope)) * 28000)
        }
        let data = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        try writeWAV(samples: data, sampleRate: sampleRate, to: url)
    }

    private static func writeWAV(samples: Data, sampleRate: Int, to url: URL) throws {
        let byteRate = sampleRate * 2
        var header = Data()
        func ascii(_ value: String) { header.append(contentsOf: value.utf8) }
        func le32(_ value: UInt32) { var v = value.littleEndian; header.append(Data(bytes: &v, count: 4)) }
        func le16(_ value: UInt16) { var v = value.littleEndian; header.append(Data(bytes: &v, count: 2)) }
        ascii("RIFF")
        le32(UInt32(36 + samples.count))
        ascii("WAVE")
        ascii("fmt ")
        le32(16)
        le16(1)
        le16(1)
        le32(UInt32(sampleRate))
        le32(UInt32(byteRate))
        le16(2)
        le16(16)
        ascii("data")
        le32(UInt32(samples.count))
        header.append(samples)
        try header.write(to: url, options: .atomic)
    }
}
