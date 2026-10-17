import 'package:flutter/widgets.dart';

/// 「再次点击当前标签」信号。
///
/// 首页底栏 / 标签栏在用户点已选中的项时调用 [trigger]；作用域内的列表
/// 收到后滚回顶部，已经在顶部则刷新 —— 与主流内容 App 的习惯一致。
class ScrollToTopController extends ChangeNotifier {
  void trigger() => notifyListeners();
}

/// 把 [ScrollToTopController] 交给子树里的列表。
///
/// 每个标签页各包一层，信号只会到达当前标签内的列表，不会让后台保活的
/// 列表也跟着刷新。
class ScrollToTopScope extends InheritedWidget {
  const ScrollToTopScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final ScrollToTopController controller;

  static ScrollToTopController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ScrollToTopScope>()
      ?.controller;

  @override
  bool updateShouldNotify(ScrollToTopScope oldWidget) =>
      controller != oldWidget.controller;
}
