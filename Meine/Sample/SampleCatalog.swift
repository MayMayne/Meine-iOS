import Foundation

enum SampleCatalog {
    static func bundledManifest() -> SourceManifest {
        SourceManifest(
            id: SourceID(rawValue: "meine.demo"),
            name: "Meine Studio",
            version: "2.1",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "DECENTRALIZED · 5 NATIVE ENGINES",
                tagline: "Nguồn mẫu minh họa khả năng tự do thiết kế SDUI & phong cách Editorial hiện dần.",
                iconSymbol: "sparkles",
                accentHex: "#177A94",
                fontStyle: "editorialSerif",
                cardStyle: "editorial",
                defaultLayout: "sdui",
                cornerRadius: 22
            ),
            upstreams: [UpstreamDescriptor(id: "local", kind: .local, config: .object(["path": .string("bundle")]))],
            mirrors: [],
            home: SDUINode.vStack(children: [
                .editorialHeader(
                    eyebrow: "MEINE STUDIO · 8 SAMPLES",
                    title: "Một không gian cho mọi trải nghiệm đọc, nghe & xem",
                    subtitle: "Mỗi nguồn sở hữu thiết kế SDUI riêng độc lập — chuyển nguồn phía trên hoặc bật Gộp nguồn khi cần tìm chung.",
                    align: "leading"
                ),
                .deckCarousel(itemIDs: ["film-song-bien", "novel-gio", "music-mua-nhe", "manga-mua", "short-01"]),
                .statBar(items: [
                    SDUIStatItem(label: "TRÌNH PHÁT", value: "5 Native"),
                    SDUIStatItem(label: "AUDIO", value: "Lossless · LRC"),
                    SDUIStatItem(label: "GPU", value: "Metal 120Hz")
                ]),
                .hStack(children: [
                    .segmentedPills(categories: ["Tất cả", "Truyện chữ", "Truyện tranh", "Nhạc", "Phim", "Shorts"]),
                    .filterSheetTrigger(label: "Lọc", tags: ["Cổ phong", "Lossless", "Webtoon", "9:16"])
                ], spacing: 10),
                .sectionHeader(indexLabel: "[01]", title: "Nổi bật hôm nay", subtitle: "Chọn bất kỳ nội dung nào để kiểm thử 5 trình đọc/phát native"),
                .parallaxBanner(itemID: "manga-mua", height: 126),
                .sectionHeader(indexLabel: "[02]", title: "Danh mục mẫu", subtitle: nil),
                .grid(columns: 2, children: [
                    .mediaCard(itemID: "novel-gio"),
                    .mediaCard(itemID: "manga-mua"),
                    .mediaCard(itemID: "music-mua-nhe"),
                    .mediaCard(itemID: "film-song-bien"),
                    .mediaCard(itemID: "film-short-lantern"),
                    .mediaCard(itemID: "short-01")
                ])
            ], spacing: 18),
            catalog: items
        )
    }

    static var items: [CatalogItem] {
        [
            novel, manga, music, cinema, shortFilm, shorts1, shorts2, shorts3
        ]
    }

    static let novel = CatalogItem(
        id: "novel-gio",
        title: "Gió qua hiên trúc",
        subtitle: "Truyện chữ mẫu kèm hội thoại SSML & từ viết tắt kiểm thử dịch AI 4 lớp.",
        kind: .novel,
        symbol: "text.book.closed",
        rating: 4.9,
        badge: "EPUB · AI",
        tags: ["Cổ phong", "Truyện chữ"],
        chapters: [
            TextChapter(id: "c1", title: "Chương 1: Hiên vắng", body: novelChapter1, volumeTitle: "Quyển 1: Mùa mưa"),
            TextChapter(id: "c2", title: "Chương 2: Mưa nhỏ", body: novelChapter2, volumeTitle: "Quyển 1: Mùa mưa")
        ],
        seriesID: "novel-gio",
        episode: 1,
        episodeTotal: 2
    )

    static let manga = CatalogItem(
        id: "manga-mua",
        title: "Mưa trên mái ngói",
        subtitle: "8 trang minh họa sẵn cho Webtoon 0px, Smart Invert Metal & Auto-Crop.",
        kind: .manga,
        symbol: "book.pages",
        rating: 4.8,
        badge: "WEBTOON",
        tags: ["Webtoon", "Truyện tranh"],
        pageURLs: [],
        seriesID: "manga-mua",
        episode: 1,
        episodeTotal: 1
    )

    static let music = CatalogItem(
        id: "music-mua-nhe",
        title: "Mưa nhẹ",
        subtitle: "Âm thanh tổng hợp Lossless WAV kèm lời TTML sáng từng âm tiết.",
        kind: .music,
        symbol: "music.note",
        rating: 4.9,
        badge: "TTML · EQ",
        tags: ["Lossless", "Nhạc"],
        lyrics: sampleTTML,
        duration: 12,
        artist: "Meine Acoustic",
        seriesID: "album-hien",
        episode: 1,
        episodeTotal: 1
    )

    static let cinema = CatalogItem(
        id: "film-song-bien",
        title: "Sóng biển",
        subtitle: "Phim mẫu sẵn phụ đề ASS/VTT, AirPlay, PiP & VideoToolbox/VLCKit.",
        kind: .cinema,
        symbol: "film",
        rating: 4.7,
        badge: "4K · SUB",
        tags: ["Phim"],
        subtitles: sampleVTT,
        duration: 120,
        seriesID: "film-song",
        episode: 1,
        episodeTotal: 2
    )

    static let shortFilm = CatalogItem(
        id: "film-short-lantern",
        title: "Đèn lồng cuối phố",
        subtitle: "Phim ngắn nối tiếp Sóng biển — hỗ trợ gom Playlist & Album.",
        kind: .shortFilm,
        symbol: "film.stack",
        rating: 4.6,
        badge: "SHORT FILM",
        tags: ["Phim"],
        duration: 90,
        seriesID: "film-song",
        episode: 2,
        episodeTotal: 2
    )

    static let shorts1 = CatalogItem(
        id: "short-01",
        title: "Hiên chiều",
        subtitle: "Khoảnh khắc 9:16 mở đầu chuỗi 3 tập theo chuẩn PineDrama.",
        kind: .shorts,
        symbol: "rectangle.portrait",
        rating: 4.8,
        badge: "9:16",
        tags: ["9:16", "Shorts"],
        duration: 15,
        seriesID: "shorts-hien",
        episode: 1,
        episodeTotal: 3
    )
    static let shorts2 = CatalogItem(
        id: "short-02",
        title: "Mái ngói sau mưa",
        subtitle: "Mưa vừa tạnh, mặt sân còn soi bóng mây.",
        kind: .shorts,
        symbol: "rectangle.portrait",
        rating: 4.8,
        badge: "9:16",
        tags: ["9:16", "Shorts"],
        duration: 15,
        seriesID: "shorts-hien",
        episode: 2,
        episodeTotal: 3
    )
    static let shorts3 = CatalogItem(
        id: "short-03",
        title: "Đèn cuối phố",
        subtitle: "Gió thổi tắt một ngọn, phố nhỏ chìm vào tĩnh lặng.",
        kind: .shorts,
        symbol: "rectangle.portrait",
        rating: 4.9,
        badge: "9:16",
        tags: ["9:16", "Shorts"],
        duration: 15,
        seriesID: "shorts-hien",
        episode: 3,
        episodeTotal: 3
    )

    static let novelChapter1 = """
    Hiên trúc vắng người từ lúc chiều. Gió đi qua khe cửa, mang theo mùi mưa còn chưa rơi.

    Chương 1 chỉ là một khoảng lặng. Có người ngồi xếp lại chồng sách, không đọc, chỉ nghe tiếng lá khẽ chạm vào mái ngói cũ.

    "Cậu còn ở lại không?" giọng nói rất nhỏ, như sợ làm vỡ mặt nước trong chén trà.

    Cậu gật đầu. Ngoài sân, một con chim vừa đáp xuống thành giếng rồi lại bay đi. Không có gì lớn xảy ra, và đó chính là điều cậu cần.
    """

    static let novelChapter2 = """
    Mưa nhỏ bắt đầu lúc không ai để ý. Từng giọt gõ lên mái, đều đặn, không vội vã.

    Cậu viết một dòng rồi xóa. Viết lại. Lần này giữ nguyên.

    "Ngày mai mình đi." Người kia nói, không nhìn cậu. "Ko phải vì giận. Chỉ là đường khác."

    Cậu muốn nói dc, nhưng nuốt lại. Mưa vẫn rơi ngoài hiên. Trong ngăn kéo có một chiếc khóa cũ, không còn chìa.
    """

    static let sampleTTML = """
    <tt xmlns="http://www.w3.org/ns/ttml">
      <body>
        <div>
          <p begin="00:00.40" end="00:03.10">
            <span begin="00:00.40">Mưa</span> <span begin="00:00.95">nhẹ</span> <span begin="00:01.60">rơi</span> <span begin="00:02.20">trên</span> <span begin="00:02.60">hiên</span>
          </p>
          <p begin="00:03.20" end="00:06.00">
            <span begin="00:03.20">Không</span> <span begin="00:03.80">cần</span> <span begin="00:04.40">nói</span> <span begin="00:05.10">thêm</span>
          </p>
          <p begin="00:06.20" end="00:09.00">
            <span begin="00:06.20">Gió</span> <span begin="00:06.90">biết</span> <span begin="00:07.60">đường</span> <span begin="00:08.30">về</span>
          </p>
          <p begin="00:09.10" end="00:11.80">
            <span begin="00:09.10">Mình</span> <span begin="00:09.60">ngồi</span> <span begin="00:10.20">đây</span> <span begin="00:10.80">thêm</span> <span begin="00:11.30">chút</span>
          </p>
        </div>
      </body>
    </tt>
    """

    static let sampleVTT = """
    WEBVTT

    00:00:01.000 --> 00:00:04.500
    Sóng vừa chạm bờ cát trắng.

    00:00:05.000 --> 00:00:08.500
    Không ai gọi tên mình giữa tiếng gió biển.
    """
}
