import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/controls.dart' show AccentButton;
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/protection/android_vaults.dart';
import 'package:paranoic/features/viewers/live_viewers.dart' show LiveFile;
import 'package:paranoic/platform/vaults.dart';
import 'package:paranoic/services/app_start.dart' show secretsLocked;

AndroidVaultEntry _file(String name, {int size = 10, int modified = 0}) => AndroidVaultEntry(name: name, folder: false, size: size, modifiedMs: modified);
AndroidVaultEntry _folder(String name) => AndroidVaultEntry(name: name, folder: true, size: 0);

class _Closed implements LiveFile {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Vaults implements Vaults {
  final tree = <String, List<AndroidVaultEntry>>{
    '': [_file('b.jpg', size: 5, modified: 2), _file('a.txt', size: 9, modified: 1), _folder('Документы')],
    'Документы': [_folder('Договоры')],
    'Документы/Договоры': [_file('Аренда.bin')],
  };

  @override
  Future<AndroidVaultListing> listVaultEntries(int token, List<String> path) async =>
      AndroidVaultListing(entries: List.of(tree[path.join('/')]!), damaged: 0);

  @override
  Future<void> moveVaultEntry(int token, List<String> path, AndroidVaultEntry entry, List<String> target) async {
    final to = tree[target.join('/')]!;
    if (to.any((e) => e.name == entry.name)) throw PlatformException(code: 'already_exists');
    tree[path.join('/')]!.removeWhere((e) => e.name == entry.name);
    to.add(entry);
  }

  @override
  LiveFile vaultFile(int token, List<String> path, String name) => _Closed();
  @override
  Future<Uint8List> previewVaultFile(int token, List<String> path, String name) async => Uint8List(0);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Vaults vaults;
  final notices = <String>[];

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Prefs.set('security.vaultBioTipSeen', true);
    notices.clear();
    vaults = _Vaults();
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => vaultScreenForTest(vaults, onNotice: notices.add))),
        child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  test('sorting keeps folders first and falls back to the name', () {
    final all = [_file('b.jpg', size: 5, modified: 2), _file('A.txt', size: 9, modified: 1), _folder('z')];
    List<String> by(String sort) => [for (final e in sortVaultEntries(all, sort)) e.name];
    expect(by('name'), ['z', 'A.txt', 'b.jpg']);
    expect(by('size'), ['z', 'A.txt', 'b.jpg']);
    expect(by('date'), ['z', 'b.jpg', 'A.txt']);
    expect(by('type'), ['z', 'b.jpg', 'A.txt']);
  });

  testWidgets('search finds a file in a deep folder and opens it where it lies; back goes up, not out', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'аренд');
    await tester.pumpAndSettle();
    expect(find.text('Личное / Документы / Договоры'), findsOneWidget);
    expect(find.text('b.jpg'), findsNothing);
    await tester.tap(find.text('Аренда.bin'));
    await tester.pumpAndSettle();
    expect(find.text('Документы / Договоры'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(find.text('b.jpg'), findsOneWidget, reason: 'the root of the vault, still open');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('several files move into a subfolder together; what cannot move stays and is said', (tester) async {
    await open(tester);
    vaults.tree['Документы']!.add(_file('a.txt'));
    await tester.longPress(find.text('b.jpg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('a.txt'));
    await tester.pumpAndSettle();
    expect(find.text(t.filesSelectedCount(2)), findsOneWidget);
    await tester.tap(find.byWidgetPredicate((w) => w.runtimeType.toString() == 'ToolButton' && (w as dynamic).icon == 'move'));
    await tester.pumpAndSettle();
    expect(find.text(t.vaultAlreadyHere), findsOneWidget);
    await tester.tap(find.text('Документы').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AccentButton, t.filesMoveHere));
    await tester.pumpAndSettle();
    expect([for (final e in vaults.tree['Документы']!) e.name], containsAll(['b.jpg', 'a.txt', 'Договоры']));
    expect([for (final e in vaults.tree['']!) e.name], ['a.txt', 'Документы']);
    expect(find.text(t.vaultDonePartly(1, 2, t.secErrNameExists)), findsOneWidget);
    expect(notices, isEmpty);
  });

  testWidgets('a lock wipes the names found by a search', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'аренд');
    await tester.pumpAndSettle();
    secretsLocked.value++;
    await tester.pumpAndSettle();
    expect(find.text('Аренда.bin'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}
