import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../platform/proxy_settings.dart';

/// 代理设置的读写抽象，便于测试注入。
abstract interface class ProxyPreferencesRepository {
  Future<ProxySettings> load();
  Future<void> write(ProxySettings settings);
}

/// 代理设置控制器。
///
/// 独立于 [SettingsController] 是有意的：`pixivClientsProvider` 需要读代理来
/// 构建 Dio，而 SettingsController 又依赖 pixivClients —— 若把代理塞进
/// SettingsController 会形成循环依赖。拆开后依赖方向是单向的：
/// proxy → clients → settings。
class ProxyController extends ChangeNotifier {
  ProxyController(
    this._repository, {
    Future<String?> Function()? systemProxyResolver,
  }) : _resolveSystemProxy =
           systemProxyResolver ?? SystemProxyResolver.resolveCurrent;

  final ProxyPreferencesRepository _repository;
  final Future<String?> Function() _resolveSystemProxy;

  ProxySettings _settings = ProxySettings.disabled;
  bool _loaded = false;

  /// 最近一次读到的系统代理。Android 只能异步读取，这里缓存下来，
  /// 由 [load] 和 [refreshSystemProxy]（应用回到前台时）更新。
  String? _systemProxy;

  ProxySettings get settings => _settings;
  bool get isLoaded => _loaded;

  /// 实际用于构建 Dio 的代理串。
  ///
  /// 优先级：**应用内手动设置 > 系统代理 > 直连**。手动设置优先是符合直觉的
  /// ——用户显式填了就不该被系统设置覆盖。
  String? get effectiveProxy {
    final manual = _settings.authority;
    if (manual != null) return manual;
    return _systemProxy;
  }

  /// 当前系统代理（不论是否被手动设置覆盖），供设置页展示。
  String? get systemProxy => _systemProxy;

  /// 当前代理的来源，供设置页展示。
  ProxySource get source {
    if (_settings.authority != null) return ProxySource.manual;
    if (_systemProxy != null) return ProxySource.system;
    return ProxySource.none;
  }

  Future<void> load() async {
    _settings = await _repository.load();
    _systemProxy = await _safeResolve();
    _loaded = true;
    notifyListeners();
  }

  /// 重新读取系统代理；只有值变化时才通知，避免无谓地重建连接池。
  ///
  /// 用户常在后台切换 Wi-Fi 代理或 Clash 的系统代理开关，回到应用时调用。
  Future<void> refreshSystemProxy() async {
    final next = await _safeResolve();
    if (next == _systemProxy) return;
    _systemProxy = next;
    notifyListeners();
  }

  Future<String?> _safeResolve() async {
    try {
      return await _resolveSystemProxy();
    } catch (_) {
      // 读不到系统代理就当没有，不能因此影响启动。
      return null;
    }
  }

  Future<void> update(ProxySettings value) async {
    if (_settings == value) return;
    _settings = value;
    notifyListeners();
    await _repository.write(value);
  }

  Future<void> disable() => update(ProxySettings.disabled);
}

/// 基于 drift `appKv` 的实现。
class DriftProxyPreferencesRepository implements ProxyPreferencesRepository {
  DriftProxyPreferencesRepository(this._read, this._write);

  final Future<String?> Function(String key) _read;
  final Future<void> Function(String key, String value) _write;

  static const key = 'settings.proxy';

  @override
  Future<ProxySettings> load() async {
    final raw = await _read(key);
    if (raw == null || raw.isEmpty) return ProxySettings.disabled;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return ProxySettings.disabled;
      return ProxySettings.fromJson(json);
    } catch (_) {
      // 配置损坏时回落直连，不要让应用起不来。
      return ProxySettings.disabled;
    }
  }

  @override
  Future<void> write(ProxySettings settings) =>
      _write(key, jsonEncode(settings.toJson()));
}
