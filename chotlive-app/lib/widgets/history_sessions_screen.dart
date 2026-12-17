// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/local_database.dart';
import '../services/order_amount.dart';
import '../services/printer_service.dart';
import '../services/settings_service.dart';
import '../services/ticket_service.dart';
import '../theme/app_theme.dart';

String _two(int v) => v.toString().padLeft(2, '0');
String _dayLabel(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';
String _hm(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${_two(d.hour)}:${_two(d.minute)}';
}

String sessionTitle(LiveSession s) {
  final start = DateTime.fromMillisecondsSinceEpoch(s.startAt);
  if (s.isLegacyDay) return 'Phiếu ngày ${_dayLabel(start)}';
  if (s.isOpen) return 'Phiên LIVE đang diễn ra';
  return 'Phiên LIVE ${_two(start.day)}/${_two(start.month)}';
}

String sessionTime(LiveSession s) {
  final start = DateTime.fromMillisecondsSinceEpoch(s.startAt);
  final end = DateTime.fromMillisecondsSinceEpoch(s.endAt);
  if (s.isLegacyDay) return 'trước khi có nút Kết thúc LIVE';
  if (s.isOpen) return 'Bắt đầu ${_hm(s.startAt)} ${_dayLabel(start)}';
  final sameDay = start.day == end.day && start.month == end.month;
  return '${_hm(s.startAt)} → ${_hm(s.endAt)}'
      '${sameDay ? '' : ' (${_two(end.day)}/${_two(end.month)})'} • đã kết thúc';
}

/// Lịch sử gửi phiếu: mỗi phiên LIVE (tới khi bấm KẾT THÚC LIVE) là 1 dòng.
/// Bấm vào để xem từng tài khoản đã mua gì.
class HistorySessionsScreen extends StatefulWidget {
  final LocalDatabase db;
  final TicketService ticketService;
  final PrinterService printerService;
  final SettingsService settings;
  const HistorySessionsScreen({
    super.key,
    required this.db,
    required this.ticketService,
    required this.printerService,
    required this.settings,
  });
  @override
  State<HistorySessionsScreen> createState() => _HistorySessionsScreenState();
}

class _HistorySessionsScreenState extends State<HistorySessionsScreen> {
  String _query = '';
  late Future<List<LiveSession>> _future = _load();

  Future<List<LiveSession>> _load() async => groupLiveSessions(
    await widget.db.getTickets(query: _query, limit: 20000),
    openSessionId: widget.settings.liveSessionId,
  );

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Tìm theo tên, @ID hoặc nội dung...',
              isDense: true,
            ),
            onChanged: (v) {
              _query = v;
              _reload();
            },
          ),
        ),
        Expanded(
          child: FutureBuilder<List<LiveSession>>(
            future: _future,
            builder: (context, snap) {
              final sessions = snap.data ?? [];
              if (snap.connectionState != ConnectionState.done &&
                  sessions.isEmpty) {
                return const Center(child: CircularProgressIndicator());
              }
              if (sessions.isEmpty) {
                return const Center(child: Text('Chưa có lịch sử phiếu.'));
              }
              return ListView.builder(
                itemCount: sessions.length,
                itemBuilder: (context, i) {
                  final s = sessions[i];
                  return Card(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: ListTile(
                      leading: Icon(
                        s.isOpen
                            ? Icons.sensors_rounded
                            : Icons.live_tv_rounded,
                        size: 32,
                        color: s.isOpen ? AppColors.error : null,
                      ),
                      title: Text(
                        sessionTitle(s),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        '${sessionTime(s)}\n${s.orderCount} sản phẩm • ${s.accountCount} khách hàng'
                        '${s.cancelledCount > 0 ? ' • ${s.cancelledCount} đã hủy' : ''}',
                      ),
                      isThreeLine: true,
                      trailing: Text(
                        formatVnd(s.totalAmount),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: AppColors.success,
                        ),
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => _SessionDetailScreen(
                              sessionKey: s.key,
                              query: _query,
                              settings: widget.settings,
                              db: widget.db,
                              ticketService: widget.ticketService,
                              printerService: widget.printerService,
                            ),
                          ),
                        );
                        if (mounted) _reload();
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SessionDetailScreen extends StatefulWidget {
  final String sessionKey;
  final String query;
  final SettingsService settings;
  final LocalDatabase db;
  final TicketService ticketService;
  final PrinterService printerService;
  const _SessionDetailScreen({
    required this.sessionKey,
    required this.query,
    required this.settings,
    required this.db,
    required this.ticketService,
    required this.printerService,
  });
  @override
  State<_SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends State<_SessionDetailScreen> {
  late Future<LiveSession?> _future = _load();

  Future<LiveSession?> _load() async {
    var tickets = (await widget.db.getTickets(
      limit: 20000,
    )).where((t) => liveSessionKey(t) == widget.sessionKey).toList();
    final q = widget.query.trim().toLowerCase();
    if (q.isNotEmpty) {
      tickets = tickets
          .where(
            (t) =>
                t.nickname.toLowerCase().contains(q) ||
                t.uniqueId.toLowerCase().contains(q) ||
                t.comment.toLowerCase().contains(q),
          )
          .toList();
    }
    final sessions = groupLiveSessions(
      tickets,
      openSessionId: widget.settings.liveSessionId,
    );
    return sessions.isEmpty ? null : sessions.first;
  }

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết phiên LIVE')),
      body: FutureBuilder<LiveSession?>(
        future: _future,
        builder: (context, snap) {
          final s = snap.data;
          if (snap.connectionState != ConnectionState.done && s == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (s == null) {
            return const Center(child: Text('Không có phiếu trong phiên này.'));
          }
          return ListView(
            padding: const EdgeInsets.all(8),
            children: [
              ListTile(
                title: Text(
                  sessionTitle(s),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(sessionTime(s)),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _stat('Sản phẩm', '${s.orderCount}'),
                      _stat('Khách hàng', '${s.accountCount}'),
                      _stat('Tổng tiền', formatVnd(s.totalAmount)),
                    ],
                  ),
                ),
              ),
              for (final a in s.accounts) _accountTile(a),
            ],
          );
        },
      ),
    );
  }

  Widget _stat(String label, String value) => Column(
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
      ),
      Text(
        value,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    ],
  );

  Widget _accountTile(HistoryAccount a) {
    final id = formatTikTokId(a.uniqueId);
    return Card(
      child: ExpansionTile(
        title: Text(
          a.nickname,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '${id.isEmpty ? '' : '$id • '}${a.orderCount} sản phẩm • ${formatVnd(a.totalAmount)}',
        ),
        children: [for (final t in a.tickets) _ticketRow(t)],
      ),
    );
  }

  Widget _ticketRow(PrintedTicket t) {
    final style = TextStyle(
      decoration: t.cancelled ? TextDecoration.lineThrough : null,
      color: t.cancelled ? AppColors.textMuted : null,
    );
    return ListTile(
      dense: true,
      title: Text(
        '${t.cancelled ? '[ĐÃ HỦY] ' : ''}${t.comment}'
        '${t.amount > 0 ? ' = ${formatVnd(t.amount)}' : ''}',
        style: style,
      ),
      subtitle: Text(formatShortDateTime(t.createdAt)),
      leading: IconButton(
        tooltip: t.cancelled ? 'Khôi phục đơn' : 'Hủy đơn',
        icon: Icon(
          t.cancelled ? Icons.undo_rounded : Icons.delete_outline_rounded,
          color: t.cancelled ? AppColors.textMuted : AppColors.error,
        ),
        onPressed: () async {
          await widget.ticketService.setTicketCancelled(t, !t.cancelled);
          _reload();
        },
      ),
      trailing: TextButton(
        onPressed: () => widget.printerService.enqueueTicketPrint(
          nickname: t.nickname,
          uniqueId: t.uniqueId,
          comment: t.comment,
          amount: t.amount,
          timestamp: DateTime.fromMillisecondsSinceEpoch(t.createdAt),
        ),
        child: const Text('IN LẠI'),
      ),
    );
  }
}
