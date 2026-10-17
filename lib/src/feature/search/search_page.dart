import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigator.dart';
import '../../data/db/app_database.dart';

import '../../api/pixiv_api.dart';
import '../../app/providers.dart';
import '../../widget/pixiv_image.dart';
import '../../widget/user_hint.dart';
import '../illust/illust_grid.dart';
import '../user/follow_button.dart';
import '../user/user_page.dart';
import 'pixiv_search_input.dart';

/// 一次作品搜索的全部筛选条件。
///
/// 值对象：筛选面板编辑的是草稿副本，面板关闭时与当前值比较，**真正变了
/// 才重新搜索**。此前面板里每点一个选项、滑条每挪一格都会立刻换 key 重建
/// 网格，一次调参能连发十几个搜索请求。
@immutable
class _SearchFilters {
  const _SearchFilters({
    this.target = SearchTarget.partialMatchForTags,
    this.sort = SearchSort.dateDesc,
    this.aiType,
    this.bookmarks = BookmarkFilter.none,
    this.age = AgeRestriction.all,
    this.startDate,
    this.endDate,
  });

  static const defaults = _SearchFilters();

  final SearchTarget target;
  final SearchSort sort;
  final SearchAiType? aiType;
  final BookmarkFilter bookmarks;
  final AgeRestriction age;
  final DateTime? startDate;
  final DateTime? endDate;

  /// 排序与匹配方式之外的筛选是否生效（这些会以可删除的 chip 显示）。
  int get advancedCount => [
    bookmarks.isActive,
    age != AgeRestriction.all,
    aiType != null,
    startDate != null,
    endDate != null,
  ].where((active) => active).length;

  _SearchFilters copyWith({
    SearchTarget? target,
    SearchSort? sort,
    SearchAiType? aiType,
    BookmarkFilter? bookmarks,
    AgeRestriction? age,
    DateTime? startDate,
    DateTime? endDate,
    bool clearAiType = false,
    bool clearStartDate = false,
    bool clearEndDate = false,
  }) => _SearchFilters(
    target: target ?? this.target,
    sort: sort ?? this.sort,
    aiType: clearAiType ? null : (aiType ?? this.aiType),
    bookmarks: bookmarks ?? this.bookmarks,
    age: age ?? this.age,
    startDate: clearStartDate ? null : (startDate ?? this.startDate),
    endDate: clearEndDate ? null : (endDate ?? this.endDate),
  );

  /// 同时用作网格 key：任一条件变化都会重建分页器。
  String get cacheKey =>
      '${target.wire}|${sort.wire}|${aiType?.wire}'
      '|${bookmarks.min}|${bookmarks.max}|${age.name}|$startDate|$endDate';

  @override
  bool operator ==(Object other) =>
      other is _SearchFilters && other.cacheKey == cacheKey;

  @override
  int get hashCode => cacheKey.hashCode;
}

String _formatDate(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}'
    '-${value.day.toString().padLeft(2, '0')}';

class _UserSearchResults extends ConsumerStatefulWidget {
  const _UserSearchResults({super.key, required this.word});

  final String word;

  @override
  ConsumerState<_UserSearchResults> createState() => _UserSearchResultsState();
}

