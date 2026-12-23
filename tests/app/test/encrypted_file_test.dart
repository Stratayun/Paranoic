// Single-file .paranoic encryption and key+password UI components: QR key card, key picker,
// password+key unlock form, and FileAction.encrypt localization.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/files/file_actions.dart' show FileAction;
import 'package:paranoic/features/protection/android_secure_controls.dart' show showAndroidPassword;
import 'package:paranoic/features/protection/key_card.dart' show KeySourcePicker, QrMatrixView;

void main() {
  test('FileAction.encrypt uses lock icon and non-empty localized title', () {
    expect(FileAction.encrypt.icon, 'lock');
    expect(FileAction.encrypt.title, t.fileEncryptAction);
    expect(FileAction.encrypt.title.isNotEmpty, isTrue);
  });

  testWidgets('QrMatrixView and KeySourcePicker render and report key text', (tester) async {
    final ctrl = TextEditingController();
    addTearDown(ctrl.dispose);
    String? latest;
    var generateTapped = false;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            QrMatrixView(
              size: 4,
              modules: const [
                true, false, true, false,
                false, true, false, true,
                true, true, false, false,
                false, false, true, true,
              ],
              dimension: 96,
            ),
            KeySourcePicker(
              controller: ctrl,
              enabled: true,
              hasValidKey: false,
              onGenerateNew: () => generateTapped = true,
              onPickFile: () {},
              onScanQr: () {},
              onChanged: (v) => latest = v,
            ),
          ]),
        ),
      ),
    ));

    expect(find.byType(QrMatrixView), findsOneWidget);
    expect(find.text(t.keyCardGenerateNew), findsOneWidget);
    expect(find.text(t.keyCardPickFile), findsOneWidget);

    await tester.tap(find.text(t.keyCardGenerateNew));
    await tester.pump();
    expect(generateTapped, isTrue);

    await tester.enterText(find.byType(TextField), 'PRNKEY1:AAAA-BBBB');
    await tester.pump();
    expect(latest, 'PRNKEY1:AAAA-BBBB');
  });

  testWidgets('showAndroidPassword with askKey requires key and passes it to authenticateWithKey', (tester) async {
    String? receivedPassword;
    String? receivedKey;

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => showAndroidPassword(
              context,
              title: 'Unlock test',
              subtitle: 'Key + password',
              setup: false,
              askKey: true,
              validateKey: (v) async => v.startsWith('PRNKEY1:'),
              authenticateWithKey: (_, password, key) async {
                receivedPassword = password;
                receivedKey = key;
              },
            ),
            child: const Text('open'),
          ),
        ),
      )),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Two text fields: key field (inside KeySourcePicker) and password field.
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));

    // Submitting without key shows required-key error and does not call authenticateWithKey.
    await tester.enterText(fields.at(1), 'secret-passphrase');
    await tester.pump();
    await tester.tap(find.text(t.fileOpen));
    await tester.pumpAndSettle();
    expect(receivedPassword, isNull);
    expect(find.text(t.keyCardRequired), findsOneWidget);

    // Submitting with an invalid key shows invalid-key error.
    await tester.enterText(fields.at(0), 'not-a-key');
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.fileOpen));
    await tester.pumpAndSettle();
    expect(receivedPassword, isNull);
    expect(find.text(t.keyCardInvalid), findsOneWidget);

    // Providing a valid key + password succeeds and forwards both.
    await tester.enterText(fields.at(0), 'PRNKEY1:VALID-KEY');
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.fileOpen));
    await tester.pumpAndSettle();
    expect(receivedPassword, 'secret-passphrase');
    expect(receivedKey, 'PRNKEY1:VALID-KEY');
  });
}
