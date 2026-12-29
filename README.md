# KZReader iOS (Hỗ trợ iPhone 7 • iOS 15.8.8)

Bản chuyển đổi **100% Native SwiftUI + UIKit** từ ứng dụng Android KZReader, tối ưu riêng cho **iPhone 7 (chip A10 Fusion, 2GB RAM, `arm64`, iOS 15.0 – 15.8.8)**.

## Tính năng đã chuyển đổi
- **Truyện tranh**: `TruyenQQ`, `ZetTruyen` (Trang chủ đề cử, BXH, Mới cập nhật, Ngẫu nhiên, Tìm kiếm & Bộ lọc nâng cao, Nâng cấp ảnh bìa độ nét cao).
- **Trình đọc Manga/Webtoon**: Cuộn dọc Webtoon, Lật ngang Trái→Phải & Phải→Trái, chỉnh độ rộng trang, giữ sáng màn hình, bộ lọc ánh sáng xanh màu đỏ toàn app, làm nét ảnh **CoreImage** (`sharpness`, `contrast`, `inkBoost`, `saturation`) & Film Grain, chọn chương nhanh, mở nhạc nền khi đọc.
- **Truyện chữ / Light Novel**: `WebNovel.vn`, `Hako Light Novel` (chống chặn failover qua `ln.hako.vn`, `docln.net`, `docln.sbs`, nhóm theo tập, ảnh minh họa nội dung).
- **Studio Phông chữ & Giọng đọc TTS**:
  - Đủ 9 phông tiếng Việt đóng gói sẵn (`Lora`, `Literata`, `Newsreader`, `Merriweather`, `Spectral`, `Source Serif 4`, `Be Vietnam Pro`, `Lexend`, `Plus Jakarta Sans`).
  - Nhập phông `.ttf`/`.otf` từ ứng dụng Tệp kèm kiểm tra độ phủ dấu Tiếng Việt bằng **CoreText**.
  - **Edge Neural AI TTS** miễn phí (Hoài My & Nam Minh) qua `URLSessionWebSocketTask` + bộ nhớ đệm MP3 80MB offline.
  - **Giọng Offline iOS (`AVSpeechSynthesizer`)** tự động dự phòng khi mất mạng + Hẹn giờ ngủ.
- **Trình nghe nhạc & Karaoke**:
  - Nhạc Online từ **NhacCuaTui** (đọc SSR `__NUXT_DATA__`, playlist đọc truyện, BXH VN/US-UK/K-Pop, tìm kiếm, yêu thích).
  - Nhập nhạc từ máy (MP3, M4A, FLAC, WAV), phát nền khi khóa màn hình (`MPNowPlayingInfoCenter` & `MPRemoteCommandCenter`), hẹn giờ tắt.
  - Lời **Karaoke** đa nguồn (`LyricsPlus`, `BetterLyrics TTML`, `LRCLIB`, `NhacCuaTui`), chế độ Song ca, hiệu ứng Apple Glow, bù độ trễ & chạm câu để tua.
- **Tủ truyện Offline (Local-only)**: Theo dõi, Lịch sử tiến độ đọc, Tải chương offline (lưu cả ảnh minh họa Light Novel) — không yêu cầu Firebase / `GoogleService-Info.plist`.
- **Tối ưu cho iPhone 7 (2GB RAM)**: Giới hạn bộ nhớ đệm ảnh 40MB, tự giải phóng khi nhận cảnh báo RAM, giảm độ phân giải ảnh bằng `CGImageSourceCreateThumbnailAtIndex` để tránh văng app.

## Cách build file `.ipa` (không cần máy Mac)
1. Push nhánh có thư mục `ios/` và `.github/workflows/build-ios.yml` lên GitHub.
2. Vào tab **Actions** trên GitHub → chọn workflow **Build iOS IPA (iPhone 7 / iOS 15.0+)** → bấm **Run workflow** (hoặc tự chạy khi push thay đổi trong `ios/`).
3. Sau khi build xong (~3–5 phút trên `macos-15`), tải artifact **`KZReader-iOS15-unsigned-ipa`** về máy.

## Cách cài lên iPhone 7 (iOS 15.8.8)
- **TrollStore** *(khuyên dùng nhất cho iOS 15.8.x)*: Mở file `KZReader-iOS15.ipa` bằng TrollStore để cài vĩnh viễn không cần gia hạn 7 ngày.
- **Sideloadly / AltStore**: Kéo thả `KZReader-iOS15.ipa` vào Sideloadly (Windows/macOS) hoặc AltStore để ký bằng Apple ID cá nhân (miễn phí, gia hạn 7 ngày/lần).
- **Máy Mac có Xcode**:
  ```bash
  brew install xcodegen
  cd ios && xcodegen generate
  open KZReader.xcodeproj
  ```
