# Kiểm thử bằng điện thoại Android

Đây là kế hoạch nghiệm thu trên thiết bị thật, chưa thực hiện. Đã build APK release thử nghiệm và kiểm tra chữ ký hợp lệ.

## Thông tin cần ghi

- Model điện thoại, Android/API, model/firmware máy in, tên Bluetooth, khổ tem thật.
- Phiên bản Flutter, Java, Android SDK, `pubspec.lock`, mã bản build.
- Kết quả từng bước, thời gian, ảnh giấy và JSON chẩn đoán. Không dùng dữ liệu khách thật cho lần thử đầu.

## Phần mềm và quyền

| Bài thử | Kết quả cần đạt |
|---|---|
| Mở ứng dụng | Không lỗi; tab Bình luận xuất hiện đầu |
| Android 12+ từ chối quyền | Báo thiếu quyền; không báo đã nối/in |
| Android 12+ cấp quyền | Dùng Thiết bị lân cận; không hỏi vị trí cho quét trên 12+ |
| Android 6–11 quét | Xin vị trí khi cần quét; không xin vị trí chỉ để nối máy đã ghép đôi |
| Bluetooth tắt/không có adapter | Thông báo rõ và không kẹt trạng thái quét |
| Gõ mẫu phiếu khi trạng thái đổi | Không mất nội dung đang nhập |
| Mở/ngắt ứng dụng | Không có timer hoặc callback cập nhật vào widget đã hủy |
| Nâng từ DB phiên bản 1 | Giữ lịch sử, thêm dispatch_state, không mất dữ liệu |

## Xác minh A318BT trong bản hiện tại

1. Chọn chế độ A318BT; tìm thiết bị, đối chiếu địa chỉ, lưu mặc định.
2. Đọc GATT nếu có BLE, đọc SDP riêng nếu có Classic. Sao chép hai JSON; ghi rõ nếu `discoveryError`.
3. Bấm In thử và chạm bình luận. Kết quả hiện tại phải là **chưa xác minh/chưa gửi**; không tăng số đã gửi và không báo in thành công.
4. Không thử gửi ESC/POS/TSPL thăm dò tùy tiện. Thông tin UUID WRITE chỉ xác định khả năng truyền, chưa xác định ngôn ngữ in.

## Dự phòng chia sẻ ảnh

1. Chọn chế độ dự phòng; thử tem 75×100 mm với chuỗi `Nguyễn Thị Ánh — áo đỏ, đầm trắng: Ắ ằ ễ ộ ự đ`.
2. Kiểm tra bảng chọn Android. Nếu FlashLabel không có trong danh sách, ghi nhận không nhận Intent ở phiên bản này; không coi đó là in thành công.
3. Nếu có, chọn FlashLabel, chọn máy/khổ tem và bấm in. Ghi số thao tác thực tế. Kiểm tra đủ nội dung, lề, kích thước và dấu.
4. Thử bình luận dài. Toàn bộ ảnh phải vừa tem; nếu chữ nhỏ, tăng chiều cao. Không tự động đánh dấu `transmitted` sau chia sẻ.

## ESC/POS và thứ tự thao tác

1. Dùng máy hóa đơn ESC/POS đã xác nhận tương thích, ghép đôi Android, chọn driver, kết nối, in thử.
2. Thử 58/80 mm, cắt tắt/bật theo khả năng máy.
3. Chạm liên tiếp A, B, A. Kết quả mong đợi ba job, thứ tự A-B-A; không chặn lần A lặp.
4. Tắt máy trước khi gửi, bật lại, đưa ứng dụng về foreground. Kiểm tra kết nối lại và báo lỗi trung thực. Sau ngắt thủ công, không tự nối lại cho đến thao tác kết nối hoặc lần mở mới.
5. Ngắt nguồn khi đang in. Không tự nhận đã in xong; kiểm tra giấy và chủ động chạm lại nếu cần.

## TikTok LIVE và độ trễ

