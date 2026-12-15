# Báo cáo CHOTLIVE — FlashLabel A318BT

Ngày làm việc: 11/11/2026, giờ Việt Nam. Trạng thái: **bản mã nguồn tích hợp chưa nghiệm thu; chưa đạt mục tiêu chạm một lần in A318BT trực tiếp**.

## Kết quả xác minh thiết bị

| Nội dung | Kết quả | Căn cứ / phần còn thiếu |
|---|---|---|
| Bluetooth | Hãng xác nhận bản Bluetooth và ứng dụng Android/iOS | Chưa xác minh Classic SPP, BLE hay cả hai trên A318BT cụ thể |
| UUID, characteristic, write mode | Chưa xác minh | Không hard-code UUID giả định; mã Android có đọc SDP/GATT để lấy kết quả máy thật |
| Giao thức in | Chưa xác minh | Chưa có căn cứ gán ESC/POS, TSPL, CPCL, ZPL hoặc giao thức riêng |
| Độ phân giải | 203 DPI theo trang sản phẩm hãng | Cần đối chiếu model/firmware máy thật |
| Kích thước in | Hãng nêu rộng 40–80 mm, dài tối thiểu 20 mm | Chiều dài tối đa và vùng in thực tế cần SDK/self-test; giới hạn 1000 mm trong app là giới hạn phần mềm, không phải thông số hãng |
| Văn bản/bitmap/QR | Trang hãng liệt kê khả năng mã vạch/QR | Không chứng minh cú pháp lệnh; chưa gửi QR, bitmap hoặc văn bản cho A318BT |
| Tiếng Việt | App tạo ảnh chữ bằng Flutter cho ESC/POS/chia sẻ | Chưa kiểm tra font và giấy trên điện thoại thật; chưa gửi trực tiếp A318BT |
| SDK/API | FlashLabel Pro công bố dịch vụ SDK/API Android, iOS và Flutter | Trang yêu cầu liên hệ nhận bộ phát triển; chưa nhận AAR/plugin, tài liệu hàm, quyền sử dụng hoặc danh sách hỗ trợ A318BT |
| In không mở ứng dụng hãng | Chưa kết luận | Có thể triển khai nếu SDK/giao thức xác nhận hỗ trợ; chưa có bản tích hợp trực tiếp hoạt động |
| Intent dự phòng | Đã viết gửi PNG chuẩn Android | Chưa xác nhận FlashLabel/FlashLabel Pro đang cài có nhận Intent, chưa thử thao tác in |

Nguồn chính thức đã đọc:

1. Thông số A318: https://flashlabel.com/products/a318-label-printer
2. Tài liệu/driver hãng: https://flashlabel.com/pages/download-driver-user-manual
3. Hướng dẫn Android A318: https://help.flashlabel.com/support/solutions/articles/150000097308-setup-app-on-android
4. Trang cung cấp SDK/API: https://pro.flashlabel.com/developer/
5. Hãng hướng dẫn in ảnh/PDF bằng Android: https://help.flashlabel.com/support/solutions/articles/150000193687-how-to-print-images-and-pdfs-with-android
6. Quyền Bluetooth Android: https://developer.android.com/develop/connectivity/bluetooth/bt-permissions
7. Đọc SDP/GATT: https://developer.android.com/reference/android/bluetooth/BluetoothDevice và https://developer.android.com/reference/android/bluetooth/BluetoothGatt
8. Chia sẻ tệp: https://developer.android.com/reference/androidx/core/content/FileProvider
9. Thu nhật ký Bluetooth: https://source.android.com/docs/core/connect/bluetooth/verifying_debugging
10. Thư viện ESC/POS giữ riêng, khóa bản 1.2.1: https://pub.dev/packages/print_bluetooth_thermal

Không dùng một hướng dẫn TSPL của thương hiệu/model khác làm bằng chứng tương thích A318BT. Không tự suy ra lệnh in từ tên máy, ứng dụng hãng, Bluetooth type hay characteristic có cờ WRITE.

## Những thay đổi trong mã

| Thành phần | Thay đổi đã viết | Trạng thái xác thực |
|---|---|---|
| PrinterService | Điều phối FIFO, chụp mẫu phiếu khi chạm, lưu mặc định, trạng thái, tự nối lại ESC/POS khi ở foreground | Chưa chạy Flutter/thiết bị |
| FlashLabelA318BTPrinterService | Module riêng, chặn in khi chưa xác minh | Có kiểm thử Flutter được viết, chưa chạy |
| EscPosPrinterService | Cô lập ESC/POS, giữ raster và tùy chọn cắt | Chưa chạy hồi quy phần cứng |
| MainActivity.kt | Xin quyền đúng phiên bản, quét BLE/Classic, đọc GATT/SDP, chia sẻ PNG bằng FileProvider | Chưa biên dịch Kotlin hoặc thử Android |
| ReceiptRenderer | Chữ xuống dòng, nền trắng, đóng tài nguyên ảnh, đóng gói bitmap ở isolate phụ, PNG vừa khổ tem | Tests đã viết, chưa chạy Flutter |
| Thiết lập | Chọn driver, lưu máy, kích thước tem, nút thử, sao chép chẩn đoán | Chưa chạy UI Android |
| CommentSource | Không đưa in/SQLite vào đường nhận bình luận; vô hiệu hóa callback kết nối cũ; nối lại khi relay báo mất luồng; đóng tài nguyên | Tests socket cục bộ đã viết, chưa chạy Flutter |
| Shell | Tab Bình luận đầu tiên; gom yêu cầu dựng UI theo khung hình; giữ ô thiết lập/thủ công khi trạng thái đổi | Chưa đo độ trễ trên điện thoại |
| SQLite | Nâng phiên bản lên 2, giữ dữ liệu cũ và thêm dispatch_state | Chưa chạy migration thực tế |
| Relay | Giữ mã relay và dependencies hiện có | Đã thử chuyển tiếp bằng mô phỏng, chưa nối TikTok thật |

