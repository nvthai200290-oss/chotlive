import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
// Keep compatibility with Flutter before the Material package split.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../models/receipt_template.dart';
import '../services/printer_service.dart';
import '../services/printer_types.dart';
import '../services/receipt_renderer.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';

/// Chỉnh sửa phiếu in: nội dung, cỡ chữ, vị trí từng dòng, xem trước trực tiếp.
class ReceiptEditor extends StatefulWidget {
  final SettingsService settings;
  final PrinterService? printer;
  const ReceiptEditor({super.key, required this.settings, this.printer});
  @override
  State<ReceiptEditor> createState() => _ReceiptEditorState();
}

class _ReceiptEditorState extends State<ReceiptEditor> {
  late final TextEditingController _shop, _phone, _footer;
  late List<ReceiptLine> _lines;
  late List<int> _keys; // khóa cố định cho từng dòng khi kéo/sửa
  int _nextKey = 0;
  late int _margin, _gap, _top, _bottom, _cutFeed;
  late double _scale;
  Uint8List? _preview;
  int _previewHeight = 0;
  String _previewError = '';
  Timer? _debounce;
  int _renderSeq = 0;

  int get _widthDots => widget.settings.paperWidthMm == 80 ? 576 : 384;

  @override
  void initState() {
    super.initState();
    final s = widget.settings;
    _shop = TextEditingController(text: s.shopName);
    _phone = TextEditingController(text: s.shopPhone);
    _footer = TextEditingController(text: s.shopFooter);
    _load(s.receiptTemplate);
    _scale = s.fontScale;
    for (final c in [_shop, _phone, _footer]) {
      c.addListener(_schedulePreview);
    }
    _renderPreview();
  }

  void _load(ReceiptTemplate t) {
    _lines = List.of(t.lines);
    _keys = [for (final _ in t.lines) _nextKey++];
    _margin = t.marginLeft;
    _gap = t.lineGap;
    _top = t.topPad;
    _bottom = t.bottomPad;
    _cutFeed = t.cutFeedMm;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _shop.dispose();
    _phone.dispose();
    _footer.dispose();
    super.dispose();
  }

  ReceiptTemplate get _template => ReceiptTemplate(
    lines: _lines,
    marginLeft: _margin,
    lineGap: _gap,
    topPad: _top,
    bottomPad: _bottom,
    cutFeedMm: _cutFeed,
  );

  ReceiptData get _sample => ReceiptData(
    shopName: _shop.text.trim(),
    shopPhone: _phone.text.trim(),
    nickname: 'Nguyễn Văn An',
    uniqueId: 'nguyenvanan',
    comment: 'chốt 10 áo size M',
    footer: _footer.text.trim(),
    time: formatFullDateTime(DateTime.now()),
    fontScale: _scale,
    amount: 10000,
    template: _template,
  );

  void _changed() {
    setState(() {});
    _schedulePreview();
  }

