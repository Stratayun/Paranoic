import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/home/storage_meter.dart' show triggerStorageBurn;
import 'package:paranoic/services/core_services.dart' show TrashSupportMode;
import 'package:paranoic/services/diagnostics_hub.dart';
import 'package:paranoic/design/l10n.dart';

/// One file or folder to delete: the place it is in and its path there.
typedef DeleteItem = ({String place, String path, bool folder});

/// Honest breakdown of a deletion batch: how many went to Trash vs permanently deleted.
typedef DeleteOutcome = ({bool confirmed, int trashedCount, int deletedCount});

/// Resolves trash support for [placeId] and prompts the owner once, returning `null` if cancelled
/// or `({bool permanent})` when confirmed. Throws [DeleteFailure] if trash support is unavailable.
Future<({bool permanent})?> confirmPlaceDeletionMode(
  BuildContext context,
  LiveCore core,
  String placeId,
  List<String> names,
) async {
  if (names.isEmpty) return null;
  final hasServer = core.isServerPlace(placeId);
  TrashSupportMode mode;
  try {
    mode = await core.services.trashSupport(placeId);
  } catch (_) {
    mode = TrashSupportMode.unavailable;
  }
  if (mode == TrashSupportMode.unavailable) {
    throw DeleteFailure(names.length, names.length, t.trashUnavailableAbort);
  }
  if (!context.mounted) return null;
  final days = Prefs.get<int>('trash.days');
  final toTrash = mode == TrashSupportMode.supported;
  final effectiveWarning = toTrash
      ? t.deleteToTrashWarning(days)
      : hasServer && await _serverKeepsTrash(core, {placeId})
          ? t.deleteServerWarning
          : t.deleteForeverWarning;
  if (!context.mounted) return null;
  final decision = await _confirmDeletionDecision(
    context,
    names,
    warning: effectiveWarning,
    allowBypassTrash: toTrash,
  );
  if (decision == null) return null;
  return (permanent: !toTrash || decision.bypassTrash);
}

/// Deletes [items] with an already-confirmed [permanent] decision (no second prompt).
Future<DeleteOutcome> executeDeleteItems(
  LiveCore core,
  List<DeleteItem> items, {
  required bool permanent,
}) async {
  if (items.isEmpty) return (confirmed: true, trashedCount: 0, deletedCount: 0);
  final toTrash = permanent ? const <DeleteItem>[] : items;
  final forGood = permanent ? items : const <DeleteItem>[];
  return _runDeletePlan(core, items, toTrash: toTrash, forGood: forGood);
}

/// The one way the app deletes files; every screen goes through here.
///
/// 1. Supported local places (app memory, phone storage, SD, USB): moved into `.pfm-trash` on the
///    same volume (instant rename, same inode) unless the user switches on «Delete permanently right
///    away» or the caller passed an explicit permanent [warning] (e.g. an entire encrypted vault).
/// 2. Unsupported places (SAF folders, WebDAV servers, read-only/remote): explicit permanent delete.
/// 3. Unavailable places (locked/corrupt trash catalog, offline local drive, permission/IO check error):
///    STOPS immediately and throws [DeleteFailure] — NEVER silently converts to permanent deletion!
/// Each deletion is written to diagnostics: the way and the result, never the file name.
Future<bool> deleteItems(BuildContext context, LiveCore core, List<DeleteItem> items, {String? warning}) async {
  final outcome = await deleteItemsWithOutcome(context, core, items, warning: warning);
  return outcome.confirmed;
}

