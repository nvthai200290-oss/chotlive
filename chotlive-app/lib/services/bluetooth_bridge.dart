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
  Future<void> sharePng(List<Uint8List> images) =>
      channel.invokeMethod<void>('sharePng', {'images': images});
}
