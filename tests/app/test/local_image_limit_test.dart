// A huge file named as a picture is never read into memory: the gallery used to close the app on it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/services/local_image.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('pfm-image'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Object?> show(WidgetTester tester, String path) async {
    Object? error;
    var shown = false;
    await tester.runAsync(() async {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Image(
          image: localFileImageProvider(path, maxSide: 320)!,
          frameBuilder: (_, child, frame, _) { shown |= frame != null; return child; },
          errorBuilder: (_, e, _) { error = e; return const Text('icon'); },
        ),
      ));
      for (var i = 0; i < 100 && !shown && error == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    expect(shown || error != null, isTrue);
    return error;
  }

  testWidgets('a file over the limit shows the icon at once', (tester) async {
    // Sparse: takes no disk space.
    final huge = File('${dir.path}/huge.jpg')..createSync();
    huge.openSync(mode: FileMode.write)
      ..truncateSync(7 << 30)
      ..closeSync();
    final before = ProcessInfo.currentRss;
    expect(await show(tester, huge.path), LocalImageError.limit);
    expect('${LocalImageError.limit}'.split('.').last, 'limit', reason: 'the viewer picks its words by this name');
    expect(ProcessInfo.currentRss - before, lessThan(256 << 20));
  });

  testWidgets('an ordinary picture still opens', (tester) async {
    final png = File('${dir.path}/dot.png')
      ..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));
    expect(await show(tester, png.path), isNull);
  });
}
