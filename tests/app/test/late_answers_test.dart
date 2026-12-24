// An answer that was on its way when everything locked: nothing of it may reach the screen, and its bytes are wiped.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/tool_page.dart' show ToolButton;
import 'package:paranoic/features/viewers/live_viewers.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart';
import 'package:paranoic/services/core_services.dart' show MediaSource, OfficeDoc;

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR4nGM4ISf3nxLMMGrAqAGjBgwXAwAG2gMfBgtJvQAAAABJRU5ErkJggg==');
const _secret = 'account 4081 7810';

/// A file from a vault whose answers come only when the test lets them.
class _SlowSecret extends LiveFile {
  _SlowSecret(this.name);
  @override
  final String name;
  @override
  String get id => 'vault:late/$name';
  final handedOut = <Uint8List>[];
  Completer<void>? hold;
  Future<Uint8List> _answer() async {
    await hold?.future;
    final bytes = Uint8List.fromList(_png);
    handedOut.add(bytes);
    return bytes;
  }

  @override
  Future<Uint8List> imagePng(int side) => _answer();
  @override
  Future<(int, Uint8List)> pdfPage(int page, int width) async => (1, await _answer());
  @override
  Future<List<int>> pdfSearch(String query) async => const [];
  @override
  Future<void> pdfClose() async {}
  @override
  Future<OfficeDoc> officeOpen() => throw UnimplementedError();
  @override
  Future<MediaSource> openMedia() => throw UnimplementedError();
}

class _SlowReader extends DesktopDevice {
  _SlowReader() : super(windows: false);
  // Made inside the test, so that the answer comes in the time the test moves.
  late final text = Completer<String?>();
  int asked = 0;
  @override
  Future<String?> recognizeImage(Uint8List imageBytes, {String languages = 'rus+eng'}) {
    asked++;
    return text.future;
  }
}

final _navigator = GlobalKey<NavigatorState>();

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _open(WidgetTester tester, Widget viewer) async {
  await tester.pumpWidget(MaterialApp(navigatorKey: _navigator, home: const Scaffold(body: Text('home'))));
  unawaited(_navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => viewer)));
  await _settle(tester);
}

Future<void> _expectNothingLeft(WidgetTester tester, _SlowSecret file) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining(_secret, findRichText: true), findsNothing, reason: 'protected text on the screen after a lock');
  }
  expect(find.text('home'), findsOneWidget);
  expect(_navigator.currentState!.canPop(), isFalse, reason: 'something opened over the locked app');
  expect(file.handedOut, isNotEmpty);
  for (final b in file.handedOut) {
    expect(b.every((x) => x == 0), isTrue, reason: 'bytes of a protected page left in memory');
  }
  await tester.pump(const Duration(seconds: 3)); // the notice has a timer
}

void main() {
  late _SlowReader reader;
  setUp(() => Device.current = reader = _SlowReader());
  tearDown(() => Device.current = DesktopDevice(windows: false));

  Future<void> startReading(WidgetTester tester) async {
    await tester.tap(find.byWidgetPredicate((w) => w is ToolButton && w.icon == 'more'));
    await _settle(tester);
    final row = find.text(t.viewerOcrPageAction);
    await tester.ensureVisible(row);
    await _settle(tester);
    await tester.tap(row);
    await _settle(tester);
  }

  testWidgets('without a lock the recognised text is shown (the test below is about the lock only)', (tester) async {
    await _open(tester, LivePdfViewer(file: _SlowSecret('a.pdf')));
    await startReading(tester);
    reader.text.complete(_secret);
    await _settle(tester);
    expect(find.textContaining(_secret, findRichText: true), findsOneWidget);
    await tester.pump(const Duration(seconds: 3)); // the notice has a timer
  });

  testWidgets('text recognised after the lock is not shown', (tester) async {
    final file = _SlowSecret('a.pdf');
    await _open(tester, LivePdfViewer(file: file));
    await startReading(tester);
    expect(reader.asked, 1);
    secretsLocked.value++;
    reader.text.complete(_secret); // while the screen is still closing
    await _expectNothingLeft(tester, file);
  });

  testWidgets('a page that comes after the lock is not given to recognition', (tester) async {
    final file = _SlowSecret('a.pdf');
    await _open(tester, LivePdfViewer(file: file));
    file.hold = Completer<void>();
    await startReading(tester);
    secretsLocked.value++;
    file.hold!.complete();
    await _expectNothingLeft(tester, file);
    expect(reader.asked, 0);
  });

  for (final (name, viewer) in [
    ('a PDF page', (LiveFile f) => LivePdfViewer(file: f)),
    ('a picture', (LiveFile f) => LivePhotoViewer(files: [f], start: 0)),
  ]) {
    testWidgets('$name that comes after the lock is wiped, not shown', (tester) async {
      final file = _SlowSecret(name == 'a picture' ? 'a.png' : 'a.pdf')..hold = Completer<void>();
      await _open(tester, viewer(file));
      secretsLocked.value++;
      file.hold!.complete();
      await _expectNothingLeft(tester, file);
    });
  }
}
