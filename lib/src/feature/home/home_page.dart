import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigator.dart';
import '../../api/pixiv_api.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../data/auth/auth_state.dart';
import '../../widget/glass_surface.dart';
import '../../widget/pixiv_image.dart';
import '../../widget/pixora_primitives.dart';
import '../../widget/scroll_to_top.dart';
import '../../widget/user_hint.dart';
import '../auth/login_page.dart';
import '../illust/illust_grid.dart';
import '../search/search_page.dart';
import '../settings/ranking_preferences_page.dart';
import '../user/following_list.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

/// 发现页的作品分区。
///
/// 这几个服务一直存在但没有入口；用一个 chip 行把它们暴露出来，
/// 避免为每个分区再占一个底部 Tab（会挤掉「动态 / 排行」）。
enum DiscoverSection {
  recommended('推荐'),
  manga('漫画'),
  newest('最新'),
  mypixiv('好P友');

  const DiscoverSection(this.label);
  final String label;
}

class _HomePageState extends ConsumerState<HomePage> {
  int _index = 0;
  RankingMode? _rankingMode;
  DiscoverSection _discoverSection = DiscoverSection.recommended;

  /// 访问过的标签。未访问的标签不构建 —— 启动时只请求发现页，
  /// 动态和排行等用户点进去再加载，省掉两组首屏请求和图片下载。
  final Set<int> _visited = {0};

  final List<ScrollToTopController> _reselect = List.generate(
    3,
    (_) => ScrollToTopController(),
  );

  @override
  void dispose() {
    for (final controller in _reselect) {
      controller.dispose();
    }
    super.dispose();
  }

  void _select(int value) {
    HapticFeedback.selectionClick();
    if (value == _index) {
      _reselect[value].trigger();
      return;
    }
    setState(() {
      _index = value;
      _visited.add(value);
    });
  }

