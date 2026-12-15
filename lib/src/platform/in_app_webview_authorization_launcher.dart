import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/auth/authorization_launcher.dart';
import '../api/pixiv_constants.dart';
import '../api/pixiv_exception.dart';

/// 应用内登录 WebView（Android / iOS）。
///
/// 代理覆盖只作用于本应用的 WebView（Android 走 `androidx.webkit.ProxyController`，
/// iOS 17+ 走 `WKWebsiteDataStore.default().proxyConfigurations`）。
class InAppWebViewAuthorizationLauncher implements AuthorizationLauncher {
  InAppWebViewAuthorizationLauncher(this.context, {this.proxy});

  static const _proxyChannel = MethodChannel(
    'io.github.yoisakiknd.pixora/oauth_webview_proxy',
  );

  final BuildContext context;
  final String? proxy;
  Route<Uri>? _route;

  @override
  Future<Uri?> launch(Uri authorizeUrl) async {
    final authority = proxy;
    try {
      // 必须等原生回调，随后创建的 WebView 才会使用当前网络配置。
      if (authority == null) {
        await _proxyChannel.invokeMethod<void>('clearProxy');
      } else {
        await _proxyChannel.invokeMethod<void>('setProxy', {
          'authority': authority,
        });
      }
    } on PlatformException catch (error) {
      if (authority != null) {
        throw PixivNetworkException(
          NetworkFailureKind.connection,
          cause: error,
        );
      }
    } on MissingPluginException {
      if (authority != null) {
        throw const PixivNetworkException(NetworkFailureKind.connection);
      }
    }

    try {
      if (!context.mounted) {
        throw const PixivNetworkException(NetworkFailureKind.cancelled);
      }
      final navigator = Navigator.of(context);
      final route = MaterialPageRoute<Uri>(
        builder: (_) => _OAuthWebViewPage(authorizeUrl: authorizeUrl),
      );
      _route = route;
      final callback = await navigator.push(route);
      if (callback == null) {
        throw const PixivNetworkException(NetworkFailureKind.cancelled);
      }
      return callback;
    } finally {
      _route = null;
      if (authority != null) {
        try {
          await _proxyChannel.invokeMethod<void>('clearProxy');
        } on PlatformException {
          // 登录页已经关闭；清理异常不应覆盖授权结果。
        } on MissingPluginException {
          // 忽略。
        }
      }
    }
  }

  @override
  Future<void> close() async {
    final route = _route;
    if (route == null || !route.isActive || !context.mounted) return;
    Navigator.of(context).removeRoute(route);
  }
}

class _OAuthWebViewPage extends StatefulWidget {
  const _OAuthWebViewPage({required this.authorizeUrl});

  final Uri authorizeUrl;

  @override
  State<_OAuthWebViewPage> createState() => _OAuthWebViewPageState();
}

class _OAuthWebViewPageState extends State<_OAuthWebViewPage> {
  late final WebViewController _controller;
  int _progress = 0;
  String? _loadError;
  bool _completed = false;
  bool _showSecurityTip = true;

  bool _captureCallback(String? url) {
    final uri = Uri.tryParse(url ?? '');
    if (uri?.scheme.toLowerCase() != PixivOAuth.callbackScheme) {
      return false;
    }
    if (!_completed && mounted && uri != null) {
      final code = uri.queryParameters['code'];
      if (code != null && code.isNotEmpty) {
        _completed = true;
        Navigator.of(context).pop(uri);
      }
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (_captureCallback(request.url)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onUrlChange: (change) => _captureCallback(change.url),
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress);
          },
          onPageStarted: (url) {
            if (_captureCallback(url)) return;
            if (mounted) setState(() => _loadError = null);
          },
          onPageFinished: _captureCallback,
          onWebResourceError: (error) {
            if (_captureCallback(error.url)) return;
            if (error.isForMainFrame == true && mounted) {
              setState(() => _loadError = error.description);
            }
          },
        ),
      )
      ..loadRequest(widget.authorizeUrl);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Pixiv 登录'),
      actions: [
        TextButton(
          onPressed: () => _controller.loadRequest(widget.authorizeUrl),
          child: const Text('继续授权'),
        ),
        IconButton(
          tooltip: '重新加载',
          onPressed: () => _controller.reload(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Column(
      children: [
        if (_progress < 100) LinearProgressIndicator(value: _progress / 100),
        if (_showSecurityTip)
          MaterialBanner(
            content: const Text(
              '若出现“确认安全设置”，请下滑到网页底部完成确认。确认后仍未返回时，点右上角“继续授权”。',
            ),
            actions: [
              TextButton(
                onPressed: () => setState(() => _showSecurityTip = false),
                child: const Text('知道了'),
              ),
            ],
          ),
        if (_loadError != null)
          MaterialBanner(
            content: Text('登录页加载失败：$_loadError'),
            actions: [
              TextButton(
                onPressed: () => _controller.reload(),
                child: const Text('重试'),
              ),
            ],
          ),
        Expanded(child: WebViewWidget(controller: _controller)),
      ],
    ),
  );
}
