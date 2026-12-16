import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/models/models.dart';
import 'package:chotlive/services/comment_source.dart';

void main() {
  test('formatTikTokId shows @username or numeric UID label', () {
    expect(formatTikTokId('khach_ao'), '@khach_ao');
    expect(formatTikTokId('UID 778899'), 'UID 778899');
  });

  test('cleanTikTokId accepts @id and profile/live links', () {
    expect(cleanTikTokId(' @thaonguyenstore '), 'thaonguyenstore');
    expect(
      cleanTikTokId('https://www.tiktok.com/@shop.vn/live?x=1'),
      'shop.vn',
    );
    expect(cleanTikTokId('shop_vn'), 'shop_vn');
  });
}
