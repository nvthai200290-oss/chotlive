import 'package:flutter/foundation.dart';

class TelemetryService extends ChangeNotifier {
  int clockOffsetMs = 0;
  int lastRttMs = 0;
  int lastRelayToUiMs = 0;
  int lastTapToPrintMs = 0;
  final List<int> _relayToAppSamples = [];
  final List<int> _appToUiSamples = [];
  final List<int> _totalRelayToUiSamples = [];
  final List<int> _tapToPrintSamples = [];
  static const int _maxSamples = 500;
  void updateClockOffset(int clientSendTs, int serverTs, int clientRecvTs) {
    final rtt = (clientRecvTs - clientSendTs).clamp(0, 10000).toInt();
    lastRttMs = rtt;
    clockOffsetMs = serverTs - (clientSendTs + (rtt ~/ 2));
    notifyListeners();
  }

  void recordCommentLatency({
    required int tRelayRecv,
    required int tAppRecv,
    required int tUiRender,
  }) {
    final adjustedAppRecv = tAppRecv + clockOffsetMs;
    final adjustedUiRender = tUiRender + clockOffsetMs;
    final netLatency = (adjustedAppRecv - tRelayRecv).clamp(0, 60000).toInt();
    final uiLatency = (tUiRender - tAppRecv).clamp(0, 60000).toInt();
    final totalLatency = (adjustedUiRender - tRelayRecv)
        .clamp(0, 60000)
        .toInt();
    lastRelayToUiMs = totalLatency;
    _push(_relayToAppSamples, netLatency);
    _push(_appToUiSamples, uiLatency);
    _push(_totalRelayToUiSamples, totalLatency);
    notifyListeners();
  }

  void recordPrintDispatchLatency(int ms) {
    final clamped = ms.clamp(0, 60000).toInt();
    lastTapToPrintMs = clamped;
    _push(_tapToPrintSamples, clamped);
    notifyListeners();
  }

  void _push(List<int> buf, int val) {
    if (buf.length >= _maxSamples) {
      buf.removeAt(0);
    }
    buf.add(val);
  }

  int _percentile(List<int> buf, double p) {
    if (buf.isEmpty) return 0;
    final sorted = List<int>.from(buf)..sort();
    final idx = ((sorted.length - 1) * p).round();
    return sorted[idx];
  }

  int get sampleCount => _totalRelayToUiSamples.length;
  int get printSampleCount => _tapToPrintSamples.length;
  int get relayToAppP50 => _percentile(_relayToAppSamples, 0.50);
  int get relayToAppP95 => _percentile(_relayToAppSamples, 0.95);
  int get appToUiP50 => _percentile(_appToUiSamples, 0.50);
  int get appToUiP95 => _percentile(_appToUiSamples, 0.95);
  int get totalRelayToUiP50 => _percentile(_totalRelayToUiSamples, 0.50);
  int get totalRelayToUiP95 => _percentile(_totalRelayToUiSamples, 0.95);
  int get tapToPrintP50 => _percentile(_tapToPrintSamples, 0.50);
  int get tapToPrintP95 => _percentile(_tapToPrintSamples, 0.95);
  String buildSummaryReport() {
    return '''BÁO CÁO ĐO ĐỘ TRỄ THỰC TẾ - CHOTLIVE v2.1
- Số mẫu bình luận đã đo: $sampleCount
- RTT mạng tới Relay: $lastRttMs ms (Lệch đồng hồ: $clockOffsetMs ms)
1. Relay nhận -> App nhận: P50 = $relayToAppP50 ms | P95 = $relayToAppP95 ms
2. App nhận -> Hiển thị màn hình: P50 = $appToUiP50 ms | P95 = $appToUiP95 ms
3. TỔNG (Relay -> Hiển thị màn hình): P50 = $totalRelayToUiP50 ms | P95 = $totalRelayToUiP95 ms (Mục tiêu <= 300 ms)
4. Chạm bình luận -> Hoàn tất gửi dữ liệu (chưa xác nhận giấy in) ($printSampleCount mẫu): P50 = $tapToPrintP50 ms | P95 = $tapToPrintP95 ms''';
  }

  void reset() {
    _relayToAppSamples.clear();
    _appToUiSamples.clear();
    _totalRelayToUiSamples.clear();
    _tapToPrintSamples.clear();
    lastRelayToUiMs = 0;
    lastTapToPrintMs = 0;
    notifyListeners();
  }
}
