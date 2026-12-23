// The storage gauge of Home: files that fall into a pile.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/home/storage_meter.dart';
import 'package:paranoic/features/home/storage_pile.dart';
import 'package:paranoic/features/protection/app_lock.dart' show appLocked;
import 'package:paranoic/shell/home_logo.dart' show firstScreenShown;

List<TankSlice> _slices({double video = 52, double photo = 38}) => buildTankSlices([
      UsageShare('video', video, 0xFF818CF8),
      UsageShare('photo', photo, 0xFF38BDF8),
      const UsageShare('audio', 0, 0xFFFBBF24),
      const UsageShare('documents', 9, 0xFFFB7185),
      const UsageShare('archives', 14, 0xFFC084FC),
      const UsageShare('systemAndAppData', 43, 0xFF94A3B8),
    ]);

StoragePile _pile(double width, int seed, List<TankSlice> slices) => StoragePile(math.Random(seed))
  ..slices = slices
  ..totalGb = 256
  ..size = Size(width, (width * .44).clamp(128, 148));

void _drop(StoragePile p) =>
    p.drop(title: const Rect.fromLTWH(12, 10, 88, 44), button: Rect.fromLTWH(p.size.width - 96, 10, 86, 28));

/// Seconds until the pile rests.
double _rest(StoragePile p, {double limit = 12}) {
  var t = 0.0;
  while (!p.calm && t < limit) {
    p.tick(1 / 60);
    t += 1 / 60;
  }
  return t;
}

int _weight(StoragePile p, int slice) => p.files.where((f) => f.slice == slice).fold(0, (s, f) => s + f.weight);

