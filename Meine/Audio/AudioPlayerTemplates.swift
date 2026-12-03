import SwiftUI
import UIKit
import AVKit

// MARK: - Native AirPlay / Audio Route Picker Button

struct AirPlayRoutePickerButton: UIViewRepresentable {
    var tintColor: UIColor = .white
    var activeTintColor: UIColor = .systemBlue

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.backgroundColor = .clear
        picker.prioritizesVideoDevices = false
        picker.tintColor = tintColor
        picker.activeTintColor = activeTintColor
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = activeTintColor
    }
}

// MARK: - Smooth 120Hz Continuous Turntable Rotation Clock (Never Jumps or Resets on Pause!)

@MainActor
final class VinylRotationClock {
    private var accumulatedDegrees: Double = 0
    private var lastFrameDate: Date?

    func degrees(at date: Date, isPlaying: Bool, speedRate: Float) -> Double {
        guard isPlaying else {
            lastFrameDate = nil
            return accumulatedDegrees
        }
        if let last = lastFrameDate {
            let dt = min(max(date.timeIntervalSince(last), 0), 0.1)
            // Classic 33.3 RPM feel scaled gently by varispeed rate (~28 deg/s for visual elegance)
            accumulatedDegrees += dt * 28.0 * Double(max(0.5, speedRate))
            if accumulatedDegrees >= 360_000 {
                accumulatedDegrees.formTruncatingRemainder(dividingBy: 360)
            }
        }
        lastFrameDate = date
        return accumulatedDegrees
    }

    func pause() {
        lastFrameDate = nil
    }
}

// MARK: - Reusable Album Cover Art View (Real Artwork or Official MeineLogo Fallback)

struct PlayerCoverArtView: View {
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var size: CGFloat
    var cornerRadius: CGFloat

    var body: some View {
        let c0 = palette.indices.contains(0) ? palette[0] : Color(hex: "#219EBC")
        let c1 = palette.indices.contains(1) ? palette[1] : Color(hex: "#6D78F9")

        Group {
            if let artwork {
                Color.clear
                    .overlay {
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [c0.opacity(0.92), c1.opacity(0.88), Color(hex: "#101824")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image("MeineLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: size * 0.56, height: size * 0.56)
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.12, style: .continuous))
                        .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
        )
    }
}

// MARK: - Template 1: Apple Music Stage (Physical Breathing Artwork + Crisp Controls)

struct AppleMusicStageView: View {
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var isPlaying: Bool
    var isBookmarked: Bool
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var reduceMotion: Bool
    var availableWidth: CGFloat
    var availableHeight: CGFloat = 520
    var onTapArtwork: () -> Void
    var onToggleBookmark: () -> Void
    var onOpenAudioMode: () -> Void

    var body: some View {
        let artSize = min(max(min(availableWidth - 8, availableHeight - 104), 192), 352)

        VStack(spacing: 22) {
            Spacer(minLength: 4)

            PlayerCoverArtView(
                artwork: artwork,
                fallbackSymbol: fallbackSymbol,
                palette: palette,
                size: artSize,
                cornerRadius: 18
            )
            .scaleEffect(isPlaying ? 1.0 : 0.87)
            .shadow(
                color: Color.black.opacity(isPlaying ? 0.48 : 0.24),
                radius: isPlaying ? 38 : 18,
                y: isPlaying ? 20 : 10
            )
            .animation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.48, dampingFraction: 0.74), value: isPlaying)
            .onTapGesture {
                HapticTap.selection()
                onTapArtwork()
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Mở lời bài hát")

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(stageInk)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if statusText != nil {
                            ProgressView().controlSize(.mini).tint(stageInk)
                        }
                        Text(statusText ?? subtitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    HapticTap.light()
                    onToggleBookmark()
                } label: {
                    Image(systemName: isBookmarked ? "star.fill" : "star")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isBookmarked ? accent : stageInk)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(stageInk.opacity(0.14), lineWidth: 0.65))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lưu vào thư viện riêng")

                Button {
                    HapticTap.light()
                    onOpenAudioMode()
                } label: {
                    Image(systemName: "waveform")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(stageInk)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(stageInk.opacity(0.14), lineWidth: 0.65))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chế độ âm thanh & FX")
            }

            Spacer(minLength: 4)
        }
    }
}

// MARK: - Template 2: Spotify Stage (Bold Cover + Inline Live Synced Lyrics Card)

struct SpotifyStageView: View {
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var isBookmarked: Bool
    var currentLyric: String?
    var nextLyric: String?
    var activeLineID: Int = -1
    var isSynced: Bool = true
    var unsyncedPreview: String? = nil
    var lyricBadge: String?
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var reduceMotion: Bool = false
    var availableWidth: CGFloat
    var availableHeight: CGFloat = 520
    var onToggleBookmark: () -> Void
    var onOpenFullLyrics: () -> Void

