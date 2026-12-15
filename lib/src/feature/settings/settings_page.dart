import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/pixiv_api.dart';
import '../../app/app_navigator.dart';
import '../../app/diagnostics.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../data/auth/auth_state.dart';
import '../../data/db/app_database.dart';
import '../../data/settings/settings_controller.dart';
import '../../platform/image_cache_store.dart';
import '../../platform/proxy_settings.dart';
import '../../widget/operation_feedback.dart';
import '../../widget/pixora_primitives.dart';
import '../../widget/user_hint.dart';
import '../auth/account_switch_sheet.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static const _languages = <(String, String)>[
    ('zh-CN', '简体中文'),
    ('zh-TW', '繁體中文'),
    ('ja', '日本語'),
    ('en', 'English'),
    ('ko', '한국어'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider);
    final authState = ref.watch(authStateProvider).valueOrNull;
    final account = authState?.accountOrNull;
    final muteCount = ref.watch(muteStoreProvider).length;
    final downloadCount = ref.watch(downloadManagerProvider).tasks.length;

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          if (account != null) _AccountCard(account: account, state: authState),
          const _SectionTitle('外观与语言'),
          _SettingsCard(
            children: [
              _NavigationTile(
                icon: Icons.brightness_6_outlined,
                title: '主题模式',
                subtitle: '自动检测、白天、黑夜或 Pixora 主推色',
                value: _themeLabel(settings.themeMode),
                onTap: () => _chooseTheme(context, settings),
              ),
              _NavigationTile(
                icon: Icons.translate,
                title: 'Pixiv 提示语言',
                // 只影响服务端返回的 user_message。应用自身界面文案目前是
                // 硬编码中文，与这一项无关 —— 标题必须说清楚，否则用户会
                // 以为整个界面可以切换语言。
                subtitle: '仅影响 Pixiv 返回的提示与错误文案，不改变应用界面语言',
                value: _languageLabel(settings.uiLanguage),
                onTap: () => _chooseLanguage(
                  context,
                  title: 'Pixiv 提示语言',
                  selected: settings.uiLanguage,
                  onSelected: settings.setUiLanguage,
                ),
              ),
              _NavigationTile(
                icon: Icons.label_outline,
                title: '内容翻译语言',
                subtitle: '作品标题与标签的翻译语言',
                value: _languageLabel(settings.contentLanguage),
                onTap: () => _chooseLanguage(
                  context,
                  title: '内容翻译语言',
                  selected: settings.contentLanguage,
                  onSelected: settings.setContentLanguage,
                ),
              ),
            ],
          ),
          if (account != null) ...[
            const _SectionTitle('Pixiv 账号偏好'),
            const _SettingsCard(children: [_AccountPreferenceTiles()]),
          ],
          const _SectionTitle('网络'),
          _SettingsCard(
            children: [
              _NavigationTile(
                icon: Icons.vpn_lock_outlined,
                title: '网络代理',
                subtitle: '应用底层不读系统代理；这里可显式指定',
                value: _proxyLabel(ref),
                onTap: () => AppNavigator.openProxySettings(context),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: UserHint(
              compact: true,
              icon: Icons.vpn_lock_outlined,
              title: '代理与连通性',
              body:
                  '${NetworkHints.needProxy}\n${NetworkHints.browserNotEnough}',
              tone: UserHintTone.info,
            ),
          ),
          const _SectionTitle('内容与数据'),
          _SettingsCard(
            children: [
              _NavigationTile(
                icon: Icons.leaderboard_outlined,
                title: '排行榜偏好',
                subtitle: '选择排行页中可以切换的榜单',
                value: settings.rankingPreferencesConfigured
                    ? '${settings.rankingModes.length} 项'
                    : '未设置',
                onTap: () => AppNavigator.openRankingPreferences(context),
              ),
              ListTile(
                leading: const _SettingIcon(Icons.favorite_outline),
                title: const Text('卡片收藏按钮位置'),
                subtitle: Text(settings.bookmarkButtonCorner.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _chooseBookmarkCorner(context, settings),
              ),
              SwitchListTile(
                secondary: const _SettingIcon(Icons.no_adult_content_outlined),
                title: const Text('R18 图片遮罩'),
                subtitle: const Text('默认关闭；开启后用统一遮罩图替换 R18 / R18G 预览，点击进入详情'),
                value: settings.maskR18,
                onChanged: settings.setMaskR18,
              ),
              _NavigationTile(
                icon: Icons.visibility_off_outlined,
                title: '屏蔽名单',
                subtitle: '精确标签、通配符、正则、画师与作品',
                value: '$muteCount 条',
                onTap: () => AppNavigator.openMuteSettings(context),
              ),
              _NavigationTile(
                icon: Icons.save_alt_outlined,
                title: '下载设置',
                subtitle: '保存目录、分类子目录和文件名模板',
                value: settings.downloadPreferences.categoryPreset.label,
                onTap: () => AppNavigator.openDownloadSettings(context),
              ),
              _NavigationTile(
                icon: Icons.download_outlined,
                title: '下载管理',
                subtitle: '查看下载任务、进度和保存位置；失败时优先检查代理',
                value: '$downloadCount 项',
                onTap: () => AppNavigator.openDownloads(context),
              ),
              const _ImageCacheTile(),
            ],
          ),
          if (account != null) ...[
            const _SectionTitle('账号'),
            _SettingsCard(
              children: [
                _NavigationTile(
                  icon: Icons.switch_account_outlined,
                  title: '账号管理',
                  subtitle: '切换、添加或移除本机账号',
                  onTap: () => showAccountSwitchSheet(context),
                ),
                _NavigationTile(
                  icon: Icons.logout,
                  title: '退出当前账号',
                  subtitle: '只删除本机保存的登录凭据',
                  danger: true,
                  onTap: () => _confirmSignOut(context, ref),
                ),
              ],
            ),
          ],
          const _SectionTitle('关于'),
          _SettingsCard(
            children: [
              _NavigationTile(
                icon: Icons.campaign_outlined,
                title: '官方公告',
                subtitle: 'pixiv 的服务与活动公告',
                onTap: () => AppNavigator.openAnnouncements(context),
              ),
              _NavigationTile(
                icon: Icons.auto_stories_outlined,
                title: '特辑',
                subtitle: 'pixiv 官方策划的专题文章',
                onTap: () => AppNavigator.openSpotlight(context),
              ),
              _NavigationTile(
                icon: Icons.bug_report_outlined,
                title: '诊断日志',
                subtitle: '导出最近的应用错误记录，便于反馈问题',
                value: '${DiagnosticLog.entries.length} 条',
                onTap: () => AppNavigator.openDiagnostics(context),
              ),
            ],
          ),
          const _SettingsCard(
            children: [
              ListTile(
                leading: _SettingIcon(Icons.info_outline),
                title: Text('Pixora · 绘光'),
                subtitle: Text('第三方 Pixiv 客户端 · Android / iOS / Windows'),
                trailing: Text('v1.4.0'),
              ),
              ListTile(
                leading: _SettingIcon(Icons.security_outlined),
                title: Text('凭据安全'),
                subtitle: Text('refresh_token 仅保存在本机系统密钥库'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _themeLabel(AppThemeMode mode) => mode.label;

  /// 代理入口右侧的状态文案。
  static String _proxyLabel(WidgetRef ref) {
    final controller = ref.watch(proxyControllerProvider);
    return switch (controller.source) {
      ProxySource.manual => controller.settings.authority ?? '已启用',
      ProxySource.system => '跟随系统',
      ProxySource.none => '直连',
    };
  }

  static String _languageLabel(String code) {
    for (final (value, label) in _languages) {
      if (value == code) return label;
    }
    return code;
  }

  Future<void> _chooseBookmarkCorner(
    BuildContext context,
    SettingsController settings,
  ) async {
    final selected = await showModalBottomSheet<BookmarkButtonCorner>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: RadioGroup<BookmarkButtonCorner>(
          groupValue: settings.bookmarkButtonCorner,
          onChanged: (value) => Navigator.of(context).pop(value),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text(
                  '收藏按钮位置',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              for (final corner in BookmarkButtonCorner.values)
                RadioListTile<BookmarkButtonCorner>(
                  value: corner,
                  title: Text(corner.label),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected != null) {
      await settings.setBookmarkButtonCorner(selected);
    }
  }

  Future<void> _chooseTheme(
    BuildContext context,
    SettingsController settings,
  ) async {
    final selected = await showModalBottomSheet<AppThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('主题模式', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  '选择最适合你画廊氛围的配色方案',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.55,
                  children: [
                    for (final mode in AppThemeMode.values)
                      _ThemeSwatchCard(
                        mode: mode,
                        selected: settings.themeMode == mode,
                        onTap: () => Navigator.of(sheetContext).pop(mode),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected != null) await settings.setThemeMode(selected);
  }

  Future<void> _chooseLanguage(
    BuildContext context, {
    required String title,
    required String selected,
    required Future<void> Function(String value) onSelected,
  }) async {
    final value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: RadioGroup<String>(
          groupValue: selected,
          onChanged: (value) => Navigator.of(context).pop(value),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              for (final (code, label) in _languages)
                RadioListTile<String>(
                  value: code,
                  title: Text(label),
                  subtitle: Text(code),
                ),
            ],
          ),
        ),
      ),
    );
    if (value != null) await onSelected(value);
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出当前账号？'),
        content: const Text('会删除本机保存的登录凭据，不影响你的 Pixiv 账号。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final feedback = ref.read(operationFeedbackProvider);
    feedback.pending(key: 'sign-out', title: '正在退出账号');
    try {
      await ref.read(authServiceProvider).signOut();
      feedback.success(key: 'sign-out', title: '已退出当前账号');
      if (context.mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (error) {
      feedback.error(
        key: 'sign-out',
        title: '退出账号失败',
        message: operationErrorMessage(error),
      );
    }
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.account, required this.state});

  final Account account;
  final AuthState? state;

  @override
  Widget build(BuildContext context) {
    final needsReauth = state is AuthNeedsReauth || account.needsReauth;
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: ListTile(
        leading: CircleAvatar(
          child: Text(
            account.name.isEmpty ? '?' : account.name.characters.first,
          ),
        ),
        title: Text(account.name),
        subtitle: Text('@${account.account}'),
        trailing: Chip(
          label: Text(needsReauth ? '需要登录' : '凭据有效'),
          avatar: Icon(
            needsReauth ? Icons.warning_amber_rounded : Icons.verified_outlined,
            size: 16,
          ),
          side: BorderSide.none,
          backgroundColor: needsReauth
              ? colors.errorContainer
              : colors.primaryContainer,
        ),
      ),
    );
  }
}

class _AccountPreferenceTiles extends ConsumerStatefulWidget {
  const _AccountPreferenceTiles();

  @override
  ConsumerState<_AccountPreferenceTiles> createState() =>
      _AccountPreferenceTilesState();
}

class _AccountPreferenceTilesState
    extends ConsumerState<_AccountPreferenceTiles> {
  bool? _showAi;
  bool? _restrictedMode;
  Object? _error;
  bool _updatingAi = false;
  bool _updatingRestricted = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(pixivApiProvider);
      final values = await Future.wait([
        api.user.aiShowSetting(),
        api.user.restrictedMode(),
      ]);
      if (!mounted) return;
      setState(() {
        _showAi = values[0];
        _restrictedMode = values[1];
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _setAi(bool value) async {
    final previous = _showAi;
    setState(() {
      _showAi = value;
      _updatingAi = true;
    });
    final feedback = ref.read(operationFeedbackProvider);
    feedback.pending(
      key: 'account-ai-setting',
      title: '正在更新 AI 作品偏好',
      delay: const Duration(milliseconds: 350),
    );
    try {
      await ref.read(pixivApiProvider).user.setAiShowSetting(value);
      feedback.success(key: 'account-ai-setting', title: 'AI 作品偏好已更新');
    } catch (error) {
      if (mounted) setState(() => _showAi = previous);
      feedback.error(
        key: 'account-ai-setting',
        title: 'AI 作品偏好更新失败',
        message: operationErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _updatingAi = false);
    }
  }

  Future<void> _setRestricted(bool value) async {
    final previous = _restrictedMode;
    setState(() {
      _restrictedMode = value;
      _updatingRestricted = true;
    });
    final feedback = ref.read(operationFeedbackProvider);
    feedback.pending(
      key: 'account-restricted-setting',
      title: '正在更新受限模式',
      delay: const Duration(milliseconds: 350),
    );
    try {
      await ref.read(pixivApiProvider).user.setRestrictedMode(value);
      feedback.success(key: 'account-restricted-setting', title: '受限模式已更新');
    } catch (error) {
      if (mounted) setState(() => _restrictedMode = previous);
      feedback.error(
        key: 'account-restricted-setting',
        title: '受限模式更新失败',
        message: operationErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _updatingRestricted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _showAi == null) {
      return ListTile(
        leading: const _SettingIcon(Icons.cloud_off_outlined),
        title: const Text('账号偏好读取失败'),
        subtitle: Text(
          _error is PixivException
              ? (_error! as PixivException).userMessage
              : '$_error',
        ),
        trailing: IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: '重试',
          onPressed: _load,
        ),
      );
    }
    if (_showAi == null && _restrictedMode == null) {
      return const ListTile(
        leading: _SettingIcon(Icons.manage_accounts_outlined),
        title: Text('正在读取账号偏好'),
        subtitle: Text('正在连接 Pixiv…'),
        trailing: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return Column(
      children: [
        SwitchListTile(
          secondary: const _SettingIcon(Icons.auto_awesome_outlined),
          title: const Text('推荐中显示 AI 作品'),
          subtitle: const Text('设置跟随当前 Pixiv 账号'),
          value: _showAi ?? true,
          onChanged: _showAi == null || _updatingAi ? null : _setAi,
        ),
        SwitchListTile(
          secondary: const _SettingIcon(Icons.health_and_safety_outlined),
          title: const Text('受限模式'),
          subtitle: const Text('由 Pixiv 服务端过滤敏感内容'),
          value: _restrictedMode ?? false,
          onChanged: _restrictedMode == null || _updatingRestricted
              ? null
              : _setRestricted,
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => PixoraSectionHeader(text);
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PixoraGroupedCard(children: children);
}

class _ThemeSwatchCard extends StatelessWidget {
  const _ThemeSwatchCard({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final AppThemeMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    final (bg, card, accent, textColor) = switch (mode) {
      AppThemeMode.light => (
        const Color(0xFFF7F8F5),
        const Color(0xFFFFFFFF),
        const Color(0xFF79A85B),
        const Color(0xFF1A1D19),
      ),
      AppThemeMode.dark => (
        const Color(0xFF0E110E),
        const Color(0xFF1A1F1A),
        const Color(0xFF9AC97D),
        const Color(0xFFEDF1EA),
      ),
      AppThemeMode.pixora => (
        const Color(0xFFE9EDE2),
        const Color(0xFFF5F8F0),
        const Color(0xFF79A85B),
        const Color(0xFF1E2E1C),
      ),
      AppThemeMode.system => (
        theme.colorScheme.surface,
        theme.colorScheme.surfaceContainerLow,
        theme.colorScheme.primary,
        theme.colorScheme.onSurface,
      ),
    };

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PixoraRadius.panel),
        side: BorderSide(
          color: selected ? theme.colorScheme.primary : ext.cardBorderColor,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 28,
                      decoration: BoxDecoration(
                        color: card,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: textColor.withValues(alpha: 0.1),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Container(
                              height: 6,
                              decoration: BoxDecoration(
                                color: textColor.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.check_circle_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ],
              ),
              const Spacer(),
              Text(
                mode.label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
              Text(
                switch (mode) {
                  AppThemeMode.system => '跟随系统明暗',
                  AppThemeMode.light => '净白画廊',
                  AppThemeMode.dark => '深炭墨沉浸',
                  AppThemeMode.pixora => '灰绿品牌主推',
                },
                style: TextStyle(
                  fontSize: 11,
                  color: textColor.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 图片缓存占用与清理。已下载的作品不在缓存里，清理不影响下载。
class _ImageCacheTile extends ConsumerStatefulWidget {
  const _ImageCacheTile();

  @override
  ConsumerState<_ImageCacheTile> createState() => _ImageCacheTileState();
}

class _ImageCacheTileState extends ConsumerState<_ImageCacheTile> {
  int? _bytes;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    try {
      final bytes = await ImageCacheStore.diskUsageBytes();
      if (mounted) setState(() => _bytes = bytes);
    } catch (_) {
      // 统计失败只是不显示数字，不影响清理。
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除图片缓存？'),
        content: const Text('浏览过的缩略图和原图需要重新下载。已下载保存的作品不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    final feedback = ref.read(operationFeedbackProvider);
    try {
      await ImageCacheStore.clear();
      feedback.success(key: 'image-cache-clear', title: '图片缓存已清除');
    } catch (error) {
      feedback.error(
        key: 'image-cache-clear',
        title: '清除缓存失败',
        message: operationErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _clearing = false);
      await _measure();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return ListTile(
      leading: const _SettingIcon(Icons.cleaning_services_outlined),
      title: const Text('图片缓存'),
      subtitle: const Text('缩略图保留 14 天、原图保留 7 天，超出上限自动淘汰'),
      trailing: _clearing
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(
              bytes == null ? '…' : formatBytes(bytes),
              style: Theme.of(context).textTheme.bodySmall,
            ),
      onTap: _clearing ? null : _clear,
    );
  }
}

class _NavigationTile extends StatelessWidget {
  const _NavigationTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = danger ? Theme.of(context).colorScheme.error : null;
    return ListTile(
      leading: _SettingIcon(icon, color: color),
      title: Text(title, style: TextStyle(color: color)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != null)
            Text(value!, style: Theme.of(context).textTheme.bodySmall),
          if (value != null) const SizedBox(width: 6),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _SettingIcon extends StatelessWidget {
  const _SettingIcon(this.icon, {this.color});
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Icon(icon, color: color ?? Theme.of(context).colorScheme.primary);
}