void main() {
  setUp(() => appLocked.value = false);
  tearDown(() {
    appLocked.value = true;
    UiPrefs.motion.value = true;
    firstScreenShown.value = false;
    Prefs.reset('home.');
  });

  test('the pile comes to rest inside the gauge on every width, also when the memory is almost full', () {
    for (final width in [296.0, 337.0, 366.0, 700.0]) {
      for (final photo in [38.0, 130.0]) {
        for (var seed = 0; seed < 6; seed++) {
          final p = _pile(width, seed, _slices(photo: photo));
          _drop(p);
          final time = _rest(p), why = 'width $width photo $photo seed $seed';
          expect(p.calm, isTrue, reason: '$why: still moving after $time s');
          expect(time, lessThan(8), reason: why);
          for (final f in p.files) {
            expect(f.at.dx, inInclusiveRange(0, width), reason: why);
            expect(f.at.dy, inInclusiveRange(f.size.height * .4, p.size.height), reason: why);
          }
        }
      }
    }
  });

  test('the area of a category follows its gigabytes and every category has a file', () {
    final p = _pile(337, 1, _slices())..pack();
    expect([for (var i = 0; i < 5; i++) _weight(p, i)], [26, 19, 5, 7, 22]);
  });

  test('deleting takes files of that category away, new data brings files', () {
    final p = _pile(337, 2, _slices());
    _drop(p);
    _rest(p);
    expect(p.sync(_slices(video: 20), 256), isTrue);
    _rest(p);
    expect(p.calm, isTrue);
    expect([for (var i = 0; i < 5; i++) _weight(p, i)], [10, 19, 5, 7, 22]);
    expect(p.sync(_slices(video: 30), 256), isFalse);
    _rest(p);
    expect(_weight(p, 0), 15);
  });

  test('a chosen category stands in one row and falls back', () {
    final p = _pile(337, 3, _slices());
    _drop(p);
    _rest(p);
    p.select(1);
    _rest(p);
    final row = p.files.where((f) => f.slice == 1);
    expect(row.every((f) => f.lined && (f.at.dy - 148 * .62).abs() < 1), isTrue);
    expect(p.files.where((f) => f.slice != 1).any((f) => f.lined), isFalse);
    p.select(-1);
    _rest(p);
    expect(p.calm, isTrue);
    expect(p.files.any((f) => f.lined), isFalse);
  });

  test('without motion the files lie in rows below the numbers', () {
    for (final width in [296.0, 337.0, 700.0]) {
      final p = _pile(width, 4, _slices(photo: 132))..pack();
      expect(p.calm, isTrue);
      for (final f in p.files) {
        expect(f.at.dy - f.size.height / 2, greaterThan(38), reason: '$width');
      }
    }
  });

  Widget gauge(List<TankSlice> slices, {bool active = true, int selected = -1, ValueChanged<int>? onPick}) => MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 337,
              height: 148,
              child: StorageTankGauge(
                  slices: slices, totalGb: 256, active: active, selected: selected, onPick: onPick),
            ),
          ),
        ),
      );
  StoragePile pileOf(WidgetTester t) => t.state<StorageTankGaugeState>(find.byType(StorageTankGauge)).pile;

  testWidgets('files fall at every visit, then the gauge stops drawing', (tester) async {
    firstScreenShown.value = true;
    await tester.pumpWidget(gauge(_slices()));
    expect(pileOf(tester).files, isEmpty);
    await tester.pumpAndSettle();
    final all = pileOf(tester).files.length;
    expect(all, greaterThan(25));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(gauge(_slices(), active: false));
    expect(pileOf(tester).files, hasLength(all));
    await tester.pumpWidget(gauge(_slices()));
    expect(pileOf(tester).files, isEmpty);
    await tester.pumpAndSettle();
    expect(pileOf(tester).files, hasLength(all));
  });

  testWidgets('what was deleted on another tab leaves the pile in front of the owner', (tester) async {
    firstScreenShown.value = true;
    await tester.pumpWidget(gauge(_slices()));
    await tester.pumpAndSettle();
    await tester.pumpWidget(gauge(_slices(), active: false));
    triggerStorageBurn();
    await tester.pumpWidget(gauge(_slices(video: 20), active: false));
    await tester.pumpWidget(gauge(_slices(video: 20)));
    for (var i = 0; i < 110; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_weight(pileOf(tester), 0), 26);
    await tester.pumpAndSettle();
    expect(_weight(pileOf(tester), 0), 10);
  });

  testWidgets('a finger stirs the pile, a tap names the category, turning motion off lays the files out', (tester) async {
    firstScreenShown.value = true;
    int? picked;
    await tester.pumpWidget(gauge(_slices(), onPick: (i) => picked = i));
    await tester.pumpAndSettle();
    final files = [...pileOf(tester).files]..sort((a, b) => (a.at.dx - 168).abs().compareTo((b.at.dx - 168).abs()));
    final at = files.first.at, before = [for (final f in files) f.at];
    await tester.tapAt(at);
    expect(picked, isNotNull);
    final finger = await tester.startGesture(at - const Offset(30, 0));
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(5, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect([for (final (i, f) in files.indexed) (f.at - before[i]).distance].reduce(math.max), greaterThan(4));
    await finger.up();
    await tester.pumpAndSettle();
    UiPrefs.motion.value = false;
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(pileOf(tester).files.every((f) => f.angle == 0), isTrue);
    await tester.pumpWidget(gauge(const []));
    expect(pileOf(tester).files, isEmpty);
  });

  testWidgets('the switch in Settings makes the gauge fully static and brings the falling back', (tester) async {
    firstScreenShown.value = true;
    Prefs.set('home.storageMotion', false);
    await tester.pumpWidget(gauge(_slices()));
    expect(pileOf(tester).files, isNotEmpty, reason: 'in place from the first frame');
    // Coming back, a finger, a chosen category, a deletion: nothing starts to move.
    await tester.pumpWidget(gauge(_slices(), active: false));
    await tester.pumpWidget(gauge(_slices()));
    await tester.dragFrom(const Offset(100, 130), const Offset(80, 0));
    await tester.pumpWidget(gauge(_slices(), selected: 1));
    expect(pileOf(tester).files.where((f) => f.slice == 1).every((f) => (f.at.dy - 148 * .62).abs() < 1), isTrue);
    triggerStorageBurn();
    await tester.pumpWidget(gauge(_slices(video: 20)));
    expect(_weight(pileOf(tester), 0), 10);
    expect(pileOf(tester).files.every((f) => f.angle == 0), isTrue);
    expect(pileOf(tester).calm, isTrue);
    expect(tester.hasRunningAnimations, isFalse);

    Prefs.set('home.storageMotion', true);
    await tester.pumpWidget(gauge(_slices(), active: false));
    await tester.pumpWidget(gauge(_slices()));
    expect(pileOf(tester).files, isEmpty);
    await tester.pumpAndSettle();
    expect(pileOf(tester).files.any((f) => f.angle != 0), isTrue);
  });
}
