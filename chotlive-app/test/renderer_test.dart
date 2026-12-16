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
    'ESC/POS is sent in small raster bands that contain ink, cut is opt-in',
    () async {
      final renderer = ReceiptRenderer();
      final chunks = await renderer.escPosChunks(receipt, 576, false);
      expect(chunks.first, [0x1b, 0x40]);
      var rows = 0, ink = 0;
      for (final band in chunks.sublist(1, chunks.length - 1)) {
        expect(band.take(6), [0x1d, 0x76, 0x30, 0, 72, 0]);
        final h = band[6] + (band[7] << 8);
        expect(h, lessThanOrEqualTo(ReceiptRenderer.bandRows));
        expect(band.length, 8 + 72 * h);
        rows += h;
        for (final v in band.skip(8)) {
          if (v != 0) ink++;
        }
      }
      expect(rows, greaterThan(100));
      expect(ink, greaterThan(50), reason: 'receipt must not be blank');
      expect(chunks.last, [0x1b, 0x64, 5]);
      final cut = await renderer.escPosChunks(receipt, 576, true);
      expect(cut.last, [0x1b, 0x64, 5, 0x1d, 0x56, 0x41, 0]);
      final joined = await renderer.escPos(receipt, 576, true);
      expect(joined.length, cut.fold<int>(0, (s, c) => s + c.length));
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
