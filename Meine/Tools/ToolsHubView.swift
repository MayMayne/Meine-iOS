import SwiftUI
import UIKit

// MARK: - Tools Hub Routes & Catalog Metadata

enum ToolsHubRoute: String, Hashable, Identifiable {
    // Ảnh & PDF
    case subjectCutout
    case gridCrop
    case mediaCompression
    case watermark
    case gifStudio
    case exifInspector

    // Video & Âm thanh
    case videoTools
    case mediaConverter
    case lyricsEditor

    // Quản lý File & Truyền tải
    case fileManager
    case trash
    case wifiServer

    // Mã QR & Công cụ Dev
    case qrStudio
    case jsonViewer
    case markdownKaTeX
    case sqliteBrowser

    var id: String { rawValue }
}

private enum ToolsHubCategory: String, CaseIterable, Identifiable {
    case imageAndPDF = "Ảnh & PDF"
    case videoAndAudio = "Video & Âm thanh"
    case filesAndTransfer = "Quản lý File & Truyền tải"
    case qrAndDeveloper = "Mã QR & Công cụ Dev"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .imageAndPDF: return "photo.on.rectangle.angled"
        case .videoAndAudio: return "play.rectangle.on.rectangle"
        case .filesAndTransfer: return "externaldrive.fill"
        case .qrAndDeveloper: return "wrench.and.screwdriver.fill"
        }
    }

    var tint: Color {
        switch self {
        case .imageAndPDF: return Color(hex: "#E86C52")
        case .videoAndAudio: return Color(hex: "#8B5CF6")
        case .filesAndTransfer: return Color(hex: "#0EA5E9")
        case .qrAndDeveloper: return Color(hex: "#10B981")
        }
    }
}

private struct ToolsHubItem: Identifiable {
    let route: ToolsHubRoute
    let category: ToolsHubCategory
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let keywords: String

    var id: ToolsHubRoute { route }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        return title.lowercased().contains(q)
            || subtitle.lowercased().contains(q)
            || keywords.lowercased().contains(q)
            || category.rawValue.lowercased().contains(q)
    }
}

