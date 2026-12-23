// Regression tests for interface fixes (LiveCore listing race & setTrashCount).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/protection/app_lock.dart';
import 'package:paranoic/services/app_start.dart';
import 'package:paranoic/services/core_services.dart';

class _FakeCoreServices implements CoreServices {
  _FakeCoreServices({this.listHandler});

  Future<List<EntryInfo>> Function(String placeId, String path)? listHandler;

  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('app', 'Paranoic', writable: true, removable: false),
      ];

  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];

  @override
  Future<String?> placeRoot(String placeId) async => '/tmp/$placeId';

  @override
  Future<List<EntryInfo>> list(String placeId, String path) =>
      listHandler?.call(placeId, path) ?? Future.value(const []);

  @override
  Stream<List<JobInfo>?> events() => const Stream.empty();

  @override
  Future<List<JobInfo>> jobs() async => const [];

  @override
  Future<TrashStatsInfo> trashStats() async => const TrashStatsInfo(
        catalogState: TrashCatalogStateInfo.ready,
        readyCount: 0,
        pendingCount: 0,
        orphanedCount: 0,
        unavailableCount: 0,
        totalBytes: 0,
        clockJumpPaused: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() {
    Prefs.reset('files.');
    appLockState.value = AppLockUiState.notConfigured;
  });

  testWidgets('AppLockGate bypass renders StartFailure even while appLockState is checking', (tester) async {
    appLockState.value = AppLockUiState.checking;
    await tester.pumpWidget(
      const MaterialApp(
        home: AppLockGate(
          bypass: true,
          child: Scaffold(body: Text('CORE_START_FAILURE_SCREEN')),
        ),
      ),
    );
    expect(find.text('CORE_START_FAILURE_SCREEN'), findsOneWidget);
  });

  test('withSensitiveScreen increments and restores sensitiveScreenCount even on error', () async {
    expect(sensitiveScreenCount.value, 0);
    await withSensitiveScreen(() async {
      expect(sensitiveScreenCount.value, 1);
    });
    expect(sensitiveScreenCount.value, 0);

    await expectLater(
      withSensitiveScreen<void>(() async {
        expect(sensitiveScreenCount.value, 1);
        throw StateError('boom');
      }),
      throwsStateError,
    );
    expect(sensitiveScreenCount.value, 0);
  });

  test('LiveCore invalidateListings discards stale in-flight completions and setTrashCount notifies', () async {
    final first = Completer<List<EntryInfo>>();
    final second = Completer<List<EntryInfo>>();
    var call = 0;
    final services = _FakeCoreServices(listHandler: (_, __) {
      call++;
      return call == 1 ? first.future : second.future;
    });
    final core = LiveCore(services);
    await core.reloadPlaces();

    // Start first listing request.
    expect(core.entries('app', ''), isEmpty);
    expect(call, 1);

    // Invalidate while first request is still in flight and start second request.
    core.invalidateListings();
    expect(core.entries('app', ''), isEmpty);
    expect(call, 2);

    // Complete second (newer) first, then complete first (stale).
    second.complete(const [EntryInfo('new.txt', 'new.txt', folder: false, bytes: 10)]);
    await Future<void>.delayed(Duration.zero);
    first.complete(const [EntryInfo('stale.txt', 'stale.txt', folder: false, bytes: 5)]);
    await Future<void>.delayed(Duration.zero);

    final result = core.entries('app', '');
    expect(result.map((e) => e.name).toList(), ['new.txt']);

    // setTrashCount notifies listeners when value changes.
    var notified = 0;
    core.changes.addListener(() => notified++);
    core.setTrashCount(7);
    expect(core.trashCount, 7);
    expect(notified, 1);
    core.setTrashCount(7);
    expect(notified, 1);
  });
}
