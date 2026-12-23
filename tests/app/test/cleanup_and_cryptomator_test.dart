import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/tools/live_cleanup.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/platform/secure_models.dart';
import 'package:paranoic/services/core_services.dart';

class _CleanupTestDevice extends DesktopDevice implements MediaLibrary {
  _CleanupTestDevice({this.hygieneHandler}) : super(windows: false);

  Future<HygieneReport?> Function(String root, bool deep)? hygieneHandler;
  Future<List<HygieneFileItem>?> Function(String root, int limit)? recentPhotosHandler;
  final hygieneCalls = <(String root, bool deep)>[];
  int cancelCalls = 0;

  @override
  MediaLibrary? get mediaLibrary => (hygieneHandler == null && recentPhotosHandler == null) ? null : this;

  @override
  Future<HygieneReport?> hygieneScan(String root, {bool deep = false}) async {
    hygieneCalls.add((root, deep));
    return hygieneHandler?.call(root, deep);
  }

  @override
  Future<List<HygieneFileItem>?> recentPhotos(String root, {int limit = 4}) async {
    return recentPhotosHandler?.call(root, limit);
  }

  @override
  Future<void> hygieneScanCancel() async {
    cancelCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CleanupTestServices implements CoreServices {
  _CleanupTestServices({
    required this.placesList,
    required this.scanHandler,
    this.overviewHandler,
    this.mediaScanHandler,
  });

  final List<PlaceInfo> placesList;
  final Future<CleanupReport> Function(String placeId, bool deep) scanHandler;
  Future<VerifiedDuplicateDeleteInfo> Function(
    List<DuplicateDeleteCandidateInfo> candidates,
    bool permanent,
  )? verifiedDeleteHandler;
  final Future<PlaceOverview> Function(String placeId)? overviewHandler;
  final Future<List<EntryInfo>> Function(String placeId, int limit)? mediaScanHandler;
  final TrashSupportMode trashMode = TrashSupportMode.supported;

  final scanCalls = <(String placeId, bool deep)>[];
  final verifiedDeletes = <(List<DuplicateDeleteCandidateInfo>, bool permanent)>[];
  final trashMoveCalls = <List<({String place, String path, bool folder})>>[];

  @override
  Future<List<PlaceInfo>> places() async => placesList;

  @override
  Future<String?> placeRoot(String placeId) async => '/mnt/$placeId';

  @override
  Future<PlaceOverview> overview(String placeId) =>
      overviewHandler?.call(placeId) ??
      Future.value(const PlaceOverview(
        total: 0,
        free: 0,
        kindBytes: [0, 0, 0, 0, 0, 0],
        kindCounts: [0, 0, 0, 0, 0, 0],
        downloads: 0,
        week: [0, 0, 0, 0, 0, 0, 0],
        folders: [],
        partial: false,
      ));

  @override
  Future<List<EntryInfo>> mediaScan(String placeId, {int limit = 5000}) =>
      mediaScanHandler?.call(placeId, limit) ?? Future.value(const []);

  @override
  Future<List<PlaceInfo>> servers() async => const [];

  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];


  @override
  Future<List<(String, EntryInfo)>> recentFiles() async => const [];

  @override
  Future<int> trashCount() async => 0;

  @override
  Future<TrashSupportMode> trashSupport(String placeId) async => trashMode;

  @override
  Future<TrashReportInfo> trashMove(List<({String place, String path, bool folder})> items) async {
    trashMoveCalls.add(items);
    return TrashReportInfo(
      items: [for (final i in items) (placeId: i.place, path: i.path)],
      failed: const [],
    );
  }

  @override
  Future<CleanupReport> cleanupScan(String placeId, {bool deep = false}) async {
    scanCalls.add((placeId, deep));
    return scanHandler(placeId, deep);
  }

  @override
  Future<VerifiedDuplicateDeleteInfo> cleanupDeleteVerifiedDuplicates(
    List<DuplicateDeleteCandidateInfo> candidates, {
    required bool permanent,
  }) async {
    verifiedDeletes.add((candidates, permanent));
    if (verifiedDeleteHandler != null) {
      return verifiedDeleteHandler!(candidates, permanent);
    }
    return VerifiedDuplicateDeleteInfo(
      trashedPaths: permanent ? const [] : [for (final c in candidates) c.targetPath],
      deletedPermanentlyPaths: permanent ? [for (final c in candidates) c.targetPath] : const [],
      skippedChangedPaths: const [],
      failedPaths: const [],
      trashedBytes: permanent ? 0 : candidates.fold(0, (s, c) => s + c.expectedSize),
      freedBytes: permanent ? candidates.fold(0, (s, c) => s + c.expectedSize) : 0,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    Prefs.set('trash.days', 14);
  });

  tearDown(() {
    Device.current = DesktopDevice(windows: false);
  });

  testWidgets('switching place clears previous snapshot and drops failed/stale scans', (tester) async {
    final driveACompleter = Completer<CleanupReport>();
    var firstDriveACall = true;

    final services = _CleanupTestServices(
      placesList: const [
        PlaceInfo('driveA', 'Internal', writable: true, removable: true),
        PlaceInfo('driveB', 'SD Card', writable: true, removable: true),
      ],
      scanHandler: (placeId, deep) async {
        if (placeId == 'driveA') {
          if (firstDriveACall) {
            firstDriveACall = false;
            return CleanupReport(
              const [
                [
                  EntryInfo('docs/a1.pdf', 'a1.pdf', folder: false, bytes: 4096, modifiedMs: 1000),
                  EntryInfo('docs/a2.pdf', 'a2.pdf', folder: false, bytes: 4096, modifiedMs: 2000),
                ],
              ],
              const [],
              partial: false,
              duplicateHashes: const ['deadbeef'],
            );
          }
          return driveACompleter.future;
        }
        throw StateError('SD card unavailable');
      },
    );
    Device.current = _CleanupTestDevice();
    final core = LiveCore(services);
    await core.reloadPlaces();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LiveCleanup(core: core, notice: notices.add)),
    ));
    await tester.pumpAndSettle();