  void _openSearch() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SearchPage()));
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserIdProvider);
    final authState = ref.watch(authStateProvider).valueOrNull;
    final account = authState?.accountOrNull;
    // 只订阅首页真正用到的两个字段，改主题 / 下载偏好等不重建首页。
    final rankingModes = ref.watch(
      settingsControllerProvider.select((s) => s.rankingModes),
    );
    final rankingConfigured = ref.watch(
      settingsControllerProvider.select((s) => s.rankingPreferencesConfigured),
    );
    final rankingMode = rankingModes.contains(_rankingMode)
        ? _rankingMode!
        : rankingModes.first;
    Widget lazy(int index, Widget Function() build) => ScrollToTopScope(
      controller: _reselect[index],
      child: _visited.contains(index) ? build() : const SizedBox.shrink(),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= 760;
        final bottomPadding = useRail ? 20.0 : 96.0;
        final pages = <Widget>[
          lazy(0, () => _discoverTab(bottomPadding: bottomPadding)),
          lazy(1, () => _followTab(bottomPadding: bottomPadding)),
          lazy(
            2,
            () => _rankingTab(
              rankingMode,
              configured: rankingConfigured,
              bottomPadding: bottomPadding,
            ),
          ),
        ];

        final content = Column(
          children: [
            if (authState is AuthNeedsReauth) const _ReauthBanner(),
            if (_index == 0)
              _DiscoverChips(
                selected: _discoverSection,
                // 未登录时好P友不可用。
                includeMypixiv: account != null,
                onSelected: (section) =>
                    setState(() => _discoverSection = section),
              ),
            if (_index == 2 && rankingConfigured)
              _RankingChips(
                modes: rankingModes,
                selected: rankingMode,
                onSelected: (mode) => setState(() => _rankingMode = mode),
              ),
            Expanded(
              child: IndexedStack(
                key: ValueKey(userId),
                index: _index,
                children: pages,
              ),
            ),
          ],
        );

        final theme = Theme.of(context);
        final ext = PixoraThemeExtension.of(context);
        final wideHeader = constraints.maxWidth >= 520;

        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                _openSearch,
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
                _openSearch,
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              extendBody: !useRail,
              appBar: AppBar(
                automaticallyImplyLeading: false,
                titleSpacing: 16,
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!useRail) ...[
                      const PixoraBrandMark(size: 26),
                      const SizedBox(width: 10),
                    ],
                    Text(const ['发现', '动态', '排行榜'][_index]),
                  ],
                ),
                actions: [
                  if (wideHeader)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(PixoraRadius.pill),
                        onTap: _openSearch,
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainer,
                            borderRadius: BorderRadius.circular(
                              PixoraRadius.pill,
                            ),
                            border: Border.all(color: ext.cardBorderColor),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_rounded,
                                size: 17,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '搜索作品、画师或 PID',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    IconButton(
                      icon: const Icon(Icons.search_rounded),
                      tooltip: '搜索',
                      onPressed: _openSearch,
                    ),
                  if (account != null)
                    IconButton(
                      icon: const Icon(Icons.notifications_none_rounded),
                      tooltip: '通知',
                      onPressed: () => AppNavigator.openNotifications(context),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => AppNavigator.openPersonalHub(context),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.4,
                            ),
                            width: 1.5,
                          ),
                        ),
                        child: ClipOval(
                          child: PixivImage(
                            url: account?.profileImageUrl,
                            width: 30,
                            height: 30,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              body: useRail
                  ? Row(
                      children: [
                        NavigationRail(
                          selectedIndex: _index,
                          labelType: NavigationRailLabelType.all,
                          leading: const Padding(
                            padding: EdgeInsets.only(top: 6, bottom: 14),
                            child: PixoraBrandMark(size: 34),
                          ),
                          trailing: Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: IconButton(
                                  tooltip: '设置',
                                  icon: const Icon(Icons.settings_outlined),
                                  onPressed: () =>
                                      AppNavigator.openSettings(context),
                                ),
                              ),
                            ),
                          ),
                          onDestinationSelected: _select,
                          destinations: const [
                            NavigationRailDestination(
                              icon: Icon(Icons.explore_outlined),
                              selectedIcon: Icon(Icons.explore_rounded),
                              label: Text('发现'),
                            ),
                            NavigationRailDestination(
                              icon: Icon(Icons.dynamic_feed_outlined),
                              selectedIcon: Icon(Icons.dynamic_feed_rounded),
                              label: Text('动态'),
                            ),
                            NavigationRailDestination(
                              icon: Icon(Icons.leaderboard_outlined),
                              selectedIcon: Icon(Icons.leaderboard_rounded),
                              label: Text('排行'),
                            ),
                          ],
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: content),
                      ],
                    )
                  : content,
              bottomNavigationBar: useRail
                  ? null
                  : _FloatingNavBar(
                      selectedIndex: _index,
                      onSelected: _select,
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _discoverTab({required double bottomPadding}) => IllustGridView(
    // key 里带上分区：切换时重建分页器，避免把上一个分区的数据留在池里。
    key: ValueKey(_discoverSection),
    emptyHint: _discoverEmptyHint(_discoverSection),
    appendBookmarkedToEnd: _discoverSection == DiscoverSection.recommended,
    bottomPadding: bottomPadding,
    createPaginator: (api) => Paginator<Illust>(
      first: () => switch (_discoverSection) {
        DiscoverSection.recommended => api.illust.recommended(),
        DiscoverSection.manga => api.illust.mangaRecommended(),
        DiscoverSection.newest => api.illust.newest(),
        DiscoverSection.mypixiv => api.illust.mypixiv(),
      },
      byNextUrl: api.illust.nextIllusts,
      // offset 兜底只在真正支持 offset 的分区启用。
      // **newest 不能给兜底**：它的游标是 `max_illust_id`，传 offset 无效 ——
      // 兜底只会一遍遍重复拉第一页。没有 next_url 时宁可判到底。
      byOffset: switch (_discoverSection) {
        DiscoverSection.newest => null,
        DiscoverSection.mypixiv => (offset) => api.illust.mypixiv(
          offset: offset,
        ),
        DiscoverSection.manga => (offset) => api.illust.mangaRecommended(
          offset: offset,
        ),
        DiscoverSection.recommended => (offset) => api.illust.recommended(
          offset: offset,
        ),
      },
      idOf: (item) => item.id,
    ),
  );

  static String _discoverEmptyHint(DiscoverSection section) =>
      switch (section) {
        DiscoverSection.recommended => '暂时没有推荐内容。可下拉刷新；若持续空白，请检查系统代理 / VPN',
        DiscoverSection.manga => '暂时没有漫画推荐。可下拉刷新或检查网络',
        DiscoverSection.newest => '暂时没有最新投稿。可下拉刷新或检查网络',
        DiscoverSection.mypixiv => '好P友还没有新作品。可去搜索或关注更多画师',
      };

  Widget _followTab({required double bottomPadding}) =>
      _ActivityTab(bottomPadding: bottomPadding);

  Widget _rankingTab(
    RankingMode rankingMode, {
    required bool configured,
    required double bottomPadding,
  }) {
    if (!configured) {
      return RankingPreferencesEditor(
        firstRun: true,
        onSaved: () {
          final modes = ref.read(settingsControllerProvider).rankingModes;
          setState(() => _rankingMode = modes.first);
        },
      );
    }
    return IllustGridView(
      key: ValueKey(rankingMode),
      emptyHint: '这个榜单暂无数据。可切换其他榜单，或检查网络后重试',
      bottomPadding: bottomPadding,
      createPaginator: (api) => Paginator<Illust>(
        first: () => api.illust.ranking(mode: rankingMode),
        byNextUrl: api.illust.nextIllusts,
        idOf: (item) => item.id,
      ),
    );
  }
}

