import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'printer_types.dart';
import 'receipt_renderer.dart';

/// Existing receipt protocol stays isolated from FlashLabel.
class EscPosPrinterService {
  final ReceiptRenderer renderer;
  EscPosPrinterService(this.renderer);
  Future<bool> get connected => PrintBluetoothThermal.connectionStatus;
  Future<bool> connect(String address) =>
      PrintBluetoothThermal.connect(macPrinterAddress: address);
  Future<void> disconnect() async {
    await PrintBluetoothThermal.disconnect;
  }

  Future<PrintDispatch> print(
    ReceiptData receipt,
    int widthMm,
    bool cut,
  ) async {
    final chunks = await renderer.escPosChunks(
      receipt,
      widthMm == 80 ? 576 : 384,
      cut,
    );
    var ok = true;
    for (final c in chunks) {
      ok = await PrintBluetoothThermal.writeBytes(c);
      if (!ok) break;
    }
    return PrintDispatch(
      ok ? DispatchState.transmitted : DispatchState.failed,
      ok
          ? 'Đã gửi dữ liệu qua Bluetooth. Chưa có xác nhận giấy đã in.'
          : 'Truyền dữ liệu thất bại. Kiểm tra máy in trước khi chạm in lại.',
    );
  }
}
