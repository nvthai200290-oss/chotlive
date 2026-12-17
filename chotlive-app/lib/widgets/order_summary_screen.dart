import 'dart:convert';
// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../services/bluetooth_bridge.dart';
import '../services/local_database.dart';
import '../services/order_amount.dart';
import '../services/order_file_service.dart';
import '../theme/app_theme.dart';

/// Nút "Tổng hợp": tổng sản phẩm, tổng khách hàng, tổng tiền trong ngày và theo từng tài khoản TikTok.
class OrderSummaryScreen extends StatefulWidget {
  final LocalDatabase db;
  final BluetoothBridge bridge;
  final OrderFileService? orderFile;
  const OrderSummaryScreen({
    super.key,
    required this.db,
    required this.bridge,
    this.orderFile,
  });
  @override
  State<OrderSummaryScreen> createState() => _OrderSummaryScreenState();
}

class _OrderSummaryScreenState extends State<OrderSummaryScreen> {
  DateTime _day = DateTime.now();
  late Future<DaySummary> _future = _load();

  Future<DaySummary> _load() async =>
      summarizeDay(await widget.db.getTicketsForDay(_day), _day);

  void _reload() => setState(() {
    _future = _load();
  });

  String get _dayLabel =>
      '${_day.day.toString().padLeft(2, '0')}/${_day.month.toString().padLeft(2, '0')}/${_day.year}';

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      _day = picked;
      _reload();
    }
  }

  Future<void> _export(DaySummary s) async {
    final csv = buildDayCsv(s);
    final name =
        'chotlive_${_day.year}${_day.month.toString().padLeft(2, '0')}${_day.day.toString().padLeft(2, '0')}.csv';
    try {
      await widget.bridge.shareFile(
        Uint8List.fromList(utf8.encode(csv)),
        name,
        'text/csv',
      );
    } catch (e) {
      await Clipboard.setData(ClipboardData(text: csv));
      _message('Không mở được chia sẻ ($e). Đã sao chép nội dung CSV.');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<DaySummary>(
    future: _future,
    builder: (context, snap) {
      if (snap.hasError) {
        return Center(child: Text('Lỗi đọc dữ liệu: ${snap.error}'));
      }
      final s = snap.data;
      if (s == null) return const Center(child: CircularProgressIndicator());
      return RefreshIndicator(
        onRefresh: () async => _reload(),
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_today_rounded),
                    label: Text('Ngày $_dayLabel'),
                    onPressed: _pickDay,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Tính lại',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _reload,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _tile(
                  'TỔNG SẢN PHẨM',
                  '${s.orderCount}',
                  AppColors.info,
                  AppColors.infoSoft,
                ),
                const SizedBox(width: 8),
                _tile(
                  'TỔNG KHÁCH HÀNG',
                  '${s.accounts.length}',
                  AppColors.lavender,
                  AppColors.lavenderSoft,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _tile(
                  'TỔNG TIỀN',
                  formatVnd(s.totalAmount),
                  AppColors.success,
                  AppColors.successSoft,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Chạm in lại cùng một bình luận chỉ tính 1 sản phẩm.',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: 8),
            if (widget.orderFile != null)
              ListenableBuilder(
                listenable: widget.orderFile!,
                builder: (context, _) {
                  final f = widget.orderFile!;
                  return Text(
                    f.lastError.isNotEmpty
                        ? 'Chưa ghi được file tự động: ${f.lastError}'
                        : 'File tự cập nhật sau mỗi lần in/hủy: Tải xuống/CHOTLIVE/${OrderFileService.fileNameFor(_day)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: f.lastError.isNotEmpty
                          ? AppColors.warning
                          : AppColors.textMuted,
                    ),
                  );
                },
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.share_rounded),
                    label: const Text('GỬI FILE EXCEL'),
                    onPressed: s.orderCount == 0 ? null : () => _export(s),
                  ),
                ),
                if (widget.orderFile != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.save_alt_rounded),
                      label: const Text('LƯU LẠI FILE'),
                      onPressed: () async {
                        await widget.orderFile!.refreshDay(_day);
                        final f = widget.orderFile!;
                        _message(
                          f.lastError.isEmpty
                              ? 'Đã lưu ${f.lastPath}'
                              : 'Lỗi: ${f.lastError}',
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (s.accounts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Chưa có đơn nào trong ngày này.')),
              ),
            for (var i = 0; i < s.accounts.length; i++)
              _accountCard(i + 1, s.accounts[i]),
          ],
        ),
      );
    },
  );

  Widget _tile(String label, String value, Color color, Color bg) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _accountCard(int rank, AccountSummary a) => Card(
    color: AppColors.card,
    child: ExpansionTile(
      leading: CircleAvatar(
        backgroundColor: AppColors.brandSoft,
        foregroundColor: AppColors.brand,
        child: Text(
          '$rank',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      title: Text(
        withTikTokId(a.nickname, a.uniqueId),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text('${a.orderCount} sản phẩm • ${formatVnd(a.totalAmount)}'),
      children: [
        for (final t in a.orders)
          ListTile(
            dense: true,
            title: Text(t.comment),
            subtitle: Text(formatHms(t.createdAt)),
            trailing: Text(
              t.amount > 0 ? formatVnd(t.amount) : 'chưa có giá',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: t.amount > 0 ? AppColors.success : AppColors.warning,
              ),
            ),
          ),
      ],
    ),
  );
}
