import Foundation

enum SampleCatalog {
    static let currentVersion = "2.9"
    static let sourceID = SourceID(rawValue: "meine.demo")

    static func bundledManifest() -> SourceManifest {
        SourceManifest(
            id: sourceID,
            name: "Khám phá",
            version: currentVersion,
            design: SourceDesignTheme(
                tagline: "Phim · Shorts · Truyện · Nhạc",
                iconSymbol: "sparkles",
                accentHex: "#5A67D8",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: "sdui",
                cornerRadius: 20
            ),
            upstreams: [],
            mirrors: [],
            home: .vStack(
                children: [
                    .segmentedPills(categories: ["Tất cả", "Shorts", "Phim", "Phim ngắn", "Truyện tranh", "Truyện chữ", "Nhạc"]),
                    .hero(itemIDs: ["film-bbb", "shortfilm-sintel", "manga-pc-01", "film-tos"], aspectRatio: 1.72),
                    .sectionHeader(indexLabel: nil, title: "Phim & Phim ngắn", subtitle: nil),
                    .grid(
                        columns: 2,
                        children: [
                            .mediaCard(itemID: "film-bbb"),
                            .mediaCard(itemID: "film-tos"),
                            .mediaCard(itemID: "shortfilm-sintel"),
                            .mediaCard(itemID: "shortfilm-coast")
                        ]
                    ),
                    .sectionHeader(indexLabel: nil, title: "Truyện tranh (Tiếng Việt)", subtitle: nil),
                    .grid(
                        columns: 2,
                        children: [
                            .mediaCard(itemID: "manga-pc-01"),
                            .mediaCard(itemID: "manga-pc-02"),
                            .mediaCard(itemID: "manga-pc-03")
                        ]
                    ),
                    .sectionHeader(indexLabel: nil, title: "Truyện chữ", subtitle: nil),
                    .grid(
                        columns: 2,
                        children: [
                            .mediaCard(itemID: "novel-tuyet"),
                            .mediaCard(itemID: "novel-kiem-dao")
                        ]
                    ),
                    .sectionHeader(indexLabel: nil, title: "Nhạc mẫu", subtitle: nil),
                    .trackList(itemIDs: ["music-dem-mua", "music-san-ga"], showArtwork: true)
                ],
                spacing: 18
            ),
            catalog: sampleItems()
        )
    }

