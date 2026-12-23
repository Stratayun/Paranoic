import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/favorites/favorites_screen.dart';
import 'package:paranoic/features/files/file_actions.dart';
import 'package:paranoic/features/protection/new_vault.dart';
import 'package:paranoic/features/welcome/start_failure.dart';
import 'package:paranoic/main.dart' show ParanoicApp;
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/shell/glass_shell.dart';

const _hash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

class _Services implements CoreServices {
  final labels = <String, List<String>>{};
  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('own', 'Paranoic', writable: true, removable: false),
        PlaceInfo('phone', 'Внутренняя память', writable: true, removable: true),
      ];
  @override
  Future<List<String>> fileLabels(String placeId, String path) async => labels['$placeId/$path'] ?? const [];
  @override
  Future<void> setFileLabels(String placeId, String path, List<String> next) async => labels['$placeId/$path'] = next;
  @override
  Future<List<(String, EntryInfo)>> labelledFiles(String label) async => [
        for (final MapEntry(:key, :value) in labels.entries)
          if (value.contains(label))
            (key.split('/').first, EntryInfo(key.substring(key.indexOf('/') + 1), key.split('/').last, folder: !key.contains('.'), bytes: 1, modifiedMs: 1)),
      ];
  @override
  Future<List<EntryInfo>> list(String placeId, String path) async => const [];
  @override
  Future<List<PlaceInfo>> servers() async => const [];
  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];
  @override
  Future<List<(String, EntryInfo)>> recentFiles() async => const [];
  @override
  Future<(String, String)> inspect(String placeId, String path) async => ('pdf', 'application/pdf');
  @override
  Future<String> fileHash(String placeId, String path) async => _hash;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// SHOTS=<folder> saves what the test sees; without it nothing is written.
Future<void> _shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SHOTS'];
  if (dir == null) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(Uint8List.view(png!.buffer));
  });
}

void main() {
  late _Services services;
  late LiveCore core;

  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final weight in ['regular', 'medium', 'semibold', 'bold']) {
      inter.addFont(Future.value(ByteData.sublistView(File('../../app/assets/fonts/inter_$weight.ttf').readAsBytesSync())));
    }
    await inter.load();
  });

  setUp(() async {
    Device.current = DesktopDevice(windows: false);
    Prefs.set('workspace.pins', <String>[]);
    services = _Services();
    core = LiveCore(services);
    await core.reloadPlaces();
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a phone has four tabs, one header for favourites, and Protection lists encrypted folders at once', (tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(home: GlassShell(core: core)));
    await tester.pump(const Duration(seconds: 1));
    await _shot(tester, 'home');
    final state = tester.state(find.byType(GlassShell)) as dynamic;
    state.select(3);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await _shot(tester, 'protection');
    expect(find.text(t.protectionVaultsTitle), findsOneWidget);
    expect(find.text(t.protectionSingleFileTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
    state.select(1);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await _shot(tester, 'files');
    state.select(4);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await _shot(tester, 'settings');
    expect(find.text(t.settingsSecurityTitle), findsOneWidget, reason: 'settings follow the four tabs');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the sixth tile of Home leads to the encrypted folders', (tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(home: GlassShell(core: core)));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text(t.categoryVaults));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect((tester.state(find.byType(GlassShell)) as dynamic).tab, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  for (final motion in [true, false]) {
    testWidgets('the start mark gives way to the first screen, motion: $motion', (tester) async {
      phone(tester);
      UiPrefs.motion.value = motion;
      final mark = find.byWidgetPredicate((w) => w is RefIcon && w.name == 'logo' && w.size == 184);
      await tester.pumpWidget(const ParanoicApp());
      // The failure of the core is remembered between the runs, so the second one may start without the mark.
      if (motion) expect(mark, findsOneWidget);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      // The fade starts one frame after the first screen is built.
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(mark, findsNothing);
      expect(find.byType(StartFailure), findsOneWidget, reason: 'tests have no core library');
      UiPrefs.motion.value = true;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }

  testWidgets('folders pinned by an older version get the star; a pin of a removed tool disappears', (tester) async {
    phone(tester);
    Prefs.set('workspace.pins', ['folder|phone::Docs/Work|Work|x|folder', 'tool|verify|Old|x|check', 'tool|scanner|Scan|x|scan']);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: FavoritesScreen(core: core, onNotice: (_) {})))));
    await tester.pumpAndSettle();
    expect(services.labels['phone/Docs/Work'], [favoritesLabel]);
    expect(Prefs.get<List<String>>('workspace.pins').where((p) => p.startsWith('folder')), isEmpty);
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Old'), findsNothing);
    await _shot(tester, 'favorites');
  });

  test('the star keeps other labels and works for several files at once', () async {
    services.labels['phone/a.txt'] = ['Работа'];
    expect(await core.toggleFavourite([('phone', 'a.txt'), ('phone', 'b.txt')]), isTrue);
    expect(services.labels['phone/a.txt'], ['Работа', favoritesLabel]);
    expect(core.isFavourite('phone', 'b.txt'), isTrue);
    expect(await core.toggleFavourite([('phone', 'a.txt'), ('phone', 'b.txt')]), isFalse);
    expect(services.labels['phone/a.txt'], ['Работа']);
  });

  testWidgets('properties compare the checksum with the published one', (tester) async {
    phone(tester);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(key: ValueKey('home')))));
    fileAction(tester.element(find.byKey(const ValueKey('home'))), FileAction.properties, ['a.pdf'], core, (_) {},
        entries: [const FileEntry('a.pdf', 'a.pdf', '')]);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('SHA-256'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  ${_hash.toUpperCase()}\n');
    await tester.pumpAndSettle();
    expect(find.text(t.filesHashSame), findsOneWidget);
    await _shot(tester, 'properties');
    await tester.enterText(find.byType(TextField), _hash.replaceFirst('a', 'b'));
    await tester.pumpAndSettle();
    expect(find.text(t.filesHashDifferent), findsOneWidget);
  });

  testWidgets('a new encrypted folder asks where; the format waits under «More»', (tester) async {
    phone(tester);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(key: ValueKey('home')))));
    newLiveVault(tester.element(find.byKey(const ValueKey('home'))), core, (_) {});
    await tester.pumpAndSettle();
    expect(find.text(t.newVaultWhere), findsOneWidget);
    expect(find.text(t.newVaultFormat), findsNothing);
    await _shot(tester, 'newvault');
    await tester.tap(find.text(t.newVaultMore));
    await tester.pumpAndSettle();
    expect(find.text(t.newVaultFormat), findsOneWidget);
    await _shot(tester, 'newvault_more');
  });
}
