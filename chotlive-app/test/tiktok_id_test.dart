import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/models/models.dart';
import 'package:chotlive/services/comment_source.dart';

void main() {
  test('formatTikTokId shows only @username, never technical ids', () {
    expect(formatTikTokId('khach_ao'), '@khach_ao');
    expect(formatTikTokId('UID 778899'), '');
    expect(formatTikTokId(''), '');
    expect(formatTikTokId('MS4wLjABAAAAxyz'), '');
    expect(withTikTokId('Khách', ''), 'Khách');
    expect(withTikTokId('Khách', 'abc'), 'Khách (@abc)');
  });

  test('pickTikTokUsername rejects sec_uid and numeric ids', () {
    expect(
      pickTikTokUsername(['MS4wLjABAAAAabcdefghijk', 'thaonguyenstore']),
      'thaonguyenstore',
    );
    expect(pickTikTokUsername(['7123456789012345678']), '');
    expect(pickTikTokUsername(['@shop.vn']), 'shop.vn');
    expect(pickTikTokUsername(['']), '');
  });

  test('cleanTikTokId accepts every input form', () {
    for (final input in [
      'thaonguyenstore',
      '@thaonguyenstore',
      'https://www.tiktok.com/@thaonguyenstore',
      'https://www.tiktok.com/@thaonguyenstore/live',
      'tiktok.com/@thaonguyenstore',
      ' @thaonguyenstore ',
    ]) {
      expect(cleanTikTokId(input), 'thaonguyenstore', reason: input);
    }
    expect(
      cleanTikTokId('https://www.tiktok.com/@shop.vn/live?x=1'),
      'shop.vn',
    );
  });

  test('pickAvatarUrl takes the first non-heic avatar link', () {
    expect(
      pickAvatarUrl({
        'avatarThumb': {
          'urlList': [
            'https://p16.tiktokcdn.com/a.heic',
            'https://p16.tiktokcdn.com/a.webp',
          ],
        },
      }),
      'https://p16.tiktokcdn.com/a.webp',
    );
    expect(pickAvatarUrl({}), '');
  });
}
