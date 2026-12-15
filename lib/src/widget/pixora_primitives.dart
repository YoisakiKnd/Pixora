import 'package:flutter/material.dart';

import '../app/theme/pixora_tokens.dart';

/// 柔和流光骨架屏容器：相比整屏同步闪烁更细腻自然。
class ShimmerScope extends StatefulWidget {
  const ShimmerScope({super.key, required this.child});

  final Widget child;

  @override
  State<ShimmerScope> createState() => _ShimmerScopeState();
}

class _ShimmerScopeState extends State<ShimmerScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ext = PixoraThemeExtension.of(context);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final slide = _controller.value * 2.4 - 1.2;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(slide - 0.6, -0.3),
            end: Alignment(slide + 0.6, 0.3),
            colors: [ext.shimmerBase, ext.shimmerHighlight, ext.shimmerBase],
            stops: const [0.1, 0.5, 0.9],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}

/// 统一分组标题与圆角分组卡片，替代各设置页重复编写的私有组件。
class PixoraSectionHeader extends StatelessWidget {
  const PixoraSectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
      child: Row(
        children: [
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
              letterSpacing: 0.2,
            ),
          ),
          const Spacer(),
          if (trailing case final trailing?) trailing,
        ],
      ),
    );
  }
}

class PixoraGroupedCard extends StatelessWidget {
  const PixoraGroupedCard({
    super.key,
    required this.children,
    this.padding,
    this.showDividers = true,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;
  final bool showDividers;

  @override
  Widget build(BuildContext context) {
    final ext = PixoraThemeExtension.of(context);
    final spaced = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      spaced.add(children[i]);
      if (showDividers && i < children.length - 1) {
        spaced.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: 54,
            endIndent: 16,
            color: ext.cardBorderColor,
          ),
        );
      }
    }

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: padding == null
          ? Column(mainAxisSize: MainAxisSize.min, children: spaced)
          : Padding(
              padding: padding!,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: spaced,
              ),
            ),
    );
  }
}

/// 品牌光窗徽标：基于 `assets/pixora_icon.svg` 的几何结构用 CustomPaint 绘制，
/// 在任何分辨率下都保持锐利。
class PixoraBrandMark extends StatelessWidget {
  const PixoraBrandMark({super.key, this.size = 64});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _PixoraMarkPainter()),
  );
}

class _PixoraMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 1024;
    canvas.save();
    canvas.scale(scale, scale);

    void rrect(Rect rect, double r, Color color) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(r)),
        Paint()..color = color,
      );
    }

    rrect(const Rect.fromLTWH(0, 0, 1024, 1024), 230, const Color(0xFFE8ECDF));
    rrect(
      const Rect.fromLTWH(132, 132, 760, 760),
      152,
      const Color(0xFFD5DEC8),
    );
    rrect(const Rect.fromLTWH(244, 224, 536, 576), 80, const Color(0xFF79A85B));
    rrect(
      const Rect.fromLTWH(316, 296, 160, 432),
      40,
      const Color(0xFFF4F7EF),
    );
    canvas.drawCircle(
      const Offset(676, 324),
      52,
      Paint()..color = const Color(0xFFF2D49B),
    );
    rrect(
      const Rect.fromLTWH(516, 566, 174, 62),
      31,
      const Color(0xEBF4F7EF),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