    static func sampleItems() -> [CatalogItem] {
        [
            // MARK: - 1. Vertical Shorts 9:16 (Verified 720x1280 MP4 streams)
            CatalogItem(
                id: "short-palm-sunset",
                title: "Hoàng hôn rừng dừa",
                subtitle: "Ánh nắng cuối chiều xuyên qua hàng dừa nhiệt đới · 9:16",
                kind: .shorts,
                symbol: "play.rectangle.fill",
                streamURL: "https://assets.mixkit.co/videos/1170/1170-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/1170/1170-thumb-720-0.jpg",
                badge: "9:16",
                tags: ["Shorts", "Thiên nhiên"],
                duration: 15,
                artist: "@nhietdoi.film",
                seriesID: "nhiet-doi-bien-xanh",
                episode: 1,
                episodeTotal: 3
            ),
            CatalogItem(
                id: "short-turquoise-waves",
                title: "Sóng xanh từ trên cao",
                subtitle: "Flycam góc đứng sóng biển ngọc bích vỗ bờ cát trắng",
                kind: .shorts,
                symbol: "play.rectangle.fill",
                streamURL: "https://assets.mixkit.co/videos/51500/51500-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/51500/51500-thumb-720-0.jpg",
                badge: "9:16",
                tags: ["Shorts", "Biển"],
                duration: 15,
                artist: "@nhietdoi.film",
                seriesID: "nhiet-doi-bien-xanh",
                episode: 2,
                episodeTotal: 3
            ),
            CatalogItem(
                id: "short-wooden-pier",
                title: "Cầu gỗ giữa mặt hồ",
                subtitle: "Chiều tĩnh lặng bên bến gỗ soi bóng mây trời",
                kind: .shorts,
                symbol: "play.rectangle.fill",
                streamURL: "https://assets.mixkit.co/videos/1197/1197-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/1197/1197-thumb-720-0.jpg",
                badge: "9:16",
                tags: ["Shorts", "Chill"],
                duration: 14,
                artist: "@nhietdoi.film",
                seriesID: "nhiet-doi-bien-xanh",
                episode: 3,
                episodeTotal: 3
            ),
            CatalogItem(
                id: "short-mangrove-mountain",
                title: "Rừng đước & dãy núi",
                subtitle: "Lướt qua tán rừng ngập mặn hướng về chân núi xanh",
                kind: .shorts,
                symbol: "play.rectangle.fill",
                streamURL: "https://assets.mixkit.co/videos/51501/51501-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/51501/51501-thumb-720-0.jpg",
                badge: "9:16",
                tags: ["Shorts", "Khám phá"],
                duration: 15,
                artist: "@viet.wander",
                seriesID: "kham-pha-tu-nhien",
                episode: 1,
                episodeTotal: 2
            ),
            CatalogItem(
                id: "short-underwater-light",
                title: "Ánh sáng dưới làn nước",
                subtitle: "Những dải sáng khúc xạ nhảy múa trong làn nước trong",
                kind: .shorts,
                symbol: "play.rectangle.fill",
                streamURL: "https://assets.mixkit.co/videos/1280/1280-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/1280/1280-thumb-720-0.jpg",
                badge: "9:16",
                tags: ["Shorts", "Nghệ thuật"],
                duration: 12,
                artist: "@viet.wander",
                seriesID: "kham-pha-tu-nhien",
                episode: 2,
                episodeTotal: 2
            ),

            // MARK: - 2. Cinema (Verified Public Open-Movie HLS + MP4 Mirror + Vietnamese Subtitles)
            CatalogItem(
                id: "film-bbb",
                title: "Big Buck Bunny",
                subtitle: "Blender Foundation · Hoạt hình 3D",
                kind: .cinema,
                symbol: "film",
                streamURL: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8",
                coverURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/c/c5/Big_buck_bunny_poster_big.jpg/500px-Big_buck_bunny_poster_big.jpg",
                rating: 8.6,
                badge: "1080p",
                tags: ["Phim", "Hoạt hình"],
                mirrors: ["https://media.w3.org/2010/05/bunny/trailer.mp4"],
                subtitles: bbbSubtitles,
                duration: 596,
                seriesID: "open-movies",
                episode: 1,
                episodeTotal: 2
            ),
            CatalogItem(
                id: "film-tos",
                title: "Tears of Steel",
                subtitle: "Blender Foundation · Khoa học viễn tưởng",
                kind: .cinema,
                symbol: "film",
                streamURL: "https://test-streams.mux.dev/tos_ismc/main.m3u8",
                coverURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/7/70/Tos-poster.png/500px-Tos-poster.png",
                rating: 8.4,
                badge: "HD",
                tags: ["Phim", "Sci-Fi"],
                subtitles: tosSubtitles,
                duration: 734,
                seriesID: "open-movies",
                episode: 2,
                episodeTotal: 2
            ),

            // MARK: - 3. Short Films (Verified MP4 streams — supports Offline Download too!)
            CatalogItem(
                id: "shortfilm-sintel",
                title: "Sintel",
                subtitle: "Blender Foundation · Hành trình tìm rồng",
                kind: .shortFilm,
                symbol: "film.stack",
                streamURL: "https://download.blender.org/durian/trailer/sintel_trailer-720p.mp4",
                coverURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/8/8f/Sintel_poster.jpg/500px-Sintel_poster.jpg",
                rating: 9.1,
                badge: "720p",
                tags: ["Phim ngắn", "Giả tưởng"],
                mirrors: ["https://media.w3.org/2010/05/sintel/trailer.mp4"],
                subtitles: sintelSubtitles,
                duration: 52,
                seriesID: "short-cinema",
                episode: 1,
                episodeTotal: 2
            ),
            CatalogItem(
                id: "shortfilm-coast",
                title: "Bờ Biển Hoàng Hôn",
                subtitle: "Phim ngắn điện ảnh · 720p MP4",
                kind: .shortFilm,
                symbol: "film.stack",
                streamURL: "https://assets.mixkit.co/videos/41573/41573-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/41573/41573-thumb-720-0.jpg",
                rating: 8.5,
                badge: "MP4",
                tags: ["Phim ngắn", "Thiên nhiên"],
                duration: 24,
                seriesID: "short-cinema",
                episode: 2,
                episodeTotal: 2
            ),

            // MARK: - 4. Manga / Webcomic (Verified CC-BY 4.0 Vietnamese Pepper & Carrot Pages!)
            CatalogItem(
                id: "manga-pc-01",
                title: "Pepper & Carrot · Tập 1",
                subtitle: "Thuốc Bay · David Revoy (Tiếng Việt)",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P00.jpg",
                rating: 9.3,
                badge: "5p",
                tags: ["Truyện tranh", "Webtoon"],
                pageURLs: [
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P00.jpg",
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P01.jpg",
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P02.jpg",
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P03.jpg",
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P04.jpg"
                ],
                seriesID: "pepper-carrot-vi",
                episode: 1,
                episodeTotal: 3
            ),
            CatalogItem(
                id: "manga-pc-02",
                title: "Pepper & Carrot · Tập 2",
                subtitle: "Thuốc Cầu Vồng · David Revoy",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P00.jpg",
                rating: 9.2,
                badge: "7p",
                tags: ["Truyện tranh", "Webtoon"],
                pageURLs: [
                    "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P00.jpg",
                    "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P01.jpg",
                    "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P02.jpg",
                    "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P03.jpg",
                    "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P04.jpg",
                    "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P05.jpg",
                    "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P06.jpg"
                ],
                seriesID: "pepper-carrot-vi",
                episode: 2,
                episodeTotal: 3
            ),
            CatalogItem(
                id: "manga-pc-03",
                title: "Pepper & Carrot · Tập 3",
                subtitle: "Nguyên Liệu Bí Mật · David Revoy",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P00.jpg",
                rating: 9.4,
                badge: "8p",
                tags: ["Truyện tranh", "Webtoon"],
                pageURLs: [
                    "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P00.jpg",
                    "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P01.jpg",
                    "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P02.jpg",
                    "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P03.jpg",
                    "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P04.jpg",
                    "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P05.jpg",
                    "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P06.jpg",
                    "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P07.jpg"
                ],
                seriesID: "pepper-carrot-vi",
                episode: 3,
                episodeTotal: 3
            ),

            // MARK: - 5. Novels (Vietnamese Literary + Raw Tiên Hiệp for AI Translation Testing)
            CatalogItem(
                id: "novel-tuyet",
                title: "Dưới Tán Tuyết",
                subtitle: "Văn học · 3 chương",
                kind: .novel,
                symbol: "text.book.closed",
                coverURL: "https://images.unsplash.com/photo-1518609878373-06d740f60d8b?auto=format&fit=crop&w=640&q=80",
                rating: 9.2,
                badge: "3C",
                tags: ["Truyện chữ", "Văn học"],
                chapters: [
                    TextChapter(
                        id: "c1",
                        title: "Chương 1 · Ga tàu đêm",
                        body: """
                        Mùa đông năm ấy tuyết rơi sớm hơn thường lệ. Đèn sân ga hắt lên mái toa một lớp ánh vàng ấm áp, đủ để người đứng chờ nhận ra từng bông tuyết đang chậm rãi chạm xuống mặt đường ray.

                        "Chuyến cuối còn mười phút nữa," cô gái kéo cao khăn choàng và khẽ nói. "Anh vẫn giữ cuốn sổ tay bìa vải chứ?"

                        Minh gật đầu, chạm nhẹ lên túi áo khoác. Trong cuốn sổ ấy có ghi tên ba thị trấn ven biển mà cả hai từng hứa sẽ ghé qua vào một mùa hè thật yên tĩnh.

                        Tiếng còi tàu ngân dài phía sau rặng thông. Gió thổi tung những vệt hơi nước trắng xóa, mang theo mùi gỗ ẩm và hơi lạnh ngọt của tuyết đầu mùa.
                        """
                    ),
                    TextChapter(
                        id: "c2",
                        title: "Chương 2 · Quán trà phố cổ",
                        body: """
                        Quán trà nhỏ nằm nép dưới tán bạch quả đã rụng gần hết lá. Chủ quán là một ông lão ít lời, chỉ đặt hai chén trà ô long nóng xuống bàn gỗ mun rồi quay vào nghe đĩa than cũ.

                        "Nếu thời tiết dịu lại vào sáng mai, chúng ta đi bộ ra ngọn hải đăng nhé," cô nói, ánh mắt phản chiếu vệt nắng mỏng cuối chiều.

                        "Đi sớm một chút để kịp nhìn sương tan trên mặt vịnh," Minh đáp. Ngoài khung cửa kính mờ hơi nước, chuông xe điện leng keng trôi qua góc phố.
                        """
                    ),
                    TextChapter(
                        id: "c3",
                        title: "Chương 3 · Bến cảng bình minh",
                        body: """
                        Bình minh lên chậm rãi với một dải hồng nhạt phía chân trời. Tiếng sóng vỗ nhẹ vào bậc đá, đều đặn như nhịp thở của thành phố vừa tỉnh giấc.

                        Trên lan can gỗ còn đọng vài tinh thể băng mỏng. Cả hai đứng yên lắng nghe tiếng hải âu gọi đàn và mùi cà phê rang mới tỏa ra từ tiệm bánh gần cầu cảng.
                        """
                    )
                ]
            ),
            CatalogItem(
                id: "novel-kiem-dao",
                title: "Vân Đỉnh Kiếm Đạo",
                subtitle: "Tiên hiệp raw · Sẵn sàng Dịch AI",
                kind: .novel,
                symbol: "text.book.closed",
                coverURL: "https://images.unsplash.com/photo-1536440136628-849c177e76a1?auto=format&fit=crop&w=640&q=80",
                rating: 8.9,
                badge: "RAW",
                tags: ["Truyện chữ", "Tiên hiệp"],
                chapters: [
                    TextChapter(
                        id: "kd-1",
                        title: "第一章 · 青云试剑",
                        body: """
                        清晨的青云峰笼罩在淡淡白雾之中，石阶两旁的古松枝头凝结着晶莹露珠。少年林尘手持一柄寻常青铁剑，立于山门广场边缘，神色平静。

                        "林尘，你不过炼气三层，当真要参加今日的宗门试剑？"身旁传来一声轻笑，说话的是外门弟子周明。

                        林尘微微颔首，指尖轻抚过微凉的剑脊："剑道之路，唯求问心无愧。纵使败了，也能看清自身不足。"

                        钟声悠扬响彻山谷，演武台四周顿时安静下来。云海翻涌之间，一道苍劲剑意自峰顶缓缓落下。
                        """
                    ),
                    TextChapter(
                        id: "kd-2",
                        title: "第二章 · 寒潭悟意",
                        body: """
                        夜幕降临，后山寒潭静如明镜，倒映着满天星斗。林尘盘膝坐于青石之上，吐纳之间，丝丝灵气顺着经脉汇聚丹田。

                        回忆白日试剑时的那一式流云刺，他忽然心有所感，起身拔剑。剑锋划破夜风，竟在水面激起一圈细密涟漪，久久不散。
                        """
                    )
                ]
            ),

            // MARK: - 6. Music (Verified Playable MP3 + Multi-Format Synced LRC & Word-Synced TTML!)
            CatalogItem(
                id: "music-dem-mua",
                title: "Đêm Mưa Thành Phố",
                subtitle: "SoundHelix · Demo LRC & TTML",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3",
                coverURL: "https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?auto=format&fit=crop&w=640&q=80",
                rating: 9.4,
                badge: "MP3",
                tags: ["Nhạc", "TTML", "LRC"],
                lyrics: sampleTTML,
                lyricOptions: [
                    LyricTrackOption(
                        id: "sample-ttml-1",
                        label: "TTML · Từng chữ",
                        formatRaw: LyricFormat.ttml.rawValue,
                        url: nil,
                        inlineText: sampleTTML,
                        isEmbedded: false
                    ),
                    LyricTrackOption(
                        id: "sample-lrc-1",
                        label: "LRC · Theo câu",
                        formatRaw: LyricFormat.lrc.rawValue,
                        url: nil,
                        inlineText: sampleLRC,
                        isEmbedded: false
                    )
                ],
                duration: 372,
                artist: "SoundHelix Ensemble",
                album: "Meine Demo",
                seriesID: "meine-demo-music",
                episode: 1,
                episodeTotal: 2
            ),
            CatalogItem(
                id: "music-san-ga",
                title: "Ánh Đèn Sân Ga",
                subtitle: "SoundHelix · Demo LRC",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3",
                coverURL: "https://images.unsplash.com/photo-1470225620780-dba8ba36b745?auto=format&fit=crop&w=640&q=80",
                rating: 9.0,
                badge: "MP3",
                tags: ["Nhạc", "LRC"],
                lyrics: sampleLRC2,
                duration: 425,
                artist: "SoundHelix Ensemble",
                album: "Meine Demo",
                seriesID: "meine-demo-music",
                episode: 2,
                episodeTotal: 2
            )
        ]
    }

