import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/services/bluetooth_bridge.dart';
import 'package:chotlive/services/flashlabel_a318bt_printer_service.dart';
import 'package:chotlive/services/printer_types.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'A318BT refuses unverified printing and never invokes a transport',
    () async {
      var calls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BluetoothBridge.channel, (
            MethodCall call,
          ) async {
            calls++;
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(BluetoothBridge.channel, null),
      );
      final driver = FlashLabelA318BTPrinterService(BluetoothBridge());
      const receipt = ReceiptData(
        shopName: 'Cửa hàng Thái',
        shopPhone: '0123456789',
        nickname: 'Nguyễn Thị Ánh',
        uniqueId: 'anh',
        comment: 'Áo đỏ — đầm trắng',
        footer: 'Cảm ơn!',
        time: '11/11/2026 23:00:00',
        fontScale: 1,
      );
      final result = await driver.print(receipt);
      expect(result.state, DispatchState.blocked);
      expect(result.transmitted, false);
      expect(calls, 0);
    },
  );
}
