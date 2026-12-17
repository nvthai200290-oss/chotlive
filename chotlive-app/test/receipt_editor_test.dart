// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chotlive/services/settings_service.dart';
import 'package:chotlive/widgets/receipt_editor.dart';

void main() {
  testWidgets('receipt editor opens, expands a line, adds a custom line', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsService();
    await settings.init();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ReceiptEditor(settings: settings)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Tên cửa hàng'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Nội dung bình luận'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Nội dung bình luận'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nội dung bình luận'));
    await tester.pumpAndSettle();
    expect(find.text('Xóa dòng', skipOffstage: false), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Thêm dòng'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Thêm dòng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dòng tự nhập'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('LƯU MẪU'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('LƯU MẪU'));
    await tester.pumpAndSettle();
    expect(settings.receiptTemplate.lines.last.text, 'Nội dung tự nhập');
  });
}
