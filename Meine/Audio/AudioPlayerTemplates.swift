import SwiftUI
import UIKit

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
    var onTapArtwork: () -> Void
    var onToggleBookmark: () -> Void
    var onOpenAudioMode: () -> Void

    var body: some View {
        let artSize = min(max(availableWidth - 16, 220), 336)

        VStack(spacing: 24) {
            Spacer(minLength: 4)

            PlayerCoverArtView(
                artwork: artwork,
                fallbackSymbol: fallbackSymbol,
                palette: palette,
                size: artSize,
                cornerRadius: 20
            )
            .scaleEffect(isPlaying ? 1.0 : 0.86)
            .shadow(
                color: Color.black.opacity(isPlaying ? 0.44 : 0.24),
                radius: isPlaying ? 34 : 16,
                y: isPlaying ? 18 : 8
            )
            .animation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.48, dampingFraction: 0.74), value: isPlaying)
            .onTapGesture {
                HapticTap.selection()
                onTapArtwork()
            }

            HStack(alignment: .center, spacing: 12) {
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
                        .frame(width: 44, height: 44)
                        .background(stageInk.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lưu vào thư viện riêng")

                Button {
                    HapticTap.light()
                    onOpenAudioMode()
                } label: {
                    Image(systemName: "waveform.and.magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(stageInk)
                        .frame(width: 44, height: 44)
                        .background(stageInk.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chế độ âm thanh & FX")
            }

            Spacer(minLength: 4)
        }
    }
}

// MARK: - Template 2: Spotify Stage (Bold Cover + Inline Live Lyrics Preview Card)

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
    var lyricBadge: String?
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var availableWidth: CGFloat
    var onToggleBookmark: () -> Void
    var onOpenFullLyrics: () -> Void

    var body: some View {
        let artSize = min(max(availableWidth - 20, 210), 296)
        let cardTint = palette.indices.contains(0) ? palette[0] : Color(hex: "#1E3A5F")

        VStack(spacing: 16) {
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
                        .foregroundStyle(isBookmarked ? Color.green : stageInk.opacity(0.85))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isBookmarked ? "Bỏ yêu thích" : "Yêu thích")
            }

            // Spotify-inspired live expandable Lyrics Preview Card
            if let currentLyric, !currentLyric.isEmpty {
                Button {
                    HapticTap.light()
                    onOpenFullLyrics()
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("LỜI BÀI HÁT")
                                .font(.caption2.weight(.bold))
                                .tracking(0.8)
                                .foregroundStyle(.white.opacity(0.82))
                            if let lyricBadge {
                                Text(lyricBadge)
                                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.white.opacity(0.20), in: Capsule())
                            }
                            Spacer()
                            Label("Mở rộng", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.26), in: Capsule())
                        }
                        Text(currentLyric)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if let nextLyric, !nextLyric.isEmpty {
                            Text(nextLyric)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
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
                .buttonStyle(.plain)
            }

            Spacer(minLength: 2)
        }
    }
}

// MARK: - Template 3: Silky 120Hz ProMotion Vinyl Turntable + Animated Tonearm

struct VinylTurntableStageView: View {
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
                TimelineView(.animation(paused: !isPlaying || reduceMotion)) { ctx in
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
    var techBadges: [String]
    var currentLyric: String?
    var artwork: UIImage?
    var fallbackSymbol: String
    var palette: [Color]
    var stageInk: Color
    var secondaryInk: Color
    var accent: Color
    var availableWidth: CGFloat
    var onOpenFullLyrics: () -> Void

    var body: some View {
        let artSize = min(max(availableWidth - 44, 196), 272)

        VStack(spacing: 18) {
            Spacer(minLength: 4)

            PlayerCoverArtView(
                artwork: artwork,
                fallbackSymbol: fallbackSymbol,
                palette: palette,
                size: artSize,
                cornerRadius: 24
            )
            .shadow(color: (palette.first ?? accent).opacity(0.32), radius: 30, y: 12)

            // Crisp Audiophile Tech Strip (e.g. FLAC · DSP TRỰC TIẾP · YRC)
            if !techBadges.isEmpty {
                HStack(spacing: 6) {
                    ForEach(techBadges, id: \.self) { badge in
                        Text(badge)
                            .font(.system(.caption2, design: .monospaced).weight(.semibold))
                            .foregroundStyle(stageInk.opacity(0.88))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(stageInk.opacity(0.10), in: Capsule())
                            .overlay(Capsule().strokeBorder(stageInk.opacity(0.14), lineWidth: 0.6))
                    }
                }
            }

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
    var reduceMotion: Bool
    var availableWidth: CGFloat
    var onQuickSelectSpatial: (SpatialAudioMode) -> Void
    var onQuickSelectVibe: (AudioVibeMode) -> Void
    var onOpenMixStudio: () -> Void

    var body: some View {
        let artSize = min(max(availableWidth - 76, 172), 232)

        VStack(spacing: 16) {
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
            TimelineView(.periodic(from: .now, by: isPlaying && !reduceMotion ? 0.06 : 0.5)) { _ in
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
                            .animation(.easeOut(duration: 0.08), value: level)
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
                    quickPill("Hoà nhạc", active: spatialMode == .concertHall) {
                        onQuickSelectSpatial(spatialMode == .concertHall ? .normal : .concertHall)
                    }
                    Button {
                        HapticTap.light()
                        onOpenMixStudio()
                    } label: {
                        Label("Cắt & Mix", systemImage: "scissors")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Color.orange.opacity(0.85), in: Capsule())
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
