// Deletion rules, TrashScreen, and instant Media refresh
// when "All files access" is granted without restarting the app.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/delete_flow.dart';
import 'package:paranoic/features/media/live_gallery.dart';
import 'package:paranoic/features/tools/trash_screen.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart' show syncStorageVolumes;
import 'package:paranoic/services/core_services.dart';

class _Services implements CoreServices {
  _Services({
    this.phoneAttached = true,
    this.phoneMedia = const [],
    this.unavailableTrashPlaces = const {},
    this.throwOnTrashSupport = false,
    this.failTrashMove = false,
    this.catalogState = TrashCatalogStateInfo.ready,
    List<TrashItemInfo>? initialTrash,
  }) : trashItems = List<TrashItemInfo>.of(initialTrash ?? const []);

  final Set<String> missing = const {};
  bool phoneAttached;
  final List<EntryInfo> phoneMedia;
  final Set<String> trashPlaces = const {'phone', 'own'};
  final Set<String> unavailableTrashPlaces;
  final bool throwOnTrashSupport;
  final bool failTrashMove;
  TrashCatalogStateInfo catalogState;
  bool clockJumpPaused = false;
  final List<TrashItemInfo> trashItems;
  final deleted = <String>[];
  final trashed = <String>[];
  final restoredIds = <String>[];
  final purgedIds = <String>[];
  int expiredPurgeCalls = 0;
  int retryOpenCalls = 0;
  int mediaScanCount = 0;

