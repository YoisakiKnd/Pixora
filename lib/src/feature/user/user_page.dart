import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigator.dart';
import '../../api/pixiv_api.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../widget/display_format.dart';
import '../../widget/operation_feedback.dart';
import '../../widget/pixiv_image.dart';
import '../../widget/user_hint.dart';
import '../illust/illust_grid.dart';
import 'follow_button.dart';

/// 用户主页。`userId` 传当前登录用户时即「我的」页。
class UserPage extends ConsumerStatefulWidget {
  const UserPage({
    super.key,
    required this.userId,
    this.showAppBar = true,
    this.initialTab = 0,
  });

  final int userId;
  final bool showAppBar;
  final int initialTab;

  @override
  ConsumerState<UserPage> createState() => _UserPageState();
}

class _UserPageState extends ConsumerState<UserPage> {
  UserDetail? _detail;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _error = null);
    try {
      final detail = await ref
          .read(pixivApiProvider)
          .user
          .detail(widget.userId);
      if (!mounted) return;
      ref.read(objectPoolProvider).users.put(detail.user);
      setState(() => _detail = detail);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final isSelf = ref.watch(currentUserIdProvider) == widget.userId;

    if (detail == null) {
      return Scaffold(
        appBar: widget.showAppBar ? AppBar() : null,
        body: _error == null
            ? const ContentLoadingView(
                title: '正在加载画师主页',
                body: '正在读取画师资料和作品列表…',
              )
            : UserHint(
                icon: Icons.cloud_off_outlined,
                title: '画师主页加载失败',
                body: operationErrorMessage(_error!),
                actionLabel: '重试',
                onAction: _load,
                tone: UserHintTone.warning,
              ),
      );
    }

    // 「我的」页多一个「收藏」标签；他人页只显示公开收藏。
    final tabs = <(String, Widget)>[
      ('插画', _illustTab(WorkType.illust)),
      ('漫画', _illustTab(WorkType.manga)),
      (isSelf ? '我的收藏' : '收藏', _bookmarkTab(Restrict.public)),
      if (isSelf) ('私密收藏', _bookmarkTab(Restrict.private)),
    ];

    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    final bgUrl = detail.profile.backgroundImageUrl;
    final hasBg = bgUrl != null && bgUrl.isNotEmpty;

    return DefaultTabController(
      length: tabs.length,
      initialIndex: widget.initialTab.clamp(0, tabs.length - 1),
      child: Scaffold(
        body: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            SliverAppBar(
              expandedHeight: hasBg ? 176 : 112,
              pinned: true,
              automaticallyImplyLeading: widget.showAppBar,
              title: Text(widget.showAppBar ? detail.user.name : '我的'),
              actions: [
                if (!widget.showAppBar)
                  IconButton(
                    icon: const Icon(Icons.settings_outlined),
                    tooltip: '设置',
                    onPressed: () => AppNavigator.openSettings(context),
                  ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                collapseMode: CollapseMode.parallax,
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasBg)
                      PixivImage(url: bgUrl, fit: BoxFit.cover)
                    else
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              theme.colorScheme.primaryContainer.withValues(
                                alpha: 0.7,
                              ),
                              theme.colorScheme.surface,
                            ],
                          ),
                        ),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            theme.colorScheme.surface.withValues(
                              alpha: hasBg ? 0.55 : 0.25,
                            ),
                            Colors.transparent,
                            theme.colorScheme.surface,
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(child: _header(detail, isSelf)),
            SliverPersistentHeader(
              pinned: true,
              delegate: _StickyTabBarDelegate(
                backgroundColor: theme.colorScheme.surface,
                borderColor: ext.cardBorderColor,
                tabBar: TabBar(
                  tabs: [for (final (label, _) in tabs) Tab(text: label)],
                ),
              ),
            ),
          ],
          body: TabBarView(children: [for (final (_, view) in tabs) view]),
        ),
      ),
    );
  }

  Widget _header(UserDetail detail, bool isSelf) {
    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    final bio = detail.user.comment?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: theme.colorScheme.surface,
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.45),
                    width: 1.5,
                  ),
                ),
                child: ClipOval(
                  child: PixivImage(
                    url: detail.user.profileImageUrls.best,
                    width: 66,
                    height: 66,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.user.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '@${detail.user.account} · ID ${detail.user.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isSelf) ...[
                const SizedBox(width: 8),
                FollowButton(user: detail.user),
              ],
            ],
          ),
          if (bio.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              DisplayFormat.plainTextFromHtml(bio),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(PixoraRadius.panel),
              border: Border.all(color: ext.cardBorderColor),
            ),
            child: Row(
              children: [
                _ProfileMetric('关注', detail.profile.totalFollowUsers),
                _ProfileMetric('插画', detail.profile.totalIllusts),
                _ProfileMetric('漫画', detail.profile.totalManga),
                _ProfileMetric('收藏', detail.profile.totalIllustBookmarksPublic),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _illustTab(WorkType type) => IllustGridView(
    emptyHint: '还没有作品。若你确认对方有作品，请检查网络后重试',
    createPaginator: (api) => Paginator<Illust>(
      first: () => api.user.illusts(widget.userId, type: type),
      byNextUrl: api.illust.nextIllusts,
      // next_url 在这个端点会失效，PixEz 为此专门写了 offset 版本。
      byOffset: (offset) =>
          api.user.illusts(widget.userId, type: type, offset: offset),
      idOf: (i) => i.id,
    ),
  );

  Widget _bookmarkTab(Restrict restrict) => IllustGridView(
    emptyHint: restrict == Restrict.private ? '没有私密收藏' : '还没有公开收藏',
    createPaginator: (api) => Paginator<Illust>(
      first: () => api.bookmark.illusts(widget.userId, restrict: restrict),
      byNextUrl: api.illust.nextIllusts,
      // 收藏列表的游标是 max_bookmark_id；带 tag 筛选时 next_url 会失效，
      // 这里提供 offset 让 Paginator 自动降级。
      byOffset: (offset) => api.bookmark.illustsByOffset(
        widget.userId,
        restrict: restrict,
        offset: offset,
      ),
      idOf: (i) => i.id,
    ),
  );
}

class _ProfileMetric extends StatelessWidget {
  const _ProfileMetric(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(
            DisplayFormat.count(value),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  const _StickyTabBarDelegate({
    required this.tabBar,
    required this.backgroundColor,
    required this.borderColor,
  });

  final TabBar tabBar;
  final Color backgroundColor;
  final Color borderColor;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => DecoratedBox(
    decoration: BoxDecoration(
      color: backgroundColor,
      border: Border(bottom: BorderSide(color: borderColor)),
    ),
    child: tabBar,
  );

  @override
  bool shouldRebuild(covariant _StickyTabBarDelegate oldDelegate) =>
      tabBar != oldDelegate.tabBar ||
      backgroundColor != oldDelegate.backgroundColor ||
      borderColor != oldDelegate.borderColor;
}
