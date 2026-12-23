// Regression tests for the text editor (IME learning disabled in protected editor)
// and #8 (sanitized post-unlock notice when Quick Lock discards unsaved edits).
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/tool_page.dart' show ToolButton;
import 'package:paranoic/features/protection/app_lock.dart';
import 'package:paranoic/features/viewers/text_editor.dart';
import 'package:paranoic/services/app_start.dart' show secretsLocked;

void main() {
  testWidgets('protected TextEditor disables IME learning, suggestions, and autocorrect on all fields',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: TextEditor(
        name: 'secrets.txt',
        text: 'top secret line',
        protected: true,
        onNotice: (_) {},
      ),
    ));

    // Main text field must disable keyboard learning, suggestions, and autocorrect.
    final mainField = tester.widget<TextField>(find.byType(TextField).first);
    expect(mainField.enableIMEPersonalizedLearning, isFalse);
    expect(mainField.enableSuggestions, isFalse);
    expect(mainField.autocorrect, isFalse);

    // Open Find/Replace bar and verify both fields also disable keyboard learning.
    await tester.tap(find.byWidgetPredicate((w) => w is ToolButton && w.icon == 'search'));
    await tester.pumpAndSettle();

    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.length, greaterThanOrEqualTo(3));
    for (final f in fields) {
      expect(f.enableIMEPersonalizedLearning, isFalse);
      expect(f.enableSuggestions, isFalse);
      expect(f.autocorrect, isFalse);
    }
  });

  testWidgets('unprotected TextEditor keeps normal keyboard behavior', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: TextEditor(
        name: 'notes.txt',
        text: 'hello',
        protected: false,
        onNotice: (_) {},
      ),
    ));

    final mainField = tester.widget<TextField>(find.byType(TextField).first);
    expect(mainField.enableIMEPersonalizedLearning, isTrue);
    expect(mainField.enableSuggestions, isTrue);
    expect(mainField.autocorrect, isTrue);
  });

  testWidgets('Quick Lock with unsaved edits shows sanitized notice once unlocked', (tester) async {
    // Ensure app lock is unlocked/not configured so post-lock flush displays immediately after editor closes.
    appLockState.value = AppLockUiState.notConfigured;
    appLocked.value = false;

    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => ToastHost(child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => TextEditor(
                  name: 'secret.txt',
                  text: 'initial',
                  protected: true,
                  onNotice: (_) {},
                ),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Make an unsaved edit.
    await tester.enterText(find.byType(TextField), 'modified secret');
    await tester.pump();

    // Trigger Quick Lock.
    secretsLocked.value++;
    await tester.pump();
    // Wait for route pop animation (300ms) while the 2600ms toast is still visible.
    await tester.pump(const Duration(milliseconds: 500));

    // Editor closed and sanitized notice appeared (no filename or text).
    expect(find.text(t.editorDiscardedOnLock), findsOneWidget);
    expect(find.textContaining('secret.txt'), findsNothing);
    expect(find.textContaining('modified secret'), findsNothing);

    // Let toast timer finish cleanly.
    await tester.pump(const Duration(seconds: 3));
  });
}
