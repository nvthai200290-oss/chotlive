import 'dart:convert';

/// Loại dòng trên phiếu in.
enum ReceiptField {
  shopName('Tên cửa hàng'),
  shopPhone('SĐT cửa hàng'),
  nickname('Tên khách (tài khoản mua)'),
  uniqueId('@ID TikTok của khách'),
  time('Ngày giờ in'),
  comment('Nội dung bình luận'),
  amount('Thành tiền'),
  footer('Lời nhắn cuối phiếu'),
  custom('Dòng tự nhập'),
  divider('Đường kẻ ngang');

  final String label;
  const ReceiptField(this.label);
}

enum ReceiptAlign { left, center, right }

/// Một dòng trên phiếu: nội dung, cỡ chữ, đậm, căn lề và vị trí.
class ReceiptLine {
  final ReceiptField field;

  /// Dòng tự nhập: chữ cố định, có thể chèn {ten} {id} {binhluan} {tien}
  /// {gio} {shop} {sdt}. Dòng dữ liệu: chữ đứng trước giá trị (vd "SĐT: ").
  final String text;
  final double size; // cỡ chữ (điểm ảnh in, 8 điểm = 1 mm)
  final bool bold;
  final ReceiptAlign align;
  final int spaceBefore; // khoảng trống phía trên dòng, điểm ảnh
  final int indent; // lùi vào từ lề trái, điểm ảnh
  final bool visible;

  const ReceiptLine({
    required this.field,
    this.text = '',
    this.size = 24,
    this.bold = false,
    this.align = ReceiptAlign.left,
    this.spaceBefore = 0,
    this.indent = 0,
    this.visible = true,
  });

  ReceiptLine copyWith({
    ReceiptField? field,
    String? text,
    double? size,
    bool? bold,
    ReceiptAlign? align,
    int? spaceBefore,
    int? indent,
    bool? visible,
  }) => ReceiptLine(
    field: field ?? this.field,
    text: text ?? this.text,
    size: size ?? this.size,
    bold: bold ?? this.bold,
    align: align ?? this.align,
    spaceBefore: spaceBefore ?? this.spaceBefore,
    indent: indent ?? this.indent,
    visible: visible ?? this.visible,
  );

  Map<String, Object> toJson() => {
    'field': field.name,
    'text': text,
    'size': size,
    'bold': bold,
    'align': align.name,
    'spaceBefore': spaceBefore,
    'indent': indent,
    'visible': visible,
  };

  static ReceiptLine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final field = ReceiptField.values.where((f) => f.name == raw['field']);
    if (field.isEmpty) return null;
    return ReceiptLine(
      field: field.first,
      text: '${raw['text'] ?? ''}',
      size: ((raw['size'] as num?)?.toDouble() ?? 24).clamp(12, 80).toDouble(),
      bold: raw['bold'] == true,
      align: ReceiptAlign.values.firstWhere(
        (a) => a.name == raw['align'],
        orElse: () => ReceiptAlign.left,
      ),
      spaceBefore: ((raw['spaceBefore'] as num?)?.toInt() ?? 0).clamp(0, 200),
      indent: ((raw['indent'] as num?)?.toInt() ?? 0).clamp(0, 300),
      visible: raw['visible'] != false,
    );
  }
}

class ReceiptTemplate {
  final List<ReceiptLine> lines;
  final int marginLeft; // lề trái/phải, điểm ảnh
  final int lineGap; // khoảng cách giữa các dòng, điểm ảnh
  final int topPad; // khoảng trắng đầu phiếu, điểm ảnh
  final int bottomPad; // khoảng trắng cuối phiếu (trước chỗ cắt), điểm ảnh
  final int cutFeedMm; // đẩy thêm giấy trước khi cắt, mm (0 = cắt sát chữ)
  const ReceiptTemplate({
    required this.lines,
    this.marginLeft = 12,
    this.lineGap = 8,
    this.topPad = 4,
    this.bottomPad = 8,
    this.cutFeedMm = 0,
  });

  /// Bố cục mặc định, giống phiếu trước khi có trình chỉnh sửa.
  static const standard = ReceiptTemplate(
    lines: [
      ReceiptLine(
        field: ReceiptField.shopName,
        size: 26,
        bold: true,
        align: ReceiptAlign.center,
      ),
      ReceiptLine(
        field: ReceiptField.shopPhone,
        text: 'SĐT: ',
        size: 20,
        align: ReceiptAlign.center,
      ),
      ReceiptLine(field: ReceiptField.nickname, size: 30, bold: true),
      ReceiptLine(field: ReceiptField.uniqueId, size: 20),
      ReceiptLine(field: ReceiptField.time, size: 18),
      ReceiptLine(field: ReceiptField.comment, size: 32, bold: true),
      ReceiptLine(
        field: ReceiptField.amount,
        text: 'THÀNH TIỀN: ',
        size: 34,
        bold: true,
      ),
      ReceiptLine(
        field: ReceiptField.footer,
        size: 18,
        align: ReceiptAlign.center,
      ),
    ],
  );

  ReceiptTemplate copyWith({
    List<ReceiptLine>? lines,
    int? marginLeft,
    int? lineGap,
    int? topPad,
    int? bottomPad,
    int? cutFeedMm,
  }) => ReceiptTemplate(
    lines: lines ?? this.lines,
    marginLeft: marginLeft ?? this.marginLeft,
    lineGap: lineGap ?? this.lineGap,
    topPad: topPad ?? this.topPad,
    bottomPad: bottomPad ?? this.bottomPad,
    cutFeedMm: cutFeedMm ?? this.cutFeedMm,
  );

  String encode() => jsonEncode({
    'lines': [for (final l in lines) l.toJson()],
    'marginLeft': marginLeft,
    'lineGap': lineGap,
    'topPad': topPad,
    'bottomPad': bottomPad,
    'cutFeedMm': cutFeedMm,
  });

  static ReceiptTemplate decode(String? raw) {
    if (raw == null || raw.isEmpty) return standard;
    try {
      final m = jsonDecode(raw) as Map;
      final lines = (m['lines'] as List? ?? const [])
          .map(ReceiptLine.fromJson)
          .whereType<ReceiptLine>()
          .toList();
      if (lines.isEmpty) return standard;
      return ReceiptTemplate(
        lines: lines,
        marginLeft: ((m['marginLeft'] as num?)?.toInt() ?? 12).clamp(0, 120),
        lineGap: ((m['lineGap'] as num?)?.toInt() ?? 8).clamp(0, 60),
        topPad: ((m['topPad'] as num?)?.toInt() ?? 4).clamp(0, 400),
        bottomPad: ((m['bottomPad'] as num?)?.toInt() ?? 8).clamp(0, 400),
        cutFeedMm: ((m['cutFeedMm'] as num?)?.toInt() ?? 0).clamp(0, 30),
      );
    } catch (_) {
      return standard;
    }
  }
}
