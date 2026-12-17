import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/models.dart';
import 'order_amount.dart';
import 'printer_types.dart';
import '../models/receipt_template.dart';

class ReceiptRenderer {
  /// Bounds memory and rejects excess text visibly rather than silently cropping it.
  static const maxHeightDots = 12000;
  Future<ui.Image> render(ReceiptData r, int width) async {
    if (width < 200 || width > 640) {
      throw ArgumentError('Vùng in phải từ 200 đến 640 dot.');
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    // White backing avoids alpha-dependent inversion in third-party apps.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), maxHeightDots.toDouble()),
      Paint()..color = Colors.white,
    );
    final t = r.template;
    if (r.calibration) return _calibration(width, t);
    final margin = t.marginLeft.toDouble();
    double y = t.topPad.toDouble();
    void block(
      String text,
      double size, {
      bool bold = false,
      ReceiptAlign align = ReceiptAlign.left,
      double indent = 0,
    }) {
      if (text.isEmpty) return;
      final boxWidth = (width - 2 * margin - indent)
          .clamp(40, width)
          .toDouble();
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: Colors.black,
            fontFamily: 'Roboto',
            fontSize: size * r.fontScale,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: switch (align) {
          ReceiptAlign.center => TextAlign.center,
          ReceiptAlign.right => TextAlign.right,
          ReceiptAlign.left => TextAlign.left,
        },
      )..layout(minWidth: boxWidth, maxWidth: boxWidth);
      if (y + painter.height + 24 > maxHeightDots) {
        painter.dispose();
        throw StateError(
          'Nội dung quá dài. Hãy giảm cỡ chữ hoặc chia thành nhiều phiếu.',
        );
      }
      painter.paint(canvas, Offset(margin + indent, y));
      y += painter.height + t.lineGap;
      painter.dispose();
    }

    try {
      for (final line in t.lines) {
        if (!line.visible) continue;
        y += line.spaceBefore;
        if (line.field == ReceiptField.divider) {
          final thick = (line.size / 10).clamp(1, 8).toDouble();
          canvas.drawRect(
            Rect.fromLTWH(
              margin + line.indent,
              y,
              width - 2 * margin - line.indent,
              thick,
            ),
            Paint()..color = Colors.black,
          );
          y += thick + t.lineGap;
          continue;
        }
        block(
          receiptLineText(line, r),
          line.size,
          bold: line.bold,
          align: line.align,
          indent: line.indent.toDouble(),
        );
      }
    } catch (_) {
      recorder.endRecording().dispose();
      rethrow;
    }
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(
        width,
        (y + t.bottomPad).ceil().clamp(8, maxHeightDots),
      );
    } finally {
      picture.dispose();
    }
  }

  /// Phiếu thước đo: khung bao đúng vùng in, vạch mỗi 5/10 mm, số mm.
  /// Khung chạm mép giấy = vùng in đã kín bề ngang.
  Future<ui.Image> _calibration(int width, ReceiptTemplate t) async {
    const h = 360;
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    final black = Paint()..color = Colors.black;
    c.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), h.toDouble()),
      Paint()..color = Colors.white,
    );
    final stroke = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    c.drawRect(Rect.fromLTWH(1.5, 1.5, width - 3, h - 3.0), stroke);
    void text(
      String s,
      double x,
      double y,
      double size, {
      bool center = false,
    }) {
      final p = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            color: Colors.black,
            fontSize: size,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(c, Offset(center ? x - p.width / 2 : x, y));
      p.dispose();
    }

    for (var mm = 0; mm * 8 <= width; mm += 5) {
      final x = (mm * 8).toDouble().clamp(1.5, width - 1.5);
      final long = mm % 10 == 0;
      c.drawRect(Rect.fromLTWH(x - 1, 0, 2, long ? 40 : 22), black);
      c.drawRect(
        Rect.fromLTWH(x - 1, h - (long ? 40 : 22), 2, long ? 40 : 22),
        black,
      );
      if (long && mm > 0 && (mm * 8) < width - 20) {
        text('$mm', x, 44, 18, center: true);
      }
    }
    // Đường giữa và lề nội dung hiện tại.
    c.drawRect(Rect.fromLTWH(width / 2 - 1, 70, 2, 120), black);
    final m = t.marginLeft.toDouble();
    for (var y = 80.0; y < 300; y += 16) {
      c.drawRect(Rect.fromLTWH(m, y, 2, 8), black);
      c.drawRect(Rect.fromLTWH(width - m - 2, y, 2, 8), black);
    }
    text(
      'PHIẾU CĂN LỀ - vùng in ${width ~/ 8} mm',
      width / 2,
      200,
      22,
      center: true,
    );
    text(
      'Khung đen = mép vùng in. Nét đứt = lề chữ',
      width / 2,
      232,
      18,
      center: true,
    );
    text(
      'Vạch dài mỗi 10 mm, vạch ngắn 5 mm',
      width / 2,
      258,
      18,
      center: true,
    );
    text(
      'Đo khoảng trắng 2 bên để chỉnh "Lề"',
      width / 2,
      284,
      18,
      center: true,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, h);
    } finally {
      picture.dispose();
    }
  }

  /// Rows per raster band. Small bands keep the printer's receive buffer from
  /// overflowing (WiFi/BT modules can drop bytes on one huge image, which
  /// prints a long blank strip and loses the cut command).
  static const bandRows = 48;

  /// ESC/POS job split into pieces: [init, band 1, band 2, …, feed + cut].
  Future<List<Uint8List>> escPosChunks(
    ReceiptData r,
    int width,
    bool cut,
  ) async {
    final image = await render(r, width);
    try {
      final rgba = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final height = image.height;
      final packed = await compute(packMonochrome, {
        'width': width,
        'height': height,
        'rgba': rgba.buffer.asUint8List(),
      });
      final stride = (width + 7) ~/ 8;
      final chunks = <Uint8List>[
        Uint8List.fromList(const [0x1b, 0x40]), // ESC @ khởi tạo
      ];
      for (var top = 0; top < height; top += bandRows) {
        final rows = (height - top) < bandRows ? height - top : bandRows;
        final band = BytesBuilder(copy: false)
          ..add([0x1d, 0x76, 0x30, 0, stride & 255, stride >> 8])
          ..add([rows & 255, rows >> 8])
          ..add(
            Uint8List.sublistView(packed, top * stride, (top + rows) * stride),
          );
        chunks.add(band.takeBytes());
      }
      // GS V 65 n: máy tự đẩy dòng cuối tới đúng dao cắt (+ n điểm) rồi cắt.
      // Trước đây có thêm ESC d 5 nên dư ~2 cm giấy trắng cuối phiếu.
      final feedDots = (r.template.cutFeedMm * 8).clamp(0, 255);
      chunks.add(
        Uint8List.fromList(
          cut
              ? [0x1d, 0x56, 0x41, feedDots]
              : [0x1b, 0x64, 4], // không cắt: đẩy qua mép xé tay
        ),
      );
      return chunks;
    } finally {
      image.dispose();
    }
  }

  Future<Uint8List> escPos(ReceiptData r, int width, bool cut) async {
    final b = BytesBuilder(copy: false);
    for (final c in await escPosChunks(r, width, cut)) {
      b.add(c);
    }
    return b.takeBytes();
  }

  /// Short ASCII test with the printer's own font: no image. If this prints
  /// but the receipt does not, the problem is the image data, not the link.
  static Uint8List textSelfTest(bool cut) => Uint8List.fromList([
    0x1b, 0x40,
    0x1b, 0x61, 1, // căn giữa
    ...'CHOTLIVE TEST\n'.codeUnits,
    ...'Ket noi may in OK\n'.codeUnits,
    0x1b, 0x64, 5,
    if (cut) ...[0x1d, 0x56, 0x41, 0],
  ]);

  /// Fixed-height labels: fit the whole receipt on one image, never crop text.
  /// User may increase height or reduce font size if scaled text is too small.
  Future<List<Uint8List>> labelPng(
    ReceiptData r,
    double widthMm,
    double heightMm,
  ) async {
    final width = (widthMm * 203 / 25.4).round().clamp(320, 639).toInt();
    final height = (heightMm * 203 / 25.4).round().clamp(160, 8000).toInt();
    final source = await render(r, width);
    ui.Image? target;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(Colors.white, BlendMode.src);
      final scale = source.height <= height ? 1.0 : height / source.height;
      canvas.drawImageRect(
        source,
        Rect.fromLTWH(0, 0, width.toDouble(), source.height.toDouble()),
        Rect.fromLTWH(0, 0, width * scale, source.height * scale),
        Paint(),
      );
      final picture = recorder.endRecording();
      try {
        target = await picture.toImage(width, height);
      } finally {
        picture.dispose();
      }
      final data = (await target.toByteData(format: ui.ImageByteFormat.png))!;
      return [data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes)];
    } finally {
      target?.dispose();
      source.dispose();
    }
  }
}