    static let sampleTTML = """
    <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
      <body>
        <div>
          <p begin="00:00.80" end="00:05.50"><span begin="00:00.80" end="00:01.60">Ánh </span><span begin="00:01.60" end="00:02.40">đèn </span><span begin="00:02.40" end="00:03.40">vàng </span><span begin="00:03.40" end="00:04.40">rơi </span><span begin="00:04.40" end="00:05.50">trên phố</span></p>
          <p begin="00:06.00" end="00:11.00"><span begin="00:06.00" end="00:07.00">Nhịp </span><span begin="00:07.00" end="00:08.00">mưa </span><span begin="00:08.00" end="00:09.10">rơi </span><span begin="00:09.10" end="00:11.00">dịu êm</span></p>
          <p begin="00:11.60" end="00:17.20"><span begin="00:11.60" end="00:12.80">Âm </span><span begin="00:12.80" end="00:14.00">thanh </span><span begin="00:14.00" end="00:15.50">trôi </span><span begin="00:15.50" end="00:17.20">qua đêm</span></p>
          <p begin="00:18.00" end="00:24.00"><span begin="00:18.00" end="00:19.40">Giai </span><span begin="00:19.40" end="00:20.80">điệu </span><span begin="00:20.80" end="00:22.20">vang </span><span begin="00:22.20" end="00:24.00">bình yên</span></p>
          <p begin="00:25.00" end="00:31.50"><span begin="00:25.00" end="00:26.50">Chạm </span><span begin="00:26.50" end="00:28.00">nhẹ </span><span begin="00:28.00" end="00:29.80">từng </span><span begin="00:29.80" end="00:31.50">câu hát</span></p>
          <p begin="00:32.50" end="00:39.00"><span begin="00:32.50" end="00:34.20">Giữa </span><span begin="00:34.20" end="00:36.00">không </span><span begin="00:36.00" end="00:39.00">gian trong veo</span></p>
        </div>
      </body>
    </tt>
    """

