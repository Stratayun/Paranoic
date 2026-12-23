import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/protection/key_card.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/platform/secure_models.dart' show AndroidKdfProfile;
import 'package:paranoic/services/app_start.dart' show isHideLockSuppressed;

/// Selector for Argon2id memory profile (`128 MB` / `256 MB`) with honest RAM hint.
class KdfProfileSelector extends StatelessWidget {
  const KdfProfileSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final AndroidKdfProfile value;
  final ValueChanged<AndroidKdfProfile> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final note = switch (value) {
      AndroidKdfProfile.standard => t.kdfProfileStandardNote,
      AndroidKdfProfile.strong => t.kdfProfileStrongNote,
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t.kdfProfileTitle, style: ts(12.5, weight: FontWeight.w600)),
      const SizedBox(height: 6),
      Segmented(
        options: [
          (AndroidKdfProfile.standard, t.kdfProfileStandard),
          (AndroidKdfProfile.strong, t.kdfProfileStrong),
        ],
        value: value,
        onChanged: enabled ? (v) => onChanged(v as AndroidKdfProfile) : (_) {},
      ),
      const SizedBox(height: 6),
      Text(
        note,
        style: ts(11.5, color: Palette.faint, height: 1.35),
      ),
    ]);
  }
}

/// Compact 2-button OS CSPRNG generator row (7-word Diceware passphrase or 20-char mixed password).
class PasswordGenRow extends StatelessWidget {
  const PasswordGenRow({
    super.key,
    required this.onGenerate,
    required this.onPicked,
    this.enabled = true,
  });

  final Future<String> Function(bool passphrase) onGenerate;
  final ValueChanged<String> onPicked;
  final bool enabled;

  Future<void> _pick(bool passphrase) async {
    if (!enabled) return;
    try {
      final secret = await onGenerate(passphrase);
      Haptics.tap();
      onPicked(secret);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: GhostButton(
            label: t.passGenPhrase,
            icon: 'key',
            onTap: enabled ? () => _pick(true) : () {},
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GhostButton(
            label: t.passGenSymbols,
            icon: 'lock',
            onTap: enabled ? () => _pick(false) : () {},
          ),
        ),
      ]);
}

Future<bool?> showAndroidPassword(
  BuildContext context, {
  required String title,
  required String subtitle,
  required bool setup,
  bool askName = false,
  bool askKey = false,
  String? banner,
  Future<String?> Function()? scanKey,
  Future<bool> Function(String)? validateKey,
  Future<String> Function(bool passphrase)? generatePassword,
  Future<void> Function(String, String)? authenticate,
  Future<void> Function(String name, String password, String? key)? authenticateWithKey,
  Future<void> Function()? biometric,
  Future<void> Function(String key, String password)? recover,
}) async {
  ModalRoute<dynamic>? route;
  bool? authenticatedByPassword;
  await showGlassSheet(
    context,
    title: title,
    subtitle: subtitle,
    avoidKeyboard: true,
    body: (sheet) {
      route = ModalRoute.of(sheet);
      return _PasswordForm(
        setup: setup,
        askName: askName,
        askKey: askKey,
        banner: banner,
        scanKey: scanKey,
        validateKey: validateKey,
        generatePassword: generatePassword,
        authenticate: authenticateWithKey ?? (name, pass, _) => authenticate!(name, pass),
        biometric: biometric,
        recover: recover,
        onUnlock: (byPassword) {
          authenticatedByPassword = byPassword;
          Navigator.of(sheet).pop();
        },
      );
    },
  );
  await route?.completed;
  return authenticatedByPassword;
}

bool secureTextSupported(String name) => const ['txt', 'md', 'csv', 'json', 'log', 'xml', 'yaml', 'yml']
    .contains(name.split('.').last.toLowerCase());

String decodeSecureText(Uint8List bytes) {
  try {
    return utf8.decode(bytes, allowMalformed: true);
  } finally {
    bytes.fillRange(0, bytes.length, 0);
  }
}

String androidSecureError(PlatformException error) => switch (error.code) {
  'native_unavailable' || 'channel-error' => t.secErrUnavailable,
  'wrong_password' => t.secErrWrongPassword,
  'weak_password' => t.secErrWeakPassword,
  'reused_password' => t.vaultRekeyPasswordReused,
  'device_key' => t.vaultDeviceKeyMissing,
  'rate_limited' => t.secErrRateLimited(((error.details as int? ?? 0) + 999) ~/ 1000),
  'locked' => t.secErrLocked,
  'setup_changed' => t.secErrChanged,
  'password_limit' => t.secErrPasswordTooLong,
  'biometric_reset' || 'quick_unavailable' => t.secErrQuickUnlockReset,
  'biometric_unavailable' => t.secErrBiometricsUnavailable,
  'file_unavailable' => t.secErrFileUnavailable,
  'file_limit' => t.secErrFileTooLarge,
  'export_source_unavailable' => t.secErrReadForExport,
  'export_interrupted' || 'export_failed' => t.secErrExportFailed,
  'preview_unavailable' => t.secErrPreviewLimit,
  'bad_recovery' => t.secErrBadRecoveryKey,
  'invalid_name' => t.secErrInvalidName,
  'already_exists' => t.secErrNameExists,
  'missing' => t.secErrEntryGone,
  'denied' => t.secErrNoWriteAccess,
  'unsupported' => t.secErrUnsupportedFs,
  'attention' => t.secErrNeedsAttention,
  'vault_policy' => t.secErrParamsOutOfRange,
  'limit' => t.secErrLimitReached,
  'no_space' => t.errNoSpace,
  'cancelled' => t.workStopped,
  _ => t.secErrGenericCode(error.code),
};

