// The Cleanup screen opens without work competing with its transition, and tells sizes honestly.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/tools/tools.dart';
import 'package:paranoic/services/core_services.dart';

const _gb = 1 << 30, _mb = 1 << 20;

class _Services implements CoreServices {
  int counts = 0;
  int video = 1536 * _mb;

  @override
  Future<List<PlaceInfo>> places() async => const [PlaceInfo('int', internalMemoryName, writable: true, removable: true)];
  @override
  Future<String?> placeRoot(String placeId) async => '/storage/emulated/0';
  @override
  Future<List<PlaceInfo>> servers() async => const [];
  @override
  Future<PlaceOverview> overview(String placeId) async {
    counts++;
    return PlaceOverview(
      total: 455 * _gb,
      free: 250 * _gb,
      // photo, video, audio, documents, archives, other
      kindBytes: [200 * _mb, video, 12 * _mb, _gb, 900 * _mb, 1100 * _mb],
      kindCounts: const [10, 3, 2, 8, 2, 40],
      downloads: 5,
      week: const [0, 0, 0, 0, 0, 0, 0],
      partial: false,
      folders: [('Download', 4 * _gb), ('DCIM', 118 * _mb)],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<LiveCore> open(WidgetTester tester, _Services services) async {
    final core = LiveCore(services);
    core.storageNeeded.value = false;
    await core.reloadPlaces();
    await core.refreshHome();
    services.counts = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => openTool(context, 'storage', core, (_) {}), child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    return core;
  }

  testWidgets('the recount waits for the transition, and nothing moves after it', (tester) async {
    final services = _Services();
    await open(tester, services);
    var during = 0;
    for (var ms = 0; ms < 224; ms += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      during = services.counts;
    }
    expect(during, 0, reason: 'the core counts only after the screen has opened');

    // The recount brings new numbers: they are shown at once, with no animation running after them.
    services.video = 3 * _gb;
    var frames = 0;
    for (var ms = 0; ms < 1600; ms += 16) {
      if (tester.binding.hasScheduledFrame) frames++;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(services.counts, 1);
    expect(find.text('3,0 ${t.unitGb}'), findsOneWidget);
    expect(frames, lessThan(12), reason: 'only the end of the transition and the new numbers');
  });
}
