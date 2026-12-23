import 'package:paranoic/features/files/share_sheet.dart';
import 'package:paranoic/features/files/delete_flow.dart';
import 'dart:async';
import 'dart:io' show Directory, File;

import 'package:file_selector/file_selector.dart' show openFiles;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/features/files/folder_picker.dart' show pickPlaceFiles;
import 'package:paranoic/features/tools/live_archives.dart';
import 'package:paranoic/services/app_start.dart' show ExternalOperation, runWithoutHideLock;
import 'package:paranoic/services/core_services.dart' show NoSpaceError, PlaceInfo;
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart' show notify, notifyError;
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/protection/encrypted_file.dart';
import 'package:paranoic/features/protection/new_vault.dart';
import 'package:paranoic/features/tools/doc_metadata.dart';
import 'package:paranoic/features/files/batch_rename.dart';
import 'package:paranoic/features/tools/live_markdown.dart' show newTextFormats, openNewText;
import 'package:paranoic/features/tools/tools.dart';
import 'package:paranoic/features/viewers/open_file.dart';
import 'package:paranoic/shell/navigation.dart' show showInFiles;
import 'package:paranoic/design/l10n.dart';

/// What can be done with files. Screens pass the action, never its shown text; [title] follows the language.
enum FileAction {
  open('eye'), openWith('expand'), properties('info'), select('check'), copy('copy'), move('move'),
  rename('edit'), encrypt('lock'), archive('archive'), share('share'), toVault('vaultfolder'), favourite('star'), delete('trash'), more('more');

  const FileAction(this.icon);
  final String icon;

  String get title => switch (this) {
        open => t.fileOpenPreview,
        openWith => t.fileOpenWith,
        properties => t.fileProperties,
        select => t.fileSelect,
        copy => t.fileCopy,
        move => t.fileMove,
        rename => t.fileRename,
        encrypt => t.fileEncryptAction,
        archive => t.fileToArchive,
        share => t.fileShare,
        toVault => t.toEncryptedFolder,
        favourite => t.viewerAddToFavorites,
        delete => t.commonDelete,
        more => t.fileMore,
      };
}

/// Shared grouped section for action sheets: compact muted group header + hairline GlassList.
Widget menuSection(String title, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
          child: Text(title, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
        ),
        GlassList(children: rows),
      ],
    );