Không có logic chống trùng mới. Việc không tự phát lại một lệnh khi gửi lỗi không phải lọc/chặn lần chạm: người dùng có thể chủ động chạm lại, mỗi chạm vẫn là một job riêng.

## Kiểm thử và build — cập nhật 13/11/2026

- Flutter 3.50.0, Dart 3.14.0, Java OpenJDK 21.0.13, Gradle 9.5.0; SDK Android 34/35/36, build-tools 36.0.0, NDK 28.2.13676358.
- `flutter analyze lib test`: không có lỗi/cảnh báo.
- Flutter tests: **7/7 đạt**. Bao gồm giao diện Bình luận xuất hiện đầu tiên; chạm cùng bình luận hai lần tạo hai lệnh riêng, không có hộp xác nhận; FIFO phục hồi sau lỗi; WebSocket cục bộ; bitmap, PNG và khóa an toàn A318BT.
- Node tests: **5/5 đạt**, kiểm tra cấu hình Android Kotlin/Groovy và relay giữ bình luận trùng, tiếng Việt, phản hồi ping, tiếp tục khởi động khi hệ thống từ chối đọc địa chỉ LAN.
- Relay thật với 60 dependencies npm đã cài: khởi động và phản hồi WebSocket cục bộ (ping, JSON sai, tài khoản trống, ngắt kết nối) đạt. Đã sửa lỗi làm relay dừng khi `os.networkInterfaces()` bị hệ thống từ chối. Đã kèm package-lock.json. Chưa kết nối phiên LIVE thật.
- Đã kèm `pubspec.lock` và thư mục Android đã sinh/cấu hình. Minimum SDK thực tế: API 24, Android 7.0 trở lên.
- **Đã build APK release thử nghiệm và kiểm tra chữ ký hợp lệ.**

Môi trường Windows của phiên trước hiện không truy cập được. Phiên này khôi phục từ ZIP đã lưu trên Drive, áp dụng lại các sửa đổi cần thiết và thực hiện các kiểm tra trên Linux. Không có kết quả cuối của lần build Windows để báo thành công.

adb trong phiên này khởi động được nhưng danh sách thiết bị trống. Chưa mở ứng dụng trên điện thoại/giả lập, chưa thử TikTok LIVE thật, kết nối máy in hoặc chất lượng giấy. Các kết quả trên chỉ xác nhận phần mềm; không xác nhận A318BT in được. Xem `validation/` và `docs/XAC_MINH_A318BT_20261113.md`.

## Bảo toàn nguồn

Nguồn gốc ở thư mục Drive do người dùng cung cấp được giữ nguyên, không ghi đè hoặc xóa. Thư mục mới: `CHOTLIVE_2.1_A318BT_2026-11-11` nằm trong thư mục dự án gốc.

`CHOTLIVE_original_snapshot_20261111.zip` chứa các tệp app/relay đã đọc và trích xuất trong phiên, không phải bản sao byte đầy đủ của toàn thư mục Drive; không gồm node_modules và toàn bộ tài liệu đính kèm. Bản cập nhật nằm trong ZIP riêng. Các tệp build bị thay thế chỉ được chuyển vào `reference-original` trong bản cập nhật.

Nhiều tệp `.dart` trên Drive có MIME Word. Nội dung các tệp dịch vụ/main đã trích được; `models.dart` nhận dạng là DOCX nhưng bản byte nhận về không mở được ZIP hợp lệ. Mô hình trong bản cập nhật được dựng lại theo các chỗ sử dụng và schema SQLite. Tệp nhận về được giữ làm đối chiếu. Tệp tổng hợp `CHOTLIVE_v2.0_Full_Flutter_Code.md` không đọc được UTF-8; không tuyên bố đã kiểm tra toàn bộ nội dung của tài liệu này.

## Điều kiện để hoàn tất mục tiêu chính

1. Nhận SDK/plugin/AAR và demo chính hãng, xác nhận rõ hỗ trợ FlashLabel A318BT cùng firmware đang dùng; xác minh in không cần mở ứng dụng FlashLabel.
2. Hoặc lấy báo cáo SDP/GATT và HCI snoop từ thiết bị thuộc quyền sử dụng để xác định transport, framing, bitmap, luồng trả trạng thái và điều khiển tem.
3. Tích hợp phương thức SDK/giao thức thật vào module riêng; thử chia gói theo MTU/cơ chế ACK thực tế, không dùng giá trị đoán.
4. Analyzer và Flutter tests đã đạt; tiếp tục nghiệm thu trên điện thoại, tích hợp SDK/giao thức đã xác minh và kiểm thử A318BT thật.
5. Nghiệm thu một lần chạm, nhiều chạm theo thứ tự, in dấu tiếng Việt, mất kết nối, sai quyền, hết giấy, độ trễ và khả năng chạy lại.

Không gửi yêu cầu liên hệ hãng hoặc dữ liệu người dùng cho bên thứ ba trong phiên này.

## Xác minh bổ sung

Đã kiểm tra tĩnh APK FlashLabel Pro chính hãng phiên bản 1.2.8, versionCode 134. Có dấu vết A318BT, TSPL/CPCL và Bluetooth, nhưng chưa xác minh được ánh xạ model/firmware/transport/bộ lệnh. Không dùng sự cùng xuất hiện các chuỗi để bật giao thức. Báo cáo riêng: `XAC_MINH_A318BT_20261113.md`.
