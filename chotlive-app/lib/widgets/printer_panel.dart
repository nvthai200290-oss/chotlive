// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/printer_service.dart';
import '../services/printer_types.dart';
import '../services/settings_service.dart';

class PrinterPanel extends StatefulWidget {
  final PrinterService printer;
  final SettingsService settings;
  const PrinterPanel({
    super.key,
    required this.printer,
    required this.settings,
  });
  @override
  State<PrinterPanel> createState() => _PrinterPanelState();
}

class _PrinterPanelState extends State<PrinterPanel> {
  late final TextEditingController width, height;
  @override
  void initState() {
    super.initState();
    width = TextEditingController(text: '${widget.settings.labelWidthMm}');
    height = TextEditingController(text: '${widget.settings.labelHeightMm}');
  }

  @override
  void dispose() {
    width.dispose();
    height.dispose();
    super.dispose();
  }

  Future<void> saveLabel() async {
    try {
      await widget.settings.saveLabel(
        double.parse(width.text.replaceAll(',', '.')),
        double.parse(height.text.replaceAll(',', '.')),
      );
      message('Đã lưu khổ tem.');
    } catch (_) {
      message('Nhập chiều rộng 40–80 mm, chiều cao 20–1000 mm.');
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.printer, widget.settings]),
    builder: (context, _) {
      final p = widget.printer, s = widget.settings;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<PrinterDriver>(
            initialValue: s.printerDriver,
            decoration: const InputDecoration(labelText: 'Chế độ máy in'),
            items: const [
              DropdownMenuItem(
                value: PrinterDriver.flashLabelA318BT,
                child: Text('A318BT — chờ xác minh giao thức'),
              ),
              DropdownMenuItem(
                value: PrinterDriver.escPos,
                child: Text('Máy in hóa đơn ESC/POS'),
              ),
              DropdownMenuItem(
                value: PrinterDriver.flashLabelShare,
                child: Text('Dự phòng: chia sẻ ảnh để in'),
              ),
            ],
            onChanged: p.busy
                ? null
                : (v) {
                    if (v != null) p.changeDriver(v);
                  },
          ),
          const SizedBox(height: 12),
          SelectableText(p.statusMessage),
          Text(
            'Mặc định: ${s.savedPrinterName.isEmpty ? "chưa chọn" : s.savedPrinterName}',
          ),
          if (s.printerDriver != PrinterDriver.escPos) ...[
            const SizedBox(height: 8),
            const Text(
              'A318BT chưa được xác minh in trực tiếp. Chia sẻ ảnh sẽ mở bảng chọn ứng dụng; '
              'cần kiểm tra khổ tem và bấm in trong ứng dụng nhận. FlashLabel có thể không xuất hiện nếu không nhận ảnh chia sẻ.',
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: width,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Rộng tem (mm)',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: height,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Cao tem (mm)',
                    ),
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: p.busy ? null : saveLabel,
              child: const Text('Lưu khổ tem'),
            ),
            const Text(
              'Ảnh chứa đầy đủ nội dung; phiếu dài được thu vừa một tem. Tăng chiều cao nếu chữ quá nhỏ.',
            ),
          ],
          Wrap(
            spacing: 8,
            children: [
              ElevatedButton(
                onPressed: p.busy ? null : p.scanDevices,
                child: const Text('Tìm Bluetooth'),
              ),
              OutlinedButton(
                onPressed: p.busy ? null : p.disconnectPrinter,
                child: const Text('Ngắt kết nối'),
              ),
              OutlinedButton(
                onPressed: p.busy
                    ? null
                    : () async {
                        try {
                          await p.bridge.openSettings();
                        } catch (e) {
                          message('$e');
                        }
                      },
                child: const Text('Cài đặt Bluetooth'),
              ),
              ElevatedButton(
                onPressed: p.busy
                    ? null
                    : () async {
                        final r = await p.dispatchTicket(
                          nickname: 'Khách in thử — Nguyễn Thị Ánh',
                          uniqueId: 'thu_tieng_viet',
                          comment:
                              'Đơn hàng: áo đỏ, quần trắng. Ắ ằ ễ ộ ự đ — 0123456789.',
                          timestamp: DateTime.now(),
                        );
                        message(r.message);
                      },
                child: Text(
                  s.printerDriver == PrinterDriver.flashLabelShare
                      ? 'Chia sẻ ảnh thử'
                      : 'In thử',
                ),
              ),
            ],
          ),
          if (p.busy) const LinearProgressIndicator(),
          for (final d in p.devices)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      '${d.macAdress} • ${d.classic ? "Classic " : ""}${d.ble ? "BLE " : ""}${d.bonded ? "Đã ghép đôi" : "Chưa ghép đôi"}',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: p.busy
                              ? null
                              : () => p.connectPrinter(d.macAdress, d.name),
                          child: Text(
                            s.printerDriver == PrinterDriver.escPos
                                ? 'Kết nối'
                                : 'Lưu mặc định',
                          ),
                        ),
                        if (d.ble)
                          TextButton(
                            onPressed: p.busy ? null : () => p.inspectDevice(d),
                            child: const Text('Đọc GATT'),
                          ),
                        if (d.classic)
                          TextButton(
                            onPressed: p.busy
                                ? null
                                : () => p.inspectDevice(
                                    PrinterDevice(
                                      name: d.name,
                                      macAdress: d.macAdress,
                                      classic: true,
                                      bonded: d.bonded,
                                    ),
                                  ),
                            child: const Text('Đọc SDP'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (p.diagnosticJson.isNotEmpty) ...[
            const Text('Chẩn đoán thiết bị (chứa địa chỉ Bluetooth):'),
            SelectableText(
              p.diagnosticJson,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
            OutlinedButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: p.diagnosticJson));
                message('Đã sao chép chẩn đoán.');
              },
              child: const Text('Sao chép JSON chẩn đoán'),
            ),
          ],
        ],
      );
    },
  );
}
