import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/features/tasks/tasks_sheet.dart' show LongWork;
import 'package:paranoic/core/core.dart' show FileEntry;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/features/protection/android_secure_controls.dart';
import 'package:paranoic/features/protection/android_vaults.dart' show confirmVaultCost;
import 'package:paranoic/features/protection/key_card.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/features/viewers/live_viewers.dart';
import 'package:paranoic/features/viewers/memory_zip_viewer.dart';
import 'package:paranoic/platform/vaults.dart';
import 'package:paranoic/services/app_start.dart'
    show enterSensitiveScreen, evictProtectedImages, isHideLockSuppressed, leaveSensitiveScreen, secretsLocked;

/// Encrypts a single file into `<name>.paranoic` in the same folder.
/// Checkbox «Delete original» is enabled by default; the Rust core deletes the original only after
/// full verification of the written `.paranoic` copy.
Future<void> showEncryptFileSheet(
  BuildContext context,
  LiveCore core,
  String placeId,
  FileEntry entry,
  ValueChanged<String> onNotice,
) async {
  final platform = Vaults();
  if (!platform.available) {
    onNotice(t.secErrUnavailable);
    return;
  }
  await showGlassSheet<void>(
    context,
    title: t.fileEncryptTitle,
    subtitle: '${entry.name} · ${t.fileEncryptSub}',
    avoidKeyboard: true,
    body: (sheet) => _EncryptFileForm(
      core: core,
      platform: platform,
      placeId: placeId,
      entry: entry,
      onDone: (result) {
        Navigator.of(sheet).pop();
        core.invalidateListings();
        unawaited(core.refreshHome());
        final outName = result.outputPath.split('/').last;
        Haptics.success();
        if (result.originalDeleted) {
          onNotice(t.fileEncryptedDeletedNotice(outName));
        } else {
          onNotice(t.fileEncryptedKeptNotice(outName));
        }
      },
      onKeptAfterWarn: (result) {
        Navigator.of(sheet).pop();
        core.invalidateListings();
        unawaited(core.refreshHome());
        final outName = result.outputPath.split('/').last;
        onNotice(t.fileEncryptedKeepWarnNotice(outName));
      },
      onNotice: onNotice,
    ),
  );
}

/// Streams a file directly from an open vault into a new standalone `.paranoic` file
/// in a chosen folder (internal memory, phone, SD, USB, or server) without writing plaintext to disk.
Future<void> exportVaultEntryEncrypted(
  BuildContext context, {
  required Vaults platform,
  required int token,
  required List<String> vaultPath,
  required String entryName,
  required LiveCore core,
  required ValueChanged<String> onNotice,
  Future<(String, String)?> Function(BuildContext context, LiveCore core)? pickTarget,
}) async {
  if (!platform.available) {
    onNotice(t.secErrUnavailable);
    return;
  }
  final picked = pickTarget != null
      ? await pickTarget(context, core)
      : await pickFolder(context, core, title: t.vaultExportEncryptedPickTitle);
  if (picked == null || !context.mounted) return;

  final (targetPlaceId, targetParent) = picked;
  final placeTitle = core.placeTitleById(targetPlaceId) ?? targetPlaceId;
  final where = targetParent.isEmpty ? placeTitle : '$placeTitle / $targetParent';

  await showGlassSheet<void>(
    context,
    title: t.vaultExportEncryptedSheetTitle,
    subtitle: '$entryName · $where',
    avoidKeyboard: true,
    body: (sheet) => _EncryptFileForm(
      core: core,
      platform: platform,
      placeId: targetPlaceId,
      entry: FileEntry(entryName, entryName, ''),
      showDeleteOriginal: false,
      customEncrypt: (pass, keyText, kdfProfile, hideName) => platform.exportVaultFileEncrypted(
        token,
        vaultPath,
        entryName,
        targetPlaceId,
        targetParent,
        pass,
        keyText: keyText,
        kdfProfile: kdfProfile,
        hideName: hideName,
      ),
      onDone: (result) {
        Navigator.of(sheet).pop();
        core.invalidateListings();
        unawaited(core.refreshHome());
        final outName = result.outputPath.split('/').last;
        Haptics.success();
        onNotice(t.vaultExportEncryptedDone(outName));
      },
      onKeptAfterWarn: (result) {
        Navigator.of(sheet).pop();
        core.invalidateListings();
        final outName = result.outputPath.split('/').last;
        onNotice(t.vaultExportEncryptedDone(outName));
      },
      onNotice: onNotice,
    ),
  );
}