class _UserSearchResultsState extends ConsumerState<_UserSearchResults> {
  final _controller = ScrollController();
  final List<UserPreview> _items = [];
  Object? _error;
  bool _loading = false;
  bool _hasMore = true;
  int _offset = 0;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void didUpdateWidget(covariant _UserSearchResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word != widget.word) _load(reset: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_error == null && _controller.position.extentAfter < 500) _load();
  }

  Future<void> _load({bool reset = false}) async {
    if ((!reset && _loading) || (!reset && !_hasMore)) return;
    final generation = reset ? ++_generation : _generation;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _items.clear();
        _hasMore = true;
        _offset = 0;
      }
    });
    try {
      final page = await ref
          .read(pixivApiProvider)
          .search
          .users(widget.word, offset: _offset == 0 ? null : _offset);
      if (!mounted || generation != _generation) return;
      setState(() {
        final known = _items.map((item) => item.user.id).toSet();
        _items.addAll(page.items.where((item) => known.add(item.user.id)));
        _offset += page.items.length;
        _hasMore = page.nextUrl != null && page.items.isNotEmpty;
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = error);
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty && _loading) {
      return const ContentLoadingView(title: '正在搜索画师', body: '正在读取相关作者资料…');
    }
    if (_items.isEmpty && _error != null) {
      return UserHint(
        icon: Icons.cloud_off_outlined,
        title: '作者搜索失败',
        body: _error is PixivException
            ? (_error! as PixivException).userMessage
            : '$_error',
        actionLabel: '重试',
        onAction: () => _load(reset: true),
        tone: UserHintTone.warning,
      );
    }
    if (_items.isEmpty) {
      return UserHint(
        icon: Icons.person_search_outlined,
        title: '没有找到「${widget.word}」相关作者',
        body: '可尝试输入作者昵称、Pixiv ID 或账号名。',
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        controller: _controller,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        itemCount: _items.length + (_loading || _error != null ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          if (index == _items.length) {
            if (_loading) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text('正在加载更多作者…'),
                    ],
                  ),
                ),
              );
            }
            final message = _error is PixivException
                ? (_error! as PixivException).userMessage
                : '更多作者加载失败';
            return UserHint(
              compact: true,
              icon: Icons.cloud_off_outlined,
              title: message,
              actionLabel: '重试',
              onAction: _load,
              tone: UserHintTone.warning,
            );
          }
          return _UserResultCard(preview: _items[index]);
        },
      ),
    );
  }
}

/// 作者搜索结果：头像 + 名字 + 关注按钮，下面一排代表作，
/// 不用点进主页就能判断是不是要找的人。
class _UserResultCard extends StatelessWidget {
  const _UserResultCard({required this.preview});

