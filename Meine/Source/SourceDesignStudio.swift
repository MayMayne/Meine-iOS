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
    var gridColumns: Int
    var posterAspect: String
    var cornerRadius: Double

    static let all: [CreativeSourcePreset] = [
        CreativeSourcePreset(
            id: "cinemaOLED", title: "Rạp Phim OLED", symbol: "film",
            accentHex: "#E5A93C", backgroundHex: "#08090C", surfaceHex: "#14161D",
            colorScheme: "dark", fontStyle: "cleanSans", cardStyle: "posterBleed",
            headerStyle: "heroBanner", defaultLayout: "grid2", gridColumns: 2,
            posterAspect: "poster", cornerRadius: 14
        ),
        CreativeSourcePreset(
            id: "mangaEditorial", title: "Tạp Chí Manga", symbol: "book.pages",
            accentHex: "#DB2777", backgroundHex: "#FAF8F5", surfaceHex: "#FFFFFF",
            colorScheme: "light", fontStyle: "editorialSerif", cardStyle: "editorial",
            headerStyle: "magazine", defaultLayout: "grid3", gridColumns: 3,
            posterAspect: "poster", cornerRadius: 12
        ),
        CreativeSourcePreset(
            id: "novelMinimal", title: "Hiệu Sách", symbol: "text.book.closed",
            accentHex: "#2F6F6D", backgroundHex: "#F5F1E8", surfaceHex: "#FFFDF9",
            colorScheme: "light", fontStyle: "editorialSerif", cardStyle: "outlined",
            headerStyle: "minimal", defaultLayout: "grid2", gridColumns: 2,
            posterAspect: "poster", cornerRadius: 10
        ),
        CreativeSourcePreset(
            id: "musicStudio", title: "Studio Nhạc", symbol: "headphones",
            accentHex: "#7C6CFF", backgroundHex: "#0E1018", surfaceHex: "#181B28",
            colorScheme: "dark", fontStyle: "monoTech", cardStyle: "compactList",
            headerStyle: "compact", defaultLayout: "trackList", gridColumns: 2,
            posterAspect: "square", cornerRadius: 14
        ),
        CreativeSourcePreset(
            id: "liquidGlass", title: "Kính Lỏng", symbol: "sparkles",
            accentHex: "#177A94", backgroundHex: nil, surfaceHex: nil,
            colorScheme: "auto", fontStyle: "rounded", cardStyle: "glass",
            headerStyle: "floating", defaultLayout: "auto", gridColumns: 2,
            posterAspect: "landscape", cornerRadius: 22
        ),
        CreativeSourcePreset(
            id: "minimalGrid", title: "Tối Giản", symbol: "square.grid.2x2",
            accentHex: "#475569", backgroundHex: nil, surfaceHex: nil,
            colorScheme: "auto", fontStyle: "cleanSans", cardStyle: "minimal",
            headerStyle: "minimal", defaultLayout: "grid2", gridColumns: 2,
            posterAspect: "square", cornerRadius: 14
        )
    ]
}

