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

class PrinterService extends ChangeNotifier with WidgetsBindingObserver {
  final SettingsService settings;
  final BluetoothBridge bridge;
  final SerialExecutor _queue = SerialExecutor();
  final ReceiptRenderer renderer = ReceiptRenderer();
  late final EscPosPrinterService _esc;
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
      isConnected = false;
      statusMessage = 'Đã ngắt kết nối.';
    });
  }

  Future<void> changeDriver(PrinterDriver driver) async {
    if (busy) return;
    await disconnectPrinter();
    await settings.savePrinterDriver(driver);
    _manualDisconnect = false;
    statusMessage = driver == PrinterDriver.flashLabelA318BT
        ? FlashLabelA318BTPrinterService.blockedReason
        : 'Đã đổi chế độ máy in.';
    _notify();
    await autoReconnectSavedPrinter();
  }

  Future<void> autoReconnectSavedPrinter() async {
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

  void _scheduleCheck() {
    _retry?.cancel();
    if (!_disposed &&
        !_manualDisconnect &&
        _foreground &&
        settings.printerDriver == PrinterDriver.escPos) {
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
  }) async => (await dispatchTicket(
    nickname: nickname,
    uniqueId: uniqueId,
    comment: comment,
    timestamp: timestamp,
  )).transmitted;
  Future<PrintDispatch> dispatchTicket({
    required String nickname,
    required String uniqueId,
    required String comment,
    required DateTime timestamp,
  }) {
    final receipt = ReceiptData(
      shopName: settings.shopName,
      shopPhone: settings.shopPhone,
      nickname: nickname,
      uniqueId: uniqueId,
      comment: comment,
      footer: settings.shopFooter,
      time: formatFullDateTime(timestamp),
      fontScale: settings.fontScale,
    );
    final driver = settings.printerDriver;
    final mac = settings.savedPrinterMac, name = settings.savedPrinterName;
    final paper = settings.paperWidthMm, cut = settings.autoCutPaper;
    final labelWidth = settings.labelWidthMm,
        labelHeight = settings.labelHeightMm;
    return _serial(() async {
      try {
        PrintDispatch result;
        if (driver == PrinterDriver.flashLabelA318BT) {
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
