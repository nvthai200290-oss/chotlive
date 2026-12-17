import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:piratetok_live/piratetok_live.dart';
import '../models/models.dart';
import 'telemetry_service.dart';

class CommentSource extends ChangeNotifier {
  final TelemetryService telemetry;
  WebSocket? _ws;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _reconnectTimer, _pingTimer, _liveRetryTimer;
  bool _manualDisconnect = true, _disposed = false;
  int _generation = 0;
  int _reconnectDelayMs = 500; // 0,5 s -> 5 s, về 0,5 s khi nối lại được
  String connectionState = 'idle';
  String statusMessage = 'Chưa kết nối phiên TikTok LIVE';
  String activeRelayUrl = '', activeUniqueId = '';
  final _comments = StreamController<LiveComment>.broadcast(sync: true);

  /// true: app tự kết nối TikTok (không cần máy tính); false: qua Relay Node.js.
  bool direct = true;
  TikTokLiveClient? _tiktok;
  int _directSeq = 0;
  int _directConnectStartedAt = 0;

  /// Gọi khi bắt đầu / dừng nhận bình luận (để bật dịch vụ chạy nền).
  void Function(bool active)? onLiveActiveChanged;
  Stream<LiveComment> get commentStream => _comments.stream;
  CommentSource({required this.telemetry});
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> connect({
    required String relayUrl,
    required String uniqueId,
    bool? direct,
  }) async {
    if (direct != null) this.direct = direct;
    final cleanId = cleanTikTokId(uniqueId);
    if (this.direct) {
      if (cleanId.isEmpty) {
        connectionState = 'error';
        statusMessage = 'Nhập ID TikTok đang phát LIVE.';
        _notify();
        return;
      }
      _manualDisconnect = false;
      _reconnectDelayMs = 500;
      activeUniqueId = cleanId;
      _reconnectTimer?.cancel();
      // Trực tiếp: mọi mốc thời gian đều theo đồng hồ điện thoại.
      // Bỏ độ lệch đồng hồ cũ của relay (gây P95 = 60000 ms giả).
      telemetry.clockOffsetMs = 0;
      telemetry.reset();
      onLiveActiveChanged?.call(true);
      await _establishConnection();
      return;
    }
    final url = Uri.tryParse(relayUrl.trim());
    if (cleanId.isEmpty ||
        url == null ||
        !['ws', 'wss'].contains(url.scheme) ||
        url.host.isEmpty) {
      connectionState = 'error';
      statusMessage = 'Nhập TikTok ID và địa chỉ WebSocket Relay hợp lệ.';
      _notify();
      return;
    }
    _manualDisconnect = false;
    _reconnectDelayMs = 500;
    activeRelayUrl = relayUrl.trim();
    onLiveActiveChanged?.call(true);
    activeUniqueId = cleanId;
    _reconnectTimer?.cancel();
    await _establishConnection();
  }

