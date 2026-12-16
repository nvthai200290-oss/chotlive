import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'bluetooth_bridge.dart';
import 'local_database.dart';
import 'order_amount.dart';

/// Giữ file Excel (CSV) của từng ngày trong Tải xuống/CHOTLIVE luôn mới:
/// ghi lại sau mỗi lần in hoặc hủy đơn. Đơn đã hủy không có trong file.
class OrderFileService extends ChangeNotifier {
  final LocalDatabase db;
  final BluetoothBridge bridge;
  OrderFileService({required this.db, required this.bridge});

  String lastPath = '';
  String lastError = '';
  Future<void> _chain = Future.value();

  static String fileNameFor(DateTime day) =>
      'chotlive_${day.year}${day.month.toString().padLeft(2, '0')}${day.day.toString().padLeft(2, '0')}.csv';

  /// Ghi lần lượt, không chồng lệnh ghi lên nhau.
  Future<void> refreshDay(DateTime day) {
    _chain = _chain.then((_) => _write(day)).catchError((_) {});
    return _chain;
  }

  Future<void> _write(DateTime day) async {
    try {
      final summary = summarizeDay(await db.getTicketsForDay(day), day);
      final bytes = Uint8List.fromList(utf8.encode(buildDayCsv(summary)));
      lastPath = await bridge.saveDownload(bytes, fileNameFor(day), 'text/csv');
      lastError = '';
    } catch (e) {
      lastError = '$e';
    }
    notifyListeners();
  }
}
