import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart' show FileEntry;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/files/folder_picker.dart' show pickFolder;
import 'package:paranoic/features/files/incoming_share.dart';
import 'package:paranoic/features/files/share_sheet.dart' show addToEncryptedFolder;
import 'package:paranoic/features/viewers/open_file.dart';
import 'package:paranoic/platform/device.dart';

/// «Открыть с помощью Paranoic»: the file is checked like a shared one, shown in its own viewer, and afterwards the
/// owner says what becomes of it, unless [ask] is false by then (another file waits: this copy just goes).
/// A file that is suspicious or has no viewer here goes to the usual saving sheet.
Future<void> showOpenedFile(BuildContext context, LiveCore core, IncomingShareItem item, ValueChanged<String> notice,
    {bool Function()? ask}) async {
  if (item.stagedPath.isEmpty) return notice(t.openedFailed);
  final receiver = Device.current.incomingShare;
  FileEntry? entry;
  try {
    final verdict = await core.services.inspectIncomingFile(item.stagedPath, item.name);
    if (verdict.isOk && opensInside(FileEntry('', verdict.safeName, '').extension)) {
      entry = await core.openIncoming(item.stagedPath, item.name);
    }
  } catch (_) {
    entry = null;
  }
  if (!context.mounted) return;
  if (entry == null) return showIncomingShareSheet(context, core, [item], notice);
  unawaited(receiver?.discard([item.stagedPath]));

  final place = core.appPlaceId!, path = entry.id;
  await openFile(context, entry, notice, core: core, placeId: place);
  // Pages, notes and edits made meanwhile are the owner's work: they stay, whatever happens to the copy.
  final kept = await core.settleOpened(dropCopy: false).catchError((Object _) => 0);
  if (kept > 0) notice(t.openedChangesKept);
  final present = await core.services.list(place, LiveCore.openedFolder).then((all) => all.any((e) => e.path == path), onError: (_) => false);
  if (present && (ask?.call() ?? true) && context.mounted) await _afterwards(context, core, place, path, notice);
  await core.settleOpened().catchError((Object _) => 0);
}

/// Opens files left from an opening the system cut short: new work is moved out, copies are removed.
Future<void> settleOpenedFiles(LiveCore core, ValueChanged<String> notice) async {
  final kept = await core.settleOpened().catchError((Object _) => 0);
  if (kept > 0) notice(t.openedChangesKept);
}

Future<void> _afterwards(BuildContext context, LiveCore core, String place, String path, ValueChanged<String> notice) async {
  final choice = await showGlassSheet<String>(context, title: t.openedAfterTitle, subtitle: path.split('/').last,
      body: (sheet) => GlassList(children: [
            GlassRow(icon: 'back', title: t.openedReturn, subtitle: t.openedReturnSub, onTap: () => Navigator.of(sheet).pop('return')),
            GlassRow(icon: 'download', title: t.openedKeep, subtitle: t.openedKeepSub, onTap: () => Navigator.of(sheet).pop('keep')),
            GlassRow(icon: 'vaultfolder', title: t.toEncryptedFolder, subtitle: t.toEncryptedFolderSub, tint: Palette.green,
                onTap: () => Navigator.of(sheet).pop('vault')),
          ]));
  if (choice == 'return') {
    await core.settleOpened().catchError((Object _) => 0);
    await Device.current.returnToCaller();
    return;
  }
  if (choice == null || !context.mounted) return;
  try {
    if (choice == 'vault') {
      final moved = await core.keepOpened(path, place, '');
      if (context.mounted) await addToEncryptedFolder(context, core, notice, [(place, moved)]);
      return;
    }
    final target = await pickFolder(context, core, title: t.openedKeep, action: t.commonSave);
    if (target == null) {
      if (context.mounted) await _afterwards(context, core, place, path, notice);
      return;
    }
    await core.keepOpened(path, target.$1, target.$2);
    notice(t.shareIncomingSaved(1));
  } catch (_) {
    notice(t.shareIncomingImportFailed);
  }
}
