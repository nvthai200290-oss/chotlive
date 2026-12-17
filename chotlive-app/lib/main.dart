import 'dart:async';
// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/models.dart';
import 'services/comment_source.dart';
import 'services/local_database.dart';
import 'services/printer_service.dart';
import 'services/settings_service.dart';
import 'services/telemetry_service.dart';
import 'services/ticket_service.dart';
import 'services/order_amount.dart';
import 'services/order_file_service.dart';
import 'widgets/order_summary_screen.dart';
import 'widgets/history_sessions_screen.dart';
import 'widgets/quick_settings.dart';
import 'widgets/receipt_editor.dart';
import 'widgets/printer_panel.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsService();
  await settings.init();
  final localDb = LocalDatabase();
  await localDb.init();
  final telemetry = TelemetryService();
  final commentSource = CommentSource(telemetry: telemetry)
    ..direct = settings.directTikTok;
  final printerService = PrinterService(settings: settings);
  final orderFile = OrderFileService(
    db: localDb,
    bridge: printerService.bridge,
  );
  final ticketService = TicketService(
    printerService: printerService,
    localDatabase: localDb,
    telemetryService: telemetry,
    orderFile: orderFile,
    liveSession: settings.ensureLiveSession,
  );
  commentSource.onLiveActiveChanged = (active) {
    final bridge = printerService.bridge;
    unawaited(
      (active
              ? bridge.startLiveService(
                  'Đang nhận bình luận TikTok LIVE @${commentSource.activeUniqueId}',
                )
              : bridge.stopLiveService())
          .catchError((Object _) {}),
    );
  };
  unawaited(printerService.autoReconnectSavedPrinter());
  runApp(
    ChotLiveApp(
      settings: settings,
      localDb: localDb,
      telemetry: telemetry,
      commentSource: commentSource,
      printerService: printerService,
      ticketService: ticketService,
    ),
  );
}

