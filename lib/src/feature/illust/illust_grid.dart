import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import '../../app/app_navigator.dart';
import '../../api/pixiv_api.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../data/settings/settings_controller.dart';
import '../../widget/glass_surface.dart';
import '../../widget/operation_feedback.dart';
import '../../widget/pixora_colors.dart';
import '../../widget/pixora_primitives.dart';
import '../../widget/pixiv_image.dart';
import '../../widget/scroll_to_top.dart';
import '../../widget/user_hint.dart';
import 'bookmark_toggle.dart';
import 'illust_actions_sheet.dart';

class IllustGridView extends ConsumerStatefulWidget {
  const IllustGridView({
    super.key,
    required this.createPaginator,
    this.emptyHint = '这里什么都没有',
    this.dimWhen,
    this.dimLabel,
    this.appendBookmarkedToEnd = false,
    this.keepAlive = false,
    this.bottomPadding = 16,
  });

  final Paginator<Illust> Function(PixivApi api) createPaginator;
  final String emptyHint;
  final bool Function(Illust illust)? dimWhen;
  final String Function(Illust illust)? dimLabel;
  final bool appendBookmarkedToEnd;

  /// 在 TabBarView 等会销毁离屏子页的容器里保持状态：切换标签时保留已加载
  /// 内容，不重新请求；用户可用下拉刷新手动更新。
  final bool keepAlive;

  /// 底部额外留白，用于给移动端悬浮导航胶囊留出空间。
  final double bottomPadding;

  static const filteredMaskAsset = 'assets/illust_mask.webp';

  @override
  ConsumerState<IllustGridView> createState() => _IllustGridViewState();
}