/// What a file action does, wherever it is started from: the file sheet, the selection bar or the preview column.
/// Opening, selecting and «more» belong to the screen and do nothing here.
void fileAction(BuildContext context, FileAction action, List<String> names, LiveCore core, void Function(String) notice,
    {List<FileEntry> entries = const [], VoidCallback? onCompleted}) {
  if (entries.isEmpty) return;
  final live = core;
  final what = names.length == 1 ? '«${names.first}»' : t.filesItemsCount(names.length);
  switch (action) {
    case FileAction.properties:
      showGlassSheet(context, title: names.first, subtitle: t.fileProperties, body: (_) => _LiveProperties(core: live, entry: entries.first));
    case FileAction.copy || FileAction.move:
      final copy = action == FileAction.copy;
      showGlassSheet(context, title: copy ? t.filesCopyItem(what) : t.filesMoveItem(what), subtitle: t.filesDestination, body: (sheet) => GlassList(children: [
        for (final p in core.places)
          GlassRow(icon: p.icon, title: p.title, subtitle: p.value, onTap: () {
            Navigator.of(sheet).pop();
            final target = live.targets.where((target) => target.id == p.id).firstOrNull;
            if (target == null) return notice(t.filesReadOnlyPlace);
            showGlassSheet(context, title: copy ? t.filesCopyHere : t.filesMoveHere, subtitle: p.title,
                body: (pick) => _FolderPicker(core: live, place: target, onPick: (folder) {
                  Navigator.of(pick).pop();
                  live.transfer(entries, target, move: !copy, folder: folder).then(
                    (vaultCopiedOnly) {
                      onCompleted?.call();
                      if (vaultCopiedOnly) notice(t.vaultCopyOnlyNotice);
                    },
                    onError: (Object e, StackTrace st) {
                      notifyError(
                        layer: 'files',
                        code: copy ? 'FILE_COPY_FAIL' : 'FILE_MOVE_FAIL',
                        summary: e is NoSpaceError ? t.errNoSpace : t.commonOperationFailed,
                        error: e,
                        stack: st,
                      );
                    },
                  );
                }));
          }),
      ]));
    case FileAction.rename when entries.length > 1:
      final going = {for (final e in entries) e.id};
      unawaited(live.services.list(live.here.$1, live.here.$2).then((all) {
        if (!context.mounted) return;
        showBatchRename(context, live, live.here.$1, entries, {for (final e in all) if (!going.contains(e.path)) e.name.toLowerCase()}, notice,
            onCompleted: onCompleted);
      }, onError: (_) => notice(t.commonOperationFailed)));
    case FileAction.rename:
      final c = TextEditingController(text: names.first);
      showGlassSheet<void>(context, title: t.fileRename, body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(controller: c, autofocus: true,
            style: ts(15), cursorColor: Palette.accent, decoration: const InputDecoration(border: InputBorder.none))),
        const SizedBox(height: 12),
        AccentButton(label: t.commonDone, icon: 'check', onTap: () {
          final next = c.text.trim();
          Navigator.of(sheet).pop();
          live.rename(entries.first, next).then((_) => onCompleted?.call()).catchError((Object e, StackTrace st) {
            notifyError(layer: 'files', code: 'FILE_RENAME_FAIL', summary: t.filesInvalidOrExistingName, error: e, stack: st);
          });
        }),
      ])).whenComplete(c.dispose);
    case FileAction.openWith:
      live.openWith(entries.first).then((ok) => notice(ok ? t.openingElsewhere : t.filesNoAppForFile));
    case FileAction.encrypt:
      if (!entries.first.folder && entries.first.extension != 'paranoic') {
        unawaited(showEncryptFileSheet(context, live, live.here.$1, entries.first, notice));
      }
    case FileAction.archive:
      showArchiveCreate(context, live, notice, [for (final entry in entries) entry.id]);
    case FileAction.share || FileAction.toVault:
      final files = [for (final e in entries) if (!e.folder) live.where(e)];
      if (files.isEmpty) return notice(t.shareFilesOnly);
      if (action == FileAction.share) {
        showShareSheet(context, live, notice, files);
      } else {
        unawaited(addToEncryptedFolder(context, live, notice, files));
      }
    case FileAction.favourite:
      unawaited(toggleFavourites(core, [for (final e in entries) live.where(e)], notice));
    case FileAction.delete:
      final placeId = live.here.$1;
      deleteItems(context, live, [for (final e in entries) (place: placeId, path: e.id, folder: e.folder)])
          .then((ok) {
            if (ok) {
              onCompleted?.call();
              notice(t.filesDeletedItem(what));
            }
          },
              onError: (Object e, StackTrace st) => notifyError(layer: 'files', code: 'FILE_DELETE_FAIL', summary: t.filesDeleteIncomplete, error: e, stack: st));
    case FileAction.open || FileAction.select || FileAction.more:
      break;
  }
}

/// The star on or off, said in a line.
Future<void> toggleFavourites(LiveCore core, List<(String placeId, String path)> files, ValueChanged<String> notice) async {
  if (files.isEmpty) return;
  try {
    notice(await core.toggleFavourite(files) ? t.filesAddedToFavorites : t.filesRemovedFromFavorites);
  } catch (e, st) {
    notifyError(layer: 'files', code: 'FAV_TOGGLE_FAIL', summary: t.filesFavoritesUpdateFailed, error: e, stack: st);
  }
}

