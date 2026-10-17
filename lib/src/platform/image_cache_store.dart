import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

/// 图片磁盘缓存。
///
/// 缩略图与原图**分开两个缓存池**：`DefaultCacheManager` 只有 200 条上限，
/// 原图（单张常见 3~10 MB）和列表缩略图（几十 KB）混在一起时，看几张原图
/// 就会把上百张缩略图挤出去，回到列表又要重新下载；同时 200 张原图能吃掉
/// 上 GB 的磁盘。拆开后两边各按自己的体量设上限。
abstract final class ImageCacheStore {
  static const _thumbnailKey = 'pixora_thumbnails';
  static const _originalKey = 'pixora_originals';

  /// 列表卡片、头像、详情预览图。条目小、复用率高，可以多留。
  static final thumbnails = CacheManager(
    Config(
      _thumbnailKey,
      stalePeriod: const Duration(days: 14),
      maxNrOfCacheObjects: 2000,
    ),
  );

  /// 原图。体积大、复用率低（基本只在详情页 → 查看器之间复用），少留。
  static final originals = CacheManager(
    Config(
      _originalKey,
      stalePeriod: const Duration(days: 7),
      maxNrOfCacheObjects: 60,
    ),
  );

  /// 两个缓存池在磁盘上占用的字节数。
  ///
  /// flutter_cache_manager 把文件放在 `<临时目录>/<key>/` 下；索引库很小，忽略。
  static Future<int> diskUsageBytes() async {
    final temp = await getTemporaryDirectory();
    var total = 0;
    for (final key in const [_thumbnailKey, _originalKey]) {
      total += await _directorySize(Directory('${temp.path}/$key'));
    }
    return total;
  }

  /// 清空磁盘缓存与内存中已解码的图片。
  static Future<void> clear() async {
    await Future.wait([
      thumbnails.emptyCache(),
      originals.emptyCache(),
      // 旧版本所有图片都走默认缓存池，一并清掉。
      DefaultCacheManager().emptyCache(),
    ]);
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  /// 旧版本留在默认缓存池里的图片不会再被读取，只占磁盘。
  static Future<void> purgeLegacyCache() => DefaultCacheManager().emptyCache();

  static Future<int> _directorySize(Directory directory) async {
    if (!await directory.exists()) return 0;
    var total = 0;
    try {
      await for (final entity in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          try {
            total += await entity.length();
          } on FileSystemException {
            // 统计期间文件可能正被淘汰。
          }
        }
      }
    } on FileSystemException {
      return total;
    }
    return total;
  }
}

/// 字节数的人类可读形式，如 `12.3 MB`。
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unit]}';
}
