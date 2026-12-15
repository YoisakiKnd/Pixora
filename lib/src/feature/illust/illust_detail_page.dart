import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_navigator.dart';
import '../../api/pixiv_api.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../widget/display_format.dart';
import '../../widget/glass_surface.dart';
import '../../widget/pixora_colors.dart';
import '../../platform/url_launcher_browser.dart';
import '../../widget/operation_feedback.dart';
import '../../widget/pixiv_image.dart';
import '../../widget/progressive_pixiv_image.dart';
import '../../widget/user_hint.dart';
import '../search/search_page.dart';
import '../user/follow_button.dart';
import '../user/user_page.dart';
import 'bookmark_toggle.dart';
import 'download_pages_sheet.dart';
import 'illust_comments_section.dart';
import 'illust_grid.dart';
import 'illust_image_viewer.dart';
import 'illust_more_actions.dart';
import 'ugoira_player.dart';

enum _IllustMoreAction { share, copyLink, openBrowser, report }

class IllustDetailPage extends ConsumerStatefulWidget {
  const IllustDetailPage({super.key, required this.illustId});

  final int illustId;

  @override
  ConsumerState<IllustDetailPage> createState() => _IllustDetailPageState();
}

class _IllustDetailPageState extends ConsumerState<IllustDetailPage> {
  Illust? _illust;
  Object? _error;
  bool _preparingDownload = false;

  /// 系列上下文（上一话 / 下一话）。无系列作品保持 null。
  IllustSeriesContext? _seriesContext;
  final _scrollController = ScrollController();
  late final Paginator<Illust> _relatedPaginator;
  final Set<int> _absorbedRelatedIds = {};
  bool _relatedInitialLoading = true;
  Object? _relatedError;

  @override
  void initState() {
    super.initState();
    _relatedPaginator = Paginator<Illust>(
      first: () => ref.read(pixivApiProvider).illust.related(widget.illustId),
      byNextUrl: ref.read(pixivApiProvider).illust.nextIllusts,
      idOf: (item) => item.id,
    );
    _scrollController.addListener(_onDetailScroll);
    // 先用池里已有的精简对象立刻渲染，避免白屏；详情到达后再合并。
    _illust = ref.read(objectPoolProvider).illusts.get(widget.illustId);
    _load();
    _loadRelated();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onDetailScroll() {
    if (_relatedError == null &&
        _scrollController.hasClients &&
        _scrollController.position.extentAfter < 700) {
      _loadRelatedMore();
    }
  }

  Future<void> _loadRelated() async {
    if (_relatedPaginator.isLoading) return;
    setState(() {
      _relatedInitialLoading = _relatedPaginator.isEmpty;
      _relatedError = null;
    });
    try {
      await _relatedPaginator.refresh();
      if (!mounted) return;
      _absorbedRelatedIds.clear();
      _absorbRelatedIntoPool();
    } catch (error) {
      _relatedError = error;
    } finally {
      if (mounted) {
        setState(() => _relatedInitialLoading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) => _onDetailScroll());
      }
    }
  }

  Future<void> _loadRelatedMore() async {
    if (_relatedPaginator.isLoading || !_relatedPaginator.hasMore) return;
    setState(() => _relatedError = null);
    try {
      await _relatedPaginator.loadMore();
      if (!mounted) return;
      _absorbRelatedIntoPool();
    } catch (error) {
      _relatedError = error;
    } finally {
      if (mounted) setState(() {});
    }
  }

  void _absorbRelatedIntoPool() {
    final pool = ref.read(objectPoolProvider).illusts;
    for (final item in _relatedPaginator.items) {
      if (_absorbedRelatedIds.add(item.id)) pool.put(item);
    }
  }