    private static let sampleLRC = """
    [00:00.80]Ánh đèn vàng rơi trên phố
    [00:06.00]Nhịp mưa rơi dịu êm
    [00:11.60]Âm thanh trôi qua đêm
    [00:18.00]Giai điệu vang bình yên
    [00:25.00]Chạm nhẹ từng câu hát
    [00:32.50]Giữa không gian trong veo
    """

    private static let sampleLRC2 = """
    [00:01.00]Chuyến tàu cuối rời sân ga
    [00:07.00]Mặt kính đọng giọt sương khuya
    [00:13.50]Đường ray lấp lánh ánh đèn
    [00:20.00]Gió mang theo hương cà phê ấm
    [00:27.00]Bình minh sắp ghé ngang đồi thông
    """

    private static let bbbSubtitles = """
    1
    00:00:02,000 --> 00:00:06,500
    Big Buck Bunny — Phim hoạt hình mã nguồn mở của Blender Foundation

    2
    00:00:07,000 --> 00:00:12,000
    Một buổi sáng yên bình trong khu rừng ngập tràn nắng sớm.
    """

    private static let tosSubtitles = """
    1
    00:00:02,000 --> 00:00:06,500
    Tears of Steel — Phim khoa học viễn tưởng mã nguồn mở (Blender)

    2
    00:00:07,000 --> 00:00:12,000
    Tại Amsterdam tương lai, nhóm chiến binh tìm cách giải cứu thành phố.
    """

    private static let sintelSubtitles = """
    1
    00:00:01,500 --> 00:00:05,500
    Sintel — Hành trình băng qua vùng tuyết lạnh tìm lại chú rồng nhỏ.

    2
    00:00:06,000 --> 00:00:11,000
    Chạm hoặc vuốt ngang màn hình để tua, vuốt dọc hai bên để chỉnh sáng & âm lượng.
    """
}