private enum ToolsHubCatalog {
    static let allItems: [ToolsHubItem] = [
        // 1. Ảnh & PDF
        ToolsHubItem(
            route: .subjectCutout,
            category: .imageAndPDF,
            title: "Cắt chủ thể AI",
            subtitle: "Tách nền PNG trong suốt bằng Vision",
            symbol: "person.and.background.dotted",
            tint: Color(hex: "#EC4899"),
            keywords: "cutout remove background png transparent vision ai tach nen chu the"
        ),
        ToolsHubItem(
            route: .gridCrop,
            category: .imageAndPDF,
            title: "Cắt lưới",
            subtitle: "Chia 2×2, 3×3, 3×1 & lưới tùy chỉnh",
            symbol: "square.grid.3x3",
            tint: Color(hex: "#F59E0B"),
            keywords: "grid crop split tiles instagram cat luoi anh"
        ),
        ToolsHubItem(
            route: .mediaCompression,
            category: .imageAndPDF,
            title: "Nén ảnh & PDF",
            subtitle: "Giảm dung lượng JPEG, HEIC, PNG & PDF",
            symbol: "doc.zipper",
            tint: Color(hex: "#EF4444"),
            keywords: "compress image pdf jpeg heic png dpi resize nen giam dung luong"
        ),
        ToolsHubItem(
            route: .watermark,
            category: .imageAndPDF,
            title: "Chèn Watermark",
            subtitle: "Đóng dấu chữ/logo, phủ chéo & lưu mẫu",
            symbol: "signature",
            tint: Color(hex: "#6366F1"),
            keywords: "watermark logo text tiled preset batch dong dau ban quyen"
        ),
        ToolsHubItem(
            route: .gifStudio,
            category: .imageAndPDF,
            title: "Studio GIF",
            subtitle: "Ảnh/Video → GIF & tách khung PNG",
            symbol: "photo.stack",
            tint: Color(hex: "#14B8A6"),
            keywords: "gif studio animate frames video to gif extract png tao gif tach khung"
        ),
        ToolsHubItem(
            route: .exifInspector,
            category: .imageAndPDF,
            title: "Xem EXIF/GPS",
            subtitle: "Đọc thông số máy ảnh & xóa sạch GPS",
            symbol: "camera.aperture",
            tint: Color(hex: "#F97316"),
            keywords: "exif gps metadata privacy strip location camera lens xoa thong tin anh"
        ),

        // 2. Video & Âm thanh
        ToolsHubItem(
            route: .videoTools,
            category: .videoAndAudio,
            title: "Công cụ Video Offline",
            subtitle: "FPS, HDR, ghép, đảo ngược, nén, Live Photo",
            symbol: "film.stack",
            tint: Color(hex: "#8B5CF6"),
            keywords: "video fps hdr merge reverse compress live photo offline"
        ),
        ToolsHubItem(
            route: .mediaConverter,
            category: .videoAndAudio,
            title: "Cắt/Ghép & Chuyển đổi",
            subtitle: "Chuyển định dạng video & âm thanh",
            symbol: "scissors",
            tint: Color(hex: "#A855F7"),
            keywords: "trim merge convert mp4 mp3 m4a wav audio media converter cat ghep"
        ),
        ToolsHubItem(
            route: .lyricsEditor,
            category: .videoAndAudio,
            title: "Biên tập Lyrics",
            subtitle: "Chỉnh sửa lời bài hát & mốc thời gian",
            symbol: "music.note.list",
            tint: Color(hex: "#EC4899"),
            keywords: "lyrics lrc editor audio music loi bai hat"
        ),

        // 3. Quản lý File & Truyền tải
        ToolsHubItem(
            route: .fileManager,
            category: .filesAndTransfer,
            title: "Trình quản lý File",
            subtitle: "Duyệt, giải nén & quản lý tệp cục bộ",
            symbol: "folder.fill",
            tint: Color(hex: "#0EA5E9"),
            keywords: "file manager browser zip archive folder documents quan ly tep"
        ),
        ToolsHubItem(
            route: .trash,
            category: .filesAndTransfer,
            title: "Thùng rác (30 ngày)",
            subtitle: "Khôi phục hoặc dọn tệp đã xóa tạm",
            symbol: "trash.fill",
            tint: Color(hex: "#64748B"),
            keywords: "trash recycle bin restore delete 30 days thung rac khoi phuc"
        ),
        ToolsHubItem(
            route: .wifiServer,
            category: .filesAndTransfer,
            title: "Máy chủ Wi-Fi / WebDAV",
            subtitle: "Truyền tệp tốc độ cao qua mạng LAN",
            symbol: "wifi",
            tint: Color(hex: "#0284C7"),
            keywords: "wifi webdav http lan server transfer upload download may chu"
        ),

        // 4. Mã QR & Công cụ Dev
        ToolsHubItem(
            route: .qrStudio,
            category: .qrAndDeveloper,
            title: "Tạo & Quét mã QR",
            subtitle: "Tạo QR kèm logo & quét camera/ảnh",
            symbol: "qrcode.viewfinder",
            tint: Color(hex: "#10B981"),
            keywords: "qr code generator scanner wifi vcard camera barcode ma qr"
        ),
        ToolsHubItem(
            route: .jsonViewer,
            category: .qrAndDeveloper,
            title: "Xem JSON",
            subtitle: "Cây tương tác, kiểm tra lỗi, Prettify/Minify",
            symbol: "curlybraces",
            tint: Color(hex: "#3B82F6"),
            keywords: "json viewer tree formatter minify prettify jsonpath validate"
        ),
        ToolsHubItem(
            route: .markdownKaTeX,
            category: .qrAndDeveloper,
            title: "Markdown + KaTeX",
            subtitle: "Đọc GFM & công thức LaTeX 100% Offline",
            symbol: "function",
            tint: Color(hex: "#06B6D4"),
            keywords: "markdown md katex latex math formula table preview split"
        ),
        ToolsHubItem(
            route: .sqliteBrowser,
            category: .qrAndDeveloper,
            title: "Trình xem SQLite",
            subtitle: "Duyệt bảng Read-Only, truy vấn SQL & CSV",
            symbol: "cylinder.split.1x2.fill",
            tint: Color(hex: "#16A34A"),
            keywords: "sqlite db database sql query table schema csv json browser"
        )
    ]
}

// MARK: - Tools Hub Root & Embeddable View

struct ToolsHubView: View {
    var embedInNavigationStack: Bool = true
    var videoToolsDestination: (() -> AnyView)? = nil
    var mediaConverterDestination: (() -> AnyView)? = nil
    var fileManagerDestination: (() -> AnyView)? = nil
    var trashDestination: (() -> AnyView)? = nil
    var wifiServerDestination: (() -> AnyView)? = nil
    var lyricsEditorDestination: (() -> AnyView)? = nil

