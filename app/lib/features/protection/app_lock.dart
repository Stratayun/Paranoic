import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/aurora.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/services/app_start.dart' show flushDiscardedEditsNoticeIfUnlocked;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/design/l10n.dart';

/// The app lock: a password (and, if the owner turns it on, a fingerprint) to enter the app.
/// It closes the app's screen; it does not encrypt files — encrypted folders do. The screens say so.

/// Explicit UI state of the app lock.
/// Starts in [checking] so the underlying UI is NEVER exposed before the core confirms [notConfigured].
enum AppLockUiState {
  checking,
  notConfigured,
  locked,
  unlocked,
  deviceKeyUnavailable,
  corrupt,
}

/// Authoritative fail-closed lock state notifier.
final appLockState = ValueNotifier<AppLockUiState>(AppLockUiState.checking);

/// True whenever the lock gate MUST cover the app (`checking`, `locked`, `deviceKeyUnavailable`, `corrupt`).
final appLocked = ValueNotifier<bool>(true);

CoreServices? _services;

bool _isBlocking(AppLockUiState state) =>
    state != AppLockUiState.notConfigured && state != AppLockUiState.unlocked;

void _setLockState(AppLockUiState next) {
  appLockState.value = next;
  appLocked.value = _isBlocking(next);
}

AppLockUiState _mapStatus(AppLockStatusInfo status) => switch (status.state) {
      AppLockStateInfo.notConfigured => AppLockUiState.notConfigured,
      AppLockStateInfo.locked => AppLockUiState.locked,
      AppLockStateInfo.unlocked => AppLockUiState.unlocked,
      AppLockStateInfo.deviceKeyUnavailable => AppLockUiState.deviceKeyUnavailable,
      AppLockStateInfo.corrupt => AppLockUiState.corrupt,
    };

AppLockUiState _classifyReadFailure(Object error) {
  final text = error.toString();
  if (text.contains('damaged')) return AppLockUiState.corrupt;
  return AppLockUiState.deviceKeyUnavailable;
}

/// Whether an app password is set (or in an unreadable/corrupt error state — false ONLY when confirmed [notConfigured]).
bool get appLockSet => appLockState.value != AppLockUiState.notConfigured;

/// Reads the lock state once the core is up; starts closed in [checking] and fails closed on ANY error.
Future<void> startAppLock(CoreServices services) async {
  _services = services;
  _setLockState(AppLockUiState.checking);
  try {
    final status = await services.appLockStatus();
    final mapped = _mapStatus(status);
    // On fresh boot, any configured password always starts locked.
    _setLockState(mapped == AppLockUiState.unlocked ? AppLockUiState.locked : mapped);
  } catch (error) {
    // NEVER fall back to NotConfigured on read/Keystore failure.
    _setLockState(_classifyReadFailure(error));
  }
}

/// Re-attempts opening `state/app-lock.bin` after a temporary Keystore outage.
Future<void> retryAppLockOpen() async {
  final services = _services;
  if (services == null) return;
  _setLockState(AppLockUiState.checking);
  try {
    final status = await services.appLockRetryOpen();
    final mapped = _mapStatus(status);
    _setLockState(mapped == AppLockUiState.unlocked ? AppLockUiState.locked : mapped);
  } catch (error) {
    _setLockState(_classifyReadFailure(error));
  }
}

/// Quick Lock, auto-lock and hiding the app put the lock screen up whenever a password is set.
/// Never weakens [deviceKeyUnavailable], [corrupt], or [checking].
void lockApp() {
  if (appLockState.value == AppLockUiState.unlocked) {
    _setLockState(AppLockUiState.locked);
  }
}

/// Runs [action] now, or right after the next unlock if the lock screen is up.
void runWhenUnlocked(void Function() action) {
  if (!appLocked.value) return action();
  late final void Function() wait;
  wait = () {
    if (appLocked.value) return;
    appLocked.removeListener(wait);
    action();
  };
  appLocked.addListener(wait);
}

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

String _reason(Object error) {
  final text = error.toString();
  if (text.contains('wrongPassword')) return t.lockWrongPassword;
  if (text.contains('rateLimited')) return t.lockTooManyAttempts;
  if (text.contains('weakPassword')) return t.lockPasswordTooShort;
  if (text.contains('damaged')) return t.lockRecordDamaged;
  if (text.contains('deviceKey')) return t.lockDeviceKeyUnavailable;
  return t.lockCheckFailed;
}

