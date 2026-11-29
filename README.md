# Meine v2

Siêu ứng dụng giải trí native cho iOS 18+ viết hoàn toàn bằng Swift / SwiftUI / Metal / AVFoundation kết hợp **VLCKit 4 (FFmpeg)** cho giải mã video & lossless đa định dạng.

- **Bundle ID:** `app.meine.ios`
- **Phiên bản:** `2.0` (iOS 18.0+)
- **Ngôn ngữ thiết kế:** Icon-First & Zero-Redundant-Text · Liquid Glass (`.ultraThinMaterial`) · Progressive Reveal ("UI hiện dần") · Ma trận 12 màu HSB tự động tương phản Relative Luminance (`#1E1E1E` / `#F5F5F7`)

## Tính năng cốt lõi (Meine v2)

- **Trang chủ Siêu nguồn JSON/YAML & SDUI v2:** Hỗ trợ đầy đủ `VStack`, `HStack`, `ZStack`, `DynamicGrid` (1–6 cột), `ScrollContainer` (ngang/dọc), `GlassCard`, `HeroCarousel`, `MediaCard` (huy hiệu, xếp hạng, thanh tiến trình), `ParallaxBanner`, `SegmentedPills` và `FilterSheetTrigger`. Nạp qua URL, Clipboard, Quét mã QR trực tiếp (`AVCaptureSession`), Tệp `.json`, Google Drive Public Folder (không OAuth 60 phút) và Thư mục máy (`Security-Scoped Bookmarks`). Tự động cập nhật ngầm qua ETag (`If-None-Match`) và Failover gương tự động.
- **Truyện chữ (Novel Engine):** Bóc tách EPUB 2/3 phân cấp Quyển → Chương (nạp ảo từng chương, giải nén DEFLATE qua Apple `Compression`), tách chương Heuristic Regex, Dịch thay thế tại chỗ (Dịch thường Apple/Google/DeepL & Dịch AI 4 lớp: Bảng xưng hô 3 cột, Prompt kép + Presets dùng chung, Universal AI Gateway, Bảng lỗi cấm lặp lại), Dịch hàng loạt (Dịch tiếp SHA-256 / Dịch tất cả) hỗ trợ `BGProcessingTaskRequest`, Khóa neo TextKit 2 chống nhảy trang, TTS SSML đổi cao độ câu thoại + Bảng sửa phát âm + Localhost LAN TTS + Hòa âm Ducking 20%, nạp font `.ttf`/`.otf` qua CoreText có quét dấu tiếng Việt.
- **Truyện tranh (Manga & Webtoon Engine):** Đọc stream `.zip`/`.cbz` không giải nén (mô hình Tachimanga + Ring-Buffer nạp trước 5 trang, giữ RAM tối ưu), 5 chế độ đọc (Webtoon 0px, Trang đơn dọc snap iOS 18, Ngang LTR/RTL, Trang đôi iPad), Shader GPU Metal **Smart Invert** (giữ màu da & tranh màu), **Enhance Unsharp Mask**, **Auto-Crop** cắt viền trắng, Bản đồ vùng chạm có xem trước trực quan, Tự cuộn + Hẹn giờ tắt + Nhấn giữ cuộn nhanh.
- **Âm nhạc & Lời động (Audio & Lyric Engine):** Lời `.ttml` sáng từng âm tiết karaoke, `.lrc` nâng cao & `.srt`; 3 nền phát nhạc (**Fluid Mesh Metal Shader 120fps** trích xuất 4 màu từ bìa album, Nền đơn sắc 12 màu HSB, Ảnh cá nhân `PhotosPicker`); 10-Band Audiophile EQ + Bass Boost + ReplayGain EBU R128 + Crossfade + Gapless + VLCKit giải mã FLAC/OPUS/OGG/APE/DSD; Tạo thiệp trích dẫn lời nhạc tỉ lệ `9:16` và `1:1`; Điều phối âm thanh trung tâm `AudioSessionCoordinator` & Smart Sleep Timer fade-out 60 giây.
- **Phim dài, Phim ngắn & Shorts:** Trình phát lai **Apple VideoToolbox (`AVPlayer`) + VLCKit 4 (`FFmpeg`)** tự động dự phòng cho MKV/AVI/WEBM/AV1/TrueHD/DTS; AirPlay, PiP, Khóa xoay ngang, Khử viền đen thông minh, Dải đệm an toàn 24pt + Khóa góc vuốt > 60° chỉnh sáng/âm lượng, Tua kèm ảnh xem trước (`AVAssetImageGenerator`), Phụ đề `.srt`/`.ass`/`.ssa`/`.vtt` tùy biến hộp nền 0–100% + Tìm OpenSubtitles + Đạn mạc Danmaku; Feed Shorts 9:16 chuẩn PineDrama (1 `AVPlayer` duy nhất + proxy tải trước 2MB đĩa + Khay chọn tập 1–100).
- **Thư viện Riêng & Bảo mật:** Danh sách đọc, Playlist nhạc, Album phim ngắn chế độ **Private** (mã hóa AES-GCM-256 + Face ID / Touch ID / PIN) và **Public** (xuất JSON & mã QR chia sẻ trực tiếp không qua máy chủ).
- **Cài đặt Tổng (đúng 4 mục):** Quản lý Nguồn · Universal AI Gateway (minh bạch lỗi 429/401/Localhost, không tự đổi ngầm) · Hạn mức Bộ nhớ đệm LRU & Công tắc Dịch ngầm · Sao lưu & Phục hồi mã hóa `.meinebackup`.

## Đóng gói & Cài đặt `.ipa` chưa ký (GitHub Actions)

1. Mở tab **Actions → Build Unsigned IPA** trên `MayMayne/Meine-iOS`.
2. Mỗi lần push lên `main` (hoặc bấm **Run workflow**), CI sẽ:
   - Sinh `Meine.xcodeproj` (`scripts/gen_xcodeproj.py`) & tải gói SPM `VLCKitSPM` (`4.0.0-alpha.21`).
   - Chạy toàn bộ unit tests `MeineTests` trên iOS Simulator.
   - Archive bản Release `iphoneos` (kèm `default.metallib` & `VLCKit.framework`) và đóng gói thành artifact **`Meine-v2-unsigned-ipa`** (`Meine-v2-unsigned.ipa`).
3. Cài lên iPhone/iPad qua **TrollStore**, **SideStore**, **AltStore**, **Sideloadly**, hoặc thiết bị Jailbreak có AppSync Unified.