  Future<void> _load() async {
    if (mounted) setState(() => _error = null);
    try {
      final detail = await ref
          .read(pixivApiProvider)
          .illust
          .detail(widget.illustId);
      if (!mounted) return;
      // 详情是 isFullVersion，写进池里会整体覆盖列表来的精简对象。
      final merged = ref.read(objectPoolProvider).illusts.put(detail);
      await ref
          .read(browseHistoryRepositoryProvider)
          .record(
            contentId: merged.id,
            contentType: merged.type.name,
            title: merged.title,
            authorName: merged.user.name,
            thumbnailUrl: merged.imageUrls.thumbnail,
          );
      if (mounted) setState(() => _illust = merged);
      // 只有确实属于某个系列的作品才请求上下文。
      // 对无系列作品调用 `/v1/illust-series/illust` 会报「指定的系列不存在」，
      // 报错信息误导性很强，靠 series 字段提前挡掉。
      if (merged.series != null) {
        unawaited(_loadSeriesContext(merged.id));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadSeriesContext(int illustId) async {
    try {
      final context = await ref
          .read(pixivApiProvider)
          .illust
          .seriesContext(illustId);
      if (!mounted || _illust?.id != illustId) return;
      setState(() => _seriesContext = context);
    } catch (_) {
      // 系列上下文是增强信息，失败静默 —— 不能因为它拉不到就影响详情页。
    }
  }

  Future<void> _download() async {
    final illust = _illust;
    if (illust == null || _preparingDownload) return;
    setState(() => _preparingDownload = true);
    final feedback = ref.read(operationFeedbackProvider);
    final navigator = Navigator.of(context);
    feedback.pending(
      key: 'download-prepare',
      title: '正在准备原图下载',
      message: '正在读取原图信息并加入下载队列…',
    );
    try {
      var source = illust;
      if (source.originalImageUrls.isEmpty) {
        final detail = await ref
            .read(pixivApiProvider)
            .illust
            .detail(source.id);
        source = ref.read(objectPoolProvider).illusts.put(detail);
        if (mounted) setState(() => _illust = source);
      }
      final added = await ref
          .read(downloadManagerProvider)
          .enqueueIllust(source);
      if (added > 0) {
        feedback.success(
          key: 'download-prepare',
          title: '已加入下载队列',
          message: '$added 张原图',
          actionLabel: '查看',
          onAction: () => AppNavigator.openDownloadsState(navigator),
        );
      } else {
        feedback.info(
          key: 'download-prepare',
          title: '已在下载队列或已经完成',
          actionLabel: '查看',
          onAction: () => AppNavigator.openDownloadsState(navigator),
        );
      }
    } catch (error) {
      feedback.error(
        key: 'download-prepare',
        title: '准备下载失败',
        message: operationErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _preparingDownload = false);
    }
  }

  Uri get _artworkUri =>
      Uri.parse('https://www.pixiv.net/artworks/${widget.illustId}');

  Future<void> _shareArtwork() async {
    final illust = _illust;
    if (illust == null) return;
    final feedback = ref.read(operationFeedbackProvider);
    feedback.pending(key: 'share-artwork', title: '正在打开分享面板');
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          subject: illust.title,
          text: '${illust.title} — ${illust.user.name}\n$_artworkUri',
          sharePositionOrigin: IllustMoreActions.shareOriginFromContext(
            context,
          ),
        ),
      );
      switch (result.status) {
        case ShareResultStatus.success:
          feedback.success(key: 'share-artwork', title: '已选择分享方式');
        case ShareResultStatus.dismissed:
          feedback.dismiss(key: 'share-artwork');
        case ShareResultStatus.unavailable:
          await Clipboard.setData(ClipboardData(text: '$_artworkUri'));
          feedback.info(
            key: 'share-artwork',
            title: '分享面板不可用',
            message: '作品链接已复制到剪贴板。',
          );
      }
    } catch (error) {
      feedback.error(
        key: 'share-artwork',
        title: '无法分享作品',
        message: operationErrorMessage(error),
      );
    }
  }

  Future<void> _copyArtworkLink() async {
    final feedback = ref.read(operationFeedbackProvider);
    try {
      await Clipboard.setData(ClipboardData(text: '$_artworkUri'));
      feedback.success(key: 'copy-artwork-link', title: '作品链接已复制');
    } catch (error) {
      feedback.error(
        key: 'copy-artwork-link',
        title: '复制链接失败',
        message: operationErrorMessage(error),
      );
    }
  }

  Future<void> _openArtworkInBrowser() async {
    final feedback = ref.read(operationFeedbackProvider);
    feedback.pending(key: 'open-artwork', title: '正在打开浏览器');
    final opened = await launchSystemBrowser(_artworkUri);
    if (opened) {
      feedback.success(key: 'open-artwork', title: '已在浏览器中打开');
    } else {
      feedback.error(
        key: 'open-artwork',
        title: '无法打开浏览器',
        message: '请检查系统默认浏览器设置后重试。',
      );
    }
  }

  void _openViewer(int page) {
    final illust = _illust;
    if (illust == null) return;
    Navigator.of(
      context,
    ).push(IllustImageViewer.route(illust, initialPage: page));
  }

