import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/pixiv_exception.dart';
import '../data/auth/auth_state.dart';
import '../data/settings/settings_controller.dart';
import '../feature/auth/login_page.dart';
import '../feature/auth/policy_agreement_page.dart';
import '../feature/home/home_page.dart';
import '../widget/operation_feedback.dart';
import 'providers.dart';
import 'theme/pixora_theme.dart';

class PixivApp extends ConsumerWidget {
  const PixivApp({super.key, required this.protocolRegistered});

  final bool protocolRegistered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 根组件只关心主题：订阅整个 SettingsController 会让改下载目录、
    // 排行榜偏好等无关设置也重建整棵 MaterialApp。
    final appThemeMode = ref.watch(
      settingsControllerProvider.select((s) => s.themeMode),
    );
    final (themeMode, theme) = switch (appThemeMode) {
      AppThemeMode.system => (ThemeMode.system, PixoraTheme.light),
      AppThemeMode.light => (ThemeMode.light, PixoraTheme.light),
      AppThemeMode.dark => (ThemeMode.dark, PixoraTheme.light),
      AppThemeMode.pixora => (ThemeMode.light, PixoraTheme.pixora),
    };

    final feedback = ref.read(operationFeedbackProvider);
    ref.listen(authAttemptProvider, (previous, next) {
      final attempt = next.valueOrNull;
      if (attempt != null) _showAuthAttempt(feedback, attempt);
    });
    return MaterialApp(
      title: 'Pixora',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: PixoraTheme.dark,
      themeMode: themeMode,
      scrollBehavior: const _DesktopScrollBehavior(),
      builder: (context, child) => OperationFeedbackHost(
        controller: feedback,
        child: child ?? const SizedBox.shrink(),
      ),
      home: AuthGate(protocolRegistered: protocolRegistered),
    );
  }

  void _showAuthAttempt(
    OperationFeedbackController feedback,
    AuthAttemptState attempt,
  ) {
    switch (attempt) {
      case AuthAttemptIdle():
        feedback.dismiss(key: 'auth');
      case AuthAttemptInProgress(:final stage):
        switch (stage) {
          case AuthAttemptStage.openingBrowser:
            feedback.pending(key: 'auth', title: '正在打开 Pixiv 登录页');
          case AuthAttemptStage.waitingForBrowser:
            feedback.info(
              key: 'auth',
              title: '等待 Pixiv 授权',
              message: '若出现安全设置确认页，请完成确认；授权完成后会自动返回。',
              duration: const Duration(seconds: 8),
            );
          case AuthAttemptStage.verifying:
            feedback.pending(
              key: 'auth',
              title: '正在验证登录信息',
              message: '正在交换 Token 并读取账号信息…',
            );
        }
      case AuthAttemptSucceeded(:final account):
        feedback.success(
          key: 'auth',
          title: '登录成功',
          message: '欢迎回来，${account.name}',
        );
      case AuthAttemptFailed(:final error):
        if ((error is PixivAuthException &&
                error.reason == AuthFailureReason.malformedInput) ||
            (error is PixivNetworkException &&
                error.kind == NetworkFailureKind.cancelled)) {
          feedback.dismiss(key: 'auth');
          return;
        }
        feedback.error(key: 'auth', title: '登录失败', message: error.userMessage);
    }
  }
}

class _DesktopScrollBehavior extends MaterialScrollBehavior {
  const _DesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
  };
}

/// 按认证状态决定进哪个页面。
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key, required this.protocolRegistered});

  final bool protocolRegistered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authStateProvider).valueOrNull;

    return switch (state) {
      null || AuthUnknown() => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),

      AuthLoggedOut() => LoginPage(protocolRegistered: protocolRegistered),

      // 不处理这个状态会表现为「登录成功但什么都刷不出来」。
      AuthPolicyAgreementRequired() => const PolicyAgreementPage(),

      // 凭据失效**不踢回登录页** —— 保留已加载的内容，只在顶部显示重认证横幅。
      AuthAuthenticated() || AuthNeedsReauth() => const HomePage(),
    };
  }
}
