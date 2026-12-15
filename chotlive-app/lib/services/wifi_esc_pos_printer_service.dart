import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'printer_types.dart';
import 'receipt_renderer.dart';

/// Xprinter XP-K200W (USB + WiFi, ESC/POS, 80 mm, dao cắt) qua cổng RAW TCP 9100.
///
/// Giữ một kết nối TCP mở để chạm bình luận là in ngay. Kiểm tra định kỳ bằng
/// lệnh trạng thái thời gian thực ESC/POS `DLE EOT 1`; nếu máy không trả lời thì
/// mở lại kết nối, nhờ vậy khi máy in vừa bật nguồn app sẽ tự nối.
class WifiEscPosPrinterService {
  static const int defaultPort = 9100;
  static const Duration connectTimeout = Duration(seconds: 3);
  static const Duration writeTimeout = Duration(seconds: 5);
  static const Duration probeTimeout = Duration(milliseconds: 1500);

  final ReceiptRenderer renderer;
  final Future<Socket> Function(String host, int port, Duration timeout)
  _connector;
  Socket? _socket;
  StreamSubscription<Uint8List>? _sub;
  Completer<int>? _probeReply;
  String _host = '';
  int _port = defaultPort;

  WifiEscPosPrinterService(
    this.renderer, {
    Future<Socket> Function(String host, int port, Duration timeout)? connector,
  }) : _connector =
           connector ??
           ((host, port, timeout) =>
               Socket.connect(host, port, timeout: timeout));

  bool get connected => _socket != null;
  String get host => _host;

  Future<bool> connect(String host, int port) async {
    host = host.trim();
    if (host.isEmpty) return false;
    if (_socket != null && host == _host && port == _port) return true;
    await disconnect();
    try {
      final socket = await _connector(host, port, connectTimeout);
      try {
        socket.setOption(SocketOption.tcpNoDelay, true);
      } catch (_) {}
      _host = host;
      _port = port;
      _socket = socket;
      _sub = socket.listen(
        (data) {
          final waiting = _probeReply;
          if (waiting != null && !waiting.isCompleted && data.isNotEmpty) {
            waiting.complete(data.first);
          }
        },
        onError: (_) => _drop(socket),
        onDone: () => _drop(socket),
        cancelOnError: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _drop(Socket socket) {
    if (!identical(_socket, socket)) return;
    _socket = null;
    _sub?.cancel();
    _sub = null;
    socket.destroy();
  }

  Future<void> disconnect() async {
    final socket = _socket;
    if (socket != null) _drop(socket);
  }

  /// true khi máy in còn trả lời. Máy tắt nguồn hoặc rớt WiFi sẽ không trả lời.
  Future<bool> isAlive() async {
    final socket = _socket;
    if (socket == null) return false;
    final reply = _probeReply = Completer<int>();
    try {
      socket.add(const [0x10, 0x04, 0x01]); // DLE EOT 1: trạng thái máy in
      await socket.flush().timeout(writeTimeout);
      await reply.future.timeout(probeTimeout);
      return true;
    } catch (_) {
      return false;
    } finally {
      _probeReply = null;
    }
  }

  /// Giữ kết nối sống: nếu máy không trả lời thì mở lại kết nối mới.
  Future<bool> ensureConnected(String host, int port) async {
    if (_socket != null && host.trim() == _host && port == _port) {
      if (await isAlive()) return true;
      await disconnect();
    }
    return connect(host, port);
  }

  Future<PrintDispatch> print(
    ReceiptData receipt,
    int widthMm,
    bool cut,
  ) async {
    final bytes = await renderer.escPos(
      receipt,
      widthMm == 80 ? 576 : 384,
      cut,
    );
    for (var attempt = 0; attempt < 2; attempt++) {
      if (_socket == null && !await connect(_host, _port)) break;
      final socket = _socket!;
      try {
        socket.add(bytes);
        await socket.flush().timeout(writeTimeout);
        return const PrintDispatch(
          DispatchState.transmitted,
          'Đã gửi phiếu tới K200W qua WiFi.',
        );
      } catch (_) {
        _drop(socket);
      }
    }
    return const PrintDispatch(
      DispatchState.failed,
      'Không gửi được tới K200W. Kiểm tra máy in đã bật và cùng WiFi với điện thoại.',
    );
  }
}
