import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/src/api/pixiv_api.dart';
import 'package:pixora/src/app/providers.dart';
import 'package:pixora/src/data/db/app_database.dart';
import 'package:pixora/src/data/mute/drift_mute_repository.dart';
import 'package:pixora/src/data/mute/mute_store.dart';
import 'package:pixora/src/data/settings/settings_controller.dart';
import 'package:pixora/src/feature/illust/illust_grid.dart';
import 'package:pixora/src/widget/scroll_to_top.dart';

import '../api/support/test_api.dart';

/// 「再次点击当前标签」：不在顶部时滚回顶部，已在顶部时刷新。
void main() {
  testWidgets('再次点击先回顶部，在顶部时刷新', (tester) async {
    final t = buildTestApi(
      responder: (_) => illustListJson(
        illusts: [for (var id = 1; id <= 40; id++) illustJson(id: id)],
      ),
    );
    addTearDown(t.dispose);
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = SettingsController(
      DriftPreferencesRepository(database),
      (_) {},
    );
    await settings.load();
    final mute = MuteStore(DriftMuteRepository(database));
    final reselect = ScrollToTopController();
    addTearDown(reselect.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pixivApiProvider.overrideWith((ref) => t.api),
          settingsControllerProvider.overrideWith((ref) => settings),
          muteStoreProvider.overrideWith((ref) => mute),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ScrollToTopScope(
              controller: reselect,
              child: IllustGridView(
                createPaginator: (api) => Paginator<Illust>(
                  first: () => api.illust.recommended(),
                  byNextUrl: api.illust.nextIllusts,
                  idOf: (item) => item.id,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    int requestCount() => t.adapter.requests
        .where((r) => r.path == '/v1/illust/recommended')
        .length;
    double offset() => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    expect(requestCount(), 1);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2500));
    await tester.pumpAndSettle();
    expect(offset(), greaterThan(1000));
    expect(find.byTooltip('回到顶部'), findsOneWidget);

    reselect.trigger();
    await tester.pumpAndSettle();
    expect(offset(), 0);
    expect(requestCount(), 1, reason: '不在顶部时只滚动，不刷新');

    reselect.trigger();
    await tester.pumpAndSettle();
    expect(requestCount(), 2, reason: '已在顶部时再次点击触发刷新');
  });
}
