// Chụp ảnh từng màn hình với font thật. Chạy:
//   flutter test screenshots_test/screens_test.dart --dart-define=OUT=/duong/dan
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chotlive/main.dart';
import 'package:chotlive/models/models.dart';
import 'package:chotlive/services/comment_source.dart';
import 'package:chotlive/services/local_database.dart';
import 'package:chotlive/services/printer_service.dart';
import 'package:chotlive/services/printer_types.dart';
import 'package:chotlive/services/settings_service.dart';
import 'package:chotlive/services/telemetry_service.dart';
import 'package:chotlive/services/ticket_service.dart';
import 'package:chotlive/theme/app_theme.dart';

const out = String.fromEnvironment('OUT', defaultValue: '/tmp/chotlive_shots');

class FakeSource extends CommentSource {
  final events = StreamController<LiveComment>.broadcast(sync: true);
  FakeSource(TelemetryService t) : super(telemetry: t);
  @override
  Stream<LiveComment> get commentStream => events.stream;
}

class FakePrinter extends PrinterService {
  bool ok;
  FakePrinter(SettingsService s, {this.ok = true}) : super(settings: s);
  @override
  bool get isConnected => ok;
  @override
  Future<PrintDispatch> dispatchTicket({
    required String nickname,
    required String uniqueId,
    required String comment,
    required DateTime timestamp,
    int amount = 0,
    bool calibration = false,
  }) async => const PrintDispatch(DispatchState.transmitted, 'ok');
}

class FakeDb extends LocalDatabase {
  final List<PrintedTicket> rows;
  FakeDb(this.rows);
  @override
  Future<List<PrintedTicket>> getTickets({String query = '', int limit = 300}) async =>
      rows;
  @override
  Future<List<PrintedTicket>> getTicketsForDay(DateTime day) async => rows
      .where((t) {
        final d = DateTime.fromMillisecondsSinceEpoch(t.createdAt);
        return d.year == day.year && d.month == day.month && d.day == day.day;
      })
      .toList();
  @override
  Future<int> insertTicket(PrintedTicket ticket) async => 1;
}

Future<void> loadFonts() async {
  final be = FontLoader('BeVietnamPro');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    be.addFont(rootBundle.load('assets/fonts/BeVietnamPro-$w.ttf'));
  }
  await be.load();
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
  final icons = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(File(
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ).readAsBytesSync())));
  await icons.load();
  final roboto = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.sublistView(File(
      '$flutterRoot/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    ).readAsBytesSync())));
  await roboto.load();
}

PrintedTicket tk(String msg, String id, String nick, String c, DateTime at,
        String ses, {bool cancelled = false}) =>
    PrintedTicket(
      msgId: msg,
      uniqueId: id,
      nickname: nick,
      comment: c,
      createdAt: at.millisecondsSinceEpoch,
      printLatencyMs: 40,
      printSuccess: true,
      amount: c.contains('300') ? 300000 : c.contains('150') ? 150000 : 120000,
      cancelled: cancelled,
      sessionId: ses,
    );

void main() {
  testWidgets('screenshots', (tester) async {
    Directory(out).createSync(recursive: true);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.runAsync(loadFonts);
    SharedPreferences.setMockInitialValues({
      'tiktokUniqueId': 'thaonguyen.live',
      'paperWidthMm': 80,
      'liveSessionId': 'live_b',
    });
    final settings = SettingsService();
    await tester.runAsync(settings.init);
    final telemetry = TelemetryService();
    final now = DateTime.now();
    final db = FakeDb([
      tk('1', 'ngoctram98', 'Ngọc Trâm', 'Chốt 2 áo hồng size M 300', now, 'live_b'),
      tk('2', 'baongoc.shop', 'Bảo Ngọc', 'Em lấy mẫu số 5 nha chị 150', now, 'live_b'),
      tk('3', 'linhlinh', 'Thùy Linh', 'chốt 120', now, 'live_b', cancelled: true),
      tk('4', 'ngoctram98', 'Ngọc Trâm', 'thêm 1 quần 120', now.subtract(const Duration(days: 1)), 'live_a'),
      tk('5', 'maianh', 'Mai Anh', 'chốt váy 300', now.subtract(const Duration(days: 1)), 'live_a'),
    ]);
    final source = FakeSource(telemetry);
    final printer = FakePrinter(settings);
    final tickets = TicketService(
      printerService: printer,
      localDatabase: db,
      telemetryService: telemetry,
      liveSession: settings.ensureLiveSession,
    );
    final key = GlobalKey();
    Future<void> shot(String name) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
        await tester.pump(const Duration(milliseconds: 300));
      }
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 2.625);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File('$out/$name.png').writeAsBytesSync(bytes!);
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ChotLiveApp(
          settings: settings,
          localDb: db,
          telemetry: telemetry,
          commentSource: source,
          printerService: printer,
          ticketService: tickets,
        ),
      ),
    );
    await shot('01_vao_live_trong');

    LiveComment c(String id, String nick, String text) => LiveComment(
      msgId: id,
      uniqueId: id,
      nickname: nick,
      comment: text,
      tRelayRecv: 1,
      tAppRecv: 1,
    );
    final a = c('linhlinh', 'Thùy Linh', 'Chị ơi còn màu kem không?');
    final b = c('baongoc.shop', 'Bảo Ngọc', 'Em lấy mẫu số 5 nha chị 150')
      ..printCount = 1
      ..lastPrintStatus = 'transmitted';
    final d = c('ngoctram98', 'Ngọc Trâm', 'Chốt 2 áo hồng size M 300');
    final e = c('hoa.nguyen', 'Hoa Nguyễn', 'chốt 120')
      ..lastPrintStatus = 'error';
    for (final x in [e, a, b, d]) {
      source.events.add(x);
    }
    await shot('02_vao_live_binh_luan');

    await settings.saveTextSize(TextSizeLevel.xlarge);
    await shot('03_vao_live_chu_rat_lon');
    await settings.saveTextSize(TextSizeLevel.standard);

    await tester.tap(find.text('Lịch sử in'));
    await shot('04_lich_su');
    await tester.tap(find.text('Phiên LIVE đang diễn ra'));
    await shot('05_lich_su_chi_tiet');
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Tổng hợp'));
    await shot('06_tong_hop');

    await tester.tap(find.text('Cài đặt'));
    await shot('07_cai_dat');
    for (final (i, name) in [
      ('Thiết lập nhanh', '08_thiet_lap_nhanh'),
      ('Chỉnh sửa phiếu in', '09_chinh_sua_phieu'),
      ('Quản trị', '10_quan_tri'),
      ('Chế độ B', '11_che_do_b'),
    ]) {
      await tester.tap(find.descendant(of: find.byType(ListTile), matching: find.text(i)));
      await shot(name);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.descendant(of: find.byType(ListTile), matching: find.text('Máy in')));
    await shot('12_may_in');
    await tester.pumpWidget(const SizedBox());
  });
}