    // Drive A duplicates are shown initially.
    expect(find.text('a1.pdf'), findsOneWidget);
    expect(find.text('a2.pdf'), findsOneWidget);

    // Open place picker via drive action button in ToolScaffold and switch to Drive B (which fails to scan!).
    final driveBtn = find.byWidgetPredicate((w) => w.runtimeType.toString() == 'ToolButton').at(1);
    await tester.tap(driveBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SD Card'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));

    // Stale Drive A duplicates MUST be completely gone after Drive B fails!
    expect(find.text('a1.pdf'), findsNothing);
    expect(find.text('a2.pdf'), findsNothing);
    expect(find.text(t.cleanupUnavailableTitle), findsOneWidget);

    // Now switch back to Drive A (which hangs on driveACompleter), then switch to Drive B again
    // BEFORE Drive A finishes; when Drive A resolves late, Drive A's results MUST be ignored!
    await tester.tap(driveBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Internal'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(driveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('SD Card'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));

    driveACompleter.complete(const CleanupReport(
      [
        [
          EntryInfo('docs/late1.pdf', 'late1.pdf', folder: false, bytes: 2048, modifiedMs: 1000),
          EntryInfo('docs/late2.pdf', 'late2.pdf', folder: false, bytes: 2048, modifiedMs: 2000),
        ],
      ],
      [],
      partial: false,
      duplicateHashes: ['cafebabe'],
    ));
    await tester.pumpAndSettle();

    expect(find.text('late1.pdf'), findsNothing);
    expect(find.text('late2.pdf'), findsNothing);
  });

