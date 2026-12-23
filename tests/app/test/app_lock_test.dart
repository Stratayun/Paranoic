// The app lock: fail-closed state machine, password verification, accessibility hiding,
// DeviceKeyUnavailable retry flow, Corrupt recovery UI, and NotConfigured bypass behavior.
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoic/features/protection/app_lock.dart';
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/design/l10n.dart';

class FakeServices implements CoreServices {
  FakeServices(this.password, {this.forcedState, this.throwOnStatus});
  final String? password;
  AppLockStateInfo? forcedState;
  Object? throwOnStatus;

  AppLockStatusInfo _currentStatus() {
    if (throwOnStatus != null) throw throwOnStatus!;
    final st = forcedState ?? (password != null ? AppLockStateInfo.locked : AppLockStateInfo.notConfigured);
    return AppLockStatusInfo(state: st, set: st != AppLockStateInfo.notConfigured, retryAfterMs: 0);
  }

  @override
  Future<AppLockStatusInfo> appLockStatus() async => _currentStatus();

  @override
  Future<AppLockStatusInfo> appLockRetryOpen() async => _currentStatus();

  @override
  Future<void> appLockMarkBiometricUnlocked(String token) async {}

  @override
  Future<void> appLockVerify(Uint8List bytes) async {
    if (utf8.decode(bytes) != password) throw StateError('CoreError.wrongPassword');
  }

  @override
  int get appLockMinLength => 6;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// As in the app: the gate wraps the navigator through MaterialApp.builder.
Widget _app() => MaterialApp(
      builder: (context, child) => AppLockGate(child: child!),
      home: const Scaffold(body: Center(child: Text('secret list'))),
    );

void main() {
  testWidgets('a set password locks the app; wrong is refused, right opens', (tester) async {
    await startAppLock(FakeServices('Heron-2024'));
    expect(appLocked.value, isTrue);
    expect(appLockState.value, AppLockUiState.locked);
    await tester.pumpWidget(_app());
    expect(find.text(t.lockEnterPassword), findsOneWidget);
    // The app underneath is not offered to accessibility services while locked.
    expect(find.bySemanticsLabel('secret list'), findsNothing);

    // Keyboard focus is on the lock screen's field, not on anything of the app underneath.
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>(), isNotNull,
        reason: 'the password field does not have the keyboard focus');
    await tester.enterText(find.byType(TextField), 'wrong-one');
    await tester.tap(find.text(t.lockSignIn));
    await tester.pumpAndSettle();
    expect(find.text(t.lockWrongPassword), findsOneWidget);
    expect(appLocked.value, isTrue);

    await tester.enterText(find.byType(TextField), 'Heron-2024');
    await tester.tap(find.text(t.lockSignIn));
    await tester.pumpAndSettle();
    expect(appLocked.value, isFalse);
    expect(appLockState.value, AppLockUiState.unlocked);
    expect(find.text(t.lockEnterPassword), findsNothing);
    expect(find.text('secret list'), findsOneWidget);

    lockApp();
    await tester.pump();
    expect(appLockState.value, AppLockUiState.locked);
    expect(find.text(t.lockEnterPassword), findsOneWidget, reason: 'Quick Lock did not lock the app');
  });

  testWidgets('read error or DeviceKeyUnavailable keeps UI closed and recovers on Retry', (tester) async {
    final svc = FakeServices('Heron-2024', throwOnStatus: StateError('CoreError.deviceKey'));
    await startAppLock(svc);
    expect(appLocked.value, isTrue);
    expect(appLockState.value, AppLockUiState.deviceKeyUnavailable);
    await tester.pumpWidget(_app());
    expect(find.text(t.lockKeyUnavailableTitle), findsOneWidget);
    expect(find.bySemanticsLabel('secret list'), findsNothing);

    // Keystore recovers: Retry transitions cleanly to Locked (still closed until password entered).
    svc.throwOnStatus = null;
    await tester.tap(find.text(t.lockRetryButton));
    await tester.pumpAndSettle();
    expect(appLockState.value, AppLockUiState.locked);
    expect(appLocked.value, isTrue);
    expect(find.text(t.lockEnterPassword), findsOneWidget);
  });

  testWidgets('Corrupt lock state keeps UI closed and never auto-opens', (tester) async {
    await startAppLock(FakeServices('Heron-2024', forcedState: AppLockStateInfo.corrupt));
    expect(appLocked.value, isTrue);
    expect(appLockState.value, AppLockUiState.corrupt);
    await tester.pumpWidget(_app());
    expect(find.text(t.lockCorruptTitle), findsOneWidget);
    expect(find.bySemanticsLabel('secret list'), findsNothing);
  });

  testWidgets('missing hardware binding key refuses login with a clear message', (tester) async {
    await startAppLock(_DeviceKeyMissingServices());
    expect(appLocked.value, isTrue);
    await tester.pumpWidget(_app());
    await tester.enterText(find.byType(TextField), 'Heron-2024');
    await tester.tap(find.text(t.lockSignIn));
    await tester.pumpAndSettle();
    expect(find.text(t.lockDeviceKeyUnavailable), findsOneWidget);
    expect(appLocked.value, isTrue);
  });

  testWidgets('without a password nothing locks the app', (tester) async {
    await startAppLock(FakeServices(null));
    expect(appLocked.value, isFalse);
    expect(appLockState.value, AppLockUiState.notConfigured);
    lockApp();
    await tester.pumpWidget(_app());
    expect(find.text(t.lockEnterPassword), findsNothing);
    expect(find.text('secret list'), findsOneWidget);
  });
}

class _DeviceKeyMissingServices extends FakeServices {
  _DeviceKeyMissingServices() : super('Heron-2024');
  @override
  Future<void> appLockVerify(Uint8List bytes) async => throw StateError('CoreError.deviceKey');
}
