import 'package:flutter/material.dart';

import 'pixora_tokens.dart';

/// Pixora 三套画廊主题（白天 / 深炭墨黑夜 / 绘光主推色）。
///
/// 主题只计算一次并静态缓存，避免每次根组件重建都重算 `ColorScheme.fromSeed`。
abstract final class PixoraTheme {
  static const _seed = Color(0xFF79A85B);

  static final ThemeData light = _build(
    ColorScheme.fromSeed(
      seedColor: _seed,
      surface: const Color(0xFFF7F8F5),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFFFFFFF),
      surfaceContainer: const Color(0xFFF0F2EC),
      surfaceContainerHigh: const Color(0xFFE7EAE2),
      surfaceContainerHighest: const Color(0xFFDDE2D6),
    ),
    PixoraThemeExtension.lightFallback,
  );

  static final ThemeData dark = _build(
    ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
      surface: const Color(0xFF0E110E),
      surfaceContainerLowest: const Color(0xFF0A0D0A),
      surfaceContainerLow: const Color(0xFF151915),
      surfaceContainer: const Color(0xFF1B201B),
      surfaceContainerHigh: const Color(0xFF222822),
      surfaceContainerHighest: const Color(0xFF2A312A),
    ),
    PixoraThemeExtension.darkFallback,
  );

  static final ThemeData pixora = _build(
    ColorScheme.fromSeed(
      seedColor: _seed,
      surface: const Color(0xFFE9EDE2),
      surfaceContainerLowest: const Color(0xFFF9FBF6),
      surfaceContainerLow: const Color(0xFFF3F6EE),
      surfaceContainer: const Color(0xFFE3E9DA),
      surfaceContainerHigh: const Color(0xFFD7E0CA),
      surfaceContainerHighest: const Color(0xFFCBD6BC),
      primaryContainer: const Color(0xFFC8DBB8),
      onPrimaryContainer: const Color(0xFF1E2E1C),
    ),
    PixoraThemeExtension.pixoraFallback,
  );

  static ThemeData _build(ColorScheme scheme, PixoraThemeExtension ext) {
    final baseText = ThemeData(
      brightness: scheme.brightness,
      useMaterial3: true,
    ).textTheme;

    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: scheme.surface,
      extensions: [ext],
      textTheme: baseText.copyWith(
        headlineSmall: baseText.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        titleLarge: baseText.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        titleMedium: baseText.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        titleSmall: baseText.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        labelLarge: baseText.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      // Android 跟随预测式返回手势（Manifest 已开启 OnBackInvokedCallback）；
      // iOS 保留原生边缘右滑返回；Windows 改为与画廊一致的轻盈淡入位移。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: baseText.titleLarge?.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PixoraRadius.panel),
          side: BorderSide(color: ext.cardBorderColor),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: ext.cardBorderColor,
        thickness: 1,
        space: 1,
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: ext.cardBorderColor,
        indicatorSize: TabBarIndicatorSize.label,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: 14,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: ext.subtleShadowColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PixoraRadius.panel),
          side: BorderSide(color: ext.cardBorderColor),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PixoraRadius.sheet),
          side: BorderSide(color: ext.cardBorderColor),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PixoraRadius.panel),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PixoraRadius.panel),
          ),
          side: BorderSide(color: ext.cardBorderColor),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        foregroundColor: scheme.onSurface,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PixoraRadius.panel),
          side: BorderSide(color: ext.cardBorderColor),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
        selectedLabelTextStyle: TextStyle(
          color: scheme.onSurface,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 12,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainer,
        selectedColor: scheme.primaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PixoraRadius.pill),
        ),
        side: BorderSide(color: ext.cardBorderColor),
        showCheckmark: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(PixoraRadius.card),
          borderSide: BorderSide(color: ext.cardBorderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(PixoraRadius.card),
          borderSide: BorderSide(color: ext.cardBorderColor),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(PixoraRadius.sheet),
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PixoraRadius.card),
        ),
      ),
    );
  }
}