/// Covers [child] with the lock screen while locked (or checking / error); the app underneath keeps its
/// place and is hidden from accessibility services meanwhile.
class AppLockGate extends StatelessWidget {
  const AppLockGate({super.key, required this.child, this.bypass = false});
  final Widget child;
  final bool bypass;

  @override
  Widget build(BuildContext context) {
    if (bypass) return child;
    return ValueListenableBuilder<AppLockUiState>(
      valueListenable: appLockState,
      builder: (context, state, _) {
        final blocking = _isBlocking(state);
        return Stack(fit: StackFit.expand, children: [
          // While blocking the app underneath takes no touch, no keyboard focus and is hidden from accessibility.
          ExcludeSemantics(excluding: blocking, child: ExcludeFocus(excluding: blocking, child: IgnorePointer(ignoring: blocking, child: child))),
          // Above the app's navigator (it also covers open sheets), so the lock screen brings its own overlay
          // and localizations for the text field's cursor and selection.
          if (blocking)
            Localizations(
              locale: appLocale(),
              delegates: appLocalizationDelegates,
              child: FocusScope(autofocus: true, child: Overlay(initialEntries: [OverlayEntry(builder: (_) => const _LockScreen())])),
            ),
        ]);
      },
    );
  }
}

class _LockScreen extends StatefulWidget {
  const _LockScreen();

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  final _password = TextEditingController();
  bool _shown = false;
  bool _busy = false;
  String? _error;
  bool _autoBioTriggered = false;

  @override
  void initState() {
    super.initState();
    appLockState.addListener(_onStateChanged);
    _maybeAutoBiometrics();
  }

  void _onStateChanged() {
    if (!mounted) return;
    _maybeAutoBiometrics();
    setState(() {});
  }

  void _maybeAutoBiometrics() {
    if (!_autoBioTriggered && appLockState.value == AppLockUiState.locked && Prefs.get<bool>('security.biometrics')) {
      _autoBioTriggered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_fingerprint());
      });
    }
  }

  @override
  void dispose() {
    appLockState.removeListener(_onStateChanged);
    _password.clear();
    _password.dispose();
    super.dispose();
  }

  void _open() {
    _password.clear();
    Haptics.success();
    _setLockState(AppLockUiState.unlocked);
    WidgetsBinding.instance.addPostFrameCallback((_) => flushDiscardedEditsNoticeIfUnlocked());
  }

  Future<void> _enter() async {
    final services = _services;
    if (services == null || _busy || _password.text.isEmpty || appLockState.value != AppLockUiState.locked) return;
    setState(() { _busy = true; _error = null; });
    final bytes = _bytes(_password.text);
    try {
      await services.appLockVerify(bytes);
      _open();
    } catch (error) {
      Haptics.error();
      var reason = _reason(error);
      if (error.toString().contains('rateLimited') || error.toString().contains('wrongPassword')) {
        final wait = await services.appLockStatus().then((s) => s.retryAfterMs, onError: (_) => 0);
        if (wait > 0) reason = t.lockWaitSeconds(reason, (wait / 1000).ceil());
      }
      if (mounted) setState(() => _error = reason);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fingerprint() async {
    if (_busy || appLockState.value != AppLockUiState.locked) return;
    final services = _services;
    if (services == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await Device.current.fingerprint?.confirmUnlock();
      if (!mounted) return;
      if (token != null && token.isNotEmpty) {
        try {
          await services.appLockMarkBiometricUnlocked(token);
          _open();
        } catch (error) {
          if (mounted) setState(() => _error = _reason(error));
        }
      } else {
        setState(() => _error = t.lockFingerprintNotConfirmedUsePassword);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retry() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await retryAppLockOpen();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildBody(AppLockUiState state) {
    switch (state) {
      case AppLockUiState.checking:
        return Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Text('Paranoic', style: ts(24, weight: FontWeight.w700)),
          const SizedBox(height: 14),
          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4)),
          const SizedBox(height: 12),
          Text(t.lockCheckingState, textAlign: TextAlign.center, style: ts(13, color: Palette.faint)),
        ]);
      case AppLockUiState.deviceKeyUnavailable:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Paranoic', style: ts(24, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(t.lockKeyUnavailableTitle, style: ts(14, weight: FontWeight.w600, color: Palette.sand)),
          const SizedBox(height: 8),
          Text(t.lockKeyUnavailableBody, style: ts(12.5, color: Palette.faint, height: 1.4)),
          const SizedBox(height: 16),
          AccentButton(label: _busy ? t.lockChecking : t.lockRetryButton, icon: 'refresh', onTap: _retry),
        ]);
      case AppLockUiState.corrupt:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Paranoic', style: ts(24, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(t.lockCorruptTitle, style: ts(14, weight: FontWeight.w600, color: Palette.red)),
          const SizedBox(height: 8),
          Text(t.lockCorruptBody, style: ts(12.5, color: Palette.faint, height: 1.4)),
          const SizedBox(height: 16),
          GhostButton(label: _busy ? t.lockChecking : t.lockRetryButton, icon: 'refresh', onTap: _retry),
        ]);
      case AppLockUiState.locked:
      case AppLockUiState.unlocked:
      case AppLockUiState.notConfigured:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Paranoic', style: ts(24, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(t.lockEnterPassword, style: ts(13, color: Palette.faint)),
          const SizedBox(height: 16),
          Glass2(depth: 1, radius: 16, padding: const EdgeInsets.only(left: 14, right: 4), child: Row(children: [
            Expanded(child: TextField(
              controller: _password,
              obscureText: !_shown,
              autofocus: !Prefs.get<bool>('security.biometrics'),
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              style: ts(15),
              cursorColor: Palette.accent,
              decoration: InputDecoration(border: InputBorder.none, hintText: t.commonPassword),
              onSubmitted: (_) => _enter(),
            )),
            Pressable(onTap: () => setState(() => _shown = !_shown), child: Padding(padding: const EdgeInsets.all(8),
                child: PeekEye(open: _shown, color: Palette.text, size: 26))),
          ])),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: ts(12.5, color: Palette.sand))),
          const SizedBox(height: 14),
          AccentButton(label: _busy ? t.lockChecking : t.lockSignIn, icon: 'lock', onTap: _enter),
          if (Prefs.get<bool>('security.biometrics')) ...[
            const SizedBox(height: 8),
            GhostButton(label: t.lockByFingerprint, icon: 'key', onTap: _fingerprint),
          ],
          const SizedBox(height: 14),
          Text(t.lockHonestNote,
              textAlign: TextAlign.center, style: ts(11.5, color: Palette.faint)),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) => Material(
        color: Palette.background,
        child: Stack(children: [
          const Positioned.fill(child: AuroraBackdrop()),
          SafeArea(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Glass2(radius: 28, padding: const EdgeInsets.all(20), child: _buildBody(appLockState.value)),
          )))),
        ]),
      );
}

