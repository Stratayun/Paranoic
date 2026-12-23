import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/files/share_sheet.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart';

class _Services implements CoreServices {
  final shared = <(String, String)>[];
  bool onDevice = true;
  @override
  Future<bool> shareFiles(List<(String placeId, String path)> files) async {
    if (!onDevice) throw StateError('no local path');
    shared.addAll(files);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Phone extends DesktopDevice {
  _Phone() : super(windows: false);
  @override
  bool get canShareFiles => true;
}

void main() {
  late _Services services;
  late List<String> notices;

  Future<void> open(WidgetTester tester, List<SharedFile> files) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox(key: ValueKey('home'))));
    showShareSheet(tester.element(find.byKey(const ValueKey('home'))), LiveCore(services), notices.add, files);
    await tester.pumpAndSettle();
  }

  setUp(() {
    services = _Services();
    notices = [];
    Device.current = _Phone();
  });

  testWidgets('one file: another app, QR, a password copy and an encrypted folder', (tester) async {
    await open(tester, [('phone', 'Docs/a.pdf')]);
    for (final title in [t.shareToApp, t.shareByQr, t.shareEncryptedCopy, t.toEncryptedFolder]) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text(t.shareToApp));
    await tester.pumpAndSettle();
    expect(services.shared, [('phone', 'Docs/a.pdf')]);
    expect(notices, isEmpty);
  });

  testWidgets('files of different places cannot go by QR at once; a file not on the phone is explained', (tester) async {
    services.onDevice = false;
    await open(tester, [('phone', 'a.jpg'), ('server', 'b.jpg')]);
    expect(find.text(t.shareByQr), findsNothing);
    expect(find.text(t.shareEncryptedCopy), findsNothing);
    await tester.tap(find.text(t.shareToApp));
    await tester.pumpAndSettle();
    expect(notices, [t.shareCopyFirst]);
  });

  testWidgets('a computer without a share sheet does not offer it', (tester) async {
    Device.current = DesktopDevice(windows: false);
    await open(tester, [('phone', 'a.jpg')]);
    expect(find.text(t.shareToApp), findsNothing);
    expect(find.text(t.shareByQr), findsOneWidget);
  });
}
