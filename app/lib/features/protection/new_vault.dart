import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart' show vaultsFolder;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/features/protection/android_secure_controls.dart' show KdfProfileSelector;
import 'package:paranoic/features/protection/android_vaults.dart';
import 'package:paranoic/features/protection/key_card.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/platform/vaults.dart';
import 'package:paranoic/design/l10n.dart';

/// A new encrypted vault: the format (Paranoic or Cryptomator), protection mode (password-only or
/// key+password for Paranoic), Argon2id profile, optional hardware device-binding, and location are
/// chosen first; the name and password come next.
Future<void> newLiveVault(BuildContext context, LiveCore core, ValueChanged<String> notice, {
  String? placeId,
  String path = '',
  List<(String placeId, String relPath)> incoming = const [],
}) async {
  var format = 'paranoic', mode = 'password', where = placeId != null ? 'folder' : 'app';
  var kdfProfile = AndroidKdfProfile.standard;
  var deviceBind = false;
  var place = placeId ?? core.targets.where((p) => p.removable).firstOrNull?.id ?? core.targets.firstOrNull?.id;
  var folder = placeId == null ? '' : path;
  String? selectedKey;
  final go = await showGlassSheet<bool>(
    context,
    title: t.newVaultTitle,
    subtitle: t.newVaultSub,
    avoidKeyboard: true,
    body: (sheet) => _NewVaultOptions(
      core: core,
      initialFormat: format,
      initialMode: mode,
      initialKdf: kdfProfile,
      initialDeviceBind: deviceBind,
      initialWhere: where,
      initialPlace: place,
      initialFolder: folder,
      onNotice: notice,
      onNext: (nextFormat, nextMode, nextKdf, nextDeviceBind, nextWhere, nextPlace, nextFolder, nextKey) {
        format = nextFormat;
        mode = nextMode;
        kdfProfile = nextKdf;
        deviceBind = nextDeviceBind;
        where = nextWhere;
        place = nextPlace;
        folder = nextFolder;
        selectedKey = nextKey;
        Navigator.of(sheet).pop(true);
      },
    ),
  );
  if (go != true || !context.mounted) return;
  final isCm = format == 'cryptomator';
  final keyText = (!isCm && mode == 'key') ? selectedKey : null;
  final chosenKdf = isCm ? null : kdfProfile;
  final bindToDevice = !isCm && deviceBind;
  if (where == 'app') {
    if (!isCm && keyText == null && chosenKdf == null && !bindToDevice) {
      await openAndroidVault(context, notice, incoming: incoming);
    } else {
      // Ensure «Хранилища» exists in the app's own place, then create the vault inside it.
      try { await Vaults().listVaults(); } catch (_) {}
      final appPlace = core.targets.where((p) => !p.removable).firstOrNull;
      if (appPlace == null || !context.mounted) return;
      await openAndroidVault(
        context,
        notice,
        placeId: appPlace.id,
        path: vaultsFolder,
        cryptomator: isCm,
        keyText: keyText,
        kdfProfile: chosenKdf,
        deviceBind: bindToDevice,
        incoming: incoming,
      );
    }
  } else {
    await openAndroidVault(
      context,
      notice,
      placeId: place,
      path: folder,
      cryptomator: isCm,
      keyText: keyText,
      kdfProfile: chosenKdf,
      deviceBind: bindToDevice,
      incoming: incoming,
    );
  }
}

class _NewVaultOptions extends StatefulWidget {
  const _NewVaultOptions({
    required this.core,
    required this.initialFormat,
    required this.initialMode,
    required this.initialKdf,
    required this.initialDeviceBind,
    required this.initialWhere,
    required this.initialPlace,
    required this.initialFolder,
    required this.onNotice,
    required this.onNext,
  });

  final LiveCore core;
  final String initialFormat;
  final String initialMode;
  final AndroidKdfProfile initialKdf;
  final bool initialDeviceBind;
  final String initialWhere;
  final String? initialPlace;
  final String initialFolder;
  final ValueChanged<String> onNotice;
  final void Function(
    String format,
    String mode,
    AndroidKdfProfile kdf,
    bool deviceBind,
    String where,
    String? place,
    String folder,
    String? key,
  ) onNext;