class _PasswordForm extends StatefulWidget {
  const _PasswordForm({
    required this.setup,
    required this.askName,
    required this.askKey,
    this.banner,
    this.scanKey,
    this.validateKey,
    this.generatePassword,
    required this.authenticate,
    required this.biometric,
    this.recover,
    required this.onUnlock,
  });

  final bool setup;
  final bool askName;
  final bool askKey;
  final String? banner;
  final Future<String?> Function()? scanKey;
  final Future<bool> Function(String)? validateKey;
  final Future<String> Function(bool passphrase)? generatePassword;
  final Future<void> Function(String, String, String?) authenticate;
  final Future<void> Function()? biometric;
  final Future<void> Function(String, String)? recover;
  final ValueChanged<bool> onUnlock;

  @override
  State<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<_PasswordForm> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _vaultKey = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  bool _busy = false;
  final _key = TextEditingController();
  bool _blocked = false;
  bool _byKey = false;
  bool _vaultKeyValid = false;
  bool _generated = false;
  /// The eye: shows every password field of the form while open.
  bool _shown = false;
  String? _error;
  /// Counts refusals: each one shakes the password field red.
  int _wrong = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: () {
      if (isHideLockSuppressed) return;
      _name.clear();
      _key.clear();
      _vaultKey.clear();
      _password.clear();
      _confirmation.clear();
      setState(() {
        _shown = false;
        _blocked = true;
        _vaultKeyValid = false;
        _error = t.secErrLocked;
      });
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _name.clear();
    _name.dispose();
    _key.clear();
    _key.dispose();
    _vaultKey.clear();
    _vaultKey.dispose();
    _password.clear();
    _password.dispose();
    _confirmation.clear();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _checkVaultKey(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      if (mounted) setState(() => _vaultKeyValid = false);
      return;
    }
    final ok = await widget.validateKey?.call(trimmed) ?? trimmed.toUpperCase().startsWith('PRNKEY1:');
    if (mounted) setState(() { _vaultKeyValid = ok; if (ok) _error = null; });
  }