/// The Create button of Files: grouped menu for everything new without duplicates.
void createMenu(BuildContext context, LiveCore core, void Function(String) notice) => showGlassSheet(context, title: t.commonCreate, body: (sheet) {
      void then(VoidCallback f) { Navigator.of(sheet).pop(); f(); }
      final (placeId, parentPath) = core.here;
      final currentEntries = core.entries(placeId, parentPath);
      final isSaf = core.isSafPlace(placeId);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        menuSection(t.filesMenuGroupCreate, [
          GlassRow(icon: 'folder', title: t.filesCreateFolder, onTap: () => then(() => createNewFolderDialog(context, core, notice))),
          GlassRow(
            icon: 'upload',
            title: t.filesImportFiles,
            subtitle: t.filesImportSub,
            tint: Palette.blue,
            onTap: () => then(() => unawaited(importFilesIntoFolder(
              context,
              core,
              notice,
              placeId: placeId,
              parentPath: parentPath,
            ))),
          ),
          GlassRow(
            icon: 'archive',
            title: t.archivesCreateTitle,
            subtitle: 'ZIP · 7z',
            onTap: () => then(() => unawaited(showArchiveCreateInFolder(
              context,
              core,
              notice,
              placeId: placeId,
              parentPath: parentPath,
              entries: currentEntries,
            ))),
          ),
          GlassRow(
            icon: 'vaultfolder',
            title: t.filesEncryptedVault,
            subtitle: isSaf ? t.vaultSafReadOnlyTitle : null,
            tint: Palette.green,
            onTap: () => then(() {
              if (isSaf) {
                notice(t.vaultSafReadOnlyBody);
                return;
              }
              newLiveVault(context, core, notice, placeId: placeId, path: parentPath);
            }),
          ),
        ]),
        menuSection(t.categoryDocuments, [
          for (final (ext, title, _) in newTextFormats)
            GlassRow(icon: ext == 'md' ? 'edit' : 'documentCat', title: title, subtitle: '.$ext',
                onTap: () => then(() => openNewText(context, core, notice, extension: ext))),
          GlassRow(icon: 'scan', title: t.filesScanDocument, onTap: () => then(() => openTool(context, 'scanner', core, notice))),
        ]),
      ]);
    });

/// Imports one or more files into [placeId]/[parentPath] either via the OS file picker
/// (works even in SAF mode with no external folders connected) or from connected places.
Future<void> importFilesIntoFolder(
  BuildContext context,
  LiveCore core,
  void Function(String) notice, {
  required String placeId,
  required String parentPath,
}) async {
  if (!core.targets.any((p) => p.id == placeId)) {
    notice(t.filesReadOnlyPlace);
    return;
  }
  final mode = await showGlassSheet<String>(
    context,
    title: t.filesImportFiles,
    subtitle: t.filesImportSub,
    body: (sheet) => GlassList(children: [
      GlassRow(
        icon: 'upload',
        title: t.filesImportFromSystem,
        tint: Palette.blue,
        onTap: () => Navigator.of(sheet).pop('system'),
      ),
      GlassRow(
        icon: 'folder',
        title: t.filesImportFromPlaces,
        onTap: () => Navigator.of(sheet).pop('places'),
      ),
    ]),
  );
  if (mode == null || !context.mounted) return;

  if (mode == 'places') {
    final picked = await pickPlaceFiles(context, core, title: t.filesImportFiles, action: t.fileSelect);
    if (picked == null || picked.isEmpty || !context.mounted) return;
    var ok = 0;
    Object? firstErr;
    StackTrace? firstSt;
    final added = <(String, String)>[];
    for (final (fromPlace, path) in picked) {
      final name = path.split('/').last;
      try {
        await core.services.transfer(fromPlace, path, placeId, parentPath, name, move: false);
        added.add((placeId, parentPath.isEmpty ? name : '$parentPath/$name'));
        ok++;
      } catch (e, st) {
        firstErr ??= e;
        firstSt ??= st;
      }
    }
    if (added.isNotEmpty) {
      await core.notifyMediaAdded(added);
      core.invalidateListings();
      unawaited(core.refreshHome());
    }
    if (!context.mounted) return;
    if (firstErr != null) {
      notifyError(
        layer: 'files',
        code: 'FILES_IMPORT_FAIL',
        summary: firstErr is NoSpaceError ? t.errNoSpace : (ok > 0 ? t.filesImportedCount(ok) : t.commonOperationFailed),
        error: firstErr,
        stack: firstSt,
      );
    } else if (ok > 0) {
      notice(t.filesImportedCount(ok));
    }
    return;
  }

  // System file picker (Android SAF document picker / Desktop open dialog).
  final chosen = await runWithoutHideLock(() => openFiles(), operation: ExternalOperation.filePicker);
  if (chosen.isEmpty || !context.mounted) return;
  var ok = 0;
  var blocked = 0;
  Object? firstErr;
  StackTrace? firstSt;
  final added = <(String, String)>[];
  for (final xfile in chosen) {
    Directory? tmpDir;
    try {
      String stagedPath = xfile.path;
      final hasDirectFile = stagedPath.isNotEmpty && !stagedPath.startsWith('content://') && await File(stagedPath).exists();
      if (!hasDirectFile) {
        tmpDir = await Directory.systemTemp.createTemp('paranoic_import_');
        final staged = File('${tmpDir.path}/incoming.bin');
        final sink = staged.openWrite();
        try {
          await for (final chunk in xfile.openRead()) {
            sink.add(chunk);
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        stagedPath = staged.path;
      }
      final rawName = xfile.name.isNotEmpty ? xfile.name : (stagedPath.split('/').last);
      final savedName = await core.services.importIncomingFile(stagedPath, placeId, parentPath, rawName);
      added.add((placeId, parentPath.isEmpty ? savedName : '$parentPath/$savedName'));
      ok++;
    } catch (e, st) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('invalid') || msg.contains('blocked')) {
        blocked++;
      } else {
        firstErr ??= e;
        firstSt ??= st;
      }
    } finally {
      if (tmpDir != null) {
        await tmpDir.delete(recursive: true).catchError((_) => tmpDir!);
      }
    }
  }
  if (added.isNotEmpty) {
    await core.notifyMediaAdded(added);
    core.invalidateListings();
    unawaited(core.refreshHome());
  }
  if (!context.mounted) return;
  if (firstErr != null) {
    notifyError(
      layer: 'files',
      code: 'FILES_SYSTEM_IMPORT_FAIL',
      summary: firstErr is NoSpaceError ? t.errNoSpace : (ok > 0 ? t.filesImportedCount(ok) : t.commonOperationFailed),
      error: firstErr,
      stack: firstSt,
    );
  } else if (ok > 0) {
    notice(t.filesImportedCount(ok));
  } else if (blocked > 0) {
    notice(t.filesImportBlocked);
  }
}

