import 'dart:io';

import 'package:url_launcher/url_launcher.dart' as launcher;

import '../api/auth/authorization_launcher.dart';
import '../api/pixiv_exception.dart';

/// 用系统浏览器打开授权页。
///
/// * Android：`inAppBrowserView` 即 Chrome Custom Tabs —— 与 Shaft 一致。
/// * iOS：`inAppBrowserView` 即 SFSafariViewController，回调后自动关闭。
/// * Windows：`externalApplication` 拉起用户默认浏览器（Edge/Chrome）。
///
/// Android / iOS 应用内 WebView 登录由另一个 launcher 实现；这里保留系统浏览器入口。
class SystemBrowserLauncher implements AuthorizationLauncher {
  const SystemBrowserLauncher();

  @override
  Future<Uri?> launch(Uri authorizeUrl) async {
    final opened = await launchSystemBrowser(authorizeUrl);
    if (!opened) {
      throw const PixivNetworkException(
        NetworkFailureKind.unknown,
        cause: '无法打开系统浏览器',
      );
    }

    // 回调走深链异步抵达。
    return null;
  }

  @override
  Future<void> close() async {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await launcher.closeInAppWebView();
      } catch (_) {
        // Custom Tab / SFSafariViewController 可能已被用户关掉，忽略。
      }
    }
  }
}

Future<bool> launchSystemBrowser(Uri url) async {
  final preferred = (Platform.isAndroid || Platform.isIOS)
      ? launcher.LaunchMode.inAppBrowserView
      : launcher.LaunchMode.externalApplication;

  var opened = await _tryLaunch(url, preferred);
  if (!opened && preferred != launcher.LaunchMode.externalApplication) {
    opened = await _tryLaunch(url, launcher.LaunchMode.externalApplication);
  }
  return opened;
}

Future<bool> _tryLaunch(Uri url, launcher.LaunchMode mode) async {
  try {
    return await launcher.launchUrl(url, mode: mode);
  } catch (_) {
    return false;
  }
}
