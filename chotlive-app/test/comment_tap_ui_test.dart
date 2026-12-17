import 'dart:async';
// Compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/main.dart';
import 'package:chotlive/models/models.dart';
import 'package:chotlive/services/comment_source.dart';
import 'package:chotlive/services/local_database.dart';
import 'package:chotlive/services/printer_service.dart';
import 'package:chotlive/services/printer_types.dart';
import 'package:chotlive/services/settings_service.dart';
import 'package:chotlive/services/telemetry_service.dart';
import 'package:chotlive/services/ticket_service.dart';

class FakeSource extends CommentSource {
  final events = StreamController<LiveComment>.broadcast(sync: true);
  FakeSource(TelemetryService telemetry) : super(telemetry: telemetry);
  @override
  Stream<LiveComment> get commentStream => events.stream;
  @override
  void dispose() {
    events.close();
    super.dispose();
  }
}

class FakePrinter extends PrinterService {
  final sent = <String>[];
  FakePrinter(SettingsService settings) : super(settings: settings);
  @override
  Future<PrintDispatch> dispatchTicket({
    required String nickname,
    required String uniqueId,
    required String comment,
    required DateTime timestamp,
    int amount = 0,
    bool calibration = false,
  }) async {
    sent.add(comment);
    return const PrintDispatch(
      DispatchState.transmitted,
      'Test transport accepted bytes',
    );
  }
}

class FakeDatabase extends LocalDatabase {
  final saved = <PrintedTicket>[];
  @override
  Future<int> insertTicket(PrintedTicket ticket) async {
    saved.add(ticket);
    return saved.length;
  }
}

void main() {
  testWidgets(
    'comments appear first; each tap dispatches without a confirmation dialog',
    (tester) async {
      // Màn hình điện thoại 1080×2400 (≈ 412×915 dp).
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final settings = SettingsService(), telemetry = TelemetryService();
      final db = FakeDatabase(),
          source = FakeSource(telemetry),
          printer = FakePrinter(settings);
      final tickets = TicketService(
        printerService: printer,
        localDatabase: db,
        telemetryService: telemetry,
      );
      await tester.pumpWidget(
        ChotLiveApp(
          settings: settings,
          localDb: db,
          telemetry: telemetry,
          commentSource: source,
          printerService: printer,
          ticketService: tickets,
        ),
      );
      // 4 thanh dưới đáy theo thứ tự yêu cầu.
      for (final label in ['Vào LIVE', 'Lịch sử in', 'Tổng hợp', 'Cài đặt']) {
        expect(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }
      final comment = LiveComment(
        msgId: 'same',
        uniqueId: 'khach',
        nickname: 'Nguyễn Thị Ánh',
        comment: 'Đỏ trắng ắ ằ ệ ự',
        tRelayRecv: 1,
        tAppRecv: 1,
      );
      source.events.add(comment);
      await tester.pump();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text(comment.comment));
        await tester.pump();
        expect(find.byType(AlertDialog), findsNothing);
      }
      expect(printer.sent, [comment.comment, comment.comment]);
      expect(comment.printCount, 2);
      expect(db.saved.length, 2);
      // Cài đặt chứa: chỉnh sửa phiếu in, máy in, quản trị, chế độ B.
      await tester.tap(find.text('Cài đặt'));
      await tester.pump();
      for (final item in [
        'Thiết lập nhanh',
        'Chỉnh sửa phiếu in',
        'Máy in',
        'Quản trị',
        'Chế độ B',
      ]) {
        expect(
          find.descendant(of: find.byType(ListTile), matching: find.text(item)),
          findsOneWidget,
        );
      }
      await tester.pumpWidget(const SizedBox());
      printer.dispose();
      source.dispose();
      settings.dispose();
      telemetry.dispose();
    },
  );
}