  Future<void> _pickVaultKeyFile() async {
    final text = await pickKeyFileText();
    if (text == null || !mounted) return;
    final ok = text.isNotEmpty && (await widget.validateKey?.call(text) ?? true);
    if (!mounted) return;
    if (ok) {
      _vaultKey.text = text;
      setState(() { _vaultKeyValid = true; _error = null; });
    } else {
      setState(() { _vaultKeyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _scanVaultKey() async {
    final scan = widget.scanKey;
    if (scan == null) return;
    final code = await scan();
    if (code == null || !mounted) return;
    final ok = await widget.validateKey?.call(code) ?? true;
    if (!mounted) return;
    if (ok) {
      _vaultKey.text = code;
      setState(() { _vaultKeyValid = true; _error = null; });
    } else {
      setState(() { _vaultKeyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _submit({bool useBiometric = false}) async {
    if (_busy || _blocked) return;
    if (!useBiometric) {
      if (_password.text.isEmpty) return;
      if (widget.askName && _name.text.trim().isEmpty) {
        setState(() => _error = t.secEnterFolderName);
        return;
      }
      if (_byKey && _key.text.trim().isEmpty) return;
      if (!_byKey && widget.askKey) {
        final k = _vaultKey.text.trim();
        if (k.isEmpty) {
          setState(() => _error = t.keyCardRequired);
          return;
        }
        final ok = await widget.validateKey?.call(k) ?? true;
        if (!ok) {
          if (mounted) setState(() => _error = t.keyCardInvalid);
          return;
        }
      }
      if ((widget.setup || _byKey) && _password.text != _confirmation.text) {
        Haptics.error();
        setState(() { _error = t.vaultPasswordsDiffer; _wrong++; });
        return;
      }
    }
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = useBiometric
          ? widget.biometric!()
          : _byKey
              ? widget.recover!(_key.text, _password.text)
              : widget.authenticate(_name.text.trim(), _password.text, widget.askKey ? _vaultKey.text.trim() : null);
      _key.clear();
      _vaultKey.clear();
      _password.clear();
      _confirmation.clear();
      await result;
      if (mounted && !_blocked && ModalRoute.of(context)?.isCurrent == true) {
        Haptics.success();
        widget.onUnlock(!useBiometric);
      }
    } on PlatformException catch (error) {
      if (mounted && error.code != 'biometric_cancelled') {
        final refused = const {'wrong_password', 'bad_recovery', 'rate_limited'}.contains(error.code);
        if (refused) Haptics.error();
        setState(() {
          _error = androidSecureError(error);
          if (refused) _wrong++;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.banner case final note?) ...[
        Glass2(
          depth: 1,
          radius: 14,
          padding: const EdgeInsets.all(12),
          child: Text(note, style: ts(12, color: Palette.sand, height: 1.4)),
        ),
        const SizedBox(height: 10),
      ],
      if (widget.askName) ...[
        _field(_name, t.vaultFolderName, secret: false),
        const SizedBox(height: 8),
      ],
      if (_byKey) ...[
        _field(_key, t.vaultRecoveryKeyLabel, secret: false),
        const SizedBox(height: 8),
      ] else if (widget.askKey) ...[
        KeySourcePicker(
          controller: _vaultKey,
          enabled: !_busy && !_blocked,
          hasValidKey: _vaultKeyValid,
          onPickFile: _pickVaultKeyFile,
          onScanQr: widget.scanKey == null ? null : _scanVaultKey,
          onChanged: _checkVaultKey,
        ),
        const SizedBox(height: 8),
      ],
      Shake(trigger: _wrong, child: _field(_password, _byKey ? t.lockNewPassword : t.commonPassword, eye: true)),
      AnimatedSize(duration: const Duration(milliseconds: 180), child: _shown
          ? Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 0), child: Text.rich(TextSpan(children: [
              TextSpan(text: t.secPasswordShownLead, style: ts(11.5, weight: FontWeight.w600)),
              TextSpan(text: t.secPasswordShownTail, style: ts(11.5, color: Palette.faint)),
            ])))
          : const SizedBox(width: double.infinity)),
      if (widget.setup || _byKey) ...[
        const SizedBox(height: 8),
        _field(_confirmation, t.secRepeatPassword),
        if (widget.generatePassword case final gen?) ...[
          const SizedBox(height: 8),
          PasswordGenRow(
            enabled: !_busy && !_blocked,
            onGenerate: gen,
            onPicked: (secret) {
              _password.text = secret;
              _confirmation.text = secret;
              setState(() {
                _shown = true;
                _generated = true;
                _error = null;
              });
            },
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(
            _generated ? t.passGenGeneratedHint : t.secPasswordMinHint,
            style: ts(11.5, color: _generated ? Palette.sand : Palette.faint),
          ),
        ),
      ],
      if (_error case final error?) ...[
        const SizedBox(height: 8),
        Text(error, style: ts(12, color: _wrong > 0 ? const Color(0xFFE5534B) : Palette.sand)),
      ],
      const SizedBox(height: 14),
      AccentButton(
        label: _busy ? t.secChecking : widget.setup ? t.commonCreate : _byKey ? t.secUnlockAndChange : t.fileOpen,
        icon: 'lock',
        onTap: _submit,
      ),
      if (!_blocked && !_busy && widget.biometric != null) ...[
        const SizedBox(height: 8),
        GhostButton(label: t.secQuickUnlock, icon: 'biometric', onTap: () => _submit(useBiometric: true)),
      ],
      if (!_blocked && !_busy && widget.recover != null) ...[
        const SizedBox(height: 8),
        GhostButton(label: _byKey ? t.secUsePassword : t.secForgotPasswordKey, icon: 'key', onTap: () {
          _key.clear();
          _vaultKey.clear();
          _password.clear();
          _confirmation.clear();
          setState(() {
            _byKey = !_byKey;
            _error = null;
          });
        }),
      ],
    ],
  );

  Widget _field(TextEditingController controller, String hint, {bool secret = true, bool eye = false}) => Glass2(
    depth: 1,
    radius: 14,
    padding: EdgeInsets.only(left: 14, right: eye ? 4 : 14),
    child: Row(children: [
      Expanded(child: TextField(
        controller: controller,
        enabled: !_busy && !_blocked,
        obscureText: secret && !_shown,
        enableSuggestions: false,
        autocorrect: false,
        enableIMEPersonalizedLearning: false,
        onSubmitted: (_) => _submit(),
        style: ts(14.5),
        cursorColor: Palette.accent,
        decoration: InputDecoration(border: InputBorder.none, hintText: hint),
      )),
      if (eye)
        Pressable(onTap: () => setState(() => _shown = !_shown), child: SizedBox(width: 64, height: 54, child: Column(
            mainAxisAlignment: MainAxisAlignment.center, children: [
              PeekEye(open: _shown, color: Palette.text, size: 30),
              Text(_shown ? t.commonHide : t.commonShow, style: ts(10)),
            ]))),
    ]),
  );
}