class _FloatingNavBar extends StatelessWidget {
  const _FloatingNavBar({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _items = <(IconData, IconData, String)>[
    (Icons.explore_outlined, Icons.explore_rounded, '发现'),
    (Icons.dynamic_feed_outlined, Icons.dynamic_feed_rounded, '动态'),
    (Icons.leaderboard_outlined, Icons.leaderboard_rounded, '排行'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Center(
        heightFactor: 1,
        child: GlassSurface(
          elevation: 8,
          padding: const EdgeInsets.all(5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _items.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                _FloatingNavItem(
                  icon: selectedIndex == i ? _items[i].$2 : _items[i].$1,
                  label: _items[i].$3,
                  selected: selectedIndex == i,
                  theme: theme,
                  onTap: () => onSelected(i),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingNavItem extends StatelessWidget {
  const _FloatingNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.theme,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final ThemeData theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(PixoraRadius.pill),
      onTap: onTap,
      child: AnimatedContainer(
        duration: PixoraMotion.fast,
        curve: PixoraMotion.curve,
        padding: EdgeInsets.symmetric(
          horizontal: selected ? 18 : 16,
          vertical: 9,
        ),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primaryContainer
              : Colors.transparent,
          borderRadius: BorderRadius.circular(PixoraRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 20,
              color: selected
                  ? theme.colorScheme.onPrimaryContainer
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ActivityTab extends ConsumerStatefulWidget {
  const _ActivityTab({this.bottomPadding = 16});

  final double bottomPadding;

  @override
  ConsumerState<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends ConsumerState<_ActivityTab>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);

  /// 每个子标签一个信号源：底栏的「再次点击」只转发给当前子标签，
  /// 后台保活的另外两个列表不跟着滚动或刷新。
  final List<ScrollToTopController> _inner = List.generate(
    3,
    (_) => ScrollToTopController(),
  );
  ScrollToTopController? _outer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final outer = ScrollToTopScope.maybeOf(context);
    if (outer != _outer) {
      _outer?.removeListener(_forward);
      _outer = outer?..addListener(_forward);
    }
  }

  @override
  void dispose() {
    _outer?.removeListener(_forward);
    _tabs.dispose();
    for (final controller in _inner) {
      controller.dispose();
    }
    super.dispose();
  }

  void _forward() => _inner[_tabs.index].trigger();

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) {
      return const UserHint(
        icon: Icons.login,
        title: '登录后查看动态、收藏与关注',
        body:
            '收藏与关注统一从这里进入公开 / 私密列表。\n'
            '若登录后仍加载失败，请确认系统代理 / VPN 已对本应用生效。',
        tone: UserHintTone.info,
      );
    }

    return Column(
      children: [
        TabBar(
          controller: _tabs,
          // 点已选中的子标签同样视为「再次点击」。
          onTap: (index) {
            if (!_tabs.indexIsChanging) _inner[index].trigger();
          },
          tabs: const [
            Tab(text: '动态'),
            Tab(text: '收藏'),
            Tab(text: '关注'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              ScrollToTopScope(
                controller: _inner[0],
                child: IllustGridView(
                  emptyHint: '关注的画师还没有新作品。可去发现页看看推荐',
                  keepAlive: true,
                  bottomPadding: widget.bottomPadding,
                  createPaginator: (api) => Paginator<Illust>(
                    first: () => api.illust.followTimeline(),
                    byNextUrl: api.illust.nextIllusts,
                    idOf: (item) => item.id,
                  ),
                ),
              ),
              ScrollToTopScope(
                controller: _inner[1],
                child: _BookmarkListView(
                  userId: userId,
                  bottomPadding: widget.bottomPadding,
                ),
              ),
              ScrollToTopScope(
                controller: _inner[2],
                child: FollowingListView(userId: userId, keepAlive: true),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 收藏标签：顶部用「公开 / 私密」切换，而不是单独占一个顶级标签。
class _BookmarkListView extends ConsumerStatefulWidget {
  const _BookmarkListView({required this.userId, this.bottomPadding = 16});

  final int userId;
  final double bottomPadding;

  @override
  ConsumerState<_BookmarkListView> createState() => _BookmarkListViewState();
}

class _BookmarkListViewState extends ConsumerState<_BookmarkListView>
    with AutomaticKeepAliveClientMixin {
  Restrict _restrict = Restrict.public;

  /// 当前选中的收藏分类标签。null 表示「全部」。
  String? _tag;

  /// 已加载的标签列表。懒加载：切换公开/私密时才拉一次。
  List<BookmarkTag> _tags = const [];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadTags();
  }

  Future<void> _loadTags() async {
    try {
      final page = await ref
          .read(pixivApiProvider)
          .bookmark
          .illustTags(widget.userId, restrict: _restrict);
      if (!mounted) return;
      setState(() => _tags = page.items);
    } catch (_) {
      // 标签是增强功能，拉不到就只显示「全部」，不影响收藏列表本身。
      if (mounted) setState(() => _tags = const []);
    }
  }

  void _onRestrictChanged(Restrict value) {
    setState(() {
      _restrict = value;
      // 换公开/私密后标签集合不同，必须重置选中项。
      _tag = null;
      _tags = const [];
    });
    _loadTags();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: SegmentedButton<Restrict>(
            segments: const [
              ButtonSegment(
                value: Restrict.public,
                icon: Icon(Icons.public_outlined),
                label: Text('公开收藏'),
              ),
              ButtonSegment(
                value: Restrict.private,
                icon: Icon(Icons.lock_outline),
                label: Text('私密收藏'),
              ),
            ],
            selected: {_restrict},
            onSelectionChanged: (values) => _onRestrictChanged(values.single),
          ),
        ),
        if (_tags.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                ChoiceChip(
                  label: const Text('全部'),
                  selected: _tag == null,
                  onSelected: (_) => setState(() => _tag = null),
                ),
                for (final tag in _tags) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text('${tag.name} (${tag.count})'),
                    selected: _tag == tag.name,
                    onSelected: (_) => setState(() => _tag = tag.name),
                  ),
                ],
              ],
            ),
          ),
        Expanded(
          child: _BookmarkGrid(
            // tag 进 key：切换分类时重建分页器，避免混入上一个标签的数据。
            key: ValueKey('$_restrict/$_tag'),
            userId: widget.userId,
            restrict: _restrict,
            tag: _tag,
            bottomPadding: widget.bottomPadding,
          ),
        ),
      ],
    );
  }
}

class _BookmarkGrid extends StatelessWidget {
  const _BookmarkGrid({
    super.key,
    required this.userId,
    required this.restrict,
    this.tag,
    this.bottomPadding = 16,
  });

  final int userId;
  final Restrict restrict;

  /// 收藏分类标签筛选。null 表示不筛选。
  final String? tag;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final selectedTag = tag;
    return IllustGridView(
      emptyHint: selectedTag != null
          ? '这个分类下还没有收藏'
          : restrict == Restrict.private
          ? '没有私密收藏。可在作品卡片或详情页收藏后切换为私密'
          : '还没有收藏。可在发现页点卡片左上角收藏按钮添加',
      keepAlive: true,
      bottomPadding: bottomPadding,
      createPaginator: (api) => Paginator<Illust>(
        first: () =>
            api.bookmark.illusts(userId, restrict: restrict, tag: selectedTag),
        byNextUrl: api.illust.nextIllusts,
        // 带 tag 筛选时 next_url 会失效或返回重复，必须靠 offset 兜底。
        byOffset: (offset) => api.bookmark.illustsByOffset(
          userId,
          restrict: restrict,
          tag: selectedTag,
          offset: offset,
        ),
        idOf: (item) => item.id,
      ),
    );
  }
}

/// 发现页的分区切换（轻量圆润胶囊分段条）。
class _DiscoverChips extends StatelessWidget {
  const _DiscoverChips({
    required this.selected,
    required this.onSelected,
    this.includeMypixiv = true,
  });

  final DiscoverSection selected;
  final ValueChanged<DiscoverSection> onSelected;
  final bool includeMypixiv;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      children: [
        for (final section in DiscoverSection.values)
          if (section != DiscoverSection.mypixiv || includeMypixiv) ...[
            _SegmentPill(
              label: section.label,
              selected: section == selected,
              onTap: () => onSelected(section),
            ),
            const SizedBox(width: 8),
          ],
      ],
    ),
  );
}

/// 排行榜切换：一排紧凑胶囊，一次点击即可切换。
class _RankingChips extends StatelessWidget {
  const _RankingChips({
    required this.modes,
    required this.selected,
    required this.onSelected,
  });

  final List<RankingMode> modes;
  final RankingMode selected;
  final ValueChanged<RankingMode> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        itemCount: modes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final mode = modes[index];
          return Tooltip(
            message: mode.isRestricted ? '需账号允许 R18 内容' : mode.label,
            child: _SegmentPill(
              label: mode.label,
              selected: mode == selected,
              leading: mode.isRestricted
                  ? Icon(
                      Icons.no_adult_content_outlined,
                      size: 14,
                      color: theme.colorScheme.error,
                    )
                  : null,
              onTap: () => onSelected(mode),
            ),
          );
        },
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(PixoraRadius.pill),
        onTap: onTap,
        child: AnimatedContainer(
          duration: PixoraMotion.fast,
          curve: PixoraMotion.curve,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(PixoraRadius.pill),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary.withValues(alpha: 0.3)
                  : ext.cardBorderColor,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading case final leading?) ...[
                leading,
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReauthBanner extends ConsumerWidget {
  const _ReauthBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.errorContainer,
      child: InkWell(
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const LoginPage())),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: theme.colorScheme.onErrorContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '登录已失效，点此重新登录。若反复失效，请检查系统代理 / VPN 后再试',
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.onErrorContainer,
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
