import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/src/data/settings/proxy_controller.dart';
import 'package:pixora/src/platform/proxy_settings.dart';

/// 代理配置与优先级。
///
/// `dart:io` 的 HttpClient 不读系统代理，所以应用必须显式配置；这里的优先级
/// 与「应用内设置 > 系统代理 > 直连」的约定绑定。
class _FakeRepository implements ProxyPreferencesRepository {
  _FakeRepository([this.stored = ProxySettings.disabled]);

  ProxySettings stored;
  int writes = 0;

  @override
  Future<ProxySettings> load() async => stored;

  @override
  Future<void> write(ProxySettings settings) async {
    stored = settings;
    writes++;
  }
}

void main() {
  group('ProxySettings', () {
    test('启用且主机端口合法时才算有效', () {
      expect(
        const ProxySettings(
          host: '127.0.0.1',
          port: 7890,
          enabled: true,
        ).isValid,
        isTrue,
      );
      expect(
        const ProxySettings(host: '', port: 7890, enabled: true).isValid,
        isFalse,
      );
      expect(
        const ProxySettings(host: 'a', port: 0, enabled: true).isValid,
        isFalse,
      );
      expect(
        const ProxySettings(host: 'a', port: 70000, enabled: true).isValid,
        isFalse,
      );
      expect(
        const ProxySettings(host: 'a', port: 7890, enabled: false).isValid,
        isFalse,
      );
    });

    test('authority 去掉主机两侧空白', () {
      const settings = ProxySettings(
        host: '  127.0.0.1  ',
        port: 7890,
        enabled: true,
      );
      expect(settings.authority, '127.0.0.1:7890');
    });

    test('JSON 往返保持字段', () {
      const original = ProxySettings(
        host: '10.0.0.1',
        port: 1080,
        enabled: true,
      );
      final restored = ProxySettings.fromJson(original.toJson());
      expect(restored, equals(original));
    });

    test('损坏的 JSON 回落直连', () {
      expect(
        ProxySettings.fromJson({'host': 42, 'port': 'x', 'enabled': 'yes'}),
        equals(ProxySettings.disabled),
      );
    });
  });

  group('ProxyController', () {
    test('未启用时 effectiveProxy 不返回手动值', () async {
      final repo = _FakeRepository(
        const ProxySettings(host: '127.0.0.1', port: 7890, enabled: false),
      );
      final controller = ProxyController(repo);
      await controller.load();
      // 未启用时不应使用手动的 host:port。
      expect(controller.effectiveProxy, isNot('127.0.0.1:7890'));
    });

    test('启用后 effectiveProxy 返回手动值，且优先于系统代理', () async {
      final repo = _FakeRepository();
      final controller = ProxyController(repo);
      await controller.load();

      await controller.update(
        const ProxySettings(host: '127.0.0.1', port: 7890, enabled: true),
      );

      expect(controller.effectiveProxy, '127.0.0.1:7890');
      expect(controller.source, ProxySource.manual);
      expect(repo.writes, 1);
    });

    test('disable 清空手动配置并持久化', () async {
      final repo = _FakeRepository(
        const ProxySettings(host: '127.0.0.1', port: 7890, enabled: true),
      );
      final controller = ProxyController(repo);
      await controller.load();
      expect(controller.source, ProxySource.manual);

      await controller.disable();
      expect(controller.source, isNot(ProxySource.manual));
      expect(repo.stored.enabled, isFalse);
    });

    test('重复设置相同值不写库', () async {
      final repo = _FakeRepository(
        const ProxySettings(host: 'a', port: 1, enabled: true),
      );
      final controller = ProxyController(repo);
      await controller.load();
      await controller.update(
        const ProxySettings(host: 'a', port: 1, enabled: true),
      );
      expect(repo.writes, 0);
    });
  });

  group('ProxyController 系统代理缓存', () {
    test('未手动设置时使用系统代理，手动设置优先', () async {
      final controller = ProxyController(
        _FakeRepository(),
        systemProxyResolver: () async => '10.0.0.2:8080',
      );
      await controller.load();
      expect(controller.effectiveProxy, '10.0.0.2:8080');
      expect(controller.source, ProxySource.system);

      await controller.update(
        const ProxySettings(host: '127.0.0.1', port: 7890, enabled: true),
      );
      expect(controller.effectiveProxy, '127.0.0.1:7890');
      expect(controller.systemProxy, '10.0.0.2:8080');
    });

    test('refreshSystemProxy 只在值变化时通知', () async {
      String? system = '10.0.0.2:8080';
      final controller = ProxyController(
        _FakeRepository(),
        systemProxyResolver: () async => system,
      );
      await controller.load();
      var notifications = 0;
      controller.addListener(() => notifications++);

      await controller.refreshSystemProxy();
      expect(notifications, 0, reason: '值没变不应触发连接池重建');

      system = null;
      await controller.refreshSystemProxy();
      expect(notifications, 1);
      expect(controller.effectiveProxy, isNull);
      expect(controller.source, ProxySource.none);
    });

    test('读取系统代理失败按无代理处理，不影响加载', () async {
      final controller = ProxyController(
        _FakeRepository(),
        systemProxyResolver: () async => throw StateError('channel down'),
      );
      await controller.load();
      expect(controller.isLoaded, isTrue);
      expect(controller.effectiveProxy, isNull);
    });
  });

  group('SystemProxyResolver', () {
    test('解析环境变量中的 HTTP 代理 URL', () {
      expect(
        SystemProxyResolver.normalize('http://127.0.0.1:7890'),
        '127.0.0.1:7890',
      );
      expect(
        SystemProxyResolver.normalize('http://proxy.local'),
        'proxy.local:80',
      );
      expect(
        SystemProxyResolver.normalize('socks5://proxy.local:1080'),
        isNull,
      );
      expect(
        SystemProxyResolver.normalize('http://user:pass@proxy.local:7890'),
        isNull,
      );
    });

    test('只配置了 SOCKS 时不当作 HTTP 代理使用', () {
      // HttpClient 只支持 HTTP 代理；把 SOCKS 端口当 HTTP 代理会让所有请求失败。
      expect(SystemProxyResolver.normalize('socks=127.0.0.1:7891'), isNull);
      expect(SystemProxyResolver.normalize('ftp=127.0.0.1:21'), isNull);
      expect(
        SystemProxyResolver.normalize(
          'socks=127.0.0.1:7891;https=127.0.0.1:7890',
        ),
        '127.0.0.1:7890',
      );
    });

    test('解析 Windows 按协议配置的代理', () {
      expect(
        SystemProxyResolver.normalize(
          'http=127.0.0.1:7890;https=127.0.0.1:7891',
        ),
        '127.0.0.1:7890',
      );
    });

    test('未配置系统代理时返回 null 或可解析的串', () {
      // 测试环境通常没有系统代理；有的话也必须是 host:port 形状。
      final resolved = SystemProxyResolver.resolve();
      if (resolved != null) {
        expect(resolved, contains(':'));
      }
    });
  });
}