    var body: some View {
        let hasLyrics = isSynced
            ? ((currentLyric?.isEmpty == false) || (nextLyric?.isEmpty == false) || lyricBadge != nil)
            : (unsyncedPreview?.isEmpty == false)
        let maxHeightBudget = hasLyrics ? (availableHeight - 238) : (availableHeight - 124)
        let artSize = min(max(min(availableWidth - 20, maxHeightBudget), 144), 268)
        let cardTint = palette.indices.contains(0) ? palette[0] : Color(hex: "#1E3A5F")

        VStack(spacing: 14) {
            Spacer(minLength: 2)

            PlayerCoverArtView(
                artwork: artwork,
                fallbackSymbol: fallbackSymbol,
                palette: palette,
                size: artSize,
                cornerRadius: 14
            )
            .shadow(color: .black.opacity(0.40), radius: 26, y: 14)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(stageInk)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if statusText != nil {
                            ProgressView().controlSize(.mini).tint(stageInk)
                        }
                        Text(statusText ?? subtitle)
                            .font(.subheadline)
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    HapticTap.medium()
                    onToggleBookmark()
                } label: {
                    Image(systemName: isBookmarked ? "heart.fill" : "heart")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isBookmarked ? accent : stageInk.opacity(0.85))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isBookmarked ? "Bỏ yêu thích" : "Yêu thích")
            }

            // Spotify-inspired live expandable Lyrics Preview Card (locked strictly to synced audio time; never fake-steps unsynced TEXT!)
            if hasLyrics {
                Button {
                    HapticTap.light()
                    onOpenFullLyrics()
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(isSynced ? "Lời bài hát" : "Lời tĩnh")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white.opacity(0.88))
                            if let lyricBadge {
                                Text(lyricBadge)
                                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.white.opacity(0.20), in: Capsule())
                            }
                            Spacer()
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(.black.opacity(0.24), in: Circle())
                        }

                        if isSynced {
                            ZStack(alignment: .leading) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text((currentLyric?.isEmpty == false) ? (currentLyric ?? "") : "♪ …")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let nextLyric, !nextLyric.isEmpty {
                                        Text(nextLyric)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.white.opacity(0.68))
                                            .lineLimit(1)
                                    }
                                }
                                .id(activeLineID)
                                .transition(reduceMotion ? .opacity : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: 6)),
                                    removal: .opacity.combined(with: .offset(y: -6))
                                ))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .animation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.30, dampingFraction: 0.86), value: activeLineID)
                        } else if let unsyncedPreview {
                            Text(unsyncedPreview)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("Chạm để đọc toàn bộ lời")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.66))
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        LinearGradient(
                            colors: [cardTint.opacity(0.88), cardTint.opacity(0.62)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
                    )
                }
                .buttonStyle(TactileCardButtonStyle())
            }

            Spacer(minLength: 2)
        }
    }
}

// MARK: - Template 3: Silky 120Hz ProMotion Vinyl Turntable + Animated Tonearm

struct VinylTurntableStageView: View {
    @Environment(\.scenePhase) private var scenePhase
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var palette: [Color]
    var discSize: CGFloat
    var isPlaying: Bool
    var speedRate: Float
    var rotationClock: VinylRotationClock
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var reduceMotion: Bool
    var onTapDisc: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            ZStack(alignment: .topTrailing) {
                TimelineView(.animation(paused: !isPlaying || reduceMotion || scenePhase != .active)) { ctx in
                    let angle = reduceMotion ? 0 : rotationClock.degrees(at: ctx.date, isPlaying: isPlaying, speedRate: speedRate)
                    vinylPlatter
                        .drawingGroup()
                        .rotationEffect(.degrees(angle))
                }
                .shadow(color: Color.black.opacity(0.42), radius: 26, y: 14)
                .onTapGesture {
                    HapticTap.selection()
                    onTapDisc()
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Hiện hoặc ẩn lời bài hát")

                // Sleek animated metallic tonearm pivoting onto the record
                tonearmView
                    .offset(x: discSize * 0.08, y: -discSize * 0.04)
                    .allowsHitTesting(false)
            }
            .frame(width: discSize + 18, height: discSize + 6)

            VStack(spacing: 4) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(stageInk)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if statusText != nil {
                        ProgressView().controlSize(.mini).tint(stageInk)
                    }
                    Text(statusText ?? subtitle)
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
            }
        }
    }

    private var vinylPlatter: some View {
        let labelSize = discSize * 0.56
        return ZStack {
            // Outer obsidian vinyl record with concentric grooves
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: "#20242C"), Color(hex: "#0C0E12"), Color(hex: "#171A21"), Color(hex: "#080A0D")],
                        center: .center,
                        startRadius: labelSize * 0.45,
                        endRadius: discSize * 0.52
                    )
                )
                .frame(width: discSize, height: discSize)

            // Specular vinyl gloss sheen
            Circle()
                .fill(
                    AngularGradient(
                        colors: [.white.opacity(0.0), .white.opacity(0.14), .white.opacity(0.0), .white.opacity(0.10), .white.opacity(0.0)],
                        center: .center
                    )
                )
                .frame(width: discSize, height: discSize)

            // Micro-grooves
            ForEach([0.92, 0.84, 0.76, 0.68], id: \.self) { ratio in
                Circle()
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
                    .frame(width: discSize * ratio, height: discSize * ratio)
            }

            // Center album artwork label
            Color.clear
                .overlay {
                    if let artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image("MeineLogo")
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipped()
                .frame(width: labelSize, height: labelSize)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 2))

            // Metallic center spindle
            Circle()
                .fill(Color(hex: "#10141B"))
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 2))
            Circle()
                .fill(accent)
                .frame(width: 7, height: 7)
        }
    }

    private var tonearmView: some View {
        ZStack(alignment: .top) {
            // Pivot base
            Circle()
                .fill(Color.white.opacity(0.22))
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))

            // Arm tube + cartridge head
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 4, height: discSize * 0.42)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color.white.opacity(0.92))
                    .frame(width: 10, height: 15)
                    .rotationEffect(.degrees(16))
            }
            .offset(y: 10)
        }
        .rotationEffect(.degrees(isPlaying ? 18 : -10), anchor: .top)
        .animation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.55, dampingFraction: 0.76), value: isPlaying)
    }
}