  final UserPreview preview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = preview.user;
    final works = [
      for (final json in preview.illustsJson.take(3)) Illust.fromJson(json),
    ];
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => UserPage(userId: user.id))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ClipOval(
                    child: PixivImage(
                      url: user.profileImageUrls.best,
                      width: 44,
                      height: 44,
                      errorWidget: const Icon(Icons.person),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '@${user.account} · ID ${user.id}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FollowButton(user: user, compact: true),
                ],
              ),
              if (works.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: i < works.length
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      PixivImage(
                                        url: works[i].imageUrls.squareMedium,
                                      ),
                                      Material(
                                        type: MaterialType.transparency,
                                        child: InkWell(
                                          onTap: () => AppNavigator.openIllust(
                                            context,
                                            works[i].id,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({
    super.key,
    this.initialWord,
    this.initialKind = SearchKind.illust,
  });

  final String? initialWord;
  final SearchKind initialKind;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

SearchKind _historyKindOf(String value) =>
    value == SearchKind.user.name ? SearchKind.user : SearchKind.illust;

class _SearchLanding extends ConsumerWidget {
  const _SearchLanding({
    required this.trending,
    required this.onRetryTrending,
    required this.onPick,
    required this.onPickHistory,
  });

  final Future<List<TrendingTag>> trending;
  final VoidCallback onRetryTrending;
  final ValueChanged<String> onPick;
  final void Function(String value, SearchKind kind) onPickHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(searchHistoryProvider);
    final history = historyAsync.valueOrNull ?? const <SearchHistoryData>[];
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('最近搜索', style: titleStyle)),
                    if (history.isNotEmpty)
                      TextButton.icon(
                        onPressed: () async {
                          await ref
                              .read(searchHistoryRepositoryProvider)
                              .clear();
                          ref
                              .read(operationFeedbackProvider)
                              .success(
                                key: 'search-history-clear',
                                title: '搜索历史已清空',
                              );
                        },
                        icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                        label: const Text('清空'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (history.isEmpty)
                  Text(
                    '还没有搜索记录。输入关键词后回车即可保存，最多保留最近 20 条。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.outline,
                      height: 1.4,
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in history)
                        InputChip(
                          avatar: Icon(
                            _historyKindOf(entry.kind) == SearchKind.user
                                ? Icons.person_outline
                                : Icons.tag_outlined,
                            size: 18,
                          ),
                          label: Text(entry.value),
                          onPressed: () => onPickHistory(
                            entry.value,
                            _historyKindOf(entry.kind),
                          ),
                          onDeleted: () => ref
                              .read(searchHistoryRepositoryProvider)
                              .remove(entry.id),
                        ),
                    ],
                  ),
                const SizedBox(height: 24),
                Text('热门标签', style: titleStyle),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ),
        _TrendingTagsSliver(
          future: trending,
          onRetry: onRetryTrending,
          onPick: onPick,
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialWord ?? '',
  );
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _autocompleteDebounce;
  List<Tag> _autocompleteTags = const [];
  Object? _autocompleteError;
  bool _autocompleteLoading = false;
  int _autocompleteGeneration = 0;

  String? _word;
  SearchKind _kind = SearchKind.illust;
  _SearchFilters _filters = _SearchFilters.defaults;

  /// 热门标签在页面内只拉一次：从结果返回落地页时不再重复请求。
  Future<List<TrendingTag>>? _trending;

  Future<List<TrendingTag>> get _trendingTags =>
      _trending ??= ref.read(pixivApiProvider).search.trendingTagsIllust();

  ResolvedSearch? get _resolved {
    final word = _word;
    if (word == null) return null;
    return SearchService.preview(
      word: word,
      target: _filters.target,
      age: _filters.age,
    );
  }

  bool get _showSuggestions {
    final input = _controller.text.trim();
    return _searchFocusNode.hasFocus && input.isNotEmpty && input != _word;
  }

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _kind = widget.initialKind;
    if (widget.initialWord != null && widget.initialWord!.isNotEmpty) {
      _word = widget.initialWord;
    }
  }

  @override
  void dispose() {
    _autocompleteDebounce?.cancel();
    _searchFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onSearchFocusChanged() {
    if (!mounted) return;
    if (_searchFocusNode.hasFocus) {
      _scheduleAutocomplete(_controller.text);
    } else {
      setState(() {});
    }
  }

  void _scheduleAutocomplete(String value) {
    _autocompleteDebounce?.cancel();
    final generation = ++_autocompleteGeneration;
    final (_, token) = PixivSearchInput.splitLastToken(value);
    if (_kind != SearchKind.illust || token.isEmpty || value.trim() == _word) {
      setState(_clearAutocompleteState);
      return;
    }

    // 保留上一批补全直到新结果到达，输入时列表不会一闪一闪。
    setState(() {
      _autocompleteLoading = true;
      _autocompleteError = null;
    });
    _autocompleteDebounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final tags = await ref
            .read(pixivApiProvider)
            .search
            .autocomplete(token);
        if (!mounted || generation != _autocompleteGeneration) return;
        setState(() {
          _autocompleteTags = tags;
          _autocompleteLoading = false;
        });
      } catch (error) {
        if (!mounted || generation != _autocompleteGeneration) return;
        setState(() {
          _autocompleteError = error;
          _autocompleteLoading = false;
        });
      }
    });
  }

  void _clearAutocompleteState() {
    _autocompleteTags = const [];
    _autocompleteError = null;
    _autocompleteLoading = false;
  }

  void _stopAutocomplete() {
    _autocompleteDebounce?.cancel();
    _autocompleteGeneration++;
    _clearAutocompleteState();
    _searchFocusNode.unfocus();
  }

  void _setInput(String value) {
    _controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _pickHistory(String value, SearchKind kind) {
    _setInput(value);
    setState(() {
      _kind = kind;
      _word = null;
    });
    unawaited(_submit(value, kind: kind));
  }

  /// 用补全替换正在输入的最后一个词并立即搜索。
  void _pickAutocomplete(Tag tag) {
    final (prefix, _) = PixivSearchInput.splitLastToken(_controller.text);
    final word = '$prefix${tag.searchWord}';
    _setInput(word);
    unawaited(_submit(word));
  }

  /// 只把补全填进输入框，末尾补空格，方便继续输入下一个标签。
  void _appendAutocomplete(Tag tag) {
    final (prefix, _) = PixivSearchInput.splitLastToken(_controller.text);
    _setInput('$prefix${tag.searchWord} ');
    _searchFocusNode.requestFocus();
    _scheduleAutocomplete(_controller.text);
  }

  void _clearInput() {
    _controller.clear();
    _searchFocusNode.requestFocus();
    _scheduleAutocomplete('');
  }

  void _applyFilters(_SearchFilters next) {
    if (next != _filters) setState(() => _filters = next);
  }

  Future<void> _submit(String value, {SearchKind? kind}) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    final searchKind = kind ?? _kind;
    _stopAutocomplete();

    switch (PixivSearchInput.resolve(trimmed, searchKind)) {
      case IllustIdSearchIntent(:final id):
        await AppNavigator.openIllust(context, id);
      case UserIdSearchIntent(:final id):
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => UserPage(userId: id)));
      case InvalidSearchIntent(:final message):
        ref
            .read(operationFeedbackProvider)
            .info(key: 'search-input', title: '搜索输入无效', message: message);
      case KeywordSearchIntent(:final kind, :final word):
        await ref
            .read(searchHistoryRepositoryProvider)
            .add(word, kind: kind.name);
        if (mounted) {
          setState(() {
            _kind = kind;
            _word = word;
          });
        }
    }
  }

  void _onKindChanged(SearchKind nextKind) {
    setState(() {
      _kind = nextKind;
      _autocompleteDebounce?.cancel();
      _autocompleteGeneration++;
      _clearAutocompleteState();
    });
    // 已有搜索词时保留它：结果区直接按新类型重新搜索，不用再输一遍。
    if (_searchFocusNode.hasFocus) _scheduleAutocomplete(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final word = _word;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          focusNode: _searchFocusNode,
          autofocus: word == null,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: _kind == SearchKind.user
                ? '搜索作者昵称或 Pixiv ID'
                : '关键词、PID 或作品链接，空格分隔多个标签',
            filled: true,
            fillColor: theme.colorScheme.surfaceContainerHigh,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清除',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: _clearInput,
                  ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(24),
              borderSide: BorderSide.none,
            ),
          ),
          onChanged: _scheduleAutocomplete,
          onSubmitted: _submit,
        ),
        actions: [
          if (_kind == SearchKind.illust)
            IconButton(
              icon: Badge(
                isLabelVisible: _filters.advancedCount > 0,
                label: Text('${_filters.advancedCount}'),
                child: const Icon(Icons.tune),
              ),
              tooltip: '高级搜索',
              onPressed: _showFilters,
            )
          else
            const SizedBox(width: 12),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: SegmentedButton<SearchKind>(
              segments: const [
                ButtonSegment(
                  value: SearchKind.illust,
                  icon: Icon(Icons.image_search_outlined),
                  label: Text('作品'),
                ),
                ButtonSegment(
                  value: SearchKind.user,
                  icon: Icon(Icons.person_search_outlined),
                  label: Text('作者'),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (values) => _onKindChanged(values.single),
            ),
          ),
          Expanded(
            child: _showSuggestions
                ? _SearchSuggestions(
                    input: _controller.text.trim(),
                    kind: _kind,
                    tags: _autocompleteTags,
                    loading: _autocompleteLoading,
                    error: _autocompleteError,
                    onSearch: () => _submit(_controller.text),
                    onPickTag: _pickAutocomplete,
                    onAppendTag: _appendAutocomplete,
                    onPickHistory: _pickHistory,
                  )
                : word == null
                ? _SearchLanding(
                    trending: _trendingTags,
                    onRetryTrending: () => setState(() => _trending = null),
                    onPick: (tag) {
                      _setInput(tag);
                      _submit(tag);
                    },
                    onPickHistory: _pickHistory,
                  )
                : _kind == SearchKind.user
                ? _UserSearchResults(key: ValueKey('user:$word'), word: word)
                : Column(
                    children: [
                      _QuickFilterBar(
                        filters: _filters,
                        onChanged: _applyFilters,
                        onOpenAll: _showFilters,
                      ),
                      if (_resolved?.willReturnNothing ?? false)
                        const _ConflictBanner(),
                      Expanded(
                        child: IllustGridView(
                          // key 让参数变化时重建分页器，重新发起搜索。
                          key: ValueKey('$word|${_filters.cacheKey}'),
                          emptyHint: '没有找到「$word」的相关作品。可调整筛选，或检查网络后重试',
                          // 不满足阈值的条目不丢弃，改用指定图片遮罩。
                          dimWhen: _filters.bookmarks.needsMask
                              ? (illust) => !_filters.bookmarks.matches(illust)
                              : null,
                          dimLabel: _filters.bookmarks.min == null
                              ? null
                              : (illust) =>
                                    '${illust.totalBookmarks} / ${_filters.bookmarks.min} 收藏',
                          createPaginator: (api) {
                            final filters = _filters;
                            return Paginator<Illust>(
                              first: () => api.search.illusts(
                                word,
                                target: filters.target,
                                sort: filters.sort,
                                aiType: filters.aiType,
                                age: filters.age,
                                startDate: filters.startDate,
                                endDate: filters.endDate,
                              ),
                              byNextUrl: api.illust.nextIllusts,
                              idOf: (item) => item.id,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// 高级筛选面板。编辑草稿，面板关闭（点应用或下滑收起）时一次性生效。
  Future<void> _showFilters() async {
    var draft = _filters;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(_SearchFilters next) => setSheetState(() => draft = next);
          return FractionallySizedBox(
            heightFactor: 0.92,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
                  child: Row(
                    children: [
                      Text(
                        '高级搜索',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: draft == _SearchFilters.defaults
                            ? null
                            : () => update(_SearchFilters.defaults),
                        icon: const Icon(Icons.restart_alt, size: 18),
                        label: const Text('全部重置'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      const _FilterSectionTitle('基础'),
                      const Text(
                        '匹配方式',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      for (final t in SearchTarget.values)
                        _ChoiceTile(
                          label: t.label,
                          selected: draft.target == t,
                          onTap: () => update(draft.copyWith(target: t)),
                        ),
                      const Divider(),
                      const Text(
                        '排序',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      for (final s in SearchSort.values)
                        _ChoiceTile(
                          label: s.label,
                          // popular_desc 需要 Premium，非会员会被服务端静默降级。
                          sublabel: s.requiresPremium
                              ? '需要 Premium，否则自动按最新排序'
                              : null,
                          selected: draft.sort == s,
                          onTap: () => update(draft.copyWith(sort: s)),
                        ),
                      const Divider(),
                      const _FilterSectionTitle('热度与内容'),
                      const Text(
                        '最低收藏数',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      _BookmarkThresholdSlider(
                        value: draft.bookmarks.min ?? 0,
                        onChanged: (threshold) => update(
                          draft.copyWith(
                            bookmarks: threshold == 0
                                ? BookmarkFilter.none
                                : BookmarkFilter(min: threshold),
                          ),
                        ),
                      ),
                      const Divider(),
                      const Text(
                        '年龄限制',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      for (final age in AgeRestriction.values)
                        _ChoiceTile(
                          label: age.label,
                          sublabel:
                              age == AgeRestriction.safeOnly &&
                                  draft.target == SearchTarget.exactMatchForTags
                              ? '与精确标签匹配冲突，会返回空结果'
                              : null,
                          selected: draft.age == age,
                          onTap: () => update(draft.copyWith(age: age)),
                        ),
                      const Divider(),
                      const _FilterSectionTitle('时间与 AI'),
                      const Text(
                        '投稿日期',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      _DateFilterTile(
                        label: '开始日期',
                        value: draft.startDate,
                        onChanged: (value) => update(
                          value == null
                              ? draft.copyWith(clearStartDate: true)
                              : draft.copyWith(startDate: value),
                        ),
                      ),
                      _DateFilterTile(
                        label: '结束日期',
                        value: draft.endDate,
                        onChanged: (value) => update(
                          value == null
                              ? draft.copyWith(clearEndDate: true)
                              : draft.copyWith(endDate: value),
                        ),
                      ),
                      const Divider(),
                      SwitchListTile(
                        dense: true,
                        title: const Text('隐藏 AI 生成作品'),
                        subtitle: const Text('由服务端过滤，比本地过滤更干净'),
                        value: draft.aiType == SearchAiType.hide,
                        onChanged: (v) => update(
                          v
                              ? draft.copyWith(aiType: SearchAiType.hide)
                              : draft.copyWith(clearAiType: true),
                        ),
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.check),
                        label: const Text('应用筛选'),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (mounted) _applyFilters(draft);
  }
}

/// 结果页顶部的快捷筛选：排序与匹配方式一键切换，生效中的高级筛选
/// 以可删除的 chip 列出，不必每次都打开完整面板。
class _QuickFilterBar extends StatelessWidget {
  const _QuickFilterBar({
    required this.filters,
    required this.onChanged,
    required this.onOpenAll,
  });

  final _SearchFilters filters;
  final ValueChanged<_SearchFilters> onChanged;
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context) {
    final startDate = filters.startDate;
    final endDate = filters.endDate;
    final minBookmarks = filters.bookmarks.min;
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        children: [
          _MenuChip<SearchSort>(
            icon: Icons.sort,
            label: filters.sort.label,
            values: SearchSort.values,
            selected: filters.sort,
            labelOf: (value) => value.label,
            onSelected: (value) => onChanged(filters.copyWith(sort: value)),
          ),
          const SizedBox(width: 8),
          _MenuChip<SearchTarget>(
            icon: Icons.manage_search,
            label: filters.target.label,
            values: SearchTarget.values,
            selected: filters.target,
            labelOf: (value) => value.label,
            onSelected: (value) => onChanged(filters.copyWith(target: value)),
          ),
          if (minBookmarks != null) ...[
            const SizedBox(width: 8),
            InputChip(
              label: Text('≥ $minBookmarks 收藏'),
              onPressed: onOpenAll,
              onDeleted: () =>
                  onChanged(filters.copyWith(bookmarks: BookmarkFilter.none)),
            ),
          ],
          if (filters.age != AgeRestriction.all) ...[
            const SizedBox(width: 8),
            InputChip(
              label: Text(filters.age.label),
              onPressed: onOpenAll,
              onDeleted: () =>
                  onChanged(filters.copyWith(age: AgeRestriction.all)),
            ),
          ],
          if (filters.aiType == SearchAiType.hide) ...[
            const SizedBox(width: 8),
            InputChip(
              label: const Text('隐藏 AI'),
              onPressed: onOpenAll,
              onDeleted: () => onChanged(filters.copyWith(clearAiType: true)),
            ),
          ],
          if (startDate != null) ...[
            const SizedBox(width: 8),
            InputChip(
              label: Text('${_formatDate(startDate)} 起'),
              onPressed: onOpenAll,
              onDeleted: () =>
                  onChanged(filters.copyWith(clearStartDate: true)),
            ),
          ],
          if (endDate != null) ...[
            const SizedBox(width: 8),
            InputChip(
              label: Text('至 ${_formatDate(endDate)}'),
              onPressed: onOpenAll,
              onDeleted: () => onChanged(filters.copyWith(clearEndDate: true)),
            ),
          ],
          const SizedBox(width: 8),
          ActionChip(
            avatar: const Icon(Icons.tune, size: 18),
            label: const Text('更多筛选'),
            onPressed: onOpenAll,
          ),
        ],
      ),
    );
  }
}

/// 点开是选项菜单的 chip。
class _MenuChip<T> extends StatelessWidget {
  const _MenuChip({
    required this.icon,
    required this.label,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final IconData icon;
  final String label;
  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final value in values)
        MenuItemButton(
          leadingIcon: Icon(value == selected ? Icons.check : null, size: 18),
          onPressed: () => onSelected(value),
          child: Text(labelOf(value)),
        ),
    ],
    builder: (context, controller, _) => ActionChip(
      avatar: Icon(icon, size: 18),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Text(label), const Icon(Icons.arrow_drop_down, size: 18)],
      ),
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
    ),
  );
}

/// 输入中的建议：直接搜索 / 匹配的历史 / Tag 补全。
class _SearchSuggestions extends ConsumerWidget {
  const _SearchSuggestions({
    required this.input,
    required this.kind,
    required this.tags,
    required this.loading,
    required this.error,
    required this.onSearch,
    required this.onPickTag,
    required this.onAppendTag,
    required this.onPickHistory,
  });

  final String input;
  final SearchKind kind;
  final List<Tag> tags;
  final bool loading;
  final Object? error;
  final VoidCallback onSearch;
  final ValueChanged<Tag> onPickTag;
  final ValueChanged<Tag> onAppendTag;
  final void Function(String value, SearchKind kind) onPickHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final needle = input.toLowerCase();
    final history = [
      for (final entry
          in ref.watch(searchHistoryProvider).valueOrNull ??
              const <SearchHistoryData>[])
        if (entry.value != input && entry.value.toLowerCase().contains(needle))
          entry,
    ].take(4).toList();
    final showTags = kind == SearchKind.illust;

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
      children: [
        ListTile(
          leading: const Icon(Icons.search),
          title: Text(
            '搜索「$input」',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(kind == SearchKind.user ? '作者' : '作品'),
          onTap: onSearch,
        ),
        for (final entry in history)
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(
              entry.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: _historyKindOf(entry.kind) == SearchKind.user
                ? const Icon(Icons.person_outline, size: 18)
                : null,
            onTap: () => onPickHistory(entry.value, _historyKindOf(entry.kind)),
          ),
        if (showTags) ...[
          const Divider(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Text(
                  'Tag 补全',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                if (loading)
                  const SizedBox.square(
                    dimension: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.5),
                  ),
              ],
            ),
          ),
          if (!loading && error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: UserHint(
                compact: true,
                icon: Icons.cloud_off_outlined,
                title: '自动补全暂不可用',
                body: error is PixivException
                    ? (error! as PixivException).userMessage
                    : '请继续输入或直接回车搜索。',
                tone: UserHintTone.warning,
              ),
            )
          else if (!loading && tags.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                '没有匹配的 Tag，可直接回车按关键词搜索。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final tag in tags)
              ListTile(
                leading: const Icon(Icons.tag),
                title: Text(tag.name),
                subtitle: tag.translation == null
                    ? null
                    : Text(tag.translation!),
                onTap: () => onPickTag(tag),
                trailing: IconButton(
                  tooltip: '填入并继续输入',
                  icon: const Icon(Icons.north_west, size: 18),
                  onPressed: () => onAppendTag(tag),
                ),
              ),
        ],
      ],
    );
  }
}

/// 热门标签：带代表作封面的方形卡片，比纯文字 chip 更好挑。
class _TrendingTagsSliver extends StatelessWidget {
  const _TrendingTagsSliver({
    required this.future,
    required this.onRetry,
    required this.onPick,
  });

  final Future<List<TrendingTag>> future;
  final VoidCallback onRetry;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<TrendingTag>>(
    future: future,
    builder: (context, snapshot) {
      final theme = Theme.of(context);
      if (snapshot.connectionState != ConnectionState.done) {
        return const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
          ),
        );
      }
      if (snapshot.hasError) {
        final error = snapshot.error;
        final message = error is PixivException
            ? error.userMessage
            : '热门标签加载失败：$error';
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: UserHint(
              compact: true,
              icon: Icons.cloud_off_outlined,
              title: message,
              body: NetworkHints.needProxy,
              actionLabel: '重试',
              onAction: onRetry,
              tone: UserHintTone.warning,
            ),
          ),
        );
      }
      final tags = snapshot.data ?? const <TrendingTag>[];
      if (tags.isEmpty) {
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: Text(
              '暂时没有热门标签',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ),
        );
      }
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 160,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemCount: tags.length,
          itemBuilder: (context, index) =>
              _TrendingTagTile(tag: tags[index], onPick: onPick),
        ),
      );
    },
  );
}

class _TrendingTagTile extends StatelessWidget {
  const _TrendingTagTile({required this.tag, required this.onPick});

  final TrendingTag tag;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final cover = tag.illust;
    final imageUrl = cover == null
        ? null
        : Illust.fromJson(cover).imageUrls.squareMedium;
    final translation = tag.translation;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PixivImage(url: imageUrl),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.center,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0xC0000000)],
              ),
            ),
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 7,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '#${tag.tag}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (translation != null)
                  Text(
                    translation,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
              ],
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => onPick(tag.searchWord),
              splashColor: Colors.white24,
            ),
          ),
        ],
      ),
    );
  }
}