/// Same as [deleteItems], returning exact counts of files moved to Trash vs permanently deleted.
/// [originals]: the question is about readable originals of files just encrypted; «no» keeps them.
Future<DeleteOutcome> deleteItemsWithOutcome(
  BuildContext context,
  LiveCore core,
  List<DeleteItem> items, {
  String? warning,
  bool originals = false,
}) async {
  if (items.isEmpty) return (confirmed: false, trashedCount: 0, deletedCount: 0);
  final names = [for (final i in items) i.path.split('/').last];
  final hasServer = items.any((i) => core.isServerPlace(i.place));

  final toTrash = <DeleteItem>[];
  final forGood = <DeleteItem>[];
  if (warning != null) {
    // Explicit permanent delete caller (e.g. removing an encrypted vault directory).
    forGood.addAll(items);
  } else {
    final supportCache = <String, TrashSupportMode>{};
    for (final item in items) {
      var mode = supportCache[item.place];
      if (mode == null) {
        try {
          mode = await core.services.trashSupport(item.place);
        } catch (_) {
          // An error checking trash support MUST NOT fall back to permanent deletion!
          mode = TrashSupportMode.unavailable;
        }
        supportCache[item.place] = mode;
      }
      switch (mode) {
        case TrashSupportMode.supported:
          toTrash.add(item);
        case TrashSupportMode.unsupported:
          forGood.add(item);
        case TrashSupportMode.unavailable:
          _record('trash', 'unavailable', item);
          throw DeleteFailure(items.length, items.length, t.trashUnavailableAbort);
      }
    }
  }

  // An encrypted folder never goes to the trash: say it by name before asking, not after refusing.
  var unchecked = false;
  final notes = <String>[];
  if (warning == null) {
    final folders = [for (final item in items) if (item.folder) item];
    final inside = await Future.wait([for (final f in folders) _nestedVault(core, f)]);
    for (final (index, folder) in folders.indexed) {
      final found = inside[index];
      if (found.path case final path?) {
        notes.add(t.deleteHasVault(path.split('/').last));
        if (toTrash.remove(folder)) forGood.add(folder);
      } else if (!found.complete) {
        unchecked = true;
        notes.add(t.deleteVaultUnknown(folder.path.split('/').last));
      }
    }
  }
  final serverTrash = hasServer && await _serverKeepsTrash(core, {for (final i in items) if (core.isServerPlace(i.place)) i.place});
  if (!context.mounted) return (confirmed: false, trashedCount: 0, deletedCount: 0);

  final days = Prefs.get<int>('trash.days');
  final general = warning ??
      (originals && forGood.isEmpty
          ? t.deleteOriginalsWarning(days)
          : toTrash.isNotEmpty && forGood.isNotEmpty
          ? t.deleteMixedTrashBreakdown(toTrash.length, forGood.length)
          : toTrash.isNotEmpty
              ? t.deleteToTrashWarning(days)
              : serverTrash
                  ? t.deleteServerWarning
                  : t.deleteForeverWarning);
  final effectiveWarning = [...notes, general].join('\n');

  final decision = await _confirmDeletionDecision(
    context,
    names,
    warning: effectiveWarning,
    allowBypassTrash: toTrash.isNotEmpty && warning == null,
    originals: originals,
  );
  if (decision == null) return (confirmed: false, trashedCount: 0, deletedCount: 0);

  if (decision.bypassTrash && toTrash.isNotEmpty) {
    forGood.addAll(toTrash);
    toTrash.clear();
  }

  return _runDeletePlan(core, items, toTrash: toTrash, forGood: forGood, unchecked: unchecked);
}

Future<({String? path, bool complete})> _nestedVault(LiveCore core, DeleteItem folder) async {
  try {
    return await core.services.nestedVault(folder.place, folder.path);
  } catch (_) {
    return (path: null, complete: false);
  }
}

/// True only when every one of these servers confirmed its own trash.
Future<bool> _serverKeepsTrash(LiveCore core, Set<String> places) async {
  try {
    for (final place in places) {
      if (!await core.services.serverKeepsTrash(place)) return false;
    }
    return true;
  } catch (_) {
    return false;
  }
}

Future<DeleteOutcome> _runDeletePlan(
  LiveCore core,
  List<DeleteItem> items, {
  required List<DeleteItem> toTrash,
  required List<DeleteItem> forGood,
  bool unchecked = false,
}) async {
  Object? firstError;
  var failed = 0;
  var trashedCount = 0;
  var deletedCount = 0;

  if (toTrash.isNotEmpty) {
    final report = unchecked ? await core.services.trashMoveUnchecked(toTrash) : await core.services.trashMove(toTrash);
    final movedByKey = <String, DeleteItem>{
      for (final item in toTrash) '${item.place}/${item.path}': item,
    };
    final movedItems = <DeleteItem>[];
    for (final spot in report.items) {
      final item = movedByKey['${spot.placeId}/${spot.path}'] ?? (place: spot.placeId, path: spot.path, folder: false);
      movedItems.add(item);
      trashedCount++;
      _record('trash', 'ok', item);
    }
    final goneIds = <String>{};
    for (final f in report.failed) {
      final item = movedByKey['${f.placeId}/${f.path}'] ?? (place: f.placeId, path: f.path, folder: false);
      if (_alreadyGone(f.error)) {
        goneIds.add('${f.placeId}/${f.path}');
        _record('trash', 'gone', item);
        continue;
      }
      // Never fall back to permanent delete on trash move error!
      _record('trash', 'failed', item);
      final errStr = f.error.toLowerCase();
      firstError ??= (item.folder && errStr.contains('unsupported')) ? t.deleteNestedVaultRefused : f.error;
      failed++;
    }
    if (movedItems.isNotEmpty) {
      core.evictMediaByIds({for (final item in movedItems) '${item.place}/${item.path}'});
      unawaited(core.notifyMediaRemoved([for (final item in movedItems) (item.place, item.path)]));
      core.invalidateListings();
      unawaited(core.refreshTrashCount());
      triggerStorageBurn();
    }
    if (goneIds.isNotEmpty) core.evictMediaByIds(goneIds);
  }

  if (forGood.isNotEmpty) {
    final res = await core.deleteBatch(forGood);
    for (final item in res.succeeded) {
      deletedCount++;
      _record('for_good', 'ok', item);
    }
    final goneIds = <String>{};
    for (final f in res.failed) {
      final item = (place: f.place, path: f.path, folder: f.folder);
      if (_alreadyGone(f.error)) {
        // A stale row of the media index: the file is not on disk any more, so it only leaves the lists.
        goneIds.add('${f.place}/${f.path}');
        _record('for_good', 'gone', item);
        continue;
      }
      _record('for_good', 'failed', item);
      firstError ??= f.error;
      failed++;
    }
    if (goneIds.isNotEmpty) core.evictMediaByIds(goneIds);
  }

  if (firstError != null) throw DeleteFailure(failed, items.length, firstError);
  return (confirmed: true, trashedCount: trashedCount, deletedCount: deletedCount);
}

