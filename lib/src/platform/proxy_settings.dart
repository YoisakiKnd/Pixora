import 'dart:io';

import 'package:flutter/services.dart';
import 'package:win32_registry/win32_registry.dart';

/// 代理来源。用于让 UI 区分「用户显式填的」与「跟随系统」。
enum ProxySource { none, manual, system }

/// 解析后的代理配置。
class ProxySettings {
  const ProxySettings({this.host = '', this.port = 0, this.enabled = false});

  final String host;
  final int port;
  final bool enabled;

  static const disabled = ProxySettings();

  bool get isValid =>
      enabled && host.trim().isNotEmpty && port > 0 && port <= 65535;

  /// `host:port` 形式；未启用或非法时为 null。
  String? get authority {
    if (!isValid) return null;
    return '${host.trim()}:$port';
  }

  Map<String, dynamic> toJson() => {
    'host': host,
    'port': port,
    'enabled': enabled,
  };

  static ProxySettings fromJson(Map<String, dynamic> json) {
    final host = json['host'];
    final port = json['port'];
    return ProxySettings(
      host: host is String ? host : '',
      port: port is int ? port : 0,
      enabled: json['enabled'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ProxySettings &&
      other.host == host &&
      other.port == port &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(host, port, enabled);
}

/// 系统代理探测。
///
/// `dart:io` 的 HttpClient **不会**自动读取系统代理（`findProxy` 默认 DIRECT），
/// 所以用户开了 Clash / 系统代理后，应用仍会直连并报「无法连接」。这里把系统
/// 代理读出来交给调用方显式配置。
class SystemProxyResolver {
  const SystemProxyResolver._();

  static const _platformChannel = MethodChannel(
    'io.github.yoisakiknd.pixora/system_proxy',
  );

  /// 读取当前系统代理（含 Android / iOS），未启用或读取失败时返回 null。
  ///
  /// Android 的 Wi-Fi / 全局代理与 iOS 的 CFNetwork 系统代理都**不会**出现在
  /// 进程环境变量里，只能通过原生平台通道读取，因此是异步的。
  static Future<String?> resolveCurrent() async {
    if (!Platform.isAndroid && !Platform.isIOS) return resolve();
    try {
      final result = await _platformChannel.invokeMapMethod<String, Object?>(
        'getSystemProxy',
      );
      final host = result?['host'];
      final port = result?['port'];
      if (host is! String || port is! int) return null;
      return normalize('$host:$port');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// 同步读取 Windows 注册表 / 环境变量里的系统代理。Android / iOS 请用
  /// [resolveCurrent]。
  static String? resolve() {
    if (Platform.isWindows) return _resolveWindows();
    return _resolveFromEnvironment();
  }

  static String? _resolveFromEnvironment() {
    final raw =
        Platform.environment['http_proxy'] ??
        Platform.environment['HTTP_PROXY'] ??
        Platform.environment['https_proxy'] ??
        Platform.environment['HTTPS_PROXY'];
    return normalize(raw);
  }

  static String? _resolveWindows() {
    RegistryKey? key;
    try {
      key = Registry.openPath(
        RegistryHive.currentUser,
        path: r'Software\Microsoft\Windows\CurrentVersion\Internet Settings',
      );
      final enabled = key.getValueAsInt('ProxyEnable') ?? 0;
      if (enabled == 0) return null;
      return normalize(key.getValueAsString('ProxyServer'));
    } catch (_) {
      return null;
    } finally {
      key?.close();
    }
  }

  /// Windows 的 ProxyServer 可能是 `host:port`，也可能是
  /// `http=host:port;https=host:port;socks=host:port` 形式。
  ///
  /// 多协议形式只取 http / https 段：HttpClient 只会说 HTTP 代理协议，把
  /// `socks=` 的地址当 HTTP 代理用，所有请求都会连接失败 —— 只配了 SOCKS
  /// 时宁可返回 null 走直连（TUN / VPN 模式下直连本来就通）。
  static String? normalize(String? raw) {
    if (raw == null) return null;
    var value = raw.trim();
    if (value.isEmpty) return null;

    if (value.contains('=')) {
      String? found;
      for (final part in value.split(';')) {
        final index = part.indexOf('=');
        if (index <= 0) continue;
        final scheme = part.substring(0, index).trim().toLowerCase();
        final target = part.substring(index + 1).trim();
        if (target.isEmpty) continue;
        if (scheme == 'https' || scheme == 'http') {
          found = target;
          break;
        }
      }
      if (found == null) return null;
      value = found;
    }

    if (value.isEmpty) return null;
    // 环境变量常见格式是 http://host:port；HttpClient.findProxy 则只接受
    // `PROXY host:port`，把 URL 原样拼进去会导致所有请求连接失败。
    if (value.contains('://')) {
      final uri = Uri.tryParse(value);
      if (uri == null ||
          uri.scheme != 'http' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          (uri.path.isNotEmpty && uri.path != '/') ||
          uri.hasQuery ||
          uri.hasFragment) {
        return null;
      }
      final port = uri.hasPort ? uri.port : 80;
      if (port < 1 || port > 65535) return null;
      return '${uri.host}:$port';
    }

    final uri = Uri.tryParse('http://$value');
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    final port = uri.hasPort ? uri.port : 80;
    if (port < 1 || port > 65535) return null;
    return '${uri.host}:$port';
  }
}
