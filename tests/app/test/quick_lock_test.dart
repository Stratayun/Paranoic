// Quick Lock in the interface: protected pictures leave Flutter's image cache,
// decoded buffers are wiped, and secret screens close — with a sheet or dialog on top as well.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/services/app_start.dart';
import 'package:paranoic/services/core_services.dart' show MediaSource, OfficeDoc;
import 'package:paranoic/features/viewers/live_viewers.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR4nGM4ISf3nxLMMGrAqAGjBgwXAwAG2gMfBgtJvQAAAABJRU5ErkJggg==');

/// A picture from a vault or the safe (anything but a PlaceFile counts as protected).
class SecretPicture extends LiveFile {
  SecretPicture(this.name);
  @override
  final String name;
  @override
  String get id => 'vault:test/$name';
  final handedOut = <Uint8List>[];
  @override
  Future<Uint8List> imagePng(int side) async {
    final bytes = Uint8List.fromList(_png);
    handedOut.add(bytes);
    return bytes;
  }
  @override
  Future<(int, Uint8List)> pdfPage(int page, int width) => throw UnimplementedError();
  @override
  Future<List<int>> pdfSearch(String query) => throw UnimplementedError();
  @override
  Future<void> pdfClose() async {}
  @override
  Future<OfficeDoc> officeOpen() => throw UnimplementedError();
  @override
  Future<MediaSource> openMedia() => throw UnimplementedError();
}

final _navigator = GlobalKey<NavigatorState>();

Future<void> _openViewer(WidgetTester tester, SecretPicture file) async {
  await tester.pumpWidget(MaterialApp(navigatorKey: _navigator, home: const Scaffold(body: Text('home'))));
  _navigator.currentState!.push(livePhotoRoute(LivePhotoViewer(files: [file], start: 0)));
  // Let the picture load and decode (real codecs need real async time).
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

int _cached() => PaintingBinding.instance.imageCache.currentSize + PaintingBinding.instance.imageCache.liveImageCount;

void main() {
  setUp(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('evictProtectedImages removes registered pictures, keeps others', (tester) async {
    final secret = MemoryImage(Uint8List.fromList(_png));
    final plain = MemoryImage(Uint8List.fromList(_png)..[_png.length - 5] = _png[_png.length - 5]);
    await tester.runAsync(() async {
      final element = tester.binding.rootElement!;
      await precacheImage(secret, element);
      await precacheImage(plain, element);
    });
    registerProtectedImage(secret);
    final cache = PaintingBinding.instance.imageCache;
    expect(cache.containsKey(secret), isTrue);
    evictProtectedImages();
    expect(cache.containsKey(secret), isFalse, reason: 'protected picture still decoded after lock');
    expect(cache.containsKey(plain), isTrue, reason: 'ordinary pictures need not be dropped');
  });

  testWidgets('lock closes the protected photo viewer, wipes buffers and the image cache', (tester) async {
    final file = SecretPicture('passport.png');
    await _openViewer(tester, file);
    expect(find.byType(LivePhotoViewer), findsOneWidget);
    expect(file.handedOut, isNotEmpty, reason: 'the viewer never asked for the picture');
    expect(_cached(), greaterThan(0), reason: 'the picture never reached the image cache, the test proves nothing');

    secretsLocked.value++;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(LivePhotoViewer), findsNothing);
    expect(find.text('home'), findsOneWidget);
    for (final b in file.handedOut) {
      expect(b.every((x) => x == 0), isTrue, reason: 'decoded picture bytes left in memory');
    }
    expect(_cached(), 0, reason: 'protected picture left in the image cache');
  });

  testWidgets('a picture arriving after the lock is wiped, not shown', (tester) async {
    final file = SecretPicture('late.png');
    await tester.pumpWidget(MaterialApp(navigatorKey: _navigator, home: const Scaffold(body: Text('home'))));
    _navigator.currentState!.push(livePhotoRoute(LivePhotoViewer(files: [file], start: 0)));
    await tester.pump();
    secretsLocked.value++;
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LivePhotoViewer), findsNothing);
    for (final b in file.handedOut) {
      expect(b.every((x) => x == 0), isTrue);
    }
    expect(_cached(), 0);
  });

  testWidgets('lock closes the viewer even with a sheet open on top of it', (tester) async {
    final file = SecretPicture('id-card.png');
    await _openViewer(tester, file);
    showModalBottomSheet<void>(context: _navigator.currentContext!, builder: (_) => const Text('details: id-card.png'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('details: id-card.png'), findsOneWidget);

    secretsLocked.value++;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('details: id-card.png'), findsNothing, reason: 'the sheet with the file name stayed open');
    for (final b in file.handedOut) {
      expect(b.every((x) => x == 0), isTrue);
    }
    expect(_cached(), 0);
    // The viewer itself is blank (black) from here on; what is checked below is that it also leaves.
    expect(find.byType(LivePhotoViewer), findsNothing, reason: 'the viewer stayed open under the sheet');
  });

  testWidgets('with a sheet on top, the lock still wipes the picture and blanks the viewer', (tester) async {
    final file = SecretPicture('id-card2.png');
    await _openViewer(tester, file);
    showModalBottomSheet<void>(context: _navigator.currentContext!, builder: (_) => const Text('details'));
    await tester.pump(const Duration(seconds: 1));
    secretsLocked.value++;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    for (final b in file.handedOut) {
      expect(b.every((x) => x == 0), isTrue);
    }
    expect(_cached(), 0);
    expect(find.byType(Image), findsNothing, reason: 'a picture is still on screen');
    expect(find.byType(PageView), findsNothing);
  });

  testWidgets('lock closes the viewer under a sheet and a dialog on top of it, and nothing below', (tester) async {
    final file = SecretPicture('stack.png');
    await _openViewer(tester, file);
    showModalBottomSheet<void>(context: _navigator.currentContext!, builder: (_) => const Text('sheet'));
    await tester.pump(const Duration(seconds: 1));
    showDialog<void>(context: _navigator.currentContext!, builder: (_) => const AlertDialog(content: Text('dialog')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('dialog'), findsOneWidget);

    secretsLocked.value++;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('dialog'), findsNothing);
    expect(find.text('sheet'), findsNothing);
    expect(find.byType(LivePhotoViewer), findsNothing);
    expect(find.text('home'), findsOneWidget, reason: 'the lock must not close screens below the viewer');
  });
}
