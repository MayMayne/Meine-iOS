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
    case musicAndMP3Tag = "Nhạc & Lyrics"
    case videoAndMedia = "Video & Media"
    case filesAndTransfer = "Tệp & Mạng LAN"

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
        // 1. Nhạc & Lyrics
        ToolsHubItem(
            route: .musicTagEditor,
            category: .musicAndMP3Tag,
            title: "Thẻ nhạc & Bìa HD",
            subtitle: "ID3/M4A · Đổi tên · Bìa",
            symbol: "tag.fill",
            tint: Color(hex: "#EC4899"),
            keywords: "mp3tag id3 m4a tag editor metadata cover artwork rename batch sua the nhac"
        ),
        ToolsHubItem(
            route: .musicAutoMatch,
            category: .musicAndMP3Tag,
            title: "Nhận diện bài hát",
            subtitle: "Micro · Quét tệp · Bìa HD",
            symbol: "shazam.logo.fill",
            tint: Color(hex: "#0EA5E9"),
            keywords: "shazam shazamkit fingerprint auto match recognize identify cover art itunes nhan dien bai hat"
        ),
        ToolsHubItem(
            route: .musicLibraryCheckup,
            category: .musicAndMP3Tag,
            title: "Kiểm tra kho nhạc",
            subtitle: "Thiếu thẻ · Dọn trùng lặp",
            symbol: "checkmark.shield.fill",
            tint: Color(hex: "#10B981"),
            keywords: "checkup library missing tags duplicates audit kiem tra thu vien trung lap"
        ),
        ToolsHubItem(
            route: .lyricsEditor,
            category: .musicAndMP3Tag,
            title: "Biên tập Lyrics",
            subtitle: "Chỉnh LRC · Nhúng vào bài",
            symbol: "music.quarternote.3",
            tint: Color(hex: "#F43F5E"),
            keywords: "lyrics lrc editor audio music loi bai hat"
        ),

        // 2. Video & Media
        ToolsHubItem(
            route: .videoAudioExtractor,
            category: .videoAndMedia,
            title: "Tách nhạc từ Video",
            subtitle: "Xuất M4A/WAV · Cắt outro",
            symbol: "waveform.path.badge.plus",
            tint: Color(hex: "#F97316"),
            keywords: "extract audio video to mp3 m4a wav outro trim tach nhac tu video"
        ),
        ToolsHubItem(
            route: .videoTools,
            category: .videoAndMedia,
            title: "Studio Video",
            subtitle: "FPS · HDR · Ghép · Trích SRT",
            symbol: "film.stack",
            tint: Color(hex: "#8B5CF6"),
            keywords: "video fps hdr merge reverse compress live photo srt subtitle offline"
        ),
        ToolsHubItem(
            route: .mediaConverter,
            category: .videoAndMedia,
            title: "Cắt, Ghép & Đổi định dạng",
            subtitle: "Âm thanh · Video · Ảnh",
            symbol: "scissors",
            tint: Color(hex: "#A855F7"),
            keywords: "trim merge convert mp4 mp3 m4a wav audio image media converter cat ghep nen"
        ),
        ToolsHubItem(
            route: .gifStudio,
            category: .videoAndMedia,
            title: "Studio GIF",
            subtitle: "Video/Ảnh ↔ GIF · Tách PNG",
            symbol: "photo.stack",
            tint: Color(hex: "#14B8A6"),
            keywords: "gif studio animate frames video to gif extract png tao gif tach khung"
        ),

        // 3. Tệp & Mạng LAN
        ToolsHubItem(
            route: .fileManager,
            category: .filesAndTransfer,
            title: "Quản lý tệp",
            subtitle: "Thư mục · ZIP / RAR / 7Z",
            symbol: "folder.fill",
            tint: Color(hex: "#0EA5E9"),
            keywords: "file manager browser zip archive folder documents quan ly tep"
        ),
        ToolsHubItem(
            route: .wifiServer,
            category: .filesAndTransfer,
            title: "Wi-Fi / WebDAV",
            subtitle: "Truyền tệp qua mạng LAN",
            symbol: "wifi",
            tint: Color(hex: "#0284C7"),
            keywords: "wifi webdav http lan server transfer upload download may chu"
        ),
        ToolsHubItem(
            route: .trash,
            category: .filesAndTransfer,
            title: "Thùng rác",
            subtitle: "Khôi phục trong 30 ngày",
            symbol: "trash.fill",
            tint: Color(hex: "#64748B"),
            keywords: "trash recycle bin restore delete 30 days thung rac khoi phuc"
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
            GridItem(.flexible(), spacing: 11),
            GridItem(.flexible(), spacing: 11)
        ]

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                searchBar

                if groupedCategories.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(secondaryInk)
                        Text("Không tìm thấy \"\(searchQuery)\"")
                            .font(.subheadline)
                            .foregroundStyle(secondaryInk)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .meineSurface(.scrollCard, cornerRadius: cardRadius)
                } else {
                    ForEach(groupedCategories) { group in
                        let category = group.category
                        let items = group.items
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 7) {
                                Image(systemName: category.symbol)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(category.tint)
                                Text(category.rawValue)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(ink)
                                Spacer()
                            }
                            .padding(.horizontal, 2)

                            LazyVGrid(columns: columns, spacing: 11) {
                                ForEach(items) { item in
                                    NavigationLink(value: item.route) {
                                        toolCard(item)
                                    }
                                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.965))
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

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(secondaryInk)
            TextField("Tìm công cụ…", text: $searchQuery)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchQuery.isEmpty {
                Button {
                    withAnimation(MeineMotion.quickState) { searchQuery = "" }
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
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                MeineIconBadge(
                    systemName: item.symbol,
                    tint: item.tint,
                    size: 36,
                    cornerRadius: controlRadius
                )
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(secondaryInk.opacity(0.55))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(item.subtitle)
                    .font(.caption2)
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 106, alignment: .topLeading)
        .padding(13)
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