  @override
  State<_NewVaultOptions> createState() => _NewVaultOptionsState();
}

class _NewVaultOptionsState extends State<_NewVaultOptions> {
  final _keyCtrl = TextEditingController();
  final _vaults = Vaults();
  late String _format = widget.initialFormat;
  late String _mode = widget.initialMode;
  late AndroidKdfProfile _kdf = widget.initialKdf;
  late bool _deviceBind = widget.initialDeviceBind;
  late String _where = widget.initialWhere;
  late String? _place = widget.initialPlace;
  late String _folder = widget.initialFolder;
  var _deviceBindAvailable = false;
  var _busy = false;
  var _keyValid = false;
  String? _error;
  bool _more = false;

  /// What is chosen under «More», so nothing unusual stays hidden.
  String _choices() => [
        if (_format == 'cryptomator') 'Cryptomator' else 'Paranoic',
        if (_format == 'paranoic') ...[
          _mode == 'key' ? t.encModeKeyAndPassword : t.encModePasswordOnly,
          if (_deviceBind) t.vaultDeviceBindTitle,
        ],
      ].join(' · ');

  @override
  void initState() {
    super.initState();
    unawaited(_loadDeviceBinding());
  }

  Future<void> _loadDeviceBinding() async {
    try {
      final avail = await _vaults.deviceBindingAvailable();
      if (mounted) {
        setState(() {
          _deviceBindAvailable = avail;
          if (!avail) _deviceBind = false;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _keyCtrl.clear();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _validateKey(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      if (mounted) setState(() => _keyValid = false);
      return;
    }
    final ok = await _vaults.validateKey(trimmed);
    if (mounted) setState(() { _keyValid = ok; if (ok) _error = null; });
  }

  Future<void> _generateKey() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final generated = await _vaults.generateKey();
      if (!mounted) return;
      final confirmed = await showKeyCardSheet(
        context,
        generated,
        suggestedFileName: 'paranoic-vault.key',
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
    final ok = text.isNotEmpty && await _vaults.validateKey(text);
    if (!mounted) return;
    if (ok) {
      _keyCtrl.text = text;
      setState(() { _keyValid = true; _error = null; });
    } else {
      setState(() { _keyValid = false; _error = t.keyCardInvalid; });
    }
  }

  Future<void> _scanKey() async {
    final code = await scanKeyQr(context, widget.core.services);
    if (code == null || !mounted) return;
    final ok = await _vaults.validateKey(code);
    if (!mounted) return;
    if (ok) {
      _keyCtrl.text = code;
      setState(() { _keyValid = true; _error = null; });
    } else {
      setState(() { _keyValid = false; _error = t.keyCardInvalid; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hidden = _where == 'app';
    final isParanoic = _format == 'paranoic';
    final withKey = isParanoic && _mode == 'key';
    final canProceed = (hidden || _place != null) && (!withKey || _keyValid);
    final title = _place == null
        ? t.newVaultNoFolder
        : [widget.core.placeTitleById(_place!) ?? '—', if (_folder.isNotEmpty) ..._folder.split('/')].join(' / ');

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t.newVaultWhere, style: ts(12.5, weight: FontWeight.w600)),
      const SizedBox(height: 6),
      Segmented(
        options: [('app', t.newVaultInsideApp), ('folder', t.newVaultInFolder)],
        value: _where,
        onChanged: (v) => setState(() => _where = v as String),
      ),
      const SizedBox(height: 8),
      if (hidden)
        Text(t.newVaultInsideAppNote, style: ts(11.5, color: Palette.faint))
      else ...[
        GlassList(children: [
          GlassRow(
            icon: _place != null && widget.core.isServerPlace(_place!) ? 'cloud' : 'folder',
            title: title,
            subtitle: t.newVaultChangeFolder,
            onTap: () async {
              final picked = await pickFolder(
                context,
                widget.core,
                title: t.newVaultPickFolderTitle,
                action: t.newVaultCreateHere,
                placeId: _place,
                path: _folder,
              );
              if (picked != null && mounted) setState(() { _place = picked.$1; _folder = picked.$2; });
            },
          ),
        ]),
        if (_place != null && widget.core.isServerPlace(_place!)) ...[
          const SizedBox(height: 6),
          Text(t.newVaultServerNote, style: ts(11.5, color: Palette.green, height: 1.4)),
        ],
      ],
      const SizedBox(height: 14),
      GlassList(children: [
        GlassRow(
          icon: 'settings',
          title: t.newVaultMore,
          subtitle: _more ? null : _choices(),
          tint: Palette.faint,
          trailing: RefIcon(_more ? 'arrowUp' : 'arrowDown', size: 16, color: Palette.faint),
          onTap: () => setState(() => _more = !_more),
        ),
      ]),
      if (_more) ...[
        const SizedBox(height: 12),
        Text(t.newVaultFormat, style: ts(12.5, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        Segmented(
          options: const [('paranoic', 'Paranoic'), ('cryptomator', 'Cryptomator')],
          value: _format,
          onChanged: (v) => setState(() { _format = v as String; _error = null; }),
        ),
        const SizedBox(height: 6),
        Text(isParanoic ? t.newVaultParanoicNote : t.newVaultCryptomatorNote, style: ts(11.5, color: Palette.faint)),
        if (isParanoic) ...[
          const SizedBox(height: 14),
          Text(t.encModeTitle, style: ts(12.5, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Segmented(
            options: [('password', t.encModePasswordOnly), ('key', t.encModeKeyAndPassword)],
            value: _mode,
            onChanged: (v) => setState(() { _mode = v as String; _error = null; }),
          ),
          const SizedBox(height: 6),
          Text(
            withKey ? t.encModeKeyAndPasswordWarn : t.encModePasswordOnlyWarn,
            style: ts(11.5, color: withKey ? Palette.sand : Palette.faint, height: 1.4),
          ),
          if (withKey) ...[
            const SizedBox(height: 10),
            KeySourcePicker(
              controller: _keyCtrl,
              enabled: !_busy,
              hasValidKey: _keyValid,
              onGenerateNew: _generateKey,
              onPickFile: _pickKeyFile,
              onScanQr: _scanKey,
              onChanged: _validateKey,
            ),
          ],
          const SizedBox(height: 14),
          KdfProfileSelector(
            value: _kdf,
            enabled: !_busy,
            onChanged: (p) => setState(() => _kdf = p),
          ),
          const SizedBox(height: 14),
          Opacity(
            opacity: _deviceBindAvailable ? 1 : .55,
            child: GlassList(children: [
              GlassRow(
                icon: 'shield',
                title: t.vaultDeviceBindTitle,
                subtitle: _deviceBindAvailable ? t.vaultDeviceBindSub : t.vaultDeviceBindUnavailable,
                tint: _deviceBind ? Palette.green : Palette.faint,
                onTap: _deviceBindAvailable && !_busy ? () => setState(() => _deviceBind = !_deviceBind) : null,
                trailing: GlassSwitch(
                  value: _deviceBind,
                  onChanged: (v) {
                    if (_deviceBindAvailable && !_busy) setState(() => _deviceBind = v);
                  },
                ),
              ),
            ]),
          ),
          if (_deviceBind) ...[
            const SizedBox(height: 6),
            Text(t.vaultDeviceBindWarn, style: ts(11.5, color: Palette.sand, height: 1.4)),
          ],
        ],
      ],
      if (_error case final err?) ...[
        const SizedBox(height: 8),
        Text(err, style: ts(12, color: Palette.sand)),
      ],
      const SizedBox(height: 14),
      Opacity(
        opacity: canProceed ? 1 : .45,
        child: AccentButton(
          label: t.newVaultNextNamePass,
          icon: 'next',
          onTap: canProceed
              ? () => widget.onNext(
                    _format,
                    _mode,
                    _kdf,
                    _deviceBindAvailable && _deviceBind,
                    _where,
                    _place,
                    _folder,
                    withKey ? _keyCtrl.text.trim() : null,
                  )
              : () {
                  if (withKey && !_keyValid) setState(() => _error = t.keyCardRequired);
                },
        ),
      ),
    ]);
  }
}