/// Settings → Security: the app password and the fingerprint option.
class AppLockSettings extends StatefulWidget {
  const AppLockSettings({super.key, required this.notice});
  final void Function(String) notice;

  @override
  State<AppLockSettings> createState() => _AppLockSettingsState();
}

class _AppLockSettingsState extends State<AppLockSettings> {
  Future<bool> _change({required bool remove}) async {
    final services = _services;
    if (services == null) return false;
    final hasPassword = appLockSet;
    final result = await _askPasswords(context, current: hasPassword, fresh: !remove, minLength: services.appLockMinLength);
    if (result == null) return false;
    final (current, fresh) = result;
    try {
      if (remove) {
        await services.appLockRemove(current);
        _setLockState(AppLockUiState.notConfigured);
        Prefs.set('security.biometrics', false);
        widget.notice(t.lockPasswordRemoved);
      } else {
        await services.appLockSet(current, fresh!);
        _setLockState(AppLockUiState.unlocked);
        widget.notice(t.lockPasswordSet);
      }
      Haptics.success();
      return true;
    } catch (error) {
      Haptics.error();
      widget.notice(_reason(error));
      return false;
    } finally {
      current.fillRange(0, current.length, 0);
      fresh?.fillRange(0, fresh.length, 0);
      if (mounted) setState(() {});
    }
  }