/// Some files could not be deleted; the rest were.
class DeleteFailure implements Exception {
  const DeleteFailure(this.failed, this.total, this.cause);
  final int failed, total;
  final Object cause;

  @override
  String toString() => t.deleteFailure(failed, total, cause);
}

bool _alreadyGone(Object error) {
  final s = '$error'.toLowerCase();
  return s.contains('notfound') || s.contains('not found') || s.contains('no such file');
}

typedef _DeleteDecision = ({bool bypassTrash});

Future<_DeleteDecision?> _confirmDeletionDecision(
  BuildContext context,
  List<String> names, {
  String? warning,
  bool allowBypassTrash = false,
  bool originals = false,
}) async {
  final title = originals
      ? t.deleteOriginalsQuestion(names.length)
      : names.length == 1 ? t.deleteOneQuestion(names.first) : t.deleteManyQuestion(names.length);
  final list = names.length == 1 ? '' : '\n${names.take(3).join(', ')}${names.length > 3 ? '…' : ''}';
  var bypassTrash = false;
  return showGlassSheet<_DeleteDecision>(
    context,
    title: title,
    subtitle: '${warning ?? t.deleteDefaultWarning}$list',
    body: (sheet) => StatefulBuilder(
      builder: (context, setModal) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (allowBypassTrash) ...[
          GlassList(children: [
            GlassRow(
              icon: 'trash',
              title: t.deleteBypassTrash,
              tint: bypassTrash ? Palette.red : Palette.faint,
              onTap: () => setModal(() => bypassTrash = !bypassTrash),
              trailing: GlassSwitch(
                value: bypassTrash,
                onChanged: (v) => setModal(() => bypassTrash = v),
              ),
            ),
          ]),
          const SizedBox(height: 12),
        ],
        Row(children: [
          Expanded(child: GhostButton(label: originals ? t.deleteOriginalsKeep : t.commonCancel, onTap: () => Navigator.pop(sheet))),
          const SizedBox(width: 8),
          Expanded(
            child: AccentButton(
              label: t.commonDelete,
              icon: 'trash',
              onTap: () => Navigator.pop(sheet, (bypassTrash: bypassTrash)),
            ),
          ),
        ]),
      ]),
    ),
  );
}

/// The confirmation every deletion shows, including inside encrypted folders. [warning] replaces the
/// general text where the consequence is known exactly (a whole encrypted folder, its contents).
Future<bool> confirmDeletion(BuildContext context, List<String> names, {String? warning}) async {
  final decision = await _confirmDeletionDecision(context, names, warning: warning);
  return decision != null;
}

void _record(String way, String result, DeleteItem item) {
  final dot = item.path.lastIndexOf('.');
  final kind = item.folder ? 'folder' : (dot > item.path.lastIndexOf('/') ? item.path.substring(dot) : 'file');
  DiagnosticsHub.record(
    layer: 'files',
    code: 'DELETE_${way.toUpperCase()}',
    summary: t.deleteLogged(way, result),
    detail: kind,
    severity: result == 'failed' ? DiagSeverity.error : DiagSeverity.info,
  );
}