  void _handleMoreAction(_IllustMoreAction action) {
    switch (action) {
      case _IllustMoreAction.share:
        _shareArtwork();
      case _IllustMoreAction.copyLink:
        _copyArtworkLink();
      case _IllustMoreAction.openBrowser:
        _openArtworkInBrowser();
      case _IllustMoreAction.report:
        final illust = _illust;
        if (illust != null) showIllustReportSheet(context, ref, illust);
    }
  }

  @override
  Widget build(BuildContext context) {
    final illust = _illust;

    if (illust == null) {
      return Scaffold(
        appBar: AppBar(),
        body: _error == null
            ? const ContentLoadingView(
                title: '正在加载作品详情',
                body: '图片预览和作者信息正在准备中…',
              )
            : UserHint(
                icon: Icons.cloud_off_outlined,
                title: '作品详情加载失败',
                body: operationErrorMessage(_error!),
                actionLabel: '重试',
                onAction: _load,
                tone: UserHintTone.warning,
              ),
      );
    }

    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    final pageImages = illust.isMultiPage
        ? [
            for (var index = 0; index < illust.metaPages.length; index++)
              (
                preview: illust.metaPages[index].imageUrls.preview,
                original: illust.originalUrlAt(index),
              ),
          ]
        : [
            (
              preview: illust.imageUrls.preview,
              original: illust.originalUrlAt(0),
            ),
          ];

    Widget buildArtworkWidgets() => Column(
      children: [
        if (illust.isUgoira)
          // 动图：点击加载并播放。key 防止从列表来的精简对象升级成详情后重建丢状态。
          UgoiraPlayer(key: ValueKey('ugoira-${illust.id}'), illust: illust)
        else
          for (var index = 0; index < pageImages.length; index++)
            Padding(
              padding: EdgeInsets.only(
                bottom: index == pageImages.length - 1 ? 0 : 6,
              ),
              child: GestureDetector(
                onTap: () => _openViewer(index),
                child: SizedBox(
                  width: double.infinity,
                  child: ProgressivePixivImage(
                    previewUrl: pageImages[index].preview,
                    originalUrl: pageImages[index].original,
                    aspectRatio: illust.aspectRatio,
                    // 首页用列表里已缓存的缩略图垫底，点进来立即有图。
                    placeholderUrl: index == 0
                        ? illust.imageUrls.medium
                        : null,
                    adaptAspectRatio: index > 0,
                  ),
                ),
              ),
            ),
      ],
    );

    Widget buildInfoBody() => Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(illust.title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(PixoraRadius.panel),
              border: Border.all(color: ext.cardBorderColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(PixoraRadius.card),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => UserPage(userId: illust.user.id),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(1.5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.35,
                              ),
                            ),
                          ),
                          child: ClipOval(
                            child: PixivImage(
                              url: illust.user.profileImageUrls.best,
                              width: 40,
                              height: 40,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                illust.user.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall,
                              ),
                              Text(
                                '@${illust.user.account}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FollowButton(user: illust.user),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              _Stat(
                icon: Icons.visibility_outlined,
                label: DisplayFormat.count(illust.totalView),
                tooltip: '浏览 ${illust.totalView}',
              ),
              _Stat(
                icon: Icons.favorite_border,
                label: DisplayFormat.count(illust.totalBookmarks),
                tooltip: '收藏 ${illust.totalBookmarks}',
              ),
              if (illust.totalComments case final comments?)
                _Stat(
                  icon: Icons.chat_bubble_outline,
                  label: DisplayFormat.count(comments),
                  tooltip: '评论 $comments',
                ),
              if (illust.isMultiPage)
                _Stat(
                  icon: Icons.collections_outlined,
                  label: '${illust.pageCount}P',
                  tooltip: '共 ${illust.pageCount} 页',
                ),
              if (illust.createDate case final date?)
                _Stat(
                  icon: Icons.schedule,
                  label: DisplayFormat.dateTime(date),
                  tooltip: '投稿时间',
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (illust.isAiGenerated)
                const _DetailLabel('AI 生成', PixoraColors.ai),
              if (illust.isR18) const _DetailLabel('R18', PixoraColors.r18),
              if (illust.isR18G) const _DetailLabel('R18G', PixoraColors.r18g),
              for (final tag in illust.tags)
                Material(
                  color: theme.colorScheme.surfaceContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(PixoraRadius.pill),
                    side: BorderSide(color: ext.cardBorderColor),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(PixoraRadius.pill),
                    onTap: () => _openTagSearch(tag),
                    onLongPress: () => _showTagActions(tag),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        '#${tag.bilingualDisplay}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (illust.caption.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(PixoraRadius.card),
                border: Border.all(color: ext.cardBorderColor),
              ),
              // caption 是 HTML 片段；可选中，方便复制里面的链接和说明。
              child: SelectableText(
                DisplayFormat.plainTextFromHtml(illust.caption),
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 1.55,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    List<Widget> buildTrailingSlivers() => [
      // 系列导航：属于系列的作品才显示，方便连续阅读。
      if (_seriesContext case final context?)
        SliverToBoxAdapter(child: _SeriesNavigation(context: context)),
      // 评论区自身返回 sliver（SliverMainAxisGroup），不能再套 SliverToBoxAdapter。
      IllustCommentsSection(illustId: illust.id),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              const Divider(height: 24),
              Row(
                children: [
                  Text('相关作品', style: theme.textTheme.titleSmall),
                  const Spacer(),
                  Text(
                    '继续下滑浏览',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ..._buildRelatedSlivers(),
      const SliverToBoxAdapter(child: SizedBox(height: 104)),
    ];

    final actionDock = SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: GlassSurface(
            elevation: 8,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: illust.isMultiPage ? '点击下载全部，长按选择分P下载' : '下载原图',
                    child: GestureDetector(
                      onLongPress: illust.isMultiPage && !_preparingDownload
                          ? () => showDownloadPagesSheet(context, ref, illust)
                          : null,
                      child: FilledButton.icon(
                        onPressed: _preparingDownload ? null : _download,
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              PixoraRadius.pill,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                        ),
                        icon: _preparingDownload
                            ? const SizedBox.square(
                                dimension: 17,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_rounded, size: 19),
                        label: Text(
                          illust.isMultiPage
                              ? '下载原图 (${illust.pageCount}P)'
                              : '下载原图',
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  tooltip: '分享作品',
                  onPressed: _shareArtwork,
                  icon: const Icon(Icons.share_outlined, size: 20),
                ),
                const SizedBox(width: 4),
                BookmarkButton(
                  illust: illust,
                  variant: BookmarkButtonVariant.tonal,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        title: Text(illust.title, overflow: TextOverflow.ellipsis),
        actions: [
          PopupMenuButton<_IllustMoreAction>(
            tooltip: '更多操作',
            onSelected: _handleMoreAction,
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _IllustMoreAction.share,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.share_outlined),
                  title: Text('分享作品'),
                ),
              ),
              PopupMenuItem(
                value: _IllustMoreAction.copyLink,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.link),
                  title: Text('复制链接'),
                ),
              ),
              PopupMenuItem(
                value: _IllustMoreAction.openBrowser,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.open_in_browser_outlined),
                  title: Text('在浏览器中打开'),
                ),
              ),
              PopupMenuItem(
                value: _IllustMoreAction.report,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.flag_outlined),
                  title: Text('举报作品'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          // 宽屏（iPad 横屏 / Windows 桌面）采用左右分栏画廊展陈：左侧深色画布欣赏原图，
          // 右侧独立滚动查看信息、评论与相关推荐。
          if (constraints.maxWidth >= 960) {
            return Row(
              children: [
                Expanded(
                  flex: 6,
                  child: ColoredBox(
                    color: ext.viewerBackdrop,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              PixoraRadius.card,
                            ),
                            child: buildArtworkWidgets(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  flex: 4,
                  child: CustomScrollView(
                    controller: _scrollController,
                    slivers: [
                      SliverToBoxAdapter(child: buildInfoBody()),
                      ...buildTrailingSlivers(),
                    ],
                  ),
                ),
              ],
            );
          }

          return CustomScrollView(
            controller: _scrollController,
            slivers: [
              SliverList(
                delegate: SliverChildListDelegate([
                  buildArtworkWidgets(),
                  buildInfoBody(),
                ]),
              ),
              ...buildTrailingSlivers(),
            ],
          );
        },
      ),
      bottomNavigationBar: actionDock,
    );
  }

  List<Widget> _buildRelatedSlivers() {
    final mute = ref.watch(muteStoreProvider);
    final allItems = _relatedPaginator.items
        .where((item) => item.id != widget.illustId)
        .toList();
    final items = mute.isEmpty
        ? allItems
        : allItems.where(mute.notMuted).toList();

    if (_relatedInitialLoading && allItems.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Text('正在加载相关作品…'),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    if (_relatedError != null && allItems.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: UserHint(
            icon: Icons.cloud_off_outlined,
            title: '相关作品加载失败',
            body: operationErrorMessage(_relatedError!),
            actionLabel: '重试',
            onAction: _loadRelated,
            tone: UserHintTone.warning,
          ),
        ),
      ];
    }

    if (allItems.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: UserHint(
            icon: Icons.auto_awesome_outlined,
            title: '没有相关作品',
            body: '可返回继续浏览其他内容。',
          ),
        ),
      ];
    }

    return [
      if (items.isNotEmpty) IllustMasonrySliver(items: items),
      if (items.isEmpty)
        const SliverToBoxAdapter(
          child: UserHint(
            icon: Icons.visibility_off_outlined,
            title: '相关作品都被你屏蔽了',
          ),
        ),
      SliverToBoxAdapter(
        child: _RelatedFooter(
          paginator: _relatedPaginator,
          error: _relatedError,
          onRetry: _loadRelatedMore,
        ),
      ),
    ];
  }