/// Asks for a name and creates the folder in the folder open in Files, through the core.
void createNewFolderDialog(BuildContext context, LiveCore core, void Function(String) notice) {
  final c = TextEditingController(text: t.jobNewFolder);
  showGlassSheet<void>(context, title: t.jobNewFolder, avoidKeyboard: true, body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(controller: c, autofocus: true,
        style: ts(15), cursorColor: Palette.accent, decoration: const InputDecoration(border: InputBorder.none))),
    const SizedBox(height: 12),
    AccentButton(label: t.commonCreate, icon: 'check', onTap: () async {
      final name = c.text.trim();
      Navigator.of(sheet).pop();
      try {
        await core.createFolder(name);
      } catch (_) {
        notice(t.filesCreateFolderFailed);
      }
    }),
  ])).whenComplete(c.dispose);
}

/// The sort menu of Files; the choice is the same setting as in Settings → Files.
void sortMenu(BuildContext context) => showGlassSheet(context, title: t.filesSortTitle, subtitle: t.filesSortSubtitle,
    body: (_) => ListenableBuilder(listenable: Prefs.values, builder: (context, _) => Column(children: [
      for (final (v, label) in [('name', t.filesSortByName), ('date', t.filesSortByDate), ('size', t.filesSortBySize), ('type', t.filesSortByType)])
        GlassRow(icon: Prefs.get<String>('files.sort') == v ? 'check' : 'sort', title: label,
            tint: Prefs.get<String>('files.sort') == v ? Palette.accent : null, trailing: const SizedBox(),
            onTap: () => Prefs.set('files.sort', v)),
    ])));

