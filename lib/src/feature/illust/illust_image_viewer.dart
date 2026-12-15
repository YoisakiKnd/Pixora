import 'dart:ui' show FontFeature;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigator.dart';
import '../../api/pixiv_api.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../platform/image_cache_store.dart';
import '../../widget/glass_surface.dart';
import '../../widget/operation_feedback.dart';
import '../../widget/pixiv_image.dart';
import 'download_pages_sheet.dart';

/// 点击作品图后的全屏查看器：双指 / 双击缩放原图、左右翻页、下滑关闭、
/// 单击隐藏控件，下载当前单P，长按下载按钮可选择分P下载。
class IllustImageViewer extends ConsumerStatefulWidget {
  const IllustImageViewer({
    super.key,
    required this.illust,
    this.initialPage = 0,
  });

  /// 透明路由：下滑关闭时能看到底下的详情页。
  static Route<void> route(Illust illust, {int initialPage = 0}) =>
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 200),
        reverseTransitionDuration: const Duration(milliseconds: 160),
        pageBuilder: (_, _, _) =>
            IllustImageViewer(illust: illust, initialPage: initialPage),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      );

  final Illust illust;
  final int initialPage;

  @override
  ConsumerState<IllustImageViewer> createState() => _IllustImageViewerState();
}

class _IllustImageViewerState extends ConsumerState<IllustImageViewer> {
  late int _currentPage = widget.initialPage.clamp(0, _pageCount - 1);
  late final PageController _pageController = PageController(
    initialPage: _currentPage,
  );
  bool _downloading = false;
  bool _chromeVisible = true;

  /// 当前页是否已放大。放大时禁止翻页和下滑关闭，把拖动留给平移。
  bool _zoomed = false;
  double _dismissOffset = 0;
  bool _dismissDragging = false;

  int get _pageCount => widget.illust.originalImageUrls.length;

  List<String?> get _previewUrls => widget.illust.isMultiPage
      ? [for (final page in widget.illust.metaPages) page.imageUrls.preview]
      : [widget.illust.imageUrls.preview];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _downloadCurrentPage() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    final feedback = ref.read(operationFeedbackProvider);
    final navigator = Navigator.of(context);
    feedback.pending(
      key: 'download-viewer',
      title: '正在准备原图下载',
      message: '正在加入下载队列…',
    );
    try {
      var illust = widget.illust;
      if (illust.originalImageUrls.isEmpty) {
        final detail = await ref
            .read(pixivApiProvider)
            .illust
            .detail(illust.id);
        illust = ref.read(objectPoolProvider).illusts.put(detail);
      }
      final added = await ref
          .read(downloadManagerProvider)
          .enqueueIllust(illust, pages: {_currentPage});
      if (added > 0) {
        feedback.success(
          key: 'download-viewer',
          title: '已加入下载队列',
          message: _pageCount > 1 ? '第 ${_currentPage + 1} 页原图' : '原图',
          actionLabel: '查看',
          onAction: () => AppNavigator.openDownloadsState(navigator),
        );
      } else {
        feedback.info(
          key: 'download-viewer',
          title: '该页已在下载队列或已经完成',
          actionLabel: '查看',
          onAction: () => AppNavigator.openDownloadsState(navigator),
        );
      }
    } catch (error) {
      feedback.error(
        key: 'download-viewer',
        title: '准备下载失败',
        message: operationErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _choosePages() async {
    await showDownloadPagesSheet(context, ref, widget.illust);
  }

  void _toggleChrome() => setState(() => _chromeVisible = !_chromeVisible);

  void _stepPage(int delta) {
    final next = (_currentPage + delta).clamp(0, _pageCount - 1);
    if (next == _currentPage) return;
    _pageController.animateToPage(
      next,
      duration: PixoraMotion.normal,
      curve: PixoraMotion.curve,
    );
  }

  void _jumpToPage(int index) {
    if (index == _currentPage) return;
    HapticFeedback.selectionClick();
    _pageController.animateToPage(
      index,
      duration: PixoraMotion.normal,
      curve: PixoraMotion.curve,
    );
  }

  void _onZoomChanged(bool zoomed) {
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _onDismissDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dismissDragging = true;
      _dismissOffset += details.delta.dy;
    });
  }