class _EncryptFileForm extends StatefulWidget {
  const _EncryptFileForm({
    required this.core,
    required this.platform,
    required this.placeId,
    required this.entry,
    required this.onDone,
    required this.onKeptAfterWarn,
    required this.onNotice,
    this.showDeleteOriginal = true,
    this.customEncrypt,
  });

  final LiveCore core;
  final Vaults platform;
  final String placeId;
  final FileEntry entry;
  final ValueChanged<AndroidEncryptedFileResult> onDone;
  final ValueChanged<AndroidEncryptedFileResult> onKeptAfterWarn;
  final ValueChanged<String> onNotice;
  final bool showDeleteOriginal;
  final Future<AndroidEncryptedFileResult> Function(String password, String? keyText, AndroidKdfProfile kdfProfile, bool hideName)? customEncrypt;

  @override
  State<_EncryptFileForm> createState() => _EncryptFileFormState();
}

class _EncryptFileFormState extends State<_EncryptFileForm> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _key = TextEditingController();
  var _mode = 'password';
  var _kdf = AndroidKdfProfile.standard;
  late var _deleteOriginal = widget.showDeleteOriginal;
  var _hideName = true;
  var _shown = false;
  var _generated = false;
  var _busy = false;
  var _keyValid = false;
  String? _error;

  @override
  void dispose() {
    _password.clear();
    _confirm.clear();
    _key.clear();
    _password.dispose();
    _confirm.dispose();
    _key.dispose();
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
      final base = widget.entry.name.replaceAll(RegExp(r'[^\w.\-]'), '_');
      final confirmed = await showKeyCardSheet(
        context,
        generated,
        suggestedFileName: '$base.key',
        onNotice: widget.onNotice,
      );
      if (confirmed && mounted) {
        _key.text = generated.text;
        setState(() => _keyValid = true);
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = androidSecureError(e));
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
      _key.text = text;
      setState(() { _keyValid = true; _error = null; });
    } else {
      setState(() { _keyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _scanKey() async {
    final code = await scanKeyQr(context, widget.core.services);
    if (code == null || !mounted) return;
    final ok = await widget.platform.validateKey(code);
    if (!mounted) return;
    if (ok) {
      _key.text = code;
      setState(() { _keyValid = true; _error = null; });
    } else {
      setState(() { _keyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final pass = _password.text;
    final rep = _confirm.text;
    final keyText = _mode == 'key' ? _key.text.trim() : null;
    if (pass.length < 10) {
      setState(() => _error = t.secErrWeakPassword);
      return;
    }
    if (pass != rep) {
      setState(() => _error = t.vaultPasswordsDiffer);
      return;
    }
    if (keyText != null) {
      if (keyText.isEmpty) {
        setState(() => _error = t.keyCardRequired);
        return;
      }
      if (!await widget.platform.validateKey(keyText)) {
        if (mounted) setState(() => _error = t.keyCardInvalid);
        return;
      }
    }
    final wantDelete = widget.showDeleteOriginal && _deleteOriginal;
    setState(() { _busy = true; _error = null; });
    try {
      final result = widget.customEncrypt != null
          ? await widget.customEncrypt!(pass, keyText, _kdf, _hideName)
          : await LongWork.run(widget.core.services, 'lock', t.workEncrypting, () => widget.platform.encryptFile(
              widget.placeId,
              widget.entry.id,
              pass,
              keyText: keyText,
              deleteOriginal: wantDelete,
              kdfProfile: _kdf,
              hideName: _hideName,
            ));
      _password.clear();
      _confirm.clear();
      _key.clear();
      if (!mounted) return;
      if (wantDelete && !result.originalDeleted) {
        widget.onKeptAfterWarn(result);
      } else {
        widget.onDone(result);
      }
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t.encModeTitle, style: ts(12.5, weight: FontWeight.w600)),
      const SizedBox(height: 6),
      Segmented(
        options: [('password', t.encModePasswordOnly), ('key', t.encModeKeyAndPassword)],
        value: _mode,
        onChanged: _busy ? (_) {} : (v) => setState(() { _mode = v as String; _error = null; }),
      ),
      const SizedBox(height: 6),
      Text(
        withKey ? t.encModeKeyAndPasswordWarn : t.encModePasswordOnlyWarn,
        style: ts(11.5, color: withKey ? Palette.sand : Palette.faint, height: 1.4),
      ),
      if (withKey) ...[
        const SizedBox(height: 10),
        KeySourcePicker(
          controller: _key,
          enabled: !_busy,
          hasValidKey: _keyValid,
          onGenerateNew: _generateKey,
          onPickFile: _pickKeyFile,
          onScanQr: _scanKey,
          onChanged: _validateKey,
        ),
      ],
      const SizedBox(height: 12),
      KdfProfileSelector(
        value: _kdf,
        enabled: !_busy,
        onChanged: (p) => setState(() => _kdf = p),
      ),
      const SizedBox(height: 10),
      Glass2(
        depth: 1,
        radius: 14,
        padding: const EdgeInsets.only(left: 14, right: 6),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _password,
              enabled: !_busy,
              obscureText: !_shown,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              style: ts(14.5),
              cursorColor: Palette.accent,
              decoration: InputDecoration(border: InputBorder.none, hintText: t.vaultPasswordLabel),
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
          controller: _confirm,
          enabled: !_busy,
          obscureText: !_shown,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          onSubmitted: (_) => _submit(),
          style: ts(14.5),
          cursorColor: Palette.accent,
          decoration: InputDecoration(border: InputBorder.none, hintText: t.secRepeatPassword),
        ),
      ),
      const SizedBox(height: 8),
      PasswordGenRow(
        enabled: !_busy,
        onGenerate: (passphrase) => widget.platform.generateSecret(passphrase: passphrase),
        onPicked: (secret) {
          _password.text = secret;
          _confirm.text = secret;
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
      const SizedBox(height: 10),
      GlassList(children: [
        GlassRow(
          icon: 'eye_off',
          title: t.fileEncryptHideName,
          subtitle: t.fileEncryptHideNameSub,
          tint: _hideName ? Palette.accent : Palette.faint,
          trailing: GlassSwitch(
            value: _hideName,
            onChanged: _busy ? (_) {} : (v) => setState(() => _hideName = v),
          ),
          onTap: _busy ? null : () => setState(() => _hideName = !_hideName),
        ),
        if (widget.showDeleteOriginal)
          GlassRow(
            icon: 'trash',
            title: t.fileEncryptDeleteOriginal,
            subtitle: t.fileEncryptDeleteOriginalSub,
            tint: _deleteOriginal ? Palette.sand : Palette.faint,
            trailing: GlassSwitch(
              value: _deleteOriginal,
              onChanged: _busy ? (_) {} : (v) => setState(() => _deleteOriginal = v),
            ),
            onTap: _busy ? null : () => setState(() => _deleteOriginal = !_deleteOriginal),
          ),
      ]),
      if (_error case final err?) ...[
        const SizedBox(height: 8),
        Text(err, style: ts(12, color: Palette.sand)),
      ],
      const SizedBox(height: 12),
      AccentButton(
        label: _busy ? t.commonPleaseWait : t.fileEncryptButton,
        icon: 'lock',
        onTap: _submit,
      ),
    ]);
  }
}

/// Opens a standalone `.paranoic` file tapped in Files: inspects header, confirms high KDF cost
/// if needed, unlocks in memory with password (+ key if required), and opens in-memory viewer/export.
Future<void> openEncryptedFile(
  BuildContext context,
  LiveCore core,
  String placeId,
  String relPath,
  String displayName,
  ValueChanged<String> onNotice,
) async {
  final platform = Vaults();
  if (!platform.available) {
    onNotice(t.secErrUnavailable);
    return;
  }
  AndroidVaultInfo info;
  try {
    info = await platform.fileInfo(placeId, relPath);
  } on PlatformException catch (error) {
    if (!context.mounted) return;
    onNotice(error.code == 'limit' ? t.vaultHeavyCostTooLarge : androidSecureError(error));
    return;
  }
  if (!context.mounted) return;

  String? confirmedHeaderHash;
  if (info.cost case final cost?) {
    final approved = await confirmVaultCost(context, cost);
    if (!approved || !context.mounted) return;
    confirmedHeaderHash = cost.headerHash;
  }

  AndroidOpenedFile? opened;
  await showGlassSheet<void>(
    context,
    title: displayName,
    subtitle: info.requiresKey ? t.encModeKeyAndPassword : t.encModePasswordOnly,
    avoidKeyboard: true,
    body: (sheet) => _UnlockEncryptedFileForm(
      core: core,
      platform: platform,
      requiresKey: info.requiresKey,
      onUnlock: (password, keyText) async {
        opened = await platform.openEncryptedFile(
          placeId,
          relPath,
          password,
          keyText: keyText,
          headerHash: confirmedHeaderHash,
        );
        if (sheet.mounted) Navigator.of(sheet).pop();
      },
    ),
  );
  final file = opened;
  if (file == null || !context.mounted) return;

  try {
    await pushTool<void>(
      context,
      _OpenedEncryptedFileScreen(core: core, platform: platform, file: file, onNotice: onNotice),
    );
  } finally {
    await platform.closeEncryptedFile(file.handle);
  }
}

class _UnlockEncryptedFileForm extends StatefulWidget {
  const _UnlockEncryptedFileForm({
    required this.core,
    required this.platform,
    required this.requiresKey,
    required this.onUnlock,
  });

  final LiveCore core;
  final Vaults platform;
  final bool requiresKey;
  final Future<void> Function(String password, String? keyText) onUnlock;

  @override
  State<_UnlockEncryptedFileForm> createState() => _UnlockEncryptedFileFormState();
}

class _UnlockEncryptedFileFormState extends State<_UnlockEncryptedFileForm> {
  final _password = TextEditingController();
  final _key = TextEditingController();
  var _shown = false;
  var _busy = false;
  var _keyValid = false;
  String? _error;

  @override
  void dispose() {
    _password.clear();
    _key.clear();
    _password.dispose();
    _key.dispose();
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

  Future<void> _pickKeyFile() async {
    final text = await pickKeyFileText();
    if (text == null || !mounted) return;
    final ok = text.isNotEmpty && await widget.platform.validateKey(text);
    if (!mounted) return;
    if (ok) {
      _key.text = text;
      setState(() { _keyValid = true; _error = null; });
    } else {
      setState(() { _keyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _scanKey() async {
    final code = await scanKeyQr(context, widget.core.services);
    if (code == null || !mounted) return;
    final ok = await widget.platform.validateKey(code);
    if (!mounted) return;
    if (ok) {
      _key.text = code;
      setState(() { _keyValid = true; _error = null; });
    } else {
      setState(() { _keyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _submit() async {
    if (_busy || _password.text.isEmpty) return;
    final pass = _password.text;
    final keyText = widget.requiresKey ? _key.text.trim() : null;
    if (keyText != null) {
      if (keyText.isEmpty) {
        setState(() => _error = t.keyCardRequired);
        return;
      }
      if (!await widget.platform.validateKey(keyText)) {
        if (mounted) setState(() => _error = t.keyCardInvalid);
        return;
      }
    }
    setState(() { _busy = true; _error = null; });
    try {
      await widget.onUnlock(pass, keyText);
      _password.clear();
      _key.clear();
    } on PlatformException catch (e) {
      Haptics.error();
      if (mounted) setState(() => _error = androidSecureError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.requiresKey) ...[
          KeySourcePicker(
            controller: _key,
            enabled: !_busy,
            hasValidKey: _keyValid,
            onPickFile: _pickKeyFile,
            onScanQr: _scanKey,
            onChanged: _validateKey,
          ),
          const SizedBox(height: 10),
        ],
        Glass2(
          depth: 1,
          radius: 14,
          padding: const EdgeInsets.only(left: 14, right: 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _password,
                enabled: !_busy,
                autofocus: !widget.requiresKey,
                obscureText: !_shown,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                onSubmitted: (_) => _submit(),
                style: ts(14.5),
                cursorColor: Palette.accent,
                decoration: InputDecoration(border: InputBorder.none, hintText: t.vaultPasswordLabel),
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
        if (_error case final err?) ...[
          const SizedBox(height: 8),
          Text(err, style: ts(12, color: Palette.sand)),
        ],
        const SizedBox(height: 12),
        AccentButton(
          label: _busy ? t.commonPleaseWait : t.fileOpen,
          icon: 'lock',
          onTap: _submit,
        ),
      ]);
}

class _OpenedEncryptedFileScreen extends StatefulWidget {
  const _OpenedEncryptedFileScreen({
    required this.core,
    required this.platform,
    required this.file,
    required this.onNotice,
  });

  final LiveCore core;
  final Vaults platform;
  final AndroidOpenedFile file;
  final ValueChanged<String> onNotice;

  @override
  State<_OpenedEncryptedFileScreen> createState() => _OpenedEncryptedFileScreenState();
}

class _OpenedEncryptedFileScreenState extends State<_OpenedEncryptedFileScreen> {
  late final AppLifecycleListener _lifecycle;
  final int _lockWatch = secretsLocked.value;
  ModalRoute<dynamic>? _route;
  bool _locked = false;
  bool _busy = false;
  String? _textPreview;
  String? _error;

  @override
  void initState() {
    super.initState();
    enterSensitiveScreen();
    _lifecycle = AppLifecycleListener(onHide: _onAppHidden);
    secretsLocked.addListener(_lockedElsewhere);
    if (secureTextSupported(widget.file.name) && widget.file.size <= 2 * 1024 * 1024) {
      unawaited(_loadText());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  @override
  void dispose() {
    leaveSensitiveScreen();
    secretsLocked.removeListener(_lockedElsewhere);
    _lifecycle.dispose();
    super.dispose();
  }

  void _onAppHidden() {
    if (isHideLockSuppressed || !Prefs.get<bool>('security.lockOnHide')) return;
    _hide();
  }

  void _lockedElsewhere() {
    if (secretsLocked.value == _lockWatch || !mounted) return;
    _close();
  }

  void _hide() {
    evictProtectedImages();
    final route = _route;
    if (route != null && mounted) Navigator.of(context).popUntil((r) => r == route || r.isFirst);
    if (!mounted) return;
    setState(() {
      _locked = true;
      _textPreview = null;
      _error = null;
    });
  }

  void _close() {
    if (_locked && !mounted) return;
    _hide();
    if (mounted && (_route?.isActive ?? true)) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _loadText() async {
    setState(() { _busy = true; _error = null; });
    try {
      final bytes = await widget.platform.readEncryptedFile(widget.file.handle, widget.file.name);
      if (mounted && !_locked) {
        setState(() => _textPreview = decodeSecureText(bytes));
      } else {
        bytes.fillRange(0, bytes.length, 0);
      }
    } on PlatformException catch (e) {
      if (mounted && !_locked) setState(() => _error = androidSecureError(e));
    } finally {
      if (mounted && !_locked) setState(() => _busy = false);
    }
  }

  bool get _hasBuiltInViewer {
    final ext = fileExtensionOf(widget.file.name);
    return photoExtensions.contains(ext) ||
        ext == 'pdf' ||
        officeExtensions.contains(ext) ||
        ext == 'zip' ||
        ext == '7z' ||
        videoExtensions.contains(ext) ||
        audioExtensions.contains(ext);
  }

  void _openViewer() {
    if (_locked || _busy) return;
    final ext = fileExtensionOf(widget.file.name);
    final liveFile = widget.platform.openedFileAsLive(widget.file.handle, widget.file.name);
    if (photoExtensions.contains(ext)) {
      Navigator.of(context).push(PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (_, _, _) => LivePhotoViewer(files: [liveFile], start: 0),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ));
      return;
    }
    if (ext == 'pdf') { pushTool(context, LivePdfViewer(file: liveFile)); return; }
    if (officeExtensions.contains(ext)) { pushTool(context, LiveOfficeViewer(file: liveFile)); return; }
    if (ext == 'zip' || ext == '7z') {
      pushTool(context, MemoryZipViewer(name: widget.file.name, load: () => widget.platform.listEncryptedFileZip(widget.file.handle, widget.file.name)));
      return;
    }
    if (videoExtensions.contains(ext)) {
      pushTool(context, LiveMediaPlayer(name: widget.file.name, video: true, open: liveFile.openMedia, bytes: widget.file.size, protected: true));
      return;
    }
    if (audioExtensions.contains(ext)) {
      openLiveAudio(context, name: widget.file.name, open: liveFile.openMedia, bytes: widget.file.size, protected: true);
      return;
    }
  }

  Future<void> _exportCopy() async {
    if (_locked || _busy) return;
    final picked = await pickFolder(
      context,
      widget.core,
      title: t.fileDecryptSaveCopy,
      action: t.vaultSaveCopy,
    );
    if (picked == null || !mounted || _locked) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.platform.exportEncryptedFile(widget.file.handle, picked.$1, picked.$2, name: widget.file.name);
      widget.core.invalidateListings();
      unawaited(widget.core.refreshHome());
      Haptics.success();
      widget.onNotice(t.fileDecryptCopySaved(widget.file.name));
    } on PlatformException catch (e) {
      Haptics.error();
      if (mounted && !_locked) setState(() => _error = androidSecureError(e));
    } finally {
      if (mounted && !_locked) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ToolScaffold(
        title: widget.file.name,
        subtitle: _locked ? t.fileDecryptClosedNotice : '${t.fileDecryptOpenTitle} · ${LiveCore.size(widget.file.size)}',
        actions: [ToolButton(icon: 'lock', onTap: _close)],
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_locked)
            GhostButton(label: t.commonClose, icon: 'lock', onTap: _close)
          else ...[
            if (_hasBuiltInViewer) ...[
              AccentButton(label: t.fileDecryptViewInMemory, icon: 'eye', onTap: _openViewer),
              const SizedBox(height: 10),
            ],
            if (_textPreview case final text?) ...[
              Glass2(depth: 1, radius: 18, padding: const EdgeInsets.all(14), child: Text(text, style: ts(14))),
              const SizedBox(height: 10),
            ] else if (!_hasBuiltInViewer && !_busy && _error == null) ...[
              Glass2(
                depth: 1,
                radius: 16,
                padding: const EdgeInsets.all(14),
                child: Text(t.vaultPreviewLimitNote, style: ts(12.5, color: Palette.faint)),
              ),
              const SizedBox(height: 10),
            ],
            GhostButton(label: t.fileDecryptSaveCopy, icon: 'documentCat', onTap: _exportCopy),
            if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: Center(child: CircularProgressIndicator())),
            if (_error case final err?) ...[
              const SizedBox(height: 8),
              Text(err, style: ts(12, color: Palette.sand)),
            ],
          ],
        ]),
      );
}
