import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/src/app/providers.dart';
import 'package:pixora/src/data/db/app_database.dart';
import 'package:pixora/src/platform/proxy_settings.dart';

/// 代理变更只能更换底层连接池；重建客户端会销毁认证服务并丢失 OAuth 回调。
void main() {
  late AppDatabase database;
  late ProviderContainer container;
  late int clientBuilds;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
    clientBuilds = 0;
    container.listen(pixivClientsProvider, (_, _) => clientBuilds++);
    container.read(pixivClientsProvider);
  });

  tearDown(() {
    container.dispose();
    database.close();
  });

  test('ProxyController.load() 完成不重建客户端', () async {
    final proxy = container.read(proxyControllerProvider);
    await proxy.load();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(clientBuilds, 0, reason: 'load 只是恢复已存配置，不是配置变更');
  });

  test('保存未启用代理不重建客户端', () async {
    final proxy = container.read(proxyControllerProvider);
    await proxy.load();
    await proxy.update(
      const ProxySettings(host: '127.0.0.1', port: 7890, enabled: false),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(clientBuilds, 0, reason: '未启用的代理不改变 effectiveProxy，不该重建');
  });

  test('代理值变化时替换传输，但保留客户端和认证服务', () async {
    final proxy = container.read(proxyControllerProvider);
    await proxy.load();
    final clients = container.read(pixivClientsProvider);
    final auth = container.read(authServiceProvider);
    final oldOAuthAdapter = clients.oauthDio.httpClientAdapter;
    final oldApiAdapter = clients.apiDio.httpClientAdapter;
    final oldImageAdapter = clients.imageDio.httpClientAdapter;
    await proxy.update(
      const ProxySettings(host: '127.0.0.1', port: 7890, enabled: true),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(clientBuilds, 0);
    expect(identical(container.read(pixivClientsProvider), clients), isTrue);
    expect(identical(container.read(authServiceProvider), auth), isTrue);
    expect(
      identical(clients.oauthDio.httpClientAdapter, oldOAuthAdapter),
      isFalse,
    );
    expect(identical(clients.apiDio.httpClientAdapter, oldApiAdapter), isFalse);
    expect(
      identical(clients.imageDio.httpClientAdapter, oldImageAdapter),
      isFalse,
    );
  });
}