// MARK: - Template 4: LMP Minimalist Audiophile Stage

struct LMPMinimalStageView: View {
    var title: String
    var subtitle: String
    var statusText: String?
    var currentLyric: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var availableWidth: CGFloat
    var availableHeight: CGFloat = 520
    var onOpenFullLyrics: () -> Void

    var body: some View {
        let hasLyricLine = (currentLyric?.isEmpty == false)
        let heightBudget = hasLyricLine ? (availableHeight - 196) : (availableHeight - 128)
        let artSize = min(max(min(availableWidth - 44, heightBudget), 148), 268)

        VStack(spacing: 14) {
            Spacer(minLength: 4)

            PlayerCoverArtView(
                artwork: artwork,
                fallbackSymbol: fallbackSymbol,
                palette: palette,
                size: artSize,
                cornerRadius: 24
            )
            .shadow(color: (palette.first ?? accent).opacity(0.32), radius: 30, y: 12)

            VStack(spacing: 5) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(stageInk)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if statusText != nil {
                        ProgressView().controlSize(.mini).tint(stageInk)
                    }
                    Text(statusText ?? subtitle)
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
            }

            if let currentLyric, !currentLyric.isEmpty {
                Button {
                    HapticTap.light()
                    onOpenFullLyrics()
                } label: {
                    Text(currentLyric)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(stageInk.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(stageInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 4)
        }
    }
}

// MARK: - Template 5: EverPlay Studio Stage (Real-Time Audio Spectrum + 1-Tap Vibe FX Pills)

struct EverPlayStudioStageView: View {
    @Environment(\.scenePhase) private var scenePhase
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var isPlaying: Bool
    var engine: AudioPlaybackEngine
    var spatialMode: SpatialAudioMode
    var vibeMode: AudioVibeMode
    var stageInk: Color
    var secondaryInk: Color
    var stageInverseInk: Color = Color(hex: "#0B111A")
    var accent: Color
    var accentInk: Color = .white
    var reduceMotion: Bool
    var availableWidth: CGFloat
    var availableHeight: CGFloat = 520
    var onQuickSelectSpatial: (SpatialAudioMode) -> Void
    var onQuickSelectVibe: (AudioVibeMode) -> Void
    var onOpenMixStudio: () -> Void

    var body: some View {
        let artSize = min(max(min(availableWidth - 76, availableHeight - 236), 130), 216)

        VStack(spacing: 14) {
            Spacer(minLength: 2)

            PlayerCoverArtView(
                artwork: artwork,
                fallbackSymbol: fallbackSymbol,
                palette: palette,
                size: artSize,
                cornerRadius: 22
            )
            .shadow(color: .black.opacity(0.36), radius: 22, y: 12)

            VStack(spacing: 4) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(stageInk)
                    .lineLimit(1)
                Text(statusText ?? subtitle)
                    .font(.subheadline)
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }

            // Live Real-Time 16-Bar Spectrum driven directly by MeineAudioDSPProcessor!
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isPlaying || reduceMotion || scenePhase != .active)) { _ in
                let bars = isPlaying ? engine.spectrumBars() : Array(repeating: Float(0.12), count: 16)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { idx, level in
                        let h = max(6, CGFloat(level) * 44)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [accent, stageInk.opacity(0.85)],
                                    startPoint: .bottom,
                                    endPoint: .top
                                )
                            )
                            .frame(maxWidth: .infinity, minHeight: 6, maxHeight: h)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: level)
                    }
                }
                .frame(height: 46)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(stageInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            // One-Tap Quick Vibe & Spatial Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    quickPill("Gốc", active: vibeMode == .none && spatialMode == .normal) {
                        onQuickSelectSpatial(.normal)
                        onQuickSelectVibe(.none)
                    }
                    quickPill("Lo-Fi", active: vibeMode == .lofi) {
                        onQuickSelectVibe(vibeMode == .lofi ? .none : .lofi)
                    }
                    quickPill("8D", active: spatialMode == .eightD) {
                        onQuickSelectSpatial(spatialMode == .eightD ? .normal : .eightD)
                    }
                    quickPill("Remix", active: vibeMode == .remix) {
                        onQuickSelectVibe(vibeMode == .remix ? .none : .remix)
                    }
                    quickPill("Drill", active: vibeMode == .drill) {
                        onQuickSelectVibe(vibeMode == .drill ? .none : .drill)
                    }
                    quickPill("Vinahouse", active: vibeMode == .vinahouse) {
                        onQuickSelectVibe(vibeMode == .vinahouse ? .none : .vinahouse)
                    }
                    quickPill("Phonk", active: vibeMode == .phonk) {
                        onQuickSelectVibe(vibeMode == .phonk ? .none : .phonk)
                    }
                    quickPill("Vocal", active: vibeMode == .vocalStudio) {
                        onQuickSelectVibe(vibeMode == .vocalStudio ? .none : .vocalStudio)
                    }
                    quickPill("Dolby", active: vibeMode == .cinemaDolby) {
                        onQuickSelectVibe(vibeMode == .cinemaDolby ? .none : .cinemaDolby)
                    }
                    quickPill("Hoà nhạc", active: spatialMode == .concertHall) {
                        onQuickSelectSpatial(spatialMode == .concertHall ? .normal : .concertHall)
                    }
                    Button {
                        HapticTap.light()
                        onOpenMixStudio()
                    } label: {
                        Label("Cắt & Mix", systemImage: "scissors")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(stageInk)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(stageInk.opacity(0.12), in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(accent.opacity(0.65), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 2)
            }

            Spacer(minLength: 2)
        }
    }

    private func quickPill(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            Text(label)
                .font(.caption.weight(active ? .bold : .medium))
                .foregroundStyle(active ? stageInverseInk : stageInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(active ? stageInk : stageInk.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Millisecond-Accurate Apple Music Expanding Timeline Scrubber (Zero Stuck Scrub State!)

struct AudioTimelineScrubber: View {
    var currentSeconds: Double
    var duration: Double
    var trackID: String
    var tint: Color
    var stageInk: Color
    var secondaryInk: Color
    var reduceMotion: Bool
    var onPreviewChange: (Double?) -> Void
    var onCommitSeek: (Double) -> Void

    @GestureState private var gestureActive = false
    @State private var dragSeconds: Double?
    @State private var isDragging = false

    private var safeDuration: Double { max(duration, 1.0) }
    private var displayedSeconds: Double {
        min(max(dragSeconds ?? currentSeconds, 0), safeDuration)
    }
    private var progressRatio: CGFloat {
        CGFloat(min(max(displayedSeconds / safeDuration, 0), 1))
    }

    private func resetScrubState() {
        if isDragging || dragSeconds != nil {
            isDragging = false
            dragSeconds = nil
            onPreviewChange(nil)
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let fillWidth = max(isDragging ? 10 : 5, width * progressRatio)
                let barHeight: CGFloat = isDragging ? 9 : 5

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(stageInk.opacity(0.20))
                        .frame(height: barHeight)

                    Capsule()
                        .fill(isDragging ? stageInk : stageInk.opacity(0.88))
                        .frame(width: min(width, fillWidth), height: barHeight)
                        .shadow(color: isDragging ? tint.opacity(0.42) : .clear, radius: 6, y: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($gestureActive) { _, state, _ in
                            state = true
                        }
                        .onChanged { value in
                            let ratio = Double(min(max(value.location.x / width, 0), 1))
                            let target = ratio * safeDuration
                            if !isDragging {
                                HapticTap.selection()
                                isDragging = true
                            }
                            dragSeconds = target
                            onPreviewChange(target)
                        }
                        .onEnded { value in
                            let ratio = Double(min(max(value.location.x / width, 0), 1))
                            let target = ratio * safeDuration
                            isDragging = false
                            dragSeconds = nil
                            onPreviewChange(nil)
                            onCommitSeek(target)
                        }
                )
                .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.80), value: isDragging)
            }
            .frame(height: 44)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Tiến trình bài hát")
            .accessibilityValue("\(TimeCodes.format(displayedSeconds)) trên \(TimeCodes.format(safeDuration))")
            .accessibilityAdjustableAction { direction in
                let step = max(5.0, safeDuration * 0.05)
                switch direction {
                case .increment:
                    onCommitSeek(min(safeDuration, currentSeconds + step))
                case .decrement:
                    onCommitSeek(max(0, currentSeconds - step))
                @unknown default:
                    break
                }
            }

            HStack {
                Text(TimeCodes.format(displayedSeconds))
                    .font(.caption2.monospacedDigit().weight(isDragging ? .bold : .semibold))
                    .foregroundStyle(isDragging ? stageInk : secondaryInk)
                Spacer()
                Text("-\(TimeCodes.format(max(safeDuration - displayedSeconds, 0)))")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(secondaryInk)
            }
        }
        .onChange(of: gestureActive) { _, active in
            // Auto-recover if iOS cancels an active drag (incoming call, edge swipe, alert) so scrubber & lyrics never freeze!
            if !active && isDragging {
                resetScrubState()
            }
        }
        .onChange(of: trackID) { _, _ in
            resetScrubState()
        }
        .onDisappear {
            resetScrubState()
        }
    }
}