  Future<void> _establishConnection() async {
    final generation = ++_generation;
    await _cleanupSocket();
    if (_disposed || _manualDisconnect || generation != _generation) return;
    if (direct) return _connectDirect(generation);
    connectionState = 'connecting';
    statusMessage = 'Đang kết nối LIVE @$activeUniqueId…';
    _notify();
    try {
      final ws = await WebSocket.connect(
        activeRelayUrl,
        compression: CompressionOptions.compressionOff,
      ).timeout(const Duration(seconds: 6));
      if (_disposed || _manualDisconnect || generation != _generation) {
        await ws.close();
        return;
      }
      ws.pingInterval = const Duration(seconds: 15);
      _ws = ws;
      _reconnectDelayMs = 500;
      _wsSub = ws.listen(
        (data) {
          if (generation == _generation) _onRawFrame(data);
        },
        onError: (Object error) =>
            _scheduleReconnect('Mất kết nối Relay: $error', generation),
        onDone: () => _scheduleReconnect(
          'Mất kết nối Relay. Đang kết nối lại…',
          generation,
        ),
        cancelOnError: true,
      );
      _sendPing();
      ws.add(jsonEncode({'action': 'connect', 'uniqueId': activeUniqueId}));
      _pingTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _sendPing(),
      );
    } catch (e) {
      _scheduleReconnect('Chưa kết nối được Relay. Đang thử lại…', generation);
    }
  }

  // ===== Kết nối TikTok trực tiếp trong app (piratetok_live) =====
  Future<void> _connectDirect(int generation) async {
    bool current() =>
        !_disposed && !_manualDisconnect && generation == _generation;
    connectionState = 'connecting';
    statusMessage = 'Đang tìm phòng LIVE @$activeUniqueId…';
    _notify();
    _directConnectStartedAt = DateTime.now().millisecondsSinceEpoch;
    final client = TikTokLiveClient(activeUniqueId)
        .timeout(const Duration(seconds: 10))
        .heartbeatInterval(const Duration(seconds: 10))
        .staleTimeout(const Duration(seconds: 25))
        .maxRetries(1000000);
    _tiktok = client;
    client.on(EventType.chat, (event) {
      if (current()) _onDirectChat(event.data);
    });
    client.on(EventType.connected, (event) {
      if (!current()) return;
      final ms =
          DateTime.now().millisecondsSinceEpoch - _directConnectStartedAt;
      connectionState = 'connected';
      statusMessage =
          'Đang nhận bình luận trực tiếp từ @$activeUniqueId (phòng ${event.roomId}, $ms ms)';
      _reconnectDelayMs = 500;
      _notify();
    });
    client.on(EventType.reconnecting, (_) {
      if (!current()) return;
      connectionState = 'connecting';
      statusMessage = 'Mất kết nối TikTok, đang tự kết nối lại…';
      _notify();
    });
    client.on(EventType.liveEnded, (_) {
      if (!current()) return;
      connectionState = 'ended';
      statusMessage = 'Phiên LIVE của @$activeUniqueId đã kết thúc.';
      _manualDisconnect = true;
      client.disconnect();
      onLiveActiveChanged?.call(false);
      _notify();
    });
    client.on('error', (event) {
      if (!current() || connectionState == 'connected') return;
      statusMessage = 'TikTok: ${event.data?['error'] ?? 'lỗi không rõ'}';
      _notify();
    });
    try {
      // Chạy cả phiên (tự kết nối lại bên trong); chỉ trả về khi dừng hẳn.
      await client.connect();
      if (current()) {
        _scheduleReconnect('Mất kết nối TikTok, đang thử lại…', generation);
      }
    } on HostNotOnlineError {
      if (!current()) return;
      connectionState = 'error';
      statusMessage =
          '@$activeUniqueId hiện không phát LIVE. Bắt đầu LIVE rồi bấm KẾT NỐI lại.';
      _manualDisconnect = true;
      onLiveActiveChanged?.call(false);
      _notify();
    } on UserNotFoundError {
      if (!current()) return;
      connectionState = 'error';
      statusMessage =
          'Không tìm thấy tài khoản @$activeUniqueId. Kiểm tra lại ID.';
      _manualDisconnect = true;
      onLiveActiveChanged?.call(false);
      _notify();
    } catch (e) {
      if (current()) _scheduleReconnect('Lỗi kết nối TikTok: $e', generation);
    }
  }

  void _onDirectChat(Map<String, dynamic>? data) {
    if (data == null) return;
    final received = DateTime.now().millisecondsSinceEpoch;
    final comment = '${data['content'] ?? ''}'.trim();
    if (comment.isEmpty) return;
    final user = data['user'] is Map ? data['user'] as Map : const {};
    String text(Object? v) => v == null ? '' : '$v'.trim();
    // piratetok_live: 'uniqueId' = proto field 38 (username TikTok, vd thaonguyenstore).
    // 'displayId' = field 46 là sec_uid (MS4wLjABAAAA...), KHÔNG phải username.
    final username = pickTikTokUsername([text(user['uniqueId'])]);
    var userId = text(user['id']);
    if (userId == '0') userId = '';
    final nickname = text(user['nickname']);
    // Không chờ DB, in hay ảnh: đưa thẳng lên giao diện.
    _comments.add(
      LiveComment(
        msgId: 'tt_${received}_${++_directSeq}',
        uniqueId: username,
        userId: userId,
        avatarUrl: pickAvatarUrl(user),
        nickname: nickname.isNotEmpty
            ? nickname
            : (username.isNotEmpty ? username : 'Người xem TikTok'),
        comment: comment,
        tRelayRecv: received,
        tAppRecv: received,
      ),
    );
  }

  void _sendPing() {
    final ws = _ws;
    if (ws != null && ws.readyState == WebSocket.open) {
      try {
        ws.add(
          jsonEncode({
            'action': 'ping',
            'client_ts': DateTime.now().millisecondsSinceEpoch,
          }),
        );
      } catch (_) {}
    }
  }

  void _onRawFrame(dynamic raw) {
    if (_disposed || raw is! String) return;
    final received = DateTime.now().millisecondsSinceEpoch;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['type'] == 'chat') {
        // No database, image rendering, or printing in the incoming comment path.
        final username = pickTikTokUsername(['${data['unique_id'] ?? ''}']);
        final userId = '${data['user_id'] ?? ''}'.trim();
        _comments.add(
          LiveComment(
            msgId: '${data['msg_id'] ?? received}',
            uniqueId: username,
            userId: userId,
            avatarUrl: '${data['avatar_url'] ?? ''}',
            nickname: '${data['nickname'] ?? 'Khách'}',
            comment: '${data['comment'] ?? ''}',
            tRelayRecv: (data['t_relay_recv'] as num?)?.toInt() ?? received,
            tAppRecv: received,
          ),
        );
        return;
      }
      if (data['type'] == 'pong') {
        telemetry.updateClockOffset(
          (data['client_ts'] as num?)?.toInt() ?? received,
          (data['server_ts'] as num?)?.toInt() ?? received,
          received,
        );
        return;
      }
      if (data['type'] == 'status') {
        connectionState = '${data['state'] ?? 'idle'}';
        statusMessage = '${data['message'] ?? ''}';
        if (connectionState == 'disconnected') {
          // TikTok dropped the stream but the relay socket is still fine:
          // ask the relay to rejoin the room instead of tearing everything down.
          _notify();
          _scheduleLiveRetry();
          return;
        }
        if (connectionState == 'connected') _liveRetryTimer?.cancel();
        if (connectionState == 'ended') {
          _manualDisconnect = true;
          _reconnectTimer?.cancel();
          unawaited(_cleanupSocket());
        }
        _notify();
      }
    } catch (_) {
      /* Ignore malformed frames without interrupting subsequent chat frames. */
    }
  }

  void _scheduleLiveRetry() {
    _liveRetryTimer?.cancel();
    final generation = _generation;
    _liveRetryTimer = Timer(const Duration(seconds: 5), () {
      final ws = _ws;
      if (_disposed ||
          _manualDisconnect ||
          generation != _generation ||
          connectionState != 'disconnected' ||
          ws == null ||
          ws.readyState != WebSocket.open) {
        return;
      }
      try {
        ws.add(jsonEncode({'action': 'connect', 'uniqueId': activeUniqueId}));
      } catch (_) {}
    });
  }

  void _scheduleReconnect(String reason, int generation) {
    if (_disposed || _manualDisconnect || generation != _generation) return;
    ++_generation;
    unawaited(_cleanupSocket());
    connectionState = 'disconnected';
    statusMessage = reason;
    _notify();
    _reconnectTimer?.cancel();
    final delay = _reconnectDelayMs;
    _reconnectDelayMs = (_reconnectDelayMs * 2).clamp(500, 5000);
    _reconnectTimer = Timer(Duration(milliseconds: delay), () {
      if (!_disposed && !_manualDisconnect) unawaited(_establishConnection());
    });
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    onLiveActiveChanged?.call(false);
    ++_generation;
    _reconnectTimer?.cancel();
    final ws = _ws;
    if (ws != null && ws.readyState == WebSocket.open) {
      try {
        ws.add(jsonEncode({'action': 'disconnect'}));
      } catch (_) {}
    }
    await _cleanupSocket();
    connectionState = 'idle';
    statusMessage = 'Đã ngắt phiên LIVE.';
    _notify();
  }

  Future<void> _cleanupSocket() async {
    final tiktok = _tiktok;
    _tiktok = null;
    tiktok?.disconnect();
    _liveRetryTimer?.cancel();
    _liveRetryTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    final sub = _wsSub;
    final ws = _ws;
    _wsSub = null;
    _ws = null;
    await sub?.cancel();
    try {
      await ws?.close();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _manualDisconnect = true;
    ++_generation;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    unawaited(_cleanupSocket());
    unawaited(_comments.close());
    super.dispose();
  }
}

