import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/models/models.dart';
import 'package:chotlive/services/order_amount.dart';

PrintedTicket t(
  String msg,
  String id,
  String nick,
  String comment,
  DateTime at,
) => PrintedTicket(
  msgId: msg,
  uniqueId: id,
  nickname: nick,
  comment: comment,
  createdAt: at.millisecondsSinceEpoch,
  printLatencyMs: 10,
  printSuccess: true,
  amount: parseOrderAmount(comment),
);

void main() {
  test('reads amounts the way sellers write them on LIVE', () {
    expect(parseOrderAmount('10'), 10000);
    expect(parseOrderAmount('chốt 150'), 150000);
    expect(parseOrderAmount('150k'), 150000);
    expect(parseOrderAmount('150 K'), 150000);
    expect(parseOrderAmount('1.200'), 1200000);
    expect(parseOrderAmount('1tr'), 1000000);
    expect(parseOrderAmount('1,5tr'), 1500000);
    expect(parseOrderAmount('50000'), 50000);
    expect(parseOrderAmount('50.000đ'), 50000);
    expect(parseOrderAmount('2 triệu'), 2000000);
    expect(parseOrderAmount('lấy em nha'), 0);
    expect(formatVnd(10000), '10.000đ');
    expect(formatVnd(1500000), '1.500.000đ');
  });

  test('summarizes a day per TikTok account, one order per comment', () {
    final day = DateTime(2026, 12, 16);
    final at = day.add(const Duration(hours: 20));
    final tickets = [
      t('m1', 'anh', 'Ánh', '10', at),
      t('m1', 'anh', 'Ánh', '10', at.add(const Duration(seconds: 5))), // in lại
      t('m2', 'anh', 'Ánh', '150k', at.add(const Duration(minutes: 1))),
      t('m3', '', 'Bình', '200', at.add(const Duration(minutes: 2))),
      t('m4', 'cuong', 'Cường', '5', at.add(const Duration(minutes: 3))),
      t('old', 'anh', 'Ánh', '999', day.subtract(const Duration(hours: 1))),
    ];
    final s = summarizeDay(tickets, day);
    expect(s.orderCount, 4);
    expect(s.totalAmount, 10000 + 150000 + 200000 + 5000);
    expect(s.accounts.map((a) => a.uniqueId), ['', 'anh', 'cuong']);
    expect(s.accounts[1].orderCount, 2);
    expect(s.accounts[1].totalAmount, 160000);
    final csv = buildDayCsv(s);
    expect(csv, contains('Tổng tiền (đồng),365000'));
    expect(csv, contains('1,Bình,,1,200000'));
    expect(csv, contains('@anh'));
  });

  test('cancelled orders are left out of totals and the file', () {
    final day = DateTime(2026, 12, 16);
    final at = day.add(const Duration(hours: 20));
    PrintedTicket c(String msg, String id, bool cancelled) => PrintedTicket(
      msgId: msg,
      uniqueId: id,
      nickname: id,
      comment: '10',
      createdAt: at.millisecondsSinceEpoch,
      printLatencyMs: 1,
      printSuccess: true,
      amount: 10000,
      cancelled: cancelled,
    );
    // 10 người cùng ghi "10": in 3 người, hủy 1 người.
    final s = summarizeDay([
      c('a', 'khach_a', false),
      c('b', 'khach_b', true),
      c('b', 'khach_b', false), // in lại sau khi hủy: tính lại
      c('d', 'khach_d', true),
    ], day);
    expect(s.orderCount, 2);
    expect(s.totalAmount, 20000);
    expect(buildDayCsv(s), isNot(contains('@khach_d')));
  });

  test('groupLiveSessions: one session per day, grouped by account', () {
    final d1 = DateTime(2026, 12, 16, 20);
    final d2 = DateTime(2026, 12, 17, 20);
    final cancelled = PrintedTicket(
      msgId: 'x9',
      uniqueId: 'anh',
      nickname: 'Ánh',
      comment: '50',
      createdAt: d2.millisecondsSinceEpoch,
      printLatencyMs: 0,
      printSuccess: true,
      amount: 50000,
      cancelled: true,
    );
    final sessions = groupLiveSessions([
      t('a1', 'anh', 'Ánh', '10', d1),
      t('a1', 'anh', 'Ánh', '10', d1.add(const Duration(seconds: 3))),
      t('b1', 'binh', 'Bình', '20', d1.add(const Duration(minutes: 1))),
      t('c1', 'anh', 'Ánh', '30', d2),
      cancelled,
    ]);
    expect(sessions.map((s) => s.day), [
      DateTime(2026, 12, 17),
      DateTime(2026, 12, 16),
    ]);
    final today = sessions.first;
    expect(today.orderCount, 1);
    expect(today.cancelledCount, 1);
    expect(today.totalAmount, 30000);
    expect(today.accounts.single.tickets.length, 2);
    final yesterday = sessions.last;
    expect(yesterday.orderCount, 2);
    expect(yesterday.totalAmount, 30000);
    expect(yesterday.accounts.map((a) => a.uniqueId), ['binh', 'anh']);
  });
}