/// Complete three-dots action menu for a file located in any place (Documents, Archives, Search, etc.).
void showPlaceFileMenu(
  BuildContext context,
  LiveCore core,
  String placeId,
  FileEntry entry,
  void Function(String) notice, {
  VoidCallback? onChanged,
  VoidCallback? onOpen,
  List<(String icon, String title, VoidCallback onTap)> extraActions = const [],
}) {
  final placeTitle = core.placeTitleById(placeId) ?? t.placeInternal;
  final slash = entry.id.lastIndexOf('/');
  final parentFolder = slash >= 0 ? entry.id.substring(0, slash) : '';
  final locationText = parentFolder.isEmpty ? placeTitle : '$placeTitle / $parentFolder';
  final isFav = core.isFavourite(placeId, entry.id);

  void transferFlow({required bool copy}) {
    showGlassSheet<void>(
      context,
      title: copy ? t.filesCopyQuoted(entry.name) : t.filesMoveQuoted(entry.name),
      subtitle: t.filesDestination,
      body: (sheet) => GlassList(children: [
        for (final target in core.targets)
          GlassRow(
            icon: target.removable ? 'drive' : 'vaultfolder',
            title: core.titleOf(target),
            onTap: () {
              Navigator.of(sheet).pop();
              showGlassSheet<void>(
                context,
                title: copy ? t.filesCopyHere : t.filesMoveHere,
                subtitle: core.titleOf(target),
                body: (pick) => _FolderPicker(
                  core: core,
                  place: target,
                  onPick: (folder) {
                    Navigator.of(pick).pop();
                    core.transferAt(placeId, [entry], target, move: !copy, folder: folder).then(
                      (vaultCopiedOnly) {
                        notice(vaultCopiedOnly
                            ? t.vaultCopyOnlyNotice
                            : (copy ? t.galleryCopiedCount(entry.name) : t.galleryMovedCount(entry.name)));
                        onChanged?.call();
                      },
                      onError: (Object e, StackTrace st) => notifyError(
                        layer: 'files',
                        code: copy ? 'PLACE_COPY_FAIL' : 'PLACE_MOVE_FAIL',
                        summary: e is NoSpaceError ? t.errNoSpace : (copy ? t.filesCopyFailed : t.filesMoveFailed),
                        error: e,
                        stack: st,
                      ),
                    );
                  },
                ),
              );
            },
          ),
      ]),
    );
  }

  void renameFlow() {
    final c = TextEditingController(text: entry.name);
    showGlassSheet<void>(
      context,
      title: t.fileRename,
      avoidKeyboard: true,
      body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(
          depth: 1,
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller: c,
            autofocus: true,
            style: ts(15),
            cursorColor: Palette.accent,
            decoration: const InputDecoration(border: InputBorder.none),
          ),
        ),
        const SizedBox(height: 12),
        AccentButton(
          label: t.commonDone,
          icon: 'check',
          onTap: () {
            final next = c.text.trim();
            Navigator.of(sheet).pop();
            if (next.isEmpty || next == entry.name) return;
            core.renameAt(placeId, entry, next).then(
              (_) {
                notice(t.filesRenamed(next));
                onChanged?.call();
              },
              onError: (Object e, StackTrace st) => notifyError(
                layer: 'files',
                code: 'PLACE_RENAME_FAIL',
                summary: t.filesInvalidOrExistingName,
                error: e,
                stack: st,
              ),
            );
          },
        ),
      ]),
    ).whenComplete(c.dispose);
  }

  void deleteFlow() {
    deleteItems(context, core, [(place: placeId, path: entry.id, folder: entry.folder)])
        .then((ok) { if (ok) { notice(t.filesDeletedQuoted(entry.name)); onChanged?.call(); } },
            onError: (Object e, StackTrace st) => notifyError(layer: 'files', code: 'PLACE_DELETE_FAIL', summary: t.filesDeleteIncomplete, error: e, stack: st));
  }

  final isArchive = !entry.folder && archiveExtensions.contains(entry.extension);

  showGlassSheet<void>(
    context,
    title: entry.name,
    subtitle: locationText,
    body: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        menuSection(t.filesMenuGroupOpen, [
          GlassRow(
            icon: 'eye',
            title: t.fileOpen,
            onTap: () {
              Navigator.of(sheet).pop();
              if (onOpen != null) {
                onOpen();
              } else {
                openFile(context, entry, notice, core: core, placeId: placeId);
              }
            },
          ),
          if (isArchive)
            GlassRow(
              icon: 'archive',
              title: t.archivesExtractEllipsis,
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(extractArchiveInPlace(context, core, placeId, entry, notice).then((_) => onChanged?.call()));
              },
            ),
          for (final (icon, title, onTap) in extraActions)
            GlassRow(
              icon: icon,
              title: title,
              onTap: () {
                Navigator.of(sheet).pop();
                onTap();
              },
            ),
          if (!entry.folder)
            GlassRow(
              icon: 'expand',
              title: t.fileOpenWith,
              onTap: () {
                Navigator.of(sheet).pop();
                core.openWith(entry, placeId: placeId).then(
                  (ok) => notice(ok ? t.openingElsewhere : t.filesNoAppForFile),
                );
              },
            ),
          if (!entry.folder)
            GlassRow(
              icon: 'share',
              title: t.fileShare,
              onTap: () {
                Navigator.of(sheet).pop();
                showShareSheet(context, core, notice, [(placeId, entry.id)]);
              },
            ),
          GlassRow(
            icon: 'folder',
            title: t.filesShowLocation,
            subtitle: locationText,
            onTap: () {
              Navigator.of(sheet).pop();
              showInFiles(context, placeId, parentFolder);
            },
          ),
        ]),
        menuSection(t.filesMenuGroupOrganize, [
          GlassRow(
            icon: 'copy',
            title: t.fileCopy,
            onTap: () {
              Navigator.of(sheet).pop();
              transferFlow(copy: true);
            },
          ),
          GlassRow(
            icon: 'move',
            title: t.fileMove,
            onTap: () {
              Navigator.of(sheet).pop();
              transferFlow(copy: false);
            },
          ),
          GlassRow(
            icon: 'edit',
            title: t.fileRename,
            onTap: () {
              Navigator.of(sheet).pop();
              renameFlow();
            },
          ),
          GlassRow(
            icon: 'star',
            title: isFav ? t.filesRemoveFromFavorites : t.filesAddToFavorites,
            tint: isFav ? Palette.sand : null,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(toggleFavourites(core, [(placeId, entry.id)], notice));
            },
          ),
        ]),
        if (!entry.folder)
          menuSection(t.filesMenuGroupProtect, [
            if (isMetadataDocument(entry.name))
              GlassRow(
                icon: 'shield',
                title: t.viewerDocMetaAction,
                subtitle: t.viewerDocMetaSub,
                tint: Palette.blue,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(showDocumentMetadataSheet(context, core.services, placeId, entry.id, entry.name, notice, onChanged: onChanged));
                },
              ),
            if (entry.extension != 'paranoic')
              GlassRow(
                icon: 'lock',
                title: t.fileEncryptAction,
                tint: Palette.green,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(showEncryptFileSheet(context, core, placeId, entry, notice).then((_) => onChanged?.call()));
                },
              ),
            GlassRow(
              icon: 'archive',
              title: t.fileToArchive,
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(showArchiveCreate(context, core, notice, [entry.id], placeId: placeId, parentPath: parentFolder)
                    .then((ok) { if (ok) onChanged?.call(); }));
              },
            ),
            GlassRow(
              icon: 'vaultfolder',
              title: t.toEncryptedFolder,
              tint: Palette.green,
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(addToEncryptedFolder(context, core, notice, [(placeId, entry.id)]));
              },
            ),
          ]),
        menuSection(t.filesMenuGroupOther, [
          GlassRow(
            icon: 'info',
            title: t.fileProperties,
            onTap: () {
              Navigator.of(sheet).pop();
              showGlassSheet<void>(
                context,
                title: entry.name,
                subtitle: t.fileProperties,
                body: (_) => _LiveProperties(core: core, entry: entry, placeId: placeId),
              );
            },
          ),
          GlassRow(
            icon: 'trash',
            title: t.commonDelete,
            tint: const Color(0xFFE7A5A5),
            onTap: () {
              Navigator.of(sheet).pop();
              deleteFlow();
            },
          ),
        ]),
      ],
    ),
  );
}

