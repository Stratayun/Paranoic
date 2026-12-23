import 'dart:async';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/features/files/delete_flow.dart';
import 'package:paranoic/features/protection/app_lock.dart';
import 'package:paranoic/platform/vaults.dart';

/// Encrypts [sources] into the open vault [token], says what happened and asks what to do with the readable
/// originals. Works to the end even if the app locks itself meanwhile: the rest of the conversation then waits
/// for the unlock. Returns how many files got in.
Future<int> addFilesToVault(
  Vaults platform, {
  required int token,
  required String name,
  required List<String> path,
  required List<(String placeId, String relPath)> sources,
}) async {
  final result = await platform.addVaultFiles(token, name, path, sources);
  runWhenUnlocked(() => unawaited(_report(name, sources.length, result)));
  return result.added.length;
}

Future<void> _report(String name, int total, VaultAddResult result) async {
  final added = result.added.length;
  if (added == total) {
    Haptics.success();
    notify(added == 1 ? t.vaultFileAdded : t.vaultAddedFilesCount(added));
  } else {
    notify(switch (result.code) {
      'cancelled' => t.vaultAddStopped(added, total),
      'locked' => t.vaultAddLocked(added, total),
      'no_space' => t.vaultAddNoSpace(added, total),
      _ => t.vaultAddPartly(added, total),
    });
  }
  final context = appNavigatorKey.currentContext;
  final core = LiveCore.active;
  if (added == 0 || context == null || core == null) return;
  // A read-only place cannot lose the original: there is nothing to ask.
  final items = <DeleteItem>[
    for (final (place, path) in result.added)
      if (core.targets.any((p) => p.id == place)) (place: place, path: path, folder: false),
  ];
  if (items.isEmpty) return;
  try {
    await deleteItemsWithOutcome(context, core, items, originals: true);
  } on DeleteFailure catch (error) {
    notify('$error');
  }
}