  void _onDismissDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_dismissOffset.abs() > 120 || velocity.abs() > 900) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _dismissDragging = false;
      _dismissOffset = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pageCount = _pageCount;
    // 下滑关闭时背景逐渐透出底下的详情页。
    final backdropOpacity = (1 - _dismissOffset.abs() / 400).clamp(0.0, 1.0);
    final chromeVisible = _chromeVisible && _dismissOffset == 0;
    final theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _stepPage(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _stepPage(1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black.withValues(alpha: backdropOpacity),
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  // 放大后把纵向拖动让给 InteractiveViewer 平移。
                  onVerticalDragUpdate: _zoomed ? null : _onDismissDragUpdate,
                  onVerticalDragEnd: _zoomed ? null : _onDismissDragEnd,
                  child: AnimatedContainer(
                    duration: _dismissDragging
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    transform: Matrix4.translationValues(0, _dismissOffset, 0),
                    child: PageView.builder(
                      controller: _pageController,
                      itemCount: pageCount,
                      // 放大后左右拖动是平移图片，不能被 PageView 抢去翻页。
                      physics: _zoomed
                          ? const NeverScrollableScrollPhysics()
                          : const PageScrollPhysics(),
                      onPageChanged: (page) => setState(() {
                        _currentPage = page;
                        _zoomed = false;
                      }),
                      itemBuilder: (context, index) => _ZoomableViewerPage(
                        previewUrl: _previewUrls[index],
                        originalUrl: widget.illust.originalImageUrls[index],
                        onTap: _toggleChrome,
                        onZoomChanged: _onZoomChanged,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !chromeVisible,
                  child: AnimatedOpacity(
                    opacity: chromeVisible ? 1 : 0,
                    duration: PixoraMotion.fast,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                        child: GlassSurface(
                          color: const Color(0x99121612),
                          borderColor: const Color(0x2EFFFFFF),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: '关闭',
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  pageCount > 1
                                      ? '${_currentPage + 1} / $pageCount · ${widget.illust.title}'
                                      : widget.illust.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '下载本页',
                                onPressed: _downloading
                                    ? null
                                    : _downloadCurrentPage,
                                icon: _downloading
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.download_rounded,
                                        color: Colors.white,
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !chromeVisible,
                  child: AnimatedOpacity(
                    opacity: chromeVisible ? 1 : 0,
                    duration: PixoraMotion.fast,
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (pageCount > 1) ...[
                              SizedBox(
                                height: 52,
                                child: Center(
                                  child: GlassSurface(
                                    color: const Color(0x99121612),
                                    borderColor: const Color(0x2EFFFFFF),
                                    borderRadius: BorderRadius.circular(
                                      PixoraRadius.panel,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 5,
                                    ),
                                    child: ListView.separated(
                                      shrinkWrap: true,
                                      scrollDirection: Axis.horizontal,
                                      itemCount: pageCount,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(width: 6),
                                      itemBuilder: (context, index) {
                                        final active = index == _currentPage;
                                        return GestureDetector(
                                          onTap: () => _jumpToPage(index),
                                          child: AnimatedContainer(
                                            duration: PixoraMotion.fast,
                                            width: 42,
                                            height: 42,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: active
                                                    ? theme.colorScheme.primary
                                                    : Colors.white24,
                                                width: active ? 2 : 1,
                                              ),
                                            ),
                                            child: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              child: PixivImage(
                                                url: _previewUrls[index],
                                                fit: BoxFit.cover,
                                                cacheWidth: 96,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            Center(
                              child: GestureDetector(
                                onLongPress: pageCount > 1 && !_downloading
                                    ? _choosePages
                                    : null,
                                child: GlassSurface(
                                  color: const Color(0xB3121612),
                                  borderColor: const Color(0x38FFFFFF),
                                  child: Material(
                                    type: MaterialType.transparency,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(
                                        PixoraRadius.pill,
                                      ),
                                      onTap: _downloading
                                          ? null
                                          : _downloadCurrentPage,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 20,
                                          vertical: 11,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.download_rounded,
                                              size: 18,
                                              color: Colors.white,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              pageCount > 1
                                                  ? '下载本页 · 长按选分P'
                                                  : '下载原图',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13.5,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 查看器单页：单击切换控件、双击放大 / 还原、双指缩放。
class _ZoomableViewerPage extends StatefulWidget {
  const _ZoomableViewerPage({
    required this.previewUrl,
    required this.originalUrl,
    required this.onTap,
    required this.onZoomChanged,
  });

  final String? previewUrl;
  final String? originalUrl;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableViewerPage> createState() => _ZoomableViewerPageState();
}

class _ZoomableViewerPageState extends State<_ZoomableViewerPage>
    with SingleTickerProviderStateMixin {
  static const _doubleTapScale = 2.5;

  final _transform = TransformationController();
  late final AnimationController _zoomAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_onZoomAnimationTick);
  Animation<Matrix4>? _zoomTween;
  Offset _doubleTapPosition = Offset.zero;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _zoomAnimation.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) {
      _zoomed = zoomed;
      widget.onZoomChanged(zoomed);
    }
  }

  void _onZoomAnimationTick() {
    final tween = _zoomTween;
    if (tween != null) _transform.value = tween.value;
  }

  void _onDoubleTap() {
    final Matrix4 target;
    if (_zoomed) {
      target = Matrix4.identity();
    } else {
      // 以双击点为中心放大：先缩放，再把双击点平移回原位置。
      const scale = _doubleTapScale;
      final point = _doubleTapPosition;
      target = Matrix4.diagonal3Values(
        scale,
        scale,
        1,
      )..setTranslationRaw(-point.dx * (scale - 1), -point.dy * (scale - 1), 0);
    }
    _zoomTween = Matrix4Tween(begin: _transform.value, end: target).animate(
      CurvedAnimation(parent: _zoomAnimation, curve: Curves.easeOutCubic),
    );
    _zoomAnimation.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.onTap,
    onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
    onDoubleTap: _onDoubleTap,
    child: InteractiveViewer(
      transformationController: _transform,
      maxScale: 6,
      child: _ViewerImage(
        previewUrl: widget.previewUrl,
        originalUrl: widget.originalUrl,
      ),
    ),
  );
}

/// 查看器单页：先渲染预览图，后台预加载原图后无缝替换，失败可重试。
class _ViewerImage extends StatefulWidget {
  const _ViewerImage({required this.previewUrl, required this.originalUrl});

  final String? previewUrl;
  final String? originalUrl;

  @override
  State<_ViewerImage> createState() => _ViewerImageState();
}

class _ViewerImageState extends State<_ViewerImage> {
  ImageProvider<Object>? _originalProvider;
  bool _originalReady = false;
  bool _originalFailed = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _loadOriginal();
  }

  @override
  void didUpdateWidget(covariant _ViewerImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.originalUrl != widget.originalUrl) _loadOriginal();
  }

  void _loadOriginal() {
    final url = widget.originalUrl;
    final attempt = ++_attempt;
    _originalProvider = null;
    _originalReady = false;
    _originalFailed = false;

    if (url == null || url.isEmpty || url == widget.previewUrl) return;

    final provider = CachedNetworkImageProvider(
      url,
      headers: PixivImage.headers,
      cacheManager: ImageCacheStore.originals,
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
    final originalReady = _originalReady && _originalProvider != null;
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (originalReady)
            Image(image: _originalProvider!, fit: BoxFit.contain)
          else
            PixivImage(url: widget.previewUrl, fit: BoxFit.contain),
          if (_originalProvider != null && !_originalReady && !_originalFailed)
            const Center(
              child: SizedBox.square(
                dimension: 32,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: Colors.white,
                ),
              ),
            ),
          if (_originalFailed)
            Center(
              child: FilledButton.tonalIcon(
                onPressed: _retry,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试原图'),
              ),
            ),
        ],
      ),
    );
  }
}
