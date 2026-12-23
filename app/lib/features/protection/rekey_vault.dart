import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart' show vaultsFolder;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/features/protection/android_secure_controls.dart';
import 'package:paranoic/features/protection/android_vaults.dart' show PinnedVaults, showMandatoryRecoverySheet, vaultCatalogRefresh;
import 'package:paranoic/features/protection/key_card.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/platform/vaults.dart';

/// Full Master-Key Rotation (Re-key) flow for an open Paranoic vault:
/// - Streams and verifies every file into a brand-new Paranoic vault folder with fresh master key
///   and per-file keys (no plaintext ever touches disk).
/// - Lets the user choose new folder name, destination, mode (password-only or key+password),
///   Argon2id profile (128 / 256 MB), hardware device binding (preserved by default when source is bound),
///   and password (with OS CSPRNG generator).
/// - If the rotated vault is device-bound, shows the fresh mandatory recovery key FIRST.
/// - After full verification, offers an explicit choice: delete the old source folder or keep it.
///
/// Returns `true` if the old source folder was deleted (so the caller should close the vault screen).
Future<bool> showRekeyVaultSheet(
  BuildContext context, {
  required Vaults platform,
  required int token,
  required String currentName,
  required String? sourcePlaceId,
  required String sourcePath,
  required bool sourceRequiresKey,
  required bool sourceDeviceBound,
  required ValueChanged<String> onNotice,
}) async {
  final core = LiveCore.active;
  final appPlaceId = core?.readablePlaces.where((p) => !p.removable).firstOrNull?.id;
  final sourceIsInternal = sourcePlaceId == null || (sourcePlaceId == appPlaceId && sourcePath.startsWith('$vaultsFolder/'));
  final sourceParent = sourcePath.contains('/') ? sourcePath.substring(0, sourcePath.lastIndexOf('/')) : '';
  final deviceBindAvailable = await platform.deviceBindingAvailable();
  if (!context.mounted) return false;

  ({String name, String? parentPlaceId, String parentPath, AndroidRotatedVault result})? rotated;

  await showGlassSheet<void>(
    context,
    title: t.vaultRekeyTitle,
    subtitle: currentName,
    avoidKeyboard: true,
    body: (sheet) => _RekeyForm(
      core: core,
      platform: platform,
      token: token,
      initialName: '$currentName (new)',
      initialWhere: sourceIsInternal ? 'app' : 'folder',
      initialPlaceId: sourceIsInternal ? (core?.targets.where((p) => p.removable).firstOrNull?.id ?? core?.targets.firstOrNull?.id) : sourcePlaceId,
      initialParentPath: sourceIsInternal ? '' : sourceParent,
      sourceRequiresKey: sourceRequiresKey,
      sourceDeviceBound: sourceDeviceBound,
      deviceBindAvailable: deviceBindAvailable,
      onNotice: onNotice,
      onRotated: (name, parentPlaceId, parentPath, result) {
        rotated = (name: name, parentPlaceId: parentPlaceId, parentPath: parentPath, result: result);
        if (sheet.mounted) Navigator.of(sheet).pop();
      },
    ),
  );

  final res = rotated;
  if (res == null || !context.mounted) return false;

  // Register new folder in catalog (pin if external, refresh internal catalog + listings).
  final newIsInternal = res.parentPlaceId == null || (res.parentPlaceId == appPlaceId && res.parentPath == vaultsFolder);
  if (!newIsInternal && res.parentPlaceId != null) {
    final newFullPath = res.parentPath.isEmpty ? res.name : '${res.parentPath}/${res.name}';
    PinnedVaults.pin(placeId: res.parentPlaceId!, path: newFullPath, name: res.name, cryptomator: false);
  } else {
    vaultCatalogRefresh.value++;
  }
  core?.invalidateListings();
  unawaited(core?.refreshHome());
  Haptics.success();

  // When rotated vault is device-bound, show the mandatory new recovery key
  // BEFORE offering to delete the old folder.
  if (res.result.recoveryKey case final recoveryKey?) {
    await showMandatoryRecoverySheet(context, recoveryKey, onNotice);
    if (!context.mounted) return false;
  }

  // If no verified cleanup operation was issued (e.g. root folder), just notify and keep open.
  final cleanupId = res.result.cleanupId;
  if (cleanupId == null) {
    onNotice(t.vaultRekeyDoneNotice(res.name));
    return false;
  }

  var deletedOld = false;
  await showGlassSheet<void>(
    context,
    title: t.vaultRekeyDoneTitle,
    subtitle: t.vaultRekeyDoneSub,
    body: (sheet) => _RekeyCleanupConfirm(
      newName: res.name,
      onDeleteOld: () async {
        await platform.deleteRotatedVaultSource(token, cleanupId);
        if (sourcePlaceId != null && !sourceIsInternal) {
          PinnedVaults.unpin(sourcePlaceId, sourcePath);
        }
        vaultCatalogRefresh.value++;
        core?.invalidateListings();
        unawaited(core?.refreshHome());
        deletedOld = true;
        if (sheet.mounted) Navigator.of(sheet).pop();
      },
      onKeepOld: () {
        if (sheet.mounted) Navigator.of(sheet).pop();
      },
    ),
  );

  if (deletedOld) {
    Haptics.success();
    onNotice(t.vaultRekeyOldDeleted);
  } else {
    onNotice(t.vaultRekeyDoneNotice(res.name));
  }
  return deletedOld;
}

