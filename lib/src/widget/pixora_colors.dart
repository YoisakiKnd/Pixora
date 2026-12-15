import 'package:flutter/material.dart';

/// 作品标签与状态色。
///
/// 集中定义的理由：这些颜色在卡片、详情页、操作面板三处都要用，此前各自
/// 硬编码 —— 结果同一个「已收藏红」出现了 `0xFFFF4060` 和 `0xFFFF4D6D`
/// 两个值，视觉上不一致且无法统一调整。
class PixoraColors {
  const PixoraColors._();

  /// 公开收藏（心形）。
  static const bookmark = Color(0xFFFF4D6D);

  /// 私密收藏 / 私密关注（锁形）。
  static const bookmarkPrivate = Color(0xFFB388FF);

  /// R-18 标签（克制的深珊瑚红）。
  static const r18 = Color(0xFFD9434F);

  /// R-18G 标签（沉稳紫红）。
  static const r18g = Color(0xFF8E3B9E);

  /// AI 生成标签（柔和靛青）。
  static const ai = Color(0xFF4B63B8);

  /// 多图 / 动图等中性半透明浮层底色。
  static const neutralBadge = Color(0x99101410);

  /// 品牌绘光主绿与暖光点。
  static const brand = Color(0xFF79A85B);
  static const brandGlow = Color(0xFFF2D49B);
}
