import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/settings/default_apps.dart';
import 'package:paranoic/features/viewers/open_file.dart' show opensInside;
import 'package:paranoic/platform/device.dart';

class _Apps implements DefaultApps {
  final owners = <String, DefaultOwner>{'docx': (own: false, other: 'Office')};
  final asked = <String>[], pages = <String>[];

  @override
  Future<Map<String, DefaultOwner>> defaultOwners(List<String> formats) async =>
      {for (final f in formats) f: owners[f] ?? (own: false, other: null)};
  @override
  Future<bool> chooseDefault(String format) async {
    asked.add(format);
    owners[format] = (own: true, other: null);
    return true;
  }

  @override
  Future<void> openDefaultOwnerSettings(String format) async => pages.add(format);
  @override
  Future<void> clearOwnDefaults() async => owners.removeWhere((_, o) => o.own);
}

void main() {
  test('every offered format opens inside the app', () {
    expect([for (final (_, formats) in defaultFormats) ...formats.where((f) => !opensInside(f))], isEmpty);
  });

  testWidgets('a free format brings up the system choice, a taken one leads to its app, own ones can be given back', (tester) async {
    final apps = _Apps(), notices = <String>[];
    tester.view.physicalSize = const Size(900, 4200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DefaultAppsCard(apps: apps, notice: notices.add)))));
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    expect(find.text(t.defaultsClear), findsNothing);

    await tester.tap(find.text('PDF').last);
    await tester.pumpAndSettle();
    expect(apps.asked, ['pdf']);
    expect(find.text(t.defaultsOwn), findsOneWidget);

    await tester.tap(find.text('Office'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.defaultsOpenPage('Office')));
    await tester.pumpAndSettle();
    expect(apps.asked, ['pdf']);
    expect(apps.pages, ['docx']);

    await tester.tap(find.text(t.defaultsClear));
    await tester.pumpAndSettle();
    expect(notices, [t.defaultsCleared]);
    expect(find.text(t.defaultsOwn), findsNothing);
  });
}
