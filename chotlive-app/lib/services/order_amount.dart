import '../models/models.dart';

final RegExp _amountPattern = RegExp(
  r'(\d+(?:[.,]\d+)*)\s*(nghìn|nghin|ngàn|ngan|triệu|trieu|vnd|tr|k|m|đ|d)?(?![\p{L}\d])',
  caseSensitive: false,
  unicode: true,
);

/// Đọc số tiền (đồng) từ bình luận chốt đơn.
///
/// Quy ước khi LIVE: số không kèm đơn vị và nhỏ hơn 10.000 tính theo nghìn đồng,
/// nên "10" = 10.000đ, "150" = 150.000đ, "1.200" = 1.200.000đ.
/// Có đơn vị: "150k" = 150.000đ, "1tr" / "1,5tr" = 1.000.000đ / 1.500.000đ,
/// "50000đ" = 50.000đ. Số không kèm đơn vị từ 10.000 trở lên giữ nguyên là đồng.
/// Lấy số đầu tiên trong bình luận; không có số thì trả 0.
int parseOrderAmount(String comment) {
  final match = _amountPattern.firstMatch(comment);
  if (match == null) return 0;
  final raw = match.group(1)!;
  final unit = (match.group(2) ?? '').toLowerCase();
  final value = _parseNumber(raw);
  if (value == null || value <= 0) return 0;
  double dong;
  switch (unit) {
    case 'k':
    case 'nghìn':
    case 'nghin':
    case 'ngàn':
    case 'ngan':
      dong = value * 1000;
    case 'tr':
    case 'triệu':
    case 'trieu':
    case 'm':
      dong = value * 1000000;
    case 'đ':
    case 'd':
    case 'vnd':
      dong = value;
    default:
      dong = value < 10000 ? value * 1000 : value;
  }
  return dong.round();
}

double? _parseNumber(String raw) {
  final parts = raw.split(RegExp(r'[.,]'));
  if (parts.length == 1) return double.tryParse(raw);
  // "1.200" / "1,200,000": dấu phân cách hàng nghìn.
  if (parts.skip(1).every((p) => p.length == 3)) {
    return double.tryParse(parts.join());
  }
  // "1,5" / "2.5": số thập phân.
  if (parts.length == 2) return double.tryParse('${parts[0]}.${parts[1]}');
  return double.tryParse(parts.join());
}

/// 10000 -> "10.000đ"
String formatVnd(int dong) {
  final digits = dong.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write('.');
    buf.write(digits[i]);
  }
  return '${dong < 0 ? '-' : ''}$bufđ';
}

class AccountSummary {
  final String uniqueId, nickname;
  final List<PrintedTicket> orders;
  AccountSummary(this.uniqueId, this.nickname, this.orders);
  int get orderCount => orders.length;
  int get totalAmount => orders.fold(0, (s, t) => s + t.amount);
}

class DaySummary {
  final DateTime day;
  final List<PrintedTicket> orders;
  final List<AccountSummary> accounts;
  DaySummary(this.day, this.orders, this.accounts);
  int get orderCount => orders.length;
  int get totalAmount => orders.fold(0, (s, t) => s + t.amount);
}

/// Gom các phiếu trong ngày theo tài khoản TikTok.
/// Mỗi bình luận (msg_id) tính 1 đơn, dù chạm in lại nhiều lần. Bỏ đơn đã hủy.
/// Sắp xếp tài khoản theo tổng tiền giảm dần, rồi số đơn.
DaySummary summarizeDay(List<PrintedTicket> tickets, DateTime day) {
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(days: 1));
  final inDay =
      tickets
          .where(
            (t) =>
                !t.cancelled &&
                t.createdAt >= start.millisecondsSinceEpoch &&
                t.createdAt < end.millisecondsSinceEpoch,
          )
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final seen = <String>{};
  final orders = <PrintedTicket>[];
  for (final t in inDay) {
    final key = t.msgId.isEmpty ? 'row_${t.id}_${t.createdAt}' : t.msgId;
    if (seen.add(key)) orders.add(t);
  }
  final byAccount = <String, List<PrintedTicket>>{};
  for (final t in orders) {
    byAccount
        .putIfAbsent(
          formatTikTokId(t.uniqueId).isEmpty
              ? 'name:${t.nickname}'
              : t.uniqueId,
          () => [],
        )
        .add(t);
  }
  final accounts =
      byAccount.entries
          .map(
            (e) => AccountSummary(
              e.value.last.uniqueId,
              e.value.last.nickname,
              e.value,
            ),
          )
          .toList()
        ..sort((a, b) {
          final byMoney = b.totalAmount.compareTo(a.totalAmount);
          return byMoney != 0 ? byMoney : b.orderCount.compareTo(a.orderCount);
        });
  return DaySummary(start, orders, accounts);
}

