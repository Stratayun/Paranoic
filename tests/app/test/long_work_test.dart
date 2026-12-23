import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/tasks/tasks_sheet.dart';
import 'package:paranoic/features/tools/live_archives.dart';
import 'package:paranoic/services/app_start.dart' show shadeWork;
import 'package:paranoic/services/core_services.dart';

class _Services implements CoreServices {
  final packing = Completer<void>();
  var stops = 0;
  @override
  Future<List<PlaceInfo>> places() async => const [PlaceInfo('phone', 'Phone', writable: true, removable: true)];
  @override
  Future<void> archiveCreate(String placeId, String parent, String name, List<String> sources, dynamic password) => packing.future;
  @override
  Future<void> stopLongWork() async {
    stops++;
    packing.completeError(const WorkStopped());
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() {
    operations.value = const [];
    cancelJob = null;
  });

  test('the shade names the work without any file name and counts the rest', () {
    expect(shadeWork(const []), isNull);
    expect(shadeWork(const [Op(1, 'copy', 'Copy · passport.pdf', '', 1, OpState.done, jobId: 'a', plain: 'Copy')]), isNull);
    final one = shadeWork(const [
      Op(1, 'copy', 'Copy · passport.pdf', '40%', .4, OpState.running, jobId: 'a', plain: 'Copy'),
      Op(2, 'move', 'Move · secret.txt', '', 0, OpState.queued, jobId: 'b', plain: 'Move'),
    ])!;
    expect(one.title, 'Copy');
    expect(one.text, '40% · ${t.workMore(1)}');
    expect(one.progress, .4);
    expect('${one.title}${one.text}', isNot(contains('passport')));
    expect(shadeWork(const [Op(1, 'archive', 'x', '', null, OpState.running, jobId: 'a', plain: 'x')])!.progress, isNull);
  });

  test('«Stop» in the shade stops running and waiting work, not what is over', () {
    final stopped = <String>[];
    cancelJob = (id) async => stopped.add(id);
    operations.value = const [
      Op(1, 'copy', 'a', '', .4, OpState.running, jobId: 'a'),
      Op(2, 'copy', 'b', '', 0, OpState.queued, jobId: 'b'),
      Op(3, 'copy', 'c', '', 0, OpState.failed, jobId: 'c'),
    ];
    stopAllWork();
    expect(stopped, ['a', 'b']);
  });

  testWidgets('packing is listed as work, and stopping it is not shown as a failure', (tester) async {
    final services = _Services();
    final core = LiveCore(services);
    await core.reloadPlaces();
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(key: ValueKey('home')))));
    unawaited(showArchiveCreate(tester.element(find.byKey(const ValueKey('home'))), core, (_) {}, ['a.txt'], placeId: 'phone', parentPath: ''));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.commonCreate));
    await tester.pump(const Duration(milliseconds: 100));
    final work = LongWork.running.value.single;
    expect(work.title, t.workPacking);
    await LongWork.stop(work.jobId);
    await tester.pump(const Duration(milliseconds: 100));
    expect(services.stops, 1);
    expect(LongWork.running.value, isEmpty);
    expect(find.text(t.workStopped), findsOneWidget);
    expect(find.text(t.archivesCreateFailedDetail), findsNothing);
  });
}
