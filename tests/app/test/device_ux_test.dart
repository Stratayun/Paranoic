// Regression tests for real-device Android UX fixes:
// - ts() line-height multiplier vs pixel height handling (no smashed text)
// - PeekEye visibility toggle on password fields (AppLock _PasswordsForm, KeySourcePicker)
// - Connected SAF/local folder disconnect action & SAF mode detaching stale direct local volumes
// - Storage analysis honest "System & app data" label + top-level refine card when Usage Access is off
// - Encrypted vault folders enforced copy-only in closed form (locking open vaults first)
// - Onboarding fingerprint toggle chaining directly into password setup when unset
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/files/files_screen.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/features/media/live_gallery.dart';
import 'package:paranoic/features/protection/app_lock.dart';
import 'package:paranoic/features/protection/key_card.dart';
import 'package:paranoic/features/tools/live_backup.dart';
import 'package:paranoic/features/tools/live_documents.dart';
import 'package:paranoic/features/tools/tools.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart' show syncStorageVolumes;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/diagnostics_hub.dart';

class _TestDevice extends DesktopDevice implements StorageAccess, Fingerprint, SystemInsights {
  _TestDevice({
    this.storageGranted = false,
    this.fingerprintAvailable = true,
  }) : super(windows: false);

  final bool storageGranted;
  final bool fingerprintAvailable;
  final releasedSafUris = <String>[];
  int confirmEnablingCalls = 0;

  @override
  StorageAccess get storageAccess => this;

  @override
  Fingerprint get fingerprint => this;

  @override
  SystemInsights get insights => this;

  @override
  Future<bool> granted() async => storageGranted;

  @override
  Future<void> request() async {}

  @override
  Future<List<({String path, String label, bool removable})>> volumes() async => const [];

  @override
  Future<({String uri, String label})?> pickSafFolder() async => null;

  @override
  Future<void> releaseSafFolder(String uri) async {
    releasedSafUris.add(uri);
  }

  @override
  Future<FingerprintStatus> status() async =>
      fingerprintAvailable ? FingerprintStatus.available : FingerprintStatus.notEnrolled;

  @override
  Future<bool> confirm({required bool enabling}) async {
    if (enabling) confirmEnablingCalls++;
    return true;
  }

