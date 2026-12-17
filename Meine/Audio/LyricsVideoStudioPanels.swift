import SwiftUI
import UIKit

// MARK: - Tab 1: 18 Curated MV Templates & Auto-Rotate Panel

struct LyricsVideoTemplatesPanel: View {
    @Binding var project: LyricsVideoProject
    @State private var filter: LyricsVideoTemplateFilter = .all
    let tealFill: Color

    private var filteredTemplates: [LyricsVideoTemplate] {
        switch filter {
        case .all: return LyricsVideoTemplate.all
        case .fullMV: return LyricsVideoTemplate.all.filter { !$0.isShort }
        case .shortMV: return LyricsVideoTemplate.all.filter { $0.isShort }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $project.autoRotateStylePerLine) {
                    Text("Đổi font mỗi câu")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .tint(tealFill)
                .padding(12)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            HStack(spacing: 8) {
                ForEach(LyricsVideoTemplateFilter.allCases) { f in
                    let sel = (filter == f)
                    Button {
                        HapticTap.selection()
                        filter = f
                    } label: {
                        Text(f.title)
                            .font(.caption.weight(sel ? .bold : .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(sel ? tealFill : Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("\(filteredTemplates.count) mẫu")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .monospacedDigit()
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(filteredTemplates) { tpl in
                    templateCard(tpl)
                }
            }
        }
    }

    @ViewBuilder
    private func templateCard(_ tpl: LyricsVideoTemplate) -> some View {
        let isSel = (project.activeTemplateID == tpl.id)
        let bg = LyricsVideoRGBA(hex: tpl.previewBGHex).swiftUIColor
        let acc = LyricsVideoRGBA(hex: tpl.previewAccentHex).swiftUIColor
        let fg = LyricsVideoRGBA(hex: tpl.previewTextHex).swiftUIColor
        let sampleUI = CustomFontManager.resolvedStudioUIFont(choice: tpl.previewFontChoice, size: 15, weight: 800)

        Button {
            HapticTap.medium()
            project.applyTemplate(tpl)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [bg, bg.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 60)
                        .overlay(alignment: .center) {
                            Text(tpl.name)
                                .font(Font(sampleUI))
                                .foregroundStyle(fg)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(.horizontal, 8)
                                .shadow(color: acc.opacity(0.7), radius: 6)
                        }
                    HStack(spacing: 4) {
                        Text(tpl.code)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.55), in: Capsule())
                        Text(tpl.aspectLabel)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(acc.opacity(0.42), in: Capsule())
                    }
                    .padding(6)
                }

                Text(tpl.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
            .padding(8)
            .background(isSel ? tealFill.opacity(0.28) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSel ? tealFill : Color.white.opacity(0.12), lineWidth: isSel ? 1.8 : 0.7)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Keyword Highlight & Selected-Line Word Picker Panel

struct LyricsVideoKeywordControlsPanel: View {
    @Binding var project: LyricsVideoProject
    let selectedLine: LyricLine?
    let tealFill: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nhấn từ khoá")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoKeywordMode.allCases) { mode in
                        let sel = (project.keywordMode == mode)
                        Button {
                            HapticTap.selection()
                            project.keywordMode = mode
                        } label: {
                            Text(mode.title)
                                .font(.caption.weight(sel ? .bold : .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .background(sel ? tealFill : Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if project.keywordMode == .customList {
                TextField("Từ khoá (cách bằng dấu phẩy)", text: $project.keywordCustomWords)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if let line = selectedLine {
                selectedLineWordChips(line: line)
            }

            HStack(spacing: 12) {
                ColorPicker("Màu từ khoá", selection: Binding(
                    get: { project.keywordColor.swiftUIColor },
                    set: { project.keywordColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: false)
                .font(.caption)
                .foregroundStyle(.white)

                ColorPicker("Phát sáng", selection: Binding(
                    get: { project.keywordGlowColor.swiftUIColor },
                    set: { project.keywordGlowColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: true)
                .font(.caption)
                .foregroundStyle(.white)
            }

            VStack(spacing: 2) {
                HStack {
                    Text("Tỉ lệ cỡ từ khoá").font(.caption).foregroundStyle(.white.opacity(0.78))
                    Spacer()
                    Text(String(format: "×%.2f", project.keywordScale)).font(.caption.weight(.semibold)).foregroundStyle(.white).monospacedDigit()
                }
                Slider(value: $project.keywordScale, in: 0.9...1.8).tint(tealFill)
            }
        }
    }

    @ViewBuilder
    private func selectedLineWordChips(line: LyricLine) -> some View {
        let words = line.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let currentSet = project.lineOverrides[line.id]?.keywordWordIndices ?? []
        if !words.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Chọn từ cần nhấn:")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.62))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(words.enumerated()), id: \.offset) { idx, word in
                            let on = currentSet.contains(idx)
                            Button {
                                HapticTap.selection()
                                var ov = project.lineOverrides[line.id] ?? LyricsVideoLineOverride()
                                if on {
                                    ov.keywordWordIndices.remove(idx)
                                } else {
                                    ov.keywordWordIndices.insert(idx)
                                }
                                project.lineOverrides[line.id] = ov.isEmpty ? nil : ov
                            } label: {
                                Text(word)
                                    .font(.caption.weight(on ? .bold : .medium))
                                    .foregroundStyle(on ? .black : .white)
                                    .padding(.horizontal, 10)
                                    .frame(height: 32)
                                    .background(on ? project.keywordColor.swiftUIColor : Color.white.opacity(0.10), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Tab 6: Export Quality, Trim, Thumbnail & YouTube/TikTok Vietsub Metadata

struct LyricsVideoYouTubeExportPanel: View {
    @Binding var project: LyricsVideoProject
    let songTitle: String
    let artist: String
    let lines: [LyricLine]
    let trackDuration: Double
    let currentPreviewTime: Double
    let tealFill: Color
    let onSaveThumbnail: () -> Void
    let thumbnailStatus: String?

    @State private var formula: VietsubTitleFormula = .vietsubFirst
    @State private var channelHandle: String = "meine"
    @State private var feelingNote: String = ""
    @State private var hookLine: String = ""
    @State private var includeTikTokHook: Bool = true
    @State private var copiedField: String? = nil

    private var generated: VietsubYouTubeMetadata {
        VietsubYouTubeMetadataGenerator.generate(
            songTitle: songTitle,
            artist: artist,
            formula: formula,
            channelHandle: channelHandle,
            feelingNote: feelingNote,
            hookLine: hookLine,
            includeTikTokHook: includeTikTokHook,
            lyrics: lines
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            qualityAndTrimSection
            thumbnailSection
            youtubeMetadataSection
        }
    }

    private var qualityAndTrimSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chất lượng & FPS")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chipButton("Nhanh 720p", selected: project.resolution == .hd720 && project.fps == 30) {
                        project.resolution = .hd720
                        project.fps = 30
                    }
                    chipButton("Chuẩn 1080p", selected: project.resolution == .fhd1080 && project.fps == 30) {
                        project.resolution = .fhd1080
                        project.fps = 30
                    }
                    chipButton("Nét 60fps", selected: project.resolution == .fhd1080 && project.fps == 60) {
                        project.resolution = .fhd1080
                        project.fps = 60
                    }
                }
            }

            HStack(spacing: 8) {
                ForEach(LyricsVideoResolution.allCases) { res in
                    chipButton(res.title, selected: project.resolution == res) {
                        project.resolution = res
                    }
                }
            }
            HStack(spacing: 8) {
                ForEach([Int32(24), Int32(30), Int32(60)], id: \.self) { rate in
                    chipButton("\(rate) fps", selected: project.fps == rate) {
                        project.fps = rate
                    }
                }
            }

            HStack(spacing: 8) {
                Text("Bộ mã hoá")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.68))
                Spacer()
                ForEach(LyricsVideoCodec.allCases) { codec in
                    chipButton(codec.title, selected: project.codec == codec) {
                        project.codec = codec
                    }
                }
            }

            Toggle("Chỉ xuất một đoạn", isOn: $project.useTrim)
                .font(.subheadline)
                .foregroundStyle(.white)
                .tint(tealFill)

            if project.useTrim {
                let r = project.effectiveClipRange(trackDuration: trackDuration)
                HStack(spacing: 8) {
                    ForEach([15.0, 30.0, 60.0], id: \.self) { len in
                        chipButton("\(Int(len))s", selected: abs((r.end - r.start) - len) < 0.8) {
                            project.trimStart = min(currentPreviewTime, max(0, trackDuration - 2))
                            project.trimEnd = min(trackDuration, project.trimStart + len)
                        }
                    }
                }
                HStack(spacing: 8) {
                    chipButton("Đặt đầu (\(fmt(r.start)))", selected: false) {
                        project.trimStart = min(currentPreviewTime, max(0, trackDuration - 2))
                        if let e = project.trimEnd, e <= project.trimStart + 1 {
                            project.trimEnd = min(trackDuration, project.trimStart + 15)
                        }
                    }
                    chipButton("Đặt cuối (\(fmt(r.end)))", selected: false) {
                        project.trimEnd = max(currentPreviewTime, project.trimStart + 1)
                    }
                }
                Text("Độ dài xuất: \(fmt(r.end - r.start))")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.65))
                    .monospacedDigit()
            }
        }
    }

    private var thumbnailSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ảnh bìa")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))
            Button {
                HapticTap.medium()
                onSaveThumbnail()
            } label: {
                Label(thumbnailStatus ?? "Lưu khung hình hiện tại", systemImage: "photo.badge.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var youtubeMetadataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tiêu đề · Mô tả · Tag")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(VietsubTitleFormula.allCases) { f in
                        chipButton(f.title, selected: formula == f) {
                            formula = f
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("@tên_kênh", text: $channelHandle)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                Toggle("Hook TikTok", isOn: $includeTikTokHook)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .tint(tealFill)
                    .fixedSize()
            }

            TextField("1 câu cảm nhận ngắn (tuỳ chọn)", text: $feelingNote)
                .font(.caption)
                .foregroundStyle(.white)
                .padding(8)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))

            if formula == .hookLine {
                TextField("Câu mở đầu (tuỳ chọn)", text: $hookLine)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            }

            let meta = generated
            copyableBox(label: "Tiêu đề", key: "title", content: meta.title, lineLimit: 2)
            copyableBox(label: "Mô tả (kèm lời & miễn trừ)", key: "desc", content: meta.description, lineLimit: 4)
            copyableBox(label: "Tag SEO", key: "tags", content: meta.tags, lineLimit: 3)
        }
    }

    @ViewBuilder
    private func copyableBox(label: String, key: String, content: String, lineLimit: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.68))
                Spacer()
                Button(copiedField == key ? "Đã chép ✓" : "Sao chép") {
                    UIPasteboard.general.string = content
                    HapticTap.light()
                    copiedField = key
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(copiedField == key ? .green : .cyan)
                .buttonStyle(.plain)
            }
            Text(content)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.90))
                .lineLimit(lineLimit)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func chipButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .bold : .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(selected ? tealFill : Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func fmt(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let s = Int(sec)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Dedicated Tab: Player Widget (Vinyl, CD, Cover, Polaroid, iPhone UI, Cassette, iPod)

struct LyricsVideoPlayerWidgetPanel: View {
    @Binding var project: LyricsVideoProject
    let tealFill: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Hình phát nhạc")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.68))
                Spacer()
                Toggle("", isOn: $project.showTrackInfo).labelsHidden().tint(tealFill)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(LyricsVideoTrackCardStyle.allCases) { st in
                    let sel = (project.trackCardStyle == st && (st == .none || project.showTrackInfo))
                    Button {
                        HapticTap.selection()
                        project.trackCardStyle = st
                        project.showTrackInfo = (st != .none)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: st.symbol).font(.subheadline.weight(.semibold))
                            Text(st.title).font(.system(size: 10, weight: sel ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(sel ? tealFill : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if project.showTrackInfo && project.trackCardStyle != .none {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Kích thước & vị trí hình phát").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.68))
                        Spacer()
                        Button("Đặt lại") {
                            HapticTap.light()
                            project.trackCardScale = 1.0
                            project.trackCardOffsetX = 0
                            project.trackCardOffsetY = 0
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.cyan)
                    }
                    sliderRow("Phóng to / nhỏ", value: $project.trackCardScale, range: 0.4...2.2, text: String(format: "%.2f×", project.trackCardScale))
                    sliderRow("Vị trí dọc (Y)", value: $project.trackCardOffsetY, range: -0.45...0.45, text: "\(Int(project.trackCardOffsetY * 100))%")
                    sliderRow("Vị trí ngang (X)", value: $project.trackCardOffsetX, range: -0.45...0.45, text: "\(Int(project.trackCardOffsetX * 100))%")
                }
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.white.opacity(0.78))
                Spacer()
                Text(text).font(.caption.weight(.semibold)).foregroundStyle(.white).monospacedDigit()
            }
            Slider(value: value, in: range).tint(tealFill)
        }
    }
}

// MARK: - Dedicated Tab: Music Waves (9 Styles + Scale + Offset + Thickness + Color)

struct LyricsVideoVisualizerPanel: View {
    @Binding var project: LyricsVideoProject
    let tealFill: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Sóng nhạc", isOn: $project.showVisualizer)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .tint(tealFill)

            if project.showVisualizer {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(LyricsVideoVisualizerStyle.allCases) { st in
                        let sel = (project.visualizerStyle == st)
                        Button {
                            HapticTap.selection()
                            project.visualizerStyle = st
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: st.symbol).font(.subheadline.weight(.semibold))
                                Text(st.title).font(.caption2.weight(sel ? .bold : .medium)).lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(sel ? tealFill : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Text("Kích thước & vị trí sóng").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.68))
                    Spacer()
                    Button("Đặt lại") {
                        HapticTap.light()
                        project.visualizerScale = 1.0
                        project.visualizerOffsetX = 0
                        project.visualizerOffsetY = 0
                        project.visualizerThickness = 1.0
                        project.visualizerColor = nil
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.cyan)
                }

                sliderRow("Phóng to / nhỏ", value: $project.visualizerScale, range: 0.4...2.4, text: String(format: "%.2f×", project.visualizerScale))
                sliderRow("Độ dày nét sóng", value: $project.visualizerThickness, range: 0.5...2.2, text: String(format: "%.1f×", project.visualizerThickness))
                sliderRow("Vị trí dọc (Y)", value: $project.visualizerOffsetY, range: -0.45...0.45, text: "\(Int(project.visualizerOffsetY * 100))%")
                sliderRow("Vị trí ngang (X)", value: $project.visualizerOffsetX, range: -0.45...0.45, text: "\(Int(project.visualizerOffsetX * 100))%")

                ColorPicker("Màu sóng nhạc", selection: Binding(
                    get: { (project.visualizerColor ?? project.accentColor).swiftUIColor },
                    set: { project.visualizerColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: true)
                .font(.caption)
                .foregroundStyle(.white)
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.white.opacity(0.78))
                Spacer()
                Text(text).font(.caption.weight(.semibold)).foregroundStyle(.white).monospacedDigit()
            }
            Slider(value: value, in: range).tint(tealFill)
        }
    }
}

// MARK: - Batch Sync Controls (Sync Position / Size / Font / Color / Motion across all lines)

struct LyricsVideoBatchSyncSection: View {
    @Binding var project: LyricsVideoProject
    let selectedLineID: Int?
    let tealFill: Color
    @State private var statusBanner: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $project.batchSync.autoSyncEnabled) {
                Text("Áp dụng cho cả bài")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }
            .tint(tealFill)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    syncPill("Vị trí & xoay", isOn: $project.batchSync.syncPosition)
                    syncPill("Cỡ chữ", isOn: $project.batchSync.syncFontSize)
                    syncPill("Font & kiểu", isOn: $project.batchSync.syncFontFamily)
                    syncPill("Màu sắc", isOn: $project.batchSync.syncColors)
                    syncPill("Hiệu ứng", isOn: $project.batchSync.syncMotionAndFill)
                }
            }

            HStack(spacing: 8) {
                Button {
                    HapticTap.medium()
                    project.applyBatchSync(fromLineID: selectedLineID)
                    statusBanner = "Đã đồng bộ cho tất cả câu ✓"
                } label: {
                    Label(statusBanner ?? "Áp dụng câu này → tất cả", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(tealFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                if !project.lineOverrides.isEmpty {
                    Button {
                        HapticTap.light()
                        project.clearAllLineOverrides()
                        statusBanner = "Đã xoá mọi tuỳ chỉnh riêng ✓"
                    } label: {
                        Text("Xoá riêng")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 38)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func syncPill(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            HapticTap.selection()
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 11))
                Text(title).font(.caption2.weight(isOn.wrappedValue ? .bold : .medium))
            }
            .foregroundStyle(isOn.wrappedValue ? .white : .white.opacity(0.65))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(isOn.wrappedValue ? tealFill.opacity(0.65) : Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