  Future<void> _toggleFingerprint(bool next) async {
    if (!next) return Prefs.set('security.biometrics', false);
    final services = _services;
    if (services == null) return widget.notice(t.lockSetPasswordFirst);
    final fingerprint = Device.current.fingerprint;
    final status = await fingerprint?.status() ?? FingerprintStatus.unsupported;
    if (fingerprint == null || status != FingerprintStatus.available) {
      return widget.notice(status == FingerprintStatus.notEnrolled
          ? t.lockNoFingerprintEnrolled
          : t.lockFingerprintUnavailable);
    }
    if (!mounted) return;
    if (!appLockSet) {
      // No app password yet: guide directly into setting one, then chain straight into fingerprint confirmation.
      final created = await _change(remove: false);
      if (!created || !mounted || !appLockSet) return;
    } else {
      // Turning it on needs the password first, so a passer-by with the phone unlocked cannot do it.
      final result = await _askPasswords(context, current: true, fresh: false, minLength: services.appLockMinLength);
      if (result == null) return;
      final (current, _) = result;
      try {
        await services.appLockVerify(current);
      } catch (error) {
        return widget.notice(_reason(error));
      } finally {
        current.fillRange(0, current.length, 0);
      }
    }
    if (await fingerprint.confirm(enabling: true)) {
      if (!mounted) return;
      Prefs.set('security.biometrics', true);
      widget.notice(t.lockFingerprintOn);
    } else if (mounted) {
      widget.notice(t.lockFingerprintNotConfirmed);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Prefs.values,
        builder: (context, _, _) {
          final fingerprint = Prefs.get<bool>('security.biometrics');
          final isSet = appLockSet;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t.lockAppPassword, style: ts(14, weight: FontWeight.w500)),
            Text(isSet ? t.lockPasswordIsSet : t.lockPasswordNotSet,
                style: ts(11.5, color: Palette.faint)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: isSet
                    ? GhostButton(label: t.commonChange, icon: 'key', onTap: () => unawaited(_change(remove: false)))
                    : AccentButton(label: t.commonSet, icon: 'key', onTap: () => unawaited(_change(remove: false))),
              ),
              if (isSet) ...[
                const SizedBox(width: 8),
                Expanded(child: GhostButton(label: t.commonRemove, icon: 'x', onTap: () => unawaited(_change(remove: true)))),
              ],
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.lockFingerprintSignIn, style: ts(14, weight: FontWeight.w500)),
                Text(t.lockFingerprintCaption, style: ts(11.5, color: Palette.faint)),
              ])),
              const SizedBox(width: 10),
              GlassSwitch(value: fingerprint && isSet, onChanged: (v) => unawaited(_toggleFingerprint(v))),
            ]),
            const SizedBox(height: 8),
            Text(t.lockSettingsNote,
                style: ts(11, color: Palette.faint)),
          ]);
        },
      );
}

/// Asks for the current password (when [current]) and a new one twice (when [fresh]); null when cancelled.
Future<(Uint8List, Uint8List?)?> _askPasswords(BuildContext context, {required bool current, required bool fresh, required int minLength}) =>
    showGlassSheet<(Uint8List, Uint8List?)>(context, title: fresh ? t.lockAppPassword : t.lockConfirmPassword, avoidKeyboard: true,
        body: (sheet) => _PasswordsForm(current: current, fresh: fresh, minLength: minLength,
            onDone: (value) => Navigator.of(sheet).pop(value)));

class _PasswordsForm extends StatefulWidget {
  const _PasswordsForm({required this.current, required this.fresh, required this.minLength, required this.onDone});
  final bool current, fresh;
  final int minLength;
  final void Function((Uint8List, Uint8List?)) onDone;

  @override
  State<_PasswordsForm> createState() => _PasswordsFormState();
}

class _PasswordsFormState extends State<_PasswordsForm> {
  final _current = TextEditingController(), _new = TextEditingController(), _again = TextEditingController();
  bool _shown = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_current, _new, _again]) { c.clear(); c.dispose(); }
    super.dispose();
  }

  Widget _field(TextEditingController c, String hint, {bool auto = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Glass2(
          depth: 1,
          radius: 14,
          padding: const EdgeInsets.only(left: 14, right: 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: c,
                obscureText: !_shown,
                autofocus: auto,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                style: ts(15),
                cursorColor: Palette.accent,
                decoration: InputDecoration(border: InputBorder.none, hintText: hint),
              ),
            ),
            Pressable(
              onTap: () => setState(() => _shown = !_shown),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: PeekEye(open: _shown, color: Palette.faint, size: 22),
              ),
            ),
          ]),
        ),
      );

  void _submit() {
    if (widget.current && _current.text.isEmpty) return setState(() => _error = t.lockEnterCurrent);
    if (widget.fresh) {
      if (_new.text.characters.length < widget.minLength) return setState(() => _error = t.lockMinLength(widget.minLength));
      if (_new.text != _again.text) return setState(() => _error = t.lockPasswordsDiffer);
    }
    widget.onDone((_bytes(widget.current ? _current.text : ''), widget.fresh ? _bytes(_new.text) : null));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.current) _field(_current, t.lockCurrentPassword, auto: true),
        if (widget.fresh) ...[
          _field(_new, t.lockNewPassword, auto: !widget.current),
          _field(_again, t.lockRepeatNewPassword),
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t.lockForgottenNote(widget.minLength),
              style: ts(11.5, color: Palette.faint))),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: ts(12, color: Palette.sand))),
        AccentButton(label: t.commonDone, icon: 'check', onTap: _submit),
      ]);
}
