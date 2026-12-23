import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/features/protection/android_vaults.dart';
import 'package:paranoic/features/protection/encrypted_file.dart' show showEncryptFileSheet;
import 'package:paranoic/features/protection/new_vault.dart';
import 'package:paranoic/features/protection/security_l1_l2.dart';
import 'package:paranoic/features/tools/tools.dart' show openTool;
import 'package:paranoic/services/app_start.dart' show lockEverything;
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/design/l10n.dart';

/// Protection: the state of the device with «lock everything», the encrypted folders, and what else guards the files.
class ProtectionScreen extends StatefulWidget {
  const ProtectionScreen({
    super.key,
    required this.core,
    required this.onNotice,
    required this.onSettings,
    this.active = true,
  });
  final LiveCore core;
  final void Function(String) onNotice;
  /// Opens a section of Settings: the control rows link straight to their section.
  final ValueChanged<String> onSettings;
  /// This tab is on the screen: coming back looks for encrypted folders again.
  final bool active;

  @override
  State<ProtectionScreen> createState() => _ProtectionScreenState();
}

class _ProtectionScreenState extends State<ProtectionScreen> {
  late final AppLifecycleListener _lifecycle;
  SecurityProbeSnapshot? _probe;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_loadProbe()));
    unawaited(_loadProbe());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ProtectionScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) WidgetsBinding.instance.addPostFrameCallback((_) => vaultCatalogRefresh.value++);
  }

  Future<void> _loadProbe() async {
    final p = await Device.current.insights?.securityProbe();
    if (mounted && p != null) setState(() => _probe = p);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Prefs.values, widget.core.changes]),
        builder: (context, _) {
          final probe = _probe;
          final probeColor = switch (probe?.level) {
            'alert' => Palette.red,
            'warn' => Palette.sand,
            _ => Palette.green,
          };
          final statusText = switch (probe?.level) {
            'alert' => t.protectionEnvAlert,
            'warn' => t.protectionEnvWarn,
            _ => t.protectionActive,
          };
          final hwSub = probe != null
              ? probe.hwLabel
              : t.protectionLocalOnly;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Security center banner with live L1 KeyInfo + L2 ThreatProbe + 1-tap Quick Lock
              Glass2(
                depth: 1,
                radius: 21,
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: probeColor.withValues(alpha: .15),
                      border: Border.all(color: probeColor.withValues(alpha: .32)),
                    ),
                    child: Center(child: RefIcon('shield', size: 28, color: probeColor)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.protectionCenterTitle, style: ts(18, weight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Row(children: [
                        StatusDot(probeColor, size: 6.5),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ts(12, color: probeColor, weight: FontWeight.w500),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 1),
                      Text(
                        hwSub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ts(11, color: Palette.faint),
                      ),
                    ]),
                  ),
                  ...[
                    const SizedBox(width: 8),
                    Pressable(
                      onTap: () async {
                        final ok = await lockEverything();
                        if (ok) {
                          Haptics.success();
                          widget.onNotice(t.protectionLockedNotice);
                        } else {
                          Haptics.error();
                          widget.onNotice(t.driveLockFailed);
                        }
                      },
                      child: Glass2(
                        depth: 1,
                        radius: 14,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          RefIcon('lock', size: 15, color: Palette.accent),
                          const SizedBox(width: 5),
                          Text(t.protectionLockShort, style: ts(11.5, weight: FontWeight.w700, color: Palette.accent)),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
              const SizedBox(height: 10),
              if (probe != null && probe.suspiciousAccessibility.isNotEmpty) ...[
                SuspiciousAccessibilityBanner(
                  services: probe.suspiciousAccessibility,
                  onOpenSettings: () => unawaited(Device.current.insights?.openAccessibilitySettings()),
                ),
                const SizedBox(height: 10),
              ],

              // 2. Encrypted folders
              AndroidVaultCatalog(onNotice: widget.onNotice),
              const SizedBox(height: 14),

              // 3. Privacy & Control section
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  t.protectionPrivacySection,
                  style: ts(10.5, weight: FontWeight.w600, color: Palette.faint).copyWith(letterSpacing: 0.7),
                ),
              ),
              Glass2(
                depth: 1,
                radius: 21,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ProtectRow(
                      icon: 'lock',
                      tint: Palette.accent,
                      title: t.protectionSingleFileTitle,
                      subtitle: t.protectionSingleFileSub,
                      onTap: () => unawaited(_encryptStandaloneFile(context, widget.core, widget.onNotice)),
                    ),
                    _protectDivider(),
                    _ProtectRow(
                      icon: 'shield',
                      tint: probeColor,
                      title: t.protectionBoundariesTitle,
                      subtitle: probe != null
                          ? t.protectionBoundariesSubHw(probe.hwLevel.toUpperCase())
                          : t.protectionBoundariesSub,
                      onTap: () => pushTool(context, ProtectionBoundariesScreen(notice: widget.onNotice)),
                    ),
                    _protectDivider(),
                    _ProtectRow(
                      icon: 'biometric',
                      tint: Palette.blue,
                      title: t.protectionBiometricsTitle,
                      subtitle: t.protectionBiometricsSub,
                      onTap: () => widget.onSettings('security'),
                    ),
                    _protectDivider(),
                    _ProtectRow(
                      icon: 'upload',
                      tint: Palette.sand,
                      title: t.backupTitle,
                      subtitle: t.backupSub,
                      onTap: () => openTool(context, 'backup', widget.core, widget.onNotice),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}

Widget _protectDivider() => Container(height: 1, color: Palette.text.withValues(alpha: .08));

class _ProtectIconBox extends StatelessWidget {
  const _ProtectIconBox(this.icon, this.color);
  final String icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: Palette.text.withValues(alpha: .07),
          border: Border.all(color: Palette.text.withValues(alpha: .15)),
        ),
        child: Center(child: RefIcon(icon, size: 18, color: color)),
      );
}

class _ProtectRow extends StatelessWidget {
  const _ProtectRow({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String icon, title, subtitle;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(children: [
            _ProtectIconBox(icon, tint),
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w600)),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, color: Palette.faint)),
              ]),
            ),
            const SizedBox(width: 8),
            RefIcon('chev', size: 15, color: Palette.faint),
          ]),
        ),
      );
}

