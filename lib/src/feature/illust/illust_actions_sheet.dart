import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigator.dart';
import '../../api/pixiv_api.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../widget/pixora_colors.dart';
import '../../widget/operation_feedback.dart';
import '../mute/mute_actions.dart';
import 'bookmark_toggle.dart';
import 'download_pages_sheet.dart';
import 'illust_more_actions.dart';

enum _SheetFollowUp { downloadPages, mute, report }

Future<void> showIllustActionsSheet(
  BuildContext context,
  WidgetRef ref,
  Illust illust,
) async {
  final followUp = await showModalBottomSheet<_SheetFollowUp>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => _IllustActionsSheet(illust: illust),
  );
  if (followUp == null || !context.mounted) return;
  final current = ref.read(objectPoolProvider).illusts.get(illust.id) ?? illust;
  switch (followUp) {
    case _SheetFollowUp.downloadPages:
      await showDownloadPagesSheet(context, ref, current);
    case _SheetFollowUp.mute:
      await showMuteSheet(context, ref, current);
    case _SheetFollowUp.report:
      await showIllustReportSheet(context, ref, current);
  }
}

class _IllustActionsSheet extends ConsumerStatefulWidget {
  const _IllustActionsSheet({required this.illust});

  final Illust illust;

  @override
  ConsumerState<_IllustActionsSheet> createState() =>
      _IllustActionsSheetState();
}

class _IllustActionsSheetState extends ConsumerState<_IllustActionsSheet> {
  bool _bookmarking = false;
  bool _downloading = false;

  Illust get _current =>
      ref.read(objectPoolProvider).illusts.get(widget.illust.id) ??
      widget.illust;

  Future<void> _toggleBookmark({required bool private}) async {
    if (_bookmarking) return;
    setState(() => _bookmarking = true);
    final result = await toggleBookmark(ref, _current, private: private);
    if (result != null && mounted) Navigator.of(context).pop();
    if (mounted) setState(() => _bookmarking = false);
  }

  Future<void> _download() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    final feedback = ref.read(operationFeedbackProvider);
    final navigator = Navigator.of(context);
    feedback.pending(
      key: 'download-prepare',
      title: '正在准备原图下载',
      message: '正在读取原图信息并加入下载队列…',
    );
    try {
      var illust = _current;
      if (illust.originalImageUrls.isEmpty) {
        final detail = await ref
            .read(pixivApiProvider)
            .illust
            .detail(illust.id);
        illust = ref.read(objectPoolProvider).illusts.put(detail);
      }
      final added = await ref
          .read(downloadManagerProvider)
          .enqueueIllust(illust);
      if (!mounted) return;
      Navigator.of(context).pop();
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
    } on PixivException catch (error) {
      feedback.error(
        key: 'download-prepare',
        title: '准备下载失败',
        message: error.userMessage,
      );
    } catch (error) {
      feedback.error(
        key: 'download-prepare',
        title: '准备下载失败',
        message: operationErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  void _openDetail() {
    Navigator.of(context).pop();
    AppNavigator.openIllust(context, widget.illust.id);
  }

  void _chooseDownloadPages() {
    final illust = _current;
    if (!illust.isMultiPage || !mounted) return;
    Navigator.of(context).pop(_SheetFollowUp.downloadPages);
  }

  void _openMuteSheet() {
    Navigator.of(context).pop(_SheetFollowUp.mute);
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    final theme = Theme.of(context);
    final isPrivateBookmarked = current.isBookmarkedPrivate;
    final isBookmarked = current.isBookmarked || isPrivateBookmarked;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                current.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${current.user.name} · ${current.totalBookmarks} 收藏'
                '${current.pageCount > 1 ? ' · ${current.pageCount} 张' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: _QuickAction(
                    icon: isPrivateBookmarked
                        ? Icons.lock
                        : isBookmarked
                        ? Icons.favorite
                        : Icons.favorite_border,
                    label: isPrivateBookmarked
                        ? '私密收藏'
                        : isBookmarked
                        ? '取消收藏'
                        : '收藏',
                    color: isPrivateBookmarked
                        ? PixoraColors.bookmarkPrivate
                        : isBookmarked
                        ? PixoraColors.bookmark
                        : theme.colorScheme.primary,
                    busy: _bookmarking,
                    onTap: () => _toggleBookmark(private: false),
                    onLongPress: () => _toggleBookmark(private: true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickAction(
                    icon: Icons.download_outlined,
                    label: '下载原图',
                    busy: _downloading,
                    onTap: _download,
                    onLongPress: current.isMultiPage
                        ? _chooseDownloadPages
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickAction(
                    icon: Icons.open_in_new,
                    label: '查看详情',
                    onTap: _openDetail,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.visibility_off_outlined),
              title: const Text('屏蔽作品、画师或标签'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openMuteSheet,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.share_outlined),
              title: const Text('分享作品'),
              onTap: () =>
                  IllustMoreActions.share(ref, _current, context: context),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link),
              title: const Text('复制作品链接'),
              onTap: () => IllustMoreActions.copyLink(ref, _current),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.open_in_browser),
              title: const Text('在浏览器中打开'),
              onTap: () => IllustMoreActions.openInBrowser(ref, _current),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.flag_outlined,
                color: theme.colorScheme.error,
              ),
              title: Text(
                '举报作品',
                style: TextStyle(color: theme.colorScheme.error),
              ),
              onTap: () => Navigator.of(context).pop(_SheetFollowUp.report),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.color,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PixoraRadius.panel),
        side: BorderSide(color: ext.cardBorderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        onLongPress: busy ? null : onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(icon, color: color, size: 24),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