// MARK: - Smooth Morphing Animated Template Icon Switcher Pill

struct AnimatedTemplateIconStrip: View {
    var selected: AudioPlayerTemplate
    var stageInk: Color
    var stageInverseInk: Color
    var reduceMotion: Bool
    var onSelect: (AudioPlayerTemplate) -> Void

    @Namespace private var highlightNS

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(AudioPlayerTemplate.allCases) { tpl in
                        let isSelected = selected == tpl
                        Button {
                            HapticTap.selection()
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.36, dampingFraction: 0.78)) {
                                onSelect(tpl)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tpl.symbol)
                                    .font(.caption.weight(.semibold))
                                    .symbolEffect(.bounce, value: reduceMotion ? false : isSelected)
                                if isSelected {
                                    Text(tpl.shortName)
                                        .font(.caption2.weight(.bold))
                                        .lineLimit(1)
                                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.85)))
                                }
                            }
                            .foregroundStyle(isSelected ? stageInverseInk : stageInk.opacity(0.76))
                            .padding(.horizontal, isSelected ? 12 : 10)
                            .frame(minWidth: 44, minHeight: 44)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(stageInk)
                                        .padding(.vertical, 3)
                                        .matchedGeometryEffect(id: "activeTemplateCapsule", in: highlightNS)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(tpl)
                        .accessibilityLabel("Mẫu \(tpl.title)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 3)
            }
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(stageInk.opacity(0.14), lineWidth: 0.6))
            .frame(maxWidth: 262, maxHeight: 44)
            .onChange(of: selected) { _, next in
                withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82)) {
                    proxy.scrollTo(next, anchor: .center)
                }
            }
        }
    }
}