// Executed off the UI isolate. Each row has ceil(width/8) bytes, MSB first.
Uint8List packMonochrome(Map<String, Object> input) {
  final width = input['width'] as int, height = input['height'] as int;
  final pixels = input['rgba'] as Uint8List;
  final stride = (width + 7) ~/ 8;
  final bytes = Uint8List(stride * height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      final a = pixels[i + 3];
      final lum =
          (299 * pixels[i] + 587 * pixels[i + 1] + 114 * pixels[i + 2]) ~/ 1000;
      final onWhite = (lum * a + 255 * (255 - a)) ~/ 255;
      if (onWhite < 160) bytes[y * stride + x ~/ 8] |= 1 << (7 - x % 8);
    }
  }
  return bytes;
}

/// Nội dung một dòng phiếu; rỗng = bỏ qua dòng (vd khách không có @ID).
String receiptLineText(ReceiptLine line, ReceiptData r) {
  String withPrefix(String value) => value.isEmpty ? '' : '${line.text}$value';
  switch (line.field) {
    case ReceiptField.shopName:
      return withPrefix(r.shopName);
    case ReceiptField.shopPhone:
      return withPrefix(r.shopPhone);
    case ReceiptField.nickname:
      return withPrefix(r.nickname);
    case ReceiptField.uniqueId:
      return withPrefix(formatTikTokId(r.uniqueId));
    case ReceiptField.time:
      return withPrefix(r.time);
    case ReceiptField.comment:
      return withPrefix(r.comment);
    case ReceiptField.amount:
      return r.amount > 0 ? withPrefix(formatVnd(r.amount)) : '';
    case ReceiptField.footer:
      return withPrefix(r.footer);
    case ReceiptField.divider:
      return '';
    case ReceiptField.custom:
      return line.text
          .replaceAll('{ten}', r.nickname)
          .replaceAll('{id}', formatTikTokId(r.uniqueId))
          .replaceAll('{binhluan}', r.comment)
          .replaceAll('{tien}', r.amount > 0 ? formatVnd(r.amount) : '')
          .replaceAll('{gio}', r.time)
          .replaceAll('{shop}', r.shopName)
          .replaceAll('{sdt}', r.shopPhone)
          .trim();
  }
}
