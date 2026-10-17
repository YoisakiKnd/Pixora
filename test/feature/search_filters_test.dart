import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/src/app/providers.dart';
import 'package:pixora/src/data/db/app_database.dart';
import 'package:pixora/src/data/mute/drift_mute_repository.dart';
import 'package:pixora/src/data/mute/mute_store.dart';
import 'package:pixora/src/data/settings/settings_controller.dart';
import 'package:pixora/src/feature/search/search_page.dart';

import '../api/support/test_api.dart';

/// 回归测试：高级筛选面板里的每次点选都不应立即触发搜索。
///
/// 此前面板每改一个选项就 setState 换掉网格 key，调一次参能连发十几个
/// `/v1/search/illust` 请求。现在面板编辑草稿，关闭时只搜一次。
void main() {
  late TestApi t;

  Future<void> mount(WidgetTester tester) async {
    t = buildTestApi(responder: (_) => illustListJson());
    addTearDown(t.dispose);
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = SettingsController(
      DriftPreferencesRepository(database),
      (_) {},
    );
    await settings.load();
    final mute = MuteStore(DriftMuteRepository(database));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pixivApiProvider.overrideWith((ref) => t.api),
          settingsControllerProvider.overrideWith((ref) => settings),
          muteStoreProvider.overrideWith((ref) => mute),
        ],
        child: const MaterialApp(home: SearchPage(initialWord: 'miku')),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 面板是懒加载列表，底部的开关要先滚到可见才会被构建。
  Future<void> tapInSheet(WidgetTester tester, String text) async {
    final finder = find.text(text);
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(finder);
    await tester.pump();
  }

  List<Map<String, String>> searches() => [
    for (final request in t.adapter.requests)
      if (request.path == '/v1/search/illust') request.query,
  ];

  testWidgets('面板内多次调整只在关闭时搜索一次', (tester) async {
    await mount(tester);
    expect(searches(), hasLength(1));

    await tester.tap(find.byTooltip('高级搜索'));
    await tester.pumpAndSettle();
    // 按面板从上到下的顺序点：scrollUntilVisible 会把命中项滚到顶部。
    await tapInSheet(tester, '标签完全一致');
    await tapInSheet(tester, '最早');
    await tapInSheet(tester, '隐藏 AI 生成作品');
    await tester.pumpAndSettle();

    expect(searches(), hasLength(1), reason: '面板打开期间不应发起搜索');

    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();

    expect(searches(), hasLength(2));
    final last = searches().last;
    expect(last['sort'], 'date_asc');
    expect(last['search_target'], 'exact_match_for_tags');
    expect(last['search_ai_type'], '1');
  });

  testWidgets('未改动时关闭面板不重新搜索', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('高级搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();

    expect(searches(), hasLength(1));
  });

  testWidgets('快捷栏删除筛选 chip 立即重新搜索', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('高级搜索'));
    await tester.pumpAndSettle();
    await tapInSheet(tester, '隐藏 AI 生成作品');
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();
    expect(searches(), hasLength(2));
    expect(find.text('隐藏 AI'), findsOneWidget);

    final chip = find.ancestor(
      of: find.text('隐藏 AI'),
      matching: find.byType(InputChip),
    );
    await tester.tap(
      find.descendant(of: chip, matching: find.byIcon(Icons.clear)),
    );
    await tester.pumpAndSettle();

    expect(searches(), hasLength(3));
    expect(searches().last.containsKey('search_ai_type'), isFalse);
    expect(find.text('隐藏 AI'), findsNothing);
  });
}
