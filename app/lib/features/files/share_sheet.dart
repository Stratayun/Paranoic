import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart' show FileEntry;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/protection/android_vaults.dart';
import 'package:paranoic/features/protection/encrypted_file.dart' show showEncryptFileSheet;
import 'package:paranoic/features/protection/new_vault.dart' show newLiveVault;
import 'package:paranoic/features/tools/live_transfer.dart';
import 'package:paranoic/platform/device.dart';

typedef SharedFile = (String placeId, String path);

FileEntry _entry(SharedFile file) => FileEntry(file.$2, file.$2.split('/').last, '');

/// «Поделиться»: every way a file can leave where it is, in one sheet.
void showShareSheet(BuildContext context, LiveCore core, ValueChanged<String> notice, List<SharedFile> files) {
  if (files.isEmpty) return;
  final places = {for (final (place, _) in files) place};
  final single = files.length == 1 ? files.single : null;
  showGlassSheet<void>(
    context,
    title: t.fileShare,
    subtitle: single == null ? t.filesItemsCount(files.length) : _entry(single).name,
    body: (sheet) {
      void run(void Function() action) {
        Navigator.of(sheet).pop();
        action();
      }

      return GlassList(children: [
        if (Device.current.canShareFiles)
          GlassRow(icon: 'share', title: t.shareToApp, subtitle: t.shareToAppSub, onTap: () => run(() => unawaited(_toApp(core, notice, files)))),
        // A transfer sends from one place at a time.
        if (places.length == 1)
          GlassRow(icon: 'qr', title: t.shareByQr, subtitle: t.shareByQrSub, tint: Palette.blue, onTap: () => run(() => pushTool(
              context, LiveTransfer(core: core, notice: notice, placeId: places.single, files: [for (final f in files) _entry(f)])))),
        if (single != null && !single.$2.toLowerCase().endsWith('.paranoic'))
          GlassRow(icon: 'lock', title: t.shareEncryptedCopy, subtitle: t.shareEncryptedCopySub, tint: Palette.green, onTap: () => run(() =>
              unawaited(showEncryptFileSheet(context, core, single.$1, _entry(single), notice)))),
        GlassRow(icon: 'vaultfolder', title: t.toEncryptedFolder, subtitle: t.toEncryptedFolderSub, tint: Palette.green, onTap: () => run(() =>
            unawaited(addToEncryptedFolder(context, core, notice, files)))),
      ]);
    },
  );
}

Future<void> _toApp(LiveCore core, ValueChanged<String> notice, List<SharedFile> files) async {
  try {
    if (!await core.services.shareFiles(files)) notice(t.shareNoApp);
  } catch (_) {
    // A server or a folder opened through the system has no path another app could read.
    notice(t.shareCopyFirst);
  }
}

/// Lets the owner pick an encrypted folder for [files] (or create one), opens it and offers to encrypt them there.
Future<void> addToEncryptedFolder(BuildContext context, LiveCore core, ValueChanged<String> notice, List<SharedFile> files) async {
  if (files.isEmpty) return;
  final found = discoverVaults();
  await showGlassSheet<void>(
    context,
    title: t.toEncryptedFolder,
    subtitle: files.length == 1 ? _entry(files.single).name : t.filesItemsCount(files.length),
    body: (sheet) => FutureBuilder<List<CatalogVault>>(
      future: found,
      builder: (_, snapshot) {
        final vaults = [
          for (final v in snapshot.data ?? const <CatalogVault>[])
            if (v.available && !(v.placeId != null && core.isSafPlace(v.placeId!))) v,
        ];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (!snapshot.hasData && !snapshot.hasError)
            const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator())),
          if (vaults.isNotEmpty) ...[
            GlassList(children: [
              for (final v in vaults)
                GlassRow(icon: 'vaultfolder', title: v.name, subtitle: v.subtitle, tint: v.cryptomator ? Palette.blue : Palette.green, onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(openAndroidVault(context, notice,
                      name: v.name, placeId: v.placeId, path: v.path, cryptomator: v.cryptomator, incoming: files));
                }),
            ]),
            const SizedBox(height: 10),
          ],
          GhostButton(label: t.newVaultTitle, icon: 'plus', onTap: () {
            Navigator.of(sheet).pop();
            unawaited(newLiveVault(context, core, notice, incoming: files));
          }),
        ]);
      },
    ),
  );
}
