import SwiftUI

// MARK: - Tab: Text Labels, Floating Badges/Stickers & Watermark (v5.62)

struct LyricsVideoLabelsPanel: View {
    @Binding var project: LyricsVideoProject
    @Binding var selectedOverlayID: UUID?
    let tealFill: Color

    private let quickBadges: [(label: String, preset: LyricsVideoBadgePreset, bg: String, fg: String, border: String)] = [
        ("REC", .liveDot, "#18181B", "#FFFFFF", "#EF4444"),
        ("LYRICS", .pill, "#0F172A", "#FFFFFF", "#38BDF8"),
        ("VIETSUB", .vietsubStamp, "#1C1917", "#FDE047", "#FDE047"),
        ("HD", .outlineBox, "#000000", "#FFFFFF", "#FFFFFF"),
        ("NOW PLAYING", .nowPlaying, "#111827", "#FFFFFF", "#22D3EE"),
        ("2026", .dateStamp, "#000000", "#FB923C", "#FB923C"),
        ("SIDE A", .tape, "#FDE68A", "#1C1917", "#1C1917")
    ]
    private let quickEmojis = ["✨", "🔥", "🦋", "🌙", "❤️‍🔥", "💫"]

    private var selectedOverlayIndex: Int? {
        guard let id = selectedOverlayID else { return nil }
        return project.overlays.firstIndex(where: { $0.id == id })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            textLabelSection
            floatingOverlaysSection
            watermarkSection
        }
    }

    // MARK: - 1. Text Label Background

    private var textLabelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nhãn nền chữ")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))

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

    // MARK: - 2. Floating Badges & Stickers

    private var floatingOverlaysSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nhãn & Sticker nổi")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    addButton("+ Nhãn chữ", symbol: "tag.fill") {
                        addOverlay(LyricsVideoOverlayItem(
                            kind: .textBadge(text: "LYRICS", subtitle: nil, style: .pill),
                            zIndex: nextZIndex
                        ))
                    }
                    addButton("+ Sticker", symbol: "face.smiling.fill") {
                        addOverlay(LyricsVideoOverlayItem(
                            kind: .emoji("✨"),
                            zIndex: nextZIndex
                        ))
                    }
                    addButton("+ Biểu tượng", symbol: "star.fill") {
                        addOverlay(LyricsVideoOverlayItem(
                            kind: .symbol("music.note"),
                            zIndex: nextZIndex
                        ))
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickBadges, id: \.label) { chip in
                        Button {
                            HapticTap.selection()
                            var item = LyricsVideoOverlayItem(
                                kind: .textBadge(text: chip.label == "REC" ? "REC" : chip.label, subtitle: nil, style: chip.preset),
                                zIndex: nextZIndex
                            )
                            item.bgColor = LyricsVideoRGBA(hex: chip.bg, alpha: 0.88)
                            item.fgColor = LyricsVideoRGBA(hex: chip.fg)
                            item.borderColor = LyricsVideoRGBA(hex: chip.border)
                            addOverlay(item)
                        } label: {
                            Text(chip.label == "REC" ? "REC ●" : chip.label)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(quickEmojis, id: \.self) { em in
                        Button {
                            HapticTap.selection()
                            addOverlay(LyricsVideoOverlayItem(kind: .emoji(em), zIndex: nextZIndex))
                        } label: {
                            Text(em)
                                .font(.subheadline)
                                .frame(width: 32, height: 30)
                                .background(Color.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !project.overlays.isEmpty {
                activeOverlaysStrip
            }

            if let idx = selectedOverlayIndex {
                LyricsVideoOverlayItemEditor(
                    item: $project.overlays[idx],
                    tealFill: tealFill
                )
            }
        }
    }

    private var activeOverlaysStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(project.overlays) { item in
                    let sel = (selectedOverlayID == item.id)
                    HStack(spacing: 4) {
                        Button {
                            HapticTap.selection()
                            selectedOverlayID = item.id
                        } label: {
                            Text(overlaySummary(item))
                                .font(.caption2.weight(sel ? .bold : .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.leading, 8)
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticTap.light()
                            var copy = item
                            copy.id = UUID()
                            copy.x = min(0.45, item.x + 0.05)
                            copy.y = min(0.45, item.y + 0.05)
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
            }
        }
    }

    // MARK: - 3. Watermark

    private var watermarkSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Watermark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))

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

    private func addOverlay(_ item: LyricsVideoOverlayItem) {
        project.overlays.append(item)
        selectedOverlayID = item.id
    }

    private func overlaySummary(_ item: LyricsVideoOverlayItem) -> String {
        switch item.kind {
        case .emoji(let s): return s
        case .symbol(let s): return s
        case .textBadge(let text, _, _): return text.isEmpty ? "Nhãn" : text
        }
    }

    private func addButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.medium()
            action()
        } label: {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(tealFill, in: Capsule())
        }
        .buttonStyle(.plain)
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
            colorControls
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var kindSpecificControls: some View {
        switch item.kind {
        case .emoji(let current):
            TextField("Sticker / Emoji", text: Binding(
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
                Text("Vị trí & xoay").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.68))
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
            sliderRow("Cỡ", value: $item.scale, range: 0.35...2.8, text: String(format: "%.2f×", item.scale))
            sliderRow("Xoay", value: $item.rotationDeg, range: -180...180, text: "\(Int(item.rotationDeg.rounded()))°")
            sliderRow("Độ mờ", value: $item.opacity, range: 0.1...1.0, text: "\(Int(item.opacity * 100))%")
        }
    }

    @ViewBuilder
    private var colorControls: some View {
        switch item.kind {
        case .emoji:
            EmptyView()
        case .symbol:
            ColorPicker("Màu chữ", selection: Binding(
                get: { item.fgColor.swiftUIColor },
                set: { item.fgColor = LyricsVideoRGBA(color: $0) }
            ), supportsOpacity: true)
            .font(.caption)
            .foregroundStyle(.white)
        case .textBadge:
            HStack(spacing: 10) {
                ColorPicker("Màu nền", selection: Binding(
                    get: { item.bgColor.swiftUIColor },
                    set: { item.bgColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: true)
                .font(.caption2)
                .foregroundStyle(.white)

                ColorPicker("Màu chữ", selection: Binding(
                    get: { item.fgColor.swiftUIColor },
                    set: { item.fgColor = LyricsVideoRGBA(color: $0) }
                ), supportsOpacity: false)
                .font(.caption2)
                .foregroundStyle(.white)

                ColorPicker("Màu viền", selection: Binding(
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
}