class _RekeyForm extends StatefulWidget {
  const _RekeyForm({
    required this.core,
    required this.platform,
    required this.token,
    required this.initialName,
    required this.initialWhere,
    required this.initialPlaceId,
    required this.initialParentPath,
    required this.sourceRequiresKey,
    required this.sourceDeviceBound,
    required this.deviceBindAvailable,
    required this.onNotice,
    required this.onRotated,
  });

  final LiveCore? core;
  final Vaults platform;
  final int token;
  final String initialName;
  final String initialWhere;
  final String? initialPlaceId;
  final String initialParentPath;
  final bool sourceRequiresKey;
  final bool sourceDeviceBound;
  final bool deviceBindAvailable;
  final ValueChanged<String> onNotice;
  final void Function(String name, String? parentPlaceId, String parentPath, AndroidRotatedVault result) onRotated;

  @override
  State<_RekeyForm> createState() => _RekeyFormState();
}

class _RekeyFormState extends State<_RekeyForm> {
  late final _nameCtrl = TextEditingController(text: widget.initialName);
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();

  late String _where = widget.initialWhere;
  late String? _placeId = widget.initialPlaceId;
  late String _parentPath = widget.initialParentPath;
  late String _mode = widget.sourceRequiresKey ? 'key' : 'password';
  var _kdf = AndroidKdfProfile.strong;
  late bool _deviceBind = widget.sourceDeviceBound;
  var _shown = false;
  var _generated = false;
  var _keyValid = false;
  var _busy = false;
  String? _error;

