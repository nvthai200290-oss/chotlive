import 'dart:async';
import 'dart:convert';
// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/models.dart';
import 'settings_service.dart';
import 'bluetooth_bridge.dart';
import 'esc_pos_printer_service.dart';
import 'flashlabel_a318bt_printer_service.dart';
import 'printer_types.dart';
import 'receipt_renderer.dart';
import 'serial_executor.dart';
import 'wifi_esc_pos_printer_service.dart';

class PrinterService extends ChangeNotifier with WidgetsBindingObserver {
  final SettingsService settings;
  final BluetoothBridge bridge;
  final SerialExecutor _queue = SerialExecutor();
  final ReceiptRenderer renderer = ReceiptRenderer();
  late final EscPosPrinterService _esc;
  late final WifiEscPosPrinterService _wifi;
  late final FlashLabelA318BTPrinterService flashLabel;
  Timer? _retry;
  bool _manualDisconnect = false, _disposed = false, _foreground = true;
  bool isConnected = false, isScanning = false;
  int _retrySeconds = 3;
  String statusMessage = 'Chưa kết nối máy in Bluetooth';
  String diagnosticJson = '';
  List<PrinterDevice> devices = [];
  PrinterService({required this.settings, BluetoothBridge? bridge})
    : bridge = bridge ?? BluetoothBridge() {
    _esc = EscPosPrinterService(renderer);
    _wifi = WifiEscPosPrinterService(renderer);
    flashLabel = FlashLabelA318BTPrinterService(this.bridge);
    WidgetsBinding.instance.addObserver(this);
  }
  bool get busy => _queue.pending > 0;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<T> _serial<T>(Future<T> Function() operation) async {
    final future = _queue.run(operation);
    _notify();
    try {
      return await future;
    } finally {
      _notify();
    }
  }

  Future<bool> requestBluetoothPermissions() => bridge.permissions(scan: true);
  Future<void> scanDevices() => _serial(() async {
    isScanning = true;
    _notify();
    try {
      if (!await bridge.permissions(scan: true)) {
        throw StateError('Cần quyền Bluetooth để dò thiết bị.');
      }
      if (!await bridge.enabled()) {
        throw StateError('Bluetooth đang tắt. Hãy bật trong Cài đặt Android.');
      }
      statusMessage = 'Đang dò Bluetooth Classic và BLE…';
      _notify();
      devices = await bridge.scan();
      devices.sort(
        (a, b) => (b.looksLikeFlashLabel ? 1 : 0).compareTo(
          a.looksLikeFlashLabel ? 1 : 0,
        ),
      );
      statusMessage =
          'Tìm thấy ${devices.length} thiết bị. Tên thiết bị chưa xác nhận giao thức in.';
    } catch (e) {
      statusMessage = '$e';
    } finally {
      isScanning = false;
    }
  });
  Future<void> inspectDevice(PrinterDevice device) => _serial(() async {
    try {
      if (!await bridge.permissions(scan: true)) {
        throw StateError('Chưa được cấp quyền Bluetooth.');
      }
      await _esc.disconnect();
      isConnected = false;
      statusMessage = 'Đang đọc SDP/GATT, không gửi lệnh in…';
      _notify();
      final data = await flashLabel.inspect(device);
      diagnosticJson = const JsonEncoder.withIndent('  ').convert({
        'app': 'CHOTLIVE 2.1.0',
        'observedAt': DateTime.now().toUtc().toIso8601String(),
        'protocolVerified': false,
        'device': data,
      });
      statusMessage =
          'Đã đọc chẩn đoán. Chưa xác nhận giao thức hoặc khả năng in A318BT.';
    } catch (e) {
      statusMessage = 'Chẩn đoán thất bại: $e';
    }
  });
  Future<bool> connectPrinter(String mac, String name) => _serial(() async {
    _manualDisconnect = false;
    try {
      await _esc.disconnect();
      isConnected = false;
      await settings.savePrinter(mac, name);
      if (settings.printerDriver != PrinterDriver.escPos) {
        statusMessage = settings.printerDriver == PrinterDriver.flashLabelShare
            ? 'Đã lưu máy mặc định. Chia sẻ ảnh cần chọn ứng dụng và bấm in trong ứng dụng đó.'
            : FlashLabelA318BTPrinterService.blockedReason;
        return false;
      }
      if (RegExp(r'a318|flashlabel', caseSensitive: false).hasMatch(name)) {
        statusMessage =
            'Thiết bị FlashLabel cần dùng trình điều khiển A318BT. Chưa gửi ESC/POS.';
        return false;
      }
      if (!await bridge.permissions()) {
        throw StateError('Chưa được cấp quyền Bluetooth.');
      }
      isConnected = await _esc.connect(mac);
      statusMessage = isConnected
          ? 'Đã kết nối ESC/POS: $name'
          : 'Không kết nối được $name.';
      return isConnected;
    } catch (e) {
      isConnected = false;
      statusMessage = 'Lỗi kết nối: $e';
      return false;
    } finally {
      _scheduleCheck();
    }
  });
  Future<void> disconnectPrinter() {
    _manualDisconnect = true;
    _retry?.cancel();
    return _serial(() async {
      await _esc.disconnect();
      await _wifi.disconnect();
      isConnected = false;
      statusMessage = 'Đã ngắt kết nối.';
    });
  }

