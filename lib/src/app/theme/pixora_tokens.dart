import 'package:flutter/material.dart';

/// Pixora 设计体系的基础尺寸、圆角与动效 Token。
abstract final class PixoraSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

abstract final class PixoraRadius {
  static const double badge = 8;
  static const double card = 12;
  static const double panel = 16;
  static const double sheet = 24;
  static const double pill = 999;
}

abstract final class PixoraMotion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 320);
  static const curve = Curves.easeOutCubic;
}

/// 挂在 [ThemeData.extensions] 上的画廊语义视觉 Token。
///
/// 避免各页面散落硬编码透明度与描边色，确保白天、黑夜、绘光三套主题都能
/// 保持通透克制的视觉层次。
@immutable
class PixoraThemeExtension extends ThemeExtension<PixoraThemeExtension> {
  const PixoraThemeExtension({
    required this.glassColor,
    required this.glassBorderColor,
    required this.cardBorderColor,
    required this.subtleShadowColor,
    required this.brandAccentGlow,
    required this.viewerBackdrop,
    required this.shimmerBase,
    required this.shimmerHighlight,
  });

  final Color glassColor;
  final Color glassBorderColor;
  final Color cardBorderColor;
  final Color subtleShadowColor;
  final Color brandAccentGlow;
  final Color viewerBackdrop;
  final Color shimmerBase;
  final Color shimmerHighlight;

  static PixoraThemeExtension of(BuildContext context) {
    final ext = Theme.of(context).extension<PixoraThemeExtension>();
    if (ext != null) return ext;
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return isDark ? darkFallback : lightFallback;
  }

  static const lightFallback = PixoraThemeExtension(
    glassColor: Color(0xCCFFFFFF),
    glassBorderColor: Color(0x22000000),
    cardBorderColor: Color(0x16000000),
    subtleShadowColor: Color(0x14000000),
    brandAccentGlow: Color(0xFFF2D49B),
    viewerBackdrop: Color(0xFF0A0C0A),
    shimmerBase: Color(0xFFE7EAE3),
    shimmerHighlight: Color(0xFFF4F6F1),
  );

  static const darkFallback = PixoraThemeExtension(
    glassColor: Color(0xBF171C17),
    glassBorderColor: Color(0x26FFFFFF),
    cardBorderColor: Color(0x1FFFFFFF),
    subtleShadowColor: Color(0x4D000000),
    brandAccentGlow: Color(0xFFE5C687),
    viewerBackdrop: Color(0xFF060806),
    shimmerBase: Color(0xFF1A201A),
    shimmerHighlight: Color(0xFF262E26),
  );

  static const pixoraFallback = PixoraThemeExtension(
    glassColor: Color(0xCCF3F6ED),
    glassBorderColor: Color(0x2434482D),
    cardBorderColor: Color(0x1A34482D),
    subtleShadowColor: Color(0x1420301E),
    brandAccentGlow: Color(0xFFF2D49B),
    viewerBackdrop: Color(0xFF0A0C0A),
    shimmerBase: Color(0xFFD9E1CE),
    shimmerHighlight: Color(0xFFECF1E5),
  );

  @override
  PixoraThemeExtension copyWith({
    Color? glassColor,
    Color? glassBorderColor,
    Color? cardBorderColor,
    Color? subtleShadowColor,
    Color? brandAccentGlow,
    Color? viewerBackdrop,
    Color? shimmerBase,
    Color? shimmerHighlight,
  }) => PixoraThemeExtension(
    glassColor: glassColor ?? this.glassColor,
    glassBorderColor: glassBorderColor ?? this.glassBorderColor,
    cardBorderColor: cardBorderColor ?? this.cardBorderColor,
    subtleShadowColor: subtleShadowColor ?? this.subtleShadowColor,
    brandAccentGlow: brandAccentGlow ?? this.brandAccentGlow,
    viewerBackdrop: viewerBackdrop ?? this.viewerBackdrop,
    shimmerBase: shimmerBase ?? this.shimmerBase,
    shimmerHighlight: shimmerHighlight ?? this.shimmerHighlight,
  );

  @override
  PixoraThemeExtension lerp(
    covariant ThemeExtension<PixoraThemeExtension>? other,
    double t,
  ) {
    if (other is! PixoraThemeExtension) return this;
    return PixoraThemeExtension(
      glassColor: Color.lerp(glassColor, other.glassColor, t)!,
      glassBorderColor: Color.lerp(
        glassBorderColor,
        other.glassBorderColor,
        t,
      )!,
      cardBorderColor: Color.lerp(cardBorderColor, other.cardBorderColor, t)!,
      subtleShadowColor: Color.lerp(
        subtleShadowColor,
        other.subtleShadowColor,
        t,
      )!,
      brandAccentGlow: Color.lerp(brandAccentGlow, other.brandAccentGlow, t)!,
      viewerBackdrop: Color.lerp(viewerBackdrop, other.viewerBackdrop, t)!,
      shimmerBase: Color.lerp(shimmerBase, other.shimmerBase, t)!,
      shimmerHighlight: Color.lerp(
        shimmerHighlight,
        other.shimmerHighlight,
        t,
      )!,
    );
  }
}
