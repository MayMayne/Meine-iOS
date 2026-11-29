import SwiftUI
import UIKit

// MARK: - Source Design Studio (Chủ nguồn tự do thiết kế giao diện nguồn & xuất Manifest JSON)

struct SourceDesignStudioSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var source: SourceManifest

    @State private var eyebrow: String = ""
    @State private var tagline: String = ""
    @State private var iconSymbol: String = "sparkles"
    @State private var accentHex: String = "#177A94"
    @State private var fontStyle: String = "editorialSerif"
    @State private var cardStyle: String = "editorial"
    @State private var defaultLayout: String = "auto"
    @State private var cornerRadius: Double = 22
    @State private var showJSONExport = false
    @State private var exportedJSON = ""

    private let layoutOptions: [(id: String, label: String, symbol: String)] = [
        ("auto", "Tự động thông minh", "wand.and.stars"),
        ("sdui", "SDUI JSON chủ nguồn", "curlybraces"),
        ("editorial", "Tạp chí Xyris (3D Deck)", "sparkles.rectangle.stack"),
        ("trackList", "Danh sách Nhạc / Tập gọn", "music.note.list"),
        ("grid2", "Lưới bìa 2 cột", "square.grid.2x2"),
        ("grid3", "Lưới bìa 3 cột", "square.grid.3x2")
    ]

    private let fontOptions: [(id: String, label: String)] = [
        ("editorialSerif", "Editorial Serif (Xyris)"),
        ("cleanSans", "SF Sans Hiện đại"),
        ("rounded", "SF Rounded Mềm mại"),
        ("monoTech", "Mono Kỹ thuật")
    ]

    private let cardOptions: [(id: String, label: String)] = [
        ("editorial", "Editorial Viền mảnh"),
        ("glass", "Liquid Glass Mờ"),
        ("compactList", "Danh sách tinh gọn"),
        ("minimal", "Tối giản không khung")
    ]

    private let symbolOptions = [
        "sparkles", "music.note", "books.vertical", "film", "rectangle.stack",
        "antenna.radiowaves.left.and.right", "headphones", "book.pages", "flame", "cloud.fill"
    ]

    private let accentPalette = [
        "#177A94", "#7C6CFF", "#10A37F", "#C96A42", "#2563EB",
        "#DB2777", "#D97706", "#0D9488", "#1E1E1E"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SheetFeedbackBanner()
                    previewCard
                } header: {
                    Text("Xem trước bản sắc nguồn")
                }

                Section("Nhận diện nguồn") {
                    TextField("Nhãn Eyebrow (VD: LOSSLESS AUDIO · DRIVE)", text: $eyebrow)
                        .textInputAutocapitalization(.characters)
                    TextField("Mô tả ngắn (Tagline)", text: $tagline)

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
                                        .background(picked ? Color(hex: accentHex) : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Biểu tượng nguồn \(sym)")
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
                                        .overlay(
                                            Circle()
                                                .strokeBorder(.white, lineWidth: picked ? 3 : 0)
                                        )
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color(hex: hex), lineWidth: picked ? 1.5 : 0)
                                                .padding(-3)
                                        )
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Màu nhấn \(hex)")
                                .accessibilityAddTraits(picked ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Bố cục & Kiểu chữ (Tự do Design)") {
                    Picker("Bố cục mặc định", selection: $defaultLayout) {
                        ForEach(layoutOptions, id: \.id) { opt in
                            Label(opt.label, systemImage: opt.symbol).tag(opt.id)
                        }
                    }

                    Picker("Phong cách chữ", selection: $fontStyle) {
                        ForEach(fontOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }

                    Picker("Kiểu thẻ nội dung", selection: $cardStyle) {
                        ForEach(cardOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }

                    HStack {
                        Text("Bo góc thẻ")
                        Spacer()
                        Text("\(Int(cornerRadius)) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $cornerRadius, in: 10...30, step: 2)
                        .tint(Color(hex: accentHex))
                }

                Section("Dành cho Chủ nguồn (Chia sẻ thiết kế JSON)") {
                    Button {
                        applyDesign()
                        exportManifestJSON()
                    } label: {
                        Label("Sao chép Manifest JSON (kèm Design & SDUI)", systemImage: "doc.on.doc")
                    }

                    Button("Đặt lại thiết kế mặc định", role: .destructive) {
                        app.updateSourceDesign(nil, for: source.id)
                        app.showHUD("Đã đặt lại thiết kế gốc cho \(source.name)")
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
        let titleFont: Font = {
            switch fontStyle {
            case "cleanSans": return .title2.weight(.bold)
            case "rounded": return .system(.title2, design: .rounded).weight(.bold)
            case "monoTech": return .system(.title3, design: .monospaced).weight(.semibold)
            default: return .system(.title2, design: .serif).weight(.medium)
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                XyrisEyebrowPill(
                    text: eyebrow.isEmpty ? "\(source.catalog.count) MỤC · NGUỒN ĐỘC LẬP" : eyebrow,
                    isLive: true,
                    accent: accent
                )
                Spacer()
                Image(systemName: iconSymbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(width: 34, height: 34)
                    .background(accent.opacity(0.14), in: Circle())
            }
            Text(source.name)
                .font(titleFont)
            if !tagline.isEmpty {
                Text(tagline)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(accent.opacity(0.25), lineWidth: 0.75)
        )
    }

    private func loadCurrent() {
        let d = source.design
        eyebrow = d?.eyebrow ?? ""
        tagline = d?.tagline ?? ""
        iconSymbol = d?.iconSymbol ?? (source.catalog.first?.symbol ?? "sparkles")
        accentHex = d?.accentHex ?? "#177A94"
        fontStyle = d?.fontStyle ?? "editorialSerif"
        cardStyle = d?.cardStyle ?? "editorial"
        defaultLayout = d?.defaultLayout ?? "auto"
        cornerRadius = d?.cornerRadius ?? 22
    }

    private func buildTheme() -> SourceDesignTheme {
        SourceDesignTheme(
            eyebrow: eyebrow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : eyebrow.trimmingCharacters(in: .whitespacesAndNewlines),
            tagline: tagline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : tagline.trimmingCharacters(in: .whitespacesAndNewlines),
            iconSymbol: iconSymbol,
            accentHex: accentHex,
            fontStyle: fontStyle,
            cardStyle: cardStyle,
            defaultLayout: defaultLayout,
            cornerRadius: cornerRadius
        )
    }

    private func applyDesign() {
        app.updateSourceDesign(buildTheme(), for: source.id)
        app.showHUD("Đã lưu thiết kế cho \(source.name)")
    }

    private func exportManifestJSON() {
        var copy = source
        copy.design = buildTheme()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(copy), let json = String(data: data, encoding: .utf8) {
            exportedJSON = json
            UIPasteboard.general.string = json
            app.showHUD("Đã chép Manifest JSON kèm thiết kế vào Clipboard")
        }
    }
}

// MARK: - Merged Hub Template & Source Picker Sheet (Chế độ Gộp Nguồn có Template cố định)

struct MergedHubConfigSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Chọn Template Gộp Nguồn cố định") {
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
                                    .foregroundStyle(selected ? .white : app.theme.filledAccentColor)
                                    .frame(width: 36, height: 36)
                                    .background(
                                        selected ? app.theme.filledAccentColor : app.theme.primaryColor.opacity(0.20),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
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

                Section {
                    let allIncluded = app.mergedSourceIDs.isEmpty
                    ForEach(app.visibleSources, id: \.id) { src in
                        let included = allIncluded || app.mergedSourceIDs.contains(src.id.rawValue)
                        Button {
                            HapticTap.selection()
                            toggleSourceInMerge(src.id.rawValue)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(included ? app.theme.filledAccentColor : .secondary)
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
                        }
                    }
                } header: {
                    Text("Nguồn tham gia chế độ Gộp")
                } footer: {
                    Text("Khi không gộp, mỗi nguồn giữ nguyên thiết kế độc lập riêng. Chế độ Gộp áp dụng đúng Template bạn chọn để tìm kiếm xuyên nguồn nhanh và gọn gàng.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Gộp nguồn & Template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func toggleSourceInMerge(_ rawID: String) {
        let allIDs = Set(app.visibleSources.map(\.id.rawValue))
        var next = app.mergedSourceIDs.isEmpty ? allIDs : app.mergedSourceIDs
        if next.contains(rawID) {
            if next.count > 1 { next.remove(rawID) }
        } else {
            next.insert(rawID)
        }
        app.mergedSourceIDs = next == allIDs ? [] : next
        app.persistSoon()
    }
}