/// "@shop", "https://www.tiktok.com/@shop/live" -> "shop"
/// Link ảnh đại diện từ dữ liệu người bình luận (bản nhỏ trước cho nhẹ).
/// Bỏ ảnh .heic vì Android cũ không hiển thị được.
String pickAvatarUrl(Map user) {
  for (final key in ['avatarThumb', 'avatarMedium', 'avatarLarge']) {
    final img = user[key];
    if (img is! Map) continue;
    final urls = img['urlList'];
    if (urls is! List) continue;
    final good = urls
        .map((u) => '$u'.trim())
        .where((u) => u.startsWith('http') && !u.contains('.heic'))
        .toList();
    if (good.isNotEmpty) return good.first;
  }
  return '';
}

/// Username TikTok hợp lệ: chữ, số, dấu chấm, gạch dưới, tối đa 24 ký tự.
/// Loại bỏ sec_uid (MS4wLj...), UID số và mọi chuỗi mã kỹ thuật dài.
final _usernamePattern = RegExp(r'^[A-Za-z0-9._]{1,24}$');
String pickTikTokUsername(List<String> candidates) {
  for (final raw in candidates) {
    final v = raw.trim().replaceFirst(RegExp(r'^@+'), '');
    if (v.isEmpty || v.startsWith('MS4wLj')) continue;
    if (RegExp(r'^\d{12,}$').hasMatch(v)) continue; // userId/roomId
    if (_usernamePattern.hasMatch(v)) return v;
  }
  return '';
}

String cleanTikTokId(String input) => input
    .trim()
    .replaceFirst(
      RegExp(
        r'^(https?://)?(www\.|m\.|vt\.)?tiktok\.com/@',
        caseSensitive: false,
      ),
      '',
    )
    .replaceFirst(RegExp(r'[/?].*$'), '')
    .replaceFirst(RegExp(r'^@+'), '');
