import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/models/models.dart';

void main() {
  test('formatTikTokId shows @username or numeric UID label', () {
    expect(formatTikTokId('khach_ao'), '@khach_ao');
    expect(formatTikTokId('UID 778899'), 'UID 778899');
  });
}
