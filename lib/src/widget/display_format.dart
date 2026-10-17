/// 界面上的数字与日期格式，保证各页口径一致。
abstract final class DisplayFormat {
  /// 中文习惯的紧凑计数：`9876` → `9876`，`12345` → `1.2万`，
  /// `123456789` → `1.2亿`。
  static String count(int value) {
    if (value < 10000) return '$value';
    if (value < 100000000) return '${_trim(value / 10000)}万';
    return '${_trim(value / 100000000)}亿';
  }

  static String _trim(double value) {
    final fixed = value >= 100
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  }

  /// `2026-10-18 21:05`，按本地时区显示。
  static String dateTime(DateTime value) {
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  /// pixiv 的作品简介 / 评论是 HTML 片段：换行转成 `\n`、去掉标签、
  /// 还原常见实体，供纯文本组件显示。
  static String plainTextFromHtml(String html) => html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-z]+);'), (match) {
        final entity = match.group(1)!;
        if (entity.startsWith('#')) {
          final hex = entity.startsWith('#x') || entity.startsWith('#X');
          final code = int.tryParse(
            entity.substring(hex ? 2 : 1),
            radix: hex ? 16 : 10,
          );
          return code == null ? match.group(0)! : String.fromCharCode(code);
        }
        return switch (entity) {
          'amp' => '&',
          'lt' => '<',
          'gt' => '>',
          'quot' => '"',
          'apos' => "'",
          'nbsp' => ' ',
          _ => match.group(0)!,
        };
      });
}
