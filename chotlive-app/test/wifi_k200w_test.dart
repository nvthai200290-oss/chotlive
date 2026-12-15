import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/services/printer_types.dart';
import 'package:chotlive/services/receipt_renderer.dart';
import 'package:chotlive/services/wifi_esc_pos_printer_service.dart';

/// Máy in giả lập: nhận byte qua TCP, trả lời lệnh trạng thái DLE EOT 1.
class FakeK200W {
  final ServerSocket server;
  final received = <int>[];
  final clients = <Socket>[];
  FakeK200W(this.server) {
    server.listen((client) {
      clients.add(client);
      client.listen((data) {
        received.addAll(data);
        for (var i = 0; i + 2 < data.length; i++) {
          if (data[i] == 0x10 && data[i + 1] == 0x04 && data[i + 2] == 0x01) {
            client.add(const [0x16]); // máy sẵn sàng
          }
        }
      }, onError: (_) {});
    });
  }
  static Future<FakeK200W> start([int port = 0]) async =>
      FakeK200W(await ServerSocket.bind(InternetAddress.loopbackIPv4, port));
  int get port => server.port;
  Future<void> powerOff() async {
    for (final c in clients) {
      c.destroy();
    }
    await server.close();
  }
}

const receipt = ReceiptData(
  shopName: 'Cửa hàng Thái',
  shopPhone: '0123456789',
  nickname: 'Nguyễn Thị Ánh',
  uniqueId: 'anh',
  comment: 'Chốt áo đỏ size L',
  footer: 'Cảm ơn!',
  time: '16/12/2026 00:00:00',
  fontScale: 1,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('connects, answers heartbeat and prints ESC/POS bytes', () async {
    final printer = await FakeK200W.start();
    addTearDown(printer.powerOff);
    final wifi = WifiEscPosPrinterService(ReceiptRenderer());
    expect(await wifi.connect('127.0.0.1', printer.port), true);
    expect(await wifi.isAlive(), true);
    final r = await wifi.print(receipt, 80, true);
    expect(r.state, DispatchState.transmitted);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    // ESC @ (khởi tạo) phải có trong dữ liệu gửi tới máy in.
    final bytes = printer.received;
    var hasInit = false;
    for (var i = 0; i + 1 < bytes.length; i++) {
      if (bytes[i] == 0x1B && bytes[i + 1] == 0x40) hasInit = true;
    }
    expect(hasInit, true);
    await wifi.disconnect();
  });

  test(
    'reconnects automatically after the printer is switched back on',
    () async {
      var printer = await FakeK200W.start();
      final port = printer.port;
      final wifi = WifiEscPosPrinterService(ReceiptRenderer());
      expect(await wifi.ensureConnected('127.0.0.1', port), true);

      await printer.powerOff();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(await wifi.ensureConnected('127.0.0.1', port), false);

      printer = await FakeK200W.start(port);
      addTearDown(printer.powerOff);
      expect(await wifi.ensureConnected('127.0.0.1', port), true);
      final r = await wifi.print(receipt, 80, false);
      expect(r.transmitted, true);
      await wifi.disconnect();
    },
  );

  test('reports failure when no printer answers at the address', () async {
    final wifi = WifiEscPosPrinterService(ReceiptRenderer());
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();
    expect(await wifi.connect('127.0.0.1', port), false);
    final r = await wifi.print(receipt, 80, true);
    expect(r.state, DispatchState.failed);
  });
}
