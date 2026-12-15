import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigator.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../data/auth/auth_state.dart';
import '../../widget/pixiv_image.dart';
import '../../widget/pixora_primitives.dart';
import '../../widget/user_hint.dart';
import '../auth/account_switch_sheet.dart';
import '../mute/mute_settings_page.dart';
import '../user/following_list.dart';
import 'account_info_page.dart';

class PersonalHubPage extends ConsumerWidget {
  const PersonalHubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    final state = ref.watch(authStateProvider).valueOrNull;
    final account = state?.accountOrNull;
    final historyCount = ref.watch(browseHistoryProvider).valueOrNull?.length;
    final muteCount = ref.watch(muteStoreProvider).length;
    final downloadCount = ref.watch(downloadManagerProvider).tasks.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的'),
        actions: [
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => AppNavigator.openSettings(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (account != null) ...[
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(PixoraRadius.sheet),
                border: Border.all(color: ext.cardBorderColor),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
                    theme.colorScheme.surfaceContainerLow,
                  ],
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.colorScheme.surface,
                          border: Border.all(
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.45,
                            ),
                            width: 1.5,
                          ),
                        ),
                        child: ClipOval(
                          child: PixivImage(
                            url: account.profileImageUrl,
                            width: 64,
                            height: 64,
                            placeholderWidget: const Icon(
                              Icons.person,
                              size: 32,
                            ),
                            errorWidget: const Icon(Icons.person, size: 32),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    account.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleLarge,
                                  ),
                                ),
                                if (account.isPremium) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.workspace_premium_rounded,
                                    size: 18,
                                    color: Colors.amber,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '@${account.account} · ID ${account.userId}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: '切换账号',
                        onPressed: () => showAccountSwitchSheet(context),
                        icon: const Icon(
                          Icons.switch_account_outlined,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.person_outline, size: 18),
                          label: const Text('个人主页'),
                          onPressed: () =>
                              AppNavigator.openUser(context, account.userId),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.badge_outlined, size: 18),
                          label: const Text('账号信息'),
                          onPressed: () => AppNavigator.push(
                            context,
                            const AccountInfoPage(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ] else ...[
            const UserHint(
              compact: true,
              icon: Icons.person_off_outlined,
              title: '当前未登录',
              body: '登录后可同步收藏与动态；浏览历史、下载和屏蔽名单仍可本机使用。',
              tone: UserHintTone.info,
            ),
            const SizedBox(height: 16),
          ],

          // 快捷入口宫格：高频功能一屏直达。
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.05,
            children: [
              _QuickCard(
                icon: Icons.download_outlined,
                title: '下载管理',
                caption: downloadCount == 0 ? '暂无任务' : '$downloadCount 项记录',
                onTap: () => AppNavigator.openDownloads(context),
              ),
              _QuickCard(
                icon: Icons.history_rounded,
                title: '浏览历史',
                caption: historyCount == null ? '本机记录' : '$historyCount 条足迹',
                onTap: () => AppNavigator.openBrowseHistory(context),
              ),
              _QuickCard(
                icon: Icons.menu_book_outlined,
                title: '小说阅读',
                caption: '推荐与连载',
                onTap: () => AppNavigator.openNovelList(context),
              ),
              if (account != null)
                _QuickCard(
                  icon: Icons.people_outline_rounded,
                  title: '关注画师',
                  caption: '公开与私密关注',
                  onTap: () => AppNavigator.push(
                    context,
                    FollowingListPage(userId: account.userId),
                  ),
                )
              else
                _QuickCard(
                  icon: Icons.visibility_off_outlined,
                  title: '屏蔽名单',
                  caption: '$muteCount 条规则',
                  onTap: () =>
                      AppNavigator.push(context, const MuteSettingsPage()),
                ),
            ],
          ),

          const PixoraSectionHeader('更多与管理'),
          PixoraGroupedCard(
            children: [
              if (account != null)
                _HubTile(
                  icon: Icons.notifications_none_rounded,
                  title: '通知',
                  subtitle: '收藏、关注与评论动态',
                  onTap: () => AppNavigator.openNotifications(context),
                ),
              if (account != null)
                _HubTile(
                  icon: Icons.bookmark_added_outlined,
                  title: '追更',
                  subtitle: '追更的连载漫画与小说',
                  onTap: () => AppNavigator.openWatchlist(context),
                ),
              if (account != null)
                _HubTile(
                  icon: Icons.visibility_off_outlined,
                  title: '过滤词与屏蔽名单',
                  subtitle: '标签、通配符、正则、画师和作品',
                  trailing: '$muteCount 条',
                  onTap: () =>
                      AppNavigator.push(context, const MuteSettingsPage()),
                ),
              _HubTile(
                icon: Icons.settings_outlined,
                title: '应用设置',
                subtitle: '主题、语言、代理与下载偏好',
                onTap: () => AppNavigator.openSettings(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickCard extends StatelessWidget {
  const _QuickCard({
    required this.icon,
    required this.title,
    required this.caption,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(
                    alpha: 0.7,
                  ),
                  borderRadius: BorderRadius.circular(PixoraRadius.card),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubTile extends StatelessWidget {
  const _HubTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(title),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing != null)
            Text(
              trailing!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right_rounded,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
      enabled: onTap != null,
      onTap: onTap,
    );
  }
}