  /// Lưu IP K200W và kết nối ngay; sau đó app tự giữ/tự nối lại kết nối.
  Future<bool> connectWifiPrinter(String host, int port) async {
    try {
      await settings.saveWifiPrinter(host, port);
    } catch (e) {
      statusMessage = '$e'.replaceFirst('Invalid argument(s): ', '');
      _notify();
      return false;
    }
    if (settings.printerDriver != PrinterDriver.wifiK200W) {
      await settings.savePrinterDriver(PrinterDriver.wifiK200W);
    }
    _manualDisconnect = false;
    _retrySeconds = 3;
    await _serial(() async {
      await _esc.disconnect();
      await _wifi.disconnect();
      isConnected = await _wifi.connect(
        settings.wifiPrinterHost,
        settings.wifiPrinterPort,
      );
      statusMessage = isConnected
          ? 'Đã kết nối K200W (${settings.wifiPrinterHost}). Chạm bình luận là in.'
          : 'Chưa nối được K200W tại ${settings.wifiPrinterHost}. App sẽ tự nối khi máy in bật.';
    });
    _scheduleCheck();
    return isConnected;
  }

  /// K200W: in vài dòng chữ bằng font của máy, không dùng ảnh.
  Future<PrintDispatch> printWifiTextTest() => _serial(() async {
    final host = settings.wifiPrinterHost;
    if (host.isEmpty) {
      return const PrintDispatch(
        DispatchState.failed,
        'Hãy nhập IP máy in K200W trước.',
      );
    }
    isConnected = await _wifi.connect(host, settings.wifiPrinterPort);
    final result = isConnected
        ? await _wifi.printTextTest(settings.autoCutPaper)
        : PrintDispatch(
            DispatchState.failed,
            'Không kết nối được K200W ($host).',
          );
    statusMessage = result.message;
    return result;
  });

  Future<void> changeDriver(PrinterDriver driver) async {
    if (busy) return;
    await disconnectPrinter();
    await settings.savePrinterDriver(driver);
    _manualDisconnect = false;
    statusMessage = driver == PrinterDriver.flashLabelA318BT
        ? FlashLabelA318BTPrinterService.blockedReason
        : driver == PrinterDriver.wifiK200W
        ? 'Nhập IP của K200W rồi bấm Kết nối WiFi.'
        : 'Đã đổi chế độ máy in.';
    _notify();
    await autoReconnectSavedPrinter();
  }

  Future<void> autoReconnectSavedPrinter() async {
    if (settings.printerDriver == PrinterDriver.wifiK200W) {
      return _autoReconnectWifi();
    }
    if (_disposed ||
        _manualDisconnect ||
        !_foreground ||
        busy ||
        settings.savedPrinterMac.isEmpty ||
        settings.printerDriver != PrinterDriver.escPos ||
        RegExp(
          r'a318|flashlabel',
          caseSensitive: false,
        ).hasMatch(settings.savedPrinterName)) {
      return;
    }
    await _serial(() async {
      try {
        if (!await bridge.permissions(prompt: false) ||
            !await bridge.enabled()) {
          isConnected = false;
          statusMessage = 'Bluetooth tắt hoặc thiếu quyền. Mở Thiết lập nhanh.';
          return;
        }
        isConnected = await _esc.connected;
        if (!isConnected) {
          isConnected = await _esc.connect(settings.savedPrinterMac);
        }
        _retrySeconds = isConnected
            ? 3
            : (_retrySeconds * 2).clamp(3, 30).toInt();
        statusMessage = isConnected
            ? 'Đã kết nối ESC/POS: ${settings.savedPrinterName}'
            : 'Đang chờ máy in để kết nối lại.';
      } catch (e) {
        isConnected = false;
        statusMessage = 'Chưa kết nối lại được: $e';
      } finally {
        _scheduleCheck();
      }
    });
  }

  Future<void> _autoReconnectWifi() async {
    if (_disposed ||
        _manualDisconnect ||
        !_foreground ||
        settings.wifiPrinterHost.isEmpty) {
      return;
    }
    if (busy) {
      _scheduleCheck();
      return;
    }
    await _serial(() async {
      final was = isConnected;
      try {
        isConnected = await _wifi.ensureConnected(
          settings.wifiPrinterHost,
          settings.wifiPrinterPort,
        );
      } catch (_) {
        isConnected = false;
      }
      _retrySeconds = isConnected
          ? 3
          : (_retrySeconds * 2).clamp(3, 10).toInt();
      if (isConnected != was || statusMessage.isEmpty) {
        statusMessage = isConnected
            ? 'Đã kết nối K200W (${settings.wifiPrinterHost}). Chạm bình luận là in.'
            : 'Đang chờ K200W (${settings.wifiPrinterHost}) bật để tự kết nối…';
      }
    });
    _scheduleCheck();
  }

