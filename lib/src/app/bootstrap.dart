import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:path_provider/path_provider.dart';

import '../data/db/app_database.dart';
import '../platform/image_cache_store.dart';
import '../platform/windows/protocol_registrar.dart';
import 'diagnostics.dart';
import 'providers.dart';

/// 启动结果。[protocolRegistered] 为 false 时，Windows 上的 OAuth 深链回调
/// 不可用，UI 应提示用户改用手动 token 登录。
class BootstrapResult {
  const BootstrapResult({
    required this.container,
    required this.protocolRegistered,
  });

  final ProviderContainer container;
  final bool protocolRegistered;
}

Future<BootstrapResult> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 诊断日志落到应用支持目录。桌面端没有 logcat，出问题只能靠这份文件。
  try {
    final directory = await getApplicationSupportDirectory();
    await DiagnosticLog.initialize(directory: directory.path);
  } catch (_) {
    // 目录不可用时诊断日志降级为纯内存，不影响启动。
  }

  // 每次启动都比对注册表里的命令行 —— debug / release 产物路径不同，
  // 用户还可能移动目录，注册表指向旧路径会静默失效。
  var protocolRegistered = true;
  if (Platform.isWindows) {
    protocolRegistered = await WindowsProtocolRegistrar.ensureRegistered();
  }

  final container = ProviderContainer();

  // 必须先恢复网络配置，再构建 API 与认证服务。否则首次读取先使用直连，
  // 随后的代理 load() 会在 OAuth 进行中重置认证服务。
  await container.read(proxyControllerProvider).load();

  // 回到前台时重新检测系统代理：用户常在后台切换 Wi-Fi 代理或 Clash 的
  // 系统代理开关。值没变不会通知，不会无谓地重建连接池。
  // 监听器注册在 WidgetsBinding 上，随应用常驻，无需保留引用。
  AppLifecycleListener(
    onResume: () =>
        unawaited(container.read(proxyControllerProvider).refreshSystemProxy()),
  );

  // 主题与 API 语言要在首屏构建前恢复，避免明暗主题闪烁，也让首个请求就带上
  // 用户选择的语言头。
  await container.read(settingsControllerProvider).load();

  // 从存储恢复登录态。不在这里强制刷新 token —— 那会把启动卡在 loading 上。
  await container.read(authServiceProvider).restore();

  // 图片已改用独立缓存池，旧默认池里的文件不会再被读到，只占磁盘。
  // 只做一次；放后台，不拖慢首屏。
  unawaited(_purgeLegacyImageCache(container));

  return BootstrapResult(
    container: container,
    protocolRegistered: protocolRegistered,
  );
}

const _legacyImageCachePurgedKey = 'cache.legacy_image_cache_purged';

Future<void> _purgeLegacyImageCache(ProviderContainer container) async {
  try {
    final db = container.read(appDatabaseProvider);
    final done =
        await (db.select(db.appKv)
              ..where((t) => t.key.equals(_legacyImageCachePurgedKey)))
            .getSingleOrNull();
    if (done != null) return;
    await ImageCacheStore.purgeLegacyCache();
    await db
        .into(db.appKv)
        .insertOnConflictUpdate(
          AppKvCompanion.insert(
            key: _legacyImageCachePurgedKey,
            value: const Value('1'),
          ),
        );
  } catch (error, stack) {
    DiagnosticLog.record(
      'Legacy image cache purge failed',
      error: error,
      stackTrace: stack,
      tag: 'cache',
    );
  }
}
