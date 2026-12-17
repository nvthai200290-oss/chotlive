import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/models.dart';

class LocalDatabase {
  Database? _db;
  Future<void> init() async {
    final dbDir = await getDatabasesPath();
    final dbPath = join(dbDir, 'chotlive_v2.db');
    _db = await openDatabase(
      dbPath,
      version: 5,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE tickets (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            msg_id TEXT,
            unique_id TEXT,
            nickname TEXT,
            comment TEXT,
            created_at INTEGER,
            print_latency_ms INTEGER,
            print_success INTEGER,
            dispatch_state TEXT NOT NULL DEFAULT 'legacy',
            amount INTEGER NOT NULL DEFAULT 0,
            cancelled INTEGER NOT NULL DEFAULT 0,
            session_id TEXT NOT NULL DEFAULT ''
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_tickets_created_at ON tickets(created_at DESC)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE tickets ADD COLUMN dispatch_state TEXT NOT NULL DEFAULT 'legacy'",
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            'ALTER TABLE tickets ADD COLUMN amount INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion < 4) {
          await db.execute(
            'ALTER TABLE tickets ADD COLUMN cancelled INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion < 5) {
          await db.execute(
            "ALTER TABLE tickets ADD COLUMN session_id TEXT NOT NULL DEFAULT ''",
          );
        }
      },
    );
  }

  Future<int> insertTicket(PrintedTicket ticket) async {
    if (_db == null) return -1;
    return await _db!.insert('tickets', ticket.toMap());
  }

  Future<List<PrintedTicket>> getTickets({
    String query = '',
    int limit = 300,
  }) async {
    if (_db == null) return [];
    final clean = query.trim();
    if (clean.isEmpty) {
      final rows = await _db!.query(
        'tickets',
        orderBy: 'created_at DESC',
        limit: limit,
      );
      return rows.map(PrintedTicket.fromMap).toList();
    }
    final likeArg = '%$clean%';
    final rows = await _db!.query(
      'tickets',
      where: 'nickname LIKE ? OR unique_id LIKE ? OR comment LIKE ?',
      whereArgs: [likeArg, likeArg, likeArg],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(PrintedTicket.fromMap).toList();
  }

  /// Mọi phiếu trong một ngày (theo giờ điện thoại), cũ trước mới sau.
  Future<List<PrintedTicket>> getTicketsForDay(DateTime day) async {
    if (_db == null) return [];
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final rows = await _db!.query(
      'tickets',
      where: 'created_at >= ? AND created_at < ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'created_at ASC',
    );
    return rows.map(PrintedTicket.fromMap).toList();
  }

  /// Hủy (hoặc khôi phục) mọi phiếu của một bình luận.
  Future<int> setCancelled(String msgId, bool cancelled) async {
    if (_db == null || msgId.isEmpty) return 0;
    return _db!.update(
      'tickets',
      {'cancelled': cancelled ? 1 : 0},
      where: 'msg_id = ?',
      whereArgs: [msgId],
    );
  }

  Future<int> countTickets() async {
    if (_db == null) return 0;
    final res = await _db!.rawQuery('SELECT COUNT(*) AS cnt FROM tickets');
    if (res.isEmpty) return 0;
    return (res.first['cnt'] as int?) ?? 0;
  }

  Future<void> clearAllTickets() async {
    if (_db == null) return;
    await _db!.delete('tickets');
  }
}