class _IllustGridViewState extends ConsumerState<IllustGridView>
    with AutomaticKeepAliveClientMixin {
  late final Paginator<Illust> _paginator;
  final _scrollController = ScrollController();
  final _refreshKey = GlobalKey<RefreshIndicatorState>();

  /// 滚得足够远时显示「回到顶部」。单独用 notifier，滚动时不重建整个网格。
  final _showBackToTop = ValueNotifier<bool>(false);
  ScrollToTopController? _scrollToTop;
  final List<Illust> _appendedBookmarks = [];

  /// 已并入对象池的作品 id。用于让 [_absorbIntoPool] 只处理增量。
  final Set<int> _absorbedIds = <int>{};
  Object? _error;
  bool _initialLoading = true;

  @override
  bool get wantKeepAlive => widget.keepAlive;

  @override
  void initState() {
    super.initState();
    _paginator = widget.createPaginator(ref.read(pixivApiProvider));
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scrollToTop = ScrollToTopScope.maybeOf(context);
    if (scrollToTop != _scrollToTop) {
      _scrollToTop?.removeListener(_onScrollToTop);
      _scrollToTop = scrollToTop?..addListener(_onScrollToTop);
    }
  }

  @override
  void dispose() {
    _scrollToTop?.removeListener(_onScrollToTop);
    _scrollController.dispose();
    _showBackToTop.dispose();
    super.dispose();
  }

  /// 已在顶部 → 刷新；否则滚回顶部。
  void _onScrollToTop() {
    if (!_scrollController.hasClients) {
      if (!_initialLoading) _load();
      return;
    }
    if (_scrollController.offset <= 8) {
      _refreshKey.currentState?.show();
    } else {
      _scrollToStart();
    }
  }

  Future<void> _scrollToStart() async {
    final position = _scrollController.position;
    // 离顶部很远时先跳到近处再动画，避免一路滚过几百张卡片逐个构建。
    final jumpTo = position.viewportDimension * 2;
    if (position.pixels > jumpTo) _scrollController.jumpTo(jumpTo);
    await _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      final position = _scrollController.position;
      _showBackToTop.value = position.pixels > position.viewportDimension * 2.5;
    }
    if (_error == null &&
        _scrollController.hasClients &&
        _scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 600) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    final refreshing = _paginator.hasStarted;
    setState(() {
      _initialLoading = _paginator.isEmpty;
      _error = null;
    });
    try {
      await _paginator.refresh();
      // await 期间 widget 可能已被 dispose（切标签 / 切账号 / 返回）。
      // 此时访问 ref 会抛「Cannot use ref after dispose」，必须先挡住。
      if (!mounted) return;
      _appendedBookmarks.clear();
      // 刷新后分页器是全新的一批，重新走一遍并入；内容未变的条目会被
      // mergeWith 的引用相等短路，不会触发通知。
      _absorbedIds.clear();
      _absorbIntoPool();
      if (refreshing) {
        ref
            .read(operationFeedbackProvider)
            .success(key: 'grid-refresh', title: '内容已刷新');
      }
    } catch (error) {
      if (!mounted) return;
      _error = error;
      if (!_paginator.isEmpty) {
        ref
            .read(operationFeedbackProvider)
            .error(
              key: 'grid-refresh',
              title: '刷新失败',
              message: operationErrorMessage(error),
            );
      }
    } finally {
      if (mounted) setState(() => _initialLoading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_paginator.isLoading || !_paginator.hasMore) return;
    try {
      await _paginator.loadMore();
      if (!mounted) return;
      _absorbIntoPool();
      setState(() {});
    } catch (error) {
      if (!mounted) return;
      _error = error;
      setState(() {});
    }
  }

  /// 把分页器里的作品并入对象池。
  ///
  /// 只 put 本次新增的条目：全量重 put 虽因 [Illust.mergeWith] 的引用相等短路
  /// 而不会触发通知，但每次 loadMore 仍会遍历整个已加载列表并构造合并结果。
  /// 用 [_absorbedIds] 过滤，把开销压到增量。
  void _absorbIntoPool() {
    final pool = ref.read(objectPoolProvider).illusts;
    for (final item in _paginator.items) {
      if (_absorbedIds.add(item.id)) pool.put(item);
    }
  }

  void _appendBookmarked(Illust illust) {
    if (_paginator.items.any((item) => item.id == illust.id) ||
        _appendedBookmarks.any((item) => item.id == illust.id)) {
      return;
    }
    setState(() => _appendedBookmarks.add(illust));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_initialLoading) {
      return const IllustGridSkeleton();
    }
    if (_error != null && _paginator.isEmpty) {
      return _ErrorView(error: _error!, onRetry: _load);
    }
    if (_paginator.isEmpty) {
      return _CenteredHint(
        icon: Icons.inbox_outlined,
        text: widget.emptyHint,
        onRetry: _load,
      );
    }

    final mute = ref.watch(muteStoreProvider);
    final allItems = [..._paginator.items, ..._appendedBookmarks];
    final items = mute.isEmpty
        ? allItems
        : allItems.where(mute.notMuted).toList();
    final hiddenByMute = allItems.length - items.length;

    if (items.isEmpty && hiddenByMute > 0) {
      return _CenteredHint(
        icon: Icons.visibility_off_outlined,
        text: '这一页的 $hiddenByMute 条内容都被你屏蔽了',
        onRetry: _loadMore,
      );
    }

    final grid = RefreshIndicator(
      key: _refreshKey,
      onRefresh: _load,
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          IllustMasonrySliver(
            items: items,
            dimWhen: widget.dimWhen,
            dimLabel: widget.dimLabel,
            onBookmarked: widget.appendBookmarkedToEnd
                ? _appendBookmarked
                : null,
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 16, 12, widget.bottomPadding),
              child: _FooterCell(
                paginator: _paginator,
                error: _error,
                onRetry: _loadMore,
                hiddenByMute: hiddenByMute,
              ),
            ),
          ),
        ],
      ),
    );

    return Stack(
      children: [
        grid,
        Positioned(
          right: 16,
          bottom: widget.bottomPadding + 4,
          child: ValueListenableBuilder<bool>(
            valueListenable: _showBackToTop,
            builder: (context, visible, _) => IgnorePointer(
              ignoring: !visible,
              child: AnimatedScale(
                scale: visible ? 1 : 0,
                duration: PixoraMotion.fast,
                curve: Curves.easeOutBack,
                child: Tooltip(
                  message: '回到顶部',
                  child: GlassSurface(
                    elevation: 5,
                    borderRadius: BorderRadius.circular(PixoraRadius.panel),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(PixoraRadius.panel),
                        onTap: visible ? _scrollToStart : null,
                        child: const SizedBox.square(
                          dimension: 42,
                          child: Icon(Icons.arrow_upward_rounded, size: 20),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 首屏加载时的流光骨架瀑布流：比居中转圈更接近最终版面，切换时不会跳。
class IllustGridSkeleton extends StatelessWidget {
  const IllustGridSkeleton({super.key});

  /// 模拟真实作品常见的横竖比例，避免骨架看起来像整齐的表格。
  static const _ratios = [0.75, 1.0, 0.7, 1.33, 0.8, 0.66, 1.0, 0.75, 1.2];

  @override
  Widget build(BuildContext context) {
    final ext = PixoraThemeExtension.of(context);
    return Semantics(
      label: '正在加载作品',
      child: ShimmerScope(
        child: CustomScrollView(
          physics: const NeverScrollableScrollPhysics(),
          slivers: [
            SliverLayoutBuilder(
              builder: (context, constraints) => SliverPadding(
                padding: const EdgeInsets.all(IllustMasonrySliver.spacing),
                sliver: SliverMasonryGrid.count(
                  crossAxisCount: IllustMasonrySliver.columnsFor(
                    constraints.crossAxisExtent,
                  ),
                  mainAxisSpacing: IllustMasonrySliver.spacing + 4,
                  crossAxisSpacing: IllustMasonrySliver.spacing,
                  childCount: 18,
                  itemBuilder: (context, index) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: _ratios[index % _ratios.length],
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: ext.shimmerBase,
                            borderRadius: BorderRadius.circular(
                              IllustMasonrySliver.radius,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 10,
                        width: 110,
                        decoration: BoxDecoration(
                          color: ext.shimmerBase,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        height: 8,
                        width: 68,
                        decoration: BoxDecoration(
                          color: ext.shimmerBase,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class IllustMasonrySliver extends StatelessWidget {
  const IllustMasonrySliver({
    super.key,
    required this.items,
    this.dimWhen,
    this.dimLabel,
    this.onBookmarked,
  });

  final List<Illust> items;
  final bool Function(Illust illust)? dimWhen;
  final String Function(Illust illust)? dimLabel;
  final ValueChanged<Illust>? onBookmarked;

  /// 目标卡片宽度。桌面宽窗口下用它把列数撑开，而不是把卡片拉成大色块。
  static const targetCardWidth = 260.0;

  static const spacing = 8.0;
  static const radius = 12.0;

  /// 按可用宽度算列数：手机竖屏 2 列，窗口越宽列越多，上限 [maxColumns]。
  static int columnsFor(double width, {int maxColumns = 8}) {
    if (!width.isFinite || width <= 0) return 2;
    final fit = (width / targetCardWidth).floor();
    return fit.clamp(2, maxColumns);
  }

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    // 必须用 SliverLayoutBuilder 而非 LayoutBuilder：后者的 builder 返回的是
    // 盒模型 widget，放进 slivers 列表会直接抛类型错误。crossAxisExtent 即
    // 视口可用宽度。
    builder: (context, constraints) {
      final columns = columnsFor(constraints.crossAxisExtent);
      // 按卡片实际像素宽度解码缩略图：多列桌面窗口下卡片远窄于 540px 原图。
      final cardWidth =
          (constraints.crossAxisExtent - spacing * (columns + 1)) / columns;
      final cacheWidth = (cardWidth * MediaQuery.devicePixelRatioOf(context))
          .ceil();
      return SliverPadding(
        padding: const EdgeInsets.symmetric(
          horizontal: spacing,
          vertical: spacing,
        ),
        sliver: SliverMasonryGrid.count(
          crossAxisCount: columns,
          mainAxisSpacing: spacing + 4,
          crossAxisSpacing: spacing,
          childCount: items.length,
          itemBuilder: (context, index) {
            final illust = items[index];
            return _IllustCard(
              illust: illust,
              cacheWidth: cacheWidth,
              dimWhen: dimWhen,
              dimLabel: dimLabel,
              onBookmarked: onBookmarked == null
                  ? null
                  : () => onBookmarked!(illust),
            );
          },
        ),
      );
    },
  );
}

class _IllustCard extends ConsumerWidget {
  const _IllustCard({
    required this.illust,
    required this.cacheWidth,
    this.dimWhen,
    this.dimLabel,
    this.onBookmarked,
  });

  final Illust illust;
  final int cacheWidth;
  final bool Function(Illust)? dimWhen;
  final String Function(Illust)? dimLabel;
  final VoidCallback? onBookmarked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 只订阅卡片真正依赖的两个字段：改下载偏好 / 语言 / 排行榜时不再重建
    // 整屏卡片（这些设置在 SettingsController 里与卡片共用同一个通知源）。
    final bookmarkCorner = ref.watch(bookmarkButtonCornerProvider);
    final maskR18 = ref.watch(maskR18Provider);
    final notifier = ref.read(objectPoolProvider).illusts.track(illust);
    return ValueListenableBuilder<Illust>(
      valueListenable: notifier,
      builder: (context, current, _) {
        final dimmed = dimWhen?.call(current) ?? false;
        return _IllustCardBody(
          current: current,
          cacheWidth: cacheWidth,
          dimmed: dimmed,
          dimLabel: dimmed ? dimLabel?.call(current) : null,
          bookmarkCorner: bookmarkCorner,
          maskR18: maskR18,
          onBookmarked: onBookmarked,
        );
      },
    );
  }
}

class _IllustCardBody extends ConsumerStatefulWidget {
  const _IllustCardBody({
    required this.current,
    required this.cacheWidth,
    required this.dimmed,
    this.dimLabel,
    required this.bookmarkCorner,
    required this.maskR18,
    this.onBookmarked,
  });

  final Illust current;
  final int cacheWidth;
  final bool dimmed;
  final String? dimLabel;
  final BookmarkButtonCorner bookmarkCorner;
  final bool maskR18;
  final VoidCallback? onBookmarked;

  @override
  ConsumerState<_IllustCardBody> createState() => _IllustCardBodyState();
}

class _IllustCardBodyState extends ConsumerState<_IllustCardBody> {
  bool _hovered = false;

  void _openActions() {
    HapticFeedback.mediumImpact();
    showIllustActionsSheet(context, ref, widget.current);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.current;
    final masked = widget.dimmed || (widget.maskR18 && current.isRestricted);
    final corner = widget.bookmarkCorner;
    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    final radius = BorderRadius.circular(IllustMasonrySliver.radius);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onSecondaryTap: _openActions,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              // 模型保存的是 width / height。Masonry 项宽度固定，因此必须使用原始
              // 比例，不能对高图强行裁成近似方形，否则预览会明显缩放失真。
              aspectRatio: current.aspectRatio.clamp(0.25, 4.0),
              child: AnimatedContainer(
                duration: PixoraMotion.fast,
                curve: PixoraMotion.curve,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: _hovered
                        ? theme.colorScheme.primary.withValues(alpha: 0.45)
                        : ext.cardBorderColor,
                    width: _hovered ? 1.2 : 0.75,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedScale(
                        scale: _hovered ? 1.025 : 1.0,
                        duration: PixoraMotion.normal,
                        curve: PixoraMotion.curve,
                        child: masked
                            ? Image.asset(
                                IllustGridView.filteredMaskAsset,
                                fit: BoxFit.cover,
                              )
                            : PixivImage(
                                url: current.imageUrls.medium,
                                fit: BoxFit.cover,
                                cacheWidth: widget.cacheWidth,
                              ),
                      ),
                      Positioned(
                        top: 7,
                        left: corner == BookmarkButtonCorner.topLeft ? 48 : 7,
                        right: corner == BookmarkButtonCorner.topRight ? 48 : 7,
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            if (widget.dimmed)
                              _LabelBadge(widget.dimLabel ?? '未达收藏门槛'),
                            if (current.isR18)
                              const _LabelBadge(
                                'R18',
                                accentDot: PixoraColors.r18,
                              ),
                            if (current.isR18G)
                              const _LabelBadge(
                                'R18G',
                                accentDot: PixoraColors.r18g,
                              ),
                            if (current.isAiGenerated)
                              const _LabelBadge(
                                'AI',
                                accentDot: PixoraColors.ai,
                              ),
                            if (current.isMultiPage)
                              _LabelBadge(
                                '${current.pageCount}P',
                                icon: Icons.collections_outlined,
                              ),
                            if (current.isUgoira)
                              const _LabelBadge(
                                '动图',
                                icon: Icons.play_arrow_rounded,
                              ),
                          ],
                        ),
                      ),
                      // 墨水层盖在图片上面，提供干净的点击反馈与长按菜单。
                      Positioned.fill(
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            onTap: () =>
                                AppNavigator.openIllust(context, current.id),
                            onLongPress: _openActions,
                            enableFeedback: false,
                            splashColor: Colors.white24,
                            highlightColor: Colors.black12,
                          ),
                        ),
                      ),
                      Positioned(
                        top: corner.isTop ? 7 : null,
                        bottom: corner.isTop ? null : 7,
                        left: corner.isLeft ? 7 : null,
                        right: corner.isLeft ? null : 7,
                        child: BookmarkButton(
                          illust: current,
                          onBookmarked: widget.onBookmarked,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(PixoraRadius.badge),
              onTap: () => AppNavigator.openIllust(context, current.id),
              onLongPress: _openActions,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      current.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      current.user.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabelBadge extends StatelessWidget {
  const _LabelBadge(this.text, {this.accentDot, this.icon});

  final String text;
  final Color? accentDot;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: PixoraColors.neutralBadge,
      borderRadius: BorderRadius.circular(PixoraRadius.badge),
      border: Border.all(color: const Color(0x2EFFFFFF), width: 0.5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (accentDot case final dot?) ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
        ],
        if (icon case final icon?) ...[
          Icon(icon, size: 11, color: Colors.white),
          const SizedBox(width: 2),
        ],
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            height: 1.15,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

class _FooterCell extends StatelessWidget {
  const _FooterCell({
    required this.paginator,
    required this.error,
    required this.onRetry,
    this.hiddenByMute = 0,
  });
  final Paginator<Illust> paginator;
  final Object? error;
  final VoidCallback onRetry;
  final int hiddenByMute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outline = theme.colorScheme.outline;
    if (error != null) {
      return Material(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              Icon(
                Icons.cloud_off_outlined,
                color: theme.colorScheme.onErrorContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '更多内容加载失败',
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (paginator.isLoading) {
      return const Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 8),
            Text('正在加载更多…'),
          ],
        ),
      );
    }
    if (paginator.hasMore) {
      return Text(
        '继续下滑加载更多',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: outline),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('到底了', style: TextStyle(fontSize: 12, color: outline)),
          if (paginator.filteredOutCount > 0)
            Text(
              '已跳过 ${paginator.filteredOutCount} 条',
              style: TextStyle(fontSize: 10, color: outline),
            ),
          if (hiddenByMute > 0)
            Text(
              '已屏蔽 $hiddenByMute 条',
              style: TextStyle(fontSize: 10, color: outline),
            ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final message = error is PixivException
        ? (error as PixivException).userMessage
        : '$error';
    return UserHint(
      icon: Icons.cloud_off_outlined,
      title: message,
      body: NetworkHints.listLoadFailed,
      actionLabel: '重试',
      onAction: onRetry,
      tone: UserHintTone.warning,
    );
  }
}

class _CenteredHint extends StatelessWidget {
  const _CenteredHint({
    required this.icon,
    required this.text,
    required this.onRetry,
  });
  final IconData icon;
  final String text;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => UserHint(
    icon: icon,
    title: text,
    body: '下拉或点重试可重新加载。若持续失败，请检查系统代理 / VPN。',
    actionLabel: '重试',
    onAction: onRetry,
  );
}