  void _openTagSearch(Tag tag) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchPage(initialWord: tag.searchWord),
      ),
    );
  }

  Future<void> _showTagActions(Tag tag) async {
    final searchWord = tag.searchWord;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.search),
              title: Text('搜索「$searchWord」'),
              subtitle: tag.translation == null
                  ? null
                  : Text('译名：${tag.translation}'),
              onTap: () {
                Navigator.pop(sheetContext);
                _openTagSearch(tag);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('复制 Tag'),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: searchWord));
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                ref
                    .read(operationFeedbackProvider)
                    .success(key: 'copy-tag', title: 'Tag 已复制');
              },
            ),
            ListTile(
              leading: const Icon(Icons.block),
              title: const Text('屏蔽 Tag'),
              onTap: () async {
                await ref.read(muteStoreProvider).muteTag(searchWord);
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                ref
                    .read(operationFeedbackProvider)
                    .success(key: 'mute-tag', title: 'Tag 已屏蔽');
              },
            ),
            ListTile(
              leading: const Icon(Icons.bookmark_add_outlined),
              title: const Text('收藏 Tag'),
              onTap: () {
                Navigator.pop(sheetContext);
                ref
                    .read(operationFeedbackProvider)
                    .info(
                      key: 'bookmark-tag-unavailable',
                      title: '暂不支持收藏 Tag',
                      message: '当前仅支持搜索、复制和屏蔽 Tag。',
                    );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _RelatedFooter extends StatelessWidget {
  const _RelatedFooter({
    required this.paginator,
    required this.error,
    required this.onRetry,
  });

  final Paginator<Illust> paginator;
  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
        child: Material(
          color: theme.colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  color: theme.colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    operationErrorMessage(error!),
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
                TextButton(onPressed: onRetry, child: const Text('重试')),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: paginator.isLoading
            ? const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('正在加载更多相关作品…'),
                ],
              )
            : Text(
                paginator.hasMore ? '继续下滑加载更多' : '相关作品已加载完',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
      ),
    );
  }
}

