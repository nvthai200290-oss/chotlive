import 'bluetooth_bridge.dart';
import 'printer_types.dart';

/// Separate A318BT driver. No ESC/POS or TSPL bytes are sent by this class.
/// BLE service discovery alone does not establish a printer command language.
class FlashLabelA318BTPrinterService {
  final BluetoothBridge bridge;
  FlashLabelA318BTPrinterService(this.bridge);
  static const protocolVerified = false;
  static const blockedReason =
      'Chưa xác minh giao thức A318BT. Chưa gửi dữ liệu in. '
      'Hãy xuất chẩn đoán và đối chiếu SDK hoặc nhật ký máy thật.';
  Future<Map<String, dynamic>> inspect(PrinterDevice device) =>
      bridge.inspect(device);
  Future<PrintDispatch> print(ReceiptData receipt) async =>
      const PrintDispatch(DispatchState.blocked, blockedReason);
}
