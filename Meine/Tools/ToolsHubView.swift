import SwiftUI
import UIKit

// MARK: - Tools Hub Routes & Catalog Metadata

enum ToolsHubRoute: String, Hashable, Identifiable {
    // Âm thanh & Nhạc (MP3tag)
    case musicTagEditor
    case musicAutoMatch
    case musicLibraryCheckup
    case lyricsEditor

    // Video & Chuyển đổi
    case videoAudioExtractor
    case videoTools
    case mediaConverter
    case mediaCompression
    case gifStudio

    // Quản lý File & Truyền tải
    case fileManager
    case trash
    case wifiServer

    var id: String { rawValue }
}

private enum ToolsHubCategory: String, CaseIterable, Identifiable {
    case musicAndMP3Tag = "Âm thanh & Nhạc · MP3tag"
    case videoAndMedia = "Video & Chuyển đổi"
    case filesAndTransfer = "Quản lý File & Truyền tải"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .musicAndMP3Tag: return "music.note.list"
        case .videoAndMedia: return "film.stack"
        case .filesAndTransfer: return "externaldrive.fill"
        }
    }

    var tint: Color {
        switch self {
        case .musicAndMP3Tag: return Color(hex: "#EC4899")
        case .videoAndMedia: return Color(hex: "#8B5CF6")
        case .filesAndTransfer: return Color(hex: "#0EA5E9")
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
        // 1. Âm thanh & Nhạc · MP3tag
        ToolsHubItem(
            route: .musicTagEditor,
            category: .musicAndMP3Tag,
            title: "Sửa thẻ nhạc · MP3tag",
            subtitle: "Sửa ID3/M4A hàng loạt, bìa, lời, tách/đổi tên tệp",
            symbol: "tag.fill",
            tint: Color(hex: "#EC4899"),
            keywords: "mp3tag id3 m4a tag editor metadata cover artwork rename batch sua the nhac"
        ),
        ToolsHubItem(
            route: .musicAutoMatch,
            category: .musicAndMP3Tag,
            title: "Nhận diện & Tự điền thẻ",
            subtitle: "ShazamKit quét tệp/micro & tìm ảnh bìa HD",
            symbol: "shazam.logo.fill",
            tint: Color(hex: "#0EA5E9"),
            keywords: "shazam shazamkit fingerprint auto match recognize identify cover art itunes nhan dien bai hat"
        ),
        ToolsHubItem(
            route: .musicLibraryCheckup,
            category: .musicAndMP3Tag,
            title: "Kiểm tra thư viện nhạc",
            subtitle: "Tìm bài thiếu thẻ, thiếu bìa & phát hiện trùng lặp",
            symbol: "checkmark.shield.fill",
            tint: Color(hex: "#10B981"),
            keywords: "checkup library missing tags duplicates audit kiem tra thu vien trung lap"
        ),
        ToolsHubItem(
            route: .lyricsEditor,
            category: .musicAndMP3Tag,
            title: "Biên tập Lyrics",
            subtitle: "Chỉnh sửa lời LRC đồng bộ & nhúng vào tệp nhạc",
            symbol: "music.quarternote.3",
            tint: Color(hex: "#F43F5E"),
            keywords: "lyrics lrc editor audio music loi bai hat"
        ),

        // 2. Video & Chuyển đổi
        ToolsHubItem(
            route: .videoAudioExtractor,
            category: .videoAndMedia,
            title: "Tách nhạc từ Video",
            subtitle: "Xuất M4A/WAV & tự cắt 3 giây cuối (outro)",
            symbol: "waveform.path.badge.plus",
            tint: Color(hex: "#F97316"),
            keywords: "extract audio video to mp3 m4a wav outro trim tach nhac tu video"
        ),
        ToolsHubItem(
            route: .videoTools,
            category: .videoAndMedia,
            title: "Công cụ Video Offline",
            subtitle: "FPS, HDR, ghép, đảo ngược, nén, Live Photo",
            symbol: "film.stack",
            tint: Color(hex: "#8B5CF6"),
            keywords: "video fps hdr merge reverse compress live photo offline"
        ),
        ToolsHubItem(
            route: .mediaConverter,
            category: .videoAndMedia,
            title: "Cắt/Ghép & Chuyển đổi",
            subtitle: "Chuyển định dạng video & âm thanh cục bộ",
            symbol: "scissors",
            tint: Color(hex: "#A855F7"),
            keywords: "trim merge convert mp4 mp3 m4a wav audio media converter cat ghep"
        ),
        ToolsHubItem(
            route: .mediaCompression,
            category: .videoAndMedia,
            title: "Nén ảnh & PDF",
            subtitle: "Giảm dung lượng ảnh & tài liệu nhanh gọn",
            symbol: "doc.zipper",
            tint: Color(hex: "#EF4444"),
            keywords: "compress image pdf jpeg heic png resize nen giam dung luong"
        ),
        ToolsHubItem(
            route: .gifStudio,
            category: .videoAndMedia,
            title: "Studio GIF",
            subtitle: "Ảnh/Video → GIF động & tách khung PNG",
            symbol: "photo.stack",
            tint: Color(hex: "#14B8A6"),
            keywords: "gif studio animate frames video to gif extract png tao gif tach khung"
        ),

        // 3. Quản lý File & Truyền tải
        ToolsHubItem(
            route: .fileManager,
            category: .filesAndTransfer,
            title: "Trình quản lý File",
            subtitle: "Duyệt, giải nén ZIP/RAR/7Z & quản lý tệp cục bộ",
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
                    Text("Hộp công cụ Media & File")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(ink)
                    Text("Gọn nhẹ")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.16), in: Capsule())
                        .foregroundStyle(.green)
                }
                Text("Sửa thẻ nhạc MP3tag, nhận diện ShazamKit, tách nhạc từ video, chuyển đổi media & quản lý tệp cục bộ.")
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
            TextField("Tìm công cụ (MP3tag, Shazam, tách nhạc, GIF, File…)", text: $searchQuery)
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
        // Âm thanh & Nhạc · MP3tag
        case .musicTagEditor:
            MusicTagEditorView()
        case .musicAutoMatch:
            MusicAutoMatchView()
        case .musicLibraryCheckup:
            MusicLibraryCheckupView()
        case .lyricsEditor:
            if let builder = lyricsEditorDestination {
                builder()
            } else {
                ToolModuleStandbyView(
                    title: "Biên tập Lyrics",
                    symbol: "music.note.list",
                    tint: Color(hex: "#EC4899"),
                    description: "Chỉnh sửa lời bài hát đồng bộ thời gian LRC và nhúng thẳng vào tệp nhạc."
                )
            }

        // Video & Chuyển đổi
        case .videoAudioExtractor:
            VideoAudioExtractorView()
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
        case .mediaCompression:
            MediaCompressionToolView()
        case .gifStudio:
            GIFStudioToolView()

        // Quản lý File & Truyền tải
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