/// Floating «+» action hub for Protection: create a vault or pin an existing external vault.
void showProtectionMenu(BuildContext context, LiveCore core, ValueChanged<String> onNotice) {
  final live = core;
  showGlassSheet<void>(
    context,
    title: t.protectionAddSheetTitle,
    subtitle: t.protectionAddSheetSub,
    body: (sheet) {
      void run(Future<void> Function() action) {
        Navigator.of(sheet).pop();
        Future<void>.microtask(() {
          if (context.mounted) action();
        });
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.protectionVaultsTitle, style: ts(12, weight: FontWeight.w600, color: Palette.faint)),
        const SizedBox(height: 6),
        GlassList(children: [
          GlassRow(
            icon: 'vaultfolder',
            title: t.vaultCreateTitle,
            subtitle: t.vaultCreateSub,
            tint: Palette.green,
            onTap: () => run(() async {
              await newLiveVault(context, live, onNotice);
            }),
          ),
          GlassRow(
            icon: 'lock',
            title: t.protectionSingleFileTitle,
            subtitle: t.protectionSingleFileSub,
            tint: Palette.accent,
            onTap: () => run(() async {
              await _encryptStandaloneFile(context, live, onNotice);
            }),
          ),
          GlassRow(
            icon: 'pin',
            title: t.vaultPinExistingTitle,
            subtitle: t.vaultPinExistingSub,
            tint: Palette.blue,
            onTap: () => run(() async {
              await _pinExistingVault(context, live, onNotice);
            }),
          ),
        ]),
      ]);
    },
  );
}

/// Picks any file on the device (or inside the app) and encrypts it into a standalone `<name>.paranoic`
/// file without creating a full vault folder.
Future<void> _encryptStandaloneFile(BuildContext context, LiveCore core, ValueChanged<String> onNotice) async {
  final picked = await pickPlaceFiles(
    context,
    core,
    title: t.protectionSingleFilePickerTitle,
    action: t.protectionSingleFilePickerAction,
  );
  if (picked == null || picked.isEmpty || !context.mounted) return;
  for (final (placeId, relPath) in picked) {
    if (!context.mounted) return;
    final name = relPath.split('/').last;
    if (name.toLowerCase().endsWith('.paranoic')) {
      onNotice(t.protectionSingleFileAlready);
      continue;
    }
    await showEncryptFileSheet(context, core, placeId, FileEntry(relPath, name, ''), onNotice);
  }
}

/// Picks an existing Paranoic or Cryptomator folder anywhere on the device and pins it into Protection.
Future<void> _pinExistingVault(BuildContext context, LiveCore core, ValueChanged<String> onNotice) async {
  final picked = await pickFolder(context, core, title: t.vaultPinPickerTitle, action: t.vaultPinPickerAction);
  if (picked == null || !context.mounted) return;
  final (placeId, path) = picked;
  try {
    final entries = await core.services.list(placeId, path);
    final format = LiveCore.vaultFormat([
      for (final e in entries) FileEntry(e.path, e.name, e.folder ? t.commonFolder : '', folder: e.folder),
    ]);
    if (!context.mounted) return;
    if (format == null) {
      Haptics.error();
      onNotice(t.vaultNotFoundInFolder);
      return;
    }
    final appPlaceId = core.readablePlaces.where((p) => !p.removable).firstOrNull?.id;
    final name = path.isEmpty ? (core.placeTitleById(placeId) ?? t.vaultFallbackName) : path.split('/').last;
    if (placeId == appPlaceId && (path == vaultsFolder || path.startsWith('$vaultsFolder/'))) {
      vaultCatalogRefresh.value++;
      onNotice(t.vaultAlreadyAutoListed(name));
      return;
    }
    final added = PinnedVaults.pin(placeId: placeId, path: path, name: name, cryptomator: format);
    Haptics.success();
    onNotice(added ? t.vaultPinnedFormat(name, format ? 'Cryptomator' : 'Paranoic') : t.vaultAlreadyPinned(name));
  } catch (_) {
    Haptics.error();
    onNotice(t.pickerReadFolderFailed);
  }
}

