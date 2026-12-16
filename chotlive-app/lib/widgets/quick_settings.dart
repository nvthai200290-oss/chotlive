// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../services/settings_service.dart';
import '../services/printer_service.dart';
import 'printer_panel.dart';

class QuickSettings extends StatefulWidget {
  final SettingsService settings;
  final PrinterService printer;
  final VoidCallback onSaved;
  const QuickSettings({
    super.key,
    required this.settings,
    required this.printer,
    required this.onSaved,
  });
  @override
  State<QuickSettings> createState() => _QuickSettingsState();
}

class _QuickSettingsState extends State<QuickSettings> {
  late final TextEditingController relay, id;
  late int paper;
  late bool cut;
  @override
  void initState() {
    super.initState();
    relay = TextEditingController(text: widget.settings.relayUrl);
    id = TextEditingController(text: widget.settings.tiktokUniqueId);
    paper = widget.settings.paperWidthMm;
    cut = widget.settings.autoCutPaper;
  }

  @override
  void dispose() {
    relay.dispose();
    id.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      SwitchListTile(
        title: const Text('Kết nối TikTok trực tiếp trong app'),
        subtitle: Text(
          widget.settings.directTikTok
              ? 'Không cần máy tính hay Node.js. Chỉ cần nhập ID TikTok và bấm KẾT NỐI.'
              : 'Đang dùng Relay Node.js trên máy tính (dự phòng).',
        ),
        value: widget.settings.directTikTok,
        onChanged: (v) async {
          await widget.settings.saveDirectTikTok(v);
          if (mounted) setState(() {});
        },
      ),
      if (!widget.settings.directTikTok)
        TextField(
          controller: relay,
          decoration: const InputDecoration(
            labelText: 'WebSocket Relay: ws:// hoặc wss://',
          ),
        ),
      TextField(
        controller: id,
        decoration: const InputDecoration(
          labelText: 'Tài khoản TikTok LIVE',
          prefixText: '@',
        ),
      ),
      DropdownButton<int>(
        value: paper,
        items: const [
          DropdownMenuItem(value: 58, child: Text('ESC/POS 58 mm')),
          DropdownMenuItem(value: 80, child: Text('ESC/POS 80 mm')),
        ],
        onChanged: (v) {
          if (v != null) setState(() => paper = v);
        },
      ),
      SwitchListTile(
        title: const Text('Cắt giấy — chỉ áp dụng máy ESC/POS có dao cắt'),
        value: cut,
        onChanged: (v) => setState(() => cut = v),
      ),
      ElevatedButton(
        onPressed: () async {
          final uri = Uri.tryParse(relay.text.trim());
          if (!widget.settings.directTikTok &&
              (uri == null ||
                  !['ws', 'wss'].contains(uri.scheme) ||
                  uri.host.isEmpty)) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Địa chỉ Relay chưa hợp lệ.')),
            );
            return;
          }
          await widget.settings.saveQuickSettings(
            newRelayUrl: relay.text,
            newUniqueId: id.text,
            newPaperWidthMm: paper,
            newAutoCutPaper: cut,
          );
          widget.onSaved();
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Đã lưu thiết lập.')));
          }
        },
        child: const Text('Lưu thiết lập nhanh'),
      ),
      const Divider(height: 32),
      PrinterPanel(printer: widget.printer, settings: widget.settings),
    ],
  );
}
