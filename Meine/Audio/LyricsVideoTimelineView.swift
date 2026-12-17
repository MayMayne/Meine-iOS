import SwiftUI

// MARK: - CapCut-Minimalist Interactive Trim & Lyric Strip Timeline (v5.61)

struct LyricsVideoTimelineView: View {
    @Binding var project: LyricsVideoProject
    @Binding var selectedLineID: Int?
    @Binding var scrubPreviewTime: Double?
    @Binding var loopTrimPreview: Bool

    let lines: [LyricLine]
    let trackDuration: Double
    let currentTime: Double
    let isPlaying: Bool
    let tealFill: Color
    let onTogglePlay: () -> Void
    let onSeek: (Double) -> Void
    let onSelectLine: (LyricLine) -> Void
    let onToggleVocalRemoval: () -> Void

    private let minClipSeconds: Double = 2.0
    private let handleW: CGFloat = 14
    private let barH: CGFloat = 34
    private let goldAccent = Color(red: 0.98, green: 0.80, blue: 0.28)

    private var safeDuration: Double { max(2.0, trackDuration.isFinite ? trackDuration : 180.0) }

    private var effectiveRange: (start: Double, end: Double) {
        project.effectiveClipRange(trackDuration: safeDuration)
    }

    var body: some View {
        VStack(spacing: 6) {
            transportAndTrimPresetRow
            trimWaveformTrack
            if !lines.isEmpty {
                miniLyricStrip
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(red: 14.0 / 255.0, green: 17.0 / 255.0, blue: 22.0 / 255.0))
    }

    // MARK: - Top Control Row (Play, Time/Cut Readout, Quick 15s/30s/60s/Full, Loop, Karaoke)

    private var transportAndTrimPresetRow: some View {
        let r = effectiveRange
        let clipLen = max(0, r.end - r.start)
        return HStack(spacing: 6) {
            Button {
                HapticTap.medium()
                onTogglePlay()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Tạm dừng" : "Phát xem trước")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(fmt(currentTime))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    Text("/")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.4))
                    Text(fmt(safeDuration))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                        .monospacedDigit()
                }
                if project.useTrim {
                    Text("Cắt \(fmt(r.start))–\(fmt(r.end)) (\(Int(round(clipLen)))s)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(goldAccent)
                        .monospacedDigit()
                } else {
                    Text("Nguyên bài · kéo 2 đầu để cắt")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .lineLimit(1)

            Spacer(minLength: 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    quickTrimChip("15s", seconds: 15, currentLen: clipLen)
                    quickTrimChip("30s", seconds: 30, currentLen: clipLen)
                    quickTrimChip("60s", seconds: 60, currentLen: clipLen)
                    Button {
                        HapticTap.selection()
                        project.useTrim = false
                        project.trimStart = 0
                        project.trimEnd = nil
                    } label: {
                        Text("Cả bài")
                            .font(.system(size: 10, weight: !project.useTrim ? .bold : .medium))
                            .foregroundStyle(!project.useTrim ? .black : .white.opacity(0.85))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(!project.useTrim ? Color.white : Color.white.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 168)

            Button {
                HapticTap.selection()
                loopTrimPreview.toggle()
            } label: {
                Image(systemName: "repeat")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(loopTrimPreview && project.useTrim ? .black : .white.opacity(0.75))
                    .frame(width: 30, height: 30)
                    .background(loopTrimPreview && project.useTrim ? goldAccent : Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Lặp lại đoạn đã cắt")

            Button {
                HapticTap.selection()
                onToggleVocalRemoval()
            } label: {
                Image(systemName: project.vocalRemovalEnabled ? "mic.slash.fill" : "mic")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(project.vocalRemovalEnabled ? 1.0 : 0.72))
                    .frame(width: 30, height: 30)
                    .background(project.vocalRemovalEnabled ? tealFill : Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(project.vocalRemovalEnabled ? "Đang tắt tiếng ca sĩ" : "Tắt tiếng ca sĩ (Karaoke)")
        }
    }

    @ViewBuilder
    private func quickTrimChip(_ label: String, seconds: Double, currentLen: Double) -> some View {
        let active = project.useTrim && abs(currentLen - seconds) < 0.8
        Button {
            HapticTap.selection()
            let dur = safeDuration
            let start = min(max(0, currentTime), max(0, dur - minClipSeconds))
            project.useTrim = true
            project.trimStart = start
            project.trimEnd = min(dur, start + seconds)
        } label: {
            Text(label)
                .font(.system(size: 10, weight: active ? .bold : .medium))
                .foregroundStyle(active ? .black : .white.opacity(0.85))
                .padding(.horizontal, 7)
                .frame(height: 26)
                .background(active ? goldAccent : Color.white.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Interactive Draggable Trim Range Bar (CapCut Bracket Style)

    private var trimWaveformTrack: some View {
        GeometryReader { geo in
            let w = max(60, geo.size.width)
            let innerW = max(20, w - handleW * 2)
            let dur = safeDuration
            let r = effectiveRange
            let startX = handleW + innerW * CGFloat(r.start / dur)
            let endX = handleW + innerW * CGFloat(r.end / dur)
            let playFrac = min(1, max(0, currentTime / dur))
            let playX = handleW + innerW * CGFloat(playFrac)
            let accent = project.useTrim ? goldAccent : tealFill

            ZStack(alignment: .leading) {
                // Background track
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.07))

                // Deterministic aesthetic waveform bars
                waveformCanvas(width: innerW, height: barH)
                    .offset(x: handleW)
                    .allowsHitTesting(false)

                // Dimmed excluded regions outside trim
                if startX > 0 {
                    Rectangle()
                        .fill(Color.black.opacity(0.62))
                        .frame(width: max(0, startX))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .allowsHitTesting(false)
                }
                if endX < w {
                    Rectangle()
                        .fill(Color.black.opacity(0.62))
                        .frame(width: max(0, w - endX))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .offset(x: endX)
                        .allowsHitTesting(false)
                }

                // Selected region top & bottom CapCut border
                Rectangle()
                    .fill(accent)
                    .frame(width: max(4, endX - startX), height: 2.5)
                    .offset(x: startX, y: -(barH * 0.5 - 1.25))
                    .allowsHitTesting(false)
                Rectangle()
                    .fill(accent)
                    .frame(width: max(4, endX - startX), height: 2.5)
                    .offset(x: startX, y: barH * 0.5 - 1.25)
                    .allowsHitTesting(false)

                // Playhead scrub layer (middle area)
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                let frac = min(1, max(0, Double((val.location.x - handleW) / innerW)))
                                scrubPreviewTime = frac * dur
                            }
                            .onEnded { val in
                                let frac = min(1, max(0, Double((val.location.x - handleW) / innerW)))
                                let target = frac * dur
                                onSeek(target)
                                scrubPreviewTime = nil
                            }
                    )

                // Playhead needle
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.white)
                    .frame(width: 2.6, height: barH + 6)
                    .shadow(color: .black.opacity(0.75), radius: 2)
                    .offset(x: playX - 1.3)
                    .allowsHitTesting(false)

                // Left trim handle
                trimHandle(isLeft: true, color: accent)
                    .offset(x: startX - handleW)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("lvTrimTrack"))
                            .onChanged { val in
                                let frac = min(1, max(0, Double((val.location.x - handleW * 0.5) / innerW)))
                                let curEnd = project.trimEnd ?? dur
                                let newStart = min(frac * dur, max(0, curEnd - minClipSeconds))
                                project.trimStart = max(0, newStart)
                                project.useTrim = (project.trimStart > 0.25) || ((project.trimEnd ?? dur) < dur - 0.25)
                                scrubPreviewTime = project.trimStart
                            }
                            .onEnded { _ in
                                HapticTap.light()
                                onSeek(project.trimStart)
                                scrubPreviewTime = nil
                            }
                    )

                // Right trim handle
                trimHandle(isLeft: false, color: accent)
                    .offset(x: endX)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("lvTrimTrack"))
                            .onChanged { val in
                                let frac = min(1, max(0, Double((val.location.x - handleW * 1.5) / innerW)))
                                let newEnd = max(frac * dur, min(dur, project.trimStart + minClipSeconds))
                                project.trimEnd = min(dur, newEnd)
                                project.useTrim = (project.trimStart > 0.25) || ((project.trimEnd ?? dur) < dur - 0.25)
                                scrubPreviewTime = max(project.trimStart, newEnd - 0.4)
                            }
                            .onEnded { _ in
                                HapticTap.light()
                                if let t = scrubPreviewTime { onSeek(t) }
                                scrubPreviewTime = nil
                            }
                    )
            }
            .coordinateSpace(name: "lvTrimTrack")
        }
        .frame(height: barH)
    }

    private func waveformCanvas(width: CGFloat, height: CGFloat) -> some View {
        let count = max(24, min(90, Int(width / 4.2)))
        return HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { i in
                let d = Double(i)
                let wave = abs(sin(d * 0.47) * 0.55 + cos(d * 1.13) * 0.30 + sin(d * 2.3) * 0.15)
                let frac = CGFloat(0.22 + 0.72 * min(1, wave))
                Capsule()
                    .fill(Color.white.opacity(0.32))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(4, height * 0.72 * frac))
            }
        }
        .frame(width: width, height: height)
    }