  @override
  Future<List<PlaceInfo>> places() async => [
        if (phoneAttached) const PlaceInfo('phone', 'Внутренняя память', writable: true, removable: true),
        const PlaceInfo('own', 'Paranoic', writable: true, removable: false),
        const PlaceInfo('saf', 'SD (SAF)', writable: true, removable: true),
      ];
  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];
  @override
  Future<String?> placeRoot(String placeId) async => '/data/$placeId';
  @override
  Future<PlaceInfo> attachFolderNamed(String path, String name) async {
    phoneAttached = true;
    return PlaceInfo('phone', name, writable: true, removable: true);
  }
  @override
  Future<bool> refreshPlaces() async => false;
  @override
  Future<List<EntryInfo>> mediaScan(String placeId, {int limit = 5000}) async {
    mediaScanCount++;
    if (placeId == 'phone') return phoneMedia;
    return const [];
  }
  @override
  Future<List<(String, int, int, int)>> mediaIndex() async => const [];
  @override
  Future<PlaceOverview> overview(String placeId) async => const PlaceOverview(
        total: 64 * (1 << 30),
        free: 32 * (1 << 30),
        kindBytes: [0, 0, 0, 0, 0, 0],
        kindCounts: [0, 0, 0, 0, 0, 0],
        downloads: 0,
        week: [0, 0, 0, 0, 0, 0, 0],
        partial: false,
      );
  @override
  Future<List<(String, EntryInfo)>> recentFiles() async => const [];
  @override
  Future<TrashSupportMode> trashSupport(String placeId) async {
    if (throwOnTrashSupport) throw StateError('keystore error');
    if (unavailableTrashPlaces.contains(placeId)) return TrashSupportMode.unavailable;
    return trashPlaces.contains(placeId) ? TrashSupportMode.supported : TrashSupportMode.unsupported;
  }
  @override
  Future<TrashStatsInfo> trashStats() async => TrashStatsInfo(
        readyCount: trashItems.where((i) => i.state == TrashEntryStateInfo.ready).length,
        totalBytes: trashItems.fold<int>(0, (s, i) => s + i.bytes),
        unavailableCount: trashItems.where((i) => !i.available).length,
        pendingCount: 0,
        orphanedCount: trashItems.where((i) => i.state == TrashEntryStateInfo.orphaned).length,
        catalogState: catalogState,
        clockJumpPaused: clockJumpPaused,
      );
  @override
  Future<TrashCatalogStateInfo> trashRetryOpen() async {
    retryOpenCalls++;
    catalogState = TrashCatalogStateInfo.ready;
    return catalogState;
  }
  @override
  Future<int> trashRecoverCorrupt() async {
    catalogState = TrashCatalogStateInfo.ready;
    return 0;
  }
  /// Encrypted folders inside a folder, by its path; null path with complete=false: too many folders to check.
  final nested = <String, ({String? path, bool complete})>{};
  var uncheckedMoves = 0;
  bool serverTrash = false;
  @override
  Future<({String? path, bool complete})> nestedVault(String placeId, String path) async =>
      nested[path] ?? (path: null, complete: true);
  @override
  Future<bool> serverKeepsTrash(String placeId) async => serverTrash;
  @override
  Future<TrashReportInfo> trashMoveUnchecked(List<({String place, String path, bool folder})> items) {
    uncheckedMoves++;
    return trashMove(items);
  }
  @override
  Future<TrashReportInfo> trashMove(List<({String place, String path, bool folder})> items) async {
    final moved = <({String placeId, String path})>[];
    final ids = <String>[];
    final failed = <TrashFailureInfo>[];
    for (final item in items) {
      if (failTrashMove) {
        failed.add(TrashFailureInfo(placeId: item.place, path: item.path, error: 'denied'));
      } else if (missing.contains(item.path)) {
        failed.add(TrashFailureInfo(placeId: item.place, path: item.path, error: 'NotFound'));
      } else {
        trashed.add('${item.place}/${item.path}');
        moved.add((placeId: item.place, path: item.path));
        ids.add('moved-${ids.length}');
      }
    }
    return TrashReportInfo(items: moved, succeededIds: ids, failed: failed);
  }
  @override
  Future<List<TrashItemInfo>> trashListPage(int offset, int limit) async {
    if (offset >= trashItems.length) return const [];
    final end = (offset + limit).clamp(0, trashItems.length);
    return trashItems.sublist(offset, end);
  }
  @override
  Future<TrashReportInfo> trashRestore(List<String> ids) async {
    final restored = <({String placeId, String path})>[];
    final okIds = <String>[];
    for (final id in ids) {
      final idx = trashItems.indexWhere((i) => i.id == id);
      if (idx >= 0) {
        final item = trashItems.removeAt(idx);
        restoredIds.add(id);
        okIds.add(id);
        restored.add((placeId: item.placeId, path: item.path));
      }
    }
    return TrashReportInfo(items: restored, succeededIds: okIds, failed: const []);
  }
  @override
  Future<({String placeId, String path})> trashRestoreTo(
    String id,
    String targetPlaceId,
    String targetParent, {
    String? fileName,
  }) async {
    trashItems.removeWhere((i) => i.id == id);
    restoredIds.add(id);
    return (placeId: targetPlaceId, path: targetParent.isEmpty ? (fileName ?? id) : '$targetParent/${fileName ?? id}');
  }
  @override
  Future<TrashReportInfo> trashPurge(List<String> ids) async {
    final purged = <({String placeId, String path})>[];
    final okIds = <String>[];
    for (final id in ids) {
      final idx = trashItems.indexWhere((i) => i.id == id);
      if (idx >= 0) {
        final item = trashItems.removeAt(idx);
        purgedIds.add(id);
        okIds.add(id);
        purged.add((placeId: item.placeId, path: item.path));
      }
    }
    return TrashReportInfo(items: purged, succeededIds: okIds, failed: const []);
  }
  @override
  Future<TrashReportInfo> trashPurgeAllAvailable() async {
    final ids = [
      for (final i in trashItems)
        if (i.state == TrashEntryStateInfo.ready && i.available) i.id,
    ];
    return trashPurge(ids);
  }
  @override
  Future<int> trashPurgeExpired(int days) async {
    expiredPurgeCalls++;
    return 0;
  }
  @override
  Future<int> trashConfirmClockPurge(int days) async {
    clockJumpPaused = false;
    return 0;
  }
  @override
  Future<int> trashCount() async => trashItems.length;
  @override
  Future<JobInfo> delete(String placeId, String path, {bool recursive = false}) async {
    if (missing.contains(path)) throw StateError('NotFound');
    deleted.add('$placeId/$path');
    return const JobInfo('job', 'delete', JobState.done, done: 1, canCancel: false);
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Phone extends DesktopDevice implements StorageAccess {
  _Phone({this.storageGranted = true}) : super(windows: false);

  bool storageGranted;

  @override
  StorageAccess get storageAccess => this;

  @override
  Future<bool> granted() async => storageGranted;
  @override
  Future<void> request() async {}
  @override
  Future<List<({String path, String label, bool removable})>> volumes() async =>
      storageGranted ? const [(path: '/storage/emulated/0', label: 'Внутренняя память', removable: false)] : const [];
  @override
  Future<({String uri, String label})?> pickSafFolder() async => null;
  @override
  Future<void> releaseSafFolder(String uri) async {}
}

Future<bool> _run(WidgetTester tester, LiveCore core, List<DeleteItem> items, {required bool confirm, String? expectWarning}) async {
  await tester.pumpWidget(const MaterialApp(home: SizedBox(key: ValueKey('home'))));
  final result = deleteItems(tester.element(find.byKey(const ValueKey('home'))), core, items);
  await tester.pumpAndSettle();
  expect(find.text(t.commonDelete), findsWidgets, reason: 'the confirmation comes first');
  if (expectWarning != null) {
    expect(find.textContaining(expectWarning), findsOneWidget);
  }
  await tester.tap(find.text(confirm ? t.commonDelete : t.commonCancel));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  tearDown(() {
    Device.current = DesktopDevice(windows: false);
    Prefs.reset('files.');
    Prefs.reset('spaces.');
    Prefs.reset('trash.');
  });

  testWidgets('cancelling the confirmation deletes and trashes nothing', (tester) async {
    final services = _Services();
    final core = LiveCore(services);
    await core.reloadPlaces();
    expect(await _run(tester, core, [(place: 'phone', path: 'a.jpg', folder: false)], confirm: false), isFalse);
    expect(services.trashed, isEmpty);
    expect(services.deleted, isEmpty);
  });

  testWidgets('supported places (files, folders, internal memory) move to simple trash, SAF deletes permanently', (tester) async {
    final services = _Services();
    final core = LiveCore(services);
    await core.reloadPlaces();
    final ok = await _run(
      tester,
      core,
      [
        (place: 'phone', path: 'a.jpg', folder: false),
        (place: 'phone', path: 'doc.pdf', folder: false),
        (place: 'own', path: 'note.md', folder: false),
        (place: 'phone', path: 'Album', folder: true),
        (place: 'saf', path: 'ext.txt', folder: false),
      ],
      confirm: true,
      expectWarning: t.deleteMixedTrashBreakdown(4, 1),
    );
    expect(ok, isTrue);
    expect(services.trashed, ['phone/a.jpg', 'phone/doc.pdf', 'own/note.md', 'phone/Album']);
    expect(services.deleted, ['saf/ext.txt']);
  });

  testWidgets('bypass Trash toggle deletes permanently without moving to trash', (tester) async {
    final services = _Services();
    final core = LiveCore(services);
    await core.reloadPlaces();

    late bool result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await deleteItems(context, core, [(place: 'phone', path: 'a.jpg', folder: false)]);
          },
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(find.text(t.deleteBypassTrash), findsOneWidget);
    await tester.tap(find.text(t.deleteBypassTrash));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.commonDelete));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect(services.trashed, isEmpty);
    expect(services.deleted, ['phone/a.jpg']);
  });

  testWidgets('an encrypted folder inside is named before the question and never goes to the trash', (tester) async {
    final services = _Services()..nested['Docs'] = (path: 'Docs/Work/Secret', complete: true);
    final core = LiveCore(services);
    final items = [(place: 'phone', path: 'Docs', folder: true), (place: 'phone', path: 'a.txt', folder: false)];
    expect(await _run(tester, core, items, confirm: false, expectWarning: t.deleteHasVault('Secret')), isFalse);
    expect(services.deleted, isEmpty);
    expect(services.trashed, isEmpty);
    expect(await _run(tester, core, items, confirm: true, expectWarning: t.deleteHasVault('Secret')), isTrue);
    expect(services.deleted, ['phone/Docs']);
    expect(services.trashed, ['phone/a.txt']);
  });

  testWidgets('a folder too large to check says so and still goes to the trash', (tester) async {
    final services = _Services()..nested['Huge'] = (path: null, complete: false);
    final items = [(place: 'phone', path: 'Huge', folder: true)];
    expect(await _run(tester, LiveCore(services), items, confirm: true, expectWarning: t.deleteVaultUnknown('Huge')), isTrue);
    expect(services.uncheckedMoves, 1);
    expect(services.trashed, ['phone/Huge']);
  });

  testWidgets('readable originals of encrypted files: «keep» touches nothing', (tester) async {
    final services = _Services();
    await tester.pumpWidget(const MaterialApp(home: SizedBox(key: ValueKey('home'))));
    final done = deleteItemsWithOutcome(tester.element(find.byKey(const ValueKey('home'))), LiveCore(services),
        [(place: 'phone', path: 'a.jpg', folder: false)], originals: true);
    await tester.pumpAndSettle();
    expect(find.text(t.deleteOriginalsQuestion(1)), findsOneWidget);
    await tester.tap(find.text(t.deleteOriginalsKeep));
    await tester.pumpAndSettle();
    expect((await done).confirmed, isFalse);
    expect(services.trashed, isEmpty);
    expect(services.deleted, isEmpty);
  });

  testWidgets('trashMove failure NEVER falls back to permanent deletion', (tester) async {
    final services = _Services(failTrashMove: true);
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(const MaterialApp(home: SizedBox(key: ValueKey('home'))));
    Object? caught;
    final future = deleteItems(
      tester.element(find.byKey(const ValueKey('home'))),
      core,
      [(place: 'phone', path: 'precious.jpg', folder: false)],
    ).catchError((Object e) {
      caught = e;
      return false;
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.commonDelete));
    await tester.pumpAndSettle();
    await future;
    expect(caught, isA<DeleteFailure>());
    expect(services.deleted, isEmpty, reason: 'must never silently delete permanently on trash error');
  });

  testWidgets('TrashScreen shows honest banner, offline drive label, restores and confirms permanent purge', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final services = _Services(
      initialTrash: [
        TrashItemInfo(
          id: 'id-1',
          placeId: 'phone',
          path: 'DCIM/Camera/vacation.jpg',
          name: 'vacation.jpg',
          folder: false,
          bytes: 2 * 1024 * 1024,
          approx: false,
          deletedMs: now - 2 * Duration.millisecondsPerDay,
          available: true,
        ),
        TrashItemInfo(
          id: 'id-2',
          placeId: 'phone',
          path: 'Work',
          name: 'Work',
          folder: true,
          bytes: 12 * 1024 * 1024,
          approx: true,
          deletedMs: now - Duration.millisecondsPerDay,
          available: true,
        ),
        TrashItemInfo(
          id: 'id-3',
          placeId: 'usb-offline',
          path: 'Archive/movie.mkv',
          name: 'movie.mkv',
          folder: false,
          bytes: 500 * 1024 * 1024,
          approx: false,
          deletedMs: now,
          available: false,
        ),
      ],
    );
    final core = LiveCore(services);
    await core.reloadPlaces();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(home: TrashScreen(core: core, notice: notices.add)));
    await tester.pumpAndSettle();

    expect(services.expiredPurgeCalls, 1);
    expect(find.text(t.trashPrivacyBanner), findsOneWidget);
    expect(find.text('vacation.jpg'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('movie.mkv'), findsOneWidget);
    expect(find.textContaining('≥'), findsOneWidget);
    expect(find.textContaining(t.trashVolumeOffline), findsOneWidget);

    // Restore vacation.jpg
    await tester.tap(find.byWidgetPredicate((w) => w is ToolButton && w.icon == 'undo').first);
    await tester.pumpAndSettle();
    expect(services.restoredIds, ['id-1']);
    expect(find.text('vacation.jpg'), findsNothing);

    // Purge Work: asks confirmation first; Cancel keeps it, Delete purges it.
    await tester.tap(find.byWidgetPredicate((w) => w is ToolButton && w.icon == 'x').first);
    await tester.pumpAndSettle();
    expect(find.textContaining(t.trashPurgeOneConfirm), findsOneWidget);
    await tester.tap(find.text(t.commonCancel));
    await tester.pumpAndSettle();
    expect(services.purgedIds, isEmpty);

    await tester.tap(find.byWidgetPredicate((w) => w is ToolButton && w.icon == 'x').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.commonDelete));
    await tester.pumpAndSettle();
    expect(services.purgedIds, ['id-2']);
    expect(find.text('Work'), findsNothing);
  });

  testWidgets('Media refreshes immediately after granting All files access without restart', (tester) async {
    final services = _Services(
      phoneAttached: false,
      phoneMedia: [
        EntryInfo('DCIM/Camera/IMG_001.jpg', 'IMG_001.jpg', folder: false, bytes: 1024, modifiedMs: DateTime.now().millisecondsSinceEpoch),
      ],
    );
    final phone = Device.current = _Phone(storageGranted: false);
    final core = LiveCore(services);
    await syncStorageVolumes(core, initial: true);
    await core.reloadPlaces();
    expect(core.storageNeeded.value, isTrue);

    Prefs.set('spaces.media', 'device');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LiveGallery(core: core, onNotice: (_) {})),
    ));
    await tester.pumpAndSettle();
    expect(core.mediaCache, isEmpty);

    phone.storageGranted = true;
    await syncStorageVolumes(core);
    await tester.pumpAndSettle();

    expect(core.storageNeeded.value, isFalse);
    expect(core.mediaCache, hasLength(1));
    expect(core.mediaCache!.single.file.name, 'IMG_001.jpg');
  });

  testWidgets('New screenshot appears immediately in Media via syncMediaSilent without restart', (tester) async {
    final media = <EntryInfo>[
      EntryInfo('DCIM/Camera/IMG_001.jpg', 'IMG_001.jpg', folder: false, bytes: 1024, modifiedMs: 1000),
    ];
    final services = _Services(phoneAttached: true, phoneMedia: media);
    Device.current = _Phone(storageGranted: true);
    final core = LiveCore(services);
    await core.reloadPlaces();

    Prefs.set('spaces.media', 'device');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LiveGallery(core: core, onNotice: (_) {})),
    ));
    await tester.pumpAndSettle();

    media.add(const EntryInfo('Pictures/Screenshots/Screenshot_new.png', 'Screenshot_new.png', folder: false, bytes: 2048, modifiedMs: 2000));
    await core.syncMediaSilent();
    await tester.pumpAndSettle();

    expect(core.mediaCache, hasLength(2));
    expect(core.mediaCache!.first.file.name, 'Screenshot_new.png');
  });

  testWidgets('trashSupport unavailable or throwing NEVER falls back to permanent deletion', (tester) async {
    final services = _Services(unavailableTrashPlaces: {'phone'});
    final core = LiveCore(services);
    await core.reloadPlaces();
    await tester.pumpWidget(MaterialApp(home: Scaffold(key: const ValueKey('home'), body: Container())));

    Object? caught;
    await deleteItems(
      tester.element(find.byKey(const ValueKey('home'))),
      core,
      [(place: 'phone', path: 'precious.jpg', folder: false)],
    ).catchError((Object e) {
      caught = e;
      return false;
    });
    expect(caught, isA<DeleteFailure>());
    expect(services.deleted, isEmpty);
    expect(services.trashed, isEmpty);

    // Throwing from trashSupport must ALSO abort without permanent deletion!
    final throwingServices = _Services(throwOnTrashSupport: true);
    final throwingCore = LiveCore(throwingServices);
    await throwingCore.reloadPlaces();
    Object? caught2;
    await deleteItems(
      tester.element(find.byKey(const ValueKey('home'))),
      throwingCore,
      [(place: 'phone', path: 'precious.jpg', folder: false)],
    ).catchError((Object e) {
      caught2 = e;
      return false;
    });
    expect(caught2, isA<DeleteFailure>());
    expect(throwingServices.deleted, isEmpty);
    expect(throwingServices.trashed, isEmpty);
  });

  testWidgets('TrashScreen shows Locked banner with Retry and 3 sections (Recent, Offline, Recovered) + sizePending', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final services = _Services(
      catalogState: TrashCatalogStateInfo.locked,
      initialTrash: [
        TrashItemInfo(
          id: 'r-1',
          placeId: 'phone',
          path: 'Album',
          name: 'Album',
          folder: true,
          bytes: 0,
          approx: false,
          sizePending: true,
          deletedMs: now,
          available: true,
        ),
        TrashItemInfo(
          id: 'o-1',
          placeId: 'phone',
          path: '',
          name: 'recovered-12345678.jpg',
          folder: false,
          bytes: 4096,
          approx: false,
          deletedMs: 0,
          discoveredMs: now,
          detectedKind: 'image/jpeg',
          state: TrashEntryStateInfo.orphaned,
          available: true,
        ),
      ],
    );
    final core = LiveCore(services);
    await core.reloadPlaces();
    await tester.pumpWidget(MaterialApp(home: TrashScreen(core: core, notice: (_) {})));
    await tester.pumpAndSettle();

    expect(find.text(t.trashLockedTitle), findsWidgets);
    expect(find.text(t.trashRetryAction), findsOneWidget);

    await tester.tap(find.text(t.trashRetryAction));
    await tester.pumpAndSettle();

    expect(services.retryOpenCalls, 1);
    expect(find.text(t.trashSectionRecent), findsOneWidget);
    expect(find.text(t.trashSectionOrphaned), findsOneWidget);
    expect(find.textContaining(t.trashSizePending), findsOneWidget);
    expect(find.text('recovered-12345678.jpg'), findsOneWidget);
  });
}
