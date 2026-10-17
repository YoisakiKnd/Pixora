import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../platform/image_cache_store.dart';
import 'pixiv_image.dart';

/// 详情页的单页图片：缩略图 → 预览图 → 原图逐级替换。
///
/// 原图按**显示宽度**解码，而不是按原始分辨率：pixiv 原图常见 4000×6000，
/// 全尺寸解码一张就是近 100 MB 位图，多图作品往下翻几页就能把低端机撑爆。
/// 需要看细节时进全屏查看器，那里才按原尺寸解码以支持放大。
class ProgressivePixivImage extends StatefulWidget {
  const ProgressivePixivImage({
    super.key,
    required this.previewUrl,
    required this.originalUrl,
    required this.aspectRatio,
    this.placeholderUrl,
    this.adaptAspectRatio = false,
    this.fit = BoxFit.fitWidth,
  });

  final String? previewUrl;
  final String? originalUrl;

  /// 初始宽高比。图片实际比例未知时用它占位，避免加载过程中布局跳动。
  final double aspectRatio;

  /// 预览图到达前先显示的小图（通常是列表里已缓存的缩略图），
  /// 让从列表点进来时图片区域立即有内容，而不是一块灰底。
  final String? placeholderUrl;

  /// 预览图解码后改用它的真实比例。pixiv 只返回首页尺寸，多图作品后续页
  /// 的比例可能不同，按首页比例显示会被裁切或留边。
  final bool adaptAspectRatio;
  final BoxFit fit;

  @override
  State<ProgressivePixivImage> createState() => _ProgressivePixivImageState();
}

class _ProgressivePixivImageState extends State<ProgressivePixivImage> {
  /// 解码宽度的取整步长，避免窗口缩放时每个像素都换一次 provider。
  static const _widthBucket = 256;

  ImageProvider<Object>? _originalProvider;
  bool _originalReady = false;
  bool _originalFailed = false;
  int _attempt = 0;
  int _decodeWidth = 0;

  double? _measuredRatio;
  ImageStream? _previewStream;
  ImageStreamListener? _previewListener;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final needed =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .ceil();
    final bucketed =
        ((needed + _widthBucket - 1) ~/ _widthBucket) * _widthBucket;
    // 只在需要更大尺寸时重新解码；窗口变窄沿用已解码的大图即可。
    if (bucketed > _decodeWidth) {
      _decodeWidth = bucketed;
      _loadOriginal();
    }
    _measurePreview();
  }

  @override
  void didUpdateWidget(covariant ProgressivePixivImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.originalUrl != widget.originalUrl) {
      _loadOriginal();
    }
    if (oldWidget.previewUrl != widget.previewUrl) {
      _measuredRatio = null;
      _measurePreview();
    }
  }

  @override
  void dispose() {
    _stopMeasuring();
    super.dispose();
  }

  void _measurePreview() {
    final url = widget.previewUrl;
    if (!widget.adaptAspectRatio || url == null || url.isEmpty) return;
    if (_measuredRatio != null || _previewStream != null) return;
    final stream = CachedNetworkImageProvider(
      url,
      headers: PixivImage.headers,
      cacheManager: ImageCacheStore.thumbnails,
    ).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener((info, _) {
      final image = info.image;
      if (image.height > 0 && mounted) {
        final ratio = image.width / image.height;
        if ((ratio - widget.aspectRatio).abs() > 0.01) {
          setState(() => _measuredRatio = ratio);
        }
      }
      _stopMeasuring();
    }, onError: (_, _) => _stopMeasuring());
    _previewStream = stream;
    _previewListener = listener;
    stream.addListener(listener);
  }

  void _stopMeasuring() {
    final listener = _previewListener;
    if (listener != null) _previewStream?.removeListener(listener);
    _previewListener = null;
    _previewStream = null;
  }

  void _loadOriginal() {
    final url = widget.originalUrl;
    final attempt = ++_attempt;
    _originalProvider = null;
    _originalReady = false;
    _originalFailed = false;

    if (url == null || url.isEmpty || url == widget.previewUrl) {
      return;
    }
    if (_decodeWidth == 0) return;

    final provider = ResizeImage(
      CachedNetworkImageProvider(
        url,
        headers: PixivImage.headers,
        cacheManager: ImageCacheStore.originals,
      ),
      width: _decodeWidth,
    );
    _originalProvider = provider;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || attempt != _attempt) return;
      precacheImage(provider, context).then(
        (_) {
          if (mounted && attempt == _attempt) {
            setState(() => _originalReady = true);
          }
        },
        onError: (_) {
          if (mounted && attempt == _attempt) {
            setState(() => _originalFailed = true);
          }
        },
      );
    });
  }

  void _retry() => setState(_loadOriginal);

  @override
  Widget build(BuildContext context) {
    final base = _measuredRatio ?? widget.aspectRatio;
    final ratio = base <= 0 ? 1.0 : base;
    final placeholderUrl = widget.placeholderUrl;
    return AspectRatio(
      aspectRatio: ratio,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (placeholderUrl != null && placeholderUrl != widget.previewUrl)
            CachedNetworkImage(
              imageUrl: widget.previewUrl ?? '',
              httpHeaders: PixivImage.headers,
              cacheManager: ImageCacheStore.thumbnails,
              fit: widget.fit,
              fadeInDuration: const Duration(milliseconds: 180),
              fadeOutDuration: Duration.zero,
              placeholder: (_, _) =>
                  PixivImage(url: placeholderUrl, fit: widget.fit),
              errorWidget: (_, _, _) =>
                  PixivImage(url: placeholderUrl, fit: widget.fit),
            )
          else
            PixivImage(url: widget.previewUrl, fit: widget.fit),
          if (_originalProvider case final provider?)
            AnimatedOpacity(
              opacity: _originalReady ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: Image(
                image: provider,
                fit: widget.fit,
                gaplessPlayback: true,
              ),
            ),
          if (_originalProvider != null && !_originalReady && !_originalFailed)
            Positioned(
              right: 10,
              bottom: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(width: 7),
                      Text(
                        '原图加载中…',
                        style: TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_originalFailed)
            Positioned(
              right: 10,
              bottom: 10,
              child: FilledButton.tonalIcon(
                onPressed: _retry,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试原图'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
