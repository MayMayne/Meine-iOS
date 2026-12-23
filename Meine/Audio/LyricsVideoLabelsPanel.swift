import PhotosUI
import SwiftUI
import UIKit

// MARK: - Tab: Lyrics-Video Stickers, Text Label Background & Watermark (v5.63)

struct LyricsVideoLabelsPanel: View {
    @Binding var project: LyricsVideoProject
    @Binding var selectedOverlayID: UUID?
    let tealFill: Color
    var currentTime: Double = 0
    var onSelectOverlayCanvas: () -> Void = {}

    private enum SubTab: String, CaseIterable, Identifiable {
        case stickers
        case textBG
        case watermark

        var id: String { rawValue }
        var title: String {
            switch self {
            case .stickers: return "Nhãn dán"
            case .textBG: return "Nền chữ"
            case .watermark: return "Watermark"
            }
        }
    }

    private enum StickerFilter: Hashable, Identifiable {
        case category(LyricsVideoStickerCategory)
        case textTags
        case emojis

        var id: String {
            switch self {
            case .category(let c): return "cat_\(c.rawValue)"
            case .textTags: return "textTags"
            case .emojis: return "emojis"
            }
        }

        var title: String {
            switch self {
            case .category(let c): return c.title
            case .textTags: return "Chữ mẫu"
            case .emojis: return "Emoji"
            }
        }
    }

    @State private var subTab: SubTab = .stickers
    @State private var filter: StickerFilter = .category(.popular)
    @State private var stickerPhotoItem: CompatPhotosPickerItem? = nil

    private let allFilters: [StickerFilter] = [
        .category(.popular),
        .category(.doodle),
        .category(.music),
        .category(.camera),
        .category(.aesthetic),
        .category(.tags),
        .textTags,
        .emojis
    ]

    private let textTagTemplates: [(label: String, sub: String?, preset: LyricsVideoBadgePreset, bg: String, fg: String, border: String)] = [
        ("VIETSUB", "LYRICS", .vietsubStamp, "#18181B", "#FDE047", "#FDE047"),
        ("OFFICIAL LYRICS", nil, .pill, "#0F172A", "#FFFFFF", "#38BDF8"),
        ("REC", nil, .liveDot, "#18181B", "#FFFFFF", "#EF4444"),
        ("NOW PLAYING", nil, .nowPlaying, "#111827", "#FFFFFF", "#22D3EE"),
        ("SLOWED + REVERB", nil, .neonTag, "#1E1B4B", "#E9D5FF", "#A855F7"),
        ("SPED UP", nil, .ribbon, "#BE123C", "#FFFFFF", "#FDA4AF"),
        ("LO-FI CHILL", nil, .glassChip, "#0F172A", "#FFFFFF", "#94A3B8"),
        ("ACOUSTIC", nil, .tape, "#FDE68A", "#1C1917", "#1C1917"),
        ("SAD VIBES", nil, .outlineBox, "#000000", "#CBD5E1", "#94A3B8"),
        ("CHORUS", nil, .tagSticker, "#0E7490", "#FFFFFF", "#67E8F9"),
        ("PART 1", nil, .pill, "#18181B", "#F8FAFC", "#64748B"),
        ("POV:", nil, .tape, "#FFFFFF", "#111827", "#111827"),
        ("SUB BY @", nil, .verified, "#0F172A", "#FFFFFF", "#38BDF8"),
        ("FULL AUDIO", nil, .outlineBox, "#000000", "#FFFFFF", "#FFFFFF"),
        ("NIGHTCORE", nil, .neonTag, "#3B0764", "#F5D0FE", "#E879F9"),
        ("OUTRO", nil, .dateStamp, "#000000", "#FB923C", "#FB923C")
    ]

    private let stickerEmojis = [
        "✨", "🦋", "🌙", "🌸", "💫", "❤️‍🔥", "🫧", "🎀",
        "🥀", "🎧", "🎵", "☁️", "⭐️", "🔥", "💌", "🕊️",
        "🧸", "🌷", "⚡️", "💿", "🎬", "❄️", "🌈", "🤍"
    ]

    private var selectedOverlayIndex: Int? {
        guard let id = selectedOverlayID else { return nil }
        return project.overlays.firstIndex(where: { $0.id == id })
    }

    private var filteredStickers: [LyricsVideoStickerArt] {
        switch filter {
        case .category(.popular):
            return LyricsVideoStickerArt.allCases.filter(\.isPopular)
        case .category(let cat):
            return LyricsVideoStickerArt.allCases.filter { $0.category == cat }
        default:
            return []
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            subTabBar
            switch subTab {
            case .stickers:
                stickersSection
            case .textBG:
                textLabelSection
            case .watermark:
                watermarkSection
            }
        }
        .compatOnChange(of: stickerPhotoItem) { _, newItem in
            guard let newItem else { return }
            importStickerImage(from: newItem)
            stickerPhotoItem = nil
        }
    }

