// Documents made in the app: the table editor, and leaving an editor with unsaved changes.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/tools/live_markdown.dart';
import 'package:paranoic/features/viewers/sheet_editor.dart';
import 'package:paranoic/features/viewers/text_editor.dart';

Future<void> _show(WidgetTester tester, Widget Function() page) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Material(child: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page())), child: const Text('open'))))));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  test('every format offered for a new document has a writer', () {
    expect([for (final f in newTextFormats) if (LiveCore.writableOffice('a.${f.$1}')) f.$1], ['docx', 'xlsx', 'odt']);
    expect(LiveCore.writableOffice('a.ods'), isFalse);
  });

  testWidgets('a table is edited cell by cell and saved as rows', (tester) async {
    final saved = <String>[];
    await _show(tester, () => SheetEditor(name: 'a.xlsx', onNotice: (_) {},
        source: TextSource('Имя\tСумма\nхлеб\t12.5', (text) async => saved.add(text), (_) async => '')));
    await tester.tap(find.text('12.5'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '15');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'итого');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(t.editorLeaveTitle), findsOneWidget);
    await tester.tap(find.text(t.commonSave));
    await tester.pumpAndSettle();
    expect(saved, ['Имя\tСумма\nхлеб\t15\n\tитого']);
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a document can be left without saving, and stays open when saving fails', (tester) async {
    var saves = 0;
    await _show(tester, () => TextEditor(name: 'a.docx', previewInitially: false, onNotice: (_) {},
        source: TextSource('# Отчёт', (_) async { saves++; throw StateError('disk'); }, (_) async => '')));
    await tester.enterText(find.byType(TextField), '# План');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.commonSave));
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(find.byType(TextEditor), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.editorLeaveWithoutSaving));
    await tester.pumpAndSettle();
    expect(find.byType(TextEditor), findsNothing);
  });
}
