import SwiftUI
import UIKit

// MARK: - Source Design Studio (100% Creative Freedom for Source Owners)

private struct CreativeSourcePreset: Identifiable {
    var id: String
    var title: String
    var symbol: String
    var accentHex: String
    var backgroundHex: String?
    var surfaceHex: String?
    var colorScheme: String
    var fontStyle: String
    var cardStyle: String
    var headerStyle: String
    var defaultLayout: String
    var layoutPreset: SourceEditorialPreset
    var gridColumns: Int
    var posterAspect: String
    var cornerRadius: Double

    static let all: [CreativeSourcePreset] = [
        CreativeSourcePreset(
            id: "cinemaOLED", title: "Rạp Phim OLED", symbol: "film.stack",
            accentHex: "#E5A93C", backgroundHex: "#08090C", surfaceHex: "#14161D",
            colorScheme: "dark", fontStyle: "cleanSans", cardStyle: "posterBleed",
            headerStyle: "heroBanner", defaultLayout: "auto", layoutPreset: .cinemaMagazine,
            gridColumns: 0, posterAspect: "auto", cornerRadius: 16
        ),
        CreativeSourcePreset(
            id: "mangaEditorial", title: "Tạp Chí Manga", symbol: "book.pages",
            accentHex: "#DB2777", backgroundHex: "#FAF8F5", surfaceHex: "#FFFFFF",
            colorScheme: "light", fontStyle: "cleanSans", cardStyle: "editorial",
            headerStyle: "magazine", defaultLayout: "auto", layoutPreset: .bookshelf3Col,
            gridColumns: 0, posterAspect: "auto", cornerRadius: 14
        ),
        CreativeSourcePreset(
            id: "novelMinimal", title: "Hiệu Sách", symbol: "text.book.closed",
            accentHex: "#2F6F6D", backgroundHex: "#F5F1E8", surfaceHex: "#FFFDF9",
            colorScheme: "light", fontStyle: "editorialSerif", cardStyle: "outlined",
            headerStyle: "minimal", defaultLayout: "auto", layoutPreset: .bookshelf3Col,
            gridColumns: 0, posterAspect: "auto", cornerRadius: 12
        ),
        CreativeSourcePreset(
            id: "musicStudio", title: "Studio BXH Nhạc", symbol: "music.note.list",
            accentHex: "#7C6CFF", backgroundHex: "#0E1018", surfaceHex: "#181B28",
            colorScheme: "dark", fontStyle: "rounded", cardStyle: "glass",
            headerStyle: "compact", defaultLayout: "auto", layoutPreset: .chartRanking,
            gridColumns: 0, posterAspect: "auto", cornerRadius: 16
        ),
        CreativeSourcePreset(
            id: "widescreenStudio", title: "Sân Khấu 16:9", symbol: "play.rectangle",
            accentHex: "#177A94", backgroundHex: nil, surfaceHex: nil,
            colorScheme: "auto", fontStyle: "auto", cardStyle: "glass",
            headerStyle: "floating", defaultLayout: "auto", layoutPreset: .widescreen16x9,
            gridColumns: 0, posterAspect: "auto", cornerRadius: 18
        ),
        CreativeSourcePreset(
            id: "minimalGrid", title: "Tối Giản Thuần", symbol: "square.grid.2x2",
            accentHex: "#475569", backgroundHex: nil, surfaceHex: nil,
            colorScheme: "auto", fontStyle: "auto", cardStyle: "minimal",
            headerStyle: "minimal", defaultLayout: "auto", layoutPreset: .minimalPure,
            gridColumns: 0, posterAspect: "auto", cornerRadius: 14
        )
    ]
}

