import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/protection/android_vaults.dart' show canonicalVaultBioKey;
import 'package:paranoic/features/protection/new_vault.dart';
import 'package:paranoic/services/app_start.dart'
    show
        ExternalOperation,
        handleAppHideForTest,
        handleAppResumeForTest,
        isHideLockSuppressed,
        resetHideLockSuppressionForTest,
        runWithoutHideLock,
        secretsLocked;
import 'package:paranoic/services/core_services.dart';

class _ServerServices extends CoreServices {
  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('own', 'Paranoic', removable: false, writable: true),
        PlaceInfo('srv1', 'Home NAS', removable: true, writable: true),
      ];

  @override
  Future<List<SavedServerInfo>> savedServers() async => const [
        SavedServerInfo(
          id: 'srv1',
          label: 'Home NAS',
          url: 'https://nas.local/webdav/',
          user: 'alice',
          connected: true,
          rememberPassword: true,
        ),
      ];

  @override
  Future<List<EntryInfo>> list(String placeId, String path) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() {
    resetHideLockSuppressionForTest();
    Prefs.reset('security.');
  });

  test('runWithoutHideLock suppresses lockOnHide only during system picker and locks on timeout or next hide', () async {
    Prefs.set('security.lockOnHide', true);
    var locks = 0;
    Future<void> countLock() async => locks++;

    // 1. Normal hide locks immediately.
    handleAppHideForTest(onLock: countLock);
    await Future<void>.delayed(Duration.zero);
    expect(locks, 1);

    // 2. Hide during system picker does NOT lock.
    final pickerDone = Completer<String>();
    final future = runWithoutHideLock(
      () => pickerDone.future,
      operation: ExternalOperation.filePicker,
      timeout: const Duration(seconds: 5),
    );
    handleAppHideForTest(onLock: countLock);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(locks, 1);

    // Picker returns; next normal hide locks again immediately.
    pickerDone.complete('picked.pdf');
    expect(await future, 'picked.pdf');
    handleAppHideForTest(onLock: countLock);
    await Future<void>.delayed(Duration.zero);
    expect(locks, 2);

    // 3. Abandoning a system picker past the safety timeout still triggers lock automatically.
    final stuckPicker = Completer<void>();
    unawaited(runWithoutHideLock(
      () => stuckPicker.future,
      operation: ExternalOperation.folderPicker,
      timeout: const Duration(milliseconds: 40),
    ));
    handleAppHideForTest(onLock: countLock);
    expect(locks, 2);
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(locks, 3);
    stuckPicker.complete();
  });

  test('overlapping ExternalOperation tokens stay isolated and invalidate on lock generation bump', () async {
    Prefs.set('security.lockOnHide', true);
    var locks = 0;
    Future<void> countLock() async => locks++;

    final pickerA = Completer<void>();
    final bioB = Completer<void>();
    final fA = runWithoutHideLock(
      () => pickerA.future,
      operation: ExternalOperation.filePicker,
      timeout: const Duration(seconds: 5),
    );
    final fB = runWithoutHideLock(
      () => bioB.future,
      operation: ExternalOperation.biometricPrompt,
      timeout: const Duration(seconds: 5),
    );
    expect(isHideLockSuppressed, isTrue);

    // Completing pickerA must NOT cancel bioB's active grant.
    pickerA.complete();
    await fA;
    expect(isHideLockSuppressed, isTrue);
    handleAppHideForTest(onLock: countLock);
    await Future<void>.delayed(Duration.zero);
    expect(locks, 0);

    // External Quick Lock advances secretsLocked generation -> bioB's older grant becomes invalid immediately.
    secretsLocked.value++;
    expect(isHideLockSuppressed, isFalse);
    handleAppHideForTest(onLock: countLock);
    await Future<void>.delayed(Duration.zero);
    expect(locks, 1);

    // Resume re-check stays consistent with no spurious extra lock after generation bump.
    handleAppResumeForTest(onLock: countLock);
    await Future<void>.delayed(Duration.zero);
    expect(locks, 1);

    bioB.complete();
    await fB;
  });

  testWidgets('newLiveVault supports connected WebDAV server place with cloud icon and encryption note', (tester) async {
    final core = LiveCore(_ServerServices());
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => unawaited(newLiveVault(context, core, (_) {}, placeId: 'srv1', path: '')),
          child: const Text('create'),
        ),
      ),
    ));
    await tester.tap(find.text('create'));
    await tester.pumpAndSettle();

    expect(find.text('Home NAS'), findsOneWidget);
    expect(find.text(t.newVaultServerNote), findsOneWidget);
  });

  test('canonicalVaultBioKey matches whether opened by internal name or explicit place+path', () async {
    final core = LiveCore(_ServerServices());
    await core.reloadPlaces();
    LiveCore.active = core;
    addTearDown(() => LiveCore.active = null);

    final byName = canonicalVaultBioKey(placeId: null, root: '', name: 'Work');
    final byPath = canonicalVaultBioKey(placeId: 'own', root: 'Хранилища/Work', name: 'Work');
    expect(byName, byPath);
    expect(canonicalVaultBioKey(placeId: 'srv1', root: 'Docs/Vault', name: 'Vault'), 'srv1\u0000Docs/Vault');
  });
}
