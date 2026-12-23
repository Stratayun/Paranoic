import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/files/files_screen.dart';
import 'package:paranoic/features/home/home_bento.dart';
import 'package:paranoic/features/protection/app_lock.dart';
import 'package:paranoic/main.dart' show ParanoicApp;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/shell/glass_shell.dart';
import 'package:paranoic/shell/home_logo.dart';

class _Services implements CoreServices {
  final saved = <String, Object?>{};
  @override
  Future<List<PlaceInfo>> places() async => const [PlaceInfo('phone', 'Внутренняя память', writable: true, removable: true)];
  @override
  Future<PlaceOverview> overview(String placeId) async => PlaceOverview(
      total: 128 << 30, free: 64 << 30, kindBytes: const [1 << 30, 0, 0, 0, 0, 0], kindCounts: const [7, 6, 5, 4, 3, 2], downloads: 9, week: const [], partial: false);
  @override
  Future<void> setSetting(String key, Object? value) async => saved[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(StateError('${invocation.memberName}'));
}

void main() {
  testWidgets('the lock check never shows between the system splash and the first screen', (tester) async {
    appLockState.value = AppLockUiState.checking;
    await tester.pumpWidget(const ParanoicApp());
    await tester.pump();
    final mark = find.byWidgetPredicate((w) => w is RefIcon && w.name == 'logo' && w.size == 184);
    expect(mark.hitTestable(), findsOneWidget, reason: 'the mark lies above the lock screen');
    expect(tester.widget<ColoredBox>(find.ancestor(of: mark, matching: find.byType(ColoredBox)).first).color, splashGround);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  test('Home opens with the numbers of the last time', () async {
    final services = _Services();
    final first = LiveCore(services);
    await first.reloadPlaces();
    await first.refreshHome();
    final saved = services.saved['home'];
    expect(saved, isNotNull);

    final next = LiveCore(_Services())..restoreHome(saved);
    expect(next.deviceStorage.totalGb, 128);
    expect(next.deviceStorage.usedGb, 64);
    expect([for (final c in next.categories) c.count], [7, 6, 5, 4, 9, null]);
    expect(next.usage.map((u) => u.id), first.usage.map((u) => u.id));

    final other = LiveCore(_Services())..restoreHome({'disk': 'x'});
    expect(other.deviceStorage.totalGb, 1);
  });

  testWidgets('changing the tab rebuilds only the pages it concerns', (tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final core = LiveCore(_Services());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GlassShell(core: core))));
    await tester.pump(const Duration(milliseconds: 400));
    final shell = tester.state(find.byType(GlassShell)) as dynamic;
    shell.select(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final files = tester.widget(find.byType(FilesScreen));
    // The rounded edge of the page leaves the rim of the search field alone.
    final edge = tester.getRect(find.ancestor(of: find.byType(FilesScreen), matching: find.byType(ClipRRect)).first);
    final search = tester.getRect(find.ancestor(of: find.byWidgetPredicate((w) => w is RefIcon && w.name == 'search'), matching: find.byType(Glass2)).first);
    expect(search.top - edge.top, 8);
    shell.select(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(identical(tester.widget(find.byType(FilesScreen, skipOffstage: false)), files), isTrue);
    expect(tester.widget<BentoHome>(find.byType(BentoHome)).active, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the mark assembles at every visit to Home, only when it is seen', (tester) async {
    addTearDown(() {
      firstScreenShown.value = false;
      appLocked.value = true;
      UiPrefs.motion.value = true;
    });
    firstScreenShown.value = false;
    appLocked.value = true;
    final moving = find.descendant(of: find.byType(HomeLogo), matching: find.byType(CustomPaint));
    Future<void> show(bool active) => tester.pumpWidget(MaterialApp(home: Center(child: HomeLogo(active: active, size: 34))));

    await show(true);
    expect(moving, findsNothing);
    firstScreenShown.value = true;
    await tester.pump();
    expect(moving, findsNothing, reason: 'the lock screen is above');
    appLocked.value = false;
    await tester.pump();
    expect(moving, findsWidgets);
    await tester.pumpAndSettle();
    expect(moving, findsNothing);

    await show(false);
    expect(moving, findsNothing);
    await show(true);
    expect(moving, findsWidgets, reason: 'again at the next visit');
    await tester.pumpAndSettle();

    UiPrefs.motion.value = false;
    await show(false);
    await show(true);
    expect(moving, findsNothing);
  });
}
