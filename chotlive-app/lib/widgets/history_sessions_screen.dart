// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/local_database.dart';
import '../services/order_amount.dart';
import '../services/printer_service.dart';
import '../services/ticket_service.dart';

String _dayLabel(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Lịch sử gửi phiếu: mỗi ngày là 1 phiên LIVE. Bấm vào để xem từng tài khoản
/// đã mua gì.
class HistorySessionsScreen extends StatefulWidget {
  final LocalDatabase db;
  final TicketService ticketService;
  final PrinterService printerService;
  const HistorySessionsScreen({
    super.key,
    required this.db,
    required this.ticketService,
    required this.printerService,
  });
  @override
  State<HistorySessionsScreen> createState() => _HistorySessionsScreenState();
}

class _HistorySessionsScreenState extends State<HistorySessionsScreen> {
  String _query = '';
  late Future<List<LiveSession>> _future = _load();

  Future<List<LiveSession>> _load() async => groupLiveSessions(
    await widget.db.getTickets(query: _query, limit: 20000),
  );

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Tìm theo tên, @ID hoặc nội dung...',
              border: OutlineInputBorder(),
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
                      leading: const Icon(Icons.live_tv, size: 32),
                      title: Text(
                        'Phiên LIVE ${_dayLabel(s.day)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        '${s.orderCount} đơn • ${s.accountCount} tài khoản'
                        '${s.cancelledCount > 0 ? ' • ${s.cancelledCount} đã hủy' : ''}',
                      ),
                      trailing: Text(
                        formatVnd(s.totalAmount),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.greenAccent,
                        ),
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => _SessionDetailScreen(
                              day: s.day,
                              query: _query,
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
  final DateTime day;
  final String query;
  final LocalDatabase db;
  final TicketService ticketService;
  final PrinterService printerService;
  const _SessionDetailScreen({
    required this.day,
    required this.query,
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
    var tickets = await widget.db.getTicketsForDay(widget.day);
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
    final sessions = groupLiveSessions(tickets);
    return sessions.isEmpty ? null : sessions.first;
  }

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Phiên LIVE ${_dayLabel(widget.day)}')),
      body: FutureBuilder<LiveSession?>(
        future: _future,
        builder: (context, snap) {
          final s = snap.data;
          if (snap.connectionState != ConnectionState.done && s == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (s == null) {
            return const Center(child: Text('Không có phiếu trong ngày này.'));
          }
          return ListView(
            padding: const EdgeInsets.all(8),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _stat('Tổng đơn', '${s.orderCount}'),
                      _stat('Tài khoản', '${s.accountCount}'),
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
      Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70)),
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
          '${id.isEmpty ? '' : '$id • '}${a.orderCount} đơn • ${formatVnd(a.totalAmount)}',
        ),
        children: [for (final t in a.tickets) _ticketRow(t)],
      ),
    );
  }

  Widget _ticketRow(PrintedTicket t) {
    final style = TextStyle(
      decoration: t.cancelled ? TextDecoration.lineThrough : null,
      color: t.cancelled ? Colors.white38 : null,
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
          t.cancelled ? Icons.undo : Icons.delete_outline,
          color: t.cancelled ? Colors.white : Colors.redAccent,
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
