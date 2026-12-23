part of 'live_core.dart';

/// Files another app opened in Paranoic («Открыть с помощью»): one copy in a hidden folder of the app's own place
/// while it is on the screen. What was made or changed meanwhile moves to the visible folder; the untouched copy goes.
extension OpenedFiles on LiveCore {
  static const _setting = 'opened';

  static bool isOpenedCopy(String path) => path.startsWith('${LiveCore.openedFolder}/');

  /// Takes the checked file in and returns it, or null without the app's own place.
  Future<FileEntry?> openIncoming(String stagedPath, String rawName) async {
    await settleOpened();
    final home = await _appSubfolder(LiveCore.openedFolder);
    if (home == null) return null;
    // Noted before the copy exists: after a crash in between the copy is known to be nobody's work.
    await services.setSetting(_setting, const <String, Object?>{});
    final path = await services.importIncomingFile(stagedPath, home.$1, home.$2, rawName);
    final info = (await services.list(home.$1, home.$2)).firstWhere((e) => e.path == path);
    await services.setSetting(_setting, {'path': path, 'bytes': info.bytes, 'modified': info.modifiedMs});
    return _entry(info, home.$1);
  }

  /// Moves an opened copy to where the owner wants it, under a free name; returns its new path.
  Future<String> keepOpened(String path, String place, String folder) async {
    final taken = {for (final e in await services.list(place, folder)) e.name.toLowerCase()};
    final name = freeName(path.split('/').last, taken);
    await _waitJob(await services.transfer(appPlaceId!, path, place, folder, name, move: true), label: 'keep opened');
    invalidateListings();
    return folder.isEmpty ? name : '$folder/$name';
  }

  /// Ends the previous opening, also one cut short by the system. Returns how many new or changed files were kept.
  Future<int> settleOpened({bool dropCopy = true}) async {
    final note = (await services.settings())[_setting];
    final place = appPlaceId;
    if (note is! Map || place == null) return 0;
    if (!(await services.list(place, '')).any((e) => e.folder && e.path == LiveCore.openedFolder)) return 0;
    var kept = 0;
    for (final e in await services.list(place, LiveCore.openedFolder)) {
      final copy = note['path'] == null || (e.path == note['path'] && e.bytes == note['bytes'] && e.modifiedMs == note['modified']);
      if (!copy) {
        await keepOpened(e.path, place, '');
        kept++;
      } else if (dropCopy) {
        await _deleteAndWait(place, e.path, recursive: e.folder);
      }
    }
    if (dropCopy) await services.setSetting(_setting, null);
    if (kept > 0) unawaited(refreshHome());
    return kept;
  }
}

/// [name], or «name (2).ext» and on while it is among [taken] (lowercase).
String freeName(String name, Set<String> taken) {
  if (!taken.contains(name.toLowerCase())) return name;
  final dot = name.lastIndexOf('.');
  final (stem, ext) = dot > 0 ? (name.substring(0, dot), name.substring(dot)) : (name, '');
  for (var n = 2;; n++) {
    final next = '$stem ($n)$ext';
    if (!taken.contains(next.toLowerCase())) return next;
  }
}