    @Environment(AppModel.self) private var app: AppModel?
    @State private var navigationPath: [ToolsHubRoute] = []
    @State private var searchQuery: String = ""

    init(
        embedInNavigationStack: Bool = true,
        videoToolsDestination: (() -> AnyView)? = nil,
        mediaConverterDestination: (() -> AnyView)? = nil,
        fileManagerDestination: (() -> AnyView)? = nil,
        trashDestination: (() -> AnyView)? = nil,
        wifiServerDestination: (() -> AnyView)? = nil,
        lyricsEditorDestination: (() -> AnyView)? = nil
    ) {
        self.embedInNavigationStack = embedInNavigationStack
        self.videoToolsDestination = videoToolsDestination
        self.mediaConverterDestination = mediaConverterDestination
        self.fileManagerDestination = fileManagerDestination
        self.trashDestination = trashDestination
        self.wifiServerDestination = wifiServerDestination
        self.lyricsEditorDestination = lyricsEditorDestination
    }

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }
    private var ink: Color { app?.theme.inkColor ?? .primary }
    private var secondaryInk: Color { app?.theme.secondaryInkColor ?? .secondary }
    private var cardRadius: CGFloat { app?.theme.cardCornerRadius ?? 20 }
    private var controlRadius: CGFloat { app?.theme.controlCornerRadius ?? 12 }

    var body: some View {
        if embedInNavigationStack {
            NavigationStack(path: $navigationPath) {
                hubScrollContent
                    .navigationTitle("Công cụ")
                    .navigationBarTitleDisplayMode(.large)
                    .navigationDestination(for: ToolsHubRoute.self) { route in
                        destinationView(for: route)
                    }
            }
            .toolbar(.hidden, for: .tabBar)
        } else {
            hubScrollContent
                .navigationTitle("Công cụ")
                .navigationBarTitleDisplayMode(.large)
                .navigationDestination(for: ToolsHubRoute.self) { route in
                    destinationView(for: route)
                }
        }
    }

    private struct CategoryGroup: Identifiable {
        var id: String { category.id }
        let category: ToolsHubCategory
        let items: [ToolsHubItem]
    }

    private var hubScrollContent: some View {
        let filteredItems = ToolsHubCatalog.allItems.filter { $0.matches(searchQuery) }
        let groupedCategories: [CategoryGroup] = ToolsHubCategory.allCases.compactMap { category in
            let matches = filteredItems.filter { $0.category == category }
            return matches.isEmpty ? nil : CategoryGroup(category: category, items: matches)
        }
        let columns = [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ]

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroHeaderCard

                searchBar

                if groupedCategories.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(secondaryInk)
                        Text("Không tìm thấy công cụ phù hợp với \"\(searchQuery)\"")
                            .font(.subheadline)
                            .foregroundStyle(secondaryInk)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(32)
                    .meineSurface(.scrollCard, cornerRadius: cardRadius)
                } else {
                    ForEach(groupedCategories) { group in
                        let category = group.category
                        let items = group.items
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Image(systemName: category.symbol)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(category.tint)
                                Text(category.rawValue)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(ink)
                                Spacer()
                                Text("\(items.count)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(category.tint.opacity(0.14), in: Capsule())
                                    .foregroundStyle(category.tint)
                            }
                            .padding(.horizontal, 2)

                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(items) { item in
                                    NavigationLink(value: item.route) {
                                        toolCard(item)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .contentMargins(.bottom, (app?.activeAudioItem != nil) ? 156 : 96, for: .scrollContent)
        .trackTabBarScroll()
        .onScrollPhaseChange { _, phase in
            ScrollMotionGate.shared.isScrolling = phase.isScrolling
        }
        .onDisappear {
            ScrollMotionGate.shared.isScrolling = false
        }
    }

    private var heroHeaderCard: some View {
        HStack(spacing: 14) {
            MeineIconBadge(
                systemName: "wrench.and.screwdriver.fill",
                tint: accent,
                size: 46,
                cornerRadius: controlRadius + 2
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("Hộp công cụ Offline")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(ink)
                    Text("100% cục bộ")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.16), in: Capsule())
                        .foregroundStyle(.green)
                }
                Text("Xử lý ảnh, PDF, GIF, QR, EXIF, JSON, Markdown & SQLite ngay trên máy — không gửi dữ liệu lên mạng.")
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: cardRadius)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(secondaryInk)
            TextField("Tìm công cụ (PDF, QR, GIF, EXIF, JSON, SQLite…)", text: $searchQuery)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(secondaryInk)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .meineSurface(.capsule, cornerRadius: 16)
    }

    private func toolCard(_ item: ToolsHubItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                MeineIconBadge(
                    systemName: item.symbol,
                    tint: item.tint,
                    size: 38,
                    cornerRadius: controlRadius
                )
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(secondaryInk.opacity(0.65))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: cardRadius)
    }

    @ViewBuilder
    private func destinationView(for route: ToolsHubRoute) -> some View {
        switch route {
        // Ảnh & PDF
        case .subjectCutout:
            SubjectCutoutToolView()
        case .gridCrop:
            GridCropToolView()
        case .mediaCompression:
            MediaCompressionToolView()
        case .watermark:
            WatermarkToolView()
        case .gifStudio:
            GIFStudioToolView()
        case .exifInspector:
            ExifInspectorToolView()

        // Video & Âm thanh (cross-module injectable)
        case .videoTools:
            if let builder = videoToolsDestination {
                builder()
            } else {
                ToolModuleStandbyView(
                    title: "Công cụ Video Offline",
                    symbol: "film.stack",
                    tint: Color(hex: "#8B5CF6"),
                    description: "Đổi FPS, xử lý HDR, ghép/đảo ngược video, nén dung lượng và xuất Live Photo cục bộ."
                )
            }
        case .mediaConverter:
            if let builder = mediaConverterDestination {
                builder()
            } else {
                ToolModuleStandbyView(
                    title: "Cắt/Ghép & Chuyển đổi Media",
                    symbol: "scissors",
                    tint: Color(hex: "#A855F7"),
                    description: "Cắt đoạn, ghép nối và chuyển đổi định dạng video/âm thanh ngay trên thiết bị."
                )
            }
        case .lyricsEditor:
            if let builder = lyricsEditorDestination {
                builder()
            } else {
                ToolModuleStandbyView(
                    title: "Biên tập Lyrics",
                    symbol: "music.note.list",
                    tint: Color(hex: "#EC4899"),
                    description: "Chỉnh sửa lời bài hát đồng bộ thời gian LRC và tạo thẻ trích dẫn âm nhạc."
                )
            }

        // Quản lý File & Truyền tải (cross-module injectable)
        case .fileManager:
            if let builder = fileManagerDestination {
                builder()
            } else {
                ToolModuleStandbyView(
                    title: "Trình quản lý File",
                    symbol: "folder.fill",
                    tint: Color(hex: "#0EA5E9"),
                    description: "Duyệt tệp cục bộ, xem trước tài liệu và quản lý thư mục ngoại tuyến."
                )
            }
        case .trash:
            if let builder = trashDestination {
                builder()
            } else {
                ToolModuleStandbyView(
                    title: "Thùng rác (30 ngày)",
                    symbol: "trash.fill",
                    tint: Color(hex: "#64748B"),
                    description: "Lưu giữ tạm thời tệp đã xóa trong 30 ngày để khôi phục bất kỳ lúc nào."
                )
            }
        case .wifiServer:
            if let builder = wifiServerDestination {
                builder()
            } else {
                ToolModuleStandbyView(
                    title: "Máy chủ Wi-Fi / WebDAV",
                    symbol: "wifi",
                    tint: Color(hex: "#0284C7"),
                    description: "Chia sẻ và đồng bộ tệp hai chiều giữa iPhone/iPad và máy tính trong mạng LAN."
                )
            }

        // Mã QR & Công cụ Dev
        case .qrStudio:
            QRCodeStudioView()
        case .jsonViewer:
            JSONViewerToolView()
        case .markdownKaTeX:
            MarkdownKaTeXViewerView()
        case .sqliteBrowser:
            SQLiteBrowserToolView()
        }
    }
}

private struct ToolModuleStandbyView: View {
    let title: String
    let symbol: String
    let tint: Color
    let description: String

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            MeineIconBadge(systemName: symbol, tint: tint, size: 64, cornerRadius: 18)
            Text(title)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
            Text(description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Text("Sẵn sàng kết nối mô-đun liên kết trong Shell.")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .padding(20)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
    }
}