struct SourceDesignStudioSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    var source: SourceManifest

    @State private var tagline: String = ""
    @State private var iconSymbol: String = "sparkles"
    @State private var accentHex: String = "#177A94"
    @State private var backgroundHex: String = ""
    @State private var surfaceHex: String = ""
    @State private var colorScheme: String = "auto"
    @State private var fontStyle: String = "auto"
    @State private var cardStyle: String = "glass"
    @State private var headerStyle: String = "floating"
    @State private var defaultLayout: String = "auto"
    @State private var layoutPreset: SourceEditorialPreset = .autoDomain
    @State private var sections: [SourceSectionConfig] = []
    @State private var gridColumns: Int = 0
    @State private var posterAspect: String = "auto"
    @State private var heroBannerURL: String = ""
    @State private var cornerRadius: Double = 20

    private var detectedDomain: SourceDomainProfile {
        SourceDomainDetector.detect(source: source)
    }

    private var activeVisualProfile: SourceDomainProfile {
        switch layoutPreset {
        case .autoDomain, .minimalPure:
            return detectedDomain
        case .cinemaMagazine:
            return detectedDomain == .anime ? .anime : .cinema
        case .bookshelf3Col:
            return detectedDomain == .novel ? .novel : .manga
        case .chartRanking:
            return detectedDomain == .spokenAudio ? .spokenAudio : .music
        case .widescreen16x9:
            return detectedDomain == .liveTV ? .liveTV : .videoClips
        }
    }

    private let layoutOptions: [(id: String, label: String, symbol: String)] = [
        ("auto", "Theo thế giới biên tập", "wand.and.stars"),
        ("trackList", "Danh sách tinh gọn", "music.note.list"),
        ("grid2", "Lưới 2 cột", "square.grid.2x2"),
        ("grid3", "Lưới 3 cột", "square.grid.3x2"),
        ("editorial", "Tạp chí nổi 3D", "sparkles.rectangle.stack"),
        ("sdui", "Bố cục SDUI tùy biến", "curlybraces")
    ]

    private let fontOptions: [(id: String, label: String)] = [
        ("auto", "Tự động theo nguồn"),
        ("cleanSans", "Sans Hiện đại"),
        ("editorialSerif", "Serif Tạp chí"),
        ("rounded", "Rounded Mềm mại"),
        ("monoTech", "Mono Studio")
    ]

    private let cardOptions: [(id: String, label: String)] = [
        ("glass", "Kính mờ"),
        ("posterBleed", "Poster tràn viền"),
        ("editorial", "Editorial viền mảnh"),
        ("outlined", "Khung nét"),
        ("compactList", "Danh sách tinh gọn"),
        ("minimal", "Tối giản không khung")
    ]

    private let headerOptions: [(id: String, label: String)] = [
        ("floating", "Thẻ nổi"),
        ("heroBanner", "Ảnh bìa Hero"),
        ("magazine", "Tạp chí"),
        ("compact", "Gọn nhẹ"),
        ("minimal", "Ẩn đầu mục")
    ]

    private let aspectOptions: [(id: String, label: String)] = [
        ("auto", "Tự động theo nguồn"),
        ("poster", "Poster dọc (2:3)"),
        ("landscape", "Ngang (16:10)"),
        ("square", "Vuông (1:1)"),
        ("wide", "Rộng (16:9)")
    ]

    private let columnOptions: [(count: Int, label: String)] = [
        (0, "Tự động theo bố cục"),
        (2, "2 cột"),
        (3, "3 cột"),
        (4, "4 cột")
    ]

    private let schemeOptions: [(id: String, label: String)] = [
        ("auto", "Theo máy"),
        ("dark", "Tối"),
        ("light", "Sáng")
    ]

    private let symbolOptions = [
        "sparkles", "film.stack", "book.pages", "text.book.closed", "music.note.list",
        "headphones", "play.rectangle", "tv", "flame", "cloud.fill"
    ]

    private let accentPalette = [
        "#177A94", "#E5A93C", "#7C6CFF", "#10A37F", "#C96A42",
        "#2563EB", "#DB2777", "#2F6F6D", "#475569"
    ]

    private let canvasPalette: [(label: String, hex: String)] = [
        ("Mặc định", ""),
        ("OLED Đen", "#08090C"),
        ("Đêm Xanh", "#0E1018"),
        ("Giấy Ấm", "#F5F1E8"),
        ("Trắng Mịn", "#FAF8F5")
    ]

    var body: some View {
        CompatNavigationStack {
            Form {
                Section {
                    SheetFeedbackBanner()
                    previewCard
                }

                Section("Thế giới biên tập & Bố cục nguồn") {
                    ForEach(SourceEditorialPreset.allCases) { preset in
                        let selected = layoutPreset == preset
                        let accent = Color(hex: accentHex)
                        Button {
                            HapticTap.selection()
                            selectEditorialPreset(preset)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: preset.symbol)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(selected ? Color.contrastingInk(forHex: accentHex) : accent)
                                    .frame(width: 40, height: 40)
                                    .background(
                                        selected ? accent : app.theme.chipUnselectedFill,
                                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    )

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(preset.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        if preset == .autoDomain {
                                            Text(detectedDomain.badgeTitle)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(accent)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(accent.opacity(0.14), in: Capsule())
                                                .lineLimit(1)
                                        }
                                    }
                                    Text(preset.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }

                                Spacer(minLength: 4)

                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(accent)
                                }
                            }
                            .padding(.vertical, 4)
                            .frame(minHeight: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                Section {
                    if layoutPreset == .minimalPure {
                        Label("Ẩn kệ tiêu điểm, vào thẳng danh sách.", systemImage: "sparkles.rectangle.stack")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(Array(sections.enumerated()), id: \.element.id) { idx, sec in
                            sectionChoreographerRow(index: idx, section: sec)
                        }
                        .onMove { from, to in
                            HapticTap.selection()
                            sections.move(fromOffsets: from, toOffset: to)
                        }

                        Button {
                            HapticTap.light()
                            sections = SourceDomainDetector.defaultSections(for: activeVisualProfile)
                        } label: {
                            Label("Khôi phục thứ tự khu vực mặc định", systemImage: "arrow.counterclockwise")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color(hex: accentHex))
                                .frame(minHeight: 44)
                        }
                    }
                } header: {
                    Text("Sắp xếp & Bật/Tắt khu vực")
                }

                Section("Phong cách màu nhanh") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(CreativeSourcePreset.all) { preset in
                                Button {
                                    HapticTap.selection()
                                    applyPreset(preset)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(Color(hex: preset.accentHex))
                                                .frame(width: 12, height: 12)
                                            Image(systemName: preset.symbol)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(Color(hex: preset.accentHex))
                                        }
                                        Text(preset.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .frame(minHeight: 54)
                                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                            .strokeBorder(app.theme.chipBorderColor, lineWidth: 0.75)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("Màu sắc & Nhận diện") {
                    TextField("Mô tả ngắn (tùy chọn)", text: $tagline)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(symbolOptions, id: \.self) { sym in
                                let picked = iconSymbol == sym
                                Button {
                                    HapticTap.selection()
                                    iconSymbol = sym
                                } label: {
                                    Image(systemName: sym)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(picked ? Color.contrastingInk(forHex: accentHex) : .primary)
                                        .frame(width: 44, height: 44)
                                        .background(picked ? Color(hex: accentHex) : app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(picked ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(accentPalette, id: \.self) { hex in
                                let picked = accentHex.uppercased() == hex.uppercased()
                                Button {
                                    HapticTap.selection()
                                    accentHex = hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 32, height: 32)
                                        .overlay(Circle().strokeBorder(.white, lineWidth: picked ? 3 : 0))
                                        .overlay(Circle().strokeBorder(Color(hex: hex), lineWidth: picked ? 1.5 : 0).padding(-3))
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(picked ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(canvasPalette, id: \.label) { opt in
                                let picked = backgroundHex.uppercased() == opt.hex.uppercased()
                                Button {
                                    HapticTap.selection()
                                    backgroundHex = opt.hex
                                    if opt.hex == "#08090C" || opt.hex == "#0E1018" {
                                        colorScheme = "dark"
                                        surfaceHex = opt.hex == "#08090C" ? "#14161D" : "#181B28"
                                    } else if !opt.hex.isEmpty {
                                        colorScheme = "light"
                                        surfaceHex = "#FFFFFF"
                                    } else {
                                        colorScheme = "auto"
                                        surfaceHex = ""
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(opt.hex.isEmpty ? app.theme.chipUnselectedFill : Color(hex: opt.hex))
                                            .frame(width: 14, height: 14)
                                            .overlay(Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 0.75))
                                        Text(opt.label)
                                            .font(.caption.weight(picked ? .semibold : .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(picked ? Color.contrastingInk(forHex: accentHex) : .primary)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(picked ? Color(hex: accentHex) : app.theme.chipUnselectedFill, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Picker("Chế độ sáng / tối", selection: $colorScheme) {
                        ForEach(schemeOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Chi tiết lưới & Thẻ nội dung") {
                    Picker("Ghi đè danh sách cuối", selection: $defaultLayout) {
                        ForEach(layoutOptions, id: \.id) { opt in
                            Label(opt.label, systemImage: opt.symbol).tag(opt.id)
                        }
                    }

                    Picker("Số cột lưới", selection: $gridColumns) {
                        ForEach(columnOptions, id: \.count) { opt in
                            Text(opt.label).tag(opt.count)
                        }
                    }

                    Picker("Tỷ lệ bìa", selection: $posterAspect) {
                        ForEach(aspectOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }

                    Picker("Phong cách chữ", selection: $fontStyle) {
                        ForEach(fontOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }

                    Picker("Kiểu thẻ", selection: $cardStyle) {
                        ForEach(cardOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }

                    Picker("Đầu trang nguồn", selection: $headerStyle) {
                        ForEach(headerOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }

                    HStack {
                        Text("Bo góc")
                        Spacer()
                        Text("\(Int(cornerRadius)) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $cornerRadius, in: 8...28, step: 2)
                        .tint(Color(hex: accentHex))

                    TextField("Liên kết ảnh bìa (tùy chọn)", text: $heroBannerURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("Chia sẻ thiết kế") {
                    Button {
                        applyDesign()
                        exportManifestJSON()
                    } label: {
                        Label("Sao chép cấu hình nguồn", systemImage: "doc.on.doc")
                            .foregroundStyle(app.theme.filledAccentColor)
                            .frame(minHeight: 44)
                    }

                    Button("Đặt lại mặc định", role: .destructive) {
                        app.updateSourceDesign(nil, for: source.id)
                        app.showHUD("Đã đặt lại thiết kế nguồn")
                        dismiss()
                    }
                    .frame(minHeight: 44)
                }
            }
            .navigationTitle("Bố cục & Thiết kế nguồn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Áp dụng") {
                        applyDesign()
                        dismiss()
                    }
                    .compatFontWeight(.semibold)
                }
            }
            .onAppear(perform: loadCurrent)
        }
    }

    @ViewBuilder
    private func sectionChoreographerRow(index: Int, section: SourceSectionConfig) -> some View {
        let accent = Color(hex: accentHex)
        let defaultHeading = SourceDomainDetector.localizedHeading(
            for: section.kind,
            profile: activeVisualProfile,
            customTitle: nil
        )
        let isLockedMain = section.kind == .mainCollection

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: section.kind.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(section.isEnabled ? accent : .secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        (section.isEnabled ? accent.opacity(0.14) : app.theme.chipUnselectedFill),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(defaultHeading)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(section.isEnabled ? .primary : .secondary)
                        .lineLimit(1)
                    Text(section.kind.defaultTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                HStack(spacing: 2) {
                    Button {
                        guard sections.indices.contains(index), index > 0 else { return }
                        HapticTap.selection()
                        withAnimation(.compatSnappy(duration: 0.22)) {
                            sections.swapAt(index, index - 1)
                        }
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(index > 0 ? .primary : .tertiary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(index == 0)
                    .accessibilityLabel("Đưa \(defaultHeading) lên trên")

                    Button {
                        guard sections.indices.contains(index), index + 1 < sections.count else { return }
                        HapticTap.selection()
                        withAnimation(.compatSnappy(duration: 0.22)) {
                            sections.swapAt(index, index + 1)
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(index + 1 < sections.count ? .primary : .tertiary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(index + 1 >= sections.count)
                    .accessibilityLabel("Đưa \(defaultHeading) xuống dưới")
                }

                if isLockedMain {
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("Luôn hiển thị kho nội dung chính")
                } else {
                    Toggle("", isOn: Binding(
                        get: { sections.indices.contains(index) ? sections[index].isEnabled : section.isEnabled },
                        set: { newVal in
                            guard sections.indices.contains(index) else { return }
                            HapticTap.selection()
                            sections[index].isEnabled = newVal
                        }
                    ))
                    .labelsHidden()
                    .tint(accent)
                }
            }

            if section.isEnabled && section.kind != .continueRail {
                TextField(
                    "Đổi tiêu đề (mặc định: \(defaultHeading))",
                    text: Binding(
                        get: { sections.indices.contains(index) ? (sections[index].customTitle ?? "") : (section.customTitle ?? "") },
                        set: { newVal in
                            guard sections.indices.contains(index) else { return }
                            sections[index].customTitle = newVal
                        }
                    )
                )
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
        .padding(.vertical, 2)
    }

    private var previewCard: some View {
        let accent = Color(hex: accentHex)
        let profile = activeVisualProfile
        let bgColor: Color = {
            if !backgroundHex.isEmpty { return Color(hex: backgroundHex) }
            if colorScheme == "dark" { return Color(hex: "#12151E") }
            if colorScheme == "light" { return Color(hex: "#FAF9F6") }
            return accent.opacity(0.10)
        }()
        let inkColor: Color = {
            if !backgroundHex.isEmpty {
                return Color.contrastingInk(forHex: backgroundHex)
            }
            if colorScheme == "dark" { return .white }
            if colorScheme == "light" { return Color(hex: "#1A1B22") }
            return .primary
        }()
        let resolvedFontStyle = fontStyle == "auto" ? (profile == .novel ? "editorialSerif" : "cleanSans") : fontStyle
        let titleFont: Font = {
            switch resolvedFontStyle {
            case "editorialSerif": return .system(.title3, design: .serif).weight(.bold)
            case "rounded": return .system(.title3, design: .rounded).weight(.bold)
            case "monoTech": return .system(.headline, design: .monospaced).weight(.semibold)
            default: return .title3.weight(.bold)
            }
        }()

        let activeSecs: [SourceSectionConfig] = layoutPreset == .minimalPure
            ? [SourceSectionConfig(kind: .mainCollection, isEnabled: true)]
            : sections.filter(\.isEnabled)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: iconSymbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.contrastingInk(forHex: accentHex))
                    .frame(width: 36, height: 36)
                    .background(accent, in: RoundedRectangle(cornerRadius: max(8, cornerRadius * 0.45), style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name)
                        .font(titleFont)
                        .foregroundStyle(inkColor)
                        .lineLimit(1)
                    Text(tagline.isEmpty ? profile.badgeTitle : tagline)
                        .font(.caption)
                        .foregroundStyle(inkColor.opacity(0.72))
                        .lineLimit(1)
                }
                Spacer()
                Label(layoutPreset == .minimalPure ? "Tối giản" : profile.badgeTitle, systemImage: profile.symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(accent.opacity(0.15), in: Capsule())
                    .lineLimit(1)
            }

            // Live Miniature Structural Wireframe of Enabled & Reordered Sections
            VStack(alignment: .leading, spacing: 7) {
                ForEach(activeSecs) { sec in
                    miniatureWireframeRow(for: sec.kind, profile: profile, accent: accent, ink: inkColor)
                }
            }
            .padding(10)
            .background(inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: max(10, cornerRadius * 0.6), style: .continuous))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bgColor, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(accent.opacity(0.32), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private func miniatureWireframeRow(for kind: SourceSectionKind, profile: SourceDomainProfile, accent: Color, ink: Color) -> some View {
        switch kind {
        case .continueRail:
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 3) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(ink.opacity(0.14))
                            .frame(height: 14)
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(accent)
                                .frame(width: geo.size.width * (i == 0 ? 0.68 : 0.36), height: 2.5)
                        }
                        .frame(height: 2.5)
                    }
                }
            }
        case .spotlightHero:
            if profile == .manga {
                // 1+2 Asymmetric Bento miniature
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(accent.opacity(0.28))
                        .frame(height: 46)
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(ink.opacity(0.16))
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(ink.opacity(0.12))
                    }
                    .frame(height: 46)
                }
            } else if profile == .novel || profile == .spokenAudio {
                // Book Jacket / Audiobook Cover + Editorial Synopsis miniature
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(accent.opacity(0.32))
                        .frame(width: profile == .spokenAudio ? 40 : 30, height: 42)
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.32)).frame(width: 92, height: 6)
                        RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.16)).frame(height: 4)
                        RoundedRectangle(cornerRadius: 2).fill(accent.opacity(0.45)).frame(width: 54, height: 8)
                    }
                }
            } else {
                // Cinema / Anime / Music / Clips / TV Widescreen Hero Banner
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.36), ink.opacity(0.12)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(height: 44)
                    HStack(spacing: 6) {
                        Capsule().fill(accent).frame(width: 34, height: 10)
                        RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.35)).frame(width: 68, height: 6)
                    }
                    .padding(7)
                }
            }
        case .topRanking:
            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { rank in
                    HStack(spacing: 4) {
                        Text("\(rank)")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(accent)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(ink.opacity(0.15))
                            .frame(height: 22)
                    }
                }
            }
        case .freshUpdates:
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(ink.opacity(0.12))
                        .frame(height: 18)
                }
            }
        case .mainCollection:
            let effectiveCols: Int = {
                if gridColumns >= 2 { return gridColumns }
                if defaultLayout == "grid3" { return 3 }
                if defaultLayout == "grid2" { return 2 }
                return (profile == .manga || profile == .anime || profile == .shorts) ? 3 : 2
            }()
            if defaultLayout == "trackList" || cardStyle == "compactList" || profile == .music {
                VStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { _ in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3).fill(accent.opacity(0.28)).frame(width: 14, height: 14)
                            RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.20)).frame(height: 5)
                        }
                    }
                }
            } else if profile == .novel && posterAspect == "auto" {
                VStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { _ in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3).fill(accent.opacity(0.24)).frame(width: 14, height: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.24)).frame(width: 80, height: 4)
                                RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.13)).frame(height: 3.5)
                            }
                        }
                    }
                }
            } else {
                let isWide = posterAspect == "wide" || posterAspect == "landscape"
                    || (posterAspect == "auto" && (profile == .videoClips || profile == .liveTV))
                HStack(spacing: 5) {
                    ForEach(0..<effectiveCols, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(ink.opacity(0.15))
                            .frame(height: isWide ? 22 : (effectiveCols >= 3 ? 30 : 34))
                    }
                }
            }
        }
    }

    private func selectEditorialPreset(_ preset: SourceEditorialPreset) {
        let previousDefaults = SourceDomainDetector.defaultSections(for: activeVisualProfile)
        let hadDefaultToggles = sections.map { "\($0.kind.rawValue):\($0.isEnabled)" }
            == previousDefaults.map { "\($0.kind.rawValue):\($0.isEnabled)" }
        layoutPreset = preset
        let nextDefaults = SourceDomainDetector.defaultSections(for: activeVisualProfile)
        if sections.isEmpty || hadDefaultToggles {
            // Preserve any custom titles while updating to the new preset's authentic section sequence
            let customTitles = Dictionary(uniqueKeysWithValues: sections.compactMap { s in
                s.customTitle.map { (s.kind, $0) }
            })
            sections = nextDefaults.map { def in
                var copy = def
                copy.customTitle = customTitles[def.kind]
                return copy
            }
        }
    }

    private func applyPreset(_ preset: CreativeSourcePreset) {
        accentHex = preset.accentHex
        backgroundHex = preset.backgroundHex ?? ""
        surfaceHex = preset.surfaceHex ?? ""
        colorScheme = preset.colorScheme
        fontStyle = preset.fontStyle
        cardStyle = preset.cardStyle
        headerStyle = preset.headerStyle
        defaultLayout = preset.defaultLayout
        gridColumns = preset.gridColumns
        posterAspect = preset.posterAspect
        cornerRadius = preset.cornerRadius
        selectEditorialPreset(preset.layoutPreset)
    }

    private func loadCurrent() {
        let d = source.design
        tagline = d?.tagline ?? ""
        iconSymbol = d?.iconSymbol ?? (source.catalog.first?.symbol ?? detectedDomain.symbol)
        accentHex = d?.accentHex ?? "#177A94"
        backgroundHex = d?.backgroundHex ?? ""
        surfaceHex = d?.surfaceHex ?? ""
        colorScheme = d?.colorScheme ?? "auto"
        fontStyle = d?.fontStyle ?? "auto"
        cardStyle = d?.cardStyle ?? "glass"
        headerStyle = d?.headerStyle ?? "floating"
        defaultLayout = d?.defaultLayout ?? "auto"
        layoutPreset = d?.layoutPreset ?? .autoDomain
        gridColumns = d?.gridColumns ?? 0
        posterAspect = d?.posterAspect ?? "auto"
        heroBannerURL = d?.heroBannerURL ?? ""
        cornerRadius = d?.cornerRadius ?? 20
        sections = SourceDomainDetector.normalizedSections(from: d?.sections, profile: activeVisualProfile)
    }

    private func buildTheme() -> SourceDesignTheme {
        let existing = source.design
        let cleanTagline = tagline.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBg = backgroundHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSurf = surfaceHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBanner = heroBannerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSections: [SourceSectionConfig] = sections.map { sec in
            var copy = sec
            if copy.kind == .mainCollection { copy.isEnabled = true }
            let trimmedTitle = copy.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            copy.customTitle = trimmedTitle.isEmpty ? nil : trimmedTitle
            return copy
        }
        return SourceDesignTheme(
            eyebrow: existing?.eyebrow,
            tagline: cleanTagline.isEmpty ? nil : cleanTagline,
            iconSymbol: iconSymbol,
            accentHex: accentHex,
            secondaryAccentHex: existing?.secondaryAccentHex,
            backgroundHex: cleanBg.isEmpty ? nil : cleanBg,
            surfaceHex: cleanSurf.isEmpty ? nil : cleanSurf,
            inkHex: existing?.inkHex,
            fontStyle: fontStyle == "auto" ? nil : fontStyle,
            cardStyle: cardStyle,
            defaultLayout: defaultLayout,
            headerStyle: headerStyle,
            colorScheme: colorScheme == "auto" ? nil : colorScheme,
            gridColumns: gridColumns >= 2 ? gridColumns : nil,
            posterAspect: posterAspect == "auto" ? nil : posterAspect,
            heroBannerURL: cleanBanner.isEmpty ? nil : cleanBanner,
            cornerRadius: cornerRadius,
            layoutPreset: layoutPreset,
            sections: cleanedSections
        )
    }

    private func applyDesign() {
        app.updateSourceDesign(buildTheme(), for: source.id)
        app.showHUD("Đã lưu bố cục & thiết kế \(source.name)")
    }

    private func exportManifestJSON() {
        var copy = source
        copy.design = buildTheme()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(copy), let json = String(data: data, encoding: .utf8) {
            ClipboardAutoImportCoordinator.copyToPasteboard(json)
            app.showHUD("Đã sao chép cấu hình nguồn")
        }
    }
}

