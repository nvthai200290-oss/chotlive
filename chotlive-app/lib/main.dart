import 'dart:async';
// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/models.dart';
import 'theme/app_theme.dart';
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
      theme: AppTheme.light(),
      // Cỡ chữ Tiêu chuẩn / Lớn / Rất lớn, nhân với cỡ chữ hệ thống.
      builder: (context, child) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final mq = MediaQuery.of(context);
          final scale = (mq.textScaler.scale(1) * settings.textSize.scale)
              .clamp(1.0, 2.0)
              .toDouble();
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          );
        },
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
    (
      Icons.tune_rounded,
      'Thiết lập nhanh',
      'Tài khoản LIVE, kết nối TikTok, khổ giấy',
    ),
    (
      Icons.receipt_long_rounded,
      'Chỉnh sửa phiếu in',
      'Nội dung, cỡ chữ, vị trí',
    ),
    (Icons.print_rounded, 'Máy in', 'Máy in WiFi K200W và Bluetooth'),
    (Icons.admin_panel_settings_rounded, 'Quản trị', 'Đo độ trễ, báo cáo'),
    (Icons.edit_note_rounded, 'Chế độ B', 'In phiếu nhập tay'),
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
        final inSub = _tab == 3 && _settingsPage != null;
        final liveOn = widget.commentSource.connectionState == 'connected';
        final printerOn = widget.printerService.isConnected;
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 64,
            leading: inSub
                ? IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => setState(() => _settingsPage = null),
                  )
                : null,
            titleSpacing: inSub ? 0 : 16,
            title: _tab == 0 && !inSub
                ? const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CHOTLIVE',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: AppColors.brand,
                        ),
                      ),
                      Text(
                        'Chốt đơn thật dễ dàng',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  )
                : Text(
                    inSub
                        ? _settingsPages[_settingsPage!].$2
                        : _tabTitles[_tab],
                  ),
            actions: [
              StatusChip(
                compact: _tab != 0 || inSub,
                label: liveOn ? 'LIVE' : 'OFF',
                icon: liveOn
                    ? Icons.sensors_rounded
                    : Icons.sensors_off_rounded,
                color: liveOn ? AppColors.success : AppColors.error,
                background: liveOn
                    ? AppColors.successSoft
                    : AppColors.errorSoft,
              ),
              const SizedBox(width: 6),
              StatusChip(
                compact: _tab != 0 || inSub,
                label: printerOn ? 'Máy in OK' : 'Máy in',
                icon: printerOn
                    ? Icons.print_rounded
                    : Icons.print_disabled_rounded,
                color: printerOn ? AppColors.success : AppColors.warning,
                background: printerOn
                    ? AppColors.successSoft
                    : AppColors.warningSoft,
                onTap: () => _openSettings(2),
              ),
              const SizedBox(width: 12),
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
                icon: Icon(Icons.live_tv_rounded),
                label: 'Vào LIVE',
              ),
              NavigationDestination(
                icon: Icon(Icons.history_rounded),
                label: 'Lịch sử in',
              ),
              NavigationDestination(
                icon: Icon(Icons.summarize_rounded),
                label: 'Tổng hợp',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_rounded),
                label: 'Cài đặt',
              ),
            ],
          ),
          body: _buildScreen(),
        );
      },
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
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.format_size_rounded, color: AppColors.brand),
                    SizedBox(width: 8),
                    Text(
                      'Cỡ chữ',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<TextSizeLevel>(
                    showSelectedIcon: false,
                    segments: [
                      for (final l in TextSizeLevel.values)
                        ButtonSegment(value: l, label: Text(l.label)),
                    ],
                    selected: {widget.settings.textSize},
                    onSelectionChanged: (v) =>
                        widget.settings.saveTextSize(v.first),
                  ),
                ),
              ],
            ),
          ),
        ),
        for (var i = 0; i < _settingsPages.length; i++)
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 6,
              ),
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(_settingsPages[i].$1, color: AppColors.brand),
              ),
              title: Text(_settingsPages[i].$2),
              subtitle: Text(_settingsPages[i].$3),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
              onTap: () => setState(() => _settingsPage = i),
            ),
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
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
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

  void _toggleConnect(bool active) {
    if (active) {
      widget.commentSource.disconnect();
    } else {
      widget.settings.saveLiveAccountOnly(_liveIdController.text);
      widget.commentSource.connect(
        relayUrl: widget.settings.relayUrl,
        uniqueId: _liveIdController.text,
        direct: widget.settings.directTikTok,
      );
    }
  }

  Widget _buildLiveCommentScreen() {
    final isConnected = widget.commentSource.connectionState == 'connected';
    final isConnecting = widget.commentSource.connectionState == 'connecting';
    final active = isConnected || isConnecting;
    final printer = widget.printerService;
    return Column(
      children: [
        // Bảng điều khiển gọn: nhập ID khi chưa LIVE, thu gọn khi đã kết nối
        // để dành chỗ cho danh sách bình luận.
        Card(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!active)
                  TextField(
                    controller: _liveIdController,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Tài khoản TikTok đang LIVE',
                      prefixText: '@',
                      prefixIcon: Icon(Icons.person_search_rounded),
                    ),
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _toggleConnect(false),
                  )
                else
                  Row(
                    children: [
                      const Icon(Icons.live_tv_rounded, color: AppColors.brand),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '@${widget.commentSource.activeUniqueId}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: active
                              ? AppColors.error
                              : AppColors.brand,
                        ),
                        onPressed: () => _toggleConnect(active),
                        icon: Icon(
                          active
                              ? Icons.link_off_rounded
                              : Icons.play_circle_fill_rounded,
                        ),
                        label: Text(active ? 'Ngắt kết nối' : 'Kết nối LIVE'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Làm mới bình luận',
                      style: IconButton.styleFrom(
                        foregroundColor: AppColors.brand,
                        side: const BorderSide(
                          color: AppColors.brand,
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _refreshComments,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Kết thúc phiên LIVE',
                      style: IconButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: const BorderSide(
                          color: AppColors.error,
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _endLiveSession,
                      icon: const Icon(Icons.stop_circle_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  widget.commentSource.statusMessage.isEmpty
                      ? 'Nhập ID rồi bấm Kết nối LIVE.'
                      : widget.commentSource.statusMessage,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textMuted,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
        // Chỉ báo máy in khi có vấn đề (trạng thái OK đã có ở góc trên).
        if (!printer.isConnected && printer.statusMessage.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Material(
              color: AppColors.warningSoft,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openSettings(2),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.print_disabled_rounded,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          printer.statusMessage,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.warning,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Row(
            children: [
              const Text(
                'Bình luận mới',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${_comments.length} BL • '
                  'trễ ${widget.telemetry.totalRelayToUiP95} ms',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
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
                      'Chưa có bình luận.\nNhập ID kênh đang LIVE và bấm Kết nối LIVE.\nChạm vào bình luận để in phiếu ngay.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        color: AppColors.textMuted,
                        height: 1.5,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: _comments.length,
                  itemBuilder: (context, index) =>
                      _commentCard(_comments[index]),
                ),
        ),
      ],
    );
  }

  Widget _commentCard(LiveComment item) {
    // Trạng thái thể hiện bằng viền + nhãn: xanh = đã in, đỏ = lỗi.
    var border = AppColors.border;
    var borderWidth = 1.5;
    String status = '';
    var statusColor = AppColors.textMuted;
    var statusBg = AppColors.background;
    IconData statusIcon = Icons.info_rounded;
    switch (item.lastPrintStatus) {
      case 'printing':
        border = AppColors.warning;
        borderWidth = 2;
        status = 'Đang in…';
        statusColor = AppColors.warning;
        statusBg = AppColors.warningSoft;
        statusIcon = Icons.hourglass_top_rounded;
      case 'transmitted':
        border = AppColors.success;
        borderWidth = 2.5;
        status = 'Đã in (${item.printCount})';
        statusColor = AppColors.success;
        statusBg = AppColors.successSoft;
        statusIcon = Icons.check_circle_rounded;
      case 'error':
        border = AppColors.error;
        borderWidth = 2.5;
        status = 'Lỗi in, chạm để in lại';
        statusColor = AppColors.error;
        statusBg = AppColors.errorSoft;
        statusIcon = Icons.error_rounded;
      case 'shared':
        status = 'Đã chia sẻ';
        statusIcon = Icons.share_rounded;
      case 'blocked':
        status = 'Chưa gửi';
        statusColor = AppColors.warning;
        statusBg = AppColors.warningSoft;
        statusIcon = Icons.block_rounded;
    }
    if (item.cancelled) {
      border = AppColors.textMuted;
      borderWidth = 1.5;
      status = 'Đã hủy';
      statusColor = AppColors.textMuted;
      statusBg = AppColors.background;
      statusIcon = Icons.cancel_rounded;
    }
    final amount = parseOrderAmount(item.comment);
    final id = formatTikTokId(item.uniqueId);
    final muted = item.cancelled;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border, width: borderWidth),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _printComment(item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _CustomerAvatar(url: item.avatarUrl, name: item.nickname),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.nickname,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        if (id.isNotEmpty)
                          Text(
                            id,
                            style: const TextStyle(
                              fontSize: 15,
                              color: AppColors.textMuted,
                            ),
                          ),
                        const SizedBox(height: 6),
                        Text(
                          item.comment,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                            color: muted ? AppColors.textMuted : AppColors.text,
                            decoration: muted
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        if (amount > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              formatVnd(amount),
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: muted
                                    ? AppColors.textMuted
                                    : AppColors.brand,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: status.isEmpty
                          ? const SizedBox.shrink()
                          : StatusChip(
                              label: status,
                              icon: statusIcon,
                              color: statusColor,
                              background: statusBg,
                            ),
                    ),
                  ),
                  IconButton(
                    tooltip: item.cancelled ? 'Khôi phục đơn' : 'Hủy đơn',
                    style: IconButton.styleFrom(
                      foregroundColor: item.cancelled
                          ? AppColors.textMuted
                          : AppColors.error,
                    ),
                    onPressed: () => _cancelComment(item),
                    icon: Icon(
                      item.cancelled
                          ? Icons.undo_rounded
                          : Icons.delete_outline_rounded,
                    ),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.icon(
                    onPressed: () => _printComment(item),
                    icon: const Icon(Icons.print_rounded, size: 20),
                    label: Text(item.printCount > 0 ? 'In lại' : 'In phiếu'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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
            color: AppColors.brand,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Kế thừa từ chức năng "+ Thêm bình luận thủ công / Mẫu thử B1" trong bản THAO-NGUYEN-LIVE cũ, giúp in nhanh phiếu cho khách đặt ngoài luồng hoặc kiểm tra máy in.',
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: customerCtrl,
          decoration: const InputDecoration(labelText: 'Tên khách hàng'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: contentCtrl,
          decoration: const InputDecoration(
            labelText: 'Nội dung đơn / Bình luận',
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          icon: const Icon(Icons.print_rounded),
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
      color: AppColors.lavenderSoft,
      child: Text(
        initial,
        style: const TextStyle(
          color: AppColors.lavender,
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