  bool get _removesKey => widget.sourceRequiresKey && _mode != 'key';
  bool get _removesBinding => widget.sourceDeviceBound && !_deviceBind;
  bool get _reducesProtection => _removesKey || _removesBinding;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _passCtrl.clear();
    _confirmCtrl.clear();
    _keyCtrl.clear();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _validateKey(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      if (mounted) setState(() => _keyValid = false);
      return;
    }
    final ok = await widget.platform.validateKey(trimmed);
    if (mounted) setState(() { _keyValid = ok; if (ok) _error = null; });
  }

  Future<void> _generateKey() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final generated = await widget.platform.generateKey();
      if (!mounted) return;
      final confirmed = await showKeyCardSheet(
        context,
        generated,
        suggestedFileName: 'paranoic-rekey.key',
        onNotice: widget.onNotice,
      );
      if (confirmed && mounted) {
        _keyCtrl.text = generated.text;
        setState(() => _keyValid = true);
      }
    } catch (_) {
      if (mounted) setState(() => _error = t.secErrUnavailable);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickKeyFile() async {
    final text = await pickKeyFileText();
    if (text == null || !mounted) return;
    final ok = text.isNotEmpty && await widget.platform.validateKey(text);
    if (!mounted) return;
    if (ok) {
      _keyCtrl.text = text;
      setState(() { _keyValid = true; _error = null; });
    } else {
      setState(() { _keyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _scanKey() async {
    final core = widget.core;
    if (core == null) return;
    final code = await scanKeyQr(context, core.services);
    if (code == null || !mounted) return;
    final ok = await widget.platform.validateKey(code);
    if (!mounted) return;
    if (ok) {
      _keyCtrl.text = code;
      setState(() { _keyValid = true; _error = null; });
    } else {
      setState(() { _keyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final name = _nameCtrl.text.trim();
    final pass = _passCtrl.text;
    final rep = _confirmCtrl.text;
    final withKey = _mode == 'key';
    final keyText = withKey ? _keyCtrl.text.trim() : null;

    if (name.isEmpty) {
      setState(() => _error = t.secEnterFolderName);
      return;
    }
    if (_where != 'app' && _placeId == null) {
      setState(() => _error = t.newVaultNoFolder);
      return;
    }
    if (pass.length < 12) {
      setState(() => _error = t.secErrWeakPassword);
      return;
    }
    if (pass != rep) {
      setState(() => _error = t.vaultPasswordsDiffer);
      return;
    }
    if (withKey) {
      if (keyText == null || keyText.isEmpty) {
        setState(() => _error = t.keyCardRequired);
        return;
      }
      if (!await widget.platform.validateKey(keyText)) {
        if (mounted) setState(() => _error = t.keyCardInvalid);
        return;
      }
    }

    final reducesProtection = _reducesProtection;
    if (reducesProtection) {
      if (!mounted) return;
      final confirmed = await confirmProtectionReduction(
        context,
        removesKey: _removesKey,
        removesBinding: _removesBinding,
      );
      if (!mounted || !confirmed) return;
    }

    setState(() { _busy = true; _error = null; });
    try {
      final parentPlace = _where == 'app' ? null : _placeId;
      final parentPath = _where == 'app' ? '' : _parentPath;
      final result = await widget.platform.rotateVault(
        widget.token,
        parentPlace,
        parentPath,
        name,
        pass,
        newKeyText: keyText,
        kdfProfile: _kdf,
        deviceBind: _deviceBind,
        allowDowngrade: reducesProtection,
      );
      _passCtrl.clear();
      _confirmCtrl.clear();
      _keyCtrl.clear();
      if (!mounted) return;
      widget.onRotated(name, parentPlace, parentPath, result);
    } on PlatformException catch (e) {
      Haptics.error();
      if (mounted) setState(() => _error = androidSecureError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final withKey = _mode == 'key';
    final core = widget.core;
    final folderTitle = _placeId == null
        ? t.newVaultNoFolder
        : [core?.placeTitleById(_placeId!) ?? '—', if (_parentPath.isNotEmpty) ..._parentPath.split('/')].join(' / ');

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Glass2(
        depth: 1,
        radius: 14,
        padding: const EdgeInsets.all(12),
        child: Text(t.vaultRekeyBanner, style: ts(12, color: Palette.faint, height: 1.4)),
      ),
      const SizedBox(height: 12),
      Glass2(
        depth: 1,
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: TextField(
          controller: _nameCtrl,
          enabled: !_busy,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          style: ts(14.5),
          cursorColor: Palette.accent,
          decoration: InputDecoration(border: InputBorder.none, hintText: t.vaultRekeyNewName),
        ),
      ),
      const SizedBox(height: 12),
      Text(t.newVaultWhere, style: ts(12.5, weight: FontWeight.w600)),
      const SizedBox(height: 6),
      Segmented(
        options: [('app', t.newVaultInsideApp), ('folder', t.newVaultInFolder)],
        value: _where,
        onChanged: _busy ? (_) {} : (v) => setState(() => _where = v as String),
      ),
      if (_where != 'app' && core != null) ...[
        const SizedBox(height: 8),
        GlassList(children: [
          GlassRow(
            icon: 'folder',
            title: folderTitle,
            subtitle: t.newVaultChangeFolder,
            onTap: _busy
                ? null
                : () async {
                    final picked = await pickFolder(
                      context,
                      core,
                      title: t.newVaultPickFolderTitle,
                      action: t.newVaultCreateHere,
                      placeId: _placeId,
                      path: _parentPath,
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        _placeId = picked.$1;
                        _parentPath = picked.$2;
                      });
                    }
                  },
          ),
        ]),
      ],
      const SizedBox(height: 12),
      Text(t.encModeTitle, style: ts(12.5, weight: FontWeight.w600)),
      const SizedBox(height: 6),
      Segmented(
        options: [('password', t.encModePasswordOnly), ('key', t.encModeKeyAndPassword)],
        value: _mode,
        onChanged: _busy ? (_) {} : (v) => setState(() { _mode = v as String; _error = null; }),
      ),
      if (_removesKey)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(t.vaultRekeyKeyDropWarn, style: ts(11.5, color: Palette.sand, height: 1.4)),
        ),
      if (withKey) ...[
        const SizedBox(height: 10),
        KeySourcePicker(
          controller: _keyCtrl,
          enabled: !_busy,
          hasValidKey: _keyValid,
          onGenerateNew: _generateKey,
          onPickFile: _pickKeyFile,
          onScanQr: core == null ? null : _scanKey,
          onChanged: _validateKey,
        ),
      ],
      const SizedBox(height: 12),
      KdfProfileSelector(
        value: _kdf,
        enabled: !_busy,
        onChanged: (p) => setState(() => _kdf = p),
      ),
      if (widget.sourceDeviceBound || widget.deviceBindAvailable) ...[
        const SizedBox(height: 10),
        GlassList(children: [
          GlassRow(
            icon: 'shield',
            title: t.vaultRekeyDeviceBindTitle,
            subtitle: widget.sourceDeviceBound ? t.vaultRekeyDeviceBindKeepSub : t.vaultRekeyDeviceBindEnableSub,
            tint: _deviceBind ? Palette.green : Palette.sand,
            trailing: GlassSwitch(
              value: _deviceBind,
              onChanged: _busy ? (_) {} : (v) => setState(() { _deviceBind = v; _error = null; }),
            ),
            onTap: _busy ? null : () => setState(() { _deviceBind = !_deviceBind; _error = null; }),
          ),
        ]),
        if (_removesBinding)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(t.vaultRekeyDeviceBindDropWarn, style: ts(11.5, color: Palette.sand, height: 1.4)),
          ),
      ],
      const SizedBox(height: 10),
      Glass2(
        depth: 1,
        radius: 14,
        padding: const EdgeInsets.only(left: 14, right: 6),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _passCtrl,
              enabled: !_busy,
              obscureText: !_shown,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              style: ts(14.5),
              cursorColor: Palette.accent,
              decoration: InputDecoration(border: InputBorder.none, hintText: t.lockNewPassword),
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
      const SizedBox(height: 8),
      Glass2(
        depth: 1,
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: TextField(
          controller: _confirmCtrl,
          enabled: !_busy,
          obscureText: !_shown,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          onSubmitted: (_) => _submit(),
          style: ts(14.5),
          cursorColor: Palette.accent,
          decoration: InputDecoration(border: InputBorder.none, hintText: t.lockRepeatNewPassword),
        ),
      ),
      const SizedBox(height: 8),
      PasswordGenRow(
        enabled: !_busy,
        onGenerate: (passphrase) => widget.platform.generateSecret(passphrase: passphrase),
        onPicked: (secret) {
          _passCtrl.text = secret;
          _confirmCtrl.text = secret;
          setState(() {
            _shown = true;
            _generated = true;
            _error = null;
          });
        },
      ),
      if (_generated)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(t.passGenGeneratedHint, style: ts(11.5, color: Palette.sand)),
        ),
      if (_error case final err?) ...[
        const SizedBox(height: 8),
        Text(err, style: ts(12, color: Palette.sand)),
      ],
      const SizedBox(height: 12),
      AccentButton(
        label: _busy ? t.vaultRekeyRunning : t.vaultRekeyAction,
        icon: 'key',
        onTap: _submit,
      ),
    ]);
  }
}

class _RekeyCleanupConfirm extends StatefulWidget {
  const _RekeyCleanupConfirm({
    required this.newName,
    required this.onDeleteOld,
    required this.onKeepOld,
  });

  final String newName;
  final Future<void> Function() onDeleteOld;
  final VoidCallback onKeepOld;

  @override
  State<_RekeyCleanupConfirm> createState() => _RekeyCleanupConfirmState();
}

class _RekeyCleanupConfirmState extends State<_RekeyCleanupConfirm> {
  var _busy = false;
  String? _error;

  Future<void> _delete() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.onDeleteOld();
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = androidSecureError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(
          depth: 1,
          radius: 16,
          padding: const EdgeInsets.all(14),
          child: Text(t.vaultRekeyDoneBody(widget.newName), style: ts(13, height: 1.45)),
        ),
        if (_error case final err?) ...[
          const SizedBox(height: 8),
          Text(err, style: ts(12, color: Palette.sand)),
        ],
        const SizedBox(height: 12),
        AccentButton(
          label: _busy ? t.commonPleaseWait : t.vaultRekeyDeleteOld,
          icon: 'trash',
          onTap: _delete,
        ),
        const SizedBox(height: 8),
        GhostButton(
          label: t.vaultRekeyKeepOld,
          icon: 'check',
          onTap: _busy ? () {} : widget.onKeepOld,
        ),
      ]);
}

/// Explicit confirmation sheet shown whenever Re-key would remove a previously active
/// protection factor (external 256-bit keyfile and/or hardware device-binding).
Future<bool> confirmProtectionReduction(
  BuildContext context, {
  required bool removesKey,
  required bool removesBinding,
}) async {
  final body = switch ((removesKey, removesBinding)) {
    (true, true) => t.vaultRekeyReduceBothBody,
    (true, false) => t.vaultRekeyReduceKeyBody,
    _ => t.vaultRekeyReduceBindBody,
  };
  final confirmed = await showGlassSheet<bool>(
    context,
    title: t.vaultRekeyReduceTitle,
    subtitle: t.vaultRekeyReduceSub,
    body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Glass2(
        depth: 1,
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Text(body, style: ts(13, color: Palette.sand, height: 1.45)),
      ),
      const SizedBox(height: 12),
      AccentButton(
        label: t.vaultRekeyReduceConfirm,
        icon: 'shield',
        onTap: () => Navigator.of(sheet).pop(true),
      ),
      const SizedBox(height: 8),
      GhostButton(
        label: t.commonCancel,
        icon: 'close',
        onTap: () => Navigator.of(sheet).pop(false),
      ),
    ]),
  );
  return confirmed == true;
}