// MARK: - Template 6: Đĩa 2 · Holographic CD Pha Lê (Iridescent Polycarbonate Disc + Laser Glint)

struct CDCrystalStageView: View {
    @Environment(\.scenePhase) private var scenePhase
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var palette: [Color]
    var discSize: CGFloat
    var isPlaying: Bool
    var speedRate: Float
    var rotationClock: VinylRotationClock
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var reduceMotion: Bool
    var onTapDisc: () -> Void

    var body: some View {
        let clampedDisc = min(max(discSize, 196), 270)
        VStack(spacing: 18) {
            Spacer(minLength: 4)

            ZStack {
                // Soft ambient acrylic jewel case frame behind the disc
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(stageInk.opacity(0.06))
                    .frame(width: clampedDisc + 26, height: clampedDisc + 26)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.32), .white.opacity(0.05), accent.opacity(0.26)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )

                TimelineView(.animation(paused: !isPlaying || reduceMotion || scenePhase != .active)) { ctx in
                    let angle = reduceMotion ? 0 : rotationClock.degrees(at: ctx.date, isPlaying: isPlaying, speedRate: speedRate)
                    crystalDisc(size: clampedDisc)
                        .drawingGroup()
                        .rotationEffect(.degrees(angle * 1.15))
                }
                .shadow(color: (palette.first ?? accent).opacity(0.34), radius: 28, y: 12)
                .onTapGesture {
                    HapticTap.selection()
                    onTapDisc()
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Mở lời bài hát")
            }

            VStack(spacing: 4) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(stageInk)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if statusText != nil {
                        ProgressView().controlSize(.mini).tint(stageInk)
                    }
                    Text(statusText ?? subtitle)
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)
        }
    }

    private func crystalDisc(size: CGFloat) -> some View {
        let artSize = size * 0.90
        let hubOuter = size * 0.31
        let hubHole = size * 0.14

        return ZStack {
            // Outer polycarbonate disc ring
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.30), Color.white.opacity(0.08), Color.white.opacity(0.24)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)

            // Printed album artwork disc surface
            Color.clear
                .overlay {
                    if let artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image("MeineLogo")
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipped()
                .frame(width: artSize, height: artSize)
                .clipShape(Circle())
                .opacity(0.90)

            // Holographic rainbow optical diffraction sheen
            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            Color.white.opacity(0.02),
                            Color(hex: "#67E8F9").opacity(0.30),
                            Color(hex: "#E879F9").opacity(0.26),
                            Color.white.opacity(0.38),
                            Color(hex: "#FDE047").opacity(0.22),
                            Color.white.opacity(0.04),
                            Color(hex: "#818CF8").opacity(0.28),
                            Color.white.opacity(0.32),
                            Color.white.opacity(0.02)
                        ],
                        center: .center
                    )
                )
                .blendMode(.screen)
                .frame(width: size, height: size)

            // Concentric optical track rings
            ForEach([0.96, 0.72, 0.44], id: \.self) { ratio in
                Circle()
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                    .frame(width: size * ratio, height: size * ratio)
            }

            // Frosted clear-polycarbonate center clamping hub
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: hubOuter, height: hubOuter)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5))

            // Fine clamping teeth ring
            Circle()
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(width: hubOuter * 0.74, height: hubOuter * 0.74)

            // Transparent center spindle hole
            Circle()
                .fill(Color.black.opacity(0.55))
                .frame(width: hubHole, height: hubHole)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.65), lineWidth: 1.5))
        }
    }
}

// MARK: - Template 7: AirPods Spatial Audio Stage (Animated Opening Case + Live Spatial Soundwaves!)