  @override
  Future<String?> confirmUnlock() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeServices implements CoreServices {
  final placesList = <PlaceInfo>[
    const PlaceInfo('app', 'Paranoic', writable: true, removable: false),
  ];
  final roots = <String, String>{'app': '/data/user/0/paranoic/own'};
  final serverIds = <String>{};
  final listings = <String, List<EntryInfo>>{};
  final mediaByPlace = <String, List<EntryInfo>>{};
  var docsCatalog = <(String, EntryInfo)>[];
  final forgotten = <String>[];
  final transfers = <({String from, String path, String to, String parent, String name, bool move})>[];
  int lockAllCalls = 0;
  bool lockConfigured = false;

  void addLocalInternal() {
    placesList.add(const PlaceInfo('int', internalMemoryName, writable: true, removable: true));
    roots['int'] = '/storage/emulated/0';
  }

  void addSaf(String id, String name) {
    placesList.add(PlaceInfo(id, name, writable: true, removable: true));
    // SAF places do not have a local POSIX path (placeRoot returns null).
  }

  void addWebdav(String id, String name) {
    placesList.add(PlaceInfo(id, name, writable: true, removable: true));
    serverIds.add(id);
  }

  @override
  Future<List<PlaceInfo>> places() async => List.of(placesList);

  @override
  Future<String?> placeRoot(String placeId) async => roots[placeId];

  @override
  Future<List<PlaceInfo>> servers() async => [
        for (final p in placesList)
          if (serverIds.contains(p.id)) p,
      ];

  @override
  Future<List<SavedServerInfo>> savedServers() async => [
        for (final p in placesList)
          if (serverIds.contains(p.id))
            SavedServerInfo(id: p.id, label: p.name, url: 'https://example.invalid', user: 'u', rememberPassword: true, connected: true),
      ];


  @override
  Future<bool> refreshPlaces() async => false;

  @override
  Future<void> forgetPlace(String placeId) async {
    forgotten.add(placeId);
    placesList.removeWhere((p) => p.id == placeId);
    roots.remove(placeId);
  }

  @override
  Future<PlaceInfo> attachSafFolder(String treeUri, String label) async {
    final p = PlaceInfo('saf-new', label, writable: true, removable: true);
    placesList.add(p);
    return p;
  }

  @override
  Future<List<EntryInfo>> list(String placeId, String path) async => listings['$placeId/$path'] ?? const [];

  @override
  Future<void> lockAll() async {
    lockAllCalls++;
  }

  @override
  Future<JobInfo> transfer(String placeId, String path, String toPlace, String parent, String name, {required bool move}) async {
    transfers.add((from: placeId, path: path, to: toPlace, parent: parent, name: name, move: move));
    return const JobInfo('j1', 'copy', JobState.done, done: 1, total: 1, canCancel: false);
  }

  @override
  Future<PlaceOverview> overview(String placeId) async => const PlaceOverview(
        total: 256 * (1 << 30),
        free: 56 * (1 << 30),
        kindBytes: [2 << 30, 1 << 30, 0, 1 << 30, 0, 0],
        kindCounts: [1, 1, 0, 1, 0, 0],
        downloads: 0,
        week: [0, 0, 0, 0, 0, 0, 0],
        folders: [],
        partial: false,
      );

  @override
  Future<TrashStatsInfo> trashStats() async => const TrashStatsInfo(
        readyCount: 0,
        totalBytes: 0,
        unavailableCount: 0,
        pendingCount: 0,
        orphanedCount: 0,
        catalogState: TrashCatalogStateInfo.ready,
        clockJumpPaused: false,
      );

  @override
  Future<List<(String, EntryInfo)>> recentFiles() async => const [];

  @override
  Future<List<EntryInfo>> mediaScan(String placeId, {int limit = 200}) async => mediaByPlace[placeId] ?? const [];

  @override
  Future<List<(String, int, int, int)>> mediaIndex() async => const [];

  @override
  Future<DocumentCatalog> documentCatalog() async => DocumentCatalog(List.of(docsCatalog), partial: false);

  @override
  Future<AppLockStatusInfo> appLockStatus() async => AppLockStatusInfo(
        state: lockConfigured ? AppLockStateInfo.unlocked : AppLockStateInfo.notConfigured,
        set: lockConfigured,
      );

  @override
  Future<void> appLockSet(Uint8List current, Uint8List fresh) async {
    lockConfigured = true;
  }

  @override
  Future<void> appLockVerify(Uint8List password) async {}

  @override
  int get appLockMinLength => 4;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() {
    Device.current = DesktopDevice(windows: false);
    Prefs.set('security.biometrics', false);
    Prefs.set('spaces.media', 'device');
    Prefs.set('spaces.documents', 'device');
    DiagnosticsHub.events.value = const [];
  });

  test('ts() treats <= 4.0 height as line-height multiplier and > 4.0 as pixel height', () {
    expect(ts(12, height: 1.45).height, closeTo(1.45, 0.0001));
    expect(ts(13.5, height: 1.35).height, closeTo(1.35, 0.0001));
    expect(ts(13.5, height: 20).height, closeTo(20 / 13.5, 0.0001));
    expect(ts(14).height, isNull);
  });

