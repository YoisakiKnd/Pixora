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

class PixivApp extends ConsumerWidget {
  const PixivApp({super.key, required this.protocolRegistered});

  final bool protocolRegistered;

  static const _seed = Color(0xFF79A85B);

  // 主题只算一次：ColorScheme.fromSeed 要做色调计算，ThemeData 也不小，
  // 每次根组件重建都重新生成既浪费，又会让 MaterialApp 误以为主题变了。
  static final _lightTheme = _theme(
    ColorScheme.fromSeed(seedColor: _seed, surface: const Color(0xFFF8FAF5)),
  );
  static final _darkTheme = _theme(
    ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
      surface: const Color(0xFF141812),
    ),
  );
  static final _pixoraTheme = _theme(
    ColorScheme.fromSeed(
      seedColor: _seed,
      surface: const Color(0xFFE8ECDF),
      surfaceContainerLowest: const Color(0xFFF8FAF5),
      surfaceContainerLow: const Color(0xFFF1F4EB),
      surfaceContainer: const Color(0xFFE2E8D8),
      surfaceContainerHigh: const Color(0xFFD5DEC8),
      primaryContainer: const Color(0xFFC8DBB8),
      onPrimaryContainer: const Color(0xFF20301E),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 根组件只关心主题：订阅整个 SettingsController 会让改下载目录、
    // 排行榜偏好等无关设置也重建整棵 MaterialApp。
    final appThemeMode = ref.watch(
      settingsControllerProvider.select((s) => s.themeMode),
    );
    final (themeMode, theme) = switch (appThemeMode) {
      AppThemeMode.system => (ThemeMode.system, _lightTheme),
      AppThemeMode.light => (ThemeMode.light, _lightTheme),
      AppThemeMode.dark => (ThemeMode.dark, _lightTheme),
      AppThemeMode.pixora => (ThemeMode.light, _pixoraTheme),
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
      darkTheme: _darkTheme,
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

  static ThemeData _theme(ColorScheme scheme) => ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: scheme.surface,
    // Android 跟随预测式返回手势（Manifest 已开启 OnBackInvokedCallback）；
    // Windows 默认是缩放过渡，改成与 Android 一致的淡入 + 轻微位移。
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: scheme.outlineVariant.withValues(alpha: 0.4),
      labelStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.secondaryContainer,
      foregroundColor: scheme.onSecondaryContainer,
      elevation: 2,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 66,
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primaryContainer,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primaryContainer,
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      side: BorderSide.none,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
    ),
  );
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
