import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigator.dart';
import '../../app/providers.dart';
import '../../app/theme/pixora_tokens.dart';
import '../../platform/in_app_webview_authorization_launcher.dart';
import '../../widget/pixora_primitives.dart';
import '../../widget/user_hint.dart';
import 'manual_token_page.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.protocolRegistered = true});

  /// Windows 上 `pixiv://` 协议是否注册成功。false 时浏览器登录无法回调。
  final bool protocolRegistered;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  bool _launching = false;

  Future<void> _startOAuth({bool signUp = false, bool inApp = false}) async {
    setState(() => _launching = true);
    try {
      await ref
          .read(authServiceProvider)
          .beginAuthorization(
            signUp: signUp,
            launcher: inApp
                ? InAppWebViewAuthorizationLauncher(
                    context,
                    proxy: ref.read(effectiveProxyProvider),
                  )
                : null,
          );
    } catch (_) {
      // 失败由全局认证反馈统一展示。
    } finally {
      if (mounted) setState(() => _launching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ext = PixoraThemeExtension.of(context);
    final canOAuth = !Platform.isWindows || widget.protocolRegistered;
    final supportsInApp = Platform.isAndroid || Platform.isIOS;

    return Scaffold(
      body: Stack(
        children: [
          // 柔和的顶部绘光渐变底纹，让登录页拥有品牌识别度又不显花哨。
          Positioned(
            top: -120,
            left: -80,
            right: -80,
            height: 360,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.2),
                    radius: 0.9,
                    colors: [
                      theme.colorScheme.primaryContainer.withValues(
                        alpha: 0.55,
                      ),
                      ext.brandAccentGlow.withValues(alpha: 0.14),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 28,
                  ),
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: ext.subtleShadowColor,
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: const PixoraBrandMark(size: 76),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Pixora · 绘光',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '清爽、通透的第三方 Pixiv 画廊客户端',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 28),

                    if (!canOAuth) ...[
                      const UserHint(
                        compact: true,
                        icon: Icons.link_off,
                        title: '浏览器回调不可用',
                        body:
                            '无法注册 pixiv:// 协议（可能被系统策略限制），'
                            '浏览器登录完成后无法自动返回。请改用 refresh_token 登录。',
                        tone: UserHintTone.warning,
                      ),
                      const SizedBox(height: 16),
                    ],

                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FilledButton.icon(
                              onPressed: (_launching || !canOAuth)
                                  ? null
                                  : () => _startOAuth(inApp: supportsInApp),
                              icon: const Icon(Icons.login_rounded),
                              label: Text(
                                supportsInApp ? '在应用内登录' : '在浏览器中登录',
                              ),
                            ),
                            if (supportsInApp) ...[
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _launching
                                    ? null
                                    : () => _startOAuth(),
                                icon: const Icon(
                                  Icons.open_in_browser_rounded,
                                  size: 18,
                                ),
                                label: const Text('使用系统浏览器登录'),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                Platform.isIOS
                                    ? '应用内登录在 iOS 17 及以上支持使用下方 HTTP 代理；若使用系统代理 / VPN 或需要复用 Safari 登录状态，也可选择系统浏览器登录。'
                                    : '应用内登录会使用下方设置的 HTTP 代理。若系统浏览器显示“已被阻止”，请在网络代理设置中填写代理地址。',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  height: 1.45,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                            const SizedBox(height: 6),
                            TextButton(
                              onPressed: (_launching || !canOAuth)
                                  ? null
                                  : () => _startOAuth(
                                      signUp: true,
                                      inApp: supportsInApp,
                                    ),
                              child: const Text('没有账号？注册 Pixiv 账号'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ManualTokenPage(),
                              ),
                            ),
                            icon: const Icon(Icons.vpn_key_outlined, size: 18),
                            label: const Text('Token 登录'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                AppNavigator.openProxySettings(context),
                            icon: const Icon(
                              Icons.network_check_outlined,
                              size: 18,
                            ),
                            label: const Text('网络代理'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      '登录表单由 pixiv 官方网页提供，Pixora 不保存账号密码。',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