struct AirPodsSpatialStageView: View {
    @Environment(\.scenePhase) private var scenePhase
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var isPlaying: Bool
    var engine: AudioPlaybackEngine
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var reduceMotion: Bool
    var availableWidth: CGFloat
    var onTapStage: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 4)

            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isPlaying || reduceMotion || scenePhase != .active)) { ctx in
                let bars = isPlaying ? engine.spectrumBars() : Array(repeating: Float(0.10), count: 16)
                let energy = CGFloat(bars.prefix(6).reduce(0, +) / 6.0)
                let floatOffset: CGFloat = (isPlaying && !reduceMotion)
                    ? CGFloat(sin(ctx.date.timeIntervalSinceReferenceDate * 2.2) * 5.0)
                    : 0

                ZStack {
                    // Concentric Spatial Audio soundwave rings reacting live to DSP energy
                    ForEach(0..<3, id: \.self) { ringIdx in
                        let baseSize = CGFloat(158 + ringIdx * 42)
                        let pulse = isPlaying ? (1.0 + energy * CGFloat(0.10 + Double(ringIdx) * 0.05)) : 0.94
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [accent.opacity(0.48 - Double(ringIdx) * 0.13), stageInk.opacity(0.12)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.4
                            )
                            .frame(width: baseSize, height: baseSize)
                            .scaleEffect(pulse)
                            .opacity(isPlaying ? (0.85 - Double(ringIdx) * 0.22) : 0.22)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: energy)
                    }

                    // Sculpted AirPods Pro Case + Floating Earpieces
                    VStack(spacing: -6) {
                        // Floating dual AirPods rising subtly when case opens
                        HStack(spacing: 28) {
                            airPodBud(mirrored: false)
                                .offset(y: isPlaying ? (-10 + floatOffset) : 14)
                                .rotationEffect(.degrees(isPlaying ? -9 : 0))
                            airPodBud(mirrored: true)
                                .offset(y: isPlaying ? (-10 - floatOffset) : 14)
                                .rotationEffect(.degrees(isPlaying ? 9 : 0))
                        }
                        .opacity(isPlaying ? 1.0 : 0.35)
                        .animation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.55, dampingFraction: 0.72), value: isPlaying)

                        // Sleek Ceramic White Charging Case
                        ZStack(alignment: .top) {
                            // Case body
                            RoundedRectangle(cornerRadius: 30, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(hex: "#F8FAFC"), Color(hex: "#E2E8F0"), Color(hex: "#CBD5E1")],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 148, height: 108)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.2)
                                )
                                .shadow(color: .black.opacity(0.32), radius: 20, y: 12)

                            // Case lid seam & hinged top cap
                            VStack(spacing: 0) {
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white, Color(hex: "#E8EEF5")],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: 146, height: 34)
                                    .overlay(
                                        Capsule()
                                            .fill(Color.black.opacity(0.14))
                                            .frame(width: 34, height: 3)
                                            .offset(y: 12)
                                    )
                                    .rotation3DEffect(
                                        .degrees(isPlaying ? -42 : 0),
                                        axis: (x: 1, y: 0, z: 0),
                                        anchor: .top,
                                        perspective: 0.5
                                    )
                                    .animation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.52, dampingFraction: 0.76), value: isPlaying)

                                Spacer()

                                // Status LED + compact spatial glyph
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(isPlaying ? Color.green : Color.orange)
                                        .frame(width: 6, height: 6)
                                        .shadow(color: (isPlaying ? Color.green : Color.orange).opacity(0.8), radius: 4)
                                    Text(isPlaying ? "SPATIAL AUDIO" : "STANDBY")
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Color(hex: "#475569"))
                                }
                                .padding(.bottom, 16)
                            }
                            .frame(width: 148, height: 108)
                        }
                    }
                }
                .frame(height: 242)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                HapticTap.selection()
                onTapStage()
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Mở lời bài hát")

            // Compact Now Playing Glass Medallion
            HStack(spacing: 12) {
                PlayerCoverArtView(
                    artwork: artwork,
                    fallbackSymbol: fallbackSymbol,
                    palette: palette,
                    size: 46,
                    cornerRadius: 11
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(stageInk)
                        .lineLimit(1)
                    Text(statusText ?? subtitle)
                        .font(.caption)
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "airpodspro")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .liquidGlassCard(cornerRadius: 18, border: stageInk.opacity(0.18))

            Spacer(minLength: 4)
        }
    }

    private func airPodBud(mirrored: Bool) -> some View {
        VStack(spacing: -2) {
            ZStack {
                Capsule()
                    .fill(LinearGradient(colors: [.white, Color(hex: "#DCE4EE")], startPoint: .top, endPoint: .bottom))
                    .frame(width: 28, height: 22)
                Capsule()
                    .fill(Color(hex: "#1E293B"))
                    .frame(width: 8, height: 4)
                    .offset(x: mirrored ? 5 : -5, y: -2)
            }
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(LinearGradient(colors: [.white, Color(hex: "#CBD5E1")], startPoint: .leading, endPoint: .trailing))
                .frame(width: 8, height: 26)
                .offset(x: mirrored ? -5 : 5)
        }
        .shadow(color: .black.opacity(0.24), radius: 8, y: 4)
    }
}

// MARK: - Template 8: Máy Phát Nhạc DAP / Classic Click-Wheel iPod (Interactive Controls!)

struct MusicPlayerDAPStageView: View {
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var isPlaying: Bool
    var progress: Double
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var availableWidth: CGFloat
    var onTogglePlay: () -> Void
    var onPrevious: () -> Void
    var onNext: () -> Void
    var onOpenCustomize: () -> Void
    var onOpenLyrics: () -> Void

