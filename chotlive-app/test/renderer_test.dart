import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/services/printer_types.dart';
import 'package:chotlive/services/receipt_renderer.dart';

const receipt = ReceiptData(
  shopName: 'Cửa hàng',
  shopPhone: '0900000000',
  nickname: 'Nguyễn Thị Ánh',
  uniqueId: 'khach',
  comment: 'Đỏ, trắng, ắ ằ ẵ ặ ệ ự',
  footer: 'Cảm ơn',
  time: '11/11/2026',
  fontScale: 1,
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'monochrome packing pads rows, preserves MSB order and composites alpha',
    () {
      final pixels = Uint8List(9 * 4);
      for (var i = 0; i < 9; i++) {
        pixels[i * 4 + 3] = 255;
      }
      pixels[3] = 0; // Transparent black must remain white.
      final bytes = packMonochrome({'width': 9, 'height': 1, 'rgba': pixels});
      expect(bytes, [0x7f, 0x80]);
    },
  );
  test(
    'ESC/POS raster header matches actual image and cut is opt-in',
    () async {
      final renderer = ReceiptRenderer();
      final bytes = await renderer.escPos(receipt, 384, false);
      expect(bytes.take(8), [0x1b, 0x40, 0x1d, 0x76, 0x30, 0, 48, 0]);
      final height = bytes[8] + (bytes[9] << 8);
      expect(bytes.length, 10 + 48 * height + 3);
      expect(bytes.sublist(bytes.length - 3), [0x1b, 0x64, 4]);
      final cut = await renderer.escPos(receipt, 384, true);
      expect(cut.sublist(cut.length - 4), [0x1d, 0x56, 0x42, 0]);
    },
  );
  test('fallback PNG uses configured label dimensions', () async {
    final images = await ReceiptRenderer().labelPng(receipt, 75, 100);
    final codec = await ui.instantiateImageCodec(images.single);
    try {
      final frame = await codec.getNextFrame();
      expect(frame.image.width, (75 * 203 / 25.4).round());
      expect(frame.image.height, (100 * 203 / 25.4).round());
      frame.image.dispose();
    } finally {
      codec.dispose();
    }
  });
}
