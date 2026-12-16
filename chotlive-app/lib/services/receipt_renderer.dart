import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/models.dart';
import 'order_amount.dart';
import 'printer_types.dart';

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
    double y = 12;
    void block(
      String text,
      double size, {
      bool bold = false,
      bool center = false,
    }) {
      if (text.isEmpty) return;
      final painter =
          TextPainter(
            text: TextSpan(
              text: text,
              style: TextStyle(
                color: Colors.black,
                fontSize: size * r.fontScale,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            textDirection: TextDirection.ltr,
            textAlign: center ? TextAlign.center : TextAlign.left,
          )..layout(
            minWidth: width.toDouble() - 24,
            maxWidth: width.toDouble() - 24,
          );
      if (y + painter.height + 24 > maxHeightDots) {
        painter.dispose();
        throw StateError(
          'Nội dung quá dài. Hãy giảm cỡ chữ hoặc chia thành nhiều phiếu.',
        );
      }
      painter.paint(canvas, Offset(12, y));
      y += painter.height + 8;
      painter.dispose();
    }

    try {
      block(r.shopName, 26, bold: true, center: true);
      block(r.shopPhone.isEmpty ? '' : 'SĐT: ${r.shopPhone}', 20, center: true);
      block(r.nickname, 30, bold: true);
      block(formatTikTokId(r.uniqueId), 20);
      block(r.time, 18);
      block(r.comment, 32, bold: true);
      if (r.amount > 0) {
        block('THÀNH TIỀN: ${formatVnd(r.amount)}', 34, bold: true);
      }
      block(r.footer, 18, center: true);
    } catch (_) {
      recorder.endRecording().dispose();
      rethrow;
    }
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, (y + 12).ceil());
    } finally {
      picture.dispose();
    }
  }

  Future<Uint8List> escPos(ReceiptData r, int width, bool cut) async {
    final image = await render(r, width);
    try {
      final rgba = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final packed = await compute(packMonochrome, {
        'width': width,
        'height': image.height,
        'rgba': rgba.buffer.asUint8List(),
      });
      final stride = (width + 7) ~/ 8;
      return Uint8List.fromList([
        0x1b,
        0x40,
        0x1d,
        0x76,
        0x30,
        0,
        stride & 255,
        stride >> 8,
        image.height & 255,
        image.height >> 8,
        ...packed,
        0x1b,
        0x64,
        4,
        if (cut) ...[0x1d, 0x56, 0x42, 0],
      ]);
    } finally {
      image.dispose();
    }
  }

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