class ChotLiveApp extends StatelessWidget {
  final SettingsService settings;
  final LocalDatabase localDb;
  final TelemetryService telemetry;
  final CommentSource commentSource;
  final PrinterService printerService;
  final TicketService ticketService;
  const ChotLiveApp({
    super.key,
    required this.settings,
    required this.localDb,
    required this.telemetry,
    required this.commentSource,
    required this.printerService,
    required this.ticketService,
  });
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CHOTLIVE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE60023),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF101216),
        useMaterial3: true,
      ),
      home: MainShell(
        settings: settings,
        localDb: localDb,
        telemetry: telemetry,
        commentSource: commentSource,
        printerService: printerService,
        ticketService: ticketService,
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  final SettingsService settings;
  final LocalDatabase localDb;
  final TelemetryService telemetry;
  final CommentSource commentSource;
  final PrinterService printerService;
  final TicketService ticketService;
  const MainShell({
    super.key,
    required this.settings,
    required this.localDb,
    required this.telemetry,
    required this.commentSource,
    required this.printerService,
    required this.ticketService,
  });
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  // Man hinh dau tien mac dinh khi mo app: 0 = 1. Binh luan TikTok LIVE
  final List<LiveComment> _comments = [];
  StreamSubscription<LiveComment>? _commentSub;
  bool _frameScheduled = false;
  final List<LiveComment> _pendingFrame = [];
  final _manualCustomer = TextEditingController();
  final _manualContent = TextEditingController();
  late TextEditingController _liveIdController;
  // 4 thanh dưới đáy: Vào LIVE, Lịch sử in phiếu, Tổng hợp đơn, Cài đặt.
  int _tab = 0;
  static const _tabTitles = [
    'Vào LIVE',
    'Lịch sử in phiếu',
    'Tổng hợp đơn',
    'Cài đặt',
  ];
  // Trang con trong Cài đặt (null = danh sách cài đặt).
  int? _settingsPage;
  static const _settingsPages = [
    (Icons.tune, 'Thiết lập nhanh', 'Tài khoản LIVE, kết nối TikTok, khổ giấy'),
    (Icons.receipt_long, 'Chỉnh sửa phiếu in', 'Nội dung, cỡ chữ, vị trí'),
    (Icons.print, 'Máy in', 'Máy in WiFi K200W và Bluetooth'),
    (Icons.admin_panel_settings, 'Quản trị', 'Đo độ trễ, báo cáo'),
    (Icons.edit_note, 'Chế độ B', 'In phiếu nhập tay'),
  ];
  void _openSettings(int page) => setState(() {
    _tab = 3;
    _settingsPage = page;
  });
  @override
  void initState() {
    super.initState();
    _liveIdController = TextEditingController(
      text: widget.settings.tiktokUniqueId,
    );
    _commentSub = widget.commentSource.commentStream.listen((newComment) {
      _comments.insert(0, newComment);
      if (_comments.length > 1000) _comments.removeLast();
      _pendingFrame.add(newComment);
      if (_frameScheduled) return;
      _frameScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _frameScheduled = false;
        if (!mounted) return;
        final stamp = DateTime.now().millisecondsSinceEpoch;
        for (final c in _pendingFrame) {
          c.tUiRender = stamp;
          widget.telemetry.recordCommentLatency(
            tRelayRecv: c.tRelayRecv,
            tAppRecv: c.tAppRecv,
            tUiRender: stamp,
          );
        }
        _pendingFrame.clear();
      });
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _commentSub?.cancel();
    _liveIdController.dispose();
    _manualCustomer.dispose();
    _manualContent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.commentSource,
        widget.printerService,
        widget.settings,
        widget.telemetry,
      ]),
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xFF181B22),
            leading: _tab == 3 && _settingsPage != null
                ? IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => setState(() => _settingsPage = null),
                  )
                : null,
            title: Text(
              _tab == 3 && _settingsPage != null
                  ? _settingsPages[_settingsPage!].$2
                  : _tabTitles[_tab],
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            actions: [
              _buildBadge(
                label: widget.commentSource.connectionState == 'connected'
                    ? 'LIVE'
                    : 'OFF',
                color: widget.commentSource.connectionState == 'connected'
                    ? Colors.green.shade700
                    : Colors.red.shade800,
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _openSettings(2),
                child: _buildBadge(
                  label: widget.printerService.isConnected
                      ? 'MÁY IN OK'
                      : 'CHƯA IN',
                  color: widget.printerService.isConnected
                      ? Colors.blue.shade700
                      : Colors.orange.shade800,
                ),
              ),
              const SizedBox(width: 10),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() {
              if (i == 3 && _tab == 3) _settingsPage = null;
              _tab = i;
            }),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.live_tv),
                label: 'Vào LIVE',
              ),
              NavigationDestination(
                icon: Icon(Icons.history),
                label: 'Lịch sử in',
              ),
              NavigationDestination(
                icon: Icon(Icons.summarize),
                label: 'Tổng hợp',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings),
                label: 'Cài đặt',
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  widget.printerService.statusMessage,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.amberAccent,
                  ),
                ),
              ),
              Expanded(child: _buildScreen()),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBadge({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildScreen() {
    switch (_tab) {
      case 1:
        return _buildTicketHistoryScreen();
      case 2:
        return OrderSummaryScreen(
          db: widget.localDb,
          bridge: widget.printerService.bridge,
          orderFile: widget.ticketService.orderFile,
        );
      case 3:
        return PopScope(
          canPop: _settingsPage == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => _settingsPage = null);
          },
          child: _buildSettingsScreen(),
        );
      default:
        return _buildLiveCommentScreen();
    }
  }

  Widget _buildSettingsScreen() {
    switch (_settingsPage) {
      case 0:
        return _buildQuickSettingsScreen();
      case 1:
        return _buildPrintTemplateScreen();
      case 2:
        return _buildBluetoothPrinterScreen();
      case 3:
        return _buildAdminTelemetryScreen();
      case 4:
        return _buildModeBScreen();
    }
    return ListView(
      children: [
        for (var i = 0; i < _settingsPages.length; i++)
          ListTile(
            leading: Icon(_settingsPages[i].$1),
            title: Text(
              _settingsPages[i].$2,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(_settingsPages[i].$3),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _settingsPage = i),
          ),
      ],
    );
  }

  // 1. MAN HINH BINH LUAN TIKTOK LIVE
  void _printComment(LiveComment item) {
    widget.ticketService.tapAndPrintImmediately(
      item,
      onStateChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  /// HỦY: bình luận chưa in thì ẩn khỏi danh sách; đã in thì hủy đơn
  /// (không tính tổng, xóa khỏi file). Luôn có HOÀN TÁC.
  /// Xóa toàn bộ bình luận đang hiển thị, đặt lại số đo độ trễ và
  /// kết nối lại phiên LIVE (nếu đang kết nối) để nhận bình luận mới nhất.
  Future<void> _refreshComments() async {
    final source = widget.commentSource;
    final wasActive =
        source.connectionState == 'connected' ||
        source.connectionState == 'connecting';
    setState(() {
      _comments.clear();
      _pendingFrame.clear();
    });
    widget.telemetry.reset();
    if (!wasActive) return;
    await source.disconnect();
    if (!mounted) return;
    await source.connect(
      relayUrl: widget.settings.relayUrl,
      uniqueId: _liveIdController.text,
      direct: widget.settings.directTikTok,
    );
  }

  /// Bấm KẾT THÚC LIVE: chốt phiên hiện tại. Phiếu in sau đó thuộc phiên mới.
  Future<void> _endLiveSession() async {
    final sessionId = widget.settings.liveSessionId;
    final tickets = sessionId.isEmpty
        ? <PrintedTicket>[]
        : (await widget.localDb.getTickets(
            limit: 20000,
          )).where((t) => t.sessionId == sessionId).toList();
    final session = groupLiveSessions(tickets, openSessionId: sessionId);
    final orders = session.isEmpty ? 0 : session.first.orderCount;
    final money = session.isEmpty ? 0 : session.first.totalAmount;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kết thúc phiên LIVE?'),
        content: Text(
          'Phiên này có $orders đơn, tổng ${formatVnd(money)}.\n\n'
          'App sẽ ngắt kết nối TikTok và xóa bình luận trên màn hình. '
          'Phiếu in sau đó sẽ thuộc phiên LIVE mới. '
          'Lịch sử phiên này vẫn được giữ trong mục Lịch sử.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('KẾT THÚC LIVE'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.commentSource.disconnect();
    await widget.settings.endLiveSession();
    widget.telemetry.reset();
    if (!mounted) return;
    setState(() {
      _comments.clear();
      _pendingFrame.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã kết thúc phiên LIVE: $orders đơn, ${formatVnd(money)}. '
          'Xem lại trong mục Lịch sử.',
        ),
      ),
    );
  }

  Future<void> _cancelComment(LiveComment item) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final who = withTikTokId(item.nickname, item.uniqueId);
    if (item.cancelled) {
      await widget.ticketService.restoreOrder(item);
      if (mounted) setState(() {});
      messenger.showSnackBar(
        SnackBar(content: Text('Đã khôi phục đơn của $who')),
      );
      return;
    }
    if (item.printCount == 0) {
      final index = _comments.indexOf(item);
      if (index < 0) return;
      setState(() => _comments.removeAt(index));
      messenger.showSnackBar(
        SnackBar(
          content: Text('Đã xóa bình luận của $who'),
          action: SnackBarAction(
            label: 'HOÀN TÁC',
            onPressed: () {
              if (!mounted) return;
              setState(
                () => _comments.insert(index.clamp(0, _comments.length), item),
              );
            },
          ),
        ),
      );
      return;
    }
    await widget.ticketService.cancelOrder(item);
    if (!mounted) return;
    setState(() {});
    messenger.showSnackBar(
      SnackBar(
        content: Text('Đã hủy đơn của $who. Không tính vào tổng và file.'),
        action: SnackBarAction(
          label: 'HOÀN TÁC',
          onPressed: () async {
            await widget.ticketService.restoreOrder(item);
            if (mounted) setState(() {});
          },
        ),
      ),
    );
  }

  Widget _buildLiveCommentScreen() {
    final isConnected = widget.commentSource.connectionState == 'connected';
    final isConnecting = widget.commentSource.connectionState == 'connecting';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            widget.printerService.statusMessage,
            style: const TextStyle(fontSize: 12, color: Colors.amberAccent),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(8),
          color: const Color(0xFF1A1E26),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _liveIdController,
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixText: '@',
                        hintText: 'Nhập tài khoản TikTok đang LIVE...',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isConnected
                          ? Colors.red.shade700
                          : Colors.green.shade700,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      if (isConnected || isConnecting) {
                        widget.commentSource.disconnect();
                      } else {
                        widget.settings.saveLiveAccountOnly(
                          _liveIdController.text,
                        );
                        widget.commentSource.connect(
                          relayUrl: widget.settings.relayUrl,
                          uniqueId: _liveIdController.text,
                          direct: widget.settings.directTikTok,
                        );
                      }
                    },
                    child: Text(
                      isConnected || isConnecting ? 'NGẮT' : 'KẾT NỐI',
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blueGrey.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: _refreshComments,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('LÀM MỚI'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                  ),
                  onPressed: _endLiveSession,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text(
                    widget.settings.liveSessionId.isEmpty
                        ? 'KẾT THÚC LIVE (chưa có phiếu trong phiên)'
                        : 'KẾT THÚC LIVE (chốt phiên này)',
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      widget.commentSource.statusMessage,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    'P95: ${widget.telemetry.totalRelayToUiP95} ms | SL: ${_comments.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.amberAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _comments.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Chưa có bình luận.\nNhập ID kênh đang LIVE và bấm KẾT NỐI.\nChạm trực tiếp vào bất kỳ bình luận nào để máy in nhiệt in phiếu ngay lập tức.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: _comments.length,
                  itemBuilder: (context, index) {
                    final item = _comments[index];
                    // Nền trắng, chữ đen. Trạng thái chỉ thể hiện bằng viền.
                    Color border = Colors.black26;
                    if (item.lastPrintStatus == 'printing') {
                      border = Colors.amber.shade700;
                    }
                    if (item.lastPrintStatus == 'transmitted') {
                      border = Colors.green.shade700;
                    }
                    if (item.lastPrintStatus == 'error') {
                      border = Colors.red.shade700;
                    }
                    if (item.cancelled) border = Colors.black54;
                    final amount = parseOrderAmount(item.comment);
                    const black = Colors.black;
                    return Card(
                      color: Colors.white,
                      surfaceTintColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(color: border, width: 2),
                      ),
                      margin: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: InkWell(
                        onTap: () => _printComment(item),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              _CustomerAvatar(
                                url: item.avatarUrl,
                                name: item.nickname,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // 1. Tên tài khoản
                                    Text(
                                      item.nickname,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: black,
                                        fontSize: 16,
                                      ),
                                    ),
                                    // 2. ID ngắn gọn @...
                                    if (formatTikTokId(
                                      item.uniqueId,
                                    ).isNotEmpty)
                                      Text(
                                        formatTikTokId(item.uniqueId),
                                        style: const TextStyle(
                                          color: black,
                                          fontSize: 14,
                                        ),
                                      ),
                                    const SizedBox(height: 4),
                                    // 3. Nội dung bình luận
                                    Text(
                                      item.comment,
                                      style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w600,
                                        color: black,
                                        decoration: item.cancelled
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    if (amount > 0)
                                      Text(
                                        '= ${formatVnd(amount)}',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: black,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    item.cancelled
                                        ? 'ĐÃ HỦY'
                                        : item.printCount > 0
                                        ? 'ĐÃ IN (${item.printCount})'
                                        : item.lastPrintStatus == 'shared'
                                        ? 'ĐÃ CHIA SẺ'
                                        : item.lastPrintStatus == 'blocked'
                                        ? 'CHƯA GỬI'
                                        : '',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: black,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        icon: const Icon(Icons.print, size: 18),
                                        label: const Text('IN'),
                                        onPressed: () => _printComment(item),
                                      ),
                                      const SizedBox(width: 6),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          foregroundColor: item.cancelled
                                              ? Colors.white
                                              : Colors.redAccent,
                                        ),
                                        icon: Icon(
                                          item.cancelled
                                              ? Icons.undo
                                              : Icons.delete_outline,
                                          size: 18,
                                        ),
                                        label: Text(
                                          item.cancelled ? 'KHÔI PHỤC' : 'HỦY',
                                        ),
                                        onPressed: () => _cancelComment(item),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildQuickSettingsScreen() => QuickSettings(
    settings: widget.settings,
    printer: widget.printerService,
    onSaved: () {
      _liveIdController.text = widget.settings.tiktokUniqueId;
    },
  );
  Widget _buildPrintTemplateScreen() =>
      ReceiptEditor(settings: widget.settings, printer: widget.printerService);
  Widget _buildBluetoothPrinterScreen() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      PrinterPanel(printer: widget.printerService, settings: widget.settings),
    ],
  );
  // 5. MAN HINH CHE DO B (Ke thua tu THAO-NGUYEN-LIVE-AUDIT-v1.0.zip)
  Widget _buildModeBScreen() {
    final customerCtrl = _manualCustomer;
    final contentCtrl = _manualContent;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'CHẾ ĐỘ B - TẠO PHIẾU THỦ CÔNG & KIỂM THỬ B1',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: Colors.cyanAccent,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Kế thừa từ chức năng "+ Thêm bình luận thủ công / Mẫu thử B1" trong bản THAO-NGUYEN-LIVE cũ, giúp in nhanh phiếu cho khách đặt ngoài luồng hoặc kiểm tra máy in.',
          style: TextStyle(fontSize: 13, color: Colors.white70),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: customerCtrl,
          decoration: const InputDecoration(
            labelText: 'Tên khách hàng',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: contentCtrl,
          decoration: const InputDecoration(
            labelText: 'Nội dung đơn / Bình luận',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          icon: const Icon(Icons.print),
          label: const Text('IN PHIẾU THỦ CÔNG NGAY'),
          onPressed: () async {
            if (contentCtrl.text.trim().isEmpty) return;
            final manualItem = LiveComment(
              msgId: 'manual_${DateTime.now().millisecondsSinceEpoch}',
              uniqueId: 'khach_le',
              nickname: customerCtrl.text.trim().isEmpty
                  ? 'Khách Lẻ'
                  : customerCtrl.text.trim(),
              comment: contentCtrl.text.trim(),
              tRelayRecv: DateTime.now().millisecondsSinceEpoch,
              tAppRecv: DateTime.now().millisecondsSinceEpoch,
            );
            await widget.ticketService.tapAndPrintImmediately(
              manualItem,
              onStateChanged: () {},
            );
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(widget.printerService.statusMessage)),
            );
          },
        ),
      ],
    );
  }

  // 6. MAN HINH LICH SU PHIEU DA IN
  Widget _buildTicketHistoryScreen() => HistorySessionsScreen(
    db: widget.localDb,
    ticketService: widget.ticketService,
    printerService: widget.printerService,
    settings: widget.settings,
  );

  // 7. MAN HINH QUAN TRI & DO DO TRE THUC TE
  Widget _buildAdminTelemetryScreen() {
    final t = widget.telemetry;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          t.buildSummaryReport(),
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: t.buildSummaryReport()),
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Đã sao chép báo cáo độ trễ.'),
                      ),
                    );
                  }
                },
                child: const Text('SAO CHÉP BÁO CÁO'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton(
                onPressed: () => widget.telemetry.reset(),
                child: const Text('ĐẶT LẠI BỘ ĐO'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Ảnh đại diện TikTok của khách; không có ảnh thì hiện chữ cái đầu của tên.
class _CustomerAvatar extends StatelessWidget {
  final String url, name;
  const _CustomerAvatar({required this.url, required this.name});

  @override
  Widget build(BuildContext context) {
    const size = 48.0;
    final initial = name.trim().isEmpty
        ? '?'
        : name.trim().characters.first.toUpperCase();
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: Colors.grey.shade300,
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    return ClipOval(
      child: url.isEmpty
          ? fallback
          : Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: 96,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => fallback,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : fallback,
            ),
    );
  }
}