String _csv(Object? v) {
  final s = '${v ?? ''}';
  return s.contains(RegExp(r'[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// File CSV mở được bằng Excel / Google Sheets (có BOM UTF-8 để hiện đúng dấu).
String buildDayCsv(DaySummary s) {
  final b = StringBuffer('﻿');
  final d =
      '${s.day.day.toString().padLeft(2, '0')}/${s.day.month.toString().padLeft(2, '0')}/${s.day.year}';
  b.writeln('TỔNG HỢP CHỐT ĐƠN NGÀY $d');
  b.writeln('Tổng sản phẩm,${s.orderCount}');
  b.writeln('Tổng khách hàng,${s.accounts.length}');
  b.writeln('Tổng tiền (đồng),${s.totalAmount}');
  b.writeln();
  b.writeln('THEO TÀI KHOẢN');
  b.writeln('STT,Tên TikTok,ID TikTok,Số sản phẩm,Tổng tiền (đồng)');
  for (var i = 0; i < s.accounts.length; i++) {
    final a = s.accounts[i];
    b.writeln(
      [
        i + 1,
        a.nickname,
        formatTikTokId(a.uniqueId),
        a.orderCount,
        a.totalAmount,
      ].map(_csv).join(','),
    );
  }
  b.writeln();
  b.writeln('CHI TIẾT ĐƠN');
  b.writeln('Thời gian,Tên TikTok,ID TikTok,Bình luận,Số tiền (đồng)');
  for (final t in s.orders) {
    b.writeln(
      [
        formatFullDateTime(DateTime.fromMillisecondsSinceEpoch(t.createdAt)),
        t.nickname,
        formatTikTokId(t.uniqueId),
        t.comment,
        t.amount,
      ].map(_csv).join(','),
    );
  }
  return b.toString();
}

/// Một phiên LIVE = từ phiếu đầu tiên tới khi người bán bấm KẾT THÚC LIVE.
/// Phiếu cũ (trước khi có nút này) không có mã phiên nên gom theo ngày.
/// Giữ cả đơn đã hủy (để xem/khôi phục) nhưng tổng chỉ tính đơn còn hiệu lực.
class HistoryAccount {
  final String uniqueId, nickname;
  final List<PrintedTicket> tickets; // mới nhất trước
  HistoryAccount(this.uniqueId, this.nickname, this.tickets);
  List<PrintedTicket> get active => tickets.where((t) => !t.cancelled).toList();
  int get orderCount => active.length;
  int get totalAmount => active.fold(0, (s, t) => s + t.amount);
}

class LiveSession {
  final String key; // mã phiên, hoặc 'day:yyyy-mm-dd' cho phiếu cũ
  final bool isOpen; // phiên đang diễn ra (chưa bấm KẾT THÚC LIVE)
  final List<HistoryAccount> accounts;
  LiveSession(this.key, this.isOpen, this.accounts);
  Iterable<PrintedTicket> get _all => accounts.expand((a) => a.tickets);
  int get startAt =>
      _all.map((t) => t.createdAt).reduce((a, b) => a < b ? a : b);
  int get endAt => _all.map((t) => t.createdAt).reduce((a, b) => a > b ? a : b);
  bool get isLegacyDay => key.startsWith('day:');
  int get orderCount => _all.where((t) => !t.cancelled).length;
  int get cancelledCount => _all.where((t) => t.cancelled).length;
  int get totalAmount =>
      _all.where((t) => !t.cancelled).fold(0, (s, t) => s + t.amount);
  int get accountCount => accounts.where((a) => a.orderCount > 0).length;
}

String liveSessionKey(PrintedTicket t) {
  if (t.sessionId.isNotEmpty) return t.sessionId;
  final d = DateTime.fromMillisecondsSinceEpoch(t.createdAt);
  return 'day:${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Gom phiếu thành các phiên LIVE (mới nhất trước). Mỗi bình luận (msg_id)
/// chỉ tính 1 lần dù in lại nhiều lần.
List<LiveSession> groupLiveSessions(
  List<PrintedTicket> tickets, {
  String openSessionId = '',
}) {
  final sorted = List<PrintedTicket>.from(tickets)
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final seen = <String>{};
  final bySession = <String, Map<String, List<PrintedTicket>>>{};
  for (final t in sorted) {
    final key = t.msgId.isEmpty ? 'row_${t.id}_${t.createdAt}' : t.msgId;
    if (!seen.add(key)) continue;
    final acc = formatTikTokId(t.uniqueId).isEmpty
        ? 'name:${t.nickname}'
        : t.uniqueId;
    bySession
        .putIfAbsent(liveSessionKey(t), () => {})
        .putIfAbsent(acc, () => [])
        .add(t);
  }
  final sessions = [
    for (final e in bySession.entries)
      LiveSession(
        e.key,
        openSessionId.isNotEmpty && e.key == openSessionId,
        e.value.values
            .map((l) => HistoryAccount(l.first.uniqueId, l.first.nickname, l))
            .toList()
          ..sort((a, b) {
            final m = b.totalAmount.compareTo(a.totalAmount);
            return m != 0 ? m : b.orderCount.compareTo(a.orderCount);
          }),
      ),
  ]..sort((a, b) => b.endAt.compareTo(a.endAt));
  return sessions;
}
