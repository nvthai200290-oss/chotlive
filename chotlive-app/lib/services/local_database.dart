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
      version: 2,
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
            dispatch_state TEXT NOT NULL DEFAULT 'legacy'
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
