import 'package:intl/intl.dart';

// Recovered from call sites: Drive's models.dart was a damaged DOCX binary.
class LiveComment {
  final String msgId, uniqueId, nickname, comment;
  final String userId; // numeric TikTok UID, may be empty
  final String avatarUrl; // ảnh đại diện TikTok của khách, có thể rỗng
  final int tRelayRecv, tAppRecv;
  int? tUiRender;
  int printCount = 0;
  String lastPrintStatus = '';
  bool cancelled = false; // người bán đã bấm Hủy đơn
  LiveComment({
    required this.msgId,
    required this.uniqueId,
    required this.nickname,
    required this.comment,
    this.userId = '',
    this.avatarUrl = '',
    required this.tRelayRecv,
    required this.tAppRecv,
  });
}

class PrintedTicket {
  final int? id;
  final String msgId, uniqueId, nickname, comment, dispatchState;
  final int createdAt, printLatencyMs;
  final int amount; // số tiền (đồng) đọc từ bình luận, 0 nếu không có
  final bool printSuccess;
  final bool cancelled; // khách không chốt: không tính tổng, không vào file
  final String sessionId; // phiên LIVE (rỗng = phiếu cũ, gom theo ngày)
  PrintedTicket({
    this.id,
    required this.msgId,
    required this.uniqueId,
    required this.nickname,
    required this.comment,
    required this.createdAt,
    required this.printLatencyMs,
    required this.printSuccess,
    this.dispatchState = 'legacy',
    this.amount = 0,
    this.cancelled = false,
    this.sessionId = '',
  });
  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'msg_id': msgId,
    'unique_id': uniqueId,
    'nickname': nickname,
    'comment': comment,
    'created_at': createdAt,
    'print_latency_ms': printLatencyMs,
    'print_success': printSuccess ? 1 : 0,
    'dispatch_state': dispatchState,
    'amount': amount,
    'cancelled': cancelled ? 1 : 0,
    'session_id': sessionId,
  };
  factory PrintedTicket.fromMap(Map<String, Object?> m) => PrintedTicket(
    id: m['id'] as int?,
    msgId: m['msg_id'] as String? ?? '',
    uniqueId: m['unique_id'] as String? ?? '',
    nickname: m['nickname'] as String? ?? '',
    comment: m['comment'] as String? ?? '',
    createdAt: m['created_at'] as int? ?? 0,
    printLatencyMs: m['print_latency_ms'] as int? ?? 0,
    printSuccess: m['print_success'] == 1,
    dispatchState: m['dispatch_state'] as String? ?? 'legacy',
    amount: (m['amount'] as num?)?.toInt() ?? 0,
    cancelled: m['cancelled'] == 1,
    sessionId: m['session_id'] as String? ?? '',
  );
}

/// Hiển thị `@username`. Không có username thì để trống (không hiện mã kỹ thuật).
String formatTikTokId(String id) {
  final v = id.trim();
  if (v.isEmpty ||
      v.startsWith('UID ') ||
      v == 'khach' ||
      v.startsWith('MS4wLj')) {
    return '';
  }
  return '@$v';
}

String formatHms(int ms) =>
    DateFormat('HH:mm:ss').format(DateTime.fromMillisecondsSinceEpoch(ms));
String formatShortDateTime(int ms) =>
    DateFormat('dd/MM HH:mm').format(DateTime.fromMillisecondsSinceEpoch(ms));
String formatFullDateTime(DateTime dt) =>
    DateFormat('dd/MM/yyyy HH:mm:ss').format(dt);

/// `Tên (@username)`, hoặc chỉ `Tên` khi không có username.
String withTikTokId(String nickname, String uniqueId) {
  final id = formatTikTokId(uniqueId);
  return id.isEmpty ? nickname : '$nickname ($id)';
}
