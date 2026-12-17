import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/models.dart';
import 'local_database.dart';
import 'printer_service.dart';
import 'telemetry_service.dart';
import 'order_amount.dart';
import 'order_file_service.dart';
import 'printer_types.dart';

class TicketService {
  final PrinterService printerService;
  final LocalDatabase localDatabase;
  final TelemetryService telemetryService;
  final OrderFileService? orderFile;

  /// Trả về mã phiên LIVE hiện tại (tự mở phiên nếu chưa có).
  final String Function()? liveSession;
  TicketService({
    required this.printerService,
    required this.localDatabase,
    required this.telemetryService,
    this.orderFile,
    this.liveSession,
  });

  /// Khách không chốt: hủy mọi phiếu của bình luận này, cập nhật lại file.
  Future<void> cancelOrder(LiveComment item) async {
    item.cancelled = true;
    await localDatabase.setCancelled(item.msgId, true);
    await orderFile?.refreshDay(DateTime.now());
  }

  /// Hoàn tác hủy.
  Future<void> restoreOrder(LiveComment item) async {
    item.cancelled = false;
    await localDatabase.setCancelled(item.msgId, false);
    await orderFile?.refreshDay(DateTime.now());
  }

  Future<void> setTicketCancelled(PrintedTicket t, bool cancelled) async {
    await localDatabase.setCancelled(t.msgId, cancelled);
    await orderFile?.refreshDay(
      DateTime.fromMillisecondsSinceEpoch(t.createdAt),
    );
  }

  /// Cham binh luan -> Tao phieu -> Gui lenh in ngay -> Luu SQLite bat dong bo.
  /// Khong chan trung: nguoi ban duoc phep cham lai cung 1 binh luan de in nhieu lan.
  Future<bool> tapAndPrintImmediately(
    LiveComment item, {
    required VoidCallback onStateChanged,
  }) async {
    final int tTapStart = DateTime.now().millisecondsSinceEpoch;
    final DateTime now = DateTime.fromMillisecondsSinceEpoch(tTapStart);
    item.lastPrintStatus = 'printing';
    onStateChanged();
    final amount = parseOrderAmount(item.comment);
    item.cancelled = false;
    final result = await printerService.dispatchTicket(
      nickname: item.nickname,
      uniqueId: item.uniqueId,
      comment: item.comment,
      timestamp: now,
      amount: amount,
    );
    final bool printedOk = result.transmitted;
    final int dispatchMs = DateTime.now().millisecondsSinceEpoch - tTapStart;
    if (printedOk) telemetryService.recordPrintDispatchLatency(dispatchMs);
    if (printedOk) {
      item.printCount += 1;
      item.lastPrintStatus = 'transmitted';
    } else {
      item.lastPrintStatus = result.state == DispatchState.shared
          ? 'shared'
          : result.state == DispatchState.blocked
          ? 'blocked'
          : 'error';
    }
    onStateChanged();
    final ticket = PrintedTicket(
      msgId: item.msgId,
      uniqueId: item.uniqueId,
      nickname: item.nickname,
      comment: item.comment,
      createdAt: tTapStart,
      printLatencyMs: dispatchMs,
      printSuccess: printedOk,
      dispatchState: result.state.name,
      amount: amount,
      sessionId: liveSession?.call() ?? '',
    );
    unawaited(
      localDatabase
          .insertTicket(ticket)
          .catchError((Object error) => -1)
          .then((_) => orderFile?.refreshDay(now)),
    );
    return printedOk;
  }
}