class _DetailLabel extends StatelessWidget {
  const _DetailLabel(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, this.tooltip});

  final IconData icon;
  final String label;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: theme.colorScheme.outline),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
    return tooltip == null
        ? content
        : Tooltip(message: tooltip, child: content);
  }
}

/// 系列导航条：显示「第 N 话」并提供上一话 / 下一话 / 从头看。
///
/// `seriesContext` 此前没有 UI 入口 —— 连载作品只能靠用户自己回作者主页翻。
class _SeriesNavigation extends ConsumerWidget {
  const _SeriesNavigation({required this.context});

  final IllustSeriesContext context;

  @override
  Widget build(BuildContext context_, WidgetRef ref) {
    final theme = Theme.of(context_);
    final detail = context.detail;
    final previous = context.previous;
    final next = context.next;

    void open(Illust illust) {
      ref.read(objectPoolProvider).illusts.put(illust);
      // 用 pushReplacement 而不是 push：连续翻话时不该在栈里堆一长串详情页。
      Navigator.of(context_).pushReplacement(
        MaterialPageRoute(
          builder: (_) => IllustDetailPage(illustId: illust.id),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_stories_outlined, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      detail.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Text(
                    '第 ${context.contentOrder} 话 / 共 ${detail.workCount} 话',
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: previous == null ? null : () => open(previous),
                      icon: const Icon(Icons.chevron_left, size: 18),
                      label: const Text('上一话'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: next == null ? null : () => open(next),
                      icon: const Icon(Icons.chevron_right, size: 18),
                      label: const Text('下一话'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