  testWidgets('keeper badge, safe auto-select, verified delete & Trash notice', (tester) async {
    final services = _CleanupTestServices(
      placesList: const [
        PlaceInfo('driveA', 'Phone', writable: true, removable: true),
      ],
      scanHandler: (placeId, deep) async => CleanupReport(
        const [
          [
            EntryInfo('photos/keep_old.jpg', 'keep_old.jpg', folder: false, bytes: 10240, modifiedMs: 1000),
            EntryInfo('photos/dup_mid.jpg', 'dup_mid.jpg', folder: false, bytes: 10240, modifiedMs: 2000),
            EntryInfo('photos/dup_new.jpg', 'dup_new.jpg', folder: false, bytes: 10240, modifiedMs: 3000),
          ],
        ],
        const [],
        partial: false,
        duplicateHashes: const ['abcdef1234567890'],
      ),
    );
    Device.current = _CleanupTestDevice();
    final core = LiveCore(services);
    await core.reloadPlaces();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LiveCleanup(core: core, notice: notices.add)),
    ));
    await tester.pumpAndSettle();

    // Keeper row shows the explicit «Сохранить» / «Keep» badge.
    expect(find.textContaining(t.cleanupKeeperBadge), findsOneWidget);

    // 1. User manually selects the keeper first.
    await tester.tap(find.text('keep_old.jpg'));
    await tester.pumpAndSettle();

    // 2. User taps «выбрать лишние» -> keeper MUST be deselected and only dup_mid + dup_new selected!
    await tester.tap(find.text(t.cleanupSelectExtras));
    await tester.pumpAndSettle();
    expect(find.text(t.cleanupClearSelection(2)), findsOneWidget);

    // 3. Attempting to manually select the keeper while all other copies are selected is blocked!
    await tester.tap(find.text('keep_old.jpg'));
    await tester.pumpAndSettle();
    expect(notices.last, t.cleanupKeepOneCopyNotice);
    expect(find.text(t.cleanupClearSelection(2)), findsOneWidget);

    // 4. Delete selected -> must route through Rust `cleanupDeleteVerifiedDuplicates` with keeper=keep_old.jpg.
    await tester.tap(find.text(t.cleanupDeleteSize(LiveCore.size(20480))));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.commonDelete));
    await tester.pumpAndSettle();

    expect(services.verifiedDeletes.length, 1);
    final (cands, permanent) = services.verifiedDeletes.single;
    expect(permanent, isFalse);
    expect(cands.length, 2);
    expect(cands.every((c) => c.keeperPath == 'photos/keep_old.jpg'), isTrue);
    expect(cands.every((c) => c.expectedHash == 'abcdef1234567890' && c.hashKind == 'blake3'), isTrue);
    expect(cands.map((c) => c.targetPath).toSet(), {'photos/dup_mid.jpg', 'photos/dup_new.jpg'});

    // Honest Trash notice (space not yet freed until Trash is emptied!).
    expect(notices.last, t.cleanupMovedToTrashSummary(2, LiveCore.size(20480)));
  });

  testWidgets('partial banner, Quick/Deep mode toggle, and deduplicated reclaimable total', (tester) async {
    const sharedApk = HygieneFileItem(
      path: 'Download/installer.apk',
      name: 'installer.apk',
      bytes: 10 * 1024 * 1024,
      modifiedMs: 2000,
      hash: 'sha256hex',
      hashKind: 'sha256',
    );
    const keeperApk = HygieneFileItem(
      path: 'Backup/installer.apk',
      name: 'installer.apk',
      bytes: 10 * 1024 * 1024,
      modifiedMs: 1000,
      hash: 'sha256hex',
      hashKind: 'sha256',
    );

    final device = _CleanupTestDevice(
      hygieneHandler: (root, deep) async => HygieneReport(
        scanMs: 42,
        scannedCount: 500,
        reclaimableBytes: 10 * 1024 * 1024,
        duplicates: const [
          [keeperApk, sharedApk],
        ],
        largeFiles: const [],
        // Overlapping categories: Download/installer.apk is in duplicates, apks, AND oldDownloads!
        apks: const [sharedApk],
        screenshots: const [],
        oldDownloads: const [sharedApk],
        junkFiles: const [],
        gpsPhotos: const [],
        partial: !deep,
        deep: deep,
      ),
    );
    Device.current = device;
    final services = _CleanupTestServices(
      placesList: const [PlaceInfo('phone', 'Phone', writable: true, removable: true)],
      scanHandler: (_, _) async => const CleanupReport(const [], const [], partial: false),
    );
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LiveCleanup(core: core, notice: (_) {})),
    ));
    await tester.pumpAndSettle();

    // Partial banner is visible in Quick mode with «Run deep scan» CTA.
    expect(find.text(t.cleanupPartialBannerTitle), findsOneWidget);
    expect(find.text(t.cleanupRunDeepAction), findsOneWidget);

    // Reclaimable total deduplicates Download/installer.apk: 10 MiB, NOT 30 MiB!
    expect(
      find.text(t.cleanupCanFree(LiveCore.size(10 * 1024 * 1024))),
      findsOneWidget,
    );

    // Trigger Deep scan from banner CTA.
    await tester.tap(find.text(t.cleanupRunDeepAction));
    await tester.pumpAndSettle();

    expect(device.hygieneCalls.length, 2);
    expect(device.hygieneCalls[0].$2, isFalse);
    expect(device.hygieneCalls[1].$2, isTrue);
    expect(find.text(t.cleanupPartialBannerTitle), findsNothing);
  });

  test('AndroidVaultEntry carries lengthUnconfirmed cleanly', () {
    final normal = AndroidVaultEntry(name: 'doc.txt', folder: false, size: 123);
    final boundary = AndroidVaultEntry(name: 'chunk.bin', folder: false, size: 32768, lengthUnconfirmed: true);
    expect(normal.lengthUnconfirmed, isFalse);
    expect(boundary.lengthUnconfirmed, isTrue);
  });

  test('refreshHome coalesces overlapping refreshes and uses fast recentPhotos(4)', () async {
    final firstPass = Completer<PlaceOverview>();
    var overviewCalls = 0;
    var mediaScanCalls = 0;
    var recentCalls = 0;

    final device = _CleanupTestDevice(
      hygieneHandler: (_, _) async => null,
    )..recentPhotosHandler = (root, limit) async {
        recentCalls++;
        expect(limit, 4);
        return const [
          HygieneFileItem(path: 'DCIM/p1.jpg', name: 'p1.jpg', bytes: 1024, modifiedMs: 4000),
          HygieneFileItem(path: 'DCIM/p2.jpg', name: 'p2.jpg', bytes: 1024, modifiedMs: 3000),
          HygieneFileItem(path: 'DCIM/p3.jpg', name: 'p3.jpg', bytes: 1024, modifiedMs: 2000),
          HygieneFileItem(path: 'DCIM/p4.jpg', name: 'p4.jpg', bytes: 1024, modifiedMs: 1000),
        ];
      };
    Device.current = device;

    final services = _CleanupTestServices(
      placesList: const [PlaceInfo('phone', 'Phone', writable: true, removable: true)],
      scanHandler: (_, _) async => const CleanupReport(const [], const [], partial: false),
      overviewHandler: (placeId) {
        overviewCalls++;
        if (overviewCalls == 1) return firstPass.future;
        return Future.value(const PlaceOverview(
          total: 100 * (1 << 30),
          free: 70 * (1 << 30),
          kindBytes: [0, 0, 0, 0, 0, 0],
          kindCounts: [4, 0, 0, 0, 0, 0],
          downloads: 0,
          week: [0, 0, 0, 0, 0, 0, 0],
          folders: [],
          partial: false,
        ));
      },
      mediaScanHandler: (_, _) async {
        mediaScanCalls++;
        return const [];
      },
    );
    final core = LiveCore(services);
    await core.reloadPlaces();

    // Start pass #1 (blocks on firstPass), then request pass #2 while #1 is in-flight!
    final f1 = core.refreshHome();
    await Future<void>.delayed(Duration.zero);
    final f2 = core.refreshHome();

    firstPass.complete(const PlaceOverview(
      total: 100 * (1 << 30),
      free: 90 * (1 << 30),
      kindBytes: [0, 0, 0, 0, 0, 0],
      kindCounts: [1, 0, 0, 0, 0, 0],
      downloads: 0,
      week: [0, 0, 0, 0, 0, 0, 0],
      folders: [],
      partial: false,
    ));

    await Future.wait([f1, f2]);

    // Second refresh was coalesced and ran after first finished -> updated free/used (30 GiB used) won!
    expect(overviewCalls, 2);
    expect(core.deviceStorage.usedGb, closeTo(30.0, 0.1));

    // Home loaded 4 newest photos via fast native `recentPhotos(limit: 4)`, NEVER calling full `mediaScan`!
    expect(recentCalls, greaterThanOrEqualTo(1));
    expect(mediaScanCalls, 0);
    expect(core.recentPhotos.map((m) => m.file.name).toList(), ['p1.jpg', 'p2.jpg', 'p3.jpg', 'p4.jpg']);
  });
}