// MARK: - Merged Hub Template & Source Picker Sheet

struct MergedHubConfigSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var draftSelectedIDs: Set<String> = []
    @State private var draftUpstreamIDsBySource: [String: Set<String>] = [:]
    @State private var expandedSourceIDs: Set<String> = []
    @State private var newGroupName: String = ""
    @State private var didInit = false

    private var allVisibleIDs: Set<String> {
        Set(app.visibleSources.map(\.id.rawValue))
    }

    private var trimmedGroupName: String {
        newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedUpstreamMap: [String: [String]] {
        var out: [String: [String]] = [:]
        for (sid, ups) in draftUpstreamIDsBySource where draftSelectedIDs.contains(sid) && !ups.isEmpty {
            out[sid] = Array(ups).sorted()
        }
        return out
    }

    var body: some View {
        CompatNavigationStack {
            List {
                Section("Kiểu hiển thị gộp") {
                    ForEach(MergedHomeTemplate.allCases) { tpl in
                        let selected = app.mergedTemplate == tpl
                        Button {
                            HapticTap.selection()
                            app.mergedTemplate = tpl
                            app.persistSoon()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: tpl.symbol)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                    .frame(width: 36, height: 36)
                                    .background(
                                        selected ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tpl.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(tpl.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                if !app.customMergeGroups.isEmpty {
                    Section("Nhóm gộp đã lưu") {
                        ForEach(app.customMergeGroups) { group in
                            let isActive = app.isMergedHome && app.activeMergeGroupID == group.id
                            HStack(spacing: 10) {
                                Button {
                                    HapticTap.selection()
                                    app.activateMergeGroup(group)
                                    app.isMergedHome = true
                                    draftSelectedIDs = Set(group.sourceIDs).intersection(allVisibleIDs)
                                    draftUpstreamIDsBySource = (group.upstreamIDsBySource ?? [:]).mapValues { Set($0) }
                                    app.showHUD("Đã bật nhóm \"\(group.name)\"")
                                    dismiss()
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: isActive ? "checkmark.circle.fill" : "square.stack.3d.up.fill")
                                            .foregroundStyle(isActive ? app.theme.filledAccentColor : .secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(group.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Text(group.summaryLabel)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button(role: .destructive) {
                                    HapticTap.light()
                                    app.deleteCustomMergeGroup(id: group.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.subheadline)
                                        .foregroundStyle(.red)
                                        .frame(width: 34, height: 34)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Xoá nhóm \(group.name)")
                            }
                        }
                    }
                }

                Section {
                    HStack(spacing: 10) {
                        Button {
                            HapticTap.selection()
                            draftSelectedIDs = allVisibleIDs
                            draftUpstreamIDsBySource.removeAll()
                            app.selectAllMergedSources()
                        } label: {
                            Label("Chọn tất cả", systemImage: "checkmark.circle.badge.plus")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(app.theme.filledAccentColor)

                        Button {
                            HapticTap.light()
                            draftSelectedIDs.removeAll()
                            draftUpstreamIDsBySource.removeAll()
                        } label: {
                            Label("Bỏ chọn", systemImage: "xmark.circle")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                    }
                    .padding(.vertical, 2)

                    ForEach(app.visibleSources, id: \.id) { src in
                        let sid = src.id.rawValue
                        let included = draftSelectedIDs.contains(sid)
                        let sym = src.design?.iconSymbol ?? (src.catalog.first?.symbol ?? "antenna.radiowaves.left.and.right")
                        let ups = src.browsableUpstreams(includeNSFW: app.effectiveShowNSFW(for: src.id))
                        let pickedUps = draftUpstreamIDsBySource[sid] ?? []
                        let isExpanded = expandedSourceIDs.contains(sid)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Button {
                                    HapticTap.selection()
                                    toggleSourceInMerge(sid)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(included ? app.theme.filledAccentColor : .secondary)
                                        Image(systemName: sym)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .frame(width: 24)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(src.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                            if ups.count > 1 && !pickedUps.isEmpty {
                                                Text("\(pickedUps.count)/\(ups.count) trang/API · \(src.catalog.count) mục")
                                                    .font(.caption)
                                                    .foregroundStyle(app.theme.filledAccentColor)
                                            } else if ups.count > 1 {
                                                Text("\(ups.count) trang/API · \(src.catalog.count) mục")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            } else {
                                                Text("\(src.catalog.count) mục")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if ups.count > 1 {
                                    Button {
                                        HapticTap.light()
                                        if isExpanded {
                                            expandedSourceIDs.remove(sid)
                                        } else {
                                            expandedSourceIDs.insert(sid)
                                        }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text("Trang")
                                                .font(.caption2.weight(.semibold))
                                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                                .font(.caption2.weight(.bold))
                                        }
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(app.theme.filledAccentColor.opacity(0.12), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if isExpanded && ups.count > 1 {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(ups, id: \.id) { up in
                                        let upSelected = included && (pickedUps.isEmpty || pickedUps.contains(up.id))
                                        Button {
                                            HapticTap.selection()
                                            toggleUpstreamInMerge(sourceID: sid, upstreamID: up.id, allUpstreams: ups)
                                        } label: {
                                            HStack(spacing: 8) {
                                                Image(systemName: upSelected ? "checkmark.square.fill" : "square")
                                                    .font(.subheadline)
                                                    .foregroundStyle(upSelected ? app.theme.filledAccentColor : .secondary)
                                                Text(up.displayTitle)
                                                    .font(.caption.weight(upSelected ? .semibold : .regular))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(up.kind.displayName)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.leading, 32)
                                            .padding(.vertical, 3)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                } header: {
                    Text("Nguồn & Trang/API tham gia (\(draftSelectedIDs.count)/\(app.visibleSources.count))")
                } footer: {
                    if draftSelectedIDs.isEmpty {
                        Text("Chọn ít nhất 1 nguồn hoặc trang/API con.")
                    } else {
                        Text("Nhấn \"Trang\" ở bất kỳ nguồn nào để chọn gộp riêng từng trang web / API bên trong nguồn đó.")
                    }
                }

                Section("Lưu nhóm gộp mới") {
                    TextField("Tên nhóm (vd: Phim 4K, Truyện tranh...)", text: $newGroupName)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)

                    Button {
                        HapticTap.success()
                        let name = trimmedGroupName
                        guard !name.isEmpty, !draftSelectedIDs.isEmpty else { return }
                        app.saveCustomMergeGroup(
                            name: name,
                            sourceIDs: draftSelectedIDs,
                            upstreamIDsBySource: normalizedUpstreamMap.isEmpty ? nil : normalizedUpstreamMap
                        )
                        app.isMergedHome = true
                        app.persistSoon()
                        newGroupName = ""
                        app.showHUD("Đã lưu nhóm \"\(name)\"")
                    } label: {
                        Label("Lưu nhóm gộp mới", systemImage: "folder.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(trimmedGroupName.isEmpty || draftSelectedIDs.isEmpty)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Gộp nguồn & Trang")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !didInit else { return }
                didInit = true
                if let gid = app.activeMergeGroupID,
                   let grp = app.customMergeGroups.first(where: { $0.id == gid }) {
                    draftSelectedIDs = Set(grp.sourceIDs).intersection(allVisibleIDs)
                    draftUpstreamIDsBySource = (grp.upstreamIDsBySource ?? [:]).mapValues { Set($0) }
                } else if !app.mergedSourceIDs.isEmpty {
                    draftSelectedIDs = app.mergedSourceIDs.intersection(allVisibleIDs)
                    draftUpstreamIDsBySource = app.mergedUpstreamIDsBySource.mapValues { Set($0) }
                } else {
                    draftSelectedIDs = allVisibleIDs
                    draftUpstreamIDsBySource = app.mergedUpstreamIDsBySource.mapValues { Set($0) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(draftSelectedIDs.isEmpty ? "Đóng" : "Áp dụng") {
                        applyDraftAndDismiss()
                    }
                    .foregroundStyle(app.theme.filledAccentColor)
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
    }

    private func toggleSourceInMerge(_ rawID: String) {
        if draftSelectedIDs.contains(rawID) {
            draftSelectedIDs.remove(rawID)
            draftUpstreamIDsBySource.removeValue(forKey: rawID)
        } else {
            draftSelectedIDs.insert(rawID)
        }
        syncDraftToAppIfValid()
    }

    private func toggleUpstreamInMerge(sourceID: String, upstreamID: String, allUpstreams: [UpstreamDescriptor]) {
        let allIDs = Set(allUpstreams.map(\.id))
        var current: Set<String>
        if !draftSelectedIDs.contains(sourceID) {
            draftSelectedIDs.insert(sourceID)
            current = [upstreamID]
        } else {
            current = draftUpstreamIDsBySource[sourceID] ?? allIDs
            if current.isEmpty { current = allIDs }
            if current.contains(upstreamID) {
                current.remove(upstreamID)
            } else {
                current.insert(upstreamID)
            }
        }
        if current.isEmpty {
            draftSelectedIDs.remove(sourceID)
            draftUpstreamIDsBySource.removeValue(forKey: sourceID)
        } else if current == allIDs {
            draftUpstreamIDsBySource.removeValue(forKey: sourceID)
        } else {
            draftUpstreamIDsBySource[sourceID] = current
        }
        syncDraftToAppIfValid()
    }

    private func syncDraftToAppIfValid() {
        guard !draftSelectedIDs.isEmpty else { return }
        app.activeMergeGroupID = nil
        app.mergedSourceIDs = draftSelectedIDs
        app.mergedUpstreamIDsBySource = normalizedUpstreamMap
        app.persistSoon()
    }

    private func applyDraftAndDismiss() {
        if !draftSelectedIDs.isEmpty {
            app.mergedSourceIDs = draftSelectedIDs
            app.mergedUpstreamIDsBySource = normalizedUpstreamMap
            app.isMergedHome = true
            app.persistSoon()
        }
        dismiss()
    }
}