  testWidgets('KeySourcePicker toggles key visibility with PeekEye', (tester) async {
    final ctrl = TextEditingController(text: 'PRNKEY1:ABCDEF');
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: KeySourcePicker(
          controller: ctrl,
          enabled: true,
          hasValidKey: false,
          onPickFile: () {},
        ),
      ),
    ));

    expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
    await tester.tap(find.byType(PeekEye));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isFalse);
  });

  test('syncStorageVolumes in SAF mode detaches stale direct local storage while keeping app, SAF, and WebDAV', () async {
    Device.current = _TestDevice(storageGranted: false);
    final services = _FakeServices()
      ..addLocalInternal()
      ..addSaf('saf-1', 'QwenDownloads')
      ..addWebdav('dav-1', 'Nextcloud');
    final core = LiveCore(services);

    await syncStorageVolumes(core, initial: false);

    expect(core.storageNeeded.value, isTrue);
    expect(services.forgotten, ['int']);
    expect(core.readablePlaces.map((p) => p.id), containsAll(['app', 'saf-1', 'dav-1']));
    expect(core.readablePlaces.map((p) => p.id), isNot(contains('int')));
    expect(core.isSafPlace('saf-1'), isTrue);
    expect(core.isSafPlace('app'), isFalse);
    expect(core.isSafPlace('dav-1'), isFalse);
  });

  testWidgets('Connected SAF folder shows disconnect menu and releases permission on confirm', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final dev = _TestDevice(storageGranted: false);
    Device.current = dev;
    final services = _FakeServices();
    final core = LiveCore(services);
    core.storageNeeded.value = true;
    await core.attachSafFolder('content://tree/primary:QwenDownloads', 'QwenDownloads');
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FilesScreen(core: core, onNotice: notices.add)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('QwenDownloads'), findsOneWidget);
    // Tap the ⋮ menu button on the connected SAF folder row.
    await tester.tap(find.byWidgetPredicate((w) => w.runtimeType.toString() == 'RefIcon' && (w as dynamic).name == 'more').first);
    await tester.pumpAndSettle();

    expect(find.text(t.placeDisconnectConfirmTitle('QwenDownloads')), findsOneWidget);
    await tester.tap(find.text(t.placeDisconnectAction));
    await tester.pumpAndSettle();

    expect(services.forgotten, contains('saf-new'));
    expect(dev.releasedSafUris, ['content://tree/primary:QwenDownloads']);
    expect(notices.last, t.placeDisconnectedNotice('QwenDownloads'));
  });

  test('transferAt closes open vaults and forces copy-only when moving an encrypted folder', () async {
    final services = _FakeServices()..addLocalInternal();
    services.listings['app/MyVault'] = [
      const EntryInfo('MyVault/paranoic.vault', 'paranoic.vault', folder: false, bytes: 128),
    ];
    final core = LiveCore(services);
    await core.reloadPlaces();

    final dst = core.placeById('int')!;
    final vaultEntry = const FileEntry('MyVault', 'MyVault', '', folder: true);
    final vaultCopiedOnly = await core.transferAt('app', [vaultEntry], dst, move: true, folder: 'Download');

    expect(vaultCopiedOnly, isTrue);
    expect(services.lockAllCalls, 1);
    expect(services.transfers.length, 1);
    expect(services.transfers.single.move, isFalse, reason: 'encrypted folders must copy in closed form, never auto-move');
  });

  testWidgets('Storage analysis combines system + apps honestly without requesting Usage Access', (tester) async {
    Device.current = _TestDevice(storageGranted: true);
    final services = _FakeServices()..addLocalInternal();
    final core = LiveCore(services);
    core.storageNeeded.value = false;
    await core.reloadPlaces();
    await core.refreshHome();

    expect(core.usage.any((u) => u.id == 'systemAndAppData'), isTrue);
    expect(core.usage.any((u) => u.id == 'apps'), isFalse);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => openTool(context, 'storage', core, (_) {}),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text(t.usageSystemAndAppData), findsOneWidget);
  });

  testWidgets('AppLockSettings fingerprint toggle chains directly into password setup when no password is set', (tester) async {
    final dev = _TestDevice(fingerprintAvailable: true);
    Device.current = dev;
    final services = _FakeServices();
    await startAppLock(services);
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AppLockSettings(notice: notices.add)),
    ));
    await tester.pumpAndSettle();

    // Tap the fingerprint switch while no password is set: should open password sheet (with PeekEye) instead of dead-ending.
    await tester.tap(find.byType(GlassSwitch));
    await tester.pumpAndSettle();

    expect(find.text(t.lockNewPassword), findsOneWidget);
    expect(find.byType(PeekEye), findsNWidgets(2));

    // Enter a valid password twice and submit: should chain straight into fingerprint confirmation!
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '123456');
    await tester.enterText(fields.at(1), '123456');
    await tester.tap(find.text(t.commonDone));
    await tester.pumpAndSettle();

    expect(services.lockConfigured, isTrue);
    expect(dev.confirmEnablingCalls, 1);
    expect(Prefs.get<bool>('security.biometrics'), isTrue);
    expect(notices, contains(t.lockFingerprintOn));
  });

  testWidgets('Media auto-switches from device to app in SAF mode when device has 0 media and app has audio', (tester) async {
    Prefs.set('spaces.media', 'device');
    final services = _FakeServices();
    services.mediaByPlace['app'] = [
      const EntryInfo('track.mp3', 'track.mp3', folder: false, bytes: 4096, modifiedMs: 1700000000000),
    ];
    final core = LiveCore(services);
    core.storageNeeded.value = true;
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LiveGallery(core: core, onNotice: (_) {}, initialFilter: 'audio')),
    ));
    await tester.pumpAndSettle();

    expect(Prefs.get<String>('spaces.media'), 'app');
    expect(find.text('${t.spaceDevice} (0)'), findsOneWidget);
    expect(find.text('${t.spaceApp} (1)'), findsOneWidget);
    expect(find.text('track.mp3'), findsOneWidget);
  });

  testWidgets('Documents auto-switches from device to app in SAF mode when device has 0 docs and app has PDF', (tester) async {
    Prefs.set('spaces.documents', 'device');
    final services = _FakeServices();
    services.docsCatalog = [
      ('app', const EntryInfo('manual.pdf', 'manual.pdf', folder: false, bytes: 12000, modifiedMs: 1700000000000)),
    ];
    final core = LiveCore(services);
    core.storageNeeded.value = true;
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LiveDocuments(core: core, notice: (_) {})),
    ));
    await tester.pumpAndSettle();

    expect(Prefs.get<String>('spaces.documents'), 'app');
    expect(find.text('${t.spaceDevice} (0)'), findsOneWidget);
    expect(find.text('${t.spaceApp} (1)'), findsOneWidget);
    expect(find.text('manual.pdf'), findsOneWidget);
  });

  testWidgets('pickPlaceFiles extensions filter shows only folders and matching .paranoic files', (tester) async {
    final services = _FakeServices();
    services.listings['app/'] = [
      const EntryInfo('Sub', 'Sub', folder: true, bytes: 0),
      const EntryInfo('backup.paranoic', 'backup.paranoic', folder: false, bytes: 2048),
      const EntryInfo('secret.txt', 'secret.txt', folder: false, bytes: 512),
    ];
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => pickPlaceFiles(context, core, extensions: const {'paranoic'}),
            child: const Text('pick'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();

    expect(find.text('Sub'), findsOneWidget);
    expect(find.text('backup.paranoic'), findsOneWidget);
    expect(find.text('secret.txt'), findsNothing);
  });

  testWidgets('Backup create sheet uses unified PeekEye on both password fields', (tester) async {
    final services = _FakeServices()..addSaf('saf-1', 'Backups');
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LiveBackup(
          core: core,
          notice: (_) {},
          pickTargetFolder: (_, _, _) async => ('saf-1', ''),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text(t.backupCreateTitle));
    await tester.pumpAndSettle();

    expect(find.byType(PeekEye), findsNWidgets(2));
  });

  testWidgets('FilesScreen pins selection bar, syncs filesSelecting, and hides per-row menus on multi-select', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final services = _FakeServices();
    services.listings['app/'] = [
      const EntryInfo('alpha.txt', 'alpha.txt', folder: false, bytes: 100),
      const EntryInfo('beta.txt', 'beta.txt', folder: false, bytes: 200),
    ];
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FilesScreen(core: core, onNotice: (_) {}, initialPlace: 'app', initialFolder: ''),
      ),
    ));
    await tester.pumpAndSettle();

    // Before selection: per-row ⋮ buttons exist (1 folder ⋮ + 2 row ⋮ = 3).
    final moreIconsBefore = find.byWidgetPredicate((w) => w.runtimeType.toString() == 'RefIcon' && (w as dynamic).name == 'more');
    expect(moreIconsBefore, findsNWidgets(3));
    expect(core.filesSelecting.value, isFalse);

    // Long-press first file and tap second file to select both.
    await tester.longPress(find.text('alpha.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('beta.txt'));
    await tester.pumpAndSettle();

    expect(core.filesSelecting.value, isTrue);
    expect(find.text(t.filesSelectedCount(2)), findsOneWidget);
    // Per-row ⋮ menus are hidden while selecting (the folder toolbar and the selection bar keep theirs).
    expect(moreIconsBefore, findsNWidgets(2));
  });

  test('DiagnosticsHub collapses consecutive identical events with (×N)', () {
    DiagnosticsHub.events.value = const [];
    DiagnosticsHub.record(severity: DiagSeverity.warn, layer: 'files', code: 'REPEAT_ERR', summary: 'Same issue', detail: 'Same detail');
    DiagnosticsHub.record(severity: DiagSeverity.warn, layer: 'files', code: 'REPEAT_ERR', summary: 'Same issue', detail: 'Same detail');
    DiagnosticsHub.record(severity: DiagSeverity.warn, layer: 'files', code: 'REPEAT_ERR', summary: 'Same issue', detail: 'Same detail');

    expect(DiagnosticsHub.events.value.length, 1);
    expect(DiagnosticsHub.events.value.single.detail, 'Same detail (×3)');
  });
}