    var body: some View {
        let bodyW = min(max(availableWidth - 52, 224), 266)
        let wheelSize = bodyW * 0.62

        VStack(spacing: 12) {
            Spacer(minLength: 2)

            // Brushed Anodized Metallic DAP Chassis
            VStack(spacing: 14) {
                // Glossy Recessed OLED Hi-Res Screen
                VStack(spacing: 8) {
                    HStack {
                        Text("MEINE DAP")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.72))
                        Spacer()
                        HStack(spacing: 4) {
                            Image(systemName: isPlaying ? "play.fill" : "pause.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(accent)
                            Image(systemName: "battery.100")
                                .font(.system(size: 10))
                                .foregroundStyle(.green)
                        }
                    }

                    HStack(spacing: 10) {
                        PlayerCoverArtView(
                            artwork: artwork,
                            fallbackSymbol: fallbackSymbol,
                            palette: palette,
                            size: 56,
                            cornerRadius: 8
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                            Text(statusText ?? subtitle)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }

                    // Mini screen progress gauge
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.18))
                            Capsule()
                                .fill(accent)
                                .frame(width: max(4, g.size.width * CGFloat(min(max(progress, 0), 1))))
                        }
                    }
                    .frame(height: 4)
                }
                .padding(11)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "#0F172A"), Color(hex: "#1E293B")],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.black.opacity(0.65), lineWidth: 2)
                )

                // Interactive Classic Click Wheel
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: "#F1F5F9"), Color(hex: "#E2E8F0")],
                                center: .center,
                                startRadius: wheelSize * 0.16,
                                endRadius: wheelSize * 0.52
                            )
                        )
                        .frame(width: wheelSize, height: wheelSize)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 1))
                        .shadow(color: .black.opacity(0.16), radius: 6, y: 3)

                    // Top: MENU (Customize)
                    Button {
                        HapticTap.light()
                        onOpenCustomize()
                    } label: {
                        Text("MENU")
                            .font(.system(.caption2, design: .rounded).weight(.bold))
                            .foregroundStyle(Color(hex: "#475569"))
                            .frame(width: 56, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(y: -wheelSize * 0.34)
                    .accessibilityLabel("Mở tuỳ chỉnh mẫu máy phát")

                    // Bottom: Play/Pause
                    Button {
                        HapticTap.medium()
                        onTogglePlay()
                    } label: {
                        Image(systemName: "playpause.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color(hex: "#475569"))
                            .frame(width: 56, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(y: wheelSize * 0.34)
                    .accessibilityLabel("Phát hoặc tạm dừng")

                    // Left: Previous
                    Button {
                        HapticTap.light()
                        onPrevious()
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color(hex: "#475569"))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: -wheelSize * 0.34)
                    .accessibilityLabel("Bài trước")

                    // Right: Next
                    Button {
                        HapticTap.light()
                        onNext()
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color(hex: "#475569"))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: wheelSize * 0.34)
                    .accessibilityLabel("Bài sau")

                    // Center Select Button -> Open Lyrics
                    Button {
                        HapticTap.selection()
                        onOpenLyrics()
                    } label: {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "#CBD5E1"), Color(hex: "#94A3B8")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: wheelSize * 0.34, height: wheelSize * 0.34)
                            .overlay(Circle().strokeBorder(.white.opacity(0.65), lineWidth: 1))
                            .overlay(
                                Image(systemName: "quote.bubble.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.92))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mở lời bài hát")
                }
            }
            .padding(14)
            .frame(width: bodyW)
            .background(
                LinearGradient(
                    colors: [Color(hex: "#E2E8F0"), Color(hex: "#CBD5E1"), Color(hex: "#94A3B8")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(.white.opacity(0.55), lineWidth: 1.2)
            )
            .shadow(color: .black.opacity(0.42), radius: 26, y: 14)

            Spacer(minLength: 2)
        }
    }
}

// MARK: - Template 9: Băng Cassette Walkman (Dual Synchronized Spinning Reels + Progress Tape Transfer!)

struct CassetteDeckStageView: View {
    @Environment(\.scenePhase) private var scenePhase
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var isPlaying: Bool
    var speedRate: Float
    var progress: Double
    var rotationClock: VinylRotationClock
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var accentInk: Color = .white
    var reduceMotion: Bool
    var availableWidth: CGFloat
    var onTapTape: () -> Void

    var body: some View {
        let deckW = min(max(availableWidth - 16, 260), 336)
        let deckH = deckW * 0.64
        let clampedProg = min(max(progress, 0), 1)
        let leftTapeSize = CGFloat(58.0 - clampedProg * 26.0)
        let rightTapeSize = CGFloat(32.0 + clampedProg * 26.0)

        VStack(spacing: 18) {
            Spacer(minLength: 4)

            ZStack {
                // Translucent Smoked Acrylic Cassette Shell
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#1E2430").opacity(0.92), Color(hex: "#0F131A").opacity(0.96)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: deckW, height: deckH)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(.white.opacity(0.22), lineWidth: 1.2)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 24, y: 14)

                VStack(spacing: 10) {
                    // Vintage Printed Paper Label Strip
                    HStack(spacing: 10) {
                        PlayerCoverArtView(
                            artwork: artwork,
                            fallbackSymbol: fallbackSymbol,
                            palette: palette,
                            size: 38,
                            cornerRadius: 7
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("SIDE A")
                                    .font(.system(size: 8.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(accentInk)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(accent, in: Capsule())
                                Text("HI-RES 90")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Color(hex: "#475569"))
                            }
                            Text(title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(hex: "#0F172A"))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color(hex: "#F8F5EE"), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .padding(.horizontal, 16)

                    // Clear Recessed Tape Window with Dual Spinning Reels
                    TimelineView(.animation(paused: !isPlaying || reduceMotion || scenePhase != .active)) { ctx in
                        let angle = reduceMotion ? 0 : rotationClock.degrees(at: ctx.date, isPlaying: isPlaying, speedRate: speedRate) * 2.2
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.55))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                                )

                            HStack(spacing: deckW * 0.16) {
                                cassetteReel(tapeDiameter: leftTapeSize, angle: angle)
                                cassetteReel(tapeDiameter: rightTapeSize, angle: angle * 1.08)
                            }
                            .clipped()

                            // Center graduated tape meter tick bar
                            HStack(spacing: 5) {
                                ForEach(0..<5, id: \.self) { _ in
                                    Rectangle()
                                        .fill(.white.opacity(0.28))
                                        .frame(width: 1.5, height: 10)
                                }
                            }
                        }
                        .frame(height: deckH * 0.42)
                        .padding(.horizontal, 22)
                    }

                    // Bottom Magnetic Head Bridge
                    HStack(spacing: 24) {
                        Circle().fill(.white.opacity(0.20)).frame(width: 10, height: 10)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(.white.opacity(0.12))
                            .frame(width: 78, height: 12)
                            .overlay(
                                Text(isPlaying ? "PLAYING" : "PAUSED")
                                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.55))
                            )
                        Circle().fill(.white.opacity(0.20)).frame(width: 10, height: 10)
                    }
                }
                .frame(width: deckW, height: deckH)
            }
            .onTapGesture {
                HapticTap.selection()
                onTapTape()
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Mở lời bài hát")

            VStack(spacing: 4) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(stageInk)
                    .lineLimit(1)
                Text(statusText ?? subtitle)
                    .font(.subheadline)
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
        }
    }

    private func cassetteReel(tapeDiameter: CGFloat, angle: Double) -> some View {
        ZStack {
            // Wound brown magnetic tape spool
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: "#4A2B1D"), Color(hex: "#291710")],
                        center: .center,
                        startRadius: 10,
                        endRadius: tapeDiameter * 0.5
                    )
                )
                .frame(width: tapeDiameter, height: tapeDiameter)

            // White toothed inner hub rotating smoothly
            ZStack {
                Circle()
                    .fill(Color(hex: "#E2E8F0"))
                    .frame(width: 28, height: 28)
                ForEach(0..<6, id: \.self) { i in
                    Rectangle()
                        .fill(Color(hex: "#0F172A"))
                        .frame(width: 3, height: 9)
                        .offset(y: -8)
                        .rotationEffect(.degrees(Double(i) * 60))
                }
                Circle()
                    .fill(Color(hex: "#0F172A"))
                    .frame(width: 13, height: 13)
            }
            .rotationEffect(.degrees(angle))
        }
        .frame(width: 60, height: 60)
    }
}