  void _schedulePreview() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _renderPreview);
  }

  Future<void> _renderPreview() async {
    final seq = ++_renderSeq;
    try {
      final img = await ReceiptRenderer().render(_sample, _widthDots);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final h = img.height;
      img.dispose();
      if (!mounted || seq != _renderSeq) return;
      setState(() {
        _preview = png?.buffer.asUint8List();
        _previewHeight = h;
        _previewError = '';
      });
    } catch (e) {
      if (!mounted || seq != _renderSeq) return;
      setState(() => _previewError = '$e');
    }
  }

  Future<void> _save({bool quiet = false}) async {
    final s = widget.settings;
    await s.saveTemplateSettings(
      newShopName: _shop.text,
      newShopPhone: _phone.text,
      newShopFooter: _footer.text,
      newFontScale: _scale,
    );
    await s.saveReceiptTemplate(_template);
    if (!quiet && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Đã lưu mẫu phiếu.')));
    }
  }

  Future<void> _printTest() async {
    final printer = widget.printer;
    if (printer == null) return;
    await _save(quiet: true);
    final ok = await printer.enqueueTicketPrint(
      nickname: 'Nguyễn Văn An',
      uniqueId: 'nguyenvanan',
      comment: 'chốt 10 áo size M',
      amount: 10000,
      timestamp: DateTime.now(),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Đã lưu và gửi phiếu in thử.'
                : 'Đã lưu, nhưng chưa in được: ${printer.statusMessage}',
          ),
        ),
      );
    }
  }

  Future<void> _printCalibration() async {
    final printer = widget.printer;
    if (printer == null) return;
    await _save(quiet: true);
    final ok = await printer.printCalibration();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Đã in phiếu căn lề. Xem hướng dẫn đọc phiếu bên dưới.'
                : 'Chưa in được: ${printer.statusMessage}',
          ),
        ),
      );
    }
  }

  Future<void> _addLine() async {
    final field = await showDialog<ReceiptField>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Thêm dòng'),
        children: [
          for (final f in ReceiptField.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, f),
              child: Text(f.label),
            ),
        ],
      ),
    );
    if (field == null) return;
    _keys.add(_nextKey++);
    _lines.add(
      ReceiptLine(
        field: field,
        text: field == ReceiptField.custom ? 'Nội dung tự nhập' : '',
        size: field == ReceiptField.divider ? 20 : 24,
      ),
    );
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final mm = (_previewHeight / 8).round();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Khổ giấy: ${widget.settings.paperWidthMm} mm, vùng in rộng '
              '${_widthDots ~/ 8} mm ($_widthDots điểm). '
              'Chiều dài phiếu tự co giãn theo nội dung: phiếu mẫu dưới đây '
              'dài khoảng $mm mm, cộng thêm khoảng 20 mm đẩy giấy qua dao cắt.',
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'XEM TRƯỚC (dữ liệu mẫu)',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
            ),
            child: _previewError.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _previewError,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  )
                : _preview == null
                ? const SizedBox(
                    height: 120,
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Image.memory(_preview!, gaplessPlayback: true),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'THÔNG TIN CỬA HÀNG',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _shop,
          decoration: const InputDecoration(labelText: 'Tên cửa hàng'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _phone,
          decoration: const InputDecoration(labelText: 'Số điện thoại'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _footer,
          decoration: const InputDecoration(labelText: 'Lời nhắn cuối phiếu'),
        ),
        const SizedBox(height: 12),
        _slider(
          'Phóng to/thu nhỏ toàn bộ chữ: ${(_scale * 100).round()}%',
          _scale,
          0.6,
          1.6,
          10,
          (v) => _scale = v,
        ),
        _slider(
          'Lề trái/phải: $_margin điểm (${(_margin / 8).toStringAsFixed(1)} mm)',
          _margin.toDouble(),
          0,
          80,
          16,
          (v) => _margin = v.round(),
        ),
        _slider(
          'Khoảng cách giữa các dòng: $_gap điểm',
          _gap.toDouble(),
          0,
          40,
          20,
          (v) => _gap = v.round(),
        ),
        const SizedBox(height: 8),
        const Text(
          'KHOẢNG TRẮNG TRÊN / DƯỚI VÀ CẮT GIẤY',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        _slider(
          'Khoảng trắng đầu phiếu: ${(_top / 8).toStringAsFixed(1)} mm',
          _top.toDouble(),
          0,
          80,
          20,
          (v) => _top = v.round(),
        ),
        _slider(
          'Khoảng trắng cuối phiếu: ${(_bottom / 8).toStringAsFixed(1)} mm',
          _bottom.toDouble(),
          0,
          80,
          20,
          (v) => _bottom = v.round(),
        ),
        _slider(
          'Đẩy thêm giấy trước khi cắt: $_cutFeed mm'
          '${_cutFeed == 0 ? ' (cắt sát chữ)' : ''}',
          _cutFeed.toDouble(),
          0,
          20,
          20,
          (v) => _cutFeed = v.round(),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'KIỂM TRA GIẤY IN RA',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  '1. Bấm IN PHIẾU CĂN LỀ. Máy in ra một khung đen có vạch '
                  'mỗi 10 mm.\n'
                  '2. Khung đen là mép vùng in. Nếu khung lệch hẳn về một bên, '
                  'tăng "Lề trái/phải" hoặc dùng "Lùi vào" cho từng dòng.\n'
                  '3. Nét đứt dọc là lề chữ hiện tại. Muốn chữ sát mép hơn thì '
                  'giảm "Lề trái/phải".\n'
                  '4. Khoảng trắng phía trên chữ khoảng 1,5 cm là khoảng cách cố '
                  'định từ đầu in tới dao cắt của máy, app không bỏ được. '
                  'Khoảng trắng phía dưới chỉnh bằng "Khoảng trắng cuối phiếu" '
                  'và "Đẩy thêm giấy trước khi cắt".\n'
                  '5. Chỉnh xong bấm LƯU & IN THỬ để xem phiếu thật.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: widget.printer == null ? null : _printCalibration,
                  icon: const Icon(Icons.straighten_rounded),
                  label: const Text('IN PHIẾU CĂN LỀ'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(
              child: Text(
                'CÁC DÒNG TRÊN PHIẾU (giữ ≡ và kéo để đổi vị trí)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            TextButton.icon(
              onPressed: _addLine,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Thêm dòng'),
            ),
          ],
        ),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: (from, to) {
            final l = _lines.removeAt(from);
            _lines.insert(to, l);
            _keys.insert(to, _keys.removeAt(from));
            _changed();
          },
          children: [for (var i = 0; i < _lines.length; i++) _lineCard(i)],
        ),
        const SizedBox(height: 8),
        const Text(
          'Dòng tự nhập có thể chèn: {ten} tên khách, {id} @ID, '
          '{binhluan} bình luận, {tien} thành tiền, {gio} ngày giờ, '
          '{shop} tên cửa hàng, {sdt} số điện thoại.',
          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save_rounded),
                label: const Text('LƯU MẪU'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: widget.printer == null ? null : _printTest,
                icon: const Icon(Icons.print_rounded),
                label: const Text('LƯU & IN THỬ'),
              ),
            ),
          ],
        ),
        TextButton(
          onPressed: () {
            _load(ReceiptTemplate.standard);
            _scale = 1.0;
            _changed();
          },
          child: const Text('Khôi phục bố cục mặc định'),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    int divisions,
    void Function(double) set,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        onChanged: (v) {
          set(v);
          _changed();
        },
      ),
    ],
  );

  void _update(int i, ReceiptLine l) {
    _lines[i] = l;
    _changed();
  }

  Widget _lineCard(int i) {
    final l = _lines[i];
    final isText = l.field != ReceiptField.divider;
    return Card(
      key: ValueKey('line_${_keys[i]}'),
      child: ExpansionTile(
        leading: ReorderableDragStartListener(
          index: i,
          child: const Icon(Icons.drag_handle_rounded),
        ),
        title: Text(
          l.field == ReceiptField.custom && l.text.isNotEmpty
              ? l.text
              : l.field.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            decoration: l.visible ? null : TextDecoration.lineThrough,
          ),
        ),
        subtitle: Text(
          isText
              ? 'Cỡ ${l.size.round()} • ${l.bold ? 'đậm • ' : ''}'
                    '${_alignLabel(l.align)}${l.visible ? '' : ' • đang ẩn'}'
              : 'Dày ${(l.size / 10).clamp(1, 8).round()} điểm',
        ),
        trailing: Switch(
          value: l.visible,
          onChanged: (v) => _update(i, l.copyWith(visible: v)),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          if (isText)
            TextFormField(
              key: ValueKey('text_${_keys[i]}'),
              initialValue: l.text,
              decoration: InputDecoration(
                labelText: l.field == ReceiptField.custom
                    ? 'Nội dung tự nhập'
                    : 'Chữ đứng trước (vd "SĐT: ", để trống nếu không cần)',
              ),
              onChanged: (v) {
                _lines[i] = _lines[i].copyWith(text: v);
                _schedulePreview();
              },
            ),
          _slider(
            isText ? 'Cỡ chữ: ${l.size.round()}' : 'Độ dày đường kẻ',
            l.size,
            12,
            80,
            34,
            (v) => _lines[i] = _lines[i].copyWith(size: v.roundToDouble()),
          ),
          if (isText)
            Row(
              children: [
                const Text('Đậm'),
                Switch(
                  value: l.bold,
                  onChanged: (v) => _update(i, l.copyWith(bold: v)),
                ),
                const Spacer(),
                SegmentedButton<ReceiptAlign>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ReceiptAlign.left,
                      icon: Icon(Icons.format_align_left_rounded),
                    ),
                    ButtonSegment(
                      value: ReceiptAlign.center,
                      icon: Icon(Icons.format_align_center_rounded),
                    ),
                    ButtonSegment(
                      value: ReceiptAlign.right,
                      icon: Icon(Icons.format_align_right_rounded),
                    ),
                  ],
                  selected: {l.align},
                  onSelectionChanged: (s) =>
                      _update(i, l.copyWith(align: s.first)),
                ),
              ],
            ),
          _slider(
            'Khoảng trống phía trên: ${l.spaceBefore} điểm',
            l.spaceBefore.toDouble(),
            0,
            120,
            24,
            (v) => _lines[i] = _lines[i].copyWith(spaceBefore: v.round()),
          ),
          _slider(
            'Lùi vào từ lề trái: ${l.indent} điểm',
            l.indent.toDouble(),
            0,
            200,
            20,
            (v) => _lines[i] = _lines[i].copyWith(indent: v.round()),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Lên trên',
                onPressed: i == 0
                    ? null
                    : () {
                        _lines.insert(i - 1, _lines.removeAt(i));
                        _keys.insert(i - 1, _keys.removeAt(i));
                        _changed();
                      },
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
              IconButton(
                tooltip: 'Xuống dưới',
                onPressed: i == _lines.length - 1
                    ? null
                    : () {
                        _lines.insert(i + 1, _lines.removeAt(i));
                        _keys.insert(i + 1, _keys.removeAt(i));
                        _changed();
                      },
                icon: const Icon(Icons.arrow_downward_rounded),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () {
                  _lines.removeAt(i);
                  _keys.removeAt(i);
                  _changed();
                },
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.error,
                ),
                label: const Text(
                  'Xóa dòng',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _alignLabel(ReceiptAlign a) => switch (a) {
    ReceiptAlign.left => 'căn trái',
    ReceiptAlign.center => 'căn giữa',
    ReceiptAlign.right => 'căn phải',
  };
}