/// Properties from the core: where, size, time, the real type by content, SHA-256 on request.
class _LiveProperties extends StatefulWidget {
  const _LiveProperties({required this.core, required this.entry, this.placeId});
  final LiveCore core;
  final FileEntry entry;
  final String? placeId;

  @override
  State<_LiveProperties> createState() => _LivePropertiesState();
}

class _LivePropertiesState extends State<_LiveProperties> {
  String? type, hash;
  /// The checksum is counted, not a progress or error text.
  bool _hashReady = false;
  final _expected = TextEditingController();

  @override
  void dispose() {
    _expected.dispose();
    super.dispose();
  }

  /// Compares with a checksum published by the file's author.
  Widget _compare() {
    final expected = _expected.text.replaceAll(RegExp(r'\s'), '').toLowerCase();
    final same = expected == hash;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 10),
      Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(
        controller: _expected,
        onChanged: (_) => setState(() {}),
        autocorrect: false,
        enableSuggestions: false,
        style: ts(13),
        cursorColor: Palette.accent,
        decoration: InputDecoration(border: InputBorder.none, hintText: t.filesHashCompareHint, hintStyle: ts(13, color: Palette.faint)),
      )),
      if (expected.isNotEmpty) ...[
        const SizedBox(height: 8),
        Row(children: [
          RefIcon(same ? 'check' : 'alert', size: 16, color: same ? Palette.green : Palette.sand),
          const SizedBox(width: 7),
          Expanded(child: Text(
            same ? t.filesHashSame : expected.length < 64 ? t.filesHashShort : t.filesHashDifferent,
            style: ts(12.5, weight: FontWeight.w600, color: same ? Palette.green : Palette.sand),
          )),
        ]),
      ],
      const SizedBox(height: 10),
      GhostButton(label: t.fileCheckCopyHash, icon: 'copy', onTap: () async {
        await Clipboard.setData(ClipboardData(text: hash!));
        notify(t.fileCheckHashCopied);
      }),
    ]);
  }

  (String, String) get _spot => widget.placeId != null ? (widget.placeId!, widget.entry.id) : widget.core.where(widget.entry);

  @override
  void initState() {
    super.initState();
    if (!widget.entry.folder) {
      final (place, path) = _spot;
      widget.core.services.inspect(place, path).then((r) {
        final name = switch (r.$1) {
          'pdf' => 'PDF', 'image' => t.filesKindImage, 'audio' => t.categoryAudio, 'video' => t.categoryVideo, _ => t.filesContentTypeUnknown,
        };
        if (mounted) setState(() => type = r.$1 == 'unknown' ? name : '$name · ${r.$2}');
      }, onError: (_) { if (mounted) setState(() => type = t.commonReadFailed); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final (place, path) = _spot;
    final placeLabel = widget.core.placeTitleById(place) ?? widget.core.openTitle;
    final modified = e.modifiedMs == null ? '—' : DateTime.fromMillisecondsSinceEpoch(e.modifiedMs!).toString().substring(0, 16);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [GlassList(children: [
      GlassRow(icon: 'drive', title: t.filesPropWhere, subtitle: '$placeLabel / $path', trailing: const SizedBox()),
      if (!e.folder) GlassRow(icon: 'storageclean', title: t.filesPropSize, subtitle: e.bytes == null ? '—' : LiveCore.size(e.bytes!), trailing: const SizedBox()),
      GlassRow(icon: 'clock', title: t.filesPropModified, subtitle: modified, trailing: const SizedBox()),
      if (!e.folder) GlassRow(icon: 'threatscan', title: t.filesPropContentType, subtitle: type ?? t.commonChecking, trailing: const SizedBox()),
      if (!e.folder) GlassRow(icon: 'key', title: 'SHA-256', subtitle: hash ?? t.filesComputeHash, subtitleLines: null, onTap: hash != null ? null : () {
        setState(() => hash = t.filesComputing);
        widget.core.services.fileHash(place, path).then((h) { if (mounted) setState(() { hash = h; _hashReady = true; }); },
            onError: (_) { if (mounted) setState(() => hash = t.commonReadFailed); });
      }),
    ]),
      if (_hashReady) _compare(),
    ]);
  }
}

/// Browse the folders of a place and choose one as the destination.
class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.core, required this.place, required this.onPick});
  final LiveCore core;
  final PlaceInfo place;
  final ValueChanged<String> onPick;

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  final path = <String>[];
  List<String>? folders;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => folders = null);
    final list = await widget.core.folders(widget.place, path.join('/')).catchError((_) => <String>[]);
    if (mounted) setState(() => folders = list);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (path.isNotEmpty) GhostButton(label: t.commonBack, icon: 'back', onTap: () { path.removeLast(); _load(); }),
          const SizedBox(width: 8),
          Expanded(child: Text(path.isEmpty ? t.filesPlaceRoot : path.join(' / '), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: ts(13, color: Palette.faint))),
        ]),
        const SizedBox(height: 8),
        if (folders == null) const Padding(padding: EdgeInsets.all(16), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))))
        else if (folders!.isNotEmpty) GlassList(children: [
          for (final f in folders!) GlassRow(icon: 'folder', title: f, onTap: () { path.add(f); _load(); }),
        ]),
        const SizedBox(height: 10),
        AccentButton(label: t.filesHere, icon: 'check', onTap: () => widget.onPick(path.join('/'))),
      ]);
}
