import 'package:flutter/services.dart';
import 'printer_types.dart';

class BluetoothBridge {
  static const channel = MethodChannel('vn.chotlive/printer');
  Future<bool> permissions({bool scan = false, bool prompt = true}) async =>
      await channel.invokeMethod<bool>('permissions', {
        'scan': scan,
        'prompt': prompt,
      }) ??
      false;
  Future<bool> enabled() async =>
      await channel.invokeMethod<bool>('enabled') ?? false;
  Future<void> openSettings() => channel.invokeMethod<void>('openSettings');
  Future<List<PrinterDevice>> scan() async {
    final rows = await channel.invokeListMethod<Object?>('scan') ?? [];
    return rows
        .map((e) => PrinterDevice.fromMap(e as Map<Object?, Object?>))
        .toList();
  }

  Future<Map<String, dynamic>> inspect(PrinterDevice device) async =>
      Map<String, dynamic>.from(
        await channel.invokeMapMethod<String, dynamic>('inspect', {
              'address': device.macAdress,
              'ble': device.ble,
            }) ??
            {},
      );

  /// Mở bảng chia sẻ Android cho một tệp (Zalo, Drive, Lưu vào Tệp…).
  Future<void> shareFile(Uint8List bytes, String fileName, String mimeType) =>
      channel.invokeMethod<void>('shareFile', {
        'bytes': bytes,
        'name': fileName,
        'mime': mimeType,
      });
  Future<void> sharePng(List<Uint8List> images) =>
      channel.invokeMethod<void>('sharePng', {'images': images});
}