    private var subTabBar: some View {
        HStack(spacing: 6) {
            ForEach(SubTab.allCases) { tab in
                let sel = (subTab == tab)
                let countBadge = (tab == .stickers && !project.overlays.isEmpty) ? " (\(project.overlays.count))" : ""
                Button {
                    HapticTap.selection()
                    subTab = tab
                } label: {
                    Text(tab.title + countBadge)
                        .font(.caption.weight(sel ? .bold : .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(sel ? tealFill : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 1. Illustrated Stickers, Combos & Custom PNG

    private var stickersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !project.overlays.isEmpty {
                activeOverlaysStrip
            }

            if let selID = selectedOverlayID,
               let idx = project.overlays.firstIndex(where: { $0.id == selID }),
               project.overlays.indices.contains(idx) {
                let fallbackItem = project.overlays[idx]
                let safeItemBinding = Binding<LyricsVideoOverlayItem>(
                    get: {
                        if let liveIdx = project.overlays.firstIndex(where: { $0.id == selID }),
                           project.overlays.indices.contains(liveIdx) {
                            return project.overlays[liveIdx]
                        }
                        return fallbackItem
                    },
                    set: { newValue in
                        if let liveIdx = project.overlays.firstIndex(where: { $0.id == selID }),
                           project.overlays.indices.contains(liveIdx) {
                            project.overlays[liveIdx] = newValue
                        }
                    }
                )
                LyricsVideoOverlayItemEditor(
                    item: safeItemBinding,
                    tealFill: tealFill,
                    currentTime: currentTime
                )
                .id(selID)
            }

            // 1-tap curated combos + import PNG / custom text badge
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    CompatPhotosPicker(selection: $stickerPhotoItem, matching: .images) {
                        Label("Ảnh PNG", systemImage: "photo.badge.plus")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(tealFill, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticTap.medium()
                        addOverlay(makeStaggeredOverlay(kind: .textBadge(text: "LYRICS", subtitle: nil, style: .pill)))
                    } label: {
                        Label("Nhãn chữ", systemImage: "plus")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(Color.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    ForEach(LyricsVideoStickerPack.all) { pack in
                        Button {
                            HapticTap.medium()
                            applyStickerPack(pack)
                        } label: {
                            HStack(spacing: 5) {
                                if let thumb = LyricsVideoStickersRenderer.thumbnail(for: pack.icon, size: 22) {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 20, height: 20)
                                }
                                Text("Bộ \(pack.name)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 32)
                            .background(Color.white.opacity(0.09), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Category filter pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(allFilters) { f in
                        let sel = (filter == f)
                        Button {
                            HapticTap.selection()
                            filter = f
                        } label: {
                            Text(f.title)
                                .font(.caption2.weight(sel ? .bold : .medium))
                                .foregroundStyle(sel ? .white : .white.opacity(0.72))
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(sel ? tealFill.opacity(0.9) : Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Content grid
            switch filter {
            case .category:
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(filteredStickers) { art in
                        Button {
                            HapticTap.selection()
                            var item = makeStaggeredOverlay(kind: .sticker(art))
                            item.animation = art.defaultAnimation
                            addOverlay(item)
                        } label: {
                            VStack(spacing: 4) {
                                if let thumb = LyricsVideoStickersRenderer.thumbnail(for: art, size: 72) {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(height: 44)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.title3)
                                        .foregroundStyle(.white.opacity(0.7))
                                        .frame(height: 44)
                                }
                                Text(art.title)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.78))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

            case .textTags:
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                    spacing: 6
                ) {
                    ForEach(textTagTemplates, id: \.label) { chip in
                        Button {
                            HapticTap.selection()
                            var item = makeStaggeredOverlay(kind: .textBadge(text: chip.label, subtitle: chip.sub, style: chip.preset))
                            item.bgColor = LyricsVideoRGBA(hex: chip.bg, alpha: 0.88)
                            item.fgColor = LyricsVideoRGBA(hex: chip.fg)
                            item.borderColor = LyricsVideoRGBA(hex: chip.border)
                            addOverlay(item)
                        } label: {
                            Text(chip.label == "REC" ? "● REC" : chip.label)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(LyricsVideoRGBA(hex: chip.fg).swiftUIColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(LyricsVideoRGBA(hex: chip.bg, alpha: 0.82).swiftUIColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(LyricsVideoRGBA(hex: chip.border, alpha: 0.7).swiftUIColor, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

            case .emojis:
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6),
                    spacing: 6
                ) {
                    ForEach(stickerEmojis, id: \.self) { em in
                        Button {
                            HapticTap.selection()
                            addOverlay(makeStaggeredOverlay(kind: .emoji(em)))
                        } label: {
                            Text(em)
                                .font(.title2)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var activeOverlaysStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(project.overlays) { item in
                    let sel = (selectedOverlayID == item.id)
                    HStack(spacing: 3) {
                        Button {
                            HapticTap.selection()
                            selectedOverlayID = item.id
                            onSelectOverlayCanvas()
                        } label: {
                            Text(overlaySummary(item))
                                .font(.caption2.weight(sel ? .bold : .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.leading, 9)
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticTap.light()
                            var copy = item
                            copy.id = UUID()
                            copy.x = min(0.44, item.x + 0.06)
                            copy.y = min(0.44, item.y + 0.06)
                            copy.zIndex = nextZIndex
                            addOverlay(copy)
                        } label: {
                            Image(systemName: "plus.square.on.square")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 20, height: 28)
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticTap.light()
                            project.overlays.removeAll { $0.id == item.id }
                            if selectedOverlayID == item.id {
                                selectedOverlayID = project.overlays.last?.id
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.8))
                                .frame(width: 22, height: 28)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(height: 30)
                    .background(sel ? tealFill : Color.white.opacity(0.10), in: Capsule())
                }

                if project.overlays.count >= 2 {
                    Button {
                        HapticTap.light()
                        project.overlays.removeAll()
                        selectedOverlayID = nil
                    } label: {
                        Text("Xoá hết")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red.opacity(0.9))
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(Color.red.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 2. Text Label Background

    private var textLabelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                spacing: 6
            ) {
                ForEach(LyricsVideoTextLabelShape.allCases) { shape in
                    let sel = (project.textLabel.shape == shape)
                    Button {
                        HapticTap.selection()
                        project.textLabel.shape = shape
                        if shape == .neonFrame && project.textLabel.borderWidth < 1.5 {
                            project.textLabel.borderWidth = 2.0
                            project.textLabel.borderColor = LyricsVideoRGBA(hex: "#22D3EE")
                        } else if shape == .highlighter {
                            project.textLabel.fillColor = LyricsVideoRGBA(hex: "#FDE047")
                            project.textLabel.opacity = 0.85
                        } else if shape == .brutalistOffset && project.textLabel.borderWidth < 1.5 {
                            project.textLabel.borderWidth = 2.0
                        }
                    } label: {
                        Text(shape.title)
                            .font(.system(size: 10, weight: sel ? .bold : .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(sel ? tealFill : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if project.textLabel.shape != .none {
                Toggle("Theo từng từ", isOn: $project.textLabel.perWord)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .tint(tealFill)

                labelSlider("Độ mờ", value: $project.textLabel.opacity, range: 0.1...1.0, text: "\(Int(project.textLabel.opacity * 100))%")
                labelSlider("Bo góc", value: $project.textLabel.cornerRadius, range: 0...40, text: "\(Int(project.textLabel.cornerRadius))")
                labelSlider("Đệm ngang", value: $project.textLabel.paddingX, range: 4...48, text: "\(Int(project.textLabel.paddingX))")
                labelSlider("Đệm dọc", value: $project.textLabel.paddingY, range: 2...32, text: "\(Int(project.textLabel.paddingY))")
                labelSlider("Viền", value: $project.textLabel.borderWidth, range: 0...6, text: String(format: "%.1f", project.textLabel.borderWidth))

                HStack(spacing: 12) {
                    ColorPicker("Màu nền", selection: Binding(
                        get: { project.textLabel.fillColor.swiftUIColor },
                        set: { project.textLabel.fillColor = LyricsVideoRGBA(color: $0) }
                    ), supportsOpacity: false)
                    .font(.caption)
                    .foregroundStyle(.white)

                    ColorPicker("Màu viền", selection: Binding(
                        get: { project.textLabel.borderColor.swiftUIColor },
                        set: { project.textLabel.borderColor = LyricsVideoRGBA(color: $0) }
                    ), supportsOpacity: true)
                    .font(.caption)
                    .foregroundStyle(.white)
                }

                Toggle("Đổ bóng", isOn: $project.textLabel.shadowEnabled)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .tint(tealFill)
            }
        }
    }

    // MARK: - 3. Watermark

    private var watermarkSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoWatermarkPosition.allCases) { pos in
                        let sel = (project.watermarkPosition == pos)
                        Button {
                            HapticTap.selection()
                            project.watermarkPosition = pos
                        } label: {
                            Text(pos.title)
                                .font(.caption.weight(sel ? .bold : .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                                .background(sel ? tealFill : Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if project.watermarkPosition != .off {
                TextField("@ten_kenh", text: $project.watermarkText)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    // MARK: - Helpers

    private var nextZIndex: Int {
        (project.overlays.map(\.zIndex).max() ?? 0) + 1
    }

    private func makeStaggeredOverlay(kind: LyricsVideoOverlayKind) -> LyricsVideoOverlayItem {
        let slots: [(Double, Double)] = [
            (-0.26, -0.34), (0.26, -0.34), (-0.26, 0.32), (0.26, 0.32), (0.0, -0.36), (0.0, 0.34)
        ]
        let slot = slots[project.overlays.count % slots.count]
        return LyricsVideoOverlayItem(kind: kind, x: slot.0, y: slot.1, zIndex: nextZIndex)
    }

    private func addOverlay(_ item: LyricsVideoOverlayItem) {
        project.overlays.append(item)
        selectedOverlayID = item.id
        onSelectOverlayCanvas()
    }

    private func applyStickerPack(_ pack: LyricsVideoStickerPack) {
        var lastID: UUID?
        var z = nextZIndex
        for spec in pack.items {
            var item = LyricsVideoOverlayItem(
                kind: .sticker(spec.art),
                x: spec.x,
                y: spec.y,
                scale: spec.scale,
                rotationDeg: spec.rot,
                zIndex: z
            )
            item.animation = spec.art.defaultAnimation
            project.overlays.append(item)
            lastID = item.id
            z += 1
        }
        if let lastID {
            selectedOverlayID = lastID
            onSelectOverlayCanvas()
        }
    }

    private func importStickerImage(from pickerItem: CompatPhotosPickerItem) {
        Task {
            guard let data = try? await pickerItem.loadTransferable(type: Data.self),
                  !data.isEmpty else { return }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meine_lvs_picks", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let isPNG = data.count >= 8 && data.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47])
            let ext = isPNG ? "png" : "jpg"
            let dest = dir.appendingPathComponent("stk_\(UUID().uuidString).\(ext)")
            try? data.write(to: dest, options: .atomic)
            await MainActor.run {
                var item = makeStaggeredOverlay(kind: .customImage(path: dest.path))
                // PNG stays borderless by default; opaque photos get a crisp white sticker cutout border
                item.borderColor = LyricsVideoRGBA(r: 1, g: 1, b: 1, a: isPNG ? 0.0 : 0.96)
                addOverlay(item)
                HapticTap.medium()
            }
        }
    }

    private func overlaySummary(_ item: LyricsVideoOverlayItem) -> String {
        switch item.kind {
        case .emoji(let s): return s
        case .symbol(let s): return s
        case .textBadge(let text, _, _): return text.isEmpty ? "Nhãn" : text
        case .sticker(let art): return art.title
        case .customImage: return "Ảnh PNG"
        }
    }

    private func labelSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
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

// MARK: - Selected Overlay Item Editor

private struct LyricsVideoOverlayItemEditor: View {
    @Binding var item: LyricsVideoOverlayItem
    let tealFill: Color
    let currentTime: Double

    private let symbolChoices = [
        "music.note", "heart.fill", "star.fill", "sparkles",
        "flame.fill", "headphones", "moon.stars.fill", "bolt.fill",
        "crown.fill", "record.circle.fill", "waveform", "checkmark.seal.fill"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            kindSpecificControls
            animationPicker
            transformSliders
            timingControls
            colorControls
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var kindSpecificControls: some View {
        switch item.kind {
        case .emoji(let current):
            TextField("Emoji", text: Binding(
                get: { current },
                set: { item.kind = .emoji($0) }
            ))
            .font(.caption)
            .foregroundStyle(.white)
            .padding(8)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))

        case .symbol(let current):
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(symbolChoices, id: \.self) { sym in
                        let sel = (current == sym)
                        Button {
                            HapticTap.selection()
                            item.kind = .symbol(sym)
                        } label: {
                            Image(systemName: sym)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(sel ? tealFill : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

        case .textBadge(let text, let subtitle, let preset):
            HStack(spacing: 6) {
                TextField("Nội dung", text: Binding(
                    get: { text },
                    set: { item.kind = .textBadge(text: $0, subtitle: subtitle, style: preset) }
                ))
                .font(.caption)
                .foregroundStyle(.white)
                .padding(8)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))

                TextField("Dòng phụ", text: Binding(
                    get: { subtitle ?? "" },
                    set: { item.kind = .textBadge(text: text, subtitle: $0.isEmpty ? nil : $0, style: preset) }
                ))
                .font(.caption)
                .foregroundStyle(.white)
                .padding(8)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LyricsVideoBadgePreset.allCases) { p in
                        let sel = (preset == p)
                        Button {
                            HapticTap.selection()
                            item.kind = .textBadge(text: text, subtitle: subtitle, style: p)
                        } label: {
                            Text(p.title)
                                .font(.caption2.weight(sel ? .bold : .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(sel ? tealFill : Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

        case .sticker:
            EmptyView()

        case .customImage:
            Toggle("Viền trắng sticker", isOn: Binding(
                get: { item.borderColor.a > 0.55 },
                set: { item.borderColor = LyricsVideoRGBA(r: 1, g: 1, b: 1, a: $0 ? 0.96 : 0.0) }
            ))
            .font(.caption)
            .foregroundStyle(.white)
            .tint(tealFill)
        }
    }

    private var animationPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(LyricsVideoOverlayAnimation.allCases) { anim in
                    let sel = (item.animation == anim)
                    Button {
                        HapticTap.selection()
                        item.animation = anim
                    } label: {
                        Text(anim.title)
                            .font(.caption2.weight(sel ? .bold : .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(sel ? tealFill : Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var transformSliders: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Cỡ & xoay").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.68))
                Spacer()
                Button("Đặt giữa") {
                    HapticTap.light()
                    item.x = 0
                    item.y = 0
                    item.rotationDeg = 0
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.cyan)
                .buttonStyle(.plain)
            }
            sliderRow("Cỡ", value: $item.scale, range: 0.30...3.0, text: String(format: "%.2f×", item.scale))
            sliderRow("Xoay", value: $item.rotationDeg, range: -180...180, text: "\(Int(item.rotationDeg.rounded()))°")
            sliderRow("Độ mờ", value: $item.opacity, range: 0.1...1.0, text: "\(Int(item.opacity * 100))%")
        }
    }

    private var timingControls: some View {
        HStack(spacing: 6) {
            let hasRange = item.startTime != nil || item.endTime != nil
            Button(hasRange ? "Hiện cả video" : "Từ \(fmtSec(currentTime))") {
                HapticTap.light()
                if hasRange {
                    item.startTime = nil
                    item.endTime = nil
                } else {
                    item.startTime = max(0, currentTime)
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(Color.white.opacity(0.10), in: Capsule())
            .buttonStyle(.plain)

            if item.startTime != nil {
                Button(item.endTime == nil ? "Đến \(fmtSec(currentTime))" : "Hết \(fmtSec(item.endTime ?? 0))") {
                    HapticTap.light()
                    item.endTime = max((item.startTime ?? 0) + 0.5, currentTime)
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(tealFill.opacity(0.75), in: Capsule())
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var colorControls: some View {
        switch item.kind {
        case .emoji, .customImage:
            EmptyView()
        case .symbol:
            ColorPicker("Màu biểu tượng", selection: Binding(
                get: { item.fgColor.swiftUIColor },
                set: { item.fgColor = LyricsVideoRGBA(color: $0) }
            ), supportsOpacity: true)
            .font(.caption)
            .foregroundStyle(.white)
        case .sticker(let art):
            if [.sparkleCluster, .shootingStar, .butterfly, .musicNotes, .spotifyCode, .miniPlayerBar].contains(art) {
                ColorPicker("Màu nhấn", selection: Binding(
                    get: { item.fgColor.swiftUIColor },
                    set: { item.fgColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: false)
                .font(.caption)
                .foregroundStyle(.white)
            }
        case .textBadge:
            HStack(spacing: 10) {
                ColorPicker("Nền", selection: Binding(
                    get: { item.bgColor.swiftUIColor },
                    set: { item.bgColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: true)
                .font(.caption2)
                .foregroundStyle(.white)

                ColorPicker("Chữ", selection: Binding(
                    get: { item.fgColor.swiftUIColor },
                    set: { item.fgColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: false)
                .font(.caption2)
                .foregroundStyle(.white)

                ColorPicker("Viền", selection: Binding(
                    get: { item.borderColor.swiftUIColor },
                    set: { item.borderColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: true)
                .font(.caption2)
                .foregroundStyle(.white)
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.caption2).foregroundStyle(.white.opacity(0.78))
                Spacer()
                Text(text).font(.caption2.weight(.semibold)).foregroundStyle(.white).monospacedDigit()
            }
            Slider(value: value, in: range).tint(tealFill)
        }
    }

    private func fmtSec(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded(.down)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