    private func trimHandle(isLeft: Bool, color: Color) -> some View {
        ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: isLeft ? 7 : 0,
                bottomLeadingRadius: isLeft ? 7 : 0,
                bottomTrailingRadius: isLeft ? 0 : 7,
                topTrailingRadius: isLeft ? 0 : 7
            )
            .fill(color)
            Capsule()
                .fill(Color.black.opacity(0.65))
                .frame(width: 2.4, height: 14)
        }
        .frame(width: handleW, height: barH)
        .contentShape(Rectangle().inset(by: -8))
    }

    // MARK: - Mini Lyric Track Strip (Tap any pill to jump & edit that line)

    private var miniLyricStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(lines) { line in
                        let isSel = (selectedLineID == line.id)
                        let hasOv = (project.lineOverrides[line.id]?.isEmpty == false)
                        let inTrim = !project.useTrim || (line.time + project.lyricTimeOffset >= effectiveRange.start - 0.5 && line.time + project.lyricTimeOffset <= effectiveRange.end + 0.5)
                        Button {
                            HapticTap.selection()
                            onSelectLine(line)
                        } label: {
                            HStack(spacing: 3) {
                                if hasOv {
                                    Circle().fill(goldAccent).frame(width: 5, height: 5)
                                }
                                Text(line.text)
                                    .font(.system(size: 10, weight: isSel ? .bold : .regular))
                                    .lineLimit(1)
                                    .frame(maxWidth: 112, alignment: .leading)
                            }
                            .foregroundStyle(.white.opacity(inTrim ? 0.95 : 0.35))
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(
                                isSel ? tealFill : Color.white.opacity(inTrim ? 0.11 : 0.04),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }
                }
            }
            .frame(height: 26)
            .onChange(of: selectedLineID) { _, newID in
                if let newID {
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
    }

    private func fmt(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let s = Int(sec)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
