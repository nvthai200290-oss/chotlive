# CHOTLIVE 2.1 — bản thử nghiệm Android

Đã build APK release thử nghiệm và kiểm tra chữ ký hợp lệ.

**In Bluetooth trực tiếp A318BT chưa hoàn thành.** Module A318BT đang khóa gửi byte cho đến khi có SDK/tài liệu/capture phù hợp với model và firmware. Không gửi thử lệnh ESC/POS hoặc TSPL vào A318BT khi chưa xác minh.

## Đã triển khai

- Bình luận ở tab đầu; mỗi chạm tạo một lệnh, không xác nhận lần hai, không lọc trùng, không chốt theo từ khóa, không có luồng A2.
- Hàng đợi FIFO chung cho in, quét, nối/ngắt; chụp nội dung và mẫu phiếu tại thời điểm chạm.
- ESC/POS riêng, tiếng Việt bằng ảnh raster; cắt giấy chỉ khi bật cho máy có dao cắt tương thích.
- Quét Bluetooth Classic/BLE, đọc SDP/GATT, sao chép JSON chẩn đoán; xử lý quyền Android 12+ và các phiên bản cũ phù hợp.
- Lưu máy mặc định, mẫu cửa hàng, chữ, khổ tem 40–80 mm và chiều cao 20–1000 mm. Tự nối lại hiện chỉ áp dụng ESC/POS khi ứng dụng ở trước màn hình.
- Chế độ dự phòng chia sẻ PNG qua Android Intent, cần thao tác tiếp trong ứng dụng nhận. Chưa xác nhận FlashLabel nhận Intent trên điện thoại của người dùng.
- Nhật ký phân biệt đã gửi dữ liệu, đã chia sẻ, bị chặn, lỗi; không xác nhận giấy ra khi chỉ truyền byte thành công.

## Kiểm thử

Analyzer không có lỗi/cảnh báo; 7 Flutter tests và 5 Node tests đạt. Relay với dependencies thật khởi động/phản hồi WebSocket cục bộ đạt; đã xử lý lỗi đọc địa chỉ LAN trên môi trường hạn chế. Chưa thử điện thoại, TikTok LIVE hoặc máy in thật. Bản này vẫn cần relay Node.js để nhận bình luận TikTok.

## Cài và sử dụng

Đọc [hướng dẫn Android](docs/KIEM_THU_ANDROID.md), [báo cáo](docs/BAO_CAO.md) và [xác minh A318BT](docs/XAC_MINH_A318BT_20261113.md). Yêu cầu Android 7.0/API 24 trở lên. Không gỡ bản cũ chỉ để vượt lỗi chữ ký.

## Build lại

Bộ công cụ đã dùng: Flutter 3.50.0, Java 21, Android SDK 36, Node.js 24. Trong `chotlive-app`, chạy `node build-android.js`. Đã kèm Android và pubspec.lock. APK nằm ở `build/app/outputs/flutter-apk/app-release.apk` sau khi build thành công. Đây là APK dùng khóa debug thử nghiệm.

Relay: trong `chotlive-relay`, chạy `npm ci` (hoặc `npm install` nếu không có lockfile), rồi `npm start`. Điện thoại và relay phải truy cập được nhau. Chưa cam kết độ trễ bằng 0 hay thời gian in thật.

Nguồn gốc trên Drive được giữ nguyên; bản cập nhật là ZIP riêng. `reference-original` giữ các kịch bản cũ để đối chiếu. `.github/workflows/build-apk.yml` là quy trình tham khảo, chưa chạy trên GitHub trong phiên này.

## Gộp với repo GitHub (16/12/2026)

Bản này lấy toàn bộ mã CHOTLIVE 2.1 trên Drive (13/11/2026) và giữ thêm từ GitHub: bộ đọc bình luận TikTok kiểu mới `chotlive-relay/comment_normalizer.js` (hỗ trợ dữ liệu v2 và v1, hiện `UID` số khi khách không có @ID), bài test của nó và `start-relay-windows.bat`. GitHub Actions chạy test và build APK mỗi lần đẩy mã.