  void _scheduleCheck() {
    _retry?.cancel();
    if (!_disposed &&
        !_manualDisconnect &&
        _foreground &&
        (settings.printerDriver == PrinterDriver.escPos ||
            settings.printerDriver == PrinterDriver.wifiK200W)) {
      _retry = Timer(Duration(seconds: _retrySeconds), () async {
        await autoReconnectSavedPrinter();
        if (!_disposed) _scheduleCheck();
      });
    }
  }

  Future<bool> enqueueTicketPrint({
    required String nickname,
    required String uniqueId,
    required String comment,
    required DateTime timestamp,
    int amount = 0,
  }) async => (await dispatchTicket(
    nickname: nickname,
    uniqueId: uniqueId,
    comment: comment,
    timestamp: timestamp,
    amount: amount,
  )).transmitted;

  /// In phiếu thước đo: khung viền vùng in, vạch mỗi 10 mm, để kiểm tra lề.
  Future<bool> printCalibration() async => (await dispatchTicket(
    nickname: '',
    uniqueId: '',
    comment: '',
    timestamp: DateTime.now(),
    calibration: true,
  )).transmitted;

  Future<PrintDispatch> dispatchTicket({
    required String nickname,
    required String uniqueId,
    required String comment,
    required DateTime timestamp,
    int amount = 0,
    bool calibration = false,
  }) {
    final receipt = ReceiptData(
      calibration: calibration,
      amount: amount,
      shopName: settings.shopName,
      shopPhone: settings.shopPhone,
      nickname: nickname,
      uniqueId: uniqueId,
      comment: comment,
      footer: settings.shopFooter,
      time: formatFullDateTime(timestamp),
      fontScale: settings.fontScale,
      template: settings.receiptTemplate,
    );
    final driver = settings.printerDriver;
    final mac = settings.savedPrinterMac, name = settings.savedPrinterName;
    final paper = settings.paperWidthMm, cut = settings.autoCutPaper;
    final labelWidth = settings.labelWidthMm,
        labelHeight = settings.labelHeightMm;
    return _serial(() async {
      try {
        PrintDispatch result;
        if (driver == PrinterDriver.wifiK200W) {
          final host = settings.wifiPrinterHost;
          if (host.isEmpty) {
            throw StateError('Hãy nhập IP máy in K200W trong Thiết lập.');
          }
          isConnected = await _wifi.connect(host, settings.wifiPrinterPort);
          if (!isConnected) {
            throw StateError(
              'Không kết nối được K200W ($host). Kiểm tra máy in đã bật và cùng WiFi.',
            );
          }
          result = await _wifi.print(receipt, paper, cut);
          isConnected = _wifi.connected;
        } else if (driver == PrinterDriver.flashLabelA318BT) {
          result = await flashLabel.print(receipt);
        } else if (driver == PrinterDriver.flashLabelShare) {
          final images = await renderer.labelPng(
            receipt,
            labelWidth,
            labelHeight,
          );
          await bridge.sharePng(images);
          result = const PrintDispatch(
            DispatchState.shared,
            'Đã mở chia sẻ ảnh. Hãy chọn FlashLabel nếu có, rồi kiểm tra khổ tem và bấm in. Chưa xác nhận in.',
          );
        } else {
          if (RegExp(r'a318|flashlabel', caseSensitive: false).hasMatch(name)) {
            throw StateError(
              'Chưa xác minh ESC/POS cho FlashLabel. Chọn chế độ A318BT.',
            );
          }
          if (_manualDisconnect || mac.isEmpty) {
            throw StateError('Hãy kết nối máy in trước.');
          }
          if (!await bridge.permissions(prompt: false)) {
            throw StateError('Chưa được cấp quyền Bluetooth.');
          }
          isConnected = await _esc.connected;
          if (!isConnected) isConnected = await _esc.connect(mac);
          if (!isConnected) throw StateError('Không kết nối được máy in.');
          result = await _esc.print(receipt, paper, cut);
          if (!result.transmitted) {
            await _esc.disconnect();
            isConnected = false;
          }
        }
        statusMessage = result.message;
        return result;
      } catch (e) {
        isConnected = false;
        statusMessage = 'Chưa gửi xong phiếu: $e';
        return PrintDispatch(DispatchState.failed, statusMessage);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(autoReconnectSavedPrinter());
    } else {
      _retry?.cancel();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
