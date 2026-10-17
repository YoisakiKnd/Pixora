import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/src/feature/search/pixiv_search_input.dart';
import 'package:pixora/src/widget/display_format.dart';

void main() {
  group('DisplayFormat.count', () {
    test('一万以下原样显示', () {
      expect(DisplayFormat.count(0), '0');
      expect(DisplayFormat.count(9999), '9999');
    });

    test('万 / 亿保留一位小数，整数不带 .0', () {
      expect(DisplayFormat.count(10000), '1万');
      expect(DisplayFormat.count(12345), '1.2万');
      expect(DisplayFormat.count(1234567), '123万');
      expect(DisplayFormat.count(123456789), '1.2亿');
    });
  });

  group('DisplayFormat.plainTextFromHtml', () {
    test('换行、标签与实体', () {
      expect(
        DisplayFormat.plainTextFromHtml(
          'A<br />B &amp; <a href="x">C</a> &lt;3&gt; &#12354;&#x3044;',
        ),
        'A\nB & C <3> あい',
      );
    });

    test('未知实体原样保留', () {
      expect(DisplayFormat.plainTextFromHtml('&unknown;'), '&unknown;');
    });
  });

  group('PixivSearchInput.splitLastToken', () {
    test('单个词', () {
      expect(PixivSearchInput.splitLastToken('miku'), ('', 'miku'));
    });

    test('多个标签只取最后一个，前缀保留分隔空格', () {
      expect(PixivSearchInput.splitLastToken('初音ミク オリ'), ('初音ミク ', 'オリ'));
    });

    test('末尾是空格时没有待补全的词', () {
      expect(PixivSearchInput.splitLastToken('miku '), ('miku ', ''));
    });

    test('全角空格同样视为分隔', () {
      expect(PixivSearchInput.splitLastToken('初音ミク　オリ'), ('初音ミク　', 'オリ'));
    });
  });
}
