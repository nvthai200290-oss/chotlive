// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../services/settings_service.dart';

class TemplateSettings extends StatefulWidget {
  final SettingsService settings;
  const TemplateSettings({super.key, required this.settings});
  @override
  State<TemplateSettings> createState() => _TemplateSettingsState();
}

class _TemplateSettingsState extends State<TemplateSettings> {
  late final TextEditingController name, phone, footer;
  late double scale;
  @override
  void initState() {
    super.initState();
    final s = widget.settings;
    name = TextEditingController(text: s.shopName);
    phone = TextEditingController(text: s.shopPhone);
    footer = TextEditingController(text: s.shopFooter);
    scale = s.fontScale;
  }

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    footer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      TextField(
        controller: name,
        decoration: const InputDecoration(labelText: 'Tên cửa hàng'),
      ),
      TextField(
        controller: phone,
        decoration: const InputDecoration(labelText: 'Số điện thoại'),
      ),
      TextField(
        controller: footer,
        decoration: const InputDecoration(labelText: 'Lời nhắn cuối phiếu'),
      ),
      Text('Cỡ chữ: ${(scale * 100).round()}%'),
      Slider(
        value: scale,
        min: 0.8,
        max: 1.4,
        divisions: 6,
        onChanged: (v) => setState(() => scale = v),
      ),
      const Text(
        'Tên khách, TikTok ID, nội dung bình luận và ngày giờ được lấy từ mỗi lần chạm.',
      ),
      ElevatedButton(
        onPressed: () async {
          await widget.settings.saveTemplateSettings(
            newShopName: name.text,
            newShopPhone: phone.text,
            newShopFooter: footer.text,
            newFontScale: scale,
          );
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Đã lưu mẫu phiếu.')));
          }
        },
        child: const Text('Lưu mẫu phiếu'),
      ),
    ],
  );
}