class _BookmarkThresholdSlider extends StatelessWidget {
  const _BookmarkThresholdSlider({
    required this.value,
    required this.onChanged,
  });

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final thresholds = BookmarkFilter.thresholds;
    final rawIndex = thresholds.indexOf(value);
    final index = rawIndex < 0 ? 0 : rawIndex;
    final label = value == 0 ? '不限' : '≥ $value';
    return Column(
      children: [
        Row(
          children: [
            Text('不限', style: Theme.of(context).textTheme.bodySmall),
            Expanded(
              child: Slider(
                value: index.toDouble(),
                min: 0,
                max: (thresholds.length - 1).toDouble(),
                divisions: thresholds.length - 1,
                label: label,
                onChanged: (position) =>
                    onChanged(thresholds[position.round()]),
              ),
            ),
            Text('5 万', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        Text(
          value == 0 ? '不限制收藏数' : '低于 $value 收藏的作品使用遮罩，仍可打开详情',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// 高级搜索中的分组标题。
class _FilterSectionTitle extends StatelessWidget {
  const _FilterSectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onPrimaryContainer,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

class _ConflictBanner extends StatelessWidget {
  const _ConflictBanner();

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.errorContainer,
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Text('“全年龄”排除语法与“精确标签匹配”冲突，请改用部分匹配。'),
    ),
  );
}

class _DateFilterTile extends StatelessWidget {
  const _DateFilterTile({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(value == null ? '不限' : _formatDate(value!)),
    trailing: value == null
        ? const Icon(Icons.calendar_month_outlined)
        : IconButton(
            icon: const Icon(Icons.clear),
            tooltip: '清除',
            onPressed: () => onChanged(null),
          ),
    onTap: () async {
      final picked = await showDatePicker(
        context: context,
        firstDate: DateTime(2007),
        lastDate: DateTime.now(),
        initialDate: value ?? DateTime.now(),
      );
      if (picked != null) onChanged(picked);
    },
  );
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.label,
    required this.selected,
    required this.onTap,
    this.sublabel,
  });

  final String label;
  final String? sublabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: Icon(
      selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
    ),
    title: Text(label),
    subtitle: sublabel == null ? null : Text(sublabel!),
    onTap: onTap,
  );
}