1. Chạy relay trên PC mà điện thoại truy cập được; kiểm tra kết nối phiên LIVE thật.
2. Tạo bình luận mới từ tài khoản thử; đo thời điểm relay nhận, app nhận, UI render, chạm và hoàn tất gửi dữ liệu.
3. P50/P95 hiện trong app chỉ đo từ **relay nhận đến UI**, không đo từ thời điểm TikTok phát sinh. Bộ đo gửi phiếu bao gồm thời gian xếp hàng; chưa đo thời gian giấy ra.
4. Thử luồng dồn bình luận và in liên tiếp; bảo đảm nhận bình luận không chờ SQLite hoặc Bluetooth.
5. Tắt/bật Wi-Fi, đổi phiên LIVE, ngắt khi đang kết nối. Callback của kết nối cũ không được ghi đè phiên mới.

Không có cam kết độ trễ bằng 0. Mạng, TikTok, relay, điện thoại và máy in đều ảnh hưởng; cần số đo thực tế.

## Thu nhật ký Bluetooth khi chưa có SDK

Theo hướng dẫn AOSP: bật Tùy chọn nhà phát triển → Bluetooth HCI snoop log, rồi khởi động lại Bluetooth. Dùng thiết bị/máy in thuộc quyền sử dụng của mình.

Đóng các phiên Bluetooth không liên quan; trong ứng dụng hãng, kết nối và in lần lượt ảnh trắng, ô đen, chữ tiếng Việt và hai khổ tem. Ghi thời điểm và hình giấy tương ứng. Xuất bugreport của điện thoại; tùy hãng máy, HCI log có thể nằm trong báo cáo hoặc cần trích bằng `btsnooz.py` chính thức. Không mặc định có thể đọc thư mục `/data/misc/bluetooth/logs` từ máy chưa root.

Phân tích bằng Wireshark: phân biệt RFCOMM/SPP và ATT/GATT; xác định endpoint, write request/command, giới hạn gói, framing và trả trạng thái. Chỉ sau khi đối chiếu nhiều mẫu và tài liệu hãng mới chốt encoder/decoder. Không suy ra TSPL vì dữ liệu có đoạn ASCII ngắn.

Tắt HCI snoop sau khi thu; nhật ký có thể chứa nội dung in và địa chỉ thiết bị. Nguồn: https://source.android.com/docs/core/connect/bluetooth/verifying_debugging

## Thông tin cần xin từ FlashLabel

- SDK/plugin/AAR, bản demo và tài liệu cho Android/Flutter; giấy phép dùng/phân phối.
- Xác nhận A318BT/firmware, transport, UUID, write mode, handshake/ACK và giới hạn gói.
- API bitmap/QR, DPI, printable dots, gap/black mark, chiều dài tem và trạng thái hết giấy/nắp mở.
- Cách nối lại và hủy một lệnh đang gửi; xác nhận SDK chạy độc lập, không yêu cầu mở ứng dụng hãng.

Trang hỗ trợ: https://pro.flashlabel.com/developer/

## Cài bản thử nghiệm

1. Trên Android 7.0 trở lên, tải APK trong thư mục bàn giao, mở tệp và bấm Cài đặt. Cấp quyền cài từ đúng ứng dụng đang mở tệp khi Android hỏi.
2. Mở CHOTLIVE. Tab Bình luận là tab đầu tiên. Thiết lập địa chỉ relay mà điện thoại truy cập được và tài khoản TikTok LIVE. `localhost` trên điện thoại không trỏ tới máy tính.
3. Vào Thiết lập nhanh, chọn đúng chế độ máy in và thực hiện bảng kiểm tra quyền, quét và chẩn đoán ở trên.
4. APK dùng khóa debug thử nghiệm; chưa cấu hình khóa phát hành. Nếu Android báo khác chữ ký khi cập nhật, giữ bản cũ và dữ liệu, xác định khóa ký cũ trước khi thay thế; không tự gỡ ứng dụng để tránh mất lịch sử/thiết lập.
5. Chế độ A318BT hiện chỉ chẩn đoán, In thử phải báo chưa xác minh và không gửi byte. Chia sẻ PNG là chế độ riêng, cần chọn ứng dụng và bấm in tiếp nếu ứng dụng nhận hỗ trợ.

Package: `vn.chotlive.app.chotlive`, phiên bản `2.1.0`, versionCode `2`. Không coi kiểm thử giả lập/mô phỏng là kết nối hay in thật.