// MARK: - Template 10: Loa Hi-Fi Studio (Real-Time Bass-Reactive Acoustic Woofer Cone + VU Halo!)

struct HiFiSpeakerStageView: View {
    @Environment(\.scenePhase) private var scenePhase
    var title: String
    var subtitle: String
    var statusText: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var isPlaying: Bool
    var engine: AudioPlaybackEngine
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var reduceMotion: Bool
    var availableWidth: CGFloat
    var onTapSpeaker: () -> Void

    var body: some View {
        let cabW = min(max(availableWidth - 78, 198), 246)
        let wooferSize = cabW * 0.62

        VStack(spacing: 16) {
            Spacer(minLength: 2)

            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isPlaying || reduceMotion || scenePhase != .active)) { _ in
                let bars = isPlaying ? engine.spectrumBars() : Array(repeating: Float(0.08), count: 16)
                let bassEnergy = CGFloat(bars.prefix(4).reduce(0, +) / 4.0)
                let highEnergy = CGFloat(bars.suffix(4).reduce(0, +) / 4.0)
                let coneScale: CGFloat = (isPlaying && !reduceMotion) ? (1.0 + bassEnergy * 0.085) : 1.0

                VStack(spacing: 14) {
                    // Silk-dome Tweeter + Waveguide
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#0B0E14"))
                            .frame(width: 50, height: 50)
                            .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Color(hex: "#334155"), Color(hex: "#0F172A")],
                                    center: .topLeading,
                                    startRadius: 2,
                                    endRadius: 16
                                )
                            )
                            .frame(width: 24, height: 24)
                            .scaleEffect((isPlaying && !reduceMotion) ? (1.0 + highEnergy * 0.06) : 1.0)
                    }

                    // Large Bass-Reactive Carbon Woofer + Luminous VU Ring
                    ZStack {
                        // LED VU Halo
                        Circle()
                            .strokeBorder(accent.opacity(isPlaying ? (0.35 + Double(bassEnergy) * 0.65) : 0.14), lineWidth: 2.5)
                            .frame(width: wooferSize + 12, height: wooferSize + 12)
                            .shadow(color: accent.opacity(isPlaying ? Double(bassEnergy) * 0.7 : 0), radius: 14)

                        // Rubber surround
                        Circle()
                            .fill(Color(hex: "#0A0D12"))
                            .frame(width: wooferSize, height: wooferSize)
                            .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1))

                        // Pulsing acoustic woofer diaphragm
                        ZStack {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [Color(hex: "#27303F"), Color(hex: "#11161F"), Color(hex: "#1E2532")],
                                        center: .center,
                                        startRadius: wooferSize * 0.10,
                                        endRadius: wooferSize * 0.46
                                    )
                                )
                                .frame(width: wooferSize * 0.84, height: wooferSize * 0.84)

                            // Center dust cap with subtle metallic sheen
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [Color(hex: "#475569"), Color(hex: "#0F172A")],
                                        center: .topLeading,
                                        startRadius: 3,
                                        endRadius: wooferSize * 0.20
                                    )
                                )
                                .frame(width: wooferSize * 0.34, height: wooferSize * 0.34)
                                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
                        }
                        .scaleEffect(coneScale)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.07), value: coneScale)
                    }
                }
                .padding(.vertical, 18)
                .frame(width: cabW)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "#1F2633"), Color(hex: "#121720")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 28, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 1.2)
                )
                .shadow(color: .black.opacity(0.45), radius: 24, y: 14)
            }
            .onTapGesture {
                HapticTap.selection()
                onTapSpeaker()
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Mở lời bài hát")

            HStack(spacing: 12) {
                PlayerCoverArtView(
                    artwork: artwork,
                    fallbackSymbol: fallbackSymbol,
                    palette: palette,
                    size: 42,
                    cornerRadius: 10
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(stageInk)
                        .lineLimit(1)
                    Text(statusText ?? subtitle)
                        .font(.caption)
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 4)

            Spacer(minLength: 2)
        }
    }
}

