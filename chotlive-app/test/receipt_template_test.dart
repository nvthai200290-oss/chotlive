import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/models/receipt_template.dart';
import 'package:chotlive/services/printer_types.dart';
import 'package:chotlive/services/receipt_renderer.dart';

const data = ReceiptData(
  shopName: 'SHOP',
  shopPhone: '0909',
  nickname: 'An',
  uniqueId: 'an.vn',
  comment: 'chốt 10',
  footer: 'Cảm ơn',
  time: '17/12/2026 11:00:00',
  fontScale: 1,
  amount: 10000,
);

void main() {
  test('template survives save/load and bad data falls back', () {
    final t = ReceiptTemplate.standard.copyWith(
      marginLeft: 20,
      lines: [
        const ReceiptLine(
          field: ReceiptField.custom,
          text: 'Khách {ten} ({id}) mua {tien}',
          size: 40,
          bold: true,
          align: ReceiptAlign.right,
          spaceBefore: 10,
          indent: 8,
        ),
        const ReceiptLine(field: ReceiptField.divider, visible: false),
      ],
    );
    final back = ReceiptTemplate.decode(t.encode());
    expect(back.marginLeft, 20);
    expect(back.lines.length, 2);
    expect(back.lines.first.align, ReceiptAlign.right);
    expect(back.lines.first.size, 40);
    expect(back.lines.last.visible, false);
    expect(
      ReceiptTemplate.decode('not json').lines.length,
      ReceiptTemplate.standard.lines.length,
    );
  });

  test('line text fills buyer data and placeholders', () {
    expect(
      receiptLineText(
        const ReceiptLine(
          field: ReceiptField.custom,
          text: 'Khách {ten} ({id}) mua {tien}',
        ),
        data,
      ),
      'Khách An (@an.vn) mua 10.000đ',
    );
    expect(
      receiptLineText(
        const ReceiptLine(field: ReceiptField.shopPhone, text: 'SĐT: '),
        data,
      ),
      'SĐT: 0909',
    );
    expect(
      receiptLineText(
        const ReceiptLine(field: ReceiptField.uniqueId),
        const ReceiptData(
          shopName: '',
          shopPhone: '',
          nickname: 'B',
          uniqueId: '',
          comment: 'x',
          footer: '',
          time: '',
          fontScale: 1,
        ),
      ),
      '',
    );
  });

  test('bigger font and extra spacing make a longer receipt', () async {
    final small = await ReceiptRenderer().render(data, 576);
    final big = await ReceiptRenderer().render(
      ReceiptData(
        shopName: data.shopName,
        shopPhone: data.shopPhone,
        nickname: data.nickname,
        uniqueId: data.uniqueId,
        comment: data.comment,
        footer: data.footer,
        time: data.time,
        fontScale: 1,
        amount: data.amount,
        template: ReceiptTemplate.standard.copyWith(
          lines: [
            for (final l in ReceiptTemplate.standard.lines)
              l.copyWith(size: l.size * 1.5, spaceBefore: 10),
          ],
        ),
      ),
      576,
    );
    expect(big.height, greaterThan(small.height));
    expect(big.width, 576);
  });

  test('calibration ticket spans the full print width', () async {
    final img = await ReceiptRenderer().render(
      const ReceiptData(
        shopName: '',
        shopPhone: '',
        nickname: '',
        uniqueId: '',
        comment: '',
        footer: '',
        time: '',
        fontScale: 1,
        calibration: true,
      ),
      576,
    );
    expect(img.width, 576);
    expect(img.height, 360);
  });

  test('top/bottom padding controls receipt length', () async {
    Future<int> h(int top, int bottom) async => (await ReceiptRenderer().render(
      ReceiptData(
        shopName: 'S',
        shopPhone: '',
        nickname: 'A',
        uniqueId: '',
        comment: 'x',
        footer: '',
        time: '',
        fontScale: 1,
        template: ReceiptTemplate.standard.copyWith(
          topPad: top,
          bottomPad: bottom,
        ),
      ),
      576,
    )).height;
    expect(await h(40, 40) - await h(0, 0), 80);
  });
}
