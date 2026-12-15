import 'dart:ui';

import 'package:flutter/material.dart';

import '../app/theme/pixora_tokens.dart';

/// 轻量毛玻璃浮层容器：用于悬浮导航胶囊、详情页悬浮操作条、画作角标与 Toast。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(
      Radius.circular(PixoraRadius.pill),
    ),
    this.padding,
    this.color,
    this.borderColor,
    this.blurSigma = 18,
    this.elevation = 0,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? borderColor;
  final double blurSigma;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final ext = PixoraThemeExtension.of(context);
    final bg = color ?? ext.glassColor;
    final border = borderColor ?? ext.glassBorderColor;

    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: borderRadius,
        border: Border.all(color: border, width: 0.75),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    final blurred = ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: content,
      ),
    );

    if (elevation <= 0) return blurred;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: ext.subtleShadowColor,
            blurRadius: elevation * 3,
            offset: Offset(0, elevation),
          ),
        ],
      ),
      child: blurred,
    );
  }
}
