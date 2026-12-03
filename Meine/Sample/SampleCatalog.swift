import Foundation

enum SampleCatalog {
    static let currentVersion = "3.0"
    static let sourceID = SourceID(rawValue: "meine.demo")

    static func bundledManifest() -> SourceManifest {
        SourceManifest(
            id: sourceID,
            name: "Khám phá",
            version: currentVersion,
            design: SourceDesignTheme(
                tagline: "Phim · Phim ngắn · Truyện · Nhạc — 100% nguồn thật",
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
                    .segmentedPills(categories: ["Tất cả", "Phim", "Phim ngắn", "Shorts", "Truyện tranh", "Truyện chữ", "Nhạc"]),
                    .hero(itemIDs: ["film-bbb", "film-tos", "film-sintel-cinema"], aspectRatio: 1.72),
                    .sectionHeader(indexLabel: "01", title: "Phim chiếu rạp & Đề cử", subtitle: "HLS thích ứng · MP4 tải offline · Phụ đề Việt"),
                    .grid(
                        columns: 2,
                        children: [
                            .mediaCard(itemID: "film-bbb"),
                            .mediaCard(itemID: "film-tos"),
                            .mediaCard(itemID: "film-sintel-cinema"),
                            .mediaCard(itemID: "film-bbb-offline")
                        ]
                    ),
                    .sectionHeader(indexLabel: "02", title: "Phim ngắn chọn lọc", subtitle: "HD 720p · Hỗ trợ tải về máy"),
                    .grid(
                        columns: 2,
                        children: [
                            .mediaCard(itemID: "shortfilm-sintel"),
                            .mediaCard(itemID: "shortfilm-coast"),
                            .mediaCard(itemID: "shortfilm-tokyo-rain"),
                            .mediaCard(itemID: "shortfilm-mountain-mist")
                        ]
                    ),
                    .sectionHeader(indexLabel: "03", title: "Truyện tranh & Thử dịch OCR", subtitle: "Bản Việt 5 tập + bản Anh/Nhật thử AI dịch & chọn font"),
                    .grid(
                        columns: 2,
                        children: [
                            .mediaCard(itemID: "manga-pc-01"),
                            .mediaCard(itemID: "manga-pc-en-06"),
                            .mediaCard(itemID: "manga-pc-ja-06")
                        ]
                    ),
                    .sectionHeader(indexLabel: "04", title: "Truyện chữ · Cuộn liền mạch", subtitle: "Văn học Việt · Tiên hiệp Raw · Trinh thám · Cổ điển Anh"),
                    .grid(
                        columns: 2,
                        children: [
                            .mediaCard(itemID: "novel-tuyet"),
                            .mediaCard(itemID: "novel-kiem-dao"),
                            .mediaCard(itemID: "novel-bien-nien-ky"),
                            .mediaCard(itemID: "novel-alice-en")
                        ]
                    ),
                    .sectionHeader(indexLabel: "05", title: "Nhạc · Lời đồng bộ TTML & LRC", subtitle: "Xoay ngang để trải nghiệm Fullscreen 6 phong cách"),
                    .trackList(
                        itemIDs: [
                            "music-dem-mua",
                            "music-san-ga",
                            "music-pho-dem",
                            "music-gio-bien",
                            "music-hoa-nang",
                            "music-ngan-ha"
                        ],
                        showArtwork: true
                    )
                ],
                spacing: 18
            ),
            catalog: sampleItems()
        )
    }

    static func sampleItems() -> [CatalogItem] {
        [
            // MARK: - 1. Vertical Shorts 9:16 (8 Verified HTTP-200 720p MP4 streams)
            CatalogItem(
                id: "short-palm-sunset",
                title: "Hoàng hôn rừng dừa",
                subtitle: "Ánh nắng cuối chiều xuyên qua hàng dừa nhiệt đới",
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
                episodeTotal: 3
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
                episodeTotal: 3
            ),
            CatalogItem(
                id: "short-city-bokeh",
                title: "Đèn phố đêm mưa",
                subtitle: "Những vệt sáng bokeh lấp lánh qua ô cửa xe",
                kind: .shorts,
                symbol: "play.rectangle.fill",
                streamURL: "https://assets.mixkit.co/videos/42926/42926-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/42926/42926-thumb-720-0.jpg",
                badge: "9:16",
                tags: ["Shorts", "Đêm phố"],
                duration: 15,
                artist: "@viet.wander",
                seriesID: "kham-pha-tu-nhien",
                episode: 3,
                episodeTotal: 3
            ),
            CatalogItem(
                id: "short-night-neon",
                title: "Sắc màu đường phố",
                subtitle: "Nhịp sống về đêm dưới ánh đèn rực rỡ",
                kind: .shorts,
                symbol: "play.rectangle.fill",
                streamURL: "https://assets.mixkit.co/videos/46418/46418-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/46418/46418-thumb-720-0.jpg",
                badge: "9:16",
                tags: ["Shorts", "Cinematic"],
                duration: 16,
                artist: "@neon.frames",
                seriesID: "do-thi-ve-dem",
                episode: 1,
                episodeTotal: 2
            ),
            CatalogItem(
                id: "short-coffee-steam",
                title: "Tách cà phê sáng",
                subtitle: "Hơi ấm lan tỏa bên khung cửa sổ ngập nắng",
                kind: .shorts,
                symbol: "play.rectangle.fill",
                streamURL: "https://assets.mixkit.co/videos/34487/34487-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/34487/34487-thumb-720-0.jpg",
                badge: "9:16",
                tags: ["Shorts", "Chill"],
                duration: 14,
                artist: "@neon.frames",
                seriesID: "do-thi-ve-dem",
                episode: 2,
                episodeTotal: 2
            ),

            // MARK: - 2. Cinema (4 Verified HTTP-200 Public Open-Movie HLS & MP4 + Subtitles)
            CatalogItem(
                id: "film-bbb",
                title: "Big Buck Bunny",
                subtitle: "Hoạt hình 3D · 2008",
                kind: .cinema,
                symbol: "film",
                streamURL: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8",
                coverURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/c/c5/Big_buck_bunny_poster_big.jpg/500px-Big_buck_bunny_poster_big.jpg",
                backdropURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/c/c5/Big_buck_bunny_poster_big.jpg/800px-Big_buck_bunny_poster_big.jpg",
                synopsis: "Chú thỏ khổng lồ hiền lành Big Buck Bunny tận hưởng buổi sáng yên bình trong khu rừng ngập nắng cho đến khi ba gã gặm nhấm tinh nghịch trêu chọc những cánh bướm của cậu, châm ngòi cho màn phản công hài hước đầy sáng tạo.",
                year: "2008",
                status: "Bản đầy đủ",
                director: "Sacha Goedegebure",
                cast: ["Big Buck Bunny", "Frank", "Rinky", "Gamera"],
                genres: ["Hoạt hình", "Hài hước", "Gia đình"],
                rating: 8.6,
                badge: "1080p HLS",
                tags: ["Phim", "Hoạt hình"],
                mirrors: ["https://media.w3.org/2010/05/bunny/movie.mp4"],
                subtitles: bbbSubtitles,
                duration: 596
            ),
            CatalogItem(
                id: "film-tos",
                title: "Tears of Steel",
                subtitle: "Khoa học viễn tưởng · 2012",
                kind: .cinema,
                symbol: "film",
                streamURL: "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8",
                coverURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/7/70/Tos-poster.png/500px-Tos-poster.png",
                backdropURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/7/70/Tos-poster.png/800px-Tos-poster.png",
                synopsis: "Giữa thành phố Amsterdam tương lai bị các cỗ máy hủy diệt bao vây, nhóm chiến binh và nhà khoa học cố gắng tái hiện khoảnh khắc định mệnh trong quá khứ để ngăn thảm họa và hàn gắn mối tình dang dở.",
                year: "2012",
                status: "Bản đầy đủ",
                director: "Ian Hubert",
                cast: ["Derek de Lint", "Sergio Hasselbaink", "Denise Rebergen", "Rogier Schippers"],
                genres: ["Khoa học viễn tưởng", "Hành động", "Kịch tính"],
                rating: 8.4,
                badge: "HD HLS",
                tags: ["Phim", "Sci-Fi"],
                mirrors: ["https://test-streams.mux.dev/tos_ismc/main.m3u8"],
                subtitles: tosSubtitles,
                duration: 734
            ),
            CatalogItem(
                id: "film-sintel-cinema",
                title: "Sintel · Hành Trình Tìm Rồng",
                subtitle: "Giả tưởng · Phiêu lưu · 2010",
                kind: .cinema,
                symbol: "film",
                streamURL: "https://download.blender.org/durian/trailer/sintel_trailer-720p.mp4",
                coverURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/8/8f/Sintel_poster.jpg/500px-Sintel_poster.jpg",
                backdropURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/8/8f/Sintel_poster.jpg/500px-Sintel_poster.jpg",
                synopsis: "Sintel vượt qua núi tuyết và sa mạc mênh mông để tìm lại chú rồng nhỏ Scales mà cô từng cứu sống. Bản MP4 720p hỗ trợ tải về xem offline và thử AI dịch phụ đề.",
                year: "2010",
                status: "MP4 · Tải được",
                director: "Colin Levy",
                cast: ["Halina Reijn", "Thom Hoffman"],
                genres: ["Giả tưởng", "Phiêu lưu", "Hoạt hình"],
                rating: 9.1,
                badge: "720p MP4",
                tags: ["Phim", "Giả tưởng"],
                mirrors: ["https://media.w3.org/2010/05/sintel/trailer.mp4"],
                subtitles: sintelSubtitles,
                duration: 52
            ),
            CatalogItem(
                id: "film-bbb-offline",
                title: "Big Buck Bunny (Bản MP4 Offline)",
                subtitle: "Hoạt hình 3D · Tải trực tiếp",
                kind: .cinema,
                symbol: "film",
                streamURL: "https://media.w3.org/2010/05/bunny/movie.mp4",
                coverURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/c/c5/Big_buck_bunny_poster_big.jpg/500px-Big_buck_bunny_poster_big.jpg",
                backdropURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/c/c5/Big_buck_bunny_poster_big.jpg/800px-Big_buck_bunny_poster_big.jpg",
                synopsis: "Phiên bản MP4 nguyên bản của Big Buck Bunny tối ưu cho kiểm tra tính năng tải phim về máy, lưu kho liên kết và bộ lọc màu GPU theo thời gian thực.",
                year: "2008",
                status: "Bản MP4",
                director: "Sacha Goedegebure",
                cast: ["Big Buck Bunny", "Frank", "Rinky"],
                genres: ["Hoạt hình", "Hài hước"],
                rating: 8.7,
                badge: "MP4",
                tags: ["Phim", "Offline"],
                mirrors: ["https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8"],
                subtitles: bbbSubtitles,
                duration: 596
            ),

            // MARK: - 3. Short Films (4 Verified HTTP-200 HD MP4 streams — supports Offline Download!)
            CatalogItem(
                id: "shortfilm-sintel",
                title: "Sintel",
                subtitle: "Giả tưởng · 2010",
                kind: .shortFilm,
                symbol: "film.stack",
                streamURL: "https://download.blender.org/durian/trailer/sintel_trailer-720p.mp4",
                coverURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/8/8f/Sintel_poster.jpg/500px-Sintel_poster.jpg",
                backdropURL: "https://upload.wikimedia.org/wikipedia/commons/thumb/8/8f/Sintel_poster.jpg/500px-Sintel_poster.jpg",
                synopsis: "Cô gái trẻ Sintel băng qua những vùng đất tuyết phủ hiểm trở để tìm lại chú rồng nhỏ Scales mà cô từng cứu sống — một hành trình đầy cảm xúc với cái kết bất ngờ.",
                year: "2010",
                status: "Phim ngắn",
                director: "Colin Levy",
                cast: ["Halina Reijn", "Thom Hoffman"],
                genres: ["Giả tưởng", "Phiêu lưu", "Hoạt hình"],
                rating: 9.1,
                badge: "720p",
                tags: ["Phim ngắn", "Giả tưởng"],
                mirrors: ["https://media.w3.org/2010/05/sintel/trailer.mp4"],
                subtitles: sintelSubtitles,
                duration: 52
            ),
            CatalogItem(
                id: "shortfilm-coast",
                title: "Bờ Biển Hoàng Hôn",
                subtitle: "Thiên nhiên · 2024",
                kind: .shortFilm,
                symbol: "film.stack",
                streamURL: "https://assets.mixkit.co/videos/41573/41573-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/41573/41573-thumb-720-0.jpg",
                backdropURL: "https://assets.mixkit.co/videos/41573/41573-thumb-720-0.jpg",
                synopsis: "Thước phim ngắn ghi lại khoảnh khắc ánh mặt trời buông xuống mặt biển tĩnh lặng với những con sóng ánh vàng nối tiếp nhau vào bờ.",
                year: "2024",
                status: "Phim ngắn",
                director: "Mixkit Studio",
                genres: ["Thiên nhiên", "Thư giãn"],
                rating: 8.5,
                badge: "HD",
                tags: ["Phim ngắn", "Thiên nhiên"],
                duration: 24
            ),
            CatalogItem(
                id: "shortfilm-tokyo-rain",
                title: "Đêm Phố Mưa",
                subtitle: "Đô thị · Điện ảnh · 2024",
                kind: .shortFilm,
                symbol: "film.stack",
                streamURL: "https://assets.mixkit.co/videos/40808/40808-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/40808/40808-thumb-720-0.jpg",
                backdropURL: "https://assets.mixkit.co/videos/40808/40808-thumb-720-0.jpg",
                synopsis: "Ánh đèn neon phản chiếu trên mặt đường ướt mưa trong đêm khuya tĩnh lặng, mang phong vị điện ảnh cổ điển.",
                year: "2024",
                status: "Phim ngắn",
                director: "Mixkit Studio",
                genres: ["Điện ảnh", "Đời thường"],
                rating: 8.8,
                badge: "HD",
                tags: ["Phim ngắn", "Cinematic"],
                duration: 20
            ),
            CatalogItem(
                id: "shortfilm-mountain-mist",
                title: "Sương Sớm Rừng Thông",
                subtitle: "Thiên nhiên · Bình minh · 2024",
                kind: .shortFilm,
                symbol: "film.stack",
                streamURL: "https://assets.mixkit.co/videos/51703/51703-720.mp4",
                coverURL: "https://assets.mixkit.co/videos/51703/51703-thumb-720-0.jpg",
                backdropURL: "https://assets.mixkit.co/videos/51703/51703-thumb-720-0.jpg",
                synopsis: "Màn sương sớm lững lờ trôi qua những đỉnh thông xanh mướt khi tia nắng bình minh đầu tiên bừng sáng.",
                year: "2024",
                status: "Phim ngắn",
                director: "Mixkit Studio",
                genres: ["Thiên nhiên", "Thư giãn"],
                rating: 8.7,
                badge: "HD",
                tags: ["Phim ngắn", "Thiên nhiên"],
                duration: 18
            ),

            // MARK: - 4. Manga / Webcomic (3 Works: 5-chapter VN Pepper & Carrot + EN OCR Test + JP OCR Test)
            CatalogItem(
                id: "manga-pc-01",
                title: "Pepper & Carrot · Tập 1",
                subtitle: "Thuốc Bay",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P00.jpg",
                backdropURL: "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P00.jpg",
                synopsis: "Câu chuyện hài hước và giàu màu sắc về cô phù thủy nhỏ Pepper cùng chú mèo trung thành Carrot trong thế giới phép thuật Hereva, nơi những lọ thuốc pha chế luôn mang lại những tình huống dở khóc dở cười.",
                year: "2014",
                status: "Đang cập nhật",
                author: "David Revoy",
                cast: ["Pepper", "Carrot"],
                genres: ["Phiêu lưu", "Phép thuật", "Hài hước"],
                rating: 9.3,
                badge: "5 trang",
                tags: ["Truyện tranh", "Webtoon"],
                pageURLs: [
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P00.jpg",
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P01.jpg",
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P02.jpg",
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P03.jpg",
                    "https://www.peppercarrot.com/0_sources/ep01_Potion-of-Flight/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E01P04.jpg"
                ],
                seriesID: "pepper-carrot-vi",
                seriesTitle: "Pepper & Carrot",
                episode: 1,
                episodeTotal: 5
            ),
            CatalogItem(
                id: "manga-pc-02",
                title: "Pepper & Carrot · Tập 2",
                subtitle: "Thuốc Cầu Vồng",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep02_Rainbow-potions/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E02P00.jpg",
                author: "David Revoy",
                genres: ["Phiêu lưu", "Phép thuật", "Hài hước"],
                rating: 9.2,
                badge: "7 trang",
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
                seriesTitle: "Pepper & Carrot",
                episode: 2,
                episodeTotal: 5
            ),
            CatalogItem(
                id: "manga-pc-03",
                title: "Pepper & Carrot · Tập 3",
                subtitle: "Nguyên Liệu Bí Mật",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep03_The-secret-ingredients/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E03P00.jpg",
                author: "David Revoy",
                genres: ["Phiêu lưu", "Phép thuật", "Hài hước"],
                rating: 9.4,
                badge: "8 trang",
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
                seriesTitle: "Pepper & Carrot",
                episode: 3,
                episodeTotal: 5
            ),
            CatalogItem(
                id: "manga-pc-04",
                title: "Pepper & Carrot · Tập 4",
                subtitle: "Tia Sáng Thiên Tài",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep04_Stroke-of-genius/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E04P00.jpg",
                author: "David Revoy",
                genres: ["Phiêu lưu", "Phép thuật", "Hài hước"],
                rating: 9.3,
                badge: "5 trang",
                tags: ["Truyện tranh", "Webtoon"],
                pageURLs: [
                    "https://www.peppercarrot.com/0_sources/ep04_Stroke-of-genius/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E04P00.jpg",
                    "https://www.peppercarrot.com/0_sources/ep04_Stroke-of-genius/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E04P01.jpg",
                    "https://www.peppercarrot.com/0_sources/ep04_Stroke-of-genius/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E04P02.jpg",
                    "https://www.peppercarrot.com/0_sources/ep04_Stroke-of-genius/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E04P03.jpg",
                    "https://www.peppercarrot.com/0_sources/ep04_Stroke-of-genius/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E04P04.jpg"
                ],
                seriesID: "pepper-carrot-vi",
                seriesTitle: "Pepper & Carrot",
                episode: 4,
                episodeTotal: 5
            ),
            CatalogItem(
                id: "manga-pc-05",
                title: "Pepper & Carrot · Tập 5",
                subtitle: "Tập Đặc Biệt Ngày Lễ",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep05_Special-holiday-episode/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E05P00.jpg",
                author: "David Revoy",
                genres: ["Phiêu lưu", "Phép thuật", "Hài hước"],
                rating: 9.4,
                badge: "5 trang",
                tags: ["Truyện tranh", "Webtoon"],
                pageURLs: [
                    "https://www.peppercarrot.com/0_sources/ep05_Special-holiday-episode/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E05P00.jpg",
                    "https://www.peppercarrot.com/0_sources/ep05_Special-holiday-episode/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E05P01.jpg",
                    "https://www.peppercarrot.com/0_sources/ep05_Special-holiday-episode/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E05P02.jpg",
                    "https://www.peppercarrot.com/0_sources/ep05_Special-holiday-episode/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E05P03.jpg",
                    "https://www.peppercarrot.com/0_sources/ep05_Special-holiday-episode/low-res/vi_Pepper-and-Carrot_by-David-Revoy_E05P04.jpg"
                ],
                seriesID: "pepper-carrot-vi",
                seriesTitle: "Pepper & Carrot",
                episode: 5,
                episodeTotal: 5
            ),
            CatalogItem(
                id: "manga-pc-en-06",
                title: "The Potion Contest (EN · Thử OCR)",
                subtitle: "Bản tiếng Anh · Dùng thử OCR & AI Chọn Font",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/en_Pepper-and-Carrot_by-David-Revoy_E06P00.jpg",
                backdropURL: "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/en_Pepper-and-Carrot_by-David-Revoy_E06P00.jpg",
                synopsis: "Tập 6 bản tiếng Anh có nhiều bong bóng thoại, tiếng hét và thuyết minh — lý tưởng để bật nút Dịch OCR trong trình đọc truyện tranh và xem AI tự chọn font comic Việt hóa phù hợp.",
                year: "2015",
                status: "Bản thử OCR EN",
                author: "David Revoy",
                cast: ["Pepper", "Carrot", "Saffron", "Coriander"],
                genres: ["Phép thuật", "Hài hước", "OCR Demo"],
                rating: 9.5,
                badge: "EN · 5 trang",
                tags: ["Truyện tranh", "OCR"],
                pageURLs: [
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/en_Pepper-and-Carrot_by-David-Revoy_E06P00.jpg",
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/en_Pepper-and-Carrot_by-David-Revoy_E06P01.jpg",
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/en_Pepper-and-Carrot_by-David-Revoy_E06P02.jpg",
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/en_Pepper-and-Carrot_by-David-Revoy_E06P03.jpg",
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/en_Pepper-and-Carrot_by-David-Revoy_E06P04.jpg"
                ],
                seriesID: "pepper-carrot-en-ocr",
                seriesTitle: "The Potion Contest (EN · Thử OCR)",
                episode: 1,
                episodeTotal: 1
            ),
            CatalogItem(
                id: "manga-pc-ja-06",
                title: "ポーションコンテスト (JP · Thử OCR)",
                subtitle: "Bản tiếng Nhật · Kiểm tra OCR Manga Nhật",
                kind: .manga,
                symbol: "book.pages",
                coverURL: "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/ja_Pepper-and-Carrot_by-David-Revoy_E06P00.jpg",
                backdropURL: "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/ja_Pepper-and-Carrot_by-David-Revoy_E06P00.jpg",
                synopsis: "Tập 6 bản tiếng Nhật giúp bạn kiểm tra ngay khả năng nhận diện chữ Nhật (OCR chính xác cao), che thoại tự nhiên và chọn font truyện tranh tiếng Việt theo ngữ cảnh.",
                year: "2015",
                status: "Bản thử OCR JP",
                author: "David Revoy",
                cast: ["Pepper", "Carrot"],
                genres: ["Phép thuật", "Manga", "OCR Demo"],
                rating: 9.4,
                badge: "JP · 5 trang",
                tags: ["Truyện tranh", "OCR"],
                pageURLs: [
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/ja_Pepper-and-Carrot_by-David-Revoy_E06P00.jpg",
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/ja_Pepper-and-Carrot_by-David-Revoy_E06P01.jpg",
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/ja_Pepper-and-Carrot_by-David-Revoy_E06P02.jpg",
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/ja_Pepper-and-Carrot_by-David-Revoy_E06P03.jpg",
                    "https://www.peppercarrot.com/0_sources/ep06_The-Potion-Contest/low-res/ja_Pepper-and-Carrot_by-David-Revoy_E06P04.jpg"
                ],
                seriesID: "pepper-carrot-ja-ocr",
                seriesTitle: "ポーションコンテスト (JP · Thử OCR)",
                episode: 1,
                episodeTotal: 1
            ),

            // MARK: - 5. Novels (4 Multi-Chapter Novels — Wattpad Continuous Scroll + AI Translation)
            CatalogItem(
                id: "novel-tuyet",
                title: "Dưới Tán Tuyết",
                subtitle: "Văn học · 4 chương",
                kind: .novel,
                symbol: "text.book.closed",
                coverURL: "https://images.unsplash.com/photo-1518609878373-06d740f60d8b?auto=format&fit=crop&w=640&q=80",
                backdropURL: "https://images.unsplash.com/photo-1518609878373-06d740f60d8b?auto=format&fit=crop&w=1080&q=80",
                synopsis: "Một câu chuyện dịu nhẹ giữa mùa đông tuyết rơi sớm: cuộc hẹn ở sân ga cuối, chén trà ô long dưới tán bạch quả và lời hứa về ba thị trấn ven biển yên bình.",
                year: "2025",
                status: "Hoàn thành",
                author: "Minh An",
                genres: ["Văn học", "Đời thường", "Lãng mạn"],
                rating: 9.2,
                badge: "4 chương",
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
                    ),
                    TextChapter(
                        id: "c4",
                        title: "Chương 4 · Tấm bưu thiếp mùa xuân",
                        body: """
                        Ba tháng sau, khi hoa mận nở trắng bên triền đồi, Minh nhận được một tấm bưu thiếp vẽ ngọn hải đăng bằng màu nước.

                        Mặt sau chỉ có đúng một dòng chữ nghiêng quen thuộc: "Thị trấn thứ hai đã nắng đẹp rồi, hẹn gặp anh ở chuyến tàu sáng chủ nhật."
                        """
                    )
                ]
            ),
            CatalogItem(
                id: "novel-kiem-dao",
                title: "Vân Đỉnh Kiếm Đạo",
                subtitle: "Tiên hiệp Raw · 3 chương",
                kind: .novel,
                symbol: "text.book.closed",
                coverURL: "https://images.unsplash.com/photo-1536440136628-849c177e76a1?auto=format&fit=crop&w=640&q=80",
                backdropURL: "https://images.unsplash.com/photo-1536440136628-849c177e76a1?auto=format&fit=crop&w=1080&q=80",
                synopsis: "Thiếu niên ngoại môn Lâm Trần mang thanh thanh thiết kiếm bình thường bước lên đài thí kiếm Thanh Vân Phong, từng bước ngộ ra kiếm ý vô song giữa biển mây. Bản tiếng Trung hỗ trợ thử AI Dịch + Từ điển nhân vật.",
                year: "2025",
                status: "Đang ra",
                author: "Thanh Vân Khách",
                genres: ["Tiên hiệp", "Kiếm đạo", "Tu chân"],
                rating: 8.9,
                badge: "3 chương",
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
                    ),
                    TextChapter(
                        id: "kd-3",
                        title: "第三章 · 云海初锋",
                        body: """
                        次日清晨，演武台石碑亮起淡青灵光。当执事长老念出林尘的名字时，台下众人皆投来诧异目光。

                        林尘缓步登台，长剑出鞘三寸，清越剑鸣如龙吟破雾，令在场数位内门师兄同时变色。
                        """
                    )
                ]
            ),
            CatalogItem(
                id: "novel-bien-nien-ky",
                title: "Biên Niên Ký Phố Cảng",
                subtitle: "Trinh thám · Bí ẩn · 3 chương",
                kind: .novel,
                symbol: "text.book.closed",
                coverURL: "https://images.unsplash.com/photo-1519681393784-d120267933ba?auto=format&fit=crop&w=640&q=80",
                backdropURL: "https://images.unsplash.com/photo-1519681393784-d120267933ba?auto=format&fit=crop&w=1080&q=80",
                synopsis: "Một chiếc đồng hồ quả quýt dừng lại đúng 2 giờ 17 phút trong kho hải quan cũ mở ra chuỗi manh mối kéo dài suốt ba mươi năm tại thương cảng sương mù.",
                year: "2025",
                status: "Hoàn thành",
                author: "Hải Đăng",
                genres: ["Trinh thám", "Bí ẩn", "Văn học"],
                rating: 9.1,
                badge: "3 chương",
                tags: ["Truyện chữ", "Trinh thám"],
                chapters: [
                    TextChapter(
                        id: "bnk-1",
                        title: "Chương 1 · Chiếc đồng hồ dừng kim",
                        body: """
                        Sương mù phủ kín bến tàu số 4 từ lúc nửa đêm. Thám tử Kiên mở chiếc hộp thiếc gỉ sét vừa được trục vớt từ gầm cầu cảng, bên trong chỉ có một chiếc đồng hồ quả quýt bằng đồng đã dừng ở 2 giờ 17 phút và nửa tấm vé tàu hơi nước.

                        "Không có dấu vết cạy phá," bác thủ kho khẽ nói, ánh đèn pin rung nhẹ trên mặt kính đồng hồ. "Nhưng trên mặt sau nắp có khắc ba chữ cái viết tắt."
                        """
                    ),
                    TextChapter(
                        id: "bnk-2",
                        title: "Chương 2 · Sổ nhật ký cảng vụ",
                        body: """
                        Tại phòng lưu trữ trên tầng áp mái của sở cảng vụ, cuốn sổ đóng bìa da năm 1994 vẫn còn mùi giấy cũ nồng ấm. Trang ghi chép ngày 14 tháng 11 có một dòng mực xanh bị gạch mờ: chuyến tàu chở hòm bản đồ địa chất đã cập bến muộn đúng mười bảy phút.

                        Kiên lật sang trang kế tiếp và thấy một mảnh giấy can mỏng kẹp giữa hai tờ lịch — trên đó vẽ sơ đồ căn hầm bên dưới tháp đèn cũ.
                        """
                    ),
                    TextChapter(
                        id: "bnk-3",
                        title: "Chương 3 · Ánh sáng từ ngọn đèn cảng",
                        body: """
                        Khi cánh cửa sắt dưới chân ngọn hải đăng bật mở, ánh nắng buổi sớm rọi thẳng vào hàng kệ gỗ còn nguyên vẹn những cuộn hải đồ quý giá của thành phố.

                        Mọi mảnh ghép của câu chuyện ba mươi năm cuối cùng đã khép lại bình yên cùng tiếng còi tàu chào ngày mới ngoài khơi xa.
                        """
                    )
                ]
            ),
            CatalogItem(
                id: "novel-alice-en",
                title: "Alice in Wonderland (EN · Dịch AI)",
                subtitle: "Cổ điển tiếng Anh · 3 chương",
                kind: .novel,
                symbol: "text.book.closed",
                coverURL: "https://images.unsplash.com/photo-1507842217343-583bb7270b66?auto=format&fit=crop&w=640&q=80",
                backdropURL: "https://images.unsplash.com/photo-1507842217343-583bb7270b66?auto=format&fit=crop&w=1080&q=80",
                synopsis: "Tác phẩm kinh điển của Lewis Carroll (Public Domain) — hoàn hảo để đọc song ngữ hoặc kiểm tra tính năng cuộn liền mạch Wattpad và dịch truyện chữ bằng AI.",
                year: "1865",
                status: "Public Domain",
                author: "Lewis Carroll",
                genres: ["Giả tưởng", "Cổ điển", "Phiêu lưu"],
                rating: 9.0,
                badge: "EN · 3 chương",
                tags: ["Truyện chữ", "Cổ điển"],
                chapters: [
                    TextChapter(
                        id: "alice-1",
                        title: "Chapter I · Down the Rabbit-Hole",
                        body: """
                        Alice was beginning to get very tired of sitting by her sister on the bank, and of having nothing to do: once or twice she had peeped into the book her sister was reading, but it had no pictures or conversations in it.

                        Suddenly a White Rabbit with pink eyes ran close by her. There was nothing so very remarkable in that; nor did Alice think it so very much out of the way to hear the Rabbit say to itself, "Oh dear! Oh dear! I shall be late!"

                        Burning with curiosity, she ran across the field after it, and fortunately was just in time to see it pop down a large rabbit-hole under the hedge.
                        """
                    ),
                    TextChapter(
                        id: "alice-2",
                        title: "Chapter II · The Pool of Tears",
                        body: """
                        "Curiouser and curiouser!" cried Alice. "Now I'm opening out like the largest telescope that ever was! Good-bye, feet!"

                        Just then her head struck against the roof of the hall: in fact she was now more than nine feet high, and she at once took up the little golden key and hurried off to the garden door.
                        """
                    ),
                    TextChapter(
                        id: "alice-3",
                        title: "Chapter III · A Caucus-Race and a Long Tale",
                        body: """
                        They were indeed a queer-looking party that assembled on the bank—the birds with draggled feathers, the animals with their fur clinging close to them, and all dripping wet, cross, and uncomfortable.

                        The first question of course was, how to get dry again: they had a consultation about this, and after a few minutes it seemed quite natural to Alice to find herself talking familiarly with them.
                        """
                    )
                ]
            ),

            // MARK: - 6. Music (6 Verified HTTP-200 Playable MP3s + Multi-Format TTML Word-Sync & LRC!)
            CatalogItem(
                id: "music-dem-mua",
                title: "Đêm Mưa Thành Phố",
                subtitle: "SoundHelix · TTML Từng Chữ & LRC",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3",
                coverURL: "https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?auto=format&fit=crop&w=640&q=80",
                rating: 9.4,
                badge: "TTML",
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
                album: "Meine Night Sessions",
                seriesID: "meine-demo-music",
                episode: 1,
                episodeTotal: 6
            ),
            CatalogItem(
                id: "music-san-ga",
                title: "Ánh Đèn Sân Ga",
                subtitle: "SoundHelix · TTML & LRC",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3",
                coverURL: "https://images.unsplash.com/photo-1470225620780-dba8ba36b745?auto=format&fit=crop&w=640&q=80",
                rating: 9.2,
                badge: "TTML",
                tags: ["Nhạc", "TTML", "LRC"],
                lyrics: sampleTTML2,
                lyricOptions: [
                    LyricTrackOption(
                        id: "sample-ttml-2",
                        label: "TTML · Từng chữ",
                        formatRaw: LyricFormat.ttml.rawValue,
                        url: nil,
                        inlineText: sampleTTML2,
                        isEmbedded: false
                    ),
                    LyricTrackOption(
                        id: "sample-lrc-2",
                        label: "LRC · Theo câu",
                        formatRaw: LyricFormat.lrc.rawValue,
                        url: nil,
                        inlineText: sampleLRC2,
                        isEmbedded: false
                    )
                ],
                duration: 425,
                artist: "SoundHelix Ensemble",
                album: "Meine Night Sessions",
                seriesID: "meine-demo-music",
                episode: 2,
                episodeTotal: 6
            ),
            CatalogItem(
                id: "music-pho-dem",
                title: "Midnight Skyline (Song ngữ)",
                subtitle: "SoundHelix · TTML Song Ngữ Anh-Việt",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-4.mp3",
                coverURL: "https://images.unsplash.com/photo-1514525253161-7a46d19cd819?auto=format&fit=crop&w=640&q=80",
                rating: 9.5,
                badge: "Bilingual",
                tags: ["Nhạc", "Song ngữ", "LRC"],
                lyrics: sampleBilingualLRC,
                duration: 302,
                artist: "SoundHelix Neon",
                album: "Meine Night Sessions",
                seriesID: "meine-demo-music",
                episode: 3,
                episodeTotal: 6
            ),
            CatalogItem(
                id: "music-gio-bien",
                title: "Gió Biển Chiều Tà",
                subtitle: "SoundHelix · Acoustic LRC",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3",
                coverURL: "https://images.unsplash.com/photo-1459749411175-04bf5292ceea?auto=format&fit=crop&w=640&q=80",
                rating: 9.0,
                badge: "MP3",
                tags: ["Nhạc", "Chill", "LRC"],
                lyrics: sampleLRC3,
                duration: 344,
                artist: "SoundHelix Coastal",
                album: "Meine Night Sessions",
                seriesID: "meine-demo-music",
                episode: 4,
                episodeTotal: 6
            ),
            CatalogItem(
                id: "music-hoa-nang",
                title: "Hoa Nắng Ban Mai",
                subtitle: "SoundHelix · Lo-Fi LRC",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-5.mp3",
                coverURL: "https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?auto=format&fit=crop&w=640&q=80",
                rating: 8.9,
                badge: "MP3",
                tags: ["Nhạc", "Lo-Fi"],
                lyrics: sampleLRC4,
                duration: 353,
                artist: "SoundHelix Lo-Fi",
                album: "Meine Night Sessions",
                seriesID: "meine-demo-music",
                episode: 5,
                episodeTotal: 6
            ),
            CatalogItem(
                id: "music-ngan-ha",
                title: "Dải Ngân Hà Tĩnh Lặng",
                subtitle: "SoundHelix · Synthwave LRC",
                kind: .music,
                symbol: "music.note",
                streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-6.mp3",
                coverURL: "https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?auto=format&fit=crop&w=640&q=80",
                rating: 9.3,
                badge: "MP3",
                tags: ["Nhạc", "Synthwave"],
                lyrics: sampleLRC5,
                duration: 279,
                artist: "SoundHelix Orbital",
                album: "Meine Night Sessions",
                seriesID: "meine-demo-music",
                episode: 6,
                episodeTotal: 6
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

    private static let sampleTTML2 = """
    <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
      <body>
        <div>
          <p begin="00:01.00" end="00:06.50"><span begin="00:01.00" end="00:02.10">Chuyến </span><span begin="00:02.10" end="00:03.20">tàu </span><span begin="00:03.20" end="00:04.30">cuối </span><span begin="00:04.30" end="00:05.30">rời </span><span begin="00:05.30" end="00:06.50">sân ga</span></p>
          <p begin="00:07.00" end="00:12.80"><span begin="00:07.00" end="00:08.10">Mặt </span><span begin="00:08.10" end="00:09.20">kính </span><span begin="00:09.20" end="00:10.40">đọng </span><span begin="00:10.40" end="00:11.60">giọt </span><span begin="00:11.60" end="00:12.80">sương khuya</span></p>
          <p begin="00:13.50" end="00:19.40"><span begin="00:13.50" end="00:14.70">Đường </span><span begin="00:14.70" end="00:15.90">ray </span><span begin="00:15.90" end="00:17.40">lấp lánh </span><span begin="00:17.40" end="00:19.40">ánh đèn</span></p>
          <p begin="00:20.00" end="00:26.20"><span begin="00:20.00" end="00:21.30">Gió </span><span begin="00:21.30" end="00:22.60">mang </span><span begin="00:22.60" end="00:24.20">hương cà phê </span><span begin="00:24.20" end="00:26.20">ấm áp</span></p>
          <p begin="00:27.00" end="00:33.50"><span begin="00:27.00" end="00:28.50">Bình </span><span begin="00:28.50" end="00:30.00">minh </span><span begin="00:30.00" end="00:31.80">ghé ngang </span><span begin="00:31.80" end="00:33.50">đồi thông</span></p>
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

    private static let sampleBilingualLRC = """
    [00:01.00]City lights shimmer across the midnight glass
    [00:01.00]Ánh đèn phố lấp lánh qua ô kính nửa đêm
    [00:07.50]Quiet neon rivers flowing through the rain
    [00:07.50]Những dòng sông đèn neon lặng lẽ trôi trong mưa
    [00:14.20]Turn the screen sideways and let the melody breathe
    [00:14.20]Xoay ngang màn hình để giai điệu tràn ngập không gian
    [00:21.00]Every chord remembers a summer by the bay
    [00:21.00]Từng hợp âm gợi nhớ mùa hè bên vịnh biển
    [00:28.50]Drifting slowly into the warm horizon
    [00:28.50]Trôi thật khẽ về phía chân trời ấm áp
    """

    private static let sampleLRC3 = """
    [00:01.20]Gió biển thổi qua triền cát trắng
    [00:07.80]Mặt trời nghiêng bóng cuối chân mây
    [00:14.50]Tiếng sóng vỗ nhịp nhàng êm ái
    [00:21.40]Gửi lại đây những muộn phiền hôm qua
    """

    private static let sampleLRC4 = """
    [00:01.00]Nắng sớm len qua khung cửa gỗ
    [00:08.00]Tách trà ấm tỏa hương dịu dàng
    [00:15.20]Trang sách mở ra một ngày mới
    [00:22.60]Lòng nhẹ tênh giữa phố bình yên
    """

    private static let sampleLRC5 = """
    [00:01.50]Ngàn vì sao lấp lánh phía chân trời
    [00:08.40]Con tàu đêm băng qua dải ngân hà
    [00:15.80]Âm thanh ngân vang không gian tĩnh lặng
    [00:23.00]Chạm tay vào ánh sáng của tương lai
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