struct SourceDesignStudioSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var source: SourceManifest

    @State private var tagline: String = ""
    @State private var iconSymbol: String = "sparkles"
    @State private var accentHex: String = "#177A94"
    @State private var backgroundHex: String = ""
    @State private var surfaceHex: String = ""
    @State private var colorScheme: String = "auto"
    @State private var fontStyle: String = "cleanSans"
    @State private var cardStyle: String = "glass"
    @State private var headerStyle: String = "floating"
    @State private var defaultLayout: String = "auto"
    @State private var gridColumns: Int = 2
    @State private var posterAspect: String = "poster"
    @State private var heroBannerURL: String = ""
    @State private var cornerRadius: Double = 20

    private let layoutOptions: [(id: String, label: String, symbol: String)] = [
        ("auto", "Tự động", "wand.and.stars"),
        ("sdui", "Bố cục tùy biến", "curlybraces"),
        ("editorial", "Tạp chí nổi 3D", "sparkles.rectangle.stack"),
        ("trackList", "Danh sách gọn", "music.note.list"),
        ("grid2", "Lưới 2 cột", "square.grid.2x2"),
        ("grid3", "Lưới 3 cột", "square.grid.3x2")
    ]

    private let fontOptions: [(id: String, label: String)] = [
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
        ("poster", "Poster dọc (2:3)"),
        ("landscape", "Ngang (16:10)"),
        ("square", "Vuông (1:1)"),
        ("wide", "Rộng (16:9)")
    ]

    private let schemeOptions: [(id: String, label: String)] = [
        ("auto", "Theo máy"),
        ("dark", "Tối"),
        ("light", "Sáng")
    ]

    private let symbolOptions = [
        "sparkles", "film", "book.pages", "text.book.closed", "music.note",
        "headphones", "rectangle.stack", "flame", "antenna.radiowaves.left.and.right", "cloud.fill"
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
        NavigationStack {
            Form {
                Section {
                    SheetFeedbackBanner()
                    previewCard
                }

                Section("Phong cách nhanh") {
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
                                            .overlay(Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 0.7))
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

                Section("Bố cục & Thẻ nội dung") {
                    Picker("Bố cục nguồn", selection: $defaultLayout) {
                        ForEach(layoutOptions, id: \.id) { opt in
                            Label(opt.label, systemImage: opt.symbol).tag(opt.id)
                        }
                    }

                    Picker("Đầu trang nguồn", selection: $headerStyle) {
                        ForEach(headerOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }

                    Picker("Kiểu thẻ", selection: $cardStyle) {
                        ForEach(cardOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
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

                    Stepper("Số cột lưới: \(gridColumns)", value: $gridColumns, in: 2...4)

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
                    }

                    Button("Đặt lại mặc định", role: .destructive) {
                        app.updateSourceDesign(nil, for: source.id)
                        app.showHUD("Đã đặt lại thiết kế nguồn")
                        dismiss()
                    }
                }
            }
            .navigationTitle("Thiết kế nguồn")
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
                    .fontWeight(.semibold)
                }
            }
            .onAppear(perform: loadCurrent)
        }
    }

    private var previewCard: some View {
        let accent = Color(hex: accentHex)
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
        let titleFont: Font = {
            switch fontStyle {
            case "editorialSerif": return .system(.title2, design: .serif).weight(.semibold)
            case "rounded": return .system(.title2, design: .rounded).weight(.bold)
            case "monoTech": return .system(.title3, design: .monospaced).weight(.semibold)
            default: return .title2.weight(.bold)
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: iconSymbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.contrastingInk(forHex: accentHex))
                    .frame(width: 36, height: 36)
                    .background(accent, in: RoundedRectangle(cornerRadius: max(8, cornerRadius * 0.5), style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name)
                        .font(titleFont)
                        .foregroundStyle(inkColor)
                        .lineLimit(1)
                    if !tagline.isEmpty {
                        Text(tagline)
                            .font(.caption)
                            .foregroundStyle(inkColor.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                Spacer()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bgColor, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(accent.opacity(0.32), lineWidth: 0.85)
        )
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
    }

    private func loadCurrent() {
        let d = source.design
        tagline = d?.tagline ?? ""
        iconSymbol = d?.iconSymbol ?? (source.catalog.first?.symbol ?? "sparkles")
        accentHex = d?.accentHex ?? "#177A94"
        backgroundHex = d?.backgroundHex ?? ""
        surfaceHex = d?.surfaceHex ?? ""
        colorScheme = d?.colorScheme ?? "auto"
        fontStyle = d?.fontStyle ?? "cleanSans"
        cardStyle = d?.cardStyle ?? "glass"
        headerStyle = d?.headerStyle ?? "floating"
        defaultLayout = d?.defaultLayout ?? "auto"
        gridColumns = d?.gridColumns ?? 2
        posterAspect = d?.posterAspect ?? "poster"
        heroBannerURL = d?.heroBannerURL ?? ""
        cornerRadius = d?.cornerRadius ?? 20
    }

    private func buildTheme() -> SourceDesignTheme {
        let existing = source.design
        let cleanTagline = tagline.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBg = backgroundHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSurf = surfaceHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBanner = heroBannerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return SourceDesignTheme(
            eyebrow: existing?.eyebrow,
            tagline: cleanTagline.isEmpty ? nil : cleanTagline,
            iconSymbol: iconSymbol,
            accentHex: accentHex,
            secondaryAccentHex: existing?.secondaryAccentHex,
            backgroundHex: cleanBg.isEmpty ? nil : cleanBg,
            surfaceHex: cleanSurf.isEmpty ? nil : cleanSurf,
            inkHex: existing?.inkHex,
            fontStyle: fontStyle,
            cardStyle: cardStyle,
            defaultLayout: defaultLayout,
            headerStyle: headerStyle,
            colorScheme: colorScheme == "auto" ? nil : colorScheme,
            gridColumns: gridColumns,
            posterAspect: posterAspect,
            heroBannerURL: cleanBanner.isEmpty ? nil : cleanBanner,
            cornerRadius: cornerRadius
        )
    }

    private func applyDesign() {
        app.updateSourceDesign(buildTheme(), for: source.id)
        app.showHUD("Đã lưu thiết kế \(source.name)")
    }

    private func exportManifestJSON() {
        var copy = source
        copy.design = buildTheme()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(copy), let json = String(data: data, encoding: .utf8) {
            UIPasteboard.general.string = json
            app.showHUD("Đã sao chép cấu hình nguồn")
        }
    }
}

// MARK: - Merged Hub Template & Source Picker Sheet

struct MergedHubConfigSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var draftSelectedIDs: Set<String> = []
    @State private var newGroupName: String = ""
    @State private var didInit = false

    private var allVisibleIDs: Set<String> {
        Set(app.visibleSources.map(\.id.rawValue))
    }

    private var trimmedGroupName: String {
        newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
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
                                            Text("\(group.sourceIDs.count) nguồn")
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
                        let included = draftSelectedIDs.contains(src.id.rawValue)
                        let sym = src.design?.iconSymbol ?? (src.catalog.first?.symbol ?? "antenna.radiowaves.left.and.right")
                        Button {
                            HapticTap.selection()
                            toggleSourceInMerge(src.id.rawValue)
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
                                    Text("\(src.catalog.count) mục")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                    }
                } header: {
                    Text("Nguồn tham gia (\(draftSelectedIDs.count)/\(app.visibleSources.count))")
                } footer: {
                    if draftSelectedIDs.isEmpty {
                        Text("Hãy chọn ít nhất 1 nguồn để áp dụng hoặc lưu thành nhóm gộp.")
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
                        app.saveCustomMergeGroup(name: name, sourceIDs: draftSelectedIDs)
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
            .navigationTitle("Gộp nguồn")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !didInit else { return }
                didInit = true
                if let gid = app.activeMergeGroupID,
                   let grp = app.customMergeGroups.first(where: { $0.id == gid }) {
                    draftSelectedIDs = Set(grp.sourceIDs).intersection(allVisibleIDs)
                } else if !app.mergedSourceIDs.isEmpty {
                    draftSelectedIDs = app.mergedSourceIDs.intersection(allVisibleIDs)
                } else {
                    draftSelectedIDs = allVisibleIDs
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
        .presentationDetents([.medium, .large])
    }

    private func toggleSourceInMerge(_ rawID: String) {
        if draftSelectedIDs.contains(rawID) {
            draftSelectedIDs.remove(rawID)
        } else {
            draftSelectedIDs.insert(rawID)
        }
        syncDraftToAppIfValid()
    }

    private func syncDraftToAppIfValid() {
        guard !draftSelectedIDs.isEmpty else { return }
        app.activeMergeGroupID = nil
        app.mergedSourceIDs = draftSelectedIDs
        app.persistSoon()
    }

    private func applyDraftAndDismiss() {
        if !draftSelectedIDs.isEmpty {
            app.mergedSourceIDs = draftSelectedIDs
            app.isMergedHome = true
            app.persistSoon()
        }
        dismiss()
    }
}
