// Heavy vault KDF parameters: memory/time estimation and explicit confirmation sheet.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/protection/android_vaults.dart' show confirmVaultCost;
import 'package:paranoic/platform/secure_models.dart';

void main() {
  test('AndroidVaultCost computes MiB and honest seconds range', () {
    const desktop = AndroidVaultCost(memoryKib: 256 * 1024, iterations: 3, lanes: 1, headerHash: 'abc');
    expect(desktop.memoryMb, 256);
    expect(desktop.estimatedSecondsRange(), (2, 5));

    const heavy = AndroidVaultCost(memoryKib: 512 * 1024, iterations: 5, lanes: 2, headerHash: 'def');
    expect(heavy.memoryMb, 512);
    final (low, high) = heavy.estimatedSecondsRange();
    expect(low, greaterThanOrEqualTo(6));
    expect(high, greaterThan(low));
  });

  testWidgets('confirmVaultCost shows memory and time and respects Cancel / Open', (tester) async {
    const cost = AndroidVaultCost(memoryKib: 256 * 1024, iterations: 3, lanes: 1, headerHash: 'deadbeef');
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => result = await confirmVaultCost(context, cost),
            child: const Text('ask'),
          ),
        ),
      )),
    ));

    // Cancel returns false.
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(find.text(t.vaultHeavyCostTitle), findsOneWidget);
    expect(find.textContaining('256'), findsOneWidget);
    await tester.tap(find.text(t.commonCancel));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    // Open returns true.
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.fileOpen));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
