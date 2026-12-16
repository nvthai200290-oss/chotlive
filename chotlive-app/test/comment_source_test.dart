import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/services/comment_source.dart';
import 'package:chotlive/services/telemetry_service.dart';

void main() {
  test(
    'chat frames arrive in order without suppressing repeated messages',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = <WebSocket>[];
      final listener = server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        accepted.add(socket);
        socket.listen((raw) {
          final request = jsonDecode(raw as String) as Map<String, dynamic>;
          if (request['action'] == 'connect') {
            for (final text in ['Áo đỏ', 'Áo đỏ', 'Đầm trắng']) {
              socket.add(
                jsonEncode({
                  'type': 'chat',
                  'msg_id': 'same-id',
                  'unique_id': 'khach',
                  'nickname': 'Nguyễn Ánh',
                  'comment': text,
                  't_relay_recv': DateTime.now().millisecondsSinceEpoch,
                }),
              );
            }
          }
        });
      });
      final source = CommentSource(telemetry: TelemetryService());
      try {
        final received = source.commentStream.take(3).toList();
        await source.connect(
          relayUrl: 'ws://127.0.0.1:${server.port}',
          uniqueId: '@shop',
          direct: false,
        );
        final comments = await received.timeout(const Duration(seconds: 3));
        expect(comments.map((c) => c.comment), ['Áo đỏ', 'Áo đỏ', 'Đầm trắng']);
        expect(comments.map((c) => c.uniqueId), everyElement('khach'));
      } finally {
        await source.disconnect();
        source.dispose();
        for (final socket in accepted) {
          await socket.close();
        }
        await listener.cancel();
        await server.close(force: true);
      }
    },
  );
}
